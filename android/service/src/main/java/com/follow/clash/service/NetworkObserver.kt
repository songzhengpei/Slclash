package com.follow.clash.service

import android.content.Context
import android.net.ConnectivityManager
import android.net.LinkProperties
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkCapabilities.TRANSPORT_SATELLITE
import android.net.NetworkCapabilities.TRANSPORT_USB
import android.net.NetworkRequest
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.system.OsConstants
import androidx.core.content.getSystemService
import com.follow.clash.common.GlobalState
import com.follow.clash.common.Phase4Mark
import com.follow.clash.core.Core
import com.follow.clash.service.modules.NetworkDnsUpdates
import com.follow.clash.service.modules.NetworkValidationState
import com.follow.clash.service.modules.NetworkValidationTracker
import com.follow.clash.service.modules.OutboundNetworkPath
import com.follow.clash.service.modules.PhysicalNetworkSnapshot
import com.follow.clash.service.modules.PhysicalNetworkUpdateReason
import com.follow.clash.service.modules.physicalNetworkRank
import com.follow.clash.service.modules.physicalNetworkSelectionKey
import com.follow.clash.service.modules.selectOutboundNetwork
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.withTimeoutOrNull
import java.net.Inet4Address
import java.net.Inet6Address
import java.net.InetAddress
import java.util.concurrent.CopyOnWriteArraySet
import java.util.concurrent.atomic.AtomicBoolean

sealed interface UnderlyingNetworkMode {
    data class Explicit(val network: Network) : UnderlyingNetworkMode
    data object FollowSystemDefault : UnderlyingNetworkMode
    data object Offline : UnderlyingNetworkMode

    fun toNetworkArray(): Array<Network>? = when (this) {
        is Explicit -> arrayOf(network)
        FollowSystemDefault -> null
        Offline -> emptyArray()
    }
}

internal fun normalizeDialableAddress(address: InetAddress, prefixLength: Int, isTemporary: Boolean): String? {
    if (address.isLinkLocalAddress || address.isLoopbackAddress ||
        address.isAnyLocalAddress || address.isMulticastAddress
    ) return null
    if (isTemporary && address is Inet6Address) {
        val prefix = prefixLength.coerceIn(0, 128)
        val masked = address.address.copyOf()
        for (i in masked.indices) {
            val bits = (prefix - i * 8).coerceIn(0, 8)
            val mask = if (bits == 0) 0 else (0xff shl (8 - bits)) and 0xff
            masked[i] = (masked[i].toInt() and mask).toByte()
        }
        return InetAddress.getByAddress(masked).hostAddress?.let { "$it/$prefix" }
    }
    return address.hostAddress
}

fun dialableAddresses(linkProperties: LinkProperties?): Set<String> =
    linkProperties?.linkAddresses.orEmpty().mapNotNull { la ->
        normalizeDialableAddress(la.address, la.prefixLength, (la.flags and OsConstants.IFA_F_TEMPORARY) != 0)
    }.toSet()

private class ObservedNetworkState {
    var losingMs = 0L
    var dnsList: List<InetAddress>? = null; private set
    var ipv4List: List<String> = emptyList(); private set
    var ipv4Gateways: List<String> = emptyList(); private set
    var outboundAddresses: Set<String> = emptySet(); private set
    var interfaceName: String = ""; private set
    val validation = NetworkValidationTracker()
    fun isAvailable(): Boolean = losingMs < System.currentTimeMillis()
    fun observeLink(properties: LinkProperties?) {
        interfaceName = properties?.interfaceName?.trim().orEmpty()
        val addresses = properties?.linkAddresses.orEmpty().map { it.address }
        val gateways = properties?.routes.orEmpty().filter { it.isDefaultRoute }.mapNotNull { it.gateway }
        ipv4List = addresses.filterIsInstance<Inet4Address>().mapNotNull { it.hostAddress }
        ipv4Gateways = gateways.filterIsInstance<Inet4Address>()
            .filterNot { it.isAnyLocalAddress || it.isLoopbackAddress || it.isMulticastAddress }
            .mapNotNull { it.hostAddress }.distinct()
        dnsList = properties?.dnsServers?.toList() ?: return
        outboundAddresses = dialableAddresses(properties)
    }
}

/** Process-lifetime physical network & DNS observer; never clears system DNS on UI/service unbind. */
object NetworkObserver {
    private const val OFFLINE_DEBOUNCE_MS = 1_500L
    private val started = AtomicBoolean(false)
    @Volatile private var connectivity: ConnectivityManager? = null
    private var handlerThread: HandlerThread? = null
    private var handler: Handler? = null
    private val networkInfos = LinkedHashMap<Network, ObservedNetworkState>()
    private var defaultInternetNetwork: Network? = null
    private val dnsUpdates = NetworkDnsUpdates()
    private var generation = 0L
    private var offlinePending = false
    private val physicalListeners = CopyOnWriteArraySet<(PhysicalNetworkSnapshot) -> Unit>()
    private val underlyingModeListeners = CopyOnWriteArraySet<(UnderlyingNetworkMode) -> Unit>()
    @Volatile var latestSnapshot: PhysicalNetworkSnapshot? = null; private set
    @Volatile var underlyingMode: UnderlyingNetworkMode =
        if (Build.VERSION.SDK_INT <= Build.VERSION_CODES.P) UnderlyingNetworkMode.Offline
        else UnderlyingNetworkMode.FollowSystemDefault
        private set

    private val defaultRequest = NetworkRequest.Builder()
        .addCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
        .addCapability(NetworkCapabilities.NET_CAPABILITY_NOT_VPN).build()
    private val physicalRequest = NetworkRequest.Builder()
        .addCapability(NetworkCapabilities.NET_CAPABILITY_NOT_VPN)
        .removeCapability(NetworkCapabilities.NET_CAPABILITY_NOT_RESTRICTED).build()
    private val offlineRunnable = Runnable {
        offlinePending = false
        if (resolveOnlineNetwork(null) == null) publishUnderlyingMode(UnderlyingNetworkMode.Offline)
    }

    private fun runOnObserverThread(action: () -> Unit) {
        val h = handler ?: return
        if (Looper.myLooper() == h.looper) action() else h.post(action)
    }

    private fun isNotVpn(caps: NetworkCapabilities?): Boolean =
        caps == null || caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_VPN)

    private fun ObservedNetworkState.updateCaps(caps: NetworkCapabilities) = validation.update(
        caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED),
        caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_CAPTIVE_PORTAL),
    )

    private val defaultCallback = object : ConnectivityManager.NetworkCallback() {
        override fun onAvailable(network: Network) = runOnObserverThread {
            val caps = connectivity?.getNetworkCapabilities(network)
            if (!isNotVpn(caps)) return@runOnObserverThread
            defaultInternetNetwork = network
            networkInfos.getOrPut(network, ::ObservedNetworkState).apply {
                losingMs = 0L
                connectivity?.getLinkProperties(network)?.let(::observeLink)
                if (caps != null) updateCaps(caps)
            }
            publishOnHandler(PhysicalNetworkUpdateReason.NETWORK_AVAILABLE)
        }
        override fun onLost(network: Network) = runOnObserverThread {
            if (defaultInternetNetwork == network) {
                defaultInternetNetwork = null
                publishOnHandler(PhysicalNetworkUpdateReason.NETWORK_LOST)
            }
        }
        override fun onLinkPropertiesChanged(network: Network, lp: LinkProperties) = runOnObserverThread {
            if (!isNotVpn(connectivity?.getNetworkCapabilities(network))) return@runOnObserverThread
            defaultInternetNetwork = network
            networkInfos.getOrPut(network, ::ObservedNetworkState).observeLink(lp)
            publishOnHandler(PhysicalNetworkUpdateReason.NETWORK_LINK_PROPERTIES_CHANGED)
        }
        override fun onCapabilitiesChanged(network: Network, caps: NetworkCapabilities) = runOnObserverThread {
            if (!caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_VPN)) return@runOnObserverThread
            defaultInternetNetwork = network
            networkInfos.getOrPut(network, ::ObservedNetworkState).updateCaps(caps)
            publishOnHandler(PhysicalNetworkUpdateReason.NETWORK_CAPABILITIES_CHANGED)
        }
    }

    private val physicalCallback = object : ConnectivityManager.NetworkCallback() {
        override fun onAvailable(network: Network) = runOnObserverThread {
            Phase4Mark.emit("network_callback", mapOf("callback" to "available", "network_id" to network.networkHandle))
            networkInfos.getOrPut(network, ::ObservedNetworkState).losingMs = 0L
            publishOnHandler(PhysicalNetworkUpdateReason.NETWORK_AVAILABLE)
        }
        override fun onLosing(network: Network, maxMsToLive: Int) = runOnObserverThread {
            Phase4Mark.emit("network_callback", mapOf("callback" to "losing", "network_id" to network.networkHandle))
            networkInfos[network]?.losingMs = System.currentTimeMillis() + maxMsToLive
            publishOnHandler(PhysicalNetworkUpdateReason.NETWORK_LOSING)
        }
        override fun onLost(network: Network) = runOnObserverThread {
            Phase4Mark.emit("network_callback", mapOf("callback" to "lost", "network_id" to network.networkHandle))
            networkInfos.remove(network)
            dnsUpdates.lost(network.networkHandle)
            if (defaultInternetNetwork == network) defaultInternetNetwork = null
            publishOnHandler(PhysicalNetworkUpdateReason.NETWORK_LOST)
        }
        override fun onLinkPropertiesChanged(network: Network, lp: LinkProperties) = runOnObserverThread {
            Phase4Mark.emit("network_callback", mapOf("callback" to "link_properties", "network_id" to network.networkHandle, "dns_count" to lp.dnsServers.size))
            networkInfos[network]?.observeLink(lp)
            publishOnHandler(PhysicalNetworkUpdateReason.NETWORK_LINK_PROPERTIES_CHANGED)
        }
        override fun onCapabilitiesChanged(network: Network, caps: NetworkCapabilities) = runOnObserverThread {
            Phase4Mark.emit("network_callback", mapOf("callback" to "capabilities", "network_id" to network.networkHandle))
            networkInfos[network]?.updateCaps(caps)
            publishOnHandler(PhysicalNetworkUpdateReason.NETWORK_CAPABILITIES_CHANGED)
        }
    }

    @Synchronized
    fun ensureStarted(context: Context) {
        if (!started.compareAndSet(false, true)) return
        val manager = context.applicationContext.getSystemService<ConnectivityManager>()
        connectivity = manager
        val thread = HandlerThread("NetworkObserver").apply { start() }
        handlerThread = thread
        val observerHandler = Handler(thread.looper).also { handler = it }
        if (manager == null) return
        registerCallbacks(manager, observerHandler)
        observerHandler.post {
            refreshNetworkInfosFromSystem(manager)
            publishOnHandler(PhysicalNetworkUpdateReason.OBSERVER_REGISTERED)
        }
    }

    private fun registerCallbacks(manager: ConnectivityManager, observerHandler: Handler) {
        runCatching {
            when {
                Build.VERSION.SDK_INT >= Build.VERSION_CODES.S ->
                    manager.registerBestMatchingNetworkCallback(defaultRequest, defaultCallback, observerHandler)
                Build.VERSION.SDK_INT >= Build.VERSION_CODES.P ->
                    runCatching { manager.requestNetwork(defaultRequest, defaultCallback, observerHandler) }
                        .onFailure { manager.registerDefaultNetworkCallback(defaultCallback, observerHandler) }
                Build.VERSION.SDK_INT >= Build.VERSION_CODES.O ->
                    manager.registerDefaultNetworkCallback(defaultCallback, observerHandler)
                Build.VERSION.SDK_INT >= Build.VERSION_CODES.N -> manager.registerDefaultNetworkCallback(defaultCallback)
                else -> manager.registerNetworkCallback(defaultRequest, defaultCallback)
            }
        }.onFailure { GlobalState.log("NetworkObserver default callback register failed: ${it.message}") }
        runCatching {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) manager.registerNetworkCallback(physicalRequest, physicalCallback, observerHandler)
            else manager.registerNetworkCallback(physicalRequest, physicalCallback)
        }.onFailure { GlobalState.log("NetworkObserver physical callback register failed: ${it.message}") }
    }

    fun addPhysicalListener(listener: (PhysicalNetworkSnapshot) -> Unit) { physicalListeners.add(listener) }
    fun removePhysicalListener(listener: (PhysicalNetworkSnapshot) -> Unit) { physicalListeners.remove(listener) }
    fun addUnderlyingModeListener(listener: (UnderlyingNetworkMode) -> Unit) { underlyingModeListeners.add(listener) }
    fun removeUnderlyingModeListener(listener: (UnderlyingNetworkMode) -> Unit) { underlyingModeListeners.remove(listener) }

    suspend fun refresh(reason: PhysicalNetworkUpdateReason = PhysicalNetworkUpdateReason.EXPLICIT_REFRESH): PhysicalNetworkSnapshot? {
        val observerHandler = handler ?: return latestSnapshot
        val deferred = CompletableDeferred<PhysicalNetworkSnapshot?>()
        observerHandler.post {
            connectivity?.let(::refreshNetworkInfosFromSystem)
            deferred.complete(publishOnHandler(reason))
        }
        return withTimeoutOrNull(2_000L) { deferred.await() } ?: latestSnapshot
    }

    private fun refreshNetworkInfosFromSystem(manager: ConnectivityManager) {
        val inventory = manager.allNetworks.toSet()
        networkInfos.keys.filter { it !in inventory }.forEach { dnsUpdates.lost(it.networkHandle) }
        val current = LinkedHashMap<Network, ObservedNetworkState>()
        inventory.forEach { network ->
            val caps = manager.getNetworkCapabilities(network) ?: run {
                networkInfos[network]?.let { info -> info.observeLink(null); current[network] = info }
                return@forEach
            }
            if (!caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_VPN)) {
                dnsUpdates.lost(network.networkHandle)
                return@forEach
            }
            current[network] = (networkInfos[network] ?: ObservedNetworkState()).apply {
                observeLink(manager.getLinkProperties(network))
                updateCaps(caps)
            }
        }
        networkInfos.clear()
        networkInfos.putAll(current)
        if (defaultInternetNetwork != null && defaultInternetNetwork !in networkInfos) defaultInternetNetwork = null
    }

    private fun networkTransport(network: Network): String {
        val caps = connectivity?.getNetworkCapabilities(network) ?: return "other"
        return when {
            caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) -> "wifi"
            caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) -> "ethernet"
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && caps.hasTransport(TRANSPORT_USB) -> "usb"
            caps.hasTransport(NetworkCapabilities.TRANSPORT_BLUETOOTH) -> "bluetooth"
            caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) -> "cellular"
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.VANILLA_ICE_CREAM && caps.hasTransport(TRANSPORT_SATELLITE) -> "satellite"
            else -> "other"
        }
    }

    private fun isGeneralPurposeNetwork(network: Network): Boolean =
        connectivity?.getNetworkCapabilities(network)?.let {
            it.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) && it.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_RESTRICTED)
        } ?: false

    private fun resolveOnlineNetwork(outboundPath: OutboundNetworkPath?): Network? {
        defaultInternetNetwork?.takeIf { networkInfos[it]?.isAvailable() != false && isGeneralPurposeNetwork(it) }?.let { return it }
        outboundPath?.let { path -> networkInfos.keys.firstOrNull { it.networkHandle == path.networkId }?.let { return it } }
        return networkInfos.entries.firstOrNull { (net, info) -> info.isAvailable() && isGeneralPurposeNetwork(net) }?.key
    }

    private fun updateUnderlyingMode(outboundPath: OutboundNetworkPath?) {
        val observerHandler = handler
        val online = resolveOnlineNetwork(outboundPath)
        if (online != null) {
            if (offlinePending) { observerHandler?.removeCallbacks(offlineRunnable); offlinePending = false }
            publishUnderlyingMode(if (Build.VERSION.SDK_INT <= Build.VERSION_CODES.P) UnderlyingNetworkMode.Explicit(online) else UnderlyingNetworkMode.FollowSystemDefault)
        } else if (underlyingMode != UnderlyingNetworkMode.Offline && !offlinePending && observerHandler != null) {
            offlinePending = true
            observerHandler.postDelayed(offlineRunnable, OFFLINE_DEBOUNCE_MS)
        }
    }

    private fun publishUnderlyingMode(mode: UnderlyingNetworkMode) {
        if (underlyingMode == mode) return
        underlyingMode = mode
        underlyingModeListeners.forEach { runCatching { it(mode) } }
    }

    private fun publishOnHandler(reason: PhysicalNetworkUpdateReason): PhysicalNetworkSnapshot {
        val eventGeneration = ++generation
        val physicalPrimary = networkInfos.asSequence().minByOrNull { (network, info) ->
            physicalNetworkSelectionKey(networkTransport(network), info.isAvailable(), isGeneralPurposeNetwork(network), info.ipv4List.isNotEmpty(), network.networkHandle)
        }
        val internetCandidates = networkInfos.asSequence()
            .filter { (net, info) -> info.isAvailable() && info.outboundAddresses.isNotEmpty() && isGeneralPurposeNetwork(net) }
            .map { (net, info) ->
                OutboundNetworkPath(
                    networkId = net.networkHandle,
                    transport = networkTransport(net),
                    addresses = info.outboundAddresses,
                    validation = info.validation.state,
                    interfaceName = info.interfaceName,
                    defaultGateway = info.ipv4Gateways.firstOrNull().orEmpty(),
                )
            }
        val nextPath = selectOutboundNetwork(internetCandidates, defaultInternetNetwork?.networkHandle ?: connectivity?.activeNetwork?.networkHandle)
        val dnsPrimary = if (nextPath != null) networkInfos.entries.firstOrNull { it.key.networkHandle == nextPath.networkId }
        else networkInfos.asSequence().filter { it.value.isAvailable() && isGeneralPurposeNetwork(it.key) }
            .minWithOrNull(compareBy<Map.Entry<Network, ObservedNetworkState>> { physicalNetworkRank(networkTransport(it.key), it.value.isAvailable()) }.thenBy { it.key.networkHandle })
        val dnsList = dnsPrimary?.value?.dnsList?.map { it.asSocketAddressText(53) }
        val transport = physicalPrimary?.key?.let(::networkTransport) ?: "other"
        val snapshot = PhysicalNetworkSnapshot(
            generation = eventGeneration, networkId = physicalPrimary?.key?.networkHandle, transport = transport,
            ipv4Addresses = physicalPrimary?.value?.ipv4List ?: emptyList(),
            ipv4Gateways = if (transport == "wifi") physicalPrimary?.value?.ipv4Gateways.orEmpty() else emptyList(),
            dnsServers = dnsList.orEmpty(), reason = reason,
            validation = physicalPrimary?.value?.validation?.state ?: NetworkValidationState(),
            outboundNetworkId = nextPath?.networkId, outboundAddresses = nextPath?.addresses.orEmpty(), outboundValidation = nextPath?.validation,
        )
        latestSnapshot = snapshot
        dnsUpdates.update(nextPath, dnsPrimary?.key?.networkHandle, dnsList)?.let { change ->
            Core.updateDNS(
                change.servers,
                change.networkChanged,
                change.defaultInterface,
                change.defaultGateway,
            )
            Phase4Mark.emit(
                "core_update_dns",
                mapOf(
                    "dns_count" to dnsUpdates.serverCount,
                    "dns_known" to (dnsList != null),
                    "dns_replaced" to (change.servers != null),
                    "path_changed" to change.networkChanged,
                    "default_interface_known" to change.defaultInterface.isNotEmpty(),
                ),
            )
        }
        updateUnderlyingMode(nextPath)
        physicalListeners.forEach { runCatching { it(snapshot) } }
        return snapshot
    }
}

fun InetAddress.asSocketAddressText(port: Int): String = when (this) {
    is Inet6Address -> "[${numericToTextFormat(this)}]:$port"
    is Inet4Address -> "${this.hostAddress}:$port"
    else -> throw IllegalArgumentException("Unsupported Inet type ${this.javaClass}")
}

private fun numericToTextFormat(address: Inet6Address): String {
    val src = address.address
    val sb = StringBuilder(39)
    for (i in 0 until 8) {
        sb.append(
            Integer.toHexString(
                src[i shl 1].toInt() shl 8 and 0xff00 or (src[(i shl 1) + 1].toInt() and 0xff),
            ),
        )
        if (i < 7) sb.append(":")
    }
    if (address.scopeId > 0) {
        sb.append("%")
        sb.append(address.scopeId)
    }
    return sb.toString()
}

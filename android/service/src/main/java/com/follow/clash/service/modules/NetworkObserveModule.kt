package com.follow.clash.service.modules

import android.app.Service
import android.net.ConnectivityManager
import android.net.LinkProperties
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkCapabilities.TRANSPORT_SATELLITE
import android.net.NetworkCapabilities.TRANSPORT_USB
import android.net.NetworkRequest
import android.os.Build
import androidx.core.content.getSystemService
import com.follow.clash.common.Phase4Mark
import com.follow.clash.core.Core
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.launch
import java.net.Inet4Address
import java.net.Inet6Address
import java.net.InetAddress
import java.util.concurrent.ConcurrentHashMap

private data class NetworkUpdateRequest(
    val generation: Long,
    val reason: PhysicalNetworkUpdateReason,
    val refreshFromSystem: Boolean = false,
    val completion: CompletableDeferred<PhysicalNetworkSnapshot?>? = null,
    val mutation: (() -> Unit)? = null,
)

private data class NetworkInfo(
    @Volatile var losingMs: Long = 0,
    @Volatile var dnsList: List<InetAddress> = emptyList(),
    @Volatile var ipv4List: List<String> = emptyList(),
    @Volatile var outboundAddresses: Set<String> = emptySet(),
    val validation: NetworkValidationTracker = NetworkValidationTracker(),
) {
    fun isAvailable(): Boolean = losingMs < System.currentTimeMillis()
}

class NetworkObserveModule(private val service: Service) : Module() {

    private val networkInfos = ConcurrentHashMap<Network, NetworkInfo>()
    private val connectivity by lazy {
        service.getSystemService<ConnectivityManager>()
    }
    private var preDnsList = listOf<String>()
    private val outboundPath = OutboundNetworkPathTracker()
    @Volatile private var coreDnsUpdatesEnabled = false
    private val generation = NetworkUpdateGeneration()
    private val updates = Channel<NetworkUpdateRequest>(Channel.UNLIMITED)
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private var updateJob: Job? = null
    private val refreshWaiters = mutableListOf<CompletableDeferred<PhysicalNetworkSnapshot?>>()

    // Smart Pause follows physical local-link addresses, including captive or
    // no-internet trusted LANs. DNS eligibility is filtered separately.
    private val request = NetworkRequest.Builder().apply {
        addCapability(NetworkCapabilities.NET_CAPABILITY_NOT_VPN)
        removeCapability(NetworkCapabilities.NET_CAPABILITY_NOT_RESTRICTED)
    }.build()

    private val callback = object : ConnectivityManager.NetworkCallback() {
        override fun onAvailable(network: Network) {
            Phase4Mark.emit(
                "network_callback",
                mapOf("callback" to "available", "network_id" to network.networkHandle),
            )
            enqueueNetworkUpdate(PhysicalNetworkUpdateReason.NETWORK_AVAILABLE) {
                networkInfos.getOrPut(network, ::NetworkInfo).losingMs = 0
            }
            super.onAvailable(network)
        }

        override fun onLosing(network: Network, maxMsToLive: Int) {
            Phase4Mark.emit(
                "network_callback",
                mapOf("callback" to "losing", "network_id" to network.networkHandle),
            )
            enqueueNetworkUpdate(PhysicalNetworkUpdateReason.NETWORK_LOSING) {
                networkInfos[network]?.losingMs = System.currentTimeMillis() + maxMsToLive
            }
            setUnderlyingNetworks(network)
            super.onLosing(network, maxMsToLive)
        }

        override fun onLost(network: Network) {
            Phase4Mark.emit(
                "network_callback",
                mapOf("callback" to "lost", "network_id" to network.networkHandle),
            )
            enqueueNetworkUpdate(PhysicalNetworkUpdateReason.NETWORK_LOST) {
                networkInfos.remove(network)
            }
            setUnderlyingNetworks(network)
            super.onLost(network)
        }

        override fun onLinkPropertiesChanged(network: Network, linkProperties: LinkProperties) {
            Phase4Mark.emit(
                "network_callback",
                mapOf(
                    "callback" to "link_properties",
                    "network_id" to network.networkHandle,
                    "dns_count" to linkProperties.dnsServers.size,
                ),
            )
            enqueueNetworkUpdate(PhysicalNetworkUpdateReason.NETWORK_LINK_PROPERTIES_CHANGED) {
                networkInfos.getOrPut(network, ::NetworkInfo).apply {
                    dnsList = linkProperties.dnsServers
                    ipv4List = linkProperties.linkAddresses.mapNotNull {
                        (it.address as? Inet4Address)?.hostAddress
                    }
                    outboundAddresses = linkProperties.outboundAddresses()
                }
            }
            setUnderlyingNetworks(network)
            super.onLinkPropertiesChanged(network, linkProperties)
        }

        override fun onCapabilitiesChanged(network: Network, capabilities: NetworkCapabilities) {
            Phase4Mark.emit(
                "network_callback",
                mapOf("callback" to "capabilities", "network_id" to network.networkHandle),
            )
            val validated = capabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED)
            val captivePortal = capabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_CAPTIVE_PORTAL)
            enqueueNetworkUpdate(PhysicalNetworkUpdateReason.NETWORK_CAPABILITIES_CHANGED) {
                networkInfos.getOrPut(network, ::NetworkInfo).validation.update(validated, captivePortal)
            }
            super.onCapabilitiesChanged(network, capabilities)
        }
    }


    override suspend fun onInstall() {
        updateJob = scope.launch {
            for (update in updates) {
                update.completion?.let(refreshWaiters::add)
                update.mutation?.invoke()
                if (update.refreshFromSystem) refreshNetworkInfosFromSystem()
                val snapshot = applyNetworkUpdate(update.generation, update.reason)
                if (snapshot != null) {
                    refreshWaiters.forEach { it.complete(snapshot) }
                    refreshWaiters.clear()
                }
            }
        }
        connectivity?.registerNetworkCallback(request, callback)
        PhysicalNetworkControlPlane.setRefresher(::requestPhysicalNetworkRefresh)
        requestPhysicalNetworkRefresh(PhysicalNetworkUpdateReason.OBSERVER_REGISTERED)
    }

    private fun refreshNetworkInfosFromSystem() {
        val manager = connectivity ?: return
        val current = ConcurrentHashMap<Network, NetworkInfo>()
        manager.allNetworks.forEach { network ->
            val capabilities = manager.getNetworkCapabilities(network) ?: return@forEach
            if (!capabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_VPN)) return@forEach
            val properties = manager.getLinkProperties(network)
            // Keep validation history across explicit refreshes (including app foreground).
            current[network] = (networkInfos[network] ?: NetworkInfo()).apply {
                losingMs = 0
                dnsList = properties?.dnsServers.orEmpty()
                ipv4List = properties?.linkAddresses.orEmpty().mapNotNull {
                    (it.address as? Inet4Address)?.hostAddress
                }
                outboundAddresses = properties?.outboundAddresses().orEmpty()
                validation.update(
                    capabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED),
                    capabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_CAPTIVE_PORTAL),
                )
            }
        }
        networkInfos.clear()
        networkInfos.putAll(current)
    }

    private suspend fun requestPhysicalNetworkRefresh(
        reason: PhysicalNetworkUpdateReason,
    ): PhysicalNetworkSnapshot? {
        val completion = CompletableDeferred<PhysicalNetworkSnapshot?>()
        val eventGeneration = generation.next()
        updates.send(
            NetworkUpdateRequest(
                eventGeneration,
                reason,
                refreshFromSystem = true,
                completion = completion,
            )
        )
        return completion.await()
    }

    private fun enqueueNetworkUpdate(
        reason: PhysicalNetworkUpdateReason,
        mutation: (() -> Unit)? = null,
    ) {
        Phase4Mark.emit("network_update_enqueued", mapOf("reason" to reason.name))
        updates.trySend(
            NetworkUpdateRequest(
                generation.next(),
                reason,
                mutation = mutation,
            )
        )
    }

    fun setCoreDnsUpdatesEnabled(enabled: Boolean) {
        enqueueNetworkUpdate(PhysicalNetworkUpdateReason.EXPLICIT_REFRESH) {
            if (coreDnsUpdatesEnabled == enabled) return@enqueueNetworkUpdate
            coreDnsUpdatesEnabled = enabled
            if (!enabled) {
                outboundPath.update(null)
                Core.updateDNS("".takeIf { preDnsList.isNotEmpty() }, networkChanged = true)
                preDnsList = emptyList()
                Phase4Mark.emit(
                    "core_update_dns",
                    mapOf("dns_count" to 0, "reason" to "runtime_inactive"),
                )
            }
        }
    }

    private fun networkToInt(entry: Map.Entry<Network, NetworkInfo>): Int {
        return physicalNetworkRank(networkTransport(entry.key), entry.value.isAvailable())
    }

    private fun networkTransport(network: Network): String {
        val capabilities = connectivity?.getNetworkCapabilities(network) ?: return "other"
        return when {
            capabilities.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) -> "wifi"
            capabilities.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) -> "ethernet"
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && capabilities.hasTransport(
                TRANSPORT_USB
            ) -> "usb"

            capabilities.hasTransport(NetworkCapabilities.TRANSPORT_BLUETOOTH) -> "bluetooth"
            capabilities.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) -> "cellular"
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.VANILLA_ICE_CREAM && capabilities.hasTransport(
                TRANSPORT_SATELLITE
            ) -> "satellite"

            else -> "other"
        }
    }

    private fun isGeneralPurposeNetwork(network: Network): Boolean {
        val capabilities = connectivity?.getNetworkCapabilities(network) ?: return false
        return capabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) &&
            capabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_RESTRICTED)
    }

    private fun isDnsEligible(network: Network): Boolean = isGeneralPurposeNetwork(network)

    private fun physicalSelectionKey(entry: Map.Entry<Network, NetworkInfo>) =
        physicalNetworkSelectionKey(
            transport = networkTransport(entry.key),
            available = entry.value.isAvailable(),
            generalPurpose = isGeneralPurposeNetwork(entry.key),
            hasIpv4 = entry.value.ipv4List.isNotEmpty(),
            networkHandle = entry.key.networkHandle,
        )

    private fun applyNetworkUpdate(
        eventGeneration: Long,
        updateReason: PhysicalNetworkUpdateReason,
    ): PhysicalNetworkSnapshot? {
        if (!generation.isCurrent(eventGeneration)) {
            Phase4Mark.emit("network_update_skipped", mapOf("reason" to "stale_generation"))
            return null
        }
        val physicalPrimary = networkInfos.asSequence().minByOrNull(::physicalSelectionKey)
        val internetCandidates = networkInfos.asSequence()
            .filter { (network, info) ->
                info.isAvailable() && info.outboundAddresses.isNotEmpty() &&
                    isGeneralPurposeNetwork(network)
            }
            .map { (network, info) ->
                OutboundNetworkPath(
                    network.networkHandle, networkTransport(network),
                    info.outboundAddresses, info.validation.state,
                )
            }
        val nextPath = selectOutboundNetwork(internetCandidates, connectivity?.activeNetwork?.networkHandle)
        val dnsPrimary = if (nextPath != null) {
            networkInfos.entries.firstOrNull { it.key.networkHandle == nextPath.networkId }
        } else {
            networkInfos.asSequence()
                .filter { isDnsEligible(it.key) }
                .minByOrNull { networkToInt(it) }
        }
        val dnsList = dnsPrimary?.value?.dnsList.orEmpty().map { it.asSocketAddressText(53) }
        val transport = physicalPrimary?.key?.let(::networkTransport) ?: "other"
        val snapshot = PhysicalNetworkSnapshot(
            generation = eventGeneration,
            networkId = physicalPrimary?.key?.networkHandle,
            transport = transport,
            ipv4Addresses = physicalPrimary?.value?.ipv4List ?: emptyList(),
            dnsServers = dnsList,
            reason = updateReason,
            validation = physicalPrimary?.value?.validation?.state ?: NetworkValidationState(),
            outboundNetworkId = nextPath?.networkId,
        )
        // A callback can update generation while the snapshot is assembled.
        // Never publish that stale intermediate view.
        if (!generation.isCurrent(eventGeneration)) {
            Phase4Mark.emit("network_update_skipped", mapOf("reason" to "changed_during_apply"))
            return null
        }
        Phase4Mark.emit(
            "physical_network_selected",
            mapOf(
                "network_generation" to snapshot.generation,
                "network_id" to snapshot.networkId,
                "network_type" to snapshot.transport,
                "network_known" to snapshot.isKnown,
                "ip_count" to snapshot.ipv4Addresses.size,
                "candidate_count" to networkInfos.size,
                "general_purpose" to physicalPrimary?.key?.let(::isGeneralPurposeNetwork),
                "validated" to snapshot.validation.validated,
                "captive_portal" to snapshot.validation.captivePortal,
                "validation_recovery_revision" to snapshot.validation.recoveryRevision,
            ),
        )
        if (!coreDnsUpdatesEnabled) {
            Phase4Mark.emit(
                "network_update_skipped",
                mapOf("reason" to "runtime_inactive"),
            )
        } else {
            val networkChanged = outboundPath.update(nextPath)
            val newDns = normalizeDnsServers(dnsList).takeIf { it.isNotEmpty() && it != preDnsList }
            if (newDns != null || networkChanged) {
                // Retire pooled sessions before the asynchronous connection cleanup.
                Core.updateDNS(newDns?.joinToString(","), networkChanged)
                if (newDns != null) preDnsList = newDns
                val fields = mapOf("dns_count" to preDnsList.size, "path_changed" to networkChanged)
                Phase4Mark.emit("network_update_applied", fields)
                Phase4Mark.emit("core_update_dns", fields)
            }
        }
        PhysicalNetworkControlPlane.publish(snapshot)
        return snapshot
    }

    fun setUnderlyingNetworks(network: Network) {
//        if (service is VpnService && Build.VERSION.SDK_INT in 22..28) {
//            service.setUnderlyingNetworks(arrayOf(network))
//        }
    }

    override suspend fun onUninstall() {
        PhysicalNetworkControlPlane.setRefresher(null)
        runCatching { connectivity?.unregisterNetworkCallback(callback) }
        generation.next()
        updates.close()
        updateJob?.cancelAndJoin()
        updateJob = null
        refreshWaiters.forEach { it.cancel() }
        refreshWaiters.clear()
        scope.cancel()
        networkInfos.clear()
        if (coreDnsUpdatesEnabled || preDnsList.isNotEmpty()) {
            Core.updateDNS("".takeIf { preDnsList.isNotEmpty() }, networkChanged = true)
            Phase4Mark.emit("core_update_dns", mapOf("dns_count" to 0, "reason" to "uninstall"))
        }
        outboundPath.update(null)
        coreDnsUpdatesEnabled = false
        preDnsList = emptyList()
    }
}

private fun LinkProperties.outboundAddresses(): Set<String> = linkAddresses
    .mapNotNull { it.address.takeUnless(InetAddress::isLinkLocalAddress)?.hostAddress }
    .toSet()

fun InetAddress.asSocketAddressText(port: Int): String {
    return when (this) {
        is Inet6Address -> "[${numericToTextFormat(this)}]:$port"

        is Inet4Address -> "${this.hostAddress}:$port"

        else -> throw IllegalArgumentException("Unsupported Inet type ${this.javaClass}")
    }
}

private fun numericToTextFormat(address: Inet6Address): String {
    val src = address.address
    val sb = StringBuilder(39)
    for (i in 0 until 8) {
        sb.append(
            Integer.toHexString(
                src[i shl 1].toInt() shl 8 and 0xff00 or (src[(i shl 1) + 1].toInt() and 0xff)
            )
        )
        if (i < 7) {
            sb.append(":")
        }
    }
    if (address.scopeId > 0) {
        sb.append("%")
        sb.append(address.scopeId)
    }
    return sb.toString()
}

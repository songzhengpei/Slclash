package com.follow.clash.service.modules

/** JNI distinguishes null (don't replace) from "" (replace with no servers). */
internal data class NetworkDnsUpdate(
    val servers: String?,
    val networkChanged: Boolean,
    val defaultInterface: String = "",
    val defaultGateway: String = "",
)

/** Owned by the observer queue. The DNS source may differ from the trusted LAN. */
internal class NetworkDnsUpdates {
    private val pathTracker = OutboundNetworkPathTracker()
    private var pathId: Long? = null
    // Exclude initial activation. A path restored after loss still counts.
    var hadActivePath: Boolean = false
        private set
    private var owner: Long? = null
    private var ownerLost = false
    private var pathLost = false
    private var applied: List<String>? = null
    private var appliedInterface: String = ""
    private var appliedGateway: String = ""
    val serverCount get() = applied?.size ?: 0

    // Record disappearance even when this callback's publication is coalesced
    // with another available/link-properties callback for the same handle.
    fun lost(networkId: Long) {
        if (networkId == owner) ownerLost = true
        if (networkId == pathId) pathLost = true
    }

    fun update(
        path: OutboundNetworkPath?,
        sourceId: Long?,
        servers: List<String>?,
    ): NetworkDnsUpdate? {
        val changed = pathTracker.update(path) || pathLost
        pathId = path?.networkId
        if (path != null) hadActivePath = true
        pathLost = false
        // Missing LinkProperties is not an empty server list. Only retire
        // previously installed servers on positive evidence of source loss.
        val known = servers?.let(::normalizeDnsServers)
        val next = known ?: if (ownerLost) emptyList() else null
        val replacement = next?.takeIf { it != applied }?.joinToString(",")
        if (next != null) {
            applied = next
            // Even identical DNS addresses now belong to the new network.
            owner = sourceId.takeIf { next.isNotEmpty() }
        }
        ownerLost = false
        val nextInterface = path?.interfaceName?.trim().orEmpty()
        val nextGateway = path?.defaultGateway?.trim().orEmpty()
        val routeChanged = nextInterface != appliedInterface || nextGateway != appliedGateway
        appliedInterface = nextInterface
        appliedGateway = nextGateway
        if (replacement == null && !changed && !routeChanged) return null
        return NetworkDnsUpdate(replacement, changed, nextInterface, nextGateway)
    }

    fun deactivate(): NetworkDnsUpdate {
        val clear = "".takeIf { serverCount > 0 }
        applied = null
        appliedInterface = ""
        appliedGateway = ""
        owner = null
        ownerLost = false
        pathTracker.update(null)
        pathId = null
        hadActivePath = false
        pathLost = false
        return NetworkDnsUpdate(clear, networkChanged = true, defaultInterface = "", defaultGateway = "")
    }
}

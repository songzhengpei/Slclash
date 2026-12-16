package com.follow.clash.service.modules

enum class NetworkConnectionRecoveryReason {
    NETWORK_CHANGED,
    NETWORK_RESTORED,
    ADDRESS_CHANGED,
    CAPTIVE_PORTAL_AUTHENTICATED,
    VALIDATION_RESTORED,
}

internal data class OutboundNetworkPath(
    val networkId: Long,
    val transport: String,
    val addresses: Set<String>,
    val validation: NetworkValidationState,
)

// The active Android network can be the app's VPN. Among physical Internet
// candidates, prefer the system default when it is visible, then a validated link.
internal fun selectOutboundNetwork(
    candidates: Sequence<OutboundNetworkPath>,
    defaultNetworkId: Long?,
): OutboundNetworkPath? = candidates.minWithOrNull(
    compareBy<OutboundNetworkPath> { it.networkId != defaultNetworkId }
        .thenBy { !it.validation.validated || it.validation.captivePortal }
        .thenBy { physicalNetworkRank(it.transport, available = true) }
        .thenBy { it.networkId },
)

internal class OutboundNetworkPathTracker {
    private data class ReuseKey(
        val networkId: Long,
        val addresses: Set<String>,
        val validationRevision: Long,
    )

    private var previous: ReuseKey? = null

    fun update(path: OutboundNetworkPath?): Boolean {
        val next = path?.let { ReuseKey(it.networkId, it.addresses, it.validation.recoveryRevision) }
        val changed = previous != next
        previous = next
        return changed
    }
}

data class NetworkValidationState(
    val validated: Boolean = false,
    val captivePortal: Boolean = false,
    val recoveryRevision: Long = 0,
    val recoveryReason: NetworkConnectionRecoveryReason? = null,
)

/** Updated on the observer's serial queue, including updates whose publication is coalesced. */
internal class NetworkValidationTracker {
    var state = NetworkValidationState()
        private set
    private var pendingRecovery: NetworkConnectionRecoveryReason? = null

    fun update(validated: Boolean, captivePortal: Boolean) {
        if (captivePortal) {
            pendingRecovery = NetworkConnectionRecoveryReason.CAPTIVE_PORTAL_AUTHENTICATED
        } else if (state.validated && !validated && pendingRecovery == null) {
            pendingRecovery = NetworkConnectionRecoveryReason.VALIDATION_RESTORED
        }
        val recovery = pendingRecovery.takeIf { validated && !captivePortal }
        state = NetworkValidationState(
            validated = validated,
            captivePortal = captivePortal,
            recoveryRevision = state.recoveryRevision + if (recovery != null) 1 else 0,
            recoveryReason = recovery ?: state.recoveryReason,
        )
        if (recovery != null) pendingRecovery = null
    }
}

/** Consumes path changes once; repeated capabilities/foreground notifications are harmless. */
internal class NetworkConnectionRecoveryPolicy {
    private data class Path(
        val networkId: Long,
        val addresses: Set<String>,
        val validation: NetworkValidationState,
    ) {
        fun changeFrom(old: Path?): NetworkConnectionRecoveryReason? = when {
            old == null -> null
            networkId != old.networkId -> NetworkConnectionRecoveryReason.NETWORK_CHANGED
            addresses != old.addresses -> NetworkConnectionRecoveryReason.ADDRESS_CHANGED
            validation.recoveryRevision > old.validation.recoveryRevision &&
                validation.validated && !validation.captivePortal -> validation.recoveryReason
            else -> null
        }
    }

    private var local: Path? = null
    private var outbound: Path? = null
    private var connectivityGap = false

    fun observe(
        network: PhysicalNetworkSnapshot?,
        closeConnections: Boolean,
        sessionActive: Boolean,
    ): NetworkConnectionRecoveryReason? {
        // The physical LAN can differ from the selected Internet network.
        // Only the latter has a confirmed non-link-local route on IPv6-only
        // links. An Android handle without either kind of evidence is unknown.
        val nextLocal = network?.networkId?.takeIf { network.isKnown }?.let {
            Path(it, network.ipv4Addresses.toSet(), network.validation)
        }
        val nextOutbound = network?.outboundNetworkId?.let {
            Path(it, network.outboundAddresses, network.outboundValidation ?: NetworkValidationState())
        }
        if (nextLocal == null && nextOutbound == null) {
            if (local != null || outbound != null) connectivityGap = true
            return null
        }
        // Compare like evidence whenever possible. Also catch a handover
        // directly between a local-only LAN and an IPv6-only outbound path.
        val localChange = nextLocal?.changeFrom(local ?: outbound.takeIf { nextOutbound == null })
        if (nextOutbound == null && outbound != null && local != null && localChange == null) {
            // A local-only Wi-Fi may outlive both cellular paths. Keep the
            // previous outbound identity until a replacement is confirmed.
            local = nextLocal
            connectivityGap = true
            return null
        }
        val reason = nextOutbound?.changeFrom(outbound ?: local.takeIf { nextLocal == null })
            ?: localChange
            ?: NetworkConnectionRecoveryReason.NETWORK_RESTORED.takeIf { connectivityGap }
        local = nextLocal
        outbound = nextOutbound
        connectivityGap = false
        // Consume changes while disabled/inactive too, so enabling does not disconnect healthy traffic.
        return reason.takeIf { closeConnections && sessionActive }
    }

    fun reset() {
        local = null
        outbound = null
        connectivityGap = false
    }
}

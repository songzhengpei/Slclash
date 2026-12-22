package com.follow.clash.service

import com.follow.clash.service.models.VpnOptions

// A profile switch/refresh publishes immediately, unlike settings edits that
// have a separate reconfigure and sync. Keep the interface and image together
// under the existing session lock. Older clients sent setup JSON in data.
internal suspend fun publishProfileWithIpv6(
    previous: VpnOptions?,
    data: String,
    reconfigure: suspend (VpnOptions) -> Boolean,
    publish: () -> Boolean,
    isolate: suspend () -> Unit,
): Boolean {
    val target = data.toBooleanStrictOrNull()
    if (previous?.enable != true || target == null || previous.ipv6 == target) return publish()
    // reconfigureSettings itself restores the old interface on a failed start.
    if (!reconfigure(previous.copy(ipv6 = target))) return false
    var committed = false
    try {
        committed = publish()
        return committed
    } finally {
        if (!committed && !reconfigure(previous)) isolate()
    }
}

package com.follow.clash.service

import com.follow.clash.service.models.VpnOptions
import com.google.gson.JsonParser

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
    if (previous?.enable != true) return publish()
    val legacy = data.toBooleanStrictOrNull()
    val target = if (legacy != null) previous.copy(ipv6 = legacy) else {
        if (!data.startsWith("{")) return publish()
        val json = JsonParser.parseString(data).asJsonObject
        if (!json.has("routes")) return publish()
        // The Flutter owner merges explicitly granted home prefixes into the
        // device routes. Removing a grant also needs a new TUN on profile switch.
        val routes = json.getAsJsonArray("routes").map { it.asString }
        val ipv6 = json.get("ipv6")?.takeUnless { it.isJsonNull }?.asBoolean ?: previous.ipv6
        previous.copy(ipv6 = ipv6, routeAddress = routes)
    }
    if (target == previous) return publish()
    // reconfigureSettings itself restores the old interface on a failed start.
    if (!reconfigure(target)) return false
    var committed = false
    try {
        committed = publish()
        return committed
    } finally {
        if (!committed && !reconfigure(previous)) isolate()
    }
}

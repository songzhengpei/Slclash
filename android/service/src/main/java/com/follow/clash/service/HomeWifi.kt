package com.follow.clash.service

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.wifi.WifiManager
import android.os.ParcelFileDescriptor
import java.net.Inet4Address
import java.nio.ByteBuffer

internal data class WifiIdentity(val ssid: String, val gateway: String, val prefix: Int) {
    val key get() = "$gateway/$prefix|$ssid"

    companion object {
        fun from(raw: String?, address: Inet4Address, gateway: Inet4Address, prefix: Int): WifiIdentity? {
            // Android quotes UTF-8 SSIDs. Do not equate a redacted or raw hex ID with a name.
            if (raw == null || raw.length < 3 || raw.first() != '"' || raw.last() != '"') return null
            val name = raw.substring(1, raw.lastIndex)
            if (name.isBlank() || name.any { it.isISOControl() } ||
                name.equals(WifiManager.UNKNOWN_SSID, ignoreCase = true)
            ) return null
            if (!address.isSiteLocalAddress || !gateway.isSiteLocalAddress || address == gateway) return null
            val minimum = when (gateway.address[0].toInt() and 255) {
                10 -> 8
                172 -> 12
                else -> 16
            }
            if (prefix !in minimum..30) return null
            val mask = -1 shl (32 - prefix)
            fun network(ip: Inet4Address) = ByteBuffer.wrap(ip.address).int and mask
            if (network(address) != network(gateway)) return null
            return WifiIdentity(name, gateway.hostAddress ?: return null, prefix)
        }
    }
}

object HomeWifi {
    fun permitted(context: Context) =
        context.checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED

    fun read(context: Context): Map<String, Any>? = runCatching {
        val (_, wifi) = current(context) ?: return null
        mapOf("ssid" to wifi.ssid, "gateway" to wifi.gateway, "prefix" to wifi.prefix)
    }.getOrNull()

    // No cached SSID or default-network direct fallback. Bind the actual socket
    // to the checked Network so a handover cannot move it to a different LAN.
    internal fun bind(context: Context, socket: Int, key: String): Boolean = runCatching {
        val (network, wifi) = current(context) ?: return false
        if (wifi.key != key) return false
        ParcelFileDescriptor.fromFd(socket).use { network.bindSocket(it.fileDescriptor) }
        true
    }.getOrDefault(false)

    @Suppress("DEPRECATION")
    private fun current(context: Context): Pair<Network, WifiIdentity>? {
        if (!permitted(context)) return null
        val cm = context.getSystemService(ConnectivityManager::class.java) ?: return null
        val active = cm.activeNetwork ?: return null
        val caps = cm.getNetworkCapabilities(active) ?: return null
        if (!caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) ||
            caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR)
        ) return null
        val network = cm.allNetworks.singleOrNull {
            val c = cm.getNetworkCapabilities(it) ?: return@singleOrNull false
            c.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) &&
                c.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_VPN) &&
                c.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) &&
                !c.hasCapability(NetworkCapabilities.NET_CAPABILITY_CAPTIVE_PORTAL)
        } ?: return null
        if (!caps.hasTransport(NetworkCapabilities.TRANSPORT_VPN) && network != active) return null
        val link = cm.getLinkProperties(network) ?: return null
        val gateway = link.routes.filter { it.isDefaultRoute }.mapNotNull { it.gateway as? Inet4Address }
            .distinct().singleOrNull() ?: return null
        val wifi = context.applicationContext.getSystemService(WifiManager::class.java)?.connectionInfo ?: return null
        val identity = link.linkAddresses.mapNotNull {
            val address = it.address as? Inet4Address ?: return@mapNotNull null
            WifiIdentity.from(wifi.ssid, address, gateway, it.prefixLength)
        }.singleOrNull() ?: return null
        // A VPN can retain its own handle while its underlying transport changes.
        val latest = cm.getNetworkCapabilities(active) ?: return null
        if (cm.activeNetwork != active || !latest.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) ||
            latest.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) ||
            cm.getLinkProperties(network) != link
        ) return null
        return network to identity
    }
}

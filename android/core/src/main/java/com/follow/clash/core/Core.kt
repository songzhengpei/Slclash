package com.follow.clash.core

import java.net.InetSocketAddress

data object Core {
    private external fun startTun(
        fd: Int,
        cb: TunInterface,
        stack: String,
        address: String,
        dns: String,
    ): Boolean

    external fun forceGC(
    )

    external fun updateDNS(
        dns: String?,
        networkChanged: Boolean = false,
    )

    private fun parseInetSocketAddress(address: String): InetSocketAddress {
        val value = address.trim()
        if (value.startsWith("[")) {
            val end = value.indexOf(']')
            if (end > 0) {
                val host = value.substring(1, end)
                val port = value.substringAfter("]:", "0").toIntOrNull() ?: 0
                return InetSocketAddress.createUnresolved(host, port)
            }
        }

        val index = value.lastIndexOf(':')
        if (index <= 0) {
            return InetSocketAddress.createUnresolved(value, 0)
        }

        val host = value.substring(0, index)
        val port = value.substring(index + 1).toIntOrNull() ?: 0
        return InetSocketAddress.createUnresolved(host, port)
    }

    fun startTun(
        fd: Int,
        protectSocket: (Int) -> Boolean,
        bindHomeSocket: (Int, String) -> Boolean,
        resolverProcess: (protocol: Int, source: InetSocketAddress, target: InetSocketAddress, uid: Int) -> String,
        stack: String,
        address: String,
        dns: String,
    ): Boolean {
        return startTun(
            fd,
            object : TunInterface {
                override fun protect(fd: Int): Boolean = protectSocket(fd)
                override fun bindHome(fd: Int, key: String): Boolean = bindHomeSocket(fd, key)

                override fun resolverProcess(
                    protocol: Int,
                    source: String,
                    target: String,
                    uid: Int
                ): String {
                    return resolverProcess(
                        protocol,
                        parseInetSocketAddress(source),
                        parseInetSocketAddress(target),
                        uid,
                    )
                }
            },
            stack,
            address,
            dns
        )
    }

    external fun suspended(
        suspended: Boolean,
    )

    private external fun invokeAction(
        data: String,
        cb: InvokeInterface
    )

    fun invokeAction(
        data: String,
        cb: (result: String?) -> Unit
    ) {
        invokeAction(
            data,
            object : InvokeInterface {
                override fun onResult(result: String?) {
                    cb(result)
                }
            },
        )
    }

    private external fun setEventListener(cb: InvokeInterface?)

    fun callSetEventListener(
        cb: ((result: String?) -> Unit)?
    ) {
        when (cb != null) {
            true -> setEventListener(
                object : InvokeInterface {
                    override fun onResult(result: String?) {
                        cb(result)
                    }
                },
            )

            false -> setEventListener(null)
        }
    }

    fun quickSetup(
        initParamsString: String,
        setupParamsString: String,
        cb: (result: String?) -> Unit,
    ) {
        quickSetup(
            initParamsString,
            setupParamsString,
            object : InvokeInterface {
                override fun onResult(result: String?) {
                    cb(result)
                }
            },
        )
    }

    private external fun quickSetup(
        initParamsString: String,
        setupParamsString: String,
        cb: InvokeInterface
    )

    external fun stopTun()

    external fun getTraffic(onlyStatisticsProxy: Boolean): String

    external fun getTotalTraffic(onlyStatisticsProxy: Boolean): String

    external fun getTrafficSnapshot(onlyStatisticsProxy: Boolean): String

    init {
        System.loadLibrary("core")
    }
}

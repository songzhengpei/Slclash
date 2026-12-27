package com.follow.clash.service

import com.follow.clash.common.GlobalState
import com.follow.clash.service.models.ServiceOperationResult

interface IBaseService {
    fun handleCreate() {
        GlobalState.log("Service create")
        VpnController.onServiceCreated(this)
    }

    fun handleDestroy() {
        GlobalState.log("Service destroy")
        VpnController.onServiceDestroyed(this)
    }

    suspend fun start(): ServiceOperationResult

    suspend fun stop(): ServiceOperationResult

    /**
     * Whether the service still owns the runtime resource represented by a
     * RUNNING session. For VPN mode this must mean an established TUN, not
     * merely a live Service instance.
     */
    fun isOperational(): Boolean

    /** Returns true only when the runtime resource is confirmed paused. */
    suspend fun smartStop(): Boolean = false

    suspend fun smartResume(): Boolean = true
}

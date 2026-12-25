// IRemoteInterface.aidl
package com.follow.clash.service;

import com.follow.clash.service.ICallbackInterface;
import com.follow.clash.service.IEventInterface;
import com.follow.clash.service.IResultInterface;
import com.follow.clash.service.IVoidInterface;
import com.follow.clash.service.IOperationResultInterface;
import com.follow.clash.service.models.VpnOptions;
import com.follow.clash.service.models.NotificationParams;
import com.follow.clash.service.models.SessionSnapshot;

interface IRemoteInterface {
    void invokeAction(in String data, in ICallbackInterface callback);
    void quickSetup(in String initParamsString, in String setupParamsString, in IOperationResultInterface result);
    void updateNotificationParams(in NotificationParams params);
    void startService(in VpnOptions options, in long runTime, in IOperationResultInterface result);
    void stopService(in IOperationResultInterface result);
    void clearTaskRemovalStop();
    void setEventListener(in IEventInterface event);
    long getRunTime();
    SessionSnapshot getSessionSnapshot();
    void smartStop(in IResultInterface result);
    void smartResume(long sessionId, long startedAt, in IResultInterface result);
    void setSmartStopped(boolean value);
    boolean isSmartStopped();
    void updateSmartPauseConfig(boolean enabled, in List<String> trustedNetworks, boolean closeConnections, in List<String> triggerApplications);
    void reevaluateSmartPause(in IResultInterface result);
    void settings(in String request, long deadline, in IOperationResultInterface result);
    void stopSession(long expectedSessionId, in IOperationResultInterface result);
    String getSmartPauseDiagnostics();
}

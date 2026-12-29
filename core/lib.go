//go:build cgo

package main

/*
#include <stdlib.h>
*/
import "C"

import (
	"core/platform"
	t "core/tun"
	"encoding/json"
	"errors"
	"fmt"
	"github.com/metacubex/mihomo/component/dialer"
	"github.com/metacubex/mihomo/component/process"
	"github.com/metacubex/mihomo/component/resolver"
	"github.com/metacubex/mihomo/constant"
	"github.com/metacubex/mihomo/listener/sing_tun"
	"github.com/metacubex/mihomo/log"
	"net"
	"runtime"
	"sync"
	"sync/atomic"
	"syscall"
	"unsafe"
)

var (
	eventListener     unsafe.Pointer
	eventListenerLock sync.Mutex
)

type TunHandler struct {
	listener    *sing_tun.Listener
	callback    unsafe.Pointer
	closed      atomic.Bool
	releaseOnce sync.Once
	protectMu   sync.RWMutex
	resolveMu   sync.RWMutex
}

func (th *TunHandler) start(fd int, stack, address, dns string) bool {
	runLock.Lock()
	defer runLock.Unlock()
	th.initHook()
	tunListener, err := t.Start(fd, stack, address, dns)
	if err == nil && tunListener != nil {
		log.Infoln("TUN address: %v", tunListener.Address())
		th.listener = tunListener
		return true
	}
	log.Errorln("Start TUN failed: %v", err)
	th.close()
	return false
}

func (th *TunHandler) close() {
	th.closed.Store(true)
	tunCloseTrace("callback_drain", "begin")
	th.protectMu.Lock()
	th.protectMu.Unlock()
	tunCloseTrace("callback_drain", "complete")
	// The published hook now rejects sockets while the stack finishes closing.
	if th.listener != nil {
		tunCloseTrace("listener_close", "begin")
		_ = th.listener.Close()
		tunCloseTrace("listener_close", "complete")
	}
	th.listener = nil
}

func (th *TunHandler) release() {
	if th == nil || th.callback == nil {
		return
	}
	th.resolveMu.Lock()
	th.resolveMu.Unlock()
	th.releaseOnce.Do(func() {
		tunCloseTrace("jni_release", "begin")
		releaseObject(th.callback)
		tunCloseTrace("jni_release", "complete")
	})
}

func (th *TunHandler) protectFd(fd int, protectFD func(unsafe.Pointer, int) bool) bool {
	th.protectMu.RLock()
	defer th.protectMu.RUnlock()
	if th.closed.Load() || th.callback == nil {
		return false
	}
	return protectFD(th.callback, fd)
}

func (th *TunHandler) handleProtect(conn syscall.RawConn, protectFD func(unsafe.Pointer, int) bool) error {
	th.protectMu.RLock()
	defer th.protectMu.RUnlock()

	if th.closed.Load() || th.callback == nil {
		return errTunClosed
	}

	var protected bool
	if err := conn.Control(func(fd uintptr) {
		protected = protectFD(th.callback, int(fd))
	}); err != nil {
		return err
	}
	if !protected {
		return errProtectFailed
	}
	return nil
}

func (th *TunHandler) handleResolveProcess(source, target net.Addr) string {
	th.resolveMu.RLock()
	defer th.resolveMu.RUnlock()

	if th.closed.Load() || th.callback == nil {
		return ""
	}
	var protocol int
	uid := -1
	switch source.Network() {
	case "udp", "udp4", "udp6":
		protocol = syscall.IPPROTO_UDP
	case "tcp", "tcp4", "tcp6":
		protocol = syscall.IPPROTO_TCP
	}
	if version < 29 {
		uid = platform.QuerySocketUidFromProcFs(source, target)
	}
	return resolveProcess(th.callback, protocol, source.String(), target.String(), uid)
}

func (th *TunHandler) initHook() {
	// These hooks can outlive the assignment that installed them: an outbound
	// connection may already have copied the function while a rapid VPN stop is
	// removing it. Capture this handler instead of consulting the mutable global
	// tunHandler so an old callback can only observe its own, safely drained
	// listener and JNI reference.
	dialer.SetRuntimeSocketHook(socketProtection.socketControl)
	socketProtection.activate(func(fd int) bool {
		return th.protectFd(fd, protect)
	})
	homeSocketHook.Store(homeSocketBinder(func(conn syscall.RawConn, key string) error {
		if platform.ShouldBlockConnection() {
			return errBlocked
		}
		return th.handleProtect(conn, func(cb unsafe.Pointer, fd int) bool {
			return bindHome(cb, fd, key)
		})
	}))
	process.SetRuntimePackageNameResolver(func(metadata *constant.Metadata) (string, error) {
		src, dst := metadata.RawSrcAddr, metadata.RawDstAddr
		if src == nil || dst == nil {
			return "", process.ErrInvalidNetwork
		}
		return th.handleResolveProcess(src, dst), nil
	})
}

var (
	tunLock          sync.Mutex
	tunHandler       *TunHandler
	errBlocked       = errors.New("blocked")
	errTunClosed     = errors.New("VPN socket protection: TUN session closed")
	errProtectFailed = errors.New("VPN socket protection failed")
)

func handleStopTun() {
	var closedHandler *TunHandler
	defer func() {
		if closedHandler != nil {
			closedHandler.release()
		}
	}()
	tunCloseTrace("tun_lock", "begin")
	tunLock.Lock()
	tunCloseTrace("tun_lock", "complete")
	defer tunLock.Unlock()
	runLock.Lock()
	if isRunning {
		stopListenerLocked()
	}
	runLock.Unlock()
	socketProtection.deactivate()
	closedHandler = closeTunLocked()
	clearTunHooks()
}

func clearTunHooks() {
	tunCloseTrace("remove_hooks", "begin")
	homeSocketHook.Store(homeSocketBinder(nil))
	socketProtection.deactivate()
	process.SetRuntimePackageNameResolver(nil)
	tunCloseTrace("remove_hooks", "complete")
}

func closeTunLocked() *TunHandler {
	handler := tunHandler
	tunHandler = nil
	if handler != nil {
		handler.close()
	}
	return handler
}

func handleStartTun(callback unsafe.Pointer, fd int, stack, address, dns string, owned *bool) bool {
	var stale []*TunHandler
	defer func() {
		for _, h := range stale {
			h.release()
		}
	}()
	tunLock.Lock()
	defer tunLock.Unlock()
	socketProtection.deactivate()
	if prev := closeTunLocked(); prev != nil {
		stale = append(stale, prev)
	}
	if fd <= 0 || callback == nil {
		clearTunHooks()
		if callback != nil {
			*owned = true
			releaseObject(callback)
		}
		if fd >= 0 {
			_ = syscall.Close(fd)
		}
		return false
	}
	handler := &TunHandler{
		callback: callback,
	}
	pending := handler
	defer func() {
		if pending != nil {
			*owned = true
			clearTunHooks()
			pending.close()
			stale = append(stale, pending)
		}
	}()
	if !handler.start(fd, stack, address, dns) {
		pending = nil
		clearTunHooks()
		*owned = true
		stale = append(stale, handler)
		return false
	}
	pending = nil
	*owned = true
	tunHandler = handler
	runLock.Lock()
	var listenerErr error
	if !isRunning {
		listenerErr = startListenerLocked()
	} else {
		resolver.ResetConnection()
	}
	runLock.Unlock()
	if listenerErr != nil {
		log.Errorln("Start listeners for TUN failed: %v", listenerErr)
		socketProtection.deactivate()
		if prev := closeTunLocked(); prev != nil {
			stale = append(stale, prev)
		}
		clearTunHooks()
		return false
	}
	return true
}

func (result ActionResult) send() {
	result.callback(result)
}

func nextHandle(action *Action, result ActionResult) bool {
	switch action.Method {
	case updateDnsMethod:
		data, ok := action.Data.(string)
		if !ok {
			result.error("updateDns expects a string")
			return true
		}
		handleUpdateDns(&data, false)
		result.success(true)
		return true
	}
	return false
}

func logRecoveredPanic(name string, r interface{}) {
	buf := make([]byte, 4096)
	n := runtime.Stack(buf, false)
	logError("panic in %s: %v\n%s", name, r, buf[:n])
}

func recoverCgoPanic(name string) {
	if r := recover(); r != nil {
		logRecoveredPanic(name, r)
	}
}

func recoverCgoPanicWithCleanup(name string, cleanup func()) {
	if r := recover(); r != nil {
		logRecoveredPanic(name, r)
		if cleanup != nil {
			cleanup()
		}
	}
}

//export invokeAction
func invokeAction(callback unsafe.Pointer, paramsChar *C.char) {
	owned := false
	defer recoverCgoPanicWithCleanup("invokeAction", func() {
		if !owned && callback != nil {
			releaseObject(callback)
		}
	})
	params := takeCString(paramsChar)
	var action = &Action{}
	err := json.Unmarshal([]byte(params), action)
	if err != nil {
		invokeResult(callback, err.Error())
		owned = true
		releaseObject(callback)
		return
	}
	owned = true
	go dispatchNativeAction(
		action,
		func(data string) { invokeResult(callback, data) },
		func() { releaseObject(callback) },
		actionCallbackLimit,
		handleAction,
	)
}

//export startTUN
func startTUN(callback unsafe.Pointer, fd C.int, stackChar, addressChar, dnsChar *C.char) (ok bool) {
	owned := false
	defer recoverCgoPanicWithCleanup("startTUN", func() {
		if !owned && callback != nil {
			releaseObject(callback)
		}
	})
	return handleStartTun(callback, int(fd), takeCString(stackChar), takeCString(addressChar), takeCString(dnsChar), &owned)
}

//export quickSetup
func quickSetup(callback unsafe.Pointer, initParamsChar *C.char, setupParamsChar *C.char) {
	owned := false
	defer recoverCgoPanicWithCleanup("quickSetup", func() {
		if !owned && callback != nil {
			releaseObject(callback)
		}
	})
	initParamsString := takeCString(initParamsChar)
	setupParamsString := takeCString(setupParamsChar)
	owned = true
	go func() {
		defer releaseObject(callback)
		defer func() {
			if r := recover(); r != nil {
				logRecoveredPanic("quickSetup", r)
				invokeResult(callback, fmt.Sprintf("internal panic: %v", r))
			}
		}()
		message := handleQuickSetup(initParamsString, setupParamsString)
		invokeResult(callback, message)
	}()
}

//export setEventListener
func setEventListener(listener unsafe.Pointer) {
	defer recoverCgoPanic("setEventListener")
	eventListenerLock.Lock()
	defer eventListenerLock.Unlock()
	if eventListener != nil {
		releaseObject(eventListener)
	}
	eventListener = listener
}

//export getTotalTraffic
func getTotalTraffic(onlyStatisticsProxy bool) (res *C.char) {
	defer recoverCgoPanic("getTotalTraffic")
	return C.CString(handleGetTotalTraffic(onlyStatisticsProxy))
}

//export getTraffic
func getTraffic(onlyStatisticsProxy bool) (res *C.char) {
	defer recoverCgoPanic("getTraffic")
	return C.CString(handleGetTraffic(onlyStatisticsProxy))
}

//export getTrafficSnapshot
func getTrafficSnapshot(onlyStatisticsProxy bool) (res *C.char) {
	defer recoverCgoPanic("getTrafficSnapshot")
	return C.CString(handleGetTrafficSnapshot(onlyStatisticsProxy))
}

func sendMessage(message Message) {
	eventListenerLock.Lock()
	defer eventListenerLock.Unlock()
	if eventListener == nil {
		return
	}
	sendEventResult(ActionResult{Method: messageMethod, Data: message}, func(data string) {
		invokeResult(eventListener, data)
	})
}

//export stopTun
func stopTun() {
	defer recoverCgoPanic("stopTun")
	handleStopTun()
}

//export suspend
func suspend(suspended bool) {
	defer recoverCgoPanic("suspend")
	handleSuspend(suspended)
}

//export forceGC
func forceGC() {
	defer recoverCgoPanic("forceGC")
	handleForceGC()
}

//export updateDns
func updateDns(s *C.char, networkChanged bool, defaultInterface *C.char, defaultGateway *C.char) {
	defer recoverCgoPanic("updateDns")
	var dnsValue *string
	if s != nil {
		value := takeCString(s)
		dnsValue = &value
	}
	var ifaceValue *string
	if defaultInterface != nil {
		value := takeCString(defaultInterface)
		ifaceValue = &value
	}
	var gwValue *string
	if defaultGateway != nil {
		value := takeCString(defaultGateway)
		gwValue = &value
	}
	handleUpdateDnsWithRoute(dnsValue, networkChanged, ifaceValue, gwValue)
}

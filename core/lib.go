//go:build cgo

package main

/*
#include <stdlib.h>
*/
import "C"

import (
	"context"
	"core/platform"
	t "core/tun"
	"encoding/json"
	"errors"
	"github.com/metacubex/mihomo/component/dialer"
	"github.com/metacubex/mihomo/component/process"
	"github.com/metacubex/mihomo/component/resolver"
	"github.com/metacubex/mihomo/constant"
	"github.com/metacubex/mihomo/listener/sing_tun"
	"github.com/metacubex/mihomo/log"
	"golang.org/x/sync/semaphore"
	"net"
	"sync"
	"syscall"
	"unsafe"
)

var (
	eventListener     unsafe.Pointer
	eventListenerLock sync.Mutex
)

type TunHandler struct {
	listener *sing_tun.Listener
	callback unsafe.Pointer

	limit *semaphore.Weighted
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
	tunCloseTrace("callback_drain", "begin")
	_ = th.limit.Acquire(context.Background(), tunCallbackLimit)
	callback := th.callback
	th.callback = nil
	th.limit.Release(tunCallbackLimit)
	tunCloseTrace("callback_drain", "complete")
	// The published hook now rejects sockets while the stack finishes closing.
	if th.listener != nil {
		tunCloseTrace("listener_close", "begin")
		_ = th.listener.Close()
		tunCloseTrace("listener_close", "complete")
	}
	if callback != nil {
		tunCloseTrace("jni_release", "begin")
		releaseObject(callback)
		tunCloseTrace("jni_release", "complete")
	}
	th.listener = nil
}

func (th *TunHandler) handleProtect(conn syscall.RawConn, protectFD func(unsafe.Pointer, int) bool) error {
	_ = th.limit.Acquire(context.Background(), 1)
	defer th.limit.Release(1)

	if th.callback == nil {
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
	_ = th.limit.Acquire(context.Background(), 1)
	defer th.limit.Release(1)

	if th.callback == nil {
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
	dialer.SetRuntimeSocketHook(func(network, address string, conn syscall.RawConn) error {
		if platform.ShouldBlockConnection() {
			return errBlocked
		}
		return th.handleProtect(conn, protect)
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

const tunCallbackLimit = 4

var (
	tunLock          sync.Mutex
	tunHandler       *TunHandler
	errBlocked       = errors.New("blocked")
	errTunClosed     = errors.New("VPN socket protection: TUN session closed")
	errProtectFailed = errors.New("VPN socket protection failed")
)

func handleStopTun() {
	tunCloseTrace("tun_lock", "begin")
	tunLock.Lock()
	tunCloseTrace("tun_lock", "complete")
	defer tunLock.Unlock()
	runLock.Lock()
	defer runLock.Unlock()
	if isRunning {
		stopListenerLocked()
	}
	closeTunLocked()
	clearTunHooks()
}

func clearTunHooks() {
	tunCloseTrace("remove_hooks", "begin")
	homeSocketHook.Store(homeSocketBinder(nil))
	dialer.SetRuntimeSocketHook(nil)
	process.SetRuntimePackageNameResolver(nil)
	tunCloseTrace("remove_hooks", "complete")
}

func closeTunLocked() {
	handler := tunHandler
	tunHandler = nil
	if handler != nil {
		handler.close()
	}
}

func handleStartTun(callback unsafe.Pointer, fd int, stack, address, dns string) bool {
	tunLock.Lock()
	defer tunLock.Unlock()
	closeTunLocked()
	if fd <= 0 || callback == nil {
		clearTunHooks()
		if callback != nil {
			releaseObject(callback)
		}
		if fd >= 0 {
			_ = syscall.Close(fd)
		}
		return false
	}
	handler := &TunHandler{
		callback: callback,
		limit:    semaphore.NewWeighted(tunCallbackLimit),
	}
	if !handler.start(fd, stack, address, dns) {
		clearTunHooks()
		return false
	}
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
		closeTunLocked()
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

//export invokeAction
func invokeAction(callback unsafe.Pointer, paramsChar *C.char) {
	params := takeCString(paramsChar)
	var action = &Action{}
	err := json.Unmarshal([]byte(params), action)
	if err != nil {
		invokeResult(callback, err.Error())
		releaseObject(callback)
		return
	}
	go dispatchNativeAction(
		action,
		func(data string) { invokeResult(callback, data) },
		func() { releaseObject(callback) },
		actionCallbackLimit,
		handleAction,
	)
}

//export startTUN
func startTUN(callback unsafe.Pointer, fd C.int, stackChar, addressChar, dnsChar *C.char) bool {
	return handleStartTun(callback, int(fd), takeCString(stackChar), takeCString(addressChar), takeCString(dnsChar))
}

//export quickSetup
func quickSetup(callback unsafe.Pointer, initParamsChar *C.char, setupParamsChar *C.char) {
	go func() {
		defer releaseObject(callback)
		initParamsString := takeCString(initParamsChar)
		setupParamsString := takeCString(setupParamsChar)
		message := handleQuickSetup(initParamsString, setupParamsString)
		invokeResult(callback, message)
	}()
}

//export setEventListener
func setEventListener(listener unsafe.Pointer) {
	eventListenerLock.Lock()
	defer eventListenerLock.Unlock()
	if eventListener != nil {
		releaseObject(eventListener)
	}
	eventListener = listener
}

//export getTotalTraffic
func getTotalTraffic(onlyStatisticsProxy bool) *C.char {
	return C.CString(handleGetTotalTraffic(onlyStatisticsProxy))
}

//export getTraffic
func getTraffic(onlyStatisticsProxy bool) *C.char {
	return C.CString(handleGetTraffic(onlyStatisticsProxy))
}

//export getTrafficSnapshot
func getTrafficSnapshot(onlyStatisticsProxy bool) *C.char {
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
	handleStopTun()
}

//export suspend
func suspend(suspended bool) {
	handleSuspend(suspended)
}

//export forceGC
func forceGC() {
	handleForceGC()
}

//export updateDns
func updateDns(s *C.char, networkChanged bool) {
	if s == nil {
		handleUpdateDns(nil, networkChanged)
		return
	}
	value := takeCString(s)
	handleUpdateDns(&value, networkChanged)
}

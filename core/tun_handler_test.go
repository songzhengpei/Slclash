//go:build cgo

package main

import (
	"errors"
	"net"
	"testing"
	"unsafe"

	"github.com/metacubex/mihomo/component/process"
	"github.com/metacubex/mihomo/constant"
	"golang.org/x/sync/semaphore"
)

type protectTestConn struct {
	controlErr error
}

func (c protectTestConn) Control(fn func(uintptr)) error {
	if c.controlErr != nil {
		return c.controlErr
	}
	fn(23)
	return nil
}

func (protectTestConn) Read(func(uintptr) bool) error  { panic("unexpected Read") }
func (protectTestConn) Write(func(uintptr) bool) error { panic("unexpected Write") }

func TestTunProtectReportsSocketAndAndroidFailures(t *testing.T) {
	callback := unsafe.Pointer(new(int))
	handler := &TunHandler{callback: callback, limit: semaphore.NewWeighted(tunCallbackLimit)}
	controlErr := errors.New("socket control failed")
	for _, test := range []struct {
		name       string
		controlErr error
		protected  bool
		want       error
	}{
		{name: "success", protected: true},
		{name: "Android rejected", want: errProtectFailed},
		{name: "socket control failed", controlErr: controlErr, want: controlErr},
	} {
		t.Run(test.name, func(t *testing.T) {
			called := false
			got := handler.handleProtect(protectTestConn{controlErr: test.controlErr}, func(ref unsafe.Pointer, fd int) bool {
				called = true
				if ref != callback || fd != 23 {
					t.Fatalf("protect called with callback %p and fd %d", ref, fd)
				}
				return test.protected
			})
			if !errors.Is(got, test.want) || called != (test.controlErr == nil) {
				t.Fatalf("protect returned %v (called=%v), want %v", got, called, test.want)
			}
		})
	}
}

func TestClosedTunRejectsSocketProtection(t *testing.T) {
	handler := &TunHandler{limit: semaphore.NewWeighted(tunCallbackLimit)}
	err := handler.handleProtect(protectTestConn{}, func(unsafe.Pointer, int) bool {
		t.Fatal("closed handler called Android")
		return true
	})
	if !errors.Is(err, errTunClosed) {
		t.Fatalf("protect returned %v, want %v", err, errTunClosed)
	}
}

func TestClosedTunResolverReturnsEmpty(t *testing.T) {
	handler := &TunHandler{limit: semaphore.NewWeighted(tunCallbackLimit)}
	handler.initHook()
	t.Cleanup(clearTunHooks)
	got, err := process.FindPackageName(&constant.Metadata{
		RawSrcAddr: &net.TCPAddr{},
		RawDstAddr: &net.TCPAddr{},
	})
	if err != nil {
		t.Fatalf("resolver returned an error after stop: %v", err)
	}
	if got != "" {
		t.Fatalf("resolver returned %q for a closed handler, want empty", got)
	}
}

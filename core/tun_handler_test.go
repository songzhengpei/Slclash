//go:build cgo

package main

import (
	"errors"
	"net"
	"reflect"
	"testing"
	"unsafe"

	"github.com/metacubex/mihomo/component/process"
	"github.com/metacubex/mihomo/constant"
)

type protectTestConn struct {
	fd         uintptr
	controlErr error
}

func (c protectTestConn) Control(fn func(uintptr)) error {
	if c.controlErr != nil {
		return c.controlErr
	}
	fd := c.fd
	if fd == 0 {
		fd = 23
	}
	fn(fd)
	return nil
}

func (protectTestConn) Read(func(uintptr) bool) error  { panic("unexpected Read") }
func (protectTestConn) Write(func(uintptr) bool) error { panic("unexpected Write") }

func TestTunProtectReportsSocketAndAndroidFailures(t *testing.T) {
	callback := unsafe.Pointer(new(int))
	handler := &TunHandler{callback: callback}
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
	handler := &TunHandler{}
	err := handler.handleProtect(protectTestConn{}, func(unsafe.Pointer, int) bool {
		t.Fatal("closed handler called Android")
		return true
	})
	if !errors.Is(err, errTunClosed) {
		t.Fatalf("protect returned %v, want %v", err, errTunClosed)
	}
}

func TestClosedTunResolverReturnsEmpty(t *testing.T) {
	handler := &TunHandler{}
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

func TestSocketProtectorQueuesAndReprotectsOnActivate(t *testing.T) {
	p := &socketProtector{}
	openConn := &protectTestConn{fd: 23}
	closedConn := &protectTestConn{fd: 99, controlErr: errors.New("use of closed network connection")}

	if err := p.socketControl("tcp4", "1.1.1.1:443", openConn); err != nil {
		t.Fatalf("pre-VPN socketControl failed: %v", err)
	}
	if err := p.socketControl("tcp4", "1.1.1.1:443", openConn); err != nil {
		t.Fatalf("duplicate pre-VPN socketControl failed: %v", err)
	}
	if err := p.socketControl("tcp4", "1.1.1.1:443", closedConn); err != nil {
		t.Fatalf("closed pre-VPN socketControl failed: %v", err)
	}

	var protected []int
	p.activate(func(fd int) bool {
		protected = append(protected, fd)
		return true
	})
	if !reflect.DeepEqual(protected, []int{23}) {
		t.Fatalf("activate protected %v, want [23] (closed conn must be skipped)", protected)
	}

	if err := p.socketControl("tcp4", "8.8.8.8:443", openConn); err != nil {
		t.Fatalf("active socketControl failed: %v", err)
	}
	if !reflect.DeepEqual(protected, []int{23, 23}) {
		t.Fatalf("active protected %v, want [23 23]", protected)
	}

	p.deactivate()
	if err := p.socketControl("tcp4", "8.8.8.8:443", openConn); err != nil {
		t.Fatalf("deactivated socketControl failed: %v", err)
	}
	if !reflect.DeepEqual(protected, []int{23, 23}) {
		t.Fatalf("deactivated socketControl invoked stale protect: %v", protected)
	}
}

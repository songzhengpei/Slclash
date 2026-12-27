//go:build cgo

package main

import (
	"core/platform"
	"reflect"
	"sync"
	"syscall"

	"github.com/metacubex/mihomo/component/dialer"
)

const maxPendingProtectSockets = 128

// socketProtector queues sockets opened before TUN starts and re-protects them
// once TUN activates, preventing pre-VPN DoH/WireGuard routing loops.
type socketProtector struct {
	mu      sync.RWMutex
	protect func(int) bool
	pending []syscall.RawConn
}

var socketProtection = &socketProtector{}

func init() {
	dialer.SetRuntimeSocketHook(socketProtection.socketControl)
}

func (p *socketProtector) socketControl(_, _ string, conn syscall.RawConn) error {
	if platform.ShouldBlockConnection() {
		return errBlocked
	}
	if conn == nil {
		return nil
	}
	p.mu.RLock()
	protectFn := p.protect
	if protectFn != nil {
		err := protectRawConn(conn, protectFn)
		p.mu.RUnlock()
		return err
	}
	p.mu.RUnlock()

	p.enqueue(conn)
	return nil
}

func protectRawConn(conn syscall.RawConn, protectFn func(int) bool) error {
	var protected bool
	if err := conn.Control(func(fd uintptr) {
		protected = protectFn(int(fd))
	}); err != nil {
		return err
	}
	if !protected {
		return errProtectFailed
	}
	return nil
}

func sameRawConn(a, b syscall.RawConn) bool {
	ta := reflect.TypeOf(a)
	tb := reflect.TypeOf(b)
	return ta != nil && ta == tb && ta.Comparable() && a == b
}

func (p *socketProtector) enqueue(conn syscall.RawConn) {
	p.mu.Lock()
	if protectFn := p.protect; protectFn != nil {
		p.mu.Unlock()
		_ = protectRawConn(conn, protectFn)
		return
	}
	for _, existing := range p.pending {
		if sameRawConn(existing, conn) {
			p.mu.Unlock()
			return
		}
	}
	if len(p.pending) >= maxPendingProtectSockets {
		kept := p.pending[:0]
		for _, held := range p.pending {
			if held.Control(func(uintptr) {}) == nil {
				kept = append(kept, held)
			}
		}
		p.pending = kept
		if len(p.pending) >= maxPendingProtectSockets {
			copy(p.pending, p.pending[1:])
			p.pending[len(p.pending)-1] = conn
			p.mu.Unlock()
			return
		}
	}
	p.pending = append(p.pending, conn)
	p.mu.Unlock()
}

func (p *socketProtector) activate(protectFn func(int) bool) {
	p.mu.Lock()
	p.protect = protectFn
	queued := p.pending
	p.pending = nil
	p.mu.Unlock()

	if protectFn == nil {
		return
	}
	for _, conn := range queued {
		_ = conn.Control(func(fd uintptr) {
			_ = protectFn(int(fd))
		})
	}
}

func (p *socketProtector) deactivate() {
	p.mu.Lock()
	p.protect = nil
	p.pending = nil
	p.mu.Unlock()
}

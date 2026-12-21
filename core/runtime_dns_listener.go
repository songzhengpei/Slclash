package main

import (
	"context"
	"errors"
	"sync/atomic"
	"time"

	"github.com/metacubex/mihomo/adapter/inbound"
	"github.com/metacubex/mihomo/component/resolver"
	mdns "github.com/metacubex/mihomo/dns"
	"github.com/miekg/dns"
)

// Owned by runLock. Keep the pinned DNS handlers, but bind both transports
// synchronously. Each instance holds the service it was created for.
type dnsBinding struct {
	tcp, udp *dns.Server
	ready    atomic.Bool
	workers  atomic.Int32
}

var boundDNS *dnsBinding

func (b *dnsBinding) start(s *dns.Server, handler dns.Handler) bool {
	started, done := make(chan struct{}), make(chan struct{})
	s.NotifyStartedFunc = func() { b.workers.Add(1); close(started) }
	s.Handler = dns.HandlerFunc(func(w dns.ResponseWriter, r *dns.Msg) {
		if !b.ready.Load() {
			_ = w.WriteMsg(new(dns.Msg).SetRcode(r, dns.RcodeServerFailure))
			return
		}
		handler.ServeDNS(w, r)
	})
	go func() {
		_ = s.ActivateAndServe()
		b.workers.Add(-1)
		close(done)
	}()
	select {
	case <-started:
		return true
	case <-done:
		return false
	}
}

func closeDNSBinding() {
	b := boundDNS
	if b == nil {
		return
	}
	boundDNS = nil
	b.ready.Store(false)
	ctx, cancel := context.WithTimeout(context.Background(), time.Second)
	defer cancel()
	_ = b.tcp.ShutdownContext(ctx)
	_ = b.udp.ShutdownContext(ctx)
	_ = b.tcp.Listener.Close()
	_ = b.udp.PacketConn.Close()
}

func reserveDNS() error {
	c := currentConfig.DNS
	if c == nil || !c.Enable || c.Listen == "" {
		closeDNSBinding()
		return nil
	}
	port, err := dnsListenPort(c.Listen)
	if err != nil {
		return err
	}
	// Mihomo treats port zero as disabled. net.Listen would assign random
	// and potentially different public ports for TCP and UDP.
	if port == 0 {
		closeDNSBinding()
		return nil
	}
	if boundDNS != nil && boundDNS.workers.Load() == 2 {
		return nil
	}
	closeDNSBinding()
	failed := errors.New("dns.listen did not start")
	service := resolver.CurrentDNS().DefaultService
	if service == nil {
		return failed
	}
	lc := inbound.NewListenConfig()
	lc.SetRouteMark(c.ListenRoutingMark)
	l, err := lc.Listen(context.Background(), "tcp", c.Listen)
	if err != nil {
		return failed
	}
	p, err := lc.ListenPacket(context.Background(), "udp", c.Listen)
	if err != nil {
		_ = l.Close()
		return failed
	}
	h := new(mdns.Server)
	h.SetService(service)
	b := &dnsBinding{tcp: &dns.Server{Listener: l}, udp: &dns.Server{PacketConn: p}}
	boundDNS = b
	if !b.start(b.tcp, h.TCPHandler()) || !b.start(b.udp, h.UDPHandler()) || b.workers.Load() != 2 {
		closeDNSBinding()
		return failed
	}
	return nil
}

func serveDNSBinding() {
	if boundDNS != nil && isRunning && servicesReady {
		boundDNS.ready.Store(true)
	}
}

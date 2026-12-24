// Used only by check_mihomo_patch_contracts.py with the CMFA overlay.
package main

import (
	"context"
	"net"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/metacubex/mihomo/component/dialer"
	"github.com/metacubex/mihomo/component/resolver"
	"github.com/metacubex/mihomo/dns"
	anytls "github.com/metacubex/mihomo/transport/anytls/session"
	D "github.com/miekg/dns"
)

// The DNS overlay builds only dns_handover.go. Observe its asynchronous
// notification without starting a real Tailscale session.
var homeChanges = make(chan struct{}, 16)

func homeNetworkChanged() { homeChanges <- struct{}{} }

func init() {
	// Use a real system client without Mihomo's optional public bootstrap
	// servers. An empty-list test must never send a query to the internet.
	resolver.SystemResolver = dns.NewResolver(dns.Config{
		Main: []dns.NameServer{{Net: "system"}},
	}).Resolver
}

func TestCMFAPathAndServers(t *testing.T) {
	empty := ""
	v4 := "127.0.0.1:5301"
	v6 := "[::1]:5302"
	both := v4 + "," + v6
	for _, step := range []struct {
		value   *string
		changed bool
		want    string
	}{
		{&v4, true, "udp://" + v4},
		{nil, false, "udp://" + v4}, // unchanged
		{nil, true, "udp://" + v4},  // B link properties not yet known
		{&empty, false, ""},         // B explicitly has no system DNS
		{&v6, false, "udp://" + v6},
		{&both, false, "udp://" + v4 + ",udp://" + v6},
		{&empty, true, ""}, // disconnect
		{&v4, true, "udp://" + v4},
	} {
		before, session := dialer.NetworkGeneration(), anytls.ContractNetworkEpoch()
		handleUpdateDns(step.value, step.changed)
		var delta uint64
		if step.changed {
			select {
			case <-homeChanges:
			case <-time.After(time.Second):
				t.Fatal("missing home network notification")
			}
			delta = 1
		}
		if dialer.NetworkGeneration() != before+delta || anytls.ContractNetworkEpoch() != session+delta {
			t.Fatalf("outbound epoch mismatch for %q, path changed=%v", step.want, step.changed)
		}
		if got := dns.ContractSystemDNS(); got != "system("+step.want+")" {
			t.Fatalf("system DNS = %q, want %q", got, step.want)
		}
	}
}

func serveLoopback(t *testing.T, reply byte, first func()) (string, *atomic.Int32) {
	t.Helper()
	conn, err := net.ListenPacket("udp4", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	started := make(chan struct{})
	calls := new(atomic.Int32)
	srv := &D.Server{PacketConn: conn, NotifyStartedFunc: func() { close(started) }}
	srv.Handler = D.HandlerFunc(func(w D.ResponseWriter, query *D.Msg) {
		if calls.Add(1) == 1 && first != nil {
			first()
		}
		m := new(D.Msg).SetReply(query)
		m.Answer = []D.RR{&D.A{
			Hdr: D.RR_Header{Name: query.Question[0].Name, Rrtype: D.TypeA, Class: D.ClassINET, Ttl: 300},
			A:   net.IPv4(192, 0, 2, reply),
		}}
		if err := w.WriteMsg(m); err != nil {
			t.Errorf("loopback reply: %v", err)
		}
	})
	done := make(chan error, 1)
	go func() { done <- srv.ActivateAndServe() }()
	select {
	case <-started:
	case err := <-done:
		t.Fatalf("start loopback DNS: %v", err)
	case <-time.After(3 * time.Second):
		t.Fatal("DNS startup timeout")
	}
	t.Cleanup(func() {
		if err := srv.Shutdown(); err != nil {
			t.Error(err)
		}
		if err := <-done; err != nil {
			t.Error(err)
		}
	})
	return conn.LocalAddr().String(), calls
}

func TestCMFALateAnswers(t *testing.T) {
	for _, changed := range []bool{true, false} {
		name := "servers_only"
		if changed {
			name = "handover"
		}
		t.Run(name, func(t *testing.T) {
			started, release := make(chan struct{}), make(chan struct{})
			var once sync.Once
			unblock := func() { once.Do(func() { close(release) }) }
			defer unblock()
			a, ac := serveLoopback(t, 1, func() { close(started); <-release })
			b, bc := serveLoopback(t, 2, nil)
			ctx, cancel := context.WithTimeout(context.Background(), 4*time.Second)
			defer cancel()
			lookup := func() string {
				ips, err := resolver.SystemResolver.LookupIPv4(ctx, "change.invalid")
				if err != nil || len(ips) != 1 {
					return ""
				}
				return ips[0].String()
			}
			handleUpdateDns(&a, true)
			old := make(chan string, 1)
			go func() { old <- lookup() }()
			select {
			case <-started:
			case <-ctx.Done():
				t.Fatal("A never received the first request")
			}
			handleUpdateDns(&b, changed)
			if got := lookup(); got != "192.0.2.2" {
				t.Fatalf("B joined A's in-flight request: %q", got)
			}
			unblock()
			select {
			case got := <-old:
				if got != "192.0.2.1" {
					t.Fatalf("old request = %q", got)
				}
			case <-ctx.Done():
				t.Fatal("late answer timed out")
			}
			if lookup() != "192.0.2.2" || bc.Load() != 1 {
				t.Fatal("late A answer changed B's cache")
			}
			// Inspect directly. A deliberately failing DNS query would
			// start a background retry that could race the return to A.
			key := new(D.Msg).SetQuestion("change.invalid.", D.TypeA).Question[0].String()
			if !dns.ContractSystemCache(key) {
				t.Fatal("B answer never entered the system cache")
			}
			empty := ""
			handleUpdateDns(&empty, false)
			if dns.ContractSystemDNS() != "system()" || dns.ContractSystemCache(key) {
				t.Fatal("explicit clear retained a cached answer or old resolver")
			}
			handleUpdateDns(&a, true)
			if lookup() != "192.0.2.1" || ac.Load() != 2 {
				t.Fatal("return to A did not query a fresh generation")
			}
		})
	}
}

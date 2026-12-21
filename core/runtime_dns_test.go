package main

import (
	"context"
	"fmt"
	"net"
	"net/netip"
	"sync/atomic"
	"testing"
	"time"

	"github.com/metacubex/mihomo/component/resolver"
	"github.com/miekg/dns"
)

type dnsEndpoint struct {
	address string
	ip      string
	count   atomic.Int32
}

func newDNSEndpoint(t *testing.T, ip string) *dnsEndpoint {
	t.Helper()
	c, err := net.ListenPacket("udp4", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	e := &dnsEndpoint{address: c.LocalAddr().String(), ip: ip}
	srv := &dns.Server{PacketConn: c, Handler: dns.HandlerFunc(func(w dns.ResponseWriter, q *dns.Msg) {
		e.count.Add(1)
		r := new(dns.Msg).SetReply(q)
		if len(q.Question) == 1 && q.Question[0].Qtype == dns.TypeA {
			r.Answer = []dns.RR{&dns.A{Hdr: dns.RR_Header{Name: q.Question[0].Name, Rrtype: dns.TypeA, Class: dns.ClassINET, Ttl: 90}, A: net.ParseIP(ip)}}
		}
		_ = w.WriteMsg(r)
	})}
	go func() { _ = srv.ActivateAndServe() }()
	t.Cleanup(func() { _ = srv.Shutdown() })
	return e
}

func serviceA(t *testing.T, name string) *dns.A {
	t.Helper()
	ctx, cancel := context.WithTimeout(context.Background(), 2*time.Second)
	defer cancel()
	m, err := resolver.CurrentDNS().DefaultService.ServeMsg(ctx, new(dns.Msg).SetQuestion(name+".", dns.TypeA))
	if err != nil || m == nil || len(m.Answer) != 1 {
		t.Fatalf("%s: %v, %v", name, m, err)
	}
	a, ok := m.Answer[0].(*dns.A)
	if !ok {
		t.Fatalf("%s: %v", name, m.Answer)
	}
	return a
}

func checkDNSPaths(t *testing.T) {
	main := newDNSEndpoint(t, "192.0.2.1")
	policy := newDNSEndpoint(t, "192.0.2.2")
	backup := newDNSEndpoint(t, "192.0.2.3")
	direct := newDNSEndpoint(t, "192.0.2.4")
	node := newDNSEndpoint(t, "192.0.2.5")
	defer installFixture(t, "")
	lookup := func(r resolver.Resolver, name, want string) {
		t.Helper()
		ctx, cancel := context.WithTimeout(context.Background(), 2*time.Second)
		defer cancel()
		ips, err := r.LookupIPv4(ctx, name)
		if err != nil || len(ips) != 1 || ips[0].String() != want {
			t.Errorf("%s: got %v %v, expected %s", name, ips, err, want)
		}
	}
	for _, follow := range []bool{false, true} {
		installFixture(t, fmt.Sprintf(`hosts: {local.invalid: 192.0.2.6}
dns:
  enable: true
  use-hosts: %t
  use-system-hosts: false
  default-nameserver: [127.0.0.1]
  nameserver: ["%s"]
  nameserver-policy: {"+.policy.invalid": "%s"}
  fallback: ["%s"]
  fallback-filter: {geoip: false, domain: ["+.fallback.invalid"], ipcidr: []}
  fallback-lazy-query: true
  direct-nameserver: ["%s"]
  direct-nameserver-follow-policy: %t
  proxy-server-nameserver: ["%s"]
  proxy-server-nameserver-policy: {"+.node.invalid": "%s"}
`, follow, main.address, policy.address, backup.address, direct.address, follow, node.address, backup.address))
		start := main.count.Load()
		for _, name := range []string{"ordinary.invalid", "ordinary.invalid", "local.invalid", "x.policy.invalid", "fallback.invalid", "x.fallback.invalid"} {
			want := main.ip
			switch name {
			case "local.invalid":
				if follow {
					want = "192.0.2.6"
				}
			case "x.policy.invalid":
				want = policy.ip
			case "fallback.invalid", "x.fallback.invalid":
				want = backup.ip
			}
			if got := serviceA(t, name).A.String(); got != want {
				t.Errorf("%s: got %s want %s", name, got, want)
			}
		}
		expected := int32(2)
		if follow {
			expected = 1
		}
		if got := main.count.Load() - start; got != expected {
			t.Errorf("main queries=%d, want %d", got, expected)
		}
		wantDirect := direct.ip
		if follow {
			wantDirect = policy.ip
		}
		lookup(resolver.CurrentDNS().DirectHostResolver, "x.policy.invalid", wantDirect)
		lookup(resolver.CurrentDNS().DirectHostResolver, "ordinary.invalid", direct.ip)
		lookup(resolver.CurrentDNS().ProxyServerHostResolver, "x.policy.invalid", node.ip)
		lookup(resolver.CurrentDNS().ProxyServerHostResolver, "x.node.invalid", backup.ip)
	}
}

func checkFakeIPChange(t *testing.T) {
	// Exercise both address families even on an IPv4-only host. This does not prove system IPv6 support.
	t.Setenv("SKIP_SYSTEM_IPV6_CHECK", "true")
	main := newDNSEndpoint(t, "192.0.2.1")
	defer installFixture(t, "")
	for _, persist := range []bool{false, true} {
		var old [2]netip.Addr
		for _, n := range []int{18, 19, 18} {
			prefixes := [2]string{fmt.Sprintf("198.%d.0.0/24", n), fmt.Sprintf("2001:db8:%d::/64", n)}
			sample := installFixture(t, fmt.Sprintf(`profile: {store-selected: false, store-fake-ip: %t}
ipv6: true
dns:
  enable: true
  ipv6: true
  enhanced-mode: fake-ip
  fake-ip-range: %s
  fake-ip-range6: %s
  fake-ip-ttl: 37
  fake-ip-filter: ["+.bypass.invalid"]
  use-system-hosts: false
  default-nameserver: [127.0.0.1]
  nameserver: ["%s"]
`, persist, prefixes[0], prefixes[1], main.address))
			want := "memory"
			if persist {
				want = "disk"
			}
			pools, ok := sample["fakeIpPools"].(map[string]any)
			if !ok || pools["ipv4"] != want || pools["ipv6"] != want || len(pools) != 2 {
				t.Fatalf("unexpected storage evidence %v", pools)
			}
			if got := serviceA(t, "x.bypass.invalid").A.String(); got != main.ip {
				t.Errorf("filtered got %s", got)
			}
			for i, kind := range []uint16{dns.TypeA, dns.TypeAAAA} {
				ctx, cancel := context.WithTimeout(context.Background(), 2*time.Second)
				m, err := resolver.CurrentDNS().DefaultService.ServeMsg(ctx, new(dns.Msg).SetQuestion("same.invalid.", kind))
				cancel()
				if err != nil || m == nil || len(m.Answer) != 1 {
					t.Fatalf("type %d: %v %v", kind, m, err)
				}
				rr := m.Answer[0]
				var ip net.IP
				switch a := rr.(type) {
				case *dns.A:
					ip = a.A
				case *dns.AAAA:
					ip = a.AAAA
				default:
					t.Fatalf("unexpected %v", a)
				}
				addr := netip.MustParseAddr(ip.String())
				if rr.Header().Ttl != 37 || !netip.MustParsePrefix(prefixes[i]).Contains(addr) || !resolver.IsFakeIP(addr) {
					t.Errorf("persistent=%t pool %s, answer %v", persist, prefixes[i], rr)
				}
				if host, ok := resolver.FindHostByIP(addr); !ok || host != "same.invalid" {
					t.Errorf("missing reverse mapping %v", addr)
				}
				if old[i].IsValid() {
					if _, ok := resolver.FindHostByIP(old[i]); ok || resolver.IsExistFakeIP(old[i]) {
						t.Errorf("persistent=%t retained reverse %v", persist, old[i])
					}
				}
				old[i] = addr
			}
		}
		off := installFixture(t, "")
		if off["fakeIpPools"] != nil || off["live"].(map[string]any)["dns"].(map[string]any)["enable"] != false {
			t.Fatal("disabled DNS retained active pool evidence")
		}
	}
	for _, flags := range [][2]bool{{false, true}, {true, false}} {
		sample := installFixture(t, fmt.Sprintf(`ipv6: %t
dns:
  enable: true
  ipv6: %t
  enhanced-mode: fake-ip
  fake-ip-range6: "2001:db8::/64"
  default-nameserver: [127.0.0.1]
  nameserver: ["%s"]
`, flags[0], flags[1], main.address))
		pools := sample["fakeIpPools"].(map[string]any)
		want := "absent"
		if flags[0] {
			want = "inactive"
		}
		if pools["ipv4"] != "memory" || pools["ipv6"] != want {
			t.Errorf("%v: %v", flags, pools)
		}
	}
}

func checkHostGeneration(t *testing.T) {
	const doc = "hosts: {case.invalid: '%s'}\ndns: {enable: true, use-hosts: true, nameserver: [127.0.0.1:1]}\n"
	installFixture(t, fmt.Sprintf(doc, "192.0.2.1"))
	held := resolver.CurrentDNS()
	installFixture(t, fmt.Sprintf(doc, "192.0.2.2"))
	ctx, cancel := context.WithTimeout(context.Background(), time.Second)
	defer cancel()
	for i, state := range []*resolver.DNSState{held, resolver.CurrentDNS()} {
		for _, role := range []resolver.Resolver{state.DefaultResolver, state.ProxyServerHostResolver, state.DirectHostResolver} {
			ip, err := resolver.LookupIPv4WithResolver(ctx, "case.invalid", role)
			if err != nil || len(ip) != 1 || ip[0].String() != fmt.Sprintf("192.0.2.%d", i+1) {
				t.Fatal("lookup used a different generation")
			}
		}
		m, err := state.DefaultService.ServeMsg(ctx, new(dns.Msg).SetQuestion("case.invalid.", dns.TypeA))
		if err != nil || m == nil || len(m.Answer) != 1 || m.Answer[0].(*dns.A).A.String() != fmt.Sprintf("192.0.2.%d", i+1) {
			t.Fatal("mixed hosts generations")
		}
	}
	installFixture(t, "")
}

func checkDNSListen(t *testing.T) {
	const doc = "hosts: {case.invalid: '%s'}\ndns: {enable: true, listen: '%s', use-hosts: true, nameserver: [127.0.0.1:1]}\n"
	const ip = "192.0.2.1"
	for _, off := range []string{"127.0.0.1:0", "127.0.0.1:00"} {
		sample := installFixture(t, fmt.Sprintf(doc, ip, off))
		if boundDNS != nil || sample["dnsListenerStarted"] != false || resolver.CurrentDNS().DefaultService == nil {
			t.Fatal("DNS port zero must only disable public sockets")
		}
	}
	l, _ := loopbackSocket(t)
	addr := l.Addr().String()
	checkFree := func() {
		t.Helper()
		tcp, err := net.Listen("tcp4", addr)
		if err != nil {
			t.Fatal("DNS TCP survived pause")
		}
		tcp.Close()
		udp, err := net.ListenPacket("udp4", addr)
		if err != nil {
			t.Fatal("DNS UDP survived pause")
		}
		udp.Close()
	}
	reject := func() {
		t.Helper()
		c, g, err := prepareDocument([]byte(fmt.Sprintf(doc, ip, addr)))
		if err != nil {
			t.Fatal(err)
		}
		err = installDocumentLocked(c, g, &SetupParams{}, "invalid")
		if err == nil || err.Error() != "dns.listen did not start" || activeConfigSHA != "" {
			t.Fatal("accepted occupied DNS listener")
		}
	}
	reject()
	l.Close()
	checkFree()
	held, err := net.ListenPacket("udp4", addr)
	if err != nil {
		t.Fatal(err)
	}
	reject()
	held.Close()
	checkFree()
	for i := 1; i <= 3; i++ {
		want := fmt.Sprintf("192.0.2.%d", i)
		if installFixture(t, fmt.Sprintf(doc, want, addr))["dnsListenerStarted"] != true {
			t.Fatal("missing DNS bind receipt")
		}
		for _, network := range []string{"udp", "tcp"} {
			client := dns.Client{Net: network, Timeout: 2 * time.Second}
			msg, _, err := client.Exchange(new(dns.Msg).SetQuestion("case.invalid.", dns.TypeA), addr)
			if err != nil || msg == nil || len(msg.Answer) != 1 || msg.Answer[0].(*dns.A).A.String() != want {
				t.Fatal("old DNS listener", network, i)
			}
		}
	}
	handleStopListener()
	checkFree()
	if effectiveRuntime(activeConfigSHA)["dnsListenerStarted"] != false {
		t.Fatal("paused DNS bind")
	}
	installFixture(t, fmt.Sprintf(doc, ip, addr))
	checkFree()
	if err := handleStartListener(); err != nil {
		t.Fatal(err)
	}
	if effectiveRuntime(activeConfigSHA)["dnsListenerStarted"] != true {
		t.Fatal("missing resume receipt")
	}
	installFixture(t, "")
	checkFree()
}

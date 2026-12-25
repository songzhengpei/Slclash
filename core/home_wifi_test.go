package main

import (
	"context"
	"errors"
	"net"
	"net/netip"
	"syscall"
	"testing"
	"time"

	"github.com/metacubex/mihomo/adapter/outbound"
	C "github.com/metacubex/mihomo/constant"
)

func TestHomeWifiScope(t *testing.T) {
	fake := outbound.NewDirect()
	for _, bad := range []*homeWifi{nil, {}, {"x", "100.64.0.1", 24}, {"x", "192.168.0.1", 8}, {"", "192.168.0.1", 24}} {
		if bad.wrap(fake) != fake {
			t.Fatal("invalid identity activated")
		}
	}
	w := (&homeWifi{"家里的 Wi-Fi", "192.168.100.1", 24}).wrap(fake).(*wifiOutbound)
	if w.key != "192.168.100.1/24|家里的 Wi-Fi" {
		t.Fatal("wrong JNI key")
	}
	_, graph, err := prepareDocument(testHomeDocument(t, []string{"192.168.0.0/16", "100.101.102.103", "fd7a:115c:a1e0::7", "nas.home.ts.net"}))
	if err != nil {
		t.Fatal(err)
	}
	h := graph.home
	h.live = &homeSession{proxy: w}
	for ip, want := range map[string]bool{"192.168.100.1": true, "192.168.100.255": true, "192.168.99.1": false, "100.101.102.103": false, "fd7a:115c:a1e0::7": false} {
		m := &C.Metadata{DstIP: netip.MustParseAddr(ip)}
		if h.active(m) != w || w.local(m) != want {
			t.Fatalf("wrong route for %v", ip)
		}
	}
	m := &C.Metadata{Host: "nas.home.ts.net", DstIP: netip.MustParseAddr("192.168.100.1")}
	if h.active(m) != w || w.local(m) {
		t.Fatal("MagicDNS took LAN path")
	}
	m.Host = ""
	h.nets = []netip.Prefix{netip.MustParsePrefix("192.168.100.10/32")}
	if h.active(m) != nil {
		t.Fatal("unselected LAN target escaped")
	}
}

func TestHomeWifiSocketBinding(t *testing.T) {
	ctx, cancel := context.WithTimeout(context.Background(), 3*time.Second)
	defer cancel()
	fake := &testHomeService{Base: outbound.NewBase(outbound.BaseOption{Name: "ts", Type: C.Tailscale}), called: make(chan C.Metadata, 2)}
	w := (&homeWifi{"Wi-Fi", "192.168.100.1", 24}).wrap(fake).(*wifiOutbound)
	old, _ := homeSocketHook.Load().(homeSocketBinder)
	defer homeSocketHook.Store(old)
	var permit bool
	homeSocketHook.Store(homeSocketBinder(func(_ syscall.RawConn, key string) error {
		if key != w.key || !permit {
			return errors.New("unknown network")
		}
		return nil
	}))
	m := &C.Metadata{DstIP: netip.MustParseAddr("192.168.100.1"), DstPort: 80}
	c, err := w.DialContext(ctx, m)
	if err != nil || len(fake.called) != 1 {
		t.Fatal("failed verification must use Tailscale", err)
	}
	c.Close()
	// Use local sockets only, without trusting loopback in saved settings.
	permit = true
	l, err := net.Listen("tcp4", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	defer l.Close()
	w.network = netip.MustParsePrefix("127.0.0.0/8")
	m.DstIP = netip.MustParseAddr("127.0.0.1")
	m.DstPort = uint16(l.Addr().(*net.TCPAddr).Port)
	c, err = w.DialContext(ctx, m)
	if err != nil || len(fake.called) != 1 {
		t.Fatal("verified TCP did not use local socket", err)
	}
	c.Close()
	pc, err := w.ListenPacketContext(ctx, m)
	if err != nil {
		t.Fatal(err)
	}
	defer pc.Close()
	if _, err = pc.WriteTo([]byte("test"), &net.UDPAddr{IP: net.ParseIP("127.0.0.2"), Port: 80}); !errors.Is(err, errHome) {
		t.Fatal("UDP mapping accepted another IP", err)
	}
}

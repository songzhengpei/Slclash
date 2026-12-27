package tun

import (
	"net"
	"net/netip"
	"testing"
	"time"

	"github.com/metacubex/mihomo/common/utils"
	"github.com/metacubex/mihomo/component/proxydialer"
	"github.com/metacubex/mihomo/constant"
	"github.com/metacubex/mihomo/constant/provider"
)

type tcpCall struct {
	conn     net.Conn
	metadata *constant.Metadata
}

type fakeTunTunnel struct {
	tcpCalls []tcpCall
}

func (f *fakeTunTunnel) HandleTCPConn(conn net.Conn, metadata *constant.Metadata) {
	f.tcpCalls = append(f.tcpCalls, tcpCall{conn: conn, metadata: metadata})
}

func (f *fakeTunTunnel) HandleUDPPacket(constant.UDPPacket, *constant.Metadata) {}

func (f *fakeTunTunnel) NatTable() constant.NatTable { return nil }

func (f *fakeTunTunnel) Proxies() map[string]constant.Proxy { return nil }

func (f *fakeTunTunnel) Providers() map[string]provider.ProxyProvider { return nil }

func (f *fakeTunTunnel) RuleProviders() map[string]provider.RuleProvider { return nil }

func (f *fakeTunTunnel) RuleUpdateCallback() *utils.Callback[provider.RuleProvider] { return nil }

type fakeConn struct {
	closed bool
}

func (c *fakeConn) Read([]byte) (int, error)         { return 0, net.ErrClosed }
func (c *fakeConn) Write(b []byte) (int, error)      { return len(b), nil }
func (c *fakeConn) Close() error                     { c.closed = true; return nil }
func (c *fakeConn) LocalAddr() net.Addr              { return &net.TCPAddr{} }
func (c *fakeConn) RemoteAddr() net.Addr             { return &net.TCPAddr{} }
func (c *fakeConn) SetDeadline(time.Time) error      { return nil }
func (c *fakeConn) SetReadDeadline(time.Time) error  { return nil }
func (c *fakeConn) SetWriteDeadline(time.Time) error { return nil }

func TestWrapPrivateDnsTunnelInterfaces(t *testing.T) {
	fake := &fakeTunTunnel{}
	wrapped := wrapPrivateDnsTunnel(fake, "0.0.0.0,172.19.0.2")

	if _, ok := wrapped.(constant.Tunnel); !ok {
		t.Fatal("wrapped tunnel does not implement constant.Tunnel")
	}
	if _, ok := wrapped.(provider.Tunnel); !ok {
		t.Fatal("wrapped tunnel does not implement provider.Tunnel")
	}
	if _, ok := wrapped.(proxydialer.Tunnel); !ok {
		t.Fatal("wrapped tunnel does not implement proxydialer.Tunnel")
	}
}

func TestPrivateDnsTunnelDropsDoTAndForwardsOtherTraffic(t *testing.T) {
	fake := &fakeTunTunnel{}
	wrapped := wrapPrivateDnsTunnel(fake, "0.0.0.0,172.19.0.2")

	dotToDns := &fakeConn{}
	wrapped.HandleTCPConn(dotToDns, &constant.Metadata{
		DstIP:   netip.MustParseAddr("172.19.0.2"),
		DstPort: 853,
	})
	if !dotToDns.closed {
		t.Fatal("expected TCP:853 to configured DNS address to be closed")
	}
	if len(fake.tcpCalls) != 0 {
		t.Fatalf("expected TCP:853 to configured DNS address not to be forwarded, got %d calls", len(fake.tcpCalls))
	}

	dnsPort53 := &fakeConn{}
	wrapped.HandleTCPConn(dnsPort53, &constant.Metadata{
		DstIP:   netip.MustParseAddr("172.19.0.2"),
		DstPort: 53,
	})
	if dnsPort53.closed {
		t.Fatal("expected TCP:53 to configured DNS address not to be closed")
	}

	dotToPublic := &fakeConn{}
	wrapped.HandleTCPConn(dotToPublic, &constant.Metadata{
		DstIP:   netip.MustParseAddr("1.1.1.1"),
		DstPort: 853,
	})
	if dotToPublic.closed {
		t.Fatal("expected TCP:853 to public DNS address not to be closed")
	}

	if len(fake.tcpCalls) != 2 {
		t.Fatalf("expected 2 forwarded TCP connections, got %d", len(fake.tcpCalls))
	}
}

func TestWrapPrivateDnsTunnelEmptyOrUnspecifiedReturnsBase(t *testing.T) {
	fake := &fakeTunTunnel{}
	for _, dns := range []string{"", "0.0.0.0,::"} {
		got := wrapPrivateDnsTunnel(fake, dns)
		if got != fake {
			t.Fatalf("wrapPrivateDnsTunnel(%q) returned wrapper instead of base tunnel", dns)
		}
	}
}

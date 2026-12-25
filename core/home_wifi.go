package main

import (
	"context"
	"errors"
	"net"
	"net/netip"
	"strings"
	"sync/atomic"
	"syscall"

	"github.com/metacubex/mihomo/adapter/outbound"
	C "github.com/metacubex/mihomo/constant"
)

// The TUN owner verifies the current Wi-Fi and binds the socket to that
// physical Network before any packet leaves. Never use an unbound DIRECT.
type homeSocketBinder func(syscall.RawConn, string) error

var homeSocketHook atomic.Value
var errNotHome = errors.New("home Wi-Fi unavailable")

type homeWifi struct {
	SSID    string
	Gateway string
	Prefix  int
}

type wifiOutbound struct {
	C.ProxyAdapter
	network netip.Prefix
	key     string
	direct  *outbound.Direct
}

func (w *homeWifi) wrap(ts C.ProxyAdapter) C.ProxyAdapter {
	if w == nil || strings.TrimSpace(w.SSID) == "" || strings.ContainsRune(w.SSID, 0) {
		return ts
	}
	gw, err := netip.ParseAddr(w.Gateway)
	if err != nil || !gw.Is4() || !gw.IsPrivate() || w.Prefix < 1 || w.Prefix > 30 {
		return ts
	}
	p := netip.PrefixFrom(gw, w.Prefix)
	if _, ok := homePrefix(p.Masked().String()); !ok {
		return ts
	}
	return &wifiOutbound{ts, p.Masked(), p.String() + "|" + w.SSID, outbound.NewDirect()}
}

// homeAdapter.allowed already checked the user's targets. This additional
// intersection keeps remote subnets, MagicDNS and tailnet IPs on Tailscale.
func (w *wifiOutbound) local(m *C.Metadata) bool {
	return m.Host == "" && w.network.Contains(m.DstIP)
}

func (w *wifiOutbound) bind(_, _ string, conn syscall.RawConn) error {
	bind, _ := homeSocketHook.Load().(homeSocketBinder)
	if bind == nil || bind(conn, w.key) != nil {
		return errNotHome
	}
	return nil
}

func (w *wifiOutbound) DialContext(ctx context.Context, m *C.Metadata) (C.Conn, error) {
	if w.local(m) {
		d := net.Dialer{Control: w.bind}
		conn, err := d.DialContext(ctx, "tcp4", m.AddrPort().String())
		if err == nil {
			return outbound.NewConn(conn, w.direct), nil
		}
		if !errors.Is(err, errNotHome) {
			return nil, err
		}
	}
	return w.ProxyAdapter.DialContext(ctx, m)
}

func (w *wifiOutbound) ListenPacketContext(ctx context.Context, m *C.Metadata) (C.PacketConn, error) {
	if w.local(m) {
		lc := net.ListenConfig{Control: w.bind}
		conn, err := lc.ListenPacket(ctx, "udp4", ":0")
		if err == nil {
			return outbound.NewPacketConn(&homePacket{conn, m.DstIP}, w.direct), nil
		}
		if !errors.Is(err, errNotHome) {
			return nil, err
		}
	}
	return w.ProxyAdapter.ListenPacketContext(ctx, m)
}

// UDP mappings may be reused by a client for a different destination.
type homePacket struct {
	net.PacketConn
	ip netip.Addr
}

func (p *homePacket) WriteTo(data []byte, addr net.Addr) (int, error) {
	dst, ok := addr.(*net.UDPAddr)
	if !ok || dst.AddrPort().Addr().Unmap() != p.ip {
		return 0, errHome
	}
	return p.PacketConn.WriteTo(data, addr)
}

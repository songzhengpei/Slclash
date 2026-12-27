package tun

import (
	"net"
	"net/netip"
	"strings"

	"github.com/metacubex/mihomo/component/proxydialer"
	"github.com/metacubex/mihomo/constant"
	"github.com/metacubex/mihomo/constant/provider"
)

type tunTunnel interface {
	provider.Tunnel
	proxydialer.Tunnel
}

type privateDnsTunnel struct {
	tunTunnel
	dnsAddrs map[netip.Addr]struct{}
}

var (
	_ constant.Tunnel    = (*privateDnsTunnel)(nil)
	_ provider.Tunnel    = (*privateDnsTunnel)(nil)
	_ proxydialer.Tunnel = (*privateDnsTunnel)(nil)
)

func (t *privateDnsTunnel) HandleTCPConn(conn net.Conn, metadata *constant.Metadata) {
	if metadata != nil && metadata.DstPort == 853 && metadata.DstIP.IsValid() {
		if _, ok := t.dnsAddrs[metadata.DstIP.Unmap()]; ok {
			if conn != nil {
				_ = conn.Close()
			}
			return
		}
	}
	t.tunTunnel.HandleTCPConn(conn, metadata)
}

func parseDNSAddrs(dns string) map[netip.Addr]struct{} {
	addrs := make(map[netip.Addr]struct{})
	for _, raw := range strings.Split(dns, ",") {
		raw = strings.TrimSpace(raw)
		if raw == "" {
			continue
		}
		if addr, err := netip.ParseAddr(raw); err == nil && !addr.IsUnspecified() {
			addrs[addr.Unmap()] = struct{}{}
		}
	}
	return addrs
}

func wrapPrivateDnsTunnel(base tunTunnel, dns string) constant.Tunnel {
	dnsAddrs := parseDNSAddrs(dns)
	if len(dnsAddrs) == 0 {
		return base
	}
	return &privateDnsTunnel{
		tunTunnel: base,
		dnsAddrs:  dnsAddrs,
	}
}

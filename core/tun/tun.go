//go:build android && cgo

package tun

import "C"
import (
	"net"
	"net/netip"
	"strings"
	"syscall"

	"github.com/metacubex/mihomo/constant"
	"github.com/metacubex/mihomo/listener/sing_tun"
	"github.com/metacubex/mihomo/log"
	"github.com/metacubex/mihomo/tunnel"
)

type privateDnsTunnel struct {
	constant.Tunnel
	dnsAddrs map[netip.Addr]struct{}
}

func (t *privateDnsTunnel) HandleTCPConn(conn net.Conn, metadata *constant.Metadata) {
	if metadata != nil && metadata.DstPort == 853 && metadata.DstIP.IsValid() {
		if _, ok := t.dnsAddrs[metadata.DstIP.Unmap()]; ok {
			if conn != nil {
				_ = conn.Close()
			}
			return
		}
	}
	t.Tunnel.HandleTCPConn(conn, metadata)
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

func Start(fd int, stack string, address, dns string) (listener *sing_tun.Listener, err error) {
	ownsFD := true
	defer func() {
		if err != nil && ownsFD {
			_ = syscall.Close(fd)
		}
	}()

	options, err := androidTunOptions(fd, stack, address, dns)
	if err != nil {
		log.Errorln("TUN:", err)
		return nil, err
	}

	tunHandler := constant.Tunnel(tunnel.Tunnel)
	if dnsAddrs := parseDNSAddrs(dns); len(dnsAddrs) > 0 {
		tunHandler = &privateDnsTunnel{
			Tunnel:   tunnel.Tunnel,
			dnsAddrs: dnsAddrs,
		}
	}
	listener, err = sing_tun.New(options, tunHandler)

	if err != nil {
		log.Errorln("TUN:", err)
		return nil, err
	}

	ownsFD = false
	return listener, nil
}

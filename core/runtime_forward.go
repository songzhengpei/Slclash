package main

import (
	"fmt"
	"io"
	"net"
	"strconv"
	"strings"

	"github.com/metacubex/mihomo/config"
	ss "github.com/metacubex/mihomo/listener/shadowsocks"
	vm "github.com/metacubex/mihomo/listener/sing_vmess"

	"github.com/metacubex/mihomo/adapter/inbound"
	LC "github.com/metacubex/mihomo/listener/config"
	forward "github.com/metacubex/mihomo/listener/tunnel"
	"github.com/metacubex/mihomo/transport/socks5"
	"github.com/metacubex/mihomo/tunnel"
)

// PatchTunnel logs failures and returns no ownership information. Use its
// original TCP and UDP constructors and keep their successful handles under
// runLock. Struct keys preserve proxy names containing slashes.
type forwardKey struct{ network, address, target, proxy string }

var activeForwards = map[forwardKey]io.Closer{}

func forwardEndpoint(value string, target bool) bool {
	host, port, err := net.SplitHostPort(value)
	n, numErr := strconv.Atoi(port)
	return err == nil && numErr == nil && n > 0 && n <= 65535 && (!target || host != "" && socks5.ParseAddr(value) != nil)
}

// The URL parsers accept relative paths. Passing their empty Host to
// net.Listen would open a wildcard listener on a random port.
func invalidBindings(c *config.RawConfig) string {
	valid := func(value string) bool {
		seen := map[string]bool{}
		for _, addr := range strings.Split(value, ",") {
			if seen[addr] || !forwardEndpoint(addr, false) {
				return false
			}
			seen[addr] = true
		}
		return true
	}
	if c.ShadowSocksConfig != "" {
		addr, _, _, err := ss.ParseSSURL(c.ShadowSocksConfig)
		if err != nil || !valid(addr) {
			return "ss-config"
		}
	}
	if c.VmessConfig != "" {
		addr, _, _, err := vm.ParseVmessURL(c.VmessConfig)
		if err != nil || !valid(addr) {
			return "vmess-config"
		}
	}
	if c.TuicServer.Enable && !valid(c.TuicServer.Listen) {
		return "tuic-server.listen"
	}
	return invalidForward(c.Tunnels)
}

func invalidForward(rows []LC.Tunnel) string {
	for i, row := range rows {
		if len(row.Network) == 0 {
			return fmt.Sprintf("tunnels[%d].network", i)
		}
		for _, n := range row.Network {
			if n != "tcp" && n != "udp" {
				return fmt.Sprintf("tunnels[%d].network", i)
			}
		}
		if !forwardEndpoint(row.Address, false) {
			return fmt.Sprintf("tunnels[%d].address", i)
		}
		// Mihomo binds before parsing the target. Validate it before any bind.
		if !forwardEndpoint(row.Target, true) {
			return fmt.Sprintf("tunnels[%d].target", i)
		}
	}
	return ""
}

func releaseForwards(next []LC.Tunnel) {
	if len(activeForwards) == 0 {
		return
	}
	keep := make(map[forwardKey]bool)
	for _, row := range next {
		for _, n := range row.Network {
			keep[forwardKey{n, row.Address, row.Target, row.Proxy}] = true
		}
	}
	for key, l := range activeForwards {
		if !keep[key] {
			_ = l.Close()
			delete(activeForwards, key)
		}
	}
}

func startForwards(rows []LC.Tunnel) error {
	if reason := invalidForward(rows); reason != "" {
		return fmt.Errorf("%s", reason)
	}
	releaseForwards(rows)
	lc := inbound.NewListenConfig()
	var added []forwardKey
	for i, row := range rows {
		for _, n := range row.Network {
			key := forwardKey{n, row.Address, row.Target, row.Proxy}
			if activeForwards[key] != nil {
				continue
			}
			var l io.Closer
			var err error
			if n == "tcp" {
				l, err = forward.New(row.Address, row.Target, row.Proxy, lc, tunnel.Tunnel)
			} else {
				l, err = forward.NewUDP(row.Address, row.Target, row.Proxy, lc, tunnel.Tunnel)
			}
			if err != nil {
				for _, k := range added {
					_ = activeForwards[k].Close()
					delete(activeForwards, k)
				}
				return fmt.Errorf("tunnels[%d].%s did not start", i, n)
			}
			added = append(added, key)
			activeForwards[key] = l
		}
	}
	return nil
}

func forwardReadings(rows []LC.Tunnel) []bool {
	if len(rows) == 0 || len(rows) > 512 {
		return nil
	}
	out := make([]bool, len(rows))
	for i, row := range rows {
		out[i] = len(row.Network) > 0
		for _, n := range row.Network {
			if activeForwards[forwardKey{n, row.Address, row.Target, row.Proxy}] == nil {
				out[i] = false
			}
		}
	}
	return out
}

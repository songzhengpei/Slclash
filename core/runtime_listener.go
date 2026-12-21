package main

import (
	"context"
	"fmt"
	"net"
	"reflect"
	"strings"

	"github.com/metacubex/mihomo/config"
	C "github.com/metacubex/mihomo/constant"
	"github.com/metacubex/mihomo/listener"
	IN "github.com/metacubex/mihomo/listener/inbound"
	"github.com/metacubex/mihomo/tunnel"
)

// PatchInboundListeners logs Listen errors and returns nothing. Observe the
// actual call instead of probing a port which could belong to another app.
// Accessed synchronously under runLock, including stop and hot updates.
type observedInbound struct {
	C.InboundListener
	started bool
}

// A multi-address constructor can start serving its first socket before
// asking for the next one. Reserve the entire range using the original
// dialer (including routing marks), then hand the actual sockets to Mihomo.
// Closing probe sockets and rebinding would leave a race. TLS setup can
// also fail after bind and before a listener object is returned.
type inboundAttempt struct {
	C.InboundListenConfig
	addresses []string
	dual      bool
	tcp       map[string]net.Listener
	udp       map[string]net.PacketConn
}

func (a *inboundAttempt) reserveTCP(ctx context.Context, network string) error {
	a.tcp = make(map[string]net.Listener)
	for _, addr := range a.addresses {
		l, err := a.InboundListenConfig.Listen(ctx, network, addr)
		if err != nil {
			return err
		}
		a.tcp[addr] = l
	}
	return nil
}

func (a *inboundAttempt) Listen(ctx context.Context, network, address string) (net.Listener, error) {
	if a.tcp == nil {
		if err := a.reserveTCP(ctx, network); err != nil {
			return nil, err
		}
	}
	if l := a.tcp[address]; l != nil {
		return l, nil
	}
	return nil, fmt.Errorf("unexpected TCP listener address")
}

func (a *inboundAttempt) ListenPacket(ctx context.Context, network, address string) (net.PacketConn, error) {
	if a.udp == nil {
		// Shadowsocks starts its UDP workers before requesting TCP.
		if a.dual && a.tcp == nil {
			if err := a.reserveTCP(ctx, "tcp"); err != nil {
				return nil, err
			}
		}
		a.udp = make(map[string]net.PacketConn)
		for _, addr := range a.addresses {
			l, err := a.InboundListenConfig.ListenPacket(ctx, network, addr)
			if err != nil {
				return nil, err
			}
			a.udp[addr] = l
		}
	}
	if l := a.udp[address]; l != nil {
		return l, nil
	}
	return nil, fmt.Errorf("unexpected UDP listener address")
}

func trackBind(l C.InboundListener) func(bool) {
	var base *IN.BaseOption
	var dual bool
	switch c := l.Config().(type) {
	case *IN.HTTPOption:
		base = &c.BaseOption
	case *IN.SocksOption:
		base = &c.BaseOption
	case *IN.MixedOption:
		base = &c.BaseOption
	case *IN.VlessOption:
		base = &c.BaseOption
	case *IN.VmessOption:
		base = &c.BaseOption
	case *IN.TrojanOption:
		base = &c.BaseOption
	case *IN.AnyTLSOption:
		base = &c.BaseOption
	case *IN.ShadowSocksOption:
		base = &c.BaseOption
		dual = !c.KcpTun.Enable
	case *IN.SnellOption:
		base = &c.BaseOption
	case *IN.ShadowQuicOption:
		base = &c.BaseOption
	case *IN.Hysteria2Option:
		base = &c.BaseOption
	case *IN.Hysteria2RealmServerOption:
		base = &c.BaseOption
	case *IN.TuicOption:
		base = &c.BaseOption
	case *IN.SudokuOption:
		base = &c.BaseOption
	default:
		return func(bool) {}
	}
	saved := base.ListenConfigForAPI
	attempt := &inboundAttempt{InboundListenConfig: base.ListenConfig(), addresses: strings.Split(l.RawAddress(), ","), dual: dual}
	base.ListenConfigForAPI = attempt
	return func(ok bool) {
		base.ListenConfigForAPI = saved
		if !ok {
			for _, sock := range attempt.tcp {
				_ = sock.Close()
			}
			for _, sock := range attempt.udp {
				_ = sock.Close()
			}
		}
	}
}

func (l *observedInbound) Listen(t C.Tunnel) error {
	finish := trackBind(l.InboundListener)
	err := l.InboundListener.Listen(t)
	l.started = err == nil
	if err != nil {
		// These multi-socket implementations append successful binds before
		// attempting the next address or UDP. Other listeners may have a nil
		// server on error and must not be closed unless Listen succeeded.
		switch l.InboundListener.(type) {
		case *IN.HTTP, *IN.Socks, *IN.Mixed, *IN.Redir, *IN.TProxy, *IN.Tunnel, *IN.Sudoku:
			_ = l.InboundListener.Close()
		}
	}
	finish(l.started)
	return err
}

func (l *observedInbound) Close() error {
	if !l.started {
		return nil
	}
	l.started = false
	return l.InboundListener.Close()
}

func observeInbounds(next *config.Config) {
	// The executor also updates top-level forwards after named inbounds.
	if currentConfig != nil && len(currentConfig.Tunnels) > 0 && !reflect.DeepEqual(currentConfig.Tunnels, next.Tunnels) {
		listener.PatchTunnel(nil, tunnel.Tunnel)
	}
	keep := map[string]C.InboundListener{}
	for name, entry := range next.Listeners {
		if currentConfig != nil {
			if old, ok := currentConfig.Listeners[name].(*observedInbound); ok && old.started &&
				reflect.TypeOf(old.InboundListener) == reflect.TypeOf(entry) && old.Config().Equal(entry.Config()) {
				keep[name] = old
				next.Listeners[name] = old
				continue
			}
		}
		next.Listeners[name] = &observedInbound{InboundListener: entry}
	}
	// The kernel leaves a closed instance in its registry when a replacement
	// fails. Evict changed and removed instances first, so rollback must open
	// their sockets again and a rename can reuse the previous port.
	if currentConfig != nil && len(currentConfig.Listeners) > len(keep) {
		listener.PatchInboundListeners(keep, tunnel.Tunnel, true)
	}
}

func checkInbounds(cfg *config.Config, names []string) error {
	for i, name := range names {
		if l, ok := cfg.Listeners[name].(*observedInbound); !ok || !l.started {
			return fmt.Errorf("listeners[%d] did not start", i)
		}
	}
	return nil
}

func inboundReadings(cfg *config.Config, names []string) []bool {
	if len(names) == 0 || len(names) > 512 || len(names) != len(cfg.Listeners) {
		return nil
	}
	out := make([]bool, len(names))
	for i, name := range names {
		l, ok := cfg.Listeners[name].(*observedInbound)
		if !ok {
			return nil
		}
		out[i] = l.started
	}
	return out
}

// Mihomo starts named inbounds before releasing its old standard ports.
// Free only superseded bindings first so a port can move between these
// two kinds of listeners in either direction (including during rollback).
func releaseChangedPorts(next *config.General) {
	if currentConfig == nil {
		return
	}
	old := currentConfig.General
	rebound := old.AllowLan != next.AllowLan || old.BindAddress != next.BindAddress
	if old.Port != 0 && (rebound || old.Port != next.Port) {
		listener.ReCreateHTTP(0, tunnel.Tunnel)
	}
	if old.SocksPort != 0 && (rebound || old.SocksPort != next.SocksPort) {
		listener.ReCreateSocks(0, tunnel.Tunnel)
	}
	if old.MixedPort != 0 && (rebound || old.MixedPort != next.MixedPort) {
		_ = listener.ReCreateMixed(0, tunnel.Tunnel)
	}
	if old.RedirPort != 0 && (rebound || old.RedirPort != next.RedirPort) {
		listener.ReCreateRedir(0, tunnel.Tunnel)
	}
	if old.TProxyPort != 0 && (rebound || old.TProxyPort != next.TProxyPort) {
		listener.ReCreateTProxy(0, tunnel.Tunnel)
	}
}

// Tracking and checks use only "name" and "network" (no hyphens).
// Match structure.Decoder's exact-key priority and case folding. Multiple
// aliases with no exact key would otherwise depend on map iteration order.
func inboundValue(row map[string]any, key string) any {
	if v, ok := row[key]; ok {
		return v
	}
	var value any
	found := false
	for k, v := range row {
		if strings.EqualFold(k, key) {
			if found {
				return nil
			}
			found = true
			value = v
		}
	}
	return value
}

// The tunnel implementation skips unknown networks and can return nil
// without acquiring any socket. Only accept the transports it implements.
func invalidTunnelNetwork(row map[string]any) bool {
	if row["type"] != "tunnel" {
		return false
	}
	items, ok := inboundValue(row, "network").([]any)
	if !ok || len(items) == 0 {
		return true
	}
	seen := map[string]bool{}
	for _, v := range items {
		protocol, _ := v.(string)
		if (protocol != "tcp" && protocol != "udp") || seen[protocol] {
			return true
		}
		seen[protocol] = true
	}
	return false
}

// Strip the pinned core's named listener announcements and error arguments
// at the app log bridge, including tunnel destinations and TLS file names.
func inboundLogLine(line string) string {
	switch {
	case strings.HasPrefix(line, "Listener ") && strings.Contains(line, " listen err:"):
		return "Custom listener failed to start"
	case strings.Contains(line, "[") && (strings.Contains(line, "] proxy listening at:") || strings.Contains(line, "] inbound listening at:") || strings.HasPrefix(line, "Tunnel[") && strings.Contains(line, ")proxy listening at:")):
		return "Custom listener started"
	case strings.HasPrefix(line, "Start tunnel ") && strings.Contains(line, " error:"):
		return "Tunnel failed to start"
	case strings.HasPrefix(line, "Tunnel(") && strings.Contains(line, " listening at:"):
		return "Tunnel started"
	}
	return line
}

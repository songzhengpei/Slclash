package main

import (
	"context"
	"crypto/rand"
	"encoding/hex"
	"encoding/json"
	"net/netip"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"time"

	"github.com/metacubex/mihomo/adapter/outbound"
	C "github.com/metacubex/mihomo/constant"
	"github.com/metacubex/mihomo/tunnel"
)

// The wrapper stays in the parsed graph across a listener pause. The real
// outbound is created only for a running, authorized session. A closed
// Tailscale cannot be restarted (upstream startOnce), so never reuse it.
type homeAdapter struct {
	*outbound.Base
	binding homeBinding
	nets    []netip.Prefix
	domains []homeDomain
	subnets bool
	mu      sync.RWMutex
	live    *homeSession
	status  string
}

type homeSession struct {
	proxy   C.ProxyAdapter
	ctx     context.Context
	inspect homeInspector
	ping    homePinger
	cancel  context.CancelFunc
	wake    chan struct{}
	target  C.Metadata
}

func (h *homeAdapter) IsL3Protocol(*C.Metadata) bool { return true }

func (h *homeAdapter) matchDomain(host string) bool {
	if host == "" {
		return false
	}
	for _, d := range h.domains {
		if d.MatchDomain(host) {
			return true
		}
	}
	return false
}

func (h *homeAdapter) matchNet(ip netip.Addr) bool {
	if !ip.IsValid() {
		return false
	}
	for _, n := range h.nets {
		if n.Contains(ip) {
			return true
		}
	}
	return false
}

func (h *homeAdapter) allowed(m *C.Metadata) bool {
	if m == nil {
		return false
	}
	if h.matchDomain(m.Host) {
		return true
	}
	return h.matchNet(m.DstIP)
}

func (h *homeAdapter) authorize(m *C.Metadata) (C.ProxyAdapter, *C.Metadata) {
	if m == nil {
		return nil, nil
	}
	h.mu.RLock()
	defer h.mu.RUnlock()
	if h.live == nil {
		return nil, nil
	}
	if h.matchDomain(m.Host) {
		return h.live.proxy, m
	}
	if h.matchNet(m.DstIP) {
		if m.Host == "" {
			return h.live.proxy, m
		}
		dst := *m
		dst.Host = ""
		return h.live.proxy, &dst
	}
	return nil, nil
}

func (h *homeAdapter) active(m *C.Metadata) C.ProxyAdapter {
	live, _ := h.authorize(m)
	return live
}

func (h *homeAdapter) DialContext(ctx context.Context, m *C.Metadata) (C.Conn, error) {
	if live, dst := h.authorize(m); live != nil {
		return live.DialContext(ctx, dst)
	}
	return nil, errHome
}

func (h *homeAdapter) ListenPacketContext(ctx context.Context, m *C.Metadata) (C.PacketConn, error) {
	if live, dst := h.authorize(m); live != nil {
		return live.ListenPacketContext(ctx, dst)
	}
	return nil, errHome
}

func (h *homeAdapter) Close() error {
	if h == nil {
		return nil
	}
	h.mu.Lock()
	old := h.live
	h.live = nil
	h.status = "waiting"
	h.mu.Unlock()
	if old != nil {
		old.cancel()
		return old.proxy.Close()
	}
	return nil
}

func (h *homeAdapter) setStatus(live *homeSession, status string) {
	h.mu.Lock()
	defer h.mu.Unlock()
	if h.live == live {
		h.status = status
	}
}

func (h *homeAdapter) probe(ctx context.Context, live *homeSession) {
	// This is a TCP handshake to one user-selected service. No URLTest,
	// HTTP data, delay history, provider, or normal proxy fallback.
	delays := []time.Duration{0, 5 * time.Second, 15 * time.Second, 45 * time.Second}
	for {
		for _, delay := range delays {
			if delay > 0 {
				timer := time.NewTimer(delay)
				select {
				case <-ctx.Done():
					timer.Stop()
					return
				case <-live.wake:
					timer.Stop()
				case <-timer.C:
				}
			}
			if ctx.Err() != nil {
				return
			}
			h.setStatus(live, "connecting")
			check, cancel := context.WithTimeout(ctx, 10*time.Second)
			dst := live.target
			conn, err := live.proxy.DialContext(check, &dst)
			if conn != nil {
				_ = conn.Close()
			}
			cancel()
			if ctx.Err() != nil {
				return
			}
			if err == nil && conn != nil {
				h.setStatus(live, "reachable")
				break
			}
			h.setStatus(live, "failed")
		}
		select {
		case <-ctx.Done():
			return
		case <-live.wake:
		}
	}
}

func (h *homeAdapter) wakeProbe() (string, bool) {
	h.mu.Lock()
	defer h.mu.Unlock()
	if h.live == nil {
		return h.status, false
	}
	if h.live.target.DstPort != 0 && h.status != "connecting" {
		h.status = "connecting"
		select {
		case h.live.wake <- struct{}{}:
		default:
		}
	}
	return h.status, true
}

func (h *homeAdapter) retry() string {
	status, active := h.wakeProbe()
	if active {
		go func() {
			defer func() {
				_ = recover()
			}()
			outbound.NotifyTailscaleNetworkChanged(true)
		}()
	}
	return status
}

func resolveHomeDialerProxy(name, self string) string {
	name = strings.TrimSpace(name)
	if name == "" || name == self {
		return ""
	}
	switch strings.ToUpper(name) {
	case "DIRECT", "REJECT", "REJECT-DROP", "PASS":
		return ""
	}
	p := tunnel.Proxies()[name]
	if p == nil || isHomeProxy(p) {
		return ""
	}
	return name
}

func identityID() string {
	b, err := os.ReadFile(filepath.Join(homeRoot(), "identity"))
	if err != nil || !homeRevision.Match(b) {
		return ""
	}
	return string(b)
}

func removeHomeIdentity() error {
	id := identityID()
	if id == "" {
		return nil
	}
	// A fixed child under the app's private directory, never a profile path.
	if err := os.RemoveAll(filepath.Join(homeRoot(), "node-"+id)); err != nil {
		return err
	}
	return os.Remove(filepath.Join(homeRoot(), "identity"))
}

func (h *homeAdapter) start(enroll bool) string {
	return h.startWith(enroll, newHomeTailscale)
}

func (h *homeAdapter) startWith(enroll bool, create homeConstructor) string {
	if h == nil {
		return "inactive"
	}
	if !isRunning || tunnel.Mode() != tunnel.Rule {
		return "waiting"
	}
	h.mu.Lock()
	defer h.mu.Unlock()
	if h.live != nil {
		return h.status
	}
	h.status = "error"
	s, err := h.binding.settings()
	if err != nil {
		return h.status
	}
	dst := C.Metadata{NetWork: C.TCP, DstPort: s.ProbePort}
	if ip, e := netip.ParseAddr(s.ProbeHost); e == nil {
		dst.DstIP = ip
	} else {
		dst.Host = s.ProbeHost
	}
	if s.ProbeHost == "" || (!h.subnets && dst.DstIP.IsPrivate() && dst.DstIP.Is4() && s.AllowSubnets != nil && !*s.AllowSubnets) {
		dst = C.Metadata{}
	} else if !h.allowed(&dst) {
		return h.status
	}
	id := identityID()
	fresh := id == "" && enroll
	if fresh {
		var nonce [16]byte
		if _, err = rand.Read(nonce[:]); err != nil {
			return h.status
		}
		id = hex.EncodeToString(nonce[:])
		if err = os.WriteFile(filepath.Join(homeRoot(), "identity"), []byte(id), 0600); err != nil {
			return h.status
		}
	} else if id == "" {
		h.status = "login"
		return h.status
	}
	dialerProxy := resolveHomeDialerProxy(h.binding.DialerProxy, h.Name())
	opt := outbound.TailscaleOption{Name: h.Name(), Hostname: s.Hostname, UDP: true,
		StateDir: filepath.Join(homeRoot(), "node-"+id), AcceptRoutes: &h.subnets}
	if dialerProxy != "" {
		opt.DialerProxy = dialerProxy
		opt.TunnelForAPI = tunnel.Tunnel
	}
	ts, inspect, ping, err := create(opt)
	if err != nil {
		if fresh {
			_ = removeHomeIdentity()
		}
		return h.status
	}
	ctx, cancel := context.WithCancel(context.Background())
	if h.subnets {
		ts = s.HomeWifi.wrap(ts)
	}
	live := &homeSession{proxy: ts, ctx: ctx, inspect: inspect, ping: ping, cancel: cancel, wake: make(chan struct{}, 1), target: dst}
	h.live = live
	h.status = "connecting"
	go h.begin(live)
	return h.status
}

// Only direct, local app IPC; never accept a credential via subscription
// options or the persisted setup payload. Mutations share the core run lock.
func handleHomeNetwork(data any) string {
	m, _ := data.(map[string]any)
	op, _ := m["op"].(string)
	rev, _ := m["revision"].(string)
	if !homeRevision.MatchString(rev) {
		return "error"
	}
	if op == "snapshot" || op == "login" || op == "renew" {
		return readHomeAccount(rev, op)
	}
	if op == "ping" {
		ipStr, _ := m["ip"].(string)
		return pingHomePeer(rev, ipStr)
	}
	runLock.Lock()
	defer runLock.Unlock()
	h := currentGroups.home
	if op == "forget" {
		var cfg homeSettings
		b, err := os.ReadFile(filepath.Join(homeRoot(), "settings.json"))
		if err != nil || json.Unmarshal(b, &cfg) != nil || cfg.Enabled || cfg.Revision != rev {
			return "error"
		}
		if h.Close() != nil || removeHomeIdentity() != nil {
			return "error"
		}
		return "off"
	}
	if h == nil || h.binding.Revision != rev {
		return "inactive"
	}
	switch op {
	case "status":
		h.mu.RLock()
		defer h.mu.RUnlock()
		if h.status == "" {
			return "waiting"
		}
		return h.status
	case "retry":
		if !isRunning || tunnel.Mode() != tunnel.Rule {
			return "waiting"
		}
		return h.retry()

	}
	return "error"
}

func homeNetworkChanged() {
	runLock.Lock()
	defer runLock.Unlock()
	if h := currentGroups.home; h != nil && isRunning && tunnel.Mode() == tunnel.Rule {
		h.wakeProbe()
	}
}

// Control-plane URLs and keys are never forwarded to the Flutter log stream.
func sensitiveHomeLog(s string) bool {
	return strings.Contains(s, "[Tailscale](sl-home-") || strings.Contains(s, "tskey-") ||
		strings.Contains(s, "login.tailscale.com/") ||
		(strings.Contains(s, "[Tailscale]") && (strings.Contains(s, "https://") || strings.Contains(s, "http://")))
}

package main

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"math"
	"net/netip"
	"regexp"
	"sort"
	"strings"
	"time"

	"github.com/metacubex/mihomo/adapter/outbound"
	C "github.com/metacubex/mihomo/constant"
	"github.com/metacubex/mihomo/tunnel"
)

type homeConstructor func(outbound.TailscaleOption) (C.ProxyAdapter, homeInspector, homePinger, error)
type homeInspector func(context.Context, bool) (homeAccount, error)
type homePinger func(context.Context, netip.Addr) (homePingResult, error)

type homeSelf struct {
	Name   string   `json:"name"`
	IPs    []string `json:"ips,omitempty"`
	Online bool     `json:"online"`
}

type homePeer struct {
	ID       string   `json:"id"`
	Name     string   `json:"name"`
	OS       string   `json:"os,omitempty"`
	IPs      []string `json:"ips,omitempty"`
	Online   bool     `json:"online"`
	Active   bool     `json:"active,omitempty"`
	Direct   bool     `json:"direct,omitempty"`
	Relay    string   `json:"relay,omitempty"`
	LastSeen int64    `json:"lastSeen,omitempty"`
	Routes   []string `json:"routes,omitempty"`
}

type homePingResult struct {
	OK        bool   `json:"ok"`
	Path      string `json:"path,omitempty"`
	Via       string `json:"via,omitempty"`
	LatencyMs int    `json:"latencyMs,omitempty"`
	Error     string `json:"error,omitempty"`
}

type homeAccount struct {
	State  string     `json:"account"`
	Status string     `json:"status"`
	Routes []string   `json:"routes,omitempty"`
	Derp   string     `json:"derp,omitempty"`
	Self   *homeSelf  `json:"self,omitempty"`
	Peers  []homePeer `json:"peers,omitempty"`
	// Only the dedicated login request can return this transient value.
	authURL string
}

var homePingSem = make(chan struct{}, 2)

// Only Tailscale's device approval endpoint. Never accept a provider URL,
// arbitrary web content, credentials, query parameters, or a custom scheme.
var homeLoginURL = regexp.MustCompile("^https://login[.]tailscale[.]com/a/[a-zA-Z0-9_-]{1,512}$")

func (h *homeAdapter) begin(live *homeSession) {
	// Start tsnet independently of any app view, traffic or TCP probe.
	ctx, cancel := context.WithTimeout(live.ctx, 10*time.Second)
	_, err := live.inspect(ctx, false)
	cancel()
	if live.ctx.Err() != nil {
		return
	}
	if err != nil {
		h.setStatus(live, "error")
	}
	if live.target.DstPort != 0 {
		h.probe(live.ctx, live)
	}
}

func currentHomeSession(h *homeAdapter, rev string) bool {
	return h != nil && currentGroups.home == h && h.binding.Revision == rev && isRunning && tunnel.Mode() == tunnel.Rule
}

// Never hold the native session lock while waiting on the embedded local API.
// Recheck the exact live instance and source before returning any account data.
func readHomeAccount(rev, op string) string {
	runLock.Lock()
	h := currentGroups.home
	if !currentHomeSession(h, rev) {
		runLock.Unlock()
		return "inactive"
	}
	if op == "login" {
		h.start(true)
	}
	h.mu.RLock()
	live, status := h.live, h.status
	h.mu.RUnlock()
	runLock.Unlock()
	if live == nil {
		return status
	}
	ctx, cancel := context.WithTimeout(live.ctx, 4*time.Second)
	defer cancel()
	account, err := live.inspect(ctx, false)
	if err == nil && op == "renew" && account.State == "login" && account.authURL == "" {
		account, err = live.inspect(ctx, true)
	}
	runLock.Lock()
	defer runLock.Unlock()
	if !currentHomeSession(h, rev) || live.ctx.Err() != nil {
		return "inactive"
	}
	h.mu.RLock()
	defer h.mu.RUnlock()
	if h.live != live {
		return "inactive"
	}
	if _, e := h.binding.settings(); e != nil {
		return "inactive"
	}
	if err != nil {
		return "error"
	}
	if op != "snapshot" {
		if account.State == "login" && homeLoginURL.MatchString(account.authURL) {
			return account.authURL
		}
		return account.State
	}
	account.Status = account.State
	if account.State == "connected" && live.target.DstPort != 0 {
		account.Status = h.status
	}
	data, _ := json.Marshal(account)
	return string(data)
}

func homeDisplayName(dnsName, hostName, fallback string) string {
	if dns := strings.Trim(strings.TrimSpace(dnsName), "."); dns != "" {
		if label, _, ok := strings.Cut(dns, "."); ok {
			if label = strings.TrimSpace(label); label != "" {
				return label
			}
		} else {
			return dns
		}
	}
	if host := strings.TrimSpace(hostName); host != "" {
		return host
	}
	return strings.TrimSpace(fallback)
}

func homeFormatIPs(addrs []netip.Addr) []string {
	if len(addrs) == 0 {
		return nil
	}
	var v4, v6 []string
	seen := make(map[netip.Addr]bool, len(addrs))
	for _, addr := range addrs {
		if !addr.IsValid() {
			continue
		}
		addr = addr.Unmap()
		if seen[addr] {
			continue
		}
		seen[addr] = true
		if addr.Is4() {
			v4 = append(v4, addr.String())
		} else {
			v6 = append(v6, addr.String())
		}
	}
	if len(v4) == 0 && len(v6) == 0 {
		return nil
	}
	return append(v4, v6...)
}

func homeSortAndCapPeers(peers []homePeer) []homePeer {
	sort.Slice(peers, func(i, j int) bool {
		if peers[i].Online != peers[j].Online {
			return peers[i].Online
		}
		ni, nj := strings.ToLower(peers[i].Name), strings.ToLower(peers[j].Name)
		if ni != nj {
			return ni < nj
		}
		return peers[i].ID < peers[j].ID
	})
	if len(peers) > 200 {
		peers = peers[:200]
	}
	return peers
}

func mapHomePing(ctx context.Context, err error, resPresent bool, resErr string, latencySeconds float64, derpCode string, derpID int, endpoint string) homePingResult {
	if err != nil {
		if errors.Is(err, context.DeadlineExceeded) || (ctx != nil && errors.Is(ctx.Err(), context.DeadlineExceeded)) {
			return homePingResult{Error: "timeout"}
		}
		return homePingResult{Error: "unreachable"}
	}
	if !resPresent {
		return homePingResult{Error: "error"}
	}
	if resErr != "" {
		lower := strings.ToLower(resErr)
		if strings.Contains(lower, "timeout") || strings.Contains(lower, "deadline") {
			return homePingResult{Error: "timeout"}
		}
		return homePingResult{Error: "unreachable"}
	}
	ms := int(math.Round(latencySeconds * 1000))
	if ms <= 0 && latencySeconds > 0 {
		ms = 1
	}
	path, via := "peer", ""
	if code := strings.TrimSpace(derpCode); code != "" || derpID != 0 {
		path = "derp"
		if code != "" {
			via = code
		} else {
			via = fmt.Sprintf("#%d", derpID)
		}
	} else if strings.TrimSpace(endpoint) != "" {
		path = "direct"
	}
	return homePingResult{
		OK:        true,
		Path:      path,
		Via:       via,
		LatencyMs: ms,
	}
}

func marshalHomePing(res homePingResult) string {
	data, _ := json.Marshal(res)
	return string(data)
}

func pingHomePeer(rev, ipStr string) string {
	ip, err := netip.ParseAddr(ipStr)
	if err != nil || ip.Zone() != "" || !isHomeTailscaleIP(ip) {
		return marshalHomePing(homePingResult{Error: "invalid"})
	}
	select {
	case homePingSem <- struct{}{}:
		defer func() { <-homePingSem }()
	default:
		return marshalHomePing(homePingResult{Error: "busy"})
	}
	runLock.Lock()
	h := currentGroups.home
	if !currentHomeSession(h, rev) {
		runLock.Unlock()
		return marshalHomePing(homePingResult{Error: "inactive"})
	}
	h.mu.RLock()
	live := h.live
	h.mu.RUnlock()
	runLock.Unlock()
	if live == nil || live.ping == nil {
		return marshalHomePing(homePingResult{Error: "inactive"})
	}
	ctx, cancel := context.WithTimeout(live.ctx, 5*time.Second)
	defer cancel()
	res, pingErr := live.ping(ctx, ip)
	runLock.Lock()
	defer runLock.Unlock()
	if !currentHomeSession(h, rev) || live.ctx.Err() != nil {
		return marshalHomePing(homePingResult{Error: "inactive"})
	}
	h.mu.RLock()
	sameLive := h.live == live
	h.mu.RUnlock()
	if !sameLive {
		return marshalHomePing(homePingResult{Error: "inactive"})
	}
	if _, e := h.binding.settings(); e != nil {
		return marshalHomePing(homePingResult{Error: "inactive"})
	}
	if pingErr != nil {
		if errors.Is(pingErr, context.DeadlineExceeded) || errors.Is(ctx.Err(), context.DeadlineExceeded) {
			return marshalHomePing(homePingResult{Error: "timeout"})
		}
		return marshalHomePing(homePingResult{Error: "unreachable"})
	}
	return marshalHomePing(res)
}

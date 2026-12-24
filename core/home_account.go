package main

import (
	"context"
	"encoding/json"
	"regexp"
	"time"

	"github.com/metacubex/mihomo/adapter/outbound"
	C "github.com/metacubex/mihomo/constant"
	"github.com/metacubex/mihomo/tunnel"
)

type homeConstructor func(outbound.TailscaleOption) (C.ProxyAdapter, homeInspector, error)
type homeInspector func(context.Context, bool) (homeAccount, error)

type homeAccount struct {
	State  string   `json:"account"`
	Status string   `json:"status"`
	Routes []string `json:"routes,omitempty"`
	// Only the dedicated login request can return this transient value.
	authURL string
}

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

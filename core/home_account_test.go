package main

import (
	"context"
	"encoding/json"
	"net/netip"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	C "github.com/metacubex/mihomo/constant"
	"github.com/metacubex/mihomo/tunnel"
)

func TestHomeBrowserLoginScope(t *testing.T) {
	oldDir, oldGroups, oldRunning, oldMode := C.Path.HomeDir(), currentGroups, isRunning, tunnel.Mode()
	defer func() {
		C.SetHomeDir(oldDir)
		currentGroups = oldGroups
		isRunning = oldRunning
		tunnel.SetMode(oldMode)
	}()
	C.SetHomeDir(filepath.Join(t.TempDir(), "files"))
	put := func(path, value string) {
		if err := os.MkdirAll(filepath.Dir(path), 0700); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(path, []byte(value), 0600); err != nil {
			t.Fatal(err)
		}
	}
	owner := filepath.Join(C.Path.HomeDir(), ".runtime-owners", "7")
	put(owner, testHomeSource)
	s := homeSettings{Enabled: true, Revision: testHomeRev, Hostname: "sl-test", Scopes: []string{"7:" + testHomeSource}}
	raw, _ := json.Marshal(s)
	put(filepath.Join(homeRoot(), "settings.json"), string(raw))
	cfg, groups, err := prepareDocument(testHomeDocument(t, nil))
	if err != nil || len(cfg.Rules) != 1 || len(groups.home.nets) != 0 {
		t.Fatal("empty target must not create any rule", err)
	}
	currentGroups = groups
	isRunning = true
	tunnel.SetMode(tunnel.Rule)
	h := groups.home
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	const link = "https://login.tailscale.com/a/test-only"
	info := homeAccount{State: "login", authURL: link}
	renewals := 0
	live := &homeSession{ctx: ctx, cancel: cancel, inspect: func(_ context.Context, renew bool) (homeAccount, error) {
		if renew {
			renewals++
			info.authURL = link
		}
		return info, nil
	}}
	h.live = live
	cmd := func(op string) string { return handleHomeNetwork(map[string]any{"revision": testHomeRev, "op": op}) }
	if v := cmd("snapshot"); strings.Contains(v, "test-only") || !strings.Contains(v, "login") {
		t.Fatal("snapshot leaked login link or lost state")
	}
	if cmd("login") != link || cmd("renew") != link || renewals != 0 {
		t.Fatal("login did not reuse link")
	}
	info.authURL = ""
	if cmd("renew") != link || renewals != 1 {
		t.Fatal("missing renewal")
	}
	for _, bad := range []string{"http://login.tailscale.com/a/test", "https://login.tailscale.com.example.net/a/test", "https://login.tailscale.com/a/x?y=z", "https://login.tailscale.com/a/../../x", "https://evil.example/a/test"} {
		info.authURL = bad
		if cmd("login") != "login" {
			t.Fatal("unexpected redirect")
		}
	}
	info = homeAccount{State: "connected", Routes: []string{"192.168.0.0/24"}, authURL: link}
	if cmd("login") != "connected" || strings.Contains(cmd("snapshot"), "test-only") || !strings.Contains(cmd("snapshot"), "192.168.0.0/24") {
		t.Fatal("connected snapshot")
	}
	info.State = "login"
	info.authURL = link
	put(owner, testHomeRev)
	if cmd("login") != "inactive" {
		t.Fatal("replaced subscription")
	}
	put(owner, testHomeSource)
	tunnel.SetMode(tunnel.Global)
	if cmd("login") != "inactive" {
		t.Fatal("global mode inherited login")
	}
	tunnel.SetMode(tunnel.Rule)
	entered, done := make(chan struct{}), make(chan string, 1)
	live.inspect = func(ctx context.Context, _ bool) (homeAccount, error) { close(entered); <-ctx.Done(); return info, nil }
	go func() { done <- cmd("login") }()
	select {
	case <-entered:
	case <-time.After(time.Second):
		t.Fatal("no inspection")
	}
	runLock.Lock()
	cancel()
	currentGroups = groupManifest{}
	runLock.Unlock()
	select {
	case v := <-done:
		if v != "inactive" {
			t.Fatal("stale handoff")
		}
	case <-time.After(time.Second):
		t.Fatal("stale call blocked shutdown")
	}
}

func TestHomeSubnetSwitchPreservesTailnet(t *testing.T) {
	off := false
	s := homeSettings{Targets: []string{"192.168.1.0/24", "10.0.1.1", "172.16.0.0/16", "100.80.1.2", "nas.home.ts.net", "fd7a:115c:a1e0::1"}, AllowSubnets: &off}
	active := s.activeTargets()
	if len(active) != 3 || len(s.Targets) != 6 {
		t.Fatal("lost manual scope")
	}
	cfg, g, err := prepareDocument(testHomeDocument(t, active))
	if err != nil || g.home.subnets || len(cfg.Rules) != 4 {
		t.Fatal("subnet route remained", err)
	}
	if g.home.allowed(&C.Metadata{DstIP: netip.MustParseAddr("10.0.1.1")}) || !g.home.allowed(&C.Metadata{DstIP: netip.MustParseAddr("100.80.1.2")}) {
		t.Fatal("tailnet isolation")
	}
}

package main

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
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

func TestHomeSnapshotMetadataHelpers(t *testing.T) {
	if got := homeDisplayName("nas.tail1234.ts.net.", "fallback-host", "100.64.0.2"); got != "nas" {
		t.Fatalf("homeDisplayName(dns) = %q", got)
	}
	if got := homeDisplayName("single-label.", "fallback-host", "100.64.0.2"); got != "single-label" {
		t.Fatalf("homeDisplayName(single) = %q", got)
	}
	if got := homeDisplayName(".", "RouterBox", "100.64.0.2"); got != "RouterBox" {
		t.Fatalf("homeDisplayName(host) = %q", got)
	}
	if got := homeDisplayName("", "", "100.64.0.2"); got != "100.64.0.2" {
		t.Fatalf("homeDisplayName(fallback) = %q", got)
	}

	ips := homeFormatIPs([]netip.Addr{
		netip.MustParseAddr("fd7a:115c:a1e0::2"),
		netip.MustParseAddr("100.64.0.2"),
		netip.MustParseAddr("100.64.0.2"),
		netip.Addr{},
	})
	if len(ips) != 2 || ips[0] != "100.64.0.2" || ips[1] != "fd7a:115c:a1e0::2" {
		t.Fatalf("homeFormatIPs = %v", ips)
	}

	// Peers sort online-first, case-insensitive name asc, ID asc, capped at 200.
	peers := make([]homePeer, 0, 205)
	peers = append(peers,
		homePeer{ID: "id-b", Name: "Beta", Online: false},
		homePeer{ID: "id-2", Name: "alpha", Online: true},
		homePeer{ID: "id-1", Name: "Alpha", Online: true},
		homePeer{ID: "id-a", Name: "alpha", Online: false},
	)
	for i := 0; i < 201; i++ {
		peers = append(peers, homePeer{
			ID:     fmt.Sprintf("off-%03d", i),
			Name:   fmt.Sprintf("node-%03d", i),
			Online: false,
		})
	}
	sorted := homeSortAndCapPeers(peers)
	if len(sorted) != 200 {
		t.Fatalf("len(sorted) = %d, want 200", len(sorted))
	}
	if sorted[0].ID != "id-1" || sorted[1].ID != "id-2" || sorted[2].ID != "id-a" || sorted[3].ID != "id-b" {
		t.Fatalf("unexpected peer sort order: %+v", sorted[:4])
	}
}

func TestHomeMapPingSanitizationAndPaths(t *testing.T) {
	if r := mapHomePing(context.Background(), context.DeadlineExceeded, false, "", 0, "", 0, ""); r.OK || r.Error != "timeout" {
		t.Fatalf("deadline err = %+v", r)
	}
	if r := mapHomePing(context.Background(), errors.New("raw secret detail"), false, "", 0, "", 0, ""); r.OK || r.Error != "unreachable" {
		t.Fatalf("generic err = %+v", r)
	}
	if r := mapHomePing(context.Background(), nil, false, "", 0, "", 0, ""); r.OK || r.Error != "error" {
		t.Fatalf("nil res = %+v", r)
	}
	if r := mapHomePing(context.Background(), nil, true, "context deadline exceeded on 192.0.2.1", 0, "", 0, ""); r.OK || r.Error != "timeout" {
		t.Fatalf("resErr deadline = %+v", r)
	}
	if r := mapHomePing(context.Background(), nil, true, "no route to internal.example", 0, "", 0, ""); r.OK || r.Error != "unreachable" {
		t.Fatalf("resErr unreachable = %+v", r)
	}
	if r := mapHomePing(context.Background(), nil, true, "", 0.0002, "tok", 9, "192.0.2.1:41641"); !r.OK || r.Path != "derp" || r.Via != "tok" || r.LatencyMs != 1 {
		t.Fatalf("derp code result = %+v", r)
	}
	if r := mapHomePing(context.Background(), nil, true, "", 0.0346, "", 12, ""); !r.OK || r.Path != "derp" || r.Via != "#12" || r.LatencyMs != 35 {
		t.Fatalf("derp id result = %+v", r)
	}
	if r := mapHomePing(context.Background(), nil, true, "", 0.0154, "", 0, "192.0.2.1:41641"); !r.OK || r.Path != "direct" || r.Via != "" || r.LatencyMs != 15 {
		t.Fatalf("direct result = %+v", r)
	}
	if r := mapHomePing(context.Background(), nil, true, "", 0.008, "", 0, ""); !r.OK || r.Path != "peer" || r.Via != "" || r.LatencyMs != 8 {
		t.Fatalf("peer result = %+v", r)
	}
}

func TestHomePingIPCValidationConcurrencyAndLifecycle(t *testing.T) {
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
	s := homeSettings{
		Enabled:      true,
		Revision:     testHomeRev,
		Hostname:     "sl-test",
		AllowDevices: true,
		Scopes:       []string{"7:" + testHomeSource},
	}
	raw, _ := json.Marshal(s)
	put(filepath.Join(homeRoot(), "settings.json"), string(raw))
	_, groups, err := prepareDocument(testHomeDocument(t, s.activeTargets()))
	if err != nil {
		t.Fatal(err)
	}
	currentGroups = groups
	isRunning = true
	tunnel.SetMode(tunnel.Rule)
	h := groups.home
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()

	parse := func(reply string) homePingResult {
		t.Helper()
		var res homePingResult
		if err := json.Unmarshal([]byte(reply), &res); err != nil {
			t.Fatalf("invalid json %q: %v", reply, err)
		}
		return res
	}
	ping := func(ip string) homePingResult {
		return parse(handleHomeNetwork(map[string]any{"revision": testHomeRev, "op": "ping", "ip": ip}))
	}

	// Extended snapshot carries self, peers, and derp.
	live := &homeSession{
		ctx:    ctx,
		cancel: cancel,
		inspect: func(context.Context, bool) (homeAccount, error) {
			return homeAccount{
				State:  "connected",
				Routes: []string{"192.168.50.0/24"},
				Derp:   "tok",
				Self:   &homeSelf{Name: "phone", IPs: []string{"100.64.0.1"}, Online: true},
				Peers: []homePeer{{
					ID:     "n1",
					Name:   "nas",
					OS:     "linux",
					IPs:    []string{"100.64.0.2", "fd7a:115c:a1e0::2"},
					Online: true,
					Direct: true,
					Relay:  "tok",
					Routes: []string{"192.168.50.0/24"},
				}},
			}, nil
		},
		ping: func(_ context.Context, ip netip.Addr) (homePingResult, error) {
			if ip == netip.MustParseAddr("100.64.0.2") {
				return homePingResult{OK: true, Path: "direct", LatencyMs: 14}, nil
			}
			return homePingResult{OK: true, Path: "derp", Via: "tok", LatencyMs: 42}, nil
		},
	}
	h.live = live

	snapRaw := handleHomeNetwork(map[string]any{"revision": testHomeRev, "op": "snapshot"})
	var snap homeAccount
	if err := json.Unmarshal([]byte(snapRaw), &snap); err != nil {
		t.Fatalf("snapshot json: %v", err)
	}
	if snap.Derp != "tok" || snap.Self == nil || snap.Self.Name != "phone" || len(snap.Peers) != 1 || snap.Peers[0].Name != "nas" {
		t.Fatalf("unexpected extended snapshot: %+v", snap)
	}

	// Reject non-Tailscale, malformed, and zoned IPs.
	for _, bad := range []string{"", "not-an-ip", "192.168.50.1", "192.0.2.1", "100.128.0.1", "fe80::1%eth0", "fd7a:115c:a1e0::2%wlan0"} {
		if r := ping(bad); r.OK || r.Error != "invalid" {
			t.Fatalf("ping(%q) = %+v, want invalid", bad, r)
		}
	}

	// Valid IPv4 and IPv6 Tailscale IPs succeed.
	if r := ping("100.64.0.2"); !r.OK || r.Path != "direct" || r.LatencyMs != 14 {
		t.Fatalf("ping v4 = %+v", r)
	}
	if r := ping("fd7a:115c:a1e0::2"); !r.OK || r.Path != "derp" || r.Via != "tok" || r.LatencyMs != 42 {
		t.Fatalf("ping v6 = %+v", r)
	}

	// Concurrency bounded to 2: 3rd concurrent ping gets "busy", and runLock is NOT held during ping.
	entered := make(chan struct{}, 2)
	release := make(chan struct{})
	live.ping = func(pctx context.Context, _ netip.Addr) (homePingResult, error) {
		entered <- struct{}{}
		select {
		case <-release:
			return homePingResult{OK: true, Path: "direct", LatencyMs: 5}, nil
		case <-pctx.Done():
			return homePingResult{}, pctx.Err()
		}
	}
	res1, res2 := make(chan homePingResult, 1), make(chan homePingResult, 1)
	go func() { res1 <- ping("100.64.0.2") }()
	go func() { res2 <- ping("100.64.0.3") }()
	for i := 0; i < 2; i++ {
		select {
		case <-entered:
		case <-time.After(time.Second):
			t.Fatal("in-flight ping did not start")
		}
	}
	if r := ping("100.64.0.4"); r.OK || r.Error != "busy" {
		t.Fatalf("3rd concurrent ping = %+v, want busy", r)
	}
	// Verify runLock is free while pings are running, and closing the session cancels them cleanly.
	runLock.Lock()
	cancel()
	currentGroups = groupManifest{}
	runLock.Unlock()
	close(release)
	for _, ch := range []chan homePingResult{res1, res2} {
		select {
		case r := <-ch:
			if r.OK || r.Error != "inactive" {
				t.Fatalf("cancelled session ping = %+v, want inactive", r)
			}
		case <-time.After(time.Second):
			t.Fatal("stale ping blocked shutdown")
		}
	}
}

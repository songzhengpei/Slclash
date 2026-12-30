package main

import (
	"context"
	"encoding/base64"
	"encoding/json"
	"net"
	"net/netip"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/metacubex/mihomo/adapter"
	"github.com/metacubex/mihomo/adapter/outbound"
	C "github.com/metacubex/mihomo/constant"
	"github.com/metacubex/mihomo/tunnel"
)

const testHomeRev = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
const testHomeSource = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"

func testHomeDocument(t *testing.T, targets []string) []byte {
	t.Helper()
	return testHomeDocumentWithDialer(t, targets, "")
}

func testHomeDocumentWithDialer(t *testing.T, targets []string, dialerProxy string) []byte {
	t.Helper()
	payload := map[string]any{"revision": testHomeRev, "scope": "7:" + testHomeSource, "targets": targets}
	if dialerProxy != "" {
		payload["dialerProxy"] = dialerProxy
	}
	raw, err := json.Marshal(payload)
	if err != nil {
		t.Fatal(err)
	}
	return []byte(homeHeader + base64.URLEncoding.EncodeToString(raw) + "\n" +
		"mode: rule\ndns: {enable: true, nameserver: [system://]}\nproxies: [{name: Normal, type: direct}]\nproxy-groups: [{name: All, type: select, include-all: true}]\nrules: ['MATCH,DIRECT']\n")
}

func TestHomePrivateStateIsNotAnOrdinaryConfigPath(t *testing.T) {
	for _, src := range []string{
		"proxies: [{type: tailscale, name: other, state-dir: ../no_backup/slclash-home/node-test}]",
		"proxy-providers: {other: {type: file, path: ../no_backup/slclash-home/identity}}",
		"proxy-providers: {other: {type: inline, payload: [{type: tailscale, name: other, state-dir: ../no_backup/slclash-home/node-test}]}}",
	} {
		if _, _, err := prepareDocument([]byte(src)); err != errHome {
			t.Fatalf("reserved path accepted or wrong error: %v", err)
		}
	}
}

func TestHomeIsolationAndNarrowRules(t *testing.T) {
	b := testHomeDocument(t, []string{"192.168.50.0/24", "nas.family.ts.net", "100.101.102.103", "fd7a:115c:a1e0::7"})
	cfg, g, err := prepareDocument(b)
	if err != nil {
		t.Fatal(err)
	}
	h := g.home
	if h == nil || h.live != nil || !h.subnets || !h.SupportUDP() || g.proxyCount != 1 || isFrontendVisibleProxy(cfg.Proxies[h.Name()]) {
		t.Fatal("wrong adapter lifetime or visibility")
	}
	for _, name := range []string{"All", "GLOBAL"} {
		raw, e := cfg.Proxies[name].MarshalJSON()
		if e != nil || strings.Contains(string(raw), h.Name()) {
			t.Fatalf("leak in %s", name)
		}
	}
	if len(cfg.Rules) != 5 || cfg.Rules[4].Adapter() != "DIRECT" {
		t.Fatal("existing rules changed")
	}
	for i, dst := range []string{"192.168.50.1", "nas.family.ts.net", "100.101.102.103", "fd7a:115c:a1e0::7"} {
		m := &C.Metadata{NetWork: C.TCP, DstPort: 443}
		if ip, e := netip.ParseAddr(dst); e == nil {
			m.DstIP = ip
		} else {
			m.Host = dst
		}
		ok, name := cfg.Rules[i].Match(m, C.RuleMatchHelper{})
		if !ok || name != h.Name() || !h.allowed(m) {
			t.Errorf("unrouted destination %d", i)
		}
		if _, err = h.DialContext(context.Background(), m); err == nil {
			t.Fatal("inactive adapter should reject")
		}
	}
	if h.allowed(&C.Metadata{DstIP: netip.MustParseAddr("192.168.51.2")}) || h.allowed(&C.Metadata{Host: "other.home.ts.net"}) {
		t.Fatal("unrequested destination")
	}
	policy := cfg.DNS.NameServerPolicy[0]
	if !policy.Matcher.MatchDomain("NAS.FAMILY.TS.NET.") || policy.Matcher.MatchDomain("x.nas.family.ts.net") || policy.NameServers[0].Net != "tailscale" || policy.NameServers[0].Addr != h.Name() {
		t.Fatal("DNS scope")
	}
	if _, g, err := prepareDocument([]byte("rules: ['MATCH,DIRECT']\n")); err != nil || g.home != nil {
		t.Fatal("default-on")
	}
	for _, s := range []string{"0.0.0.0/0", "10.0.0.1/24", "10.0.0.0/7", "100.128.0.1", "127.0.0.1", "example.org", "bad/office.ts.net", "foo.ts.net", "::/0"} {
		if _, _, err := prepareDocument(testHomeDocument(t, []string{s})); err == nil {
			t.Errorf("accepted %s", s)
		}
	}
}

func TestHomeBindingRequiresCurrentSourceAndDeviceRevision(t *testing.T) {
	old := C.Path.HomeDir()
	defer C.SetHomeDir(old)
	C.SetHomeDir(filepath.Join(t.TempDir(), "files"))
	owner := filepath.Join(C.Path.HomeDir(), ".runtime-owners", "7")
	if err := os.MkdirAll(filepath.Dir(owner), 0700); err != nil {
		t.Fatal(err)
	}
	if err := os.MkdirAll(homeRoot(), 0700); err != nil {
		t.Fatal(err)
	}
	settings := filepath.Join(homeRoot(), "settings.json")
	write := func(name, data string) {
		t.Helper()
		if err := os.WriteFile(name, []byte(data), 0600); err != nil {
			t.Fatal(err)
		}
	}
	s := homeSettings{Enabled: true, Hostname: "SlClash", Revision: testHomeRev, Targets: []string{"192.168.50.0/24"}, ProbeHost: "192.168.50.1", ProbePort: 443, Scopes: []string{"7:" + testHomeSource}}
	save := func() { raw, _ := json.Marshal(s); write(settings, string(raw)) }
	save()
	write(owner, testHomeSource)
	_, g, e := prepareDocument(testHomeDocument(t, s.Targets))
	if e != nil {
		t.Fatal(e)
	}
	h := g.home
	if _, e := h.binding.settings(); e != nil {
		t.Fatal(e)
	}
	oldRunning, oldMode := isRunning, tunnel.Mode()
	defer func() { isRunning = oldRunning; tunnel.SetMode(oldMode) }()
	isRunning = true
	tunnel.SetMode(tunnel.Rule)
	if h.start(false) != "login" || h.live != nil {
		t.Fatal("must not start an unauthorized server")
	}
	s.Scopes = nil
	save()
	if _, e := h.binding.settings(); e == nil {
		t.Fatal("empty restricted selection granted access")
	}
	s.AllProfiles = true
	save()
	if _, e := h.binding.settings(); e != nil {
		t.Fatal("all profiles should include newly added sources")
	}
	write(owner, testHomeRev)
	if _, e := h.binding.settings(); e == nil {
		t.Fatal("source replacement inherited access")
	}
	write(owner, testHomeSource)
	s.Revision = testHomeSource
	save()
	if _, e := h.binding.settings(); e == nil {
		t.Fatal("stale revision")
	}
	s.Revision = testHomeRev
	s.Enabled = false
	save()
	if _, e := h.binding.settings(); e == nil {
		t.Fatal("disabled authorization")
	}
	write(filepath.Join(homeRoot(), "identity"), testHomeSource)
	write(filepath.Join(homeRoot(), "sentinel"), "untouched")
	if err := os.Mkdir(filepath.Join(homeRoot(), "node-"+testHomeSource), 0700); err != nil {
		t.Fatal(err)
	}
	if handleHomeNetwork(map[string]any{"op": "forget", "revision": testHomeRev}) != "off" || identityID() != "" {
		t.Fatal("identity not released")
	}
	if _, err := os.Stat(filepath.Join(homeRoot(), "sentinel")); err != nil {
		t.Fatal(err)
	}
}

type testHomeService struct {
	*outbound.Base
	called chan C.Metadata
	closed chan struct{}
}

func (s *testHomeService) DialContext(_ context.Context, m *C.Metadata) (C.Conn, error) {
	s.called <- *m
	c, peer := net.Pipe()
	_ = peer.Close()
	return outbound.NewConn(c, s), nil
}
func (s *testHomeService) ListenPacketContext(_ context.Context, m *C.Metadata) (C.PacketConn, error) {
	s.called <- *m
	pc, err := net.ListenPacket("udp4", "127.0.0.1:0")
	if err != nil {
		return nil, err
	}
	return outbound.NewPacketConn(pc, s), nil
}
func (s *testHomeService) Close() error { close(s.closed); return nil }

func TestHomeProbeOnceRetryAndStop(t *testing.T) {
	fake := &testHomeService{Base: outbound.NewBase(outbound.BaseOption{Name: "home-test", Type: C.Tailscale}), called: make(chan C.Metadata, 2), closed: make(chan struct{})}
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	live := &homeSession{proxy: fake, cancel: cancel, wake: make(chan struct{}, 1), target: C.Metadata{NetWork: C.TCP, DstIP: netip.MustParseAddr("192.168.50.1"), DstPort: 8443}}
	h := &homeAdapter{live: live, status: "connecting"}
	done := make(chan struct{})
	go func() { defer close(done); h.probe(ctx, live) }()
	for n := 0; n < 2; n++ {
		if n == 1 {
			h.retry()
		}
		select {
		case dst := <-fake.called:
			if dst.DstIP != live.target.DstIP || dst.DstPort != 8443 {
				t.Fatal("changed target")
			}
		case <-time.After(2 * time.Second):
			t.Fatal("probe not received")
		}
		until := time.Now().Add(time.Second)
		for {
			h.mu.RLock()
			ok := h.status == "reachable"
			h.mu.RUnlock()
			if ok {
				break
			}
			if time.Now().After(until) {
				t.Fatal("no confirmation")
			}
			time.Sleep(time.Millisecond)
		}
	}
	if err := h.Close(); err != nil {
		t.Fatal(err)
	}
	if err := h.Close(); err != nil {
		t.Fatal(err)
	}
	select {
	case <-done:
	case <-time.After(time.Second):
		t.Fatal("worker did not stop")
	}
	h.setStatus(live, "reachable")
	if h.status != "waiting" || h.live != nil || len(fake.called) != 0 {
		t.Fatal("late result changed the current session")
	}
	for _, line := range []string{"[Tailscale](sl-home-example) tsnet running state path /private/node", "[Tailscale](x) https://example.test/login/xxx", "auth-key: tskey-auth-dummy", "https://login.tailscale.com/a/xxx"} {
		if !sensitiveHomeLog(line) {
			t.Error("unmasked credential")
		}
	}
}

func TestHomeDialerProxyValidationAndSafeFallback(t *testing.T) {
	oldDir, oldRunning, oldMode, oldProxies, oldProviders := C.Path.HomeDir(), isRunning, tunnel.Mode(), tunnel.Proxies(), tunnel.Providers()
	defer func() {
		C.SetHomeDir(oldDir)
		isRunning = oldRunning
		tunnel.SetMode(oldMode)
		tunnel.UpdateProxies(oldProxies, oldProviders)
	}()
	C.SetHomeDir(filepath.Join(t.TempDir(), "files"))
	scope := "7:" + testHomeSource
	owner := filepath.Join(C.Path.HomeDir(), ".runtime-owners", "7")
	if err := os.MkdirAll(filepath.Dir(owner), 0700); err != nil {
		t.Fatal(err)
	}
	if err := os.MkdirAll(homeRoot(), 0700); err != nil {
		t.Fatal(err)
	}
	write := func(path, data string) {
		t.Helper()
		if err := os.WriteFile(path, []byte(data), 0600); err != nil {
			t.Fatal(err)
		}
	}
	write(owner, testHomeSource)
	write(filepath.Join(homeRoot(), "identity"), testHomeSource)
	settingsPath := filepath.Join(homeRoot(), "settings.json")
	saveSettings := func(s homeSettings) {
		raw, err := json.Marshal(s)
		if err != nil {
			t.Fatal(err)
		}
		write(settingsPath, string(raw))
	}

	isRunning = true
	tunnel.SetMode(tunnel.Rule)

	// 1. Matching dialerProxy in header + settings.json passes validation and forwards opt.DialerProxy.
	targets := []string{"192.168.50.0/24"}
	cfg, g, err := prepareDocument(testHomeDocumentWithDialer(t, targets, "ProxyGroup"))
	if err != nil {
		t.Fatal(err)
	}
	proxyGroup := adapter.NewProxy(outbound.NewBase(outbound.BaseOption{Name: "ProxyGroup", Type: C.Selector}))
	cfg.Proxies["ProxyGroup"] = proxyGroup
	tunnel.UpdateProxies(cfg.Proxies, cfg.Providers)

	s := homeSettings{
		Enabled:       true,
		Hostname:      "SlClash",
		Revision:      testHomeRev,
		Targets:       targets,
		Scopes:        []string{scope},
		DialerProxies: map[string]string{scope: "ProxyGroup"},
	}
	saveSettings(s)
	if _, err := g.home.binding.settings(); err != nil {
		t.Fatalf("expected matching dialerProxy to pass validation: %v", err)
	}

	var gotOpt outbound.TailscaleOption
	stubCreate := func(opt outbound.TailscaleOption) (C.ProxyAdapter, homeInspector, homePinger, error) {
		gotOpt = opt
		fake := &testHomeService{
			Base:   outbound.NewBase(outbound.BaseOption{Name: opt.Name, Type: C.Tailscale}),
			called: make(chan C.Metadata, 1),
			closed: make(chan struct{}),
		}
		return fake, func(context.Context, bool) (homeAccount, error) {
			return homeAccount{State: "connected"}, nil
		}, func(context.Context, netip.Addr) (homePingResult, error) {
			return homePingResult{OK: true, Path: "direct", LatencyMs: 12}, nil
		}, nil
	}
	if status := g.home.startWith(false, stubCreate); status != "connecting" {
		t.Fatalf("expected startWith to succeed, got %q", status)
	}
	if gotOpt.DialerProxy != "ProxyGroup" {
		t.Fatalf("opt.DialerProxy = %q, want %q", gotOpt.DialerProxy, "ProxyGroup")
	}
	if gotOpt.TunnelForAPI == nil {
		t.Fatal("expected opt.TunnelForAPI to be populated when DialerProxy is set")
	}
	_ = g.home.Close()

	// 2. Mismatched dialerProxy between header and settings.json is rejected (errHome).
	s.DialerProxies = map[string]string{scope: "OtherGroup"}
	saveSettings(s)
	if _, err := g.home.binding.settings(); err != errHome {
		t.Fatalf("expected mismatched dialerProxy to fail with errHome, got %v", err)
	}
	s.DialerProxies = nil
	saveSettings(s)
	if _, err := g.home.binding.settings(); err != errHome {
		t.Fatalf("expected spoofed header dialerProxy with empty settings to fail with errHome, got %v", err)
	}

	// Control characters and overly long names in header are rejected during prepareDocument.
	for _, bad := range []string{"bad\x00name", "bad\nname", strings.Repeat("a", 257)} {
		if _, _, err := prepareDocument(testHomeDocumentWithDialer(t, targets, bad)); err != errHome {
			t.Fatalf("expected invalid dialerProxy %q to fail with errHome, got %v", bad, err)
		}
	}

	// 3. Missing proxy, built-in direct/reject names, and self/home proxy safely fall back to direct ("").
	for _, candidate := range []string{"MissingProxy", "DIRECT", "direct", "REJECT", "REJECT-DROP", "PASS", g.home.Name()} {
		_, gFallback, err := prepareDocument(testHomeDocumentWithDialer(t, targets, candidate))
		if err != nil {
			t.Fatalf("prepareDocument(%q) failed: %v", candidate, err)
		}
		s.DialerProxies = map[string]string{scope: candidate}
		saveSettings(s)
		gotOpt = outbound.TailscaleOption{}
		if status := gFallback.home.startWith(false, stubCreate); status != "connecting" {
			t.Fatalf("startWith(%q) = %q, want connecting", candidate, status)
		}
		if gotOpt.DialerProxy != "" {
			t.Fatalf("candidate %q should fall back to direct, got DialerProxy=%q", candidate, gotOpt.DialerProxy)
		}
		_ = gFallback.home.Close()
	}

	// Also verify another home proxy registered under a different name cannot be used as DialerProxy.
	otherHome := &homeAdapter{Base: outbound.NewBase(outbound.BaseOption{Name: "OtherHome", Type: C.Tailscale})}
	cfg.Proxies["OtherHome"] = adapter.NewProxy(otherHome)
	tunnel.UpdateProxies(cfg.Proxies, cfg.Providers)
	if got := resolveHomeDialerProxy("OtherHome", g.home.Name()); got != "" {
		t.Fatalf("home proxy should never be accepted as DialerProxy, got %q", got)
	}
}

func TestHomeAllowDevicesTargetsLimitAndProbe(t *testing.T) {
	off := false
	s := homeSettings{
		Targets:      []string{"192.168.50.0/24", "100.64.0.0/10", "nas.family.ts.net"},
		AllowSubnets: &off,
		AllowDevices: true,
	}
	active := s.activeTargets()
	want := []string{"100.64.0.0/10", "nas.family.ts.net", "fd7a:115c:a1e0::/48"}
	if len(active) != len(want) {
		t.Fatalf("activeTargets = %v, want %v", active, want)
	}
	for i := range want {
		if active[i] != want[i] {
			t.Fatalf("activeTargets[%d] = %q, want %q (all=%v)", i, active[i], want[i], active)
		}
	}
	if len(s.Targets) != 3 {
		t.Fatalf("activeTargets mutated s.Targets: %v", s.Targets)
	}

	// AllowDevices alone appends IPv4 + IPv6 device ranges and keeps subnets=false.
	devOnly := homeSettings{AllowDevices: true}
	devTargets := devOnly.activeTargets()
	if len(devTargets) != 2 || devTargets[0] != "100.64.0.0/10" || devTargets[1] != "fd7a:115c:a1e0::/48" {
		t.Fatalf("devOnly.activeTargets() = %v", devTargets)
	}
	_, gDev, err := prepareDocument(testHomeDocument(t, devTargets))
	if err != nil {
		t.Fatal(err)
	}
	if gDev.home.subnets {
		t.Fatal("device ranges must not enable subnet routes")
	}
	for _, ip := range []string{"100.64.0.2", "fd7a:115c:a1e0::2"} {
		if !gDev.home.allowed(&C.Metadata{DstIP: netip.MustParseAddr(ip)}) {
			t.Fatalf("expected device IP %s to be allowed", ip)
		}
	}

	// Up to 68 targets (e.g. 64 custom + 2 device ranges) are accepted; 69 rejected.
	targets66 := make([]string, 0, 66)
	for i := 0; i < 64; i++ {
		targets66 = append(targets66, netip.PrefixFrom(netip.AddrFrom4([4]byte{10, 0, byte(i), 0}), 24).String())
	}
	targets66 = append(targets66, "100.64.0.0/10", "fd7a:115c:a1e0::/48")
	if _, _, err := prepareDocument(testHomeDocument(t, targets66)); err != nil {
		t.Fatalf("66 targets (64 custom + 2 device ranges) should succeed: %v", err)
	}
	targets69 := make([]string, 0, 69)
	for i := 0; i < 69; i++ {
		targets69 = append(targets69, netip.PrefixFrom(netip.AddrFrom4([4]byte{10, 1, byte(i), 0}), 24).String())
	}
	if _, _, err := prepareDocument(testHomeDocument(t, targets69)); err != errHome {
		t.Fatalf("69 targets should fail with errHome, got %v", err)
	}

	// ProbeHost on 100.64.0.0/10 or fd7a:115c:a1e0::/48 succeeds in startWith when AllowDevices is true.
	oldDir, oldRunning, oldMode := C.Path.HomeDir(), isRunning, tunnel.Mode()
	defer func() {
		C.SetHomeDir(oldDir)
		isRunning = oldRunning
		tunnel.SetMode(oldMode)
	}()
	C.SetHomeDir(filepath.Join(t.TempDir(), "files"))
	owner := filepath.Join(C.Path.HomeDir(), ".runtime-owners", "7")
	if err := os.MkdirAll(filepath.Dir(owner), 0700); err != nil {
		t.Fatal(err)
	}
	if err := os.MkdirAll(homeRoot(), 0700); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(owner, []byte(testHomeSource), 0600); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(homeRoot(), "identity"), []byte(testHomeSource), 0600); err != nil {
		t.Fatal(err)
	}
	isRunning = true
	tunnel.SetMode(tunnel.Rule)
	for _, probeIP := range []string{"100.64.0.2", "fd7a:115c:a1e0::2"} {
		cfgSettings := homeSettings{
			Enabled:      true,
			Hostname:     "SlClash",
			Revision:     testHomeRev,
			AllowDevices: true,
			ProbeHost:    probeIP,
			ProbePort:    443,
			Scopes:       []string{"7:" + testHomeSource},
		}
		raw, _ := json.Marshal(cfgSettings)
		if err := os.WriteFile(filepath.Join(homeRoot(), "settings.json"), raw, 0600); err != nil {
			t.Fatal(err)
		}
		_, gProbe, err := prepareDocument(testHomeDocument(t, cfgSettings.activeTargets()))
		if err != nil {
			t.Fatal(err)
		}
		stubCreate := func(opt outbound.TailscaleOption) (C.ProxyAdapter, homeInspector, homePinger, error) {
			fake := &testHomeService{
				Base:   outbound.NewBase(outbound.BaseOption{Name: opt.Name, Type: C.Tailscale}),
				called: make(chan C.Metadata, 2),
				closed: make(chan struct{}),
			}
			return fake, func(context.Context, bool) (homeAccount, error) {
				return homeAccount{State: "connected"}, nil
			}, nil, nil
		}
		if status := gProbe.home.startWith(false, stubCreate); status != "connecting" {
			t.Fatalf("startWith(probe=%s) = %q, want connecting", probeIP, status)
		}
		if gProbe.home.live == nil || gProbe.home.live.target.DstIP != netip.MustParseAddr(probeIP) || gProbe.home.live.target.DstPort != 443 {
			t.Fatalf("unexpected probe target for %s: %+v", probeIP, gProbe.home.live)
		}
		_ = gProbe.home.Close()
	}
}

func TestHomeAuthorizeStripsUnauthorizedHost(t *testing.T) {
	_, g, err := prepareDocument(testHomeDocument(t, []string{"192.168.1.0/24", "nas.family.ts.net"}))
	if err != nil {
		t.Fatal(err)
	}
	fake := &testHomeService{
		Base:   outbound.NewBase(outbound.BaseOption{Name: "home-auth-test", Type: C.Tailscale, UDP: true}),
		called: make(chan C.Metadata, 4),
		closed: make(chan struct{}),
	}
	h := g.home
	h.live = &homeSession{proxy: fake}

	// a) Unauthorized host + authorized DstIP succeeds and forwards cloned metadata with Host cleared,
	// without mutating caller's Metadata.
	lanIP := netip.MustParseAddr("192.168.1.10")
	mTCP := &C.Metadata{NetWork: C.TCP, Host: "nas.lan", DstIP: lanIP, DstPort: 443}
	conn, err := h.DialContext(context.Background(), mTCP)
	if err != nil {
		t.Fatalf("DialContext for authorized DstIP with unauthorized host failed: %v", err)
	}
	_ = conn.Close()
	if mTCP.Host != "nas.lan" {
		t.Fatalf("caller Metadata.Host was mutated: got %q, want %q", mTCP.Host, "nas.lan")
	}
	gotTCP := <-fake.called
	if gotTCP.Host != "" || gotTCP.DstIP != lanIP || gotTCP.DstPort != 443 {
		t.Fatalf("forwarded TCP metadata = %+v, want Host=\"\" and DstIP=%v", gotTCP, lanIP)
	}

	mUDP := &C.Metadata{NetWork: C.UDP, Host: "nas.lan", DstIP: lanIP, DstPort: 53}
	pc, err := h.ListenPacketContext(context.Background(), mUDP)
	if err != nil {
		t.Fatalf("ListenPacketContext for authorized DstIP with unauthorized host failed: %v", err)
	}
	_ = pc.Close()
	if mUDP.Host != "nas.lan" {
		t.Fatalf("caller UDP Metadata.Host was mutated: got %q, want %q", mUDP.Host, "nas.lan")
	}
	gotUDP := <-fake.called
	if gotUDP.Host != "" || gotUDP.DstIP != lanIP || gotUDP.DstPort != 53 {
		t.Fatalf("forwarded UDP metadata = %+v, want Host=\"\" and DstIP=%v", gotUDP, lanIP)
	}

	// b) Unauthorized host + unauthorized DstIP is rejected with errHome.
	evil := &C.Metadata{NetWork: C.TCP, Host: "evil.example.com", DstIP: netip.MustParseAddr("1.1.1.1"), DstPort: 443}
	if _, err := h.DialContext(context.Background(), evil); err != errHome {
		t.Fatalf("DialContext for unauthorized destination = %v, want errHome", err)
	}
	if _, err := h.ListenPacketContext(context.Background(), evil); err != errHome {
		t.Fatalf("ListenPacketContext for unauthorized destination = %v, want errHome", err)
	}
	if len(fake.called) != 0 {
		t.Fatalf("rejected destination should not reach proxy, got %d calls", len(fake.called))
	}

	// c) Authorized .ts.net FQDN preserves m.Host.
	magic := &C.Metadata{NetWork: C.TCP, Host: "nas.family.ts.net", DstIP: lanIP, DstPort: 443}
	conn, err = h.DialContext(context.Background(), magic)
	if err != nil {
		t.Fatalf("DialContext for authorized .ts.net FQDN failed: %v", err)
	}
	_ = conn.Close()
	gotMagic := <-fake.called
	if gotMagic.Host != "nas.family.ts.net" {
		t.Fatalf("authorized FQDN Host was not preserved: got %q", gotMagic.Host)
	}
	magicUDP := &C.Metadata{NetWork: C.UDP, Host: "nas.family.ts.net", DstPort: 53}
	pc, err = h.ListenPacketContext(context.Background(), magicUDP)
	if err != nil {
		t.Fatalf("ListenPacketContext for authorized .ts.net FQDN failed: %v", err)
	}
	_ = pc.Close()
	gotMagicUDP := <-fake.called
	if gotMagicUDP.Host != "nas.family.ts.net" {
		t.Fatalf("authorized UDP FQDN Host was not preserved: got %q", gotMagicUDP.Host)
	}
}

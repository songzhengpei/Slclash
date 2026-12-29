package main

import (
	"bytes"
	"encoding/base64"
	"encoding/json"
	"errors"
	"net/netip"
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"strings"

	"github.com/metacubex/mihomo/adapter"
	"github.com/metacubex/mihomo/adapter/outbound"
	"github.com/metacubex/mihomo/config"
	C "github.com/metacubex/mihomo/constant"
	"github.com/metacubex/mihomo/dns"
	"github.com/metacubex/mihomo/rules"
	RW "github.com/metacubex/mihomo/rules/wrapper"
)

const homeHeader = "# slclash-home-v1 "

var errHome = errors.New("home network unavailable")
var homeLabel = regexp.MustCompile("^[a-zA-Z0-9]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?$")
var homeRevision = regexp.MustCompile("^[a-f0-9]{32}$")
var homeRanges = []netip.Prefix{
	netip.MustParsePrefix("10.0.0.0/8"), netip.MustParsePrefix("172.16.0.0/12"),
	netip.MustParsePrefix("192.168.0.0/16"), netip.MustParsePrefix("100.64.0.0/10"), netip.MustParsePrefix("fd7a:115c:a1e0::/48"),
}
var homeDeviceTargets = []string{"100.64.0.0/10", "fd7a:115c:a1e0::/48"}
var homeTailscaleRanges = []netip.Prefix{
	netip.MustParsePrefix("100.64.0.0/10"), netip.MustParsePrefix("fd7a:115c:a1e0::/48"),
}

type homeBinding struct {
	Revision    string
	Scope       string
	Targets     []string
	DialerProxy string `json:"dialerProxy,omitempty"`
}

type homeSettings struct {
	Revision      string
	Enabled       bool
	Hostname      string
	Targets       []string
	ProbeHost     string
	ProbePort     uint16
	Scopes        []string
	AllProfiles   bool
	AllowSubnets  *bool
	AllowDevices  bool `json:"allowDevices,omitempty"`
	HomeWifi      *homeWifi
	DialerProxies map[string]string `json:"dialerProxies,omitempty"`
}

func validHomeDialerProxy(name string) bool {
	if len(name) > 256 {
		return false
	}
	for _, r := range name {
		if r < 0x20 || r == 0x7f {
			return false
		}
	}
	return true
}

func (s homeSettings) activeTargets() []string {
	var out []string
	if s.AllowSubnets == nil || *s.AllowSubnets {
		if !s.AllowDevices {
			return s.Targets
		}
		out = append(out, s.Targets...)
	} else {
		for _, target := range s.Targets {
			if p, ok := homePrefix(target); ok && p.Addr().Is4() && p.Addr().IsPrivate() {
				continue
			}
			out = append(out, target)
		}
	}
	if s.AllowDevices {
		for _, cidr := range homeDeviceTargets {
			if !slices.Contains(out, cidr) {
				out = append(out, cidr)
			}
		}
	}
	return out
}

func isHomeTailscaleIP(ip netip.Addr) bool {
	for _, r := range homeTailscaleRanges {
		if r.Contains(ip) {
			return true
		}
	}
	return false
}

func homeRoot() string {
	return filepath.Join(C.Path.HomeDir(), "..", "no_backup", "slclash-home")
}

// CMFA permits absolute paths. Keep user-authored nodes and local provider
// files away from the device-owned state tree, even on disabled profiles.
func guardHomeState(raw *config.RawConfig) error {
	check := func(m map[string]any) error {
		for key, value := range m {
			switch strings.ToLower(strings.ReplaceAll(key, "_", "-")) {
			case "path", "state-dir":
				if path, ok := value.(string); ok {
					resolved := filepath.Clean(C.Path.Resolve(path))
					if rel, err := filepath.Rel(homeRoot(), resolved); err == nil && filepath.IsLocal(rel) {
						return errHome
					}
				}
			}
		}
		return nil
	}
	for _, p := range raw.Proxy {
		if err := check(p); err != nil {
			return err
		}
	}
	for _, p := range raw.ProxyProvider {
		if err := check(p); err != nil {
			return err
		}
		if nodes, ok := p["payload"].([]any); ok {
			for _, node := range nodes {
				if entry, ok := node.(map[string]any); ok {
					if err := check(entry); err != nil {
						return err
					}
				}
			}
		}
	}
	for _, p := range raw.RuleProvider {
		if err := check(p); err != nil {
			return err
		}
	}
	return nil
}

func (b homeBinding) settings() (homeSettings, error) {
	var s homeSettings
	buf, err := os.ReadFile(filepath.Join(homeRoot(), "settings.json"))
	if err != nil || json.Unmarshal(buf, &s) != nil || !s.Enabled || s.Revision != b.Revision ||
		(!s.AllProfiles && !slices.Contains(s.Scopes, b.Scope)) || !slices.Equal(s.activeTargets(), b.Targets) ||
		!homeLabel.MatchString(s.Hostname) || (s.ProbeHost != "" && s.ProbePort == 0) ||
		!validHomeDialerProxy(b.DialerProxy) ||
		strings.TrimSpace(b.DialerProxy) != strings.TrimSpace(s.DialerProxies[b.Scope]) {
		return s, errHome
	}
	// A reused numeric profile id must not inherit the previous source's grant.
	id, owner, ok := strings.Cut(b.Scope, ":")
	if !ok || !homeRevision.MatchString(owner) || id == "" || strings.Trim(id, "0123456789") != "" {
		return s, errHome
	}
	actual, err := os.ReadFile(filepath.Join(C.Path.HomeDir(), ".runtime-owners", id))
	if err != nil || string(actual) != owner {
		return s, errHome
	}
	return s, nil
}

type homeDomain string

func (d homeDomain) MatchDomain(s string) bool {
	return strings.EqualFold(string(d), strings.TrimSuffix(s, "."))
}

func homePrefix(target string) (netip.Prefix, bool) {
	prefix, err := netip.ParsePrefix(target)
	if err != nil {
		ip, e := netip.ParseAddr(target)
		if e != nil || ip.Zone() != "" {
			return netip.Prefix{}, false
		}
		prefix = netip.PrefixFrom(ip, ip.BitLen())
	}
	if prefix != prefix.Masked() {
		return netip.Prefix{}, false
	}
	for _, r := range homeRanges {
		if r.Contains(prefix.Addr()) && prefix.Bits() >= r.Bits() {
			return prefix, true
		}
	}
	return netip.Prefix{}, false
}

func homeFQDN(target string) bool {
	labels := strings.Split(target, ".")
	if len(target) > 253 || len(labels) < 4 || !strings.HasSuffix(strings.ToLower(target), ".ts.net") {
		return false
	}
	for _, l := range labels {
		if !homeLabel.MatchString(l) {
			return false
		}
	}
	return true
}

// Attach only after ParseRawConfig has built both include-all and GLOBAL.
// No tsnet object, dial or DNS registration is created during validation.
func prepareHome(buf []byte, cfg *config.Config) (*homeAdapter, error) {
	if !bytes.HasPrefix(buf, []byte(homeHeader)) {
		return nil, nil
	}
	line, _, _ := bytes.Cut(buf[len(homeHeader):], []byte("\n"))
	raw, err := base64.URLEncoding.DecodeString(strings.TrimSpace(string(line)))
	var b homeBinding
	if err != nil || json.Unmarshal(raw, &b) != nil || !homeRevision.MatchString(b.Revision) || len(b.Targets) > 68 || !validHomeDialerProxy(b.DialerProxy) {
		return nil, errHome
	}
	name := "sl-home-" + b.Revision
	if cfg.Proxies[name] != nil || cfg.Providers[name] != nil {
		return nil, errHome
	}
	h := &homeAdapter{Base: outbound.NewBase(outbound.BaseOption{Name: name, Type: C.Tailscale, UDP: true}), binding: b}
	var first []C.Rule
	var policies []dns.Policy
	for _, target := range b.Targets {
		typ, payload := "DOMAIN", strings.ToLower(target)
		if prefix, ok := homePrefix(target); ok {
			h.nets = append(h.nets, prefix)
			typ, payload = "IP-CIDR", prefix.String()
			if prefix.Addr().IsPrivate() && prefix.Addr().Is4() {
				h.subnets = true
			}
		} else if homeFQDN(target) {
			h.domains = append(h.domains, homeDomain(payload))
			policies = append(policies, dns.Policy{Matcher: homeDomain(payload), NameServers: []dns.NameServer{{Net: "tailscale", Addr: name}}})
		} else {
			return nil, errHome
		}
		r, err := rules.ParseRule(typ, payload, name, []string{"no-resolve"}, nil)
		if err != nil {
			return nil, errHome
		}
		first = append(first, RW.NewRuleWrapper(r))
	}
	cfg.Proxies[name] = adapter.NewProxy(h)
	cfg.Rules = append(first, cfg.Rules...)
	cfg.DNS.NameServerPolicy = append(policies, cfg.DNS.NameServerPolicy...)
	return h, nil
}

func isHomeProxy(p C.Proxy) bool {
	if p == nil {
		return false
	}
	_, ok := p.Adapter().(*homeAdapter)
	return ok
}

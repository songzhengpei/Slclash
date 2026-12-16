package configfixture

import (
	"bytes"
	"context"
	"errors"
	"net/url"
	"os"
	"os/exec"
	"testing"
	"time"

	"github.com/metacubex/mihomo/adapter/outbound"
	"github.com/metacubex/mihomo/adapter/outboundgroup"
	"github.com/metacubex/mihomo/adapter/provider"
	"github.com/metacubex/mihomo/component/profile/cachefile"
	"github.com/metacubex/mihomo/config"
	C "github.com/metacubex/mihomo/constant"
	RP "github.com/metacubex/mihomo/rules/provider"
	"github.com/metacubex/mihomo/tunnel"
)

// Invalid URL escapes fail inside HTTPVehicle.Read before DNS or a dial.
// Zero intervals keep this deterministic: no polling or health checks.
const readinessYAML = `
proxy-providers:
  primary: {type: http, path: primary.yaml, url: 'http://%zz/primary'}
  backup: {type: http, path: backup.yaml, url: 'http://%zz/backup'}
  unused: {type: http, path: unused.yaml, url: 'http://%zz/unused'}
rule-providers:
  domains: {type: http, path: domains.yaml, behavior: domain, url: 'http://%zz/domains'}
proxies:
  - {name: local, type: socks5, server: 192.0.2.1, port: 1080}
proxy-groups:
  - {name: standard, type: select, use: [primary]}
  - {name: block, type: select, use: [primary], empty-fallback: REJECT}
  - {name: bypass, type: select, use: [primary], empty-fallback: DIRECT}
  - {name: mixed, type: select, use: [primary], proxies: [local, DIRECT]}
  - {name: alternate, type: select, use: [primary, backup]}
  - {name: filtered, type: select, use: [primary], filter: '^chosen$'}
rules:
  - DOMAIN,standard.test,standard
  - DOMAIN,block.test,block
  - DOMAIN,bypass.test,bypass
  - DOMAIN,mixed.test,mixed
  - DOMAIN,alternate.test,alternate
  - DOMAIN,filtered.test,filtered
  - RULE-SET,domains,alternate
  - MATCH,REJECT
`

const readinessMembers = `
proxies:
  - {name: first, type: socks5, server: 192.0.2.2, port: 1080}
  - {name: chosen, type: socks5, server: 192.0.2.3, port: 1080}
`

// Initial opens a process-wide cachefile singleton. RuleSet.Match also
// consults the process-wide tunnel. Keep both out of other config fixtures.
func runReadinessCase(t *testing.T, check func(*config.Config)) {
	t.Helper()
	const child = "SLCLASH_READINESS_CHILD"
	if os.Getenv(child) != "1" {
		exe, err := os.Executable()
		if err != nil {
			t.Fatal(err)
		}
		home := t.TempDir()
		ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
		defer cancel()
		cmd := exec.CommandContext(ctx, exe, "-test.run=^"+t.Name()+"$", "-test.v")
		cmd.Env = append(os.Environ(), child+"=1", "HOME="+home, "USERPROFILE="+home, "XDG_CONFIG_HOME="+home)
		out, err := cmd.CombinedOutput()
		if err != nil || !bytes.Contains(out, []byte("--- PASS: "+t.Name()+" (")) {
			t.Fatalf("isolated fixture did not pass: %v\n%s", err, out)
		}
		t.Logf("%s", out)
		return
	}

	C.SetHomeDir(t.TempDir())
	cfg, err := config.Parse([]byte(readinessYAML))
	if err != nil {
		t.Fatal(err)
	}
	tunnel.UpdateRules(cfg.Rules, cfg.SubRules, cfg.RuleProviders)
	t.Cleanup(func() {
		if cache := cachefile.Cache(); cache.DB != nil {
			if err := cache.Close(); err != nil {
				t.Error(err)
			}
		}
	})
	check(cfg)
}

func requireOfflineFailure(t *testing.T, err error) {
	t.Helper()
	var escape url.EscapeError
	if !errors.As(err, &escape) {
		t.Fatalf("expected failure parsing the offline URL, got %v", err)
	}
}

// This simple TCP fixture has no PASS, rematch or sub-rules. Check the
// first actual Rule.Match and the selected object, stopping before Dial.
func checkReadinessRoute(t *testing.T, cfg *config.Config, host, target string, want C.Proxy) {
	t.Helper()
	md := &C.Metadata{NetWork: C.TCP, Host: host, DstPort: 443}
	for _, rule := range cfg.Rules {
		ok, name := rule.Match(md, C.RuleMatchHelper{})
		if !ok {
			continue
		}
		if name != target {
			t.Fatalf("%s matched %s -> %s, want %s", host, rule.RuleType(), name, target)
		}
		leaf := cfg.Proxies[name]
		if group, ok := leaf.Adapter().(*outboundgroup.Selector); ok {
			if now := group.Now(); now != want.Name() {
				t.Fatalf("%s now = %s, want %s", name, now, want.Name())
			}
			leaf = group.Unwrap(md, false)
		}
		if leaf != want || leaf.Unwrap(md, false) != nil {
			t.Fatalf("%s -> %s: expected exact leaf %s from %q, got %v", host, name, want.Name(), want.ProxyInfo().ProviderName, leaf)
		}
		t.Logf("%s -> %s -> %s (%s, provider %q)", host, name, leaf.Name(), leaf.Type(), leaf.ProxyInfo().ProviderName)
		return
	}
	t.Fatalf("no rule matched %s", host)
}

func TestProviderReadinessEmptyFallbacks(t *testing.T) {
	runReadinessCase(t, func(cfg *config.Config) {
		p := cfg.Providers["primary"]
		requireOfflineFailure(t, p.Initial())
		if p.Count() != 0 {
			t.Fatalf("cold provider count = %d", p.Count())
		}
		for _, tc := range []struct{ group, fallback string }{
			{"standard", "COMPATIBLE"}, {"block", "REJECT"}, {"bypass", "DIRECT"},
		} {
			group := cfg.Proxies[tc.group].Adapter().(*outboundgroup.Selector)
			want := cfg.Proxies[tc.fallback]
			if all := group.Proxies(); len(all) != 1 || all[0] != want || group.EmptyFallback() != want {
				t.Fatalf("%s should expose only %s", tc.group, tc.fallback)
			}
			checkReadinessRoute(t, cfg, tc.group+".test", tc.group, want)
		}
		if _, ok := cfg.Proxies["COMPATIBLE"].Adapter().(*outbound.Direct); !ok {
			t.Fatal("review default fallback: COMPATIBLE implementation changed")
		}

		checkReadinessRoute(t, cfg, "mixed.test", "mixed", cfg.Proxies["local"])
		mixed := cfg.Proxies["mixed"].Adapter().(*outboundgroup.Selector)
		if err := mixed.Set("DIRECT"); err != nil {
			t.Fatal(err)
		}
		checkReadinessRoute(t, cfg, "mixed.test", "mixed", cfg.Proxies["DIRECT"])
	})
}

func TestProviderReadinessSelectionRecovery(t *testing.T) {
	runReadinessCase(t, func(cfg *config.Config) {
		p := cfg.Providers["primary"].(*provider.ProxySetProvider)
		requireOfflineFailure(t, p.Initial())
		checkReadinessRoute(t, cfg, "standard.test", "standard", cfg.Proxies["COMPATIBLE"])
		update := func(data string, count int) {
			t.Helper()
			if _, _, err := p.SideUpdate([]byte(data)); err != nil {
				t.Fatal(err)
			}
			if p.Count() != count {
				t.Fatalf("primary count = %d, want %d", p.Count(), count)
			}
		}
		update(readinessMembers, 2)
		group := cfg.Proxies["standard"].Adapter().(*outboundgroup.Selector)
		if err := group.Set("chosen"); err != nil {
			t.Fatal(err)
		}
		chosen := p.Proxies()[1]
		checkReadinessRoute(t, cfg, "standard.test", "standard", chosen)
		checkReadinessRoute(t, cfg, "filtered.test", "filtered", chosen)

		// An invalid empty update retains old members. A valid replacement
		// can remove a selected member and leave no filter matches.
		if _, _, err := p.SideUpdate([]byte("proxies: []")); err == nil {
			t.Fatal("unexpectedly accepted an empty provider")
		}
		checkReadinessRoute(t, cfg, "standard.test", "standard", chosen)
		update("proxies: [{name: first, type: socks5, server: 192.0.2.2, port: 1080}]", 1)
		checkReadinessRoute(t, cfg, "standard.test", "standard", p.Proxies()[0])
		checkReadinessRoute(t, cfg, "filtered.test", "filtered", cfg.Proxies["COMPATIBLE"])
		update(readinessMembers, 2)
		checkReadinessRoute(t, cfg, "standard.test", "standard", p.Proxies()[1])
		checkReadinessRoute(t, cfg, "filtered.test", "filtered", p.Proxies()[1])
	})
}

func TestProviderReadinessCacheAndRuleSource(t *testing.T) {
	runReadinessCase(t, func(cfg *config.Config) {
		backup := cfg.Providers["backup"].(*provider.ProxySetProvider)
		if err := os.WriteFile(backup.Vehicle().Path(), []byte(readinessMembers), 0600); err != nil {
			t.Fatal(err)
		}
		if err := backup.Initial(); err != nil {
			t.Fatal(err)
		}
		if backup.Count() != 2 || backup.Proxies()[0].ProxyInfo().ProviderName != "backup" {
			t.Fatal("expected members from backup cache")
		}
		cached := backup.Proxies()[0]
		requireOfflineFailure(t, backup.Update())
		requireOfflineFailure(t, cfg.Providers["primary"].Initial())
		requireOfflineFailure(t, cfg.Providers["unused"].Initial())
		checkReadinessRoute(t, cfg, "alternate.test", "alternate", cached)

		domains := cfg.RuleProviders["domains"].(*RP.RuleSetProvider)
		requireOfflineFailure(t, domains.Initial())
		if domains.Count() != 0 {
			t.Fatal("expected a cold rule provider")
		}
		checkReadinessRoute(t, cfg, "policy.test", "REJECT", cfg.Proxies["REJECT"])
		if _, _, err := domains.SideUpdate([]byte("payload:\n  - policy.test\n")); err != nil {
			t.Fatal(err)
		}
		checkReadinessRoute(t, cfg, "policy.test", "alternate", cached)
		requireOfflineFailure(t, domains.Update())
		checkReadinessRoute(t, cfg, "policy.test", "alternate", cached)
		checkReadinessRoute(t, cfg, "other.test", "REJECT", cfg.Proxies["REJECT"])
	})
}

package main

import (
	"fmt"

	"github.com/metacubex/mihomo/adapter/outboundgroup"
	"github.com/metacubex/mihomo/config"
	C "github.com/metacubex/mihomo/constant"
	"github.com/metacubex/mihomo/tunnel"
)

// With include-all-proxies Mihomo may insert the fallback into a synthetic
// static provider before the kernel starts. Runtime provider membership alone
// cannot distinguish that from an explicit proxies: [DIRECT] or [REJECT].
func hasExplicitFallbackMember(mapping map[string]any) bool {
	target, _ := mapping["empty-fallback"].(string)
	if target == "" {
		return false
	}
	// Exclusions can remove even statically listed members. If the sole
	// result equals the fallback and its origin is ambiguous, avoid promotion.
	for _, key := range []string{"exclude-type", "exclude-filter"} {
		if exclusion, _ := mapping[key].(string); exclusion != "" {
			return false
		}
	}
	proxies, _ := mapping["proxies"].([]any)
	for _, proxy := range proxies {
		if proxy == target {
			return true
		}
	}
	return false
}

func (groups groupManifest) usesEmptyFallback(group outboundgroup.ProxyGroup, members []C.Proxy) bool {
	if len(members) != 1 {
		return false
	}
	g, ok := group.(interface{ EmptyFallback() C.Proxy })
	return ok && members[0] == g.EmptyFallback() && !groups.explicitFallbackMembers[group.Name()]
}

// Verify materialized routes after hub.ApplyConfig has initialized providers.
// This proves structural readiness, not remote reachability. Do not touch
// providers, start a traffic probe, or assume every configured source is used.
// The boolean marks a usable but degraded route. It must not displace the
// last complete generation, even after repeated successful applications.
func checkDependencies(cfg *config.Config, groups groupManifest, mode tunnel.TunnelMode, chosen map[string]string) (bool, error) {
	degraded := false
	switch mode {
	case tunnel.Direct:
		return false, nil
	}
	checked := map[C.Proxy]bool{}
	visiting := map[C.Proxy]bool{}
	var checkProxy func(C.Proxy) error
	checkProxy = func(p C.Proxy) error {
		if p == nil {
			return fmt.Errorf("missing route target")
		}
		if checked[p] {
			return nil
		}
		if visiting[p] {
			return fmt.Errorf("cyclic route target %q", p.Name())
		}
		visiting[p] = true
		defer delete(visiting, p)
		if group, ok := p.Adapter().(outboundgroup.ProxyGroup); ok {
			members := group.Proxies()
			// Mihomo synthesizes a single COMPATIBLE (direct) proxy when a group has
			// no effective members. Do not mistake it for a real downloaded member.
			// Explicit DIRECT / REJECT fallbacks and real top-level alternatives work.
			if len(members) == 0 || (len(members) == 1 && members[0] == cfg.Proxies["COMPATIBLE"]) {
				return fmt.Errorf("group %q has no effective members", p.Name())
			}
			if groups.usesEmptyFallback(group, members) {
				degraded = true
			} else if selected := chosen[p.Name()]; selected != "" && p.Type() == C.Selector {
				present := false
				for _, member := range members {
					if member.Name() == selected {
						present = true
						break
					}
				}
				if !present {
					return fmt.Errorf("selected member unavailable in %q", p.Name())
				}
			}
			if p.Type() == C.LoadBalance {
				// The chosen branch depends on the future flow. Check each possible
				// branch instead of calling the balancer with made-up metadata.
				for _, member := range members {
					if err := checkProxy(member); err != nil {
						return err
					}
				}
			} else if err := checkProxy(group.Unwrap(&C.Metadata{NetWork: C.TCP}, false)); err != nil {
				return err
			}
		} else if via := p.ProxyInfo().DialerProxy; via != "" {
			// proxydialer.ByName looks up this hop in tunnel.Proxies() only.
			if cfg.Proxies[via] == nil {
				return fmt.Errorf("missing dialer proxy for %q", p.Name())
			}
			if err := checkProxy(cfg.Proxies[via]); err != nil {
				return err
			}
		}
		checked[p] = true
		return nil
	}
	if mode == tunnel.Global {
		err := checkProxy(cfg.Proxies["GLOBAL"])
		return degraded, err
	}
	visited := map[string]bool{}
	var checkRules func([]C.Rule) error
	checkRules = func(rules []C.Rule) error {
		for _, rule := range rules {
			if wrapped, ok := rule.(C.RuleWrapper); ok && wrapped.IsDisabled() {
				continue
			}
			for _, src := range rule.ProviderNames() {
				if rp := cfg.RuleProviders[src]; rp == nil || rp.Count() == 0 {
					return fmt.Errorf("rule source %q unavailable", src)
				}
			}
			name := rule.Adapter()
			if rule.RuleType() == C.SubRules {
				if !visited[name] {
					visited[name] = true
					if err := checkRules(cfg.SubRules[name]); err != nil {
						return err
					}
				}
				continue
			}
			if err := checkProxy(cfg.Proxies[name]); err != nil {
				return err
			}
			if rule.RuleType() == C.MATCH && (name == "DIRECT" || name == "REJECT" || name == "REJECT-DROP") {
				break
			}
		}
		return nil
	}
	err := checkRules(cfg.Rules)
	return degraded, err
}

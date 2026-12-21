package main

import (
	"sort"

	"github.com/metacubex/mihomo/config"
)

// Keep provider identities inside the core. The app already has the exact
// submitted keys. Sort by UTF-8 bytes before ParseRawConfig adds implicit
// providers. Empty and missing are distinct, and the wire size is bounded.
func providerKeys(declared map[string]map[string]any) []string {
	if len(declared) == 0 || len(declared) > 512 {
		return nil
	}
	keys := make([]string, 0, len(declared))
	for name := range declared {
		keys = append(keys, name)
	}
	sort.Strings(keys)
	return keys
}

// Called only for the matching committed document. Count does not initiate
// refreshes or probes. The sample does not establish freshness or reachability.
func addProviderSizes(out map[string]any, cfg *config.Config, groups groupManifest) {
	if len(groups.proxySources) > 0 {
		sizes := make([]int, len(groups.proxySources))
		for i, name := range groups.proxySources {
			p := cfg.Providers[name]
			if p == nil || p.Name() != name {
				sizes = nil
				break
			}
			sizes[i] = p.Count()
			if sizes[i] < 0 || sizes[i] > 0x7fffffff {
				sizes = nil
				break
			}
		}
		if sizes != nil {
			out["proxyProviderSizes"] = sizes
		}
	}
	if len(groups.ruleSources) > 0 {
		sizes := make([]int, len(groups.ruleSources))
		for i, name := range groups.ruleSources {
			p := cfg.RuleProviders[name]
			if p == nil || p.Name() != name {
				sizes = nil
				break
			}
			sizes[i] = p.Count()
			// MRS metadata is signed and supplied by the file, not a validated
			// enumeration. Withhold suspicious and non-portable values.
			if sizes[i] < 0 || sizes[i] > 0x7fffffff {
				sizes = nil
				break
			}
		}
		if sizes != nil {
			out["ruleProviderSizes"] = sizes
		}
	}
}

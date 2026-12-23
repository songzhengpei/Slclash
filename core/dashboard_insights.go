package main

import (
	"os"
	"sort"
	"strings"

	"github.com/metacubex/mihomo/component/memory"
	C "github.com/metacubex/mihomo/constant"
	"github.com/metacubex/mihomo/tunnel"
	"github.com/metacubex/mihomo/tunnel/statistic"
)

type dashboardRank struct {
	Name  string `json:"name"`
	Bytes int64  `json:"bytes"`
}

// Keep the unparameterized D01 reply intact. Only look at the selected
// fields, and never send addresses, process names or raw rules to the UI.
func handleDashboardInsights(fields string) map[string]any {
	wanted := make(map[string]bool)
	for _, field := range strings.Fields(fields) {
		wanted[field] = true
	}
	out := make(map[string]any)
	if wanted["ruleHits"] || wanted["composition"] {
		for field := range wanted {
			if digest, ok := strings.CutPrefix(field, "sha256="); ok {
				dashboardInstalled(out, digest, wanted["ruleHits"], wanted["composition"])
				break
			}
		}
	}
	if wanted["runtime"] || wanted["ranking"] {
		dashboardConnections(out, statistic.DefaultManager, wanted["runtime"], wanted["ranking"])
	}
	if wanted["runtime"] {
		if info, err := memory.GetMemoryInfo(int32(os.Getpid())); err == nil && info != nil && info.RSS > 0 {
			out["memoryBytes"] = info.RSS
		}
	}
	if wanted["rules"] {
		out["rules"] = dashboardRules(tunnel.Rules())
	}
	return out
}

// An acknowledged document may have been replaced while the request was
// crossing Binder. Never join counters from two installed configurations.
func dashboardInstalled(out map[string]any, digest string, hits, composition bool) {
	runLock.Lock()
	defer runLock.Unlock()
	if currentConfig == nil || digest == "" || digest != activeConfigSHA {
		return
	}
	if hits && tunnel.Mode() == tunnel.Rule {
		out["ruleHits"] = dashboardTargets(tunnel.Rules(), tunnel.Proxies())
	}
	if composition {
		up, down := statistic.DefaultManager.ProxyTotal()
		allUp, allDown := statistic.DefaultManager.Total()
		if up >= 0 && down >= 0 && allUp >= up && allDown >= down {
			out["composition"] = map[string]int64{"proxy": up + down, "total": allUp + allDown}
		}
	}
}

func dashboardTargets(rules []C.Rule, proxies map[string]C.Proxy) map[string]uint64 {
	counts := map[string]uint64{"policy": 0, "direct": 0, "reject": 0, "other": 0}
	for _, rule := range rules {
		wrapped, ok := rule.(C.RuleWrapper)
		if !ok {
			return nil
		}
		key := "other"
		if rule.RuleType() != C.SubRules {
			// Count the declared adapter, not the currently selected leaf.
			if p := proxies[rule.Adapter()]; p != nil {
				switch kind := p.Type(); kind {
				case C.Direct:
					key = "direct"
				case C.Reject, C.RejectDrop:
					key = "reject"
				default:
					if kind >= C.Relay && kind <= C.GostRelay {
						key = "policy"
					}
				}
			}
		}
		counts[key] += wrapped.HitCount()
	}
	return counts
}

func dashboardConnections(out map[string]any, manager *statistic.Manager, runtime, ranking bool) {
	var total, tcp, udp int
	counts := make(map[string]int64)
	manager.Range(func(tr statistic.Tracker) bool {
		total++
		info := tr.Info()
		if info == nil {
			return true
		}
		if runtime && info.Metadata != nil {
			switch info.Metadata.NetWork {
			case C.TCP:
				tcp++
			case C.UDP:
				udp++
			}
		}
		if ranking {
			if name := info.Chain.Last(); name != "" {
				counts[name] += info.UploadTotal.Load() + info.DownloadTotal.Load()
			}
		}
		return true
	})
	if runtime {
		out["connections"], out["tcp"], out["udp"] = total, tcp, udp
	}
	if !ranking {
		return
	}
	rows := make([]dashboardRank, 0, len(counts))
	for name, size := range counts {
		if size > 0 {
			rows = append(rows, dashboardRank{name, size})
		}
	}
	sort.Slice(rows, func(i, j int) bool {
		if rows[i].Bytes == rows[j].Bytes {
			return rows[i].Name < rows[j].Name
		}
		return rows[i].Bytes > rows[j].Bytes
	})
	out["ranking"] = rows[:min(3, len(rows))]
}

// Same counters as /rules. An unwrapped rule means totals are incomplete.
// Rule-set and compound hits remain "other": their leaf type isn't known.
func dashboardRules(rules []C.Rule) map[string]uint64 {
	if len(rules) == 0 {
		return nil
	}
	hits := map[string]uint64{"domain": 0, "ip": 0, "other": 0}
	for _, rule := range rules {
		wrapped, ok := rule.(C.RuleWrapper)
		if !ok {
			return nil
		}
		key := "other"
		switch rule.RuleType() {
		case C.Domain, C.DomainSuffix, C.DomainKeyword, C.DomainRegex, C.DomainWildcard, C.GEOSITE:
			key = "domain"
		case C.GEOIP, C.SrcGEOIP, C.IPASN, C.SrcIPASN, C.IPCIDR, C.SrcIPCIDR, C.IPSuffix, C.SrcIPSuffix:
			key = "ip"
		}
		hits[key] += wrapped.HitCount()
	}
	return hits
}

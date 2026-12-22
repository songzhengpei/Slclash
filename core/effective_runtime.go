package main

import "github.com/metacubex/mihomo/hub/executor"

// Keep the digest check and scalar reads under the installation lock.
// Neither General nor DNS is safe to serialize as a whole.
func effectiveRuntime(expected string) map[string]any {
	runLock.Lock()
	defer runLock.Unlock()
	if currentConfig == nil || expected == "" || activeConfigSHA != expected {
		return nil
	}
	g := executor.GetGeneral()
	live := map[string]any{
		"mixed-port": g.MixedPort, "port": g.Port, "socks-port": g.SocksPort,
		"mode": g.Mode.String(), "log-level": g.LogLevel.String(), "ipv6": g.IPv6,
		"allow-lan": g.AllowLan, "tcp-concurrent": g.TCPConcurrent,
		"unified-delay": g.UnifiedDelay, "find-process-mode": g.FindProcessMode.String(),
		"keep-alive-interval": g.KeepAliveInterval, "geodata-loader": g.GeodataLoader,
		"sniffer": map[string]bool{"enable": g.Sniffing},
	}
	parsed := map[string]any{}
	if d := currentConfig.DNS; d != nil {
		parsed["dns"] = map[string]any{
			"enable": d.Enable, "enhanced-mode": d.EnhancedMode.String(), "ipv6": d.IPv6,
			"respect-rules": currentGroups.respectRules, "use-hosts": d.UseHosts,
		}
	}
	return map[string]any{
		"live": live, "parsed": parsed,
		"parsedCounts": map[string]int{
			"rules": len(currentConfig.Rules), "proxies": currentGroups.proxyCount,
			"proxy-groups": len(currentGroups.names),
		},
	}
}

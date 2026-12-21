package main

import (
	"github.com/metacubex/mihomo/config"
	"github.com/metacubex/mihomo/hub/executor"
)

// Never export the whole General: it includes authentication, tunnel and
// listener secrets. A late read must not describe a replacement profile.
func effectiveRuntime(expected string) map[string]any {
	runLock.Lock()
	defer runLock.Unlock()
	if currentConfig == nil || expected == "" || expected != activeConfigSHA {
		return nil
	}
	return runtimeSnapshot(expected, executor.GetGeneral(), currentConfig.DNS)
}

// Keep this allowlist separate from the API models. UA, provider URLs,
// credentials and network ranges may carry sensitive user data.
func runtimeSnapshot(expected string, g *config.General, d *config.DNS) map[string]any {
	live := map[string]any{
		"port": g.Port, "socks-port": g.SocksPort, "mixed-port": g.MixedPort,
		"redir-port": g.RedirPort, "tproxy-port": g.TProxyPort,
		"mode": g.Mode.String(), "log-level": g.LogLevel.String(), "ipv6": g.IPv6,
		"allow-lan": g.AllowLan, "bind-address": g.BindAddress, "tcp-concurrent": g.TCPConcurrent,
		"unified-delay": g.UnifiedDelay, "find-process-mode": g.FindProcessMode.String(),
		"interface-name": g.Interface, "routing-mark": g.RoutingMark,
		"geodata-mode": g.GeodataMode, "geodata-loader": g.GeodataLoader, "geosite-matcher": g.GeositeMatcher,
		"geo-auto-update": g.GeoAutoUpdate, "geo-update-interval": g.GeoUpdateInterval,
		"inbound-tfo": g.InboundTfo, "inbound-mptcp": g.InboundMPTCP,
		"keep-alive-idle": g.KeepAliveIdle, "keep-alive-interval": g.KeepAliveInterval,
		"disable-keep-alive": g.DisableKeepAlive, "etag-support": g.ETagSupport,
		"sniffer": map[string]any{"enable": g.Sniffing},
	}
	parsed := map[string]any{}
	if d != nil {
		parsed["dns"] = map[string]any{"enable": d.Enable, "ipv6": d.IPv6, "use-hosts": d.UseHosts,
			"prefer-h3": d.PreferH3, "ipv6-timeout": d.IPv6Timeout, "use-system-hosts": d.UseSystemHosts,
			"enhanced-mode": d.EnhancedMode.String(), "cache-algorithm": d.CacheAlgorithm, "cache-max-size": d.CacheMaxSize,
			"fake-ip-ttl": d.FakeIPTTL, "listen": d.Listen,
			"direct-nameserver-follow-policy": d.DirectFollowPolicy,
			"fallback-lazy-query":             d.FallbackLazyQuery,
			"listen-routing-mark":             d.ListenRoutingMark,
		}
	}
	return map[string]any{"digest": expected, "live": live, "parsed": parsed}
}

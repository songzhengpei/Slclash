package main

import (
	"os"
	"strconv"

	"github.com/metacubex/mihomo/adapter/outboundgroup"
	"github.com/metacubex/mihomo/component/fakeip"
	"github.com/metacubex/mihomo/component/resolver"
	"github.com/metacubex/mihomo/config"
	"github.com/metacubex/mihomo/hub/executor"
	"github.com/metacubex/mihomo/listener"
	clockService "github.com/metacubex/mihomo/ntp/ntp"
)

// Never export the whole General: it includes authentication, tunnel and
// listener secrets. A late read must not describe a replacement profile.
func effectiveRuntime(expected string) map[string]any {
	runLock.Lock()
	defer runLock.Unlock()
	if currentConfig == nil || expected == "" || expected != activeConfigSHA {
		return nil
	}
	actual := executor.GetGeneral()
	snapshot := runtimeSnapshot(expected, actual, currentConfig.DNS)
	addParsedEvidence(snapshot, currentConfig, actual)
	addDNSServiceEvidence(snapshot, currentConfig.DNS)
	// These are process flags used when opening new sockets. They cannot
	// establish GSO or ECN capability on the device or on an existing socket.
	if currentConfig.Experimental != nil {
		gso, _ := strconv.ParseBool(os.Getenv(initialGSO.name))
		ecn, _ := strconv.ParseBool(os.Getenv(initialECN.name))
		snapshot["live"].(map[string]any)["experimental"] = map[string]any{
			"quic-go-disable-gso": gso, "quic-go-disable-ecn": ecn,
			"dialer-ip4p-convert": resolver.GetIP4PEnable(),
		}
	}
	if currentConfig.NTP != nil {
		running, received, writeFailed := clockService.Status()
		snapshot["live"].(map[string]any)["ntp"] = map[string]any{"enable": running}
		if running {
			snapshot["clockService"] = map[string]bool{"received": received, "writeFailed": writeFailed}
		}
	}
	addProviderSizes(snapshot, currentConfig, currentGroups)
	snapshot["controllerStarted"] = localController != nil && localController.serving.Load()
	if currentConfig.General != nil {
		bound := listener.GetPorts()
		tuic := listener.GetTuicConf()
		if tuic.Enable {
			snapshot["live"].(map[string]any)["tuic-server"] = map[string]any{
				"enable": true, "max-idle-time": tuic.MaxIdleTime, "authentication-timeout": tuic.AuthenticationTimeout,
				"max-udp-relay-packet-size": tuic.MaxUdpRelayPacketSize, "cwnd": tuic.CWND,
			}
		}
		snapshot["legacyStarted"] = map[string]bool{
			"ss-config":    bound.ShadowSocksConfig != "",
			"vmess-config": bound.VmessConfig != "",
			"tuic-server":  tuic.Enable,
		}
	}
	if rows := forwardReadings(currentConfig.Tunnels); rows != nil {
		snapshot["tunnelStarted"] = rows
	}
	if states := inboundReadings(currentConfig, currentGroups.inboundNames); states != nil {
		snapshot["inboundStarted"] = states
	}
	if groups := outboundGroupReadings(currentConfig, currentGroups); groups != nil {
		snapshot["outboundGroups"] = groups
	}
	return snapshot
}

// Sample the installed service. Never allocate a mapping or return a
// prefix, address or query. Recognising a range does not prove reachability.
func addDNSServiceEvidence(snapshot map[string]any, d *config.DNS) {
	if d == nil {
		return
	}
	snapshot["dnsListenerStarted"] = boundDNS != nil && boundDNS.ready.Load() && boundDNS.workers.Load() == 2
	stateDNS := resolver.CurrentDNS()
	active := stateDNS.DefaultService != nil && stateDNS.DefaultResolver != nil
	snapshot["live"].(map[string]any)["dns"] = map[string]any{"enable": active}
	mapper := stateDNS.DefaultHostMapper
	if !active || mapper == nil || !mapper.FakeIPEnabled() {
		return
	}
	state := func(pool *fakeip.Pool) string {
		if pool == nil {
			return "absent"
		}
		if !mapper.IsFakeIP(pool.Gateway().Next().Next().Next()) {
			return "inactive"
		}
		if pool.Persistent() {
			return "disk"
		}
		return "memory"
	}
	snapshot["fakeIpPools"] = map[string]any{"ipv4": state(d.FakeIPPool), "ipv6": state(d.FakeIPPool6)}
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

// Parsed settings describe the accepted document, including the core's
// own tun section. This is not proof that Android established a VPN.
func addParsedEvidence(snapshot map[string]any, cfg *config.Config, actual *config.General) {
	p := snapshot["parsed"].(map[string]any)
	if g := cfg.General; g != nil {
		t := g.Tun
		p["tun"] = map[string]any{
			"enable": t.Enable, "stack": t.Stack.String(), "auto-route": t.AutoRoute,
			"auto-detect-interface": t.AutoDetectInterface, "mtu": t.MTU, "gso": t.GSO,
			"gso-max-size": t.GSOMaxSize, "auto-redirect": t.AutoRedirect, "strict-route": t.StrictRoute,
		}
		p["tuic-server"] = map[string]any{"enable": g.TuicServer.Enable, "max-idle-time": g.TuicServer.MaxIdleTime, "authentication-timeout": g.TuicServer.AuthenticationTimeout}
		// Compare inside Go. Neither a URL, a UA nor its digest needs to cross Binder.
		snapshot["matchesParsed"] = map[string]any{
			"global-ua": g.GlobalUA == actual.GlobalUA,
			"geox-url": map[string]any{"mmdb": g.GeoXUrl.Mmdb == actual.GeoXUrl.Mmdb, "asn": g.GeoXUrl.ASN == actual.GeoXUrl.ASN,
				"geosite": g.GeoXUrl.GeoSite == actual.GeoXUrl.GeoSite, "geoip": g.GeoXUrl.GeoIp == actual.GeoXUrl.GeoIp},
		}
	}
	if v := cfg.Profile; v != nil {
		p["profile"] = map[string]any{"store-selected": v.StoreSelected, "store-fake-ip": v.StoreFakeIP}
	}
	if v := cfg.Controller; v != nil {
		p["external-controller-routing-mark"] = v.ExternalControllerRoutingMark
		p["external-controller-cors"] = map[string]any{"allow-private-network": v.Cors.AllowPrivateNetwork}
	}
	if v := cfg.Sniffer; v != nil {
		p["sniffer"] = map[string]any{"force-dns-mapping": v.ForceDnsMapping, "parse-pure-ip": v.ParsePureIp}
	}
	if v := cfg.IPTables; v != nil {
		p["iptables"] = map[string]any{"enable": v.Enable, "dns-redirect": v.DnsRedirect}
	}
	if v := cfg.Experimental; v != nil {
		p["experimental"] = map[string]any{"quic-go-disable-gso": v.QUICGoDisableGSO, "quic-go-disable-ecn": v.QUICGoDisableECN, "dialer-ip4p-convert": v.IP4PEnable}
	}
	if v := cfg.NTP; v != nil {
		p["ntp"] = map[string]any{"enable": v.Enable, "port": v.Port, "interval": v.Interval, "write-to-system": v.WriteToSystem}
	}
	snapshot["parsedCounts"] = map[string]int{"rules": len(cfg.Rules), "sub-rules": len(cfg.SubRules), "listeners": len(cfg.Listeners), "rule-providers": len(cfg.RuleProviders), "tunnels": len(cfg.Tunnels)}
}

// Called with runLock held and the active document digest verified. One slot
// per declared group, plus a final slot for Mihomo's implicit GLOBAL. Bound
// the bridge payload and never return member names, provider keys or URLs.
func outboundGroupReadings(cfg *config.Config, groups groupManifest) []map[string]any {
	if groups.targetIndex == nil || len(groups.names) > 512 {
		return nil
	}
	rows := make([]map[string]any, len(groups.names)+1)
	read := func(i int, name string) {
		proxy := cfg.Proxies[name]
		if proxy == nil {
			return
		}
		group, ok := proxy.Adapter().(outboundgroup.ProxyGroup)
		if !ok {
			return
		}
		members := group.Proxies() // GetProxies(false): no Touch or URL test.
		row := map[string]any{"members": len(members)}
		rows[i] = row
		if groups.usesEmptyFallback(group, members) {
			// The sole effective target equals the empty fallback. Filters
			// can make the exact origin ambiguous.
			row["fallbackOnly"] = true
		}
		// A load balancer needs real flow metadata. Reading the "now" of
		// automatic groups can also update their internal state.
		if selector, ok := group.(*outboundgroup.Selector); ok && len(members) > 0 {
			selected := selector.Unwrap(nil, false)
			if selected == nil {
				return
			}
			if pos, declared := groups.targetIndex[selected.Name()]; declared && cfg.Proxies[selected.Name()] == selected {
				row["selected"] = pos
			} else {
				// A provider member can have the same name as a static proxy.
				row["dynamic"] = true
			}
		}
	}
	for i, name := range groups.names {
		read(i, name)
	}
	if _, explicit := groups.targetIndex["GLOBAL"]; !explicit {
		read(len(groups.names), "GLOBAL")
	}
	return rows
}

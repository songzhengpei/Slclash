package main

import (
	"fmt"
	"strconv"
	"strings"
	"time"

	"github.com/metacubex/mihomo/config"
	C "github.com/metacubex/mihomo/constant"
	R "github.com/metacubex/mihomo/rules"
	RC "github.com/metacubex/mihomo/rules/common"
	"github.com/metacubex/mihomo/rules/logic"
)

// Keep this pass pure. config.Parse may initialize providers and geodata,
// and adapter constructors may start goroutines. The running core belongs
// to the current profile, not the profile being edited or previewed.
func runtimePreflight(path string) string {
	data, err := previews.read(path)
	if err != nil || len(data) == 0 {
		return "yaml"
	}
	raw, err := normalizeRawConfig(data)
	if err != nil {
		return "yaml"
	}
	return checkRuntimeReferences(raw)
}

// Lists mirror the switch cases of the pinned adapter, outboundgroup,
// listener and rule parsers. Only fixed field names and indices leave Go.
func acceptedType(kind any, allowed string) bool {
	name, ok := kind.(string)
	if !ok || name == "" || strings.ContainsAny(name, " \t\n") {
		return false
	}
	return strings.Contains(" "+allowed+" ", " "+name+" ")
}

const proxyKinds = "ss ssr socks5 http vmess vless snell trojan hysteria hysteria2 wireguard tuic shadowquic gost-relay direct dns reject rematch ssh mieru anytls sudoku masque trusttunnel openvpn tailscale zerotier easytier"
const listenerKinds = "socks http tproxy redir mixed tunnel tun shadowsocks snell vmess vless trojan hysteria2 hysteria2-realm tuic shadowquic anytls mieru sudoku trusttunnel"
const groupKinds = "url-test select fallback load-balance"
const ruleKinds = "DOMAIN DOMAIN-SUFFIX DOMAIN-KEYWORD DOMAIN-REGEX DOMAIN-WILDCARD GEOSITE GEOIP SRC-GEOIP IP-ASN SRC-IP-ASN IP-CIDR IP-CIDR6 SRC-IP-CIDR IP-SUFFIX SRC-IP-SUFFIX SRC-PORT DST-PORT IN-PORT DSCP PROCESS-NAME PROCESS-PATH PROCESS-NAME-REGEX PROCESS-PATH-REGEX PROCESS-NAME-WILDCARD PROCESS-PATH-WILDCARD NETWORK UID IN-TYPE IN-USER IN-NAME REMATCH-NAME SUB-RULE AND OR NOT RULE-SET MATCH"

// The embedded timer multiplies the minute count by time.Minute.
func invalidClockInterval(c *config.RawConfig) bool {
	return c.NTP.Enable && c.NTP.Interval > int((1<<63-1)/time.Minute)
}

func checkRuntimeReferences(c *config.RawConfig) string {
	if reason := invalidBindings(c); reason != "" {
		return reason
	}
	if invalidClockInterval(c) {
		return "ntp.interval"
	}
	d := c.DNS
	if d.Enable && d.Listen != "" && validateDNSListen(d.Listen) != nil {
		return "dns.listen"
	}
	if d.Enable && len(d.NameServer) == 0 {
		return "dns.nameserver"
	}
	if d.RespectRules && len(d.ProxyServerNameserver) == 0 {
		return "dns.proxy-server-nameserver"
	}
	names := map[string]bool{"DIRECT": true, "REJECT": true, "REJECT-DROP": true, "COMPATIBLE": true, "PASS": true, "PASS-RULE": true}
	for _, section := range []struct {
		key, kinds string
		entries    []map[string]any
	}{
		{"proxies", proxyKinds, c.Proxy}, {"proxy-groups", groupKinds, c.ProxyGroup}, {"listeners", listenerKinds, c.Listeners},
	} {
		if section.key == "listeners" {
			names = map[string]bool{}
		}
		for i, row := range section.entries {
			if !acceptedType(row["type"], section.kinds) {
				return fmt.Sprintf("%s[%d].type", section.key, i)
			}
			if section.key == "listeners" && invalidTunnelNetwork(row) {
				return fmt.Sprintf("listeners[%d].network", i)
			}
			name, _ := row["name"].(string)
			if section.key == "listeners" {
				name, _ = inboundValue(row, "name").(string)
			}
			if name == "" || names[name] {
				return fmt.Sprintf("%s[%d].name", section.key, i)
			}
			names[name] = true
		}
		if section.key == "proxy-groups" {
			if field := checkTargets(c, names); field != "" {
				return field
			}
		}
	}
	for _, providers := range []struct {
		key   string
		items map[string]map[string]any
	}{
		{"proxy-providers", c.ProxyProvider}, {"rule-providers", c.RuleProvider},
	} {
		for _, row := range providers.items {
			if !acceptedType(row["type"], "http file inline") {
				return providers.key + ".type"
			}
			if row["type"] == "inline" && providers.key == "proxy-providers" {
				list, ok := row["payload"].([]any)
				if !ok {
					return providers.key + ".payload"
				}
				for _, item := range list {
					proxy, ok := item.(map[string]any)
					if !ok || !acceptedType(proxy["type"], proxyKinds) {
						return providers.key + ".payload"
					}
				}
			}
			if providers.key == "rule-providers" && !acceptedType(row["behavior"], "domain ipcidr classical") {
				return providers.key + ".behavior"
			}
			if row["type"] == "http" && (row["url"] == nil || row["url"] == "") {
				return providers.key + ".url"
			}
		}
	}
	return ""
}

func checkTargets(c *config.RawConfig, names map[string]bool) string {
	graph := map[string][]string{}
	groups := map[string]bool{}
	for _, g := range c.ProxyGroup {
		groups[g["name"].(string)] = true
	}
	for i, g := range c.ProxyGroup {
		if f, ok := g["empty-fallback"].(string); ok && f != "" && (!names[f] || groups[f]) {
			return fmt.Sprintf("proxy-groups[%d].empty-fallback", i)
		}
		includeProviders := g["include-all-providers"] == true || g["include-all"] == true
		hasMembers := g["include-all"] == true || g["include-all-proxies"] == true || includeProviders && len(c.ProxyProvider) > 0
		for _, key := range []string{"proxies", "use"} {
			if g[key] == nil || key == "use" && includeProviders {
				continue
			}
			list, ok := g[key].([]any)
			if !ok {
				return fmt.Sprintf("proxy-groups[%d].%s", i, key)
			}
			hasMembers = hasMembers || len(list) > 0
			for _, v := range list {
				target, _ := v.(string)
				if key == "use" {
					if _, ok := c.ProxyProvider[target]; !ok {
						return fmt.Sprintf("proxy-groups[%d].use", i)
					}
				} else {
					if !names[target] {
						return fmt.Sprintf("proxy-groups[%d].proxies", i)
					}
					name := g["name"].(string)
					graph[name] = append(graph[name], target)
				}
			}
		}
		if !hasMembers {
			return fmt.Sprintf("proxy-groups[%d].proxies", i)
		}
	}
	if cyclicReferences(graph) {
		return "proxy-groups.proxies"
	}
	names["GLOBAL"] = true
	graph = map[string][]string{}
	check := func(lines []string, section, source string) string {
		for i, line := range lines {
			kind, payload, target, params := RC.ParseRulePayload(line, true)
			valid := acceptedType(kind, ruleKinds) && target != ""
			if kind == "SUB-RULE" {
				_, ok := c.SubRules[target]
				valid = valid && ok
				if section == "sub-rules" {
					graph[source] = append(graph[source], target)
				}
			} else {
				valid = valid && names[target]
			}
			if valid {
				_, err := offlineRule(c, 0)(kind, payload, target, params, nil)
				valid = err == nil
			}
			if !valid {
				return fmt.Sprintf("%s[%d]", section, i)
			}
		}
		return ""
	}
	for name, lines := range c.SubRules {
		if field := check(lines, "sub-rules", name); field != "" {
			return field
		}
	}
	if cyclicReferences(graph) {
		return "sub-rules"
	}
	return check(c.Rule, "rules", "")
}

func cyclicReferences(edges map[string][]string) bool {
	seen := map[string]uint8{}
	var visit func(string) bool
	visit = func(v string) bool {
		if seen[v] != 0 {
			return seen[v] == 1
		}
		seen[v] = 1
		for _, n := range edges[v] {
			if visit(n) {
				return true
			}
		}
		seen[v] = 2
		return false
	}
	for v := range edges {
		if visit(v) {
			return true
		}
	}
	return false
}

// Reuse the core's grammar and scalar decoders, including nested predicates.
// Geodata constructors are explicitly skipped at every nesting depth.
func offlineRule(c *config.RawConfig, depth int) RC.ParseRuleFunc {
	return func(kind, payload, target string, params []string, sub map[string][]C.Rule) (C.Rule, error) {
		if depth > 64 || kind != "MATCH" && payload == "" {
			return nil, fmt.Errorf("invalid predicate")
		}
		switch kind {
		case "SRC-PORT", "DST-PORT", "IN-PORT":
			// The generic ranges decoder can narrow 99999 to uint16.
			for _, token := range strings.FieldsFunc(payload, func(r rune) bool { return r == '/' || r == '-' || r == ',' }) {
				if token == "*" {
					continue
				}
				if _, err := strconv.ParseUint(strings.TrimSpace(token), 10, 16); err != nil {
					return nil, err
				}
			}
		case "GEOIP", "SRC-GEOIP", "GEOSITE", "IP-ASN", "SRC-IP-ASN":
			return RC.NewDomain("offline.invalid", target), nil
		case "RULE-SET":
			if _, ok := c.RuleProvider[payload]; !ok {
				return nil, fmt.Errorf("missing provider")
			}
		case "AND":
			return logic.NewAND(payload, target, offlineRule(c, depth+1))
		case "OR":
			return logic.NewOR(payload, target, offlineRule(c, depth+1))
		case "NOT":
			return logic.NewNOT(payload, target, offlineRule(c, depth+1))
		case "SUB-RULE":
			return logic.NewSubRule(payload, target, sub, offlineRule(c, depth+1))
		}
		return R.ParseRule(kind, payload, target, params, sub)
	}
}

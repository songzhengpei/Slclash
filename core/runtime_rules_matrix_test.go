package main

import (
	"context"
	"net/netip"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/metacubex/mihomo/component/geodata"
	"github.com/metacubex/mihomo/config"
	C "github.com/metacubex/mihomo/constant"
	RC "github.com/metacubex/mihomo/rules/common"
	"github.com/metacubex/mihomo/tunnel"
)

// Run real constructors only in a child process. The app preflight must
// remain free of global geodata, provider and resource initialization.
func TestBundledRuntimeRuleMatrix(t *testing.T) {
	const child = "SLCLASH_RULE_FIXTURES"
	if os.Getenv(child) != "1" {
		ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
		defer cancel()
		cmd := exec.CommandContext(ctx, os.Args[0], "-test.run=^TestBundledRuntimeRuleMatrix$", "-test.v")
		cmd.Env = append(os.Environ(), child+"=1")
		if out, err := cmd.CombinedOutput(); err != nil {
			t.Fatalf("%v\n%s", err, out)
		}
		return
	}
	home := t.TempDir()
	C.SetHomeDir(home)
	// Never let a missing or incompatible packaged resource trigger an
	// external fetch. Verify only copies, as the core may delete bad files.
	geodata.SetGeoSiteUrl("offline:")
	geodata.SetGeoIpUrl("offline:")
	geodata.SetASNUrl("offline:")
	geodata.SetMmdbUrl("offline:")
	for name, path := range map[string]string{"GEOSITE.dat": C.Path.GeoSite(), "GEOIP.dat": C.Path.GeoIP(), "ASN.mmdb": C.Path.ASN(), "GEOIP.metadb": C.Path.MMDB()} {
		b, err := os.ReadFile(filepath.Join("..", "assets", "data", name))
		if err != nil {
			t.Fatal(err)
		}
		if err = os.WriteFile(path, b, 0600); err != nil {
			t.Fatal(err)
		}
	}
	raw, err := normalizeRawConfig([]byte(`geodata-mode: true
geox-url: {geoip: 'offline:', geosite: 'offline:', asn: 'offline:', mmdb: 'offline:'}
rule-providers:
  local: {type: inline, behavior: domain, payload: [example.invalid]}
sub-rules:
  local: ['MATCH,DIRECT']
`))
	if err != nil {
		t.Fatal(err)
	}
	cases := []string{
		"DOMAIN,example.invalid,DIRECT",
		"DOMAIN-SUFFIX,example.invalid,DIRECT",
		"DOMAIN-KEYWORD,example,DIRECT",
		"DOMAIN-REGEX,x{2,4},DIRECT",
		"DOMAIN-WILDCARD,*.invalid,DIRECT",
		"GEOSITE,cn,DIRECT",
		"GEOIP,cn,DIRECT",
		"SRC-GEOIP,cn,DIRECT",
		"IP-ASN,15169,DIRECT",
		"SRC-IP-ASN,15169,DIRECT",
		"IP-CIDR,192.0.2.0/24,DIRECT",
		"IP-CIDR6,2001:db8::/64,DIRECT",
		"SRC-IP-CIDR,192.0.2.0/24,DIRECT",
		"IP-SUFFIX,192.0.2.1/32,DIRECT",
		"SRC-IP-SUFFIX,192.0.2.1/32,DIRECT",
		"SRC-PORT,80/443,DIRECT",
		"DST-PORT,53,DIRECT",
		"IN-PORT,8080-8084,DIRECT",
		"DSCP,0-63,DIRECT",
		"PROCESS-NAME,demo,DIRECT",
		"PROCESS-PATH,/tmp/demo,DIRECT",
		"PROCESS-NAME-REGEX,x{2,4},DIRECT",
		"PROCESS-PATH-REGEX,^/tmp/a,DIRECT",
		"PROCESS-NAME-WILDCARD,de*,DIRECT",
		"PROCESS-PATH-WILDCARD,/tmp/*,DIRECT",
		"NETWORK,UDP,DIRECT",
		"UID,10000-10009,DIRECT",
		"IN-TYPE,SOCKS/HTTP,DIRECT",
		"IN-USER,test,DIRECT",
		"IN-NAME,example,DIRECT",
		"REMATCH-NAME,second,DIRECT",
		"SUB-RULE,(OR,((NETWORK,UDP),(DST-PORT,53))),local",
		"AND,((NETWORK,TCP),(DST-PORT,443)),DIRECT",
		"OR,((NETWORK,UDP),(DST-PORT,53)),DIRECT",
		"NOT,((RULE-SET,local)),DIRECT",
		"RULE-SET,local,DIRECT",
		"MATCH,DIRECT",
	}
	kinds := strings.Fields(ruleKinds)
	if len(cases) != len(kinds) {
		t.Fatal("rule coverage changed")
	}
	for i, line := range cases {
		kind, _, _, _ := RC.ParseRulePayload(line, true)
		if kind != kinds[i] {
			t.Fatalf("kind %d %s != %s", i, kind, kinds[i])
		}
		raw.Rule = []string{line}
		if field := checkRuntimeReferences(raw); field != "" {
			t.Fatalf("preflight rejected %s (%s)", kind, field)
		}
		raw.Rule = []string{line[:strings.LastIndexByte(line, ',')+1] + "missing"}
		if field := checkRuntimeReferences(raw); field != "rules[0]" {
			t.Fatalf("accepted missing target for %s (%s)", kind, field)
		}
	}
	raw.Rule = cases
	parsed, err := config.ParseRawConfig(raw)
	if err != nil {
		t.Fatal(err)
	}
	if len(parsed.Rules) != len(cases) {
		t.Fatal("dropped rule")
	}
	for _, provider := range parsed.RuleProviders {
		if err := provider.Initial(); err != nil {
			t.Fatal(err)
		}
	}
	tunnel.UpdateRules(parsed.Rules, parsed.SubRules, parsed.RuleProviders)
	for i, r := range parsed.Rules {
		if r == nil {
			t.Fatalf("nil rule for %s", kinds[i])
		}
		if kinds[i] != "SUB-RULE" && r.Adapter() != "DIRECT" {
			t.Fatalf("lost target for %s", kinds[i])
		}

		positive := ruleMetadata(kinds[i])
		matched, via := r.Match(&positive, C.RuleMatchHelper{})
		if !matched || via != "DIRECT" {
			t.Errorf("missing positive match for %s", kinds[i])
		}
		negative := C.Metadata{Host: "other.test", Type: C.SOCKS5, NetWork: C.TCP, DSCP: 64, Uid: 1, DstIP: netip.MustParseAddr("198.51.100.9"), SrcIP: netip.MustParseAddr("198.51.100.9")}
		switch kinds[i] {
		case "MATCH":
			continue
		case "NOT":
			negative.Host = "example.invalid"
		case "IN-TYPE":
			negative.Type = C.REDIR
		}
		if hit, _ := r.Match(&negative, C.RuleMatchHelper{}); hit {
			t.Errorf("unexpected negative match for %s", kinds[i])
		}
	}
}

func ruleMetadata(kind string) C.Metadata {
	ip := netip.MustParseAddr("192.0.2.1")
	m := C.Metadata{Host: "example.invalid", SrcIP: ip, DstIP: ip, SrcPort: 80, DstPort: 53, InPort: 8080, DSCP: 8,
		Process: "demo", ProcessPath: "/tmp/demo", Uid: 10002, Type: C.HTTP, NetWork: C.UDP, InName: "example", InUser: "test", RematchName: "second"}
	switch kind {
	case "DOMAIN-REGEX":
		m.Host = "xxx.invalid"
	case "GEOSITE":
		m.Host = "www.baidu.com"
	case "GEOIP", "SRC-GEOIP":
		m.SrcIP = netip.MustParseAddr("223.5.5.5")
		m.DstIP = m.SrcIP
	case "IP-ASN", "SRC-IP-ASN":
		m.SrcIP = netip.MustParseAddr("8.8.8.8")
		m.DstIP = m.SrcIP
	case "IP-CIDR6":
		m.DstIP = netip.MustParseAddr("2001:db8::1")
	case "PROCESS-NAME-REGEX":
		m.Process = "xxx"
	case "PROCESS-PATH-REGEX":
		m.ProcessPath = "/tmp/abc"
	case "AND":
		m.NetWork = C.TCP
		m.DstPort = 443
	case "NOT":
		m.Host = "other.test"
	}
	return m
}

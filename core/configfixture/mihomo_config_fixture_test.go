package configfixture

import (
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/metacubex/mihomo/config"
	"github.com/metacubex/mihomo/constant"
	_ "github.com/metacubex/mihomo/hub/executor"
)

func TestBundledMihomoAcceptsCompatibilityFixtures(t *testing.T) {
	// Only fixtures made of fields the bundled Mihomo actually supports belong
	// here. Synthetic preservation fixtures (synthetic_unknown_fields.yaml)
	// intentionally contain made-up future fields and must never gate a core
	// update, so they are validated only by the Dart overlay tests.
	fixtures := []string{
		"base.yaml", "dns.yaml", "dns_override.yaml", "tun.yaml",
		"sniffer.yaml", "proxy_provider.yaml", "rule_provider.yaml",
		"rules.yaml", "proxy_groups.yaml", "script.yaml", "ipv6.yaml",
		"mihomo_current_features.yaml", "real_source_preservation.yaml",
		"tun_ownership.yaml", "dns_ownership.yaml",
		"e2e_standard.yaml", "e2e_script.yaml",
		"e2e_dns_mode_native.yaml", "e2e_dns_mode_hijack.yaml", "e2e_dns_mode_disabled.yaml",
	}
	fixtureDir := filepath.Join("..", "..", "build", "mihomo-runtime-fixtures")
	if _, supportsMips := constant.StackTypeMapping["mips"]; supportsMips {
		fixtures = append(fixtures, "e2e_mips.yaml")
	}
	if _, err := os.Stat(fixtureDir); os.IsNotExist(err) {
		t.Fatal("processed runtime fixtures are missing; run the Flutter Mihomo regression test first")
	}
	for _, name := range fixtures {
		t.Run(name, func(t *testing.T) {
			path := filepath.Join(fixtureDir, name)
			contents, err := os.ReadFile(path)
			if err != nil {
				t.Fatal(err)
			}
			parsed, err := config.Parse(contents)
			if err != nil {
				t.Fatalf("bundled Mihomo rejected %s: %v", name, err)
			}
			if suffix, ok := strings.CutPrefix(name, "e2e_dns_mode_"); ok {
				tun := parsed.General.Tun
				if tun.DNSMode != strings.TrimSuffix(suffix, ".yaml") || tun.MTU != 1380 {
					t.Fatalf("materialized TUN settings changed: mode=%q mtu=%d", tun.DNSMode, tun.MTU)
				}
			}
		})
	}
}

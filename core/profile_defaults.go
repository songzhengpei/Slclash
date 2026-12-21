package main

import (
	"fmt"
	"os"

	"github.com/metacubex/mihomo/common/yaml"
	"github.com/metacubex/mihomo/component/age"
	"github.com/metacubex/mihomo/component/resolver"
	"github.com/metacubex/mihomo/config"
)

// DefaultRawConfig reads the running geodata mode. An omitted key in B
// should behave as on a cold start, even if A explicitly enabled it.
var initialGeodataMode = config.DefaultRawConfig().GeodataMode

// Match Mihomo's UnmarshalRawConfig, including encrypted input and its YAML
// decoder, but seed the one process-dependent default before decoding.
func normalizeRawConfig(buf []byte) (*config.RawConfig, error) {
	raw := config.DefaultRawConfig()
	raw.GeodataMode = initialGeodataMode
	data, err := age.DecryptBytes(buf)
	if err != nil {
		return nil, fmt.Errorf("decrypt config error: %w", err)
	}
	if err = yaml.Unmarshal(data, raw); err != nil {
		return nil, err
	}
	return raw, nil
}

type processFlag struct {
	name, value string
	present     bool
}

func initialFlag(name string) processFlag {
	value, present := os.LookupEnv(name)
	return processFlag{name, value, present}
}

func (f processFlag) restore() error {
	if f.present {
		return os.Setenv(f.name, f.value)
	}
	return os.Unsetenv(f.name)
}

var (
	initialGSO         = initialFlag("QUIC_GO_DISABLE_GSO")
	initialECN         = initialFlag("QUIC_GO_DISABLE_ECN")
	initialSystemHosts = resolver.UseSystemHosts
)

// Only on installation, under runLock. Mihomo sets QUIC flags for true
// but never clears them, and leaves UseSystemHosts alone when DNS is off.
// Restore the process baseline when the next document stops setting them.
// Existing sockets retain their own negotiated capabilities.
func resetProfileFlags(next *config.Config) error {
	if !next.Experimental.QUICGoDisableGSO {
		if err := initialGSO.restore(); err != nil {
			return err
		}
	}
	if !next.Experimental.QUICGoDisableECN {
		if err := initialECN.restore(); err != nil {
			return err
		}
	}
	if !next.DNS.Enable {
		resolver.UseSystemHosts = initialSystemHosts
	}
	return nil
}

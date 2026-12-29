//go:build !with_gvisor || no_tailscale

package main

import (
	"github.com/metacubex/mihomo/adapter/outbound"
	C "github.com/metacubex/mihomo/constant"
)

func newHomeTailscale(outbound.TailscaleOption) (C.ProxyAdapter, homeInspector, homePinger, error) {
	return nil, nil, nil, errHome
}

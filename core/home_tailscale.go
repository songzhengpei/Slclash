//go:build with_gvisor && !no_tailscale

package main

import (
	"context"
	"sort"

	"github.com/metacubex/mihomo/adapter/outbound"
	C "github.com/metacubex/mihomo/constant"
)

func newHomeTailscale(opt outbound.TailscaleOption) (C.ProxyAdapter, homeInspector, error) {
	ts, err := outbound.NewManagedTailscale(opt)
	if err != nil {
		return nil, nil, err
	}
	return ts, func(ctx context.Context, renew bool) (homeAccount, error) {
		st, err := ts.ManagedStatus(ctx, renew)
		if err != nil || st == nil {
			return homeAccount{}, errHome
		}
		switch st.BackendState {
		case "NeedsLogin":
			return homeAccount{State: "login", authURL: st.AuthURL}, nil
		case "NeedsMachineAuth":
			return homeAccount{State: "approval"}, nil
		case "Running":
			if len(st.TailscaleIPs) == 0 {
				return homeAccount{State: "connecting"}, nil
			}
			found := map[string]bool{}
			for _, peer := range st.Peer {
				if peer == nil || peer.PrimaryRoutes == nil {
					continue
				}
				for _, r := range peer.PrimaryRoutes.AsSlice() {
					if r.Addr().Is4() && r.Addr().IsPrivate() {
						if _, ok := homePrefix(r.String()); ok {
							found[r.String()] = true
						}
					}
				}
			}
			var routes []string
			for r := range found {
				routes = append(routes, r)
			}
			sort.Strings(routes)
			if len(routes) > 64 {
				routes = routes[:64]
			}
			return homeAccount{State: "connected", Routes: routes}, nil
		case "Stopped":
			return homeAccount{State: "error"}, nil
		default:
			return homeAccount{State: "connecting"}, nil
		}
	}, nil
}

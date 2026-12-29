//go:build with_gvisor && !no_tailscale

package main

import (
	"context"
	"net/netip"
	"sort"
	"strings"

	"github.com/metacubex/mihomo/adapter/outbound"
	C "github.com/metacubex/mihomo/constant"
)

func newHomeTailscale(opt outbound.TailscaleOption) (C.ProxyAdapter, homeInspector, homePinger, error) {
	ts, err := outbound.NewManagedTailscale(opt)
	if err != nil {
		return nil, nil, nil, err
	}
	inspect := func(ctx context.Context, renew bool) (homeAccount, error) {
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
			var selfDNS, selfHost, derp string
			var selfOnline bool
			if st.Self != nil {
				selfDNS = st.Self.DNSName
				selfHost = st.Self.HostName
				selfOnline = st.Self.Online
				derp = strings.TrimSpace(st.Self.Relay)
			}
			self := &homeSelf{
				Name:   homeDisplayName(selfDNS, selfHost, opt.Hostname),
				IPs:    homeFormatIPs(st.TailscaleIPs),
				Online: selfOnline,
			}
			found := map[string]bool{}
			peers := make([]homePeer, 0, len(st.Peer))
			for _, peer := range st.Peer {
				if peer == nil {
					continue
				}
				var peerRoutes []string
				if peer.PrimaryRoutes != nil {
					seenRoutes := map[string]bool{}
					for _, r := range peer.PrimaryRoutes.AsSlice() {
						if r.Addr().Is4() && r.Addr().IsPrivate() {
							rs := r.String()
							if _, ok := homePrefix(rs); ok {
								found[rs] = true
								if !seenRoutes[rs] {
									seenRoutes[rs] = true
									peerRoutes = append(peerRoutes, rs)
								}
							}
						}
					}
					sort.Strings(peerRoutes)
				}
				ips := homeFormatIPs(peer.TailscaleIPs)
				firstIP := ""
				if len(ips) > 0 {
					firstIP = ips[0]
				}
				id := strings.TrimSpace(string(peer.ID))
				if id == "" {
					id = firstIP
				}
				var lastSeen int64
				if !peer.LastSeen.IsZero() {
					lastSeen = peer.LastSeen.UnixMilli()
				}
				peers = append(peers, homePeer{
					ID:       id,
					Name:     homeDisplayName(peer.DNSName, peer.HostName, firstIP),
					OS:       strings.TrimSpace(peer.OS),
					IPs:      ips,
					Online:   peer.Online,
					Active:   peer.Active,
					Direct:   strings.TrimSpace(peer.CurAddr) != "",
					Relay:    strings.TrimSpace(peer.Relay),
					LastSeen: lastSeen,
					Routes:   peerRoutes,
				})
			}
			peers = homeSortAndCapPeers(peers)
			var routes []string
			for r := range found {
				routes = append(routes, r)
			}
			sort.Strings(routes)
			if len(routes) > 64 {
				routes = routes[:64]
			}
			return homeAccount{
				State:  "connected",
				Routes: routes,
				Derp:   derp,
				Self:   self,
				Peers:  peers,
			}, nil
		case "Stopped":
			return homeAccount{State: "error"}, nil
		default:
			return homeAccount{State: "connecting"}, nil
		}
	}
	ping := func(ctx context.Context, ip netip.Addr) (homePingResult, error) {
		res, err := ts.ManagedPing(ctx, ip)
		if err != nil {
			return mapHomePing(ctx, err, false, "", 0, "", 0, ""), nil
		}
		if res == nil {
			return mapHomePing(ctx, nil, false, "", 0, "", 0, ""), nil
		}
		return mapHomePing(ctx, nil, true, res.Err, res.LatencySeconds, res.DERPRegionCode, res.DERPRegionID, res.Endpoint), nil
	}
	return ts, inspect, ping, nil
}

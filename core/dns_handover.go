//go:build cgo

package main

import (
	"strings"
	"sync"

	"github.com/metacubex/mihomo/adapter/outbound"
	"github.com/metacubex/mihomo/component/dialer"
	"github.com/metacubex/mihomo/component/resolver"
	"github.com/metacubex/mihomo/dns"
	anytlsSession "github.com/metacubex/mihomo/transport/anytls/session"
)

var dnsUpdateLock sync.Mutex

// A nil JNI payload leaves the system servers untouched. A non-nil empty
// string removes them. Install the list before exposing the next generation.
func handleUpdateDns(value *string, networkChanged bool) {
	handleUpdateDnsWithRoute(value, networkChanged, nil, nil)
}

func handleUpdateDnsWithRoute(value *string, networkChanged bool, defaultInterface, defaultGateway *string) {
	dnsUpdateLock.Lock()
	defer dnsUpdateLock.Unlock()
	routeUpdated := false
	if defaultInterface != nil || defaultGateway != nil {
		var ifName, gw string
		if defaultInterface != nil {
			ifName = *defaultInterface
		}
		if defaultGateway != nil {
			gw = *defaultGateway
		}
		// Update Android netmon default route synchronously before any
		// InjectEvent / Rebind trigger can observe the new state.
		routeUpdated = outbound.UpdateTailscaleDefaultRoute(ifName, gw)
	}
	if value != nil {
		var servers []string
		if *value != "" {
			servers = strings.Split(*value, ",")
		}
		dns.UpdateSystemDNS(servers)
	}
	if networkChanged {
		dialer.AdvanceNetworkGeneration()
		anytlsSession.InvalidateOutboundSessions()
	}
	if networkChanged || routeUpdated {
		forceRebind := networkChanged
		notifyHome := networkChanged
		go func() {
			defer func() {
				_ = recover()
			}()
			outbound.NotifyTailscaleNetworkChanged(forceRebind)
			if notifyHome {
				homeNetworkChanged()
			}
		}()
	}
	if networkChanged || value != nil {
		// Finish clearing old answers synchronously before acknowledging the DNS or network change.
		// DefaultResolver is Mihomo's Resolvers (main, proxy and direct).
		// Do not call resolver.ClearCache(), which spawns async goroutines that can wipe the next generation's cache.
		for _, r := range []resolver.Resolver{resolver.DefaultResolver, resolver.SystemResolver} {
			if r != nil {
				r.ClearCache()
			}
		}
		resolver.ResetConnection()
	}
}

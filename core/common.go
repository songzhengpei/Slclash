package main

import (
	b "bytes"
	"context"
	"core/providerbridge"
	"encoding/json"
	"errors"
	"fmt"
	"github.com/metacubex/mihomo/adapter"
	"github.com/metacubex/mihomo/adapter/inbound"
	"github.com/metacubex/mihomo/adapter/outboundgroup"
	"github.com/metacubex/mihomo/adapter/provider"
	"github.com/metacubex/mihomo/common/batch"
	"github.com/metacubex/mihomo/common/structure"
	"github.com/metacubex/mihomo/component/dialer"
	"github.com/metacubex/mihomo/component/resolver"
	"github.com/metacubex/mihomo/config"
	"github.com/metacubex/mihomo/constant"
	cp "github.com/metacubex/mihomo/constant/provider"
	"github.com/metacubex/mihomo/hub"
	"github.com/metacubex/mihomo/hub/route"
	"github.com/metacubex/mihomo/listener"
	LC "github.com/metacubex/mihomo/listener/config"
	"github.com/metacubex/mihomo/log"
	rp "github.com/metacubex/mihomo/rules/provider"
	"github.com/metacubex/mihomo/tunnel"
	"net"
	"os"
	"path/filepath"
	"runtime"
	"runtime/debug"
	"strconv"
	"sync"
)

var (
	currentConfig  *config.Config
	currentGroups  groupManifest
	version        = 0
	isRunning      = false
	defaultTestURL = constant.DefaultTestURL
	runLock        sync.Mutex
	mBatch, _      = batch.New[bool](context.Background(), batch.WithConcurrencyNum[bool](50))
	debugError     = false
)

var externalProviders = providerbridge.NewRegistry(&runLock, func() providerbridge.Sources {
	return providerbridge.Sources{Proxies: tunnel.Providers(), Rules: tunnel.RuleProviders()}
}, invalidateProxiesCacheLocked)

func toExternalProvider(p cp.Provider) (*ExternalProvider, error) {
	switch p.(type) {
	case *provider.ProxySetProvider:
		psp := p.(*provider.ProxySetProvider)
		return &ExternalProvider{
			Generation:       externalProviders.GenerationLocked(),
			Name:             psp.Name(),
			Type:             psp.Type().String(),
			VehicleType:      psp.VehicleType().String(),
			Count:            psp.Count(),
			UpdateAt:         psp.UpdatedAt(),
			Path:             psp.Vehicle().Path(),
			SubscriptionInfo: getProxySetSubscriptionInfo(psp),
		}, nil
	case *rp.RuleSetProvider:
		rsp := p.(*rp.RuleSetProvider)
		return &ExternalProvider{
			Generation:  externalProviders.GenerationLocked(),
			Name:        rsp.Name(),
			Type:        rsp.Type().String(),
			VehicleType: rsp.VehicleType().String(),
			Count:       rsp.Count(),
			UpdateAt:    rsp.UpdatedAt(),
			Path:        rsp.Vehicle().Path(),
		}, nil
	default:
		return nil, errors.New("not external provider")
	}
}

func updateListeners() error {
	if !isRunning {
		return nil
	}
	if currentConfig == nil {
		return nil
	}
	listeners := currentConfig.Listeners
	general := currentConfig.General
	listener.PatchInboundListeners(listeners, tunnel.Tunnel, true)

	allowLan := general.AllowLan
	listener.SetAllowLan(allowLan)
	inbound.SetSkipAuthPrefixes(general.SkipAuthPrefixes)
	inbound.SetAllowedIPs(general.LanAllowedIPs)
	inbound.SetDisAllowedIPs(general.LanDisAllowedIPs)

	bindAddress := general.BindAddress
	listener.SetBindAddress(bindAddress)
	listener.ReCreateHTTP(general.Port, tunnel.Tunnel)
	listener.ReCreateSocks(general.SocksPort, tunnel.Tunnel)
	listener.ReCreateRedir(general.RedirPort, tunnel.Tunnel)
	listener.ReCreateTProxy(general.TProxyPort, tunnel.Tunnel)
	if err := listener.ReCreateMixed(general.MixedPort, tunnel.Tunnel); err != nil {
		return fmt.Errorf("Mixed proxy port %d: %w", general.MixedPort, err)
	}
	listener.ReCreateShadowSocks(general.ShadowSocksConfig, tunnel.Tunnel)
	listener.ReCreateVmess(general.VmessConfig, tunnel.Tunnel)
	listener.ReCreateTuic(general.TuicServer, tunnel.Tunnel)
	if runtime.GOOS != "android" {
		listener.ReCreateTun(general.Tun, tunnel.Tunnel)
	}
	return verifyConfiguredListeners()
}

func stopListeners() {
	listener.ReCreateMixed(0, tunnel.Tunnel)
	listener.PatchInboundListeners(map[string]constant.InboundListener{}, tunnel.Tunnel, true)
	listener.PatchTunnel(nil, tunnel.Tunnel)
	listener.ReCreateHTTP(0, tunnel.Tunnel)
	listener.ReCreateSocks(0, tunnel.Tunnel)
	listener.ReCreateRedir(0, tunnel.Tunnel)
	listener.ReCreateTProxy(0, tunnel.Tunnel)
	listener.ReCreateShadowSocks("", tunnel.Tunnel)
	listener.ReCreateVmess("", tunnel.Tunnel)
	listener.ReCreateTuic(LC.TuicServer{}, tunnel.Tunnel)
	listener.Cleanup()
}

func hasGroupMember(members []constant.Proxy, name string) bool {
	if name == "" {
		return false
	}
	for _, member := range members {
		if member != nil && member.Name() == name {
			return true
		}
	}
	return false
}

func patchSelectGroup(mapping map[string]string) {
	for name, proxy := range tunnel.Proxies() {
		outbound, ok := proxy.(*adapter.Proxy)
		if !ok {
			continue
		}

		selector, ok := outbound.ProxyAdapter.(outboundgroup.SelectAble)
		if !ok {
			continue
		}

		selected, exist := mapping[name]
		if !exist {
			continue
		}

		_, isSelector := selector.(*outboundgroup.Selector)
		if selected == "" {
			if isSelector {
				// An empty confirmed choice means follow the current document,
				// including a default that is still waiting on its provider.
				selected = currentGroups.selectorDefaults[name]
			}
			selector.ForceSet(selected)
			continue
		}

		if group, ok := outbound.ProxyAdapter.(outboundgroup.ProxyGroup); ok {
			members := group.Proxies()
			if !hasGroupMember(members, selected) {
				log.Warnln("selected member %q unavailable in %q, falling back to default", selected, name)
				if isSelector {
					if def := currentGroups.selectorDefaults[name]; hasGroupMember(members, def) {
						selector.ForceSet(def)
					} else {
						selector.ForceSet("")
					}
				} else {
					selector.ForceSet("")
				}
				continue
			}
		}

		selector.ForceSet(selected)
	}
}

func defaultSetupParams() *SetupParams {
	return &SetupParams{
		TestURL:     "https://www.gstatic.com/generate_204",
		SelectedMap: map[string]string{},
	}
}

func readFile(path string) ([]byte, error) {
	if _, err := os.Stat(path); os.IsNotExist(err) {
		return nil, err
	}
	data, err := os.ReadFile(path)
	if err != nil {
		return nil, err
	}

	return data, err
}

func updateConfig(params *UpdateParams) error {
	runLock.Lock()
	defer runLock.Unlock()
	// The legacy update endpoint does not carry a matching document.
	activeConfigSHA = ""
	return updateConfigLocked(params)
}

func updateConfigLocked(params *UpdateParams) error {
	if params == nil {
		return errors.New("update params nil")
	}
	if currentConfig == nil || currentConfig.General == nil {
		return errors.New("config not initialized")
	}
	advanceSelectionEpoch()
	general := currentConfig.General
	if params.AllowLan != nil {
		general.AllowLan = *params.AllowLan
	}
	if params.MixedPort != nil {
		general.MixedPort = *params.MixedPort
	}
	if params.Sniffing != nil {
		general.Sniffing = *params.Sniffing
		tunnel.SetSniffing(general.Sniffing)
	}
	if params.FindProcessMode != nil {
		general.FindProcessMode = *params.FindProcessMode
		tunnel.SetFindProcessMode(general.FindProcessMode)
	}
	if params.TCPConcurrent != nil {
		general.TCPConcurrent = *params.TCPConcurrent
		dialer.SetTcpConcurrent(general.TCPConcurrent)
	}
	if params.Interface != nil {
		general.Interface = *params.Interface
		dialer.DefaultInterface.Store(general.Interface)
	}
	if params.UnifiedDelay != nil {
		general.UnifiedDelay = *params.UnifiedDelay
		adapter.UnifiedDelay.Store(general.UnifiedDelay)
	}
	if params.Mode != nil {
		general.Mode = *params.Mode
		tunnel.SetMode(general.Mode)
		if general.Mode == tunnel.Rule {
			currentGroups.home.start(false)
		} else {
			_ = currentGroups.home.Close()
		}
	}
	if params.LogLevel != nil {
		general.LogLevel = *params.LogLevel
		log.SetLevel(general.LogLevel)
	}
	if params.IPv6 != nil {
		general.IPv6 = *params.IPv6
		resolver.DisableIPv6 = !general.IPv6
	}
	if params.ExternalController != nil {
		currentConfig.Controller.ExternalController = *params.ExternalController
		route.ReCreateServer(&route.Config{
			Addr: currentConfig.Controller.ExternalController,
		})
	}

	if params.Tun != nil {
		general.Tun.Enable = params.Tun.Enable
		if params.Tun.AutoRoute != nil {
			general.Tun.AutoRoute = *params.Tun.AutoRoute
		}
		if params.Tun.Device != nil {
			general.Tun.Device = *params.Tun.Device
		}
		if params.Tun.RouteAddress != nil {
			general.Tun.RouteAddress = *params.Tun.RouteAddress
		}
		if params.Tun.DNSHijack != nil {
			general.Tun.DNSHijack = *params.Tun.DNSHijack
		}
		if params.Tun.Stack != nil {
			general.Tun.Stack = *params.Tun.Stack
		}
	}

	return updateListeners()
}

// Mihomo's listener setters log bind failures instead of returning them.
// A successful settings transaction must also acknowledge its actual ports.
func verifyConfiguredListeners() error {
	if !isRunning || currentConfig == nil {
		return nil
	}
	actual := listener.GetPorts()
	wanted := currentConfig.General
	for _, port := range []struct {
		name           string
		actual, wanted int
	}{
		{"http", actual.Port, wanted.Port},
		{"socks", actual.SocksPort, wanted.SocksPort},
		{"mixed", actual.MixedPort, wanted.MixedPort},
		{"redir", actual.RedirPort, wanted.RedirPort},
		{"tproxy", actual.TProxyPort, wanted.TProxyPort},
	} {
		if port.actual != port.wanted {
			return fmt.Errorf("%s listener not applied: wanted %d, actual %d", port.name, port.wanted, port.actual)
		}
	}
	return nil
}

func validateConfigFile(path string) error {
	buf, err := readFile(path)
	if err != nil {
		return err
	}
	if len(buf) == 0 {
		return fmt.Errorf("configuration file %s is empty", path)
	}
	raw, err := config.UnmarshalRawConfig(buf)
	if err != nil {
		return err
	}
	if raw.DNS.Enable && raw.DNS.Listen != "" {
		if err := validateDNSListen(raw.DNS.Listen); err != nil {
			return err
		}
	}
	return nil
}

func validateDNSListen(address string) error {
	_, portText, err := net.SplitHostPort(address)
	if err != nil {
		return fmt.Errorf("invalid DNS listen address: %w", err)
	}
	port, err := strconv.Atoi(portText)
	if err != nil || port < 0 || port > 65535 {
		return fmt.Errorf("invalid DNS listen port: %s", portText)
	}
	return nil
}

func releaseUnusedOSMemory() {
	runtime.GC()
	debug.FreeOSMemory()
}

func applyConfig(params *SetupParams) error {
	runLock.Lock()
	err := applyConfigLocked(params)
	runLock.Unlock()
	releaseUnusedOSMemory()
	return err
}

func applyConfigLocked(params *SetupParams) error {
	path := filepath.Join(constant.Path.HomeDir(), "config.yaml")
	buf, err := readFile(path)
	if err != nil {
		return err
	}
	if len(buf) == 0 {
		return fmt.Errorf("configuration file %s is empty", path)
	}
	next, groups, err := prepareDocument(buf)
	if err != nil {
		return err
	}
	return installDocumentLocked(next, groups, params, documentSHA(buf))
}

type groupManifest struct {
	home *homeAdapter
	// ParseRawConfig consumes RespectRules and injects built-in proxies.
	// Keep only scalar evidence from the same accepted document.
	respectRules            bool
	proxyCount              int
	names                   []string
	explicitFallbackMembers map[string]bool
	selectorDefaults        map[string]string
}

func prepareDocument(buf []byte) (*config.Config, groupManifest, error) {
	var groups groupManifest
	raw, err := config.UnmarshalRawConfig(buf)
	if err != nil {
		return nil, groups, err
	}
	if raw.DNS.Enable && raw.DNS.Listen != "" {
		if err := validateDNSListen(raw.DNS.Listen); err != nil {
			return nil, groups, err
		}
	}
	if err := guardHomeState(raw); err != nil {
		return nil, groups, err
	}
	// ParseRawConfig sorts groups in place. Preserve the user's order first.
	groups.respectRules = raw.DNS.RespectRules
	groups.proxyCount = len(raw.Proxy)
	groups.names = make([]string, 0, len(raw.ProxyGroup))
	groups.explicitFallbackMembers = make(map[string]bool)
	groups.selectorDefaults = make(map[string]string)
	decoder := structure.NewDecoder(structure.Option{TagName: "group", WeaklyTypedInput: true})
	for _, mapping := range raw.ProxyGroup {
		if name, _ := mapping["name"].(string); name != "" {
			groups.names = append(groups.names, name)
			if mapping["type"] == "select" {
				var option outboundgroup.SelectorOption
				if decoder.Decode(mapping, &option) == nil {
					groups.selectorDefaults[name] = option.DefaultSelected
				}
			}
			if hasExplicitFallbackMember(mapping) {
				groups.explicitFallbackMembers[name] = true
			}
		}
	}
	next, err := config.ParseRawConfig(raw)
	if err == nil {
		groups.home, err = prepareHome(buf, next)
	}
	return next, groups, err
}

func installDocumentLocked(next *config.Config, groups groupManifest, params *SetupParams, digest string) error {
	advanceSelectionEpoch()
	// Never inherit permission to persist from a previous runtime, even
	// with identical YAML. Dependency verification grants it explicitly.
	selectionTemporaryOnly = true
	defaultTestURL = params.TestURL
	if defaultTestURL == "" {
		defaultTestURL = constant.DefaultTestURL
	}
	_ = currentGroups.home.Close()
	currentConfig, currentGroups = next, groups
	activeConfigSHA = ""
	hub.ApplyConfig(currentConfig)
	externalProviders.AdvanceLocked(true)
	invalidateProxiesCacheLocked()
	patchSelectGroup(params.SelectedMap)
	if err := updateListeners(); err != nil {
		return err
	}
	activeConfigSHA = digest
	currentGroups.home.start(false)
	return nil
}

func getProxySetSubscriptionInfo(psp *provider.ProxySetProvider) *provider.SubscriptionInfo {
	var raw struct {
		SubscriptionInfo *provider.SubscriptionInfo `json:"subscriptionInfo,omitempty"`
	}
	data, err := json.Marshal(psp)
	if err != nil {
		return nil
	}
	if err = json.Unmarshal(data, &raw); err != nil {
		return nil
	}
	return raw.SubscriptionInfo
}

func UnmarshalJson(data []byte, v any) error {
	decoder := json.NewDecoder(b.NewReader(data))
	decoder.UseNumber()
	err := decoder.Decode(v)
	return err
}

func logError(format string, args ...interface{}) {
	log.Errorln(format, args...)
	if debugError {
		fmt.Fprintf(os.Stderr, "[ERROR] "+format+"\n", args...)
	}
}

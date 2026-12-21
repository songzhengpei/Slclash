package main

import (
	b "bytes"
	"context"
	"core/providerbridge"
	"encoding/json"
	"errors"
	"fmt"
	"github.com/metacubex/mihomo/adapter"
	"github.com/metacubex/mihomo/adapter/outboundgroup"
	"github.com/metacubex/mihomo/adapter/provider"
	"github.com/metacubex/mihomo/common/batch"
	"github.com/metacubex/mihomo/component/ca"
	"github.com/metacubex/mihomo/component/dialer"
	"github.com/metacubex/mihomo/component/resolver"
	"github.com/metacubex/mihomo/component/trie"
	"github.com/metacubex/mihomo/config"
	"github.com/metacubex/mihomo/constant"
	cp "github.com/metacubex/mihomo/constant/provider"
	"github.com/metacubex/mihomo/hub/executor"
	"github.com/metacubex/mihomo/listener"
	LC "github.com/metacubex/mihomo/listener/config"
	"github.com/metacubex/mihomo/log"
	clockService "github.com/metacubex/mihomo/ntp/ntp"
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
	servicesReady  bool // accepted session, independent of document readback identity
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
	if err := startForwards(currentConfig.Tunnels); err != nil {
		return err
	}
	if err := checkInbounds(currentConfig, currentGroups.inboundNames); err != nil {
		return err
	}

	allowLan := general.AllowLan
	listener.SetAllowLan(allowLan)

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
	if err := verifyConfiguredListeners(); err != nil {
		return err
	}
	if err := reserveController(); err != nil {
		return err
	}
	return reserveDNS()
}

// A rejected or closed profile is no longer a source for new lookups.
// A normal pause keeps the accepted generation, including its trust policy.
func retireProfileLocked() {
	closeProfileProvidersLocked(currentConfig)
	resolver.PublishDNS(resolver.DNSState{DefaultHosts: resolver.NewHosts(trie.New[resolver.HostValue]())})
	ca.ResetCertificate()
	externalProviders.AdvanceLocked(false)
	invalidateProxiesCacheLocked()
}

// Do not rely on finalizers to stop scheduled downloads. The tunnel may
// still reference an abandoned provider, especially after failed recovery.
func closeProfileProvidersLocked(cfg *config.Config) {
	if cfg == nil {
		return
	}
	for _, p := range cfg.Providers {
		if source, ok := p.(*provider.ProxySetProvider); ok {
			_ = source.Close()
		}
	}
	for _, p := range cfg.RuleProviders {
		if source, ok := p.(*rp.RuleSetProvider); ok {
			_ = source.Close()
		}
	}
}

func stopListeners() {
	closeController()
	closeDNSBinding()
	clockService.ReCreateNTPService("", 0, "", nil, false)
	listener.ReCreateMixed(0, tunnel.Tunnel)
	listener.PatchInboundListeners(map[string]constant.InboundListener{}, tunnel.Tunnel, true)
	releaseForwards(nil)
	listener.ReCreateHTTP(0, tunnel.Tunnel)
	listener.ReCreateSocks(0, tunnel.Tunnel)
	listener.ReCreateRedir(0, tunnel.Tunnel)
	listener.ReCreateTProxy(0, tunnel.Tunnel)
	listener.ReCreateShadowSocks("", tunnel.Tunnel)
	listener.ReCreateVmess("", tunnel.Tunnel)
	listener.ReCreateTuic(LC.TuicServer{}, tunnel.Tunnel)
	listener.Cleanup()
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
	if currentConfig == nil {
		return errors.New("no runtime config")
	}
	if isRunning && !servicesReady {
		return errors.New("runtime not ready")
	}
	err := updateConfigLocked(params)
	if err == nil {
		serveController()
		serveDNSBinding()
	}
	return err
}

func updateConfigLocked(params *UpdateParams) error {
	if params.ExternalController != nil && (!validController(*params.ExternalController) || currentConfig.Controller == nil) {
		return errors.New("invalid external-controller")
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
	}
	if params.LogLevel != nil {
		general.LogLevel = *params.LogLevel
		log.SetLevel(general.LogLevel)
	}
	if params.IPv6 != nil {
		general.IPv6 = *params.IPv6
		resolver.DisableIPv6.Store(!general.IPv6)
	}
	if params.Tun != nil {
		general.Tun.Enable = params.Tun.Enable
		general.Tun.AutoRoute = *params.Tun.AutoRoute
		general.Tun.Device = *params.Tun.Device
		general.Tun.RouteAddress = *params.Tun.RouteAddress
		general.Tun.DNSHijack = *params.Tun.DNSHijack
		general.Tun.Stack = *params.Tun.Stack
	}

	if params.ExternalController == nil {
		return updateListeners()
	}
	controller := currentConfig.Controller
	old := controller.ExternalController
	controller.ExternalController = *params.ExternalController
	if err := updateListeners(); err != nil {
		controller.ExternalController = old
		return err
	}
	return nil
}

// Mihomo's listener setters log bind failures instead of returning them.
// A successful settings transaction must also acknowledge its actual ports.
func verifyConfiguredListeners() error {
	if !isRunning || currentConfig == nil {
		return nil
	}
	actual := listener.GetPorts()
	wanted := currentConfig.General
	// GetPorts contains credentials. Never include its values in errors.
	if (wanted.ShadowSocksConfig != "") != (actual.ShadowSocksConfig != "") {
		return errors.New("ss-config did not start")
	}
	if (wanted.VmessConfig != "") != (actual.VmessConfig != "") {
		return errors.New("vmess-config did not start")
	}
	if wanted.TuicServer.Enable != listener.GetTuicConf().Enable {
		return errors.New("tuic-server did not start")
	}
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
	buf, err := previews.read(path)
	if err != nil {
		return err
	}
	if len(buf) == 0 {
		return fmt.Errorf("configuration file %s is empty", path)
	}
	raw, err := normalizeRawConfig(buf)
	if err != nil {
		return err
	}
	if reason := invalidBindings(raw); reason != "" {
		return errors.New(reason)
	}
	if invalidClockInterval(raw) {
		return errors.New("ntp.interval")
	}
	if raw.DNS.Enable && raw.DNS.Listen != "" {
		if err := validateDNSListen(raw.DNS.Listen); err != nil {
			return err
		}
	}
	return nil
}

func validateDNSListen(address string) error {
	_, err := dnsListenPort(address)
	return err
}

func dnsListenPort(address string) (int, error) {
	_, portText, err := net.SplitHostPort(address)
	if err != nil {
		return 0, errors.New("invalid dns.listen address")
	}
	port, err := strconv.Atoi(portText)
	if err != nil || port < 0 || port > 65535 {
		return 0, errors.New("invalid dns.listen port")
	}
	return port, nil
}

func releaseUnusedOSMemory() {
	runtime.GC()
	debug.FreeOSMemory()
}

func applyConfig(params *SetupParams) error {
	runLock.Lock()
	err := applyConfigLocked(params)
	if err == nil {
		activateServicesLocked()
	}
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
	proxySources, ruleSources []string
	targetIndex               map[string]int
	names                     []string
	inboundNames              []string
	explicitFallbackMembers   map[string]bool
}

func prepareDocument(buf []byte) (*config.Config, groupManifest, error) {
	var groups groupManifest
	raw, err := normalizeRawConfig(buf)
	if err != nil {
		return nil, groups, err
	}
	if reason := invalidBindings(raw); reason != "" {
		return nil, groups, errors.New(reason)
	}
	if invalidClockInterval(raw) {
		return nil, groups, errors.New("ntp.interval")
	}
	if raw.DNS.Enable && raw.DNS.Listen != "" {
		if err := validateDNSListen(raw.DNS.Listen); err != nil {
			return nil, groups, err
		}
	}
	groups.proxySources = providerKeys(raw.ProxyProvider)
	groups.ruleSources = providerKeys(raw.RuleProvider)
	// ParseRawConfig sorts groups in place. Preserve the user's order first.
	groups.names = make([]string, 0, len(raw.ProxyGroup))
	// Match outbound_plan.dart: built-ins, declared proxies, then groups in
	// the submitted document. Never use map iteration or post-sort indices.
	groups.targetIndex = map[string]int{"DIRECT": 0, "REJECT": 1, "REJECT-DROP": 2, "COMPATIBLE": 3, "PASS": 4, "PASS-RULE": 5}
	for i, proxy := range raw.Proxy {
		if name, _ := proxy["name"].(string); name != "" {
			groups.targetIndex[name] = 6 + i
		}
	}
	groups.explicitFallbackMembers = make(map[string]bool)
	for _, mapping := range raw.ProxyGroup {
		if name, _ := mapping["name"].(string); name != "" {
			groups.targetIndex[name] = 6 + len(raw.Proxy) + len(groups.names)
			groups.names = append(groups.names, name)
			if hasExplicitFallbackMember(mapping) {
				groups.explicitFallbackMembers[name] = true
			}
		}
	}
	for i, row := range raw.Listeners {
		if invalidTunnelNetwork(row) {
			return nil, groups, fmt.Errorf("listeners[%d].network", i)
		}
		value := inboundValue(row, "name")
		if value == nil {
			return nil, groups, fmt.Errorf("listeners[%d].name", i)
		}
		name := fmt.Sprint(value)
		groups.inboundNames = append(groups.inboundNames, name)
	}
	// Imported subscriptions are normalized by the app before installation.
	if !validController(raw.ExternalController) || raw.ExternalControllerTLS != "" || raw.ExternalControllerPipe != "" || raw.ExternalControllerUnix != "" {
		return nil, groups, errors.New("unsupported external-controller")
	}
	next, err := config.ParseRawConfig(raw)
	return next, groups, err
}

func installDocumentLocked(next *config.Config, groups groupManifest, params *SetupParams, digest string) error {
	if err := resetProfileFlags(next); err != nil {
		return err
	}
	advanceSelectionEpoch()
	// Never inherit permission to persist from a previous runtime, even
	// with identical YAML. Dependency verification grants it explicitly.
	selectionTemporaryOnly = true
	defaultTestURL = params.TestURL
	if defaultTestURL == "" {
		defaultTestURL = constant.DefaultTestURL
	}
	closeController()
	closeDNSBinding()
	releaseForwards(next.Tunnels)
	releaseChangedPorts(next.General)
	observeInbounds(next)
	if currentConfig != next {
		closeProfileProvidersLocked(currentConfig)
	}
	currentConfig, currentGroups = next, groups
	servicesReady = false
	activeConfigSHA = ""
	// Clear any previous clock while applying. Start the requested one
	// only once this document has passed listener verification.
	staged := *next
	staged.NTP = &config.NTP{}
	staged.Tunnels = nil
	// Keep DNS resolution enabled. The session binds the public DNS sockets
	// itself instead of launching asynchronous global ReCreateServer workers.
	dnsConfig := *next.DNS
	dnsConfig.Listen = ""
	staged.DNS = &dnsConfig
	if !isRunning {
		// executor.ApplyConfig forces ports open, even when the Android session
		// owner has not yet authorized start. Keep these for updateListeners.
		g := *next.General
		g.Port, g.SocksPort, g.MixedPort, g.RedirPort, g.TProxyPort = 0, 0, 0, 0, 0
		g.ShadowSocksConfig, g.VmessConfig, g.TuicServer = "", "", LC.TuicServer{}
		staged.General, staged.Listeners = &g, nil
	}
	// The app owns the HTTP controller. Skip hub.ApplyConfig and its asynchronous route startup.
	executor.ApplyConfig(&staged, true)
	externalProviders.AdvanceLocked(true)
	invalidateProxiesCacheLocked()
	patchSelectGroup(params.SelectedMap)
	if isRunning {
		if err := checkInbounds(next, groups.inboundNames); err != nil {
			retireProfileLocked()
			stopListeners()
			return err
		}
	}
	if err := updateListeners(); err != nil {
		retireProfileLocked()
		stopListeners()
		return err
	}
	activeConfigSHA = digest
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

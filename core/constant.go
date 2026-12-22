package main

import (
	"encoding/json"
	"github.com/metacubex/mihomo/adapter/provider"
	P "github.com/metacubex/mihomo/component/process"
	"github.com/metacubex/mihomo/constant"
	"github.com/metacubex/mihomo/log"
	"github.com/metacubex/mihomo/tunnel"
	"net/netip"
	"time"
)

type InitParams struct {
	HomeDir string `json:"home-dir"`
	Version int    `json:"version"`
}

type SetupParams struct {
	SelectedMap map[string]string `json:"selected-map"`
	TestURL     string            `json:"test-url"`
}

type UpdateParams struct {
	Tun                *tunSchema         `json:"tun"`
	AllowLan           *bool              `json:"allow-lan"`
	MixedPort          *int               `json:"mixed-port"`
	FindProcessMode    *P.FindProcessMode `json:"find-process-mode"`
	Mode               *tunnel.TunnelMode `json:"mode"`
	LogLevel           *log.LogLevel      `json:"log-level"`
	IPv6               *bool              `json:"ipv6"`
	Sniffing           *bool              `json:"sniffing"`
	TCPConcurrent      *bool              `json:"tcp-concurrent"`
	ExternalController *string            `json:"external-controller"`
	Interface          *string            `json:"interface-name"`
	UnifiedDelay       *bool              `json:"unified-delay"`
}

type tunSchema struct {
	Enable       bool               `yaml:"enable" json:"enable"`
	Device       *string            `yaml:"device" json:"device"`
	Stack        *constant.TUNStack `yaml:"stack" json:"stack"`
	DNSHijack    *[]string          `yaml:"dns-hijack" json:"dns-hijack"`
	AutoRoute    *bool              `yaml:"auto-route" json:"auto-route"`
	RouteAddress *[]netip.Prefix    `yaml:"route-address" json:"route-address,omitempty"`
}

type ChangeProxyParams struct {
	GroupName *string `json:"group-name"`
	ProxyName *string `json:"proxy-name"`
}

type UnfixProxyParams struct {
	GroupName *string `json:"group-name"`
}

type TestDelayParams struct {
	ProxyName string `json:"proxy-name"`
	TestUrl   string `json:"test-url"`
	Timeout   int64  `json:"timeout"`
}

type MediaCheckParams struct {
	BatchOp     string `json:"batchOp,omitempty"`
	BatchID     string `json:"batchId,omitempty"`
	Digest      string `json:"digest,omitempty"`
	ProxyName   string `json:"proxy-name"`
	ProfilePath string `json:"profile-path"`
	Timeout     int64  `json:"timeout"`
	HealthOnly  bool   `json:"health-only"`
	Mode        string `json:"mode"`
}

type ExternalProvider struct {
	Generation       string                     `json:"generation"`
	Name             string                     `json:"name"`
	Type             string                     `json:"type"`
	VehicleType      string                     `json:"vehicle-type"`
	Count            int                        `json:"count"`
	Path             string                     `json:"path"`
	UpdateAt         time.Time                  `json:"update-at"`
	SubscriptionInfo *provider.SubscriptionInfo `json:"subscription-info"`
}

type ProxiesData struct {
	Proxies map[string]constant.Proxy `json:"proxies"`
	All     []string                  `json:"all"`
}

const (
	messageMethod                    Method = "message"
	initClashMethod                  Method = "initClash"
	getIsInitMethod                  Method = "getIsInit"
	forceGcMethod                    Method = "forceGc"
	shutdownMethod                   Method = "shutdown"
	validateConfigMethod             Method = "validateConfig"
	updateConfigMethod               Method = "updateConfig"
	getProxiesMethod                 Method = "getProxies"
	materializeProfileSnapshotMethod Method = "materializeProfileSnapshot"
	normalizeProviderContentMethod   Method = "normalizeProviderContent"
	changeProxyMethod                Method = "changeProxy"
	unfixProxyMethod                 Method = "unfixProxy"
	getTrafficMethod                 Method = "getTraffic"
	getTotalTrafficMethod            Method = "getTotalTraffic"
	getTrafficSnapshotMethod         Method = "getTrafficSnapshot"
	getEffectiveRuntimeMethod        Method = "getEffectiveRuntime"
	getDashboardRuntimeMethod        Method = "getDashboardRuntime"
	resetTrafficMethod               Method = "resetTraffic"
	asyncTestDelayMethod             Method = "asyncTestDelay"
	mediaCheckMethod                 Method = "mediaCheck"
	getConnectionsMethod             Method = "getConnections"
	closeConnectionsMethod           Method = "closeConnections"
	resetConnectionsMethod           Method = "resetConnections"
	closeConnectionMethod            Method = "closeConnection"
	getExternalProvidersMethod       Method = "getExternalProviders"
	getExternalProviderMethod        Method = "getExternalProvider"
	getCountryCodeMethod             Method = "getCountryCode"
	getMemoryMethod                  Method = "getMemory"
	updateGeoDataMethod              Method = "updateGeoData"
	updateExternalProviderMethod     Method = "updateExternalProvider"
	sideLoadExternalProviderMethod   Method = "sideLoadExternalProvider"
	startLogMethod                   Method = "startLog"
	stopLogMethod                    Method = "stopLog"
	startListenerMethod              Method = "startListener"
	stopListenerMethod               Method = "stopListener"
	updateDnsMethod                  Method = "updateDns"
	crashMethod                      Method = "crash"
	setupConfigMethod                Method = "setupConfig"
	getConfigMethod                  Method = "getConfig"
	deleteFile                       Method = "deleteFile"
)

type Method string

type MessageType string

type Delay struct {
	Url   string `json:"url"`
	Name  string `json:"name"`
	Value int32  `json:"value"`
}

type Message struct {
	Type MessageType `json:"type"`
	Data interface{} `json:"data"`
}

const (
	LogMessage     MessageType = "log"
	DelayMessage   MessageType = "delay"
	RequestMessage MessageType = "request"
	LoadedMessage  MessageType = "loaded"
)

func (message *Message) Json() (string, error) {
	data, err := json.Marshal(message)
	return string(data), err
}

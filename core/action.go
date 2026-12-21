package main

import (
	"core/providerbridge"
	"encoding/json"
	"errors"
	"fmt"
	"runtime"
	"strings"
	"syscall"
)

type Action struct {
	Id     string      `json:"id"`
	Method Method      `json:"method"`
	Data   interface{} `json:"data"`
}

type ActionResult struct {
	Id        string      `json:"id"`
	Method    Method      `json:"method"`
	Data      interface{} `json:"data"`
	Code      int         `json:"code"`
	Message   string      `json:"message,omitempty"`
	PortInUse bool        `json:"portInUse,omitempty"`
	callback  func(ActionResult)
}

func (result ActionResult) Json() ([]byte, error) {
	data, err := json.Marshal(result)
	return data, err
}

func (result ActionResult) success(data interface{}) {
	result.Code = 0
	result.Data = data
	result.send()
}

func (result ActionResult) error(data interface{}) {
	result.Code = -1
	result.Data = data
	result.send()
}

func handleAction(action *Action, result ActionResult) {
	defer func() {
		if r := recover(); r != nil {
			if action.Method == "preflightRuntime" || action.Method == getConfigMethod || action.Method == validateConfigMethod {
				result.error("configuration processing failed")
				return
			}
			buf := make([]byte, 4096)
			n := runtime.Stack(buf, false)
			logError("panic in handleAction(%s): %v\n%s", action.Method, r, buf[:n])
			result.error(fmt.Sprintf("internal panic: %v", r))
		}
	}()
	switch action.Method {
	case initClashMethod:
		paramsString := action.Data.(string)
		result.success(handleInitClash(paramsString))
		return
	case getIsInitMethod:
		result.success(handleGetIsInit())
		return
	case forceGcMethod:
		handleForceGC()
		result.success(true)
		return
	case shutdownMethod:
		result.success(handleShutdown())
		return
	case "preflightRuntime":
		path, _ := action.Data.(string)
		if strings.HasPrefix(path, bufferPrefix) && strings.Contains(strings.TrimPrefix(path, bufferPrefix), "/") {
			result.success(previews.accept(path))
		} else {
			result.success(runtimePreflight(path))
		}
		return
	case validateConfigMethod:
		path := action.Data.(string)
		result.success(handleValidateConfig(path))
		return
	case updateConfigMethod:
		data := []byte(action.Data.(string))
		result.success(handleUpdateConfig(data))
		return
	case "selectionCommit":
		request, _ := action.Data.(string)
		result.success(handleSelection(request))
		return
	case "applyCandidate":
		request, _ := action.Data.(string)
		result.success(handleApplyCandidate(request))
		return
	case setupConfigMethod:
		data := []byte(action.Data.(string))
		result.success(handleSetupConfig(data))
		return
	case getProxiesMethod:
		result.success(handleGetProxies())
		return
	case materializeProfileSnapshotMethod:
		data := action.Data.(string)
		proxiesData, err := handleMaterializeProfileSnapshot(data)
		if err != "" {
			result.error(err)
			return
		}
		result.success(proxiesData)
		return
	case normalizeProviderContentMethod:
		data := action.Data.(string)
		proxies, err := normalizeProviderRequest(data)
		if err != nil {
			result.error(err.Error())
			return
		}
		result.success(proxies)
		return
	case changeProxyMethod:
		data := action.Data.(string)
		handleChangeProxy(data, func(value string) {
			result.success(value)
		})
		return
	case unfixProxyMethod:
		data := action.Data.(string)
		handleUnfixProxy(data, func(value string) {
			result.success(value)
		})
		return
	case getTrafficMethod:
		data := action.Data.(bool)
		result.success(handleGetTraffic(data))
		return
	case getTotalTrafficMethod:
		data := action.Data.(bool)
		result.success(handleGetTotalTraffic(data))
		return
	case getTrafficSnapshotMethod:
		data := action.Data.(bool)
		result.success(handleGetTrafficSnapshot(data))
		return
	case "getEffectiveRuntime":
		digest, _ := action.Data.(string)
		result.success(effectiveRuntime(digest))
		return
	case getDashboardRuntimeMethod:
		if fields, ok := action.Data.(string); ok && fields != "" {
			result.success(handleDashboardInsights(fields))
			return
		}
		result.success(handleGetDashboardRuntime())
		return
	case resetTrafficMethod:
		handleResetTraffic()
		result.success(true)
		return
	case asyncTestDelayMethod:
		data := action.Data.(string)
		handleAsyncTestDelay(data, func(value string) {
			result.success(value)
		})
		return
	case mediaCheckMethod:
		data := action.Data.(string)
		result.success(handleMediaCheck(data))
		return
	case getConnectionsMethod:
		result.success(handleGetConnections())
		return
	case closeConnectionsMethod:
		result.success(handleCloseConnections())
		return
	case resetConnectionsMethod:
		result.success(handleResetConnections())
		return
	case getConfigMethod:
		path := action.Data.(string)
		config, err := handleGetConfig(path)
		if err != nil {
			result.error(err)
			return
		}
		result.success(config)
		return
	case closeConnectionMethod:
		id := action.Data.(string)
		result.success(handleCloseConnection(id))
		return
	case getExternalProvidersMethod:
		result.success(handleGetExternalProviders())
		return
	case getExternalProviderMethod:
		externalProviderName := action.Data.(string)
		result.success(handleGetExternalProvider(externalProviderName))
	case updateGeoDataMethod:
		paramsString := action.Data.(string)
		var params = map[string]string{}
		err := json.Unmarshal([]byte(paramsString), &params)
		if err != nil {
			result.success(err.Error())
			return
		}
		geoType := params["geo-type"]
		geoName := params["geo-name"]
		handleUpdateGeoData(geoType, geoName, func(value string) {
			result.success(value)
		})
		return
	case updateExternalProviderMethod, sideLoadExternalProviderMethod:
		var params struct {
			providerbridge.Target
			Data *string         `json:"data"`
			File *providerTicket `json:"providerFile"`
		}
		raw, ok := action.Data.(string)
		if !ok || json.Unmarshal([]byte(raw), &params) != nil {
			result.success("external provider identity required")
		} else if params.File != nil {
			if action.Method != sideLoadExternalProviderMethod || params.Data != nil || params.Target != (providerbridge.Target{}) {
				result.success("invalid provider file request")
				return
			}
			target, payload, err := consumeProviderFile(*params.File, action.Method)
			if err != nil {
				result.success(err.Error())
				return
			}
			result.success(providerUpdateResult(externalProviders.SideLoad(target, payload)))
		} else if action.Method == updateExternalProviderMethod {
			result.success(providerUpdateResult(externalProviders.Update(params.Target)))
		} else if params.Data == nil || *params.Data == "" {
			result.success("external provider content required")
		} else {
			result.success(providerUpdateResult(externalProviders.SideLoad(params.Target, []byte(*params.Data))))
		}
		return
	case startLogMethod:
		handleStartLog()
		result.success(true)
		return
	case stopLogMethod:
		handleStopLog()
		result.success(true)
		return
	case startListenerMethod:
		if err := handleStartListener(); err != nil {
			result.Message = err.Error()
			result.PortInUse = errors.Is(err, syscall.EADDRINUSE)
			result.error(false)
			return
		}
		result.success(true)
		return
	case stopListenerMethod:
		result.success(handleStopListener())
		return
	case getCountryCodeMethod:
		ip := action.Data.(string)
		handleGetCountryCode(ip, func(value string) {
			result.success(value)
		})
		return
	case getMemoryMethod:
		handleGetMemory(func(value string) {
			result.success(value)
		})
		return
	case crashMethod:
		result.success(true)
		handleCrash()
	case deleteFile:
		path := action.Data.(string)
		handleDelFile(path, result)
		return
	default:
		if !nextHandle(action, result) {
			result.error(fmt.Sprintf("unsupported action method: %s", action.Method))
		}
	}
}

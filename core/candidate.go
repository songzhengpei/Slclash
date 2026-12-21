package main

import (
	"bytes"
	"crypto/sha256"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"regexp"

	"github.com/metacubex/mihomo/adapter/outboundgroup"
	"github.com/metacubex/mihomo/component/ca"
	"github.com/metacubex/mihomo/config"
	C "github.com/metacubex/mihomo/constant"
)

// Only accessed under runLock. An empty digest means there is no proof that
// the compatibility file describes the current kernel.
var activeConfigSHA string
var candidateFileName = regexp.MustCompile("^[.]settings-[0-9a-f]{32}[.]yaml$")

type candidateRequest struct {
	StagedName     string
	ExpectedSHA256 string
	SetupData      string
	HotData        string
}

type candidateResult struct {
	Stage    string `json:"stage"`
	Message  string `json:"message"`
	Rollback string `json:"rollback"`
	Degraded bool   `json:"degraded,omitempty"`
}

func documentSHA(buf []byte) string { return fmt.Sprintf("%x", sha256.Sum256(buf)) }

func handleApplyCandidate(data string) string {
	var req candidateRequest
	result := candidateResult{Stage: "input", Message: "invalid candidate request", Rollback: "none"}
	if err := json.Unmarshal([]byte(data), &req); err == nil {
		if req.HotData == "" {
			defer releaseUnusedOSMemory()
		}
		runLock.Lock()
		defer runLock.Unlock()
		result = applyCandidateLocked(req)
	}
	b, _ := json.Marshal(result)
	return string(b)
}

func applyCandidateLocked(req candidateRequest) candidateResult {
	if !isInit || !candidateFileName.MatchString(req.StagedName) {
		return candidateResult{Stage: "input", Message: "invalid candidate name or uninitialized core", Rollback: "none"}
	}
	path := filepath.Join(C.Path.HomeDir(), req.StagedName)
	info, err := os.Lstat(path)
	if err != nil || !info.Mode().IsRegular() || info.Size() == 0 {
		return candidateResult{Stage: "input", Message: "candidate unavailable", Rollback: "none"}
	}
	buf, err := os.ReadFile(path)
	if err != nil || documentSHA(buf) != req.ExpectedSHA256 {
		return candidateResult{Stage: "input", Message: "candidate digest mismatch", Rollback: "none"}
	}
	if req.HotData != "" {
		return applyHotCandidateLocked(req, buf)
	}
	params := defaultSetupParams()
	if err := json.Unmarshal([]byte(req.SetupData), &params); err != nil || params == nil {
		return candidateResult{Stage: "input", Message: "invalid setup parameters", Rollback: "none"}
	}
	// Parse the same bytes that passed the digest check. Mihomo changes some
	// global settings temporarily while parsing, so hold runLock throughout.
	next, groups, err := prepareDocument(buf)
	if err != nil {
		return candidateResult{Stage: "parse", Message: err.Error(), Rollback: "none"}
	}
	oldDigest := activeConfigSHA
	old := &SetupParams{TestURL: defaultTestURL, SelectedMap: liveChoices(currentConfig)}
	stage := "listeners"
	var degraded bool
	err = installDocumentLocked(next, groups, params, req.ExpectedSHA256)
	if err == nil {
		stage = "dependencies"
		degraded, err = checkDependencies(next, groups, next.General.Mode, params.SelectedMap)
	}
	if err == nil {
		selectionTemporaryOnly = degraded
		activateServicesLocked()
		return candidateResult{Stage: "applied", Rollback: "none", Degraded: degraded}
	}
	stopListeners()
	servicesReady = false
	activeConfigSHA = ""
	result := candidateResult{Stage: stage, Message: err.Error(), Rollback: "failed"}
	// Never re-use a parsed object whose providers have already been started.
	// Only restore an on-disk generation that was actually live before this call.
	if oldDigest != "" && restoreDocumentLocked(oldDigest, old) {
		result.Rollback = "restored"
	} else {
		// Neither document is active. Never leave a rejected generation's roots published.
		ca.ResetCertificate()
	}
	return result
}

func restoreDocumentLocked(digest string, params *SetupParams) bool {
	buf, err := os.ReadFile(filepath.Join(C.Path.HomeDir(), "config.yaml"))
	if err != nil || documentSHA(buf) != digest {
		return false
	}
	old, groups, err := prepareDocument(buf)
	if err != nil || installDocumentLocked(old, groups, params, digest) != nil {
		return false
	}
	// A rollback cannot certify the old generation if its providers now
	// resolve only to an empty fallback. Leave recovery to the native owner.
	if degraded, err := checkDependencies(old, groups, old.General.Mode, params.SelectedMap); err != nil || degraded {
		stopListeners()
		servicesReady = false
		activeConfigSHA = ""
		return false
	}
	selectionTemporaryOnly = false
	activateServicesLocked()
	return true
}

func liveChoices(cfg *config.Config) map[string]string {
	choices := map[string]string{}
	if cfg == nil {
		return choices
	}
	for name, p := range cfg.Proxies {
		switch group := p.Adapter().(type) {
		case *outboundgroup.Selector:
			choices[name] = group.Now()
		case *outboundgroup.URLTest, *outboundgroup.Fallback:
			// Preserve an explicit pin, not a momentary latency winner.
			var choice struct{ Fixed string }
			raw, err := group.MarshalJSON()
			if err == nil && json.Unmarshal(raw, &choice) == nil {
				choices[name] = choice.Fixed
			}
		}
	}
	return choices
}

// Match the exact set of scalar setters allowed by Dart hotSettingsDelta.
// A caller cannot change e.g. rules on disk while confirming just a mode.
func hotCandidateDelta(old, next []byte, data string) (*UpdateParams, error) {
	var fields map[string]any
	invalid := errors.New("hot update differs from candidate document")
	if err := json.Unmarshal([]byte(data), &fields); err != nil || len(fields) == 0 {
		return nil, invalid
	}
	params := new(UpdateParams)
	if err := json.Unmarshal([]byte(data), params); err != nil {
		return nil, invalid
	}
	for key, value := range fields {
		switch key {
		case "mode", "allow-lan", "log-level", "find-process-mode", "tcp-concurrent", "unified-delay", "mixed-port":
			if value == nil {
				return nil, invalid
			}
		default:
			return nil, invalid
		}
	}
	// Compare lines without building another YAML tree. Only top-level
	// scalar substitutions produced by the app's YamlWriter are legal.
	for len(old) > 0 || len(next) > 0 {
		a, restA, hasA := bytes.Cut(old, []byte{'\n'})
		b, restB, hasB := bytes.Cut(next, []byte{'\n'})
		if hasA != hasB {
			return nil, invalid
		}
		old, next = restA, restB
		if bytes.Equal(a, b) {
			continue
		}
		key, _, ok := bytes.Cut(a, []byte(": "))
		keyB, v, okB := bytes.Cut(b, []byte(": "))
		if !ok || !okB || !bytes.Equal(key, keyB) {
			return nil, invalid
		}
		expected, ok := fields[string(key)]
		if !ok {
			return nil, invalid
		}
		s := fmt.Sprint(expected)
		if string(v) != s && string(v) != "'"+s+"'" && string(v) != "\""+s+"\"" {
			return nil, invalid
		}
		delete(fields, string(key))
	}
	if len(fields) > 0 {
		return nil, invalid
	}
	return params, nil
}

func applyHotCandidateLocked(req candidateRequest, buf []byte) candidateResult {
	old, err := os.ReadFile(filepath.Join(C.Path.HomeDir(), "config.yaml"))
	if err != nil || currentConfig == nil || activeConfigSHA != documentSHA(old) {
		return candidateResult{Stage: "input", Message: "hot update baseline changed", Rollback: "none"}
	}
	params, err := hotCandidateDelta(old, buf, req.HotData)
	if err != nil {
		return candidateResult{Stage: "input", Message: err.Error(), Rollback: "none"}
	}
	g := *currentConfig.General
	mode := g.Mode
	if params.Mode != nil {
		mode = *params.Mode
	}
	degraded, err := checkDependencies(currentConfig, currentGroups, mode, nil)
	if err != nil {
		return candidateResult{Stage: "dependencies", Message: err.Error(), Rollback: "none"}
	}
	if err := updateConfigLocked(params); err != nil {
		revert := &UpdateParams{AllowLan: &g.AllowLan, MixedPort: &g.MixedPort, Mode: &g.Mode, LogLevel: &g.LogLevel, FindProcessMode: &g.FindProcessMode, TCPConcurrent: &g.TCPConcurrent, UnifiedDelay: &g.UnifiedDelay}
		result := candidateResult{Stage: "listeners", Message: err.Error(), Rollback: "restored"}
		if updateConfigLocked(revert) != nil {
			ca.ResetCertificate()
			stopListeners()
			servicesReady = false
			activeConfigSHA = ""
			result.Rollback = "failed"
		}
		return result
	}
	activeConfigSHA = req.ExpectedSHA256
	serveController()
	serveDNSBinding()
	selectionTemporaryOnly = degraded
	return candidateResult{Stage: "applied", Rollback: "none", Degraded: degraded}
}

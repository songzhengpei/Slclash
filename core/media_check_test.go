package main

import (
	"context"
	"errors"
	"io"
	"net/http"
	"strings"
	"testing"

	"github.com/metacubex/mihomo/adapter"
	"github.com/metacubex/mihomo/adapter/outbound"
	C "github.com/metacubex/mihomo/constant"
	P "github.com/metacubex/mihomo/constant/provider"
)

type mediaCheckRoundTripFunc func(*http.Request) (*http.Response, error)

func (fn mediaCheckRoundTripFunc) RoundTrip(req *http.Request) (*http.Response, error) {
	return fn(req)
}

func mediaCheckTextResponse(body string) *http.Response {
	return &http.Response{
		StatusCode: http.StatusOK,
		Header:     make(http.Header),
		Body:       io.NopCloser(strings.NewReader(body)),
	}
}

func TestCheckChatGPTTraceOnly(t *testing.T) {
	client := &http.Client{
		Transport: mediaCheckRoundTripFunc(func(req *http.Request) (*http.Response, error) {
			if req.URL.Host+req.URL.Path == "chatgpt.com/cdn-cgi/trace" {
				return mediaCheckTextResponse("loc=JP\n"), nil
			}
			return nil, errors.New("unexpected request: " + req.URL.String())
		}),
	}

	result := checkChatGPT(context.Background(), client)
	if result.Status != "clean" {
		t.Fatalf("expected clean, got %+v", result)
	}
	if result.Region != "JP" {
		t.Fatalf("expected JP region, got %q", result.Region)
	}
}

func TestCheckChatGPTUnsupportedRegion(t *testing.T) {
	client := &http.Client{
		Transport: mediaCheckRoundTripFunc(func(req *http.Request) (*http.Response, error) {
			if req.URL.Host+req.URL.Path == "chatgpt.com/cdn-cgi/trace" {
				return mediaCheckTextResponse("loc=CN\n"), nil
			}
			return nil, errors.New("unexpected request: " + req.URL.String())
		}),
	}

	result := checkChatGPT(context.Background(), client)
	if result.Status != "unsupported" {
		t.Fatalf("expected unsupported, got %+v", result)
	}
	if result.Region != "CN" {
		t.Fatalf("expected CN region, got %q", result.Region)
	}
}

func TestCheckChatGPTTraceTimeout(t *testing.T) {
	client := &http.Client{
		Transport: mediaCheckRoundTripFunc(func(req *http.Request) (*http.Response, error) {
			return nil, context.DeadlineExceeded
		}),
	}

	result := checkChatGPT(context.Background(), client)
	if result.Status != "timeout" {
		t.Fatalf("expected timeout, got %+v", result)
	}
}

func TestCheckYouTubeGoogleCNReturnsCNConfirmed(t *testing.T) {
	client := &http.Client{
		Transport: mediaCheckRoundTripFunc(func(req *http.Request) (*http.Response, error) {
			if req.URL.Host+req.URL.Path == "m.youtube.com/premium" {
				return mediaCheckTextResponse(`<html>redirected to https://www.youtube.com/premium?hl=zh-CN</html><a href="https://www.google.cn">`), nil
			}
			return nil, errors.New("unexpected request: " + req.URL.String())
		}),
	}

	result := checkYouTube(context.Background(), client)
	if result.Status != "cn_confirmed" {
		t.Fatalf("expected cn_confirmed, got %+v", result)
	}
	if result.Region != "CN" {
		t.Fatalf("expected CN region, got %q", result.Region)
	}
}

func TestCheckYouTubeCountryCodeCNReturnsCNConfirmed(t *testing.T) {
	client := &http.Client{
		Transport: mediaCheckRoundTripFunc(func(req *http.Request) (*http.Response, error) {
			if req.URL.Host+req.URL.Path == "m.youtube.com/premium" {
				return mediaCheckTextResponse(`{"countryCode":"CN"}`), nil
			}
			return nil, errors.New("unexpected request: " + req.URL.String())
		}),
	}

	result := checkYouTube(context.Background(), client)
	if result.Status != "cn_confirmed" {
		t.Fatalf("expected cn_confirmed, got %+v", result)
	}
	if result.Region != "CN" {
		t.Fatalf("expected CN region, got %q", result.Region)
	}
}

func TestCheckYouTubeNotAvailableWithRegionReturnsUnavailable(t *testing.T) {
	client := &http.Client{
		Transport: mediaCheckRoundTripFunc(func(req *http.Request) (*http.Response, error) {
			if req.URL.Host+req.URL.Path == "m.youtube.com/premium" {
				return mediaCheckTextResponse(`{"countryCode":"JP"}Premium is not available in your country`), nil
			}
			return nil, errors.New("unexpected request: " + req.URL.String())
		}),
	}

	result := checkYouTube(context.Background(), client)
	if result.Status != "unavailable" {
		t.Fatalf("expected unavailable, got %+v", result)
	}
	if result.Region != "JP" {
		t.Fatalf("expected JP region, got %q", result.Region)
	}
}

func TestCheckYouTubeLateUnavailableMarkerOverridesEarlyRegion(t *testing.T) {
	client := &http.Client{
		Transport: mediaCheckRoundTripFunc(func(req *http.Request) (*http.Response, error) {
			if req.URL.Host+req.URL.Path == "m.youtube.com/premium" {
				if !strings.Contains(req.Header.Get("Cookie"), "SOCS=CAI") {
					return nil, errors.New("missing YouTube consent cookie")
				}
				body := `{"GL":"US"}` +
					strings.Repeat("x", 300*1024) +
					`YouTube Premium is not available in your country`
				return mediaCheckTextResponse(body), nil
			}
			return nil, errors.New("unexpected request: " + req.URL.String())
		}),
	}

	result := checkYouTube(context.Background(), client)
	if result.Status != "unavailable" {
		t.Fatalf("expected unavailable, got %+v", result)
	}
	if result.Region != "US" {
		t.Fatalf("expected US region, got %q", result.Region)
	}
}

func TestCheckYouTubeOversizedResponseDoesNotTrustEarlyRegion(t *testing.T) {
	client := &http.Client{
		Transport: mediaCheckRoundTripFunc(func(req *http.Request) (*http.Response, error) {
			if req.URL.Host+req.URL.Path == "m.youtube.com/premium" {
				body := `{"GL":"US"}` + strings.Repeat("x", youTubeBodyLimit)
				return mediaCheckTextResponse(body), nil
			}
			return nil, errors.New("unexpected request: " + req.URL.String())
		}),
	}

	result := checkYouTube(context.Background(), client)
	if result.Status != "failed" {
		t.Fatalf("expected failed, got %+v", result)
	}
	if !strings.Contains(result.Error, "response exceeds") {
		t.Fatalf("expected response limit error, got %q", result.Error)
	}
}

func TestCheckYouTubeRegionJPReturnsAvailable(t *testing.T) {
	client := &http.Client{
		Transport: mediaCheckRoundTripFunc(func(req *http.Request) (*http.Response, error) {
			if req.URL.Host+req.URL.Path == "m.youtube.com/premium" {
				return mediaCheckTextResponse(`{"INNERTUBE_CONTEXT_GL":"JP"}`), nil
			}
			return nil, errors.New("unexpected request: " + req.URL.String())
		}),
	}

	result := checkYouTube(context.Background(), client)
	if result.Status != "available" {
		t.Fatalf("expected available, got %+v", result)
	}
	if result.Region != "JP" {
		t.Fatalf("expected JP region, got %q", result.Region)
	}
}

func TestCheckYouTubeNoRegionReturnsUnknown(t *testing.T) {
	client := &http.Client{
		Transport: mediaCheckRoundTripFunc(func(req *http.Request) (*http.Response, error) {
			if req.URL.Host+req.URL.Path == "m.youtube.com/premium" {
				return mediaCheckTextResponse(`<html>generic youtube page</html>`), nil
			}
			return nil, errors.New("unexpected request: " + req.URL.String())
		}),
	}

	result := checkYouTube(context.Background(), client)
	if result.Status != "unknown" {
		t.Fatalf("expected unknown, got %+v", result)
	}
}

func TestCheckYouTubePremiumPageTimeoutReturnsTimeout(t *testing.T) {
	client := &http.Client{
		Transport: mediaCheckRoundTripFunc(func(req *http.Request) (*http.Response, error) {
			return nil, context.DeadlineExceeded
		}),
	}

	result := checkYouTube(context.Background(), client)
	if result.Status != "timeout" {
		t.Fatalf("expected timeout, got %+v", result)
	}
}

type panicMediaAdapter struct {
	*outbound.Base
}

func (a *panicMediaAdapter) DialContext(context.Context, *C.Metadata) (C.Conn, error) {
	panic("dial boom")
}

type nilElementMediaProvider struct {
	P.ProxyProvider
	proxies []C.Proxy
}

func (p *nilElementMediaProvider) Proxies() []C.Proxy {
	return p.proxies
}

func TestRunFullMediaProbesRecoversPanics(t *testing.T) {
	httpsRes, chatRes, ytRes := runFullMediaProbes(
		func() MediaHTTPSResult { panic("https panic") },
		func() MediaCheckItem { panic("gpt panic") },
		func() MediaCheckItem { return MediaCheckItem{Status: "available", Region: "US"} },
	)
	if httpsRes.Delay != -1 || httpsRes.Total != 3 || !strings.Contains(httpsRes.Error, "internal panic: https panic") {
		t.Fatalf("unexpected https panic result: %+v", httpsRes)
	}
	if chatRes.Status != "failed" || !strings.Contains(chatRes.Error, "internal panic: gpt panic") {
		t.Fatalf("unexpected chatgpt panic result: %+v", chatRes)
	}
	if ytRes.Status != "available" || ytRes.Region != "US" {
		t.Fatalf("non-panicking probe should succeed, got %+v", ytRes)
	}

	_, _, ytPanicRes := runFullMediaProbes(
		func() MediaHTTPSResult { return MediaHTTPSResult{Delay: 25, Success: 3, Total: 3} },
		func() MediaCheckItem { return MediaCheckItem{Status: "clean", Region: "JP"} },
		func() MediaCheckItem { panic("yt panic") },
	)
	if ytPanicRes.Status != "failed" || !strings.Contains(ytPanicRes.Error, "internal panic: yt panic") {
		t.Fatalf("unexpected youtube panic result: %+v", ytPanicRes)
	}
}

func TestCheckHTTPSRecoversPanic(t *testing.T) {
	p := adapter.NewProxy(&panicMediaAdapter{
		Base: outbound.NewBase(outbound.BaseOption{Name: "panic-node", Type: C.Direct}),
	})
	res := checkHTTPS(context.Background(), p)
	if res.Delay != -1 || res.Success != 0 || res.Total != 3 {
		t.Fatalf("unexpected recovered HTTPS result: %+v", res)
	}
	if !strings.Contains(res.Error, "internal panic: dial boom") {
		t.Fatalf("expected recovered panic error, got %q", res.Error)
	}
}

func TestGetMediaCheckProxySkipsNilProviderAndProxy(t *testing.T) {
	target := adapter.NewProxy(outbound.NewBase(outbound.BaseOption{Name: "ProviderNode", Type: C.Direct}))
	installMediaFixture(t, nil, map[string]P.ProxyProvider{
		"nil-provider": nil,
		"sparse":       &nilElementMediaProvider{proxies: []C.Proxy{nil, target}},
	})
	got, err := getMediaCheckProxy(&MediaCheckParams{ProxyName: "ProviderNode"})
	if err != nil {
		t.Fatalf("expected provider proxy lookup to succeed, got err=%v", err)
	}
	if got != target {
		t.Fatalf("got proxy %v, want %v", got, target)
	}
}

func TestParseYouTubeRegionPatterns(t *testing.T) {
	cases := []struct {
		name     string
		body     string
		region   string
		evidence string
	}{
		{"country-code", `<span id="country-code"> jp </span>`, "JP", "country-code"},
		{"countryCode", `{"countryCode":"us"}`, "US", "countryCode"},
		{"countryCode-escaped", `{\"countryCode\":\"sg\"}`, "SG", "countryCode-escaped"},
		{"GL", `{"GL":"gb"}`, "GB", "GL"},
		{"GL-escaped", `{\"GL\":\"de\"}`, "DE", "GL-escaped"},
		{"INNERTUBE_CONTEXT_GL", `{"INNERTUBE_CONTEXT_GL":"kr"}`, "KR", "INNERTUBE_CONTEXT_GL"},
		{"INNERTUBE_CONTEXT_GL-escaped", `{\"INNERTUBE_CONTEXT_GL\":\"tw\"}`, "TW", "INNERTUBE_CONTEXT_GL-escaped"},
		{"country_code", `{"country_code":"fr"}`, "FR", "country_code"},
		{"contentRegion", `{"contentRegion":"ca"}`, "CA", "contentRegion"},
		{"gl-query", `https://m.youtube.com/premium?hl=en&gl=au&x=1`, "AU", "gl-query"},
		{"hl-gl", `{"hl":"en-US","gl":"nl"}`, "NL", "hl-gl"},
		{"google-cn", `redirect https://www.google.cn/sorry`, "CN", "google-cn"},
		{"empty", `<html>no region</html>`, "", ""},
	}
	if len(youTubeRegionPatterns) != 11 {
		t.Fatalf("expected 11 precompiled YouTube region patterns, got %d", len(youTubeRegionPatterns))
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			gotRegion, gotEvidence := parseYouTubeRegion(tc.body)
			if gotRegion != tc.region || gotEvidence != tc.evidence {
				t.Fatalf("parseYouTubeRegion(%q) = (%q, %q), want (%q, %q)", tc.body, gotRegion, gotEvidence, tc.region, tc.evidence)
			}
		})
	}
}

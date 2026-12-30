package main

import (
	"testing"

	"github.com/metacubex/mihomo/component/geodata"
)

func TestValidGeoDataUrl(t *testing.T) {
	cases := []struct {
		name   string
		raw    string
		want   string
		wantOK bool
	}{
		{
			name:   "https url trimmed",
			raw:    "  https://mirror.example.com/geoip.dat  ",
			want:   "https://mirror.example.com/geoip.dat",
			wantOK: true,
		},
		{
			name:   "http url",
			raw:    "http://127.0.0.1:8080/Country.mmdb",
			want:   "http://127.0.0.1:8080/Country.mmdb",
			wantOK: true,
		},
		{name: "empty", raw: "", wantOK: false},
		{name: "whitespace", raw: "   ", wantOK: false},
		{name: "missing host", raw: "https:///geoip.dat", wantOK: false},
		{name: "file scheme rejected", raw: "file:///etc/passwd", wantOK: false},
		{name: "ftp scheme rejected", raw: "ftp://example.com/geoip.dat", wantOK: false},
		{name: "relative path rejected", raw: "/geoip.dat", wantOK: false},
	}

	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			got, ok := validGeoDataUrl(tc.raw)
			if ok != tc.wantOK || got != tc.want {
				t.Fatalf("validGeoDataUrl(%q) = (%q, %v), want (%q, %v)", tc.raw, got, ok, tc.want, tc.wantOK)
			}
		})
	}
}

func TestApplyGeoDataUrlSetsAndPreservesPerType(t *testing.T) {
	prevMmdb := geodata.MmdbUrl()
	prevASN := geodata.ASNUrl()
	prevGeoIp := geodata.GeoIpUrl()
	prevGeoSite := geodata.GeoSiteUrl()
	t.Cleanup(func() {
		runLock.Lock()
		geodata.SetMmdbUrl(prevMmdb)
		geodata.SetASNUrl(prevASN)
		geodata.SetGeoIpUrl(prevGeoIp)
		geodata.SetGeoSiteUrl(prevGeoSite)
		runLock.Unlock()
	})

	runLock.Lock()
	geodata.SetMmdbUrl("")
	geodata.SetASNUrl("")
	geodata.SetGeoIpUrl("")
	geodata.SetGeoSiteUrl("")
	runLock.Unlock()

	if !applyGeoDataUrl("MMDB", "https://example.com/Country.mmdb") || geodata.MmdbUrl() != "https://example.com/Country.mmdb" {
		t.Fatalf("MMDB url = %q", geodata.MmdbUrl())
	}
	if !applyGeoDataUrl("ASN", "https://example.com/ASN.mmdb") || geodata.ASNUrl() != "https://example.com/ASN.mmdb" {
		t.Fatalf("ASN url = %q", geodata.ASNUrl())
	}
	if !applyGeoDataUrl("GEOIP", "https://example.com/geoip.dat") || geodata.GeoIpUrl() != "https://example.com/geoip.dat" {
		t.Fatalf("GEOIP url = %q", geodata.GeoIpUrl())
	}
	if !applyGeoDataUrl("GEOSITE", "https://example.com/geosite.dat") || geodata.GeoSiteUrl() != "https://example.com/geosite.dat" {
		t.Fatalf("GEOSITE url = %q", geodata.GeoSiteUrl())
	}

	// Empty, invalid, or unknown geo types must preserve existing URLs.
	if applyGeoDataUrl("GEOIP", "") || geodata.GeoIpUrl() != "https://example.com/geoip.dat" {
		t.Fatalf("empty url unexpectedly modified GEOIP url: %q", geodata.GeoIpUrl())
	}
	if applyGeoDataUrl("GEOIP", "file:///tmp/geoip.dat") || geodata.GeoIpUrl() != "https://example.com/geoip.dat" {
		t.Fatalf("invalid url unexpectedly modified GEOIP url: %q", geodata.GeoIpUrl())
	}
	if applyGeoDataUrl("UNKNOWN", "https://example.com/other.dat") {
		t.Fatal("unknown geo type unexpectedly applied")
	}
}

func TestHandleUpdateGeoDataRequestDecodesOptionalGeoUrl(t *testing.T) {
	var gotType, gotName, gotUrl, reply string
	handleUpdateGeoDataRequestWith(
		`{"geo-type":"GEOIP","geo-name":"GEOIP.dat","geo-url":"https://mirror.example.com/geoip.dat"}`,
		func(geoType string, geoName string, geoUrl string, fn func(value string)) {
			gotType = geoType
			gotName = geoName
			gotUrl = geoUrl
			fn("")
		},
		func(value string) {
			reply = value
		},
	)
	if reply != "" || gotType != "GEOIP" || gotName != "GEOIP.dat" || gotUrl != "https://mirror.example.com/geoip.dat" {
		t.Fatalf("unexpected decoded request: type=%q name=%q url=%q reply=%q", gotType, gotName, gotUrl, reply)
	}

	// Legacy payload without geo-url remains valid.
	gotUrl = "sentinel"
	handleUpdateGeoDataRequestWith(
		`{"geo-type":"MMDB","geo-name":"GEOIP.metadb"}`,
		func(geoType string, geoName string, geoUrl string, fn func(value string)) {
			gotType = geoType
			gotName = geoName
			gotUrl = geoUrl
			fn("")
		},
		func(value string) {
			reply = value
		},
	)
	if reply != "" || gotType != "MMDB" || gotName != "GEOIP.metadb" || gotUrl != "" {
		t.Fatalf("unexpected legacy decode: type=%q name=%q url=%q reply=%q", gotType, gotName, gotUrl, reply)
	}

	// Malformed JSON returns an error string without invoking runner.
	called := false
	handleUpdateGeoDataRequestWith(
		`{bad`,
		func(string, string, string, func(string)) { called = true },
		func(value string) { reply = value },
	)
	if called || reply == "" {
		t.Fatalf("malformed json should return error without running: called=%v reply=%q", called, reply)
	}
}

package main

import (
	"context"
	"crypto/tls"
	"encoding/base64"
	"encoding/pem"
	"fmt"
	"net"
	"net/http"
	"net/http/httptest"
	"net/netip"
	"path/filepath"
	"slices"
	"testing"
	"time"

	C "github.com/metacubex/mihomo/constant"
	"github.com/metacubex/mihomo/transport/socks5"
)

// Parse the offline source and switch to an empty active profile before
// dialing. Only the local fixture handles the request. No target is contacted.
func accountProxy(t *testing.T, port int, settings string, cert []byte) C.Proxy {
	t.Helper()
	dir := t.TempDir()
	body := fmt.Sprintf("proxies: [{name: local, server: 127.0.0.1, port: %d, %s}]\n", port, settings)
	if len(cert) > 0 {
		ca := pem.EncodeToMemory(&pem.Block{Type: "CERTIFICATE", Bytes: cert})
		body += fmt.Sprintf("tls: {custom-certifactes: [%q]}\n", ca)
	}
	writeCandidateFixture(t, dir, "1.yaml", body)
	proxy, err := getMediaCheckProxy(&MediaCheckParams{ProfilePath: filepath.Join(dir, "1.yaml"), ProxyName: "local"})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { proxy.Close() })
	installFixture(t, "")
	return proxy
}

func accountDial(ctx context.Context, proxy C.Proxy) (net.Conn, error) {
	return proxy.DialContext(ctx, &C.Metadata{NetWork: C.TCP, DstIP: netip.MustParseAddr("192.0.2.1"), DstPort: 443})
}

func checkAccountWire(t *testing.T) {
	defer installFixture(t, "")
	basic := func(pair string) string { return "Basic " + base64.StdEncoding.EncodeToString([]byte(pair)) }
	for _, tc := range []struct {
		name, opts string
		auth       []string
		h2         bool
	}{
		{"incomplete", "username: demo", nil, false},
		{"automatic", "username: demo, password: sample", []string{basic("demo:sample")}, false},
		{"explicit", "headers: {Proxy-Authorization: Custom}", []string{"Custom"}, false},
		{"exact", "username: demo, password: sample, headers: {Proxy-Authorization: Custom}", []string{basic("demo:sample")}, false},
		{"case", "username: demo, password: sample, headers: {proxy-authorization: Custom}", []string{basic("demo:sample"), "Custom"}, false},
		{"tunnelEmpty", "quic: false", []string{basic(":")}, true},
		{"tunnelAccount", "username: demo, password: sample", []string{basic("demo:sample")}, true},
	} {
		t.Run(tc.name, func(t *testing.T) {
			received := make(chan bool, 1)
			srv := httptest.NewUnstartedServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				auth := r.Header.Values("Proxy-Authorization")
				slices.Sort(auth)
				ok := r.TLS != nil && (r.ProtoMajor == 2) == tc.h2 && r.Method == http.MethodConnect && r.Host == "192.0.2.1:443" && slices.Equal(auth, tc.auth)
				select {
				case received <- ok:
				default:
					t.Error("extra CONNECT")
				}
				w.WriteHeader(http.StatusOK)
				w.(http.Flusher).Flush()
			}))
			srv.EnableHTTP2 = tc.h2
			srv.StartTLS()
			defer srv.Close()
			opts := "type: http, tls: true, "
			if tc.h2 {
				opts = "type: trusttunnel, "
			}
			proxy := accountProxy(t, srv.Listener.Addr().(*net.TCPAddr).Port, opts+tc.opts, srv.Certificate().Raw)
			ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
			defer cancel()
			conn, err := accountDial(ctx, proxy)
			if err != nil {
				t.Fatal(err)
			}
			defer conn.Close()
			select {
			case ok := <-received:
				if !ok {
					t.Error("wrong CONNECT protocol, scope or authorization")
				}
			case <-ctx.Done():
				t.Error("no CONNECT observed")
			}
		})
	}
	for _, tc := range []struct{ name, opts, user string }{
		{"socksUnused", "password: sample", ""},
		{"socksActive", "username: demo, password: sample", "demo"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			server := httptest.NewTLSServer(nil)
			config := server.TLS.Clone()
			der := server.Certificate().Raw
			server.Close()
			ln, port := loopbackSocket(t)
			defer ln.Close()
			proxy := accountProxy(t, port, "type: socks5, tls: true, "+tc.opts, der)
			done := make(chan bool, 1)
			go func() {
				conn, err := ln.Accept()
				if err != nil {
					done <- false
					return
				}
				defer conn.Close()
				conn.SetDeadline(time.Now().Add(5 * time.Second))
				addr, cmd, user, err := socks5.ServerHandshake(tls.Server(conn, config), nil)
				done <- err == nil && cmd == socks5.CmdConnect && addr.String() == "192.0.2.1:443" && user == tc.user
			}()
			ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
			defer cancel()
			c, err := accountDial(ctx, proxy)
			if err != nil {
				t.Fatal(err)
			}
			defer c.Close()
			select {
			case ok := <-done:
				if !ok {
					t.Error("wrong SOCKS5 method or target")
				}
			case <-ctx.Done():
				t.Error("no SOCKS5 request observed")
			}
		})
	}
}

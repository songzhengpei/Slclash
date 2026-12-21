package main

import (
	"bufio"
	"bytes"
	"context"
	"crypto/x509"
	"encoding/json"
	"encoding/pem"
	"errors"
	"fmt"
	"net"
	"net/http"
	"net/http/httptest"
	"net/netip"
	"testing"
	"time"

	C "github.com/metacubex/mihomo/constant"
	"github.com/metacubex/mihomo/tunnel"
)

// Pair real local outbound adapters with independent named listeners. A
// successful dial alone is insufficient: some transports authenticate lazily.
func checkDatagramAdapters(t *testing.T) {
	defer installFixture(t, "")
	origin := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path != "/probe" {
			t.Error("unexpected request")
			w.WriteHeader(400)
			return
		}
		w.Header().Set("X-Local-Probe", "through-listener")
		w.WriteHeader(http.StatusNoContent)
	}))
	defer origin.Close()
	certSource := httptest.NewTLSServer(http.NotFoundHandler())
	keyDER, err := x509.MarshalPKCS8PrivateKey(certSource.TLS.Certificates[0].PrivateKey)
	cert := pem.EncodeToMemory(&pem.Block{Type: "CERTIFICATE", Bytes: certSource.Certificate().Raw})
	certSource.Close()
	if err != nil {
		t.Fatal(err)
	}
	key := pem.EncodeToMemory(&pem.Block{Type: "PRIVATE KEY", Bytes: keyDER})
	const id = "d7dcb6ab-548a-4522-afc3-41f1c347fe23"
	const dual = "token: [local-token], users: {" + id + ": local-pass}"
	const users = "users: {alice: local-pass}"
	for _, sample := range []struct{ name, kind, in, out string }{
		{"tuic-v4", "tuic", dual, "token: local-token, request-timeout: 2500"},
		{"tuic-v5", "tuic", dual, "uuid: " + id + ", password: local-pass"},
		{"hy2-gecko", "hysteria2", users + ", obfs: gecko, obfs-password: mask", "password: local-pass, obfs: gecko, obfs-password: mask"},
		{"hy2-salamander", "hysteria2", users + ", obfs: salamander, obfs-password: mask", "password: local-pass, obfs: salamander, obfs-password: mask"},
		{"mieru-tcp", "mieru", users + ", transport: TCP, tcp-idle-timeout: 60", "username: alice, password: local-pass, transport: TCP, handshake-mode: HANDSHAKE_STANDARD"},
		{"mieru-udp", "mieru", users + ", transport: UDP", "username: alice, password: local-pass, transport: UDP, multiplexing: MULTIPLEXING_LOW"},
	} {
		t.Run(sample.name, func(t *testing.T) {
			var port int
			if sample.name == "mieru-tcp" {
				l, p := loopbackSocket(t)
				port = p
				l.Close()
			} else {
				l, err := net.ListenPacket("udp4", "127.0.0.1:0")
				if err != nil {
					t.Fatal(err)
				}
				port = l.LocalAddr().(*net.UDPAddr).Port
				l.Close()
			}
			in, out := sample.in, sample.out
			if sample.kind != "mieru" {
				in += fmt.Sprintf(", certificate: %q, private-key: %q", cert, key)
				out += ", sni: example.com"
			}
			ports := fmt.Sprintf("port: %d", port)
			if sample.name == "mieru-udp" {
				ports = fmt.Sprintf("port-range: '%d-%d'", port, port)
			}
			if sample.name == "hy2-gecko" {
				ports = fmt.Sprintf("ports: '%d', hop-interval: '10-30'", port)
			}
			body := fmt.Sprintf(`listeners: [{name: local-in, type: %s, listen: 127.0.0.1, port: %d, %s}]
proxies: [{name: local-out, type: %s, server: 127.0.0.1, %s, %s}]
rules: ['MATCH,DIRECT']
`, sample.kind, port, in, sample.kind, ports, out)

			apply := func(trust bool) {
				t.Helper()
				input := body
				if trust {
					input += fmt.Sprintf("tls: {custom-certifactes: [%q]}\n", cert)
				}
				receipt := installFixture(t, input)
				reported, err := json.Marshal(receipt)
				if err != nil || !bytes.Contains(reported, []byte(`"inboundStarted":[true]`)) {
					t.Fatal("missing active listener receipt")
				}
				for _, marker := range []string{id, "local-pass", "local-token", "PRIVATE KEY", "local-in", "local-out"} {
					if bytes.Contains(reported, []byte(marker)) {
						t.Fatal("private protocol metadata in receipt")
					}
				}
			}
			probe := func() error {
				t.Helper()
				proxy := tunnel.Proxies()["local-out"]
				if proxy == nil {
					t.Fatal("outbound missing")
				}
				ctx, cancel := context.WithTimeout(context.Background(), 4*time.Second)
				defer cancel()
				dst := origin.Listener.Addr().(*net.TCPAddr).Port
				conn, err := proxy.DialContext(ctx, &C.Metadata{NetWork: C.TCP, DstIP: netip.MustParseAddr("127.0.0.1"), DstPort: uint16(dst)})
				if err != nil {
					return err
				}
				defer conn.Close()
				conn.SetDeadline(time.Now().Add(4 * time.Second))
				req, _ := http.NewRequest(http.MethodGet, origin.URL+"/probe", nil)
				req.Close = true
				if err = req.Write(conn); err != nil {
					return err
				}
				resp, err := http.ReadResponse(bufio.NewReader(conn), req)
				if err != nil {
					return err
				}
				resp.Body.Close()
				if resp.StatusCode != 204 || resp.Header.Get("X-Local-Probe") != "through-listener" {
					return errors.New("did not reach local origin")
				}
				return nil
			}
			tls := sample.kind != "mieru"
			apply(tls)
			if err := probe(); err != nil {
				t.Fatal(err)
			}
			if tls {
				// The listener and endpoint remain unchanged. The old client's
				// connection and trust must not carry the next profile.
				apply(false)
				var untrusted x509.UnknownAuthorityError
				if err := probe(); !errors.As(err, &untrusted) {
					t.Fatalf("expected certificate rejection, got %v", err)
				}
				apply(true)
				if err := probe(); err != nil {
					t.Fatal(err)
				}
			}
		})
	}
}

package dns

import (
	"context"
	"crypto/x509"
	"encoding/base64"
	"encoding/binary"
	"io"
	"net"
	"net/http/httptest"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"github.com/metacubex/http"
	"github.com/metacubex/mihomo/component/ca"
	"github.com/metacubex/mihomo/component/dialer"
	"github.com/metacubex/quic-go"
	"github.com/metacubex/quic-go/http3"
	"github.com/metacubex/tls"
	D "github.com/miekg/dns"
)

// No real roots, Internet or private endpoints. Both servers receive DNS wire
// messages over UDP loopback only. An HTTP/2 fallback cannot satisfy the H3 case.
func TestSlClashQUICTrust(t *testing.T) {
	initial := ca.GetCertPool()
	defer ca.PublishCertPool(initial)
	fixture := httptest.NewTLSServer(nil)
	pair := fixture.TLS.Certificates[0]
	trusted := x509.NewCertPool()
	trusted.AddCert(fixture.Certificate())
	fixture.Close()
	other := x509.NewCertPool()
	for _, proto := range []string{"doq", "h3"} {
		t.Run(proto, func(t *testing.T) {
			var hits atomic.Int32
			answer := func(b []byte) []byte {
				q := new(D.Msg)
				if q.Unpack(b) != nil || len(q.Question) != 1 || q.Question[0].Qtype != D.TypeA {
					return nil
				}
				msg := new(D.Msg).SetReply(q)
				msg.Answer = []D.RR{&D.A{Hdr: D.RR_Header{Name: q.Question[0].Name, Rrtype: D.TypeA, Class: D.ClassINET, Ttl: 60}, A: net.IPv4(192, 0, 2, 33)}}
				data, err := msg.Pack()
				if err != nil {
					return nil
				}
				hits.Add(1)
				return data
			}
			pc, err := net.ListenPacket("udp4", "127.0.0.1:0")
			if err != nil {
				t.Fatal(err)
			}
			defer pc.Close()
			tlsCfg := &tls.Config{NextProtos: []string{proto}, Certificates: []tls.Certificate{{Certificate: pair.Certificate, PrivateKey: pair.PrivateKey}}}
			addr := pc.LocalAddr().String()
			ns := NameServer{Net: "quic", Addr: addr}
			if proto == "h3" {
				ns = NameServer{Net: "https", Addr: "https://" + addr + "/dns-query", Params: map[string]string{"h3": "true"}}
				s := &http3.Server{TLSConfig: tlsCfg, Handler: http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
					if r.ProtoMajor != 3 || r.URL.Path != "/dns-query" {
						w.WriteHeader(400)
						return
					}
					query, err := base64.RawURLEncoding.DecodeString(r.URL.Query().Get("dns"))
					if err != nil {
						w.WriteHeader(400)
						return
					}
					w.Header().Set("Content-Type", "application/dns-message")
					_, _ = w.Write(answer(query))
				})}
				defer s.Close()
				go func() { _ = s.Serve(pc) }()
			} else {
				ln, err := quic.Listen(pc, tlsCfg, nil)
				if err != nil {
					t.Fatal(err)
				}
				defer ln.Close()
				ctx, cancel := context.WithCancel(context.Background())
				defer cancel()
				go func() {
					for {
						c, err := ln.Accept(ctx)
						if err != nil {
							return
						}
						go func() {
							for {
								stream, err := c.AcceptStream(ctx)
								if err != nil {
									return
								}
								_ = stream.SetDeadline(time.Now().Add(4 * time.Second))
								b, err := io.ReadAll(io.LimitReader(stream, 65538))
								if err != nil || len(b) < 2 || int(binary.BigEndian.Uint16(b)) != len(b)-2 {
									_ = stream.Close()
									return
								}
								result := answer(b[2:])
								_, _ = stream.Write(append(binary.BigEndian.AppendUint16(nil, uint16(len(result))), result...))
								_ = stream.Close()
							}
						}()
					}
				}()
			}
			for _, trust := range []bool{false, true} {
				owned, active := other, trusted
				if trust {
					owned, active = trusted, other
				}
				ca.PublishCertPool(owned)
				resolver := NewResolver(Config{Main: []NameServer{ns}, TrustRoots: owned})
				ca.PublishCertPool(active)
				for i, name := range []string{"first.invalid.", "second.invalid."} {
					if i == 1 {
						dialer.AdvanceNetworkGeneration()
					}
					before := hits.Load()
					ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
					r, err := resolver.ExchangeContext(ctx, new(D.Msg).SetQuestion(name, D.TypeA))
					cancel()
					if !trust {
						if err == nil || !strings.Contains(err.Error(), "unknown authority") || hits.Load() != before {
							t.Fatalf("untrusted step %d: %v, queries %d", i, err, hits.Load()-before)
						}
						continue
					}
					if err != nil || hits.Load() <= before || r == nil || len(r.Answer) != 1 {
						t.Fatalf("trusted step %d: %v, queries %d", i, err, hits.Load()-before)
					}
					if a, ok := r.Answer[0].(*D.A); !ok || a.A.String() != "192.0.2.33" {
						t.Fatal("wrong answer")
					}
				}
				resolver.ResetConnection()
			}
		})
	}
}

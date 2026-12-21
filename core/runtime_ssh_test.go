package main

import (
	"bytes"
	"context"
	"crypto/ed25519"
	"crypto/rand"
	"encoding/pem"
	"fmt"
	"strings"
	"testing"
	"time"

	"github.com/metacubex/ssh"
)

// Generate a transient server identity and client key in memory. The server
// never forwards the direct-tcpip channel or accepts an interactive session.
func checkSSHIdentity(t *testing.T) {
	makeKey := func() (ssh.Signer, ed25519.PrivateKey) {
		_, priv, err := ed25519.GenerateKey(rand.Reader)
		if err != nil {
			t.Fatal(err)
		}
		signer, err := ssh.NewSignerFromKey(priv)
		if err != nil {
			t.Fatal(err)
		}
		return signer, priv
	}
	host, _ := makeKey()
	login, key := makeKey()
	block, err := ssh.MarshalPrivateKey(key, "fixture")
	if err != nil {
		t.Fatal(err)
	}
	for _, tc := range []struct {
		name           string
		pin            ssh.PublicKey
		useKey, reject bool
	}{
		{"pinned", host.PublicKey(), true, false},
		{"password", host.PublicKey(), false, false},
		{"rejected", login.PublicKey(), true, true},
		{"unpinned", nil, false, false},
	} {
		t.Run(tc.name, func(t *testing.T) {
			ln, port := loopbackSocket(t)
			defer ln.Close()
			opts := "type: ssh, username: demo, password: sample"
			if tc.pin != nil {
				opts += fmt.Sprintf(", host-key: [%q]", strings.TrimSpace(string(ssh.MarshalAuthorizedKey(tc.pin))))
			}
			if tc.useKey {
				opts += fmt.Sprintf(", private-key: %q", pem.EncodeToMemory(block))
			}
			proxy := accountProxy(t, port, opts, nil)
			done := make(chan bool, 1)
			go func() {
				ok := false
				defer func() { done <- ok }()
				c, err := ln.Accept()
				if err != nil {
					return
				}
				defer c.Close()
				c.SetDeadline(time.Now().Add(5 * time.Second))
				method := ""
				cfg := &ssh.ServerConfig{
					PublicKeyCallback: func(m ssh.ConnMetadata, k ssh.PublicKey) (*ssh.Permissions, error) {
						if m.User() != "demo" || !bytes.Equal(k.Marshal(), login.PublicKey().Marshal()) {
							return nil, fmt.Errorf("unexpected test key")
						}
						method = "key"
						return nil, nil
					},
					PasswordCallback: func(m ssh.ConnMetadata, p []byte) (*ssh.Permissions, error) {
						if m.User() != "demo" || string(p) != "sample" {
							return nil, fmt.Errorf("unexpected test login")
						}
						method = "password"
						return nil, nil
					},
				}
				cfg.AddHostKey(host)
				srv, channels, requests, err := ssh.NewServerConn(c, cfg)
				if err != nil {
					ok = tc.reject && method == ""
					return
				}
				defer srv.Close()
				go ssh.DiscardRequests(requests)
				ch := <-channels
				if ch == nil || ch.ChannelType() != "direct-tcpip" {
					return
				}
				stream, _, err := ch.Accept()
				if err != nil {
					return
				}
				defer stream.Close()
				ok = method == "key" && tc.useKey || method == "password" && !tc.useKey
			}()
			ctx, cancel := context.WithTimeout(context.Background(), 6*time.Second)
			defer cancel()
			c, err := accountDial(ctx, proxy)
			if c != nil {
				c.Close()
			}
			if tc.reject {
				if err == nil || !strings.Contains(err.Error(), "host key mismatch") {
					t.Fatal("expected explicit host key rejection")
				}
			} else if err != nil {
				t.Fatal("expected successful test session")
			}
			select {
			case ok := <-done:
				if !ok {
					t.Fatal("unexpected server observation")
				}
			case <-ctx.Done():
				t.Fatal("no SSH result")
			}
		})
	}
}

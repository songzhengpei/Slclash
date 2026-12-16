package main

import (
	"bytes"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

func makeProviderTicket(t *testing.T, home, header string, content []byte) (providerTicket, string) {
	t.Helper()
	dir := filepath.Join(home, providerFileDir)
	if err := os.MkdirAll(dir, 0700); err != nil {
		t.Fatal(err)
	}
	data := append([]byte(header+"\n"), content...)
	sum := sha256.Sum256(data)
	ticket := providerTicket{ID: strings.Repeat("7", 32), Length: int64(len(data)), SHA: hex.EncodeToString(sum[:])}
	path := filepath.Join(dir, ticket.ID+".ready")
	if err := os.WriteFile(path, data, 0600); err != nil {
		t.Fatal(err)
	}
	return ticket, path
}

const sideHeader = `{"method":"sideLoadExternalProvider","type":"Proxy","generation":"release","providerName":"节🚀"}`
const normalizeHeader = `{"method":"normalizeProviderContent"}`

func TestProviderFileConcurrentClaim(t *testing.T) {
	home := t.TempDir()
	content := bytes.Repeat([]byte("测试🚀\r\n"), 4096)
	ticket, _ := makeProviderTicket(t, home, sideHeader, content)
	results := make(chan bool, 8)
	for i := 0; i < cap(results); i++ {
		go func() {
			target, body, err := consumeProviderFileAt(home, ticket, sideLoadExternalProviderMethod)
			results <- err == nil && bytes.Equal(content, body) && target.Name == "节🚀" && target.Type == "Proxy" && target.Generation == "release"
		}()
	}
	accepted := 0
	for i := 0; i < cap(results); i++ {
		if <-results {
			accepted++
		}
	}
	if accepted != 1 {
		t.Fatalf("accepted %d requests", accepted)
	}
	if entries, err := os.ReadDir(filepath.Join(home, providerFileDir)); err != nil || len(entries) != 0 {
		t.Fatalf("payload not cleaned: %v %v", entries, err)
	}
}
func TestProviderFileValidation(t *testing.T) {
	home := t.TempDir()
	for _, tc := range []struct {
		name, header string
		body         []byte
		method       Method
	}{
		{"wrong-action", sideHeader, []byte("A"), normalizeProviderContentMethod},
		{"missing-target", `{"method":"sideLoadExternalProvider"}`, []byte("A"), sideLoadExternalProviderMethod},
		{"bom", sideHeader, []byte("\ufeffabc"), sideLoadExternalProviderMethod},
		{"not-text", sideHeader, []byte{0xfe}, sideLoadExternalProviderMethod},
		{"empty", normalizeHeader, nil, normalizeProviderContentMethod},
		{"oversize-header", strings.Repeat("a", providerHeaderLimit), []byte("A"), normalizeProviderContentMethod},
	} {
		t.Run(tc.name, func(t *testing.T) {
			ticket, _ := makeProviderTicket(t, home, tc.header, tc.body)
			if _, _, err := consumeProviderFileAt(home, ticket, tc.method); !errors.Is(err, invalidProviderFile) {
				t.Fatal(err)
			}
		})
	}
	ticket, path := makeProviderTicket(t, home, normalizeHeader, []byte{0xff, 1, 0})
	bad := ticket
	bad.ID = "../anything"
	reject := func(v providerTicket) {
		t.Helper()
		if _, _, err := consumeProviderFileAt(home, v, normalizeProviderContentMethod); !errors.Is(err, invalidProviderFile) {
			t.Fatalf("accepted invalid ticket: %v", err)
		}
	}
	reject(bad)
	bad = ticket
	bad.Length--
	reject(bad)
	bad = ticket
	bad.Length = providerPayloadLimit + providerHeaderLimit + 1
	reject(bad)
	bad = ticket
	bad.SHA = strings.Repeat("a", 64)
	reject(bad)
	if _, err := os.Stat(path); !os.IsNotExist(err) {
		t.Fatalf("corrupt file retained %v", err)
	}
	ticket, _ = makeProviderTicket(t, home, normalizeHeader, []byte{0xff, 1, 0})
	_, got, err := consumeProviderFileAt(home, ticket, normalizeProviderContentMethod)
	if err != nil || !bytes.Equal(got, []byte{0xff, 1, 0}) {
		t.Fatal("normalizer payload changed")
	}
}
func TestProviderFileStartupSweep(t *testing.T) {
	home := t.TempDir()
	ticket, ready := makeProviderTicket(t, home, normalizeHeader, []byte("A"))
	dir := filepath.Dir(ready)
	now := time.Now()
	old := now.Add(-providerFileTTL - time.Minute)
	if err := os.Chtimes(ready, old, old); err != nil {
		t.Fatal(err)
	}
	if _, _, err := consumeProviderFileAt(home, ticket, normalizeProviderContentMethod); err == nil {
		t.Fatal("stale ticket accepted")
	}
	stillLive := filepath.Join(dir, ticket.ID+".part")
	if err := os.WriteFile(stillLive, nil, 0600); err != nil {
		t.Fatal(err)
	}
	keep := filepath.Join(dir, "other.yaml")
	if err := os.WriteFile(keep, nil, 0600); err != nil {
		t.Fatal(err)
	}
	if err := os.Chtimes(keep, old, old); err != nil {
		t.Fatal(err)
	}
	sweepProviderFiles(home, now)
	if _, err := os.Stat(ready); !os.IsNotExist(err) {
		t.Fatal("retained old file")
	}
	for _, p := range []string{keep, stillLive} {
		if _, err := os.Stat(p); err != nil {
			t.Fatal(err)
		}
	}
}
func TestProviderFileNoLinkedDirectory(t *testing.T) {
	home := t.TempDir()
	original := t.TempDir()
	ticket, path := makeProviderTicket(t, original, normalizeHeader, []byte("A"))
	if err := os.Symlink(filepath.Dir(path), filepath.Join(home, providerFileDir)); err != nil {
		t.Skip("cannot create symlink on this host")
	}
	if _, _, err := consumeProviderFileAt(home, ticket, normalizeProviderContentMethod); err == nil {
		t.Fatal("linked directory accepted")
	}
	sweepProviderFiles(home, time.Now().Add(time.Hour))
	if _, err := os.Stat(path); err != nil {
		t.Fatal(err)
	}
}

package main

import (
	"bytes"
	"encoding/base64"
	"fmt"
	"strings"
	"testing"
	"time"
)

func packet(id string, offset, total int, data []byte) string {
	return fmt.Sprintf("%s%s/%d/%d/%s", bufferPrefix, id, offset, total, base64.StdEncoding.EncodeToString(data))
}
func TestPreviewMemoryLifecycle(t *testing.T) {
	p := previewPool{transfers: make(map[string]*previewBuffer), idle: time.Second}
	data := bytes.Repeat([]byte("长文本"), 160000)
	a, b := strings.Repeat("a", 32), strings.Repeat("b", 32)
	if p.accept(packet(b, 0, 10, []byte("test"))) != "" {
		t.Fatal("parallel begin")
	}
	for i := 0; i < len(data); i += packetBytes {
		n := i + packetBytes
		if n > len(data) {
			n = len(data)
		}
		if p.accept(packet(a, i, len(data), data[i:n])) != "" {
			t.Fatal(i)
		}
	}
	if p.accept(packet(a, 0, len(data), data[:5])) == "" {
		t.Fatal("duplicate accepted")
	}
	if got, err := p.read(bufferPrefix + a); err != nil || !bytes.Equal(data, got) {
		t.Fatal("reassembly failed")
	}
	if _, err := p.read(bufferPrefix + a); err == nil {
		t.Fatal("replayed")
	}
	if _, err := p.read(bufferPrefix + b); err == nil {
		t.Fatal("incomplete accepted")
	}
	if p.accept(packet(b, 0, previewLimit+1, []byte("test"))) == "" {
		t.Fatal("over limit")
	}
	if p.accept(packet(b, 0, 8, []byte("test"))) != "" || p.accept(bufferPrefix+b+"/abort") != "" || p.reserved != 0 {
		t.Fatal("abort")
	}
	p.idle = 15 * time.Millisecond
	if p.accept(packet(a, 0, 4, []byte("test"))) != "" {
		t.Fatal("start")
	}
	end := time.Now().Add(time.Second)
	for time.Now().Before(end) {
		p.Lock()
		done := p.reserved == 0 && len(p.transfers) == 0
		p.Unlock()
		if done {
			return
		}
		time.Sleep(time.Millisecond)
	}
	t.Fatal("abandoned transfer retained")
}
func TestPreviewUsesExistingConsumers(t *testing.T) {
	id := strings.Repeat("z", 32)
	data := []byte("mode: rule\nrules: ['MATCH,DIRECT']\n")
	upload := func() string {
		if previews.accept(packet(id, 0, len(data), data)) != "" {
			t.Fatal("upload")
		}
		return bufferPrefix + id
	}
	if runtimePreflight(upload()) != "" || handleValidateConfig(upload()) != "" {
		t.Fatal("validation")
	}
	cfg, err := handleGetConfig(upload())
	if err != nil || len(cfg.Rule) != 1 {
		t.Fatal("snapshot")
	}
}

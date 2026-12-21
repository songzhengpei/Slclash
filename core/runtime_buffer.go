package main

import (
	"encoding/base64"
	"errors"
	"strconv"
	"strings"
	"sync"
	"time"
)

// Detached from runtime state. A lost client cannot leave a file behind.
// Transfers are sequential per id, bounded in aggregate and expire on idle.
const bufferPrefix = "@preview/"
const packetBytes = 48 * 1024
const previewLimit = 64 << 20

type previewBuffer struct {
	data    []byte
	total   int
	timer   *time.Timer
	expires time.Time
}
type previewPool struct {
	sync.Mutex
	transfers map[string]*previewBuffer
	reserved  int
	idle      time.Duration
}

var previews = &previewPool{transfers: make(map[string]*previewBuffer), idle: 30 * time.Second}
var errPreview = errors.New("incomplete configuration transfer")

func (p *previewPool) drop(id string) {
	if v := p.transfers[id]; v != nil {
		v.timer.Stop()
		p.reserved -= v.total
		delete(p.transfers, id)
	}
}

func (p *previewPool) accept(packet string) string {
	fields := strings.SplitN(strings.TrimPrefix(packet, bufferPrefix), "/", 4)
	if len(fields) < 2 || len(fields[0]) != 32 {
		return "transfer"
	}
	id := fields[0]
	p.Lock()
	defer p.Unlock()
	if fields[1] == "abort" {
		p.drop(id)
		return ""
	}
	if len(fields) != 4 || len(fields[3]) > base64.StdEncoding.EncodedLen(packetBytes) {
		return "transfer"
	}
	offset, e1 := strconv.Atoi(fields[1])
	total, e2 := strconv.Atoi(fields[2])
	if e1 != nil || e2 != nil || total <= 0 || total > previewLimit || offset < 0 || offset >= total {
		return "transfer"
	}
	chunk, err := base64.StdEncoding.DecodeString(fields[3])
	if err != nil || len(chunk) == 0 || offset+len(chunk) > total {
		return "transfer"
	}
	v := p.transfers[id]
	if v == nil {
		if offset != 0 || len(p.transfers) >= 8 || p.reserved+total > previewLimit {
			return "transfer"
		}
		// Do not retain the packet string via the small key.
		id = strings.Clone(id)
		v = &previewBuffer{total: total}
		p.reserved += total
		p.transfers[id] = v
		v.timer = time.AfterFunc(p.idle, func() {
			p.Lock()
			defer p.Unlock()
			if p.transfers[id] == v && !time.Now().Before(v.expires) {
				p.drop(id)
			}
		})
	}
	if total != v.total || len(v.data) != offset {
		return "transfer"
	}
	v.data = append(v.data, chunk...)
	v.expires = time.Now().Add(p.idle)
	v.timer.Reset(p.idle)
	return ""
}

// A ticket is consumed once. File callers keep their existing contract.
func (p *previewPool) read(path string) ([]byte, error) {
	if !strings.HasPrefix(path, bufferPrefix) {
		return readFile(path)
	}
	id := strings.TrimPrefix(path, bufferPrefix)
	p.Lock()
	defer p.Unlock()
	v := p.transfers[id]
	if v == nil {
		return nil, errPreview
	}
	p.drop(id)
	if len(v.data) != v.total || time.Now().After(v.expires) {
		return nil, errPreview
	}
	return v.data, nil
}

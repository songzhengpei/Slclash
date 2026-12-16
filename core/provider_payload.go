package main

import (
	"bytes"
	"core/providerbridge"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"io"
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"sync"
	"time"
	"unicode/utf8"

	C "github.com/metacubex/mihomo/constant"
)

const (
	providerFileDir      = ".provider-ipc-v1"
	providerHeaderLimit  = 16 << 10
	providerPayloadLimit = 20 << 20
	providerFileTTL      = 10 * time.Minute
)

var (
	invalidProviderFile = errors.New("invalid or expired provider payload")
	ticketName          = regexp.MustCompile("^[0-9a-f]{32}$")
	stagedName          = regexp.MustCompile("^[0-9a-f]{32}[.](part|ready|claimed)$")
)

type providerTicket struct {
	ID     string `json:"id"`
	Length int64  `json:"length"`
	SHA    string `json:"sha256"`
}

func providerStage(home string) (string, bool) {
	if !filepath.IsAbs(home) {
		return "", false
	}
	dir := filepath.Join(home, providerFileDir)
	info, err := os.Lstat(dir)
	return dir, err == nil && info.IsDir() && info.Mode()&os.ModeSymlink == 0
}

// Sweep only abandoned request files, never provider data or a linked directory.
func sweepProviderFiles(home string, now time.Time) {
	dir, ok := providerStage(home)
	if !ok {
		return
	}
	list, err := os.ReadDir(dir)
	if err != nil {
		return
	}
	for _, entry := range list {
		if !stagedName.MatchString(entry.Name()) {
			continue
		}
		if info, err := entry.Info(); err == nil && info.Mode().IsRegular() && now.Sub(info.ModTime()) > providerFileTTL {
			_ = os.Remove(filepath.Join(dir, entry.Name()))
		}
	}
}

func normalizeProviderRequest(raw string) ([]map[string]any, error) {
	if !strings.HasPrefix(raw, "{") {
		return handleNormalizeProviderContent(raw)
	}
	var descriptor struct {
		File providerTicket `json:"providerFile"`
	}
	if json.Unmarshal([]byte(raw), &descriptor) != nil {
		return nil, invalidProviderFile
	}
	_, payload, err := consumeProviderFile(descriptor.File, normalizeProviderContentMethod)
	if err != nil {
		return nil, err
	}
	return normalizeProviderContent(payload)
}

func consumeProviderFile(ticket providerTicket, method Method) (providerbridge.Target, []byte, error) {
	runLock.Lock()
	home := C.Path.HomeDir()
	ready := isInit
	runLock.Unlock()
	if !ready {
		return providerbridge.Target{}, nil, invalidProviderFile
	}
	return consumeProviderFileAt(home, ticket, method)
}

// Keep the metadata check and rename together. On Windows, simultaneous
// Lstat calls may hold handles that prevent the winning rename.
var providerClaim sync.Mutex

func claimProviderFile(dir string, ticket providerTicket) (string, error) {
	providerClaim.Lock()
	defer providerClaim.Unlock()
	path := filepath.Join(dir, ticket.ID+".ready")
	info, err := os.Lstat(path)
	if err != nil || !info.Mode().IsRegular() || info.Size() != ticket.Length || time.Since(info.ModTime()) > providerFileTTL {
		return "", invalidProviderFile
	}
	claimed := filepath.Join(dir, ticket.ID+".claimed")
	if os.Rename(path, claimed) != nil {
		return "", invalidProviderFile
	}
	return claimed, nil
}

// Claim once before reading. Neither the home directory nor a filename is
// supplied by the request, and the digest also covers the original identity.
func consumeProviderFileAt(home string, ticket providerTicket, method Method) (providerbridge.Target, []byte, error) {
	var empty providerbridge.Target
	dir, ok := providerStage(home)
	if !ok || !ticketName.MatchString(ticket.ID) || ticket.Length <= 0 || ticket.Length > providerHeaderLimit+providerPayloadLimit || len(ticket.SHA) != 64 {
		return empty, nil, invalidProviderFile
	}
	claimed, err := claimProviderFile(dir, ticket)
	if err != nil {
		return empty, nil, err
	}
	defer os.Remove(claimed)
	// Windows resolves the file ID lazily when SameFile is called. The
	// producer's original path no longer exists after the claim.
	info, err := os.Lstat(claimed)
	if err != nil || !info.Mode().IsRegular() || info.Size() != ticket.Length || time.Since(info.ModTime()) > providerFileTTL {
		return empty, nil, invalidProviderFile
	}
	f, err := os.Open(claimed)
	if err != nil {
		return empty, nil, invalidProviderFile
	}
	defer f.Close()
	current, err := f.Stat()
	if err != nil || !os.SameFile(info, current) {
		return empty, nil, invalidProviderFile
	}
	raw, err := io.ReadAll(io.LimitReader(f, ticket.Length+1))
	if err != nil || int64(len(raw)) != ticket.Length {
		return empty, nil, invalidProviderFile
	}
	sum := sha256.Sum256(raw)
	if hex.EncodeToString(sum[:]) != ticket.SHA {
		return empty, nil, invalidProviderFile
	}
	head, payload, found := bytes.Cut(raw, []byte{'\n'})
	var header struct {
		providerbridge.Target
		Method Method `json:"method"`
	}
	if !found || len(head) >= providerHeaderLimit || len(payload) == 0 || len(payload) > providerPayloadLimit ||
		json.Unmarshal(head, &header) != nil || header.Method != method {
		return empty, nil, invalidProviderFile
	}
	switch method {
	case sideLoadExternalProviderMethod:
		if header.Name == "" || header.Type == "" || header.Generation == "" || !utf8.Valid(payload) || bytes.HasPrefix(payload, []byte{0xef, 0xbb, 0xbf}) {
			return empty, nil, invalidProviderFile
		}
	case normalizeProviderContentMethod:
		if header.Target != empty {
			return empty, nil, invalidProviderFile
		}
	default:
		return empty, nil, invalidProviderFile
	}
	return header.Target, payload, nil
}

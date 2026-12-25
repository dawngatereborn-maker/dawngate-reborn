package rebornapi

import (
	"encoding/json"
	"net/http"
	"os"
	"path/filepath"
	"strconv"
	"strings"
)

// The two-step update for older launchers.
//
// A launcher applies only an update list signed with a key it was built with, and it can play only on a server of its
// own version. When a list is signed with a newer key, an older launcher refuses it and stays locked out. For those,
// <UpdatesDir>/.bridge keeps an earlier list just as it was signed (manifest.json, manifest.json.sig) with the files it
// names. A launcher older than that list's version gets that list and those files, which bring it to a launcher that
// knows the newer key. That one has the list's version, so its next look gets the current list.
//
// Without the folder, or with an incomplete one, every launcher gets the current list. The folder's name starts with a
// dot, so a scan for a new list and /files/ both pass over it.

// bridgeUAPrefix is what the program that applies updates sends (launcher/reborn.go). The launcher window's own name,
// DawngateRebornLauncher/, is left out on purpose: it only shows the list, and its number isn't always the release's.
const bridgeUAPrefix = "Dawngate-Reborn/"

// bridgeFor returns the earlier list for a launcher older than it.
func (s *Server) bridgeFor(r *http.Request) (raw []byte, sig string, ok bool) {
	if s.upAbs == "" {
		return nil, "", false
	}
	v, found := strings.CutPrefix(r.UserAgent(), bridgeUAPrefix)
	if !found {
		return nil, "", false
	}
	have, ok := releaseTriplet(v)
	if !ok {
		return nil, "", false
	}
	raw, sig, ok = s.readSignedManifest(filepath.Join(s.upAbs, bridgeDir))
	if !ok {
		return nil, "", false
	}
	var m struct {
		Version string `json:"version"`
	}
	if json.Unmarshal(raw, &m) != nil {
		return nil, "", false
	}
	list, ok := releaseTriplet(m.Version)
	if !ok || !olderRelease(have, list) {
		return nil, "", false
	}
	return raw, sig, true
}

// signedManifestFor is the signed list for this launcher: the earlier one when it needs it, else the current one.
func (s *Server) signedManifestFor(r *http.Request) ([]byte, string, bool) {
	if raw, sig, ok := s.bridgeFor(r); ok {
		return raw, sig, true
	}
	return s.readSignedManifest(s.upAbs)
}

// bridgeFile is the earlier list's copy of a file (rel: cleaned by cleanRelSlash) for a launcher that gets that list.
func (s *Server) bridgeFile(r *http.Request, rel string) (string, bool) {
	if _, _, ok := s.bridgeFor(r); !ok {
		return "", false
	}
	p := filepath.Join(s.upAbs, bridgeDir, filepath.FromSlash(rel))
	if fi, err := os.Stat(p); err != nil || !fi.Mode().IsRegular() {
		return "", false
	}
	return p, true
}

// releaseTriplet reads a release's name (v1.1.9); ok is false for any other build's.
func releaseTriplet(s string) (v [3]int, ok bool) {
	s = strings.TrimSpace(s)
	s = strings.TrimPrefix(strings.TrimPrefix(s, "v"), "V")
	parts := strings.Split(s, ".")
	if len(parts) != 3 {
		return v, false
	}
	for i, p := range parts {
		n, err := strconv.Atoi(p)
		if err != nil || n < 0 {
			return v, false
		}
		v[i] = n
	}
	return v, true
}

func olderRelease(a, b [3]int) bool {
	for i := range a {
		if a[i] != b[i] {
			return a[i] < b[i]
		}
	}
	return false
}

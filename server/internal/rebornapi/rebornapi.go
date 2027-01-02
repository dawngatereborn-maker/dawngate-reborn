// Package rebornapi serves DawngateReborn's lightweight JSON account API and
// auto-update manifest/file server on a dedicated port (default 42129),
// sharing the exact same SQLite account store and argon2id password hashing as
// the Blaze game server.
package rebornapi

import (
	"bytes"
	"compress/gzip"
	"context"
	"crypto/hmac"
	"crypto/rand"
	"crypto/sha256"
	"crypto/subtle"
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"os"
	"path"
	"path/filepath"
	"sort"
	"strconv"
	"strings"
	"sync"
	"time"

	"dawngate/server/internal/accounts"
	"dawngate/server/internal/store"
)

const (
	keyFileName       = "reborn_api.key"
	retiredFile       = "retired.json"
	manifestFile      = "manifest.json"
	manifestSigFile   = "manifest.json.sig"
	ManifestSigHeader = "X-Reborn-Manifest-Sig"
	bridgeDir         = ".bridge" // under UpdatesDir: an earlier signed update list and its files (bridge.go)
	tokenTTL          = 90 * 24 * time.Hour
	maxBodySize       = 8192
)

// Status holds live server counts exposed to authenticated website sessions.
type Status struct {
	PlayersOnline  int
	MatchesRunning int
}

// LiveLobby describes an open pre-start custom/practice lobby for local status consumers (e.g. Discord status bot).
type LiveLobby struct {
	Name        string `json:"name"`
	Kind        string `json:"kind"`
	Region      string `json:"region,omitempty"`
	Players     int    `json:"players"`
	Spectators  int    `json:"spectators,omitempty"`
	Private     bool   `json:"private,omitempty"`
	BotsEnabled bool   `json:"bots_enabled,omitempty"`
}

// LiveMatch describes an active running match for local status consumers.
type LiveMatch struct {
	Name       string `json:"name,omitempty"`
	Kind       string `json:"kind"`
	Region     string `json:"region,omitempty"`
	State      string `json:"state"`
	Players    int    `json:"players"`
	Spectators int    `json:"spectators,omitempty"`
	Bots       int    `json:"bots,omitempty"`
	ElapsedSec int    `json:"elapsed_sec"`
}

// LiveStatus holds detailed live state for localhost-only consumers (never exposed publicly).
type LiveStatus struct {
	PlayersOnline  int         `json:"players_online"`
	MatchesRunning int         `json:"matches_running"`
	PvPQueue       int         `json:"pvp_queue"`
	Players        []string    `json:"players"`
	OpenLobbies    []LiveLobby `json:"open_lobbies"`
	RunningGames   []LiveMatch `json:"running_games"`
}

// Config configures the DawngateReborn account & update HTTP API.
type Config struct {
	Bind        string
	Port        int
	UpdatesDir  string
	DataDir     string
	Version     string
	Store       *store.Store
	Status      func() Status
	Live        func() LiveStatus
	Join        *Join                     // the join page of the Discord lobby post's button; nil: none
	Friends     func(userID int64) []byte // the player's friends as JSON, for the launcher; nil: none
	EndSessions func(userID int64)
	Logf        func(format string, a ...any)
}

// Manifest is returned by GET /api/manifest.
type Manifest struct {
	Version string         `json:"version"`
	Files   []ManifestFile `json:"files"`
	Retired []string       `json:"retired,omitempty"`
}

// ManifestFile describes one downloadable file under UpdatesDir.
type ManifestFile struct {
	Path   string `json:"path"`
	Size   int64  `json:"size"`
	SHA256 string `json:"sha256"`
}

type cachedHash struct {
	size    int64
	modNano int64
	sha256  string
}

type cachedGzip struct {
	size    int64
	modNano int64
	data    []byte
}

type rateEntry struct {
	times []time.Time
}

// Server is a running DawngateReborn API listener.
type Server struct {
	cfg    Config
	key    []byte
	ln     net.Listener
	http   *http.Server
	logf   func(string, ...any)
	upAbs  string

	hashMu    sync.Mutex
	hashCache map[string]cachedHash

	gzMu    sync.Mutex
	gzCache map[string]cachedGzip

	rateMu sync.Mutex
	rates  map[string]*rateEntry
}

// Start binds and serves the DawngateReborn API.
func Start(cfg Config) (*Server, error) {
	if cfg.Port < 0 || cfg.Port > 65535 {
		return nil, fmt.Errorf("invalid reborn API port %d", cfg.Port)
	}
	if cfg.Store == nil {
		return nil, errors.New("rebornapi: nil account store")
	}
	logf := cfg.Logf
	if logf == nil {
		logf = func(string, ...any) {}
	}
	key, err := loadOrCreateKey(cfg.DataDir)
	if err != nil {
		return nil, fmt.Errorf("rebornapi key: %w", err)
	}
	upAbs := ""
	if strings.TrimSpace(cfg.UpdatesDir) != "" {
		if upAbs, err = filepath.Abs(cfg.UpdatesDir); err != nil {
			return nil, fmt.Errorf("rebornapi updates dir: %w", err)
		}
	}
	addr := net.JoinHostPort(cfg.Bind, fmt.Sprintf("%d", cfg.Port))
	ln, err := net.Listen("tcp4", addr)
	if err != nil {
		return nil, fmt.Errorf("rebornapi listen %s: %w", addr, err)
	}
	s := &Server{
		cfg:       cfg,
		key:       key,
		ln:        ln,
		logf:      logf,
		upAbs:     upAbs,
		hashCache: map[string]cachedHash{},
		gzCache:   map[string]cachedGzip{},
		rates:     map[string]*rateEntry{},
	}
	mux := http.NewServeMux()
	mux.HandleFunc("/api/health", s.handleHealth)
	mux.HandleFunc("/api/status", s.handleStatus)
	mux.HandleFunc("/api/live", s.handleLive)
	mux.HandleFunc("/api/manifest", s.handleManifest)
	mux.HandleFunc("/api/manifest.sig", s.handleManifestSig)
	mux.HandleFunc("/files/", s.handleFile)
	mux.HandleFunc("/api/account/register", s.handleRegister)
	mux.HandleFunc("/api/account/login", s.handleLogin)
	mux.HandleFunc("/api/account/me", s.handleMe)
	mux.HandleFunc("/api/account/username", s.handleUsername)
	mux.HandleFunc("/api/friends", s.handleFriends)
	mux.HandleFunc("/api/account/password", s.handlePassword)

	if cfg.Join != nil {
		mux.HandleFunc("/join/", s.handleJoin)
	}

	s.http = &http.Server{
		Handler:           mux,
		ReadHeaderTimeout: 10 * time.Second,
		ReadTimeout:       30 * time.Second,
		IdleTimeout:       60 * time.Second,
	}
	go func() {
		if err := s.http.Serve(ln); err != nil && !errors.Is(err, http.ErrServerClosed) {
			s.logf("rebornapi stopped: %v", err)
		}
	}()
	return s, nil
}

// Addr returns the bound listener address (host:port).
func (s *Server) Addr() string {
	if s == nil || s.ln == nil {
		return ""
	}
	return s.ln.Addr().String()
}

// Port returns the bound TCP port.
func (s *Server) Port() int {
	if s == nil || s.ln == nil {
		return 0
	}
	if ta, ok := s.ln.Addr().(*net.TCPAddr); ok {
		return ta.Port
	}
	return s.cfg.Port
}

// Close shuts down the API server gracefully.
func (s *Server) Close() {
	if s == nil || s.http == nil {
		return
	}
	ctx, cancel := context.WithTimeout(context.Background(), 3*time.Second)
	defer cancel()
	_ = s.http.Shutdown(ctx)
}

func loadOrCreateKey(dataDir string) ([]byte, error) {
	if dataDir == "" {
		k := make([]byte, 32)
		if _, err := rand.Read(k); err != nil {
			return nil, err
		}
		return k, nil
	}
	if err := os.MkdirAll(dataDir, 0o700); err != nil {
		return nil, err
	}
	p := filepath.Join(dataDir, keyFileName)
	if raw, err := os.ReadFile(p); err == nil {
		decoded, decErr := hex.DecodeString(strings.TrimSpace(string(raw)))
		if decErr == nil && len(decoded) == 32 {
			return decoded, nil
		}
	}
	k := make([]byte, 32)
	if _, err := rand.Read(k); err != nil {
		return nil, err
	}
	tmp := p + ".tmp"
	if err := os.WriteFile(tmp, []byte(hex.EncodeToString(k)+"\n"), 0o600); err != nil {
		return nil, err
	}
	if err := os.Rename(tmp, p); err != nil {
		_ = os.Remove(tmp)
		return nil, err
	}
	return k, nil
}

func clientIP(r *http.Request) string {
	host, _, err := net.SplitHostPort(r.RemoteAddr)
	if err != nil {
		host = r.RemoteAddr
	}
	if isLocalRemote(r.RemoteAddr) {
		if xri := strings.TrimSpace(r.Header.Get("X-Real-IP")); xri != "" {
			return xri
		}
		if xff := strings.TrimSpace(r.Header.Get("X-Forwarded-For")); xff != "" {
			first, _, _ := strings.Cut(xff, ",")
			if ip := strings.TrimSpace(first); ip != "" {
				return ip
			}
		}
	}
	return host
}

func (s *Server) allowAuth(r *http.Request) bool { return s.allow(clientIP(r), 30) }

// allow counts one request of key and says whether it is within limit a minute.
func (s *Server) allow(key string, limit int) bool {
	now := time.Now()
	cutoff := now.Add(-time.Minute)
	s.rateMu.Lock()
	defer s.rateMu.Unlock()
	ent := s.rates[key]
	if ent == nil {
		if len(s.rates) > 2048 {
			s.rates = map[string]*rateEntry{}
		}
		ent = &rateEntry{}
		s.rates[key] = ent
	}
	kept := ent.times[:0]
	for _, t := range ent.times {
		if t.After(cutoff) {
			kept = append(kept, t)
		}
	}
	if len(kept) >= limit {
		ent.times = kept
		return false
	}
	ent.times = append(kept, now)
	return true
}

func writeJSON(w http.ResponseWriter, status int, v any) {
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.Header().Set("Cache-Control", "no-store")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(v)
}

func writeErr(w http.ResponseWriter, status int, msg string) {
	writeJSON(w, status, map[string]any{"ok": false, "error": msg})
}

func decodeBody(r *http.Request, dst any) error {
	defer r.Body.Close()
	lim := io.LimitReader(r.Body, maxBodySize+1)
	b, err := io.ReadAll(lim)
	if err != nil {
		return err
	}
	if len(b) > maxBodySize {
		return errors.New("request too large")
	}
	return json.Unmarshal(b, dst)
}

func (s *Server) handleHealth(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet {
		writeErr(w, http.StatusMethodNotAllowed, "method not allowed")
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"ok":      true,
		"name":    "Dawngate Reborn",
		"version": s.cfg.Version,
	})
}

func (s *Server) handleStatus(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet {
		writeErr(w, http.StatusMethodNotAllowed, "method not allowed")
		return
	}
	resp := map[string]any{
		"ok":            true,
		"online":        true,
		"name":          "Dawngate Reborn",
		"version":       s.cfg.Version,
		"authenticated": false,
	}
	isLocal := isLocalRequest(r)
	if cred, name, err := s.verifyBearer(r); err == nil {
		display := name
		if acct, ok := s.cfg.Store.Account(cred.UserID); ok && acct.Email != "" {
			display = acct.Email
		}
		resp["authenticated"] = true
		resp["user"] = display
		if s.cfg.Status != nil {
			st := s.cfg.Status()
			resp["players_online"] = st.PlayersOnline
			resp["matches_running"] = st.MatchesRunning
		}
	} else if isLocal && s.cfg.Status != nil {
		st := s.cfg.Status()
		resp["players_online"] = st.PlayersOnline
		resp["matches_running"] = st.MatchesRunning
	}
	writeJSON(w, http.StatusOK, resp)
}

func isLocalRemote(remoteAddr string) bool {
	if host, _, err := net.SplitHostPort(remoteAddr); err == nil {
		if ip := net.ParseIP(host); ip != nil && ip.IsLoopback() {
			return true
		}
		if host == "72.60.164.124" {
			return true
		}
	}
	return false
}

func isLocalRequest(r *http.Request) bool {
	if strings.TrimSpace(r.Header.Get("X-Forwarded-For")) != "" || strings.TrimSpace(r.Header.Get("X-Real-IP")) != "" {
		return false
	}
	return isLocalRemote(r.RemoteAddr)
}

func (s *Server) handleLive(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet {
		writeErr(w, http.StatusMethodNotAllowed, "method not allowed")
		return
	}
	if !isLocalRequest(r) {
		writeErr(w, http.StatusForbidden, "local access only")
		return
	}
	resp := map[string]any{
		"ok":      true,
		"online":  true,
		"name":    "Dawngate Reborn",
		"version": s.cfg.Version,
	}
	if s.cfg.Live != nil {
		lv := s.cfg.Live()
		resp["players_online"] = lv.PlayersOnline
		resp["matches_running"] = lv.MatchesRunning
		resp["pvp_queue"] = lv.PvPQueue
		resp["players"] = lv.Players
		resp["open_lobbies"] = lv.OpenLobbies
		resp["running_games"] = lv.RunningGames
	}
	writeJSON(w, http.StatusOK, resp)
}

func (s *Server) readSignedManifest(dir string) ([]byte, string, bool) {
	if dir == "" {
		return nil, "", false
	}
	raw, err := os.ReadFile(filepath.Join(dir, manifestFile))
	if err != nil || len(raw) == 0 {
		return nil, "", false
	}
	sigRaw, err := os.ReadFile(filepath.Join(dir, manifestSigFile))
	if err != nil {
		return nil, "", false
	}
	sig := strings.TrimSpace(string(sigRaw))
	if sig == "" {
		return nil, "", false
	}
	return raw, sig, true
}

func (s *Server) handleManifest(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet {
		writeErr(w, http.StatusMethodNotAllowed, "method not allowed")
		return
	}
	if raw, sig, ok := s.signedManifestFor(r); ok {
		w.Header().Set("Content-Type", "application/json; charset=utf-8")
		w.Header().Set("Cache-Control", "no-store")
		w.Header().Set(ManifestSigHeader, sig)
		w.WriteHeader(http.StatusOK)
		_, _ = w.Write(raw)
		return
	}
	m, err := s.buildManifest()
	if err != nil {
		s.logf("rebornapi manifest error: %v", err)
		writeErr(w, http.StatusInternalServerError, "could not read updates manifest")
		return
	}
	writeJSON(w, http.StatusOK, m)
}

func (s *Server) handleManifestSig(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet {
		writeErr(w, http.StatusMethodNotAllowed, "method not allowed")
		return
	}
	_, sig, ok := s.signedManifestFor(r)
	if !ok {
		http.NotFound(w, r)
		return
	}
	w.Header().Set("Content-Type", "text/plain; charset=utf-8")
	w.Header().Set("Cache-Control", "no-store")
	w.WriteHeader(http.StatusOK)
	_, _ = w.Write([]byte(sig + "\n"))
}

func (s *Server) buildManifest() (Manifest, error) {
	m := Manifest{
		Version: s.cfg.Version,
		Files:   []ManifestFile{},
	}
	if s.upAbs == "" {
		return m, nil
	}
	st, err := os.Stat(s.upAbs)
	if errors.Is(err, os.ErrNotExist) {
		return m, nil
	}
	if err != nil {
		return m, err
	}
	if !st.IsDir() {
		return m, fmt.Errorf("%s is not a directory", s.upAbs)
	}
	if raw, err := os.ReadFile(filepath.Join(s.upAbs, retiredFile)); err == nil {
		var ret []string
		if json.Unmarshal(raw, &ret) == nil {
			for _, p := range ret {
				if clean, ok := cleanRelSlash(p); ok {
					m.Retired = append(m.Retired, clean)
				}
			}
			sort.Strings(m.Retired)
		}
	}
	err = filepath.WalkDir(s.upAbs, func(p string, d os.DirEntry, walkErr error) error {
		if walkErr != nil {
			return walkErr
		}
		name := d.Name()
		if p != s.upAbs && strings.HasPrefix(name, ".") {
			if d.IsDir() {
				return filepath.SkipDir
			}
			return nil
		}
		if d.IsDir() {
			return nil
		}
		lower := strings.ToLower(name)
		if lower == retiredFile || lower == manifestFile || lower == manifestSigFile || strings.HasSuffix(lower, ".tmp") || strings.HasSuffix(lower, ".bak") || strings.HasSuffix(lower, ".old") {
			return nil
		}
		info, err := d.Info()
		if err != nil || !info.Mode().IsRegular() {
			return nil
		}
		rel, err := filepath.Rel(s.upAbs, p)
		if err != nil {
			return err
		}
		slash := filepath.ToSlash(rel)
		digest, err := s.fileSHA256(p, slash, info.Size(), info.ModTime().UnixNano())
		if err != nil {
			return err
		}
		m.Files = append(m.Files, ManifestFile{
			Path:   slash,
			Size:   info.Size(),
			SHA256: digest,
		})
		return nil
	})
	if err != nil {
		return m, err
	}
	sort.Slice(m.Files, func(i, j int) bool { return m.Files[i].Path < m.Files[j].Path })
	return m, nil
}

func (s *Server) fileSHA256(fullPath, key string, size, modNano int64) (string, error) {
	s.hashMu.Lock()
	if c, ok := s.hashCache[key]; ok && c.size == size && c.modNano == modNano {
		s.hashMu.Unlock()
		return c.sha256, nil
	}
	s.hashMu.Unlock()

	f, err := os.Open(fullPath)
	if err != nil {
		return "", err
	}
	defer f.Close()
	h := sha256.New()
	if _, err := io.Copy(h, f); err != nil {
		return "", err
	}
	digest := hex.EncodeToString(h.Sum(nil))
	s.hashMu.Lock()
	s.hashCache[key] = cachedHash{size: size, modNano: modNano, sha256: digest}
	s.hashMu.Unlock()
	return digest, nil
}

func cleanRelSlash(raw string) (string, bool) {
	if raw == "" || strings.Contains(raw, "\\") || strings.Contains(raw, "\x00") {
		return "", false
	}
	if strings.HasPrefix(raw, "/") {
		return "", false
	}
	cleaned := path.Clean(raw)
	if cleaned == "." || cleaned == ".." || strings.HasPrefix(cleaned, "../") || strings.HasPrefix(cleaned, "/") {
		return "", false
	}
	for _, seg := range strings.Split(cleaned, "/") {
		if seg == "" || seg == "." || seg == ".." || strings.HasPrefix(seg, ".") {
			return "", false
		}
	}
	return cleaned, true
}

func isGzipCompressible(rel string, size int64) bool {
	if size < 1024 || size > 64<<20 {
		return false
	}
	switch strings.ToLower(path.Ext(rel)) {
	case ".exe", ".dll", ".package", ".json", ".txt", ".ini", ".lua":
		return true
	}
	return false
}

func acceptsGzip(r *http.Request) bool {
	ae := r.Header.Get("Accept-Encoding")
	if ae == "" {
		return false
	}
	for _, part := range strings.Split(ae, ",") {
		tok, params, _ := strings.Cut(strings.TrimSpace(part), ";")
		if !strings.EqualFold(strings.TrimSpace(tok), "gzip") {
			continue
		}
		if q := strings.ToLower(strings.ReplaceAll(params, " ", "")); strings.Contains(q, "q=0") && !strings.Contains(q, "q=0.") {
			return false
		}
		return true
	}
	return false
}

func (s *Server) fileGzip(fullPath, key string, size, modNano int64) ([]byte, error) {
	s.gzMu.Lock()
	if c, ok := s.gzCache[key]; ok && c.size == size && c.modNano == modNano {
		s.gzMu.Unlock()
		return c.data, nil
	}
	s.gzMu.Unlock()

	f, err := os.Open(fullPath)
	if err != nil {
		return nil, err
	}
	defer f.Close()
	var buf bytes.Buffer
	gz, err := gzip.NewWriterLevel(&buf, gzip.DefaultCompression)
	if err != nil {
		return nil, err
	}
	if _, err := io.Copy(gz, f); err != nil {
		_ = gz.Close()
		return nil, err
	}
	if err := gz.Close(); err != nil {
		return nil, err
	}
	out := buf.Bytes()
	s.gzMu.Lock()
	if len(s.gzCache) >= 32 {
		s.gzCache = map[string]cachedGzip{}
	}
	s.gzCache[key] = cachedGzip{size: size, modNano: modNano, data: out}
	s.gzMu.Unlock()
	return out, nil
}

func (s *Server) handleFile(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet && r.Method != http.MethodHead {
		writeErr(w, http.StatusMethodNotAllowed, "method not allowed")
		return
	}
	if s.upAbs == "" {
		http.NotFound(w, r)
		return
	}
	relRaw := strings.TrimPrefix(r.URL.Path, "/files/")
	rel, ok := cleanRelSlash(relRaw)
	if !ok || strings.EqualFold(rel, retiredFile) || strings.EqualFold(rel, manifestFile) || strings.EqualFold(rel, manifestSigFile) {
		http.NotFound(w, r)
		return
	}
	lower := strings.ToLower(rel)
	if strings.HasSuffix(lower, ".tmp") || strings.HasSuffix(lower, ".bak") || strings.HasSuffix(lower, ".old") {
		http.NotFound(w, r)
		return
	}
	full := filepath.Join(s.upAbs, filepath.FromSlash(rel))
	relCheck, err := filepath.Rel(s.upAbs, full)
	if err != nil || relCheck == ".." || strings.HasPrefix(relCheck, ".."+string(filepath.Separator)) {
		http.NotFound(w, r)
		return
	}
	if old, ok := s.bridgeFile(r, rel); ok {
		full, rel = old, bridgeDir+"/"+rel
	}
	f, err := os.Open(full)
	if err != nil {
		http.NotFound(w, r)
		return
	}
	defer f.Close()
	st, err := f.Stat()
	if err != nil || !st.Mode().IsRegular() {
		http.NotFound(w, r)
		return
	}
	if r.Method == http.MethodGet && r.Header.Get("Range") == "" && acceptsGzip(r) && isGzipCompressible(rel, st.Size()) {
		if gz, gerr := s.fileGzip(full, rel, st.Size(), st.ModTime().UnixNano()); gerr == nil && len(gz) < int(st.Size()) {
			w.Header().Set("Content-Type", "application/octet-stream")
			w.Header().Set("Content-Encoding", "gzip")
			w.Header().Set("Vary", "Accept-Encoding")
			w.Header().Set("Content-Length", strconv.Itoa(len(gz)))
			w.WriteHeader(http.StatusOK)
			_, _ = w.Write(gz)
			return
		}
	}
	w.Header().Set("Content-Type", "application/octet-stream")
	http.ServeContent(w, r, filepath.Base(full), st.ModTime(), f)
}

// --- Tokens (HMAC-SHA256 bound to current password hash fingerprint) ---

type tokenClaims struct {
	UID  int64  `json:"u"`
	Name string `json:"n"`
	FP   string `json:"f"`
	Exp  int64  `json:"e"`
}

func hashFP(pwHash string) string {
	sum := sha256.Sum256([]byte(pwHash))
	return hex.EncodeToString(sum[:8])
}

func (s *Server) signToken(uid int64, name, pwHash string, now time.Time) (string, error) {
	payload, err := json.Marshal(tokenClaims{
		UID:  uid,
		Name: name,
		FP:   hashFP(pwHash),
		Exp:  now.Add(tokenTTL).Unix(),
	})
	if err != nil {
		return "", err
	}
	p64 := base64.RawURLEncoding.EncodeToString(payload)
	mac := hmac.New(sha256.New, s.key)
	mac.Write([]byte(p64))
	sig64 := base64.RawURLEncoding.EncodeToString(mac.Sum(nil))
	return p64 + "." + sig64, nil
}

func (s *Server) verifyBearer(r *http.Request) (store.Credentials, string, error) {
	auth := strings.TrimSpace(r.Header.Get("Authorization"))
	if !strings.HasPrefix(auth, "Bearer ") {
		return store.Credentials{}, "", errors.New("missing bearer token")
	}
	tok := strings.TrimSpace(strings.TrimPrefix(auth, "Bearer "))
	p64, sig64, ok := strings.Cut(tok, ".")
	if !ok || p64 == "" || sig64 == "" {
		return store.Credentials{}, "", errors.New("malformed token")
	}
	gotSig, err := base64.RawURLEncoding.DecodeString(sig64)
	if err != nil {
		return store.Credentials{}, "", errors.New("malformed token signature")
	}
	mac := hmac.New(sha256.New, s.key)
	mac.Write([]byte(p64))
	wantSig := mac.Sum(nil)
	if subtle.ConstantTimeCompare(gotSig, wantSig) != 1 {
		return store.Credentials{}, "", errors.New("invalid token signature")
	}
	raw, err := base64.RawURLEncoding.DecodeString(p64)
	if err != nil {
		return store.Credentials{}, "", errors.New("malformed token payload")
	}
	var c tokenClaims
	if err := json.Unmarshal(raw, &c); err != nil {
		return store.Credentials{}, "", errors.New("invalid token payload")
	}
	if time.Now().Unix() > c.Exp {
		return store.Credentials{}, "", errors.New("token expired")
	}
	cred, found, err := s.cfg.Store.Credentials(c.Name)
	if err != nil || !found || cred.UserID != c.UID {
		return store.Credentials{}, "", errors.New("account not found")
	}
	if cred.Status != store.StatusActive {
		return store.Credentials{}, "", errors.New("account not active")
	}
	if cred.Hash == "" || cred.Hash == store.LocalTrustHash || hashFP(cred.Hash) != c.FP {
		return store.Credentials{}, "", errors.New("session invalidated (password changed)")
	}
	return cred, c.Name, nil
}

// --- Account handlers ---

func (s *Server) handleRegister(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		writeErr(w, http.StatusMethodNotAllowed, "method not allowed")
		return
	}
	if !s.allowAuth(r) {
		writeErr(w, http.StatusTooManyRequests, "Too many requests. Please wait a minute and try again.")
		return
	}
	var req struct {
		Name     string `json:"name"`
		Password string `json:"password"`
	}
	if err := decodeBody(r, &req); err != nil {
		writeErr(w, http.StatusBadRequest, "Invalid request.")
		return
	}
	name := accounts.NormalizeName(req.Name)
	if c := accounts.CheckName(name); c != 0 {
		writeErr(w, http.StatusBadRequest, fmt.Sprintf("Username must be %d to %d characters using letters, digits, and . _ - @ only.", accounts.MinName, accounts.MaxName))
		return
	}
	if c := accounts.CheckPassword(req.Password); c != 0 {
		writeErr(w, http.StatusBadRequest, fmt.Sprintf("Password must be %d to %d characters.", accounts.MinPassword, accounts.MaxPassword))
		return
	}
	hash, err := accounts.Hash(req.Password)
	if err != nil {
		writeErr(w, http.StatusInternalServerError, "Failed to secure password.")
		return
	}
	now := time.Now()
	acct, err := s.cfg.Store.Create(store.NewAccount{Name: name, Hash: hash}, now)
	if errors.Is(err, store.ErrExists) {
		writeErr(w, http.StatusConflict, "That username is already taken.")
		return
	}
	if errors.Is(err, store.ErrPersonaTaken) {
		writeErr(w, http.StatusConflict, "That display name is already taken.")
		return
	}
	if err != nil {
		s.logf("rebornapi register %q failed: %v", name, err)
		writeErr(w, http.StatusInternalServerError, "Could not create account.")
		return
	}
	tok, err := s.signToken(acct.UserID, name, hash, now)
	if err != nil {
		writeErr(w, http.StatusInternalServerError, "Could not issue session token.")
		return
	}
	s.logf("rebornapi: account %d (%q) created via launcher from %s", acct.UserID, name, clientIP(r))
	writeJSON(w, http.StatusCreated, map[string]any{
		"ok":      true,
		"name":    acct.Email,
		"token":   tok,
		"created": true,
	})
}

func (s *Server) handleLogin(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		writeErr(w, http.StatusMethodNotAllowed, "method not allowed")
		return
	}
	if !s.allowAuth(r) {
		writeErr(w, http.StatusTooManyRequests, "Too many requests. Please wait a minute and try again.")
		return
	}
	var req struct {
		Name     string `json:"name"`
		Password string `json:"password"`
	}
	if err := decodeBody(r, &req); err != nil {
		writeErr(w, http.StatusBadRequest, "Invalid request.")
		return
	}
	name := accounts.NormalizeName(req.Name)
	cred, res := accounts.Authenticate(s.cfg.Store, name, req.Password)
	if res.Code != 0 {
		switch res.Code {
		case accounts.CodeBanned:
			writeErr(w, http.StatusForbidden, "This account is banned.")
		case accounts.CodeUserInactive:
			writeErr(w, http.StatusForbidden, "This account is disabled.")
		case accounts.CodeDeactivated:
			writeErr(w, http.StatusForbidden, "This account has been deleted.")
		default:
			writeErr(w, http.StatusUnauthorized, "Invalid username or password.")
		}
		return
	}
	tok, err := s.signToken(cred.UserID, name, cred.Hash, time.Now())
	if err != nil {
		writeErr(w, http.StatusInternalServerError, "Could not issue session token.")
		return
	}
	display := name
	if acct, ok := s.cfg.Store.Account(cred.UserID); ok && acct.Email != "" {
		display = acct.Email
	}
	s.logf("rebornapi: account %d (%q) logged in via launcher from %s", cred.UserID, name, clientIP(r))
	writeJSON(w, http.StatusOK, map[string]any{
		"ok":    true,
		"name":  display,
		"token": tok,
	})
}

func (s *Server) handleMe(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet {
		writeErr(w, http.StatusMethodNotAllowed, "method not allowed")
		return
	}
	cred, name, err := s.verifyBearer(r)
	if err != nil {
		writeErr(w, http.StatusUnauthorized, err.Error())
		return
	}
	display := name
	if acct, ok := s.cfg.Store.Account(cred.UserID); ok && acct.Email != "" {
		display = acct.Email
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"ok":   true,
		"name": display,
	})
}

// handleFriends answers the launcher's friends list: the friends of the player whose token it is, never anyone else's.
func (s *Server) handleFriends(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet {
		writeErr(w, http.StatusMethodNotAllowed, "method not allowed")
		return
	}
	cred, _, err := s.verifyBearer(r)
	if err != nil {
		writeErr(w, http.StatusUnauthorized, "Session expired. Please log in again.")
		return
	}
	if s.cfg.Friends == nil {
		writeErr(w, http.StatusNotFound, "no friends list here")
		return
	}
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.Header().Set("Cache-Control", "no-store")
	w.Write(s.cfg.Friends(cred.UserID))
}

func (s *Server) handleUsername(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		writeErr(w, http.StatusMethodNotAllowed, "method not allowed")
		return
	}
	if !s.allowAuth(r) {
		writeErr(w, http.StatusTooManyRequests, "Too many requests. Please wait a minute and try again.")
		return
	}
	cred, oldName, err := s.verifyBearer(r)
	if err != nil {
		writeErr(w, http.StatusUnauthorized, "Session expired. Please log in again.")
		return
	}
	var req struct {
		NewName string `json:"new_name"`
	}
	if err := decodeBody(r, &req); err != nil {
		writeErr(w, http.StatusBadRequest, "Invalid request.")
		return
	}
	newName := accounts.NormalizeName(req.NewName)
	if c := accounts.CheckName(newName); c != 0 {
		writeErr(w, http.StatusBadRequest, fmt.Sprintf("Username must be %d to %d characters using letters, digits, and . _ - @ only.", accounts.MinName, accounts.MaxName))
		return
	}
	updated, err := s.cfg.Store.RenameAccount(cred.UserID, newName)
	if errors.Is(err, store.ErrExists) {
		writeErr(w, http.StatusConflict, "That username is already taken.")
		return
	}
	if err != nil {
		s.logf("rebornapi rename account %d failed: %v", cred.UserID, err)
		writeErr(w, http.StatusInternalServerError, "Could not update username.")
		return
	}
	if s.cfg.EndSessions != nil {
		s.cfg.EndSessions(cred.UserID)
	}
	tok, err := s.signToken(cred.UserID, updated, cred.Hash, time.Now())
	if err != nil {
		writeErr(w, http.StatusInternalServerError, "Username updated, but could not issue new token.")
		return
	}
	s.logf("rebornapi: account %d renamed %q -> %q via launcher from %s", cred.UserID, oldName, updated, clientIP(r))
	writeJSON(w, http.StatusOK, map[string]any{
		"ok":    true,
		"name":  updated,
		"token": tok,
	})
}

func (s *Server) handlePassword(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		writeErr(w, http.StatusMethodNotAllowed, "method not allowed")
		return
	}
	if !s.allowAuth(r) {
		writeErr(w, http.StatusTooManyRequests, "Too many requests. Please wait a minute and try again.")
		return
	}
	var req struct {
		Name        string `json:"name"`
		OldPassword string `json:"old_password"`
		NewPassword string `json:"new_password"`
	}
	if err := decodeBody(r, &req); err != nil {
		writeErr(w, http.StatusBadRequest, "Invalid request.")
		return
	}
	var (
		cred store.Credentials
		name string
	)
	if strings.TrimSpace(r.Header.Get("Authorization")) != "" {
		var err error
		cred, name, err = s.verifyBearer(r)
		if err != nil {
			writeErr(w, http.StatusUnauthorized, "Session expired. Please log in again.")
			return
		}
	} else {
		name = accounts.NormalizeName(req.Name)
		var res accounts.Result
		cred, res = accounts.Authenticate(s.cfg.Store, name, req.OldPassword)
		if res.Code != 0 {
			writeErr(w, http.StatusUnauthorized, "Current username or password is incorrect.")
			return
		}
	}
	if c := accounts.CheckPassword(req.NewPassword); c != 0 {
		writeErr(w, http.StatusBadRequest, fmt.Sprintf("New password must be %d to %d characters.", accounts.MinPassword, accounts.MaxPassword))
		return
	}
	newHash, err := accounts.Hash(req.NewPassword)
	if err != nil {
		writeErr(w, http.StatusInternalServerError, "Failed to secure new password.")
		return
	}
	if err := s.cfg.Store.SetPassword(cred.UserID, newHash); err != nil {
		s.logf("rebornapi password update for account %d failed: %v", cred.UserID, err)
		writeErr(w, http.StatusInternalServerError, "Could not update password.")
		return
	}
	if s.cfg.EndSessions != nil {
		s.cfg.EndSessions(cred.UserID)
	}
	tok, err := s.signToken(cred.UserID, name, newHash, time.Now())
	if err != nil {
		writeErr(w, http.StatusInternalServerError, "Password updated, but could not issue new token.")
		return
	}
	display := name
	if acct, ok := s.cfg.Store.Account(cred.UserID); ok && acct.Email != "" {
		display = acct.Email
	}
	s.logf("rebornapi: account %d (%q) changed password via launcher from %s", cred.UserID, name, clientIP(r))
	writeJSON(w, http.StatusOK, map[string]any{
		"ok":    true,
		"name":  display,
		"token": tok,
	})
}

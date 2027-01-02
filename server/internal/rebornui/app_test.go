// Copyright (C) 2026 the Dawngate Reborn contributors.
// SPDX-License-Identifier: AGPL-3.0-only

package rebornui

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"
)

// TestMain also plays "Dawngate Reborn.exe": the tests copy this program under that name. It prints the lines of the
// real one (release v1.1.8).
func TestMain(m *testing.M) {
	if mode := os.Getenv("STANDIN"); mode != "" {
		standIn(mode)
		return
	}
	os.Exit(m.Run())
}

func standIn(mode string) {
	exe, _ := os.Executable()
	dir := filepath.Dir(exe)
	write := func(p, s string) {
		p = filepath.Join(dir, p)
		os.MkdirAll(filepath.Dir(p), 0o755)
		os.WriteFile(p, []byte(s), 0o644)
	}
	args := os.Args[1:]
	if len(args) > 0 && args[0] == CLIFlag {
		args = args[1:]
	}
	if len(args) > 0 && args[0] == "--allow-exe-update" {
		args = args[1:]
	}
	f, _ := os.OpenFile(filepath.Join(dir, "calls.txt"), os.O_APPEND|os.O_CREATE|os.O_WRONLY, 0o644)
	fmt.Fprintln(f, strings.Join(args, " "))
	f.Close()
	setup := len(args) > 0 && args[0] == "--setup-only"
	switch mode {
	case "error":
		fmt.Print("Checking the game copy\n\nThe disk is full.\nFree 3 GB and try again.\n")
		os.Exit(1)
	case "silent":
		os.Exit(3)
	case "slow":
		fmt.Print("  patch    updating BUILD.txt (1.0 KB) ...\n")
		time.Sleep(time.Minute)
	case "launcher":
		if err := os.WriteFile(filepath.Join(dir, launcherExe), []byte("new launcher"), 0o755); err != nil {
			fmt.Printf("\n%v\n", err)
			os.Exit(1)
		}
	}
	fmt.Print("Checking the game copy\r\n")
	fmt.Print("  patch    updating Dawngate-Data/client/x/zz_HudBar.snap (4.0 MB) ...\n  zz_HudBar.snap: 50% (2.0 MB / 4.0 MB)\r")
	write("Dawngate-Data/client/Dawngate/game/Dawngate.exe", "game")
	write("BUILD.txt", "release v1.1.8\n")
	if setup {
		return
	}
	fmt.Print("The game starts (game pid 4242; its log is x).\n")
	if mode == "game" {
		for !exists(filepath.Join(dir, "endgame")) {
			time.Sleep(10 * time.Millisecond)
		}
	}
	fmt.Print("The game exited (code 0).\n")
}

type testWin struct {
	mu    sync.Mutex
	shown int
	pid   int
}

func (w *testWin) show()             { w.mu.Lock(); w.shown++; w.mu.Unlock() }
func (w *testWin) gameStarted(p int) { w.mu.Lock(); w.pid = p; w.mu.Unlock() }

type testRun struct {
	system
	mu        sync.Mutex
	restarted string
	opened    []string
}

func (r *testRun) restart(exe string) error {
	r.mu.Lock()
	r.restarted = exe
	r.mu.Unlock()
	return nil
}
func (r *testRun) openPath(p string) error    { r.opened = append(r.opened, p); return nil }
func (r *testRun) terminal(_, _ string) error { return nil }

type bench struct {
	*App
	t   *testing.T
	win *testWin
	run *testRun
	mu  sync.Mutex
	man map[string]string // the update server's files
	off bool
}

func sha(s string) string { h := sha256.Sum256([]byte(s)); return hex.EncodeToString(h[:]) }

func setupBench(t *testing.T, mode string, installed bool) *bench {
	t.Setenv("STANDIN", mode)
	b := &bench{t: t, win: &testWin{}, man: map[string]string{"BUILD.txt": "release v1.1.8\n"}}
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		b.mu.Lock()
		defer b.mu.Unlock()
		if b.off || r.URL.Path != "/api/manifest" {
			http.NotFound(w, r)
			return
		}
		var m Manifest
		m.Version = "v1.1.8"
		files := []map[string]any{}
		for p, c := range b.man {
			files = append(files, map[string]any{"path": p, "size": len(c), "sha256": sha(c)})
		}
		json.NewEncoder(w).Encode(map[string]any{"version": "v1.1.8", "files": files})
	}))
	t.Cleanup(srv.Close)
	dir := t.TempDir()
	self, _ := os.Executable()
	if err := copyFile(self, filepath.Join(dir, gameExe)); err != nil {
		t.Fatal(err)
	}
	os.Chmod(filepath.Join(dir, gameExe), 0o755)
	b.put(dir, iniName, "reborn_api = "+srv.URL+"\n")
	if installed {
		b.put(dir, "BUILD.txt", "release v1.1.8\n")
		b.put(dir, "Dawngate-Data/client/Dawngate/game/Dawngate.exe", "game")
	}
	b.run = &testRun{system: system{self: filepath.Join(dir, launcherExe)}}
	b.App = newApp(dir, b.run, b.win, t.Logf)
	return b
}

func (b *bench) put(dir, p, s string) {
	p = filepath.Join(dir, filepath.FromSlash(p))
	os.MkdirAll(filepath.Dir(p), 0o755)
	if err := os.WriteFile(p, []byte(s), 0o644); err != nil {
		b.t.Fatal(err)
	}
}

func (b *bench) until(what string, f func(State) bool) State {
	b.t.Helper()
	for end := time.Now().Add(10 * time.Second); time.Now().Before(end); time.Sleep(3 * time.Millisecond) {
		if s := b.State(); f(s) {
			return s
		}
	}
	b.t.Fatalf("never: %s; state %+v", what, b.State())
	return State{}
}

func (b *bench) idle(phase string) State {
	b.t.Helper()
	return b.until(phase, func(s State) bool {
		b.App.mu.Lock()
		defer b.App.mu.Unlock()
		return s.Phase == phase && !b.busy
	})
}

func (b *bench) calls() string {
	c, _ := os.ReadFile(filepath.Join(b.dir, "calls.txt"))
	return string(c)
}

func (b *bench) ended() bool {
	select {
	case <-b.done:
		return true
	case <-time.After(5 * time.Second):
		return false
	}
}

func TestCurrentGameIsReadyWithoutRunningAnything(t *testing.T) {
	b := setupBench(t, "ok", true)
	b.Start()
	s := b.idle(phReady)
	if s.Error != "" || s.Version != "v1.1.8" || s.Server != "online" || b.calls() != "" {
		t.Fatalf("%+v, calls %q", s, b.calls())
	}
}

func TestReleaseVersionIgnoresLegacyBuildTxt(t *testing.T) {
	orig := version
	version = "v1.1.8"
	t.Cleanup(func() { version = orig })
	b := setupBench(t, "ok", true)
	b.put(b.dir, "BUILD.txt", "release  v0.23\n")
	b.put(b.dir, iniName, "update_check = off\n")
	b.App = newApp(b.dir, b.run, b.win, t.Logf)
	b.Start()
	s := b.idle(phReady)
	if s.Version != "v1.1.8" || s.Launcher != "v1.1.8" {
		t.Fatalf("expected v1.1.8 despite legacy BUILD.txt, got version=%q launcher=%q", s.Version, s.Launcher)
	}
}

func TestOutdatedGameUpdatesItself(t *testing.T) {
	b := setupBench(t, "ok", true)
	b.put(b.dir, "BUILD.txt", "release v1.1.7\n")
	b.Start()
	s := b.idle(phReady)
	if s.Error != "" || s.Version != "v1.1.8" || b.calls() != "--setup-only\n" {
		t.Fatalf("%+v, calls %q", s, b.calls())
	}
}

func TestInstall(t *testing.T) {
	b := setupBench(t, "ok", false)
	b.Start()
	b.idle(phInstall)
	if b.Play() == nil {
		t.Fatal("play before the install")
	}
	if err := b.Install(); err != nil {
		t.Fatal(err)
	}
	b.idle(phReady)
	if b.calls() != "--setup-only --game-source "+zipSource+"\n" {
		t.Fatalf("calls %q", b.calls())
	}
}

func TestInstallUsesTheZipThatIsHere(t *testing.T) {
	b := setupBench(t, "ok", false)
	b.put(b.dir, gameZip, "zip")
	b.Start()
	b.Install()
	b.idle(phReady)
	if b.calls() != "--setup-only\n" {
		t.Fatalf("calls %q", b.calls())
	}
}

func TestFailures(t *testing.T) {
	b := setupBench(t, "error", false)
	b.Start()
	b.Install()
	if s := b.idle(phInstall); s.Error != "The disk is full. Free 3 GB and try again." {
		t.Fatalf("%q", s.Error)
	}
	b = setupBench(t, "silent", true)
	b.Start()
	b.Play()
	if s := b.idle(phReady); !strings.Contains(s.Error, "code 3") {
		t.Fatalf("%q", s.Error)
	}
}

func TestServerAwayStillPlays(t *testing.T) {
	b := setupBench(t, "ok", true)
	b.off = true
	b.Start()
	if s := b.idle(phReady); s.Error == "" || s.Server != "offline" {
		t.Fatalf("%+v", s)
	}
	if err := b.Play(); err != nil {
		t.Fatal(err)
	}
	b.until("game", func(State) bool {
		b.win.mu.Lock()
		defer b.win.mu.Unlock()
		return b.win.shown == 1 && b.win.pid == 4242
	})
	b.idle(phReady)
}

func TestGameThenBack(t *testing.T) {
	b := setupBench(t, "game", true)
	b.Start()
	b.Play()
	b.until("in game", func(s State) bool { return s.Phase == phInGame })
	if b.Play() == nil || b.Repair() == nil {
		t.Fatal("a second start during the game")
	}
	b.put(b.dir, "endgame", "")
	b.idle(phReady)
	if b.win.shown != 1 || b.calls() != "\n" {
		t.Fatalf("shown %d, calls %q", b.win.shown, b.calls())
	}
}

func TestCloseDuringTheGameWaitsForItsEnd(t *testing.T) {
	b := setupBench(t, "game", true)
	b.Start()
	b.Play()
	b.until("in game", func(s State) bool { return s.Phase == phInGame })
	b.Close()
	select {
	case <-b.done:
		t.Fatal("ended while the game's connection runs through the program")
	case <-time.After(150 * time.Millisecond):
	}
	b.put(b.dir, "endgame", "")
	if !b.ended() || b.win.shown != 0 {
		t.Fatal("did not end after the game, or showed itself")
	}
}

func TestCloseWhileWorkingEndsTheProgram(t *testing.T) {
	b := setupBench(t, "slow", true)
	b.Start()
	b.Repair()
	b.until("a line", func(s State) bool { return s.Text == "Updating game files" })
	b.Close()
	if !b.ended() {
		t.Fatal("still working")
	}
}

func TestLauncherUpdate(t *testing.T) {
	b := setupBench(t, "launcher", true)
	origSHA, _ := fileSHA(filepath.Join(b.dir, launcherExe))
	b.man[launcherExe] = "new launcher"
	b.Start()
	if !b.ended() || b.run.restarted != filepath.Join(b.dir, launcherExe) {
		t.Fatalf("not restarted: %+v", b.State())
	}
	if h, _ := fileSHA(filepath.Join(b.dir, launcherExe)); h != sha("new launcher") {
		t.Fatal("the new launcher isn't in place")
	}
	if h, _ := fileSHA(filepath.Join(b.dir, launcherOld)); h != origSHA {
		t.Fatal("the running launcher was not kept aside")
	}
	next := newApp(b.dir, b.run, b.win, t.Logf)
	next.Start()
	if exists(filepath.Join(b.dir, launcherOld)) {
		t.Fatal("the old launcher stays")
	}
}

func TestLauncherUpdateFoundAtPlay(t *testing.T) {
	b := setupBench(t, "launcher", true)
	b.Start()
	b.idle(phReady)
	b.mu.Lock()
	b.man[launcherExe] = "new launcher"
	b.mu.Unlock()
	b.Play()
	if !b.ended() || b.run.restarted == "" || !exists(filepath.Join(b.dir, launcherOld)) {
		t.Fatalf("pid %d, restarted %q", b.win.pid, b.run.restarted)
	}
}

func TestMissingProgram(t *testing.T) {
	b := setupBench(t, "ok", true)
	os.Remove(filepath.Join(b.dir, gameExe))
	b.Start()
	b.idle(phMissing)
}

func TestServiceAddress(t *testing.T) {
	const https = "https://dawngatereborn.com/reborn-api"
	for in, want := range map[string]string{"": https, "nonsense": https, "http://72.60.164.124:42129": https, " http://72.60.164.124:42129/ ": https,
		https + "/": https, "https://test.example/api-2": "https://test.example/api-2", "http://127.0.0.1:42129": "http://127.0.0.1:42129"} {
		if c := newClient(in); c.base != want {
			t.Errorf("%q: %q, want %q", in, c.base, want)
		}
	}
	if b := newClient("http://127.0.0.1:42129").accountBase(); b != https { // accounts never over http
		t.Error(b)
	}
}

func TestNoPasswordOverHTTP(t *testing.T) {
	b := setupBench(t, "ok", true)
	if err := b.SignIn("a", "password1", false); err != errInsecure {
		t.Fatal(err)
	}
	old := apiURL
	apiURL = "http://127.0.0.1:1"
	defer func() { apiURL = old }()
	b.set(func(s *State) { s.Secure = true })
	if err := b.SignIn("a", "password1", false); err != errInsecure {
		t.Fatal(err)
	}
}

func TestTarget(t *testing.T) {
	for in, want := range map[string]string{"BUILD.txt": "/g/BUILD.txt", "Dawngate-Data/client/a.snap": "/d/client/a.snap", `Dawngate-Data\client\a.snap`: "/d/client/a.snap",
		"../x": "", "/x": "", "C:/x": "", "a/../../x": "", "Dawngate-Data/../../x": "", "": ""} {
		if got := filepath.ToSlash(target("/g", "/d", in)); got != want {
			t.Errorf("%q: %q, want %q", in, got, want)
		}
	}
}

func TestLines(t *testing.T) {
	for _, c := range []struct {
		in, text, detail string
		pct              int
	}{
		{"  patch    updating Dawngate-Data/x/zzz_ItemBalance.snap (12.0 KB) ...", "Updating item balance", "12.0 KB", -1},
		{"  update   downloading Dawngate Reborn.exe (v1.1.9, 24.9 MB) ...", "Updating to Patch 1.1.9", "24.9 MB", -1},
		{"  Dawngate Reborn.exe: 42% (10.4 MB / 24.9 MB, 3.1 MB/s)", "", "10.4 MB of 24.9 MB, 3.1 MB/s", 42},
		{"  download 625 MB of 1250 MB", "Downloading the game", "625.0 MB of 1.22 GB", 50},
		{"Checking the game copy", "Checking game files", "", -1},
	} {
		text, detail, pct, ok := readLine(c.in)
		if !ok || text != c.text || detail != c.detail || pct != c.pct {
			t.Errorf("%q: %q %q %d %v", c.in, text, detail, pct, ok)
		}
	}
	if _, _, _, ok := readLine("  proxy    127.0.0.1:10036"); ok {
		t.Error("a technical line is shown")
	}
}

func TestPageGuard(t *testing.T) {
	b := setupBench(t, "ok", true)
	p, err := servePage(b.App)
	if err != nil {
		t.Fatal(err)
	}
	b.set(func(s *State) { s.Phase = phReady })
	do := func(method, path, token string, h map[string]string) int {
		r, _ := http.NewRequest(method, "http://"+p.host+path, strings.NewReader("{}"))
		r.Header.Set("Content-Type", "application/json")
		r.Header.Set(tokenHeader, token)
		for k, v := range h {
			if k == "Host" {
				r.Host = v
			}
			r.Header.Set(k, v)
		}
		resp, err := http.DefaultClient.Do(r)
		if err != nil {
			t.Fatal(err)
		}
		resp.Body.Close()
		return resp.StatusCode
	}
	for _, c := range []struct {
		method, path, token string
		h                   map[string]string
		want                int
	}{
		{"GET", "/", "", nil, 200}, {"GET", "/launcher.js", "", nil, 200}, {"GET", "/../page.go", "", nil, 404},
		{"GET", "/api/state", p.token, nil, 200}, {"GET", "/api/state", "", nil, 403}, {"POST", "/api/play", "wrong", nil, 403},
		{"POST", "/api/open", p.token, map[string]string{"Origin": "https://evil.example"}, 403},
		{"POST", "/api/open", p.token, map[string]string{"Host": "evil.example"}, 403},
		{"POST", "/api/open", p.token, map[string]string{"Sec-Fetch-Site": "cross-site"}, 403},
		{"POST", "/api/open", p.token, map[string]string{"Content-Type": "text/plain"}, 405},
		{"GET", "/api/play", p.token, nil, 405}, {"POST", "/focus", "", nil, 200},
	} {
		if got := do(c.method, c.path, c.token, c.h); got != c.want {
			t.Errorf("%s %s %v: %d, want %d", c.method, c.path, c.h, got, c.want)
		}
	}
	for _, u := range []string{"http://dawngatereborn.com", "file:///c:/x.exe", `C:\x.exe`, "https://a@b.c", "javascript:alert(1)", "https://x.y/ --z"} {
		if openLink(b.run, u) == nil {
			t.Errorf("%s was opened", u)
		}
	}
	if openLink(b.run, "https://dawngatereborn.com/x") != nil || len(b.run.opened) != 1 {
		t.Error("a normal link was not opened")
	}
}

func TestFriends(t *testing.T) {
	b := setupBench(t, "ok", true)
	var asked []string
	h := http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		asked = append(asked, r.URL.Path+" "+r.Header.Get("Authorization"))
		if r.Header.Get("Authorization") != "Bearer tok" {
			w.WriteHeader(401)
			return
		}
		w.Write([]byte(`{"ok":true,"friends":[{"name":"Kestrel","state":"playing","kind":"PvP match","secs":90,"shaper":"Kensu","avatar":7,"avatarItem":"YearZero"}]}`))
	})
	plain, safe := httptest.NewServer(h), httptest.NewTLSServer(h)
	defer plain.Close()
	defer safe.Close()
	old := apiURL
	defer func() { apiURL = old }()
	b.net.http = safe.Client()
	apiURL = safe.URL
	b.refreshFriends(context.Background())
	if len(asked) != 0 {
		t.Fatal("asked without an account:", asked)
	}
	b.keepAccount(savedAccount{Account: "Decade", Token: "tok"})
	b.set(func(s *State) { s.Account = "Decade" })
	apiURL = plain.URL
	b.refreshFriends(context.Background())
	if len(asked) != 0 {
		t.Fatal("the token went out over http:", asked)
	}
	apiURL = safe.URL
	b.refreshFriends(context.Background())
	if f := b.State().Friends; f == nil || len(*f) != 1 || (*f)[0] != (Friend{"Kestrel", "playing", "PvP match", 90, "Kensu", Portrait{7, "YearZero"}}) {
		t.Fatalf("friends %+v", f)
	}
	b.keepAccount(savedAccount{Account: "Decade", Token: "old"})
	b.refreshFriends(context.Background())
	if b.State().Friends != nil {
		t.Fatal("a refused token keeps the list")
	}
}

func TestAccountLifecycleOverHTTPS(t *testing.T) {
	b := setupBench(t, "ok", true)
	curName := "TestUser"
	curTok := "tok1"
	srv := httptest.NewTLSServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch r.URL.Path {
		case "/api/health":
			json.NewEncoder(w).Encode(map[string]any{"ok": true, "name": "Dawngate Reborn"})
		case "/api/account/register":
			w.WriteHeader(http.StatusCreated)
			json.NewEncoder(w).Encode(map[string]any{"ok": true, "name": curName, "token": curTok, "created": true})
		case "/api/account/login":
			json.NewEncoder(w).Encode(map[string]any{"ok": true, "name": curName, "token": curTok})
		case "/api/account/me":
			if r.Header.Get("Authorization") != "Bearer "+curTok {
				w.WriteHeader(http.StatusUnauthorized)
				return
			}
			json.NewEncoder(w).Encode(map[string]any{"ok": true, "name": curName})
		case "/api/account/username":
			if r.Header.Get("Authorization") != "Bearer "+curTok {
				w.WriteHeader(http.StatusUnauthorized)
				return
			}
			var q map[string]string
			json.NewDecoder(r.Body).Decode(&q)
			curName = q["new_name"]
			curTok = "tok2"
			json.NewEncoder(w).Encode(map[string]any{"ok": true, "name": curName, "token": curTok})
		case "/api/account/password":
			if r.Header.Get("Authorization") != "Bearer "+curTok {
				w.WriteHeader(http.StatusUnauthorized)
				return
			}
			curTok = "tok3"
			json.NewEncoder(w).Encode(map[string]any{"ok": true, "name": curName, "token": curTok})
		default:
			http.NotFound(w, r)
		}
	}))
	defer srv.Close()
	old := apiURL
	apiURL = srv.URL
	defer func() { apiURL = old }()
	b.net.http = srv.Client()
	b.set(func(s *State) { s.Secure = b.net.secure(context.Background()) })
	if !b.State().Secure {
		t.Fatal("expected Secure=true")
	}
	if err := b.SignIn("TestUser", "Password123", true); err != nil {
		t.Fatalf("register failed: %v", err)
	}
	if b.State().Account != "TestUser" || b.savedAccount().Token != "tok1" {
		t.Fatalf("after register: %+v %+v", b.State().Account, b.savedAccount())
	}
	renamed, err := b.Rename("RenamedUser")
	if err != nil || renamed != "RenamedUser" || b.savedAccount().Token != "tok2" {
		t.Fatalf("rename failed: %q %v %+v", renamed, err, b.savedAccount())
	}
	if err := b.ChangePassword("NewPassword456"); err != nil || b.savedAccount().Token != "tok3" {
		t.Fatalf("password change failed: %v %+v", err, b.savedAccount())
	}
	curName = "SyncedFromOtherPC"
	b.verifySavedAccount(context.Background())
	if b.State().Account != "SyncedFromOtherPC" {
		t.Fatalf("verifySavedAccount did not sync name: %q", b.State().Account)
	}
	curTok = "revoked"
	b.verifySavedAccount(context.Background())
	if b.State().Account != "" || b.savedAccount().Token != "" {
		t.Fatalf("verifySavedAccount did not clear revoked token: %q %+v", b.State().Account, b.savedAccount())
	}
}

// Discord's Join goes to the window while the game doesn't run, and to the game while it does.
func TestListensForJoinOutsideTheGame(t *testing.T) {
	b := setupBench(t, "game", true)
	var on, off atomic.Int32
	b.listen = func() func() { on.Add(1); return func() { off.Add(1) } }
	b.listenForJoin(true)
	b.listenForJoin(true)
	b.Start()
	b.idle(phReady)
	if on.Load() != 1 || off.Load() != 0 {
		t.Fatalf("before: %d on, %d off", on.Load(), off.Load())
	}
	b.Play()
	b.until("stopped listening", func(s State) bool { return s.Phase == phInGame && off.Load() == 1 })
	b.put(b.dir, "endgame", "")
	b.until("listening again", func(State) bool { return on.Load() == 2 })
	b.idle(phReady)
	b.listenForJoin(false)
	if off.Load() != 2 {
		t.Errorf("after: %d off", off.Load())
	}
}

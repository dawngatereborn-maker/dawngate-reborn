// Copyright (C) 2026 the Dawngate Reborn contributors.
// SPDX-License-Identifier: AGPL-3.0-only

package rebornui

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"sync"
	"time"

	"dawngate/server/internal/accounts"
	"dawngate/server/internal/launcher"
)

// The launcher is a screen for "Dawngate Reborn.exe", the program that already sets up, patches and starts the game.
// It runs that program without its terminal and shows what it prints. It never downloads or replaces a game file
// itself, so a release needs nothing new from the server.

const (
	gameExe     = "Dawngate Reborn.exe"
	launcherExe = "Dawngate Reborn.exe"
	launcherOld = "Dawngate Reborn.old.exe"
	iniName     = "Dawngate Reborn.ini"
	gameZip     = "Dawngate.zip"
	zipSize     = 1310588859
	zipSource   = "https://archive.org/download/Dawngate/Dawngate.zip"
)

// Phases of the launcher.
const (
	phChecking = "checking" // looking for a new version
	phInstall  = "install"  // the game isn't on this PC yet
	phWorking  = "working"  // installing, updating or repairing
	phReady    = "ready"
	phStarting = "starting"
	phInGame   = "ingame"
	phMissing  = "missing" // Dawngate Reborn.exe isn't beside the launcher
)

type State struct {
	Phase    string     `json:"phase"`
	Text     string     `json:"text"`
	Detail   string     `json:"detail"`
	Pct      int        `json:"pct"` // -1: no measure
	Error    string     `json:"error"`
	Version  string     `json:"version"` // the game's
	Launcher string     `json:"launcher"`
	Server   string     `json:"server"` // unknown, online, offline
	Pending  int        `json:"pending"`
	Account  string     `json:"account"`
	Secure   bool       `json:"secure"` // the account service answers over https
	Live     *Live      `json:"live"`
	Patches  []Patch    `json:"patches"`
	Comm     *Community `json:"community"`
	Portrait            // the player's own
	Friends  *[]Friend  `json:"friends"` // nil: not signed in, or the server has no friends list
}

type App struct {
	dir  string // the folder with Dawngate Reborn.exe
	conf map[string]string
	run  runner
	win  window
	logf func(string, ...any)

	mu   sync.Mutex
	st   State
	busy bool
	proc process
	quit bool // the player asked to close while the program works
	self bool // the update list has another launcher than this one
	away bool // this program runs from its .old name
	done chan struct{}
	once sync.Once

	net *client

	listen     func() func() // starts taking Discord's Join (launcher.ListenForJoin); nil: never
	joinMu     sync.Mutex
	stopListen func()
}

// listenForJoin takes a friend's Join from Discord while the game doesn't run; the game's own connection to Discord
// does it then.
func (a *App) listenForJoin(on bool) {
	a.joinMu.Lock()
	defer a.joinMu.Unlock()
	switch {
	case on && a.listen != nil && a.stopListen == nil:
		a.stopListen = a.listen()
	case !on && a.stopListen != nil:
		a.stopListen()
		a.stopListen = nil
	}
}

func newApp(dir string, run runner, win window, logf func(string, ...any)) *App {
	a := &App{dir: dir, run: run, win: win, logf: logf, done: make(chan struct{}), conf: readIni(filepath.Join(dir, iniName))}
	a.st = State{Phase: phChecking, Text: "Checking for updates", Pct: -1, Launcher: version, Server: "unknown"}
	a.net = newClient(a.conf["reborn_api"])
	return a
}

func (a *App) State() State {
	a.mu.Lock()
	defer a.mu.Unlock()
	return a.st
}

func (a *App) set(f func(*State)) {
	a.mu.Lock()
	f(&a.st)
	a.mu.Unlock()
}

func (a *App) dataDir() string {
	d := a.conf["folder"]
	if d == "" {
		d = "Dawngate-Data"
	}
	if !filepath.IsAbs(d) {
		d = filepath.Join(a.dir, d)
	}
	return d
}

func exists(p string) bool { _, err := os.Stat(p); return err == nil }

// installed: the player's copy of the game is there.
func (a *App) installed() bool {
	return exists(filepath.Join(a.dataDir(), "client", "Dawngate", "game", "Dawngate.exe"))
}

func (a *App) currentVersion() string {
	if version != "" && version != "1.0.0" && version != "dev" {
		return version
	}
	if ver := buildVersion(a.dir); ver != "" {
		return ver
	}
	return version
}

// Start is the launcher's first look: is the game here, is it current. An out-of-date game is updated at once.
func (a *App) Start() {
	a.mu.Lock()
	if a.busy {
		a.mu.Unlock()
		return
	}
	a.busy = true
	a.st.Error = ""
	a.mu.Unlock()
	a.set(func(s *State) { s.Phase, s.Text, s.Detail, s.Pct = phChecking, "Checking for updates", "", -1 })
	a.sweep()
	if !exists(filepath.Join(a.dir, gameExe)) {
		a.finish(phMissing, "")
		return
	}
	ver := a.currentVersion()
	a.set(func(s *State) { s.Account = a.savedAccount().Account; s.Version = ver })
	if !a.installed() {
		a.finish(phInstall, "")
		return
	}
	if a.updateCheckOff() {
		a.logf("update check disabled in %s; skipping remote manifest check", iniName)
		a.finish(phReady, "")
		return
	}
	ctx, cancel := context.WithTimeout(context.Background(), 12*time.Second)
	m, err := a.net.manifest(ctx)
	cancel()
	if err != nil {
		a.logf("update check: %v", err)
		a.set(func(s *State) { s.Server = "offline" })
		a.finish(phReady, "The update server did not answer. You can still try to play.")
		return
	}
	n, size := outdated(a.dir, a.dataDir(), m)
	a.setSelf(newLauncher(a.dir, m))
	a.logf("update check: version %s, %d file(s) to change (%d bytes)", m.Version, n, size)
	a.set(func(s *State) { s.Server, s.Pending = "online", n })
	if n == 0 {
		a.finish(phReady, "")
		return
	}
	a.work("Updating", []string{"--setup-only"})
}

// finish ends a step: the next phase, and why it failed ("": it didn't).
func (a *App) finish(phase, problem string) {
	a.mu.Lock()
	a.busy, a.proc = false, nil
	a.st.Phase, a.st.Error, a.st.Text, a.st.Detail, a.st.Pct = phase, problem, "", "", -1
	quit := a.quit
	a.mu.Unlock()
	if quit {
		a.end()
	}
}

var errBusy = errors.New("The launcher is busy. Wait for it to finish.")

func (a *App) claim(want ...string) error {
	a.mu.Lock()
	defer a.mu.Unlock()
	if a.busy {
		return errBusy
	}
	for _, w := range want {
		if a.st.Phase == w {
			a.busy, a.st.Error = true, ""
			return nil
		}
	}
	return errors.New("That is not possible right now.")
}

// Install makes the player's copy: the program downloads Dawngate.zip from the public archive (unless it is here
// already), checks it, and builds and patches the copy.
func (a *App) Install() error {
	if err := a.claim(phInstall); err != nil {
		return err
	}
	args := []string{"--setup-only"}
	if !exists(filepath.Join(a.dir, gameZip)) {
		args = append(args, "--game-source", zipSource)
	}
	go a.work("Installing", args)
	return nil
}

// Repair checks every file again and fetches the ones that differ.
func (a *App) Repair() error {
	if err := a.claim(phReady); err != nil {
		return err
	}
	go a.work("Checking files", []string{"--setup-only"})
	return nil
}

func (a *App) updateCheckOff() bool {
	v := strings.ToLower(strings.TrimSpace(a.conf["update_check"]))
	return v == "off" || v == "false" || v == "no" || v == "0"
}

// work runs the program for an install, an update or a repair.
func (a *App) work(title string, args []string) {
	a.set(func(s *State) { s.Phase, s.Text, s.Detail, s.Pct = phWorking, title, "", -1 })
	a.lookSelf()
	self := a.stepAside()
	stop := make(chan struct{})
	if len(args) > 1 {
		go a.watchZip(stop)
	}
	runArgs := args
	if self != "" {
		runArgs = append([]string{"--allow-exe-update"}, args...)
	}
	code, tail, err := a.programFrom(self, runArgs, nil)
	close(stop)
	newer := a.stepBack(self)
	if err != nil {
		a.failed(err.Error())
		return
	}
	if code != 0 {
		a.failed(problemOf(tail, code))
		return
	}
	a.set(func(s *State) { s.Pending = 0; s.Version = a.currentVersion() })
	if newer && a.restart() {
		return
	}
	a.finish(phReady, "")
}

// restart hands over to the launcher an update brought.
func (a *App) restart() bool {
	a.logf("the launcher itself was updated: starting the new one")
	if err := a.run.restart(filepath.Join(a.dir, launcherExe)); err != nil {
		a.logf("it did not start: %v", err)
		return false
	}
	a.end()
	return true
}

func (a *App) failed(why string) {
	ph := phReady
	if !a.installed() {
		ph = phInstall
	}
	a.finish(ph, why)
}

// Play starts the game: the program checks once more, opens its connection to the server and starts the client. It
// has to stay until the game ends, because the game's connection runs through it.
func (a *App) Play() error {
	if err := a.claim(phReady); err != nil {
		return err
	}
	go func() {
		a.set(func(s *State) { s.Phase, s.Text, s.Detail, s.Pct = phStarting, "Starting Dawngate", "", -1 })
		a.lookSelf()
		self := a.stepAside()
		if self != "" {
			// A newer Dawngate Reborn.exe is available: update cleanly and restart before launching the game.
			code, tail, err := a.programFrom(self, []string{"--allow-exe-update", "--setup-only"}, nil)
			newer := a.stepBack(self)
			if err != nil {
				a.failed(err.Error())
				return
			}
			if code != 0 {
				a.failed(problemOf(tail, code))
				return
			}
			if newer && a.restart() {
				return
			}
		}
		started := false
		code, tail, err := a.programFrom("", nil, func(pid int) {
			started = true
			a.set(func(s *State) { s.Phase, s.Text, s.Detail, s.Pct = phInGame, "Dawngate is running", "", -1 })
			a.win.gameStarted(pid)
			a.listenForJoin(false)
		})
		if started {
			a.listenForJoin(true)
		}
		switch {
		case err != nil:
			a.failed(err.Error())
		case code != 0 && !started:
			a.failed(problemOf(tail, code))
		default:
			a.mu.Lock()
			quit := a.quit
			a.mu.Unlock()
			a.finish(phReady, "")
			if !quit {
				a.win.show()
				a.Start() // a new version may have come out during the game
			}
		}
	}()
	return nil
}

// programFrom runs Dawngate Reborn.exe (or steppedAside when replacing the running exe) without a console window.
func (a *App) programFrom(steppedAside string, args []string, onGame func(pid int)) (int, []string, error) {
	runExe := filepath.Join(a.dir, gameExe)
	if steppedAside != "" {
		runExe = steppedAside
	}
	cliArgs := append([]string{CLIFlag}, args...)
	a.logf("running %s %s", filepath.Base(runExe), strings.Join(cliArgs, " "))
	p, err := a.run.start(runExe, a.dir, cliArgs)
	if err != nil {
		return 0, nil, fmt.Errorf("%s did not start: %v", gameExe, err)
	}
	a.mu.Lock()
	a.proc = p
	a.mu.Unlock()
	var tail []string
	eachLine(p.output(), func(line string, whole bool) {
		if whole {
			a.logf("| %s", line)
			tail = append(tail, line)
			if len(tail) > 40 {
				tail = tail[1:]
			}
		}
		if pid, ok := gameStarted(line); ok {
			if onGame != nil {
				onGame(pid)
			}
			return
		}
		if text, detail, pct, ok := readLine(line); ok {
			a.set(func(s *State) {
				if s.Phase == phInGame {
					return
				}
				if text != "" {
					s.Text = text
				}
				s.Detail, s.Pct = detail, pct
			})
		}
	})
	code := p.wait()
	a.logf("%s ended with code %d", gameExe, code)
	return code, tail, nil
}

// watchZip measures the big download by its file, finer than the program's own lines.
func (a *App) watchZip(stop chan struct{}) {
	part := filepath.Join(a.dir, gameZip+".part")
	var last int64
	at := time.Now()
	speed := 0.0
	for {
		select {
		case <-stop:
			return
		case <-time.After(500 * time.Millisecond):
		}
		fi, err := os.Stat(part)
		if err != nil {
			continue
		}
		n, now := fi.Size(), time.Now()
		if last > 0 && n > last {
			v := float64(n-last) / now.Sub(at).Seconds()
			if speed == 0 {
				speed = v
			} else {
				speed = speed*.8 + v*.2
			}
		}
		last, at = n, now
		if n >= zipSize {
			continue
		}
		d := fmt.Sprintf("%s of %s", size(n), size(zipSize))
		if speed > 1<<10 {
			d += fmt.Sprintf(", %.1f MB/s, %s left", speed/(1<<20), left(float64(zipSize-n)/speed))
		}
		a.set(func(s *State) { s.Text, s.Detail, s.Pct = "Downloading the game", d, int(n*100/zipSize) })
	}
}

func size(n int64) string {
	if n >= 1<<30 {
		return fmt.Sprintf("%.2f GB", float64(n)/(1<<30))
	}
	return fmt.Sprintf("%.1f MB", float64(n)/(1<<20))
}

func left(sec float64) string {
	switch {
	case sec < 60:
		return "under a minute"
	case sec < 3600:
		return strconv.Itoa(int(sec/60)+1) + " min"
	}
	return fmt.Sprintf("%d h %d min", int(sec/3600), int(sec/60)%60)
}

// sweep removes what an update of the launcher left. The launcher before may still be closing.
func (a *App) sweep() {
	old := filepath.Join(a.dir, launcherOld)
	for i := 0; i < 20 && !a.away && exists(old); i++ {
		if os.Remove(old) == nil {
			return
		}
		time.Sleep(150 * time.Millisecond)
	}
}

func (a *App) setSelf(v bool) { a.mu.Lock(); a.self = v; a.mu.Unlock() }

// lookSelf asks again whether the update list has another launcher: this one may have been open for hours.
func (a *App) lookSelf() {
	if a.updateCheckOff() {
		a.setSelf(false)
		return
	}
	ctx, cancel := context.WithTimeout(context.Background(), 4*time.Second)
	defer cancel()
	if m, err := a.net.manifest(ctx); err == nil {
		a.setSelf(newLauncher(a.dir, m))
	}
}

// stepAside makes room for a new launcher. A running program can't be overwritten but can be renamed, and the update
// treats the launcher as one of its files, so without this an update of the launcher would stop the whole update.
// It returns the name this program moved to ("": it didn't have to).
func (a *App) stepAside() string {
	exe := filepath.Join(a.dir, launcherExe)
	a.mu.Lock()
	self := a.self
	a.mu.Unlock()
	if !self || !a.run.isSelf(exe) {
		return ""
	}
	old := filepath.Join(a.dir, launcherOld)
	if a.away {
		return old
	}
	os.Remove(old)
	if err := os.Rename(exe, old); err != nil {
		a.logf("the launcher can't step aside: %v", err)
		return ""
	}
	if err := copyFile(old, exe); err != nil { // a file of the same content, which nothing runs from
		a.logf("the launcher's copy: %v", err)
		os.Remove(exe)
		os.Rename(old, exe)
		return ""
	}
	a.away = true
	return old
}

// stepBack says whether the update brought another launcher. If the file is gone it is put back.
func (a *App) stepBack(old string) bool {
	if old == "" {
		return false
	}
	exe := filepath.Join(a.dir, launcherExe)
	if !exists(exe) {
		copyFile(old, exe)
		return false
	}
	x, err1 := fileSHA(exe)
	y, err2 := fileSHA(old)
	return err1 == nil && err2 == nil && x != y
}

// Close is the window's close. While the game runs the launcher stays behind it without a window; while the program
// works it is ended (an interrupted download continues the next time).
func (a *App) Close() {
	a.mu.Lock()
	ph, p, busy := a.st.Phase, a.proc, a.busy
	a.quit = true
	a.mu.Unlock()
	switch {
	case ph == phInGame:
		a.logf("window closed; staying until the game ends")
	case busy && p != nil:
		a.logf("closed while working: ending %s", gameExe)
		p.kill()
	default:
		a.end()
	}
}

func (a *App) end() { a.once.Do(func() { close(a.done) }) }

// savedAccount is the account the program keeps for its own start.
type savedAccount struct {
	Account string `json:"account"`
	Token   string `json:"token"`
}

const accountName = "Dawngate Reborn Account.json"

var legacyAccountNames = []string{"Dawngate Reborn-account.json", "DawngateReborn-account.json"}

func (a *App) savedAccount() (s savedAccount) {
	p := filepath.Join(a.dir, accountName)
	if !exists(p) {
		for _, leg := range legacyAccountNames {
			lp := filepath.Join(a.dir, leg)
			if exists(lp) {
				_ = os.Rename(lp, p)
				break
			}
		}
	}
	b, err := os.ReadFile(p)
	if err == nil {
		json.Unmarshal(b, &s)
	}
	return s
}

func (a *App) keepAccount(s savedAccount) error {
	b, _ := json.MarshalIndent(s, "", "  ")
	p := filepath.Join(a.dir, accountName)
	if err := os.WriteFile(p+".tmp", append(b, '\n'), 0o600); err != nil {
		return err
	}
	return os.Rename(p+".tmp", p)
}

var errInsecure = errors.New("Accounts can't be managed here yet: the server has no secure address for them.")

// SignIn signs in or (create) makes an account. It only ever talks to the https address.
func (a *App) SignIn(name, password string, create bool) error {
	if !a.State().Secure {
		return errInsecure
	}
	name = strings.TrimSpace(name)
	if create {
		norm := accounts.NormalizeName(name)
		if accounts.CheckName(norm) != 0 {
			return fmt.Errorf("Username must be %d to %d characters using letters, digits, and . _ - @ only.", accounts.MinName, accounts.MaxName)
		}
		if accounts.CheckPassword(password) != 0 {
			return fmt.Errorf("Password must be %d to %d characters.", accounts.MinPassword, accounts.MaxPassword)
		}
	}
	call := "/api/account/login"
	if create {
		call = "/api/account/register"
	}
	r, err := a.net.account(call, "", map[string]string{"name": name, "password": password})
	if err != nil {
		return err
	}
	if old := a.savedAccount().Account; !strings.EqualFold(old, r.Name) {
		a.forgetPassword()
	}
	if err := a.keepAccount(savedAccount{r.Name, r.Token}); err != nil {
		return err
	}
	a.set(func(s *State) { s.Account, s.Friends, s.Portrait = r.Name, nil, Portrait{} })
	go a.refreshFriends(context.Background())
	return nil
}

// Rename changes the signed-in account's username over https, matching the CLI account options.
func (a *App) Rename(newName string) (string, error) {
	if !a.State().Secure {
		return "", errInsecure
	}
	acc := a.savedAccount()
	if acc.Token == "" {
		return "", errors.New("Sign in first.")
	}
	norm := accounts.NormalizeName(strings.TrimSpace(newName))
	if accounts.CheckName(norm) != 0 {
		return "", fmt.Errorf("Username must be %d to %d characters using letters, digits, and . _ - @ only.", accounts.MinName, accounts.MaxName)
	}
	r, err := a.net.account("/api/account/username", acc.Token, map[string]string{"new_name": norm})
	if err != nil {
		return "", err
	}
	name := r.Name
	if name == "" {
		name = norm
	}
	if err := a.keepAccount(savedAccount{name, r.Token}); err != nil {
		return "", err
	}
	launcher.UpdateRememberedAccount(a.dataDir(), name)
	a.set(func(s *State) { s.Account = name })
	return name, nil
}

// ChangePassword updates the signed-in account's password over https, matching the CLI account options.
func (a *App) ChangePassword(newPassword string) error {
	if !a.State().Secure {
		return errInsecure
	}
	acc := a.savedAccount()
	if acc.Token == "" {
		return errors.New("Sign in first.")
	}
	if accounts.CheckPassword(newPassword) != 0 {
		return fmt.Errorf("Password must be %d to %d characters.", accounts.MinPassword, accounts.MaxPassword)
	}
	r, err := a.net.account("/api/account/password", acc.Token, map[string]string{"new_password": newPassword})
	if err != nil {
		return err
	}
	name := r.Name
	if name == "" {
		name = acc.Account
	}
	if err := a.keepAccount(savedAccount{name, r.Token}); err != nil {
		return err
	}
	launcher.UpdateRememberedPassword(a.dataDir(), name, newPassword)
	a.set(func(s *State) { s.Account = name })
	return nil
}

// forgetPassword removes the password the game's login screen remembered for another account.
func (a *App) forgetPassword() { os.Remove(filepath.Join(a.dataDir(), "remember_pw.dat")) }

func (a *App) SignOut() error {
	for _, leg := range legacyAccountNames {
		_ = os.Remove(filepath.Join(a.dir, leg))
	}
	if err := os.Remove(filepath.Join(a.dir, accountName)); err != nil && !os.IsNotExist(err) {
		return err
	}
	a.forgetPassword()
	a.set(func(s *State) { s.Account, s.Friends, s.Portrait = "", nil, Portrait{} })
	return nil
}

// Classic opens the program in its own terminal, where an account can be made as before.
func (a *App) Classic() error {
	if err := a.claim(phReady); err != nil {
		return err
	}
	defer a.finish(phReady, "")
	return a.run.terminal(filepath.Join(a.dir, gameExe), a.dir)
}

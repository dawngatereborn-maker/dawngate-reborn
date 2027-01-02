// Copyright (C) 2026 the Dawngate Reborn contributors.
// SPDX-License-Identifier: AGPL-3.0-only

// Dawngate Reborn Launcher: the window that installs, updates and starts Dawngate Reborn. An unofficial fan project,
// not affiliated with or endorsed by Electronic Arts.
package rebornui

import (
	_ "embed"
	"fmt"
	"os"
	"path/filepath"
	"sync"
	"time"

	"dawngate/server/internal/launcher"
	"dawngate/server/internal/rebornui/appwin"
)

const (
	// WindowChildFlag runs the embedded WebView2 window process.
	WindowChildFlag = appwin.ChildFlag
	// CLIFlag runs the underlying Start-Client setup/tunnel/game runner without opening the GUI window.
	CLIFlag = "--reborn-cli"
)

var version = "1.0.0"

//go:embed assets/splash.png
var splashPNG []byte

// RunWindowChild runs the WebView2 window helper child process.
func RunWindowChild() int {
	return appwin.Main(os.Stdin, os.Stdout, splashPNG)
}

// runner is what the launcher asks of the system (the tests' fake).
type runner interface {
	start(exe, dir string, args []string) (process, error)
	terminal(exe, dir string) error
	restart(exe string) error
	openPath(pathOrURL string) error
	isSelf(exe string) bool
}

type process interface {
	output() reader
	wait() int
	kill()
}

type reader interface{ Read([]byte) (int, error) }

// window is the launcher's window.
type window interface {
	show()
	gameStarted(pid int)
}

func logDir(dir string) string { return filepath.Join(dir, "Dawngate-Data", "logs") }

// openLog begins a new launcher.log, keeping the one before.
func openLog(dir string) func(string, ...any) {
	d := logDir(dir)
	os.MkdirAll(d, 0o755)
	p := filepath.Join(d, "launcher.log")
	if os.Getenv(envRestarted) == "" { // after its own update the launcher goes on in the same log
		os.Rename(p, filepath.Join(d, "launcher.previous.log"))
	}
	f, err := os.OpenFile(p, os.O_CREATE|os.O_WRONLY|os.O_APPEND, 0o644)
	if err != nil {
		return func(string, ...any) {}
	}
	var mu sync.Mutex
	return func(format string, a ...any) {
		mu.Lock()
		defer mu.Unlock()
		fmt.Fprintf(f, "%s  %s\r\n", time.Now().Format("15:04:05.000"), fmt.Sprintf(format, a...))
	}
}

// Run opens the Dawngate Reborn GUI launcher inside Dawngate Reborn.exe.
func Run(ver string) {
	if ver != "" {
		version = ver
	}
	exe, err := os.Executable()
	if err != nil {
		return
	}
	if os.Getenv(envRestarted) == "" && focusRunning() {
		return
	}
	dir := filepath.Dir(exe)
	logf := openLog(dir)
	logf("Dawngate Reborn %s in %s", version, dir)
	win := &shell{logf: logf}
	app := newApp(dir, system{self: exe}, win, logf)
	p, err := servePage(app)
	if err != nil {
		fatal("The launcher's page can't be served on this PC: " + err.Error())
		return
	}
	win.open(p, app, filepath.Join(app.dataDir(), "launcher", "webview"))
	app.listen = func() func() { return launcher.ListenForJoin(dir, logf, win.show) }
	app.listenForJoin(true)
	go app.feeds()
	go app.Start()
	<-app.done
	app.listenForJoin(false)
	win.close()
	logf("closed")
}

const envRestarted = "DAWNGATE_LAUNCHER_RESTARTED"

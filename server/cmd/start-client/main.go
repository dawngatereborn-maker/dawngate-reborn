package main

import (
	"os"
	"path/filepath"
	"slices"
	"time"

	"dawngate/server/internal/launcher"
	"dawngate/server/internal/mapctool"
	"dawngate/server/internal/rebornui"
	"dawngate/server/internal/version"
)

func main() {
	args := os.Args[1:]
	if len(args) > 0 && args[0] == rebornui.WindowChildFlag {
		os.Exit(rebornui.RunWindowChild())
	}
	if len(args) > 0 && args[0] == rebornui.CLIFlag {
		rest := args[1:]
		if len(rest) > 0 && rest[0] == "--allow-exe-update" {
			_ = os.Setenv("DAWNGATE_ALLOW_EXE_UPDATE", "1")
			rest = rest[1:]
		}
		_ = os.Setenv("DAWNGATE_GUI_CHILD", "1")
		os.Exit(launcher.RunClient(rest, launcher.StdIO(slices.Contains(rest, "--non-interactive") ||
			slices.Contains(rest, "-non-interactive"))))
	}
	if len(args) > 0 && launcher.IsJoinLink(args[0]) { // the Join button's page; nothing after the link is read
		if exe, err := os.Executable(); err == nil {
			_ = launcher.LeaveJoinLink(filepath.Dir(exe), args[0], time.Now())
		}
		if !launcher.ClientRunning() { // a running game takes it by itself
			openLauncher()
		}
		return
	}
	if os.Getenv("DAWNGATE_CLASSIC") != "" {
		ensureClassicConsole()
		os.Exit(launcher.RunClient(args, launcher.StdIO(false)))
	}
	if len(args) > 0 {
		attachParentConsoleIfNeeded()
		if args[0] == "--mapc" || args[0] == "-mapc" {
			os.Exit(mapctool.Run(args[1:], os.Stdout, os.Stderr))
		}
		os.Exit(launcher.RunClient(args, launcher.StdIO(slices.Contains(args, "--non-interactive") ||
			slices.Contains(args, "-non-interactive"))))
	}
	// Normal double-click with no arguments: open the integrated Dawngate Reborn GUI launcher.
	openLauncher()
}

func openLauncher() {
	if exe, err := os.Executable(); err == nil {
		launcher.RegisterLinks(filepath.Dir(exe))
	}
	rebornui.Run(version.String())
}

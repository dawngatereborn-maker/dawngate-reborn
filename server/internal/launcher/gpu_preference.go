package launcher

import (
	"fmt"
	"path/filepath"
	"strings"
)

// A laptop with two graphics chips runs the game on the slow, power-saving one unless something asks for the fast one.
// Dawngate.exe asks NVIDIA's driver (it exports NvOptimusEnablement) but not AMD's, and Windows 10 and 11 decide before
// either. Windows keeps its choice per program and per user, the one a player sees under Settings, Display, Graphics:
// HKEY_CURRENT_USER\Software\Microsoft\DirectX\UserGpuPreferences, the program's full path = "GpuPreference=2;"
// (0 let Windows decide, 1 power saving, 2 high performance; other settings may stand beside it). Start-Client asks for
// the fast chip there once per installed copy. A choice the player made in Windows always stays, also when they take the
// game off Windows' list later: gpuAskedKey remembers that we asked. With one graphics chip it changes nothing.
const (
	gpuPreferenceKey = `Software\Microsoft\DirectX\UserGpuPreferences`
	gpuAskedKey      = `Software\DawngateReborn\AskedForFastGraphics`
	gpuFast          = "GpuPreference=2;"
)

// withFastGPU is a program's Windows graphics setting with the fast chip asked for, and whether that changes it: a
// setting that names a chip already, whichever, is the player's and stays; anything else in it is kept.
func withFastGPU(setting string) (string, bool) {
	for _, part := range strings.Split(setting, ";") {
		name, _, _ := strings.Cut(part, "=")
		if strings.EqualFold(strings.TrimSpace(name), "GpuPreference") {
			return setting, false
		}
	}
	if s := strings.TrimSpace(setting); s != "" && !strings.HasSuffix(s, ";") {
		setting = s + ";"
	}
	return setting + gpuFast, true
}

// askForFastGPU asks Windows for the fast graphics chip for exe, once, and says whether it wrote the setting.
func askForFastGPU(reg urlRegistry, exe string) (bool, error) {
	if !filepath.IsAbs(exe) {
		return false, fmt.Errorf("%s is not a full path", exe)
	}
	if _, asked := reg.Get(gpuAskedKey, exe); asked {
		return false, nil
	}
	// remembered first, whatever stands there: a choice the player removes later doesn't come back as ours
	if err := reg.Set(gpuAskedKey, exe, "1"); err != nil {
		return false, err
	}
	old, _ := reg.Get(gpuPreferenceKey, exe)
	setting, change := withFastGPU(old)
	if change {
		if err := reg.Set(gpuPreferenceKey, exe, setting); err != nil {
			return false, err
		}
	}
	return change, nil
}

// preferFastGPU asks for the fast chip for the player's copy of the game before it starts. It never stops a start.
func preferFastGPU(o IO, clientCopy string) {
	exe := filepath.Join(clientCopy, "game", "Dawngate.exe") // StartGame's path: Windows looks the setting up by it
	if wrote, err := askForFastGPU(discordRegistry, exe); err == nil && wrote {
		fmt.Fprintln(o.Out, "  graphics Windows was asked to run the game on the fast graphics chip, for a PC with two "+
			"(change it in Windows: Settings, Display, Graphics)")
	}
}

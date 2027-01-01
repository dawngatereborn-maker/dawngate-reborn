package launcher

import (
	"bytes"
	"errors"
	"path/filepath"
	"strings"
	"testing"
)

func TestWithFastGPU(t *testing.T) {
	for _, c := range []struct {
		name, old, want string
		change          bool
	}{
		{"nothing set", "", "GpuPreference=2;", true},
		{"let Windows decide", "GpuPreference=0;", "GpuPreference=0;", false},
		{"power saving", "GpuPreference=1;", "GpuPreference=1;", false},
		{"fast already", "GpuPreference=2;", "GpuPreference=2;", false},
		{"a named card", "SpecificAdapter=1&2&3;GpuPreference=1073741824;", "SpecificAdapter=1&2&3;GpuPreference=1073741824;", false},
		{"written otherwise", " gpupreference = 1", " gpupreference = 1", false},
		{"another setting only", "SwapEffectUpgradeEnable=1;", "SwapEffectUpgradeEnable=1;GpuPreference=2;", true},
		{"without its end", "AutoHDREnable=0", "AutoHDREnable=0;GpuPreference=2;", true},
	} {
		if got, change := withFastGPU(c.old); got != c.want || change != c.change {
			t.Errorf("%s: %q, %v, want %q, %v", c.name, got, change, c.want, c.change)
		}
	}
}

// failRegistry refuses to write under one key.
type failRegistry struct {
	memRegistry
	key string
}

func (f *failRegistry) Set(path, name, value string) error {
	if path == f.key {
		return errors.New("refused")
	}
	return f.memRegistry.Set(path, name, value)
}

func TestAskForFastGPU(t *testing.T) {
	exe := filepath.Join(t.TempDir(), "game", "Dawngate.exe")
	reg := &memRegistry{}
	if wrote, err := askForFastGPU(reg, exe); err != nil || !wrote {
		t.Fatalf("first start: %v, %v", wrote, err)
	}
	if v, _ := reg.Get(gpuPreferenceKey, exe); v != gpuFast {
		t.Errorf("first start: %q", v)
	}
	// the player changes it, then takes the game off the list (here: an empty setting): neither comes back
	for _, v := range []string{"GpuPreference=1;", ""} {
		reg.Set(gpuPreferenceKey, exe, v)
		if wrote, err := askForFastGPU(reg, exe); err != nil || wrote {
			t.Errorf("after %q: %v, %v", v, wrote, err)
		}
		if got, _ := reg.Get(gpuPreferenceKey, exe); got != v {
			t.Errorf("after %q: %q", v, got)
		}
	}
	// a choice made before our first start stays, and taking it back later isn't answered with ours
	other := filepath.Join(t.TempDir(), "game", "Dawngate.exe")
	for _, v := range []string{"GpuPreference=1;", ""} {
		reg.Set(gpuPreferenceKey, other, v)
		if wrote, err := askForFastGPU(reg, other); err != nil || wrote {
			t.Errorf("chosen before, %q: %v, %v", v, wrote, err)
		}
	}
	if wrote, err := askForFastGPU(reg, "Dawngate.exe"); err == nil || wrote {
		t.Errorf("not a full path: %v, %v", wrote, err)
	}
	for _, key := range []string{gpuAskedKey, gpuPreferenceKey} {
		f := &failRegistry{key: key}
		if wrote, err := askForFastGPU(f, exe); err == nil || wrote {
			t.Errorf("%s refused: %v, %v", key, wrote, err)
		}
		if v, ok := f.Get(gpuPreferenceKey, exe); ok {
			t.Errorf("%s refused: %q written", key, v)
		}
	}
}

func TestPreferFastGPUSaysItOnce(t *testing.T) {
	before := discordRegistry
	discordRegistry = &memRegistry{}
	defer func() { discordRegistry = before }()
	var out bytes.Buffer
	dir := t.TempDir()
	preferFastGPU(IO{Out: &out}, dir)
	preferFastGPU(IO{Out: &out}, dir)
	if n := strings.Count(out.String(), "fast graphics chip"); n != 1 {
		t.Errorf("said %d times: %s", n, out.String())
	}
	if v, _ := discordRegistry.Get(gpuPreferenceKey, filepath.Join(dir, "game", "Dawngate.exe")); v != gpuFast {
		t.Errorf("the game's setting: %q", v)
	}
}

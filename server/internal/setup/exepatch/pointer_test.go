package exepatch

import (
	"bytes"
	"encoding/binary"
	"strings"
	"testing"
)

func TestPointer(t *testing.T) {
	orig := SyntheticExe()
	p, _, err := Patch(orig, modB, Options{})
	if err != nil {
		t.Fatal(err)
	}
	off, summary, err := Patch(orig, modB, Options{NoPointer: true})
	if err != nil || strings.Contains(summary, "mouse pointers") {
		t.Fatal(err, summary)
	}
	for _, c := range []struct {
		name string
		b    []byte
		want string
	}{{"untouched", orig, "as-shipped"}, {"patched", p, "on"}, {"NoPointer", off, "as-shipped"}} {
		if d, err := Describe(c.b); err != nil || d["pointer"] != c.want {
			t.Errorf("%s: describe pointer %q, want %q (%v)", c.name, d["pointer"], c.want, err)
		}
	}
	// the option keys are FNV-1 of the lower-case names, as the game's own
	for name, key := range map[string]uint32{"optionmodernpointer": modernPointerKey, "optionlargepointer": largePointerKey} {
		h := uint32(0x811C9DC5)
		for i := 0; i < len(name); i++ {
			h = h*0x01000193 ^ uint32(name[i])
		}
		if h != key {
			t.Errorf("%s: %#x, want %#x", name, key, h)
		}
	}
	// each site reaches its own cave; pick and group end with a jump back behind their sites
	code, pick, load, group := pointerCode()
	va, _, _ := dgxPieceAt("pointer")
	rel := func(b []byte) uint32 { return binary.LittleEndian.Uint32(b) }
	for i, want := range []uint32{pick, load, load, group} {
		s := pointerSites()[i]
		if len(s.new) != len(s.orig) || s.va+5+rel(s.new[1:]) != va+want {
			t.Errorf("site %d: % x", i, s.new)
		}
	}
	for _, c := range []struct{ end, resume uint32 }{{load, pointerPickResume}, {uint32(len(code)), pointerGroupResume}} {
		if code[c.end-5] != 0xE9 || va+c.end+rel(code[c.end-4:]) != c.resume {
			t.Errorf("a cave ends in % x", code[c.end-5:c.end])
		}
	}
	corrupt := bytes.Clone(p)
	img, _ := parsePE(corrupt)
	at, _ := img.offset(va, 1)
	corrupt[at] ^= 0xFF
	if d, err := Describe(corrupt); err != nil || d["pointer"] != "unknown" {
		t.Errorf("corrupt cave: describe pointer %q, want unknown (%v)", d["pointer"], err)
	}
	used := bytes.Clone(orig)
	used[synthOffset(pointerState)] = 1
	if _, _, err := Patch(used, modB, Options{}); err == nil {
		t.Error("used state: accepted")
	}
}

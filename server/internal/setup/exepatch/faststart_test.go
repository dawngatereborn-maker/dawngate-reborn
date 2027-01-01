package exepatch

import (
	"bytes"
	"testing"
)

func TestFastStart(t *testing.T) {
	check := func(name string, b []byte, want string) {
		t.Helper()
		if d, err := Describe(b); err != nil || d["faststart"] != want {
			t.Errorf("%s: describe faststart %q, want %q (%v)", name, d["faststart"], want, err)
		}
	}
	orig := SyntheticExe()
	p, _, err := Patch(orig, modB, Options{})
	if err != nil {
		t.Fatal(err)
	}
	off, _, err := Patch(orig, modB, Options{NoFastStart: true})
	if err != nil {
		t.Fatal(err)
	}
	check("untouched", orig, "as-shipped")
	check("patched", p, "on")
	check("NoFastStart", off, "as-shipped")

	// the option changes the sites and nothing else
	want := bytes.Clone(off)
	for _, s := range fastStartSites() {
		if len(s.orig) != len(s.new) {
			t.Fatalf("0x%08x: %d bytes become %d", s.va, len(s.orig), len(s.new))
		}
		copy(want[synthOffset(s.va):], s.new)
	}
	if !bytes.Equal(p, want) {
		t.Error("the patch changes more than its sites")
	}

	half := bytes.Clone(orig)
	copy(half[synthOffset(fastStartSites()[0].va):], fastStartSites()[0].new)
	check("half patched", half, "unknown")
	for _, va := range []uint32{fastStartSecs, fastStartSites()[3].va} {
		bad := bytes.Clone(orig)
		bad[synthOffset(va)+1] ^= 1
		if _, _, err := Patch(bad, modB, Options{}); err == nil {
			t.Errorf("other bytes at 0x%08x were patched", va)
		}
	}
}

func TestFastStartOnRealExe(t *testing.T) {
	p, _, err := Patch(gameExe(t), modA, Options{})
	if err != nil {
		t.Fatal(err)
	}
	if d, err := Describe(p); err != nil || d["faststart"] != "on" {
		t.Fatalf("faststart %q %v", d["faststart"], err)
	}
}

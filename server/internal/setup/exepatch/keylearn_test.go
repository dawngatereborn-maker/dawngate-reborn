package exepatch

import (
	"bytes"
	"encoding/binary"
	"strings"
	"testing"
)

func TestKeyLearn(t *testing.T) {
	orig := SyntheticExe()
	p, _, err := Patch(orig, modB, Options{})
	if err != nil {
		t.Fatal(err)
	}
	off, _, err := Patch(orig, modB, Options{NoKeyLearn: true})
	if err != nil {
		t.Fatal(err)
	}
	for _, c := range []struct {
		name string
		b    []byte
		want string
	}{{"untouched", orig, "as-shipped"}, {"patched", p, "on"}, {"NoKeyLearn", off, "as-shipped"}} {
		if d, err := Describe(c.b); err != nil || d["keylearn"] != c.want {
			t.Errorf("%s: describe keylearn %q, want %q (%v)", c.name, d["keylearn"], c.want, err)
		}
	}
	// every site keeps its length and reaches its own entry
	code, use, smart, text := keyLearnCode()
	va, _, _ := dgxPieceAt("keylearn")
	for i, s := range keyLearnSites() {
		want := va + text
		if i > 0 {
			want = va + use
			if keyLearnAsks[i-1].smart {
				want = va + smart
			}
		}
		at := bytes.IndexAny(s.new, "\xe8\xe9")
		if i > 0 {
			at = 2
			if keyLearnAsks[i-1].ebp {
				at = 4
			}
		}
		if len(s.new) != len(s.orig) || s.va+uint32(at)+5+binary.LittleEndian.Uint32(s.new[at+1:]) != want {
			t.Errorf("site %d: % x", i, s.new)
		}
	}
	// the option starts off
	img, _ := parsePE(p)
	if b, err := img.bytesAt(keyLearnState, keyLearnStateRoom); err != nil || !bytes.Equal(b, make([]byte, keyLearnStateRoom)) {
		t.Errorf("state % x %v", b, err)
	}
	bad := bytes.Clone(orig)
	bad[synthOffset(keyLearnAsks[0].va)] = 0x90
	if _, _, err := Patch(bad, modB, Options{}); err == nil || !strings.Contains(err.Error(), "ability key") {
		t.Errorf("foreign site: %v", err)
	}
	corrupt := bytes.Clone(p)
	at, _ := img.offset(va+uint32(len(code))-1, 1)
	corrupt[at] ^= 0xFF
	if d, err := Describe(corrupt); err != nil || d["keylearn"] != "unknown" {
		t.Errorf("corrupt cave: describe keylearn %q (%v)", d["keylearn"], err)
	}
}

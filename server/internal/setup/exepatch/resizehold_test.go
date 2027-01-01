package exepatch

import (
	"bytes"
	"encoding/binary"
	"testing"
)

func TestResizeHold(t *testing.T) {
	orig := SyntheticExe()
	p, _, err := Patch(orig, modB, Options{})
	if err != nil {
		t.Fatal(err)
	}
	off, _, err := Patch(orig, modB, Options{NoResizeHold: true})
	if err != nil {
		t.Fatal(err)
	}
	for _, c := range []struct {
		name string
		b    []byte
		want string
	}{{"untouched", orig, "as-shipped"}, {"patched", p, "on"}, {"NoResizeHold", off, "as-shipped"}} {
		if d, err := Describe(c.b); err != nil || d["resizehold"] != c.want {
			t.Errorf("%s: describe resizehold %q, want %q (%v)", c.name, d["resizehold"], c.want, err)
		}
	}
	// each site jumps to its own cave, and each cave's last jump goes back behind its site
	code, drop := resizeHoldCode()
	va, _, _ := dgxPieceAt("resizehold")
	rel := func(b []byte) uint32 { return binary.LittleEndian.Uint32(b) }
	sites := resizeHoldSites()
	for i, c := range []struct{ cave, end, resume uint32 }{
		{va, drop, resizeHoldTakeResume}, {va + drop, uint32(len(code)), resizeHoldDropResume},
	} {
		s := sites[i]
		if len(s.new) != len(s.orig) || s.va+uint32(len(s.orig)) != c.resume || s.va+5+rel(s.new[1:]) != c.cave {
			t.Errorf("site %d: % x", i, s.new)
		}
		if code[c.end-5] != 0xE9 || va+c.end+rel(code[c.end-4:]) != c.resume {
			t.Errorf("cave %d ends in % x", i, code[c.end-5:c.end])
		}
	}
	// the draw hook goes to its cave and back; both retries go over the padding to the pause and then to the loop's start
	draw, retry := resizeDrawCode()
	dva, _, _ := dgxPieceAt("resizedraw")
	ds := resizeDrawSites()
	if ds[0].va+5+rel(ds[0].new[1:]) != dva || dva+retry+rel(draw[retry-4:]) != resizeDrawResume ||
		ds[0].va+uint32(len(ds[0].orig)) != resizeDrawResume {
		t.Errorf("draw hook: % x", ds[0].new)
	}
	if ds[1].va+5+rel(ds[1].new[1:]) != dva+retry || dva+uint32(len(draw))+rel(draw[len(draw)-4:]) != resetRetryLoop {
		t.Errorf("retry pause: % x", ds[1].new)
	}
	for _, s := range ds[2:4] {
		if s.new[0] != s.orig[0] || s.va+2+uint32(int32(int8(s.new[1]))) != resetRetryPad ||
			s.va+2+uint32(int32(int8(s.orig[1]))) != resetRetryLoop {
			t.Errorf("retry jump at %#x: % x", s.va, s.new)
		}
	}
	// a client patched before the draw hook was part of it is not up to date, so the launcher patches it again
	old := bytes.Clone(p)
	oldImg, _ := parsePE(old)
	oldAt, _ := oldImg.offset(ds[0].va, len(ds[0].orig))
	copy(old[oldAt:], ds[0].orig)
	if d, err := Describe(old); err != nil || d["resizehold"] == "on" {
		t.Errorf("without the draw hook: describe resizehold %q (%v)", d["resizehold"], err)
	}
	corrupt := bytes.Clone(p)
	img, _ := parsePE(corrupt)
	at, _ := img.offset(va, 1)
	corrupt[at] ^= 0xFF
	if d, err := Describe(corrupt); err != nil || d["resizehold"] != "unknown" {
		t.Errorf("corrupt cave: describe resizehold %q, want unknown (%v)", d["resizehold"], err)
	}
}

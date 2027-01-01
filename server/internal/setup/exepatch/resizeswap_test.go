package exepatch

import (
	"encoding/binary"
	"testing"
)

// Each hook reaches its own entry, and every jump or call that leaves the cave goes to a place the code names.
func TestResizeSwap(t *testing.T) {
	s := resizeSwapCode()
	va, room, err := dgxPieceAt("resizeswap")
	if err != nil || uint32(len(s.code)) > room {
		t.Fatalf("%d bytes in a room of %d (%v)", len(s.code), room, err)
	}
	for i, off := range []uint32{s.reset, s.release, s.present, s.capture} {
		h := resizeSwapSites()[i]
		if len(h.orig) != 5 || len(h.new) != 5 || h.new[0] != 0xE9 || h.va+5+binary.LittleEndian.Uint32(h.new[1:]) != va+off {
			t.Errorf("hook at %#x: % x", h.va, h.new)
		}
	}
	// the shipped instructions a hook took are run again on the way back
	for _, c := range []struct {
		name   string
		end    int
		want   string
		resume uint32
	}{
		{"reset", int(s.release), "a19000bd01", swapResetResume},
		{"present", int(s.capture), "8b088b5144", swapPresentBack},
		{"capture", len(s.code), "8b0852", swapCaptureBack},
	} {
		w := mustHex(c.want)
		at := c.end - 5
		if string(s.code[at-len(w):at]) != string(w) || s.code[at] != 0xE9 ||
			va+uint32(c.end)+binary.LittleEndian.Uint32(s.code[at+1:]) != c.resume {
			t.Errorf("%s ends in % x", c.name, s.code[at-len(w):c.end])
		}
	}
}

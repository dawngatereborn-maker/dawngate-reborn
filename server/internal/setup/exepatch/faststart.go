package exepatch

import "bytes"

// Each start of the game measures the processor's speed four times. Three are static initializers of the same
// stopwatch code (0x00832520, 0x008531B0, 0x00B870B0): they sleep in 50 ms steps until a quarter of a second has gone
// by. The fourth (0x00A94F70) fills in the system information: it sleeps 100 ms and then spins for a quarter of a
// second. Nothing else runs meanwhile, so the window comes up more than a second later than it could.
//
// This patch measures for about 50 ms each time. The results are good enough for what reads them: the game's stopwatches
// count with QueryPerformanceCounter and Windows' own frequency, which are not touched, and the system information
// rounds the speed to the nearest 33, 50, 66 or 100 MHz.
const (
	fastStartSecs     = 0x012AA558 // a double 0.03125 the exe already holds: less than one 50 ms sleep, even one a tick short
	fastStartSecsOrig = 0x011C4ED0 // the double 0.25 the loops compare with; other code reads it too, so it stays
)

var fastStartSecsValue = mustHex("000000000000a03f") // 0.03125

func fastStartSites() []dragGrabSite {
	fld := func(va uint32) []byte { return append(mustHex("dd05"), le32(va)...) } // fld qword ptr [va]
	return []dragGrabSite{
		{0x00832702, fld(fastStartSecsOrig), fld(fastStartSecs)},
		{0x00853392, fld(fastStartSecsOrig), fld(fastStartSecs)},
		{0x00B8726B, fld(fastStartSecsOrig), fld(fastStartSecs)},
		{0x00A94FAE, mustHex("6a64"), mustHex("6a0a")},                     // Sleep(100) -> Sleep(10)
		{0x00A94FD4, mustHex("6a006a04"), mustHex("6a006a14")},             // spin frequency/4 -> frequency/20 counts
		{0x00A9503C, mustHex("6a006890d00300"), mustHex("6a006850c30000")}, // cycles/250000 -> cycles/50000 = MHz
	}
}

// patchFastStart shortens the four measurements.
func patchFastStart(expect func(uint32, []byte, string) error, write func(uint32, []byte)) error {
	if err := expect(fastStartSecs, fastStartSecsValue, "the constant 0.03125"); err != nil {
		return err
	}
	for _, s := range fastStartSites() {
		if err := expect(s.va, s.orig, "a processor speed measurement"); err != nil {
			return err
		}
	}
	for _, s := range fastStartSites() {
		write(s.va, s.new)
	}
	return nil
}

// describeFastStart is Description["faststart"]: "on", "as-shipped" or "unknown".
func describeFastStart(img *peImage) string {
	orig, patched := true, true
	for _, s := range fastStartSites() {
		got, err := img.bytesAt(s.va, len(s.orig))
		if err != nil {
			return "unknown"
		}
		orig = orig && bytes.Equal(got, s.orig)
		patched = patched && bytes.Equal(got, s.new)
	}
	switch {
	case orig:
		return "as-shipped"
	case patched:
		return "on"
	}
	return "unknown"
}

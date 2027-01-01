package exepatch

import "bytes"

// Hold the renderer's resize while the player drags the lobby window's edge, and do it once when they let go.
//
// SPAppSystem's per-frame display check (0x0096C400) runs inside Windows' own move/size loop too: the window's 20 ms
// timer (0x00764F10) draws a whole frame there. WM_SIZE leaves the new client size in the app (+0x164 width, +0x168
// height), and the next frame hands any size but the renderer's own to its SetMode (0x00997220). That is a Direct3D
// device reset with every UI texture made again, so a drag did one for every frame: the lag, and the black client.
// SetMode also moves the window (Win32Window::UpdateWindowSizeAndPosition, where surroundclamp shrinks a window past
// the taskbar), against the drag that is still going on.
//
// Fix, for the lobby only (a match's window has a fixed size):
//  1. At 0x0096C6CF, where the lobby reads the waiting size: while the window's mbInMovingSizingLoop (+0x0E) is set the
//     size is dropped, and Present stretches the picture to the window. The loop's end (WM_EXITSIZEMOVE, 0x007652D0)
//     clears the byte and sends the final size, so one SetMode follows the drag. The waiting size is taken out here,
//     before SetMode runs.
//  2. At 0x0096CA2B, where every frame empties the waiting size: the lobby leaves it, since after 1) it can only be
//     the one SetMode's own move just sent. When surroundclamp shrank the window, the next frame fits the picture to
//     it. A frame that changes between lobby and match, and a match, empty it as shipped.
//  3. At 0x00762F67, where the drag starts that timer (WM_ENTERSIZEMOVE): 10 ms instead of 20. Windows fires a timer
//     only on its own 15.6 ms clock ticks, so 20 ms becomes every second tick, about 32 pictures a second, and 10 ms
//     (the least Windows takes) every tick, about 64. The timer draws the only pictures there are while the title
//     bar or an edge is held, in the lobby and in a match.
const (
	resizeHoldTakeSite   = 0x0096C6CF // mov eax,[esp+0x1c]; cmp eax,esi (6 bytes)
	resizeHoldTakeResume = 0x0096C6D5 // jle (no waiting size)
	resizeHoldDropSite   = 0x0096CA2B // or eax,-1; mov [ebp+0x164],eax; mov [ebp+0x168],eax (15 bytes)
	resizeHoldDropResume = 0x0096CA3A
	resizeHoldTimerSite  = 0x00762F67 // push 20; push 0xDAFEEDEE (SetTimer's period and the timer's id; 7 bytes)
)

var (
	resizeHoldTakeOrig  = mustHex("8b44241c" + "3bc6")
	resizeHoldDropOrig  = mustHex("83c8ff" + "898564010000" + "898568010000")
	resizeHoldTimerOrig = mustHex("6a14" + "68eeedfeda")
	resizeHoldTimerNew  = mustHex("6a0a" + "68eeedfeda")
)

// resizeHoldCode returns the two caves and the second one's offset. ebp = the app, esi = 0 at the first site;
// [esp+0x12] = this frame changes between lobby and match, [esp+0x54] = in the lobby.
func resizeHoldCode() (code []byte, drop uint32) {
	va, room, _ := dgxPieceAt("resizehold")
	var c []byte
	emit := func(h string) { c = append(c, mustHex(h)...) }
	to := func(target uint32) {
		emit("e9")
		c = append(c, le32(target-(va+uint32(len(c))+4))...)
	}

	// 1) take the waiting size, or none during a drag
	emit("807c241200")   // cmp  byte ptr [esp+0x12], 0
	emit("751c")         // jne  take                   ; the size is the preferences', not the waiting one
	emit("83c8ff")       // or   eax, -1
	emit("898564010000") // mov  dword ptr [ebp+0x164], eax
	emit("898568010000") // mov  dword ptr [ebp+0x168], eax
	emit("8b4510")       // mov  eax, dword ptr [ebp+0x10] ; the window
	emit("80780e00")     // cmp  byte ptr [eax+0x0e], 0    ; mbInMovingSizingLoop
	emit("7404")         // je   take
	emit("31c0")         // xor  eax, eax
	emit("eb04")         // jmp  compare
	emit("8b44241c")     // take: mov eax, dword ptr [esp+0x1c]
	emit("3bc6")         // compare: cmp eax, esi
	to(resizeHoldTakeResume)

	// 2) empty the waiting size, but not the one this lobby frame's own SetMode sent
	drop = uint32(len(c))
	emit("807c245400") // cmp  byte ptr [esp+0x54], 0
	emit("7407")       // je   empty
	emit("807c241200") // cmp  byte ptr [esp+0x12], 0
	emit("740f")       // je   done
	c = append(c, resizeHoldDropOrig...)
	to(resizeHoldDropResume) // done:

	if uint32(len(c)) > room {
		panic("resizehold: cave exceeds .dgx room")
	}
	return c, drop
}

func resizeHoldSites() []dragGrabSite {
	va, _, _ := dgxPieceAt("resizehold")
	_, drop := resizeHoldCode()
	jmp := func(site, target uint32, n int) []byte {
		b := append([]byte{0xE9}, le32(target-(site+5))...)
		return append(b, bytes.Repeat([]byte{0x90}, n-5)...)
	}
	return []dragGrabSite{
		{resizeHoldTakeSite, resizeHoldTakeOrig, jmp(resizeHoldTakeSite, va, len(resizeHoldTakeOrig))},
		{resizeHoldDropSite, resizeHoldDropOrig, jmp(resizeHoldDropSite, va+drop, len(resizeHoldDropOrig))},
		{resizeHoldTimerSite, resizeHoldTimerOrig, resizeHoldTimerNew},
	}
}

// describeResizeHold is Description["resizehold"]: "on", "as-shipped" or "unknown".
func describeResizeHold(img *peImage, dgx string) string {
	orig, patched := true, dgx == "on"
	for _, s := range resizeHoldSites() {
		got, err := img.bytesAt(s.va, len(s.orig))
		if err != nil {
			return "unknown"
		}
		orig = orig && bytes.Equal(got, s.orig)
		patched = patched && bytes.Equal(got, s.new)
	}
	if orig {
		return "as-shipped"
	}
	if patched {
		va, _, _ := dgxPieceAt("resizehold")
		want, _ := resizeHoldCode()
		if got, err := img.bytesAt(va, len(want)); err == nil && bytes.Equal(got, want) {
			return "on"
		}
	}
	return "unknown"
}

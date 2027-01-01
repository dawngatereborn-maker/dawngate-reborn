package exepatch

import "bytes"

// Keep drawing while the player drags the window, and let the PC breathe while a display reset waits. Two faults of the
// shipped client, both part of Description["resizehold"]:
//
//  1. While the title bar or an edge is held, Windows runs its own message loop and the game draws only from a 20 ms
//     timer (0x00764F10). Windows hands out a timer's message only when no other message waits, so a moving mouse holds
//     it back and the window stands still or empty until the mouse rests. At 0x007642D0, which every WM_SIZE and WM_MOVE
//     calls, a drag (mbInMovingSizingLoop, +0x0E) now posts that timer's message itself: posted messages come before
//     the mouse's. At most one for every step of Windows' 15.6 ms clock, and it is drawn before the next mouse message,
//     so none pile up. The timer stays for the moments when the mouse rests.
//  2. rw::graphics::Device::Reset (0x00B90BF0) asks for the new picture size again and again, without a pause, until
//     Windows agrees: a black window, and a processor core and the graphics driver kept busy for as long as that lasts.
//     Now it waits 10 ms before every new try. The first try is as quick as before.
const (
	resizeDrawSite   = 0x007642D0 // sub esp,0x10; push esi; push 0x369 (9 bytes): the window takes over its new rect
	resizeDrawResume = 0x007642D9
	resizeDrawTick   = 0x01C001F0 // uint32 in .tls's slack: GetTickCount at the last posted message

	resetRetryPad   = 0x00B90BE3 // int3 padding before the function; both retry jumps reach it
	resetRetryLost  = 0x00B90C13 // je 0x00B90C01: the device is lost
	resetRetryFail  = 0x00B90C34 // jne 0x00B90C01: Reset failed
	resetRetryLoop  = 0x00B90C01
	resizeTimerID   = 0xDAFEEDEE
	tickCountIAT    = 0x011AC148 // KERNEL32.dll!GetTickCount
	postMessageAIAT = 0x011AC88C // USER32.dll!PostMessageA
	sleepIAT        = 0x011AC0F8 // KERNEL32.dll!Sleep
)

var resizeDrawOrig = mustHex("83ec10" + "56" + "6869030000")

// resizeDrawCode returns the two caves and the second one's offset.
func resizeDrawCode() (code []byte, retry uint32) {
	va, room, _ := dgxPieceAt("resizedraw")
	var c []byte
	emit := func(h string) { c = append(c, mustHex(h)...) }
	addr := func(op string, a uint32) { emit(op); c = append(c, le32(a)...) }
	to := func(target uint32) { addr("e9", target-(va+uint32(len(c))+5)) }

	// 1) ecx = the window (thiscall, no arguments)
	emit("80790e00")                 // cmp  byte ptr [ecx+0x0e], 0 ; mbInMovingSizingLoop
	emit("742f")                     // je   shipped
	emit("51")                       // push ecx
	addr("ff15", tickCountIAT)       // call GetTickCount
	emit("59")                       // pop  ecx
	addr("3b05", resizeDrawTick)     // cmp  eax, [tick]
	emit("741f")                     // je   shipped
	addr("a3", resizeDrawTick)       // mov  [tick], eax
	emit("51")                       // push ecx
	emit("6a00")                     // push 0
	addr("68", resizeTimerID)        // push 0xDAFEEDEE
	emit("6813010000")               // push WM_TIMER
	emit("ffb18c000000")             // push dword ptr [ecx+0x8c]   ; mhWnd
	addr("ff15", postMessageAIAT)    // call PostMessageA
	emit("59")                       // pop  ecx
	c = append(c, resizeDrawOrig...) // shipped:
	to(resizeDrawResume)

	// 2) a pause before the next try
	retry = uint32(len(c))
	emit("6a0a")           // push 10
	addr("ff15", sleepIAT) // call Sleep
	to(resetRetryLoop)

	if uint32(len(c)) > room {
		panic("resizedraw: cave exceeds .dgx room")
	}
	return c, retry
}

func resizeDrawSites() []dragGrabSite {
	va, _, _ := dgxPieceAt("resizedraw")
	_, retry := resizeDrawCode()
	jmp := func(site, target uint32) []byte { return append([]byte{0xE9}, le32(target-(site+5))...) }
	short := func(op byte, site uint32) []byte { return []byte{op, byte(resetRetryPad - int(site) - 2)} }
	return []dragGrabSite{
		{resizeDrawSite, resizeDrawOrig, append(jmp(resizeDrawSite, va), 0x90, 0x90, 0x90, 0x90)},
		{resetRetryPad, bytes.Repeat([]byte{0xCC}, 5), jmp(resetRetryPad, va+retry)},
		{resetRetryLost, mustHex("74ec"), short(0x74, resetRetryLost)},
		{resetRetryFail, mustHex("75cb"), short(0x75, resetRetryFail)},
	}
}

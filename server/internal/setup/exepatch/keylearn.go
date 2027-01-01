package exepatch

import "bytes"

// Learn an ability with its own key: with the HUD's option "level up" on (off until a HUD movie turns it on), the key
// of an ability that isn't learned yet learns it, when a skill point is free and the game allows its first rank. That
// press doesn't go on to the cast. An ability with a rank casts as shipped, so no cast is ever lost.
//
// The gameplay keys (0x0069A610, never run for spectators) ask the input object, slot by slot, whether the command was
// pressed in this frame (vtable +0x5C; Windows' key repeat never counts as pressed). Commands: "use" 0x10000011..14 and
// "smart cast" 0x0F516DB9..BC for slots 3..6. Each of the eight questions becomes push slot; call cave, and the cave
// answers with the same al and flags, or "not pressed" when it learned the ability instead. It learns through
// AbilityPanel.OnRankUp (0x00402A30), what the "+" on the ability bar calls: that sends the command, counts the rank up
// at once (so a fast second press casts and can't spend a second point) and redraws the bar.
//
// The switch: a HUD movie calls Global.ForceTranslateString("^DG!KL1") or "^DG!KL0". The hook sits behind fpslimit's
// (its "^DG!" commands leave other texts alone and go on to this site), keeps the digit in .tls's slack and hands the
// function an empty text. An exe without this piece only looks the text up.
const (
	keyLearnState     = 0x01C00140 // uint8: 1 = on. In .tls's slack after fpsLimitState (0x01C00110..0x01C00137)
	keyLearnStateRoom = 0x10

	keyLearnUseBase   = 0x10000011 - 3 // the "use" command of slot 3, minus the slot
	keyLearnSmartBase = 0x0F516DB9 - 3 // the "smart cast" command of slot 3, minus the slot

	keyLearnPlayer  = 0x0066CD30 // player* __cdecl GetPlayer(int watched)
	keyLearnMaxRank = 0x009136A0 // uint32 __cdecl MaxRankNow(player*, uint32 slot)
	keyLearnRankUp  = 0x00402A30 // void __cdecl AbilityPanel.OnRankUp(view, name, args*): the slot is args[0]'s value, at +8

	keyLearnTextSite   = 0x004B68A9 // push eax; mov [esp+0x18], bl in Global.ForceTranslateString (ftsResume)
	keyLearnTextResume = 0x004B68AE
)

var keyLearnTextOrig = mustHex("50" + "885c2418")

// keyLearnAsks are the eight questions, each from its push to its test al, al.
var keyLearnAsks = []struct {
	va    uint32
	slot  byte
	smart bool
	ebp   bool // mov ecx, ebp stands between the push and the call
}{
	{0x0069A69E, 3, false, true}, {0x0069A9BA, 4, false, true}, {0x0069ACD6, 5, false, true}, {0x0069AFF2, 6, false, true},
	{0x0069B30E, 3, true, true}, {0x0069B616, 4, true, false}, {0x0069B920, 5, true, false}, {0x0069BC2B, 6, true, true},
}

// keyLearnCode returns the piece and the offsets of its three entries.
func keyLearnCode() (code []byte, use, smart, text uint32) {
	va, room, _ := dgxPieceAt("keylearn")
	var c []byte
	labels := map[string]int{}
	type fixup struct {
		at    int
		label string
	}
	var fixups []fixup
	emit := func(h string, tail ...[]byte) {
		c = append(c, mustHex(h)...)
		for _, t := range tail {
			c = append(c, t...)
		}
	}
	to := func(op string, target uint32) {
		emit(op)
		c = append(c, le32(target-(va+uint32(len(c))+4))...)
	}
	short := func(op, label string) {
		emit(op)
		fixups = append(fixups, fixup{len(c), label})
		c = append(c, 0)
	}
	label := func(name string) { labels[name] = len(c) }

	// ---- the questions: [esp+4] = slot (ours to take off), eax = the input object's "pressed", ecx = the object ----
	use = uint32(len(c))
	emit("ba", le32(keyLearnUseBase)) // mov edx, use command - slot
	short("eb", "ask")
	smart = uint32(len(c))
	emit("ba", le32(keyLearnSmartBase)) // mov edx, smart cast command - slot
	label("ask")
	emit("03542404")      // add edx, [esp+4]
	emit("52" + "ffd0")   // push edx; call eax (thiscall, ret 4)
	emit("84c0")          // test al, al
	short("74", "answer") // not pressed
	emit("803d", le32(keyLearnState), []byte{0})
	short("74", "pressed") // the option is off
	emit("56")             // push esi
	emit("6a00")           // push 0 (the local player)
	to("e8", keyLearnPlayer)
	emit("83c404" + "85c0") // add esp, 4; test eax, eax
	short("74", "restore")
	emit("89c6")     // mov esi, eax
	emit("837e1c00") // cmp dword ptr [esi+0x1c], 0 (free points)
	short("74", "restore")
	emit("8b4c2408")         // mov ecx, [esp+8] (slot)
	emit("83bc8ea802000000") // cmp dword ptr [esi+ecx*4+0x2a8], 0 (its rank)
	short("75", "restore")   // learned already: cast
	emit("51" + "56")        // push ecx; push esi
	to("e8", keyLearnMaxRank)
	emit("83c408" + "85c0") // add esp, 8; test eax, eax
	short("74", "restore")  // not allowed at this level: as shipped
	emit("ff742408")        // push dword ptr [esp+8]: args[0]'s value
	emit("6a00" + "6a00")   // its first eight bytes, not read
	emit("89e0")            // mov eax, esp
	emit("50" + "6a00" + "6a00")
	to("e8", keyLearnRankUp)
	emit("83c418") // add esp, 0x18
	emit("5e")     // pop esi
	emit("31c0")   // xor eax, eax: "not pressed", ZF set
	short("eb", "answer")
	label("restore")
	emit("5e")
	label("pressed")
	emit("b001" + "84c0") // mov al, 1; test al, al
	label("answer")
	emit("c20400") // ret 4 (leaves the flags)

	// ---- the switch: eax = the text, never NULL here ----
	text = uint32(len(c))
	emit("8138", le32(0x2147445E)) // cmp dword ptr [eax], "^DG!"
	short("75", "translate")
	emit("66817804" + "4b4c") // cmp word ptr [eax+4], "KL"
	short("75", "translate")
	emit("8a4806")           // mov cl, [eax+6]
	emit("80e930")           // sub cl, '0'
	emit("80f901")           // cmp cl, 1
	short("77", "translate") // ja
	emit("880d", le32(keyLearnState))
	emit("b8", le32(ftsEmptyStr)) // mov eax, ""
	label("translate")
	c = append(c, keyLearnTextOrig...)
	to("e9", keyLearnTextResume)

	for _, f := range fixups {
		rel := labels[f.label] - (f.at + 1)
		if rel < -128 || rel > 127 {
			panic("keylearn: short jump to " + f.label + " out of range")
		}
		c[f.at] = byte(int8(rel))
	}
	if uint32(len(c)) > room {
		panic("keylearn: cave exceeds .dgx room")
	}
	return c, use, smart, text
}

func keyLearnSites() []dragGrabSite {
	va, _, _ := dgxPieceAt("keylearn")
	_, use, smart, text := keyLearnCode()
	sites := []dragGrabSite{{keyLearnTextSite, keyLearnTextOrig, append([]byte{0xE9}, le32(va+text-(keyLearnTextSite+5))...)}}
	for _, a := range keyLearnAsks {
		base, entry := uint32(keyLearnUseBase), va+use
		if a.smart {
			base, entry = keyLearnSmartBase, va+smart
		}
		orig := append([]byte{0x68}, le32(base+uint32(a.slot))...) // push command
		b := []byte{0x6A, a.slot}
		if a.ebp {
			orig = append(orig, 0x8B, 0xCD) // mov ecx, ebp
			b = append(b, 0x8B, 0xCD)
		}
		orig = append(orig, 0xFF, 0xD0, 0x84, 0xC0) // call eax; test al, al
		b = append(b, 0xE8)
		b = append(b, le32(entry-(a.va+uint32(len(b))+4))...)
		b = append(b, bytes.Repeat([]byte{0x90}, len(orig)-len(b))...)
		sites = append(sites, dragGrabSite{a.va, orig, b})
	}
	return sites
}

// describeKeyLearn is Description["keylearn"]: "on", "as-shipped" or "unknown".
func describeKeyLearn(img *peImage, dgx string) string {
	orig, patched := true, dgx == "on"
	for _, s := range keyLearnSites() {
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
		va, _, _ := dgxPieceAt("keylearn")
		want, _, _, _ := keyLearnCode()
		if got, err := img.bytesAt(va, len(want)); err == nil && bytes.Equal(got, want) {
			return "on"
		}
	}
	return "unknown"
}

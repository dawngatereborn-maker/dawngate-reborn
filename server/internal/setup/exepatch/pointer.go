package exepatch

import "bytes"

// Modern and large mouse pointers (the Options menu's OptionModernPointer and OptionLargePointer, both off by default).
//
// The game keeps its pointers in cSPUICursorManager, a red-black tree of records: id -> {name, hot spot, HCURSOR}. Every
// pointer on the screen, in the menus and in a match, is chosen in one place (0x00AF28C0), which loads a record's picture
// the first time it is needed (0x00AF2790): the resource with the record's name, type 0x02393756, group 0x02393C07. The
// picture is a .cur file read with LoadImageW at its own size, so it may be larger than 32 pixels.
//
// Our pictures have the same names in groups of their own (game\Data\AA_Pointer.package), the shipped group plus
// pointerGroupStep times the look:
//
//	1 modern 32   2 classic 48   3 modern 48   4 classic 64   5 modern 64
//
// "Large" is 48 pixels on a screen up to pointerTallScreen lines and 64 above it. Three caves in .dgx's piece "pointer":
//  1. pick (0x00AF28EF): reads the two options; when the look changed since the last pointer, it forgets every record's
//     HCURSOR, so that each loads again when it is next needed.
//  2. load (the two calls of 0x00AF2790): loads in the look's group; a pointer we have no picture for, or a client without
//     the package, loads the shipped one.
//  3. group (0x00AF2807): the group the loader asks for.
const (
	pointerState     = 0x01C00150 // in .tls's slack; 0x01C00140..0x01C0014F is the level-up key's (branch key-to-level)
	pointerStateRoom = 0x10
	pointerLook      = pointerState     // uint32: the look of the last pointer, times pointerGroupStep
	pointerLoading   = pointerState + 4 // uint32: what the loader adds to the shipped group

	pointerGroup      = 0x02393C07
	pointerGroupStep  = 0x10000
	pointerTallScreen = 1300

	pointerPickSite    = 0x00AF28EF // mov eax,[esi+0x38]; push edi; xor edi,edi
	pointerPickResume  = 0x00AF28F5
	pointerLoadSite1   = 0x00AF2908 // call 0x00AF2790: the first time a pointer is shown
	pointerLoadSite2   = 0x00AF2987 // call 0x00AF2790: a pointer loaded in advance
	pointerLoadFn      = 0x00AF2790 // bool __thiscall Load(record*), ret 4
	pointerGroupSite   = 0x00AF2807 // push 0x02393C07
	pointerGroupResume = 0x00AF280C
	iatGetSysMetrics   = 0x011AC82C // USER32.dll!GetSystemMetrics

	modernPointerKey = 0xF80EDCDE // FNV-1 of "optionmodernpointer"
	largePointerKey  = 0x095A5FBE // FNV-1 of "optionlargepointer"
)

var (
	pointerPickOrig  = mustHex("8b4638" + "57" + "33ff")
	pointerLoadOrig1 = mustHex("e883feffff")
	pointerLoadOrig2 = mustHex("e804feffff")
	pointerGroupOrig = mustHex("68073c3902")
)

// pointerCode returns the piece and the offsets of its three caves.
func pointerCode() (code []byte, pick, load, group uint32) {
	va, room, _ := dgxPieceAt("pointer")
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

	// ---- forget(eax = node): every record below and at it loads its picture again. Keeps all but eax. ----
	forget := va
	emit("85c0") // test eax, eax
	short("74", "forgotten")
	emit("50" + "8b00") // push eax; mov eax, [eax]
	to("e8", forget)
	emit("8b0424" + "8b4004") // mov eax, [esp]; mov eax, [eax+4]
	to("e8", forget)
	emit("58")                  // pop eax
	emit("c7402c" + "00000000") // mov dword ptr [eax+0x2c], 0 (the record at +0x14, its HCURSOR at +0x18)
	label("forgotten")
	emit("c3")

	// ---- pick: esi = the manager; eax, ecx, edx are free here ----
	pick = uint32(len(c))
	emit("31c0")                 // xor eax, eax
	emit("8b0d", le32(appPrefs)) // mov ecx, [appPrefs]
	emit("85c9")                 // test ecx, ecx
	short("74", "look")          // no settings yet: as shipped
	emit("68", le32(modernPointerKey))
	to("e8", appPrefsGetBool)
	emit("0fb6c0" + "50") // movzx eax, al; push eax
	emit("8b0d", le32(appPrefs))
	emit("68", le32(largePointerKey))
	to("e8", appPrefsGetBool)
	emit("84c0" + "58") // test al, al; pop eax (leaves the flags)
	short("74", "look")
	emit("83c002" + "50" + "6a01")       // add eax, 2; push eax; push SM_CYSCREEN
	emit("ff15", le32(iatGetSysMetrics)) // stdcall
	emit("3d", le32(pointerTallScreen))  // cmp eax, 1300
	emit("58")                           // pop eax
	short("7e", "look")
	emit("83c002") // add eax, 2
	label("look")
	emit("c1e010")                  // shl eax, 16
	emit("3b05", le32(pointerLook)) // cmp eax, [look]
	short("74", "same")
	emit("a3", le32(pointerLook))
	emit("8b4618") // mov eax, [esi+0x18] (the tree's root)
	to("e8", forget)
	label("same")
	c = append(c, pointerPickOrig...)
	to("e9", pointerPickResume)

	// ---- load: thiscall(record*), ret 4 ----
	load = uint32(len(c))
	emit("a1", le32(pointerLook)) // mov eax, [look]
	emit("a3", le32(pointerLoading))
	emit("51" + "ff742408") // push ecx; push dword ptr [esp+8]
	to("e8", pointerLoadFn)
	emit("59" + "84c0") // pop ecx; test al, al
	short("75", "loaded")
	emit("833d", le32(pointerLoading), []byte{0})
	short("74", "loaded")                         // the shipped one isn't there either: al is 0
	emit("8325", le32(pointerLoading), []byte{0}) // and dword ptr [loading], 0
	emit("ff742404")
	to("e8", pointerLoadFn)
	label("loaded")
	emit("c20400")

	// ---- group: pushes the group to look in, every register kept ----
	group = uint32(len(c))
	c = append(c, pointerGroupOrig...)
	emit("50"+"a1", le32(pointerLoading)) // push eax; mov eax, [loading]
	emit("01442404" + "58")               // add [esp+4], eax; pop eax
	to("e9", pointerGroupResume)

	for _, f := range fixups {
		rel := labels[f.label] - (f.at + 1)
		if rel < -128 || rel > 127 {
			panic("pointer: short jump to " + f.label + " out of range")
		}
		c[f.at] = byte(int8(rel))
	}
	if uint32(len(c)) > room {
		panic("pointer: cave exceeds .dgx room")
	}
	return c, pick, load, group
}

func pointerSites() []dragGrabSite {
	va, _, _ := dgxPieceAt("pointer")
	_, pick, load, group := pointerCode()
	to := func(op byte, site, off uint32) []byte { return append([]byte{op}, le32(va+off-(site+5))...) }
	return []dragGrabSite{
		{pointerPickSite, pointerPickOrig, append(to(0xE9, pointerPickSite, pick), 0x90)},
		{pointerLoadSite1, pointerLoadOrig1, to(0xE8, pointerLoadSite1, load)},
		{pointerLoadSite2, pointerLoadOrig2, to(0xE8, pointerLoadSite2, load)},
		{pointerGroupSite, pointerGroupOrig, to(0xE9, pointerGroupSite, group)},
	}
}

// describePointer is Description["pointer"]: "on", "as-shipped" or "unknown".
func describePointer(img *peImage, dgx string) string {
	orig, patched := true, dgx == "on"
	for _, s := range pointerSites() {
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
		va, _, _ := dgxPieceAt("pointer")
		want, _, _, _ := pointerCode()
		if got, err := img.bytesAt(va, len(want)); err == nil && bytes.Equal(got, want) {
			return "on"
		}
	}
	return "unknown"
}

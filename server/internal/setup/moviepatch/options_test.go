package moviepatch

import (
	"bytes"
	"os"
	"strings"
	"testing"

	"dawngate/server/internal/setup/snap"
	"dawngate/server/internal/setup/testgame"
)

func TestOptionsTags(t *testing.T) {
	// DefineSprite 2000, DoABC "draggraboption", SymbolClass 2000 -> DragGrabOption, PlaceObject3 at depth 2000, no name
	sp := Options
	tags, err := tagsOf(sp.Tags, 0, len(sp.Tags))
	if err != nil || len(tags) != 4 || tags[3].end != len(sp.Tags) {
		t.Fatalf("options_tags.hex: %d tags, %v", len(tags), err)
	}
	for i, code := range []int{39, 82, 76, 70} {
		if tags[i].code != code {
			t.Errorf("tag %d: code %d, want %d", i, tags[i].code, code)
		}
	}
	if d := sp.Tags[tags[1].start:tags[1].end]; !bytes.HasPrefix(d, []byte("\x01\x00\x00\x00draggraboption\x00")) {
		t.Errorf("DoABC %x…: not lazy and named draggraboption", d[:16])
	}
	ps, err := pairs(sp.Tags, tags[2].start, tags[2].end)
	if err != nil || len(ps) != 1 || ps[0] != (pair{sp.CharID, sp.Class}) {
		t.Errorf("SymbolClass %+v, %v: want %d -> %s", ps, err, sp.CharID, sp.Class)
	}
	// The game's save stores every root child whose String() contains "CheckBox" as a check box (Options.as
	// _StartSaveAndClose casts it to CheckBox): our own class must never match, the box it makes must.
	if strings.Contains(sp.Class, "CheckBox") {
		t.Errorf("the class %q would be saved as a check box", sp.Class)
	}
	abc := sp.Tags[tags[1].start:tags[1].end]
	for _, s := range []string{"OptionDragGrab", "OptionAttackMoveCursor", "OptionFrameRateLimit", "^DG!FpsLimit", "^DG!SF", "^DG!CF", "Options_GameSetCheckBox", "GameSettings_OptionDropdown", "^Options!0x5e70f001", "^Options!0x5e70f003", "Options.GetGameSettings"} {
		if !bytes.Contains(abc, []byte(s)) {
			t.Errorf("the class's ABC lacks %q", s)
		}
	}
	d := sp.Tags[tags[3].start:tags[3].end]
	if !bytes.Equal(d, cat([]byte{0x06, 0}, u16s(sp.Depth, sp.CharID), []byte{0})) {
		t.Errorf("PlaceObject3 %x: not character %d at depth %d without a name", d, sp.CharID, sp.Depth)
	}
	// the same splice as the picker's (whose bytes the Python twin pins); refused twice
	m := synth()
	withOurs := sp
	withOurs.Tags, withOurs.More = []byte("OURTAGS"), nil
	a, err1 := withOurs.PatchMovie(m)
	b, err2 := PatchMovie(m, []byte("OURTAGS"))
	if err1 != nil || err2 != nil || !bytes.Equal(a, b) {
		t.Errorf("the spec's patch differs from the picker's: %v, %v", err1, err2)
	}
	once, err := sp.PatchMovie(m)
	if err != nil {
		t.Fatal(err)
	}
	if len(sp.More) != 3 || sp.More[0].CharID != 2001 || !bytes.Contains(once, []byte("DgHunterVanquish")) ||
		strings.Contains(sp.More[0].Class, "CheckBox") {
		t.Errorf("the tab lacks the Vanquish check box: %+v", sp.More)
	}
	if sp.More[1].CharID != 2003 || !bytes.Contains(once, []byte("OptionModernPointer")) ||
		!bytes.Contains(once, []byte("OptionLargePointer")) || strings.Contains(sp.More[1].Class, "CheckBox") {
		t.Errorf("the tab lacks the pointers' check boxes: %+v", sp.More)
	}
	if sp.More[2].CharID != 2002 || !bytes.Contains(once, []byte("DgClickLevel")) ||
		strings.Contains(sp.More[2].Class, "CheckBox") {
		t.Errorf("the tab lacks the click to level up check box: %+v", sp.More)
	}
	if _, err := sp.PatchMovie(once); err == nil || !strings.Contains(err.Error(), "drag scroll check box already") {
		t.Errorf("twice: %v", err)
	}
}

func TestOptionsGraphicsTags(t *testing.T) {
	sp := OptionsGraphics
	tags, err := tagsOf(sp.Tags, 0, len(sp.Tags))
	if err != nil || len(tags) != 4 || tags[3].end != len(sp.Tags) {
		t.Fatalf("optionsgraphics_tags.hex: %d tags, %v", len(tags), err)
	}
	for i, code := range []int{39, 82, 76, 70} {
		if tags[i].code != code {
			t.Errorf("tag %d: code %d, want %d", i, tags[i].code, code)
		}
	}
	if d := sp.Tags[tags[1].start:tags[1].end]; !bytes.HasPrefix(d, []byte("\x01\x00\x00\x00hudscaleoption\x00")) {
		t.Errorf("DoABC %x…: not lazy and named hudscaleoption", d[:16])
	}
	ps, err := pairs(sp.Tags, tags[2].start, tags[2].end)
	if err != nil || len(ps) != 3 || ps[0] != (pair{sp.CharID, sp.Class}) || ps[1] != (pair{84, "HudCardBody"}) || ps[2] != (pair{87, "HudCardHeader"}) {
		t.Errorf("SymbolClass %+v, %v", ps, err)
	}
	abc := sp.Tags[tags[1].start:tags[1].end]
	for _, s := range []string{"OptionHudScale", "^Options!0x5e70f004", "HUD Scale", "DDMenu", "Hdr2Label", "HudCardBody", "HudCardHeader", "^DG!HudScale", "^DG!SH", "^DG!CH", "ColorTransform"} {
		if !bytes.Contains(abc, []byte(s)) {
			t.Errorf("HudScaleOption ABC lacks %q", s)
		}
	}
}

func TestOptionsSoundTags(t *testing.T) {
	sp := OptionsSound
	tags, err := tagsOf(sp.Tags, 0, len(sp.Tags))
	if err != nil || len(tags) != 4 || tags[3].end != len(sp.Tags) {
		t.Fatalf("optionssound_tags.hex: %d tags, %v", len(tags), err)
	}
	for i, code := range []int{39, 82, 76, 70} {
		if tags[i].code != code {
			t.Errorf("tag %d: code %d, want %d", i, tags[i].code, code)
		}
	}
	if d := sp.Tags[tags[1].start:tags[1].end]; !bytes.HasPrefix(d, []byte("\x01\x00\x00\x00classicmusicoption\x00")) {
		t.Errorf("DoABC %x…: not lazy and named classicmusicoption", d[:16])
	}
	ps, err := pairs(sp.Tags, tags[2].start, tags[2].end)
	if err != nil || len(ps) != 1 || ps[0] != (pair{sp.CharID, sp.Class}) {
		t.Errorf("SymbolClass %+v, %v", ps, err)
	}
	abc := sp.Tags[tags[1].start:tags[1].end]
	for _, s := range []string{"OptionClassicMusic", "Use Classic Music", "AudioCheckBox", "BodyLabel", "muteShaperSel", "^DG!Music", "^DG!SM1", "^DG!SM0", "^DG!CM"} {
		if !bytes.Contains(abc, []byte(s)) {
			t.Errorf("ClassicMusicOption ABC lacks %q", s)
		}
	}
}

func TestOptionsKeyBindingTags(t *testing.T) {
	sp := OptionsKeyBinding
	tags, err := tagsOf(sp.Tags, 0, len(sp.Tags))
	if err != nil || len(tags) != 4 || tags[3].end != len(sp.Tags) {
		t.Fatalf("optionskeybinding_tags.hex: %d tags, %v", len(tags), err)
	}
	for i, code := range []int{39, 82, 76, 70} {
		if tags[i].code != code {
			t.Errorf("tag %d: code %d, want %d", i, tags[i].code, code)
		}
	}
	if d := sp.Tags[tags[1].start:tags[1].end]; !bytes.HasPrefix(d, []byte("\x01\x00\x00\x00keybindpage\x00")) {
		t.Errorf("DoABC %x…: not lazy and named keybindpage", d[:16])
	}
	ps, err := pairs(sp.Tags, tags[2].start, tags[2].end)
	if err != nil || len(ps) != 1 || ps[0] != (pair{sp.CharID, sp.Class}) {
		t.Errorf("SymbolClass %+v, %v", ps, err)
	}
	abc := sp.Tags[tags[1].start:tags[1].end]
	for _, s := range []string{"QUICK CAST ALL", "Smart Cast Ability ", "resetBtn", "dataProvider", "Options.OnKeyBind", "UI/Scaleform/Options/keys/"} {
		if !bytes.Contains(abc, []byte(s)) {
			t.Errorf("KeyBindPage ABC lacks %q", s)
		}
	}
}

// The player's own Options.snap of build 854 (skipped without the game files).
func TestBuildOptions854(t *testing.T) {
	raw, err := os.ReadFile(testgame.Data(t, "Options.snap"))
	if err != nil {
		t.Fatal(err)
	}
	out, err := Options.Build(raw)
	if err != nil {
		t.Fatal(err)
	}
	a, err := snap.Parse(out)
	if err != nil || len(a.Entries) != 4 ||
		a.Entries[0].Name != Options.MoviePath ||
		a.Entries[1].Name != OptionsGraphics.MoviePath ||
		a.Entries[2].Name != OptionsSound.MoviePath ||
		a.Entries[3].Name != OptionsKeyBinding.MoviePath {
		t.Fatalf("the archive: %v, %+v", err, a)
	}
	movie, err := a.Read(a.Entries[0])
	if err != nil {
		t.Fatal(err)
	}
	s, err := scan(inflate(t, movie[8:]))
	if err != nil || !s.names["DragGrabOption"] || !s.names["Options_GameSettings_fla.MainTimeline"] ||
		!s.names["Options_GameSetCheckBox"] || !s.ids[2000] || !s.depths[2000] {
		t.Errorf("the patched game settings movie: %v; %v", err, s.names)
	}
	gmovie, err := a.Read(a.Entries[1])
	if err != nil {
		t.Fatal(err)
	}
	gs, err := scan(inflate(t, gmovie[8:]))
	if err != nil || !gs.names["HudScaleOption"] || !gs.names["HudCardBody"] || !gs.names["HudCardHeader"] ||
		!gs.names["Options_Graphics_fla.MainTimeline"] || !gs.ids[2000] || !gs.depths[2000] {
		t.Errorf("the patched graphics movie: %v; %v", err, gs.names)
	}
	smovie, err := a.Read(a.Entries[2])
	if err != nil {
		t.Fatal(err)
	}
	ss, err := scan(inflate(t, smovie[8:]))
	if err != nil || !ss.names["ClassicMusicOption"] || !ss.names["AudioCheckBox"] ||
		!ss.names["BodyLabel"] || !ss.ids[2000] || !ss.depths[2000] {
		t.Errorf("the patched sound movie: %v; %v", err, ss.names)
	}
	kmovie, err := a.Read(a.Entries[3])
	if err != nil {
		t.Fatal(err)
	}
	ks, err := scan(inflate(t, kmovie[8:]))
	if err != nil || !ks.names["KeyBindPage"] || !ks.ids[2000] || !ks.depths[2000] {
		t.Errorf("the patched keybinding movie: %v; %v", err, ks.names)
	}
	again, _ := Options.Build(raw)
	if !bytes.Equal(again, out) {
		t.Errorf("Build isn't deterministic")
	}
	if p := os.Getenv("DAWNGATE_OPTIONS_OUT"); p != "" { // for a byte-for-byte comparison with the Python twin
		if err := os.WriteFile(p, out, 0o644); err != nil {
			t.Fatal(err)
		}
	}
}

package moviepatch

import (
	_ "embed"
)

// OptionsTags are the Options menu's gameplay tab's four tags (client_ui/options, DragGrabOption:
// OptionDragGrab, OptionAttackMoveCursor, OptionFrameRateLimit dropdown + proxy bits, and _hudB0..2
// proxy bits for OptionHudScale).
var OptionsTags = mustHex(optionsTagsHex)

//go:embed options_tags.hex
var optionsTagsHex string

// VanquishOptionTags are the gameplay tab's "Start with Vanquish as Hunter" check box's four tags
// (client_ui/options/VanquishOption.as, character and depth 2001).
var VanquishOptionTags = mustHex(vanquishOptionTagsHex)

//go:embed vanquishoption_tags.hex
var vanquishOptionTagsHex string

// PointerOptionTags are the gameplay tab's second class (client_ui/options, PointerOption): the "Modern Pointer" and
// "Large Pointer" check boxes. 2001 and 2002 are kept for VanquishOption and ClickLevelOption (branches
// shaper-select-popups-v2, click-to-level).
var PointerOptionTags = mustHex(pointerOptionTagsHex)

//go:embed pointeroption_tags.hex
var pointerOptionTagsHex string

// ClickLevelOptionTags are the gameplay tab's second class (client_ui/options, ClickLevelOption): the "Level Up on
// Click or Key Press" check box. 2001 stays free for VanquishOption (branch shaper-select-popups-v2).
var ClickLevelOptionTags = mustHex(clickLevelOptionTagsHex)

//go:embed clickleveloption_tags.hex
var clickLevelOptionTagsHex string

// OptionsGraphicsTags are the Options menu's Graphics tab's four tags (HudScaleOption + native card symbols
// 84 -> HudCardBody, 87 -> HudCardHeader): adds the HUD Scale card below Mode.
var OptionsGraphicsTags = mustHex(optionsGraphicsTagsHex)

//go:embed optionsgraphics_tags.hex
var optionsGraphicsTagsHex string

// OptionsGraphics is the Options menu's HUD Scale card in the Graphics tab: UI/Scaleform/Options/Options_Graphics.gfx
// from game\Data\Options.snap, packed alongside Options_GameSettings.gfx into game\Data\zz_Options.snap.
// The tab's character ids end at 88 and its root depths at 104, so 2000 is free.
var OptionsGraphics = Spec{What: "the Options menu's HUD Scale dropdown", Source: "game/Data/Options.snap",
	Rel: "game/Data/zz_Options.snap", MoviePath: "UI/Scaleform/Options/Options_Graphics.gfx",
	Class: "HudScaleOption", CharID: 2000, Depth: 2000, Tags: OptionsGraphicsTags}

// OptionsSoundTags are the Options menu's Audio tab's four tags (ClassicMusicOption): adds the
// "Use Classic Music" checkbox directly below "Mute Selection Music".
var OptionsSoundTags = mustHex(optionsSoundTagsHex)

//go:embed optionssound_tags.hex
var optionsSoundTagsHex string

// OptionsSound is the Options menu's Classic Music toggle in the Audio tab: UI/Scaleform/Options/Options_Sound.gfx
// from game\Data\Options.snap, packed into game\Data\zz_Options.snap.
// The tab's character ids and root depths end at 63, so 2000 is free.
var OptionsSound = Spec{What: "the Options menu's Use Classic Music check box", Source: "game/Data/Options.snap",
	Rel: "game/Data/zz_Options.snap", MoviePath: "UI/Scaleform/Options/Options_Sound.gfx",
	Class: "ClassicMusicOption", CharID: 2000, Depth: 2000, Tags: OptionsSoundTags}

// OptionsKeyBindingTags are the Options menu's Key Bindings tab's four tags (client_ui/options, KeyBindPage):
// the whole tab, drawn over the game's own list. Its pictures (client_ui/options/keys) come with zz_zzzProfile.snap
// (re/scripts/add_live_classes.py); without them the keys are plain dark boxes.
var OptionsKeyBindingTags = mustHex(optionsKeyBindingTagsHex)

//go:embed optionskeybinding_tags.hex
var optionsKeyBindingTagsHex string

// OptionsKeyBinding is the Options menu's Key Bindings tab:
// UI/Scaleform/Options/Options_KeyBinding.gfx from game\Data\Options.snap, packed into game\Data\zz_Options.snap.
// The tab's character ids end at 96 and its root depths at 33, so 2000 is free.
var OptionsKeyBinding = Spec{What: "the Options menu's Key Bindings tab", Source: "game/Data/Options.snap",
	Rel: "game/Data/zz_Options.snap", MoviePath: "UI/Scaleform/Options/Options_KeyBinding.gfx",
	Class: "KeyBindPage", CharID: 2000, Depth: 2000, Tags: OptionsKeyBindingTags}

// Options is the Options menu's custom controls: Options_GameSettings.gfx (drag scroll, attack move cursor,
// frame rate limit), Options_Graphics.gfx (HUD Scale), Options_Sound.gfx (Enable Classic Music), and
// Options_KeyBinding.gfx (the Key Bindings tab) from game\Data\Options.snap into game\Data\zz_Options.snap.
var Options = Spec{What: "the Options menu's drag scroll check box", Source: "game/Data/Options.snap",
	Rel: "game/Data/zz_Options.snap", MoviePath: "UI/Scaleform/Options/Options_GameSettings.gfx",
	Class: "DragGrabOption", CharID: 2000, Depth: 2000, Tags: OptionsTags,
	// "Start with Vanquish as Hunter" (client_ui/options/VanquishOption.as)
	More: []Part{{Class: "VanquishOption", CharID: 2001, Depth: 2001, Tags: VanquishOptionTags},
		// "Modern Pointer" and "Large Pointer" (client_ui/options/PointerOption.as)
		{Class: "PointerOption", CharID: 2003, Depth: 2003, Tags: PointerOptionTags},
		// "Level Up on Click or Key Press" (client_ui/options/ClickLevelOption.as)
		{Class: "ClickLevelOption", CharID: 2002, Depth: 2002, Tags: ClickLevelOptionTags}},
	ExtraMovies: []Spec{OptionsGraphics, OptionsSound, OptionsKeyBinding}}

package moviepatch

import (
	_ "embed"

	"dawngate/server/internal/setup/snap"
)

// The HUD rework (client_ui/hud, the kit's HUD-REWORK-SPEC.md): five classes of ours, each inside one of the game's HUD
// panels. The game builds those panels from the symbols of two art movies of game\Data\art.snap, HUD_001_Source.gfx and
// HUD_002_Source.gfx (UI_JSON.snap's hud_bg_manifest.json; Dawngate.exe asks for "AbilityPanel", "ShaperPanel" and the
// others by those names), so each class's sprite goes into its panel's symbol (Spec.Into). HUD.snap has movies of the
// same names, which the game does not open, except perhaps ScorePanel.gfx, whose path the program still holds: the crest
// goes into both. Every class lays the panel's own clips out anew and draws only frames cut from the game's own atlases.
var (
	HudBarTags    = mustHex(hudBarTagsHex)
	HudShaperTags = mustHex(hudShaperTagsHex)
	HudScoreTags  = mustHex(hudScoreTagsHex)
	HudTeamTags   = mustHex(hudTeamTagsHex)
	HudMapTags    = mustHex(hudMapTagsHex)
)

//go:embed hudbar_tags.hex
var hudBarTagsHex string

//go:embed hudshaper_tags.hex
var hudShaperTagsHex string

//go:embed hudscore_tags.hex
var hudScoreTagsHex string

//go:embed hudteam_tags.hex
var hudTeamTagsHex string

//go:embed hudmap_tags.hex
var hudMapTagsHex string

// HudSettingsPath is the HUD rework's settings file, in zz_HudBar.snap; every HUD class reads it as HUD/dghud.json
// (client_ui/common/opendawngate/HudKit.as). The setup writes the default: the classes always ask for it, and a
// missing file costs an assert at every match start (as RefundSettingsPath).
const HudSettingsPath = "UI/Scaleform/HUD/dghud.json"

// HudSettings is that default: no settings (every piece on, scale 1, portraits on top, stats on hold C).
var HudSettings = []byte("dawngate-hud\t1\nend\n")

var (
	// HudBar is the bottom bar's middle section (passive, Q W E R, D F G, health and resource), the team portraits
	// (HudTeam, once in each team's panel, players' and spectators') and the minimap's frame (HudMap).
	HudBar = Spec{What: "the HUD rework's bar, portraits and minimap", Source: "game/Data/art.snap",
		Rel: "game/Data/zz_HudBar.snap", MoviePath: "UI/Scaleform/CDN/swf/art/HUD_002_Source.gfx",
		Class: "HudBar", CharID: 2000, Depth: 2000, Tags: HudBarTags, Into: []string{"AbilityPanel"},
		Extra: []snap.File{{Name: HudSettingsPath, Data: HudSettings}},
		More: []Part{
			{Class: "HudTeam", CharID: 2001, Depth: 2001, Tags: HudTeamTags, Into: []string{"TeamPanel", "EnemyTeamPanel",
				"EnemyTeamPanelSpectator"}},
			{Class: "HudMap", CharID: 2002, Depth: 2002, Tags: HudMapTags, Into: []string{"Minimap"}},
		}}
	// HudShaper is the bar's portrait column, items and vim box, the stat grid on C, and the crest (HudScore).
	HudShaper = Spec{What: "the HUD rework's portrait, items and crest", Source: "game/Data/art.snap",
		Rel: "game/Data/zz_HudShaper.snap", MoviePath: "UI/Scaleform/CDN/swf/art/HUD_001_Source.gfx",
		Class: "HudShaper", CharID: 2000, Depth: 2000, Tags: HudShaperTags, Into: []string{"ShaperPanel"},
		More: []Part{{Class: "HudScore", CharID: 2001, Depth: 2001, Tags: HudScoreTags, Into: []string{"TeamScorePanel"}}}}
	// HudScore is the same crest class in the older ScorePanel.gfx.
	HudScore = Spec{What: "the HUD rework's crest (ScorePanel.gfx)", Source: "game/Data/HUD.snap",
		Rel: "game/Data/zz_HudScore.snap", MoviePath: "UI/Scaleform/HUD/ScorePanel.gfx", Class: "HudScore",
		CharID: 2001, Depth: 2001, Tags: HudScoreTags}
)

// Hud are the HUD rework's specs in the order the setup installs them.
var Hud = []Spec{HudBar, HudShaper, HudScore}

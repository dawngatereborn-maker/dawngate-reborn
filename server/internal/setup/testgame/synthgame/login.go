package synthgame

import (
	"encoding/binary"

	"dawngate/server/internal/setup/moviepatch"
	"dawngate/server/internal/setup/snap"
)

// LoginScreen is the synthetic LoginScreen.snap: the login movie's path with a made-up movie of one frame (a sprite,
// its symbol, a placed object), so the server picker's setup step has something to patch.
func LoginScreen() []byte { return movieSnap(moviepatch.Picker.MoviePath, "maxis.LoginScreen") }

// Battlegrounds is the synthetic Battlegrounds.snap: the CREATE GAME dialog's, the After Action Review's, the play
// screen's and the party lobby's movie paths with the same kind of made-up movie each, for the setup steps of the bot
// check box, the review's tabs and the two Preferred Regions.
func Battlegrounds() []byte {
	return snap.Pack([]snap.File{
		{Name: moviepatch.MatchOptions.MoviePath, Data: movie("maxis.MatchOptionsUI")},
		{Name: moviepatch.AfterAction.MoviePath, Data: movie("maxis.AfterActionReview")},
		{Name: moviepatch.MatchType.MoviePath, Data: movie("maxis.MatchTypeUI")},
		{Name: moviepatch.PVPLobby.MoviePath, Data: movie("maxis.PVPLobbyUI")},
	})
}

// Global is the synthetic Global.snap: the chat movie's path with the same kind of made-up movie, for the setup step
// of the chat rooms opened by default.
func Global() []byte { return movieSnap(moviepatch.ChatRooms.MoviePath, "maxis.chat.Chat") }

// HUD is the synthetic HUD.snap: the item shop's movie path with the same kind of made-up movie, for the setup step
// of the shop's inline refund.
func HUD() []byte {
	return snap.Pack(append(hudMovies("game/Data/HUD.snap"),
		snap.File{Name: moviepatch.ItemShop.MoviePath, Data: movie("maxis.Hud.ItemShopUI")}))
}

// Art is the synthetic art.snap: the art movies whose symbols the HUD's panels are (moviepatch.Hud).
func Art() []byte { return snap.Pack(hudMovies("game/Data/art.snap")) }

// hudMovies are made-up movies for the HUD rework's specs with that source, with the symbols their classes go into.
func hudMovies(source string) []snap.File {
	var files []snap.File
	for _, sp := range moviepatch.Hud {
		if sp.Source != source {
			continue
		}
		symbols := []string{}
		for _, p := range sp.Parts() {
			symbols = append(symbols, p.Into...)
		}
		if len(symbols) == 0 {
			symbols = []string{"maxis.Hud.ScorePanel"}
		}
		files = append(files, snap.File{Name: sp.MoviePath, Data: movie(symbols...)})
	}
	return files
}

// Code is the synthetic code.snap: the front end's movie path with the same kind of made-up movie, for the setup step
// of the Collection's items.
func Code() []byte {
	return movieSnap(moviepatch.Collection.MoviePath, "com.gravity.framework.Gravity")
}

// Options is the synthetic Options.snap: the Options menu's four patched tabs' movie paths with made-up movies.
func Options() []byte {
	return snap.Pack([]snap.File{
		{Name: moviepatch.Options.MoviePath, Data: movie("Options_GameSettings_fla.MainTimeline")},
		{Name: moviepatch.OptionsGraphics.MoviePath, Data: movie("Options_Graphics_fla.MainTimeline")},
		{Name: moviepatch.OptionsSound.MoviePath, Data: movie("Options_Sound_fla.MainTimeline")},
		{Name: moviepatch.OptionsKeyBinding.MoviePath, Data: movie("Options_KeyBinding_fla.MainTimeline")},
	})
}

func movieSnap(path, docClass string) []byte {
	return snap.Pack([]snap.File{{Name: path, Data: movie(docClass)}})
}

// movie is a made-up movie of one frame (a sprite per symbol, their names, the first one placed).
func movie(symbols ...string) []byte {
	tag := func(code int, data []byte) []byte {
		if len(data) >= 0x3F { // the long form of a tag's header
			h := binary.LittleEndian.AppendUint16(nil, uint16(code<<6|0x3F))
			return append(binary.LittleEndian.AppendUint32(h, uint32(len(data))), data...)
		}
		return append(binary.LittleEndian.AppendUint16(nil, uint16(code<<6|len(data))), data...)
	}
	var body []byte
	body = append(body, 0, 0, 24, 1, 0) // an empty RECT, 24 fps, 1 frame
	body = append(body, tag(69, []byte{8, 0, 0, 0})...)
	names := []byte{byte(len(symbols)), 0}
	for i, s := range symbols {
		id := byte(5 + i)
		body = append(body, tag(39, append([]byte{id, 0, 1, 0}, append(tag(1, nil), tag(0, nil)...)...))...)
		names = append(append(append(names, id, 0), s...), 0)
	}
	body = append(body, tag(76, names)...)
	body = append(body, tag(26, []byte{2, 3, 0, 5, 0})...)
	body = append(body, tag(1, nil)...)
	body = append(body, tag(0, nil)...)
	m := binary.LittleEndian.AppendUint32([]byte("CFX\x0c"), uint32(len(body)+8))
	return append(m, moviepatch.ZlibStored(body)...)
}

package dgserver

import (
	"fmt"
	"os"
	"path/filepath"
	"sync"

	"dawngate/server/internal/blaze"
	"dawngate/server/internal/content"
	"dawngate/server/internal/gmshost"
	"dawngate/server/internal/rebornui/gameart"
	"dawngate/server/internal/scoreboard"
)

// playerIcons are the players' own icons for the Discord lobby post's card: from lobbyart\avatars beside the content
// file, else from the match hosts' game copy (--gms-dir). Nothing is read before the first card.
func playerIcons(cfg config) *scoreboard.Icons {
	var once sync.Once
	var game *gameart.Portraits
	return &scoreboard.Icons{Get: func(id uint32, item string) ([]byte, error) {
		if f := cfg.contentFile(); f != "" {
			if b, err := os.ReadFile(filepath.Join(content.LobbyArtDir(f), "avatars", fmt.Sprintf("%08x.png", id))); err == nil {
				return b, nil
			}
		}
		once.Do(func() {
			if cfg.gmsDir == "" {
				return
			}
			if exe, err := gmshost.ResolveExe(cfg.gmsDir); err == nil {
				game = gameart.New(filepath.Join(filepath.Dir(exe), "Data"))
			}
		})
		if game == nil {
			return nil, os.ErrNotExist
		}
		return game.PNG(id, item)
	}}
}

// shaperFaces are the Shapers' portraits beside the content file (content.PortraitDir).
func shaperFaces(cfg config) *scoreboard.Icons {
	return &scoreboard.Icons{Get: func(_ uint32, class string) ([]byte, error) {
		if f := cfg.contentFile(); f != "" && class == filepath.Base(class) {
			return os.ReadFile(filepath.Join(content.PortraitDir(f), content.PortraitFile(class)))
		}
		return nil, os.ErrNotExist
	}}
}

// lobbyPicture is the card's renderer and its start-up note.
func lobbyPicture(cfg config, icons *scoreboard.Icons) (func(blaze.LobbyPicture) ([]byte, error), string) {
	r, shapers := scoreboard.LoadLobby(cfg.contentFile()), shaperFaces(cfg)
	return func(p blaze.LobbyPicture) ([]byte, error) {
		b := scoreboard.Lobby{Title: p.Title, Line: p.Line, TeamCap: p.TeamCap, Names: blaze.TeamNames, Winner: p.Winner,
			Empty: p.Empty, Counts: p.Counts}
		for t, fs := range p.Teams {
			for _, f := range fs {
				face := scoreboard.LobbyFace{Name: f.Name, Host: f.Host, Sub: f.Sub, Score: f.Score}
				if f.Class != "" {
					face.Icon = shapers.Image(content.AssetID(f.Class), f.Class)
				}
				if face.Icon == nil {
					face.Icon = icons.Image(f.Avatar, f.AvatarItem)
				}
				b.Teams[t] = append(b.Teams[t], face)
			}
		}
		return r.JPEG(b)
	}, "discord lobby card: drawn with " + r.Note
}

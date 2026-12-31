package dgserver

import (
	"bytes"
	"fmt"
	"image"
	"image/png"
	"os"
	"path/filepath"
	"strings"
	"sync"

	"golang.org/x/image/draw"

	"dawngate/server/internal/blaze"
	"dawngate/server/internal/content"
	"dawngate/server/internal/discordhook"
	"dawngate/server/internal/gmshost"
	"dawngate/server/internal/rebornapi"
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
	button := "no Join button (--discord-lobby-join is empty)"
	if cfg.discord.LobbyJoin != "" {
		button = "Join button to " + cfg.discord.LobbyJoin + "/join/<code>"
		if cfg.rebornAPIPort <= 0 {
			button += " (WARNING: no --reborn-api-port, so this server has no such page)"
		}
	}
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
	}, "discord lobby card: drawn with " + r.Note + "; " + button
}

// joinPage is the join page's side of the server; nil without the Join button.
func joinPage(cfg config, bz *blaze.Server, icons *scoreboard.Icons) *rebornapi.Join {
	d := cfg.discord
	if d.LobbyJoin == "" || strings.TrimSpace(d.URLs.Lobby) == "" || d.LobbyStyle == discordhook.StyleText {
		return nil
	}
	var mu sync.Mutex
	shown := map[uint32][]byte{} // the icons of lobbies the page showed: no other id is served
	return &rebornapi.Join{
		Lobby: func(code string) rebornapi.JoinLobby {
			l := bz.JoinLobby(code)
			out := rebornapi.JoinLobby{State: l.State, Title: l.Title, Map: l.Map, Players: l.Players, Capacity: l.Capacity, TeamCap: l.TeamCap}
			for t, fs := range l.Teams {
				out.Teams[t].Name = blaze.TeamNames[t]
				out.Teams[t].Players = []rebornapi.JoinPlayer{}
				for _, f := range fs {
					p := rebornapi.JoinPlayer{Name: f.Name, Host: f.Host}
					mu.Lock()
					b, ok := shown[f.Avatar]
					if !ok {
						if b = smallPNG(icons.Image(f.Avatar, f.AvatarItem)); len(shown) < 512 {
							shown[f.Avatar] = b
						}
					}
					mu.Unlock()
					if b != nil {
						p.Icon = fmt.Sprintf("%08x", f.Avatar)
					}
					out.Teams[t].Players = append(out.Teams[t].Players, p)
				}
			}
			return out
		},
		Icon: func(id uint32) []byte {
			mu.Lock()
			defer mu.Unlock()
			return shown[id]
		},
	}
}

// smallPNG is im at 96 x 96 (nil for none).
func smallPNG(im image.Image) []byte {
	if im == nil {
		return nil
	}
	dst := image.NewRGBA(image.Rect(0, 0, 96, 96))
	draw.CatmullRom.Scale(dst, dst.Rect, im, im.Bounds(), draw.Src, nil)
	var b bytes.Buffer
	if png.Encode(&b, dst) != nil {
		return nil
	}
	return b.Bytes()
}

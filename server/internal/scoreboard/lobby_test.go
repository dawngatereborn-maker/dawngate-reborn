package scoreboard

import (
	"bytes"
	"encoding/json"
	"errors"
	"fmt"
	"image"
	"image/color"
	"image/jpeg"
	"image/png"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func lobbyOf(a, b int) Lobby {
	l := Lobby{Title: "Decade's lobby", Line: "The Dawngate · 9 of 10 players", TeamCap: 5, Names: [2]string{"Mortal Team", "Spirit Team"}}
	names := []string{"Decade", "Mosswick", "Brackenridge", "Pipsqueak", "Thornvale", "Ironlark", "Quillfeather", "Dewdrop", "Saltmarsh", "WWWWWWWWWWWWWWWW"}
	for i := range a {
		l.Teams[0] = append(l.Teams[0], LobbyFace{Name: names[i], Host: i == 0})
	}
	for i := range b {
		l.Teams[1] = append(l.Teams[1], LobbyFace{Name: names[5+i]})
	}
	return l
}

// Without any art the lobby is drawn with Go's fonts: its size, a seat's piece of the bar in its team's colour, and
// odd input (more players than seats, no name, a huge title).
func TestLobbyPicture(t *testing.T) {
	r := LoadLobby("")
	b := lobbyOf(4, 5)
	raw, err := r.JPEG(b)
	if err != nil {
		t.Fatal(err)
	}
	cfg, err := jpeg.DecodeConfig(bytes.NewReader(raw))
	if err != nil || cfg.Width != LobbyWidth || cfg.Height != LobbyHeight(5) || len(raw) > 1<<20 {
		t.Fatalf("%+v %v, %d bytes", cfg, err, len(raw))
	}
	img, _ := r.Draw(b)
	at := func(seat int) color.RGBA { return img.RGBAAt(44+seat*104+40, lobBarY+8) }
	if c := at(0); c.B <= c.R {
		t.Errorf("the first seat's piece %v isn't blue", c)
	}
	if c := at(4); c.R <= c.B {
		t.Errorf("the fifth seat's piece %v isn't red", c)
	}
	if c := at(9); c != lobEmpty {
		t.Errorf("the open seat's piece %v", c)
	}
	odd := Lobby{Title: string(bytes.Repeat([]byte("W"), 300)), TeamCap: 1, Teams: [2][]LobbyFace{{{}, {Name: "日本"}, {Name: "x"}}, nil}, Winner: 2}
	if _, err := r.JPEG(odd); err != nil {
		t.Error(err)
	}
	if _, err := r.JPEG(Lobby{}); err != nil {
		t.Error(err)
	}
}

func TestIcons(t *testing.T) {
	var b bytes.Buffer
	png.Encode(&b, image.NewRGBA(image.Rect(0, 0, 8, 8)))
	reads := 0
	c := &Icons{Get: func(id uint32, _ string) ([]byte, error) {
		reads++
		if id == 5 {
			return b.Bytes(), nil
		}
		return nil, errors.New("none")
	}}
	for range 3 {
		if c.Image(5, "") == nil || c.Image(6, "") != nil || c.Image(0, "") != nil {
			t.Error("wrong picture")
		}
	}
	if reads != 2 || (*Icons)(nil).Image(5, "") != nil {
		t.Errorf("%d reads", reads)
	}
}

// LOBBY_PREVIEW=<content file>,<out dir> writes pictures to look at, with that folder's art.
func TestLobbyPreview(t *testing.T) {
	v := os.Getenv("LOBBY_PREVIEW")
	if v == "" {
		t.Skip("LOBBY_PREVIEW not set")
	}
	file, out, _ := bytes.Cut([]byte(v), []byte(","))
	r := LoadLobby(string(file))
	class := []string{"WarlockKnight", "Druid", "Survivor", "Golem", "Weaver", "Guardian", "HighHuntress", "Gunman", "Shepherd", "Enforcer"}
	shaper := []string{"Voluc", "Marah", "Freia", "Faris", "Rezen", "Raina", "Nissa", "Varion", "Kel", "Basko"}
	for i, p := range []struct {
		a, b, winner int
		line, empty  string
	}{{4, 5, 0, "Blind pick · 9 of 10 players", "Open seat"}, {5, 5, 0, "Choosing Shapers", ""}, {4, 3, 0, "Blind pick · 7 players and 3 bots", "Bot"},
		{5, 5, 1, "Mortal Team won in 32:10", ""}} {
		b := lobbyOf(p.a, p.b)
		if i > 0 {
			b.Title = "Decade's match"
		}
		b.Line, b.Empty, b.Winner, b.Counts = "The Dawngate · "+p.line, p.empty, p.winner, p.winner == 0
		for t := range b.Teams {
			for j := range b.Teams[t] {
				f, k := &b.Teams[t][j], 5*t+j
				if f.Name[0] == 'W' {
					f.Name = "Emberwyn"
				}
				if i == 1 {
					f.Sub = "Choosing"
				}
				if raw, err := os.ReadFile(filepath.Join(filepath.Dir(string(file)), "lobbyart", "avatars", fmt.Sprintf("%d.png", k))); err == nil {
					f.Icon, _, _ = image.Decode(bytes.NewReader(raw))
				}
				if i >= 2 {
					f.Sub = shaper[k]
					raw, _ := os.ReadFile(filepath.Join(filepath.Dir(string(file)), "portraits", "PC_"+class[k]+".png"))
					f.Icon, _, _ = image.Decode(bytes.NewReader(raw))
				}
				if i == 3 {
					f.Score = fmt.Sprintf("%d/%d/%d", 11-k, k, 14+k)
				}
			}
		}
		raw, err := r.JPEG(b)
		if err != nil {
			t.Fatal(err)
		}
		os.WriteFile(filepath.Join(string(out), fmt.Sprintf("lobby%d.jpg", i)), raw, 0o644)
	}
}

// fullResult is a match with full rows, a bot, a seat without stats and odd names.
func fullResult() Result {
	b := Result{Title: "Mortal Team won", Line: "32 to 20 in 32:10", How: "The Spirit Guardian fell", Names: [2]string{"Mortal Team", "Spirit Team"}}
	b.Winner = 1
	for i := range 10 {
		b.Rows = append(b.Rows, Row{Team: i/5 + 1, Name: "WWWWWWWWWWWWWWWW", Result: i != 7, Bot: i == 4, Shaper: "Weapon Master", Role: "Gladiator", Level: 18,
			Kills: 21, Deaths: 13, Assists: 24, CS: 314, Vim: 24820})
	}
	return b
}

// The full result: its size with any number of rows, each team's colour, and nothing panics without rows.
func TestResultPicture(t *testing.T) {
	r := LoadLobby("")
	b := fullResult()
	raw, err := r.ResultJPEG(b)
	if err != nil {
		t.Fatal(err)
	}
	if cfg, err := jpeg.DecodeConfig(bytes.NewReader(raw)); err != nil || cfg.Width != LobbyWidth || cfg.Height != ResultHeight(5, 5) || len(raw) > 1<<20 {
		t.Errorf("%+v %v, %d bytes", cfg, err, len(raw))
	}
	img, _ := r.DrawResult(b)
	if c := img.RGBAAt(560, resHeader+2); c != lobPiece[0][0] {
		t.Errorf("the first team's line %v", c)
	}
	if c := img.RGBAAt(560, resHeader+resHead+5*resRow+resGap+2); c != lobPiece[1][0] {
		t.Errorf("the second team's line %v", c)
	}
	b.Rows = append(b.Rows[:2], Row{Team: 3})
	if img, err := r.DrawResult(b); err != nil || img.Rect.Dy() != ResultHeight(2, 0) {
		t.Errorf("two against none: %v %v", img.Rect, err)
	}
	if _, err := r.DrawResult(Result{}); err != nil {
		t.Error(err)
	}
}

// RESULT_PREVIEW=<board as JSON>,<content file>,<out dir> writes the picture to look at, with that folder's art.
func TestResultPreview(t *testing.T) {
	v := strings.Split(os.Getenv("RESULT_PREVIEW"), ",")
	if len(v) != 3 {
		t.Skip("RESULT_PREVIEW not set")
	}
	raw, err := os.ReadFile(v[0])
	if err != nil {
		t.Fatal(err)
	}
	var b Result
	if err := json.Unmarshal(raw, &b); err != nil {
		t.Fatal(err)
	}
	out, err := LoadLobby(v[1]).ResultJPEG(b)
	if err != nil {
		t.Fatal(err)
	}
	os.WriteFile(filepath.Join(v[2], "result.jpg"), out, 0o644)
}

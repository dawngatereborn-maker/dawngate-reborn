package scoreboard

import (
	"bytes"
	"errors"
	"fmt"
	"image"
	"image/color"
	"image/jpeg"
	"image/png"
	"os"
	"path/filepath"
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
	for i, n := range [][2]int{{4, 5}, {1, 0}, {5, 5}} {
		b := lobbyOf(n[0], n[1])
		b.Line = fmt.Sprintf("The Dawngate · %d of 10 players", n[0]+n[1])
		icons, _ := filepath.Glob(filepath.Join(filepath.Dir(string(file)), "lobbyart", "avatars", "*.png"))
		k := 0
		for t := range b.Teams {
			for j := range b.Teams[t] {
				if k < len(icons) {
					raw, _ := os.ReadFile(icons[k])
					b.Teams[t][j].Icon, _, _ = image.Decode(bytes.NewReader(raw))
				}
				k++
			}
		}
		if i == 2 {
			b.Winner = 1
		}
		raw, err := r.JPEG(b)
		if err != nil {
			t.Fatal(err)
		}
		os.WriteFile(filepath.Join(string(out), fmt.Sprintf("lobby%d.jpg", i)), raw, 0o644)
	}
}

package main

import (
	"bytes"
	"image"
	"image/png"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"dawngate/server/internal/setup/dds"
	"dawngate/server/internal/setup/snap"
)

// A painted texture keeps the colour under a zero alpha (labsHero's alpha is a mask), and the old one's format.
func TestTexture(t *testing.T) {
	var b bytes.Buffer
	if err := png.Encode(&b, &image.NRGBA{Pix: bytes.Repeat([]byte{200, 100, 50, 0}, 32*32), Stride: 4 * 32, Rect: image.Rect(0, 0, 32, 32)}); err != nil {
		t.Fatal(err)
	}
	file := filepath.Join(t.TempDir(), "new.png")
	if err := os.WriteFile(file, b.Bytes(), 0o644); err != nil {
		t.Fatal(err)
	}
	old, err := dds.Encode(16, 16, make([]byte, 16*16*4), "dxt5", 0)
	if err != nil {
		t.Fatal(err)
	}
	got, err := texture(file, old)
	if err != nil {
		t.Fatal(err)
	}
	info, _ := dds.ReadInfo(got)
	w, h, px, err := dds.Decode(got)
	if err != nil || w != 32 || h != 32 || info.Format != "dxt5" || info.Mips < 2 {
		t.Fatalf("%d x %d %+v %v", w, h, info, err)
	}
	if px[0] < 190 || px[1] < 90 || px[2] < 40 || px[3] != 0 {
		t.Errorf("first pixel %v", px[:4])
	}
}

func TestFind(t *testing.T) {
	a, err := snap.Parse(snap.Pack([]snap.File{{Name: `Heroes\A\x.bmdl`}, {Name: "heroes/B/x.bmdl"}, {Name: "heroes/B/y.bmdl"}}))
	if err != nil {
		t.Fatal(err)
	}
	for p, want := range map[string]int{"heroes/a/X.bmdl": 0, "b/x.bmdl": 1, "y.bmdl": 2} {
		if i, err := find(a, p); err != nil || i != want {
			t.Errorf("%s: %d %v", p, i, err)
		}
	}
	for _, p := range []string{"x.bmdl", "z.bmdl"} {
		if _, err := find(a, p); err == nil {
			t.Errorf("%s was found", p)
		}
	}
}

func TestChangedEntriesOnly(t *testing.T) {
	a, err := snap.Parse(snap.Pack([]snap.File{{Name: "a/x.bmdl", Data: []byte("x")}, {Name: `a\y.dds`, Data: []byte("y")}}))
	if err != nil {
		t.Fatal(err)
	}
	got := changed(a, map[int][]byte{1: []byte("new")})
	if len(got) != 1 || got[0].Name != a.Entries[1].Name || string(got[0].Data) != "new" {
		t.Errorf("got %v", got)
	}
}

// The archive read is never the one written.
func TestKeepsTheArchive(t *testing.T) {
	p := filepath.Join(t.TempDir(), "a.snap")
	if err := os.WriteFile(p, snap.Pack([]snap.File{{Name: "a/x.bmdl", Data: []byte("x")}}), 0o644); err != nil {
		t.Fatal(err)
	}
	if err := run(&bytes.Buffer{}, []string{"import", p, "x.bmdl", "in.glb", p}); err == nil || !strings.Contains(err.Error(), "path of its own") {
		t.Errorf("got %v", err)
	}
}

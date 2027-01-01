package leafmips

import (
	"bytes"
	"crypto/sha256"
	"encoding/binary"
	"encoding/hex"
	"math"
	"os"
	"path/filepath"
	"testing"

	"dawngate/server/internal/setup/dds"
	"dawngate/server/internal/setup/snap"
)

// card is a made-up one-level DXT5 card: thin leaves of one colour on a fully transparent background of another.
func card(t *testing.T, size int) []byte {
	t.Helper()
	px := make([]byte, size*size*4)
	for y := 0; y < size; y++ {
		for x := 0; x < size; x++ {
			q := (y*size + x) * 4
			copy(px[q:], []byte{200, 0, 200, 0})
			if (x+y/2)%32 < 5 && y%64 < 48 {
				copy(px[q:], []byte{40, 160, 40, 255})
			}
		}
	}
	raw, err := dds.Encode(size, size, px, "dxt5", 1)
	if err != nil {
		t.Fatal(err)
	}
	return raw
}

// levels decodes every level of a DXT5 texture.
func levels(t *testing.T, raw []byte) (out [][]byte, sizes []int) {
	t.Helper()
	size, at := int(binary.LittleEndian.Uint32(raw[16:])), dds.Header
	for n := binary.LittleEndian.Uint32(raw[levelsOffset:]); n > 0; n-- {
		one := append([]byte(nil), raw[:dds.Header]...)
		binary.LittleEndian.PutUint32(one[12:], uint32(size))
		binary.LittleEndian.PutUint32(one[16:], uint32(size))
		one = append(one, raw[at:at+size*size]...)
		_, _, px, err := dds.Decode(one)
		if err != nil {
			t.Fatal(err)
		}
		out, sizes = append(out, px), append(sizes, size)
		at += size * size
		size /= 2
	}
	if at != len(raw) {
		t.Fatalf("the levels end at %d of %d bytes", at, len(raw))
	}
	return out, sizes
}

func shareOf(px []byte, size int) float64 {
	return drawn(size, size, func(i int) bool { return px[i*4+3] > 0 })
}

func checkTexture(t *testing.T, name string, kind Kind, before, after []byte) {
	t.Helper()
	// the full picture is the shipped one, byte for byte; only the level count in the header differs
	same := append([]byte(nil), after[:len(before)]...)
	copy(same[levelsOffset:levelsOffset+4], before[levelsOffset:levelsOffset+4])
	if !bytes.Equal(same, before) {
		t.Errorf("%s: the full picture changed", name)
	}
	px, sizes := levels(t, after)
	if last := sizes[len(sizes)-1]; last != smallest {
		t.Errorf("%s: the last level is %d wide", name, last)
	}
	if kind != Cutout {
		return
	}
	full := shareOf(px[0], sizes[0])
	for i := 1; i < len(px); i++ {
		// one dot of a small level can cover four places
		if got, slack := shareOf(px[i], sizes[i]), 0.01+3/float64(sizes[i]*sizes[i]); math.Abs(got-full) > slack {
			t.Errorf("%s, %d wide: leaves cover %.3f of the card, %.3f in the full picture", name, sizes[i], got, full)
		}
	}
}

func TestCutoutKeepsItsLeaves(t *testing.T) {
	before := card(t, 256)
	after, err := AddLevels(before, Cutout)
	if err != nil {
		t.Fatal(err)
	}
	checkTexture(t, "card", Cutout, before, after)
	px, sizes := levels(t, after)
	for i := range px {
		for q := 0; q < len(px[i]); q += 4 {
			if p := px[i][q : q+4]; i > 0 && p[3] > 0 && (p[0] > 70 || p[1] < 130) {
				t.Fatalf("%d wide: a visible dot has the background's colour %v", sizes[i], p)
			}
		}
	}
	// plain averaging makes the same leaves fatter: what Cutout is for
	plain, err := AddLevels(before, Plain)
	if err != nil {
		t.Fatal(err)
	}
	pp, _ := levels(t, plain)
	if a, b := shareOf(pp[3], sizes[3]), shareOf(px[3], sizes[3]); a < 1.3*b {
		t.Errorf("plain averaging covers %.3f, Cutout %.3f", a, b)
	}
}

func TestAddLevelsRefuses(t *testing.T) {
	good := card(t, 64)
	twice, err := AddLevels(good, Plain)
	if err != nil {
		t.Fatal(err)
	}
	dxt1 := append([]byte(nil), good...)
	copy(dxt1[0x54:], "DXT1")
	for name, raw := range map[string][]byte{"levels already": twice, "another format": dxt1, "cut": good[:len(good)-1],
		"empty": nil} {
		if _, err := AddLevels(raw, Cutout); err == nil {
			t.Errorf("%s: no error", name)
		}
	}
}

func TestBuild(t *testing.T) {
	files := []snap.File{{Name: "other.dds", Data: []byte("x")}}
	for _, x := range Plants {
		files = append(files, snap.File{Name: x.Path(), Data: card(t, 64)})
	}
	out, err := BuildPlants(snap.Pack(files))
	if err != nil {
		t.Fatal(err)
	}
	a, err := snap.Parse(out)
	if err != nil || len(a.Entries) != len(Plants) {
		t.Fatalf("%v, %d entries", err, len(a.Entries))
	}
	if _, err := BuildTrees(snap.Pack(files)); err == nil {
		t.Error("an archive without the textures gave no error")
	}
}

// TestGame854 builds both archives from the real files: DAWNGATE_854_DATA is a copy's game\Data.
func TestGame854(t *testing.T) {
	data := os.Getenv("DAWNGATE_854_DATA")
	if data == "" {
		t.Skip("DAWNGATE_854_DATA is not set")
	}
	for _, c := range []struct {
		source, want string
		list         []Texture
	}{{PlantsSource, Game854PlantsSHA256, Plants}, {TreesSource, Game854TreesSHA256, Trees}} {
		raw, err := os.ReadFile(filepath.Join(data, filepath.Base(c.source)))
		if err != nil {
			t.Fatal(err)
		}
		out, err := build(raw, c.list)
		if err != nil {
			t.Fatal(err)
		}
		if sum := sha256.Sum256(out); hex.EncodeToString(sum[:]) != c.want {
			t.Errorf("%s: %x, pinned %s", c.source, sum, c.want)
		}
		src, _ := snap.Parse(raw)
		made, err := snap.Parse(out)
		if err != nil {
			t.Fatal(err)
		}
		for i, e := range made.Entries {
			after, err := made.Read(e)
			if err != nil {
				t.Fatal(err)
			}
			for _, o := range src.Entries {
				if o.Name == e.Name {
					before, err := src.Read(o)
					if err != nil {
						t.Fatal(err)
					}
					checkTexture(t, e.Name, c.list[i].Kind, before, after)
				}
			}
		}
	}
}

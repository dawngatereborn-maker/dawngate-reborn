// Package leafmips gives the 16 leaf, grass and flower textures of the Anshavar maps that shipped with one size only
// their smaller distance versions (mip levels): two added archives in game\Data, both made at setup time from the
// copy's own build-854 files (EA's art can't ship).
//
// Nearly every other texture of the map has mip levels. For these 16 the DDS header's level count is 1, the client takes
// that count as it is (0x00B660A0 reads it, 0x00B93584 creates the texture with it; the driver isn't asked to make
// levels), so a tree far away reads single texels of the full picture and its leaves can flicker while the camera moves.
//
// The full picture stays exactly as shipped: only the header's level count changes, the smaller levels are appended.
//
//   - Cutout: a leaf is cut out of its card by its alpha, and the client's leaf shaders draw every dot that isn't fully
//     transparent (CompiledMaterials.package: clip( diffuseColors.a - ( 0.5 / 255.0 ) )). Plain averaging spreads a
//     little alpha around each leaf, so leaves would grow fatter with every level (EA's own leaf textures with levels
//     do). Here each level shows only its fullest dots, as many as make the drawn leaf cover the same share of the card
//     as the full picture does. The colour is averaged weighted by alpha, so the unseen background stays out of it.
//   - Plain: the ground texture and the one normal map are averaged as they are.
//
// The levels stop at 8 x 8: below that a few leaves can't be told from a full card.
//
// The match host doesn't need either file: it draws nothing.
package leafmips

import (
	"encoding/binary"
	"fmt"
	"math"
	"sort"
	"strings"

	"dawngate/server/internal/setup/dds"
	"dawngate/server/internal/setup/snap"
)

// The added files, in a copy, and the files they are made from. Each path is in one shipped archive only, and the
// archive that sorts last answers a path.
const (
	PlantsRel    = "game/Data/zz_LeafMips3.snap"
	TreesRel     = "game/Data/zz_LeafMips5.snap"
	PlantsSource = "game/Data/anshavar3.snap"
	TreesSource  = "game/Data/anshavar5.snap"
	dir          = "environments/anshavar/textures/"
	levelsOffset = 28 // the DDS header's level count
	smallest     = 8
	solid        = 128
)

// The files' SHA-256 when made from build 854's archives: the setup takes a file with this digest as current without
// building it.
const (
	Game854PlantsSHA256 = "eefc7a522ab6a1f17f3e4d13e7375c323c7af282a0ec316cf78928e4d70eeb20"
	Game854TreesSHA256  = "b53a688527ec9904313d27152588aab3b48a417b320ca3129fda988f15e4e9fb"
)

// Kind is how a texture's smaller levels are made.
type Kind int

const (
	Cutout Kind = iota
	Plain
)

// Texture is one picture that gets levels.
type Texture struct {
	Name string
	Kind Kind
}

// Path is the texture's path in its archive.
func (t Texture) Path() string { return dir + t.Name + ".dds" }

// Plants are anshavar3.snap's textures, Trees anshavar5.snap's.
var (
	Plants = []Texture{
		{"Foliage_PlantNFlowerSet01_D", Cutout},
		{"grass_seamless_01_D", Plain},
		{"GrassBlades01_Pastoral_D", Cutout},
		{"Leaves_Plant_Small_01_D", Cutout},
	}
	Trees = []Texture{
		{"Tree_FishCreepCamp_Leaves_D", Cutout},
		{"Tree_Forest_MagnoliaLeaves_D", Cutout},
		{"Tree_Forest_ShadowCard", Cutout},
		{"Tree_Forest_ShadowCard_2", Cutout},
		{"tree_mushroomcamp_02_D", Cutout},
		{"Tree_Pastoral_BirchLeaves_D", Cutout},
		{"Tree_Pastoral_BranchSparse2_D", Cutout},
		{"Tree_Pastoral_BranchSparse3_D", Cutout},
		{"Tree_Pastoral_EucalyptusLeaves_D", Cutout},
		{"Tree_Pastoral_EucalyptusLeaves_N", Plain},
		{"Tree_PastoralBirchLeaves_D", Cutout},
		{"TreeLeafMaple_D", Cutout},
	}
)

// BuildPlants makes zz_LeafMips3.snap from anshavar3.snap's bytes, BuildTrees zz_LeafMips5.snap from anshavar5.snap's.
func BuildPlants(source []byte) ([]byte, error) { return build(source, Plants) }
func BuildTrees(source []byte) ([]byte, error)  { return build(source, Trees) }

func build(source []byte, list []Texture) ([]byte, error) {
	a, err := snap.Parse(source)
	if err != nil {
		return nil, err
	}
	at := map[string]snap.Entry{}
	for _, e := range a.Entries {
		at[strings.ToLower(e.Name)] = e
	}
	files := make([]snap.File, 0, len(list))
	for _, t := range list {
		e, ok := at[strings.ToLower(t.Path())]
		if !ok {
			return nil, fmt.Errorf("leafmips: the archive has no %s", t.Path())
		}
		raw, err := a.Read(e)
		if err != nil {
			return nil, fmt.Errorf("leafmips: %s: %w", t.Path(), err)
		}
		out, err := AddLevels(raw, t.Kind)
		if err != nil {
			return nil, fmt.Errorf("leafmips: %s: %w", t.Path(), err)
		}
		files = append(files, snap.File{Name: e.Name, Data: out})
	}
	return snap.Pack(files), nil
}

// AddLevels returns a one-level DXT5 texture with its smaller levels appended. The full picture's bytes stay.
func AddLevels(raw []byte, kind Kind) ([]byte, error) {
	if len(raw) < dds.Header || string(raw[0x54:0x58]) != "DXT5" {
		return nil, fmt.Errorf("not a DXT5 texture")
	}
	if n := binary.LittleEndian.Uint32(raw[levelsOffset:]); n > 1 {
		return nil, fmt.Errorf("it has %d levels already", n)
	}
	w, h, px, err := dds.Decode(raw)
	if err != nil {
		return nil, err
	}
	if w&(w-1) != 0 || h&(h-1) != 0 || w < 2*smallest || h < 2*smallest || len(raw) != dds.Header+w*h {
		return nil, fmt.Errorf("unexpected size %d x %d, %d bytes", w, h, len(raw))
	}
	out := append([]byte(nil), raw...)
	l := newLevel(w, h, px)
	target := drawn(w, h, func(i int) bool { return px[i*4+3] > 0 })
	n := uint32(1)
	for min(l.w, l.h) > smallest {
		l = l.half()
		enc, err := dds.EncodeLevel(l.w, l.h, l.pixels(kind, target), "dxt5")
		if err != nil {
			return nil, err
		}
		out = append(out, enc...)
		n++
	}
	binary.LittleEndian.PutUint32(out[levelsOffset:], n)
	return out, nil
}

// level holds each texel's exact averages over the full picture: r, g, b, alpha, and r, g, b times alpha. They are
// sums of whole numbers divided by powers of two, so every machine gets the same file.
type level struct {
	w, h int
	v    [][7]float64
}

func newLevel(w, h int, px []byte) level {
	l := level{w, h, make([][7]float64, w*h)}
	for i := range l.v {
		r, g, b, a := float64(px[i*4]), float64(px[i*4+1]), float64(px[i*4+2]), float64(px[i*4+3])
		l.v[i] = [7]float64{r, g, b, a, r * a, g * a, b * a}
	}
	return l
}

func (l level) half() level {
	o := level{l.w / 2, l.h / 2, make([][7]float64, l.w/2*(l.h/2))}
	for y := 0; y < o.h; y++ {
		for x := 0; x < o.w; x++ {
			p := 2*y*l.w + 2*x
			for k := 0; k < 7; k++ {
				o.v[y*o.w+x][k] = (l.v[p][k] + l.v[p+1][k] + l.v[p+l.w][k] + l.v[p+l.w+1][k]) / 4
			}
		}
	}
	return o
}

// drawn is the share of a card that a leaf covers on screen: the card blends each place from the four dots around it, so
// a place is drawn when any of the four is visible.
func drawn(w, h int, visible func(i int) bool) float64 {
	n := 0
	for y := 0; y < h; y++ {
		for x := 0; x < w; x++ {
			r, d := (x+1)%w, (y+1)%h*w
			if visible(y*w+x) || visible(y*w+r) || visible(d+x) || visible(d+r) {
				n++
			}
		}
	}
	return float64(n) / float64(w*h)
}

// pixels are the level's RGBA bytes. target is the full picture's drawn share, which a Cutout level keeps.
func (l level) pixels(kind Kind, target float64) []byte {
	px := make([]byte, len(l.v)*4)
	for i, v := range l.v {
		c := [3]float64{v[0], v[1], v[2]}
		if kind == Cutout && v[3] > 0 {
			c = [3]float64{v[4] / v[3], v[5] / v[3], v[6] / v[3]}
		}
		for k := range c {
			px[i*4+k] = byte(math.Round(c[k]))
		}
		px[i*4+3] = byte(math.Round(v[3]))
	}
	if kind != Cutout {
		return px
	}
	order := make([]int, len(l.v)) // the fullest dot first
	for i := range order {
		order[i] = i
	}
	sort.SliceStable(order, func(a, b int) bool { return l.v[order[a]][3] > l.v[order[b]][3] })
	rank := make([]int, len(order))
	for r, i := range order {
		rank[i] = r
	}
	share := func(keep int) float64 { return drawn(l.w, l.h, func(i int) bool { return rank[i] < keep }) }
	keep := sort.Search(len(order), func(k int) bool { return share(k) >= target })
	if keep > 0 && target-share(keep-1) < share(keep)-target {
		keep--
	}
	for i := range rank {
		if rank[i] >= keep {
			px[i*4+3] = 0
		} else {
			px[i*4+3] = max(px[i*4+3], solid) // well away from the cut, also after the texture's compression
		}
	}
	return px
}

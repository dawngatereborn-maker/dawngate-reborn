package main

import (
	"bytes"
	"encoding/binary"
	"math"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"dawngate/server/internal/setup/bmdl"
	"dawngate/server/internal/setup/dds"
	"dawngate/server/internal/setup/snap"
)

func nd(typ string, kv ...any) *bmdl.Node {
	n := &bmdl.Node{Type: typ, F: map[string]any{}}
	for i := 0; i+1 < len(kv); i += 2 {
		n.F[kv[i].(string)] = kv[i+1]
	}
	return n
}

// strip is a made-up model: count unconnected squares side by side over the left half of the texture. Each square's
// two triangles have their own corners, as the game's buffers repeat a corner where its normal changes.
func strip(t *testing.T, count int, shader, hero string, glow float32) []byte {
	t.Helper()
	le := binary.LittleEndian
	u := func(v int) uint32 { return uint32(v) }
	decl := make([]byte, 24)
	decl[4] = 2                   // FLOAT3 position
	le.PutUint16(decl[10:], 12)   // FLOAT2 UV after it
	decl[12], decl[14] = 1, 4     //
	le.PutUint16(decl[16:], 0xFF) // end
	var vb, ib []byte
	for k := 0; k < count; k++ {
		left, right := 0.49*float32(k)/float32(count), 0.49*float32(k+1)/float32(count)
		for _, c := range [][2]float32{{left, 0}, {right, 0}, {right, 1}, {left, 0}, {right, 1}, {left, 1}} {
			ib = le.AppendUint16(ib, uint16(len(vb)/20))
			// a gap between the squares' places, so that they share no corner
			for _, v := range []float32{c[0] + float32(k), c[1], 0, c[0], c[1]} {
				vb = le.AppendUint32(vb, math.Float32bits(v))
			}
		}
	}
	bounds := make([]float32, 8)
	texs := []*bmdl.Node{}
	for _, s := range [][2]string{{"diffuseMap", "D"}, {"normalMap", "N"}, {"specularMap", "S"}} {
		path := "Heroes/" + hero + "/default/Textures/" + hero + "_" + s[1] + ".dds"
		texs = append(texs, nd("Texture", "slot", s[0], "slot_hash", bmdl.FNV1(s[0]), "path", path, "path_hash", bmdl.FNV1(path)))
	}
	mat := nd("Material", "shader", shader, "shader_hash", bmdl.FNV1(shader), "technique", "hlslShader1",
		"technique_hash", bmdl.FNV1("hlslShader1"), "flags", u(0), "param_count", u(0), "params", []*bmdl.Node{
			nd("Param", "name", "GlowLevel", "name_hash", bmdl.FNV1("GlowLevel"), "offset", u(0), "size", u(1))},
		"value_count", u(0), "values", []float32{glow}, "texture_count", u(0), "textures", texs,
		"stream_count", u(0), "streams", []*bmdl.Node{})
	n := 6 * count
	mesh := nd("Mesh", "bounds", bounds, "name", "strip", "name_hash", bmdl.FNV1("strip"), "material", u(0), "decl_count", u(2),
		"decl", decl, "vertices", vb, "indices", ib, "vertex_count", u(n), "index_count", u(n))
	sub := nd("Submesh", "bounds", bounds, "index_start", u(0), "index_count", u(n), "material", u(0), "palette", make([]uint32, 16))
	part := nd("Part", "bounds", bounds, "mesh", u(0), "submesh_count", u(0), "submeshes", []*bmdl.Node{sub})
	model := nd("Model", "bounds", bounds, "name", hero, "name_hash", bmdl.FNV1(hero), "material_count", u(0),
		"materials", []*bmdl.Node{mat}, "mesh_count", u(0), "meshes", []*bmdl.Node{mesh}, "part_count", u(0),
		"parts", []*bmdl.Node{part}, "unk_40", u(0))
	raw, err := bmdl.Write(&bmdl.Tree{Tag: "bmdl", Version: 4, Align: 4,
		Root: nd("Root", "model", model, "skeleton", nil, "anim_count", u(0), "anims", []*bmdl.Node{})})
	if err != nil {
		t.Fatal(err)
	}
	return raw
}

// halves is a 16 x 16 texture: px on the left half, which strip shows, white on the right.
func halves(t *testing.T, format string, px [4]byte) []byte {
	t.Helper()
	rgba := bytes.Repeat([]byte{255}, 16*16*4)
	for q := 0; q < 16*16; q++ {
		if q%16 < 8 {
			copy(rgba[4*q:], px[:])
		}
	}
	raw, err := dds.Encode(16, 16, rgba, format, 1)
	if err != nil {
		t.Fatal(err)
	}
	return raw
}

// archive holds one made-up Shaper with a smaller model and one of another material beside its body.
func archive(t *testing.T, dir, hero string, squares, clips int, glow float32, sharp byte, specular string) string {
	t.Helper()
	tex := "heroes/" + hero + "/default/textures/" + hero
	files := []snap.File{
		{Name: "heroes/" + hero + "/default/models/wolf.bmdl", Data: strip(t, 1, "labsHero", hero, glow)},
		{Name: "heroes/" + hero + "/default/models/" + hero + ".bmdl", Data: strip(t, squares, "labsHero", hero, glow)},
		{Name: "heroes/" + hero + "/default/models/vfx.bmdl", Data: strip(t, 40, "labsUnlit", hero, glow)},
		{Name: tex + "_D.dds", Data: halves(t, "argb", [4]byte{30, 60, 90, 8})},
		{Name: tex + "_N.dds", Data: halves(t, "argb", [4]byte{255, 128, sharp, 127})},
	}
	if specular != "" {
		files = append(files, snap.File{Name: tex + "_S.dds", Data: halves(t, specular, [4]byte{0, 0, 0, 0})})
	}
	for k := 0; k < clips; k++ {
		files = append(files, snap.File{Name: "heroes/" + hero + "/shared/animations/" + string(rune('a'+k)) + ".banim", Data: []byte("x")})
	}
	path := filepath.Join(dir, hero+".snap")
	if err := os.WriteFile(path, snap.Pack(files), 0o644); err != nil {
		t.Fatal(err)
	}
	return path
}

func value(list []measure, name string) float64 {
	for _, m := range list {
		if m.name == name {
			return m.value
		}
	}
	return math.NaN()
}

func TestShapers(t *testing.T) {
	a, err := snap.Open(archive(t, t.TempDir(), "Mossy", 4, 3, 0.5, 40, "dxt1"))
	if err != nil {
		t.Fatal(err)
	}
	list, err := shapers(a)
	if err != nil {
		t.Fatal(err)
	}
	if len(list) != 1 || list[0].hero != "mossy" || !strings.HasSuffix(list[0].model, "Mossy.bmdl") || len(list[0].materials) != 1 {
		t.Fatalf("found %+v", list)
	}
	for name, want := range map[string]float64{"triangles": 8, "texture islands": 4, "animations (shared and own)": 3} {
		if got := value(list[0].measures, name); got != want {
			t.Errorf("%s %v, want %v", name, got, want)
		}
	}
	m := list[0].materials[0]
	// the white right half, which no triangle shows, stays out of the averages
	for name, want := range map[string]float64{"diffuseMap width": 16, "colour brightness": 60, "glow mask (colour alpha)": 8,
		"highlight sharpness (normal blue)": 40, "normal x (alpha)": 127, "GlowLevel": 0.5} {
		if got := value(m.measures, name); got != want {
			t.Errorf("%s %v, want %v", name, got, want)
		}
	}
	if got := value(m.measures, "texture used, percent"); got != 50 {
		t.Errorf("texture used %v", got)
	}
	if len(m.notes) != 1 || !strings.Contains(m.notes[0], "no alpha") {
		t.Errorf("notes %q", m.notes)
	}
}

func TestRun(t *testing.T) {
	dir := t.TempDir()
	checked := archive(t, dir, "Mossy", 12, 1, 0.5, 99, "")
	archive(t, dir, "Rocky", 2, 4, 0.5, 20, "argb")
	archive(t, dir, "Sandy", 3, 6, 0.5, 40, "argb")
	var out bytes.Buffer
	if err := run(&out, []string{checked, filepath.Join(dir, "*.snap")}); err != nil {
		t.Fatal(err)
	}
	text := out.String()
	line := func(part string) string {
		for _, l := range strings.Split(text, "\n") {
			if strings.Contains(l, part) {
				return strings.Join(strings.Fields(l), " ")
			}
		}
		return ""
	}
	for part, want := range map[string]string{
		"References":          "References: 2 Shaper models", // the pattern holds the checked archive too
		"triangles":           "triangles 24 4 to 6 (2) HIGHER",
		"animations":          "animations (shared and own) 1 4 to 6 (2) LOWER",
		"highlight sharpness": "highlight sharpness (normal blue) 99 20 to 40 (2) HIGHER",
		"note":                "note: specularMap mossy_s.dds is not in this archive",
	} {
		if got := line(part); got != want {
			t.Errorf("%q, want %q", got, want)
		}
	}
	if line("GlowLevel") != "" {
		t.Error("a setting equal to every reference was listed")
	}
	if err := run(&out, []string{checked, checked}); err == nil {
		t.Error("a Shaper was compared with itself")
	}
	if err := run(&out, []string{checked, filepath.Join(dir, "none*.snap")}); err == nil {
		t.Error("a pattern without files was accepted")
	}
}

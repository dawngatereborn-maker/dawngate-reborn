package shapermodel

import (
	"bytes"
	"encoding/binary"
	"fmt"
	"math"
	"strings"
	"testing"

	"dawngate/server/internal/setup/bmdl"
	"dawngate/server/internal/setup/dds"
	"dawngate/server/internal/setup/glb"
)

func nd(typ string, kv ...any) *bmdl.Node {
	n := &bmdl.Node{Type: typ, F: map[string]any{}}
	for i := 0; i+1 < len(kv); i += 2 {
		n.F[kv[i].(string)] = kv[i+1]
	}
	return n
}

// madeUp is a model of two bones, two materials and two meshes: a wall of two triangles facing -y whose lower corners
// hang on the first bone and upper ones on the second, and a smaller one. With palettes the joints go through a
// palette naming the bones the other way round. side turns the tangents' sign.
func madeUp(t *testing.T, palettes bool, side float64) []byte {
	t.Helper()
	bounds := make([]float32, 8)
	bone := func(name string, parent int32, z float32) *bmdl.Node {
		return nd("Bone", "name", name, "name_hash", bmdl.FNV1(name), "parent", parent, "flags", uint32(0),
			"inverse_bind", []float32{1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, -z, 1}, "rotation", []float32{0, 0, 0, 1},
			"translation", []float32{0, 0, 0, 0}, "scale", []float32{1, 1, 1, 0})
	}
	var mats, meshes, parts []*bmdl.Node
	for i, name := range []string{"Body", "Needle"} {
		tex := `Heroes\Mossy\default\textures\` + name + "_D.dds"
		mats = append(mats, nd("Material", "shader", "labsHero", "shader_hash", bmdl.FNV1("labsHero"), "technique", "hlslShader1",
			"technique_hash", bmdl.FNV1("hlslShader1"), "flags", uint32(0), "param_count", uint32(0), "params", []*bmdl.Node{},
			"value_count", uint32(0), "values", []float32{}, "texture_count", uint32(1), "textures", []*bmdl.Node{
				nd("Texture", "slot", "diffuseMap", "slot_hash", bmdl.FNV1("diffuseMap"), "path", tex, "path_hash", bmdl.FNV1(tex))},
			"stream_count", uint32(0), "streams", []*bmdl.Node{}))
		size := 2 / float64(i+1)
		j := [2]int{0, 1}
		ref, palette := uint32(i), make([]uint32, 16)
		if palettes {
			j = [2]int{1, 0}
			ref |= 2 << 16
			palette[0] = 0xFFFF0001
		}
		var vb, ib []byte
		for _, c := range [][2]float64{{0, 0}, {1, 0}, {1, 1}, {0, 1}} { // u right, v down
			out := make([]byte, 32)
			encodeVertex([]float64{c[0] * size, 0, c[1] * 3, 0, -1, 0, 1, 0, 0, -side, c[0] / 2, 1 - c[1], 0, 0, 0, 0, 1 - 0.8*c[1], 0.8 * c[1], 0, 0},
				[4]int{j[0], j[1]}, out)
			vb = append(vb, out...)
		}
		for _, x := range []uint16{0, 1, 2, 0, 2, 3} {
			ib = binary.LittleEndian.AppendUint16(ib, x)
		}
		meshes = append(meshes, nd("Mesh", "bounds", bounds, "name", name, "name_hash", bmdl.FNV1(name), "material", uint32(0),
			"decl_count", uint32(6), "decl", heroDecl, "vertices", vb, "indices", ib, "vertex_count", uint32(4), "index_count", uint32(6)))
		sub := nd("Submesh", "bounds", bounds, "index_start", uint32(0), "index_count", uint32(6), "material", ref, "palette", palette)
		parts = append(parts, nd("Part", "bounds", bounds, "mesh", uint32(i), "submesh_count", uint32(1), "submeshes", []*bmdl.Node{sub}))
	}
	model := nd("Model", "bounds", bounds, "name", "mossy", "name_hash", bmdl.FNV1("mossy"), "material_count", uint32(2), "materials", mats,
		"mesh_count", uint32(2), "meshes", meshes, "part_count", uint32(2), "parts", parts, "unk_40", uint32(0))
	skeleton := nd("Skeleton", "bone_count", uint32(2), "count2", uint32(2), "bones", []*bmdl.Node{bone("hip", -1, 1), bone("head", 0, 2)})
	raw, err := bmdl.Write(&bmdl.Tree{Tag: "bmdl", Version: 4, Align: 4,
		Root: nd("Root", "model", model, "skeleton", skeleton, "anim_count", uint32(0), "anims", []*bmdl.Node{})})
	if err != nil {
		t.Fatal(err)
	}
	return raw
}

func export(t *testing.T, model []byte) []byte {
	t.Helper()
	b, err := Export(model, func(p string) ([]byte, error) {
		if !strings.HasSuffix(p, "Body_D.dds") {
			return nil, fmt.Errorf("none")
		}
		return dds.Encode(4, 4, bytes.Repeat([]byte{200, 100, 50, 9}, 16), "argb", 1)
	})
	if err != nil {
		t.Fatal(err)
	}
	return b
}

// corners are a model's triangle corners as text: place, normal, UV, and each bone's weight by name.
func corners(t *testing.T, raw []byte) []string {
	t.Helper()
	m, err := bmdl.Decode(raw)
	if err != nil {
		t.Fatal(err)
	}
	var out []string
	for _, p := range m.Parts {
		me := m.Meshes[p.Mesh]
		for _, s := range p.Submeshes {
			for _, v := range me.Indices[s.Start : s.Start+s.Count] {
				j, w, err := onSkeleton(me.Joints[v], me.Weights[v], s.Palette)
				if err != nil {
					t.Fatal(err)
				}
				weight := map[string]int{} // of 255
				for k := range j {
					weight[m.BoneNames[j[k]]] += int(math.Round(float64(w[k]) * 255))
				}
				out = append(out, fmt.Sprintf("%s %d %.3f %.2f %.4f %v", me.Name, s.Material, me.Positions[v], me.Normals[v], me.UVs[v], weight))
			}
		}
	}
	return out
}

func TestThereAndBack(t *testing.T) {
	for _, palettes := range []bool{false, true} {
		for _, side := range []float64{1, -1} {
			model := madeUp(t, palettes, side)
			got, rep, err := Import(model, export(t, model), false)
			if err != nil {
				t.Fatal(err)
			}
			a, b := corners(t, model), corners(t, got)
			if strings.Join(a, "\n") != strings.Join(b, "\n") {
				t.Errorf("palettes %v: was\n%s\nis\n%s", palettes, strings.Join(a, "\n"), strings.Join(b, "\n"))
			}
			if rep.Vertices != 8 || rep.Triangles != 4 || rep.NoArea != 0 || rep.New != nil || rep.Gone != nil || (len(rep.GreenDown) == 2) != (side < 0) {
				t.Errorf("report %+v", rep)
			}
			sign := func(raw []byte) byte {
				tree, _ := bmdl.Parse(raw)
				return tree.Root.F["model"].(*bmdl.Node).F["meshes"].([]*bmdl.Node)[0].F["vertices"].([]byte)[19]
			}
			if sign(got) != sign(model) {
				t.Errorf("side %v: the tangents' sign turned, so the normal map's relief too", side)
			}
			if got, _, err = Import(model, export(t, model), true); err != nil || sign(got) != sign(madeUp(t, palettes, 1)) {
				t.Errorf("side %v: not turned to Waystone's side (%v)", side, err)
			}
			m, _ := bmdl.Decode(got)
			if b := m.Bounds; b[0] != 1 || b[2] != 1.5 || b[4] != 1 || b[6] != 1.5 || math.Abs(float64(b[7]-3.25)) > 1e-6 {
				t.Errorf("bounds %v", b)
			}
		}
	}
}

func TestExportForBlender(t *testing.T) {
	f, err := glb.Read(export(t, madeUp(t, true, 1)), glb.Limits{})
	if err != nil {
		t.Fatal(err)
	}
	// the head stands at 2 along glTF's up axis, y
	if w := f.World(1); f.Nodes[1].Name != "head" || f.Nodes[1].Parent != 0 || w[12] != 0 || w[13] != 2 || w[14] != 0 {
		t.Errorf("head %+v at %v", f.Nodes[1], w[12:15])
	}
	if len(f.Meshes) != 2 || len(f.Images) != 1 || f.Materials[0].Name != "Body_D.dds" || f.Materials[0].Image != 0 || f.Materials[1].Image != -1 {
		t.Errorf("%d meshes, %d images, materials %+v", len(f.Meshes), len(f.Images), f.Materials)
	}
}

// edited is madeUp's .glb after a change to its file's model.
func edited(t *testing.T, change func(m *glb.Model)) []byte {
	t.Helper()
	f, err := glb.Read(export(t, madeUp(t, false, 1)), glb.Limits{})
	if err != nil {
		t.Fatal(err)
	}
	m := &glb.Model{}
	for i, j := range f.Skins[0].Joints {
		m.Joints = append(m.Joints, glb.Joint{Name: f.Nodes[j].Name, Parent: f.Nodes[j].Parent, Local: f.Nodes[j].Local, InverseBind: f.Skins[0].InverseBind[i]})
	}
	for _, me := range f.Meshes {
		p := me.Prims[0]
		o := glb.OutPrim{Positions: p.Positions, Normals: p.Normals, UVs: p.UVs, Weights: p.Weights, Indices: p.Indices, Image: -1,
			Material: f.Materials[p.Material].Name}
		for _, j := range p.Joints {
			o.Joints = append(o.Joints, [4]uint8{uint8(j[0]), uint8(j[1])})
		}
		m.Meshes = append(m.Meshes, glb.OutMesh{Name: me.Name, Prims: []glb.OutPrim{o}})
	}
	change(m)
	b, err := glb.Write(m)
	if err != nil {
		t.Fatal(err)
	}
	return b
}

func TestEdited(t *testing.T) {
	model := madeUp(t, false, 1)
	got, rep, err := Import(model, edited(t, func(m *glb.Model) {
		m.Meshes[0].Name, m.Meshes[0].Prims[0].Material = "Body.001", "body_d.dds.002" // Blender's copies
		m.Meshes[1].Name = "Scarf"
		p := &m.Meshes[1].Prims[0]
		p.Indices = append(p.Indices, 1, 1, 2)
		p.Positions[2][1] = 7
	}), false)
	if err != nil {
		t.Fatal(err)
	}
	m, err := bmdl.Decode(got)
	if err != nil {
		t.Fatal(err)
	}
	if len(m.Meshes) != 2 || m.Meshes[0].Name != "Body" || m.Meshes[1].Name != "Scarf" || m.Parts[1].Submeshes[0].Material != 1 || m.Bones != 2 {
		t.Errorf("built %+v", m)
	}
	if p := m.Meshes[1].Positions[2]; p[2] != 7 { // glTF's y is the game's z
		t.Errorf("the moved corner is at %v", p)
	}
	if rep.NoArea != 1 || len(rep.New) != 1 || rep.New[0] != "Scarf" || len(rep.Gone) != 1 || rep.Gone[0] != "Needle" {
		t.Errorf("report %+v", rep)
	}
	for want, change := range map[string]func(m *glb.Model){
		"isn't the shaper's": func(m *glb.Model) { m.Joints[1].Name = "tail" },
		"no material":        func(m *glb.Model) { m.Meshes[0].Prims[0].Material = "Material" },
		"bind pose":          func(m *glb.Model) { m.Joints[0].Local[12] += 0.1 },
		"weights sum":        func(m *glb.Model) { m.Meshes[0].Prims[0].Weights[0] = [4]float32{0.5} },
		"no UV map":          func(m *glb.Model) { m.Meshes[0].Prims[0].UVs = nil },
		"outside -1..1":      func(m *glb.Model) { m.Meshes[0].Prims[0].UVs[0][0] = 1.5 },
		"no triangle":        func(m *glb.Model) { m.Meshes[0].Prims[0].Indices = []uint32{0, 0, 1} },
	} {
		if _, _, err := Import(model, edited(t, change), false); err == nil || !strings.Contains(err.Error(), want) {
			t.Errorf("want an error with %q, got %v", want, err)
		}
	}
}

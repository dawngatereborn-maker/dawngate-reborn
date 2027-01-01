// Package shapermodel takes a Shaper's model out of the game and back: Export writes a .bmdl as a .glb (glTF binary,
// which Blender opens) with its skeleton, weights and colour textures, Import puts the meshes of an edited .glb in the
// place of the model's own. The skeleton, the materials and so every animation stay the model's.
//
// Based on OpenDawngateServer (https://github.com/Aisoga/OpenDawngateServer, commit 4b13cf3,
// server/internal/setup/skins: geo.go, parts.go, export.go), by Aisora, GNU AGPL v3, the same licence as this
// repository's. Theirs adds pieces to a model; Import here replaces the model's meshes.
package shapermodel

import (
	"bytes"
	"encoding/binary"
	"fmt"
	"image"
	"image/png"
	"math"
	"path"
	"regexp"
	"sort"
	"strings"

	"dawngate/server/internal/setup/bmdl"
	"dawngate/server/internal/setup/dds"
	"dawngate/server/internal/setup/glb"
)

// maxPalette is the most bones a shipped palette holds; a mesh without a palette reaches the shader's 64.
const (
	maxPalette = 63
	maxBones   = 64
)

// The two vertex layouts the shipped hero bodies have: position FLOAT3, normal and tangent UBYTE4N, UV SHORT2N (32
// bytes) or FLOAT2 (36), weights UBYTE4N, joints UBYTE4.
var (
	heroDecl = []byte{
		0, 0, 0, 0, 2, 0, 0, 0, 0, 0, 12, 0, 8, 0, 1, 0, 0, 0, 16, 0, 8, 0, 2, 0, 0, 0, 20, 0, 9, 0, 4, 0,
		0, 0, 24, 0, 8, 0, 6, 0, 0, 0, 28, 0, 5, 0, 7, 0, 255, 0, 0, 0, 0, 0, 0, 0}
	heroDeclF2 = []byte{
		0, 0, 0, 0, 2, 0, 0, 0, 0, 0, 12, 0, 8, 0, 1, 0, 0, 0, 16, 0, 8, 0, 2, 0, 0, 0, 20, 0, 1, 0, 4, 0,
		0, 0, 28, 0, 8, 0, 6, 0, 0, 0, 32, 0, 5, 0, 7, 0, 255, 0, 0, 0, 0, 0, 0, 0}
)

func encodePNG(w, h int, px []byte) ([]byte, error) {
	var b bytes.Buffer
	err := png.Encode(&b, &image.NRGBA{Pix: px, Stride: 4 * w, Rect: image.Rect(0, 0, w, h)})
	return b.Bytes(), err
}

// materialName is a material's name in the .glb: its diffuse texture's file name, by which Import finds it again (with
// the material's number when an earlier material has the same texture).
func materialName(m *bmdl.Model, mat int) string {
	diffuse := func(i int) string {
		for _, t := range m.Materials[i].Textures {
			if t.Slot == "diffuseMap" {
				return path.Base(strings.ReplaceAll(t.Path, `\`, "/"))
			}
		}
		return ""
	}
	if mat >= len(m.Materials) || diffuse(mat) == "" {
		return fmt.Sprintf("material%d", mat)
	}
	for i := 0; i < mat; i++ {
		if strings.EqualFold(diffuse(i), diffuse(mat)) {
			return fmt.Sprintf("%s#%d", diffuse(mat), mat)
		}
	}
	return diffuse(mat)
}

// onSkeleton is a vertex's joints as skeleton indices, its unused ones 0.
func onSkeleton(j [4]uint8, w [4]float32, palette []uint8) ([4]uint8, [4]float32, error) {
	for k := range j {
		switch {
		case w[k] == 0:
			j[k] = 0
		case palette == nil:
		case int(j[k]) < len(palette):
			j[k] = palette[j[k]]
		default:
			return j, w, fmt.Errorf("a vertex's joint %d past its palette of %d", j[k], len(palette))
		}
	}
	return j, w, nil
}

// joints are a skeleton's joints for glb.Write: each bone's local matrix in its bind pose (glTF space) and its
// inverse bind matrix, the game's own (moved to glTF's axes, exact). A mesh skinned to them stands as the shaper
// does in the game's model space.
func joints(sk *Skeleton, tree *bmdl.Tree) ([]glb.Joint, error) {
	skn, _ := tree.Root.F["skeleton"].(*bmdl.Node)
	bones, _ := skn.F["bones"].([]*bmdl.Node)
	out := make([]glb.Joint, len(sk.Names))
	for i := range sk.Names {
		local := sk.Bind[i]
		if p := sk.Parent[i]; p >= 0 {
			ip, ok := invert(sk.Bind[p])
			if !ok {
				return nil, fmt.Errorf("bone %s's bind pose can't be inverted", sk.Names[p])
			}
			local = glb.Mul(ip, local)
		}
		ib, _ := bones[i].F["inverse_bind"].([]float32)
		var m [16]float64
		for k, x := range ib {
			m[k] = float64(x)
		}
		out[i] = glb.Joint{Name: sk.Names[i], Parent: sk.Parent[i], Local: local,
			InverseBind: glb.Mul(glb.Mul(toGL, m), fromGL)}
	}
	return out, nil
}

func glVec(p [3]float32) [3]float32 { return [3]float32{p[0], p[2], -p[1]} }

// Export writes a .bmdl as a .glb: every mesh, one primitive per submesh with its material's diffuse map embedded as
// PNG, skinned to the whole skeleton in its bind pose. read returns a texture's .dds by its path in the model; a
// texture it has an error for is left out.
func Export(model []byte, read func(path string) ([]byte, error)) ([]byte, error) {
	tree, err := bmdl.Parse(model)
	if err != nil {
		return nil, err
	}
	dm, err := bmdl.Decode(model)
	if err != nil {
		return nil, err
	}
	sk, err := skeletonOf(tree)
	if err != nil {
		return nil, err
	}
	js, err := joints(sk, tree)
	if err != nil {
		return nil, err
	}
	m := &glb.Model{Generator: "Dawngate Reborn shapermodel", Joints: js}
	images := map[string]int{}
	image := func(mat int) (int, error) {
		if mat < 0 || mat >= len(dm.Materials) {
			return -1, nil
		}
		for _, t := range dm.Materials[mat].Textures {
			if t.Slot != "diffuseMap" {
				continue
			}
			if i, ok := images[t.Path]; ok {
				return i, nil
			}
			src, err := read(t.Path)
			if err != nil {
				return -1, nil // a texture outside the hero's archive: the primitive goes without
			}
			w, h, px, err := dds.Decode(src)
			if err != nil {
				return -1, fmt.Errorf("%s: %w", t.Path, err)
			}
			b, err := encodePNG(w, h, px)
			if err != nil {
				return -1, err
			}
			m.Images = append(m.Images, b)
			images[t.Path] = len(m.Images) - 1
			return len(m.Images) - 1, nil
		}
		return -1, nil
	}
	for mi, me := range dm.Meshes {
		out := glb.OutMesh{Name: me.Name}
		for _, pt := range dm.Parts {
			if pt.Mesh != mi {
				continue
			}
			for _, s := range pt.Submeshes {
				remap := map[uint16]uint32{}
				var p glb.OutPrim
				for q := s.Start; q < s.Start+s.Count; q++ {
					v := me.Indices[q]
					k, ok := remap[v]
					if !ok {
						k = uint32(len(p.Positions))
						remap[v] = k
						p.Positions = append(p.Positions, glVec(me.Positions[v]))
						if me.Normals != nil {
							p.Normals = append(p.Normals, glVec(me.Normals[v]))
						}
						if me.UVs != nil {
							p.UVs = append(p.UVs, me.UVs[v])
						}
						var j [4]uint8
						var w [4]float32
						if me.Joints != nil && me.Weights != nil {
							if j, w, err = onSkeleton(me.Joints[v], me.Weights[v], s.Palette); err != nil {
								return nil, fmt.Errorf("mesh %s: %v", me.Name, err)
							}
						}
						if sum := w[0] + w[1] + w[2] + w[3]; sum > 0 { // the shipped bytes sum to 250..255: glTF's sum to 1
							for k := range w {
								w[k] /= sum
							}
						} else {
							w = [4]float32{1}
						}
						p.Joints = append(p.Joints, j)
						p.Weights = append(p.Weights, w)
					}
					p.Indices = append(p.Indices, k)
				}
				mat := s.Material
				if p.Image, err = image(mat); err != nil {
					return nil, err
				}
				p.Material = materialName(dm, mat)
				out.Prims = append(out.Prims, p)
			}
		}
		if len(out.Prims) > 0 {
			m.Meshes = append(m.Meshes, out)
		}
	}
	return glb.Write(m)
}

// piece is one primitive of a .glb in the game's model space: its mesh's name, its material's, and per vertex 20
// numbers: position, normal, tangent and its sign, UV, four skeleton indices and their weights.
type piece struct {
	mesh, material string
	vertices       [][]float64
	triangles      [][3]int
	noArea         int // triangles left out because they had no area
}

// readPieces reads a .glb's skinned meshes, posed at the file's rest pose, which must be the model's bind pose.
func readPieces(raw []byte, sk *Skeleton) ([]piece, error) {
	f, err := glb.Read(raw, glb.Limits{})
	if err != nil {
		return nil, err
	}
	var out []piece
	worlds := make([][16]float64, len(f.Nodes))
	for i := range f.Nodes {
		worlds[i] = f.World(i)
	}
	meshes := 0
	for ni, n := range f.Nodes {
		if n.Mesh < 0 {
			continue
		}
		meshes++
		me := f.Meshes[n.Mesh]
		label := me.Name
		if label == "" {
			label = n.Name
		}
		if n.Skin < 0 {
			return nil, fmt.Errorf("mesh %q (node %d) isn't skinned: give it an Armature modifier on the shaper's armature and vertex groups named as its bones", label, ni)
		}
		skin := f.Skins[n.Skin]
		// each joint: its bone name, its skinning matrix at rest (world times inverse bind)
		jm := make([][16]float64, len(skin.Joints))
		names := make([]string, len(skin.Joints))
		rest := true
		for k, j := range skin.Joints {
			jm[k] = glb.Mul(worlds[j], skin.InverseBind[k])
			names[k] = f.Nodes[j].Name
			rest = rest && nearIdentity(jm[k], 1e-5)
		}
		checked := map[int]bool{}
		for pi, p := range me.Prims {
			where := fmt.Sprintf("mesh %q primitive %d", label, pi)
			if p.Joints == nil {
				return nil, fmt.Errorf("%s has no joints and weights: skin it to the shaper's armature", where)
			}
			if p.MoreInfluences {
				return nil, fmt.Errorf("%s has more than four bone influences per vertex: limit them to 4 (the game's count) and normalise", where)
			}
			if p.UVs == nil {
				return nil, fmt.Errorf("%s has no UV map", where)
			}
			nv := len(p.Positions)
			pc := piece{mesh: label, vertices: make([][]float64, nv)}
			pos := make([][3]float64, nv)
			nrm := make([][3]float64, nv)
			var joints [][4]int
			var weights [][4]float64
			var blend [][16]float64 // each vertex's skinning matrix at rest when the file's bind shape isn't its rest
			if !rest {
				blend = make([][16]float64, nv)
			}
			for v := 0; v < nv; v++ {
				var jw [4]int
				var ww [4]float64
				sum := 0.0
				m := [16]float64{}
				for k := 0; k < 4; k++ {
					w := float64(p.Weights[v][k])
					if w < 0 {
						return nil, fmt.Errorf("%s vertex %d: a negative weight", where, v)
					}
					if w == 0 {
						continue
					}
					j := int(p.Joints[v][k])
					if j >= len(skin.Joints) {
						return nil, fmt.Errorf("%s vertex %d: joint %d of %d", where, v, j, len(skin.Joints))
					}
					name := names[j]
					bi := sk.index(name)
					if !checked[j] {
						if bi < 0 {
							return nil, fmt.Errorf("%s: the bone %q isn't the shaper's (vertex groups must be named as the armature's bones; the export writes it)", where, name)
						}
						// the joint's head where the shaper's bone is in its bind pose
						a, b := worlds[skin.Joints[j]], sk.Bind[bi]
						if d := math.Hypot(math.Hypot(a[12]-b[12], a[13]-b[13]), a[14]-b[14]); d > 2e-3 {
							return nil, fmt.Errorf("the joint %q's rest position is %.3f off the shaper's bind pose: keep the armature as the export wrote it (not moved, rotated, scaled or re-posed in its rest pose)", name, d)
						}
						checked[j] = true
					}
					merged := false
					for q := 0; q < 4; q++ {
						if ww[q] > 0 && jw[q] == bi {
							ww[q] += w
							merged = true
						}
					}
					if !merged {
						for q := 0; q < 4; q++ {
							if ww[q] == 0 {
								jw[q], ww[q] = bi, w
								break
							}
						}
					}
					sum += w
					for e := range m {
						m[e] += w * jm[j][e]
					}
				}
				if sum == 0 {
					return nil, fmt.Errorf("%s vertex %d is weighted to no bone", where, v)
				}
				if math.Abs(sum-1) > 0.01 {
					return nil, fmt.Errorf("%s vertex %d: the weights sum to %.4f (normalise them to 1)", where, v, sum)
				}
				p3 := [3]float64{float64(p.Positions[v][0]), float64(p.Positions[v][1]), float64(p.Positions[v][2])}
				if !finite3(p3) {
					return nil, fmt.Errorf("%s vertex %d: a coordinate isn't a number", where, v)
				}
				if !rest {
					for e := range m {
						m[e] /= sum
					}
					p3 = apply(m, p3, 1)
					blend[v] = m
				}
				pos[v] = gamePoint(p3)
				if p.Normals != nil {
					n3 := [3]float64{float64(p.Normals[v][0]), float64(p.Normals[v][1]), float64(p.Normals[v][2])}
					if !rest {
						n3 = apply(m, n3, 0)
					}
					nrm[v] = gamePoint(n3)
				}
				joints = append(joints, jw)
				weights = append(weights, ww)
			}
			tris := make([][3]int, len(p.Indices)/3)
			for t := range tris {
				tris[t] = [3]int{int(p.Indices[3*t]), int(p.Indices[3*t+1]), int(p.Indices[3*t+2])}
			}
			if p.Normals == nil {
				nrm = smoothNormals(pos, tris)
			}
			uv := make([][2]float64, nv)
			for v := range uv {
				uv[v] = [2]float64{float64(p.UVs[v][0]), float64(p.UVs[v][1])}
			}
			var tan [][3]float64
			var sign []float64
			if p.Tangents != nil {
				tan, sign = make([][3]float64, nv), make([]float64, nv)
				for v := range tan {
					t3 := [3]float64{float64(p.Tangents[v][0]), float64(p.Tangents[v][1]), float64(p.Tangents[v][2])}
					if !rest {
						t3 = apply(blend[v], t3, 0)
					}
					tan[v] = gamePoint(t3)
					if !rest {
						tan[v] = tangentAt(tan[v], norm3(nrm[v]))
					}
					sign[v] = 1
					if p.Tangents[v][3] < 0 {
						sign[v] = -1
					}
				}
			} else {
				tan, sign = tangents(pos, nrm, uv, tris)
			}
			for v := 0; v < nv; v++ {
				x := make([]float64, 20)
				copy(x[0:3], pos[v][:])
				copy(x[3:6], nrm[v][:])
				copy(x[6:9], tan[v][:])
				x[9] = sign[v]
				x[10], x[11] = uv[v][0], uv[v][1]
				for k := 0; k < 4; k++ {
					x[12+k] = float64(joints[v][k])
					x[16+k] = weights[v][k]
				}
				pc.vertices[v] = x
			}
			for _, t := range tris { // a triangle without area draws nothing and has no tangent
				c := cross3(sub3(pos[t[1]], pos[t[0]]), sub3(pos[t[2]], pos[t[0]]))
				if dot3(c, c) > 0 {
					pc.triangles = append(pc.triangles, t)
				} else {
					pc.noArea++
				}
			}
			if p.Material >= 0 {
				pc.material = f.Materials[p.Material].Name
			}
			out = append(out, pc)
		}
	}
	if meshes == 0 {
		return nil, fmt.Errorf("no mesh in the file")
	}
	return out, nil
}

// copySuffix is what Blender adds to a name it already has.
var copySuffix = regexp.MustCompile(`\.\d{3}$`)

// Report is what Import did.
type Report struct {
	Vertices, Triangles int
	NoArea              int      // triangles left out because they had no area
	New, Gone           []string // meshes the model didn't have, and its meshes the file doesn't have
	GreenDown           []string // meshes whose normal maps have green pointing down the picture, against Waystone's
	FaceShapes          bool     // the model's blend shapes were dropped: they belong to the old vertices
}

// Import returns the .bmdl with its meshes replaced by the .glb's. Each mesh keeps its name from the file; a material is
// found by its name (materialName), so the file's own textures and colours are not taken.
//
// Waystone's normal maps have green pointing up the picture, as Blender bakes them. A mesh whose tangents say that its
// maps are the other way round (Report.GreenDown; Rezen's) keeps that, so that its maps still fit, unless greenUp is
// set: for new maps baked like Waystone's.
func Import(model, file []byte, greenUp bool) ([]byte, *Report, error) {
	tree, err := bmdl.Parse(model)
	if err != nil {
		return nil, nil, err
	}
	dm, err := bmdl.Decode(model)
	if err != nil {
		return nil, nil, err
	}
	sk, err := skeletonOf(tree)
	if err != nil {
		return nil, nil, err
	}
	pieces, err := readPieces(file, sk)
	if err != nil {
		return nil, nil, err
	}
	mn := tree.Root.F["model"].(*bmdl.Node) // Decode checked it
	old, _ := mn.F["meshes"].([]*bmdl.Node)
	if len(old) == 0 {
		return nil, nil, fmt.Errorf("the model has no mesh to take the vertex layout from")
	}
	palettes := false
	for _, p := range dm.Parts {
		for _, s := range p.Submeshes {
			palettes = palettes || s.Palette != nil
		}
	}
	if !palettes && len(sk.Names) > maxBones {
		return nil, nil, fmt.Errorf("%d bones without palettes (the shader takes %d)", len(sk.Names), maxBones)
	}
	materials := map[string]int{}
	var known []string
	for i := range dm.Materials {
		n := materialName(dm, i)
		materials[strings.ToLower(n)] = i
		known = append(known, n)
	}

	rep := &Report{}
	byName := map[string][]piece{}
	var names []string
	for _, p := range pieces {
		n := p.mesh
		if old := copySuffix.ReplaceAllString(n, ""); named(dm, n) < 0 && named(dm, old) >= 0 {
			n = old
		}
		if byName[n] == nil {
			names = append(names, n)
		}
		byName[n] = append(byName[n], p)
	}
	// the model's own order, then the new ones in the file's
	sort.SliceStable(names, func(i, j int) bool {
		a, b := named(dm, names[i]), named(dm, names[j])
		return a >= 0 && (b < 0 || a < b)
	})
	for _, me := range dm.Meshes {
		if byName[me.Name] == nil {
			rep.Gone = append(rep.Gone, me.Name)
		}
	}
	var meshes, parts []*bmdl.Node
	all := emptyBox()
	for _, name := range names {
		from := old[0]
		if k := named(dm, name); k >= 0 {
			from = old[k]
		} else {
			rep.New = append(rep.New, name)
		}
		me := from.Clone()
		stride := 0
		switch d, _ := me.F["decl"].([]byte); {
		case bytes.Equal(d, heroDecl):
			stride = 32
		case bytes.Equal(d, heroDeclF2):
			stride = 36
		default:
			return nil, nil, fmt.Errorf("mesh %s: its vertex layout isn't a hero body's", name)
		}
		side := 1.0
		if k := max(named(dm, name), 0); greenDown(&dm.Meshes[k], from, stride) {
			rep.GreenDown = append(rep.GreenDown, name)
			if !greenUp {
				side = -1
			}
		}
		var vb, ib []byte
		var subs []*bmdl.Node
		n, box := 0, emptyBox()
		for _, p := range byName[name] {
			mat, ok := materials[strings.ToLower(p.material)]
			if !ok {
				mat, ok = materials[strings.ToLower(copySuffix.ReplaceAllString(p.material, ""))]
			}
			if !ok {
				return nil, nil, fmt.Errorf("mesh %s: the model has no material %q; it has %s", name, p.material, strings.Join(known, ", "))
			}
			rep.NoArea += p.noArea
			if len(p.triangles) == 0 {
				return nil, nil, fmt.Errorf("mesh %s: no triangle with an area in material %q", name, p.material)
			}
			ref, palette := uint32(mat), make([]uint32, 16)
			slot := func(bone int) int { return bone }
			if palettes {
				used, err := bonesOf(p)
				if err != nil {
					return nil, nil, fmt.Errorf("mesh %s: %v", name, err)
				}
				at := map[int]int{}
				for k := 0; k < 64; k++ { // a byte per bone, 0xFF after the last; the count in the reference's high half
					b := 0xFF
					if k < len(used) {
						b = used[k]
						at[b] = k
					}
					palette[k/4] |= uint32(b) << (8 * (k % 4))
				}
				ref |= uint32(len(used)) << 16
				slot = func(bone int) int { return at[bone] } // an unweighted joint: the first
			}
			sub, start := emptyBox(), len(ib)/2
			for v, x := range p.vertices {
				if stride == 32 && (math.Abs(x[10]) > 1 || math.Abs(x[11]) > 1) {
					return nil, nil, fmt.Errorf("mesh %s vertex %d: UV %.3f, %.3f outside -1..1, all this model's layout holds", name, v, x[10], x[11])
				}
				var j [4]int
				for k := range j {
					j[k] = slot(int(x[12+k]))
				}
				x[9] *= side
				out := make([]byte, stride)
				encodeVertex(x, j, out)
				vb = append(vb, out...)
				sub.add(x)
			}
			for _, t := range p.triangles {
				for _, v := range t {
					ib = binary.LittleEndian.AppendUint16(ib, uint16(n+v))
				}
			}
			n += len(p.vertices)
			if n > 1<<16 {
				return nil, nil, fmt.Errorf("mesh %s: %d vertices or more, a mesh holds %d: split it", name, n, 1<<16)
			}
			subs = append(subs, &bmdl.Node{Type: "Submesh", F: map[string]any{"bounds": sub.record(), "index_start": uint32(start),
				"index_count": uint32(len(ib)/2 - start), "material": ref, "palette": palette}})
			box.join(sub)
			rep.Triangles += len(p.triangles)
		}
		rep.Vertices += n
		me.F["name"], me.F["name_hash"] = name, bmdl.FNV1(name)
		me.F["vertices"], me.F["vertex_count"] = vb, uint32(n)
		me.F["indices"], me.F["index_count"] = ib, uint32(len(ib)/2)
		me.F["bounds"] = box.record()
		if n, _ := me.F["target_count"].(uint32); n > 0 { // version 5 models only
			me.F["target_count"], me.F["targets"] = uint32(0), nil
			rep.FaceShapes = true
		}
		all.join(box)
		whole := box
		whole.add([]float64{0, 0, 0}) // a shipped part's bounds hold the origin
		parts = append(parts, &bmdl.Node{Type: "Part", F: map[string]any{"bounds": whole.record(), "mesh": uint32(len(meshes)),
			"submesh_count": uint32(len(subs)), "submeshes": subs}})
		meshes = append(meshes, me)
	}
	mn.F["meshes"], mn.F["mesh_count"] = meshes, uint32(len(meshes))
	mn.F["parts"], mn.F["part_count"] = parts, uint32(len(parts))
	mn.F["bounds"] = all.record()
	out, err := bmdl.Write(tree)
	if err != nil {
		return nil, nil, err
	}
	if _, err := bmdl.Decode(out); err != nil {
		return nil, nil, fmt.Errorf("the built model doesn't read back: %v", err)
	}
	return out, rep, nil
}

// greenDown says whether most of a mesh's stored tangent signs are the opposite of what its UVs give for a normal map
// with green up (Waystone's bodies agree in 97 to 98 vertices of 100).
func greenDown(me *bmdl.Mesh, node *bmdl.Node, stride int) bool {
	vb, _ := node.F["vertices"].([]byte)
	n := len(me.Positions)
	if me.Normals == nil || me.UVs == nil || len(vb) < n*stride {
		return false
	}
	pos, nrm, uv := make([][3]float64, n), make([][3]float64, n), make([][2]float64, n)
	for v := range pos {
		for k := range pos[v] {
			pos[v][k], nrm[v][k] = float64(me.Positions[v][k]), float64(me.Normals[v][k])
		}
		uv[v] = [2]float64{float64(me.UVs[v][0]), float64(me.UVs[v][1])}
	}
	tris := make([][3]int, len(me.Indices)/3)
	for t := range tris {
		tris[t] = [3]int{int(me.Indices[3*t]), int(me.Indices[3*t+1]), int(me.Indices[3*t+2])}
	}
	_, sign := tangents(pos, nrm, uv, tris)
	other := 0
	for v := range sign {
		if (vb[v*stride+19] > 127) != (sign[v] > 0) {
			other++
		}
	}
	return 2*other > n
}

// named is the index of the model's mesh of that name, -1 none.
func named(m *bmdl.Model, name string) int {
	for i, me := range m.Meshes {
		if me.Name == name {
			return i
		}
	}
	return -1
}

// bonesOf are the skeleton indices a piece is weighted to, in order.
func bonesOf(p piece) ([]int, error) {
	set := map[int]bool{}
	for _, x := range p.vertices {
		for k := 0; k < 4; k++ {
			if x[16+k] > 0 {
				set[int(x[12+k])] = true
			}
		}
	}
	if len(set) > maxPalette {
		return nil, fmt.Errorf("material %q is weighted to %d bones, a palette holds %d: split it into two meshes", p.material, len(set), maxPalette)
	}
	var out []int
	for b := range set {
		out = append(out, b)
	}
	sort.Ints(out)
	return out, nil
}

// box is a bounding box.
type box struct{ lo, hi [3]float32 }

func emptyBox() box {
	inf := float32(math.Inf(1))
	return box{[3]float32{inf, inf, inf}, [3]float32{-inf, -inf, -inf}}
}

func (b *box) add(p []float64) {
	for k := range b.lo {
		b.lo[k], b.hi[k] = min(b.lo[k], float32(p[k])), max(b.hi[k], float32(p[k]))
	}
}

func (b *box) join(o box) {
	for k := range b.lo {
		b.lo[k], b.hi[k] = min(b.lo[k], o.lo[k]), max(b.hi[k], o.hi[k])
	}
}

func (b box) record() []float32 { return boundsOf(b.lo, b.hi) }

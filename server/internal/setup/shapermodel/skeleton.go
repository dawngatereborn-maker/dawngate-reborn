// From OpenDawngateServer (https://github.com/Aisoga/OpenDawngateServer, commit 4b13cf3, server/internal/setup/skins),
// by Aisora, GNU AGPL v3, the same licence as this repository's: the skeleton and its matrices, the
// mesh arithmetic and the vertex writer. Changed here: names and messages,
// and normByte's scale.

package shapermodel

import (
	"encoding/binary"
	"fmt"
	"math"

	"dawngate/server/internal/setup/bmdl"
	"dawngate/server/internal/setup/glb"
)

// Skeleton is a model's skeleton: the bones' names and parents and their bind pose, each bone's world matrix in
// glTF's space (Y up, column-major).
type Skeleton struct {
	Names  []string
	Parent []int
	Bind   [][16]float64
}

// The game is Z up, glTF Y up: a game point (x, y, z) is glTF's (x, z, -y) (a rotation, so windings and handedness
// stay).
var (
	toGL   = [16]float64{1, 0, 0, 0, 0, 0, -1, 0, 0, 1, 0, 0, 0, 0, 0, 1}
	fromGL = [16]float64{1, 0, 0, 0, 0, 0, 1, 0, 0, -1, 0, 0, 0, 0, 0, 1}
)

func gamePoint(q [3]float64) [3]float64 { return [3]float64{q[0], -q[2], q[1]} }

// skeletonOf reads a model tree's skeleton. A bone's inverse bind matrix is stored for row vectors (v' = v M, the
// translation in the last row); its 16 floats read column-major are the same matrix for column vectors.
func skeletonOf(tree *bmdl.Tree) (*Skeleton, error) {
	sk, _ := tree.Root.F["skeleton"].(*bmdl.Node)
	if sk == nil {
		return nil, fmt.Errorf("the model has no skeleton")
	}
	bones, _ := sk.F["bones"].([]*bmdl.Node)
	out := &Skeleton{}
	for i, b := range bones {
		name, _ := b.F["name"].(string)
		par := -1
		switch p := b.F["parent"].(type) {
		case int32:
			par = int(p)
		case int:
			par = p
		}
		if par >= i || par < -1 {
			return nil, fmt.Errorf("bone %d's parent %d", i, par)
		}
		ib, _ := b.F["inverse_bind"].([]float32)
		if len(ib) != 16 {
			return nil, fmt.Errorf("bone %s has no inverse bind matrix", name)
		}
		var m [16]float64
		for k, x := range ib {
			m[k] = float64(x)
		}
		w, ok := invert(m)
		if !ok {
			return nil, fmt.Errorf("bone %s's inverse bind matrix can't be inverted", name)
		}
		out.Names = append(out.Names, name)
		out.Parent = append(out.Parent, par)
		out.Bind = append(out.Bind, glb.Mul(glb.Mul(toGL, w), fromGL))
	}
	return out, nil
}

// index is a bone's index by name (-1 none).
func (s *Skeleton) index(name string) int {
	for i, n := range s.Names {
		if n == name {
			return i
		}
	}
	return -1
}

// invert is an affine matrix's inverse (column-major).
func invert(m [16]float64) ([16]float64, bool) {
	a := [9]float64{m[0], m[4], m[8], m[1], m[5], m[9], m[2], m[6], m[10]} // row-major 3x3
	det := a[0]*(a[4]*a[8]-a[5]*a[7]) - a[1]*(a[3]*a[8]-a[5]*a[6]) + a[2]*(a[3]*a[7]-a[4]*a[6])
	if math.Abs(det) < 1e-12 || math.IsNaN(det) {
		return glb.Identity, false
	}
	inv := [9]float64{
		(a[4]*a[8] - a[5]*a[7]) / det, (a[2]*a[7] - a[1]*a[8]) / det, (a[1]*a[5] - a[2]*a[4]) / det,
		(a[5]*a[6] - a[3]*a[8]) / det, (a[0]*a[8] - a[2]*a[6]) / det, (a[2]*a[3] - a[0]*a[5]) / det,
		(a[3]*a[7] - a[4]*a[6]) / det, (a[1]*a[6] - a[0]*a[7]) / det, (a[0]*a[4] - a[1]*a[3]) / det}
	var out [16]float64
	for r := 0; r < 3; r++ {
		for c := 0; c < 3; c++ {
			out[4*c+r] = inv[3*r+c]
		}
		out[12+r] = -(inv[3*r]*m[12] + inv[3*r+1]*m[13] + inv[3*r+2]*m[14])
	}
	out[15] = 1
	return out, true
}

func apply(m [16]float64, p [3]float64, w float64) [3]float64 {
	return [3]float64{m[0]*p[0] + m[4]*p[1] + m[8]*p[2] + m[12]*w, m[1]*p[0] + m[5]*p[1] + m[9]*p[2] + m[13]*w,
		m[2]*p[0] + m[6]*p[1] + m[10]*p[2] + m[14]*w}
}

func nearIdentity(m [16]float64, tol float64) bool {
	for k, x := range m {
		if math.Abs(x-glb.Identity[k]) > tol {
			return false
		}
	}
	return true
}

func finite3(p [3]float64) bool {
	for _, x := range p {
		if math.IsNaN(x) || math.IsInf(x, 0) {
			return false
		}
	}
	return true
}

func sub3(a, b [3]float64) [3]float64 { return [3]float64{a[0] - b[0], a[1] - b[1], a[2] - b[2]} }
func dot3(a, b [3]float64) float64    { return a[0]*b[0] + a[1]*b[1] + a[2]*b[2] }
func cross3(a, b [3]float64) [3]float64 {
	return [3]float64{a[1]*b[2] - a[2]*b[1], a[2]*b[0] - a[0]*b[2], a[0]*b[1] - a[1]*b[0]}
}
func norm3(a [3]float64) [3]float64 { u := unit(a[0], a[1], a[2]); return u }

// tangentAt is t made perpendicular to n and of unit length.
func tangentAt(t, n [3]float64) [3]float64 {
	d := dot3(t, n)
	return norm3([3]float64{t[0] - n[0]*d, t[1] - n[1]*d, t[2] - n[2]*d})
}

// smoothNormals are area-weighted vertex normals (counter-clockwise triangles face out).
func smoothNormals(pos [][3]float64, tris [][3]int) [][3]float64 {
	acc := make([][3]float64, len(pos))
	for _, t := range tris {
		c := cross3(sub3(pos[t[1]], pos[t[0]]), sub3(pos[t[2]], pos[t[0]]))
		for _, v := range t {
			for k := 0; k < 3; k++ {
				acc[v][k] += c[k]
			}
		}
	}
	for i := range acc {
		acc[i] = norm3(acc[i])
	}
	return acc
}

// tangents are per-vertex tangents along the UVs' u and their sign (the bitangent's side), by
// Lengyel's method (D3D UVs).
func tangents(pos, nrm [][3]float64, uv [][2]float64, tris [][3]int) ([][3]float64, []float64) {
	tan := make([][3]float64, len(pos))
	bit := make([][3]float64, len(pos))
	for _, t := range tris {
		a, b, c := t[0], t[1], t[2]
		e1, e2 := sub3(pos[b], pos[a]), sub3(pos[c], pos[a])
		d1 := [2]float64{uv[b][0] - uv[a][0], uv[b][1] - uv[a][1]}
		d2 := [2]float64{uv[c][0] - uv[a][0], uv[c][1] - uv[a][1]}
		r := d1[0]*d2[1] - d2[0]*d1[1]
		if math.Abs(r) < 1e-12 {
			continue
		}
		for k := 0; k < 3; k++ {
			tk := (e1[k]*d2[1] - e2[k]*d1[1]) / r
			bk := (e2[k]*d1[0] - e1[k]*d2[0]) / r
			for _, v := range t {
				tan[v][k] += tk
				bit[v][k] += bk
			}
		}
	}
	sign := make([]float64, len(pos))
	for i := range tan {
		n := nrm[i]
		t := sub3(tan[i], [3]float64{n[0] * dot3(tan[i], n), n[1] * dot3(tan[i], n), n[2] * dot3(tan[i], n)})
		if math.Sqrt(dot3(t, t)) < 1e-9 {
			t = cross3(n, [3]float64{0, 0, 1})
			if math.Sqrt(dot3(t, t)) < 1e-9 {
				t = [3]float64{1, 0, 0}
			}
		}
		tan[i] = norm3(t)
		sign[i] = 1
		if dot3(cross3(n, tan[i]), bit[i]) < 0 {
			sign[i] = -1
		}
	}
	return tan, sign
}

// normByte is a UBYTE4N component of a value in -1..1, as the shipped meshes store it (and bmdl.Decode reads it).
func normByte(x float64) byte { return byte(max(0, min(254, int(math.RoundToEven((x+1)*127))))) }

// encodeVertex writes one vertex in heroDecl's layout (out 32 bytes) or heroDeclF2's (36: the UV as FLOAT2);
// joints are the model's bone indices (or a palette's).
func encodeVertex(v []float64, joints [4]int, out []byte) {
	le := binary.LittleEndian
	for k := 0; k < 3; k++ {
		le.PutUint32(out[4*k:], math.Float32bits(float32(v[k])))
	}
	n := unit(v[3], v[4], v[5])
	t := unit(v[6], v[7], v[8])
	out[12], out[13], out[14], out[15] = normByte(n[0]), normByte(n[1]), normByte(n[2]), 0
	sign := byte(254) // the shipped tangents' sign byte: 254 or 0
	if v[9] < 0 {
		sign = 0
	}
	out[16], out[17], out[18], out[19] = normByte(t[0]), normByte(t[1]), normByte(t[2]), sign
	wo := 24 // the weights' offset, the joints' 4 more
	if len(out) == 36 {
		le.PutUint32(out[20:], math.Float32bits(float32(v[10])))
		le.PutUint32(out[24:], math.Float32bits(float32(v[11])))
		wo = 28
	} else {
		le.PutUint16(out[20:], uint16(int16(max(-32767, min(32767, int(math.RoundToEven(v[10]*32767)))))))
		le.PutUint16(out[22:], uint16(int16(max(-32767, min(32767, int(math.RoundToEven(v[11]*32767)))))))
	}
	// the weights in bytes summing to 255 (the remainder on the largest), as the shipped data
	var wb [4]int
	tot, kmax := 0, 0
	sum := v[16] + v[17] + v[18] + v[19]
	for k := 0; k < 4; k++ {
		wb[k] = int(math.RoundToEven(v[16+k] / sum * 255))
		tot += wb[k]
		if wb[k] > wb[kmax] {
			kmax = k
		}
	}
	wb[kmax] += 255 - tot
	for k := 0; k < 4; k++ {
		out[wo+k] = byte(wb[k])
		out[wo+4+k] = byte(joints[k])
	}
}

func unit(x, y, z float64) [3]float64 {
	l := math.Sqrt(x*x + y*y + z*z)
	if l < 1e-12 {
		return [3]float64{0, 0, 1}
	}
	return [3]float64{x / l, y / l, z / l}
}

// boundsOf is a bmdl bounds record for a box: centre, radius (the half diagonal), half extents, radius squared.
func boundsOf(lo, hi [3]float32) []float32 {
	b := make([]float32, 8)
	r2 := float32(0)
	for k := 0; k < 3; k++ {
		b[4+k] = (hi[k] - lo[k]) / 2
		b[k] = lo[k] + b[4+k]
		r2 += b[4+k] * b[4+k]
	}
	b[3] = float32(math.Sqrt(float64(r2)))
	b[7] = r2
	return b
}

// Command shapercheck measures the art of the Shapers in an archive and sets it beside other Shapers': the body
// model's triangles, bones and texture islands, its animations, and for each labsHero material the texture sizes,
// what its texture channels hold on average where the model shows them (the empty space between the islands would
// shift an average) and the material's settings. A value outside the references' lowest to highest is marked. It only
// reads; whether a marked value is a fault is for an artist to say. All materials share one range, so a weapon's
// small texture is marked against the bodies'.
//
// A Shaper's body is the labsHero model with the most triangles in heroes/<name>/<skin>/models. The channels
// (read from the labsHero shader and checked on the shipped textures): diffuse alpha is the glow mask, the normal
// map keeps x in alpha, y in green and the highlight sharpness in blue, specular alpha is the team colour mask.
// Textures are looked up in the model's own archive.
//
// Usage (from server\):
//
//	go run ./tools/shapercheck <archive.snap> <reference.snap> [more references or patterns]
//
// A pattern such as "game\Data\[A-Z]*.snap" is expanded here (PowerShell leaves it as it is). The checked archive's
// own Shapers never count as references.
package main

import (
	"fmt"
	"io"
	"math"
	"os"
	"path/filepath"
	"sort"
	"strings"

	"dawngate/server/internal/setup/bmdl"
	"dawngate/server/internal/setup/dds"
	"dawngate/server/internal/setup/snap"
)

const heroShader = "labsHero"

// measure is one number of a Shaper; those of a material carry the same name for every material.
type measure struct {
	name  string
	value float64
}

// material is one labsHero material of a body.
type material struct {
	name     string // its diffuse texture's file name
	measures []measure
	notes    []string
}

// shaper is one skin's body and what was measured on it.
type shaper struct {
	hero, skin, model string
	measures          []measure
	materials         []material
}

func clean(p string) string { return strings.ToLower(strings.ReplaceAll(p, "\\", "/")) }

// shapers measures every Shaper skin of an archive.
func shapers(a *snap.Archive) ([]shaper, error) {
	files := map[string]snap.Entry{}
	clips := map[string]int{} // heroes/<name>/<folder>/ to its .banim count
	type body struct {
		path  string
		model *bmdl.Model
		tris  int
	}
	bodies := map[string]body{}
	for _, e := range a.Entries {
		p := clean(e.Name)
		files[p] = e
		s := strings.Split(p, "/")
		if len(s) < 5 || s[0] != "heroes" {
			continue
		}
		dir := s[1] + "/" + s[2]
		if strings.HasSuffix(p, ".banim") {
			clips[dir]++
		}
		if s[2] == "shared" || s[3] != "models" || !strings.HasSuffix(p, ".bmdl") {
			continue
		}
		raw, err := a.Read(e)
		if err != nil {
			return nil, fmt.Errorf("%s: %v", e.Name, err)
		}
		m, err := bmdl.Decode(raw)
		if err != nil {
			return nil, fmt.Errorf("%s: %v", e.Name, err)
		}
		hero := false
		for _, mt := range m.Materials {
			hero = hero || mt.Shader == heroShader
		}
		if n := triangles(m); hero && n > bodies[dir].tris {
			bodies[dir] = body{e.Name, m, n}
		}
	}
	var out []shaper
	for dir, b := range bodies {
		hero, skin, _ := strings.Cut(dir, "/")
		s := shaper{hero: hero, skin: skin, model: b.path}
		s.measures = []measure{
			{"triangles", float64(b.tris)},
			{"bones", float64(b.model.Bones)},
			{"texture islands", float64(islands(b.model))},
			{"animations (shared and own)", float64(clips[hero+"/shared"] + clips[dir])},
		}
		for k, mt := range b.model.Materials {
			if mt.Shader != heroShader {
				continue
			}
			m, err := measureMaterial(a, files, b.model, k)
			if err != nil {
				return nil, fmt.Errorf("%s: %v", b.path, err)
			}
			s.materials = append(s.materials, m)
		}
		out = append(out, s)
	}
	sort.Slice(out, func(i, j int) bool { return out[i].hero+"/"+out[i].skin < out[j].hero+"/"+out[j].skin })
	return out, nil
}

func triangles(m *bmdl.Model) int {
	n := 0
	for _, p := range m.Parts {
		for _, s := range p.Submeshes {
			n += s.Count / 3
		}
	}
	return n
}

// islands counts the pieces the texture is cut into: triangles belong together when they share a corner with the
// same place and the same texture position (the buffer repeats a corner where only its normal changes).
func islands(m *bmdl.Model) int {
	total := 0
	for _, me := range m.Meshes {
		if me.UVs == nil {
			continue
		}
		type corner struct {
			pos [3]float32
			uv  [2]float32
		}
		ids := map[corner]int{}
		var up []int
		find := func(k int) int {
			for up[k] != k {
				up[k] = up[up[k]]
				k = up[k]
			}
			return k
		}
		at := func(i uint16) int {
			c := corner{me.Positions[i], me.UVs[i]}
			id, ok := ids[c]
			if !ok {
				id = len(up)
				ids[c] = id
				up = append(up, id)
			}
			return find(id)
		}
		for q := 0; q+2 < len(me.Indices); q += 3 {
			a := at(me.Indices[q])
			up[at(me.Indices[q+1])] = a
			up[at(me.Indices[q+2])] = find(a)
		}
		for k := range up {
			if up[k] == k {
				total++
			}
		}
	}
	return total
}

// shown marks the texels of a w x h texture that the triangles of material mat use.
func shown(m *bmdl.Model, mat, w, h int) []bool {
	out := make([]bool, w*h)
	set := func(x, y int) { out[((y%h)+h)%h*w+((x%w)+w)%w] = true }
	for _, p := range m.Parts {
		me := m.Meshes[p.Mesh]
		if me.UVs == nil {
			continue
		}
		for _, s := range p.Submeshes {
			if s.Material != mat {
				continue
			}
			for q := s.Start; q < s.Start+s.Count; q += 3 {
				var x, y [3]float64
				low, high := math.Inf(1), math.Inf(-1)
				for k := range x {
					uv := me.UVs[me.Indices[q+k]]
					x[k], y[k] = float64(uv[0])*float64(w), float64(uv[1])*float64(h)
					low = math.Min(low, math.Min(float64(uv[0]), float64(uv[1])))
					high = math.Max(high, math.Max(float64(uv[0]), float64(uv[1])))
				}
				if !(low > -64 && high < 64) { // not a texture position a model has; would take for ever
					continue
				}
				// the corners always count: a triangle smaller than a texel may hold no texel's centre
				for k := range x {
					set(int(math.Floor(x[k])), int(math.Floor(y[k])))
				}
				side := func(a, b int, px, py float64) float64 {
					return (x[b]-x[a])*(py-y[a]) - (y[b]-y[a])*(px-x[a])
				}
				for ty := int(math.Floor(min(y[0], y[1], y[2]))); float64(ty) <= max(y[0], y[1], y[2]); ty++ {
					for tx := int(math.Floor(min(x[0], x[1], x[2]))); float64(tx) <= max(x[0], x[1], x[2]); tx++ {
						px, py := float64(tx)+0.5, float64(ty)+0.5
						a, b, c := side(0, 1, px, py), side(1, 2, px, py), side(2, 0, px, py)
						if a >= 0 && b >= 0 && c >= 0 || a <= 0 && b <= 0 && c <= 0 {
							set(tx, ty)
						}
					}
				}
			}
		}
	}
	return out
}

// channels are the texture channels worth comparing (R, G, B, A = 0 to 3).
var channels = map[string][]struct {
	name string
	of   []int
}{
	"diffuseMap":  {{"colour brightness", []int{0, 1, 2}}, {"glow mask (colour alpha)", []int{3}}},
	"normalMap":   {{"normal x (alpha)", []int{3}}, {"normal y (green)", []int{1}}, {"normal red", []int{0}}, {"highlight sharpness (normal blue)", []int{2}}},
	"specularMap": {{"highlight strength (specular colour)", []int{0, 1, 2}}, {"team colour mask (specular alpha)", []int{3}}},
}

func measureMaterial(a *snap.Archive, files map[string]snap.Entry, m *bmdl.Model, mat int) (material, error) {
	var out material
	mt := m.Materials[mat]
	for _, t := range mt.Textures {
		want := channels[t.Slot]
		if want == nil {
			continue
		}
		base := filepath.Base(clean(t.Path))
		if t.Slot == "diffuseMap" {
			out.name = base
		}
		e, ok := files[clean(t.Path)]
		if !ok {
			out.notes = append(out.notes, t.Slot+" "+base+" is not in this archive")
			continue
		}
		raw, err := a.Read(e)
		if err != nil {
			return out, fmt.Errorf("%s: %v", e.Name, err)
		}
		w, h, px, err := dds.Decode(raw)
		if err != nil {
			out.notes = append(out.notes, t.Slot+" "+base+": "+err.Error())
			continue
		}
		info, err := dds.ReadInfo(raw)
		if err != nil {
			return out, err
		}
		out.measures = append(out.measures, measure{t.Slot + " width", float64(w)}, measure{t.Slot + " height", float64(h)})
		var sum [4]float64
		n := 0.0
		for q, on := range shown(m, mat, w, h) {
			if !on {
				continue
			}
			n++
			for k := range sum {
				sum[k] += float64(px[4*q+k])
			}
		}
		if n == 0 {
			out.notes = append(out.notes, t.Slot+" "+base+": no triangle shows it")
			continue
		}
		if t.Slot == "diffuseMap" {
			out.measures = append(out.measures, measure{"texture used, percent", 100 * n / float64(w*h)})
		}
		for _, c := range want {
			if c.of[0] == 3 && info.Format == "dxt1" {
				out.notes = append(out.notes, c.name+": the texture has no alpha")
				continue
			}
			v := 0.0
			for _, k := range c.of {
				v += sum[k] / n / float64(len(c.of))
			}
			out.measures = append(out.measures, measure{c.name, v})
		}
	}
	names := make([]string, 0, len(mt.Params))
	for n := range mt.Params {
		names = append(names, n)
	}
	sort.Strings(names)
	for _, n := range names {
		vals := mt.Params[n]
		for k, v := range vals {
			label := n
			if len(vals) > 1 {
				label = fmt.Sprintf("%s %d", n, k+1)
			}
			out.measures = append(out.measures, measure{label, float64(v)})
		}
	}
	return out, nil
}

// span is the lowest and highest value of the references and how many there were.
type span struct {
	low, high float64
	n         int
}

func spans(refs []shaper) map[string]span {
	out := map[string]span{}
	add := func(list []measure) {
		for _, m := range list {
			s, ok := out[m.name]
			if !ok {
				s = span{math.Inf(1), math.Inf(-1), 0}
			}
			out[m.name] = span{math.Min(s.low, m.value), math.Max(s.high, m.value), s.n + 1}
		}
	}
	for _, r := range refs {
		add(r.measures)
		for _, m := range r.materials {
			add(m.measures)
		}
	}
	return out
}

func number(v float64) string {
	if v == math.Trunc(v) {
		return fmt.Sprintf("%.0f", v)
	}
	return fmt.Sprintf("%.2f", v)
}

// report writes the checked Shapers beside the references; it returns how many values were marked.
func report(w io.Writer, checked, refs []shaper) int {
	fmt.Fprintf(w, "References: %d Shaper models\n", len(refs))
	for _, r := range refs {
		fmt.Fprintf(w, "  %s, %s\n", r.hero, r.skin)
	}
	rs := spans(refs)
	marked := 0
	table := func(list []measure) {
		same := 0
		for _, m := range list {
			s, ok := rs[m.name]
			if !ok {
				fmt.Fprintf(w, "  %-38s %9s   no reference\n", m.name, number(m.value))
				continue
			}
			if m.value == s.low && m.value == s.high {
				same++
				continue
			}
			mark := ""
			if m.value < s.low {
				mark = "  LOWER"
			} else if m.value > s.high {
				mark = "  HIGHER"
			}
			if mark != "" {
				marked++
			}
			fmt.Fprintf(w, "  %-38s %9s   %s to %s (%d)%s\n", m.name, number(m.value), number(s.low), number(s.high), s.n, mark)
		}
		if same > 0 {
			fmt.Fprintf(w, "  %d more values are the same as in every reference\n", same)
		}
	}
	for _, c := range checked {
		fmt.Fprintf(w, "\n%s, %s: %s\n", c.hero, c.skin, c.model)
		table(c.measures)
		for _, m := range c.materials {
			fmt.Fprintf(w, " material %s\n", m.name)
			table(m.measures)
			for _, n := range m.notes {
				fmt.Fprintf(w, "  note: %s\n", n)
			}
		}
	}
	return marked
}

func run(w io.Writer, args []string) error {
	if len(args) < 2 {
		return fmt.Errorf("usage: shapercheck <archive.snap> <reference.snap> [more references or patterns]")
	}
	load := func(path string) ([]shaper, error) {
		a, err := snap.Open(path)
		if err != nil {
			return nil, err
		}
		s, err := shapers(a)
		if err != nil {
			return nil, fmt.Errorf("%s: %v", path, err)
		}
		return s, nil
	}
	checked, err := load(args[0])
	if err != nil {
		return err
	}
	if len(checked) == 0 {
		return fmt.Errorf("%s holds no Shaper model", args[0])
	}
	own := map[string]bool{}
	for _, c := range checked {
		own[c.hero] = true
	}
	var refs []shaper
	seen := map[string]bool{}
	for _, pattern := range args[1:] {
		paths, err := filepath.Glob(pattern)
		if err != nil {
			return err
		}
		if len(paths) == 0 {
			return fmt.Errorf("%s: no such file", pattern)
		}
		for _, p := range paths {
			if seen[p] {
				continue
			}
			seen[p] = true
			list, err := load(p)
			if err != nil {
				return err
			}
			for _, r := range list {
				if !own[r.hero] {
					refs = append(refs, r)
				}
			}
		}
	}
	if len(refs) == 0 {
		return fmt.Errorf("the references hold no other Shaper")
	}
	fmt.Fprintf(w, "\n%d values outside the references\n", report(w, checked, refs))
	return nil
}

func main() {
	if err := run(os.Stdout, os.Args[1:]); err != nil {
		fmt.Fprintln(os.Stderr, "shapercheck:", err)
		os.Exit(1)
	}
}

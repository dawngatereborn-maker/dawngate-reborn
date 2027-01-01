// Command shapermodel takes a Shaper's model to Blender and back (package shapermodel, based on OpenDawngateServer by
// Aisora).
//
//	export   writes a model of an archive as a .glb: File > Import > glTF 2.0 in Blender
//	texture  writes a texture of an archive as a PNG, its alpha kept (for labsHero a mask, not see-through)
//	import   writes a new archive with the model, the .glb's meshes in it, and with textures made from PNGs
//
// In Blender keep the armature as it came, name the materials as they came (each is a colour texture's file name) and
// limit the weights to four bones a vertex. Any mesh may be changed, split or replaced: give it a UV map and an Armature
// modifier. Export with File > Export > glTF 2.0, format glTF Binary, without animations and shape keys. Textures
// painted in the .glb are not taken; give them to import as PNGs.
//
// The archive it reads is never written to. The new one holds the changed entries only and is a file to add to game\Data,
// under a name that sorts after every archive with the same entries (the client takes the last): the launcher puts a
// changed original back before the game opens. Start each import from the full archive, with all its textures named.
// What it writes holds the game's own art: keep it off public places.
//
// Usage (from server\):
//
//	go run ./tools/shapermodel export  <archive.snap> <model path> <out.glb>
//	go run ./tools/shapermodel texture <archive.snap> <texture path> <out.png>
//	go run ./tools/shapermodel import  [-greenup] <archive.snap> <model path> <in.glb> <out.snap> [<texture path>=<in.png> ...]
//
// -greenup: the normal maps are new and have green pointing up, as Blender bakes them and as Waystone's are. Without it
// a model whose maps point the other way keeps that, and import says so. The game keeps a normal map's x in alpha and
// y in green, blue for the highlight's sharpness.
//
// A path may be shortened to its end (Weaver.bmdl) when only one entry ends so.
package main

import (
	"bytes"
	"fmt"
	"image"
	"image/draw"
	"image/png"
	"io"
	"os"
	"path/filepath"
	"strings"

	"dawngate/server/internal/setup/dds"
	"dawngate/server/internal/setup/shapermodel"
	"dawngate/server/internal/setup/snap"
)

func clean(p string) string { return strings.ToLower(strings.ReplaceAll(p, "\\", "/")) }

// find is the index of the entry with that path, or the only one ending in it.
func find(a *snap.Archive, p string) (int, error) {
	want, at := clean(p), -1
	for i, e := range a.Entries {
		n := clean(e.Name)
		if n == want {
			return i, nil
		}
		if strings.HasSuffix(n, "/"+want) {
			if at >= 0 {
				return 0, fmt.Errorf("%s: both %s and %s end so", p, a.Entries[at].Name, e.Name)
			}
			at = i
		}
	}
	if at < 0 {
		return 0, fmt.Errorf("%s is not in the archive", p)
	}
	return at, nil
}

// changed is the changed entries alone, under their names.
func changed(a *snap.Archive, change map[int][]byte) []snap.File {
	var files []snap.File
	for k, e := range a.Entries {
		if b, ok := change[k]; ok {
			files = append(files, snap.File{Name: e.Name, Data: b})
		}
	}
	return files
}

func read(a *snap.Archive, p string) ([]byte, error) {
	i, err := find(a, p)
	if err != nil {
		return nil, err
	}
	return a.Read(a.Entries[i])
}

// texture encodes a PNG like the texture it replaces: its block format, a full chain of mips where it had one.
func texture(file string, old []byte) ([]byte, error) {
	f, err := os.Open(file)
	if err != nil {
		return nil, err
	}
	defer f.Close()
	img, err := png.Decode(f)
	if err != nil {
		return nil, fmt.Errorf("%s: %v", file, err)
	}
	info, err := dds.ReadInfo(old)
	if err != nil {
		return nil, err
	}
	b := img.Bounds()
	w, h := b.Dx(), b.Dy()
	px, ok := img.(*image.NRGBA) // kept as it is: drawing would lose the colour under a zero alpha
	if !ok || px.Stride != 4*w {
		px = image.NewNRGBA(image.Rect(0, 0, w, h))
		draw.Draw(px, px.Rect, img, b.Min, draw.Src)
	}
	if w&(w-1) != 0 || h&(h-1) != 0 {
		return nil, fmt.Errorf("%s: %d x %d, the sides must be powers of two", file, w, h)
	}
	mips := 1
	if info.Mips > 1 {
		mips = 0
	}
	return dds.Encode(w, h, px.Pix, info.Format, mips)
}

func run(out io.Writer, args []string) error {
	greenUp := len(args) > 1 && args[0] == "import" && args[1] == "-greenup"
	if greenUp {
		args = append([]string{"import"}, args[2:]...)
	}
	usage := fmt.Errorf("usage: shapermodel export|texture <archive.snap> <path> <out>, or import [-greenup] <archive.snap> <model path> <in.glb> <out.snap> [<texture path>=<in.png> ...]")
	if len(args) < 4 {
		return usage
	}
	a, err := snap.Open(args[1])
	if err != nil {
		return err
	}
	switch {
	case args[0] == "export" && len(args) == 4:
		raw, err := read(a, args[2])
		if err != nil {
			return err
		}
		b, err := shapermodel.Export(raw, func(p string) ([]byte, error) { return read(a, p) })
		if err != nil {
			return err
		}
		return os.WriteFile(args[3], b, 0o644)
	case args[0] == "texture" && len(args) == 4:
		raw, err := read(a, args[2])
		if err != nil {
			return err
		}
		w, h, px, err := dds.Decode(raw)
		if err != nil {
			return err
		}
		var b bytes.Buffer
		if err := png.Encode(&b, &image.NRGBA{Pix: px, Stride: 4 * w, Rect: image.Rect(0, 0, w, h)}); err != nil {
			return err
		}
		return os.WriteFile(args[3], b.Bytes(), 0o644)
	case args[0] == "import" && len(args) >= 5:
	default:
		return usage
	}

	from, err := filepath.Abs(args[1])
	if err != nil {
		return err
	}
	to, err := filepath.Abs(args[4])
	if err != nil {
		return err
	}
	if same, err := sameFile(from, to); err != nil || same {
		return fmt.Errorf("the new archive needs a path of its own (%v)", err)
	}
	change := map[int][]byte{}
	i, err := find(a, args[2])
	if err != nil {
		return err
	}
	raw, err := a.Read(a.Entries[i])
	if err != nil {
		return err
	}
	file, err := os.ReadFile(args[3])
	if err != nil {
		return err
	}
	built, rep, err := shapermodel.Import(raw, file, greenUp)
	if err != nil {
		return err
	}
	change[i] = built
	for _, t := range args[5:] {
		p, file, ok := strings.Cut(t, "=")
		if !ok {
			return usage
		}
		i, err := find(a, p)
		if err != nil {
			return err
		}
		old, err := a.Read(a.Entries[i])
		if err != nil {
			return err
		}
		if change[i], err = texture(file, old); err != nil {
			return err
		}
	}
	if err := os.WriteFile(to, snap.Pack(changed(a, change)), 0o644); err != nil {
		return err
	}
	fmt.Fprintf(out, "%d vertices, %d triangles; the archive holds the %d changed entries, to add to game\\Data\n", rep.Vertices, rep.Triangles, len(change))
	if old, name := filepath.Base(from), filepath.Base(to); strings.ToLower(name) < strings.ToLower(old) {
		fmt.Fprintf(out, "WARNING: %s sorts before %s, so the game would not use it: give it a name that sorts after\n", name, old)
	}
	if rep.NoArea > 0 {
		fmt.Fprintf(out, "left out: %d triangles without an area\n", rep.NoArea)
	}
	if len(rep.New) > 0 {
		fmt.Fprintf(out, "new meshes: %s\n", strings.Join(rep.New, ", "))
	}
	if len(rep.Gone) > 0 {
		fmt.Fprintf(out, "no longer there: %s\n", strings.Join(rep.Gone, ", "))
	}
	if len(rep.GreenDown) > 0 && !greenUp {
		fmt.Fprintf(out, "kept: normal maps with green pointing down, unlike Waystone's, in %s (new maps: see -greenup)\n", strings.Join(rep.GreenDown, ", "))
	}
	if rep.FaceShapes {
		fmt.Fprintln(out, "the model's blend shapes are gone: they belonged to the old vertices")
	}
	return nil
}

// sameFile says whether both paths name one file (b may not exist yet).
func sameFile(a, b string) (bool, error) {
	ia, err := os.Stat(a)
	if err != nil {
		return false, err
	}
	ib, err := os.Stat(b)
	if os.IsNotExist(err) {
		return false, nil
	}
	if err != nil {
		return false, err
	}
	return os.SameFile(ia, ib), nil
}

func main() {
	if err := run(os.Stdout, os.Args[1:]); err != nil {
		fmt.Fprintln(os.Stderr, "shapermodel:", err)
		os.Exit(1)
	}
}

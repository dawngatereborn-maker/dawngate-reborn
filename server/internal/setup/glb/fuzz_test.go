// From OpenDawngateServer by Aisora, see glb.go.

package glb

import "testing"

// FuzzRead: the .glb reader on any bytes: it must refuse or read, never panic, and what it reads stays within its caps.
func FuzzRead(f *testing.F) {
	m := testModel(f)
	f.Add(m)
	f.Add([]byte("glTF\x02\x00\x00\x00\x14\x00\x00\x00\x00\x00\x00\x00JSON"))
	f.Add(m[:len(m)/2])
	lim := Limits{File: 1 << 20, Elements: 4096, Meshes: 8, Prims: 8, ImageSide: 256}
	f.Fuzz(func(t *testing.T, b []byte) {
		got, err := Read(b, lim)
		if err != nil {
			return
		}
		n := 0
		for _, me := range got.Meshes {
			for _, p := range me.Prims {
				n += len(p.Positions) + len(p.Indices)
			}
		}
		if n > 32*4096 {
			t.Fatalf("read %d values past the budget", n)
		}
	})
}

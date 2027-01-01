package exepatch

import (
	"bytes"
	"encoding/binary"
	"encoding/xml"
	"io"
	"testing"
)

func TestDPIAware(t *testing.T) {
	orig := SyntheticExe()
	p, _, err := Patch(orig, modB, Options{})
	if err != nil {
		t.Fatal(err)
	}
	off, _, err := Patch(orig, modB, Options{NoDPIAware: true})
	if err != nil {
		t.Fatal(err)
	}
	for _, c := range []struct {
		name string
		b    []byte
		want string
	}{{"untouched", orig, "as-shipped"}, {"patched", p, "on"}, {"NoDPIAware", off, "as-shipped"}} {
		if d, err := Describe(c.b); err != nil || d["dpiaware"] != c.want {
			t.Errorf("%s: describe dpiaware %q, want %q (%v)", c.name, d["dpiaware"], c.want, err)
		}
	}
	// the resource entry covers exactly the new manifest, which is well-formed, and the section covers the entry
	img, _ := parsePE(p)
	entry, _ := img.bytesAt(manifestEntryVA, 8)
	size := binary.LittleEndian.Uint32(entry[4:])
	text, err := img.bytesAt(binary.LittleEndian.Uint32(entry)+ImageBase, int(size))
	if err != nil || !bytes.HasSuffix(text, []byte(manifestTail)) || !bytes.Contains(text, []byte(manifestDPI)) {
		t.Fatalf("manifest %q %v", text, err)
	}
	for d := xml.NewDecoder(bytes.NewReader(text)); ; {
		if _, err := d.Token(); err == io.EOF {
			break
		} else if err != nil {
			t.Fatal(err)
		}
	}
	vsize, dirSize, _ := rsrcSizes(img)
	end := binary.LittleEndian.Uint32(p[vsize:])
	if end != manifestVA+size-rsrcVA || binary.LittleEndian.Uint32(p[dirSize:]) != end || end > 0x83000 {
		t.Errorf("the section's size %#x", end)
	}
	bad := bytes.Clone(orig)
	bad[synthOffset(manifestVA)+5] ^= 1
	if _, _, err := Patch(bad, modB, Options{}); err == nil {
		t.Error("another manifest was patched")
	}
}

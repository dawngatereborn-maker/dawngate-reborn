package main

import (
	"bytes"
	"encoding/binary"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"dawngate/server/internal/setup/bmdl"
	"dawngate/server/internal/setup/snap"
)

func u32s(v ...uint32) []byte {
	var out []byte
	for _, x := range v {
		out = binary.LittleEndian.AppendUint32(out, x)
	}
	return out
}

func chunk(tag string, body []byte) []byte {
	return append(append([]byte(tag), u32s(uint32(len(body)))...), body...)
}

func obj(kind byte, id uint32, body []byte) []byte {
	return append(append([]byte{kind}, u32s(uint32(len(body)+4), id)...), body...)
}

// madeUp is a bank of two recordings in a container in a container, played by made_up_event, and one nothing plays.
// stop is the action of a second event.
func madeUp(pcm []byte) []byte {
	head := []byte{0xFE, 0xFF, 1, 0, 0x22, 0x56, 0, 0, 0x44, 0xAC, 0, 0, 2, 0, 16, 0, 6, 0, 16, 0, 4, 0, 0, 0}
	riff := chunk("RIFF", append(append([]byte("WAVE"), chunk("fmt ", head)...), chunk("data", pcm)...))
	sound := func(recording uint32) []byte {
		return append(append(u32s(0x10001, 0, recording, 0, 0, 0), make([]byte, 7)...), u32s(50)...)
	}
	box := func(parent uint32) []byte { return append(append([]byte{0, 0}, u32s(9)...), u32s(parent)...) }
	action := func(kind byte, on uint32) []byte { return append([]byte{0x11, kind, 0, 0}, u32s(on)...) }
	objects := bytes.Join([][]byte{u32s(8),
		obj(kindSound, 10, sound(101)), obj(kindSound, 11, sound(102)),
		obj(kindContainer, 50, box(51)), obj(kindContainer, 51, box(0)),
		obj(kindAction, 60, action(0x40, 51)), obj(kindAction, 61, action(0x10, 51)),
		obj(kindEvent, bmdl.FNV1("made_up_event"), u32s(1, 60)), obj(kindEvent, bmdl.FNV1("made_up_stop"), u32s(1, 61))}, nil)
	n := uint32(len(riff))
	return bytes.Join([][]byte{chunk("BKHD", u32s(version, 1, 0, 0)),
		chunk("DIDX", u32s(101, 0, n, 102, n, n, 103, 0, n)), chunk("DATA", append(append([]byte{}, riff...), riff...)),
		chunk("HIRC", objects)}, nil)
}

func TestListAndWrite(t *testing.T) {
	dir := t.TempDir()
	pcm := []byte{1, 2, 3, 4}
	path, names := filepath.Join(dir, "a.bnk"), filepath.Join(dir, "names.snap")
	os.WriteFile(path, madeUp(pcm), 0o644)
	os.WriteFile(names, snap.Pack([]snap.File{{Name: "x.bin", Data: []byte("\x00made_up_event\x00made_up_stop\x00")}}), 0o644)
	var out bytes.Buffer
	to := filepath.Join(dir, "out")
	if err := run([]string{"-names", names, path, to}, &out); err != nil {
		t.Fatal(err)
	}
	got, _ := os.ReadDir(to)
	var files []string
	for _, f := range got {
		files = append(files, f.Name())
	}
	if want := "made_up_event_101.wav made_up_event_102.wav recording_103.wav"; strings.Join(files, " ") != want {
		t.Fatalf("files %v, want %s", files, want)
	}
	b, _ := os.ReadFile(filepath.Join(to, "made_up_event_101.wav"))
	if len(b) != 48 || b[20] != 1 || b[21] != 0 || binary.LittleEndian.Uint32(b[24:]) != 22050 || !bytes.Equal(b[44:], pcm) {
		t.Fatalf("the wav is % x", b)
	}
	if !strings.Contains(out.String(), "3 sounds, 1 of 1 events named") {
		t.Fatal(out.String())
	}
	if err := run([]string{path, to}, &out); err == nil {
		t.Fatal("it wrote into a folder that was there")
	}
}

func TestDamagedBank(t *testing.T) {
	b := madeUp([]byte{1, 2})
	for n := range b { // an error or fewer sounds, never a panic
		if k, err := parse(b[:n]); err == nil {
			k.events()
		}
	}
	for i := range b {
		c := append([]byte(nil), b...)
		c[i] ^= 0xFF
		if k, err := parse(c); err == nil {
			k.events()
			for _, id := range k.order {
				convert(k.media[id])
			}
		}
	}
}

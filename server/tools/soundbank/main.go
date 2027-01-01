// Command soundbank lists and takes out the sounds of a Wwise sound bank (.bnk), so they can be listened to and
// compared outside the game. Vorbis sounds become .ogg files (package wwvorbis, from OpenDawngateServer by Aisora) and
// uncompressed ones .wav files, both without loss.
//
// A bank names its events by number only (FNV-1 of the lower-case name). Give -names archives that hold the events'
// names in their data, such as AssetData.snap or a Shaper's own .snap, and the files are named after the event that
// plays them: an event that picks one of several sounds gives several files.
//
// The bank is only read. What the tool writes is the game's own sound: keep it off public places.
//
// Usage (from server\):
//
//	go run ./tools/soundbank [-names <archive.snap>]... <bank.bnk>               lists the sounds
//	go run ./tools/soundbank [-names <archive.snap>]... <bank.bnk> <new folder>  writes them
package main

import (
	"encoding/binary"
	"errors"
	"flag"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"regexp"
	"sort"
	"strings"

	"dawngate/server/internal/setup/bmdl"
	"dawngate/server/internal/setup/snap"
	"dawngate/server/internal/setup/wwvorbis"
)

const (
	version = 0x38 // the format of the game's banks
	// kinds of objects in a bank
	kindSound     = 2
	kindAction    = 3
	kindEvent     = 4
	kindContainer = 5
	// where a sound and a container store the number of the container they are in
	soundParent     = 31
	containerParent = 6
)

type bank struct {
	media   map[uint32][]byte // recordings in the bank itself
	order   []uint32
	objects map[uint32]object
}

type object struct {
	kind byte
	body []byte // after the number
}

func (o object) u32(at int) (uint32, bool) {
	if at+4 > len(o.body) {
		return 0, false
	}
	return binary.LittleEndian.Uint32(o.body[at:]), true
}

func parse(b []byte) (*bank, error) {
	le := binary.LittleEndian
	chunks := map[string][]byte{}
	for p := 0; p < len(b); {
		if p+8 > len(b) || uint64(p)+8+uint64(le.Uint32(b[p+4:])) > uint64(len(b)) {
			return nil, fmt.Errorf("not a sound bank, or cut short at %d", p)
		}
		end := p + 8 + int(le.Uint32(b[p+4:]))
		chunks[string(b[p:p+4])] = b[p+8 : end]
		p = end
	}
	head := chunks["BKHD"]
	if len(head) < 8 || le.Uint32(head) != version {
		return nil, errors.New("not a sound bank of the game's version")
	}
	k := &bank{media: map[uint32][]byte{}, objects: map[uint32]object{}}
	index, data := chunks["DIDX"], chunks["DATA"]
	for ; len(index) >= 12; index = index[12:] {
		id, at, size := le.Uint32(index), uint64(le.Uint32(index[4:])), uint64(le.Uint32(index[8:]))
		if at+size > uint64(len(data)) {
			return nil, fmt.Errorf("recording %d lies outside the bank", id)
		}
		if _, ok := k.media[id]; !ok {
			k.order = append(k.order, id)
		}
		k.media[id] = data[at : at+size]
	}
	objects := chunks["HIRC"]
	if len(objects) < 4 {
		return k, nil
	}
	n, p := le.Uint32(objects), uint64(4)
	for ; n > 0; n-- {
		if p+9 > uint64(len(objects)) {
			return nil, errors.New("the objects are cut short")
		}
		size := uint64(le.Uint32(objects[p+1:]))
		if size < 4 || p+5+size > uint64(len(objects)) {
			return nil, errors.New("the objects are cut short")
		}
		k.objects[le.Uint32(objects[p+5:])] = object{objects[p], objects[p+9 : p+5+size]}
		p += 5 + size
	}
	return k, nil
}

// events is {recording: the events that play it}, and how many recordings each event has.
func (k *bank) events() map[uint32][]uint32 {
	plays := map[uint32][]uint32{} // what an event's actions act on -> events
	for id, o := range k.objects {
		if o.kind != kindEvent {
			continue
		}
		n, _ := o.u32(0)
		for i := 0; i < int(n); i++ {
			action, ok := o.u32(4 + 4*i)
			if !ok {
				break
			}
			a := k.objects[action]
			if target, ok := a.u32(4); ok && a.kind == kindAction && a.body[1] == 0x40 { // 0x4011: play
				plays[target] = append(plays[target], id)
			}
		}
	}
	out := map[uint32][]uint32{}
	for id, o := range k.objects {
		if o.kind != kindSound {
			continue
		}
		recording, ok := o.u32(8)
		if !ok {
			continue
		}
		at, up := id, soundParent
		for range 16 { // containers in containers; a ring ends here
			out[recording] = append(out[recording], plays[at]...)
			parent, ok := k.objects[at].u32(up)
			if !ok || k.objects[parent].kind != kindContainer {
				break
			}
			at, up = parent, containerParent
		}
	}
	return out
}

// wav is a PCM recording as a plain .wav: Wwise's format number 0xFFFE is refused by some players.
func wav(b []byte) ([]byte, error) {
	le := binary.LittleEndian
	var format, data []byte
	for p := uint64(12); p+8 <= uint64(len(b)); {
		end := p + 8 + uint64(le.Uint32(b[p+4:]))
		if end > uint64(len(b)) {
			return nil, errors.New("a recording is cut short")
		}
		switch string(b[p : p+4]) {
		case "fmt ":
			format = b[p+8 : end]
		case "data":
			data = b[p+8 : end]
		}
		p = end + end&1
	}
	if len(format) < 16 || data == nil {
		return nil, errors.New("a recording without format or data")
	}
	out := append([]byte("RIFF"), le.AppendUint32(nil, uint32(36+len(data)))...)
	out = append(out, "WAVEfmt \x10\x00\x00\x00\x01\x00"...)
	out = append(out, format[2:16]...)
	out = le.AppendUint32(append(out, "data"...), uint32(len(data)))
	return append(out, data...), nil
}

// convert is a recording as a file players open, with the file's ending.
func convert(b []byte) ([]byte, string, error) {
	if len(b) < 22 || string(b[:4]) != "RIFF" {
		return nil, "", errors.New("not a RIFF recording")
	}
	switch codec := binary.LittleEndian.Uint16(b[20:]); codec {
	case 0xFFFF:
		out, err := wwvorbis.ToOgg(b)
		return out, ".ogg", err
	case 0xFFFE, 1:
		out, err := wav(b)
		return out, ".wav", err
	default:
		return nil, "", fmt.Errorf("codec 0x%04X is not read", codec)
	}
}

var word = regexp.MustCompile(`[A-Za-z][A-Za-z0-9_]{3,99}`)

// findNames is {number: name} of the wanted events whose name occurs in the archives.
func findNames(archives []string, wanted map[uint32]bool) (map[uint32]string, error) {
	names := map[uint32]string{}
	for _, path := range archives {
		a, err := snap.Open(path)
		if err != nil {
			return nil, err
		}
		for _, e := range a.Entries {
			if strings.EqualFold(filepath.Ext(e.Name), ".dds") || strings.EqualFold(filepath.Ext(e.Name), ".bnk") {
				continue
			}
			b, err := a.Read(e)
			if err != nil {
				return nil, fmt.Errorf("%s: %s: %w", path, e.Name, err)
			}
			for _, w := range word.FindAll(b, -1) {
				if h := bmdl.FNV1(string(w)); wanted[h] && names[h] == "" {
					names[h] = string(w)
				}
			}
		}
	}
	return names, nil
}

// fileNames is a file name without ending per recording: the event's name, or its number, or the recording's.
func fileNames(k *bank, events map[uint32][]uint32, names map[uint32]string) map[uint32]string {
	out, count := map[uint32]string{}, map[string]int{}
	base := map[uint32]string{}
	for _, id := range k.order {
		b := ""
		for _, e := range events[id] { // the same each run: the first by name, a named one before a number
			n, ok := names[e]
			if !ok {
				n = fmt.Sprintf("event_%08X", e)
			}
			if b == "" || strings.HasPrefix(b, "event_") == strings.HasPrefix(n, "event_") && n < b || strings.HasPrefix(b, "event_") && ok {
				b = n
			}
		}
		if b == "" {
			b = "recording"
		}
		base[id] = b
		count[strings.ToLower(b)]++
	}
	for _, id := range k.order {
		out[id] = base[id]
		if count[strings.ToLower(base[id])] > 1 || base[id] == "recording" {
			out[id] += fmt.Sprintf("_%d", id)
		}
	}
	return out
}

func run(args []string, w io.Writer) error {
	fs := flag.NewFlagSet("soundbank", flag.ContinueOnError)
	var archives []string
	fs.Func("names", "an archive (.snap) to find the events' names in; may be given again", func(s string) error {
		archives = append(archives, s)
		return nil
	})
	if err := fs.Parse(args); err != nil {
		return err
	}
	if fs.NArg() != 1 && fs.NArg() != 2 {
		return errors.New("usage: soundbank [-names <archive.snap>]... <bank.bnk> [<new folder>]")
	}
	raw, err := os.ReadFile(fs.Arg(0))
	if err != nil {
		return err
	}
	k, err := parse(raw)
	if err != nil {
		return fmt.Errorf("%s: %w", fs.Arg(0), err)
	}
	events := k.events()
	wanted := map[uint32]bool{}
	for _, es := range events {
		for _, e := range es {
			wanted[e] = true
		}
	}
	names, err := findNames(archives, wanted)
	if err != nil {
		return err
	}
	files := fileNames(k, events, names)
	sort.Slice(k.order, func(a, b int) bool { return files[k.order[a]] < files[k.order[b]] })
	dir := fs.Arg(1)
	if dir != "" {
		if err := os.Mkdir(dir, 0o755); err != nil { // a new folder: nothing in an old one is replaced
			return err
		}
	}
	failed := 0
	for _, id := range k.order {
		out, ext, err := convert(k.media[id])
		if err != nil {
			fmt.Fprintf(w, "%s: recording %d: %v\n", files[id], id, err)
			failed++
			continue
		}
		fmt.Fprintf(w, "%s%s: recording %d, %d bytes\n", files[id], ext, id, len(k.media[id]))
		if dir != "" {
			if err := os.WriteFile(filepath.Join(dir, files[id]+ext), out, 0o644); err != nil {
				return err
			}
		}
	}
	fmt.Fprintf(w, "%d sounds, %d of %d events named\n", len(k.order)-failed, len(names), len(wanted))
	elsewhere := map[uint32]bool{}
	for id := range events {
		if k.media[id] == nil {
			elsewhere[id] = true
		}
	}
	if len(elsewhere) > 0 {
		fmt.Fprintf(w, "%d more are played from another bank or file\n", len(elsewhere))
	}
	if failed > 0 {
		return fmt.Errorf("%d sounds were not read", failed)
	}
	return nil
}

func main() {
	if err := run(os.Args[1:], os.Stdout); err != nil {
		fmt.Fprintln(os.Stderr, "soundbank:", err)
		os.Exit(1)
	}
}

// Package crashreport turns the game's own crash report into one that may leave the player's PC, and keeps such reports on
// the server.
//
// CrashRpt (the game's crash window, CrashSender1402.exe) posts a form with one ZIP: a small memory dump, a description
// (crashrpt.xml), the game's log, its settings and a picture of every screen. Clean takes only what helps to find a fault
// and builds a new ZIP from it:
//
//	crash.json   what the description says of the crash (Info): times, build, address, state of the game; the player's note
//	crash.dmp    the memory dump, the Windows user's name in its paths overwritten
//	game.log     the end of the game's log, without lines of chat or sign-in, names and addresses overwritten
//
// Never passed on: the pictures, the settings, the names of the PC and of the Windows user, the machine's id, the account.
// A dump holds pieces of the game's working memory (its threads' stacks), so what stood there can't be ruled out; the
// crash window says so before the player presses Send.
//
// The game also makes reports of errors that aren't crashes, without any window (IsManual). Nobody pressed Send for those,
// so they don't leave the PC either (ErrNotAsked).
package crashreport

import (
	"archive/zip"
	"bytes"
	"encoding/json"
	"encoding/xml"
	"errors"
	"fmt"
	"io"
	"mime"
	"mime/multipart"
	"path"
	"regexp"
	"strconv"
	"strings"
	"time"
	"unicode/utf16"
	"unicode/utf8"
)

const (
	// MaxForm is the largest form Clean reads (pictures of several big screens are in it).
	MaxForm = 32 << 20
	// MaxReport is the largest clean report, as the server takes it.
	MaxReport = 2 << 20

	maxXML  = 1 << 20
	maxDump = 8 << 20 // unpacked; the real one was 90 KB
	maxLog  = 16 << 20
	keepLog = 64 << 10 // the end of the log that is passed on
	maxNote = 1000     // the player's description, in characters
	maxFrom = 100      // the player's contact, in characters
	maxText = 200      // any other text, in characters
)

// The names in a clean report.
const (
	InfoName = "crash.json"
	DumpName = "crash.dmp"
	LogName  = "game.log"
)

// ErrNotAsked: the report is one the game sends without asking the player.
var ErrNotAsked = errors.New("an error report the game made without asking the player")

// Info is what a clean report says of the crash.
type Info struct {
	ID        string            `json:"id"` // CrashRpt's id of the report
	Time      string            `json:"time"`
	Version   string            `json:"version"`
	OS        string            `json:"os"`
	Module    string            `json:"module"` // the file name only
	Address   string            `json:"address"`
	Base      string            `json:"moduleBase"`
	Exception string            `json:"exception"`
	MemoryKB  int64             `json:"memoryKB"`
	Props     map[string]string `json:"props,omitempty"` // the game's own notes that name nobody (keepProps)
	Note      string            `json:"note,omitempty"`  // what the player typed
	Contact   string            `json:"contact,omitempty"`
}

// keepProps are the game's notes that are passed on. The others name the PC, the machine or the account.
var keepProps = map[string]bool{"App Duration": true, "Game Duration (Client)": true, "Game Duration (GMS)": true,
	"State-Current": true, "State-Next": true, "State-InFrontend": true, "Times Entered Game Mode": true,
	"Status Display  1": true, "Status Display  2": true}

type description struct {
	GUID      string `xml:"CrashGUID"`
	Version   string `xml:"AppVersion"`
	OS        string `xml:"OperatingSystem"`
	Time      string `xml:"SystemTimeUTC"`
	Address   string `xml:"ExceptionAddress"`
	Module    string `xml:"ExceptionModule"`
	Base      string `xml:"ExceptionModuleBase"`
	Type      string `xml:"ExceptionType"`
	Code      string `xml:"ExceptionCode"`
	MemoryKB  string `xml:"MemoryUsageKbytes"`
	Email     string `xml:"UserEmail"`
	Note      string `xml:"ProblemDescription"`
	CustomPro struct {
		Prop []struct {
			Name  string `xml:"name,attr"`
			Value string `xml:"value,attr"`
		} `xml:"Prop"`
	} `xml:"CustomProps"`
}

// manualCode is the exception code the game gives its own error reports (854: 0x4251BB), manualProp the note it adds.
const (
	manualCode = 1234
	manualProp = "Reason"
)

func (d description) manual() bool {
	if n, err := strconv.ParseUint(strings.TrimSpace(d.Code), 0, 64); err == nil && n == manualCode {
		return true
	}
	for _, p := range d.CustomPro.Prop {
		if p.Name == manualProp {
			return true
		}
	}
	return false
}

// Clean reads CrashRpt's form (its Content-Type and body) and returns the report that may be sent.
func Clean(contentType string, body io.Reader) ([]byte, Info, error) {
	_, params, err := mime.ParseMediaType(contentType)
	if err != nil || params["boundary"] == "" {
		return nil, Info{}, errors.New("not a form")
	}
	mr := multipart.NewReader(io.LimitReader(body, MaxForm), params["boundary"])
	var file []byte
	form := map[string]string{}
	for parts := 0; parts < 64; parts++ {
		p, err := mr.NextRawPart()
		if errors.Is(err, io.EOF) {
			break
		}
		if err != nil {
			return nil, Info{}, fmt.Errorf("the form: %w", err)
		}
		if p.FormName() == "crashrpt" {
			if file, err = io.ReadAll(p); err != nil {
				return nil, Info{}, fmt.Errorf("the form's file: %w", err)
			}
			continue
		}
		v, err := io.ReadAll(io.LimitReader(p, 16<<10))
		if err != nil {
			return nil, Info{}, fmt.Errorf("the form: %w", err)
		}
		form[p.FormName()] = string(v)
	}
	if file == nil {
		return nil, Info{}, errors.New("the form has no report")
	}
	return cleanZip(file, form)
}

func cleanZip(file []byte, form map[string]string) ([]byte, Info, error) {
	zr, err := zip.NewReader(bytes.NewReader(file), int64(len(file)))
	if err != nil {
		return nil, Info{}, fmt.Errorf("the report: %w", err)
	}
	raw, err := unpack(zr, "crashrpt.xml", maxXML)
	if err != nil {
		return nil, Info{}, err
	}
	var d description
	if err := xml.Unmarshal(raw, &d); err != nil {
		return nil, Info{}, fmt.Errorf("crashrpt.xml: %w", err)
	}
	if d.manual() {
		return nil, Info{}, ErrNotAsked
	}
	in := Info{ID: clip(d.GUID, 64), Time: clip(d.Time, 40), Version: clip(d.Version, 40), OS: clip(d.OS, 80),
		Module: clip(baseName(d.Module), 80), Address: clip(d.Address, 32), Base: clip(d.Base, 32),
		Exception: clip(d.Type, 16), Note: clip(first(d.Note, form["description"]), maxNote),
		Contact: clip(first(d.Email, form["emailfrom"]), maxFrom)}
	in.MemoryKB, _ = strconv.ParseInt(strings.TrimSpace(d.MemoryKB), 10, 64)
	for _, p := range d.CustomPro.Prop {
		if keepProps[p.Name] {
			if in.Props == nil {
				in.Props = map[string]string{}
			}
			in.Props[p.Name] = clip(p.Value, maxText)
		}
	}
	dump, err := unpack(zr, "crashdump.dmp", maxDump)
	if err != nil {
		return nil, Info{}, err
	}
	hideUser(dump)
	names := d.names(raw)
	hideNames(dump, names)
	log, err := unpack(zr, "Application.log", maxLog)
	if err != nil {
		log = nil // the game may not have written one
	}
	js, err := json.MarshalIndent(in, "", "  ")
	if err != nil {
		return nil, Info{}, err
	}
	var out bytes.Buffer
	zw := zip.NewWriter(&out)
	for _, f := range []struct {
		name string
		data []byte
	}{{InfoName, js}, {DumpName, dump}, {LogName, cleanLog(log, names)}} {
		if len(f.data) == 0 {
			continue
		}
		w, err := zw.Create(f.name)
		if err == nil {
			_, err = w.Write(f.data)
		}
		if err != nil {
			return nil, Info{}, err
		}
	}
	if err := zw.Close(); err != nil {
		return nil, Info{}, err
	}
	if out.Len() > MaxReport {
		return nil, Info{}, fmt.Errorf("the report has %d bytes, more than %d", out.Len(), MaxReport)
	}
	return out.Bytes(), in, nil
}

// unpack returns the ZIP's file of that name (in any folder), at most limit bytes of it.
func unpack(zr *zip.Reader, name string, limit int64) ([]byte, error) {
	for _, f := range zr.File {
		if !strings.EqualFold(baseName(f.Name), name) {
			continue
		}
		r, err := f.Open()
		if err != nil {
			return nil, fmt.Errorf("%s: %w", name, err)
		}
		defer r.Close()
		b, err := io.ReadAll(io.LimitReader(r, limit+1))
		if err != nil {
			return nil, fmt.Errorf("%s: %w", name, err)
		}
		if int64(len(b)) > limit {
			return nil, fmt.Errorf("%s has more than %d bytes", name, limit)
		}
		return b, nil
	}
	return nil, fmt.Errorf("the report has no %s", name)
}

func baseName(p string) string { return path.Base(strings.ReplaceAll(p, `\`, "/")) }

func first(a, b string) string {
	if strings.TrimSpace(a) != "" {
		return a
	}
	return b
}

// clip makes s one printable line of at most n characters, with the names in paths overwritten.
func clip(s string, n int) string {
	s = strings.ToValidUTF8(s, "?")
	s = strings.Join(strings.Fields(strings.Map(func(r rune) rune {
		if r < ' ' || r == 0x7f {
			return ' '
		}
		return r
	}, s)), " ")
	b := []byte(s)
	hideUser(b)
	s = string(b)
	if utf8.RuneCountInString(s) > n {
		s = string([]rune(s)[:n])
	}
	return s
}

// hideUser overwrites the folder name after \Users\ (or /Users/) with x, in one-byte text and in UTF-16. The length stays,
// so a dump stays readable.
func hideUser(b []byte) {
	for _, width := range []int{1, 2} {
		at := func(i int) byte { // the ASCII character at i, 0 for none
			if i+width > len(b) || width == 2 && b[i+1] != 0 {
				return 0
			}
			return b[i]
		}
		const want = "users"
		for i := 0; i+width*(len(want)+2) <= len(b); i++ {
			if c := at(i); c != '\\' && c != '/' {
				continue
			}
			j := i + width
			ok := true
			for k := 0; k < len(want) && ok; k++ {
				ok = at(j)|0x20 == want[k]
				j += width
			}
			for n := 0; ok && (at(j) == '\\' || at(j) == '/') && n < 2; n++ { // a doubled one, as in JSON or C text
				j += width
			}
			if !ok || at(j-width) != '\\' && at(j-width) != '/' {
				continue
			}
			for n := 0; n < 256 && j+width <= len(b); n++ {
				if width == 1 && ends(rune(b[j])) || width == 2 && ends(rune(b[j])|rune(b[j+1])<<8) {
					break
				}
				b[j] = 'x'
				if width == 2 {
					b[j+1] = 0
				}
				j += width
			}
		}
	}
}

var userFolder = regexp.MustCompile(`(?i)[\\/]users[\\/]([^\\/:*?"<>|]+)`)

// names are what the description calls the player and the PC: the Windows user, the machine, the account.
func (d description) names(raw []byte) []string {
	seen := map[string]bool{}
	var out []string
	add := func(s string) {
		s = strings.TrimSpace(s)
		if k := strings.ToLower(s); len(s) >= 4 && k != "none" && k != "null" && k != "public" && !seen[k] {
			seen[k] = true
			out = append(out, s)
		}
	}
	for _, m := range userFolder.FindAllSubmatch(raw, -1) {
		add(string(m[1]))
	}
	for _, p := range d.CustomPro.Prop {
		switch p.Name {
		case "MachineName", "MachineID":
			add(p.Value)
		case "BlazeUserInfo": // name, id
			add(p.Value)
			for _, f := range strings.FieldsFunc(p.Value, func(r rune) bool { return r == ',' || r == ' ' || r == '(' || r == ')' }) {
				add(f)
			}
		}
	}
	return out
}

// hideNames overwrites whole words that are one of the names with x, in one-byte text and in UTF-16, of the same length.
func hideNames(b []byte, names []string) {
	low := bytes.Clone(b)
	for i, c := range low {
		if c >= 'A' && c <= 'Z' {
			low[i] = c | 0x20
		}
	}
	word := func(c byte) bool { return c >= 'a' && c <= 'z' || c >= '0' && c <= '9' || c >= 0x80 }
	for _, n := range names {
		one := []byte(n)
		for i, c := range one {
			if c >= 'A' && c <= 'Z' {
				one[i] = c | 0x20
			}
		}
		var two []byte
		for _, u := range utf16.Encode([]rune(string(one))) {
			two = append(two, byte(u), byte(u>>8))
		}
		for width, want := range map[int][]byte{1: one, 2: two} {
			for from := 0; ; {
				i := bytes.Index(low[from:], want)
				if i < 0 {
					break
				}
				i += from
				end := i + len(want)
				from = i + 1
				// before UTF-16 may stand the end of a one-byte text, which can't be told from a letter: overwrite then
				if width == 1 && i > 0 && word(low[i-1]) ||
					end+width <= len(low) && word(low[end]) && (width == 1 || low[end+1] == 0) {
					continue
				}
				for k := i; k < end; k += width {
					b[k] = 'x'
					if width == 2 {
						b[k+1] = 0
					}
				}
				from = end
			}
		}
	}
}

// ends: the character can't be in a folder's name.
func ends(r rune) bool { return r < ' ' || strings.ContainsRune(`\/:*?"<>|`, r) }

var (
	privateLine = regexp.MustCompile(`(?i)chat|whisper|password|passwd|token|session ?key|e-?mail|persona|login ?name|friend|\bmessage from\b|auth`)
	ipv4        = regexp.MustCompile(`\b\d{1,3}\.\d{1,3}\.\d{1,3}\.\d{1,3}\b`)
	mail        = regexp.MustCompile(`[\w.+-]+@[\w-]+\.[\w.-]+`)
	nameValue   = regexp.MustCompile(`(?i)((?:player|game|user|display|account|host|team|party)_?names?\s*[=:]\s*')[^']*'`)
	blazeID     = regexp.MustCompile(`(?i)(blaze ?id\s*[=:]\s*'?)\d+`)
)

// cleanLog is the end of the game's log that may be sent: whole lines.
func cleanLog(b []byte, names []string) []byte {
	if len(b) > keepLog {
		b = b[len(b)-keepLog:]
		if i := bytes.IndexByte(b, '\n'); i >= 0 {
			b = b[i+1:]
		}
	}
	b = bytes.Clone(b)
	hideUser(b)
	hideNames(b, names)
	var out bytes.Buffer
	for _, line := range strings.SplitAfter(strings.ToValidUTF8(string(b), "?"), "\n") {
		if privateLine.MatchString(line) {
			out.WriteString("(line left out)\n")
			continue
		}
		line = mail.ReplaceAllString(line, "<mail>")
		line = ipv4.ReplaceAllString(line, "<address>")
		line = nameValue.ReplaceAllString(line, "${1}<name>'")
		out.WriteString(blazeID.ReplaceAllString(line, "${1}<id>"))
	}
	return out.Bytes()
}

// Read checks a clean report as it arrives at the server and returns what it says.
func Read(report []byte) (Info, error) {
	if len(report) > MaxReport {
		return Info{}, fmt.Errorf("%d bytes, more than %d", len(report), MaxReport)
	}
	zr, err := zip.NewReader(bytes.NewReader(report), int64(len(report)))
	if err != nil {
		return Info{}, err
	}
	for _, f := range zr.File {
		if f.Name != InfoName && f.Name != DumpName && f.Name != LogName {
			return Info{}, errors.New("a file that no report has")
		}
	}
	raw, err := unpack(zr, InfoName, 64<<10)
	if err != nil {
		return Info{}, err
	}
	var in Info
	if err := json.Unmarshal(raw, &in); err != nil {
		return Info{}, err
	}
	// the sender may be any program: the texts are cut again before they reach a log or Discord
	for _, t := range []struct {
		s *string
		n int
	}{{&in.ID, 64}, {&in.Time, 40}, {&in.Version, 40}, {&in.OS, 80}, {&in.Module, 80}, {&in.Address, 32}, {&in.Base, 32},
		{&in.Exception, 16}, {&in.Note, maxNote}, {&in.Contact, maxFrom}} {
		*t.s = clip(*t.s, t.n)
	}
	props := map[string]string{}
	for k, v := range in.Props {
		if keepProps[k] {
			props[k] = clip(v, maxText)
		}
	}
	in.Props = props
	return in, nil
}

// Where is the place of the crash as module+offset, the same for the same fault on every PC.
func (in Info) Where() string {
	a, err1 := strconv.ParseUint(in.Address, 0, 64)
	b, err2 := strconv.ParseUint(in.Base, 0, 64)
	if err1 != nil || err2 != nil || a < b || in.Module == "" || in.Module == "." {
		return first(in.Address, "unknown")
	}
	return fmt.Sprintf("%s+0x%x", in.Module, a-b)
}

// FileName is the report's file name on the server.
func FileName(t time.Time, random string) string {
	return "crash-" + t.UTC().Format("20060102-150405") + "-" + random + ".zip"
}

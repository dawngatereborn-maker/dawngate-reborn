package crashreport

import (
	"archive/zip"
	"bytes"
	"encoding/binary"
	"errors"
	"io"
	"mime/multipart"
	"os"
	"strings"
	"testing"
	"time"
	"unicode/utf16"
)

func wide(s string) []byte {
	var b []byte
	for _, u := range utf16.Encode([]rune(s)) {
		b = binary.LittleEndian.AppendUint16(b, u)
	}
	return b
}

const sampleXML = "\xef\xbb\xbf" + `<?xml version="1.0" encoding="utf-8" ?>
<CrashRpt version="1402">
 <CrashGUID>11-22</CrashGUID><AppName>Dawngate</AppName><AppVersion>1.0</AppVersion>
 <ImageName>C:\Users\Jane Doe\Games\DawngateGame.exe</ImageName><OperatingSystem>Windows 10</OperatingSystem>
 <SystemTimeUTC>2026-12-30T10:00:00Z</SystemTimeUTC><ExceptionAddress>0x401234</ExceptionAddress>
 <ExceptionModule>C:\Users\Jane Doe\Games\DawngateGame.exe</ExceptionModule><ExceptionModuleBase>0x400000</ExceptionModuleBase>
 <ExceptionType>0</ExceptionType>CODE<MemoryUsageKbytes>1048576</MemoryUsageKbytes>
 <UserEmail>jane#1</UserEmail><ProblemDescription>I bought an item &amp; it closed</ProblemDescription>
 <CustomProps><Prop name="MachineName" value="JANES-PC"/><Prop name="MachineID" value="M-777"/>
 <Prop name="BlazeUserInfo" value="JaneLogin, 1001"/><Prop name="State-Current" value="InGame"/>EXTRA</CustomProps>
</CrashRpt>`

// form makes CrashRpt's form with a report of these files.
func form(t *testing.T, files map[string][]byte) (string, *bytes.Buffer) {
	t.Helper()
	var z, b bytes.Buffer
	zw := zip.NewWriter(&z)
	for n, d := range files {
		w, _ := zw.Create(n)
		w.Write(d)
	}
	zw.Close()
	mw := multipart.NewWriter(&b)
	mw.WriteField("appname", "Dawngate")
	mw.WriteField("description", "from the form")
	w, _ := mw.CreateFormFile("crashrpt", "report.zip")
	w.Write(z.Bytes())
	mw.Close()
	return mw.FormDataContentType(), &b
}

func sample(code, extra string) map[string][]byte {
	x := strings.NewReplacer("CODE", code, "EXTRA", extra).Replace(sampleXML)
	return map[string][]byte{
		"crashrpt.xml":     []byte(x),
		"crashdump.dmp":    append([]byte("MDMP C:\\Users\\Jane Doe\\a.dll\x00JaneLogin\x00"), wide("JANES-PC\x00"+`C:\users\Jane Doe\b.dll`+"\x00end")...),
		"Application.log":  []byte("start C:/Users/Jane Doe/x\nChat: hello Bob\nconnected to 10.1.2.3:4000\nBlazeId = 1001 in\n[playerName='Bobby' playerId='0'] JANELOGIN joined, janeloginish\nend\n"),
		"screenshot0.jpg":  []byte("PICTURE"),
		"Preferences.prop": []byte("PREFS"),
	}
}

func unzip(t *testing.T, b []byte) map[string]string {
	t.Helper()
	zr, err := zip.NewReader(bytes.NewReader(b), int64(len(b)))
	if err != nil {
		t.Fatal(err)
	}
	m := map[string]string{}
	for _, f := range zr.File {
		r, _ := f.Open()
		d, _ := io.ReadAll(r)
		m[f.Name] = string(d)
	}
	return m
}

func TestCleanLeavesPrivateThingsOut(t *testing.T) {
	ct, body := form(t, sample("", ""))
	out, in, err := Clean(ct, body)
	if err != nil {
		t.Fatal(err)
	}
	m := unzip(t, out)
	if len(m) != 3 {
		t.Errorf("%d files, want 3", len(m))
	}
	all := m[InfoName] + m[DumpName] + strings.ReplaceAll(m[DumpName], "\x00", "") + m[LogName]
	for _, s := range []string{"Jane Doe", "JANES-PC", "M-777", "JaneLogin", "JANELOGIN", "Bobby", "hello Bob", "10.1.2.3", "PICTURE", "PREFS", "1001"} {
		if strings.Contains(all, s) {
			t.Errorf("the report still holds %q", s)
		}
	}
	src := sample("", "")
	if len(m[DumpName]) != len(src["crashdump.dmp"]) || !strings.HasPrefix(m[DumpName], `MDMP C:\Users\xxxxxxxx\a.dll`) ||
		!strings.HasSuffix(m[DumpName], string(wide(`\b.dll`+"\x00end"))) {
		t.Errorf("the dump: %q", m[DumpName])
	}
	if !strings.Contains(m[LogName], "janeloginish") {
		t.Errorf("a longer word was cut: %q", m[LogName])
	}
	if !strings.Contains(m[LogName], "connected to <address>:4000") || !strings.HasSuffix(m[LogName], "end\n") {
		t.Errorf("the log: %q", m[LogName])
	}
	if in.Where() != "DawngateGame.exe+0x1234" || in.Note != "I bought an item & it closed" || in.Contact != "jane#1" ||
		in.Props["State-Current"] != "InGame" || in.MemoryKB != 1<<20 {
		t.Errorf("info: %+v, %s", in, in.Where())
	}
	if got, err := Read(out); err != nil || got.Where() != in.Where() || got.Note != in.Note {
		t.Errorf("read back: %+v, %v", got, err)
	}
}

func TestCleanKeepsUnaskedReportsHere(t *testing.T) {
	for _, f := range []map[string][]byte{sample("<ExceptionCode>1234</ExceptionCode>", ""),
		sample("<ExceptionCode>0x4d2</ExceptionCode>", ""), sample("", `<Prop name="Reason" value="x"/>`)} {
		ct, body := form(t, f)
		if _, _, err := Clean(ct, body); !errors.Is(err, ErrNotAsked) {
			t.Errorf("err %v", err)
		}
	}
	noDump := sample("", "")
	delete(noDump, "crashdump.dmp")
	ct, body := form(t, noDump)
	if _, _, err := Clean(ct, body); err == nil {
		t.Error("a report without a dump passed")
	}
	if _, _, err := Clean("multipart/form-data; boundary=x", strings.NewReader("--x--\r\n")); err == nil {
		t.Error("an empty form passed")
	}
	if _, _, err := Clean("text/plain", strings.NewReader("x")); err == nil {
		t.Error("no form passed")
	}
}

func TestReadRefusesOtherFiles(t *testing.T) {
	var z bytes.Buffer
	zw := zip.NewWriter(&z)
	zw.Create("evil.exe")
	zw.Create(InfoName)
	zw.Close()
	if _, err := Read(z.Bytes()); err == nil {
		t.Error("passed")
	}
	if _, err := Read(make([]byte, MaxReport+1)); err == nil {
		t.Error("a too large one passed")
	}
}

func TestStoreLimits(t *testing.T) {
	ct, body := form(t, sample("", ""))
	rep, _, err := Clean(ct, body)
	if err != nil {
		t.Fatal(err)
	}
	now := time.Date(2027, 1, 2, 3, 4, 5, 0, time.UTC)
	heard := 0
	st := &Store{Dir: t.TempDir() + "/r", Now: func() time.Time { return now }, Kept: func(Info, string) { heard++ }}
	for i := range MaxPerPeer {
		name, err := st.Add("a", rep)
		if err != nil || !strings.HasPrefix(name, "crash-20270102-030405-") {
			t.Fatalf("%d: %s, %v", i, name, err)
		}
	}
	if _, err := st.Add("a", rep); !errors.Is(err, ErrBusy) {
		t.Errorf("one more of the same address: %v", err)
	}
	if _, err := st.Add("b", rep); err != nil {
		t.Errorf("another address: %v", err)
	}
	now = now.Add(time.Hour)
	if _, err := st.Add("a", rep); err != nil {
		t.Errorf("an hour later: %v", err)
	}
	if _, err := st.Add("c", []byte("junk")); err == nil {
		t.Error("junk was kept")
	}
	if es, _ := os.ReadDir(st.Dir); len(es) != MaxPerPeer+2 || heard != len(es) {
		t.Errorf("%d files, %d heard", len(es), heard)
	}
	big, _ := os.Create(st.Dir + "/crash-big.zip")
	big.Truncate(MaxFolder)
	big.Close()
	if _, err := st.Add("d", rep); !errors.Is(err, ErrBusy) {
		t.Errorf("a full folder: %v", err)
	}
}

// TestRealReport runs Clean on a real report (CRASH_ZIP: its path); without one it is skipped.
func TestRealReport(t *testing.T) {
	p := os.Getenv("CRASH_ZIP")
	if p == "" {
		t.Skip("no CRASH_ZIP")
	}
	raw, err := os.ReadFile(p)
	if err != nil {
		t.Fatal(err)
	}
	out, in, err := cleanZip(raw, nil)
	if err != nil {
		t.Fatal(err)
	}
	t.Logf("%d -> %d bytes, %s, %+v", len(raw), len(out), in.Where(), in)
	if o := os.Getenv("CRASH_OUT"); o != "" {
		os.WriteFile(o, out, 0o600)
	}
}

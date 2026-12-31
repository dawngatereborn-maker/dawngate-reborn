package launcher

import (
	"archive/zip"
	"bytes"
	"io"
	"mime/multipart"
	"net"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"testing"
	"time"

	"dawngate/server/internal/crashreport"
)

// crashForm is the form of the game's crash window, with a picture of the screen.
func crashForm(t *testing.T, code string) (string, *bytes.Buffer) {
	t.Helper()
	var z, b bytes.Buffer
	zw := zip.NewWriter(&z)
	for n, d := range map[string]string{
		"crashrpt.xml": `<?xml version="1.0" encoding="utf-8" ?><CrashRpt version="1402"><CrashGUID>g</CrashGUID><AppVersion>1.0</AppVersion>` +
			`<ExceptionAddress>0x401234</ExceptionAddress><ExceptionModule>C:\\Users\\Janet\\Dawngate.exe</ExceptionModule>` +
			`<ExceptionModuleBase>0x400000</ExceptionModuleBase><ExceptionCode>` + code + `</ExceptionCode>` +
			`<ProblemDescription>@everyone it` + "`" + `closed</ProblemDescription></CrashRpt>`,
		"crashdump.dmp": "MDMP dump", "screenshot0.jpg": strings.Repeat("PICTURE", 100000),
	} {
		w, _ := zw.CreateHeader(&zip.FileHeader{Name: n, Method: zip.Store})
		io.WriteString(w, d)
	}
	zw.Close()
	mw := multipart.NewWriter(&b)
	w, _ := mw.CreateFormFile("crashrpt", "r.zip")
	w.Write(z.Bytes())
	mw.Close()
	return mw.FormDataContentType(), &b
}

// TestCrashReportReachesServer: the crash window's Send, through the front and the tunnel, into the server's folder and
// its private Discord webhook; the game's own error reports, and any report without a session, stay on the PC.
func TestCrashReportReachesServer(t *testing.T) {
	posts := make(chan string, 4)
	discord := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		b, _ := io.ReadAll(r.Body)
		posts <- string(b)
		w.WriteHeader(http.StatusNoContent)
	}))
	defer discord.Close()
	data := t.TempDir()
	f, logS := guardFront(t, func(*Front) *gameGuard { return nil }, "--data", data, "--test-discord-local",
		"--discord-webhook-crash", discord.URL+"/api/webhooks/1/"+strings.Repeat("a", 68))
	send := func(code string) int {
		t.Helper()
		ct, body := crashForm(t, code)
		r, err := http.Post("http://"+net.JoinHostPort(frontLocal, strconv.Itoa(DefaultFrontPorts.HTTP))+"/crash/reportCrash/", ct, body)
		if err != nil {
			t.Fatal(err)
		}
		r.Body.Close()
		return r.StatusCode
	}
	kept := func() []string {
		m, _ := filepath.Glob(filepath.Join(data, "crash-reports", "*"))
		return m
	}
	if s := send("1234"); s != http.StatusNotFound || len(kept()) != 0 {
		t.Errorf("the game's own error report: %d, %d kept", s, len(kept()))
	}
	if s := send("3221225477"); s != http.StatusOK {
		t.Fatalf("Send: %d\n%s", s, readLogs(t, logS))
	}
	files := kept()
	if len(files) != 1 {
		t.Fatalf("%d files kept", len(files))
	}
	raw, _ := os.ReadFile(files[0])
	if in, err := crashreport.Read(raw); err != nil || in.Where() != "Dawngate.exe+0x1234" || bytes.Contains(raw, []byte("PICTURE")) {
		t.Errorf("the kept report: %+v, %v", in, err)
	}
	select {
	case p := <-posts:
		if !strings.Contains(p, "Dawngate.exe+0x1234") || !strings.Contains(p, filepath.Base(files[0])) || !strings.Contains(p, "it'closed") ||
			!strings.Contains(p, `"parse":[]`) {
			t.Errorf("the post: %s", p)
		}
	case <-time.After(10 * time.Second):
		t.Error("no post")
	}
	if l := readLogs(t, logS); strings.Contains(l, "@everyone") || strings.Contains(l, "MDMP") {
		t.Error("the server's log holds the report")
	}
	// after two more the server says no, and the window hears it
	send("5")
	send("5")
	if s := send("5"); s != http.StatusTooManyRequests || len(kept()) != crashreport.MaxPerPeer {
		t.Errorf("one too many: %d, %d kept", s, len(kept()))
	}
	f.mu.Lock()
	f.cur = nil
	f.mu.Unlock()
	if s := send("5"); s != http.StatusServiceUnavailable {
		t.Errorf("without a session: %d", s)
	}
}

func TestWaitCrashWindow(t *testing.T) {
	n := 0
	waitCrashWindow(func() bool { n++; return n < 3 }, nil, time.Minute)
	if n != 3 {
		t.Errorf("asked %d times", n)
	}
	ctrlC := make(chan os.Signal, 1)
	ctrlC <- os.Interrupt
	waitCrashWindow(func() bool { return true }, ctrlC, time.Minute)
	waitCrashWindow(func() bool { return true }, nil, 10*time.Millisecond)
}

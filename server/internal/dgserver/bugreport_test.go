package dgserver

import (
	"bufio"
	"io"
	"net"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"dawngate/server/internal/bugreport"
	"dawngate/server/internal/logging"
	"dawngate/server/internal/uichannel"
)

// A report over the channel's own wire: kept in the data folder under the login's name, its number told.
func TestBugReportOverTheChannel(t *testing.T) {
	data := t.TempDir()
	log := logging.New(io.Discard)
	ui := &uichannel.Server{Log: log, Identify: func(net.Conn, string) (int64, bool) { return 42, true }}
	defer ui.Close()
	wireBugReports(data, ui, func(int64) string { return "Tester" }, log, time.Now)
	here, there := net.Pipe()
	defer here.Close()
	go ui.ServeConn(there)
	here.SetDeadline(time.Now().Add(5 * time.Second))
	r := bufio.NewReader(here)
	ask := func(line string) string {
		t.Helper()
		if _, err := io.WriteString(here, line+"\n"); err != nil {
			t.Fatal(err)
		}
		got, err := r.ReadString('\n')
		if err != nil {
			t.Fatal(err)
		}
		return got
	}
	if got := ask(`{"call":"hello","args":{"protocol":1,"name":"Somebody"}}`); !strings.Contains(got, `"hello"`) {
		t.Fatalf("hello: %s", got)
	}
	got := ask(`{"call":"bug.report","args":{"what":"The ring stayed blue.","before":"","where":"match","match":3,"key":"k"}}`)
	if !strings.Contains(got, `"bug.sent"`) || !strings.Contains(got, `"number":1`) {
		t.Errorf("answer: %s", got)
	}
	b, err := os.ReadFile(filepath.Join(data, BugFolder, bugreport.FileName(1)))
	if err != nil || !strings.Contains(string(b), `"player": "Tester"`) || !strings.Contains(string(b), `"user": 42`) {
		t.Errorf("kept: %s, %v", b, err)
	}
}

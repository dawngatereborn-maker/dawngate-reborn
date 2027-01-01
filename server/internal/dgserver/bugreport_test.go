package dgserver

import (
	"bufio"
	"encoding/json"
	"io"
	"net"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"dawngate/server/internal/bugreport"
	"dawngate/server/internal/discordhook"
	"dawngate/server/internal/logging"
	"dawngate/server/internal/uichannel"
)

// A report over the channel's own wire: kept in the data folder under the login's name, its number told.
func TestBugReportOverTheChannel(t *testing.T) {
	data := t.TempDir()
	log := logging.New(io.Discard)
	ui := &uichannel.Server{Log: log, Identify: func(net.Conn, string) (int64, bool) { return 42, true }}
	defer ui.Close()
	wireBugReports(data, ui, nil, func(int64) string { return "Tester" }, log, time.Now)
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

// The forum's thread: a name of Discord's length, and nothing a player typed gets out of its code block.
func TestBugMessage(t *testing.T) {
	body, err := discordhook.Encode(bugMessage(bugreport.Report{Number: 128, Time: "2027-01-01T12:00:00Z", Player: "A_b", Version: "1.2",
		Where: "match", What: strings.Repeat("long ", 30) + "\n``` @everyone [x](https://example.org)", Before: "I died.", Match: 7}))
	if err != nil {
		t.Fatal(err)
	}
	var m struct {
		Thread string `json:"thread_name"`
		Embeds []discordhook.Embed
		Allow  struct{ Parse []string } `json:"allowed_mentions"`
	}
	if err := json.Unmarshal(body, &m); err != nil {
		t.Fatal(err)
	}
	if n := len([]rune(m.Thread)); n > 100 || !strings.HasPrefix(m.Thread, "128: long long") || strings.Contains(m.Thread, "\n") {
		t.Errorf("thread %q (%d)", m.Thread, n)
	}
	e := m.Embeds[0]
	if strings.Count(e.Description, "```") != 4 || !strings.Contains(e.Description, "''' @everyone") || m.Allow.Parse == nil || len(m.Allow.Parse) != 0 {
		t.Errorf("body %s", body)
	}
	if e.Title != "Bug report 128" || len(e.Fields) != 4 || e.Fields[1].Value != "In a match" || e.Fields[2].Value != "7" {
		t.Errorf("embed %+v", e)
	}
}

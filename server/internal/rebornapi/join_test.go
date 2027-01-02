package rebornapi

import (
	"io"
	"net/http"
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"strings"
	"testing"
	"time"

	"dawngate/server/internal/store"
)

// The join page: the page, its JSON, icons only for shown ids, no other path, nothing without Join.
func TestJoinPage(t *testing.T) {
	const code = "AbCdEfGhIjKlMnOpQrSt_-"
	st, err := store.Open(filepath.Join(t.TempDir(), store.FileName))
	if err != nil {
		t.Fatal(err)
	}
	defer st.Close()
	lobby := JoinLobby{State: "open", Title: "<b>Decade</b>'s lobby", Map: "The Dawngate", Players: 3, Capacity: 10, TeamCap: 5,
		Teams: [2]JoinTeam{{"Mortal Team", []JoinPlayer{{"Decade", true, "0000002a"}, {"<img src=x onerror=alert(1)>", false, ""}}}, {"Spirit Team", []JoinPlayer{{"WWWWWWWWWWWWWWWW", false, ""}}}}}
	j := &Join{Lobby: func(c string) JoinLobby {
		if c == code {
			return lobby
		}
		return JoinLobby{State: "closed"}
	}, Icon: func(id uint32) []byte {
		if id == 42 {
			return []byte("png")
		}
		return nil
	}}
	port := 0
	if os.Getenv("JOIN_SERVE") != "" {
		port = 42939
	}
	srv, err := Start(Config{Bind: "127.0.0.1", Port: port, DataDir: t.TempDir(), Store: st, Join: j})
	if err != nil {
		t.Fatal(err)
	}
	defer srv.Close()
	get := func(p string) (int, string, http.Header) {
		t.Helper()
		r, err := http.Get("http://" + srv.Addr() + p)
		if err != nil {
			t.Fatal(err)
		}
		defer r.Body.Close()
		b, _ := io.ReadAll(r.Body)
		return r.StatusCode, string(b), r.Header
	}
	if c, b, h := get("/join/" + code); c != 200 || !strings.Contains(b, "dawngatereborn://join/") || !strings.Contains(b, "not endorsed by or affiliated with EA") ||
		!strings.Contains(h.Get("Content-Security-Policy"), "default-src 'none'") || h.Get("Referrer-Policy") != "no-referrer" {
		t.Errorf("page %d %v", c, h)
	}
	if c, b, _ := get("/join/" + code + ".json"); c != 200 || !strings.Contains(b, `"state":"open"`) {
		t.Errorf("json %d %s", c, b)
	}
	if c, b, _ := get("/join/" + strings.Repeat("z", 22) + ".json"); c != 200 || !strings.Contains(b, `"state":"closed"`) {
		t.Errorf("unknown %d %s", c, b)
	}
	for p, want := range map[string]int{"/join/icon/0000002a.png": 200, "/join/icon/2b.png": 404, "/join/icon/zz.png": 404, "/join/": 404, "/join/short": 404, "/join/a/b": 404} {
		if c, _, _ := get(p); c != want {
			t.Errorf("%s: %d", p, c)
		}
	}
	// a stranger's browser learns names, icons and seats, nothing else
	_, b, _ := get("/join/" + code + ".json")
	for _, k := range regexp.MustCompile(`"(\w+)":`).FindAllStringSubmatch(b, -1) {
		if !slices.Contains([]string{"state", "title", "map", "players", "capacity", "teamCap", "teams", "name", "host", "icon"}, k[1]) {
			t.Errorf("the page tells %q", k[1])
		}
	}
	if strings.Contains(b, "<img") || strings.Contains(b, "<b>") {
		t.Errorf("unescaped: %s", b)
	}
	last := 0
	for range joinAsks {
		last, _, _ = get("/join/" + code + ".json")
	}
	if last != http.StatusTooManyRequests {
		t.Errorf("no limit: %d", last)
	}
	if c, _, _ := get("/join/" + code); c != 200 {
		t.Errorf("the page itself after the limit: %d", c)
	}
	off, err := Start(Config{Bind: "127.0.0.1", DataDir: t.TempDir(), Store: st})
	if err != nil {
		t.Fatal(err)
	}
	defer off.Close()
	if r, err := http.Get("http://" + off.Addr() + "/join/" + code); err != nil || r.StatusCode != 404 {
		t.Errorf("without Join: %v %v", r, err)
	}
	if port != 0 { // to look at in a browser
		time.Sleep(60 * time.Second)
	}
}

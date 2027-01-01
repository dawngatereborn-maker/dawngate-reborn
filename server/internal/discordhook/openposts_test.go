package discordhook

import (
	"io"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

// The file follows what Discord has: an open post is in it, one edited to its end, removed or found gone isn't, a
// refused edit or removal changes nothing, and other messages never get in.
func TestOpenPosts(t *testing.T) {
	path := filepath.Join(t.TempDir(), "open.json")
	l := &logs{}
	o := LoadOpenPosts(path, l.logf)
	rc := newReceiver(t) // the nth request's message is 1000+n
	status := 0
	rc.answer = func(n int, r request, w http.ResponseWriter) {
		if status != 0 && r.Method != http.MethodPost {
			w.WriteHeader(status)
			return
		}
		io.WriteString(w, `{"id":"`+string(rune('0'+n))+`"}`)
	}
	h, err := New(rc.url(), Options{AllowLocal: true, Open: o, Logf: l.logf, sleep: (&sleeps{}).sleep})
	if err != nil {
		t.Fatal(err)
	}
	defer h.Close(0)
	expect := func(what, want string) {
		t.Helper()
		if _, err := wait(t, h.Post(Message{Content: "done with what came before"})); err != nil {
			t.Fatal(err)
		}
		if got := strings.Join(LoadOpenPosts(path, l.logf).IDs(Lobby), " "); got != want {
			t.Errorf("%s: the file has %q, want %q", what, got, want)
		}
	}
	lobby := h.Post(Message{Build: func() Message { return Message{Content: "a", Open: Lobby} }})
	expect("posted", "1") // 2
	h.Edit(lobby, Message{Content: "b", Open: Lobby})
	expect("edited", "1") // 3, 4
	status = http.StatusForbidden
	h.Edit(lobby, Message{Content: "end"})
	h.Delete(lobby)
	expect("refused", "1") // 5, 6, 7
	status = http.StatusNotFound
	h.Edit(lobby, Message{Content: "c", Open: Lobby})
	expect("gone, so posted anew", "9") // 8 404, 9, :
	status = 0
	h.Edit(lobby, Message{Content: "end"})
	expect("ended", "")
	h.Edit(lobby, Message{Content: "open again", Open: Lobby})
	expect("open again", "9")
	status = http.StatusNotFound
	h.Delete(RefOf("9"))
	expect("already removed in Discord", "")

	// many that are gone already don't hold up the next message
	sl2 := &sleeps{}
	h2, _ := New(rc.url(), Options{AllowLocal: true, sleep: sl2.sleep})
	defer h2.Close(0)
	for range 5 {
		h2.Delete(RefOf("9"))
	}
	if _, err := wait(t, h2.Post(Message{Content: "x"})); err != nil || len(sl2.list()) != 0 {
		t.Errorf("waited %v (%v)", sl2.list(), err)
	}

	os.WriteFile(path, []byte(`[{"id":"12","event":"lobby"},{"id":"../3","event":"lobby"},{"event":"lobby"},{"id":"13","event":"queue"}]`), 0o644)
	if got := LoadOpenPosts(path, l.logf).IDs(Lobby); len(got) != 1 || got[0] != "12" {
		t.Errorf("ids %q", got)
	}
	os.WriteFile(path, []byte(`[{"id":"12`), 0o644)
	if got := LoadOpenPosts(path, l.logf).IDs(Lobby); len(got) != 0 || !strings.Contains(l.all(), "can't be read") {
		t.Errorf("half a file: %q\n%s", got, l.all())
	}
	var none *OpenPosts
	none.set("1", Lobby)
	if none.IDs(Lobby) != nil {
		t.Error("nil keeps something")
	}
}

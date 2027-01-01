package blaze

import (
	"io"
	"net/http"
	"net/http/httptest"
	"path/filepath"
	"strconv"
	"strings"
	"sync"
	"testing"
	"time"

	"dawngate/server/internal/discordhook"
)

// A server that dies leaves its lobbies' messages in Discord; the next one removes them, also when Discord refuses at
// first, and leaves the finished match's result and its own new lobby alone. A clean stop leaves nothing to remove.
func TestDiscordLobbyAfterCrash(t *testing.T) {
	var mu sync.Mutex
	there, refuse, next := map[string]bool{}, false, 100
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		mu.Lock()
		defer mu.Unlock()
		id := r.URL.Path[strings.LastIndexByte(r.URL.Path, '/')+1:]
		switch {
		case r.Method == http.MethodPost:
			next++
			id = strconv.Itoa(next)
			there[id] = true
		case r.Method == http.MethodDelete && refuse:
			w.WriteHeader(http.StatusForbidden)
			return
		case r.Method == http.MethodDelete:
			delete(there, id)
			w.WriteHeader(http.StatusNoContent)
			return
		}
		io.WriteString(w, `{"id":"`+id+`"}`)
	}))
	defer srv.Close()
	set := discordhook.DefaultSettings()
	set.AllowLocal, set.URLs.Lobby = true, srv.URL+"/api/webhooks/1/token"
	path := filepath.Join(t.TempDir(), "open.json")

	type run struct {
		hooks *discordhook.Hooks
		open  *discordhook.OpenPosts
		d     *DiscordLobbies
		mu    sync.Mutex
		later []func()
	}
	fire := func(r *run) {
		r.mu.Lock()
		fs := r.later
		r.later = nil
		r.mu.Unlock()
		for _, f := range fs {
			f()
		}
	}
	start := func() *run {
		r := &run{open: discordhook.LoadOpenPosts(path, t.Logf)}
		var err error
		if r.hooks, err = discordhook.Open(set, discordhook.Options{Open: r.open, MaxBackoff: time.Millisecond}); err != nil {
			t.Fatal(err)
		}
		r.d = NewDiscordLobbies(r.hooks.Hook(discordhook.Lobby), set)
		r.d.after = func(_ time.Duration, f func()) { r.mu.Lock(); r.later = append(r.later, f); r.mu.Unlock() }
		r.d.card = &lobbyCards{code: func(int64) string { return "" }}
		r.d.ClearLeft(r.open)
		return r
	}
	eventually := func(what, want string, got func() string) {
		t.Helper()
		for end := time.Now().Add(10 * time.Second); got() != want; time.Sleep(5 * time.Millisecond) {
			if time.Now().After(end) {
				t.Fatalf("%s: %q, want %q", what, got(), want)
			}
		}
	}
	listed := func(r *run) func() string {
		return func() string { return strings.Join(r.open.IDs(discordhook.Lobby), " ") }
	}
	inDiscord := func() string {
		mu.Lock()
		defer mu.Unlock()
		var ids []string
		for i := 101; i <= next; i++ {
			if there[strconv.Itoa(i)] {
				ids = append(ids, strconv.Itoa(i))
			}
		}
		return strings.Join(ids, " ")
	}

	one := start()
	lobby := func(r *run, gid int64, v LobbyView) { r.d.Changed(gid, func() LobbyView { return v }) }
	for gid := int64(1); gid <= 3; gid++ { // 101 stays open, 102 becomes a match, 103 a finished one
		v := open(gid, "Host", 1)
		one.d.Changed(gid, func() LobbyView { return v })
		fire(one)
		eventually("posted", strconv.Itoa(int(100+gid)), func() string { ids := one.open.IDs(discordhook.Lobby); return append(ids, "")[max(len(ids)-1, 0)] })
		if gid == 1 {
			continue
		}
		v.Open, v.Started, v.StartedAt = false, true, time.Now()
		if gid == 3 {
			v.Over = LobbyOver{Done: true, Winner: 1}
		}
		one.d.mu.Lock()
		one.d.posts[gid].lastSend = time.Time{} // past the throttle
		one.d.mu.Unlock()
		one.d.Changed(gid, nil)
	}
	eventually("the finished match is no longer listed", "101 102", listed(one))
	one.hooks.Close(0) // the crash: no Stop

	refuse = true
	two := start()
	lobby(two, 9, open(9, "New", 1))
	fire(two) // the new lobby's post, and the second try
	eventually("still refused", "101 102 104", listed(two))
	mu.Lock()
	refuse = false
	mu.Unlock()
	fire(two)
	eventually("cleared", "104", listed(two))
	if got := inDiscord(); got != "103 104" {
		t.Errorf("in Discord: %s, want the result and the new lobby", got)
	}
	fire(two)
	two.mu.Lock()
	if len(two.later) != 0 {
		t.Error("it still tries with nothing left")
	}
	two.mu.Unlock()
	two.d.Stop()
	two.hooks.Close(10 * time.Second)
	if got := inDiscord(); got != "103" || len(discordhook.LoadOpenPosts(path, t.Logf).IDs(discordhook.Lobby)) != 0 {
		t.Errorf("after a clean stop: %s in Discord, listed %v", got, discordhook.LoadOpenPosts(path, t.Logf).IDs(discordhook.Lobby))
	}
}

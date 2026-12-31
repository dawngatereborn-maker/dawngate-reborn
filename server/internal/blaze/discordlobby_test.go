package blaze

import (
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"dawngate/server/internal/discordhook"
	"dawngate/server/internal/golden"
	"dawngate/server/internal/tdf"
)

// lobbyRig drives a DiscordLobbies with a fake clock and fake timers.
type lobbyRig struct {
	*queueRig
	d *DiscordLobbies
	v map[int64]*LobbyView
}

func newLobbyRig(t *testing.T, names bool) *lobbyRig {
	r := &lobbyRig{queueRig: newQueueRig(t, discordhook.DefaultSettings()), v: map[int64]*LobbyView{}}
	r.d = newDiscordLobbies(r.hook, names, func() time.Time { return r.now }, func(_ time.Duration, f func()) { r.pending = append(r.pending, f) })
	return r
}

func (r *lobbyRig) set(gid int64, v LobbyView) {
	r.v[gid] = &v
	r.d.Changed(gid, func() LobbyView { return *r.v[gid] })
}

func open(host int64, name string, players int) LobbyView {
	return LobbyView{Host: host, HostName: name, Players: players, Capacity: 10, Open: true}
}

func TestDiscordLobbySequence(t *testing.T) {
	r := newLobbyRig(t, true)
	const tail = " · join it from the custom games list"
	r.set(1, open(7, "Alice", 1))
	r.set(1, open(7, "Alice", 2))
	r.expect("within the delay")
	r.advance(lobbyPostDelay)
	r.fire()
	r.expect("first post", "post: **Alice** opened a custom game · 2/10 players"+tail)
	r.set(1, open(7, "Alice", 3)) // within the throttle: one edit later, with the newest state
	r.set(1, open(7, "Alice", 4))
	r.expect("throttled")
	r.advance(queueEditEvery)
	r.fire()
	r.expect("one edit", "edit: **Alice** opened a custom game · 4/10 players"+tail)
	r.advance(time.Minute)
	r.set(1, open(7, "Alice", 4))
	r.expect("nothing changed")
	r.set(1, open(7, "Alice", 10))
	r.expect("full", "edit: **Alice** opened a custom game · 10/10 players · full")
	v := open(7, "Alice", 9)
	v.Open, v.Started, v.Bots = false, true, 1
	r.set(1, v)
	r.expect("start", "edit: **Custom game started**: 9 players + 1 bot")
	r.set(1, v)
	r.d.Gone(1)
	r.expect("after the end")

	// the same host again within the gap: none; another host: its own message; bots; closed
	r.set(2, open(7, "Alice", 1))
	v = open(8, "Bob", 1)
	v.BotsFill = true
	r.set(3, v)
	r.advance(lobbyPostDelay)
	r.fire()
	r.expect("gap", "post: **Bob** opened a custom game · 1/10 players"+tail+", bots fill the open seats")
	r.d.Gone(2)
	r.d.Gone(3)
	r.expect("closed", "edit: "+lobbyClosedText)
	// past the gap
	r.advance(lobbyPostHostGap)
	r.set(4, open(7, "Alice", 1))
	r.fire()
	r.expect("past the gap", "post: **Alice** opened a custom game · 1/10 players"+tail)
	// the server stops
	r.d.Stop()
	r.expect("stop", "edit: "+lobbyClosedText)
	r.set(5, open(9, "Cid", 1))
	r.fire()
	r.expect("after the stop")
}

// A private lobby has no message; one made private within the delay neither; one made private later shows as closed.
func TestDiscordLobbyPrivate(t *testing.T) {
	r := newLobbyRig(t, false)
	private := open(7, "Alice", 1)
	private.Open = false
	r.set(1, private)
	r.set(2, open(8, "Bob", 1))
	r.set(2, private)
	r.fire()
	r.expect("private")
	r.set(2, open(8, "Bob", 1))
	r.fire()
	r.expect("public", "post: A player opened a custom game · 1/10 players · join it from the custom games list")
	r.advance(time.Minute)
	r.set(2, private)
	r.expect("private again", "edit: "+lobbyClosedText)
	r.d.Gone(2)
	r.expect("its end says nothing more")
}

// No message can ping anyone, whatever a host is called: the text holds no usable mention and Discord is told to
// parse none and allow no role, also with a ping role set for the PvP queue.
func TestDiscordLobbyNoMention(t *testing.T) {
	bodies := make(chan string, 16)
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, req *http.Request) {
		b, _ := io.ReadAll(req.Body)
		bodies <- string(b)
		w.Header().Set("Content-Type", "application/json")
		io.WriteString(w, `{"id":"1"}`)
	}))
	defer srv.Close()
	set := discordhook.DefaultSettings()
	set.PingRole, set.AllowLocal, set.URLs.Lobby = testRole, true, srv.URL+"/api/webhooks/1/token"
	hooks, err := discordhook.Open(set, discordhook.Options{})
	if err != nil {
		t.Fatal(err)
	}
	defer hooks.Close(0)
	if hooks.Hook(discordhook.Queue) != nil || hooks.Hook(discordhook.Result) != nil {
		t.Error("the lobby's webhook serves other events")
	}
	for i, name := range []string{"@everyone", "@here", "<@&" + testRole + ">", "<@123456789012345678>", "@\u200beveryone", "a @everyone b"} {
		var timers []func()
		d := NewDiscordLobbies(hooks.Hook(discordhook.Lobby), set)
		d.after = func(_ time.Duration, f func()) { timers = append(timers, f) }
		v := open(int64(i+1), name, 1)
		d.Changed(1, func() LobbyView { return v })
		timers[0]()
		select {
		case body := <-bodies:
			if !strings.Contains(body, `"allowed_mentions":{"parse":[]}`) {
				t.Errorf("%q: mentions not turned off: %s", name, body)
			}
			for _, bad := range []string{"@everyone", "@here", "<@", "@&", `\u003c@`} {
				if strings.Contains(body, bad) {
					t.Errorf("%q: %q in %s", name, bad, body)
				}
			}
		case <-time.After(5 * time.Second):
			t.Fatal("no post")
		}
	}
}

// A real lobby on a server: the post shows its host and players (no spectators, never the lobby's name), follows a
// join, and ends when the match starts.
func TestDiscordLobbyServer(t *testing.T) {
	r := newLobbyRig(t, true)
	ts := newTCPServer(t, func(s *Server) { s.SetDiscordLobbies(r.d) })
	g := golden.Load(t)
	timers := func() int { r.d.mu.Lock(); defer r.d.mu.Unlock(); return len(r.pending) }
	wait := func(what string, ok func() bool) {
		t.Helper()
		for i := 0; !ok(); i++ {
			if i == 300 {
				t.Fatalf("no %s", what)
			}
			time.Sleep(10 * time.Millisecond)
		}
	}
	a, b, c := ts.client("alpha@example.com"), ts.client("bravo@example.com"), ts.client("charlie@example.com")
	a.openLobby(g)
	wait("planned post", func() bool { return timers() == 1 })
	wantReply(t, "join", b.gm(CmdGameManagerJoinGame, golden.Bytes(t, decodeCase(t, g, "joingame_browser_request"))))
	wantReply(t, "spectate", c.gm(CmdGameManagerJoinGame, golden.Bytes(t, decodeCase(t, g, "joingame_spectate_request"))))
	r.fire()
	r.expect("post", "post: **"+discordhook.Escape(a.name)+"** opened a custom game · 2/10 players · join it from the custom games list")
	hg := ts.s.hosted.get(1)
	hg.mu.Lock()
	hg.game.Attrs = mergeAttrs(hg.game.Attrs, []tdf.Pair{tdf.KV(AttrPrivateMatch, "1")})
	hg.mu.Unlock()
	if v := hg.lobbyView(); v.Open {
		t.Error("a private lobby counts as open")
	}
	hg.setState(GameStateInGame)
	wait("end", func() bool {
		r.hook.mu.Lock()
		defer r.hook.mu.Unlock()
		return len(r.hook.ops) > 0
	})
	r.expect("start", "edit: **Custom game started**: 2 players")
}

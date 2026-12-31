package blaze

import (
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"strconv"
	"strings"
	"testing"
	"time"

	"dawngate/server/internal/discordhook"
	"dawngate/server/internal/gmshost"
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
	r.advance(LobbyPostDelay)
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
	r.advance(LobbyPostDelay)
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

// The card style: the picture, the button while a seat is free, the times, the match's start, winner and length.
func TestDiscordLobbyCard(t *testing.T) {
	r := newLobbyRig(t, true)
	var drawn []LobbyPicture
	fail := false
	r.d.card = &lobbyCards{LobbyCards: LobbyCards{Join: "https://example.org/api", Draw: func(p LobbyPicture) ([]byte, error) {
		if fail {
			panic("no paint")
		}
		drawn = append(drawn, p)
		return []byte("jpeg"), nil
	}}, code: func(gid int64) string { return "CODE" + strconv.FormatInt(gid, 10) }}
	h := &cardHook{}
	r.d.hook = h
	view := func(n int) LobbyView {
		v := open(7, "Al*ce", n)
		v.TeamCap, v.Map = 5, "The Dawngate"
		for i := range n {
			v.Teams[i%2] = append(v.Teams[i%2], LobbySeat{ID: int64(i + 7), Name: fmt.Sprintf("P%d", i), Host: i == 0})
		}
		return v
	}
	r.set(1, view(3))
	opened := discordhook.Timestamp(r.now, "R")
	r.advance(LobbyPostDelay)
	r.fire()
	step := func(what, title, desc string, button, picture bool) discordhook.Message {
		t.Helper()
		m, ok := h.take()
		if !ok {
			t.Fatalf("%s: nothing sent", what)
		}
		e := m.Embeds[0]
		if e.Title != title || e.Description != desc || (len(m.Buttons) > 0) != button || (e.Image != nil) != picture || (len(m.Files) > 0) != picture || !m.Live {
			t.Errorf("%s: %+v", what, m)
		}
		return m
	}
	m := step("open", `Al\*ce opened a custom game`, "**7 open seats** · opened "+opened, true, true)
	if m.Buttons[0].URL != "https://example.org/api/join/CODE1" {
		t.Errorf("button %q", m.Buttons[0].URL)
	}
	if p := drawn[0]; p.Title != "Al*ce's lobby" || p.Line != "The Dawngate · 3 of 10 players" || len(p.Teams[0]) != 2 || !p.Teams[0][0].Host {
		t.Errorf("picture %+v", p)
	}
	next := func(v LobbyView) { r.advance(time.Minute); r.set(1, v) }
	next(view(9))
	step("nine", `Al\*ce opened a custom game`, "**1 seat left** in the Spirit Team · opened "+opened, true, true)
	next(view(10))
	step("full", `Al\*ce opened a custom game`, "The lobby is full · opened "+opened, false, true)
	v := view(10)
	v.Open, v.Started, v.Picking = false, true, true
	next(v)
	step("picking", "Match starting", "Players are choosing their Shapers", false, true)
	if p := drawn[len(drawn)-1]; p.Title != "Al*ce's match" || p.Line != "The Dawngate · Choosing Shapers" || p.Teams[0][0].Sub != "Choosing" {
		t.Errorf("picking %+v", p)
	}
	v = view(9)
	v.Open, v.Started, v.StartedAt, v.Bots, v.Pick, v.HostName, v.Host = false, true, r.now, 1, "Blind pick", "", 0 // the host left
	v.Teams[0][0].Shaper, v.Teams[0][0].Portrait = "Raina", "PC_Guardian"
	next(v)
	step("started", "Match running", "Started "+discordhook.Timestamp(v.StartedAt, "R"), false, true)
	if p := drawn[len(drawn)-1]; p.Title != "Al*ce's match" || p.Line != "The Dawngate · Blind pick · 9 players and 1 bot" || p.Empty != "Bot" ||
		p.Teams[0][0].Sub != "Raina" || p.Teams[0][0].Class != "PC_Guardian" || !p.Teams[0][0].Host {
		t.Errorf("running %+v", p)
	}
	r.d.Gone(1) // out of the game browser: not the match's end
	if m, ok := h.take(); ok {
		t.Errorf("the started match's leaving the browser sent %+v", m)
	}
	v.Over = LobbyOver{Done: true, Winner: 2, Length: 32*time.Minute + 10*time.Second, At: r.now}
	v.Teams[0][0].Score = "9/4/14"
	next(v)
	step("over", "Spirit Team won", "Game time **32:10** · ended "+discordhook.Timestamp(v.Over.At, "R"), false, true)
	if p := drawn[len(drawn)-1]; p.Line != "The Dawngate · Spirit Team won in 32:10" || p.Winner != 2 || p.Teams[0][0].Score != "9/4/14" {
		t.Errorf("over %+v", p)
	}
	r.d.Gone(1)
	if m, ok := h.take(); ok {
		t.Errorf("after the end: %+v", m)
	}
	// a renderer that fails: the names as text; closed: no picture, no button
	fail = true
	r.advance(lobbyPostHostGap)
	r.set(2, view(3))
	r.fire()
	m, _ = h.take()
	if f := m.Embeds[0].Fields; len(f) != 2 || f[0].Name != "Mortal Team 2/5" || f[0].Value != "P0 (host)\nP2\n*3 open*" || len(m.Files) != 0 {
		t.Errorf("without a picture: %+v", m)
	}
	r.d.Gone(2)
	step("closed", "Custom game closed", `Hosted by **Al\*ce**`, false, false)
	if h.deleted != 0 {
		t.Error("removed at once")
	}
	r.advance(LobbyTidyAfter)
	r.fire()
	if h.deleted != 1 {
		t.Errorf("%d removed, want the closed lobby's alone", h.deleted)
	}
	// gone private with its match: nothing of it is shown; the server's stop removes the closed card
	fail = false
	r.advance(lobbyPostHostGap)
	r.set(3, view(3))
	r.fire()
	h.take()
	v = view(3)
	v.Open, v.Started, v.Private = false, true, true
	r.advance(time.Minute)
	r.set(3, v)
	step("private match", "Custom game closed", `Hosted by **Al\*ce**`, false, false)
	r.d.Stop()
	if _, ok := h.take(); ok || h.deleted != 2 {
		t.Errorf("stop: %d removed", h.deleted)
	}
}

// cardHook keeps the messages as the sender would send them (built).
type cardHook struct {
	ms      []discordhook.Message
	deleted int
}

func (h *cardHook) Delete(*discordhook.Ref) { h.deleted++ }

func (h *cardHook) add(m discordhook.Message) {
	if m.Build != nil {
		m = m.Build()
	}
	h.ms = append(h.ms, m)
}
func (h *cardHook) Post(m discordhook.Message) *discordhook.Ref    { h.add(m); return nil }
func (h *cardHook) Edit(_ *discordhook.Ref, m discordhook.Message) { h.add(m) }
func (h *cardHook) take() (discordhook.Message, bool) {
	if len(h.ms) == 0 {
		return discordhook.Message{}, false
	}
	m := h.ms[0]
	h.ms = h.ms[1:]
	return m, true
}

// The server's own code for a public lobby: anyone may redeem it, it opens the join page, and it dies with the lobby
// going private or starting. A member's own code never opens the page.
func TestPublicJoinCode(t *testing.T) {
	r := newLobbyRig(t, true)
	ts := newTCPServer(t, func(s *Server) { s.SetDiscordLobbyCards(r.d, LobbyCards{}); s.SetDiscordLobbies(r.d) })
	g := golden.Load(t)
	a, b := ts.client("alpha@example.com"), ts.client("bravo@example.com")
	a.openLobby(g)
	hg := ts.s.hosted.get(1)
	st, _ := ts.s.joinStateOf(joinTarget{JoinTargetGame, 1})
	own := ts.s.joins.issue(joinTarget{JoinTargetGame, 1}, st.members[0], st)
	if j := ts.s.JoinLobby(own); j.State != "closed" {
		t.Errorf("a member's own code opens the join page: %+v", j)
	}
	code := ts.s.publicJoinCode(1)
	if code == "" || code != ts.s.publicJoinCode(1) {
		t.Fatalf("code %q", code)
	}
	if j := ts.s.JoinLobby(code); j.State != "open" || j.Players != 1 || len(j.Teams[0])+len(j.Teams[1]) != 1 || j.Title != a.name+"'s lobby" {
		t.Errorf("join page %+v", j)
	}
	_, p, _ := ts.s.Store.PersonaByName(b.name)
	if out, note := ts.s.redeemJoinCode(p.ID, code); out.Reason != JoinOK || note == nil {
		t.Errorf("redeem: %+v", out)
	}
	ts.s.joins.mu.Lock() // the member that also had it leaves: the code stays
	ts.s.joins.byCode[code].holders = []int64{publicHolder}
	ts.s.joins.mu.Unlock()
	ts.s.sweepJoinCodes()
	if ts.s.publicJoinCode(1) != code {
		t.Error("the public code went with its member")
	}
	hg.mu.Lock()
	hg.game.Attrs = mergeAttrs(hg.game.Attrs, []tdf.Pair{tdf.KV(AttrPrivateMatch, "1")})
	hg.mu.Unlock()
	if c := ts.s.publicJoinCode(1); c != "" {
		t.Errorf("a private lobby's code %q", c)
	}
	if out, note := ts.s.redeemJoinCode(p.ID, code); out.Reason == JoinOK || note != nil {
		t.Errorf("private: %+v", out)
	}
	if j := ts.s.JoinLobby(code); j.State != "closed" || j.Title != "" {
		t.Errorf("private join page %+v", j)
	}
}

// What a real game's view says from START to the end: picks stay hidden until the host's inGame, a player who left
// stays on the card, and a game that dies in shaper select counts as closed.
func TestLobbyViewMatch(t *testing.T) {
	ts := newTCPServer(t, nil)
	g := golden.Load(t)
	a, b := ts.client("alpha@example.com"), ts.client("bravo@example.com")
	a.openLobby(g)
	wantReply(t, "join", b.gm(CmdGameManagerJoinGame, golden.Bytes(t, decodeCase(t, g, "joingame_browser_request"))))
	hg := ts.s.hosted.get(1)
	if v := hg.lobbyView(); !v.Open || v.Picking || v.Pick != "Blind pick" {
		t.Errorf("open: %+v", v)
	}
	hg.mu.Lock()
	hg.custom.draft = &draftRun{}
	hg.mu.Unlock()
	if v := hg.lobbyView(); v.Open || !v.Picking {
		t.Errorf("draft: %+v", v)
	}
	hg.mu.Lock()
	hg.custom.draft = nil
	hg.players[0].shaper = "Guardian"
	hg.mu.Unlock()
	hg.setState(GameStateInGame) // the admin's START
	v := hg.lobbyView()
	if !v.Started || !v.Picking || strings.Contains(fmt.Sprint(v), "Guardian") {
		t.Errorf("shaper select: %+v", v)
	}
	hg.mu.Lock()
	hg.ended = true
	hg.mu.Unlock()
	if v := hg.lobbyView(); v.Started || v.Over.Done {
		t.Errorf("died in shaper select: %+v", v)
	}
	hg.mu.Lock()
	hg.ended, hg.playingAt = false, ts.s.Now()
	hg.players[0].removed = true
	hg.finishes = map[int64]gmshost.PlayerFinish{hg.players[0].p.ID: {Stats: map[string]int64{"kills": 9, "deaths": 4, "assists": 14}}}
	hg.mu.Unlock()
	v = hg.lobbyView()
	if s := append(v.Teams[0], v.Teams[1]...); v.Picking || v.Players != 2 || len(s) != 2 || !strings.Contains(fmt.Sprint(s), "PC_Guardian") || strings.Contains(fmt.Sprint(s), "9/4/14") {
		t.Errorf("running: %+v", v)
	}
	hg.mu.Lock()
	hg.over = LobbyOver{Done: true, Winner: 1}
	hg.mu.Unlock()
	if v := hg.lobbyView(); !strings.Contains(fmt.Sprint(v.Teams), "9/4/14") {
		t.Errorf("over: %+v", v)
	}
}

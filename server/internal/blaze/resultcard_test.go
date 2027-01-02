package blaze

import (
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"testing"
	"time"

	"dawngate/server/internal/content"
	"dawngate/server/internal/discordhook"
	"dawngate/server/internal/gmshost"
	"dawngate/server/internal/golden"
)

// Two lobbies at once, and a host's second one right after its first: each has its own message with its host's name; the
// closed first one makes way at once.
func TestDiscordLobbiesAtOnce(t *testing.T) {
	r := newLobbyRig(t, true)
	r.d.card = &lobbyCards{}
	h := &cardHook{}
	r.d.hook = h
	title := func() string {
		m, ok := h.take()
		if !ok {
			return ""
		}
		return m.Embeds[0].Title
	}
	r.set(1, open(7, "Angel", 3))
	r.set(2, open(8, "Eirikr", 1))
	r.advance(LobbyPostDelay)
	r.fire()
	if a, b := title(), title(); a != "Angel opened a custom game" || b != "Eirikr opened a custom game" {
		t.Errorf("two lobbies: %q, %q", a, b)
	}
	r.d.Gone(2) // Eirikr leaves and opens another at once
	if got := title(); got != "Custom game closed" {
		t.Errorf("closed: %q", got)
	}
	r.set(3, open(8, "Eirikr", 1))
	tidy := r.pending[0] // the closed one's removal, later
	r.pending = r.pending[1:]
	r.advance(LobbyPostDelay)
	r.fire()
	if got := title(); got != "Eirikr opened a custom game" || fmt.Sprint(h.gone) != "[2]" {
		t.Errorf("the host's second lobby: %q, removed %v", got, h.gone)
	}
	tidy()
	r.advance(time.Minute)
	r.set(1, open(7, "Angel", 4)) // the other lobby goes on
	if got := title(); got != "Angel opened a custom game" || len(h.gone) != 1 {
		t.Errorf("the first lobby: %q, removed %v", got, h.gone)
	}
}

// standIn is a Discord that keeps what is posted, edited and removed; refuse fails the posts that hold it.
type standIn struct {
	*httptest.Server
	mu     sync.Mutex
	refuse string
	slow   time.Duration
	n      int
	msgs   map[string]string
}

func newStandIn(t *testing.T) *standIn {
	d := &standIn{msgs: map[string]string{}}
	d.Server = httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		b, _ := io.ReadAll(r.Body)
		time.Sleep(d.slow)
		d.mu.Lock()
		defer d.mu.Unlock()
		id := r.URL.Path[strings.LastIndex(r.URL.Path, "/")+1:]
		switch r.Method {
		case http.MethodPost:
			if d.refuse != "" && strings.Contains(string(b), d.refuse) {
				w.WriteHeader(http.StatusBadRequest)
				return
			}
			d.n++
			id = fmt.Sprint(d.n)
			d.msgs[id] = string(b)
		case http.MethodPatch:
			d.msgs[id] = string(b)
		case http.MethodDelete:
			delete(d.msgs, id)
			w.WriteHeader(http.StatusNoContent)
			return
		}
		fmt.Fprintf(w, `{"id":%q}`, id)
	}))
	t.Cleanup(d.Close)
	return d
}

func (d *standIn) has(want string) int {
	d.mu.Lock()
	defer d.mu.Unlock()
	n := 0
	for _, m := range d.msgs {
		if strings.Contains(m, want) {
			n++
		}
	}
	return n
}

// One channel for both: the lobby's message goes when the result is there, which stays through the server's stop; it
// shows the result itself when the result can't be posted; a match without a result post goes later; in a channel of
// its own it stays.
func TestDiscordLobbyMakesWay(t *testing.T) {
	for _, c := range []struct {
		name          string
		one, refused  bool
		posted        bool
		lobby, result int // messages left
	}{
		{"one channel", true, false, true, 0, 1},
		{"result refused", true, true, true, 1, 0},
		{"no result", true, false, false, 0, 0},
		{"two channels", false, false, true, 1, 1},
	} {
		dc := newStandIn(t)
		if c.refused {
			dc.refuse = "the result"
		}
		h, err := discordhook.New(dc.URL+"/api/webhooks/1/x", discordhook.Options{AllowLocal: true, MaxBackoff: time.Millisecond})
		if err != nil {
			t.Fatal(err)
		}
		var timers []func()
		var drawn []ResultImage
		d := newDiscordLobbies(h, false, time.Now, func(_ time.Duration, f func()) { timers = append(timers, f) })
		d.oneChannel = c.one
		d.card = &lobbyCards{LobbyCards: LobbyCards{Draw: func(LobbyPicture) ([]byte, error) { return []byte("teams"), nil },
			Result: func(i ResultImage) ([]byte, error) { drawn = append(drawn, i); return []byte("full"), nil }}}
		v := open(7, "Alice", 2)
		d.Changed(1, func() LobbyView { return v })
		timers[0]()
		timers = nil
		v.Open, v.Started, v.StartedAt = false, true, time.Now()
		img := ResultImage{Winner: 2, Rows: []ResultRow{{Team: 1, Name: "Alice"}}}
		v.Over = LobbyOver{Done: true, Winner: 2, Result: &img}
		var ref *discordhook.Ref
		if c.posted {
			ref = h.Post(discordhook.Message{Content: "the result", Silent: true})
		}
		d.Ended(1, ref)
		for _, f := range timers {
			f()
		}
		for end := time.Now().Add(5 * time.Second); dc.has("lobby-1-") != c.lobby || dc.has("the result") != c.result || c.lobby == 1 && dc.has("full") != 1; {
			if time.Now().After(end) {
				t.Fatalf("%s: %q", c.name, dc.msgs)
			}
			time.Sleep(5 * time.Millisecond)
		}
		d.Stop()
		h.Close(5 * time.Second)
		if c.lobby == 1 && (len(drawn) != 1 || drawn[0].Rows[0].Name != "" || img.Rows[0].Name != "Alice") {
			t.Errorf("%s: drawn %+v", c.name, drawn) // names are off
		}
		if dc.has("lobby-1-") != c.lobby || dc.has("the result") != c.result {
			t.Errorf("%s: after the stop %q", c.name, dc.msgs)
		}
		if c.result == 1 && dc.has(`"flags":4096`) != 1 {
			t.Errorf("%s: the result isn't silent: %q", c.name, dc.msgs)
		}
	}
}

// A whole custom game on a server with one webhook for both, its Discord slow: the lobby's post, the match, then the
// result alone, with both players, their Shapers and the kills. The match's end doesn't wait for Discord.
func TestDiscordWholeMatch(t *testing.T) {
	dc := newStandIn(t)
	dc.slow = 500 * time.Millisecond
	old := LobbyPostDelay
	LobbyPostDelay = 0
	defer func() { LobbyPostDelay = old }()
	set := discordhook.DefaultSettings()
	set.AllowLocal, set.ResultStyle = true, discordhook.StyleCard
	set.URLs.Lobby = dc.URL + "/api/webhooks/1/x"
	set.URLs.Result = set.URLs.Lobby
	hooks, err := discordhook.Open(set, discordhook.Options{})
	if err != nil {
		t.Fatal(err)
	}
	defer hooks.Close(0)
	drawn := make(chan ResultImage, 4)
	draw := func(i ResultImage) ([]byte, error) { drawn <- i; return []byte("full"), nil }
	end := make(chan struct{})
	var finished time.Time
	var hosts *gmshost.Manager
	ts := newTCPServer(t, func(s *Server) {
		s.Content = loadFixtureContent(t)
		s.SetResultPosts(ResultPosts{Hook: hooks.Hook(discordhook.Result), Settings: set, Image: draw})
		d := NewDiscordLobbies(hooks.Hook(discordhook.Lobby), set)
		s.SetDiscordLobbyCards(d, LobbyCards{Draw: func(LobbyPicture) ([]byte, error) { return []byte("teams"), nil }, Result: draw},
			hooks.Hook(discordhook.Lobby) == hooks.Hook(discordhook.Result))
		s.SetDiscordLobbies(d)
		l := &gmshost.FakeLauncher{Run: func(env gmshost.Env, p *gmshost.FakeProcess) {
			gmshost.PlayHost(env, p, func(h *gmshost.HostConn, cg gmshost.CreateGame) error {
				for {
					m, err := h.Recv(0)
					if err != nil {
						return err
					}
					sg, ok := m.(gmshost.StartGame)
					if !ok {
						continue
					}
					for _, r := range sg.Roster {
						h.Send(gmshost.AddPlayer{User: r.User, Index: r.Index})
					}
					h.Send(gmshost.GMSUpdate{Phase: gmshost.PhaseInGame})
					<-end
					for i, r := range sg.Roster {
						h.Send(gmshost.SeatStats{Index: r.Index, User: r.User, Team: i%2 + 1, Noun: int64(content.AssetID("ember.Noun")),
							Stats: map[string]int64{"kills": int64(5 + i), "gold": 9000}})
						h.Send(gmshost.PlayerFinish{User: r.User, Stats: kda("ember.Noun", int64(5+i), 1, 2)})
					}
					h.Send(gmshost.FinishGame{WinnerTeam: 1, DurationMs: 1930000, Reason: "guardian"})
					finished = time.Now()
					return nil
				}
			})
		}}
		hosts = gmshost.NewManager(gmshost.Config{Log: s.Log, Launcher: l, Pool: gmshost.NewPool(GMSPort+5, GMSPort+6), ExitTimeout: time.Second})
		if err := hosts.Listen("127.0.0.1:0"); err != nil {
			t.Fatal(err)
		}
		s.Hosts = hosts
	})
	t.Cleanup(hosts.Close)
	until := func(what string, ok func() bool) {
		t.Helper()
		for end := time.Now().Add(15 * time.Second); !ok(); time.Sleep(10 * time.Millisecond) {
			if time.Now().After(end) {
				t.Fatalf("no %s: %q\n%s", what, dc.msgs, ts.log.String())
			}
		}
	}
	g := golden.Load(t)
	a, b := ts.client("alpha@example.com"), ts.client("bravo@example.com")
	a.openLobby(g)
	wantReply(t, "join", b.gm(CmdGameManagerJoinGame, golden.Bytes(t, decodeCase(t, g, "joingame_browser_request"))))
	until("lobby post", func() bool { return dc.has(a.name+" opened a custom game") == 1 })
	wantReply(t, "start", a.gm(CmdGameManagerAdvanceGameState, golden.Bytes(t, decodeCase(t, g, "advancegamestate_request"))))
	until("running post", func() bool { return dc.has(`"title":"Match running"`) == 1 })
	close(end)
	until("end of the match", func() bool { return hosts.Running() == 0 })
	if took := time.Since(finished); took > 400*time.Millisecond { // less than one answer of this Discord
		t.Errorf("the match's end took %s", took)
	}
	until("result alone", func() bool { return dc.has("") == 1 && dc.has(`"title":"Custom game: Mortal Team won"`) == 1 })
	i := <-drawn
	if len(i.Rows) != 2 || i.Rows[0].Name != a.name || i.Rows[0].Shaper != "Ember" || i.Line != "5 to 6 in 32:10" && i.Line != "11 to 0 in 32:10" {
		t.Errorf("the picture %+v", i)
	}
}

// What the card says for each kind of end, and which matches it leaves out.
func TestResultCard(t *testing.T) {
	r := matchResult{GameID: 3, Kind: kindCustom, WinnerTeam: 1, Reason: "guardian", Duration: 32*time.Minute + 10*time.Second,
		Players: make([]resultPlayer, 2), Rows: []ResultRow{{Team: 1, Kills: 30}, {Team: 1, Kills: 2}, {Team: 2, Kills: 20}}}
	for _, c := range []struct {
		set              func(*matchResult)
		title, line, how string
	}{
		{func(*matchResult) {}, "Mortal Team won", "32 to 20 in 32:10", "The Spirit Guardian fell"},
		{func(r *matchResult) { r.WinnerTeam = 2; r.Reason = "surrender" }, "Spirit Team won", "20 to 32 in 32:10", "Mortal Team surrendered"},
		{func(r *matchResult) { r.Reason, r.Kills, r.KillsKnown = ReasonKills, [2]int64{21, 9}, true }, "Mortal Team won", "21 to 9 in 32:10", "Mortal Team won the kill race 21–9"},
		{func(r *matchResult) { r.Reason = "?" }, "Mortal Team won", "32 to 20 in 32:10", ""},
		{func(r *matchResult) { r.WinnerTeam = 0 }, "No winner", "32 to 20 in 32:10", ""},
	} {
		x := r
		c.set(&x)
		if i := x.card(); i.Title != c.title || i.Line != c.line || i.How != c.how {
			t.Errorf("%q, %q, %q; want %q, %q, %q", i.Title, i.Line, i.How, c.title, c.line, c.how)
		}
	}
	if why := resultSkipped(r, false); why != "" {
		t.Errorf("left out: %s", why)
	}
	short, alone := r, r
	short.Duration, alone.Players = 4*time.Minute+59*time.Second, alone.Players[:1]
	for _, why := range []string{resultSkipped(r, true), resultSkipped(short, false), resultSkipped(alone, false)} {
		if why == "" {
			t.Error("posted a match it leaves out")
		}
	}
	// the message: the picture alone; without one the rows, with the teams' names
	hg := &hostedGame{s: &Server{Log: newTestLog(t)}}
	rp := &ResultPosts{Image: func(ResultImage) ([]byte, error) { return []byte("jpeg"), nil }}
	m := hg.cardMessage(rp, r, resultMessage(r, true, nil)).Build()
	if e := m.Embeds[0]; e.Title != "Custom game: Mortal Team won" || e.Color != teamColors[0] || e.Description != "" || len(e.Fields) != 0 || len(m.Files) != 1 || !m.Silent || m.Open != "" {
		t.Errorf("message %+v", m)
	}
	rp.Image = func(ResultImage) ([]byte, error) { return nil, errors.New("no paint") }
	m = hg.cardMessage(rp, r, resultMessage(r, true, nil)).Build()
	if e := m.Embeds[0]; len(e.Fields) != 2 || e.Fields[0].Name != "Mortal Team (won)" || e.Description != "Spirit Team's Guardian fell after 32:10" || len(m.Files) != 0 {
		t.Errorf("without a picture %+v", m)
	}
}

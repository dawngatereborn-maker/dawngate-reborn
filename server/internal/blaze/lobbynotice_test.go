package blaze

import (
	"strings"
	"testing"
	"time"

	"dawngate/server/internal/golden"
	"dawngate/server/internal/tdf"
)

func TestLobbyNoticeText(t *testing.T) {
	const tail = " opened a custom game. Join it from the custom games list."
	for in, want := range map[string]string{"Decade": "Decade" + tail, "<b>x</b>": "A player" + tail, "": "A player" + tail,
		strings.Repeat("x", NoticeMaxRunes): "A player" + tail} {
		if got := LobbyNoticeText(in); got != want {
			t.Errorf("%q: %q, want %q", in, got, want)
		}
	}
}

// noticeServer is a server with the lobby notice on, whose planned notices the test sends itself.
func noticeServer(t *testing.T, on bool) (*tcpServer, *fakeClock) {
	clock := &fakeClock{t: time.Unix(1_800_000_000, 0)}
	return newTCPServer(t, func(s *Server) { s.Now, s.LobbyNotice, s.lobbyNoticeDelay = clock.now, on, time.Hour }), clock
}

// lobbyNote waits for a system message and returns its TAG and attributes.
func (tc *tcpClient) lobbyNote() (int64, map[int64]string) {
	tc.t.Helper()
	pyld, _ := decode(tc.t, tc.note(ComponentMessaging, NotifyMessageID)).Sub("PYLD")
	m, _ := ClientMessageFromRequest(pyld)
	attrs := map[int64]string{}
	for _, a := range m.Attrs {
		attrs[a.Key] = a.Value
	}
	return m.Tag, attrs
}

func (tc *tcpClient) openLobby(g *golden.Data) {
	tc.t.Helper()
	wantReply(tc.t, "create", tc.gm(CmdGameManagerResetDedicatedServer,
		golden.Bytes(tc.t, decodeCase(tc.t, g, "resetdedicatedserver_custom_request"))))
	tc.note(ComponentGameManager, NotifyGameSetupID)
}

// The players outside games get the notice once, those in a lobby don't; a second lobby waits for the gap between
// notices, the same admin's for its own.
func TestLobbyNotice(t *testing.T) {
	ts, clock := noticeServer(t, true)
	g := golden.Load(t)
	a, b, c := ts.client("alpha@example.com"), ts.client("bravo@example.com"), ts.client("charlie@example.com")
	a.openLobby(g)
	hg := ts.s.hosted.get(1)
	wantReply(t, "join", b.gm(CmdGameManagerJoinGame, golden.Bytes(t, decodeCase(t, g, "joingame_browser_request"))))
	if n := ts.s.sendLobbyNotice(hg); n != 1 {
		t.Fatalf("sent to %d connections, want 1", n)
	}
	tag, attrs := c.lobbyNote()
	if want := LobbyNoticeText(a.name); tag != SystemTagBroadcast || attrs[BroadcastAttrText] != want ||
		attrs[BroadcastAttrID] != "200" || attrs[BroadcastAttrFlags] != "3" {
		t.Errorf("tag %d %v, want %q", tag, attrs, want)
	}
	a.none(ComponentMessaging, NotifyMessageID, 50*time.Millisecond)
	b.none(ComponentMessaging, NotifyMessageID, 50*time.Millisecond)
	for _, step := range []struct {
		wait time.Duration
		want int
	}{{LobbyNoticeGap - time.Second, 0}, {time.Second, 0}, {LobbyNoticeAdminGap - LobbyNoticeGap, 1}} {
		clock.add(step.wait)
		if n := ts.s.sendLobbyNotice(hg); n != step.want {
			t.Errorf("after another %s: sent to %d, want %d", step.wait, n, step.want)
		}
	}
	// another admin only waits for the gap between notices
	clock.add(LobbyNoticeGap)
	c.openLobby(g)
	d := ts.client("delta@example.com")
	if n := ts.s.sendLobbyNotice(ts.s.hosted.get(2)); n != 1 {
		t.Errorf("another admin's lobby: sent to %d, want 1", n)
	}
	d.lobbyNote()
}

// A private, full, started or ended lobby isn't announced, and nobody is told when everyone is in a game.
func TestLobbyNoticeNot(t *testing.T) {
	ts, _ := noticeServer(t, true)
	a := ts.client("alpha@example.com")
	a.openLobby(golden.Load(t))
	hg := ts.s.hosted.get(1)
	if n := ts.s.sendLobbyNotice(hg); n != 0 {
		t.Errorf("nobody outside: sent to %d", n)
	}
	b := ts.client("bravo@example.com")
	attrs, teamCap := hg.game.Attrs, hg.game.TeamCap
	for what, set := range map[string]func(on bool){
		"private": func(on bool) {
			hg.game.Attrs = attrs
			if on {
				hg.game.Attrs = mergeAttrs(attrs, []tdf.Pair{tdf.KV(AttrPrivateMatch, "1")})
			}
		},
		"full": func(on bool) {
			hg.game.TeamCap = teamCap
			if on {
				hg.game.TeamCap = 0
			}
		},
		"started": func(on bool) { hg.custom.started = on },
		"ended":   func(on bool) { hg.ended = on },
	} {
		hg.mu.Lock()
		set(true)
		hg.mu.Unlock()
		if n := ts.s.sendLobbyNotice(hg); n != 0 {
			t.Errorf("%s: sent to %d", what, n)
		}
		hg.mu.Lock()
		set(false)
		hg.mu.Unlock()
	}
	if n := ts.s.sendLobbyNotice(hg); n != 1 {
		t.Errorf("open again: sent to %d, want 1", n)
	}
	b.lobbyNote()
}

// The browser's first listing plans the notice, which goes out by itself after the delay; with the setting off nothing
// is planned.
func TestLobbyNoticePlanned(t *testing.T) {
	for _, on := range []bool{true, false} {
		ts, _ := noticeServer(t, on)
		ts.s.lobbyNoticeDelay = 20 * time.Millisecond
		b := ts.client("bravo@example.com")
		ts.client("alpha@example.com").openLobby(golden.Load(t))
		if on {
			b.lobbyNote()
		}
		b.none(ComponentMessaging, NotifyMessageID, 100*time.Millisecond)
	}
}

// With a match host the notice is planned once the host is ready and players can join, so nobody is sent to a lobby
// whose machine is still starting; a private lobby made public later is announced from then on.
func TestLobbyNoticeHosted(t *testing.T) {
	clock := &fakeClock{t: time.Unix(1_800_000_000, 0)}
	ts, _ := newCustomHostServer(t, func(s *Server) { s.Now, s.LobbyNotice, s.lobbyNoticeDelay = clock.now, true, time.Hour })
	a, b := ts.client("alpha@example.com"), ts.client("bravo@example.com")
	a.openLobby(golden.Load(t)) // returns with NotifyGameSetup: the host is ready
	hg := ts.s.hosted.get(1)
	planned := func() bool {
		hg.mu.Lock()
		defer hg.mu.Unlock()
		return hg.custom.noticePlanned
	}
	for i := 0; i < 100 && !planned(); i++ { // browserChanged runs right after the setup went out
		time.Sleep(10 * time.Millisecond)
	}
	if !planned() {
		t.Fatal("no notice planned for a ready lobby")
	}
	set := func(ready bool, attrs []tdf.Pair) {
		hg.mu.Lock()
		hg.custom.ready, hg.custom.noticePlanned, hg.game.Attrs = ready, false, attrs
		hg.mu.Unlock()
	}
	attrs := hg.game.Attrs
	set(false, attrs)
	if ts.s.lobbyOpened(hg); planned() {
		t.Error("planned while the host is still starting")
	}
	set(true, mergeAttrs(attrs, []tdf.Pair{tdf.KV(AttrPrivateMatch, "1")}))
	if ts.s.lobbyOpened(hg); planned() {
		t.Error("planned for a private lobby")
	}
	set(true, attrs)
	if ts.s.browserChanged(hg); !planned() {
		t.Error("not planned once public")
	}
	if n := ts.s.sendLobbyNotice(hg); n != 1 {
		t.Errorf("sent to %d, want 1", n)
	}
	b.lobbyNote()
}

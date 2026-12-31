package blaze

import (
	"fmt"
	"slices"
	"strconv"
	"strings"
	"testing"
	"time"

	"dawngate/server/internal/gmshost"
	"dawngate/server/internal/golden"
	"dawngate/server/internal/rules"
	"dawngate/server/internal/tdf"
)

// REMATCH, played with a fake match host and a clock the test moves; the ticks are the test's own calls.

type rematchTest struct {
	t     *testing.T
	ts    *tcpServer
	host  *customHost
	clock *fakeClock
	g     *golden.Data
}

func newRematchTest(t *testing.T, setup func(s *Server)) *rematchTest {
	rt := &rematchTest{t: t, clock: &fakeClock{t: time.Unix(1_800_000_000, 0)}, g: golden.Load(t)}
	rt.ts, rt.host = newCustomHostServerWith(t, allHostFeatures, func(s *Server) {
		s.Now, s.rematchEvery, s.Rematch.On = rt.clock.now, 0, true
		if setup != nil {
			setup(s)
		}
	})
	t.Cleanup(func() {
		if t.Failed() {
			t.Log(rt.ts.log.String())
		}
	})
	return rt
}

func (rt *rematchTest) create(c *tcpClient) int64 {
	rt.t.Helper()
	wantReply(rt.t, "create", c.gm(CmdGameManagerResetDedicatedServer,
		golden.Bytes(rt.t, decodeCase(rt.t, rt.g, "resetdedicatedserver_custom_request"))))
	<-rt.host.created
	c.note(ComponentGameManager, NotifyGameSetupID)
	hg := rt.newest()
	rt.until("the lobby is ready", func() bool {
		hg.mu.Lock()
		defer hg.mu.Unlock()
		return hg.custom.ready
	})
	return hg.game.ID
}

func (rt *rematchTest) newest() *hostedGame {
	s := rt.ts.s
	s.hosted.mu.Lock()
	defer s.hosted.mu.Unlock()
	var out *hostedGame
	for _, hg := range s.hosted.byID {
		if out == nil || hg.game.ID > out.game.ID {
			out = hg
		}
	}
	return out
}

func rematchJoin(gid, tidx int64) []byte {
	return tdf.NewWriter().Int("GID", gid).Int("TIDX", tidx).Bytes()
}

// join is a join of game gid; it returns the team the server gave.
func (rt *rematchTest) join(c *tcpClient, gid, tidx int64) int64 {
	rt.t.Helper()
	wantReply(rt.t, c.name+" joins", c.gm(CmdGameManagerJoinGame, rematchJoin(gid, tidx)))
	c.note(ComponentGameManager, NotifyGameSetupID)
	return rt.team(gid, c.id)
}

func (rt *rematchTest) team(gid, id int64) int64 {
	hg := rt.ts.s.hosted.get(gid)
	hg.mu.Lock()
	defer hg.mu.Unlock()
	return hg.playerLocked(id).p.Team
}

func (rt *rematchTest) start(c *tcpClient, gid int64) {
	rt.t.Helper()
	wantReply(rt.t, "start", c.gm(CmdGameManagerAdvanceGameState, tdf.NewWriter().Int("GID", gid).Int("GSTA", GameStateInGame).Bytes()))
	hostNext[gmshost.StartGame](rt.t, rt.host)
}

func (rt *rematchTest) finish(gid int64) *rematchGroup {
	rt.t.Helper()
	hg := rt.ts.s.hosted.get(gid)
	hg.events().Finish(hg.match, gmshost.FinishGame{WinnerTeam: 1, DurationMs: 1_500_000, Reason: "guardian"})
	gs := rt.ts.s.rematch.groups
	if len(gs) == 0 {
		return nil
	}
	return gs[len(gs)-1]
}

func (rt *rematchTest) leave(gid int64, cs ...*tcpClient) {
	rt.t.Helper()
	for _, c := range cs {
		wantReply(rt.t, "leave", c.gm(CmdGameManagerRemovePlayer, specLeave(c, gid, c.id)))
	}
	rt.until("out of the game", func() bool {
		return !slices.ContainsFunc(cs, func(c *tcpClient) bool { return rt.ts.s.inHostedGame(c.id) })
	})
}

func (rt *rematchTest) until(what string, ok func() bool) {
	rt.t.Helper()
	for range 500 {
		if ok() {
			return
		}
		time.Sleep(5 * time.Millisecond)
	}
	rt.t.Fatalf("never: %s", what)
}

// ticks runs a tick a second for d.
func (rt *rematchTest) ticks(g *rematchGroup, d time.Duration) (more bool) {
	more = rt.ts.s.rematchTick(g)
	for ; d > 0; d -= time.Second {
		rt.clock.add(time.Second)
		more = rt.ts.s.rematchTick(g)
	}
	return more
}

// invited waits for the server's invite to game gid in from's name and returns its number.
func (rt *rematchTest) invited(c, from *tcpClient, gid int64) string {
	rt.t.Helper()
	st := decode(rt.t, c.note(ComponentMessaging, NotifyMessageID))
	pyld, _ := st.Sub("PYLD")
	typ, _ := pyld.Int("TYPE")
	if name, _ := st.Str("NAME"); typ != MessageTypeCustomMatchInvite || name != from.name ||
		attrOf(rt.t, pyld, MsgAttrGameID) != fmt.Sprint(gid) || attrOf(rt.t, pyld, MsgAttrSenderName) != from.name {
		rt.t.Fatalf("%s: message type %#x from %q, want %q's invite to game %d", c.name, typ, name, from.name, gid)
	}
	return attrOf(rt.t, pyld, MsgAttrInviteID)
}

func (rt *rematchTest) told(c *tcpClient, text string) {
	rt.t.Helper()
	st := decode(rt.t, c.note(ComponentMessaging, NotifyMessageID))
	pyld, _ := st.Sub("PYLD")
	if got := attrOf(rt.t, pyld, BroadcastAttrText); got != text {
		rt.t.Fatalf("%s: told %q, want %q", c.name, got, text)
	}
}

func (rt *rematchTest) quiet(cs ...*tcpClient) {
	rt.t.Helper()
	for _, c := range cs {
		c.none(ComponentMessaging, NotifyMessageID, 40*time.Millisecond)
	}
}

func (rt *rematchTest) answer(c, to *tcpClient, number, value string) {
	rt.t.Helper()
	if f := c.sendMsg(answer(MessageTypeCustomInviteAnswer, number, value, to.id)); f.Error != 0 {
		rt.t.Fatalf("answer: error %#x", f.Error)
	}
}

// played is a finished match of a (admin, team 0), b (team 1), c (team 1) and d (spectator), all still in it.
func (rt *rematchTest) played() (a, b, c, d *tcpClient, g *rematchGroup) {
	rt.t.Helper()
	a, b = rt.ts.client("alpha@example.com"), rt.ts.client("bravo@example.com")
	c, d = rt.ts.client("charlie@example.com"), rt.ts.client("delta@example.com")
	gid := rt.create(a)
	rt.join(b, gid, 1)
	rt.join(c, gid, 1)
	rt.join(d, gid, SpectatorTeam)
	rt.start(a, gid)
	return a, b, c, d, rt.finish(gid)
}

// The whole way: the admin's reminder, its new game, the invites to those in the menu (the one still in the post-game
// later), the old sides, the spectator among the spectators, the head start against a stranger.
func TestRematch(t *testing.T) {
	rt := newRematchTest(t, nil)
	a, b, c, d, g := rt.played()
	x := rt.ts.client("xray@example.com")
	rt.leave(1, a, b, d)
	rt.ticks(g, 2*time.Second)
	rt.quiet(a)
	rt.ticks(g, time.Second)
	rt.told(a, RematchHostText)
	rt.quiet(b, c, d, x)

	gid := rt.create(a)
	if _, ok := rt.newest().listed(); ok {
		t.Error("the browser lists the lobby in its head start")
	}
	rt.ticks(g, 0)
	nb := rt.invited(b, a, gid)
	rt.invited(d, a, gid)
	rt.quiet(a, c, x)
	wantError(t, "a stranger joins", x.gm(CmdGameManagerJoinGame, rematchJoin(gid, 0xFFFF)), ErrPermissionDenied)
	if got := rt.join(b, gid, 0xFFFF); got != 1 {
		t.Errorf("bravo on team %d, want 1", got)
	}
	rt.answer(b, a, nb, "T")
	if got := rt.join(d, gid, 0xFFFF); got != SpectatorTeam {
		t.Errorf("delta on team %d, want the spectators", got)
	}

	rt.leave(1, c)
	rt.ticks(g, 3*time.Second)
	rt.invited(c, a, gid)
	if got := rt.join(c, gid, 0xFFFF); got != 1 { // the smaller team would be 0-1 even: it goes to its old side
		t.Errorf("charlie on team %d, want 1", got)
	}
	rt.clock.add(RematchHeadStart)
	if _, ok := rt.newest().listed(); !ok {
		t.Error("the browser doesn't list the lobby after the head start")
	}
	if got := rt.join(x, gid, 0xFFFF); got != 0 {
		t.Errorf("the stranger on team %d, want 0", got)
	}
	rt.ticks(g, 30*time.Second)
	rt.quiet(b, c, d)
	rt.start(a, gid)
	if rt.ticks(g, time.Second) {
		t.Error("ticks go on after the start")
	}
}

// Another player opens it on the other side: every side is swapped, so teammates stay together. The others are told a
// minute after the admin.
func TestRematchOtherAdmin(t *testing.T) {
	rt := newRematchTest(t, nil)
	a, b, c, d, g := rt.played()
	rt.leave(1, a, b, c, d)
	rt.ticks(g, 3*time.Second)
	rt.told(a, RematchHostText)
	rt.ticks(g, RematchOthersAfter-time.Second)
	rt.quiet(b, c, d)
	rt.ticks(g, time.Second)
	for _, p := range []*tcpClient{b, c, d} {
		rt.told(p, RematchOtherText)
	}
	gid := rt.create(b) // was on team 1, creates on team 0
	rt.ticks(g, 0)
	rt.invited(a, b, gid)
	rt.invited(c, b, gid)
	if got := rt.join(a, gid, 0xFFFF); got != 1 {
		t.Errorf("alpha on team %d, want 1", got)
	}
	if got := rt.join(c, gid, 0xFFFF); got != 0 {
		t.Errorf("charlie on team %d, want 0", got)
	}
	// a second game by another of them is an ordinary one
	other := rt.create(d)
	if hg := rt.ts.s.hosted.get(other); hg.custom.rematch != nil {
		t.Error("two rematches of one match")
	}
}

// A client that didn't take the invite ("I") is asked again a few times; a No is a no.
func TestRematchAnswers(t *testing.T) {
	rt := newRematchTest(t, nil)
	a, b, c, d, g := rt.played()
	rt.leave(1, a, b, c, d)
	gid := rt.create(a)
	rt.ticks(g, 3*time.Second)
	rt.answer(c, a, rt.invited(c, a, gid), "F")
	for i := range RematchTries {
		n := rt.invited(b, a, gid)
		rt.answer(b, a, n, "I")
		rt.ticks(g, RematchRetryAfter-time.Second)
		rt.quiet(b)
		rt.ticks(g, time.Second)
		if i == RematchTries-1 {
			rt.quiet(b)
		}
	}
	rt.quiet(c)
}

// A lobby closed before its start frees the players for another one.
func TestRematchLobbyClosed(t *testing.T) {
	rt := newRematchTest(t, nil)
	a, b, c, d, g := rt.played()
	rt.leave(1, a, b, c, d)
	gid := rt.create(a)
	rt.ticks(g, 3*time.Second)
	rt.invited(b, a, gid)
	rt.leave(gid, a)
	rt.until("the lobby's end", func() bool { return rt.ts.s.hosted.get(gid) == nil })
	rt.ticks(g, 0)
	next := rt.create(c)
	rt.ticks(g, 3*time.Second)
	rt.invited(b, c, next)
}

// Who isn't invited: who left before the end, was blocked, is in another game, or is offline.
func TestRematchNotInvited(t *testing.T) {
	rt := newRematchTest(t, nil)
	a, b, c, d := rt.ts.client("alpha@example.com"), rt.ts.client("bravo@example.com"), rt.ts.client("charlie@example.com"), rt.ts.client("delta@example.com")
	gid := rt.create(a)
	rt.join(b, gid, 1)
	rt.join(c, gid, 1)
	rt.join(d, gid, 0)
	rt.start(a, gid)
	rt.leave(gid, b) // before the end
	g := rt.finish(gid)
	if slices.Contains(g.order, b.id) || len(g.order) != 3 {
		t.Fatalf("the group %v", g.order)
	}
	rt.leave(gid, a, c, d)
	c.c.Close()
	rt.until("charlie offline", func() bool { return !rt.ts.s.personaOnline(c.id) })
	next := rt.create(a)
	elsewhere := rt.create(d)
	rt.ticks(g, 5*time.Second)
	rt.quiet(b, d)
	rt.leave(elsewhere, d)
	rt.ticks(g, 3*time.Second)
	rt.invited(d, a, next)
}

// The client's own presence ("in a game") holds an invite back, but not for ever.
func TestRematchPresence(t *testing.T) {
	rt := newRematchTest(t, nil)
	a, b, c, d, g := rt.played()
	rt.leave(1, a, b, c, d)
	rt.until("the match's end", func() bool { return rt.ts.s.hosted.get(1) == nil })
	time.Sleep(50 * time.Millisecond) // the server's own clearing of the presence
	rt.ts.s.setPresence(b.id, 3<<16|1)
	rt.ts.s.setPresence(c.id, 3<<16|1)
	gid := rt.create(a)
	rt.ticks(g, 5*time.Second)
	rt.quiet(b, c)
	rt.ts.s.setPresence(b.id, 1)
	rt.ticks(g, 0)
	rt.invited(b, a, gid)
	rt.quiet(c)
	rt.ticks(g, RematchPresenceWait-5*time.Second)
	rt.invited(c, a, gid)
}

// Spectators off: no invite, a notice once the browser lists the lobby.
func TestRematchSpectatorsOff(t *testing.T) {
	rt := newRematchTest(t, func(s *Server) { s.Rematch.Spectators = false })
	a, b, c, d, g := rt.played()
	rt.leave(1, a, b, c, d)
	gid := rt.create(a)
	rt.ticks(g, 3*time.Second)
	rt.invited(b, a, gid)
	rt.quiet(d)
	rt.ticks(g, RematchHeadStart)
	rt.told(d, RematchSpectateText(a.name))
	if got := rt.join(d, gid, 0xFFFF); got == SpectatorTeam {
		t.Error("delta's JOIN GAME went to the spectators")
	}
}

// The rules and Rated/Unrated carry over; a private game invites nobody, and the admin's ends the reminders.
func TestRematchRulesAndPrivate(t *testing.T) {
	rt := newRematchTest(t, nil)
	a, b, c, d, _ := rt.played()
	s := rt.ts.s
	if n := len(s.rematch.groups); n != 1 {
		t.Fatalf("%d groups", n)
	}
	g := s.rematch.groups[0]
	draft, _ := rules.Parse("pick=random")
	g.rules, g.unrated = draft, true
	s.ShaperSelect.On = true // All Random needs it
	rt.leave(1, a, b, c, d)
	if s.rematchClaim(b.id, 0, 90, true) != nil || g.over {
		t.Error("another player's private game took or ended the rematch")
	}
	rt.create(a)
	hg := rt.newest()
	hg.mu.Lock()
	if hg.custom.rules != draft.Normal() && hg.custom.rules != draft || !hg.custom.unrated || !strings.Contains(hg.game.Name, UnratedPrefix) {
		t.Errorf("rules %v, unrated %v, name %q", hg.custom.rules, hg.custom.unrated, hg.game.Name)
	}
	hg.mu.Unlock()
	s.rematchMade(g, false)
	if s.rematchClaim(a.id, 0, 91, true) != nil || !g.over {
		t.Error("the admin's private game didn't end the rematch")
	}
	if rt.ticks(g, 0) || len(s.rematch.groups) != 0 {
		t.Error("the group is still there")
	}
}

// Off: nothing is kept. And a group ends by itself, a later match takes its players out of the earlier one's.
func TestRematchOffAndExpiry(t *testing.T) {
	rt := newRematchTest(t, func(s *Server) { s.Rematch.On = false })
	if _, _, _, _, g := rt.played(); g != nil {
		t.Error("a group with the setting off")
	}
	rt = newRematchTest(t, nil)
	a, b, c, d, g := rt.played()
	rt.leave(1, a, b, c, d)
	gid := rt.create(a)
	rt.join(b, gid, 0xFFFF)
	rt.start(a, gid)
	next := rt.finish(gid)
	if next == g || rt.ts.s.rematchMember(g, b.id) || !rt.ts.s.rematchMember(next, b.id) || !rt.ts.s.rematchMember(g, c.id) {
		t.Error("bravo's last match isn't the one that counts")
	}
	rt.clock.add(RematchKeep)
	if rt.ticks(next, 0) {
		t.Error("the group outlives RematchKeep")
	}
}

// The ticks run by themselves with the real clock.
func TestRematchRunsItself(t *testing.T) {
	rt := newRematchTest(t, func(s *Server) {
		s.Now, s.rematchEvery, s.Rematch.MenuDelay = time.Now, 10*time.Millisecond, 0
	})
	a, b, c, d, _ := rt.played()
	rt.leave(1, a, b, c, d)
	rt.told(a, RematchHostText)
	gid := rt.create(a)
	if n, err := strconv.ParseInt(rt.invited(b, a, gid), 10, 64); err != nil || n < JoinInviteFirst {
		t.Errorf("invite number %d, %v", n, err)
	}
}

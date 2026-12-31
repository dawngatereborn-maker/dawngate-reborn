package blaze

import (
	"testing"
	"time"

	"dawngate/server/internal/discordhook"
)

// REMATCH together with the lobby notice (LOBBYNOTE) and the Discord lobby post (LOBBYPOST): in a rematch's head start
// neither says anything; after it both count from then on, and the invited players don't get the notice on top.

type rematchNoticeTest struct {
	*rematchTest
	rig *lobbyRig
}

func newRematchNoticeTest(t *testing.T, rematch, notice bool) *rematchNoticeTest {
	r := newLobbyRig(t, true)
	return &rematchNoticeTest{rig: r, rematchTest: newRematchTest(t, func(s *Server) {
		s.Rematch.On, s.LobbyNotice, s.lobbyNoticeDelay = rematch, notice, time.Hour
		if notice {
			s.SetDiscordLobbies(r.d)
		}
	})}
}

func (rt *rematchNoticeTest) planned(gid int64) bool {
	hg := rt.ts.s.hosted.get(gid)
	hg.mu.Lock()
	defer hg.mu.Unlock()
	return hg.custom.noticePlanned
}

// inDiscord reports whether the Discord keeper has lobby gid (its delay runs, or it is posted).
func (rt *rematchNoticeTest) inDiscord(gid int64) bool {
	rt.rig.d.mu.Lock()
	defer rt.rig.d.mu.Unlock()
	return rt.rig.d.posts[gid] != nil
}

func (rt *rematchNoticeTest) post(c *tcpClient, players string) string {
	return "post: **" + discordhook.Escape(c.name) + "** opened a custom game · " + players + " players · join it from the custom games list"
}

// heldEnd is the head start's end, as holdLocked's timer makes it.
func (rt *rematchNoticeTest) heldEnd(gid int64) {
	rt.clock.add(RematchHeadStart)
	rt.ts.s.browserChanged(rt.ts.s.hosted.get(gid))
}

func TestRematchWithLobbyNotice(t *testing.T) {
	rt := newRematchNoticeTest(t, true, true)
	s := rt.ts.s
	a, b, c, d, g := rt.played()
	rt.rig.fire() // the first match's own delay: it started by then
	rt.rig.expect("the first match")
	x := rt.ts.client("xray@example.com")
	rt.leave(1, a, b, c, d)
	gid := rt.create(a)
	hg := s.hosted.get(gid)
	rt.ticks(g, 3*time.Second)
	rt.answer(b, a, rt.invited(b, a, gid), "F")
	rt.invited(d, a, gid)
	for i := range RematchTries { // charlie's client turns every try down unseen
		rt.answer(c, a, rt.invited(c, a, gid), "I")
		if i < RematchTries-1 {
			rt.ticks(g, RematchRetryAfter)
		}
	}

	// the head start: every change of the lobby is looked at, none is announced
	rt.join(d, gid, 0xFFFF)
	for range 3 {
		s.browserChanged(hg)
	}
	if n := s.sendLobbyNotice(hg); n != 0 || rt.planned(gid) || rt.inDiscord(gid) {
		t.Errorf("in the head start: sent to %d, planned %v, in Discord %v", n, rt.planned(gid), rt.inDiscord(gid))
	}
	rt.rig.d.mu.Lock()
	if n := len(rt.rig.pending); n != 0 {
		t.Errorf("%d Discord posts planned in the head start", n)
	}
	rt.rig.d.mu.Unlock()
	rt.rig.fire()
	rt.rig.expect("in the head start")
	rt.quiet(b, c, x)

	rt.heldEnd(gid)
	if !rt.planned(gid) || !rt.inDiscord(gid) {
		t.Fatalf("after the head start: planned %v, in Discord %v", rt.planned(gid), rt.inDiscord(gid))
	}
	if n := s.sendLobbyNotice(hg); n != 2 {
		t.Errorf("sent to %d, want the stranger and the one whose client never showed the invite", n)
	}
	for _, p := range []*tcpClient{x, c} {
		if _, attrs := p.lobbyNote(); attrs[BroadcastAttrText] != LobbyNoticeText(a.name) {
			t.Errorf("%s: %v", p.name, attrs)
		}
	}
	rt.quiet(a, b, d)
	rt.rig.fire()
	rt.rig.expect("Discord", rt.post(a, "1/10"))
}

// A rematch that starts or closes within its head start is never announced.
func TestRematchLobbyNoticeNever(t *testing.T) {
	for _, closed := range []bool{false, true} {
		rt := newRematchNoticeTest(t, true, true)
		a, b, c, d, _ := rt.played()
		rt.rig.fire()
		rt.leave(1, a, b, c, d)
		gid := rt.create(a)
		rt.join(b, gid, 0xFFFF)
		hg := rt.ts.s.hosted.get(gid)
		if closed {
			rt.leave(gid, a)
			rt.until("the lobby's end", func() bool { return rt.ts.s.hosted.get(gid) == nil })
		} else {
			rt.start(a, gid)
		}
		rt.clock.add(RematchHeadStart)
		rt.ts.s.browserChanged(hg)
		if n := rt.ts.s.sendLobbyNotice(hg); n != 0 {
			t.Errorf("closed %v: sent to %d", closed, n)
		}
		rt.rig.fire()
		rt.rig.expect("no Discord post")
		rt.quiet(c, d)
	}
}

// Only one of the two switched on: it works as it does alone.
func TestRematchAndLobbyNoticeAlone(t *testing.T) {
	rt := newRematchNoticeTest(t, false, true) // the notice alone: no head start, everybody outside is told
	a, b, c, d, _ := rt.played()
	rt.rig.fire()
	rt.leave(1, a, b, c, d)
	gid := rt.create(a)
	rt.until("planned at once", func() bool { return rt.planned(gid) && rt.inDiscord(gid) })
	if n := rt.ts.s.sendLobbyNotice(rt.ts.s.hosted.get(gid)); n != 3 {
		t.Errorf("sent to %d, want 3", n)
	}
	for _, p := range []*tcpClient{b, c, d} {
		p.lobbyNote()
	}
	rt.rig.fire()
	rt.rig.expect("Discord", rt.post(a, "1/10"))

	rt = newRematchNoticeTest(t, true, false) // the rematch alone
	a, b, c, d, g := rt.played()
	rt.leave(1, a, b, c, d)
	gid = rt.create(a)
	rt.ticks(g, 3*time.Second)
	for _, p := range []*tcpClient{b, c, d} {
		rt.invited(p, a, gid)
	}
	rt.heldEnd(gid)
	if rt.planned(gid) || rt.inDiscord(gid) {
		t.Error("announced with the notice off")
	}
}

// Another player's ordinary lobby is announced to the last match's players like to anybody.
func TestRematchLobbyNoticeOther(t *testing.T) {
	rt := newRematchNoticeTest(t, true, true)
	a, b, c, d, _ := rt.played()
	x := rt.ts.client("xray@example.com")
	rt.leave(1, a, b, c, d)
	gid := rt.create(x)
	rt.until("planned", func() bool { return rt.planned(gid) })
	if n := rt.ts.s.sendLobbyNotice(rt.ts.s.hosted.get(gid)); n != 4 {
		t.Errorf("sent to %d, want 4", n)
	}
	if rt.ts.s.hosted.get(gid).custom.rematch != nil {
		t.Error("a stranger's lobby is a rematch")
	}
}

package blaze

import (
	"testing"

	"dawngate/server/internal/golden"
	"dawngate/server/internal/tdf"
)

// The server's own code for a public lobby: anyone may redeem it, it opens the join page, and it dies with the lobby
// going private or starting. A member's own code never opens the page.
func TestPublicJoinCode(t *testing.T) {
	r := newLobbyRig(t, true)
	ts := newTCPServer(t, func(s *Server) { s.SetDiscordLobbyCards(r.d, LobbyCards{}, false); s.SetDiscordLobbies(r.d) })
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

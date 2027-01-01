package blaze

import (
	"testing"
	"time"

	"dawngate/server/internal/gmshost"
	"dawngate/server/internal/golden"
	"dawngate/server/internal/rules"
	"dawngate/server/internal/store"
)

// Hide my rank: without the choice nothing changes; with it, who sees a rating at the first start keeps it and
// everyone else has none until ranks.show; a hidden player is on no list, in no profile box and on no lobby tile, and
// the rating itself stays.
func TestShowRank(t *testing.T) {
	r := func(v float64, games uint32) store.Rating {
		return store.Rating{Value: v, RD: 90, Vol: 0.06, Games: games}
	}
	ts, _, addr := rulesHostServer(t, []string{gmshost.FeatureRules}, func(s *Server) {
		seedModeRatings(t, s, "alpha@example.com", map[string]store.Rating{store.ModeStandard: r(1611.6, 12)})
		seedModeRatings(t, s, "bravo@example.com", map[string]store.Rating{store.ModeStandard: r(1388.2, 9), store.ModeDraft: r(1450, 11)})
		seedModeRatings(t, s, "charlie@example.com", map[string]store.Rating{store.ModeStandard: r(1500, 9)})
		if n, err := s.KeepShownRanks(time.Unix(0, 0)); n != -1 || err != nil {
			t.Errorf("kept without the choice: %d %v", n, err)
		}
		s.RankChoice = true
		if n, err := s.KeepShownRanks(time.Unix(0, 0)); n != 2 || err != nil {
			t.Errorf("kept %d %v, want alpha and bravo", n, err)
		}
		seedModeRatings(t, s, "charlie@example.com", map[string]store.Rating{store.ModeStandard: r(1500, 10)})
		if n, err := s.KeepShownRanks(time.Unix(0, 0)); n != -1 || err != nil {
			t.Errorf("kept a second time: %d %v", n, err)
		}
	})
	s := ts.s
	told := make(chan int64, 8)
	s.OnRankChosen(func(p int64) { told <- p })
	g := golden.Load(t)
	a, b, c := ts.client("alpha@example.com"), ts.client("bravo@example.com"), ts.client("charlie@example.com")
	value := func(tc *tcpClient) (int64, int) {
		acct, _, _ := s.Store.PersonaByID(tc.id)
		rows, err := s.Store.RatingLeaderboardOf(s.RankSetting(), store.ModeStandard, "", 10, 200)
		if err != nil {
			t.Fatal(err)
		}
		for i, x := range rows {
			if x.PersonaID == tc.id {
				return s.ShownValue(acct), i + 1
			}
		}
		return s.ShownValue(acct), 0
	}
	want := func(when string, tc *tcpClient, rating int64, place int) {
		t.Helper()
		if v, p := value(tc); v != rating || p != place {
			t.Errorf("%s: %s has rating %d and place %d, want %d and %d", when, tc.name, v, p, rating, place)
		}
	}
	want("at first", a, 1612, 1)
	want("at first", c, 0, 0)

	wantReply(t, "create", a.gm(CmdGameManagerResetDedicatedServer, golden.Bytes(t, decodeCase(t, g, "resetdedicatedserver_custom_request"))))
	a.note(ComponentGameManager, NotifyGameSetupID)
	wantReply(t, "B joins", b.gm(CmdGameManagerJoinGame, golden.Bytes(t, decodeCase(t, g, "joingame_browser_request"))))
	b.settle()
	ua, uc := uiConnect(t, addr, a), uiConnect(t, addr, c)
	ua.call(CallLobbyEnter, "")
	ua.want(catalogLine(t))
	std := rules.Standard()
	ua.want(stateWithRules(rulesPart(std, false, true, true), a.name+" - 1612", b.name))

	show := func(u *uiClient, tc *tcpClient, args string) {
		t.Helper()
		u.call(CallShowRank, args)
		select {
		case p := <-told:
			if p != tc.id {
				t.Errorf("told %d, want %d", p, tc.id)
			}
		case <-time.After(5 * time.Second):
			t.Fatal("ranks.show: nobody told")
		}
	}
	show(ua, a, `{"on":false}`)
	ua.want(stateWithRules(rulesPart(std, false, true, true), a.name, b.name))
	a.note(ComponentUserSessions, NotifyUserSessionExtendedDataUpdate)
	want("hidden", a, 0, 0)
	if acct, _, _ := s.Store.PersonaByID(a.id); RatingValue(acct) != 1612 || acct.History.Rating.Games != 12 {
		t.Errorf("hiding changed the rating: %+v", acct.History.Rating)
	}
	show(uc, c, `{"on":true}`)
	want("asked for", c, 1500, 1)
	show(ua, a, `{"on":true}`)
	ua.want(stateWithRules(rulesPart(std, false, true, true), a.name+" - 1612", b.name))
	want("shown again", a, 1612, 1)

	ua.call(CallShowRank, `{}`) // refused: nobody told
	show(ua, a, `{"on":true}`)
	if len(told) != 0 {
		t.Error("a call without on did something")
	}
	if !ourSetting(SettingShowRank) {
		t.Error("the client's settings calls can write the choice")
	}
}

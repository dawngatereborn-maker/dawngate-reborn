package dgserver

import (
	"strings"
	"testing"
	"time"

	"dawngate/server/internal/blaze"
	"dawngate/server/internal/store"
)

func TestCutRanks(t *testing.T) {
	list := func(n int) []int64 {
		var out []int64
		for i := range n {
			out = append(out, int64(3000-i))
		}
		return out
	}
	for n, want := range map[int][]int64{ // the place whose rating starts Champion, Diamond, Platinum, Gold, Silver
		9:    nil,
		10:   {3, 3, 3, 5, 8},
		100:  {5, 15, 30, 50, 75},
		599:  {30, 90, 180, 300, 450},
		600:  {3, 18, 60, 150, 300},
		2000: {10, 60, 200, 500, 1000},
	} {
		got := cutRanks(list(n))
		if len(got) != len(want) {
			t.Errorf("%d players: %+v", n, got)
			continue
		}
		for i, x := range got {
			if 3001-x.From != want[i] {
				t.Errorf("%d players: %s starts at place %d, want %d", n, x.ID, 3001-x.From, want[i])
			}
		}
	}
}

// The month's ratings are made once, from before the 1st, and last through a restart; the next month has new ones.
func TestRanksMonth(t *testing.T) {
	s := store.New()
	var day string
	g := &boardGames{Store: s}
	for i := range 20 {
		g.rated = append(g.rated, store.LeaderRow{PersonaID: int64(i + 1), Rating: uint32(1700 - 10*i), RatedGames: 12})
	}
	now := time.Date(2027, 1, 9, 12, 0, 0, 0, time.UTC)
	make := func() *ranks {
		return &ranks{st: rankDays{g, &day}, minGames: 10, now: func() time.Time { return now }, logf: func(string, string, ...any) {}}
	}
	r := make()
	c := r.current()
	if c == nil || day != "2027-01-01" || c.Players != 20 || c.Tiers[0].From != 1680 || c.Tiers[4].From != 1560 {
		t.Fatalf("day %q, %+v", day, c)
	}
	for rating, want := range map[int64]string{1680: "champion", 1679: "platinum", 1650: "platinum", 1610: "gold", 1560: "silver", 1559: "bronze"} {
		if got := c.badge(rating, true); got != want {
			t.Errorf("%d: %s, want %s", rating, got, want)
		}
	}
	if c.badge(1900, false) != "wood" || (*rankCuts)(nil).badge(1900, true) != "" || (*ranks)(nil).current() != nil {
		t.Error("a hidden rating or no badges")
	}
	g.rated[2].Rating, day = 1999, ""
	if r.current().Tiers[0].From != 1680 || make().current().Tiers[0].From != 1680 || day != "" {
		t.Error("the ratings moved within the month")
	}
	now = now.AddDate(0, 1, 0)
	if c := r.current(); c.Month != "2027-02" || day != "2027-02-01" {
		t.Errorf("the next month: %+v", c)
	}
	g.rated, now = g.rated[:5], now.AddDate(0, 1, 0)
	if r.current() != nil {
		t.Error("badges with five rated players")
	}
}

type rankDays struct {
	*boardGames
	day *string
}

func (r rankDays) RatingLeaderboard(mode, excludeFrom string, minGames, limit int) ([]store.LeaderRow, error) {
	*r.day = excludeFrom
	return r.boardGames.RatingLeaderboard(mode, excludeFrom, minGames, limit)
}

// The pages: no badge anywhere without --rank-badges, and the Standard rating's in every game type with it.
func TestRanksOnPages(t *testing.T) {
	s, ps := historyFixture(t)
	g := &boardGames{Store: s}
	for i := range 20 {
		g.rated = append(g.rated, store.LeaderRow{PersonaID: int64(i + 500), Name: "Player", Rating: uint32(1700 - 10*i), RatedGames: 12})
	}
	g.rated[4].PersonaID, g.rated[4].Name = ps[0], "Alpha" // 1660: platinum
	g.rated[19].RatedGames = 4
	h := newHistory(s, historyContent(t), true, func() time.Time { return historyNow }, func(string, string, ...any) {})
	h.board = newBoard(h.profile, g, 10)
	h.board.shown = func(_ float64, games uint32) bool { return games >= 10 }
	h.profile.rating = func(store.Account) (int64, bool) { return 1660, true }
	for _, page := range []string{"leaderboard", "profile"} {
		if _, body := ask(h, page, "me=Alpha&player=Alpha"); strings.Contains(body, `"badge"`) || strings.Contains(body, `"ranks"`) {
			t.Errorf("%s: badges while they are off", page)
		}
	}
	rk := &ranks{st: g, minGames: 10, now: h.now, logf: h.logf}
	h.board.badges, h.profile.ranks = rk, rk
	d := askBoard(t, h, "me=Alpha")
	if d.Ranks == nil || len(d.Ranks.Tiers) != 5 || d.Rows[0].Badge != "champion" || d.Rows[4].Badge != "platinum" || d.Me.Badge != "platinum" {
		t.Errorf("%+v, me %+v", d.Ranks, d.Me)
	}
	if d := askBoard(t, h, "me=Alpha&mode=draft"); d.Me.Badge != "platinum" {
		t.Errorf("draft: %+v", d.Me)
	}
	if _, body := ask(h, "profile", "me=Alpha&player=Alpha"); !strings.Contains(body, `"badge":"platinum"`) || !strings.Contains(body, `"ranks":{`) {
		t.Errorf("profile: %s", body[:300])
	}
}

// A player who hides their rank has no badge and no rating on any page, for nobody, and is told so themselves; "Show my
// rank" brings all of it back.
func TestHiddenRankOnPages(t *testing.T) {
	s, ps := historyFixture(t)
	g := &boardGames{Store: s}
	for i := range 20 {
		g.rated = append(g.rated, store.LeaderRow{PersonaID: int64(i + 500), Name: "Player", Rating: uint32(1700 - 10*i), RatedGames: 12})
	}
	g.rated[4].PersonaID, g.rated[4].Name = ps[0], "Alpha"
	h := newHistory(s, historyContent(t), true, func() time.Time { return historyNow }, func(string, string, ...any) {})
	h.board = newBoard(h.profile, g, 10)
	h.board.shown, h.board.setting = func(_ float64, games uint32) bool { return games >= 10 }, blaze.SettingShowRank
	rk := &ranks{st: g, minGames: 10, now: h.now, logf: h.logf}
	h.board.badges, h.profile.ranks = rk, rk
	h.profile.rating = func(store.Account) (int64, bool) { return 1660, true }
	h.profile.hidden = func(a store.Account) bool { return a.Settings[blaze.SettingShowRank] != "on" }

	d := askBoard(t, h, "me=Alpha")
	if d.Me == nil || !d.Me.Hidden || d.Me.Badge != "" || d.Me.Rank != 0 || d.Me.Week != nil || len(d.Rows) != 19 || d.Rows[4].Rank != 5 || d.Rows[4].Name == "Alpha" {
		t.Errorf("the list with a hidden rank: %d rows, me %+v", len(d.Rows), d.Me)
	}
	own, other := `"player":{"name":"Alpha","you":true`, `"player":{"name":"Alpha","you":false`
	for query, head := range map[string]string{"me=Alpha&player=Alpha": own, "me=Bravo&player=Alpha": other} {
		_, body := ask(h, "profile", query)
		i := strings.Index(body, head)
		if i < 0 {
			t.Fatalf("%s: %s", query, body[:200])
		}
		pl := body[i : i+strings.Index(body[i:], "}")]
		if strings.Contains(pl, "rating") || strings.Contains(pl, "badge") || strings.Contains(pl, `"rank":"hidden"`) != (head == own) {
			t.Errorf("%s: %s", query, pl)
		}
	}

	a, _, _ := s.PersonaByID(ps[0])
	if _, err := s.Update(a.UserID, func(a *store.Account) { a.Settings = map[string]string{blaze.SettingShowRank: "on"} }); err != nil {
		t.Fatal(err)
	}
	h.board.forget()
	if d := askBoard(t, h, "me=Alpha"); d.Me.Hidden || d.Me.Badge != "platinum" || d.Me.Rank != 5 || len(d.Rows) != 20 {
		t.Errorf("shown again: %d rows, me %+v", len(d.Rows), d.Me)
	}
	if _, body := ask(h, "profile", "me=Alpha&player=Alpha"); !strings.Contains(body, `"rating":1660,"badge":"platinum","rank":"shown"`) {
		t.Errorf("shown again: %s", body[:300])
	}
}

package dgserver

import (
	"encoding/json"
	"slices"
	"testing"
	"time"

	"dawngate/server/internal/content"
	"dawngate/server/internal/store"
)

// boardGames are made-up matches and everyone's rating, without a database.
type boardGames struct {
	*store.Store
	ms    []store.Match
	bags  map[[2]int64][]int64
	rated []store.LeaderRow
}

func (b *boardGames) RatingLeaderboard(mode, _ string, minGames, limit int) ([]store.LeaderRow, error) {
	var out []store.LeaderRow
	for _, r := range b.rated {
		if mode == store.ModeStandard && int(r.RatedGames) >= minGames && len(out) < limit {
			out = append(out, r)
		}
	}
	return out, nil
}

func (b *boardGames) RatingLeaderboardOf(setting, mode, excludeFrom string, minGames, limit int) ([]store.LeaderRow, error) {
	rows, err := b.RatingLeaderboard(mode, excludeFrom, minGames, limit)
	return slices.DeleteFunc(rows, func(r store.LeaderRow) bool {
		a, _, ok := b.PersonaByID(r.PersonaID)
		return setting != "" && ok && a.Settings[setting] != "on"
	}), err
}

func (b *boardGames) MatchesAfter(after int64, limit int) ([]store.Match, error) {
	return b.ms[min(int(after), len(b.ms)):min(int(after)+limit, len(b.ms))], nil
}

func (b *boardGames) SeatInventories(after, upto int64) (map[[2]int64][]int64, error) {
	out := map[[2]int64][]int64{}
	for k, v := range b.bags {
		if k[0] > after && k[0] <= upto {
			out[k] = v
		}
	}
	return out, nil
}

// A shaper's list: only recent rated matches with that shaper, the points and their limit, who is close, the build.
func TestLeaderboardShaper(t *testing.T) {
	s, ps := historyFixture(t)
	ember, fenmore := content.AssetID("ember.Noun"), content.AssetID("fenmore.Noun")
	item, spell := int64(content.AssetID(histItem+".Item")), int64(content.AssetID("Spell_Blink.Item"))
	g := &boardGames{Store: s, bags: map[[2]int64][]int64{}}
	// play adds n rated matches of a persona, won or lost, on a shaper, against somebody nobody knows
	play := func(persona int64, n int, won bool, noun uint32, ago int) {
		for range n {
			m := store.Match{ID: int64(len(g.ms) + 1), Kind: "pvp", Mode: "pvp", Winner: 1, Ended: historyNow.AddDate(0, 0, -ago), Seats: []store.MatchSeat{
				{Seat: 0, PersonaID: persona, UserID: 1, Team: 1, Noun: noun, Kills: 4, Deaths: 2, Assists: 6},
				{Seat: 5, PersonaID: 9999, UserID: 9, Team: 2, Noun: fenmore}}}
			if !won {
				m.Winner = 2
			}
			g.ms = append(g.ms, m)
		}
	}
	who := func(id int64, name string, rating uint32, rated uint32) {
		g.rated = append(g.rated, store.LeaderRow{PersonaID: id, Name: name, Rating: rating, RatedGames: rated})
	}
	who(ps[0], "Alpha", 1500, 40)
	who(ps[1], "Bravo", 1610, 30)
	who(501, "Streak", 1400, 30)
	who(502, "Close", 1700, 30)
	who(503, "Fresh", 1500, 7)
	play(ps[0], 4, true, ember, 3) // 4 won, 1 lost: +60 = 1560
	play(ps[0], 1, false, ember, 2)
	play(ps[0], 9, true, ember, 91) // too old
	play(ps[0], 2, true, fenmore, 1)
	play(ps[1], 1, true, ember, 3) // 1 won, 4 lost: -60 = 1550
	play(ps[1], 4, false, ember, 3)
	play(501, 12, true, ember, 3) // +240, held at +150 = 1550, more matches than Bravo
	play(502, 4, true, ember, 3)
	play(503, 6, true, ember, 3) // enough with the shaper, three rated matches short of a rank
	play(504, 6, true, ember, 3) // no rating: a banned or deleted account
	g.bags[[2]int64{1, ps[0]}] = []int64{item, item, 0, 0, 0, 0, spell, 0, 0, 12345, 0}
	g.bags[[2]int64{2, ps[0]}] = []int64{0, 0, 0, 0, 0, 0, spell, 0, 0, 0, 0}

	for _, names := range []bool{true, false} {
		now := historyNow
		h := newHistory(s, historyContent(t), names, func() time.Time { return now }, func(string, string, ...any) {})
		h.board = newBoard(h.profile, g, 10)
		h.board.shown = func(_ float64, games uint32) bool { return games >= 10 }
		d := askBoard(t, h, "me=alpha&shaper="+itoa(histEmber))
		l := d.Shaper
		if l == nil || len(d.Rows) != 0 || l.Noun != histEmber || l.Need != 5 || l.Open != 3 || l.Days != 90 {
			t.Fatalf("list %+v", l)
		}
		if len(l.Rows) != 3 || l.Rows[0].Name != "Alpha" || l.Rows[1].Name != "Streak" || l.Rows[2].Name != "Bravo" {
			t.Fatalf("rows %+v", l.Rows)
		}
		if r := l.Rows[0]; r.Rank != 1 || !r.You || r.Score != 1560 || r.Rating != 1500 || r.Games != 5 || r.Wins != 4 || r.Kills != 20 || r.Deaths != 10 ||
			r.Assists != 30 || len(r.Last) != 3 || r.Last[0].Won || !r.Last[1].Won || len(r.Also) != 1 || r.Also[0].Noun != histFenmore {
			t.Errorf("Alpha %+v", r)
		}
		if b := l.Rows[0].Build; len(b) != 1 || b[0].ID != item || b[0].Share != 50 || l.Items[item].Name != "Abolition" || l.Items[item].Icon != histItem {
			t.Errorf("build %+v, items %+v", b, l.Items)
		}
		if len(l.Build) != 1 || l.Build[0].Share != 50 {
			t.Errorf("the list's build %+v", l.Build)
		}
		if l.Rows[1].Score != 1550 || l.Rows[1].Games != 12 || l.Rows[2].Score != 1550 || l.Rows[1].You {
			t.Errorf("points %+v", l.Rows[1:])
		}
		if got := len(l.Rows[1].Last); (got != 0) != names {
			t.Errorf("names %v: another player's last matches: %d", names, got)
		}
		if len(l.Near) != 2 || l.Near[0].Name != "Close" || l.Near[0].Games != 4 || l.Near[0].Left != 0 || l.Near[1].Name != "Fresh" ||
			l.Near[1].Left != 3 || l.Near[1].Rating != 0 || l.Near[1].Score != 0 {
			t.Errorf("close %+v", l.Near)
		}
		if l.Me == nil || l.Me.Rank != 1 || d.Me == nil || len(d.Me.Top) != 2 || d.Me.Top[0].Games != 14 {
			t.Errorf("me %+v, %+v", l.Me, d.Me)
		}

		// a month on, every match is too old; a player who isn't there; another game type
		now = now.AddDate(0, 0, 90)
		if l := askBoard(t, h, "me=alpha&shaper="+itoa(histEmber)).Shaper; len(l.Rows)+len(l.Near) != 0 || l.Me != nil {
			t.Errorf("after 90 days %+v", l)
		}
		now = historyNow
		if l := askBoard(t, h, "me=nobody&mode=draft&shaper="+itoa(histEmber)).Shaper; l.Me != nil || l.Rows == nil || l.Near == nil || l.Build == nil {
			t.Errorf("draft %+v", l)
		}
		for _, q := range []string{"shaper=77", "shaper=x", "shaper=-1"} {
			if code, _ := ask(h, "leaderboard", q); code != 400 {
				t.Errorf("%s: %d, want 400", q, code)
			}
		}
	}
}

// SeatInventories: only the seats of players in the asked matches.
func TestSeatInventories(t *testing.T) {
	s, ps := historyFixture(t)
	all, err := s.SeatInventories(0, 1<<40)
	if err != nil || len(all) != 1 {
		t.Fatalf("%v %v, want the one player's with an inventory", all, err)
	}
	for k, v := range all {
		b, _ := json.Marshal(v)
		if k[1] != ps[0] || len(v) != 11 {
			t.Errorf("%v %s", k, b)
		}
		if got, _ := s.SeatInventories(k[0], 1<<40); len(got) != 0 {
			t.Errorf("after the match: %v", got)
		}
		if got, _ := s.SeatInventories(0, k[0]-1); len(got) != 0 {
			t.Errorf("before the match: %v", got)
		}
	}
}

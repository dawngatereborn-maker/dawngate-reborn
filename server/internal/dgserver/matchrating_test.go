package dgserver

import (
	"encoding/json"
	"testing"
	"time"

	"dawngate/server/internal/store"
)

// The change of a rated match is in the player's list, the match opened and the Leaderboard's last matches; not in an
// unrated match, for another game type's hidden rating, or for a player who hides their rank.
func TestMatchRatingPages(t *testing.T) {
	s, ps := historyFixture(t)
	add := func(kind string) int64 {
		t.Helper()
		id, err := s.InsertMatch(store.Match{GameID: 50, Kind: kind, Mode: kind, Winner: 1, Started: historyNow, Ended: historyNow,
			Seats: []store.MatchSeat{{PersonaID: ps[0], UserID: 1, Team: 1, Noun: histEmber}, {Seat: 5, PersonaID: ps[1], UserID: 2, Team: 2, Noun: histEmber}}})
		if err != nil {
			t.Fatal(err)
		}
		return id
	}
	rated, draft, same, practice := add("pvp"), add("pvp"), add("pvp"), add("practice")
	rating := func(match, persona int64, mode string, before, after float64) store.MatchRating {
		return store.MatchRating{Match: match, Persona: persona, Mode: mode, Before: before, After: after}
	}
	if err := s.SaveMatchRatings([]store.MatchRating{rating(rated, ps[0], "standard", 1500.4, 1514.6), rating(rated, ps[1], "standard", 1500, 1485.7),
		rating(draft, ps[0], "draft", 1500, 1520), rating(same, ps[0], "standard", 1514.6, 1514.7)}, "", "", historyNow); err != nil {
		t.Fatal(err)
	}
	hidden := false
	h := newHistory(s, historyContent(t), true, func() time.Time { return historyNow }, func(string, string, ...any) {})
	alpha := store.LeaderRow{PersonaID: ps[0], Name: "Alpha", Games: 12, Wins: 7, Shaper: histEmber, Rating: 1540, RatedGames: 12}
	h.board = newBoard(h.profile, &boardRanks{Store: s, by: map[string][]store.LeaderRow{"": {alpha}}}, 10)
	h.board.shown = func(float64, uint32) bool { return true }
	read := func(path, q string, v any) {
		t.Helper()
		code, body := ask(h, path, q)
		if code != 200 || json.Unmarshal([]byte(body), v) != nil {
			t.Fatalf("%s: %d %s", path, code, body)
		}
	}
	check := func(when string, want map[int64]int64) {
		t.Helper()
		var l struct {
			Matches []struct {
				ID int64
				Me struct{ Change *int64 }
			}
		}
		read("profilegames", "player=alpha&me=alpha", &l)
		seen := 0
		for _, m := range l.Matches {
			w, ok := want[m.ID]
			if (m.Me.Change != nil) != ok || ok && *m.Me.Change != w {
				t.Errorf("%s: match %d in the list: %v, want %d %v", when, m.ID, m.Me.Change, w, ok)
			}
			if ok {
				seen++
			}
		}
		if len(l.Matches) < 4 || seen != len(want) {
			t.Errorf("%s: %d matches, %d of %d changes", when, len(l.Matches), seen, len(want))
		}
		for _, r := range askBoard(t, h, "me=alpha").Rows[0].Last {
			w, ok := want[r.ID]
			if (r.Change != nil) != ok || ok && *r.Change != w {
				t.Errorf("%s: match %d on the Leaderboard: %v", when, r.ID, r.Change)
			}
		}
		for _, id := range []int64{rated, draft, same, practice} {
			var g struct {
				Match struct {
					Seats []struct {
						You    bool
						Change *int64
					}
				}
			}
			read("game", "id="+itoa(uint32(id))+"&me=alpha", &g)
			w, ok := want[id]
			for _, x := range g.Match.Seats {
				if (x.Change != nil) != (ok && x.You) || x.Change != nil && *x.Change != w {
					t.Errorf("%s: match %d opened: %+v", when, id, x)
				}
			}
		}
	}
	check("switched off", nil)
	h.changes = &matchRatings{st: s, logf: func(string, string, ...any) {},
		shown: func(_ store.Account, mode string) (int64, bool) { return 1540, !hidden && mode == "standard" }}
	check("shown", map[int64]int64{rated: 15, same: 0}) // 1500 to 1515, as the rating itself is rounded
	hidden = true
	check("hidden", nil)
}

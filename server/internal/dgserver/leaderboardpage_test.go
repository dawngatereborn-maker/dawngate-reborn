package dgserver

import (
	"encoding/json"
	"strings"
	"testing"
	"time"

	"dawngate/server/internal/content"
	"dawngate/server/internal/store"
)

// boardRanks is the store with rankings of the test's own: by the day left out ("": now).
type boardRanks struct {
	*store.Store
	by   map[string][]store.LeaderRow
	asks int
}

func (b *boardRanks) RatingLeaderboardOf(_, mode, excludeFrom string, minGames, limit int) ([]store.LeaderRow, error) {
	b.asks++
	if mode != store.ModeStandard {
		return nil, nil
	}
	return b.by[excludeFrom], nil
}

func askBoard(t *testing.T, h *history, query string) boardData {
	t.Helper()
	code, body := ask(h, "leaderboard", query)
	if code != 200 {
		t.Fatalf("%s: %d %s", query, code, body)
	}
	var d boardData
	if err := json.Unmarshal([]byte(body), &d); err != nil {
		t.Fatal(err)
	}
	return d
}

// leaderboard.json: the ranking with each player's shapers and last matches from the rated matches of the game type only.
func TestLeaderboardPage(t *testing.T) {
	s, ps := historyFixture(t)
	ember, fenmore := content.AssetID("ember.Noun"), content.AssetID("fenmore.Noun")
	add := func(kind, rules string, winner int, a, b uint32) {
		t.Helper()
		if _, err := s.InsertMatch(store.Match{GameID: 50, Kind: kind, Mode: kind, Rules: rules, Winner: winner, Started: historyNow, Ended: historyNow,
			Seats: []store.MatchSeat{{Seat: 0, PersonaID: ps[0], UserID: 1, Team: 1, Noun: a, Kills: 3, Deaths: 1, Assists: 9},
				{Seat: 5, PersonaID: ps[1], UserID: 2, Team: 2, Noun: b}}}); err != nil {
			t.Fatal(err)
		}
	}
	add("pvp", "", 1, fenmore, fenmore)
	add("pvp", "", 2, fenmore, fenmore)
	add("practice", "", 1, ember, ember)               // no rated match: not counted
	add("custom", `{"pick":"draft"}`, 1, ember, ember) // another game type's
	day, week := historyNow.UTC().Format("2006-01-02"), historyNow.UTC().AddDate(0, 0, -6).Format("2006-01-02")
	alpha := store.LeaderRow{PersonaID: ps[0], Name: "Alpha", Games: 12, Wins: 7, Shaper: histEmber, Rating: 1540, RatedGames: 12}
	bravo := store.LeaderRow{PersonaID: ps[1], Name: "Bravo", Games: 11, Wins: 5, Shaper: histEmber, Rating: 1530, RatedGames: 11}
	gone := store.LeaderRow{PersonaID: 999, Name: "Older", Games: 10, Wins: 5, Shaper: histEmber, Rating: 1500, RatedGames: 10}
	was := alpha
	was.Rating = 1508
	ranks := &boardRanks{Store: s, by: map[string][]store.LeaderRow{"": {alpha, bravo, gone}, day: {bravo, was}, week: {was}}}

	for _, names := range []bool{true, false} {
		now := historyNow
		h := newHistory(s, historyContent(t), names, func() time.Time { return now }, func(string, string, ...any) {})
		if code, _ := ask(h, "leaderboard", ""); code != 404 {
			t.Errorf("without a ranking: %d, want 404 (the client then shows its own list)", code)
		}
		h.board = newBoard(h.profile, ranks, 10)
		h.board.shown = func(float64, uint32) bool { return true }
		d := askBoard(t, h, "me=alpha")
		if d.Mode != "standard" || d.MinGames != 10 || len(d.Rows) != 3 || d.Me == nil || d.Me.Name != "Alpha" || d.Me.Rank != 1 ||
			d.Me.Week == nil || *d.Me.Week != 32 {
			t.Fatalf("names %v: %+v, me %+v", names, d, d.Me)
		}
		r := d.Rows[0]
		if r.Rank != 1 || r.Before != 2 || !r.You || r.Rating != 1540 || r.Games != 12 || r.Wins != 7 {
			t.Errorf("first row %+v", r)
		}
		// Alpha: two rated matches on Fenmore, one won, and the fixture's surrender on Ember (1 v 1, lost)
		if len(r.Top) != 2 || r.Top[0].Noun != histFenmore || r.Top[0].Games != 2 || r.Top[0].Wins != 1 || r.Top[1].Noun != histEmber || r.Top[1].Games != 1 {
			t.Errorf("shapers %+v", r.Top)
		}
		if len(r.Last) != 3 || r.Last[0].Won || !r.Last[1].Won || r.Last[0].Kills != 3 || r.Last[0].Assists != 9 || r.Last[0].ID <= r.Last[1].ID {
			t.Errorf("last matches %+v", r.Last)
		}
		if got := len(d.Rows[1].Last); (got != 0) != names {
			t.Errorf("names %v: another player's last matches: %d", names, got)
		}
		if o := d.Rows[2]; o.Before != 0 || len(o.Top) != 1 || o.Top[0].Noun != histEmber || o.Top[0].Games != 0 || o.Last == nil {
			t.Errorf("a player without stored matches: %+v", o)
		}
		if d.Nouns[histFenmore] != "Fenmore" {
			t.Error("no name of a shaper")
		}

		// kept for a moment, then asked again; a new match is taken in
		asks := ranks.asks
		askBoard(t, h, "me=alpha")
		if ranks.asks != asks {
			t.Error("the ranking was read again within its time")
		}
		now = now.Add(time.Minute)
		if askBoard(t, h, ""); ranks.asks == asks {
			t.Error("the ranking was never read again")
		}
		// not listed in Draft; an unknown player; a wrong game type
		if d := askBoard(t, h, "mode=draft&me=Alpha"); d.Me == nil || d.Me.Rank != 0 || len(d.Rows) != 0 {
			t.Errorf("draft: %+v", d)
		}
		if d := askBoard(t, h, "me=nobody"); d.Me != nil || d.Rows[0].You {
			t.Errorf("an unknown player: %+v", d.Me)
		}
		if code, _ := ask(h, "leaderboard", "mode=practice"); code != 400 {
			t.Errorf("practice: %d, want 400", code)
		}
		h.board.shown = nil
		if _, body := ask(h, "leaderboard", ""); strings.Contains(body, `"rating"`) {
			t.Error("a rating the players may not see")
		}
	}
}

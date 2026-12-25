package dgserver

import (
	"encoding/json"
	"fmt"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"dawngate/server/internal/content"
	"dawngate/server/internal/store"
	"dawngate/server/internal/web"
)

// profileJSON is profile.json as the page reads it, the fields the tests look at.
type profileJSON struct {
	Error  string
	Player struct {
		Name string
		You  bool
	}
	Total   profileJSONLine
	Shapers []struct {
		Noun   uint32
		Shaper string
		profileJSONLine
	}
	Roles            []struct{ Role, Games int }
	Recent           []struct{ ID, Won, Damage int64 }
	Items            []struct{ Games, Wins int }
	InWins, InLosses profileJSONLine
	Deaths           struct {
		Cut       int64
		Low, High [2]int
	}
	Mates []struct {
		Name                string
		Games, Wins, Losses int
		Noun                uint32
	}
	Pics map[string]string
}

type profileJSONLine struct {
	Games, Wins, Losses, Streak, StreakNow int
	Stats                                  map[string]struct {
		Sum, N, Best, Match, Ended int64
		Won                        *int
		KDA                        []int64
	}
}

func askProfile(t *testing.T, h *history, query string) (int, profileJSON) {
	t.Helper()
	code, raw := ask(h, web.HistoryProfile, query)
	var d profileJSON
	if err := json.Unmarshal([]byte(raw), &d); err != nil {
		t.Fatalf("%s: %v in %s", query, err, raw)
	}
	return code, d
}

// The history's fixture: Alpha won a practice match and left a PvP match that was lost; Bravo won that one and has a
// custom game without a winner, which is neither.
func TestProfile(t *testing.T) {
	h, log := newTestHistory(t, true)
	code, d := askProfile(t, h, "player=alpha&me=Alpha")
	if code != 200 || d.Player.Name != "Alpha" || !d.Player.You || d.Total.Games != 2 || d.Total.Wins != 1 || d.Total.Losses != 1 {
		t.Fatalf("Alpha: %d %+v", code, d)
	}
	if k := d.Total.Stats["kills"]; k.Sum != 6 || k.N != 2 || k.Best != 4 || k.Match != 1 ||
		k.Ended == 0 || k.Won == nil || *k.Won != 1 || len(k.KDA) != 3 || k.KDA[0] != 4 {
		t.Errorf("kills %+v", k)
	}
	if k := d.Total.Stats["damageDealt"]; k.N != 1 { // one of the two games has the details: the average is of one
		t.Errorf("damageDealt %+v", k)
	}
	if len(d.Shapers) != 1 || d.Shapers[0].Noun != histEmber || d.Shapers[0].Shaper != "Ember" || d.Shapers[0].Games != 2 {
		t.Errorf("shapers %+v", d.Shapers)
	}
	// a match won beside a match lost, and the record around the usual number of deaths
	if w, l := d.InWins, d.InLosses; w.Games != 1 || l.Games != 1 || w.Stats["kills"].Sum != 4 || l.Stats["kills"].Sum != 2 || w.Stats["deaths"].N != 0 {
		t.Errorf("in wins %+v, in losses %+v", w, l)
	}
	if x := d.Deaths; x.Low[0]+x.High[0] != 1 || x.Low[1]+x.High[1] != 1 || x.Low[0]+x.Low[1] == 0 {
		t.Errorf("deaths %+v", x)
	}
	if len(d.Recent) != 2 || d.Recent[0].ID != 2 || d.Recent[0].Won != 0 || d.Recent[1].Won != 1 || d.Recent[0].Damage != -1 {
		t.Errorf("recent %+v", d.Recent)
	}
	if d.Total.Streak != 1 || d.Total.StreakNow != -1 {
		t.Errorf("streaks %+v", d.Total)
	}
	_, d = askProfile(t, h, "player=Bravo&me=Alpha")
	if d.Player.You || d.Total.Games != 2 || d.Total.Wins != 1 || d.Total.Losses != 0 || d.Recent[0].Won != -1 {
		t.Errorf("Bravo: %+v", d)
	}
	// the filters
	for q, n := range map[string]int{"type=practice": 1, "type=standard": 1, "type=draft": 0, "type=custom": 0,
		"role=2": 1, "role=4": 0, fmt.Sprintf("shaper=%d", histEmber): 2, fmt.Sprintf("shaper=%d", histFenmore): 0} {
		if _, d := askProfile(t, h, "player=Alpha&"+q); d.Total.Games != n {
			t.Errorf("%s: %d games, want %d", q, d.Total.Games, n)
		}
	}
	if log.Len() != 0 {
		t.Errorf("log: %s", log)
	}
}

// Career's Multikills: the totals carry each size's sum over the matches, a match without any beside them.
func TestProfileMultikills(t *testing.T) {
	s, ps := historyFixture(t)
	for i, stats := range []map[string]int64{{"doubleKills": 2, "tripleKills": 1}, {"doubleKills": 1, "omniKills": 1}} {
		if _, err := s.InsertMatch(store.Match{GameID: int64(20 + i), Kind: "custom", Mode: "custom", Winner: 1, Reason: "guardian",
			Started: historyNow, Ended: historyNow.Add(time.Minute), DurationMs: 60000,
			Seats: []store.MatchSeat{{PersonaID: ps[0], UserID: 1, Team: 1, Won: true, Kills: 9, Stats: stats}}}); err != nil {
			t.Fatal(err)
		}
	}
	h := newHistory(s, nil, true, func() time.Time { return historyNow }, func(string, string, ...any) {})
	_, d := askProfile(t, h, "player=Alpha&me=Alpha&type=custom")
	for k, want := range map[string]int64{"doubleKills": 3, "tripleKills": 1, "omniKills": 1} {
		if d.Total.Stats[k].Sum != want {
			t.Errorf("%s %d, want %d", k, d.Total.Stats[k].Sum, want)
		}
	}
}

// The refusals, and names off: a player sees only their own profile, without the players they played with.
func TestProfileRules(t *testing.T) {
	on, _ := newTestHistory(t, true)
	off, _ := newTestHistory(t, false)
	for _, c := range []struct {
		h           *history
		kind, query string
		code        int
		has         string
	}{
		{on, web.HistoryProfile, "", 404, `"error":"unknownPlayer"`},
		{on, web.HistoryProfile, "player=Nobody", 404, `"error":"unknownPlayer"`},
		{on, web.HistoryProfile, "player=Charlie", 404, `"error":"unknownPlayer"`}, // a deleted account
		{on, web.HistoryProfile, "player=Alpha&type=x", 400, `"error":"badRequest"`},
		{on, web.HistoryProfile, "player=Alpha&role=5", 400, `"error":"badRequest"`},
		{on, web.HistoryProfile, "player=Alpha&shaper=4294967296", 400, `"error":"badRequest"`},
		{on, web.HistoryProfileGames, "player=Alpha&result=draw", 400, `"error":"badRequest"`},
		{on, web.HistoryProfileGames, "player=Alpha&n=0", 400, `"error":"badRequest"`},
		{on, web.HistoryProfileGames, "player=Alpha&before=x", 400, `"error":"badRequest"`},
		{on, web.HistoryProfile, "me=Alpha", 200, `"name":"Alpha","you":true`}, // no player: the asker
		{off, web.HistoryProfile, "player=Bravo&me=Alpha", 403, `"error":"namesOff"`},
		{off, web.HistoryProfileGames, "player=Bravo", 403, `"error":"namesOff"`},
		{off, web.HistoryProfile, "player=Alpha&me=Alpha", 200, `"mates":[]`},
	} {
		code, got := ask(c.h, c.kind, c.query)
		if code != c.code || !strings.Contains(got, c.has) || !strings.HasPrefix(got, `{"version":1,`) {
			t.Errorf("%s?%s: %d %s, want %d with %s", c.kind, c.query, code, got, c.code, c.has)
		}
	}
	if _, got := ask(off, web.HistoryProfileGames, "player=Alpha&me=Alpha"); strings.Contains(got, "Bravo") {
		t.Errorf("names off, the list names another player: %s", got)
	}
}

// What a live server's players have: a practice match everybody left (no winner, shaper or statistic) counts nowhere, a
// shaper without a title of its own (Rezen) has a name and a portrait, and one match together is enough for the mates.
func TestProfileLiveMatches(t *testing.T) {
	s := store.New()
	var who [2]store.Account
	for i, name := range []string{"Alpha", "Bravo"} {
		a, _, err := s.Login(name+"@example.com", historyNow.Add(-time.Hour))
		if err != nil {
			t.Fatal(err)
		}
		if who[i], err = s.Update(a.UserID, func(a *store.Account) { a.Personas[0].Name = name }); err != nil {
			t.Fatal(err)
		}
	}
	path := filepath.Join(t.TempDir(), "content.json")
	err := (&content.Content{Format: content.Format, Shapers: []content.Shaper{{Name: "PC_Weaver", CatalogID: 305372871, Portrait: "Heroes/Weaver/Weaver_portrait.dds"}},
		Items: []content.Item{{CatalogID: 305372871, Name: "Weaver", Type: "shaper", ItemType: content.ItemShaper, Status: content.StatusNone,
			Asset: "Weaver.Noun", MaxOwnable: 1, Shaper: "PC_Weaver"}}}).Write(path)
	if err != nil {
		t.Fatal(err)
	}
	c, err := content.Load(path)
	if err != nil {
		t.Fatal(err)
	}
	seat := func(i int, m store.MatchSeat) store.MatchSeat {
		m.Seat, m.PersonaID, m.UserID, m.Team = i, who[i].Personas[0].ID, who[i].UserID, 1
		return m
	}
	noun := content.AssetID("Weaver.Noun")
	for n, m := range []store.Match{
		{Kind: "practice", Reason: "left", Seats: []store.MatchSeat{seat(0, store.MatchSeat{Left: true})}},
		{Kind: "pvp", Winner: 1, Reason: "guardian", Seats: []store.MatchSeat{seat(0, store.MatchSeat{Noun: noun, Won: true, Kills: 3}),
			seat(1, store.MatchSeat{Noun: noun, Won: true})}},
		{Kind: "practice", Reason: "left", Seats: []store.MatchSeat{seat(0, store.MatchSeat{Left: true})}}} {
		m.GameID, m.Mode, m.DurationMs, m.Started = int64(n+1), m.Kind, 1500000, historyNow
		m.Ended = historyNow.Add(time.Duration(n+1) * time.Minute)
		if _, err := s.InsertMatch(m); err != nil {
			t.Fatal(err)
		}
	}
	h := newHistory(s, c, true, func() time.Time { return historyNow }, func(string, string, ...any) {})
	_, d := askProfile(t, h, "player=Alpha&me=Alpha")
	if d.Total.Games != 1 || d.Total.Wins != 1 || d.Total.Losses != 0 || len(d.Recent) != 1 {
		t.Errorf("the matches left count: %+v", d)
	}
	if len(d.Shapers) != 1 || d.Shapers[0].Shaper != "Rezen" || d.Pics[fmt.Sprint(d.Shapers[0].Noun)] != "PC_Weaver" {
		t.Errorf("shapers %+v, pics %v", d.Shapers, d.Pics)
	}
	if len(d.Mates) != 1 || d.Mates[0].Name != "Bravo" || d.Mates[0].Games != 1 {
		t.Errorf("mates %+v", d.Mates)
	}
	if _, got := ask(h, web.HistoryProfileGames, "player=Alpha"); !strings.Contains(got, `"count":1,`) || !strings.Contains(got, `"shaper":"Rezen"`) {
		t.Errorf("the list: %s", got)
	}
}

// Many games: every one is counted once over the pages, new games show at once, Unrated ones never.
func TestProfilePages(t *testing.T) {
	s := store.New()
	a, _, err := s.Login("alpha@example.com", historyNow.Add(-time.Hour))
	if err != nil {
		t.Fatal(err)
	}
	if _, err := s.Update(a.UserID, func(a *store.Account) { a.Personas[0].Name = "Alpha" }); err != nil {
		t.Fatal(err)
	}
	id := a.Personas[0].ID
	game := func(n int, unrated bool) {
		t.Helper()
		won := n%3 != 0
		m := store.Match{GameID: int64(n + 1), Kind: "pvp", Mode: "pvp", Winner: 2, Reason: "guardian", Unrated: unrated,
			Started: historyNow.Add(time.Duration(n) * time.Minute), Ended: historyNow.Add(time.Duration(n+1) * time.Minute),
			DurationMs: 60000, Seats: []store.MatchSeat{{Seat: 0, PersonaID: id, UserID: a.UserID, Team: 1,
				Noun: content.AssetID("ember.Noun"), Role: 1 + n%4, Won: won, Kills: int64(n % 7)}}}
		if won {
			m.Winner = 1
		}
		if _, err := s.InsertMatch(m); err != nil {
			t.Fatal(err)
		}
	}
	for n := 0; n < 120; n++ {
		game(n, false)
	}
	h := newHistory(s, historyContent(t), true, func() time.Time { return historyNow }, func(string, string, ...any) {})
	seen, before := map[int64]bool{}, int64(0)
	for page := 0; page < 10; page++ {
		_, got := ask(h, web.HistoryProfileGames, fmt.Sprintf("player=Alpha&n=50&before=%d", before))
		var d struct {
			Count      int
			More       bool
			NextBefore int64
			Matches    []struct{ ID int64 }
		}
		if err := json.Unmarshal([]byte(got), &d); err != nil || d.Count != 120 {
			t.Fatalf("page %d: %v, count %d", page, err, d.Count)
		}
		for _, m := range d.Matches {
			if seen[m.ID] || (before > 0 && m.ID >= before) {
				t.Errorf("match %d twice or out of order", m.ID)
			}
			seen[m.ID] = true
		}
		if before = d.NextBefore; !d.More {
			break
		}
	}
	if len(seen) != 120 {
		t.Errorf("%d matches over the pages, want 120", len(seen))
	}
	for _, c := range []struct {
		unrated bool
		games   int
	}{{false, 121}, {true, 121}, {false, 122}} {
		game(200, c.unrated)
		if _, d := askProfile(t, h, "player=Alpha"); d.Total.Games != c.games || len(d.Recent) != profileRecent {
			t.Errorf("after a new game (unrated %v): %d games, %d recent, want %d", c.unrated, d.Total.Games, len(d.Recent), c.games)
		}
	}
}

// A player without a game: an answer with empty lists, never null.
func TestProfileEmpty(t *testing.T) {
	s := store.New()
	a, _, err := s.Login("new@example.com", historyNow)
	if err != nil {
		t.Fatal(err)
	}
	if _, err := s.Update(a.UserID, func(a *store.Account) { a.Personas[0].Name = "Newcomer" }); err != nil {
		t.Fatal(err)
	}
	h := newHistory(s, nil, true, func() time.Time { return historyNow }, func(string, string, ...any) {})
	for _, kind := range []string{web.HistoryProfile, web.HistoryProfileGames} {
		code, got := ask(h, kind, "player=Newcomer")
		if code != 200 || strings.Contains(got, "null") {
			t.Errorf("%s: %d %s", kind, code, got)
		}
	}
}

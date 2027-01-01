package dgserver

// The Leaderboard page's JSON (common/leaderboard.html in the client's Leaderboard screen):
//
//	leaderboard.json   ?mode=standard|draft|custom&me=<name>: the ranking by skill rating as Stats::getLeaderboard
//	                   answers it, and for each player the three shapers played most and the last three matches, both
//	                   from the rated matches of that game type
//
// Everything comes from the ratings and matches the server already stores: no table, no migration, nothing written. The
// stored matches are read once, a page at a time, and after that only the new ones.

import (
	"net/http"
	"net/url"
	"slices"
	"sort"
	"strings"
	"sync"
	"time"

	"dawngate/server/internal/rating"
	"dawngate/server/internal/store"
)

const (
	boardRows = 200              // the most players listed, as in the game's own list
	boardTop  = 3                // shapers per player
	boardLast = 3                // matches per player
	boardWeek = 7                // days of the asking player's rating change
	boardAge  = 10 * time.Second // how long a ranking is kept
)

// boardStore is what the Leaderboard page reads beside historyStore (*store.Store).
type boardStore interface {
	RatingLeaderboard(mode, excludeFrom string, minGames, limit int) ([]store.LeaderRow, error)
	MatchesAfter(after int64, limit int) ([]store.Match, error)
	PersonaByName(name string) (store.Account, store.Persona, bool)
}

// boardShaper is a shaper of a player's, with the rated matches and wins on it.
type boardShaper struct {
	Noun  uint32 `json:"noun"`
	Games int    `json:"games"` // 0: known only from before the matches were stored
	Wins  int    `json:"wins"`
	last  int64
}

type boardGame struct {
	ID      int64  `json:"id"`
	Won     bool   `json:"won"`
	Noun    uint32 `json:"noun"`
	Kills   int64  `json:"kills"`
	Deaths  int64  `json:"deaths"`
	Assists int64  `json:"assists"`
}

// boardPlayer is a player's rated matches of one game type.
type boardPlayer struct {
	shapers map[uint32]*boardShaper
	last    []boardGame // newest first
}

type boardRow struct {
	Rank   int           `json:"rank"`
	Before int           `json:"before"` // the rank before today's matches, 0 none
	Name   string        `json:"name"`
	You    bool          `json:"you,omitempty"`
	Games  uint32        `json:"games"`
	Wins   uint32        `json:"wins"`
	Rating int64         `json:"rating,omitempty"` // left out when players see none (blaze's ShownRating)
	Top    []boardShaper `json:"top"`
	Last   []boardGame   `json:"last"`
}

// boardMe is the asking player. Games are the rated ones in this game type; Week is the rating change of the last seven
// days, left out when they had no rank before them.
type boardMe struct {
	Name  string `json:"name"`
	Rank  int    `json:"rank"` // 0: not listed
	Games uint32 `json:"games"`
	Week  *int64 `json:"week,omitempty"`
}

// boardData is leaderboard.json.
type boardData struct {
	Version    int               `json:"version"`
	ServerTime int64             `json:"serverTime"`
	Mode       string            `json:"mode"`
	MinGames   int               `json:"minGames"`
	Rows       []boardRow        `json:"rows"`
	Me         *boardMe          `json:"me,omitempty"`
	Pics       map[uint32]string `json:"pics"`
	Nouns      map[uint32]string `json:"nouns"`
}

// boardRanking are a game type's rankings now, before today and a week ago.
type boardRanking struct {
	at                time.Time
	now, before, week []store.LeaderRow
}

// board answers leaderboard.json.
type board struct {
	p        *profile // the shapers' ids, names and portraits
	st       boardStore
	minGames int
	shown    func(rating float64, games uint32) bool // whether players see this rating (nil: never)

	mu      sync.Mutex
	after   int64                             // the last match read
	players map[string]map[int64]*boardPlayer // by game type, by persona
	ranks   map[string]boardRanking
}

func newBoard(p *profile, st boardStore, minGames int) *board {
	b := &board{p: p, st: st, minGames: max(minGames, 1), players: map[string]map[int64]*boardPlayer{}, ranks: map[string]boardRanking{}}
	for _, mode := range rating.Modes() {
		b.players[mode] = map[int64]*boardPlayer{}
	}
	return b
}

// read takes in the matches stored since the last time (b.mu held).
func (b *board) read() error {
	for {
		ms, err := b.st.MatchesAfter(b.after, store.MaxMatchPage)
		if err != nil {
			return err
		}
		for _, m := range ms {
			b.after = m.ID
			if v := rating.Judge(m); v.Rated && b.players[v.Mode] != nil {
				b.count(b.players[v.Mode], m)
			}
		}
		if len(ms) < store.MaxMatchPage {
			return nil
		}
	}
}

func (b *board) count(players map[int64]*boardPlayer, m store.Match) {
	seen := map[int64]bool{}
	for _, s := range m.Seats {
		if s.Bot || s.UserID == 0 || s.PersonaID == 0 || s.Team < 1 || s.Team > 2 || seen[s.PersonaID] {
			continue
		}
		seen[s.PersonaID] = true
		pl := players[s.PersonaID]
		if pl == nil {
			pl = &boardPlayer{shapers: map[uint32]*boardShaper{}}
			players[s.PersonaID] = pl
		}
		won := s.Team == m.Winner // as the rating counts it, also for a player who left
		noun := b.p.noun(s.Noun)
		g := boardGame{ID: m.ID, Won: won, Noun: noun, Kills: s.Kills, Deaths: s.Deaths, Assists: s.Assists}
		pl.last = append([]boardGame{g}, pl.last[:min(len(pl.last), boardLast-1)]...)
		if noun == 0 {
			continue
		}
		sh := pl.shapers[noun]
		if sh == nil {
			sh = &boardShaper{Noun: noun}
			pl.shapers[noun] = sh
		}
		sh.Games++
		if won {
			sh.Wins++
		}
		sh.last = m.ID
	}
}

// top are the shapers played most; of two played as often, the one played last.
func (pl *boardPlayer) top() []boardShaper {
	out := []boardShaper{}
	for _, s := range pl.shapers {
		out = append(out, *s)
	}
	sort.Slice(out, func(i, j int) bool {
		x, y := out[i], out[j]
		if x.Games != y.Games {
			return x.Games > y.Games
		}
		if x.last != y.last {
			return x.last > y.last
		}
		return x.Noun < y.Noun
	})
	return out[:min(len(out), boardTop)]
}

// ranking is a game type's (b.mu held).
func (b *board) ranking(mode string, now time.Time) (boardRanking, error) {
	if r, ok := b.ranks[mode]; ok && now.Sub(r.at) >= 0 && now.Sub(r.at) < boardAge {
		return r, nil
	}
	r, day := boardRanking{at: now}, now.UTC()
	var err error
	if r.now, err = b.st.RatingLeaderboard(mode, "", b.minGames, boardRows); err != nil {
		return r, err
	}
	if r.before, err = b.st.RatingLeaderboard(mode, day.Format("2006-01-02"), b.minGames, boardRows); err != nil {
		return r, err
	}
	if r.week, err = b.st.RatingLeaderboard(mode, day.AddDate(0, 0, 1-boardWeek).Format("2006-01-02"), b.minGames, boardRows); err != nil {
		return r, err
	}
	b.ranks[mode] = r
	return r, nil
}

func (b *board) data(q url.Values) (any, int, string, string) {
	mode := strings.ToLower(strings.TrimSpace(q.Get("mode")))
	if mode == "" {
		mode = store.ModeStandard
	}
	if !slices.Contains(rating.Modes(), mode) {
		return nil, http.StatusBadRequest, "badRequest", "mode must be standard, draft or custom"
	}
	now := b.p.h.now()
	d := boardData{Version: historyVersion, ServerTime: now.Unix(), Mode: mode, MinGames: b.minGames, Rows: []boardRow{}}
	d.Pics, d.Nouns = b.p.pics()
	var me int64
	if acct, per, ok := b.st.PersonaByName(q.Get("me")); ok && strings.TrimSpace(q.Get("me")) != "" {
		me = per.ID
		d.Me = &boardMe{Name: per.Name, Games: acct.History.RatingIn(mode).Games}
	}
	b.mu.Lock()
	defer b.mu.Unlock()
	r, err := b.ranking(mode, now)
	if err == nil {
		err = b.read()
	}
	if err != nil {
		b.p.h.logf("http", "leaderboard: %v", err)
		return nil, http.StatusInternalServerError, "storeError", "the leaderboard can't be read"
	}
	before := map[int64]int{}
	for i, x := range r.before {
		before[x.PersonaID] = i + 1
	}
	for i, x := range r.now {
		row := boardRow{Rank: i + 1, Before: before[x.PersonaID], Name: x.Name, You: x.PersonaID == me, Games: x.Games, Wins: x.Wins,
			Top: []boardShaper{}, Last: []boardGame{}}
		if b.shown != nil && b.shown(float64(x.Rating), x.RatedGames) {
			row.Rating = int64(x.Rating)
		}
		if pl := b.players[mode][x.PersonaID]; pl != nil {
			row.Top = pl.top()
			if b.p.h.names || row.You { // with the names off a player sees only their own matches
				row.Last = pl.last
			}
		}
		if len(row.Top) == 0 && x.Shaper != 0 { // ranked before the matches were stored
			row.Top = append(row.Top, boardShaper{Noun: b.p.noun(x.Shaper)})
		}
		if row.You {
			d.Me.Rank = row.Rank
			for _, w := range r.week {
				if w.PersonaID == me && row.Rating > 0 {
					diff := int64(x.Rating) - int64(w.Rating)
					d.Me.Week = &diff
				}
			}
		}
		d.Rows = append(d.Rows, row)
	}
	return d, http.StatusOK, "", ""
}

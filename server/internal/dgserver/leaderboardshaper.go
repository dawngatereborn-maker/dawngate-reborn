package dgserver

// A shaper's own list on the Leaderboard page (leaderboard.json?shaper=<noun>): the players with enough recent rated
// matches on it, by their skill rating plus or minus a few points for what they won and lost with that shaper. Counted
// from the same matches as the page's other numbers (leaderboardpage.go), nothing stored.

import (
	"cmp"
	"slices"
	"time"

	"dawngate/server/internal/content"
	"dawngate/server/internal/store"
)

const (
	boardDays  = 90  // how many days back a shaper's matches count
	boardNeed  = 5   // matches to be listed
	boardOpen  = 3   // players that open a list; below it the page shows who is close
	boardStep  = 20  // points for a win, and off for a loss
	boardMost  = 150 // the most points either way
	boardNear  = 3   // players shown as close
	boardBuild = 6   // items of a build
)

// boardPlay is one of a player's recent games on a shaper.
type boardPlay struct {
	boardGame
	ended time.Time
	items []int64 // the build's items at the end; nil: the match host sent none
}

// boardItem is an item with the share of games (percent) that ended with it.
type boardItem struct {
	ID    int64 `json:"id"`
	Share int   `json:"share"`
}

type boardItemName struct {
	Name string `json:"name"`
	Icon string `json:"icon,omitempty"`
}

// boardListRow is a player on a shaper's list, the numbers from that shaper's matches in the last boardDays days.
type boardListRow struct {
	Rank    int           `json:"rank,omitempty"` // 0: not listed (Near)
	Name    string        `json:"name"`
	You     bool          `json:"you,omitempty"`
	Score   int64         `json:"score,omitempty"` // Rating with the points; both left out when players see no rating
	Rating  int64         `json:"rating,omitempty"`
	Badge   string        `json:"badge,omitempty"`
	Games   int           `json:"games"`
	Wins    int           `json:"wins"`
	Kills   int64         `json:"kills"`
	Deaths  int64         `json:"deaths"`
	Assists int64         `json:"assists"`
	Left    int           `json:"left,omitempty"` // rated matches on any shaper still missing to have a rank
	Build   []boardItem   `json:"build"`
	Last    []boardGame   `json:"last"`
	Also    []boardShaper `json:"also"` // the other shapers played most
	order   int64
	persona int64
}

// boardList is a shaper's list.
type boardList struct {
	Noun  uint32                  `json:"noun"`
	Days  int                     `json:"days"`
	Need  int                     `json:"need"`
	Open  int                     `json:"open"`
	Step  int                     `json:"step"`
	Most  int                     `json:"most"`
	Rows  []boardListRow          `json:"rows"`
	Near  []boardListRow          `json:"near"`
	Me    *boardListRow           `json:"me,omitempty"` // the asking player's, listed or not
	Build []boardItem             `json:"build"`        // the items these players end their games with most
	Items map[int64]boardItemName `json:"items"`
}

func boardRecent(m store.Match, now time.Time) bool {
	return m.Ended.After(now.AddDate(0, 0, -boardDays))
}

// recent are the plays still within the days, the older ones dropped.
func (s *boardShaper) recent(now time.Time) []boardPlay {
	from, i := now.AddDate(0, 0, -boardDays), 0
	for i < len(s.plays) && !s.plays[i].ended.After(from) {
		i++
	}
	s.plays = s.plays[i:]
	return s.plays
}

// buildItems are the finished items of a build: no basic part of one, no consumable, no battle spell.
func buildItems(c *content.Content) map[int64]bool {
	out := map[int64]bool{}
	if c != nil {
		for _, it := range c.MatchItems {
			if (it.Tier == "Advanced" || it.Tier == "Legendary") && it.Category != "Ability" && it.Category != "Consumable" && !it.Consumable && !it.Cheat {
				out[int64(content.AssetID(it.Name+".Item"))] = true
			}
		}
	}
	return out
}

// build is an inventory's finished items, each once; nil without an inventory.
func (b *board) build(bag []int64) []int64 {
	if len(bag) == 0 {
		return nil
	}
	out := []int64{}
	for _, id := range bag {
		if b.builds[id] && !slices.Contains(out, id) {
			out = append(out, id)
		}
	}
	return out
}

// usual are the items most of the games ended with.
func usual(plays []boardPlay) []boardItem {
	games, count := 0, map[int64]int{}
	for _, g := range plays {
		if g.items != nil {
			games++
		}
		for _, id := range g.items {
			count[id]++
		}
	}
	out := []boardItem{}
	for id, n := range count {
		out = append(out, boardItem{ID: id, Share: (200*n + games) / (2 * games)})
	}
	slices.SortFunc(out, func(x, y boardItem) int {
		return cmp.Or(cmp.Compare(count[y.ID], count[x.ID]), cmp.Compare(x.ID, y.ID))
	})
	return out[:min(len(out), boardBuild)]
}

// shaperList is a shaper's list in a game type (b.mu held). Only players with a place among the rated ones are on it:
// an account that is banned, deleted or never rated isn't.
func (b *board) shaperList(mode string, noun uint32, r boardRanking, me int64, now time.Time) *boardList {
	l := &boardList{Noun: noun, Days: boardDays, Need: boardNeed, Open: boardOpen, Step: boardStep, Most: boardMost, Rows: []boardListRow{},
		Near: []boardListRow{}, Items: map[int64]boardItemName{}}
	plays := map[int64][]boardPlay{}
	for id, pl := range b.players[mode] {
		acct, ok := r.all[id]
		if sh := pl.shapers[noun]; ok && sh != nil && len(sh.recent(now)) > 0 {
			plays[id] = sh.plays
			row := b.listRow(acct, pl, sh, id == me)
			if row.Games >= boardNeed && row.Left == 0 {
				l.Rows = append(l.Rows, row)
			} else {
				l.Near = append(l.Near, row)
			}
		}
	}
	slices.SortFunc(l.Rows, func(x, y boardListRow) int {
		return cmp.Or(cmp.Compare(y.order, x.order), cmp.Compare(y.Games, x.Games), cmp.Compare(x.persona, y.persona))
	})
	missing := func(x boardListRow) int { return max(boardNeed-x.Games, x.Left) }
	slices.SortFunc(l.Near, func(x, y boardListRow) int {
		return cmp.Or(cmp.Compare(missing(x), missing(y)), cmp.Compare(y.Games, x.Games), cmp.Compare(x.persona, y.persona))
	})
	for i := range l.Rows {
		l.Rows[i].Rank = i + 1
	}
	for _, rows := range [][]boardListRow{l.Rows, l.Near} {
		for i := range rows {
			if rows[i].You {
				x := rows[i]
				l.Me = &x
			}
		}
	}
	l.Rows, l.Near = l.Rows[:min(len(l.Rows), boardRows)], l.Near[:min(len(l.Near), boardNear)]

	var all []boardPlay
	for _, x := range l.Rows {
		all = append(all, plays[x.persona]...)
	}
	if len(l.Rows) == 0 {
		for _, x := range l.Near {
			all = append(all, plays[x.persona]...)
		}
	}
	l.Build = usual(all)
	name := func(items []boardItem) {
		for _, x := range items {
			title, icon := b.p.h.itemName(x.ID, false)
			l.Items[x.ID] = boardItemName{Name: title, Icon: icon}
		}
	}
	name(l.Build)
	for _, rows := range [][]boardListRow{l.Rows, l.Near} {
		for _, x := range rows {
			name(x.Build)
		}
	}
	if l.Me != nil {
		name(l.Me.Build)
	}
	return l
}

func (b *board) listRow(acct store.LeaderRow, pl *boardPlayer, sh *boardShaper, you bool) boardListRow {
	row := boardListRow{Name: acct.Name, You: you, Games: len(sh.plays), Left: max(b.minGames-int(acct.RatedGames), 0), Build: usual(sh.plays),
		Last: []boardGame{}, Also: []boardShaper{}, persona: acct.PersonaID}
	for i := len(sh.plays) - 1; i >= 0; i-- {
		g := sh.plays[i]
		if g.Won {
			row.Wins++
		}
		row.Kills, row.Deaths, row.Assists = row.Kills+g.Kills, row.Deaths+g.Deaths, row.Assists+g.Assists
		if len(row.Last) < boardLast && (b.p.h.names || you) { // with the names off a player sees only their own matches
			row.Last = append(row.Last, g.boardGame)
		}
	}
	points := int64(min(max(boardStep*(2*row.Wins-row.Games), -boardMost), boardMost))
	row.order = int64(acct.Rating) + points
	if b.shown != nil && b.shown(float64(acct.Rating), acct.RatedGames) {
		row.Rating, row.Score = int64(acct.Rating), max(row.order, 1)
	}
	for _, s := range pl.top() {
		if s.Noun != sh.Noun && len(row.Also) < boardTop-1 {
			row.Also = append(row.Also, s)
		}
	}
	return row
}

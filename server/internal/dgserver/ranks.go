package dgserver

// The rank badges (--rank-badges): Champion, Diamond, Platinum, Gold, Silver, Bronze, and Unranked below
// --leaderboard-min-games rated games. A badge always follows the Standard rating, whatever game type a screen shows.
//
// The ratings a badge starts at are shares of the rated players, set once a month: from the ratings as they stood before
// the 1st (UTC), then kept in the server setting ranks.cuts, so they stay the same through the month and a restart. With
// fewer than rankLeast rated players there are no badges. Who sees a rating sees the badge, and only then
// (blaze.Server.ShownRating): the badge is that rating in another form. Who hides their rank (blaze's showrank.go) has no
// badge, not even Unranked; the shares are of all rated players, hidden ones too, so no choice moves anyone's badge.

import (
	"encoding/json"
	"math"
	"sync"
	"time"

	"dawngate/server/internal/store"
	"dawngate/server/internal/uichannel"
)

const (
	rankSetting   = "ranks.cuts"
	rankLeast     = 10  // rated players needed for badges at all
	rankMany      = 600 // rated players from which the 2014 shares hold
	rankChampions = 3   // Champions there are at least
	rankWood      = "wood"
	rankLowest    = "bronze"
)

// rankShares are the badges above Bronze, the best first: the share of the rated players (percent) that has this badge
// or a better one, with few players and with many (Waystone's own of 2014).
var rankShares = []struct {
	id        string
	few, many float64
}{{"champion", 5, 0.5}, {"diamond", 15, 3}, {"platinum", 30, 10}, {"gold", 50, 25}, {"silver", 75, 50}}

// rankTier is a badge with the rating it starts at.
type rankTier struct {
	ID    string  `json:"id"`
	Share float64 `json:"share"`
	From  int64   `json:"from"`
}

// rankCuts are a month's.
type rankCuts struct {
	Month    string     `json:"month"`   // "2027-01"
	Players  int        `json:"players"` // rated players they were made from
	MinGames int        `json:"minGames"`
	Tiers    []rankTier `json:"tiers"` // the best first, without Bronze; empty: too few players
}

// rankStore is what the badges read and write (*store.Store).
type rankStore interface {
	RatingLeaderboard(mode, excludeFrom string, minGames, limit int) ([]store.LeaderRow, error)
	Setting(key string) (string, time.Time, bool, error)
	SetSetting(key, value string, now time.Time) error
}

// ranks hands out the month's cut-offs.
type ranks struct {
	st       rankStore
	minGames int
	now      func() time.Time
	logf     func(who, format string, a ...any)

	state func(user int64) (rankState, bool) // a player's ranks.state (attach)
	ui    *uichannel.Server

	mu    sync.Mutex
	cuts  *rankCuts
	retry time.Time // after a store error, or while there are too few players
}

// cutRanks are the cut-offs of ratings, the best first.
func cutRanks(ratings []int64) []rankTier {
	out := []rankTier{}
	n := len(ratings)
	if n < rankLeast {
		return out
	}
	least := rankChampions
	for _, s := range rankShares {
		share := s.few
		if n >= rankMany {
			share = s.many
		}
		least = max(least, int(math.Ceil(share*float64(n)/100-1e-9)))
		out = append(out, rankTier{ID: s.id, Share: share, From: ratings[least-1]})
	}
	return out
}

// current are this month's cut-offs, nil without badges (also on a nil ranks: --rank-badges off).
func (r *ranks) current() *rankCuts {
	if r == nil {
		return nil
	}
	now := r.now().UTC()
	month := now.Format("2006-01")
	r.mu.Lock()
	defer r.mu.Unlock()
	if r.cuts == nil || r.cuts.Month != month {
		if now.Before(r.retry) {
			return nil
		}
		r.retry = now.Add(time.Minute)
		c, err := r.read(month, now)
		if err != nil {
			r.logf("http", "rank badges: %v", err)
			return nil
		}
		if len(c.Tiers) == 0 {
			return nil
		}
		r.cuts = c
	}
	return r.cuts
}

// read takes the month's from the setting, or makes and stores them.
func (r *ranks) read(month string, now time.Time) (*rankCuts, error) {
	var c rankCuts
	v, _, found, err := r.st.Setting(rankSetting)
	if err != nil {
		return nil, err
	}
	if found && json.Unmarshal([]byte(v), &c) == nil && c.Month == month && c.MinGames == r.minGames && len(c.Tiers) == len(rankShares) {
		return &c, nil
	}
	rows, err := r.st.RatingLeaderboard(store.ModeStandard, month+"-01", r.minGames, math.MaxInt32)
	if err != nil {
		return nil, err
	}
	var ratings []int64
	for _, x := range rows {
		ratings = append(ratings, int64(x.Rating))
	}
	c = rankCuts{Month: month, Players: len(rows), MinGames: r.minGames, Tiers: cutRanks(ratings)}
	if len(c.Tiers) == 0 {
		return &c, nil
	}
	b, _ := json.Marshal(c) // only plain types: can't fail
	if err := r.st.SetSetting(rankSetting, string(b), now); err != nil {
		return nil, err
	}
	r.logf("http", "rank badges: the ratings of %s set from %d rated players: %s", month, c.Players, b)
	return &c, nil
}

// badge is a Standard rating's badge; shown: whether players see that rating.
func (c *rankCuts) badge(rating int64, shown bool) string {
	switch {
	case c == nil:
		return ""
	case !shown:
		return rankWood
	}
	for _, t := range c.Tiers {
		if rating >= t.From {
			return t.ID
		}
	}
	return rankLowest
}

// rankState is the UI channel's ranks.state: the player's own badge, for the top bar.
type rankState struct {
	Badge  string    `json:"badge,omitempty"`
	Rating int64     `json:"rating,omitempty"`
	Ranks  *rankCuts `json:"ranks,omitempty"`
}

// attach answers ranks.get with ranks.state (client_ui/menu/RankBadge.as).
func (r *ranks) attach(ui *uichannel.Server, st *store.Store, rating func(store.Account) (int64, bool), hidden func(store.Account) bool) {
	r.ui = ui
	r.state = func(user int64) (rankState, bool) {
		acct, ok := hudPrefs{st}.account(user)
		if !ok {
			return rankState{}, false
		}
		if hidden(acct) {
			return rankState{}, true
		}
		v, shown := rating(acct)
		d := rankState{Ranks: r.current()}
		if d.Badge = d.Ranks.badge(v, shown); shown {
			d.Rating = v
		}
		return d, true
	}
	ui.Handle("ranks.get", func(user int64, _ json.RawMessage) error {
		if !r.tell(user) {
			return store.ErrNoAccount
		}
		return nil
	})
}

// tell sends the player their ranks.state.
func (r *ranks) tell(user int64) bool {
	d, ok := r.state(user)
	if ok {
		r.ui.Send(user, "ranks.state", d)
	}
	return ok
}

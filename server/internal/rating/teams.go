package rating

import (
	"math"
	"math/bits"
	"sort"

	"dawngate/server/internal/store"
)

// Fair teams for a custom lobby (BALANCE2). The client's own BALANCE (GameRosterManager_BalanceTeams 0x006A1DC0) takes
// the split with the closest average rating. That leaves three gaps a host notices: a player without rated games weighs
// as much as an average veteran (the start value 1500), with an odd number of players the bigger side is a whole player
// stronger (an average doesn't see it), and pressing it again gives the same teams. Here a player the rating
// doesn't know yet counts by their experience, the sides are compared by what all their seats bring, and every split that is about as good as
// the best one is offered in turn.
//
// The community is small and few matches are rated, while its players run from new to the genre to 2014's leaderboard.
// So until the matches know a player, what they said about themselves counts (Experience), a host may correct it, and
// two sides are only alike when they are alike player by player: one star and four beginners don't match five average
// players although the sums do.
const (
	// NewcomerGames is how many rated games it takes until a rating counts in full (as many as the Leaderboard asks).
	NewcomerGames = 10
	// UnknownValue is a player's start without rated games and without an answer: a little below the average of 1500.
	UnknownValue = 1300
	// CorrectionStep is what one step of a host's correction ("plays stronger", "plays weaker") changes.
	CorrectionStep = 150
	maxCorrection  = 3
	// OpenSeatValue is what the smaller side's open seat counts: nobody, or a bot, which plays below a newcomer.
	OpenSeatValue = 1000
	// shapeWeight is how much the sides' difference player by player (the best against the best, and so on) counts
	// beside the difference of their sums.
	shapeWeight = 0.25
	// splitSlack is how much worse than the best split, per seat, a split may be to be offered on another press.
	splitSlack = 20
	// maxTeamPlayers is the most players two teams have.
	maxTeamPlayers = 10
)

// TeamPlayer is a player to seat: the value TeamValue gives and their team now (0, 1).
type TeamPlayer struct {
	ID    int64
	Value float64
	Team  int
}

// Experience is a player's own answer about their experience: with MOBAs in general and with Dawngate. The zero value
// is no answer.
type Experience struct {
	Moba     int // 1 new to them, 2 plays for fun, 3 plays ranked, 4 high rank
	Dawngate int // 1 new, 2 played before, 3 knows it well
}

var (
	mobaStart     = [...]float64{0, 1050, 1250, 1450, 1650}
	dawngateStart = [...]float64{0, 0, 100, 200}
)

// Start is the value a player starts with before any rated game.
func (e Experience) Start() float64 {
	if e.Moba < 1 || e.Moba >= len(mobaStart) || e.Dawngate < 1 || e.Dawngate >= len(dawngateStart) {
		return UnknownValue
	}
	return mobaStart[e.Moba] + dawngateStart[e.Dawngate]
}

// TeamValue is what an account counts for in a lobby of game type mode: its start from exp, which each of its first
// NewcomerGames rated games replaces by a tenth with the rating, plus the host's correction in steps. The type's own
// rating counts once it has NewcomerGames rated games; before that the standard rating knows the player better.
func TeamValue(h store.History, mode string, exp Experience, correction int) float64 {
	r := h.RatingIn(mode).OrStart()
	if r.Games < NewcomerGames {
		r = h.Rating.OrStart()
	}
	known := min(float64(r.Games)/NewcomerGames, 1)
	return known*r.Value + (1-known)*exp.Start() + CorrectionStep*float64(max(-maxCorrection, min(correction, maxCorrection)))
}

// Split is one way to make the teams: a bit per player (in the order given) that plays on team 1, else team 0. Lead is
// how much stronger team 1 is per seat (below 0: team 0).
type Split struct {
	Team1 uint16
	Lead  float64
	cost  float64
}

// Team is player i's team.
func (s Split) Team(i int) int { return int(s.Team1 >> i & 1) }

// key is the split without its sides, for "the same two groups".
func (s Split) key(n int) uint16 {
	if s.Team1&1 != 0 {
		return ^s.Team1 & (1<<n - 1)
	}
	return s.Team1
}

// FairSplits are the splits of ps into two sides (as even in number as it goes) that are about as fair as the fairest,
// the fairest first; tie orders splits of the same fairness (a lobby nobody of which is rated: nil leaves their order).
// Each has the sides that move fewer players. None for fewer than two players or more than two teams hold.
func FairSplits(ps []TeamPlayer, tie func(n int, swap func(i, j int))) []Split {
	n := len(ps)
	if n < 2 || n > maxTeamPlayers {
		return nil
	}
	seats := float64(n - n/2)
	var all []Split
	for m := uint16(0); m < 1<<n; m++ {
		// each pair of groups once: with even sides the first player stays on team 0 here
		if bits.OnesCount16(m) != n/2 || n%2 == 0 && m&1 != 0 {
			continue
		}
		var sum [2]float64
		var side [2][]float64
		moves := 0
		for i, p := range ps {
			t := int(m >> i & 1)
			sum[t] += p.Value
			side[t] = append(side[t], p.Value)
			if t != p.Team {
				moves++
			}
		}
		if n%2 != 0 {
			side[1] = append(side[1], OpenSeatValue)
			sum[1] += OpenSeatValue
		}
		sp := Split{Team1: m, Lead: (sum[1] - sum[0]) / seats}
		sort.Float64s(side[0])
		sort.Float64s(side[1])
		shape := 0.0
		for i := range side[0] {
			shape += math.Abs(side[0][i] - side[1][i])
		}
		sp.cost = math.Abs(sp.Lead) + shapeWeight*shape/seats
		if moves > n-moves { // the same groups with the sides the other way round
			sp.Team1, sp.Lead = ^m&(1<<n-1), -sp.Lead
		}
		all = append(all, sp)
	}
	if tie != nil {
		tie(len(all), func(i, j int) { all[i], all[j] = all[j], all[i] })
	}
	sort.SliceStable(all, func(i, j int) bool { return math.Round(all[i].cost) < math.Round(all[j].cost) })
	k := 0
	for k < len(all) && all[k].cost <= all[0].cost+splitSlack {
		k++
	}
	return all[:k]
}

// NextSplit is the first of fair that makes groups not in seen (keys of earlier ones), and its key; with every one
// seen, the first that differs from last, so the host's next press always changes something when it can. ok is false
// for an empty fair.
func NextSplit(fair []Split, n int, seen map[uint16]bool, last uint16) (s Split, key uint16, ok bool) {
	for _, s := range fair {
		if k := s.key(n); !seen[k] {
			return s, k, true
		}
	}
	for _, s := range fair {
		if k := s.key(n); k != last {
			return s, k, true
		}
	}
	if len(fair) > 0 {
		return fair[0], fair[0].key(n), true
	}
	return Split{}, 0, false
}

// The words for a split: never numbers, since a player may have chosen not to show theirs.
const (
	FairEven  = "even"  // about 46 to 54 in 100 games
	FairClose = "close" // about 41 to 59
	FairTeam0 = "team0" // team 0 is stronger, and no split is much better
	FairTeam1 = "team1"
)

// Fairness is the word for s.
func (s Split) Fairness() string {
	switch d := math.Abs(s.Lead); {
	case d < 25:
		return FairEven
	case d < 60:
		return FairClose
	case s.Lead < 0:
		return FairTeam0
	}
	return FairTeam1
}

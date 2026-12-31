package rating

import (
	"math"
	"math/bits"
	"math/rand"
	"testing"

	"dawngate/server/internal/store"
)

func lobby(values ...float64) []TeamPlayer {
	ps := make([]TeamPlayer, len(values))
	for i, v := range values {
		ps[i] = TeamPlayer{ID: int64(i + 1), Value: v, Team: i % 2}
	}
	return ps
}

func sums(ps []TeamPlayer, s Split) (sum [2]float64, count [2]int) {
	for i, p := range ps {
		sum[s.Team(i)] += p.Value
		count[s.Team(i)]++
	}
	return
}

// What a player said counts until the matches know them; the type's own rating counts once it is known.
func TestTeamValue(t *testing.T) {
	rated := func(v float64, g uint32) store.Rating { return store.Rating{Value: v, RD: 80, Vol: .06, Games: g} }
	draft := func(std, v float64, g uint32) store.History {
		return store.History{Rating: rated(std, 30), ModeRatings: map[string]store.Rating{Draft: rated(v, g)}}
	}
	for _, c := range []struct {
		name string
		h    store.History
		mode string
		exp  Experience
		fix  int
		want float64
	}{
		{"nothing known", store.History{}, Standard, Experience{}, 0, 1300},
		{"new to all of it", store.History{}, Standard, Experience{1, 1}, 0, 1050},
		{"high rank elsewhere, new here", store.History{}, Standard, Experience{4, 1}, 0, 1650},
		{"a veteran back", store.History{}, Standard, Experience{3, 3}, 0, 1650},
		{"an answer out of range", store.History{}, Standard, Experience{9, 1}, 0, 1300},
		{"half way", store.History{Rating: rated(1600, 5)}, Standard, Experience{1, 1}, 0, 1325},
		{"known: the answer is gone", store.History{Rating: rated(1600, 10)}, Standard, Experience{1, 1}, 0, 1600},
		{"corrected", store.History{Rating: rated(1600, 10)}, Standard, Experience{}, -2, 1300},
		{"corrected too often", store.History{}, Standard, Experience{}, 9, 1750},
		{"draft known", draft(1600, 1720, 12), Draft, Experience{}, 0, 1720},
		{"draft not known yet", draft(1600, 1720, 2), Draft, Experience{}, 0, 1600},
	} {
		if v := TeamValue(c.h, c.mode, c.exp, c.fix); math.Abs(v-c.want) > .001 {
			t.Errorf("%s: %v, want %v", c.name, v, c.want)
		}
	}
}

// Ten rated players: even sums, within what players notice (the client's own BALANCE, run from its code: 7750 v 7750).
func TestFairSplitsTen(t *testing.T) {
	ps := lobby(1900, 1800, 1700, 1650, 1600, 1500, 1450, 1400, 1300, 1200)
	fair := FairSplits(ps, nil)
	if sum, count := sums(ps, fair[0]); math.Abs(sum[0]-sum[1]) > 100 || count != [2]int{5, 5} || fair[0].Fairness() != FairEven {
		t.Errorf("%v %v %s", sum, count, fair[0].Fairness())
	}
	keys := map[uint16]bool{}
	for _, s := range fair {
		if s.cost > fair[0].cost+splitSlack || keys[s.key(10)] {
			t.Errorf("split %b: lead %v, or offered twice", s.Team1, s.Lead)
		}
		keys[s.key(10)] = true
	}
	if len(fair) < 3 {
		t.Errorf("only %d fair splits", len(fair))
	}
}

// Seven players: the smaller side gets the stronger players (the client's own gives 1900, 1600 and 1450 against
// 1800, 1700, 1650 and 1500: the same average, and one player more).
func TestFairSplitsOdd(t *testing.T) {
	ps := lobby(1900, 1800, 1700, 1650, 1600, 1500, 1450)
	s := FairSplits(ps, nil)[0]
	sum, count := sums(ps, s)
	small := 0
	if count[1] == 3 {
		small = 1
	}
	if count[small] != 3 || count[1-small] != 4 || math.Abs(sum[small]+OpenSeatValue-sum[1-small]) > 100 || sum[small]/3 < sum[1-small]/4+50 {
		t.Errorf("%v %v", sum, count)
	}
}

// A lobby from star to beginner: the two strongest are split, and so are the three beginners, although one star with
// all the beginners would give the same sums.
func TestFairSplitsWide(t *testing.T) {
	ps := lobby(2100, 2050, 1500, 1500, 1500, 1500, 1500, 1050, 1050, 1050)
	s := FairSplits(ps, nil)[0]
	low := s.Team(7) + s.Team(8) + s.Team(9)
	if s.Team(0) == s.Team(1) || low == 0 || low == 3 {
		t.Errorf("stars on %d and %d, %d of 3 beginners on team 1", s.Team(0), s.Team(1), low)
	}
}

// Any lobby: sizes, the bound on moved players, and every press new groups until all were shown.
func TestFairSplitsAny(t *testing.T) {
	r := rand.New(rand.NewSource(1))
	if FairSplits(lobby(1500), nil) != nil || FairSplits(nil, nil) != nil || FairSplits(make([]TeamPlayer, 11), nil) != nil {
		t.Error("a split without two sides")
	}
	for round := 0; round < 300; round++ {
		n := 2 + r.Intn(9)
		ps := make([]TeamPlayer, n)
		for i := range ps {
			ps[i] = TeamPlayer{ID: int64(i), Value: 1500, Team: r.Intn(2)}
			if round%3 != 0 {
				ps[i].Value = 1000 + 1100*r.Float64()
			}
		}
		fair := FairSplits(ps, r.Shuffle)
		seen, last := map[uint16]bool{}, uint16(0)
		for press := range fair {
			s, k, ok := NextSplit(fair, n, seen, last)
			if !ok || seen[k] {
				t.Fatalf("press %d of %d: seen before", press, len(fair))
			}
			seen[k], last = true, k
			moved := 0
			for i, p := range ps {
				if s.Team(i) != p.Team {
					moved++
				}
			}
			if c := bits.OnesCount16(s.Team1); c != n/2 && c != n-n/2 || moved > n/2 {
				t.Fatalf("%d players: %d on team 1, %d moved", n, c, moved)
			}
		}
		if _, k, ok := NextSplit(fair, n, seen, last); !ok || len(fair) > 1 && k == last {
			t.Fatal("the press after the last one changes nothing")
		}
	}
}

func TestFairness(t *testing.T) {
	for lead, want := range map[float64]string{0: FairEven, -24: FairEven, 40: FairClose, 80: FairTeam1, -80: FairTeam0} {
		if got := (Split{Lead: lead}).Fairness(); got != want {
			t.Errorf("%v: %s", lead, got)
		}
	}
}

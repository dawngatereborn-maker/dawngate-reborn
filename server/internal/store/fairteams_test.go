package store

import (
	"testing"
	"time"
)

// A player's answer and a host's corrections are kept, putting the question off never touches an answer, and bad values
// are refused.
func TestFairTeamsStore(t *testing.T) {
	s := New()
	now := time.Unix(1_800_000_000, 0)
	if e, err := s.Experience(7); err != nil || e.Answered() || !e.Asked.IsZero() {
		t.Fatalf("%+v %v", e, err)
	}
	for i := 1; i <= 2; i++ {
		if err := s.PutOffExperience(7, now); err != nil {
			t.Fatal(err)
		}
		if e, _ := s.Experience(7); e.Later != i || e.Answered() || !e.Asked.Equal(now) {
			t.Errorf("put off %d: %+v", i, e)
		}
	}
	for _, bad := range [][2]int{{0, 1}, {5, 1}, {1, 0}, {1, 4}} {
		if s.SetExperience(7, bad[0], bad[1], now) == nil {
			t.Errorf("%v taken", bad)
		}
	}
	if err := s.SetExperience(7, 4, 1, now); err != nil {
		t.Fatal(err)
	}
	if err := s.PutOffExperience(7, now.Add(time.Hour)); err != nil {
		t.Fatal(err)
	}
	if e, _ := s.Experience(7); e.Moba != 4 || e.Dawngate != 1 || e.Later != 2 || !e.Asked.Equal(now) {
		t.Errorf("the answer: %+v", e)
	}
	for _, c := range []struct {
		host, player int64
		steps        int
	}{{1, 7, 2}, {1, 8, -1}, {2, 7, -3}, {1, 7, 3}, {1, 8, 0}} {
		if err := s.SetCorrection(c.host, c.player, c.steps); err != nil {
			t.Fatal(err)
		}
	}
	if s.SetCorrection(1, 9, 4) == nil {
		t.Error("four steps taken")
	}
	if m, err := s.Corrections(1); err != nil || len(m) != 1 || m[7] != 3 {
		t.Errorf("host 1: %v %v", m, err)
	}
	if m, _ := s.Corrections(2); len(m) != 1 || m[7] != -3 {
		t.Errorf("host 2: %v", m)
	}
}

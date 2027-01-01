package rating

import (
	"strings"
	"testing"
	"time"

	"dawngate/server/internal/store"
)

// The older matches get their changes once, and only for the players whose replay ends at the rating they have.
func TestFillChanges(t *testing.T) {
	st := store.New()
	now := time.Date(2026, 11, 2, 12, 0, 0, 0, time.UTC)
	var users, personas [3]int64
	for i, name := range []string{"a", "b", "c"} {
		a, err := st.Create(store.NewAccount{Name: name + "@example.com"}, now)
		if err != nil {
			t.Fatal(err)
		}
		users[i], personas[i] = a.UserID, a.Personas[0].ID
	}
	play := func(kind, rules string, winner, x, y int) int64 {
		t.Helper()
		id, err := st.InsertMatch(store.Match{Kind: kind, Mode: kind, Rules: rules, Winner: winner, Started: now, Ended: now,
			Seats: []store.MatchSeat{{Team: 1, UserID: users[x], PersonaID: personas[x]}, {Seat: 5, Team: 2, UserID: users[y], PersonaID: personas[y]}}})
		if err != nil {
			t.Fatal(err)
		}
		return id
	}
	ids := []int64{play("pvp", "", 1, 0, 1), play("practice", "", 1, 0, 1), play("custom", `{"pick":"draft"}`, 2, 0, 1),
		play("pvp", "", 1, 0, 2), play("pvp", "", 2, 0, 1)}
	if _, err := Seed(st, now); err != nil {
		t.Fatal(err)
	}
	if _, err := SeedModes(st, now); err != nil {
		t.Fatal(err)
	}
	// c's rating was set by hand since: the replay doesn't end there
	if _, err := st.UpdateGroup([]int64{users[2]}, func(as []*store.Account) { as[0].History.Rating.Value += 40 }); err != nil {
		t.Fatal(err)
	}
	note, err := FillChanges(st, now)
	if err != nil || !strings.HasPrefix(note, "4 rated matches replayed, 4 of 5 ratings came out the same") {
		t.Fatalf("%q %v", note, err)
	}
	got, err := st.MatchRatings(ids)
	if err != nil || len(got) != 7 {
		t.Fatalf("%d changes, want 7 (3 standard and a draft for a, 2 and a draft for b): %+v %v", len(got), got, err)
	}
	// together they make the rating players see
	a, _ := st.Account(users[0])
	sum := int64(1500)
	for _, i := range []int{0, 3, 4} {
		sum += got[[2]int64{ids[i], personas[0]}].Change()
	}
	if want := int64(a.History.Rating.Value + .5); sum != want {
		t.Errorf("the changes make %d, the rating is %d", sum, want)
	}
	if d := got[[2]int64{ids[2], personas[0]}]; d.Mode != Draft || d.Change() >= 0 {
		t.Errorf("the draft match: %+v", d)
	}
	if again, err := FillChanges(st, now); err != nil || !strings.HasPrefix(again, "filled in before (4 rated") {
		t.Errorf("a second time: %q %v", again, err)
	}
	// a deleted account takes its changes with it
	if err := st.DeleteAccount(users[1]); err != nil {
		t.Fatal(err)
	}
	if got, _ := st.MatchRatings(ids); len(got) != 4 {
		t.Errorf("after the deletion: %+v", got)
	}
}

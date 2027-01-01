package rating

import (
	"fmt"
	"math"
	"time"

	"dawngate/server/internal/store"
)

// ChangesKey marks the older matches' rating changes as filled in (FillChanges).
const ChangesKey = "rating_changes"

// Changes are a rated match's changes as the store keeps them, match is the stored match's id.
func Changes(match int64, mode string, cs []Change) []store.MatchRating {
	out := make([]store.MatchRating, len(cs))
	for i, c := range cs {
		out[i] = store.MatchRating{Match: match, Persona: c.PersonaID, Mode: mode, Before: c.Before.Value, After: c.After.Value}
	}
	return out
}

// FillChanges gives the matches from before the changes were stored theirs, once: every stored match replayed as a live
// game rates it. Only a replay that ends at an account's own rating and games is sure to have gone the same way, so an
// account whose replay ends elsewhere (an opponent deleted since, a rating set by hand) gets none for its older
// matches. It returns the report for the log.
func FillChanges(st *store.Store, now time.Time) (string, error) {
	if v, _, found, err := st.Setting(ChangesKey); err != nil || found {
		return "filled in before (" + v + ")", err
	}
	type who struct {
		user int64
		mode string
	}
	cur, by, matches := map[who]store.Rating{}, map[who][]store.MatchRating{}, 0
	for after := int64(0); ; {
		ms, err := st.MatchesAfter(after, seedPage)
		if err != nil {
			return "", err
		}
		for _, m := range ms {
			after = m.ID
			v, changes := Rate(m, func(id int64, mode string) store.Rating { return cur[who{id, mode}] })
			if v.Rated {
				matches++
			}
			for i, r := range Changes(m.ID, v.Mode, changes) {
				w, c := who{changes[i].UserID, v.Mode}, changes[i]
				c.After.Games = cur[w].Games + 1
				cur[w] = c.After
				by[w] = append(by[w], r)
			}
		}
		if len(ms) < seedPage {
			break
		}
	}
	var all []store.MatchRating
	kept := 0
	for w, rs := range by {
		a, ok := st.Account(w.user)
		if !ok {
			continue
		}
		if r := a.History.RatingIn(w.mode); r.Games == cur[w].Games && math.Abs(r.Value-cur[w].Value) < 0.01 {
			all = append(all, rs...)
			kept++
		}
	}
	note := fmt.Sprintf("%d rated matches replayed, %d of %d ratings came out the same and have their older changes, at %s",
		matches, kept, len(by), now.UTC().Format(time.RFC3339))
	return note, st.SaveMatchRatings(all, ChangesKey, note, now)
}

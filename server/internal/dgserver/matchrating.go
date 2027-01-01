package dgserver

import "dawngate/server/internal/store"

// matchRatings answers what a rated match did to a player's rating, for the pages. Nil (without the rank badges and
// their choice): no page shows it.
type matchRatings struct {
	st interface {
		MatchRatings(ids []int64) (map[[2]int64]store.MatchRating, error)
		PersonaByID(id int64) (store.Account, store.Persona, bool)
	}
	shown func(acct store.Account, mode string) (int64, bool) // blaze.Server.ShownRatingIn
	logf  func(who, format string, a ...any)
}

// of reads the matches' changes: change(match, persona) is nil for a match that wasn't rated, for one from before the
// changes were kept, and for a player whose rating in that game type nobody is to see.
func (r *matchRatings) of(ids []int64) (change func(match, persona int64) *int64) {
	if r == nil {
		return func(int64, int64) *int64 { return nil }
	}
	all, err := r.st.MatchRatings(ids)
	if err != nil {
		r.logf("http", "rating changes: %v", err)
	}
	type who struct {
		persona int64
		mode    string
	}
	seen := map[who]bool{}
	return func(match, persona int64) *int64 {
		m, ok := all[[2]int64{match, persona}]
		if !ok {
			return nil
		}
		w := who{persona, m.Mode}
		shown, known := seen[w]
		if !known {
			if acct, _, ok := r.st.PersonaByID(persona); ok {
				_, shown = r.shown(acct, m.Mode)
			}
			seen[w] = shown
		}
		if !shown {
			return nil
		}
		v := m.Change()
		return &v
	}
}

package store

import (
	"database/sql"
	"encoding/json"
	"math"
	"time"
)

// MatchRating is what a rated match did to one player's rating in the match's game type (RatingModes).
type MatchRating struct {
	Match, Persona int64
	Mode           string
	Before, After  float64
}

// Change is the difference of the two ratings as players see them, each rounded: the changes add up to the rating.
func (r MatchRating) Change() int64 { return int64(math.Round(r.After)) - int64(math.Round(r.Before)) }

// SaveMatchRatings stores the changes and, with a key, the server setting key as value, in one transaction. A change
// that is stored already stays as it is.
func (s *Store) SaveMatchRatings(rs []MatchRating, key, value string, now time.Time) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	tx, err := s.db.Begin()
	if err != nil {
		return err
	}
	defer tx.Rollback()
	for _, r := range rs {
		if _, err := tx.Exec(`INSERT OR IGNORE INTO match_ratings (match_id, persona_id, mode, rating_before, rating_after)
			VALUES (?, ?, ?, ?, ?)`, r.Match, r.Persona, r.Mode, r.Before, r.After); err != nil {
			return err
		}
	}
	if key != "" {
		if _, err := tx.Exec(`INSERT INTO server_settings (key, value, changed) VALUES (?, ?, ?)
			ON CONFLICT (key) DO UPDATE SET value = excluded.value, changed = excluded.changed`, key, value,
			now.UTC().Format(timeFormat)); err != nil {
			return err
		}
	}
	return tx.Commit()
}

// MatchRatings are the stored changes of these matches, by match and persona.
func (s *Store) MatchRatings(ids []int64) (map[[2]int64]MatchRating, error) {
	out := map[[2]int64]MatchRating{}
	if len(ids) == 0 {
		return out, nil
	}
	list, err := json.Marshal(ids)
	if err != nil {
		return nil, err
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	err = each(s.db, func(r *sql.Rows) error {
		var m MatchRating
		if err := r.Scan(&m.Match, &m.Persona, &m.Mode, &m.Before, &m.After); err != nil {
			return err
		}
		out[[2]int64{m.Match, m.Persona}] = m
		return nil
	}, `SELECT match_id, persona_id, mode, rating_before, rating_after FROM match_ratings
		WHERE match_id IN (SELECT value FROM json_each(?))`, string(list))
	return out, err
}

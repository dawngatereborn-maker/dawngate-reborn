package store

import (
	"database/sql"
	"encoding/json"
	"fmt"
	"strings"
)

// This file holds what the Profile page (dgserver's profile.go) reads beside matches.go. Reads only: no table of its own.

// MatchesByID returns the matches with these ids (at most MaxMatchPage of them), newest first, with every seat and
// each seat's sources, inventory and purchases; Timeline is left out. An id without a match is skipped.
func (s *Store) MatchesByID(ids []int64) ([]Match, error) {
	if len(ids) == 0 {
		return nil, nil
	}
	if len(ids) > MaxMatchPage {
		return nil, fmt.Errorf("store: %d matches asked for, at most %d", len(ids), MaxMatchPage)
	}
	args := make([]any, len(ids))
	for i, id := range ids {
		args[i] = id
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	var out []Match
	err := each(s.db, func(r *sql.Rows) error {
		var m Match
		if err := scanMatch(r, &m); err != nil {
			return err
		}
		out = append(out, m)
		return nil
	}, `SELECT `+matchColumns+` FROM matches WHERE id IN (?`+strings.Repeat(`, ?`, len(ids)-1)+`) ORDER BY id DESC`, args...)
	if err != nil {
		return nil, err
	}
	return out, s.loadSeats(out, true)
}

// NewestMatch is the id of the newest match the persona has a seat in, 0 without one.
func (s *Store) NewestMatch(personaID int64) (int64, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	var id sql.NullInt64
	err := s.db.QueryRow(`SELECT MAX(match_id) FROM match_seats WHERE persona_id = ?`, personaID).Scan(&id)
	return id.Int64, err
}

// Inventories are the persona's final inventories by match id (11 item asset ids by slot). A match without one, or
// with one that doesn't decode, is left out.
func (s *Store) Inventories(personaID int64) (map[int64][]int64, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	out := map[int64][]int64{}
	err := each(s.db, func(r *sql.Rows) error {
		var id int64
		var text string
		if err := r.Scan(&id, &text); err != nil {
			return err
		}
		var inv []int64
		if json.Unmarshal([]byte(text), &inv) == nil {
			out[id] = inv
		}
		return nil
	}, `SELECT match_id, inventory FROM match_seats WHERE persona_id = ? AND inventory <> ''`, personaID)
	return out, err
}

// SeatInventories are the players' final inventories (11 item asset ids by slot) in the matches after one id up to
// another, by match id and persona id. A seat without one, or with one that doesn't decode, is left out.
func (s *Store) SeatInventories(after, upto int64) (map[[2]int64][]int64, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	out := map[[2]int64][]int64{}
	err := each(s.db, func(r *sql.Rows) error {
		var match, persona int64
		var text string
		if err := r.Scan(&match, &persona, &text); err != nil {
			return err
		}
		var inv []int64
		if json.Unmarshal([]byte(text), &inv) == nil {
			out[[2]int64{match, persona}] = inv
		}
		return nil
	}, `SELECT match_id, persona_id, inventory FROM match_seats
		WHERE match_id > ? AND match_id <= ? AND persona_id IS NOT NULL AND inventory <> ''`, after, upto)
	return out, err
}

// Companion is another player's seat in one of a persona's matches: Same is whether they were on the same team.
type Companion struct {
	MatchID   int64
	PersonaID int64
	Name      string // as it is now
	Same      bool
	Noun      uint32 // the shaper
}

// Companions are the other humans in the persona's matches. A persona that no longer exists is left out.
func (s *Store) Companions(personaID int64) ([]Companion, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	var out []Companion
	err := each(s.db, func(r *sql.Rows) error {
		var c Companion
		if err := r.Scan(&c.MatchID, &c.PersonaID, &c.Name, &c.Same, &c.Noun); err != nil {
			return err
		}
		if c.Name != "" && c.Name != DeletedName {
			out = append(out, c)
		}
		return nil
	}, `SELECT o.match_id, o.persona_id, p.name, o.team = me.team, o.noun FROM match_seats me
		JOIN match_seats o ON o.match_id = me.match_id AND o.persona_id <> me.persona_id
		JOIN personas p ON p.persona_id = o.persona_id
		WHERE me.persona_id = ? ORDER BY o.match_id, o.seat`, personaID)
	return out, err
}

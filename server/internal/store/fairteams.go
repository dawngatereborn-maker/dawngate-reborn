package store

import (
	"database/sql"
	"errors"
	"time"
)

// PlayerExperience is what a player said about their own experience for fair teams in custom lobbies (BALANCE2;
// rating.Experience has the values' meaning). Moba 0: no answer; Later is how often they put the question off, Asked
// when they last did.
type PlayerExperience struct {
	Moba, Dawngate int
	Later          int
	Asked          time.Time
}

// Answered reports whether the player has answered.
func (e PlayerExperience) Answered() bool { return e.Moba > 0 && e.Dawngate > 0 }

// Experience is persona's answer; the zero value without one.
func (s *Store) Experience(persona int64) (PlayerExperience, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	var e PlayerExperience
	var asked int64
	err := s.db.QueryRow(`SELECT moba, dawngate, later, asked FROM player_experience WHERE persona = ?`, persona).
		Scan(&e.Moba, &e.Dawngate, &e.Later, &asked)
	if errors.Is(err, sql.ErrNoRows) {
		return PlayerExperience{}, nil
	}
	if asked > 0 {
		e.Asked = time.Unix(asked, 0)
	}
	return e, err
}

// SetExperience keeps persona's answer (in place of an earlier one).
func (s *Store) SetExperience(persona int64, moba, dawngate int, now time.Time) error {
	if moba < 1 || moba > 4 || dawngate < 1 || dawngate > 3 {
		return errors.New("store: bad experience")
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	_, err := s.db.Exec(`INSERT INTO player_experience (persona, moba, dawngate, asked) VALUES (?, ?, ?, ?)
		ON CONFLICT (persona) DO UPDATE SET moba = excluded.moba, dawngate = excluded.dawngate, asked = excluded.asked`,
		persona, moba, dawngate, now.Unix())
	return err
}

// PutOffExperience notes that persona wants to be asked later. An answer stays.
func (s *Store) PutOffExperience(persona int64, now time.Time) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	_, err := s.db.Exec(`INSERT INTO player_experience (persona, later, asked) VALUES (?, 1, ?)
		ON CONFLICT (persona) DO UPDATE SET later = later + 1, asked = excluded.asked WHERE moba = 0`, persona, now.Unix())
	return err
}

// Corrections are host's corrections by player, in steps; players without one are left out.
func (s *Store) Corrections(host int64) (map[int64]int, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	out := map[int64]int{}
	err := each(s.db, func(r *sql.Rows) error {
		var p int64
		var n int
		if err := r.Scan(&p, &n); err != nil {
			return err
		}
		out[p] = n
		return nil
	}, `SELECT player, steps FROM host_corrections WHERE host = ?`, host)
	return out, err
}

// SetCorrection sets host's correction of player in steps (-3 to 3; 0 takes it back).
func (s *Store) SetCorrection(host, player int64, steps int) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	if steps == 0 {
		_, err := s.db.Exec(`DELETE FROM host_corrections WHERE host = ? AND player = ?`, host, player)
		return err
	}
	_, err := s.db.Exec(`INSERT INTO host_corrections (host, player, steps) VALUES (?, ?, ?)
		ON CONFLICT (host, player) DO UPDATE SET steps = excluded.steps`, host, player, steps)
	return err
}

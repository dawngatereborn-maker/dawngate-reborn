package blaze

import (
	"encoding/json"
	"errors"
	"fmt"
	"math/rand"
	"slices"
	"time"

	"dawngate/server/internal/rating"
	"dawngate/server/internal/store"
	"dawngate/server/internal/uichannel"
)

// Fair teams at a press of the lobby's balance button (BALANCE2; the rule: rating/teams.go). The host's class asks with
// lobby.balance instead of the client's own BALANCE (0x006A1DC0), and moves the players itself with the lobby's
// SwapTeamSlots native once lobby.balanced names the teams: the rosters stay the host client's, so everything after it
// (TeamRostersKey, swapPlayersTeam, the ready marks) goes as after a drag. A class without this call keeps the
// client's own button.
//
// What the matches don't know yet comes from the players and the host: a player on a team without enough rated games is
// asked once about their experience (lobby.state's ask, for them alone; lobby.experience answers it), and the host's
// lobby.correct makes a player count for more or less, for that host's lobbies only (lobby.state's fix, in the host's
// copy alone). Neither is ever sent to anyone else. Server.FairTeams (dgserver --fair-teams) switches all of it; the
// class asks for nothing without lobby.state's fair.
//
// Only the host hears the answer, and it has a word for how even the teams are, never a number: a player may not show
// their rating. With fewer than fairMinSide players on a side there is no word either, since it would be about a person.
const (
	CallLobbyBalance   = "lobby.balance"
	EventLobbyBalanced = "lobby.balanced"
	// {"moba":1-4,"dawngate":1-3} (rating.Experience), or {"later":true}
	CallLobbyExperience = "lobby.experience"
	// {"name":"x","step":1} or -1: the host's correction of a player in their lobby, one step
	CallLobbyCorrect = "lobby.correct"

	balanceGap  = 500 * time.Millisecond
	fairMinSide = 3

	// a question put off comes again in a lobby after askAgain, and never after askTimes
	askAgain = 20 * time.Hour
	askTimes = 3
)

// LobbyBalanced is EventLobbyBalanced's data: the players' names of team 0 and team 1 (spectators stay where they are),
// the word (rating.Fair...), whether another press has other teams as fair.
type LobbyBalanced struct {
	Teams [2][]string `json:"teams"`
	Fair  string      `json:"fair,omitempty"`
	More  bool        `json:"more"`
}

// lobbyBalance is a lobby's balance presses (hg.mu): the groups offered so far for these players.
type lobbyBalance struct {
	at   time.Time
	ids  []int64
	seen map[uint16]bool
	last uint16
}

// balanceLobby is the host's lobby.balance.
func (s *Server) balanceLobby(user int64) error {
	if !s.FairTeams {
		return errFairTeamsOff
	}
	hg := s.lobbyOf(user)
	if hg == nil {
		return errors.New("no lobby")
	}
	hg.mu.Lock()
	b := &hg.custom.balance
	why := ""
	switch {
	case !hg.isAdminLocked(user):
		why = "not the game's admin"
	case hg.rulesLockedLocked() != "":
		why = "the teams are locked: " + hg.rulesLockedLocked()
	case s.balanceGap > 0 && time.Since(b.at) < s.balanceGap:
		why = fmt.Sprintf("a press within %v of the last", s.balanceGap)
	}
	if why != "" {
		hg.mu.Unlock()
		return errors.New(why)
	}
	b.at = time.Now()
	mode, gid := hg.tilesModeLocked(), hg.game.ID
	var ps []rating.TeamPlayer
	names := map[int64]string{}
	for _, hp := range hg.players {
		if !hp.removed && (hp.p.Team == 0 || hp.p.Team == 1) {
			ps = append(ps, rating.TeamPlayer{ID: hp.p.ID, Team: int(hp.p.Team)})
			names[hp.p.ID] = hp.p.Name
		}
	}
	hg.mu.Unlock()

	// by id, so the same players are the same lobby whatever order they joined in
	slices.SortFunc(ps, func(x, y rating.TeamPlayer) int { return int(min(max(x.ID-y.ID, -1), 1)) })
	ids := make([]int64, len(ps))
	fixes := s.corrections(user)
	for i := range ps {
		ids[i] = ps[i].ID
		var h store.History
		var exp rating.Experience
		if s.Store != nil {
			if acct, _, ok := s.Store.PersonaByID(ps[i].ID); ok {
				h = acct.History
			}
			if e, err := s.Store.Experience(ps[i].ID); err != nil {
				s.Log.Logf("blaze", "   game %d: %d's experience: %v", gid, ps[i].ID, err)
			} else {
				exp = rating.Experience{Moba: e.Moba, Dawngate: e.Dawngate}
			}
		}
		ps[i].Value = rating.TeamValue(h, mode, exp, fixes[ps[i].ID])
	}
	fair := rating.FairSplits(ps, rand.Shuffle)
	if len(fair) == 0 {
		return errors.New("fewer than two players on the teams")
	}

	hg.mu.Lock()
	if !slices.Equal(b.ids, ids) || b.seen == nil {
		b.ids, b.seen, b.last = ids, map[uint16]bool{}, 0
	}
	split, key, _ := rating.NextSplit(fair, len(ps), b.seen, b.last)
	if b.seen[key] { // every one was offered: the next round starts
		b.seen = map[uint16]bool{}
	}
	b.seen[key], b.last = true, key
	presses := len(b.seen)
	hg.mu.Unlock()

	out := LobbyBalanced{Teams: [2][]string{{}, {}}, More: len(fair) > 1}
	moved := 0
	for i, p := range ps {
		t := split.Team(i)
		out.Teams[t] = append(out.Teams[t], names[p.ID])
		if t != p.Team {
			moved++
		}
	}
	from := fairMinSide
	if s.FairWordFrom > 0 {
		from = s.FairWordFrom
	}
	if min(len(out.Teams[0]), len(out.Teams[1])) >= from {
		out.Fair = split.Fairness()
	}
	s.Log.Logf("blaze", "   game %d: balance by admin %d: %d v %d, %d to move, %s (%d of %d fair splits offered)",
		gid, user, len(out.Teams[0]), len(out.Teams[1]), moved, split.Fairness(), presses, len(fair))
	if s.UI != nil {
		s.UI.Send(user, EventLobbyBalanced, out)
	}
	return nil
}

var errFairTeamsOff = errors.New("fair teams are off")

// corrections are host's corrections by player (none when they can't be read).
func (s *Server) corrections(host int64) map[int64]int {
	if s.Store == nil {
		return nil
	}
	m, err := s.Store.Corrections(host)
	if err != nil {
		s.Log.Logf("blaze", "   %d's corrections: %v", host, err)
	}
	return m
}

// askExperience reports whether id's lobby should ask about their experience now: too few rated games for the rating to
// know them, no answer yet, and not put off lately or too often.
func (s *Server) askExperience(id int64, mode string, now time.Time) bool {
	if !s.FairTeams || s.Store == nil {
		return false
	}
	acct, _, ok := s.Store.PersonaByID(id)
	if !ok || acct.History.Rating.Games >= rating.NewcomerGames || acct.History.RatingIn(mode).Games >= rating.NewcomerGames {
		return false
	}
	e, err := s.Store.Experience(id)
	return err == nil && !e.Answered() && e.Later < askTimes && now.Sub(e.Asked) >= askAgain
}

// askNow is askExperience for a player on a team, read once per lobby (nil: a spectator, who isn't asked).
func (hg *hostedGame) askNow(hp *hostedPlayer, mode string) bool {
	if hp == nil {
		return false
	}
	hg.mu.Lock()
	ask, read := hp.ask, hp.askRead
	hg.mu.Unlock()
	if !read {
		ask = hg.s.askExperience(hp.p.ID, mode, time.Now())
		hg.mu.Lock()
		if hp.askRead { // answered meanwhile
			ask = hp.ask
		}
		hp.ask, hp.askRead = ask, true
		hg.mu.Unlock()
	}
	return ask
}

// setExperience is a player's lobby.experience: their answer, or "ask me later". A second answer is refused: it would
// be a way to pick one's team.
func (s *Server) setExperience(user int64, args json.RawMessage) error {
	if !s.FairTeams || s.Store == nil {
		return errFairTeamsOff
	}
	var a struct {
		Moba     int  `json:"moba"`
		Dawngate int  `json:"dawngate"`
		Later    bool `json:"later"`
	}
	if err := json.Unmarshal(args, &a); err != nil {
		return errors.New("bad arguments")
	}
	hg := s.lobbyOf(user)
	if hg == nil {
		return errors.New("no lobby")
	}
	e, err := s.Store.Experience(user)
	switch {
	case err != nil:
		return err
	case e.Answered():
		return errors.New("answered already")
	case a.Later:
		err = s.Store.PutOffExperience(user, time.Now())
	default:
		err = s.Store.SetExperience(user, a.Moba, a.Dawngate, time.Now())
	}
	if err != nil {
		return err
	}
	hg.mu.Lock()
	hg.custom.balance.seen = nil // the player may count for something else now
	if hp := hg.playerLocked(user); hp != nil {
		hp.askRead, hp.ask = true, false
	}
	hg.mu.Unlock()
	hg.sendLobbyState(user)
	return nil
}

// correctPlayer is the host's lobby.correct: a player of their lobby counts one step more or less, kept for this host.
func (s *Server) correctPlayer(user int64, args json.RawMessage) error {
	if !s.FairTeams || s.Store == nil {
		return errFairTeamsOff
	}
	var a struct {
		Name string `json:"name"`
		Step int    `json:"step"`
	}
	if err := json.Unmarshal(args, &a); err != nil || a.Step != 1 && a.Step != -1 {
		return errors.New("bad arguments")
	}
	hg := s.lobbyOf(user)
	if hg == nil {
		return errors.New("no lobby")
	}
	var player int64
	hg.mu.Lock()
	admin := hg.isAdminLocked(user)
	for _, hp := range hg.players {
		if !hp.removed && hp.p.Name == a.Name {
			player = hp.p.ID
		}
	}
	hg.mu.Unlock()
	if !admin || player == 0 {
		return errors.New("not the game's admin, or no such player in it")
	}
	was := s.corrections(user)[player]
	now := max(-rating.MaxCorrection, min(was+a.Step, rating.MaxCorrection))
	if now != was {
		if err := s.Store.SetCorrection(user, player, now); err != nil {
			return err
		}
		hg.mu.Lock()
		hg.custom.balance.seen = nil
		hg.mu.Unlock()
	}
	hg.sendLobbyState(user)
	return nil
}

// attachBalanceCall serves the fair teams' calls on the UI channel.
func (s *Server) attachBalanceCall(ui *uichannel.Server) {
	s.balanceGap = balanceGap
	ui.Handle(CallLobbyBalance, func(user int64, _ json.RawMessage) error { return s.balanceLobby(user) })
	ui.Handle(CallLobbyExperience, s.setExperience)
	ui.Handle(CallLobbyCorrect, s.correctPlayer)
}

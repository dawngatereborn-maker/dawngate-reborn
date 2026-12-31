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
// Only the host hears the answer, and it has a word for how even the teams are, never a number: a player may not show
// their rating. With fewer than fairMinSide players on a side there is no word either, since it would be about a person.
const (
	CallLobbyBalance   = "lobby.balance"
	EventLobbyBalanced = "lobby.balanced"

	balanceGap  = 500 * time.Millisecond
	fairMinSide = 3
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
	for i := range ps {
		ids[i] = ps[i].ID
		var h store.History
		if s.Store != nil {
			if acct, _, ok := s.Store.PersonaByID(ps[i].ID); ok {
				h = acct.History
			}
		}
		// the player's answer and the host's correction come with the lobby's class: no answer yet
		ps[i].Value = rating.TeamValue(h, mode, rating.Experience{}, 0)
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
	if min(len(out.Teams[0]), len(out.Teams[1])) >= fairMinSide {
		out.Fair = split.Fairness()
	}
	s.Log.Logf("blaze", "   game %d: balance by admin %d: %d v %d, %d to move, %s (%d of %d fair splits offered)",
		gid, user, len(out.Teams[0]), len(out.Teams[1]), moved, split.Fairness(), presses, len(fair))
	if s.UI != nil {
		s.UI.Send(user, EventLobbyBalanced, out)
	}
	return nil
}

// attachBalanceCall serves lobby.balance on the UI channel.
func (s *Server) attachBalanceCall(ui *uichannel.Server) {
	s.balanceGap = balanceGap
	ui.Handle(CallLobbyBalance, func(user int64, _ json.RawMessage) error { return s.balanceLobby(user) })
}

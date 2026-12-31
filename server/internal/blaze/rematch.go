package blaze

import (
	"fmt"
	"slices"
	"sync"
	"time"

	"dawngate/server/internal/rules"
)

// Rematch (REMATCH, dgserver --rematch, off by default): the players of a finished custom game find each other again. The
// lobby itself can't be kept: a match host lives for one match, its end sends every client to the main menu, and a lobby
// has no other admin than its creator (customgames.go). A client also takes no join it didn't ask for; the way in is its
// own YES to an invite (joincodes.go). So:
//
//   - finishGame of a custom game keeps its players for RematchKeep: who they are, the side they were on (or that they
//     watched), the match's rules and Rated/Unrated. Whoever left before the end isn't one of them; bots never are.
//   - The old admin is told once that a new custom game brings everyone back; RematchOthersAfter later the others are,
//     so anybody can open it.
//   - The first of them who creates a custom game is the rematch's admin. The server sends each of the others the game's
//     own invite in the admin's name, once that player is back in the main menu. A game with a password invites nobody
//     (the old admin's also ends the reminders).
//   - YES takes the player to the side of its old teammates (they stay together even if the admin's new side is the other
//     one: every side is then swapped), a spectator to the spectators.
//   - For RematchHeadStart the lobby isn't in the browser and takes only these players and whom its members invite.
//
// Unproven with the real client, so each has its own setting (RematchSettings): when a client that comes from the
// post-game shows an invite (MenuDelay; an answer "I", "not taken", is tried again), and whether a client that asked for a
// team seat (TIDX 0xFFFF, all an invite's YES can ask for) accepts a spectator's (Spectators; off = a notice instead).

// The rematch's times [our choices].
const (
	RematchKeep        = 10 * time.Minute // from finishGame: how long its players may still find each other
	RematchHeadStart   = 30 * time.Second // the lobby is theirs alone
	RematchOthersAfter = time.Minute      // from the old admin's reminder to the others'
	// RematchHostWait: the others are told by then although the old admin wasn't (still in the post-game, or offline). It
	// is longer than the host's post-game cap (105 s, gms/host/control.cpp).
	RematchHostWait = 3 * time.Minute
	// RematchPresenceWait: how long the client's own presence ("in a game", "post-game") holds an invite back once the
	// server knows the player in no game: the presence is a hint, not a promise.
	RematchPresenceWait = 20 * time.Second
	RematchRetryAfter   = 5 * time.Second // after an answer "I"
	RematchTries        = 4               // invites per player and lobby
	rematchNoticeKept   = 120             // seconds a client keeps a reminder's record
	rematchTickEvery    = time.Second
)

// The reminders' texts: one chat line and the main menu's notification (notice.go).
const (
	RematchHostText  = "Good game! Open a new custom game and everyone from this match is invited."
	RematchOtherText = "Up for another match? Open a new custom game and everyone from this match is invited."
)

// RematchSpectateText tells an old spectator about the lobby when Spectators is off.
func RematchSpectateText(admin string) string {
	const tail = " opened a rematch. You can spectate it from the custom games list."
	if text, err := NoticeText(admin + tail); err == nil && admin != "" {
		return text
	}
	return "A player" + tail
}

// RematchSettings are the operator's.
type RematchSettings struct {
	On bool
	// MenuDelay is how long a player must be out of every game before its invite or reminder goes out.
	MenuDelay time.Duration
	// Spectators seats an old spectator who says YES among the spectators; off: it gets a notice instead of an invite.
	Spectators bool
}

// DefaultRematch is the settings without flags: off.
func DefaultRematch() RematchSettings {
	return RematchSettings{MenuDelay: 3 * time.Second, Spectators: true}
}

// String is the settings for the server's log.
func (c RematchSettings) String() string {
	if !c.On {
		return "off"
	}
	spec := "spectators come back as spectators"
	if !c.Spectators {
		spec = "spectators get a notice"
	}
	return fmt.Sprintf("on (invites %s after a player is back in the menu, for %s after a match; %s)", c.MenuDelay, RematchKeep, spec)
}

// rematches are the finished matches whose players may still come together. Its mutex is taken inside a hostedGame's, never
// the other way round.
type rematches struct {
	mu     sync.Mutex
	groups []*rematchGroup
}

// rematchGroup is one finished custom game's players (guarded by rematches.mu; the fields up to unrated never change).
type rematchGroup struct {
	from     int64 // the finished game
	finished time.Time
	host     int64 // its admin
	order    []int64
	rules    rules.Combination
	level    string
	unrated  bool

	seats map[int64]int64 // player -> its team index in the match; a player of a later match is taken out
	told  map[int64]bool  // got a reminder
	// hostToldAt is when the old admin got its reminder
	hostToldAt time.Time
	outSince   map[int64]time.Time // since when the server knows the player in no game
	over       bool                // nothing more to do: a rematch started, or the old admin made a private game

	// the rematch's lobby: 0 = none yet
	game    int64
	made    bool // it is among the hosted games (or was)
	creator int64
	flip    bool // the creator is on the other side now: every side is swapped
	invites map[int64]*rematchInvite
}

type rematchInvite struct {
	number   int64
	tries    int
	next     time.Time // an "I" came: not before then
	done     bool      // nothing more to send
	answered bool
	unseen   bool // its client turned down the last try too ("I")
}

// rematchFinished keeps hg's players (Finish).
func (s *Server) rematchFinished(hg *hostedGame) {
	if !s.Rematch.On {
		return
	}
	hg.mu.Lock()
	if hg.custom == nil || !hg.custom.browsable || len(hg.custom.admins) == 0 {
		hg.mu.Unlock()
		return
	}
	g := &rematchGroup{from: hg.game.ID, finished: s.Now(), host: hg.custom.admins[0], rules: hg.custom.rules,
		level: s.gameLevel(hg.game), unrated: hg.custom.unrated, seats: map[int64]int64{}, told: map[int64]bool{},
		outSince: map[int64]time.Time{}, invites: map[int64]*rematchInvite{}}
	for _, hp := range hg.players {
		if !hp.removed {
			g.seats[hp.p.ID] = hp.p.Team
			g.order = append(g.order, hp.p.ID)
		}
	}
	hg.mu.Unlock()
	if len(g.order) < 2 {
		return
	}
	m := &s.rematch
	m.mu.Lock()
	for _, old := range m.groups { // a player's last match counts
		for _, id := range g.order {
			delete(old.seats, id)
		}
	}
	m.groups = append(m.groups, g)
	m.mu.Unlock()
	s.Log.Logf("blaze", "rematch: game %d's %d players may come together again for %s", g.from, len(g.order), RematchKeep)
	s.rematchLater(g)
}

// rematchLater runs the group's ticks (the tests run them themselves: rematchEvery 0).
func (s *Server) rematchLater(g *rematchGroup) {
	if s.rematchEvery <= 0 {
		return
	}
	time.AfterFunc(s.rematchEvery, func() {
		if s.rematchTick(g) {
			s.rematchLater(g)
		}
	})
}

// rematchClaim makes creator's new custom game gid the rematch of its last match: nil when it has none, somebody else
// opened it already, or the game is private.
func (s *Server) rematchClaim(creator, team, gid int64, private bool) *rematchGroup {
	if !s.Rematch.On {
		return nil
	}
	m := &s.rematch
	m.mu.Lock()
	defer m.mu.Unlock()
	for _, g := range m.groups {
		seat, in := g.seats[creator]
		if !in || g.over || g.game != 0 || s.Now().Sub(g.finished) >= RematchKeep {
			continue
		}
		if private {
			g.over = g.over || creator == g.host
			s.Log.Logf("blaze", "rematch: game %d is private, so nobody of game %d is invited", gid, g.from)
			return nil
		}
		g.game, g.creator, g.made = gid, creator, false
		g.flip = seat != SpectatorTeam && seat != team
		g.invites = map[int64]*rematchInvite{}
		s.Log.Logf("blaze", "rematch: game %d by %d is the rematch of game %d (sides swapped %v)", gid, creator, g.from, g.flip)
		return g
	}
	return nil
}

// rematchMade says whether the claimed game came up; if not, the group is free again.
func (s *Server) rematchMade(g *rematchGroup, ok bool) {
	if g == nil {
		return
	}
	s.rematch.mu.Lock()
	defer s.rematch.mu.Unlock()
	if ok {
		g.made = true
	} else {
		g.game = 0
	}
}

// rematchRules gives a rematch's lobby the last match's rules when the lobby's checks take them in ctx, and its
// Rated/Unrated. Another map's own suggestion wins over them.
func (s *Server) rematchRules(g *rematchGroup, lobby *customLobby, gid int64, level string, ctx rules.Context) {
	lobby.unrated = g.unrated
	if l, ok := FindLevel(level); ok && l.LobbyPreset != "" && level != g.level {
		return
	}
	if fs := rules.Check(g.rules, ctx); len(fs) > 0 {
		s.Log.Logf("blaze", "   game %d: the last match's rules (%s) aren't used: the lobby's checks refuse them (%s)", gid,
			rules.Describe(g.rules), rules.DescribeFindings(fs))
		return
	}
	lobby.rules, lobby.rulesFrom = g.rules, "the last match's rules"
}

// rematchSeat is the team index an old player of the rematch gets for a join that names none (TIDX 0xFFFF); ok is false
// for anybody else. A spectator's holds only as the YES to its open invite: later it may want to play.
func (s *Server) rematchSeat(g *rematchGroup, id int64) (team int64, ok bool) {
	s.rematch.mu.Lock()
	defer s.rematch.mu.Unlock()
	team, ok = g.seats[id]
	switch {
	case !ok:
	case team == SpectatorTeam:
		inv := g.invites[id]
		ok = s.Rematch.Spectators && inv != nil && inv.number != 0 && !inv.answered
	case g.flip:
		team = 1 - team
	}
	return team, ok
}

// rematchMember reports whether id was in the match g is about.
func (s *Server) rematchMember(g *rematchGroup, id int64) bool {
	s.rematch.mu.Lock()
	defer s.rematch.mu.Unlock()
	_, ok := g.seats[id]
	return ok
}

// heldLocked reports whether the lobby is still the last match's players' alone (hg.mu held).
func (hg *hostedGame) heldLocked() bool {
	c := hg.custom
	return c != nil && c.rematch != nil && !c.started && hg.s.Now().Before(c.heldUntil)
}

// holdLocked starts the head start once the lobby is ready (hg.mu held); then the browser lists it.
func (hg *hostedGame) holdLocked() {
	if hg.custom == nil || hg.custom.rematch == nil {
		return
	}
	hg.custom.heldUntil = hg.s.Now().Add(RematchHeadStart)
	time.AfterFunc(RematchHeadStart+10*time.Millisecond, func() { hg.s.browserChanged(hg) })
}

// rematchTick does what is due for g and reports whether more may come. Only one tick of a group runs at a time.
func (s *Server) rematchTick(g *rematchGroup) bool {
	m := &s.rematch
	now := s.Now()
	m.mu.Lock()
	if g.over || now.Sub(g.finished) >= RematchKeep {
		m.groups = slices.DeleteFunc(m.groups, func(x *rematchGroup) bool { return x == g })
		m.mu.Unlock()
		return false
	}
	gid, made := g.game, g.made
	m.mu.Unlock()
	for _, id := range g.order { // everybody's time in the menu counts from now, not from when something is due
		s.rematchInMenu(g, id, now)
	}
	if gid == 0 {
		s.rematchRemind(g, now)
		return true
	}
	hg := s.hosted.get(gid)
	if hg == nil && !made {
		return true // being made
	}
	st := rematchLobby{ended: true}
	if hg != nil {
		st = hg.rematchLobby()
	}
	switch {
	case st.started:
		m.mu.Lock()
		g.over = true
		m.mu.Unlock()
	case st.ended: // its admin closed it before the start: somebody may open another
		s.Log.Logf("blaze", "rematch: game %d closed before its start; game %d's players may open another", gid, g.from)
		m.mu.Lock()
		if g.game == gid {
			g.game = 0
		}
		m.mu.Unlock()
	case st.ready:
		s.rematchInvite(g, st, now)
	}
	return true
}

// rematchLobby is the rematch's lobby as a tick sees it.
type rematchLobby struct {
	gid                         int64
	ready, started, ended, held bool
	adminName                   string
	skip                        map[int64]bool // in it, or removed by its admin
}

func (hg *hostedGame) rematchLobby() rematchLobby {
	hg.mu.Lock()
	defer hg.mu.Unlock()
	c := hg.custom
	st := rematchLobby{gid: hg.game.ID, ready: c.ready, started: c.started, ended: hg.ended, held: hg.heldLocked(), skip: map[int64]bool{}}
	for id := range c.kicked {
		st.skip[id] = true
	}
	for _, hp := range hg.players {
		st.skip[hp.p.ID] = true // also who joined and left again
		if len(c.admins) > 0 && hp.p.ID == c.admins[0] {
			st.adminName = hp.p.Name
		}
	}
	return st
}

// rematchInvite sends the invites that are due.
func (s *Server) rematchInvite(g *rematchGroup, st rematchLobby, now time.Time) {
	m := &s.rematch
	for _, id := range g.order {
		m.mu.Lock()
		seat, in := g.seats[id]
		inv := g.invites[id]
		if inv == nil {
			inv = &rematchInvite{}
			g.invites[id] = inv
		}
		if !in || id == g.creator || st.skip[id] {
			inv.done = true
		}
		notice := seat == SpectatorTeam && !s.Rematch.Spectators
		wait := inv.done || inv.tries > 0 && inv.next.IsZero() || now.Before(inv.next) || notice && st.held
		creator := g.creator
		m.mu.Unlock()
		if wait || !s.rematchInMenu(g, id, now) {
			continue
		}
		if s.blockedBy(id, creator) || s.blockedBy(creator, id) {
			m.mu.Lock()
			inv.done = true
			m.mu.Unlock()
			continue
		}
		if notice {
			m.mu.Lock()
			inv.done = true
			m.mu.Unlock()
			s.rematchNotice(id, RematchSpectateText(st.adminName))
			continue
		}
		number := s.joins.invite(id, creator, inviteAnswerType(JoinKindCustomGame), now)
		m.mu.Lock()
		inv.number, inv.next, inv.answered = number, time.Time{}, false
		inv.tries++
		try := inv.tries
		m.mu.Unlock()
		msgID := s.msgs.newID()
		note := MessageNotification(ServerMessage{ID: msgID, Name: st.adminName, Source: creator, Time: now.Unix(),
			Payload: JoinInviteMessage(JoinKindCustomGame, st.gid, st.adminName, number, id)})
		s.Log.Logf("blaze", "rematch: message %d: invite %d to %d for game %d in the name of %d %q (try %d)", msgID, number, id,
			st.gid, creator, st.adminName, try)
		for _, c := range s.connsOf(id) {
			c.Push(s, ComponentMessaging, NotifyMessageID, "NotifyMessage", note)
		}
	}
}

// rematchAnswer follows a player's answer to one of the server's invites (messaging.go): "I" (the client didn't take the
// invite) is tried again, "T" and "F" are the player's word.
func (s *Server) rematchAnswer(id, number int64, answer string) {
	m := &s.rematch
	m.mu.Lock()
	defer m.mu.Unlock()
	for _, g := range m.groups {
		inv := g.invites[id]
		if inv == nil || inv.number != number {
			continue
		}
		inv.answered = true
		if answer == "I" && inv.tries < RematchTries {
			inv.next = s.Now().Add(RematchRetryAfter)
		} else {
			inv.done, inv.unseen = true, answer == "I"
		}
		s.Log.Logf("blaze", "rematch: %d answers %q to invite %d (try %d)", id, answer, number, inv.tries)
		return
	}
}

// rematchInvited is the players the lobby notice (lobbynotice.go) leaves to hg's own invites: everyone of the last match,
// but not those whose client turned down every try unseen.
func (s *Server) rematchInvited(hg *hostedGame) map[int64]bool {
	hg.mu.Lock()
	var g *rematchGroup
	if hg.custom != nil {
		g = hg.custom.rematch
	}
	hg.mu.Unlock()
	if g == nil {
		return nil
	}
	s.rematch.mu.Lock()
	defer s.rematch.mu.Unlock()
	out := map[int64]bool{}
	for id := range g.seats {
		if inv := g.invites[id]; inv == nil || !inv.unseen {
			out[id] = true
		}
	}
	return out
}

// rematchRemind tells the old admin, and later the others, that a new custom game brings everyone back.
func (s *Server) rematchRemind(g *rematchGroup, now time.Time) {
	m := &s.rematch
	m.mu.Lock()
	hostTold := g.told[g.host]
	others := hostTold && now.Sub(g.hostToldAt) >= RematchOthersAfter || now.Sub(g.finished) >= RematchHostWait
	m.mu.Unlock()
	if !others && !s.personaOnline(g.host) {
		others = now.Sub(g.finished) >= RematchOthersAfter
	}
	for _, id := range g.order {
		m.mu.Lock()
		_, in := g.seats[id]
		due := in && !g.told[id] && (id == g.host || others)
		m.mu.Unlock()
		if !due || !s.rematchInMenu(g, id, now) {
			continue
		}
		text := RematchOtherText
		m.mu.Lock()
		g.told[id] = true
		if id == g.host {
			text, g.hostToldAt = RematchHostText, now
		}
		m.mu.Unlock()
		s.rematchNotice(id, text)
	}
}

// rematchInMenu reports whether player id is (as far as the server can tell) back in the main menu, for MenuDelay at least.
func (s *Server) rematchInMenu(g *rematchGroup, id int64, now time.Time) bool {
	free := s.personaOnline(id) && !s.inHostedGame(id)
	if free && s.MM != nil {
		_, queued := s.MM.Find(id)
		free = !queued
	}
	s.rematch.mu.Lock()
	since, known := g.outSince[id]
	switch {
	case !free:
		delete(g.outSince, id)
	case !known:
		since = now
		g.outSince[id] = now
	}
	s.rematch.mu.Unlock()
	if !free || now.Sub(since) < s.Rematch.MenuDelay {
		return false
	}
	s.presence.mu.Lock()
	inGame := s.presence.value[id]>>16&0xFFFF != 0
	s.presence.mu.Unlock()
	return !inGame || now.Sub(since) >= RematchPresenceWait
}

// inHostedGame reports whether persona id is in a hosted game: a match, its post-game, a lobby or a practice game,
// spectators included.
func (s *Server) inHostedGame(id int64) bool {
	s.hosted.mu.Lock()
	games := make([]*hostedGame, 0, len(s.hosted.byID))
	for _, hg := range s.hosted.byID {
		games = append(games, hg)
	}
	s.hosted.mu.Unlock()
	for _, hg := range games {
		hg.mu.Lock()
		hp := hg.playerLocked(id)
		in := !hg.ended && hp != nil && !hp.removed
		hg.mu.Unlock()
		if in {
			return true
		}
	}
	return false
}

// rematchNotice sends one player a notice (notice.go's look: the System chat line and the main menu's notification).
func (s *Server) rematchNotice(id int64, text string) {
	conns := s.connsOf(id)
	sm := &s.sys
	sm.mu.Lock()
	defer sm.mu.Unlock()
	n := NoticeFirstID + sm.notices
	sm.notices++
	msg := SystemMessage(SystemTagBroadcast, []MsgAttr{{BroadcastAttrID, fmt.Sprint(n)}, {BroadcastAttrFlags, fmt.Sprint(NoticeFlags)},
		{BroadcastAttrSeconds, fmt.Sprint(rematchNoticeKept)}, {BroadcastAttrText, text}})
	for _, c := range conns {
		s.pushSystemLocked(c, []ClientMessage{msg})
	}
	s.Log.Logf("blaze", "rematch: notice %d to %d: %q", n, id, text)
}

package blaze

import (
	"fmt"
	"time"
)

// The lobby notice (LOBBYNOTE, dgserver --lobby-notice, off by default): a public custom game that has been open for
// LobbyNoticeDelay is announced once to every logged-in client that isn't in a game or a lobby, as a notice
// (notice.go: the System chat line and the main menu's notification). It names the lobby's admin, never the lobby's
// own free-text name. A private game, a practice group, a started, ended or full lobby isn't announced. A rematch's lobby
// (rematch.go) counts as open only after its head start, and the last match's players, who have its invite, aren't told.

// LobbyNoticeDelay is how long a lobby is open before its notice [our choice]: time to close one opened by mistake.
const LobbyNoticeDelay = 20 * time.Second

// LobbyNoticeGap is the least time between two lobbies' notices, LobbyNoticeAdminGap between two of the same admin's
// [our choices]. A notice within either is dropped, not sent later.
const (
	LobbyNoticeGap      = 2 * time.Minute
	LobbyNoticeAdminGap = 15 * time.Minute
)

// LobbyNoticeText is the notice for a lobby of admin's; a name a notice can't hold (NoticeText) is left out.
func LobbyNoticeText(admin string) string {
	const tail = " opened a custom game. Join it from the custom games list."
	if text, err := NoticeText(admin + tail); err == nil && admin != "" {
		return text
	}
	return "A player" + tail
}

// openForNotice is hg's admin (its name too) while the lobby may be announced.
func (hg *hostedGame) openForNotice() (admin int64, name string, ok bool) {
	hg.mu.Lock()
	defer hg.mu.Unlock()
	return hg.openForNoticeLocked()
}

func (hg *hostedGame) openForNoticeLocked() (admin int64, name string, ok bool) {
	c := hg.custom
	if c == nil || !c.browsable || !c.ready || c.started || hg.heldLocked() || c.draft != nil || hg.ended || len(c.admins) == 0 ||
		attrValue(hg.game.Attrs, AttrPrivateMatch) == "1" {
		return 0, "", false
	}
	admin = c.admins[0]
	seated := int64(0)
	for _, hp := range hg.players {
		if hp.removed {
			continue
		}
		if hp.p.ID == admin {
			name = hp.p.Name
		}
		if hp.p.Team == 0 || hp.p.Team == 1 {
			seated++
		}
	}
	return admin, name, seated < 2*hg.game.TeamCap
}

// lobbyOpened plans hg's notice when the browser first lists it as a public lobby (browserChanged).
func (s *Server) lobbyOpened(hg *hostedGame) {
	if !s.LobbyNotice {
		return
	}
	hg.mu.Lock()
	_, _, ok := hg.openForNoticeLocked()
	plan := ok && !hg.custom.noticePlanned
	if plan {
		hg.custom.noticePlanned = true
	}
	hg.mu.Unlock()
	if plan {
		time.AfterFunc(s.lobbyNoticeDelay, func() { s.sendLobbyNotice(hg) })
	}
}

// sendLobbyNotice sends hg's notice if it is still open and no gap forbids it, and reports how many connections got it.
func (s *Server) sendLobbyNotice(hg *hostedGame) int {
	admin, name, ok := hg.openForNotice()
	if !ok {
		return 0
	}
	busy := s.playersInGames()
	for id := range s.rematchInvited(hg) {
		busy[id] = true
	}
	sm := &s.sys
	sm.mu.Lock()
	defer sm.mu.Unlock()
	now := s.Now()
	if !sm.lobbyNoticeAt.IsZero() && now.Sub(sm.lobbyNoticeAt) < LobbyNoticeGap {
		s.Log.Logf("blaze", "lobby notice: game %d not announced: the last one went out less than %s ago", hg.game.ID, LobbyNoticeGap)
		return 0
	}
	for id, at := range sm.lobbyNoticeBy { // only the admins whose gap still runs are kept
		if now.Sub(at) >= LobbyNoticeAdminGap {
			delete(sm.lobbyNoticeBy, id)
		}
	}
	if _, soon := sm.lobbyNoticeBy[admin]; soon {
		s.Log.Logf("blaze", "lobby notice: game %d not announced: player %d's last one is less than %s ago", hg.game.ID, admin, LobbyNoticeAdminGap)
		return 0
	}
	var to []*Conn
	for id, conns := range s.onlineByPersona() {
		if !busy[id] {
			to = append(to, conns...)
		}
	}
	if len(to) == 0 {
		return 0 // nobody to tell: the gaps don't start
	}
	if sm.lobbyNoticeBy == nil {
		sm.lobbyNoticeBy = map[int64]time.Time{}
	}
	sm.lobbyNoticeAt, sm.lobbyNoticeBy[admin] = now, now
	id := NoticeFirstID + sm.notices
	sm.notices++
	text := LobbyNoticeText(name)
	for _, c := range to {
		s.pushSystemLocked(c, []ClientMessage{NoticeMessage(id, text)})
	}
	s.Log.Logf("blaze", "notice %d for game %d: %q; sent to %d logged-in connections outside games", id, hg.game.ID, text, len(to))
	return len(to)
}

// playersInGames is every persona still in a hosted game: a match, a lobby or a practice game, spectators included.
func (s *Server) playersInGames() map[int64]bool {
	s.hosted.mu.Lock()
	games := make([]*hostedGame, 0, len(s.hosted.byID))
	for _, hg := range s.hosted.byID {
		games = append(games, hg)
	}
	s.hosted.mu.Unlock()
	in := map[int64]bool{}
	for _, hg := range games {
		hg.mu.Lock()
		if !hg.ended {
			for _, hp := range hg.players {
				if !hp.removed {
					in[hp.p.ID] = true
				}
			}
		}
		hg.mu.Unlock()
	}
	return in
}

// onlineByPersona is every logged-in persona's connections.
func (s *Server) onlineByPersona() map[int64][]*Conn {
	m := &s.msgs
	m.mu.Lock()
	defer m.mu.Unlock()
	out := make(map[int64][]*Conn, len(m.online))
	for id, cs := range m.online {
		out[id] = append([]*Conn(nil), cs...)
	}
	return out
}

// DescribeLobbyNotice is the setting for the server's log.
func DescribeLobbyNotice(on bool) string {
	if !on {
		return "off"
	}
	return fmt.Sprintf("on (a public custom game open for %s, at most one every %s, one every %s per player)",
		LobbyNoticeDelay, LobbyNoticeGap, LobbyNoticeAdminGap)
}

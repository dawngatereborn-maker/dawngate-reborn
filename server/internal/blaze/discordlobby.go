package blaze

import (
	"fmt"
	"sync"
	"time"

	"dawngate/server/internal/discordhook"
)

// The lobby post in Discord (LOBBYPOST; --discord-webhook-lobby, off without its own webhook): a public custom game
// that has been open for LobbyPostDelay gets one message ("**Alice** opened a custom game · 2/10 players · join it
// from the custom games list"), edited as its players change and ended with "Custom game started: 9 players" or
// "Custom game closed". It pings nobody: no role, and discordhook sends every message with allowed_mentions parse []
// and the names escaped. The lobby's own name is never shown (anyone can type anything there). A private game, a
// practice group or a lobby gone within the delay has no message; a rematch's delay starts after its head start
// (rematch.go).
//
// Its card style (discordlobbycard.go; --discord-lobby-style card, the default) shows the same as a picture of both
// teams with a Join button, and follows the match to its end.

// LobbyPostDelay is how long a lobby is open before its message [our choice] (a variable for the launcher's test).
var LobbyPostDelay = time.Minute

const (
	// lobbyPostHostGap is the least time between two new messages for the same host's lobbies [our choice].
	lobbyPostHostGap = 10 * time.Minute
)

const lobbyClosedText = "**Custom game closed**"

// LobbyView is a lobby as its message shows it. Open: public and joinable, not started; Started: the match runs.
type LobbyView struct {
	Host                    int64
	HostName                string
	Players, Capacity, Bots int
	BotsFill, Open, Started bool
	// For the card and the join page: who sits in each team (0 Mortal, 1 Spirit) in the order they joined, each team's
	// seats, the map, when the match began and how it ended.
	Teams     [2][]LobbySeat
	TeamCap   int
	Map       string
	StartedAt time.Time
	Over      LobbyOver
}

// LobbySeat is a player in a team.
type LobbySeat struct {
	ID   int64
	Name string
	Host bool
}

// LobbyOver is how a match ended: Winner 1 or 2 (else none), Length its game time (0 unknown). Done false: it hasn't.
type LobbyOver struct {
	Done   bool
	Winner int
	Length time.Duration
}

// DiscordLobbies keeps the lobby messages in step with the lobbies. Its methods are safe for concurrent use; a nil
// *DiscordLobbies does nothing.
type DiscordLobbies struct {
	hook  queueHook
	names bool
	now   func() time.Time
	after func(time.Duration, func())
	logf  func(format string, args ...any)

	mu       sync.Mutex
	posts    map[int64]*lobbyPost // by game id: a lobby seen open, until it started or ended
	lastPost map[int64]time.Time  // by host: the last new message
	stopped  bool

	card *lobbyCards // the card style (nil: text)
}

type lobbyPost struct {
	openedAt time.Time
	last     LobbyView // the newest view that was a lobby or match (the card's end needs its host)
	sent     int       // the card's pictures so far
	view     func() LobbyView
	posted   bool
	skipped  bool // no message for this lobby (its host's gap)
	ref      *discordhook.Ref
	shown    string
	lastSend time.Time
	armed    bool // the throttle's timer is pending
}

// NewDiscordLobbies returns the lobby messages' keeper for the webhook h (nil for no webhook).
func NewDiscordLobbies(h *discordhook.Hook, set discordhook.Settings) *DiscordLobbies {
	if h == nil {
		return nil
	}
	return newDiscordLobbies(h, set.Names, time.Now, func(d time.Duration, f func()) { time.AfterFunc(d, f) })
}

func newDiscordLobbies(h queueHook, names bool, now func() time.Time, after func(time.Duration, func())) *DiscordLobbies {
	return &DiscordLobbies{hook: h, names: names, now: now, after: after, logf: func(string, ...any) {},
		posts: map[int64]*lobbyPost{}, lastPost: map[int64]time.Time{}}
}

// Changed shows lobby gid as view says it is now. view is called with the keeper's lock held, so a later state can't
// be overtaken by an earlier one; it must not call the keeper.
func (d *DiscordLobbies) Changed(gid int64, view func() LobbyView) {
	if d == nil {
		return
	}
	d.mu.Lock()
	defer d.mu.Unlock()
	if d.stopped {
		return
	}
	p := d.posts[gid]
	if p == nil {
		if !view().Open {
			return
		}
		d.posts[gid] = &lobbyPost{view: view, openedAt: d.now()}
		d.after(LobbyPostDelay, func() { d.first(gid) })
		return
	}
	d.showLocked(gid, p)
}

// first posts lobby gid's message when its delay is over.
func (d *DiscordLobbies) first(gid int64) {
	d.mu.Lock()
	defer d.mu.Unlock()
	p := d.posts[gid]
	if p == nil || d.stopped {
		return
	}
	v, now := p.view(), d.now()
	if !v.Open { // private by now, or gone: the next change that finds it open starts anew
		delete(d.posts, gid)
		return
	}
	for id, at := range d.lastPost {
		if now.Sub(at) >= lobbyPostHostGap {
			delete(d.lastPost, id)
		}
	}
	if _, soon := d.lastPost[v.Host]; soon {
		p.skipped = true
		d.logf("discord lobby post: none for game %d: its host's last one is less than %s ago", gid, lobbyPostHostGap)
		return
	}
	m, key := d.messageLocked(gid, p, v)
	d.lastPost[v.Host] = now
	p.ref, p.posted, p.shown, p.lastSend = d.hook.Post(m), true, key, now
	d.logf("discord lobby post for game %d: %d/%d players", gid, v.Players, v.Capacity)
}

func (d *DiscordLobbies) showLocked(gid int64, p *lobbyPost) {
	v := p.view()
	switch {
	case v.Started && (d.card == nil || !p.posted), v.Over.Done:
		d.endLocked(gid, p, v)
		return
	case !p.posted:
		return
	}
	m, key := d.messageLocked(gid, p, v)
	if key == p.shown {
		return
	}
	now := d.now()
	if wait := p.lastSend.Add(queueEditEvery).Sub(now); wait > 0 {
		if !p.armed {
			p.armed = true
			d.after(wait, func() {
				d.mu.Lock()
				defer d.mu.Unlock()
				p.armed = false
				if d.posts[gid] == p && !d.stopped {
					d.showLocked(gid, p)
				}
			})
		}
		return
	}
	d.hook.Edit(p.ref, m)
	p.shown, p.lastSend = key, now
}

// messageLocked is the message for v and a key that differs when the message does.
func (d *DiscordLobbies) messageLocked(gid int64, p *lobbyPost, v LobbyView) (discordhook.Message, string) {
	if d.card != nil {
		return d.cardLocked(gid, p, v)
	}
	text := lobbyClosedText // private for now: it may open again
	switch {
	case v.Started:
		text = lobbyStartedText(v)
	case v.Open:
		text = lobbyText(v, d.names)
	}
	return discordhook.Message{Content: text}, text
}

// endLocked ends lobby gid's message as v says, at once, and forgets the lobby.
func (d *DiscordLobbies) endLocked(gid int64, p *lobbyPost, v LobbyView) {
	delete(d.posts, gid)
	if !p.posted {
		return
	}
	if m, key := d.messageLocked(gid, p, v); key != p.shown {
		d.hook.Edit(p.ref, m)
	}
}

// Gone ends lobby gid's message: the lobby closed before a match, or (the card) its match is over. A started match
// also leaves the game browser, which isn't its end.
func (d *DiscordLobbies) Gone(gid int64) {
	if d == nil {
		return
	}
	d.mu.Lock()
	defer d.mu.Unlock()
	if p := d.posts[gid]; p != nil {
		v := p.view()
		if d.card != nil && v.Started && !v.Over.Done {
			d.showLocked(gid, p)
			return
		}
		if !v.Over.Done {
			v = LobbyView{}
		}
		d.endLocked(gid, p, v)
	}
}

// Stop closes every open message (the server goes down, and its lobbies with it); later changes send nothing.
func (d *DiscordLobbies) Stop() {
	if d == nil {
		return
	}
	d.mu.Lock()
	defer d.mu.Unlock()
	d.stopped = true
	for gid, p := range d.posts {
		v := LobbyView{}
		if now := p.view(); now.Started {
			v = now
			v.Over = LobbyOver{Done: true} // its match ends with the server
		}
		d.endLocked(gid, p, v)
	}
}

// lobbyText is an open lobby's message.
func lobbyText(v LobbyView, names bool) string {
	who := "A player"
	if names && v.HostName != "" {
		who = "**" + discordhook.Escape(v.HostName) + "**"
	}
	s := fmt.Sprintf("%s opened a custom game · %d/%d players · ", who, v.Players, v.Capacity)
	if v.Players >= v.Capacity {
		return s + "full"
	}
	s += "join it from the custom games list"
	if v.BotsFill {
		s += ", bots fill the open seats"
	}
	return s
}

// lobbyStartedText is the message's end when the match starts.
func lobbyStartedText(v LobbyView) string {
	s := "**Custom game started**: " + plural(v.Players, "player")
	if v.Bots > 0 {
		s += " + " + plural(v.Bots, "bot")
	}
	return s
}

// lobbyView is hg as its Discord message shows it: seated players only, no spectators.
func (hg *hostedGame) lobbyView() LobbyView {
	hg.mu.Lock()
	defer hg.mu.Unlock()
	c := hg.custom
	if c == nil || !c.browsable || hg.ended && hg.inGameAt.IsZero() {
		return LobbyView{}
	}
	v := LobbyView{Capacity: int(2 * hg.game.TeamCap), BotsFill: c.bots, Started: !hg.inGameAt.IsZero(),
		TeamCap: int(hg.game.TeamCap), Map: LevelDisplay(hg.s.gameLevel(hg.game)), StartedAt: hg.inGameAt, Over: hg.over}
	if hg.ended && !v.Over.Done { // a match that ended without a result
		v.Over = LobbyOver{Done: true}
	}
	v.Open = c.ready && !v.Started && !hg.heldLocked() && len(c.admins) > 0 && attrValue(hg.game.Attrs, AttrPrivateMatch) != "1"
	if len(c.admins) > 0 {
		v.Host = c.admins[0]
	}
	for _, hp := range hg.players {
		if hp.removed {
			continue
		}
		if hp.p.ID == v.Host {
			v.HostName = hp.p.Name
		}
		if hp.p.Team == 0 || hp.p.Team == 1 {
			v.Players++
			v.Teams[hp.p.Team] = append(v.Teams[hp.p.Team], LobbySeat{ID: hp.p.ID, Name: hp.p.Name, Host: hp.p.ID == v.Host})
		}
	}
	if c.bots {
		v.Bots = max(v.Capacity-v.Players, 0)
	}
	return v
}

// SetDiscordLobbies turns the lobby messages on (d from NewDiscordLobbies; nil = off). dgserver calls it once the
// webhooks are open.
func (s *Server) SetDiscordLobbies(d *DiscordLobbies) {
	if d != nil {
		d.logf = func(f string, a ...any) { s.Log.Logf("blaze", "   "+f, a...) }
	}
	s.discordLobbies.Store(d)
}

// StopDiscordLobbies ends the open lobby messages before the server stops.
func (s *Server) StopDiscordLobbies() { s.discordLobbies.Load().Stop() }

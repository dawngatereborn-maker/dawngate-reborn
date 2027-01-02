package blaze

import (
	"context"
	"fmt"
	"html"
	"strings"
	"sync"
	"time"

	"dawngate/server/internal/discordhook"
	"dawngate/server/internal/progress"
	"dawngate/server/internal/rules"
)

// The lobby post in Discord (LOBBYPOST; --discord-webhook-lobby, off without its own webhook): a public custom game
// that has been open for LobbyPostDelay gets one message ("**Alice** opened a custom game · 2/10 players · join it
// from the custom games list"), edited as its players change and ended with "Custom game started: 9 players" or
// "Custom game closed". It pings nobody: no role, and discordhook sends every message with allowed_mentions parse []
// and the names escaped. The lobby's own name is never shown (anyone can type anything there). A private game, a
// practice group or a lobby gone within the delay has no message.
//
// Its card style (discordlobbycard.go; --discord-lobby-style card, the default) shows the same as a picture of both
// teams, and follows the match to its end. A card whose lobby closed without a match is removed after
// LobbyTidyAfter.
//
// Every public lobby has its own message, however many are open at once. When the results go to the same webhook, a
// match's message makes way for its result once that is posted (Ended): the channel then holds the open lobbies, the
// running matches and the results, each once.

// LobbyPostDelay is how long a lobby is open before its message [our choice] (a variable for the launcher's test).
var LobbyPostDelay = time.Minute

const (
	// lobbyPostHostGap is the least time between two new messages for the same host's lobbies in the text style [our
	// choice]. The card style has none: it removes the host's closed lobby instead.
	lobbyPostHostGap = 10 * time.Minute
	// LobbyTidyAfter is how long the card of a lobby that never became a match stays [Brad's choice].
	LobbyTidyAfter = 10 * time.Minute
)

const lobbyClosedText = "**Custom game closed**"

// LobbyView is a lobby as its message shows it. Open: public and joinable, not started; Started: its host pressed START;
// Picking: a draft runs, or it started and shaper select isn't over; Private: not public any more.
type LobbyView struct {
	Host                    int64
	HostName                string
	Players, Capacity, Bots int
	BotsFill, Open, Started bool
	Picking, Private        bool
	// For the card: who sits in each team (0 Mortal, 1 Spirit) in the order they joined, each team's
	// seats, the map, how Shapers are picked ("Blind pick"), when the match began (after shaper select) and how it ended.
	Teams     [2][]LobbySeat
	TeamCap   int
	Map, Pick string
	Region    string // where it runs, as the game browser names it; "" on a server with one region
	StartedAt time.Time
	Over      LobbyOver
}

// LobbySeat is a player in a team. Shaper is what they play and Portrait its PlayerClass ("PC_Alpha"), both only once
// shaper select is over (nobody may read the other team's picks in Discord); Score their "9/4/14" at the match's end.
type LobbySeat struct {
	ID                      int64
	Name                    string
	Host                    bool
	Shaper, Portrait, Score string
}

// LobbyOver is how a match ended: Winner 1 or 2 (else none), Length its game time (0 unknown), At when. Done false: it hasn't.
type LobbyOver struct {
	Done   bool
	Winner int
	Length time.Duration
	At     time.Time
	// Result is the full scoreboard (nil: the host sent none).
	Result *ResultImage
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
	tidy     map[*discordhook.Ref]int64 // cards waiting for their removal, with their host

	card *lobbyCards // the card style (nil: text)
	// oneChannel: the results go to the same webhook (the card style only)
	oneChannel bool
}

type lobbyPost struct {
	openedAt time.Time
	last     LobbyView // the newest view that was a lobby or match (the card's end needs its host)
	sent     int       // the card's pictures so far
	view     func() LobbyView
	posted   bool
	ref      *discordhook.Ref
	shown    string
	lastSend time.Time
	armed    bool // the throttle's timer is pending
	tidy     bool // it ends as a card that is removed later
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
		posts: map[int64]*lobbyPost{}, lastPost: map[int64]time.Time{}, tidy: map[*discordhook.Ref]int64{}}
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
	if d.card != nil {
		for ref, host := range d.tidy { // the host's last lobby closed without a match: this one takes its place
			if host == v.Host {
				delete(d.tidy, ref)
				d.hook.Delete(ref)
			}
		}
	}
	for id, at := range d.lastPost {
		if now.Sub(at) >= lobbyPostHostGap {
			delete(d.lastPost, id)
		}
	}
	if _, soon := d.lastPost[v.Host]; soon && d.card == nil {
		d.logf("discord lobby post: none for game %d: its host's last one is less than %s ago", gid, lobbyPostHostGap)
		return
	}
	m, key := d.messageLocked(gid, p, v)
	d.lastPost[v.Host] = now
	p.ref, p.posted, p.shown, p.lastSend = d.hook.Post(m), true, key, now
	d.logf("discord lobby post for game %d: %d/%d players", gid, v.Players, v.Capacity)
}

func (d *DiscordLobbies) showLocked(gid int64, p *lobbyPost) {
	v := d.viewLocked(p)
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
	text, live := lobbyClosedText, discordhook.Event("") // private for now: it may open again
	switch {
	case v.Started:
		text = lobbyStartedText(v)
	case v.Open, v.Picking:
		text, live = lobbyText(v, d.names), discordhook.Lobby
	}
	return discordhook.Message{Content: text, Open: live}, text
}

// endLocked ends lobby gid's message as v says, at once, and forgets the lobby.
func (d *DiscordLobbies) endLocked(gid int64, p *lobbyPost, v LobbyView) {
	delete(d.posts, gid)
	if !p.posted {
		return
	}
	p.tidy = d.card != nil && (!v.Started || d.oneChannel)
	if m, key := d.messageLocked(gid, p, v); key != p.shown {
		d.hook.Edit(p.ref, m)
	}
	if !p.tidy {
		return
	}
	if d.stopped { // nobody would be there to remove it later
		d.hook.Delete(p.ref)
		return
	}
	d.tidy[p.ref] = p.last.Host
	d.after(LobbyTidyAfter, func() {
		d.mu.Lock()
		defer d.mu.Unlock()
		if _, ok := d.tidy[p.ref]; ok {
			delete(d.tidy, p.ref)
			d.hook.Delete(p.ref)
		}
	})
}

// viewLocked is p's lobby as its message may show it: a card shows nothing of a lobby gone private, also not its match.
func (d *DiscordLobbies) viewLocked(p *lobbyPost) LobbyView {
	v := p.view()
	if d.card != nil && v.Private {
		return LobbyView{}
	}
	return v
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
		v := d.viewLocked(p)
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

// resultWait is how long a match's message waits for its result's post.
const resultWait = 10 * time.Minute

// Ended ends lobby gid's message with its match. result is the match's result post (nil: none): in the same channel the
// message goes away once that is there, and shows the result itself when it couldn't be posted.
func (d *DiscordLobbies) Ended(gid int64, result *discordhook.Ref) {
	if d == nil {
		return
	}
	d.mu.Lock()
	defer d.mu.Unlock()
	p := d.posts[gid]
	if p == nil || d.stopped {
		return
	}
	v := d.viewLocked(p)
	if !p.posted || !d.oneChannel || result == nil {
		d.endLocked(gid, p, v)
		return
	}
	delete(d.posts, gid)
	go func() {
		ctx, cancel := context.WithTimeout(context.Background(), resultWait)
		defer cancel()
		_, err := result.Wait(ctx)
		if err == nil {
			d.hook.Delete(p.ref)
			return
		}
		d.mu.Lock()
		defer d.mu.Unlock()
		m, _ := d.messageLocked(gid, p, v)
		d.hook.Edit(p.ref, m)
	}()
}

// ClearLeft removes the lobby messages the last run left open (clearLeftPosts). Called once, at the start.
func (d *DiscordLobbies) ClearLeft(open *discordhook.OpenPosts) {
	if d != nil {
		clearLeftPosts(d.hook, d.after, d.logf, open, discordhook.Lobby)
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
		if now := d.viewLocked(p); now.Started && !(d.card != nil && now.Picking) {
			v = now
			v.Picking = false
			if !v.Over.Done {
				v.Over = LobbyOver{Done: true, At: d.now()} // its match ends with the server
			}
		}
		d.endLocked(gid, p, v)
	}
	for ref := range d.tidy {
		delete(d.tidy, ref)
		d.hook.Delete(ref)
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
	if v.Picking {
		return s + "they choose their Shapers"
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

// lobbyPostChanged brings hg's Discord message up to date where the game browser has nothing to change.
func (hg *hostedGame) lobbyPostChanged() {
	if hg.custom != nil {
		hg.s.discordLobbies.Load().Changed(hg.game.ID, hg.lobbyView)
	}
}

// lobbyView is hg as its Discord message shows it: seated players only, no spectators. A match keeps the players who
// were in it when it started, also one who left. A lobby whose match never got past shaper select counts as closed.
func (hg *hostedGame) lobbyView() LobbyView {
	hg.mu.Lock()
	defer hg.mu.Unlock()
	c := hg.custom
	if c == nil || !c.browsable || hg.ended && !hg.over.Done && hg.playingAt.IsZero() {
		return LobbyView{}
	}
	v := LobbyView{Capacity: int(2 * hg.game.TeamCap), BotsFill: c.bots, Started: !hg.inGameAt.IsZero(),
		TeamCap: int(hg.game.TeamCap), Map: LevelDisplay(hg.s.gameLevel(hg.game)), StartedAt: hg.playingAt, Over: hg.over,
		Pick: rules.OptionName(rules.Pick, c.rules.Normal().Pick), Private: hg.private(), Region: html.UnescapeString(c.psas)}
	v.Picking = !v.Over.Done && !hg.ended && (c.draft != nil || v.Started && hg.playingAt.IsZero())
	playing := v.Started && !v.Picking
	if hg.ended && !v.Over.Done { // a match that ended without a result
		v.Over = LobbyOver{Done: true, At: hg.s.Now()}
	}
	v.Open = c.ready && !v.Started && c.draft == nil && len(c.admins) > 0 && !v.Private
	if len(c.admins) > 0 {
		v.Host = c.admins[0]
	}
	here := map[int64]bool{}
	for _, hp := range hg.players {
		here[hp.p.ID] = here[hp.p.ID] || !hp.removed
	}
	for _, hp := range hg.players {
		if hp.removed && !(v.Started && hp.atStart && !here[hp.p.ID]) { // here: back as a new hostedPlayer
			continue
		}
		if hp.p.ID == v.Host {
			v.HostName = hp.p.Name
		}
		if hp.p.Team == 0 || hp.p.Team == 1 {
			v.Players++
			seat := LobbySeat{ID: hp.p.ID, Name: hp.p.Name, Host: hp.p.ID == v.Host}
			if playing && hp.shaper != "" {
				seat.Shaper, seat.Portrait = hg.s.shaperShown(hp.shaper)
			}
			if f, ok := hg.finishes[hp.p.ID]; ok && v.Over.Done && len(f.Stats) > 0 {
				seat.Score = fmt.Sprintf("%d/%d/%d", f.Stats[progress.StatKills], f.Stats[progress.StatDeaths], f.Stats[progress.StatAssists])
			}
			v.Teams[hp.p.Team] = append(v.Teams[hp.p.Team], seat)
		}
	}
	if c.bots {
		v.Bots = max(v.Capacity-v.Players, 0)
	}
	return v
}

// private: only the invited and those with its password may join (hg.mu held).
func (hg *hostedGame) private() bool { return attrValue(hg.game.Attrs, AttrPrivateMatch) == "1" }

// shaperShown is the name and the PlayerClass of the Shaper with a PlayerClass short name (hostedPlayer.shaper).
func (s *Server) shaperShown(short string) (name, class string) {
	class = "PC_" + strings.TrimPrefix(short, "PC_")
	if s.Content != nil {
		for _, sh := range s.Content.Shapers {
			if sh.Name == class && sh.Title != "" {
				return sh.Title, class
			}
		}
	}
	return strings.TrimPrefix(short, "PC_"), class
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

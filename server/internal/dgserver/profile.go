package dgserver

// The Profile page's JSON (common/profile.html in the client's Profile screen), beside the match history's:
//
//	profile.json       a player's career: totals, every statistic's sum and best, by shaper and by role, the last
//	                   games' results and the most built items, for the games the filters keep
//	profilegames.json  a page of the player's matches, newest first, one row each: the player's own seat with its
//	                   items, and both teams' shapers
//
// Both take player= (none: me=), me=, and the filters type= (games.json's), role= (1-4) and shaper= (a noun). One
// match opens with the history's own game.json. Everything comes from the matches the server already stores: no table,
// no migration, nothing written. The rules are games.json's: a custom game its admin made Unrated counts nowhere, and
// with --match-history-names off a player sees only their own profile.

import (
	"net/http"
	"net/url"
	"slices"
	"sort"
	"strings"
	"sync"
	"time"

	"dawngate/server/internal/blaze"
	"dawngate/server/internal/content"
	"dawngate/server/internal/store"
)

const (
	profileRecent   = 20              // the results in profile.json's recent
	profileItems    = 12              // the items in its items
	profileMates    = 10              // the players in its mates
	profileCacheMax = 16              // players kept in memory
	profileCacheAge = 2 * time.Minute // and for how long, without a new match
)

// profileStore is what the Profile page reads beside historyStore (*store.Store).
type profileStore interface {
	PlayedMatches(personaID int64, keep func(store.Match) bool) ([]store.Match, error)
	MatchesByID(ids []int64) ([]store.Match, error)
	NewestMatch(personaID int64) (int64, error)
	Inventories(personaID int64) (map[int64][]int64, error)
	Companions(personaID int64) ([]store.Companion, error)
}

// profileSkip are a seat's stats that are no number to add up (the history page's HIDDEN keys, and the seat's columns
// that are taken from the seat itself).
var profileSkip = map[string]bool{"won": true, "team": true, "noun": true, "role": true, "durationMs": true,
	"purchasesDropped": true, "damageToWards": true, "killsWards": true, "wardsDestroyed": true, "creeps": true,
	"goldCheat": true, "xpCheat": true, "goldUnknown": true, "xpUnknown": true}

// profileKeys are the statistics a shaper's and a role's line carries; the totals carry every one.
var profileKeys = map[string]bool{"kills": true, "deaths": true, "assists": true, "cs": true, "gold": true,
	"damageToShapers": true, "damageTaken": true, "healingDone": true, "shieldingDone": true, "ccCausedMs": true,
	"wardsPlaced": true, "wellsCaptured": true, "damageToStructures": true}

// profileWonKeys are the statistics that are compared between the matches won and the matches lost.
var profileWonKeys = map[string]bool{"kills": true, "assists": true, "cs": true, "gold": true, "damageToShapers": true}

// profileStat is one statistic over some games: N the games that recorded it (an older match has no details), Match
// and Noun where its best is from. The totals also say how that match went: when it ended, Won (1, 0 lost, -1 no
// winner) and the player's kills, deaths and assists.
type profileStat struct {
	Sum   int64  `json:"sum"`
	N     int    `json:"n"`
	Best  int64  `json:"best"`
	Match int64  `json:"match,omitempty"`
	Noun  uint32 `json:"noun,omitempty"`

	Ended int64     `json:"ended,omitempty"`
	Won   *int      `json:"won,omitempty"`
	KDA   *[3]int64 `json:"kda,omitempty"`
}

// profileLine is a set of games added up. Wins and Losses leave out a game without a winner.
type profileLine struct {
	Games  int   `json:"games"`
	Wins   int   `json:"wins"`
	Losses int   `json:"losses"`
	Sec    int64 `json:"sec"`
	Last   int64 `json:"last"` // Unix seconds of the newest one's end
	// Best is the longest win streak; Now the current one, below 0 for losses. A game without a winner breaks none.
	Best   int                     `json:"streak"`
	Now    int                     `json:"streakNow"`
	run    int                     // the wins in a row while adding, newest first
	closed bool                    // Now is known
	Stats  map[string]*profileStat `json:"stats"`
}

// profileDeaths is the record in the matches with at most Cut deaths (the player's average) and in those with more: wins,
// losses.
type profileDeaths struct {
	Cut  int64  `json:"cut"`
	Low  [2]int `json:"low"`
	High [2]int `json:"high"`
}

type profileShaper struct {
	Noun   uint32 `json:"noun"`
	Shaper string `json:"shaper"`
	profileLine
	Roles [5]int `json:"roles"` // games by role (0 none, then the roles' numbers)
}

type profileRole struct {
	Role int    `json:"role"`
	Name string `json:"name"`
	profileLine
}

type profileItem struct {
	ID    int64  `json:"id"`
	Name  string `json:"name"`
	Icon  string `json:"icon"`
	Games int    `json:"games"`
	Wins  int    `json:"wins"`
}

// profileMate is a player of the same team, for the most played with.
type profileMate struct {
	Name   string `json:"name"`
	Games  int    `json:"games"`
	Wins   int    `json:"wins"`
	Losses int    `json:"losses"`
	Last   int64  `json:"last"`
	Noun   uint32 `json:"noun"` // the shaper played most in those games, 0 unknown
	nouns  map[uint32]int
	id     int64
}

// profileGame is a game in recent, newest first. Won: 1, 0, or -1 without a winner.
type profileGame struct {
	ID      int64  `json:"id"`
	Won     int    `json:"won"`
	Noun    uint32 `json:"noun"`
	Role    int    `json:"role"`
	Kills   int64  `json:"kills"`
	Deaths  int64  `json:"deaths"`
	Assists int64  `json:"assists"`
	CS      int64  `json:"cs"`
	Gold    int64  `json:"gold"`
	Damage  int64  `json:"damage"` // to shapers; -1 not recorded
	Sec     int64  `json:"sec"`
	Ended   int64  `json:"ended"`
}

type profilePlayer struct {
	Name   string `json:"name"`
	You    bool   `json:"you"`
	Level  uint32 `json:"level,omitempty"`
	Rating int64  `json:"rating,omitempty"` // the rating players see (blaze's ShownRating); left out when they see none
	Badge  string `json:"badge,omitempty"`  // the rank badge (ranks.go)
	Rank   string `json:"rank,omitempty"`   // the asking player's own choice, "shown" or "hidden"; left out without the choice, and for anyone else
}

// profileData is profile.json.
type profileData struct {
	Version    int               `json:"version"`
	ServerTime int64             `json:"serverTime"`
	Names      bool              `json:"names"`
	Player     profilePlayer     `json:"player"`
	Type       string            `json:"type"`
	Total      profileLine       `json:"total"`
	InWins     profileLine       `json:"inWins"`
	InLosses   profileLine       `json:"inLosses"`
	Deaths     profileDeaths     `json:"deaths"`
	Shapers    []profileShaper   `json:"shapers"` // most played first
	Roles      []profileRole     `json:"roles"`   // the four roles that were played, in their order
	Recent     []profileGame     `json:"recent"`
	Items      []profileItem     `json:"items"`
	Mates      []profileMate     `json:"mates"`           // [] with the names off
	Pics       map[uint32]string `json:"pics"`            // a noun's portrait, profileart/shaper_<pic>.png
	Names2     map[uint32]string `json:"nouns"`           // a noun's shaper name
	Ranks      *rankCuts         `json:"ranks,omitempty"` // left out without badges
}

// profileRow is a match in profilegames.json.
type profileRow struct {
	historyHead
	Won       int                `json:"won"`
	Me        historySeat        `json:"me"`
	Items     []historyItem      `json:"items"`
	TeamKills int64              `json:"teamKills"` // the player's team's, for the kill participation
	Damage    int64              `json:"damage"`    // to shapers; -1 not recorded
	Teams     [2][]profileMember `json:"teams"`
}

type profileMember struct {
	Noun   uint32 `json:"noun"`
	Shaper string `json:"shaper"`
	Bot    bool   `json:"bot,omitempty"`
	You    bool   `json:"you,omitempty"`
}

// profileGames is profilegames.json.
type profileGames struct {
	Version    int               `json:"version"`
	ServerTime int64             `json:"serverTime"`
	Names      bool              `json:"names"`
	Player     profilePlayer     `json:"player"`
	Count      int               `json:"count"` // the matches the filters keep, all pages
	Matches    []profileRow      `json:"matches"`
	More       bool              `json:"more"`
	NextBefore int64             `json:"nextBefore"`
	Pics       map[uint32]string `json:"pics"`
}

// profile answers profile.json and profilegames.json.
type profile struct {
	h      *history
	st     profileStore
	rating func(store.Account) (int64, bool) // the rating players see (blaze.Server.ShownRating; nil: none)
	ranks  *ranks                            // nil: no badges
	hidden func(store.Account) bool          // whether the player hides their rank (blaze.Server.RankHidden; nil: no choice)

	mu    sync.Mutex
	cache map[int64]*profileGamesOf

	nouns sync.Map // noun's answers: ShaperOf looks through the whole content
}

// profileGamesOf are a player's games as read: oldest first, each with the player's seat only.
type profileGamesOf struct {
	newest int64
	at     time.Time
	games  []store.Match
	items  map[int64][]int64
	mates  map[int64][]store.Companion // by match, the same team's
}

func newProfile(h *history, st profileStore) *profile {
	return &profile{h: h, st: st, cache: map[int64]*profileGamesOf{}}
}

// games are the persona's games, from memory while no new one was stored.
func (p *profile) games(persona int64) (*profileGamesOf, error) {
	newest, err := p.st.NewestMatch(persona)
	if err != nil {
		return nil, err
	}
	now := p.h.now()
	p.mu.Lock()
	g := p.cache[persona]
	p.mu.Unlock()
	if g != nil && g.newest == newest && now.Sub(g.at) < profileCacheAge {
		return g, nil
	}
	g = &profileGamesOf{newest: newest, at: now}
	if g.games, err = p.st.PlayedMatches(persona, func(m store.Match) bool { return !m.Unrated }); err != nil {
		return nil, err
	}
	g.games = slices.DeleteFunc(g.games, profileBare)
	if g.items, err = p.st.Inventories(persona); err != nil {
		return nil, err
	}
	others, err := p.st.Companions(persona)
	if err != nil {
		return nil, err
	}
	g.mates = map[int64][]store.Companion{}
	for _, o := range others {
		if o.Same {
			g.mates[o.MatchID] = append(g.mates[o.MatchID], o)
		}
	}
	p.mu.Lock()
	defer p.mu.Unlock()
	if len(p.cache) >= profileCacheMax && p.cache[persona] == nil {
		var oldest int64
		for id, o := range p.cache {
			if oldest == 0 || o.at.Before(p.cache[oldest].at) {
				oldest = id
			}
		}
		delete(p.cache, oldest)
	}
	p.cache[persona] = g
	return g, nil
}

// profileAsk is a request's player and filters.
type profileAsk struct {
	acct   store.Account
	id     int64
	name   string
	you    bool
	typ    string
	role   int64
	shaper uint32
	result string // "", "win", "loss"
}

func (p *profile) ask(q url.Values) (profileAsk, int, string, string) {
	var a profileAsk
	bad := func(msg string) (profileAsk, int, string, string) { return a, http.StatusBadRequest, "badRequest", msg }
	a.typ = strings.ToLower(strings.TrimSpace(q.Get("type")))
	if a.typ == "" {
		a.typ = historyTypeAll
	}
	if !historyTypes[a.typ] {
		return bad("type must be all, practice, standard, draft or custom")
	}
	var ok bool
	if a.role, ok = number(q, "role", 0); !ok || a.role >= int64(len(historyRoles)) {
		return bad("role must be 0 to 4")
	}
	noun, ok := number(q, "shaper", 0)
	if !ok || noun > 0xFFFFFFFF {
		return bad("shaper must be a noun")
	}
	a.shaper = uint32(noun)
	if a.result = strings.TrimSpace(q.Get("result")); a.result != "" && a.result != "win" && a.result != "loss" {
		return bad("result must be win or loss")
	}
	who, me := strings.TrimSpace(q.Get("player")), p.h.me(q)
	if who == "" {
		who = strings.TrimSpace(q.Get("me"))
	}
	acct, per, found := p.h.st.PersonaByName(who)
	if who == "" || !found {
		return a, http.StatusNotFound, "unknownPlayer", "no player of that name"
	}
	if !p.h.names && per.ID != me {
		return a, http.StatusForbidden, "namesOff", "this server shows only your own games by name"
	}
	a.acct, a.id, a.name, a.you = acct, per.ID, per.Name, per.ID == me
	return a, http.StatusOK, "", ""
}

// player is the answer's player.
func (p *profile) player(a profileAsk) profilePlayer {
	pl := profilePlayer{Name: a.name, You: a.you, Level: a.acct.Level}
	hides := p.hidden != nil && p.hidden(a.acct)
	if p.hidden != nil && a.you {
		pl.Rank = "shown"
		if hides {
			pl.Rank = "hidden"
		}
	}
	if p.rating != nil && !hides {
		r, shown := p.rating(a.acct)
		if shown {
			pl.Rating = r
		}
		pl.Badge = p.ranks.current().badge(r, shown)
	}
	return pl
}

// won is a seat's result: 1, 0, or -1 for a match without a winner (one the player left is lost).
func profileWon(m store.Match, s store.MatchSeat) int {
	switch {
	case s.Won:
		return 1
	case m.Winner == 1 || m.Winner == 2 || s.Left:
		return 0
	}
	return -1
}

// keeps says whether a game (with the player's seat) passes the filters.
func (p *profile) keeps(a profileAsk, m store.Match) bool {
	if len(m.Seats) != 1 {
		return false
	}
	s := m.Seats[0]
	return (a.typ == historyTypeAll || historyType(m) == a.typ) && (a.role == 0 || int64(s.Role) == a.role) &&
		(a.shaper == 0 || p.noun(s.Noun) == p.noun(a.shaper)) &&
		(a.result == "" || (a.result == "win" && profileWon(m, s) == 1) || (a.result == "loss" && profileWon(m, s) == 0))
}

// noun is one id for a shaper whatever skin was played: its catalog id, or the noun itself when the content doesn't
// know it.
func (p *profile) noun(n uint32) uint32 {
	if v, ok := p.nouns.Load(n); ok {
		return v.(uint32)
	}
	id, ok := p.h.c.ShaperOf(n)
	if !ok {
		id = n
	}
	p.nouns.Store(n, id)
	return id
}

// profileBare: a match with nothing to show but its length, without a winner, the player's shaper or a statistic. The
// server stores such a one when its last player leaves it (blaze's countLeftGame: the match host reports nothing then).
func profileBare(m store.Match) bool {
	return m.Winner == 0 && len(m.Seats) == 1 && m.Seats[0].Noun == 0 && len(m.Seats[0].Stats) == 0
}

func newLine() profileLine { return profileLine{Stats: map[string]*profileStat{}} }

// add counts a game; the games come newest first (the streaks).
func (l *profileLine) add(m store.Match, s store.MatchSeat, noun uint32, keys map[string]bool) {
	l.Games++
	switch profileWon(m, s) {
	case 1:
		l.Wins++
		l.run++
		l.Best = max(l.Best, l.run)
		if l.closed = l.closed || l.Now < 0; !l.closed {
			l.Now++
		}
	case 0:
		l.Losses++
		l.run = 0
		if l.closed = l.closed || l.Now > 0; !l.closed {
			l.Now--
		}
	}
	l.Sec += m.DurationMs / 1000
	l.Last = max(l.Last, m.Ended.Unix())
	put := func(k string, v int64) {
		if keys != nil && !keys[k] {
			return
		}
		st := l.Stats[k]
		if st == nil {
			st = &profileStat{}
			l.Stats[k] = st
		}
		st.Sum += v
		st.N++
		if v > st.Best {
			st.Best, st.Match, st.Noun = v, m.ID, noun
			if keys == nil {
				won := profileWon(m, s)
				st.Ended, st.Won, st.KDA = m.Ended.Unix(), &won, &[3]int64{s.Kills, s.Deaths, s.Assists}
			}
		}
	}
	for k, v := range s.Stats {
		if !profileSkip[k] && k != "kills" && k != "deaths" && k != "assists" && k != "gold" && k != "level" {
			put(k, v)
		}
	}
	put("kills", s.Kills)
	put("deaths", s.Deaths)
	put("assists", s.Assists)
	put("cs", s.CS)
	put("gold", s.Gold)
	put("level", s.Level)
}

// pics are the shapers' portraits and names by the ids the answers use: noun's.
func (p *profile) pics() (map[uint32]string, map[uint32]string) {
	pic, name := map[uint32]string{}, map[uint32]string{}
	if p.h.c == nil {
		return pic, name
	}
	for _, s := range p.h.c.Shapers {
		title := blaze.ShaperTitle(s.CatalogID, p.h.c) // also for a shaper without a title of its own (Rezen)
		if s.CatalogID == 0 || title == "" {
			continue
		}
		name[s.CatalogID] = title
		if s.Portrait != "" && iconName.MatchString(s.Name) {
			pic[s.CatalogID] = s.Name
		}
	}
	return pic, name
}

func (p *profile) damage(s store.MatchSeat) int64 {
	if v, ok := s.Stats["damageToShapers"]; ok {
		return v
	}
	return -1
}

func (p *profile) data(q url.Values) (any, int, string, string) {
	a, code, ec, msg := p.ask(q)
	if code != http.StatusOK {
		return nil, code, ec, msg
	}
	g, err := p.games(a.id)
	if err != nil {
		p.h.logf("http", "profile: %v", err)
		return nil, http.StatusInternalServerError, "storeError", "the match history can't be read"
	}
	d := profileData{Version: historyVersion, ServerTime: p.h.now().Unix(), Names: p.h.names, Player: p.player(a),
		Type: a.typ, Total: newLine(), InWins: newLine(), InLosses: newLine(), Shapers: []profileShaper{}, Roles: []profileRole{}, Recent: []profileGame{},
		Items: []profileItem{}, Mates: []profileMate{}}
	mates, deaths := map[int64]*profileMate{}, map[int64][2]int{} // by deaths: wins, losses
	d.Pics, d.Names2 = p.pics()
	d.Ranks = p.ranks.current()
	shapers, roles, items := map[uint32]*profileShaper{}, map[int]*profileRole{}, map[int64]*profileItem{}
	for i := len(g.games) - 1; i >= 0; i-- { // newest first
		m := g.games[i]
		if !p.keeps(a, m) {
			continue
		}
		s := m.Seats[0]
		noun, won := p.noun(s.Noun), profileWon(m, s)
		d.Total.add(m, s, noun, nil)
		if won >= 0 {
			half, by := &d.InLosses, deaths[s.Deaths]
			if won == 1 {
				half = &d.InWins
			}
			half.add(m, s, noun, profileWonKeys)
			by[1-won]++
			deaths[s.Deaths] = by
		}
		role := s.Role
		if role < 0 || role >= len(historyRoles) {
			role = 0
		}
		if noun != 0 { // a match without a known shaper is in no shaper's line
			sh := shapers[noun]
			if sh == nil {
				sh = &profileShaper{Noun: noun, Shaper: d.Names2[noun], profileLine: newLine()}
				if sh.Shaper == "" {
					sh.Shaper = "Unknown Shaper"
				}
				shapers[noun] = sh
			}
			sh.add(m, s, noun, profileKeys)
			sh.Roles[role]++
		}
		if role > 0 {
			r := roles[role]
			if r == nil {
				r = &profileRole{Role: role, Name: historyRoles[role], profileLine: newLine()}
				roles[role] = r
			}
			r.add(m, s, noun, profileKeys)
		}
		if len(d.Recent) < profileRecent {
			d.Recent = append(d.Recent, profileGame{ID: m.ID, Won: won, Noun: noun, Role: role, Kills: s.Kills,
				Deaths: s.Deaths, Assists: s.Assists, CS: s.CS, Gold: s.Gold, Damage: p.damage(s), Sec: m.DurationMs / 1000,
				Ended: m.Ended.Unix()})
		}
		if p.h.names {
			for _, o := range g.mates[m.ID] {
				mt := mates[o.PersonaID]
				if mt == nil { // newest first: the first game seen is the last played
					mt = &profileMate{Name: o.Name, Last: m.Ended.Unix(), id: o.PersonaID, nouns: map[uint32]int{}}
					mates[o.PersonaID] = mt
				}
				mt.Games++
				if n := p.noun(o.Noun); n != 0 { // of two played as often, the one of the more recent games
					if mt.nouns[n]++; mt.nouns[n] > mt.nouns[mt.Noun] {
						mt.Noun = n
					}
				}
				switch won {
				case 1:
					mt.Wins++
				case 0:
					mt.Losses++
				}
			}
		}
		seen := map[int64]bool{}
		for slot, id := range g.items[m.ID] {
			if slot > 5 || id == 0 || seen[id] || !p.finished(id) {
				continue
			}
			seen[id] = true
			it := items[id]
			if it == nil {
				it = &profileItem{ID: id}
				it.Name, it.Icon = p.h.itemName(id, false)
				items[id] = it
			}
			it.Games++
			if won == 1 {
				it.Wins++
			}
		}
	}
	if st := d.Total.Stats["deaths"]; st != nil {
		d.Deaths.Cut = st.Sum / int64(st.N)
	}
	for n, by := range deaths {
		half := &d.Deaths.High
		if n <= d.Deaths.Cut {
			half = &d.Deaths.Low
		}
		half[0] += by[0]
		half[1] += by[1]
	}
	for _, s := range shapers {
		d.Shapers = append(d.Shapers, *s)
	}
	sort.Slice(d.Shapers, func(i, j int) bool {
		x, y := d.Shapers[i], d.Shapers[j]
		if x.Games != y.Games {
			return x.Games > y.Games
		}
		if x.Last != y.Last {
			return x.Last > y.Last
		}
		return x.Noun < y.Noun
	})
	for r := 1; r < len(historyRoles); r++ {
		if roles[r] != nil {
			d.Roles = append(d.Roles, *roles[r])
		}
	}
	for _, it := range items {
		d.Items = append(d.Items, *it)
	}
	sort.Slice(d.Items, func(i, j int) bool {
		x, y := d.Items[i], d.Items[j]
		if x.Games != y.Games {
			return x.Games > y.Games
		}
		if x.Wins != y.Wins {
			return x.Wins > y.Wins
		}
		return x.ID < y.ID
	})
	for _, mt := range mates {
		d.Mates = append(d.Mates, *mt)
	}
	sort.Slice(d.Mates, func(i, j int) bool {
		x, y := d.Mates[i], d.Mates[j]
		if x.Games != y.Games {
			return x.Games > y.Games
		}
		if x.Last != y.Last {
			return x.Last > y.Last
		}
		return x.id < y.id
	})
	d.Mates = d.Mates[:min(len(d.Mates), profileMates)]
	d.Items = d.Items[:min(len(d.Items), profileItems)]
	return d, http.StatusOK, "", ""
}

// finished: a Legendary item, the end of a build path (the most built items leave out what they were built from).
func (p *profile) finished(id int64) bool {
	it, ok := p.h.items[id]
	if !ok {
		return false
	}
	return p.h.legendary[it.name]
}

// legendaryItems are the content's Legendary match items by name.
func legendaryItems(c *content.Content) map[string]bool {
	out := map[string]bool{}
	if c != nil {
		for _, it := range c.MatchItems {
			if it.Tier == "Legendary" {
				out[it.Name] = true
			}
		}
	}
	return out
}

func (p *profile) list(q url.Values) (any, int, string, string) {
	a, code, ec, msg := p.ask(q)
	if code != http.StatusOK {
		return nil, code, ec, msg
	}
	before, ok := number(q, "before", 0)
	if !ok {
		return nil, http.StatusBadRequest, "badRequest", "before must be a match id"
	}
	n, ok := number(q, "n", historyPage)
	if !ok || n < 1 {
		return nil, http.StatusBadRequest, "badRequest", "n must be a number from 1"
	}
	n = min(n, historyPageMax)
	fail := func(err error) (any, int, string, string) {
		p.h.logf("http", "profile: %v", err)
		return nil, http.StatusInternalServerError, "storeError", "the match history can't be read"
	}
	g, err := p.games(a.id)
	if err != nil {
		return fail(err)
	}
	d := profileGames{Version: historyVersion, ServerTime: p.h.now().Unix(), Names: p.h.names, Player: p.player(a),
		Matches: []profileRow{}}
	d.Pics, _ = p.pics()
	var ids []int64
	for i := len(g.games) - 1; i >= 0; i-- {
		m := g.games[i]
		if !p.keeps(a, m) {
			continue
		}
		d.Count++
		if before > 0 && m.ID >= before {
			continue
		}
		if int64(len(ids)) == n {
			d.More = true
			continue
		}
		ids = append(ids, m.ID)
	}
	if d.More {
		d.NextBefore = ids[len(ids)-1]
	}
	ms, err := p.st.MatchesByID(ids)
	if err != nil {
		return fail(err)
	}
	me, change := p.h.me(q), p.h.changes.of(ids)
	for _, m := range ms {
		r := profileRow{historyHead: p.h.head(m), Items: []historyItem{}, Won: -1, Damage: -1,
			Teams: [2][]profileMember{{}, {}}}
		team := 0
		for _, s := range m.Seats {
			if s.Bot || s.PersonaID != a.id {
				continue
			}
			team = s.Team
			r.Won, r.Damage, r.Me = profileWon(m, s), p.damage(s), p.h.seat(s, me)
			r.Me.Noun, r.Me.Change = p.noun(s.Noun), change(m.ID, a.id)
			var sd historySeatDetail
			p.h.seatItems(&sd, s, m.ID)
			if len(sd.Items) > 0 {
				r.Items = sd.Items
			}
		}
		for _, s := range m.Seats {
			if s.Team == team {
				r.TeamKills += s.Kills
			}
			if s.Team == 1 || s.Team == 2 {
				r.Teams[s.Team-1] = append(r.Teams[s.Team-1], profileMember{Noun: p.noun(s.Noun), Shaper: p.h.seat(s, me).Shaper,
					Bot: s.Bot, You: !s.Bot && s.PersonaID == a.id})
			}
		}
		d.Matches = append(d.Matches, r)
	}
	return d, http.StatusOK, "", ""
}

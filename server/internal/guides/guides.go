// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 the OpenDawngateServer contributors.

// Package guides serves community item guides: players write them before the match (Collection > Guides), save
// them on their account, publish them for votes, and pick one in the match's shop (Guides tab). Everything goes
// over the UI channel (docs/development/ui-channel.md); the server checks every value, since a class can't
// enforce anything.
//
// Calls (client -> server)                  Events (server -> client)
//
//	guides.list   {shaper, role, list}        guides.list   {shaper, role, list, guides:[summary]}
//	guides.get    {id}                        guides.guide  {guide}
//	guides.save   {guide}                     guides.saved  {id}  (then guides.list of "mine")
//	guides.delete {id}                        guides.list
//	                                          (list: mine, fav, public, rec = public ones by writers and moderators)
//	guides.vote   {id, dir: 1|0|-1}           guides.votes  {id, votes, mine}
//	guides.fav    {id, on}                    guides.list of "fav"
//	guides.pin    {shaper, id}                guides.match  {shaper, pinned, guides:[guide]}
//	guides.import {code, draft}               guides.saved  {id}, or with draft guides.draft {guide}: read, not saved
//	guides.code   {id} or {guide}             guides.code   {id, code}  (guide: one that isn't saved yet)
//	guides.match  {shaper, role}              guides.match  (the shop's list: pinned, mine, favorites, top public;
//	                                                         the server's Shaper and role first, the client's a
//	                                                         fallback; guides for the role played come first)
//	guides.pinned {shaper}                    guides.pinned {shaper, guide|null, levels}  (the HUD: the pinned guide
//	                                                         and its level 1-18 order, worked out from the priority
//	                                                         when it has none; also pushed to every connection of
//	                                                         the player after guides.pin)
//	guides.policy {}                          guides.policy {public, canPublish, moderator}
//	guides.hide   {id, hidden}  (moderators)  guides.hidden {id, hidden}
//	                                          guides.error  {call, reason}
package guides

import (
	"encoding/json"
	"errors"
	"fmt"
	"regexp"
	"sort"
	"strings"
	"sync"
	"time"
	"unicode/utf8"

	"dawngate/server/internal/uichannel"
)

// Limits. A guide is a few KB of JSON; Match keeps the shop's whole guides under the channel's 64 KiB line.
const (
	MaxTitle    = 40
	MaxDesc     = 200
	MaxSections = 12
	MaxSecTitle = 24
	MaxTip      = 120
	MaxNote     = 80
	MaxSecItems = 12
	MaxSpells   = 6
	MaxCode     = 48
	MaxLoadouts = 1        // one page per guide: several are confusing (Decade)
	MaxPageName = 32       // blaze cuts loadout page names here too
	MaxPerUser  = 50       // saved guides per account
	ListSize    = 20       // guides in a list event
	MatchPublic = 5        // top public guides the shop gets
	MatchBytes  = 48 << 10 // the guides of one guides.match, as JSON
	saveEvery   = 2 * time.Second
)

// WriterBadge marks the guides of writers and moderators in the lists.
const WriterBadge = "Guide writer"

// RecommendedBadge marks the project's own guides (Service.Recommended) in the shop.
const RecommendedBadge = "Recommended"

// Visibility of a guide.
const (
	Private = "private"
	Friends = "friends"
	Public  = "public"
)

var roles = map[string]bool{"Hunter": true, "Gladiator": true, "Tactician": true, "Predator": true}
var skills = map[string]bool{"Q": true, "W": true, "E": true}
var shaperRe = regexp.MustCompile(`\A[A-Za-z]{2,24}\z`) // PlayerClass suffix, e.g. WarlockKnight

// Item is one item of a section: its asset name (as in dgitems.json, e.g. Legendary_Decay) and the author's note.
type Item struct {
	ID   string `json:"id"`
	Note string `json:"note,omitempty"`
}

// Section is a titled group of items in buying order.
type Section struct {
	Title string `json:"t"`
	Tip   string `json:"tip,omitempty"`
	Items []Item `json:"items"`
}

// Loadout is one loadout page a guide goes with, by its name and build code. The recommended page is the first.
type Loadout struct {
	Name string `json:"name"`
	Code string `json:"code"`
}

// Guide is one guide as the classes send and get it.
type Guide struct {
	ID       string    `json:"id,omitempty"`
	Author   string    `json:"author,omitempty"` // set by the server from the account
	Shaper   string    `json:"shaper"`
	Role     string    `json:"role"`
	Title    string    `json:"title"`
	Desc     string    `json:"desc,omitempty"`
	Vis      string    `json:"vis"`
	Sections []Section `json:"sec"`
	Skill    []string  `json:"skill,omitempty"`  // priority, e.g. ["E","W","Q"]
	Levels   string    `json:"levels,omitempty"` // optional level 1-18 order, e.g. "WQEQQRQEQEREEWWRWW" (ValidLevels)
	// AbilityTips are optional short notes per ability (keys Q, W, E, R; MaxNote each), shown in the HUD's tooltips
	AbilityTips map[string]string `json:"abilityTips,omitempty"`
	Spells      []string          `json:"spells,omitempty"`  // spellbook in order
	Loadout     string            `json:"loadout,omitempty"` // a loadout page's code; the first of Loadouts when it has any
	Loadouts    []Loadout         `json:"loadouts,omitempty"`
	Votes       int               `json:"votes"`
	Updated     int64             `json:"updated,omitempty"` // unix seconds
	Badge       string            `json:"badge,omitempty"`   // RecommendedBadge in the shop's list; never stored

	owner  int64
	hidden bool // a moderator's: out of every list but its author's
}

// Summary is a guide in a list: enough to draw the list row.
type Summary struct {
	ID      string `json:"id"`
	Title   string `json:"title"`
	Author  string `json:"author"`
	Role    string `json:"role"`
	Vis     string `json:"vis"`
	Votes   int    `json:"votes"`
	Mine    bool   `json:"mine,omitempty"`
	MyVote  int    `json:"myVote,omitempty"`
	Fav     bool   `json:"fav,omitempty"`
	Badge   string `json:"badge,omitempty"` // WriterBadge for a guide by a writer or a moderator
	Updated int64  `json:"updated"`
}

// Catalog says which item and spell names exist (from the shop's item list) and the names of accounts.
type Catalog interface {
	Item(id string) bool
	Spell(name string) bool
	Name(user int64) string
	Friends(a, b int64) bool
}

// UI is the part of uichannel.Server the service uses.
type UI interface {
	Handle(call string, h uichannel.Handler)
	Send(user int64, event string, data any) bool
}

// Public guide policies (Amom/Decade with the GMs choose one; dgserver --guides-public).
const (
	PublicOpen    = "open"    // everyone may publish; moderators hide troll builds
	PublicCurated = "curated" // only Writer accounts publish; everyone else keeps Private/Friends and shares codes
	PublicOff     = "off"     // no public guides
)

// Persist keeps the service's rows (dgserver: the account store, internal/store migration 13). Every write goes out
// before the service changes its own state, so a failed write changes nothing. nil = memory only (tests).
type Persist interface {
	PutGuide(g Guide, owner int64) error
	DeleteGuide(id string) error
	SetVote(id string, voter int64, dir int) (total int, err error)
	SetFav(user int64, id string, on bool) error
	SetPin(user int64, shaper, id string) error
	SetHidden(id string, hidden bool) error
}

// Loaded is one stored guide for Load: the guide, its author's persona, whether a moderator hid it, and its votes.
type Loaded struct {
	Guide  Guide
	Owner  int64
	Hidden bool
	Votes  map[int64]int
}

// Service holds the guides in memory behind one mutex (the rules), written through to Persist (the rows).
type Service struct {
	mu     sync.Mutex
	cat    Catalog
	ui     UI
	now    func() time.Time
	nextID int
	guides map[string]*Guide
	votes  map[string]map[int64]int // guide -> user -> -1/1
	favs   map[int64]map[string]bool
	pins   map[int64]map[string]string // user -> shaper -> guide
	saved  map[int64]time.Time
	trust  map[int64]bool // trusted's answers, only while List runs

	// Order is the shop's item list in dgitems.json order (spells left out), for build codes; nil turns
	// guides.import and guides.code off.
	Order []string
	// CurrentShaper names the Shaper (its PlayerClass short name, e.g. "WarlockKnight") the user plays in the match
	// they are in; the in-match shop calls guides.match with no shaper and the server fills it in from here.
	CurrentShaper func(user int64) (string, bool)

	// CurrentRole is the role ("Gladiator") the user plays in that match, "" when it isn't known: the shop and the HUD
	// take the Shaper's guides for it first.
	CurrentRole func(user int64) string

	// Recommended are the ids of the project's own guides (dgserver's seed), each with its place in the seed, from 1.
	// Of the public guides the shop and the HUD take them first, in that order, whatever their votes, and the "rec"
	// list has them. Set before Attach.
	Recommended map[string]int

	// Persist keeps the rows (Load reads them first); nil = memory only.
	Persist Persist
	// Public is the public guide policy (PublicOpen, PublicCurated, PublicOff; "" = PublicCurated).
	Public string
	// Writer says whether user may publish under PublicCurated; Moderator whether user may hide and show guides.
	// nil = nobody.
	Writer, Moderator func(user int64) bool
}

// Load puts stored guides into an empty service (dgserver's start), with favourites (user -> guide ids) and pins
// (user -> Shaper -> guide id). Guide ids "g<n>" continue after the highest.
func (s *Service) Load(guides []Loaded, favs map[int64][]string, pins map[int64]map[string]string) {
	s.mu.Lock()
	defer s.mu.Unlock()
	for _, l := range guides {
		g := l.Guide
		g.owner, g.hidden = l.Owner, l.Hidden
		g.Votes = 0
		if len(l.Votes) > 0 {
			s.votes[g.ID] = map[int64]int{}
			for u, d := range l.Votes {
				if d == 1 || d == -1 {
					s.votes[g.ID][u] = d
					g.Votes += d
				}
			}
		}
		s.guides[g.ID] = &g
		var n int
		if _, err := fmt.Sscanf(g.ID, "g%d", &n); err == nil && n > s.nextID {
			s.nextID = n
		}
	}
	for u, ids := range favs {
		for _, id := range ids {
			if s.guides[id] != nil {
				if s.favs[u] == nil {
					s.favs[u] = map[string]bool{}
				}
				s.favs[u][id] = true
			}
		}
	}
	for u, m := range pins {
		for sh, id := range m {
			if s.guides[id] != nil {
				if s.pins[u] == nil {
					s.pins[u] = map[string]string{}
				}
				s.pins[u][sh] = id
			}
		}
	}
}

func (s *Service) policy() string {
	switch s.Public {
	case PublicOpen, PublicOff:
		return s.Public
	}
	return PublicCurated
}

// CanPublish says whether user may save a Public guide under the server's policy.
func (s *Service) CanPublish(user int64) bool {
	switch s.policy() {
	case PublicOpen:
		return true
	case PublicCurated:
		return s.Writer != nil && s.Writer(user)
	}
	return false
}

func (s *Service) moderator(user int64) bool { return s.Moderator != nil && s.Moderator(user) }

// Hide hides a guide from everyone but its author (hidden true) or shows it again; moderators only.
func (s *Service) Hide(user int64, id string, hidden bool) error {
	if !s.moderator(user) {
		return errors.New("only moderators hide guides")
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	g, ok := s.guides[id]
	if !ok {
		return errors.New("no such guide")
	}
	if s.Persist != nil {
		if err := s.Persist.SetHidden(id, hidden); err != nil {
			return errors.New("could not save")
		}
	}
	g.hidden = hidden
	return nil
}

// New makes a service over a catalog.
func New(cat Catalog) *Service {
	return &Service{cat: cat, now: time.Now, guides: map[string]*Guide{}, votes: map[string]map[int64]int{},
		favs: map[int64]map[string]bool{}, pins: map[int64]map[string]string{}, saved: map[int64]time.Time{}}
}

func clean(s string, max int) (string, error) {
	s = strings.TrimSpace(s)
	if !utf8.ValidString(s) || strings.ContainsAny(s, "\t\r\n\x00<>") {
		return "", errors.New("text with control characters or markup")
	}
	if utf8.RuneCountInString(s) > max {
		return "", fmt.Errorf("text over %d characters", max)
	}
	return s, nil
}

// Validate checks a guide from a client and returns the cleaned copy. Nothing from the client is trusted:
// the id, author, votes and dates are the server's.
func (s *Service) Validate(g Guide) (Guide, error) {
	var out Guide
	var err error
	if !shaperRe.MatchString(g.Shaper) {
		return out, errors.New("bad shaper")
	}
	if !roles[g.Role] {
		return out, errors.New("bad role")
	}
	out.Shaper, out.Role = g.Shaper, g.Role
	if out.Title, err = clean(g.Title, MaxTitle); err != nil || out.Title == "" {
		return out, fmt.Errorf("title: %v", err)
	}
	if out.Desc, err = clean(g.Desc, MaxDesc); err != nil {
		return out, fmt.Errorf("description: %v", err)
	}
	switch g.Vis {
	case Private, Friends, Public:
		out.Vis = g.Vis
	case "":
		out.Vis = Private
	default:
		return out, errors.New("bad visibility")
	}
	if len(g.Sections) == 0 || len(g.Sections) > MaxSections {
		return out, fmt.Errorf("1 to %d sections", MaxSections)
	}
	total := 0
	for _, sec := range g.Sections {
		var c Section
		if c.Title, err = clean(sec.Title, MaxSecTitle); err != nil || c.Title == "" {
			return out, fmt.Errorf("section title: %v", err)
		}
		if c.Tip, err = clean(sec.Tip, MaxTip); err != nil {
			return out, fmt.Errorf("tip: %v", err)
		}
		if len(sec.Items) > MaxSecItems {
			return out, fmt.Errorf("over %d items in %q", MaxSecItems, c.Title)
		}
		for _, it := range sec.Items {
			if !s.cat.Item(it.ID) {
				return out, errors.New("unknown item")
			}
			n, err := clean(it.Note, MaxNote)
			if err != nil {
				return out, fmt.Errorf("note: %v", err)
			}
			c.Items = append(c.Items, Item{ID: it.ID, Note: n})
		}
		total += len(c.Items)
		out.Sections = append(out.Sections, c)
	}
	if total == 0 {
		return out, errors.New("a guide needs at least one item")
	}
	if len(g.Skill) > 0 {
		seen := map[string]bool{}
		for _, k := range g.Skill {
			if !skills[k] || seen[k] {
				return out, errors.New("skill priority must be Q, W and E once each")
			}
			seen[k] = true
		}
		if len(seen) != 3 {
			return out, errors.New("skill priority must be Q, W and E once each")
		}
		out.Skill = append([]string(nil), g.Skill...)
	}
	if g.Levels != "" {
		if err := ValidLevels(g.Levels); err != nil {
			return out, err
		}
		out.Levels = g.Levels
	}
	for k, v := range g.AbilityTips {
		if k != "Q" && k != "W" && k != "E" && k != "R" {
			return out, errors.New("ability tips are for Q, W, E and R")
		}
		t, err := clean(v, MaxNote)
		if err != nil {
			return out, fmt.Errorf("%s tip: %v", k, err)
		}
		if t != "" {
			if out.AbilityTips == nil {
				out.AbilityTips = map[string]string{}
			}
			out.AbilityTips[k] = t
		}
	}
	if len(g.Spells) > MaxSpells {
		return out, fmt.Errorf("at most %d spells", MaxSpells)
	}
	seen := map[string]bool{}
	for _, sp := range g.Spells {
		if !s.cat.Spell(sp) || seen[sp] {
			return out, errors.New("bad spell")
		}
		seen[sp] = true
		out.Spells = append(out.Spells, sp)
	}
	if out.Loadout, err = clean(g.Loadout, MaxCode); err != nil || strings.ContainsAny(out.Loadout, " ") {
		return out, errors.New("bad loadout code")
	}
	if len(g.Loadouts) > MaxLoadouts {
		return out, fmt.Errorf("at most %d loadout", MaxLoadouts)
	}
	codes := map[string]bool{}
	for _, l := range g.Loadouts {
		var c Loadout
		if c.Name, err = clean(l.Name, MaxPageName); err != nil || c.Name == "" {
			return out, fmt.Errorf("loadout name: %v", err)
		}
		if c.Code, err = clean(l.Code, MaxCode); err != nil || c.Code == "" || strings.Contains(c.Code, " ") || codes[c.Code] {
			return out, errors.New("bad loadout code")
		}
		codes[c.Code] = true
		out.Loadouts = append(out.Loadouts, c)
	}
	// a class that only knows Loadout may send another code than the first: that one is the player's choice
	if len(out.Loadouts) > 0 && out.Loadout != out.Loadouts[0].Code {
		if out.Loadout == "" {
			out.Loadout = out.Loadouts[0].Code
		} else {
			out.Loadouts = nil
		}
	}
	return out, nil
}

// visible says whether user may see g.
func (s *Service) visible(user int64, g *Guide) bool {
	switch {
	case g.owner == user:
		return true
	case g.hidden:
		return false
	case g.Vis == Public:
		return true
	case g.Vis == Friends:
		return s.cat.Friends(user, g.owner)
	}
	return false
}

// Save stores a guide for user: a new one, or user's own one by id. It returns the id.
func (s *Service) Save(user int64, in Guide) (string, error) {
	g, err := s.Validate(in)
	if err != nil {
		return "", err
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	now := s.now()
	if t, ok := s.saved[user]; ok && now.Sub(t) < saveEvery {
		return "", errors.New("saving too often")
	}
	var old *Guide
	if in.ID != "" {
		var ok bool
		old, ok = s.guides[in.ID]
		if !ok || old.owner != user {
			return "", errors.New("not your guide")
		}
		g.ID, g.Votes, g.hidden = old.ID, old.Votes, old.hidden
	}
	// a Public guide needs the policy's leave; one already public stays public when its author edits it
	if g.Vis == Public && !s.CanPublish(user) && (old == nil || old.Vis != Public) {
		if s.policy() == PublicOff {
			return "", errors.New("public guides are off on this server: save it as Friends and share its code")
		}
		return "", errors.New("public guides come from approved writers for now: save it as Friends and share its code")
	}
	if old == nil {
		n := 0
		for _, x := range s.guides {
			if x.owner == user {
				n++
			}
		}
		if n >= MaxPerUser {
			return "", fmt.Errorf("at most %d guides per account", MaxPerUser)
		}
		s.nextID++
		g.ID = fmt.Sprintf("g%d", s.nextID)
	}
	g.owner, g.Author, g.Updated = user, s.cat.Name(user), now.Unix()
	if s.Persist != nil {
		if err := s.Persist.PutGuide(g, user); err != nil {
			if old == nil {
				s.nextID--
			}
			return "", errors.New("could not save")
		}
	}
	s.guides[g.ID] = &g
	s.saved[user] = now
	return g.ID, nil
}

// Delete removes user's own guide.
func (s *Service) Delete(user int64, id string) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	g, ok := s.guides[id]
	if !ok || g.owner != user {
		return errors.New("not your guide")
	}
	if s.Persist != nil {
		if err := s.Persist.DeleteGuide(id); err != nil {
			return errors.New("could not delete")
		}
	}
	delete(s.guides, id)
	delete(s.votes, id)
	for _, f := range s.favs {
		delete(f, id)
	}
	for _, p := range s.pins {
		for sh, pid := range p {
			if pid == id {
				delete(p, sh)
			}
		}
	}
	return nil
}

// Vote sets user's vote on a visible guide that isn't user's own: 1, -1, or 0 to take it back.
func (s *Service) Vote(user int64, id string, dir int) (int, error) {
	if dir < -1 || dir > 1 {
		return 0, errors.New("bad vote")
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	g, ok := s.guides[id]
	if !ok || !s.visible(user, g) || g.Vis != Public {
		return 0, errors.New("no such public guide")
	}
	if g.owner == user {
		return 0, errors.New("no votes on your own guide")
	}
	total := 0
	if s.Persist != nil {
		var err error
		if total, err = s.Persist.SetVote(id, user, dir); err != nil {
			return 0, errors.New("could not save")
		}
	}
	if s.votes[id] == nil {
		s.votes[id] = map[int64]int{}
	}
	g.Votes += dir - s.votes[id][user]
	if dir == 0 {
		delete(s.votes[id], user)
	} else {
		s.votes[id][user] = dir
	}
	if s.Persist != nil {
		g.Votes = total // the store's sum is the truth
	}
	return g.Votes, nil
}

// Fav marks or unmarks a visible guide as a favorite of user.
func (s *Service) Fav(user int64, id string, on bool) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	g, ok := s.guides[id]
	if !ok || !s.visible(user, g) {
		return errors.New("no such guide")
	}
	if s.Persist != nil {
		if err := s.Persist.SetFav(user, id, on); err != nil {
			return errors.New("could not save")
		}
	}
	if s.favs[user] == nil {
		s.favs[user] = map[string]bool{}
	}
	if on {
		s.favs[user][id] = true
	} else {
		delete(s.favs[user], id)
	}
	return nil
}

// Pin chooses the guide the shop opens on for one Shaper ("" unpins).
func (s *Service) Pin(user int64, shaper, id string) error {
	if !shaperRe.MatchString(shaper) {
		return errors.New("bad shaper")
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	if id != "" {
		g, ok := s.guides[id]
		if !ok || !s.visible(user, g) || g.Shaper != shaper {
			return errors.New("no such guide for this shaper")
		}
	}
	if s.Persist != nil {
		if err := s.Persist.SetPin(user, shaper, id); err != nil {
			return errors.New("could not save")
		}
	}
	if s.pins[user] == nil {
		s.pins[user] = map[string]string{}
	}
	if id == "" {
		delete(s.pins[user], shaper)
	} else {
		s.pins[user][shaper] = id
	}
	return nil
}

// trusted says whether user's public guides are recommended: a writer or a moderator.
// The answer costs several database reads, so List keeps it in s.trust for the rest of the call.
func (s *Service) trusted(user int64) bool {
	if t, ok := s.trust[user]; ok {
		return t
	}
	t := s.Writer != nil && s.Writer(user) || s.moderator(user)
	if s.trust != nil {
		s.trust[user] = t
	}
	return t
}

func (s *Service) summary(user int64, g *Guide) Summary {
	badge := ""
	if s.trusted(g.owner) {
		badge = WriterBadge
	}
	if s.Recommended[g.ID] > 0 {
		badge = RecommendedBadge
	}
	return Summary{Badge: badge, ID: g.ID, Title: g.Title, Author: g.Author, Role: g.Role, Vis: g.Vis, Votes: g.Votes,
		Mine: g.owner == user, MyVote: s.votes[g.ID][user], Fav: s.favs[user][g.ID], Updated: g.Updated}
}

// List returns one list for a Shaper (role "" = every role): "mine", "fav", "public" (most votes first, then newest)
// or "rec", the public guides of writers and moderators and the project's own, those first. "top" is "public" with the
// project's own first, in their own order: what the shop and the HUD go by.
func (s *Service) List(user int64, shaper, role, list string) ([]Summary, error) {
	return s.list(user, shaper, role, list, "")
}

// list is List with the guides for the role prefer first ("" = no role goes first).
func (s *Service) list(user int64, shaper, role, list, prefer string) ([]Summary, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	s.trust = map[int64]bool{} // one list asks about the same authors again and again
	defer func() { s.trust = nil }()
	var gs []*Guide
	for _, g := range s.guides {
		if g.Shaper != shaper || (role != "" && g.Role != role) || !s.visible(user, g) {
			continue
		}
		switch list {
		case "mine":
			if g.owner != user {
				continue
			}
		case "fav":
			if !s.favs[user][g.ID] {
				continue
			}
		case "public", "top":
			if g.Vis != Public {
				continue
			}
		case "rec":
			if g.Vis != Public || !s.trusted(g.owner) && s.Recommended[g.ID] == 0 {
				continue
			}
		default:
			return nil, errors.New("bad list")
		}
		gs = append(gs, g)
	}
	sort.Slice(gs, func(i, j int) bool {
		if (list == "public" || list == "top" || list == "rec") && gs[i].Votes != gs[j].Votes {
			return gs[i].Votes > gs[j].Votes
		}
		if gs[i].Updated != gs[j].Updated {
			return gs[i].Updated > gs[j].Updated
		}
		return gs[i].ID < gs[j].ID
	})
	if list == "rec" || list == "top" {
		sort.SliceStable(gs, func(i, j int) bool {
			a, b := s.Recommended[gs[i].ID], s.Recommended[gs[j].ID]
			return a > 0 && (b == 0 || a < b)
		})
	}
	if prefer != "" {
		sort.SliceStable(gs, func(i, j int) bool { return gs[i].Role == prefer && gs[j].Role != prefer })
	}
	if len(gs) > ListSize {
		gs = gs[:ListSize]
	}
	out := make([]Summary, 0, len(gs))
	for _, g := range gs {
		out = append(out, s.summary(user, g))
	}
	return out, nil
}

// Get returns a whole guide user may see.
func (s *Service) Get(user int64, id string) (Guide, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	g, ok := s.guides[id]
	if !ok || !s.visible(user, g) {
		return Guide{}, errors.New("no such guide")
	}
	return *g, nil
}

// MatchState is what the shop gets when it opens in a match: the pinned guide first, then the player's own,
// favorites and the top public guides for the Shaper, whole, without duplicates.
type MatchState struct {
	Shaper string  `json:"shaper"`
	Pinned string  `json:"pinned,omitempty"`
	Guides []Guide `json:"guides"`
}

// Pinned is what the HUD gets: the player's pinned guide for the Shaper and its level order. Without a pinned guide
// Guide is nil and Levels is the order of the Shaper's top public guide (for the role played, if any), so the HUD can still suggest the next skill.
type Pinned struct {
	Shaper string `json:"shaper"`
	Guide  *Guide `json:"guide"`
	Levels string `json:"levels,omitempty"` // Guide.Levels, or LevelsFrom(Guide.Skill)
}

// PinnedOf returns the player's pinned guide for the Shaper; role is the one played ("" = not known).
func (s *Service) PinnedOf(user int64, shaper, role string) (Pinned, error) {
	if !shaperRe.MatchString(shaper) {
		return Pinned{}, errors.New("bad shaper")
	}
	p := Pinned{Shaper: shaper}
	s.mu.Lock()
	id := s.pins[user][shaper]
	s.mu.Unlock()
	if g, err := s.Get(user, id); id != "" && err == nil && g.Shaper == shaper {
		p.Guide = &g
		p.Levels = levelsOf(g)
		return p, nil
	}
	top, _ := s.list(user, shaper, "", "top", role)
	for _, x := range top {
		if g, err := s.Get(user, x.ID); err == nil && (g.Levels != "" || len(g.Skill) == 3) {
			p.Levels = levelsOf(g)
			break
		}
	}
	return p, nil
}

func levelsOf(g Guide) string {
	if g.Levels != "" {
		return g.Levels
	}
	return LevelsFrom(g.Skill)
}

// Match builds the shop's state. Of each list the guides for role, the one played, come first ("" = not known).
func (s *Service) Match(user int64, shaper, role string) (MatchState, error) {
	if !shaperRe.MatchString(shaper) {
		return MatchState{}, errors.New("bad shaper")
	}
	st := MatchState{Shaper: shaper, Guides: []Guide{}}
	seen := map[string]bool{}
	size := 0
	add := func(id string) {
		if id == "" || seen[id] {
			return
		}
		if g, err := s.Get(user, id); err == nil && g.Shaper == shaper {
			if s.Recommended[id] > 0 {
				g.Badge = RecommendedBadge
			}
			b, _ := json.Marshal(g)
			if size += len(b); size > MatchBytes {
				size -= len(b) // over the channel's line the player would get nothing at all
				return
			}
			seen[id] = true
			st.Guides = append(st.Guides, g)
		}
	}
	s.mu.Lock()
	st.Pinned = s.pins[user][shaper]
	s.mu.Unlock()
	add(st.Pinned)
	for _, list := range []string{"mine", "fav", "top"} {
		sums, _ := s.list(user, shaper, "", list, role)
		for i, x := range sums {
			if list == "top" && i >= MatchPublic {
				break
			}
			add(x.ID)
		}
	}
	return st, nil
}

// roleNow is the role the match host reported for user, else the client's word for it ("" when it is no role).
func (s *Service) roleNow(user int64, said string) string {
	if s.CurrentRole != nil {
		if r := s.CurrentRole(user); r != "" {
			return r
		}
	}
	if !roles[said] {
		return ""
	}
	return said
}

// Attach registers the calls on the UI channel.
func (s *Service) Attach(ui UI) {
	s.ui = ui
	fail := func(user int64, call string, err error) error {
		ui.Send(user, "guides.error", map[string]string{"call": call, "reason": err.Error()})
		return err
	}
	type listArgs struct {
		Shaper string `json:"shaper"`
		Role   string `json:"role"`
		List   string `json:"list"`
	}
	sendList := func(user int64, a listArgs) error {
		sums, err := s.List(user, a.Shaper, a.Role, a.List)
		if err != nil {
			return fail(user, "guides.list", err)
		}
		ui.Send(user, "guides.list", map[string]any{"shaper": a.Shaper, "role": a.Role, "list": a.List, "guides": sums})
		return nil
	}
	ui.Handle("guides.list", func(user int64, args json.RawMessage) error {
		var a listArgs
		if json.Unmarshal(args, &a) != nil {
			return fail(user, "guides.list", errors.New("bad arguments"))
		}
		return sendList(user, a)
	})
	ui.Handle("guides.get", func(user int64, args json.RawMessage) error {
		var a struct {
			ID string `json:"id"`
		}
		if json.Unmarshal(args, &a) != nil {
			return fail(user, "guides.get", errors.New("bad arguments"))
		}
		g, err := s.Get(user, a.ID)
		if err != nil {
			return fail(user, "guides.get", err)
		}
		ui.Send(user, "guides.guide", map[string]any{"guide": g})
		return nil
	})
	ui.Handle("guides.save", func(user int64, args json.RawMessage) error {
		var a struct {
			Guide Guide `json:"guide"`
		}
		if json.Unmarshal(args, &a) != nil {
			return fail(user, "guides.save", errors.New("bad arguments"))
		}
		id, err := s.Save(user, a.Guide)
		if err != nil {
			return fail(user, "guides.save", err)
		}
		ui.Send(user, "guides.saved", map[string]string{"id": id})
		return sendList(user, listArgs{Shaper: a.Guide.Shaper, List: "mine"})
	})
	ui.Handle("guides.delete", func(user int64, args json.RawMessage) error {
		var a struct {
			ID     string `json:"id"`
			Shaper string `json:"shaper"`
		}
		if json.Unmarshal(args, &a) != nil {
			return fail(user, "guides.delete", errors.New("bad arguments"))
		}
		if err := s.Delete(user, a.ID); err != nil {
			return fail(user, "guides.delete", err)
		}
		return sendList(user, listArgs{Shaper: a.Shaper, List: "mine"})
	})
	ui.Handle("guides.vote", func(user int64, args json.RawMessage) error {
		var a struct {
			ID  string `json:"id"`
			Dir int    `json:"dir"`
		}
		if json.Unmarshal(args, &a) != nil {
			return fail(user, "guides.vote", errors.New("bad arguments"))
		}
		v, err := s.Vote(user, a.ID, a.Dir)
		if err != nil {
			return fail(user, "guides.vote", err)
		}
		ui.Send(user, "guides.votes", map[string]any{"id": a.ID, "votes": v, "mine": a.Dir})
		return nil
	})
	ui.Handle("guides.fav", func(user int64, args json.RawMessage) error {
		var a struct {
			ID     string `json:"id"`
			On     bool   `json:"on"`
			Shaper string `json:"shaper"`
		}
		if json.Unmarshal(args, &a) != nil {
			return fail(user, "guides.fav", errors.New("bad arguments"))
		}
		if err := s.Fav(user, a.ID, a.On); err != nil {
			return fail(user, "guides.fav", err)
		}
		return sendList(user, listArgs{Shaper: a.Shaper, List: "fav"})
	})
	matchCall := func(user int64, shaper, role string) error {
		// the match host's report of the player's Shaper wins; the shop's own guess is the fallback (Amom)
		if s.CurrentShaper != nil {
			if cur, ok := s.CurrentShaper(user); ok {
				shaper = cur
			}
		}
		role = s.roleNow(user, role)
		st, err := s.Match(user, shaper, role)
		if err != nil {
			return fail(user, "guides.match", err)
		}
		ui.Send(user, "guides.match", st)
		return nil
	}
	pinnedCall := func(user int64, shaper string) error {
		if s.CurrentShaper != nil {
			if cur, ok := s.CurrentShaper(user); ok {
				shaper = cur
			}
		}
		p, err := s.PinnedOf(user, shaper, s.roleNow(user, ""))
		if err != nil {
			return fail(user, "guides.pinned", err)
		}
		ui.Send(user, "guides.pinned", p)
		return nil
	}
	ui.Handle("guides.pinned", func(user int64, args json.RawMessage) error {
		var a struct {
			Shaper string `json:"shaper"`
		}
		if json.Unmarshal(args, &a) != nil {
			return fail(user, "guides.pinned", errors.New("bad arguments"))
		}
		return pinnedCall(user, a.Shaper)
	})
	ui.Handle("guides.pin", func(user int64, args json.RawMessage) error {
		var a struct {
			Shaper string `json:"shaper"`
			ID     string `json:"id"`
		}
		if json.Unmarshal(args, &a) != nil {
			return fail(user, "guides.pin", errors.New("bad arguments"))
		}
		if err := s.Pin(user, a.Shaper, a.ID); err != nil {
			return fail(user, "guides.pin", err)
		}
		if err := matchCall(user, a.Shaper, ""); err != nil {
			return err
		}
		return pinnedCall(user, a.Shaper) // the HUD's guide skill order follows the pin

	})
	ui.Handle("guides.match", func(user int64, args json.RawMessage) error {
		var a struct {
			Shaper string `json:"shaper"`
			Role   string `json:"role"`
		}
		if json.Unmarshal(args, &a) != nil {
			return fail(user, "guides.match", errors.New("bad arguments"))
		}
		return matchCall(user, a.Shaper, a.Role)
	})
	ui.Handle("guides.import", func(user int64, args json.RawMessage) error {
		var a struct {
			Code  string `json:"code"`
			Draft bool   `json:"draft"`
		}
		if json.Unmarshal(args, &a) != nil || len(a.Code) > 600 {
			return fail(user, "guides.import", errors.New("bad arguments"))
		}
		if s.Order == nil {
			return fail(user, "guides.import", errors.New("build codes are off"))
		}
		g, err := DecodeCode(a.Code, s.Order)
		if err != nil {
			return fail(user, "guides.import", err)
		}
		if len(g.Skill) == 0 {
			g.Skill = []string{"Q", "W", "E"}
		}
		if a.Draft {
			ui.Send(user, "guides.draft", map[string]any{"guide": g})
			return nil
		}
		id, err := s.Save(user, g)
		if err != nil {
			return fail(user, "guides.import", err)
		}
		ui.Send(user, "guides.saved", map[string]string{"id": id})
		return sendList(user, listArgs{Shaper: g.Shaper, List: "mine"})
	})
	ui.Handle("guides.policy", func(user int64, _ json.RawMessage) error {
		ui.Send(user, "guides.policy", map[string]any{"public": s.policy(), "canPublish": s.CanPublish(user),
			"moderator": s.moderator(user)})
		return nil
	})
	ui.Handle("guides.hide", func(user int64, args json.RawMessage) error {
		var a struct {
			ID     string `json:"id"`
			Hidden bool   `json:"hidden"`
		}
		if json.Unmarshal(args, &a) != nil {
			return fail(user, "guides.hide", errors.New("bad arguments"))
		}
		if err := s.Hide(user, a.ID, a.Hidden); err != nil {
			return fail(user, "guides.hide", err)
		}
		ui.Send(user, "guides.hidden", map[string]any{"id": a.ID, "hidden": a.Hidden})
		return nil
	})
	ui.Handle("guides.code", func(user int64, args json.RawMessage) error {
		var a struct {
			ID    string `json:"id"`
			Guide *Guide `json:"guide"`
		}
		if json.Unmarshal(args, &a) != nil || s.Order == nil {
			return fail(user, "guides.code", errors.New("bad arguments"))
		}
		var g Guide
		var err error
		if a.Guide != nil {
			a.ID = ""
			g, err = s.Validate(*a.Guide)
		} else {
			g, err = s.Get(user, a.ID)
		}
		if err != nil {
			return fail(user, "guides.code", err)
		}
		code, err := EncodeCode(g, s.Order)
		if err != nil {
			return fail(user, "guides.code", err)
		}
		ui.Send(user, "guides.code", map[string]string{"id": a.ID, "code": code})
		return nil
	})
}

// Levels is the number of levels a guide's skill order covers, and the levels the ultimate is taken at.
const Levels = 18

var ultLevels = map[int]bool{6: true, 11: true, 16: true}

// ValidLevels checks a guide's level order (Guide.Levels): one letter per level 1-18 from Q, W, E and R; R only at
// 6, 11 and 16; no letter more often than its max rank (Q, W, E 5; R 3). With 18 levels that puts R at all three.
func ValidLevels(l string) error {
	if len(l) != Levels {
		return fmt.Errorf("the skill order needs %d levels", Levels)
	}
	n := map[byte]int{}
	for i := 0; i < len(l); i++ {
		c := l[i]
		switch c {
		case 'Q', 'W', 'E':
			if n[c]++; n[c] > 5 {
				return fmt.Errorf("the skill order ranks %c more than 5 times", c)
			}
		case 'R':
			if !ultLevels[i+1] {
				return fmt.Errorf("the ultimate (R) can only be taken at levels 6, 11 and 16, not %d", i+1)
			}
			n[c]++
		default:
			return errors.New("the skill order takes only Q, W, E and R")
		}
	}
	return nil
}

// LevelsFrom works a level order out of a priority (Guide.Skill), the way the HUD does for a guide without
// Levels: levels 1-3 take one rank of each skill in priority order (the game caps ranks by level, so a skill can't
// be maxed from level 1), R at 6, 11 and 16, otherwise the highest-priority skill that can still rank up.
func LevelsFrom(skill []string) string {
	if len(skill) != 3 {
		skill = []string{"Q", "W", "E"}
	}
	n := map[string]int{}
	var b strings.Builder
	for lv := 1; lv <= Levels; lv++ {
		if ultLevels[lv] {
			b.WriteByte('R')
			continue
		}
		if lv <= 3 {
			n[skill[lv-1]]++
			b.WriteString(skill[lv-1])
			continue
		}
		for _, k := range skill {
			if n[k] < 5 {
				n[k]++
				b.WriteString(k)
				break
			}
		}
	}
	return b.String()
}

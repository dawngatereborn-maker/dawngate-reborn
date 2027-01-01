// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 the OpenDawngateServer contributors.

// Package hudstate relays the HUD rework's live match data to the HUD movies over the UI channel
// (client_ui/hud: HudTeam, HudScore; HUD-REWORK-SPEC.md, phase 2).
//
//   - hud.allies {mates: [{slot, left, max}]}: the exact ult cooldowns of your teammates. Amom's HudInfoPing (UIRuntime)
//     already syncs them over silent team messages; it reports them here with the call hud.allies.report and the
//     server sends them to the same player's other connections (HudTeam in TeamPanel.gfx has its own).
//   - hud.enemies {enemies: [{slot, left, max}]}: enemy ult seconds, left -1 when the player's team did NOT see the
//     cast. Only the match host's dgsim knows fog of war: it decides per team at cast time and the server forwards
//     its result with Publish. Nothing unseen may ever reach a client.
//   - hud.wells {wells: [{team, unlock}]}: seconds until each relocked Spirit Well opens (240 s after a capture). The
//     central server doesn't simulate the match: dgsim reads the wells and the server forwards them with Publish.
//   - hud.board {vim, lanes, players}: the Tab scoreboard's facts only the match host knows (Board), sent the same way.
//
// A HUD movie calls hud.subscribe {panel: allies|enemies|wells|board} at each hello and gets the last state again, so a
// movie that (re)connects mid-match is right at once. Forget drops a player's state at the match's end.
package hudstate

import (
	"encoding/json"
	"errors"
	"strconv"
	"sync"
	"time"

	"dawngate/server/internal/uichannel"
)

// UI is what the hub needs of the UI channel (uichannel.Server).
type UI interface {
	Handle(call string, h uichannel.Handler)
	Send(user int64, event string, data any) bool
}

// Ult is one portrait's ult: Slot is the portrait (TeamPanel mcTeamMate0-3, EnemyTeamPanel mcEnemy0-4), Left the
// seconds to ready (0 ready, -1 not seen: enemies only), Max the full cooldown (0 unknown).
type Ult struct {
	Slot int     `json:"slot"`
	Left float64 `json:"left"`
	Max  float64 `json:"max"`
}

// Well is one Spirit Well's lock: Team "blue" or "red" (the crest's sides), Unlock the seconds until it opens.
type Well struct {
	Team   string  `json:"team"`
	Unlock float64 `json:"unlock"`
}

// Allies, Enemies and Wells are the events' bodies.
type Allies struct {
	Mates []Ult `json:"mates"`
}

type Enemies struct {
	Enemies []Ult `json:"enemies"`
}

type Wells struct {
	Wells []Well `json:"wells"`
}

// Board is the Tab scoreboard's part from the match host (client_ui/hud HudBoard): Vim and each of the three Lanes (top,
// bottom, hunters) are [blue, red], null when not known.
type Board struct {
	Vim     []int64       `json:"vim"`
	Lanes   [][]int64     `json:"lanes"`
	Players []BoardPlayer `json:"players"`
}

// BoardPlayer is one row, by its name and Side ("blue", "red"), a bot's by its Shaper (PlayerClass short name): its row
// is named after it ("Vex BOT"). Lane: 0 not known, 1 top, 2 bottom, 3 hunter. Streak and
// Dry (kills since the last death, deaths since the last kill) make the bounty; Harass is a Tactician's harass vim.
type BoardPlayer struct {
	Name   string `json:"name"`
	Shaper string `json:"shaper,omitempty"`
	Side   string `json:"side"`
	Lane   int64  `json:"lane"`
	Streak int64  `json:"streak"`
	Dry    int64  `json:"dry"`
	Harass int64  `json:"harass"`
}

const (
	maxPlayers      = 10
	maxSlotsAllies  = 4
	maxSlotsEnemies = 5
	maxWells        = 8    // HUDWELLS: the map's well count (the 8C mask holds 8)
	maxSeconds      = 600  // no ult in the game is longer
	maxUnlock       = 1200 // the first 900 s, or 240 s after a capture
)

// Hub keeps each player's last state and sends it.
type Hub struct {
	ui    UI
	mu    sync.Mutex
	last  map[int64]map[string]any // user -> event -> body
	prefs Prefs
	role  func(user int64) string
	load  func(user int64) string
	noted map[int64]notedRole // what Shaper select said last (hud.firstspell {hunter})
	logf  func(format string, args ...any)
}

// notedRole is the role a player had picked in Shaper select: Hunter or another one.
type notedRole struct {
	hunter bool
	at     time.Time
	waits  int // answers "wait" since the last note
}

// notedFor is how long a noted role counts: from Shaper select to the match's start, a slow load included.
const notedFor = 20 * time.Minute

// waitsLogged is how many "wait" answers in a row (one each 3 s) are worth a line in the log.
const waitsLogged = 5

// Prefs keeps a player's HUD settings on the server (the account's settings): the HUD's own Settings rows live in
// the front end's Options screen, which can't reach the match's HUD movies, so both ask the server.
type Prefs interface {
	HudPref(user int64, key string) string
	SetHudPref(user int64, key, value string) error
}

// The HUD settings on the channel: hud.prefs {} answers hud.prefs {portraits, map, vanquish, clicklevel};
// hud.prefs.set with one of them stores it and answers the same. map is the minimap's size in per cent of the HUD's (70 to 150, 100 by default). portraits is "top" (the default: both teams by the crest) or "sides" (the live client's
// places: allies on the left edge, enemies on the right).
const (
	PrefPortraits    = "portraits"
	PortraitsTop     = "top"
	PortraitsSides   = "sides"
	SettingPortraits = "DGHudPortraits" // the account setting
	PrefMap          = "map"
	SettingMap       = "DGHudMapSize" // the account setting
	mapMin, mapMax   = 70, 150
	// PrefVanquish is whether Vanquish is picked as the first spell when the player starts a match as a Hunter: "" (never
	// answered: Shaper select asks once), "yes" or "no". hud.prefs.set {vanquish} stores it (Shaper select, Options).
	PrefVanquish    = "vanquish"
	SettingVanquish = "DGHunterVanquish" // the account setting
	eventPrefs      = "hud.prefs"
	eventFirstSpell = "hud.firstspell"
	eventLoadout    = "hud.loadout"
	// PrefClickLevel is whether a click on an ability levels it up while it has its "+": "off" (the default) or "on".
	// hud.prefs.set {clicklevel: bool} stores it. The bar has its own event for it, hud.clicklevel {on}, because a HUD
	// movie keeps one handler per event and the team portraits have hud.prefs.
	PrefClickLevel    = "clicklevel"
	SettingClickLevel = "DGClickLevel" // the account setting
	eventClickLevel   = "hud.clicklevel"
)

// UsePrefs gives the hub its settings store; without one hud.prefs answers the defaults and hud.prefs.set fails.
func (h *Hub) UsePrefs(p Prefs) {
	h.mu.Lock()
	h.prefs = p
	h.mu.Unlock()
}

// UseRole gives the hub the role a player plays in their match ("Hunter", "" when it isn't known yet), which
// hud.firstspell needs.
func (h *Hub) UseRole(role func(user int64) string) {
	h.mu.Lock()
	h.role = role
	h.mu.Unlock()
}

// UseLoadout gives the hub the name of the loadout a player locked in for their match ("" when it isn't known), for
// hud.loadout.
func (h *Hub) UseLoadout(loadout func(user int64) string) {
	h.mu.Lock()
	h.load = loadout
	h.mu.Unlock()
}

// UseLog gives the hub the server's log.
func (h *Hub) UseLog(logf func(format string, args ...any)) {
	h.mu.Lock()
	h.logf = logf
	h.mu.Unlock()
}

// note keeps the role picked in Shaper select. An older match host reports the Shaper without the role, so this is all
// the server has then. It only decides what the player's own client picks for them, so their word is enough.
func (h *Hub) note(user int64, hunter bool) {
	h.mu.Lock()
	defer h.mu.Unlock()
	now := time.Now()
	for u, n := range h.noted {
		if now.Sub(n.at) > notedFor {
			delete(h.noted, u)
		}
	}
	h.noted[user] = notedRole{hunter: hunter, at: now}
}

// FirstSpell is hud.firstspell's answer: the spell the ability bar picks at the match's start ("vanquish" or ""), or
// Wait when the player wants it as a Hunter but the match host hasn't reported their role yet.
type FirstSpell struct {
	Spell string `json:"spell"`
	Wait  bool   `json:"wait,omitempty"`
}

func (h *Hub) firstSpellOf(user int64) FirstSpell {
	if h.prefsOf(user)[PrefVanquish] != "yes" {
		return FirstSpell{}
	}
	h.mu.Lock()
	role := h.role
	h.mu.Unlock()
	if role == nil {
		return FirstSpell{}
	}
	switch role(user) {
	case "Hunter":
		return FirstSpell{Spell: PrefVanquish}
	case "":
		return h.firstSpellNoted(user)
	}
	return FirstSpell{}
}

// firstSpellNoted answers by the noted role while the match host hasn't reported one.
func (h *Hub) firstSpellNoted(user int64) FirstSpell {
	h.mu.Lock()
	defer h.mu.Unlock()
	n := h.noted[user]
	if !n.at.IsZero() && time.Since(n.at) <= notedFor {
		if n.hunter {
			return FirstSpell{Spell: PrefVanquish}
		}
		return FirstSpell{}
	}
	n.waits++
	h.noted[user] = notedRole{waits: n.waits}
	if n.waits == waitsLogged && h.logf != nil {
		h.logf("hud.firstspell: user %d wants Vanquish as a Hunter, but no role is known: not from the match host, not from Shaper select", user)
	}
	return FirstSpell{Wait: true}
}

func (h *Hub) prefsOf(user int64) map[string]string {
	h.mu.Lock()
	p := h.prefs
	h.mu.Unlock()
	v := PortraitsTop
	if p != nil && p.HudPref(user, SettingPortraits) == PortraitsSides {
		v = PortraitsSides
	}
	size := "100"
	if p != nil {
		if n, err := strconv.Atoi(p.HudPref(user, SettingMap)); err == nil && n >= mapMin && n <= mapMax {
			size = strconv.Itoa(n)
		}
	}
	first := ""
	if p != nil {
		if s := p.HudPref(user, SettingVanquish); s == "yes" || s == "no" {
			first = s
		}
	}
	click := "off"
	if h.clickLevel(user) {
		click = "on"
	}
	return map[string]string{PrefPortraits: v, PrefMap: size, PrefVanquish: first, PrefClickLevel: click}
}

func (h *Hub) clickLevel(user int64) bool {
	h.mu.Lock()
	p := h.prefs
	h.mu.Unlock()
	return p != nil && p.HudPref(user, SettingClickLevel) == "on"
}

func New() *Hub {
	return &Hub{last: map[int64]map[string]any{}, noted: map[int64]notedRole{}}
}

var errBad = errors.New("bad arguments")

// Attach registers hud.subscribe and hud.allies.report on the channel.
func (h *Hub) Attach(ui UI) {
	h.ui = ui
	ui.Handle("hud.subscribe", func(user int64, args json.RawMessage) error {
		var a struct {
			Panel string `json:"panel"`
		}
		if json.Unmarshal(args, &a) != nil {
			return errBad
		}
		ev := map[string]string{"allies": "hud.allies", "enemies": "hud.enemies", "wells": "hud.wells", "board": "hud.board"}[a.Panel]
		if ev == "" {
			return errBad
		}
		h.mu.Lock()
		body, ok := h.last[user][ev]
		h.mu.Unlock()
		if ok {
			ui.Send(user, ev, body)
		}
		return nil
	})
	ui.Handle("hud.prefs", func(user int64, args json.RawMessage) error {
		ui.Send(user, eventPrefs, h.prefsOf(user))
		return nil
	})
	ui.Handle(eventClickLevel, func(user int64, args json.RawMessage) error {
		ui.Send(user, eventClickLevel, map[string]bool{"on": h.clickLevel(user)})
		return nil
	})
	ui.Handle("hud.prefs.set", func(user int64, args json.RawMessage) error {
		var a struct {
			Portraits  *string `json:"portraits"`
			Map        *int    `json:"map"`
			Vanquish   *string `json:"vanquish"`
			ClickLevel *bool   `json:"clicklevel"`
		}
		if json.Unmarshal(args, &a) != nil {
			return errBad
		}
		given := 0
		for _, is := range []bool{a.Portraits != nil, a.Map != nil, a.Vanquish != nil, a.ClickLevel != nil} {
			if is {
				given++
			}
		}
		if given != 1 ||
			(a.Vanquish != nil && *a.Vanquish != "yes" && *a.Vanquish != "no") ||
			(a.Portraits != nil && *a.Portraits != PortraitsTop && *a.Portraits != PortraitsSides) ||
			(a.Map != nil && (*a.Map < mapMin || *a.Map > mapMax)) {
			return errBad
		}
		key, value := SettingPortraits, ""
		switch {
		case a.Portraits != nil:
			value = *a.Portraits
		case a.Map != nil:
			key, value = SettingMap, strconv.Itoa(*a.Map)
		case a.Vanquish != nil:
			key, value = SettingVanquish, *a.Vanquish
		case *a.ClickLevel:
			key, value = SettingClickLevel, "on"
		default:
			key, value = SettingClickLevel, "off"
		}
		h.mu.Lock()
		p := h.prefs
		h.mu.Unlock()
		if p == nil {
			return errors.New("no settings store")
		}
		if err := p.SetHudPref(user, key, value); err != nil {
			return err
		}
		ui.Send(user, eventPrefs, h.prefsOf(user))
		if a.ClickLevel != nil {
			ui.Send(user, eventClickLevel, map[string]bool{"on": *a.ClickLevel}) // the match, if one runs, follows at once
		}
		return nil
	})
	// {} asks (the ability bar); {hunter: true|false} is Shaper select saying which role is picked, answered the same
	ui.Handle("hud.firstspell", func(user int64, args json.RawMessage) error {
		var a struct {
			Hunter *bool `json:"hunter"`
		}
		if json.Unmarshal(args, &a) != nil {
			return errBad
		}
		if a.Hunter != nil {
			h.note(user, *a.Hunter)
		}
		ui.Send(user, eventFirstSpell, h.firstSpellOf(user))
		return nil
	})
	// the name of the player's own loadout, for the hover of the HUD's loadout icon; "" while the match host hasn't said
	ui.Handle(eventLoadout, func(user int64, _ json.RawMessage) error {
		h.mu.Lock()
		load := h.load
		h.mu.Unlock()
		name := ""
		if load != nil {
			name = load(user)
		}
		ui.Send(user, eventLoadout, map[string]string{"name": name})
		return nil
	})
	ui.Handle("hud.allies.report", func(user int64, args json.RawMessage) error {
		var a Allies
		if json.Unmarshal(args, &a) != nil || !validUlts(a.Mates, maxSlotsAllies, false) {
			return errBad
		}
		h.set(user, "hud.allies", a)
		ui.Send(user, "hud.allies", a)
		return nil
	})
}

// Publish sends match-host data (hud.enemies for one team's players, hud.wells and hud.board for everyone in the match) and keeps
// it for hud.subscribe. body must be Enemies, Wells or Board; anything else, or anything out of range, is refused.
func (h *Hub) Publish(users []int64, body any) error {
	var ev string
	switch b := body.(type) {
	case Enemies:
		if !validUlts(b.Enemies, maxSlotsEnemies, true) {
			return errBad
		}
		ev = "hud.enemies"
	case Wells:
		if len(b.Wells) > maxWells {
			return errBad
		}
		for _, w := range b.Wells {
			if (w.Team != "blue" && w.Team != "red") || w.Unlock < 0 || w.Unlock > maxUnlock {
				return errBad
			}
		}
		ev = "hud.wells"
	case Board:
		if !validBoard(b) {
			return errBad
		}
		ev = "hud.board"
	default:
		return errBad
	}
	for _, u := range users {
		h.set(u, ev, body)
		if h.ui != nil {
			h.ui.Send(u, ev, body)
		}
	}
	return nil
}

// Forget drops users' state (their match ended).
func (h *Hub) Forget(users ...int64) {
	h.mu.Lock()
	defer h.mu.Unlock()
	for _, u := range users {
		delete(h.last, u)
	}
}

func (h *Hub) set(user int64, ev string, body any) {
	h.mu.Lock()
	defer h.mu.Unlock()
	m := h.last[user]
	if m == nil {
		m = map[string]any{}
		h.last[user] = m
	}
	m[ev] = body
}

func validBoard(b Board) bool {
	pair := func(p []int64) bool { return p == nil || (len(p) == 2 && p[0] >= 0 && p[1] >= 0) }
	if !pair(b.Vim) || len(b.Players) > maxPlayers || (len(b.Lanes) != 0 && len(b.Lanes) != 3) {
		return false
	}
	for _, l := range b.Lanes {
		if !pair(l) {
			return false
		}
	}
	for _, p := range b.Players {
		if p.Name == "" || (p.Side != "blue" && p.Side != "red") || p.Lane < 0 || p.Lane > 3 || p.Streak < 0 || p.Dry < 0 ||
			p.Harass < 0 {
			return false
		}
	}
	return true
}

func validUlts(list []Ult, slots int, unseen bool) bool {
	if len(list) > slots {
		return false
	}
	seen := map[int]bool{}
	for _, u := range list {
		if u.Slot < 0 || u.Slot >= slots || seen[u.Slot] || u.Max < 0 || u.Max > maxSeconds || u.Left > maxSeconds {
			return false
		}
		if u.Left < 0 && !(unseen && u.Left == -1) {
			return false
		}
		seen[u.Slot] = true
	}
	return true
}

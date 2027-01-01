// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 the OpenDawngateServer contributors.

package dgserver

import (
	"encoding/json"
	"strings"
	"time"

	"dawngate/server/internal/blaze"
	"dawngate/server/internal/content"
	"dawngate/server/internal/guides"
	"dawngate/server/internal/logging"
	"dawngate/server/internal/setup/moviepatch"
	"dawngate/server/internal/store"
	"dawngate/server/internal/uichannel"
)

// Server settings for the guides' people (comma-separated persona names; admins count as both).
const (
	settingGuideWriters    = "guides.writers"
	settingGuideModerators = "guides.moderators"
)

// wireGuides serves the community item guides on the UI channel (SHOPGUIDES): the Collection's guide editor before
// the match, the shop's Guides tab in it. The catalog is the item list the Collection gets (moviepatch.ItemList, the
// same dgitems.json), the rows live in the account store (migration 13), the player's Shaper comes from the match
// host's reportGMSUpdate (blaze MatchShaper). Without content (no item list) the guides stay off.
func wireGuides(cfg config, bz *blaze.Server, ui *uichannel.Server, st *store.Store, cont *content.Content, log *logging.Log) {
	if cont == nil || len(cont.MatchItems) == 0 {
		log.Logf("stub", "guides: off (no content: the item list comes from the game data)")
		return
	}
	cat, err := guides.ParseItemList(string(moviepatch.ItemList(cont, false)))
	if err != nil {
		log.Logf("stub", "guides: off (%v)", err)
		return
	}
	cat.NameOf = bz.PersonaName
	cat.FriendsOf = bz.AreFriends
	gs := guides.New(cat)
	gs.Order = cat.Order
	gs.CurrentShaper = bz.MatchShaper
	gs.CurrentRole = bz.MatchRole
	gs.Public = cfg.guidesPublic
	gs.Writer = func(p int64) bool { return bz.IsAdminPersona(p) || bz.PersonaInSetting(p, settingGuideWriters) }
	gs.Moderator = func(p int64) bool { return bz.IsAdminPersona(p) || bz.PersonaInSetting(p, settingGuideModerators) }
	n := 0
	if st != nil {
		for _, f := range []struct{ key, value string }{{settingGuideWriters, cfg.guidesWriters}, {settingGuideModerators, cfg.guidesModerators}} {
			if v := guideNames(f.value); v != "" {
				if v == "-" {
					v = ""
				}
				if err := st.SetSetting(f.key, v, time.Now()); err != nil {
					log.Logf("stub", "guides: setting %s: %v", f.key, err)
				}
			}
		}
		d, err := st.LoadGuides()
		if err != nil {
			log.Logf("stub", "guides: off (the store's guides: %v)", err)
			return
		}
		loaded, favs, pins := guideRows(d)
		loaded = append(loaded, seedGuides(cfg, gs, cat, st, loaded, bz.PersonaID, time.Now(), log)...)
		gs.Load(loaded, favs, pins)
		gs.Persist = storeGuides{st}
		n = len(loaded)
	}
	gs.Attach(ui)
	log.Logf("stub", "guides: on, %d stored, public guides %s (--guides-public), %d items", n, gs.Public, len(cat.Order))
}

// guideRows turns the store's rows into the service's (a row whose body doesn't parse is skipped).
func guideRows(d store.GuideData) ([]guides.Loaded, map[int64][]string, map[int64]map[string]string) {
	votes := map[string]map[int64]int{}
	for _, v := range d.Votes {
		if votes[v.Guide] == nil {
			votes[v.Guide] = map[int64]int{}
		}
		votes[v.Guide][v.Voter] = v.Dir
	}
	var out []guides.Loaded
	for _, r := range d.Guides {
		var g guides.Guide
		if json.Unmarshal([]byte(r.Body), &g) != nil {
			continue
		}
		g.ID, g.Shaper, g.Role, g.Vis, g.Updated = r.ID, r.Shaper, r.Role, r.Vis, r.Updated
		out = append(out, guides.Loaded{Guide: g, Owner: r.Owner, Hidden: r.Hidden, Votes: votes[r.ID]})
	}
	favs := map[int64][]string{}
	for _, f := range d.Favs {
		favs[f.Persona] = append(favs[f.Persona], f.Guide)
	}
	pins := map[int64]map[string]string{}
	for _, p := range d.Pins {
		if pins[p.Persona] == nil {
			pins[p.Persona] = map[string]string{}
		}
		pins[p.Persona][p.Shaper] = p.Guide
	}
	return out, favs, pins
}

// storeGuides is guides.Persist over the account store.
type storeGuides struct{ st *store.Store }

func (s storeGuides) PutGuide(g guides.Guide, owner int64) error {
	body, err := json.Marshal(g)
	if err != nil {
		return err
	}
	return s.st.PutGuide(store.GuideRow{ID: g.ID, Owner: owner, Shaper: g.Shaper, Role: g.Role, Vis: g.Vis, Body: string(body),
		Votes: g.Votes, Updated: g.Updated})
}
func (s storeGuides) DeleteGuide(id string) error { return s.st.DeleteGuide(id) }
func (s storeGuides) SetVote(id string, voter int64, dir int) (int, error) {
	return s.st.SetGuideVote(id, voter, dir)
}
func (s storeGuides) SetFav(user int64, id string, on bool) error {
	return s.st.SetGuideFav(user, id, on)
}
func (s storeGuides) SetPin(user int64, shaper, id string) error {
	return s.st.SetGuidePin(user, shaper, id)
}
func (s storeGuides) SetHidden(id string, hidden bool) error { return s.st.SetGuideHidden(id, hidden) }

// nameList is a comma-separated flag value's names.
func nameList(v string) []string {
	return strings.FieldsFunc(guideNames(v), func(r rune) bool { return r == ',' })
}

// guideNames tidies a --guides-writers / --guides-moderators value: names trimmed, empty ones dropped; "-" stays "-"
// (clear the setting), "" means the flag wasn't given.
func guideNames(v string) string {
	v = strings.TrimSpace(v)
	if v == "" || v == "-" {
		return v
	}
	var out []string
	for _, n := range strings.Split(v, ",") {
		if n = strings.TrimSpace(n); n != "" {
			out = append(out, n)
		}
	}
	if len(out) == 0 {
		return ""
	}
	return strings.Join(out, ",")
}

// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 the OpenDawngateServer contributors.

package dgserver

import (
	"crypto/sha256"
	_ "embed"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"os"
	"sort"
	"strings"
	"time"

	"dawngate/server/internal/guides"
	"dawngate/server/internal/logging"
	"dawngate/server/internal/store"
)

// The project's own guides (Decade's text guides, re/scripts/guide_seed.py): one public guide per Shaper and role,
// which the shop's Guides tab and the Collection list from the first start on.
//
//go:embed guideseed/decade.json
var decadeGuides []byte

// settingGuidesSeeded lists the seed guides already added ("Shaper/Role/Title", one a line), so a seed guide its
// author deleted doesn't come back at the next start.
const settingGuidesSeeded = "guides.seeded"

// settingGuidesContent holds what each seed guide was stored as (JSON, seedKey -> seedRecord). A newer build's seed
// replaces a stored guide only while it still is what a seed made it: one its author edited stays theirs.
const settingGuidesContent = "guides.seed.content"

// firstSeed are the guides of the first seed (v1.1.8), which kept no record: seedHash of each.
var firstSeed = map[string]bool{
	"76ed7bdd43c065bf": true, // TidalQueen/Tactician/Burst mage
	"bad1c94d5c9317ee": true, // Dancer/Gladiator/Lane mage
	"e1a64ea24afa58f2": true, // Dancer/Hunter/Jungle mage
	"08827f0156434ccc": true, // Enforcer/Hunter/Early game brawler
	"60cb2d7d44cc1ad0": true, // Warden/Tactician/Roaming flipper
	"cb1bfa1671b1f045": true, // Desecrator/Gladiator/Power stacking mage
	"09ed23fd362c535f": true, // Desecrator/Hunter/Scaling mage
	"20fc06c982448f11": true, // Dreamer/Tactician/Protective utility
	"5dcc180bc93ae4a2": true, // Golem/Gladiator/On-hit or caster carry
	"06449f03817e7349": true, // Golem/Hunter/Melee/ranged assassin
	"86bf04cb9b19d2aa": true, // Golem/Tactician/On-hit lane harasser
	"a1572c358ef59b1b": true, // Alpha/Gladiator/High-risk fighter
	"f833aea1f9f501bf": true, // HuTank/Hunter/Tank initiator
	"8ca9297709733f84": true, // Survivor/Hunter/High mobility assassin
	"ea25864a63a9ed54": true, // Raider/Hunter/Debuff bruiser
	"6e5f0299b842d7d3": true, // Savage/Gladiator/Haste ADC
	"6268ebb67fab32bd": true, // ShadowAssassin/Hunter/Bruiser assassin
	"00aada17b982f66d": true, // KingOfMasks/Tactician/Utility mage
	"ec7235277a574beb": true, // Druid/Tactician/Hard engage tank
	"2624ac752298e04c": true, // Doll/Tactician/Slippery aura support
	"bf46d305a45bac14": true, // Otter/Hunter/On-hit brawler
	"88d8c15f74bc086e": true, // Artificer/Hunter/Brawler
	"a7fc8518264979f3": true, // Sculptor/Tactician/Tanky lane bully
	"21917436c8950bb7": true, // SnowQueen/Tactician/Burst mage
	"1c8f1c7be3ac650d": true, // Penitent/Hunter/Sustain bruiser
	"da82a5cc8e7f309b": true, // SkyCaptain/Tactician/On-hit support carry
	"a5948b4aceb12867": true, // Gunman/Gladiator/Haste/crit carry
	"228b578dfabb3bbb": true, // Creature/Gladiator/Hyper-scaling on-hit
	"47a6dae9b77bc7fa": true, // DeepOne/Hunter/High skill melee assassin
	"0f86c08e57843e33": true, // BloodMage/Tactician/Lane bully, pick support
	"816ae347e88cba1b": true, // WarlockKnight/Hunter/Sustain bruiser
	"0443d514f4186578": true, // LoreMaster/Tactician/Auto-attack poke and picks
}

type seedRecord struct {
	ID   string `json:"id"`
	Hash string `json:"hash"`
}

// seedGuide is a guide of the seed file. Was is its title in an older seed: the stored guide is renamed, not added
// beside it.
type seedGuide struct {
	guides.Guide
	Was string `json:"was"`
}

// seedGuides brings the seed guides (--guides-seed: "" the project's, "-" none, else a JSON file of the same form)
// into the store as public guides of the persona --guides-seed-author names. A new one is added once and returned for
// the service's Load; one an older seed stored is updated in place, in loaded too, with its id, votes, pins and
// favourites, unless its author edited it since. No other guide is touched. A seed guide the catalog doesn't know an
// item or spell of keeps the rest; one that doesn't validate is skipped. Without the author's persona nothing happens
// (it is tried again at every start). The ids of the seed's guides go to gs.Recommended, in the seed's order:
// a Shaper's first one there is what the shop opens on while the role isn't known.
func seedGuides(cfg config, gs *guides.Service, cat *guides.ListCatalog, st *store.Store, loaded []guides.Loaded,
	personaID func(string) (int64, bool), now time.Time, log *logging.Log) []guides.Loaded {
	if cfg.guidesSeed == "-" {
		return nil
	}
	data := decadeGuides
	if cfg.guidesSeed != "" {
		b, err := os.ReadFile(cfg.guidesSeed)
		if err != nil {
			log.Logf("stub", "guides: seed: %v", err)
			return nil
		}
		data = b
	}
	var seed []seedGuide
	if err := json.Unmarshal(data, &seed); err != nil {
		log.Logf("stub", "guides: seed: %v", err)
		return nil
	}
	author := strings.TrimSpace(cfg.guidesSeedAuthor)
	if author == "" {
		author = "Decade"
	}
	owner, ok := personaID(author)
	if !ok {
		log.Logf("stub", "guides: seed: no persona %q yet, %d seed guides wait for it (--guides-seed-author)", author, len(seed))
		return nil
	}
	done := map[string]bool{}
	records := map[string]seedRecord{}
	var seededAt int64
	if st != nil {
		if v, at, found, err := st.Setting(settingGuidesSeeded); err == nil && found {
			seededAt = at.Unix()
			for _, k := range strings.Split(v, "\n") {
				done[k] = true
			}
		}
		if v, _, found, err := st.Setting(settingGuidesContent); err == nil && found {
			if err := json.Unmarshal([]byte(v), &records); err != nil {
				log.Logf("stub", "guides: seed: setting %s: %v", settingGuidesContent, err)
				return nil // without it an edited guide can't be told from a seeded one
			}
		}
	}
	next := 0
	byID, byKey := map[string]int{}, map[string]int{}
	for i, l := range loaded {
		var n int
		if _, err := fmt.Sscanf(l.Guide.ID, "g%d", &n); err == nil && n > next {
			next = n
		}
		if l.Owner == owner {
			byID[l.Guide.ID] = i
			if _, twice := byKey[seedKey(l.Guide)]; !twice {
				byKey[seedKey(l.Guide)] = i
			}
		}
	}
	// the stored guide of a seed key, and whether it is as a seed left it
	stored := func(k string) (i int, seeded, found bool) {
		if r, ok := records[k]; ok {
			i, found = byID[r.ID]
			return i, found && seedHash(loaded[i].Guide) == r.Hash, found
		}
		if i, found = byKey[k]; !found {
			return 0, false, false
		}
		// seeded by a build that kept no record: all in one go, at the moment the setting was written
		return i, loaded[i].Guide.Updated == seededAt || firstSeed[seedHash(loaded[i].Guide)], true
	}
	var out []guides.Loaded
	added, updated, kept, changed := 0, 0, 0, false
	place := 0 // the seed guide at hand, from 1
	recommend := func(id string) {
		if gs.Recommended == nil {
			gs.Recommended = map[string]int{}
		}
		gs.Recommended[id] = place
	}
	put := func(k string, v guides.Guide) bool {
		if st != nil {
			if err := (storeGuides{st}).PutGuide(v, owner); err != nil {
				log.Logf("stub", "guides: seed %s: %v", k, err)
				return false
			}
		}
		records[k] = seedRecord{ID: v.ID, Hash: seedHash(v)}
		done[k], changed = true, true
		recommend(v.ID)
		return true
	}
	for n, sg := range seed {
		place = n + 1
		k := seedKey(sg.Guide)
		g := known(sg.Guide, cat)
		g.Vis = guides.Public
		v, err := gs.Validate(g)
		if err != nil {
			log.Logf("stub", "guides: seed %s: %v", k, err)
			continue
		}
		at := k // the key it is stored under
		i, seeded, found := stored(k)
		if !found && sg.Was != "" {
			old := sg.Guide
			old.Title = sg.Was
			if was := seedKey(old); done[was] && !done[k] {
				at = was
				i, seeded, found = stored(was)
			}
		}
		switch {
		case found && !seeded: // its author's now
			recommend(loaded[i].Guide.ID)
			if !done[at] {
				done[at], changed = true, true
			}
			if at != k {
				continue
			}
			if seedHash(loaded[i].Guide) != seedHash(v) {
				kept++
			}
		case found:
			cur := loaded[i].Guide
			if at == k && seedHash(cur) == seedHash(v) {
				if _, ok := records[k]; !ok {
					records[k], changed = seedRecord{ID: cur.ID, Hash: seedHash(cur)}, true
				}
				recommend(cur.ID)
				continue
			}
			v.ID, v.Author, v.Votes, v.Updated = cur.ID, author, cur.Votes, now.Unix()
			if put(k, v) {
				if at != k {
					delete(records, at)
				}
				loaded[i].Guide = v
				updated++
			}
		case done[at]: // its author deleted it
			if !done[k] {
				done[k], changed = true, true
			}
		default:
			v.ID, v.Author, v.Updated = fmt.Sprintf("g%d", next+1), author, now.Unix()
			if put(k, v) {
				next++
				out = append(out, guides.Loaded{Guide: v, Owner: owner})
				added++
			}
		}
	}
	if st != nil && changed {
		keys := make([]string, 0, len(done))
		for k := range done {
			if k != "" {
				keys = append(keys, k)
			}
		}
		sort.Strings(keys)
		b, _ := json.Marshal(records)
		// the records first: with them the time the list was written no longer counts
		if err := st.SetSetting(settingGuidesContent, string(b), now); err != nil {
			log.Logf("stub", "guides: seed: setting %s: %v", settingGuidesContent, err)
		} else if err := st.SetSetting(settingGuidesSeeded, strings.Join(keys, "\n"), now); err != nil {
			log.Logf("stub", "guides: seed: setting %s: %v", settingGuidesSeeded, err)
		}
	}
	if added+updated+kept > 0 {
		log.Logf("stub", "guides: seed: public guides by %s: %d added, %d updated, %d left as their author edited them",
			author, added, updated, kept)
	}
	return out
}

// seedHash is what a guide says: all its author can edit, without its id, votes and dates.
func seedHash(g guides.Guide) string {
	g.ID, g.Author, g.Votes, g.Updated, g.Badge = "", "", 0, 0, ""
	b, _ := json.Marshal(g)
	h := sha256.Sum256(b)
	return hex.EncodeToString(h[:8])
}

func seedKey(g guides.Guide) string {
	return g.Shaper + "/" + g.Role + "/" + g.Title
}

// known keeps the items and spells the catalog has (a seed made from another item list may name a few it lacks) and
// the sections left with an item.
func known(g guides.Guide, cat *guides.ListCatalog) guides.Guide {
	var secs []guides.Section
	for _, s := range g.Sections {
		var items []guides.Item
		for _, it := range s.Items {
			if cat.Item(it.ID) {
				items = append(items, it)
			}
		}
		if len(items) > 0 {
			s.Items = items
			secs = append(secs, s)
		}
	}
	g.Sections = secs
	var spells []string
	for _, sp := range g.Spells {
		if cat.Spell(sp) {
			spells = append(spells, sp)
		}
	}
	g.Spells = spells
	return g
}

// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 the OpenDawngateServer contributors.

package dgserver

import (
	"encoding/json"
	"io"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"dawngate/server/internal/guides"
	"dawngate/server/internal/logging"
	"dawngate/server/internal/store"
)

// SHOPGUIDES: the project's guides go in once, as the author's public guides, and come back from the store; a seed
// guide its author deleted stays deleted; without the author's persona nothing is added.
func TestGuideSeed(t *testing.T) {
	var seed []seedGuide
	if err := json.Unmarshal(decadeGuides, &seed); err != nil || len(seed) < 28 {
		t.Fatalf("the embedded seed: %d guides, %v", len(seed), err)
	}
	shapers := map[string]bool{}
	list := "dawngate-collitems\t2\n"
	seen, titles := map[string]bool{}, map[string]bool{}
	for _, g := range seed {
		shapers[g.Shaper] = true
		if v, ok := titles[seedKey(g.Guide)]; ok {
			t.Errorf("two seed guides %s (%v)", seedKey(g.Guide), v)
		}
		titles[seedKey(g.Guide)] = true
		if len(g.Sections) > guides.MaxSections {
			t.Errorf("%s: %d sections", seedKey(g.Guide), len(g.Sections))
		}
		for _, s := range g.Sections {
			for _, it := range s.Items {
				if !seen[it.ID] {
					seen[it.ID] = true
					list += "item\t" + it.ID + "\t" + it.ID + "\tlegendary\t0\t\t\n"
				}
			}
		}
	}
	if len(shapers) < 28 {
		t.Errorf("seed covers %d Shapers", len(shapers))
	}
	for _, sp := range []string{"Blink", "Blitz", "Vanquish", "Wither", "Dispel", "Bastion", "Stasis", "Drain", "Tailwind"} {
		list += "item\t" + sp + "\t" + sp + "\tspell\t0\t\t\n"
	}
	cat, err := guides.ParseItemList(list)
	if err != nil {
		t.Fatal(err)
	}
	for _, g := range seed { // "Copy guide code" and back: the import field and guides.import take 600 characters
		if code, err := guides.EncodeCode(g.Guide, cat.Order); err != nil || len(code) > 600 {
			t.Errorf("%s: a build code of %d characters, %v", seedKey(g.Guide), len(code), err)
		}
	}
	st, err := store.Open(filepath.Join(t.TempDir(), "dg.db"))
	if err != nil {
		t.Fatal(err)
	}
	defer st.Close()
	log := logging.New(io.Discard)
	cfg := config{guidesSeedAuthor: "Decade"}
	now := time.Unix(1797800000, 0)
	none := func(string) (int64, bool) { return 0, false }
	gs := guides.New(cat)
	if got := seedGuides(cfg, gs, cat, st, nil, none, now, log); len(got) != 0 {
		t.Fatalf("no author persona: %d added", len(got))
	}
	decade := func(n string) (int64, bool) { return 7, n == "Decade" }
	got := seedGuides(cfg, gs, cat, st, nil, decade, now, log)
	if len(got) != len(seed) {
		t.Fatalf("added %d of %d", len(got), len(seed))
	}
	for _, l := range got {
		if l.Owner != 7 || l.Guide.Vis != guides.Public || l.Guide.Author != "Decade" || !strings.HasPrefix(l.Guide.ID, "g") {
			t.Errorf("seed guide %+v", l.Guide)
		}
	}
	// the next start: the store has them, nothing more is added
	d, err := st.LoadGuides()
	if err != nil || len(d.Guides) != len(seed) {
		t.Fatalf("stored %d, %v", len(d.Guides), err)
	}
	loaded, _, _ := guideRows(d)
	if again := seedGuides(cfg, guides.New(cat), cat, st, loaded, decade, now, log); len(again) != 0 {
		t.Errorf("second start added %d", len(again))
	}
	// the author deletes one: it stays deleted
	if err := st.DeleteGuide(loaded[0].Guide.ID); err != nil {
		t.Fatal(err)
	}
	d, _ = st.LoadGuides()
	loaded, _, _ = guideRows(d)
	if again := seedGuides(cfg, guides.New(cat), cat, st, loaded, decade, now, log); len(again) != 0 {
		t.Errorf("a deleted seed guide came back (%d)", len(again))
	}
	// the shop's match lists them for the Shaper
	gs2 := guides.New(cat)
	gs2.Public = guides.PublicOpen
	gs2.Load(loaded, nil, nil)
	m, err := gs2.Match(9, "WarlockKnight", "")
	if err != nil || len(m.Guides) == 0 {
		t.Errorf("match for WarlockKnight: %+v %v", m, err)
	}
	if cfg.guidesSeed = "-"; len(seedGuides(cfg, guides.New(cat), cat, nil, nil, decade, now, log)) != 0 {
		t.Error(`--guides-seed - added guides`)
	}
}

// A server the first seed filled gets the new guides once, in place; what its author edited or deleted, and every
// other player's guide, stays as it is.
func TestGuideSeedUpdate(t *testing.T) {
	list := "dawngate-collitems\t2\nitem\tBlink\tBlink\tspell\t0\t\t\n"
	for _, it := range []string{"Basic_Life", "Basic_Power", "Legendary_Chaos", "Legendary_Rage"} {
		list += "item\t" + it + "\t" + it + "\tlegendary\t0\t\t\n"
	}
	cat, err := guides.ParseItemList(list)
	if err != nil {
		t.Fatal(err)
	}
	st, err := store.Open(filepath.Join(t.TempDir(), "dg.db"))
	if err != nil {
		t.Fatal(err)
	}
	defer st.Close()
	guide := func(role, title, item, was string) seedGuide {
		return seedGuide{Was: was, Guide: guides.Guide{Shaper: "Golem", Role: role, Title: title,
			Sections: []guides.Section{{Title: "Core", Items: []guides.Item{{ID: item}}}}}}
	}
	file := filepath.Join(t.TempDir(), "seed.json")
	cfg := config{guidesSeed: file, guidesSeedAuthor: "Decade"}
	log := logging.New(io.Discard)
	run := func(at int64, seed ...seedGuide) (*guides.Service, map[string]guides.Loaded) {
		t.Helper()
		b, _ := json.Marshal(seed)
		if err := os.WriteFile(file, b, 0o600); err != nil {
			t.Fatal(err)
		}
		d, err := st.LoadGuides()
		if err != nil {
			t.Fatal(err)
		}
		loaded, favs, pins := guideRows(d)
		gs := guides.New(cat)
		loaded = append(loaded, seedGuides(cfg, gs, cat, st, loaded, func(string) (int64, bool) { return 7, true }, time.Unix(at, 0), log)...)
		gs.Load(loaded, favs, pins)
		if d, err = st.LoadGuides(); err != nil {
			t.Fatal(err)
		}
		rows, _, _ := guideRows(d)
		if len(rows) != len(loaded) {
			t.Fatalf("the store has %d guides, the service %d", len(rows), len(loaded))
		}
		out := map[string]guides.Loaded{}
		for i, r := range rows {
			g, err := gs.Get(r.Owner, r.Guide.ID)
			if err != nil || seedHash(g) != seedHash(r.Guide) {
				t.Errorf("the service and the store differ on %+v", rows[i].Guide)
			}
			out[r.Guide.ID] = r
		}
		return gs, out
	}
	_, m := run(1000, guide("Hunter", "Plain", "Basic_Life", ""), guide("Gladiator", "Old name", "Basic_Life", ""),
		guide("Tactician", "Edited", "Basic_Life", ""), guide("Hunter", "Deleted", "Basic_Life", ""))
	if len(m) != 4 {
		t.Fatalf("first seed: %d guides", len(m))
	}
	// the first seed kept no record
	if err := st.SetSetting(settingGuidesContent, "{}", time.Unix(1000, 0)); err != nil {
		t.Fatal(err)
	}
	put := func(id string, owner int64, g seedGuide, at int64) {
		t.Helper()
		g.ID, g.Vis, g.Updated = id, guides.Public, at
		if err := (storeGuides{st}).PutGuide(g.Guide, owner); err != nil {
			t.Fatal(err)
		}
	}
	put("g3", 7, guide("Tactician", "Edited", "Basic_Power", ""), 1500)
	put("g9", 8, guide("Hunter", "Plain", "Basic_Power", ""), 1600) // another player's, of the same name
	put("g10", 7, guide("Hunter", "His own", "Basic_Power", ""), 1700)
	if err := st.DeleteGuide("g4"); err != nil {
		t.Fatal(err)
	}
	if _, err := st.SetGuideVote("g1", 8, 1); err != nil {
		t.Fatal(err)
	}
	if err := st.SetGuidePin(8, "Golem", "g2"); err != nil {
		t.Fatal(err)
	}
	next := []seedGuide{guide("Hunter", "Plain", "Legendary_Chaos", ""), guide("Gladiator", "New name", "Legendary_Chaos", "Old name"),
		guide("Tactician", "Edited", "Legendary_Chaos", ""), guide("Hunter", "Deleted", "Legendary_Chaos", ""),
		guide("Gladiator", "Second", "Legendary_Chaos", "")}
	item := func(id string) string {
		if len(m[id].Guide.Sections) == 0 {
			return "none"
		}
		return m[id].Guide.Sections[0].Items[0].ID
	}
	gs, m := run(2000, next...)
	want := map[string]string{"g1": "Legendary_Chaos", "g2": "Legendary_Chaos", "g3": "Basic_Power", "g9": "Basic_Power",
		"g10": "Basic_Power", "g11": "Legendary_Chaos"}
	check := func(when string) {
		t.Helper()
		if len(m) != len(want) {
			t.Errorf("%s: %d guides, want %d", when, len(m), len(want))
		}
		for id, it := range want {
			if item(id) != it {
				t.Errorf("%s: %s has %s, want %s", when, id, item(id), it)
			}
		}
	}
	check("the update")
	if g := m["g2"].Guide; g.Title != "New name" || m["g11"].Guide.Title != "Second" {
		t.Errorf("titles: %q, %q", g.Title, m["g11"].Guide.Title)
	}
	if len(m["g1"].Votes) != 1 {
		t.Error("the vote is gone")
	}
	if p, err := gs.PinnedOf(8, "Golem", ""); err != nil || p.Guide == nil || p.Guide.ID != "g2" {
		t.Errorf("the pin is gone: %+v %v", p, err)
	}
	if gs.Recommended["g1"] == 0 || gs.Recommended["g2"] == 0 || gs.Recommended["g3"] == 0 || gs.Recommended["g11"] == 0 || len(gs.Recommended) != 4 {
		t.Errorf("recommended: %v", gs.Recommended)
	}
	// again: nothing changes
	if _, m = run(3000, next...); m["g1"].Guide.Updated != 2000 || m["g11"].Guide.Updated != 2000 {
		t.Error("updated twice")
	}
	check("the next start")
	// an edit after the update stays through the next seed; what is untouched follows it
	put("g1", 7, guide("Hunter", "Plain", "Basic_Life", ""), 3500)
	for i := range next {
		next[i].Sections = []guides.Section{{Title: "Core", Items: []guides.Item{{ID: "Legendary_Rage"}}}}
	}
	want["g1"], want["g2"], want["g11"] = "Basic_Life", "Legendary_Rage", "Legendary_Rage"
	_, m = run(4000, next...)
	check("a third seed")
}

// The guides of the first seed are known by what they say, also when the setting's time doesn't tell.
func TestFirstSeedKnown(t *testing.T) {
	if len(firstSeed) != 32 {
		t.Errorf("%d first seed guides", len(firstSeed))
	}
	var seed []seedGuide
	if err := json.Unmarshal(decadeGuides, &seed); err != nil {
		t.Fatal(err)
	}
	was := 0
	for _, g := range seed {
		if firstSeed[seedHash(g.Guide)] {
			t.Errorf("%s is still the first seed's", seedKey(g.Guide))
		}
		if g.Was != "" {
			was++
		}
	}
	if was != 1 {
		t.Errorf("%d renamed guides", was)
	}
}

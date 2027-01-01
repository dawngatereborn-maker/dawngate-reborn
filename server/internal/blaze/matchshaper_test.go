// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 the OpenDawngateServer contributors.

package blaze

import (
	"testing"

	"dawngate/server/internal/content"
	"dawngate/server/internal/gmshost"
)

// SHOPGUIDES: the host's reportGMSUpdate shapers give each human's Shaper to the in-match shop's guides.
func TestMatchShaper(t *testing.T) {
	c := &content.Content{
		Items: []content.Item{
			{CatalogID: 11, Name: "warlockknight", Type: "shaper", ItemType: content.ItemShaper,
				Asset: "WarlockKnight.Noun", Shaper: "PC_WarlockKnight"},
			{CatalogID: 12, Name: "warlockknight_skin2", Type: "shaper skin", ItemType: content.ItemShaperSkin,
				Asset: "WarlockKnight_Skin2.Noun", Shaper: "PC_WarlockKnight"},
		},
		Shapers: []content.Shaper{{Name: "PC_WarlockKnight", CatalogID: 11}, {Name: "PC_Alpha"}},
	}
	if got, ok := c.ClassOfNoun(content.AssetID("WarlockKnight_Skin2.Noun")); !ok || got != "WarlockKnight" {
		t.Errorf("a skin's Noun: %q %v", got, ok)
	}
	if got, ok := c.ClassOfNoun(content.AssetID("PC_Alpha.Noun")); !ok || got != "Alpha" {
		t.Errorf("a Shaper without an item: %q %v", got, ok)
	}
	if _, ok := c.ClassOfNoun(12345); ok {
		t.Error("an unknown Noun matched")
	}

	s := &Server{Content: c}
	hg := &hostedGame{s: s, game: Game{ID: 4}, players: []*hostedPlayer{{p: Player{ID: 7}}, {p: Player{ID: 8}}}}
	s.hosted.add(hg)
	if _, ok := s.MatchShaper(7); ok {
		t.Error("a Shaper before the host reported one")
	}
	hg.noteShapers([]gmshost.ShaperLocked{{User: 7, Noun: int64(content.AssetID("WarlockKnight.Noun"))}, {User: 8, Noun: 99}})
	if got, ok := s.MatchShaper(7); !ok || got != "WarlockKnight" {
		t.Errorf("player 7: %q %v", got, ok)
	}
	if r := s.MatchRole(7); r != "" {
		t.Errorf("a role the host didn't report: %q", r)
	}
	for role, want := range map[int]string{1: "Gladiator", 2: "Tactician", 3: "Hunter", 4: "Predator", 5: ""} {
		hg.noteShapers([]gmshost.ShaperLocked{{User: 7, Noun: int64(content.AssetID("WarlockKnight.Noun")), Role: role}})
		if r := s.MatchRole(7); r != want {
			t.Errorf("role %d: %q, want %q", role, r, want)
		}
	}
	if _, ok := s.MatchShaper(8); ok {
		t.Error("an unknown Noun gave player 8 a Shaper")
	}
	hg.players[0].removed = true
	if _, ok := s.MatchShaper(7); ok {
		t.Error("a player who left the game still has its Shaper")
	}
}

// The host's report also names the loadout page each human locked in: its name then, kept when the page is renamed during
// the match, and told to nobody else.
func TestMatchLoadout(t *testing.T) {
	c := loadFixtureContent(t)
	ts := newTCPServer(t, func(s *Server) {
		s.Content = c
		s.Policy = Policy{Owned: content.OwnStarter}
	})
	addr := attachUI(t, ts)
	a := ts.client("alpha@example.com")
	a.reply(0x81F, CmdBGAGetCompleteData, a.send(0x81F, CmdBGAGetCompleteData, nil))
	ua := uiConnect(t, addr, a)
	save := func(name string) {
		t.Helper()
		ua.call(CallPerkSave, `{"id":1,"name":"`+name+`","shapes":[]}`)
		ua.event(EventPerkSaved)
	}
	save("Standard Duelist")
	s, id := ts.s, a.id
	hg := &hostedGame{s: s, game: Game{ID: 4}, players: []*hostedPlayer{{p: Player{ID: id}}, {p: Player{ID: 8}}}}
	s.hosted.add(hg)
	noun := int64(0)
	for _, it := range c.Items {
		if it.ItemType == content.ItemShaper {
			noun = int64(content.AssetID(it.Asset))
			break
		}
	}
	report := func(page int64) { hg.noteShapers([]gmshost.ShaperLocked{{User: id, Noun: noun, Role: 3, Page: page}}) }
	report(0)
	if n := s.MatchLoadout(id); n != "" {
		t.Errorf("an older host, which reports no page: %q", n)
	}
	report(99)
	if n := s.MatchLoadout(id); n != "" {
		t.Errorf("a page the account doesn't have: %q", n)
	}
	report(1)
	if n := s.MatchLoadout(id); n != "Standard Duelist" {
		t.Errorf("the locked page: %q", n)
	}
	save("Renamed")
	report(1)
	if n := s.MatchLoadout(id); n != "Standard Duelist" {
		t.Errorf("renamed during the match: %q", n)
	}
	if n := s.MatchLoadout(8); n != "" {
		t.Errorf("another player: %q", n)
	}
}

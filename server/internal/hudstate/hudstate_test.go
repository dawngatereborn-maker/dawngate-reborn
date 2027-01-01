// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 the OpenDawngateServer contributors.

package hudstate

import (
	"encoding/json"
	"testing"
	"time"

	"dawngate/server/internal/uichannel"
)

type sent struct {
	user  int64
	event string
	data  any
}

type fakeUI struct {
	h    map[string]uichannel.Handler
	sent []sent
}

func (f *fakeUI) Handle(call string, h uichannel.Handler) { f.h[call] = h }
func (f *fakeUI) Send(user int64, event string, data any) bool {
	f.sent = append(f.sent, sent{user, event, data})
	return true
}

func newHub(t *testing.T) (*Hub, *fakeUI) {
	t.Helper()
	ui := &fakeUI{h: map[string]uichannel.Handler{}}
	h := New()
	h.Attach(ui)
	return h, ui
}

func TestAlliesReportRelaysAndReplays(t *testing.T) {
	_, ui := newHub(t)
	err := ui.h["hud.allies.report"](7, json.RawMessage(`{"mates":[{"slot":0,"left":42.5,"max":110},{"slot":3,"left":0,"max":120}]}`))
	if err != nil || len(ui.sent) != 1 || ui.sent[0].event != "hud.allies" || ui.sent[0].user != 7 {
		t.Fatalf("report: err %v, sent %+v", err, ui.sent)
	}
	if err := ui.h["hud.subscribe"](7, json.RawMessage(`{"panel":"allies"}`)); err != nil || len(ui.sent) != 2 {
		t.Fatalf("subscribe replay: err %v, sent %+v", err, ui.sent)
	}
	// someone else's subscribe gets nothing
	if err := ui.h["hud.subscribe"](8, json.RawMessage(`{"panel":"allies"}`)); err != nil || len(ui.sent) != 2 {
		t.Fatalf("other user got state: %+v", ui.sent)
	}
}

func TestAlliesRefusesBadData(t *testing.T) {
	_, ui := newHub(t)
	for _, bad := range []string{
		`{"mates":[{"slot":4,"left":1,"max":100}]}`,  // no fifth teammate
		`{"mates":[{"slot":0,"left":-1,"max":100}]}`, // "not seen" is for enemies only
		`{"mates":[{"slot":0,"left":900,"max":100}]}`,
		`{"mates":[{"slot":1,"left":1},{"slot":1,"left":2}]}`,
		`{"mates":[{},{},{},{},{}]}`,
		`nope`,
	} {
		if ui.h["hud.allies.report"](7, json.RawMessage(bad)) == nil {
			t.Errorf("accepted %s", bad)
		}
	}
	if len(ui.sent) != 0 {
		t.Fatalf("sent %+v", ui.sent)
	}
}

func TestPublishEnemiesAndWells(t *testing.T) {
	h, ui := newHub(t)
	if err := h.Publish([]int64{1, 2}, Enemies{Enemies: []Ult{{Slot: 0, Left: 80, Max: 100}, {Slot: 4, Left: -1}}}); err != nil {
		t.Fatal(err)
	}
	if err := h.Publish([]int64{1}, Wells{Wells: []Well{{Team: "red", Unlock: 239}}}); err != nil {
		t.Fatal(err)
	}
	if len(ui.sent) != 3 {
		t.Fatalf("sent %+v", ui.sent)
	}
	if h.Publish([]int64{1}, Wells{Wells: []Well{{Team: "green", Unlock: 1}}}) == nil {
		t.Error("accepted a team that isn't blue or red")
	}
	if h.Publish([]int64{1}, Enemies{Enemies: []Ult{{Slot: 0, Left: -2}}}) == nil {
		t.Error("accepted left -2")
	}
	if h.Publish([]int64{1}, Allies{}) == nil {
		t.Error("Publish took hud.allies, which only comes from the player's own client")
	}
	h.Forget(1)
	n := len(ui.sent)
	ui.h["hud.subscribe"](1, json.RawMessage(`{"panel":"wells"}`))
	if len(ui.sent) != n {
		t.Fatal("state kept after Forget")
	}
	ui.h["hud.subscribe"](2, json.RawMessage(`{"panel":"enemies"}`))
	if len(ui.sent) != n+1 {
		t.Fatal("no replay for user 2")
	}
	if ui.h["hud.subscribe"](2, json.RawMessage(`{"panel":"shop"}`)) == nil {
		t.Error("unknown panel accepted")
	}
}

func TestPrefsMap(t *testing.T) {
	h, ui := newHub(t)
	p := fakePrefs{}
	h.UsePrefs(p)
	size := func() string { return ui.sent[len(ui.sent)-1].data.(map[string]string)["map"] }
	if err := ui.h["hud.prefs"](7, json.RawMessage(`{}`)); err != nil || size() != "100" {
		t.Fatalf("default: err %v, sent %+v", err, ui.sent)
	}
	if err := ui.h["hud.prefs.set"](7, json.RawMessage(`{"map":130}`)); err != nil || p[SettingMap] != "130" || size() != "130" {
		t.Fatalf("set: err %v, prefs %v", err, p)
	}
	for _, bad := range []string{`{"map":69}`, `{"map":151}`, `{"map":"big"}`, `{}`, `{"map":100,"portraits":"top"}`} {
		if err := ui.h["hud.prefs.set"](7, json.RawMessage(bad)); err == nil {
			t.Fatalf("%s accepted", bad)
		}
	}
	if p[SettingPortraits] != "" {
		t.Fatal("the map's size changed the portraits")
	}
}

func TestPrefsClickLevel(t *testing.T) {
	h, ui := newHub(t)
	p := fakePrefs{}
	h.UsePrefs(p)
	last := func(back int) any { return ui.sent[len(ui.sent)-1-back].data }
	ask := func(want bool) {
		t.Helper()
		if err := ui.h["hud.clicklevel"](7, json.RawMessage(`{}`)); err != nil || last(0).(map[string]bool)["on"] != want {
			t.Fatalf("hud.clicklevel: err %v, sent %+v, want %v", err, last(0), want)
		}
	}
	ask(false)
	for _, on := range []bool{true, false} {
		word := map[bool]string{true: "on", false: "off"}[on]
		if err := ui.h["hud.prefs.set"](7, json.RawMessage(`{"clicklevel":`+map[bool]string{true: "true", false: "false"}[on]+`}`)); err != nil {
			t.Fatal(err)
		}
		if p[SettingClickLevel] != word || last(1).(map[string]string)["clicklevel"] != word || last(0).(map[string]bool)["on"] != on {
			t.Fatalf("set %v: prefs %v, sent %+v, %+v", on, p, last(1), last(0))
		}
		ask(on)
	}
	for _, bad := range []string{`{"clicklevel":"on"}`, `{"clicklevel":true,"map":100}`, `{"clicklevel":null}`} {
		if ui.h["hud.prefs.set"](7, json.RawMessage(bad)) == nil {
			t.Fatalf("%s accepted", bad)
		}
	}
	if p[SettingPortraits] != "" || p[SettingMap] != "" {
		t.Fatal("another setting changed")
	}
}

type fakePrefs map[string]string

func (f fakePrefs) HudPref(user int64, key string) string { return f[key] }
func (f fakePrefs) SetHudPref(user int64, key, value string) error {
	f[key] = value
	return nil
}

func TestPrefsPortraits(t *testing.T) {
	h, ui := newHub(t)
	// no store: the default, and set fails
	if err := ui.h["hud.prefs"](7, json.RawMessage(`{}`)); err != nil || ui.sent[0].data.(map[string]string)["portraits"] != "top" {
		t.Fatalf("default: err %v, sent %+v", err, ui.sent)
	}
	if err := ui.h["hud.prefs.set"](7, json.RawMessage(`{"portraits":"sides"}`)); err == nil {
		t.Fatal("set without a store worked")
	}
	p := fakePrefs{}
	h.UsePrefs(p)
	if err := ui.h["hud.prefs.set"](7, json.RawMessage(`{"portraits":"sides"}`)); err != nil || p[SettingPortraits] != "sides" {
		t.Fatalf("set: err %v, prefs %v", err, p)
	}
	last := ui.sent[len(ui.sent)-1]
	if last.event != "hud.prefs" || last.data.(map[string]string)["portraits"] != "sides" {
		t.Fatalf("set answer: %+v", last)
	}
	for _, bad := range []string{`{"portraits":"left"}`, `{"portraits":""}`, `[]`} {
		if err := ui.h["hud.prefs.set"](7, json.RawMessage(bad)); err == nil {
			t.Fatalf("%s accepted", bad)
		}
	}
	p[SettingPortraits] = "junk"
	ui.h["hud.prefs"](7, json.RawMessage(`{}`))
	if ui.sent[len(ui.sent)-1].data.(map[string]string)["portraits"] != "top" {
		t.Fatal("a stored junk value wasn't read as top")
	}
}

func TestLoadoutName(t *testing.T) {
	h, ui := newHub(t)
	ask := func(user int64) string {
		t.Helper()
		if err := ui.h["hud.loadout"](user, json.RawMessage(`{}`)); err != nil {
			t.Fatal(err)
		}
		return ui.sent[len(ui.sent)-1].data.(map[string]string)["name"]
	}
	if n := ask(7); n != "" {
		t.Fatalf("a name without a match: %q", n)
	}
	h.UseLoadout(func(user int64) string { return map[int64]string{7: "Standard Duelist"}[user] })
	if a, b := ask(7), ask(8); a != "Standard Duelist" || b != "" {
		t.Fatalf("player 7 %q, player 8 %q", a, b)
	}
}

func TestFirstSpell(t *testing.T) {
	h, ui := newHub(t)
	p := fakePrefs{}
	h.UsePrefs(p)
	role := ""
	h.UseRole(func(int64) string { return role })
	ask := func() FirstSpell {
		t.Helper()
		if err := ui.h["hud.firstspell"](7, json.RawMessage(`{}`)); err != nil {
			t.Fatal(err)
		}
		return ui.sent[len(ui.sent)-1].data.(FirstSpell)
	}
	pref := func() string {
		ui.h["hud.prefs"](7, json.RawMessage(`{}`))
		return ui.sent[len(ui.sent)-1].data.(map[string]string)["vanquish"]
	}
	if role = "Hunter"; pref() != "" || ask() != (FirstSpell{}) {
		t.Fatal("picked without an answer")
	}
	if err := ui.h["hud.prefs.set"](7, json.RawMessage(`{"vanquish":"yes"}`)); err != nil || pref() != "yes" {
		t.Fatalf("yes not kept: %v %v", err, p)
	}
	if ask() != (FirstSpell{Spell: "vanquish"}) {
		t.Fatal("a Hunter who said yes gets nothing")
	}
	if role = ""; ask() != (FirstSpell{Wait: true}) {
		t.Fatal("an unknown role must wait")
	}
	logged := 0
	h.UseLog(func(string, ...any) { logged++ })
	for i := 0; i < 9; i++ {
		ask()
	}
	if logged != 1 {
		t.Fatalf("%d lines logged for a role that stays unknown, want 1", logged)
	}
	note := func(arg string) FirstSpell {
		t.Helper()
		if err := ui.h["hud.firstspell"](7, json.RawMessage(arg)); err != nil {
			t.Fatal(err)
		}
		return ask()
	}
	if note(`{"hunter":true}`) != (FirstSpell{Spell: "vanquish"}) {
		t.Fatal("an older host: Shaper select's Hunter must count")
	}
	if note(`{"hunter":false}`) != (FirstSpell{}) {
		t.Fatal("an older host: Shaper select's other role must count")
	}
	h.noted[7] = notedRole{hunter: true, at: time.Now().Add(-notedFor - time.Second)}
	if ask() != (FirstSpell{Wait: true}) {
		t.Fatal("an old note still counts")
	}
	note(`{"hunter":true}`)
	if role = "Gladiator"; ask() != (FirstSpell{}) {
		t.Fatal("picked for a Gladiator")
	}
	if err := ui.h["hud.prefs.set"](7, json.RawMessage(`{"vanquish":"no"}`)); err != nil || pref() != "no" {
		t.Fatal("no not kept")
	}
	if role = "Hunter"; ask() != (FirstSpell{}) {
		t.Fatal("picked after a no")
	}
	for _, bad := range []string{`{"vanquish":"maybe"}`, `{"vanquish":""}`, `{"vanquish":"yes","map":100}`, `[]`} {
		if ui.h["hud.prefs.set"](7, json.RawMessage(bad)) == nil {
			t.Fatalf("%s accepted", bad)
		}
	}
}

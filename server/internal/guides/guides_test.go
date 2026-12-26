package guides

import (
	"encoding/json"
	"errors"
	"strings"
	"testing"
	"time"

	"dawngate/server/internal/uichannel"
)

type cat struct{}

func (cat) Item(id string) bool {
	return id == "Basic_Power" || id == "Legendary_Decay" || id == "Advanced_Might"
}
func (cat) Spell(n string) bool     { return n == "Vanquish" || n == "Blitz" }
func (cat) Name(u int64) string     { return map[int64]string{1: "Decade", 2: "Amom", 3: "Ratan"}[u] }
func (cat) Friends(a, b int64) bool { return a+b == 3 } // 1 and 2 are friends

func guide(vis string) Guide {
	return Guide{Shaper: "WarlockKnight", Role: "Hunter", Title: "Sustain bruiser", Vis: vis,
		Sections: []Section{{Title: "Core", Items: []Item{{ID: "Basic_Power"}, {ID: "Legendary_Decay", Note: "first"}}}},
		Skill:    []string{"E", "W", "Q"}, Spells: []string{"Vanquish", "Blitz"}}
}

func newSvc() (*Service, *time.Time) {
	s := New(cat{})
	s.Public = PublicOpen // the rules' tests; TestPolicyHidePersist covers the policies
	t := time.Unix(1000, 0)
	s.now = func() time.Time { return t }
	return s, &t
}

func TestValidate(t *testing.T) {
	s, _ := newSvc()
	bad := []func(*Guide){
		func(g *Guide) { g.Shaper = "../x" },
		func(g *Guide) { g.Role = "Mage" },
		func(g *Guide) { g.Title = "" },
		func(g *Guide) { g.Title = "<b>hi</b>" },
		func(g *Guide) { g.Sections[0].Items[0].ID = "Legendary_Fake" },
		func(g *Guide) { g.Skill = []string{"Q", "Q", "E"} },
		func(g *Guide) { g.Spells = []string{"Nope"} },
		func(g *Guide) { g.Vis = "everyone" },
		func(g *Guide) { g.Sections = nil },
	}
	for i, f := range bad {
		g := guide(Public)
		f(&g)
		if _, err := s.Validate(g); err == nil {
			t.Errorf("case %d: accepted", i)
		}
	}
	if _, err := s.Validate(guide(Public)); err != nil {
		t.Fatal(err)
	}
}

func TestSaveVoteListMatch(t *testing.T) {
	s, now := newSvc()
	id, err := s.Save(1, guide(Public))
	if err != nil {
		t.Fatal(err)
	}
	if _, err := s.Save(1, guide(Public)); err == nil {
		t.Error("a second save at once was accepted")
	}
	*now = now.Add(3 * time.Second)
	priv, _ := s.Save(1, guide(Private))
	if _, err := s.Vote(1, id, 1); err == nil {
		t.Error("voted on own guide")
	}
	if v, _ := s.Vote(2, id, 1); v != 1 {
		t.Errorf("votes %d", v)
	}
	if v, _ := s.Vote(2, id, -1); v != -1 {
		t.Errorf("changed vote: %d", v)
	}
	if v, _ := s.Vote(3, id, 0); v != -1 {
		t.Errorf("taking back nothing: %d", v)
	}
	if _, err := s.Get(2, priv); err == nil {
		t.Error("someone else read a private guide")
	}
	if l, _ := s.List(2, "WarlockKnight", "", "public"); len(l) != 1 || l[0].Author != "Decade" {
		t.Errorf("public list %+v", l)
	}
	if err := s.Pin(1, "WarlockKnight", priv); err != nil {
		t.Fatal(err)
	}
	m, _ := s.Match(1, "WarlockKnight", "Hunter")
	if m.Pinned != priv || len(m.Guides) != 2 || m.Guides[0].ID != priv {
		t.Errorf("match %+v", m)
	}
	if err := s.Delete(2, id); err == nil {
		t.Error("deleted someone else's guide")
	}
}

func TestCode(t *testing.T) {
	order := []string{"Basic_Power", "Advanced_Might", "Legendary_Decay"}
	g := guide(Public)
	g.Sections[0].Title = "Core-late"
	c, err := EncodeCode(g, order)
	if err != nil {
		t.Fatal(err)
	}
	back, err := DecodeCode(c, order)
	if err != nil || back.Sections[0].Title != "Core-late" || back.Sections[0].Items[1].ID != "Legendary_Decay" {
		t.Fatalf("%s -> %+v %v", c, back, err)
	}
	if _, err := DecodeCode("DGB1-X-Hunter-Core.zz", order); err == nil {
		t.Error("an unknown item decoded")
	}
}

type fakeUI struct {
	h    map[string]uichannel.Handler
	sent []string
	last any
}

func (f *fakeUI) Handle(c string, h uichannel.Handler) { f.h[c] = h }
func (f *fakeUI) Send(u int64, e string, d any) bool {
	f.sent = append(f.sent, e)
	f.last = d
	return true
}

func TestAttach(t *testing.T) {
	s, _ := newSvc()
	ui := &fakeUI{h: map[string]uichannel.Handler{}}
	s.Attach(ui)
	args, _ := json.Marshal(map[string]any{"guide": guide(Public)})
	if err := ui.h["guides.save"](1, args); err != nil {
		t.Fatal(err)
	}
	if len(ui.sent) != 2 || ui.sent[0] != "guides.saved" || ui.sent[1] != "guides.list" {
		t.Errorf("events %v", ui.sent)
	}
	if err := ui.h["guides.vote"](2, json.RawMessage(`{"id":"g1","dir":7}`)); err == nil {
		t.Error("vote 7 accepted")
	}
}

// *uichannel.Server is a UI.
var _ UI = (*uichannel.Server)(nil)

func TestImportCodeAndCurrentShaper(t *testing.T) {
	s, now := newSvc()
	s.Order = []string{"Basic_Power", "Basic_Life", "Legendary_Decay"}
	s.CurrentShaper = func(int64) (string, bool) { return "WarlockKnight", true }
	ui := &fakeUI{h: map[string]uichannel.Handler{}}
	s.Attach(ui)
	code, err := EncodeCode(guide(Public), s.Order)
	if err != nil {
		t.Fatal(err)
	}
	args, _ := json.Marshal(map[string]string{"code": code})
	if err := ui.h["guides.import"](1, args); err != nil {
		t.Fatal(err)
	}
	if err := ui.h["guides.import"](1, json.RawMessage(`{"code":"DGB1-x"}`)); err == nil {
		t.Error("broken code accepted")
	}
	*now = now.Add(time.Minute)
	if err := ui.h["guides.code"](1, json.RawMessage(`{"id":"g1"}`)); err != nil {
		t.Fatal(err)
	}
	if err := ui.h["guides.match"](1, json.RawMessage(`{}`)); err != nil {
		t.Fatal(err)
	}
	want := []string{"guides.saved", "guides.list", "guides.error", "guides.code", "guides.match"}
	if strings.Join(ui.sent, ",") != strings.Join(want, ",") {
		t.Errorf("events %v", ui.sent)
	}
}

func TestParseItemList(t *testing.T) {
	c, err := ParseItemList("dawngate-collitems\t2\nfilter\toff\tpower\tPower\n" +
		"item\tBasic_Power\tPower\tbasic\t350\toffense\tUI/x.dds\nstat\tx\n" +
		"item\tSpell_Blink\tBlink\tspell\t0\tutility\tUI/y.dds\n" +
		"item\tLegendary_Decay\tDecay\tlegendary\t2900\toffense\tUI/z.dds\nend\n")
	if err != nil || len(c.Order) != 2 || c.Order[1] != "Legendary_Decay" || !c.Item("Basic_Power") || c.Item("Spell_Blink") ||
		!c.Spell("Blink") || c.Name(1) != "" || c.Friends(1, 2) {
		t.Fatalf("%+v, %v", c, err)
	}
	var _ Catalog = c
	if _, err := ParseItemList("nope"); err == nil {
		t.Error("bad magic accepted")
	}
}

// memPersist records the writes and can fail them.
type memPersist struct {
	fail   bool
	guides map[string]Guide
	votes  map[string]map[int64]int
	hidden map[string]bool
	pins   int
	favs   int
}

func (m *memPersist) err() error {
	if m.fail {
		return errors.New("disk full")
	}
	return nil
}
func (m *memPersist) PutGuide(g Guide, owner int64) error {
	if m.fail {
		return m.err()
	}
	m.guides[g.ID] = g
	return nil
}
func (m *memPersist) DeleteGuide(id string) error { delete(m.guides, id); return m.err() }
func (m *memPersist) SetVote(id string, voter int64, dir int) (int, error) {
	if m.fail {
		return 0, m.err()
	}
	if m.votes[id] == nil {
		m.votes[id] = map[int64]int{}
	}
	m.votes[id][voter] = dir
	t := 0
	for _, d := range m.votes[id] {
		t += d
	}
	return t, nil
}
func (m *memPersist) SetFav(int64, string, bool) error       { m.favs++; return m.err() }
func (m *memPersist) SetPin(int64, string, string) error     { m.pins++; return m.err() }
func (m *memPersist) SetHidden(id string, hidden bool) error { m.hidden[id] = hidden; return m.err() }

// SHOPGUIDES (Amom's answers): the public policy, a moderator's hide, the writes through Persist, Load, the
// Lightning-only items.
func TestPolicyHidePersist(t *testing.T) {
	s, now := newSvc()
	s.Public = "" // curated
	if _, err := s.Save(1, guide(Public)); err == nil || !strings.Contains(err.Error(), "approved writers") {
		t.Errorf("curated, not a writer: %v", err)
	}
	s.Writer = func(u int64) bool { return u == 1 }
	m := &memPersist{guides: map[string]Guide{}, votes: map[string]map[int64]int{}, hidden: map[string]bool{}}
	s.Persist = m
	id, err := s.Save(1, guide(Public))
	if err != nil || m.guides[id].Title == "" {
		t.Fatalf("a writer's public guide: %v, stored %+v", err, m.guides)
	}
	s.Public = PublicOff
	*now = now.Add(time.Minute)
	if _, err := s.Save(2, guide(Public)); err == nil || !strings.Contains(err.Error(), "off") {
		t.Errorf("public off: %v", err)
	}
	g, _ := s.Get(1, id)
	g.Title = "Edited"
	if _, err := s.Save(1, g); err != nil { // an already public guide stays public on an edit
		t.Errorf("edit of a public guide under off: %v", err)
	}
	s.Public = PublicOpen
	if v, err := s.Vote(2, id, 1); err != nil || v != 1 || m.votes[id][2] != 1 {
		t.Errorf("vote %d %v", v, err)
	}
	// a failed write changes nothing
	m.fail = true
	if _, err := s.Vote(3, id, 1); err == nil {
		t.Error("a vote with a failed write")
	}
	if g, _ := s.Get(1, id); g.Votes != 1 {
		t.Errorf("votes after the failed write: %d", g.Votes)
	}
	*now = now.Add(time.Minute)
	if _, err := s.Save(3, guide(Private)); err == nil {
		t.Error("a save with a failed write")
	}
	m.fail = false
	// hide: moderators only; hidden = out of others' lists, still its author's
	if err := s.Hide(2, id, true); err == nil {
		t.Error("a player hid a guide")
	}
	s.Moderator = func(u int64) bool { return u == 3 }
	if err := s.Hide(3, id, true); err != nil || !m.hidden[id] {
		t.Fatalf("a moderator's hide: %v", err)
	}
	if l, _ := s.List(2, "WarlockKnight", "", "public"); len(l) != 0 {
		t.Errorf("a hidden guide listed for another player: %+v", l)
	}
	if l, _ := s.List(1, "WarlockKnight", "", "mine"); len(l) != 1 {
		t.Errorf("the author lost a hidden guide: %+v", l)
	}
	// Load: a fresh service from the stored rows, ids continue
	s2, _ := newSvc()
	s2.Load([]Loaded{{Guide: m.guides[id], Owner: 1, Hidden: false, Votes: map[int64]int{2: 1, 4: 1}}},
		map[int64][]string{2: {id, "gone"}}, map[int64]map[string]string{2: {"WarlockKnight": id}})
	if g, err := s2.Get(2, id); err != nil || g.Votes != 2 {
		t.Errorf("loaded: %+v %v", g, err)
	}
	if st, _ := s2.Match(2, "WarlockKnight", ""); st.Pinned != id {
		t.Errorf("loaded pin: %+v", st)
	}
	*now = now.Add(time.Minute)
	if nid, _ := s2.Save(1, guide(Private)); nid == id {
		t.Errorf("a loaded service reused id %s", nid)
	}
	// delete takes favourites and pins along
	if err := s2.Delete(1, id); err != nil {
		t.Fatal(err)
	}
	if st, _ := s2.Match(2, "WarlockKnight", ""); st.Pinned != "" {
		t.Errorf("a pin outlived its guide: %+v", st)
	}
	// the Lightning mode's items never reach the catalog
	c, err := ParseItemList("dawngate-collitems\t2\nitem\tBasic_Power\tPower\tbasic\t340\t\t\n" +
		"item\tLegendary_Progress\tProgress\tlegendary\t0\t\t\n")
	if err != nil || c.Item("Legendary_Progress") || len(c.Order) != 1 {
		t.Errorf("Lightning items: %v %v", err, c.Order)
	}
}

// the match host's Shaper wins over the shop's own guess, which is the fallback
func TestMatchShaperFallback(t *testing.T) {
	s, _ := newSvc()
	ui := &fakeUI{h: map[string]uichannel.Handler{}}
	s.Attach(ui)
	if _, err := s.Save(1, guide(Public)); err != nil {
		t.Fatal(err)
	}
	ui.h["guides.match"](1, json.RawMessage(`{"shaper":"WarlockKnight"}`))
	if st, ok := ui.last.(MatchState); !ok || st.Shaper != "WarlockKnight" || len(st.Guides) != 1 {
		t.Errorf("the fallback: %+v", ui.last)
	}
	s.CurrentShaper = func(int64) (string, bool) { return "DeepOne", true }
	ui.h["guides.match"](1, json.RawMessage(`{"shaper":"WarlockKnight"}`))
	if st, ok := ui.last.(MatchState); !ok || st.Shaper != "DeepOne" {
		t.Errorf("the host's Shaper: %+v", ui.last)
	}
}

func TestLevels(t *testing.T) {
	// W first, then max Q, then E (Faris Glad caster style), R at 6/11/16
	good := "WQEQQRQEQEREEWWRWW"
	if err := ValidLevels(good); err != nil {
		t.Fatalf("%s: %v", good, err)
	}
	for _, bad := range []string{"", "WQEQQRQEQEREEWWRW", "WQEQRQQEQEREEWWRWW", "QQQQQQREEEERWWWWRW", "WQEQQRQEQEREEWWRWX"} {
		if ValidLevels(bad) == nil {
			t.Errorf("%q passed", bad)
		}
	}
	if got := LevelsFrom([]string{"E", "W", "Q"}); got != "EWQEEREEWWRWWQQRQQ" || ValidLevels(got) != nil {
		t.Errorf("LevelsFrom = %s", got)
	}
	s, _ := newSvc()
	g := guide(Public)
	g.Levels = "WQEQQRQEQEREEWWRWW"
	if _, err := s.Save(1, g); err != nil {
		t.Fatal(err)
	}
	g.Levels = "RQEQQRQEQEREEWWWWW"
	if _, err := s.Save(1, g); err == nil {
		t.Error("an R at level 1 saved")
	}
	order := []string{"Basic_Power", "Advanced_Might", "Legendary_Decay"}
	g.Levels, g.Skill = good, []string{"W", "Q", "E"}
	c, err := EncodeCode(g, order)
	if err != nil {
		t.Fatal(err)
	}
	back, err := DecodeCode(c, order)
	if err != nil || back.Levels != good || strings.Join(back.Skill, "") != "WQE" || len(back.Sections) != len(g.Sections) {
		t.Fatalf("%s -> %+v %v", c, back, err)
	}
}

func TestAbilityTipsAndPinned(t *testing.T) {
	s, _ := newSvc()
	g := guide(Public)
	g.AbilityTips = map[string]string{"Q": " poke, then E in ", "R": "", "W": "hold for the gank"}
	id, err := s.Save(1, g)
	if err != nil {
		t.Fatal(err)
	}
	got, _ := s.Get(1, id)
	if got.AbilityTips["Q"] != "poke, then E in" || len(got.AbilityTips) != 2 {
		t.Errorf("tips %v", got.AbilityTips)
	}
	g.AbilityTips = map[string]string{"D": "x"}
	if _, err := s.Save(1, g); err == nil {
		t.Error("a tip for D saved")
	}
	g.AbilityTips = map[string]string{"Q": strings.Repeat("x", MaxNote+1)}
	if _, err := s.Save(1, g); err == nil {
		t.Error("an over-long tip saved")
	}
	if p, err := s.PinnedOf(1, got.Shaper, ""); err != nil || p.Guide != nil {
		t.Fatalf("pinned before a pin: %+v %v", p, err)
	}
	want := ""
	if got.Vis == "public" {
		want = levelsOf(got)
	}
	if p, _ := s.PinnedOf(2, got.Shaper, ""); p.Guide != nil || p.Levels != want {
		t.Errorf("without a pin, a %s guide: levels %q, want %q", got.Vis, p.Levels, want)
	}
	if err := s.Pin(1, got.Shaper, id); err != nil {
		t.Fatal(err)
	}
	p, err := s.PinnedOf(1, got.Shaper, "")
	if err != nil || p.Guide == nil || p.Guide.ID != id || ValidLevels(p.Levels) != nil {
		t.Fatalf("pinned %+v %v", p, err)
	}
	ui := &fakeUI{h: map[string]uichannel.Handler{}}
	s.Attach(ui)
	args, _ := json.Marshal(map[string]any{"shaper": got.Shaper, "id": id})
	if err := ui.h["guides.pin"](1, args); err != nil {
		t.Fatal(err)
	}
	if len(ui.sent) < 2 || ui.sent[len(ui.sent)-1] != "guides.pinned" {
		t.Errorf("sent %v", ui.sent)
	}
}

type dataUI struct {
	h    map[string]uichannel.Handler
	last map[string]any // event -> its data
}

func (u *dataUI) Handle(c string, h uichannel.Handler) { u.h[c] = h }
func (u *dataUI) Send(_ int64, ev string, d any) bool  { u.last[ev] = d; return true }

// The Collection's editor: the recommended list, a code opened as a draft, and the code of a guide that isn't saved.
func TestEditorCalls(t *testing.T) {
	s, now := newSvc()
	s.Order = []string{"Basic_Power", "Basic_Life", "Legendary_Decay"}
	s.Writer = func(u int64) bool { return u == 1 }
	s.Moderator = func(u int64) bool { return u == 2 }
	for u := int64(1); u <= 3; u++ {
		if _, err := s.Save(u, guide(Public)); err != nil {
			t.Fatal(err)
		}
	}
	*now = now.Add(time.Minute)
	if _, err := s.Save(1, guide(Private)); err != nil {
		t.Fatal(err)
	}
	if _, err := s.Vote(3, "g2", 1); err != nil {
		t.Fatal(err)
	}
	rec, err := s.List(3, "WarlockKnight", "", "rec")
	if err != nil || len(rec) != 2 || rec[0].ID != "g2" || rec[1].ID != "g1" || rec[0].Badge != WriterBadge {
		t.Fatalf("rec %+v, %v", rec, err)
	}
	all, _ := s.List(3, "WarlockKnight", "", "public")
	if len(all) != 3 || all[2].ID != "g3" || all[2].Badge != "" {
		t.Errorf("public %+v", all)
	}

	ui := &dataUI{h: map[string]uichannel.Handler{}, last: map[string]any{}}
	s.Attach(ui)
	g := guide("")
	g.Levels = LevelsFrom(g.Skill)
	args, _ := json.Marshal(map[string]any{"guide": g})
	if err := ui.h["guides.code"](3, args); err != nil {
		t.Fatal(err)
	}
	code := ui.last["guides.code"].(map[string]string)["code"]
	before := len(s.guides)
	args, _ = json.Marshal(map[string]any{"code": code, "draft": true})
	if err := ui.h["guides.import"](3, args); err != nil {
		t.Fatal(err)
	}
	d := ui.last["guides.draft"].(map[string]any)["guide"].(Guide)
	if strings.Join(d.Skill, "") != "EWQ" || d.Levels != g.Levels || len(d.Sections) != 1 || len(s.guides) != before {
		t.Errorf("draft %+v, %d guides", d, len(s.guides))
	}
	if err := ui.h["guides.code"](3, json.RawMessage(`{"guide":{"shaper":"x<","role":"Hunter"}}`)); err == nil {
		t.Error("code of a broken guide")
	}
}

// The project's own guides come first in the shop and for the HUD, whatever the votes, and are in the "rec" list; the
// whole answer stays under the channel's line.
func TestRecommended(t *testing.T) {
	s, _ := newSvc()
	s.Public = PublicOpen
	var ids []string
	for i := int64(1); i <= 7; i++ {
		g := guide(Public)

		g.Sections = nil
		for j := 0; j < MaxSections; j++ {
			sec := Section{Title: "Part", Tip: strings.Repeat("t", MaxTip)}
			for k := 0; k < MaxSecItems; k++ {
				sec.Items = append(sec.Items, Item{ID: "Legendary_Decay", Note: strings.Repeat("n", MaxNote)})
			}
			g.Sections = append(g.Sections, sec)
		}
		id, err := s.Save(i, g)
		if err != nil {
			t.Fatal(err)
		}
		ids = append(ids, id)
	}
	if _, err := s.Vote(99, ids[0], 1); err != nil {
		t.Fatal(err)
	}
	s.Recommended = map[string]int{ids[3]: 1}
	m, err := s.Match(50, "WarlockKnight", "")
	if err != nil || len(m.Guides) < 2 || m.Guides[0].ID != ids[3] || m.Guides[0].Badge != RecommendedBadge || m.Guides[1].ID != ids[0] {
		t.Fatalf("the shop's order: %d guides, %v", len(m.Guides), err)
	}
	if b, _ := json.Marshal(m); len(b) > MatchBytes+200 {
		t.Errorf("guides.match has %d bytes", len(b))
	}
	if l, _ := s.List(50, "WarlockKnight", "", "rec"); len(l) != 1 || l[0].ID != ids[3] || l[0].Badge != RecommendedBadge {
		t.Errorf("rec: %+v", l)
	}
	if l, _ := s.List(50, "WarlockKnight", "", "public"); len(l) != 7 || l[0].ID != ids[0] {
		t.Errorf("public: %d", len(l))
	}
}

// The shop opens on the project's guide for the role played; without one on the first of the project's own.
func TestGuideForRole(t *testing.T) {
	s, _ := newSvc()
	s.Public = PublicOpen
	s.Recommended = map[string]int{}
	ids := map[string]string{}
	for i, x := range []struct{ title, role, levels string }{{"On-hit", "Gladiator", "QWE"}, {"Caster", "Gladiator", "WEQ"},
		{"Jungle", "Hunter", "EQW"}, {"Support", "Tactician", "QEW"}, {"A player's", "Hunter", "EWQ"}} {
		g := guide(Public)
		g.Title, g.Role, g.Levels, g.Skill = x.title, x.role, "", strings.Split(x.levels, "")
		id, err := s.Save(int64(i+1), g)
		if err != nil {
			t.Fatal(err)
		}
		ids[x.title] = id
		if i < 4 {
			s.Recommended[id] = i + 1
		}
	}
	for u := int64(60); u < 63; u++ { // votes don't move the project's own
		if _, err := s.Vote(u, ids["Caster"], 1); err != nil {
			t.Fatal(err)
		}
	}
	role := ""
	s.CurrentRole = func(int64) string { return role }
	for _, x := range []struct{ now, said, first, second string }{
		{"", "", "On-hit", "Caster"}, {"Gladiator", "Hunter", "On-hit", "Caster"}, {"Hunter", "", "Jungle", "A player's"},
		{"Tactician", "", "Support", "On-hit"}, {"Predator", "", "On-hit", "Caster"}, {"", "Tactician", "Support", "On-hit"},
		{"", "nonsense", "On-hit", "Caster"}} {
		role = x.now
		m, err := s.Match(50, "WarlockKnight", s.roleNow(50, x.said))
		if err != nil || len(m.Guides) != 5 || m.Guides[0].Title != x.first || m.Guides[1].Title != x.second {
			t.Errorf("%+v: %d guides, first %q, %v", x, len(m.Guides), m.Guides[0].Title, err)
		}
		p, err := s.PinnedOf(50, "WarlockKnight", s.roleNow(50, x.said))
		if err != nil || p.Guide != nil || p.Levels != LevelsFrom(m.Guides[0].Skill) {
			t.Errorf("%+v: the HUD's levels %q aren't the first guide's, %v", x, p.Levels, err)
		}
	}
	role = "Hunter" // a pin wins over the role
	if err := s.Pin(50, "WarlockKnight", ids["Caster"]); err != nil {
		t.Fatal(err)
	}
	if m, _ := s.Match(50, "WarlockKnight", role); m.Guides[0].Title != "Caster" {
		t.Errorf("pinned: %q", m.Guides[0].Title)
	}
}

func TestLoadouts(t *testing.T) {
	s, _ := newSvc()
	g := guide(Public)
	g.Loadout = ""
	g.Loadouts = []Loadout{{"Standard Duelist", "abc"}, {"Hoplite Duelist", "def"}}
	v, err := s.Validate(g)
	if err != nil || v.Loadout != "abc" || len(v.Loadouts) != 2 {
		t.Errorf("%+v %v", v, err)
	}
	g.Loadout = "xyz" // an older editor changed the one it knows
	if v, err = s.Validate(g); err != nil || v.Loadout != "xyz" || v.Loadouts != nil {
		t.Errorf("%+v %v", v, err)
	}
	g.Loadout = ""
	for _, bad := range [][]Loadout{{{"", "abc"}}, {{"A", ""}}, {{"A", "a b"}}, {{"A", "abc"}, {"B", "abc"}},
		{{strings.Repeat("n", MaxPageName+1), "abc"}}, make([]Loadout, MaxLoadouts+1)} {
		g.Loadouts = bad
		if _, err := s.Validate(g); err == nil {
			t.Errorf("%+v passed", bad)
		}
	}
}

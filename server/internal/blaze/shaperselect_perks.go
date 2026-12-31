package blaze

import (
	"encoding/binary"
	"encoding/hex"
	"encoding/json"
	"errors"
	"math"
	"strconv"
	"strings"

	"dawngate/server/internal/content"
	"dawngate/server/internal/gmshost"
	"dawngate/server/internal/store"
	"dawngate/server/internal/uichannel"
)

// Shaper Select live loadout editing and code sharing over the UI channel (package uichannel):
//
//	perk.get   {}                                   requests the player's perk pages & owned perk counts
//	perk.state {"pages":[...],"owned":{...}}        the player's pages and owned Spiritstone/Spark counts
//	perk.save  {"id":1,"name":"...","shapes":[...]} validates, persists to the store, and pushes to active match host
//	perk.saved {"ok":true,"page":{...}}             or {"ok":false,"id":1,"err":"..."}
const (
	CallPerkGet    = "perk.get"
	CallPerkSave   = "perk.save"
	EventPerkState = "perk.state"
	EventPerkSaved = "perk.saved"

	maxPerkPageNameLen = 32
)

// PerkStateWire is EventPerkState's data payload.
type PerkStateWire struct {
	Pages []PerkPageWire    `json:"pages"`
	Owned map[string]uint32 `json:"owned"`
}

// PerkPageWire is one loadout page on the UI channel wire.
type PerkPageWire struct {
	ID     uint32          `json:"id"`
	Name   string          `json:"name"`
	Ver    uint32          `json:"ver"`
	Shapes []PerkShapeWire `json:"shapes"`
}

// PerkShapeWire is one placed Spiritstone on the 4x4 board.
type PerkShapeWire struct {
	ID   uint32        `json:"id"`
	Cell uint8         `json:"cell"`
	Rot  uint8         `json:"rot"`
	Gems []PerkGemWire `json:"gems,omitempty"`
}

// PerkGemWire is one Spark socketed into a Spiritstone.
type PerkGemWire struct {
	ID     uint32 `json:"id"`
	Socket uint8  `json:"s"`
}

// PerkSaveReq is CallPerkSave's arguments.
type PerkSaveReq struct {
	ID     uint32          `json:"id"`
	Name   string          `json:"name"`
	Shapes []PerkShapeWire `json:"shapes"`
}

// PerkSavedWire is EventPerkSaved's data payload.
type PerkSavedWire struct {
	OK   bool          `json:"ok"`
	ID   uint32        `json:"id,omitempty"`
	Page *PerkPageWire `json:"page,omitempty"`
	Err  string        `json:"err,omitempty"`
}

func (s *Server) attachPerkCalls(ui *uichannel.Server) {
	ui.Handle(CallPerkGet, func(user int64, _ json.RawMessage) error { return s.perkGet(user) })
	ui.Handle(CallPerkSave, s.perkSave)
}

func toPerkPageWire(p store.PerkPage) PerkPageWire {
	shapes := make([]PerkShapeWire, 0, len(p.Shapes))
	for _, sh := range p.Shapes {
		w := PerkShapeWire{ID: sh.ID, Cell: sh.Cell, Rot: sh.Rotation}
		if len(sh.Gems) > 0 {
			w.Gems = make([]PerkGemWire, 0, len(sh.Gems))
			for _, g := range sh.Gems {
				w.Gems = append(w.Gems, PerkGemWire{ID: g.ID, Socket: g.Socket})
			}
		}
		shapes = append(shapes, w)
	}
	return PerkPageWire{
		ID:     p.ID,
		Name:   p.Name,
		Ver:    p.Version,
		Shapes: shapes,
	}
}

func (s *Server) perkGet(user int64) error {
	if s.Store == nil || s.UI == nil {
		return errors.New("perk store unavailable")
	}
	acct, _, ok := s.Store.PersonaByID(user)
	if !ok {
		return errors.New("account not found")
	}
	acct = s.ensurePages(acct)
	pages := make([]PerkPageWire, 0, len(acct.PerkPages))
	for _, p := range acct.PerkPages {
		pages = append(pages, toPerkPageWire(p))
	}
	owned := map[string]uint32{}
	if !s.Content.Empty() {
		for _, it := range s.Content.Items {
			if it.ItemType != content.ItemPerkShape && it.ItemType != content.ItemPerkGem {
				continue
			}
			if n := ownedCount(acct, s.Content, it.CatalogID); n > 0 {
				owned[strconv.FormatUint(uint64(it.CatalogID), 10)] = n
			}
		}
	} else {
		for id, n := range acct.Items {
			if n > 0 {
				owned[strconv.FormatUint(uint64(id), 10)] = n
			}
		}
	}
	s.UI.Send(user, EventPerkState, PerkStateWire{Pages: pages, Owned: owned})
	return nil
}

func sanitizePerkPageName(raw, fallback string) string {
	var b strings.Builder
	for _, r := range strings.TrimSpace(raw) {
		if r >= 0x20 && r <= 0x7E {
			b.WriteRune(r)
			if b.Len() >= maxPerkPageNameLen {
				break
			}
		}
	}
	name := strings.TrimSpace(b.String())
	if name == "" {
		return fallback
	}
	return name
}

func (s *Server) perkSave(user int64, args json.RawMessage) error {
	if s.Store == nil || s.UI == nil {
		return errors.New("perk store unavailable")
	}
	var req PerkSaveReq
	if err := json.Unmarshal(args, &req); err != nil {
		s.UI.Send(user, EventPerkSaved, PerkSavedWire{OK: false, Err: "invalid request"})
		return errors.New("malformed perk.save")
	}
	acct, _, ok := s.Store.PersonaByID(user)
	if !ok {
		s.UI.Send(user, EventPerkSaved, PerkSavedWire{OK: false, ID: req.ID, Err: "account not found"})
		return errors.New("account not found")
	}

	shapes := make([]store.PerkShape, 0, len(req.Shapes))
	for _, sh := range req.Shapes {
		ps := store.PerkShape{ID: sh.ID, Cell: sh.Cell, Rotation: sh.Rot}
		if len(sh.Gems) > 0 {
			ps.Gems = make([]store.PerkGem, 0, len(sh.Gems))
			for _, g := range sh.Gems {
				ps.Gems = append(ps.Gems, store.PerkGem{ID: g.ID, Socket: g.Socket})
			}
		}
		shapes = append(shapes, ps)
	}

	var why string
	var saved store.PerkPage
	_, err := s.Store.Update(acct.UserID, func(a *store.Account) {
		old := a.Page(req.ID)
		if old == nil {
			why = "page not found"
			return
		}
		ver := old.Version + 1
		if ver < 2 {
			ver = 2
		}
		status := old.Status
		if status == 0 {
			status = 1
		}
		cand := store.PerkPage{
			ID:      old.ID,
			Name:    sanitizePerkPageName(req.Name, old.Name),
			Version: ver,
			Status:  status,
			Shapes:  shapes,
		}
		if why = checkPerkPage(cand, *a, s.Content); why != "" {
			return
		}
		*old = cand
		saved = cand
	})
	if err != nil {
		s.UI.Send(user, EventPerkSaved, PerkSavedWire{OK: false, ID: req.ID, Err: "save failed"})
		return err
	}
	if why != "" {
		s.Log.Logf("blaze", "   (perk.save: user %d page %d refused: %s)", user, req.ID, why)
		s.UI.Send(user, EventPerkSaved, PerkSavedWire{OK: false, ID: req.ID, Err: why})
		return nil
	}
	s.Log.Logf("blaze", "   account %d: perk.save page %d %q stored (version %d, %d shapes)",
		acct.UserID, saved.ID, saved.Name, saved.Version, len(saved.Shapes))
	s.perkSync.changed(user, saved.ID)
	s.pushPerkToMatch(user, saved)
	wire := toPerkPageWire(saved)
	s.UI.Send(user, EventPerkSaved, PerkSavedWire{OK: true, ID: saved.ID, Page: &wire})
	return nil
}

// encodeSetPerk packs PageStats into the exact binary layout expected by dgsim.dll's setPerk hook:
//   - Attrs: 8 bytes LE per LoadoutAttribute {u8 attribute, u8 op, u16 pad=0, f32 value}
//   - Mods:  4 bytes LE per modifier SPID (FNV-1 lowercase AssetID)
func encodeSetPerk(index int, ps gmshost.PerkPage) gmshost.SetPerk {
	var abuf []byte
	for _, a := range ps.Attributes {
		if a.Attribute < 0 || a.Attribute > 0xFF || a.Op < 0 || a.Op > 0xFF {
			continue
		}
		var rec [8]byte
		rec[0] = byte(a.Attribute)
		rec[1] = byte(a.Op)
		val := float32(float64(a.Milli) * 0.001)
		binary.LittleEndian.PutUint32(rec[4:8], math.Float32bits(val))
		abuf = append(abuf, rec[:]...)
	}
	var mbuf []byte
	for _, m := range ps.Modifiers {
		if m == "" {
			continue
		}
		var rec [4]byte
		binary.LittleEndian.PutUint32(rec[:], content.AssetID(m))
		mbuf = append(mbuf, rec[:]...)
	}
	return gmshost.SetPerk{
		Index:   index,
		Page:    ps.ID,
		Version: ps.Version,
		Attrs:   hex.EncodeToString(abuf),
		Mods:    hex.EncodeToString(mbuf),
	}
}

// pushPerkToMatch forwards an updated perk page to any active match host currently in Shaper Select
// (hostPhase loading/preGame) where persona user holds a non-spectator seat (0..9).
func (s *Server) pushPerkToMatch(user int64, page store.PerkPage) {
	if s.Content.Empty() {
		return
	}
	s.hosted.mu.Lock()
	games := make([]*hostedGame, 0, len(s.hosted.byID))
	for _, g := range s.hosted.byID {
		games = append(games, g)
	}
	s.hosted.mu.Unlock()

	var ps *gmshost.PerkPage
	for _, hg := range games {
		hg.mu.Lock()
		hp := hg.playerLocked(user)
		inShaperSelect := !hg.ended && hg.match != nil &&
			(hg.hostPhase == "" || hg.hostPhase == gmshost.PhaseLoading || hg.hostPhase == gmshost.PhasePreGame) &&
			(hg.custom == nil || hg.custom.started) &&
			hp != nil && !hp.removed && hp.indexed && hp.index >= 0 && hp.index < 10 && hp.p.Team != SpectatorTeam
		mt := hg.match
		seat := 0
		if hp != nil {
			seat = hp.index
		}
		gid := hg.game.ID
		hg.mu.Unlock()
		if !inShaperSelect {
			continue
		}
		if ps == nil {
			v := PageStats(s.Content, page)
			ps = &v
		}
		sp := encodeSetPerk(seat, *ps)
		mt.SetPerk(sp)
		s.Log.Logf("blaze", "   game %d: pushed live perk page %d (v%d, %d attrs, %d mods) to host for player %d (seat %d)",
			gid, sp.Page, sp.Version, len(ps.Attributes), len(ps.Modifiers), user, seat)
	}
}

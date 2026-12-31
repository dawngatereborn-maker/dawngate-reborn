package blaze

import (
	"encoding/json"
	"errors"
	"slices"
	"sync"

	"dawngate/server/internal/uichannel"
)

// Loadout pages saved in Shaper select, for the lobby's Loadouts screen (G9).
//
// The client reads its loadout pages once, at login (getCompleteData's PERK), and has no message that replaces a page
// later. A page saved in Shaper select goes to the server over the UI channel (perk.save), so the lobby's screen kept
// showing the page as it was at login, and saving there wrote the old stones over the new ones. Shaper select left the
// page in a Flash SharedObject for the lobby, but the game gives its movies no place for those (getLocal is always null).
//
//	perk.changed {}                   asks for the pages the client doesn't know in their stored state
//	perk.changed {"pages":[...]}      those pages (PerkPageWire); none = an empty list
//
// LoadoutSync (client_ui/hudping) asks when the lobby's screen opens and puts the page in through the screen's own calls,
// whose save (updatePerkPage) tells us that the client has it. An older client never asks; an older server never answers.
const (
	CallPerkChanged  = "perk.changed"
	EventPerkChanged = "perk.changed"
)

// PerkChangedWire is EventPerkChanged's data payload.
type PerkChangedWire struct {
	Pages []PerkPageWire `json:"pages"`
}

// perkSync remembers, per persona, the pages saved over the UI channel since its client last had them.
type perkSync struct {
	mu    sync.Mutex
	pages map[int64][]uint32
}

// changed: page was saved past user's client.
func (p *perkSync) changed(user int64, page uint32) {
	p.mu.Lock()
	defer p.mu.Unlock()
	if slices.Contains(p.pages[user], page) {
		return
	}
	if p.pages == nil {
		p.pages = map[int64][]uint32{}
	}
	p.pages[user] = append(p.pages[user], page)
}

// known: user's client has page as it is stored (it sent it).
func (p *perkSync) known(user int64, page uint32) {
	p.mu.Lock()
	defer p.mu.Unlock()
	left := slices.DeleteFunc(p.pages[user], func(id uint32) bool { return id == page })
	if len(left) == 0 {
		delete(p.pages, user)
		return
	}
	p.pages[user] = left
}

// allKnown: user's client gets every page anew (login).
func (p *perkSync) allKnown(user int64) {
	p.mu.Lock()
	defer p.mu.Unlock()
	delete(p.pages, user)
}

func (p *perkSync) of(user int64) []uint32 {
	p.mu.Lock()
	defer p.mu.Unlock()
	return slices.Clone(p.pages[user])
}

func (s *Server) attachPerkSync(ui *uichannel.Server) {
	ui.Handle(CallPerkChanged, func(user int64, _ json.RawMessage) error { return s.perkChanged(user) })
}

func (s *Server) perkChanged(user int64) error {
	if s.Store == nil || s.UI == nil {
		return errors.New("perk store unavailable")
	}
	acct, _, ok := s.Store.PersonaByID(user)
	if !ok {
		return errors.New("account not found")
	}
	out := PerkChangedWire{Pages: []PerkPageWire{}}
	for _, id := range s.perkSync.of(user) {
		if p := acct.Page(id); p != nil {
			out.Pages = append(out.Pages, toPerkPageWire(*p))
		}
	}
	s.UI.Send(user, EventPerkChanged, out)
	return nil
}

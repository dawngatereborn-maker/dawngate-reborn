package blaze

import (
	"testing"

	"dawngate/server/internal/content"
	"dawngate/server/internal/store"
)

// G9: a page saved in Shaper select (perk.save) is told to the lobby's Loadouts screen (perk.changed) until the player's
// client has it: by saving it itself (updatePerkPage) or by a new login (getCompleteData). Other players hear nothing.
func TestPerkChanged(t *testing.T) {
	c := loadFixtureContent(t)
	ts := newTCPServer(t, func(s *Server) {
		s.Content = c
		s.Policy = Policy{Owned: content.OwnStarter}
	})
	addr := attachUI(t, ts)
	a, b := ts.client("alpha@example.com"), ts.client("bravo@example.com")
	a.reply(0x81F, CmdBGAGetCompleteData, a.send(0x81F, CmdBGAGetCompleteData, nil))
	ua, ub := uiConnect(t, addr, a), uiConnect(t, addr, b)
	const none = `{"event":"perk.changed","data":{"pages":[]}}`
	const page = `{"id":1,"name":"Carry","ver":2,"shapes":[]}`
	const page2 = `{"id":1,"name":"Tank","ver":3,"shapes":[]}`
	ua.call(CallPerkChanged, "{}")
	ua.want(none)

	ua.call(CallPerkSave, `{"id":1,"name":"Carry","shapes":[]}`)
	ua.want(`{"event":"perk.saved","data":{"ok":true,"id":1,"page":` + page + `}}`)
	for range 2 { // asking doesn't settle it: the client may not get to put it in
		ua.call(CallPerkChanged, "{}")
		ua.want(`{"event":"perk.changed","data":{"pages":[` + page + `]}}`)
	}
	ub.call(CallPerkChanged, "{}")
	ub.want(none)

	// a refused save changes nothing
	ua.call(CallPerkSave, `{"id":99,"name":"x","shapes":[]}`)
	ua.want(`{"event":"perk.saved","data":{"ok":false,"id":99,"err":"page not found"}}`)

	// the client's own save of the page settles it
	a.reply(0x81F, CmdBGAUpdatePerkPage, a.send(0x81F, CmdBGAUpdatePerkPage, updatePageRequest(store.PerkPage{ID: 1, Name: "Carry", Version: 2, Status: 1})))
	ua.call(CallPerkChanged, "{}")
	ua.want(none)

	// and so does the next login's data
	ua.call(CallPerkSave, `{"id":1,"name":"Tank","shapes":[]}`)
	ua.want(`{"event":"perk.saved","data":{"ok":true,"id":1,"page":` + page2 + `}}`)
	a.reply(0x81F, CmdBGAGetCompleteData, a.send(0x81F, CmdBGAGetCompleteData, nil))
	ua.call(CallPerkChanged, "{}")
	ua.want(none)
}

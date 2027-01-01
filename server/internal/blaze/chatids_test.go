package blaze

import (
	"fmt"
	"strings"
	"testing"

	"dawngate/server/internal/store"
)

// The client shows a party's or match chat's line in its own window and also in the bottom bar's window with the same
// id, whatever kind that window is (firstPlaygroupID). So no playgroup may have a room's or a persona's id, or a
// lobby's chat shows a second time in the Matchmaking room.
func TestPlaygroupIDsApartFromRoomIDs(t *testing.T) {
	names := make([]string, MaxChatRooms)
	for i := range names {
		names[i] = fmt.Sprintf("Room %d", i)
	}
	roomIDs := map[int64]string{}
	for _, list := range []string{DefaultChatRooms, strings.Join(names, ",")} {
		rooms, err := ParseChatRooms(list)
		if err != nil {
			t.Fatal(err)
		}
		for _, r := range rooms {
			roomIDs[r.ID] = r.Name
		}
	}
	var p playgroups
	for i := range int64(2 * MaxChatRooms) { // more groups than room ids, parties and match chats in turn
		req := PlaygroupInfo{}
		if i%2 == 1 {
			req.Key = fmt.Sprintf("GG-%d", i)
		}
		id := p.createOrJoin(req, true, PlaygroupMember{BlazeID: store.FirstPersonaID + i}, nil).info.ID
		if name, ok := roomIDs[id]; ok || id <= 0 || id >= store.FirstPersonaID {
			t.Fatalf("playgroup %d has id %d, a room's (%q) or a persona's", i+1, id, name)
		}
	}
}

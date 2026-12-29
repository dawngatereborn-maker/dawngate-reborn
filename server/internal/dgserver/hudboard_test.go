// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 the OpenDawngateServer contributors.

package dgserver

import (
	"encoding/json"
	"io"
	"testing"

	"dawngate/server/internal/gmshost"
	"dawngate/server/internal/hudstate"
	"dawngate/server/internal/logging"
	"dawngate/server/internal/uichannel"
)

type boardUI struct {
	subscribe uichannel.Handler
	sent      map[int64]any
}

func (u *boardUI) Handle(call string, h uichannel.Handler) {
	if call == "hud.subscribe" {
		u.subscribe = h
	}
}
func (u *boardUI) Send(user int64, event string, data any) bool {
	if event == "hud.board" {
		u.sent[user] = data
	}
	return true
}

// HUDBOARD: the host's facts become the scoreboard's rows by name, a lane without a number is null, and a movie that
// connects later asks for the last state.
func TestHudBoardPublish(t *testing.T) {
	ui := &boardUI{sent: map[int64]any{}}
	h := hudstate.New()
	h.Attach(ui)
	send := hudBoard(h, logging.New(io.Discard))
	send([]int64{7}, gmshost.Board{Vim: []int64{5010, 5035}, Lanes: [][]int64{{2001, 2011}, {}, {1004, 1009}},
		Seats: []gmshost.BoardSeat{{User: 7, Team: 1, Lane: 1, Streak: 3}, {User: 4, Team: 2, Dry: 2, Harass: 140}, {User: 99, Team: 2}}},
		map[int64]string{7: "Ann"}, map[int64]string{4: "Creature"})
	want := `{"vim":[5010,5035],"lanes":[[2001,2011],null,[1004,1009]],"players":[` +
		`{"name":"Ann","side":"blue","lane":1,"streak":3,"dry":0,"harass":0},` +
		`{"name":"BOT 4","shaper":"Creature","side":"red","lane":0,"streak":0,"dry":2,"harass":140}]}`
	if b, _ := json.Marshal(ui.sent[7]); string(b) != want {
		t.Fatalf("got  %s\nwant %s", b, want)
	}
	delete(ui.sent, 7)
	if err := ui.subscribe(7, json.RawMessage(`{"panel":"board"}`)); err != nil || ui.sent[7] == nil {
		t.Fatalf("subscribe: %v, sent %v", err, ui.sent[7])
	}
	send([]int64{7}, gmshost.Board{Lanes: [][]int64{{1, 2}}}, nil, nil) // two lanes missing: refused
	if b, _ := json.Marshal(ui.sent[7]); string(b) != want {
		t.Fatalf("a bad state replaced the good one: %s", b)
	}
}

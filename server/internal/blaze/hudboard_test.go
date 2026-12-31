// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 the OpenDawngateServer contributors.

package blaze

import (
	"testing"

	"dawngate/server/internal/gmshost"
)

// HUDBOARD: a heartbeat's scoreboard facts reach the match's humans when they changed; someone who left keeps a name.
func TestNoteBoardSendsOnChange(t *testing.T) {
	sent, to, who := 0, []int64{}, map[int64]string{}
	s := &Server{HudBoard: func(users []int64, b gmshost.Board, names, _ map[int64]string) {
		sent++
		to, who = users, names
	}}
	hg := &hostedGame{s: s, players: []*hostedPlayer{
		{p: Player{ID: 11, Name: "Ann"}}, {p: Player{ID: 12, Name: "Bo"}, removed: true},
	}}
	beat := func(vim int64) {
		hg.noteBoard(&gmshost.Board{Vim: []int64{vim, 500}, Seats: []gmshost.BoardSeat{{User: 11, Team: 1}}})
	}
	hg.noteBoard(nil) // an older host: nothing
	beat(500)
	beat(500)
	beat(620)
	if sent != 2 || len(to) != 1 || to[0] != 11 || who[12] != "Bo" {
		t.Fatalf("sent %d times to %v, names %v", sent, to, who)
	}
}

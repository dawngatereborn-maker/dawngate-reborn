// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 the OpenDawngateServer contributors.

package blaze

import (
	"testing"
	"time"

	"dawngate/server/internal/gmshost"
)

// G15: a player's newest shop step reaches that player alone and only on a change; a press reaches the host of the match
// the player is in, and nobody else's.
func TestShopUndoStepsAndPress(t *testing.T) {
	ts := newTCPServer(t, nil)
	sent := map[int64][]gmshost.UndoStep{}
	ts.s.HudUndo = func(user int64, step gmshost.UndoStep) { sent[user] = append(sent[user], step) }
	players := []*hostedPlayer{{p: Player{ID: 11}}, {p: Player{ID: 12}, removed: true}, {p: Player{ID: 13}}}
	hg, undos := setupUndoMatch(t, ts, players)

	if ts.s.UndoShopStep(11, 1) {
		t.Fatal("a press went to a host that reported no steps")
	}
	a := gmshost.UndoStep{User: 11, Seq: 4, Kind: 2, Item: "Advanced_Might.Item", Vim: 630, Can: true}
	b := gmshost.UndoStep{User: 13}
	hg.noteUndo([]gmshost.UndoStep{a, b, {User: 12, Seq: 9, Kind: 1}, {User: 99, Seq: 9, Kind: 1}})
	hg.noteUndo([]gmshost.UndoStep{a, b}) // the next heartbeat: nothing new
	hg.noteUndo(nil)                      // an update without steps keeps them
	if len(sent[11]) != 1 || sent[11][0] != a || len(sent[13]) != 1 || len(sent) != 2 {
		t.Fatalf("sent %v", sent)
	}
	if got, ok := ts.s.ShopStep(11); !ok || got != a {
		t.Fatalf("ShopStep %v %v", got, ok)
	}
	for _, user := range []int64{12, 99} {
		if _, ok := ts.s.ShopStep(user); ok || ts.s.UndoShopStep(user, 9) {
			t.Fatalf("user %d isn't in the match", user)
		}
	}
	if !ts.s.UndoShopStep(11, 4) {
		t.Fatal("the press was refused")
	}
	select {
	case u := <-undos:
		if u != (gmshost.UndoItem{User: 11, Seq: 4}) {
			t.Fatalf("the host got %+v", u)
		}
	case <-time.After(5 * time.Second):
		t.Fatal("the host got no undoItem")
	}
	a.Kind, a.Seq = 0, 0
	hg.noteUndo([]gmshost.UndoStep{a})
	if len(sent[11]) != 2 || sent[11][1].Kind != 0 {
		t.Fatalf("the end of the steps wasn't sent: %v", sent[11])
	}
}

// setupUndoMatch puts players into a hosted game on a fake host that reports the undoItem lines it gets.
func setupUndoMatch(t *testing.T, ts *tcpServer, players []*hostedPlayer) (*hostedGame, chan gmshost.UndoItem) {
	t.Helper()
	undos := make(chan gmshost.UndoItem, 8)
	hostReady := make(chan struct{})
	launcher := &gmshost.FakeLauncher{Run: func(env gmshost.Env, p *gmshost.FakeProcess) {
		gmshost.PlayHost(env, p, func(h *gmshost.HostConn, cg gmshost.CreateGame) error {
			if err := h.Send(gmshost.GameReady{Port: GMSPort}); err != nil {
				return err
			}
			close(hostReady)
			for {
				m, err := h.Recv(5 * time.Second)
				if err != nil {
					return nil
				}
				if u, ok := m.(gmshost.UndoItem); ok {
					undos <- u
				}
			}
		})
	}}
	mgr := gmshost.NewManager(gmshost.Config{Log: ts.s.Log, Launcher: launcher, Pool: gmshost.NewPool(GMSPort, GMSPort),
		HeartbeatTimeout: 10 * time.Second, ExitTimeout: time.Second})
	if err := mgr.Listen("127.0.0.1:0"); err != nil {
		t.Fatal(err)
	}
	t.Cleanup(mgr.Close)
	hg := &hostedGame{s: ts.s, game: Game{ID: ts.s.gameIDs.Add(1)}, state: GameStateInGame, players: players}
	ts.s.hosted.add(hg)
	mt, err := mgr.Start(gmshost.CreateGame{GameID: hg.game.ID, Level: HostedLevel, Mode: gmshost.ModeCustom}, gmshost.Events{})
	if err != nil {
		t.Fatal(err)
	}
	hg.mu.Lock()
	hg.match = mt
	hg.mu.Unlock()
	<-hostReady
	return hg, undos
}

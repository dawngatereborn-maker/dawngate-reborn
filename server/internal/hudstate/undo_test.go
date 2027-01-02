// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 the OpenDawngateServer contributors.

package hudstate

import (
	"encoding/json"
	"testing"

	"dawngate/server/internal/uichannel"
)

// G15: a subscribe asks the running match, and a press undoes only the channel's own player's step.
func TestShopUndo(t *testing.T) {
	ui := &fakeUI{h: map[string]uichannel.Handler{}}
	h := New()
	steps := map[int64]Undo{7: {On: true, Seq: 12, Kind: 2, Item: "Advanced_Might.Item", Vim: 630, Can: true, Slots: 1}}
	var pressed [][2]int64
	h.UseShop(Shop{
		Step: func(user int64) Undo { return steps[user] },
		Undo: func(user, seq int64) bool { pressed = append(pressed, [2]int64{user, seq}); return steps[user].On },
	})
	h.Attach(ui)
	sub := func(user int64) Undo {
		t.Helper()
		if err := ui.h["hud.subscribe"](user, json.RawMessage(`{"panel":"undo"}`)); err != nil {
			t.Fatal(err)
		}
		last := ui.sent[len(ui.sent)-1]
		if last.user != user || last.event != "hud.undo" {
			t.Fatalf("sent %+v", last)
		}
		return last.data.(Undo)
	}
	if got := sub(7); got != steps[7] {
		t.Fatalf("got %+v", got)
	}
	if sub(8).On {
		t.Fatal("a button without a match")
	}
	delete(steps, 7) // the match ended
	if sub(7).On {
		t.Fatal("an old match's step was kept")
	}
	steps[7] = Undo{On: true, Seq: 13}
	if err := ui.h["shop.undo"](7, json.RawMessage(`{"seq":13,"user":8}`)); err != nil || pressed[0] != [2]int64{7, 13} {
		t.Fatalf("press: %v %v", err, pressed)
	}
	if ui.h["shop.undo"](8, json.RawMessage(`{"seq":13}`)) == nil {
		t.Error("a press without a match passed")
	}
	n := len(pressed)
	for _, bad := range []string{`{"seq":0}`, `{"seq":-1}`, `{"seq":"x"}`, `{"seq":99999999999}`, `x`} {
		if ui.h["shop.undo"](7, json.RawMessage(bad)) == nil {
			t.Errorf("accepted %s", bad)
		}
	}
	if len(pressed) != n {
		t.Fatalf("bad presses reached the match: %v", pressed)
	}
}

func TestShopUndoWithoutMatches(t *testing.T) {
	_, ui := newHub(t)
	if ui.h["hud.subscribe"](7, json.RawMessage(`{"panel":"undo"}`)) != nil || ui.sent[0].data.(Undo).On {
		t.Fatalf("sent %+v", ui.sent)
	}
	if ui.h["shop.undo"](7, json.RawMessage(`{"seq":1}`)) == nil {
		t.Error("accepted a press")
	}
}

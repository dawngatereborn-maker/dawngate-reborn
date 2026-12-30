// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 the OpenDawngateServer contributors.
//
// The Tab scoreboard's details (HudBoard), shown while Ctrl is down or after a click on the button under the board: the
// two teams' vim, then every role somebody picked against the same role, as bars. Blue is the player's team, red the
// other one, gold the player.
package {
    import flash.display.Graphics;
    import flash.display.Shape;
    import flash.display.Sprite;
    import flash.geom.Rectangle;


    internal class BoardDetails {
        // the panel under the board (GAP lower) and the button, whose y counts from the board's lower edge
        internal static const X:Number = 194, GAP:Number = 4, W:Number = 1336, H:Number = 142;
        internal static const TAB_X:Number = 804, TAB_W:Number = 116, TAB_H:Number = 22, TAB_Y:Number = 146;
        private static const ROLES:Array = ["Gladiator", "Predator", "Hunter", "Tactician"];
        private static const VIM_X:Number = 223, VIM_W:Number = 250, FIRST:Number = 499, END:Number = 1501;

        private var b:HudBoard, all:Sprite, tab:Sprite, base:Sprite, veil:Shape;
        private var bars:Array = [], heads:Array = [], none:Array = [], lead:Object, leadFlame:Sprite;
        private var baseKey:String = "", lastKey:String = "", same:int = 0;
        private var spots:Array = []; // what the mouse finds, in the panel's own places

        public function BoardDetails(board:HudBoard, into:Sprite, ground:Sprite) {
            b = board;
            all = BoardInk.layer(into);
            all.visible = false;
            base = ground; // it takes the mouse; HudBoard places it
            var i:int;
            for (i = 0; i < 12; i++) { // 0 and 1 the teams, then one a player
                bars.push(bar(i < 2));
            }
            veil = BoardInk.shape(all);
            for each (var q:Object in bars) { // over the dark ends of the bars
                q.word = BoardInk.text(all, 16, BoardInk.WORD, true);
                q.num = BoardInk.text(all, 18, BoardInk.NUMBER, true);
                q.flame = BoardInk.flame(all, 17);
            }
            for (i = 0; i < 4; i++) {
                heads.push({pic: BoardInk.pic(all), name: BoardInk.text(all, 17), by: BoardInk.text(all, 13.5), flame: BoardInk.flame(all, 18)});
                none.push(BoardInk.text(all, 15), BoardInk.text(all, 15));
            }
            lead = BoardInk.text(all, 22);
            leadFlame = BoardInk.flame(all, 24);
            tab = BoardInk.layer(into);
            var g:Graphics = BoardInk.shape(tab).graphics;
            BoardInk.rect(g, 0x9A7638, 1, TAB_X, 0, TAB_W, TAB_H);
            BoardInk.fade(g, [0x2A1F10, 0x120D06], [1, 1], [0, 255], TAB_X + 1, 1, TAB_W - 2, TAB_H - 2, true);
            BoardInk.put(BoardInk.text(tab, 15), "Details", TAB_X + TAB_W * 0.5, 11, 0.5, 0xF4E9CF);
        }

        // A bar shows its fill at full length; its end is covered in the track's color (a mask would have to be drawn
        // again at every change).
        private function bar(team:Boolean):Object {
            return {fill: BoardInk.art(all, new Rectangle(), 1, 1), pic: team ? null : BoardInk.pic(all)};
        }

        // the board opened: its pictures are loaded anew
        internal function again():void {
            lastKey = "";
        }

        internal function draw():void {
            var on:Boolean = b.wide;
            if (all.visible != on) {
                all.visible = on;
            }
            tab.y = b.height + (on ? TAB_Y : 0);
            if (!on) {
                lastKey = "";
                return;
            }
            all.y = b.height;
            var vims:Array = b.server != null ? b.ours(b.server.vim) : null;
            var plan:Array = groups(), key:String = String(vims != null), i:int;
            for each (var p:Object in plan) {
                key += "|" + p.role + p.cols;
            }
            var fresh:Boolean = key != baseKey, g:Graphics = base.graphics;
            // the same numbers for a while (pictures and texts can need a few looks): nothing to draw
            var now:String = key + "|" + vims + "|" + b.own;
            for each (p in plan) {
                now += "|" + p.by + p.most;
                for each (var one:Object in p.us.concat(p.them)) {
                    now += "," + one.o.url + one.v;
                }
            }
            same = now == lastKey ? same + 1 : 0;
            lastKey = now;
            if (same > 9) {
                return;
            }
            baseKey = key;
            if (fresh) {
                g.clear();
                BoardInk.frame(g, 0, 0, W, H); // from its own 0,0 on: a piece takes the mouse from there
            }
            veil.graphics.clear();
            spots = [];
            for (i = 0; i < bars.length; i++) {
                bars[i].on = false;
            }
            for (i = 0; i < 4; i++) {
                heads[i].on = i < plan.length;
            }
            BoardInk.hide(none);
            teams(vims, fresh);
            var first:Number = vims != null ? FIRST : VIM_X, sum:Number = 0, n:int = 0, next:int = 2;
            for each (p in plan) {
                n += p.cols;
            }
            var tight:Boolean = n > 5;
            for each (p in plan) {
                p.part = p.cols > 1 ? p.cols * 0.95 : tight ? 1.12 : 1;
                sum += p.part;
            }
            var x:Number = first;
            for (i = 0; i < plan.length; i++) {
                p = plan[i];
                var w:Number = (END - first - 26 * (plan.length - 1)) / sum * p.part;
                if (fresh && (i > 0 || vims != null)) {
                    BoardInk.rect(g, 0x2C5F62, 0.4, x - 14 - X, 23 - GAP, 1, 104);
                }
                next = block(p, i, x, w, tight, next, fresh);
                x += w + 26;
            }
            for each (var q:Object in bars) {
                if (!q.on) {
                    fill(q, -1, 0, 0, 0, 0, 0, false);
                    BoardInk.hide([q.word, q.num]);
                    q.flame.visible = false;
                    if (q.pic != null) {
                        BoardInk.show(q.pic, "", 0, 0, 0);
                    }
                }
            }
            for each (q in heads) {
                if (!q.on) {
                    BoardInk.hide([q.name, q.by]);
                    BoardInk.show(q.pic, "", 0, 0, 0);
                    q.flame.visible = false;
                }
            }
        }

        // the roles somebody plays: {role, by, cols, us, them}, both sides sorted by what the role is measured by
        private function groups():Array {
            // the bonus from the start on, also at 0: another measure in the middle of a match would only confuse
            var out:Array = [], bonus:Boolean = b.server != null && b.server.vim != null, o:Object;
            for each (var r:String in ROLES) {
                var g:Object = {role: r, by: r == "Predator" ? "kills joined" : r != "Tactician" ? "last hits" : bonus ? "harass bonus" : "assists", us: [], them: [], most: 1};
                for each (o in b.rows) {
                    if (o.used && o.role == r) {
                        var v:int = r == "Predator" ? o.nums[0] + o.nums[2] : r != "Tactician" ? o.nums[3] : bonus ? b.tactician(o) : o.nums[2];
                        g[o.left ? "us" : "them"].push({o: o, v: v});
                        g.most = Math.max(g.most, v);
                    }
                }
                g.vim = g.by == "harass bonus";
                g.us.sortOn("v", Array.NUMERIC | Array.DESCENDING);
                g.them.sortOn("v", Array.NUMERIC | Array.DESCENDING);
                g.cols = Math.max(g.us.length, g.them.length);
                if (g.cols > 0) {
                    out.push(g);
                }
            }
            return out;
        }

        private function teams(v:Array, fresh:Boolean):void {
            if (v == null) {
                BoardInk.hide([lead]);
                leadFlame.visible = false;
                return;
            }
            var d:Number = v[0] - v[1], even:Boolean = Math.abs(d) < 50, most:Number = Math.max(1, v[0], v[1]);
            BoardInk.move(leadFlame, VIM_X, 21);
            BoardInk.put(lead, even ? "Even" : BoardInk.thousands(d) + (d > 0 ? " vim ahead" : " vim behind"), VIM_X + 24.4, 33.6, 0,
                even ? 0xF4F2EC : d > 0 ? 0x4DB2F7 : 0xFF5746);
            for (var i:int = 0; i < 2; i++) {
                var q:Object = bars[i], y:Number = 54 + 41 * i;
                if (fresh) {
                    track(VIM_X + 1, y, 248, 32);
                }
                q.on = true;
                var ink:uint = v[i] < most ? 0xB8B8B8 : 0xFFFFFF;
                var w:Number = fill(q, i, VIM_X + 1, y, 248, 32, v[i] / most, v[i] < most);
                var ww:Number = BoardInk.put(q.word, b.team(i == 0) + " team", VIM_X + 11, y + 15.2, 0, ink);
                var says:String = v[i] < 1000 ? String(Math.round(v[i])) : BoardInk.thousands(v[i]);
                var at:Number = Math.max(VIM_X + 2 + w - 10, VIM_X + 11 + ww + 26 + q.num.w); // a short bar: beside the word
                var nw:Number = BoardInk.put(q.num, says, at, y + 16.2, 1, ink);
                BoardInk.move(q.flame, at - nw - 16.6, y + 6.5);
            }
            spots.push({x: VIM_X - 6, y: 14, w: VIM_W + 12, h: 118, z: {kind: "teams", a: v[0], b: v[1]}});
        }

        // one role: its heading, our players in the upper line and theirs in the lower one. Returns the next free bar.
        private function block(g:Object, n:int, x:Number, w:Number, tight:Boolean, next:int, fresh:Boolean):int {
            var h:Object = heads[n], c:int = g.cols, narrow:Boolean = w / c < 108, few:Boolean = w / c < 148;
            var gap:Number = narrow ? 11 : 16, cell:Number = (w - gap * (c - 1)) / c, face:Number = narrow ? 38 : 41;
            var first:Object = g.us.length > 0 ? g.us[0] : g.them[0];
            BoardInk.show(h.pic, HudBoard.path(first.o.roleUrl), x, 22, 24);
            var at:Number = x + (tight ? 30 : 32), nw:Number = BoardInk.put(h.name, g.role + "s", at, 34.1, 0, 0xF4F2EC, tight ? 15.5 : 17);
            at += nw + (tight ? 6 : 8);
            // what is counted, as long as it fits before the next role's line
            var room:Number = x + w + 6 - at - (g.vim && few ? 24 : 0), long:Number = 0;
            for each (var by:String in g.vim ? [g.by, "harass", ""] : [g.by, ""]) {
                long = BoardInk.put(h.by, by, at, 33.8, 0, 0x9AA39E, tight ? 12.5 : 13.5);
                if (long <= room) {
                    break;
                }
            }
            at += long + 8;
            if (g.vim && few) {
                BoardInk.move(h.flame, at, 25);
            } else {
                h.flame.visible = false;
            }
            spots.push({x: x, y: 18, w: w, h: 28, z: {kind: "", role: g.role, by: g.by}});
            for (var side:int = 0; side < 2; side++) {
                var list:Array = side == 0 ? g.us : g.them, y:Number = 56 + 41 * side;
                if (list.length == 0) {
                    BoardInk.put(none[n * 2 + side], "No " + g.role, x, y + 14, 0, 0x8B9590);
                }
                for (var i:int = 0; i < list.length && next < bars.length; i++) {
                    var p:Object = list[i], q:Object = bars[next++], cx:Number = x + i * (cell + gap);
                    q.on = true;
                    if (fresh) {
                        BoardInk.ring(base.graphics, 0x35423F, 1, cx - X, y - 5 - GAP, 38, 38, 1);
                        BoardInk.rect(base.graphics, 0x000000, 1, cx + 1 - X, y - 4 - GAP, 36, 36);
                    }
                    BoardInk.show(q.pic, HudBoard.path(p.o.url), cx + 2, y - 3, 34);
                    if (fresh) {
                        track(cx + face, y, cell - face, 28);
                    }
                    fill(q, p.o.me ? 2 : side, cx + face, y, cell - face, 28, p.v / g.most, !p.o.me && p.v < g.most);
                    var tx:Number = cx + face + (narrow ? 6 : 10);
                    if (g.vim && !few) {
                        BoardInk.move(q.flame, tx, y + 4.5);
                        tx += 16.6;
                    } else {
                        q.flame.visible = false;
                    }
                    BoardInk.hide([q.word]);
                    BoardInk.put(q.num, p.v < 1000 ? String(p.v) : BoardInk.thousands(p.v), tx, y + 14, 0, !p.o.me && p.v < g.most ? 0xB8B8B8 : 0xFFFFFF, narrow ? 16 : 18);
                    spots.push({x: cx, y: y - 5, w: cell, h: 38, z: {kind: "", bar: p.o, v: p.v, by: g.by, vim: g.vim}});
                }
            }
            return next;
        }

        private function track(x:Number, y:Number, w:Number, h:Number):void {
            var g:Graphics = base.graphics;
            BoardInk.rect(g, 0x35423F, 1, x - 1 - X, y - 1 - GAP, w + 2, h + 2);
            BoardInk.rect(g, 0x000000, 1, x - X, y - GAP, w, h);
        }

        // Fill number which (ours, theirs, the player's), part 0 to 1 of the track, never shorter than its text; none for 0. Returns its width.
        private function fill(q:Object, which:int, x:Number, y:Number, w:Number, h:Number, part:Number, quiet:Boolean):Number {
            if (which < 0 || part <= 0) {
                q.fill.visible = false;
                return 0;
            }
            var full:Number = w - 2, long:Number = full * Math.max(0.26, Math.min(1, part)), g:Graphics = veil.graphics;
            BoardInk.cut(q.fill, new Rectangle(0, which * BoardInk.FILL_H, Math.min(BoardInk.FILL_W, full * BoardInk.FILL_H / (h - 2)), BoardInk.FILL_H), full, h - 2);
            BoardInk.move(q.fill, x + 1, y + 1);
            if (quiet) {
                BoardInk.rect(g, 0x000000, 0.28, x + 1, y + 1, long, h - 2);
            }
            BoardInk.rect(g, 0xFFFFFF, 0.25, x + 1, y + 1, long, 1);
            BoardInk.rect(g, 0x000000, 0.4, x + 1, y + h - 2, long, 1);
            if (long < full) {
                BoardInk.rect(g, 0xFFFFFF, 0.35, x + long, y + 1, 1, h - 2);
                BoardInk.rect(g, 0x000000, 1, x + 1 + long, y + 1, full - long, h - 2);
                BoardInk.rect(g, 0x050808, 1, x + 2 + long, y + 4, full - long - 1, h - 5);
            }
            return long;
        }

        internal function find(x:Number, y:Number):Object {
            var low:Number = b.height + (b.wide ? TAB_Y : 0);
            if (HudBoard.within(x, y, TAB_X, low, TAB_W, TAB_H)) {
                return {kind: "own", tab: true};
            }
            y -= b.height;
            if (!b.wide || !HudBoard.within(x, y, X, GAP, W, H)) {
                return null;
            }
            for each (var s:Object in spots) {
                if (HudBoard.within(x, y, s.x, s.y, s.w, s.h)) {
                    return s.z;
                }
            }
            return {kind: ""};
        }
    }
}

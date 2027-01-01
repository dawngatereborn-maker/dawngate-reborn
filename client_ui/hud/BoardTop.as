// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 the OpenDawngateServer contributors.
//
// The top of the Tab scoreboard (HudBoard): the teams' names and kills, each jungle's three buff camps with the time
// until they are back, the neutral Money Pigs and the Parasite between the scores, the column headings; and the middle
// column with each lane's vim lead, once the match server sends it.
//
// The times are the ones the minimap already shows (HudInfoPing.updateJungleCampTimers): the server only tells what the
// player's team has seen.
package {
    import flash.display.Graphics;
    import flash.display.Shape;
    import flash.display.Sprite;
    import flash.external.ExternalInterface;
    import flash.utils.getTimer;

    import opendawngate.Str;

    internal class BoardTop {
        // our jungle's camp, the first of each pair in the server's list for the mortal team, the second for the spirit team
        private static const BUFFS:Array = [
            {pic: "Buff_Green", at: 0, name: "Power", camp: "Scarscale the Great", x: 378, x2: 1302,
                says: "Grants 15 Power and increases your total Power by 10%."},
            {pic: "Buff_Blue", at: 2, name: "Haste", camp: "The Shroomling Queen", x: 428, x2: 1252,
                says: "Passively grants 20 Haste. Using an ability will grant an additional 20 Haste for 3 seconds."},
            {pic: "Buff_Orange", at: 4, name: "Armor", camp: "The Ugger Chieftain", x: 478, x2: 1202,
                says: "Passively grants 20 Armor. Dealing damage grants 1% Damage Reduction for 3 seconds. This effect stacks up to 10 times for a total of 10% Damage Reduction."}];
        private static const PIGS_TOP:int = 7, PIGS_BOTTOM:int = 6;
        private static const ICONS:String = "UI/Icons/DGBuffIcons/textures/";
        private static const HEADS:Array = [["Ult", 122], ["Items", 270.5], ["Consumables", 441.5], ["Spell Book", 552], ["K / D / A", 672], ["Last hits", 762.5]];
        private static const HEADS_2:Array = [["Last hits", 961.5], ["K / D / A", 1052], ["Spell Book", 1172], ["Consumables", 1282.5], ["Items", 1453.5], ["Ult", 1602]];
        private static const MID:Number = 862;

        private var b:HudBoard, pictures:Sprite, veils:Sprite;
        private var camps:Array = [];
        private var names:Array, kills:Array;
        private var midHead:Object, lanes:Array = [], marks:Shape, marksKey:String = "";
        private var polledAt:int = -100000;
        internal var spans:Array = []; // of the lanes: {name, y, h, a, b} (a, b: vim of both sides, NaN when there is no number)

        public function BoardTop(board:HudBoard, into:Sprite) {
            b = board;
            var top:Sprite = BoardInk.layer(into), i:int, o:Object;
            pictures = BoardInk.layer(top); // each kind of piece together, as in the rows (HudBoard.take)
            veils = BoardInk.layer(top);
            var s:Sprite = BoardInk.layer(top);
            for each (var c:Object in BUFFS) {
                camp(s, c, true, c.x, 29, 44, 16);
                camp(s, c, false, c.x2, 29, 44, 16);
            }
            camp(s, null, true, 780, 25, 40, 15).index = PIGS_TOP;
            camp(s, null, false, 904, 25, 40, 15).index = PIGS_BOTTOM;
            camp(s, null, true, 838, 27, 48, 17).parasite = true;
            names = [BoardInk.text(s, 25, BoardInk.TITLE), BoardInk.text(s, 25, BoardInk.TITLE)];
            kills = [BoardInk.text(s, 50, BoardInk.NUMBER), BoardInk.text(s, 50, BoardInk.NUMBER)];
            BoardInk.put(BoardInk.text(s, 13), "Top", 800, 74.6, 0.5, 0xC3C9C4);
            BoardInk.put(BoardInk.text(s, 13), "Bottom", 924, 74.6, 0.5, 0xC3C9C4);
            for each (var h:Array in HEADS.concat(HEADS_2)) {
                BoardInk.put(BoardInk.text(s, 14), h[0], h[1], 109.1, 0.5, BoardInk.LABEL);
            }
            midHead = BoardInk.text(s, 14);
            marks = BoardInk.shape(s);
            for (i = 0; i < 3; i++) {
                lanes.push({label: BoardInk.text(s, 15), lead: BoardInk.text(s, 24, BoardInk.NUMBER)});
            }
        }

        private function camp(into:Sprite, c:Object, ours:Boolean, x:Number, y:Number, w:Number, size:Number):Object {
            var o:Object = {c: c, ours: ours, x: x, y: y, w: w, index: 0, parasite: false, left: 0, key: ""};
            if (c != null || w == 48) {
                o.pic = BoardInk.pic(pictures);
            } else {
                o.art = BoardInk.art(pictures, BoardInk.PIGS_AT, w, w);
            }
            o.veil = BoardInk.shape(veils);
            o.veil.visible = false;
            BoardInk.rect(o.veil.graphics, 0x000000, 0.64, x, y, w, w);
            o.time = BoardInk.text(into, size, BoardInk.NUMBER, true);
            camps.push(o);
            return o;
        }

        // the strip behind it, in the board's own background
        internal function back(g:Graphics):void {
            BoardInk.fade(g, [0x0D3A5A, 0x0D3A5A, 0x5A100C, 0x5A100C], [0.44, 0, 0, 0.44], [0, 117, 138, 255], 11, 11, 1702, 80, false);
            BoardInk.rect(g, 0x2C5F62, 0.4, 11, 90, 1702, 1);
            for each (var o:Object in camps) {
                BoardInk.rect(g, 0x000000, 0.6, o.x, o.y, o.w, o.w);
                if (o.c != null) {
                    BoardInk.rect(g, o.ours ? 0x2F9FF5 : 0xF0382B, 1, o.x + 1, o.y + o.w, o.w - 2, 2);
                }
            }
        }

        internal function draw():void {
            var now:int = getTimer(), k:Array = [0, 0], o:Object;
            if (now - polledAt > 480 || now < polledAt) {
                polledAt = now;
                poll();
            }
            for each (o in b.rows) {
                if (o.used) {
                    k[o.left ? 0 : 1] += o.nums[0];
                }
            }
            BoardInk.put(names[0], title(true), 670, 53, 1, BoardInk.PLAIN);
            BoardInk.put(names[1], title(false), 1054, 53, 0, BoardInk.PLAIN);
            BoardInk.put(kills[0], String(k[0]), 722, 50, 0.5, 0x2F9FF5);
            BoardInk.put(kills[1], String(k[1]), 1002, 50, 0.5, 0xF0382B);
            for each (o in camps) {
                if (o.pic != null) {
                    BoardInk.show(o.pic, ICONS + (o.parasite ? "Buff_Parasite" : o.c.pic) + ".dds", o.x, o.y, o.w);
                } else {
                    BoardInk.move(o.art, o.x, o.y);
                }
                if (o.veil.visible != o.left > 0) {
                    o.veil.visible = o.left > 0;
                }
                time(o);
            }
            middle();
        }

        private static function time(o:Object):void {
            BoardInk.put(o.time, o.left > 0 ? BoardInk.clock(o.left) : "", o.x + o.w * 0.5, o.y + o.w * 0.5 - 0.3, 0.5, o.parasite ? 0xBFC4BF : 0xE6EAE6);
        }

        // between two readings
        internal function count():void {
            for each (var o:Object in camps) {
                var left:int = BoardInk.left(o, "end", o.left);
                if (left != o.left) {
                    o.left = left;
                    time(o);
                }
            }
        }

        private function title(ours:Boolean):String {
            return team(ours) + " Team";
        }

        // Your and Enemy, for a spectator the teams' own names
        internal function team(ours:Boolean):String {
            return b.own != "" ? (ours ? "Your" : "Enemy") : spirit(b.leftSide == "mcRed" ? !ours : ours) ? "Spirit" : "Mortal";
        }

        // the blue rows are the mortal team's, unless the game's own heading says otherwise
        private function spirit(blue:Boolean):Boolean {
            return b.heading("mcBlue").indexOf("Spirit") >= 0 == blue;
        }

        // ---- the times ----

        private function poll():void {
            var secs:Array = [];
            for (var i:int = 0; i < 22; i++) {
                secs.push(0);
            }
            camptimes("modifier_DG_CampTimer1", secs);
            if (b.own == "") {
                camptimes("modifier_DG_CampTimer2", secs);
            }
            var mortalLeft:Boolean = !spirit(b.leftSide == "mcBlue");
            for each (var o:Object in camps) {
                if (o.parasite) {
                    var says:String = describe("modifier_DG_ParasiteTimer");
                    o.known = says.indexOf("dgpara ") >= 0;
                    o.left = BoardInk.even(o, "end", after(says, "dgpara "));
                } else {
                    o.left = BoardInk.even(o, "end", secs[o.c == null ? o.index : o.c.at + (o.ours == mortalLeft ? 0 : 1)]);
                }
            }
        }

        private static function describe(id:String):String {
            try {
                var v:* = ExternalInterface.call("Global.GetAbilityDescription", id);
                if (v != null) {
                    return Str.plain(String(v));
                }
            } catch (err:Error) {
            }
            return "";
        }

        private static function after(s:String, tag:String):int {
            var i:int = s.indexOf(tag);
            var n:Number = i < 0 ? 0 : parseInt(s.substr(i + tag.length), 10);
            return isNaN(n) || n < 0 ? 0 : n;
        }

        // "dgj a,b,...": eleven numbers of two times each, 9 bits a time
        private static function camptimes(id:String, into:Array):void {
            var s:String = describe(id), i:int = s.indexOf("dgj ");
            var list:Array = i < 0 ? [] : s.substr(i + 4).split(",");
            for (i = 0; i < 11 && i < list.length; i++) {
                var n:int = parseInt(list[i], 10);
                if (n > 0) {
                    into[2 * i] = Math.max(into[2 * i], n & 511);
                    into[2 * i + 1] = Math.max(into[2 * i + 1], n >> 9 & 511);
                }
            }
        }

        // ---- the lanes ----

        private function middle():void {
            var on:Boolean = b.server != null && b.server.vim != null, vims:Array = on ? b.server.lanes : null;
            BoardInk.put(midHead, on ? "Vim lead" : "", MID, 109.1, 0.5, BoardInk.LABEL);
            measure(vims);
            var key:String = "";
            for (var i:int = 0; i < 3; i++) {
                var l:Object = lanes[i], s:Object = on && i < spans.length ? spans[i] : null;
                if (s == null) {
                    BoardInk.hide([l.label, l.lead]);
                    continue;
                }
                var known:Boolean = !isNaN(s.a), d:Number = known ? s.a - s.b : 0, even:Boolean = Math.abs(d) < 50;
                BoardInk.put(l.label, s.name, MID, s.y + s.h * 0.5 - 16.4, 0.5, BoardInk.DIM);
                var w:Number = BoardInk.put(l.lead, !known ? "–" : even ? "Even" : BoardInk.thousands(d), MID, s.y + s.h * 0.5 + 11.6, 0.5,
                    !known || even ? BoardInk.DIM : d > 0 ? BoardInk.US : BoardInk.THEM);
                key += [s.y, s.h, known && !even ? d > 0 ? 1 : 2 : 0, w].join(",") + "|";
            }
            if (key == marksKey) {
                return;
            }
            marksKey = key;
            var g:Graphics = marks.graphics;
            g.clear();
            for (i = 0; on && i < spans.length; i++) {
                s = spans[i];
                if (i > 0) {
                    BoardInk.rect(g, 0x2C5F62, 0.53, 828, s.y, 68, 1);
                }
                d = isNaN(s.a) ? 0 : s.a - s.b;
                w = lanes[i].lead.w;
                if (Math.abs(d) >= 50) {
                    BoardInk.wedge(g, d > 0 ? BoardInk.US : BoardInk.THEM, d > 0 ? MID - w * 0.5 - 13 : MID + w * 0.5 + 6, s.y + s.h * 0.5 + 12, 7, 12, d > 0);
                }
            }
        }

        // which rows belong to which lane. A lane only has a number when both sides have as many players in it.
        private function measure(vims:Array):void {
            var n:Array = [[0, 0, 0, 0], [0, 0, 0, 0]], most:int = 0, o:Object;
            for each (o in b.rows) {
                if (o.used) {
                    n[o.left ? 0 : 1][o.lane]++;
                    most = Math.max(most, o.place + 1);
                }
            }
            var known:Boolean = vims != null && n[0][0] + n[1][0] == 0, same:Boolean = known;
            for (var i:int = 1; i < 4; i++) {
                same = same && n[0][i] == n[1][i];
            }
            spans = [];
            var at:int = 0, left:int = most, usual:Array = [2, 2, 1];
            for (i = 0; i < 3 && left > 0; i++) {
                var rows:int = Math.min(left, same ? n[0][i + 1] : usual[i]);
                if (rows > 0) {
                    var v:Array = known && n[0][i + 1] > 0 && n[0][i + 1] == n[1][i + 1] ? b.ours(vims[i]) : null;
                    spans.push({name: ["Top lane", "Bottom lane", "Hunters"][i], y: HudBoard.ROWS_Y + at * HudBoard.ROW_STEP, h: rows * HudBoard.ROW_STEP,
                        a: v != null ? v[0] : NaN, b: v != null ? v[1] : NaN});
                    at += rows;
                    left -= rows;
                }
            }
        }

        // ---- the mouse ----

        internal function find(x:Number, y:Number):Object {
            for each (var o:Object in camps) {
                if (HudBoard.within(x, y, o.x - 2, o.y - 2, o.w + 4, o.w + (o.c == null && !o.parasite ? 20 : 6))) {
                    if (o.parasite) {
                        return {kind: "parasite", left: o.left, known: o.known === true};
                    }
                    return {kind: "camp", left: o.left, ours: o.ours, pigs: o.c == null, name: o.c != null ? o.c.name : "", camp: o.c != null ? o.c.camp : "",
                        says: o.c != null ? o.c.says : "", top: o.index == PIGS_TOP, sides: b.own != ""};
                }
            }
            if (y < 91) {
                return {kind: ""};
            }
            if (y < HudBoard.ROWS_Y) {
                for each (var h:Array in HEADS.concat(HEADS_2)) {
                    if (Math.abs(x - h[1]) < 48) {
                        return {kind: "", head: h[0]};
                    }
                }
                return {kind: ""};
            }
            if (b.server != null && b.server.vim != null && x >= 804 && x < 920) {
                for each (var s:Object in spans) {
                    if (y >= s.y && y < s.y + s.h) {
                        return {kind: isNaN(s.a) ? "" : "lane", lane: s.name, a: s.a, b: s.b};
                    }
                }
            }
            return null;
        }
    }
}

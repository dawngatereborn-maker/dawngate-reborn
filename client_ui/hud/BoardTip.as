// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 the OpenDawngateServer contributors.
//
// The Tab scoreboard's own hover texts (HudBoard): players, ultimates, timers, lanes, the details. Items, consumables,
// spells and roles keep the game's tooltips.
package {
    import flash.display.Graphics;
    import flash.display.Shape;
    import flash.display.Sprite;
    import flash.text.TextField;
    import flash.text.TextFormat;

    import opendawngate.HudKit;

    internal class BoardTip {
        private static const WIDE:Number = 342, PAD:Number = 14, MAX:int = 12;
        private static const COLOR:Object = {t: 0xFFE09A, p: 0xD8D8D8, f: 0x9AA7B0, h: 0xFFCF6B, r: 0xD8D8D8};
        private static const SIZE:Object = {t: 17, p: 14.5, f: 14, h: 14.5, r: 14.5};
        private static const HEADS:Object = {
            "Ult": "The round icon. Gold ring: ready. Dark with a number: seconds until it is back. Enemy cooldowns are not shown.",
            "Items": "Six places.", "Consumables": "Two places.", "Spell Book": "Up to three spells, at levels 1, 10 and 20.",
            "K / D / A": "Kills, deaths and assists.",
            "Last hits": "Killing blows on lane minions and jungle creatures. They pay vim, and they are not Shaper kills."};
        private static const MEASURES:Object = {"last hits": "last hits", "kills joined": "kills joined", "assists": "assists", "harass bonus": "vim from the Tactician role bonus"};

        private var b:HudBoard, all:Sprite, back:Shape;
        private var left:Array = [], right:Array = [];
        private var key:String = "", w:Number = 0, h:Number = 0;

        public function BoardTip(board:HudBoard, into:Sprite) {
            b = board;
            all = BoardInk.layer(into);
            all.visible = false;
            back = BoardInk.shape(all);
            for (var i:int = 0; i < MAX; i++) {
                left.push(field());
                right.push(field());
            }
        }

        private function field():TextField {
            var t:TextField = new TextField();
            HudKit.noHit(t);
            t.embedFonts = true;
            t.selectable = false;
            t.multiline = true;
            t.visible = false;
            all.addChild(t);
            return t;
        }

        internal function hide():void {
            if (all.visible) {
                all.visible = false;
            }
        }

        // z: what is under the mouse (HudBoard.find); x, y: the mouse, in the board's units
        internal function show(z:Object, x:Number, y:Number):void {
            var says:Array = text(z);
            if (says == null) {
                hide();
                return;
            }
            var k:String = "";
            for each (var l:Array in says) {
                k += l.join("~") + "|";
            }
            if (k != key) {
                key = k;
                write(says);
            }
            var u:Number = b.unit, sw:Number = b.right, top:Number = b.top;
            if (Math.abs(all.scaleX - u) > 0.002) {
                all.scaleX = all.scaleY = u;
            }
            all.x = Math.round(Math.min(x + 18 * u, sw - (w + 10) * u));
            all.y = Math.round(y - (h + 12) * u > top + 8 * u ? y - (h + 12) * u : y + 22 * u);
            if (!all.visible) {
                all.visible = true;
            }
        }

        private function write(says:Array):void {
            var y:Number = 11, i:int, wide:Number = 0, pairs:Number = 0;
            for (i = 0; i < MAX; i++) {
                var on:Boolean = i < says.length, two:Boolean = on && says[i][0] == "r", l:TextField = left[i], r:TextField = right[i];
                l.visible = on;
                r.visible = two;
                if (!on) {
                    continue;
                }
                put(l, says[i][1], says[i][0], COLOR[says[i][0]], two ? 0 : WIDE);
                if (two) {
                    put(r, says[i][2], "r", 0xFFFFFF, 0);
                    pairs = Math.max(pairs, l.textWidth + 26 + r.textWidth);
                } else {
                    wide = Math.max(wide, l.textWidth);
                }
            }
            wide = Math.ceil(Math.max(wide, pairs));
            for (i = 0; i < says.length && i < MAX; i++) {
                l = left[i];
                r = right[i];
                y += i > 0 ? (says[i][0] == "r" && says[i - 1][0] == "r" ? 2 : 6) : 0;
                l.x = PAD - 2;
                l.y = y - 2;
                if (r.visible) {
                    r.x = PAD - 2 + wide - r.textWidth;
                    r.y = y - 2;
                }
                y += l.textHeight;
            }
            w = wide + 2 * PAD;
            h = y + 11;
            var g:Graphics = back.graphics;
            g.clear();
            BoardInk.rect(g, 0x35373C, 1, -1, -1, w + 2, h + 2);
            BoardInk.rect(g, 0x0D0E14, 1, 0, 0, w, h);
        }

        private function put(t:TextField, s:String, kind:String, rgb:uint, wrap:Number):void {
            var f:TextFormat = new TextFormat(BoardInk.WORD, SIZE[kind], rgb);
            f.leading = 2;
            t.defaultTextFormat = f;
            t.wordWrap = wrap > 0;
            t.width = wrap > 0 ? wrap + 4 : 700;
            t.height = 300;
            t.text = s;
            t.setTextFormat(f);
            t.height = t.textHeight + 8;
        }

        // ---- what it says: [kind, text, value]: t title, p text, f quiet, h gold, r a line with a value ----

        private static const CLICK:Array = ["f", "Click to tell your team."];

        private function text(z:Object):Array {
            var o:Object = z.row, tell:Boolean = b.own != "";
            if (z.head != null) {
                return [["t", z.head], ["p", HEADS[z.head]]];
            }
            if (z.grip) {
                return [["t", "Move this row"], ["p", "Drag it up or down: top lane first, then bottom lane, the Hunter last. Only you see your order."]];
            }
            if (z.tab) {
                return [["t", "Details"], ["p", "Hold Ctrl to look, or click here to keep them open."]];
            }
            if (z.role != null && o == null) {
                return [["t", z.role + "s"], ["p", "Compared by " + z.by + "."]];
            }
            if (z.bar != null) {
                return [["t", z.bar.who], ["p", z.bar.shaper + ": " + z.v + " " + MEASURES[z.by]]];
            }
            switch (z.kind) {
            case "name":
            case "level":
            case "pay":
                return tell ? facts(o).concat([CLICK]) : facts(o);
            case "ult":
                if (o.enemy !== true && o.ally) {
                    return [["t", "Ultimate"], ["p", z.left == -1 ? "Not learned yet." : z.left > 0 ? "Back in " + time(z.left) + "." : z.left == 0 ? "Ready." : z.left == -2 ? "On cooldown." : "No word yet."], CLICK];
                }
                return [["t", "Ultimate"], ["p", tell ? "Enemy cooldowns are not shown. Click if you saw it used." : "Cooldowns are not shown to spectators."]];
            case "parasite":
                return end([["t", "The Parasite"], ["p", "Slaying the Parasite gives your team a large amount of Vim. Some evolutions of the Parasite will also grant a powerful Buff."],
                    ["p", parasite(z)]], tell);
            case "camp":
                return end(camp(z), tell);
            case "lane":
                return end([["t", z.lane], ["p", "The lead in total vim: all that was earned, spent or not. Blue: " + (tell ? "your side" : "the left side") + " leads. Red: " +
                    (tell ? "the enemy" : "the right side") + " leads. Drag a row if somebody is in the wrong lane."]], tell);
            case "teams":
                return end([["t", "Team vim"], ["p", "All the vim each team has earned, spent or not. Only team totals, never a player's."]], tell);
            }
            if (z.empty && z.cell >= 8) {
                return [["t", "Empty spell place"], ["p", "Opens at level " + [1, 10, 20][z.cell - 8] + "."]];
            }
            return null;
        }

        private static function end(l:Array, tell:Boolean):Array {
            if (tell) {
                l.push(CLICK);
            }
            return l;
        }

        private static function time(s:int):String {
            return s > 99 ? BoardInk.clock(s) : s + " s";
        }

        // It comes at 5:00 for the first time, and 5 minutes after each kill: what ends before 6:40 is the first wait.
        private function parasite(z:Object):String {
            var at:Number = b.clockSeconds();
            if (z.left > 0) {
                return (at + z.left < 400 ? "First appears in " : "Back in ") + BoardInk.clock(z.left) + ".";
            }
            return at < 295 ? "First appears at 5:00." : z.known ? "Up now." : "No time known.";
        }

        private function camp(z:Object):Array {
            var out:Array = [["t", z.pigs ? "The Money Pigs" : z.camp]];
            if (z.pigs) {
                var at:Number = b.clockSeconds();
                out.push(["f", "Neutral camp, " + (z.top ? "top left" : "bottom right") + " of the map"]);
                if (!isNaN(at)) {
                    out.push(["p", "Worth " + pigs(at + z.left) + " Vim " + (z.left > 0 ? "when they are back" : "now") +
                        ", for the camp's two pigs, to the last hit on each. Grows with the match, up to 213."]);
                }
            } else {
                out.push(["f", b.team(z.ours) + " team's jungle"],
                    ["p", z.name + " Buff: " + z.says]);
            }
            out.push(["p", z.left > 0 ? "Back in " + BoardInk.clock(z.left) + "." : "No time known. It starts when your team sees the last creature of the camp die, or gets the kill."]);
            return out;
        }

        // both pigs of a camp: 162 at level 1, 1.75 more a level; level 2 at 6:00, then one a minute, up to 30
        private static function pigs(s:Number):int {
            return Math.round(162 + 1.75 * (s < 360 ? 0 : Math.min(29, 1 + Math.floor((s - 360) / 60))));
        }

        // A player's match, from what the rows show. Only good things, and nothing that ranks somebody last.
        private function facts(o:Object):Array {
            var out:Array = [["t", o.who], ["p", (o.shaper != "" ? o.shaper + ", " : "") + (o.role != "" ? o.role + ", " : "") + "level " + o.level]];
            var team:int = 0, n:Array = o.nums, best:Array = [true, true, true], names:Array = ["kills", "assists", "last hits"], at:Array = [0, 2, 3], i:int;
            for each (var q:Object in b.rows) {
                if (!q.used) {
                    continue;
                }
                team += q.side == o.side ? q.nums[0] : 0;
                for (i = 0; i < 3; i++) {
                    best[i] = best[i] && (q === o ? n[at[i]] > 0 : q.nums[at[i]] < n[at[i]]);
                }
            }
            if (o.known && !o.off) {
                out.push(["r", o.me ? "Killing you pays" : "Killing them pays", b.pays(o) + " vim"]);
                if (o.streak > 0 || o.dry > 0) {
                    out.push(["r", o.streak > 0 ? "Kills without dying" : "Deaths without a kill", String(o.streak > 0 ? o.streak : o.dry)]);
                }
            }
            out.push(["r", "Kills joined", Math.round((n[0] + n[2]) / Math.max(1, team) * 100) + "%"]);
            var clock:Number = b.clockSeconds();
            if (clock > 60) {
                var rate:int = Math.round(n[3] / (clock / 60) * 10);
                out.push(["r", "Last hits per minute", int(rate / 10) + "." + rate % 10]);
            }
            if (o.role == "Tactician" && b.tactician(o) > 0) {
                out.push(["r", "Role bonus", "+" + b.tactician(o) + " vim"]);
            }
            var good:Array = n[1] == 0 && n[0] + n[2] > 0 ? ["No deaths yet"] : [];
            for (i = 0; i < 3; i++) {
                if (best[i]) {
                    good.push("Most " + names[i] + " in the match");
                }
            }
            if (good.length > 0) {
                out.push(["h", good.slice(0, 2).join(". ") + "."]);
            }
            return out;
        }
    }
}

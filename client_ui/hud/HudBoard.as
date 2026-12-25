// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 the OpenDawngateServer contributors.
//
// The Tab scoreboard, layout A of the scoreboard mock (Decade, 2026-12-25): the teams stacked as before, but grown with
// the screen, words beside the column icons, the Shaper's name under the player's, the own row lit, dead and
// disconnected rows marked, and for the own team the ultimate and battle spell seconds on the icons.
//
// It is the game's own board (maxis.Hud.Scoreboard, the Scoreboard symbol of HUD_001_Source.gfx, which the client's
// hud_bg_manifest.json names; found on the stage by its rows, so it works whichever movie holds it). The game still
// opens it, arranges and fills its rows, and its buttons keep their tooltips and clicks. This class only
//   - moves the game's clips to the mock's places (everything below is in the mock's 1080p pixels; the board as a whole
//     is scaled), and keeps them where HudInfoPing and HudTeam look for them: same names, same parents, a used row's y
//     under 625 and an unused one's left at 644;
//   - sets the game's texts to alpha 0 (they are still read and hit-tested by HudInfoPing) and draws its own;
//   - adds two layers that take no clicks, one under the rows and one over them.
// Compiled into HudBar, which calls update() every frame.
//
// Cooldowns: the own row from the ability panel; teammates from HudInfoPing's shared records (each client sends its own
// R and spells to its team, ~DS). Bots send nothing: their ultimate shows ready or not ready from the team portraits.
// Enemy cooldowns are never shown.
package {
    import flash.display.DisplayObject;
    import flash.display.DisplayObjectContainer;
    import flash.display.Graphics;
    import flash.display.Loader;
    import flash.display.Shape;
    import flash.display.Sprite;
    import flash.display.Stage;
    import flash.events.Event;
    import flash.events.IOErrorEvent;
    import flash.events.MouseEvent;
    import flash.external.ExternalInterface;
    import flash.filters.ColorMatrixFilter;
    import flash.filters.GlowFilter;
    import flash.geom.Matrix;
    import flash.geom.Point;
    import flash.geom.Rectangle;
    import flash.net.URLRequest;
    import flash.text.TextField;
    import flash.text.TextFormat;
    import flash.utils.getTimer;

    import opendawngate.HudKit;
    import opendawngate.Str;

    internal class HudBoard {
        // the mock's measures
        private static const W:Number = 1130, IN_X:Number = 6, IN_W:Number = 1118;
        private static const TITLE_Y:Number = 6, TITLE_H:Number = 32, TEAMS_Y:Number = 41;
        private static const PLATE_H:Number = 32, HEAD_H:Number = 28, ROW_H:Number = 48;
        private static const ROLE_X:Number = 16, FACE_X:Number = 64, NAME_X:Number = 120, NAME_W:Number = 254;
        private static const NUM_MID:Array = [406, 458, 510, 568]; // kills, deaths, assists, creatures
        private static const ITEMS_X:Number = 606, ULT_X:Number = 853, SPELLS_X:Number = 905, FLASKS_X:Number = 1035;
        private static const CELL:Number = 37, CELL_STEP:Number = 40, ULT:Number = 40, FACE:Number = 44, ROLE:Number = 36;
        private static const CELL_Y:Number = 6, ULT_Y:Number = 4, FACE_Y:Number = 2.5, ROLE_Y:Number = 6.5;
        // the free height between the crest and the bottom bar, in 1080p pixels at HUD Scale 100 %
        private static const FREE_TOP:Number = 100, FREE_BOTTOM:Number = 125, MIDDLE:Number = 520;
        private static const PARKED:Number = 625; // rows from here on are unused (Scoreboard.ArrangeRows parks them at 644)

        private static const TEXT:uint = 0xECEBE6, DIM:uint = 0x98A29E, HEAD:uint = 0xA9B3AE, GREY:uint = 0x7D8582;
        private static const GOLD:uint = 0xD4A94A, ME:uint = 0xFFDF8C, DEAD:uint = 0xFF8D7F, LOCKED:uint = 0x66706C;
        private static const US:uint = 0x6FC9EE, THEM:uint = 0xF0705F, LEVEL:uint = 0xFFE45C;

        // the scoreboard's own art: the released HUD art movie's textures, else the older scoreboard movie's
        private static const ART:String = "UI/Scaleform/CDN/swf/art/HUD_001_Source_", OLD:String = "UI/Scaleform/HUD/Scoreboard_";
        private static const STONE:Array = [ART + "I101.dds", OLD + "I21.dds"];
        private static const PLATES:Object = {mcBlue: [ART + "I100.dds", OLD + "I20.dds"], mcRed: [ART + "I14B.dds", OLD + "I55.dds"]};

        private static const SIDES:Array = ["mcBlue", "mcRed"];
        private static const OVERLAY:String = "__dgCdOv"; // HudInfoPing's own seconds on a spell: ours replace them
        private static const UNDER:String = "__dgBoardUnder", OVER:String = "__dgBoardOver";
        private static const PING:String = "~DP|";
        private static const PING_GAP:int = 700, PING_WINDOW:int = 5000, PING_BURST:int = 6; // as HudTeam's

        private var board:DisplayObjectContainer = null;
        private var stage:Stage = null;
        private var under:Sprite = null, over:Sprite = null;
        private var base:Shape, stone:Sprite, bands:Shape, icons:Sprite, marks:Shape, tip:Sprite, tipBack:Shape;
        private var tipHead:Object, tipText:Object;
        private var plates:Object, heads:Object; // side -> art; side -> {name, tag, words: []}
        private var rows:Array = [];     // of row(): blue 0-4, then red 0-4
        private var tick:int = 0;
        private var frameKey:String = "", bandKey:String = "", markKey:String = "";
        private var height:Number = 0;
        private var spans:Object = {};   // ally and slot -> the longest seconds seen in this cooldown (the sweep's whole)
        private var teamPanel:DisplayObjectContainer = null;
        private var teamLookAt:int = -100000;
        private var failed:Boolean = false;
        private var pings:Array = [];

        // host: the ability panel (own cooldowns). ownUltRank: 0 when the ultimate isn't learned.
        public function update(st:Stage, host:Object, cfg:Object, ownUltRank:Function):void {
            tick++;
            if (board != null && board.stage == null) {
                drop();
            }
            if (failed || st == null) {
                return;
            }
            try {
                if (board == null) {
                    if (tick % 30 != 23) {
                        return;
                    }
                    var b:DisplayObjectContainer = HudKit.findByChildren(st, ["mcBlue0", "mcRed0", "mcCloseButton"], 9);
                    if (b == null) {
                        return;
                    }
                    take(b, st);
                }
                if (!board.visible) {
                    if (tip.visible) {
                        tip.visible = false;
                    }
                    return;
                }
                // the game arranged its rows again (the board opened, a player joined): back to our places at once
                if (moved() || tick % 6 == 3) {
                    place(cfg);
                    fill(host, ownUltRank);
                }
                if (tick % 3 == 0) {
                    hover();
                }
            } catch (err:Error) {
                failed = true; // the board stays usable as it is; no error every frame
                HudKit.fail("board", err);
            }
        }

        // the match is over: our listener and pictures go (the Loaders are HudKit's and unloaded there)
        public function drop():void {
            if (stage != null) {
                stage.removeEventListener(MouseEvent.MOUSE_DOWN, onPress, true);
            }
            for each (var l:Sprite in [under, over]) {
                if (l != null && l.parent != null) {
                    l.parent.removeChild(l);
                }
            }
            board = null;
            stage = null;
            under = over = null;
            rows = [];
            spans = {};
            teamPanel = null;
            frameKey = bandKey = markKey = "";
            failed = false;
        }

        // ---- set up ----

        private function take(b:DisplayObjectContainer, st:Stage):void {
            board = b;
            stage = st;
            for each (var n:String in [UNDER, OVER]) { // another bar's layers from the match before
                var old:DisplayObject = b.getChildByName(n);
                if (old != null) {
                    b.removeChild(old);
                }
            }
            under = layer(UNDER);
            over = layer(OVER);
            var bounds:DisplayObject = b.getChildByName("mcBounds");
            b.addChildAt(under, bounds != null ? b.getChildIndex(bounds) + 1 : 0);
            b.addChild(over);
            base = new Shape();
            stone = HudKit.piece(STONE, new Rectangle(0, 0, 1024, 240), W - 12, 600);
            bands = new Shape();
            under.addChild(base);
            under.addChild(stone);
            plates = {};
            heads = {};
            rows = [];
            icons = layer("");
            marks = new Shape();
            for each (var side:String in SIDES) {
                plates[side] = HudKit.piece(PLATES[side], new Rectangle(0, 0, 1005, 30), IN_W, PLATE_H);
                under.addChild(plates[side]);
            }
            under.addChild(bands);
            over.addChild(icons);
            over.addChild(marks);
            for each (var sd:String in SIDES) {
                var words:Array = [];
                for each (var w:String in ["Player", "Items", "Ult", "Spells", "Flasks"]) {
                    words.push(text(14, HEAD));
                }
                heads[sd] = {name: text(19, TEXT), tag: text(15, US), words: words};
                for (var i:int = 0; i < 5; i++) {
                    rows.push(row(sd, i));
                }
            }
            tip = layer("");
            tipBack = new Shape();
            tip.addChild(tipBack);
            tipHead = text(18, 0xFFFF99, false, tip);
            tipText = text(16, 0xD8D8D8, false, tip);
            tip.visible = false;
            over.addChild(tip);
            st.addEventListener(MouseEvent.MOUSE_DOWN, onPress, true, 0, false);
            HudKit.log("HUDPROBE board taken: " + b.name + " of " + (b.loaderInfo != null ? b.loaderInfo.url : "?"));
        }

        private static function layer(n:String):Sprite {
            var s:Sprite = new Sprite();
            if (n != "") {
                s.name = n;
            }
            HudKit.noHit(s);
            return s;
        }

        // a text of ours: {t, key}
        private function text(size:Number, rgb:uint, timer:Boolean = false, into:Sprite = null):Object {
            var t:TextField = new TextField();
            HudKit.noHit(t);
            t.embedFonts = true;
            t.selectable = false;
            t.multiline = false;
            t.wordWrap = false;
            t.height = Math.ceil(size * 1.5) + 4;
            t.defaultTextFormat = new TextFormat("$Body", size, rgb, timer);
            if (timer) {
                t.filters = [new GlowFilter(0x000000, 1, 2, 2, 3, 1)];
            }
            (into != null ? into : over).addChild(t);
            return {t: t, key: "", size: size, bold: timer};
        }

        // Shows s with its capitals' middle at y (measured in the client: 2 + 0.64 x size under the field's top), from x
        // (align 0) or around it (0.5). By the measured width: the client doesn't follow right and centre alignment.
        private static function put(o:Object, s:String, x:Number, y:Number, align:Number, rgb:uint, size:Number = 0, maxW:Number = 0):void {
            var t:TextField = o.t;
            var key:String = s + "|" + x + "|" + y + "|" + rgb + "|" + size;
            if (o.key == key) {
                return;
            }
            if (size == 0) {
                size = o.size;
            }
            t.visible = s != "";
            o.key = key;
            if (s == "") {
                return;
            }
            var f:TextFormat = new TextFormat("$Body", size, rgb, o.bold);
            t.defaultTextFormat = f;
            t.width = 600;
            t.text = s;
            t.setTextFormat(f);
            for (var n:int = s.length - 1; maxW > 0 && n > 0 && t.textWidth > maxW; n--) {
                t.text = s.substr(0, n) + "...";
                t.setTextFormat(f);
            }
            var w:Number = t.textWidth;
            if (w <= 0) {
                o.key = ""; // not measured yet: again on the next look
                return;
            }
            t.x = x - 2 - w * align;
            t.y = y - 2 - 0.64 * size;
            t.width = w + 8;
        }

        private function row(side:String, i:int):Object {
            var clip:DisplayObjectContainer = board.getChildByName(side + i) as DisplayObjectContainer;
            var o:Object = {side: side, i: i, clip: clip, y: NaN, used: false, url: "", ult: null, slots: [],
                name: text(18, TEXT), sub: text(14, DIM), nums: [], level: text(15, LEVEL), back: text(24, 0xFFFFFF, true),
                ultText: text(20, 0xFFFFFF, true), spells: [], locks: [], greys: {}, state: "", shaper: "", ultState: null};
            for (var k:int = 0; k < 4; k++) {
                o.nums.push(text(19, TEXT));
                if (k < 3) {
                    o.spells.push(text(20, 0xFFFFFF, true));
                    o.locks.push(text(14, LOCKED));
                }
            }
            // the row's unnamed slot frames: each belongs to the button it lies under
            var holders:Array = buttons();
            for (var c:int = 0; clip != null && c < clip.numChildren; c++) {
                var d:DisplayObject = clip.getChildAt(c);
                if (d.name.indexOf("mc") == 0 || d.name.indexOf("__dg") == 0) {
                    continue;
                }
                var mine:String = "";
                for each (var h:Array in holders) {
                    var b:DisplayObject = clip.getChildByName(h[0]);
                    if (b != null && Math.abs(b.x - d.x) < 5) {
                        mine = h[0];
                    }
                }
                o.slots.push([d, mine]);
            }
            return o;
        }

        // every icon button of a row: [name, x, y]
        private static function buttons():Array {
            var out:Array = [];
            for (var i:int = 0; i < 6; i++) {
                out.push(["mcItem" + i, ITEMS_X + i * CELL_STEP, CELL_Y]);
            }
            for (i = 0; i < 3; i++) {
                out.push(["mcSpell" + i, SPELLS_X + i * CELL_STEP, CELL_Y]);
            }
            for (i = 0; i < 2; i++) {
                out.push(["mcCons" + i, FLASKS_X + i * CELL_STEP, CELL_Y]);
            }
            return out;
        }

        // ---- places ----

        private static function inUse(clip:DisplayObject):Boolean {
            return clip != null && clip.visible && clip.y < PARKED;
        }

        private function moved():Boolean {
            for each (var o:Object in rows) {
                if (inUse(o.clip) != o.used || (o.used && Math.abs(o.clip.y - o.y) > 0.5)) {
                    return true;
                }
            }
            return false;
        }

        private static function at(o:DisplayObject, x:Number, y:Number, sx:Number, sy:Number):void {
            if (o == null) {
                return;
            }
            if (Math.abs(o.x - x) > 0.1) o.x = x;
            if (Math.abs(o.y - y) > 0.1) o.y = y;
            if (Math.abs(o.scaleX - sx) > 0.002) o.scaleX = sx;
            if (Math.abs(o.scaleY - sy) > 0.002) o.scaleY = sy;
        }

        // read by other classes, so never hidden: only seen through
        private static function clear(o:DisplayObject):void {
            if (o != null && o.alpha != 0) {
                o.alpha = 0;
            }
        }

        private function place(cfg:Object):void {
            var y:Number = TEAMS_Y, n:Object = {mcBlue: 0, mcRed: 0}, tops:Object = {};
            for each (var side:String in SIDES) {
                for (var i:int = 0; i < 5; i++) {
                    var o:Object = rows[(side == "mcRed" ? 5 : 0) + i];
                    o.used = inUse(o.clip);
                    n[side] += o.used ? 1 : 0;
                }
                tops[side] = y;
                if (n[side] == 0) {
                    continue;
                }
                y += PLATE_H + HEAD_H;
                for (i = 0; i < 5; i++) {
                    o = rows[(side == "mcRed" ? 5 : 0) + i];
                    if (o.used) {
                        o.y = y;
                        placeRow(o);
                        y += ROW_H;
                    } else if (o.clip != null) {
                        clear(o.clip);
                    }
                }
            }
            height = y + 6;
            for each (side in SIDES) {
                placeHead(side, tops[side], n[side] > 0);
            }
            var bounds:DisplayObject = board.getChildByName("mcBounds");
            clear(bounds);
            at(bounds, 0, 0, W / 900, height / 560);
            clear(board.getChildByName("mcFooter"));
            at(board.getChildByName("mcHeader"), IN_X, TITLE_Y, IN_W / 1024, 1);
            at(board.getChildByName("mcCloseButton"), 1096, 12, 1, 1);
            drawFrame();
            // over the match: as big as the HUD, never over the crest or the bottom bar
            var s:Number = HudKit.scale(stage, cfg), sw:Number = stage.stageWidth, sh:Number = stage.stageHeight;
            var free:Number = sh - (FREE_TOP + FREE_BOTTOM) * s;
            var k:Number = Math.max(0.3, Math.min(s, free / height, sw * 0.9375 / W));
            var half:Number = height * k * 0.5;
            var cy:Number = Math.max(FREE_TOP * s + half, Math.min(sh - FREE_BOTTOM * s - half, sh * MIDDLE / HudKit.DESIGN_H));
            var tl:Point = new Point(Math.round((sw - W * k) * 0.5), Math.round(cy - half));
            var a:Point = board.parent.globalToLocal(tl);
            var b:Point = board.parent.globalToLocal(new Point(tl.x + 1000 * k, tl.y + 1000 * k));
            at(board, a.x, a.y, (b.x - a.x) / 1000, (b.y - a.y) / 1000);
        }

        private function placeRow(o:Object):void {
            var c:DisplayObjectContainer = o.clip;
            if (c.alpha != 1) {
                c.alpha = 1;
            }
            at(c, 0, o.y, 1, 1);
            for each (var hide:String in ["mcBg", "mcGold", "mcGoldIcon", "mcName", "mcLevel", "mcKills", "mcDeaths", "mcAssists", "mcCreeps"]) {
                clear(c.getChildByName(hide));
            }
            box(c, "mcName", NAME_X, 5, NAME_W, 40);
            box(c, "mcLevel", FACE_X + 22, 29, 22, 17);
            box(c, "mcKills", NUM_MID[0] - 20, 12, 40, 24);
            box(c, "mcDeaths", NUM_MID[1] - 20, 12, 40, 24);
            box(c, "mcAssists", NUM_MID[2] - 20, 12, 40, 24);
            box(c, "mcCreeps", NUM_MID[3] - 26, 12, 52, 24);
            // the buttons' picture (mcIcon, 32 x 32 at 2,2) covers the mock's square
            var k:Number = CELL / 32;
            for each (var b:Array in buttons()) {
                at(c.getChildByName(b[0]), b[1] - 2 * k, b[2] - 2 * k, k, k);
                for each (var s:Array in o.slots) {
                    if (s[1] == b[0]) {
                        at(s[0], b[1], b[2], CELL / 36, CELL / 36);
                    }
                }
            }
            for each (var f:Array in o.slots) {
                if (f[1] == "") {
                    clear(f[0]); // the old role and portrait frames
                }
            }
            k = (ROLE - 2) / 32;
            at(c.getChildByName("mcRole"), ROLE_X + 1 - 2 * k, ROLE_Y + 1 - 2 * k, k, k);
            k = FACE / 38;
            at(c.getChildByName("mcPlayer"), FACE_X, FACE_Y, k, k);
            var face:DisplayObjectContainer = c.getChildByName("mcPlayer") as DisplayObjectContainer;
            for each (var m:String in ["mcTimeLeft", "mcTimer0", "mcTimer1"]) {
                clear(face != null ? face.getChildByName(m) : null);
            }
            // the plug (48 x 48, drawn at -131,-9) in the middle of the portrait
            at(c.getChildByName("mcDisconnected"), FACE_X + FACE * 0.5 + 107 * 2 / 3, FACE_Y + FACE * 0.5 - 15 * 2 / 3, 2 / 3, 2 / 3);
        }

        private static function box(c:DisplayObjectContainer, n:String, x:Number, y:Number, w:Number, h:Number):void {
            var t:DisplayObject = c.getChildByName(n);
            if (t == null) {
                return;
            }
            at(t, x, y, 1, 1);
            if (Math.abs(t.width - w) > 0.5) t.width = w;
            if (Math.abs(t.height - h) > 0.5) t.height = h;
        }

        private function placeHead(side:String, y:Number, on:Boolean):void {
            var h:DisplayObjectContainer = board.getChildByName(side + "Header") as DisplayObjectContainer;
            var own:Object = heads[side], art:Sprite = plates[side];
            art.visible = on;
            art.x = IN_X;
            art.y = y;
            var names:Array = ["Player", "Items", "Ult", "Spells", "Flasks"], xs:Array = [NAME_X, 718.1, 863.5, 958.7, 1068.3];
            for (var i:int = 0; i < names.length; i++) {
                put(own.words[i], on ? names[i] : "", xs[i], y + PLATE_H + HEAD_H * 0.5, 0, HEAD);
            }
            if (!on) {
                put(own.name, "", 0, 0, 0, TEXT);
                put(own.tag, "", 0, 0, 0, US);
            }
            if (h == null || !on) {
                return;
            }
            at(h, 0, y, 1, 1);
            for (i = 0; i < h.numChildren; i++) {
                if (h.getChildAt(i).name.indexOf("mc") != 0) {
                    clear(h.getChildAt(i)); // the old plate and strip in one picture
                }
            }
            clear(h.getChildByName(side + "Text"));
            var k:Number = 21 / 24, mids:Object = {mcRole: 34, mcShaper: 86, mcKills: NUM_MID[0], mcDeaths: NUM_MID[1],
                mcAssists: NUM_MID[2], mcCreeps: NUM_MID[3], mcItems: 703.6, mcSpells: 943.2, mcConsumables: 1052.8};
            for (var n:String in mids) {
                at(h.getChildByName(n), mids[n] - 10.5, PLATE_H + 3.5, k, k);
            }
        }

        // ---- drawing ----

        private static function rect(g:Graphics, rgb:uint, a:Number, x:Number, y:Number, w:Number, h:Number):void {
            g.beginFill(rgb, a);
            g.drawRect(x, y, w, h);
            g.endFill();
        }

        private static function ring(g:Graphics, rgb:uint, x:Number, y:Number, w:Number, h:Number, t:Number):void {
            rect(g, rgb, 1, x, y, w, t);
            rect(g, rgb, 1, x, y + h - t, w, t);
            rect(g, rgb, 1, x, y + t, t, h - 2 * t);
            rect(g, rgb, 1, x + w - t, y + t, t, h - 2 * t);
        }

        private static function fade(g:Graphics, c0:uint, a0:Number, c1:uint, a1:Number, x:Number, y:Number, w:Number, h:Number, down:Boolean):void {
            var m:Matrix = new Matrix();
            m.createGradientBox(w, h, down ? Math.PI * 0.5 : 0, x, y);
            g.beginGradientFill("linear", [c0, c1], [a0, a1], [0, 255], m);
            g.drawRect(x, y, w, h);
            g.endFill();
        }

        private function drawFrame():void {
            if (frameKey == String(height)) {
                return;
            }
            frameKey = String(height);
            var g:Graphics = base.graphics;
            g.clear();
            rect(g, 0x000000, 1, 0, 0, W, height);
            rect(g, 0x3A4A47, 1, 1, 1, W - 2, height - 2);
            rect(g, 0x0C1110, 1, 2, 2, W - 4, height - 4);
            rect(g, 0x26312F, 1, 5, 5, W - 10, height - 10);
            rect(g, 0x0B0E0E, 1, 6, 6, W - 12, height - 12);
            stone.x = stone.y = 6;
            stone.scaleY = (height - 12) / 600;
        }

        // the bands behind the rows: own, dead, plain
        private function drawBands(hot:int):void {
            var key:String = height + "|" + hot, o:Object;
            for each (o in rows) {
                key += "|" + (o.used ? o.y + o.state : "");
            }
            if (key == bandKey) {
                return;
            }
            bandKey = key;
            var g:Graphics = bands.graphics;
            g.clear();
            for (var r:int = 0; r < rows.length; r++) {
                o = rows[r];
                if (!o.used) {
                    continue;
                }
                if (o.i == 0) {
                    fade(g, 0x121A19, 1, 0x0A0F0E, 1, IN_X, o.y - HEAD_H, IN_W, HEAD_H, true);
                }
                rect(g, 0x000000, 0.4, IN_X, o.y, IN_W, ROW_H);
                if (o.state.indexOf("d") >= 0) {
                    fade(g, 0xA01C14, 0.32, 0xA01C14, 0.08, IN_X, o.y, IN_W, ROW_H, false);
                } else if (o.state.indexOf("m") >= 0) {
                    fade(g, GOLD, 0.24, GOLD, 0.07, IN_X, o.y, IN_W, ROW_H, false);
                }
                if (r == hot) {
                    rect(g, 0xFFFFFF, 0.047, IN_X, o.y, IN_W, ROW_H);
                }
                rect(g, 0x1D2423, 1, IN_X, o.y, IN_W, 1);
                rect(g, 0x000000, 1, FACE_X - 1, o.y + FACE_Y - 1, FACE + 2, FACE + 2);
                HudKit.slot(g, ULT_X, o.y + ULT_Y, ULT, ULT);
            }
        }

        // The rest of the cooldown as a dark clock hand's sweep over a square (from the top, clockwise): left of whole.
        private static function sweep(g:Graphics, x:Number, y:Number, w:Number, part:Number):void {
            var h:Number = w * 0.5, cx:Number = x + h, cy:Number = y + h;
            var from:Number = (1 - Math.max(0, Math.min(1, part))) * 360;
            g.beginFill(0x000000, 0.667);
            g.moveTo(cx, cy);
            var a:Number = from * Math.PI / 180, sx:Number = Math.sin(a), sy:Number = -Math.cos(a);
            var m:Number = h / Math.max(Math.abs(sx), Math.abs(sy));
            g.lineTo(cx + sx * m, cy + sy * m);
            var corners:Array = [[45, 1, -1], [135, 1, 1], [225, -1, 1], [315, -1, -1]];
            for each (var c:Array in corners) {
                if (c[0] > from) {
                    g.lineTo(cx + c[1] * h, cy + c[2] * h);
                }
            }
            g.lineTo(cx, cy - h);
            g.lineTo(cx, cy);
            g.endFill();
        }

        // ---- what the rows say ----

        private static function field(c:DisplayObjectContainer, n:String):String {
            return HudKit.textIn(c.getChildByName(n));
        }

        private static function whole(s:String):int {
            if (s == null || s == "") {
                return 0;
            }
            var clock:Number = s.indexOf(":") > 0 ? HudKit.seconds(s) : NaN;
            return isNaN(clock) ? int(Str.keep(s, Str.DIGITS)) : int(clock);
        }

        // a cooldown button's seconds, 0 when it shows none
        private static function secondsOn(btn:Object):int {
            var t:DisplayObject = btn is DisplayObjectContainer ? (btn as DisplayObjectContainer).getChildByName("mcTimeLeft") : null;
            return t != null && t.visible ? whole(HudKit.textIn(t)) : 0;
        }

        private static function picture(btn:DisplayObject):String {
            var c:DisplayObjectContainer = btn as DisplayObjectContainer;
            return c != null ? HudKit.iconUrl(c.getChildByName("mcIcon")) : "";
        }

        private static function say(s:int):String {
            return s > 99 ? int(s / 60) + ":" + (s % 60 < 10 ? "0" : "") + s % 60 : String(s);
        }

        private function fill(host:Object, ownUltRank:Function):void {
            var me:String = HudKit.localName().toLowerCase(), own:String = "", o:Object;
            for each (o in rows) {
                if (o.used) {
                    o.who = field(o.clip, "mcName");
                    o.me = me != "" && o.who.toLowerCase() == me;
                    if (o.me) {
                        own = o.side;
                    }
                }
            }
            for each (var side:String in SIDES) {
                fillHead(side, own);
            }
            var key:String = "";
            for each (o in rows) {
                fillRow(o, own != "" && o.side == own, host, ownUltRank);
                key += o.markKey + ";";
            }
            drawBands(hotRow);
            if (key != markKey) {
                markKey = key;
                marks.graphics.clear();
                for each (o in rows) {
                    if (o.used) {
                        drawMarks(o, own != "" && o.side == own);
                    }
                }
            }
        }

        private function fillHead(side:String, own:String):void {
            var first:Object = rows[side == "mcRed" ? 5 : 0], h:Object = heads[side];
            if (!first.used) {
                return;
            }
            var head:DisplayObjectContainer = board.getChildByName(side + "Header") as DisplayObjectContainer;
            var s:String = head != null ? field(head, side + "Text") : "";
            if (s == "" || s.indexOf("WWW") == 0) {
                s = side == "mcBlue" ? "Mortal Team" : "Spirit Team";
            }
            var tag:String = own == "" ? "" : side == own ? "Your team" : "Enemy team";
            var y:Number = first.y - HEAD_H - PLATE_H * 0.5;
            put(h.name, s, 0, y, 0, TEXT);
            put(h.tag, tag, 0, y, 0, side == own ? US : THEM);
            var nw:Number = h.name.t.textWidth, tw:Number = tag != "" ? h.tag.t.textWidth : 0;
            var x:Number = IN_X + (IN_W - nw - (tw > 0 ? 14 + tw : 0)) * 0.5;
            h.name.t.x = x - 2;
            h.tag.t.x = x + nw + 14 - 2;
        }

        private function fillRow(o:Object, ally:Boolean, host:Object, ownUltRank:Function):void {
            o.markKey = "";
            o.ally = ally;
            var k:int, list:Array;
            if (!o.used) {
                for each (list in [[o.name, o.sub, o.level, o.back, o.ultText], o.nums, o.spells, o.locks]) {
                    for each (var t:Object in list) {
                        put(t, "", 0, 0, 0, TEXT);
                    }
                }
                if (o.ult != null) {
                    o.ult.visible = false;
                }
                o.ultState = null;
                return;
            }
            var c:DisplayObjectContainer = o.clip, y:Number = o.y;
            var face:DisplayObject = c.getChildByName("mcPlayer"), url:String = picture(face);
            var plug:DisplayObject = c.getChildByName("mcDisconnected");
            var off:Boolean = plug != null && plug.visible, back:int = off ? 0 : secondsOn(face), dead:Boolean = back > 0;
            var level:int = int(Str.keep(field(c, "mcLevel"), Str.DIGITS));
            o.shaper = shaperOf(url);
            o.state = (dead ? "d" : "") + (off ? "o" : "") + (o.me ? "m" : "");
            put(o.name, o.who, NAME_X, y + 15.1, 0, off ? GREY : dead ? DEAD : o.me ? ME : TEXT, 0, NAME_W);
            put(o.sub, off ? "Disconnected" : dead ? "Back in " + back + " s" : o.shaper, NAME_X, y + 36.5, 0, off ? GREY : DIM);
            list = ["mcKills", "mcDeaths", "mcAssists", "mcCreeps"];
            for (k = 0; k < 4; k++) {
                put(o.nums[k], field(c, list[k]), NUM_MID[k], y + 24, 0.5, off ? GREY : TEXT);
            }
            o.levelText = dead || level < 1 ? "" : String(level);
            put(o.level, o.levelText, FACE_X + FACE - 11, y + 37.6, 0.5, LEVEL);
            put(o.back, dead ? String(back) : "", FACE_X + FACE * 0.5, y + 24, 0.5, 0xFFFFFF);

            // the ultimate
            showUlt(o, url, off);
            var u:Object = ally && !off ? ultOf(o, url, host, ownUltRank) : {left: -3, dark: false};
            o.ultState = u;
            if (o.ult != null) {
                o.ult.visible = u.left != -1;
            }
            put(o.ultText, u.left == -1 ? "-" : u.left > 0 ? say(u.left) : "", ULT_X + ULT * 0.5, y + ULT_Y + ULT * 0.5 - 0.5, 0.5,
                u.left == -1 ? LOCKED : 0xFFFFFF, u.left == -1 ? 14 : u.left > 99 ? 15 : 20);
            if (o.ult != null) {
                greyPicture(o.ult, off || u.left > 0 || u.left == -2, o);
            }
            grey(o, "mcPlayer", dead);
            if ((o.greys["row"] == true) != off) { // the game's own grey for a whole row
                o.greys["row"] = off;
                try {
                    Object(board)[off ? "AddRowDesaturateFilter" : "ClearRowFilters"](c);
                } catch (err:Error) {
                }
            }
            o.markKey = y + o.state + ally + o.levelText + "u" + u.left + u.dark;

            // the battle spells
            o.cds = [];
            for (k = 0; k < 3; k++) {
                var btn:DisplayObjectContainer = c.getChildByName("mcSpell" + k) as DisplayObjectContainer;
                var has:Boolean = picture(btn) != "";
                var left:int = has && ally && !off ? spellLeft(o, k, url, host) : 0;
                var theirs:DisplayObject = btn != null ? btn.getChildByName(OVERLAY) : null;
                clear(theirs);
                grey(o, "mcSpell" + k, left > 0);
                put(o.spells[k], left > 0 ? say(left) : "", SPELLS_X + k * CELL_STEP + CELL * 0.5, y + CELL_Y + CELL * 0.5 - 0.5, 0.5,
                    0xFFFFFF, left > 99 ? 15 : 20);
                put(o.locks[k], !has && k > 0 && level > 0 && level < k * 10 ? String(k * 10) : "",
                    SPELLS_X + k * CELL_STEP + CELL * 0.5, y + CELL_Y + CELL * 0.5, 0.5, LOCKED);
                o.cds.push(left);
                o.markKey += "s" + left;
            }
        }

        // the game's own grey for an icon button (CooldownIconButton), taken off only where we put it on
        private static function grey(o:Object, n:String, on:Boolean):void {
            var btn:Object = o.clip.getChildByName(n);
            if (btn == null || (o.greys[n] == true) == on) {
                return;
            }
            o.greys[n] = on;
            try {
                btn[on ? "SetDesaturateFilter" : "ClearDesaturateFilter"]();
            } catch (err:Error) { // another client's button without them: the dark sweep alone
            }
        }

        // the same look for our ultimate picture
        private static function greyPicture(d:DisplayObject, on:Boolean, o:Object):void {
            if ((o.greys["ult"] == true) == on) {
                return;
            }
            o.greys["ult"] = on;
            // saturation 0.35, brightness 0.75
            var r:Number = 0.2127 * 0.4875, g:Number = 0.7152 * 0.4875, b:Number = 0.0722 * 0.4875, a:Number = 0.2625;
            d.filters = on ? [new ColorMatrixFilter([r + a, g, b, 0, 0, r, g + a, b, 0, 0, r, g, b + a, 0, 0, 0, 0, 0, 1, 0])] : [];
        }

        private static function shaperOf(url:String):String {
            var n:Object = HudKit.SHAPER_NAMES[folder(url).toLowerCase()];
            return n != null ? String(n) : "";
        }

        // heroes/<folder>/...
        private static function folder(url:String):String {
            var at0:int = url.toLowerCase().indexOf("heroes/");
            if (at0 < 0) {
                return "";
            }
            var rest:String = url.substr(at0 + 7), end:int = rest.indexOf("/");
            return end > 0 ? rest.substr(0, end) : "";
        }

        // the ultimate's picture, as every Shaper's archive names it (Zeri's is the one exception)
        private function showUlt(o:Object, url:String, off:Boolean):void {
            var f:String = folder(url);
            if (f == "") {
                return;
            }
            if (o.url != f) {
                o.url = f;
                if (o.ult == null) {
                    o.ult = HudKit.keep(new Loader());
                    HudKit.noHit(o.ult);
                    o.ult.contentLoaderInfo.addEventListener(IOErrorEvent.IO_ERROR, function (e:Event):void {
                        HudKit.log("HUDPROBE board: no ultimate picture for " + o.url);
                    });
                    icons.addChild(o.ult);
                }
                o.ult.load(new URLRequest("img://heroes/" + f + "/shared/ui/textures/" + (f.toLowerCase() == "artist" ? "artistMaster" : f) +
                    "_r_active_full.dds"));
            }
            // its size can read 0 as it loads: looked at again each time
            var w:Number = o.ult.width / o.ult.scaleX;
            if (w > 1) {
                var k:Number = (ULT - 4) / w;
                at(o.ult, ULT_X + 2, o.y + ULT_Y + 2, k, k);
            }
            var a:Number = off ? 0.5 : 1;
            if (Math.abs(o.ult.alpha - a) > 0.01) {
                o.ult.alpha = a;
            }
        }

        // ---- cooldowns, the own team's only ----

        // left: seconds, 0 ready, -1 not learned, -2 not ready without a number (a bot), -3 nothing to say
        private function ultOf(o:Object, url:String, host:Object, ownUltRank:Function):Object {
            if (o.me) {
                return ownUltRank() < 1 ? {left: -1, dark: false} : ultCd(o, host != null ? secondsOn(host["mcAbility3"]) : 0);
            }
            var rec:Object = record(o, url);
            if (rec != null && Number(rec.r) >= -1) {
                return Number(rec.r) == -1 ? {left: -1, dark: false} : ultCd(o, since(Number(rec.r), rec));
            }
            var ready:int = botUlt(url);
            return ready < 0 ? {left: -3, dark: false} : ready > 0 ? {left: 0, dark: false} : {left: -2, dark: true};
        }

        private function ultCd(o:Object, left:int):Object {
            return {left: left, dark: left > 0, part: part(o, "r", left)};
        }

        private function spellLeft(o:Object, k:int, url:String, host:Object):int {
            var left:int = 0;
            if (o.me) {
                left = host != null ? secondsOn(host["mcSpell" + k]) : 0;
            } else {
                var rec:Object = record(o, url);
                left = rec != null ? since(Number(rec["s" + k]), rec) : 0;
            }
            part(o, "s" + k, left);
            return left;
        }

        private static function since(secs:Number, rec:Object):int {
            return secs > 0 ? Math.max(0, Math.ceil(secs - (getTimer() - Number(rec.atMs)) / 1000)) : 0;
        }

        // how much of a cooldown is left, of the longest seen since it was last ready
        private function part(o:Object, slot:String, left:int):Number {
            var key:String = o.side + o.i + slot + o.who;
            if (left <= 0) {
                delete spans[key];
                return 0;
            }
            var most:Number = spans[key] != null ? Math.max(Number(spans[key]), left) : left;
            spans[key] = most;
            return left / most;
        }

        // HudInfoPing's record of a teammate, by player name, then by Shaper
        private function record(o:Object, url:String):Object {
            var bus:Object = stage.getChildByName("__dgPingBus");
            var all:Object = bus != null ? bus["allyCD"] : null;
            var rec:Object = all != null && o.who != "" ? all["p:" + o.who.toLowerCase()] : null;
            return rec != null ? rec : HudKit.allyRecord(stage, url);
        }

        // a teammate's ready mark on the team portraits: 1 ready, 0 not, -1 no such portrait
        private function botUlt(url:String):int {
            if (teamPanel == null || teamPanel.stage == null) {
                teamPanel = null;
                if (getTimer() - teamLookAt < 2000) {
                    return -1;
                }
                teamLookAt = getTimer();
                teamPanel = HudKit.findByChildren(stage, ["mcTeamMate0", "mcTeamMate1"], 9);
            }
            var want:String = folder(url).toLowerCase();
            for (var i:int = 0; teamPanel != null && want != "" && i < 4; i++) {
                var mate:DisplayObjectContainer = teamPanel.getChildByName("mcTeamMate" + i) as DisplayObjectContainer;
                if (mate != null && mate.visible && folder(picture(mate.getChildByName("mcIcon"))).toLowerCase() == want) {
                    var on:DisplayObject = mate.getChildByName("mcUltOn");
                    return on != null && on.visible && on.alpha > 0.05 ? 1 : 0;
                }
            }
            return -1;
        }

        private function drawMarks(o:Object, ally:Boolean):void {
            var g:Graphics = marks.graphics, y:Number = o.y, u:Object = o.ultState, off:Boolean = o.state.indexOf("o") >= 0;
            ring(g, 0x46514E, ROLE_X, y + ROLE_Y, ROLE, ROLE, 1);
            if (o.state.indexOf("d") >= 0) {
                rect(g, 0x000000, 0.6, FACE_X, y + FACE_Y, FACE, FACE);
            } else if (o.levelText != "") {
                rect(g, 0x060707, 1, FACE_X + FACE - 22, y + FACE_Y + FACE - 17, 22, 17);
            }
            if (off) {
                rect(g, 0x000000, 0.5, ROLE_X + 1, y + ROLE_Y + 1, ROLE - 2, ROLE - 2);
                rect(g, 0x000000, 0.5, ITEMS_X, y + CELL_Y, CELL_STEP * 5 + CELL, CELL);
                rect(g, 0x000000, 0.5, SPELLS_X, y + CELL_Y, CELL_STEP * 2 + CELL, CELL);
                rect(g, 0x000000, 0.5, FLASKS_X, y + CELL_Y, CELL_STEP + CELL, CELL);
            }
            var uy:Number = y + ULT_Y;
            if (u.left != -1) {
                if (u.dark) {
                    if (u.left < 0) {
                        rect(g, 0x000000, 0.5, ULT_X + 2, uy + 2, ULT - 4, ULT - 4);
                    } else {
                        sweep(g, ULT_X + 2, uy + 2, ULT - 4, u.part);
                    }
                }
                ring(g, u.left == 0 ? GOLD : ally ? 0x56605D : 0x2F3735, ULT_X, uy, ULT, ULT, 2);
            }
            if (u.left == 0) {
                diamond(g, 0x000000, ULT_X + ULT - 2, uy + 2, 8.5);
                diamond(g, 0xE8BE46, ULT_X + ULT - 2, uy + 2, 7);
            }
            for (var k:int = 0; k < 3; k++) {
                if (o.cds[k] > 0) {
                    var x:Number = SPELLS_X + k * CELL_STEP;
                    sweep(g, x + 2, y + CELL_Y + 2, CELL - 4, part(o, "s" + k, o.cds[k]));
                }
            }
        }

        private static function diamond(g:Graphics, rgb:uint, x:Number, y:Number, r:Number):void {
            g.beginFill(rgb, 1);
            g.moveTo(x, y - r);
            g.lineTo(x + r, y);
            g.lineTo(x, y + r);
            g.lineTo(x - r, y);
            g.lineTo(x, y - r);
            g.endFill();
        }

        // ---- the mouse: the lit row, and the ultimate's own tooltip and ping (the game has no button there) ----

        private var hotRow:int = -1;

        private function hover():void {
            var p:Point = board.globalToLocal(new Point(stage.mouseX, stage.mouseY)), hot:int = -1;
            for (var r:int = 0; r < rows.length; r++) {
                if (rows[r].used && p.x >= IN_X && p.x < IN_X + IN_W && p.y >= rows[r].y && p.y < rows[r].y + ROW_H) {
                    hot = r;
                }
            }
            if (hot != hotRow) {
                hotRow = hot;
                drawBands(hot);
            }
            var o:Object = hot >= 0 ? rows[hot] : null;
            if (o == null || o.ultState == null || p.x < ULT_X || p.x > ULT_X + ULT) {
                if (tip.visible) {
                    tip.visible = false;
                }
                return;
            }
            var left:int = o.ultState.left;
            put(tipHead, (o.shaper != "" ? o.shaper + ": " : "") + "Ultimate", 11, 18, 0, 0xFFFF99);
            put(tipText, left > 0 ? "Back in " + say(left) + (left > 99 ? "" : " s") + ". Click to ping it." :
                left == 0 ? "Ready. Click to ping it." : left == -1 ? "Not learned yet." : left == -2 ? "Not ready. Click to ping it." :
                o.state.indexOf("o") >= 0 ? "Disconnected." : o.ally ? "No cooldown known yet." : "Enemy cooldowns are not shown. Click if you saw it used.",
                11, 41, 0, 0xD8D8D8);
            var w:Number = Math.max(tipHead.t.textWidth, tipText.t.textWidth) + 22, g:Graphics = tipBack.graphics;
            g.clear();
            rect(g, 0x6A6A6A, 1, 0, 0, w, 56);
            rect(g, 0x000000, 1, 1, 1, w - 2, 54);
            tip.x = Math.min(ULT_X + ULT * 0.5, W - w);
            tip.y = o.y - 60;
            tip.visible = true;
        }

        private function onPress(e:MouseEvent):void {
            try {
                var p:DisplayObject = board;
                for (; p != null; p = p.parent) {
                    if (!p.visible) {
                        return;
                    }
                }
                if (board == null || board.stage == null) {
                    return;
                }
                var at0:Point = board.globalToLocal(new Point(e.stageX, e.stageY));
                for each (var o:Object in rows) {
                    if (!o.used || o.ultState == null || o.shaper == "" || at0.x < ULT_X || at0.x > ULT_X + ULT ||
                            at0.y < o.y + ULT_Y || at0.y > o.y + ULT_Y + ULT) {
                        continue;
                    }
                    e.stopImmediatePropagation();
                    ping(o);
                    return;
                }
            } catch (err:Error) {
                HudKit.fail("board.ping", err);
            }
        }

        // as HudInfoPing's pings on the team portraits (AR) and on an enemy's spell (ES: seen used, no cooldown)
        private function ping(o:Object):void {
            var now:int = getTimer(), left:int = o.ultState.left, fresh:Array = [];
            for each (var t:int in pings) {
                if (now - t < PING_WINDOW) {
                    fresh.push(t);
                }
            }
            pings = fresh;
            if (pings.length >= PING_BURST || (pings.length > 0 && now - pings[pings.length - 1] < PING_GAP) ||
                    o.state.indexOf("o") >= 0 || (o.ally && left == -3)) {
                return;
            }
            pings.push(now);
            var bus:Object = stage.getChildByName("__dgPingBus");
            var clock:String = Str.keep(bus != null ? String(bus["matchTime"]) : "", Str.DIGITS + ":");
            ExternalInterface.call("MaxisChat.EXSendMessageToTeam", PING + (o.ally ? "AR|" : "ES|") + (clock.indexOf(":") > 0 ? clock : "") + "|" +
                o.shaper + "|" + (!o.ally ? "Ultimate|" : left > 0 ? left + "s|CD" : left == 0 ? "Ready|OK" : left == -1 ? "Not learned yet|CD" :
                "On cooldown|CD"));
        }
    }
}

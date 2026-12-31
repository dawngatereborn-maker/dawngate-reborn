// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 the OpenDawngateServer contributors.
//
// The Tab scoreboard, side by side (Decade's mock v26, 2026-12-26): the own team on the left, the lane opponents facing
// each other, the camps' timers and the scores on top (BoardTop), the lanes' vim lead in the middle, and with Ctrl or a
// click on its button the details under it (BoardDetails).
//
// It is the game's own board (maxis.Hud.Scoreboard, found on the stage by its rows). The game still opens it and fills
// its rows, and its buttons keep their tooltips. This class
//   - moves the game's clips to the mock's places (every number below is in the mock's 1080p pixels; the board as a
//     whole is scaled). Same names, same parents; a used row's y stays under 625, an unused one's at 644: HudTeam and
//     HudInfoPing read them;
//   - sets the game's texts to alpha 0 (they are still read) and draws its own;
//   - adds one layer under the rows, with the plain rectangles that take the mouse for the board (nothing of a click on
//     the board reaches the ground), and one over them that takes none.
// Compiled into HudBar, which calls update() every frame. Closed, it does one look at board.visible and nothing else.
//
// Pings: HudInfoPing asks what is under the mouse (__dgHudBus.boardAt, zone() below) instead of guessing by place.
//
// Cooldowns: the own row's from the ability panel, teammates' from HudInfoPing's shared records (~DS). A bot's ultimate
// shows ready or not ready from the team portraits. Enemy cooldowns are never shown.
//
// From the match server (hud.board, onServer): total vim, who is in which lane, streaks, the Tacticians' harass bonus.
// What it hasn't sent stays off the board.
package {
    import flash.display.DisplayObject;
    import flash.display.DisplayObjectContainer;
    import flash.display.Graphics;
    import flash.display.Shape;
    import flash.display.Sprite;
    import flash.display.Stage;
    import flash.events.MouseEvent;
    import flash.filters.ColorMatrixFilter;
    import flash.geom.Point;
    import flash.geom.Rectangle;
    import flash.utils.getDefinitionByName;
    import flash.utils.getTimer;

    import opendawngate.HudKit;
    import opendawngate.Str;

    internal class HudBoard {
        internal static const W:Number = 1724, IN:Number = 11, ROWS_Y:Number = 127, ROW_H:Number = 84, ROW_STEP:Number = 88;
        internal static const HALF_W:Number = 793, RIGHT_X:Number = 920, CELL:Number = 36;
        private static const PARKED:Number = 625; // rows from here on are unused (Scoreboard.ArrangeRows parks them at 644)
        private static const ICON:Number = 42.1;  // the picture in a 36 cell: its bright rim lies under our frame

        private static const VEIL:uint = 0x1C2021;
        private static const ULT_LEVEL:int = 6; // nobody can learn the ultimate before

        // a row's places, the own team's and the enemy's (its mirror; K / D / A keep their order)
        private static const LEFT:Object = {face: 11, ult: 100, role: 155, name: 187, dir: 1, items: 155, cons: 404, spells: 495,
            nums: [633, 653.5, 672, 690.5, 711], hits: 762.5, level: 86, levelTo: 1, edge: 11, grip: 13};
        private static const RIGHT:Object = {face: 1635, ult: 1580, role: 1545, name: 1537, dir: -1, items: 1533, cons: 1284, spells: 1193,
            nums: [1013, 1033.5, 1052, 1070.5, 1091], hits: 961.5, level: 1639, levelTo: 0, edge: 1711, grip: 1699};
        private static const SPELL_LEVEL:Array = [1, 10, 20];

        private static const ME:uint = 0xFFDF94, DEAD_NAME:uint = 0x8A928D, OFF:uint = 0x7F8883, LEVEL:uint = 0xFFE45C;
        private static const KILLS:uint = 0xFFFAF0, NUM:uint = 0xB6BDB7, SLASH:uint = 0x55545E, FAR:uint = 0xBFC4BF;

        private static const SIDES:Array = ["mcBlue", "mcRed"];
        private static const OVERLAY:String = "__dgCdOv"; // HudInfoPing's own seconds on a spell: ours replace them
        private static const UNDER:String = "__dgBoardUnder", OVER:String = "__dgBoardOver", HIT:String = "__dgBoardHit";

        private var board:DisplayObjectContainer = null;
        internal var stage:Stage = null;
        private var bus:Object = null;
        private var under:Sprite, over:Sprite, kinds:Array = [], hot:Shape, dots:Shape;
        private var hits:Array = [];       // the rectangles that take the mouse: board, details, details button
        internal var rows:Array = [];      // of row(): blue 0-4, then red 0-4
        private var order:Object = {mcBlue: [0, 1, 2, 3, 4], mcRed: [0, 1, 2, 3, 4]}; // place -> row
        private var dragged:Object = {};   // side -> true once the player moved a row
        private var laneKey:Object = {};
        private static const STEP_MS:int = 55;
        private var tick:int = 0, step:int = 0, stepAt:int = 0, openedAt:int = 0, hoverAt:int = 0;
        private var mouseX:Number = -1, mouseY:Number = -1;
        private var shown:Boolean = false, failed:Boolean = false;
        private var errors:int = 0, errorAt:int = 0;
        internal var height:Number = 578;
        private var scaleNow:Number = 1;
        private var frameKey:String = "";
        private var setX:Number = 0, setY:Number = 0; // where fit() put the board
        internal var own:String = "";      // the player's side, "" for a spectator
        internal var leftSide:String = "mcBlue";
        internal var server:Object = null; // the match server's last word, checked
        private var head:BoardTop, details:BoardDetails, tip:BoardTip;
        private var pinned:Boolean = false, ctrl:Boolean = false;
        private var drag:Object = null;
        private var teamPanel:DisplayObjectContainer = null;
        private var teamLookAt:int = -100000;
        internal var cfgNow:Object = null;

        public function HudBoard() {
            HudKit.listen("board", function ():void {
                HudKit.call("hud.subscribe", {panel: "board"});
            }, {"hud.board": onServer});
        }

        // host: the ability panel (own cooldowns). ownUltRank: 0 when the ultimate isn't learned.
        public function update(st:Stage, host:Object, cfg:Object, ownUltRank:Function):void {
            tick++;
            if (board != null && board.stage == null) {
                drop();
            }
            if (failed || st == null || (errors > 0 && getTimer() - errorAt < 1000 && getTimer() >= errorAt)) {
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
                if (!open()) {
                    if (shown) {
                        shown = ctrl = false;
                        drag = null;
                        tip.hide();
                    }
                    return;
                }
                cfgNow = cfg;
                if (!shown) {
                    shown = true;
                    openedAt = getTimer();
                    BoardInk.reload();
                    details.again();
                    frameKey = "";
                }
                // Ctrl while the board is open shows the details, not the stats panel. The key is read from the shared clip:
                // either movie can be the one that gets it.
                var held:Boolean = bus != null && bus["statsCtrl"] === true;
                if (held) {
                    bus["statsCancel"] = true;
                }
                if (held != ctrl) {
                    ctrl = held;
                    openedAt = getTimer();
                    frameKey = "";
                }
                if (drag != null) {
                    dragOn();
                }
                settle(board);
                // the game arranged its rows again (the board opened, a player joined): back to our places at once
                var now:int = getTimer();
                if (frameKey == "" || moved()) {
                    drawAll(host, ownUltRank, cfg);
                } else if (now - stepAt >= STEP_MS || now < stepAt) {
                    fit(cfg); // the HUD Scale, the minimap and the window can change with the board open
                    stepAt = now;
                    step = (step + 1) % 6;
                    if (step < 5) {
                        one(rows[step], host, ownUltRank);
                        one(rows[step + 5], host, ownUltRank);
                    } else {
                        var before:String = String(order.mcBlue) + "|" + order.mcRed + "|" + own;
                        sides();
                        sortLanes();
                        if (before != String(order.mcBlue) + "|" + order.mcRed + "|" + own) {
                            drawAll(host, ownUltRank, cfg);
                        } else {
                            head.draw();
                            details.draw();
                        }
                    }
                }
                BoardInk.late();
                count();
                // what is under the mouse: at once when it moved, else ten times a second
                if (tick % 3 == 0 && (stage.mouseX != mouseX || stage.mouseY != mouseY || now - hoverAt > 100 || now < hoverAt)) {
                    mouseX = stage.mouseX;
                    mouseY = stage.mouseY;
                    hoverAt = now;
                    hover();
                }
            } catch (err:Error) {
                // One bad moment (a row that is just being rebuilt) mustn't freeze the board for the whole match: it is
                // tried again a second later, ten times at most.
                errorAt = getTimer();
                failed = ++errors >= 10;
                frameKey = "";
                HudKit.fail("board", err);
            }
        }

        // everything at once: the board opened, a row moved, the details opened
        private function drawAll(host:Object, ownUltRank:Function, cfg:Object):void {
            read(host, ownUltRank);
            sortLanes();
            place(cfg);
            draw();
        }

        // One row, read and drawn again. The open board is gone through in six steps, a full round three times a second:
        // all at once would cost one long frame each time.
        private function one(o:Object, host:Object, ownUltRank:Function):void {
            if (o.used) {
                readRow(o, host, ownUltRank);
                placeRow(o);
                drawRow(o);
                ground();
            }
        }

        // The seconds go on by themselves between two rounds, each at its own time: a row is drawn again when one changed.
        private function count():void {
            for each (var o:Object in rows) {
                if (!o.used) {
                    continue;
                }
                var back:int = BoardInk.left(o.ends, "back", o.back), ult:int = BoardInk.left(o.ends, "ult", o.ult.left);
                var fresh:Boolean = back != o.back || ult != o.ult.left;
                o.back = back;
                o.ult.left = ult;
                for (var k:int = 0; k < 3; k++) {
                    var cd:int = BoardInk.left(o.ends, "cd" + k, o.cds[k]);
                    fresh = fresh || cd != o.cds[k];
                    o.cds[k] = cd;
                }
                if (fresh) {
                    drawRow(o);
                    ground();
                }
            }
            head.count();
        }

        // on the screen, with every parent
        private function open():Boolean {
            for (var o:DisplayObject = board; o != null; o = o.parent) {
                if (!o.visible) {
                    return false;
                }
            }
            return board != null && board.stage != null;
        }

        // the match is over: our listeners and clips go (the Loaders are HudKit's and unloaded there)
        public function drop():void {
            if (stage != null) {
                stage.removeEventListener(MouseEvent.MOUSE_DOWN, onPress, true);
                stage.removeEventListener(MouseEvent.MOUSE_UP, onRelease, true);
            }
            if (bus != null && bus["boardAt"] === zone) {
                bus["boardAt"] = null;
            }
            // the game can put the same board back for the next match, and then ours is already gone from it
            for each (var o:Object in under != null && under.parent != null ? rows : []) {
                if (o.clip == null) {
                    continue;
                }
                mouseOn(o, true);
                toneIcon(o, "mcPlayer", 1, 1);
                for (var c:int = 0; c < 11; c++) {
                    if (o.hid[c] === true) {
                        o.clip.getChildByName(slotName(c)).visible = true;
                    }
                }
                var face:DisplayObject = o.clip.getChildByName("mcPlayer");
                if (face != null) {
                    face.removeEventListener(MouseEvent.ROLL_OVER, noNameBox, false);
                }
                for (var k:int = 0; k < 3; k++) {
                    toneIcon(o, "mcSpell" + k, 1, 1);
                }
            }
            for each (var l:DisplayObject in hits.concat([under, over])) {
                if (l != null && l.parent != null) {
                    l.parent.removeChild(l);
                }
            }
            BoardInk.drop([under, over]);
            board = null;
            stage = null;
            bus = null;
            under = over = null;
            hits = [];
            kinds = [];
            rows = [];
            order = {mcBlue: [0, 1, 2, 3, 4], mcRed: [0, 1, 2, 3, 4]};
            dragged = {};
            laneKey = {};
            teamPanel = null;
            server = null;
            drag = null;
            frameKey = own = "";
            shown = failed = pinned = ctrl = false;
            errors = 0;
        }

        // ---- set up ----

        private function take(b:DisplayObjectContainer, st:Stage):void {
            board = b;
            stage = st;
            for (var c:int = b.numChildren - 1; c >= 0; c--) { // another bar's layers from the match before
                var n:String = b.getChildAt(c).name;
                if (n == UNDER || n == OVER || n == HIT) {
                    b.removeChildAt(c);
                }
            }
            under = BoardInk.layer();
            under.name = UNDER;
            over = BoardInk.layer();
            over.name = OVER;
            var bounds:DisplayObject = b.getChildByName("mcBounds");
            var at0:int = bounds != null ? b.getChildIndex(bounds) + 1 : 0;
            hits = [];
            for (var i:int = 0; i < 3; i++) {
                var h:Sprite = new Sprite();
                h.name = HIT;
                if (i == 2) { // the board's and the details' are their own backgrounds (ground(), BoardDetails)
                    BoardInk.rect(h.graphics, 0x090D0E, 1, 0, 0, 100, 100);
                }
                b.addChildAt(h, at0++);
                hits.push(h);
            }
            b.addChildAt(under, at0);
            b.addChild(over);
            // One layer for each kind of piece, not one for each row: what is alike is drawn together.
            kinds = [];
            for (i = 0; i < 4; i++) {
                kinds.push(BoardInk.layer(over));
            }
            rows = [];
            for each (var side:String in SIDES) {
                for (i = 0; i < 5; i++) {
                    rows.push(row(side, i));
                }
            }
            hot = BoardInk.shape(over);
            hot.visible = false;
            hot.graphics.beginFill(0xFFFFFF, 0.045);
            hot.graphics.drawRect(0, 0, HALF_W, ROW_H);
            hot.graphics.endFill();
            dots = BoardInk.shape(over);
            dots.visible = false;
            for (i = 0; i < 24; i++) {
                BoardInk.rect(dots.graphics, 0xA79F93, 1, i % 2 * 5, 10 + int(i / 2) * 5.5, 2, 2);
            }
            head = new BoardTop(this, over);
            details = new BoardDetails(this, over, hits[1]);
            tip = new BoardTip(this, over);
            bus = HudKit.shared(st);
            if (bus != null) {
                bus["boardAt"] = zone;
            }
            st.addEventListener(MouseEvent.MOUSE_DOWN, onPress, true, 0, false);
            st.addEventListener(MouseEvent.MOUSE_UP, onRelease, true, 0, false);
            HudKit.log("HUDPROBE board taken: " + b.name + " of " + (b.loaderInfo != null ? b.loaderInfo.url : "?"));
        }

        private function noNameBox(e:MouseEvent):void {
            if (!failed) {
                e.stopImmediatePropagation();
            }
        }

        private function row(side:String, i:int):Object {
            var clip:DisplayObjectContainer = board.getChildByName(side + i) as DisplayObjectContainer;
            var o:Object = {side: side, i: i, clip: clip, used: false, place: i, lane: 0, left: true, at: LEFT, y: 0, greys: {}, state: "", who: "",
                url: "", shaper: "", role: "", roleUrl: "", level: 0, back: 0, off: false, me: false, nums: [0, 0, 0, 0], has: [], counts: [0, 0], cds: [0, 0, 0],
                ends: {}, ult: {left: -3}, streak: 0, dry: 0, known: false, last: null, frames: [], hid: {}, band: "", back0: 0, coverKey: "", markKey: "", spans: {}};
            // ours says who it is: the game's name box would lie over it. First on the button, so the game's doesn't run
            var face:DisplayObject = clip != null ? clip.getChildByName("mcPlayer") : null;
            if (face != null) {
                face.addEventListener(MouseEvent.ROLL_OVER, noNameBox, false, 100);
            }
            // what another bar's board left on the same clips, when that one didn't get to clean up: a slot switched off, a gray picture
            for (var h:int = 0; clip != null && h < 11; h++) {
                var slot:DisplayObject = clip.getChildByName(slotName(h));
                o.hid[h] = slot != null && !slot.visible;
            }
            o.greys = {mcPlayer: "?", mcSpell0: "?", mcSpell1: "?", mcSpell2: "?"};
            o.parts = [];
            for (var n:int = 0; n < 4; n++) { // cells, pictures, marks on them, texts
                o.parts.push(BoardInk.layer(kinds[n]));
            }
            o.cover = BoardInk.shape(o.parts[0]);
            o.pic = BoardInk.pic(o.parts[1]);
            o.mark = BoardInk.shape(o.parts[2]);
            var s:Sprite = o.parts[3];
            o.name = BoardInk.text(s, 21);
            o.sub = BoardInk.text(s, 14);
            o.pay = BoardInk.text(s, 18, BoardInk.NUMBER);
            o.flame = BoardInk.flame(o.parts[1], 18);
            o.lv = BoardInk.text(s, 16, BoardInk.NUMBER, true);
            o.rs = BoardInk.text(s, 25, BoardInk.NUMBER);
            o.ut = BoardInk.text(s, 22, BoardInk.NUMBER);
            o.kda = [];
            for each (var size:Number in [24, 20, 20, 18]) {
                o.kda.push(BoardInk.text(s, size, BoardInk.NUMBER));
            }
            o.cd = [];
            o.lock = [];
            for (var k:int = 0; k < 3; k++) {
                o.cd.push(BoardInk.text(s, 20, BoardInk.NUMBER));
                o.lock.push(BoardInk.text(s, 14, BoardInk.NUMBER));
            }
            o.count = [BoardInk.text(s, 16, BoardInk.NUMBER, true), BoardInk.text(s, 16, BoardInk.NUMBER, true)];
            for (var c:int = 0; clip != null && c < clip.numChildren; c++) {
                var d:DisplayObject = clip.getChildAt(c);
                if (d.name.indexOf("mc") != 0 && d.name.indexOf("__dg") != 0) {
                    o.frames.push(d); // the old slot frames
                }
            }
            return o;
        }

        // ---- the match server's part ----

        // hud.board {vim: [blue, red], lanes: [[blue, red] top, bottom, hunters], players: [{name, shaper, side, lane, streak, dry, harass}]}.
        // Every field may be missing.
        private function onServer(d:Object):void {
            if (d == null) {
                return;
            }
            var out:Object = {vim: pair(d.vim), lanes: null, players: {}, shapers: {}};
            var l:Array = d.lanes as Array;
            if (l != null && l.length == 3) {
                out.lanes = [pair(l[0]), pair(l[1]), pair(l[2])];
            }
            var p:Array = d.players as Array;
            for (var i:int = 0; p != null && i < p.length && i < 10; i++) {
                if (p[i] != null && p[i].name is String) {
                    var on:String = p[i].side == "red" ? "mcRed" : "mcBlue", cls:String = String(p[i].shaper).toLowerCase();
                    var one:Object = {
                        lane: whole(p[i].lane, 3), streak: whole(p[i].streak, 99), dry: whole(p[i].dry, 99), harass: whole(p[i].harass, 99999)};
                    out.players[on + String(p[i].name).toLowerCase()] = one;
                    if (HudKit.SHAPER_NAMES[cls] != null) {
                        out.shapers[on + HudKit.SHAPER_NAMES[cls]] = one;
                    }
                }
            }
            server = out; // the next round shows it
        }

        private static function whole(v:*, most:int):int {
            var n:Number = Number(v);
            return isNaN(n) || n < 0 ? 0 : int(Math.min(most, n));
        }

        private static function pair(a:*):Array {
            var l:Array = a as Array;
            if (l == null || l.length != 2 || isNaN(Number(l[0])) || isNaN(Number(l[1]))) {
                return null;
            }
            return [Number(l[0]), Number(l[1])];
        }

        // [ours, theirs] of a server pair, null when it isn't there
        internal function ours(p:Array):Array {
            return p == null ? null : leftSide == "mcBlue" ? p : [p[1], p[0]];
        }

        internal function word(o:Object):Object {
            if (server == null) {
                return null;
            }
            var w:Object = server.players[o.side + String(o.who).toLowerCase()];
            return w != null || o.shaper == "" ? w : server.shapers[o.side + o.shaper]; // a bot's row is named "Vex BOT"
        }

        private static const LANES_FROM:int = 302; // the match server has given every lane it can by then (board.h)

        // Every row's lane by the server. Later in the match somebody without one (away from the game) gets the open place,
        // so that the others stand beside their lane; the lane's number stays off (the server leaves it out).
        private function lanes():void {
            var late:Boolean = clockSeconds() >= LANES_FROM;
            for (var from:int = 0; from < 10 && from < rows.length; from += 5) {
                var n:Array = [0, 0, 0, 0], i:int, o:Object;
                for (i = from; i < from + 5; i++) {
                    o = rows[i];
                    var w:Object = o.used ? word(o) : null;
                    o.lane = w != null ? w.lane : 0;
                    n[o.lane] += o.used ? 1 : 0;
                }
                for (i = from; late && n[1] + n[2] + n[3] > 0 && i < from + 5; i++) {
                    o = rows[i];
                    if (o.used && o.lane == 0) {
                        o.lane = o.role == "Hunter" || (n[1] > 1 && n[2] > 1 && n[3] == 0) ? 3 : n[1] <= n[2] ? 1 : 2;
                        n[o.lane]++;
                    }
                }
            }
        }

        // Rows in lane order: top, bottom, Hunters. Once per side when the server knows the lanes, never again after the
        // player moved a row.
        private function sortLanes():void {
            lanes();
            for each (var side:String in SIDES) {
                var from:int = side == "mcRed" ? 5 : 0, key:String = "", all:Boolean = true, list:Array = [];
                for (var i:int = 0; i < 5; i++) {
                    var o:Object = rows[from + i], lane:int = o.used ? o.lane : 0;
                    all = all && (!o.used || lane > 0);
                    key += o.used ? o.who + lane + "," : "";
                    list.push({i: i, k: (o.used ? lane : 9) * 10 + order[side].indexOf(i)});
                }
                if (!all || dragged[side] || laneKey[side] == key) {
                    continue;
                }
                laneKey[side] = key;
                list.sortOn("k", Array.NUMERIC);
                for (i = 0; i < 5; i++) {
                    order[side][i] = list[i].i;
                }
            }
        }

        // ---- what the rows say ----

        private static function field(c:DisplayObjectContainer, n:String):String {
            return HudKit.textIn(c.getChildByName(n));
        }

        private static function digits(s:String):int {
            return s == null ? 0 : int(Str.keep(s, Str.DIGITS));
        }

        // a cooldown button's seconds, 0 when it shows none
        private static function secondsOn(btn:Object):int {
            var t:DisplayObject = btn is DisplayObjectContainer ? (btn as DisplayObjectContainer).getChildByName("mcTimeLeft") : null;
            if (t == null || !t.visible) {
                return 0;
            }
            var s:String = HudKit.textIn(t), clock:Number = s.indexOf(":") > 0 ? HudKit.seconds(s) : NaN;
            // the last seconds can have a decimal ("8.1"): it must not come out as 81
            return isNaN(clock) ? int(Math.ceil(Number(Str.keep(s, Str.DIGITS + ".")))) : int(clock);
        }

        private static function picture(btn:DisplayObject):String {
            var c:DisplayObjectContainer = btn as DisplayObjectContainer;
            return c != null ? HudKit.iconUrl(c.getChildByName("mcIcon")) : "";
        }

        private static function stacks(btn:DisplayObject):int {
            var c:DisplayObjectContainer = btn as DisplayObjectContainer;
            var t:DisplayObject = c != null ? c.getChildByName("mcStacks") : null;
            return t != null && t.visible ? digits(HudKit.textIn(t)) : 0;
        }

        private static function inUse(clip:DisplayObject):Boolean {
            return clip != null && clip.visible && clip.y < PARKED;
        }

        private function moved():Boolean {
            if (Math.abs(board.x - setX) > 0.5 || Math.abs(board.y - setY) > 0.5) {
                return true; // the game put the board back in the middle
            }
            for each (var o:Object in rows) {
                if (inUse(o.clip) != o.used || (o.used && Math.abs(o.clip.y - o.y) > 0.5)) {
                    return true;
                }
            }
            return false;
        }

        // Role_Carry and so on, as HudInfoPing names them
        private static function roleOf(url:String):String {
            var s:String = url.toLowerCase();
            return s == "" ? "" : s.indexOf("carry") >= 0 || s.indexOf("gladiator") >= 0 ? "Gladiator" :
                s.indexOf("support") >= 0 || s.indexOf("tactician") >= 0 ? "Tactician" :
                s.indexOf("jungler") >= 0 || s.indexOf("hunter") >= 0 ? "Hunter" :
                s.indexOf("roamer") >= 0 || s.indexOf("predator") >= 0 ? "Predator" : "";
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

        // who sits where: names, the player's own side, the rows' places
        private function sides():void {
            var me:String = HudKit.localName().toLowerCase(), o:Object;
            own = "";
            for each (o in rows) {
                o.used = inUse(o.clip);
                if (o.used) {
                    o.who = field(o.clip, "mcName");
                    o.me = me != "" && o.who.toLowerCase() == me;
                    if (o.me) {
                        own = o.side;
                    }
                }
            }
            leftSide = own != "" ? own : "mcBlue";
            for each (o in rows) {
                o.left = o.side == leftSide;
                o.at = o.left ? LEFT : RIGHT;
                o.ally = own != "" && o.left;
                o.place = order[o.side].indexOf(o.i);
                o.y = o.used ? ROWS_Y + ROW_STEP * o.place : 644;
            }
        }

        private function read(host:Object, ownUltRank:Function):void {
            sides();
            for each (var o:Object in rows) {
                if (o.used) {
                    readRow(o, host, ownUltRank);
                }
            }
        }

        private function readRow(o:Object, host:Object, ownUltRank:Function):void {
            var c:DisplayObjectContainer = o.clip, k:int;
            var face:DisplayObject = c.getChildByName("mcPlayer"), plug:DisplayObject = c.getChildByName("mcDisconnected");
            o.url = picture(face);
            o.folder = folder(o.url);
            var n:Object = HudKit.SHAPER_NAMES[o.folder.toLowerCase()];
            o.shaper = n != null ? String(n) : "";
            o.off = plug != null && plug.visible;
            o.back = BoardInk.even(o.ends, "back", o.off ? 0 : secondsOn(face));
            o.state = (o.off ? "o" : o.back > 0 ? "d" : "") + (o.me ? "m" : "");
            o.level = digits(field(c, "mcLevel"));
            o.roleUrl = picture(c.getChildByName("mcRole"));
            o.role = roleOf(o.roleUrl);
            var list:Array = ["mcKills", "mcDeaths", "mcAssists", "mcCreeps"];
            for (k = 0; k < 4; k++) {
                o.nums[k] = digits(field(c, list[k]));
            }
            o.has = [];
            for (k = 0; k < 11; k++) {
                o.has.push(picture(c.getChildByName(slotName(k))) != "");
            }
            for (k = 0; k < 2; k++) {
                o.counts[k] = o.has[6 + k] ? stacks(c.getChildByName("mcCons" + k)) : 0;
            }
            runs(o);
            o.ult = o.ally && !o.off ? ultOf(o, host, ownUltRank) : {left: -3};
            o.ult.left = BoardInk.even(o.ends, "ult", o.ult.left);
            for (k = 0; k < 3; k++) {
                o.cds[k] = BoardInk.even(o.ends, "cd" + k, o.has[8 + k] && o.ally && !o.off ? spellLeft(o, k, host) : 0);
            }
        }

        // items 0-5, consumables 6-7, spells 8-10
        private static function slotName(k:int):String {
            return k < 6 ? "mcItem" + k : k < 8 ? "mcCons" + (k - 6) : "mcSpell" + (k - 8);
        }

        private static function slotX(at:Object, k:int):Number {
            return k < 6 ? at.items + at.dir * 39 * k : k < 8 ? at.cons + at.dir * 39 * (k - 6) : at.spells + at.dir * 39 * (k - 8);
        }

        // Kills without dying, and deaths without a kill: the server's word, else counted from the score as it changes
        // (not known for somebody who had both before we looked).
        private function runs(o:Object):void {
            var k:int = o.nums[0], d:int = o.nums[1], w:Object = word(o), l:Object = o.last;
            if (l == null || l.who != o.who || k < l.k || d < l.d) {
                o.known = k == 0 || d == 0;
                o.streak = d == 0 ? k : 0;
                o.dry = k == 0 ? d : 0;
            } else if (k != l.k || d != l.d) {
                if (d != l.d) {
                    o.dry = (k != l.k ? 0 : o.dry) + d - l.d;
                    o.streak = 0;
                } else {
                    o.streak += k - l.k;
                    o.dry = 0;
                }
                o.known = true;
            }
            o.last = {who: o.who, k: k, d: d};
            if (w != null) {
                o.streak = w.streak;
                o.dry = w.dry;
                o.known = true;
            }
        }

        // what a kill on this player pays, base and bonus (gms/core/damage/kills.h, PlayerKillBaseGold)
        private static const PAYS_DRY:Array = [300, 270, 189, 132, 93, 65, 46, 32, 22];

        internal function pays(o:Object):int {
            return o.streak > 0 ? 300 + 50 * Math.min(4, o.streak) : PAYS_DRY[Math.min(8, o.dry)];
        }

        internal function team(ours:Boolean):String {
            return head.team(ours);
        }

        // the game's own heading of a side
        internal function heading(side:String):String {
            var h:DisplayObjectContainer = board.getChildByName(side + "Header") as DisplayObjectContainer;
            return h != null ? field(h, side + "Text") : "";
        }

        // a picture's path without the client's img://
        internal static function path(url:String):String {
            var i:int = url.indexOf("://");
            return i < 0 ? url : url.substr(i + 3);
        }

        // for the hover texts: a 1080p pixel, the screen's right edge and top, in the board's units
        internal function get unit():Number {
            return HudKit.screenScale(stage) / scaleNow;
        }

        internal function get right():Number {
            return board.globalToLocal(new Point(stage.stageWidth, 0)).x;
        }

        internal function get top():Number {
            return board.globalToLocal(new Point(0, 0)).y;
        }

        internal function clockSeconds():Number {
            return bus != null ? Number(bus["clockSec"]) : NaN;
        }

        internal function tactician(o:Object):int {
            var w:Object = word(o);
            return w != null ? w.harass : 0;
        }

        // ---- places ----

        // The board and its close button are the game's own UIComponents: scaleX is what they were told, actualScaleX what
        // they have. A new scale makes them redraw later, and the board's redraw puts it back in the middle of the
        // screen, so that redraw is done here, before the place is set.
        private static function at(o:DisplayObject, x:Number, y:Number, sx:Number, sy:Number):void {
            if (o == null) {
                return;
            }
            var own:Boolean = "actualScaleX" in o && "actualScaleY" in o;
            var nx:Number = own ? o["actualScaleX"] : o.scaleX, ny:Number = own ? o["actualScaleY"] : o.scaleY;
            if (Math.abs(nx - sx) > 0.0003) o.scaleX = sx;
            if (Math.abs(ny - sy) > 0.0003) o.scaleY = sy;
            if (own) {
                settle(o);
            }
            if (Math.abs(o.x - x) > 0.1) o.x = x;
            if (Math.abs(o.y - y) > 0.1) o.y = y;
        }

        // a redraw the game has waiting, done now (nothing happens when none is)
        private static function settle(o:Object):void {
            if ("validateNow" in o) {
                o.validateNow();
            }
        }

        // the game's own piece, never shown: seen through at alpha 0 it would still be drawn each frame
        private static function gone(o:DisplayObject):void {
            clear(o); // the game can show it again
            if (o != null && o.visible) {
                o.visible = false;
            }
        }

        // whether it is visible is read, here or by other classes: only seen through
        private static function clear(o:DisplayObject):void {
            if (o != null && o.alpha != 0) {
                o.alpha = 0;
            }
        }

        internal function get wide():Boolean {
            return pinned || ctrl;
        }

        private function place(cfg:Object):void {
            var n:int = 0;
            for each (var o:Object in rows) {
                n = o.used ? Math.max(n, o.place + 1) : n;
                mouseOn(o, o.used);
                if (o.used) {
                    placeRow(o);
                } else {
                    clear(o.clip);
                }
            }
            height = ROWS_Y + ROW_STEP * Math.max(1, n) + 11;
            for each (var hide:String in ["mcBounds", "mcFooter", "mcHeader", "mcBlueHeader", "mcRedHeader"]) {
                gone(board.getChildByName(hide));
            }
            at(board.getChildByName("mcBounds"), 0, 0, 1, 1);
            at(board.getChildByName("mcCloseButton"), 1684, 18, 1, 1);
            var tab:Number = height + (wide ? BoardDetails.TAB_Y : 0);
            box(hits[0], 0, 0, 100, 100, true);
            box(hits[1], BoardDetails.X, height + BoardDetails.GAP, 100, 100, wide);
            box(hits[2], BoardDetails.TAB_X, tab, BoardDetails.TAB_W, BoardDetails.TAB_H, true);
            fit(cfg);
        }

        // A row nobody has waits under the board, seen through. It must not take the clicks meant for the ground there.
        private static function mouseOn(o:Object, on:Boolean):void {
            var c:DisplayObjectContainer = o.clip;
            if (c == null) {
                return;
            }
            if (!on) {
                o.mouse = o.mouse != null ? o.mouse : [c.mouseEnabled, c.mouseChildren];
                if (c.mouseEnabled || c.mouseChildren) {
                    HudKit.noHit(c);
                }
            } else if (o.mouse != null) {
                c.mouseEnabled = o.mouse[0];
                c.mouseChildren = o.mouse[1];
                o.mouse = null;
                try {
                    Object(getDefinitionByName("scaleform.gfx.InteractiveObjectEx")).setHitTestDisable(c, false);
                } catch (err:Error) { // no such class outside the client
                }
            }
        }

        private static function box(s:Sprite, x:Number, y:Number, w:Number, h:Number, on:Boolean):void {
            if (s.visible != on) {
                s.visible = on;
            }
            at(s, x, y, w / 100, h / 100);
        }

        // Where the board goes and how big it is, by the mock's rules: under the crest and the portraits, above the
        // bottom bar, never on the minimap, with its details too (so opening them moves nothing). In units of a 1080p
        // screen; HudTeam, HudMap and HudBar place their parts by the same numbers.
        private function fit(cfg:Object):void {
            var cs:Number = HudKit.screenScale(stage), sw:Number = stage.stageWidth / cs, sh:Number = stage.stageHeight / cs;
            var u:Number = HudKit.userScale(cfg), s:Number = HudKit.hudFactor(u);
            var crest:Number = u > 1 ? Math.min(u, Math.max(1, (sw / 2 - 14) / (292 + 412 * 0.85))) : u;
            var size:int = bus != null ? int(bus.mapSize) : 0;
            var inner:Number = Math.min(260 * u * (size >= 50 && size <= 200 ? size : 100) / 100, sw / 2 - 341 * s - 22 * s - 4, sh * 0.48 - 46 * s);
            var map:Rectangle = new Rectangle(sw - inner - 22 * s, sh - inner - 46 * s, inner + 22 * s, inner + 46 * s);
            var told:Rectangle = bus != null ? bus["mapBox"] as Rectangle : null; // HudMap's own word: the minimap can be on the left
            if (told != null && told.width > 20) {
                map = new Rectangle(told.x / cs, told.y / cs, told.width / cs, told.height / cs);
            }
            var mapLeft:Boolean = map.x + map.width * 0.5 < sw * 0.5;
            // the portraits: a row beside the crest, or down the sides
            var sides:Boolean = (HudKit.portraitsPref != "" ? HudKit.portraitsPref : bus != null && bus.portraits ? String(bus.portraits) : HudKit.str(cfg, "portraits", "top")) == "sides";
            var room:Number = sw / 2 - 412 * 0.85 * crest - 8 - 292 * crest, pw:Number = 96 * s, py:Number = 0;
            var need:Number = 5 * (pw * 1.13 + s) + s;
            if (need > room) {
                var q:Number = pw * room / need;
                if (q < 40) {
                    py = 35 * 0.85 * crest + 4 * s;
                    q = Math.max(40, Math.min(pw * 0.65, pw * (sw / 2 - 292 * crest) / need));
                }
                pw = q;
            }
            if (sides) {
                pw = Math.max(96 * s * 0.6, Math.min(pw, 96 * s * 0.8));
                var tall:Number = 4 * (pw * 1.13 * 64 / 60 + 3 * s) + pw * 1.13 * 64 / 60, high:Number = map.y - 4 * s - 192;
                pw = tall > high ? pw * high / tall : pw;
                py = 0;
            }
            var fw:Number = pw * 1.13, fh:Number = fw * 64 / 60;
            var topY:Number = Math.max(97 * crest, sides ? 0 : py + fh) + 8, low:Number = sh - 120 * s - 26, m:Number = sides ? fw + 8 : 8;
            var full:Number = height + BoardDetails.TAB_Y + BoardDetails.TAB_H + 1, want:Number = Math.max(s, 0.8 / cs), bw:Number = W + 22;
            var free:Number = mapLeft ? sw - map.right - 8 : map.x - 8; // from the far edge to the minimap
            var above:Number = Math.min(want, (low - topY) / full, (map.y - 8 - topY) / full, (sw - 2 * m) / bw);
            var beside:Number = Math.min(want, (low - topY) / full, (free - m) / bw);
            var middle:Number = Math.min(want, (low - topY) / full, (map.y - 8 - topY) / height, (sw - 2 * m) / bw, 2 * (free - sw / 2) / 1340);
            var mid:Boolean = middle >= 0.92 * Math.max(above, beside);
            var k:Number = Math.max(0.3, mid ? middle : Math.max(above, beside));
            // from the side away from the minimap
            var x:Number = Math.max(m, Math.min(sw / 2 - W * k / 2, (mid || above >= beside ? sw - m : free) - bw * k));
            if (mapLeft) {
                x = sw - x - W * k;
            }
            scaleNow = k * cs;
            var tl:Point = new Point(Math.round(x * cs), Math.round(topY * cs));
            var a:Point = board.parent.globalToLocal(tl), b:Point = board.parent.globalToLocal(new Point(tl.x + 1000 * scaleNow, tl.y + 1000 * scaleNow));
            at(board, a.x, a.y, (b.x - a.x) / 1000, (b.y - a.y) / 1000);
            setX = board.x;
            setY = board.y;
        }

        private function placeRow(o:Object):void {
            var c:DisplayObjectContainer = o.clip, p:Object = o.at, k:int;
            if (c.alpha != 1) {
                c.alpha = 1;
            }
            at(c, 0, o.y, 1, 1);
            for each (var hide:String in ["mcBg", "mcGold", "mcGoldIcon", "mcName", "mcLevel", "mcKills", "mcDeaths", "mcAssists", "mcCreeps"]) {
                gone(c.getChildByName(hide));
            }
            for each (var f:DisplayObject in o.frames) {
                gone(f);
            }
            // where the old row check of the pings looks for them
            at(c.getChildByName("mcName"), p.dir > 0 ? 187 : 1300, 8, 1, 1);
            at(c.getChildByName("mcLevel"), p.face + (p.dir > 0 ? 54 : 0), 64, 1, 1);
            // a button's picture (mcIcon, 32 x 32 at 2,2) under the mock's cell and a little past it
            var z:Number = ICON / 32, out:Number = (ICON - CELL) / 2;
            for (k = 0; k < 11; k++) {
                var btn:DisplayObjectContainer = c.getChildByName(slotName(k)) as DisplayObjectContainer;
                at(btn, slotX(p, k) - out - 2 * z, 38 - out - 2 * z, z, z);
                if (btn != null) {
                    // an empty slot of the game's lies fully under ours
                    if (btn.visible && !o.has[k]) {
                        btn.visible = false;
                        o.hid[k] = true;
                    } else if (o.has[k] && o.hid[k] === true) {
                        btn.visible = true;
                        o.hid[k] = false;
                    }
                    clear(btn.getChildByName("mcTimeLeft"));
                    clear(btn.getChildByName("mcActive"));
                    clear(btn.getChildByName(OVERLAY));
                    if (k >= 6) {
                        clear(btn.getChildByName("mcStacks"));
                    }
                }
            }
            at(c.getChildByName("mcRole"), p.role - 2 * 0.75, 7 - 2 * 0.75, 0.75, 0.75);
            z = ROW_H / 38;
            at(c.getChildByName("mcPlayer"), p.face - 3, 0, z, z);
            var face:DisplayObjectContainer = c.getChildByName("mcPlayer") as DisplayObjectContainer;
            for each (var m:String in ["mcTimeLeft", "mcTimer0", "mcTimer1"]) {
                clear(face != null ? face.getChildByName(m) : null);
            }
            // the plug (48 x 48, drawn at -131,-9) in the middle of the portrait
            at(c.getChildByName("mcDisconnected"), p.face + 39 + 107 * 0.8, 42 - 15 * 0.8, 0.8, 0.8);
        }

        // ---- drawing ----

        private function draw():void {
            for each (var o:Object in rows) {
                drawRow(o);
            }
            ground();
            head.draw();
            details.draw();
        }

        // The board's background with the rows' bands, in the sprite that takes the mouse: one piece, drawn once.
        private function ground():void {
            var key:String = String(height), o:Object;
            for each (o in rows) {
                key += "|" + o.band;
            }
            if (key == frameKey) {
                return;
            }
            frameKey = key;
            var g:Graphics = (hits[0] as Sprite).graphics;
            g.clear();
            BoardInk.frame(g, 0, 0, W, height);
            head.back(g);
            for each (o in rows) {
                if (o.band != "") {
                    BoardInk.rect(g, o.back0, 1, o.left ? IN : RIGHT_X, o.y, HALF_W, ROW_H);
                }
            }
        }

        private static function mix(rgb:uint, over:uint, a:Number):uint {
            var out:uint = 0;
            for (var sh:int = 16; sh >= 0; sh -= 8) {
                out |= uint(Math.round((rgb >> sh & 255) * a + (over >> sh & 255) * (1 - a))) << sh;
            }
            return out;
        }

        private function drawRow(o:Object):void {
            for each (var part:Sprite in o.parts) {
                if (part.visible != o.used) {
                    part.visible = o.used;
                }
                at(part, 0, o.y, 1, 1);
            }
            if (!o.used) {
                o.band = "";
                return;
            }
            var p:Object = o.at, dead:Boolean = o.back > 0, quiet:Boolean = dead || o.off, k:int, x:Number;
            var back:uint = BoardInk.surface((o.y + 42) / height, dead ? 0.02 : o.me ? 0.08 : 0.04);
            o.back0 = back;
            o.band = [o.left, o.y, back].join();
            var dim:Function = function (rgb:uint):uint { return quiet ? mix(rgb, back, 0.55) : rgb; };

            // the cells' frames, over the game's pictures
            var key:String = [o.left, back, o.state, o.has.join("")].join("|");
            if (o.coverKey != key) {
                o.coverKey = key;
                drawCover(o, back, quiet);
            }

            // the ultimate
            var u:int = o.ult.left, learned:Boolean = u != -1, wait:Boolean = u > 0 || u == -2;
            BoardInk.show(o.pic, learned && o.folder != "" ? "heroes/" + o.folder + "/shared/ui/textures/" +
                (o.folder.toLowerCase() == "artist" ? "artistMaster" : o.folder) + "_r_active_full.dds" : "", p.ult + 2, 22, 40);
            key = [o.left, o.ally, learned, wait, u == 0, quiet, back].join("|");
            if (o.markKey != key) {
                o.markKey = key;
                var g:Graphics = o.mark.graphics, cx:Number = p.ult + 22;
                g.clear();
                if (learned) { // the picture's corners go back into the row: cheaper than a round mask on each
                    g.beginFill(back, 1);
                    g.drawRect(cx - 21, 21, 42, 42);
                    g.drawCircle(cx, 42, 20.5);
                    g.endFill();
                }
                if (learned && !quiet && !o.ally) { // an enemy's: muted by a layer, not by a filter each frame
                    g.beginFill(VEIL, 0.5);
                    g.drawCircle(cx, 42, 20.5);
                    g.endFill();
                }
                if (learned && quiet) {
                    g.beginFill(back, 0.45);
                    g.drawCircle(cx, 42, 20.5);
                    g.endFill();
                }
                BoardInk.hoop(g, u == 0 ? 0xE9BD55 : learned ? 0x000000 : 0x2C3432, 1, cx, 42, 22, 2);
                tone(o, "ult", o.pic.l, wait || quiet ? 0 : 1, wait || quiet ? 0.45 : 1);
            }
            BoardInk.put(o.ut, u > 0 ? BoardInk.wait(u) : "", p.ult + 22, 41.6, 0.5, dead ? OFF : u > 30 ? FAR : 0xFFFFFF, u > 99 ? 16 : 22);

            // who
            var sub:String = o.off ? "Disconnected" : dead ? "Back in " + o.back + " s" : o.shaper;
            var pay:String = o.known && o.streak >= 3 && !quiet ? String(pays(o)) : "";
            var pw:Number = BoardInk.put(o.pay, pay, 0, 20.6, 0, BoardInk.GOLD);
            var sw:Number = BoardInk.put(o.sub, sub, 0, 22.1, 0, dead ? BoardInk.THEM : BoardInk.DIM);
            var nw:Number = BoardInk.put(o.name, o.who, 0, 19.6, 0, quiet ? DEAD_NAME : o.me ? ME : BoardInk.PLAIN, 0,
                (o.left ? 292 : 320) - sw - 9 - (pay != "" ? pw + 26 : 0));
            x = p.name;
            slide(o.name, p.dir > 0 ? x : x - nw);
            x += p.dir * (nw + 9);
            slide(o.sub, p.dir > 0 ? x : x - sw);
            x += p.dir * (sw + 10);
            if (pay != "") {
                BoardInk.move(o.flame, p.dir > 0 ? x : x - 12.3, 11);
                x += p.dir * 15.5;
                slide(o.pay, p.dir > 0 ? x : x - pw);
            } else if (o.flame.visible) {
                o.flame.visible = false;
            }
            BoardInk.put(o.lv, dead || o.level < 1 ? "" : String(o.level), p.level, 73.7, p.levelTo, LEVEL);
            BoardInk.put(o.rs, dead ? String(o.back) : "", p.face + 39, 42, 0.5, 0xF2F2F2);
            toneIcon(o, "mcPlayer", quiet ? 0 : 1, quiet ? 0.4 : 1);

            // how
            for (k = 0; k < 3; k++) { // the lines between them are drawn (drawCover)
                BoardInk.put(o.kda[k], String(o.nums[k]), p.nums[k * 2], 42.6, 0.5, dim(k == 0 ? KILLS : NUM));
            }
            BoardInk.put(o.kda[3], String(o.nums[3]), p.hits, 41.7, 0.5, NUM);

            // the seconds and counts on the icons
            for (k = 0; k < 3; k++) {
                x = slotX(p, 8 + k) + CELL * 0.5;
                var left:int = o.cds[k];
                toneIcon(o, "mcSpell" + k, left > 0 ? 0.45 : 1, left > 0 ? 0.42 : 1);
                BoardInk.put(o.cd[k], left > 0 ? BoardInk.wait(left) : "", x, 55.6, 0.5, dead ? OFF : left > 30 ? FAR : 0xFFFFFF, left > 99 ? 16 : 20);
                BoardInk.put(o.lock[k], o.me && !o.has[8 + k] && o.level > 0 && o.level < SPELL_LEVEL[k] ? String(SPELL_LEVEL[k]) : "", x, 55.6, 0.5, OFF);
                if (k < 2) {
                    BoardInk.put(o.count[k], o.counts[k] > 1 ? String(o.counts[k]) : "", slotX(p, 6 + k) + 32, 63, 1, dim(0xFFFFFF));
                }
            }
        }

        // a text of ours that is already written, to another x
        private static function slide(o:Object, x:Number):void {
            if (o.t.visible && Math.abs(o.t.x - x + 2) > 0.1) {
                o.t.x = x - 2;
            }
        }

        private function drawCover(o:Object, back:uint, quiet:Boolean):void {
            var p:Object = o.at, g:Graphics = o.cover.graphics, x:Number;
            var team:uint = o.left ? BoardInk.US : BoardInk.THEM;
            g.clear();
            // the portrait is 84 wide in a 78 wide place: the board's frame and the row over its two edges
            var e:Number = o.left ? 8 : 1713;
            BoardInk.rect(g, 0x3F8186, 1, o.left ? e : e + 1, 0, 2, ROW_H);
            BoardInk.rect(g, 0x04191B, 1, o.left ? e + 2 : e, 0, 1, ROW_H);
            BoardInk.rect(g, back, 1, o.left ? 88.8 : 1632, 0, 3.2, ROW_H);
            // its inner part fades into the row
            BoardInk.fade(g, [back, back], o.left ? [0, 1] : [1, 0], [0, 255], o.left ? 57.8 : 1635, 0, 31.2, ROW_H, false);
            BoardInk.rect(g, team, 0.7, p.edge, 0, 2, ROW_H);
            g.beginFill(quiet ? mix(SLASH, back, 0.55) : SLASH, 1);
            for (var s:int = 1; s < 4; s += 2) { // the slashes of kills, deaths and assists
                x = p.nums[s];
                g.moveTo(x + 2.2, 34);
                g.lineTo(x + 3.8, 34);
                g.lineTo(x - 2.2, 51);
                g.lineTo(x - 3.8, 51);
                g.lineTo(x + 2.2, 34);
            }
            g.endFill();
            // The cells, one fill for each color (BoardInk.edges). First the row's color around them, over the pictures'
            // bright rims, and in the empty ones.
            var k:int;
            g.beginFill(back, 1);
            for each (var run:Array in RUNS) {
                x = Math.min(slotX(p, run[0]), slotX(p, run[1]));
                var wide:Number = Math.abs(slotX(p, run[1]) - slotX(p, run[0])) + CELL;
                g.drawRect(x - 3.5, 34.5, wide + 7, 3.5);
                g.drawRect(x - 3.5, 38 + CELL, wide + 7, 3.5);
                g.drawRect(x - 3.5, 38, 3.5, CELL);
                g.drawRect(x + wide, 38, 3.5, CELL);
                for (k = run[0]; k < run[1]; k++) {
                    g.drawRect(Math.min(slotX(p, k), slotX(p, k + 1)) + CELL, 38, 3, CELL);
                }
            }
            for (k = 0; k < 11; k++) {
                if (!o.has[k]) {
                    g.drawRect(slotX(p, k), 38, CELL, CELL);
                }
            }
            g.endFill();
            tint(g, o, true, 0, 11, 0x000000, 0.08); // as the mock dims its pictures
            tint(g, o, true, o.left ? 11 : 8, 11, 0x000000, 0.065); // the enemies' spells a little more
            tint(g, o, false, 0, 11, 0xFFFFFF, 0.02);
            cells(g, o, true, 0x020303, 0);
            cells(g, o, true, 0x56615C, 1);
            cells(g, o, false, 0x2B3331, 0);
            if (quiet) { // everything the player has goes back into the row
                x = Math.min(slotX(p, 0), slotX(p, 10));
                BoardInk.rect(g, back, 0.45, x - 1, 37, Math.abs(slotX(p, 10) - slotX(p, 0)) + CELL + 2, CELL + 2);
                BoardInk.rect(g, back, 0.45, p.role - 1, 6, 26, 26);
            }
        }

        private static const RUNS:Array = [[0, 5], [6, 7], [8, 10]]; // items, consumables, spells

        // one color over every full or every empty cell from a to b
        private static function tint(g:Graphics, o:Object, full:Boolean, a:int, b:int, rgb:uint, alpha:Number):void {
            g.beginFill(rgb, alpha);
            for (var k:int = a; k < b; k++) {
                if (o.has[k] == full) {
                    g.drawRect(slotX(o.at, k), 38, CELL, CELL);
                }
            }
            g.endFill();
        }

        // a line of one color in every full or every empty cell
        private static function cells(g:Graphics, o:Object, full:Boolean, rgb:uint, inset:Number):void {
            g.beginFill(rgb, 1);
            for (var k:int = 0; k < 11; k++) {
                if (o.has[k] == full) {
                    BoardInk.edges(g, slotX(o.at, k) + inset, 38 + inset, CELL - 2 * inset, CELL - 2 * inset, 1);
                }
            }
            g.endFill();
        }

        // A picture's saturation and brightness, 1 and 1: as it is. A filter costs a pass every frame, so only what is on
        // cooldown or dead gets one, and only a change sets it again.
        private static function tone(o:Object, key:String, d:DisplayObject, sat:Number, light:Number):void {
            var k:String = sat + "|" + light;
            if (d == null || o.greys[key] == k || (o.greys[key] == null && k == "1|1")) {
                return;
            }
            o.greys[key] = k;
            if (k == "1|1") {
                d.filters = [];
                return;
            }
            var a:Number = sat * light, r:Number = 0.2127 * (light - a), g:Number = 0.7152 * (light - a), b:Number = 0.0722 * (light - a);
            d.filters = [new ColorMatrixFilter([r + a, g, b, 0, 0, r, g + a, b, 0, 0, r, g, b + a, 0, 0, 0, 0, 0, 1, 0])];
        }

        private static function toneIcon(o:Object, name:String, sat:Number, light:Number):void {
            var btn:DisplayObjectContainer = o.clip.getChildByName(name) as DisplayObjectContainer;
            tone(o, name, btn != null ? btn.getChildByName("mcIcon") : null, sat, light);
        }

        // ---- cooldowns, the own team's only ----

        // left: seconds, 0 ready, -1 not learned, -2 not ready without a number (a bot), -3 nothing to say
        private function ultOf(o:Object, host:Object, ownUltRank:Function):Object {
            if (o.me) {
                return {left: ownUltRank() < 1 ? -1 : host != null ? secondsOn(host["mcAbility3"]) : 0};
            }
            var rec:Object = record(o);
            if (rec != null && Number(rec.r) >= -1) {
                return {left: Number(rec.r) == -1 ? -1 : since(Number(rec.r), rec)};
            }
            if (o.level > 0 && o.level < ULT_LEVEL) {
                return {left: -1};
            }
            var ready:int = botUlt(o.folder);
            return {left: ready < 0 ? -3 : ready > 0 ? 0 : -2};
        }

        private function spellLeft(o:Object, k:int, host:Object):int {
            if (o.me) {
                return host != null ? secondsOn(host["mcSpell" + k]) : 0;
            }
            var rec:Object = record(o);
            return rec != null ? since(Number(rec["s" + k]), rec) : 0;
        }

        private static function since(secs:Number, rec:Object):int {
            return secs > 0 ? Math.max(0, Math.ceil(secs - (getTimer() - Number(rec.atMs)) / 1000)) : 0;
        }

        // HudInfoPing's record of a teammate, by player name, then by Shaper
        private function record(o:Object):Object {
            var ping:Object = stage.getChildByName("__dgPingBus");
            var all:Object = ping != null ? ping["allyCD"] : null;
            var rec:Object = all != null && o.who != "" ? all["p:" + o.who.toLowerCase()] : null;
            return rec != null ? rec : HudKit.allyRecord(stage, o.url);
        }

        // a teammate's ready mark on the team portraits: 1 ready, 0 not, -1 no such portrait
        private function botUlt(want:String):int {
            if (teamPanel == null || teamPanel.stage == null) {
                teamPanel = null;
                if (getTimer() - teamLookAt < 2000) {
                    return -1;
                }
                teamLookAt = getTimer();
                teamPanel = HudKit.findByChildren(stage, ["mcTeamMate0", "mcTeamMate1"], 9);
            }
            for (var i:int = 0; teamPanel != null && want != "" && i < 4; i++) {
                var mate:DisplayObjectContainer = teamPanel.getChildByName("mcTeamMate" + i) as DisplayObjectContainer;
                // HudTeam keeps each portrait in a sprite with the portrait's own name (HudKit.group)
                var held:DisplayObjectContainer = mate != null ? mate.getChildByName(mate.name) as DisplayObjectContainer : null;
                mate = held != null ? held : mate;
                if (mate != null && mate.visible && folder(picture(mate.getChildByName("mcIcon"))).toLowerCase() == want.toLowerCase()) {
                    var on:DisplayObject = mate.getChildByName("mcUltOn");
                    return on != null && on.visible && on.alpha > 0.05 ? 1 : 0;
                }
            }
            return -1;
        }

        // ---- the mouse ----

        private function mouse():Point {
            return board.globalToLocal(new Point(stage.mouseX, stage.mouseY));
        }

        // What of the board is at a place on the screen: null off the board (or closed), else {kind, row, slot, enemy, ...}.
        // kind "" is a part with nothing to say, "own" one this class handles itself.
        internal function zone(sx:Number, sy:Number):Object {
            if (board == null || failed || !shown || !open()) {
                return null;
            }
            return find(board.globalToLocal(new Point(sx, sy)));
        }

        internal static function within(x:Number, y:Number, ax:Number, ay:Number, w:Number, h:Number):Boolean {
            return x >= ax && x < ax + w && y >= ay && y < ay + h;
        }

        private function find(p:Point):Object {
            var x:Number = p.x, y:Number = p.y;
            var low:Object = details.find(x, y);
            if (low != null) {
                return low;
            }
            if (!within(x, y, 0, 0, W, height)) {
                return null;
            }
            if (within(x, y, 1680, 14, 32, 32)) {
                return {kind: "close"};
            }
            var up:Object = head.find(x, y);
            if (up != null) {
                return up;
            }
            for each (var o:Object in rows) {
                if (o.used && within(x, y, o.left ? IN : RIGHT_X, o.y, HALF_W, ROW_H)) {
                    return inRow(o, x, y - o.y);
                }
            }
            return {kind: ""};
        }

        private function inRow(o:Object, x:Number, y:Number):Object {
            var p:Object = o.at, z:Object = {kind: "", row: o, clip: o.clip, enemy: own != "" && !o.left, me: o.me, shaper: o.shaper, who: o.who};
            if (within(x, y, p.grip - 3, 0, 15, ROW_H)) {
                z.kind = "own";
                z.grip = true;
                return z;
            }
            if (within(x, y, p.face, 0, 78, ROW_H)) {
                z.kind = !o.back && !o.off && y > 62 && (o.left ? x > p.face + 48 : x < p.face + 30) ? "level" : "name";
                z.level = o.level;
            } else if (Math.pow(x - p.ult - 22, 2) + Math.pow(y - 42, 2) < 484) {
                z.kind = "ult";
                z.left = o.ult.left;
            } else if (within(x, y, p.role - 2, 5, 28, 28)) {
                z.kind = o.role != "" ? "role" : "";
                z.role = o.role;
            } else if (y < 34 && (o.left ? x >= 183 && x < 484 : x >= 1220 && x < 1541)) {
                var f:Object = o.pay.t;
                z.kind = f.visible && x > f.x - (o.left ? 18 : 2) && x < f.x + o.pay.w + (o.left ? 6 : 20) ? "pay" : "name";
                z.pays = pays(o);
            } else {
                for (var k:int = 0; k < 11; k++) {
                    if (within(x, y, slotX(p, k) - 1.5, 36.5, CELL + 3, CELL + 3)) {
                        z.kind = !o.has[k] ? "" : k < 6 ? "item" : k < 8 ? "cons" : "spell";
                        z.slot = k < 6 ? k : k < 8 ? k - 6 : k - 8;
                        z.count = z.kind == "cons" ? o.counts[z.slot] : 0;
                        z.left = k >= 8 ? o.cds[k - 8] : 0;
                        z.empty = !o.has[k];
                        z.cell = k;
                        return z;
                    }
                }
            }
            z.back = o.back;
            z.off = o.off;
            return z;
        }

        private function hover():void {
            var p:Point = mouse(), z:Object = drag != null ? null : find(p), o:Object = drag != null ? drag.row : z != null ? z.row : null;
            if (hot.visible != (o != null)) {
                hot.visible = dots.visible = o != null;
            }
            if (o != null) {
                at(hot, o.left ? IN : RIGHT_X, o.y, 1, 1);
                at(dots, o.at.grip, o.y, 1, 1);
            }
            if (z != null) {
                tip.show(z, p.x, p.y);
            } else {
                tip.hide();
            }
        }

        private function onPress(e:MouseEvent):void {
            try {
                var z:Object = e.hasOwnProperty("buttonIdx") && e["buttonIdx"] != 0 ? null : zone(e.stageX, e.stageY);
                if (z == null || z.kind != "own") {
                    return;
                }
                if (z.grip) {
                    drag = {row: z.row};
                    tip.hide();
                } else if (z.tab) {
                    pinned = !pinned;
                    frameKey = "";
                }
                e.stopImmediatePropagation();
            } catch (err:Error) {
                HudKit.fail("board.press", err);
            }
        }

        private function onRelease(e:MouseEvent):void {
            drag = null;
        }

        // the row under the mouse takes the dragged one's place; only this player sees it
        private function dragOn():void {
            var o:Object = drag.row, list:Array = order[o.side], n:int = 0;
            for each (var r:Object in rows) {
                n += r.side == o.side && r.used ? 1 : 0;
            }
            var to:int = Math.max(0, Math.min(n - 1, Math.floor((mouse().y - ROWS_Y) / ROW_STEP))), from:int = list.indexOf(o.i);
            if (to != from) {
                list.splice(to, 0, list.splice(from, 1)[0]);
                dragged[o.side] = true;
                frameKey = "";
            }
        }
    }
}

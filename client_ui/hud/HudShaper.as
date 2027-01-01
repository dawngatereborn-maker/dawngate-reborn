// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 the OpenDawngateServer contributors.
//
// The HUD rework's bottom bar, left and right sections (the ShaperPanel symbol, HUD_001_Source.gfx). With HudBar's middle they
// make Decade's one slim bar (HudKit's plate):
//  - left: the Shaper's portrait, beside it a column of level, loadout and role, and under both the XP bar with the
//    Shaper's name at its left and the XP at its right, inside the bar;
//  - right: the six items (3 x 2), two spare columns for HudBar's consumables and ward and HudMap's recall, and under
//    them the vim box: the original's gold-rimmed dark block, the flame, the vim in off-white and "+0.90/s", the
//    vim your wells pay you each second, in the same off-white. A click on it opens the shop (the game's own button,
//    laid over it unseen).
// The stat grid (mcStat0-5 and their tooltips) is hidden: it opens left of the bar, in the old client's style, while
// C is held, or stays with Ctrl+C or its lock pin
// (settings "stats": "hold" or "toggle"; "statsClick" 1 also lets a click on the portrait open and close it, should
// the movie not get the keys).
//
// +vim/s is measured here, since this movie can't see the crest's well counter: once a second the vim's change is
// taken when it is between 0 and 4 (the wells pay every second; a kill, a creep or a purchase changes it by more and
// that second is left out), averaged over the last 30 such seconds. Settings "vimRate" 0 hides it.
//
// Settings (HudKit): shaper 0 turns the class off; scale; stats; statsClick; vimRate; debug.
//
// Build: re/scripts/build_picker.py build hudshaper
package {
    import flash.display.Bitmap;
    import flash.display.BitmapData;
    import flash.display.DisplayObject;
    import flash.display.MovieClip;
    import flash.display.Shape;
    import flash.display.Sprite;
    import flash.display.Stage;
    import flash.events.Event;
    import flash.events.KeyboardEvent;
    import flash.events.MouseEvent;
    import flash.external.ExternalInterface;
    import flash.filters.GlowFilter;
    import flash.geom.Matrix;
    import flash.geom.Point;
    import flash.geom.Rectangle;
    import flash.text.TextField;
    import flash.utils.getTimer;

    import opendawngate.Str;
    import opendawngate.HudKit;

    public class HudShaper extends MovieClip {
        private static const SPOTS:Array = [
            // [clips (the first is the anchor), x, y, w, h in plate units, stretch]
            [["mcIcon"], 14, 13, 74, 74, false],
            [["mcLevelShadow"], 91, 13, 23, 23, false], // hidden: the number alone, centred in the box (LEVEL)
            [["mcPerk"], 91, 38, 23, 23, false],
            [["mcRole"], 91, 63, 23, 23, false],
            [["mcXpEmpty", "mcXpFull"], 14, 93, 100, 15, true],
            [["mcItem0"], 490, 13, 34, 35, false], [["mcItem1"], 526, 13, 34, 35, false],
            [["mcItem2"], 562, 13, 34, 35, false], [["mcItem3"], 490, 51, 34, 35, false],
            [["mcItem4"], 526, 51, 34, 35, false], [["mcItem5"], 562, 51, 34, 35, false],
            [["mcShopBtn"], 490, 88, 178, 21, true]
        ];
        private static const VIM:Array = [490, 88, 178, 21];
        private static const LEVEL:Array = [91, 13, 23, 23];
        // the slots' frames (plate units; HudBar's consumables and ward and HudMap's Recall sit in the last four)
        private static const LEFT_SLOTS:Array = [[14, 13, 74, 74], [91, 13, 23, 23], [91, 38, 23, 23], [91, 63, 23, 23]];
        // two rows of 35 from 13 to 86, as the portrait (13 to 87): the blocks' bottoms line up
        private static const RIGHT_SLOTS:Array = [[490, 13, 34, 35], [526, 13, 34, 35], [562, 13, 34, 35],
            [490, 51, 34, 35], [526, 51, 34, 35], [562, 51, 34, 35],
            [604, 13, 32, 35], [638, 13, 32, 35], [604, 51, 32, 35], [638, 51, 32, 35]];
        private static const LEVEL_EDGE_RGB:uint = 0x8A7030; // the mock's level box: a gold edge
        private static const XP:Array = [14, 93, 100, 15];
        // the expanded stats: a panel on the plate's left, as tall as the bar, flush with the bottom (League's place),
        // drawn as the old client's stat area: dark cells on the stone, each the old icon and the game's own value
        // (mcStatN, its colours as the game sets them); the game's own hover areas (mcStatTipN) over each cell, so a
        // hover shows the old client's detail tooltip (Global.OnStatRollover). Cells in plate units, row by row:
        // Attack Damage, Power / Armor, Haste / Magic Resist, Movement Speed.
        private static const STATS:Array = [-200, 0, 200, 120];
        private static const CELL_W:Number = 86, CELL_H:Number = 29, CELL_GAP_X:Number = 4, CELL_GAP_Y:Number = 3;
        private static const CELL_X0:Number = -200 + 11 + 3 + 4, CELL_Y0:Number = 11 + 2 + 4;
        // kind -> [cell column, cell row, icon rect in ShaperPanel_I8]
        private static const KINDS:Object = {
            ad: [0, 0, [829, 41, 20, 22]], power: [1, 0, [808, 41, 16, 22]],
            armor: [0, 1, [783, 41, 22, 22]], haste: [1, 1, [984, 0, 16, 21]],
            mr: [0, 2, [1003, 0, 21, 21]], ms: [1, 2, [958, 0, 25, 23]]
        };
        private static const ATLAS_SHAPER:Array = ["UI/Scaleform/HUD/dg/ShaperPanel_I8.dds", "UI/Scaleform/HUD/ShaperPanel_I8.dds"];
        private static const KEY_C:uint = 67;
        private static const KEY_CTRL:uint = 17, TAP_MS:int = 1500, DOUBLE_MS:int = 350;
        // build 19 (the match host's log, build 18): every player gets 100 vim a minute from 1:00 on plus the team's
        // well income, which is the team flame's number. Shown exactly as that, whole and steady; kills, minions
        // and camps are one-off gains and stay out. Both numbers can be overridden in the HUD config
        // (vimPassive, vimPassiveFrom in seconds) for a balance change on the server.
        private static const VIM_PASSIVE:Number = 100;
        private static const VIM_PASSIVE_FROM:Number = 60;
        // fallback when the flame or the clock can't be read: non-burst steps over the last 20 s
        private static const RATE_SAMPLES:int = 20;
        private static const RATE_MAX_STEP:Number = 10; // ignore kills, minions, sells, and /vim bursts
        private var probeAt:int = 0;
        private var scoreRef:Object = null;
        private var boardRef:Object = null;
        private var cachedPerkVimMin:Number = -1;
        private var loadoutName:String = "";   // the locked loadout's, from the server (hud.loadout); "" not known (yet)
        private var loadoutAsks:int = 0;
        private var cachedItemsSig:String = "";
        private var cachedItemsVimMin:Number = 0;
        private var lastSideCheckAt:int = -100000;
        private var watchedUrl:String = "";   // spectating: the watched player's portrait
        private var watchedSide:String = "";  // and their team on the scoreboard, "" while it can't be told

        private var cfg:Object = null;
        private var frames:int = 0;
        private var hooked:Boolean = false;
        private var off:Boolean = false;
        private var host:Object = null;
        private var groups:Array = [];
        private var flamePx:Number = -1;
        private var stats:Array = []; // {kind, value: mcStatN, tip: group of mcStatTipN, icon: Bitmap}
        private var statCells:Sprite = null;
        private var pinBtn:Sprite = null;
        private var statCellsPublished:Boolean = false;
        private static const STAT_LABELS:Object = {
            ad: "Attack Damage",
            power: "Power",
            armor: "Armor",
            haste: "Haste",
            mr: "Magic Resistance",
            ms: "Movement Speed"
        };
        // Team portraits top / sides (build 16): Amom's Settings row needs his Options source, not public yet, so a
        // small switch of our own beside the stats pin until it can move there. Not in the mock. Saved on the
        // server (hud.prefs.set, DGHudPortraits); the rows are laid out once, so it takes effect next match.
        private var sideBtn:Sprite = null;
        private var sideTip:TextField = null;
        private var sideKey:String = "";
        private var bgL:Sprite = null, bgR:Sprite = null, bgStats:Sprite = null;
        private var bgKey:String = "";
        private var cellsKey:String = "";
        private var shaperAtlas:BitmapData = null;
        private var vimBox:Sprite = null;
        private var flame:Sprite = null;
        private var vimText:TextField = null, rateText:TextField = null;
        private var nameText:TextField = null, xpText:TextField = null;
        private var statsHeld:Boolean = false, cDown:Boolean = false, lastTapAt:int = -100000, keyLogs:int = 0;
        private var ctrlDown:Boolean = false, cDownAt:int = 0, tapUntil:int = 0;
        private var lastVim:Number = NaN, lastSample:int = 0;
        private var steps:Array = [];
        private var info:TextField = null;

        public function HudShaper() {
            super();
            mouseEnabled = false;
            mouseChildren = false;
            if (parent != null) {
                HudKit.cloak(parent);
            }
            HudKit.settings(function (c:Object):void {
                cfg = c;
                off = !HudKit.on(c, "shaper");
            });
            addEventListener(Event.ENTER_FRAME, onFrame);
        }

        // the panel left the stage for good (the match ended): stop and let go of everything (build 11: 2.8 GB after
        // the match)
        private function letGo():void {
            removeEventListener(Event.ENTER_FRAME, onFrame);
            if (keysStage != null) {
                keysStage.removeEventListener(KeyboardEvent.KEY_DOWN, onKey);
                keysStage.removeEventListener(KeyboardEvent.KEY_UP, onKey);
                keysStage.removeEventListener(Event.DEACTIVATE, onDeactivate);
                keysStage = null;
            }
            HudKit.gone(this);
            // the game may put the same panel back (another match): start again then, drawing everything anew
            addEventListener(Event.ADDED_TO_STAGE, onBack);
        }

        private function onBack(e:Event):void {
            removeEventListener(Event.ADDED_TO_STAGE, onBack);
            if (!hooked && parent != null) {
                HudKit.cloak(parent);
            }
            HudKit.showPanels();
            flamePx = -1;
            bgKey = "";
            cellsKey = "";
            keysOn = false;
            scoreRef = null;
            boardRef = null;
            cachedPerkVimMin = -1;
            cachedItemsSig = "";
            cachedItemsVimMin = 0;
            statCellsPublished = false;
            loadoutName = ""; // another match, maybe with another loadout
            loadoutAsks = 0;
            if (hooked) {
                askLoadout();
            }
            addEventListener(Event.ENTER_FRAME, onFrame);
        }

        private function onFrame(e:Event):void {
            frames++;
            if (!hooked && !off && parent != null && !HudKit.standDown(parent, cfg)) {
                HudKit.cloak(parent);
            }
            if (stage != null) {
                if (HudKit.matchBeat(stage, "001", "002")) {
                    return; // build 24: the match is over (menu on the stage, or the other HUD movie stopped)
                }
            }
            if (frames % 15 == 0) {
                HudKit.pulse(parent);
            }
            if (cfg == null && frames < 15) {
                return;
            }
            if (off) {
                HudKit.uncloak(parent);
                removeEventListener(Event.ENTER_FRAME, onFrame);
                return;
            }
            if (stage == null) {
                if (HudKit.away(this)) {
                    letGo();
                }
                return;
            }
            if (hooked) {
                HudKit.here(this, letGo);
            }
            if (HudKit.standDown(parent, cfg)) {
                HudKit.uncloak(parent);
                return; // the game's own layout for spectators
            }
            if (!hooked) {
                if (parent == null || parent["mcIcon"] == null || parent["mcCoins"] == null) {
                    return;
                }
                try {
                    hook();
                    hooked = true;
                    layout();
                    texts();
                    HudKit.here(this, letGo);
                    HudKit.uncloak(parent);
                } catch (err:Error) {
                    HudKit.fail("shaper.hook", err);
                    HudKit.uncloak(parent);
                    removeEventListener(Event.ENTER_FRAME, onFrame);
                }
                return;
            }
            if (loadoutName == "" && loadoutAsks < 20 && frames % 180 == 90) {
                askLoadout(); // the match host may not have told the server yet
            }
            if (!HudKit.due(frames, stage, this)) {
                return;
            }
            try {
                layout();
                texts();
            } catch (err2:Error) {
                HudKit.fail("shaper.layout", err2);
                if (info != null) info.appendText("\n" + err2.message);
            }
        }

        private function hook():void {
            host = parent;
            var mc:MovieClip = host as MovieClip;
            for each (var sp:Array in SPOTS) {
                // the portrait and the items fitted on their icon (the button's bounds take in the old frame: the
                // portrait filled two thirds of its box in a 1.1.8 match)
                var inner:Array = sp[0][0] == "mcIcon" || String(sp[0][0]).indexOf("mcItem") == 0 ? ["mcIcon"] : null;
                var g:Object = HudKit.group(host, sp[0], false, inner);
                if (g != null) {
                    g.spot = sp;
                    groups.push(g);
                }
            }
            for each (var hide:String in ["mcMainBg", "mcCoins", "mcName", "mcXp"]) {
                var d:DisplayObject = host[hide] as DisplayObject;
                if (d != null) {
                    d.visible = false;
                }
            }
            var shop:DisplayObject = host["mcShopBtn"] as DisplayObject;
            if (shop != null) {
                shop.alpha = 0; // still takes the click: the vim box opens the shop
            }
            bgL = new Sprite();
            HudKit.noHit(bgL);
            bgR = new Sprite();
            HudKit.noHit(bgR);
            bgStats = new Sprite();
            HudKit.noHit(bgStats);
            for each (var b:Sprite in [bgStats, bgR, bgL]) {
                b.mouseEnabled = false;
                mc.addChildAt(b, 0);
            }
            hookStats(mc);
            // the vim box, our own: above everything of the movie but the shop button laid over it
            vimBox = new Sprite();
            HudKit.noHit(vimBox);
            vimBox.mouseEnabled = false;
            vimBox.mouseChildren = false;
            var model:TextField = host["mcCoins"] as TextField;
            vimText = HudKit.textLike(model, 14, HudKit.VIM_TEXT_RGB, "left");
            rateText = HudKit.textLike(model, 11, HudKit.VIM_TEXT_RGB, "left");
            rateText.alpha = 0.85;
            for each (var t:TextField in [vimText, rateText]) {
                t.filters = [new GlowFilter(0x000000, 0.9, 3, 3, 3, 1)];
                vimBox.addChild(t);
            }
            flame = new Sprite();
            HudKit.noHit(flame);
            flame.mouseEnabled = false;
            vimBox.addChild(flame);
            var shopIndex:int = shop != null && shop.parent == mc ? mc.getChildIndex(shop) : mc.numChildren;
            mc.addChildAt(vimBox, Math.min(shopIndex, mc.numChildren));

            // the XP bar's two texts, ours (the game's are sized for its wider bar)
            var xpModel:TextField = host["mcXp"] as TextField;
            nameText = HudKit.textLike(host["mcName"] as TextField, 9, 0xFFFFFF, "left");
            xpText = HudKit.textLike(xpModel, 9, 0xFFFFFF, "left"); // put at the bar's right end by its measured width
            for each (var t2:TextField in [nameText, xpText]) {
                t2.filters = [new GlowFilter(0x000000, 1, 2, 2, 4, 1)];
                mc.addChild(t2);
            }
            hookLoadout();
            listenKeys();
            if (HudKit.str(cfg, "statsClick", "0") == "1" && host["mcIcon"] != null) {
                (host["mcIcon"] as DisplayObject).addEventListener(MouseEvent.CLICK, function (e:MouseEvent):void {
                    statsLocked = !statsLocked;
                }, false, 0, false);
            }
            if (HudKit.str(cfg, "debug", "0") == "1") {
                info = HudKit.textLike(model, 11, 0xFFFFFF, "left");
                info.width = 420;
                info.height = 140;
                info.multiline = true;
                info.wordWrap = true;
                info.background = true;
                info.backgroundColor = 0x000000;
                mc.addChild(info);
            }
        }

        private function layout():void {
            for each (var pn:String in ["mcIcon", "mcLevel", "mcLevelShadow", "mcItem0", "mcXpEmpty", "mcShopBtn"]) {
                HudKit.probe("shaper." + pn, host[pn] as DisplayObject);
            }
            var s:Number = HudKit.scale(stage, cfg);
            var pl:Rectangle = HudKit.plate(stage, s);
            var band:Array = [HudKit.BORDER_S * s, HudKit.BORDER_T * s, HudKit.BORDER_S * s, HudKit.BORDER_B * s];
            // build 14: rounded (a sub-pixel jitter of the plate rebuilt the art)
            var key:String = Math.round(pl.x) + "," + Math.round(pl.y) + "," + Math.round(pl.width) + "," + Math.round(pl.height);
            if (key != bgKey) {
                bgKey = key;
                frame(bgL, HudKit.SPLIT_L * s, pl.height, band, true, false);
                frame(bgR, (HudKit.END_X - HudKit.SPLIT_R) * s, pl.height, band, false, false);
                // every slot framed, empty or not (the game shows nothing in an empty one): portrait, level, loadout and
                // role on the left; the six items, 4, 5, the ward and Recall on the right
                for each (var c:Array in LEFT_SLOTS) {
                    HudKit.slot(slotLayer(bgL), (c[0] - 1) * s, (c[1] - 1) * s, (c[2] + 2) * s, (c[3] + 2) * s);
                }
                // the level box's gold edge (mock .lvl)
                var lg:flash.display.Graphics = slotLayer(bgL);
                lg.beginFill(LEVEL_EDGE_RGB);
                lg.drawRect(Math.round((LEVEL[0] - 1) * s), Math.round((LEVEL[1] - 1) * s), Math.round((LEVEL[2] + 2) * s), 1);
                lg.drawRect(Math.round((LEVEL[0] - 1) * s), Math.round((LEVEL[1] + LEVEL[3] + 1) * s) - 1, Math.round((LEVEL[2] + 2) * s), 1);
                lg.drawRect(Math.round((LEVEL[0] - 1) * s), Math.round((LEVEL[1] - 1) * s), 1, Math.round((LEVEL[3] + 2) * s));
                lg.drawRect(Math.round((LEVEL[0] + LEVEL[2] + 1) * s) - 1, Math.round((LEVEL[1] - 1) * s), 1, Math.round((LEVEL[3] + 2) * s));
                lg.endFill();
                for each (var c2:Array in RIGHT_SLOTS) {
                    if (c2[0] >= HudKit.END_X) {
                        continue; // HudBar frames these, under the game's icons
                    }
                    HudKit.slot(slotLayer(bgR), (c2[0] - HudKit.SPLIT_R - 1) * s, (c2[1] - 1) * s, (c2[2] + 2) * s, (c2[3] + 2) * s);
                }
                frame(bgStats, STATS[2] * s, STATS[3] * s, band, true, false);
                drawVimBox(VIM[2] * s, VIM[3] * s, s);
            }
            HudKit.pin(bgL, new Point(pl.x, pl.y));
            HudKit.pin(bgR, new Point(pl.x + HudKit.SPLIT_R * s, pl.y));
            HudKit.pin(vimBox, new Point(pl.x + VIM[0] * s, pl.y + VIM[1] * s));
            for each (var g:Object in groups) {
                var sp:Array = g.spot;
                HudKit.fit(g, HudKit.at(pl, s, sp[1], sp[2], sp[3], sp[4]), sp[5]);
            }
            // the level: the game's number alone, centred in its box (the old shadow plate put it in a corner)
            var lvl:TextField = host["mcLevel"] as TextField;
            if (lvl != null) {
                var shadow:DisplayObject = host["mcLevelShadow"] as DisplayObject;
                if (shadow != null && shadow.visible) {
                    shadow.visible = false;
                }
                HudKit.textAt(lvl, HudKit.at(pl, s, LEVEL[0], LEVEL[1] + 2, LEVEL[2], LEVEL[3] - 2), 13 * s, "center");
            }
            // the game's own vim, XP and name texts are hidden, but the released client's pings still ask where they are
            // (HudInfoPing: Alt or Ctrl click): under ours
            for each (var hid:Array in [["mcCoins", VIM], ["mcXp", XP], ["mcName", SPOTS[0].slice(1)]]) {
                var o:DisplayObject = host[hid[0]] as DisplayObject;
                var at:Array = hid[1];
                HudKit.place(o, HudKit.natural(o), HudKit.at(pl, s, at[0], at[1], at[2], at[3]));
            }
            listenKeys();
            publishStatCells();
            var open:Boolean = HudKit.statsOpen(stage);
            bgStats.visible = open;
            statCells.visible = open;
            // the pin always shows (Decade, build 9: the stats and their lock seemed missing): closed, it sits at the
            // panel's top left corner and opens the stats with a click, so they never depend on key events alone
            pinBtn.visible = true;
            drawPin(s);
            drawSide(s);
            HudKit.pin(sideBtn, new Point(pl.x + 2 * s, pl.y - 33 * s));
            if (pinTip != null && pinTip.visible) {
                HudKit.pin(pinTip, new Point(pl.x + 2 * s, pl.y - 20 * s - pinTip.height)); // build 27: above the plate
            }
            if (sideTip != null && sideTip.visible) {
                HudKit.pin(sideTip, new Point(pl.x + 20 * s, pl.y - 20 * s - sideTip.height));
            }
            if (open) {
                HudKit.pin(bgStats, new Point(pl.x + STATS[0] * s, pl.y + STATS[1] * s));
                HudKit.pin(statCells, new Point(pl.x, pl.y));
                HudKit.pin(pinBtn, new Point(pl.x + (STATS[0] + STATS[2] - 17) * s, pl.y - 3 * s));
            } else {
                HudKit.pin(pinBtn, new Point(pl.x + 2 * s, pl.y - 16 * s));
            }
            for each (var st:Object in stats) {
                var k:Array = KINDS[st.kind];
                var cx:Number = CELL_X0 + k[0] * (CELL_W + CELL_GAP_X), cy:Number = CELL_Y0 + k[1] * (CELL_H + CELL_GAP_Y);
                st.value.visible = open;
                if (st.tip != null) {
                    st.tip.holder.visible = open;
                }
                if (!open) {
                    continue;
                }
                HudKit.textAt(st.value, HudKit.at(pl, s, cx + 30, cy + 5, CELL_W - 34, CELL_H - 8), 15 * s, "left");
                if (st.tip != null) {
                    HudKit.fit(st.tip, HudKit.at(pl, s, cx, cy, CELL_W, CELL_H), true);
                }
            }
            if (open && cellsKey != key) {
                cellsKey = key;
                drawCells(s);
            }
            // pinned, a field's own pixels are screen pixels: textWidth and textHeight are, width and height are not where
            // the game scales the panel (any HUD scale but 100 %, any window under 1080p). Letters held at 8 px outgrow
            // the bar: centred on it.
            var lift:Number = 9 * s < 7.5 ? (XP[3] * s - xpText.textHeight - 4) * 0.5 : 0;
            HudKit.pin(nameText, new Point(pl.x + (XP[0] + 3) * s, pl.y + XP[1] * s + lift));
            HudKit.pin(xpText, new Point(pl.x + (XP[0] + XP[2] - 3) * s - xpText.textWidth - 2, pl.y + XP[1] * s + lift));
            if (info != null && frames % 30 == 0) {
                var lines:Array = ["HudShaper s=" + s.toFixed(3) + " art=" + (bgL.numChildren > 0 ? "pieces" : "flat") +
                    " rate=" + rate().toFixed(2) + " samples=" + steps.length];
                for each (var g2:Object in groups) {
                    lines.push(g2.name + " " + g2.ra);
                }
                info.text = lines.join("\n");
                HudKit.pin(info, new Point(pl.x + HudKit.PLATE_W * s + 8, pl.y - 140 * s));
            }
        }

        // Which mcStatN is which stat, from where the game placed them in the old panel: the topmost is Attack Damage;
        // the rest split into two columns, left Armor then Magic Resist, right Power, Haste, Movement Speed (the old
        // client's order). The game keeps writing each value and its colour.
        private function hookStats(mc:MovieClip):void {
            var found:Array = [];
            for (var i:int = 0; i < 6; i++) {
                var t:TextField = host["mcStat" + i] as TextField;
                if (t != null) {
                    var b:Rectangle = t.getBounds(mc);
                    found.push({i: i, t: t, x: b.x + b.width * 0.5, y: b.y + b.height * 0.5});
                }
            }
            var kinds:Array = [];
            if (found.length == 6) {
                found.sortOn("y", Array.NUMERIC);
                var top:Object = found.shift();
                kinds.push([top, "ad"]);
                found.sortOn("x", Array.NUMERIC);
                var left:Array = found.slice(0, 2), right:Array = found.slice(2);
                left.sortOn("y", Array.NUMERIC);
                right.sortOn("y", Array.NUMERIC);
                kinds.push([left[0], "armor"], [left[1], "mr"], [right[0], "power"], [right[1], "haste"], [right[2], "ms"]);
            }
            // build 14: hovering Armor showed Magic Resist's detail too. Each hover area now goes with the stat it sat
            // on in the game's own layout (nearest centre), not by its number, and each is used once
            var tips:Array = [];
            for (var ti:int = 0; ti < 6; ti++) {
                var tc:DisplayObject = host["mcStatTip" + ti] as DisplayObject;
                if (tc != null && tc.parent != null) {
                    var tb:Rectangle = tc.getBounds(mc);
                    tips.push({n: "mcStatTip" + ti, x: tb.x + tb.width * 0.5, y: tb.y + tb.height * 0.5});
                }
            }
            for each (var kv:Array in kinds) {
                var f:Object = kv[0];
                var best:Object = null, bestD:Number = Number.MAX_VALUE;
                for each (var tp:Object in tips) {
                    var d:Number = (tp.x - f.x) * (tp.x - f.x) + (tp.y - f.y) * (tp.y - f.y);
                    if (tp.used != true && d < bestD) {
                        bestD = d;
                        best = tp;
                    }
                }
                var tip:Object = null;
                if (best != null) {
                    best.used = true;
                    tip = HudKit.group(host, [best.n]);
                    HudKit.log("HUDPROBE stat " + kv[1] + " = mcStat" + f.i + " + " + best.n);
                }
                stats.push({kind: kv[1], value: f.t, tip: tip});
            }
            publishStatCells();
            statCells = new Sprite();
            HudKit.noHit(statCells);
            statCells.mouseEnabled = false;
            statCells.mouseChildren = false;
            mc.addChildAt(statCells, mc.getChildIndex(bgStats) + 1);
            // the lock pin: click to keep the stats open (or Ctrl+C)
            pinBtn = new Sprite();
            pinBtn.buttonMode = true;
            pinBtn.mouseChildren = false;
            pinBtn.addEventListener(MouseEvent.CLICK, function (e:MouseEvent):void {
                statsLocked = !statsLocked;
                cellsKey = "";
                HudKit.log("HUDPROBE stats lock " + (statsLocked ? "on" : "off") + " (pin)");
                showPinTip(true);
            }, false, 0, false);
            // build 22 (Decade did not know the lock key): its keys on the pin's tip
            pinBtn.addEventListener(MouseEvent.ROLL_OVER, function (e:MouseEvent):void {
                showPinTip(true);
            }, false, 0, false);
            pinBtn.addEventListener(MouseEvent.ROLL_OUT, function (e:MouseEvent):void {
                showPinTip(false);
            }, false, 0, false);
            mc.addChild(pinBtn);
            sideBtn = new Sprite();
            sideBtn.buttonMode = true;
            sideBtn.mouseChildren = false;
            sideBtn.addEventListener(MouseEvent.CLICK, function (e:MouseEvent):void {
                // build 20: the state lives on the shared clip (HudTeam is in the other movie, its statics apart);
                // the server's answer at match start is written there too, so the first click always flips it
                var bus:Object = HudKit.shared(stage);
                var cur:String = bus != null && bus.portraits != "" ? String(bus.portraits) : HudKit.portraitsPref;
                var now:String = cur == "sides" ? "sides" : "top";
                var next:String = now == "sides" ? "top" : "sides";
                HudKit.portraitsPref = next;
                if (bus != null) {
                    bus.portraits = next;
                    bus.portraitsSeq = int(bus.portraitsSeq) + 1;
                }
                HudKit.portraitsByClick = true;
                HudKit.log("HUDPROBE portraits " + next + " (click)");
                if (HudKit.portraitsChanged != null) {
                    HudKit.portraitsChanged(); // both rows lay out in this frame
                }
                HudKit.call("hud.prefs.set", {portraits: next});
                sideKey = "";
                showSideTip(true);
            }, false, 0, false);
            sideBtn.addEventListener(MouseEvent.ROLL_OVER, function (e:MouseEvent):void {
                showSideTip(true);
            }, false, 0, false);
            sideBtn.addEventListener(MouseEvent.ROLL_OUT, function (e:MouseEvent):void {
                showSideTip(false);
            }, false, 0, false);
            mc.addChild(sideBtn);
            HudKit.atlas(ATLAS_SHAPER, function (bd:*):void {
                shaperAtlas = bd as BitmapData;
                cellsKey = "";
            });
        }

        private function publishStatCells():void {
            if (statCellsPublished || stage == null || stats.length == 0) {
                return;
            }
            var bus:Object = HudKit.shared(stage);
            if (bus == null) {
                return;
            }
            var out:Array = [];
            for each (var st:Object in stats) {
                var lbl:String = STAT_LABELS[st.kind] != null ? String(STAT_LABELS[st.kind]) : String(st.kind);
                out.push({
                    kind: st.kind,
                    label: lbl,
                    valueObj: st.value,
                    tipObj: st.tip != null ? st.tip.holder : null
                });
            }
            bus["statCells"] = out;
            statCellsPublished = true;
        }

        // The cells (screen pixels, from the plate's top left): dark plates with a thin edge, the old icon at the left.
        // the stats button (always shown): a bordered square, gold when the stats are locked open
        private var pinKey:String = "";

        private function drawPin(s:Number):void {
            var key:String = statsLocked + "|" + s;
            if (key == pinKey) {
                return;
            }
            pinKey = key;
            var pg:flash.display.Graphics = pinBtn.graphics;
            pg.clear();
            pinBtn.scaleX = pinBtn.scaleY = 1;
            var ps:Number = 14 * s;
            pg.beginFill(statsLocked ? HudKit.VIM_RIM_RGB : 0x5D6B67);
            pg.drawRect(0, 0, ps, ps);
            pg.beginFill(statsLocked ? HudKit.VIM_RIM_RGB : 0x0B0D0E);
            pg.drawRect(1, 1, ps - 2, ps - 2);
            pg.beginFill(statsLocked ? 0x0B0D0E : 0xD8C48A);
            pg.drawCircle(ps * 0.5, ps * 0.5, ps * 0.18);
            pg.endFill();
        }

        private var pinTip:TextField = null;

        private function showPinTip(on:Boolean):void {
            if (pinTip == null) {
                if (!on || vimText == null || pinBtn == null || pinBtn.parent == null) {
                    return;
                }
                pinTip = HudKit.textLike(vimText, 11, 0xE8DDBE, "left");
                pinTip.background = true;
                pinTip.backgroundColor = 0x0B0D0E;
                pinBtn.parent.addChild(pinTip);
            }
            pinTip.text = (statsLocked ? "Stats locked open. Click or double-tap Ctrl to unlock." :
                "Hold or tap Ctrl for stats. Click or double-tap Ctrl to lock open.");
            pinTip.width = pinTip.textWidth + 8;
            pinTip.height = Math.min(30, Math.max(14, pinTip.textHeight + 4));
            pinTip.visible = on;
        }

        private function showSideTip(on:Boolean):void {
            if (sideTip == null) {
                if (vimText == null || sideBtn == null || sideBtn.parent == null) {
                    return;
                }
                sideTip = HudKit.textLike(vimText, 11, 0xE8DDBE, "left");
                sideTip.background = true;
                sideTip.backgroundColor = 0x0B0D0E;
                sideBtn.parent.addChild(sideTip);
            }
            var now:String = HudKit.portraitsPref == "sides" ? "sides" : "top";
            sideTip.text = "Team portraits: " + (now == "sides" ? "screen sides" : "top") + ". Click for " +
                    (now == "sides" ? "top" : "screen sides") + ".";
            sideTip.width = sideTip.textWidth + 8;
            // build 27 (Decade: a big black box over the portrait on hover): its height was never set, so the field kept
            // the default 100 px and its background covered the bar
            sideTip.height = Math.min(30, Math.max(14, sideTip.textHeight + 4));
            sideTip.visible = on;
        }

        // two short bars: across for top, upright for sides
        private function drawSide(s:Number):void {
            var key:String = Math.round(s * 100) + HudKit.portraitsPref;
            if (key == sideKey) {
                return;
            }
            sideKey = key;
            var g:flash.display.Graphics = sideBtn.graphics;
            g.clear();
            sideBtn.scaleX = sideBtn.scaleY = 1;
            var ps:Number = 14 * s;
            g.beginFill(0x5D6B67);
            g.drawRect(0, 0, ps, ps);
            g.beginFill(0x0B0D0E);
            g.drawRect(1, 1, ps - 2, ps - 2);
            g.beginFill(0xD8C48A);
            var u:Number = ps / 14;
            if (HudKit.portraitsPref == "sides") {
                g.drawRect(3 * u, 3 * u, 2 * u, 8 * u);
                g.drawRect(9 * u, 3 * u, 2 * u, 8 * u);
            } else {
                g.drawRect(3 * u, 3 * u, 8 * u, 2 * u);
                g.drawRect(3 * u, 7 * u, 8 * u, 1 * u);
            }
            g.endFill();
        }

        private function drawCells(s:Number):void {
            var g:flash.display.Graphics = statCells.graphics;
            g.clear();
            statCells.scaleX = statCells.scaleY = 1;
            for each (var st:Object in stats) {
                var k:Array = KINDS[st.kind];
                var x:Number = (CELL_X0 + k[0] * (CELL_W + CELL_GAP_X)) * s, y:Number = (CELL_Y0 + k[1] * (CELL_H + CELL_GAP_Y)) * s;
                var w:Number = CELL_W * s, h:Number = CELL_H * s;
                g.beginFill(0x000000);
                g.drawRect(x, y, w, h);
                g.beginFill(0x2C3634);
                g.drawRect(x + 1, y + 1, w - 2, h - 2);
                var m:Matrix = new Matrix();
                m.createGradientBox(w - 4, h - 4, Math.PI / 2, x + 2, y + 2);
                g.beginGradientFill("linear", [0x141819, 0x0B0D0E], [1, 1], [0, 255], m);
                g.drawRect(x + 2, y + 2, w - 4, h - 4);
                g.endFill();
                if (shaperAtlas != null) {
                    var r:Array = k[2];
                    var ih:Number = 20 * s, sc:Number = ih / r[3];
                    var iw:Number = r[2] * sc;
                    var ix:Number = x + 6 * s + (18 * s - iw) * 0.5, iy:Number = y + (h - ih) * 0.5;
                    var im:Matrix = new Matrix(sc, 0, 0, sc, ix - r[0] * sc, iy - r[1] * sc);
                    g.beginBitmapFill(shaperAtlas, im, false, true);
                    g.drawRect(ix, iy, iw, ih);
                    g.endFill();
                }
            }
        }

        // The flat frame, the stone over it as soon as its texture shows (HudKit.nineArt), and the slots' layer over
        // both (sp's last child, made here once).
        private function frame(sp:Sprite, w:Number, h:Number, band:Array, capL:Boolean, capR:Boolean):void {
            sp.graphics.clear();
            sp.scaleX = sp.scaleY = 1;
            HudKit.flat(sp.graphics, w, h, band, capL, capR);
            if (sp.numChildren < 2) {
                var art:Sprite = new Sprite();
                HudKit.noHit(art);
                art.mouseEnabled = false;
                sp.addChild(art);
                var slots:Sprite = new Sprite();
                HudKit.noHit(slots);
                slots.mouseEnabled = false;
                sp.addChild(slots);
            }
            HudKit.nineArt(sp.getChildAt(0) as Sprite, HudKit.ATLAS_MINIMAP, HudKit.MM_BODY, w, h, HudKit.BODY_SLICE, band,
                capL, capR);
            (sp.getChildAt(1) as Sprite).graphics.clear();
        }

        private static function slotLayer(sp:Sprite):flash.display.Graphics {
            return (sp.getChildAt(1) as Sprite).graphics;
        }

        // The original's vim block: black outline, bright gold rim, dark gradient inside.
        private function drawVimBox(w:Number, h:Number, s:Number):void {
            var g:flash.display.Graphics = vimBox.graphics;
            g.clear();
            g.beginFill(0x000000);
            g.drawRect(-1, -1, w + 2, h + 2);
            g.endFill();
            g.beginFill(HudKit.VIM_RIM_RGB);
            g.drawRect(0, 0, w, h);
            g.endFill();
            var m:Matrix = new Matrix();
            m.createGradientBox(w - 2, h - 2, Math.PI / 2, 1, 1);
            g.beginGradientFill("linear", [HudKit.VIM_TOP_RGB, HudKit.VIM_BOTTOM_RGB], [1, 1], [0, 255], m);
            g.drawRect(1, 1, w - 2, h - 2);
            g.endFill();
            vimBox.scaleX = vimBox.scaleY = 1;
            var fs:Number = 14 * s, rs:Number = 11 * s;
            for each (var pair:Array in [[vimText, fs], [rateText, rs]]) {
                var t:TextField = pair[0];
                var f:flash.text.TextFormat = t.defaultTextFormat;
                f.size = Math.round(pair[1]);
                t.defaultTextFormat = f;
                t.setTextFormat(f);
            }
            // the flame: the shop atlas' crop, or the same pixels in the HUD art atlas, whichever shows
            var fpx:Number = Math.round(14 * s);
            if (flamePx != fpx || flame.numChildren == 0) {
                flamePx = fpx;
                HudKit.dropArt(flame);
                flame.addChild(HudKit.piece(HudKit.ATLAS_SHOP_OWN, HudKit.VIM_FLAME, fpx, fpx));
                flame.addChild(HudKit.piece(HudKit.ATLAS_SHOP_ART, HudKit.VIM_FLAME_ART, fpx, fpx));
            }
            centreVim(w, h);
        }

        // flame, vim and +rate as one line centred in the box
        // Fixed places (Decade, build 9: the number flickered out of its box while it counted up). Nothing here
        // reads a width that changes: the flame is fpx square (a masked Loader's width is the whole atlas), the
        // number's field is wide enough for "99,999" and grows to the right from a fixed start, the rate after a
        // fixed column. The line is centred for that widest number, once per size.
        private function centreVim(w:Number, h:Number):void {
            var s:Number = h / VIM[3];
            var fpx:Number = Math.round(14 * s);
            var chars:int = vimText.text != null ? vimText.text.length : 0;
            var slotsN:int = chars > 6 ? Math.min(9, chars) : 6; // expand smoothly for 1,000,000 without jittering under 100k
            var numW:Number = Math.round(14 * s * 0.60 * slotsN) + 6;
            // 2026-12-25 (test copy, 2560x1440: "1000000" lost its last digit beside "+127/min"): never narrower
            // than the number really is
            if (vimText.textWidth > 1) {
                numW = Math.max(numW, Math.ceil(vimText.textWidth) + 6);
            }
            var rateW:Number = Math.round(11 * s * 0.58 * 9) + 4; // "+999/min"
            var gap:Number = Math.round(4 * s);
            var total:Number = fpx + gap + numW + (rateText.visible ? gap + rateW : 0);
            if (total > w - 4 && rateText.visible) {
                var overflow:Number = total - (w - 4);
                rateW = Math.max(Math.round(11 * s * 4), rateW - Math.ceil(overflow * 0.45));
                numW = Math.max(Math.round(14 * s * 3), numW - Math.ceil(overflow * 0.55));
                if (vimText.textWidth > 1 && numW < vimText.textWidth + 6) { // the rate gives way, not the number
                    rateW = Math.max(Math.round(11 * s * 4), rateW - Math.ceil(vimText.textWidth + 6 - numW));
                    numW = Math.ceil(vimText.textWidth) + 6;
                }
                total = fpx + gap + numW + gap + rateW;
            }
            var x:Number = Math.max(2, Math.round((w - total) * 0.5));
            flame.x = x;
            flame.y = Math.round((h - fpx) * 0.5);
            vimText.autoSize = "none";
            rateText.autoSize = "none";
            vimText.width = numW;
            rateText.width = rateW;
            vimText.height = Math.round(14 * s * 1.45);
            rateText.height = Math.round(11 * s * 1.45);
            vimText.x = x + fpx + gap - 2;
            vimText.y = Math.round((h - vimText.height) * 0.5);
            rateText.x = vimText.x + numW + gap - 2;
            rateText.y = Math.round((h - rateText.height) * 0.5) + 1;
        }

        // Spectating: this panel shows the player being watched. With another one picked, nothing counted for the last
        // one stays (their vim steps, Spiritstones and items)
        private function watchPlayer():void {
            var icon:Object = host["mcIcon"];
            var url:String = HudKit.iconUrl(icon != null ? icon["mcIcon"] : null);
            if (url != watchedUrl) {
                watchedUrl = url;
                watchedSide = "";
                lastSideCheckAt = -100000;
                cachedPerkVimMin = -1;
                cachedItemsSig = "";
                cachedItemsVimMin = 0;
                steps = [];
                lastVim = NaN;
            }
            var now:int = getTimer();
            if (now - lastSideCheckAt < 2000) {
                return;
            }
            lastSideCheckAt = now;
            watchedSide = sideOf(url);
        }

        // the scoreboard side with this portrait, "" when neither or both have it (the same Shaper on both teams)
        private function sideOf(url:String):String {
            if (url == "") {
                return "";
            }
            if (boardRef == null || (boardRef is DisplayObject && DisplayObject(boardRef).stage == null)) {
                boardRef = HudKit.findByChildren(stage, ["mcBlue0", "mcRed0"], 8);
            }
            var found:String = "";
            for each (var side:String in ["mcBlue", "mcRed"]) {
                for (var i:int = 0; boardRef != null && i < 5; i++) {
                    var row:Object = boardRef[side + i];
                    var player:Object = row != null ? row["mcPlayer"] : null;
                    if (player != null && HudKit.iconUrl(player["mcIcon"]).toLowerCase() == url.toLowerCase()) {
                        if (found != "" && found != side) {
                            return "";
                        }
                        found = side;
                    }
                }
            }
            return found;
        }

        private function texts():void {
            var spec:Boolean = HudKit.spectating(parent);
            if (spec) {
                watchPlayer();
            }
            var hud:Object = HudKit.shared(stage);
            if (hud != null) { // for the item shop's guides: whose they are ("-": nobody is watched)
                var cls:String = spec && parent.visible ? HudKit.classOf(watchedUrl) : "";
                hud["watched"] = spec && cls == "" ? "-" : cls;
            }
            var coins:TextField = host["mcCoins"] as TextField;
            var changed:Boolean = false;
            if (coins != null && vimText.text != coins.text) {
                vimText.text = coins.text;
                changed = true;
            }
            var now:int = getTimer();
            if (coins != null && now - lastSample >= 1000) {
                lastSample = now;
                var v:Number = Number(Str.keep(coins.text, Str.DIGITS));
                if (!isNaN(lastVim) && !isNaN(v)) {
                    var d:Number = v - lastVim;
                    if (d >= 0 && d <= RATE_MAX_STEP) {
                        steps.push(d);
                        if (steps.length > RATE_SAMPLES) {
                            steps.shift();
                        }
                    }
                }
                lastVim = v;
                // build 17 (Decade): whole numbers, not decimals: vim per minute, the team flame's unit
                var perMin:Number = hostRate();
                if (isNaN(perMin)) {
                    perMin = rate() * 60;
                }
                var want:String = "+" + Math.round(perMin) + "/min";
                if (rateText.text != want) {
                    rateText.text = want;
                    changed = true;
                }
                if (now - probeAt >= 30000) {
                    probeAt = now;
                    HudKit.log("HUDPROBE vim total=" + v + " shown=" + Math.round(perMin) + " flame=" + ownFlame()
                        + " clock=" + matchClockSec() + " side=" + sharedSide() + " bonus=" + (perkVimMin() + itemVimMin()));
                }
            }
            rateText.visible = HudKit.str(cfg, "vimRate", "1") != "0";
            if (changed) {
                centreVim(VIM[2] * HudKit.scale(stage, cfg), VIM[3] * HudKit.scale(stage, cfg));
            }
            var name:TextField = host["mcName"] as TextField;
            var xp:TextField = host["mcXp"] as TextField;
            HudKit.setText(xpText, xp != null ? xp.text : "");
            var s:Number = HudKit.scale(stage, cfg);
            var size:Number = Math.max(8, Math.round(9 * s));
            for each (var t:TextField in [nameText, xpText]) {
                var f:flash.text.TextFormat = t.defaultTextFormat;
                if (Number(f.size) != size) {
                    f.size = size;
                    t.defaultTextFormat = f;
                    t.setTextFormat(f);
                }
            }
            box(nameText, XP[2] * 0.6 * s);
            box(xpText, xpText.textWidth + 5);
            fitName(name != null ? name.text : "", (XP[2] - 9) * s - xpText.textWidth, size);
        }

        // A field's size in its own pixels. Set at scale 1, because the real client takes a new width without the field's
        // scale but reads it with (the emulator scales both): a field pinned in a scaled panel came out cut above 100 %.
        private function box(t:TextField, w:Number):void {
            var sx:Number = t.scaleX, sy:Number = t.scaleY;
            t.scaleX = t.scaleY = 1;
            t.width = w;
            t.height = t.textHeight + 4;
            t.scaleX = sx;
            t.scaleY = sy;
        }

        private var fitRaw:String = null, fitFor:Number = 0, fitSize:Number = 0, fitted:String = "";

        // On a small screen the letters stop shrinking at 8 px but the bar doesn't: a long name is cut before the XP.
        private function fitName(raw:String, w:Number, size:Number):void {
            w = Math.round(w / 2) * 2;
            if (raw != fitRaw || w != fitFor || size != fitSize) {
                fitRaw = raw;
                fitFor = w;
                fitSize = size;
                HudKit.setText(nameText, raw);
                var n:int = raw.length;
                while (n > 1 && nameText.textWidth > w) {
                    n--;
                    nameText.text = raw.substr(0, n) + "...";
                }
                fitted = nameText.textWidth > w ? "" : nameText.text; // no room beside a long XP number
            }
            HudKit.setText(nameText, fitted);
        }

        private function sharedSide():String {
            if (HudKit.spectating(parent)) {
                return watchedSide; // never the side of a match played before
            }
            var bus:Object = HudKit.shared(stage);
            var sd:String = bus != null && bus.ownSide != "" ? String(bus.ownSide) : "";
            if (sd != "") {
                return sd;
            }
            var now:int = getTimer();
            if (stage != null && now - lastSideCheckAt >= 2000) {
                lastSideCheckAt = now;
                if (boardRef == null || (boardRef is DisplayObject && DisplayObject(boardRef).stage == null)) {
                    boardRef = HudKit.findByChildren(stage, ["mcBlue0", "mcRed0"], 8);
                }
                var me:String = HudKit.localName().toLowerCase();
                if (me != "" && boardRef != null) {
                    for (var i:int = 0; i < 5; i++) {
                        for each (var side:String in ["mcBlue", "mcRed"]) {
                            var row:Object = boardRef[side + i];
                            var nm:TextField = row != null ? row["mcName"] as TextField : null;
                            if (nm != null && nm.text != "" && nm.text.toLowerCase() == me) {
                                HudKit.ownSide = side;
                                if (bus != null) {
                                    bus.ownSide = side;
                                }
                                return side;
                            }
                        }
                    }
                }
            }
            return HudKit.ownSide != "" ? HudKit.ownSide : "mcBlue";
        }

        private function ensureScoreRef():void {
            if (scoreRef != null && (scoreRef is DisplayObject) && DisplayObject(scoreRef).stage != null) {
                return;
            }
            if (stage != null) {
                scoreRef = HudKit.findByChildren(stage, ["mcBluePotential", "mcRedPotential"], 8);
            }
        }

        // the own team's flame number (Spirit Wells vim/min), NaN if it can't be read
        private function ownFlame():Number {
            var sd:String = sharedSide();
            if (sd == "") {
                return NaN; // hostRate() gives way to the measured rate
            }
            var bus:Object = HudKit.shared(stage);
            if (bus != null) {
                var bv:Number = Number(sd == "mcRed" ? bus["flameRed"] : bus["flameBlue"]);
                if (!isNaN(bv) && bv >= 0 && bv < 9000) {
                    return bv;
                }
            }
            var f:TextField = HudKit.flameFields[sd] as TextField;
            if (f != null && f.text != "") {
                var k1:String = Str.keep(f.text, Str.DIGITS + ".");
                var n1:Number = k1 != "" ? Number(k1) : NaN;
                if (!isNaN(n1) && n1 >= 0 && n1 < 9000) {
                    return n1;
                }
            }
            ensureScoreRef();
            if (scoreRef != null) {
                var sf:TextField = scoreRef[sd == "mcRed" ? "mcRedPotential" : "mcBluePotential"] as TextField;
                if (sf != null && sf.text != "") {
                    var k2:String = Str.keep(sf.text, Str.DIGITS + ".");
                    var n2:Number = k2 != "" ? Number(k2) : NaN;
                    if (!isNaN(n2) && n2 >= 0 && n2 < 9000) {
                        return n2;
                    }
                }
            }
            return NaN;
        }

        private function matchClockSec():Number {
            var bus:Object = HudKit.shared(stage);
            if (bus != null) {
                var cs:Number = Number(bus["clockSec"]);
                if (!isNaN(cs)) {
                    return cs;
                }
            }
            if (HudKit.clockText != null && HudKit.clockText.text != "") {
                var s1:Number = HudKit.seconds(HudKit.clockText.text);
                if (!isNaN(s1)) {
                    return s1;
                }
            }
            ensureScoreRef();
            if (scoreRef != null && scoreRef["mcRightSide"] != null && scoreRef["mcRightSide"]["mcTime"] != null) {
                return HudKit.seconds(String(scoreRef["mcRightSide"]["mcTime"].text));
            }
            return NaN;
        }

        // Extract Vim/min bonus from tooltip lines (e.g. "+1.5 Vim per 5 Seconds" -> 1.5 * 12 = 18/min)
        private static function parseVimPerMinLines(lines:Array):Number {
            if (lines == null) {
                return 0;
            }
            var total:Number = 0;
            for (var i:int = 0; i < lines.length; i++) {
                var raw:String = lines[i] != null ? Str.plain(String(lines[i])) : "";
                var lo:String = raw.toLowerCase();
                if (lo.indexOf("vim") < 0) {
                    continue;
                }
                var mult:Number = 0;
                if (lo.indexOf("per 5") >= 0 || lo.indexOf("/5") >= 0 || lo.indexOf("every 5") >= 0) {
                    mult = 12;
                } else if (lo.indexOf("per min") >= 0 || lo.indexOf("/min") >= 0) {
                    mult = 1;
                } else if (lo.indexOf("per sec") >= 0 || lo.indexOf("/sec") >= 0) {
                    mult = 60;
                }
                if (mult <= 0) {
                    continue;
                }
                var stripped:String = lo.split("per 5").join(" ").split("/5").join(" ").split("every 5").join(" ");
                var numStr:String = "";
                var seenDot:Boolean = false;
                for (var c:int = 0; c < stripped.length; c++) {
                    var ch:String = stripped.charAt(c);
                    var code:int = stripped.charCodeAt(c);
                    if (code >= 48 && code <= 57) {
                        numStr += ch;
                    } else if (ch == "." && !seenDot && numStr.length > 0) {
                        seenDot = true;
                        numStr += ch;
                    } else if (numStr.length > 0) {
                        break;
                    }
                }
                var v:Number = Number(numStr);
                if (!isNaN(v) && v > 0 && v < 1000) {
                    total += v * mult;
                }
            }
            return total;
        }

        // ---- the loadout's name ----
        // The loadout icon's hover is one text, which the game builds from the stats (CooldownIconButton.mRollOverId). The
        // name goes on a line above it just before the game opens the box, so the box is laid out once, with the name in it.
        private static const NAME_OPEN:String = "<font color=\"#F5D98E\">", NAME_END:String = "</font><br/>";

        private function hookLoadout():void {
            var pk:DisplayObject = host["mcPerk"] as DisplayObject;
            if (pk == null) {
                return;
            }
            pk.addEventListener(MouseEvent.ROLL_OVER, nameLoadout, false, 100, false); // before the game's own (0)
            HudKit.listen("loadout", askLoadout, {"hud.loadout": function (d:Object):void {
                loadoutName = d != null && d.name is String ? Str.trim(Str.line(String(d.name))) : "";
            }});
        }

        private function askLoadout():void {
            loadoutAsks++;
            HudKit.call("hud.loadout", {});
        }

        private function nameLoadout(e:MouseEvent):void {
            try {
                var pk:Object = host["mcPerk"];
                if (loadoutName == "" || !(pk["mRollOverId"] is String)) {
                    return;
                }
                var t:String = String(pk["mRollOverId"]);
                if (t != "" && t.indexOf(NAME_OPEN) != 0) {
                    pk["mRollOverId"] = NAME_OPEN + Str.swap(Str.swap(loadoutName, "&", "&amp;"), "<", "&lt;") + NAME_END + t;
                }
            } catch (err:Error) {
            }
        }

        // the hover's text without the name we put above it
        private static function unnamed(t:String):String {
            return t.indexOf(NAME_OPEN) == 0 ? t.substr(t.indexOf(NAME_END) + NAME_END.length) : t;
        }

        // Spiritstone loadout VimPer5 (attribute 69, paid by wells.cpp PayVim as VimPer5 * 12 per minute)
        private function perkVimMin():Number {
            if (cachedPerkVimMin >= 0) {
                return cachedPerkVimMin;
            }
            try {
                var pk:Object = host != null ? host["mcPerk"] : null;
                var td:Object = pk != null && pk["Tooltip"] != null ? pk["Tooltip"]["data"] : null;
                if (td != null) {
                    var sum:Number = 0;
                    if (td["leftLines"] is Array) sum += parseVimPerMinLines((td["leftLines"] as Array).map(function (v:*, i:int, a:Array):String {
                        return v != null ? unnamed(String(v)) : "";
                    }));
                    if (td["rightLines"] is Array) sum += parseVimPerMinLines(td["rightLines"] as Array);
                    cachedPerkVimMin = sum;
                    return sum;
                }
            } catch (err:Error) {
            }
            return 0;
        }

        // Held items' passive VimPer5 / Vim-per-min stats (rescanned whenever inventory items change)
        private function itemVimMin():Number {
            if (host == null) {
                return 0;
            }
            var sig:String = "";
            var ids:Array = [];
            for (var i:int = 0; i < 6; i++) {
                try {
                    var slot:Object = host["mcItem" + i];
                    var id:String = slot != null && slot["mRollOverId"] is String ? String(slot["mRollOverId"]) : "";
                    sig += "|" + id;
                    if (id != "") {
                        ids.push(id);
                    }
                } catch (err:Error) {
                }
            }
            if (sig == cachedItemsSig) {
                return cachedItemsVimMin;
            }
            cachedItemsSig = sig;
            var sum:Number = 0;
            for each (var aid:String in ids) {
                try {
                    var stats:Array = ExternalInterface.call("Global.GetItemStats", aid) as Array;
                    if (stats != null) {
                        sum += parseVimPerMinLines(stats);
                    }
                } catch (err2:Error) {
                }
            }
            cachedItemsVimMin = sum;
            return sum;
        }

        // vim per minute as the host pays it: own-team Spirit Wells + base passive (from 1:00) + Spiritstones/items VimPer5
        private function hostRate():Number {
            var fl:Number = ownFlame();
            var t:Number = matchClockSec();
            if (isNaN(fl) || isNaN(t)) {
                return NaN;
            }
            var from:Number = Number(HudKit.str(cfg, "vimPassiveFrom", String(VIM_PASSIVE_FROM)));
            var per:Number = Number(HudKit.str(cfg, "vimPassive", String(VIM_PASSIVE)));
            return fl + (t >= from ? per : 0) + perkVimMin() + itemVimMin();
        }

        private function rate():Number {
            if (steps.length == 0) {
                return 0;
            }
            // build 16 (Decade: "fluctuating without well workers or anything killed"): the host pays whole points,
            // so 30 one-second steps jumped by a point at a time. Now 90 s of steps; one-off rewards (over
            // RATE_MAX_STEP in a second) are left out; the text is refreshed only every RATE_SHOW_MS
            var sum:Number = 0;
            for each (var d:Number in steps) {
                sum += d;
            }
            return sum / steps.length;
        }

        // C and Ctrl+C come through the stage; at hook time the panel may not be on it yet, so this is tried again
        // from layout() until it is. Whether the HUD movie gets the keys at all is logged at the first one.
        private var keysOn:Boolean = false, keySeen:Boolean = false;

        private var keysStage:Stage = null;

        private function listenKeys():void {
            if (keysOn || stage == null) {
                return;
            }
            keysOn = true;
            keysStage = stage;
            stage.addEventListener(KeyboardEvent.KEY_DOWN, onKey, false, 0, false);
            stage.addEventListener(KeyboardEvent.KEY_UP, onKey, false, 0, false);
            stage.addEventListener(Event.DEACTIVATE, onDeactivate, false, 0, false);
            HudKit.log("HUDPROBE stats keys hooked");
        }

        private function onKey(e:KeyboardEvent):void {
            if (!keySeen) {
                keySeen = true;
                HudKit.log("HUDPROBE stats first key " + e.keyCode);
            }
            var was:Boolean = statsLocked;
            // build 23: the stats keys on the shared clip (both movies feed it, whichever gets C)
            HudKit.statsKey(stage, e, "shaper", HudKit.str(cfg, "stats", "hold") == "toggle");
            if (statsLocked != was) {
                cellsKey = "";
            }
        }

        // build 22: a lost key-up (window loses focus) never leaves the stats open
        // build 22: ONE lock for both movies (HUD_001 and HUD_002 share no statics), on the stage clip; HudShaper
        // alone changes it (pin, Ctrl+C, double-tap C), HudBar only reads it
        private function get statsLocked():Boolean {
            return HudKit.statsLocked(stage);
        }

        private function set statsLocked(v:Boolean):void {
            HudKit.statsLock(stage, v, "pin");
        }

        private function onDeactivate(e:Event):void {
            HudKit.statsReset(stage);
        }
    }
}

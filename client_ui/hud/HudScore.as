// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 the OpenDawngateServer contributors.
//
// The HUD rework's top centre (the TeamScorePanel symbol, HUD_001_Source.gfx): the Spirit Wells crest as the game draws it, plus
//  - the match clock inside the wells diamond (the game's own mcRightSide.mcTime, moved there; the top right strip
//    keeps kills, deaths, assists and creeps); the four well markers drawn smaller around their own centres (the mock's
//    rings: the released art's lock circles are 38 crest units, which left the clock no room), so the clock fits
//    between them;
//  - ping and FPS as one line ("48ms 144fps") inside the box at the strip's right end, where the mock has them (the
//    game's own fields hang under the strip; they are hidden and read once a second);
//  - each team's workers in a grey plate under its flame counter: the flame is the team's well income in vim per
//    minute (1.5 per worker, wells.h), so workers = flame / 1.5, no new data needed;
//  - the next objective on a small plate under the diamond's tip, in its last minute only: "WELLS 0:42" before the
//    wells unlock at 15:00 (wells.h: locked for the first 900 s). A well locked again for 240 s after a capture
//    shows the same way ("WELL 0:42") once the server pushes hud.wells {wells: [{team: "blue"|"red", unlock}]}
//    (unlock = seconds until that well opens, 0 open). The central server doesn't simulate the match, so the match
//    host's dgsim reads the wells and forwards them (Amom, 2026-12-21; phase 2). Nothing comes: only the 15:00 timer.
//    The team totals never need it: the flame is already workers * 1.5.
//
// Places are in the crest's own units (the ScorePanel root: 584 wide, the game centres it and scales it); the mock's
// crest is the same art at the same size.
//
// Settings (HudKit): score 0 turns the class off; workers 0; clockInCrest 0; objective 0 (also no channel);
// pingInStrip 0 (the game's own ping and FPS fields as they were); debug.
//
// Build: re/scripts/build_picker.py build hudscore
package {
    import flash.display.DisplayObject;
    import flash.display.Shape;
    import flash.display.DisplayObjectContainer;
    import flash.display.MovieClip;
    import flash.display.Sprite;
    import flash.events.Event;
    import flash.filters.GlowFilter;
    import flash.geom.Point;
    import flash.geom.Rectangle;
    import flash.text.TextField;
    import flash.utils.getTimer;

    import opendawngate.Str;
    import opendawngate.HudKit;

    public class HudScore extends MovieClip {
        private static const VIM_PER_WORKER:Number = 1.5; // gms/core/wells/wells.h
        private static const MAX_REAL_FLAME:Number = 9000; // movie placeholder is "9999" (9999/1.5 = 6666)
        private static const WELLS_OPEN_S:Number = 900;
        private static const WARN_S:Number = 60;         // the objective plate shows in the last minute
        private static const CLOCK_X:Number = 294;       // the diamond's centre in crest units (mock: wells 237 + 57)
        private static const CLOCK_Y:Number = 46;
        private static const WORKERS:Array = [[156, 37, 78, 15, "mcBluePotential"], [354, 37, 78, 15, "mcRedPotential"]];
        private static const PLATE_Y:Number = 84;        // the objective plate's top, under the diamond's tip
        private static const PLATE_FILL:uint = 0x101415;
        private static const PLATE_EDGE:uint = 0x56625F;
        private static const WORKER_FILL:uint = 0x22292A;
        private static const WORKER_RGB:uint = 0xD8E6E4;
        private static const LABEL_RGB:uint = 0x9FB3B1;
        private static const WELLS_RGB:uint = 0x9FE8F5;
        // the well markers as the mock places them: at the diamond's four points, 26 crest units across (the art's lock
        // circles are 38), so the clock has the middle to itself
        private static const MINE_D:Number = 26;
        private static const MINE_DX:Number = 41, MINE_DY:Number = 27; // from the diamond's centre (CLOCK_X, CLOCK_Y)
        // build 15 (Decade): the blue (allied) wells sit on the allies' side, and each marker on its socket's centre.
        // mcMineStatus0-3 showed red left, blue top, red bottom, blue right: now 0 right, 1 top, 2 bottom, 3 left,
        // each at the socket circle's own centre (SOCKETS)
        // build 22 (Decade, build 21 pictures: the digits nearly touched the side wells): side wells 3 units further out
        // build 27 (Decade, build 26: the locks not quite in their circles): the crest art's own sockets stay at +-34
        // (moving our cover out to +-37 left a dark crescent of the art's socket beside each side well). Side wells
        // back on the art's sockets, and the time a little smaller (14, was 16; Decade asked for it bigger than the
        // first 11-12) so "04:54" keeps clear of them
        // build 28 (build 27 log, the game's own marker places: L 260,46  T 293,26  B 293,65.35  R 326,46): on those
        private static const MINE_AT:Array = [[32, 0], [-1, -20], [-1, 19.35], [-34, 0]];
        private static const CLOCK_SIZE:Number = 12;
        private static const CLOCK_FIXED:Number = 14;
        // build 26 (Decade, build 25: the well icons sat slightly off in their circles): the side markers moved out to
        // +-37 in build 22 (MINE_AT), the sockets stayed at +-34. Same centres now
        private static const SOCKETS:Array = [[-1, -20], [-34, 0], [32, 0], [-1, 19.35]];
        private static const SOCKET_R:Number = 18;
        private static const SOCKET_COVER_RGB:uint = 0x111518;
        // the box at the strip's right end, as fractions of the strip's art (mcRightSide.mcBg2), measured on the
        // released client at 2560x1440
        // build 11: "0ms 35fps" touched the box's slanted right end, so the text keeps clear of its last 6%
        private static const NET_BOX:Array = [0.75, 0.1, 0.19, 0.65];
        private static const NET_FULL_W:Number = 412;    // mcRightSide.mcBg2, unfolded
        // K/D/A and creeps: the middle of the strip's inner box and the size of those fields' font, both in the strip's own
        // units (measured on live pictures at 2560x1440 and 1280x720; the font is from HUD_001)
        private static const KDA_MID:Number = 15.3;
        private static const KDA_FONT:Number = 17;
        private static const KDA_ASCENT:Number = 16.5;   // only if the client gives no line metrics
        private static const NET_HIDE:Array = ["mcPing", "mcPingLabel", "mcFPS", "mcFPSLabel", "mcPackets", "mcPacketsLabel"];

        private var cfg:Object = null;
        private var frames:int = 0;
        private var hooked:Boolean = false;
        private var off:Boolean = false;
        private var host:MovieClip = null;
        private var clockField:TextField = null;
        private var workers:Array = []; // {plate, num, label, source}
        private var plate:Sprite = null;
        private var plateText:TextField = null;
        private var wells:Array = [];  // seconds until each relocked well opens, as told
        private var plateKey:String = "";
        private var wellsAt:int = 0;   // getTimer() when told
        private var mines:Array = [];  // {clip, cx, cy (its centre), k (its own scale)}
        private var netText:TextField = null;
        private var netKey:String = "";

        public function HudScore() {
            super();
            mouseEnabled = false;
            mouseChildren = false;
            if (parent != null) {
                HudKit.cloak(parent);
            }
            HudKit.settings(function (c:Object):void {
                cfg = c;
                off = !HudKit.on(c, "score");
            });
            addEventListener(Event.ENTER_FRAME, onFrame);
        }

        // the panel left the stage for good (the match ended): stop and let go of everything (build 11: 2.8 GB after
        // the match)
        private function letGo():void {
            removeEventListener(Event.ENTER_FRAME, onFrame);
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
            plateKey = "";
            netKey = "";
            clockKey = "";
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
                if (hooked) {
                    if (plate != null) {
                        plate.visible = false;
                    }
                    for each (var swObj:Object in workers) {
                        swObj.plate.visible = false;
                    }
                }
                HudKit.uncloak(parent);
                return; // the game's own layout for spectators
            }
            if (!hooked) {
                if (parent == null || parent["mcRightSide"] == null || parent["mcBlueKills"] == null) {
                    return;
                }
                try {
                    hook();
                    hooked = true;
                    tick();
                    HudKit.here(this, letGo);
                    HudKit.uncloak(parent);
                } catch (err:Error) {
                    HudKit.fail("score.hook", err);
                    HudKit.uncloak(parent);
                    removeEventListener(Event.ENTER_FRAME, onFrame);
                }
                return;
            }
            if (!HudKit.due(frames, stage, this)) {
                return;
            }
            try {
                tick();
            } catch (err2:Error) {
                HudKit.fail("score.tick", err2);
            }
        }

        private function hook():void {
            host = parent as MovieClip;
            var model:TextField = host["mcBlueKills"] as TextField;
            if (HudKit.on(cfg, "clockInCrest")) {
                clockField = host["mcRightSide"]["mcTime"] as TextField;
                HudKit.clockText = clockField;
                if (clockField != null) {
                    host.addChild(clockField); // mcRightSide.mcTime still points at it: the game keeps writing it
                    var f:flash.text.TextFormat = clockField.defaultTextFormat;
                    f.align = "center";
                    f.size = CLOCK_SIZE;
                    clockField.defaultTextFormat = f;
                    clockField.setTextFormat(f);
                    clockField.width = 70;
                    clockField.height = 20;
                    clockField.x = CLOCK_X - 35;
                    clockField.y = CLOCK_Y - 10;
                    clockField.filters = [new GlowFilter(0x000000, 1, 3, 3, 4, 1)];
                }
            }
            for (var mi:int = 0; mi < 4; mi++) {
                var mc:DisplayObject = host["mcMineStatus" + mi] as DisplayObject;
                if (mc != null) {
                    var mb:Rectangle = mc.getBounds(host);
                    // where the clip's own origin sits in its bounds, and its size, at its first scale
                    mines.push({clip: mc, i: mi, k: mc.scaleX, ox: (mc.x - mb.x) / mb.width, oy: (mc.y - mb.y) / mb.height,
                        w: mb.width});
                    HudKit.log("HUDPROBE well marker " + mi + " origin at " + Math.round((mc.x - mb.x) / mb.width * 1000) / 1000 + "," +
                        Math.round((mc.y - mb.y) / mb.height * 1000) / 1000 + " of its bounds, " + Math.round(mb.width * 10) / 10 + "x" +
                        Math.round(mb.height * 10) / 10);
                }
            }
            var rs:MovieClip = host["mcRightSide"] as MovieClip;
            if (HudKit.on(cfg, "pingInStrip") && rs != null && rs["mcBg2"] != null && rs["mcPing"] != null) {
                netText = HudKit.textLike(rs["mcKills"] as TextField, 12, 0xFFFFFF, "center");
                netText.filters = [new GlowFilter(0x000000, 1, 2, 2, 3, 1)];
                rs.addChild(netText);
            }
            // K/D/A and creeps: the drawn digits centred in the strip's box, as fitClock does it for the time (same font).
            // Until 2027-01-02 they were lifted by screen pixels from the field's text height: about 2 units too high at
            // 1440, more in a small window, where they touched the box's top edge
            if (rs != null) {
                for each (var kn:String in ["mcKills", "mcDeaths", "mcAssists", "mcCreeps"]) {
                    var kt:TextField = rs[kn] as TextField;
                    if (kt != null) {
                        var asc:Number = kt.numLines > 0 ? kt.getLineMetrics(0).ascent : NaN;
                        if (!(asc > KDA_FONT * 0.6 && asc < KDA_FONT * 1.4)) {
                            asc = KDA_ASCENT;
                        }
                        kt.y = Math.round((KDA_MID + KDA_FONT * 0.36 - 2 - asc) * 4) / 4;
                    }
                }
            }
            if (HudKit.on(cfg, "workers")) {
                for each (var w:Array in WORKERS) {
                    var sp:Sprite = new Sprite();
                    HudKit.noHit(sp);
                    sp.mouseEnabled = false;
                    sp.visible = false;
                    sp.graphics.beginFill(0x000000, 0.9);
                    sp.graphics.drawRect(-1, -1, w[2] + 2, w[3] + 2);
                    sp.graphics.beginFill(WORKER_FILL);
                    sp.graphics.drawRect(0, 0, w[2], w[3]);
                    sp.graphics.endFill();
                    sp.x = w[0];
                    sp.y = w[1];
                    var num:TextField = HudKit.textLike(model, 11, WORKER_RGB, "left");
                    var label:TextField = HudKit.textLike(model, 8, LABEL_RGB, "left");
                    label.text = "WORKERS";
                    sp.addChild(num);
                    sp.addChild(label);
                    host.addChild(sp);
                    workers.push({plate: sp, num: num, label: label, source: w[4], w: w[2], h: w[3]});
                    HudKit.flameFields[String(w[4]).indexOf("Blue") >= 0 ? "mcBlue" : "mcRed"] = host[w[4]];
                }
            }
            if (HudKit.on(cfg, "objective")) {
                plate = new Sprite();
                HudKit.noHit(plate);
                plate.mouseEnabled = false;
                plate.visible = false;
                plateText = HudKit.textLike(model, 11, WELLS_RGB, "center");
                plateText.filters = [new GlowFilter(0x000000, 1, 2, 2, 3, 1)];
                plate.addChild(plateText);
                host.addChild(plate);
                HudKit.listen("score", function ():void {
                    HudKit.call("hud.subscribe", {panel: "wells"});
                }, {"hud.wells": onWells});
            }
        }

        private var clockKey:String = "";
        private var cover:Shape = null;

        // The crest art's four grey sockets (measured in a 1.1.8 match at 2560x1440: centres 0,-20 / -34,0 / 34.5,0 /
        // 0,20.5 crest units from the diamond's centre, 17 across), filled with the diamond's own dark (0x111518) so
        // only the markers' rings show. Drawn once, over mcBg and under everything else.
        private function coverSockets():void {
            var bg:DisplayObject = host["mcBg"] as DisplayObject;
            if (bg == null || bg.parent != host) {
                return;
            }
            cover = new Shape();
            HudKit.noHit(cover);
            var g:flash.display.Graphics = cover.graphics;
            g.beginFill(SOCKET_COVER_RGB);
            for each (var c:Array in SOCKETS) {
                g.drawCircle(CLOCK_X + c[0], CLOCK_Y + c[1], SOCKET_R);
            }
            g.endFill();
            host.addChildAt(cover, host.getChildIndex(bg) + 1);
        }

        private function fitClock():void {
            if (clockField == null || mines.length < 4) {
                return;
            }
            var b:Array = [];
            for each (var m:Object in mines) {
                b[m.i] = HudKit.seen(m.clip, host);
            }
            // mcMineStatus0-3 as the game lays them out: find left/right/top/bottom by where they are
            var byX:Array = b.concat().sort(function (p:Rectangle, q:Rectangle):int { return p.x - q.x; });
            var byY:Array = b.concat().sort(function (p:Rectangle, q:Rectangle):int { return p.y - q.y; });
            var left:Rectangle = byX[0], right:Rectangle = byX[3], top:Rectangle = byY[0], bottom:Rectangle = byY[3];
            // build 27 (build 26 log: the time moved between x 293-296 and y 46-48 as the markers' drawn size changed):
            // the diamond's fixed centre, where the markers are placed around
            var cx:Number = CLOCK_X + (MINE_AT[0][0] + MINE_AT[3][0]) * 0.5, cy:Number = CLOCK_Y + (MINE_AT[1][1] + MINE_AT[2][1]) * 0.5;
            var w:Number = Math.max(10, right.x - left.right - 4), h:Number = Math.max(6, bottom.y - top.bottom - 2);
            // build 21 (build 20 log: sizes 11, 9, 8, 10, following the well markers as they grow and shrink): one
            // fixed size, CLOCK_FIXED units (about 40% over build 19's 11-12); only the place follows the markers
            var key:String = Math.round(cx) + "," + Math.round(cy);
            if (key == clockKey) {
                return;
            }
            clockKey = key;
            var f:flash.text.TextFormat = clockField.defaultTextFormat;
            if (Number(f.size) != CLOCK_FIXED) {
                f.size = CLOCK_FIXED;
                clockField.defaultTextFormat = f;
                clockField.setTextFormat(f);
            }
            w = Math.max(w, CLOCK_FIXED * 3.2, clockField.textWidth + 6); // a time past an hour is never cut
            clockField.width = w;
            clockField.height = clockField.textHeight + 4;
            clockField.x = cx - w * 0.5;
            // build 22 (build 21 pictures: the time sat 2-3 px low): centre the drawn digits, not the field. A digit
            // stands from the baseline up about 0.72 of the size
            var lm:flash.text.TextLineMetrics = clockField.getLineMetrics(0);
            clockField.y = Math.round((cy + CLOCK_FIXED * 0.36 - 2 - lm.ascent) * 4) / 4;
            if (true) {
                HudKit.log("HUDPROBE clock space=" + key + " size=" + f.size + " markers L=" + left + " R=" + right + " T=" + top +
                    " B=" + bottom);
            }
        }

        private function tick():void {
            HudKit.probe("crest", host, true);
            stripSize();
            for each (var pm:Object in mines) {
                HudKit.probe("crest.mine" + pm.i, pm.clip);
            }
            // the markers at the diamond's points, MINE_D across (again if the game sets them back). The crest art's
            // own sockets sit further in, at the old places, and leave the clock no room (build 9): they are covered
            // (cover, drawn once over mcBg), so the markers' own rings are the sockets, as in the mock
            for each (var m:Object in mines) {
                var c:DisplayObject = m.clip;
                var want:Number = m.k * MINE_D / m.w;
                var at:Array = MINE_AT[m.i];
                // build 28 (Decade, build 27: the locks pushed a little out of their circles; his picture: markers 2-3 px
                // below their sockets): the place came from the marker's bounds as first measured, which in the game
                // include its animated ring. The marker art is a circle drawn round its own origin (0.5, 0.5 of its
                // bounds in the movie), so its origin goes on the socket's centre
                var tx:Number = CLOCK_X + at[0], ty:Number = CLOCK_Y + at[1];
                if (Math.abs(c.scaleX - want) > 0.001 || Math.abs(c.x - tx) > 0.25 || Math.abs(c.y - ty) > 0.25) {
                    c.scaleX = c.scaleY = want;
                    c.x = tx;
                    c.y = ty;
                }
            }
            if (cover == null && mines.length == 4) {
                coverSockets();
            }
            // the clock in the middle the four leave, read from what they really draw
            if (frames % 30 == 0) {
                fitClock();
            }
            if (netText != null && frames % 30 == 0) {
                net();
            }
            // Always publish both team Spirit Well flames and match clock onto __dgHudBus so HudShaper reads them
            // reliably even across movies or if workers display is toggled off
            var hbus:Object = HudKit.shared(stage);
            var bSrc:TextField = host["mcBluePotential"] as TextField;
            var rSrc:TextField = host["mcRedPotential"] as TextField;
            var cTxtStr:String = clockField != null ? clockField.text
                : (host["mcRightSide"] != null && host["mcRightSide"]["mcTime"] != null ? String(host["mcRightSide"]["mcTime"].text) : "");
            if (bSrc != null) {
                HudKit.flameFields["mcBlue"] = bSrc;
            }
            if (rSrc != null) {
                HudKit.flameFields["mcRed"] = rSrc;
            }
            if (hbus != null) {
                var bKept:String = bSrc != null ? Str.keep(bSrc.text, Str.DIGITS + ".") : "";
                var rKept:String = rSrc != null ? Str.keep(rSrc.text, Str.DIGITS + ".") : "";
                var bf:Number = bKept != "" ? Number(bKept) : NaN;
                var rf:Number = rKept != "" ? Number(rKept) : NaN;
                if (!isNaN(bf) && bf >= 0 && bf < MAX_REAL_FLAME) {
                    hbus["flameBlue"] = bf;
                } else if (Number(hbus["flameBlue"]) >= MAX_REAL_FLAME) {
                    delete hbus["flameBlue"];
                }
                if (!isNaN(rf) && rf >= 0 && rf < MAX_REAL_FLAME) {
                    hbus["flameRed"] = rf;
                } else if (Number(hbus["flameRed"]) >= MAX_REAL_FLAME) {
                    delete hbus["flameRed"];
                }
                var cs:Number = HudKit.seconds(cTxtStr);
                if (!isNaN(cs)) hbus["clockSec"] = cs;
            }
            for each (var w:Object in workers) {
                var src:TextField = host[w.source] as TextField;
                var wKept:String = src != null ? Str.keep(src.text, Str.DIGITS + ".") : "";
                var flame:Number = wKept != "" ? Number(wKept) : NaN;
                var valid:Boolean = !isNaN(flame) && flame >= 0 && flame < MAX_REAL_FLAME;
                w.plate.visible = valid;
                if (!valid) {
                    continue;
                }
                var n:String = String(Math.round(flame / VIM_PER_WORKER));
                if (w.num.text != n) {
                    w.num.text = n;
                    w.num.width = w.num.textWidth + 5;
                    w.num.height = w.num.textHeight + 4;
                    w.label.width = w.label.textWidth + 5;
                    w.label.height = w.label.textHeight + 4;
                    var total:Number = w.num.width + 2 + w.label.width;
                    w.num.x = Math.round((w.w - total) * 0.5);
                    w.num.y = Math.round((w.h - w.num.height) * 0.5);
                    w.label.x = w.num.x + w.num.width + 2;
                    w.label.y = Math.round((w.h - w.label.height) * 0.5) + 1;
                }
            }
            if (plate != null) {
                var clockText:String = clockField != null ? clockField.text
                    : (host["mcRightSide"] != null && host["mcRightSide"]["mcTime"] != null ? host["mcRightSide"]["mcTime"].text : null);
                var now:Number = HudKit.seconds(clockText);
                var left:Number = WELLS_OPEN_S - now;
                var label:String = "WELLS ";
                if (!(left > 0)) {
                    // after 15:00: the soonest relocked well, if the server told us
                    left = soonestWell();
                    label = "WELL ";
                }
                var show:Boolean = !isNaN(now) && left > 0 && left <= WARN_S;
                if (show && label + HudKit.clock(left) != plateKey) { // once a second, not every frame
                    plateKey = label + HudKit.clock(left);
                    HudKit.setText(plateText, label + HudKit.clock(left));
                    plateText.width = plateText.textWidth + 6;
                    plateText.height = plateText.textHeight + 4;
                    var pw:Number = plateText.width + 12, ph:Number = plateText.height + 2;
                    plate.graphics.clear();
                    plate.graphics.beginFill(0x000000);
                    plate.graphics.drawRect(-1, -1, pw + 2, ph + 2);
                    plate.graphics.beginFill(PLATE_EDGE);
                    plate.graphics.drawRect(0, 0, pw, ph);
                    plate.graphics.beginFill(PLATE_FILL);
                    plate.graphics.drawRect(1, 1, pw - 2, ph - 2);
                    plate.graphics.endFill();
                    plateText.x = 6;
                    plateText.y = 1;
                    plate.x = Math.round(CLOCK_X - pw * 0.5);
                    plate.y = PLATE_Y;
                }
                plate.visible = show;
            }
        }

        // Ping and FPS in the strip's right box: the game keeps writing its own fields, hidden; ours reads them.
        private function net():void {
            var rs:MovieClip = host["mcRightSide"] as MovieClip;
            if (rs == null) {
                return;
            }
            for (var i:int = 0; i < rs.numChildren; i++) {
                var t:TextField = rs.getChildAt(i) as TextField;
                if (t != null && t != netText && t.visible &&
                    (NET_HIDE.indexOf(t.name) >= 0 || t.text == "FPS:" || t.text.indexOf("Ping") == 0)) {
                    t.visible = false;
                }
            }
            var ping:String = digits(rs["mcPing"]), fps:String = digits(rs["mcFPS"]);
            var line:String = (ping != "" ? ping + "ms" : "") + (ping != "" && fps != "" ? " " : "") + (fps != "" ? fps + "fps" : "");
            var bg:DisplayObject = rs["mcBg2"] as DisplayObject;
            var b:Rectangle = bg.getBounds(rs);
            if (b.width < NET_FULL_W * 0.75) {
                // a spectator watching nobody: the game folds the strip up to its right end (the box) and hides K/D/A;
                // the box stays where it is, so it is measured from that end
                b = new Rectangle(b.right - NET_FULL_W, b.y, NET_FULL_W, b.height);
            }
            var key:String = line + b;
            if (key == netKey) {
                return;
            }
            netKey = key;
            var bw:Number = b.width * NET_BOX[2], bh:Number = b.height * NET_BOX[3];
            // the biggest size that fits the box with a margin (it ran out of the box in a 1.1.8 match). The box's ends are
            // slanted, so a line as tall as this one has 12 units less than the box is wide
            var f:flash.text.TextFormat = netText.defaultTextFormat;
            netText.width = bw;
            for (var size:int = Math.max(8, Math.round(bh * 0.5)); size >= 7; size--) {
                f.size = size;
                netText.defaultTextFormat = f;
                HudKit.setText(netText, line);
                netText.setTextFormat(f);
                if (netText.textWidth <= bw - 12 && netText.textHeight <= bh) {
                    break;
                }
            }
            netText.height = netText.textHeight + 4;
            netText.x = b.x + b.width * NET_BOX[0];
            netText.y = b.y + b.height * NET_BOX[1] + (bh - netText.height) * 0.5;
        }

        // The K/D/A strip, STRIP_K of the game's size (Decade, build 13), its right end in the screen's top right corner.
        // The game's ScorePanel.PositionOnScreen sets only the strip's x, never its scale, and does so again on every
        // redraw. An x that had changed was taken for the game's own place together with our own scale, so each redraw
        // made the strip smaller (0.85, 0.72, 0.61 ...) with its left end standing still: a gap at the right. At a HUD
        // Scale over 100 % the sprite HudInfoPing puts the strip in (rg) is also off by the panel's scaleX, which
        // reads as width over first width, so the strip slid to the left, into the crest. So nothing is read back
        // here: the strip's size is fixed, and its place comes from where the screen's corner is in its parent, and
        // only numbers are used (never its bounds: in the client a masked Loader counts its whole atlas, build 14).
        private static const STRIP_W:Number = 411;       // mcRightSide.mcBg2 is 412 wide; the art's last column is empty
        private var stripLogged:String = "";

        private function stripSize():void {
            var rs:MovieClip = host["mcRightSide"] as MovieClip;
            if (rs == null || rs.parent == null || stage == null) {
                return;
            }
            var k:Number = HudKit.STRIP_K;
            var corner:Point = rs.parent.globalToLocal(new Point(stage.stageWidth, 0));
            var nx:Number = corner.x - STRIP_W * k, ny:Number = corner.y;
            if (isNaN(nx) || isNaN(ny)) {
                return;
            }
            // the client stores places and scales rounded (build 15): only a clear difference is set again
            if (Math.abs(rs.x - nx) > 0.2 || Math.abs(rs.y - ny) > 0.2 || Math.abs(rs.scaleX - k) > 0.002) {
                rs.scaleX = rs.scaleY = k;
                rs.x = nx;
                rs.y = ny;
            }
            var line:String = Math.round(rs.x) + "," + Math.round(rs.y) + " s=" + Math.round(rs.scaleX * 1000) / 1000 + " w=" + stage.stageWidth;
            if (line != stripLogged) {
                stripLogged = line;
                HudKit.log("HUDPROBE strip " + line);
            }
        }

        private static function digits(o:*):String {
            var t:TextField = o as TextField;
            return t != null ? Str.keep(t.text, Str.DIGITS) : "";
        }

        // hud.wells, checked before use
        private function onWells(d:Object):void {
            var list:Array = d != null ? d.wells as Array : null;
            if (list == null) {
                return;
            }
            var w:Array = [];
            for (var i:int = 0; i < list.length && i < 8; i++) {
                var u:Number = list[i] != null ? Number(list[i].unlock) : NaN;
                if (!isNaN(u) && u >= 0 && u <= 1200) {
                    w.push(u);
                }
            }
            wells = w;
            wellsAt = getTimer();
        }

        private function soonestWell():Number {
            var gone:Number = (getTimer() - wellsAt) / 1000;
            var best:Number = NaN;
            for each (var u:Number in wells) {
                var l:Number = u - gone;
                if (l > 0 && (isNaN(best) || l < best)) {
                    best = l;
                }
            }
            return best;
        }
    }
}

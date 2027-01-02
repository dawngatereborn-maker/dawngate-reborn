// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 the OpenDawngateServer contributors.
//
// The HUD rework's team portraits, one class in three symbols of HUD_002_Source.gfx: TeamPanel (your four teammates,
// mcTeamMate0-3), EnemyTeamPanel (the five enemies, mcEnemy0-4) and EnemyTeamPanelSpectator (see Spectating). Decade's A/B setting
// (settings "portraits"):
//  - "top" (A, the default): a row on each side of the Spirit Wells crest, flush with the top edge, allies left of it
//    and enemies right of it, the nearest against the crest. The rows never reach the top right K/D/A strip: when
//    they would (a big HUD scale on a narrow screen), both shrink together down to 80%, and past that the portraits
//    go to the screen sides for as long as there's no room. Each keeps the game's own framed portrait (mcBg) with its
//    round ult socket; a teammate's health and resource bars go under the portrait.
//  - "sides" (B): allies down the left edge where the game puts them, enemies down the right edge at the same height
//    (the game's own TeamPanel place, 110 * scale + 82).
// The game keeps filling the clips (portraits, levels, bars, the ult socket); only their places change. The class
// finds the crest from the ScorePanel's own rule (centred, 584 wide, scaled by min(width / 1920, height / 1080)).
//
// Enemy portraits: EnemyTeamPanel starts hidden and the game shows it when it has enemies to show (spectating at
// least). Whether it does for a player in a normal match is open question 1 (HUD-REWORK-SPEC.md); settings
// Amom (2026-12-21): EnemyTeamPanel is active in normal matches (mcEnemy0-4: portrait, level, death timer, health
// when visible); in a 1.1.8 match it was seen hidden (2026-12-22), so the class shows it ("enemiesForce" 0: the game decides).
//
// Enemy row from the scoreboard: in a 1.1.8 match the game neither showed nor filled EnemyTeamPanel for a player
// (2026-12-22). The Tab scoreboard (Scoreboard, HUD_001) has every player's row all match long: mcPlayer.mcIcon is an
// IconLoader whose url is the Shaper's portrait texture, mcPlayer.mcTimeLeft the respawn seconds. While no
// EnemyTeamPanel on the screen has filled portraits, the allies' instance draws the enemy row from those rows: the
// portrait (a Loader of the same img:// texture, as the game's IconLoader), a dark veil and the seconds while dead. The
// enemies' side is the one whose rows don't hold the local player's name. The scoreboard has no level and no ult.
//
// Spectating (Decade, 2026-12-26): the game fills TeamPanel with one team, all five (mcTeamMate0-4), and
// EnemyTeamPanelSpectator with the other (mcObservedEnemy0-4, the same clips): portrait, level, health, resource and
// ult of both teams. So the class also goes into that third symbol and lays it out as the mirror of the allies' row;
// the row from the scoreboard, its pings and the server's ult seconds are for players only. A click on a portrait
// still picks the Shaper to watch.
//
// Ult seconds (Decade: for allies AND enemies, a badge on the portrait, a ring while recharging, a small gold mark
// when an ally's is ready). The numbers come over the UI channel, as the server pushes them:
//  - hud.allies {mates: [{slot, left, max}]}: slot = mcTeamMate0-3, left = seconds to ready (0 ready), max = the
//    full cooldown. Amom's HudInfoPing already syncs exact teammate ult cooldowns; the server relays them.
//  - hud.enemies {enemies: [{slot, left, max}]}: slot = mcEnemy0-4; left -1 when your team didn't SEE the cast
//    (badge "?"). Only the match host (dgsim) knows fog of war, so it decides per team at cast time (phase 2).
// Before anything comes over the channel, the class reads what the game itself shows: the portrait's cooldown button
// (mcIcon.mcTimeLeft, where Amom's HudInfoPing reads a teammate's ult too) and the ready mark (mcUltOn). The badge
// counts down on its own between pushes.
//
// Settings (HudKit): team 0 turns the class off in both movies; portraits top|sides; portraitPx (the portrait's
// width, 60); ults 0 (no channel, no badges); ultPx (the badge's numbers, 15); scale; enemiesForce; debug.
//
// Build: re/scripts/build_picker.py build hudteam (the same class goes into all three symbols)
package {
    import flash.display.DisplayObject;
    import flash.display.Loader;
    import flash.display.DisplayObjectContainer;
    import flash.display.MovieClip;
    import flash.events.Event;
    import flash.events.MouseEvent;
    import flash.display.Stage;
    import flash.external.ExternalInterface;
    import flash.display.Sprite;
    import flash.filters.GlowFilter;
    import flash.display.BitmapData;
    import flash.geom.ColorTransform;
    import flash.geom.Point;
    import flash.geom.Rectangle;
    import flash.net.URLRequest;
    import flash.text.TextField;
    import flash.utils.getTimer;
    import flash.utils.Dictionary;

    import opendawngate.Str;
    import opendawngate.HudKit;

    public class HudTeam extends MovieClip {
        private static const CREST_W:Number = 584;      // ScorePanel.PositionOnScreen
        private static const GAP:Number = 1;
        private static const BAND:Array = [0.107, 0.724, 0.786, 0.076]; // the bars' place in the frame (fractions of mcBg):
                                                                    // tall enough for both, health and resource
        private static const PIC_X:Array = [0.07, 0.68]; // build 13 at 1440: frame with socket 120, portrait 8..90, bars ran to 95 (0.79)
        // was [0.099, 0.79] // the portrait's left and width in the frame (build 11: 8/81, 64/81)
        private static const SIDE_Y0:Number = 82;       // TeamPanel.draw: y = 110 * s + 2 + 80
        private static const SIDE_Y1:Number = 110;
        private static const STRIP_W:Number = 412;      // ScorePanel.PositionOnScreen: the top right strip starts at W - 412 * cs
        private static const STRIP_GAP:Number = 8;
        private static const STRIP_H:Number = 35;       // the strip's band (mcRightSide.mcBg2), in its own units
        private static const ALLY_K:Number = 1.13;  // allies' frame against the row size (build 14: frame 78, face 62)
        private static const FOE_K:Number = 0.85;   // enemy cells (build 14: cell 94, face 90)
        private static const FOE_RIM:Number = 0.085;
        private static const FOE_BAR_EMPTY:uint = 0x15191A;
        private static const SIDE_K:Number = 0.8; // sides layout: the live client's smaller portraits
        private static const DROP_K:Number = 0.65; // build 22: a row dropped below the top right strip, of the full size
        private static const SIDE_MIN_K:Number = 0.6; // build 22: the sides never smaller than this, however full the top
        private static const FOE_STONE:uint = 0x2C3331, FOE_STONE_HI:uint = 0x56605C, FOE_STONE_LO:uint = 0x151A19; // enemy cell rim each side, so its face matches the allies'
        private static const PORTRAIT_PX:Number = 96; // build 13: bigger so the bars and ult read (room still caps it)
        private static const TOP_MIN_PX:Number = 40;   // the smallest top-row portrait (at 1080p) before the sides   // the mock's 60, raised so resource and ult seconds read
        private static const MIN_SHRINK:Number = 0.8;   // portraits shrink to 80% before the row gives up the top
        private static const ROW_N:int = 5;             // both movies size for a row of five, so the two rows match

        private var cfg:Object = null;
        private var frames:int = 0;
        private var hooked:Boolean = false;
        // Settings > team portraits (hud.prefs on the UI channel, hudstate): shared by the two panels of this movie.
        // A change in a match takes effect at the next match (the panels are laid out once).
        private static var prefPortraits:String = "";
        private static var prefsAsked:Boolean = false;
        private static var serverMap:int = 0;            // the same for the map's size (HudMap)
        private static var serverPortraits:String = "";  // the server's last answer, copied to the shared clip
        private var sharedSeq:int = 0;
        private static var prefsSince:int = 0;
        private static const PREFS_WAIT_MS:int = 3000;

        private static function onPrefs(d:Object):void {
            if (d != null && (d.portraits == "top" || d.portraits == "sides")) {
                if (!HudKit.portraitsByClick && HudKit.portraitsPref != String(d.portraits)) {
                    HudKit.portraitsPref = String(d.portraits);
                    HudKit.log("HUDPROBE portraits " + d.portraits + " (server)");
                    if (HudKit.portraitsChanged != null) {
                        HudKit.portraitsChanged();
                    }
                }
                if (prefPortraits == "") {
                    prefPortraits = String(d.portraits);
                }
                serverPortraits = String(d.portraits);
                serverMap = int(d.map);
            }
        }
        private var off:Boolean = false;
        private var host:MovieClip = null;
        private var enemies:Boolean = false;
        private var watched:Boolean = false;  // EnemyTeamPanelSpectator: the second team as a spectator sees it
        private var prefix:String = "";       // the names of this panel's portrait clips
        private static const MATE_N:int = 4;  // a player's teammates; a spectator has the whole team of five here
        private var madeLogged:int = -1;
        private var mates:Array = []; // {group (the whole clip), frame: its mcBg's bounds in the holder, bars: group}
        private var all:Object = null; // every portrait together (sides layout)

        // ult seconds (hud.allies / hud.enemies)
        private static const ULT_RING_RGB:uint = 0xD4A94A;  // the HUD's gold rim
        private static const ULT_TEXT_RGB:uint = 0xF4E9CF;
        private static const ULT_UNSEEN_RGB:uint = 0x9FB3B1;
        private static const ULT_EVERY:int = 6;    // frames between redraws of the rings and seconds
        private var told:Boolean = false;          // the server named an ult: nothing to draw before
        private var ults:Object = {};  // slot -> {left, max, at: getTimer() when told}
        private var clips:Array = [];  // slot -> the portrait clip (top and sides layouts alike)
        private var badges:Array = []; // slot -> TextField
        private var rings:Sprite = null;
        private var native:Object = {};  // slot -> {max: the longest seconds seen in this cooldown}

        // shared by the two instances (TeamPanel and EnemyTeamPanel are one movie): when the enemies' instance last saw
        // its portraits filled by the game
        private static var enemyFilledAt:int = -100000;
        private static var foeLive:Boolean = false;
        private static var boardUrls:Array = ["", "", "", "", ""]; // the enemies' portraits from the scoreboard
        private static var enemyPanelOn:Boolean = false;
        private static var foeTimes:Array = ["", "", "", "", ""];   // the enemy panel's respawn seconds per slot
        private static var foeTimesAt:int = -100000;  // when the enemy panel was last read
        private static var foeUrls:Array = ["", "", "", "", ""]; // the enemy panel's portraits, once the game filled them // the allies' instance draws the enemy row from the scoreboard
        private static const FILLED_MS:int = 3000;
        // the enemy row from the scoreboard (allies' instance only)
        private var board:Object = null;          // the Scoreboard panel, once found
        private var boardLookAt:int = -100000;
        private var foes:Sprite = null;           // our enemy row, in screen pixels
        private var foeCells:Array = [];          // {sp, frame, pic: Sprite, url, veil, time: TextField}
        private var foeSide:String = "";          // "mcRed" or "mcBlue"
        private var curPw:Number = 0;             // the portraits' width on screen, as tick() laid them out
        private var allyFw:Number = 0, allyFh:Number = 0, allyFx:Number = -99999, allyFy:Number = -99999; // build 24: a frame above the top is a real place
        private var sideOff:Number = 0, sideX0:Number = 0; // build 22: the frame art's margin in the sides column
        private var allyFaceX:Number = -1, allyFaceY:Number = -1;
        private static const BAR_LEAD:Number = 4 / 46;
        // build 19 picture (2560x1440): the enemies' frames began 4 of their 127 px lower than the allies' (whose
        // art runs past the screen's top): lifted by that much
        private static const TOP_LIFT:Number = 4 / 127;
        // build 19 (Decade: level boxes a little small): the allies' level box (mcLevelBg + mcLevel) and our enemy
        // corner a quarter larger, grown from the face's lower right corner
        // build 26 (Decade, build 25: the level square covered much of the face, most on Mikella): the game's own size
        private static const LVL_K:Number = 1;
        private var lvlGrown:Dictionary = new Dictionary(true);

        private function growLevel(clip:Object):void {
            if (clip == null || lvlGrown[clip] != null) {
                return;
            }
            lvlGrown[clip] = true;
            // build 22 (Decade: enemy level digits pale grey, the allies' yellow): the enemies take the allies' colour
            try {
                var lt:flash.text.TextField = clip["mcLevel"] as flash.text.TextField;
                if (lt == null && clip["mcLevel"] != null) {
                    lt = clip["mcLevel"]["txtLevel"] as flash.text.TextField;
                }
                if (lt != null && lt.textColor != 0) {
                    allyLvlRgb = lt.textColor;
                }
                if (lt != null && allyLvlModel == null) {
                    allyLvlModel = lt; // build 26 (Decade): the enemy digits in the live level field's own font and colour
                }
            } catch (eL:Error) {
            }
            for each (var n:String in ["mcLevelBg", "mcLevel"]) {
                var o:DisplayObject = clip[n] as DisplayObject;
                if (o == null) {
                    continue;
                }
                var rx:Number = o.x + o.width, by:Number = o.y + o.height;
                o.scaleX *= LVL_K;
                o.scaleY *= LVL_K;
                o.x = rx - o.width;
                o.y = by - o.height;
            }
        }
        private static const ENEMY_FIX:Number = 66 / 62; // build 18 measured, when the ally face can't be read // an ally frame on screen as barsIn last fitted it
        private var sidesNow:Boolean = false;
        private var rowAtTop:Boolean = true;
        private var rowLogAt:Object = {}; // build 26: an empty row is logged once, a filled one once more
        private static var topFix:Number = 0; // build 26: px the top row moves down so its frames start at y 0
        private static var layoutAsk:int = 0;   // raised by a top/sides change: every instance lays out at once
        private var layoutDone:int = 0;             // the layout in use (top row or the screen sides)
        private var lastScaleSeen:Number = -1;      // reset topFix cleanly when HUD Scale changes
        private var rowAt:Object = null;          // {x0, pw, ph, gap} the enemies' row as tick() laid it out

        public function HudTeam() {
            super();
            mouseEnabled = false;
            mouseChildren = false;
            if (parent != null) {
                HudKit.cloak(parent);
            }
            HudKit.settings(function (c:Object):void {
                cfg = c;
                off = !HudKit.on(c, "team");
            });
            addEventListener(Event.ENTER_FRAME, onFrame);
        }

        // the panel left the stage for good (the match ended): stop and let go of everything (build 11: 2.8 GB after
        // the match)
        private function letGo():void {
            var busGone:Object = HudKit.shared(stage);
            if (busGone != null) {
                busGone["hudTeamActive"] = false;
            }
            removeEventListener(Event.ENTER_FRAME, onFrame);
            try {
                untameTarget();
            } catch (eU:Error) {
            }
            pingsOff();
            shQ = null;
            shWanted = false;
            if (!enemies && !watched) {
                soloOff();
                board = null;
                if (foes != null && foes.parent != null) {
                    foes.parent.removeChild(foes);
                }
                foes = null;
                foeCells = [];
                tDrop = 0;
                topFix = 0;
                allyLeftX = -99999;
                lastScaleSeen = -1;
            }
            boardUrls = ["", "", "", "", ""];
            foeTimes = ["", "", "", "", ""];
            foeUrls = ["", "", "", "", ""];
            foeTimesAt = -100000;
            prefsAsked = false;
            prefPortraits = "";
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
            for each (var fc:Object in foeCells) {
                fc.key = "";
                fc.url = "";
            }
            addEventListener(Event.ENTER_FRAME, onFrame);
        }

        private function onFrame(e:Event):void {
            frames++;
            if (!hooked && !off && parent != null && !HudKit.standDown(parent, cfg)) {
                HudKit.cloak(parent);
            }
            if (stage != null) {
                if (HudKit.matchBeat(stage, "002", "001")) {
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
                var busOff:Object = HudKit.shared(stage);
                if (busOff != null) busOff["hudTeamActive"] = false;
                HudKit.uncloak(parent);
                removeEventListener(Event.ENTER_FRAME, onFrame);
                return;
            }
            if (stage == null) {
                soloOff(); // the row leaves with its panel
                if (HudKit.away(this)) {
                    letGo();
                }
                return;
            }
            if (hooked) {
                HudKit.here(this, letGo);
            }
            if (HudKit.standDown(parent, cfg)) {
                var busSp:Object = HudKit.shared(stage);
                if (busSp != null) busSp["hudTeamActive"] = false;
                HudKit.uncloak(parent);
                return; // the game's own layout for spectators
            }
            if (!hooked) {
                if (parent == null || (parent["mcTeamMate0"] == null && parent["mcEnemy0"] == null &&
                        parent["mcObservedEnemy0"] == null)) {
                    return;
                }
                // Ask server for saved portraits layout asynchronously (onPrefs triggers layoutAsk++) without blocking hook
                if (!prefsAsked) {
                    prefsAsked = true;
                    prefsSince = getTimer();
                    HudKit.listen("teamprefs", function ():void {
                        HudKit.call("hud.prefs", {});
                    }, {"hud.prefs": onPrefs});
                }
                try {
                    hook();
                    hooked = true;
                    if (HudKit.portraitsChanged == null) {
                        HudKit.portraitsChanged = function ():void {
                            layoutAsk++;
                        };
                    }
                    tick();
                    HudKit.here(this, letGo);
                    HudKit.uncloak(parent);
                } catch (err:Error) {
                    HudKit.fail("team.hook", err);
                    HudKit.uncloak(parent);
                    removeEventListener(Event.ENTER_FRAME, onFrame);
                }
                return;
            }
            if (HudKit.portraitsChanged == null) {
                HudKit.portraitsChanged = function ():void {
                    layoutAsk++;
                };
            }
            // build 20 (build 19 log: a second click had no layout): the switch is in the other movie, so its clicks
            // come through the shared clip, not through HudKit statics
            var bus:Object = HudKit.shared(stage);
            if (bus != null) {
                if (bus.portraits == "" && serverPortraits != "") {
                    bus.portraits = serverPortraits;
                }
                if (int(bus.mapSize) == 0 && serverMap > 0) {
                    bus.mapSize = serverMap;
                }
                if (int(bus.portraitsSeq) != sharedSeq) {
                    sharedSeq = int(bus.portraitsSeq);
                    HudKit.portraitsByClick = true;
                    if (HudKit.portraitsPref != String(bus.portraits)) {
                        HudKit.portraitsPref = String(bus.portraits);
                        HudKit.log("HUDPROBE portraits " + bus.portraits + " (switch " + sharedSeq + ")");
                    }
                    layoutAsk++;
                }
            }
            if (!enemies && !watched) {
                try {
                    soloFrame();
                } catch (errO:Error) {
                    HudKit.fail("team.solo", errO);
                }
            }
            try {
                barsLook();
            } catch (errB:Error) {
                HudKit.fail("team.bars", errB);
                shQ = null;
                shBarsAt = getTimer();
            }
            var now:Boolean = layoutDone != layoutAsk;
            layoutDone = layoutAsk;
            if (now || HudKit.due(frames, stage, this)) {
                try {
                    tick();
                } catch (err2:Error) {
                    HudKit.fail("team.tick", err2);
                }
            }
            if (!enemies && !watched && frames % 1800 == 0 && HudKit.made != madeLogged) {
                // FPS check: art loaders made so far; it must stay flat while nothing changes size
                madeLogged = HudKit.made;
                HudKit.log("HUDPROBE perf frames=" + frames + " artLoaders=" + HudKit.made);
            }
            if (rings != null) {
                try {
                    ultFrame();
                } catch (err3:Error) {
                    HudKit.fail("team.ults", err3);
                }
            }
        }

        private function hook():void {
            host = parent as MovieClip;
            // a new match: nothing from the last one's enemies (these are shared by both instances and refill each frame)
            boardUrls = ["", "", "", "", ""];
            foeTimes = ["", "", "", "", ""];
            foeUrls = ["", "", "", "", ""];
            foeTimesAt = -100000;
            rowCache = {};
            foeSeen = {};
            foeNames = {};
            nameTries = {};
            foeBlind = false;
            enemies = host["mcEnemy0"] != null;
            watched = host["mcObservedEnemy0"] != null;
            prefix = enemies ? "mcEnemy" : watched ? "mcObservedEnemy" : "mcTeamMate";
            var n:int = enemies || watched || HudKit.spectating(parent) ? ROW_N : MATE_N;
            for (var c0:int = 0; c0 < n; c0++) {
                clips.push(host[prefix + c0] as MovieClip);
            }
            if (HudKit.on(cfg, "ults")) {
                hookUlts();
            }
            // build 16: the top/sides switch must work at once, so every clip is grouped on its own in both layouts and
            // tick() lays them out by the setting in force (HudKit.portraitsPref, from the server or the switch)
            if (prefPortraits != "" && HudKit.portraitsPref == "") {
                HudKit.portraitsPref = prefPortraits;
            }
            HudKit.log("HUDPROBE team layout " + wantSides() + " (server " + (prefPortraits != "" ? prefPortraits : "-") + ")");
            for (var i:int = 0; i < n; i++) {
                addMate(i);
            }
        }

        private function addMate(i:int):void {
            var clip:MovieClip = host[prefix + i] as MovieClip;
            if (clip == null) {
                return;
            }
            var g:Object = HudKit.group(host, [prefix + i]);
            if (g == null) {
                return;
            }
            var bars:Object = null;
            if (!enemies && clip["mcHealthRes"] != null) {
                bars = HudKit.group(clip, ["mcHealthRes"]);
            }
            var bg:DisplayObject = clip["mcBg"] as DisplayObject;
            if (bg != null) {
                g.ra = HudKit.seen(bg, g.holder); // fit the framed portrait as drawn (not its bars, nor hidden parts)
            }
            var hr:Object = clip["mcHealthRes"];
            var tc:DisplayObject = hr != null ? hr["mcResTickContainer"] as DisplayObject : null;
            if (tc != null && tc.filters != null && tc.filters.length > 0) {
                tc.filters = []; // no glow on a layer the game redraws on every change (blocks: HudKit.resourceBlocks)
            }
            mates.push({group: g, clip: clip, bars: bars});
        }

        // The panel went from playing to spectating (or back) after it was hooked: the fifth portrait of the team, once,
        // and the server's ult seconds, which only a player gets
        private function followMode(spec:Boolean):void {
            if (enemies || watched) {
                return;
            }
            if (spec && clips.length == MATE_N) {
                clips.push(host[prefix + MATE_N] as MovieClip);
                addMate(MATE_N);
                if (rings != null) {
                    addBadge();
                }
            }
            if (spec) {
                if (told) {
                    told = false;
                    ults = {};
                }
                if (foes != null) {
                    foes.visible = false;
                }
            } else if (rings != null && !subscribed) {
                subscribe();
            }
        }

        // the portraits in this panel's row: a spectator's fifth one is not a player's
        private function rowN(spec:Boolean):int {
            return enemies || watched || spec ? mates.length : Math.min(mates.length, MATE_N);
        }

        private function tick():void {
            var busTeam:Object = HudKit.shared(stage);
            if (busTeam != null) {
                busTeam["hudTeamActive"] = true;
            }
            var spec:Boolean = HudKit.spectating(parent);
            if (enemies && spec) {
                return; // the game shows a spectator the other team in EnemyTeamPanelSpectator
            }
            if (watched && !spec) {
                return;
            }
            followMode(spec);
            var count:int = rowN(spec);
            var side:String = enemies ? "foe" : watched ? "watched" : "ally";
            try {
            for (var pi:int = 0; pi < mates.length && pi < 2; pi++) {
                var pc:Object = mates[pi].clip;
                HudKit.probe("team." + side + pi, pc as DisplayObject, true);
                if (pc["mcIcon"] != null) {
                    HudKit.probe("team." + side + pi + ".mcIcon", pc["mcIcon"] as DisplayObject, true);
                }
            }
            } catch (eP:Error) {
                HudKit.fail("team.probe", eP);
            }
            // the mock shows both teams' portraits; the panel starts hidden and the released client was seen not to show
            // it in a match (2026-12-22), so it is shown here, the game filling the portraits as it does (enemiesForce 0:
            // left to the game)
            try {
            if (enemies) {
                    var filled:Boolean = portraitsFilled();
                    for (var ci:int = 0; ci < clips.length && ci < 5; ci++) {
                        var cb:Object = clips[ci] != null ? clips[ci]["mcIcon"] : null;
                        var cl:Object = cb != null ? cb["mcIcon"] : null;
                        if (HudKit.iconUrl(cl) != "") {
                            foeUrls[ci] = HudKit.iconUrl(cl);
                        }
                    }
                    if (filled) {
                        enemyFilledAt = getTimer();
                    }
                    // Decade (2026-12-22): the enemies always show, the ally row's exact mirror. The game's own enemy panel
                    // is the row (its frames, cooldown buttons and respawn timer, as the allies'); the game fills its
                    // portraits only while an enemy is dead, so the ones it left empty get the scoreboard's portrait
                    // (boardUrls, read by the allies' instance). Off with "enemiesForce" -1.
                    for (var ti:int = 0; ti < clips.length && ti < 5; ti++) {
                        var tb:Object = clips[ti] != null ? clips[ti]["mcIcon"] : null;
                        var ttf:TextField = tb != null ? tb["mcTimeLeft"] as TextField : null;
                        HudKit.timerStyle(ttf);
                        foeTimes[ti] = ttf != null && ttf.visible && clips[ti].visible ? ttf.text : "";
                    }
                    foeTimesAt = getTimer();
                    var force:String = HudKit.str(cfg, "enemiesForce", "0");
                    if (HudKit.str(cfg, "enemyRow", "1") != "0" && force != "1") {
                        // our row (the allies' instance) stands for this panel, which the game showed only for the dead
                        if (host.visible) {
                            host.visible = false;
                        }
                    } else if (force == "1") {
                        for (var bi:int = 0; bi < clips.length && bi < 5; bi++) {
                            var bb:Object = clips[bi] != null ? clips[bi]["mcIcon"] : null;
                            var bl:Object = bb != null ? bb["mcIcon"] : null;
                            if (bl != null && bl.hasOwnProperty("url") && (bl["url"] == null || String(bl["url"]) == "") &&
                                boardUrls[bi] != "") {
                                bl["url"] = boardUrls[bi];
                            }
                        }
                        enemyPanelOn = boardUrls.join("") != "" || filled;
                        if (!host.visible && host.stage != null) {
                            host.visible = true;
                        }
                    }
                }
            } catch (eE:Error) {
                HudKit.fail("team.enemyPanel", eE);
            }
            try {
            // dead: the portrait goes dark under the game's respawn seconds (Decade, 2026-12-22), both rows. In the
                // build 9 match the portrait's mcTimeLeft showed only respawn seconds (no ult countdown came)
                if (frames % 10 == 0) {
                    for each (var dm:Object in mates) {
                        var btn:Object = dm.clip != null ? dm.clip["mcIcon"] : null;
                        var pic:DisplayObject = btn != null ? btn["mcIcon"] as DisplayObject : null;
                        var tl0:TextField = btn != null ? btn["mcTimeLeft"] as TextField : null;
                        HudKit.timerStyle(tl0);
                        if (!enemies && dm.clip != null && pic != null) {
                            var ck:Object = HudKit.CHUNKS[HudKit.classOf(HudKit.iconUrl(pic))];
                            var cn:int = ck != null ? int(ck) : 0;
                            HudKit.resourceBlocks(dm.clip["mcHealthRes"], cn, cn >= 10 ? 2 : 3);
                        }
                        var isDead:Boolean = tl0 != null && tl0.visible && Str.keep(tl0.text, Str.DIGITS) != "";
                        if (pic != null && dm.dead !== isDead) {
                            dm.dead = isDead;
                            pic.transform.colorTransform = isDead ? new ColorTransform(0.5, 0.5, 0.5, 1, 0, 0, 0, 0) :
                                new ColorTransform();
                        }
                    }
                }
            } catch (eD:Error) {
                HudKit.fail("team.dead", eD);
            }
            var W:Number = stage.stageWidth, H:Number = stage.stageHeight;
            var us:Number = HudKit.userScale(cfg);
            if (lastScaleSeen > 0 && Math.abs(us - lastScaleSeen) > 0.002) {
                topFix = 0;
            }
            lastScaleSeen = us;
            // build 22 (build 21 at 150%: allies grew 1.5 while the bar grew 1.25): the bar's own growth
            var s:Number = HudKit.screenScale(stage) * HudKit.hudFactor(us);
            if (all != null) {
                if (enemies) {
                    // the game puts the enemies at 86 * its scale; the allies' height is 110 * its scale + 82
                    var gs:Number = Math.min(Math.max(Math.min(W / 1920, H / 1080), 0.75), 1.2);
                    var dy:Number = (SIDE_Y1 * gs + SIDE_Y0) - 86 * gs;
                    var local:Number = dy / Math.max(0.01, all.holder.parent.transform.concatenatedMatrix.d);
                    if (Math.abs(all.holder.y - local) > 0.5) {
                        all.holder.y = local;
                    }
                } else {
                    // the scoreboard's portraits for the game's enemy panel (no overlay row in this layout)
                    if (rowAt == null) {
                        rowAt = {x0: 0, y: 0, pw: 60, ph: 64, gap: 1};
                    }
                    foeRow();
                    if (foes != null && foes.visible) {
                        foes.visible = false;
                    }
                }
                return;
            }
            var cs:Number = Math.min(W / 1920, H / 1080);
            // Match HudInfoPing's exact ScorePanel scale when published so crestL/crestR never drift at any HUD Scale
            var cus:Number = us > 1 ? Math.min(us, Math.max(1, (W * 0.5 - 14) / ((CREST_W * 0.5 + STRIP_W * HudKit.STRIP_K) * cs))) : us;
            if (busTeam != null && busTeam.hasOwnProperty("scoreScale")) {
                var bsc:Number = Number(busTeam["scoreScale"]);
                if (!isNaN(bsc) && bsc >= HudKit.SCALE_MIN && bsc <= HudKit.SCALE_MAX) {
                    cus = bsc;
                }
            }
            var crestK:Number = cus; // the crest follows the game's own HUD Scale (HudInfoPing), not ours
            var crestL:Number = W * 0.5 - CREST_W * cs * crestK * 0.5;
            var crestR:Number = W * 0.5 + CREST_W * cs * crestK * 0.5;
            // Decade (2026-12-22, after a match): portraits big enough to read the resource, the ult socket and its
            // seconds, larger than the mock's 60. Never under the top right strip (mock v5.27): when a row of five
            // does not fit between the crest and the strip, both rows drop just below the strip's band, where they
            // have the screen to its edge; past that they shrink, to 80% at most, then go to the screen sides
            var pw:Number = HudKit.num(cfg, "portraitPx", PORTRAIT_PX, 40, 120) * s;
            var room:Number = W - STRIP_W * HudKit.STRIP_K * cs * cus - STRIP_GAP * cs - crestR;
            // build 15: both rows on the allies' pitch (their frame is ALLY_K of the row size), so it decides the fit
            var need:Number = ROW_N * (pw * ALLY_K + GAP * s) + GAP * s;
            var sides:Boolean = false;
            var rowY:Number = 0;
            // Decade (build 11): the rows sit at the very top. A row of five that is too wide for the room between
            // the crest and the top right strip shrinks to fit it (both rows the same size); only below
            // TOP_MIN_PX on the screen do they go to the screen sides
            if (need > room) {
                pw *= room / need;
                // build 22 (Decade: at 150% the portraits vanished on the switch): never under the smallest readable
                // size, and never forced to the sides: the switch always does what it says. With no room left between
                // the crest and the strip (HUD Scale over about 115%) both rows drop just below the strip, where they
                // have the screen to its edge
                if (pw < TOP_MIN_PX * cs) {
                    var full:Number = pw * need / room;
                    if (room <= 0) {
                        full = HudKit.num(cfg, "portraitPx", PORTRAIT_PX, 40, 120) * s;
                    }
                    rowY = Math.round(STRIP_H * HudKit.STRIP_K * cs * cus + 4 * s);
                    pw = Math.max(TOP_MIN_PX * cs, Math.min(full * DROP_K, full * (W - crestR) / need));
                }
            }
            if (us < 1) {
                // the crest and the strip shrink with the HUD Scale, so the room between them grows: at 75% the row took
                // it all and stood half as large again as at 100%. A smaller HUD never has larger portraits than 100%
                var pw1:Number = HudKit.num(cfg, "portraitPx", PORTRAIT_PX, 40, 120) * cs;
                var room1:Number = W * 0.5 - (CREST_W * 0.5 + STRIP_W * HudKit.STRIP_K + STRIP_GAP) * cs;
                var need1:Number = ROW_N * (pw1 * ALLY_K + GAP * cs) + GAP * cs;
                pw = Math.min(pw, Math.max(TOP_MIN_PX * cs, pw1 * Math.min(1, room1 / need1)));
            }
            rowAtTop = rowY == 0;
            if (!rowAtTop) {
                topFix = 0;
            }
            if (rowAtTop) {
                rowY = topFix;
            }
            rowBase = rowY;
            if (!enemies && !watched && count > 0) {
                allyLeftX = crestL - count * (pw * ALLY_K + GAP * s);
            }
            if (wantSides()) {
                // build 22 (Decade: the side portraits a bit big, the top ones a bit small; both columns alike): the sides
                // take the top row's size, at most SIDE_K of the full one, and both columns end above the map
                sides = true;
                var pfull:Number = HudKit.num(cfg, "portraitPx", PORTRAIT_PX, 40, 120) * s;
                pw = Math.max(pfull * SIDE_MIN_K, Math.min(pw, pfull * SIDE_K));
                rowY = 0;
                if (HudKit.mapTop > 0) {
                    var sy0:Number = SIDE_Y1 * Math.min(Math.max(cs, 0.75), 1.2) + SIDE_Y0;
                    var sch:Number = pw * ALLY_K * 64 / 60;
                    var sneed:Number = 4 * (sch + 3 * s) + sch, sroom:Number = HudKit.mapTop - 4 * s - sy0;
                    if (sneed > sroom && sroom > 80) {
                        pw *= sroom / sneed;
                    }
                }
            }
            if (sides != sidesNow) {
                sidesNow = sides;
                HudKit.log("HUDPROBE team layout now " + (sides ? "sides" : "top") + (enemies ? " (enemy panel)" : " (allies)"));
                for each (var fc0:Object in foeCells) {
                    if (fc0 != null) {
                        fc0.key = "";
                    }
                }
            }
            if (!enemies && !watched) {
                try {
                    tameTarget();
                } catch (eT:Error) {
                    HudKit.fail("team.target", eT);
                }
            }
            if (!sides) {
                rowY = Math.max(rowY, tDrop);
            }
            var ph:Number = pw * 64 / 60;
            curPw = pw;
            var gs2:Number = Math.min(Math.max(cs, 0.75), 1.2);
            var y0:Number = SIDE_Y1 * gs2 + SIDE_Y0;
            // Lay out ally portraits FIRST so allyFw/allyFh/allyFx/allyFy reflect THIS frame's exact HUD scale
            // before enemy portraits (foeRow) are positioned — zero 1-tick size/Y flicker between the two rows.
            if (sides) {
                var spw:Number = pw * ALLY_K, sph:Number = ph * ALLY_K, edge:Number = windowEdge();
                for (var j:int = 0; j < count; j++) {
                    var mj:Object = mates[j];
                    var yj:Number = y0 + j * (sph + 3 * s);
                    // build 22 (Decade: the left column did not sit on the edge): flush, the frame's own margin taken off
                    var xj:Number = enemies ? W - spw - edge : watched ? W - spw + sideOff - edge : edge - sideOff;
                    if (j == 0) {
                        sideX0 = watched ? xj + spw : xj; // the column's outer edge
                    }
                    HudKit.fit(mj.group, new Rectangle(xj, yj, spw, sph));
                    barsIn(mj, xj, yj, spw, sph);
                }
                if (!enemies && !spec) {
                    var apwS:Number = pw * ALLY_K, aphS:Number = ph * ALLY_K;
                    var cwS:Number = allyFw > 0 ? allyFw : apwS * 0.8, chS:Number = allyFh > 0 ? allyFh : aphS;
                    var ex:Number = allyFx > -9999 ? W - Math.max(0, allyFx) - cwS : W - cwS;
                    var ey:Number = allyFy > -9999 ? allyFy : y0 + (aphS - chS) * 0.5;
                    var dn:Number = aphS + 3 * s;
                    if (HudKit.mapTop > 0) {
                        var sRoomE:Number = HudKit.mapTop - 4 * s - ey;
                        var sNeedE:Number = 4 * dn + chS;
                        if (sNeedE > sRoomE && sRoomE > 40) {
                            var fk:Number = sRoomE / sNeedE;
                            var right:Number = ex + cwS;
                            cwS = Math.round(cwS * fk);
                            chS = Math.round(chS * fk);
                            dn = dn * fk;
                            ex = right - cwS;
                        }
                    }
                    rowAt = {x0: ex, y: ey, pw: cwS, ph: chS, gap: 0, down: dn};
                    foeRow();
                }
                return;
            }
            var prevTopFix:Number = topFix;
            for (var i:int = 0; i < count; i++) {
                var m:Object = mates[i];
                var apw:Number = enemies ? pw : pw * ALLY_K, aph:Number = enemies ? ph : ph * ALLY_K;
                var x:Number = enemies || watched ? crestR + GAP * s + i * (apw + GAP * s) : crestL - (i + 1) * (apw + GAP * s);
                if (!enemies && !watched && i == count - 1) {
                    allyLeftX = x; // build 28: the leftmost ally, for the target frame
                }
                HudKit.fit(m.group, new Rectangle(x, rowY, apw, aph));
                barsIn(m, x, rowY, apw, aph);
            }
            // If barsIn adjusted topFix on mates[0], re-apply immediately in this same tick so there is zero vertical bounce
            if (!enemies && !watched && rowAtTop && tDrop == 0 && Math.abs(topFix - prevTopFix) > 0.25) {
                rowY = topFix;
                rowBase = rowY;
                for (var i2:int = 0; i2 < count; i2++) {
                    var m2:Object = mates[i2];
                    var apw2:Number = pw * ALLY_K, aph2:Number = ph * ALLY_K;
                    var x2:Number = crestL - (i2 + 1) * (apw2 + GAP * s);
                    HudKit.fit(m2.group, new Rectangle(x2, rowY, apw2, aph2));
                    barsIn(m2, x2, rowY, apw2, aph2);
                }
            }
            var apw0:Number = pw * ALLY_K, aph0:Number = ph * ALLY_K;
            var cw:Number = allyFw > 0 ? allyFw : apw0 * 0.8, ch:Number = allyFh > 0 ? allyFh : aph0;
            rowAt = {x0: crestR + GAP * s + (apw0 - cw) * 0.5, y: allyFy > -9999 ? allyFy : rowY + (aph0 - ch) * 0.5,
                pw: cw, ph: ch,
                gap: GAP * s + apw0 - cw};
            if (!enemies && !spec) {
                try {
                    foeRow();
                } catch (eF:Error) {
                    HudKit.fail("team.foeRow", eF);
                }
            }
        }

        // build 26 (Decade, build 25 at 150 %: the selected target's frame at the top left covered the ally portraits):
        // it is the game's own panel in HudInfoPing's wrap, which takes the full HUD Scale. Its inner clip is set so
        // the frame grows as our panels do (150 % = 1.2, not 1.5): wrap scale x inner = our growth. The wrap's scale
        // is HudInfoPing's alone, so this never compounds. Its top left corner stays where the game put it
        private var tWrap:DisplayObjectContainer = null;
        private var tSaid:String = "";
        private static var allyLeftX:Number = -99999;
        private var tLastSet:Number = 0;
        private var tResets:int = 0;
        private var rowBase:Number = 0; // the top row's own y, before a target frame moves it down
        private static var tDrop:Number = 0; // build 27: y the top row must start under while the target frame reaches it

        // build 28 (build 27: still the full 1.5 size): the game re-applies each panel's own scale every frame and
        // HudInfoPing sets the wrap's on every update (Amom's HudInfoPing.as, scaleHudPanel), so neither may be
        // touched. Our own sprite goes between the wrap and its parent instead, scaled so the frame grows as our
        // panels do; its anchor is 0,0, so nothing shifts. HudInfoPing only checks that the panel's parent is the
        // wrap, which stays true. When the wrap is gone from it, the sprite is taken out again
        private var tFit:Sprite = null;

        private function findTargetWrap():DisplayObjectContainer {
            var root1:DisplayObjectContainer = stage.numChildren > 0 ? stage.getChildAt(0) as DisplayObjectContainer : null;
            var hud:DisplayObjectContainer = root1 != null ? root1.getChildByName("hud") as DisplayObjectContainer : null;
            if (hud == null) {
                return null;
            }
            var w:DisplayObjectContainer = hud.getChildByName("__dgHudWrap_targetPanel") as DisplayObjectContainer;
            if (w == null) {
                var fit:DisplayObjectContainer = hud.getChildByName("__dgTargetFit") as DisplayObjectContainer;
                w = fit != null ? fit.getChildByName("__dgHudWrap_targetPanel") as DisplayObjectContainer : null;
            }
            return w;
        }

        private function untameTarget():void {
            if (tFit == null) {
                return;
            }
            var par:DisplayObjectContainer = tFit.parent;
            if (par != null) {
                var at:int = par.getChildIndex(tFit);
                while (tFit.numChildren > 0) {
                    par.addChildAt(tFit.getChildAt(0), at++);
                }
                par.removeChild(tFit);
            }
            tFit = null;
            HudKit.log("HUDPROBE target frame fit taken out");
        }

        private function tameTarget():void {
            if (tWrap == null || tWrap.stage == null) {
                tWrap = null;
                if (tFit != null) {
                    // back at 100 % (or at the match's end) HudInfoPing puts the panel itself where its wrap was, which
                    // is inside our sprite: out with it, or the panel would stay small
                    untameTarget();
                }
                tWrap = findTargetWrap();
                if (tWrap == null || tWrap.numChildren < 1) {
                    tWrap = null;
                    // HUD Scale 100 %: no wrap. A spectator's row has five portraits, so at 1920x1080 and below the
                    // watched player's frame reaches it here too (real game, 2026-12-26)
                    dropUnder(HudKit.spectating(parent) ? findTarget() : null);
                    return;
                }
            }
            var par:DisplayObjectContainer = tWrap.parent;
            if (par == null) {
                return;
            }
            if (tFit == null || tWrap.parent != tFit) {
                if (tFit != null) {
                    untameTarget();
                    par = tWrap.parent;
                }
                tFit = new Sprite();
                tFit.name = "__dgTargetFit";
                tFit.mouseEnabled = false; // it holds the game's own buttons: never noHit
                par.addChildAt(tFit, par.getChildIndex(tWrap));
                tFit.addChild(tWrap);
                HudKit.log("HUDPROBE target frame fit put in under " + par.name);
            }
            var us:Number = HudKit.userScale(cfg);
            var q:Number = Math.min(1, HudKit.screenScale(stage)); // the game's own panels stop growing at 1080p
            var k:Number = HudKit.hudFactor(us) / Math.max(0.5, us); // our growth over the wrap's full HUD Scale
            // with the allies in the top row the frame must end above the row where it reaches it: 420 x 60 at 100 %
            // (build 25 pictures). allyLeftX is the LEFTMOST ally (the first ally is the rightmost one)
            var fw:Number = 420 * q * us * k, fh:Number = 60 * q * us * k;
            if (!sidesNow && rowBase > 20 * q && allyLeftX > -9999 && fw > allyLeftX && fh > rowBase - 2) {
                var kc:Number = (rowBase - 2) / (60 * q * us);
                if (kc >= 0.85 / Math.max(0.5, us) * Math.min(1, us)) {
                    k = Math.min(k, kc);
                }
            }
            if (Math.abs(tFit.scaleX - k) > 0.005) {
                tFit.scaleX = tFit.scaleY = k;
            }
            // Only drop the portrait row if TargetPanel itself is genuinely visible on screen (never for hidden tWrap!)
            dropUnder(tWrap.visible ? tWrap.getChildAt(0) : null);
            var said:String = Math.round(tWrap.scaleX * 100) + "/" + Math.round(k * 100);
            if (said != tSaid && tWrap.visible) {
                tSaid = said;
                var b:Rectangle = tWrap.getBounds(stage);
                HudKit.log("HUDPROBE target frame wrap " + Math.round(tWrap.scaleX * 100) + "% fit " + Math.round(k * 100) +
                    "% at " + Math.round(b.x) + "," + Math.round(b.y) + " " + Math.round(b.width) + "x" + Math.round(b.height) +
                    " row left " + Math.round(allyLeftX) + " y " + Math.round(rowBase));
            }
        }

        // the row goes under the target's frame tp while that reaches the leftmost portrait (null: no frame shown)
        private function dropUnder(tp:DisplayObject):void {
            var drop:Number = 0;
            if (!sidesNow && tp != null && tp.visible && tp.alpha > 0.01 && allyLeftX > -9999) {
                var tbg:DisplayObject = (tp is DisplayObjectContainer) ? DisplayObjectContainer(tp).getChildByName("mcMainBg") : null;
                var tb:Rectangle;
                var tr:Number;
                var tm:Number;
                if (tbg != null && tbg.visible && tbg.alpha > 0.01) {
                    tb = tbg.getBounds(stage);
                    tr = tb.right;
                    tm = tb.bottom;
                } else {
                    tb = tp.getBounds(stage);
                    tr = tb.x + tb.width * 0.78;
                    tm = tb.y + tb.height * 0.8;
                }
                if (tb.width > 20 && tb.height > 20 && tr > allyLeftX + 4 && tm > rowBase + 4 && tm < stage.stageHeight * 0.3) {
                    drop = Math.round(tm + 2);
                }
            }
            if (Math.abs(drop - tDrop) > 1) {
                tDrop = drop;
                layoutAsk++;
                HudKit.log("HUDPROBE target frame " + (drop > 0 ? "reaches the ally row: row down to " + drop : "clear: row back up"));
            }
        }

        // the game's own TargetPanel, unwrapped
        private var tPanel:DisplayObject = null;
        private var tLookAt:int = -100000;

        private function findTarget():DisplayObject {
            // not on the screen: maybe the last match's, so look for one that is
            var on:Boolean = tPanel != null && tPanel.stage != null && tPanel.visible && tPanel.alpha > 0.01;
            if (!on && getTimer() - tLookAt >= 1000) {
                tLookAt = getTimer();
                tPanel = null;
                for each (var t:DisplayObject in HudKit.findAllByChildren(stage, ["mcItem0", "mcSpell0", "mcHealthRes"], 8,
                        [], 4)) {
                    if (tPanel == null || t.visible && t.alpha > 0.01) {
                        tPanel = t;
                    }
                }
            }
            return tPanel != null && tPanel.stage != null ? tPanel : null;
        }

        // A teammate's health and resource bars inside the frame's bottom band, under the portrait (mock v5.27), where
        // the old frame had its empty strip: the frame (mcBg, 53 x 57 in the art) holds the portrait in its top 45.
        private function barsIn(m:Object, x:Number, y:Number, pw:Number, ph:Number):void {
            growLevel(m.clip);
            if (m.bars == null) {
                return;
            }
            // build 17 (Decade): the bars didn't fit the frame's slots, and the resourceless placeholder didn't match.
            // The frame's own place on the screen (mcBg: the game's art, nothing of ours in it) and the art's measured
            // slots: HP and resource together over both slots, evenly
            var bg:DisplayObject = m.clip != null ? m.clip["mcBg"] as DisplayObject : null;
            var fb:Rectangle;
            if (bg != null && bg.stage != null) {
                fb = bg.getBounds(bg.stage);
            } else {
                var ra:Rectangle = m.group.ra;
                var k:Number = Math.min(pw / ra.width, ph / ra.height);
                fb = new Rectangle(x + (pw - ra.width * k) * 0.5, y + (ph - ra.height * k) * 0.5, ra.width * k, ra.height * k);
            }
            if (fb.width < 4 || fb.height < 4) {
                return;
            }
            // build 18: the enemies came out 6% small (body 62 against 66, face 47 against 50): mcBg's bounds aren't
            // the art's. The ally's face (the game's portrait loader, no art of ours in it) gives the art's scale
            var ico:Object = m.clip != null ? m.clip["mcIcon"] : null;
            var face:DisplayObject = ico != null ? ico["mcIcon"] as DisplayObject : null;
            var ak:Number = 0;
            if (face != null && face.stage != null) {
                var frc:Rectangle = face.getBounds(face.stage);
                if (frc.width > fb.width * 0.4 && frc.width < fb.width * 0.95) {
                    ak = frc.width / HudKit.TEAM_FACE_PX;
                    allyFaceX = frc.x;
                    allyFaceY = frc.y;
                }
            }
            if (ak <= 0) {
                ak = fb.width * ENEMY_FIX / HudKit.TEAM_FRAME.width;
                allyFaceX = -1;
            }
            allyFw = HudKit.TEAM_FRAME.width * ak;
            allyFh = HudKit.TEAM_FRAME.height * ak;
            if (m == mates[0]) {
                // the first ally frame's art place (from its face when known): the enemies mirror it
                allyFx = allyFaceX >= 0 ? allyFaceX - HudKit.TEAM_FACE[0] * allyFw : fb.x;
                if (watched && allyFaceX >= 0) {
                    // the game's frame for the second team is the first one mirrored: from the face's right edge
                    allyFx = allyFaceX + HudKit.TEAM_FACE_PX * ak - (1 - HudKit.TEAM_FACE[0]) * allyFw;
                }
                allyFy = allyFaceX >= 0 ? allyFaceY - HudKit.TEAM_FACE[1] * allyFh : fb.y;
                // build 26 (build 25 log: both rows at y -5 at the smaller HUD Scale, 5 px cut): the top row is moved
                // down by what its frame stands over the screen's top, so the frame sits flush at 0
                if (!sidesNow && rowAtTop && tDrop == 0 && !watched) {
                    if (allyFy < -0.5) {
                        topFix = Math.min(40, topFix - allyFy);
                        layoutAsk++;
                    } else if (allyFy > 0.5 && topFix > 0) {
                        topFix = Math.max(0, topFix - allyFy);
                        layoutAsk++;
                    }
                }
                if (sidesNow && !enemies) {
                    var off:Number = Math.max(0, Math.min(allyFw * 0.3, watched ? sideX0 - allyFx - allyFw : allyFx - sideX0));
                    if (Math.abs(off - sideOff) > 0.5) {
                        sideOff = Math.round(off * 2) / 2;
                    }
                }
            }
            var tb:Array = HudKit.TEAM_BARS;
            // the slots from the art's place (allyFx/Fy for this ally: its face when known)
            var sx:Number = (allyFaceX >= 0 ? allyFaceX : fb.x + fb.width * tb[0]);
            var sy:Number = (allyFaceX >= 0 ? allyFaceY - HudKit.TEAM_FACE[1] * allyFh : fb.y) + allyFh * tb[1];
            var sw:Number = allyFw * tb[2], sh:Number = allyFh * tb[3];
            // build 18: the bars' drawn part started 4 of 50 px right of the slot (their bounds hold a margin)
            HudKit.fit(m.bars, new Rectangle(sx - sw * BAR_LEAD, sy, sw * (1 + BAR_LEAD), sh), true);
        }

        // In a window the game draws its own frame along the picture's edges (WindowBorder, never in full screen), unscaled.
        // The side columns stand inside it: they lay half over it until 2027-01-02
        private static const WINDOW_EDGE:Number = 6;
        private var edgeNow:Number = 0, edgeAt:int = -100000;

        private function windowEdge():Number {
            if (getTimer() - edgeAt >= 1000) {
                edgeAt = getTimer();
                try {
                    edgeNow = ExternalInterface.call("MaxisWindowBorder.IsWindowedMode") === true ? WINDOW_EDGE : 0;
                } catch (err:Error) {
                    edgeNow = 0;
                }
            }
            return edgeNow;
        }

        // ---- ult seconds ----

        private function hookUlts():void {
            rings = new Sprite();
            HudKit.noHit(rings);
            rings.mouseEnabled = false;
            host.addChild(rings);
            for (var i:int = 0; i < clips.length; i++) {
                addBadge();
            }
            if (!watched && !HudKit.spectating(parent)) {
                subscribe();
            }
        }

        private function addBadge():void {
            var t:TextField = HudKit.textLike(firstText(host), 15, ULT_TEXT_RGB, "center");
            t.visible = false;
            host.addChild(t);
            badges.push(t);
        }

        private var subscribed:Boolean = false;

        private function subscribe():void {
            subscribed = true;
            var side:String = enemies ? "enemies" : "allies";
            var events:Object = {};
            events["hud." + side] = onUlts;
            HudKit.listen(side, function ():void {
                HudKit.call("hud.subscribe", {panel: side});
            }, events);
        }

        // what comes over the channel is checked before use: slots in range, numbers sane
        private function onUlts(d:Object):void {
            var list:Array = d != null ? (enemies ? d.enemies : d.mates) as Array : null;
            if (list == null || HudKit.spectating(parent)) {
                return;
            }
            var now:int = getTimer();
            for (var i:int = 0; i < list.length && i < 8; i++) {
                var u:Object = list[i];
                if (u == null || !(u.slot is Number) || int(u.slot) < 0 || int(u.slot) >= clips.length) {
                    continue;
                }
                var left:Number = Number(u.left), max:Number = Number(u.max);
                if (isNaN(left) || left < -1 || left > 600) {
                    continue;
                }
                told = true;
                ults[int(u.slot)] = {left: left, max: isNaN(max) || max < 1 || max > 600 ? 0 : max, at: now};
            }
        }

        private function ultFrame():void {
            if (frames % ULT_EVERY != 0) {
                return;
            }
            if (!told) {
                readNative();
            }
            // the seconds grow with the portrait (ultPx is for the mock's 60 px portrait)
            var px:Number = HudKit.num(cfg, "ultPx", 15, 10, 24) * (curPw > 0 ? curPw / 60 : Math.min(HudKit.screenScale(stage), 1) *
                HudKit.userScale(cfg));
            var g:flash.display.Graphics = rings.graphics;
            g.clear();
            var now:int = getTimer();
            for (var i:int = 0; i < clips.length; i++) {
                var clip:MovieClip = clips[i];
                var t:TextField = badges[i];
                var u:Object = ults[i];
                if (clip == null || u == null || !clip.visible || !host.visible || host.stage == null) {
                    t.visible = false;
                    continue;
                }
                var left:Number = u.left < 0 ? -1 : Math.max(0, u.left - (now - u.at) / 1000);
                var spot:Rectangle = socket(clip);
                if (spot == null) {
                    t.visible = false;
                    continue;
                }
                var c:Point = rings.globalToLocal(new Point(spot.x + spot.width * 0.5, spot.y + spot.height * 0.5));
                var edge:Point = rings.globalToLocal(new Point(spot.right, spot.y + spot.height * 0.5));
                var r:Number = Math.max(2, edge.x - c.x);
                if (left == 0) {
                    t.visible = false;
                    if (!enemies) {
                        // ready: a small gold mark, no glow (Decade)
                        g.beginFill(ULT_RING_RGB, 1);
                        g.drawCircle(c.x + r * 0.62, c.y - r * 0.62, Math.max(1.5, r * 0.28));
                        g.endFill();
                    }
                    continue;
                }
                if (left > 0 && u.max > 0) {
                    arc(g, c.x, c.y, r, 1 - Math.min(1, left / u.max), Math.max(1, r * 0.16));
                }
                var w:Number = px * 2.4, h:Number = px * 1.3;
                HudKit.textAt(t, new Rectangle(spot.x + spot.width * 0.5 - w * 0.5, spot.bottom - h * 0.35, w, h), px,
                    "center");
                t.textColor = left < 0 ? ULT_UNSEEN_RGB : ULT_TEXT_RGB;
                HudKit.setText(t, left < 0 ? "?" : String(Math.ceil(left)));
                if (!t.visible) {
                    t.visible = true;
                }
            }
        }

        // What the game shows on the portraits: the cooldown button's seconds (mcIcon.mcTimeLeft) while the ult
        // recharges, the ready mark (mcUltOn) when it's ready. max: the longest seconds seen in that cooldown.
        // The allies' ult seconds as HudInfoPing has them: each teammate's client sends its own R and battle spell
        // cooldowns to the team chat (~DS, checkOwnCooldownSync) and HudInfoPing keeps them on the stage's shared bus
        // (HudKit.allyRecord). The portrait's own mcTimeLeft shows the respawn seconds (seen in a 1.1.8 match), so it
        // is not read here. Bots and players without HudInfoPing send nothing: no seconds, the ready mark only.
        private function readNative():void {
            var now:int = getTimer();
            var spec:Boolean = HudKit.spectating(parent); // the seconds come over the team chat: a player's only
            for (var i:int = 0; i < clips.length; i++) {
                var clip:MovieClip = clips[i];
                if (clip == null || enemies) {
                    continue;
                }
                var btn:Object = clip["mcIcon"];
                var pic:Object = btn != null ? btn["mcIcon"] : null;
                var url:String = HudKit.iconUrl(pic);
                var rec:Object = spec ? null : HudKit.allyRecord(stage, url);
                var on:DisplayObject = clip["mcUltOn"] as DisplayObject;
                var n:Object = native[i];
                var r:Number = rec != null ? Number(rec.r) : NaN;
                var secs:Number = r > 0 ? Math.ceil(r - (now - Number(rec.atMs)) / 1000) : r;
                if (secs > 0) {
                    if (n == null || secs > n.max + 1) {
                        n = native[i] = {max: secs};
                    }
                    ults[i] = {left: secs, max: n.max, at: now};
                } else if (secs == 0 || (on != null && on.visible && on.alpha > 0.05)) {
                    ults[i] = {left: 0, max: n != null ? n.max : 0, at: now};
                    delete native[i];
                } else {
                    delete ults[i];
                }
            }
        }

        // the enemies' instance: does the game fill any portrait (its IconLoader has a texture)?
        private function portraitsFilled():Boolean {
            for each (var clip:MovieClip in clips) {
                var btn:Object = clip != null ? clip["mcIcon"] : null;
                var ld:Object = btn != null ? btn["mcIcon"] : null;
                if (HudKit.iconUrl(ld) != "") {
                    return true;
                }
            }
            return false;
        }

        // ---- a match without teammates ----
        // The game hides the allies' panel for a player who has no teammates, and our enemy row is on that panel, so a
        // one against one showed no enemy portrait. There the row stands beside the panel instead, without its empty
        // cells, and goes with the ability bar when the game puts the HUD away. The panel itself stays the game's.
        private static const SOLO_MS:int = 3000; // hidden this long beside a visible bar; at a match's start both come in
        private var solo:Boolean = false;
        private var soloSince:int = -1;

        private function soloFrame():void {
            if (host.visible || HudKit.spectating(parent)) {
                soloOff();
                return;
            }
            var bar:Boolean = HudKit.onScreen(HudKit.barHost);
            if (!solo) {
                if (!bar || foes == null) {
                    soloSince = -1;
                    return;
                }
                if (soloSince < 0) {
                    soloSince = getTimer();
                }
                if (getTimer() - soloSince < SOLO_MS) {
                    return;
                }
                solo = true;
                layoutAsk++;
                HudKit.hidesToo(foes);
                HudKit.log("HUDPROBE team: no teammates, the enemy row stands beside the panel");
            }
            if (foes == null) {
                return;
            }
            var at:DisplayObject = host;
            while (at.parent != null && String(at.parent.name).indexOf(HudKit.WRAP) == 0) {
                at = at.parent; // HudInfoPing's scaling sprite: it is taken away with all it holds
            }
            if (at.parent != null && foes.parent != at.parent) {
                at.parent.addChildAt(foes, at.parent.getChildIndex(at) + 1);
                reseated();
            }
            foes.visible = bar;
        }

        private function soloOff():void {
            soloSince = -1;
            if (!solo) {
                return;
            }
            solo = false;
            layoutAsk++;
            if (foes != null && foes.parent != host) {
                host.addChild(foes);
                reseated();
            }
        }

        // at once: foeRow can wait up to two seconds for the scoreboard
        private function reseated():void {
            HudKit.pin(foes, new Point(0, 0));
            for each (var c:Object in foeCells) {
                c.sp.visible = !solo || c.url != "";
            }
        }

        // ---- the enemy row from the scoreboard (allies' instance) ----

        private function foeRow():void {
            var on:Boolean = HudKit.str(cfg, "enemyRow", "1") != "0" && rowAt != null && host.stage != null;
            if (!on) {
                foeLive = false;
                if (foes != null) {
                    foes.visible = false;
                }
                return;
            }
            if (board == null || board.stage == null) {
                board = null;
                if (getTimer() - boardLookAt < 2000) {
                    return;
                }
                boardLookAt = getTimer();
                board = findBoard(stage, 0);
                if (HudKit.str(cfg, "debug", "0") == "1") {
                    HudKit.log("HUDPROBE foes board=" + (board != null ? (board as DisplayObject).name + " in " +
                        ((board as DisplayObject).parent != null ? (board as DisplayObject).parent.name : "-") : "none") +
                        " me=" + HudKit.localName() + " cached=" + foeUrls.join("|"));
                }
            }
            // Decade (build 11): the enemy row always shows, five framed boxes beside the crest, flush at the top, our
            // own sprite on the allies' panel; the portraits come in as the scoreboard (or the enemy panel) has them
            if (foes == null) {
                foes = new Sprite();
                foes.mouseEnabled = false; // its cells take the clicks (each its own hit box)
                foes.mouseChildren = true;
                host.addChild(foes);
                pingsOn();
            }
            foes.visible = !solo || HudKit.onScreen(HudKit.barHost);
            HudKit.pin(foes, new Point(0, 0));
            if (foeSide == "" || frames % 60 == 0) {
                foeSide = enemySide();
            }
            var model:TextField = firstText(host);
            var shown:int = 0;
            matchSlots();
            for (var i:int = 0; i < 5; i++) {
                var row:Object = board != null ? board[foeSide + i] : null;
                var cell:Object = foeCells[i];
                if (cell == null) {
                    cell = foeCells[i] = {sp: new Sprite(), pic: new Sprite(), url: "", veil: new Sprite(), frame: new Sprite(), frameKey: "", lvl: new Sprite(), lvlText: HudKit.textLike(model, 9, LVL_RGB, "center"),
                        bars: new Sprite(), statKey: "",
                        time: HudKit.textLike(model, 15, ULT_TEXT_RGB, "center"), key: "",
                        ult: new Sprite(), ultText: HudKit.textLike(model, 9, ULT_TEXT_RGB, "center")};
                    for each (var nh:DisplayObject in [cell.frame, cell.pic, cell.lvl, cell.lvlText, cell.bars, cell.veil, cell.time, cell.ult, cell.ultText]) {
                        HudKit.noHit(nh);
                    }
                    // the cell's own opaque frame is its hit box: a click on an enemy portrait stays on the HUD (no
                    // move order under it) and the Ctrl/Alt ping is sure to reach the stage listener
                    (cell.sp as Sprite).name = "__dgFoe"; // HudInfoPing leaves a click on it to onPingDown
                    (cell.sp as Sprite).mouseEnabled = true;
                    (cell.sp as Sprite).mouseChildren = false;
                    // build 18: the frame art's face is opaque, so it went over the portrait: the frame first, then
                    // the picture, as the game draws the allies (mcBg under mcIcon)
                    cell.sp.addChild(cell.frame);
                    cell.sp.addChild(cell.pic);
                    cell.sp.addChild(cell.lvl);
                    cell.sp.addChild(cell.lvlText);
                    cell.sp.addChild(cell.bars);
                    cell.sp.addChild(cell.veil);
                    cell.sp.addChild(cell.time);
                    cell.sp.addChild(cell.ult);
                    cell.ult.addChild(cell.ultText);
                    // build 20 (Decade: "?" on every enemy ult): no enemy ult data reaches the HUD, so the socket stays
                    // empty rather than showing a mark that means nothing
                    HudKit.setText(cell.ultText, "");
                    foes.addChild(cell.sp);
                }
                var player:Object = row != null ? row["mcPlayer"] : null;
                var icon:Object = player != null ? player["mcIcon"] : null;
                var url:String = HudKit.iconUrl(icon);
                if (board != null) {
                    boardUrls[i] = url;
                }
                try {
                    foeStats(cell, i, row);
                } catch (eS:Error) {
                    HudKit.fail("team.foeStats", eS);
                }
                if (url == "" && foeUrls[foeSlots[i]] != null) {
                    url = foeUrls[foeSlots[i]]; // the enemy panel's portrait, kept from when the game last showed it
                }
                cell.sp.visible = !solo || url != "";
                shown++;
                var down:Boolean = rowAt.down != null;
                var x:Number = down ? rowAt.x0 : rowAt.x0 + i * (rowAt.pw + rowAt.gap), pw:Number = rowAt.pw, ph:Number = rowAt.ph;
                var cy:Number = down ? rowAt.y + i * Number(rowAt.down) : rowAt.y;
                var key:String = url + "|" + Math.round(x) + "|" + Math.round(pw) + "|" + Math.round(ph) + "|" + Math.round(cy);
                if (cell.key != key) {
                    cell.key = key;
                    cell.sp.x = x;
                    cell.sp.y = cy;
                    drawFoe(cell, url, pw, ph);
                    probeFoe(cell, "placed");
                }
                var tt:String = foeSecs(i, player);
                var dead:Boolean = Str.keep(tt, Str.DIGITS) != "";
                cell.veil.visible = dead;
                cell.time.visible = dead;
                HudKit.timerStyle(cell.time);
                if (dead && cell.time.text != tt) {
                    HudKit.setText(cell.time, tt);
                }
            }
            foeLive = shown > 0;
        }

        // ---- Ctrl / Alt click on an enemy portrait: the team ping HudInfoPing sends for the game's enemy panel ----
        // (Amom, client_ui/hudping: "~DP|RP|<clock>|<Shaper>|Alive|E_OK" or "...|Respawning in Ns|E_DEAD"). Our row
        // stands for that panel, which is hidden, so his check of it can't fire; this sends the same text. A plain click
        // goes through to the game untouched.
        private static const PING_PREFIX:String = "~DP|";
        private static const PING_GAP_MS:int = 700;
        // HudInfoPing's own limit, kept here too (ours don't count towards his): 6 in 5 s, then 5 s quiet
        private static const SPAM_WINDOW_MS:int = 5000, SPAM_BURST:int = 6, SPAM_LOCK_MS:int = 5000;
        private var pingTimes:Array = [];
        private var pingLockUntil:int = 0;
        private var pingStage:Stage = null;
        private var pingAt:int = -100000;
        private var swallowUntil:int = 0;

        private function pingsOn():void {
            if (pingStage != null || stage == null) {
                return;
            }
            pingStage = stage;
            // just under HudInfoPing's own listener (999999), so his handling comes first
            pingStage.addEventListener(MouseEvent.MOUSE_DOWN, onPingDown, true, 999990, false);
            pingStage.addEventListener(MouseEvent.CLICK, onPingClick, true, 999990, false);
            // and in the bubble phase: when the stage itself is the target, capture listeners are skipped (as
            // HudInfoPing; the same event is handled once)
            pingStage.addEventListener(MouseEvent.MOUSE_DOWN, onPingDown, false, 999990, false);
            pingStage.addEventListener(MouseEvent.CLICK, onPingClick, false, 999990, false);
        }

        private function pingsOff():void {
            if (pingStage != null) {
                pingStage.removeEventListener(MouseEvent.MOUSE_DOWN, onPingDown, true);
                pingStage.removeEventListener(MouseEvent.CLICK, onPingClick, true);
                pingStage.removeEventListener(MouseEvent.MOUSE_DOWN, onPingDown, false);
                pingStage.removeEventListener(MouseEvent.CLICK, onPingClick, false);
                pingStage = null;
            }
        }

        private function onPingClick(e:MouseEvent):void {
            if (getTimer() <= swallowUntil) {
                e.stopImmediatePropagation();
                e.preventDefault();
            }
        }

        private var lastDown:MouseEvent = null;

        private function onPingDown(e:MouseEvent):void {
            if (e == lastDown) {
                return;
            }
            lastDown = e;
            try {
                if (!(e.ctrlKey || e.altKey) || foes == null || !foes.visible || foes.stage == null) {
                    return;
                }
                if (HudKit.spectating(parent)) {
                    return;
                }
                if (pingStage.focus is TextField && TextField(pingStage.focus).type == "input") {
                    return;
                }
                if (e.hasOwnProperty("buttonIdx") && e["buttonIdx"] != 0) {
                    return;
                }
                for (var i:int = 0; i < foeCells.length; i++) {
                    var cell:Object = foeCells[i];
                    if (cell == null || !cell.sp.visible) {
                        continue;
                    }
                    // the cell's own size, never its bounds: its frame is a masked cut of an atlas, and bounds count the
                    // whole atlas, so Alt+click on the ground far below the portraits sent "enemy alive" (2026-12-26)
                    var at:Point = (cell.sp as Sprite).globalToLocal(new Point(e.stageX, e.stageY));
                    if (!(at.x >= 0 && at.x <= cell.pw && at.y >= 0 && at.y <= cell.ph)) {
                        continue;
                    }
                    swallowUntil = getTimer() + 350;
                    e.stopImmediatePropagation();
                    e.preventDefault();
                    var now:int = getTimer();
                    if (now - pingAt < PING_GAP_MS || now < pingLockUntil) {
                        return;
                    }
                    var fresh:Array = [];
                    for each (var t:int in pingTimes) {
                        if (now - t < SPAM_WINDOW_MS) {
                            fresh.push(t);
                        }
                    }
                    pingTimes = fresh;
                    if (pingTimes.length >= SPAM_BURST) {
                        pingLockUntil = now + SPAM_LOCK_MS;
                        return;
                    }
                    pingTimes.push(now);
                    pingAt = now;
                    var name:String = shaperOf(String(cell.url));
                    var clock:String = HudKit.clockText != null ? clean(HudKit.clockText.text) : "";
                    if (clock.indexOf(":") <= 0) {
                        clock = "";
                    }
                    // Check if click landed on Enemy Level badge -> ping Level (E_LVL)
                    var lvlStr:String = cell.lvl != null && cell.lvl.visible ? Str.keep(cell.lvlText.text, Str.DIGITS) : "";
                    if (lvlStr != "" && int(lvlStr) > 0 && cell.lvlRect != null) {
                        var lp:Point = (cell.sp as Sprite).globalToLocal(new Point(e.stageX, e.stageY));
                        var lr:Rectangle = cell.lvlRect as Rectangle;
                        if (lp.x >= lr.x - 4 && lp.x <= lr.right + 4 && lp.y >= lr.y - 4 && lp.y <= lr.bottom + 4) {
                            ExternalInterface.call("MaxisChat.EXSendMessageToTeam",
                                PING_PREFIX + "RP|" + clock + "|" + clean(name) + "|" + String(int(lvlStr)) + "|E_LVL");
                            return;
                        }
                    }
                    // the last ten seconds have a decimal ("8.1"): without its point that came out as "81s"
                    var left:Number = cell.time.visible ? Number(Str.keep(cell.time.text, Str.DIGITS + ".")) : 0;
                    var wire:String = PING_PREFIX + "RP|" + clock + "|" + clean(name) + "|" +
                        (left > 0 ? "Respawning in " + int(Math.ceil(left)) + "s|E_DEAD" : "Alive|E_OK");
                    ExternalInterface.call("MaxisChat.EXSendMessageToTeam", wire);
                    return;
                }
            } catch (err:Error) {
                HudKit.fail("team.ping", err);
            }
        }

        // the Shaper's display name from a portrait path (heroes/<folder>/...), as HudInfoPing's SHAPER_MAP; "Shaper"
        // when it can't tell
        private static function shaperOf(url:String):String {
            var low:String = url.toLowerCase();
            var hi:int = low.indexOf("heroes/");
            if (hi >= 0) {
                var rest:String = low.substring(hi + 7);
                var sl:int = rest.indexOf("/");
                var n:Object = HudKit.SHAPER_NAMES[sl > 0 ? rest.substring(0, sl) : rest];
                if (n != null) {
                    return String(n);
                }
            }
            return "Shaper";
        }

        // HudInfoPing's sanitizeField without a RegExp: | < > and line breaks become spaces
        private static function clean(s:String):String {
            var out:String = "";
            for (var i:int = 0; s != null && i < s.length; i++) {
                var c:String = s.charAt(i);
                out += c == "|" || c == "<" || c == ">" || c == "\r" || c == "\n" ? " " : c;
            }
            return out;
        }

        // a cell: the portrait frame (dark rim, grey edge), the portrait inside it, the veil and the seconds
        private function drawFoe(cell:Object, url:String, pw:Number, ph:Number):void {
            cell.pw = pw;
            cell.ph = ph;
            var g:flash.display.Graphics = cell.sp.graphics;
            g.clear();
            // build 17 (Decade): the allies' own frame art (HudKit.TEAM_FRAME), at the allies' frame size, the face, the
            // empty bar slots and the socket where the art has them. The game has no enemy level, health or resource:
            // the slots stay empty. The opaque fill under the face is the cell's click area (its own hit box)
            var fa:Array = HudKit.TEAM_FACE;
            // build 19: on the sides the frame is mirrored, the socket on the inner side, so the frame itself can sit
            // as close to the right edge as the allies' does to the left one
            var flip:Boolean = wantSides();
            var side:Number = Math.round(pw * fa[2]);
            var inset:Number = flip ? Math.round(pw - pw * fa[0] - side) : Math.round(pw * fa[0]);
            var top:Number = Math.round(ph * fa[1]);
            // the whole cell takes the click, also the frame and the bars' strip (their art takes none), so an Alt+click
            // there doesn't ping the ground behind
            g.beginFill(0, 0.01);
            g.drawRect(0, 0, pw, ph);
            g.endFill();
            g.beginFill(HudKit.SLOT_FILL_RGB);
            g.drawRect(inset, top, side, Math.round(ph * fa[3]));
            g.endFill();
            // the level corner, empty (no enemy level from the game): cell.lvl, over the picture
            var fkey:String = Math.round(pw) + "x" + Math.round(ph) + (flip ? "m" : "");
            if (cell.frameKey != fkey) {
                cell.frameKey = fkey;
                HudKit.dropArt(cell.frame);
                cell.frame.addChild(HudKit.piece(HudKit.ATLAS_TEAM, HudKit.TEAM_FRAME, pw, ph));
                cell.frame.scaleX = flip ? -1 : 1;
                cell.frame.x = flip ? Math.round(pw) : 0;
            }
            if (cell.url != url) {
                cell.url = url;
                while (cell.pic.numChildren > 0) {
                    var old:Loader = cell.pic.removeChildAt(0) as Loader;
                    if (old != null) {
                        try {
                            old.unload();
                        } catch (eu:Error) {
                        }
                    }
                }
                if (url != "") {
                    var ld:Loader = HudKit.keep(new Loader());
                    HudKit.noHit(ld);
                    var probeCell:Object = cell;
                    ld.contentLoaderInfo.addEventListener(Event.COMPLETE, function (e:Event):void {
                        fitPic(ld, side);
                        probeFoe(probeCell, "loaded");
                    });
                    cell.pic.addChild(ld);
                    try {
                        ld.load(new URLRequest("img://" + url));
                    } catch (err:Error) {
                    }
                }
                probeFoe(cell, "set");
            }
            cell.pic.x = inset;
            cell.pic.y = top;
            if (cell.pic.numChildren > 0) {
                fitPic(cell.pic.getChildAt(0), side);
            }
            var lg:flash.display.Graphics = cell.lvl.graphics;
            lg.clear();
            // the allies' level box, measured at 2560x1440: 23 x 15 on a face of 50, 2 past the face's right edge
            // (the old box, 15 wide, cut two digits at the right)
            var lw:Number = Math.round(side * 0.46), lh:Number = Math.round(side * 0.3);
            cell.flip = flip;
            cell.lvlRect = new Rectangle(inset + side + Math.round(side * 0.04) - lw, top + side - lh, lw, lh);
            cell.lvlPx = side * 0.235; // the allies' digit height
            cell.statKey = "";
            lg.beginFill(0x07090A);
            lg.drawRect(cell.lvlRect.x, cell.lvlRect.y, lw, lh);
            lg.endFill();
            var v:flash.display.Graphics = cell.veil.graphics;
            v.clear();
            v.beginFill(0x000000, 0.4); // Decade (build 13): the dead looked too dark
            v.drawRect(inset, top, side, side);
            v.endFill();
            HudKit.textAt(cell.time, new Rectangle(cell.sp.x + inset, cell.sp.y + top + side * 0.25, side, side * 0.5),
                side * 0.3, "center");
            // the ult socket, top right as on the allies' frames (Decade, build 11: enemy portraits had none). The
            // game sends no enemy ult state; until the match server reports casts we have seen, it shows "?"
            var so:Array = HudKit.TEAM_SOCKET;
            var r:Number = Math.max(4, pw * so[2]);
            cell.ult.graphics.clear();
            cell.ult.x = flip ? pw - pw * so[0] : pw * so[0];
            cell.ult.y = ph * so[1];
            HudKit.textAt(cell.ultText, new Rectangle(cell.sp.x + cell.ult.x - r * 1.2, cell.sp.y + cell.ult.y - r * 1.1, r * 2.4,
                r * 2.2), r * 1.5, "center");
        }

        // test builds: one line per enemy cell when its picture is set and when it has loaded, beside the first
        // ally's frame, so sizes can be compared from the log (bounds of the face fill only: never of our Loaders)
        private function probeFoe(cell:Object, what:String):void {
            try {
                var pic:DisplayObject = cell.pic.numChildren > 0 ? cell.pic.getChildAt(0) : null;
                var ps:String = pic != null ? Math.round(pic.width) + "x" + Math.round(pic.height) : "none";
                HudKit.log("HUDPROBE foe" + foes.getChildIndex(cell.sp) + " " + what + " url=" + cell.url + " pic=" + ps
                    + " body=" + Math.round(cell.sp.x) + "," + Math.round(cell.sp.y) + "," + Math.round(cell.pw) + "x"
                    + Math.round(cell.ph) + " ally0=" + Math.round(allyFx) + "," + Math.round(allyFy) + ","
                    + Math.round(allyFw) + "x" + Math.round(allyFh) + " face=" + Math.round(allyFaceX) + ","
                    + Math.round(allyFaceY));
            } catch (e:Error) {
            }
        }

        // build 20: enemy level, health and resource as the player already sees them. The level is on the scoreboard
        // (each row's mcLevel, the Tab screen). Health and resource come from the game's bars over the Shapers
        // (maxis.Hud.PlayerBar in this movie: txtName, txtLevel, mcFullBar over mcEmptyBar, mcResFull over
        // mcResEmpty), matched by name: only Shapers on the player's screen have a shown bar, so nothing fogged
        // leaks. While an enemy's bar is hidden the last values stay, dimmed. Found every 2 s, read on layout.
        // Whether those bars are reachable from here is unproven: the first lines of each are logged.
        private static const LVL_RGB:uint = 0xF2E6C8;
        private static var allyLvlRgb:uint = 0xF5C542;
        private static var allyLvlModel:flash.text.TextField = null; // until an ally's level digits are read (build 21 pictures)
        private static const FOE_HP_RGB:uint = 0xC90E09; // build 22: the red team's colour (score text)
        private static const FOE_RES_RGB:uint = 0x3C8FD8;
        private static const BAR_NAMES:Array = ["txtName", "txtLevel", "mcFullBar", "mcEmptyBar"];
        private var shBars:Array = [];
        private var shBarsAt:int = -100000;
        private var shWanted:Boolean = false;
        private var shQ:Array = null;       // what is left to look through: [clip, depth left]
        private var shNew:Array = [];
        private var shStepAt:int = 0;
        private var shLogged:Dictionary = new Dictionary(true);
        private var rowLogged:Object = {};
        private var rowCache:Object = {};  // side+i -> {nm, lvl}: the last real scoreboard row
        private var foeSeen:Object = {};   // name -> {hp, res, hasRes, at}
        private var foeNames:Object = {};  // Shaper name -> the player's, from the bars over the heads (learnName)
        private var nameTries:Object = {}; // player -> {n, at}: how often the game was asked for their Shaper
        private var foeBlind:Boolean = false; // a bar whose player the game can't name a Shaper for (a bot)

        private function barFrac(full:DisplayObject, empty:DisplayObject):Number {
            if (full == null || empty == null || empty.width < 1) {
                return NaN;
            }
            var f:Number = full.width / empty.width;
            return f >= 0 && f <= 1.05 ? Math.min(1, f) : NaN;
        }

        // The bars over the Shapers' heads, looked for every 2 s. The whole stage at once made one frame late each time,
        // so it goes in pieces, one a frame, a millisecond or so.
        private function barsLook():void {
            if (shQ == null) {
                if (!shWanted || stage == null || getTimer() - shBarsAt < 2000) {
                    return;
                }
                shWanted = false;
                shQ = [[stage, 14]];
                shStepAt = shBarsAt = getTimer();
                shNew = [];
            }
            var from:int = getTimer();
            var share:int = Math.max(1, Math.min(4, Math.round((from - shStepAt) / 33))); // as HudInfoPing.walkMore
            shStepAt = from;
            for (var k:int = 0; k < 150 * share && shQ.length > 0 && shNew.length < 10; k++) {
                if (k % 25 == 24 && getTimer() - from >= share) {
                    return;
                }
                var at:Array = shQ.pop();
                var o:DisplayObjectContainer = at[0];
                if (o.stage == null) {
                    continue; // gone since
                }
                var all:Boolean = true;
                for each (var n:String in BAR_NAMES) {
                    if (o.getChildByName(n) == null) {
                        all = false;
                        break;
                    }
                }
                if (all) {
                    shNew.push(o);
                    continue;
                }
                if (at[1] > 0) {
                    for (var i:int = o.numChildren - 1; i >= 0; i--) {
                        var c:DisplayObjectContainer = o.getChildAt(i) as DisplayObjectContainer;
                        if (c != null) {
                            shQ.push([c, at[1] - 1]);
                        }
                    }
                }
            }
            if (shQ.length > 0 && shNew.length < 10) {
                return;
            }
            shBars = shNew;
            shQ = null;
        }

        // Which Shaper the player of a bar over a head plays. The scoreboard's rows have both, but hold placeholders until
        // Tab is first pressed, and the portraits stood without health until then. The game tells it for every player of
        // the match, as the chat shows it. Only names on bars our side sees are asked for
        private function learnName(nm:String):void {
            var id:String = nm.toLowerCase();
            var t:Object = nameTries[id];
            if (t == null) {
                t = nameTries[id] = {n: 0, at: -100000};
            }
            if (t.n >= NAME_ASKS || getTimer() - t.at < 1000) {
                return;
            }
            t.at = getTimer();
            t.n++;
            var s:String = "";
            try {
                s = shaperBy(ExternalInterface.call("MaxisChat.GetUserDataByName", nm));
            } catch (err:Error) {
                HudKit.fail("team.learnName", err);
            }
            for each (var known:String in HudKit.SHAPER_NAMES) {
                if (known.toLowerCase() == s) {
                    t.n = NAME_ASKS;
                    foeNames[s] = nm;
                    return;
                }
            }
            if (t.n >= NAME_ASKS) {
                foeBlind = true;
            }
        }

        private static const NAME_ASKS:int = 3;

        private static function shaperBy(user:Object):String {
            if (user == null || !(user.m_id is String) || user.m_id == "") {
                return "";
            }
            return Str.trim(String(ExternalInterface.call("MaxisChat.GetShaperNameForPlayerId", user.m_id))).toLowerCase();
        }

        private var ours:Object = {}; // the Shapers of our own side, read once a second
        private var oursAt:int = -100000;

        private function readOurs():void {
            if (getTimer() - oursAt < 1000) {
                return;
            }
            oursAt = getTimer();
            ours = {};
            try {
                ours[shaperBy(ExternalInterface.call("MaxisChat.GetLocalUser"))] = true;
            } catch (err:Error) {
                HudKit.fail("team.readOurs", err);
            }
            for each (var c:MovieClip in clips) {
                var btn:Object = c != null ? c["mcIcon"] : null;
                var n:Object = HudKit.SHAPER_NAMES[HudKit.classOf(HudKit.iconUrl(btn != null ? btn["mcIcon"] : null)).toLowerCase()];
                if (n != null) {
                    ours[String(n).toLowerCase()] = true;
                }
            }
        }

        // the Shaper's name for a portrait's class, "" if one of our own side plays the same one: the bars over two heads
        // can't be told apart by it
        private function foeShaper(cls:String):String {
            var s:String = HudKit.SHAPER_NAMES[cls];
            if (s == null) {
                return "";
            }
            readOurs();
            s = s.toLowerCase();
            return ours[s] === true ? "" : s;
        }

        private function readShaperBars():void {
            shWanted = true; // barsLook() keeps shBars
            for each (var b:DisplayObjectContainer in shBars) {
                var o:Object = b;
                var nm:String = HudKit.textIn(o["txtName"]);
                var hp:Number = barFrac(o["mcFullBar"] as DisplayObject, o["mcEmptyBar"] as DisplayObject);
                var res:Number = barFrac(o["mcResFull"] as DisplayObject, o["mcResEmpty"] as DisplayObject);
                var hasRes:Boolean = o["mcResFull"] != null && (o["mcResFull"] as DisplayObject).visible;
                if (shLogged[b] == null) {
                    shLogged[b] = true;
                    var path:String = b.name;
                    var up:DisplayObjectContainer = b.parent;
                    for (var k:int = 0; k < 4 && up != null; k++) {
                        path = up.name + "/" + path;
                        up = up.parent;
                    }
                    var fb:DisplayObject = o["mcFullBar"] as DisplayObject;
                    HudKit.log("HUDPROBE playerbar " + path + " name=" + nm + " lvl=" + HudKit.textIn(o["txtLevel"])
                        + " hp=" + hp + " res=" + res + " full=" + (fb != null ? Math.round(fb.width) + "/" + fb.scaleX : "-")
                        + " vis=" + b.visible + " frame=" + (o["mcFrame"] != null ? o["mcFrame"].currentFrame : "-"));
                }
                if (nm != "" && b.visible && !isNaN(hp)) {
                    learnName(nm);
                    var was:Object = foeSeen[nm.toLowerCase()];
                    foeSeen[nm.toLowerCase()] = {hp: hp, res: res, hasRes: hasRes, at: getTimer(),
                        lvl: Str.keep(HudKit.textIn(o["txtLevel"]), Str.DIGITS),
                        dead: was != null && was.dead == true}; // a corpse's last bar keeps the death (foeStats)
                }
            }
        }

        // build 24 (build 23 log: "Error #2015", BitmapData does not work in this client, and the bar over the head
        // carries no tint we can read): each Shaper's colour from the game's own table, as in the HUD mock (Dawngate.exe
        // picks it by the class's resource type; ClassAttributes give the segments). Class = the portrait's folder
        private static const RES_BY_CLASS:Object = {
            TidalQueen: [0xCE57FF, 1], SnowQueen: [0x00A8FF, 10], Sculptor: [0xEF7E7E, 5], Savage: [0x999999, 2],
            Otter: [0xEEEE00, 1], Guardian: [0x3333EE, 1], HighHuntress: [0xEEAA00, 1], Raider: [0xEEAA00, 1],
            DeepOne: [0xDD0000, 1], Survivor: [0xDD0000, 2]
        };
        private static var resLogged:Object = {};

        private static function classOf(url:String):String {
            var at:int = url.toLowerCase().indexOf("heroes/");
            if (at < 0) {
                return "";
            }
            var rest:String = url.substr(at + 7);
            var end:int = rest.indexOf("/");
            return end > 0 ? rest.substr(0, end) : "";
        }

        // [rgb, segments] or null (no resource bar: Basko, Tess, Fenmore, Viyana and the rest)
        private static function resFor(url:String, frac:Number):Array {
            var c:String = classOf(url);
            var e:Array = null;
            for (var k:String in RES_BY_CLASS) {
                if (k.toLowerCase() == c.toLowerCase()) {
                    e = RES_BY_CLASS[k];
                    break;
                }
            }
            if (resLogged[c] == null) {
                resLogged[c] = true;
                HudKit.log("HUDPROBE resource colour " + c + ": " + (e != null ? uint(e[0]).toString(16) + " x" + e[1] : "none"));
            }
            if (e != null && c.toLowerCase() == "survivor" && frac < 0.5) {
                return [0xDDDDDD, 2]; // Freia's scripts: grey under 50, red at 50 or more
            }
            return e;
        }

        // The respawn seconds of enemy i. The game's enemy panel has them, written every frame (Dawngate.exe 0x433AD0).
        // The scoreboard's row has them too, but the game writes its rows only while Tab is held (0x5060E0): read first,
        // as until 2027-01-01, a death seen with Tab stood still on the portrait until the next Tab
        private function foeSecs(i:int, player:Object):String {
            if (getTimer() - foeTimesAt < 1000) {
                return String(foeTimes[foeSlots[i]]);
            }
            var tl:TextField = player != null ? player["mcTimeLeft"] as TextField : null;
            return tl != null && tl.visible ? tl.text : "";
        }

        private var foeSlots:Array = [0, 1, 2, 3, 4]; // our cell to the enemy panel's slot

        // the panel and the scoreboard may list the enemies in another order: matched by the Shaper, what is left in order
        private function matchSlots():void {
            var used:Array = [], out:Array = [];
            for (var pass:int = 0; pass < 2; pass++) {
                for (var i:int = 0; i < 5; i++) {
                    if (out[i] != null) {
                        continue;
                    }
                    var c:String = HudKit.classOf(boardUrls[i]).toLowerCase();
                    for (var t:int = 0; t < 5; t++) {
                        if (!used[t] && (pass == 1 || c != "" && HudKit.classOf(foeUrls[t]).toLowerCase() == c)) {
                            used[t] = true;
                            out[i] = t;
                            break;
                        }
                    }
                }
            }
            foeSlots = out;
        }

        private function foeStats(cell:Object, i:int, row:Object):void {
            if (cell.lvlRect == null) {
                return;
            }
            var nm:String = row != null ? HudKit.textIn(row["mcName"]) : "";
            var lvl:String = row != null ? Str.keep(HudKit.textIn(row["mcLevel"]), Str.DIGITS) : "";
            // build 20 log: until the scoreboard is first opened its rows hold the movie's placeholders
            // ("WWWWWWWWWWWWW", 99). Those are never shown; real rows are kept for when it is closed again
            if (nm.indexOf("WWW") == 0 || lvl == "99" || nm == "") {
                var kept:Object = rowCache[foeSide + i];
                nm = kept != null ? kept.nm : "";
                lvl = kept != null ? kept.lvl : "";
            } else {
                rowCache[foeSide + i] = {nm: nm, lvl: lvl};
            }
            if (row != null && !rowLogged[foeSide + i] && (nm != "" || rowLogAt[foeSide + i] == null)) {
                rowLogAt[foeSide + i] = true;
                rowLogged[foeSide + i] = nm != ""; // build 26: logged again once Tab fills it
                HudKit.log("HUDPROBE row " + foeSide + i + " name=" + nm + " lvl=" + lvl);
            }
            if (i == 0) {
                readShaperBars();
            }
            // the rows have no names before the first Tab: until then a death and the respawn are kept by Shaper
            var cls:String = HudKit.classOf(String(cell.url)).toLowerCase();
            var sh:String = nm == "" && cls != "" ? foeShaper(cls) : "";
            if (sh != "" && foeNames[sh] != null) {
                nm = foeNames[sh];
            }
            var id:String = nm != "" ? nm.toLowerCase() : cls != "" ? "#" + cls : "";
            var seen:Object = id != "" ? foeSeen[id] : null;
            if (seen == null && nm != "" && foeSeen["#" + cls] != null) {
                seen = foeSeen[id] = foeSeen["#" + cls];
            }
            // build 26 (Decade: Tab should show each enemy's first health and resource; after that nothing changes while
            // they are in the fog), since 2027-01-01 without Tab ("you shouldn't have to tab"). Before an enemy was ever
            // seen they show full bars, as every Shaper starts the match. After that the last seen values stay until our
            // side sees them again. With bots, whose bars can't be matched by name, it still waits for Tab
            if (seen == null && (nm != "" || sh != "" && !foeBlind)) {
                seen = {hp: 1, res: 1, hasRes: true, lvl: "", at: -99999, start: true};
            }
            // Decade (2026-12-25 test match: "the death of a shaper still showed their last hp bar ... And it didn't
            // reset back to full when they respawn"): death and respawn are shown to everyone (the portrait's respawn
            // seconds), so the bars go empty while the enemy is dead and full when the timer runs out, seen or not.
            // Everything else keeps the fog rule: after the respawn the full bars stay until our side sees them again
            var deadNow:Boolean = Str.keep(foeSecs(i, row != null ? row["mcPlayer"] : null), Str.DIGITS) != "";
            if (id != "") {
                if (deadNow) {
                    if (seen == null || seen.start) {
                        seen = {hp: 0, res: 0, hasRes: true, lvl: seen != null ? seen.lvl : "", at: -99999, start: false};
                        foeSeen[id] = seen;
                    }
                    seen.hp = 0;
                    seen.res = 0;
                    seen.dead = true;
                } else if (seen != null && seen.dead == true) {
                    seen.dead = false;
                    seen.hp = 1; // respawned at full, as every Shaper does
                    seen.res = 1;
                    HudKit.log("HUDPROBE enemy " + id + " respawned: bars full");
                }
            }
            if (seen != null && int(seen.lvl) > int(lvl)) {
                lvl = seen.lvl; // the last look at the bar over the Shaper or the last Tab: levels only grow
            }
            var fresh:Boolean = seen != null && getTimer() - seen.at < 400;
            var key:String = lvl + "|" + (allyLvlModel != null) + "|" + (seen != null ? Math.round(seen.hp * 50) + "|" + Math.round(seen.res * 50) + "|"
                + seen.hasRes + "|" + fresh : "-");
            if (cell.statKey == key) {
                return;
            }
            cell.statKey = key;
            var lr:Rectangle = cell.lvlRect;
            HudKit.setText(cell.lvlText, lvl);
            // build 23 (build 22 picture: empty black squares over the faces until Tab): the box only with a level
            var hasLvl:Boolean = lvl != "";
            if (cell.lvl.visible != hasLvl) {
                cell.lvl.visible = hasLvl;
            }
            if (allyLvlModel != null && cell.lvlFont != true) {
                try {
                    var mf:flash.text.TextFormat = allyLvlModel.getTextFormat();
                    if (mf != null && mf.font != null && mf.font != "") {
                        cell.lvlText.embedFonts = allyLvlModel.embedFonts;
                        cell.lvlText.defaultTextFormat = new flash.text.TextFormat(mf.font, 9, allyLvlRgb, mf.bold, false, false, null, null, "center");
                        cell.lvlText.setTextFormat(cell.lvlText.defaultTextFormat);
                        cell.lvlFont = true;
                        if (i == 0) {
                            HudKit.log("HUDPROBE enemy level font " + mf.font + " bold=" + mf.bold + " rgb=" + allyLvlRgb.toString(16));
                        }
                    }
                } catch (eLf:Error) {
                    cell.lvlFont = true;
                }
            }
            if (cell.lvlText.textColor != allyLvlRgb) {
                cell.lvlText.textColor = allyLvlRgb;
            }
            // the field gets room around the box for the font's gutter and two digits. The client draws a centred line at
            // the left of its field (client rule), so the digits are placed by their own width
            var pad:Number = Math.round(lr.height * 0.35);
            var lt:TextField = cell.lvlText;
            HudKit.textAt(lt, new Rectangle(cell.sp.x + lr.x, cell.sp.y + lr.y - pad, lr.width * 2, lr.height + 2 * pad), cell.lvlPx, "left");
            var lvlW:Number = lt.textWidth;
            lt.x += Math.round(lt.width * 0.25 - lvlW * 0.5) - 2;
            lt.width = lvlW + 8;
            var lvlH:Number = cell.lvlText.textHeight + 4;
            if (lvlH < cell.lvlText.height) {
                cell.lvlText.y += (cell.lvlText.height - lvlH) * 0.5;
                cell.lvlText.height = lvlH;
            }
            var g:flash.display.Graphics = cell.bars.graphics;
            g.clear();
            if (seen == null) {
                return;
            }
            // the art's two slots (TEAM_BARS: 42 x 4 art px at y 56 and 63 of 76), mirrored with the frame
            var pw:Number = cell.pw, ph:Number = cell.ph;
            var bw:Number = pw * HudKit.TEAM_BARS[2];
            var bx:Number = cell.flip ? pw - pw * HudKit.TEAM_BARS[0] - bw : pw * HudKit.TEAM_BARS[0];
            var bh:Number = Math.max(2, ph * 4 / 76);
            // build 22 (Decade: not the team's red): the team red of the score; unseen the same red, only fainter
            // (0.45 over the dark frame read as brown)
            var a:Number = fresh ? 1 : 0.7;
            g.beginFill(FOE_HP_RGB, a);
            g.drawRect(bx, ph * 56 / 76, Math.round(bw * seen.hp), bh);
            g.endFill();
            var rs:Array = resFor(String(cell.url), seen.res);
            if (rs != null && !isNaN(seen.res)) {
                var ry:Number = ph * 63 / 76;
                g.beginFill(uint(rs[0]), a);
                g.drawRect(bx, ry, Math.round(bw * seen.res), bh);
                g.endFill();
                // the segments as the game draws them: thin dark gaps (filled, never lineStyle)
                var segs:int = int(rs[1]);
                if (segs > 1) {
                    g.beginFill(0x07090A, 1);
                    for (var sg:int = 1; sg < segs; sg++) {
                        g.drawRect(Math.round(bx + bw * sg / segs), ry, 1, bh);
                    }
                    g.endFill();
                }
            }
        }

        private function wantSides():Boolean {
            var p:String = HudKit.portraitsPref != "" ? HudKit.portraitsPref : HudKit.str(cfg, "portraits", "top");
            return p == "sides";
        }

        private static function fitPic(o:DisplayObject, side:Number):void {
            if (o.width < 1 || o.height < 1) {
                return;
            }
            var k:Number = side / Math.max(o.width / o.scaleX, o.height / o.scaleY);
            o.scaleX = o.scaleY = k;
        }

        // the side of the scoreboard without the local player's name (red if it can't tell)
        private function enemySide():String {
            var me:String = HudKit.localName().toLowerCase();
            if (me != "" && board != null) {
                for (var i:int = 0; i < 5; i++) {
                    for each (var side:String in ["mcBlue", "mcRed"]) {
                        var r:Object = board[side + i];
                        var n:TextField = r != null ? r["mcName"] as TextField : null;
                        if (n != null && n.text.toLowerCase() == me) {
                            HudKit.ownSide = side;
                            var sb:Object = HudKit.shared(stage);
                            if (sb != null) {
                                sb.ownSide = side;
                            }
                            return side == "mcBlue" ? "mcRed" : "mcBlue";
                        }
                    }
                }
            }
            return foeSide != "" ? foeSide : "mcRed";
        }

        // the scoreboard: the panel with rows mcBlue0 and mcRed0, a few levels under the stage
        private static function findBoard(o:DisplayObjectContainer, depth:int):Object {
            if (o == null || depth > 10) {
                return null;
            }
            if (o.getChildByName("mcBlue0") != null && o.getChildByName("mcRed0") != null) {
                return o;
            }
            try {
                if (Object(o)["mcBlue0"] != null && Object(o)["mcRed0"] != null) {
                    return o;
                }
            } catch (err:Error) {
            }
            for (var i:int = 0; i < o.numChildren; i++) {
                var c:DisplayObjectContainer = o.getChildAt(i) as DisplayObjectContainer;
                if (c != null) {
                    var f:Object = findBoard(c, depth + 1);
                    if (f != null) {
                        return f;
                    }
                }
            }
            return null;
        }

        // where the badge goes, on the screen: an ally's round ult socket (mcUltOff / mcUltOn), an enemy portrait's
        // bottom right corner
        private function socket(clip:MovieClip):Rectangle {
            var o:DisplayObject = clip["mcUltOff"] as DisplayObject;
            if (o == null) {
                o = clip["mcUltOn"] as DisplayObject;
            }
            if (o != null) {
                return o.getBounds(stage);
            }
            var bg:DisplayObject = clip["mcBg"] as DisplayObject;
            if (bg == null) {
                return null;
            }
            var b:Rectangle = bg.getBounds(stage);
            var d:Number = b.width * 0.34;
            return new Rectangle(b.right - d, b.bottom - d, d, d);
        }

        // the recharged part of a ring, clockwise from the top
        private static function arc(g:flash.display.Graphics, x:Number, y:Number, r:Number, part:Number, wide:Number):void {
            if (part <= 0.001) {
                return;
            }
            // a filled band, out along the outer edge and back along the inner one: no line style, which the client would
            // go on using for the next shape
            var steps:int = Math.max(2, Math.ceil(part * 48));
            g.beginFill(ULT_RING_RGB, 0.95);
            for (var k:int = 0; k <= 2 * steps + 1; k++) {
                var a:Number = -Math.PI * 0.5 + Math.PI * 2 * part * (k <= steps ? k : 2 * steps + 1 - k) / steps;
                var q:Number = k <= steps ? r + wide / 2 : r - wide / 2;
                if (k == 0) {
                    g.moveTo(x + Math.cos(a) * q, y + Math.sin(a) * q);
                } else {
                    g.lineTo(x + Math.cos(a) * q, y + Math.sin(a) * q);
                }
            }
            g.endFill();
        }

        private static function firstText(o:DisplayObject):TextField {
            if (o is TextField) {
                return o as TextField;
            }
            var c:DisplayObjectContainer = o as DisplayObjectContainer;
            if (c == null) {
                return null;
            }
            for (var i:int = 0; i < c.numChildren; i++) {
                var t:TextField = firstText(c.getChildAt(i));
                if (t != null) {
                    return t;
                }
            }
            return null;
        }
    }
}

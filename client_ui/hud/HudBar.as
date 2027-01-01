// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 the OpenDawngateServer contributors.
//
// The HUD rework's bottom bar, middle section (the AbilityPanel symbol, HudKit). Decade's mock: one slim, flat frame
// in the minimap's stone across the bottom centre, flush with the screen's bottom edge; in its middle the passive
// (near an ability's size), Q W E R as equal squares (no ring around R), D F G with their level locks, the SPELL BOOK
// button under them, and the health and resource bars below. The left and right sections (portrait column, items,
// vim) are HudShaper's, in the ShaperPanel symbol; the two classes agree through HudKit's plate layout.
//
// Everything is the movie's own clips, moved and scaled: the game keeps filling them (cooldowns, ranks, locks,
// tooltips, drag and drop between spell slots). The class hides only the old stone (mcMainBg) and draws the frame
// behind the section. The consumables (4, 5) and the ward live in this movie too; they go to the right section's
// spare cells, beside the items.
//
// Cooldown numbers are made bigger (settings "cooldownPx", 23 screen pixels by default) so they read at a glance.
// The stat grid opens on hold C, or Ctrl+C to keep it open (settings "stats": "hold" or "toggle"; HudShaper's).
//
// Rank pips stand in a short column on each ability's left edge (a layout idea from Dawngate's late dev builds,
// with the live game's rank counts), and the regen per second sits inside the health and resource bars' right end.
//
// Guide skill order (Decade, mock v5.24): when the player has pinned a guide in the shop's Guides tab, the class asks
// the server once over the UI channel (guides.pinned, the shop rework's guides service; the server also pushes it after
// every pin) for its 18-letter level order and per-ability tips. While a rank-up point is free, the "+" of the skill the
// guide levels next glows gold with a small GUIDE tag; if the game won't rank that skill now, the next skill in the
// order that it will rank. Hovering an ability or its "+" shows a guide box above the bar's right end: the order (done
// grey, next gold), and the guide's tip for that ability. No guide pinned, no server, or no channel: nothing changes.
// Ranks are read from the lit pips (AbilityLevel.mcLevel1-5: visible, alpha over 0.05 as HudInfoPing reads them, not
// darkened).
//
// Guide spells (Decade, 2026-12-25): in the "Choose a spell" window and the Spell Book, the pinned guide's spells the
// player doesn't have yet get a gold frame; the next one in the guide's order glows and carries the GUIDE tag.
//
// Click to level up (Options, Game tab, off by default; the server keeps it with the account, hud.clicklevel): with a
// rank-up point free, a left click on an ability that has its "+" does what the "+" does and doesn't cast. Every other
// click is the game's own, as before. What a press means is settled when the button goes down, and a "+" counts only once
// it has stood for PLUS_STOOD_MS: a level gained in the middle of a fight never turns a cast into a rank.
//
// Settings (HudKit, HUD/dghud.json): bar 0 turns the class off (the game's own panel stays as it was); scale (overrides the game's HUD Scale option, 0.75 to 1.50);
// cooldownPx; regenInBar (0: regen only with the stats); stats; guideSkills 0 (no guide glow or box, no spell frames); debug 1 (a text
// box above the bar with what the class found).
//
// Build: re/scripts/build_picker.py build hudbar
package {
    import flash.display.DisplayObject;
    import flash.display.DisplayObjectContainer;
    import flash.display.MovieClip;
    import flash.display.Shape;
    import flash.display.Sprite;
    import flash.net.URLRequest;
    import flash.display.Loader;
    import flash.display.Stage;
    import flash.events.Event;
    import flash.events.EventDispatcher;
    import flash.events.IOErrorEvent;
    import flash.events.KeyboardEvent;
    import flash.events.MouseEvent;
    import flash.external.ExternalInterface;
    import flash.utils.getDefinitionByName;
    import flash.utils.getQualifiedClassName;
    import flash.utils.getTimer;
    import flash.geom.ColorTransform;
    import flash.filters.GlowFilter;
    import flash.geom.Point;
    import flash.geom.Rectangle;
    import flash.text.TextField;
    import flash.text.TextFormat;

    import opendawngate.Str;
    import opendawngate.HudKit;

    public class HudBar extends MovieClip {
        // [anchor, members...]: a group moves and scales as one, from the anchor's place
        private static const GROUPS:Array = [
            ["mcPassive"],
            ["mcAbility0"], ["mcAbility1"], ["mcAbility2"], ["mcAbility3"],
            ["mcSpell0", "mcSlot0", "mcKeySpell0", "mcLevel0"],
            ["mcSpell1", "mcSlot1", "mcKeySpell1", "mcLevel1"],
            ["mcSpell2", "mcSlot2", "mcKeySpell2", "mcLevel2"],
            ["mcSpellBtn"],
            ["mcHpResource", "mcResourceCover"],
            ["mcCons0", "mcKeyCons0"],
            ["mcCons1", "mcKeyCons1"],
            ["mcWard", "mcKeyWard"]
        ];
        // each anchor's place in the plate (HudKit units), fitted keeping its proportions (mock v5.16)
        private static const SPOTS:Object = {
            mcPassive: [119, 29, 40, 40], // build 13: level with Q W E R (it sat higher)
            mcAbility0: [170, 27, 44, 44], mcAbility1: [225, 27, 44, 44],
            mcAbility2: [280, 27, 44, 44], mcAbility3: [335, 27, 44, 44],
            // build 13 (Decade: not evenly spaced, not fit to the edges): the same 6 gap from R, between the three and to
            // the section's end; the button spans D's left to G's right and ends level with Q W E R
            // build 14 (Decade's picture): tops level with Q W E R (unit 28.5), the button's visible art (146 of its 170
            // wide bounds) from D's left to G's right, its bottom level with the icons' (unit 69)
            // build 15 (Decade): D F G sat in the upper part next to Q W E R. Now 30 units, so slots and button fill
            // the abilities' height (28.5 to 69): slots 28.5-58.5, button 60-69
            // build 29 (Decade: "If you have to move the spell book boxes up and the picking spellbook up to accommodate
            // along with the spellbook box to make room for the text do so"): D F G 4 units higher, the plate taller
            mcSpell0: [385, 24.5, 30, 30], mcSpell1: [418, 24.5, 30, 30], mcSpell2: [451, 24.5, 30, 30],
            // build 15: stretched, its label looked squashed. Kept in proportion, centred in a box as wide as D-G's
            // art (plus its empty sides) and tall enough that the width decides
            // build 16: the plate stretched over D to G again (in proportion its label was tiny), and the game's label
            // hidden under our own, undistorted (spellLabel)
            // build 18 (Decade): a taller gold plate under the slots, the word inside it (slots end at 57.5)
            // measured in build 18 (2560x1440, 1.46 px a unit): the plate's art fills 62% of its box height; the box
            // now gives a visible plate 1361-1376 (slots end 1359, health bar at 1381)
            mcSpellBtn: [377.1, 52.5, 111.8, 22], // build 29: its art (62 % of the box) shows from 56.7 to 70.3
            mcHpResource: [127, 75, 351, 30],
            mcCons0: [604, 14, 32, 32], mcWard: [638, 14, 32, 32],
            mcCons1: [604, 52, 32, 32]
        };
        // what of a group's anchor its spot is for: the icon of a cooldown button (its own bounds take in the glow and
        // the old frame, so a fit on them left a 30 px icon in a 44 px square), the two bars of the health bar (its
        // bounds take in the numbers' wide fields)
        private static const INNER:Object = {
            mcPassive: ["mcIcon"], mcAbility0: ["mcIcon"], mcAbility1: ["mcIcon"], mcAbility2: ["mcIcon"],
            mcAbility3: ["mcIcon"], mcSpell0: ["mcIcon"], mcSpell1: ["mcIcon"], mcSpell2: ["mcIcon"],
            mcCons0: ["mcIcon"], mcCons1: ["mcIcon"], mcWard: ["mcIcon"],
            mcHpResource: ["mcEmptyBar", "mcResEmpty"]
        };
        // the empty slots' frames the middle section draws (mock .slot), plate units: passive, Q W E R, D F G (the
        // right section's cells are HudShaper's)
        private static const SLOTS:Array = ["mcPassive", "mcAbility0", "mcAbility1", "mcAbility2", "mcAbility3",
            "mcSpell0", "mcSpell1", "mcSpell2"];
        // rank pips: a column on each ability's left edge, filling from the bottom (AbilityLevel's own mcLevel1-5, as
        // many as the game shows: 5 for Q W E, 3 for R); the key letter inside the icon's bottom left; the rank-up "+"
        // (mcLevelUp.mcRank0-3) above the icon
        private static const PIP_COL:Array = [-7, 1, 5, 42];  // x, y, w, h relative to the ability's spot
        private static const KEY_BOX:Array = [2, 28, 16, 15];
        private static const KEY_RGB:uint = 0xF4E9CF; // tall enough for the field's 2 px gutters
        private static const PLUS_BOX:Array = [11, -16, 22, 15]; // inside the plate, under its top edge (mock)
        // the spells' rank-up diamonds (mcSpellUnlock.mcSpell0-2): centred over their slots, level with the abilities'
        private static const ICON_MIN_ALPHA:Number = 0.8;
        private static const SPELL_PLUS:Array = [4.5, -14, 22, 15]; // build 29: level with the abilities' "+", only its tip on the raised slot's edge
        // regen per second inside the bars, right end (settings "regenInBar" 0: only with the stats, as before)
        private static const HP5_BOX:Array = [398, 73, 76, 15];
        private static const MP5_BOX:Array = [398, 93, 76, 14];
        private static const TIMED:Array = ["mcAbility0", "mcAbility1", "mcAbility2", "mcAbility3", "mcPassive",
            "mcSpell0", "mcSpell1", "mcSpell2", "mcCons0", "mcCons1", "mcWard"];
        private static const KEY_C:uint = 67;
        private static const KEY_CTRL:uint = 17, TAP_MS:int = 1500;
        // guide: the box above the bar's right end (plate units), the GUIDE tag above a "+", the glow
        // build 11: above the bar's right end and above the plate they were cut off by the other HUD panels; the box
        // now stands over the abilities, the tag on the icon's top edge, both raised to the top of the panel
        private static const GUIDE_BOX:Array = [60, -114, 250, 108];
        private static const GUIDE_TAG:Array = [2, -2, 40, 17]; // tall enough for the line: a lower field cut the letters in half
        private static const SKILLS:String = "QWER";
        private static const MAX_RANK:Array = [5, 5, 5, 3];
        private static const MARK_ON_RGB:uint = 0xF2C230;
        // a skill ranked up: the new mark flashes for RANK_FX_MS with the game's own level-up burst on it, and a sound of
        // the game plays (settings "rankSound": another event's name, or 0 for none)
        private static const RANK_FX_MS:int = 550, RANK_FLASH_MS:int = 120;
        private static const RANK_BURST_FROM:int = 8;            // the burst's beam is nearly down here: no wait before it
        private static const RANK_BURST_AT:Array = [20.3, 22];   // the middle of its sparkle, in its own pixels
        private static const RANK_SOUND:String = "Play_DG_skill_rank_up"; // the game's "level up" (ping_voices.py)
        private static const RANK_SETTLE_MS:int = 1500;          // the ranks a match starts (or is rejoined) with are no rank-up
        private static const RANK_BACK_MS:int = 3000;            // a rank lower for this long is really gone, not a late update

        private var cfg:Object = null;
        private var frames:int = 0;
        private var hooked:Boolean = false;
        private var off:Boolean = false;
        private var host:Object = null;
        private var groups:Array = []; // HudKit.group()s
        private var bg:Sprite = null;
        private var bgKey:String = "";
        private var bgArt:Sprite = null;   // the stone (HudKit.nineArt)
        private var bgSlots:Sprite = null; // the slots' frames
        private var bgEnd:Sprite = null, bgEndArt:Sprite = null, bgEndSlots:Sprite = null;
        private static const END_SLOTS:Array = [[604, 13, 32, 35], [638, 13, 32, 35], [604, 51, 32, 35], [638, 51, 32, 35]];
        private var statsHeld:Boolean = false;
        private var ctrlDown:Boolean = false, cDownAt:int = 0, tapUntil:int = 0, lastTapAt:int = -100000;
        private var cDown:Boolean = false;
        private var info:TextField = null;
        private var cdPx:Number = 18;
        private var cdKey:Object = {};
        private var cdSize:Object = {};
        private var spellBookRef:DisplayObjectContainer = null;
        private var pips:Array = [];  // per ability: {group of mcLevel1-5 in its AbilityLevel, key: its mcKey}
        private var spellPluses:Array = []; // per spell: the group of mcSpellUnlock.mcSpellN and its burst
        private var plusTipSaid:Boolean = false;

        private function noPlusTip(e:MouseEvent):void {
            e.stopImmediatePropagation();
            if (!plusTipSaid) {
                plusTipSaid = true;
                HudKit.log("HUDPROBE rank-up + hover: the game's tooltip stopped");
            }
        }

        private function onAbilityRollOver(idx:int):Function {
            return function (e:MouseEvent):void {
                hoverIdx = idx;
                if (!cardFail && HudKit.str(cfg, "abilityCard", "1") == "1" && HudKit.str(cfg, "abilityTip", "1") != "0") {
                    e.stopImmediatePropagation();
                    try {
                        var btn:Object = e.currentTarget;
                        if (btn != null && btn["EnableReticule"] === true && btn["mRollOverId"] is String && btn["mRollOverId"] != "") {
                            ExternalInterface.call("Global.ShowAbilityReticule", false, String(btn["mRollOverId"]));
                        }
                    } catch (err:Error) {
                    }
                }
            };
        }

        // click to level up
        private static const FIRST_ABILITY:uint = 3;      // the game's slot of Q (AbilityPanel.kAbility_Enrage1), W E R after it
        private static const PLUS_STOOD_MS:int = 700;
        private static const DOUBLE_MS:int = 300;         // the second click of a double click (the game's own takes 260)
        private static const CAST:int = 0, LEVEL:int = 1, NOTHING:int = 2;
        private var clickLevel:Boolean = false;
        private var plusSince:Array = [-1, -1, -1, -1];   // getTimer() since when each "+" can be clicked, -1: it can't
        private var pressOn:int = -1;                     // the ability the mouse button went down on, -1: none
        private var pressIs:int = CAST;
        private var levelledIdx:int = -1;
        private var levelledAt:int = 0;

        private function onClickLevel(d:Object):void {
            clickLevel = d != null && d.on === true;
            plusSince = [-1, -1, -1, -1];
            pressOn = -1;
            tellKeys();
        }

        // The keys are the game's own program's (Dawngate.exe, exepatch keylearn): with the option on, the key of an
        // ability that isn't learned yet learns it instead of casting. This is how it hears of the option. A game
        // without that piece looks the text up, finds nothing, and its keys stay as they are.
        private function tellKeys():void {
            try {
                ExternalInterface.call("Global.ForceTranslateString", clickLevel ? "^DG!KL1" : "^DG!KL0");
            } catch (e:Error) {
            }
        }

        // the "+" of ability i is fully there: it fades in, and out again once the last point is spent
        private function plusStands(i:int):Boolean {
            var lu:Object = host != null ? host["mcLevelUp"] : null;
            var b:Object = lu != null ? lu["mcRank" + i] : null;
            return b != null && lu.visible && lu.alpha > 0.98 && b.visible;
        }

        // every frame
        private function plusBeat():void {
            if (!clickLevel) {
                return;
            }
            for (var i:int = 0; i < 4; i++) {
                if (!plusStands(i)) {
                    plusSince[i] = -1;
                } else if (plusSince[i] < 0) {
                    plusSince[i] = getTimer();
                }
            }
        }

        // the left button alone: with Alt or Ctrl it's a ping (HudInfoPing)
        private static function plainLeft(e:MouseEvent):Boolean {
            if (e.altKey || e.ctrlKey) {
                return false;
            }
            try {
                return uint(Object(e)["buttonIdx"]) == 0; // the game's own event; hasOwnProperty misses such fields there
            } catch (err:Error) {
            }
            return true;
        }

        private function onAbilityDown(i:int):Function {
            return function (e:MouseEvent):void {
                pressOn = -1;
                if (!clickLevel || !plainLeft(e) || HudKit.spectating(parent)) {
                    return;
                }
                var now:int = getTimer();
                pressOn = i;
                pressIs = levelledIdx == i && now - levelledAt < DOUBLE_MS ? NOTHING :
                    plusStands(i) && plusSince[i] >= 0 && now - plusSince[i] >= PLUS_STOOD_MS ? LEVEL : CAST;
            };
        }

        // runs before the game's own click on the same button, which casts
        private function onAbilityClick(i:int):Function {
            return function (e:MouseEvent):void {
                var was:int = pressOn == i && plainLeft(e) ? pressIs : CAST;
                if (plainLeft(e)) {
                    pressOn = -1;
                }
                if (!clickLevel || was == CAST) {
                    return;
                }
                e.stopImmediatePropagation();
                if (was == LEVEL && plusStands(i)) { // else the point went while the button was down (Ctrl and a key)
                    levelledIdx = i;
                    levelledAt = getTimer();
                    ExternalInterface.call("AbilityPanel.OnRankUp", uint(FIRST_ABILITY + i)); // what the "+" calls
                }
            };
        }

        private var pluses:Array = []; // per ability: the group of mcLevelUp.mcRankN
        private var marks:Sprite = null;   // our rank marks (mock: a column of gold marks, dark when not ranked)
        private var marksKey:String = "";
        private var pipMask:int = -1;      // the lit pips at the last frame, one bit each
        private var rankTop:Array = null;  // per ability: the rank it has reached
        private var rankLowAt:Array = [0, 0, 0, 0]; // since when its rank is under that, 0: it isn't
        private var ranksFrom:int = 0;     // getTimer() when the ranks were first read
        private var fx:Sprite = null;      // the flash on a new mark
        private var fxBurst:MovieClip = null;
        private var fxAt:int = -1;         // when it started, -1: none running
        // guide
        private var guideOn:Boolean = true;
        private var levels:String = "";      // 18 of Q W E R, "" with no guide pinned
        private var tips:Object = {};        // Q/W/E/R -> text
        private var gTitle:String = "";
        private var suggest:Boolean = false; // levels from no pinned guide (the server's suggestion)
        private var gBy:String = "";
        private var nextIdx:int = -1;        // the ability whose "+" glows, -1: none
        private var hoverIdx:int = -1;       // the ability under the mouse, -1: none
        private var guideTag:TextField = null;
        private var guideBox:Sprite = null;
        private var guideText:TextField = null;
        private var boxKey:String = "";      // the text and scale the box was laid out for
        private var glow:Array = [new GlowFilter(0xFFD24A, 1, 8, 8, 3, 2)];

        public function HudBar() {
            super();
            mouseEnabled = false;
            mouseChildren = false;
            if (parent != null) {
                HudKit.cloak(parent);
            }
            HudKit.settings(function (c:Object):void {
                cfg = c;
                off = !HudKit.on(c, "bar");
                cdPx = HudKit.num(c, "cooldownPx", 18, 10, 36);
                guideOn = HudKit.on(c, "guideSkills");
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
                keysStage.removeEventListener(MouseEvent.MOUSE_DOWN, onPressForStats, true);
                keysStage = null;
            }
            dropCard();
            endRankFx();
            dropMarks(0);
            dropMarks(1);
            tabBoard.drop();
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
            bgKey = "";
            marksKey = "";
            pipMask = -1;
            rankTop = null;
            cdKey = {};
            spellBookRef = null;
            wardPic = null;
            wardKey = "";
            vqState = vqTries = vqAt = 0;
            vqAskedOpen = vqOpen = false;
            levels = "";      // the next match may be another Shaper: ask for its guide again
            guideSpells = [];
            hasPin = false;
            unpinned = false;
            pinnedFor = "";
            suggest = false;
            nextIdx = -1;
            keysOn = false;
            addEventListener(Event.ENTER_FRAME, onFrame);
        }

        // Vanquish as a Hunter's first spell, for a player who said yes to it in Shaper select or in Options. The server
        // knows the answer and the role (hud.firstspell); an older server stays silent and nothing happens. The game's own
        // calls do it: the plus of the first slot, then the pick by the id its list gives. Four looks a second, only until
        // it is done or 40 s have passed; any spell the player picks first ends it.
        private var vqState:int = 0; // 0 not asked yet, 1 waiting for the server, 2 wanted, 3 done
        private var vqSince:int = 0;
        private var vqAsked:int = 0; // when the server was last asked
        private var vqAt:int = 0;    // when it was wanted, or the last try
        private var vqTries:int = 0; // picks
        private var vqAskedOpen:Boolean = false; // the window was asked for
        private var vqOpen:Boolean = false;      // it was seen open
        // Both calls take a uint, as the game's own do: with a Number the game answers "missing argument, or wrong type"
        // (its log, 2026-12-25) and does nothing
        private static var SPELL_SLOT_1:uint = 6; // the game's kAbilityItemSlot_1

        private function startVanquish():void {
            try {
                var now:int = getTimer();
                if (vqState == 0) {
                    vqState = 1;
                    vqSince = vqAsked = now;
                    HudKit.listen("firstspell", askFirstSpell, {"hud.firstspell": onFirstSpell});
                    return;
                }
                var b:Object = host["mcSpell0"];
                var have:String = spellOf(b != null ? b["mcIcon"] : null);
                var un:Object = host["mcSpellUnlock"];
                if (have != "" || now - vqSince > 40000) {
                    if (vqState == 2) {
                        HudKit.log("[dgselect] vanquish end: slot has '" + have + "' after " + (now - vqSince) + " ms, tries " +
                                   vqTries + ", plus " + (un != null && un["visible"]));
                    }
                    if (vqState == 1) {
                        HudKit.log("[dgselect] vanquish: no answer from the server, asked for " + (now - vqSince) + " ms");
                    }
                    vqState = 3;
                    return;
                }
                if (vqState == 1) {
                    if (now - vqAsked > 3000) { // the role isn't known yet, or the connection came late
                        vqAsked = now;
                        askFirstSpell();
                    }
                    return;
                }
                if (un == null || !un["visible"] || !un["mcSpell0"]["visible"]) {
                    return; // no spell point yet
                }
                // First the pick alone, so that no window flashes up. Only if the game doesn't take it, or has no list yet,
                // its "Choose a spell" window is opened as the plus does, once, and the pick tried again. A window that
                // stays open is the player's; one they close isn't opened again.
                var ss:DisplayObject = HudKit.spellSelect;
                var open:Boolean = ss != null && ss.stage != null && ss.visible;
                var id:uint = vanquishId();
                if (open && !vqOpen) {
                    vqOpen = true;
                    vqAt = now; // its list is filled a moment after it opens
                    vqTries = 0;
                    return;
                }
                if (now - vqAt < (vqTries == 0 ? 250 : 1200)) {
                    return; // the last call is still on its way
                }
                if (open || !vqOpen && !vqAskedOpen && id > 0) {
                    if (vqTries < 2) {
                        vqTries++;
                        vqAt = now;
                        HudKit.log("[dgselect] vanquish try " + vqTries + " id " + id + (open ? ", window open" : ""));
                        if (id > 0) {
                            ExternalInterface.call("MaxisSpellSelect.OnSpellSelected", id);
                        }
                        return;
                    }
                }
                if (!open && !vqOpen && !vqAskedOpen) {
                    vqAskedOpen = true;
                    vqAt = now;
                    HudKit.log("[dgselect] vanquish opens the window, id " + id);
                    ExternalInterface.call("AbilityPanel.OnSpellUp", SPELL_SLOT_1);
                }
            } catch (err:Error) {
                vqState = 3;
                HudKit.log("[dgselect] vanquish error: " + err.message);
            }
        }

        private function askFirstSpell():void {
            if (vqState == 1) {
                HudKit.call("hud.firstspell", {});
            }
        }

        private function onFirstSpell(d:Object):void {
            if (vqState != 1 || d == null || d.wait) {
                return;
            }
            vqState = d.spell == "vanquish" ? 2 : 3;
            HudKit.log("[dgselect] vanquish " + (vqState == 2 ? "wanted" : "not wanted"));
        }

        private function vanquishId():uint {
            var ss:Object = HudKit.spellSelect;
            var list:Object = ss != null ? ss["SpellData"] : null;
            for (var i:int = 0; list != null && i < int(list.length); i++) {
                var d:Object = list[i];
                if (d != null && String(d["icon"]).toLowerCase().indexOf("spell_vanquish") >= 0) {
                    return uint(d["id"]);
                }
            }
            return 0;
        }

        // The game's "Choose a spell" window (HUD_003 SpellSelect) puts its bottom 226 units (at 1080p) over the
        // screen's bottom, made for the old, taller bar: it opened far over D F G (build 13-15). While it shows, it
        // sits centred over D F G with its bottom just above them. Its own bounds only (no art of ours in it).
        private var lastPl:Rectangle = null;
        private var lastS:Number = 1;

        private function placeSpellSelect():void {
            if ((HudKit.spellSelect == null || HudKit.spellSelect.stage == null) && frames % 30 == 7 && stage != null) {
                var f:DisplayObjectContainer = HudKit.findByChildren(stage, ["mcSpellsLabel", "mcSpellList"], 8);
                if (f != null) {
                    HudKit.spellSelect = f;
                    HudKit.log("HUDPROBE spell select found " + f.name + " (scan)");
                }
            }
            var ss:DisplayObjectContainer = HudKit.spellSelect;
            if (ss != null && ss.stage != null && ss.visible && ss.parent != null) {
                try {
                    var a:Array = SPOTS["mcSpell0"], c:Array = SPOTS["mcSpell2"];
                    var slots:Rectangle = HudKit.at(lastPl, lastS, a[0], a[1], c[0] + c[2] - a[0], a[3]);
                    var b:Rectangle = ss.getBounds(ss.stage);
                    var gx:Number = slots.x + slots.width * 0.5 - b.width * 0.5;
                    gx = Math.max(4, Math.min(ss.stage.stageWidth - b.width - 4, gx));
                    var gy:Number = Math.max(4, lastPl.y - SPELL_SELECT_GAP * lastS - b.height);
                    var dx:Number = gx - b.x, dy:Number = gy - b.y;
                    if (Math.abs(dx) > 0.5 || Math.abs(dy) > 0.5) {
                        var p0:Point = ss.parent.globalToLocal(new Point(0, 0));
                        var p1:Point = ss.parent.globalToLocal(new Point(dx, dy));
                        ss.x += p1.x - p0.x;
                        ss.y += p1.y - p0.y;
                    }
                } catch (err:Error) {
                    HudKit.fail("bar.spellSelect", err);
                }
            }
            if ((spellBookRef == null || spellBookRef.stage == null) && frames % 30 == 17 && stage != null) {
                spellBookRef = HudKit.findByChildren(stage, ["mcSpellsLabel", "mcRespecButton"], 8);
            }
            var sb:DisplayObjectContainer = spellBookRef;
            if (sb != null && sb.stage != null && sb.visible && sb.parent != null) {
                try {
                    // Decade (2026-12-25, test copy at 2560x1440: the Spell Book about 50 px above the bar): the window
                    // is set right above the bar both ways, like the picker, not only lifted when it would cover the
                    // bar (the game's own place for it is meant for the old, taller bar)
                    var sbb:Rectangle = sb.getBounds(sb.stage);
                    var wantBottom:Number = lastPl.y - SPELL_SELECT_GAP * lastS;
                    var move:Number = wantBottom - sbb.bottom;
                    if (sbb.y + move < 4) {
                        move = 4 - sbb.y;
                    }
                    if (Math.abs(move) > 0.5) {
                        var sp0:Point = sb.parent.globalToLocal(new Point(0, 0));
                        var sp1:Point = sb.parent.globalToLocal(new Point(0, move));
                        sb.y += sp1.y - sp0.y;
                    }
                } catch (err2:Error) {
                    HudKit.fail("bar.spellBook", err2);
                }
            }
            onePicker(ss, sb);
            if (guideOn && frames % 6 == 0) {
                try {
                    spellMarks(0, ss, ["mcSpellList"]);
                    spellMarks(1, sb, ["mcList0", "mcList1", "mcList2"]);
                } catch (err3:Error) {
                    HudKit.fail("bar.guideSpells", err3);
                }
            }
        }

        // The Spell Book shows everything the small picker does, and the two sit on the same spot: while the book is
        // open the picker closes, the way its own X does it. Asked again after a second, three times at most.
        private var pickerAsks:int = 0, pickerAskAt:int = 0;

        private function onePicker(picker:DisplayObjectContainer, book:DisplayObjectContainer):void {
            if (picker == null || picker.stage == null || !picker.visible ||
                    book == null || book.stage == null || !book.visible) {
                pickerAsks = 0;
                return;
            }
            if (pickerAsks >= 3 || (pickerAsks > 0 && getTimer() - pickerAskAt < 1000)) {
                return;
            }
            pickerAsks++;
            pickerAskAt = getTimer();
            try {
                ExternalInterface.call("MaxisSpellSelect.OnCloseClicked");
            } catch (err:Error) {
                HudKit.fail("bar.onePicker", err);
            }
        }

        /** Takes a spell window's frames off (0 the simple picker, 1 the Spell Book). */
        private function dropMarks(w:int):void {
            if (markLayer[w] != null && markLayer[w].parent != null) {
                markLayer[w].parent.removeChild(markLayer[w]);
            }
            markLayer[w] = null;
            markKey[w] = "";
        }

        // ---- the guide's spells ----
        private static const SPELL_CELL:Number = 58; // a cell of the game's spell lists (columnWidth, rowHeight)
        private var guideSpells:Array = [];          // the pinned guide's, in its order, lower case ("vanquish")
        private var markLayer:Array = [null, null];  // per window: our layer, on top of it
        private var markKey:Array = ["", ""];

        // Reads the window's cells (each a SpellBookListIcon: mcIcon) and marks the guide's. Redrawn only when the cells,
        // their places or the player's own spells change. Never touches the game's cells: they are used again for others.
        private function spellMarks(w:int, win:DisplayObjectContainer, lists:Array):void {
            if (win == null || win.stage == null || !win.visible) {
                dropMarks(w); // closed: opened again it may list other spells
                return;
            }
            var spots:Object = {};
            var key:String = "";
            var next:String = "";
            if (guideSpells.length > 0) {
                var own:Object = {};
                for (var i:int = 0; i < 3; i++) {
                    var b:Object = host["mcSpell" + i];
                    own[spellOf(b != null ? b["mcIcon"] : null)] = true;
                }
                for each (var ln:String in lists) {
                    var list:DisplayObjectContainer = win[ln] as DisplayObjectContainer;
                    if (list != null && list.visible) {
                        spellCells(list, win, spots, 3);
                    }
                }
                for each (var g:String in guideSpells) {
                    var at:Rectangle = spots[g];
                    if (at == null || own[g]) {
                        continue;
                    }
                    if (next == "") {
                        next = g;
                    }
                    key += g + "," + Math.round(at.x) + "," + Math.round(at.y) + "," + Math.round(at.width) + ";";
                }
            }
            var layer:Sprite = markLayer[w];
            if (layer != null && layer.parent == win && win.getChildIndex(layer) != win.numChildren - 1) {
                win.setChildIndex(layer, win.numChildren - 1);
            }
            if (key == markKey[w] && (key == "" || (layer != null && layer.parent == win))) {
                return;
            }
            dropMarks(w);
            markKey[w] = key;
            if (key == "") {
                return;
            }
            layer = new Sprite();
            HudKit.noHit(layer);
            layer.mouseEnabled = false;
            layer.mouseChildren = false;
            for each (var m:String in guideSpells) {
                var r:Rectangle = spots[m];
                if (r == null || own[m]) {
                    continue;
                }
                own[m] = true; // a guide that names a spell twice marks it once
                var f:Sprite = new Sprite();
                HudKit.noHit(f);
                spellFrame(f, r, m == next);
                layer.addChild(f);
                if (m == next) {
                    var t:TextField = HudKit.textLike(host["mcHp5"] as TextField, 10, 0xFFD86A, "left");
                    t.text = "GUIDE";
                    var tw:Number = t.textWidth > 1 ? t.textWidth : 32;
                    t.width = tw + 6;
                    t.height = 18;
                    var tx:Number = Math.round(r.x + (r.width - tw) * 0.5);
                    var top:Number = Math.round(r.bottom - 16);
                    var plate:Shape = new Shape();
                    plate.graphics.beginFill(0x0B0D0E, 0.88);
                    plate.graphics.drawRect(tx - 4, top, tw + 8, 13);
                    plate.graphics.endFill();
                    layer.addChild(plate);
                    t.x = tx - 2;
                    t.y = Math.round(top + 6.5 - 2 - 0.64 * 10); // capitals' middle 2 + 0.64 x size below the field's top
                    layer.addChild(t);
                }
            }
            win.addChild(layer);
            markLayer[w] = layer;
        }

        private static function spellCells(c:DisplayObjectContainer, win:DisplayObject, out:Object, depth:int):void {
            for (var i:int = 0; i < c.numChildren; i++) {
                var d:DisplayObjectContainer = c.getChildAt(i) as DisplayObjectContainer;
                if (d == null || !d.visible) {
                    continue;
                }
                var ic:Object = d.getChildByName("mcIcon");
                if (ic != null) {
                    var n:String = spellOf(ic);
                    if (n != "") {
                        var a:Point = win.globalToLocal(d.localToGlobal(new Point(0, 0)));
                        var b:Point = win.globalToLocal(d.localToGlobal(new Point(SPELL_CELL, SPELL_CELL)));
                        out[n] = new Rectangle(a.x, a.y, b.x - a.x, b.y - a.y);
                    }
                } else if (depth > 0) {
                    spellCells(d, win, out, depth - 1);
                }
            }
        }

        // the spell a game icon shows: "vanquish" from .../Spell_Vanquish.dds, "" for none
        private static function spellOf(icon:Object):String {
            var u:String = HudKit.iconUrl(icon).toLowerCase();
            var i:int = u.lastIndexOf("spell_");
            var e:int = u.lastIndexOf(".");
            return i < 0 ? "" : e > i ? u.substring(i + 6, e) : u.substr(i + 6);
        }

        // a filled frame just inside the cell, never lineStyle
        private function spellFrame(f:Sprite, r:Rectangle, next:Boolean):void {
            var t:Number = 3;
            var x:Number = r.x + 2, y:Number = r.y + 2, w:Number = r.width - 4, h:Number = r.height - 4;
            f.graphics.beginFill(next ? 0xFFD24A : 0xF0B93A);
            f.graphics.drawRect(x, y, w, t);
            f.graphics.drawRect(x, y + h - t, w, t);
            f.graphics.drawRect(x, y + t, t, h - 2 * t);
            f.graphics.drawRect(x + w - t, y + t, t, h - 2 * t);
            f.graphics.endFill();
            if (next) {
                f.filters = glow;
            }
        }

        private static const SPELL_SELECT_GAP:Number = 10;

        // The Tab scoreboard at the HUD's size (Decade, 2026-12-25: "We still need to upscale the current version of
        // the scoreboard to match with our current HUD changes"). The game draws it in fixed pixels made for a
        // 1080-line screen, centred, so at 1440p it is small beside our HUD, which grows with the screen
        // (HudKit.scale). Found on the stage by its rows (the hud3 layer, whichever movie holds it) and scaled about
        // its own middle where it stands; nothing is moved to another parent (HudInfoPing and HudTeam find it by its
        // children within a depth, and hit-test its rows through getBounds, which follows the scale). Its
        // PositionOnScreen sets nothing (HUD_001's class), but whoever places it may set x and y again: a place that
        // isn't ours becomes the new base. Capped to 92 % of the width and 82 % of the height.
        // Now only with the setting "board": 0. Otherwise HudBoard lays the whole board out anew, its size included.
        private var tabBoard:HudBoard = new HudBoard();
        private var board:DisplayObjectContainer = null;
        private var boardKey:String = "";
        private var boardBaseX:Number = 0, boardBaseY:Number = 0, boardSetX:Number = NaN, boardSetY:Number = NaN;

        private function ultRank():int {
            return host != null ? ranks()[3] : 0;
        }

        private function fitBoard():void {
            try {
                if ((board == null || board.stage == null) && frames % 30 == 23 && stage != null) {
                    board = HudKit.findByChildren(stage, ["mcBlue0", "mcRed0", "mcCloseButton"], 9);
                    boardSetX = boardSetY = NaN;
                    boardKey = "";
                    if (board != null) {
                        HudKit.log("HUDPROBE scoreboard found " + board.name + " in " + (board.parent != null ? board.parent.name : "?") +
                            " at " + Math.round(board.x) + "," + Math.round(board.y) + " scale " + board.scaleX);
                    }
                }
                if (board == null || board.stage == null || !board.visible) {
                    return;
                }
                if (frames % 6 != 3 && boardKey != "") {
                    return; // every 6th frame, at once the first time
                }
                // a place we didn't set (first look, or the game placed it again) is the game's own
                if (isNaN(boardSetX) || Math.abs(board.x - boardSetX) > 1 || Math.abs(board.y - boardSetY) > 1) {
                    // whoever placed it placed it for scale 1 (it doesn't know ours)
                    boardBaseX = board.x;
                    boardBaseY = board.y;
                    boardKey = "";
                }
                var lb:Rectangle = board.getBounds(board); // its own units: the same at every scale
                if (lb.width < 50 || lb.height < 50) {
                    return;
                }
                var W:Number = stage.stageWidth, H:Number = stage.stageHeight;
                var k:Number = Math.max(1, HudKit.scale(stage, cfg));
                k = Math.min(k, W * 0.92 / lb.width, H * 0.82 / lb.height);
                k = Math.max(1, Math.round(k * 100) / 100);
                var key:String = k + "|" + Math.round(boardBaseX) + "|" + Math.round(boardBaseY) + "|" + W + "x" + H;
                if (key == boardKey) {
                    return;
                }
                boardKey = key;
                var cx:Number = lb.x + lb.width * 0.5, cy:Number = lb.y + lb.height * 0.5;
                board.scaleX = board.scaleY = k;
                board.x = Math.round(boardBaseX - cx * (k - 1));
                board.y = Math.round(boardBaseY - cy * (k - 1));
                boardSetX = board.x;
                boardSetY = board.y;
                HudKit.log("HUDPROBE scoreboard scale " + k + " size " + Math.round(lb.width) + "x" + Math.round(lb.height) +
                    " base " + Math.round(boardBaseX) + "," + Math.round(boardBaseY) + " at " + Math.round(board.x) + "," + Math.round(board.y));
            } catch (eB:Error) {
                HudKit.fail("bar.scoreboard", eB);
            }
        }

        private function onFrame(e:Event):void {
            frames++;
            if (!hooked && !off && parent != null && !HudKit.standDown(parent, cfg)) {
                HudKit.cloak(parent);
            }
            if (stage != null) {
                if (HudKit.matchBeat(stage, "002", "001")) {
                    dropCard(); // it sits on the stage, not in the panel: hidden panels don't take it along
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
            if (HudKit.spectating(parent) && (levels != "" || guideSpells.length > 0)) {
                levels = ""; // the guide is for the one who plays
                guideSpells = [];
            }
            if (lastPl != null) {
                placeSpellSelect();
                if (vqState < 3 && frames % 15 == 11) {
                    startVanquish();
                }
                if (HudKit.on(cfg, "board")) {
                    tabBoard.update(stage, parent, cfg, ultRank);
                } else {
                    fitBoard();
                }
                regenFollow();
                if (hooked) {
                    bigCooldowns(lastS);
                    try {
                        plusBeat();
                        rankBeat();
                    } catch (eR:Error) {
                        HudKit.fail("bar.ranks", eR);
                    }
                }
            }
            if (!hooked) {
                if (parent == null || parent["mcAbility0"] == null) {
                    return;
                }
                try {
                    hook();
                    hooked = true;
                    layout();
                    HudKit.here(this, letGo);
                    HudKit.uncloak(parent);
                } catch (err:Error) {
                    HudKit.fail("bar.hook", err);
                    HudKit.uncloak(parent);
                    removeEventListener(Event.ENTER_FRAME, onFrame);
                }
                return;
            }
            if (!HudKit.due(frames, stage, this)) {
                return;
            }
            try {
                layout();
            } catch (err2:Error) {
                HudKit.fail("bar.layout", err2);
                say("layout: " + err2.message);
            }
        }

        private function hook():void {
            host = parent;
            for each (var g:Array in GROUPS) {
                var grp:Object = HudKit.group(host, g, false, INNER[g[0]] as Array);
                if (grp != null) {
                    groups.push(grp);
                }
            }
            for (var i:int = 0; i < 4; i++) {
                var lvl:MovieClip = host["mcAbilityLvl" + i] as MovieClip;
                var pg:Object = null;
                if (lvl != null) {
                    var names:Array = [];
                    var step:Number = 0;
                    for (var k:int = 1; k <= 5; k++) {
                        var pip:DisplayObject = lvl["mcLevel" + k] as DisplayObject;
                        if (pip != null) {
                            names.push("mcLevel" + k);
                        }
                    }
                    // stand the row up: each pip turned upright, rank 1 at the bottom
                    var pos:Number = 0;
                    for (var k2:int = 0; k2 < names.length; k2++) {
                        var pp:DisplayObject = lvl[names[k2]] as DisplayObject;
                        pp.rotation = 90;
                        var b:Rectangle = pp.getBounds(lvl);
                        pp.x += 0 - b.x;
                        pp.y += -pos - b.height - b.y;
                        pos += b.height + Math.max(1, b.height * 0.35);
                    }
                    if (names.length > 0) {
                        pg = HudKit.group(lvl, names, true);
                    }
                }
                pips.push({group: pg, key: lvl != null ? lvl["mcKey"] as TextField : null});
                var lu:Object = host["mcLevelUp"];
                // with its burst, which the game plays as the "+" appears: it stayed behind at the old panel's place
                var pb:DisplayObject = lu != null ? lu["mcBurst" + i] as DisplayObject : null;
                pluses.push(lu != null && lu["mcRank" + i] != null ? HudKit.group(lu, ["mcRank" + i, "mcBurst" + i]) : null);
                if (pb != null) {
                    lu["mcBurst" + i] = pb;
                }
                // build 27 (Decade: "The plus buttons have tooltips when they shouldn't, that's what the ability icon
                // tooltips are for"): ours runs first on the same button and stops the game's rollover from opening
                // its box. The click (rank up) has its own listener and is untouched
                var rk:EventDispatcher = lu != null ? lu["mcRank" + i] as EventDispatcher : null;
                if (rk != null) {
                    rk.addEventListener(MouseEvent.ROLL_OVER, noPlusTip, false, 100);
                }
                var ab:EventDispatcher = host["mcAbility" + i] as EventDispatcher;
                if (ab != null) {
                    ab.addEventListener(MouseEvent.ROLL_OVER, onAbilityRollOver(i), false, 100);
                    ab.addEventListener(MouseEvent.ROLL_OUT, hoverOut, false, 0, false);
                    ab.addEventListener(MouseEvent.MOUSE_DOWN, onAbilityDown(i), false, 100);
                    ab.addEventListener(MouseEvent.CLICK, onAbilityClick(i), false, 100);
                }
            }
            // Reparent both timeline mask layers (mcSpellMask and mcLevelMask) out of AbilityPanel so Scaleform
            // stops applying their clipDepth masks to the spell unlock diamonds and grouped buttons below them.
            var unlock:DisplayObject = host["mcSpellUnlock"] as DisplayObject;
            var smask:Object = HudKit.group(host, ["mcSpellMask"]);
            if (smask != null) {
                smask.holder.visible = false;
                HudKit.noHit(smask.holder);
            }
            // the three diamonds are children of mcSpellUnlock, set for the old panel's spacing (build 11: they stood
            // off their slots): each is placed over its own slot, the old strip of empty diamonds behind them goes
            var un:DisplayObjectContainer = unlock as DisplayObjectContainer;
            if (un != null) {
                un.mask = null;
                for (var ui:int = 0; ui < un.numChildren; ui++) {
                    if (un.getChildAt(ui) is Shape) {
                        un.getChildAt(ui).visible = false;
                    }
                }
                for (var un0:int = 0; un0 < 3; un0++) {
                    var burst:DisplayObject = un["mcBurstSpell" + un0] as DisplayObject;
                    spellPluses.push(HudKit.group(un, ["mcSpell" + un0, "mcBurstSpell" + un0]));
                    if (burst != null) {
                        un["mcBurstSpell" + un0] = burst;
                    }
                }
            }
            // the health and resource numbers: centred on their bars (they sat low, on the bar's bottom edge) and the
            // slash as bright as the numbers
            var hb:Object = host["mcHpResource"];
            if (hb != null) {
                for each (var pair:Array in [["mcEmptyBar", ["mcCurHp", "mcHpDivider", "mcMaxHp"]],
                    ["mcResEmpty", ["mcCurRes", "mcResDivider", "mcMaxRes"]]]) {
                    var bar:DisplayObject = hb[pair[0]] as DisplayObject;
                    if (bar == null) {
                        continue;
                    }
                    var bb:Rectangle = bar.getBounds(hb as DisplayObject);
                    for each (var tn:String in pair[1]) {
                        var tf:TextField = hb[tn] as TextField;
                        if (tf == null) {
                            continue;
                        }
                        tf.y += (bb.y + bb.height * 0.5) - (tf.y + 2 + tf.textHeight * 0.5);
                        // the live look: normal letter spacing and a soft dark shadow (build 9: hard, blocky digits)
                        var nf:TextFormat = tf.defaultTextFormat;
                        if (nf.letterSpacing != 0) {
                            nf.letterSpacing = 0;
                            tf.defaultTextFormat = nf;
                            tf.setTextFormat(nf);
                        }
                        // no filter: these change many times a second in a fight, and a filter is drawn again each time

                    }
                }
            }
            var lmask:Object = HudKit.group(host, ["mcLevelMask"]);
            if (lmask != null) {
                lmask.holder.visible = false;
                HudKit.noHit(lmask.holder);
            }
            var luc:MovieClip = host["mcLevelUp"] as MovieClip;
            if (luc != null) {
                for (var li:int = 0; li < luc.numChildren; li++) {
                    var lo:DisplayObject = luc.getChildAt(li);
                    if (lo is Shape) {
                        lo.visible = false;
                    }
                }
            }
            var old:DisplayObject = host["mcMainBg"] as DisplayObject;
            if (old != null) {
                old.visible = false;
            }
            bg = new Sprite();
            HudKit.noHit(bg);
            bg.mouseEnabled = false;
            (host as MovieClip).addChildAt(bg, 0);
            // the plate's right end (consumables, ward, Recall), under this panel's own icons (see HudKit.END_X)
            bgEnd = new Sprite();
            HudKit.noHit(bgEnd);
            bgEnd.mouseEnabled = false;
            bgEndArt = new Sprite();
            HudKit.noHit(bgEndArt);
            bgEndArt.mouseEnabled = false;
            bgEndSlots = new Sprite();
            HudKit.noHit(bgEndSlots);
            bgEndSlots.mouseEnabled = false;
            bgEnd.addChild(bgEndArt);
            bgEnd.addChild(bgEndSlots);
            (host as MovieClip).addChildAt(bgEnd, 1);
            bgArt = new Sprite();
            HudKit.noHit(bgArt);
            bgArt.mouseEnabled = false;
            bg.addChild(bgArt);
            bgSlots = new Sprite();
            HudKit.noHit(bgSlots);
            bgSlots.mouseEnabled = false;
            bg.addChild(bgSlots);
            listenKeys();
            if (guideOn) {
                hookGuide();
            }
            if (HudKit.str(cfg, "debug", "0") == "1") {
                info = HudKit.textLike(host["mcHp5"] as TextField, 11, 0xFFFFFF, "left");
                info.width = 600;
                info.height = 120;
                info.multiline = true;
                info.wordWrap = true;
                info.background = true;
                info.backgroundColor = 0x000000;
                (host as MovieClip).addChild(info);
            }
        }

        // Q W E R and D F G (Decade, build 9: the game's teal letters were hard to read on some icons): off-white on
        // a small dark plate with a grey edge, readable on any Shaper's icon, lit or greyed
        private static function keyStyle(t:TextField):void {
            if (t == null) {
                return;
            }
            if (t.textColor != KEY_RGB) {
                t.textColor = KEY_RGB;
            }
            if (!t.background) {
                t.background = true;
                t.backgroundColor = HudKit.SLOT_FILL_RGB;
                t.border = true;
                t.borderColor = HudKit.SLOT_EDGE_RGB;
                t.filters = [new GlowFilter(0x000000, 1, 2, 2, 4, 1)];
            }
            var w:Number = Math.ceil(t.textWidth + 5);
            if (Math.abs(t.width - w) > 0.5) {
                t.width = w;
            }
        }

        // to the top of its parent (other parts are added later and would cover it)
        private static function raise(o:DisplayObject):void {
            if (o != null && o.parent != null && o.parent.getChildIndex(o) != o.parent.numChildren - 1) {
                o.parent.setChildIndex(o, o.parent.numChildren - 1);
            }
        }

        // the health (0) or resource (1) bar's track on the screen
        private var tracks:Array = [];
        private var tracksAt:int = -100;

        private var regenCopies:Array = [null, null];
        // build 17: the letters' lower part was cut by the plate's edge: the field runs past the plate (its gutters),
        // the letters are 65% of the plate's height
        // the letters sat 6 px above their field's centre (1359-1367 for a field centred at 1369): centred on the
        // plate now (1368.5)
        // build 29: the plate's visible art (box 52.5 + 22, art 62 % of it, centred), the letters centred in it
        private static const SPELL_TEXT:Array = [385, 56.7, 96, 13.6];
        private static const SPELL_TEXT_PX:Number = 10; // build 29 (build thread): capitals about 10 px at 1440
        private var spellText:TextField = null;

        // our own SPELL BOOK lettering over the stretched plate: the game's font (copied from its label), not stretched
        private function spellLabel(btn:DisplayObjectContainer, r:Rectangle, s:Number):void {
            if (btn == null) {
                return;
            }
            var own:TextField = btn.getChildByName("textField") as TextField;
            if (own == null) {
                for (var i:int = 0; i < btn.numChildren && own == null; i++) {
                    own = btn.getChildAt(i) as TextField;
                }
            }
            if (spellText == null || spellText.parent == null) {
                var model:TextField = own != null ? own : host["mcHp5"] as TextField;
                if (model == null) {
                    return;
                }
                // build 29: the font read once from the game's own label; never read back from our field
                spellFace = "$Header2";
                try {
                    var mf:flash.text.TextFormat = model.getTextFormat();
                    if (mf != null && mf.font != null && mf.font != "" && mf.font.toLowerCase().indexOf("times") < 0) {
                        spellFace = mf.font;
                    }
                    spellEmbed = model.embedFonts;
                } catch (eSf:Error) {
                }
                spellText = new TextField();
                spellKey = ""; // a new field (next match) is always laid out
                spellText.selectable = false;
                spellText.mouseEnabled = false;
                spellText.multiline = false;
                spellText.wordWrap = false;
                HudKit.noHit(spellText);
                spellText.text = "SPELL BOOK";
                host.addChild(spellText);
            }
            if (own != null && own.alpha != 0) {
                own.alpha = 0;
            }
            // build 29 (build 28: the letters on the plate's bottom edge; the line metrics and HudKit.textAt read
            // formats back, which this client answers wrongly): a new format every time, and the letters placed by
            // their size alone. r is the plate's visible art; their capitals' middle stands 2 + 0.64 of the size
            // below the field's top (measured in the build 28 picture, on the card's lines and on this label)
            var par:DisplayObjectContainer = spellText.parent;
            var tl:Point = par.globalToLocal(new Point(r.x, r.y));
            var br:Point = par.globalToLocal(new Point(r.right, r.bottom));
            var k:Number = (br.y - tl.y) / Math.max(1, r.height); // field units per screen pixel
            var px:Number = Math.max(7, SPELL_TEXT_PX * s);
            var size:int = Math.max(5, Math.round(px * k));
            var key:String = size + "|" + Math.round(tl.x) + "|" + Math.round(tl.y) + "|" + Math.round(br.x);
            if (key == spellKey) {
                return;
            }
            spellKey = key;
            if (spellText.scaleX != 1) spellText.scaleX = 1;
            if (spellText.scaleY != 1) spellText.scaleY = 1;
            var f:flash.text.TextFormat = new flash.text.TextFormat(spellFace, size, SPELL_TEXT_RGB, false, false, false, null, null, "left");
            spellText.embedFonts = spellEmbed;
            spellText.defaultTextFormat = f;
            spellText.setTextFormat(f);
            var tw:Number = spellText.textWidth > 1 ? spellText.textWidth + 6 : size * 0.62 * 10 + 6;
            spellText.width = tw;
            spellText.height = Math.round(size * 1.5 + 4);
            spellText.x = Math.round(((tl.x + br.x) * 0.5 - tw * 0.5) * 4) / 4;
            spellText.y = Math.round(((tl.y + br.y) * 0.5 - 2 - 0.64 * size) * 4) / 4;
            if (spellLogs < 6) {
                spellLogs++;
                var lb:Rectangle = spellText.getBounds(stage);
                HudKit.log("HUDPROBE spell book plate " + Math.round(r.x) + "," + Math.round(r.y) + " " + Math.round(r.width) + "x" + Math.round(r.height) +
                    " letters size " + size + " field " + Math.round(lb.x) + "," + Math.round(lb.y) + " " + Math.round(lb.width) + "x" + Math.round(lb.height) +
                    " textW=" + Math.round(spellText.textWidth) + " textH=" + Math.round(spellText.textHeight) + " font=" + spellFace);
            }
        }

        private var spellFace:String = "$Header2";
        private var spellEmbed:Boolean = true;
        private var spellKey:String = "";
        private var spellLogs:int = 0;
        private static const SPELL_TEXT_RGB:uint = 0xE8D9A8;

        private function regenCopy(j:int, gt:TextField):TextField {
            var t:TextField = regenCopies[j];
            if (t == null || t.parent == null) {
                t = regenCopies[j] = HudKit.textLike(gt, 10, gt.textColor, "right");
                if (gt.filters != null && gt.filters.length > 0) {
                    t.filters = gt.filters; // the game's glow, set once (the text changes rarely)
                }
                host.addChild(t);
            }
            if (gt.alpha != 0) {
                gt.alpha = 0;
            }
            return t;
        }

        // every frame: the copy follows the game's text
        private function regenFollow():void {
            for (var j:int = 0; j < 2; j++) {
                var t:TextField = regenCopies[j];
                var gt:TextField = host != null ? host[j == 0 ? "mcHp5" : "mcMp5"] as TextField : null;
                if (t != null && gt != null && t.text != gt.text) {
                    t.text = gt.text;
                }
            }
        }

        private function regenTrack(j:int):Rectangle {
            if (frames - tracksAt < 30 && tracks.length == 2) {
                return tracks[j];
            }
            tracksAt = frames;
            tracks = [trackNow(0), trackNow(1)];
            return tracks[j];
        }

        private function trackNow(j:int):Rectangle {
            var hb:Object = host["mcHpResource"];
            var bar:DisplayObject = hb != null ? hb[j == 0 ? "mcEmptyBar" : "mcResEmpty"] as DisplayObject : null;
            return bar != null && bar.stage != null ? HudKit.seen(bar, bar.stage) : null;
        }

        // Resource blocks (Decade, build 9: ammo and stack resources need clear blocks; Renzo 5, Sakari 10 ...): the
        // game draws the dividers itself (HealthResource.SetResourceTicks, the Shaper's resourceChunks) as hairlines
        // that vanish in the smaller bar. A dark glow on its tick layer widens each one to a readable gap; Shapers
        // without chunks have no lines, so nothing shows.
        public static function blocks(hr:Object):void {
            var tc:DisplayObject = hr != null ? hr["mcResTickContainer"] as DisplayObject : null;
            // no glow on the game's tick layer any more (it is drawn again on every change of the bar; the gaps and
            // rims come from HudKit.resourceBlocks)
            if (tc != null && tc.filters != null && tc.filters.length > 0) {
                tc.filters = [];
            }
        }

        // C and Ctrl+C through the stage, strong listeners, tried again from layout() until the panel is on it
        private var keysOn:Boolean = false;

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
            // build 23: Ctrl is the stats key and also the ping (Ctrl + click): a press with Ctrl down is not a tap
            stage.addEventListener(MouseEvent.MOUSE_DOWN, onPressForStats, true, 0, false);
        }

        private function probes():void {
            listenKeys();
            blocks(host["mcHpResource"]);
            var chunks:Object = HudKit.CHUNKS[myClass()];
            HudKit.resourceBlocks(host["mcHpResource"], chunks != null ? int(chunks) : 0, 4);
            for each (var n:String in ["mcHpResource", "mcAbility0", "mcAbility3", "mcPassive", "mcSpell0", "mcSpellBtn", "mcLevelUp", "mcCons0", "mcWard"]) {
                HudKit.probe("bar." + n, host[n] as DisplayObject);
            }
        }

        private function layout():void {
            try {
                probes();
            } catch (eP:Error) {
                HudKit.fail("bar.probes", eP);
            }
            for (var kk:int = 0; kk < 3; kk++) {
                keyStyle(host["mcKeySpell" + kk] as TextField);
            }
            var s:Number = HudKit.scale(stage, cfg);
            var pl:Rectangle = HudKit.plate(stage, s);
            lastPl = pl;
            lastS = s;
            // the frame behind the middle section (no side caps: HudShaper's sections close it): the flat frame,
            // the stone over it as soon as its texture shows, the slots over both
            // build 14: rounded (a sub-pixel jitter of the plate rebuilt the art)
            var key:String = Math.round(pl.x) + "," + Math.round(pl.y) + "," + Math.round(pl.width) + "," + Math.round(pl.height);
            if (key != bgKey) {
                bgKey = key;
                var w:Number = (HudKit.SPLIT_R - HudKit.SPLIT_L) * s, h:Number = pl.height;
                var band:Array = [HudKit.BORDER_S * s, HudKit.BORDER_T * s, HudKit.BORDER_S * s, HudKit.BORDER_B * s];
                bg.graphics.clear();
                bg.scaleX = bg.scaleY = 1;
                HudKit.flat(bg.graphics, w, h, band, false, false);
                HudKit.nineArt(bgArt, HudKit.ATLAS_MINIMAP, HudKit.MM_BODY, w, h, HudKit.BODY_SLICE, band, false, false);
                bgSlots.graphics.clear();
                for each (var sn:String in SLOTS) {
                    var ss:Array = SPOTS[sn];
                    HudKit.slot(bgSlots.graphics, (ss[0] - HudKit.SPLIT_L - 1) * s, (ss[1] - 1) * s, (ss[2] + 2) * s, (ss[3] + 2) * s);
                }
                var ew:Number = (HudKit.PLATE_W - HudKit.END_X) * s;
                bgEnd.graphics.clear();
                bgEnd.scaleX = bgEnd.scaleY = 1;
                HudKit.flat(bgEnd.graphics, ew, h, band, false, true);
                HudKit.nineArt(bgEndArt, HudKit.ATLAS_MINIMAP, HudKit.MM_BODY, ew, h, HudKit.BODY_SLICE, band, false, true);
                bgEndSlots.graphics.clear();
                for each (var es:Array in END_SLOTS) {
                    HudKit.slot(bgEndSlots.graphics, (es[0] - HudKit.END_X - 1) * s, (es[1] - 1) * s, (es[2] + 2) * s, (es[3] + 2) * s);
                }
            }
            HudKit.pin(bg, new Point(pl.x + HudKit.SPLIT_L * s, pl.y));
            HudKit.pin(bgEnd, new Point(pl.x + HudKit.END_X * s, pl.y));
            var showStats:Boolean = HudKit.statsOpen(stage);
            for each (var grp:Object in groups) {
                var spot:Array = SPOTS[grp.name];
                if (spot == null) {
                    continue;
                }
                var spellBtn:Boolean = grp.name == "mcSpellBtn";
                HudKit.fit(grp, HudKit.at(pl, s, spot[0], spot[1], spot[2], spot[3]), spellBtn);
                if (spellBtn) {
                    spellLabel(grp.anchor as DisplayObjectContainer, HudKit.at(pl, s, SPELL_TEXT[0], SPELL_TEXT[1], SPELL_TEXT[2], SPELL_TEXT[3]), s);
                }
                // Decade (build 13): the icons looked too dark. The game dims a button it can't use (Enabled false);
                // it stays dimmed, just less
                var an:DisplayObject = grp.anchor as DisplayObject;
                // build 14: only the item slots; abilities not leveled must stay blacked out (Decade)
                var itemSlot:Boolean = String(grp.name).indexOf("mcCons") == 0 || String(grp.name).indexOf("mcItem") == 0;
                if (itemSlot && an != null && an.alpha > 0.05 && an.alpha < ICON_MIN_ALPHA) {
                    an.alpha = ICON_MIN_ALPHA;
                }
            }
            for (var i:int = 0; i < 4; i++) {
                var sp:Array = SPOTS["mcAbility" + i];
                var p:Object = pips[i];
                if (p.group != null) {
                    // the game's pips stay (ranks() reads them), unseen: ours are drawn in their place
                    HudKit.fit(p.group, HudKit.at(pl, s, sp[0] + PIP_COL[0], sp[1] + PIP_COL[1], PIP_COL[2], PIP_COL[3]));
                    if (p.group.holder.alpha != 0) {
                        p.group.holder.alpha = 0;
                    }
                }
                if (p.key != null) {
                    // once per size, or when the game moved it: keyStyle() narrows the field to its letter, so placing it
                    // again each time drew its shadow anew each time
                    // build 26 (build 25, 150 %: the letters sat on the HP bar): HudInfoPing's wrap rescales the bar after
                    // we placed them, which moves them on screen without changing their own x. So the screen spot counts too
                    var kr:Rectangle = HudKit.at(pl, s, sp[0] + KEY_BOX[0], sp[1] + KEY_BOX[1], KEY_BOX[2], KEY_BOX[3]);
                    var kp:Point = p.key.parent != null ? p.key.parent.localToGlobal(new Point(p.key.x, p.key.y)) : null;
                    var moved:Boolean = kp != null && (Math.abs(kp.x - kr.x) > 1.5 || Math.abs(kp.y - kr.y) > 1.5);
                    if (p.at != key || Math.abs(p.key.x - p.kx) > 0.5 || moved) {
                        HudKit.textAt(p.key, kr, 10 * s, "left");
                        p.at = key;
                        p.kx = p.key.x;
                    }
                    keyStyle(p.key);
                }
                if (pluses[i] != null) {
                    // on what the "+" draws (its bounds take in the glow), the same size and line as the spells' (Decade:
                    // "triangles for level up look clean and aligned")
                    centred(pluses[i], HudKit.at(pl, s, sp[0] + PLUS_BOX[0], sp[1] + PLUS_BOX[1], PLUS_BOX[2], PLUS_BOX[3]));
                }
            }
            for (var su:int = 0; su < spellPluses.length; su++) {
                var ss2:Array = SPOTS["mcSpell" + su];
                centred(spellPluses[su], HudKit.at(pl, s, ss2[0] + SPELL_PLUS[0], ss2[1] + SPELL_PLUS[1], SPELL_PLUS[2], SPELL_PLUS[3]));
            }
            var regenInBar:Boolean = HudKit.on(cfg, "regenInBar");
            var boxes:Array = [HP5_BOX, MP5_BOX];
            var regen:Array = ["mcHp5", "mcMp5"];
            for (var j:int = 0; j < 2; j++) {
                var gt:TextField = host[regen[j]] as TextField;
                if (gt == null) {
                    continue;
                }
                // build 16 (Decade): "+5" flickered: the game keeps setting its own field's place and visibility, we set
                // ours every 6th frame. The game's field now stays where the game wants it, unseen (alpha 0), and a copy
                // of ours shows its text in the bar (regenCopy, its text copied every frame)
                var t:TextField = regenCopy(j, gt);
                var rv:Number = Number(Str.keep(gt.text, Str.DIGITS + "."));
                var show:Boolean = (regenInBar && gt.text != "" && !(rv == 0)) || showStats;
                if (t.visible != show) {
                    t.visible = show;
                }
                if (regenInBar) {
                    // both at the right end of their own bar, same right edge, same size (from the thinner bar), the
                    // middle of each bar: read from the game's tracks at run time (Decade, build 9: not in line, +50.0
                    // cut in half). The game's own field, font and glow; only its place and size are set.
                    var track:Rectangle = regenTrack(j);
                    if (track != null) {
                        var rsz:Number = Math.max(8, Math.min(regenTrack(0) != null ? regenTrack(0).height : track.height,
                            regenTrack(1) != null ? regenTrack(1).height : track.height) * 0.8);
                        HudKit.textAt(t, new Rectangle(track.right - 80 * s, track.y + (track.height - rsz * 1.4) * 0.5,
                            78 * s, rsz * 1.4), rsz, "right");
                    } else {
                        var bx:Array = boxes[j];
                        HudKit.textAt(t, HudKit.at(pl, s, bx[0], bx[1], bx[2], bx[3]), 9 * s, "right");
                    }
                }
            }
            if (frames % 60 == 0 && levels == "") {
                askPinned();
            }
            keepWard(s, pl);
            if (frames % 15 == 0) {
                bigCooldowns(s);
            }
            drawMarks(s, pl); // a new place or size (a new rank: rankBeat, at once)
            try {
                watchRanks();
                pollHover();
                abilityTip(s, pl); // build 21: not only with the guide on
            } catch (eT:Error) {
                HudKit.fail("bar.tip", eT);
            }
            if (guideOn) {
                guideFrame(s, pl);
            }
            if (info != null && frames % 30 == 0) {
                var lines:Array = ["HudBar s=" + s.toFixed(3) + " plate=" + pl + " art pieces=" + (bgArt != null ? bgArt.numChildren : 0),
                    HudKit.atlasLog.join("\n"),
                    "guide: channel " + (HudKit.connected ? "open" : "closed") + ", levels " +
                    (levels == "" ? "-" : levels) + ", ranks " + ranks().join("/") + ", next " + (nextIdx < 0 ? "-" : SKILLS.charAt(nextIdx))];
                for each (var g2:Object in groups) {
                    lines.push(g2.name + " " + g2.ra);
                }
                info.text = lines.join("\n");
                HudKit.pin(info, new Point(pl.x, pl.y - 130 * s));
            }
        }

        // fits a rank-up diamond on what it really draws, read once it is on the screen (its bounds take in the glow and
        // the dust)
        private function centred(g:Object, r:Rectangle):void {
            if (g == null) {
                return;
            }
            var a:DisplayObject = g.anchor;
            if (g.read !== true && a != null && a.visible) {
                var c:DisplayObjectContainer = a as DisplayObjectContainer;
                var u:Rectangle = null;
                for (var i:int = 0; c != null && i < c.numChildren; i++) {
                    var k:DisplayObject = c.getChildAt(i);
                    if (k.name == "mcGlow" || k.name == "mcDust") {
                        continue;
                    }
                    var b:Rectangle = k.getBounds(g.holder);
                    if (b.width > 0 && b.height > 0) {
                        u = u == null ? b : u.union(b);
                    }
                }
                if (u != null) {
                    g.ra = u;
                    g.read = true;
                }
            }
            HudKit.fit(g, r);
        }

        // The rank marks (mock v5.16): a column on each ability's left edge, as many as its ranks (5, R 3), filled from
        // the bottom, gold when ranked, dark with an edge when not. Drawn in screen pixels from ranks(), again only when
        // something changed.
        private function drawMarks(s:Number, pl:Rectangle):void {
            if (marks == null) {
                marks = new Sprite();
                HudKit.noHit(marks);
                marks.mouseEnabled = false;
                (host as MovieClip).addChild(marks);
            }
            var have:Array = ranks();
            var key:String = have.join(",") + pl;
            HudKit.pin(marks, new Point(0, 0));
            if (key == marksKey) {
                return;
            }
            marksKey = key;
            var g:flash.display.Graphics = marks.graphics;
            g.clear();
            for (var i:int = 0; i < 4; i++) {
                for (var k:int = 0; k < MAX_RANK[i]; k++) {
                    var m:Rectangle = markAt(s, pl, i, k);
                    var on:Boolean = k < have[i];
                    g.beginFill(on ? MARK_ON_RGB : HudKit.SLOT_EDGE_RGB);
                    g.drawRect(m.x, m.y, m.width, m.height);
                    g.endFill();
                    if (!on) {
                        g.beginFill(HudKit.SLOT_FILL_RGB);
                        g.drawRect(m.x + 1, m.y + 1, Math.max(1, m.width - 2), Math.max(1, m.height - 2));
                        g.endFill();
                    }
                }
            }
        }

        // where ability i's mark for rank k + 1 is on the screen
        private static function markAt(s:Number, pl:Rectangle, i:int, k:int):Rectangle {
            var sp:Array = SPOTS["mcAbility" + i];
            var col:Rectangle = HudKit.at(pl, s, sp[0] + PIP_COL[0], sp[1] + PIP_COL[1], PIP_COL[2], PIP_COL[3]);
            var n:int = MAX_RANK[i], gap:Number = Math.max(1, Math.round(2 * s));
            var mh:Number = (col.height - (n - 1) * gap) / n;
            return new Rectangle(Math.round(col.x), Math.round(col.bottom - (k + 1) * mh - k * gap),
                Math.max(2, Math.round(col.width)), Math.max(2, Math.round(mh)));
        }

        // Every frame: a pip the game lit or put out shows at once (the marks used to wait for a layout that was also a
        // 15th frame, up to a second at the movie's 30 frames), and one new rank gets its flash and sound.
        private function rankBeat():void {
            var now:int = getTimer();
            if (fxAt >= 0) {
                stepRankFx(now);
            }
            var mask:int = 0, bit:int = 1, i:int;
            for (i = 0; i < 4; i++) {
                var lvl:Object = host["mcAbilityLvl" + i];
                for (var k:int = 1; k <= 5; k++) {
                    var pip:DisplayObject = lvl != null ? lvl["mcLevel" + k] as DisplayObject : null;
                    if (pip != null && pip.visible) {
                        mask |= bit;
                    }
                    bit <<= 1;
                }
            }
            if (rankTop == null) {
                ranksFrom = now;
            }
            var settling:Boolean = now - ranksFrom < RANK_SETTLE_MS || HudKit.spectating(parent);
            var waiting:Boolean = rankLowAt[0] + rankLowAt[1] + rankLowAt[2] + rankLowAt[3] > 0;
            if (mask == pipMask && rankTop != null && !settling && !waiting) {
                return;
            }
            var changed:Boolean = mask != pipMask;
            pipMask = mask;
            var have:Array = ranks();
            if (changed) {
                drawMarks(lastS, lastPl);
            }
            if (rankTop == null || settling) {
                rankTop = have;
                rankLowAt = [0, 0, 0, 0];
                return;
            }
            var up:int = -1, ups:int = 0;
            for (i = 0; i < 4; i++) {
                if (have[i] > rankTop[i]) {
                    ups += have[i] - rankTop[i];
                    up = i;
                    rankTop[i] = have[i];
                }
                if (have[i] == rankTop[i]) {
                    rankLowAt[i] = 0;
                } else if (rankLowAt[i] == 0) {
                    rankLowAt[i] = now;
                } else if (now - rankLowAt[i] > RANK_BACK_MS) {
                    rankTop[i] = have[i];
                    rankLowAt[i] = 0;
                }
            }
            if (ups == 1) { // several at once: the ranks of a rejoined match
                rankUp(up, have[up] - 1, now);
            }
        }

        private function rankUp(i:int, k:int, now:int):void {
            var snd:String = HudKit.str(cfg, "rankSound", RANK_SOUND);
            if (snd != "0" && snd != "") {
                try {
                    ExternalInterface.call("Global.PlaySound", "hud", snd);
                } catch (err:Error) {
                    HudKit.fail("bar.rankSound", err);
                }
            }
            if (marks == null) {
                return;
            }
            if (fx == null) {
                fx = new Sprite();
                HudKit.noHit(fx);
                fx.addChild(new Shape());
                fxBurst = newBurst();
                if (fxBurst != null) {
                    HudKit.noHit(fxBurst);
                    fx.addChild(fxBurst);
                }
                marks.addChild(fx);
            }
            var m:Rectangle = markAt(lastS, lastPl, i, k);
            fx.x = m.x + m.width * 0.5;
            fx.y = m.y + m.height * 0.5;
            var sh:Shape = fx.getChildAt(0) as Shape;
            var g:flash.display.Graphics = sh.graphics;
            g.clear();
            var rings:Array = [[5, 0xFFD24A, 0.1], [3.8, 0xFFD24A, 0.13], [2.7, 0xFFD24A, 0.18], [1.6, 0xFFD24A, 0.26],
                [0.5, 0xFFF9E0, 1]]; // a soft glow in steps, then the mark itself
            for each (var ring:Array in rings) {
                var o:Number = ring[0] * lastS;
                g.beginFill(ring[1], ring[2]);
                g.drawRect(-m.width * 0.5 - o, -m.height * 0.5 - o, m.width + 2 * o, m.height + 2 * o);
                g.endFill();
            }
            if (fxBurst != null) {
                var bs:Number = lastS * 0.8;
                fxBurst.scaleX = fxBurst.scaleY = bs;
                fxBurst.x = -RANK_BURST_AT[0] * bs;
                fxBurst.y = -RANK_BURST_AT[1] * bs;
                fxBurst.gotoAndPlay(RANK_BURST_FROM);
            }
            fxAt = now;
            fx.visible = true;
            stepRankFx(now);
        }

        // the flash starts large and white, shrinks onto the mark, then fades to its gold
        private function stepRankFx(now:int):void {
            var t:int = now - fxAt;
            if (t >= RANK_FX_MS) {
                endRankFx();
                return;
            }
            var sh:DisplayObject = fx.getChildAt(0);
            var a:Number = Math.min(1, t / RANK_FLASH_MS), z:Number = 1 + 0.8 * (1 - a) * (1 - a);
            sh.scaleX = sh.scaleY = z;
            sh.alpha = t < RANK_FLASH_MS ? 1 : 1 - (t - RANK_FLASH_MS) / (RANK_FX_MS - RANK_FLASH_MS);
        }

        private function endRankFx():void {
            fxAt = -1;
            if (fx != null) {
                fx.visible = false;
            }
            if (fxBurst != null) {
                fxBurst.stop();
            }
        }

        // another of the burst the movie holds for its "+" signs; null: the flash alone
        private function newBurst():MovieClip {
            try {
                var b:Object = host["mcLevelUp"]["mcBurst0"];
                var c:Class = getDefinitionByName(getQualifiedClassName(b)) as Class;
                return new c() as MovieClip;
            } catch (err:Error) {
                HudKit.fail("bar.burst", err);
            }
            return null;
        }

        public static const OUTLINE:Array = [new GlowFilter(0x000000, 1, 2, 2, 3, 1)];

        // the HP number (mcHpResource.mcCurHp): the font every HUD timer takes
        private function hpModel():TextField {
            var hb:Object = host != null ? host["mcHpResource"] : null;
            return hb != null ? hb["mcCurHp"] as TextField : null;
        }

        // Cooldown text (CooldownIconButton.mcTimeLeft) scaled to each slot's box width and digit count,
        // then centered inside mcIcon so numbers never overflow into neighboring slots.
        private function bigCooldowns(s:Number):void {
            if (host == null) {
                return;
            }
            var sk:int = Math.round(s * 100);
            for each (var n:String in TIMED) {
                var b:Object = host[n];
                if (b == null || b["mcTimeLeft"] == null) {
                    continue;
                }
                var t:TextField = b["mcTimeLeft"] as TextField;
                var txt:String = t.text != null ? t.text : "";
                if (cdKey[n] === txt && cdSize[n] == sk) {
                    continue; // every frame: no new string for the check
                }
                var screenScale:Number = t.transform.concatenatedMatrix.a;
                if (screenScale <= 0) {
                    continue;
                }
                var sp:Array = SPOTS[n] as Array;
                var boxW:Number = sp != null ? Number(sp[2]) : 44;
                var len:int = txt.length;
                var frac:Number = len >= 4 ? 0.28 : (len == 3 ? 0.34 : 0.42);
                var targetPx:Number = Math.min(cdPx * (boxW / 44), boxW * frac);
                var want:Number = Math.max(6, Math.round(targetPx * s / screenScale));

                var pic:DisplayObject = b["mcIcon"] as DisplayObject;
                var ib:Rectangle = (pic != null && b is DisplayObject) ? pic.getBounds(b as DisplayObject) : null;
                if (ib == null || ib.width <= 4 || ib.height <= 4) {
                    ib = new Rectangle(0, 0, 32, 32);
                }

                var fontName:String = "";
                var embed:Boolean = t.embedFonts;
                var hpf:TextField = hpModel();
                if (hpf != null) {
                    try {
                        var hf:TextFormat = hpf.getTextFormat();
                        if (hf != null && hf.font != null && hf.font != "") {
                            fontName = String(hf.font);
                            embed = hpf.embedFonts;
                            HudKit.timerFont = fontName;
                            HudKit.timerEmbed = embed;
                        }
                    } catch (eF:Error) {
                    }
                }
                if (fontName == "") {
                    var curF:TextFormat = t.defaultTextFormat;
                    if (curF != null && curF.font != null) {
                        fontName = String(curF.font);
                    }
                }

                t.embedFonts = embed;
                t.wordWrap = false;
                t.multiline = false;
                t.width = ib.width * 2;
                t.height = ib.height * 2;
                var f:TextFormat = new TextFormat(fontName != "" ? fontName : null, want, 0xFFFFFF, true, false, false, null, null, "center");
                t.defaultTextFormat = f;
                t.setTextFormat(f);
                t.textColor = 0xFFFFFF;
                t.filters = OUTLINE;

                var maxW:Number = ib.width * 0.86;
                if (len > 0 && t.textWidth > maxW && maxW > 4) {
                    want = Math.max(6, Math.floor(want * maxW / t.textWidth));
                    f = new TextFormat(fontName != "" ? fontName : null, want, 0xFFFFFF, true, false, false, null, null, "center");
                    t.defaultTextFormat = f;
                    t.setTextFormat(f);
                    if (t.textWidth > maxW && want > 6) {
                        want = Math.max(6, want - 1);
                        f = new TextFormat(fontName != "" ? fontName : null, want, 0xFFFFFF, true, false, false, null, null, "center");
                        t.defaultTextFormat = f;
                        t.setTextFormat(f);
                    }
                }

                if (len > 0 && t.textWidth > 1) {
                    var tw:Number = Math.min(ib.width, t.textWidth + 6);
                    var th:Number = Math.min(ib.height, Math.max(t.textHeight + 6, want * 1.35));
                    t.width = tw;
                    t.height = th;
                    t.x = ib.x + (ib.width - tw) * 0.5;
                    t.y = ib.y + (ib.height - th) * 0.5;
                } else {
                    var eh:Number = Math.min(ib.height, Math.max(ib.height * 0.65, want * 1.45));
                    t.width = ib.width;
                    t.height = eh;
                    t.x = ib.x;
                    t.y = ib.y + (ib.height - eh) * 0.5;
                }
                cdKey[n] = txt;
                cdSize[n] = sk;
            }
        }

        // C held: stats shown while it is down. Ctrl+C (or C with "stats toggle"): open until pressed again. The key
        // repeats while held, so only the first down counts.
        private function onKey(e:KeyboardEvent):void {
            if (e.keyCode == KEY_ALT) {
                altDown = e.type == KeyboardEvent.KEY_DOWN; // Alt: the tooltip's deep layer (mock)
            }
            // build 23: the stats keys on the shared clip (both movies feed it, whichever gets C)
            HudKit.statsKey(stage, e, "bar", HudKit.str(cfg, "stats", "hold") == "toggle");
        }

        // build 22: a lost key-up (window loses focus) never leaves the stats open
        // build 22: ONE lock for both movies (HUD_001 and HUD_002 share no statics), on the stage clip; HudShaper
        // alone changes it (pin, Ctrl+C, double-tap C), HudBar only reads it
        private function get statsLocked():Boolean {
            return HudKit.statsLocked(stage);
        }


        private function onPressForStats(e:MouseEvent):void {
            HudKit.statsCancel(stage, "a click");
        }

        private var ranksSeen:String = "";

        // a rank-up (Ctrl + an ability key) while Ctrl is down is not a stats tap
        private function watchRanks():void {
            var r:String = ranks().join("");
            if (r != ranksSeen) {
                if (ranksSeen != "") {
                    HudKit.statsCancel(stage, "a rank-up");
                }
                ranksSeen = r;
            }
        }

        private function onDeactivate(e:Event):void {
            HudKit.statsReset(stage);
        }

        // ---- ability tooltip (HUD mock, v5.25) ----
        // Build 19 (Decade: the tooltips don't work as in the mock; the guide box stood beside the game's tooltip and
        // under it). The game's own tooltip (maxis.ToolTip, built by ToolTipHelpers.BuildTooltipFromAbilityNameWith-
        // RankUpText) is filled again with the mock's lines, in its own layout, font and colours: on hover the live
        // lines (cost | cast time, name | rank, range, cooldown, description), one compact line per value that changes
        // by rank (your rank bright), one guide line and "More  ALT"; with Alt held, the next rank's changes and the
        // guide's full order and tip. The box grows upward: its bottom edge stays where the game put it. Values the
        // game doesn't hand the HUD (ability type, damage type, scaling, cooldown after Haste) are left out.
        private static const KEY_ALT:uint = 18;
        private static const TT_BODY:uint = 14211288, TT_NAME:uint = 16777113;
        private var altDown:Boolean = false;
        private var tipObj:Object = null;
        private var tipFor:int = -1;
        private var tipKey:String = "";
        private var tipData:Object = null;
        private var tipLooks:int = 0;
        private var tipLogged:int = 0;
        private var tipOff:Boolean = false;
        private var tipSaid:Object = {};

        private static function lineFmt(rgb:uint, size:Number, rule:Boolean = false, align:Number = 0):Object {
            var C:Class = getDefinitionByName("maxis.LineFormatData") as Class;
            return new C(rgb, "$Body", size, false, rule, false, false, false, true, 65280, -1, 0.5, align);
        }

        // the tooltip the ability's button holds (CooldownIconButton.Tooltip)
        private function buttonTip(i:int):Object {
            try {
                var t:Object = host["mcAbility" + i]["Tooltip"];
                return t != null && (t as DisplayObject).stage != null ? t : null;
            } catch (e:Error) {
            }
            return null;
        }

        private static function findTip(c:DisplayObjectContainer, depth:int):Object {
            if (c == null || depth > 9) {
                return null;
            }
            for (var i:int = c.numChildren - 1; i >= 0; i--) {
                var k:DisplayObject = c.getChildAt(i);
                if (k == null || !k.visible) {
                    continue;
                }
                // maxis.ToolTip or any class made from it (the ability buttons' hover may use its own): what counts is
                // that it lays out from ToolTipData
                var isTip:Boolean = getQualifiedClassName(k) == "maxis::ToolTip";
                if (!isTip) {
                    try {
                        isTip = k["applyData"] is Function && k["textContainer"] !== undefined;
                    } catch (eK:Error) {
                    }
                }
                if (isTip) {
                    return k;
                }
                var f:Object = findTip(k as DisplayObjectContainer, depth + 1);
                if (f != null) {
                    return f;
                }
            }
            return null;
        }

        private static function ask(fn:String, a:*, b:* = null):String {
            try {
                var v:* = b == null ? ExternalInterface.call(fn, a) : ExternalInterface.call(fn, a, b);
                return v == null ? "" : String(v);
            } catch (e:Error) {
            }
            return "";
        }

        // plain text of a description: no tags, no "(+19)" scaling parts
        private static function plain(t:String):String {
            var out:String = "";
            var tag:Boolean = false, par:int = 0;
            for (var i:int = 0; i < t.length; i++) {
                var ch:String = t.charAt(i);
                if (ch == "<") {
                    tag = true;
                } else if (ch == ">") {
                    tag = false;
                } else if (!tag) {
                    if (ch == "(") {
                        par++;
                    } else if (ch == ")") {
                        par = Math.max(0, par - 1);
                    } else if (par == 0) {
                        out += ch;
                    }
                }
            }
            return out;
        }

        // the numbers of a text, each with the two words after it: [[value, "label"], ...]
        private static function numbers(t:String):Array {
            var out:Array = [];
            var i:int = 0;
            while (i < t.length) {
                var ch:String = t.charAt(i);
                if (Str.DIGITS.indexOf(ch) >= 0) {
                    var v:String = "";
                    while (i < t.length && (Str.DIGITS + ".").indexOf(t.charAt(i)) >= 0) {
                        v += t.charAt(i);
                        i++;
                    }
                    if (v.charAt(v.length - 1) == ".") {
                        v = v.substr(0, v.length - 1);
                    }
                    var words:Array = [];
                    var w:String = "";
                    var j:int = i;
                    while (j < t.length && words.length < 2) {
                        var c:String = t.charAt(j).toLowerCase();
                        if (c >= "a" && c <= "z") {
                            w += t.charAt(j);
                        } else if (w != "") {
                            words.push(w);
                            w = "";
                            if (c != " " && c != "%") {
                                break;
                            }
                        } else if (c != " " && c != "%") {
                            break;
                        }
                        j++;
                    }
                    if (w != "" && words.length < 2) {
                        words.push(w);
                    }
                    var lb:String = words.join(" ");
                    out.push([v, lb != "" ? lb.charAt(0).toUpperCase() + lb.substr(1) : "Value"]);
                } else {
                    i++;
                }
            }
            return out;
        }

        private function rankRows(id:String, max:int, rank:int):Array {
            // build 24 (build 23 log: rows=0 every time): GetAbilityDescription's second argument is an object id, not
            // a rank (ToolTipHelpers), so per-rank texts never came. The game's own rank-up lines come from
            // GetAbilityDescriptionAndRankUpText(id): {abilityDescription, rankUpTextArray [{lhsText, rhsText}]}
            var game:Array = [];
            try {
                var o:Object = ExternalInterface.call("Global.GetAbilityDescriptionAndRankUpText", id);
                if (o != null && o.rankUpTextArray != null) {
                    for each (var ru:Object in o.rankUpTextArray) {
                        if (ru != null && game.length < 6) {
                            game.push("<font color='#9AA7B0'>" + String(ru.lhsText) + "</font>  " + rankVals(String(ru.rhsText), max, rank));
                        }
                    }
                }
                if (!tipSaid["rankup" + id]) {
                    tipSaid["rankup" + id] = true;
                    HudKit.log("HUDPROBE ability tip rank-up lines for " + id + ": " + game.length +
                        (game.length > 0 ? " first=" + plain(game[0]) : ""));
                }
            } catch (eR:Error) {
            }
            if (game.length > 0) {
                return game;
            }
            // build 25: no rank-up text from the game: the values per rank from its ability scripts
            var tr:Array = tableRow(id);
            if (tr != null && tr[5] != "") {
                for each (var pr:String in String(tr[5]).split(";")) {
                    var eq:int = pr.indexOf("=");
                    if (eq > 0 && game.length < 5) {
                        game.push("<font color='#9AA7B0'>" + pr.substring(0, eq) + "</font>  " +
                            rankVals(pr.substring(eq + 1).split("/").join(" / "), max, rank));
                    }
                }
                if (game.length > 0) {
                    return game;
                }
            }
            var per:Array = [];
            for (var r:int = 1; r <= max; r++) {
                per.push(numbers(plain(ask("Global.GetAbilityDescription", id, r))));
            }
            var rows:Array = [];
            if (per.length == 0 || per[0].length == 0) {
                return rows;
            }
            for (var q:int = 1; q < per.length; q++) {
                if (per[q].length != per[0].length) {
                    return rows; // the texts differ in shape: no rows rather than wrong ones
                }
            }
            for (var j:int = 0; j < per[0].length && rows.length < 4; j++) {
                var vals:Array = [];
                var differ:Boolean = false;
                for (var k:int = 0; k < per.length; k++) {
                    vals.push(per[k][j][0]);
                    differ = differ || per[k][j][0] != per[0][j][0];
                }
                if (!differ) {
                    continue;
                }
                var html:String = "<font color='#9AA7B0'>" + per[0][j][1] + "</font>  ";
                for (var m:int = 0; m < vals.length; m++) {
                    html += (m > 0 ? "<font color='#9AA7B0'> / </font>" : "") + (m + 1 == rank ?
                        "<font color='#FFFFFF'><b>" + vals[m] + "</b></font>" : "<font color='#9AA7B0'>" + vals[m] + "</font>");
                }
                rows.push(html);
            }
            return rows;
        }

        // build 25 (mock): "45 / 65 / 85": the value for your rank bright and bold, the others dim
        private static function rankVals(rhs:String, max:int, rank:int):String {
            var parts:Array = rhs.split("/");
            if (parts.length < 2) {
                return "<font color='#FFFFFF'>" + rhs + "</font>";
            }
            var html:String = "";
            for (var i:int = 0; i < parts.length; i++) {
                var v:String = Str.trim(String(parts[i]));
                html += (i > 0 ? "<font color='#5E6A72'> / </font>" : "") + (i + 1 == rank ?
                    "<font color='#FFFFFF'><b>" + v + "</b></font>" : "<font color='#7E8A92'>" + v + "</font>");
            }
            return html;
        }

        // "W next, then Q" from the pinned guide (or the suggested order)
        private function guideLine(have:Array):String {
            if (levels == "") {
                return "";
            }
            var c:Array = [0, 0, 0, 0];
            var next:Array = [];
            for (var l:int = 0; l < levels.length && next.length < 2; l++) {
                var k:int = SKILLS.indexOf(levels.charAt(l));
                c[k]++;
                if (c[k] > have[k]) {
                    next.push(levels.charAt(l));
                }
            }
            return next.length == 0 ? "" : next[0] + " next" + (next.length > 1 ? ", then " + next[1] : "");
        }

        private function guideOrder(have:Array):String {
            var c:Array = [0, 0, 0, 0];
            var out:String = "";
            var nowDone:Boolean = false;
            for (var l:int = 0; l < levels.length; l++) {
                var k:int = SKILLS.indexOf(levels.charAt(l));
                c[k]++;
                var done:Boolean = c[k] <= have[k];
                var now:Boolean = !done && !nowDone;
                if (now) {
                    nowDone = true;
                }
                out += "<font color='" + (done ? "#7D8582" : now ? "#FFD24A" : "#D8D8D8") + "'>" +
                    (now ? "[" + levels.charAt(l) + "]" : levels.charAt(l)) + "</font> ";
            }
            return out;
        }

        private function abilityTip(sc:Number, pl:Rectangle):void {
            if (tipOff || HudKit.str(cfg, "abilityTip", "1") == "0") {
                return;
            }
            // build 21 (Decade: the tooltip opened only over the level-up +): the icon's own hover never reached the
            // game's button, so the pointer's place over the icon counts too (by the icon's spot on the bar)
            var idx:int = hoverIdx >= 0 ? hoverIdx : geoHover(sc, pl);
            var onIcon:Boolean = geoHover(sc, pl) >= 0;
            if (ownTip != null && !onIcon) {
                // off the bar, or on the level-up + (the game opens its own tip there): never two at once
                closeOwnTip();
                tipFor = -1;
            }
            // build 20: no line at all came from here. Each way out is logged once
            if (!tipSaid["run"]) {
                tipSaid["run"] = true;
                HudKit.log("HUDPROBE ability tip running, hover=" + idx);
            }
            if (idx >= 0 && !tipSaid["hover"]) {
                tipSaid["hover"] = true;
                HudKit.log("HUDPROBE ability tip hover " + idx);
            }
            // build 24 (Decade: not the mock's design): our own card, drawn like the bar and portraits, so the Alt
            // block, the guide box and its chips look as in the mock. The game's text box stays the fallback
            if (!cardFail && HudKit.str(cfg, "abilityCard", "1") == "1") {
                if (ownTip != null) {
                    closeOwnTip();
                }
                cardTip(onIcon ? idx : -1, sc, pl);
                return;
            }
            if (idx < 0 || idx > 3) {
                tipObj = null;
                tipFor = -1;
                tipKey = "";
                return;
            }
            if (tipFor != idx || tipObj == null || (tipObj as DisplayObject).stage == null || !tipObj.visible) {
                if (tipFor == idx && tipLooks > 20) {
                    return; // none to be found for this hover: the guide box stays as before
                }
                if (tipFor != idx) {
                    // build 22 log: the other ability's tip of ours was found again: a new ability starts clean
                    if (ownTip != null) {
                        closeOwnTip();
                    }
                    tipLooks = 0;
                    tipKey = "";
                }
                tipFor = idx;
                tipLooks++;
                tipObj = buttonTip(idx);
                if (tipObj == null && stage != null) {
                    tipObj = findTip(stage, 0);
                }
                if (tipLooks == 1 || tipLooks == 20) {
                    HudKit.log("HUDPROBE ability tip look " + tipLooks + " for " + idx + ": " +
                        (tipObj != null ? (tipObj as DisplayObject).name + " h=" + Math.round((tipObj as DisplayObject).height) : "none"));
                }
                // build 23 (log: 0.7 s to show): ours opens on the first look the game has none
                if (tipObj == null && onIcon && ownTip == null) {
                    // the game opened none for the icon: one of ours, as the game's own buttons make it
                    ownTip = openOwnTip(idx);
                    tipObj = ownTip;
                }
                if (tipObj == null) {
                    return;
                }
                tipKey = "";
            }
            keepTipUp(tipObj as DisplayObject, pl);
            var have:Array = ranks();
            var rank:int = have[idx];
            var key:String = idx + "|" + rank + "|" + altDown + "|" + levels + "|" + have.join("");
            if (key == tipKey && tipObj.data == tipData) {
                return;
            }
            var btn:Object = host["mcAbility" + idx];
            var id:String = "";
            try {
                id = btn != null ? String(btn["mRollOverId"]) : "";
            } catch (eId:Error) {
            }
            if (id == "" || id == "null" || id == "undefined") {
                if (!tipSaid["id"]) {
                    tipSaid["id"] = true;
                    HudKit.log("HUDPROBE ability tip: no mRollOverId on mcAbility" + idx + " (" + id + ")");
                }
                return;
            }
            tipKey = key;
            var objId:uint = uint(btn["mRolloverObjectId"]); // what the game itself asks with, not the rank
            var max:int = MAX_RANK[idx];
            var D:Class = getDefinitionByName("maxis.ToolTipData") as Class;
            var d:Object = new D();
            // build 24 (Decade: not the mock's design): the mock's layout, line by line (HUD mock, "Ability tooltip:
            // short by default, deep on Alt"): cost and cast time; name with the rank on the right; range; cooldown with
            // yours after Haste; the description; a rule, then one line per value that changes by rank; a rule, then
            // the guide line; "More ALT" at the right. Alt adds the next rank's changes and the guide's full order
            // and tip in place of the guide line. The mock's Type, Damage type, On-hit, Right now and Scales with
            // lines have no source in the client (no call returns them), so they are not shown
            var name:String = ask("Global.GetAbilityName", id);
            var dim:String = "<font color='#9AA7B0'>";
            d.addLine(ask("Global.GetAbilityManaCost", id) || " ", ask("Global.GetAbilityCastTime", id), lineFmt(TT_BODY, 12));
            d.addLine(name, dim + (rank > 0 ? "Rank " + rank + "/" + max : "Not learned") + "</font>", lineFmt(TT_NAME, 15));
            var range:String = ask("Global.GetAbilityRange", id);
            if (range != "") {
                d.addLine(range, "", lineFmt(TT_BODY, 12));
            }
            var cdBase:String = ask("Global.GetAbilityCooldown", id);
            var cdMine:String = ask("Global.GetAbilityCooldown", id, objId);
            if (cdMine != "" || cdBase != "") {
                var cdLine:String = cdBase != "" ? cdBase : cdMine;
                var mineNum:String = Str.keep(cdMine, Str.DIGITS + ".");
                if (cdBase != "" && cdMine != "" && Str.keep(cdBase, Str.DIGITS + ".") != mineNum && mineNum != "") {
                    cdLine += "  " + dim + "(" + mineNum + " s for you)</font>";
                }
                d.addLine(cdLine, "", lineFmt(TT_BODY, 12));
            }
            d.addLineBreak();
            d.addLine(ask("Global.GetAbilityDescription", id, objId), "", lineFmt(TT_BODY, 12));
            var rows:Array = rankRows(id, max, rank);
            for (var ri:int = 0; ri < rows.length; ri++) {
                d.addLine(rows[ri], "", lineFmt(TT_BODY, 12, ri == 0));
            }
            if (altDown) {
                var up:Object = null;
                try {
                    up = ExternalInterface.call("Global.GetAbilityDescriptionAndRankUpText", id);
                } catch (eU:Error) {
                }
                if (up != null && up.rankUpTextArray != null && up.rankUpTextArray.length > 0 && rank < max && rows.length == 0) {
                    d.addLine("<font color='#83F5EA'>Next rank</font>", "", lineFmt(TT_BODY, 12, true));
                    for each (var u:Object in up.rankUpTextArray) {
                        d.addLine(String(u.lhsText), String(u.rhsText), lineFmt(TT_NAME, 12));
                    }
                }
                if (levels != "") {
                    d.addLine("<font color='#D4A94A'>" + (suggest ? "SKILL ORDER" : (gTitle.toUpperCase())) + "</font>",
                        gBy != "" ? "<font color='#D4A94A'>" + gBy.toUpperCase() + "</font>" : "", lineFmt(TT_BODY, 11, true));
                    d.addLine(guideOrder(have), "", lineFmt(TT_BODY, 12));
                    var tk:String = SKILLS.charAt(idx);
                    if (tips[tk] != null && tips[tk] != "") {
                        d.addLine("<font color='#E8DCC0'>" + tips[tk] + "</font>", "", lineFmt(TT_BODY, 12));
                    }
                }
                d.addLine(" ", dim + "ALT</font>", lineFmt(0x9AA7B0, 10));
            } else {
                var gl:String = guideLine(have);
                if (gl != "") {
                    d.addLine("<font color='#D4A94A'>Guide</font>  <font color='#E8DCC0'>" + gl + "</font>", "", lineFmt(TT_BODY, 12, true));
                }
                d.addLine(" ", dim + "More  ALT</font>", lineFmt(0x9AA7B0, 11));
            }
            var t:DisplayObject = tipObj as DisplayObject;
            var bottom:Number = t.y + t.height;
            try {
                tipObj.applyData(d);
                if (t.height < 20) {
                    throw new Error("empty tooltip after our lines (" + Math.round(t.height) + " px)");
                }
            } catch (eA:Error) {
                // build 20: no tooltip showed at all. Whatever went wrong, the game's own tooltip comes back and
                // ours stays off for this match (logged once, so the next build can fix the cause)
                tipOff = true;
                HudKit.log("HUDPROBE ability tip off: " + eA.message + " id=" + id);
                try {
                    var H:Object = getDefinitionByName("maxis.ToolTipHelpers");
                    tipObj.applyData(H.BuildTooltipFromAbilityName(id, objId));
                } catch (eB:Error) {
                    HudKit.log("HUDPROBE ability tip restore failed: " + eB.message);
                }
                tipObj = null;
                return;
            }
            if (tipObj == ownTip) {
                placeOwnTip(idx);
            } else {
                t.y = bottom - t.height;
            }
            tipData = tipObj.data;
            guideBox.visible = false;
            if (tipLogged < 3) {
                tipLogged++;
                HudKit.log("HUDPROBE ability tip " + id + " rank=" + rank + " rows=" + rows.length + " alt=" + altDown);
            }
        }

        private var ownTip:Object = null;

        // ---- the ability card (build 24): the HUD mock's tooltip, drawn by us ----
        private static const CARD_W:Number = 300;
        private var card:Sprite = null;
        private var cardTexts:Array = [];
        private var cardKey:String = "";
        private var cardAt:int = 0;
        private var cardFail:Boolean = false;
        private var cardIdx:int = -1;

        // build 26 (build 25 pictures: black text in a Times-like font after the first draw): this client hands back an
        // empty format from a field whose htmlText was set, so the card never reads a format back. The game font's face
        // and embedding are taken once from the game's own HP regen field; every field and every html line carries them
        private var cardFace:String = null;
        private var cardEmbed:Boolean = false;
        private var cardSpec:Array = []; // per field: [size, rgb, align]

        private function cardFont():void {
            if (cardFace != null) {
                return;
            }
            var model:TextField = host["mcHp5"] as TextField;
            cardFace = "$Body";
            if (model != null) {
                try {
                    var mf:flash.text.TextFormat = model.getTextFormat();
                    if (mf != null && mf.font != null && mf.font != "" && mf.font.toLowerCase().indexOf("times") < 0) {
                        cardFace = mf.font;
                    }
                    cardEmbed = model.embedFonts;
                } catch (eF:Error) {
                }
            }
            HudKit.log("HUDPROBE ability card font " + cardFace + " embed=" + cardEmbed);
        }

        private static function hex6(rgb:uint):String {
            var h:String = rgb.toString(16).toUpperCase();
            while (h.length < 6) {
                h = "0" + h;
            }
            return "#" + h;
        }

        private function cardText(i:int, size:Number, rgb:uint, align:String, w:Number):TextField {
            cardFont();
            var t:TextField = cardTexts[i] as TextField;
            // this client keeps a used field's first alignment whatever its default format says later (build 25), so a
            // field is only reused for the same alignment
            if (t != null && cardSpec[i] != null && cardSpec[i][2] != align) {
                card.removeChild(t);
                t = null;
            }
            cardBoxW[i] = w;
            if (t == null) {
                t = new TextField();
                t.selectable = false;
                t.mouseEnabled = false;
                t.multiline = true;
                t.wordWrap = true;
                HudKit.noHit(t);
                cardTexts[i] = t;
                card.addChild(t);
            }
            t.embedFonts = cardEmbed;
            // build 29 (Decade's build 28 picture: "Instant Cast" on the left, "Not learned" over the name): this client
            // ignores the field's alignment, so every field is left-aligned and a right or centred line is placed by
            // its own width instead (cardSet)
            t.defaultTextFormat = new flash.text.TextFormat(cardFace, Math.round(size), rgb, false, false, false, null, null, "left");
            cardSpec[i] = [Math.round(size), rgb, align];
            t.wordWrap = true; // a name clipped last time (clipBefore)
            t.width = w;
            t.alpha = 1; // a field that was a faint chip before
            t.visible = true;
            return t;
        }

        private function cardSet(t:TextField, html:String, x:Number, y:Number):Number {
            var fi:int = cardTexts.indexOf(t);
            var sp:Array = cardSpec[fi] as Array;
            var size:Number = sp != null ? Number(sp[0]) : 12;
            if (sp != null) {
                // build 27 (build 26 log: cards twice as high): no <p> around the line, the client counts a line after
                // each paragraph. The alignment is the field's own, set before its first text (cardText)
                html = "<font face='" + cardFace + "' size='" + sp[0] + "' color='" + hex6(uint(sp[1])) + "'>" + html + "</font>";
            }
            t.htmlText = html;
            // the height from the lines the field really wraps to, never more than textHeight says, never under a line
            var lines:int = Math.max(1, t.numLines);
            var byLines:Number = lines * size * 1.3 + 5;
            // build 28 (build 27 log: field 6 lines=10 textH=254 cut to 213): the <p> that made textHeight a line too
            // tall is gone, so textHeight counts again; the line estimate only stands in when textHeight reads short
            t.height = Math.max(size * 1.35, t.textHeight + 5, t.numLines > 1 ? Math.min(byLines, t.textHeight + size * 1.4) : 0);
            if (cardMeasured < 40) {
                cardMeasured++;
                HudKit.log("HUDPROBE card field " + fi + " size=" + size + " lines=" + t.numLines + " textH=" + Math.round(t.textHeight) +
                    " h=" + Math.round(t.height) + " w=" + Math.round(t.width));
            }
            var ax:Number = x;
            var al:String = sp != null ? String(sp[2]) : "left";
            if (al != "left" && t.numLines <= 1) {
                var box:Number = Number(cardBoxW[fi]) > 0 ? Number(cardBoxW[fi]) : t.width;
                var tw:Number = Math.min(box, t.textWidth + 6);
                t.wordWrap = false; // a width read a little short must not push a word to a second, unseen line
                t.width = tw;
                ax = al == "right" ? x + box - tw : x + (box - tw) * 0.5;
            }
            t.x = Math.round(ax);
            t.y = Math.round(y);
            return t.height;
        }

        private var cardBoxW:Array = [];
        private var gChip0:int = 0;
        private var cardPlaceLogs:int = 0;

        // a left line ends a gap before the line placed on its right
        private static function clipBefore(left:TextField, right:TextField, gap:Number):void {
            if (left == null || right == null || right.text == "") {
                return;
            }
            var room:Number = right.x - gap - left.x;
            if (room > 20 && left.width > room) {
                left.wordWrap = false;
                left.width = room;
            }
        }

        private static function placeOf(name:String, t:TextField):String {
            if (t == null) {
                return "";
            }
            return " " + name + "=" + Math.round(t.x) + "+" + Math.round(t.width) + "/" + Math.round(t.textWidth);
        }
        private var cardMeasured:int = 0;

        // the "Right now" values: every "N (+M) <kind> damage" in the game's own description, as N + M
        private static function rightNow(txt:String):String {
            var out:Array = [];
            var at:int = txt.indexOf("(+");
            while (at > 0 && out.length < 3) {
                var close:int = txt.indexOf(")", at);
                if (close < 0) {
                    break;
                }
                var bonus:Number = Number(Str.keep(txt.substring(at + 2, close), Str.DIGITS + "."));
                var e:int = at - 1;
                while (e >= 0 && txt.charAt(e) == " ") {
                    e--;
                }
                var b0:int = e;
                while (b0 >= 0 && (Str.DIGITS + ".").indexOf(txt.charAt(b0)) >= 0) {
                    b0--;
                }
                var base:Number = Number(txt.substring(b0 + 1, e + 1));
                var after:String = txt.substr(close + 1, 24).toLowerCase();
                var kind:String = after.indexOf("physical") >= 0 && after.indexOf("physical") < 4 ? " physical" :
                    after.indexOf("magical") >= 0 && after.indexOf("magical") < 4 ? " magical" : "";
                if (!isNaN(base) && !isNaN(bonus) && e > b0) {
                    out.push(Math.round((base + bonus) * 10) / 10 + kind);
                }
                at = txt.indexOf("(+", close);
            }
            return out.join(", ");
        }

        // the Alt block: the table's row for this ability; without one, what the description says about targeting,
        // damage kind and on-hit. The values with your stats always come from the game's own text
        // build 25: the game's own ability scripts, as one line per script id (AbilityTable, made by a script)
        private static var abilityRows:Object = null;

        private static function tableRow(id:String):Array {
            if (abilityRows == null) {
                abilityRows = {};
                for each (var ln:String in AbilityTable.DATA.split("\n")) {
                    var f:Array = ln.split("|");
                    if (f.length >= 6) {
                        abilityRows[f[0]] = f;
                    }
                }
            }
            var row:* = abilityRows[id.toLowerCase()];
            return row is Array ? row as Array : null;
        }

        private static function altRows(plainTxt:String, rawTxt:String, id:String = ""):Array {
            var tr:Array = tableRow(id);
            if (tr != null) {
                var rowsT:Array = [];
                var tags:String = String(tr[3]).split(",").join(", ");
                if (tr[1] != "") {
                    rowsT.push(["Type", tr[1] + (tags != "" ? "  <font color='#9AA7B0'>" + tags + "</font>" : "")]);
                } else if (tags != "") {
                    rowsT.push(["Type", tags]);
                }
                var kinds:String = String(tr[2]);
                if (kinds != "") {
                    var ph0:Boolean = kinds.indexOf("Physical") >= 0, mg0:Boolean = kinds.indexOf("Magical") >= 0;
                    rowsT.push(["Damage", ph0 && mg0 ? "<font color='#FF9B4A'>Physical</font> and <font color='#66B8FF'>magical</font>" :
                        ph0 ? "<font color='#FF9B4A'>Physical</font>" : "<font color='#66B8FF'>Magical</font>"]);
                }
                if (plainTxt.toLowerCase().indexOf("on-hit") >= 0) {
                    rowsT.push(["On-hit effects", "Applies them"]);
                }
                if (tr[4] != "") {
                    rowsT.push(["Scales with", tr[4] + "% <font color='#66B8FF'>Power</font>"]);
                }
                var now0:String = rightNow(rawTxt);
                if (now0 != "") {
                    rowsT.push(["Right now", now0 + " damage"]);
                }
                return rowsT;
            }
            var t:String = plainTxt.toLowerCase();
            var rows:Array = [];
            var type:String = t.indexOf("target direction") >= 0 ? "Skillshot (aim a direction)" :
                t.indexOf("target location") >= 0 || t.indexOf("target area") >= 0 ? "Ground target" :
                t.indexOf("target enemy") >= 0 ? "Enemy target" : t.indexOf("target ally") >= 0 ? "Ally target" :
                t.indexOf("dash") >= 0 ? "Dash" : "";
            if (type != "") {
                rows.push(["Type", type]);
            }
            var ph:Boolean = t.indexOf("physical damage") >= 0, mg:Boolean = t.indexOf("magical damage") >= 0;
            if (ph || mg) {
                rows.push(["Damage", ph && mg ? "<font color='#FF9B4A'>Physical</font> and <font color='#66B8FF'>magical</font>" :
                    ph ? "<font color='#FF9B4A'>Physical</font>" : "<font color='#66B8FF'>Magical</font>"]);
            }
            if (t.indexOf("on-hit") >= 0) {
                rows.push(["On-hit effects", "Applies them"]);
            }
            var now:String = rightNow(rawTxt);
            if (now != "") {
                rows.push(["Right now", now + " damage"]);
            }
            return rows;
        }

        private static function tagsOff(t:String):String {
            var out:String = "";
            var tag:Boolean = false;
            for (var i:int = 0; i < t.length; i++) {
                var c:String = t.charAt(i);
                if (c == "<") {
                    tag = true;
                } else if (c == ">") {
                    tag = false;
                } else if (!tag) {
                    out += c;
                }
            }
            return out;
        }

        // build 27 (build 26 log: a card opened while the Settings window was open): none while Options is shown
        private var optAt:int = 0;
        private var optShown:Boolean = false;

        private function optionsOpen():Boolean {
            var now:int = getTimer();
            if (now - optAt > 250) {
                optAt = now;
                try {
                    optShown = ExternalInterface.call("Options.IsShown") == true;
                } catch (eO:Error) {
                    optShown = false;
                }
            }
            return optShown;
        }

        private function cardTip(idx:int, sc:Number, pl:Rectangle):void {
            if (idx >= 0 && optionsOpen()) {
                idx = -1;
            }
            if (idx < 0 || idx > 3 || stage == null) {
                if (card != null && card.visible) {
                    card.visible = false;
                    if (cardLogs < 60) {
                        cardLogs++;
                        HudKit.log("HUDPROBE ability card close " + cardIdx);
                    }
                }
                cardIdx = -1;
                return;
            }
            try {
                if (card == null) {
                    card = new Sprite();
                    HudKit.noHit(card);
                    card.mouseEnabled = false;
                    card.mouseChildren = false;
                    stage.addChild(card);
                }
                if (card.parent != stage) {
                    stage.addChild(card);
                } else if (stage.getChildIndex(card) != stage.numChildren - 1) {
                    stage.setChildIndex(card, stage.numChildren - 1);
                }
                var have:Array = ranks();
                var rank:int = have[idx];
                var key:String = idx + "|" + rank + "|" + altDown + "|" + levels + "|" + have.join("") + "|" + Math.round(sc * 100);
                if (key != cardKey || getTimer() - cardAt > 2000) {
                    cardKey = key;
                    cardAt = getTimer();
                    cardDrawn = true;
                    if (!drawCard(idx, rank, have, sc)) {
                        cardKey = "";
                        card.visible = false;
                        if (!tipSaid["cardId"]) {
                            tipSaid["cardId"] = true;
                            HudKit.log("HUDPROBE ability card: no mRollOverId on mcAbility" + idx + " yet");
                        }
                        return;
                    }
                }
                // above the icon, its bottom over the bar's plate, on the screen
                var pic:DisplayObject = host["mcAbility" + idx]["mcIcon"] as DisplayObject;
                var ib:Rectangle = pic.getBounds(stage);
                var cw:Number = CARD_W * sc;
                var cx:Number = Math.max(4, Math.min(stage.stageWidth - cw - 4, ib.x + ib.width * 0.5 - cw * 0.5));
                var cy:Number = Math.max(4, pl.y - 6 * sc - cardH);
                card.x = Math.round(cx);
                card.y = Math.round(cy);
                if (!card.visible) {
                    card.visible = true;
                }
                // build 26: each open and redraw, with Alt, place, height, bottom edge and font (at most 60 lines)
                if ((cardIdx != idx || cardDrawn) && cardLogs < 60) {
                    cardLogs++;
                    HudKit.log("HUDPROBE ability card " + (cardIdx != idx ? "open " : "redraw ") + idx + " alt=" + altDown + " at " +
                        card.x + "," + card.y + " h=" + Math.round(cardH) + " bottom=" + Math.round(card.y + cardH) + " font=" + cardFace +
                        " fields=" + cardTexts.length);
                }
                cardIdx = idx;
                cardDrawn = false;
            } catch (e:Error) {
                cardFail = true; // the game's text box from here on
                if (card != null) {
                    card.visible = false;
                }
                HudKit.log("HUDPROBE ability card off: " + e.message);
            }
        }

        private var cardH:Number = 0;
        private var cardDrawn:Boolean = false;
        private var cardLogs:int = 0;

        private function dropCard():void {
            if (card == null) {
                return;
            }
            if (card.parent != null) {
                card.parent.removeChild(card);
            }
            card.visible = false;
            cardIdx = -1;
            cardKey = "";
        }

        private function drawCard(idx:int, rank:int, have:Array, sc:Number):Boolean {
            var btn:Object = host["mcAbility" + idx];
            var id:String = String(btn["mRollOverId"]);
            if (id == "" || id == "null" || id == "undefined") {
                return false; // not filled by the game yet: tried again next look
            }
            var objId:uint = uint(btn["mRolloverObjectId"]);
            var max:int = MAX_RANK[idx];
            for each (var old:TextField in cardTexts) {
                if (old != null) {
                    old.visible = false;
                }
            }
            var w:Number = CARD_W * sc, pad:Number = 10 * sc, iw:Number = w - pad * 2;
            var y:Number = 8 * sc;
            var n:int = 0;
            var g:flash.display.Graphics = card.graphics;
            g.clear();
            var rules:Array = [];   // y of each thin rule
            var boxes:Array = [];   // [x, y, w, h, fill, alpha, rim, left bar]
            var dim:String = "<font color='#9AA7B0'>";
            var B:Number = 12 * sc;
            // cost | cast time
            var cost:String = ask("Global.GetAbilityManaCost", id), cast:String = ask("Global.GetAbilityCastTime", id);
            var costT:TextField = cardText(n++, B, TT_BODY, "left", iw);
            cardSet(costT, cost, pad, y);
            var castT:TextField = cardText(n++, B, TT_BODY, "right", iw);
            y += cardSet(castT, cast, pad, y) - 2 * sc;
            // name | rank
            var gtT:TextField = null, byT:TextField = null;
            var nm:TextField = cardText(n++, 15 * sc, TT_NAME, "left", iw);
            var nh:Number = cardSet(nm, ask("Global.GetAbilityName", id), pad, y);
            var rankT:TextField = cardText(n++, 11 * sc, 0x9AA7B0, "right", iw);
            cardSet(rankT, rank > 0 ? "Rank " + rank + "/" + max : "Not learned", pad, y + 4 * sc);
            clipBefore(nm, rankT, 6 * sc); // the name never reaches the rank
            y += nh - 3 * sc;
            var range:String = ask("Global.GetAbilityRange", id);
            if (range != "") {
                y += cardSet(cardText(n++, B, TT_BODY, "left", iw), range, pad, y) - 4 * sc;
            }
            var cdBase:String = ask("Global.GetAbilityCooldown", id), cdMine:String = ask("Global.GetAbilityCooldown", id, objId);
            var cdLine:String = cdBase != "" ? cdBase : cdMine;
            var mineNum:String = Str.keep(cdMine, Str.DIGITS + ".");
            if (cdBase != "" && mineNum != "" && Str.keep(cdBase, Str.DIGITS + ".") != mineNum) {
                cdLine += "  " + dim + "(" + mineNum + " s for you)</font>";
            }
            if (cdLine != "") {
                y += cardSet(cardText(n++, B, TT_BODY, "left", iw), cdLine, pad, y) - 4 * sc;
            }
            y += 6 * sc;
            var desc:String = ask("Global.GetAbilityDescription", id, objId);
            y += cardSet(cardText(n++, B, TT_BODY, "left", iw), desc, pad, y);
            // the values by rank (the game's own rank-up lines)
            var rows:Array = rankRows(id, max, rank);
            if (rows.length > 0) {
                rules.push(y + 4 * sc);
                y += 9 * sc;
                for each (var rw:String in rows) {
                    y += cardSet(cardText(n++, B, TT_BODY, "left", iw), rw, pad, y) - 4 * sc;
                }
                y += 4 * sc;
            }
            if (altDown) {
                // the mock's teal block: rows from the game's own text, left bar 0x83F5EA
                var ar:Array = altRows(plain(desc), tagsOff(desc), id);
                if (ar.length > 0) {
                    y += 6 * sc;
                    var by0:Number = y;
                    y += 4 * sc;
                    for each (var a:Array in ar) {
                        y += cardSet(cardText(n++, B, 0xE8F0EE, "left", iw - 12 * sc), dim + a[0] + "</font>  " + a[1], pad + 8 * sc, y) - 4 * sc;
                    }
                    y += 6 * sc;
                    boxes.push([pad, by0, iw, y - by0, 0xFFFFFF, 0.05, -1, 0x83F5EA]);
                }
                // the guide box: title, the order as chips, the tip
                if (levels != "") {
                    y += 6 * sc;
                    var gy0:Number = y;
                    y += 5 * sc;
                    var gt:String = suggest ? "SKILL ORDER" : gTitle.toUpperCase();
                    var gtT:TextField = cardText(n++, 11 * sc, 0xD4A94A, "left", iw - 16 * sc);
                    cardSet(gtT, gt, pad + 8 * sc, y);
                    var byT:TextField = cardText(n++, 11 * sc, 0xD4A94A, "right", iw - 16 * sc);
                    y += cardSet(byT, gBy.toUpperCase(), pad + 8 * sc, y) - 2 * sc;
                    if (gBy != "") {
                        clipBefore(gtT, byT, 8 * sc); // the guide's title never runs under its author
                    }
                    gChip0 = n;
                    y = chips(have, pad + 8 * sc, y, sc, n);
                    n += 18;
                    var tk:String = SKILLS.charAt(idx);
                    if (tips[tk] != null && tips[tk] != "") {
                        y += cardSet(cardText(n++, B, 0xE8DCC0, "left", iw - 16 * sc), tips[tk], pad + 8 * sc, y);
                    }
                    y += 5 * sc;
                    boxes.push([pad, gy0, iw, y - gy0, 0x14110A, 1, 0x6B5A2A, -1]);
                }
            } else {
                var gl:String = guideLine(have);
                if (gl != "") {
                    rules.push(y + 4 * sc);
                    y += 9 * sc;
                    y += cardSet(cardText(n++, B, 0xE8DCC0, "left", iw), "<font color='#D4A94A'>Guide</font>  " + gl, pad, y) - 2 * sc;
                }
            }
            // footer: More [ALT] on the right
            y += 3 * sc;
            var kw:Number = 26 * sc, kh:Number = 13 * sc;
            var moreT:TextField = null;
            if (!altDown) {
                moreT = cardText(n++, 11 * sc, 0x9AA7B0, "right", iw - kw - 4 * sc);
                cardSet(moreT, "More", pad, y - 2 * sc);
            }
            var kt:TextField = cardText(n++, 9 * sc, 0xDDDDDD, "center", kw);
            cardSet(kt, "ALT", w - pad - kw, y - 1 * sc);
            if (cardPlaceLogs < 8) {
                cardPlaceLogs++;
                // build 29: where each placed line landed, to check overlaps from the log
                var pl:String = "HUDPROBE card place " + id + " alt=" + altDown + " w=" + Math.round(w) +
                    placeOf("cost", costT) + placeOf("cast", castT) + placeOf("name", nm) + placeOf("rank", rankT) +
                    (gtT != null ? placeOf("guide", gtT) + placeOf("by", byT) : "") +
                    (moreT != null ? placeOf("more", moreT) : "") + placeOf("alt", kt);
                if (altDown && levels != "") {
                    pl += placeOf("chip1", cardTexts[gChip0] as TextField) + placeOf("chip18", cardTexts[gChip0 + 17] as TextField);
                }
                HudKit.log(pl);
            }
            boxes.push([w - pad - kw, y, kw, kh, 0x000000, 0, 0x6A6A6A, -1]);
            y += kh + 7 * sc;
            cardH = y;
            // the frame: dark fill, 1 px rim (filled shapes, never lineStyle)
            g.beginFill(0x6A6A6A, 1);
            g.drawRect(0, 0, w, y);
            g.beginFill(0x000000, 0.88);
            g.drawRect(1, 1, w - 2, y - 2);
            g.endFill();
            for each (var ry:Number in rules) {
                g.beginFill(0x3A3A3A, 1);
                g.drawRect(pad, Math.round(ry), iw, 1);
                g.endFill();
            }
            for each (var bx:Array in boxes) {
                if (bx[6] >= 0) {
                    g.beginFill(uint(bx[6]), 1);
                    g.drawRect(bx[0], bx[1], bx[2], bx[3]);
                    g.beginFill(uint(bx[4]), bx[5] > 0 ? bx[5] : 1);
                    if (bx[5] > 0) {
                        g.drawRect(bx[0] + 1, bx[1] + 1, bx[2] - 2, bx[3] - 2);
                    } else {
                        g.drawRect(bx[0] + 1, bx[1] + 1, bx[2] - 2, bx[3] - 2);
                    }
                    g.endFill();
                } else {
                    g.beginFill(uint(bx[4]), bx[5]);
                    g.drawRect(bx[0], bx[1], bx[2], bx[3]);
                    g.endFill();
                }
                if (bx[7] >= 0) {
                    g.beginFill(uint(bx[7]), 1);
                    g.drawRect(bx[0], bx[1], 2 * sc, bx[3]);
                    g.endFill();
                }
            }
            // the chips' squares (their letters are text fields)
            for each (var c:Array in chipBoxes) {
                g.beginFill(uint(c[5]), 1);
                g.drawRect(c[0], c[1], c[2], c[3]);
                g.beginFill(uint(c[4]), c[6]);
                g.drawRect(c[0] + 1, c[1] + 1, c[2] - 2, c[3] - 2);
                g.endFill();
            }
            chipBoxes = [];
            return true;
        }

        private var chipBoxes:Array = [];

        // the guide's 18 levels as chips: done ones faint, the next one gold, R gold-rimmed (HUD mock)
        private function chips(have:Array, x:Number, y:Number, sc:Number, n0:int):Number {
            var cnt:Array = [0, 0, 0, 0];
            var nowDone:Boolean = false;
            var gap:Number = 2 * sc, ch:Number = 15 * sc;
            var cw:Number = ((CARD_W - 36) * sc - 17 * gap) / 18; // all 18 inside the box (16 of padding, 20 of the card's)
            for (var l:int = 0; l < levels.length && l < 18; l++) {
                var ch1:String = levels.charAt(l);
                var k:int = SKILLS.indexOf(ch1);
                if (k < 0) {
                    continue;
                }
                cnt[k]++;
                var done:Boolean = cnt[k] <= have[k];
                var now:Boolean = !done && !nowDone;
                if (now) {
                    nowDone = true;
                }
                var cx:Number = x + l * (cw + gap);
                var isR:Boolean = ch1 == "R";
                chipBoxes.push([cx, y, cw, ch, now ? 0xD4A94A : 0x1D2224, now ? 0xF0D58A : isR ? 0x6B5A2A : 0x3C4846, done ? 0.45 : 1]);
                var t:TextField = cardText(n0 + l, 9 * sc, now ? 0x120D04 : isR ? 0xFFD86A : 0xCFD6D4, "center", cw);
                cardSet(t, ch1, cx, y); // centred on the chip by its own width (build 29: alignment is ignored)
                t.height = ch;
                t.y = Math.round(y + (ch - t.textHeight) * 0.5 - 2);
                t.alpha = done ? 0.45 : 1;
            }
            return y + ch + 4 * sc;
        }

        private function geoHover(sc:Number, pl:Rectangle):int {
            if (stage == null || pl == null) {
                return -1;
            }
            for (var i:int = 0; i < 4; i++) {
                var b:Object = host["mcAbility" + i];
                var pic:DisplayObject = b != null ? b["mcIcon"] as DisplayObject : null;
                if (pic != null && pic.stage != null && pic.getBounds(stage).contains(stage.mouseX, stage.mouseY)) {
                    return i;
                }
            }
            return -1;
        }

        private function openOwnTip(i:int):Object {
            try {
                var T:Class = getDefinitionByName("maxis.ToolTip") as Class;
                var tip:Object = new T();
                tip.mMinTooltipWidth = 300;
                tip.mMaxTooltipWidth = 450;
                var C:Object = getDefinitionByName("maxis.constants.Common");
                C.GetContainer().AddAndShowTooltip(tip, "dgAbility_" + i, "hud");
                HudKit.noHit(tip as DisplayObject);
                HudKit.log("HUDPROBE ability tip: our own for " + i);
                return tip;
            } catch (e:Error) {
                HudKit.log("HUDPROBE ability tip: can't open our own: " + e.message);
                tipOff = true;
            }
            return null;
        }

        private function placeOwnTip(i:int):void {
            try {
                var btn:Object = host["mcAbility" + i];
                var C:Object = getDefinitionByName("maxis.constants.Common");
                C.GetContainer().PositionToolTip(btn as DisplayObject, ownTip as MovieClip, Number(btn["mTooltipAlign"]));
            } catch (e:Error) {
            }
        }

        // build 23 (Decade: the Alt details did not show; the taller tip ran into the bar): the tip's bottom stays
        // above the bar's plate and its top on the screen
        private function keepTipUp(t:DisplayObject, pl:Rectangle):void {
            if (t == null || t.parent == null || stage == null || pl == null) {
                return;
            }
            try {
                var b:Rectangle = t.getBounds(stage);
                var k:Number = Math.max(0.01, t.parent.transform.concatenatedMatrix.d);
                var lift:Number = b.bottom - (pl.y - 6);
                if (b.y - lift < 0) {
                    lift = b.y;
                }
                if (lift > 0.5) {
                    t.y -= lift / k;
                    if (!tipSaid["lift"]) {
                        tipSaid["lift"] = true;
                        HudKit.log("HUDPROBE ability tip lifted " + Math.round(lift) + " px (h=" + Math.round(b.height) + ")");
                    }
                }
            } catch (e:Error) {
            }
        }

        private function closeOwnTip():void {
            try {
                var C:Object = getDefinitionByName("maxis.constants.Common");
                C.GetContainer().HideToolTipMc(ownTip as MovieClip);
            } catch (e:Error) {
            }
            if (tipObj == ownTip) {
                tipObj = null;
            }
            ownTip = null;
            tipFor = -1;
            tipKey = "";
        }

        // ---- guide skill order ----

        private function hookGuide():void {
            var model:TextField = host["mcHp5"] as TextField;
            guideTag = HudKit.textLike(model, 8, 0xFFD86A, "center");
            guideTag.text = "GUIDE";
            guideTag.filters = [new GlowFilter(0x000000, 1, 3, 3, 4, 1)];
            guideTag.visible = false;
            (host as MovieClip).addChild(guideTag);
            guideBox = new Sprite();
            HudKit.noHit(guideBox);
            guideBox.mouseEnabled = false;
            guideBox.mouseChildren = false;
            guideBox.visible = false;
            guideText = HudKit.textLike(model, 12, 0xD8D8D8, "left");
            guideText.multiline = true;
            guideText.wordWrap = true;
            guideBox.addChild(guideText);
            (host as MovieClip).addChild(guideBox);
            for (var i:int = 0; i < 4; i++) {
                var targets:Array = [host["mcAbility" + i]];
                var lu:Object = host["mcLevelUp"];
                if (lu != null && lu["mcRank" + i] != null) {
                    targets.push(lu["mcRank" + i]);
                }
                for each (var t:Object in targets) {
                    if (t != null) {
                        t.addEventListener(MouseEvent.ROLL_OVER, hoverIn(i), false, 0, false);
                        t.addEventListener(MouseEvent.ROLL_OUT, hoverOut, false, 0, false);
                    }
                }
            }
            HudKit.listen("bar", function ():void {
                pinnedFor = "";
                pinAsks = 0; // what the lost connection still owed never comes
                askPinned();
                HudKit.call("hud.clicklevel", {}); // an older server doesn't know it: every click stays the game's
            }, {"guides.pinned": onPinned, "guides.match": onMatch, "hud.clicklevel": onClickLevel});
            tellKeys(); // off until the server answers: the game keeps the switch from the last match
        }

        // The pinned guide is per Shaper. The 1.1.8 match host does not tell the server which Shaper we play, so we
        // name it: the PlayerClass from our own portrait's texture (heroes/<Class>/.../<Class>_portrait.dds), read
        // from the ShaperPanel on the shared stage. Asked again while the name is unknown; a pin in the shop is
        // pushed to us by the server (guides.pin answers with guides.pinned), no new match needed.
        private var pinnedFor:String = "";
        private var pinAsks:int = 0;           // guides.pinned answers still to come; one more than that is a push
        private var hasPin:Boolean = false;
        private var unpinned:Boolean = false;  // the player took the pin off in this match
        private var panelRef:Object = null;

        private function askPinned():void {
            if (!HudKit.connected || HudKit.spectating(parent)) {
                return; // watching: the bar is another player's, no guide to follow
            }
            var c:String = myClass();
            if (c == "" || c == pinnedFor) {
                return;
            }
            pinnedFor = c;
            pinAsks++;
            HudKit.call("guides.pinned", {shaper: c});
        }

        private function myClass():String {
            try {
                if (panelRef == null || panelRef.stage == null) {
                    panelRef = findPanel(stage, 0);
                }
                if (panelRef == null) {
                    return "";
                }
                var icon:Object = panelRef["mcIcon"];
                var inner:Object = icon != null ? icon["mcIcon"] : null;
                var url:String = HudKit.iconUrl(inner);
                // the folder names the class (textures differ: warlockKnight_portrait, merchant_Princess_portrait);
                // the server's names start upper case (WarlockKnight)
                url = Str.swap(url, "\\", "/");
                var at:int = url.toLowerCase().indexOf("heroes/");
                var c:String = at >= 0 ? Str.lettersAt(url, at + 7, 24) : "";
                if (c == "") {
                    c = url.substring(url.lastIndexOf("/") + 1);
                    at = c.indexOf("_portrait");
                    c = at > 0 && Str.only(c.substr(0, at), Str.LETTERS, 2, 24) ? c.substr(0, at) : "";
                }
                if (c.length < 2) {
                    return "";
                }
                return c.charAt(0).toUpperCase() + c.substr(1);
            } catch (err:Error) {
            }
            return "";
        }

        // The ward is mandatory (Decade, 2026-12-22): its cell always shows the button with its key and timer. When the
        // game leaves the icon empty or hidden, the ward's own picture from the game's files sits in its place, dimmed.
        private static const WARD_PIC:String = "img://UI/Icons/Misc/textures/vision_ward.dds";
        private var wardPic:Loader = null;
        private var wardLogged:Boolean = false;

        private function keepWard(s:Number, pl:Rectangle):void {
            try {
                var btn:DisplayObjectContainer = host["mcWard"] as DisplayObjectContainer;
                if (btn == null) {
                    return;
                }
                if (!btn.visible) {
                    btn.visible = true;
                }
                var key:DisplayObject = host["mcKeyWard"] as DisplayObject;
                if (key != null && !key.visible) {
                    key.visible = true;
                }
                var icon:Object = btn["mcIcon"];
                var url:String = HudKit.iconUrl(icon);
                var empty:Boolean = icon == null || url == "" || !(icon as DisplayObject).visible;
                if (!wardLogged) {
                    wardLogged = true;
                    var io:DisplayObject = icon as DisplayObject;
                    HudKit.log("HUDPROBE ward url=" + url + " btnVis=" + btn.visible + " a=" + btn.alpha + " iconVis=" +
                        (io != null ? io.visible : "-") + " bounds=" + (io != null && io.stage != null ? io.getBounds(io.stage) : "-"));
                }
                if (!empty) {
                    if (wardPic != null && wardPic.visible) {
                        wardPic.visible = false;
                    }
                    return;
                }
                if (wardPic == null) {
                    wardPic = HudKit.keep(new Loader());
                    HudKit.noHit(wardPic);
                    wardPic.mouseEnabled = false;
                    wardPic.contentLoaderInfo.addEventListener(Event.COMPLETE, function (e:Event):void {
                        wardKey = "";
                    });
                    wardPic.contentLoaderInfo.addEventListener(IOErrorEvent.IO_ERROR, function (e:Event):void {
                        HudKit.log("HUDPROBE ward picture not found: " + WARD_PIC);
                    });
                    try {
                        wardPic.load(new URLRequest(WARD_PIC));
                    } catch (err:Error) {
                    }
                    wardPic.alpha = 0.55;
                    var at:int = icon != null ? btn.getChildIndex(icon as DisplayObject) + 1 : 0;
                    btn.addChildAt(wardPic, Math.min(at, btn.numChildren));
                }
                wardPic.visible = true;
                // the picture over the ward's spot (screen), in the button's own units
                var sp:Array = SPOTS["mcWard"];
                var r:Rectangle = HudKit.at(pl, s, sp[0], sp[1], sp[2], sp[3]);
                var k:String = r.toString() + wardPic.contentLoaderInfo.bytesLoaded;
                if (k == wardKey || wardPic.content == null) {
                    return;
                }
                wardKey = k;
                var tl:Point = btn.globalToLocal(new Point(r.x, r.y));
                var br:Point = btn.globalToLocal(new Point(r.right, r.bottom));
                var cw:Number = wardPic.content.width / Math.max(0.001, wardPic.content.scaleX);
                var ch:Number = wardPic.content.height / Math.max(0.001, wardPic.content.scaleY);
                if (cw > 0 && ch > 0) {
                    wardPic.scaleX = (br.x - tl.x) / cw;
                    wardPic.scaleY = (br.y - tl.y) / ch;
                }
                wardPic.x = tl.x;
                wardPic.y = tl.y;
            } catch (err2:Error) {
                HudKit.fail("bar.ward", err2);
            }
        }

        private var wardKey:String = "";

        // the ShaperPanel: the container with mcXpEmpty and mcIcon
        private static function findPanel(c:DisplayObjectContainer, depth:int):Object {
            if (c == null || depth > 6) {
                return null;
            }
            var o:Object = c;
            try {
                if (o["mcXpEmpty"] != null && o["mcIcon"] != null) {
                    return o;
                }
            } catch (err:Error) {
            }
            for (var i:int = 0; i < c.numChildren; i++) {
                var k:DisplayObjectContainer = c.getChildAt(i) as DisplayObjectContainer;
                if (k != null) {
                    var f:Object = findPanel(k, depth + 1);
                    if (f != null) {
                        return f;
                    }
                }
            }
            return null;
        }

        // Build 20 (Decade: hovering an ability shows no tooltip): the buttons may no longer get ROLL_OVER. So the
        // pointer's place is checked too: over an ability for 6 frames without a hover, the button is told itself, and
        // the game's own handler builds the tooltip. A window in front (shop, Options, popup) keeps it off.
        private var polledIdx:int = -1;
        private var polledFor:int = 0;
        private var told:int = -1;       // the ability told by us, so it is also told when the pointer leaves

        private function pollHover():void {
            var at:int = -1;
            if (stage != null) {
                for (var i:int = 0; i < 4; i++) {
                    var b:Object = host["mcAbility" + i];
                    var pic:DisplayObject = b != null ? b["mcIcon"] as DisplayObject : null;
                    // build 21 log: hitTestPoint stays false on the icon (its hit test is off); its bounds are right
                    if (pic != null && pic.stage != null && pic.getBounds(stage).contains(stage.mouseX, stage.mouseY)) {
                        at = i;
                        break;
                    }
                }
            }
            if (told >= 0 && told != at) {
                var was:int = told;
                told = -1;
                hoverIdx = -1;
                // build 22 (Decade: two tooltips): no hover is sent to the game's button any more, only ours shows
            }
            if (at != polledIdx) {
                polledIdx = at;
                polledFor = 0;
            }
            if (at < 0 || hoverIdx == at || ++polledFor != 6) {
                return;
            }
            var top:String = "";
            var blocked:Boolean = false;
            var under:Array = stage.getObjectsUnderPoint(new Point(stage.mouseX, stage.mouseY));
            for (var j:int = under.length - 1; j >= 0 && !blocked; j--) {
                var path:String = "";
                for (var o:DisplayObject = under[j] as DisplayObject; o != null && o != stage; o = o.parent) {
                    var q:String = getQualifiedClassName(o);
                    path = o.name + ":" + q + (path != "" ? ">" + path : "");
                    blocked = blocked || o.name == "popups" || q.indexOf("Shop") >= 0;
                }
                if (top == "") {
                    top = path;
                }
            }
            if (!tipSaid["poll" + at]) {
                tipSaid["poll" + at] = true;
                HudKit.log("HUDPROBE ability tip: pointer on " + at + " without a hover, blocked=" + blocked + " top=" + top);
            }
            if (!blocked) {
                told = at;
                hoverIdx = at;
                // build 23: the game's own tip is not opened (two showed at once in build 22); ours opens instead
            }
        }

        private function hoverIn(i:int):Function {
            return function (e:MouseEvent):void {
                hoverIdx = i;
            };
        }

        private function hoverOut(e:MouseEvent):void {
            hoverIdx = -1;
        }

        // guides.match {shaper, pinned, guides}, the shop's list. With none pinned its first guide stands in (the shop's
        // next buy follows it too, ShopGuides.publishNext), until the player unpins one: its spells are marked then
        private function onMatch(d:Object):void {
            if (HudKit.spectating(parent) || hasPin || unpinned || d == null || !(d.guides is Array)) {
                return;
            }
            var gs:Array = d.guides as Array;
            guideSpells = spellsOf(gs.length > 0 ? gs[0] : null); // a pinned one comes first
        }

        private static function spellsOf(g:Object):Array {
            var out:Array = [];
            var sp:Array = g != null ? g.spells as Array : null;
            for (var i:int = 0; sp != null && i < sp.length && i < 6; i++) {
                var n:String = clip(sp[i], 40).toLowerCase(); // "Vanquish" or "Spell_Vanquish"
                out.push(n.indexOf("spell_") == 0 ? n.substr(6) : n);
            }
            return out;
        }

        // guides.pinned {shaper, guide|null, levels}: what comes over the channel is checked before use and only
        // ever shown in our own text fields
        private function onPinned(d:Object):void {
            levels = "";
            tips = {};
            gTitle = "";
            gBy = "";
            suggest = false;
            var asked:Boolean = pinAsks > 0;
            pinAsks = Math.max(0, pinAsks - 1);
            if (d == null || HudKit.spectating(parent)) {
                guideSpells = [];
                return;
            }
            hasPin = d.guide != null;
            unpinned = !hasPin && (unpinned || !asked); // a push without a guide: the shop's Unpin
            guideSpells = spellsOf(d.guide);
            if (!hasPin && !unpinned) {
                HudKit.call("guides.match", {shaper: pinnedFor}); // the list's first guide stands in: onMatch
            }
            if (d.guide == null) {
                // nothing pinned: the server sends the Shaper's top public guide order (Decade: every level up
                // suggests the next skill), shown with the same glow, without the GUIDE tag, name or tips
                if (d.levels is String && validLevels(String(d.levels))) {
                    levels = String(d.levels);
                    suggest = true;
                }
                return;
            }
            var lv:String = d.levels is String ? String(d.levels) : (d.guide.levels is String ? String(d.guide.levels) : "");
            if (!validLevels(lv)) {
                return;
            }
            levels = lv;
            gTitle = clip(d.guide.title, 40);
            gBy = clip(d.guide.author, 24);
            var at:Object = d.guide.abilityTips;
            if (at != null) {
                for (var k:int = 0; k < 4; k++) {
                    var key:String = SKILLS.charAt(k);
                    if (at[key] is String) {
                        tips[key] = clip(at[key], 80);
                    }
                }
            }
        }

        // 18 of Q W E R; R only at 6, 11 and 16; no skill past its max rank (the server's guides.ValidLevels)
        private static function validLevels(lv:String):Boolean {
            if (lv.length != 18) {
                return false;
            }
            var n:Array = [0, 0, 0, 0];
            for (var i:int = 0; i < 18; i++) {
                var k:int = SKILLS.indexOf(lv.charAt(i));
                if (k < 0) {
                    return false;
                }
                if (k == 3 && i != 5 && i != 10 && i != 15) {
                    return false;
                }
                n[k]++;
                if (n[k] > MAX_RANK[k]) {
                    return false;
                }
            }
            return true;
        }

        private static function clip(v:*, max:int):String {
            if (!(v is String)) {
                return "";
            }
            var s:String = String(v).substr(0, max);
            return s.split("&").join("&amp;").split("<").join("&lt;").split(">").join("&gt;");
        }

        // ranks of Q W E R from the lit pips
        private function ranks():Array {
            var out:Array = [];
            for (var i:int = 0; i < 4; i++) {
                var lvl:Object = host["mcAbilityLvl" + i];
                var n:int = 0;
                if (lvl != null) {
                    for (var k:int = 1; k <= 5; k++) {
                        var pip:DisplayObject = lvl["mcLevel" + k] as DisplayObject;
                        if (pip != null && pip.visible && pip.alpha > 0.05 && lit(pip.transform.colorTransform)) {
                            n++;
                        }
                    }
                }
                out.push(Math.min(n, MAX_RANK[i]));
            }
            return out;
        }

        private static function lit(c:ColorTransform):Boolean {
            return c.redMultiplier + c.greenMultiplier + c.blueMultiplier + (c.redOffset + c.greenOffset + c.blueOffset) / 255 >= 1.5;
        }

        // which "+" glows: the order's first skill past the ranks you have, or the next one the game will rank now
        private function pickNext(have:Array):int {
            var lu:Object = host["mcLevelUp"];
            if (levels == "" || lu == null || !lu.visible || lu.alpha < 0.5) {
                return -1;
            }
            var c:Array = [0, 0, 0, 0];
            for (var l:int = 0; l < levels.length; l++) {
                var k:int = SKILLS.indexOf(levels.charAt(l));
                c[k]++;
                if (c[k] > have[k]) {
                    var b:Object = lu["mcRank" + k];
                    if (b != null && b.visible) {
                        return k;
                    }
                }
            }
            return -1;
        }

        private function guideFrame(s:Number, pl:Rectangle):void {
            if (frames % 10 != 0) {
                return;
            }
            var have:Array = ranks();
            var nx:int = pickNext(have);
            if (nx != nextIdx) {
                for (var i:int = 0; i < 4; i++) {
                    if (pluses[i] != null) {
                        pluses[i].holder.filters = i == nx ? glow : [];
                    }
                }
                nextIdx = nx;
            }
            // build 14: a highlighted skill always says why (Decade): GUIDE for a pinned guide, NEXT for the suggested order
            guideTag.visible = nx >= 0;
            var tagText:String = suggest ? "NEXT" : "GUIDE";
            if (guideTag.text != tagText) {
                guideTag.text = tagText;
            }
            if (frames % 30 == 0) {
                raise(guideTag);
                raise(guideBox);
            }
            if (nx >= 0) {
                var sp:Array = SPOTS["mcAbility" + nx];
                HudKit.textAt(guideTag, HudKit.at(pl, s, sp[0] + GUIDE_TAG[0], sp[1] + GUIDE_TAG[1], GUIDE_TAG[2], GUIDE_TAG[3]), 8 * s, "center");
            }
            var show:Boolean = levels != "" && hoverIdx >= 0 && tipObj == null && (cardFail || card == null); // the card has the guide in it
            guideBox.visible = show;
            if (!show) {
                return;
            }
            var key:String = SKILLS.charAt(hoverIdx);
            var nextLevel:int = -1;
            var c:Array = [0, 0, 0, 0];
            var order:String = "";
            for (var l:int = 0; l < levels.length; l++) {
                var k:int = SKILLS.indexOf(levels.charAt(l));
                c[k]++;
                var done:Boolean = c[k] <= have[k];
                var now:Boolean = !done && nextLevel < 0;
                if (now) {
                    nextLevel = l + 1;
                }
                var col:String = done ? "#7D8582" : now ? "#FFD24A" : k == 3 ? "#FFD86A" : "#D8D8D8";
                order += "<font color='" + col + "'>" + (now ? "[" + levels.charAt(l) + "]" : levels.charAt(l)) + "</font> ";
            }
            var html:String = (suggest ? "<font color='#D4A94A' size='" + Math.round(11 * s) + "'>SKILL ORDER</font><br>" :
                "<font color='#D4A94A' size='" + Math.round(11 * s) + "'>GUIDE: " + gTitle.toUpperCase() +
                (gBy != "" ? "  (" + gBy + ")" : "") + "</font><br>") + order;
            if (tips[key] != null && tips[key] != "") {
                html += "<br><font color='#D4A94A'>" + key + " TIP:</font> <font color='#E8DCC0'>" + tips[key] + "</font>";
            }
            if (nextLevel > 0) {
                var nk:String = levels.charAt(nextLevel - 1);
                html += "<br><font color='#F4E9CF'>" + (nk == key ? "Next: " + key + " (level " + nextLevel + ")" :
                    "Next: " + nk + " (level " + nextLevel + ")") + "</font>";
            }
            if (html + s == boxKey) {
                return; // the box stands as it is
            }
            boxKey = html + s;
            var r:Rectangle = HudKit.at(pl, s, GUIDE_BOX[0], GUIDE_BOX[1], GUIDE_BOX[2], GUIDE_BOX[3]);
            var tl:Point = (host as MovieClip).globalToLocal(new Point(r.x, r.y));
            var br:Point = (host as MovieClip).globalToLocal(new Point(r.right, r.bottom));
            var w:Number = br.x - tl.x;
            var pad:Number = 7 * (br.y - tl.y) / Math.max(1, r.height);
            guideText.x = pad;
            guideText.y = pad * 0.7;
            guideText.width = w - pad * 2;
            var f:TextFormat = guideText.defaultTextFormat;
            f.size = Math.max(8, Math.round(12 * (br.y - tl.y) / Math.max(1, r.height)));
            guideText.defaultTextFormat = f;
            guideText.htmlText = html;
            guideText.height = guideText.textHeight + 6;
            var h:Number = guideText.height + pad * 1.4;
            guideBox.graphics.clear();
            // a filled rim, never lineStyle (the client keeps a line style and draws stray lines)
            guideBox.graphics.beginFill(0x6A6A6A, 1);
            guideBox.graphics.drawRect(-1, -1, w + 2, h + 2);
            guideBox.graphics.beginFill(0x000000, 0.85);
            guideBox.graphics.drawRect(0, 0, w, h);
            guideBox.graphics.endFill();
            guideBox.x = tl.x;
            guideBox.y = br.y - h; // grows upward from the box's bottom, just above the bar
        }

        private function say(s:String):void {
            if (info != null) {
                info.appendText("\n" + s);
            }
        }
    }
}

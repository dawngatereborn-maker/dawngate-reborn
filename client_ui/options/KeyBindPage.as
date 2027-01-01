// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 the OpenDawngateServer contributors.
//
// The Options menu's Key Bindings tab (UI/Scaleform/Options/Options_KeyBinding.gfx). It takes KeyBindSearch's place and
// draws the whole tab: pages of keys with a quick cast switch, a bar for the key being changed, a search over commands
// and keys, and every command in one list. The game's own list stays in the movie, hidden, because Options.as fills it.
//
// Everything is laid out in the pixels of a 2560 x 1440 screen (the mock's), inside one sprite scaled by 1 / U.
// One see-through sprite over the page takes the mouse and looks the place up in `hits`, so nothing depends on clicks
// reaching buttons behind a mask, and our pictures never take a click.
//
// What the engine does with keys (read from the client program):
//   Options.OnKeyBind(slot 1 or 2, key, command, ctrl, alt, shift, set): the command gives up its old key in that slot,
//   whoever has the new key loses it in both slots, then the key is the command's. slot, command and set are read as whole
//   numbers (int, uint), the key as a Number. No call takes a key away: `clear` parks it on a command nobody has.
//   The Options window's Cancel loads the saved keys again, Save writes them.
package {
    import flash.display.DisplayObject;
    import flash.display.DisplayObjectContainer;
    import flash.display.GradientType;
    import flash.display.Graphics;
    import flash.display.Loader;
    import flash.display.MovieClip;
    import flash.display.Shape;
    import flash.display.Sprite;
    import flash.display.Stage;
    import flash.events.Event;
    import flash.events.FocusEvent;
    import flash.events.IOErrorEvent;
    import flash.events.KeyboardEvent;
    import flash.events.MouseEvent;
    import flash.external.ExternalInterface;
    import flash.geom.ColorTransform;
    import flash.geom.Matrix;
    import flash.net.URLRequest;
    import flash.text.TextField;
    import flash.text.TextFieldType;
    import flash.text.TextFormat;

    public class KeyBindPage extends MovieClip {
        private static const U:Number = 1.785; // pixels at 2560 x 1440 for one unit of the movie
        private static const ART:String = "UI/Scaleform/Options/keys/";
        private static const WIDE:Number = 1659, HIGH:Number = 800; // the tab's panel
        private static const LX:Number = 340, RX:Number = 1623, TOP:Number = 96; // the page: left, right, top
        private static const VIEW:Number = 696; // the page's height, 560 over the bar at the bottom
        private static const TW:Number = 166.7, GAP:Number = 14; // a key's width and the space between two

        // colors
        private static const INK:uint = 0xE6DCCD, MUT:uint = 0xCBC3B8, DIM:uint = 0x9D958C, EMB:uint = 0xFF6A26;
        private static const WHITE:uint = 0xFFFFFF, EDGE:uint = 0x45413E, PANEL:uint = 0x0C0505, HEAD:uint = 0x282020;

        // lettering: H the menu's body text, M its capitals. Where the letters' base line lies in a field, in ems
        private static const FACE:Object = {H: "$Body2", M: "$Header3"};
        private static const RISE:Object = {H: 20100 / 20480, M: 18520 / 20480};
        // the capitals' digits are small and hang low; on a key they get a capital letter's height: top and height, in ems
        private static const DIGIT:Array = [[0.457, 0.471], [0.442, 0.442], [0.457, 0.457], [0.442, 0.457], [0.442, 0.442],
            [0.442, 0.457], [0.468, 0.483], [0.442, 0.465], [0.457, 0.472], [0.457, 0.484]];

        // the game's commands: name, code (the program's own order)
        private static const PLAY:Array = [
            "Use Ability 1", 0x10000011, "Use Ability 2", 0x10000012, "Use Ability 3", 0x10000013,
            "Use Ability 4", 0x10000014, "Smart Cast Ability 1", 0x0F516DB9, "Smart Cast Ability 2", 0x0F516DBA,
            "Smart Cast Ability 3", 0x0F516DBB, "Smart Cast Ability 4", 0x0F516DBC, "Rank Ability 1", 0x0D635838,
            "Rank Ability 2", 0x0D635839, "Rank Ability 3", 0x0D63583A, "Rank Ability 4", 0x0D63583B,
            "Self Cast Ability 1", 0x10000016, "Self Cast Ability 2", 0x10000017, "Self Cast Ability 3", 0x10000018,
            "Self Cast Ability 4", 0x10000019, "Use Spell 1", 0x10000030, "Use Spell 2", 0x10000031,
            "Use Spell 3", 0x10000032, "Select Spell 1", 0x0FA2FDE0, "Select Spell 2", 0x0FA2FDE1,
            "Select Spell 3", 0x0FA2FDE2, "Smart Cast Spell 1", 0x10000040, "Smart Cast Spell 2", 0x10000041,
            "Smart Cast Spell 3", 0x10000042, "Use Consumable Item 1", 0x10000033, "Use Consumable Item 2", 0x10000034,
            "Center Camera", 0x0FAA3655, "Toggle Lock Camera", 0x0D635840, "Toggle Soft-Lock Camera", 0x0FE954CE,
            "Toggle Offset Lock Camera", 0x0FE954CF, "Toggle Offset Soft-Lock Camera", 0x0FE954D0, "Camera Up", 0x20000001,
            "Camera Down", 0x20000002, "Camera Left", 0x20000003, "Camera Right", 0x20000004,
            "Camera In", 0x20000009, "Camera Out", 0x2000000A, "Smooth Camera Scroll", 0xA686879F,
            "Move", 0x0FF7B24A, "Attack Move", 0x0D63583D, "Smart Cast Attack Move", 0x0FE545EE,
            "Return To Base", 0x10000015, "Ward", 0x0D63583E, "Smart Cast Ward", 0x0D63583F,
            "Stop", 0x0D63583C, "Hold Position", 0x0D635841, "Attention Ping", 0x0D635842,
            "Smart Cast Attention Ping", 0x0D635844, "Retreat Ping", 0x0D635843, "Smart Cast Retreat Ping", 0x0D635845,
            "Show Scoreboard (Hold)", 0x10000004, "Show Scoreboard (Toggle)", 0x496E1F2E, "Chat", 0x10000009,
            "Chat (Game Channel)", 0x10000008, "Show Chat", 0x10000010, "Show Item Shop", 0x10000029,
            "Show Spell Book", 0x0FA0613F, "HUD: Toggle UI", 0x8CA2749F, "HUD: Toggle Ping\\FPS", 0x599AEBEE,
            "Healthbars: Toggle All", 0xEAF00819, "Healthbars: Toggle Minions", 0xCFC45A89, "Healthbars: Toggle Players", 0xB285F7D7,
            "Healthbars: Toggle Player Names", 0x6F0592A9, "Target Shapers Only", 0x100A0389, "Select Ally 1", 0x100F3E61,
            "Select Ally 2", 0x100F3E62, "Select Ally 3", 0x100F3E63, "Select Ally 4", 0x100F3E64,
            "Emote: Careful", 0x100A3740, "Emote: Charge", 0x100A3741, "Emote: Compliment", 0x100A3742,
            "Emote: Dance", 0x100A374B, "Emote: Flirt", 0x100A3743, "Emote: Joke", 0x100A3744,
            "Emote: Laugh", 0x100A3745, "Emote: No", 0x100A3746, "Emote: Sorry", 0x100A3747,
            "Emote: Taunt", 0x100A3748, "Emote: Thank", 0x100A3749, "Emote: Yes", 0x100A374A];
        private static const SPEC:Array = [
            "Center Camera", 0x0FAA3655, "Free Camera", 0xBD13FF1C, "Smart Camera", 0xBD13FF1D,
            "Camera Up", 0x20000001, "Camera Down", 0x20000002, "Camera Left", 0x20000003,
            "Camera Right", 0x20000004, "Camera In", 0x20000009, "Camera Out", 0x2000000A,
            "Smooth Camera Scroll", 0xA686879F, "Show Scoreboard (Hold)", 0x10000004, "Show Scoreboard (Toggle)", 0x496E1F2E,
            "Chat", 0x10000009, "Chat (Game Channel)", 0x10000008, "Show Chat", 0x10000010,
            "Show Item Shop", 0x10000029, "Show Spell Book", 0x0FA0613F, "Disable/Enable In-Game Chat", 0x1268C033,
            "HUD: Toggle UI", 0x8CA2749F, "HUD: Toggle Ping\\FPS", 0x599AEBEE, "Healthbars: Toggle All", 0xEAF00819,
            "Healthbars: Toggle Minions", 0xCFC45A89, "Healthbars: Toggle Players", 0xB285F7D7, "Healthbars: Toggle Player Names", 0x6F0592A9,
            "Target Shapers Only", 0x100A0389, "Vision: Mortal Team", 0x24BBB38E, "Vision: Spirit Team", 0x4B21D1D4,
            "Vision: Mortal & Spirit Team", 0xA8B0E542, "Vision: All", 0xF3A2D1C8, "Vision: Selected Player", 0x7A0C1B60,
            "Select Mortal Player 1", 0x0529D83E, "Select Mortal Player 2", 0x0529D83D, "Select Mortal Player 3", 0x0529D83C,
            "Select Mortal Player 4", 0x0529D83B, "Select Mortal Player 5", 0x0529D83A, "Select Spirit Player 1", 0x6F7004A4,
            "Select Spirit Player 2", 0x6F7004A7, "Select Spirit Player 3", 0x6F7004A6, "Select Spirit Player 4", 0x6F7004A1,
            "Select Spirit Player 5", 0x6F7004A0];

        // the keys' names: code, the name shown here, the game's own name when it is another
        private static const KEYS:Array = [
            8, "Backspace", "", 9, "Tab", "", 13, "Enter", "", 19, "Pause", "", 3, "Break", "", 20, "Caps Lock", "",
            32, "Space", "Spacebar", 33, "Page Up", "", 34, "Page Down", "", 35, "End", "", 36, "Home", "",
            37, "Left", "Left Arrow", 38, "Up", "Up Arrow", 39, "Right", "Right Arrow", 40, "Down", "Down Arrow",
            44, "Print", "Print Screen", 45, "Insert", "", 46, "Del", "Delete", 47, "Help", "", 12, "Num Center", "",
            14, "Num Enter", "", 106, "Num *", "", 107, "Num +", "", 109, "Num -", "", 110, "Num .", "", 111, "Num /", "",
            144, "Num Lock", "", 145, "Scroll Lock", "", 186, ";", "", 187, "=", "", 188, ",", "", 189, "-", "", 190, ".", "",
            191, "/", "", 192, "`", "", 219, "[", "", 220, "\\", "", 221, "]", "", 222, "'", "", 226, "<>", "", 223, "\u00A7", "", 167, "\u00BD", "",
            1000, "Left Mouse", "", 1001, "Middle Mouse", "", 1002, "Right Mouse", "", 1003, "Mouse 4", "", 1004, "Mouse 5", ""];
        private static const MOUSE:Array = [1000, 1002, 1001, 1003, 1004]; // the player's button number -> the key's code
        private static const SHIFT:uint = 1, CTRL:uint = 2, ALT:uint = 4;
        // `clear` binds this command, which the game doesn't have, to the key and then to a code no keyboard sends
        private static const NOBODY:uint = 0x0DEAD0E5;
        private static const NO_KEY:Number = 232;

        // the check boxes of the Game tab this page shows too: ours -> the box's name
        private static const BOX:Object = {rng: "OptionShowSmartCastRange", cur: "OptionAttackMoveCursor",
            arng: "OptionShowAttackMoveRange", auto: "OptionEnableAutoAttack"};
        private static const BOX_DEFAULT:Object = {rng: false, cur: false, arng: false, auto: true};

        private static const TIP_QUICK:String = "Quick cast: fires at your pointer";
        private static const TIP_NORMAL:String = "Normal cast: shows the range first";

        // ---- the pages ----
        private var pages:Array = []; // {n, set, cast, rows: [[group]]}; group {t, items, k}; item {n, u, s, more, set, page, g}
        private var all:Array = []; // every item
        private var pairs:Array = []; // the items with a quick cast
        private var folds:Array = []; // the All Keys page: [name, set, [title, commands]...]
        private var codes:Array = [{}, {}]; // per set: command -> code
        private var names:Array = [{}, {}]; // per set: code -> command
        private var keyName:Object = {}; // code -> name shown
        private var keyCode:Object = {}; // name, the game's or ours -> code

        // ---- what is on the screen ----
        private var keys:Array = [{}, {}]; // per set: command -> [key, key]; a key is code * 8 + modifiers, 0 for none
        private var quick:Object = {}; // item id -> on quick cast
        private var page:int = 0;
        private var find:String = "";
        private var sel:Object = null; // the item whose bar is open
        private var bind:Object = null; // {set, c, s}: waits for a key
        private var note:Object = null; // {t: [[text, color]...], before}
        private var shut:Object = {}; // closed sections of All Keys
        private var scroll:Number = 0, full:Number = 0, seen:Number = VIEW; // how far down, the page's height, the part in view

        private var root0:DisplayObjectContainer = null;
        private var old:Array = []; // the game's own pieces of the tab, hidden while ours is there
        private var board:Sprite = null; // everything of ours, in pixels
        private var back:Sprite, body:Sprite, front:Sprite, tip:Sprite, bodyMask:Shape, glass:Sprite;
        private var input:TextField;
        private var typing:Boolean = false;
        private var hits:Array = []; // {x, y, w, h, act, arg, over, tip, below, body}
        private var hot:Object = null;
        private var pics:Object = {}; // name -> {all: [Loader], used: int}
        private var widths:Object = {};
        private var ruler:TextField = null;
        private var again:Boolean = false, tries:int = 0; // a width was a guess; how often the page was drawn again for it
        private var shown:Boolean = false, away:Boolean = true, listening:Boolean = false;
        private var listSeen:Object = null;
        private var stage0:Stage = null;
        private var drag:Number = -1;
        private var dirty:Boolean = false;

        public function KeyBindPage() {
            super();
            mouseEnabled = false;
            mouseChildren = false;
            plan();
            addEventListener(Event.ENTER_FRAME, onFrame, false, 0, false);
        }

        // ---- the plan of the pages: every command has one place ----

        private static function act(n:String, u:String, s:String = "", more:Array = null):Object {
            return {n: n, u: u, s: s, more: more != null ? more : []};
        }

        private static function grp(t:String, items:Array, k:String = "tiles"):Object {
            return {t: t, items: items, k: k};
        }

        // pairs of name and command
        private static function list(...a):Array {
            var out:Array = [];
            for (var i:int = 0; i + 1 < a.length; i += 2) {
                out.push(act(a[i], a[i + 1]));
            }
            return out;
        }

        // lists one behind the other: the client's concat puts a second list in as one entry
        private static function join(...lists):Array {
            var out:Array = [];
            for (var i:int = 0; i < lists.length; i++) {
                for (var j:int = 0; j < lists[i].length; j++) {
                    out.push(lists[i][j]);
                }
            }
            return out;
        }

        private static function hud():Array {
            return list("HUD", "HUD: Toggle UI", "Ping and FPS", "HUD: Toggle Ping\\FPS", "All Health Bars", "Healthbars: Toggle All",
                "Minion Health Bars", "Healthbars: Toggle Minions", "Player Health Bars", "Healthbars: Toggle Players",
                "Player Names", "Healthbars: Toggle Player Names");
        }

        // a code from the lists above; the client's own uint() spoils numbers from 0x80000000 on
        private static function whole(n:Number):uint {
            var high:int = int(Math.floor(n / 65536)), low:int = int(n - high * 65536);
            return uint(high << 16 | low);
        }

        private function plan():void {
            var i:int, set:int;
            for (set = 0; set < 2; set++) {
                var src:Array = set == 0 ? PLAY : SPEC;
                for (i = 0; i < src.length; i += 2) {
                    var code:uint = whole(src[i + 1]);
                    codes[set][src[i]] = code;
                    names[set][String(code)] = src[i];
                }
            }
            var abil:Array = [], spell:Array = [], ally:Array = [], mortal:Array = [], spirit:Array = [];
            for (i = 1; i <= 5; i++) {
                if (i <= 4) {
                    abil.push(act("Ability " + i, "Use Ability " + i, "Smart Cast Ability " + i,
                        [["Level up", "Rank Ability " + i], ["Cast on yourself", "Self Cast Ability " + i]]));
                    ally.push(act("Ally " + i, "Select Ally " + i));
                }
                if (i <= 3) {
                    spell.push(act("Spell " + i, "Use Spell " + i, "Smart Cast Spell " + i, [["Select spell", "Select Spell " + i]]));
                }
                mortal.push(act("Player " + i, "Select Mortal Player " + i));
                spirit.push(act("Player " + i, "Select Spirit Player " + i));
            }
            var emotes:Array = [];
            for (i = 0; i < PLAY.length; i += 2) {
                if (String(PLAY[i]).indexOf("Emote: ") == 0) {
                    emotes.push(act(String(PLAY[i]).substr(7), PLAY[i]));
                }
            }
            pages = [
                {n: "Combat", set: 0, cast: true, rows: [
                    [grp("Abilities", abil, "bare"), grp("Spells", spell, "bare")],
                    [grp("Attack", [act("Attack Move", "Attack Move", "Smart Cast Attack Move"), act("Shapers Only", "Target Shapers Only")], "atk")],
                    [grp("Movement", list("Move / Attack", "Move", "Stop", "Stop", "Hold", "Hold Position", "Return to Base", "Return To Base")),
                     grp("Consumables", list("Consumable 1", "Use Consumable Item 1", "Consumable 2", "Use Consumable Item 2"), "bare"),
                     grp("Ward", [act("Ward", "Ward", "Smart Cast Ward")], "on3")]]},
                {n: "Camera", set: 0, rows: [
                    [grp("Move the Camera", list("Up", "Camera Up", "Down", "Camera Down", "Left", "Camera Left", "Right", "Camera Right")),
                     grp("Zoom and Drag", list("Zoom In", "Camera In", "Zoom Out", "Camera Out", "Drag", "Smooth Camera Scroll"))],
                    [grp("Lock on Your Shaper", list("Center", "Center Camera", "Lock", "Toggle Lock Camera", "Soft Lock", "Toggle Soft-Lock Camera",
                        "Offset", "Toggle Offset Lock Camera", "Soft Offset", "Toggle Offset Soft-Lock Camera"))],
                    [grp("Select an Ally", ally)]]},
                {n: "Team", set: 0, rows: [
                    [grp("Pings", [act("Attention", "Attention Ping", "Smart Cast Attention Ping"), act("Retreat", "Retreat Ping", "Smart Cast Retreat Ping")]),
                     grp("Chat", list("Team", "Chat", "Everyone", "Chat (Game Channel)", "Show Chat", "Show Chat"))],
                    [grp("Emotes", emotes, "rows")]]},
                {n: "Menus", set: 0, rows: [
                    [grp("Menus", list("Item Shop", "Show Item Shop", "Spell Book", "Show Spell Book")),
                     grp("Scoreboard", list("Hold", "Show Scoreboard (Hold)", "Toggle", "Show Scoreboard (Toggle)"))],
                    [grp("Show or Hide", hud(), "wide")]]},
                {n: "Spectating", set: 1, rows: [
                    [grp("Mortal Team", mortal, "small"), grp("Spirit Team", spirit, "small")],
                    [grp("Vision", list("Mortal Team", "Vision: Mortal Team", "Spirit Team", "Vision: Spirit Team", "Both Teams", "Vision: Mortal & Spirit Team",
                        "Everything", "Vision: All", "Selected Player", "Vision: Selected Player"), "rows")],
                    [grp("Camera", list("Center", "Center Camera", "Free Camera", "Free Camera", "Smart Camera", "Smart Camera", "Up", "Camera Up",
                        "Down", "Camera Down", "Left", "Camera Left", "Right", "Camera Right", "Zoom In", "Camera In", "Zoom Out", "Camera Out",
                        "Drag", "Smooth Camera Scroll"), "rows")],
                    [grp("Screens and HUD", join(list("Scoreboard, Hold", "Show Scoreboard (Hold)", "Scoreboard, Toggle", "Show Scoreboard (Toggle)", "Chat", "Chat",
                        "Chat to Everyone", "Chat (Game Channel)", "Show Chat", "Show Chat", "Turn Chat On or Off", "Disable/Enable In-Game Chat",
                        "Item Shop", "Show Item Shop", "Spell Book", "Show Spell Book", "Target Shapers Only", "Target Shapers Only"), hud()), "rows")]]},
                {n: "All Keys", set: 0, rows: [], all: true}];
            for each (var p:Object in pages) {
                for each (var r:Array in p.rows) {
                    for each (var g:Object in r) {
                        for each (var a:Object in g.items) {
                            a.set = p.set;
                            a.page = p.n;
                            a.g = g.t;
                            a.k = g.k;
                            a.id = p.set + "|" + a.u;
                            all.push(a);
                            if (a.s != "") {
                                pairs.push(a);
                            }
                        }
                    }
                }
            }
            folds = [
                ["Abilities and Spells", 0, ["Normal Cast", join(span(1, 4), span(17, 19))], ["Quick Cast", join(span(5, 8), span(23, 25))],
                    ["Self Cast", span(13, 16)], ["Level Up", span(9, 12)], ["Select Spell", span(20, 22)]],
                ["Consumables and Ward", 0, ["Normal Cast", join(span(44, 44), span(26, 27))], ["Quick Cast", span(45, 45)]],
                ["Player Movement", 0, ["", join(span(40, 42), span(47, 47), span(46, 46), span(43, 43), span(65, 65))]],
                ["Camera Control", 0, ["", join(span(28, 28), span(66, 69), span(29, 39))]],
                ["Display", 0, ["", span(59, 64)]],
                ["Communication", 0, ["Pings", span(48, 51)], ["Expression", span(70, 81)], ["Chat", span(54, 56)]],
                ["Menus", 0, ["", join(span(52, 53), span(58, 58))]],
                ["Item Shop", 0, ["", span(57, 57)]],
                ["Spectating", 1, ["", every(SPEC)]]];
            for (i = 0; i < KEYS.length; i += 3) {
                keyName[KEYS[i]] = KEYS[i + 1];
                keyCode[KEYS[i + 1]] = KEYS[i];
                if (KEYS[i + 2] != "") {
                    keyCode[KEYS[i + 2]] = KEYS[i];
                }
            }
            for (i = 0; i < 36; i++) {
                var c:int = i < 10 ? 48 + i : 55 + i;
                keyName[c] = String.fromCharCode(c);
                keyCode[String.fromCharCode(c)] = c;
            }
            for (i = 0; i < 24; i++) {
                keyName[112 + i] = "F" + (i + 1);
                keyCode["F" + (i + 1)] = 112 + i;
                if (i < 10) {
                    keyName[96 + i] = "Num " + i;
                    keyCode["Num " + i] = 96 + i;
                }
            }
        }

        // the game's playing commands a to b, counted from 1
        private static function span(a:int, b:int):Array {
            var out:Array = [];
            for (var i:int = a - 1; i < b; i++) {
                out.push(PLAY[i * 2]);
            }
            return out;
        }

        private static function every(src:Array):Array {
            var out:Array = [];
            for (var i:int = 0; i < src.length; i += 2) {
                out.push(src[i]);
            }
            return out;
        }

        // ---- the game's side ----

        private static function ask(...a):* {
            try {
                return ExternalInterface.call.apply(null, a);
            } catch (err:Error) {
            }
            return null;
        }

        // "Shift+Control+Q" as the game writes it (Shift, Control, Alt, then the key) -> code * 8 + modifiers
        private function parse(s:String):int {
            var m:int = 0;
            if (s == null || s == "") {
                return 0;
            }
            for (var go:Boolean = true; go;) {
                go = false;
                for each (var w:Array in [["Shift+", SHIFT], ["Control+", CTRL], ["Ctrl+", CTRL], ["Alt+", ALT]]) {
                    if (s.length > w[0].length && s.substr(0, w[0].length) == w[0]) {
                        m |= w[1];
                        s = s.substr(w[0].length);
                        go = true;
                    }
                }
            }
            var c:* = keyCode[s];
            if (c === undefined || c == null) {
                c = unnamed(s);
            }
            return int(c) * 8 + m;
        }

        // a key the game has no name for, such as the one beside the left Shift in Europe: its text ends in the bare code
        // (0x000000E2). 0: no such text
        private function unnamed(s:String):int {
            var at:int = s.lastIndexOf("0x"), n:int = 0;
            if (at < 0 || s.length != at + 10) {
                return 0;
            }
            for (var i:int = at + 2; i < s.length; i++) {
                var d:int = "0123456789ABCDEF".indexOf(s.charAt(i).toUpperCase());
                if (d < 0) {
                    return 0;
                }
                n = n * 16 + d;
            }
            if (n > 0 && keyName[n] === undefined) {
                keyName[n] = "Key " + n;
            }
            return n;
        }

        // the keys of both sets as the game has them now; reset: that set's defaults first
        private function load(reset:int = -1):void {
            for (var set:int = 0; set < 2; set++) {
                var type:uint = set;
                var rows:Object = ask("Options.GetKeySettings", reset == set, type);
                var k:Object = {};
                var n:String;
                for (n in codes[set]) {
                    k[n] = [0, 0];
                }
                for each (var r:Object in rows) {
                    n = names[set][String(uint(r.code))];
                    if (n == null) {
                        n = String(r.command);
                        if (codes[set][n] === undefined) { // a command this page doesn't know: only All Keys shows it
                            lost(set, n);
                        }
                        names[set][String(uint(r.code))] = n;
                    }
                    codes[set][n] = uint(r.code);
                    k[n] = [parse(r.key0), parse(r.key1)];
                }
                keys[set] = k;
            }
        }

        private function lost(set:int, n:String):void {
            var f:Array = folds[folds.length - 1];
            if (n.substr(0, 13) == "Select Spell:") { // one for each spell of the game, beside Select Spell 1 to 3
                f = folds[0];
                f[f.length - 1][1].push(n);
            } else {
                if (f[0] != "Other" || f[1] != set) {
                    f = ["Other", set, ["", []]];
                    folds.push(f);
                }
                f[2][1].push(n);
            }
            var a:Object = act(n, n);
            a.set = set;
            a.page = "All Keys";
            a.g = "Other";
            a.k = "rows";
            a.id = set + "|" + n;
            all.push(a);
        }

        private static function weight(key:int):int {
            return (key & 1) + (key >> 1 & 1) + (key >> 2 & 1);
        }

        // which casts are quick: the game keeps two commands, so the one on the plainer key is the one in use. Without a
        // normal key only a plain quick key counts: Shift+W alone is what is left when W was taken away
        private function readQuick():void {
            for each (var a:Object in pairs) {
                var u:int = keys[a.set][a.u][0], s:int = keys[a.set][a.s][0];
                quick[a.id] = s != 0 && (u == 0 ? weight(s) == 0 : weight(s) < weight(u));
            }
        }

        private static function valid(key:int):Boolean {
            var c:Number = key >> 3, m:uint = key & 7;
            return c > 0 && ask("Options.IsValidBindKey", c, m) === true;
        }

        private function send(slot:int, key:int, command:uint, set:uint):void {
            var n:int = slot + 1; // a sum of ints is a Number to the client, which reads a whole number here
            ask("Options.OnKeyBind", n, Number(key >> 3), command, (key & CTRL) != 0, (key & ALT) != 0, (key & SHIFT) != 0, set);
        }

        // key to a command's slot, in the game and here; 0 takes the key away
        private function put(set:int, c:String, slot:int, key:int):void {
            var k:Object = keys[set];
            if (k[c][slot] == key) {
                return;
            }
            if (key == 0) {
                send(slot, k[c][slot], NOBODY, set);
                send(slot, NO_KEY * 8, NOBODY, set);
                k[c][slot] = 0;
                return;
            }
            for (var n:String in k) {
                for (var i:int = 0; i < 2; i++) {
                    if (k[n][i] == key) {
                        k[n][i] = 0;
                    }
                }
            }
            send(slot, key, codes[set][c], set);
            k[c][slot] = key;
        }

        // every key of a set as in `want`
        private function restore(set:int, want:Object):void {
            for (var pass:int = 0; pass < 2; pass++) {
                for (var n:String in want) {
                    for (var i:int = 0; i < 2; i++) {
                        if ((want[n][i] == 0) == (pass == 1)) {
                            put(set, n, i, want[n][i]);
                        }
                    }
                }
            }
        }

        private function copy(set:int):Object {
            var out:Object = {};
            for (var n:String in keys[set]) {
                out[n] = [keys[set][n][0], keys[set][n][1]];
            }
            return out;
        }

        // The other cast of an ability or spell keeps the letter of its key: Q to J takes Shift+Q to Shift+J, if nobody has
        // that. The ability bar in a match shows the letter of the normal cast, also while quick cast is on the plain key.
        private function follow(moves:Array):void {
            var todo:Array = [], n:String, m:Array;
            for each (m in moves) { // [set, command, its old key, its new key]
                var k:Object = keys[m[0]];
                for each (var a:Object in pairs) {
                    if (a.set == m[0] && (a.g == "Abilities" || a.g == "Spells") && (a.u == m[1] || a.s == m[1])) {
                        n = a.u == m[1] ? a.s : a.u;
                        if (m[2] != 0 && m[3] != 0 && weight(m[2]) == 0 && weight(m[3]) == 0 && k[n][0] >> 3 == m[2] >> 3 && weight(k[n][0]) > 0) {
                            todo.push([m[0], n, m[3] | k[n][0] & 7]);
                        }
                    }
                }
            }
            for each (m in todo) {
                var free:Boolean = valid(m[2]);
                for (n in keys[m[0]]) {
                    if (keys[m[0]][n][0] == m[2] || keys[m[0]][n][1] == m[2]) {
                        var moving:Boolean = false;
                        for each (var o:Array in todo) {
                            moving = moving || o[0] == m[0] && o[1] == n && keys[m[0]][n][0] == m[2];
                        }
                        free = free && moving;
                    }
                }
                m.push(free);
            }
            for each (m in todo) {
                if (m[3]) {
                    put(m[0], m[1], 0, m[2]);
                }
            }
        }

        private function flip(a:Object, v:Boolean):void {
            if (quick[a.id] == v) {
                return;
            }
            var u:Array = keys[a.set][a.u].concat(), s:Array = keys[a.set][a.s].concat();
            for (var i:int = 0; i < 2; i++) {
                put(a.set, a.u, i, s[i]);
                put(a.set, a.s, i, u[i]);
            }
            quick[a.id] = v;
            // a key changed in the game's old list left the other cast on the old letter
            var n:int = int(a.u.charAt(a.u.length - 1)) - 1, home:int = (a.g == "Abilities" ? "QWER" : "123").charCodeAt(n) * 8;
            if (keys[a.set][v ? a.u : a.s][0] == home + SHIFT) {
                follow([[a.set, v ? a.s : a.u, home, keys[a.set][v ? a.s : a.u][0]]]);
            }
        }

        // the Game tab's check box of that name: Options.as saves what those boxes show
        private function box(id:String):Object {
            try {
                var tabs:Object = root0.parent.parent.parent; // the movie, its Loader, the tab, the tabs
                var game:Object = tabs["tab2"].getChildAt(0).content;
                return game[BOX[id]];
            } catch (err:Error) {
            }
            return null;
        }

        private function on(id:String):Boolean {
            var b:Object = box(id);
            return b != null && b.selected === true;
        }

        private function setBox(id:String, v:Boolean):void {
            var b:Object = box(id);
            if (b != null) {
                b.selected = v;
            }
        }

        // ---- life ----

        private function onFrame(e:Event):void {
            var now:Boolean = stage != null && parent != null && parent.visible && inFront();
            if (stage == null) {
                away = true;
            }
            if (board == null && (!now || !make())) {
                return;
            }
            if (now != shown) {
                shown = now;
                if (now) {
                    attach(true);
                    open();
                } else {
                    stopBind();
                    note = null;
                    sel = null;
                    listen(false);
                    attach(false);
                }
            }
            if (!shown) {
                return;
            }
            var l:Object = listNow();
            if (l !== listSeen && bind == null) { // Options.as filled its list again: the keys may be others (a login's keys
                // arrived). While the page waits for a key this waits too
                listSeen = l;
                load();
                readQuick();
                dirty = true;
            }
            if (dirty) {
                draw();
                if (again && tries < 30) {
                    tries++;
                    dirty = true;
                }
                again = false;
            }
        }

        private function listNow():Object {
            try {
                return root0["tl"].dataProvider;
            } catch (err:Error) {
            }
            return null;
        }

        // is this the tab whose button is chosen? the client can say `visible` of a tab behind another one
        private function inFront():Boolean {
            try {
                var b:Object = parent.parent.parent.parent.parent["btnKeyBinding"]; // movie, Loader, tab, tabs, window
                return b == null || b.selected !== false;
            } catch (err:Error) {
            }
            return true;
        }

        // Our page is in the movie only while the tab is in front. The Options window places itself by its own size when it
        // opens, and a page that was never drawn leaves the client without one: the window then lies far off the screen.
        private function attach(v:Boolean):void {
            var i:int, o:DisplayObject;
            if (v) {
                old = [];
                for (i = 0; i < root0.numChildren; i++) {
                    o = root0.getChildAt(i);
                    if (o !== this && o.visible) {
                        o.visible = false;
                        old.push(o);
                    }
                }
                root0.addChildAt(ruler, 0);
                root0.addChild(board);
                return;
            }
            if (board.parent != null) {
                board.parent.removeChild(board);
            }
            if (ruler.parent != null) {
                ruler.parent.removeChild(ruler);
            }
            for each (o in old) {
                o.visible = true;
            }
            old = [];
        }

        private function make():Boolean {
            root0 = parent;
            if (root0 == null || root0.getChildByName("tl") == null || root0.getChildByName("resetBtn") == null) {
                return false;
            }
            board = new Sprite();
            board.scaleX = board.scaleY = 1 / U;
            board.graphics.beginFill(PANEL, 1);
            board.graphics.drawRect(0, 0, WIDE, HIGH);
            board.graphics.endFill();
            ruler = new TextField(); // behind the page, not off the stage: there the client may measure nothing
            ruler.embedFonts = true;
            ruler.selectable = false;
            ruler.mouseEnabled = false;
            ruler.multiline = false;
            ruler.wordWrap = false;
            ruler.width = 1200;
            ruler.height = 100;
            ruler.scaleX = ruler.scaleY = 1 / U;
            back = layer();
            body = layer();
            bodyMask = new Shape();
            board.addChild(bodyMask);
            front = layer();
            input = new TextField();
            input.type = TextFieldType.INPUT;
            input.embedFonts = true;
            input.multiline = false;
            input.wordWrap = false;
            input.maxChars = 30;
            input.defaultTextFormat = new TextFormat(FACE.H, 24, INK);
            input.text = "";
            place(input, "H", 24, 395, 36, 280);
            input.addEventListener(Event.CHANGE, onInput);
            input.addEventListener(KeyboardEvent.KEY_DOWN, onInputKey);
            input.addEventListener(KeyboardEvent.KEY_UP, onInputUp);
            input.addEventListener(FocusEvent.FOCUS_IN, onTyping);
            input.addEventListener(FocusEvent.FOCUS_OUT, onTyping);
            board.addChild(input);
            glass = new Sprite();
            glass.graphics.beginFill(0, 0.01); // the client passes nothing to a fill it can't see
            glass.graphics.drawRect(0, 0, WIDE, HIGH);
            glass.graphics.endFill();
            glass.focusRect = false;
            glass.addEventListener(MouseEvent.CLICK, onClick);
            glass.addEventListener(MouseEvent.MOUSE_DOWN, onDown);
            glass.addEventListener(MouseEvent.MOUSE_MOVE, onMove);
            glass.addEventListener(MouseEvent.ROLL_OUT, onOut);
            glass.addEventListener(MouseEvent.MOUSE_WHEEL, onWheel);
            board.addChild(glass);
            tip = layer();
            return true;
        }

        private function layer():Sprite {
            var s:Sprite = new Sprite();
            s.mouseEnabled = false;
            s.mouseChildren = false;
            board.addChild(s);
            return s;
        }

        // the tab comes on the screen
        private function open():void {
            if (away) { // the Options window was opened anew
                away = false;
                page = 0;
                find = "";
                input.text = "";
                scroll = 0;
                shut = {};
            }
            stage0 = stage;
            listen(true);
            listSeen = listNow();
            load();
            readQuick();
            dirty = true;
        }

        private function listen(v:Boolean):void {
            if (stage0 == null || v == listening) {
                return;
            }
            listening = v;
            if (v) {
                stage0.addEventListener(KeyboardEvent.KEY_DOWN, onKey, true, 1000);
                stage0.addEventListener(KeyboardEvent.KEY_DOWN, onKey, false, 1000);
                stage0.addEventListener(MouseEvent.MOUSE_DOWN, onStageDown, false, 1000);
                stage0.addEventListener(MouseEvent.MOUSE_UP, onStageUp, false, 1000);
            } else {
                stage0.removeEventListener(KeyboardEvent.KEY_DOWN, onKey, true);
                stage0.removeEventListener(KeyboardEvent.KEY_DOWN, onKey, false);
                stage0.removeEventListener(MouseEvent.MOUSE_DOWN, onStageDown, false);
                stage0.removeEventListener(MouseEvent.MOUSE_UP, onStageUp, false);
            }
        }

        private function focus(o:*):void { // never read stage.focus: it has stopped the client before
            try {
                if (stage0 != null) {
                    stage0.focus = o;
                }
            } catch (err:Error) {
            }
        }

        // ---- changing a key ----

        private function startBind(set:int, c:String, s:int):void {
            stopBind();
            bind = {set: set, c: c, s: s};
            ask("Options.OnBeginKeyBind"); // the game stops taking keys for itself
            focus(glass);
        }

        private function stopBind():void {
            if (bind != null) {
                bind = null;
                ask("Options.OnEndKeyBind");
                focus(null);
            }
        }

        private function give(key:int):void {
            var set:int = bind.set, c:String = bind.c, s:int = bind.s, k:Object = keys[set], was:int = k[c][s];
            stopBind();
            dirty = true;
            if (key == was) {
                note = null;
                return;
            }
            var before:Object = copy(set), other:String = "", at:int = 0;
            for (var n:String in k) {
                for (var i:int = 0; i < 2; i++) {
                    if (k[n][i] == key) {
                        other = n;
                        at = i;
                    }
                }
            }
            put(set, c, s, key);
            if (other != "") { // a key in use changes places
                put(set, other, at, was);
            }
            if (s == 0) {
                follow(other != "" && at == 0 ? [[set, c, was, key], [set, other, key, was]] : [[set, c, was, key]]);
            }
            note = {before: before, set: set, t: other != "" ? [[was != 0 ? "Swapped with " : "Taken from ", MUT], [label(set, other, at), INK]] :
                [["Now on ", MUT], [text(key), INK]]};
        }

        private function clear():void {
            var b:Object = bind, before:Object = copy(b.set);
            stopBind();
            put(b.set, b.c, b.s, 0);
            note = {before: before, set: b.set, t: [["No key now", MUT]]};
        }

        private function onKey(e:KeyboardEvent):void {
            if (bind == null) {
                if (e.keyCode == 27 && note != null) {
                    note = null;
                    dirty = true;
                }
                return;
            }
            e.stopImmediatePropagation();
            e.preventDefault();
            if (e.keyCode == 27) {
                stopBind();
                if (note == null) {
                    sel = null;
                }
                dirty = true;
                return;
            }
            press(int(e.keyCode), e.ctrlKey, e.altKey, e.shiftKey);
        }

        private function press(code:int, ctrl:Boolean, alt:Boolean, shift:Boolean):void {
            var key:int = code * 8 + (shift ? SHIFT : 0) + (ctrl ? CTRL : 0) + (alt ? ALT : 0);
            if (keyName[code] !== undefined && valid(key)) {
                give(key);
            }
        }

        private function onStageDown(e:MouseEvent):void {
            if (bind != null && e.target !== glass) { // a click beside the page: nothing changed
                stopBind();
                if (note == null) {
                    sel = null;
                }
                dirty = true;
            }
            if (e.target !== glass) {
                focus(null);
            }
        }

        private function onStageUp(e:MouseEvent):void {
            drag = -1;
        }

        // ---- names ----

        private function text(key:int):String {
            if (key == 0) {
                return "";
            }
            return (key & CTRL ? "Ctrl+" : "") + (key & ALT ? "Alt+" : "") + (key & SHIFT ? "Shift+" : "") + keyName[key >> 3];
        }

        // the parts of a key: Ctrl + Shift + 1
        private function parts(key:int):Array {
            var out:Array = [];
            if (key & CTRL) {
                out.push("Ctrl", "+");
            }
            if (key & ALT) {
                out.push("Alt", "+");
            }
            if (key & SHIFT) {
                out.push("Shift", "+");
            }
            out.push(keyName[key >> 3]);
            return out;
        }

        private function main(a:Object):String {
            return a.s != "" && quick[a.id] ? a.s : a.u;
        }

        private function owner(set:int, c:String):Object {
            for each (var a:Object in all) {
                if (a.set == set) {
                    if (a.u == c || a.s != "" && a.s == c) {
                        return a;
                    }
                    for each (var m:Array in a.more) {
                        if (m[1] == c) {
                            return a;
                        }
                    }
                }
            }
            return null;
        }

        private function label(set:int, c:String, s:int):String {
            var a:Object = owner(set, c), t:String = "";
            if (a == null) {
                return c;
            }
            for each (var m:Array in a.more) {
                if (m[1] == c) {
                    t = ", " + String(m[0]).toLowerCase();
                }
            }
            if (t == "" && c != main(a)) {
                t = c == a.s ? ", quick cast" : ", normal cast";
            }
            return a.n + t + (s == 1 ? ", second key" : "");
        }

        private static function shownName(c:String):String {
            return c.split("Smart Cast").join("Quick Cast");
        }

        // ---- drawing: text ----

        private function place(t:TextField, f:String, px:Number, x:Number, y:Number, w:Number):void {
            t.x = x - 2;
            t.y = y + 0.86 * px - RISE[f] * px - 2;
            t.width = w + 8;
            t.height = px * 1.6 + 6;
        }

        private function wide(s:String, f:String, px:Number):Number {
            var id:String = f + px + s;
            if (widths[id] === undefined) {
                ruler.defaultTextFormat = fmt(f, px, INK);
                ruler.text = s + "|"; // the client may leave a space at the end out
                var w:Number = ruler.textWidth;
                ruler.text = "|";
                w -= ruler.textWidth;
                if (w < 1) { // no answer from the client yet: a guess, and the page is drawn again
                    again = true;
                    return s.length * px * 0.5;
                }
                widths[id] = w;
            }
            return widths[id];
        }

        private static function fmt(f:String, px:Number, c:uint):TextFormat {
            var t:TextFormat = new TextFormat(FACE[f], px, c);
            t.kerning = true;
            return t;
        }

        // a line of text, its box px high as in the mock; gives its width
        private function put_(to:Sprite, s:String, f:String, px:Number, c:uint, x:Number, y:Number):Number {
            var w:Number = wide(s, f, px);
            var t:TextField = new TextField();
            t.embedFonts = true;
            t.selectable = false;
            t.mouseEnabled = false;
            t.multiline = false;
            t.wordWrap = false;
            t.defaultTextFormat = fmt(f, px, c);
            t.text = s;
            place(t, f, px, x, y, w);
            to.addChild(t);
            return w;
        }

        private function mid(to:Sprite, s:String, f:String, px:Number, c:uint, cx:Number, y:Number):void {
            put_(to, s, f, px, c, cx - wide(s, f, px) / 2, y);
        }

        // ---- drawing: shapes and pictures ----

        private static function rect(g:Graphics, x:Number, y:Number, w:Number, h:Number, c:uint, a:Number = 1):void {
            g.beginFill(c, a);
            g.drawRect(x, y, w, h);
            g.endFill();
        }

        private static function frame(g:Graphics, x:Number, y:Number, w:Number, h:Number, fill:uint, edge:uint):void {
            rect(g, x, y, w, h, edge);
            rect(g, x + 1, y + 1, w - 2, h - 2, fill);
        }

        private static function fade(g:Graphics, x:Number, y:Number, w:Number, c:uint, end:Number, part:Number):void {
            var m:Matrix = new Matrix();
            m.createGradientBox(w * part, 1, 0, x, y);
            g.beginGradientFill(GradientType.LINEAR, [c, c], [1, end], [0, 255], m);
            g.drawRect(x, y, w * part, 1);
            g.endFill();
        }

        // a picture of ours, w x h of its own pixels, shown at sx, sy times that. One Loader stays per place it is used in
        private function pic(to:Sprite, name:String, x:Number, y:Number, sx:Number = 1, sy:Number = 1):Loader {
            var p:Object = pics[name];
            if (p == null) {
                p = pics[name] = {all: [], used: 0};
            }
            var l:Loader;
            if (p.used < p.all.length) {
                l = p.all[p.used];
            } else {
                l = new Loader();
                l.mouseEnabled = false;
                l.mouseChildren = false;
                l.contentLoaderInfo.addEventListener(IOErrorEvent.IO_ERROR, onNoPic);
                try {
                    l.load(new URLRequest("img://" + ART + name + ".dds"));
                } catch (err:Error) {
                }
                p.all.push(l);
            }
            p.used++;
            l.x = x;
            l.y = y;
            l.scaleX = sx;
            l.scaleY = sy;
            to.addChild(l);
            return l;
        }

        private function onNoPic(e:IOErrorEvent):void {
        }

        private static function empty(s:Sprite):void {
            while (s.numChildren > 0) {
                s.removeChildAt(0);
            }
            s.graphics.clear();
        }

        private function hit(x:Number, y:Number, w:Number, h:Number, act:String, arg:* = null, over:Function = null, tipText:String = "", below:Boolean = false):void {
            hits.push({x: x, y: y, w: w, h: h, act: act, arg: arg, over: over, tip: tipText, below: below, body: inBody});
        }

        private var inBody:Boolean = false;

        // brighter under the pointer
        private static function lift(o:DisplayObject, k:Number):Function {
            return function (v:Boolean):void {
                o.transform.colorTransform = v ? new ColorTransform(k, k, k, 1) : new ColorTransform();
            };
        }

        private function part(to:Sprite):Sprite {
            var s:Sprite = new Sprite();
            to.addChild(s);
            return s;
        }

        // ---- drawing: the pieces ----

        private function button(to:Sprite, t:String, x:Number, y:Number, lit:Boolean, act:String, arg:*, tipText:String = ""):Number {
            var w:Number = wide(t, "M", 23) + 44, s:Sprite = part(to);
            rect(s.graphics, x, y, w, 46, 0x2B2422); // under the picture until it is there
            pic(s, "stone", x, y, w / 588, 0.5);
            put_(s, t, "M", 23, lit ? EMB : INK, x + 22, y + 11.5);
            hit(x, y, w, 46, act, arg, lift(s, 1.3), tipText);
            return w;
        }

        private function check(to:Sprite, id:String, t:String, x:Number, y:Number):Number {
            var s:Sprite = part(to), w:Number = 49 + wide(t, "H", 24);
            put_(to, t, "H", 24, MUT, x + 49, y + 11);
            pic(s, on(id) ? "on" : "off", x, y + 5.5);
            hit(x, y, w, 46, "box", id, lift(s, 1.6));
            return w;
        }

        private function dash(g:Graphics, cx:Number, cy:Number):void {
            rect(g, cx - 10, cy - 1, 20, 2, 0x6A625E);
        }

        // the key on a stone: words in capitals, broken into lines when they don't fit
        private function face(to:Sprite, key:int, px:Number, c:uint, x:Number, y:Number, w:Number, h:Number):void {
            var name:String = keyName[key >> 3];
            var bits:Array = []; // {s, f, px, c, w, h}
            if (key == 0) {
                var none:Shape = new Shape(); // over the picture
                dash(none.graphics, x + w / 2, y + h / 2);
                to.addChild(none);
                return;
            }
            if ((key & 7) == 0 && (key >> 3) >= 112 && (key >> 3) <= 135) {
                var fw:Number = -3, i:int;
                for (i = 0; i < name.length; i++) {
                    fw += big(null, name.charAt(i), 38, c, 0, 0) + 3;
                }
                var fx:Number = x + (w - fw) / 2;
                for (i = 0; i < name.length; i++) {
                    fx += big(to, name.charAt(i), 38, c, fx, y + (h - 38) / 2) + 3;
                }
                return;
            }
            for each (var p:String in parts(key)) {
                if (p == "+" && bits.length > 0) {
                    bits.push({s: "+", px: px * 0.7, plus: true});
                } else {
                    for each (var q:String in (p.indexOf("Mouse") >= 0 ? p.split(" ") : [p])) {
                        bits.push({s: q.toUpperCase(), px: px, plus: false});
                    }
                }
            }
            var lines:Array = [[]], lw:Array = [0], room:Number = w - 12, b:Object;
            for each (b in bits) {
                b.w = b.plus ? wide("+", "H", b.px) : big(null, b.s, b.px, c, 0, 0);
                var n:int = lines.length - 1;
                if (lines[n].length > 0 && lw[n] + 5 + b.w > room + 0.5) {
                    lines.push([]);
                    lw.push(0);
                    n++;
                }
                lw[n] += b.w + (lines[n].length > 0 ? 5 : 0);
                lines[n].push(b);
            }
            var top:Number = y + (h - lines.length * px - (lines.length - 1) * 5) / 2;
            for (var j:int = 0; j < lines.length; j++) {
                var bx:Number = x + (w - lw[j]) / 2;
                for each (b in lines[j]) {
                    var by:Number = top + (px - b.px) / 2;
                    if (b.plus) {
                        put_(to, "+", "H", b.px, DIM, bx, by);
                    } else {
                        big(to, b.s, b.px, c, bx, by);
                    }
                    bx += b.w + 5;
                }
                top += px + 5;
            }
        }

        // capitals on a key; a single digit at a capital's height. Gives the width; draws only with a place to draw to
        private function big(to:Sprite, s:String, px:Number, c:uint, x:Number, y:Number):Number {
            var d:int = s.length == 1 ? "0123456789".indexOf(s) : -1;
            if (d < 0) {
                return to == null ? wide(s, "M", px) : put_(to, s, "M", px, c, x, y);
            }
            var size:Number = Math.round(px * 0.72 / DIGIT[d][1]); // a text size is a whole number
            // put_ sets the base line 0.86 of the size under y; the digit's top belongs 0.14 px under the box's top
            return to == null ? wide(s, "M", size) : put_(to, s, "M", size, c, x, y + px * 0.14 + (DIGIT[d][0] - 0.86) * size);
        }

        private function waits(set:int, c:String, s:int):Boolean {
            return bind != null && bind.set == set && bind.c == c && bind.s == s;
        }

        // one key on its stone, its name and its quick cast switch
        private function tile(to:Sprite, a:Object, x:Number, y:Number, k:String):void {
            var small:Boolean = k == "small", w:Number = small ? 106 : TW, h:Number = small ? 84 : 118;
            var q:Boolean = a.s != "" && quick[a.id], m:String = main(a), key:int = keys[a.set][m][0], w8:Boolean = waits(a.set, m, 0);
            var s:Sprite = part(to), n:String = small ? "small" : "key", t:String = text(key);
            rect(s.graphics, x, y, w, h, w8 ? 0 : 0x2B2422);
            pic(s, n + (w8 ? "-wait" : q ? "-quick" : sel === a ? "-open" : ""), x, y, small ? 1 : TW / 167, 1);
            if (w8) {
                mid(s, "PRESS", "M", 27, WHITE, x + w / 2, y + h / 2 - 29.5);
                mid(s, "A KEY", "M", 27, WHITE, x + w / 2, y + h / 2 + 2.5);
            } else {
                face(s, key, t.length > 5 ? 25 : t.length > 1 ? 34 : small ? 44 : 66, q ? WHITE : INK, x, y, w, h);
            }
            var bare:Boolean = k == "bare" || k == "atk" || k == "on3";
            hit(x, y, w, h, "tile", a, lift(s, 1.3), bare ? a.n : "");
            y += h;
            if (a.n == "Shapers Only") {
                mid(to, a.n, "H", 23, MUT, x + w / 2, y + 2);
                mid(to, "(Hold)", "H", 20, DIM, x + w / 2, y + 30);
            } else if (!bare) {
                mid(to, a.n, "H", 23, MUT, x + w / 2, y + 10.5);
                y += 44;
            }
            if (a.s != "") {
                var ch:Number = k == "on3" ? 44 : 52, cw:Number = 45 + wide("Quick", "H", 23), cx:Number = x + (w - cw) / 2, cs:Sprite = part(to);
                pic(cs, q ? "on" : "off", cx, y + (ch - 35) / 2);
                put_(to, "Quick", "H", 23, q ? INK : DIM, cx + 45, y + (ch - 23) / 2);
                hit(x, y, w, ch, "quick", a, lift(cs, 1.6), q ? TIP_QUICK : TIP_NORMAL, true);
            }
        }

        // a key in a line or in the bar
        private function slot(to:Sprite, a:Object, c:String, s:int, x:Number, y:Number, w:Number):void {
            var w8:Boolean = waits(a.set, c, s), key:int = keys[a.set][c][s], b:Shape = new Shape(), t:Sprite = part(to);
            var paint:Function = function (v:Boolean):void {
                b.graphics.clear();
                frame(b.graphics, x, y, w, 42, 0, w8 ? WHITE : v ? DIM : EDGE);
            };
            paint(false);
            t.addChild(b);
            if (w8) {
                mid(t, "Press a key", "H", 23, WHITE, x + w / 2, y + 9.5);
            } else if (key == 0) {
                var d:Shape = new Shape();
                dash(d.graphics, x + w / 2, y + 21);
                t.addChild(d);
            } else {
                var px:Number = text(key).length > 13 ? 19 : 24, ps:Array = parts(key), tw:Number = -3, i:int;
                for (i = 0; i < ps.length; i++) {
                    tw += wide(ps[i], "H", i % 2 ? px * 0.8 : px) + 3;
                }
                var tx:Number = x + (w - tw) / 2;
                for (i = 0; i < ps.length; i++) {
                    var pz:Number = i % 2 ? px * 0.8 : px;
                    tx += put_(t, ps[i], "H", pz, i % 2 ? DIM : INK, tx, y + (42 - pz) / 2) + 3;
                }
            }
            hit(x, y, w, 42, "slot", {a: a, c: c, s: s}, paint);
        }

        private function row(to:Sprite, a:Object, tag:String, two:Boolean, x:Number, y:Number, w:Number):void {
            var tw:Number = put_(to, a.n, "H", 24, MUT, x, y + 15);
            if (tag != "") {
                put_(to, tag, "H", 19, DIM, x + tw + 14, y + 17.5);
            }
            fade(to.graphics, x, y + 53, w, 0x4A4442, 0, 0.94);
            if (two) {
                slot(to, a, main(a), 0, x + w - 412, y + 6, 200);
                slot(to, a, main(a), 1, x + w - 200, y + 6, 200);
            } else {
                slot(to, a, main(a), 0, x + w - 200, y + 6, 200);
            }
        }

        private function title(to:Sprite, t:String, x:Number, y:Number, right:Number):void {
            var tw:Number = put_(to, t, "H", 28, INK, x, y);
            fade(to.graphics, x + tw + 16, y + 17, right - x - tw - 16, 0x5A524E, 0.19, 1);
        }

        // a group's height, without drawing it
        private static function tall(g:Object):Number {
            var n:int = g.items.length;
            if (g.k == "rows") {
                return 46 + Math.ceil(n / 2) * 54;
            }
            if (g.k == "wide") {
                return 46 + n * 54;
            }
            var h:Number = g.k == "small" ? 130 : 164, more:Number = 0;
            for each (var a:Object in g.items) {
                var m:Number = (g.k == "bare" || g.k == "atk" || g.k == "on3" ? 0 : 44) + (a.s != "" ? (g.k == "on3" ? 44 : 52) : 0);
                more = Math.max(more, m);
            }
            return h + more;
        }

        private function group(to:Sprite, g:Object, x:Number, y:Number, right:Number):void {
            var i:int, n:int = g.items.length;
            if (g.k == "wide") {
                title(to, g.t, x, y, right - 428);
                mid(to, "Key", "H", 20, DIM, right - 312, y + 4);
                mid(to, "Second key", "H", 20, DIM, right - 100, y + 4);
            } else {
                title(to, g.t, x, y, right);
            }
            y += 46;
            for (i = 0; i < n; i++) {
                if (g.k == "wide") {
                    row(to, g.items[i], "", true, x, y + i * 54, right - x);
                } else if (g.k == "rows") {
                    var w:Number = (right - x - 52) / 2;
                    row(to, g.items[i], "", false, x + (i % 2) * (w + 52), y + int(i / 2) * 54, w);
                } else {
                    tile(to, g.items[i], x + i * ((g.k == "small" ? 106 : TW) + GAP), y, g.k);
                }
            }
            if (g.k == "atk") {
                x += 2 * (TW + GAP) + 32;
                put_(to, "Attack Move Target", "H", 24, MUT, x, y);
                var cur:Boolean = on("cur");
                w = button(to, "CLOSEST TO ME", x, y + 36, !cur, "cur", false);
                button(to, "CLOSEST TO CURSOR", x + w + 10, y + 36, cur, "cur", true);
                w = check(to, "arng", "Show Attack Range", x, y + 98);
                check(to, "auto", "Enable Auto Attacks", x + w + 28, y + 98);
            }
        }

        private static function groupWide(g:Object):Number {
            var n:int = g.items.length;
            return n * (g.k == "small" ? 106 : TW) + (n - 1) * GAP;
        }

        // ---- drawing: the page ----

        private function draw():void {
            dirty = false;
            hot = null;
            hits = [];
            for each (var p:Object in pics) {
                p.used = 0;
            }
            empty(back);
            empty(body);
            empty(front);
            empty(tip);
            var pg:Object = pages[page], x:Number, w:Number, i:int;
            // the pages
            for (i = 0; i < pages.length; i++) {
                var lit:Boolean = i == page && find == "", y:Number = 22 + i * 62;
                var b:Shape = new Shape();
                back.addChild(b);
                navPaint(b, y, lit)(false);
                if (i > 0) {
                    fade(back.graphics, 30, y, 260, 0x4A4442, 0, 0.92);
                }
                put_(back, pages[i].n, "H", 27, lit ? EMB : MUT, 50, y + 17.5);
                hit(30, y, 260, 62, "page", i, navPaint(b, y, lit));
            }
            // the search field
            frame(back.graphics, LX, 24, 400, 48, 0, typing ? DIM : EDGE);
            glassIcon(back.graphics, 355, 35);
            hit(LX, 24, 400, 48, "find");
            if (find == "") {
                put_(back, "Search", "H", 24, DIM, 397, 36);
            } else {
                cross(back.graphics, 713, 48, MUT);
                hit(687, 25, 52, 46, "nofind");
            }
            if (pg.cast && find == "") {
                var q:int = 0, qn:int = 0;
                for each (var a:Object in pairs) {
                    if (a.g == "Abilities" || a.g == "Spells") {
                        qn++;
                        q += quick[a.id] ? 1 : 0;
                    }
                }
                var bw:Number = wide("QUICK CAST ALL", "M", 23) + wide("NORMAL CAST ALL", "M", 23) + 98;
                var cw:Number = 49 + wide("Show Cast Ranges", "H", 24);
                x = LX + 400 + (RX - LX - 400 - bw - cw) / 2;
                w = button(back, "QUICK CAST ALL", x, 25, q == qn, "all", true, TIP_QUICK);
                button(back, "NORMAL CAST ALL", x + w + 10, 25, q == 0, "all", false, TIP_NORMAL);
                check(back, "rng", "Show Cast Ranges", RX - cw, 25);
            }
            // back to the defaults
            var rs:Sprite = part(back);
            pic(rs, "reset", 30, 728);
            hit(30, 727, 260, 47, "reset", null, lift(rs, 1.35));

            var bar:Boolean = sel != null && (bind != null || note != null), over:Boolean = bar && pg.cast && find == "";
            var skip:int = !over ? -1 : sel.g == "Abilities" || sel.g == "Spells" ? 1 : sel.g == "Attack" ? 0 : 1;
            var view:Number = bar && !over ? 560 : VIEW;
            seen = view;
            full = pageTall(pg);
            scroll = Math.max(0, Math.min(scroll, full - view));
            inBody = true;
            content(pg, view, skip);
            inBody = false;
            var cut:Boolean = full > view + 1;
            bodyMask.graphics.clear(); // drawn anew for each size: a scaled mask is not to be trusted in the client
            if (cut) {
                rect(bodyMask.graphics, LX, TOP, RX - LX, view, 0);
            }
            body.mask = cut ? bodyMask : null;
            if (cut) {
                var th:Number = Math.max(50, view * view / full), ty:Number = TOP + (view - th) * scroll / (full - view);
                rect(front.graphics, 1634, TOP, 9, view, 0x1A1212);
                rect(front.graphics, 1634, ty, 9, th, 0x8A7A68);
                hit(1626, TOP, 24, view, "scroll");
            }
            if (bar) {
                dock(over ? (sel.g == "Attack" ? 204 : skip == 1 && (sel.g == "Abilities" || sel.g == "Spells") ? 314 : 446) : 0, pg.all === true);
            }
            onMove(null);
        }

        private function navPaint(b:Shape, y:Number, lit:Boolean):Function {
            return function (v:Boolean):void {
                b.graphics.clear();
                if (v || lit) {
                    rect(b.graphics, 30, y, 260, 62, HEAD);
                }
            };
        }

        private static function glassIcon(g:Graphics, x:Number, y:Number):void {
            var k:Number = 26 / 24;
            g.beginFill(MUT, 1);
            g.drawCircle(x + 10 * k, y + 10 * k, 7.5 * k);
            g.drawCircle(x + 10 * k, y + 10 * k, 5.5 * k);
            g.endFill();
            stroke(g, x + 15 * k, y + 15 * k, x + 21 * k, y + 21 * k, 1.1, MUT);
        }

        private static function cross(g:Graphics, x:Number, y:Number, c:uint):void {
            stroke(g, x - 7, y - 7, x + 7, y + 7, 1.1, c);
            stroke(g, x - 7, y + 7, x + 7, y - 7, 1.1, c);
        }

        // a line as a filled shape, r to each side of it
        private static function stroke(g:Graphics, x0:Number, y0:Number, x1:Number, y1:Number, r:Number, c:uint):void {
            var l:Number = Math.sqrt((x1 - x0) * (x1 - x0) + (y1 - y0) * (y1 - y0)), nx:Number = (y1 - y0) / l * r, ny:Number = (x0 - x1) / l * r;
            g.beginFill(c, 1);
            g.moveTo(x0 + nx, y0 + ny);
            g.lineTo(x1 + nx, y1 + ny);
            g.lineTo(x1 - nx, y1 - ny);
            g.lineTo(x0 - nx, y0 - ny);
            g.lineTo(x0 + nx, y0 + ny);
            g.endFill();
        }

        private var found:Array = [];

        private function pageTall(pg:Object):Number {
            var h:Number = 0, i:int;
            if (find != "") {
                found = search();
                return found.length ? 46 + Math.ceil(found.length / 2) * 54 : 0;
            }
            if (pg.all) {
                for (i = 0; i < folds.length; i++) {
                    h += foldTall(i) + (i > 0 ? 10 : 0);
                }
                return h;
            }
            for (i = 0; i < pg.rows.length; i++) {
                h += rowTall(pg.rows[i]) + (i > 0 ? 26 : 0);
            }
            return h;
        }

        private static function rowTall(r:Array):Number {
            var h:Number = 0;
            for each (var g:Object in r) {
                h = Math.max(h, tall(g));
            }
            return h;
        }

        private function foldTall(i:int):Number {
            var h:Number = 54;
            if (!shut[i]) {
                for (var j:int = 2; j < folds[i].length; j++) {
                    h += 44 + folds[i][j][1].length * 50;
                }
            }
            return h;
        }

        private function content(pg:Object, view:Number, skip:int):void {
            var y:Number = TOP - scroll, i:int, w:Number;
            var low:Number = TOP - 60, end:Number = TOP + view; // only the lines in view are made
            if (find != "") {
                if (found.length == 0) {
                    mid(body, "Nothing found", "H", 28, MUT, (LX + RX) / 2, y + 120);
                    return;
                }
                title(body, "Found", LX, y, RX);
                y += 46;
                w = (RX - LX - 52) / 2;
                for (i = 0; i < found.length; i++) {
                    var ry:Number = y + int(i / 2) * 54;
                    if (ry > low && ry < end) {
                        row(body, found[i], found[i].page, false, LX + (i % 2) * (w + 52), ry, w);
                    }
                }
                return;
            }
            if (pg.all) {
                for (i = 0; i < folds.length; i++) {
                    fold(i, y, low, end);
                    y += foldTall(i) + 10;
                }
                return;
            }
            for (i = 0; i < pg.rows.length; i++) {
                var r:Array = pg.rows[i], x:Number = LX;
                if (i != skip) {
                    for (var j:int = 0; j < r.length; j++) {
                        var g:Object = r[j], right:Number = j == r.length - 1 ? RX : x + groupWide(g);
                        group(body, g, x, y, right);
                        x = right + (j + 1 < r.length && r[j + 1].k == "on3" ? 14 : 46);
                    }
                }
                y += rowTall(r) + 26;
            }
        }

        // a section of All Keys
        private function fold(i:int, y:Number, low:Number, end:Number):void {
            var f:Array = folds[i], h:Number = foldTall(i), set:int = f[1];
            if (y > end || y + h < low) {
                return;
            }
            var t:Number = Math.max(y, TOP - 6); // no taller than the view: the window's size counts what a mask hides
            frame(body.graphics, LX, t, RX - LX, Math.min(y + h, end + 6) - t, 0x080303, 0x181413);
            var head:Sprite = part(body);
            rect(head.graphics, LX + 1, y + 1, RX - LX - 2, 52, HEAD);
            put_(head, f[0], "H", 26, INK, LX + 19, y + 14);
            var sign:String = shut[i] ? "+" : "-";
            put_(head, sign, "H", 30, INK, RX - 19 - wide(sign, "H", 30), y + 12);
            hit(LX + 1, y + 1, RX - LX - 2, 52, "fold", i, lift(head, 1.3));
            if (shut[i]) {
                return;
            }
            y += 53;
            for (var j:int = 2; j < f.length; j++) {
                if (y > low && y < end) {
                    if (f[j][0] != "") {
                        put_(body, f[j][0], "H", 22, INK, LX + 19, y + 11);
                    }
                    put_(body, "Key", "H", 20, DIM, 1190, y + 12);
                    put_(body, "Second key", "H", 20, DIM, 1404, y + 12);
                }
                y += 44;
                for each (var c:String in f[j][1]) {
                    if (y > low && y < end) {
                        var a:Object = owner(set, c);
                        put_(body, shownName(c), "H", 23, MUT, LX + 19, y + 13.5);
                        fade(body.graphics, LX + 19, y + 49, 1245, 0x4A4442, 0, 0.94);
                        slot(body, a, c, 0, 1190, y + 4, 200);
                        slot(body, a, c, 1, 1404, y + 4, 200);
                    }
                    y += 50;
                }
            }
        }

        // the bar for the key that is being changed: over the page at `at`, or at the bottom
        private function dock(at:Number, short:Boolean):void {
            var a:Object = sel, b:Object = bind, m:String = main(a), q:Boolean = a.s != "" && quick[a.id];
            var left:Number = LX, right:Number = RX, mid0:Number;
            if (at > 0) {
                frame(front.graphics, LX, at, RX - LX, 132, 0x1A1112, 0x6A5F59);
                left += 25;
                right -= 25;
                mid0 = at + 66;
                hit(LX, at, RX - LX, 132, "bar");
            } else {
                rect(front.graphics, LX, 672, RX - LX, 110, PANEL);
                fade(front.graphics, LX, 672, RX - LX, 0x4A4442, 0, 1);
                mid0 = 727;
                hit(LX, 672, RX - LX, 110, "bar");
            }
            put_(front, b != null ? label(b.set, b.c, b.s) : a.n, "H", 28, INK, left, mid0 - 29.5);
            var x:Number = left;
            for each (var t:Array in b != null ? [["Press the new key", EMB]] : note.t) {
                x += put_(front, t[0], "H", 23, t[1], x, mid0 + 6.5) + 6;
            }
            var ex:Array = [];
            if (!short) {
                ex.push(["Second key", m, 1]);
                if (a.s != "") {
                    ex.push([q ? "Normal cast" : "Quick cast", q ? a.u : a.s, 0]);
                }
                for each (var e:Array in a.more) {
                    ex.push([e[0] == "Cast on yourself" ? "On yourself" : e[0], e[1], 0]);
                }
            }
            x = right - (ex.length ? ex.length * 192 - 14 : 0);
            var s:String = note != null && b == null ? "UNDO" : b != null && keys[b.set][b.c][b.s] != 0 ? "REMOVE KEY" : "";
            if (s != "") {
                button(front, s, x - 20 - wide(s, "M", 23) - 44, mid0 - 23, false, b == null ? "undo" : "remove", null);
            }
            for each (e in ex) {
                mid(front, e[0], "H", 21, MUT, x + 89, mid0 - 35.5);
                slot(front, a, e[1], e[2], x, mid0 - 6.5, 178);
                x += 192;
            }
        }

        private function search():Array {
            var q:String = find.toLowerCase(), out:Array = [];
            while (q.length && q.charAt(0) == " ") {
                q = q.substr(1);
            }
            while (q.length && q.charAt(q.length - 1) == " ") {
                q = q.substr(0, q.length - 1);
            }
            for each (var a:Object in all) {
                var ok:Boolean = (a.n + " " + a.g + " " + a.page).toLowerCase().indexOf(q) >= 0;
                var cs:Array = [a.u];
                if (a.s != "") {
                    cs.push(a.s);
                }
                for each (var m:Array in a.more) {
                    cs.push(m[1]);
                }
                for each (var c:String in cs) {
                    ok = ok || c.toLowerCase().indexOf(q) >= 0 || shownName(c).toLowerCase().indexOf(q) >= 0;
                    for (var i:int = 0; i < 2 && !ok; i++) {
                        var k:String = text(keys[a.set][c][i]).toLowerCase();
                        ok = k != "" && (k == q || q.length > 2 && k.indexOf(q) >= 0);
                    }
                }
                if (ok) {
                    out.push(a);
                }
            }
            return out;
        }

        // ---- the mouse ----

        private function hitAt(x:Number, y:Number):Object {
            for (var i:int = hits.length - 1; i >= 0; i--) {
                var h:Object = hits[i];
                if (x >= h.x && x < h.x + h.w && y >= h.y && y < h.y + h.h) {
                    if (h.body && (y < TOP || y >= TOP + seen)) {
                        continue;
                    }
                    return h;
                }
            }
            return null;
        }

        private function onMove(e:Event):void {
            if (drag >= 0) {
                scrollTo(board.mouseY);
                return;
            }
            var h:Object = hitAt(board.mouseX, board.mouseY);
            if (h === hot) {
                return;
            }
            if (hot != null && hot.over != null) {
                hot.over(false);
            }
            hot = h;
            glass.buttonMode = h != null && h.act != "bar" && h.act != "find";
            empty(tip);
            if (h == null) {
                return;
            }
            if (h.over != null) {
                h.over(true);
            }
            if (h.tip != "" && bind == null) {
                var w:Number = wide(h.tip, "H", 22) + 34, x:Number = Math.min(h.x, WIDE - w), y:Number = h.below ? h.y + h.h + 4 : h.y - 54;
                frame(tip.graphics, x, y, w, 44, PANEL, EDGE);
                put_(tip, h.tip, "H", 22, INK, x + 17, y + 11);
            }
        }

        private function onOut(e:Event):void {
            if (hot != null && hot.over != null) {
                hot.over(false);
            }
            hot = null;
            empty(tip);
        }

        private function onWheel(e:MouseEvent):void {
            if (body.mask != null) {
                scroll -= (e.delta > 0 ? 1 : -1) * 108;
                dirty = true;
            }
            e.stopPropagation();
        }

        private function onDown(e:MouseEvent):void {
            var h:Object = hitAt(board.mouseX, board.mouseY);
            if (h != null && h.act == "scroll") {
                drag = 1;
                scrollTo(board.mouseY);
            }
            if (h == null || h.act != "find") {
                focus(bind != null ? glass : null);
            }
        }

        private function scrollTo(y:Number):void {
            var view:Number = seen, th:Number = Math.max(50, view * view / full);
            scroll = (y - TOP - th / 2) / (view - th) * (full - view);
            dirty = true;
        }

        private function onClick(e:MouseEvent):void {
            var n:int = 0;
            if ("buttonIdx" in e) {
                n = int(Object(e).buttonIdx);
            }
            var h:Object = hitAt(board.mouseX, board.mouseY);
            if (bind != null) {
                var own:Boolean = h != null && (h.act == "tile" && waits(h.arg.set, main(h.arg), 0) || h.act == "slot" && waits(h.arg.a.set, h.arg.c, h.arg.s));
                if (n > 0 || own) {
                    if (n < MOUSE.length) {
                        press(MOUSE[n], e.ctrlKey, e.altKey, e.shiftKey);
                    }
                    return;
                }
                if (h != null && h.act == "remove") {
                    clear();
                    dirty = true;
                    return;
                }
                stopBind();
                dirty = true;
            }
            if (n > 0) {
                return;
            }
            if (h == null) {
                sel = note = null;
                dirty = true;
                return;
            }
            dirty = h.act != "bar" && h.act != "scroll" || dirty;
            if ((h.act == "tile" || h.act == "slot") && h.body && (!pages[page].cast || find != "")) {
                scroll += Math.max(0, h.y + h.h + 10 - TOP - 560); // the bar comes in at the bottom: the key stays in view
            }
            switch (h.act) {
                case "tile":
                    sel = h.arg;
                    note = null;
                    startBind(sel.set, main(sel), 0);
                    break;
                case "slot":
                    sel = h.arg.a;
                    note = null;
                    startBind(sel.set, h.arg.c, h.arg.s);
                    break;
                case "quick":
                    flip(h.arg, !quick[h.arg.id]);
                    note = null;
                    break;
                case "all":
                    for each (var a:Object in pairs) {
                        if (a.g == "Abilities" || a.g == "Spells") {
                            flip(a, h.arg);
                        }
                    }
                    sel = note = null;
                    break;
                case "cur":
                    setBox("cur", h.arg);
                    break;
                case "box":
                    setBox(h.arg, !on(h.arg));
                    break;
                case "fold":
                    shut[h.arg] = !shut[h.arg];
                    break;
                case "undo":
                    restore(note.set, note.before);
                    note = null;
                    break;
                case "page":
                    page = h.arg;
                    find = "";
                    input.text = "";
                    sel = note = null;
                    scroll = 0;
                    break;
                case "find":
                    focus(input);
                    break;
                case "nofind":
                    find = "";
                    input.text = "";
                    scroll = 0;
                    focus(input);
                    break;
                case "reset":
                    reset();
                    break;
            }
        }

        // the defaults of the page's set of keys; for playing also the four settings beside them
        private function reset():void {
            var set:int = pages[page].set;
            load(set);
            readQuick();
            if (set == 0) {
                var d:Object = ask("Options.GetGameSettings", true);
                for (var id:String in BOX) {
                    setBox(id, d != null && typeof d[BOX[id]] == "boolean" ? d[BOX[id]] : BOX_DEFAULT[id]);
                }
            }
            sel = note = null;
        }

        // ---- typing in the search field ----

        private function onTyping(e:FocusEvent):void {
            typing = e.type == FocusEvent.FOCUS_IN;
            dirty = true;
        }

        private function onInput(e:Event):void {
            find = input.text;
            sel = note = null;
            scroll = 0;
            dirty = true;
        }

        private function onInputKey(e:KeyboardEvent):void {
            if (e.keyCode == 27) {
                if (input.text != "") {
                    input.text = "";
                    onInput(null);
                    e.stopImmediatePropagation();
                    e.preventDefault();
                }
                focus(null);
            } else if (e.keyCode == 13) {
                focus(null);
                e.stopImmediatePropagation();
            } else {
                e.stopPropagation();
            }
        }

        private function onInputUp(e:KeyboardEvent):void {
            if (e.keyCode != 27) {
                e.stopPropagation();
            }
        }
    }
}

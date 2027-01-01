// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 the OpenDawngateServer contributors.
//
// The Guides screen of the Collection's Shaper details (CollectionGuides puts it there): what the guide mock-up shows,
// in the mock-up's own coordinates (a 1456 x 818 window, the client's 1920 x 1080 at 1 / 1.3187). Two sprites: `right` is
// the details panel under the tab bar (x 708-1438, y 198-774), `left` is everything left of it (x 0-706: the filters over
// the related collections, the picker over the Shaper's picture), which only the editor uses.
//
// View: the lists (Recommended, My guides, Favorites, Public), a guide's page (skill order, spells, Spiritstone loadout,
// playstyle, item sections), pin, vote, favorite, code, edit. Edit: four steps (Items, Skills, Spells & Spiritstones,
// Publish) with undo. A click adds an item to the chosen section, a drag moves it, a right click takes one out.
//
// Every redraw builds the sprites anew, but for the pictures: a Loader is kept per texture and used again, so no
// redraw loads anything twice. Marks the client's fonts don't have (arrows, checks, stars) are drawn as shapes.
//
// The board talks to the server through `call` (ServerChannel.call) and hears it through on(event, data). Text from the
// server goes in TextField.text only.
package opendawngate {
    import flash.display.DisplayObject;
    import flash.display.DisplayObjectContainer;
    import flash.display.Graphics;
    import flash.display.InteractiveObject;
    import flash.display.Loader;
    import flash.display.Shape;
    import flash.display.Sprite;
    import flash.display.Stage;
    import flash.events.Event;
    import flash.events.FocusEvent;
    import flash.events.IOErrorEvent;
    import flash.events.KeyboardEvent;
    import flash.events.MouseEvent;
    import flash.geom.ColorTransform;
    import flash.geom.Matrix;
    import flash.geom.Point;
    import flash.net.URLRequest;
    import flash.system.System;
    import flash.text.TextField;
    import flash.text.TextFieldType;
    import flash.text.TextFormat;
    import flash.utils.Dictionary;
    import flash.utils.getDefinitionByName;
    import flash.utils.getTimer;

    public class GuideBoard {
        public static const PANEL_X:Number = 708; // the panel in the mock-up's units
        public static const PANEL_Y:Number = 198;
        public static const PANEL_W:Number = 730;
        public static const PANEL_H:Number = 576;
        public static const LEFT_W:Number = 706;
        public static const LOADOUTS_Y:Number = 168; // the same on the Loadouts screen, where the board is from there down
        public static const LOADOUTS_H:Number = 608;

        private static const MAGIC:String = "dawngate-collitems\t2";
        private static const ART:String = "UI/Scaleform/Collection/guides/"; // our own textures, in our archive
        private static const ROLE_ICON:Object = {Gladiator: "Role_Carry", Tactician: "Role_Support",
            Hunter: "Role_Jungler", Predator: "Role_Roamer"};
        // the server's limits (server/internal/guides)
        private static const MAX_TITLE:int = 40;
        private static const MAX_DESC:int = 200;
        private static const MAX_SECTIONS:int = 12;
        private static const MAX_SEC_TITLE:int = 24;
        private static const MAX_ITEMS:int = 12;
        private static const MAX_NOTE:int = 80;
        private static const MAX_TIP:int = 120;
        private static const MAX_SPELLS:int = 6;
        private static const MAX_CODE:int = 48;
        private static const MAX_GUIDE_CODE:int = 600;
        private static const MAX_UNDO:int = 50;
        private static const LEVELS:int = 18;
        private static const ULT:Object = {6: true, 11: true, 16: true};

        private static const YEL:uint = 0xE0E3A0;
        private static const RED:uint = 0xC94842;
        private static const HOT:uint = 0xE75A3F;
        private static const TEAL:uint = 0x83F5EA;
        private static const TEXT:uint = 0xD6D6D6;
        private static const LABEL:uint = 0x9F9F9F;
        private static const SUB:uint = 0x8B8B89;
        private static const OFF:uint = 0x858583;
        private static const FAINT:uint = 0x6B6B69;
        private static const GOLD:uint = 0xFFCC00;
        private static const LINE:uint = 0x141413;
        private static const EDGE:uint = 0x2D2D2B;
        private static const FRAME:Object = {basic: 0x085C04, advanced: 0x0A3F9C, legendary: 0x77046B, consumable: 0x575D4F,
            spell: 0x6D5A2E};
        private static const TIER:Object = {basic: 0x33CC00, advanced: 0x0066FF, legendary: 0x9933FF, consumable: 0xCCCCCC};
        private static const KINDS:Array = ["basic", "advanced", "legendary", "consumable"];
        private static const KIND_TEXT:Object = {basic: "Basic", advanced: "Advanced", legendary: "Legendary",
            consumable: "Consumables"};
        private static const TREES:Array = ["Basic_Life", "Basic_Resilience", "Basic_Will", "Basic_Power", "Basic_Time",
            "Basic_Hunger"]; // the live shop's order
        private static const ROLES:Array = ["Hunter", "Gladiator", "Tactician", "Predator"];
        private static const LISTS:Array = [["rec", "Recommended"], ["mine", "My guides"], ["fav", "Favorites"],
            ["public", "Public"]];
        private static const STEPS:Array = ["Items", "Skills", "Spells & Spiritstones", "Publish"];
        private static const VIS:Array = [["private", "Only me"], ["friends", "Friends"], ["public", "Public"]];
        private static const PRIO:Array = ["QWE", "QEW", "WQE", "WEQ", "EQW", "EWQ"];
        private static const KEYS:Array = ["Q", "W", "E", "R"];
        private static const START:Array = ["Starting items", "Early", "Core", "Situational", "Late game"];
        private static const PAGES:Array = [["16 Armor / 16 Power", "szBiZieWF7Vw7OY9vM0iWQBN7mrH39DuqqIt"],
            ["Standard Duelist", "8Y3Zq4zn27J1uDfQsdvOMNy"], ["Hoplite Duelist", "QZo0biIZmqrgfaAj"],
            ["Experimental Haste", "3AJkKVoLIBmt1rSNLiGRSQBZVdkU7Rp6r7"],
            ["Full Armor Hoplite", "3hxPzgil9eFHmCQ38bYAfJEdF9JruAN72asqsc"],
            ["Split Damage Warden", "ezoE8xRohaQ5vwxtXPOHBTCudUbw"]];
        private static const MONTHS:Array = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];
        // The live shop's order (Decade, checked in the v0.23 client 2026-12-21): the game's own item data order,
        // AssetData ActiveItems_SM_Map_V5.ItemSet.bin, NOT by price. Items not listed (new ones) follow, cheapest first.
        private static const ORDER:String = "basic_life,basic_resilience,basic_will,basic_power,basic_time,basic_hunger,advanced_vigor,advanced_purity,advanced_pride,advanced_growth,advanced_form,advanced_integrity,advanced_discipline,advanced_conviction,advanced_resolve,advanced_freedom,advanced_might,advanced_command,advanced_aggression,advanced_control,advanced_force,advanced_motion,advanced_balance,advanced_abolition,advanced_inspiration,advanced_clarity,advanced_energy,advanced_desire,advanced_consumption,legendary_prosperity,legendary_defiance,legendary_rampancy,legendary_harmony,legendary_devotion,legendary_pestilence,legendary_glory,legendary_vengeance,legendary_rebirth,legendary_creation,legendary_vibrance,legendary_preservation,legendary_order,legendary_equilibrium,legendary_subjugation,legendary_faith,legendary_retribution,legendary_betrayal,legendary_oppression,legendary_strife,legendary_adamance,legendary_valor,legendary_supremacy,legendary_wisdom,legendary_justice,legendary_judgement,legendary_rage,legendary_destruction,legendary_inevitability,legendary_pursuit,legendary_hostility,legendary_pain,legendary_dominance,legendary_divinity,legendary_fluidity,legendary_influence,legendary_impulse,legendary_stability,legendary_momentum,legendary_conquest,legendary_ruin,legendary_finesse,legendary_decay,legendary_corruption,legendary_furor,legendary_grace,legendary_zeal,legendary_fate,legendary_insight,legendary_duress,legendary_potency,legendary_chaos,legendary_resonance,legendary_empathy,legendary_hope,legendary_passion,legendary_ambition,legendary_voracity,legendary_assimilation,consumable_potion_healingpotion,consumable_flask_vim,consumable_flask_vision,consumable_flask_power";
        // The client's own button art as rows of colour (top, middle from/to, bottom) and edge columns (left, right).
        private static const SKINS:Object = {
            btn: [[0x0F1513, 0x0F1513, 0x111514, 0x111312], 0x101211, 0x120E0F, [0x0E1211, 0x1A201E, 0x1C2522, 0x0B1411],
                [0x101916, 0x050B09, 0x0D0F0E, 0x0C0C0C], [0x080E0C, 0x0E1211, 0x0B0F0E, 0x181A19]],
            red: [[0x141414, 0x4A4A4A, 0x3D3D3D, 0x393939], 0x393939, 0x2B2B29, [0x2A2A28, 0x2A2A28, 0x2B2B29, 0x2C2C2A],
                [0x272725, 0x363634, 0x323230, 0x31312F], [0x31312F, 0x31312F, 0x31312F, 0x3B3B39]],
            cat: [[0x41423C, 0x4D4845, 0x43443E, 0x161712], 0x151513, 0x1B1C17, [0x1C1D15, 0x111308, 0x3A3B33, 0x23241F],
                [0x363531, 0x14130F, 0x121411, 0x141D1A], [0x171812, 0x12130D, 0x25261E, 0x2A2B23]],
            row: [[0x131416, 0x292F2F, 0x0D1613], 0x141414, 0x141615, [0x1C2220, 0x0B110F, 0x0A1310],
                [0x0A1010, 0x040A0A, 0x080E0E], [0x0A0E0F, 0x0A1010, 0x181E1E]],
            find: [[0x272622, 0x0D0F0C, 0x040603, 0x0F1110, 0x0F0D0E], 0x131313, 0x131313,
                [0x101010, 0x0E0E0E, 0x080A07, 0x0A0A08, 0x24201F], [0x2B2B2B, 0x1F1F1F, 0x070707, 0x000000],
                [0x080808, 0x020202, 0x070707, 0x131313]]};

        public var left:Sprite = new Sprite();
        public var right:Sprite = new Sprite();
        public var onMode:Function = null;     // told true when the editor opens, false when it closes
        public var loadouts:Boolean = false;   // on the Loadouts screen: a wider page, a title, a ground of its own (see lay)

        // Where the page's parts are. The Collection's: the list at 714, 190 wide, the guide at 914, 518 wide.
        private var listX:Number = 714;
        private var listW:Number = 190;
        private var pageX:Number = 914;
        private var pageW:Number = 518;
        private var panelX:Number = PANEL_X;   // the board's ground
        private var panelW:Number = PANEL_W;

        private var call:Function;             // (method:String, args:Object):Boolean
        private var stage:Stage = null;

        private var items:Array = [];
        private var spells:Array = [];
        private var filters:Array = [];        // [tag, title]
        private var byName:Object = {};

        private var shaperName:String = "";
        private var shaper:String = "";        // the PlayerClass short name, the server's
        private var skillIcons:Object = {};    // P, Q, W, E, R -> texture path

        private var list:String = "rec";
        private var rows:Array = [];
        private var sort:int = 0;              // 0 top voted, 1 newest, 2 name
        private var view:String = "";          // the shown guide's id
        private var cache:Object = {};         // id -> the guide (guides.guide)
        private var pinned:String = "";
        private var paste:String = "";
        private var sureDelete:Boolean = false;

        private var edit:Object = null;        // the guide in the editor, null in the view
        private var step:int = 0;
        private var cur:int = 0;               // the chosen section
        private var sel:Array = null;          // [section, item] with its note open
        private var undo:Array = [];
        private var redo:Array = [];
        private var code:String = "";          // the edited guide's code
        private var query:String = "";
        private var kinds:Object = {basic: true, advanced: true, legendary: true, consumable: false};
        private var tree:String = "";
        private var tag:String = "";
        private var byTitle:Boolean = false;
        private var saving:Boolean = false;
        private var toSearch:Boolean = false;

        private var pool:Object = {};          // texture path -> Loaders not in use
        private var at:Object = {};            // scroll area -> its position
        private var picker:Sprite = null;      // the catalog's sprite (redrawn alone while typing)
        private var hover:Sprite = null;
        private var rowsBox:Sprite = null;     // the editor's section rows
        private var marks:Array = [];          // section rows: {y, h, paint}
        private var spots:Array = [];          // items in the rows: {s, k, x, y}
        private var toast:Sprite = null;
        private var toastEnd:int = 0;
        private var ghost:Sprite = null;
        private var held:Object = null;        // the pressed tile: {x, y, it, from, tap, menu}

        // Where a click goes is worked out here from the places of what is drawn (pick), not by the client: it passes no
        // clicks to what is under a mask, so nothing in a scroll area ever got one. Only the board's two sides listen.
        private static var acts:Dictionary = new Dictionary(true);    // sprite -> {x, y, w, h, click, over, out, down, menu}
        private static var scrolls:Dictionary = new Dictionary(true); // scroll area -> {w, h, go}
        private var pressed:Object = null;     // the sprite or field the button went down on
        private var over:Object = null;        // the one under the pointer
        private var pull:Function = null;      // a scroll bar held: called each frame
        private var heard:Stage = null;        // the stage we listen to for a button let go beside the board

        public function GuideBoard(call:Function) {
            this.call = call;
            for each (var side:Sprite in [left, right]) {
                side.addEventListener(MouseEvent.MOUSE_DOWN, onDown);
                side.addEventListener(MouseEvent.MOUSE_UP, onRelease);
                side.addEventListener(MouseEvent.MOUSE_WHEEL, onWheel);
                side.addEventListener("rightMouseDown", onRight);
            }
        }

        // the topmost sprite with a deed, or text field to type in, at a point of c
        private static function pick(c:DisplayObjectContainer, x:Number, y:Number):Object {
            for (var i:int = c.numChildren - 1; i >= 0; i--) {
                var o:DisplayObject = c.getChildAt(i);
                if (!o.visible) {
                    continue;
                }
                var px:Number = x - o.x;
                var py:Number = y - o.y;
                var a:Object = acts[o];
                if (a != null) {
                    if (px >= a.x && px < a.x + a.w && py >= a.y && py < a.y + a.h) {
                        return o;
                    }
                    continue;
                }
                var t:TextField = o as TextField;
                if (t != null) {
                    if (t.type == TextFieldType.INPUT && px >= 0 && px < t.width && py >= 0 && py < t.height) {
                        return t;
                    }
                    continue;
                }
                var box:Object = scrolls[o];
                if (box != null && !(px >= 0 && px < box.w && py >= 0 && py < box.h)) {
                    continue;
                }
                var r:Object = o is Sprite ? pick(o as Sprite, px, py) : null;
                if (r != null) {
                    return r;
                }
            }
            return null;
        }

        private function under():Object {
            var x:Number = right.mouseX;
            var y:Number = right.mouseY;
            return covers(x, y) ? pick(x < panelX ? left : right, x, y) : null;
        }

        private function onDown(e:MouseEvent):void {
            if (button(e) == 1) {
                onRight(e);
                return;
            }
            if (button(e) != 0) {
                return;
            }
            pressed = under();
            var a:Object = pressed != null ? acts[pressed] : null;
            if (a != null && a.down != null) {
                a.down();
            }
        }

        private function onRight(e:Event):void {
            var o:Object = under();
            if (o != null && acts[o] != null && acts[o].menu != null) {
                acts[o].menu();
            }
        }

        private function onRelease(e:MouseEvent):void {
            var o:Object = pressed;
            pressed = null;
            pull = null;
            if (held != null) {
                onUp();
                return;
            }
            if (o == null || button(e) != 0 || o !== under()) {
                return;
            }
            if (acts[o] == null) { // a text field the client didn't give the cursor
                if (stage != null && stage.focus !== o) {
                    stage.focus = o as TextField;
                    o.setSelection(o.length, o.length);
                }
            } else if (acts[o].click != null) {
                acts[o].click();
            }
        }

        private function onWheel(e:MouseEvent):void {
            for (var o:Object in scrolls) {
                var c:Sprite = o as Sprite;
                if (c.stage != null && scrolls[o].go != null && c.mouseX >= 0 && c.mouseX < scrolls[o].w &&
                    c.mouseY >= 0 && c.mouseY < scrolls[o].h) {
                    scrolls[o].go(at[c.name] - (e.delta > 0 ? 46 : -46));
                    e.stopPropagation();
                    return;
                }
            }
        }

        private static function deeds(b:Sprite, w:Number, h:Number, x:Number = 0, y:Number = 0):Object {
            if (acts[b] == null) {
                acts[b] = {};
            }
            acts[b].x = x;
            acts[b].y = y;
            acts[b].w = w;
            acts[b].h = h;
            return acts[b];
        }

        // the size of a clickable sprite known only after its text
        private static function sized(b:Sprite, w:Number, h:Number):void {
            if (acts[b] != null) {
                deeds(b, w, h);
            }
        }

        // ---- what CollectionGuides hands over ----

        // dgitems.json, the file CollectionItems reads
        public function parse(text:String):void {
            var lines:Array = Str.lines(text);
            if (lines.length < 2 || lines[0] != MAGIC) {
                return;
            }
            var it:Object = null;
            for each (var line:String in lines) {
                var f:Array = line.split("\t");
                if (f[0] == "filter" && f.length == 4) {
                    filters.push([f[2], f[3]]);
                } else if (f[0] == "item" && f.length == 7) {
                    it = {name: f[1], title: f[2], kind: f[3], cost: int(f[4]), group: f[5], icon: f[6], stats: [],
                        into: [], from: [], tags: []};
                    byName[it.name] = it;
                    if (it.kind == "spell") {
                        byName[it.title] = it; // guides may name a spell by its title
                    }
                    (it.kind == "spell" ? spells : items).push(it);
                } else if (it != null && f[0] == "stat") {
                    var s:String = "";
                    for (var i:int = 2; i < f.length; i += 2) {
                        s += f[i];
                    }
                    it.stats.push(Str.words(s).join(" "));
                } else if (it != null && (f[0] == "into" || f[0] == "from") && f.length > 1) {
                    it[f[0]].push(f[1]);
                } else if (it != null && f[0] == "tags" && f.length > 1) {
                    it.tags = String(f[1]).split(" ");
                }
            }
            var pos:Object = {};
            var ord:Array = ORDER.split(",");
            for (i = 0; i < ord.length; i++) {
                pos[ord[i]] = i + 1;
            }
            for each (it in items) {
                it.rank = KINDS.indexOf(it.kind) * 1000000 + (int(pos[String(it.name).toLowerCase()]) || 100000 + it.cost);
                it.roots = {};
                roots(it, it.roots, 0);
            }
            items.sortOn("rank", Array.NUMERIC);
        }

        private function roots(it:Object, out:Object, depth:int):void {
            if (it.from.length == 0) {
                out[it.name] = true;
            }
            for each (var n:String in it.from) {
                if (byName[n] != null && depth < 6) {
                    roots(byName[n], out, depth + 1);
                }
            }
        }

        // The Shaper the details show. icons: P, Q, W, E, R -> texture.
        public function setShaper(name:String, id:String, icons:Object):void {
            var other:Boolean = id != shaper;
            shaperName = name;
            shaper = id;
            skillIcons = icons;
            if (other) {
                if (edit != null) {
                    close();
                }
                rows = [];
                cache = {};
                view = "";
                pinned = "";
                list = loadouts ? "rec" : list; // the Shaper list there is for looking around: each starts at the same place
            }
            ask();
        }

        // The channel (re)opened, or the screen shows: ask for what it needs.
        public function ask():void {
            if (shaper == "") {
                return;
            }
            call("guides.list", {shaper: shaper, role: "", list: list});
            call("guides.pinned", {shaper: shaper});
        }

        public function on(event:String, d:Object):void {
            if (d == null) {
                return;
            }
            if (event == "guides.list") {
                if (!(d.guides is Array) || String(d.shaper) != shaper || String(d.list) != list) {
                    return;
                }
                rows = (d.guides as Array).slice(0, 50);
                pickView();
            } else if (event == "guides.guide" && d.guide != null) {
                cache[String(d.guide.id)] = d.guide;
            } else if (event == "guides.draft" && d.guide != null) {
                open(d.guide, false);
                say("Guide code imported");
                return;
            } else if (event == "guides.saved") {
                saving = false;
                view = String(d.id);
                delete cache[view];
                list = "mine";
                if (edit != null) {
                    say(edit.vis == "public" ? "Published" : "Saved");
                    close();
                }
                call("guides.get", {id: view});
                ask();
            } else if (event == "guides.votes") {
                for each (var r:Object in rows) {
                    if (r.id == d.id) {
                        r.votes = int(d.votes);
                        r.myVote = int(d.mine);
                    }
                }
            } else if (event == "guides.pinned" && String(d.shaper) == shaper) {
                pinned = d.guide != null ? String(d.guide.id) : "";
            } else if (event == "guides.code") {
                if (edit != null && !d.id) {
                    code = String(d.code).substr(0, MAX_GUIDE_CODE);
                } else {
                    copy(String(d.code), "Guide code copied");
                }
            } else if (event == "guides.error") {
                saving = false;
                if (String(d.call) == "guides.code" && edit != null) {
                    code = "";
                } else {
                    say(cut(String(d.reason), 90));
                }
            } else {
                return;
            }
            if (edit == null) {
                draw();
            } else if (event == "guides.code" && step == 3) {
                draw();
            }
        }

        private function listed():Array {
            var a:Array = rows.slice();
            if (sort == 0 && list == "rec") {
                return a; // the server's order: the project's own guides first, then by votes
            }
            if (sort == 0) {
                a.sort(function (x:Object, y:Object):int { return int(y.votes) - int(x.votes) || int(y.updated) - int(x.updated); });
            } else if (sort == 1) {
                a.sort(function (x:Object, y:Object):int { return int(y.updated) - int(x.updated); });
            } else {
                a.sort(function (x:Object, y:Object):int { return String(x.title).toLowerCase() < String(y.title).toLowerCase() ? -1 : 1; });
            }
            return a;
        }

        private function pickView():void {
            var a:Array = listed();
            for each (var r:Object in a) {
                if (r.id == view) {
                    show(view);
                    return;
                }
            }
            show(a.length > 0 ? String(a[0].id) : "");
        }

        private function show(id:String):void {
            view = id;
            sureDelete = false;
            if (id != "" && cache[id] == null) {
                call("guides.get", {id: id});
            }
        }

        // the shown guide with its list row's numbers, null while it loads
        private function shown():Object {
            var g:Object = cache[view];
            if (g == null) {
                return null;
            }
            for each (var r:Object in rows) {
                if (r.id == view) {
                    for each (var k:String in ["votes", "mine", "myVote", "fav", "badge", "updated", "author"]) {
                        g[k] = r[k];
                    }
                }
            }
            return g;
        }

        // ---- the editor's state ----

        private function blank():Object {
            var secs:Array = [];
            for each (var t:String in START) {
                secs.push({t: t, tip: "", items: []});
            }
            return {title: cut("My " + shaperName + " guide", MAX_TITLE), role: ROLES[0], desc: "", vis: "private", sec: secs,
                skill: ["Q", "W", "E"], levels: "", abilityTips: {}, spells: [], loadout: ""};
        }

        // opens g in the editor: itself (your own), or a copy of it
        private function open(g:Object, copied:Boolean):void {
            var e:Object = {title: cut(String(g.title) + (copied ? " (copy)" : ""), MAX_TITLE),
                role: ROLES.indexOf(g.role) >= 0 ? g.role : ROLES[0], desc: String(g.desc || ""),
                vis: copied || !g.vis ? "private" : g.vis, sec: [], levels: g.levels ? String(g.levels) : "",
                skill: g.skill is Array && g.skill.length == 3 ? g.skill.slice() : ["Q", "W", "E"], abilityTips: {},
                spells: g.spells is Array ? g.spells.slice() : [], loadout: String(g.loadout || "")};
            if (!copied && g.id) {
                e.id = g.id;
            }
            for each (var s:Object in g.sec) {
                var its:Array = [];
                for each (var it:Object in s.items) {
                    its.push({id: String(it.id), note: String(it.note || "")});
                }
                e.sec.push({t: String(s.t), tip: String(s.tip || ""), items: its});
            }
            for (var k:String in g.abilityTips) {
                e.abilityTips[k] = String(g.abilityTips[k]);
            }
            edit = e;
            undo = [];
            redo = [];
            step = 0;
            cur = 0;
            sel = null;
            code = "";
            saving = false;
            at = {};
            if (onMode != null) {
                onMode(true);
            }
            draw();
        }

        private function close():void {
            edit = null;
            sel = null;
            at = {};
            if (onMode != null) {
                onMode(false);
            }
            draw();
        }

        // the panel goes (another tab, another screen): the pointer's work ends, the editor's stays for the way back
        public function rest():void {
            letGo();
            if (toast != null && toast.parent != null) {
                toast.parent.removeChild(toast);
            }
            toast = null;
        }

        // the screen is away for a while: every picture goes, the next draw loads them anew (the rest stays)
        public function fresh():void {
            clear(left);
            clear(right);
            for each (var free:Array in pool) {
                for each (var ld:Loader in free) {
                    try {
                        ld.unload();
                    } catch (err:Error) {
                    }
                }
            }
            pool = {};
            hover = null;
            picker = null;
            rowsBox = null;
        }

        public function get editing():Boolean {
            return edit != null;
        }

        private static function clone(o:Object):Object {
            if (o is Array) {
                var a:Array = [];
                for each (var v:Object in o) {
                    a.push(clone(v));
                }
                return a;
            }
            if (o == null || o is String || o is Number || o is Boolean) {
                return o;
            }
            var c:Object = {};
            for (var k:String in o) {
                c[k] = clone(o[k]);
            }
            return c;
        }

        private function snap():void {
            undo.push(clone(edit));
            if (undo.length > MAX_UNDO) {
                undo.shift();
            }
            redo = [];
        }

        private function back(from:Array, to:Array):void {
            if (from.length == 0) {
                return;
            }
            to.push(clone(edit));
            edit = from.pop();
            sel = null;
            cur = Math.max(0, Math.min(cur, edit.sec.length - 1));
            draw();
        }

        // the guide as guides.save takes it: sections without items stay out
        private function sent():Object {
            var g:Object = {shaper: shaper, role: edit.role, title: trim(edit.title), desc: trim(edit.desc), vis: edit.vis, sec: [],
                skill: edit.skill, spells: edit.spells, loadout: trim(edit.loadout)};
            for each (var s:Object in edit.sec) {
                if (s.items.length > 0) {
                    var its:Array = [];
                    for each (var it:Object in s.items) {
                        var o:Object = {id: it.id};
                        if (trim(it.note) != "") {
                            o.note = trim(it.note);
                        }
                        its.push(o);
                    }
                    var c:Object = {t: trim(s.t) || "Items", items: its};
                    if (trim(s.tip) != "") {
                        c.tip = trim(s.tip);
                    }
                    g.sec.push(c);
                }
            }
            if (edit.levels.length == LEVELS) {
                g.levels = edit.levels;
            }
            for (var k:String in edit.abilityTips) {
                if (trim(edit.abilityTips[k]) != "") {
                    if (g.abilityTips == null) {
                        g.abilityTips = {};
                    }
                    g.abilityTips[k] = trim(edit.abilityTips[k]);
                }
            }
            if (edit.id) {
                g.id = edit.id;
            }
            return g;
        }

        private function save():void {
            if (saving) {
                return;
            }
            if (trim(edit.title) == "") {
                say("Name the guide first");
            } else if (!call("guides.save", {guide: sent()})) {
                say("Not connected to the server");
            } else {
                saving = true;
            }
        }

        private function goTo(n:int):void {
            step = Math.max(0, Math.min(3, n));
            sel = null;
            if (step == 3) {
                code = "";
                if (count() > 0) {
                    call("guides.code", {guide: sent()});
                }
            }
            draw();
        }

        private function count():int {
            var n:int = 0;
            for each (var s:Object in edit.sec) {
                n += s.items.length;
            }
            return n;
        }

        private function vimOf(its:Array):int {
            var n:int = 0;
            for each (var it:Object in its) {
                n += byName[it.id] != null ? int(byName[it.id].cost) : 0;
            }
            return n;
        }

        private function add(name:String, si:int, k:int = -1):void {
            var s:Object = edit.sec[si];
            if (s == null) {
                return;
            }
            if (s.items.length >= MAX_ITEMS) {
                say(MAX_ITEMS + " items per section at most");
                return;
            }
            snap();
            s.items.splice(k < 0 ? s.items.length : k, 0, {id: name, note: ""});
            cur = si;
            draw();
        }

        // the HUD's rule for a guide without levels (guides.LevelsFrom): 1-3 one of each, R at 6, 11, 16, else priority
        private static function levelsFrom(skill:Array):String {
            var order:Array = skill != null && skill.length == 3 ? skill : ["Q", "W", "E"];
            var n:Object = {Q: 0, W: 0, E: 0};
            var out:String = "";
            for (var lv:int = 1; lv <= LEVELS; lv++) {
                if (ULT[lv]) {
                    out += "R";
                    continue;
                }
                for each (var k:String in order) {
                    if (lv <= 3 ? k == order[lv - 1] : n[k] < 5) {
                        n[k]++;
                        out += k;
                        break;
                    }
                }
            }
            return out;
        }

        // the skill k at level i (0-17); a sixth rank gives its last level the skill that was here
        private function setLevel(i:int, k:String):void {
            var a:Array = (edit.levels.length == LEVELS ? edit.levels : levelsFrom(edit.skill)).split("");
            var old:String = a[i];
            if (old == k) {
                return;
            }
            snap();
            a[i] = k;
            var n:int = 0;
            for each (var c:String in a) {
                n += c == k ? 1 : 0;
            }
            for (var j:int = LEVELS - 1; j >= 0 && n > 5; j--) {
                if (j != i && a[j] == k) {
                    a[j] = old;
                    n--;
                }
            }
            edit.levels = a.join("");
            draw();
        }

        // ---- drawing ----

        public function draw():void {
            stage = right.stage != null ? right.stage : stage;
            if (heard !== stage && stage != null) {
                stage.addEventListener(MouseEvent.MOUSE_UP, onRelease, false, 0, true);
                heard = stage;
            }
            letGo();
            clear(left);
            clear(right);
            hover = null;
            picker = null;
            rowsBox = null;
            if (loadouts) {
                lay();
            } else {
                box(right.graphics, PANEL_X, PANEL_Y, PANEL_W, PANEL_H, 0x060606);
            }
            if (edit == null) {
                drawView();
            } else {
                drawFilters();
                drawPick();
                drawEdit();
            }
            if (toast != null) {
                right.addChild(toast);
            }
        }

        // The Loadouts screen's places (its mock-up, 2026-12-31): the guide page right of the Shaper list, the editor over
        // the whole screen. LoadoutGuides puts the board there.
        private function lay():void {
            listX = 522;
            listW = 246;
            pageX = 784;
            pageW = 650;
            panelX = edit == null ? 513 : PANEL_X;
            panelW = edit == null ? 932 : 737;
            if (edit == null) {
                box(right.graphics, panelX, LOADOUTS_Y, panelW, LOADOUTS_H, 0x060606);
                txt(right, shaperName + " guides", 524, 186, 20, 0xF0F0F0, "left", 700);
                return;
            }
            box(left.graphics, 20, LOADOUTS_Y, panelX - 20, LOADOUTS_H, 0x080808);
            box(right.graphics, panelX, LOADOUTS_Y, panelW, LOADOUTS_H, 0x060606);
            var what:TextField = txt(right, edit.id ? "Editing a guide for " : "New guide for ", 714, 183.5, 15, LABEL);
            txt(right, shaperName, 714 + what.textWidth, 183.5, 15, YEL, "left", 400);
        }

        private function drawView():void {
            var x:Number = listX + 2;
            for each (var l:Array in LISTS) {
                x += tabText(right, x, l[1], list == l[0], lister(l[0])) + (loadouts ? 17.5 : 16);
            }
            sorter(right, 1280, 204, 150, 22, ["Top voted", "Newest", "Name"], sort, function (i:int):void { sort = i; draw(); });
            var all:Array = listed();
            var gl:Sprite = scroller(right, "list", listX, 234, listW, 462);
            var y:Number = loadouts ? 0 : 4;
            for each (var r:Object in all) {
                listRow(gl, r, y);
                y += 53;
            }
            if (all.length == 0) {
                txt(gl, list == "mine" ? "No guides yet" : "Nothing here yet", 4, 16, 13, FAINT);
            }
            scrollEnd(gl, y);
            box(right.graphics, listX, 702, listW, 1, 0x1D1D1C);
            field(right, listX, 710, listW, 24, 13, paste, "Paste a guide code (DGB1...)", MAX_GUIDE_CODE, function (s:String):void { paste = s; });
            btn(right, "Import", listX, 741, (listW - 6) / 2, false, function ():void {
                if (trim(paste).indexOf("DGB1-") != 0) {
                    say("Paste a DGB1 guide code first");
                } else if (call("guides.import", {code: trim(paste), draft: true})) {
                    paste = "";
                } else {
                    say("Not connected to the server");
                }
            });
            btn(right, "+ New guide", listX + listW / 2 + 3, 741, (listW - 6) / 2, true, function ():void { open(blank(), false); });
            var g:Object = shown();
            if (g != null) {
                drawGuide(g);
            } else if (all.length == 0 && list == "rec") {
                txt(right, "No recommended guide for " + shaperName + " yet.", pageX, 250, 15, LABEL);
                txt(right, "Look under Public, or write one with + New guide.", pageX, 274, 13, FAINT);
            }
        }

        private function lister(id:String):Function {
            return function ():void {
                list = id;
                rows = [];
                at = {};
                pickView();
                ask();
                draw();
            };
        }

        private function listRow(into:Sprite, r:Object, y:Number):void {
            var on:Boolean = r.id == view;
            var b:Sprite = hit(into, loadouts ? 0 : 2, y, listW - 6, 50, function ():void { show(String(r.id)); draw(); });
            skin(b.graphics, "btn", listW - 6, 50);
            if (on) {
                shine(b, 1.25);
            }
            roleIcon(b, r, 6, 10, 26);
            txt(b, String(r.title), 38, loadouts ? 16 : 18, 14.5, on ? YEL : 0xF0F0F0, "left",
                listW - (loadouts && r.id == pinned ? 106 : 48));
            var what:String = r.mine ? visText(r.vis) : int(r.votes) + (int(r.votes) == 1 ? " vote" : " votes");
            txt(b, String(r.author || "") + (what != "" ? " \u00B7 " + what : ""), 38, loadouts ? 36 : 35, 12, SUB, "left", listW - 48);
            if (r.id == pinned) {
                var t:TextField = txt(b, "in shop", listW - 10, loadouts ? 16 : 9, 11, TEAL, "right");
                disc(b.graphics, listW - 10 - t.textWidth - 7, loadouts ? 16 : 9, 2.5, TEAL);
            }
        }

        private static function visText(v:Object):String {
            for each (var p:Array in VIS) {
                if (p[0] == v) {
                    return p[1];
                }
            }
            return VIS[0][1];
        }

        // the guide's role, never an item
        private function roleIcon(into:Sprite, g:Object, x:Number, y:Number, s:Number):void {
            if (ROLE_ICON[g.role] != null) {
                icon(into, "UI/Icons/RolesIcons/textures/" + ROLE_ICON[g.role] + ".dds", x, y, s, s);
            }
        }

        private function drawGuide(g:Object):void {
            var i:int;
            var x:Number;
            var gr:Graphics = right.graphics;
            var top:Number = loadouts ? 234 : 241; // level with the first card of the list
            roleIcon(right, g, pageX, top, 30);
            txt(right, String(g.title), pageX + 40, loadouts ? 244 : 249.5, 19, YEL, "left", pageW - (loadouts ? 150 : 118));
            x = pageX + 40;
            var date:Date = new Date(Number(g.updated) * 1000);
            var parts:Array = [["by ", SUB], [String(g.author || ""), TEXT]];
            if (g.badge) {
                parts.push([" \u00B7 ", SUB], [String(g.badge), TEAL]);
            }
            parts.push([(g.role ? " \u00B7 " + g.role : "") + " \u00B7 " + shaperName +
                (Number(g.updated) > 0 ? " \u00B7 updated " + MONTHS[date.month] + " " + date.fullYear : ""), SUB]);
            for each (var p:Array in parts) {
                x += txt(right, p[0], x, loadouts ? 264.5 : 266, 12.5, p[1]).textWidth;
            }
            var fw:Number = loadouts ? 42 : 28;
            x = pageX + pageW - fw;
            var fav:Sprite = btn(right, "", x, top, fw, false, function ():void {
                var was:Boolean = g.fav;
                if (call("guides.fav", {id: g.id, on: !was, shaper: shaper})) {
                    g.fav = !was;
                    for each (var r:Object in rows) {
                        if (r.id == g.id) {
                            r.fav = !was;
                        }
                    }
                    draw();
                }
            });
            star(fav.graphics, fw / 2, 16, 6.5, g.fav);
            if (!g.mine) {
                var votes:String = String(int(g.votes));
                var w:Number = loadouts ? Math.max(50, 34 + 6.5 * votes.length) : Math.max(28, 14 + 6.5 * votes.length);
                var up:Sprite = btn(right, "", x - 4 - w, top, w, false, function ():void {
                    call("guides.vote", {id: g.id, dir: g.myVote == 1 ? 0 : 1});
                });
                var vc:uint = g.myVote == 1 ? HOT : 0xE6E6E6;
                if (loadouts) { // the arrow and the number together in the middle
                    var vt:TextField = txt(up, votes, 0, 16, 12.5, vc);
                    var vx:Number = (w - 14 - vt.textWidth) / 2;
                    vt.x += vx + 14;
                    tri(up.graphics, vx + 4, 16, 4, 0, vc);
                } else {
                    tri(up.graphics, 5, 16.5, 2, 0, vc);
                    txt(up, votes, 8.5, 16, 12.5, vc);
                }
            }
            box(gr, pageX, 278, pageW, 1, 0x1D1D1C);

            // skill order
            var y:Number = 278.8;
            var skill:Array = g.skill is Array && g.skill.length == 3 ? g.skill : null;
            if (skill != null) {
                txt(right, "Skill order", pageX, 300, 13, LABEL);
                txt(right, "Max", pageX + 94, 300, 13, LABEL);
                x = pageX + 122;
                for (i = 0; i < 3; i++) {
                    if (i > 0) {
                        chevron(gr, x + 2, 300, 2.5, 0x6F6C66);
                        x += 9;
                    }
                    skillIcon(right, skill[i], x, 289, 22, 0x6D5A2E);
                    x += 26 + txt(right, skill[i], x + 26, 300, 13, YEL).textWidth + 6;
                }
                txt(right, "R at 6, 11, 16", pageX + pageW, 300, 12.5, SUB, "right");
                box(gr, pageX, 322, pageW, 1, LINE);
                var lv:String = String(g.levels || "").length == LEVELS ? g.levels : levelsFrom(skill);
                var lead:Number = loadouts ? 4 : 0; // wider apart there, each in the middle of its eighteenth
                var every:Number = loadouts ? 36.22 : 28.95;
                for (i = 0; i < LEVELS; i++) {
                    var c:String = lv.charAt(i);
                    var u:Boolean = c == "R";
                    x = pageX + lead + i * every;
                    txt(right, String(i + 1), x + 13, 334, 10, u ? GOLD : 0x8A8478, "center", 28);
                    skillIcon(right, c, x + 1, 341, 24, u ? 0xD4A94A : 0x3A342B);
                    txt(right, c, x + 13, 372, 10.5, u ? GOLD : 0xCFCFCF, "center", 28);
                }
                box(gr, pageX, 388, pageW, 1, LINE);
                y = 388.8;
            }
            if (g.spells is Array && g.spells.length > 0) {
                txt(right, "Spells", pageX, y + 19.5, 13, LABEL);
                for (i = 0; i < g.spells.length; i++) {
                    spellIcon(right, g.spells[i], pageX + 94 + i * 36, y + 5.5, 28);
                }
                y += 40;
                box(gr, pageX, y - 1, pageW, 1, LINE);
            }
            if (g.loadout) {
                txt(right, "Spiritstone", pageX, y + 11, 13, LABEL);
                txt(right, "loadout", pageX, y + 27, 13, LABEL);
                codeBox(right, pageX + 94, y + 9, pageW - 156, String(g.loadout));
                btn(right, "Copy", pageX + pageW - 54, y + 3.5, 54, false, function ():void { copy(String(g.loadout), "Loadout code copied"); });
                y += 40;
                box(gr, pageX, y - 1, pageW, 1, LINE);
            }
            if (g.desc) {
                txt(right, "Playstyle", pageX, y + 19.5, 13, LABEL);
                var d:TextField = para(right, String(g.desc), pageX + 94, y + 8, pageW - 94, 13.5, TEXT);
                var h:Number = Math.max(40, d.textHeight + 20);
                d.y = y + (h - d.textHeight) / 2 - 2;
                y += h;
                box(gr, pageX, y - 1, pageW, 1, LINE);
            }
            var s:Sprite = scroller(right, "secs", pageX, y, pageW, 730 - y);
            var sy:Number = 4;
            for each (var sec:Object in g.sec) {
                sy += sectionRow(s, sec, sy);
            }
            scrollEnd(s, sy);
            box(gr, pageX, 734, pageW, 1, 0x1D1D1C);

            // the footer
            var row:Array = [];
            row.push([pinned == g.id ? "Pinned" : "Pin", 1, true, function ():void {
                var on:Boolean = pinned != g.id;
                if (call("guides.pin", {shaper: shaper, id: on ? g.id : ""})) {
                    pinned = on ? g.id : "";
                    draw();
                }
            }]);
            row.push(["Copy guide code", 1, false, function ():void {
                call("guides.code", {id: g.id});
            }]);
            row.push([g.mine ? "Edit" : "Copy and edit", 1, false, function ():void { open(g, !g.mine); }]);
            if (g.mine) {
                row.push([sureDelete ? "Delete it?" : "Delete", 1, sureDelete, function ():void {
                    if (!sureDelete) {
                        sureDelete = true;
                        draw();
                    } else if (call("guides.delete", {id: g.id, shaper: shaper})) {
                        delete cache[g.id];
                        view = "";
                        say("Guide deleted");
                        ask();
                    }
                }]);
            }
            footer(pageX, pageW, row);
        }

        // A row of buttons that fills its place from edge to edge, on the line the left column's buttons are on.
        // row: [text, share of the width, red, function or null]; the buttons, in order.
        private function footer(x:Number, w:Number, row:Array):Array {
            var all:Number = 0;
            for each (var o:Array in row) {
                all += o[1];
            }
            var got:Array = [];
            var free:Number = w - 6 * (row.length - 1);
            var end:Number = x + w;
            for (var i:int = 0; i < row.length; i++) {
                var bw:Number = i == row.length - 1 ? end - x : Math.round(free * row[i][1] / all);
                got.push(btn(right, row[i][0], x, 741, bw, row[i][2], row[i][3]));
                x += bw + 6;
            }
            return got;
        }

        // a section on a guide's page; its height
        private function sectionRow(into:Sprite, sec:Object, y:Number):Number {
            var tip:TextField = null;
            var h:Number = 42;
            var per:int = loadouts ? 13 : 10;
            var n:int = Math.ceil(runs(sec.items).length / per);
            h = Math.max(h, n * 38 + 4);
            if (sec.tip) {
                tip = para(into, String(sec.tip), 0, 0, 118, 12, SUB, -1);
                h = Math.max(h, tip.textHeight + 24);
            }
            if (tip == null) {
                txt(into, String(sec.t), 0, y + h / 2, 13, 0xB4B4B4, "left", 122);
            } else {
                var top:Number = y + (h - tip.textHeight - 17) / 2;
                txt(into, String(sec.t), 0, top + 8, 13, 0xB4B4B4, "left", 122);
                tip.y = top + 15;
            }
            itemRun(into, sec.items, 126, y + (h - n * 38 + 4) / 2, per);
            box(into.graphics, 0, y + h - 1, pageW - 14, 1, 0x121211);
            return h;
        }

        private function itemRun(into:Sprite, its:Array, x:Number, y:Number, per:int):void {
            var a:Array = runs(its);
            for (var i:int = 0; i < a.length; i++) {
                var s:Sprite = tile(byName[a[i].id], 30);
                s.x = x + (i % per) * 38;
                s.y = y + int(i / per) * 38;
                into.addChild(s);
                times(s, a[i].n);
            }
        }

        // equal items side by side as one: [{id, k: the first's place, n: how many, note}]
        private static function runs(its:Array):Array {
            var out:Array = [];
            for (var k:int = 0; its != null && k < its.length; k++) {
                var l:Object = out.length > 0 ? out[out.length - 1] : null;
                if (l != null && l.id == its[k].id) {
                    l.n++;
                } else {
                    out.push({id: its[k].id, k: k, n: 1, note: its[k].note});
                }
            }
            return out;
        }

        // ---- the editor: filters (over the related collections) ----

        private function drawFilters():void {
            // the whole inside of the collection's own side panel, up to the details window's frame
            if (!loadouts) {
                box(left.graphics, -12, 160.6, 201, 623.4, 0x000000);
            }
            var a:Sprite = new Sprite();
            a.x = loadouts ? 10 : 4;
            a.y = loadouts ? 170 : 166;
            left.addChild(a);
            box(a.graphics, 0, 0, 188, loadouts ? 602 : 606, 0x030303);
            var y:Number = head(a, "Items", 3);
            for each (var k:String in KINDS) {
                y = check(a, y, KIND_TEXT[k], kinds[k], kinder(k));
            }
            y = head(a, "Base item", y + 3);
            y = check(a, y, "All trees", tree == "", treer(""));
            for each (var t:String in TREES) {
                if (byName[t] != null) {
                    icon(a, byName[t].icon, 25, y + 3, 15, 15);
                    txt(a, byName[t].group, 181, y + 10.5, 12.5, SUB, "right");
                    y = check(a, y, byName[t].title, tree == t, treer(t), 46);
                }
            }
            y = head(a, "Filters", y + 3);
            for each (var f:Array in filters) {
                y = check(a, y, f[1], tag == f[0], tagger(f[0]));
            }
            if (step != 0) {
                a.alpha = 0.35;
                a.mouseChildren = false;
            }
        }

        private function kinder(k:String):Function {
            return function ():void { kinds[k] = !kinds[k]; at.cat = 0; draw(); };
        }

        private function treer(t:String):Function {
            return function ():void { tree = t; at.cat = 0; draw(); };
        }

        private function tagger(t:String):Function {
            return function ():void { tag = tag == t ? "" : t; at.cat = 0; draw(); };
        }

        private function head(into:Sprite, s:String, y:Number):Number {
            var b:Sprite = new Sprite();
            b.y = y;
            skin(b.graphics, "cat", 184, 24);
            tri(b.graphics, 10, 12, 2.5, 2, TEAL);
            txt(b, s, 17.7, 12, 14, TEAL);
            into.addChild(b);
            return y + 25;
        }

        private function check(into:Sprite, y:Number, s:String, on:Boolean, f:Function, x:Number = 25):Number {
            var b:Sprite = hit(into, 0, y, 184, 21, f);
            into.setChildIndex(b, 0);
            skin(b.graphics, "row", 184, 21);
            box(b.graphics, 7, 4.5, 12, 12, 0x4A5553);
            box(b.graphics, 8, 5.5, 10, 10, on ? 0x082827 : 0x141414);
            if (on) {
                tick(b.graphics, 13, 10.5, 3.5, 0x1EC4C0, 2);
            }
            txt(b, s, x, 10.5, 13, on ? 0xFFFFFF : TEXT);
            return y + 21;
        }

        // ---- the editor: what a step picks from (over the Shaper's picture) ----

        private function drawPick():void {
            // the ground up to the window's frame: the cards behind it showed beside and under the picker. The frame's
            // left corners keep their ornaments.
            var g:Graphics = left.graphics;
            if (loadouts) {
                box(g, 212, LOADOUTS_Y, 494, 606, 0x070707);
            } else {
                g.beginFill(0x070707);
                g.moveTo(234.6, 160);
                g.lineTo(PANEL_X, 160);
                g.lineTo(PANEL_X, 781.9);
                g.lineTo(234.6, 781.9);
                g.lineTo(194.8, 765.9);
                g.lineTo(194.8, 175.2);
                g.lineTo(234.6, 160);
                g.endFill();
                box(g, PANEL_X, PANEL_Y + PANEL_H, 712, 7.9, 0x060606); // and under the panel, up to the right corner's
            }
            icon(left, ART + "forest.dds", 212, 302, 494, 472);
            var p:Sprite = new Sprite(); // over the forest
            left.addChild(p);
            if (step == 0) {
                drawItems();
            } else if (step == 1) {
                drawTips(p);
            } else if (step == 2) {
                drawSpells(p);
            } else {
                drawPreview(p);
            }
        }

        private function drawItems():void {
            var s:Sprite = new Sprite();
            s.x = 222;
            s.y = 172;
            left.addChild(s);
            skin(s.graphics, "find", 330, 25);
            hoop(s.graphics, 11, 11.5, 3.5, 1.5, 0x8B8B89);
            seg(s.graphics, 13.5, 14, 16.5, 17, 1.5, 0x8B8B89);
            var q:TextField = field(s, 22, 1, 304, 23, 13.5, query, "Search items...", 30, function (t:String):void {
                query = t;
                at.cat = 0;
                drawCatalog();
            }, false, true);
            q.addEventListener(KeyboardEvent.KEY_DOWN, function (e:KeyboardEvent):void {
                var a:Array = pickable();
                if (e.keyCode == 13 && trim(query) != "" && a.length > 0) {
                    var was:int = cur;
                    add(a[0].name, was);
                    focusSearch();
                }
            });
            sorter(left, 556, 172, 146, 25, ["Shop order", "Name"], byTitle ? 1 : 0, function (i:int):void { byTitle = i == 1; draw(); });
            drawCatalog();
            hover = new Sprite();
            hover.x = 212;
            hover.y = 744;
            left.addChild(hover);
            hoverText(null);
        }

        private function focusSearch():void {
            for (var i:int = 0; stage != null && i < left.numChildren; i++) {
                var c:DisplayObjectContainer = left.getChildAt(i) as DisplayObjectContainer;
                for (var j:int = 0; c != null && j < c.numChildren; j++) {
                    var t:TextField = c.getChildAt(j) as TextField;
                    if (t != null && t.type == TextFieldType.INPUT) {
                        stage.focus = t;
                        t.setSelection(t.length, t.length);
                        return;
                    }
                }
            }
        }

        private function pickable():Array {
            var q:String = trim(query).toLowerCase();
            var out:Array = [];
            for each (var it:Object in items) {
                if (kinds[it.kind] && (q == "" || (it.title + " " + it.stats.join(" ")).toLowerCase().indexOf(q) >= 0) &&
                    (tree == "" || (it.kind != "consumable" && it.roots[tree])) && (tag == "" || it.tags.indexOf(tag) >= 0)) {
                    out.push(it);
                }
            }
            if (tree != "" && byName[tree] != null) {
                var path:Object = treePath(tree);
                out.sort(function (a:Object, b:Object):int { return path[a.name] - path[b.name]; });
            }
            return out;
        }

        // A base item's tree in the order the live shop shows it: each item's upgrades as the item itself lists them,
        // the Advanced ones first, then the Legendary ones of the first, of the second and so on.
        private function treePath(root:String):Object {
            var pos:Object = {};
            var todo:Array = [root];
            for (var i:int = 0; i < todo.length; i++) {
                if (pos[todo[i]] == null) {
                    pos[todo[i]] = i;
                    todo = todo.concat(byName[todo[i]] != null ? byName[todo[i]].into : []);
                }
            }
            return pos;
        }

        private function drawCatalog():void {
            if (picker != null && picker.parent != null) {
                clear(picker);
                picker.parent.removeChild(picker);
            }
            picker = new Sprite();
            left.addChildAt(picker, Math.min(1, left.numChildren));
            if (left.numChildren > 2) {
                left.setChildIndex(picker, left.numChildren - (hover != null ? 2 : 1));
            }
            var used:Object = {};
            for each (var s:Object in edit.sec) {
                for each (var u:Object in s.items) {
                    used[u.id] = int(used[u.id]) + 1;
                }
            }
            var c:Sprite = scroller(picker, "cat", 218, 203, 486, 540);
            var pool:Array = pickable();
            var y:Number = 4;
            for each (var k:String in KINDS) {
                var of:Array = [];
                for each (var it:Object in pool) {
                    if (it.kind == k) {
                        of.push(it);
                    }
                }
                if (of.length == 0) {
                    continue;
                }
                if (byTitle) {
                    of.sortOn("title");
                }
                var t:TextField = txt(c, KIND_TEXT[k].toUpperCase(), 2, y + 8, 12.5, TIER[k]);
                txt(c, String(of.length), 8 + t.textWidth, y + 8.5, 11, FAINT);
                y += 19;
                for (var i:int = 0; i < of.length; i++) {
                    var b:Sprite = pickTile(of[i], int(used[of[i].name]));
                    b.x = 4 + (i % 10) * 46;
                    b.y = y + 2 + int(i / 10) * 46;
                    c.addChild(b);
                }
                y += Math.ceil(of.length / 10) * 46;
            }
            if (pool.length == 0) {
                txt(c, "No items match these filters.", 12, 20, 13, FAINT);
            }
            scrollEnd(c, y);
        }

        private function pickTile(it:Object, n:int):Sprite {
            var b:Sprite = tile(it, 34);
            if (n > 0) {
                var glow:Shape = new Shape();
                for (var i:int = 1; i <= 4; i++) {
                    glow.graphics.beginFill(HOT, 0.045);
                    glow.graphics.drawRoundRect(-3 - i, -3 - i, 44 + 2 * i, 44 + 2 * i, 4);
                    glow.graphics.endFill();
                }
                b.addChildAt(glow, 0);
            }
            if (n > 1) {
                disc(top(b).graphics, 35, 35, 8, 0x000000);
                disc(top(b).graphics, 35, 35, 7, RED);
                txt(b, String(n), 35, 35, 10, 0xFFFFFF, "center", 20);
            }
            hold(b, it, null, function ():void { add(it.name, cur); }, function ():void {
                var a:Array = edit.sec[cur].items;
                for (var k:int = a.length - 1; k >= 0; k--) {
                    if (a[k].id == it.name) {
                        snap();
                        a.splice(k, 1);
                        sel = null;
                        draw();
                        return;
                    }
                }
            });
            return b;
        }

        private function hoverText(it:Object):void {
            if (hover == null) {
                return;
            }
            clear(hover);
            box(hover.graphics, 0, 0, 494, 30, 0x030303);
            box(hover.graphics, 0, 0, 494, 1, 0x1D1D1C);
            var x:Number = 10;
            if (it == null) {
                x += txt(hover, "Adding to ", x, 15, 12.5, SUB).textWidth;
                txt(hover, String(edit.sec[cur] != null ? edit.sec[cur].t : ""), x, 15, 12.5, YEL);
                return;
            }
            x += txt(hover, it.title, x, 15, 13, TIER[it.kind] || TEXT).textWidth + 10;
            icon(hover, ART + "vim.dds", x, 9, 7, 12);
            x += 10 + txt(hover, commas(it.cost), x + 10, 15, 13, GOLD).textWidth + 8;
            var into:Array = [];
            for each (var n:String in it.into) {
                if (byName[n] != null) {
                    into.push(byName[n].title);
                }
            }
            var tail:String = into.length == 0 ? "" : " \u00B7 builds into " + into.slice(0, 3).join(", ") + (into.length > 3 ? "\u2026" : "");
            var st:TextField = txt(hover, it.stats.join(" \u00B7 "), x, 15, 13, 0xD0D5B4, "left", 484 - x);
            x += st.textWidth;
            if (tail != "" && x < 440) {
                txt(hover, tail, x, 15, 12.5, SUB, "left", 484 - x);
            }
        }

        private function drawTips(p:Sprite):void {
            txt(p, "Ability tips", 226, 191.5, 19, YEL);
            for (var i:int = 0; i < 4; i++) {
                var k:String = KEYS[i];
                var y:Number = 219 + i * 50;
                skillBox(p, k, 226, y);
                txt(p, k, 243, y + 41, 10, 0xCFCFCF, "center", 30);
                field(p, 272, y + 3, 420, 28, 13, String(edit.abilityTips[k] || ""), "Tip", MAX_NOTE, tipper(k));
            }
        }

        private function tipper(k:String):Function {
            return function (s:String):void { edit.abilityTips[k] = s; };
        }

        private function drawSpells(p:Sprite):void {
            txt(p, "Spells", 226, 191.5, 19, YEL);
            for (var i:int = 0; i < spells.length; i++) {
                var it:Object = spells[i];
                var at:int = edit.spells.indexOf(it.name);
                var b:Sprite = hit(p, 220 + (i % 5) * 96, 236 + int(i / 5) * 79, 93, 75, speller(it.name));
                if (at >= 0) {
                    box(b.graphics, -2, -2, 97, 79, HOT);
                }
                icon(b, ART + "card.dds", 0, 0, 93, 75);
                box(b.graphics, 0, 0, 93, 75, 0x0A0B0D);
                var t:Sprite = tile(it, 29, 2, 2);
                t.x = 30;
                t.y = 10;
                b.addChild(t);
                txt(b, it.title, 46.5, 55, 11.5, 0xFFFFFF, "center", 82);
                txt(b, at >= 0 ? "In book \u00B7 " + (at + 1) : "Spell", 46.5, 66.5, 9.5, TEAL, "center", 82);
            }
        }

        private function speller(name:String):Function {
            return function ():void {
                var i:int = edit.spells.indexOf(name);
                if (i < 0 && edit.spells.length >= MAX_SPELLS) {
                    say("The spellbook holds " + MAX_SPELLS + " spells");
                    return;
                }
                snap();
                if (i >= 0) {
                    edit.spells.splice(i, 1);
                } else {
                    edit.spells.push(name);
                }
                draw();
            };
        }

        private function drawPreview(p:Sprite):void {
            txt(p, trim(edit.title) || "Untitled", 226, 191.5, 19, YEL, "left", 466);
            txt(p, edit.role + " \u00B7 " + shaperName, 226, 212.5, 12.5, SUB);
            var s:Sprite = scroller(p, "pre", 226, 228, 470, 540);
            var y:Number = 3;
            for each (var sec:Object in edit.sec) {
                if (sec.items.length > 0) {
                    var n:int = Math.ceil(runs(sec.items).length / 9);
                    txt(s, sec.t, 0, y + n * 19 + 1, 13, LABEL, "left", 114);
                    itemRun(s, sec.items, 118, y + 2.5, 9);
                    y += n * 38 + 2;
                    box(s.graphics, 0, y - 1, 466, 1, LINE);
                }
            }
            if (edit.spells.length > 0) {
                txt(s, "Spells", 0, y + 20, 13, LABEL);
                for (var i:int = 0; i < edit.spells.length; i++) {
                    spellIcon(s, edit.spells[i], 120 + i * 32, y + 6, 28);
                }
                y += 40;
            }
            scrollEnd(s, y);
        }

        // ---- the editor: the guide ----

        private function drawEdit():void {
            var i:int;
            var x:Number;
            var gr:Graphics = right.graphics;
            field(right, 714, 204, 300, 26, 15, edit.title, "Guide name", MAX_TITLE, function (s:String):void { edit.title = s; });
            arrow(1022, -1);
            icon(right, "UI/Icons/RolesIcons/textures/" + ROLE_ICON[edit.role] + ".dds", 1048, 206, 22, 22);
            txt(right, edit.role, 1114, 217, 15, TEXT, "center", 78);
            arrow(1158, 1);
            var n:int = count();
            var all:int = 0;
            for each (var s:Object in edit.sec) {
                all += vimOf(s.items);
            }
            var tot:TextField = txt(right, commas(all), 1422, 217, 14, 0xF4E9CF, "right");
            var w:Number = tot.textWidth + 39;
            var vb:Sprite = new Sprite();
            box(vb.graphics, -1, -1, w + 2, 26, 0);
            box(vb.graphics, 0, 0, w, 24, 0xD4A94A);
            grad(vb.graphics, 1, 1, w - 2, 22, 0x1D160C, 0x0C0905);
            vb.x = 1432 - w;
            vb.y = 205;
            right.addChild(vb);
            icon(vb, ART + "vim.dds", 14, 8, 5.5, 9.5);
            right.addChild(tot);
            txt(right, n + (n == 1 ? " item" : " items"), 1432 - w - 8, 217, 12.5, SUB, "right");

            // the steps
            box(gr, 714, 263, 718, 1, 0x1D1D1C);
            x = 714;
            var done:Array = [n > 0, true, edit.spells.length >= 2, trim(edit.title) != ""];
            for (i = 0; i < 4; i++) {
                x += stepTab(x, i, done[i]) + 4;
            }
            if (step == 0) {
                drawSections();
            } else if (step == 1) {
                drawSkills();
            } else if (step == 2) {
                drawBook();
            } else {
                drawPublish();
            }

            // the footer
            box(gr, 714, 734, 718, 1, 0x1D1D1C);
            var row:Array = [["Back", 1, false, step == 0 ? null : function ():void { goTo(step - 1); }],
                ["Next", 1, false, step == 3 ? null : function ():void { goTo(step + 1); }],
                ["", 0.6, false, undo.length == 0 ? null : function ():void { back(undo, redo); }],
                ["", 0.6, false, redo.length == 0 ? null : function ():void { back(redo, undo); }]];
            if (step == 0) {
                row.push(["Clear items", 1.2, false, n == 0 ? null : function ():void {
                    snap();
                    for each (var c:Object in edit.sec) {
                        c.items = [];
                    }
                    sel = null;
                    draw();
                    say("Items cleared");
                }]);
            }
            row.push(["Cancel", 1, false, close]);
            row.push([edit.vis == "public" ? "Publish" : "Save", 1.4, true, n == 0 ? null : save]);
            var b:Array = footer(714, 718, row);
            var bt:TextField = b[0].getChildAt(0) as TextField;
            tri(b[0].graphics, bt.x - 6, 16, 2.5, 3, 0xE6E6E6);
            bt = b[1].getChildAt(0) as TextField;
            tri(b[1].graphics, bt.x + bt.textWidth + 11, 16, 2.5, 1, 0xE6E6E6);
            turn(b[2].graphics, b[2].width / 2, 16, -1);
            turn(b[3].graphics, b[3].width / 2, 16, 1);
        }

        private function arrow(x:Number, d:int):void {
            var b:Sprite = hit(right, x, 208, 18, 18, function ():void {
                snap();
                edit.role = ROLES[(ROLES.indexOf(edit.role) + d + ROLES.length) % ROLES.length];
                draw();
            });
            chevron(b.graphics, 9, 9, 3 * d, 0xC8C8C8);
        }

        private function stepTab(x:Number, i:int, done:Boolean):Number {
            var on:Boolean = i == step;
            var b:Sprite = hit(right, x, 234, 10, 30, function ():void { goTo(i); });
            var t:TextField = txt(b, STEPS[i], 36, 13, 13.5, on ? YEL : OFF);
            var w:Number = 48 + t.textWidth;
            box(b.graphics, 0, 0, w, 30, 0, 0);
            sized(b, w, 30);
            if (on) {
                disc(b.graphics, 21, 13, 9, RED);
                box(b.graphics, 0, 28, w, 2, RED);
            } else {
                hoop(b.graphics, 21, 13, 8.5, 1, done ? 0x1F3A38 : 0x3A3A36);
            }
            if (done && !on) {
                tick(b.graphics, 21, 13, 3.5, TEAL, 1.3);
            } else {
                txt(b, String(i + 1), 21, 13, 11, on ? 0xFFFFFF : OFF, "center", 20);
            }
            return w;
        }

        // where the sections' list ends: above the footer, or above the chosen item's note
        private function rowsEnd():Number {
            return sel != null && edit.sec[sel[0]] != null && edit.sec[sel[0]].items[sel[1]] != null ? 686 : 730;
        }

        private function drawSections():void {
            marks = [];
            spots = [];
            var s:Sprite = scroller(right, "rows", 714, 270, 718, rowsEnd() - 270);
            rowsBox = s;
            var y:Number = 4;
            for (var i:int = 0; i < edit.sec.length; i++) {
                y += editRow(s, i, y);
            }
            if (edit.sec.length < MAX_SECTIONS) {
                var g:Graphics = s.graphics;
                dashes(g, 22, y + 6, 680, 42, EDGE);
                btn(s, "+ Add section", 27, y + 11, 0, false, function ():void {
                    snap();
                    edit.sec.push({t: "New section", tip: "", items: []});
                    cur = edit.sec.length - 1;
                    at.rows = 100000;
                    draw();
                });
                marks.push({y: y + 6, h: 42, paint: null});
                y += 54;
            }
            scrollEnd(s, y);
            var it:Object = sel != null && edit.sec[sel[0]] != null ? edit.sec[sel[0]].items[sel[1]] : null;
            if (it != null) {
                box(right.graphics, 714, 690, 718, 1, 0x1D1D1C);
                var x:Number = 714 + txt(right, "Note on ", 714, 712, 13, LABEL).textWidth;
                x += txt(right, byName[it.id] != null ? byName[it.id].title : it.id, x, 712, 13, YEL).textWidth + 10;
                field(right, x, 700, 1360 - x, 24, 13, it.note, "Note", MAX_NOTE, function (t:String):void { it.note = t; });
                btn(right, "Remove", 1366, 696, 66, false, function ():void { takeOut(sel[0], sel[1]); });
            }
        }

        private function editRow(into:Sprite, i:int, y:Number):Number {
            var s:Object = edit.sec[i];
            var a:Array = runs(s.items);
            var cells:int = a.length + (s.items.length < MAX_ITEMS ? 1 : 0);
            var lines:int = Math.max(1, Math.ceil(cells / 12));
            var h:Number = Math.max(47, lines * 38 + 9);
            var bg:Sprite = hit(into, 0, y, 707, h, function ():void { choose(i); });
            var on:Sprite = new Sprite(); // the row's parts, over its background
            on.mouseEnabled = false;
            into.addChild(on);
            var no:TextField = txt(on, String(i + 1), 8, y + h / 2, 11, FAINT, "center", 20);
            var paint:Function = function (drop:Boolean):void {
                var g:Graphics = bg.graphics;
                g.clear();
                box(g, 0, 0, 707, h, drop ? 0x132322 : 0x0D0B0B, drop || i == cur ? 1 : 0);
                box(g, 0, h - 1, 707, 1, 0x121211);
                if (drop) {
                    edge(g, 0, 0, 707, h, 1, TEAL);
                } else if (i == cur) {
                    box(g, 0, 0, 3, h, RED);
                }
                no.textColor = i == cur ? HOT : FAINT;
            };
            paint(false);
            marks.push({y: y, h: h, paint: paint});
            var fy:Number = y + (h - 47) / 2;
            var t:TextField = field(on, 22, fy + 3, 140, 20, 13, s.t, "Section", MAX_SEC_TITLE, function (v:String):void { s.t = v; });
            var tip:TextField = field(on, 22, fy + 24, 140, 20, 13, s.tip, "Tip", MAX_TIP, function (v:String):void { s.tip = v; }, false, false, SUB);
            for each (var f:TextField in [t, tip]) {
                f.addEventListener(FocusEvent.FOCUS_IN, function (e:Event):void { choose(i); });
            }
            var top0:Number = y + (h - lines * 38 + 4) / 2 - 1;
            var picked:Sprite = null;
            for (var j:int = 0; j < cells; j++) {
                var x:Number = 168 + (j % 12) * 38;
                var ty:Number = top0 + int(j / 12) * 38;
                if (j == a.length) {
                    dashes(on.graphics, x, ty, 34, 34, 0x3A3A36);
                    box(on.graphics, x + 13, ty + 16.5, 8, 1, FAINT);
                    box(on.graphics, x + 16.5, ty + 13, 1, 8, FAINT);
                    break;
                }
                var b:Sprite = tile(byName[a[j].id], 30);
                b.x = x;
                b.y = ty;
                on.addChild(b);
                times(b, a[j].n);
                if (a[j].note) {
                    disc(top(b).graphics, 33, 1, 5.5, 0);
                    disc(top(b).graphics, 33, 1, 4.5, GOLD);
                }
                if (sel != null && sel[0] == i && sel[1] == a[j].k) {
                    edge(top(b).graphics, -5, -5, 44, 44, 2, HOT);
                    picked = b;
                }
                spots.push({s: i, k: a[j].k, x: x, y: ty});
                holdItem(b, i, a[j].k, a[j].n);
            }
            if (picked != null) {
                on.addChild(picked); // over the next tile, which would cover its frame's right edge
            }
            var vim:int = vimOf(s.items);
            if (loadouts && vim > 0) { // what the section costs
                var cost:Sprite = new Sprite();
                cost.mouseEnabled = cost.mouseChildren = false;
                on.addChild(cost);
                var ct:TextField = txt(cost, commas(vim), 684, y + h / 2, 12.5, 0xF4E9CF, "right");
                icon(cost, ART + "vim.dds", 684 - ct.textWidth - 9, y + h / 2 - 5, 5.5, 9.5);
            }
            var up:Sprite = hit(on, 690, y + h / 2 - 16, 16, 16, i == 0 ? null : function ():void {
                snap();
                var o:Object = edit.sec[i - 1];
                edit.sec[i - 1] = s;
                edit.sec[i] = o;
                cur = i - 1;
                sel = null;
                draw();
            });
            tri(up.graphics, 8, 8, 4, 0, FAINT);
            up.alpha = i == 0 ? 0.2 : 1;
            var del:Sprite = hit(on, 690, y + h / 2, 16, 16, function ():void {
                snap();
                edit.sec.splice(i, 1);
                if (edit.sec.length == 0) {
                    edit.sec.push({t: "Core", tip: "", items: []});
                }
                cur = 0;
                sel = null;
                draw();
            });
            seg(del.graphics, 5, 5, 11, 11, 1.3, FAINT);
            seg(del.graphics, 11, 5, 5, 11, 1.3, FAINT);
            return h;
        }

        // the section new items go to; only its row's colours change, so a field in it keeps the cursor
        private function choose(i:int):void {
            if (i == cur) {
                return;
            }
            cur = i;
            for each (var m:Object in marks) {
                if (m.paint != null) {
                    m.paint(false);
                }
            }
            hoverText(null);
        }

        private function holdItem(b:Sprite, si:int, k:int, n:int):void {
            hold(b, byName[edit.sec[si].items[k].id], [si, k, n], function ():void {
                cur = si;
                sel = [si, k];
                draw();
            }, function ():void { takeOut(si, k); });
        }

        private function takeOut(si:int, k:int):void {
            snap();
            edit.sec[si].items.splice(k, 1);
            sel = null;
            draw();
        }

        private function drawSkills():void {
            var i:int;
            txt(right, "Max order", 714, 292.5, 13, LABEL);
            for (i = 0; i < PRIO.length; i++) {
                var p:String = PRIO[i];
                var on:Boolean = p == edit.skill.join("");
                var b:Sprite = hit(right, 808 + i * 67.35, 281.5, 63.4, 22, prior(p));
                pill(b, 63.4, 22, on);
                for (var j:int = 0; j < 3; j++) {
                    txt(b, p.charAt(j), 13.5 + j * 18.2, 11, 13, on ? YEL : 0xB4B4B4, "center", 20);
                    if (j < 2) {
                        chevron(b.graphics, 22.6 + j * 18.2, 11, 2.2, on ? YEL : 0xB4B4B4);
                    }
                }
            }
            box(right.graphics, 714, 315, 718, 1, LINE);
            var lv:String = edit.levels.length == LEVELS ? edit.levels : levelsFrom(edit.skill);
            for (i = 0; i < LEVELS; i++) {
                txt(right, String(i + 1), 771 + i * 32, 330, 10.5, ULT[i + 1] ? GOLD : 0x8A8478, "center", 30);
            }
            for (var r:int = 0; r < 4; r++) {
                var k:String = KEYS[r];
                var y:Number = 341 + r * 39;
                var rank:int = 0;
                skillBox(right, k, 714, y);
                for (i = 0; i < LEVELS; i++) {
                    var can:Boolean = (k == "R") == Boolean(ULT[i + 1]);
                    var set:Boolean = lv.charAt(i) == k;
                    var c:Sprite = hit(right, 756 + i * 32, y, 30, 34, can && !set ? leveler(i, k) : null);
                    if (set) {
                        rank++;
                        box(c.graphics, 0, 0, 30, 34, 0xD4A94A);
                        grad(c.graphics, 1, 1, 28, 32, k == "R" ? 0x6B5A12 : 0x5B4A1F, k == "R" ? 0x463A08 : 0x3A2F12);
                        txt(c, String(rank), 15, 17, 13, 0xF4E9CF, "center", 28);
                    } else if (can) {
                        box(c.graphics, 0, 0, 30, 34, 0x2A2722);
                        box(c.graphics, 1, 1, 28, 32, 0x0E0D0E);
                    } else {
                        box(c.graphics, 0, 0, 30, 34, 0x050505);
                    }
                }
                txt(right, rank + "/" + (k == "R" ? 3 : 5), 1366, y + 17, 11.5, LABEL, "right");
            }
            if (edit.levels.length == LEVELS) {
                var re:Sprite = btn(right, "Reset", 0, 502, 0, false, function ():void { snap(); edit.levels = ""; draw(); });
                re.x = 1432 - re.width;
            }
        }

        private function prior(p:String):Function {
            return function ():void { snap(); edit.skill = p.split(""); edit.levels = ""; draw(); };
        }

        private function leveler(i:int, k:String):Function {
            return function ():void { setLevel(i, k); };
        }

        private function drawBook():void {
            var i:int;
            txt(right, "Spellbook", 714, 298.5, 13, LABEL);
            for (i = 0; i < MAX_SPELLS; i++) {
                var n:String = edit.spells[i];
                var b:Sprite = hit(right, 808 + i * 60, 273.5, 52, 50, n == null ? null : speller(n));
                if (n == null) {
                    box(b.graphics, 0, 0, 52, 50, 0x56593A);
                    box(b.graphics, 2, 2, 48, 46, 0x2B2D1E);
                    box(b.graphics, 4, 4, 44, 42, 0x060606);
                    txt(b, String(i + 1), 26, 25, 10.5, 0x3F3F3D, "center", 30);
                } else {
                    spellIcon(b, n, 9, 0, 34, 0x6D5A2E);
                    txt(b, byName[n] != null ? byName[n].title : n, 26, 43, 10.5, LABEL, "center", 60);
                }
            }
            box(right.graphics, 714, 327, 718, 1, LINE);
            txt(right, "Spiritstone", 714, 345, 13, LABEL);
            txt(right, "loadout", 714, 361, 13, LABEL);
            var ok:Sprite = new Sprite();
            right.addChild(ok);
            var judge:Function = function ():void {
                clear(ok);
                var c:String = trim(edit.loadout);
                if (c != "") {
                    var good:Boolean = Str.only(c, Str.LETTERS + Str.DIGITS, 12, 48);
                    if (good) {
                        tick(ok.graphics, 1316, 353.5, 3.5, TEAL, 1.3);
                    }
                    txt(ok, good ? "looks valid" : "letters and digits only", good ? 1324 : 1312, 353.5, 12, good ? TEAL : HOT);
                }
            };
            judge();
            field(right, 808, 341.5, 496, 24, 13, edit.loadout, "Paste a loadout build code", MAX_CODE, function (s:String):void {
                edit.loadout = s;
                judge();
            });
            box(right.graphics, 714, 379, 718, 1, LINE);
            txt(right, "Quick pick", 714, 395.5, 13, LABEL);
            var x:Number = 808;
            var y:Number = 388;
            for each (var p:Array in PAGES) {
                var on:Boolean = edit.loadout == p[1];
                var pb:Sprite = hit(right, x, y, 10, 22, pager(p[1]));
                var t:TextField = txt(pb, p[0], 9, 11, 12.5, on ? YEL : 0xB4B4B4);
                var w:Number = t.textWidth + 18;
                if (x + w > 1432) {
                    x = 808;
                    y += 26;
                    pb.x = x;
                    pb.y = y;
                }
                pill(pb, w, 22, on);
                x += w + 4;
            }
        }

        private function pager(c:String):Function {
            return function ():void { snap(); edit.loadout = edit.loadout == c ? "" : c; draw(); };
        }

        private function drawPublish():void {
            txt(right, "Who sees it", 714, 289.5, 13, LABEL);
            var x:Number = 808;
            for each (var v:Array in VIS) {
                var on:Boolean = edit.vis == v[0];
                var b:Sprite = hit(right, x, 280.5, 10, 18, viser(v[0]));
                var w:Number = txt(b, v[1], 8, 9, 13, on ? YEL : OFF).textWidth + 16;
                pill(b, w, 18, on);
                x += w + 4;
            }
            box(right.graphics, 714, 309, 718, 1, LINE);
            txt(right, "Playstyle", 714, 326, 13, LABEL);
            field(right, 808, 318, 624, 80, 13, edit.desc, "How to play this build", MAX_DESC, function (s:String):void { edit.desc = s; }, true);
            box(right.graphics, 714, 406, 718, 1, LINE);
            txt(right, "Guide code", 714, 431, 13, LABEL);
            codeBox(right, 808, 420.5, 562, code);
            btn(right, "Copy", 1378, 415, 54, false, code == "" ? null : function ():void { copy(code, "Guide code copied"); });
            box(right.graphics, 714, 455, 718, 1, LINE);
        }

        private function viser(v:String):Function {
            return function ():void { snap(); edit.vis = v; draw(); };
        }

        // ---- the pointer: a tile is clicked, dragged to a section, or right-clicked ----

        // from: null (the catalog) or [section, first item, how many]
        private function hold(b:Sprite, it:Object, from:Array, tap:Function, menu:Function):void {
            b.buttonMode = true;
            b.mouseChildren = false;
            var a:Object = deeds(b, 40, 40, -2, -2);
            a.over = function ():void { shine(b, 1.3); hoverText(it); };
            a.out = function ():void { shine(b, 1); hoverText(null); };
            a.menu = menu;
            a.down = function ():void {
                if (stage != null) {
                    held = {x: stage.mouseX, y: stage.mouseY, it: it, from: from, tap: tap};
                }
            };
        }

        // the game's mouse events tell every button (scaleform.gfx.MouseEventEx.buttonIdx: 0 left, 1 right)
        private static function button(e:MouseEvent):int {
            return "buttonIdx" in e ? int(Object(e).buttonIdx) : 0;
        }

        private function letGo():void {
            held = null;
            pull = null;
            if (ghost != null) {
                clear(ghost);
                if (ghost.parent != null) {
                    ghost.parent.removeChild(ghost);
                }
                ghost = null;
            }
        }

        private function onMove():void {
            if (held == null || rowsBox == null) {
                return;
            }
            if (ghost == null) {
                if (Math.abs(stage.mouseX - held.x) + Math.abs(stage.mouseY - held.y) < 6) {
                    return;
                }
                ghost = tile(held.it, 30);
                noHit(ghost);
                ghost.mouseChildren = false;
                ghost.alpha = 0.85;
                right.addChild(ghost);
            }
            var p:Point = right.globalToLocal(new Point(stage.mouseX, stage.mouseY));
            ghost.x = p.x - 17;
            ghost.y = p.y - 17;
            var on:int = rowAt();
            for (var i:int = 0; i < marks.length; i++) {
                if (marks[i].paint != null && marks[i].lit != (i == on)) {
                    marks[i].lit = i == on;
                    marks[i].paint(i == on);
                }
            }
        }

        // the section row under the pointer, -1 for none (the last mark is "+ Add section")
        private function rowAt():int {
            if (rowsBox == null) {
                return -1;
            }
            var p:Point = right.globalToLocal(new Point(stage.mouseX, stage.mouseY));
            if (p.x < 714 || p.x > 1432 || p.y < 270 || p.y > rowsEnd()) {
                return -1;
            }
            for (var i:int = 0; i < marks.length; i++) {
                if (rowsBox.mouseY >= marks[i].y && rowsBox.mouseY < marks[i].y + marks[i].h) {
                    return i;
                }
            }
            return -1;
        }

        private function onUp():void {
            var h:Object = held;
            var dragged:Boolean = ghost != null;
            var si:int = dragged ? rowAt() : -1;
            letGo();
            if (h == null) {
                return;
            }
            if (!dragged) {
                h.tap();
                return;
            }
            if (si < 0) {
                draw();
                return;
            }
            var k:int = -1;
            for each (var s:Object in spots) {
                if (s.s == si && rowsBox.mouseX >= s.x - 2 && rowsBox.mouseX < s.x + 36 && rowsBox.mouseY >= s.y - 2 && rowsBox.mouseY < s.y + 36) {
                    k = s.k;
                }
            }
            var was:Object = clone(edit);
            if (si >= edit.sec.length) {
                edit.sec.push({t: "New section", tip: "", items: []});
            }
            var to:Array = edit.sec[si].items;
            var moved:Array = [{id: h.it.name, note: ""}];
            if (h.from != null) {
                var src:Array = edit.sec[h.from[0]].items;
                if (h.from[0] == si && k >= h.from[1] && k < h.from[1] + h.from[2]) {
                    draw();
                    return;
                }
                if (h.from[0] != si && to.length + h.from[2] > MAX_ITEMS) {
                    edit = was;
                    say(MAX_ITEMS + " items per section at most");
                    draw();
                    return;
                }
                moved = src.splice(h.from[1], h.from[2]);
                if (h.from[0] == si && k > h.from[1]) {
                    k -= h.from[2];
                }
            } else if (to.length >= MAX_ITEMS) {
                edit = was;
                say(MAX_ITEMS + " items per section at most");
                draw();
                return;
            }
            to.splice.apply(null, [k < 0 ? to.length : k, 0].concat(moved));
            undo.push(was);
            redo = [];
            cur = si;
            sel = null;
            draw();
        }

        // Keys while the editor shows: Ctrl+Z / Ctrl+Y, / to the search, Delete, 1-9 a section. True when it was ours.
        public function key(e:KeyboardEvent):Boolean {
            var f:TextField = stage != null ? stage.focus as TextField : null;
            if (edit == null || (f != null && f.type == TextFieldType.INPUT)) {
                return false;
            }
            if (e.ctrlKey && (e.keyCode == 90 || e.keyCode == 89)) {
                var again:Boolean = e.keyCode == 89 || e.shiftKey;
                back(again ? redo : undo, again ? undo : redo);
            } else if (step != 0) {
                return false;
            } else if (e.keyCode == 191) {
                toSearch = true; // next frame, or the field would get the slash too
            } else if ((e.keyCode == 46 || e.keyCode == 8) && sel != null) {
                takeOut(sel[0], sel[1]);
            } else if (e.keyCode >= 49 && e.keyCode <= 57 && edit.sec[e.keyCode - 49] != null) {
                sel = null;
                cur = e.keyCode - 49;
                draw();
            } else {
                return false;
            }
            return true;
        }

        // ---- messages and the clipboard ----

        private function copy(s:String, done:String):void {
            try {
                System.setClipboard(s.substr(0, MAX_GUIDE_CODE));
                say(done);
            } catch (err:Error) {
                say(s.substr(0, 90));
            }
        }

        private function say(s:String):void {
            if (toast != null && toast.parent != null) {
                toast.parent.removeChild(toast);
            }
            toast = new Sprite();
            noHit(toast);
            toast.mouseChildren = false;
            var t:TextField = txt(toast, s, 0, 14, 13.5, 0xFFFFFF, "center", 640);
            var w:Number = t.textWidth + 32;
            box(toast.graphics, -w / 2 - 1, -1, w + 2, 30, RED);
            box(toast.graphics, -w / 2, 0, w, 28, 0x120D0D);
            toast.x = panelX + panelW / 2;
            toast.y = 700;
            right.addChild(toast);
            toastEnd = getTimer() + 2600;
        }

        // once a frame while the panel shows
        public function frame():void {
            var o:Object = held == null && pull == null ? under() : over;
            if (o !== over) {
                if (over != null && acts[over] != null && acts[over].out != null) {
                    acts[over].out();
                }
                over = o;
                if (o != null && acts[o] != null && acts[o].over != null) {
                    acts[o].over();
                }
            }
            if (held != null) {
                onMove();
            }
            if (pull != null) {
                pull();
            }
            if (toSearch) {
                toSearch = false;
                focusSearch();
            }
            if (toast != null && getTimer() > toastEnd) {
                if (toast.parent != null) {
                    toast.parent.removeChild(toast);
                }
                toast = null;
            }
        }

        // whether a point of the layer (mock-up units) is on the board: the panel, in the editor the left side too
        public function covers(x:Number, y:Number):Boolean {
            if (loadouts) {
                return x >= (edit != null ? 20 : panelX) && x <= panelX + panelW && y >= LOADOUTS_Y && y <= LOADOUTS_Y + LOADOUTS_H;
            }
            return x >= (edit != null ? -12 : PANEL_X) && x <= PANEL_X + PANEL_W &&
                y >= (edit != null && x < PANEL_X ? 160 : PANEL_Y) && y <= PANEL_Y + PANEL_H + 12;
        }

        // ---- parts ----

        private static function box(g:Graphics, x:Number, y:Number, w:Number, h:Number, rgb:uint, a:Number = 1):void {
            g.beginFill(rgb, a);
            g.drawRect(x, y, w, h);
            g.endFill();
        }

        private static function grad(g:Graphics, x:Number, y:Number, w:Number, h:Number, from:uint, to:uint):void {
            var m:Matrix = new Matrix();
            m.createGradientBox(w, h, Math.PI / 2, x, y);
            g.beginGradientFill("linear", [from, to], [1, 1], [0, 255], m);
            g.drawRect(x, y, w, h);
            g.endFill();
        }

        private static function disc(g:Graphics, x:Number, y:Number, r:Number, rgb:uint):void {
            g.beginFill(rgb);
            g.drawCircle(x, y, r);
            g.endFill();
        }

        private static function skin(g:Graphics, name:String, w:Number, h:Number):void {
            var s:Array = SKINS[name];
            var i:int;
            var t:Array = s[0];
            var b:Array = s[3];
            grad(g, 0, t.length, w, h - t.length - b.length, s[1], s[2]);
            for (i = 0; i < s[4].length; i++) {
                box(g, i, 1, 1, h - 2, s[4][i]);
                box(g, w - s[5].length + i, 1, 1, h - 2, s[5][i]);
            }
            for (i = 0; i < t.length; i++) {
                box(g, i, i, w - 2 * i, 1, t[i]);
            }
            for (i = 0; i < b.length; i++) {
                var in_:int = b.length - 1 - i;
                box(g, in_, h - b.length + i, w - 2 * in_, 1, b[i]);
            }
        }

        // a filled triangle: dir 0 up, 1 right, 2 down, 3 left
        private static function tri(g:Graphics, x:Number, y:Number, r:Number, dir:int, rgb:uint):void {
            var p:Array = [[-r, r * 0.75], [r, r * 0.75], [0, -r * 0.75]];
            g.beginFill(rgb);
            for (var i:int = 0; i < 3; i++) {
                var a:Number = p[i][0];
                var b:Number = p[i][1];
                var px:Number = dir == 0 ? a : dir == 1 ? -b : dir == 2 ? -a : b;
                var py:Number = dir == 0 ? b : dir == 1 ? a : dir == 2 ? -b : -a;
                if (i == 0) {
                    g.moveTo(x + px, y + py);
                } else {
                    g.lineTo(x + px, y + py);
                }
            }
            g.endFill();
        }

        // Lines are filled shapes here. The client goes on drawing with a line style after lineStyle() should have ended
        // it: every box drawn later in the same Graphics got a grey rim and a line from the screen's corner (seen in the
        // client, 2026-12-22).
        private static function seg(g:Graphics, x0:Number, y0:Number, x1:Number, y1:Number, w:Number, rgb:uint):void {
            var d:Number = Math.sqrt((x1 - x0) * (x1 - x0) + (y1 - y0) * (y1 - y0));
            if (!(d > 0)) {
                return;
            }
            var ux:Number = (x1 - x0) / d * w / 2; // half the width along the line, also past both ends: corners close
            var uy:Number = (y1 - y0) / d * w / 2;
            g.beginFill(rgb);
            g.moveTo(x0 - ux - uy, y0 - uy + ux);
            g.lineTo(x1 + ux - uy, y1 + uy + ux);
            g.lineTo(x1 + ux + uy, y1 + uy - ux);
            g.lineTo(x0 - ux + uy, y0 - uy - ux);
            g.lineTo(x0 - ux - uy, y0 - uy + ux);
            g.endFill();
        }

        // lines through the points [x, y, x, y, ...]
        private static function path(g:Graphics, p:Array, w:Number, rgb:uint):void {
            for (var i:int = 0; i + 3 < p.length; i += 2) {
                seg(g, p[i], p[i + 1], p[i + 2], p[i + 3], w, rgb);
            }
        }

        private static function hoop(g:Graphics, x:Number, y:Number, r:Number, w:Number, rgb:uint):void {
            var p:Array = [];
            for (var i:int = 0; i <= 24; i++) {
                p.push(x + r * Math.cos(i * Math.PI / 12), y + r * Math.sin(i * Math.PI / 12));
            }
            path(g, p, w, rgb);
        }

        // a rectangle's rim, w wide, inside its edges
        private static function edge(g:Graphics, x:Number, y:Number, wide:Number, high:Number, w:Number, rgb:uint):void {
            box(g, x, y, wide, w, rgb);
            box(g, x, y + high - w, wide, w, rgb);
            box(g, x, y + w, w, high - 2 * w, rgb);
            box(g, x + wide - w, y + w, w, high - 2 * w, rgb);
        }

        // r > 0 points right, r < 0 left
        private static function chevron(g:Graphics, x:Number, y:Number, r:Number, rgb:uint):void {
            var h:Number = Math.abs(r) * 1.1;
            path(g, [x - r / 2, y - h, x + r / 2, y, x - r / 2, y + h], 1.2, rgb);
        }

        private static function tick(g:Graphics, x:Number, y:Number, r:Number, rgb:uint, thick:Number):void {
            path(g, [x - r, y, x - r * 0.25, y + r * 0.8, x + r, y - r * 0.8], thick, rgb);
        }

        private static function star(g:Graphics, x:Number, y:Number, r:Number, full:Boolean):void {
            var p:Array = [];
            for (var i:int = 0; i <= 10; i++) {
                var a:Number = -Math.PI / 2 + i * Math.PI / 5;
                var q:Number = i % 2 == 0 ? r : r * 0.45;
                p.push(x + q * Math.cos(a), y + q * Math.sin(a));
            }
            if (full) {
                g.beginFill(GOLD);
                g.moveTo(p[0], p[1]);
                for (i = 2; i < p.length; i += 2) {
                    g.lineTo(p[i], p[i + 1]);
                }
                g.endFill();
            }
            path(g, p, 1, full ? GOLD : 0xE6E6E6);
        }

        // the undo (d -1) and redo (d 1) arrows
        private static function turn(g:Graphics, x:Number, y:Number, d:int):void {
            var p:Array = [];
            for (var i:int = 0; i <= 8; i++) { // the curve from (-4, 4) by (-5, -3) to (4, -2)
                var t:Number = i / 8;
                var u:Number = 1 - t;
                p.push(x + (u * u * -4 + 2 * u * t * -5 + t * t * 4) * d, y + u * u * 4 + 2 * u * t * -3 + t * t * -2);
            }
            path(g, p, 1.3, 0xE6E6E6);
            path(g, [x + d, y - 5, x + 4.5 * d, y - 2, x + 1.5 * d, y + 1.5], 1.3, 0xE6E6E6);
        }

        private static function dashes(g:Graphics, x:Number, y:Number, w:Number, h:Number, rgb:uint):void {
            for (var a:Number = 0; a < w; a += 6) {
                box(g, x + a, y, Math.min(3, w - a), 1, rgb);
                box(g, x + a, y + h - 1, Math.min(3, w - a), 1, rgb);
            }
            for (a = 0; a < h; a += 6) {
                box(g, x, y + a, 1, Math.min(3, h - a), rgb);
                box(g, x + w - 1, y + a, 1, Math.min(3, h - a), rgb);
            }
        }

        private static function pill(b:Sprite, w:Number, h:Number, on:Boolean):void {
            sized(b, w, h);
            box(b.graphics, 0, 0, w, h, on ? RED : EDGE);
            box(b.graphics, 1, 1, w - 2, h - 2, on ? 0x1A0C0A : 0x060606);
        }

        private static function shine(b:Sprite, k:Number):void {
            b.transform.colorTransform = new ColorTransform(k, k, k, 1);
        }

        // Texts and pictures take no clicks. mouseEnabled is not enough in the client: the click then goes to their
        // parent instead of what lies behind. Outside the client the class is missing, and mouseEnabled does it.
        public static function noHit(o:InteractiveObject, off:Boolean = true):void {
            o.mouseEnabled = !off;
            try {
                Object(getDefinitionByName("scaleform.gfx.InteractiveObjectEx")).setHitTestDisable(o, off);
            } catch (err:Error) {
            }
        }

        // a clickable area; f null: it does nothing
        private static function hit(into:Sprite, x:Number, y:Number, w:Number, h:Number, f:Function):Sprite {
            var b:Sprite = new Sprite();
            b.x = x;
            b.y = y;
            box(b.graphics, 0, 0, w, h, 0, 0);
            b.mouseChildren = false;
            if (f != null) {
                b.buttonMode = true;
                deeds(b, w, h).click = f;
            } else {
                noHit(b);
            }
            into.addChild(b);
            return b;
        }

        // a button of the client's look, 32 high; w 0: as wide as its text; f null: greyed
        private function btn(into:Sprite, s:String, x:Number, y:Number, w:Number, red:Boolean, f:Function, dx:Number = 0):Sprite {
            var b:Sprite = hit(into, x, y, 0, 0, f);
            var t:TextField = null;
            if (s != "") {
                t = txt(b, s, 14, 16, 13.5, red ? 0xFFD9CF : 0xE6E6E6);
                if (w == 0) {
                    w = Math.round(t.textWidth) + 28;
                }
                t.x = (w - t.textWidth) / 2 - 2 + dx;
            }
            skin(b.graphics, red ? "red" : "btn", w, 32);
            var g:Graphics = b.graphics; // the edge, all around: the client's plate alone fades into the black panel
            var edge:uint = red ? 0x8C8274 : 0x4F5A56;
            box(g, 0, 0, w, 1, edge);
            box(g, 0, 31, w, 1, edge);
            box(g, 0, 1, 1, 30, edge);
            box(g, w - 1, 1, 1, 30, edge);
            if (f == null) {
                b.alpha = 0.45;
            } else {
                var a:Object = deeds(b, w, 32);
                a.over = function ():void { shine(b, 1.35); };
                a.out = function ():void { shine(b, 1); };
            }
            return b;
        }

        private function tabText(into:Sprite, x:Number, s:String, on:Boolean, f:Function):Number {
            var b:Sprite = hit(into, x, 204, 0, 0, f);
            var w:Number = txt(b, s, 0, 10, 14, on ? YEL : OFF).textWidth;
            box(b.graphics, 0, 0, w, 23, 0, 0);
            sized(b, w, 23);
            if (on) {
                box(b.graphics, 0, 21, w, 2, RED);
            }
            return w;
        }

        private function sorter(into:Sprite, x:Number, y:Number, w:Number, h:Number, names:Array, now:int, f:Function):void {
            var menu:Sprite = null;
            var b:Sprite = hit(into, x, y, w, h, function ():void {
                if (menu != null) {
                    into.removeChild(menu);
                    menu = null;
                    return;
                }
                menu = new Sprite();
                menu.x = x;
                menu.y = y + h;
                box(menu.graphics, 0, 0, w, names.length * 22 + 2, 0x3A3A36);
                for (var i:int = 0; i < names.length; i++) {
                    var o:Sprite = hit(menu, 1, 1 + i * 22, w - 2, 22, picker(i));
                    box(o.graphics, 0, 0, w - 2, 22, i == now ? 0x1F3A38 : 0x0B0B0B);
                    txt(o, names[i], 6, 11, 12.5, i == now ? TEAL : 0xCFCFCF);
                }
                into.addChild(menu);
            });
            var picker:Function = function (i:int):Function { return function ():void { f(i); }; };
            box(b.graphics, 0, 0, w, h, 0x3A3A36);
            box(b.graphics, 1, 1, w - 2, h - 2, 0x0B0B0B);
            box(b.graphics, w - 18, 0, 18, h, 0x1F3A38);
            tri(b.graphics, w - 9, h / 2, 4, 2, TEAL);
            txt(b, "Sort by: " + names[now], 4, h / 2, 12.5, 0xCFCFCF);
        }

        private static function codeBox(into:Sprite, x:Number, y:Number, w:Number, s:String):void {
            box(into.graphics, x, y, w, 21, EDGE);
            box(into.graphics, x + 1, y + 1, w - 2, 19, 0x020202);
            txt(into, s, x + 6, y + 10.5, 12.5, YEL, "left", w - 12);
        }

        // One line of text, its middle at cy. x: the left end, the middle (center) or the right end. w: the room it has;
        // what doesn't fit ends in dots.
        private static function txt(into:DisplayObjectContainer, s:String, x:Number, cy:Number, size:Number, rgb:uint,
                                    align:String = "left", w:Number = 0):TextField {
            var t:TextField = make(size, rgb);
            t.width = 1000;
            t.height = size * 2;
            t.text = Str.line(s);
            if (w > 0 && t.textWidth > w) {
                while (t.textWidth > w && s.length > 1) {
                    s = s.substr(0, s.length - Math.max(1, int((t.textWidth - w) / size)));
                    t.text = s + "\u2026";
                }
            }
            var tw:Number = t.textWidth;
            t.width = tw + 6;
            t.x = (align == "center" ? x - tw / 2 : align == "right" ? x - tw : x) - 2;
            t.y = cy - t.textHeight / 2 - 2;
            into.addChild(t);
            return t;
        }

        private static function para(into:DisplayObjectContainer, s:String, x:Number, y:Number, w:Number, size:Number, rgb:uint,
                                     leading:int = 0):TextField {
            var t:TextField = make(size, rgb);
            if (leading != 0) {
                var f:TextFormat = t.defaultTextFormat;
                f.leading = leading;
                t.defaultTextFormat = f;
            }
            t.multiline = true;
            t.wordWrap = true;
            t.width = w + 4;
            t.height = 200;
            t.text = s;
            t.height = t.textHeight + 6;
            t.x = x - 2;
            t.y = y;
            into.addChild(t);
            return t;
        }

        // the client's body face is wider and taller than the one the sizes were drawn with
        private static const BODY_SIZE:Number = 0.87;

        private static function make(size:Number, rgb:uint, input:Boolean = false):TextField {
            var t:TextField = new TextField();
            t.embedFonts = true;
            t.defaultTextFormat = new TextFormat("$Body", size * BODY_SIZE, rgb);
            t.selectable = false;
            if (!input) {
                noHit(t);
            }
            return t;
        }

        private function field(into:Sprite, x:Number, y:Number, w:Number, h:Number, size:Number, value:String, hint:String, max:int,
                               f:Function, many:Boolean = false, bare:Boolean = false, rgb:uint = 0xFFFFFF):TextField {
            if (!bare) {
                box(into.graphics, x, y, w, h, EDGE);
                box(into.graphics, x + 1, y + 1, w - 2, h - 2, 0x020202);
            }
            var t:TextField = make(size, rgb, true);
            t.type = TextFieldType.INPUT;
            t.selectable = true;
            t.mouseEnabled = true;
            t.maxChars = max;
            t.multiline = many;
            t.wordWrap = many;
            t.text = "Ag";
            var line:Number = t.textHeight + 4;
            t.text = value;
            t.x = x + (bare ? 0 : 4);
            t.width = w - (bare ? 0 : 8);
            t.y = many ? y + 2 : y + Math.max(0, (h - line) / 2);
            t.height = many ? h - 4 : Math.min(h + 2, line + 2);
            var ph:TextField = txt(into, hint, t.x + 2, many ? y + 4 + line / 2 - 2 : y + h / 2, size, FAINT, "left", w - 12);
            ph.visible = value == "";
            into.addChild(t);
            t.addEventListener(Event.CHANGE, function (e:Event):void {
                ph.visible = t.text == "";
                f(t.text);
            });
            t.addEventListener(FocusEvent.FOCUS_IN, function (e:Event):void {
                if (edit != null && !bare) {
                    snap();
                }
            });
            t.addEventListener(KeyboardEvent.KEY_DOWN, function (e:KeyboardEvent):void { e.stopPropagation(); });
            return t;
        }

        // A texture of the game's. Its Loader comes from the pool, or loads it once.
        private function icon(into:DisplayObjectContainer, path:String, x:Number, y:Number, w:Number, h:Number):void {
            if (path == null || path == "") {
                return;
            }
            var free:Array = pool[path];
            var ld:Loader = null;
            if (free != null && free.length > 0) {
                ld = free.pop();
                want[ld.tabIndex] = [w, h];
                size(ld, w, h);
            } else {
                ld = new Loader();
                ld.name = path;
                ld.contentLoaderInfo.addEventListener(Event.COMPLETE, function (e:Event):void {
                    size(ld, want[ld.tabIndex][0], want[ld.tabIndex][1]);
                    if (!picReady(ld)) {
                        later(ld); // loaded but its size doesn't read yet: try again on the next frames
                    }
                });
                ld.contentLoaderInfo.addEventListener(IOErrorEvent.IO_ERROR, function (e:Event):void {});
                ld.tabIndex = want.length;
                want.push([w, h]);
                try {
                    ld.load(new URLRequest("img://" + path));
                } catch (err:Error) {
                }
            }
            want[ld.tabIndex] = [w, h];
            noHit(ld);
            ld.x = x;
            ld.y = y;
            into.addChild(ld);
        }

        private var want:Array = []; // a Loader's number (its tabIndex) -> the size it is drawn at

        // Sizes from the picture's own size: the client can report a picture as loaded while its size still reads 0
        // (a texture no other screen has loaded yet, such as a spell's), and setting the width then does nothing, so
        // only its dark top left corner shows. A spell picture is 256 x 256 (all 12 in UI_Icons.snap): scaled from that
        // until its size reads.
        private static function size(ld:Loader, w:Number, h:Number):void {
            var c:DisplayObject = null;
            try {
                c = ld.content;
            } catch (err:Error) {
            }
            if (c != null && c.width > 0 && c.height > 0) {
                ld.scaleX = w / c.width;
                ld.scaleY = h / c.height;
            } else if (ld.name.indexOf("/Spell_") >= 0) {
                ld.scaleX = w / 256;
                ld.scaleY = h / 256;
            }
        }

        private static function picReady(ld:Loader):Boolean {
            try {
                return ld.content != null && ld.content.width > 0;
            } catch (err:Error) {
            }
            return false;
        }

        private function later(ld:Loader):void {
            var tries:int = 0;
            var again:Function = function (e:Event):void {
                if (picReady(ld) || ++tries > 120) {
                    ld.removeEventListener(Event.ENTER_FRAME, again);
                    size(ld, want[ld.tabIndex][0], want[ld.tabIndex][1]);
                }
            };
            ld.addEventListener(Event.ENTER_FRAME, again);
        }

        // an item's picture in its tier's frame; the sprite's 0,0 is inside the frame
        private function tile(it:Object, s:Number, edge:Number = 2, pad:Number = 2):Sprite {
            var b:Sprite = new Sprite();
            var w:Number = s + 2 * pad;
            box(b.graphics, -edge - 1, -edge - 1, w + 2 * edge + 2, w + 2 * edge + 2, 0);
            box(b.graphics, -edge, -edge, w + 2 * edge, w + 2 * edge, it != null && FRAME[it.kind] != null ? FRAME[it.kind] : EDGE);
            box(b.graphics, 0, 0, w, w, 0);
            if (it != null) {
                icon(b, it.icon, pad, pad, s, s);
            }
            return b;
        }

        // a layer over a tile's picture
        private static function top(b:Sprite):Sprite {
            var t:Sprite = b.getChildByName("top") as Sprite;
            if (t == null) {
                t = new Sprite();
                t.name = "top";
                b.addChild(t);
            }
            return t;
        }

        // how many of the item, in the icon's lower right corner as the game shows a stack
        private static function times(b:Sprite, n:int):void {
            if (n < 2) {
                return;
            }
            var t:TextField = txt(b, "x" + n, 31, 27, 10, 0xFFFFFF, "right");
            var g:Graphics = top(b).graphics;
            box(g, 28 - t.textWidth, 20, t.textWidth + 6, 14, 0x575D4F);
            box(g, 29 - t.textWidth, 21, t.textWidth + 4, 12, 0);
            b.addChild(t);
        }

        private function skillIcon(into:Sprite, k:String, x:Number, y:Number, s:Number, rgb:uint):void {
            box(into.graphics, x - 2, y - 2, s + 4, s + 4, 0);
            box(into.graphics, x - 1, y - 1, s + 2, s + 2, rgb);
            box(into.graphics, x, y, s, s, 0);
            icon(into, skillIcons[k], x, y, s, s);
        }

        private function skillBox(into:Sprite, k:String, x:Number, y:Number):void {
            skillIcon(into, "", x, y, 34, 0x6D5A2E);
            icon(into, skillIcons[k], x + 2, y + 2, 30, 30);
        }

        private function spellIcon(into:Sprite, name:String, x:Number, y:Number, s:Number, rgb:uint = 0x3A3A36):void {
            box(into.graphics, x - 2, y - 2, s + 4, s + 4, rgb);
            box(into.graphics, x - 1, y - 1, s + 2, s + 2, 0);
            if (byName[name] != null) {
                icon(into, byName[name].icon, x, y, s, s);
            }
        }

        // ---- scroll areas: the content sprite is returned, scrollEnd tells how high it is ----

        private function scroller(into:Sprite, id:String, x:Number, y:Number, w:Number, h:Number):Sprite {
            var area:Sprite = new Sprite();
            area.x = x;
            area.y = y;
            area.name = id;
            box(area.graphics, 0, 0, w, h, 0, 0);
            var m:Sprite = new Sprite();
            noHit(m);
            box(m.graphics, -3, 0, w + 3, h, 0);
            var c:Sprite = new Sprite();
            area.addChild(c);
            area.addChild(m);
            c.mask = m;
            scrolls[area] = {w: w, h: h, go: null};
            into.addChild(area);
            return c;
        }

        private function scrollEnd(c:Sprite, total:Number):void {
            var area:Sprite = c.parent as Sprite;
            var w:Number = scrolls[area].w;
            var h:Number = scrolls[area].h;
            var most:Number = Math.max(0, total - h);
            var id:String = area.name;
            if (most <= 0) {
                at[id] = 0;
                return;
            }
            var bar:Sprite = new Sprite();
            bar.x = w - 7;
            area.addChild(bar);
            box(bar.graphics, 0, 0, 7, h, 0x050505);
            var room:Number = h - 14; // between the bar's two arrows
            var th:Number = Math.max(24, room * h / total);
            var thumb:Sprite = new Sprite();
            box(thumb.graphics, 1, 0, 5, th, 0x2A2A2A);
            bar.addChild(thumb);
            tri(bar.graphics, 3.5, 3, 2, 0, 0x2A2A2A);
            tri(bar.graphics, 3.5, h - 3, 2, 2, 0x2A2A2A);
            var go:Function = function (v:Number):void {
                at[id] = Math.max(0, Math.min(most, v));
                c.y = -at[id];
                thumb.y = 7 + at[id] / most * (room - th);
            };
            go(Number(at[id]) || 0);
            scrolls[area].go = go;
            deeds(bar, 11, h, -2).down = function ():void {
                var grab:Number = bar.mouseY >= thumb.y && bar.mouseY <= thumb.y + th ? bar.mouseY - thumb.y : th / 2;
                pull = function ():void { go((bar.mouseY - 7 - grab) / (room - th) * most); };
                pull();
            };
        }

        // empties a sprite; its pictures go back to the pool
        private function clear(s:DisplayObjectContainer):void {
            if (s is Sprite) {
                (s as Sprite).graphics.clear();
            }
            while (s.numChildren > 0) {
                var c:DisplayObject = s.getChildAt(0);
                s.removeChildAt(0);
                delete acts[c];
                delete scrolls[c];
                if (c is Loader) {
                    if (pool[c.name] == null) {
                        pool[c.name] = [];
                    }
                    pool[c.name].push(c);
                } else if (c is DisplayObjectContainer && c != toast) {
                    clear(c as DisplayObjectContainer);
                }
            }
        }

        private static function commas(n:int):String {
            var s:String = String(n);
            for (var i:int = s.length - 3; i > 0; i -= 3) { // not with replace: the client writes its "$1" out as it is
                s = s.substr(0, i) + "," + s.substr(i);
            }
            return s;
        }

        private static function trim(s:Object):String {
            return Str.trim(String(s == null ? "" : s));
        }

        private static function cut(s:String, n:int):String {
            s = Str.swap(Str.swap(Str.line(s), "<", " "), ">", " ");
            return s.length > n ? s.substr(0, n) : s;
        }
    }
}

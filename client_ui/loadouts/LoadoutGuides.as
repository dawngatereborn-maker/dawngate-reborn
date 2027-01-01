// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 the OpenDawngateServer contributors.
//
// The Guides tab of the Loadouts screen (UI/Scaleform/Battlegrounds/Perks.gfx), beside Spiritstones and Sparks: a list of
// every Shaper on the left, the picked one's guides on the right. The guides are the Collection's (GuideBoard, with its
// Loadouts places), from the same server calls, so a guide saved here is there too.
//
// Everything is placed as in the mock-up of 2026-12-31, which is drawn over the client at 1920 x 1080: PX is one of its
// pixels in this movie's units, LEFT and TOP the movie's own corner in them (measured on a picture of the live screen).
//
// The screen's own parts stay what they are while Guides is on. They are only not shown, so stones that aren't saved yet
// are still there on the way back. The way back is a click on one of the game's two tabs: its own handler sets the list
// up, and we see by the tab's `selected` that it ran. Shaper select shows this movie too (ext.isShaperSelect): no tab there.
package {
    import com.adobe.serialization.json.JSON;
    import flash.display.DisplayObject;
    import flash.display.DisplayObjectContainer;
    import flash.display.Graphics;
    import flash.display.Loader;
    import flash.display.MovieClip;
    import flash.display.Sprite;
    import flash.display.Stage;
    import flash.events.Event;
    import flash.events.FocusEvent;
    import flash.events.IOErrorEvent;
    import flash.events.KeyboardEvent;
    import flash.events.MouseEvent;
    import flash.external.ExternalInterface;
    import flash.geom.ColorTransform;
    import flash.net.SharedObject;
    import flash.net.URLLoader;
    import flash.net.URLRequest;
    import flash.text.TextField;
    import flash.text.TextFieldType;
    import flash.text.TextFormat;
    import flash.utils.getDefinitionByName;
    import flash.utils.getQualifiedClassName;
    import opendawngate.GuideBoard;
    import opendawngate.ServerChannel;

    public class LoadoutGuides extends MovieClip {
        private static const PX:Number = 1366 / 1920;
        private static const LEFT:Number = 14.06;
        private static const TOP:Number = 219.27;
        private static const BOARD:Number = 1.31868;   // the board's unit in the mock-up's pixels
        private static const EDIT_X:Number = 3;        // the editor is that much further right, in the board's units
        private static const TAB_LABEL:String = "Guides";
        private static const TABS:Array = [[9, 105.5], [116.5, 95], [213.5, 98]]; // place and width, in the movie's units
        private static const DATA_FILE:String = "Collection/dgitems.json";
        private static const MEMORY:String = "dg_loadout_guides";
        private static const ABILITIES:Array = ["P", "Q", "W", "E", "R"];
        private static const LOOK_EVERY:int = 15;
        private static const LOADS:int = 3;            // pictures asked for in a frame
        // the game's parts the tab takes the place of; the last three are set by the game's own tab click
        private static const PARTS:Array = ["mcPerksWindow", "mcPerksGrid", "mcSummaryWindow", "mcSummary",
            "mcSummaryScrollBar", "mcLoadoutField", "mcLoadoutList", "mcSaveBtn", "mcEraseBtn", "mcUndoBtn", "mcRedoBtn",
            "mcCb0", "mcTopHeader", "mcBotHeader"];
        private static const SET_BY_GAME:int = 11;

        // The Shaper list, in the mock-up's pixels.
        private static const LIST_X:Number = 28;
        private static const LIST_Y:Number = 278;
        private static const LIST_W:Number = 640;
        private static const LIST_H:Number = 744;
        private static const FIND_H:Number = 42;
        private static const COLUMNS:int = 6;
        private static const CELL_W:Number = 598 / 6;  // 640 less 6 at each side and 5 gaps of 6
        private static const STEP_X:Number = CELL_W + 6;
        private static const CELL_H:Number = 111;
        private static const STEP_Y:Number = 115;
        private static const FACE:Number = 86;
        private static const BODY_SIZE:Number = 0.87;  // the client's body face against the mock-up's (GuideBoard)

        // The name players know, the PlayerClass short name (the server's), and where its pictures differ from
        // Heroes/<short name>/: the folder, the portrait's name, the ability pictures' name. From the game's Noun data and
        // the archives' own lists; the client finds a picture whatever its case.
        private static const SHAPERS:Array = [["Amarynth", "TidalQueen"], ["Ashabel", "Dancer"], ["Basko", "Enforcer"],
            ["Cerulean", "Warden"], ["Desecrator", "Desecrator"], ["Dibs", "Dreamer"], ["Faris", "Golem"],
            ["Fenmore", "Alpha"], ["Flin", "HuTank"], ["Freia", "Survivor"], ["Kahgen", "Raider"], ["Kel", "Shepherd"],
            ["Kensu", "Savage"], ["Kindra", "ShadowAssassin"], ["King of Masks", "KingOfMasks"], ["Lillin", "Planeswalker"],
            ["Marah", "Druid"], ["Mikella", "MerchantPrincess", "MerchantPrincess", "merchant_Princess", "merchantPrincess"],
            ["Mina", "Doll"], ["Moya", "Otter"], ["Nissa", "HighHuntress"], ["Petrus", "Artificer"], ["Raina", "Guardian"],
            ["Renzo", "Sculptor"], ["Rezen", "Weaver"], ["Ronan", "Outlaw"], ["Sakari", "SnowQueen"],
            ["Salous", "Penitent", "SalousThePenitent", "Penitent", "salousThePenitent"], ["Tess", "SkyCaptain"],
            ["Varion", "Gunman"], ["Vex", "Creature"], ["Viridian", "DeepOne"], ["Viyana", "BloodMage"],
            ["Voluc", "WarlockKnight"], ["Zalgus", "LoreMaster"], ["Zeri", "Artist", "Artist", "Artist", "artistMaster"]];

        private static var last:int = -1;       // the Shaper picked last, also for the next time this movie is made

        private var tick:int = 0;
        private var perks:Object = null;        // the screen: the movie's own root
        private var failed:Boolean = false;     // this screen stays without the tab
        private var tab:Object = null;          // our button, of the game's tab class
        private var on:Boolean = false;
        private var hidden:Object = {};         // the game's parts we hide, by name
        private var codeBar:Array = [];         // what LoadoutShare shows, hidden too
        private var channel:ServerChannel = new ServerChannel();
        private var channelUp:Boolean = false;
        private var board:GuideBoard = null;
        private var layer:Sprite = new Sprite(); // the board's two parts, in its units
        private var asleep:Boolean = false;     // the layer takes no clicks: the pointer is beside the board
        private var keys:Stage = null;
        private var missed:Object = null;       // a tab of the game's clicked while Guides is on
        private var missedAt:int = 0;
        private var away:Boolean = false;       // another screen is in front

        private var list:Sprite = null;         // the Shaper list, in the mock-up's pixels
        private var find:TextField = null;
        private var typing:Boolean = false;    // the search line has the cursor
        private var hint:TextField = null;
        private var none:TextField = null;
        private var cells:Array = [];           // one per Shaper: {box, face, name, at: its place in the list or -1}
        private var order:Array = [];           // the cells shown, in order
        private var toLoad:int = 0;
        private var shaper:int = -1;
        private var over:int = -1;
        private var down:int = -1;

        public function LoadoutGuides() {
            addEventListener(Event.ENTER_FRAME, onFrame, false, 0, false);
            addEventListener(Event.REMOVED_FROM_STAGE, onGone, false, 0, false);
        }

        // ---- the screen ----

        private function onFrame(e:Event):void {
            tick++;
            if (failed) {
                return;
            }
            try {
                if (tab == null) {
                    if (tick % 3 == 0) {
                        addTab();
                    }
                    return;
                }
                if (on) {
                    keep();
                } else if (tick % LOOK_EVERY == 0) {
                    sizeTabs();
                }
            } catch (err:Error) {
                say("LoadoutGuides: " + err.message);
                failed = true;
                drop();
            }
        }

        private function onGone(e:Event):void {
            drop();
            failed = true;
            removeEventListener(Event.ENTER_FRAME, onFrame);
        }

        // once the game has the screen up (ext is set) and its two tabs are there
        private function addTab():void {
            var r:Object = root;
            if (r == null || stage == null || r["ext"] == null || r["mcGemsToggle"] == null || r["mcShapesToggle"] == null) {
                return;
            }
            if (r["ext"]["isShaperSelect"] === true) {
                failed = true;
                return;
            }
            perks = r;
            var like:Object = r["mcShapesToggle"];
            var T:Class = like.constructor as Class;
            var b:Object = new T();
            if (!("addClick" in b) || b.numChildren == 0) {
                throw new Error("the tab class made an empty clip");
            }
            b.name = "dgGuidesTab";
            b.mIePress = 0; // the game's tabs make no sound of their own either
            b.mIeRelease = 0;
            b.label = TAB_LABEL;
            b.selected = false;
            b.focusable = false;
            b.y = like.y;
            r.addChildAt(b as DisplayObject, r.getChildIndex(r["mcGemsToggle"]) + 1);
            tab = b;
            sizeTabs();
            b.validateNow();
            b.addClick(onTab);
        }

        // three tabs in the room of two
        private function sizeTabs():void {
            var h:Number = tabHeight();
            var all:Array = [perks["mcShapesToggle"], perks["mcGemsToggle"], tab];
            for (var i:int = 0; i < 3; i++) {
                if (Math.abs(all[i].x - TABS[i][0]) > 0.1) {
                    all[i].x = TABS[i][0];
                }
                if (Math.abs(all[i].width - TABS[i][1]) > 0.5) {
                    all[i].setSize(TABS[i][1], h);
                }
            }
        }

        private var tall:Number = 0;

        private function tabHeight():Number {
            if (!(tall > 10)) {
                tall = perks["mcShapesToggle"].height; // before any setSize: it shows in height only later
            }
            return tall > 10 ? tall : 33;
        }

        // ---- on and off ----

        private function onTab(e:Event):void {
            if (on || failed) {
                return;
            }
            try {
                open();
            } catch (err:Error) {
                say("LoadoutGuides open: " + err.message);
                failed = true;
                drop();
            }
        }

        private function open():void {
            on = true;
            perks["mcShapesToggle"].selected = false;
            perks["mcGemsToggle"].selected = false;
            tab.selected = true;
            hide();
            rotate(false);
            if (board == null) {
                makeBoard();
            }
            makeList();
            channelOn();
            (perks as DisplayObjectContainer).addChild(list);
            (perks as DisplayObjectContainer).addChild(layer);
            keys = stage;
            keys.addEventListener(KeyboardEvent.KEY_DOWN, onKey);
            keys.addEventListener(MouseEvent.MOUSE_UP, onStageUp, false, 0, true);
            if (shaper < 0) {
                choose(remembered());
            } else {
                mark();
                place();
                board.ask();
                board.draw();
            }
        }

        // The game's tab was clicked and its handler has set the list up. A guide in the editor is still there when the
        // tab is opened again.
        private function leave():void {
            if (!on) {
                return;
            }
            on = false;
            try {
                tab.selected = false;
            } catch (err:Error) {
            }
            over = down = -1;
            missed = null;
            if (keys != null) {
                keys.removeEventListener(KeyboardEvent.KEY_DOWN, onKey);
                keys.removeEventListener(MouseEvent.MOUSE_UP, onStageUp);
                keys = null;
            }
            board.rest();
            off(layer);
            off(list);
            channelOff();
            rotate(true);
            show();
        }

        private static function off(o:DisplayObject):void {
            if (o != null && o.parent != null) {
                o.parent.removeChild(o);
            }
        }

        // the screen goes, or something of it isn't as expected: nothing of ours stays
        private function drop():void {
            try {
                leave();
                if (board != null) {
                    board.fresh();
                }
                forgetFaces();
                if (tab != null) {
                    tab.removeClick(onTab);
                    off(tab as DisplayObject);
                }
            } catch (err:Error) { // the game took the screen apart first
            }
            channelOff();
            tab = null;
        }

        // each frame while Guides is on
        private function keep():void {
            if (perks["mcShapesToggle"].selected || perks["mcGemsToggle"].selected) {
                leave();
                return;
            }
            if (tick % LOOK_EVERY == 0) {
                look();
                sizeTabs();
            }
            if (away) {
                return;
            }
            hide(); // the game shows some of them again when its data changes
            board.frame();
            var out:Boolean = !board.covers(layer.mouseX, layer.mouseY);
            if (out != asleep) { // off the board every click is the list's or the game's
                asleep = out;
                layer.mouseChildren = !out;
                GuideBoard.noHit(layer, out);
            }
            loadFaces();
            hoverFace();
            if (missed != null && tick >= missedAt) {
                giveClick();
            }
        }

        // Another screen in front: no connection, and the pictures go, because the client can drop a texture that only our
        // Loaders hold. They load anew on the way back.
        private function look():void {
            var now:Boolean = stage == null;
            for (var o:DisplayObject = perks as DisplayObject; !now && o != null; o = o.parent) {
                now = !o.visible;
            }
            if (now == away) {
                return;
            }
            away = now;
            if (away) {
                board.rest();
                board.fresh();
                forgetFaces();
                channelOff();
            } else {
                toLoad = 0;
                channelOn();
                board.draw();
            }
        }

        // ---- the game's own parts ----

        private function hide():void {
            for each (var n:String in PARTS) {
                var o:DisplayObject = perks[n] as DisplayObject;
                if (o != null && o.visible) {
                    hidden[n] = true;
                    o.visible = false;
                }
            }
            // The code bar's clip itself stays visible: LoadoutShare takes that for the screen coming up, and would look for
            // pages to load over the stones. What it shows is hidden instead.
            var r:DisplayObjectContainer = perks as DisplayObjectContainer;
            for (var i:int = 0; codeBar.length == 0 && i < r.numChildren; i++) {
                var c:DisplayObjectContainer = r.getChildAt(i) as DisplayObjectContainer;
                if (c != null && getQualifiedClassName(c) == "LoadoutShare") {
                    for (var k:int = 0; k < c.numChildren; k++) {
                        if (c.getChildAt(k).visible) {
                            codeBar.push(c.getChildAt(k));
                            c.getChildAt(k).visible = false;
                        }
                    }
                }
            }
        }

        private function show():void {
            for (var i:int = 0; i < PARTS.length; i++) {
                if (hidden[PARTS[i]] && i < SET_BY_GAME) {
                    try {
                        perks[PARTS[i]].visible = true;
                    } catch (err:Error) {
                    }
                }
            }
            hidden = {};
            for each (var o:DisplayObject in codeBar) {
                o.visible = true;
            }
            codeBar = [];
        }

        // the board's own keys turn the stones
        private function rotate(yes:Boolean):void {
            try {
                perks["mcPerksGrid"].SetKeyboardRotationEnabled(yes);
            } catch (err:Error) {
            }
        }

        private function onKey(e:KeyboardEvent):void {
            if (!away && board.key(e)) {
                e.stopPropagation();
            }
        }

        // A click on one of the game's tabs while Guides is on. The client has been seen to pass the game's tabs nothing
        // beside a board of ours (CollectionGuides), so if we are still on a few frames later the tab gets it from here.
        private function onStageUp(e:MouseEvent):void {
            if (away || board.editing) {
                return;
            }
            for each (var n:String in ["mcShapesToggle", "mcGemsToggle"]) {
                var t:Object = perks[n];
                if (t != null && t.mouseX >= 0 && t.mouseY >= 0 && t.mouseX * t.scaleX < t.width && t.mouseY * t.scaleY < t.height) {
                    missed = t;
                    missedAt = tick + 6;
                }
            }
        }

        private function giveClick():void {
            var t:Object = missed;
            missed = null;
            var Click:Class = getDefinitionByName("scaleform.clik.events.ButtonEvent") as Class;
            t.dispatchEvent(new Click("buttonClick") as Event);
        }

        // ---- the board ----

        private function makeBoard():void {
            var codec:Class = com.adobe.serialization.json.JSON; // ServerChannel finds it by its name
            board = new GuideBoard(channel.call);
            board.loadouts = true;
            board.onMode = function (editing:Boolean):void { place(); };
            layer.addChild(board.left);
            layer.addChild(board.right);
            layer.scaleX = layer.scaleY = BOARD * PX;
            layer.y = -TOP * PX;
            channel.on("hello", function (d:Object):void { board.ask(); });
            for each (var ev:String in ["list", "guide", "draft", "saved", "votes", "pinned", "code", "error"]) {
                channel.on("guides." + ev, teller("guides." + ev));
            }
            var ld:URLLoader = new URLLoader();
            ld.addEventListener(Event.COMPLETE, function (e:Event):void {
                try {
                    board.parse(String(ld.data));
                    if (on && !away) {
                        board.draw();
                    }
                } catch (err:Error) {
                    say("LoadoutGuides items: " + err.message);
                }
            });
            ld.addEventListener(IOErrorEvent.IO_ERROR, function (e:Event):void {});
            ld.load(new URLRequest(DATA_FILE));
        }

        private function teller(ev:String):Function {
            return function (d:Object):void {
                try {
                    board.on(ev, d);
                } catch (err:Error) {
                    say("LoadoutGuides " + ev + ": " + err.message);
                }
            };
        }

        // the editor lies over the whole screen, the tabs too; a guide's page leaves the Shaper list beside it
        private function place():void {
            layer.x = ((board.editing ? EDIT_X * BOARD : 0) - LEFT) * PX;
            if (list != null) {
                list.visible = !board.editing;
            }
        }

        private function channelOn():void {
            var me:String = localName();
            if (me != "" && !channelUp) {
                channelUp = true;
                channel.open(me);
            }
        }

        private function channelOff():void {
            if (channelUp) {
                channelUp = false;
                channel.close();
            }
        }

        // ---- the Shaper list ----

        private function makeList():void {
            if (list != null) {
                return;
            }
            list = new Sprite();
            list.scaleX = list.scaleY = PX;
            list.x = (LIST_X - LEFT) * PX;
            list.y = (LIST_Y - TOP) * PX;
            var g:Graphics = list.graphics;
            box(g, 0, 0, LIST_W, LIST_H, 0x080808);
            box(g, 0, 0, LIST_W, FIND_H, 0x14120F);
            glass(g, 14, 11);
            hint = label(list, "Search Shapers...", 21, 0x8D8D89);
            hint.x = 44 - 2;
            hint.y = FIND_H / 2 - hint.textHeight / 2 - 2;
            find = label(list, "Ag", 21, 0xEEEEEE);
            find.type = TextFieldType.INPUT;
            find.selectable = true;
            GuideBoard.noHit(find, false);
            find.maxChars = 24;
            find.x = 44 - 2;
            find.y = hint.y;
            find.width = LIST_W - 44 - 12;
            find.height = find.textHeight + 6;
            find.text = "";
            find.addEventListener(FocusEvent.FOCUS_IN, function (e:Event):void { typing = true; });
            find.addEventListener(FocusEvent.FOCUS_OUT, function (e:Event):void { typing = false; });
            find.addEventListener(Event.CHANGE, function (e:Event):void {
                hint.visible = find.text == "";
                sift();
            });
            find.addEventListener(KeyboardEvent.KEY_DOWN, function (e:KeyboardEvent):void { e.stopPropagation(); });
            none = label(list, "No Shaper with that name.", 20, 0x9F9F9F);
            none.x = 6 + 16 - 2;
            none.y = FIND_H + 8 + 16 + 14 - none.textHeight / 2 - 2;
            none.visible = false;
            for (var i:int = 0; i < SHAPERS.length; i++) {
                var b:Sprite = new Sprite();
                b.mouseEnabled = b.mouseChildren = false;
                GuideBoard.noHit(b);
                var t:TextField = label(b, SHAPERS[i][0], 17, 0xB4B4B0);
                t.x = (CELL_W - t.textWidth) / 2 - 2;
                t.y = 2 + FACE + 3 + 10 - t.textHeight / 2 - 2;
                list.addChild(b);
                cells.push({box: b, face: null, name: t, at: i, look: -1});
            }
            list.addEventListener(MouseEvent.MOUSE_DOWN, function (e:MouseEvent):void { down = faceAt(); });
            list.addEventListener(MouseEvent.MOUSE_UP, onListUp);
            sift();
        }

        // a magnifying glass of filled shapes, 20 x 20: the client draws no lines
        private static function glass(g:Graphics, x:Number, y:Number):void {
            g.beginFill(0x9A9A96);
            g.drawCircle(x + 8, y + 8, 7);
            g.drawCircle(x + 8, y + 8, 5);
            g.endFill();
            g.beginFill(0x9A9A96);
            g.moveTo(x + 11.8, y + 13.2);
            g.lineTo(x + 13.2, y + 11.8);
            g.lineTo(x + 18.7, y + 17.3);
            g.lineTo(x + 17.3, y + 18.7);
            g.lineTo(x + 11.8, y + 13.2);
            g.endFill();
        }

        private static function box(g:Graphics, x:Number, y:Number, w:Number, h:Number, rgb:uint):void {
            g.beginFill(rgb);
            g.drawRect(x, y, w, h);
            g.endFill();
        }

        private static function label(into:Sprite, s:String, size:Number, rgb:uint):TextField {
            var t:TextField = new TextField();
            t.embedFonts = true;
            t.defaultTextFormat = new TextFormat("$Body", size * BODY_SIZE, rgb);
            t.selectable = false;
            GuideBoard.noHit(t);
            t.width = LIST_W;
            t.height = size * 2;
            t.text = s;
            t.width = t.textWidth + 6;
            into.addChild(t);
            return t;
        }

        // the Shapers whose name has the searched letters, closed up from the first place on
        private function sift():void {
            var q:String = find.text.toLowerCase();
            order = [];
            for (var i:int = 0; i < cells.length; i++) {
                var c:Object = cells[i];
                var yes:Boolean = String(SHAPERS[i][0]).toLowerCase().indexOf(q) >= 0;
                c.at = yes ? order.length : -1;
                c.box.visible = yes;
                if (yes) {
                    c.box.x = 6 + (c.at % COLUMNS) * STEP_X;
                    c.box.y = FIND_H + 8 + int(c.at / COLUMNS) * STEP_Y;
                    order.push(i);
                }
            }
            none.visible = order.length == 0;
        }

        // the Shaper under the pointer, -1 for none
        private function faceAt():int {
            var x:Number = list.mouseX - 6;
            var y:Number = list.mouseY - FIND_H - 8;
            var i:int = int(x / STEP_X);
            var j:int = int(y / STEP_Y);
            if (!list.visible || x < 0 || y < 0 || i >= COLUMNS || x - i * STEP_X > CELL_W || y - j * STEP_Y > CELL_H) {
                return -1;
            }
            return j * COLUMNS + i < order.length ? order[j * COLUMNS + i] : -1;
        }

        private function onListUp(e:MouseEvent):void {
            var i:int = faceAt();
            if (i >= 0 && i == down) {
                choose(i);
            } else if (i < 0 && list.mouseY >= 0 && list.mouseY < FIND_H && !typing) { // never read stage.focus: it can crash the client
                stage.focus = find; // the search line is the field from end to end
                find.setSelection(find.length, find.length);
            }
            down = -1;
        }

        private function hoverFace():void {
            var i:int = faceAt();
            if (i != over) {
                over = i;
                mark();
            }
        }

        private function choose(i:int):void {
            if (i != shaper) {
                shaper = i;
                last = i;
                remember();
            }
            place();
            mark();
            board.setShaper(SHAPERS[i][0], SHAPERS[i][1], abilityIcons(i));
            board.draw();
        }

        // the frames and the names' colours: the picked one, the one under the pointer
        private function mark():void {
            for (var i:int = 0; i < cells.length; i++) {
                var c:Object = cells[i];
                var how:int = i == shaper ? (i == over ? 3 : 2) : i == over ? 1 : 0;
                if (c.look == how) {
                    continue;
                }
                c.look = how;
                var x:Number = (CELL_W - FACE) / 2;
                var w:Number = how >= 2 ? 3 : 2;
                var g:Graphics = c.box.graphics;
                g.clear();
                box(g, x - w, 2 - w, FACE + 2 * w, FACE + 2 * w, how >= 2 ? 0xE7502E : 0x3A3A36);
                box(g, x - 1, 1, FACE + 2, FACE + 2, 0);
                c.name.textColor = how >= 2 ? 0xE0E3A0 : how == 1 ? 0xFFFFFF : 0xB4B4B0;
                shine(c);
            }
        }

        private static function shine(c:Object):void {
            if (c.face != null) {
                var k:Number = c.look == 1 || c.look == 3 ? 1.2 : 1;
                c.face.transform.colorTransform = new ColorTransform(k, k, k);
            }
        }

        // a few pictures a frame, so opening the tab doesn't stop the client
        private function loadFaces():void {
            for (var n:int = 0; n < LOADS && toLoad < cells.length; n++) {
                loadFace(cells[toLoad], path(toLoad, "default/ui/Textures/", 3, "_portrait.dds"));
                toLoad++;
            }
        }

        private function loadFace(c:Object, file:String):void {
            var ld:Loader = new Loader();
            var tries:int = 0;
            GuideBoard.noHit(ld);
            ld.x = (CELL_W - FACE) / 2;
            ld.y = 2;
            ld.visible = false;
            // a picture can be reported as loaded while its size still reads 0: look again on the next frames
            var fit:Function = function (e:Event):void {
                var d:DisplayObject = null;
                try {
                    d = ld.content;
                } catch (err:Error) {
                }
                if (d != null && d.width > 0 && d.height > 0) {
                    ld.scaleX = FACE / d.width;
                    ld.scaleY = FACE / d.height;
                    ld.visible = true;
                } else if (++tries < 120) {
                    return;
                }
                ld.removeEventListener(Event.ENTER_FRAME, fit);
            };
            ld.contentLoaderInfo.addEventListener(Event.COMPLETE, function (e:Event):void {
                ld.addEventListener(Event.ENTER_FRAME, fit);
                fit(null);
            });
            ld.contentLoaderInfo.addEventListener(IOErrorEvent.IO_ERROR, function (e:Event):void {});
            c.face = ld;
            c.box.addChild(ld);
            shine(c);
            try {
                ld.load(new URLRequest("img://" + file));
            } catch (err:Error) {
            }
        }

        private function forgetFaces():void {
            for each (var c:Object in cells) {
                if (c.face != null) {
                    off(c.face);
                    try {
                        c.face.unload();
                    } catch (err:Error) {
                    }
                    c.face = null;
                }
            }
            toLoad = 0;
        }

        // a picture of Shaper i: part 3 is its portrait's name, 4 its ability pictures'
        private static function path(i:int, folder:String, part:int, end:String):String {
            var s:Array = SHAPERS[i];
            return "Heroes/" + (s.length > 2 ? s[2] : s[1]) + "/" + folder + (s.length > 2 ? s[part] : s[1]) + end;
        }

        private static function abilityIcons(i:int):Object {
            var out:Object = {};
            for each (var k:String in ABILITIES) {
                out[k] = path(i, "shared/ui/textures/", 4, "_" + k.toLowerCase() + "_active_full.dds");
            }
            return out;
        }

        // ---- the Shaper picked last ----

        private function remembered():int {
            if (last >= 0) {
                return last;
            }
            try {
                var id:String = String(SharedObject.getLocal(MEMORY, "/").data.shaper);
                for (var i:int = 0; i < SHAPERS.length; i++) {
                    if (SHAPERS[i][1] == id) {
                        return i;
                    }
                }
            } catch (err:Error) {
            }
            return 0;
        }

        private function remember():void {
            try {
                var so:SharedObject = SharedObject.getLocal(MEMORY, "/");
                so.data.shaper = SHAPERS[shaper][1];
                so.flush();
            } catch (err:Error) {
            }
        }

        // ---- the player ----

        private static function localName():String {
            try {
                var u:Object = ExternalInterface.call("MaxisChat.GetLocalUser");
                if (u != null && u.m_persona is String && persona(String(u.m_persona))) {
                    return String(u.m_persona);
                }
            } catch (err:Error) {
            }
            return "";
        }

        private static function persona(s:String):Boolean {
            if (s.length < 1 || s.length > 64) {
                return false;
            }
            for (var i:int = 0; i < s.length; i++) {
                var c:Number = s.charCodeAt(i);
                if (!(c >= 48 && c <= 57 || c >= 65 && c <= 90 || c >= 97 && c <= 122 || c == 95 || c == 45)) {
                    return false;
                }
            }
            return true;
        }

        private static function say(s:String):void {
            try {
                ExternalInterface.call("Assert", s.substr(0, 160));
            } catch (err:Error) {
            }
        }
    }
}

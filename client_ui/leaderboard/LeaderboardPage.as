// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 the OpenDawngateServer contributors.
//
// The Leaderboard page: the server's page common/leaderboard.html (the ranking with each player's most played Shapers, and
// a panel with their last matches) in the main menu's Leaderboard screen, in the place of the game's own header and list.
//
// It works as ProfilePage does: while the screen shows, one of the game's own web views (maxis.WebView) lies over the
// screen's area, at the area's size in window pixels. The screen's own parts, LeaderboardRating's tabs among them, are
// hidden, never removed, and come back when the page can't be used: no web view, the page missing (an older server or
// launcher), a failed load, or no answer in GIVE_UP frames. Until the page answers they stay as they are; once the page has
// worked in this run they are hidden from the screen's first frame.
//
// dgAsk() in the page answers "<state>|<order>": "profile <name>" opens that player's Profile as the chat's menu does,
// "match <id> <name>" the same with that match open (ProfilePage.match), whose Back calls back() here: the screen opens again
// as it was left, by what the page said of itself before (dgKeep), "menu <name>" shows the game's own player menu of
// that row, "rank on" and "rank off" show and hide the player's own rank (RankBadge.choose), and "mode <id>" tells the list underneath which game type the page shows, by a press of LeaderboardRating's own
// tab, so that the menu finds its row. The class opens no UI channel connection.
//
// Off switch: dgweb.json (the web root's file, Battlegrounds/) with a line "leaderboard<TAB>off".
package {
    import flash.display.DisplayObject;
    import flash.display.DisplayObjectContainer;
    import flash.display.MovieClip;
    import flash.display.Sprite;
    import flash.events.Event;
    import flash.events.IOErrorEvent;
    import flash.events.MouseEvent;
    import flash.external.ExternalInterface;
    import flash.geom.Point;
    import flash.geom.Rectangle;
    import flash.net.URLLoader;
    import flash.net.URLRequest;
    import flash.utils.getDefinitionByName;
    import flash.utils.getQualifiedClassName;
    import flash.utils.getTimer;
    import opendawngate.Str;

    public class LeaderboardPage extends MovieClip {
        private static const CONFIG:String = "Battlegrounds/dgweb.json"; // AfterActionTabs' file (moviepatch.WebRootFile)
        private static const MAGIC:String = "dawngate-web\t1";
        private static const PAGE:String = "/leaderboard.html?embed=1";
        private static const TEXTURE:String = "LeaderboardPage_Web";
        private static const COMPONENT_CLASS:String = "com.gravity.framework.component.GComponent";
        private static const COMPONENT_ID:String = "leaderboard";
        private static const MODES:Array = ["standard", "draft", "custom"]; // LeaderboardRating's tabs, in its order
        private static const LOOK_EVERY:int = 2;      // frames between looks for the screen, and at its size until it is steady
        private static const SEARCH_EVERY:int = 10;   // the same once it is
        private static const ASK_EVERY:int = 15;      // frames between looks at the page's word
        private static const ASK_FIRST:int = 5;       // the same until the page shows
        private static const QUICK:int = 40;          // frames after a click with a look every other frame
        private static const STEADY:int = 5;          // looks in a row with the screen at one size
        private static const STEADY_WAIT:int = 60;    // frames the page waits for that at most
        private static const SLIP:Number = 2;         // a smaller move of the screen's parts is none
        private static const GIVE_UP:int = 360;       // frames for the page's first "ok"
        private static const OFF_WAIT:int = 30;       // frames of nothing after the screen left the stage
        private static const TELL_WAIT:int = 600;     // frames the list underneath has to get its tabs
        private static const BACK_WAIT:int = 5000;    // milliseconds the screen has to open after Back
        private static const LOAD_FAIL:uint = 4;      // maxis.WebView.kLoadFail
        private static var self:LeaderboardPage = null; // a strong reference (the code movie is on no stage)
        private static var worked:Boolean = false;    // the page answered in this run: hide the screen's parts at once
        private static var broken:int = 0;            // screens in a row without an answer: after two, no more tries
        private static var noted:Object = {};
        private static var kept:String = "";          // what the page showed when a match was opened from it (dgKeep)
        private static var backAt:int = -1;           // when that match's Back was pressed (getTimer)

        private var common:String = null;
        private var off:Boolean = false;
        private var tick:int = 0;
        private var offSince:int = -1;
        private var comp:Object = null;
        private var view:Object = null;
        private var box:DisplayObjectContainer = null;
        private var cover:Sprite = null;              // our one child of the screen's container
        private var holder:Sprite = null;
        private var web:Object = null;
        private var area:Rectangle = null;            // the page's place, in the container's units
        private var next:Rectangle = null;            // the screen's size at the last look, and for how many looks
        private var same:int = 0;
        private var steady:Boolean = false;
        private var scale:Number = 0;
        private var since:int = 0;
        private var clicked:int = -1000;              // the frame of the last click
        private var answered:Boolean = false;
        private var shown:Boolean = false;
        private var given:Boolean = false;            // this screen stays the game's own
        private var hidden:Array = [];                // what we hid
        private var mode:String = null;               // what the list underneath is still to be told, and since when
        private var modeSince:int = 0;
        private var menuId:int = -1;

        public function LeaderboardPage() {
            self = this;
            mouseEnabled = false;
            mouseChildren = false;
            var ld:URLLoader = new URLLoader();
            ld.addEventListener(Event.COMPLETE, function (e:Event):void { parse(String(ld.data)); });
            ld.addEventListener(IOErrorEvent.IO_ERROR, function (e:Event):void { });
            try {
                ld.load(new URLRequest(CONFIG));
            } catch (err:Error) {
            }
            addEventListener(Event.ENTER_FRAME, onFrame, false, 0, false);
        }

        // http or https, with nothing in it that could end a script's string
        private static function webAddress(u:String):Boolean {
            return (u.indexOf("http://") == 0 && u.length > 7 || u.indexOf("https://") == 0 && u.length > 8) &&
                Str.only(u, Str.LETTERS + Str.DIGITS + "-._~:/?#[]@!$&()*+,;=%", 8, 400);
        }

        // the web root from dgweb.json's text; nothing when the file isn't ours, names none or turns the page off
        private function parse(text:String):void {
            var lines:Array = Str.lines(text);
            if (lines.length < 2 || lines[0] != MAGIC) {
                return;
            }
            for each (var line:String in lines) {
                var f:Array = line.split("\t");
                if (f.length != 2) {
                    continue;
                }
                if (f[0] == "leaderboard" && f[1] == "off") {
                    off = true;
                } else if (f[0] == "common") {
                    var u:String = String(f[1]);
                    while (u.charAt(u.length - 1) == "/") {
                        u = u.substr(0, u.length - 1);
                    }
                    if (webAddress(u)) {
                        common = u;
                    }
                }
            }
        }

        // Back of a match that was opened here
        public static function back():void {
            backAt = getTimer();
            Object(getDefinitionByName("RankBadge")).goLeaderboard();
        }

        private function onFrame(e:Event):void {
            tick++;
            if (common == null || off || broken >= 2) {
                return;
            }
            try {
                step();
            } catch (err:Error) {
                note("step", err.message);
                detach();
                offSince = tick;
            }
        }

        private function step():void {
            if (box == null) {
                if (offSince >= 0 && tick - offSince < OFF_WAIT) {
                    return;
                }
                offSince = -1;
                if (tick % LOOK_EVERY == 0) {
                    attach();
                }
                return;
            }
            if (box.stage == null) {
                detach();
                offSince = tick;
                return;
            }
            if (tick % SEARCH_EVERY == 0 && (view == null || !view.isShown)) {
                detach();
                return;
            }
            if (given) {
                return;
            }
            if (shown || worked) {
                hide(); // every frame: the layout shows a part again when it draws it
            }
            if (web == null) {
                if (tick % LOOK_EVERY == 0) {
                    begin();
                }
                if (web == null && tick - since > GIVE_UP) {
                    giveBack();
                    given = true;
                }
                return;
            }
            if (tick % (steady ? SEARCH_EVERY : LOOK_EVERY) == 0) {
                settle();
            }
            if (mode != null && shown && tick % SEARCH_EVERY == 0) {
                tellList();
            }
            if (tick % (!shown ? ASK_FIRST : tick - clicked < QUICK ? 2 : ASK_EVERY) == 0) {
                ask();
            }
        }

        // the Leaderboard screen while it is shown
        private function attach():void {
            var c:Object = getDefinitionByName(COMPONENT_CLASS).find(COMPONENT_ID);
            var v:Object = c != null ? c.view : null;
            if (v == null || getQualifiedClassName(v).indexOf("LeaderboardView") < 0 || !v.isShown) {
                return;
            }
            var dc:DisplayObjectContainer = v.displayContainer as DisplayObjectContainer;
            if (dc == null || dc.stage == null) {
                return;
            }
            comp = c;
            view = v;
            box = dc;
            since = tick;
            box.addEventListener(Event.REMOVED_FROM_STAGE, onBoxGone, false, 0, false);
            if (comp.nativeBridgeDestroyedSignal != null) {
                comp.nativeBridgeDestroyedSignal.add(onBridgeGone);
            }
        }

        // the signed-in player's name, "" when the game doesn't say
        private static function localName():String {
            try {
                var u:Object = ExternalInterface.call("MaxisChat.GetLocalUser");
                if (u != null && u.m_persona is String && String(u.m_persona).length <= 64) {
                    return String(u.m_persona);
                }
            } catch (err:Error) {
            }
            return "";
        }

        // The screen's area in the container's units: from the header plate's top to the list's lower edge, as wide as the
        // wider of the two; null until both are drawn.
        private function parts():Rectangle {
            var r:Rectangle = null;
            try {
                var b:Object = view.bodyView;
                for each (var o:Object in [view.headerView.header, b.scrollBar, b.leaderboardHeaderCell]) {
                    var d:DisplayObject = o as DisplayObject;
                    if (d == null || d.stage == null) {
                        return null;
                    }
                    var q:Rectangle = d.getBounds(box);
                    if (!(q.width > 0) || !(q.height > 0)) {
                        return null;
                    }
                    r = r == null ? q : r.union(q);
                }
            } catch (err:Error) {
                return null;
            }
            // what lies beyond the window is no room
            var a:Point = box.globalToLocal(new Point(0, 0));
            var z:Point = box.globalToLocal(new Point(box.stage.stageWidth, box.stage.stageHeight));
            var win:Rectangle = new Rectangle(a.x, a.y, z.x - a.x, z.y - a.y);
            if (win.width > 200 && win.height > 100) {
                r = r.intersection(win);
            }
            return r.width > 400 && r.height > 200 ? r : null;
        }

        private function begin():void {
            var r:Rectangle = parts();
            if (r == null) {
                return;
            }
            cover = new Sprite();
            place(r);
            holder = new Sprite();
            cover.addChild(holder);
            cover.alpha = 0; // under test until the page answers
            cover.mouseEnabled = false;
            cover.mouseChildren = false;
            box.addChild(cover);
            var WV:Class = getDefinitionByName("maxis.WebView") as Class;
            web = new WV();
            holder.addChild(web as DisplayObject);
            fit();
            web.textureName = TEXTURE;
            web.allowBackspaceNavigation = false;
            since = tick;
            var me:String = localName();
            var was:String = backAt >= 0 && getTimer() - backAt < BACK_WAIT && kept != "" ? "&" + kept : "";
            backAt = -1;
            kept = "";
            web.loadURL(common + PAGE + (me != "" ? "&me=" + encodeURIComponent(me) : "") + was);
            cover.addEventListener(MouseEvent.MOUSE_DOWN, onPress, true, 0, false);
            cover.addEventListener(MouseEvent.MOUSE_UP, onPress, true, 0, false);
        }

        private function onPress(e:Event):void {
            clicked = tick;
        }

        private function place(r:Rectangle):void {
            area = r;
            scale = 0;
            cover.x = r.x;
            cover.y = r.y;
            cover.graphics.clear();
            cover.graphics.beginFill(0x0C0A0D, 1); // the page's ground, so that the scene shows at no rounded edge
            cover.graphics.drawRect(0, 0, r.width, r.height);
            cover.graphics.endFill();
        }

        // The screen opens with a motion and follows the window's size: the page takes its place when the screen stays at
        // one, because every new size of the view draws the whole page anew.
        private function settle():void {
            var r:Rectangle = parts();
            if (r == null || area == null) {
                return;
            }
            if (next == null || apart(r, next, 1)) {
                next = r;
                same = 0;
            } else {
                same++;
            }
            if (same < (steady ? 1 : STEADY) && (steady || tick - since < STEADY_WAIT)) {
                return;
            }
            if (apart(r, area, steady ? SLIP : 0.5)) {
                place(r);
            }
            fit();
            steady = true;
        }

        private static function apart(a:Rectangle, b:Rectangle, by:Number):Boolean {
            return Math.abs(a.x - b.x) > by || Math.abs(a.y - b.y) > by || Math.abs(a.width - b.width) > by ||
                Math.abs(a.height - b.height) > by;
        }

        // the texture at the area's size in window pixels, the holder at 1/scale (the page drawn 1:1)
        private function fit():void {
            if (cover == null || cover.stage == null) {
                return;
            }
            var s:Number = cover.transform.concatenatedMatrix.a;
            if (!(s > 0) || Math.abs(s - scale) < 0.0001) {
                return;
            }
            scale = s;
            holder.scaleX = holder.scaleY = 1 / s;
            web.textureWidth = Math.round(area.width * s);
            web.textureHeight = Math.round(area.height * s);
        }

        // the page's word: "<state>|<order>"
        private function ask():void {
            var state:String = "";
            var order:String = "";
            if (uint(web.loadState) == LOAD_FAIL) {
                state = "old";
            } else {
                var r:Object = web.executeJavascriptWithResult("window.dgAsk ? dgAsk() : ''");
                var at:int = r is String ? String(r).indexOf("|") : -1;
                if (at >= 0) {
                    state = String(r).substr(0, at);
                    order = String(r).substr(at + 1);
                }
            }
            if (state == "ok") {
                broken = 0;
                worked = true;
                answered = true;
                if (!shown && steady) {
                    show();
                }
            } else if (state == "old" || state.indexOf("error: ") == 0 || (!answered && tick - since > GIVE_UP)) {
                note("page", "the game's own list: " + (state == "old" ? "no page or no leaderboard data" : state != "" ? state :
                    "no answer") + ", load state " + web.loadState);
                worked = false;
                broken++;
                giveBack();
                given = true;
                return;
            }
            if (order != "") {
                obey(order);
            }
        }

        private function obey(order:String):void {
            var at:int = order.indexOf(" ");
            var what:String = at > 0 ? order.substr(0, at) : order;
            var rest:String = at > 0 ? order.substr(at + 1) : "";
            if (what == "mode" && MODES.indexOf(rest) >= 0) {
                mode = rest;
                modeSince = tick;
            } else if (what == "profile") {
                openProfile(rest);
            } else if (what == "match") {
                at = rest.indexOf(" ");
                var id:Number = at > 0 ? Number(rest.substr(0, at)) : 0;
                rest = rest.substr(at + 1);
                if (id > 0) {
                    var k:Object = web.executeJavascriptWithResult("window.dgKeep ? dgKeep() : ''");
                    kept = k is String && Str.only(String(k), Str.LETTERS + Str.DIGITS + "-._~!*()%=&", 1, 700) ? String(k) : "";
                    try {
                        Object(getDefinitionByName("ProfilePage")).match = [rest, id, kept != ""];
                    } catch (err:Error) {
                        note("match", err.message); // the Profile opens all the same
                    }
                }
                openProfile(rest);
            } else if (what == "rank" && (rest == "on" || rest == "off")) {
                try {
                    Object(getDefinitionByName("RankBadge")).choose(rest == "on");
                } catch (err2:Error) {
                    note("rank", err2.message);
                }
            } else if (what == "menu") {
                openMenu(rest);
            }
        }

        // as the chat's player menu opens it (maxis.chat.manager.ChatManager)
        private static function openProfile(name:String):void {
            if (name.length > 0 && name.length <= 64) {
                ExternalInterface.call("MaxisChat.ViewProfileByName", name);
            }
        }

        // LeaderboardRating's tab of the page's game type, pressed for it: the list underneath, which has the players' menus,
        // loads that type. A server without the tabs has the one list.
        private function tellList():void {
            for (var i:int = 0; i < box.numChildren; i++) {
                var c:DisplayObjectContainer = box.getChildAt(i) as DisplayObjectContainer;
                if (c != null && c != cover && c.numChildren == MODES.length && isTab(c.getChildAt(0))) {
                    c.getChildAt(MODES.indexOf(mode)).dispatchEvent(new Event("buttonClick"));
                    mode = null;
                    return;
                }
            }
            if (tick - modeSince > TELL_WAIT) {
                mode = null;
            }
        }

        private static function isTab(o:DisplayObject):Boolean {
            return o != null && getQualifiedClassName(o).indexOf("Tab000") >= 0;
        }

        // a name cell's text without its tags
        private static function bare(s:String):String {
            var o:String = "";
            var inTag:Boolean = false;
            for (var i:int = 0; i < s.length; i++) {
                var c:String = s.charAt(i);
                if (c == "<") {
                    inTag = true;
                } else if (c == ">") {
                    inTag = false;
                } else if (!inTag) {
                    o += c;
                }
            }
            return Str.trim(o);
        }

        // the game's own menu of that player's row, at the pointer (as LeaderboardBodyView.onCellClick)
        private function openMenu(name:String):void {
            try {
                var nb:Object = comp.uiModel.nativeBridge;
                var rows:Object = view.bodyView.leaderboard_List.mcLeaderboardList.cellRowDataProvider;
                closeMenu();
                for (var i:uint = 0; i < uint(rows.length); i++) {
                    var row:Object = rows.requestItemAt(i);
                    if (row == null || row.name == null || bare(String(row.name.text)).toLowerCase() != name.toLowerCase()) {
                        continue;
                    }
                    var options:Array = nb.getRowContextMenuItems(Number(i)) as Array;
                    if (options != null && options.length > 0) {
                        menuId = container().ShowContextMenu(cover, options, onMenuItem,
                            new Point(box.stage.mouseX, box.stage.mouseY), onMenuClosed);
                    }
                    return;
                }
            } catch (err:Error) {
                note("menu", err.message);
            }
        }

        private static function container():Object {
            return getDefinitionByName("maxis.constants.Common").GetContainer();
        }

        private function onMenuItem(e:Object):void {
            try {
                comp.uiModel.nativeBridge.handleContextMenuAction(e.itemData.id);
            } catch (err:Error) {
                note("menu item", err.message);
            }
        }

        private function onMenuClosed(id:int):void {
            if (id == menuId) {
                menuId = -1;
            }
        }

        private function closeMenu():void {
            if (menuId == -1) {
                return;
            }
            var id:int = menuId;
            menuId = -1;
            try {
                container().CloseContextMenu(id);
            } catch (err:Error) {
            }
        }

        private function show():void {
            shown = true;
            cover.alpha = 1;
            cover.mouseEnabled = true;
            cover.mouseChildren = true;
            hide();
        }

        // Everything of the screen but our cover: its container's other children (LeaderboardRating's tabs and mark among them)
        // and the header's and the list's own boxes, which the screen's layout may hold elsewhere.
        private function hide():void {
            for (var i:int = 0; i < box.numChildren; i++) {
                conceal(box.getChildAt(i));
            }
            for each (var v:Object in [view.headerView, view.bodyView]) {
                try {
                    conceal(v.displayContainer as DisplayObject);
                    if (v.viewLayout != null) {
                        conceal(v.viewLayout.layoutRoot as DisplayObject);
                    }
                    conceal(v.parentContainer as DisplayObject);
                } catch (err:Error) {
                }
            }
            if (cover != null && box.getChildIndex(cover) != box.numChildren - 1) {
                box.setChildIndex(cover, box.numChildren - 1);
            }
        }

        // never a box that our cover lies in
        private function conceal(o:DisplayObject):void {
            if (o == null || !o.visible || o == cover || o == box) {
                return;
            }
            var c:DisplayObjectContainer = o as DisplayObjectContainer;
            if (c != null && c.contains(box)) {
                return;
            }
            if (hidden.indexOf(o) < 0) {
                hidden.push(o);
            }
            o.visible = false;
        }

        private function giveBack():void {
            closeMenu();
            for each (var h:Object in hidden) {
                try {
                    h.visible = true;
                } catch (err:Error) {
                }
            }
            hidden = [];
            shown = false;
            if (web != null) {
                try {
                    web.clear(); // the engine's view and its texture go with the screen
                } catch (err2:Error) {
                }
            }
            web = null;
            holder = null;
            if (cover != null) {
                cover.removeEventListener(MouseEvent.MOUSE_DOWN, onPress, true);
                cover.removeEventListener(MouseEvent.MOUSE_UP, onPress, true);
                if (cover.parent != null) {
                    cover.parent.removeChild(cover);
                }
            }
            cover = null;
        }

        private function detach():void {
            giveBack();
            try {
                if (comp != null && comp.nativeBridgeDestroyedSignal != null) {
                    comp.nativeBridgeDestroyedSignal.remove(onBridgeGone);
                }
            } catch (err:Error) {
            }
            if (box != null) {
                box.removeEventListener(Event.REMOVED_FROM_STAGE, onBoxGone);
            }
            comp = null;
            view = null;
            box = null;
            area = null;
            next = null;
            same = 0;
            steady = false;
            answered = false;
            given = false;
            mode = null;
        }

        private function onBoxGone(e:Event):void {
            detach();
            offSince = tick;
        }

        private function onBridgeGone(c:Object = null):void {
            detach();
            offSince = tick;
        }

        // one Assert line per reason in the game's log
        private static function note(key:String, text:String):void {
            if (noted[key]) {
                return;
            }
            noted[key] = true;
            try {
                ExternalInterface.call("Assert", "LeaderboardPage: " + text);
            } catch (err:Error) {
            }
        }
    }
}

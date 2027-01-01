// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 the OpenDawngateServer contributors.
//
// The Profile page: the server's page common/profile.html (match history, shaper career stats, statistics, a match's
// details) in the main menu's Profile screen, in the place of the screen's three panels (Career, Recent History,
// Statistics). The screen's own header stays the game's: the avatar, the name and title, the name search.
//
// While the screen shows, the class lays one of the game's own web views (maxis.WebView, the home page's class) over the
// panels' area, at the area's size in window pixels (drawn 1:1, as AfterActionTabs does), and loads the page for the
// player the screen shows. The panels are hidden (from the screen's first frame, so the old ones never flash), never removed, and come back when the page can't be used: no web
// view, the page missing (an older server or launcher), a failed load, or no answer in GIVE_UP frames. The page says how
// it stands in dgAsk() ("" loading, "ok", "old": a server without the profile data, "error: <text>": its script failed),
// read with the view's executeJavascriptWithResult. Until the page answers the area stays empty;
// a player whose page never works gets the game's own panels back after that.
//
// Another player: the screen's search changes the shown player, and the class tells the page (dgProfile). A click on a
// player's name in the page sets window.dgWant, which the class reads with the state and hands to the screen's own
// search, as the search field does; so the header and the page always show the same player.
//
// The search field says "Search player" while it is empty, and while it is in use the page shows a drawer on it with the
// players met most (dgSearch, with the typed text). For that the view reaches from the panels up to the field's lower edge
// (dgField): the strip between is empty, and the pointer there stays the header's, but for the open drawer. The game puts the cursor in the field with every profile it
// loads, which would hide that text: the class takes it out again once per profile.
//
// Rank badges (the server's --rank-badges): the page draws the player's badge, rank and rating into the screen's own header,
// and the own player's "Hide my rank" or "Show my rank". It says so with "+<places>+" before its state (dgBadge), the places
// where it takes the pointer: "left_top_right_bottom" in the page's units, a ";" between two. The view then reaches over the
// whole header, which stays the game's but for the pointer there. Without the "+" (no badges, an older server) nothing here
// changes. "|on" and "|off" in the place of a clicked name are the player's choice (RankBadge.choose).
//
// ProfileModes' game-type tabs (the bar in the header) switch the numbers of the panels: the page has its own filter, so
// the bar is hidden while the page shows. ProfileModes itself is unchanged. The class opens no UI channel connection.
//
// Off switch: dgweb.json (the web root's file, Battlegrounds/) with a line "profile<TAB>off".
package {
    import flash.display.DisplayObject;
    import flash.display.DisplayObjectContainer;
    import flash.display.MovieClip;
    import flash.display.Sprite;
    import flash.events.Event;
    import flash.events.FocusEvent;
    import flash.events.IOErrorEvent;
    import flash.events.MouseEvent;
    import flash.external.ExternalInterface;
    import flash.text.TextField;
    import flash.text.TextFormat;
    import flash.geom.Matrix;
    import flash.geom.Point;
    import flash.geom.Rectangle;
    import flash.net.URLLoader;
    import flash.net.URLRequest;
    import flash.utils.getDefinitionByName;
    import flash.utils.getQualifiedClassName;
    import opendawngate.FocusKeep;
    import opendawngate.Str;

    public class ProfilePage extends MovieClip {
        private static const CONFIG:String = "Battlegrounds/dgweb.json"; // AfterActionTabs' file (moviepatch.WebRootFile)
        private static const MAGIC:String = "dawngate-web\t1";
        private static const PAGE:String = "/profile.html?embed=1";
        private static const TEXTURE:String = "ProfilePage_Web";
        private static const COMPONENT_CLASS:String = "com.gravity.framework.component.GComponent";
        private static const COMPONENT_ID:String = "playerProfile";
        private static const PANELS:Array = ["gameStatsChartView", "historyByShaperView", "myOverallStatsView"];
        private static const SEARCH_EVERY:int = 10;   // frames between looks at the screen's size
        private static const LOOK_EVERY:int = 2;      // frames between looks at the screens found
        private static const FIND_EVERY:int = 10;     // frames between look-ups of the screen by name
        private static const WALK_EVERY:int = 150;    // frames between looks through the whole component tree for it
        private static const ASK_EVERY:int = 15;      // frames between looks at the page's state
        private static const ASK_FIRST:int = 5;       // the same until the page shows
        private static const STEADY:int = 5;          // looks in a row with the panels at one size: they are drawn out
        private static const STEADY_WAIT:int = 60;    // frames the page waits for that at most
        private static const AGAIN:int = 2;           // looks in a row at a new window's size before a shown page follows
        private static const LATE:int = 12;           // the same in an unchanged window, for panels SLIP units or more away
        private static const SLIP:Number = 8;
        private static const GIVE_UP:int = 360;       // frames for the page's first "ok"
        private static const OFF_WAIT:int = 30;       // frames of nothing after the screen left the stage
        private static const DRAWER_WAIT:int = 30;    // frames the drawer still takes a click after the field was left
        private static const LAYOUT_W:Number = 1424;  // the panels' width in a 1440 x 810 window, the page's own units
        private static const NAMES_TO:Number = 217;   // the header's name and title start left of this, in the page's units
        private static const PLACES:int = 3;          // places in the header that take the pointer, at most
        private static const HEADER:Number = 70;      // how far the view reaches over the panels with it
        private static const LOAD_FAIL:uint = 4;      // maxis.WebView.kLoadFail
        public static var match:Array = null;         // [player, match id, back]: the Leaderboard page's order to open that match; back: its Back leads there
        private static var self:ProfilePage = null;   // a strong reference (the code movie is on no stage)
        private static var worked:Boolean = false;    // the page answered in this run: hide the panels at once
        private static var last:Rectangle = null;     // the panels' area once they were drawn out, and the window it was in
        private static var lastIn:String = "";
        private static var broken:int = 0;            // screens in a row without an answer: after two, no more tries

        private static var badges:Boolean = false;    // the page showed a badge in this run: the view is made with the room for it

        private var places:Array = [];                // where the page takes the pointer in the header (Rectangle, the page's units)
        private var ends:Number = 0;                  // where the header's name and title end, in cover units
        private var head:Number = 0;                  // the view's part over the search field's lower edge, in cover units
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
        private var area:Rectangle = null;            // the panels' area
        private var next:Rectangle = null;            // another size the panels have now, and for how many looks
        private var nextIn:String = "";
        private var same:int = 0;
        private var steady:Boolean = false;           // the area is the drawn out panels': the page may show
        private var under:Rectangle = null;           // the room between the search field and the panels, in cover units
        private var drawer:int = 0;                   // the drawer is open until this frame
        private var scale:Number = 0;
        private var player:String = null;             // the player the page was told
        private var since:int = 0;
        private var answered:Boolean = false;         // the page said "ok" on this screen
        private var shown:Boolean = false;
        private var given:Boolean = false;            // this screen stays the game's own
        private var field:Object = null;              // the screen's search field (maxis.controls.InputField), dressed
        private var hidden:Array = [];                // what we hid: [object, its visible before]
        private var veiled:Array = [];                // what we made clear until the page shows
        private var known:Array = [];                 // the screen's components, held so that a look costs no search
        private var foundAt:int = 0;                  // the frame the screen was found in

        public function ProfilePage() {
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
                if (f[0] == "profile" && f[1] == "off") {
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

        private function onFrame(e:Event):void {
            tick++;
            FocusKeep.frame();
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
            if (box != null) {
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
                if (!shown) {
                    veil();
                }
                if (web == null) {
                    if (tick % LOOK_EVERY == 0) {
                        begin();
                    }
                    if (web == null && tick - foundAt > GIVE_UP) {
                        giveBack(); // the screen never got its player's numbers: it stays the game's own
                        given = true;
                    }
                    return;
                }
                if (shown) {
                    aim();
                    hidePanels();
                }
                if (tick % (steady ? SEARCH_EVERY : LOOK_EVERY) == 0) {
                    settle();
                }
                if (tick % SEARCH_EVERY == 0) {
                    follow();
                    if (shown) {
                        hide(); // a panel or the tab bar the game showed again
                        dress();
                    }
                }
                if (tick % (shown ? ASK_EVERY : ASK_FIRST) == 0) {
                    ask();
                }
                return;
            }
            if (offSince >= 0) {
                if (tick - offSince < OFF_WAIT) {
                    return;
                }
                offSince = -1;
            }
            if (tick % LOOK_EVERY == 0) {
                attach();
            }
        }

        // The Profile screen while it is shown (as ProfileModes.screen: every component of that name is looked at)
        // The screens found so far are held, so a look reads only them. The game makes its menus anew after a match and the old
        // ones keep their parents: every FIND_EVERY frames the framework's own look-up says which are in the menus now.
        private function attach():void {
            if (tick % FIND_EVERY == 0) {
                refresh();
            }
            for each (var k:Object in known) {
                pickShown(k);
            }
            if (box != null) {
                bound();
            }
        }

        private function refresh():void {
            var c:Object = getDefinitionByName(COMPONENT_CLASS).find(COMPONENT_ID);
            if (c == null) {
                known = [];
                return;
            }
            if (known.indexOf(c) >= 0 && tick % WALK_EVERY != 0) {
                return;
            }
            var root:Object = c;
            for (var n:int = 0; n < 32 && root.parent != null; n++) {
                root = root.parent;
            }
            known = [];
            walk(root, known, 0);
            if (known.indexOf(c) < 0) {
                known.push(c);
            }
        }

        // takes the component when its Profile view is on the stage (of several, one that has its player's numbers)
        private function pickShown(k:Object):void {
            try {
                var v:Object = k.view;
                if (v == null || getQualifiedClassName(v).indexOf("PlayerProfileView") < 0 || !v.isShown) {
                    return;
                }
                var dc:DisplayObjectContainer = v.displayContainer as DisplayObjectContainer;
                if (dc == null || dc.stage == null) {
                    return;
                }
                if (view == null || (view.playerProfileData == null && v.playerProfileData != null)) {
                    comp = k;
                    view = v;
                    box = dc;
                }
            } catch (err:Error) {
            }
        }

        private function bound():void {
            foundAt = tick;
            veil();
            box.addEventListener(Event.REMOVED_FROM_STAGE, onBoxGone, false, 0, false);
            if (comp.nativeBridgeDestroyedSignal != null) {
                comp.nativeBridgeDestroyedSignal.add(onBridgeGone);
            }
        }

        private static function walk(c:Object, out:Array, depth:int):void {
            if (c == null || depth > 16) {
                return;
            }
            try {
                if (c.name == COMPONENT_ID && out.indexOf(c) < 0) {
                    out.push(c);
                }
                var ch:Object = c.children;
                var n:int = ch != null ? int(ch.length) : 0;
                for (var i:int = 0; i < n; i++) {
                    walk(ch[i], out, depth + 1);
                }
            } catch (err:Error) {
            }
        }

        // the shown player's name, null before the screen has its numbers
        private function shownPlayer():String {
            try {
                var d:Object = view.playerProfileData;
                if (d != null && d.playerName is String && String(d.playerName).length > 0 && String(d.playerName).length <= 64) {
                    return String(d.playerName);
                }
            } catch (err:Error) {
            }
            return null;
        }

        // The panels' area in the container's units: from the panels' top to the lowest one's bottom, as wide as they and the
        // header are; null until they are drawn.
        private function panels():Rectangle {
            var r:Rectangle = null;
            for each (var name:String in PANELS) {
                var o:DisplayObject = panel(name);
                if (o == null || o.stage == null) {
                    return null;
                }
                var b:Rectangle = o.getBounds(box);
                if (b.width <= 0 || b.height <= 0) {
                    return null;
                }
                r = r == null ? b : r.union(b);
            }
            if (r == null) {
                return null;
            }
            // what a panel holds beyond the window (masked content counts in its bounds) is no room
            var a:Point = box.globalToLocal(new Point(0, 0));
            var z:Point = box.globalToLocal(new Point(box.stage.stageWidth, box.stage.stageHeight));
            var win:Rectangle = new Rectangle(a.x, a.y, z.x - a.x, z.y - a.y);
            if (win.width > 200 && win.height > 100) {
                r = r.intersection(win);
            }
            return r.width > 200 && r.height > 100 ? r : null;
        }

        private function panel(name:String):DisplayObject {
            try {
                return view[name].displayContainer as DisplayObject;
            } catch (err:Error) {
            }
            return null;
        }

        private function begin():void {
            var name:String = shownPlayer();
            var r:Rectangle = panels();
            if (name == null || r == null) {
                return; // the screen's first load still runs
            }
            // the size they ended at the last time, so the page is made at its last size at once
            steady = last != null && lastIn == windowNow();
            cover = new Sprite();
            place(steady ? last.clone() : r);
            holder = new Sprite();
            cover.addChild(holder);
            box.addChild(cover);
            var WV:Class = getDefinitionByName("maxis.WebView") as Class;
            web = new WV();
            holder.addChild(web as DisplayObject);
            fit();
            web.textureName = TEXTURE;
            web.allowBackspaceNavigation = false;
            player = name;
            since = tick;
            web.loadURL(common + PAGE + "&player=" + encodeURIComponent(name) + "&field=" + fieldAt().join("_"));
            if (worked && steady) {
                show();
            } else {
                cover.alpha = 0; // under test until the page answers
                cover.mouseEnabled = false;
                cover.mouseChildren = false;
            }
        }

        // the cover on the panels' area; the page's ground is transparent, as the panels' is
        private function place(r:Rectangle):void {
            area = r;
            under = room(r);
            head = 0;
            if (badges && under.height > 0) { // a field the game has elsewhere: no badge either
                var s:Number = box.transform.concatenatedMatrix.a;
                var h:Number = Math.ceil(Math.max(under.height, HEADER * r.width / LAYOUT_W) * s) / s;
                head = h - under.height;
                under.height = h;
            }
            scale = 0;
            cover.x = r.x;
            cover.y = r.y - under.height;
            cover.graphics.clear();
            cover.graphics.beginFill(0, 0); // draws nothing: the menu's scene shows through, the clicks stay here
            cover.graphics.drawRect(0, under.height, r.width, r.height);
            cover.graphics.endFill();
        }

        // The room between the search field's lower edge and the panels, as wide as the field, in whole window pixels; empty
        // when the field isn't where the game has it (the drawer then opens at the panels' top).
        private function room(r:Rectangle):Rectangle {
            var none:Rectangle = new Rectangle(r.width * 0.788, 0, r.width * 0.148, 0);
            try {
                var f:DisplayObject = view.playerStatsView.searchInputField as DisplayObject;
                var s:Number = box.transform.concatenatedMatrix.a;
                if (f == null || f.stage == null || !(s > 0)) {
                    return none;
                }
                var b:Rectangle = new Rectangle(0, 0, Number(Object(f).width), Number(Object(f).height));
                var p:Point = box.globalToLocal(f.parent.localToGlobal(new Point(f.x, f.y)));
                var q:Point = box.globalToLocal(f.parent.localToGlobal(new Point(f.x + b.width, f.y + b.height)));
                var h:Number = Math.round((r.y - q.y) * s) / s;
                if (p.x < r.x || q.x > r.right + 1 || q.x - p.x < r.width * 0.09 || q.x - p.x > r.width * 0.4 ||
                    h < 0 || h > r.height * 0.2) {
                    return none;
                }
                return new Rectangle(p.x - r.x, 0, q.x - p.x, h);
            } catch (err:Error) {
                note("room", err.message);
            }
            return none;
        }

        // the same for the page: the field's left edge and width, and the strip's height, in the page's units
        private function fieldAt():Array {
            var u:Number = LAYOUT_W / area.width;
            var f:Array = [(under.x * u).toFixed(2), (under.width * u).toFixed(2), (under.height * u).toFixed(3)];
            if (badges) {
                ends = 0;
                try {
                    nameEnd(view.playerStatsView.displayContainer as DisplayObjectContainer, 0);
                } catch (err:Error) {
                    note("name", err.message);
                }
                f.push((head * u).toFixed(3), (ends * u).toFixed(2));
            }
            return f;
        }

        // the right end of the texts at the header's left (the name, the title), by their measured width
        private function nameEnd(c:DisplayObjectContainer, depth:int):void {
            if (c == null || depth > 8) {
                return;
            }
            for (var i:int = 0; i < c.numChildren; i++) {
                var o:DisplayObject = c.getChildAt(i);
                if (o == null || !o.visible || o.alpha == 0) {
                    continue;
                }
                var t:TextField = o as TextField;
                if (t == null) {
                    nameEnd(o as DisplayObjectContainer, depth + 1);
                } else if (t.text.length > 0) {
                    var a:Number = cover.globalToLocal(t.localToGlobal(new Point(0, 0))).x;
                    var z:Number = cover.globalToLocal(t.localToGlobal(new Point(Math.min(t.width, t.textWidth + 4), 0))).x;
                    if (a >= 0 && a < NAMES_TO * area.width / LAYOUT_W && z > ends) {
                        ends = z;
                    }
                }
            }
        }

        private function onBadge(x:Number, y:Number):Boolean {
            var u:Number = area.width / LAYOUT_W;
            for each (var p:Rectangle in places) {
                if (head > 0 && p.contains(x / u, y / u)) {
                    return true;
                }
            }
            return false;
        }

        // "left_top_right_bottom;..." as places; anything else is none
        private static function read(s:String):Array {
            var out:Array = [];
            for each (var one:String in s.split(";")) {
                var f:Array = one.split("_");
                if (f.length == 4 && out.length < PLACES && Number(f[2]) > Number(f[0]) && Number(f[3]) > Number(f[1])) {
                    out.push(new Rectangle(Number(f[0]), Number(f[1]), Number(f[2]) - Number(f[0]), Number(f[3]) - Number(f[1])));
                }
            }
            return out;
        }

        private static function choose(on:Boolean):void {
            try {
                Object(getDefinitionByName("RankBadge")).choose(on);
            } catch (err:Error) {
                note("rank", err.message);
            }
        }

        // The strip over the panels is the header's: the view takes the pointer there only on the open drawer and the badge.
        private function aim():void {
            var y:Number = cover.mouseY;
            var ours:Boolean = y >= under.height || onBadge(cover.mouseX, y) ||
                (tick < drawer && y >= head && cover.mouseX >= under.x && cover.mouseX <= under.right);
            if (cover.mouseChildren != ours) {
                cover.mouseEnabled = ours;
                cover.mouseChildren = ours;
            }
        }

        // The panels move or grow after their first frame (the screen's opening, a new window size). The page follows when they
        // stay at a size and scale, not at each step on the way: every new size of the view draws the whole page anew.
        // Once the page has its place it keeps it while the window stays the same: the panels behind it, which nobody sees,
        // still change by some units as the game fills them and as its screens fade in and out.
        private function settle():void {
            var r:Rectangle = panels();
            if (r == null || area == null) {
                return;
            }
            var now:String = windowNow();
            if (next == null || now != nextIn || apart(r, next, 1)) {
                next = r;
                nextIn = now;
                same = 0;
            } else {
                same++;
            }
            if (steady) {
                var moved:Boolean = now != lastIn;
                if (same < (moved ? AGAIN : LATE) || (!moved && !apart(r, area, SLIP))) {
                    return;
                }
            } else if (same < STEADY && tick - since < STEADY_WAIT) {
                return;
            }
            if (now != lastIn || apart(r, area, 1) || roomMoved(r)) {
                place(r);
                fit();
                tellField();
            }
            steady = true;
            last = area.clone();
            lastIn = now;
        }

        private function roomMoved(r:Rectangle):Boolean {
            var now:Rectangle = room(r);
            now.height += head;
            return apart(now, under, 1);
        }

        // the window's size and the screen's place and scale in it
        private function windowNow():String {
            var m:Matrix = box.transform.concatenatedMatrix;
            return [box.stage.stageWidth, box.stage.stageHeight, m.a.toFixed(4)].join(" ");
        }

        private static function apart(a:Rectangle, b:Rectangle, by:Number):Boolean {
            return Math.abs(a.x - b.x) > by || Math.abs(a.y - b.y) > by || Math.abs(a.width - b.width) > by ||
                Math.abs(a.height - b.height) > by;
        }

        private function tellField():void {
            web.executeJavascript("window.dgField && dgField(" + fieldAt().join(",") + ")");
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
            web.textureHeight = Math.round((area.height + under.height) * s);
        }

        // the screen's search loaded another player: the page shows the same one
        private function follow():void {
            var name:String = shownPlayer();
            if (name == null || name == player) {
                return;
            }
            player = name;
            leaveField();
            web.executeJavascript("window.dgProfile && dgProfile(" + quoted(name) + ")");
            if (badges) {
                tellField(); // the badge stands after the name
            }
        }

        // a string as a JavaScript literal: every character that isn't a letter or a digit as \uXXXX
        private static function quoted(s:String):String {
            var o:String = "'";
            for (var i:int = 0; i < s.length; i++) {
                var c:int = s.charCodeAt(i);
                if ((c >= 48 && c <= 57) || (c >= 65 && c <= 90) || (c >= 97 && c <= 122)) {
                    o += s.charAt(i);
                } else {
                    var h:String = c.toString(16);
                    while (h.length < 4) {
                        h = "0" + h;
                    }
                    o += "\\u" + h;
                }
            }
            return o + "'";
        }

        // The page's word: "<state>|<a player's name that was clicked, or nothing>"
        private function ask():void {
            var state:String = "";
            var want:String = "";
            var header:Boolean = false;           // the page has something for the header
            var r:Object = null;
            if (uint(web.loadState) == LOAD_FAIL) {
                state = "old";
            } else {
                r = web.executeJavascriptWithResult("(window.dgBadge ? dgBadge() : '') + (window.dgAsk ? dgAsk() : '')");
                if (r is String) {
                    var end:int = String(r).charAt(0) == "+" ? String(r).indexOf("+", 1) : -1;
                    places = end > 0 ? read(String(r).substring(1, end)) : [];
                    if (end > 0) {
                        header = true;
                        r = String(r).substr(end + 1);
                    }
                    var at:int = String(r).indexOf("|");
                    if (at >= 0) {
                        state = String(r).substr(0, at);
                        want = String(r).substr(at + 1);
                    }
                }
            }
            if (state == "ok") {
                if (header && !badges) {
                    badges = true;
                    place(area);
                    fit();
                    tellField();
                }
                broken = 0;
                worked = true;
                if (!shown && steady) {
                    show();
                }
                answered = true;
                if (match != null && String(match[0]).toLowerCase() == player.toLowerCase()) {
                    web.executeJavascript("window.dgMatch && dgMatch(" + Number(match[1]) + ", " + (match[2] ? 1 : 0) + ")");
                    match = null;
                }
            } else if (state == "old" || state.indexOf("error: ") == 0 || (!answered && tick - since > GIVE_UP)) {
                note("page", "the game's own panels: " + (state == "old" ? "no page or no profile data" : state != "" ? state :
                    "no answer (" + (r is String ? "still loading" : "the script's result is " + (r == null ? "nothing" :
                    getQualifiedClassName(r))) + ")") + ", load state " + web.loadState);
                worked = false;
                broken++;
                giveBack();
                given = true;
                return;
            }
            if (want == "|board") {
                try {
                    Object(getDefinitionByName("LeaderboardPage")).back();
                } catch (err:Error) {
                    note("board", err.message); // the page then goes back to the Profile
                }
            } else if (want == "|on" || want == "|off") {
                choose(want == "|on");
            } else if (want.length > 0 && want.length <= 64 && want != player) {
                search(want);
            }
        }

        // the screen's own native search, as its search field and ProfileModes call it
        private function search(name:String):void {
            try {
                var nb:Object = comp.viewController != null ? comp.viewController.nativeBridge : null;
                if (nb != null && nb.search is Function) {
                    nb.search(name);
                }
            } catch (err:Error) {
                note("search", err.message);
            }
        }

        private function show():void {
            shown = true;
            cover.alpha = 1;
            cover.mouseEnabled = true;
            cover.mouseChildren = true;
            hide();
            dress();
            tellField(); // it may have moved before the page could hear it
        }

        // the search field's empty text and our ears on it
        private function dress():void {
            try {
                var f:Object = view.playerStatsView.searchInputField;
                if (f == null || f === field) {
                    return;
                }
                undress();
                field = f;
                upright(f);
                f.defaultText = "Search player";
                f.addEventListener(MouseEvent.MOUSE_DOWN, onField, false, 0, false); // its text takes the click itself
                f.addEventListener(FocusEvent.FOCUS_IN, onFieldFocus, false, 0, false);
                f.addEventListener(Event.CHANGE, onField, false, 0, false);
                f.addEventListener(FocusEvent.FOCUS_OUT, onFieldLeft, false, 0, false);
                leaveField();
            } catch (err:Error) {
                note("field", err.message);
            }
        }

        // the empty text upright and clear of the edge: the client's own is italic and starts right on it
        private static function upright(f:Object):void {
            try {
                var d:TextFormat = f.defaultTextFormat as TextFormat;
                if (d == null || !d.italic) {
                    return;
                }
                d.italic = false;
                d.leftMargin = 8;
                f.defaultTextFormat = d;
            } catch (err:Error) {
                note("field text", err.message);
            }
        }

        private function undress():void {
            if (field == null) {
                return;
            }
            try {
                field.removeEventListener(MouseEvent.MOUSE_DOWN, onField);
                field.removeEventListener(FocusEvent.FOCUS_IN, onFieldFocus);
                field.removeEventListener(Event.CHANGE, onField);
                field.removeEventListener(FocusEvent.FOCUS_OUT, onFieldLeft);
                field.defaultText = "";
            } catch (err:Error) {
            }
            field = null;
        }

        private function leaveField():void {
            try {
                if (field != null && String(field.text) == "") {
                    getDefinitionByName("scaleform.clik.managers.FocusHandler").getInstance().setFocus(null);
                    field.validateNow();
                }
            } catch (err:Error) {
                note("focus", err.message);
            }
        }

        // the game puts the cursor in the field by itself: that isn't the player's, unless the pointer is on it
        private function onFieldFocus(e:Event):void {
            var f:DisplayObject = field as DisplayObject;
            if (f != null && f.stage != null && f.hitTestPoint(f.stage.mouseX, f.stage.mouseY)) {
                onField(e);
            }
        }

        private function onField(e:Event):void {
            if (web != null && shown && field != null) {
                drawer = int.MAX_VALUE;
                web.executeJavascript("window.dgSearch && dgSearch(" + quoted(String(field.text)) + ")");
            }
        }

        private function onFieldLeft(e:Event):void {
            if (web != null && shown) {
                drawer = tick + DRAWER_WAIT;
                web.executeJavascript("window.dgSearch && dgSearch(null)");
            }
        }

        // The three panels and ProfileModes' tab bar: made invisible, their state kept for giveBack. A panel's drawing is in
        // three places: its own container, its layout's root box (PlayerProfileView gives that to the screen's layout, not to
        // the container) and the screen's box for it.
        private function hide():void {
            hidePanels();
            for (var i:int = 0; i < box.numChildren; i++) {
                var c:DisplayObjectContainer = box.getChildAt(i) as DisplayObjectContainer;
                if (c != null && c != cover && c.numChildren > 0 && isTab(c.getChildAt(0))) {
                    conceal(c);
                }
            }
        }

        // Before the page shows: the panels and the tab bar clear (alpha, so their layout, which we measure, still runs)
        private function veil():void {
            for each (var name:String in PANELS) {
                try {
                    var v:Object = view[name];
                    fade(v.displayContainer as DisplayObject);
                    if (v.viewLayout != null) {
                        fade(v.viewLayout.layoutRoot as DisplayObject);
                    }
                    fade(v.parentContainer as DisplayObject);
                } catch (err:Error) {
                }
            }
            for (var i:int = 0; box != null && i < box.numChildren; i++) {
                var c:DisplayObjectContainer = box.getChildAt(i) as DisplayObjectContainer;
                if (c != null && c != cover && c.numChildren > 0 && isTab(c.getChildAt(0))) {
                    fade(c);
                }
            }
        }

        private function fade(o:DisplayObject):void {
            if (o == null || o.alpha == 0) {
                return;
            }
            if (veiled.indexOf(o) < 0) {
                veiled.push(o);
            }
            o.alpha = 0;
        }

        // every frame while the page shows: the layout makes a box visible again when it draws it the first time
        private function hidePanels():void {
            for each (var name:String in PANELS) {
                try {
                    var v:Object = view[name];
                    conceal(v.displayContainer as DisplayObject);
                    if (v.viewLayout != null) {
                        conceal(v.viewLayout.layoutRoot as DisplayObject);
                    }
                    conceal(v.parentContainer as DisplayObject);
                } catch (err:Error) {
                    note("panels", err.message);
                }
            }
        }

        private static function isTab(o:DisplayObject):Boolean {
            return o != null && getQualifiedClassName(o).indexOf("Tab000") >= 0;
        }

        private function conceal(o:DisplayObject):void {
            if (o == null || !o.visible) {
                return;
            }
            var known:Boolean = false;
            for each (var h:Object in hidden) {
                known = known || h === o;
            }
            if (!known) {
                hidden.push(o);
            }
            o.visible = false;
        }

        private function giveBack():void {
            undress();
            for each (var h:Object in hidden) {
                try {
                    h.visible = true;
                } catch (err:Error) {
                }
            }
            hidden = [];
            for each (var f:Object in veiled) {
                try {
                    f.alpha = 1;
                } catch (err3:Error) {
                }
            }
            veiled = [];
            shown = false;
            if (web != null) {
                try {
                    web.clear(); // the engine's view and its texture go with the screen
                } catch (err2:Error) {
                }
            }
            web = null;
            holder = null;
            if (cover != null && cover.parent != null) {
                cover.parent.removeChild(cover);
            }
            cover = null;
        }

        private function detach():void {
            giveBack();
            match = null;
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
            under = null;
            next = null;
            steady = false;
            answered = false;
            drawer = 0;
            head = 0;
            places = [];
            player = null;
            given = false;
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
        private static var noted:Object = {};

        private static function note(key:String, text:String):void {
            if (noted[key]) {
                return;
            }
            noted[key] = true;
            try {
                ExternalInterface.call("Assert", "ProfilePage: " + text);
            } catch (err:Error) {
            }
        }
    }
}

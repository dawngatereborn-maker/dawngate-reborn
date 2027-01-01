// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 the OpenDawngateServer contributors.
//
// The Help page: the server's page common/help.html in the main menu's Help screen, in the place of the 2014 web page and
// the two Adobe Flash videos beside it, which no longer play.
//
// It works as ProfilePage does: while the screen shows, one of the game's own web views (WebPane) lies over the screen, at
// its size in window pixels. The screen's own parts are hidden, never removed, and come back when the page can't be used:
// no web view, the page missing (an older launcher), a script error, or no answer in GIVE_UP frames. Until the page answers
// they stay as they are; once it has worked in this run they are hidden from the screen's first frame.
//
// The page's orders (dgAsk): "play", "options" and "guides" open that screen of the top bar, "bug" the
// Bug Report window (client_ui/bugreport), or the game's own where that one isn't. The class opens no UI channel
// connection.
//
// Off switch: dgweb.json (the web root's file, Battlegrounds/) with a line "help<TAB>off".
package {
    import flash.display.DisplayObject;
    import flash.display.DisplayObjectContainer;
    import flash.display.MovieClip;
    import flash.events.Event;
    import flash.external.ExternalInterface;
    import flash.geom.Point;
    import flash.geom.Rectangle;
    import flash.utils.getDefinitionByName;
    import flash.utils.getQualifiedClassName;
    import opendawngate.TopBar;
    import opendawngate.WebPane;

    public class HelpPage extends MovieClip {
        private static const COMPONENT_CLASS:String = "com.gravity.framework.component.GComponent";
        private static const COMPONENT_ID:String = "help";
        private static const LOOK_EVERY:int = 2;      // frames between looks for the screen, and at its size until it is steady
        private static const SEARCH_EVERY:int = 10;   // the same once it is
        private static const ASK_EVERY:int = 6;       // frames between looks at the page's word
        private static const STEADY:int = 5;          // looks in a row with the screen at one size
        private static const STEADY_WAIT:int = 60;    // frames the page waits for that at most
        private static const SLIP:Number = 2;         // a smaller move of the screen is none
        private static const GIVE_UP:int = 360;       // frames for the page's first "ok"
        private static const OFF_WAIT:int = 30;       // frames of nothing after the screen left the stage
        private static const MOST:Number = 0.9;       // the screen's share of the window's height at most: more isn't the screen
        private static var self:HelpPage = null;      // a strong reference (the code movie is on no stage)
        private static var worked:Boolean = false;    // the page answered in this run: hide the screen's parts at once
        private static var broken:int = 0;            // screens in a row without an answer: after two, no more tries
        private static var noted:Object = {};

        private var tick:int = 0;
        private var offSince:int = -1;
        private var view:Object = null;
        private var box:DisplayObjectContainer = null;
        private var pane:WebPane = null;              // our one child of the screen's container
        private var area:Rectangle = null;            // its place, in the container's units
        private var next:Rectangle = null;            // the screen's size at the last look, and for how many looks
        private var same:int = 0;
        private var steady:Boolean = false;
        private var since:int = 0;
        private var given:Boolean = false;            // this screen stays the game's own
        private var hidden:Array = [];                // what we hid

        public function HelpPage() {
            self = this;
            mouseEnabled = false;
            mouseChildren = false;
            WebPane.load();
            addEventListener(Event.ENTER_FRAME, onFrame, false, 0, false);
        }

        private function onFrame(e:Event):void {
            tick++;
            if (broken >= 2 || (box == null && tick % LOOK_EVERY != 0)) {
                return;
            }
            try {
                step();
            } catch (err:Error) {
                note("step", err.message);
                detach();
            }
        }

        private function step():void {
            if (box == null) {
                if ((offSince < 0 || tick - offSince >= OFF_WAIT) && WebPane.ready("help")) {
                    attach();
                }
                return;
            }
            if (box.stage == null || (tick % SEARCH_EVERY == 0 && !view.isShown)) {
                detach();
                return;
            }
            if (given) {
                return;
            }
            if (worked) {
                hide(); // every frame: the layout shows a part again when it draws it
            }
            if (tick % (steady ? SEARCH_EVERY : LOOK_EVERY) == 0) {
                settle();
            }
            if (tick % ASK_EVERY == 0) {
                ask();
            }
        }

        // the Help screen while it is shown
        private function attach():void {
            var c:Object = getDefinitionByName(COMPONENT_CLASS).find(COMPONENT_ID);
            var v:Object = c != null ? c.view : null;
            if (v == null || getQualifiedClassName(v).indexOf("HelpView") < 0 || !v.isShown) {
                return;
            }
            var dc:DisplayObjectContainer = v.displayContainer as DisplayObjectContainer;
            if (dc == null || dc.stage == null) {
                return;
            }
            view = v;
            box = dc;
            since = tick;
            box.addEventListener(Event.REMOVED_FROM_STAGE, onBoxGone, false, 0, false);
        }

        // The screen in the container's units: its frame, title and header strip with the body (the old page and its videos);
        // the body alone when the frame reaches over more of the window than a screen does. Null until the body is drawn.
        private function screen():Rectangle {
            var b:Object = view.bodyView;
            var w:Object = b != null ? b.webView : null;
            var v:Object = b != null ? b.video1 : null;
            if (w == null || v == null || w.stage == null || !(w.textureWidth > 0) || !(w.textureHeight > 0)) {
                return null;
            }
            var a:Point = box.globalToLocal(w.parent.localToGlobal(new Point(w.x, w.y)));
            var z:Point = box.globalToLocal(w.parent.localToGlobal(new Point(v.x + v.width, w.y + w.textureHeight)));
            var body:Rectangle = new Rectangle(a.x, a.y, z.x - a.x, z.y - a.y);
            a = box.globalToLocal(new Point(0, 0));
            z = box.globalToLocal(new Point(box.stage.stageWidth, box.stage.stageHeight));
            var win:Rectangle = new Rectangle(a.x, a.y, z.x - a.x, z.y - a.y);
            var r:Rectangle = body;
            for each (var o:DisplayObject in frame()) {
                var q:Rectangle = o.getBounds(box);
                if (q.width > 0 && q.height > 0) {
                    r = r.union(q);
                }
            }
            r = r.intersection(win);
            if (r.height > win.height * MOST) {
                r = body.intersection(win);
            }
            return r.width > 400 && r.height > 200 ? r : null;
        }

        // the screen's own frame, title and header strip, those that are drawn
        private function frame():Array {
            var out:Array = [];
            for each (var name:String in ["contentFrameProxy", "contentFrameHeaderProxy", "pageTitleProxy"]) {
                try {
                    var d:DisplayObject = view[name].display as DisplayObject;
                    if (d != null && d.stage != null) {
                        out.push(d);
                    }
                } catch (err:Error) {
                }
            }
            return out;
        }

        // The screen opens with a motion and follows the window's size: the page takes its place when the screen stays at
        // one, because every new size of the view draws the whole page anew.
        private function settle():void {
            var r:Rectangle = screen();
            if (r == null) {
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
            if (pane == null) {
                pane = new WebPane("/help.html?embed=1", "HelpPage_Web");
                box.addChild(pane);
                since = tick;
            }
            if (area == null || apart(r, area, SLIP)) {
                area = r;
                pane.place(r);
            }
            pane.fit();
            steady = true;
        }

        private static function apart(a:Rectangle, b:Rectangle, by:Number):Boolean {
            return Math.abs(a.x - b.x) > by || Math.abs(a.y - b.y) > by || Math.abs(a.width - b.width) > by ||
                Math.abs(a.height - b.height) > by;
        }

        private function ask():void {
            if (pane != null) {
                pane.ask();
                if (pane.state == "ok") {
                    broken = 0;
                    worked = true;
                    if (!pane.shown) {
                        hide();
                        pane.show();
                    }
                    obey(pane.order);
                    return;
                }
            }
            var bad:Boolean = pane != null && (pane.state == "old" || pane.state.indexOf("error: ") == 0);
            if (bad || ((pane == null || !pane.shown) && tick - since > GIVE_UP)) {
                note("page", "the game's own page: " + (pane == null ? "the screen has no size" : pane.state != "" ? pane.state :
                    "no answer") + (pane != null ? ", load state " + pane.loadState : ""));
                worked = false;
                broken++;
                giveBack();
                given = true;
            }
        }

        private function obey(order:String):void {
            if (order == "") {
                return;
            }
            var done:Boolean = order == "play" ? TopBar.play() : order == "options" ? TopBar.options() :
                order == "guides" ? TopBar.open(TopBar.COLLECTION) : order == "bug" ? reportBug() : false;
            if (!done) {
                note("order " + order, "not opened: " + order);
            }
        }

        private static function reportBug():Boolean {
            try {
                if (getDefinitionByName("BugReport").open()) {
                    return true;
                }
            } catch (err:Error) {
            }
            var m:Object = TopBar.find();
            if (m == null) {
                return false;
            }
            m.ext.OnBugClicked();
            return true;
        }

        // the frame and the body: its own container, its layout's root box and the screen's box for it (as ProfilePage.hide)
        private function hide():void {
            for each (var d:DisplayObject in frame()) {
                conceal(d);
            }
            var v:Object = view.bodyView;
            if (v != null) {
                conceal(v.displayContainer as DisplayObject);
                if (v.viewLayout != null) {
                    conceal(v.viewLayout.layoutRoot as DisplayObject);
                }
                conceal(v.parentContainer as DisplayObject);
            }
            if (pane != null && box.getChildIndex(pane) != box.numChildren - 1) {
                box.setChildIndex(pane, box.numChildren - 1);
            }
        }

        // never a box that our page lies in
        private function conceal(o:DisplayObject):void {
            if (o == null || !o.visible || o == pane || o == box) {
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
            for each (var h:Object in hidden) {
                try {
                    h.visible = true;
                } catch (err:Error) {
                }
            }
            hidden = [];
            if (pane != null) {
                pane.drop();
                pane = null;
            }
        }

        private function detach():void {
            giveBack();
            if (box != null) {
                box.removeEventListener(Event.REMOVED_FROM_STAGE, onBoxGone);
            }
            view = null;
            box = null;
            area = null;
            next = null;
            same = 0;
            steady = false;
            given = false;
            offSince = tick;
        }

        private function onBoxGone(e:Event):void {
            detach();
        }

        // one Assert line per reason in the game's log
        private static function note(key:String, text:String):void {
            if (noted[key]) {
                return;
            }
            noted[key] = true;
            try {
                ExternalInterface.call("Assert", "HelpPage: " + text.substr(0, 200));
            } catch (err:Error) {
            }
        }
    }
}

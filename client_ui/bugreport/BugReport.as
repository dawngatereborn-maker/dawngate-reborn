// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 the OpenDawngateServer contributors.
//
// The Bug Report window: the top bar's bug button (and the Help page's "Report a bug") opens the server's page
// common/bug.html in one of the game's web views, over the dimmed menus. Its report goes up the UI channel
// (bug.report -> bug.sent {number} or bug.failed {why}; server/internal/bugreport), so the server knows the player by
// their login.
//
// The game's own window (BugReportUI.swf, a page and a server of 2014 that are gone) is left as it is: the class takes the
// button's click before the top bar does, and hands it on (ext.OnBugClicked) when our page can't be used.
//
// The channel is open only while the window is. What a player wrote and didn't send is kept until the client closes.
//
// Off switch: dgweb.json (the web root's file, Battlegrounds/) with a line "bugreport<TAB>off".
package {
    import flash.display.DisplayObject;
    import flash.display.DisplayObjectContainer;
    import flash.display.MovieClip;
    import flash.display.Sprite;
    import flash.display.Stage;
    import flash.events.Event;
    import flash.external.ExternalInterface;
    import flash.geom.Rectangle;
    import flash.utils.getDefinitionByName;
    import opendawngate.ServerChannel;
    import opendawngate.TopBar;
    import opendawngate.WebPane;

    public class BugReport extends MovieClip {
        private static const JSON_CLASS:String = "com.adobe.serialization.json.JSON";
        private static const CLICK:String = "buttonClick"; // scaleform.clik.events.ButtonEvent.CLICK
        private static const FIND_EVERY:int = 60;     // frames between looks for the top bar while there is none
        private static const ASK_EVERY:int = 4;       // frames between looks at the page's word
        private static const GIVE_UP:int = 240;       // frames for the page's first "ok"
        private static const SEND_WAIT:int = 600;     // frames the server has for its answer
        private static const WIN_W:Number = 1307;     // the window, in a 1920 x 1080 one
        private static const WIN_H:Number = 760;
        private static const SHADE:Number = .72;
        private static var self:BugReport = null;     // a strong reference (the code movie is on no stage)
        private static var noted:Object = {};

        private var tick:int = 0;
        private var bar:DisplayObjectContainer = null;
        private var button:DisplayObject = null;
        private var layer:Sprite = null;              // the shade with the window on it, over all of the stage's own
        private var pane:WebPane = null;
        private var wide:int = 0;                     // the stage's size the window is laid out for
        private var high:int = 0;
        private var since:int = 0;
        private var channel:ServerChannel = null;
        private var report:Object = null;             // on its way: until the server answers
        private var told:Boolean = false;             // it was sent up the channel
        private var sentAt:int = 0;
        private var draft:String = "null";            // the page's own JSON of what was written and not sent
        private var broken:Boolean = false;           // the page can't be used in this run

        public function BugReport() {
            self = this;
            mouseEnabled = false;
            mouseChildren = false;
            WebPane.load();
            addEventListener(Event.ENTER_FRAME, onFrame, false, 0, false);
        }

        // for the Help page; false when the window can't open
        public static function open():Boolean {
            return self != null && self.start();
        }

        private function onFrame(e:Event):void {
            tick++;
            try {
                if (button == null || button.stage == null) {
                    if (layer != null) {
                        finish(); // a match or the login took the menus' place
                    }
                    if (tick % FIND_EVERY == 0) {
                        hold();
                    }
                } else if (layer != null) {
                    step();
                }
            } catch (err:Error) {
                note("step", err.message);
                broken = true;
                finish();
            }
        }

        // the top bar's bug button: our listener runs before the bar's own
        private function hold():void {
            if (button != null) {
                button.removeEventListener(CLICK, onBug);
                button = null;
            }
            bar = TopBar.find();
            if (bar != null) {
                button = bar.getChildByName("mcButtonBug");
                button.addEventListener(CLICK, onBug, false, 1000, false);
            }
        }

        private function onBug(e:Event):void {
            var ours:Boolean = false;
            try {
                ours = start();
            } catch (err:Error) {
                note("open", err.message);
                broken = true;
                finish();
            }
            if (ours) {
                e.stopImmediatePropagation();
            }
        }

        private function start():Boolean {
            if (layer != null) {
                return true;
            }
            var s:Stage = TopBar.frontStage();
            if (broken || s == null || button == null || button.stage == null || !WebPane.ready("bugreport")) {
                return false;
            }
            layer = new Sprite();
            s.addChild(layer);
            pane = new WebPane("/bug.html?embed=1", "BugReport_Web");
            layer.addChild(pane);
            wide = high = 0;
            since = tick;
            lay();
            return true;
        }

        // the shade over the whole window, and ours in its middle, as large as the menus are drawn
        private function lay():void {
            var s:Stage = layer.stage;
            if (s.stageWidth == wide && s.stageHeight == high) {
                return;
            }
            wide = s.stageWidth;
            high = s.stageHeight;
            layer.graphics.clear();
            layer.graphics.beginFill(0x000000, SHADE);
            layer.graphics.drawRect(0, 0, wide, high);
            layer.graphics.endFill();
            var k:Number = Math.min(wide / 1920, high / 1080);
            var w:int = Math.round(WIN_W * k);
            var h:int = Math.round(WIN_H * k);
            pane.place(new Rectangle(Math.round((wide - w) / 2), Math.round((high - h) / 2), w, h));
        }

        private function step():void {
            var s:Stage = layer.stage;
            if (s.getChildIndex(layer) != s.numChildren - 1) {
                s.setChildIndex(layer, s.numChildren - 1);
            }
            lay();
            if (report != null) {
                send();
            }
            if (tick % ASK_EVERY != 0) {
                return;
            }
            pane.ask();
            if (pane.state == "ok") {
                if (!pane.shown) {
                    welcome();
                }
                if (pane.order == "close") {
                    finish();
                } else if (pane.order == "send") {
                    take();
                }
            } else if (pane.state == "old" || pane.state.indexOf("error: ") == 0 || tick - since > GIVE_UP) {
                note("page", "the game's own window: " + (pane.state != "" ? pane.state : "no answer") + ", load state " + pane.loadState);
                broken = true;
                var b:Object = bar;
                finish();
                if (b != null) {
                    b.ext.OnBugClicked();
                }
            }
        }

        private function welcome():void {
            var name:String = "";
            try {
                name = String(ExternalInterface.call("MaxisChat.GetLocalUser").m_persona);
            } catch (err:Error) {
                note("name", "no player's name: " + err.message);
            }
            pane.tell("dgBug", json().encode(name) + "," + draft);
            pane.show();
            if (name != "") {
                channel = new ServerChannel();
                channel.on("bug.sent", onSent);
                channel.on("bug.failed", onFailed);
                channel.open(name);
            }
        }

        // ---- the report ----

        private function take():void {
            try {
                report = json().decode(pane.read("dgReport"));
            } catch (err:Error) {
                note("report", err.message);
            }
            told = false;
            sentAt = tick;
            if (report == null) {
                failed("");
            }
        }

        // as soon as the channel is open; the page hears of a server that doesn't answer
        private function send():void {
            if (!told && channel != null) {
                told = channel.call("bug.report", report);
            }
            if (tick - sentAt > SEND_WAIT) {
                failed("");
            }
        }

        private function onSent(d:Object):void {
            if (report != null && pane != null && d != null && d.key == report.key) {
                report = null;
                pane.tell("dgSent", String(uint(d.number)));
            }
        }

        private function onFailed(d:Object):void {
            if (report != null) {
                failed(d != null && d.why == "busy" ? "busy" : "");
            }
        }

        private function failed(why:String):void {
            report = null;
            pane.tell("dgFailed", "'" + why + "'");
        }

        private function finish():void {
            if (pane != null) {
                try {
                    if (pane.shown) {
                        var d:String = pane.read("dgReport");
                        draft = d.charAt(0) == "{" ? d : "null";
                    }
                } catch (err:Error) {
                }
                pane.drop();
                pane = null;
            }
            if (channel != null) {
                channel.close();
                channel = null;
            }
            report = null;
            if (layer != null && layer.parent != null) {
                layer.parent.removeChild(layer);
            }
            layer = null;
        }

        private static function json():Object {
            return getDefinitionByName(JSON_CLASS);
        }

        // one Assert line per reason in the game's log
        private static function note(key:String, text:String):void {
            if (noted[key]) {
                return;
            }
            noted[key] = true;
            try {
                ExternalInterface.call("Assert", "BugReport: " + text.substr(0, 200));
            } catch (err:Error) {
            }
        }
    }
}

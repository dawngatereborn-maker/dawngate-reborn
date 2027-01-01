// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 the OpenDawngateServer contributors.
//
// Options, Game tab: "Level Up on Click or Key Press" (HudBar does the clicks, Dawngate.exe's keylearn piece the keys).
// One of the tab's own check boxes, beside "Attack Move on Cursor". The answer is kept with the account (hud.prefs
// {clicklevel}); the box is only there once the server said what it is, so an older server or a lost connection shows
// nothing. A click is kept at once, like the HUD's own switches: Save and Cancel are the game's and don't know it.
package {
    import flash.display.DisplayObject;
    import flash.display.DisplayObjectContainer;
    import flash.display.MovieClip;
    import flash.events.Event;
    import flash.external.ExternalInterface;
    import flash.utils.getDefinitionByName;
    import opendawngate.ServerChannel;

    public class ClickLevelOption extends MovieClip {
        private static const SKIN:String = "Options_GameSetCheckBox";
        private static const NAME:String = "DgClickLevel";
        private static const LABEL:String = "Level Up on Click or Key Press";
        private static const BOX_X:Number = 610;
        private static const BOX_Y:Number = 200;

        private var channel:ServerChannel = null;
        private var box:Object = null;
        private var kept:Boolean = false; // what the server has
        private var ticks:int = 0;

        public function ClickLevelOption() {
            super();
            mouseEnabled = false;
            addEventListener(Event.ENTER_FRAME, onTick, false, 0, false);
        }

        // four looks a second; the connection is only there while the tab is on the screen
        private function onTick(e:Event):void {
            if (++ticks % 15 != 0) {
                return;
            }
            try {
                if (!shown()) {
                    if (channel != null) {
                        channel.close();
                        channel = null;
                        drop(); // the next opening asks again
                    }
                    return;
                }
                if (channel == null) {
                    var me:String = localName();
                    if (me == "") {
                        return;
                    }
                    channel = new ServerChannel();
                    channel.on("hello", function (d:Object):void {
                        if (channel != null) {
                            channel.call("hud.prefs", {});
                        }
                    });
                    channel.on("hud.prefs", onPrefs);
                    channel.open(me);
                    return;
                }
                if (box != null && Boolean(box.selected) != kept) {
                    if (channel.call("hud.prefs.set", {clicklevel: Boolean(box.selected)})) {
                        kept = Boolean(box.selected);
                    } else {
                        box.selected = kept; // not connected: it isn't kept, so it doesn't look kept
                    }
                }
            } catch (err:Error) {
                removeEventListener(Event.ENTER_FRAME, onTick);
                try {
                    ExternalInterface.call("Assert", "ClickLevelOption: " + err.message);
                } catch (err2:Error) {
                }
            }
        }

        private function onPrefs(d:Object):void {
            if (d == null || !(d.clicklevel is String) || parent == null) {
                return;
            }
            var on:Boolean = d.clicklevel == "on";
            if (box == null) {
                var c:Class = getDefinitionByName(SKIN) as Class;
                box = new c();
                box.name = NAME;
                box.autoSize = "none";
                box.data = "";
                box.enabled = true;
                box.focusable = true;
                box.label = LABEL;
                box.visible = true;
                box.x = BOX_X;
                box.y = BOX_Y;
                box.selected = on;
                addChild(box as DisplayObject); // in us, not in the tab: Save stores every check box of the tab itself
            } else if (Boolean(box.selected) == kept) { // not over a click that is on its way
                box.selected = on;
            }
            kept = on;
        }

        private function drop():void {
            var b:DisplayObject = box as DisplayObject;
            if (b != null && b.parent != null) {
                b.parent.removeChild(b);
            }
            box = null;
        }

        private function shown():Boolean {
            if (stage == null) {
                return false;
            }
            for (var o:DisplayObject = parent; o != null; o = o.parent) {
                if (!o.visible) {
                    return false;
                }
            }
            return true;
        }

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
    }
}

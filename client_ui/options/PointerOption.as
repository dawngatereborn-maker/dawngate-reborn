// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 the OpenDawngateServer contributors.
//
// Options, Game tab: "Modern Pointer" and "Large Pointer", above the mouse sensitivity. Both are the game's own kind of
// option (OptionModernPointer, OptionLargePointer in the config and in Dawngate.exe's table), so the boxes stand in the tab
// itself: the game's Save, Cancel and Reset to Defaults treat them as its own. An exe that doesn't know them shows none.
package {
    import flash.display.DisplayObject;
    import flash.display.DisplayObjectContainer;
    import flash.display.MovieClip;
    import flash.events.Event;
    import flash.external.ExternalInterface;
    import flash.utils.getDefinitionByName;

    public class PointerOption extends MovieClip {
        private static const SKIN:String = "Options_GameSetCheckBox";
        private static const NAMES:Array = ["OptionModernPointer", "OptionLargePointer"];
        private static const LABELS:Array = ["Modern Pointer", "Large Pointer"];
        private static const BOX_X:Array = [404, 610];
        private static const BOX_Y:Number = 120;

        private var tries:int = 120;

        public function PointerOption() {
            super();
            mouseEnabled = false;
            mouseChildren = false;
            addEventListener(Event.ENTER_FRAME, onTick, false, 0, false);
        }

        private function onTick(e:Event):void {
            var done:Boolean = true;
            try {
                done = make();
            } catch (err:Error) {
                try {
                    ExternalInterface.call("Assert", "PointerOption: " + err.message);
                } catch (err2:Error) {
                }
            }
            if (done || --tries <= 0) {
                removeEventListener(Event.ENTER_FRAME, onTick);
            }
        }

        // true: nothing left to do
        private function make():Boolean {
            var tab:DisplayObjectContainer = parent;
            if (tab == null) {
                return false;
            }
            var now:Object = ExternalInterface.call("Options.GetGameSettings", false);
            if (now == null) {
                return false;
            }
            var c:Class = getDefinitionByName(SKIN) as Class;
            for (var i:int = 0; i < NAMES.length; i++) {
                var n:String = NAMES[i];
                if (!(now[n] is Boolean) || tab.getChildByName(n) != null) {
                    continue;
                }
                var b:Object = new c();
                b.name = n;
                b.autoSize = "none";
                b.data = "";
                b.enabled = true;
                b.focusable = true;
                b.label = LABELS[i];
                b.visible = true;
                b.x = BOX_X[i];
                b.y = BOX_Y;
                b.selected = Boolean(now[n]);
                Object(tab)[n] = b; // the game finds its boxes by name on the tab
                tab.addChild(b as DisplayObject);
            }
            return true;
        }
    }
}

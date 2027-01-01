// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 the OpenDawngateServer contributors.
package opendawngate {
    import flash.display.DisplayObjectContainer;
    import flash.display.Stage;
    import flash.utils.getDefinitionByName;

    // The main menu's top bar, another movie's (MainMenuUI.gfx, maxis.MainMenu): found by its own buttons' names on the front
    // end's stage, and its screens opened as its buttons open them.
    public class TopBar {
        public static const COLLECTION:int = 12;     // MainMenu.kMenuOption_Collection
        private static const BUTTONS:int = 8;        // mcButton0 and on
        private static const FIND_MAX:int = 1500;    // objects looked at in one search
        private static const FIND_DEPTH:int = 7;
        private static var held:DisplayObjectContainer = null;

        // the bar on the stage, null while there is none (a match, the login)
        public static function find():DisplayObjectContainer {
            if (held != null && held.stage != null) {
                return held;
            }
            held = null;
            var s:Stage = frontStage();
            if (s == null) {
                return null;
            }
            // breadth first; the search ends at a match's HUD
            var q:Array = [s], depths:Array = [0], seen:int = 0;
            for (var at:int = 0; at < q.length && seen < FIND_MAX; at++) {
                var c:DisplayObjectContainer = q[at];
                for (var i:int = 0; i < c.numChildren; i++) {
                    var k:DisplayObjectContainer = c.getChildAt(i) as DisplayObjectContainer;
                    seen++;
                    if (k == null) {
                        continue;
                    }
                    if (k.name == "hud") {
                        return null;
                    }
                    if (k.getChildByName("mcButtonBug") != null && k.getChildByName("mcButtonSettings") != null) {
                        held = k;
                        return k;
                    }
                    if (depths[at] < FIND_DEPTH) {
                        q.push(k);
                        depths.push(depths[at] + 1);
                    }
                }
            }
            return null;
        }

        public static function frontStage():Stage {
            try {
                var c:Class = getDefinitionByName("com.gravity.framework.core.IStageController") as Class;
                return getDefinitionByName("com.gravity.framework.core.inject.GInjector").getInstance(c).stage as Stage;
            } catch (err:Error) {
            }
            return null;
        }

        // A screen of the bar's own buttons, told to the game as MainMenu._OnMenuItemClicked does; false when it isn't there
        public static function open(id:int):Boolean {
            var m:Object = find();
            for (var i:int = 0; m != null && i < BUTTONS; i++) {
                var b:Object = DisplayObjectContainer(m).getChildByName("mcButton" + i);
                if (b != null && b.data != null && b.data.id == id) {
                    m.ext.OnMainOptionClicked(b.data.id);
                    m.invalidateActiveMenuOptionId();
                    return true;
                }
            }
            return false;
        }

        // the Options window, as the gear opens it
        public static function options():Boolean {
            var m:Object = find();
            if (m == null) {
                return false;
            }
            m.ext.OnSettingsClicked();
            m.invalidateActiveMenuOptionId();
            return true;
        }

        // the PLAY screen, as its button opens it
        public static function play():Boolean {
            var m:Object = find();
            if (m == null || m.mcButtonPlay == null || !m.mcButtonPlay.enabled) {
                return false;
            }
            m.ext.OnPlayButtonClicked();
            m.invalidateActiveMenuOptionId();
            return true;
        }
    }
}

// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 the OpenDawngateServer contributors.
package opendawngate {
    import flash.display.DisplayObject;
    import flash.display.Sprite;
    import flash.events.Event;
    import flash.events.IOErrorEvent;
    import flash.geom.Rectangle;
    import flash.net.URLLoader;
    import flash.net.URLRequest;
    import flash.utils.getDefinitionByName;

    // One of the server's pages (common/<page>.html) in one of the game's own web views (maxis.WebView), drawn 1:1 in window
    // pixels at a place of its parent. It stays clear until show(): a page that can't be used is never seen.
    //
    //     WebPane.load();                                   // once: the web root from Battlegrounds/dgweb.json
    //     pane = new WebPane("/help.html", "HelpPage_Web"); // when WebPane.ready("help")
    //     box.addChild(pane); pane.place(area);
    //     pane.ask();                                       // now and then: pane.state, pane.order
    //     pane.drop();                                      // with its screen
    //
    // The page answers window.dgAsk() with "<state>|<order>": the state is "" while it loads, "ok", or "error: <text>"; an
    // order is what a button of it wants from the class, told once. "old" is our own word for a page that didn't load.
    public class WebPane extends Sprite {
        private static const CONFIG:String = "Battlegrounds/dgweb.json"; // AfterActionTabs' file (moviepatch.WebRootFile)
        private static const MAGIC:String = "dawngate-web\t1";
        private static const LOAD_FAIL:uint = 4; // maxis.WebView.kLoadFail
        private static var common:String = null;
        private static var offs:Object = {};     // the names with a line "<name><TAB>off" in the file
        private static var loader:URLLoader = null;

        public var state:String = "";
        public var order:String = "";
        public var loadState:uint = 0;
        private var web:Object = null;
        private var address:String;
        private var wide:Number = 0;
        private var high:Number = 0;
        private var scale:Number = 0;

        public static function load():void {
            if (loader != null) {
                return;
            }
            loader = new URLLoader();
            loader.addEventListener(Event.COMPLETE, function (e:Event):void { parse(String(loader.data)); });
            loader.addEventListener(IOErrorEvent.IO_ERROR, function (e:Event):void { });
            try {
                loader.load(new URLRequest(CONFIG));
            } catch (err:Error) {
            }
        }

        // the web root is known, and the page isn't switched off
        public static function ready(name:String):Boolean {
            return common != null && !offs.hasOwnProperty(name);
        }

        // http or https, with nothing in it that could end a script's string
        private static function webAddress(u:String):Boolean {
            return (u.indexOf("http://") == 0 && u.length > 7 || u.indexOf("https://") == 0 && u.length > 8) &&
                Str.only(u, Str.LETTERS + Str.DIGITS + "-._~:/?#[]@!$&()*+,;=%", 8, 400);
        }

        private static function parse(text:String):void {
            var lines:Array = Str.lines(text);
            var u:String = null;
            if (lines.length < 2 || lines[0] != MAGIC) {
                return;
            }
            for each (var line:String in lines) {
                var f:Array = line.split("\t");
                if (f.length != 2) {
                    continue;
                }
                if (f[1] == "off") {
                    offs[f[0]] = true;
                } else if (f[0] == "common") {
                    u = String(f[1]);
                    while (u.charAt(u.length - 1) == "/") {
                        u = u.substr(0, u.length - 1);
                    }
                }
            }
            if (u != null && webAddress(u)) {
                common = u;
            }
        }

        public function WebPane(page:String, texture:String) {
            address = common + page;
            alpha = 0;
            mouseEnabled = false;
            mouseChildren = false;
            web = new (getDefinitionByName("maxis.WebView") as Class)();
            web.textureName = texture;
            web.allowBackspaceNavigation = false;
            addChild(web as DisplayObject);
        }

        // At r, in the parent's units. The page is loaded at its first place, when the view has its size.
        public function place(r:Rectangle):void {
            x = r.x;
            y = r.y;
            wide = r.width;
            high = r.height;
            scale = 0;
            fit();
        }

        // the view as large as its place is in window pixels, and drawn back to the place's own units
        public function fit():void {
            if (web == null || parent == null || stage == null) {
                return;
            }
            var s:Number = parent.transform.concatenatedMatrix.a;
            if (!(s > 0) || Math.abs(s - scale) < 0.0001) {
                return;
            }
            scale = s;
            scaleX = scaleY = 1 / s;
            web.textureWidth = Math.round(wide * s);
            web.textureHeight = Math.round(high * s);
            if (address != null) {
                web.loadURL(address);
                address = null;
            }
        }

        public function ask():void {
            order = "";
            if (web == null || address != null) {
                return;
            }
            loadState = uint(web.loadState);
            if (loadState == LOAD_FAIL) {
                state = "old";
                return;
            }
            var r:Object = web.executeJavascriptWithResult("window.dgAsk ? dgAsk() : ''");
            var at:int = r is String ? String(r).indexOf("|") : -1;
            state = at >= 0 ? String(r).substr(0, at) : "";
            order = at >= 0 ? String(r).substr(at + 1) : "";
        }

        // the page's own script, for a function of it that may be missing in an older one: window.<name> && <name>(<args>)
        public function tell(name:String, args:String = ""):void {
            if (web != null && address == null) {
                web.executeJavascript("window." + name + " && " + name + "(" + args + ")");
            }
        }

        // what a function of the page answers, "" without one
        public function read(name:String):String {
            var r:Object = web != null && address == null ? web.executeJavascriptWithResult("window." + name + " ? " + name + "() : ''") : null;
            return r is String ? String(r) : "";
        }

        public function show():void {
            alpha = 1;
            mouseChildren = true;
        }

        public function get shown():Boolean {
            return alpha > 0;
        }

        // the engine's view and its texture go too
        public function drop():void {
            if (web != null) {
                try {
                    web.clear();
                } catch (err:Error) {
                }
                web = null;
            }
            if (parent != null) {
                parent.removeChild(this);
            }
        }
    }
}

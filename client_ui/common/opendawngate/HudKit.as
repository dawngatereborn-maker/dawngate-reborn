// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 the OpenDawngateServer contributors.
//
// What the HUD rework's classes share (client_ui/hud: HudBar, HudShaper, HudScore, HudTeam, HudEnemies, HudMap). Each
// of them runs inside one of the game's HUD panels, which come from different movies, so they don't call each other: they
// agree through this file's fixed layout (the bar's sections, in the units of a 1920x1080 screen) and through the one
// settings file, HUD/dghud.json.
//
// Where the panels come from: the game builds them from the symbols of two art movies, CDN/swf/art/HUD_001_Source.gfx
// (ShaperPanel, TeamScorePanel) and HUD_002_Source.gfx (AbilityPanel, TeamPanel, EnemyTeamPanel, Minimap), not from the
// movies of the same names in UI/Scaleform/HUD. Our sprite is placed inside the symbol, so the panel is our `parent`.
//
// Art: nothing new. Every texture is a crop of one of the game's own HUD atlases, which any movie can load through
// the game's texture lookup (img://, as CollectionItems loads the shop's vim flame). If an atlas doesn't load, the
// frames fall back to flat shapes in the same colours, so the HUD still works.
//
// Placement: the classes don't move the panels themselves (the game positions them in draw() or PositionOnScreen, and would
// put them back). They move the panel's children: a target rectangle on the screen is turned into the panel's
// own units (globalToLocal), so whatever the game does with the panel, the children land where the layout says.
//
// Settings (HUD/dghud.json, written by the setup; moviepatch.HudSettings): "dawngate-hud<TAB>1", then
// "<key><TAB><value>" lines, then "end". Unknown keys are ignored, a missing file means the defaults.
package opendawngate {
    import flash.display.Bitmap;
    import flash.display.BitmapData;
    import flash.display.DisplayObject;
    import flash.display.DisplayObjectContainer;
    import flash.display.Graphics;
    import flash.display.Loader;
    import flash.events.MouseEvent;
    import flash.filters.GlowFilter;
    import flash.utils.getDefinitionByName;
    import flash.display.InteractiveObject;
    import flash.display.Shape;
    import flash.display.Sprite;
    import flash.display.Stage;
    import flash.events.Event;
    import flash.events.IOErrorEvent;
    import flash.events.SecurityErrorEvent;
    import flash.external.ExternalInterface;
    import flash.geom.Matrix;
    import flash.geom.Point;
    import flash.geom.Rectangle;
    import flash.net.URLLoader;
    import flash.net.URLRequest;
    import flash.text.TextField;
    import flash.text.TextFormat;
    import flash.utils.Dictionary;
    import flash.utils.getQualifiedClassName;
    import flash.utils.getTimer;
    import flash.utils.setTimeout;

    public class HudKit {
        public static const CONFIG:String = "HUD/dghud.json";
        public static const MAGIC:String = "dawngate-hud\t1";

        // the design screen every number below is in
        public static const DESIGN_W:Number = 1920;
        public static const DESIGN_H:Number = 1080;

        // the bottom bar (the mock's plate): one frame around three sections. HudShaper draws the left section (portrait
        // column) and the right one (items, consumables, ward, recall, vim); HudBar the middle (passive, Q W E R, D F G,
        // health and resource). Each section is relative to the plate's top left.
        public static const PLATE_W:Number = 682;
        public static const PLATE_H:Number = 120;
        public static const SPLIT_L:Number = 117;  // left section | middle
        public static const SPLIT_R:Number = 487;
        // the right section's end, from here (consumables, ward, Recall) drawn by HudBar under the ability panel's own
        // icons: ShaperPanel sits over AbilityPanel, so its frame covered the ward (build 11: "ward icon missing")
        public static const END_X:Number = 600;
        // the top right K/D/A strip's size (Decade, build 13: smaller, so the portrait rows get the room)
        public static const STRIP_K:Number = 0.85; // build 16: 0.7 was hard to read  // middle | right section
        public static const BORDER_T:Number = 11;  // the frame's band, as the mock's border-image (11 11 10)
        public static const BORDER_S:Number = 11;
        public static const BORDER_B:Number = 10;

        // the frame material: the minimap frame's body (MiniMap_I4), the same stone and teal edge as the minimap and the
        // K/D/A strip. Slice insets in the atlas' pixels (the mock's border-image 18 18 16 18).
        //
        // Where the atlases are looked for, in order (atlas()): our own copy, which add_live_classes.py takes from the
        // player's HUD.snap into our archive (a texture at a path the game doesn't know loads through img://, as the
        // login art does); the released client's HUD art atlas, which holds the same pixels at the same place and is
        // loaded whenever the HUD is on the screen; the old HUD movie's atlas (older clients).
        public static const ATLAS_MINIMAP:Array = ["UI/Scaleform/HUD/dg/MiniMap_I4.dds",
            "UI/Scaleform/CDN/swf/art/HUD_002_Source_I1.dds", "UI/Scaleform/HUD/MiniMap_I4.dds"];
        // the team portrait frame (TeamPanel's mcBg) in the released HUD art atlas: the allies' own frame, also drawn
        // for the enemy cells (build 17: three builds of look-alikes never matched). Measured in the atlas: frame
        // 136,198 74x76 (with the ult socket), face 147-188 x 209-250, bar slots 147-188 x 254-257 and 261-264,
        // socket centre 198,212.5
        public static const ATLAS_TEAM:Array = ["UI/Scaleform/CDN/swf/art/HUD_002_Source_I1.dds"];
        // build 18: from x 138 (136 took in a speck of the neighbour)
        public static const TEAM_FRAME:Rectangle = new Rectangle(138, 198, 72, 76);
        public static const TEAM_FACE:Array = [9 / 72, 11 / 76, 42 / 72, 42 / 76];       // x, y, w, h fractions
        public static const TEAM_BARS:Array = [9 / 72, 56 / 76, 42 / 72, 11 / 76];       // both slots, HP over resource
        public static const TEAM_SOCKET:Array = [60 / 72, 14.5 / 76, 6.5 / 72];          // centre x, y, radius
        public static const TEAM_FACE_PX:Number = 42;                                     // the face in art pixels
        public static var portraitsByClick:Boolean = false; // the last change came from the switch: a late server answer can't undo it
        public static var portraitsChanged:Function = null; // HudTeam: lay out at once
        public static const MM_BODY:Rectangle = new Rectangle(36, 28, 89, 290);
        public static const MM_FRAME:Rectangle = new Rectangle(36, 0, 89, 318); // with the button band on top
        public static const BODY_SLICE:Array = [18, 18, 18, 16]; // left, top, right, bottom
        public static const FRAME_SLICE:Array = [18, 48, 18, 16];
        // flat fallback colours (sampled from MM_BODY)
        public static const FILL_RGB:uint = 0x1E2526;
        public static const EDGE_RGB:uint = 0x3FB7C9;
        public static const RIM_RGB:uint = 0x0B0F10;
        public static const BAND_TOP_RGB:uint = 0x343D3E;
        public static const BAND_BOTTOM_RGB:uint = 0x1A2021;
        public static const BEVEL_RGB:uint = 0x56635F;

        // the vim box (Decade, 2026-12-19): dark block, bright gold rim, off-white number and +vim/s
        public static const VIM_TEXT_RGB:uint = 0xF4E9CF;
        public static const VIM_RIM_RGB:uint = 0xD4A94A;
        public static const VIM_TOP_RGB:uint = 0x1D160C;
        public static const VIM_BOTTOM_RGB:uint = 0x0C0905;
        // the vim flame: ItemShopUI_I12 at 346,978 (as CollectionItems crops it); the released client's ShaperPanel art
        // atlas has the same flame at 479,972
        public static const ATLAS_SHOP_OWN:Array = ["UI/Scaleform/HUD/dg/ShopCut.dds"]; // that atlas from 344,768 on
        public static const ATLAS_SHOP_ART:Array = ["UI/Scaleform/CDN/swf/art/HUD_001_Source_I1.dds"];
        public static const VIM_FLAME:Rectangle = new Rectangle(2, 210, 20, 20);
        public static const VIM_FLAME_ART:Rectangle = new Rectangle(479, 972, 20, 20);
        // an empty slot (mock .slot): a thin grey-green edge, nearly black inside
        public static const SLOT_EDGE_RGB:uint = 0x4A5A58;
        public static const SLOT_FILL_RGB:uint = 0x0B0D0D;

        private static var cfg:Object = null;
        private static var cfgWaiters:Array = [];
        private static var cfgLoading:Boolean = false;
        private static var atlases:Object = {}; // key -> {bd, from, waiters, tries, busy}
        public static var atlasLog:Array = [];  // what each atlas load did, for the classes' debug box
        private static const ATLAS_TRIES:int = 6;      // rounds over the paths before the frames stay flat
        private static const ATLAS_RETRY_MS:int = 5000;

        // ---- settings ----

        // Calls back(cfg) once the settings file is read (or failed to read): an Object of string values.
        public static function settings(back:Function):void {
            if (cfg != null) {
                back(cfg);
                return;
            }
            cfgWaiters.push(back);
            if (cfgLoading) {
                return;
            }
            cfgLoading = true;
            var ld:URLLoader = new URLLoader();
            var done:Function = function (text:String):void {
                cfg = parse(text);
                var w:Array = cfgWaiters;
                cfgWaiters = [];
                for each (var f:Function in w) {
                    try { f(cfg); } catch (e:Error) {}
                }
            };
            ld.addEventListener(Event.COMPLETE, function (e:Event):void { done(String(ld.data)); });
            ld.addEventListener(IOErrorEvent.IO_ERROR, function (e:Event):void { done(""); });
            try {
                ld.load(new URLRequest(CONFIG));
            } catch (err:Error) {
                done("");
            }
        }

        public static function parse(text:String):Object {
            var o:Object = {};
            var lines:Array = Str.lines(text);
            if (lines.length < 2 || lines[0] != MAGIC) {
                return o;
            }
            for (var i:int = 1; i < lines.length && i < 200; i++) {
                var f:Array = String(lines[i]).split("\t");
                if (f.length == 2 && String(f[0]).length < 40 && String(f[1]).length < 80) {
                    o[f[0]] = String(f[1]);
                }
            }
            return o;
        }

        public static function num(c:Object, key:String, def:Number, lo:Number, hi:Number):Number {
            var v:Number = c != null && c[key] != undefined ? Number(c[key]) : NaN;
            if (isNaN(v)) {
                return def;
            }
            return Math.max(lo, Math.min(hi, v));
        }

        public static function str(c:Object, key:String, def:String):String {
            return c != null && c[key] != undefined ? String(c[key]) : def;
        }

        // A feature is on unless the file says "0" (a whole class: "<name>" 0, e.g. "bar 0").
        public static function on(c:Object, key:String):Boolean {
            return c == null || c[key] != "0";
        }

        // ---- the server ----

        // One connection for every HUD class of this VM (a player has 8 at most, and the front end's classes take their
        // own). Each class registers under its key: hello is called at every (re)connect, events is {name: Function}.
        private static var link:ServerChannel = null;
        private static var greet:Object = {};      // key -> Function
        private static var nameTries:int = 0;
        private static var nameAt:int = 0;
        private static var seenAt:int = 0;         // getTimer() when a HUD panel was last on the screen
        private static const NAME_TRIES:int = 60;  // looks for the player's name once a second, for a minute
        private static const AWAY_MS:int = 5000;   // no panel on the screen for this long: the match is over

        public static function listen(key:String, hello:Function, events:Object):void {
            if (link == null) {
                link = new ServerChannel();
                link.on("hello", function (d:Object):void {
                    for each (var f:Function in greet) {
                        try { f(); } catch (e:Error) {}
                    }
                });
            }
            greet[key] = hello;
            for (var ev:String in events) {
                link.on(ev, events[ev]);
            }
            if (link.isOpen) {
                hello();
            }
        }

        public static function call(method:String, args:Object):void {
            if (link != null) {
                link.call(method, args);
            }
        }

        public static function get connected():Boolean {
            return link != null && link.isOpen;
        }

        // Every HUD class calls this a few times a second with its panel. Opens the connection once the player's name
        // is known and closes it when the match is over (no panel on the screen).
        public static function pulse(panel:DisplayObject):void {
            if (link == null) {
                return;
            }
            var now:int = getTimer();
            if (onScreen(panel)) {
                seenAt = now;
                if (nameTries < NAME_TRIES && now - nameAt >= 1000) {
                    nameAt = now;
                    nameTries++;
                    var me:String = localName();
                    if (me != "") {
                        nameTries = NAME_TRIES;
                        link.open(me);
                    }
                }
            } else if (nameTries > 0 && now - seenAt > AWAY_MS) {
                nameTries = 0;
                link.close();
            }
        }

        public static function onScreen(o:DisplayObject):Boolean {
            if (o == null || o.stage == null) {
                return false;
            }
            for (; o != null; o = o.parent) {
                if (!o.visible) {
                    return false;
                }
            }
            return true;
        }

        // ---- geometry ----

        // The player's HUD scale: the released client's HUD Scale option (0.75 to 1.50), read where its own HudInfoPing
        // reads it, an index into the same steps. HudInfoPing puts each panel into a scaled sprite of its own; our
        // clips are placed on the screen, so they need the number itself. A client without the option answers with
        // the token: scale 1. A "scale" line in the settings file overrides it (a test).
        private static const SCALE_TOKEN:String = "^DG!HudScale";
        private static const SCALES:Array = [0.75, 0.8, 0.9, 1, 1.1, 1.25, 1.4, 1.5];
        private static const SCALE_EVERY:int = 1000; // ms between looks
        public static const SCALE_MIN:Number = 0.75;
        public static const SCALE_MAX:Number = 1.5;
        private static var scaleNow:Number = 1;
        private static var scaleAt:int = -SCALE_EVERY;

        public static function userScale(c:Object):Number {
            if (c != null && c["scale"] != undefined && !isNaN(Number(c["scale"]))) {
                return num(c, "scale", 1, SCALE_MIN, SCALE_MAX);
            }
            var now:int = getTimer();
            if (now - scaleAt >= SCALE_EVERY) {
                scaleAt = now;
                var k:String = "";
                try {
                    k = String(ExternalInterface.call("Global.ForceTranslateString", SCALE_TOKEN));
                } catch (err:Error) {
                }
                scaleNow = k.length == 1 && k >= "0" && k <= "7" ? SCALES[int(k)] : 1;
            }
            return scaleNow;
        }

        // The game's own screen rule, min(width / 1920, height / 1080) (getClientScaleForResolution("res1920x1080")).
        public static function screenScale(stage:Stage):Number {
            return stage == null ? 1 : Math.min(stage.stageWidth / DESIGN_W, stage.stageHeight / DESIGN_H);
        }

        // The HUD's scale on this screen: the mock's layout is in the units of a 1920x1080 screen and grows and shrinks
        // with the screen (min(width / 1920, height / 1080): 1.333 at 2560x1440, 2 at 4K), times the player's HUD scale.
        // The game's own panels stop growing at 1080p; ours don't, so a 1440p bar is as big on the screen as at 1080p.
        public static function scale(stage:Stage, c:Object):Number {
            return stage == null ? 1 : screenScale(stage) * hudFactor(userScale(c));
        }

        // build 22 (told to Decade): one growth for every panel. Above 100% at 0.4 strength (150% = 1.2, even steps:
        // 110% 1.04, 125% 1.1, 140% 1.16), below at half strength (75% = 0.875)
        public static function hudFactor(u:Number):Number {
            return u > 1 ? 1 + (u - 1) * 0.4 : 1 + (u - 1) * 0.5;
        }

        // Every panel root is a HUDElement with isSpectating. While watching, the game fills the bottom panels for the
        // player being watched, and the portraits of both teams (HudTeam: TeamPanel and EnemyTeamPanelSpectator).
        public static function spectating(root:Object):Boolean {
            try {
                return root != null && root["isSpectating"] === true;
            } catch (err:Error) {
            }
            return false;
        }

        // Spectators see this HUD too (Decade, 2026-12-26; from 2026-12-21 to then they kept the game's own layout).
        // Setting "spectator" 0: the game's own layout for them again.
        public static function standDown(root:Object, c:Object):Boolean {
            return !on(c, "spectator") && spectating(root);
        }

        // the player's persona, as the shop's ShopGuides finds it ("" until the chat knows it)
        public static function localName():String {
            try {
                var u:Object = ExternalInterface.call("MaxisChat.GetLocalUser");
                if (u != null && u.m_persona is String) {
                    var s:String = String(u.m_persona);
                    if (s.length < 1 || s.length > 64) {
                        return "";
                    }
                    for (var i:int = 0; i < s.length; i++) {
                        var ch:Number = s.charCodeAt(i);
                        if (!(ch >= 48 && ch <= 57 || ch >= 65 && ch <= 90 || ch >= 97 && ch <= 122 || ch == 95 || ch == 45)) {
                            return "";
                        }
                    }
                    return s;
                }
            } catch (err:Error) {
            }
            return "";
        }

        // The plate's rectangle on the screen: centred, flush with the bottom edge.
        public static function plate(stage:Stage, s:Number):Rectangle {
            var w:Number = PLATE_W * s, h:Number = PLATE_H * s;
            return new Rectangle(Math.round(stage.stageWidth * 0.5 - w * 0.5), Math.round(stage.stageHeight - h), w, h);
        }

        // Puts a clip so that the bounds it had when first seen (nat, in its own units at scale 1) cover the screen
        // rectangle r. Changes nothing when it is already there (the game's draw() isn't triggered by our no-ops).
        public static function place(clip:DisplayObject, nat:Rectangle, r:Rectangle):void {
            if (clip == null || clip.parent == null || nat == null || nat.width <= 0 || nat.height <= 0) {
                return;
            }
            var p:DisplayObjectContainer = clip.parent;
            var tl:Point = p.globalToLocal(new Point(r.x, r.y));
            var br:Point = p.globalToLocal(new Point(r.right, r.bottom));
            var sx:Number = (br.x - tl.x) / nat.width;
            var sy:Number = (br.y - tl.y) / nat.height;
            var x:Number = tl.x - nat.x * sx;
            var y:Number = tl.y - nat.y * sy;
            if (Math.abs(clip.x - x) > 0.25) clip.x = x;
            if (Math.abs(clip.y - y) > 0.25) clip.y = y;
            if (Math.abs(clip.scaleX - sx) > 0.002) clip.scaleX = sx;
            if (Math.abs(clip.scaleY - sy) > 0.002) clip.scaleY = sy;
        }

        // A clip's own bounds at scale 1 (what place() maps).
        public static function natural(clip:DisplayObject):Rectangle {
            return clip == null ? null : clip.getBounds(clip);
        }

        // A design rectangle (plate units) on the screen.
        public static function at(pl:Rectangle, s:Number, x:Number, y:Number, w:Number, h:Number):Rectangle {
            return new Rectangle(pl.x + x * s, pl.y + y * s, w * s, h * s);
        }

        // Moves a sprite of ours (drawn in screen pixels) so its 0,0 is the screen point g.
        public static function pin(sp:DisplayObject, g:Point):void {
            if (sp == null || sp.parent == null) {
                return;
            }
            var l:Point = sp.parent.globalToLocal(g);
            // over 1000 pixels: a player may round the points to a twentieth of a pixel
            var m:Point = sp.parent.globalToLocal(new Point(g.x + 1000, g.y + 1000));
            sp.x = l.x;
            sp.y = l.y;
            sp.scaleX = (m.x - l.x) / 1000;
            sp.scaleY = (m.y - l.y) / 1000;
        }

        // ---- groups ----

        public static const WRAP:String = "__dgHudWrap_"; // the names of HudInfoPing's scaling sprites

        // Gathers the named clips of host (all children of the first one's parent) into a holder Sprite of ours, at the
        // first one's depth, keeping where they are. From then on only the holder is moved and scaled: the game keeps
        // setting the clips' own x, y and scale (an XP fill, a bar's width) and that still works inside the holder. The
        // root's public variables still point at the same clips, so the game's calls reach them as before.
        // Returns {name, holder, ra (the first clip's bounds in the holder, or all of them with union, which fit() maps)}
        // or null. inner: the names of children of the first clip whose bounds (together) are ra instead, such as a
        // button's icon (a cooldown button's bounds take in its glow and frame, the mock's square is the icon).
        public static function group(host:Object, names:Array, union:Boolean = false, inner:Array = null):Object {
            var a:DisplayObject = host[names[0]] as DisplayObject;
            if (a == null || a.parent == null) {
                return null;
            }
            var p:DisplayObjectContainer = a.parent;
            if (p.name != null && p.name.indexOf(WRAP) == 0 && p.parent != null) {
                // the released client's HudInfoPing was first and has the clip in a scaled sprite of its own, which it
                // takes away with all it holds once the clip has left it
                p.parent.addChildAt(a, p.parent.getChildIndex(p));
                p = a.parent;
            }
            var holder:Sprite = new Sprite();
            // it holds the game's own buttons (abilities, spells, ward, level-up signs, minimap buttons): they must keep
            // their clicks, so only the holder itself is off (it draws nothing)
            holder.mouseEnabled = false;
            // the first clip's own name: the released client's classes find a panel by its children's names
            // (HudInfoPing.discoverPanels) and then use the panel's variables, which still point at the clips
            holder.name = names[0];
            p.addChildAt(holder, p.getChildIndex(a));
            var clips:Array = [];
            for each (var n:String in names) {
                var c:DisplayObject = host[n] as DisplayObject;
                if (c != null && c.parent == p) {
                    clips.push(c);
                }
            }
            // keep their stacking order
            clips.sort(function (x:DisplayObject, y:DisplayObject):int { return p.getChildIndex(x) - p.getChildIndex(y); });
            for each (var c2:DisplayObject in clips) {
                holder.addChild(c2);
            }
            var ra:Rectangle = union ? holder.getBounds(holder) : a.getBounds(holder);
            if (inner != null && a is DisplayObjectContainer) {
                var ir:Rectangle = null;
                for each (var iname:String in inner) {
                    var ic:DisplayObject = (a as DisplayObjectContainer).getChildByName(iname);
                    if (ic != null) {
                        var b:Rectangle = ic.getBounds(holder);
                        ir = ir == null ? b : ir.union(b);
                    }
                }
                if (ir != null && ir.width > 0 && ir.height > 0) {
                    ra = ir;
                }
            }
            return {name: names[0], holder: holder, anchor: a, ra: ra};
        }

        // Moves and scales a group's holder so its anchor's first bounds fit the screen rectangle r, keeping its
        // proportions, centred in r (stretch true: fills r exactly).
        public static function fit(grp:Object, r:Rectangle, stretch:Boolean = false):void {
            if (grp == null) {
                return;
            }
            var h:Sprite = grp.holder;
            var p:DisplayObjectContainer = h.parent;
            var ra:Rectangle = grp.ra;
            if (p == null || ra.width <= 0 || ra.height <= 0) {
                return;
            }
            var tl:Point = p.globalToLocal(new Point(r.x, r.y));
            var br:Point = p.globalToLocal(new Point(r.right, r.bottom));
            var w:Number = br.x - tl.x, hh:Number = br.y - tl.y;
            var kx:Number = w / ra.width, ky:Number = hh / ra.height;
            if (!stretch) {
                kx = ky = Math.min(kx, ky);
            }
            var x:Number = tl.x + (w - ra.width * kx) * 0.5 - ra.x * kx;
            var y:Number = tl.y + (hh - ra.height * ky) * 0.5 - ra.y * ky;
            if (Math.abs(h.x - x) > 0.25) h.x = x;
            if (Math.abs(h.y - y) > 0.25) h.y = y;
            if (Math.abs(h.scaleX - kx) > 0.002) h.scaleX = kx;
            if (Math.abs(h.scaleY - ky) > 0.002) h.scaleY = ky;
        }

        // ---- art ----

        // Calls back(bitmapData) once one of the paths (in order) loads through the game's texture lookup, or
        // back(null) when none does. A failed round is tried again a few times (a texture can come later in the match);
        // if one loads after back(null), back is called again with it, so a class goes from flat frames to the art.
        // atlasFrom(paths) says which path it was. Every load that fails goes to atlasLog (and to trace).
        public static function atlas(paths:*, back:Function):void {
            var list:Array = paths is Array ? paths as Array : [String(paths)];
            var key:String = list.join("|");
            var a:Object = atlases[key];
            if (a == null) {
                a = atlases[key] = {bd: null, from: "", waiters: [], tries: 0, busy: false, failed: false};
            }
            a.waiters.push(back);
            if (a.bd != null) {
                back(a.bd);
            } else if (a.failed) {
                back(null);
            }
            if (a.bd == null && !a.busy && a.tries < ATLAS_TRIES) {
                atlasRound(a, list, 0);
            }
        }

        public static function atlasFrom(paths:*):String {
            var a:Object = atlases[paths is Array ? (paths as Array).join("|") : String(paths)];
            return a != null ? a.from : "";
        }

        private static function atlasRound(a:Object, list:Array, i:int):void {
            if (i == 0) {
                a.busy = true;
                a.tries++;
            }
            if (i >= list.length) {
                a.busy = false;
                if (!a.failed) {
                    a.failed = true;
                    for each (var f0:Function in a.waiters) {
                        try { f0(null); } catch (e0:Error) {}
                    }
                }
                if (a.tries < ATLAS_TRIES) {
                    setTimeout(function ():void { if (a.bd == null && !a.busy) atlasRound(a, list, 0); }, ATLAS_RETRY_MS);
                }
                return;
            }
            var path:String = list[i];
            var ld:Loader = keep(new Loader());
            var next:Function = function (why:String):void {
                note("atlas " + path + ": " + why + " (round " + a.tries + ")");
                atlasRound(a, list, i + 1);
            };
            ld.contentLoaderInfo.addEventListener(Event.COMPLETE, function (e:Event):void {
                var bd:BitmapData = null;
                try {
                    var b:Bitmap = ld.content as Bitmap;
                    if (b != null) {
                        bd = b.bitmapData;
                    } else if (ld.width > 0) {
                        bd = new BitmapData(Math.ceil(ld.width), Math.ceil(ld.height), true, 0);
                        bd.draw(ld);
                    }
                } catch (err:Error) {
                    bd = null;
                }
                if (bd == null || bd.width < 64) {
                    next("loaded but empty");
                    return;
                }
                a.bd = bd;
                a.from = path;
                a.busy = false;
                note("atlas " + path + ": ok " + bd.width + "x" + bd.height);
                for each (var f:Function in a.waiters) {
                    try { f(bd); } catch (e2:Error) {}
                }
            });
            ld.contentLoaderInfo.addEventListener(IOErrorEvent.IO_ERROR, function (e:Event):void { next("not found"); });
            ld.contentLoaderInfo.addEventListener(SecurityErrorEvent.SECURITY_ERROR, function (e:Event):void { next("refused"); });
            try {
                ld.load(new URLRequest("img://" + path));
            } catch (err2:Error) {
                next("error " + err2.message);
            }
        }

        private static function note(line:String):void {
            trace("HudKit " + line);
            atlasLog.push(line);
            if (atlasLog.length > 12) {
                atlasLog.shift();
            }
        }

        // ---- what is really drawn (the real client showed our places off: bounds took in hidden children) ----

        // The bounds, in space, of what is drawn: visible children with alpha over 0.05, masks and empty texts left
        // out. Falls back to getBounds when nothing is found.
        public static function seen(o:DisplayObject, space:DisplayObject):Rectangle {
            var r:Rectangle = seenIn(o, space, 0);
            return r != null ? r : o.getBounds(space);
        }

        private static function seenIn(o:DisplayObject, space:DisplayObject, depth:int):Rectangle {
            if (o == null || !o.visible || o.alpha <= 0.05 || depth > 8) {
                return null;
            }
            var n:String = o.name != null ? o.name.toLowerCase() : "";
            if (n.indexOf("mask") >= 0 || n.indexOf("hit") >= 0) {
                return null;
            }
            var c:DisplayObjectContainer = o as DisplayObjectContainer;
            if (c == null || c.numChildren == 0) {
                var t:flash.text.TextField = o as flash.text.TextField;
                if (t != null && t.text == "") {
                    return null;
                }
                var b:Rectangle = o.getBounds(space);
                return b.width > 0 && b.height > 0 ? b : null;
            }
            var u:Rectangle = null;
            for (var i:int = 0; i < c.numChildren; i++) {
                var k:DisplayObject = c.getChildAt(i);
                var kr:Rectangle = seenIn(k, space, depth + 1);
                if (kr != null) {
                    u = u == null ? kr : u.union(kr);
                }
            }
            return u;
        }

        // Writes, once per tag, where the game really has a clip: x, y, scale, visible, its bounds and what is drawn
        // of it on the screen, and the same for its first children. For the next match's log ("HUDPROBE").
        private static var probed:Object = {};

        public static function probe(tag:String, o:DisplayObject, kids:Boolean = true):void {
            if (o == null || probed[tag] || o.stage == null) {
                return;
            }
            probed[tag] = true;
            log("HUDPROBE " + tag + " " + describe(o));
            var c:DisplayObjectContainer = o as DisplayObjectContainer;
            if (kids && c != null) {
                for (var i:int = 0; i < c.numChildren && i < 16; i++) {
                    log("HUDPROBE " + tag + " ." + describe(c.getChildAt(i)));
                }
            }
        }

        private static function describe(o:DisplayObject):String {
            var b:Rectangle = o.getBounds(o.stage);
            var v:Rectangle = seen(o, o.stage);
            return o.name + " xy=" + r1(o.x) + "," + r1(o.y) + " s=" + r1(o.scaleX) + "," + r1(o.scaleY) + " vis=" +
                (o.visible ? 1 : 0) + " a=" + r1(o.alpha) + " bounds=" + rs(b) + " drawn=" + rs(v);
        }

        private static function r1(n:Number):String {
            return String(Math.round(n * 100) / 100);
        }

        private static function rs(r:Rectangle):String {
            return Math.round(r.x) + "," + Math.round(r.y) + "," + Math.round(r.width) + "x" + Math.round(r.height);
        }

        // An error in one part of a class must not stop the rest (build 11: whole layouts seemed not to run): each
        // part runs in its own try, and its first error is logged once.
        private static var failed:Object = {};

        public static function fail(tag:String, err:Error):void {
            if (failed[tag]) {
                return;
            }
            failed[tag] = true;
            log("[dghud] error " + tag + ": " + (err != null ? err.message : "?"));
        }

        // a line for the game's log: trace (Scaleform prints it) and the client's Assert channel, as ShopGuides does
        // the measuring lines (HUDPROBE) are for test builds only
        public static const PROBES:Boolean = false;

        public static function log(line:String):void {
            if (!PROBES && line.indexOf("HUDPROBE") == 0) {
                return;
            }
            trace(line);
            try {
                flash.external.ExternalInterface.call("Assert", line.substr(0, 200));
            } catch (err:Error) {
            }
        }

        // ---- resource blocks ----

        // Blocks for ammo and stack resources (Decade, build 9: Renzo needs clear blocks). The game's own dividers
        // (SetResourceTicks, resourceChunks) didn't show in a 1.1.8 match, so the counts are the Shapers'
        // resourceChunks (hud-rework research, resource-bars): Renzo 5, Sakari 10, Kensu 2, Freia 2 halves. Raina
        // and every other Shaper stay smooth.
        public static const CHUNKS:Object = {Sculptor: 5, SnowQueen: 10, Savage: 2, Survivor: 2};
        private static var blockKeys:Dictionary = new Dictionary(true);

        // the Shaper's class from a portrait texture path: the folder after "heroes/", first letter upper case
        public static function classOf(url:String):String {
            if (url == null) {
                return "";
            }
            var low:String = url.toLowerCase().split("\\").join("/");
            var at:int = low.indexOf("heroes/");
            if (at < 0) {
                return "";
            }
            var rest:String = url.substr(at + 7);
            var end:int = 0;
            while (end < rest.length && end < 24) {
                var c:Number = rest.charCodeAt(end);
                if (!(c >= 65 && c <= 90 || c >= 97 && c <= 122)) {
                    break;
                }
                end++;
            }
            if (end < 2) {
                return "";
            }
            return rest.charAt(0).toUpperCase() + rest.substr(1, end - 1);
        }

        // A portrait folder's Shaper name, as HudInfoPing's SHAPER_MAP has it (its ally cooldown records are keyed by it)
        public static const SHAPER_NAMES:Object = {alpha: "Fenmore", artificer: "Petrus", artist: "Zeri",
            battlesisters: "Battle Sisters", bloodmage: "Viyana", creature: "Vex", dancer: "Ashabel", deepone: "Viridian",
            desecrator: "Desecrator", destroyer: "Destroyer", doll: "Mina", dreamer: "Dibs", druid: "Marah",
            enforcer: "Basko", golem: "Faris", guardian: "Raina", gunman: "Varion", highhuntress: "Nissa",
            hutank: "Flin & Sgt. Buttersworth", kingofmasks: "King of Masks", loremaster: "Zalgus",
            merchantprincess: "Mikella", ooze: "Ooze", otter: "Moya", outlaw: "Ronan", paladin: "Paladin",
            salousthepenitent: "Salous", penitent: "Salous", planeswalker: "Lillin", raider: "Kahgen", savage: "Kensu",
            sculptor: "Renzo", shadowassassin: "Kindra", shepherd: "Kel", skycaptain: "Tess", sloth: "Sloth",
            snowqueen: "Sakari", survivor: "Freia", tidalqueen: "Amarynth", warden: "Cerulean", warlockknight: "Voluc",
            weaponmaster: "Weapon Master", weaver: "Rezen"};

        // HudInfoPing's ally cooldown record for a teammate's portrait texture (its shared bus on the stage,
        // __dgPingBus.allyCD["s:<shaper>"], filled from the teammates' ~DS chat syncs): {r, atMs} or null.
        // r: -2 unknown, -1 not learned, 0 ready, else seconds left at atMs (getTimer, shared by the movies).
        public static function allyRecord(stage:Stage, url:String):Object {
            try {
                var c:String = classOf(url).toLowerCase();
                if (c.indexOf("pc_") == 0) {
                    c = c.substr(3);
                }
                var name:Object = SHAPER_NAMES[c];
                var bus:Object = stage != null ? stage.getChildByName("__dgPingBus") : null;
                if (name == null || bus == null || bus["allyCD"] == null) {
                    return null;
                }
                return bus["allyCD"]["s:" + String(name).toLowerCase()];
            } catch (err:Error) {
            }
            return null;
        }

        // Dark gaps over a HealthResource's resource track (hr: mcHpResource or a teammate's mcHealthRes), gapPx
        // screen pixels wide, n blocks; n < 2 takes them away. Redrawn only when n or the track's size changes.
        public static const BLOCK_RIM_RGB:uint = 0x8A6E3E;

        public static function resourceBlocks(hr:Object, n:int, gapPx:Number):void {
            var hc:DisplayObjectContainer = hr as DisplayObjectContainer;
            var track:DisplayObject = hr != null ? hr["mcResEmpty"] as DisplayObject : null;
            if (hc == null || track == null) {
                return;
            }
            var sh:Shape = hc.getChildByName("dgBlocks") as Shape;
            if (sh == null) {
                if (n < 2) {
                    return;
                }
                sh = new Shape();
                sh.name = "dgBlocks";
                hc.addChild(sh);
            }
            var b:Rectangle = track.getBounds(hc);
            var k:Number = Math.max(0.01, hc.transform.concatenatedMatrix.a);
            var key:String = n + "|" + Math.round(b.x) + "," + Math.round(b.width) + "," + Math.round(b.height) + "|" + Math.round(k * 100);
            if (blockKeys[sh] == key) {
                return;
            }
            blockKeys[sh] = key;
            sh.graphics.clear();
            if (n < 2) {
                return;
            }
            // build 11: at 0 of 5 the dark blocks read as one bar, so each block gets a rim and the gaps are wider
            var gap:Number = gapPx / k, px:Number = 1 / k, bw:Number = b.width / n;
            var gr:flash.display.Graphics = sh.graphics;
            gr.beginFill(0x05080A, 1);
            for (var i:int = 1; i < n; i++) {
                gr.drawRect(b.x + bw * i - gap * 0.5, b.y, gap, b.height);
            }
            gr.endFill();
            gr.beginFill(BLOCK_RIM_RGB, 0.9);
            for (var j:int = 0; j < n; j++) {
                var x0:Number = b.x + bw * j + (j > 0 ? gap * 0.5 : 0), x1:Number = b.x + bw * (j + 1) - (j < n - 1 ? gap * 0.5 : 0);
                gr.drawRect(x0, b.y, x1 - x0, px);
                gr.drawRect(x0, b.bottom - px, x1 - x0, px);
                gr.drawRect(x0, b.y, px, b.height);
                gr.drawRect(x1 - px, b.y, px, b.height);
            }
            gr.endFill();
        }

        // ---- art as display objects ----
        //
        // The released client shows a texture loaded through img:// (its IconLoader adds the Loader to the display
        // list), but a 1.1.8 match showed none of the frames drawn from the atlas' BitmapData (crop, nine): the stone,
        // the flame and the minimap's carved frame fell back to flat shapes. So the art is shown the way the game's
        // own icons are: each piece is a Loader of the whole atlas, moved and scaled behind a mask the size of the piece.
        // The engine keeps one texture per path, so many pieces cost no more memory than one.

        // A piece of an atlas (src, in its pixels) shown over w x h. paths: tried in order, as atlas(); the first that
        // loads stays. The piece draws nothing until its texture is on the screen (draw a fallback under it).
        // FPS (build 11 fell from 200+ to 7): a class lays out every EVERY frames, or at once when the window's size
        // changes; nothing the game does moves our holders in between
        public static const EVERY:int = 6;
        private static var sizeSeen:Dictionary = new Dictionary(true);

        // build 26 (build 25 log: a HUD Scale change took about 1.2 s to settle, spacing first and sizes later, which
        // Decade saw as a flicker): the option was read once a second, while HudInfoPing rescales its wraps at once. The
        // wraps' own scale is the HUD Scale, so it is watched every frame (one number read) and every panel lays out
        // in the same frame it changes
        private static var wrapRef:DisplayObject = null;
        private static var wrapLook:int = 0;

        private static function watchWraps(st:Stage):void {
            // Live scale published synchronously by HudInfoPing on __dgHudBus: zero 30-frame or 1s lag on first scale change
            var bus:Object = shared(st);
            if (bus != null && bus.hasOwnProperty("hudScale")) {
                var bs:Number = Number(bus["hudScale"]);
                if (!isNaN(bs) && bs >= SCALE_MIN && bs <= SCALE_MAX) {
                    if (Math.abs(bs - scaleNow) > 0.002) {
                        scaleNow = bs;
                        scaleAt = getTimer();
                    }
                    wrapSeen = bs;
                    return;
                }
            }
            if (wrapRef != null && wrapRef.stage == null) {
                wrapRef = null;
                if (wrapSeen != 0 && Math.abs(wrapSeen - 1) > 0.005) {
                    wrapSeen = 1;
                    scaleAt = -SCALE_EVERY;
                    userScale(null);
                }
            }
            if (wrapRef == null) {
                if (++wrapLook % 30 != 0) {
                    return;
                }
                try {
                    var root1:DisplayObjectContainer = st.numChildren > 0 ? st.getChildAt(0) as DisplayObjectContainer : null;
                    var hud:DisplayObjectContainer = root1 != null ? root1.getChildByName("hud") as DisplayObjectContainer : null;
                    // build 27 (build 26 log: never fired): the target frame's wrap, which the log showed taking the HUD
                    // Scale (150 %, 125 %); another wrap only when it is missing
                    wrapRef = hud != null ? hud.getChildByName("__dgHudWrap_targetPanel") : null;
                    if (wrapRef == null && hud != null && hud.getChildByName("__dgTargetFit") is DisplayObjectContainer) {
                        // build 28: HudTeam's fit sprite holds it
                        wrapRef = DisplayObjectContainer(hud.getChildByName("__dgTargetFit")).getChildByName("__dgHudWrap_targetPanel");
                    }
                    for (var i:int = 0; wrapRef == null && hud != null && i < hud.numChildren; i++) {
                        var c:DisplayObject = hud.getChildAt(i);
                        if (c != null && c.name.indexOf("__dgHudWrap_") == 0) {
                            wrapRef = c;
                        }
                    }
                    if (wrapRef != null) {
                        log("HUDPROBE HUD wrap watched: " + wrapRef.name + " at " + Math.round(wrapRef.scaleX * 100) + "%");
                    }
                } catch (e:Error) {
                }
                if (wrapRef == null) {
                    return;
                }
            }
            // the option stays the truth: a change of the wrap's scale only makes it be read again now
            var k:Number = Math.round(wrapRef.scaleX * 100) / 100;
            if (Math.abs(k - wrapSeen) > 0.005) {
                if (wrapSeen > 0) {
                    log("HUDPROBE HUD wrap scale " + Math.round(wrapSeen * 100) + "% -> " + Math.round(k * 100) + "%: option read again");
                }
                wrapSeen = k;
                scaleAt = -SCALE_EVERY;
                userScale(null);
            }
        }

        private static var wrapSeen:Number = 0;

        public static function due(frames:int, st:Stage, who:Object = null):Boolean {
            if (st == null) {
                return false;
            }
            watchWraps(st);
            if (who is DisplayObject) {
                ensureShown((who as DisplayObject).parent);
            }
            var size:Number = st.stageWidth * 10000 + st.stageHeight + scaleNow / 10;
            var k:Object = who != null ? who : st; // each class sees a resize at once
            if (sizeSeen[k] != size) {
                sizeSeen[k] = size;
                return true;
            }
            return frames % EVERY == 0;
        }

        // ---- letting go (build 11: 2.8 GB and a sluggish client after the match) ----
        // Every Loader we make is kept here, so it can be unloaded when the HUD goes. A class whose panel has been off
        // the stage for GONE_MS stops (frame loop, stage keys) and calls gone(); when the last one has, everything
        // HudKit holds (links, waiters, art) is let go, so the next match starts clean.
        public static const GONE_MS:int = 2000;
        private static const UNLOAD_PER_STEP:int = 6, UNLOAD_STEP_MS:int = 50;
        private static var loaders:Array = [];
        private static var offSince:Dictionary = new Dictionary(true);
        private static var live:Dictionary = new Dictionary(true);
        private static var liveN:int = 0;

        public static function keep(ld:Loader):Loader {
            loaders.push(ld);
            return ld;
        }

        // the class is running (counted once)
        private static var watched:Dictionary = new Dictionary(true);

        // ---- leaving a match ----
        // Build 14: on leaving, the client tears the match down on its main thread for some 2.7 s and the frozen screen
        // still showed our HUD. Abort (Options menu btnAbort), then a popup button: our panels hide at once. If the
        // match is still running 1.5 s later (that was Cancel), they show again.
        private static var panels:Dictionary = new Dictionary(true);
        private static var leaveStage:Stage = null;
        private static var abortAt:int = -100000;
        private static const ABORT_WINDOW_MS:int = 15000, LEAVE_BACK_MS:int = 1500;

        // ---- match end, by any way out (build 24) ----
        // Build 23 (Decade): after leaving, the HUD_002 panels (bar, portraits, minimap frame) stayed over the client's
        // Home, while HUD_001's (crest, strip) were gone. So the two movies watch each other through the shared clip:
        // each tick writes its movie's beat; a movie whose partner's beat stops for MATCH_GONE_MS hides its own
        // panels, and shows them again when the beat comes back (the next match). Each movie also puts its hide on
        // the shared clip, and a confirmed Leave or a panel leaving the stage calls every movie's hide at once, so
        // the HUD is gone before the client's pause on leaving.
        public static const MATCH_GONE_MS:int = 1200;
        private static var matchHidden:Boolean = false, menuHidden:Boolean = false;
        private static var beatsSeen:Object = {};
        private static var hideStart:int = 0; // when matchHidden was last set

        // build 24 (build 23 facts: at HUD Scale 150 % the panels sat in HudInfoPing's wraps, never left the stage,
        // and every class ran on over the Home page): a front-end view on the stage means the match is over
        private static var menuView:DisplayObject = null;
        private static const MENU_VIEWS:Array = ["HomePageView", "TopUpView", "LobbyView", "PostGame", "EndOfGame", "FrontEnd"];

        public static function inMenu():Boolean {
            return menuView != null && menuView.stage != null && menuView.visible;
        }

        // The game's own answer whether a match runs (played, watched or at its end screen), asked twice a second at most
        private static const PLAYING_EVERY:int = 500;
        private static var playingAt:int = -PLAYING_EVERY;
        private static var playingNow:Boolean = true;

        private static function playing():Boolean {
            if (getTimer() - playingAt >= PLAYING_EVERY) {
                playingAt = getTimer();
                try {
                    playingNow = ExternalInterface.call("Global.IsLocalUserPlayingGame") !== false;
                } catch (e:Error) {
                    playingNow = true;
                }
            }
            return playingNow;
        }

        // true while the match is over: the caller does nothing this frame
        private static var menuGoneAt:int = 0;

        public static function matchBeat(st:Stage, me:String, partner:String):Boolean {
            var b:Object = shared(st);
            if (inMenu()) {
                menuGoneAt = 0;
                if (!menuHidden) {
                    menuHidden = true;
                    hideForMatch("menu on the stage: " + menuView.name);
                    if (b != null) {
                        b["statsLocked"] = false;
                        b["statsHeld"] = false;
                        b["statsUntil"] = 0;
                    }
                }
                return true;
            }
            if (menuHidden) {
                // build 26 (build 25 log: "panels back" for 28 ms between TopUpView and HomePageView): only after a
                // second with no menu view at all
                if (menuGoneAt == 0) {
                    menuGoneAt = getTimer();
                }
                if (getTimer() - menuGoneAt < 1000) {
                    return true;
                }
                // Only the pages of MENU_VIEWS are known by name; the others (Practice) looked like a running match, so
                // the bar came back over them after a match at HUD Scale 150 %. The game knows: it stays hidden while
                // the game says that no match runs. No answer: as before.
                if (!playing()) {
                    return true;
                }
                menuGoneAt = 0;
                menuHidden = false;
                matchHidden = false;
                showPanels();
                log("HUDPROBE match: panels back (menu gone)");
            }
            if (b == null) {
                return false;
            }
            var now:int = getTimer();
            b["beat" + me] = now;
            if (b["hide" + me] == null) {
                b["hide" + me] = function (why:String):void {
                    hideForMatch(why);
                };
            }
            var pb:* = b["beat" + partner];
            if (pb == null) {
                return false; // the partner never ran (or another layout): nothing to judge by
            }
            beatsSeen[partner] = true;
            // the partner's beat is only logged: in the emulator a movie paused for over a second mid-match, and in
            // build 23 both movies ran on over the Home page, so a stopped beat proves nothing
            var stale:Boolean = now - int(pb) > MATCH_GONE_MS;
            if (stale && beatsSeen["stale" + partner] == null) {
                beatsSeen["stale" + partner] = true;
                log("HUDPROBE match: HUD_" + partner + " quiet " + (now - int(pb)) + " ms (not hidden for that)");
            }
            if (!stale && matchHidden && !menuHidden && getTimer() - hiddenAt >= LEAVE_BACK_MS) {
                matchHidden = false;
                showPanels();
                log("HUDPROBE match: panels back (HUD_" + partner + " running)");
            }
            return false;
        }

        private static function hideForMatch(why:String):void {
            if (matchHidden) {
                return;
            }
            matchHidden = true;
            hideStart = getTimer();
            hidePanels(true);
            log("HUDPROBE match: panels hidden (" + why + ")");
        }

        // every movie's panels hidden now (a confirmed Leave, or a panel leaving the stage)
        public static function hideEveryMovie(st:Stage, why:String):void {
            var b:Object = shared(st);
            if (b == null) {
                hideForMatch(why);
                return;
            }
            for each (var k:String in ["001", "002", "003"]) {
                var f:Function = b["hide" + k] as Function;
                if (f != null) {
                    try {
                        f(why);
                    } catch (e:Error) {
                    }
                }
            }
            hideForMatch(why);
        }

        private static function leaveWatch(d:DisplayObject):void {
            if (hiddenAt >= 0 && !matchHidden && getTimer() - hiddenAt >= LEAVE_BACK_MS) {
                showPanels(); // still in the match (Cancel)
            }
            if (d.parent != null) {
                panels[d.parent] = true;
            }
            if (leaveStage == d.stage) {
                return;
            }
            leaveStage = d.stage;
            leaveStage.addEventListener(MouseEvent.MOUSE_DOWN, onLeaveClick, true, 0, true);
            leaveStage.addEventListener(Event.ADDED, onStageAdded, true, 0, true);
        }

        // Test builds log the names of what is added near the stage's top, once each, so the next run names the
        // match end screen and the "Choose a spell" window. Nothing is hidden on it (the game hides its HUD panels
        // itself at Victory and Defeat, HudInfoPing)
        private static var addedSeen:Object = {};
        public static var spellSelect:DisplayObjectContainer = null;
        public static var portraitsPref:String = "";

        // A container holding children with all these names, at most depth levels under o (the first found)
        // build 20: HUD_001 and HUD_002 each have their own copy of these statics, so what both must see goes on one
        // dynamic clip on the stage (found by name, made by whichever movie comes first): portraits ("top"/"sides"),
        // portraitsSeq (raised by the switch), ownSide (the local player's scoreboard side, "mcBlue"/"mcRed")
        public static const SHARED_NAME:String = "__dgHudBus";

        // ---- the stats panel's keys (build 23) ----
        // Build 22 log: C never reached our movies in a match, only Shift, Ctrl and Alt do (builds 18-22). So the
        // stats are on Ctrl: held 250 ms or more they show until it goes up, a tap shows them STATS_TAP_MS, a
        // double-tap (within STATS_DOUBLE_MS) locks and unlocks. Ctrl is also the rank-up key (Ctrl + an ability
        // key, which may not reach us), so a rank change or a mouse press while Ctrl is down cancels that press: at
        // worst a brief show, never a lock by accident. C keeps working, should it ever arrive. The state sits on
        // the shared clip: both movies feed it and read it, whichever gets the keys.
        public static const STATS_TAP_MS:int = 1500, STATS_DOUBLE_MS:int = 600, STATS_HOLD_MS:int = 500; // build 24: Decade's taps last 345-393 ms
        private static var keyLogged:int = 0;

        public static function statsKey(stage:Stage, e:flash.events.KeyboardEvent, who:String, toggle:Boolean):void {
            var b:Object = shared(stage);
            if (b == null) {
                return;
            }
            var down:Boolean = e.type == flash.events.KeyboardEvent.KEY_DOWN;
            if (down && keyLogged < 30) {
                keyLogged++; // build 23: which keys reach which movie at all
                log("HUDPROBE key " + who + " down code=" + e.keyCode + " char=" + e.charCode + " ctrl=" + e.ctrlKey);
            }
            var now:int = getTimer();
            if (e.keyCode == 17) {
                if (down) {
                    if (b["statsCtrl"] === true) {
                        return; // repeat, or the other movie had it first
                    }
                    log("HUDPROBE stats Ctrl down (" + who + ")");
                    b["statsCtrl"] = true;
                    b["statsCtrlAt"] = now;
                    b["statsCancel"] = false;
                } else {
                    if (b["statsCtrl"] !== true) {
                        return;
                    }
                    b["statsCtrl"] = false;
                    var held:int = now - int(b["statsCtrlAt"]);
                    if (b["statsCancel"] === true) {
                        b["statsTapAt"] = NaN;
                        log("HUDPROBE stats Ctrl up after " + held + " ms: cancelled (rank-up or click) (" + who + ")");
                        return;
                    }
                    if (held >= STATS_HOLD_MS) {
                        b["statsTapAt"] = NaN; // a hold: shown while held, gone now
                        log("HUDPROBE stats Ctrl held " + held + " ms (" + who + ")");
                        return;
                    }
                    var last:Number = Number(b["statsTapAt"]);
                    if (!isNaN(last) && now - held - last < STATS_DOUBLE_MS) { // the gap between the two presses
                        b["statsTapAt"] = NaN;
                        b["statsLocked"] = b["statsLocked"] !== true;
                        b["statsUntil"] = 0;
                        log("HUDPROBE stats lock " + (b["statsLocked"] ? "on" : "off") + " (double Ctrl, " + who + ")");
                    } else {
                        b["statsTapAt"] = now;
                        b["statsUntil"] = now + STATS_TAP_MS;
                        log("HUDPROBE stats Ctrl tap " + held + " ms (" + who + ")");
                    }
                }
                return;
            }
            if (e.keyCode != 67 && e.charCode != 3) {
                if (down && b["statsCtrl"] === true) {
                    b["statsCancel"] = true; // Ctrl with another key (a rank-up we can see)
                }
                return;
            }
            if (down) {
                if (b["statsCDown"] === true) {
                    return;
                }
                b["statsCDown"] = true;
                b["statsCAt"] = now;
                var lastC:Number = Number(b["statsCTapAt"]);
                var dbl:Boolean = !isNaN(lastC) && now - lastC < STATS_DOUBLE_MS;
                b["statsCTapAt"] = dbl ? NaN : now;
                if (e.ctrlKey || b["statsCtrl"] === true || e.charCode == 3 || toggle || dbl) {
                    b["statsCancel"] = true; // the Ctrl of a Ctrl+C is not a tap as well
                    b["statsLocked"] = b["statsLocked"] !== true;
                    b["statsHeld"] = false;
                    b["statsUntil"] = 0;
                    log("HUDPROBE stats lock " + (b["statsLocked"] ? "on" : "off") + (dbl ? " (double C, " : " (Ctrl+C, ") + who + ")");
                } else {
                    b["statsHeld"] = true;
                    log("HUDPROBE stats C down (" + who + ")");
                }
            } else {
                if (b["statsCDown"] !== true) {
                    return;
                }
                b["statsCDown"] = false;
                if (b["statsHeld"] === true) {
                    var heldC:int = now - int(b["statsCAt"]);
                    b["statsUntil"] = heldC < STATS_TAP_MS ? now + STATS_TAP_MS : 0;
                }
                b["statsHeld"] = false;
            }
        }

        // a rank-up or a mouse press while Ctrl is down: that Ctrl press is not for the stats
        public static function statsCancel(stage:Stage, why:String):void {
            var b:Object = shared(stage);
            if (b != null && b["statsCtrl"] === true && b["statsCancel"] !== true) {
                b["statsCancel"] = true;
                b["statsUntil"] = 0;
                log("HUDPROBE stats Ctrl press cancelled by " + why);
            }
        }

        // a lost key-up (focus gone) never leaves the stats open
        public static function statsReset(stage:Stage):void {
            var b:Object = shared(stage);
            if (b != null) {
                b["statsCDown"] = false;
                b["statsCtrl"] = false;
                b["statsHeld"] = false;
                b["statsUntil"] = 0;
                b["statsTapAt"] = NaN;
            }
        }

        public static function statsOpen(stage:Stage):Boolean {
            var b:Object = shared(stage);
            if (b == null) {
                return false;
            }
            var now:int = getTimer();
            var ctrlHold:Boolean = b["statsCtrl"] === true && b["statsCancel"] !== true && now - int(b["statsCtrlAt"]) >= STATS_HOLD_MS;
            return ctrlHold || b["statsHeld"] === true || b["statsLocked"] === true || now < Number(b["statsUntil"]);
        }

        public static function statsLocked(stage:Stage):Boolean {
            var b:Object = shared(stage);
            return b != null && b["statsLocked"] === true;
        }

        public static function statsLock(stage:Stage, on:Boolean, why:String):void {
            var b:Object = shared(stage);
            if (b != null) {
                b["statsLocked"] = on;
                log("HUDPROBE stats lock " + (on ? "on" : "off") + " (" + why + ")");
            }
        }

        public static function shared(stage:Stage):Object {
            if (stage == null) {
                return null;
            }
            try {
                var b:DisplayObject = stage.getChildByName(SHARED_NAME);
                if (b == null) {
                    var mc:flash.display.MovieClip = new flash.display.MovieClip();
                    mc.name = SHARED_NAME;
                    mc.visible = false;
                    noHit(mc);
                    mc["portraits"] = "";
                    mc["portraitsSeq"] = 0;
                    mc["ownSide"] = "";
                    mc["watched"] = ""; // spectating: the watched player's class, "-" for nobody (HudShaper, ShopGuides)
                    mc["mapSize"] = 0; // HudMap: the player's map size in per cent, 0 until the server answered
                    mc["flameBlue"] = NaN;
                    mc["flameRed"] = NaN;
                    mc["clockSec"] = NaN;
                    mc["hudMapActive"] = false;
                    mc["hudTeamActive"] = false;
                    mc["hudScale"] = 0;
                    mc["scoreScale"] = 0;
                    stage.addChild(mc);
                    b = mc;
                }
                return b;
            } catch (e:Error) {
            }
            return null;
        }

        // every container under o (to depth) holding all the names, at most max
        public static function findAllByChildren(o:DisplayObjectContainer, names:Array, depth:int, out:Array,
                max:int):Array {
            if (o == null || depth < 0 || out.length >= max) {
                return out;
            }
            var all:Boolean = true;
            for each (var n:String in names) {
                if (o.getChildByName(n) == null) {
                    all = false;
                    break;
                }
            }
            if (all) {
                out.push(o);
                return out;
            }
            for (var i:int = 0; i < o.numChildren && out.length < max; i++) {
                var c:DisplayObjectContainer = o.getChildAt(i) as DisplayObjectContainer;
                if (c != null) {
                    findAllByChildren(c, names, depth - 1, out, max);
                }
            }
            return out;
        }

        // the text of a TextField, or of the first TextField in a clip ("" if none)
        public static function textIn(o:Object):String {
            try {
                if (o is TextField) {
                    return (o as TextField).text;
                }
                var c:DisplayObjectContainer = o as DisplayObjectContainer;
                if (c != null) {
                    for (var i:int = 0; i < c.numChildren; i++) {
                        if (c.getChildAt(i) is TextField) {
                            return (c.getChildAt(i) as TextField).text;
                        }
                    }
                }
            } catch (e:Error) {
            }
            return "";
        }

        public static function findByChildren(o:DisplayObjectContainer, names:Array, depth:int):DisplayObjectContainer {
            if (o == null || depth < 0) {
                return null;
            }
            var all:Boolean = true;
            for each (var n:String in names) {
                if (o.getChildByName(n) == null) {
                    all = false;
                    break;
                }
            }
            if (all) {
                return o;
            }
            for (var i:int = 0; i < o.numChildren; i++) {
                var c:DisplayObjectContainer = o.getChildAt(i) as DisplayObjectContainer;
                if (c != null) {
                    var f:DisplayObjectContainer = findByChildren(c, names, depth - 1);
                    if (f != null) {
                        return f;
                    }
                }
            }
            return null;
        } // "top" / "sides" as the server last said (HudTeam) or we set // HudBar keeps it over D F G
        private static var addedLogged:int = 0;

        private static function onStageAdded(e:Event):void {
            try {
                var o:DisplayObject = e.target as DisplayObject;
                if (o == null || o.stage == null) {
                    return;
                }
                // the game's "Choose a spell" window (HUD_003 SpellSelect: mcSpellList, mcSpellsLabel, mcCloseBtn)
                var oc:DisplayObjectContainer = o as DisplayObjectContainer;
                if (oc != null && spellSelect != oc && oc.getChildByName("mcSpellsLabel") != null &&
                        oc.getChildByName("mcSpellList") != null) {
                    spellSelect = oc;
                    log("HUDPROBE spell select found " + oc.name);
                }
                var vn:String = String(o.name);
                for each (var mv:String in MENU_VIEWS) {
                    if (vn.indexOf(mv) >= 0 && menuView != o) {
                        menuView = o; // build 24: the match is over once this is on the stage (see inMenu)
                        log("HUDPROBE match: menu view added " + vn);
                        hideEveryMovie(o.stage, "menu view " + vn);
                        break;
                    }
                }
                var depth:int = 0;
                for (var p:DisplayObject = o.parent; p != null && p != o.stage; p = p.parent) {
                    depth++;
                }
                if (depth > 4) {
                    return;
                }
                var nm:String = String(o.name);
                var path:String = nm;
                for (var q:DisplayObject = o.parent; q != null && q != o.stage; q = q.parent) {
                    path = String(q.name) + ">" + path;
                }
                if (addedSeen[path] == null && addedLogged < 200 && nm.indexOf("instance") != 0) {
                    addedSeen[path] = true;
                    addedLogged++;
                    log("HUDPROBE added " + path);
                }
            } catch (err:Error) {
                fail("added", err);
            }
        }


        private static function onLeaveClick(e:MouseEvent):void {
            try {
                var path:String = "";
                var o:DisplayObject = e.target as DisplayObject;
                for (var n:int = 0; o != null && n < 12; n++) {
                    path = String(o.name) + ">" + path;
                    o = o.parent;
                }
                if (path.indexOf("btnAbort") >= 0) {
                    abortAt = getTimer();
                    return;
                }
                // build 15: the leave popup's confirm is mcYesButton (btnAbort/PopupButton never came); any other popup's
                // Yes only hides for LEAVE_BACK_MS
                if (path.indexOf("mcYesButton") >= 0 || (getTimer() - abortAt < ABORT_WINDOW_MS && path.indexOf("PopupButton") >= 0)) {
                    // the confirm and Cancel can't be told apart yet (both PopupButton; the path is logged): hidden
                    // for LEAVE_BACK_MS, then shown again by the next frame of any panel still in the match
                    abortAt = -100000;
                    hidePanels(true);
                    log("HUDPROBE leave: panels hidden (" + path + ")");
                    // build 24: the other movie's panels too, at once (it may stop running before it notices)
                    var lb:Object = shared(leaveStage);
                    if (lb != null) {
                        for each (var k:String in ["001", "002", "003"]) {
                            var f:Function = lb["hide" + k] as Function;
                            if (f != null) {
                                try {
                                    f("Leave confirmed");
                                } catch (e2:Error) {
                                }
                            }
                        }
                    }
                }
            } catch (err:Error) {
                fail("leave", err);
            }
        }

        // Hidden by alpha (saved), so the game's own visible stays its own; HudInfoPing counts alpha up to 0.01 as hidden
        private static var hiddenAt:int = -1;
        private static var savedAlpha:Dictionary = new Dictionary(true);
        private static var cloaked:Dictionary = new Dictionary(true);
        // A cloaked panel must always come back: owed holds it until it has been seen on (ensureShown), and one whose
        // fields never come is given up after CLOAK_MAX_MS and CLOAK_MAX_CALLS frames, so the game's own panel shows
        // (few frames: while a match loads the client runs at 2 a second, and 60 of them took half a minute)
        private static var owed:Dictionary = new Dictionary(true);
        private static var waited:Dictionary = new Dictionary(true); // panel -> {at, calls}, true once given up
        private static const CLOAK_MAX_MS:int = 3000, CLOAK_MAX_CALLS:int = 10;
        private static var firstSeen:Dictionary = new Dictionary(true); // panel -> when it was first cloaked

        // A match left at a HUD Scale other than 100 %: the game can't take its panels off while they sit in
        // HudInfoPing's wraps, and HudInfoPing puts them back among the game's own once they are hidden. The next
        // match's were laid over them. A spectator watching nobody has no new bar, so the last match's stood there
        // with its last player (real game, 2026-12-26). The game has one panel of a kind: with a new one here, any
        // other is the last match's and goes, in a wrap or not.
        private static var oldGone:Dictionary = new Dictionary(true);

        private static function dropOld(pd:DisplayObject):void {
            var kind:String = getQualifiedClassName(pd);
            var out:Array = [];
            findKind(pd.stage, kind, 8, out);
            for each (var o:DisplayObject in out) {
                if (o == pd || o.parent == null) {
                    continue;
                }
                o.visible = false;
                delete savedAlpha[o];
                o.parent.removeChild(o);
                log("HUD: the last match's " + kind + " taken out");
            }
        }

        private static function findKind(o:DisplayObjectContainer, kind:String, depth:int, out:Array):void {
            for (var i:int = 0; i < o.numChildren; i++) {
                var c:DisplayObjectContainer = o.getChildAt(i) as DisplayObjectContainer;
                if (c == null) {
                    continue;
                }
                if (getQualifiedClassName(c) == kind) {
                    out.push(c);
                } else if (depth > 1) {
                    findKind(c, kind, depth - 1, out);
                }
            }
        }

        // Hide a panel at alpha 0 before its first paint so the old HUD never flashes on match join.
        public static function cloak(pd:DisplayObject):void {
            if (pd == null) {
                return;
            }
            if (waited[pd] === true) {
                return; // it had its time: the game's own panel shows until ours is ready
            }
            var now:int = getTimer();
            if (firstSeen[pd] == null) {
                firstSeen[pd] = now;
            }
            if (oldGone[pd] == null && pd.stage != null) { // its first cloak comes before the game has placed it
                oldGone[pd] = true;
                try {
                    dropOld(pd);
                } catch (err:Error) {
                    fail("dropOld", err);
                }
            }
            var w:Object = waited[pd];
            if (w == null) {
                w = waited[pd] = {at: now, calls: 0};
            }
            if (++w.calls > CLOAK_MAX_CALLS && now - w.at > CLOAK_MAX_MS) {
                waited[pd] = true;
                log("HUD panel not ready after " + (now - w.at) + " ms: the game's own shows");
                uncloak(pd);
                return;
            }
            if (cloaked[pd] == null) {
                cloaked[pd] = true;
            }
            owed[pd] = true;
            if (pd.alpha != 0) {
                pd.alpha = 0;
            }
        }

        // Restore a cloaked panel once its new layout has drawn (or if the class is off / spectating).
        public static function uncloak(pd:DisplayObject):void {
            if (pd == null || cloaked[pd] == null) {
                return;
            }
            delete cloaked[pd];
            if (hiddenAt < 0) {
                pd.alpha = 1; // the panels are shown: matchHidden may still be set from the last match
                return;
            }
            // Its layout finished while the HUD is hidden (leave popup, menu view): it stays hidden now and comes back
            // with the others. It was not in savedAlpha, so showPanels() passed it over and it stayed at alpha 0 for
            // the whole match.
            savedAlpha[pd] = 1;
        }

        // What hid the last match's panels (a menu view, Leave) must not hide the next one's. A panel first seen after
        // that hide belongs to a new match, in the same client: the leftover state goes and everything shows.
        private static function freshMatch(pd:DisplayObject):void {
            if ((!matchHidden && !menuHidden) || pd == null || firstSeen[pd] == null || int(firstSeen[pd]) <= hideStart) {
                return;
            }
            matchHidden = false;
            menuHidden = false;
            menuGoneAt = 0;
            showPanels();
            log("HUDPROBE match: a new match's panel, shown");
        }

        // Every frame of a running match, for a panel whose layout is done (due): whatever kept it at alpha 0 since its
        // cloak, it shows now. Only until it has been seen on once: a later alpha of the game's own is left alone.
        private static function ensureShown(pd:DisplayObject):void {
            if (pd == null || owed[pd] == null || cloaked[pd] != null || hiddenAt >= 0) {
                return;
            }
            if (pd.alpha <= 0.01) {
                pd.alpha = 1;
                log("HUD panel was still hidden: shown");
            }
            delete owed[pd];
        }

        private static function hidePanels(hide:Boolean):void {
            if (hide) {
                hiddenAt = getTimer();
                for (var k:Object in panels) {
                    var pd:DisplayObject = k as DisplayObject;
                    if (pd != null && savedAlpha[pd] == null) {
                        savedAlpha[pd] = cloaked[pd] != null ? 1 : pd.alpha;
                        pd.alpha = 0;
                    }
                }
                return;
            }
            showPanels();
        }

        // a part of ours that stands outside its panel hides with the panels
        public static function hidesToo(d:DisplayObject):void {
            panels[d] = true;
        }

        // every panel we hid gets its alpha back (each class also calls this when it starts again)
        public static function showPanels():void {
            if (hiddenAt < 0) {
                return;
            }
            hiddenAt = -1;
            for (var k:Object in savedAlpha) {
                var pd:DisplayObject = k as DisplayObject;
                if (pd != null && cloaked[pd] == null) {
                    pd.alpha = Number(savedAlpha[k]);
                }
            }
            savedAlpha = new Dictionary(true);
            log("HUDPROBE leave: panels shown again");
        }

        public static function here(o:Object, letGo:Function = null):void {
            // build 14: no "released" line after leaving a match: the frame loop stops with the movie, so gone() never
            // ran. Leaving the stage now also starts a timer that lets go if the panel hasn't come back
            var d:DisplayObject = o as DisplayObject;
            if (d != null && letGo != null && watched[o] == null) {
                watched[o] = true;
                d.addEventListener(Event.REMOVED_FROM_STAGE, function (e:Event):void {
                    if (e.target != d) {
                        return;
                    }

                    setTimeout(function ():void {
                        if (d.stage == null && live[o] != null) {
                            try {
                                letGo();
                            } catch (err:Error) {
                                fail("letGo", err);
                            }
                        }
                    }, GONE_MS + 100);
                }, false, 0, false);
            }
            if (d != null && d.stage != null) {
                leaveWatch(d);
            }
            delete offSince[o];
            if (live[o] == null) {
                live[o] = true;
                liveN++;
                if (menuView != null) {
                    menuView = null; // a panel of a new match: whatever menu was seen before is not this match's end
                    log("HUDPROBE match: new panel, menu view forgotten");
                }
                if (d != null) {
                    freshMatch(d.parent);
                }
            }
        }

        // true once o's panel has been off the stage for GONE_MS
        public static function away(o:Object):Boolean {
            if (live[o] == null) {
                return false;
            }
            if (offSince[o] == null) {
                offSince[o] = getTimer();
                return false;
            }
            return getTimer() - int(offSince[o]) >= GONE_MS;
        }

        public static function gone(o:Object):void {
            if (live[o] == null) {
                return;
            }
            delete live[o];
            delete offSince[o];
            liveN--;
            if (liveN > 0) {
                return;
            }
            // build 14: a short freeze as the match ended. Unloads go a few per step, not all in one frame
            var drop:Array = loaders;
            loaders = [];
            var step:Function = function ():void {
                for (var n:int = 0; n < UNLOAD_PER_STEP && drop.length > 0; n++) {
                    var ld:Loader = drop.pop() as Loader;
                    try {
                        ld.unload();
                    } catch (err:Error) {
                    }
                    try {
                        if (ld.parent != null) {
                            ld.parent.removeChild(ld);
                        }
                    } catch (err3:Error) {
                    }
                }
                if (drop.length > 0) {
                    setTimeout(step, UNLOAD_STEP_MS);
                }
            };
            step();
            try {
                if (link != null) {
                    link.close();
                }
            } catch (err2:Error) {
            }
            // greet stays: the classes' listen() calls ran once in hook(), and a panel the game puts back must get its
            // server data (ally ults, wells, prefs) again on the next connection
            cfgWaiters = [];
            for each (var a:Object in atlases) {
                a.waiters = [];
            }
            nineKeys = new Dictionary(false);
            blockKeys = new Dictionary(true);
            nameTries = 0;
            log("HUDPROBE released, art loaders made " + made);
        }

        // An IconLoader's picture path. Read through a try, never hasOwnProperty: in the client a getter isn't an "own
        // property", so the check always failed and our enemy row never got a portrait (builds 11-13). Resource (the
        // loaded name) when url is empty, as HudInfoPing reads it.
        public static function iconUrl(o:Object):String {
            if (o == null) {
                return "";
            }
            var v:* = null;
            try {
                v = o["url"];
            } catch (e1:Error) {
            }
            if (v == null || String(v) == "" || String(v) == "undefined") {
                try {
                    v = o["Resource"];
                } catch (e2:Error) {
                }
            }
            return v != null && String(v) != "undefined" ? String(v) : "";
        }

        // Our drawn parts never take a click (build 13: clicks on the ground lagged or were lost). mouseEnabled alone
        // isn't enough in the client, and a masked Loader is hit-tested over its whole atlas: the client's own switch,
        // as the shop's noHit.
        public static function noHit(o:DisplayObject):void {
            var io:InteractiveObject = o as InteractiveObject;
            if (io == null) {
                return;
            }
            io.mouseEnabled = false;
            var dc:DisplayObjectContainer = o as DisplayObjectContainer;
            if (dc != null) {
                dc.mouseChildren = false;
            }
            try {
                Object(getDefinitionByName("scaleform.gfx.InteractiveObjectEx")).setHitTestDisable(io, true);
            } catch (err:Error) {
            }
        }

        // the match clock (the game's ScorePanel time field), set by HudScore: pings carry it, as HudInfoPing's do
        public static var clockText:TextField = null;
        // build 20: every HUD timer as the mock: bold white in the HP number's font (HudBar finds it; HUD_002 only),
        // centred, thin dark outline. Applied once per field (not per number)
        public static var timerFont:String = "";
        public static var barHost:DisplayObject = null; // the game's ability panel (HudBar; HUD_002)
        public static var mapTop:Number = -1;   // the minimap frame's top on the screen (HudMap; HUD_002)
        public static var timerEmbed:Boolean = false;
        private static var timerStyled:Dictionary = new Dictionary(true);

        public static function timerStyle(t:TextField):void {
            if (t == null || timerStyled[t] == timerFont) {
                return;
            }
            timerStyled[t] = timerFont;
            var f:TextFormat = t.getTextFormat();
            if (timerFont != "") {
                f.font = timerFont;
                t.embedFonts = timerEmbed;
            }
            f.bold = true;
            f.color = 0xFFFFFF;
            f.align = "center";
            t.defaultTextFormat = f;
            t.setTextFormat(f);
            t.filters = [new GlowFilter(0x000000, 1, 2, 2, 3, 1)];
        }
        // build 19 vim rate: the scoreboard side of the local player (HudTeam) and the two team flames (HudScore)
        public static var ownSide:String = "";
        public static var flameFields:Object = {};

        // art loaders made so far (logged with the HUD's perf line: it must stay flat while nothing changes size)
        public static var made:int = 0;

        // Takes all of a holder's art pieces away and lets go of their Loaders at once (build 14: replaced pieces kept
        // their Loaders in the release list, 885 after 4 minutes)
        public static function dropArt(holder:DisplayObjectContainer):void {
            while (holder.numChildren > 0) {
                var p:DisplayObjectContainer = holder.removeChildAt(0) as DisplayObjectContainer;
                var inner:DisplayObjectContainer = p != null && p.numChildren > 0 ? p.getChildAt(0) as DisplayObjectContainer : null;
                while (inner != null && inner.numChildren > 0) {
                    var ld:Loader = inner.removeChildAt(0) as Loader;
                    if (ld != null) {
                        try {
                            ld.unload();
                        } catch (err:Error) {
                        }
                        var at:int = loaders.indexOf(ld);
                        if (at >= 0) {
                            loaders.splice(at, 1);
                        }
                    }
                }
            }
        }

        public static function piece(paths:*, src:Rectangle, w:Number, h:Number):Sprite {
            made++;
            var sp:Sprite = new Sprite();
            var inner:Sprite = new Sprite();
            var m:Shape = new Shape();
            noHit(sp);
            noHit(inner);
            m.graphics.beginFill(0);
            m.graphics.drawRect(0, 0, Math.max(1, w), Math.max(1, h));
            m.graphics.endFill();
            sp.addChild(inner);
            sp.addChild(m);
            inner.mask = m;
            inner.scaleX = w / src.width;
            inner.scaleY = h / src.height;
            var list:Array = paths is Array ? paths as Array : [String(paths)];
            pieceLoad(inner, list, 0, src);
            return sp;
        }

        private static var pieceFrom:Object = {}; // paths key -> the path that loaded

        private static function pieceLoad(inner:Sprite, list:Array, i:int, src:Rectangle):void {
            var key:String = list.join("|");
            if (pieceFrom[key] != null) {
                list = [pieceFrom[key]];
                i = 0;
            }
            if (i >= list.length) {
                return;
            }
            var path:String = list[i];
            var ld:Loader = keep(new Loader());
            noHit(ld);
            ld.x = -src.x;
            ld.y = -src.y;
            ld.contentLoaderInfo.addEventListener(Event.COMPLETE, function (e:Event):void {
                pieceFrom[key] = path;
                if (artLogged[path] == null) {
                    artLogged[path] = true;
                    note("art " + path + ": shown");
                }
            });
            ld.contentLoaderInfo.addEventListener(IOErrorEvent.IO_ERROR, function (e:Event):void {
                if (artLogged[path + "!"] == null) {
                    artLogged[path + "!"] = true;
                    note("art " + path + ": not found");
                }
                if (ld.parent != null) {
                    ld.parent.removeChild(ld);
                }
                pieceLoad(inner, list, i + 1, src);
            });
            inner.addChild(ld);
            try {
                ld.load(new URLRequest("img://" + path));
            } catch (err:Error) {
                note("art " + path + ": " + err.message);
            }
        }

        private static var artLogged:Object = {};

        // A nine-slice of an atlas region (src) as pieces, over w x h on the screen, into holder (emptied first). slice and
        // band as nine(); capL / capR false: that side's column left out.
        private static var nineKeys:Dictionary = new Dictionary(false); // strong (build 14: art rebuilt ~300 a minute)
        private static var rebuilds:int = 0;

        public static function nineArt(holder:Sprite, paths:*, src:Rectangle, w:Number, h:Number, slice:Array,
                                       band:Array, capL:Boolean = true, capR:Boolean = true):void {
            var sl:Number = slice[0], st:Number = slice[1], sr:Number = slice[2], sb:Number = slice[3];
            var bl:Number = capL ? band[0] : 0, bt:Number = band[1], br:Number = capR ? band[2] : 0, bb:Number = band[3];
            var cw:Number = src.width - sl - sr, ch:Number = src.height - st - sb;
            // the stretched middle leaves out its outermost pixel: blown up some nine times, the smoothing pulled the
            // teal edge next to it in as a bright band (build 11, the right end of the bar's middle section)
            var xs:Array = [[0, capL ? sl : 0, 0, bl], [sl + 1, cw - 2, bl, w - bl - br], [sl + cw, capR ? sr : 0, w - br, br]];
            var ys:Array = [[0, st, 0, bt], [st + 1, ch - 2, bt, h - bt - bb], [st + ch, sb, h - bb, bb]];
            var cut:Array = [];
            for each (var cx:Array in xs) {
                for each (var cy:Array in ys) {
                    if (cx[1] <= 0 || cy[1] <= 0 || cx[3] <= 0 || cy[3] <= 0) {
                        continue;
                    }
                    cut.push([new Rectangle(src.x + cx[0], src.y + cy[0], cx[1], cy[1]), cx[2], cy[2], cx[3], cy[3]]);
                }
            }
            // FPS (build 11 fell to 7): a new size moves and rescales the pieces already made; new Loaders only when
            // the cut itself changes (another atlas, slice or caps)
            var key:String = String(paths) + "|" + src + "|" + slice.join(",") + "|" + capL + capR + "|" + cut.length;
            if (nineKeys[holder] == key && holder.numChildren == cut.length) {
                for (var r:int = 0; r < cut.length; r++) {
                    var c:Array = cut[r];
                    var ps:Sprite = holder.getChildAt(r) as Sprite;
                    ps.x = c[1];
                    ps.y = c[2];
                    var inner:DisplayObject = ps.getChildAt(0);
                    inner.scaleX = c[3] / c[0].width;
                    inner.scaleY = c[4] / c[0].height;
                    var m:Shape = ps.getChildAt(1) as Shape;
                    m.graphics.clear();
                    m.graphics.beginFill(0);
                    m.graphics.drawRect(0, 0, Math.max(1, c[3]), Math.max(1, c[4]));
                    m.graphics.endFill();
                }
                return;
            }
            if (nineKeys[holder] != null) {
                rebuilds++;
                if (rebuilds <= 5 || rebuilds % 100 == 0) {
                    log("HUDPROBE art rebuilt " + rebuilds + " (" + (holder.parent != null ? holder.parent.name : "") + "/" + holder.name + "): " + nineKeys[holder] + " -> " + key);
                }
            }
            nineKeys[holder] = key;
            dropArt(holder);
            for each (var cc:Array in cut) {
                var p:Sprite = piece(paths, cc[0], cc[3], cc[4]);
                p.x = cc[1];
                p.y = cc[2];
                holder.addChild(p);
            }
        }

        public static function crop(src:BitmapData, r:Rectangle):BitmapData {
            var bd:BitmapData = new BitmapData(Math.max(1, r.width), Math.max(1, r.height), true, 0);
            bd.copyPixels(src, r, new Point(0, 0));
            return bd;
        }

        // Draws src as a nine-slice into g over w x h (screen pixels). slice = [left, top, right, bottom] in src pixels,
        // band = the same edges' thickness on the screen. capL / capR false: that side's column is left out and the
        // top and bottom bands run to the edge, so two sections drawn side by side read as one frame.
        public static function nine(g:Graphics, src:BitmapData, w:Number, h:Number, slice:Array, band:Array,
                                    capL:Boolean = true, capR:Boolean = true):void {
            var sl:Number = slice[0], st:Number = slice[1], sr:Number = slice[2], sb:Number = slice[3];
            var bl:Number = capL ? band[0] : 0, bt:Number = band[1], br:Number = capR ? band[2] : 0, bb:Number = band[3];
            var cw:Number = src.width - sl - sr, ch:Number = src.height - st - sb;
            var xs:Array = [[0, capL ? sl : 0, 0, bl], [sl, cw, bl, w - bl - br], [sl + cw, capR ? sr : 0, w - br, br]];
            var ys:Array = [[0, st, 0, bt], [st, ch, bt, h - bt - bb], [st + ch, sb, h - bb, bb]];
            for each (var cx:Array in xs) {
                for each (var cy:Array in ys) {
                    var sw:Number = cx[1], sh:Number = cy[1], dw:Number = cx[3], dh:Number = cy[3];
                    if (sw <= 0 || sh <= 0 || dw <= 0 || dh <= 0) {
                        continue;
                    }
                    var m:Matrix = new Matrix(dw / sw, 0, 0, dh / sh, cx[2] - cx[0] * dw / sw, cy[2] - cy[0] * dh / sh);
                    g.beginBitmapFill(src, m, false, true);
                    g.drawRect(cx[2], cy[2], dw, dh);
                    g.endFill();
                }
            }
        }

        // The same frame as flat shapes (no atlas): dark rim, the stone's band in a lighter tone with a bevel, the body
        // in the stone's colour, a thin teal line inside the band. Framed like the art, so a failed load still reads
        // as the mock's frame and not as a grey block.
        public static function flat(g:Graphics, w:Number, h:Number, band:Array, capL:Boolean = true,
                                    capR:Boolean = true):void {
            g.beginFill(RIM_RGB);
            g.drawRect(0, 0, w, h);
            g.endFill();
            var l:Number = capL ? 2 : 0, r:Number = capR ? 2 : 0;
            var m:Matrix = new Matrix();
            m.createGradientBox(w, h, Math.PI / 2, 0, 0);
            g.beginGradientFill("linear", [BAND_TOP_RGB, BAND_BOTTOM_RGB], [1, 1], [0, 255], m);
            g.drawRect(l, 2, w - l - r, h - 4);
            g.endFill();
            // thin lines are filled boxes: the client goes on with a line style after lineStyle() should have ended it
            var bx:Number = capL ? l : 0;
            g.beginFill(BEVEL_RGB, 0.9);
            g.drawRect(bx, 2, (capR ? w - r : w) - bx, 1);
            g.endFill();
            var bl:Number = capL ? band[0] - 1 : 0, br:Number = capR ? band[2] - 1 : 0;
            g.beginFill(RIM_RGB);
            g.drawRect(bl, band[1] - 1, w - bl - br, h - band[1] - band[3] + 2);
            g.endFill();
            g.beginFill(FILL_RGB);
            g.drawRect(bl + (capL ? 1 : 0), band[1], w - bl - br - (capL ? 1 : 0) - (capR ? 1 : 0), h - band[1] - band[3]);
            g.endFill();
            var il:Number = capL ? band[0] - 3.5 : 0, ir:Number = capR ? w - band[2] + 3.5 : w;
            var it:Number = band[1] - 3.5, ib:Number = h - band[3] + 3.5;
            g.beginFill(EDGE_RGB, 0.8);
            g.drawRect(il, it, ir - il, 1);
            g.drawRect(il, ib - 1, ir - il, 1);
            if (capL) g.drawRect(il, it + 1, 1, ib - it - 2);
            if (capR) g.drawRect(ir - 1, it + 1, 1, ib - it - 2);
            g.endFill();
        }

        // An empty slot's frame (mock .slot) at x, y (w x h, pixels): 1 px edge, the dark inside.
        public static function slot(g:Graphics, x:Number, y:Number, w:Number, h:Number):void {
            g.beginFill(SLOT_EDGE_RGB);
            g.drawRect(Math.round(x), Math.round(y), Math.round(w), Math.round(h));
            g.endFill();
            g.beginFill(SLOT_FILL_RGB);
            g.drawRect(Math.round(x) + 1, Math.round(y) + 1, Math.round(w) - 2, Math.round(h) - 2);
            g.endFill();
        }

        // ---- text ----

        // A text field in the movie's own font: a copy of a field the movie already has (its embedded Friz Quadrata).
        public static function textLike(model:TextField, size:Number, rgb:uint, align:String = "center"):TextField {
            var t:TextField = new TextField();
            noHit(t);
            var f:TextFormat = model != null ? model.getTextFormat() : new TextFormat();
            f.size = size;
            f.color = rgb;
            f.align = align;
            f.bold = false;
            t.embedFonts = model != null ? model.embedFonts : false;
            t.defaultTextFormat = f;
            t.selectable = false;
            t.mouseEnabled = false;
            t.multiline = false;
            t.wordWrap = false;
            return t;
        }

        // Puts a text field of the game's over the screen rectangle r, its font at px screen pixels, aligned as given:
        // for a field we keep where it is in the movie but whose box we place (a regen number inside its bar).
        public static function textAt(t:TextField, r:Rectangle, px:Number, align:String):void {
            if (t == null || t.parent == null) {
                return;
            }
            var tl:Point = t.parent.globalToLocal(new Point(r.x, r.y));
            var br:Point = t.parent.globalToLocal(new Point(r.right, r.bottom));
            var k:Number = (br.y - tl.y) / Math.max(1, r.height); // local units per screen pixel
            if (t.scaleX != 1) t.scaleX = 1;
            if (t.scaleY != 1) t.scaleY = 1;
            t.x = tl.x;
            t.y = tl.y;
            t.width = br.x - tl.x;
            t.height = br.y - tl.y;
            var f:TextFormat = t.defaultTextFormat;
            var size:Number = Math.max(6, Math.round(px * k));
            if (Number(f.size) != size || f.align != align) {
                f.size = size;
                f.align = align;
                t.defaultTextFormat = f;
                t.setTextFormat(f);
            }
        }

        public static function setText(t:TextField, s:String):void {
            if (t != null && t.text != s) {
                t.text = s;
            }
        }

        public static function clock(s:Number):String {
            s = Math.max(0, Math.ceil(s));
            var m:int = int(s / 60), r:int = int(s % 60);
            return m + ":" + (r < 10 ? "0" : "") + r;
        }

        // "12:34" or "1:02:03" (the game's clock text) in seconds; NaN when it isn't one.
        public static function seconds(text:String):Number {
            if (text == null) {
                return NaN;
            }
            var p:Array = Str.keep(text, Str.DIGITS + ":").split(":");
            if (p.length < 2 || p.length > 3) {
                return NaN;
            }
            var s:Number = 0;
            for each (var v:String in p) {
                if (v.length == 0) {
                    return NaN;
                }
                s = s * 60 + int(v);
            }
            return s;
        }
    }
}

// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 the OpenDawngateServer contributors.
//
// The player's own rank badge in the main menu's top bar, left of the rating and the name, with the table of all badges on
// hovering it (the same table as on the Leaderboard and the Profile page).
//
// The top bar is another movie's (MainMenuUI.gfx, maxis.MainMenu): its profile box is found by its name, mcProfile, on the
// front end's stage, and the badge is a child of it, so it moves, scales and hides with the box. The server says which badge
// (UI channel, ranks.get -> ranks.state): asked when the menu shows, and again when the rating in the box changes; the
// connection is closed after each answer. A server without badges, or an older one, never answers with one: nothing is
// drawn. A player who hides their rank gets none either; choose() tells the server their choice (ranks.show {on}), for
// the buttons on the Profile and the Leaderboard page. Nothing is looked for while the HUD is on the stage, so a match costs nothing.
//
// Pictures: UI/Scaleform/Menu/ranks/<badge>.dds (128 high) and <badge>_s.dds (80 high), added by add_live_classes.py.
package {
    import flash.display.DisplayObject;
    import flash.display.DisplayObjectContainer;
    import flash.display.Graphics;
    import flash.display.InteractiveObject;
    import flash.display.Loader;
    import flash.display.MovieClip;
    import flash.display.Sprite;
    import flash.display.Stage;
    import flash.events.Event;
    import flash.events.IOErrorEvent;
    import flash.events.MouseEvent;
    import flash.external.ExternalInterface;
    import flash.geom.Matrix;
    import flash.geom.Point;
    import flash.net.URLRequest;
    import flash.text.TextField;
    import flash.text.TextFormat;
    import flash.utils.getDefinitionByName;
    import opendawngate.ServerChannel;

    public class RankBadge extends MovieClip {
        private static const ART:String = "img://UI/Scaleform/Menu/ranks/";
        private static const LARGE:Array = [108, 128];   // the pictures' sizes: a loader's own can read 0
        private static const SMALL:Array = [66, 80];
        private static const NAMES:Object = {champion: "Champion", diamond: "Diamond", platinum: "Platinum", gold: "Gold",
            silver: "Silver", bronze: "Bronze", wood: "Unranked"};
        private static const LEADERBOARD:int = 11;       // MainMenu.kMenuOption_Leaderboard
        private static const BUTTONS:int = 8;            // mcButton0 and on
        private static const LOOK_EVERY:int = 12;        // frames between looks at the box
        private static const FIND_EVERY:int = 60;        // the same while it isn't on the stage
        private static const FIND_MAX:int = 1500;        // objects looked at in one search
        private static const FIND_DEPTH:int = 7;
        private static const ASK_WAIT:int = 480;         // frames the server has for its answer
        private static const ASK_AGAIN:int = 240;        // frames between two questions at least
        // the badge in the box's units (the top bar is drawn 1346 wide): left of the rating's text, as high as both lines
        private static const HIGH:Number = 50.5;
        private static const LEFT:Number = 57.5;
        private static const TOP:Number = 3;
        private static const BAR_W:Number = 1346;
        private static const TIP_W:int = 440;            // the table, in pixels of a 1920 wide window
        private static const TIP_H:int = 474;
        private static var self:RankBadge = null;        // a strong reference (the code movie is on no stage)

        private var tick:int = 0;
        private var stageRef:Stage = null;
        private var bar:DisplayObjectContainer = null;   // the profile box
        private var key:String = null;                   // the name and rating the last question was for
        private var askedAt:int = -ASK_AGAIN;
        private var open:Boolean = false;
        private var wish:Object = null;                  // {on} to be told: show the rank, or hide it
        private var channel:ServerChannel = new ServerChannel();
        private var badge:String = "";
        private var ranks:Object = null;
        private var mark:Sprite = null;                  // the badge
        private var tip:Sprite = null;
        private var pics:Object = {};                    // path -> Loader, each loaded once

        public function RankBadge() {
            self = this;
            mouseEnabled = false;
            mouseChildren = false;
            channel.on("hello", onHello);
            channel.on("ranks.state", onState);
            addEventListener(Event.ENTER_FRAME, onFrame, false, 0, false);
        }

        // "Show my rank" and "Hide my rank"; the server answers with ranks.state
        public static function choose(on:Boolean):void {
            if (self != null) {
                self.tell(on);
            }
        }

        // The Leaderboard screen, by the top bar's own way: its button's entry (data.id, kMenuOption_Leaderboard) told to the
        // game as MainMenu._OnMenuItemClicked does.
        public static function goLeaderboard():void {
            var m:Object = self != null && self.bar != null ? self.bar.parent : null;
            for (var up:int = 0; m != null && up < 4; up++) {
                for (var i:int = 0; i < BUTTONS; i++) {
                    var b:Object = DisplayObjectContainer(m).getChildByName("mcButton" + i);
                    if (b != null && b.data != null && b.data.id == LEADERBOARD) {
                        m.ext.OnMainOptionClicked(b.data.id);
                        m.invalidateActiveMenuOptionId();
                        return;
                    }
                }
                m = m.parent;
            }
            note("menu", "no Leaderboard button in the top bar");
        }

        private function tell(on:Boolean):void {
            var me:String = localName();
            if (me == "") {
                return;
            }
            wish = {on: on};
            askedAt = tick;
            if (open) {
                if (channel.isOpen) {
                    onHello();
                }
                return;
            }
            open = true;
            channel.open(me);
        }

        private function onHello(d:Object = null):void {
            if (wish != null) {
                channel.call("ranks.show", wish);
            } else {
                channel.call("ranks.get");
            }
        }

        private function onFrame(e:Event):void {
            tick++;
            try {
                if (tip != null && (mark == null || mark.stage == null || !over())) {
                    closeTip();
                }
                if (open && tick - askedAt > ASK_WAIT) {
                    wish = null;
                    hangUp(); // no badges on this server
                }
                if (bar != null && bar.stage == null) {
                    bar = null;
                    key = null;
                }
                if (bar == null) {
                    if (tick % FIND_EVERY == 0) {
                        find();
                    }
                } else if (tick % LOOK_EVERY == 0) {
                    look();
                }
            } catch (err:Error) {
                note("frame", err.message);
            }
        }

        // The profile box on the front end's stage, breadth first; the search ends at a match's HUD.
        private function find():void {
            if (stageRef == null) {
                stageRef = frontStage();
                if (stageRef == null) {
                    return;
                }
            }
            var q:Array = [stageRef], depths:Array = [0], seen:int = 0;
            for (var at:int = 0; at < q.length && seen < FIND_MAX; at++) {
                var c:DisplayObjectContainer = q[at];
                for (var i:int = 0; i < c.numChildren; i++) {
                    var k:DisplayObjectContainer = c.getChildAt(i) as DisplayObjectContainer;
                    seen++;
                    if (k == null) {
                        continue;
                    }
                    if (k.name == "hud") {
                        return;
                    }
                    if (k.name == "mcProfile" && k.getChildByName("m_glickoText") is TextField && k.getChildByName("m_nameText") is TextField) {
                        bar = k;
                        key = null;
                        look();
                        return;
                    }
                    if (depths[at] < FIND_DEPTH) {
                        q.push(k);
                        depths.push(depths[at] + 1);
                    }
                }
            }
        }

        private static function frontStage():Stage {
            try {
                var c:Class = getDefinitionByName("com.gravity.framework.core.IStageController") as Class;
                return getDefinitionByName("com.gravity.framework.core.inject.GInjector").getInstance(c).stage as Stage;
            } catch (err:Error) {
            }
            return null;
        }

        private function look():void {
            var r:TextField = bar.getChildByName("m_glickoText") as TextField;
            var n:TextField = bar.getChildByName("m_nameText") as TextField;
            if (r == null || n == null || n.text == "") {
                return; // the menu isn't filled yet
            }
            var now:String = n.text + "|" + (r.visible ? r.text : "");
            if (now != key && !open && tick - askedAt >= ASK_AGAIN) {
                var me:String = localName();
                if (me != "") {
                    key = now;
                    askedAt = tick;
                    open = true;
                    channel.open(me);
                }
            }
            if (badge != "" && (mark == null || mark.parent != bar)) {
                draw();
            }
        }

        private function hangUp():void {
            open = false;
            channel.close();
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

        // {badge, rating, ranks: {minGames, tiers: [{id, share, from}]}}: only what reads as that is used
        private function onState(d:Object):void {
            wish = null;
            hangUp();
            var b:String = "";
            var r:Object = null;
            try {
                if (d.badge is String && NAMES.hasOwnProperty(d.badge) && d.ranks != null && d.ranks.tiers is Array &&
                    d.ranks.tiers.length > 0 && d.ranks.tiers.length <= 5) {
                    r = {least: Number(d.ranks.minGames), tiers: []};
                    for each (var t:Object in d.ranks.tiers) {
                        if (!(t.id is String && NAMES.hasOwnProperty(t.id)) || isNaN(Number(t.share)) || isNaN(Number(t.from))) {
                            return;
                        }
                        r.tiers.push({id: String(t.id), share: Number(t.share), from: Number(t.from)});
                    }
                    b = String(d.badge);
                }
            } catch (err:Error) {
                note("state", err.message);
                return;
            }
            closeTip();
            ranks = r;
            badge = b;
            if (bar != null && bar.stage != null) {
                draw();
            }
        }

        private function draw():void {
            var pic:Loader;
            if (mark != null && mark.parent != null) {
                mark.parent.removeChild(mark);
            }
            if (badge == "") {
                return;
            }
            if (mark == null) {
                mark = new Sprite();
                mark.mouseChildren = false;
                mark.addEventListener(MouseEvent.ROLL_OVER, onOver, false, 0, false);
                mark.addEventListener(MouseEvent.ROLL_OUT, onOut, false, 0, false);
            }
            while (mark.numChildren > 0) {
                mark.removeChildAt(0);
            }
            var w:Number = HIGH * LARGE[0] / LARGE[1];
            mark.graphics.clear();
            mark.graphics.beginFill(0, 0);
            mark.graphics.drawRect(0, 0, w, HIGH);
            mark.graphics.endFill();
            var r:DisplayObject = bar.getChildByName("m_glickoText");
            mark.x = r.x - LEFT;
            mark.y = r.y - TOP;
            bar.addChild(mark);
            place(mark, badge, 0, 0, HIGH, HIGH * barScale(), "bar ");
        }

        // stage pixels per unit of the top bar
        private function barScale():Number {
            var m:Matrix = bar.transform.concatenatedMatrix;
            return m.a > 0 ? m.a : 1;
        }

        // the picture at x, y, h high, which is px pixels on the screen
        private function place(into:Sprite, id:String, x:Number, y:Number, h:Number, px:Number, group:String):void {
            var size:Array = px > 88 ? LARGE : SMALL;
            var path:String = id + (size === LARGE ? "" : "_s") + ".dds";
            var ld:Loader = pics[group + path] as Loader;
            if (ld == null) {
                ld = pics[group + path] = new Loader();
                noHit(ld);
                ld.contentLoaderInfo.addEventListener(IOErrorEvent.IO_ERROR, function (e:Event):void { note("picture", "no " + path); });
                try {
                    ld.load(new URLRequest(ART + path));
                } catch (err:Error) {
                    note("picture", err.message);
                }
            }
            ld.x = x;
            ld.y = y;
            ld.scaleX = ld.scaleY = h / size[1];
            into.addChild(ld);
        }

        private function over():Boolean {
            return mark.mouseX >= 0 && mark.mouseY >= 0 && mark.mouseX <= HIGH * LARGE[0] / LARGE[1] && mark.mouseY <= HIGH;
        }

        private function onOut(e:Event):void {
            closeTip();
        }

        private function onOver(e:Event):void {
            try {
                openTip();
            } catch (err:Error) {
                note("table", err.message);
            }
        }

        private function closeTip():void {
            if (tip != null && tip.parent != null) {
                tip.parent.removeChild(tip);
            }
            tip = null;
        }

        private function openTip():void {
            closeTip();
            if (ranks == null || mark == null || mark.stage == null) {
                return;
            }
            var s:Stage = mark.stage;
            var k:Number = barScale() * BAR_W / 1920;
            var y:int = 52;
            var tiers:Array = ranks.tiers;
            tip = new Sprite();
            noHit(tip);
            tip.mouseChildren = false;
            var g:Graphics = tip.graphics;
            fill(g, 0, 0, TIP_W, TIP_H, 0x57503F);
            fill(g, 1, 1, TIP_W - 2, TIP_H - 2, 0x0B0A0A);
            fill(g, 0, 0, TIP_W, 3, 0xEE5A33);
            line("Rank badges", 20, 28, 24, 0xFFFFFF, false, "$Header");
            for (var i:int = 0; i < tiers.length; i++) {
                row(tiers[i].id, "Top " + tiers[i].share + "%", i > 0 ? "from " + tiers[i].from : tiers[i].from + " and up", y, k);
                y += 50;
            }
            row("bronze", "Everyone else", "under " + tiers[tiers.length - 1].from, y, k);
            row("wood", "", "under " + ranks.least + " rated games", y + 50, k);
            line("Share of all rated players, from the Standard rating.", 20, y + 119, 15, 0xB9B0A4);
            line("These ratings change on the 1st of each month.", 20, y + 141, 15, 0xB9B0A4);
            tip.scaleX = tip.scaleY = k;
            var p:Point = s.globalToLocal(mark.localToGlobal(new Point(0, HIGH + 6)));
            tip.x = Math.round(Math.max(8, Math.min(p.x, s.stageWidth - TIP_W * k - 8)));
            tip.y = Math.round(Math.max(8, Math.min(p.y, s.stageHeight - TIP_H * k - 8)));
            s.addChild(tip);
        }

        private function row(id:String, share:String, from:String, y:int, k:Number):void {
            if (id == badge) { // the own one, fading to the right
                for (var i:int = 0; i < 53; i++) {
                    fill(tip.graphics, 8 + i * 8, y, 8, 48, 0x9A3420, 1 - i * 0.0135);
                }
            }
            place(tip, id, 20, y + 3, 42, 42 * k, "");
            line(NAMES[id], 70, y + 24, 20, 0xFFFFFF);
            line(share, 184, y + 24, 18, 0xFFD27A);
            line(from, TIP_W - 20, y + 24, 16, 0xCFC6B9, true);
        }

        private static function fill(g:Graphics, x:Number, y:Number, w:Number, h:Number, rgb:uint, alpha:Number = 1):void {
            g.beginFill(rgb, alpha);
            g.drawRect(x, y, w, h);
            g.endFill();
        }

        // one line of text, its middle at cy; right: x is its right end
        private function line(s:String, x:Number, cy:Number, size:Number, rgb:uint, right:Boolean = false, font:String = "$Body"):void {
            var t:TextField = new TextField();
            t.embedFonts = true;
            t.defaultTextFormat = new TextFormat(font, size * 0.87, rgb); // the client's face is larger than the page's
            t.selectable = false;
            noHit(t);
            t.width = TIP_W;
            t.height = size * 2;
            t.text = s;
            var w:Number = t.textWidth;
            t.width = w + 6;
            t.x = (right ? x - w : x) - 2;
            t.y = cy - t.textHeight / 2 - 2;
            tip.addChild(t);
        }

        private static function noHit(o:InteractiveObject):void {
            o.mouseEnabled = false;
            try {
                Object(getDefinitionByName("scaleform.gfx.InteractiveObjectEx")).setHitTestDisable(o, true);
            } catch (err:Error) {
            }
        }

        // one Assert line per reason in the game's log
        private static var noted:Object = {};

        private static function note(what:String, text:String):void {
            if (noted[what]) {
                return;
            }
            noted[what] = true;
            try {
                ExternalInterface.call("Assert", "RankBadge: " + text);
            } catch (err:Error) {
            }
        }
    }
}

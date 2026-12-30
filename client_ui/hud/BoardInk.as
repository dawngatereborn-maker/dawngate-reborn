// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 the OpenDawngateServer contributors.
//
// What the Tab scoreboard's parts (HudBoard, BoardTop, BoardDetails, BoardTip) draw with: texts placed by the middle of
// their capitals, flat shapes, pictures of the game's and the vim flame. Nothing here takes clicks.
package {
    import flash.display.Bitmap;
    import flash.display.DisplayObject;
    import flash.display.Graphics;
    import flash.display.Loader;
    import flash.display.Shape;
    import flash.display.Sprite;
    import flash.events.Event;
    import flash.events.IOErrorEvent;
    import flash.geom.Matrix;
    import flash.geom.Rectangle;
    import flash.net.URLRequest;
    import flash.text.TextField;
    import flash.text.TextFormat;
    import flash.utils.getTimer;

    import opendawngate.HudKit;

    internal class BoardInk {
        // the client's own faces: words and names, numbers, team titles
        internal static const WORD:String = "$Body", NUMBER:String = "$Header2", TITLE:String = "$Body3";
        // the middle of the capitals under a field's top, per pixel of size, over the field's own 2 pixels
        private static const MIDDLE:Object = {"$Body": 0.64, "$Header2": 0.62, "$Body3": 0.74};

        internal static const US:uint = 0x43A8F7, THEM:uint = 0xF2574A, GOLD:uint = 0xFFD166;
        internal static const LABEL:uint = 0xC3CAC5, DIM:uint = 0x949C97, PLAIN:uint = 0xF0F1EA;

        // our own pictures (re/scripts/add_live_classes.py puts them in): the three bar fills (ours,
        // the enemy's, the player's own; one under the other), the Money Pigs' icon, and the vim flame of the top HUD
        internal static const ART:String = "UI/Scaleform/HUD/dg/Board.dds";
        internal static const FILL_W:Number = 800, FILL_H:Number = 56;
        internal static const FLAME:Rectangle = new Rectangle(136, 168, 30, 44);
        internal static const PIGS_AT:Rectangle = new Rectangle(0, 168, 128, 128);

        internal static function layer(into:Sprite = null):Sprite {
            var s:Sprite = new Sprite();
            HudKit.noHit(s);
            if (into != null) {
                into.addChild(s);
            }
            return s;
        }

        internal static function shape(into:Sprite):Shape {
            var s:Shape = new Shape();
            into.addChild(s);
            return s;
        }

        // ---- seconds ----

        // Remembers when a time that the game gives in whole seconds runs out. It is read a few times a second only, so
        // its steps would come late and uneven; the end found from the readings moves closer with each. Returns the seconds
        // to show: a reading can come a moment late, and then it must not set the shown second back.
        internal static function even(ends:Object, key:String, secs:int):int {
            var now:int = getTimer(), was:Number = ends[key];
            if (secs <= 0) {
                ends[key] = 0;
                return secs;
            }
            var shown:int = was > 0 ? Math.ceil((was - now) / 1000) : -9;
            if (secs < shown || secs > shown + 2 || was <= 0) {
                ends[key] = now + secs * 1000;
            } else if (secs > shown) {
                ends[key] = now + shown * 1000;
                return Math.max(1, shown);
            }
            return secs;
        }

        // what is left of it now; was: the last reading, kept when nothing runs. Only a reading ends it.
        internal static function left(ends:Object, key:String, was:int):int {
            return was > 0 && ends[key] > 0 ? Math.max(1, Math.ceil((ends[key] - getTimer()) / 1000)) : was;
        }

        // ---- texts ----

        // A text: {t, back, face, size, key, w}. on: it stands on a picture, so it gets a dark copy one pixel lower
        // (a filter would be drawn again at every change).
        internal static function text(into:Sprite, size:Number, face:String = WORD, on:Boolean = false):Object {
            var o:Object = {back: null, face: face, size: size, key: "", w: 0};
            if (on) {
                o.back = field(into, size, face);
            }
            o.t = field(into, size, face);
            return o;
        }

        private static function field(into:Sprite, size:Number, face:String):TextField {
            var t:TextField = new TextField();
            HudKit.noHit(t);
            t.embedFonts = true;
            t.selectable = false;
            t.multiline = false;
            t.wordWrap = false;
            t.height = Math.ceil(size * 1.5) + 6;
            t.defaultTextFormat = new TextFormat(face, size, 0xFFFFFF);
            t.visible = false;
            into.addChild(t);
            return t;
        }

        // Shows s with the middle of its capitals at y, from x on (align 0), around x (0.5) or up to x (1). By the
        // measured width: the client doesn't follow a field's right and center alignment. Returns the width.
        internal static function put(o:Object, s:String, x:Number, y:Number, align:Number, rgb:uint, size:Number = 0, maxW:Number = 0):Number {
            if (size == 0) {
                size = o.size;
            }
            var key:String = s + "|" + x + "|" + y + "|" + align + "|" + rgb + "|" + size + "|" + maxW;
            if (o.key == key) {
                return o.w;
            }
            o.key = key;
            var t:TextField = o.t, b:TextField = o.back;
            t.visible = s != "";
            if (b != null) {
                b.visible = t.visible;
            }
            if (s == "") {
                return o.w = 0;
            }
            write(t, s, o.face, size, rgb);
            for (var n:int = s.length - 1; maxW > 0 && n > 0 && t.textWidth > maxW; n--) {
                write(t, s.substr(0, n) + "...", o.face, size, rgb);
            }
            o.w = t.textWidth;
            if (o.w <= 0) {
                o.key = ""; // not measured yet: again at the next look
                return 0;
            }
            t.x = x - 2 - o.w * align;
            t.y = y - 2 - MIDDLE[o.face] * size;
            t.width = o.w + 8;
            if (b != null) {
                write(b, t.text, o.face, size, 0x000000);
                b.width = t.width;
                b.x = t.x + 0.6;
                b.y = t.y + 1.2;
            }
            return o.w;
        }

        private static function write(t:TextField, s:String, face:String, size:Number, rgb:uint):void {
            var f:TextFormat = new TextFormat(face, size, rgb);
            t.defaultTextFormat = f;
            t.width = 700;
            t.height = Math.ceil(size * 1.5) + 6;
            t.text = s;
            t.setTextFormat(f);
        }

        internal static function hide(list:Array):void {
            for each (var o:Object in list) {
                put(o, "", 0, 0, 0, 0);
            }
        }

        // ---- shapes: filled only, the client doesn't draw lines ----

        internal static function rect(g:Graphics, rgb:uint, a:Number, x:Number, y:Number, w:Number, h:Number):void {
            if (w <= 0 || h <= 0) {
                return;
            }
            g.beginFill(rgb, a);
            g.drawRect(x, y, w, h);
            g.endFill();
        }

        internal static function ring(g:Graphics, rgb:uint, a:Number, x:Number, y:Number, w:Number, h:Number, t:Number):void {
            g.beginFill(rgb, a);
            edges(g, x, y, w, h, t);
            g.endFill();
        }

        // A ring's four sides in the open fill: every fill is a piece of its own to draw each frame, so what has one
        // color goes into one. Boxes of the same fill must not overlap, that would be a hole.
        internal static function edges(g:Graphics, x:Number, y:Number, w:Number, h:Number, t:Number):void {
            g.drawRect(x, y, w, t);
            g.drawRect(x, y + h - t, w, t);
            g.drawRect(x, y + t, t, h - 2 * t);
            g.drawRect(x + w - t, y + t, t, h - 2 * t);
        }

        // a round band, r its outer radius
        internal static function hoop(g:Graphics, rgb:uint, a:Number, cx:Number, cy:Number, r:Number, t:Number):void {
            g.beginFill(rgb, a);
            g.drawCircle(cx, cy, r);
            g.drawCircle(cx, cy, r - t);
            g.endFill();
        }

        internal static function fade(g:Graphics, rgbs:Array, alphas:Array, stops:Array, x:Number, y:Number, w:Number, h:Number, down:Boolean):void {
            var m:Matrix = new Matrix();
            m.createGradientBox(w, h, down ? Math.PI * 0.5 : 0, x, y);
            g.beginGradientFill("linear", rgbs, alphas, stops, m);
            g.drawRect(x, y, w, h);
            g.endFill();
        }

        internal static function wedge(g:Graphics, rgb:uint, x:Number, y:Number, w:Number, h:Number, left:Boolean):void {
            g.beginFill(rgb, 1);
            g.moveTo(left ? x + w : x, y - h * 0.5);
            g.lineTo(left ? x + w : x, y + h * 0.5);
            g.lineTo(left ? x : x + w, y);
            g.lineTo(left ? x + w : x, y - h * 0.5);
            g.endFill();
        }

        // the updated HUD's stone frame with its teal line, and the dark surface inside it
        internal static const EDGE:Number = 11;
        internal static const TOP_RGB:uint = 0x0E1415, LOW_RGB:uint = 0x090D0E;

        internal static function frame(g:Graphics, x:Number, y:Number, w:Number, h:Number):void {
            // bands only: a full rectangle under each line would paint the whole board six times
            ring(g, 0x050807, 1, x - 1, y - 1, w + 2, h + 2, 1);
            rect(g, 0x363D3A, 1, x, y, w, 7);
            rect(g, 0x2D332F, 1, x, y, 7, h);
            rect(g, 0x272C29, 1, x + w - 7, y, 7, h);
            rect(g, 0x232825, 1, x, y + h - 7, w, 7);
            rect(g, 0x58625E, 1, x, y, w, 1);
            rect(g, 0x58625E, 1, x, y, 1, h);
            rect(g, 0x3A413D, 1, x + w - 1, y, 1, h);
            rect(g, 0x343A37, 1, x, y + h - 1, w, 1);
            ring(g, 0x021416, 1, x + 7, y + 7, w - 14, h - 14, 1);
            ring(g, 0x3F8186, 1, x + 8, y + 8, w - 16, h - 16, 2);
            ring(g, 0x04191B, 1, x + 10, y + 10, w - 20, h - 20, 1);
            fade(g, [TOP_RGB, LOW_RGB], [1, 1], [0, 255], x + EDGE, y + EDGE, w - 2 * EDGE, h - 2 * EDGE, true);
        }

        // the surface's color at a height (0 to 1) with white of that strength over it
        internal static function surface(at:Number, white:Number):uint {
            var out:uint = 0;
            for (var sh:int = 16; sh >= 0; sh -= 8) {
                var a:Number = TOP_RGB >> sh & 255, b:Number = LOW_RGB >> sh & 255;
                var c:Number = a + (b - a) * Math.max(0, Math.min(1, at));
                out |= uint(Math.round(c + (255 - c) * white)) << sh;
            }
            return out;
        }

        // ---- pictures ----

        private static var pics:Array = [];

        // A picture of the game's by its path.
        internal static function pic(into:Sprite):Object {
            var o:Object = {l: HudKit.keep(new Loader()), url: "", at: "", bad: false, busy: 0, last: null, want: false};
            HudKit.noHit(o.l);
            into.addChild(o.l);
            o.l.contentLoaderInfo.addEventListener(Event.COMPLETE, function (e:Event):void {
                o.at = "";
                o.busy = 0;
                try {
                    (o.l.content as Bitmap).smoothing = true;
                } catch (err:Error) { // the client's own picture type
                }
                o.want = o.last != null; // its size can be another now
                again(o);
            });
            o.l.contentLoaderInfo.addEventListener(IOErrorEvent.IO_ERROR, function (e:Event):void {
                o.bad = true;
                o.busy = 0;
                HudKit.log("HUDPROBE board: no picture " + o.url);
            });
            pics.push(o);
            return o;
        }

        // The pictures that are still on their way, looked at again: each comes in as soon as it is there.
        internal static function late():void {
            for each (var o:Object in pics) {
                again(o);
            }
        }

        private static function again(o:Object):void {
            var n:Object = o.last;
            if (o.want && n != null) {
                show(o, n.url, n.x, n.y, n.w);
            }
        }

        // Shows the picture at url in a square of w. last: what was asked for; want: it doesn't stand yet (a picture's
        // size can read 0 as it loads).
        internal static function show(o:Object, url:String, x:Number, y:Number, w:Number):void {
            var l:Loader = o.l;
            o.want = false;
            if (url == "") {
                o.last = null;
                if (l.visible) l.visible = false;
                return;
            }
            if (o.last == null || o.last.url != url || o.last.x != x || o.last.y != y || o.last.w != w) {
                o.last = {url: url, x: x, y: y, w: w};
            }
            if (o.url != url) {
                // never a second picture while the first is on its way: the client mixes them up or drops both
                if (o.busy != 0 && getTimer() - o.busy < 3000) {
                    o.want = true;
                    if (l.visible) l.visible = false;
                    return;
                }
                o.busy = getTimer() + 1;
                o.url = url;
                o.at = "";
                o.bad = false;
                l.visible = false; // until it has its place: it comes in at its own size
                try {
                    l.load(new URLRequest("img://" + url));
                } catch (err:Error) {
                    o.bad = true;
                    o.busy = 0;
                }
            }
            var key:String = x + "|" + y + "|" + w;
            if (o.at == key || o.bad) {
                if (l.visible == o.bad) l.visible = !o.bad;
                return;
            }
            var own:Number = l.scaleX > 0 ? l.width / l.scaleX : 0;
            if (own < 2) {
                o.want = true;
                return;
            }
            o.at = key;
            l.x = x;
            l.y = y;
            l.scaleX = l.scaleY = w / own;
            if (!l.visible) l.visible = true;
        }

        // Pieces of our own picture (ART): each has a holder, filled when it is first shown.
        private static var arts:Array = []; // {s, src, w, h}

        internal static function art(into:Sprite, src:Rectangle, w:Number, h:Number):Sprite {
            var s:Sprite = layer(into);
            s.visible = false;
            arts.push({s: s, src: src, w: w, h: h});
            return s;
        }

        internal static function flame(into:Sprite, h:Number):Sprite {
            return art(into, FLAME, h * FLAME.width / FLAME.height, h);
        }

        // the same holder with another part of the picture, or another size
        internal static function cut(s:Sprite, src:Rectangle, w:Number, h:Number):void {
            for each (var a:Object in arts) {
                if (a.s === s && (a.w != w || a.h != h || !src.equals(a.src))) {
                    a.src = src;
                    a.w = w;
                    a.h = h;
                    HudKit.dropArt(s);
                }
            }
        }

        // shows a holder of art() at a place
        internal static function move(s:Sprite, x:Number, y:Number):void {
            if (!s.visible) s.visible = true;
            if (s.numChildren == 0) {
                for each (var a:Object in arts) {
                    if (a.s === s) {
                        s.addChild(HudKit.piece(ART, a.src, a.w, a.h));
                    }
                }
            }
            if (Math.abs(s.x - x) > 0.1) s.x = x;
            if (Math.abs(s.y - y) > 0.1) s.y = y;
        }

        // A picture that was off the screen can come back black: every one is loaded again when the board opens.
        internal static function reload():void {
            for each (var o:Object in pics) {
                o.url = "";
            }
            for each (o in arts) {
                HudKit.dropArt(o.s);
            }
        }

        // Forgets what stands in these layers, and only that: the last match's bar can let go after the new match's
        // board has made its own.
        internal static function drop(layers:Array):void {
            pics = without(pics, "l", layers);
            arts = without(arts, "s", layers);
        }

        private static function without(list:Array, key:String, layers:Array):Array {
            var kept:Array = [];
            for each (var o:Object in list) {
                var d:DisplayObject = o[key];
                while (d != null && layers.indexOf(d) < 0) {
                    d = d.parent;
                }
                if (d == null) {
                    kept.push(o);
                }
            }
            return kept;
        }

        // ---- numbers ----

        internal static function thousands(v:Number):String {
            var t:int = Math.round(Math.abs(v) / 100);
            return int(t / 10) + "." + t % 10 + "k";
        }

        internal static function clock(s:int):String {
            return int(s / 60) + ":" + (s % 60 < 10 ? "0" : "") + s % 60;
        }

        // seconds on an icon: minutes from 100 on
        internal static function wait(s:int):String {
            return s > 99 ? clock(s) : String(s);
        }
    }
}

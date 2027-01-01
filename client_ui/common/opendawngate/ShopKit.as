// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 the OpenDawngateServer contributors.
//
// What the shop's two classes (ShopBrowse, ShopGuides) draw alike: lettering placed by what is seen of it, and frames cut
// from the shop's own art.
//
// Lettering: a text field's own box says little about where its letters are (2 px of gutter, the room over the capitals,
// the empty part beside the first and the last letter). put() places the letters themselves: the capitals' middle on a
// line, and the first letter's left edge, the word's middle or the last letter's right edge on a point. The client
// ignores a field's right and centre alignment, so every field is left aligned.
package opendawngate {
    import flash.display.BitmapData;
    import flash.display.Graphics;
    import flash.geom.Matrix;
    import flash.geom.Rectangle;
    import flash.text.TextField;
    import flash.text.TextFormat;

    public class ShopKit {
        public static const LEFT:int = -1, CENTER:int = 0, RIGHT:int = 1;
        // the capitals' middle under the field's gutter, in letter sizes: $Header's ascent (0.9336) less half a capital
        private static const CAPS:Number = 0.5835;
        // $Header's letters: the letter, then the empty part left and right of it in thousandths of the size, plus 100
        private static const SIDES:String = "A110110B170152C150130D170150E170155F170148G150159H170170I170169J126169K170103L170105M170170N170170O150150P170133Q150140R170112S155152T115115U167167V112111W113112X135135Y110110Z150150a145147b147142c144129d145150e144134f123100g144170h145143i150150j065180k150115l150150m150143n150143o144144p150143q144145r150114s151150t103128u143150v111110w111110x135135y098092z1451500158158124824721841833190188413213251811816163162717317281521539163162+170169.201200,185185:201200%201200(201200)201200";
        private static var sides:Object = null;

        private static function side(c:String, right:Boolean):Number {
            if (sides == null) {
                sides = {};
                for (var i:int = 0; i + 6 < SIDES.length; i += 7) {
                    sides["c" + SIDES.charAt(i)] = [(Number(SIDES.substr(i + 1, 3)) - 100) / 1000,
                        (Number(SIDES.substr(i + 4, 3)) - 100) / 1000];
                }
            }
            var s:Array = sides["c" + c] as Array;
            return s == null ? 0.05 : s[right ? 1 : 0];
        }

        // the empty part before the first letter of s
        public static function before(s:String, size:Number):Number {
            return s == "" ? 0 : side(s.charAt(0), false) * size;
        }

        // s in t, its letters' middle on y; at: which part of the letters stands on x. Gives the letters' width.
        public static function put(t:TextField, s:String, size:Number, rgb:uint, x:Number, y:Number, at:int = -1):Number {
            var f:TextFormat = new TextFormat("$Header", size, rgb); // made new each time: the client gives none back
            f.align = "left";
            t.defaultTextFormat = f;
            t.text = s;
            if (s != "") {
                t.setTextFormat(f);
            }
            var w:Number = t.textWidth;
            t.width = w + 8;
            t.height = Math.ceil(size * 1.35) + 6;
            var l:Number = before(s, size);
            var ink:Number = w - l - (s == "" ? 0 : side(s.charAt(s.length - 1), true) * size);
            t.x = (at < 0 ? x : at == 0 ? x - ink / 2 : x - ink) - l - 2;
            t.y = y - 2 - CAPS * size;
            return ink;
        }

        // a frame from the atlas's rectangle r over w x h: its edges (sx, sy wide there) drawn dx, dy wide, the rest stretched
        public static function nine(g:Graphics, bd:BitmapData, r:Rectangle, sx:Number, sy:Number, dx:Number, dy:Number,
                                    w:Number, h:Number):void {
            var fx:Array = [r.x, r.x + sx, r.right - sx, r.right], fy:Array = [r.y, r.y + sy, r.bottom - sy, r.bottom];
            var tx:Array = [0, dx, w - dx, w], ty:Array = [0, dy, h - dy, h];
            for (var i:int = 0; i < 3; i++) {
                for (var j:int = 0; j < 3; j++) {
                    var kx:Number = (tx[i + 1] - tx[i]) / (fx[i + 1] - fx[i]);
                    var ky:Number = (ty[j + 1] - ty[j]) / (fy[j + 1] - fy[j]);
                    g.beginBitmapFill(bd, new Matrix(kx, 0, 0, ky, tx[i] - fx[i] * kx, ty[j] - fy[j] * ky), false, true);
                    g.drawRect(tx[i], ty[j], tx[i + 1] - tx[i], ty[j + 1] - ty[j]);
                    g.endFill();
                }
            }
        }
    }
}

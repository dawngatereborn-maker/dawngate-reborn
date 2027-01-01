// Dawngate Reborn - a question over Shaper select, in the launcher's dialog style.
//
// Compiled into ShaperSelectLoadout's ABC (same folder). It draws once when it opens and does nothing per frame: no
// timer, no ENTER_FRAME, no filters. close() lets its pictures go. Sizes are for a 1920x1080 window; fit() scales the
// whole thing with the client window, as Shaper select itself does.
//
// Real client rules kept here: no lineStyle (thin filled boxes instead), no text alignment from a format (texts are
// placed by their measured width), no filters, no reading back of text formats, no regular expressions.
package {
    import flash.display.DisplayObjectContainer;
    import flash.display.Graphics;
    import flash.display.Loader;
    import flash.display.Sprite;
    import flash.events.Event;
    import flash.events.IOErrorEvent;
    import flash.events.MouseEvent;
    import flash.geom.Point;
    import flash.net.URLRequest;
    import flash.system.LoaderContext;
    import flash.text.TextField;
    import flash.text.TextFormat;

    public class SelectPrompt extends Sprite {
        public static const ART:String = "img://UI/Scaleform/Battlegrounds/dg/";
        private static const W:Number = 720;
        private static const PAD:Number = 51;
        private static const FONT:String = "$Body3"; // the client's Mason
        private static const BTN_W:Number = 298;
        private static const BTN_H:Number = 64;

        private var scrim:Sprite = new Sprite();
        private var panel:Sprite = new Sprite();
        private var panelH:Number = 420;
        private var pics:Array = [];
        private var onAnswer:Function;
        private var playSound:Function;
        private var open:Boolean = true;
        private var lastW:Number = 0;
        private var lastH:Number = 0;

        // lines: [{t:text, s:size, c:color, y:top of the line}], all left aligned at PAD (+ indent when there is an icon)
        public function SelectPrompt(title:String, lines:Array, icon:String, yes:String, no:String, btnY:Number,
                                     answer:Function, sound:Function) {
            super();
            onAnswer = answer;
            playSound = sound;
            panelH = btnY + 111;
            scrim.addEventListener(MouseEvent.MOUSE_DOWN, eat);
            scrim.addEventListener(MouseEvent.CLICK, eat);
            addChild(scrim);
            addChild(panel);

            var g:Graphics = panel.graphics;
            box(g, 0, 0, W, panelH, 0x332D2C, 1);           // a one pixel rim: the bigger box behind
            box(g, 1, 1, W - 2, panelH - 2, 0x141113, 1);
            box(g, PAD, 117, W - 2 * PAD, 1, 0x332D2C, 1);

            text(title, PAD, 45, 38, 0xFFFFFF, W - 2 * PAD);
            for each (var l:Object in lines) {
                var x:Number = l.x != null ? Number(l.x) : PAD;
                text(String(l.t), x, Number(l.y), Number(l.s), uint(l.c), W - PAD - x);
            }
            if (icon != "") {
                pic(panel, icon, PAD, 144, 76, 76);
            }
            button("play", yes, PAD, btnY, true);
            button("dark", no, W - PAD - BTN_W, btnY, false);
        }

        private static function box(g:Graphics, x:Number, y:Number, w:Number, h:Number, c:uint, a:Number):void {
            g.beginFill(c, a);
            g.drawRect(x, y, w, h);
            g.endFill();
        }

        // One line of text whose capitals' top is about y; smaller when it would not fit.
        private function text(s:String, x:Number, y:Number, size:Number, color:uint, room:Number):TextField {
            var t:TextField = new TextField();
            t.selectable = false;
            t.mouseEnabled = false;
            t.multiline = false;
            t.wordWrap = false;
            t.embedFonts = true;
            t.width = 1200;
            t.height = size * 1.6 + 6;
            for (;;) {
                t.defaultTextFormat = new TextFormat(FONT, size, color, false);
                t.text = s;
                if (t.textWidth <= room || size <= 14) {
                    break;
                }
                size -= 1;
            }
            t.width = Math.max(t.textWidth, 10) + 8;
            t.x = x - 2;
            t.y = y;
            panel.addChild(t);
            return t;
        }

        private function button(art:String, label:String, x:Number, y:Number, main:Boolean):void {
            var b:Sprite = new Sprite();
            b.x = x;
            b.y = y;
            b.buttonMode = true;
            b.useHandCursor = true;
            b.mouseChildren = false;
            box(b.graphics, 0, 0, BTN_W, BTN_H, 0x141113, 1); // the whole button takes clicks, picture or not
            var off:Loader = pic(b, ART + art + ".dds", 0, 0, BTN_W, BTN_H, function ():void {
                box(b.graphics, 3, 3, BTN_W - 6, BTN_H - 6, main ? 0xA92F1F : 0x4A4646, 1); // no picture: a plain button
                box(b.graphics, 4, 4, BTN_W - 8, BTN_H - 8, main ? 0xA92F1F : 0x171516, 1);
            });
            var over:Loader = pic(b, ART + art + "_on.dds", 0, 0, BTN_W, BTN_H);
            over.visible = false;
            var t:TextField = text(label, 0, 0, 24, main ? 0xFFFFFF : 0xF3EADC, BTN_W - 60);
            b.addChild(t);
            t.x = Math.round((BTN_W - t.textWidth) * 0.5) - 2;
            t.y = Math.round(BTN_H * 0.5 - 2 - 0.64 * 24);
            b.addEventListener(MouseEvent.ROLL_OVER, function (e:MouseEvent):void {
                over.visible = true;
                off.visible = false;
                sound(5);
            });
            b.addEventListener(MouseEvent.ROLL_OUT, function (e:MouseEvent):void {
                over.visible = false;
                off.visible = true;
                sound(6);
            });
            b.addEventListener(MouseEvent.MOUSE_DOWN, eat);
            b.addEventListener(MouseEvent.CLICK, function (e:MouseEvent):void {
                e.stopImmediatePropagation();
                if (!open) {
                    return;
                }
                sound(2);
                var f:Function = onAnswer;
                close();
                if (f != null) {
                    f(main);
                }
            });
            panel.addChild(b);
        }

        private function sound(id:int):void {
            if (playSound != null) {
                playSound(id);
            }
        }

        private function pic(into:DisplayObjectContainer, url:String, x:Number, y:Number, w:Number, h:Number,
                             missing:Function = null):Loader {
            var l:Loader = new Loader();
            l.x = x;
            l.y = y;
            l.mouseEnabled = false;
            l.mouseChildren = false;
            l.contentLoaderInfo.addEventListener(IOErrorEvent.IO_ERROR, function (e:Event):void {
                if (open && missing != null) {
                    missing();
                }
            });
            l.contentLoaderInfo.addEventListener(Event.COMPLETE, function (e:Event):void {
                try { // a size can read 0 at first in the client: then the picture keeps its own size, which is right
                    var pw:Number = l.contentLoaderInfo.width, ph:Number = l.contentLoaderInfo.height;
                    if (pw > 1 && ph > 1) {
                        l.scaleX = w / pw;
                        l.scaleY = h / ph;
                    }
                } catch (err:Error) {
                }
            });
            pics.push(l);
            into.addChild(l);
            try {
                l.load(new URLRequest(url), new LoaderContext());
            } catch (err2:Error) {
            }
            return l;
        }

        private function eat(e:Event):void {
            e.stopImmediatePropagation();
        }

        // Cheap to call often: it only draws when the window's size changed.
        public function fit():void {
            if (!open || stage == null || parent == null) {
                return;
            }
            var sw:Number = stage.stageWidth, sh:Number = stage.stageHeight;
            var tl:Point = parent.globalToLocal(new Point(0, 0));
            var br:Point = parent.globalToLocal(new Point(sw, sh));
            var w:Number = br.x - tl.x, h:Number = br.y - tl.y;
            if (w < 10 || h < 10 || (Math.abs(w - lastW) < 0.5 && Math.abs(h - lastH) < 0.5)) {
                return;
            }
            lastW = w;
            lastH = h;
            scrim.graphics.clear();
            box(scrim.graphics, tl.x, tl.y, w, h, 0x0E0C0D, 0.75);
            var k:Number = Math.min(w / 1920, h / 1080);
            panel.scaleX = panel.scaleY = k;
            panel.x = Math.round(tl.x + (w - W * k) * 0.5);
            panel.y = Math.round(tl.y + h * 0.5 - 190 * k);
        }

        public function close():void {
            if (!open) {
                return;
            }
            open = false;
            for each (var l:Loader in pics) {
                try {
                    l.unload();
                } catch (err:Error) {
                }
                if (l.parent != null) {
                    l.parent.removeChild(l);
                }
            }
            pics = [];
            scrim.graphics.clear();
            onAnswer = null;
            playSound = null;
            if (parent != null) {
                parent.removeChild(this);
            }
        }

        public function get isOpen():Boolean {
            return open;
        }
    }
}

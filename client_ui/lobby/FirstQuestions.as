// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 the OpenDawngateServer contributors.
//
// Two questions on Home at a player's first login (BALANCE2): have they played other MOBAs, have they played Dawngate.
// The answers are what the custom lobby's fair teams go by until rated games know the player (FairTeams.as; the server's
// side: server/internal/blaze/balance.go). An account from before the questions gets them at its next login, unless its
// rated games say enough.
//
//     welcome.ask                                            -> the server, once Home is up
//     welcome.state {ask}                                    <- the server
//     welcome.answer {moba, dawngate} or {later: true}       -> the server
//
// The window lies over Home's page alone (HomePageBodyView: its web view's area), so PLAY and the menu above it stay
// free, and it goes with Home. One click answers a question; the second answer is sent. The connection is up only while
// Home shows and the server hasn't said no: a player who has answered costs one short connection per start.
//
// The answers are cards with Shapers of the 2014 press kit before the login screen's landscape (art/fq_*.dds, 276 x 440,
// DXT5), their names on the front end's own buttons (PLAY's flame and the dark one, art/play.dds and dark.dds).
// All of it is in our archive under UI/Scaleform/Battlegrounds/dg/. Without the pictures the cards are plain.
//
// LobbyReady makes the one instance: it is the class of ours that lives in the front end from the start.
package {
    import flash.display.DisplayObjectContainer;
    import flash.display.Graphics;
    import flash.display.Loader;
    import flash.display.Sprite;
    import flash.events.Event;
    import flash.events.IOErrorEvent;
    import flash.events.MouseEvent;
    import flash.external.ExternalInterface;
    import flash.net.URLRequest;
    import flash.system.LoaderContext;
    import flash.text.TextField;
    import flash.text.TextFormat;
    import flash.utils.getDefinitionByName;
    import flash.utils.getTimer;

    import opendawngate.ServerChannel;

    public class FirstQuestions {
        private static const COMPONENT_CLASS:String = "com.gravity.framework.component.GComponent";
        private static const COMPONENT_ID:String = "homepage";
        private static const ART:String = "img://UI/Scaleform/Battlegrounds/dg/";

        // the server knows the answers by their place, from 1 on (rating.Experience)
        private static const NOTE:String = "This helps us make fair teams. Other players never see your answers.";
        private static const PAGES:Array = [
            {key: "moba", ask: "Have you played other MOBAs?", say: ["New to me", "For fun", "Ranked", "High rank"],
                art: ["fq_m1.dds", "fq_m2.dds", "fq_m3.dds", "fq_m4.dds"]},
            {key: "dawngate", ask: "Have you played Dawngate before?", say: ["New to me", "Played before", "Know it well"],
                art: ["fq_d1.dds", "fq_d2.dds", "fq_d3.dds"]}
        ];
        private static const LATER:String = "Ask me later";
        private static const BACK:String = "Back";

        private static const W:int = 1176;
        private static const H:int = 672;
        private static const CARD_W:int = 276;   // the cards' own size, the Shaper's head above the frame included
        private static const CARD_H:int = 440;
        private static const CARD_Y:int = 116;
        private static const GAP:int = 24;
        private static const BTN_W:int = 242;    // the name below, on the front end's buttons (298 x 64)
        private static const BTN_H:int = 52;
        private static const BTN_Y:int = 398;    // from the card's top: half on its lower edge
        private static const RED:uint = 0xD8402A;
        private static const GREY:uint = 0x5A524C;
        private static const COME_MS:int = 260;  // a card comes in
        private static const STEP_MS:int = 70;   // the next one so much later
        private static const GO_MS:int = 200;    // the answer shows before the next page
        private static const WHITE:uint = 0xFFFFFF;
        private static const CREAM:uint = 0xF3EADC;
        private static const DIM:uint = 0xB5ADA2;

        private static const LOOK_EVERY:int = 15; // frames between looks for Home
        private static const SETTLE_MS:int = 1000; // Home is up this long before the window comes
        private static const PATIENCE_MS:int = 15000; // for the server's answer; an older server never gives one

        private var channel:ServerChannel = new ServerChannel();
        private var say:Function;
        private var tick:int = 0;
        private var who:String = "";        // the player all this is about
        private var known:Boolean = false;  // nothing (more) to ask in this run
        private var ask:Boolean = false;
        private var linked:Boolean = false;
        private var homeAt:int = 0;         // since when Home is up; 0: it isn't
        private var body:Object = null;     // Home's HomePageBodyView

        private var win:Sprite = null;
        private var panel:Sprite = null;
        private var sheet:Sprite = null;    // the current page's part of the panel
        private var page:int = 0;
        private var picks:Object = {};
        private var cards:Array = [];       // {s, on, off, name, label, n, x, k (hover 0..1), a (alpha)}
        private var over:Object = null;     // the card under the pointer
        private var pageAt:int = 0;         // when the page came
        private var goAt:int = 0;           // an answer was clicked: when; 0: none
        private var gone:Object = null;     // its card
        private var pics:Array = [];
        private var sizeW:Number = 0;
        private var sizeH:Number = 0;

        // frames: what gives ENTER_FRAME for as long as the front end lives
        public function FirstQuestions(frames:Sprite, say:Function) {
            this.say = say;
            channel.on("hello", onHello);
            channel.on("welcome.state", onState);
            frames.addEventListener(Event.ENTER_FRAME, onFrame, false, 0, false);
        }

        private function onFrame(e:Event):void {
            var due:Boolean = ++tick % LOOK_EVERY == 0;
            if (!due && win == null) {
                return;
            }
            try {
                if (due) {
                    look();
                }
                if (win != null) {
                    move();
                }
            } catch (err:Error) {
                known = true; // once is enough: Home itself must not suffer
                away();
                say("the first questions: " + err.message);
            }
        }

        private function look():void {
            var b:Object = homeBody();
            if (b == null || b != body) {
                away();
                body = b;
                if (b == null) {
                    return;
                }
                homeAt = getTimer();
            }
            if (win != null) {
                fit();
                return;
            }
            if (getTimer() - homeAt < SETTLE_MS) {
                return;
            }
            var me:String = who != "" && linked ? who : localName();
            if (me == "") {
                return;
            }
            if (me != who) { // another login in the same client
                who = me;
                known = false;
                ask = false;
                page = 0;
                picks = {};
            }
            if (known) {
                return;
            }
            if (!linked) {
                linked = true;
                channel.open(me);
            } else if (ask) {
                show();
            } else if (getTimer() - homeAt > PATIENCE_MS) {
                known = true;
                unlink();
            }
        }

        // Home went (another screen, a match, the login): the window and the connection go too; the answer so far stays
        private function away():void {
            homeAt = 0;
            body = null;
            ask = false;
            removeWindow();
            unlink();
        }

        private function unlink():void {
            if (linked) {
                linked = false;
                channel.close();
            }
        }

        // Home's body while it is on the screen with its page laid out, else null
        private function homeBody():Object {
            var c:Object = getDefinitionByName(COMPONENT_CLASS).find(COMPONENT_ID);
            var v:Object = c == null ? null : c.view;
            if (v == null || !v.isShown) {
                return null;
            }
            var b:Object = v.bodyView;
            if (b == null || b.webView == null || !b.webView.visible || !(b.webView.textureWidth > 50)) {
                return null;
            }
            var box:DisplayObjectContainer = b.displayContainer as DisplayObjectContainer;
            return box != null && box.stage != null ? b : null;
        }

        private static function localName():String {
            try {
                var u:Object = ExternalInterface.call("MaxisChat.GetLocalUser");
                if (u != null && u.m_persona is String && u.m_persona.length <= 64) {
                    return String(u.m_persona);
                }
            } catch (err:Error) {
            }
            return "";
        }

        // ---- the server ----

        private function onHello(data:Object):void {
            channel.call("welcome.ask");
        }

        private function onState(data:Object):void {
            if (!linked) {
                return;
            }
            ask = data != null && data.ask === true;
            if (!ask) {
                known = true;
                removeWindow();
                unlink();
            }
        }

        // the window stays while the channel is down: the answer would be lost
        private function send(args:Object):Boolean {
            if (channel.call("welcome.answer", args)) {
                known = true; // the server's welcome.state follows and ends the connection
                ask = false;
                removeWindow();
                return true;
            }
            return false;
        }

        // ---- the window ----

        private function show():void {
            var box:DisplayObjectContainer = body.displayContainer as DisplayObjectContainer;
            win = new Sprite();
            for each (var type:String in [MouseEvent.CLICK, MouseEvent.MOUSE_DOWN, MouseEvent.MOUSE_UP, MouseEvent.MOUSE_WHEEL,
                    MouseEvent.MOUSE_MOVE]) {
                win.addEventListener(type, eat, false, 0, false); // nothing of it for the page below
            }
            panel = new Sprite();
            win.addChild(panel);
            drawPage();
            sizeW = sizeH = 0;
            box.addChild(win);
            fit();
        }

        private function drawPage():void {
            dropPics();
            if (sheet != null) {
                panel.removeChild(sheet);
            }
            sheet = new Sprite();
            panel.addChild(sheet);
            cards = [];
            over = gone = null;
            goAt = 0;
            pageAt = getTimer();
            var p:Object = PAGES[page];
            middle(put(sheet, "$Header", 40, WHITE, p.ask, 0, 0));
            middle(put(sheet, "$Body", 22, DIM, NOTE, 0, 60));
            var n:int = p.say.length;
            for (var i:int = 0; i < n; i++) {
                answer(p.say[i], p.art[i], i + 1, (W - n * CARD_W - (n - 1) * GAP) / 2 + i * (CARD_W + GAP));
            }
            for (i = 0; i < PAGES.length; i++) { // which question this is
                rect(sheet.graphics, i == page ? RED : GREY, W / 2 - PAGES.length * 28 + i * 56 + 4, 598, 48, 4);
            }
            link(page == 0 ? LATER : BACK, 618, page == 0 ? onLater : onBack);
            move();
        }

        private static function middle(t:TextField):void {
            t.x = Math.round((W - t.textWidth) / 2 - 2);
        }

        private function answer(label:String, art:String, n:int, x:int):void {
            var b:Sprite = new Sprite();
            b.buttonMode = true;
            b.mouseChildren = false;
            b.graphics.beginFill(0x141113); // what takes the click; also the card while its picture is missing
            b.graphics.drawRect(0, 60, CARD_W, CARD_H - 60);
            b.graphics.endFill();
            pic(b, art, 0, 0, CARD_W, CARD_H);
            var c:Object = {s: b, label: label, n: n, x: x, k: 0, a: 0};
            c.off = plate(b, "dark.dds", 0x4A463E, 0x171516);
            c.on = plate(b, "play.dds", 0xA92F1F, 0xA92F1F);
            c.name = put(b, "$Header", 22, CREAM, label, 0, 0);
            c.name.x = Math.round((CARD_W - c.name.textWidth) / 2 - 2);
            c.name.y = Math.round(BTN_Y + (BTN_H - c.name.textHeight) / 2 - 2);
            light(c, picks[PAGES[page].key] == n);
            b.addEventListener(MouseEvent.ROLL_OVER, function (e:MouseEvent):void {
                if (goAt == 0) {
                    over = c;
                    b.parent.setChildIndex(b, b.parent.numChildren - 1);
                    light(c, true);
                    sound(5);
                }
            }, false, 0, false);
            b.addEventListener(MouseEvent.ROLL_OUT, function (e:MouseEvent):void {
                if (over == c) {
                    over = null;
                }
                if (goAt == 0) {
                    light(c, picks[PAGES[page].key] == n);
                }
            }, false, 0, false);
            b.addEventListener(MouseEvent.CLICK, function (e:MouseEvent):void {
                if (goAt == 0) { // a double click doesn't answer the next question too
                    sound(2);
                    gone = c;
                    goAt = getTimer();
                    light(c, true);
                }
            }, false, 0, false);
            cards.push(c);
            sheet.addChild(b);
        }

        private function plate(to:Sprite, file:String, rim:uint, fill:uint):Sprite {
            var s:Sprite = new Sprite();
            s.y = BTN_Y;
            s.x = (CARD_W - BTN_W) / 2;
            rect(s.graphics, rim, 4, 4, BTN_W - 8, BTN_H - 8); // seen only while the picture is missing
            rect(s.graphics, fill, 5, 5, BTN_W - 10, BTN_H - 10);
            pic(s, file, 0, 0, BTN_W, BTN_H, s.graphics);
            to.addChild(s);
            return s;
        }

        private static function light(c:Object, on:Boolean):void {
            c.on.visible = on;
            c.off.visible = !on;
        }

        // every frame while the window is up: the cards come in one after the other, the one under the pointer rises and
        // the others step back
        private function move():void {
            var now:int = getTimer();
            if (goAt != 0 && now - goAt >= GO_MS) {
                pick(gone.n);
                return;
            }
            for (var i:int = 0; i < cards.length; i++) {
                var c:Object = cards[i];
                var t:Number = Math.max(0, Math.min(1, (now - pageAt - i * STEP_MS) / COME_MS));
                t = 1 - (1 - t) * (1 - t) * (1 - t);
                var front:Object = gone != null ? gone : over;
                c.k += ((front == c ? 1 : 0) - c.k) * 0.3;
                c.a += ((front == null || front == c ? 1 : gone != null ? 0.25 : 0.6) - c.a) * 0.3;
                if (t < 1) {
                    c.a = 1;
                }
                var z:Number = 1 + 0.04 * c.k;
                c.s.scaleX = c.s.scaleY = z;
                c.s.x = c.x - CARD_W * (z - 1) / 2;
                c.s.y = CARD_Y + 40 * (1 - t) - 8 * c.k - CARD_H * (z - 1) / 2;
                c.s.alpha = t * c.a;
            }
        }

        private function pick(n:int):void {
            goAt = 0;
            picks[PAGES[page].key] = n;
            if (page < PAGES.length - 1) {
                page++;
                drawPage();
            } else if (!send({moba: picks.moba, dawngate: picks.dawngate})) {
                gone = null; // no connection right now: the cards come back for another click
            }
        }

        private function onLater(e:MouseEvent):void {
            sound(2);
            send({later: true});
        }

        private function onBack(e:MouseEvent):void {
            sound(2);
            page--;
            drawPage();
        }

        private function link(label:String, y:int, click:Function):void {
            var b:Sprite = new Sprite();
            b.y = y;
            b.buttonMode = true;
            b.mouseChildren = false;
            var t:TextField = put(b, "$Body", 20, DIM, label, 0, 10);
            b.x = Math.round((W - t.textWidth) / 2 - 2);
            b.graphics.beginFill(0, 0.01); // the client passes no click to a fill it can't see
            b.graphics.drawRect(-10, 0, t.textWidth + 24, 40);
            b.graphics.endFill();
            b.addEventListener(MouseEvent.CLICK, click, false, 0, false);
            b.addEventListener(MouseEvent.ROLL_OVER, function (e:MouseEvent):void {
                write(t, "$Body", 20, WHITE, label);
            }, false, 0, false);
            b.addEventListener(MouseEvent.ROLL_OUT, function (e:MouseEvent):void {
                write(t, "$Body", 20, DIM, label);
            }, false, 0, false);
            sheet.addChild(b);
        }

        // over the page's area, smaller where that is small
        private function fit():void {
            var w:Number = body.webView.textureWidth;
            var h:Number = body.webView.textureHeight;
            var box:DisplayObjectContainer = win.parent;
            if (box != null && box.getChildIndex(win) != box.numChildren - 1) {
                box.setChildIndex(win, box.numChildren - 1);
            }
            if (Math.abs(w - sizeW) < 0.5 && Math.abs(h - sizeH) < 0.5) {
                return;
            }
            sizeW = w;
            sizeH = h;
            win.graphics.clear();
            win.graphics.beginFill(0x0E0C0D, 0.95);
            win.graphics.drawRect(0, 0, w, h);
            win.graphics.endFill();
            var s:Number = Math.min(1, (w - 40) / W, (h - 40) / H);
            panel.scaleX = panel.scaleY = s;
            panel.x = Math.round((w - W * s) / 2);
            panel.y = Math.round((h - H * s) / 2);
        }

        private function removeWindow():void {
            if (win == null) {
                return;
            }
            dropPics();
            if (win.parent != null) {
                win.parent.removeChild(win);
            }
            win = null;
            panel = null;
            sheet = null;
            cards = [];
            over = gone = null;
            goAt = 0;
        }

        private function eat(e:MouseEvent):void {
            e.stopPropagation();
        }

        // ---- helpers ----

        // a picture at the given size, whatever size it reports; under: a stand-in that goes once it is there
        private function pic(to:Sprite, file:String, x:int, y:int, w:int, h:int, under:Graphics = null):void {
            var ld:Loader = new Loader();
            ld.mouseEnabled = false;
            ld.mouseChildren = false;
            ld.x = x;
            ld.y = y;
            if (under != null) { // a button's picture is 298 x 64; a card's is drawn at its own size
                ld.scaleX = w / 298;
                ld.scaleY = h / 64;
            }
            var holder:Loader = ld;
            ld.contentLoaderInfo.addEventListener(IOErrorEvent.IO_ERROR, function (e:Event):void {
            }, false, 0, false);
            ld.contentLoaderInfo.addEventListener(Event.COMPLETE, function (e:Event):void {
                try {
                    var pw:Number = holder.contentLoaderInfo.width; // 0 for a texture whose size isn't known yet
                    var ph:Number = holder.contentLoaderInfo.height;
                    if (pw > 1 && ph > 1) {
                        holder.scaleX = w / pw;
                        holder.scaleY = h / ph;
                    }
                    if (under != null) {
                        under.clear();
                    }
                } catch (err:Error) {
                }
            }, false, 0, false);
            pics.push(ld);
            to.addChild(ld);
            try {
                ld.load(new URLRequest(ART + file), new LoaderContext());
            } catch (err:Error) {
            }
        }

        private function dropPics():void {
            for each (var ld:Loader in pics) {
                try {
                    ld.unload();
                } catch (err:Error) {
                }
                if (ld.parent != null) {
                    ld.parent.removeChild(ld);
                }
            }
            pics = [];
        }

        private static function sound(id:int):void {
            try {
                ExternalInterface.call("Global.OnInteractEvent", id);
            } catch (err:Error) {
            }
        }

        private static function rect(g:Graphics, color:uint, x:Number, y:Number, w:Number, h:Number):void {
            g.beginFill(color);
            g.drawRect(x, y, w, h);
            g.endFill();
        }

        // the text in a new format each time (the client loses a format that is read back), its field just big enough
        private static function write(t:TextField, font:String, size:int, color:uint, s:String):void {
            var f:TextFormat = new TextFormat(font, size, color);
            t.defaultTextFormat = f;
            t.width = W;
            t.height = size * 1.5 + 4;
            t.text = s;
            t.setTextFormat(f);
            t.width = t.textWidth + 8;
        }

        private static function put(to:Sprite, font:String, size:int, color:uint, s:String, x:Number, y:Number):TextField {
            var t:TextField = new TextField();
            t.embedFonts = true;
            t.selectable = false;
            t.mouseEnabled = false;
            t.multiline = false;
            t.wordWrap = false;
            write(t, font, size, color, s);
            t.x = x - 2;
            t.y = y - 2 - Math.round(size * 0.12);
            to.addChild(t);
            return t;
        }
    }
}

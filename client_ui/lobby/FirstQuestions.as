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
// The look is the Shaper select pop-ups' (panel, PLAY's own flame and the dark button at their own size), whose pictures
// are UI/Scaleform/Battlegrounds/dg/dark.dds and play.dds in our archive. Without them the buttons are plain.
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
        private static const TITLE:String = "How much have you played?";
        private static const NOTE:String = "This helps us make fair teams. Other players never see your answers.";
        private static const PAGES:Array = [
            {key: "moba", ask: "Have you played other MOBAs?", say: ["New to me", "For fun", "Ranked", "High rank"]},
            {key: "dawngate", ask: "Have you played Dawngate before?", say: ["New to me", "Played before", "Know it well"]}
        ];
        private static const LATER:String = "Ask me later";
        private static const BACK:String = "Back";

        private static const W:int = 720;
        private static const H:int = 446;
        private static const PAD:int = 50;
        private static const BTN_W:int = 298;    // the pictures' own size
        private static const BTN_H:int = 64;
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
            if (++tick % LOOK_EVERY != 0) {
                return;
            }
            try {
                look();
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
        private function send(args:Object):void {
            if (channel.call("welcome.answer", args)) {
                known = true; // the server's welcome.state follows and ends the connection
                ask = false;
                removeWindow();
            }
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
            var g:Graphics = panel.graphics;
            rect(g, 0x332D2C, 0, 0, W, H);
            rect(g, 0x141113, 1, 1, W - 2, H - 2);
            rect(g, 0x332D2C, PAD, 132, W - 2 * PAD, 1);
            put(panel, "$Header", 32, WHITE, TITLE, PAD, 40);
            put(panel, "$Body", 20, DIM, NOTE, PAD, 90);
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
            var p:Object = PAGES[page];
            put(sheet, "$Body", 26, CREAM, p.ask, PAD, 158);
            for (var i:int = 0; i < p.say.length; i++) {
                answer(p.say[i], i + 1, picks[p.key] == i + 1, PAD + (i % 2) * (W - 2 * PAD - BTN_W), 210 + int(i / 2) * 78);
            }
            link(page == 0 ? LATER : BACK, PAD, 382, page == 0 ? onLater : onBack);
            var n:TextField = put(sheet, "$Body", 20, DIM, (page + 1) + " / " + PAGES.length, 0, 392);
            n.x = Math.round(W - PAD - n.textWidth - 2);
        }

        private function answer(label:String, n:int, picked:Boolean, x:int, y:int):void {
            var b:Sprite = new Sprite();
            b.x = x;
            b.y = y;
            b.buttonMode = true;
            b.mouseChildren = false;
            rect(b.graphics, 0x141113, 0, 0, BTN_W, BTN_H); // also what takes the click
            var off:Loader = pic(b, "dark.dds", 0x4A463E, 0x171516);
            var on:Loader = pic(b, "play.dds", 0xA92F1F, 0xA92F1F);
            off.visible = !picked;
            on.visible = picked;
            var t:TextField = put(b, "$Body", 24, picked ? WHITE : CREAM, label, 0, 0);
            t.x = Math.round((BTN_W - t.textWidth) / 2 - 2);
            t.y = Math.round((BTN_H - t.textHeight) / 2 - 3);
            b.addEventListener(MouseEvent.ROLL_OVER, function (e:MouseEvent):void {
                on.visible = true;
                off.visible = false;
                write(t, "$Body", 24, WHITE, label);
                sound(5);
            }, false, 0, false);
            b.addEventListener(MouseEvent.ROLL_OUT, function (e:MouseEvent):void {
                on.visible = picked;
                off.visible = !picked;
                write(t, "$Body", 24, picked ? WHITE : CREAM, label);
            }, false, 0, false);
            b.addEventListener(MouseEvent.CLICK, function (e:MouseEvent):void {
                sound(2);
                pick(n);
            }, false, 0, false);
            sheet.addChild(b);
        }

        private function pick(n:int):void {
            picks[PAGES[page].key] = n;
            if (page < PAGES.length - 1) {
                page++;
                drawPage();
            } else {
                send({moba: picks.moba, dawngate: picks.dawngate});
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

        private function link(label:String, x:int, y:int, click:Function):void {
            var b:Sprite = new Sprite();
            b.x = x;
            b.y = y;
            b.buttonMode = true;
            b.mouseChildren = false;
            var t:TextField = put(b, "$Body", 20, DIM, label, 0, 10);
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
            win.graphics.beginFill(0x0E0C0D, 0.75);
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
        }

        private function eat(e:MouseEvent):void {
            e.stopPropagation();
        }

        // ---- helpers ----

        // a picture at the button's size; two plain boxes when it is missing
        private function pic(to:Sprite, file:String, rim:uint, fill:uint):Loader {
            var ld:Loader = new Loader();
            ld.mouseEnabled = false;
            ld.mouseChildren = false;
            var holder:Loader = ld;
            ld.contentLoaderInfo.addEventListener(IOErrorEvent.IO_ERROR, function (e:Event):void {
                if (file == "dark.dds") {
                    rect(to.graphics, rim, 3, 3, BTN_W - 6, BTN_H - 6);
                    rect(to.graphics, fill, 4, 4, BTN_W - 8, BTN_H - 8);
                }
            }, false, 0, false);
            ld.contentLoaderInfo.addEventListener(Event.COMPLETE, function (e:Event):void {
                try {
                    var w:Number = holder.contentLoaderInfo.width; // 0 for a texture whose size isn't known yet
                    var h:Number = holder.contentLoaderInfo.height;
                    if (w > 1 && h > 1) {
                        holder.scaleX = BTN_W / w;
                        holder.scaleY = BTN_H / h;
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
            return ld;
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

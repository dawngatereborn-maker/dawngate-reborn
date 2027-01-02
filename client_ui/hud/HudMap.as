// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 the OpenDawngateServer contributors.
//
// The HUD rework's minimap (the Minimap symbol, HudKit): the map in its own full frame (the movie's frame art, the
// minimap atlas' frame with its button band, drawn nine-sliced on all four sides), flush with the screen's bottom right
// corner, and the buttons spread evenly along the frame's top band: Alert ping, Danger ping, camera lock, Scoreboard,
// Settings. Recall leaves the map for the bottom bar's spare cell beside the ward (settings "recall": "bar", the
// default, or "map").
//
// The map clip (mcMinimap) stays the panel's own child; it is sized to the mock's (260 units at the bar's scale; the
// game's own stops growing at 1.2) and moved so that the frame is flush with the corner. The map itself is drawn by the game's engine over the clip, so each move is told to it the way the panel's
// own draw() does (Minimap.PositionChanged, SizeChanged). Players with the minimap on the left get the frame there.
// Settings "mapMove" 0 keeps the map where the game puts it and draws the frame around it.
//
// Settings (HudKit): map 0 turns the class off; scale (the bar's cells for Recall); recall bar|map; mapMove; debug.
//
// Build: re/scripts/build_picker.py build hudmap
package {
    import flash.utils.getTimer;
    import flash.display.Stage;
    import flash.events.MouseEvent;
    import flash.display.BitmapData;
    import flash.display.DisplayObject;
    import flash.display.DisplayObjectContainer;
    import flash.display.Graphics;
    import flash.display.MovieClip;
    import flash.display.Sprite;
    import flash.events.Event;
    import flash.external.ExternalInterface;
    import flash.geom.ColorTransform;
    import flash.geom.Point;
    import flash.geom.Rectangle;
    import flash.text.TextField;
    import flash.text.TextFormat;

    import opendawngate.HudKit;

    public class HudMap extends MovieClip {
        // the frame's sides on screen at scale 1: thinner than the mock's 18 48 18 16 (Decade, 2026-12-22, "thinner map
        // border"); the top keeps room for the buttons
        private static const BAND:Array = [11, 36, 11, 10];
        private static const BUTTONS:Array = ["mcPingAttack", "mcPingCaution", "mcToggleCamera", "mcScoreboard", "mcSettings"];
        private static const RECALL:String = "mcReturnToBase";
        private static const RECALL_SPOT:Array = [638, 52, 32, 32]; // the bar's right section (HudKit plate units)
        private static const MAP_PX:Number = 260;
        private static const BTN_W:Number = 34, BTN_H:Number = 24, BAND_TOP:Number = 5;
        private static const BTN_LIFT:Number = 1.6;
        private static const BTN_BOX:Number = 22, BTN_MID:Number = 13; // build 11: icons 7-11 px and 2 px high in a 25 px band
        private static const BTN_ADD:Number = 60; // the mock's buttons are near white, the game's dull teal

        private var cfg:Object = null;
        private var frames:int = 0;
        private var hooked:Boolean = false;
        private var off:Boolean = false;
        private var host:MovieClip = null;
        private var move:Boolean = true;
        private var told:String = "";  // the map's place the engine was last told
        private var toldAt:int = 0;
        // the player's own map size, per cent of the HUD's (hud.prefs "map", kept by the server)
        private static const SIZE_MIN:int = 70, SIZE_MAX:int = 150, SIZE_STEP:int = 20; // build 23 (Decade: too slow, small steps)
        private var through:int = -1;
        private var smaller:Sprite = null;
        private var larger:Sprite = null;
        private var clickLogs:int = 0;
        private var clickStage:Stage = null;
        private var mapNow:Rectangle = null;
        private var lastMapDown:MouseEvent = null;

        // test builds: who takes a press on the map (the first 12), to prove the cause in the game
        private function onMapDown(e:MouseEvent):void {
            if (e == lastMapDown || clickLogs >= 12 || mapNow == null || !mapNow.contains(e.stageX, e.stageY)) {
                return;
            }
            lastMapDown = e;
            clickLogs++;
            var path:String = "";
            var o:DisplayObject = e.target as DisplayObject;
            for (var k:int = 0; k < 6 && o != null; k++) {
                path = o.name + (path != "" ? "/" + path : "");
                o = o.parent;
            }
            HudKit.log("HUDPROBE map press at " + Math.round(e.stageX) + "," + Math.round(e.stageY) + " target=" + path
                + " map=" + Math.round(mapNow.x) + "," + Math.round(mapNow.y) + "," + Math.round(mapNow.width) + " told=" + told);
        }
        private var buttons:Array = [];
        private var recall:Object = null;
        // A spectator's two menus over the map (whose sight, which camera), above the game's own frame (its top is
        // FRAME_Y0 units down the panel). They stand as far above ours: {clip, y as the game made it}
        private static const MENUS:Array = ["mcFoWDropDown", "mcCameraDropDown"];
        private static const FRAME_Y0:Number = 11;
        private var menus:Array = [];
        private var bg:Sprite = null;
        private var art:Sprite = null; // the carved frame (HudKit.nineArt)
        private var bgKey:String = "";

        public function HudMap() {
            super();
            mouseEnabled = false;
            mouseChildren = false;
            if (parent != null) {
                HudKit.cloak(parent);
            }
            HudKit.settings(function (c:Object):void {
                cfg = c;
                off = !HudKit.on(c, "map");
            });
            addEventListener(Event.ENTER_FRAME, onFrame);
        }

        // the panel left the stage for good (the match ended): stop and let go of everything (build 11: 2.8 GB after
        // the match)
        private function letGo():void {
            var bus:Object = HudKit.shared(stage);
            if (bus != null) {
                bus["hudMapActive"] = false;
            }
            removeEventListener(Event.ENTER_FRAME, onFrame);
            HudKit.gone(this);
            // the game may put the same panel back (another match): start again then, drawing everything anew
            addEventListener(Event.ADDED_TO_STAGE, onBack);
        }

        private function onBack(e:Event):void {
            removeEventListener(Event.ADDED_TO_STAGE, onBack);
            if (!hooked && parent != null) {
                HudKit.cloak(parent);
            }
            HudKit.showPanels();
            bgKey = "";
            addEventListener(Event.ENTER_FRAME, onFrame);
        }

        private function onFrame(e:Event):void {
            frames++;
            if (!hooked && !off && parent != null && !HudKit.standDown(parent, cfg)) {
                HudKit.cloak(parent);
            }
            if (stage != null) {
                if (HudKit.matchBeat(stage, "002", "001")) {
                    return; // build 24: the match is over (menu on the stage, or the other HUD movie stopped)
                }
            }
            if (frames % 15 == 0) {
                HudKit.pulse(parent);
            }
            if (cfg == null && frames < 15) {
                return;
            }
            if (off) {
                var busOff:Object = HudKit.shared(stage);
                if (busOff != null) busOff["hudMapActive"] = false;
                HudKit.uncloak(parent);
                removeEventListener(Event.ENTER_FRAME, onFrame);
                return;
            }
            if (stage == null) {
                if (HudKit.away(this)) {
                    letGo();
                }
                return;
            }
            if (hooked) {
                HudKit.here(this, letGo);
            }
            if (HudKit.standDown(parent, cfg)) {
                var busSp:Object = HudKit.shared(stage);
                if (busSp != null) busSp["hudMapActive"] = false;
                HudKit.uncloak(parent);
                return; // the game's own layout for spectators
            }
            if (!hooked) {
                if (parent == null || parent["mcMinimap"] == null) {
                    return;
                }
                try {
                    hook();
                    hooked = true;
                    tick();
                    HudKit.here(this, letGo);
                    HudKit.uncloak(parent);
                } catch (err:Error) {
                    HudKit.fail("map.hook", err);
                    HudKit.uncloak(parent);
                    removeEventListener(Event.ENTER_FRAME, onFrame);
                }
                return;
            }
            if (!HudKit.due(frames, stage, this)) {
                return;
            }
            try {
                tick();
            } catch (err2:Error) {
                HudKit.fail("map.tick", err2);
            }
        }

        private function hook():void {
            host = parent as MovieClip;
            var old:DisplayObject = host["mcBG"] as DisplayObject;
            if (old != null) {
                old.visible = false;
            }
            bg = new Sprite();
            HudKit.noHit(bg);
            bg.mouseEnabled = false;
            host.addChildAt(bg, 0);
            move = HudKit.str(cfg, "mapMove", "1") != "0";
            letThrough();
            var names:Array = BUTTONS.concat();
            if (HudKit.str(cfg, "recall", "bar") == "map") {
                names.splice(3, 0, RECALL);
            } else {
                recall = HudKit.group(host, [RECALL]);
                if (recall != null) {
                    follow(recall);
                }
            }
            for each (var n:String in names) {
                var g:Object = HudKit.group(host, [n]);
                if (g != null) {
                    // the bare icons read dim on the frame's band (in a 1.1.8 match); the mock's are as bright as the
                    // K/D/A icons. The game's own hover and pressed states still play inside.
                    g.holder.transform.colorTransform = new ColorTransform(BTN_LIFT, BTN_LIFT, BTN_LIFT, 1, BTN_ADD, BTN_ADD, BTN_ADD, 0);
                    // centred on the icon it really draws: its bounds took in hidden states and hit areas (build 9:
                    // the icons sat unevenly in the band)
                    g.ra = HudKit.seen(host[n] as DisplayObject, g.holder);
                    follow(g);
                    buttons.push(g);
                }
            }
            for each (var mn:String in MENUS) {
                var menu:DisplayObject = host[mn] as DisplayObject;
                if (menu != null) {
                    menus.push({clip: menu, y: menu.y});
                }
            }
            if (move) {
                smaller = sizeButton(-SIZE_STEP);
                larger = sizeButton(SIZE_STEP);
            }
            art = new Sprite();
            HudKit.noHit(art);
            art.mouseEnabled = false;
            bg.addChild(art);
        }

        // The game moves its buttons sideways when it draws the panel with the map in the other corner (Options, "Swap
        // Minimap corner"), also inside our holders: what fit() maps moves along
        private static function follow(g:Object):void {
            var x:Number = (g.anchor as DisplayObject).x;
            if (!isNaN(g.anchorX)) {
                g.ra.x += x - g.anchorX;
            }
            g.anchorX = x;
        }

        // The engine takes the map's clicks itself (Minimap.OnMouseDown does nothing): it holds the pointer's place on
        // the screen against the rectangle last told (PositionChanged, SizeChanged), so any size works. The press must
        // fall through the interface to get there, but the picture inside the map clip took it (build 19: 20 of 20).
        private function letThrough():void {
            var mm:DisplayObjectContainer = host["mcMinimap"] as DisplayObjectContainer;
            if (mm == null || (!mm.mouseEnabled && !mm.mouseChildren && mm.numChildren == through)) {
                return;
            }
            through = mm.numChildren;
            HudKit.noHit(mm);
            for (var i:int = 0; i < mm.numChildren; i++) {
                HudKit.noHit(mm.getChildAt(i));
            }
        }

        // build 22 (Decade: the map still looks pixely when larger): the game's map picture is an IconLoader whose
        // smoothing is off; turn it on (for later loads) and on the Bitmap already shown. Looked at every 2 s, cheap
        private var smoothAt:int = 0;
        private var smoothLogged:Boolean = false;

        private function smoothMap(mm:DisplayObjectContainer):void {
            if (mm == null || getTimer() < smoothAt) {
                return;
            }
            smoothAt = getTimer() + 2000;
            var n:int = smoothIn(mm, 0);
            if (!treeLogged) {
                treeLogged = true; // build 23: what the map clip holds, for the next try if this one finds nothing
                HudKit.log("HUDPROBE map tree " + treeOf(mm, 0));
            }
            if (n > 0 && !smoothLogged) {
                smoothLogged = true;
                HudKit.log("HUDPROBE map smoothing on (" + n + ")");
            }
        }

        // The engine's picture is stretched to the width the map clip has on the panel when the engine asks for it, its
        // scale included. Asked for after we had scaled the clip (a slow start), it was scaled twice: at 2560x1440 the
        // map stood 1.33 times too large, out of its frame. In the clip it is always MAP_PX units.
        private function fitPicture(mm:DisplayObject):void {
            var ld:DisplayObject = "loader" in mm ? mm["loader"] as DisplayObject : null;
            if (ld == null || ld.width < 1 || (Math.abs(ld.width - MAP_PX) < 0.5 && Math.abs(ld.height - MAP_PX) < 0.5)) {
                return;
            }
            HudKit.log("HUDPROBE map picture " + Math.round(ld.width) + " units, set to " + MAP_PX);
            ld.width = MAP_PX;
            ld.height = MAP_PX;
            ld.x = 0;
            ld.y = 0;
        }

        private var treeLogged:Boolean = false;

        private static function treeOf(c:DisplayObjectContainer, depth:int):String {
            var out:String = "";
            for (var i:int = 0; i < c.numChildren && i < 12; i++) {
                var d:DisplayObject = c.getChildAt(i);
                out += (out != "" ? ", " : "") + d.name + ":" + flash.utils.getQualifiedClassName(d);
                if (depth < 2 && d is DisplayObjectContainer && (d as DisplayObjectContainer).numChildren > 0) {
                    out += " [" + treeOf(d as DisplayObjectContainer, depth + 1) + "]";
                }
            }
            return out;
        }

        private static function smoothIn(c:DisplayObjectContainer, depth:int):int {
            var n:int = 0;
            for (var i:int = 0; i < c.numChildren; i++) {
                var d:DisplayObject = c.getChildAt(i);
                try {
                    if (d is flash.display.Bitmap) {
                        if (!(d as flash.display.Bitmap).smoothing) {
                            (d as flash.display.Bitmap).smoothing = true;
                            n++;
                        }
                        continue;
                    }
                    if (d is flash.display.Loader) {
                        var b:flash.display.Bitmap = (d as flash.display.Loader).content as flash.display.Bitmap;
                        if (b != null && !b.smoothing) {
                            b.smoothing = true;
                            n++;
                        }
                        continue;
                    }
                    if ("smoothing" in d && d["smoothing"] !== true) {
                        // build 22 log: nothing was smoothed. The game's IconLoader takes smoothing only when it
                        // loads, so the picture is loaded again once with it on
                        d["smoothing"] = true;
                        n++;
                        if ("url" in d) {
                            var u:String = String(d["url"]);
                            if (u != "" && u != "null") {
                                d["url"] = "";
                                d["url"] = u;
                                HudKit.log("HUDPROBE map picture reloaded smooth: " + u);
                            }
                        }
                    }
                } catch (e:Error) {
                    // another domain's content: leave it
                }
                if (depth < 3 && d is DisplayObjectContainer) {
                    n += smoothIn(d as DisplayObjectContainer, depth + 1);
                }
            }
            return n;
        }

        private static function sizeOf(bus:Object):int {
            var v:int = bus != null ? int(bus.mapSize) : 0;
            return v >= SIZE_MIN && v <= SIZE_MAX ? v : 100;
        }

        // build 22 (Decade twice: the - and + were hard to see on the map): a solid dark square with a light rim and a
        // large bright sign, the map buttons' size, always at full strength, on the frame's top band (off the map
        // picture, where a press would also move the camera). SZ units square, drawn once, scaled
        private static const SZ:Number = 18; // build 24 (picture: higher than the other icons, on the border): their size
        private var sizeTip:flash.text.TextField = null;

        // The Parasite's spawn timer on the map (Decade, 2026-12-25: "Para Spawn Timer isn't centered"). UIRuntime's
        // ParasiteTimerTip puts a 56 x 20 field at the map clip's x + 102, y + 120 with centred text: right for the
        // game's own 260 x 260 map at scale 1, but this client ignores a field's alignment (the text starts at the
        // field's left) and our map is scaled, so the time sat up and left of the pit. Its field is kept (it still
        // reads the time and shows or hides it) but faded out; ours copies its text and visibility and stands centred
        // on the map's middle, the pit, by its own width. No filter on the changing text: a dark copy 1 px under it.
        private var paraTip:flash.text.TextField = null;
        private var paraText:flash.text.TextField = null;
        private var paraShade:flash.text.TextField = null;
        private var paraSeen:Boolean = false;

        private function paraField(t:flash.text.TextField, rgb:uint):flash.text.TextField {
            t = new flash.text.TextField();
            t.selectable = false;
            t.mouseEnabled = false;
            t.multiline = false;
            t.wordWrap = false;
            t.defaultTextFormat = new flash.text.TextFormat("$Body", 12, rgb, true, false, false, null, null, "left");
            t.height = 22;
            t.width = 60;
            t.visible = false;
            HudKit.noHit(t);
            host.addChild(t);
            return t;
        }

        private function paraTimer(inner:Rectangle):void {
            try {
                if (paraTip == null || paraTip.parent != host) {
                    paraTip = null;
                    for (var i:int = 0; i < host.numChildren; i++) {
                        var t:flash.text.TextField = host.getChildAt(i) as flash.text.TextField;
                        if (t != null && t != sizeTip && t != paraText && t != paraShade &&
                            Math.round(t.width) == 56 && Math.round(t.height) == 20) {
                            paraTip = t;
                            break;
                        }
                    }
                    if (paraTip == null) {
                        if (paraText != null) {
                            paraText.visible = paraShade.visible = false;
                        }
                        return;
                    }
                    if (!paraSeen) {
                        paraSeen = true;
                        HudKit.log("HUDPROBE parasite timer field found at " + Math.round(paraTip.x) + "," + Math.round(paraTip.y));
                    }
                }
                if (paraTip.alpha != 0) {
                    paraTip.alpha = 0;
                }
                if (paraText == null || paraText.parent != host) {
                    paraShade = paraField(paraShade, 0x000000);
                    paraText = paraField(paraText, 0xFFFFFF);
                }
                var txt:String = paraTip.visible ? paraTip.text : "";
                if (txt == "" || inner.width < 20) {
                    paraText.visible = paraShade.visible = false;
                    return;
                }
                if (paraText.text != txt) {
                    paraText.text = txt;
                    paraShade.text = txt;
                }
                var tw:Number = paraText.textWidth > 1 ? paraText.textWidth : txt.length * 7;
                var c:Point = host.globalToLocal(new Point(inner.x + inner.width * 0.5, inner.y + inner.height * 0.5));
                var x:Number = Math.round(c.x - tw * 0.5 - 2);
                var y:Number = Math.round(c.y - 2 - 0.64 * 12); // capitals' middle 2 + 0.64 x size below the top
                paraText.x = x;
                paraText.y = y;
                paraShade.x = x + 1;
                paraShade.y = y + 1;
                paraText.alpha = paraShade.alpha = 0.9;
                paraShade.alpha = 0.7;
                paraText.visible = paraShade.visible = true;
                if (host.getChildIndex(paraText) < host.numChildren - 1) {
                    host.setChildIndex(paraShade, host.numChildren - 1);
                    host.setChildIndex(paraText, host.numChildren - 1);
                }
            } catch (eP:Error) {
                HudKit.fail("map.parasite", eP);
            }
        }

        private function sizeButton(step:int):Sprite {
            var b:Sprite = new Sprite();
            var g:flash.display.Graphics = b.graphics;
            g.beginFill(0xD8C48A); // rim
            g.drawRect(0, 0, SZ, SZ);
            g.beginFill(0x0B0D0E);
            g.drawRect(1.5, 1.5, SZ - 3, SZ - 3);
            g.beginFill(0xF4ECD2); // sign
            g.drawRect(5, SZ * 0.5 - 1.5, SZ - 10, 3);
            if (step > 0) {
                g.drawRect(SZ * 0.5 - 1.5, 5, 3, SZ - 10);
            }
            g.endFill();
            b.buttonMode = true;
            b.mouseChildren = false;
            b.addEventListener(MouseEvent.CLICK, function (e:MouseEvent):void {
                // build 23 (Decade: build 22 resized only after the pointer left, too slow): each press resizes at
                // once. While the pointer stays on the pair, the pair keeps its place on the screen and the engine
                // keeps the rectangle it had before (pairOver), so a press there never lands in it
                var bus:Object = HudKit.shared(stage);
                var now:int = sizeOf(bus);
                var next:int = Math.max(SIZE_MIN, Math.min(SIZE_MAX, now + step));
                if (bus != null && next != now) {
                    bus.mapSize = next;
                    sizeSaved = false;
                    HudKit.log("HUDPROBE map size " + next);
                }
                showSizeTip();
            }, false, 0, false);
            host.addChild(b);
            return b;
        }

        private function showSizeTip():void {
            if (sizeTip == null) {
                sizeTip = new flash.text.TextField();
                sizeTip.selectable = false;
                sizeTip.background = true;
                sizeTip.backgroundColor = 0x0B0D0E;
                sizeTip.border = false;
                var f:flash.text.TextFormat = new flash.text.TextFormat("$Body", 13, 0xF4ECD2, true);
                sizeTip.defaultTextFormat = f;
                HudKit.noHit(sizeTip);
                host.addChild(sizeTip);
            }
            var v:int = sizeOf(HudKit.shared(stage));
            sizeTip.text = "Map " + v + "%";
            sizeTip.width = sizeTip.textWidth + 8;
            sizeTip.height = sizeTip.textHeight + 4;
            sizeTip.visible = true;
        }

        // leaving the pair: the size is saved, the tip goes, the pair and the engine's rectangle follow the map again
        private var pairOver:Boolean = false;
        private var pairAt:Array = null;
        private var sizeSaved:Boolean = true;

        private function leavePair():void {
            if (sizeTip != null) {
                sizeTip.visible = false;
            }
            if (!sizeSaved) {
                sizeSaved = true;
                HudKit.call("hud.prefs.set", {map: sizeOf(HudKit.shared(stage))});
            }
        }

        // the map's rectangle on the screen: MAP_PX units of its own from its corner (the panel's RENDER_WIDTH)
        private static function mapRect(mm:DisplayObject):Rectangle {
            var a:Point = mm.localToGlobal(new Point(0, 0));
            var b:Point = mm.localToGlobal(new Point(MAP_PX, MAP_PX));
            return new Rectangle(a.x, a.y, b.x - a.x, b.y - a.y);
        }

        // the menus over our frame, as far above it as the game has them above its own, centred on it; the screen y of
        // the topmost
        private function placeMenus(outer:Rectangle):Number {
            var top:Number = outer.y;
            var a:Point = host.globalToLocal(new Point(outer.x, outer.y));
            var b:Point = host.globalToLocal(new Point(outer.right, outer.y));
            for each (var m:Object in menus) {
                var c:DisplayObject = m.clip;
                if (!c.visible) {
                    continue;
                }
                var x:Number = a.x + (b.x - a.x - c.width) * 0.5;
                var y:Number = a.y + m.y - FRAME_Y0;
                if (Math.abs(c.x - x) > 0.5) {
                    c.x = x;
                }
                if (Math.abs(c.y - y) > 0.5) {
                    c.y = y;
                }
                top = Math.min(top, host.localToGlobal(new Point(c.x, c.y)).y);
            }
            return top;
        }

        private function tick():void {
            var busMap:Object = HudKit.shared(stage);
            if (busMap != null) {
                busMap["hudMapActive"] = true;
            }
            for (var pi:int = 0; pi < buttons.length; pi++) {
                HudKit.probe("map.button" + pi, buttons[pi].holder.numChildren > 0 ? buttons[pi].holder.getChildAt(0) : null);
            }
            var W:Number = stage.stageWidth, H:Number = stage.stageHeight;
            // Scale the minimap frame, buttons, and map area with Graphics Options HUD Scale (and +/- multiplier)
            var uScale:Number = HudKit.userScale(cfg);
            var barS:Number = HudKit.scale(stage, cfg);
            var s:Number = barS;
            var band:Array = [BAND[0] * s, BAND[1] * s, BAND[2] * s, BAND[3] * s];
            var mm:DisplayObject = host["mcMinimap"] as DisplayObject;
            var inner:Rectangle = mapRect(mm);
            if (clickStage == null && stage != null) {
                clickStage = stage;
                stage.addEventListener(MouseEvent.MOUSE_DOWN, onMapDown, true, 0, true);
                stage.addEventListener(MouseEvent.MOUSE_DOWN, onMapDown, false, 0, true);
            }
            mapNow = inner;
            paraTimer(inner);
            letThrough();
            smoothMap(mm as DisplayObjectContainer);
            fitPicture(mm);
            if (inner.width < 20 || inner.height < 20) {
                return;
            }
            if (move) {
                // Follow Graphics Options HUD Scale (0.75..1.50) multiplied by the minimap's own - / + size (70%..150%)
                var want:Number = MAP_PX * HudKit.screenScale(stage) * uScale * sizeOf(busMap) / 100;
                // never over the bottom bar, never taller than 48% of the screen (the side portraits shrink above it)
                want = Math.min(want, W * 0.5 - HudKit.plate(stage, barS).width * 0.5 - band[0] - band[2] - 4,
                    H * 0.48 - band[1] - band[3]);
                want = Math.round(want);
                if (Math.abs(inner.width - want) > 1.5) {
                    var k:Number = want / inner.width;
                    mm.scaleX *= k;
                    mm.scaleY *= k;
                    inner = mapRect(mm);
                }
                var left:Boolean = host.localToGlobal(new Point(0, 0)).x < W * 0.4;
                var to:Point = new Point(left ? band[0] : W - band[2] - inner.width, H - band[3] - inner.height);
                if (Math.abs(inner.x - to.x) > 0.5 || Math.abs(inner.y - to.y) > 0.5) {
                    var p:Point = host.globalToLocal(to);
                    mm.x = p.x;
                    mm.y = p.y;
                    inner = mapRect(mm);
                }
                // whole pixels: the panel's scaling sprite moves it by fractions of a pixel now and then (at a HUD Scale
                // of 1.5, several times a second), which isn't worth telling the engine
                // build 21 (the game program, 0x473AE0 / 0x473B30): both calls read their arguments as doubles
                // whatever their type; an int arrives as about 0, so the engine had a 0 x 0 map (no map click ever
                // counted, and the map drawn tiny and blown up). Numbers only, whole-valued
                var rx:Number = Math.round(inner.x), ry:Number = Math.round(inner.y);
                var rw:Number = Math.round(inner.width), rh:Number = Math.round(inner.height);
                var tk:String = rx + "," + ry + "," + rw + "," + rh;
                // build 20 (Decade: clicks on the map stopped moving the camera): the game's own layout tells the
                // engine ITS place (Minimap.PositionChanged/SizeChanged) whenever it lays out again (HUD Scale,
                // Options, resolution), and we only answered when our place changed, so the engine could keep the
                // game's old rectangle. Told again every 2 s, whatever changed
                if (told != tk || getTimer() - toldAt >= 2000) {
                    told = tk;
                    toldAt = getTimer();
                    ExternalInterface.call("Minimap.PositionChanged", rx, ry);
                    ExternalInterface.call("Minimap.SizeChanged", rw, rh);
                }
            }
            var outer:Rectangle = new Rectangle(inner.x - band[0], inner.y - band[1], inner.width + band[0] + band[2],
                inner.height + band[1] + band[3]);
            // rounded sizes (build 11: the scaling sprite moves the map by fractions of a pixel, and every such move
            // rebuilt the frame's art); the place is pinned below every frame anyway
            var key:String = Math.round(outer.width) + "x" + Math.round(outer.height);
            if (key != bgKey) {
                bgKey = key;
                bg.graphics.clear();
                bg.scaleX = bg.scaleY = 1;
                // the flat frame, and the carved frame (the minimap atlas' frame with its button band) over it as soon
                // as its texture shows
                HudKit.flat(bg.graphics, outer.width, outer.height, band);
                HudKit.nineArt(art, HudKit.ATLAS_MINIMAP, HudKit.MM_FRAME, outer.width, outer.height, HudKit.FRAME_SLICE, band);
            }
            HudKit.pin(bg, new Point(outer.x, outer.y));
            HudKit.mapTop = outer.y; // HudTeam keeps the side portraits above it
            if (busMap != null) {
                // where a map in the left corner ends; HudShaper (the other movie) keeps the stats off it
                busMap["mapRight"] = outer.x < W * 0.4 ? outer.right : 0;
            }
            if (HudKit.spectating(parent)) {
                HudKit.mapTop = placeMenus(outer);
            }
            // the buttons, evenly spaced in the top band: only those shown (a spectator has no pings, camera lock or Recall)
            var shown:Array = [];
            for each (var bg0:Object in buttons) {
                if ((bg0.anchor as DisplayObject).visible) {
                    shown.push(bg0);
                }
            }
            var n:int = shown.length;
            var extra:int = smaller != null ? 2 : 0;
            var bw:Number = BTN_W * s, bh:Number = BTN_H * s;
            var pairW:Number = extra > 0 ? (2 * SZ + 4) * s + 6 * s : 0; // the - / + at the band's right end
            var spanL:Number = outer.x + band[0], spanW:Number = outer.width - band[0] - band[2] - pairW;
            bw = Math.min(bw, spanW / Math.max(1, n));
            var gap:Number = (spanW - n * bw) / (n + 1);
            for (var i:int = 0; i < n; i++) {
                var x:Number = spanL + gap + i * (bw + gap);
                // every icon in the same BTN_BOX square, centred on the art's button strip: its middle
                // is BTN_MID units under the frame's top (measured in a 1.1.8 match: y 1049.5 for a top at 1034)
                follow(shown[i]);
                HudKit.fit(shown[i], new Rectangle(x + (bw - BTN_BOX * s) * 0.5, outer.y + (BTN_MID - BTN_BOX * 0.5) * s,
                    BTN_BOX * s, BTN_BOX * s));
            }
            // build 22: - and + at the right end of the frame's top band, outside the map's told rectangle
            var over:Boolean = false;
            for (var j:int = 0; j < extra; j++) {
                var sb:Sprite = j == 0 ? smaller : larger;
                var lp:Point = sb.parent != null ? sb.parent.globalToLocal(new Point(0, 0)) : new Point(0, 0);
                var lq:Point = sb.parent != null ? sb.parent.globalToLocal(new Point(100, 0)) : new Point(100, 0);
                var lk:Number = (lq.x - lp.x) / 100;
                var want2:Number = s * (lk > 0 ? lk : 1);
                if (Math.abs(sb.scaleX - want2) > 0.001) {
                    sb.scaleX = sb.scaleY = want2;
                }
                var bx:Number = outer.right - band[2] - (2 - j) * (SZ + 4) * s;
                var by:Number = outer.y + (BTN_MID - SZ * 0.5) * s;
                // build 24 (Decade: they stayed at the old place and took long to follow): they move with the
                // frame on the same press
                HudKit.pin(sb, new Point(Math.round(bx), Math.round(by)));
                // pointer test by the button's own rectangle (no Loaders in it)
                if (stage.mouseX >= bx && stage.mouseX <= bx + SZ * s && stage.mouseY >= by && stage.mouseY <= by + SZ * s) {
                    over = true;
                }
                if (j == 1 && sizeTip != null && sizeTip.visible) {
                    HudKit.pin(sizeTip, new Point(Math.round(outer.right - band[2] - sizeTip.width), Math.round(by - sizeTip.height - 4 * s)));
                }
            }
            if (extra > 0) {
                if (!over && pairOver) {
                    leavePair();
                }
                pairOver = over;
            }
            if (recall != null) {
                var pl:Rectangle = HudKit.plate(stage, barS);
                follow(recall);
                HudKit.fit(recall, HudKit.at(pl, barS, RECALL_SPOT[0], RECALL_SPOT[1], RECALL_SPOT[2], RECALL_SPOT[3]));
            }
        }
    }
}

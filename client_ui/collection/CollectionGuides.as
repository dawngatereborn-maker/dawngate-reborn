// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 the OpenDawngateServer contributors.
//
// The Guides tab of the Collection's Shaper details: where players read, make and share item guides before a match. What
// it makes shows in the in-match shop's Guides tab (itemshop/ShopGuides.as) and on the HUD. This class finds the screen,
// adds the tab and opens the server channel; opendawngate/GuideBoard.as draws the tab and holds its state.
//
// Where it hooks: the Collection screen as CollectionItems finds it (GComponent.find("collectionui") while
// CollectionCard.COLLECTION_SCRIM is set). When its details view (CollectionView.mCurrentDetailsView) is a
// ShaperDetailView, the class adds a 5th tab to its tab bar (Overview / Abilities / Attributes / Lore).
// The navigator's data stays as it is: TabsView.reflowLayout would build the added button, but it hands its callback
// every tab it has, not only the new one, so the first tab would get the new tab's label and place (seen in the client,
// 2026-12-22). So the class adds one more layout box to tabsView.tabsContainerBox (the box shares its width between its
// elements, so the game's own tabs make room), puts a button of the game's own tab class in it and handles the click
// itself: the selected view is hidden, its button deselected, and the board lies over the screen, its right part on the
// tab's view box. The board's left part (the editor's filters and picker) covers the related collections and the
// Shaper's picture while a guide is edited. A click on any of the game's tabs takes the board away; the selected tab's
// own click too, which TabsView doesn't dispatch again.
//
// Data: UI/Scaleform/Collection/dgitems.json, the file CollectionItems reads; the Shaper's ability icons from the
// screen's native bridge; guides from the server over the UI channel, open while the
// Collection screen is up.
//
// Build: re/scripts/build_picker.py build collguides (character and depth 2054 in UIRuntime.gfx).
package {
    import flash.display.DisplayObject;
    import flash.display.DisplayObjectContainer;
    import flash.display.MovieClip;
    import flash.display.Sprite;
    import flash.display.Stage;
    import flash.events.Event;
    import flash.events.IOErrorEvent;
    import flash.events.KeyboardEvent;
    import flash.events.MouseEvent;
    import flash.external.ExternalInterface;
    import flash.geom.Point;
    import flash.net.URLLoader;
    import flash.net.URLRequest;
    import flash.utils.getDefinitionByName;
    import flash.utils.getQualifiedClassName;
    import opendawngate.Str;
    import opendawngate.GuideBoard;
    import opendawngate.ServerChannel;

    public class CollectionGuides extends MovieClip {
        private static const SCREEN_CLASS:String = "com.waystone.components.collectionUI::CollectionView";
        private static const CARD_CLASS:String = "com.waystone.ui.layout.common.controls.CollectionCard";
        private static const COMPONENT_CLASS:String = "com.gravity.framework.component.GComponent";
        private static const COMPONENT_ID:String = "collectionui";
        private static const DETAIL_CLASS_END:String = "::ShaperDetailView";
        private static const BOX_CLASS:String = "com.gravity.framework.ui.layout.Box";
        private static const TAB_LABEL:String = "Guides";
        private static const DATA_FILE:String = "Collection/dgitems.json";
        private static const SEARCH_EVERY:int = 15;
        private static const ABILITIES:Array = ["P", "Q", "W", "E", "R"]; // GetShaperAbilitiesData's order
        // PlayerClass short names (the server's and the build codes' Shaper) and the names players know
        private static const SHAPERS:Array = [["Amarynth", "TidalQueen"], ["Ashabel", "Dancer"], ["Basko", "Enforcer"],
            ["Cerulean", "Warden"], ["Desecrator", "Desecrator"], ["Dibs", "Dreamer"], ["Faris", "Golem"],
            ["Fenmore", "Alpha"], ["Flin", "HuTank"], ["Freia", "Survivor"], ["Kahgen", "Raider"], ["Kel", "Shepherd"],
            ["Kensu", "Savage"], ["Kindra", "ShadowAssassin"], ["King of Masks", "KingOfMasks"], ["Lillin", "Planeswalker"],
            ["Marah", "Druid"], ["Mikella", "MerchantPrincess"], ["Mina", "Doll"], ["Moya", "Otter"], ["Nissa", "HighHuntress"],
            ["Petrus", "Artificer"], ["Raina", "Guardian"], ["Renzo", "Sculptor"], ["Rezen", "Weaver"], ["Ronan", "Outlaw"], ["Sakari", "SnowQueen"],
            ["Salous", "Penitent"], ["Tess", "SkyCaptain"], ["Varion", "Gunman"], ["Vex", "Creature"], ["Viridian", "DeepOne"],
            ["Viyana", "BloodMage"], ["Voluc", "WarlockKnight"], ["Zalgus", "LoreMaster"], ["Zeri", "Artist"]];

        private static var self:CollectionGuides = null; // our clip is on no stage: keep it alive

        private var tick:int = 0;
        private var screen:Object = null;
        private var box:DisplayObjectContainer = null;
        private var channel:ServerChannel = new ServerChannel();
        private var channelUp:Boolean = false;
        private var board:GuideBoard = null;
        private var layer:Sprite = new Sprite(); // the board's two parts, in the mock-up's units
        private var keys:Stage = null;
        private var detail:Object = null;  // the ShaperDetailView we added the tab to (or looked at)
        private var tabsView:Object = null;
        private var tabBox:Object = null;  // our layout box in the tab bar, null without a tab
        private var tabBtn:Object = null;  // our button in it (the game's tab class)
        private var tabFailed:Boolean = false; // this details view stays without the tab
        private var tabOn:Boolean = false;
        private var missed:Object = null;      // the game's button clicked while Guides is on
        private var missedAt:int = 0;
        private var asleep:Boolean = false; // the layer takes no clicks: the pointer is beside the board
        private var shaper:int = -1;
        private var tidied:Boolean = false; // the Attributes tab's recommended items are off
        private var lookBridge:Object = null; // the game's bridge whose list of looks we complete
        private var lookView:Object = null;   // the details view the three below belong to
        private var lookCard:Object = null;   // the card it opened with, a Shaper's or a skin's
        private var look:uint = 0;            // the look chosen in it: the card it opened with, then the player's picks

        public function CollectionGuides() {
            self = this;
            board = new GuideBoard(channel.call);
            board.onMode = function (on:Boolean):void { showRender(!on); };
            layer.addChild(board.left);
            layer.addChild(board.right);
            addEventListener(Event.ENTER_FRAME, onFrame, false, 0, false);
            channel.on("hello", function (d:Object):void { board.ask(); });
            for each (var ev:String in ["list", "guide", "draft", "saved", "votes", "pinned", "code", "error"]) {
                channel.on("guides." + ev, teller("guides." + ev));
            }
            var ld:URLLoader = new URLLoader();
            ld.addEventListener(Event.COMPLETE, function (e:Event):void {
                try {
                    board.parse(String(ld.data));
                } catch (err:Error) {
                    say("CollectionGuides items: " + err.message);
                }
            });
            ld.addEventListener(IOErrorEvent.IO_ERROR, function (e:Event):void {});
            try {
                ld.load(new URLRequest(DATA_FILE));
            } catch (err:Error) {
            }
        }

        private function teller(ev:String):Function {
            return function (d:Object):void {
                try {
                    board.on(ev, d);
                } catch (err:Error) {
                    say("CollectionGuides " + ev + ": " + err.message);
                }
            };
        }

        // ---- the screen ----

        private function onFrame(e:Event):void {
            if (tabOn) {
                board.frame();
                var out:Boolean = !board.covers(layer.mouseX, layer.mouseY);
                if (out != asleep) { // off the board every click is the game's
                    asleep = out;
                    layer.mouseChildren = !out;
                    GuideBoard.noHit(layer, out);
                }
            }
            if (missed != null && tick >= missedAt) {
                giveClick();
            }
            if (++tick % SEARCH_EVERY != 0) {
                return;
            }
            try {
                var v:Object = scrimSet() ? collectionView() : null;
                if (v != screen) {
                    gone();
                    screen = v;
                    if (screen != null) {
                        box = screen.displayContainer as DisplayObjectContainer;
                        ownLook(screen.nativeBridge);
                        var me:String = localName();
                        if (me != "" && !channelUp) {
                            channelUp = true;
                            channel.open(me);
                        }
                    }
                }
                watchDetail();
            } catch (err:Error) {
                say("CollectionGuides: " + err.message);
            }
        }

        private function gone():void {
            dropTab();
            box = null;
            if (channelUp) {
                channelUp = false;
                channel.close();
            }
        }

        private function collectionView():Object {
            try {
                var gc:Object = getDefinitionByName(COMPONENT_CLASS);
                var comp:Object = gc.find(COMPONENT_ID);
                var v:Object = comp == null ? null : comp.view;
                return v != null && getQualifiedClassName(v) == SCREEN_CLASS ? v : null;
            } catch (err:Error) {
            }
            return null;
        }

        private function scrimSet():Boolean {
            try {
                return getDefinitionByName(CARD_CLASS).COLLECTION_SCRIM != null;
            } catch (err:Error) {
            }
            return false;
        }

        // ---- the tab ----

        private function watchDetail():void {
            var d:Object = null;
            try {
                d = screen != null ? screen.mCurrentDetailsView : null;
            } catch (err:Error) {
            }
            if (d != detail) {
                dropTab();
                detail = d;
            }
            if (d == null) {
                lookView = null; // closed: the next one opens on its own card
            }
            if (detail == null || tabFailed) {
                return;
            }
            if (tabBox != null) {
                sizeTab();
                showViews();
                if (tabOn) {
                    keepTab();
                }
                hideItems();
                return;
            }
            var cls:String = getQualifiedClassName(detail);
            if (cls.length < DETAIL_CLASS_END.length || cls.substr(cls.length - DETAIL_CLASS_END.length) != DETAIL_CLASS_END) {
                return;
            }
            try {
                addTab();
            } catch (err:Error) {
                say("CollectionGuides tab: " + err.message);
                dropTab();
                detail = d;
                tabFailed = true; // no new try for this view
            }
        }

        // one more box in the tab bar, once the game's own tabs are there
        private function addTab():void {
            var nav:Object = detail.tabNavigatorView;
            var tv:Object = nav != null ? nav.tabsView : null;
            var bar:Object = tv != null ? tv.tabsContainerBox : null;
            if (bar == null || nav.dataProvider == null || nav.selectedItem == null || nav.viewBox == null) {
                return; // not bound yet: the next search tick tries again
            }
            var have:Array = bar.layoutElements;
            if (have == null || have.length < 1 || have.length != nav.dataProvider.length) {
                return;
            }
            var first:Object = null;
            for each (var b:Object in have) {
                var t:Object = tabIn(b as DisplayObjectContainer, 0);
                if (t == null) {
                    return; // its button isn't made yet
                }
                first = first == null ? t : first;
            }
            var BoxClass:Class = getDefinitionByName(BOX_CLASS) as Class;
            var nb:Object = new BoxClass();
            nb.drawingAreaDescriptor = {"x": 0, "y": 0, "width": "100%", "height": "100%"}; // as SFTabsView's own
            nb.name = TAB_LABEL;
            bar.addLayoutElement(nb);
            tabBox = nb;
            tabsView = tv;
            tabBtn = makeTab(first);
            nb.addChild(tabBtn as DisplayObject);
            tabBtn.addClick(onGuidesTab);
            tabBtn.label = TAB_LABEL;
            tabBtn.focusable = false;
            tabBtn.selected = false;
            tabBtn.validateNow();
            for each (var h:Object in have) {
                if (h !== nb) {
                    tabIn(h as DisplayObjectContainer, 0).addClick(onNativeTab);
                }
            }
            bar.invalidate();
            sizeTab();
        }

        // the game's tab button in one of the bar's boxes
        private static function tabIn(c:DisplayObjectContainer, depth:int):Object {
            for (var i:int = 0; c != null && i < c.numChildren; i++) {
                var o:Object = c.getChildAt(i);
                if (o is MovieClip && "addClick" in o && "label" in o) {
                    return o;
                }
                var r:Object = depth < 4 ? tabIn(o as DisplayObjectContainer, depth + 1) : null;
                if (r != null) {
                    return r;
                }
            }
            return null;
        }

        // a button of the same library symbol as the game's own tabs
        private function makeTab(like:Object):Object {
            var T:Class = like.constructor as Class;
            var b:Object = new T();
            if (!("addClick" in b) || b.numChildren == 0) {
                throw new Error("the tab class made an empty clip");
            }
            return b;
        }

        // the selected tab's button in the bar
        private function nativeTab():Object {
            try {
                var nav:Object = detail.tabNavigatorView;
                return tabIn(tabsView.tabsContainerBox.layoutElements[nav.dataProvider.selectedIndex] as DisplayObjectContainer, 0);
            } catch (err:Error) {
            }
            return null;
        }

        // our button as large as the game's own (a selected one is a little higher), wherever the bar put its box
        private function sizeTab():void {
            try {
                var els:Array = tabsView.tabsContainerBox.layoutElements;
                var like:Object = null;
                for each (var b:Object in els) {
                    like = b === tabBox || like != null ? like : tabIn(b as DisplayObjectContainer, 0);
                }
                var h:Number = tabHeight(tabOn);
                if (like == null || !(like.width > 10) || !(h > 5)) {
                    return;
                }
                var now:Object = tabOn ? nativeTab() : null;
                if (now != null && Math.abs(now.height - tabHeight(false)) > 0.5) {
                    now.setSize(now.width, tabHeight(false));
                }
                if (Math.abs(tabBtn.width - like.width) > 0.5 || Math.abs(tabBtn.height - h) > 0.5) {
                    tabBtn.setSize(like.width, h);
                }
                tabBtn.x = like.x; // every box is laid out alike
                tabBtn.y = like.y;
            } catch (err:Error) {
            }
        }

        // A Shaper's card opens on the Shaper's own look (Decade, 2026-12-22). The game's list of looks holds the skins
        // alone and starts on one of them. The Shaper itself goes in front of them, chosen: the tab then draws it as it
        // draws every skin, and the game shows its model, name and state by its id. A skin's own card opens on that
        // skin: where the game's list lacks it, the game would show the Shaper's look, so the skin is added at the end.
        // The tab asks for this list again after every pick, so the answer must name the look picked last: with the
        // Shaper's own look named each time, every skin went back to it at once (reported 2026-12-25). The game's own
        // skinIdx can't be used alone, it is 0 for the Shaper's look when the list lacks it, and for the first skin too.
        private function ownLook(bridge:Object):void {
            try {
                var game:Function = bridge.GetShaperOverviewData;
                var pick:Function = bridge.OnShaperDetailsSkinSelected;
                if (game == null || pick == null || bridge === lookBridge) {
                    return;
                }
                lookBridge = bridge;
                bridge.OnShaperDetailsSkinSelected = function (id:uint, force:Boolean = false):Object {
                    look = id;
                    return pick.call(bridge, id, force); // the game checks the types: uint, Boolean
                };
                bridge.GetShaperOverviewData = function ():Object {
                    var d:Object = game.call(bridge);
                    try {
                        addOwnLook(d);
                    } catch (err:Error) {
                        say("CollectionGuides look: " + err.message);
                    }
                    return d;
                };
            } catch (err:Error) {
                say("CollectionGuides look: " + err.message);
            }
        }

        private function addOwnLook(d:Object):void {
            var view:Object = screen.mCurrentDetailsView;
            var card:Object = view.viewData;
            var list:Array = d != null ? d.skinList as Array : null;
            if (list == null || card == null) {
                return;
            }
            if (view !== lookView) {
                lookView = view;
                lookCard = null;
                look = uint(card.id);
            }
            if (lookCard == null || lookCard.id == uint(card.id)) { // the game can put another look's card in the view later
                lookCard = {id: uint(card.id), index: uint(0), icon: String(card.image), label: String(card.title),
                    isLocked: Boolean(card.isLocked), isSale: Boolean(card.isSale)};
            }
            var s:Object;
            var has:Boolean = false;
            for each (s in list) {
                has = has || uint(s.id) == lookCard.id;
            }
            if (!has) {
                list = isShaper(lookCard.label) ? [lookCard].concat(list) : list.concat(lookCard);
                for (var i:int = 0; i < list.length; i++) {
                    list[i].index = uint(i);
                }
                d.skinList = list;
                d.skinIdx = uint(0);
            }
            for each (s in list) {
                if (uint(s.id) == look) {
                    d.skinIdx = uint(s.index);
                    return;
                }
            }
        }

        private static function isShaper(title:String):Boolean {
            for each (var p:Array in SHAPERS) {
                if (String(p[0]).toLowerCase() == title.toLowerCase()) {
                    return true;
                }
            }
            return false;
        }

        // The Attributes tab's recommended items are Waystone's builds of 2014, long out of date (Decade, 2026-12-25): off
        // the tab with their headings. What to buy is in the Guides tab.
        private function hideItems():void {
            if (tidied) {
                return;
            }
            try {
                var dp:Object = detail.tabNavigatorView.dataProvider;
                for (var i:int = 0; i < dp.length; i++) {
                    var v:Object = dp.itemAt(i).view;
                    if (!("cat0Box" in v)) {
                        continue;
                    }
                    var k:int = 0; // the icons are numbered through all four kinds
                    var rec:Boolean;
                    for (var c:int = 0; c < 4; c++) {
                        var name:Object = v["category" + c + "Proxy"];
                        rec = false;
                        for each (var row:Object in v["cat" + c + "Box"].layoutElements) {
                            if (String(row.name).indexOf("recItemsHBox") == 0) {
                                k = hideRow(row, v, k);
                                rec = tidied = true;
                            }
                        }
                        if (rec && name != null) {
                            name.label = " ";
                        }
                    }
                }
            } catch (err:Error) {
                tidied = true;
                say("CollectionGuides items: " + err.message);
            }
        }

        private static function hideRow(row:Object, v:Object, k:int):int {
            var n:int = 0;
            for each (var b:Object in row.layoutElements) {
                if (String(b.name).indexOf("itemBox") == 0) {
                    n++;
                    b.visible = false;
                    v["itemIcon" + (k + n - 1)].visible = false;
                }
            }
            return k + n;
        }

        // tells the board which Shaper the details show
        private function pickShaper():void {
            var data:Object = detail.viewData;
            var t:String = data != null && data.title is String ? String(data.title).toLowerCase() : "";
            for (var i:int = 0; i < SHAPERS.length; i++) {
                if (String(SHAPERS[i][0]).toLowerCase() == t) {
                    if (i != shaper) {
                        shaper = i;
                        board.setShaper(SHAPERS[i][0], SHAPERS[i][1], abilityIcons());
                    }
                    return;
                }
            }
        }

        private function abilityIcons():Object {
            var out:Object = {};
            try {
                var a:Object = screen.nativeBridge.GetShaperAbilitiesData();
                for (var i:int = 0; a != null && i < a.length && i < ABILITIES.length; i++) {
                    out[ABILITIES[i]] = texture(a[i].icon);
                }
            } catch (err:Error) {
                say("CollectionGuides abilities: " + err.message);
            }
            return out;
        }

        private static function texture(v:Object):String {
            return v is String ? (String(v).substr(0, 6).toLowerCase() == "img://" ? String(v).substr(6) : String(v)) : "";
        }

        private function onGuidesTab(e:Event):void {
            if (tabBox == null || tabOn) {
                return;
            }
            tabOn = true;
            markTab(nativeTab(), false);
            markTab(tabBtn, true);
            showViews();
            keepTab();
            sizeTab();
        }

        // Runs after the game's own handler: another tab was selected by it; the selected one's click only comes to us.
        private function onNativeTab(e:Event):void {
            if (!tabOn) {
                return;
            }
            leave();
            markTab(tabBtn, false);
            showViews();
            markTab(nativeTab(), true);
            sizeTab();
        }

        // the board leaves the screen; a guide in the editor is still there when the tab is opened again
        private function leave():void {
            tabOn = false;
            showRender(true);
            board.rest();
            if (keys != null) {
                keys.removeEventListener(KeyboardEvent.KEY_DOWN, onKey);
                keys.removeEventListener(MouseEvent.MOUSE_UP, onStageUp);
                keys = null;
            }
            if (layer.parent != null) {
                layer.parent.removeChild(layer);
            }
        }

        // the Shaper's model beside the tabs: the editor lies over it, and its head and particles reach higher
        private function showRender(on:Boolean):void {
            try {
                if (detail != null && detail.itemRender != null && detail.itemRender.visible != on) {
                    detail.itemRender.visible = on;
                }
            } catch (err:Error) {
            }
        }

        // A click on one of the game's tabs or on the X while Guides is on. The client has been seen to pass them nothing
        // then, so if the tab is still on a few frames later the button gets its click from here.
        private function onStageUp(e:MouseEvent):void {
            try {
                var all:Array = [detail.closeButton];
                for each (var b:Object in tabsView.tabsContainerBox.layoutElements) {
                    if (b !== tabBox) {
                        all.push(tabIn(b as DisplayObjectContainer, 0));
                    }
                }
                for each (var t:Object in all) {
                    if (t != null && t.mouseX >= 0 && t.mouseY >= 0 && t.mouseX * t.scaleX < t.width && t.mouseY * t.scaleY < t.height) {
                        missed = t;
                        missedAt = tick + 6;
                    }
                }
            } catch (err:Error) {
            }
        }

        private function giveClick():void {
            var t:Object = missed;
            missed = null;
            if (!tabOn || t == null) {
                return;
            }
            try {
                var Click:Class = getDefinitionByName("scaleform.clik.events.ButtonEvent") as Class;
                t.dispatchEvent(new Click("buttonClick") as Event);
            } catch (err:Error) {
                say("CollectionGuides click: " + err.message);
            }
        }

        private function onKey(e:KeyboardEvent):void {
            if (board.key(e)) {
                e.stopPropagation();
            }
        }

        // a tab's height as SFTabsView has it: the bar's own, a selected one is a little higher. Never from the button's
        // present height, which follows setSize only when the game draws it again.
        private function tabHeight(on:Boolean):Number {
            return tabsView.tabsContainerBox.contentRenderingArea.height + (on ? Number(tabsView.selectedSizeDifference) : 0);
        }

        // a tab's look, as SFTabsView.updateSelectionDisplay makes it
        private function markTab(b:Object, on:Boolean):void {
            if (b == null || !("selected" in b) || b.selected == on) {
                return;
            }
            b.setSize(b.width, tabHeight(on));
            b.selected = on;
        }

        // Shows the selected tab's view alone, none while Guides is on. The game only notes a view as hidden and drops the
        // note when the view isn't laid out yet: its items then stay on the screen over the next tab. So what is on the
        // screen is set here, and the views' own visible, which the game keeps, is left alone.
        private function showViews():void {
            try {
                var dp:Object = detail.tabNavigatorView.dataProvider;
                for (var i:int = 0; i < dp.length; i++) {
                    var v:Object = dp.itemAt(i).view;
                    var on:Boolean = !tabOn && dp.itemAt(i) === dp.selectedItem;
                    if (v.displayContainer != null && v.displayContainer.visible != on) {
                        v.displayContainer.visible = on;
                    }
                    if (v.viewLayout != null && v.viewLayout.layoutRoot != null && v.viewLayout.layoutRoot.visible != on) {
                        v.viewLayout.layoutRoot.visible = on;
                    }
                }
            } catch (err:Error) {
                say("CollectionGuides tab: " + err.message);
            }
        }

        // the board in the place of the game's views while Guides is on
        private function keepTab():void {
            try {
                var nav:Object = detail.tabNavigatorView;
                markTab(nativeTab(), false); // the bar selects it again when it is laid out anew
                pickShaper();
                var at:DisplayObject = nav.viewBox as DisplayObject;
                var r:Object = nav.viewBox.contentRenderingArea;
                if (!(r.width > 200) || !(r.height > 150)) {
                    return; // not laid out yet
                }
                var a:Point = box.globalToLocal(at.localToGlobal(new Point(r.x, r.y)));
                var z:Point = box.globalToLocal(at.localToGlobal(new Point(r.x + r.width, r.y + r.height)));
                var s:Number = Math.min((z.x - a.x) / GuideBoard.PANEL_W, (z.y - a.y) / GuideBoard.PANEL_H);
                layer.scaleX = layer.scaleY = s;
                layer.x = a.x - GuideBoard.PANEL_X * s;
                layer.y = a.y - GuideBoard.PANEL_Y * s;
                if (layer.parent != box) {
                    box.addChild(layer);
                    keys = layer.stage;
                    keys.addEventListener(KeyboardEvent.KEY_DOWN, onKey);
                    keys.addEventListener(MouseEvent.MOUSE_UP, onStageUp, false, 0, true);
                    board.draw();
                }
                showRender(!board.editing);
            } catch (err:Error) {
                say("CollectionGuides tab: " + err.message);
                leave();
            }
        }

        private function dropTab():void {
            var was:Boolean = tabOn;
            leave();
            try {
                if (tabBox != null) {
                    if (was) {
                        showViews();
                    }
                    var bar:Object = tabsView.tabsContainerBox;
                    for each (var h:Object in bar.layoutElements) {
                        var t:Object = h === tabBox ? null : tabIn(h as DisplayObjectContainer, 0);
                        if (t != null) {
                            t.removeClick(onNativeTab);
                        }
                    }
                    bar.removeLayoutElement(tabBox);
                }
            } catch (err:Error) { // the game took the view apart first
            }
            tabsView = null;
            tabBox = null;
            tabBtn = null;
            tabFailed = false;
            tidied = false;
            detail = null;
        }

        private function localName():String {
            try {
                var u:Object = ExternalInterface.call("MaxisChat.GetLocalUser");
                if (u != null && u.m_persona is String && persona(String(u.m_persona))) {
                    return String(u.m_persona);
                }
            } catch (err:Error) {
            }
            return "";
        }

        private static function persona(s:String):Boolean {
            if (s.length < 1 || s.length > 64) {
                return false;
            }
            for (var i:int = 0; i < s.length; i++) {
                var c:Number = s.charCodeAt(i);
                if (!(c >= 48 && c <= 57 || c >= 65 && c <= 90 || c >= 97 && c <= 122 || c == 95 || c == 45)) {
                    return false;
                }
            }
            return true;
        }

        private static function say(s:String):void {
            try {
                ExternalInterface.call("Assert", s.substr(0, 160));
            } catch (err:Error) {
            }
        }
    }
}

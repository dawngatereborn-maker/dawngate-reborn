// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 the OpenDawngateServer contributors.
//
// The item shop's frame as the shop rework's design draws it, and its Guides tab (shop rework, phase 3), in the
// shop's own movie beside ShopRefund, ShopInfoPing and ShopBrowse.
//
// The frame (every tab; frame.png coordinates = the movie's):
//  - the header: "Shop", under it the tabs Guides | Items | Consumables (y 81-120; Guides first, and the tab the shop
//    opens on) and ShopInfoPing's search box in the design's field (narrower on Items' All page, beside Grid and
//    Classic, which ShopBrowse draws), the game's close button;
//  - the game's own Recommended row and its build dropdown, its Items / Consumables tab buttons, its item lists and
//    Filters column, its purchase strip and warning line are hidden (ShopBrowse draws Items and Consumables);
//  - the inventory (the game's own six item and two consumable slots, moved into the design's row with its "Items"
//    and "Use" labels) and the bottom bar: the selected item (or, on Guides, the guide's next buy), its price and
//    what is missing, and Purchase / Sell / Buy next, which make the game's own calls (OnBuySellClicked);
//  - the vim box: one flame (the shop atlas's own; the game's flame shape beside the number is hidden) left of the
//    number, in the old HUD's box (#1D160C to #0C0905, 1 px gold rim #D4A94A, number #F4E9CF);
//  - Undo, under the bar's button, and its line ("Sold Pain for 1400 vim"): the newest purchase or sale of this visit,
//    one a press (G15). The match host keeps the steps and decides; hud.undo says what is newest, shop.undo {seq} asks
//    for it. A match without it (an older host, the setting off) or no connection: no button.
// The Guides tab:
//  - left, the guides for the Shaper played: the pinned one first, then the player's own, favourites and the top
//    public ones (the server's guides.match), and the game's own Recommended build as the "Original" guide (read from
//    the hidden Recommended row, so it shows without a server); a row: badges, votes, title, author and role;
//  - the centre: the guide's Buy next / Then / Then cards (the first three items of the guide after its starting
//    section that the player doesn't hold and hasn't built past, with the game's price and stats), then every
//    section (up to 12) as the shop's own icons, repeats as xN, the author's notes on hover, no prices;
//  - right, "This guide": the level 1-18 skill order, spells, rate (votes drawn as shapes: the client's font has no
//    arrow glyphs), Pin / Pinned, Copy code (guides.code; the code also goes into the import box), Import a build code.
// A click on an item does what the shop's lists do (ShopBrowse's select: OnItemClicked and ShowSelectedItem); a
// double click buys.
//
// The server (Amom's answers): the UI channel (opendawngate.ServerChannel) is opened only when there is something
// to say. The guides are fetched once, at the first shop open of the match (guides.match), and kept; a vote, pin,
// import or code request opens the channel again and closes it LINGER_MS after the last answer. With the Undo button it
// stays open while the shop is. guides.match names the
// Shaper the client can tell, without the match host: the Recommended build's RecommendedItemBuild_<PlayerClass>
// (shaperHint), else the Shaper the chat names for the local player (MaxisChat.GetShaperNameForPlayerId, a display
// name mapped to its PlayerClass); the server's own (the match host's report) wins when it has one.
// Everything the server sends is text for TextField.text, cut to the server's own limits; nothing of it reaches a
// native call except item ids, which are looked up in the shop's own rows first.
//
// ShopBrowse and this class share state through a MovieClip named __dgShopBus on the shop (see ShopBrowse).
//
// Build: re/scripts/build_picker.py build shopguides (character and depth 2051 in ItemShopUI.gfx).
package {
    import flash.display.Bitmap;
    import flash.display.BitmapData;
    import flash.display.DisplayObject;
    import flash.display.DisplayObjectContainer;
    import flash.display.GradientType;
    import flash.display.Graphics;
    import flash.display.InteractiveObject;
    import flash.display.Loader;
    import flash.display.MovieClip;
    import flash.display.Shape;
    import flash.display.Sprite;
    import flash.events.Event;
    import flash.events.FocusEvent;
    import flash.events.IOErrorEvent;
    import flash.events.KeyboardEvent;
    import flash.events.MouseEvent;
    import flash.external.ExternalInterface;
    import flash.filters.GlowFilter;
    import flash.geom.Matrix;
    import flash.geom.Point;
    import flash.geom.Rectangle;
    import flash.net.URLRequest;
    import flash.system.System;
    import flash.text.TextField;
    import flash.text.TextFieldType;
    import flash.text.TextFormat;
    import flash.utils.Dictionary;
    import flash.utils.getDefinitionByName;
    import flash.utils.getQualifiedClassName;
    import flash.utils.getTimer;
    import flash.utils.getTimer;
    import opendawngate.ShopKit;
    import opendawngate.Str;
    import opendawngate.ServerChannel;

    public class ShopGuides extends MovieClip {
        private static const LINGER_MS:int = 3000;   // the channel stays this long after the last answer
        private static const PRESS_MS:int = 500;     // after a press Undo rests, and after a refund Sell: no double click
        private static const GIVE_UP_MS:int = 20000;  // a fetch without an answer: closed, tried again later
        private static const MAX_GUIDES:int = 12;
        private static const MAX_SECTIONS:int = 12;
        private static const MAX_TILES:int = 12;
        private static const TAB_ITEMS:uint = 1, TAB_CONS:uint = 2; // ItemShopUI.kTabItems, kTabConsumables
        private static const BUS:String = "__dgShopBus";
        private static const SEARCH_BOX:String = "__dgShopSearch";
        // the used part of the shop's atlas (ItemShopUI_I12.dds from 344,768), cut out by add_live_classes.py
        private static const ATLAS:String = "UI/Scaleform/HUD/dg/ShopCut.dds";
        private static const A_TAB:Rectangle = new Rectangle(67, 57, 138, 34);
        private static const A_TAB_ON:Rectangle = new Rectangle(206, 57, 136, 41);
        private static const A_FIELD:Rectangle = new Rectangle(482, 57, 148, 31);
        private static const A_TEAL:Rectangle = new Rectangle(69, 96, 146, 32);
        private static const A_DARK:Rectangle = new Rectangle(368, 96, 149, 32);
        private static const A_FRAME:Rectangle = new Rectangle(67, 1, 56, 56);
        private static const A_VIM:Rectangle = new Rectangle(4, 208, 14, 22);
        private static const A_FLAME:Rectangle = new Rectangle(7, 212, 9, 16); // the same without its glow
        private static const ROLE_ICON:Object = {hunter: "Role_Jungler", predator: "Role_Roamer", gladiator: "Role_Carry",
            tactician: "Role_Support"}; // UI/Icons/RolesIcons/textures
        // the display name the chat gives a Shaper -> its PlayerClass (AssetData PlayerClass nameLocaleKey)
        private static const SHAPERS:Object = {amarynth: "TidalQueen", ashabel: "Dancer", basko: "Enforcer",
            cerulean: "Warden", desecrator: "Desecrator", dibs: "Dreamer", faris: "Golem", fenmore: "Alpha",
            flin: "HuTank", freia: "Survivor", kahgen: "Raider", kensu: "Savage", kindra: "ShadowAssassin",
            kingofmasks: "KingOfMasks", marah: "Druid", mina: "Doll", moya: "Otter", petrus: "Artificer",
            renzo: "Sculptor", rezen: "Weaver", sakari: "SnowQueen", salous: "Penitent", tess: "SkyCaptain",
            varion: "Gunman", vex: "Creature", viridian: "DeepOne", viyana: "BloodMage", voluc: "WarlockKnight",
            zalgus: "LoreMaster", kel: "Shepherd", lillin: "Planeswalker", mikella: "MerchantPrincess",
            nissa: "HighHuntress", raina: "Guardian", ronan: "Outlaw", zeri: "Artist"};
        // the role the 2014 build shows (the game's data names none; as the Collection's Guides tab, GuideBoard)
        private static const MAIN_ROLE:Object = {
            Dancer: "Hunter", Enforcer: "Hunter", Golem: "Hunter", HuTank: "Hunter", Survivor: "Hunter", Raider: "Hunter",
            ShadowAssassin: "Hunter", Otter: "Hunter", Artificer: "Hunter", Penitent: "Hunter", WarlockKnight: "Hunter",
            DeepOne: "Hunter", TidalQueen: "Tactician", Warden: "Tactician", Dreamer: "Tactician", Druid: "Tactician",
            Doll: "Tactician", Sculptor: "Tactician", SkyCaptain: "Tactician", BloodMage: "Tactician", Artist: "Tactician",
            KingOfMasks: "Tactician", Guardian: "Tactician", Shepherd: "Tactician"};
        private static const CLASSES:Array = ["Alpha", "Artificer", "BloodMage", "Creature", "Dancer", "DeepOne",
            "Desecrator", "Doll", "Dreamer", "Druid", "Enforcer", "Golem", "Gunman", "HuTank", "KingOfMasks", "LoreMaster",
            "Otter", "Penitent", "Raider", "Savage", "Sculptor", "ShadowAssassin", "SkyCaptain", "SnowQueen", "Survivor",
            "TidalQueen", "Warden", "WarlockKnight", "Shepherd", "Planeswalker", "MerchantPrincess", "HighHuntress",
            "Guardian", "Outlaw", "Artist", "Weaver"];
        private static const INV:Array = ["mcInv0", "mcInv1", "mcInv2", "mcInv3", "mcInv4", "mcInv5", "mcCons0", "mcCons1"];
        // what the frame hides of the game's own shop, every frame
        private static const HIDE:Array = ["mcRecItems", "mcItemTabBtn", "mcConsTabBtn", "mcFliterLabel",
            "mcFilterContainer", "mcFilterSB", "mcItemsTab", "mcConsumablesTab", "mcSearchTab", "mcSelectionLabel",
            "mcInventoryLabel", "mcItemsLabel", "mcConsLabel", "mcInvHighlight"];
        // the native purchase/sell strip stays .visible (so ShopRefund and drawBar keep reading native Sell/Refund
        // state, positions and prices), hidden visually and from hit-testing via alpha = 0 + noHit
        private static const GHOST:Array = ["mcItemBase", "mcCoins", "mcCostTxt", "mcUpgradeLink",
            "mcPurchaseTarget", "mcPurchaseBtn", "mcWarnIcon", "mcWarningText"];
        private static const PARK:Array = ["mcItemsTab", "mcConsumablesTab", "mcSearchTab", "mcRecItems", "mcFilterContainer",
            "mcFilterSB", "mcTier1List", "mcTier2List", "mcTier3List", "mcTier1Sb", "mcTier2Sb", "mcTier3Sb", "mcPath",
            "mcConsumablesList", "mcFilterMask"];
        private static const SELL_LABEL:String = "^HUD!0x0ad42795"; // the purchase button's label when it sells
        // colours (the shop's and the design's)
        private static const WHITE:uint = 0xFFFFFF, LABEL:uint = 0xF2F2F2, DIM:uint = 0xA79F93, BODY:uint = 0xDDD5C5;
        private static const ACCENT:uint = 0x83F5EA, TEAL:uint = 0x3FB8B0, PRICE:uint = 0xEFE4C4, RED:uint = 0xE0201A;
        private static const EDGE:uint = 0x5D5640, LINE:uint = 0x3D382E, VOTE:uint = 0x9FE0DA;
        private static const KEY:uint = 0xECE6DA, VIM_RGB:uint = 0xFFD25E, SHORT_RGB:uint = 0xFF8F7F;
        private static const TIER_RGB:Array = [0x33CC00, 0x0066FF, 0x9933FF, 0xE9B44A];
        private static const TIER_LINE:Array = [0x33CC00, 0x2F86FF, 0xA950FF, 0xE9B44A];
        private static const PRICE_GLOW:GlowFilter = new GlowFilter(0xFFC85A, 0.45, 4, 4, 1, 2);
        // the frame's bands
        private static const LIST_X:Number = 16, BODY_X:Number = 186, BODY_Y:Number = 166, BODY_W:Number = 552;
        private static const BODY_H:Number = 434, SIDE_X:Number = 766, SIDE_W:Number = 238;

        private var frames:int = 0;
        private var shop:Object = null;
        private var bus:MovieClip = null;
        private var channel:ServerChannel = new ServerChannel();
        private var channelUp:Boolean = false;
        private var pending:Array = [];
        private var lingerUntil:int = 0;
        private var openedAt:int = 0;
        private var fetched:Boolean = false;
        private var fetching:Boolean = false;
        private var retryAt:int = 0;
        private var hint:String = "";
        private var shaperName:String = "";
        private var guides:Array = [];           // the server's, then the game's Recommended build
        private var server:Array = [];
        private var pinned:String = "";
        private var cur:String = "";              // the shown guide's id
        private var voted:Object = {};
        private var counted:Object = {}; // guide id -> the part of voted that the server's total already holds
        private var undo:Object = null;      // hud.undo's newest step; null: not known now
        private var undoOn:Boolean = false;  // this match has the Undo button
        private var undoRest:int = 0;        // no press before this time
        private var refundedAt:int = -PRESS_MS;
        private var undoBar:Sprite = null, undoDrawn:String = "";
        private var tabNow:String = "";
        private var opened:Boolean = false;
        private var wasVisible:Boolean = false;
        // parts
        private var head:Sprite = null, tabs:Sprite = null, searchArt:Shape = null;
        private var view:Sprite = null, listBody:Sprite = null, body:Sprite = null, info:Sprite = null, strip:Sprite = null;
        private var bar:Sprite = null, plate:Sprite = null, flame:DisplayObject = null, tip:Sprite = null;
        private var vimTf:TextField = null; // the vim total as the mock writes it (1,450); the game's own field is hidden
        private var vimArt:Array = null; // the game's own vim box art, hidden
        private var lineY:Number = 0;
        private var barLine:TextField = null; // the bar's vim line, rewritten in place
        private var upPrices:Array = []; // [{k, pr, p, ok}], refreshed live as vim changes
        private var codeField:TextField = null, statusText:TextField = null;
        private var listScroll:Number = 0, bodyScroll:Number = 0, listMax:Number = 0, bodyMax:Number = 0;
        private var drawn:String = "", barDrawn:String = "";
        private var slotsMoved:Boolean = false, selAway:Boolean = false;

        public function ShopGuides() {
            addEventListener(Event.ENTER_FRAME, onFrame, false, 0, false);
            addEventListener(Event.REMOVED_FROM_STAGE, onGone, false, 0, true);
            addEventListener(Event.ADDED_TO_STAGE, onBack, false, 0, true);
            channel.on("hello", function (d:Object):void {
                var q:Array = pending;
                pending = [];
                for each (var c:Array in q) {
                    channel.call(String(c[0]), c[1]);
                }
                askUndo();
                linger();
            });
            channel.on("hud.undo", function (d:Object):void {
                undoOn = d != null && d.on === true && watched == "";
                undo = undoOn ? {seq: Number(d.seq), kind: int(d.kind), item: key(clip(String(d.item), 64)),
                    vim: int(d.vim), can: d.can === true, slots: int(d.slots)} : null;
            });
            channel.on("guides.match", onMatch);
            channel.on("guides.saved", function (d:Object):void {
                status("Imported: it is one of your guides now.");
                again();
            });
            channel.on("guides.votes", function (d:Object):void {
                var id:String = d != null ? String(d.id) : "";
                for each (var v:Object in guides) {
                    if (v != null && String(v.id) == id) {
                        v.votes = int(d.votes);
                        counted[id] = int(d.mine);
                    }
                }
                again();
            });
            channel.on("guides.code", function (d:Object):void {
                linger();
                if (d != null && d.code is String && codeField != null) {
                    var c:String = clip(String(d.code), 600);
                    codeField.text = c;
                    try {
                        System.setClipboard(c);
                    } catch (err:Error) {
                    }
                    status("Code copied.");
                }
            });
            channel.on("guides.error", function (d:Object):void {
                fetching = false;
                linger();
                var call:String = d != null ? String(d.call) : "";
                if (call == "guides.import") {
                    status("Not a build code this server can read.");
                } else if (call == "guides.match") {
                    retryAt = frames + 600; // no Shaper yet: ask again in a while
                } else if (call == "guides.pin") {
                    pinLocal = null; // the server kept the old pin
                    status("Couldn't change the pin.");
                    drawn = "";
                }
                say("ShopGuides: " + call + ": " + clip(String(d != null ? d.reason : ""), 60));
            });
        }

        // A spectator's shop is the watched player's: its guides are for that player's Shaper, not for the chat's name
        // of the local user ("Spectator"). HudShaper puts the class on the HUD's shared clip: "" for a player, "-"
        // while nobody is watched.
        private var watched:String = "";

        private function followWatched():void {
            var hud:Object = stage != null ? stage.getChildByName("__dgHudBus") : null;
            var w:String = hud != null && hud["watched"] is String ? String(hud["watched"]) : "";
            if (w == "" && shop != null && shop["isSpectating"] === true) {
                w = "-"; // the HUD hasn't said yet
            }
            if (w == watched) {
                return;
            }
            watched = w;
            hint = "";
            for each (var c:String in CLASSES) {
                if (c.toLowerCase() == w.toLowerCase()) {
                    hint = c;
                }
            }
            shaperName = "";
            server = [];
            guides = [];
            recGuide = null;
            pinned = "";
            pinLocal = null;
            cur = "";
            recSig = "?";
            drawn = "";
            fetched = fetching = false;
            retryAt = frames;
        }

        private function onFrame(e:Event):void {
            frames++;
            if (frames % 10 == 0) {
                followWatched();
            }
            if (frames < 12) {
                return;
            }
            try {
                if (shop == null) {
                    hook();
                }
                if (shop != null) {
                    tick();
                }
            } catch (err:Error) {
                if (frames % 300 == 0) {
                    say("ShopGuides: " + err.message);
                }
            }
        }

        private function hook():void {
            var s:Object = root;
            if (s == null || s.mcItemsTab == null || s.mcAvailGold == null) {
                return;
            }
            shop = s;
            x = y = 0;
            bus = busOf(shop);
            head = new Sprite();
            addChild(head);
            var title:TextField = txt(21, 0xE6DCC0);
            ShopKit.put(title, "Shop", 21, 0xE6DCC0, 14, 57);
            head.addChild(title);
            searchArt = new Shape();
            searchArt.y = 81;
            head.addChild(searchArt);
            tabs = new Sprite();
            head.addChild(tabs);
            // the Guides tab
            view = new Sprite();
            addChild(view);
            var lh:TextField = txt(11.5, LABEL);
            lh.name = "lh";
            lh.x = 18;
            lh.y = 122;
            lh.width = 156;
            view.addChild(lh);
            var ln:TextField = txt(12, DIM);
            ln.text = "Yours first, then most votes";
            ln.x = 18;
            ln.y = 138;
            ln.width = 166;
            view.addChild(ln);
            strip = new Sprite();
            view.addChild(strip);
            var lw:Sprite = new Sprite();
            lw.x = LIST_X;
            lw.y = BODY_Y;
            listBody = new Sprite();
            lw.addChild(listBody);
            lw.graphics.beginFill(0, 0.01); // the wheel's area
            lw.graphics.drawRect(0, 0, 156, BODY_H);
            lw.graphics.endFill();
            lw.addEventListener(MouseEvent.MOUSE_WHEEL, function (e:MouseEvent):void {
                var to:Number = rowStop(listBody, listScroll, e.delta < 0 ? 1 : -1, listMax);
                if (to != listScroll) {
                    slide(listBody, listScroll, to, BODY_H, null);
                    listScroll = to;
                }
            });
            view.addChild(lw);
            var bw:Sprite = new Sprite();
            bw.x = BODY_X;
            bw.y = BODY_Y;
            body = new Sprite();
            bw.addChild(body);
            bw.graphics.beginFill(0, 0.01);
            bw.graphics.drawRect(0, 0, BODY_W, BODY_H);
            bw.graphics.endFill();
            var bodyBar:Shape = new Shape();
            bodyBar.name = "bar";
            bw.addChild(bodyBar);
            bw.addEventListener(MouseEvent.MOUSE_WHEEL, function (e:MouseEvent):void {
                var to:Number = rowStop(body, bodyScroll, e.delta < 0 ? 1 : -1, bodyMax);
                if (to != bodyScroll) {
                    slide(body, bodyScroll, to, BODY_H, function ():void { drawBodyBar(bodyBar); });
                    bodyScroll = to;
                }
            });
            view.addChild(bw);
            info = new Sprite();
            view.addChild(info);
            spellLayer = new Sprite();
            spellLayer.mouseEnabled = false;
            spellLayer.mouseChildren = false;
            noHit(spellLayer);
            view.addChild(spellLayer);
            buildImport();
            // the bottom
            var il:TextField = txt(12, DIM);
            il.text = "Items";
            il.rotation = -90;
            il.x = 16;
            il.y = 696;
            il.width = 40;
            addChild(il);
            var ul:TextField = txt(12, DIM);
            ul.text = "Use";
            ul.rotation = -90;
            ul.x = 448;
            ul.y = 690;
            ul.width = 30;
            addChild(ul);
            bar = new Sprite();
            addChild(bar);
            undoBar = new Sprite();
            addChild(undoBar);
            buildPlate();
            tip = new Sprite();
            noHit(tip);
            tip.mouseChildren = false;
            addChild(tip);
            var box:DisplayObjectContainer = shop.getChildByName(SEARCH_BOX) as DisplayObjectContainer;
            if (box != null && box.numChildren > 1) {
                var f:TextField = box.getChildAt(1) as TextField;
                if (f != null) {
                    f.addEventListener(FocusEvent.FOCUS_IN, function (e:Event):void { setTab("items"); }, false, 0, false);
                }
            }
            // Preload atlas and header tabs immediately at match load so first shop open has zero blank elements
            withAtlas(function (bd:BitmapData):void {});
            bus.tab = "guides";
            tabNow = "guides";
            drawTabs();
        }

        private static function busOf(s:Object):MovieClip {
            var b:MovieClip = (s as DisplayObjectContainer).getChildByName(BUS) as MovieClip;
            if (b == null) {
                b = new MovieClip();
                b.name = BUS;
                b.tab = "guides";
                b.next = null;
                (s as DisplayObjectContainer).addChild(b);
            }
            return b;
        }

        // ---- every frame ----

        private function tick():void {
            var vis:Boolean = shop.visible == true;
            var justOpened:Boolean = vis && !wasVisible;
            if (justOpened && !opened) {
                opened = true;
                if (tabNow != "guides") {
                    setTab("guides"); // the shop opens on Guides
                }
            }
            wasVisible = vis;
            showSpells(vis && String(bus.tab) == "guides");
            var now:int = getTimer();
            if (vis && watched == "" && (justOpened || undoOn)) {
                if (justOpened) {
                    undo = null; // from the last visit
                    askUndo(); // not connected yet: the hello asks
                }
                openChannel();
                linger();
            }
            if (channelUp && pending.length == 0 && now > lingerUntil) {
                channelUp = false;
                channel.close();
            }
            if (!channel.isOpen) {
                undo = null;
            }
            bus.undoSlots = undo != null ? undo.slots : -1; // ShopRefund: the slots whose sale is a refund
            if (channelUp && pending.length > 0 && now - openedAt > GIVE_UP_MS) {
                pending = [];
                fetching = false;
                channelUp = false;
                channel.close();
                retryAt = frames + 600;
            }
            if (!vis) {
                // Pre-populate Recommended build, community guides, item icons, and native frame layout while closed
                // so the very first shop open is already complete for the player's Shaper.
                if (frames % 10 == 0) {
                    hideNative();
                    placeNative();
                    if (bus.items != null) {
                        readRec();
                        if (!fetched && !fetching && frames >= retryAt && (hint != "" || frames >= 60 && watched == "")) {
                            fetching = true;
                            send("guides.match", matchArgs());
                        }
                        if (bus.rowsCount > 0 && (guides.length > 0 || recGuide != null)) {
                            var preHeld:Object = bus.held();
                            var preSig:String = [tabNow, cur, pinned, guides.length, hsig(preHeld), voted[cur], shaperName, bus.rowsCount].join("/");
                            if (tabNow == "guides" && preSig != drawn) {
                                drawn = preSig;
                                drawGuides(preHeld);
                            }
                            publishNext(preHeld);
                            drawBar();
                            placeVim();
                            awaySelection(tabNow != "cons" || offTab(tabNow));
                        }
                    }
                }
                return;
            }
            if (!fetched && !fetching && frames >= retryAt && (watched == "" || hint != "")) {
                fetching = true;
                send("guides.match", matchArgs());
            }
            hideNative();
            placeNative();
            var t:String = String(bus.tab);
            if (t != tabNow) {
                tabNow = t;
                drawTabs();
                drawn = "";
                barDrawn = "";
            }
            view.visible = t == "guides";
            awaySelection(t != "cons" || offTab(t));
            if (justOpened || frames % 15 == 0 || (drawn == "" && t == "guides")) {
                if (bus.items != null) {
                    readRec();
                    var g:Object = guide();
                    var held:Object = bus.held();
                    // rowsCount: icons come from the game's rows, so a guide drawn before they arrived is drawn again
                    var sig:String = [t, cur, pinned, guides.length, hsig(held), voted[cur], shaperName, bus.rowsCount].join("/");
                    if (t == "guides" && sig != drawn) {
                        drawn = sig;
                        drawGuides(held);
                    }
                    publishNext(held);
                }
            }
            drawBar(); // cheap when unchanged (sig check); runs every frame so Sell/Refund switches without delay
            if (justOpened || frames % 3 == 0 || barDrawn == "") {
                drawUndo();
                placeVim();
                if (t == "guides") {
                    refreshUpPrices();
                }
            }
        }

        // The guide's spell pictures live only while the Guides tab is on the screen. Players saw them turn black for
        // good after another tab or after closing the shop, all but a spell the HUD's own spellbook was showing: the
        // client lets go of a texture nobody draws, and a Loader kept in the pool never gets it back. So the Loaders are
        // unloaded when the tab leaves the screen, and new ones load the pictures when it returns.
        private var spellsOn:Boolean = false;

        private function showSpells(on:Boolean):void {
            if (on == spellsOn) {
                return;
            }
            spellsOn = on;
            if (!on) {
                dropSpells();
            } else if (tabNow == "guides" && drawn != "") { // reopened: no full redraw is coming
                iconGen++;
                drawInfo(); // only the right column; the rest stands as it was drawn
            }
        }

        // The spell pictures have a layer of their own over the right column. A redraw (each Pin click makes two) empties
        // that column; with the pictures in it, they went off the stage and back each time, and after a few quick
        // clicks on Pin they were black until the shop was opened again. Here they stay on the stage: a redraw only
        // moves them. Another guide's pictures wait under the first cell's black square, still drawn, so the client
        // keeps their textures and going back and forth between guides loads nothing twice (12 spells at most).
        private var spellLayer:Sprite = null;
        private var spellPics:Object = {};     // picture path -> its Loader
        private var spellCells:Shape = null;   // the frames and black squares, over the waiting pictures

        private function placeSpells(names:Array, x:Number, y:Number):void {
            if (names.length == 0 || !spellsOn) { // off the screen nothing is shown: showSpells draws again
                dropSpells();
                return;
            }
            if (spellCells == null) {
                spellCells = new Shape();
                spellLayer.addChild(spellCells);
            }
            var g:Graphics = spellCells.graphics;
            g.clear();
            var waiting:Object = {}, path:String, ld:Loader;
            for (path in spellPics) {
                waiting[path] = true;
            }
            for (var j:int = 0; j < names.length; j++) {
                g.beginFill(0x6D5A2E);
                g.drawRect(x + j * 28 - 2, y - 2, 28, 28);
                g.endFill();
                g.beginFill(0);
                g.drawRect(x + j * 28 - 1, y - 1, 26, 26);
                g.endFill();
                path = SPELL_PATH + names[j] + ".dds";
                ld = spellPics[path] as Loader;
                if (ld == null) {
                    ld = spellPics[path] = spellPic(path);
                }
                delete waiting[path];
                ld.x = x + j * 28;
                ld.y = y;
                spellLayer.addChild(ld); // to the top: over the cells
            }
            for (path in waiting) {
                ld = spellPics[path] as Loader;
                ld.x = x;
                ld.y = y;
                if (spellLayer.getChildIndex(ld) > spellLayer.getChildIndex(spellCells)) {
                    spellLayer.setChildIndex(ld, 0);
                }
            }
        }

        private static function spellPic(path:String):Loader {
            var ld:Loader = new Loader();
            noHit(ld);
            ld.contentLoaderInfo.addEventListener(Event.COMPLETE, function (e:Event):void {
                fitLoader(ld, 24, 24, path);
            });
            ld.contentLoaderInfo.addEventListener(IOErrorEvent.IO_ERROR, function (e:Event):void {});
            try {
                ld.load(new URLRequest("img://" + path));
            } catch (err:Error) {
            }
            return ld;
        }

        private function dropSpells():void {
            for (var path:String in spellPics) {
                var ld:Loader = spellPics[path] as Loader;
                if (ld.parent != null) {
                    ld.parent.removeChild(ld);
                }
                try {
                    ld.unload();
                } catch (err:Error) {
                }
            }
            spellPics = {};
            if (spellCells != null) {
                spellCells.graphics.clear();
            }
        }

        private static const SPELL_PATH:String = "UI/Icons/ShopIcons/textures/Spell_";

        private function setTab(t:String):void {
            bus.tab = t;
            if (t == "items") {
                shop.SetActiveTab(TAB_ITEMS);
                ExternalInterface.call("MaxisItemShop.OnTabChanged", TAB_ITEMS);
            } else if (t == "cons") {
                shop.SetActiveTab(TAB_CONS);
                ExternalInterface.call("MaxisItemShop.OnTabChanged", TAB_CONS);
            }
        }

        private function hideNative():void {
            for each (var n:String in HIDE) {
                var d:DisplayObject = shop[n] as DisplayObject;
                if (d != null && d.visible) {
                    d.visible = false;
                }
            }
            for each (var gn:String in GHOST) {
                var gd:DisplayObject = shop[gn] as DisplayObject;
                if (gd != null) {
                    if (gd.alpha != 0) {
                        gd.alpha = 0;
                    }
                    if (gd is InteractiveObject) {
                        noHit(gd as InteractiveObject, true);
                    }
                    if (gd is DisplayObjectContainer) {
                        DisplayObjectContainer(gd).mouseChildren = false;
                    }
                }
            }
            // the game's own lists also go off the window: the client was seen showing them though they were hidden
            for each (var pn:String in PARK) {
                var pd:DisplayObject = null;
                try {
                    pd = shop[pn] as DisplayObject; // the lists are the shop's own properties (ShopInfoPing binds them by name)
                } catch (pe:Error) {
                }
                if (pd != null && pd.x < 3000) {
                    pd.x += 5000;
                }
            }
            if (frames == 45) {
                logKids();
            }
            // the game's own flame and art in the vim box: ours is the one flame (found once by place: anything but text that
            // touches the box; kept hidden every frame, as the game's count-up shows it again)
            var f:DisplayObject = shop.mcAvailGold as DisplayObject;
            var p:DisplayObjectContainer = f != null ? f.parent : null;
            if (p != null && (vimArt == null || frames % 60 == 0)) {
                vimArt = [];
                var zone:Rectangle = new Rectangle(790, 570, 190, 48);
                for (var i:int = 0; i < p.numChildren; i++) {
                    var c:DisplayObject = p.getChildAt(i);
                    if (c !== f && c !== plate && !(c is TextField)) {
                        var cb:Rectangle = c.getBounds(p);
                        if (cb.intersects(zone) && cb.width < 260 && cb.height < 80) {
                            vimArt.push(c);
                        }
                    }
                }
            }
            for each (var va:DisplayObject in vimArt) {
                if (va.visible) {
                    va.visible = false;
                }
            }
            if (f != null && f.visible) {
                f.visible = false; // the number shows in our own field; the game's count-up moves and fades its own
            }
            var box:DisplayObjectContainer = shop.getChildByName(SEARCH_BOX) as DisplayObjectContainer;
            if (box != null && box.numChildren > 2) {
                var bg:DisplayObject = box.getChildAt(0);
                if (bg.visible) {
                    bg.visible = false; // our field art instead
                }
                placeField();
                var tf:DisplayObject = box.getChildAt(1);
                if (Math.abs(tf.x - fieldX - 26) > 0.1 || Math.abs(tf.y - 88.3) > 0.1) {
                    tf.x = fieldX + 26; // after the magnifier
                    tf.y = 88.3;
                    tf.width = FIELD_END - 26 - tf.x;
                }
                var cl:DisplayObject = box.getChildAt(2);
                cl.x = FIELD_END - 8 - cl.width;
                cl.y = 81 + (35 - cl.height) / 2;
            }
        }

        // The search field: up to 742, from beside Grid and Classic on Items' All page, from beside the tabs elsewhere.
        private static const FIELD_END:Number = 742;
        private var fieldX:Number = 0;
        private function placeField():void {
            var x:Number = bus.wide === false ? 522 : 410;
            if (x == fieldX) {
                return;
            }
            fieldX = x;
            searchArt.x = x;
            var g:Graphics = searchArt.graphics;
            g.clear();
            withAtlas(function (bd:BitmapData):void {
                if (x != fieldX) {
                    return;
                }
                g.clear();
                ShopKit.nine(g, bd, A_FIELD, 4, 4, 4, 4, FIELD_END - x, 35);
                // the magnifier: a ring, once round outside and back inside, and its handle
                g.beginFill(0x8FA3A0);
                g.moveTo(22, 16.5);
                for (var i:int = 1; i <= 57; i++) {
                    var a:Number = (i <= 28 ? i : 57 - i) * Math.PI / 14, r:Number = i <= 28 ? 5.5 : 3.5;
                    g.lineTo(16.5 + r * Math.cos(a), 16.5 + r * Math.sin(a));
                }
                g.endFill();
                g.beginFill(0x8FA3A0);
                g.moveTo(20.7, 19.3);
                g.lineTo(25.7, 24.3);
                g.lineTo(24.3, 25.7);
                g.lineTo(19.3, 20.7);
                g.lineTo(20.7, 19.3);
                g.endFill();
            });
        }

        // the game's pieces the design keeps, in the design's places (once; the game doesn't move them again)
        private function placeNative():void {
            var cb:DisplayObject = shop.mcCloseBtn as DisplayObject;
            if (cb != null && (cb.x != 977 || cb.y != 42)) {
                cb.x = 977;
                cb.y = 42;
            }
            var oor:DisplayObject = shop.mcOOR as DisplayObject;
            if (oor != null && oor.parent != null && oor.parent.getChildIndex(oor) != oor.parent.numChildren - 1) {
                oor.parent.setChildIndex(oor, oor.parent.numChildren - 1); // the out-of-range banner stays on top
            }
            if (slotsMoved) {
                return;
            }
            var root2:DisplayObjectContainer = shop as DisplayObjectContainer;
            var inv0:DisplayObject = shop[INV[0]] as DisplayObject;
            if (inv0 == null || inv0.getBounds(root2).width < 10) {
                return; // wait until inventory slots have finished initializing
            }
            slotsMoved = true;
            for (var i:int = 0; i < INV.length; i++) {
                var inv:DisplayObject = shop[INV[i]] as DisplayObject;
                if (inv == null) {
                    continue;
                }
                var ib:Rectangle = inv.getBounds(root2);
                var size:Number = i < 6 ? 62 : 50; // bigger than the mock's 56 / 44 (Decade: less empty space)
                var tx:Number = i < 6 ? 40 + i * 68 : 472 + (i - 6) * 56;
                var ty:Number = i < 6 ? 645 : 651;
                // its frame: the game's slot art under it (an unnamed clip centred on the slot)
                var frame:DisplayObject = null;
                for (var c:int = 0; c < root2.numChildren; c++) {
                    var d:DisplayObject = root2.getChildAt(c);
                    if (d is MovieClip && d.name.indexOf("instance") == 0) {
                        var db:Rectangle = d.getBounds(root2);
                        if (db.width > 30 && db.width < 80 && Math.abs(db.x + db.width / 2 - (ib.x + ib.width / 2)) < 12 &&
                            Math.abs(db.y + db.height / 2 - (ib.y + ib.height / 2)) < 16) {
                            frame = d;
                            break;
                        }
                    }
                }
                var fb:Rectangle = frame != null ? frame.getBounds(root2) : ib;
                var k:Number = size / Math.max(1, fb.width);
                var relX:Number = inv.x - fb.x, relY:Number = inv.y - fb.y;
                if (frame != null) {
                    frame.scaleX *= k;
                    frame.scaleY *= k;
                    var nb:Rectangle = frame.getBounds(root2);
                    frame.x += tx - nb.x;
                    frame.y += ty - nb.y;
                }
                inv.scaleX *= k;
                inv.scaleY *= k;
                inv.x = tx + relX * k;
                inv.y = ty + relY * k;
            }
        }

        // on Guides the side box is "This guide", on Items ShopBrowse's own: the game's Current Selection moves out and comes back as it was. Kept per
        // frame from where the game last put it, so a select made on Guides (Buy next) that makes the game place it again
        // can't leave it 4000 px off when the tab changes back.
        private var selBase:Object = {}, selPut:Object = {};
        private var tip2:DisplayObject = null; // the movie's second item tooltip (unnamed, same place as mcSelToolTip)

        private function otherTip():DisplayObject {
            var root:DisplayObjectContainer = shop as DisplayObjectContainer;
            for (var i:int = 0; root != null && i < root.numChildren; i++) {
                var c:DisplayObject = root.getChildAt(i);
                if (c !== shop.mcSelToolTip && getQualifiedClassName(c) == "ShopSelToolTip") {
                    return c;
                }
            }
            return null;
        }

        // the selected item belongs to the other tab (a potion picked on Consumables, then Items): its info stays out
        private function offTab(t:String):Boolean {
            if (bus.selected == null || bus.items == null) {
                return false;
            }
            var k:String = bus.selected();
            var it:Object = k != "" ? bus.items[k] : null;
            return it != null && (it.t == 3) != (t == "cons");
        }

        private function awaySelection(away:Boolean):void {
            selAway = away;
            if (tip2 == null) {
                tip2 = otherTip();
            }
            for each (var n:String in ["mcSelToolTip", "mcSelIcon", "tip2"]) {
                var d:DisplayObject = n == "tip2" ? tip2 : shop[n] as DisplayObject;
                if (d == null) {
                    continue;
                }
                var put:Boolean = selPut[n] is Number && Math.abs(d.x - Number(selPut[n])) < 0.5;
                if (away) {
                    if (!put) {
                        selBase[n] = d.x; // the game's place (first time, or the game placed it again)
                        d.x = d.x + 4000;
                        selPut[n] = d.x;
                    }
                } else if (put) {
                    d.x = Number(selBase[n]);
                    delete selPut[n];
                }
            }
        }

        // once, after the shop has opened: what the shop movie holds, for the fix-up thread (the client's log)
        private function logKids():void {
            var l:String = "[dgshop] shop";
            var root:DisplayObjectContainer = shop as DisplayObjectContainer;
            for (var i:int = 0; root != null && i < root.numChildren; i++) {
                var c:DisplayObject = root.getChildAt(i);
                var r:Rectangle = c.getBounds(root);
                l += " | " + c.name + ":" + getQualifiedClassName(c).split("::").pop() + (c.visible ? "" : ":hidden") +
                    (c.alpha < 1 ? ":a" + Math.round(c.alpha * 100) / 100 : "") + ":" + Math.round(r.x) + "," + Math.round(r.y) +
                    "," + Math.round(r.width) + "x" + Math.round(r.height);
            }
            trace(l);
        }

        // ---- the header ----

        private function drawTabs():void {
            clear(tabs);
            var x:Number = 12;
            for each (var t:Array in [["guides", "Guides"], ["items", "Items"], ["cons", "Consumables"]]) {
                var b:Sprite = new Sprite();
                b.x = x;
                b.y = 81;
                b.addChild(tabArt(tabNow == t[0]));
                var l:TextField = txt(15, KEY);
                ShopKit.put(l, String(t[1]), 15, tabNow == t[0] ? ACCENT : KEY, 128.66 / 2, 17.5, ShopKit.CENTER);
                b.addChild(l);
                button(b, tabPick(String(t[0])));
                tabs.addChild(b);
                x += 132.66;
            }
        }

        private static function tabArt(on:Boolean):Shape {
            var s:Shape = new Shape();
            s.graphics.beginFill(0, 0); // its size until the art is in
            s.graphics.drawRect(0, 0, 128.66, 35);
            s.graphics.endFill();
            withAtlas(function (bd:BitmapData):void {
                s.graphics.clear();
                ShopKit.nine(s.graphics, bd, on ? A_TAB_ON : A_TAB, 8, 4, 8, 4, 128.66, on ? 39 : 35);
            });
            return s;
        }

        private function tabPick(t:String):Function {
            return function ():void {
                if (t == "items" && tabNow == "items" && bus.home is Function) {
                    bus.home(); // Items again: back to All
                }
                setTab(t);
            };
        }

        // ---- the vim box ----

        private function buildPlate():void {
            plate = new Sprite();
            noHit(plate);
            plate.mouseChildren = false;
            plate.x = 808;
            plate.y = 582;
            var g:Graphics = plate.graphics;
            g.beginFill(0x000000);
            g.drawRect(-1, -1, 152, 26);
            g.endFill();
            g.beginFill(0xD4A94A);
            g.drawRect(0, 0, 150, 24);
            g.endFill();
            var m:Matrix = new Matrix();
            m.createGradientBox(148, 22, Math.PI / 2, 1, 1);
            g.beginGradientFill(GradientType.LINEAR, [0x1D160C, 0x0C0905], [1, 1], [0, 255], m);
            g.drawRect(1, 1, 148, 22);
            g.endFill();
            flame = crop(A_FLAME, 13 * 9 / 16, 13);
            plate.addChild(flame);
            var f:TextField = shop.mcAvailGold as TextField;
            var p:DisplayObjectContainer = f.parent;
            p.addChildAt(plate, p.getChildIndex(f) + 1); // over the game's field
        }

        // the flame and the number centred together in the box, the flame left of the number; the number is ours (the
        // game's field stays, hidden, as the game writes it), with thousands commas
        private function placeVim():void {
            var f:TextField = shop.mcAvailGold as TextField;
            if (f == null) {
                return;
            }
            plate.visible = true;
            if (vimTf == null) {
                vimTf = txt(17, 0xF4E9CF);
                plate.addChild(vimTf);
            }
            var n:int = digits(f.text);
            var t:String = n < 0 ? f.text : commas(n);
            if (vimTf.text == t) {
                return;
            }
            var fw:Number = 13 * 9 / 16;
            var w:Number = fw + 5 + ShopKit.put(vimTf, t, 17, 0xF4E9CF, 0, 12);
            flame.x = (150 - w) / 2;
            flame.y = 12 - 6.5 - 0.6;
            vimTf.x += flame.x + fw + 5;
        }

        private static function commas(n:int):String {
            var s:String = String(n);
            for (var i:int = s.length - 3; i > 0; i -= 3) {
                s = s.substr(0, i) + "," + s.substr(i);
            }
            return s;
        }

        // ---- the bottom bar ----

        private function drawBar():void {
            var btn:Object = shop.mcPurchaseBtn;
            var target:Object = shop.mcPurchaseTarget;
            var k:String = "", line:String = "", head:String = "", label:String = "", ok:Boolean = false;
            var act:Function = null;
            var held:Object = null;
            var shown:Boolean = target != null && target.visible == true;
            var btnVis:Boolean = btn != null && btn.visible == true;
            var btnLbl:String = btn != null && btn.label != null ? String(btn.label) : "";
            var inRefund:Boolean = bus.refundActive === true ||
                (shown && btnVis && (btnLbl == "Refund" || btnLbl == "^HUD!0x5e70c001"));
            var sell:Boolean = inRefund ||
                (shown && btnVis && (Math.abs(Number(btn.x) - 634) < 2 || btnLbl == SELL_LABEL || btnLbl == "Sell"));
            bus.inSell = sell;
            if (sell) {
                var sIcon:String = shown && target.mcIcon != null ? String(target.mcIcon.Resource) : "";
                k = sIcon != "" && bus.keyOfIcon != null ? bus.keyOfIcon(sIcon) : "";
                if (k == "" && bus.refundSlot is int && int(bus.refundSlot) >= 0 && int(bus.refundSlot) < INV.length) {
                    try {
                        var rs:Object = shop[INV[int(bus.refundSlot)]];
                        if (rs != null && rs.mcIcon != null && bus.keyOfIcon != null) {
                            k = bus.keyOfIcon(String(rs.mcIcon.Resource));
                        }
                    } catch (errR:Error) {
                    }
                }
                if (k == "" && bus.selected != null) {
                    k = bus.selected();
                }
                if (inRefund && bus.refundWarn is String && String(bus.refundWarn) != "") {
                    line = String(bus.refundWarn);
                } else {
                    var w:TextField = shop.mcWarningText as TextField;
                    line = w != null ? stripHtml(w.htmlText) : "";
                }
                if (line == "") {
                    var costN:int = shop.mcCostTxt != null ? digits(TextField(shop.mcCostTxt).text) : -1;
                    if (costN < 0 && inRefund && bus.refundCost is Number && Number(bus.refundCost) > 0) {
                        costN = int(bus.refundCost);
                    }
                    if (costN >= 0) {
                        line = (inRefund ? "Refund for " : "Sell for ") + costN + " vim?";
                    }
                }
                label = inRefund ? "Refund" : "Sell";
                var oorNow:Boolean = shop.mcOOR != null && shop.mcOOR.visible == true;
                ok = !oorNow && btn != null && btn.enabled == true;
                act = function ():void {
                    if (getTimer() - refundedAt < PRESS_MS) {
                        return; // a refund's double click: the button has become Sell for the item that came back
                    }
                    if (inRefund) {
                        refundedAt = getTimer();
                    }
                    try {
                        ExternalInterface.call("Global.OnInteractEvent", shop.mcPurchaseBtn.mIeRelease);
                    } catch (err:Error) {
                    }
                    ExternalInterface.call("MaxisItemShop.OnBuySellClicked");
                };
            } else if (tabNow == "guides") {
                if (bus.items != null) {
                    held = bus.held();
                    var g:Object = guide();
                    var ups:Array = g != null ? nextBuys(g, held, 1) : [];
                    if (ups.length > 0) {
                        k = ups[0];
                        var pr:Object = bus.price(k);
                        head = "Next in this guide";
                        line = priceLine(pr);
                        label = "Buy next";
                        ok = pr.ok;
                        act = function ():void { bus.select(k, true); };
                    } else if (g != null) {
                        head = "Every item in this guide is owned.";
                    }
                }
            } else {
                // the game's purchase strip says what is selected; without it, the shop's selected item, to buy
                var icon:String = shown && target.mcIcon != null ? String(target.mcIcon.Resource) : "";
                k = shown && bus.keyOfIcon != null ? bus.keyOfIcon(icon) : "";
                if (k == "" && bus.selected != null) {
                    k = bus.selected();
                }
                if (offTab(tabNow)) {
                    k = ""; // picked on the other tab
                }
                if (k != "" && bus.row(k) != null) {
                    var p2:Object = bus.price(k);
                    line = priceLine(p2);
                    label = "Purchase";
                    ok = p2.ok && (!shown || (btn != null && btn.enabled == true));
                    act = function ():void { bus.select(k, true); };
                } else {
                    k = "";
                }
            }
            var rgb:uint = sell ? BODY : k != "" && !bus.price(k).ok ? SHORT_RGB : VIM_RGB;
            var sig:String = [tabNow, k, head, label, ok, sell, inRefund, line == "", rgb].join("|");
            if (sig == barDrawn) {
                if (barLine != null && barLine.text != line) {
                    fitted(barLine, line, 13, rgb, k != "" ? 688 : 620, lineY); // only the vim line changed
                }
                return;
            }
            barDrawn = sig;
            barLine = null;
            clear(bar);
            iconGen++;
            if (k == "" && head == "") {
                return;
            }
            var x:Number = 688;
            var barItem:MovieClip = null;
            if (k != "") {
                var it:Object = bus.items[k];
                barItem = new MovieClip(); // dynamic: carries mAssetId so Ctrl/Alt-click pings the bottom bar item
                if (sell) {
                    barItem.name = "mcInvBar";
                    barItem.mRollOverId = assetOf(k, it);
                } else {
                    barItem.mAssetId = assetOf(k, it);
                }
                barItem.graphics.beginFill(0, 0.001);
                barItem.graphics.drawRect(616, 644, 286, 64);
                barItem.graphics.endFill();
                barItem.buttonMode = true;
                barItem.mouseChildren = false;
                var fr:Sprite = new Sprite();
                fr.x = 620;
                fr.y = 649;
                var ic:Sprite = iconOf(k, 48 * 8 / 7); // its own rim (4 of 64 px) goes under the frame, as in ShopBrowse
                ic.x = ic.y = 3 - 48 / 14;
                fr.addChild(ic);
                var edge:Shape = new Shape();
                for each (var e:Array in [[-1, 1, 0x13130E], [0, 2, TIER_LINE[it != null ? it.t : 3]], [2, 1, 0]]) {
                    ring(edge.graphics, e[0], e[0], 54 - 2 * e[0], 54 - 2 * e[0], e[1], uint(e[2]));
                }
                fr.addChild(edge);
                barItem.addChild(fr);
                bar.addChild(barItem);
            } else {
                x = 620;
            }
            var barDst:DisplayObjectContainer = barItem != null ? barItem : bar;
            // the name and the vim line, or with a heading over them three closer lines; centred on the picture
            var three:Boolean = head != "" && k != "" && line != "";
            if (head != "") {
                barText(barDst, head, 13, BODY, x, three ? 656.5 : k != "" ? 666.4 : 676);
            }
            if (k != "") {
                barText(barDst, clip(nameOf(k), 28), 15, KEY, x, three ? 676 : head != "" ? 686.25 : line != "" ? 666.4 : 676);
            }
            if (line != "") {
                lineY = three ? 695.5 : k == "" && head == "" ? 676 : 686.25;
                barLine = barText(barDst, line, 13, rgb, x, lineY);
            }
            if (label != "") {
                // Purchase, Buy next, Sell and Refund: one place, one look
                bar.addChild(barButton(label, 658, 0x3F8F86, 0x1F4A46, 0x122624, ok ? act : null));
            }
        }

        // the bar's button look; no action: see-through and off
        private static function barButton(label:String, y:Number, rim:uint, top:uint, low:uint, act:Function):Sprite {
            var b:Sprite = new Sprite();
            b.x = 908;
            b.y = y;
            ring(b.graphics, 0, 0, 92, 36, 1, rim); // (not under the gradient: the button is see-through when off)
            var m:Matrix = new Matrix();
            m.createGradientBox(90, 34, Math.PI / 2, 1, 1);
            b.graphics.beginGradientFill(GradientType.LINEAR, [top, low], [1, 1], [0, 255], m);
            b.graphics.drawRect(1, 1, 90, 34);
            b.graphics.endFill();
            var bl:TextField = txt(14, KEY);
            ShopKit.put(bl, label, 14, KEY, 46, 18, ShopKit.CENTER);
            b.addChild(bl);
            b.alpha = act != null ? 1 : 0.4;
            if (act != null) {
                button(b, act);
            }
            return b;
        }

        // ---- Undo ----

        private function askUndo():void {
            if (watched == "") {
                channel.call("hud.subscribe", {panel: "undo"});
            }
        }

        private function pressUndo():void {
            if (undo != null && getTimer() >= undoRest && channel.call("shop.undo", {seq: undo.seq})) {
                undoRest = getTimer() + PRESS_MS;
            }
        }

        private function drawUndo():void {
            var away:Boolean = shop.mcOOR != null && shop.mcOOR.visible == true;
            var step:Boolean = undo != null && undo.kind > 0 && !away;
            var ok:Boolean = step && undo.can && getTimer() >= undoRest;
            var line:String = "";
            if (step && bus.items != null) {
                var known:Boolean = bus.row(undo.item) != null || bus.items[undo.item] != null;
                line = (undo.kind == 1 ? "Bought " : "Sold ") + (known ? clip(nameOf(undo.item), 28) : "an item") + " for " +
                    undo.vim + " vim";
            } else if (undo != null) {
                line = "Nothing to undo";
            }
            var sig:String = undoOn ? [step, ok, line].join("|") : "";
            if (sig == undoDrawn) {
                return;
            }
            undoDrawn = sig;
            clear(undoBar);
            if (!undoOn) {
                return;
            }
            undoBar.addChild(barButton("Undo", 710, 0x5A5A5C, 0x2E2E31, 0x161618, ok ? pressUndo : null));
            if (line != "") {
                var t:TextField = txt(12.5, step ? BODY : DIM);
                ShopKit.put(t, line, 12.5, step ? BODY : DIM, 894, 728, ShopKit.RIGHT);
                undoBar.addChild(t);
            }
        }

        // a frame t thick inside the rectangle
        private static function ring(g:Graphics, x:Number, y:Number, w:Number, h:Number, t:Number, rgb:uint):void {
            for each (var r:Array in [[x, y, w, t], [x, y + h - t, w, t], [x, y + t, t, h - 2 * t], [x + w - t, y + t, t, h - 2 * t]]) {
                g.beginFill(rgb);
                g.drawRect(r[0], r[1], r[2], r[3]);
                g.endFill();
            }
        }

        // a line that would reach the button (x 908) gets smaller letters
        private static function fitted(t:TextField, s:String, size:Number, rgb:uint, x:Number, y:Number):void {
            while (ShopKit.put(t, s, size, rgb, x, y) > 900 - x && size > 9) {
                size -= 0.5;
            }
        }

        private static function barText(p:DisplayObjectContainer, s:String, size:Number, rgb:uint, x:Number, y:Number):TextField {
            var t:TextField = txt(size, rgb);
            fitted(t, s, size, rgb, x, y);
            p.addChild(t);
            return t;
        }

        private function priceLine(p:Object):String {
            if (p.p < 0) {
                return "";
            }
            var vim:int = digits((shop.mcAvailGold as TextField).text);
            return p.p + " vim" + (!p.ok && vim >= 0 && p.p > vim ? ", " + (p.p - vim) + " more needed" : "");
        }

        // ---- guides ----

        private function guide():Object {
            for each (var g:Object in guides) {
                if (String(g.id) == cur) {
                    return g;
                }
            }
            return guides.length > 0 ? guides[0] : null;
        }

        // the game's own Recommended build (its hidden row): the "Original" guide, always last
        private var recSig:String = "";

        private function readRec():void {
            var rec:Object = shop.mcRecItems;
            var out:Array = [];
            var sig:String = "";
            try {
                var items:Array = rec.Items as Array;
                var labels:Array = rec.Labels as Array;
                var cats:Array = [];
                for (var j:int = 0; j < labels.length; j++) {
                    var l:TextField = labels[j] as TextField;
                    if (l != null && l.parent != null && l.text != "") {
                        cats.push({x: l.x, t: l.text, items: []});
                    }
                }
                cats.sortOn("x", Array.NUMERIC);
                for (var i:int = 0; i < items.length; i++) {
                    var it:Object = items[i];
                    if (it == null || it.parent == null || it.mcIcon == null) {
                        continue;
                    }
                    var k:String = bus.keyOfIcon(String(it.mcIcon.url || it.mcIcon.Resource));
                    if (k == "") {
                        continue;
                    }
                    var c:Object = null;
                    for each (var cc:Object in cats) {
                        if (cc.x <= it.x + 4) {
                            c = cc;
                        }
                    }
                    if (c == null && cats.length > 0) {
                        c = cats[0];
                    }
                    if (c != null) {
                        c.items.push({id: bus.items[k].id});
                        sig += c.t + k;
                    }
                }
                for each (var c2:Object in cats) {
                    if (c2.items.length > 0) {
                        out.push({t: c2.t, items: c2.items});
                    }
                }
            } catch (err:Error) {
            }
            if (hint == "" && watched == "") {
                hint = shaperHint();
            }
            if (watched == "" && (hint == "" || shaperName == "")) {
                var ch:String = chatShaper();
                if (hint == "" && ch != "") {
                    hint = ch;
                }
            }
            if (sig == recSig) {
                return;
            }
            recSig = sig;
            build(out);
        }

        private var recGuide:Object = null;

        private function build(recSecs:Array):void {
            var cls:String = hint != "" ? hint : "";
            recGuide = recSecs.length > 0 ? {id: "rec", title: "Recommended (2014)", author: "Waystone Games",
                role: MAIN_ROLE[cls] is String ? MAIN_ROLE[cls] : "Gladiator", badge: "Original", sec: recSecs, local: true} : null;
            guides = server.slice(0, MAX_GUIDES);
            if (recGuide != null) {
                guides.push(recGuide);
            }
            if (guide() != null && cur == "") {
                cur = String(guide().id);
            }
            drawn = "";
        }

        private function onMatch(d:Object):void {
            fetching = false;
            linger();
            if (d == null || !(d.guides is Array)) {
                return;
            }
            if (watched != "" && d.shaper is String && String(d.shaper) != hint) {
                retryAt = frames + 30; // the answer for the player watched before: ask for this one
                return;
            }
            fetched = true;
            server = (d.guides as Array).slice(0, MAX_GUIDES);
            pinned = d.pinned is String ? String(d.pinned) : "";
            if (pinLocal != null && pinned != pinLocal) {
                log("[dgshop] pin: server has '" + pinned + "', player picked '" + pinLocal + "'");
            }
            if (d.shaper is String && d.shaper != "") {
                hint = String(d.shaper);
            }
            var keep:Boolean = false;
            for each (var g:Object in server) {
                if (String(g.id) == cur) {
                    keep = true;
                }
            }
            if (!keep) {
                cur = pinned != "" ? pinned : (server.length > 0 ? String(server[0].id) : "rec");
            }
            build(recGuide != null ? recGuide.sec : []);
        }

        // the guide's next buys: after its starting section, items not held and not built past (consumables skipped)
        private function nextBuys(g:Object, held:Object, n:int):Array {
            var out:Array = [];
            var secs:Array = g.sec is Array ? g.sec : [];
            for (var s:int = 0; s < secs.length && out.length < n; s++) { // the starting items too (Decade)
                for each (var it:Object in (secs[s].items is Array ? secs[s].items : [])) {
                    var k:String = key(String(it.id));
                    var x:Object = bus.items[k];
                    if (x == null || (x.t == 3 && s > 0) || held[k] > 0 || out.indexOf(k) >= 0 || bus.row(k) == null) {
                        continue;
                    }
                    if (builtPast(k, held)) {
                        continue;
                    }
                    out.push(k);
                    if (out.length >= n) {
                        break;
                    }
                }
            }
            return out;
        }

        // the player holds something k builds into
        private function builtPast(k:String, held:Object):Boolean {
            for (var h:String in held) {
                if (componentOf(k, h)) {
                    return true;
                }
            }
            return false;
        }

        private function componentOf(k:String, of:String):Boolean {
            var it:Object = bus.items[of];
            if (it == null) {
                return false;
            }
            for each (var f:String in it.frm) {
                if (f == k || componentOf(k, f)) {
                    return true;
                }
            }
            return false;
        }

        // the pinned guide's next buy, for ShopBrowse's Current selection
        private function publishNext(held:Object):void {
            var p:Object = null;
            var pid:String = pinId();
            for each (var g:Object in guides) {
                if (String(g.id) == pid && pid != "") {
                    p = g;
                }
            }
            if (p == null && pinLocal == null && guides.length > 0) {
                p = guides[0]; // only the Shaper's own Recommended (it can't be pinned): its next buy all the same
            }
            var nx:Array = p != null ? nextBuys(p, held, 1) : [];
            var was:Object = bus.next;
            var k:String = nx.length > 0 ? nx[0] : "";
            if ((was == null ? "" : String(was.k)) != k) {
                bus.next = k != "" ? {k: k, author: clip(String(p.author || ""), 20)} : null;
            }
        }

        // the pinned guide, "" with none. The top guide used to stand in for it and read "Pinned" though the server knew
        // of no pin, so the first click on it really unpinned (publishNext still follows the top guide until a pin)
        // a guide's item clicked: select it and show it where it is sold (its tree on Items, or Consumables)
        private function openItem(k:String):void {
            bus.select(k, false);
            var it:Object = bus.items != null ? bus.items[k] : null;
            if (bus.show is Function) {
                bus.show(k);
            }
            clear(tip);
            setTab(it != null && it.t == 3 ? "cons" : "items");
        }

        private function pinId():String {
            if (pinLocal != null) {
                return pinLocal; // the player's own pick this match ("" after Unpin): no top-guide stand-in then
            }
            return pinned;
        }

        private function hsig(h:Object):String {
            var s:String = "";
            for (var k:String in h) {
                s += k + h[k];
            }
            return s;
        }

        private function drawGuides(held:Object):void {
            iconGen++;
            var lh:TextField = view.getChildByName("lh") as TextField;
            lh.text = ((shaperName != "" ? shaperName : displayOf(hint)) + " guides").toUpperCase();
            drawList();
            drawStrip();
            drawBody(held);
            drawInfo();
        }

        private function drawList():void {
            clear(listBody);
            var y:Number = 4;
            var me:String = localName();
            for each (var g:Object in guides) {
                var row:Sprite = new Sprite();
                row.x = 2;
                row.y = y;
                var on:Boolean = String(g.id) == String(guide().id);
                var badges:Array = [];
                if (g.badge is String && g.badge != "") {
                    badges.push([clip(String(g.badge), 16), g.badge == "Original"]);
                } else if (me != "" && String(g.author) == me) {
                    badges.push(["Mine", true]);
                }
                if (String(g.id) == pinId()) {
                    badges.push(["Pinned", true]);
                }
                var bx:Number = 11;
                for each (var b:Array in badges) {
                    var bt:TextField = txt(10.5, b[1] ? 0xBCD8FF : 0xFFE09A);
                    bt.text = String(b[0]);
                    var bw:Number = bt.textWidth + 10;
                    var bs:Sprite = new Sprite();
                    bs.graphics.beginFill(b[1] ? 0x253A52 : 0x4A3D1C);
                    bs.graphics.drawRoundRect(0, 0, bw, 15, 3, 3);
                    bs.graphics.endFill();
                    bt.x = 3;
                    bt.y = -1;
                    bt.width = bw;
                    bs.addChild(bt);
                    bs.x = bx;
                    bs.y = 10;
                    row.addChild(bs);
                    bx += bw + 4;
                }
                var ty:Number = badges.length > 0 ? 28 : 8;
                var t:TextField = txt(14.5, 0xF0E6CC, 136);
                t.text = clip(String(g.title), 48);
                var tw:Number = 136;
                if (!g.local) {
                    // the vote count at the right of the title's first line (as the design); if the title's first word
                    // can't sit beside it, on the badges' line
                    var n:int = voteTotal(g);
                    var vc:Sprite = votes(n);
                    var vw:Number = votesW(vc);
                    vc.x = 147 - vw;
                    var first:TextField = txt(14.5, 0, 0);
                    first.text = t.text.split(" ")[0];
                    if (first.textWidth + 4 > 136 - vw - 4 && badges.length > 0) {
                        vc.y = 9;
                    } else {
                        vc.y = ty + 1;
                        tw = vc.x - 9 - 1;
                    }
                    row.addChild(vc);
                }
                t.width = tw;
                if (t.textWidth > tw - 4) {
                    t.wordWrap = true; // a long title wraps at a word
                    t.multiline = true;
                    t.text = t.text;
                }
                t.height = t.textHeight + 6;
                t.x = 9;
                t.y = ty;
                row.addChild(t);
                var m:TextField = txt(12, DIM, 134);
                m.wordWrap = true;
                m.multiline = true;
                m.text = clip([g.author, roleName(g.role)].filter(function (s:*, ...r):Boolean { return s; }).join(" \u00B7 "), 48);
                m.height = m.textHeight + 6;
                m.x = 9;
                m.y = t.y + t.textHeight + 2;
                row.addChild(m);
                var h:Number = m.y + m.textHeight + 9;
                var gr:Graphics = row.graphics;
                var mx:Matrix = new Matrix();
                mx.createGradientBox(150, h, 0, 0, 0);
                gr.beginGradientFill(GradientType.LINEAR, on ? [0x1F4442, 0x162523] : [0x2A2528, 0x1C191C], [1, 1], [0, 255], mx);
                gr.drawRoundRectComplex(0, 0, 150, h, 0, 4, 0, 4);
                gr.endFill();
                gr.beginFill(on ? TEAL : EDGE);
                gr.drawRect(0, 0, 3, h);
                gr.endFill();
                button(row, guidePick(String(g.id)));
                listBody.addChild(row);
                y += h + 5;
            }
            var note:TextField = txt(12, DIM, 146);
            note.wordWrap = true;
            note.multiline = true;
            note.text = guides.length == 0 ? "No guides for this Shaper yet. Edit guides in Collection \u203A Guides." :
                "Edit guides in Collection \u203A Guides.";
            note.height = note.textHeight + 6;
            note.x = 4;
            note.y = y + 1;
            listBody.addChild(note);
            listMax = Math.max(0, y + note.height + 4 - BODY_H);
            listScroll = Math.min(listScroll, listMax);
            fitRows(listBody, listScroll, BODY_H);
        }

        private function guidePick(id:String):Function {
            return function ():void {
                cur = id;
                bodyScroll = 0;
                drawn = "";
            };
        }

        private static function roleName(r:*):String {
            var s:String = r is String ? String(r) : "";
            return s == "" ? "" : s.charAt(0).toUpperCase() + s.substr(1).toLowerCase();
        }

        // the vote count with its up mark (a shape: the client's font has no arrow glyphs)
        private static function votes(n:int):Sprite {
            var s:Sprite = new Sprite();
            var t:TextField = txt(13, VOTE);
            t.text = String(n);
            t.x = 10;
            t.y = 0;
            t.width = t.textWidth + 6;
            s.addChild(t);
            triangle(s.graphics, 0, 6, 8, true, VOTE);
            return s;
        }

        private static function votesW(s:Sprite):Number {
            return 10 + (s.getChildAt(0) as TextField).textWidth + 2;
        }

        private static function triangle(g:Graphics, x:Number, y:Number, w:Number, up:Boolean, rgb:uint):void {
            g.beginFill(rgb);
            if (up) {
                g.moveTo(x, y + w * 0.8);
                g.lineTo(x + w / 2, y);
                g.lineTo(x + w, y + w * 0.8);
                g.lineTo(x, y + w * 0.8); // closed by hand: the client draws an open fill twice
            } else {
                g.moveTo(x, y);
                g.lineTo(x + w / 2, y + w * 0.8);
                g.lineTo(x + w, y);
                g.lineTo(x, y);
            }
            g.endFill();
        }

        private function drawStrip():void {
            clear(strip);
            var g:Object = guide();
            if (g == null) {
                return;
            }
            var ri:String = ROLE_ICON[String(g.role).toLowerCase()];
            var tx:Number = 192;
            if (ri != null) {
                var ic:Sprite = load("UI/Icons/RolesIcons/textures/" + ri + ".dds", 30);
                ic.x = 192;
                ic.y = 122;
                strip.addChild(ic);
                tx = 232;
            }
            var t:TextField = txt(17, WHITE, 500);
            t.text = clip(String(g.title), 48);
            t.x = tx - 2;
            t.y = 118;
            strip.addChild(t);
            var parts:Array = [];
            for each (var p:* in [g.author, roleName(g.role), when(g.updated), g.desc]) {
                if (p != null && String(p) != "") {
                    parts.push(String(p));
                }
            }
            var m:TextField = txt(12.5, WHITE, 0);
            m.x = tx - 2;
            m.y = 137;
            m.text = parts.join(" \u00B7 ");
            m.text = clipTo(m.text, m, 738 - tx - 6);
            m.width = 738 - tx;
            strip.addChild(m);
        }

        private static const MONTHS:Array = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];

        private static function when(u:*):String {
            var n:Number = Number(u);
            if (!(n > 0)) {
                return "";
            }
            var d:Date = new Date(n * 1000);
            return MONTHS[d.month] + " " + d.fullYear;
        }

        private function drawBody(held:Object):void {
            clear(body);
            upPrices = [];
            var g:Object = guide();
            var bb:Shape = (body.parent as Sprite).getChildByName("bar") as Shape;
            if (g == null) {
                bodyMax = 0;
                drawBodyBar(bb);
                return;
            }
            var y:Number = 8;
            var ups:Array = nextBuys(g, held, 3);
            for (var i:int = 0; i < ups.length; i++) {
                var c:Sprite = upCard(ups[i], i == 0);
                c.x = 8 + i * 181.5;
                c.y = y;
                body.addChild(c);
            }
            if (ups.length > 0) {
                y += 149;
            }
            var nx:String = ups.length > 0 ? ups[0] : "";
            var secs:Array = g.sec is Array ? g.sec : [];
            for (var s:int = 0; s < secs.length && s < MAX_SECTIONS; s++) {
                y = section(secs[s], y, held, nx);
            }
            bodyMax = Math.max(0, y + 4 - BODY_H);
            bodyScroll = Math.min(bodyScroll, bodyMax);
            fitRows(body, bodyScroll, BODY_H);
            drawBodyBar(bb);
        }

        private function drawBodyBar(b:Shape):void {
            var g:Graphics = b.graphics;
            g.clear();
            if (bodyMax <= 0) {
                return;
            }
            var th:Number = Math.max(30, BODY_H * BODY_H / (BODY_H + bodyMax));
            g.beginFill(EDGE, 0.9);
            g.drawRect(BODY_W - 8, 2 + bodyScroll / bodyMax * (BODY_H - 4 - th), 4, th);
            g.endFill();
        }

        // Buy next / Then: 173 x 141, the framed icon, the name, the game's price, the item's first two stats
        private function upCard(k:String, first:Boolean):Sprite {
            var it:Object = bus.items[k];
            var s:Sprite = new MovieClip(); // dynamic: it carries mAssetId
            MovieClip(s).mAssetId = assetOf(k, it); // Amom's Ctrl/Alt-click ping looks for it (no mId: that marks a game row)
            var g:Graphics = s.graphics;
            var m:Matrix = new Matrix();
            m.createGradientBox(173, 141, Math.PI / 2, 0, 0);
            g.beginFill(first ? ACCENT : 0x3A342B); // the 1 px rim, as a fill under the card (see rim)
            g.drawRoundRect(0, 0, 173, 141, 6, 6);
            g.endFill();
            g.beginGradientFill(GradientType.LINEAR, first ? [0x1F4442, 0x141F1E] : [0x221E21, 0x161416], [1, 1], [0, 255], m);
            g.drawRoundRect(1, 1, 171, 139, 5, 5);
            g.endFill();
            if (first) {
                s.filters = [new GlowFilter(ACCENT, 0.27, 10, 10, 1, 2)];
            }
            var ul:TextField = txt(12, first ? ACCENT : LABEL, 173, "center");
            ul.text = first ? "Buy next" : "Then";
            ul.y = 5;
            s.addChild(ul);
            var fr:Sprite = new Sprite();
            fr.x = 61;
            fr.y = 27;
            fr.graphics.beginFill(0);
            fr.graphics.drawRect(0, 0, 52, 52);
            fr.graphics.endFill();
            var ic:Sprite = iconOf(k, 42);
            ic.x = ic.y = 5;
            fr.addChild(ic);
            fr.addChild(crop(A_FRAME, 52, 52));
            var tb:Shape = new Shape();
            tb.graphics.beginFill(TIER_RGB[it.t]);
            tb.graphics.drawRect(5, 44, 42, 3);
            tb.graphics.endFill();
            fr.addChild(tb);
            s.addChild(fr);
            var nm:TextField = txt(14.5, WHITE, 173, "center");
            nm.text = clip(nameOf(k), 22);
            nm.y = 80;
            s.addChild(nm);
            var p:Object = bus.price(k);
            var pr:Sprite = new Sprite();
            pr.y = 100;
            if (p != null && p.p >= 0) {
                var pt:Sprite = priceTag(String(p.p), p.ok, 13);
                pt.x = Math.round((173 - tagW) / 2);
                pr.addChild(pt);
            }
            s.addChild(pr);
            upPrices.push({k: k, pr: pr, p: p != null ? int(p.p) : -1, ok: p != null ? Boolean(p.ok) : false});
            tileButton(s, k, "", 173, 141);
            return s;
        }

        private function refreshUpPrices():void {
            if (bus == null || bus.price == null || upPrices.length == 0) {
                return;
            }
            for each (var u:Object in upPrices) {
                var p:Object = bus.price(String(u.k));
                if (p == null) {
                    continue;
                }
                var np:int = int(p.p);
                var nok:Boolean = Boolean(p.ok);
                if (np == int(u.p) && nok == Boolean(u.ok)) {
                    continue;
                }
                u.p = np;
                u.ok = nok;
                var holder:Sprite = u.pr as Sprite;
                if (holder != null) {
                    clear(holder);
                    if (np >= 0) {
                        var pt:Sprite = priceTag(String(np), nok, 13);
                        pt.x = Math.round((173 - tagW) / 2);
                        holder.addChild(pt);
                    }
                }
            }
        }

        // a section: its title, a line, its items (repeats as xN), its tip
        private function section(sec:Object, y:Number, held:Object, nx:String):Number {
            var h:TextField = txt(15, LABEL, 536);
            h.text = clip(String(sec.t), 40);
            h.x = 6;
            h.y = y - 1;
            body.addChild(h);
            var ln:Shape = new Shape();
            ln.graphics.beginFill(LINE);
            ln.graphics.drawRect(8, y + 23, 536, 1);
            ln.graphics.endFill();
            body.addChild(ln);
            y += 26;
            var list:Array = sec.items is Array ? sec.items : [];
            var x:Number = 8;
            var shown:int = 0;
            for (var i:int = 0; i < list.length && shown < MAX_TILES; i++) {
                var k:String = key(String(list[i].id));
                var n:int = 1;
                while (i + n < list.length && key(String(list[i + n].id)) == k && !list[i + n].note) {
                    n++;
                }
                var note:String = list[i].note ? clip(String(list[i].note), 80) : "";
                var t:Sprite = guideTile(k, n, note, held[k] > 0, k == nx);
                if (x + 48 > 544) {
                    x = 8;
                    y += 53;
                }
                t.x = x;
                t.y = y;
                body.addChild(t);
                x += 53;
                shown++;
                i += n - 1;
            }
            y += 48;
            if (sec.tip is String && sec.tip != "") {
                var tp:TextField = txt(13, WHITE, 536);
                tp.wordWrap = true;
                tp.multiline = true;
                tp.text = clip(String(sec.tip), 160);
                tp.height = tp.textHeight + 6;
                tp.x = 6;
                tp.y = y + 1;
                body.addChild(tp);
                y += tp.textHeight + 4;
            }
            return y + 10;
        }

        private function guideTile(k:String, n:int, note:String, own:Boolean, next:Boolean):Sprite {
            var it:Object = bus.items[k];
            var s:Sprite = new MovieClip(); // dynamic: it carries mAssetId
            MovieClip(s).mAssetId = assetOf(k, it); // Amom's Ctrl/Alt-click ping looks for it (no mId: that marks a game row)
            var g:Graphics = s.graphics;
            if (next) {
                g.beginFill(0xFFE28A);
                g.drawRoundRect(-2, -2, 52, 52, 8, 8);
                g.endFill();
                s.filters = [new GlowFilter(0xFFCF5A, 0.9, 12, 12, 1, 2)];
            }
            g.beginFill(0);
            g.drawRoundRect(0, 0, 48, 48, 6, 6);
            g.endFill();
            if (it == null || bus.row(k) == null) {
                s.alpha = 0.6; // not sold in this mode
                return s;
            }
            var ic:Sprite = iconOf(k, 48);
            s.addChild(ic);
            var bar:Shape = new Shape();
            bar.graphics.beginFill(TIER_RGB[it.t]);
            bar.graphics.drawRect(0, 45, 48, 3);
            bar.graphics.endFill();
            s.addChild(bar);
            if (n > 1) {
                var ct:TextField = txt(12, WHITE);
                ct.text = "\u00D7" + n;
                ct.width = ct.textWidth + 6;
                ct.x = 46 - ct.textWidth - 2;
                ct.y = 31;
                ct.filters = [new GlowFilter(0, 1, 3, 3, 3, 2)];
                s.addChild(ct);
            }
            if (note != "") {
                var d:Shape = new Shape();
                d.graphics.beginFill(0);
                d.graphics.drawCircle(42, 6, 5);
                d.graphics.endFill();
                d.graphics.beginFill(0xFFCC00);
                d.graphics.drawCircle(42, 6, 4);
                d.graphics.endFill();
                s.addChild(d);
            }
            if (own) {
                s.alpha = 0.4;
            }
            tileButton(s, k, note, 48, 48);
            return s;
        }

        // a click selects as the shop's lists do, a double click buys; the hover shows the name and the author's note
        private function tileButton(s:Sprite, k:String, note:String, w:Number, h:Number):void {
            button(s, function ():void { openItem(k); }, function ():void { bus.select(k, true); });
            s.addEventListener(MouseEvent.ROLL_OVER, function (e:MouseEvent):void { showTip(s, k, note, w, h); });
            s.addEventListener(MouseEvent.ROLL_OUT, function (e:MouseEvent):void { clear(tip); });
        }

        private function showTip(s:Sprite, k:String, note:String, sw:Number, sh:Number):void {
            clear(tip);
            var n:TextField = txt(14, WHITE);
            n.text = nameOf(k);
            n.x = 6;
            n.y = 3;
            n.width = n.textWidth + 8;
            tip.addChild(n);
            var w:Number = n.textWidth + 16;
            var h:Number = 24;
            if (note != "") {
                var t:TextField = txt(13, 0xD0D5B4, 220);
                t.wordWrap = true;
                t.multiline = true;
                t.text = note;
                t.height = t.textHeight + 6;
                t.x = 6;
                t.y = 22;
                tip.addChild(t);
                w = Math.max(w, Math.min(232, t.textWidth + 16));
                h = 28 + t.textHeight;
            }
            var g:Graphics = tip.graphics;
            g.beginFill(EDGE);
            g.drawRect(0, 0, w, h);
            g.endFill();
            g.beginFill(0x141214);
            g.drawRect(1, 1, w - 2, h - 2);
            g.endFill();
            var at:Point = globalToLocal(s.localToGlobal(new Point(0, 0)));
            var r:Rectangle = new Rectangle(at.x, at.y, sw, sh);
            tip.x = Math.min(1010 - w, r.x);
            tip.y = r.y - h - 4 < 160 ? r.bottom + 4 : r.y - h - 4;
        }

        // ---- This guide ----

        private function drawInfo():void {
            clear(info);
            var g:Object = guide();
            var spellNames:Array = [], spellY:Number = 0;
            var hd:TextField = txt(15, LABEL);
            hd.text = "This guide";
            hd.x = 764;
            hd.y = 126;
            hd.width = 200;
            info.addChild(hd);
            importBox.visible = true;
            if (g == null) {
                dropSpells();
                return;
            }
            var y:Number = 168;
            var skill:Array = g.skill is Array && g.skill.length == 3 ? g.skill : null;
            var lv:String = g.levels is String && String(g.levels).length == 18 ? String(g.levels) : (skill != null ? levelsFrom(skill) : "");
            if (lv != "") {
                var st:TextField = txt(15, LABEL);
                st.text = "Skill order";
                st.x = SIDE_X;
                st.y = y;
                st.width = st.textWidth + 6;
                info.addChild(st);
                if (skill != null) {
                    var mx:TextField = txt(14, DIM);
                    mx.text = "\u00B7 max " + skill.join(" \u203A ");
                    mx.x = SIDE_X + st.textWidth + 6;
                    mx.y = y + 1;
                    mx.width = 160;
                    info.addChild(mx);
                }
                y += 23;
                for (var i:int = 0; i < 18; i++) {
                    var c:String = lv.charAt(i);
                    var cell:Sprite = new Sprite();
                    cell.x = SIDE_X + (i % 9) * 26.6;
                    cell.y = y + Math.floor(i / 9) * 22;
                    var cg:Graphics = cell.graphics;
                    cg.beginFill(c == "R" ? 0xD4A94A : 0x3A342B);
                    cg.drawRect(0, 0, 25, 20);
                    cg.endFill();
                    cg.beginFill(0x141314);
                    cg.drawRect(1, 1, 23, 18);
                    cg.endFill();
                    var ct:TextField = txt(12.5, c == "R" ? 0xFFCC00 : WHITE, 25, "center");
                    ct.text = c;
                    ct.y = 1;
                    cell.addChild(ct);
                    info.addChild(cell);
                }
                y += 50;
            }
            var spells:Array = g.spells is Array ? g.spells : [];
            if (spells.length > 0) {
                var sp:TextField = txt(15, LABEL);
                sp.text = "Spells";
                sp.x = SIDE_X;
                sp.y = y;
                sp.width = 200;
                info.addChild(sp);
                y += 21;
                for (var j:int = 0; j < spells.length && j < 8; j++) {
                    var nm:String = Str.keep(String(spells[j]), Str.LETTERS);
                    if (nm.indexOf("Spell") == 0 && nm.length > 5) {
                        nm = nm.substr(5); // "Spell_Vanquish" and "Vanquish" are the same spell
                    }
                    if (spellNames.indexOf(nm) < 0) {
                        spellNames.push(nm);
                    }
                }
                spellY = y;
                y += 32;
            }
            placeSpells(spellNames, SIDE_X, spellY);
            var rt:TextField = txt(15, LABEL);
            rt.text = "Rate this guide";
            rt.x = SIDE_X;
            rt.y = y;
            rt.width = 200;
            info.addChild(rt);
            y += 29;
            var local:Boolean = g.local == true;
            var my:int = int(voted[String(g.id)] || 0);
            var up:Sprite = voteButton(true, my == 1);
            up.x = SIDE_X;
            up.y = y + 1;
            info.addChild(up);
            var vn:TextField = txt(20, VOTE);
            vn.text = local ? "-" : String(voteTotal(g));
            vn.x = SIDE_X + 40;
            vn.y = y - 1;
            vn.width = vn.textWidth + 8;
            info.addChild(vn);
            var dn:Sprite = voteButton(false, my == -1);
            dn.x = vn.x + vn.textWidth + 10;
            dn.y = y + 1;
            info.addChild(dn);
            var vl:TextField = txt(14, DIM);
            vl.text = "votes";
            vl.x = dn.x + 42;
            vl.y = y + 5;
            vl.width = 60;
            info.addChild(vl);
            if (local) {
                up.alpha = dn.alpha = 0.45;
            } else {
                button(up, function ():void { vote(1); });
                button(dn, function ():void { vote(-1); });
            }
            y += 41;
            var isPinned:Boolean = String(g.id) == pinId();
            var pb:Sprite = wide(isPinned ? "Pinned" : "Pin", A_TEAL, 116, WHITE);
            pb.x = SIDE_X;
            pb.y = y;
            info.addChild(pb);
            var cb:Sprite = wide("Copy code", A_DARK, 116, LABEL);
            cb.x = SIDE_X + 122;
            cb.y = y;
            info.addChild(cb);
            if (local) {
                pb.alpha = cb.alpha = 0.45;
            } else {
                button(pb, pin);
                button(cb, copyCode);
            }
            importBox.y = y + 46;
        }

        private function voteButton(upward:Boolean, on:Boolean):Sprite {
            var b:Sprite = new Sprite();
            var g:Graphics = b.graphics;
            g.beginFill(EDGE);
            g.drawRoundRect(0, 0, 34, 30, 6, 6);
            g.endFill();
            g.beginFill(on ? 0x2F7F7A : 0x1B181B);
            g.drawRoundRect(1, 1, 32, 28, 5, 5);
            g.endFill();
            var ar:Shape = new Shape(); // the arrow on its own shape, not on the button's fills
            triangle(ar.graphics, 12, upward ? 11 : 12, 10, upward, on ? WHITE : 0xDDD5C5);
            b.addChild(ar);
            return b;
        }

        private function wide(label:String, art:Rectangle, w:Number, rgb:uint):Sprite {
            var b:Sprite = new Sprite();
            b.addChild(slice3(art, 8, w, 38));
            var t:TextField = txt(15, rgb, w, "center");
            t.text = label;
            t.y = 9;
            b.addChild(t);
            return b;
        }

        private var importBox:Sprite = null;

        private function buildImport():void {
            importBox = new Sprite();
            importBox.x = SIDE_X;
            var g:Graphics = importBox.graphics;
            g.beginFill(0x3A342B);
            g.drawRect(0, 0, SIDE_W, 1);
            g.endFill();
            var l:TextField = txt(14, LABEL);
            l.text = "Import a build code";
            l.y = 9;
            l.width = SIDE_W;
            importBox.addChild(l);
            var fa:Shape = slice3(A_FIELD, 7, SIDE_W, 32);
            fa.y = 34;
            importBox.addChild(fa);
            codeField = txt(13, WHITE);
            codeField.type = TextFieldType.INPUT;
            codeField.selectable = true;
            noHit(codeField, false); // the one text that takes clicks
            codeField.maxChars = 600;
            codeField.x = 8;
            codeField.y = 40;
            codeField.width = SIDE_W - 16;
            codeField.height = 20;
            var ph:TextField = txt(13, 0x8B8B89);
            ph.text = "DGB1-...";
            ph.x = 8;
            ph.y = 40;
            ph.width = 100;
            importBox.addChild(ph);
            codeField.addEventListener(Event.CHANGE, function (e:Event):void { ph.visible = codeField.text == ""; });
            codeField.addEventListener(KeyboardEvent.KEY_DOWN, function (e:KeyboardEvent):void {
                e.stopPropagation(); // the HUD's hotkeys don't fire while a code is typed
                if (e.keyCode == 13) {
                    importCode();
                }
            });
            importBox.addChild(codeField);
            var ib:Sprite = wide("Import", A_DARK, SIDE_W, LABEL);
            ib.y = 70;
            button(ib, importCode);
            importBox.addChild(ib);
            statusText = txt(12, DIM, SIDE_W);
            statusText.y = 110;
            importBox.addChild(statusText);
            importBox.y = 410;
            view.addChild(importBox);
            phField = ph;
        }

        private var phField:TextField = null;

        // The server's total, and a vote of ours that it doesn't hold yet
        private function voteTotal(g:Object):int {
            var id:String = String(g.id);
            return int(g.votes) + int(voted[id] || 0) - int(counted[id] || 0);
        }

        private function vote(dir:int):void {
            var g:Object = guide();
            if (g == null || g.local) {
                return;
            }
            var id:String = String(g.id);
            var d:int = int(voted[id] || 0) == dir ? 0 : dir;
            voted[id] = d;
            send("guides.vote", {id: id, dir: d});
            drawn = "";
        }

        // Pin, or Unpin when this guide is the pinned one (the button reads "Pinned"); the pick holds for the match
        private function pin():void {
            var g:Object = guide();
            if (g == null || g.local) {
                return;
            }
            var sh:String = g.shaper is String && g.shaper != "" ? String(g.shaper) : String(matchArgs().shaper || "");
            var id:String = pinId() == String(g.id) ? "" : String(g.id);
            send("guides.pin", {shaper: sh, id: id});
            pinLocal = id;
            pinned = id;
            status(id != "" ? "Pinned." : "Unpinned.");
            log("[dgshop] pin " + (id != "" ? id : "(none)") + " shaper=" + sh);
            drawn = "";
        }

        private var pinLocal:String = null; // the pin the player chose this match, "" for none; null: not chosen

        private function copyCode():void {
            var g:Object = guide();
            if (g != null && !g.local) {
                send("guides.code", {id: String(g.id)});
            }
        }

        private function importCode():void {
            var c:String = Str.trim(codeField.text);
            if (c.indexOf("DGB1-") != 0) {
                status("Build codes start with DGB1-.");
                return;
            }
            send("guides.import", {code: c});
            codeField.text = "";
            phField.visible = true;
            status("Importing...");
        }

        private function status(s:String):void {
            if (statusText != null) {
                statusText.text = s;
            }
        }

        // levels 1-3 one of each, R at 6, 11 and 16, otherwise the highest-priority skill that can rank up (guides.LevelsFrom)
        private static function levelsFrom(skill:Array):String {
            var n:Object = {};
            var out:String = "";
            for (var lv:int = 1; lv <= 18; lv++) {
                if (lv == 6 || lv == 11 || lv == 16) {
                    out += "R";
                    continue;
                }
                if (lv <= 3) {
                    n[skill[lv - 1]] = int(n[skill[lv - 1]]) + 1;
                    out += String(skill[lv - 1]);
                    continue;
                }
                for each (var k:String in skill) {
                    if (int(n[k]) < 5) {
                        n[k] = int(n[k]) + 1;
                        out += String(k);
                        break;
                    }
                }
            }
            return out;
        }

        // ---- the server ----

        private function send(method:String, args:Object):void {
            if (channelUp && channel.call(method, args)) {
                linger();
                return;
            }
            if (pending.length == 0) {
                openedAt = getTimer();
            }
            pending.push([method, args]);
            openChannel();
            linger();
        }

        private function openChannel():void {
            var me:String = channelUp ? "" : localName();
            if (me != "") {
                channelUp = true;
                channel.open(me);
            }
        }

        private function linger():void {
            lingerUntil = getTimer() + LINGER_MS;
        }

        private function again():void {
            if (watched == "" || hint != "") { // a spectator watching nobody has no Shaper to ask for
                send("guides.match", matchArgs());
            }
        }

        private function matchArgs():Object {
            if (watched != "") {
                return hint != "" ? {shaper: hint} : {};
            }
            if (hint == "") {
                hint = shaperHint();
            }
            if (hint == "") {
                hint = chatShaper();
            }
            return hint != "" ? {shaper: hint} : {};
        }

        // the Recommended build the game gave is RecommendedItemBuild_<PlayerClass>: a field naming it, or its asset id
        private function shaperHint():String {
            var rec:Object = shop != null ? shop.mcRecItems : null;
            if (rec == null || rec.Builds == null || rec.Builds.length == 0) {
                return "";
            }
            var b:Object = rec.Builds[0];
            for (var k:String in b) {
                if (b[k] is String) {
                    var m:String = Str.lettersAfter(String(b[k]), "RecommendedItemBuild_");
                    if (m == "") {
                        m = Str.lettersAfter(String(b[k]), "PC_");
                    }
                    if (m.length > 1) {
                        return m;
                    }
                }
            }
            for (var k2:String in b) {
                var v:* = b[k2];
                if (v is Number || v is int || v is uint) {
                    for each (var c:String in CLASSES) {
                        if (fnv1("RecommendedItemBuild_" + c + ".ItemBuild") == uint(v)) {
                            return c;
                        }
                    }
                }
            }
            return "";
        }

        // the Shaper the chat names for the local player (its display name, as chat lines show it)
        private function chatShaper():String {
            try {
                var u:Object = ExternalInterface.call("MaxisChat.GetLocalUser");
                if (u == null || u.m_id == null) {
                    return "";
                }
                var n:* = ExternalInterface.call("MaxisChat.GetShaperNameForPlayerId", u.m_id);
                var s:String = n is String ? stripHtml(String(n)) : "";
                if (s != "") {
                    shaperName = clip(s, 24);
                }
                var c:* = SHAPERS[Str.keep(s.toLowerCase(), Str.LETTERS)];
                return c is String ? String(c) : "";
            } catch (err:Error) {
            }
            return "";
        }

        private function displayOf(cls:String):String {
            if (shaperName != "") {
                return shaperName;
            }
            for (var k:String in SHAPERS) {
                if (SHAPERS[k] == cls) {
                    return k == "kingofmasks" ? "King of Masks" : k.charAt(0).toUpperCase() + k.substr(1);
                }
            }
            return "Shaper";
        }

        private static function fnv1(name:String):uint {
            var h:uint = 0x811C9DC5;
            var s:String = name.toLowerCase();
            for (var i:int = 0; i < s.length; i++) {
                h = mul32(h, 0x01000193);
                h = (h ^ (s.charCodeAt(i) & 0xFF)) >>> 0;
            }
            return h;
        }

        private static function mul32(a:uint, b:uint):uint {
            var lo:Number = a * (b & 0xFFFF);
            var hi:Number = a * (b >>> 16);
            return uint((lo + uint((uint(hi) & 0xFFFF) << 16)) % 4294967296);
        }

        // ---- small parts ----

        private function nameOf(k:String):String {
            var r:Object = bus.row(k);
            if (r != null && r.name is String && r.name != "") {
                return stripHtml(String(r.name));
            }
            var it:Object = bus.items[k];
            return it != null ? String(it.name) : k;
        }

        // the game's asset id for the item, as its rows carry it (what HudInfoPing prices), else our table's
        private function assetOf(k:String, it:Object):String {
            var r:Object = bus.row(k);
            return r != null && r.assetID is String && r.assetID != "" ? String(r.assetID) : String(it.id);
        }

        private function iconOf(k:String, size:Number):Sprite {
            var r:Object = bus.row(k);
            return load(r != null && r.icon is String ? String(r.icon) : "", size);
        }

        private static function load(path:String, size:Number):Sprite {
            return path == "" ? new Sprite() : pooledIcon(path, size);
        }


        // The shop movie leaving the stage (the match ends): stop every frame's work and let go of the pictures, so
        // nothing of the shop lives on in the client after the game.
        private function onGone(e:Event):void {
            removeEventListener(Event.ENTER_FRAME, onFrame);
            releaseIcons();
            dropSpells();
            try {
                channel.close();
            } catch (err:Error) {
            }
            channelUp = false;
            pending = [];
            fetching = false;
            undo = null;
            undoOn = false;
        }

        private function onBack(e:Event):void {
            addEventListener(Event.ENTER_FRAME, onFrame, false, 0, false);
            drawn = ""; // the pooled pictures were let go: draw again
            barDrawn = "";
        }

        private static function releaseIcons():void {
            for each (var list:Array in iconPool) {
                for each (var s:Sprite in list) {
                    try {
                        if (s.numChildren > 0 && s.getChildAt(0) is Loader) {
                            Loader(s.getChildAt(0)).unloadAndStop();
                        }
                    } catch (err:Error) {
                    }
                }
            }
            iconPool = {};
            iconGiven = new Dictionary(true);
        }

        // One Loader per icon and size, used again: a redraw never loads a picture a second time. An icon is free once
        // it is off the stage and wasn't handed out in this draw (iconGen goes up at each draw).
        private static var iconPool:Object = {};
        private static var iconGiven:Dictionary = new Dictionary(true);
        private static var iconGen:int = 0;

        private static function pooledIcon(path:String, size:Number):Sprite {
            var id:String = path + "@" + size;
            var list:Array = iconPool[id] as Array;
            if (list == null) {
                list = iconPool[id] = [];
            }
            for each (var f:Sprite in list) {
                if (f.stage == null && iconGiven[f] !== iconGen) {
                    if (f.parent != null) {
                        f.parent.removeChild(f);
                    }
                    f.x = f.y = 0;
                    iconGiven[f] = iconGen;
                    return f;
                }
            }
            var s:Sprite = new Sprite();
            var ld:Loader = new Loader();
            noHit(ld);
            ld.contentLoaderInfo.addEventListener(Event.COMPLETE, function (e:Event):void {
                fitLoader(ld, size, size, path);
            });
            ld.contentLoaderInfo.addEventListener(IOErrorEvent.IO_ERROR, function (e:Event):void {});
            try {
                ld.load(new URLRequest("img://" + path));
            } catch (err:Error) {
            }
            s.addChild(ld);
            list.push(s);
            iconGiven[s] = iconGen;
            return s;
        }


        // Sizes a loaded picture to w x h. The client can report a picture as loaded while its size still reads 0 (a
        // texture no other screen has loaded yet: the guide's spells, which the shop itself never shows). Setting the
        // width then does nothing and the cell shows the picture's dark top left corner, black. So: scale from the
        // content's own size once it reads, trying again for up to 2 s; a spell picture is 256 x 256 (all 12 in
        // UI_Icons.snap), so it is scaled from that at once.
        public static function fitLoader(ld:Loader, w:Number, h:Number, path:String):void {
            var spell:Boolean = path.indexOf("/Spell_") >= 0;
            if (spell) {
                ld.scaleX = w / SPELL_PX;
                ld.scaleY = h / SPELL_PX;
            }
            var tries:int = 0;
            var fit:Function = function (e:Event = null):Boolean {
                var c:DisplayObject = null;
                try {
                    c = ld.content;
                } catch (err:Error) {
                }
                if (c != null && c.width > 0 && c.height > 0) {
                    ld.scaleX = w / c.width;
                    ld.scaleY = h / c.height;
                    return true;
                }
                return false;
            };
            if (fit()) {
                return;
            }
            var again:Function = function (e:Event):void {
                if (fit() || ++tries > 120) {
                    ld.removeEventListener(Event.ENTER_FRAME, again);
                }
            };
            ld.addEventListener(Event.ENTER_FRAME, again);
        }

        private static const SPELL_PX:Number = 256;

        private static function priceTag(s:String, ok:Boolean, size:Number):Sprite {
            var p:Sprite = new Sprite();
            var fh:Number = Math.round(size * 0.7);
            var f:DisplayObject = vim(fh);
            f.y = Math.round(size * 0.3);
            p.addChild(f);
            var t:TextField = txt(size, ok ? PRICE : RED);
            t.text = s;
            t.x = vimW(fh) + 1;
            t.y = -2;
            t.width = t.textWidth + 6;
            if (ok) {
                t.filters = [PRICE_GLOW]; // never an empty list on a text: that threw in the client
            }
            p.addChild(t);
            tagW = t.x + t.textWidth + 4;
            return p;
        }

        private static var tagW:Number = 0; // the last priceTag's width

        // the shop's own vim flame (the atlas's), h pixels high
        private static function vim(h:Number):DisplayObject {
            return crop(A_VIM, vimW(h), h);
        }

        // its width
        private static function vimW(h:Number):Number {
            return Math.round(h * A_VIM.width / A_VIM.height);
        }

        // ---- the shop's atlas ----
        // One load of the atlas (the copy the setup adds for the HUD first, then the shop's own), kept as BitmapData; a
        // piece of it is a bitmap fill of a Shape, which clips, measures and hit-tests as its own rectangle. Pieces made
        // before the atlas is in are drawn when it comes (a clear rectangle until then, so buttons can be clicked).
        private static const ATLASES:Array = [ATLAS];
        private static var atlasBd:BitmapData = null;
        private static var atlasWait:Array = [];
        private static var atlasTry:int = -1;

        private static function withAtlas(f:Function):void {
            if (atlasBd != null) {
                f(atlasBd);
                return;
            }
            atlasWait.push(f);
            if (atlasTry < 0) {
                loadAtlas(0);
            }
        }

        private static function loadAtlas(i:int):void {
            atlasTry = i;
            if (i >= ATLASES.length) {
                return; // none: the pieces stay clear, the frame's own shapes still draw
            }
            var ld:Loader = new Loader();
            noHit(ld);
            ld.contentLoaderInfo.addEventListener(Event.COMPLETE, function (e:Event):void {
                var bd:BitmapData = null;
                try {
                    var bm:Bitmap = ld.content as Bitmap;
                    if (bm != null) {
                        bd = bm.bitmapData;
                    } else if (ld.width > 0) {
                        bd = new BitmapData(Math.ceil(ld.width), Math.ceil(ld.height), true, 0);
                        bd.draw(ld);
                    }
                } catch (err:Error) {
                    bd = null;
                }
                if (bd == null || bd.width < 64) {
                    loadAtlas(i + 1);
                    return;
                }
                atlasBd = bd;
                var q:Array = atlasWait;
                atlasWait = [];
                for each (var f:Function in q) {
                    try {
                        f(bd);
                    } catch (err2:Error) {
                    }
                }
            });
            ld.contentLoaderInfo.addEventListener(IOErrorEvent.IO_ERROR, function (e:Event):void { loadAtlas(i + 1); });
            try {
                ld.load(new URLRequest("img://" + ATLASES[i]));
            } catch (err:Error) {
                loadAtlas(i + 1);
            }
        }

        // the atlas's rectangle r drawn over w x h
        private static function crop(r:Rectangle, w:Number, h:Number):Shape {
            return pieces([[r, 0, w, h]], w, h);
        }

        // a 3-slice: the ends kept cap pixels wide, the middle stretched
        private static function slice3(r:Rectangle, cap:Number, w:Number, h:Number):Shape {
            return pieces([[new Rectangle(r.x, r.y, cap, r.height), 0, cap, h],
                [new Rectangle(r.x + cap, r.y, r.width - 2 * cap, r.height), cap, Math.max(1, w - 2 * cap), h],
                [new Rectangle(r.x + r.width - cap, r.y, cap, r.height), w - cap, cap, h]], w, h);
        }

        // parts: [atlas rectangle, x, w, h]
        private static function pieces(parts:Array, w:Number, h:Number):Shape {
            var s:Shape = new Shape();
            s.graphics.beginFill(0, 0);
            s.graphics.drawRect(0, 0, w, h);
            s.graphics.endFill();
            withAtlas(function (bd:BitmapData):void {
                var g:Graphics = s.graphics;
                g.clear();
                for each (var p:Array in parts) {
                    var r:Rectangle = p[0];
                    var kx:Number = p[2] / r.width, ky:Number = p[3] / r.height;
                    g.beginBitmapFill(bd, new Matrix(kx, 0, 0, ky, p[1] - r.x * kx, -r.y * ky), false, true);
                    g.drawRect(p[1], 0, p[2], p[3]);
                    g.endFill();
                }
            });
            return s;
        }

        // A list scrolls without a mask (the client hides what lies under a mask, though it takes its clicks): only the
        // parts that fit wholly show, the rest are hidden. The wheel moves one row at a time (rowStop), so at rest the top
        // row always starts at the window's top, and the move is a short slide (slide) in which the rows that leave
        // fade out and the rows that come in fade in, instead of popping.
        private static function fitRows(body:Sprite, scroll:Number, room:Number):void {
            var run:Object = slides[body];
            if (run != null) {
                run.done = true; // a redraw ends a slide where it was going
                delete slides[body];
                body.removeEventListener(Event.ENTER_FRAME, run.step);
                run.restore();
            }
            body.y = -scroll;
            for (var i:int = 0; i < body.numChildren; i++) {
                var c:DisplayObject = body.getChildAt(i);
                var b:Rectangle = c.getBounds(body);
                var fits:Boolean = b.y >= scroll - 0.5 && b.bottom <= scroll + room + 0.5;
                if (c.visible != fits) {
                    c.visible = fits;
                }

            }
        }

        // the next row top past scroll in the wheel's direction (or the list's end); rows are told apart by their tops
        private static function rowStop(body:Sprite, scroll:Number, dir:int, max:Number):Number {
            var run:Object = slides[body];
            if (run != null) {
                scroll = run.to; // a wheel notch during a slide goes on from where the slide ends
            }
            var best:Number = dir > 0 ? max : 0;
            for (var i:int = 0; i < body.numChildren; i++) {
                var c:DisplayObject = body.getChildAt(i);
                var top:Number = Math.round(c.getBounds(body).y) - 4;
                if (dir > 0 && top > scroll + 12 && top < best) { // (12: a row's own small parts aren't a row)
                    best = top;
                } else if (dir < 0 && top < scroll - 12 && top > best) {
                    best = top;
                }
            }
            best = Math.max(0, Math.min(max, best));
            return dir < 0 && best < 16 ? 0 : best; // back at the top: all the way
        }

        private static const SLIDE_MS:int = 140;
        private static var slides:Dictionary = new Dictionary(true);

        // Slides body from scroll a to b over SLIDE_MS. During the slide a row shows faded by how much of it is inside
        // the window (only rows at least half inside show at all, so nothing shows far past the frame); at the end
        // fitRows sets the strict rest state. Time based, so it takes as long at 60 FPS as at 300.
        private static function slide(body:Sprite, a:Number, b:Number, room:Number, after:Function):void {
            var run:Object = slides[body];
            if (run != null) {
                a = -body.y; // retarget from where the list is now
                body.removeEventListener(Event.ENTER_FRAME, run.step);
                run.restore();
                delete slides[body];
            }
            var kids:Array = [];
            for (var i:int = 0; i < body.numChildren; i++) {
                var c:DisplayObject = body.getChildAt(i);
                var r:Rectangle = c.getBounds(body);
                kids.push({c: c, y: r.y, b: r.bottom, a: c.alpha});
            }
            var t0:int = getTimer();
            run = {to: b, done: false};
            run.restore = function ():void { // each row's own alpha (dimmed rows stay dimmed)
                for each (var k0:Object in kids) {
                    if (k0.c.alpha != k0.a) {
                        k0.c.alpha = k0.a;
                    }
                }
            };
            run.step = function (e:Event):void {
                if (run.done) {
                    return;
                }
                var t:Number = Math.min(1, (getTimer() - t0) / SLIDE_MS);
                var at:Number = a + (b - a) * (1 - (1 - t) * (1 - t)); // ease out
                if (t >= 1) {
                    fitRows(body, b, room); // (restores the alphas)
                    if (after != null) {
                        after();
                    }
                    return;
                }
                body.y = -at;
                for each (var k:Object in kids) {
                    var h:Number = Math.max(1, k.b - k.y);
                    var inside:Number = (Math.min(k.b, at + room) - Math.max(k.y, at)) / h;
                    var on:Boolean = inside >= 0.5;
                    if (k.c.visible != on) {
                        k.c.visible = on;
                    }
                    var al:Number = inside >= 0.999 ? 1 : Math.round(Math.max(0, inside * 2 - 1) * 10) / 10;
                    if (on && k.c.alpha != al * k.a) {
                        k.c.alpha = al * k.a;
                    }
                }
                if (after != null) {
                    after();
                }
            };
            slides[body] = run;
            body.addEventListener(Event.ENTER_FRAME, run.step);
            run.step(null);
        }

        private static function isRightButton(e:MouseEvent):Boolean {
            return ("buttonIdx" in e) && int(e["buttonIdx"]) == 1;
        }

        private static function button(s:Sprite, click:Function, dbl:Function = null):void {
            s.buttonMode = true;
            s.mouseChildren = false;
            // Ctrl or Alt + click is the team ping (Amom's HudInfoPing): it must not select or buy
            s.addEventListener(MouseEvent.CLICK, function (e:MouseEvent):void {
                if (!e.ctrlKey && !e.altKey && !isRightButton(e)) {
                    click();
                }
            });
            if (dbl != null) {
                s.doubleClickEnabled = true;
                s.addEventListener(MouseEvent.DOUBLE_CLICK, function (e:MouseEvent):void {
                    if (!e.ctrlKey && !e.altKey && !isRightButton(e)) {
                        dbl();
                    }
                });
                // Single right-click buys immediately, matching double left-click
                s.addEventListener(MouseEvent.MOUSE_DOWN, function (e:MouseEvent):void {
                    if (!e.ctrlKey && !e.altKey && isRightButton(e)) {
                        e.stopPropagation();
                        dbl();
                    }
                });
            }
        }

        private static function clear(s:Sprite):void {
            while (s.numChildren > 0) {
                s.removeChildAt(0);
            }
            s.graphics.clear();
        }

        // Texts, pictures and plain shapes take no clicks. mouseEnabled alone is not enough in the client (the click
        // goes to their parent instead of what lies behind); Scaleform's own switch turns them off. Outside the client
        // the class is missing and mouseEnabled does it.
        private static function noHit(o:InteractiveObject, off:Boolean = true):void {
            o.mouseEnabled = !off;
            try {
                Object(getDefinitionByName("scaleform.gfx.InteractiveObjectEx")).setHitTestDisable(o, off);
            } catch (err:Error) {
            }
        }

        private static function txt(size:Number, rgb:uint, w:Number = 0, align:String = "left"):TextField {
            var t:TextField = new TextField();
            t.embedFonts = true;
            var f:TextFormat = new TextFormat("$Header", size, rgb);
            f.align = align;
            t.defaultTextFormat = f;
            t.selectable = false;
            noHit(t);
            t.height = Math.ceil(size) + 8;
            if (w > 0) {
                t.width = w;
            }
            return t;
        }

        private static function clipTo(s:String, t:TextField, w:Number):String {
            t.text = s;
            if (t.textWidth <= w) {
                return s;
            }
            var n:int = s.length;
            while (n > 1) {
                n--;
                t.text = s.substr(0, n) + "\u2026";
                if (t.textWidth <= w) {
                    break;
                }
            }
            return t.text;
        }

        private static function key(asset:String):String {
            var dot:int = asset.indexOf(".");
            return (dot >= 0 ? asset.substr(0, dot) : asset).toLowerCase();
        }

        private static function digits(s:String):int {
            var d:String = Str.keep(s, Str.DIGITS);
            return d == "" ? -1 : int(d);
        }

        private static function stripHtml(s:String):String {
            return Str.plain(s);
        }

        private static function clip(s:String, n:int):String {
            s = Str.line(s);
            return s.length > n ? s.substr(0, n - 1) + "\u2026" : s;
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

        // 1-64 of A-Z a-z 0-9 _ -, checked by hand (RegionPicker: the game's RegExp gave wrong results in another class)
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

        private static function log(m:String):void {
            trace(m);
            say(m);
        }

        private static function say(s:String):void {
            try {
                ExternalInterface.call("Assert", s.substr(0, 160));
            } catch (err:Error) {
            }
        }
    }
}

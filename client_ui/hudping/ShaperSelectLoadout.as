// Dawngate Reborn - Shaper Select Phase 2 Loadout Code Bar & Native Perks.gfx Loadout Editor Host.
//
// Injected cleanly into UI/Scaleform/Battlegrounds/ShaperSelect.gfx (charID=2004, depth=2004).
//
// Features (active strictly during Phase 2: PhasePerkRole, after Shaper lock-in):
//   1. Native-styled Loadout Code bar ([Paste loadout code...] [COPY] [APPLY]) + [EDIT LOADOUT] button
//      anchored inside the bottom of PhasePerkRole's Loadout box (below mcPerkDescription, cleanly
//      beneath mcPerkDropdown in display order so the native dropdown always opens above it).
//   2. Loads Waystone's ACTUAL UI/Scaleform/Battlegrounds/Perks.gfx directly onto the full-resolution
//      stage, wiring a complete AS3 `ext` bridge into maxis.Perks & PerksLoadoutGrid so players get
//      100% authentic client visuals, drag-and-drop, socketing VFX, page selector tiles, inline page
//      renaming, LoadoutShare Copy/Apply, Will Fit filter, Undo/Redo/Clear/Save, and tooltips.
//   3. Short-lived TCP UI channel (Channel/dgchannel.json -> perk.get / perk.save) that persists
//      immediately to the server, pushes updated PageStats live to the running match host dgsim.dll,
//      refreshes PhasePerkRole immediately, and writes SharedObject "dg_ss_perk_sync" for lobby Perks.gfx.
package {
    import flash.display.DisplayObject;
    import flash.display.DisplayObjectContainer;
    import flash.display.GradientType;
    import flash.display.Graphics;
    import flash.display.Loader;
    import flash.display.MovieClip;
    import flash.display.Sprite;
    import flash.events.Event;
    import flash.events.FocusEvent;
    import flash.events.IOErrorEvent;
    import flash.events.KeyboardEvent;
    import flash.events.MouseEvent;
    import flash.events.ProgressEvent;
    import flash.events.SecurityErrorEvent;
    import flash.external.ExternalInterface;
    import flash.geom.Matrix;
    import flash.geom.Point;
    import flash.net.SharedObject;
    import flash.net.Socket;
    import flash.net.URLLoader;
    import flash.net.URLRequest;
    import flash.system.ApplicationDomain;
    import flash.system.LoaderContext;
    import flash.system.System;
    import flash.text.TextField;
    import flash.text.TextFieldType;
    import flash.text.TextFormat;
    import flash.text.TextFormatAlign;
    import flash.ui.Keyboard;
    import flash.utils.getDefinitionByName;
    import flash.utils.getTimer;

    public class ShaperSelectLoadout extends MovieClip {
        // ---- Static Tables (must match LoadoutShare.as & loadout_code.py bit-for-bit) ----
        private static const PLACEHOLDER:String = "Paste loadout code...";
        private static const B62:String = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz";
        private static const CHANNEL_CFG:String = "Channel/dgchannel.json";
        private static const CHANNEL_MAGIC:String = "dawngate-channel\t1";
        private static const CATALOG_PATH:String = "Channel/dgperks.json";
        private static const SYNC_SO_NAME:String = "dg_ss_perk_sync";
        private static const PERKS_GFX_PATH:String = "Battlegrounds/Perks.gfx";

        private static const LIST_TYPE_PERK:uint = 0;
        private static const LIST_TYPE_HEADER:uint = 1;

        private static const TEX_SOCK_RED:String = "UI/Icons/GemIcons/textures/ui_perks_gemSlot_defense.dds";
        private static const TEX_SOCK_GREEN:String = "UI/Icons/GemIcons/textures/ui_perks_gemSlot_offense.dds";
        private static const TEX_SOCK_BLUE:String = "UI/Icons/GemIcons/textures/ui_perks_gemSlot_utility.dds";
        private static const TEX_SOCK_ANY:String = "UI/Icons/GemIcons/textures/ui_perks_gemSlot_combo.dds";
        private static const TEX_SOCK_RED_MINI:String = "UI/Icons/GemIcons/textures/ui_perks_gemSlot_defense_mini.dds";
        private static const TEX_SOCK_GREEN_MINI:String = "UI/Icons/GemIcons/textures/ui_perks_gemSlot_offense_mini.dds";
        private static const TEX_SOCK_BLUE_MINI:String = "UI/Icons/GemIcons/textures/ui_perks_gemSlot_utility_mini.dds";
        private static const TEX_SOCK_ANY_MINI:String = "UI/Icons/GemIcons/textures/ui_perks_gemSlot_combo_mini.dds";
        private static const TEX_CAT_DEF:String = "UI/Icons/GemIcons/textures/ui_perks_gem_defense.dds";
        private static const TEX_CAT_OFF:String = "UI/Icons/GemIcons/textures/ui_perks_gem_offense.dds";
        private static const TEX_CAT_UTI:String = "UI/Icons/GemIcons/textures/ui_perks_gem_utility.dds";

        private static const SHAPE_IDS:Array = [
            279208843,279208844,279208845,279208846,279208847,279208848,279208849,279208850,
            279208851,279208852,279208853,279208854,279208855,279208856,279208857,279208858,
            279208859,279208860,279208861,279208862,279208863,279208864,279208865,279208866,
            279208867,279208868,279208869,279208870,279208871,279208872,279208873,279208874,
            279208875,279208876,279208877,279208878,279208879,279208880,279208881,279208882,
            279208883,279208884,279208885,279208886,279208888,279739361,279739362,279739363,
            280534860,280534885,280534890,280535106,280535195,280535251,280535464,280535739,
            280536161,280536289,280536446,280536578,280536654,280536693,280540925,281825676,
            281825677,281825678,281825679,287856838,287856839,287856840,287856841,287856842,
            287856843,287856844,287856845,287856846,287856847,287856848,287856849,287856850,
            287856851,287856852,287856853,288445370,291982128,292518941,292526211
        ];
        private static const GEM_IDS:Array = [
            279208832,279208833,279208834,279208835,279208836,279208837,279208838,279208839,
            279739442,280536869,281832550,281832551,281832552,281832553,281832554
        ];

        // Outer inline bar palette (preserved)
        private static const COL_BG_PANEL:uint = 0x0B1518;
        private static const COL_BG_INSET:uint = 0x050A0C;
        private static const COL_BORDER_DIM:uint = 0x3D3423;
        private static const COL_BORDER_MID:uint = 0x7A653A;
        private static const COL_BORDER_GOLD:uint = 0xC8A252;
        private static const COL_BORDER_BRIGHT:uint = 0xE6C372;
        private static const COL_TEXT_MAIN:uint = 0xF2E6CA;
        private static const COL_TEXT_DIM:uint = 0x9C927C;
        private static const COL_TEXT_GOLD:uint = 0xF5D98E;

        // Native Perks.gfx frame dimensions (exact 1366 x 578 active workspace + 36px slim top bar)
        private static const PERKS_W:Number = 1366;
        private static const PERKS_H:Number = 582;
        private static const TOPBAR_H:Number = 36;

        private var shapeIdToIdx:Object = {};
        private var gemIdToIdx:Object = {};
        private var b62DecodeMap:Object = {};

        // Host movie references
        private var ssRoot:DisplayObjectContainer = null;
        private var perkRole:DisplayObjectContainer = null;
        private var fontName:String = "$Body";
        private var initialized:Boolean = false;
        private var initFrames:int = 0;
        private var trimmedDesc:Boolean = false;
        private var wasPhase2:Boolean = false;
        private var lastSelectedPageId:uint = 0;

        // Static catalog & server state
        private var catalogLoaded:Boolean = false;
        private var catalogLoading:Boolean = false;
        private var attrMeta:Object = {};
        private var shapesList:Array = [];
        private var gemsList:Array = [];
        private var shapeById:Object = {};
        private var gemById:Object = {};
        private var nativeShapeCache:Object = {};
        private var nativeGemCache:Object = {};

        private var cfgLoaded:Boolean = false;
        private var cfgLoading:Boolean = false;
        private var cfgHost:String = null;
        private var cfgPort:int = 0;

        private var stateLoaded:Boolean = false;
        private var stateLoading:Boolean = false;
        private var pagesList:Array = [];
        private var pagesById:Object = {};
        private var ownedMap:Object = {};

        // Short-lived TCP request queue
        private var reqQueue:Array = [];
        private var activeReq:Object = null;
        private var activeSock:Socket = null;
        private var sockInbox:String = "";
        private var sockHelloSent:Boolean = false;
        private var sockCallSent:Boolean = false;
        private var sockStartMs:int = 0;
        private var pendingCopyAfterFetch:Boolean = false;
        private var pendingApplyCodeAfterFetch:String = "";
        private var pendingOpenModalAfterFetch:Boolean = false;

        // Inline Phase 2 UI (anchored inside mcPerkRole — untouched!)
        private var inlinePanel:Sprite = null;
        private var inlineInputBg:Sprite = null;
        private var inlineInputTf:TextField = null;
        private var inlinePlaceholder:Boolean = true;
        private var inlineFocused:Boolean = false;
        private var inlineToast:Sprite = null;
        private var inlineToastTf:TextField = null;
        private var inlineToastUntil:int = 0;
        private var inlineBusy:Boolean = false;

        // Native Perks.gfx Full-Resolution Stage Overlay
        private var modalOpen:Boolean = false;
        private var modalHost:Sprite = null;
        private var modalScrim:Sprite = null;
        private var scrimW:Number = -1, scrimH:Number = -1;
        private var modalFrame:Sprite = null;
        private var topBarBg:Sprite = null;
        private var topStatusTf:TextField = null;
        private var topTimerBg:Sprite = null;
        private var topTimerTf:TextField = null;
        private var timerShown:String = "";
        private var topUsePageBtn:Sprite = null;
        private var prevModalClip:Object = null;

        private var perksLoader:Loader = null;
        private var perksLoaded:Boolean = false;
        private var perksLoading:Boolean = false;
        private var perksMovie:DisplayObjectContainer = null;
        private var perksInitWait:int = 0;
        private var perksReady:Boolean = false;
        private var perksTriedAltPath:Boolean = false;
        private var mockExt:Object = null;

        // Unsaved close confirmation overlay (shown only when closing modal with unsaved changes)
        private var closeConfirmOverlay:Sprite = null;
        private var closeConfirmTf:TextField = null;
        private var keySinkTf:TextField = null;
        private var nativeSavePromptOpen:Boolean = false;
        private var sparksHeaderLabel:String = null;
        private var savedChatWin:DisplayObject = null;
        private var savedChatVis:Boolean = true;

        // Live Draft & Drag State for Perks.gfx bridge
        private var editPageIdx:int = 0;
        private var editPageId:uint = 0;
        private var editPageName:String = "";
        private var origPageName:String = "";
        private var draftShapes:Array = []; // [{instId:uint, id:uint, cell:int, rot:int, gems:[{id:uint, s:int}]}]
        private var nextInstId:uint = 1;
        private var undoStack:Array = [];
        private var redoStack:Array = [];
        private var dirty:Boolean = false;
        private var saving:Boolean = false;
        private var willFitOnly:Boolean = false;
        private var pendingSwitchAfterSave:int = -1;

        // ---- The two questions (SelectPrompt): the pinned guide's loadout, and Vanquish for a Hunter ----
        // a Shaper's shown name -> its class, as guides name it (the same list as ShopGuides.SHAPERS)
        private static const SHAPERS:Object = {amarynth: "TidalQueen", ashabel: "Dancer", basko: "Enforcer",
            cerulean: "Warden", desecrator: "Desecrator", dibs: "Dreamer", faris: "Golem", fenmore: "Alpha",
            flin: "HuTank", freia: "Survivor", kahgen: "Raider", kensu: "Savage", kindra: "ShadowAssassin",
            kingofmasks: "KingOfMasks", marah: "Druid", mina: "Doll", moya: "Otter", petrus: "Artificer",
            renzo: "Sculptor", rezen: "Weaver", sakari: "SnowQueen", salous: "Penitent", tess: "SkyCaptain",
            varion: "Gunman", vex: "Creature", viridian: "DeepOne", viyana: "BloodMage", voluc: "WarlockKnight",
            zalgus: "LoreMaster", kel: "Shepherd", lillin: "Planeswalker", mikella: "MerchantPrincess",
            nissa: "HighHuntress", raina: "Guardian", ronan: "Outlaw", zeri: "Artist"};
        private var prompt:SelectPrompt = null;
        private var guideState:int = 0;        // 0 not asked yet, 1 waiting for the server, 2 answer is there, 3 done
        private var guideSince:int = 0;
        private var guideGot:Object = null;
        private var guideTries:int = 0;
        private var vanquishKnown:Boolean = false; // asked in this select
        private var vanquishPref:String = null;    // the server's: "" never answered, "yes", "no"; null: not known, don't ask
        private var roleSaid:int = -1;             // the role the server was told: 1 Hunter, 0 another, -1 none yet
        private var roleTries:int = 0;
        private var pagesFresh:Boolean = false;    // the pages are this select's, not an earlier one's
        private static var savedHere:Object = {};  // page id -> true: saved since the client started
        private var askTicks:int = 0;

        // Active drag state driven by PerksLoadoutGrid
        private var dragKind:String = ""; // "" | "shape" | "gem"
        private var dragShapeId:uint = 0;
        private var dragShapeRot:int = 0;
        private var dragShapeIdx:int = -1;        // index in draftShapes when dragging from grid
        private var dragShapeSaved:Object = null; // original placed shape when dragging from grid
        private var dragGemId:uint = 0;
        private var dragGemSaved:Object = null;   // {shapeInstId, sockIdx, gemId} when dragging from grid

        public function ShaperSelectLoadout() {
            super();
            mouseEnabled = false;
            mouseChildren = true;
            buildStaticTables();
            addEventListener(Event.ENTER_FRAME, onFrame, false, 0, false);
            addEventListener(Event.REMOVED_FROM_STAGE, onRemovedFromStage, false, 0, false);
        }

        private function buildStaticTables():void {
            var i:int;
            for (i = 0; i < SHAPE_IDS.length; i++) shapeIdToIdx[String(SHAPE_IDS[i])] = i;
            for (i = 0; i < GEM_IDS.length; i++) gemIdToIdx[String(GEM_IDS[i])] = i;
            for (i = 0; i < B62.length; i++) b62DecodeMap[B62.charCodeAt(i)] = i;
        }

        private function onRemovedFromStage(e:Event):void {
            removeEventListener(Event.ENTER_FRAME, onFrame);
            removeEventListener(Event.REMOVED_FROM_STAGE, onRemovedFromStage);
            destroyPerksModal();
            closePrompt();
            closeActiveSocket();
            reqQueue = [];
        }

        private function onFrame(e:Event):void {
            if (!initialized) {
                initFrames++;
                if (initFrames < 3) return;
                ssRoot = root as DisplayObjectContainer;
                if (ssRoot == null || stage == null) return;
                var pr:DisplayObjectContainer = getProp(ssRoot, "mcPerkRole") as DisplayObjectContainer;
                if (pr == null) return;
                perkRole = pr;
                initialized = true;
                detectFont();
                loadChannelConfig();
                loadCatalog();
                buildInlinePanel();
                return;
            }

            pollSocket();

            if (inlineToast != null && inlineToast.visible && getTimer() >= inlineToastUntil) {
                inlineToast.visible = false;
            }

            if (perksLoaded && !perksReady && perksMovie != null) {
                perksInitWait++;
                if (perksInitWait >= 2) {
                    finalizePerksMovieInit();
                }
            }

            var inPhase2:Boolean = isPhase2Active();
            if (inPhase2 && !wasPhase2) {
                wasPhase2 = true;
                onEnterPhase2();
            } else if (!inPhase2 && wasPhase2) {
                wasPhase2 = false;
                onLeavePhase2();
            }

            if (inPhase2) {
                ensureInlineAttached();
                var curPid:uint = getSelectedNativePageId();
                if (curPid > 0 && curPid != lastSelectedPageId) {
                    lastSelectedPageId = curPid;
                }
                if (modalOpen) {
                    updateModalTimer();
                    positionModalHost();
                    maintainKeySinkFocus();
                }
                if (++askTicks % 6 == 0) {
                    if (askTicks % 30 == 0) repairNativePages(false);
                    sayRole();
                    if (prompt != null) prompt.fit();
                    else if (!modalOpen) nextQuestion();
                }
            }
        }

        // =====================================================================
        // THE TWO QUESTIONS
        // =====================================================================
        // Six frames apart while nothing is open. The guide's comes first; nothing is asked when the server is silent.
        private function nextQuestion():void {
            if (guideState == 0 && pagesFresh && catalogLoaded) {
                var cls:String = myShaperClass();
                if (cls == "") {
                    if (guideSince == 0) guideSince = getTimer();
                    if (getTimer() - guideSince > 5000) endGuide("no Shaper name");
                    return;
                }
                guideState = 1;
                enqueueChannelCall("guides.pinned", { shaper: cls }, "guides.pinned",
                    function(d:Object):void {
                        guideGot = (d != null) ? d.guide : null;
                        guideState = 2;
                    },
                    function(err:String):void {
                        if (++guideTries < 3 && wasPhase2) guideState = 0; // a lost connection: ask again
                        else endGuide(err);
                    });
                return;
            }
            if (guideState == 2) {
                askGuide();
                return;
            }
            if (guideState == 3 && !vanquishKnown && vanquishPref == "" && hunterPicked()) {
                askVanquish();
            }
        }

        // The match's ability bar asks the server whether to pick Vanquish. A match host that doesn't report roles leaves
        // the server without one, so each change of the picked role is told here (only when the answer needs it).
        private function sayRole():void {
            if (vanquishPref != "yes") return;
            var now:int = hunterPicked() ? 1 : 0;
            if (now == roleSaid) return;
            roleSaid = now;
            enqueueChannelCall("hud.firstspell", { hunter: now == 1 }, "hud.firstspell", null, function(err:String):void {
                if (++roleTries < 4 && now == roleSaid) roleSaid = -1; // not told: again
                say("role not told: " + err);
            });
        }

        // one line per step in the client's log (HudKit.log does the same)
        private function say(line:String):void {
            trace("[dgselect] " + line);
            try { ExternalInterface.call("Assert", ("[dgselect] " + line).substr(0, 200)); } catch (err:Error) {}
        }

        private function endGuide(why:String):void {
            guideState = 3;
            guideGot = null;
            say("guide loadout: " + why);
        }

        private function askGuide():void {
            var g:Object = guideGot;
            var code:String = "", nm:String = "";
            if (g != null) {
                var all:Array = g.loadouts as Array;
                if (all != null && all.length > 0 && all[0] != null) {
                    code = String(all[0].code);
                    nm = (all[0].name != null) ? String(all[0].name) : "";
                } else if (g.loadout is String) {
                    code = String(g.loadout);
                }
                if (nm == "") nm = String(g.title);
            }
            nm = plainName(nm);
            var decoded:Array = (code != "") ? decodeLoadout(code) : null;
            if (decoded == null || nm == "") {
                endGuide(g == null ? "nothing pinned" : "no usable code");
                return;
            }
            var res:Object = filterDecodedForOwned(decoded);
            var shapes:Array = res.shapes as Array;
            if (res.skippedShapes > 0 || res.skippedGems > 0 || shapes.length == 0) {
                endGuide("pieces missing on this account");
                return;
            }
            var want:String = encodeLoadout(wireShapesToCodec(shapes));
            var cur:Object = findPageById(getSelectedNativePageId());
            if (cur != null && encodeLoadout(wireShapesToCodec(cur.shapes as Array)) == want) {
                endGuide("already selected");
                return;
            }
            var target:Object = pageForGuide(nm, want);
            if (target == null) {
                endGuide("no empty page");
                return;
            }
            guideState = 3;
            guideGot = null;
            openPrompt("Use your guide's loadout?", [
                { t: nm, y: 137, s: 31, c: 0xF3EADC },
                { t: statLine(shapes), y: 184, s: 28, c: 0xCFC8BD },
                { t: "You can't change it after you finalize.", y: 238, s: 24.5, c: 0xF0624A }
            ], "", "Use it", "Keep mine", 309, function(yes:Boolean):void {
                if (yes) useGuidePage(target, nm, shapes, want);
            });
        }

        // The page that already holds this loadout, else the guide's own page (same name), else the first empty one.
        // Null when all pages are in use: a page of the player's is never overwritten.
        private function pageForGuide(nm:String, want:String):Object {
            var named:Object = null, empty:Object = null;
            for (var i:int = 0; i < pagesList.length; i++) {
                var p:Object = pagesList[i];
                var sh:Array = p.shapes as Array;
                if (sh == null || sh.length == 0) {
                    if (empty == null || String(p.name) == nm) empty = p;
                } else if (String(p.name) == nm && encodeLoadout(wireShapesToCodec(sh)) == want) {
                    named = p;
                }
            }
            return named != null ? named : empty;
        }

        private function useGuidePage(target:Object, nm:String, shapes:Array, want:String):void {
            var have:Array = target.shapes as Array;
            if (have != null && have.length > 0) { // it is already saved: choosing it is enough
                updateNativePerkRolePage(target, true);
                return;
            }
            showInlineToast("Loading " + nm + "...", 0x162428, COL_BORDER_MID, COL_TEXT_MAIN, 3000);
            savePageToServer(uint(target.id), nm, shapes,
                function(saved:Object):void {
                    say("page " + target.id + " holds " + nm);
                    showInlineToast("Loadout: " + nm, 0x102819, 0x4EA868, 0xC6F7D4, 2600);
                },
                function(err:String):void {
                    showInlineToast("Not loaded: " + err, 0x2B1212, 0xB84646, 0xFFCCCC, 3600);
                });
        }

        private function askVanquish():void {
            vanquishKnown = true;
            openPrompt("Start with Vanquish?", [
                { t: "Hunters need it to clear jungle camps.", x: 147, y: 144, s: 24.5, c: 0xE6DFD4 },
                { t: "We'll pick it as your first spell.", x: 147, y: 179, s: 24.5, c: 0xE6DFD4 },
                { t: "You can change this in Options.", y: 234, s: 24.5, c: 0xE6DFD4 }
            ], SelectPrompt.ART + "vanquish.dds", "Yes", "No, I'll choose", 305, function(yes:Boolean):void {
                vanquishPref = yes ? "yes" : "no";
                enqueueChannelCall("hud.prefs.set", { vanquish: vanquishPref }, "hud.prefs", null,
                    function(err:String):void { say("vanquish not kept: " + err); });
            });
        }

        private function openPrompt(title:String, lines:Array, icon:String, yes:String, no:String, btnY:Number,
                                    answer:Function):void {
            var into:DisplayObjectContainer = (ssRoot != null && ssRoot.parent != null) ? ssRoot.parent : stage;
            if (into == null) return;
            closeNativeDropdown();
            prompt = new SelectPrompt(title, lines, icon, yes, no, btnY, function(a:Boolean):void {
                closePrompt();
                say("answer: " + (a ? "yes" : "no"));
                answer(a);
            }, playInteractEvent);
            try {
                into.addChildAt(prompt, into == stage ? into.numChildren : into.getChildIndex(ssRoot) + 1);
            } catch (err:Error) {
                into.addChild(prompt);
            }
            prompt.fit();
            setNativeModal(prompt);
            say("asked: " + title);
        }

        private function closePrompt():void {
            if (prompt == null) return;
            prompt.close();
            prompt = null;
            setNativeModal(perkRole);
        }

        private function setNativeModal(o:Object):void {
            try {
                var fm:Object = getDefinitionByName("scaleform.gfx.FocusManager");
                if (fm != null && "setModalClip" in fm) fm["setModalClip"](o);
            } catch (err:Error) {}
        }

        private function closeNativeDropdown():void {
            try {
                var dd:Object = getProp(perkRole, "mcPerkDropdown");
                if (dd != null && dd["isOpen"]()) dd["close"]();
            } catch (err:Error) {}
        }

        // "+8 Power   +8 Armor", from the same sums the loadout box shows
        private function statLine(shapes:Array):String {
            var out:Array = [];
            var stats:Array = computeSummaryArrays(shapes).stats as Array;
            for (var i:int = 0; stats != null && i < stats.length; i++) out.push(noTags(String(stats[i])));
            return out.join("    ");
        }

        private function noTags(s:String):String {
            var out:String = "", inTag:Boolean = false;
            for (var i:int = 0; i < s.length; i++) {
                var c:String = s.charAt(i);
                if (c == "<") inTag = true;
                else if (c == ">") inTag = false;
                else if (!inTag) out += c;
            }
            return out;
        }

        // what the server keeps of a page's name: printable ASCII, 32 characters at most
        private function plainName(s:String):String {
            var out:String = "";
            for (var i:int = 0; i < s.length && out.length < 32; i++) {
                var c:Number = s.charCodeAt(i);
                if (c >= 32 && c <= 126) out += s.charAt(i);
            }
            return trimEdges(out);
        }

        // The class name of our own Shaper ("WarlockKnight"), from the folder of the portrait in our own row.
        private function myShaperClass():String {
            var me:String = getLocalPersonaName().toLowerCase();
            if (me == "") return "";
            for (var i:int = 0; i < 10; i++) {
                var row:Object = getProp(ssRoot, (i < 5 ? "mcBlueRow" : "mcRedRow") + (i % 5));
                var tf:TextField = getProp(row, "mcName") as TextField;
                if (tf == null || trimEdges(tf.text).toLowerCase() != me) continue;
                var tip:Object = getProp(getProp(row, "mcShaper"), "data"); // the icon's hover text: the Shaper's name
                var k:String;
                if (tip is String) {
                    var plain:String = "";
                    for (var j:int = 0; j < String(tip).length; j++) {
                        k = String(tip).charAt(j).toLowerCase();
                        if (k >= "a" && k <= "z") plain += k;
                    }
                    if (SHAPERS.hasOwnProperty(plain)) return String(SHAPERS[plain]);
                }
                var url:String = iconUrl(getProp(row, "mcShaper")).split("\\").join("/");
                var at:int = url.toLowerCase().indexOf("heroes/");
                if (at < 0) return "";
                var c:String = url.substr(at + 7);
                c = c.substr(0, c.indexOf("/")).toLowerCase();
                for (k in SHAPERS) {
                    if (String(SHAPERS[k]).toLowerCase() == c) return String(SHAPERS[k]);
                }
                return "";
            }
            return "";
        }

        private function iconUrl(o:Object):String {
            var v:Object = getProp(o, "url");
            if (v == null || String(v) == "") v = getProp(o, "Resource");
            if ((v == null || String(v) == "") && getProp(o, "mcIcon") != null) return iconUrl(getProp(o, "mcIcon"));
            return v != null ? String(v) : "";
        }

        private function hunterPicked():Boolean {
            for (var i:int = 0; i < 4; i++) {
                var tab:DisplayObject = getProp(perkRole, "mcRoleTab" + i) as DisplayObject;
                if (tab == null || !tab.visible) continue;
                var t:TextField = getProp(perkRole, "mcRoleTitle" + i) as TextField;
                return (t != null && t.text.toLowerCase().indexOf("hunter") >= 0) ||
                       iconUrl(getProp(perkRole, "mcRole" + i)).toLowerCase().indexOf("jungler") >= 0;
            }
            return false;
        }

        private function isPhase2Active():Boolean {
            if (perkRole == null || stage == null) return false;
            try {
                if (!perkRole.visible || perkRole.alpha < 0.05) return false;
                var spec:DisplayObject = getProp(ssRoot, "mcSpectatorPhaseContainer") as DisplayObject;
                if (spec != null && spec.visible) return false;
                return true;
            } catch (err:Error) {}
            return false;
        }

        private function onEnterPhase2():void {
            trimNativePerkDescription();
            ensureInlineAttached();
            lastSelectedPageId = getSelectedNativePageId();
            guideState = 0;
            guideSince = 0;
            guideTries = 0;
            guideGot = null;
            vanquishKnown = false;
            vanquishPref = null;
            roleSaid = -1;
            roleTries = 0;
            pagesFresh = false;
            fetchServerState(true); // the pages may have changed since the last select
            enqueueChannelCall("hud.prefs", {}, "hud.prefs", function(d:Object):void {
                vanquishPref = (d != null && d.vanquish is String) ? String(d.vanquish) : null; // an older server has none
            }, null);
        }

        // The game fills this step's pages from its own list, which it read at login: a page saved since then comes back
        // in the next Shaper select as an empty "Page 2", though the server and the match have it. So such a page gets
        // the server's name and description again.
        private function repairNativePages(all:Boolean):void {
            if (!pagesFresh || !catalogLoaded) return;
            var pd:Object = getProp(perkRole, "PerkData");
            if (pd == null) pd = getProp(perkRole, "mPerkData");
            if (pd == null) return;
            for (var i:int = 0; i < int(pd.length); i++) {
                var p:Object = pd[i] != null ? pagesById[String(uint(pd[i]["id"]))] : null;
                if (p == null || p.shapes == null || p.shapes.length == 0) continue;
                var desc:String = pd[i]["desc"] != null ? trimEdges(String(pd[i]["desc"])) : "";
                if (desc == "" || (all && savedHere[String(uint(p.id))])) {
                    updateNativePerkRolePage(p, false);
                }
            }
        }

        private function onLeavePhase2():void {
            destroyPerksModal();
            closePrompt();
            if (inlineFocused && stage != null && stage.focus == inlineInputTf) {
                stage.focus = null;
            }
            closeActiveSocket();
            reqQueue = [];
        }

        private function detectFont():void {
            try {
                var tf:TextField = getProp(perkRole, "mcPerkTitle") as TextField;
                if (tf != null) {
                    var fmt:TextFormat = tf.defaultTextFormat;
                    if (fmt != null && fmt.font != null && fmt.font.length > 0) {
                        fontName = fmt.font;
                    }
                }
            } catch (err:Error) {}
        }

        // =====================================================================
        // INLINE PHASE 2 PANEL (anchored neatly inside mcPerkRole's Loadout box)
        // =====================================================================
        private function trimNativePerkDescription():void {
            if (trimmedDesc || perkRole == null) return;
            trimmedDesc = true;
            var trimPx:Number = 81;
            try {
                var descTf:TextField = getProp(perkRole, "mcPerkDescription") as TextField;
                if (descTf != null && descTf.height > 150) {
                    descTf.height = descTf.height - trimPx;
                }
                var sb:Object = getProp(perkRole, "mcStatsScrollBar");
                if (sb != null && sb is DisplayObject) {
                    var sbDo:DisplayObject = DisplayObject(sb);
                    if ("setSize" in sb && sbDo.height > 120) {
                        sb["setSize"](sbDo.width, sbDo.height - trimPx);
                    } else if (sbDo.height > 120) {
                        sbDo.height = sbDo.height - trimPx;
                    }
                }
                refreshNativeScrollBar();
            } catch (err:Error) {}
        }

        private function refreshNativeScrollBar():void {
            try {
                var descTf:TextField = getProp(perkRole, "mcPerkDescription") as TextField;
                var sb:Object = getProp(perkRole, "mcStatsScrollBar");
                if (descTf != null && sb != null) {
                    descTf.scrollV = 1;
                    if ("setScrollProperties" in sb) {
                        sb["setScrollProperties"](1, 1, descTf.maxScrollV);
                    }
                    if ("position" in sb) sb["position"] = 1;
                    if (sb is DisplayObject) {
                        DisplayObject(sb).visible = (descTf.maxScrollV > 1);
                    }
                }
            } catch (err:Error) {}
        }

        private function buildInlinePanel():void {
            inlinePanel = new Sprite();
            inlinePanel.x = 16;
            inlinePanel.y = 260;
            inlinePanel.mouseEnabled = true;
            inlinePanel.mouseChildren = true;

            var pw:Number = 270;

            var rowBg:Sprite = new Sprite();
            drawPanel(rowBg.graphics, pw, 24, COL_BG_PANEL, 0.95, COL_BORDER_MID);
            inlinePanel.addChild(rowBg);

            inlineInputBg = new Sprite();
            inlineInputBg.x = 3;
            inlineInputBg.y = 2;
            inlineInputBg.mouseEnabled = false;
            drawPanel(inlineInputBg.graphics, 168, 20, COL_BG_INSET, 0.98, COL_BORDER_DIM);
            inlinePanel.addChild(inlineInputBg);

            inlineInputTf = new TextField();
            inlineInputTf.type = TextFieldType.INPUT;
            inlineInputTf.x = 7;
            inlineInputTf.y = 3;
            inlineInputTf.width = 160;
            inlineInputTf.height = 18;
            inlineInputTf.multiline = false;
            inlineInputTf.wordWrap = false;
            inlineInputTf.maxChars = 160;
            inlineInputTf.embedFonts = true;
            inlineInputTf.selectable = true;
            setInlinePlaceholder(true);
            inlineInputTf.addEventListener(FocusEvent.FOCUS_IN, onInlineFocusIn, false, 0, false);
            inlineInputTf.addEventListener(FocusEvent.FOCUS_OUT, onInlineFocusOut, false, 0, false);
            inlineInputTf.addEventListener(KeyboardEvent.KEY_DOWN, onInlineKeyDown, false, 0, false);
            inlineInputTf.addEventListener(MouseEvent.MOUSE_DOWN, stopProp, false, 0, false);
            inlinePanel.addChild(inlineInputTf);

            var cBtn:Sprite = makeButton("COPY", 174, 2, 44, 20, 0x16292D, 0x223E44, 0x0F1C1F, 0x8C7444, COL_TEXT_MAIN, 10);
            cBtn.addEventListener(MouseEvent.CLICK, onInlineCopyClick, false, 0, false);
            inlinePanel.addChild(cBtn);

            var aBtn:Sprite = makeButton("APPLY", 221, 2, 46, 20, 0x332712, 0x4A391B, 0x20180B, COL_BORDER_GOLD, 0xFFF4D4, 10);
            aBtn.addEventListener(MouseEvent.CLICK, onInlineApplyClick, false, 0, false);
            inlinePanel.addChild(aBtn);

            var editBtn:Sprite = makeFinalizeButton("Edit your loadout", 0, 30, pw, 32);
            editBtn.addEventListener(MouseEvent.CLICK, onEditLoadoutClick, false, 0, false);
            inlinePanel.addChild(editBtn);

            inlineToast = new Sprite();
            inlineToast.x = 0;
            inlineToast.y = -22;
            inlineToast.mouseEnabled = false;
            inlineToast.mouseChildren = false;
            inlineToast.visible = false;
            inlineToastTf = new TextField();
            inlineToastTf.x = 5;
            inlineToastTf.y = 2;
            inlineToastTf.width = pw - 10;
            inlineToastTf.height = 17;
            inlineToastTf.selectable = false;
            inlineToastTf.mouseEnabled = false;
            inlineToastTf.embedFonts = true;
            inlineToast.addChild(inlineToastTf);
            inlinePanel.addChild(inlineToast);
        }

        private function ensureInlineAttached():void {
            if (inlinePanel == null || perkRole == null) return;
            try {
                if (inlinePanel.parent != perkRole) {
                    var dd:DisplayObject = getProp(perkRole, "mcPerkDropdown") as DisplayObject;
                    if (dd != null && dd.parent == perkRole) {
                        perkRole.addChildAt(inlinePanel, perkRole.getChildIndex(dd));
                    } else {
                        perkRole.addChild(inlinePanel);
                    }
                }
            } catch (err:Error) {}
        }

        private function setInlinePlaceholder(ph:Boolean):void {
            inlinePlaceholder = ph;
            var fmt:TextFormat = new TextFormat(fontName, 10, ph ? 0x7A7362 : COL_TEXT_MAIN, false);
            fmt.align = TextFormatAlign.LEFT;
            inlineInputTf.defaultTextFormat = fmt;
            if (ph) inlineInputTf.text = PLACEHOLDER;
            inlineInputTf.setTextFormat(fmt);
        }

        private function onInlineFocusIn(e:FocusEvent):void {
            inlineFocused = true;
            drawPanel(inlineInputBg.graphics, 168, 20, COL_BG_INSET, 0.98, COL_BORDER_GOLD);
            if (inlinePlaceholder) {
                inlineInputTf.text = "";
                setInlinePlaceholder(false);
            } else if (inlineInputTf.text.length > 0) {
                inlineInputTf.setSelection(0, inlineInputTf.text.length);
            }
        }

        private function onInlineFocusOut(e:FocusEvent):void {
            inlineFocused = false;
            drawPanel(inlineInputBg.graphics, 168, 20, COL_BG_INSET, 0.98, COL_BORDER_DIM);
            if (trimAll(inlineInputTf.text).length == 0) {
                setInlinePlaceholder(true);
            }
        }

        private function onInlineKeyDown(e:KeyboardEvent):void {
            if (e.keyCode == Keyboard.ENTER) {
                e.stopImmediatePropagation();
                doInlineApply();
            } else if (e.keyCode == Keyboard.ESCAPE) {
                e.stopImmediatePropagation();
                if (stage != null) stage.focus = null;
            }
        }

        private function showInlineToast(msg:String, bg:uint, border:uint, textCol:uint, durMs:int = 2600):void {
            if (inlineToast == null || inlineToastTf == null) return;
            drawPanel(inlineToast.graphics, 270, 20, bg, 0.96, border);
            var fmt:TextFormat = new TextFormat(fontName, 10, textCol, true);
            fmt.align = TextFormatAlign.CENTER;
            inlineToastTf.defaultTextFormat = fmt;
            inlineToastTf.text = msg;
            inlineToastTf.setTextFormat(fmt);
            inlineToast.visible = true;
            inlineToastUntil = getTimer() + durMs;
        }

        private function onInlineCopyClick(e:MouseEvent):void {
            e.stopImmediatePropagation();
            if (!stateLoaded) {
                pendingCopyAfterFetch = true;
                showInlineToast("Loading loadout data...", 0x162428, COL_BORDER_MID, COL_TEXT_MAIN, 2000);
                fetchServerState(true);
                return;
            }
            doInlineCopy();
        }

        private function doInlineCopy():void {
            var pid:uint = getSelectedNativePageId();
            var pg:Object = findPageById(pid);
            if (pg == null) {
                showInlineToast("No active loadout page found", 0x2B1212, 0xAA4444, 0xFFBBBB);
                return;
            }
            var shapes:Array = wireShapesToCodec(pg.shapes as Array);
            var code:String = encodeLoadout(shapes);
            try { System.setClipboard(code); } catch (err:Error) {}
            var nGems:int = countTotalGems(pg.shapes as Array);
            showInlineToast("Copied! (" + shapes.length + " stones, " + nGems + " sparks)", 0x102819, 0x4EA868, 0xC6F7D4);
        }

        private function onInlineApplyClick(e:MouseEvent):void {
            e.stopImmediatePropagation();
            doInlineApply();
        }

        private function doInlineApply():void {
            if (inlineBusy) return;
            if (inlinePlaceholder) {
                showInlineToast("Paste a loadout code first", 0x2E2410, 0xB89342, 0xF8E4B0);
                return;
            }
            var raw:String = trimAll(inlineInputTf.text);
            if (raw.length == 0) {
                showInlineToast("Paste a loadout code first", 0x2E2410, 0xB89342, 0xF8E4B0);
                return;
            }
            var decoded:Array = decodeLoadout(raw);
            if (decoded == null) {
                showInlineToast("Invalid loadout code", 0x2B1212, 0xB84646, 0xFFCCCC);
                return;
            }
            if (!stateLoaded || !catalogLoaded) {
                pendingApplyCodeAfterFetch = raw;
                showInlineToast("Syncing account inventory...", 0x162428, COL_BORDER_MID, COL_TEXT_MAIN, 2000);
                fetchServerState(true);
                return;
            }
            applyDecodedToActivePage(decoded);
        }

        private function applyDecodedToActivePage(decoded:Array):void {
            var pid:uint = getSelectedNativePageId();
            var pg:Object = findPageById(pid);
            if (pg == null) {
                showInlineToast("No active loadout page found", 0x2B1212, 0xB84646, 0xFFCCCC);
                return;
            }
            var res:Object = filterDecodedForOwned(decoded);
            var wireShapes:Array = res.shapes as Array;
            inlineBusy = true;
            showInlineToast("Applying & saving...", 0x162428, COL_BORDER_GOLD, COL_TEXT_GOLD, 3000);
            savePageToServer(uint(pg.id), String(pg.name), wireShapes,
                function(savedPage:Object):void {
                    inlineBusy = false;
                    setInlinePlaceholder(true);
                    if (stage != null && stage.focus == inlineInputTf) stage.focus = null;
                    var msg:String = "Applied! (" + res.placedShapes + " stones, " + res.placedGems + " sparks)";
                    if (res.placedShapes > 0) {
                        playUISound("Play_UI_PL_Place_Shape_Medium");
                        playUISound("Play_UI_PL_Shape_Complete");
                    }
                    if (res.skippedShapes > 0 || res.skippedGems > 0) {
                        msg = "Applied " + res.placedShapes + "s/" + res.placedGems + "g (unowned skipped)";
                        showInlineToast(msg, 0x2E2410, 0xC89E44, 0xFFE9B5, 3200);
                    } else {
                        showInlineToast(msg, 0x102819, 0x4EA868, 0xC6F7D4, 2800);
                    }
                },
                function(errMsg:String):void {
                    inlineBusy = false;
                    showInlineToast("Save failed: " + errMsg, 0x2B1212, 0xB84646, 0xFFCCCC, 3200);
                }
            );
        }

        private function onEditLoadoutClick(e:MouseEvent):void {
            e.stopImmediatePropagation();
            if (!catalogLoaded) {
                showInlineToast("Loading Spiritstone catalog...", 0x162428, COL_BORDER_MID, COL_TEXT_MAIN, 2000);
                loadCatalog();
                pendingOpenModalAfterFetch = true;
                return;
            }
            if (!stateLoaded) {
                pendingOpenModalAfterFetch = true;
                showInlineToast("Loading your loadouts...", 0x162428, COL_BORDER_MID, COL_TEXT_MAIN, 2000);
                fetchServerState(true);
                return;
            }
            openPerksModal();
        }

        // =====================================================================
        // NATIVE PhasePerkRole INTEGRATION
        // =====================================================================
        private function getSelectedNativePageId():uint {
            try {
                var pd:Object = getProp(perkRole, "PerkData");
                if (pd == null) pd = getProp(perkRole, "mPerkData");
                var dd:Object = getProp(perkRole, "mcPerkDropdown");
                var idx:int = (dd != null && "selectedIndex" in dd) ? int(dd["selectedIndex"]) : 0;
                if (pd != null && idx >= 0 && idx < int(pd.length) && pd[idx] != null) {
                    return uint(pd[idx]["id"]);
                }
                if (pd != null && int(pd.length) > 0 && pd[0] != null) {
                    return uint(pd[0]["id"]);
                }
            } catch (err:Error) {}
            if (pagesList.length > 0) return uint(pagesList[0].id);
            return 0;
        }

        private function updateNativePerkRolePage(savedPage:Object, selectIt:Boolean):void {
            if (perkRole == null || savedPage == null) return;
            var pid:uint = uint(savedPage.id);
            var label:String = String(savedPage.name);
            var descHtml:String = formatPageDescHtml(savedPage.shapes as Array);
            try {
                var pd:Object = getProp(perkRole, "PerkData");
                if (pd == null) pd = getProp(perkRole, "mPerkData");
                var dd:Object = getProp(perkRole, "mcPerkDropdown");
                var matchIdx:int = -1;
                var i:int;
                if (pd != null) {
                    var n:int = int(pd.length);
                    for (i = 0; i < n; i++) {
                        if (pd[i] != null && uint(pd[i]["id"]) == pid) {
                            pd[i]["label"] = label;
                            pd[i]["desc"] = descHtml;
                            matchIdx = i;
                            break;
                        }
                    }
                }
                if (dd != null) {
                    var dp:Object = getProp(dd, "dataProvider");
                    if (dp != null && dp != pd && "length" in dp) {
                        var dn:int = int(dp.length);
                        for (i = 0; i < dn; i++) {
                            var row:Object = ("requestItemAt" in dp) ? dp["requestItemAt"](i) : dp[i];
                            if (row != null && uint(row["id"]) == pid) {
                                row["label"] = label;
                                row["desc"] = descHtml;
                                if (matchIdx < 0) matchIdx = i;
                                break;
                            }
                        }
                    }
                    if (selectIt && matchIdx >= 0) {
                        dd["selectedIndex"] = matchIdx;
                    }
                    if ("invalidateData" in dd) dd["invalidateData"]();
                    if ("invalidateSelectedIndex" in dd) dd["invalidateSelectedIndex"]();
                    if ("validateNow" in dd) dd["validateNow"]();
                }
                var curIdx:int = (dd != null && "selectedIndex" in dd) ? int(dd["selectedIndex"]) : matchIdx;
                if (selectIt || curIdx == matchIdx) {
                    lastSelectedPageId = pid;
                    var tTf:TextField = getProp(perkRole, "mcPerkTitle") as TextField;
                    if (tTf != null) tTf.htmlText = escapeHtml(label);
                    var dTf:TextField = getProp(perkRole, "mcPerkDescription") as TextField;
                    if (dTf != null) dTf.htmlText = descHtml;
                    refreshNativeScrollBar();
                    try {
                        ExternalInterface.call("ShaperSelect.OnPerkSelected", pid);
                    } catch (eiErr:Error) {}
                }
            } catch (err:Error) {}
        }

        // =====================================================================
        // NATIVE Perks.gfx FULL-RESOLUTION OVERLAY HOST
        // =====================================================================
        private function openPerksModal():void {
            if (modalOpen || !catalogLoaded || !stateLoaded || pagesList.length == 0 || stage == null) return;
            modalOpen = true;

            if (modalHost == null) {
                buildModalHost();
            }

            // Attach inside ssRoot.parent right above ssRoot so Battlegrounds' native tooltip layer renders ON TOP!
            try {
                if (ssRoot != null && ssRoot.parent != null) {
                    var pCont:DisplayObjectContainer = ssRoot.parent;
                    var ssIdx:int = pCont.getChildIndex(ssRoot);
                    if (modalHost.parent != pCont) pCont.addChildAt(modalHost, Math.min(ssIdx + 1, pCont.numChildren));
                    else pCont.setChildIndex(modalHost, Math.min(ssIdx + 1, pCont.numChildren - 1));
                } else if (modalHost.parent != stage) {
                    stage.addChild(modalHost);
                } else {
                    stage.setChildIndex(modalHost, stage.numChildren - 1);
                }
            } catch (stErr:Error) {
                try {
                    if (modalHost.parent != stage) stage.addChild(modalHost);
                    else stage.setChildIndex(modalHost, stage.numChildren - 1);
                } catch (stErr2:Error) {
                    if (modalHost.parent != this) addChild(modalHost);
                }
            }
            modalHost.visible = true;
            nativeSavePromptOpen = false;
            hideCloseConfirm();
            setShaperSelectChatHidden(true);

            try {
                var fmCls:Object = getDefinitionByName("scaleform.gfx.FocusManager");
                if (fmCls != null) {
                    prevModalClip = ("getModalClip" in fmCls) ? fmCls["getModalClip"]() : perkRole;
                    if ("setModalClip" in fmCls) fmCls["setModalClip"](modalHost);
                }
            } catch (fmErr:Error) {}

            stage.addEventListener(KeyboardEvent.KEY_DOWN, onModalKeyDown, true, 1000, false);
            stage.addEventListener(KeyboardEvent.KEY_DOWN, onModalKeyDown, false, 1000, false);
            try {
                var ieCls:Object = getDefinitionByName("scaleform.clik.events.InputEvent");
                var ieType:String = String(ieCls["INPUT"]);
                stage.addEventListener(ieType, onModalClikInput, true, 1000, false);
                stage.addEventListener(ieType, onModalClikInput, false, 1000, false);
                modalHost.addEventListener(ieType, onModalClikInput, false, 1000, false);
                if (perksMovie != null) perksMovie.addEventListener(ieType, onModalClikInput, false, 1000, false);
            } catch (ieErr:Error) {}
            focusModalForKeys();

            var activePid:uint = getSelectedNativePageId();
            var idx:int = 0;
            for (var i:int = 0; i < pagesList.length; i++) {
                if (uint(pagesList[i].id) == activePid) { idx = i; break; }
            }
            editPageIdx = idx;

            updateModalTimer();
            positionModalHost();

            if (perksReady && perksMovie != null) {
                willFitOnly = false;
                try {
                    var cb0:Object = getProp(perksMovie, "Cb0");
                    if (cb0 != null && "selected" in cb0) cb0["selected"] = false;
                } catch (cbErr:Error) {}
                syncAllToPerksMovie(idx);
                setTopStatus("Edit any loadout page, rename it, and click Save to apply it to this match.", 0xB5A89A);
            } else if (!perksLoading) {
                setTopStatus("Loading native Loadouts UI...", 0xF0C97A);
                loadNativePerksMovie(PERKS_GFX_PATH);
            }
        }

        private function requestClosePerksModal():void {
            if (!modalOpen) return;
            if (dirty && !saving) {
                showCloseConfirm();
                return;
            }
            closePerksModal();
        }

        private function closePerksModal():void {
            if (!modalOpen) return;
            modalOpen = false;
            nativeSavePromptOpen = false;
            flushPerksTooltips();
            hideCloseConfirm();
            setShaperSelectChatHidden(false);
            // Clear focus BEFORE hiding modalHost so Scaleform fires Focus_Lost -> DecTextHandleCount cleanly
            try {
                var fhCls:Object = getDefinitionByName("scaleform.clik.managers.FocusHandler");
                if (fhCls != null) {
                    var fh:Object = fhCls["getInstance"]();
                    if (fh != null) fh["setFocus"](null);
                }
            } catch (fhErr:Error) {}
            if (stage != null) {
                stage.removeEventListener(KeyboardEvent.KEY_DOWN, onModalKeyDown, true);
                stage.removeEventListener(KeyboardEvent.KEY_DOWN, onModalKeyDown, false);
                try {
                    var ieCls2:Object = getDefinitionByName("scaleform.clik.events.InputEvent");
                    var ieType2:String = String(ieCls2["INPUT"]);
                    stage.removeEventListener(ieType2, onModalClikInput, true);
                    stage.removeEventListener(ieType2, onModalClikInput, false);
                } catch (ieErr2:Error) {}
                stage.focus = null;
            }
            if (modalHost != null) modalHost.visible = false;
            try {
                var fmCls:Object = getDefinitionByName("scaleform.gfx.FocusManager");
                if (fmCls != null && "setModalClip" in fmCls) {
                    var target:Object = (perkRole != null && perkRole.visible) ? perkRole : prevModalClip;
                    fmCls["setModalClip"](target);
                }
            } catch (fmErr:Error) {}
            prevModalClip = null;
        }

        private function destroyPerksModal():void {
            closePerksModal();
            flushPerksTooltips();
            if (perksMovie != null) {
                try {
                    if ("OnHide" in perksMovie) perksMovie["OnHide"]();
                } catch (hErr:Error) {}
                perksMovie = null;
            }
            if (perksLoader != null) {
                try {
                    perksLoader.contentLoaderInfo.removeEventListener(Event.COMPLETE, onPerksMovieLoaded);
                    perksLoader.contentLoaderInfo.removeEventListener(IOErrorEvent.IO_ERROR, onPerksMovieErr);
                    if (perksLoader.parent != null) perksLoader.parent.removeChild(perksLoader);
                    perksLoader.unload();
                } catch (uErr:Error) {}
                perksLoader = null;
            }
            perksLoaded = false;
            perksLoading = false;
            perksReady = false;
            perksInitWait = 0;
            perksTriedAltPath = false;
            if (modalHost != null && modalHost.parent != null) {
                try { modalHost.parent.removeChild(modalHost); } catch (rErr:Error) {}
            }
            modalHost = null;
        }

        private function buildModalHost():void {
            modalHost = new Sprite();
            modalHost.mouseEnabled = true;
            modalHost.mouseChildren = true;
            modalHost.tabEnabled = true;
            modalHost.focusRect = false;
            modalHost.addEventListener(MouseEvent.MOUSE_UP, onModalMouseUp, false, -10, false);

            modalScrim = new Sprite();
            scrimW = scrimH = -1;
            modalScrim.mouseEnabled = true;
            modalScrim.addEventListener(MouseEvent.MOUSE_DOWN, stopProp, false, 0, false);
            modalScrim.addEventListener(MouseEvent.CLICK, stopProp, false, 0, false);
            modalHost.addChild(modalScrim);

            modalFrame = new Sprite();
            modalFrame.mouseEnabled = true;
            modalFrame.mouseChildren = true;
            modalHost.addChild(modalFrame);

            // Solid obsidian frame behind Perks.gfx (1366 x (36 + 582))
            var totalH:Number = TOPBAR_H + PERKS_H;
            var g:Graphics = modalFrame.graphics;
            g.lineStyle(1.5, 0x4A4038, 0.95);
            g.beginFill(0x0B0A0A, 0.98);
            g.drawRect(-2, -2, PERKS_W + 4, totalH + 4);
            g.endFill();

            // Slim native-toned top bar (y=0..34) for timer, status, Use Page, and Close
            topBarBg = new Sprite();
            drawPanel(topBarBg.graphics, PERKS_W, TOPBAR_H - 2, 0x141211, 0.98, 0x352E29);
            modalFrame.addChild(topBarBg);

            modalFrame.addChild(makeLabel("LOADOUTS", 14, 7, 118, 22, 15, 0xE8DCCE, true, TextFormatAlign.LEFT));

            topStatusTf = makeLabel("", 134, 9, 758, 20, 12, 0xB5A89A, false, TextFormatAlign.LEFT);
            modalFrame.addChild(topStatusTf);

            topUsePageBtn = makeButton("SELECT PAGE FOR MATCH", 908, 5, 196, 24, 0x1D2E20, 0x2B4630, 0x121D14, 0x5A9C64, 0xD8FAD9, 11, false);
            topUsePageBtn.visible = false;
            topUsePageBtn.addEventListener(MouseEvent.CLICK, function(ev:MouseEvent):void {
                ev.stopImmediatePropagation();
                selectCurrentSavedPageForMatch();
            }, false, 0, false);
            modalFrame.addChild(topUsePageBtn);

            topTimerBg = new Sprite();
            topTimerBg.x = 1116;
            topTimerBg.y = 5;
            modalFrame.addChild(topTimerBg);
            timerShown = "";
            topTimerTf = makeLabel("--s", 1116, 8, 90, 20, 13, 0xF0C97A, true, TextFormatAlign.CENTER);
            modalFrame.addChild(topTimerTf);

            var closeBtn:Sprite = makeButton("CLOSE", 1216, 5, 140, 24, 0x2B1614, 0x4D221A, 0x1E0E0C, 0x994433, 0xE8DCCE, 11.5, true);
            closeBtn.addEventListener(MouseEvent.CLICK, function(ev:MouseEvent):void {
                ev.stopImmediatePropagation();
                requestClosePerksModal();
            }, false, 0, false);
            modalFrame.addChild(closeBtn);

            buildCloseConfirmDialog();

            // 2x2 near-invisible onstage INPUT TextField so Dawngate.exe's cFlashUI::IncTextHandleCount()
            // activates and forwards VK_ESCAPE cleanly to Scaleform without opening the Escape settings menu.
            keySinkTf = new TextField();
            keySinkTf.type = TextFieldType.INPUT;
            keySinkTf.x = 2;
            keySinkTf.y = 2;
            keySinkTf.width = 2;
            keySinkTf.height = 2;
            keySinkTf.alpha = 0.01;
            keySinkTf.visible = true;
            keySinkTf.selectable = true;
            keySinkTf.tabEnabled = true;
            keySinkTf.mouseEnabled = false;
            keySinkTf.maxChars = 1;
            keySinkTf.addEventListener(KeyboardEvent.KEY_DOWN, onModalKeyDown, false, 1000, false);
            keySinkTf.addEventListener(Event.CHANGE, function(ev:Event):void {
                if (keySinkTf != null && keySinkTf.text.length > 0) keySinkTf.text = "";
            }, false, 0, false);
            modalHost.addChild(keySinkTf);
        }

        private function positionModalHost():void {
            if (modalHost == null || modalScrim == null || modalFrame == null || stage == null) return;
            var sw:Number = stage.stageWidth > 0 ? stage.stageWidth : 1366;
            var sh:Number = stage.stageHeight > 0 ? stage.stageHeight : 768;

            var tl:Point = new Point(0, 0);
            var br:Point = new Point(sw, sh);
            if (modalHost.parent != null && modalHost.parent != stage) {
                tl = modalHost.parent.globalToLocal(tl);
                br = modalHost.parent.globalToLocal(br);
            }
            var lw:Number = br.x - tl.x;
            var lh:Number = br.y - tl.y;
            if (lw < 400) lw = sw;
            if (lh < 300) lh = sh;

            modalScrim.x = tl.x;
            modalScrim.y = tl.y;
            if (lw != scrimW || lh != scrimH) { // asked every frame, drawn for a new size only
                scrimW = lw;
                scrimH = lh;
                modalScrim.graphics.clear();
                modalScrim.graphics.beginFill(0x000000, 0.84);
                modalScrim.graphics.drawRect(0, 0, lw, lh);
                modalScrim.graphics.endFill();
            }

            var totalH:Number = TOPBAR_H + PERKS_H;
            var s:Number = Math.min((lw - 24) / PERKS_W, (lh - 24) / totalH);
            if (s > 1.35) s = 1.35;
            if (s < 0.50) s = 0.50;
            // Snap close to 1.0 when native 1366x768+ for razor-sharp 1:1 pixels
            if (s > 0.97 && s < 1.03 && lw >= PERKS_W + 8 && lh >= totalH + 8) s = 1.0;

            modalFrame.scaleX = s;
            modalFrame.scaleY = s;
            modalFrame.x = Math.round(tl.x + (lw - PERKS_W * s) * 0.5);
            modalFrame.y = Math.round(tl.y + (lh - totalH * s) * 0.5);
        }

        private function updateModalTimer():void {
            if (topTimerTf == null || ssRoot == null) return;
            var txt:String = "";
            try {
                var tObj:TextField = getProp(ssRoot, "mcTime") as TextField;
                if (tObj != null) txt = trimAll(tObj.text);
            } catch (err:Error) {}
            if (txt.length == 0) txt = "--";
            if (txt == timerShown) return; // once a second, not every frame
            timerShown = txt;
            var secs:int = parseInt(txt, 10);
            var urgent:Boolean = (!isNaN(secs) && secs <= 10 && secs > 0);
            drawPanel(topTimerBg.graphics, 90, 24, urgent ? 0x3D120D : 0x171412, 0.96, urgent ? 0xE64622 : 0x5E5248);
            var fmt:TextFormat = new TextFormat("$Body", 13, urgent ? 0xFF9988 : 0xF0C97A, true);
            fmt.align = TextFormatAlign.CENTER;
            topTimerTf.defaultTextFormat = fmt;
            topTimerTf.text = txt + "s";
            topTimerTf.setTextFormat(fmt);
        }

        private function setTopStatus(msg:String, col:uint):void {
            if (topStatusTf == null) return;
            var fmt:TextFormat = new TextFormat("$Body", 12, col, false);
            topStatusTf.defaultTextFormat = fmt;
            topStatusTf.text = msg;
            topStatusTf.setTextFormat(fmt);
        }

        private function updateUsePageButton():void {
            if (topUsePageBtn == null) return;
            var activePid:uint = getSelectedNativePageId();
            topUsePageBtn.visible = (!dirty && !saving && editPageId > 0 && editPageId != activePid);
        }

        private function selectCurrentSavedPageForMatch():void {
            if (editPageIdx < 0 || editPageIdx >= pagesList.length) return;
            var pg:Object = pagesList[editPageIdx];
            updateNativePerkRolePage(pg, true);
            updateUsePageButton();
            setTopStatus("Selected \"" + String(pg.name) + "\" as your active Shaper Select loadout.", 0x76E698);
        }

        private function buildCloseConfirmDialog():void {
            closeConfirmOverlay = new Sprite();
            closeConfirmOverlay.visible = false;
            var totalH:Number = TOPBAR_H + PERKS_H;
            closeConfirmOverlay.graphics.beginFill(0x000000, 0.72);
            closeConfirmOverlay.graphics.drawRect(0, 0, PERKS_W, totalH);
            closeConfirmOverlay.graphics.endFill();
            closeConfirmOverlay.addEventListener(MouseEvent.MOUSE_DOWN, stopProp, false, 0, false);
            closeConfirmOverlay.addEventListener(MouseEvent.CLICK, stopProp, false, 0, false);

            var dw:Number = 430;
            var dh:Number = 160;
            var box:Sprite = new Sprite();
            box.x = Math.round((PERKS_W - dw) * 0.5);
            box.y = Math.round((totalH - dh) * 0.5);
            drawPanel(box.graphics, dw, dh, 0x12100F, 0.99, 0x6A5C50);
            closeConfirmOverlay.addChild(box);

            var hdr:Sprite = new Sprite();
            drawPanel(hdr.graphics, dw, 30, 0x201C1A, 0.99, 0x4A4038);
            box.addChild(hdr);
            box.addChild(makeLabel("LOADOUT CHANGED", 14, 7, dw - 28, 20, 13, 0xE8DCCE, true, TextFormatAlign.LEFT));

            closeConfirmTf = makeLabel("", 18, 44, dw - 36, 58, 12, 0xE8DCCE, false, TextFormatAlign.LEFT);
            closeConfirmTf.wordWrap = true;
            closeConfirmTf.multiline = true;
            box.addChild(closeConfirmTf);

            var bSave:Sprite = makeButton("SAVE & CLOSE", 20, 114, 124, 28, 0x332712, 0x4A391B, 0x20180B, 0xC8A252, 0xFFF4D4, 11.5, false);
            bSave.addEventListener(MouseEvent.CLICK, function(ev:MouseEvent):void {
                ev.stopImmediatePropagation();
                hideCloseConfirm();
                saveCurrentDraftToServer(true);
            }, false, 0, false);
            box.addChild(bSave);

            var bDisc:Sprite = makeButton("DISCARD", 154, 114, 122, 28, 0x8F2E16, 0xB83D1D, 0x6A200E, 0xE0603C, 0xFFFFFF, 11.5, true);
            bDisc.addEventListener(MouseEvent.CLICK, function(ev:MouseEvent):void {
                ev.stopImmediatePropagation();
                hideCloseConfirm();
                dirty = false;
                closePerksModal();
            }, false, 0, false);
            box.addChild(bDisc);

            var bCanc:Sprite = makeButton("CANCEL", 286, 114, 124, 28, 0x1B1817, 0x2F2927, 0x120F0E, 0x453C36, 0xB5A89A, 11.5, true);
            bCanc.addEventListener(MouseEvent.CLICK, function(ev:MouseEvent):void {
                ev.stopImmediatePropagation();
                hideCloseConfirm();
                focusModalForKeys();
            }, false, 0, false);
            box.addChild(bCanc);

            modalFrame.addChild(closeConfirmOverlay);
        }

        private function showCloseConfirm():void {
            if (closeConfirmOverlay == null) return;
            flushPerksTooltips();
            closeConfirmTf.text = "You have unsaved changes on \"" + editPageName + "\". Save before returning to Shaper Select?";
            modalFrame.setChildIndex(closeConfirmOverlay, modalFrame.numChildren - 1);
            closeConfirmOverlay.visible = true;
            focusModalForKeys();
        }

        private function hideCloseConfirm():void {
            if (closeConfirmOverlay != null) closeConfirmOverlay.visible = false;
        }

        private var lastEscMs:int = -1000;

        private function flushPerksTooltips():void {
            try {
                if (perksMovie != null) {
                    var g:Object = getProp(perksMovie, "mcPerksGrid");
                    var sc:DisplayObjectContainer = (g != null) ? (getProp(g, "mcShapesContainer") as DisplayObjectContainer) : null;
                    if (sc != null) {
                        for (var i:int = 0; i < sc.numChildren; i++) {
                            var ch:Object = sc.getChildAt(i);
                            if (ch != null && "CloseTooltip" in ch) ch["CloseTooltip"]();
                        }
                    }
                }
            } catch (ttErr:Error) {}
            try {
                var cmn:Object = getDefinitionByName("maxis.constants.Common");
                if (cmn != null && "GetContainer" in cmn) {
                    var cont:Object = cmn["GetContainer"]();
                    if (cont != null && "FlushAllTooltipsInGroup" in cont) {
                        cont["FlushAllTooltipsInGroup"]("Perks");
                    }
                }
            } catch (flErr:Error) {}
        }

        private function resetGridRenderAlphas():void {
            try {
                if (perksMovie == null) return;
                var g:Object = getProp(perksMovie, "mcPerksGrid");
                var sc:DisplayObjectContainer = (g != null) ? (getProp(g, "mcShapesContainer") as DisplayObjectContainer) : null;
                if (sc != null) {
                    for (var i:int = 0; i < sc.numChildren; i++) {
                        var ch:DisplayObject = sc.getChildAt(i);
                        if (ch != null && ch.alpha < 0.99) ch.alpha = 1.0;
                    }
                }
            } catch (aErr:Error) {}
        }

        private function onModalMouseUp(e:MouseEvent):void {
            if (!modalOpen || dragKind != "") return;
            maintainKeySinkFocus();
        }

        private function setShaperSelectChatHidden(hide:Boolean):void {
            try {
                if (hide) {
                    if (savedChatWin == null) {
                        var cmCls:Object = getDefinitionByName("maxis.chat.manager.ChatManager");
                        if (cmCls != null) {
                            var cm:Object = cmCls["GetChatManager"]();
                            if (cm != null) {
                                var cw:DisplayObject = getProp(cm, "shaperSelectChatWindow") as DisplayObject;
                                if (cw != null) {
                                    savedChatWin = cw;
                                    savedChatVis = cw.visible;
                                }
                            }
                        }
                    }
                    if (savedChatWin != null) savedChatWin.visible = false;
                } else {
                    if (savedChatWin != null) {
                        savedChatWin.visible = savedChatVis;
                        savedChatWin = null;
                    }
                }
            } catch (err:Error) {}
        }

        private function focusModalForKeys():void {
            if (!modalOpen || modalHost == null || stage == null) return;
            if (keySinkTf != null) {
                try {
                    var fhCls:Object = getDefinitionByName("scaleform.clik.managers.FocusHandler");
                    if (fhCls != null) {
                        var fh:Object = fhCls["getInstance"]();
                        if (fh != null) fh["setFocus"](keySinkTf);
                    }
                } catch (fhErr:Error) {}
                try {
                    var fmCls:Object = getDefinitionByName("scaleform.gfx.FocusManager");
                    if (fmCls != null && "setFocus" in fmCls) fmCls["setFocus"](keySinkTf, 0);
                } catch (fmErr:Error) {}
                try {
                    stage.focus = keySinkTf;
                } catch (ksErr:Error) {}
            }
        }

        private function maintainKeySinkFocus():void {
            if (!modalOpen || stage == null || keySinkTf == null) return;
            if (dragKind != "" || nativeSavePromptOpen) return;
            var cur:Object = stage.focus;
            if (cur == keySinkTf) return;
            // Don't steal focus while the user is actively typing in a visible INPUT TextField (page rename or code paste)
            if (cur is TextField && TextField(cur).type == TextFieldType.INPUT && cur != keySinkTf) {
                return;
            }
            focusModalForKeys();
        }

        private function handleEscape():Boolean {
            if (!modalOpen || nativeSavePromptOpen) return false;
            if (getTimer() - lastEscMs < 200) return true;
            if (closeConfirmOverlay != null && closeConfirmOverlay.visible) {
                lastEscMs = getTimer();
                playInteractEvent(4);
                hideCloseConfirm();
                focusModalForKeys();
                return true;
            }
            if (dragKind != "") return false;
            if (stage != null && stage.focus is TextField && stage.focus != keySinkTf) {
                lastEscMs = getTimer();
                return false;
            }
            lastEscMs = getTimer();
            if (dirty && !saving) {
                playInteractEvent(2);
                showCloseConfirm();
            } else {
                playInteractEvent(4);
                closePerksModal();
            }
            return true;
        }

        private function onModalKeyDown(e:KeyboardEvent):void {
            if (e.keyCode == Keyboard.ESCAPE && handleEscape()) e.stopImmediatePropagation();
        }

        private function onModalClikInput(e:Event):void {
            try {
                var d:Object = e["details"];
                if (d != null && String(d["value"]) == "keyDown" &&
                    (int(d["code"]) == Keyboard.ESCAPE || String(d["navEquivalent"]) == "escape") &&
                    handleEscape()) {
                    e.stopImmediatePropagation();
                }
            } catch (err:Error) {}
        }

        private function playInteractEvent(evId:int):void {
            try {
                ExternalInterface.call("Global.OnInteractEvent", evId);
            } catch (err:Error) {}
        }

        private function playUISound(evtName:String):void {
            if (evtName == null || evtName.length == 0) return;
            try {
                ExternalInterface.call("Global.PlaySound", "UI", evtName);
            } catch (err:Error) {}
        }

        private function shapePlaceSound(sd:Object):String {
            if (sd != null && sd.cells is Array) {
                var n:int = (sd.cells as Array).length;
                if (n <= 2) return "Play_UI_PL_Place_Shape_Small";
                if (n >= 6) return "Play_UI_PL_Place_Shape_Large";
            }
            return "Play_UI_PL_Place_Shape_Medium";
        }

        // =====================================================================
        // LOADING & WIRING REAL Battlegrounds/Perks.gfx
        // =====================================================================
        private function loadNativePerksMovie(url:String):void {
            perksLoading = true;
            perksLoaded = false;
            perksReady = false;
            perksInitWait = 0;

            perksLoader = new Loader();
            perksLoader.x = 0;
            perksLoader.y = TOPBAR_H;
            perksLoader.contentLoaderInfo.addEventListener(Event.COMPLETE, onPerksMovieLoaded, false, 0, false);
            perksLoader.contentLoaderInfo.addEventListener(IOErrorEvent.IO_ERROR, onPerksMovieErr, false, 0, false);
            modalFrame.addChildAt(perksLoader, modalFrame.getChildIndex(closeConfirmOverlay));

            try {
                var ctx:LoaderContext = new LoaderContext(false, ApplicationDomain.currentDomain);
                perksLoader.load(new URLRequest(url), ctx);
            } catch (err:Error) {
                perksLoading = false;
                setTopStatus("Failed to load Perks.gfx: " + err.message, 0xFF8888);
            }
        }

        private function onPerksMovieErr(e:IOErrorEvent):void {
            if (!perksTriedAltPath) {
                perksTriedAltPath = true;
                try {
                    perksLoader.contentLoaderInfo.removeEventListener(Event.COMPLETE, onPerksMovieLoaded);
                    perksLoader.contentLoaderInfo.removeEventListener(IOErrorEvent.IO_ERROR, onPerksMovieErr);
                    if (perksLoader.parent != null) perksLoader.parent.removeChild(perksLoader);
                } catch (rErr:Error) {}
                perksLoader = null;
                loadNativePerksMovie("Perks.gfx");
                return;
            }
            perksLoading = false;
            setTopStatus("Could not load Perks.gfx (" + e.text + ")", 0xFF8888);
        }

        private function onPerksMovieLoaded(e:Event):void {
            perksLoading = false;
            perksLoaded = true;
            perksInitWait = 0;
            perksMovie = perksLoader.content as DisplayObjectContainer;
        }

        private function finalizePerksMovieInit():void {
            if (perksMovie == null) return;
            perksReady = true;
            try {
                mockExt = buildMockExt();
                perksMovie["ext"] = mockExt;

                // Provide expected checkbox data before OnShow() reads mcCb1.data.label
                var cb1:Object = getProp(perksMovie, "Cb1");
                if (cb1 != null) cb1["data"] = { id: 2, label: "" };
                var cb0:Object = getProp(perksMovie, "Cb0");
                if (cb0 != null) {
                    cb0["data"] = { id: 1, label: "Will Fit" };
                    if ("label" in cb0) cb0["label"] = "Will Fit";
                }

                if ("OnShow" in perksMovie) {
                    perksMovie["OnShow"]();
                }

                // Hide lobby-only Crafting Mode, debug buttons, store/page purchase buttons, and outer bg
                hideChildProp(perksMovie, "mcCb1");
                hideChildProp(perksMovie, "mcStoreLabel");
                hideChildProp(perksMovie, "mcDebugGrid");
                hideChildProp(perksMovie, "mcDebugTooltips");
                hideChildProp(perksMovie, "mcBackground");
                if ("SetShowLibPurchase" in perksMovie) perksMovie["SetShowLibPurchase"](true);
                if ("SetPagePurchaseEnabled" in perksMovie) perksMovie["SetPagePurchaseEnabled"](false);
                if ("SetLoadoutNameLength" in perksMovie) perksMovie["SetLoadoutNameLength"](32);

                try {
                    var ieCls3:Object = getDefinitionByName("scaleform.clik.events.InputEvent");
                    perksMovie.addEventListener(String(ieCls3["INPUT"]), onModalClikInput, false, 1000, false);
                } catch (ieErr3:Error) {}

                syncAllToPerksMovie(editPageIdx);
                focusModalForKeys();
                setTopStatus("Edit any loadout page, rename it, and click Save to apply it to this match.", 0xB5A89A);
            } catch (err:Error) {
                setTopStatus("Perks UI init error: " + err.message, 0xFF8888);
            }
        }

        private function hideChildProp(obj:Object, name:String):void {
            try {
                var d:DisplayObject = getProp(obj, name) as DisplayObject;
                if (d != null) d.visible = false;
            } catch (err:Error) {}
        }

        // =====================================================================
        // AS3 `ext` BRIDGE FOR REAL maxis.Perks & PerksLoadoutGrid
        // =====================================================================
        private function buildMockExt():Object {
            return {
                isShaperSelect: true,
                GetLiveStatsByInstanceId: extGetLiveStatsByInstanceId,
                SetEnableEscape: extSetEnableEscape,
                OnStartShapeDragFromLib: extOnStartShapeDragFromLib,
                OnStartShapeDragFromGrid: extOnStartShapeDragFromGrid,
                OnRotateDragShape: extOnRotateDragShape,
                OnDropDragShape: extOnDropDragShape,
                OnStartGemDragFromLib: extOnStartGemDragFromLib,
                OnStartGemDragFromGrid: extOnStartGemDragFromGrid,
                OnDropDragGem: extOnDropDragGem,
                RemoveShapeFromGrid: extRemoveShapeFromGrid,
                RemoveGemFromGrid: extRemoveGemFromGrid,
                AutoPlaceLibShape: extAutoPlaceLibShape,
                AutoPlaceLibGem: extAutoPlaceLibGem,
                OnSaveLoadout: extOnSaveLoadout,
                OnUndoLoadoutChanges: extOnUndoLoadoutChanges,
                OnRedoLoadoutChanges: extOnRedoLoadoutChanges,
                OnClearLoadout: extOnClearLoadout,
                IsLoadoutModified: extIsLoadoutModified,
                OnSelectLoadout: extOnSelectLoadout,
                OnChangeLoadoutName: extOnChangeLoadoutName,
                OnSubmitLoadoutName: extOnSubmitLoadoutName,
                OnCancelLoadoutNameChange: extOnCancelLoadoutNameChange,
                OnFiltersChanged: extOnFiltersChanged,
                OnPurchaseShapeOrGem: extNoOp,
                OnStoreModeClicked: extNoOp,
                OnSearchInput: extNoOp
            };
        }

        private function extNoOp(...rest):void {}
        private function extSetEnableEscape(en:Boolean):void {
            nativeSavePromptOpen = !en;
        }

        private function getSparksHeaderLabel():String {
            if (sparksHeaderLabel != null) return sparksHeaderLabel;
            sparksHeaderLabel = "Sparks";
            try {
                var tr:Object = ExternalInterface.call("Global.ForceTranslateString", "^loadoutsUI!0x00000011");
                if (tr != null) {
                    var s:String = String(tr);
                    if (s.length > 0 && s.charAt(0) != "^") sparksHeaderLabel = s;
                }
            } catch (err:Error) {}
            return sparksHeaderLabel;
        }

        private function extGetLiveStatsByInstanceId(instId:uint):Array {
            var sh:Object = findDraftByInstId(instId);
            if (sh == null) return null;
            var sd:Object = shapeById[String(uint(sh.id))];
            if (sd == null) return null;
            var ns:Object = getNativeShapeObj(sd);
            var out:Array = [];
            if (isShapeComplete(sh)) {
                out.push({
                    label: String(sd.name),
                    labelColor: 0xFFFFFF,
                    stats: ns.stats,
                    passives: ns.passives
                });
            } else {
                out.push({
                    label: String(sd.name),
                    labelColor: 0xFFFFFF,
                    inactive: { stats: ns.stats, passives: ns.passives }
                });
            }
            var gs:Array = sh.gems as Array;
            if (gs != null && gs.length > 0) {
                var gemRes:Object = computeSummaryArrays([{ id: 0, cell: 0, rot: 0, gems: gs }]);
                var gStats:Array = gemRes.stats as Array;
                if (gStats != null && gStats.length > 0) {
                    out.push({
                        label: getSparksHeaderLabel(),
                        labelColor: 0xFFFFFF,
                        stats: gStats,
                        passives: []
                    });
                }
            }
            return out;
        }

        private function extOnStartShapeDragFromLib(shapeId:uint, rotIdx:uint = 0):Boolean {
            if (saving) return false;
            var sd:Object = shapeById[String(shapeId)];
            if (sd == null) return false;
            if (getRemainingCount(shapeId, computeUsedCounts()) <= 0) return false;
            flushPerksTooltips();
            dragKind = "shape";
            dragShapeId = shapeId;
            dragShapeRot = 0;
            dragShapeIdx = -1;
            dragShapeSaved = null;
            updateValidIndexesForShape(sd, dragShapeRot, -1);
            playUISound("Play_UI_PL_Pickup_Shape");
            return true;
        }

        private function extOnStartShapeDragFromGrid(instId:uint, rotIdx:uint = 0):Boolean {
            if (saving) return false;
            var idx:int = findDraftIndexByInstId(instId);
            if (idx < 0) return false;
            var sh:Object = draftShapes[idx];
            var sd:Object = shapeById[String(uint(sh.id))];
            if (sd == null) return false;
            flushPerksTooltips();
            dragKind = "shape";
            dragShapeId = uint(sh.id);
            dragShapeRot = int(rotIdx) & 3;
            dragShapeIdx = idx;
            dragShapeSaved = sh;
            // Do NOT mutate CurrentLoadout here — PerksLoadoutGrid._BeginShapeDragFromGrid reads shapeRenderer.mData right after we return!
            try {
                if ("SetGridDragIdx" in perksMovie) perksMovie["SetGridDragIdx"](idx);
            } catch (gdErr:Error) {}
            updateValidIndexesForShape(sd, dragShapeRot, idx);
            playUISound("Play_UI_PL_Pickup_Shape");
            return true;
        }

        private function extOnRotateDragShape(newRotIdx:uint):void {
            if (dragKind != "shape") return;
            dragShapeRot = int(newRotIdx) & 3;
            var sd:Object = shapeById[String(dragShapeId)];
            if (sd != null) updateValidIndexesForShape(sd, dragShapeRot, dragShapeIdx);
            playUISound("Play_UI_PL_Rotate_Shape");
        }

        private function extOnDropDragShape(cellIdx:int, rotIdx:uint):void {
            if (dragKind != "shape") return;
            flushPerksTooltips();
            var sd:Object = shapeById[String(dragShapeId)];
            var r:int = int(rotIdx) & 3;
            var occ:Array = buildOccupancyMask(dragShapeIdx);
            var placed:Boolean = false;
            var removed:Boolean = false;

            if (sd != null && cellIdx >= 0 && cellIdx <= 15 && canPlaceShape(sd, cellIdx, r, occ)) {
                if (dragShapeSaved != null && dragShapeIdx >= 0 && dragShapeIdx < draftShapes.length) {
                    var moved:Boolean = (int(dragShapeSaved.cell) != cellIdx || (int(dragShapeSaved.rot) & 3) != r);
                    if (moved) {
                        pushUndo();
                        draftShapes[dragShapeIdx] = {
                            instId: uint(dragShapeSaved.instId),
                            id: uint(dragShapeSaved.id),
                            cell: cellIdx,
                            rot: r,
                            gems: cloneGems(dragShapeSaved.gems as Array)
                        };
                        dirty = isDraftDifferentFromSaved();
                    }
                    placed = true;
                } else {
                    pushUndo();
                    draftShapes.push({
                        instId: nextInstId++,
                        id: dragShapeId,
                        cell: cellIdx,
                        rot: r,
                        gems: []
                    });
                    dirty = isDraftDifferentFromSaved();
                    placed = true;
                }
            } else if (cellIdx < 0 && dragShapeSaved != null && dragShapeIdx >= 0 && dragShapeIdx < draftShapes.length) {
                // Exact Dawngate.exe cPerksUI::OnDropDragShape (0x483f36): any cellIdx < 0 on a grid-dragged Spiritstone removes it
                pushUndo();
                draftShapes.splice(dragShapeIdx, 1);
                dirty = isDraftDifferentFromSaved();
                removed = true;
            }

            dragKind = "";
            dragShapeId = 0;
            dragShapeIdx = -1;
            dragShapeSaved = null;
            setProvider(getProp(perksMovie, "ValidIndexes"), []);
            refreshPerksAfterEdit();
            if (placed && sd != null) {
                playUISound(shapePlaceSound(sd));
                setTopStatus("Placed " + String(sd.name) + ". Click Save when ready.", 0xB5A89A);
            } else if (removed) {
                playUISound("Play_UI_PL_Pickup_Shape");
            }
        }

        private function extOnStartGemDragFromLib(gemId:uint):Boolean {
            if (saving) return false;
            if (!gemById.hasOwnProperty(String(gemId))) return false;
            if (getRemainingCount(gemId, computeUsedCounts()) <= 0) return false;
            flushPerksTooltips();
            dragKind = "gem";
            dragGemId = gemId;
            dragGemSaved = null;
            playUISound("Play_UI_PL_Pickup_Gem");
            return true;
        }

        private function extOnStartGemDragFromGrid(shapeInstId:uint, sockIdx:int):Boolean {
            if (saving) return false;
            var sh:Object = findDraftByInstId(shapeInstId);
            if (sh == null) return false;
            var gs:Array = sh.gems as Array;
            if (gs == null) return false;
            for (var i:int = 0; i < gs.length; i++) {
                if (int(gs[i].s) == sockIdx) {
                    var gid:uint = uint(gs[i].id);
                    flushPerksTooltips();
                    gs.splice(i, 1);
                    dragKind = "gem";
                    dragGemId = gid;
                    dragGemSaved = { shapeInstId: shapeInstId, sockIdx: sockIdx, gemId: gid };
                    refreshPerksAfterEdit();
                    playUISound("Play_UI_PL_Pickup_Gem");
                    return true;
                }
            }
            return false;
        }

        private function extOnDropDragGem(shapeInstId:uint, sockIdx:int):void {
            if (dragKind != "gem") return;
            flushPerksTooltips();
            var gd:Object = gemById[String(dragGemId)];
            var sh:Object = findDraftByInstId(shapeInstId);
            var sd:Object = (sh != null) ? shapeById[String(uint(sh.id))] : null;
            var ok:Boolean = false;
            var wrongSocket:Boolean = false;

            if (gd != null && sh != null && sd != null && sockIdx >= 0) {
                var socks:Array = sd.socks as Array;
                if (socks != null && sockIdx < socks.length && sparkMatchesSocket(String(gd.cat), String(socks[sockIdx][2]))) {
                    var sameSpot:Boolean = (dragGemSaved != null && uint(dragGemSaved.shapeInstId) == shapeInstId && int(dragGemSaved.sockIdx) == sockIdx);
                    if (!sameSpot) {
                        if (dragGemSaved != null) {
                            var beforeSnap:Array = cloneDraftShapes(draftShapes);
                            var origSh:Object = findShapeInListByInstId(beforeSnap, uint(dragGemSaved.shapeInstId));
                            if (origSh != null) (origSh.gems as Array).push({ id: uint(dragGemSaved.gemId), s: int(dragGemSaved.sockIdx) });
                            pushUndoSnapshot(beforeSnap);
                        } else {
                            pushUndo();
                        }
                    }
                    var gs:Array = sh.gems as Array;
                    if (gs == null) { gs = []; sh.gems = gs; }
                    var replaced:Boolean = false;
                    for (var i:int = 0; i < gs.length; i++) {
                        if (int(gs[i].s) == sockIdx) { gs[i].id = dragGemId; replaced = true; break; }
                    }
                    if (!replaced) gs.push({ id: dragGemId, s: sockIdx });
                    dirty = isDraftDifferentFromSaved();
                    ok = true;
                } else {
                    wrongSocket = true;
                    // Dropped a grid Spark onto an incompatible socket: restore it cleanly instead of silently deleting it
                    if (dragGemSaved != null) {
                        var restoreSh:Object = findDraftByInstId(uint(dragGemSaved.shapeInstId));
                        if (restoreSh != null) {
                            if (restoreSh.gems == null) restoreSh.gems = [];
                            (restoreSh.gems as Array).push({ id: uint(dragGemSaved.gemId), s: int(dragGemSaved.sockIdx) });
                        }
                    }
                }
            } else if (dragGemSaved != null) {
                // Dragged off-socket: keep the Spark removed and push Undo snapshot with it still socketed
                var beforeRm:Array = cloneDraftShapes(draftShapes);
                var origSh2:Object = findShapeInListByInstId(beforeRm, uint(dragGemSaved.shapeInstId));
                if (origSh2 != null) (origSh2.gems as Array).push({ id: uint(dragGemSaved.gemId), s: int(dragGemSaved.sockIdx) });
                pushUndoSnapshot(beforeRm);
                dirty = isDraftDifferentFromSaved();
            }

            var animInst:uint = shapeInstId;
            var animSock:int = sockIdx;
            var completedNow:Boolean = (ok && sh != null && isShapeComplete(sh));
            dragKind = "";
            dragGemId = 0;
            dragGemSaved = null;
            refreshPerksAfterEdit();
            if (ok) {
                playUISound("Play_UI_PL_Place_Gem");
                playUISound("Play_UI_PL_Place_Gem_Correct");
                if (completedNow) playUISound("Play_UI_PL_Shape_Complete");
                playSocketAnims(animInst, animSock, completedNow);
            } else if (wrongSocket) {
                playUISound("Play_UI_PL_Place_Gem_Incorrect");
            }
        }

        private function extRemoveShapeFromGrid(instId:uint):void {
            if (saving) return;
            var idx:int = findDraftIndexByInstId(instId);
            if (idx < 0) return;
            flushPerksTooltips();
            pushUndo();
            draftShapes.splice(idx, 1);
            dirty = isDraftDifferentFromSaved();
            playUISound("Play_UI_PL_Pickup_Shape");
            refreshPerksAfterEdit();
        }

        private function extRemoveGemFromGrid(shapeInstId:uint, sockIdx:int):void {
            if (saving) return;
            var sh:Object = findDraftByInstId(shapeInstId);
            if (sh == null) return;
            if (sh.gems == null) sh.gems = [];
            var gs:Array = sh.gems as Array;
            if (findSocketedGemId(sh, sockIdx) == 0) {
                // Right-clicked an EMPTY socket: remove the whole Spiritstone
                extRemoveShapeFromGrid(shapeInstId);
                return;
            }
            for (var i:int = 0; i < gs.length; i++) {
                if (int(gs[i].s) == sockIdx) {
                    flushPerksTooltips();
                    pushUndo();
                    gs.splice(i, 1);
                    dirty = isDraftDifferentFromSaved();
                    playUISound("Play_UI_PL_Pickup_Gem");
                    refreshPerksAfterEdit();
                    return;
                }
            }
        }

        private function extAutoPlaceLibShape(shapeId:uint, rotIdx:uint = 0):void {
            if (saving) return;
            var sd:Object = shapeById[String(shapeId)];
            if (sd == null) return;
            if (getRemainingCount(shapeId, computeUsedCounts()) <= 0) return;
            var occ:Array = buildOccupancyMask(-1);
            var spot:Object = findFirstValidPlacement(sd, occ, 0);
            if (spot == null) {
                setTopStatus(String(sd.name) + " does not fit in the remaining grid space.", 0xFF9999);
                return;
            }
            flushPerksTooltips();
            pushUndo();
            draftShapes.push({ instId: nextInstId++, id: shapeId, cell: int(spot.cell), rot: int(spot.rot), gems: [] });
            dirty = isDraftDifferentFromSaved();
            playUISound(shapePlaceSound(sd));
            refreshPerksAfterEdit();
        }

        private function extAutoPlaceLibGem(gemId:uint):void {
            if (saving) return;
            var gd:Object = gemById[String(gemId)];
            if (gd == null) return;
            if (getRemainingCount(gemId, computeUsedCounts()) <= 0) return;
            for (var pass:int = 0; pass < 2; pass++) {
                for (var i:int = 0; i < draftShapes.length; i++) {
                    var sh:Object = draftShapes[i];
                    var sd:Object = shapeById[String(uint(sh.id))];
                    if (sd == null) continue;
                    var socks:Array = sd.socks as Array;
                    for (var s:int = 0; s < socks.length; s++) {
                        if (findSocketedGemId(sh, s) != 0) continue;
                        var scode:String = String(socks[s][2]);
                        if (pass == 0 && scode == "a") continue;
                        if (pass == 1 && scode != "a") continue;
                        if (sparkMatchesSocket(String(gd.cat), scode)) {
                            flushPerksTooltips();
                            pushUndo();
                            if (sh.gems == null) sh.gems = [];
                            (sh.gems as Array).push({ id: gemId, s: s });
                            var completedNow:Boolean = isShapeComplete(sh);
                            dirty = isDraftDifferentFromSaved();
                            refreshPerksAfterEdit();
                            playUISound("Play_UI_PL_Place_Gem");
                            playUISound("Play_UI_PL_Place_Gem_Correct");
                            if (completedNow) playUISound("Play_UI_PL_Shape_Complete");
                            playSocketAnims(uint(sh.instId), s, completedNow);
                            return;
                        }
                    }
                }
            }
            playUISound("Play_UI_PL_Place_Gem_Incorrect");
            setTopStatus("No open matching socket on the grid for " + String(gd.name) + ".", 0xFF9999);
        }

        private function extOnSaveLoadout():void {
            // Native mcSaveBtn already plays Global.OnInteractEvent SFX
            saveCurrentDraftToServer(false);
        }

        private function extOnUndoLoadoutChanges():void {
            if (saving || undoStack.length == 0) return;
            flushPerksTooltips();
            redoStack.push(cloneDraftShapes(draftShapes));
            draftShapes = undoStack.pop() as Array;
            dirty = isDraftDifferentFromSaved();
            refreshPerksAfterEdit();
        }

        private function extOnRedoLoadoutChanges():void {
            if (saving || redoStack.length == 0) return;
            flushPerksTooltips();
            undoStack.push(cloneDraftShapes(draftShapes));
            draftShapes = redoStack.pop() as Array;
            dirty = isDraftDifferentFromSaved();
            refreshPerksAfterEdit();
        }

        private function extOnClearLoadout():void {
            if (saving || draftShapes.length == 0) return;
            flushPerksTooltips();
            pushUndo();
            draftShapes = [];
            dirty = isDraftDifferentFromSaved();
            refreshPerksAfterEdit();
        }

        private function extIsLoadoutModified():Boolean {
            return dirty;
        }

        private function extOnSelectLoadout(pageId:uint, pageIdx:int):void {
            var targetIdx:int = pageIdx;
            if (targetIdx < 0 || targetIdx >= pagesList.length || uint(pagesList[targetIdx].id) != pageId) {
                for (var i:int = 0; i < pagesList.length; i++) {
                    if (uint(pagesList[i].id) == pageId) { targetIdx = i; break; }
                }
            }
            if (targetIdx < 0 || targetIdx >= pagesList.length) return;
            if (saving) {
                pendingSwitchAfterSave = targetIdx;
                return;
            }
            loadPageIntoPerksMovie(targetIdx);
            setTopStatus("Viewing Page " + String(targetIdx + 1) + ": \"" + editPageName + "\".", 0xB5A89A);
        }

        private function extOnChangeLoadoutName(newName:String, pageIdx:int = -1):void {
            editPageName = newName;
            dirty = isDraftDifferentFromSaved();
            syncPerksButtonStates();
            updateUsePageButton();
        }

        private function extOnSubmitLoadoutName(newName:String, pageIdx:int = -1):void {
            var cleaned:String = trimEdges(newName);
            if (cleaned.length == 0) cleaned = origPageName;
            editPageName = cleaned;
            try {
                var lf:Object = getProp(perksMovie, "LoadoutField");
                if (lf != null && "text" in lf) lf["text"] = editPageName;
            } catch (err:Error) {}
            dirty = isDraftDifferentFromSaved();
            syncPerksButtonStates();
            updateUsePageButton();
            focusModalForKeys();
        }

        private function extOnCancelLoadoutNameChange(pageIdx:int = -1):void {
            try {
                var lf:Object = getProp(perksMovie, "LoadoutField");
                if (lf != null && "text" in lf) lf["text"] = editPageName;
            } catch (err:Error) {}
            focusModalForKeys();
        }

        private function extOnFiltersChanged(filterId:uint, selected:Boolean):void {
            willFitOnly = selected;
            pushShapesLibraryToPerks();
        }

        // =====================================================================
        // SYNCING DATA INTO REAL Perks.gfx DataProviders
        // =====================================================================
        private function syncAllToPerksMovie(pageIdx:int):void {
            if (!perksReady || perksMovie == null) return;
            pushLoadoutsListToPerks();
            loadPageIntoPerksMovie(pageIdx);
            pushGemsLibraryToPerks();
        }

        private function loadPageIntoPerksMovie(idx:int):void {
            if (pagesList.length == 0) return;
            if (idx < 0) idx = 0;
            if (idx >= pagesList.length) idx = pagesList.length - 1;
            flushPerksTooltips();
            editPageIdx = idx;
            var pg:Object = pagesList[idx];
            editPageId = uint(pg.id);
            editPageName = String(pg.name);
            origPageName = editPageName;
            draftShapes = wireShapesToDraft(pg.shapes as Array);
            undoStack = [];
            redoStack = [];
            dirty = false;
            dragKind = "";
            dragShapeSaved = null;
            dragGemSaved = null;

            if (perksReady && perksMovie != null) {
                try {
                    if ("SetLoadoutIndex" in perksMovie) perksMovie["SetLoadoutIndex"](editPageIdx);
                    var lf:Object = getProp(perksMovie, "LoadoutField");
                    if (lf != null && "text" in lf) lf["text"] = editPageName;
                } catch (err:Error) {}
                refreshPerksAfterEdit();
            }
            updateUsePageButton();
        }

        private function playSocketAnims(inst:uint, sock:int, complete:Boolean):void {
            if (!perksReady || perksMovie == null) return;
            try {
                if ("PlayGemSocketAnim" in perksMovie) perksMovie["PlayGemSocketAnim"](inst, sock);
                if (complete && "PlayShapeCompleteAnim" in perksMovie) perksMovie["PlayShapeCompleteAnim"](inst);
            } catch (anErr:Error) {}
        }

        private function refreshPerksAfterEdit():void {
            if (!perksReady || perksMovie == null) return;
            pushCurrentLoadoutToPerks();
            resetGridRenderAlphas();
            pushShapesLibraryToPerks();
            pushGemsLibraryToPerks();
            pushSummaryToPerks();
            syncPerksButtonStates();
            updateUsePageButton();
        }

        private function syncPerksButtonStates():void {
            if (!perksReady || perksMovie == null) return;
            try {
                var sb:Object = getProp(perksMovie, "SaveButton");
                if (sb != null && "enabled" in sb) sb["enabled"] = (dirty && !saving);
                var ub:Object = getProp(perksMovie, "UndoButton");
                if (ub != null && "enabled" in ub) ub["enabled"] = (undoStack.length > 0 && !saving);
                var rb:Object = getProp(perksMovie, "RedoButton");
                if (rb != null && "enabled" in rb) rb["enabled"] = (redoStack.length > 0 && !saving);
                var eb:Object = getProp(perksMovie, "mcEraseBtn");
                if (eb != null && "enabled" in eb) eb["enabled"] = (draftShapes.length > 0 && !saving);
            } catch (err:Error) {}
        }

        private function pushLoadoutsListToPerks():void {
            if (!perksReady || perksMovie == null) return;
            var arr:Array = [];
            for (var i:int = 0; i < pagesList.length; i++) {
                var pg:Object = pagesList[i];
                arr.push({
                    id: uint(pg.id),
                    label: String(i + 1),
                    name: String(pg.name),
                    index: i
                });
            }
            setProvider(getProp(perksMovie, "LoadoutsData"), arr);
        }

        private function pushCurrentLoadoutToPerks():void {
            if (!perksReady || perksMovie == null) return;
            var arr:Array = [];
            for (var i:int = 0; i < draftShapes.length; i++) {
                var sh:Object = draftShapes[i];
                var sd:Object = shapeById[String(uint(sh.id))];
                if (sd == null) continue;
                var nShape:Object = cloneShapeForInst(getNativeShapeObj(sd), uint(sh.instId));
                var gList:Array = [];
                var gs:Array = sh.gems as Array;
                if (gs != null) {
                    for (var j:int = 0; j < gs.length; j++) {
                        var gd:Object = gemById[String(uint(gs[j].id))];
                        if (gd == null) continue;
                        var sidx:int = int(gs[j].s);
                        gList.push({
                            id: uint(sidx),
                            sockIdx: sidx,
                            shapeId: uint(sh.instId),
                            gemData: getNativeGemObj(gd)
                        });
                    }
                }
                arr.push({
                    id: uint(sh.instId),
                    shapeData: nShape,
                    position: int(sh.cell),
                    rotation: int(sh.rot) & 3,
                    gemList: gList
                });
            }
            setProvider(getProp(perksMovie, "CurrentLoadout"), arr);
        }

        private function cloneShapeForInst(ns:Object, instId:uint):Object {
            var o:Object = {};
            for (var k:String in ns) o[k] = ns[k];
            var src:Array = ns.sockData as Array;
            var dst:Array = [];
            if (src != null) {
                for (var i:int = 0; i < src.length; i++) {
                    dst.push({ position: src[i].position, icon: src[i].icon, thumb: src[i].thumb, shapeId: instId, id: i });
                }
            }
            o.sockData = dst;
            return o;
        }

        private function pushShapesLibraryToPerks():void {
            if (!perksReady || perksMovie == null) return;
            var used:Object = computeUsedCounts();
            var occ:Array = buildOccupancyMask(-1);
            var sections:Array = [
                { key:"passive",   label:"PASSIVE",   icon:"",            items:[] },
                { key:"offense",   label:"OFFENSE",   icon:TEX_CAT_OFF,   items:[] },
                { key:"defense",   label:"DEFENSE",   icon:TEX_CAT_DEF,   items:[] },
                { key:"utility",   label:"UTILITY",   icon:TEX_CAT_UTI,   items:[] },
                { key:"chromatic", label:"CHROMATIC", icon:TEX_SOCK_ANY_MINI, items:[] }
            ];
            var secMap:Object = {};
            var i:int;
            for (i = 0; i < sections.length; i++) secMap[String(sections[i].key)] = sections[i];

            for (i = 0; i < shapesList.length; i++) {
                var sd:Object = shapesList[i];
                var cid:uint = uint(sd.id);
                var owned:int = ownedMap.hasOwnProperty(String(cid)) ? int(ownedMap[String(cid)]) : 0;
                if (owned <= 0) continue;
                var rem:int = getRemainingCount(cid, used);
                var fits:Boolean = (rem > 0 && findFirstValidPlacement(sd, occ, 0) != null);
                if (willFitOnly && !fits) continue;
                var isPassive:Boolean = (sd.hasOwnProperty("mod") && sd.mod != null);
                var cat:String = isPassive ? "passive" : String(sd.cat);
                if (!secMap.hasOwnProperty(cat)) cat = "chromatic";
                (secMap[cat].items as Array).push({ sd: sd, rem: rem, fits: fits });
            }

            var out:Array = [];
            var numPerks:uint = 0;
            var numHeaders:uint = 0;
            var hdrId:uint = 1;
            for (var sIdx:int = 0; sIdx < sections.length; sIdx++) {
                var sec:Object = sections[sIdx];
                var items:Array = sec.items as Array;
                if (items.length == 0) continue;
                items.sort(function(a:Object, b:Object):int {
                    var an:String = String(a.sd.name).toLowerCase();
                    var bn:String = String(b.sd.name).toLowerCase();
                    if (an < bn) return -1;
                    if (an > bn) return 1;
                    return 0;
                });
                out.push({
                    type: LIST_TYPE_HEADER,
                    id: hdrId++,
                    label: String(sec.label),
                    icon: String(sec.icon)
                });
                numHeaders++;
                for (var r:int = 0; r < items.length; r++) {
                    var rec:Object = items[r];
                    var sdef:Object = rec.sd;
                    var isP:Boolean = (sdef.hasOwnProperty("mod") && sdef.mod != null);
                    out.push({
                        type: LIST_TYPE_PERK,
                        id: uint(sdef.id),
                        label: String(sdef.name),
                        desc: isP ? String(sdef.mod) : formatCompactAttrs(sdef.attrs as Array),
                        isOwned: true,
                        canBuy: false,
                        numAvail: int(rec.rem),
                        enabled: Boolean(rec.fits),
                        shapeData: getNativeShapeObj(sdef)
                    });
                    numPerks++;
                }
            }
            if ("SetShapeCounts" in perksMovie) {
                perksMovie["SetShapeCounts"](numPerks, numHeaders, 0);
            }
            setProvider(getProp(perksMovie, "ShapesData"), out);
        }

        private function pushGemsLibraryToPerks():void {
            if (!perksReady || perksMovie == null) return;
            var used:Object = computeUsedCounts();
            var sections:Array = [
                { key:"green", label:"OFFENSE", icon:TEX_CAT_OFF, items:[] },
                { key:"red",   label:"DEFENSE", icon:TEX_CAT_DEF, items:[] },
                { key:"blue",  label:"UTILITY", icon:TEX_CAT_UTI, items:[] }
            ];
            var secMap:Object = {};
            var i:int;
            for (i = 0; i < sections.length; i++) secMap[String(sections[i].key)] = sections[i];

            for (i = 0; i < gemsList.length; i++) {
                var gd:Object = gemsList[i];
                var cid:uint = uint(gd.id);
                var owned:int = ownedMap.hasOwnProperty(String(cid)) ? int(ownedMap[String(cid)]) : 0;
                if (owned <= 0) continue;
                var rem:int = getRemainingCount(cid, used);
                var cat:String = String(gd.cat);
                if (secMap.hasOwnProperty(cat)) {
                    (secMap[cat].items as Array).push({ gd: gd, rem: rem });
                }
            }

            var out:Array = [];
            var numPerks:uint = 0;
            var numHeaders:uint = 0;
            var hdrId:uint = 1;
            for (var sIdx:int = 0; sIdx < sections.length; sIdx++) {
                var sec:Object = sections[sIdx];
                var items:Array = sec.items as Array;
                if (items.length == 0) continue;
                items.sort(function(a:Object, b:Object):int {
                    var an:String = String(a.gd.name).toLowerCase();
                    var bn:String = String(b.gd.name).toLowerCase();
                    if (an < bn) return -1;
                    if (an > bn) return 1;
                    return 0;
                });
                out.push({
                    type: LIST_TYPE_HEADER,
                    id: hdrId++,
                    label: String(sec.label),
                    icon: String(sec.icon)
                });
                numHeaders++;
                for (var r:int = 0; r < items.length; r++) {
                    var rec:Object = items[r];
                    var gdef:Object = rec.gd;
                    var nGem:Object = getNativeGemObj(gdef);
                    out.push({
                        type: LIST_TYPE_PERK,
                        id: uint(gdef.id),
                        catalogId: uint(gdef.id),
                        label: String(gdef.name),
                        labelColor: nGem.labelColor,
                        desc: formatCompactAttrs(gdef.attrs as Array),
                        isOwned: true,
                        canBuy: false,
                        numAvail: int(rec.rem),
                        enabled: (int(rec.rem) > 0),
                        icon: String(gdef.icon),
                        symbol: nGem.symbol,
                        color: nGem.color,
                        stats: nGem.stats,
                        passives: nGem.passives,
                        gemData: nGem
                    });
                    numPerks++;
                }
            }
            if ("SetGemCounts" in perksMovie) {
                perksMovie["SetGemCounts"](numPerks, numHeaders, 0);
            }
            setProvider(getProp(perksMovie, "GemsData"), out);
        }

        private function pushSummaryToPerks():void {
            if (!perksReady || perksMovie == null) return;
            var obj:Object = computeSummaryArrays(draftShapes);
            try {
                if ("SetSummaryStats" in perksMovie) {
                    perksMovie["SetSummaryStats"](obj);
                }
            } catch (err:Error) {}
        }

        private function updateValidIndexesForShape(sd:Object, rot:int, excludeIdx:int = -1):void {
            if (!perksReady || perksMovie == null) return;
            var occ:Array = buildOccupancyMask(excludeIdx);
            var valid:Array = [];
            for (var cell:int = 0; cell < 16; cell++) {
                if (canPlaceShape(sd, cell, rot, occ)) valid.push(cell);
            }
            setProvider(getProp(perksMovie, "ValidIndexes"), valid);
        }

        private function setProvider(dp:Object, arr:Array):void {
            if (dp == null) return;
            try {
                // CLIK DataProvider.setSource() calls parseSource() which overwrites 0..arr.length-1
                // WITHOUT truncating trailing elements — we MUST cleanUp()/splice() first!
                if ("cleanUp" in dp) {
                    dp["cleanUp"]();
                } else if ("splice" in dp) {
                    dp["splice"](0, int(dp["length"]));
                }
                if ("setSource" in dp) {
                    dp["setSource"](arr);
                    if ("invalidate" in dp) dp["invalidate"]();
                    return;
                }
                if ("push" in dp) {
                    for (var i:int = 0; i < arr.length; i++) dp["push"](arr[i]);
                    if ("invalidate" in dp) dp["invalidate"]();
                }
            } catch (err:Error) {}
        }

        // =====================================================================
        // NATIVE PerksShapeRenderer / PerksGemRenderer DATA BUILDERS
        // =====================================================================
        private function getNativeShapeObj(sd:Object):Object {
            var key:String = String(uint(sd.id));
            if (nativeShapeCache.hasOwnProperty(key)) return nativeShapeCache[key];

            var isPassive:Boolean = (sd.hasOwnProperty("mod") && sd.mod != null);
            var cells:Array = sd.cells as Array;
            var maxX:int = 0;
            var maxY:int = 0;
            var parts:Array = [];
            var i:int;
            for (i = 0; i < cells.length; i++) {
                var cx:int = int(cells[i][0]);
                var cy:int = int(cells[i][1]);
                var m:int = int(cells[i][2]) & 15;
                if (cx > maxX) maxX = cx;
                if (cy > maxY) maxY = cy;
                if (m == 15) {
                    parts.push([
                        new Point(cx, cy),
                        new Point(cx + 1, cy),
                        new Point(cx + 1, cy + 1),
                        new Point(cx, cy + 1)
                    ]);
                } else {
                    var mx:Number = cx + 0.5;
                    var my:Number = cy + 0.5;
                    if ((m & 1) != 0) parts.push([new Point(mx, my), new Point(cx, cy), new Point(cx + 1, cy)]);
                    if ((m & 2) != 0) parts.push([new Point(mx, my), new Point(cx + 1, cy), new Point(cx + 1, cy + 1)]);
                    if ((m & 4) != 0) parts.push([new Point(mx, my), new Point(cx + 1, cy + 1), new Point(cx, cy + 1)]);
                    if ((m & 8) != 0) parts.push([new Point(mx, my), new Point(cx, cy + 1), new Point(cx, cy)]);
                }
            }

            var sockData:Array = [];
            var socks:Array = sd.socks as Array;
            if (socks != null) {
                for (i = 0; i < socks.length; i++) {
                    var sc:String = String(socks[i][2]);
                    sockData.push({
                        position: new Point(Number(socks[i][0]), Number(socks[i][1])),
                        icon: socketFullTex(sc),
                        thumb: socketMiniTex(sc)
                    });
                }
            }

            var stats:Array = [];
            var attrs:Array = sd.attrs as Array;
            if (attrs != null) {
                for (i = 0; i < attrs.length; i++) {
                    stats.push(formatSingleAttrHtml(int(attrs[i][0]), int(attrs[i][1]), int(attrs[i][2])));
                }
            }
            var passives:Array = [];
            if (isPassive) {
                passives.push("<font color='#F0C97A'><b>" + escapeHtml(String(sd.mod)) + "</b></font>: " + escapeHtml(String(sd.modDesc)));
            }

            var obj:Object = {
                id: uint(sd.id),
                catalogId: uint(sd.id),
                label: String(sd.name),
                labelColor: isPassive ? 0xF0C97A : 0xE8DCCE,
                icon: String(sd.tex),
                thumb: String(sd.icon),
                extents: new Point(maxX + 1, maxY + 1),
                parts: parts,
                sockData: sockData,
                stats: stats,
                passives: passives
            };
            nativeShapeCache[key] = obj;
            return obj;
        }

        private function getNativeGemObj(gd:Object):Object {
            var key:String = String(uint(gd.id));
            if (nativeGemCache.hasOwnProperty(key)) return nativeGemCache[key];

            var cat:String = String(gd.cat);
            var colFrame:uint = (cat == "green") ? 1 : ((cat == "red") ? 2 : 3);
            var stats:Array = [];
            var attrs:Array = gd.attrs as Array;
            if (attrs != null) {
                for (var i:int = 0; i < attrs.length; i++) {
                    stats.push(formatSingleAttrHtml(int(attrs[i][0]), int(attrs[i][1]), int(attrs[i][2])));
                }
            }

            var obj:Object = {
                id: uint(gd.id),
                catalogId: uint(gd.id),
                label: String(gd.name),
                labelColor: 0xE8DCCE,
                symbol: String(gd.grid),
                color: colFrame,
                icon: String(gd.icon),
                stats: stats,
                passives: []
            };
            nativeGemCache[key] = obj;
            return obj;
        }

        private function socketFullTex(sc:String):String {
            if (sc == "r") return TEX_SOCK_RED;
            if (sc == "g") return TEX_SOCK_GREEN;
            if (sc == "b") return TEX_SOCK_BLUE;
            return TEX_SOCK_ANY;
        }

        private function socketMiniTex(sc:String):String {
            if (sc == "r") return TEX_SOCK_RED_MINI;
            if (sc == "g") return TEX_SOCK_GREEN_MINI;
            if (sc == "b") return TEX_SOCK_BLUE_MINI;
            return TEX_SOCK_ANY_MINI;
        }

        // =====================================================================
        // SAVE TO SERVER & LIVE MATCH HOST
        // =====================================================================
        private function saveCurrentDraftToServer(andClose:Boolean):void {
            if (saving) return;
            try {
                var lf:Object = getProp(perksMovie, "LoadoutField");
                if (lf != null && "text" in lf) {
                    var typed:String = trimEdges(String(lf["text"]));
                    if (typed.length > 0) editPageName = typed;
                }
            } catch (lfErr:Error) {}
            if (editPageName.length == 0) editPageName = origPageName;

            saving = true;
            syncPerksButtonStates();
            setTopStatus("Saving \"" + editPageName + "\" to server & active match...", 0xF0C97A);

            var wireShapes:Array = draftShapesToWire(draftShapes);
            savePageToServer(editPageId, editPageName, wireShapes,
                function(savedPage:Object):void {
                    saving = false;
                    dirty = false;
                    editPageName = String(savedPage.name);
                    origPageName = editPageName;
                    pushLoadoutsListToPerks();
                    try {
                        if ("SetLoadoutIndex" in perksMovie) perksMovie["SetLoadoutIndex"](editPageIdx);
                        var lf2:Object = getProp(perksMovie, "LoadoutField");
                        if (lf2 != null && "text" in lf2) lf2["text"] = editPageName;
                    } catch (err:Error) {}
                    syncPerksButtonStates();
                    updateUsePageButton();

                    if (andClose) {
                        closePerksModal();
                        showInlineToast("Saved \"" + editPageName + "\"!", 0x102819, 0x4EA868, 0xC6F7D4, 2800);
                    } else if (pendingSwitchAfterSave >= 0) {
                        var nextIdx:int = pendingSwitchAfterSave;
                        pendingSwitchAfterSave = -1;
                        loadPageIntoPerksMovie(nextIdx);
                        setTopStatus("Saved previous page and switched to \"" + editPageName + "\".", 0x76E698);
                    } else {
                        setTopStatus("Saved \"" + editPageName + "\" & selected as your active Shaper Select loadout!", 0x76E698);
                    }
                },
                function(errMsg:String):void {
                    saving = false;
                    pendingSwitchAfterSave = -1;
                    syncPerksButtonStates();
                    setTopStatus("Save failed: " + errMsg, 0xFF8888);
                }
            );
        }

        // =====================================================================
        // BOARD COLLISION, OWNERSHIP, UNDO/REDO & STATS MATH
        // =====================================================================
        private function pushUndo():void {
            pushUndoSnapshot(cloneDraftShapes(draftShapes));
        }

        private function pushUndoSnapshot(snap:Array):void {
            undoStack.push(snap);
            if (undoStack.length > 40) undoStack.shift();
            redoStack = [];
        }

        private function isDraftDifferentFromSaved():Boolean {
            if (editPageIdx < 0 || editPageIdx >= pagesList.length) return true;
            var pg:Object = pagesList[editPageIdx];
            var curName:String = trimEdges(editPageName);
            if (curName.length > 0 && curName != origPageName) return true;
            var savedCode:String = encodeLoadout(wireShapesToCodec(pg.shapes as Array));
            var draftCode:String = encodeLoadout(wireShapesToCodec(draftShapesToWire(draftShapes)));
            return (savedCode != draftCode);
        }

        private function findDraftByInstId(instId:uint):Object {
            return findShapeInListByInstId(draftShapes, instId);
        }

        private function findShapeInListByInstId(list:Array, instId:uint):Object {
            for (var i:int = 0; i < list.length; i++) {
                if (uint(list[i].instId) == instId) return list[i];
            }
            return null;
        }

        private function findDraftIndexByInstId(instId:uint):int {
            for (var i:int = 0; i < draftShapes.length; i++) {
                if (uint(draftShapes[i].instId) == instId) return i;
            }
            return -1;
        }

        private function findSocketedGemId(sh:Object, sockIdx:int):uint {
            var gs:Array = sh.gems as Array;
            if (gs == null) return 0;
            for (var i:int = 0; i < gs.length; i++) {
                if (int(gs[i].s) == sockIdx) return uint(gs[i].id);
            }
            return 0;
        }

        private function computeUsedCounts():Object {
            var used:Object = {};
            for (var i:int = 0; i < draftShapes.length; i++) {
                var sh:Object = draftShapes[i];
                var sk:String = String(uint(sh.id));
                used[sk] = (used.hasOwnProperty(sk) ? int(used[sk]) : 0) + 1;
                var gs:Array = sh.gems as Array;
                if (gs != null) {
                    for (var j:int = 0; j < gs.length; j++) {
                        var gk:String = String(uint(gs[j].id));
                        used[gk] = (used.hasOwnProperty(gk) ? int(used[gk]) : 0) + 1;
                    }
                }
            }
            return used;
        }

        private function getRemainingCount(catId:uint, used:Object):int {
            var k:String = String(catId);
            var have:int = ownedMap.hasOwnProperty(k) ? int(ownedMap[k]) : 0;
            var u:int = used.hasOwnProperty(k) ? int(used[k]) : 0;
            var rem:int = have - u;
            return rem > 0 ? rem : 0;
        }

        private function buildOccupancyMask(excludeIdx:int = -1):Array {
            var occ:Array = [0,0,0,0, 0,0,0,0, 0,0,0,0, 0,0,0,0];
            for (var i:int = 0; i < draftShapes.length; i++) {
                if (i == excludeIdx) continue;
                var sh:Object = draftShapes[i];
                var sd:Object = shapeById[String(uint(sh.id))];
                if (sd == null) continue;
                var col:int = int(sh.cell) & 3;
                var row:int = int(sh.cell) >> 2;
                var rot:int = int(sh.rot) & 3;
                var cells:Array = sd.cells as Array;
                for (var c:int = 0; c < cells.length; c++) {
                    var rc:Object = rotCell(col, row, int(cells[c][0]), int(cells[c][1]), int(cells[c][2]), rot);
                    if (rc.x >= 0 && rc.x <= 3 && rc.y >= 0 && rc.y <= 3) {
                        occ[rc.y * 4 + rc.x] |= rc.m;
                    }
                }
            }
            return occ;
        }

        private function rotCell(col:int, row:int, cx:int, cy:int, mask:int, rot:int):Object {
            var gx:int;
            var gy:int;
            if (rot == 0) { gx = col + cx; gy = row + cy; }
            else if (rot == 1) { gx = col - cy; gy = row + cx; }
            else if (rot == 2) { gx = col - cx; gy = row - cy; }
            else { gx = col + cy; gy = row - cx; }
            var rm:int = (rot == 0) ? (mask & 15) : (((mask << rot) | (mask >> (4 - rot))) & 15);
            return { x: gx, y: gy, m: rm };
        }

        private function canPlaceShape(sd:Object, cell:int, rot:int, occ:Array):Boolean {
            if (sd == null || cell < 0 || cell > 15) return false;
            var col:int = cell & 3;
            var row:int = cell >> 2;
            var cells:Array = sd.cells as Array;
            for (var c:int = 0; c < cells.length; c++) {
                var rc:Object = rotCell(col, row, int(cells[c][0]), int(cells[c][1]), int(cells[c][2]), rot);
                if (rc.x < 0 || rc.x > 3 || rc.y < 0 || rc.y > 3) return false;
                if ((int(occ[rc.y * 4 + rc.x]) & rc.m) != 0) return false;
            }
            return true;
        }

        private function findFirstValidPlacement(sd:Object, occ:Array, startRot:int = 0):Object {
            if (sd == null) return null;
            for (var rOff:int = 0; rOff < 4; rOff++) {
                var rot:int = (startRot + rOff) & 3;
                for (var cell:int = 0; cell < 16; cell++) {
                    if (canPlaceShape(sd, cell, rot, occ)) {
                        return { cell: cell, rot: rot };
                    }
                }
            }
            return null;
        }

        private function isShapeComplete(sh:Object):Boolean {
            var sd:Object = shapeById[String(uint(sh.id))];
            if (sd == null) return false;
            var socks:Array = sd.socks as Array;
            var gems:Array = sh.gems as Array;
            if (socks == null || gems == null || gems.length != socks.length) return false;
            var filled:Object = {};
            for (var j:int = 0; j < gems.length; j++) {
                var sidx:int = int(gems[j].s);
                if (sidx < 0 || sidx >= socks.length || filled.hasOwnProperty(String(sidx))) return false;
                var gd:Object = gemById[String(uint(gems[j].id))];
                if (gd == null) return false;
                if (!sparkMatchesSocket(String(gd.cat), String(socks[sidx][2]))) return false;
                filled[String(sidx)] = true;
            }
            return true;
        }

        private function sparkMatchesSocket(gemCat:String, sockCode:String):Boolean {
            if (sockCode == "a") return true;
            if (sockCode == "r") return gemCat == "red";
            if (sockCode == "g") return gemCat == "green";
            if (sockCode == "b") return gemCat == "blue";
            return false;
        }

        private static const EASTL_PRIMES:Array = [2,3,5,7,11,13,17,19,23,29,31,37,41,43,47,53,59,61,67,71,73,79,83,89,97,103,109,113,127,137,139,149,157,167,179,193,199,211,227,241,257];

        private function computeSummaryArrays(shapes:Array):Object {
            // Exact replica of Dawngate.exe's eastl::hash_map<uint32_t, Stat> (key = (op << 16) | aid)
            var bucketCount:int = 1;
            var nextResize:int = 0;
            var buckets:Array = [[]];
            var elemCount:int = 0;
            var mods:Array = [];
            var modSeen:Object = {};

            var rehash:Function = function(minCount:int):void {
                var hint:int = Math.max(minCount, bucketCount * 2);
                var newCount:int = bucketCount;
                for (var pi:int = 0; pi < EASTL_PRIMES.length; pi++) {
                    if (int(EASTL_PRIMES[pi]) >= hint) { newCount = int(EASTL_PRIMES[pi]); break; }
                }
                nextResize = newCount;
                if (newCount == bucketCount) return;
                var nb:Array = [];
                var bi:int;
                for (bi = 0; bi < newCount; bi++) nb.push([]);
                for (bi = 0; bi < bucketCount; bi++) {
                    var chain:Array = buckets[bi] as Array;
                    for (var ci:int = 0; ci < chain.length; ci++) {
                        var node:Object = chain[ci];
                        var idx:int = int(uint(node.k) % uint(newCount));
                        (nb[idx] as Array).unshift(node);
                    }
                }
                buckets = nb;
                bucketCount = newCount;
            };

            var addAttrs:Function = function(list:Array):void {
                if (list == null) return;
                for (var k:int = 0; k < list.length; k++) {
                    var aid:int = int(list[k][0]);
                    var op:int = int(list[k][1]);
                    var milli:int = int(list[k][2]);
                    var key:uint = (uint(op) << 16) | uint(aid & 0xFFFF);
                    var bIdx:int = int(key % uint(bucketCount));
                    var chain:Array = buckets[bIdx] as Array;
                    var found:Object = null;
                    for (var ci:int = 0; ci < chain.length; ci++) {
                        if (uint(chain[ci].k) == key) { found = chain[ci]; break; }
                    }
                    if (found == null) {
                        if (elemCount + 1 > nextResize) {
                            rehash(elemCount + 1);
                            bIdx = int(key % uint(bucketCount));
                            chain = buckets[bIdx] as Array;
                        }
                        found = { k: key, a: aid, op: op, m: 0 };
                        chain.unshift(found);
                        elemCount++;
                    }
                    found.m = int(found.m) + milli;
                }
            };

            if (shapes != null) {
                for (var i:int = 0; i < shapes.length; i++) {
                    var sh:Object = shapes[i];
                    var sd:Object = shapeById[String(uint(sh.id))];
                    if (sd != null && isShapeComplete(sh)) {
                        addAttrs(sd.attrs as Array);
                        if (sd.hasOwnProperty("mod") && sd.mod != null) {
                            var mn:String = String(sd.mod);
                            if (!modSeen.hasOwnProperty(mn)) {
                                modSeen[mn] = true;
                                mods.push("<font color='#F0C97A'>" + escapeHtml(mn) + "</font>: " + escapeHtml(String(sd.modDesc)));
                            }
                        }
                    }
                    var gs:Array = sh.gems as Array;
                    if (gs != null) {
                        for (var j:int = 0; j < gs.length; j++) {
                            var gd:Object = gemById[String(uint(gs[j].id))];
                            if (gd != null) addAttrs(gd.attrs as Array);
                        }
                    }
                }
            }

            var stats:Array = [];
            for (var bi2:int = 0; bi2 < bucketCount; bi2++) {
                var ch:Array = buckets[bi2] as Array;
                for (var ci2:int = 0; ci2 < ch.length; ci2++) {
                    var e:Object = ch[ci2];
                    if (int(e.m) == 0) continue;
                    stats.push(formatSingleAttrHtml(int(e.a), int(e.op), int(e.m)));
                }
            }
            return { stats: stats, passives: mods };
        }

        private function nativeAttrColor(aid:int):String {
            // Exact Waystone RGB table from Dawngate.exe @ 0x4a7c40
            switch (aid) {
                case 0:  return "#55FF55"; // Power
                case 1:  return "#BFFFD4"; // Mastery
                case 2:  return "#FF2929"; // Health
                case 4:  return "#FF5561"; // Health Regeneration
                case 11: return "#55D9FF"; // Movement Speed
                case 16: return "#5555FF"; // Haste
                case 18: return "#E3E3A3"; // Cooldown Reduction
                case 24: return "#FF8800"; // Armor
                case 25: return "#9545D5"; // Magic Resistance
                case 30: return "#47CC82"; // Defense Penetration
                case 64: return "#FFE656"; // Lifedrain
                case 69: return "#E3E3A3"; // Vim per 5s
                case 70: return "#E3E3A3"; // Experience Gain
            }
            return "#EDE0AE";
        }

        private function formatPageDescHtml(shapes:Array):String {
            var res:Object = computeSummaryArrays(shapes);
            var stats:Array = res.stats as Array;
            var passives:Array = res.passives as Array;
            var lines:Array = stats.slice();
            for (var i:int = 0; i < passives.length; i++) {
                if (lines.length > 0) lines.push("");
                lines.push(String(passives[i]));
            }
            if (lines.length == 0) {
                return "<font color='#8C8472'>No stats or passives active.</font>";
            }
            return lines.join("<br/>");
        }

        private function formatAttrValue(aid:int, op:int, milli:int):String {
            var isFracPct:Boolean = (op == 2 || aid == 11 || aid == 18 || aid == 64);
            var isDirectPct:Boolean = (aid == 70 && op == 1);
            var v:Number = isFracPct ? (milli / 10.0) : (milli / 1000.0);
            var r:Number = Math.round(v * 100) / 100;
            var s:String = String(r);
            return (r >= 0 ? "+" : "") + s + ((isFracPct || isDirectPct) ? "%" : "");
        }

        private function formatSingleAttrHtml(aid:int, op:int, milli:int):String {
            var am:Object = attrMeta[String(aid)];
            var label:String = (am != null) ? String(am.n) : ("Stat " + aid);
            var col:String = nativeAttrColor(aid);
            var val:String = formatAttrValue(aid, op, milli);
            return "<font color='" + col + "'>" + val + "</font> " + escapeHtml(label);
        }

        private function formatCompactAttrs(attrs:Array):String {
            if (attrs == null || attrs.length == 0) return "";
            var parts:Array = [];
            for (var i:int = 0; i < attrs.length; i++) {
                var aid:int = int(attrs[i][0]);
                var am:Object = attrMeta[String(aid)];
                var nm:String = (am != null) ? String(am.n) : "";
                if (nm == "Magic Resistance") nm = "Magic Resist";
                else if (nm == "Health Regeneration") nm = "HP Regen";
                else if (nm == "Cooldown Reduction") nm = "CDR";
                else if (nm == "Defense Penetration") nm = "Def Pen";
                else if (nm == "Movement Speed") nm = "Move Spd";
                else if (nm == "Experience Gain") nm = "XP Gain";
                parts.push(formatAttrValue(aid, int(attrs[i][1]), int(attrs[i][2])) + " " + nm);
            }
            return parts.join(", ");
        }

        // =====================================================================
        // CATALOG & SHORT-LIVED TCP UI CHANNEL (Channel/dgchannel.json)
        // =====================================================================
        private function loadCatalog():void {
            if (catalogLoaded || catalogLoading) return;
            catalogLoading = true;
            var l:URLLoader = new URLLoader();
            l.addEventListener(Event.COMPLETE, function(ev:Event):void {
                catalogLoading = false;
                try {
                    var doc:Object = jsonDecode(String(l.data));
                    if (doc != null && doc.shapes != null && doc.gems != null) {
                        attrMeta = doc.attrs != null ? doc.attrs : {};
                        shapesList = doc.shapes as Array;
                        gemsList = doc.gems as Array;
                        shapeById = {};
                        gemById = {};
                        nativeShapeCache = {};
                        nativeGemCache = {};
                        var i:int;
                        for (i = 0; i < shapesList.length; i++) shapeById[String(uint(shapesList[i].id))] = shapesList[i];
                        for (i = 0; i < gemsList.length; i++) gemById[String(uint(gemsList[i].id))] = gemsList[i];
                        catalogLoaded = true;
                        checkPendingAfterReady();
                    }
                } catch (err:Error) {}
            });
            l.addEventListener(IOErrorEvent.IO_ERROR, function(ev:Event):void { catalogLoading = false; });
            l.addEventListener(SecurityErrorEvent.SECURITY_ERROR, function(ev:Event):void { catalogLoading = false; });
            try { l.load(new URLRequest(CATALOG_PATH)); } catch (err:Error) { catalogLoading = false; }
        }

        private function loadChannelConfig():void {
            if (cfgLoaded || cfgLoading) return;
            cfgLoading = true;
            var l:URLLoader = new URLLoader();
            l.addEventListener(Event.COMPLETE, function(ev:Event):void {
                cfgLoading = false;
                var lines:Array = String(l.data).split("\n");
                if (lines.length >= 3 && trimEdges(String(lines[0])) == CHANNEL_MAGIC) {
                    for (var i:int = 1; i < lines.length; i++) {
                        var ln:String = trimEdges(String(lines[i]));
                        var tab:int = ln.indexOf("\t");
                        if (tab > 0) {
                            var k:String = ln.substring(0, tab);
                            var v:String = ln.substring(tab + 1);
                            if (k == "host") cfgHost = v;
                            else if (k == "port") cfgPort = parseInt(v, 10);
                        }
                    }
                    if (cfgHost != null && cfgHost.length > 0 && cfgPort > 0) {
                        cfgLoaded = true;
                        pumpRequestQueue();
                    }
                }
            });
            l.addEventListener(IOErrorEvent.IO_ERROR, function(ev:Event):void { cfgLoading = false; });
            l.addEventListener(SecurityErrorEvent.SECURITY_ERROR, function(ev:Event):void { cfgLoading = false; });
            try { l.load(new URLRequest(CHANNEL_CFG)); } catch (err:Error) { cfgLoading = false; }
        }

        private function getLocalPersonaName():String {
            try {
                var cmCls:Object = getDefinitionByName("maxis.chat.manager.ChatManager");
                if (cmCls != null) {
                    var cm:Object = cmCls["GetChatManager"]();
                    if (cm != null) {
                        var p:Object = cm.GetLocalPersona();
                        if (p != null && p.m_persona != null && String(p.m_persona).length > 0) {
                            return String(p.m_persona);
                        }
                    }
                }
            } catch (e1:Error) {}
            try {
                var u:Object = ExternalInterface.call("MaxisChat.GetLocalUser");
                if (u != null) {
                    if (u is String && String(u).length > 0) return String(u);
                    if ("m_persona" in u && u["m_persona"] != null && String(u["m_persona"]).length > 0) {
                        return String(u["m_persona"]);
                    }
                }
            } catch (e2:Error) {}
            try {
                var r0:Object = getProp(ssRoot, "mcBlueRow0");
                var nm:Object = getProp(r0, "mcName");
                if (nm != null && "text" in nm && String(nm["text"]).length > 0) {
                    return trimEdges(String(nm["text"]));
                }
            } catch (e3:Error) {}
            return "";
        }

        private function fetchServerState(force:Boolean):void {
            if (stateLoading) return;
            if (stateLoaded && !force) return;
            stateLoading = true;
            enqueueChannelCall("perk.get", {}, "perk.state",
                function(data:Object):void {
                    stateLoading = false;
                    if (data != null && data.pages is Array) {
                        pagesList = data.pages as Array;
                        pagesById = {};
                        for (var i:int = 0; i < pagesList.length; i++) {
                            pagesById[String(uint(pagesList[i].id))] = pagesList[i];
                        }
                        ownedMap = (data.owned != null) ? data.owned : {};
                        stateLoaded = true;
                        pagesFresh = true;
                        repairNativePages(true);
                        checkPendingAfterReady();
                    }
                },
                function(err:String):void {
                    stateLoading = false;
                    if (pendingCopyAfterFetch || pendingApplyCodeAfterFetch.length > 0 || pendingOpenModalAfterFetch) {
                        pendingCopyAfterFetch = false;
                        pendingApplyCodeAfterFetch = "";
                        pendingOpenModalAfterFetch = false;
                        showInlineToast("Server sync failed (" + err + ")", 0x2B1212, 0xB84646, 0xFFCCCC);
                    }
                }
            );
        }

        private function checkPendingAfterReady():void {
            if (pendingCopyAfterFetch && stateLoaded) {
                pendingCopyAfterFetch = false;
                doInlineCopy();
            }
            if (pendingApplyCodeAfterFetch.length > 0 && stateLoaded && catalogLoaded) {
                var raw:String = pendingApplyCodeAfterFetch;
                pendingApplyCodeAfterFetch = "";
                var dec:Array = decodeLoadout(raw);
                if (dec != null) applyDecodedToActivePage(dec);
            }
            if (pendingOpenModalAfterFetch && stateLoaded && catalogLoaded) {
                pendingOpenModalAfterFetch = false;
                if (isPhase2Active()) openPerksModal();
            }
        }

        private function savePageToServer(pageId:uint, pageName:String, shapes:Array, onOk:Function, onErr:Function):void {
            var payload:Object = { id: pageId, name: pageName, shapes: cloneWireShapes(shapes) };
            enqueueChannelCall("perk.save", payload, "perk.saved",
                function(data:Object):void {
                    if (data != null && data.ok === true && data.page != null) {
                        var sp:Object = data.page;
                        var key:String = String(uint(sp.id));
                        pagesById[key] = sp;
                        savedHere[key] = true;
                        for (var i:int = 0; i < pagesList.length; i++) {
                            if (uint(pagesList[i].id) == uint(sp.id)) {
                                pagesList[i] = sp;
                                break;
                            }
                        }
                        writeSyncSharedObject(sp);
                        updateNativePerkRolePage(sp, true);
                        if (onOk != null) onOk(sp);
                    } else {
                        var why:String = (data != null && data.err != null) ? String(data.err) : "rejected";
                        if (onErr != null) onErr(why);
                    }
                },
                onErr
            );
        }

        private function enqueueChannelCall(method:String, args:Object, expectEvent:String, onOk:Function, onErr:Function):void {
            reqQueue.push({ method: method, args: args, expect: expectEvent, onOk: onOk, onErr: onErr });
            if (!cfgLoaded) {
                loadChannelConfig();
                return;
            }
            pumpRequestQueue();
        }

        private function pumpRequestQueue():void {
            if (activeReq != null || reqQueue.length == 0 || !cfgLoaded) return;
            activeReq = reqQueue.shift();
            sockInbox = "";
            sockHelloSent = false;
            sockCallSent = false;
            sockStartMs = getTimer();

            activeSock = new Socket();
            activeSock.addEventListener(Event.CONNECT, onSockConnect, false, 0, false);
            activeSock.addEventListener(ProgressEvent.SOCKET_DATA, onSockData, false, 0, false);
            activeSock.addEventListener(IOErrorEvent.IO_ERROR, onSockErr, false, 0, false);
            activeSock.addEventListener(SecurityErrorEvent.SECURITY_ERROR, onSockErr, false, 0, false);
            try {
                activeSock.connect(cfgHost, cfgPort);
            } catch (err:Error) {
                failActiveReq("connect error");
            }
        }

        private function onSockConnect(e:Event):void {
            if (activeSock == null || sockHelloSent) return;
            sockHelloSent = true;
            var persona:String = getLocalPersonaName();
            writeSockLine(jsonEncode({ call: "hello", args: { protocol: 1, name: persona } }));
        }

        private function writeSockLine(line:String):void {
            if (activeSock == null || !activeSock.connected) return;
            try {
                activeSock.writeUTFBytes(line + "\n");
                activeSock.flush();
            } catch (err:Error) {
                failActiveReq("write failed");
            }
        }

        private function onSockData(e:ProgressEvent):void {
            while (activeSock != null && activeSock.bytesAvailable > 0) {
                var c:String = activeSock.readUTFBytes(1);
                if (c.length == 0) return;
                if (c != "\n") {
                    sockInbox += c;
                    if (sockInbox.length >= 65536) {
                        failActiveReq("line too long");
                        return;
                    }
                    continue;
                }
                var line:String = sockInbox;
                sockInbox = "";
                handleSockLine(line);
                if (activeSock == null) return;
            }
        }

        private function handleSockLine(line:String):void {
            if (activeReq == null) return;
            var msg:Object = null;
            try { msg = jsonDecode(line); } catch (err:Error) { return; }
            if (msg == null || !("event" in msg)) return;
            var evName:String = String(msg["event"]);
            var evData:Object = ("data" in msg) ? msg["data"] : null;

            if (evName == "refused") {
                var reason:String = (evData != null && "reason" in evData) ? String(evData["reason"]) : "refused";
                failActiveReq(reason);
                return;
            }
            if (evName == "hello" && !sockCallSent) {
                sockCallSent = true;
                writeSockLine(jsonEncode({ call: activeReq.method, args: activeReq.args }));
                return;
            }
            if (evName == activeReq.expect) {
                var doneCb:Function = activeReq.onOk;
                closeActiveSocket();
                activeReq = null;
                if (doneCb != null) doneCb(evData);
                pumpRequestQueue();
            }
        }

        private function onSockErr(e:Event):void {
            failActiveReq("connection error");
        }

        private function pollSocket():void {
            if (activeReq == null) return;
            if (activeSock == null || !activeSock.connected) {
                failActiveReq("disconnected");
                return;
            }
            if (getTimer() - sockStartMs > 6000) {
                failActiveReq("timed out");
            }
        }

        private function failActiveReq(why:String):void {
            var errCb:Function = (activeReq != null) ? activeReq.onErr : null;
            closeActiveSocket();
            activeReq = null;
            if (errCb != null) errCb(why);
            pumpRequestQueue();
        }

        private function closeActiveSocket():void {
            if (activeSock == null) return;
            try {
                activeSock.removeEventListener(Event.CONNECT, onSockConnect);
                activeSock.removeEventListener(ProgressEvent.SOCKET_DATA, onSockData);
                activeSock.removeEventListener(IOErrorEvent.IO_ERROR, onSockErr);
                activeSock.removeEventListener(SecurityErrorEvent.SECURITY_ERROR, onSockErr);
                if (activeSock.connected) activeSock.close();
            } catch (err:Error) {}
            activeSock = null;
            sockInbox = "";
        }

        // =====================================================================
        // SHARED OBJECT SYNC FOR MAIN MENU Perks.gfx (LoadoutShare.as)
        // =====================================================================
        private function writeSyncSharedObject(savedPage:Object):void {
            try {
                var so:SharedObject = SharedObject.getLocal(SYNC_SO_NAME, "/");
                if (so.data.pages == null) so.data.pages = {};
                var codecShapes:Array = wireShapesToCodec(savedPage.shapes as Array);
                so.data.pages[String(uint(savedPage.id))] = {
                    id: uint(savedPage.id),
                    name: String(savedPage.name),
                    ver: uint(savedPage.ver),
                    code: encodeLoadout(codecShapes),
                    ts: (new Date()).time
                };
                so.flush();
            } catch (err:Error) {}
        }

        // =====================================================================
        // LOADOUT CODE HELPERS & SHAPE CONVERTERS
        // =====================================================================
        private function filterDecodedForOwned(decoded:Array):Object {
            var used:Object = {};
            var occ:Array = [0,0,0,0, 0,0,0,0, 0,0,0,0, 0,0,0,0];
            var out:Array = [];
            var placedS:int = 0, placedG:int = 0, skipS:int = 0, skipG:int = 0;

            for (var i:int = 0; i < decoded.length; i++) {
                var sh:Object = decoded[i];
                var cid:uint = uint(sh.catalogId);
                var sd:Object = shapeById[String(cid)];
                var haveS:int = ownedMap.hasOwnProperty(String(cid)) ? int(ownedMap[String(cid)]) : 0;
                var usedS:int = used.hasOwnProperty(String(cid)) ? int(used[String(cid)]) : 0;
                var cell:int = int(sh.cell);
                var rot:int = int(sh.rot) & 3;
                if (sd == null || usedS >= haveS || !canPlaceShape(sd, cell, rot, occ)) {
                    skipS++;
                    continue;
                }
                used[String(cid)] = usedS + 1;
                var col:int = cell & 3;
                var row:int = cell >> 2;
                var cells:Array = sd.cells as Array;
                for (var c:int = 0; c < cells.length; c++) {
                    var rc:Object = rotCell(col, row, int(cells[c][0]), int(cells[c][1]), int(cells[c][2]), rot);
                    occ[rc.y * 4 + rc.x] |= rc.m;
                }
                placedS++;

                var socks:Array = sd.socks as Array;
                var outGems:Array = [];
                var seenSock:Object = {};
                var gs:Array = sh.gems as Array;
                if (gs != null) {
                    for (var j:int = 0; j < gs.length; j++) {
                        var gcid:uint = uint(gs[j].catalogId);
                        var sidx:int = int(gs[j].sockIdx);
                        var haveG:int = ownedMap.hasOwnProperty(String(gcid)) ? int(ownedMap[String(gcid)]) : 0;
                        var usedG:int = used.hasOwnProperty(String(gcid)) ? int(used[String(gcid)]) : 0;
                        if (!gemById.hasOwnProperty(String(gcid)) || sidx < 0 || sidx >= socks.length ||
                            seenSock.hasOwnProperty(String(sidx)) || usedG >= haveG) {
                            skipG++;
                            continue;
                        }
                        used[String(gcid)] = usedG + 1;
                        seenSock[String(sidx)] = true;
                        outGems.push({ id: gcid, s: sidx });
                        placedG++;
                    }
                }
                out.push({ id: cid, cell: cell, rot: rot, gems: outGems });
            }
            return { shapes: out, placedShapes: placedS, placedGems: placedG, skippedShapes: skipS, skippedGems: skipG };
        }

        private function wireShapesToDraft(shapes:Array):Array {
            var out:Array = [];
            if (shapes == null) return out;
            for (var i:int = 0; i < shapes.length; i++) {
                var sh:Object = shapes[i];
                out.push({
                    instId: nextInstId++,
                    id: uint(sh.id),
                    cell: int(sh.cell),
                    rot: int(sh.rot) & 3,
                    gems: cloneGems(sh.gems as Array)
                });
            }
            return out;
        }

        private function draftShapesToWire(shapes:Array):Array {
            var out:Array = [];
            if (shapes == null) return out;
            for (var i:int = 0; i < shapes.length; i++) {
                var sh:Object = shapes[i];
                out.push({
                    id: uint(sh.id),
                    cell: int(sh.cell),
                    rot: int(sh.rot) & 3,
                    gems: cloneGems(sh.gems as Array)
                });
            }
            return out;
        }

        private function cloneSingleDraftShape(sh:Object):Object {
            return {
                instId: uint(sh.instId),
                id: uint(sh.id),
                cell: int(sh.cell),
                rot: int(sh.rot) & 3,
                gems: cloneGems(sh.gems as Array)
            };
        }

        private function cloneDraftShapes(shapes:Array):Array {
            var out:Array = [];
            if (shapes == null) return out;
            for (var i:int = 0; i < shapes.length; i++) out.push(cloneSingleDraftShape(shapes[i]));
            return out;
        }

        private function wireShapesToCodec(shapes:Array):Array {
            var out:Array = [];
            if (shapes == null) return out;
            for (var i:int = 0; i < shapes.length; i++) {
                var sh:Object = shapes[i];
                var gems:Array = [];
                var gs:Array = sh.gems as Array;
                if (gs != null) {
                    for (var j:int = 0; j < gs.length; j++) {
                        gems.push({ sockIdx: int(gs[j].s), catalogId: uint(gs[j].id) });
                    }
                }
                out.push({ catalogId: uint(sh.id), cell: int(sh.cell), rot: int(sh.rot) & 3, gems: gems });
            }
            return out;
        }

        private function cloneGems(gs:Array):Array {
            var out:Array = [];
            if (gs == null) return out;
            for (var j:int = 0; j < gs.length; j++) {
                out.push({ id: uint(gs[j].id), s: int(gs[j].s) });
            }
            return out;
        }

        private function cloneWireShapes(shapes:Array):Array {
            var out:Array = [];
            if (shapes == null) return out;
            for (var i:int = 0; i < shapes.length; i++) {
                var sh:Object = shapes[i];
                out.push({
                    id: uint(sh.id),
                    cell: int(sh.cell),
                    rot: int(sh.rot) & 3,
                    gems: cloneGems(sh.gems as Array)
                });
            }
            return out;
        }

        private function countTotalGems(shapes:Array):int {
            var n:int = 0;
            if (shapes == null) return 0;
            for (var i:int = 0; i < shapes.length; i++) {
                var gs:Array = shapes[i].gems as Array;
                if (gs != null) n += gs.length;
            }
            return n;
        }

        private function findPageById(pid:uint):Object {
            if (pid > 0 && pagesById.hasOwnProperty(String(pid))) return pagesById[String(pid)];
            if (pagesList.length > 0) return pagesList[0];
            return null;
        }

        // =====================================================================
        // BIT-PACKED PREFIX-FREE BASE62 v2 CODEC (matches LoadoutShare.as)
        // =====================================================================
        private function crc8(bytes:Array):uint {
            var crc:uint = 0xA5;
            for (var i:int = 0; i < bytes.length; i++) {
                crc ^= (uint(bytes[i]) & 0xFF);
                for (var b:int = 0; b < 8; b++) {
                    crc = ((crc & 0x80) != 0) ? (((crc << 1) ^ 0x07) & 0xFF) : ((crc << 1) & 0xFF);
                }
            }
            return crc;
        }

        private function encodeLoadout(shapes:Array):String {
            var canon:Array = shapes.slice();
            canon.sort(function(a:Object, b:Object):int {
                if (a.cell != b.cell) return a.cell - b.cell;
                if (a.rot != b.rot) return a.rot - b.rot;
                if (uint(a.catalogId) < uint(b.catalogId)) return -1;
                if (uint(a.catalogId) > uint(b.catalogId)) return 1;
                return 0;
            });
            if (canon.length > 16) canon.length = 16;

            var bytes:Array = [];
            var cur:uint = 0;
            var nbits:int = 0;
            var writeBits:Function = function(val:uint, bits:int):void {
                for (var bi:int = bits - 1; bi >= 0; bi--) {
                    cur = (cur << 1) | ((val >>> bi) & 1);
                    nbits++;
                    if (nbits == 8) { bytes.push(cur & 0xFF); cur = 0; nbits = 0; }
                }
            };

            writeBits(2, 3);
            writeBits(uint(canon.length), 5);
            for (var i:int = 0; i < canon.length; i++) {
                var s:Object = canon[i];
                var cid:uint = uint(s.catalogId);
                var sKey:String = String(cid);
                if (shapeIdToIdx.hasOwnProperty(sKey)) writeBits(uint(shapeIdToIdx[sKey]), 7);
                else { writeBits(127, 7); writeBits(cid, 32); }
                writeBits(uint(s.cell) & 0xF, 4);
                writeBits(uint(s.rot) & 0x3, 2);

                var gems:Array = (s.gems as Array).slice();
                gems.sort(function(ga:Object, gb:Object):int { return ga.sockIdx - gb.sockIdx; });
                if (gems.length > 7) gems.length = 7;
                writeBits(uint(gems.length), 3);
                if (gems.length > 0) {
                    var isSeq:Boolean = true;
                    for (var sc:int = 0; sc < gems.length; sc++) {
                        if (int(gems[sc].sockIdx) != sc) { isSeq = false; break; }
                    }
                    writeBits(isSeq ? 1 : 0, 1);
                    for (var j:int = 0; j < gems.length; j++) {
                        var g:Object = gems[j];
                        if (!isSeq) writeBits(uint(g.sockIdx) & 0x7, 3);
                        var gcid:uint = uint(g.catalogId);
                        var gKey:String = String(gcid);
                        if (gemIdToIdx.hasOwnProperty(gKey)) writeBits(uint(gemIdToIdx[gKey]), 4);
                        else { writeBits(15, 4); writeBits(gcid, 32); }
                    }
                }
            }
            if (nbits > 0) bytes.push((cur << (8 - nbits)) & 0xFF);
            bytes.push(crc8(bytes));
            return b62Encode(bytes);
        }

        private function decodeLoadout(code:String):Array {
            var raw:Array = b62Decode(code);
            if (raw == null || raw.length < 2) return null;
            var payload:Array = raw.slice(0, raw.length - 1);
            if (crc8(payload) != (uint(raw[raw.length - 1]) & 0xFF)) return null;

            var bitpos:int = 0;
            var totalBits:int = payload.length * 8;
            var overflow:Boolean = false;
            var readBits:Function = function(bits:int):uint {
                if (bitpos + bits > totalBits) { overflow = true; return 0; }
                var v:uint = 0;
                for (var bi:int = 0; bi < bits; bi++) {
                    v = (v << 1) | ((uint(payload[bitpos >> 3]) >>> (7 - (bitpos & 7))) & 1);
                    bitpos++;
                }
                return v;
            };

            var ver:uint = readBits(3);
            if (overflow || ver != 2) return null;
            var nShapes:int = int(readBits(5));
            if (overflow || nShapes > 16) return null;

            var out:Array = [];
            for (var i:int = 0; i < nShapes; i++) {
                var sc:uint = readBits(7);
                var cid:uint = (sc == 127) ? readBits(32) : (sc < SHAPE_IDS.length ? uint(SHAPE_IDS[sc]) : 0);
                if (cid == 0) return null;
                var cell:int = int(readBits(4));
                var rot:int = int(readBits(2));
                var nGems:int = int(readBits(3));
                if (overflow || cell > 15 || rot > 3 || nGems > 7) return null;
                var gems:Array = [];
                if (nGems > 0) {
                    var isSeq:uint = readBits(1);
                    if (overflow) return null;
                    for (var j:int = 0; j < nGems; j++) {
                        var sidx:int = (isSeq == 1) ? j : int(readBits(3));
                        var gc:uint = readBits(4);
                        var gcid:uint = (gc == 15) ? readBits(32) : (gc < GEM_IDS.length ? uint(GEM_IDS[gc]) : 0);
                        if (overflow || gcid == 0 || sidx > 7) return null;
                        gems.push({ sockIdx: sidx, catalogId: gcid });
                    }
                }
                out.push({ catalogId: cid, cell: cell, rot: rot, gems: gems });
            }
            if (overflow) return null;
            var rem:int = totalBits - bitpos;
            if (rem >= 8) return null;
            if (rem > 0 && readBits(rem) != 0) return null;
            return out;
        }

        private function b62Encode(rawBytes:Array):String {
            var num:Array = rawBytes.slice();
            var chars:Array = [];
            while (num.length > 0) {
                var next:Array = [];
                var rem:int = 0;
                for (var i:int = 0; i < num.length; i++) {
                    var acc:int = (rem << 8) | (int(num[i]) & 0xFF);
                    var q:int = int(acc / 62);
                    rem = acc - q * 62;
                    if (next.length > 0 || q > 0) next.push(q);
                }
                chars.push(B62.charAt(rem));
                num = next;
            }
            if (chars.length == 0) return "0";
            chars.reverse();
            return chars.join("");
        }

        private function b62Decode(s:String):Array {
            if (s == null || s.length < 3 || s.length > 128 || s.charCodeAt(0) == 48) return null;
            var le:Array = [];
            for (var i:int = 0; i < s.length; i++) {
                var dv:* = b62DecodeMap[s.charCodeAt(i)];
                if (dv === undefined) return null;
                var carry:int = int(dv);
                for (var j:int = 0; j < le.length; j++) {
                    var v:int = int(le[j]) * 62 + carry;
                    le[j] = v & 0xFF;
                    carry = v >>> 8;
                }
                while (carry > 0) { le.push(carry & 0xFF); carry >>>= 8; }
            }
            if (le.length < 2) return null;
            le.reverse();
            return le;
        }

        // =====================================================================
        // SELF-CONTAINED MINIMAL JSON ENCODER / DECODER
        // =====================================================================
        private function jsonEncode(v:*):String {
            if (v === null || v === undefined) return "null";
            if (v is Boolean) return v ? "true" : "false";
            if (v is Number) return isFinite(Number(v)) ? String(v) : "0";
            if (v is String) return jsonEscapeString(String(v));
            var parts:Array;
            if (v is Array) {
                var arr:Array = v as Array;
                parts = [];
                for (var i:int = 0; i < arr.length; i++) parts.push(jsonEncode(arr[i]));
                return "[" + parts.join(",") + "]";
            }
            parts = [];
            for (var k:String in v) {
                parts.push(jsonEscapeString(k) + ":" + jsonEncode(v[k]));
            }
            return "{" + parts.join(",") + "}";
        }

        private function jsonEscapeString(s:String):String {
            var out:String = "\"";
            for (var i:int = 0; i < s.length; i++) {
                var c:int = s.charCodeAt(i);
                if (c == 34) out += "\\\"";
                else if (c == 92) out += "\\\\";
                else if (c == 8) out += "\\b";
                else if (c == 12) out += "\\f";
                else if (c == 10) out += "\\n";
                else if (c == 13) out += "\\r";
                else if (c == 9) out += "\\t";
                else if (c < 32 || c > 126) {
                    var hx:String = c.toString(16);
                    while (hx.length < 4) hx = "0" + hx;
                    out += "\\u" + hx;
                } else {
                    out += s.charAt(i);
                }
            }
            return out + "\"";
        }

        private var jpSrc:String = "";
        private var jpPos:int = 0;
        private var jpLen:int = 0;

        private function jsonDecode(s:String):* {
            jpSrc = (s != null) ? s : "";
            jpPos = 0;
            jpLen = jpSrc.length;
            return jpValue();
        }

        private function jpSkipWs():void {
            while (jpPos < jpLen) {
                var c:int = jpSrc.charCodeAt(jpPos);
                if (c == 32 || c == 9 || c == 10 || c == 13) jpPos++;
                else break;
            }
        }

        private function jpValue():* {
            jpSkipWs();
            if (jpPos >= jpLen) return null;
            var c:int = jpSrc.charCodeAt(jpPos);
            if (c == 123) return jpObject();
            if (c == 91) return jpArray();
            if (c == 34) return jpString();
            if (c == 116) { jpPos += 4; return true; }
            if (c == 102) { jpPos += 5; return false; }
            if (c == 110) { jpPos += 4; return null; }
            return jpNumber();
        }

        private function jpObject():Object {
            var obj:Object = {};
            jpPos++;
            jpSkipWs();
            if (jpPos < jpLen && jpSrc.charCodeAt(jpPos) == 125) { jpPos++; return obj; }
            while (jpPos < jpLen) {
                jpSkipWs();
                var k:String = jpString();
                jpSkipWs();
                if (jpPos < jpLen && jpSrc.charCodeAt(jpPos) == 58) jpPos++;
                obj[k] = jpValue();
                jpSkipWs();
                if (jpPos >= jpLen) break;
                var sep:int = jpSrc.charCodeAt(jpPos);
                if (sep == 44) { jpPos++; continue; }
                if (sep == 125) { jpPos++; break; }
                break;
            }
            return obj;
        }

        private function jpArray():Array {
            var arr:Array = [];
            jpPos++;
            jpSkipWs();
            if (jpPos < jpLen && jpSrc.charCodeAt(jpPos) == 93) { jpPos++; return arr; }
            while (jpPos < jpLen) {
                arr.push(jpValue());
                jpSkipWs();
                if (jpPos >= jpLen) break;
                var sep:int = jpSrc.charCodeAt(jpPos);
                if (sep == 44) { jpPos++; continue; }
                if (sep == 93) { jpPos++; break; }
                break;
            }
            return arr;
        }

        private function jpString():String {
            var out:String = "";
            jpPos++;
            while (jpPos < jpLen) {
                var c:int = jpSrc.charCodeAt(jpPos++);
                if (c == 34) return out;
                if (c == 92 && jpPos < jpLen) {
                    var esc:int = jpSrc.charCodeAt(jpPos++);
                    if (esc == 34) out += "\"";
                    else if (esc == 92) out += "\\";
                    else if (esc == 47) out += "/";
                    else if (esc == 98) out += "\b";
                    else if (esc == 102) out += "\f";
                    else if (esc == 110) out += "\n";
                    else if (esc == 114) out += "\r";
                    else if (esc == 116) out += "\t";
                    else if (esc == 117 && jpPos + 4 <= jpLen) {
                        var code:int = parseInt(jpSrc.substr(jpPos, 4), 16);
                        jpPos += 4;
                        out += String.fromCharCode(code);
                    }
                } else {
                    out += String.fromCharCode(c);
                }
            }
            return out;
        }

        private function jpNumber():Number {
            var start:int = jpPos;
            while (jpPos < jpLen) {
                var c:int = jpSrc.charCodeAt(jpPos);
                if ((c >= 48 && c <= 57) || c == 45 || c == 43 || c == 46 || c == 101 || c == 69) jpPos++;
                else break;
            }
            return Number(jpSrc.substring(start, jpPos));
        }

        // =====================================================================
        // GENERAL UI & UTILITY HELPERS
        // =====================================================================
        private function drawPanel(g:Graphics, w:Number, h:Number, bg:uint, a:Number, border:uint):void {
            g.clear();
            g.lineStyle(1, border, 0.95);
            g.beginFill(bg, a);
            g.drawRect(0, 0, w, h);
            g.endFill();
        }

        private function makeLabel(text:String, lx:Number, ly:Number, lw:Number, lh:Number,
                                   size:Number, col:uint, bold:Boolean, align:String):TextField {
            var tf:TextField = new TextField();
            tf.x = lx;
            tf.y = ly;
            tf.width = lw;
            tf.height = lh;
            tf.selectable = false;
            tf.mouseEnabled = false;
            tf.embedFonts = true;
            var fmt:TextFormat = new TextFormat(fontName, size, col, bold);
            fmt.align = align;
            tf.defaultTextFormat = fmt;
            tf.text = text;
            tf.setTextFormat(fmt);
            return tf;
        }

        private function makeFinalizeButton(label:String, bx:Number, by:Number, bw:Number, bh:Number):Sprite {
            var sp:Sprite = new Sprite();
            sp.x = bx;
            sp.y = by;
            sp.buttonMode = true;
            sp.useHandCursor = true;
            sp.mouseChildren = false;
            var gfx:Sprite = new Sprite();
            sp.addChild(gfx);
            var draw:Function = function(over:Boolean, down:Boolean):void {
                var g:Graphics = gfx.graphics;
                g.clear();
                var m:Matrix = new Matrix();
                m.createGradientBox(bw, bh, Math.PI * 0.5, 0, 0);
                var topCol:uint = down ? 0x050608 : (over ? 0x24282E : 0x16191D);
                var botCol:uint = down ? 0x020203 : (over ? 0x0A0C0F : 0x030406);
                g.lineStyle(1, over ? 0x5A626B : 0x363B41, 0.95);
                g.beginGradientFill(GradientType.LINEAR, [topCol, botCol], [0.97, 0.99], [0, 255], m);
                g.drawRect(0, 0, bw, bh);
                g.endFill();
                // Subtle top glass edge hairline matching mcLockIn ("Finalize your selections!")
                g.lineStyle(0, 0, 0);
                g.beginFill(over ? 0x525962 : 0x2F343A, 0.65);
                g.drawRect(1, 1, bw - 2, 1);
                g.endFill();
                // Crisp crimson chevron matching mcLockIn's right arrow
                g.beginFill(over ? 0xE6593C : 0xC63F28, 1);
                g.moveTo(bw - 24, bh * 0.5 - 7);
                g.lineTo(bw - 15, bh * 0.5);
                g.lineTo(bw - 24, bh * 0.5 + 7);
                g.lineTo(bw - 20, bh * 0.5);
                g.lineTo(bw - 24, bh * 0.5 - 7);
                g.endFill();
            };
            draw(false, false);

            // Match mcLockIn's exact native $Body3 (MasonSansAlternate) 18pt white label, optically centered
            var tf:TextField = new TextField();
            tf.x = 0;
            tf.y = 1;
            tf.width = bw - 14;
            tf.height = bh;
            tf.selectable = false;
            tf.mouseEnabled = false;
            tf.embedFonts = true;
            var fmt:TextFormat = new TextFormat("$Body3", 18, 0xFFFFFF, false);
            fmt.align = TextFormatAlign.CENTER;
            tf.defaultTextFormat = fmt;
            tf.text = label;
            tf.setTextFormat(fmt);
            sp.addChild(tf);

            sp.addEventListener(MouseEvent.ROLL_OVER, function(ev:MouseEvent):void { draw(true, false); playInteractEvent(5); }, false, 0, false);
            sp.addEventListener(MouseEvent.ROLL_OUT, function(ev:MouseEvent):void { draw(false, false); playInteractEvent(6); }, false, 0, false);
            sp.addEventListener(MouseEvent.MOUSE_DOWN, function(ev:MouseEvent):void { ev.stopImmediatePropagation(); draw(true, true); playInteractEvent(1); }, false, 0, false);
            sp.addEventListener(MouseEvent.MOUSE_UP, function(ev:MouseEvent):void { draw(true, false); }, false, 0, false);
            sp.addEventListener(MouseEvent.CLICK, function(ev:MouseEvent):void { playInteractEvent(2); }, false, 10, false);
            return sp;
        }

        private function makeButton(label:String, bx:Number, by:Number, bw:Number, bh:Number,
                                    bgNorm:uint, bgOver:uint, bgDown:uint, border:uint, textCol:uint,
                                    fontSize:Number, isBack:Boolean = false):Sprite {
            var sp:Sprite = new Sprite();
            sp.x = bx;
            sp.y = by;
            sp.buttonMode = true;
            sp.useHandCursor = true;
            sp.mouseChildren = false;

            var tf:TextField = makeLabel(label, 0, Math.round((bh - fontSize - 6) * 0.5), bw, bh - 2, fontSize, textCol, true, TextFormatAlign.CENTER);
            sp.addChild(tf);

            var drawState:Function = function(col:uint, bCol:uint):void {
                drawPanel(sp.graphics, bw, bh, col, 0.96, bCol);
            };
            drawState(bgNorm, border);

            sp.addEventListener(MouseEvent.ROLL_OVER, function(ev:MouseEvent):void {
                drawState(bgOver, COL_BORDER_BRIGHT);
                playInteractEvent(5);
            }, false, 0, false);
            sp.addEventListener(MouseEvent.ROLL_OUT, function(ev:MouseEvent):void {
                drawState(bgNorm, border);
                playInteractEvent(6);
            }, false, 0, false);
            sp.addEventListener(MouseEvent.MOUSE_DOWN, function(ev:MouseEvent):void {
                ev.stopImmediatePropagation();
                drawState(bgDown, border);
                playInteractEvent(1);
            }, false, 0, false);
            sp.addEventListener(MouseEvent.MOUSE_UP, function(ev:MouseEvent):void {
                drawState(bgOver, COL_BORDER_BRIGHT);
            }, false, 0, false);
            sp.addEventListener(MouseEvent.CLICK, function(ev:MouseEvent):void {
                playInteractEvent(isBack ? 4 : 2);
            }, false, 10, false);
            return sp;
        }

        private function stopProp(e:Event):void {
            e.stopImmediatePropagation();
        }

        private function getProp(obj:Object, key:String):Object {
            if (obj == null) return null;
            try {
                if (key in obj) {
                    var v:* = obj[key];
                    return (v === undefined) ? null : v;
                }
            } catch (err:Error) {}
            return null;
        }

        private function trimAll(s:String):String {
            if (s == null) return "";
            var out:String = "";
            for (var i:int = 0; i < s.length; i++) {
                if (s.charCodeAt(i) > 32) out += s.charAt(i);
            }
            return out;
        }

        private function trimEdges(s:String):String {
            if (s == null) return "";
            var a:int = 0;
            var b:int = s.length - 1;
            while (a <= b && s.charCodeAt(a) <= 32) a++;
            while (b >= a && s.charCodeAt(b) <= 32) b--;
            return (a <= b) ? s.substring(a, b + 1) : "";
        }

        private function escapeHtml(s:String):String {
            if (s == null) return "";
            return s.split("&").join("&amp;").split("<").join("&lt;").split(">").join("&gt;");
        }
    }
}

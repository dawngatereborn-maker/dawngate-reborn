// Dawngate Reborn - Self-Contained Loadout Share Widget (Compact Prefix-Free Base62 Codes).
//
// Injected cleanly into UI/Scaleform/Battlegrounds/Perks.gfx (charID=2002, depth=2002).
// Anchored right above mcSummaryWindow (x=1026, y=2, w=322, h=26), aligned with mcLoadoutField
// and mcLoadoutList in Dawngate's native dark-gold theme.
//
// Format (v2 Base62, pure 0-9A-Za-z, double-click selectable):
//   MSB-first bitstream:
//     - 3 bits : version = 2 (0b010 -> byte[0] is always 0x40..0x5F, never 0x00)
//     - 5 bits : numShapes (0..16)
//     For each Spiritstone (sorted canonically by cell, rot, catalogId):
//       - 7 bits : shapeIdx (0..86 in SHAPE_IDS, or 127 + 32-bit raw catalogId)
//       - 4 bits : cell (0..15)
//       - 2 bits : rot (0..3)
//       - 3 bits : numGems (0..7)
//       If numGems > 0:
//         - 1 bit : sequentialSockets (1 = sockets 0..numGems-1 in order, 0 = explicit 3-bit sockIdx)
//         For each socketed Spark (sorted by sockIdx):
//           - [if !sequentialSockets] 3 bits : sockIdx (0..7)
//           - 4 bits : gemIdx (0..14 in GEM_IDS, or 15 + 32-bit raw catalogId)
//   Zero-pad to byte boundary -> payload.
//   Append 8-bit CRC-8 (poly=0x07, init=0xA5) over payload.
//   Encode [payload..., crc8] as big-endian Base62 (0-9A-Za-z).
package {
    import flash.display.DisplayObject;
    import flash.display.DisplayObjectContainer;
    import flash.display.Graphics;
    import flash.display.MovieClip;
    import flash.display.Sprite;
    import flash.events.Event;
    import flash.events.FocusEvent;
    import flash.events.KeyboardEvent;
    import flash.events.MouseEvent;
    import flash.external.ExternalInterface;
    import flash.system.System;
    import flash.text.TextField;
    import flash.text.TextFieldType;
    import flash.text.TextFormat;
    import flash.text.TextFormatAlign;
    import flash.ui.Keyboard;
    import flash.utils.getTimer;

    public class LoadoutShare extends MovieClip {
        private static const PLACEHOLDER:String = "Paste loadout code...";
        private static const B62:String = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz";

        // Canonical ascending Spiritstone catalogID table (87 entries, matches loadout_code.py)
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

        // Canonical ascending Spark catalogID table (15 entries, matches loadout_code.py)
        private static const GEM_IDS:Array = [
            279208832,279208833,279208834,279208835,279208836,279208837,279208838,279208839,
            279739442,280536869,281832550,281832551,281832552,281832553,281832554
        ];

        private var sync:LoadoutSync = new LoadoutSync();
        private var changed:Object = {};        // page id -> the page as Shaper select saved it (LoadoutSync)
        private var lastSynced:Object = null;
        private var edited:Boolean = false;     // the mouse was used since this page came up: its stones may be the player's
        private var shown:Boolean = false;
        private var lookIn:int = 0;

        private var shapeIdToIdx:Object = null;
        private var gemIdToIdx:Object = null;
        private var b62DecodeMap:Object = null;

        private var initialized:Boolean = false;
        private var adjustedSummary:Boolean = false;
        private var initFrames:int = 0;
        private var perks:DisplayObjectContainer = null;

        private var bar:Sprite = null;
        private var inputBg:Sprite = null;
        private var inputTf:TextField = null;
        private var copyBtn:Sprite = null;
        private var applyBtn:Sprite = null;
        private var toastSprite:Sprite = null;
        private var toastTf:TextField = null;

        private var isPlaceholder:Boolean = true;
        private var isFocused:Boolean = false;
        private var toastUntilMs:int = 0;
        private var fontName:String = "$Body";
        private var lastPageKey:String = "";
        private var pageDrafts:Object = {};
        private var cachedShapeCatToLib:Object = {};
        private var cachedGemCatToLib:Object = {};
        private var cachedShapeLibToCat:Object = {};
        private var cachedGemLibToCat:Object = {};

        // Staggered apply queue (1 Spiritstone + its Sparks every 2 frames so Wwise audio never overflows)
        private var applyQueue:Array = null;
        private var applyIdx:int = 0;
        private var applyCooldown:int = 0;
        private var applyPlacedShapes:int = 0;
        private var applyPlacedGems:int = 0;
        private var applySkippedShapes:int = 0;
        private var applySkippedGems:int = 0;
        private var applyTotalDecoded:int = 0;
        private var applyPageKey:String = "";
        private var applyIsSync:Boolean = false;
        private var applySyncName:String = "";

        private var barW:Number = 303;
        private var barH:Number = 26;
        private var inputX:Number = 4;
        private var inputW:Number = 187;
        private var copyX:Number = 195;
        private var applyX:Number = 249;
        private var btnW:Number = 50;
        private var btnH:Number = 20;

        public function LoadoutShare() {
            super();
            mouseEnabled = false;
            mouseChildren = true;
            buildTables();
            addEventListener(Event.ENTER_FRAME, onFrame, false, 0, false);
        }

        private function buildTables():void {
            shapeIdToIdx = {};
            for (var i:int = 0; i < SHAPE_IDS.length; i++) {
                shapeIdToIdx[String(SHAPE_IDS[i])] = i;
            }
            gemIdToIdx = {};
            for (var j:int = 0; j < GEM_IDS.length; j++) {
                gemIdToIdx[String(GEM_IDS[j])] = j;
            }
            b62DecodeMap = {};
            for (var k:int = 0; k < B62.length; k++) {
                b62DecodeMap[B62.charCodeAt(k)] = k;
            }
        }

        private function onFrame(e:Event):void {
            if (!initialized) {
                initFrames++;
                if (initFrames < 3) return;
                perks = root as DisplayObjectContainer;
                if (perks == null || stage == null) return;
                if (getExt() == null) return;
                initialized = true;
                detectFont();
                buildUI();
                positionBar();
                refreshLibCache();
                lastPageKey = getActivePageKey();
                addEventListener(Event.REMOVED_FROM_STAGE, onGone, false, 0, false);
                return;
            }
            sync.tick();
            if (--lookIn <= 0) {
                lookIn = 15;
                lookIfShown();
            }
            syncActivePage();
            if (applyQueue != null) {
                stepApply();
            }
            if (toastSprite != null && toastSprite.visible && getTimer() >= toastUntilMs) {
                toastSprite.visible = false;
            }
        }

        private function onGone(e:Event):void {
            sync.stop();
            shown = false;
            if (stage != null) stage.removeEventListener(MouseEvent.MOUSE_DOWN, onAnyMouseDown, true);
        }

        private function onAnyMouseDown(e:MouseEvent):void {
            edited = true;
        }

        // The screen came up: what did Shaper select save since? Shaper select's own copy of this screen has its pages from
        // the server anyway.
        private function lookIfShown():void {
            var now:Boolean = stage != null;
            for (var o:DisplayObject = this; now && o != null; o = o.parent) {
                now = o.visible;
            }
            if (now == shown) return;
            shown = now;
            sync.stop();
            changed = {};
            if (!now || inShaperSelect()) return;
            edited = false;
            stage.addEventListener(MouseEvent.MOUSE_DOWN, onAnyMouseDown, true, 0, false);
            sync.ask(onChangedPages);
        }

        private function inShaperSelect():Boolean {
            var ext:Object = getExt();
            return ext != null && ext.hasOwnProperty("isShaperSelect") && ext["isShaperSelect"] === true;
        }

        private function onChangedPages(pages:Array):void {
            for (var i:int = 0; i < pages.length; i++) {
                if (pages[i] != null && pages[i].shapes is Array) changed[String(uint(pages[i].id))] = pages[i];
            }
            checkShaperSelectSync();
        }

        private function getActivePageKey():String {
            try {
                var ld:Object = getProp(perks, "LoadoutsData");
                var selIdx:int = -1;
                var rawIdx:Object = getProp(perks, "mLoadoutSelIdx");
                if (rawIdx != null) {
                    selIdx = int(rawIdx);
                } else {
                    var list:Object = getProp(perks, "mcLoadoutList");
                    var listIdx:Object = getProp(list, "selectedIndex");
                    if (listIdx != null) {
                        selIdx = int(listIdx);
                    }
                }
                if (ld != null) {
                    var n:int = int(ld.length);
                    if (selIdx >= 0 && selIdx < n && ld[selIdx] != null) {
                        var pid:Object = getProp(ld[selIdx], "id");
                        if (pid != null) return "p_" + String(uint(pid));
                    }
                    for (var i:int = 0; i < n; i++) {
                        var it:Object = ld[i];
                        if (it != null && getProp(it, "selected") === true) {
                            var sid:Object = getProp(it, "id");
                            if (sid != null) return "p_" + String(uint(sid));
                        }
                    }
                }
                if (selIdx >= 0) return "idx_" + String(selIdx);
            } catch (err:Error) {}
            return "default";
        }

        private function syncActivePage():void {
            var curKey:String = getActivePageKey();
            if (curKey == lastPageKey) return;

            // Cancel any in-progress staggered apply so stones never spill onto the new page
            if (applyQueue != null) {
                if (applyIsSync && lastSynced != null) changed[String(uint(lastSynced.id))] = lastSynced; // again when it's back
                applyQueue = null;
            }

            // Persist outgoing page's un-applied draft before switching
            if (lastPageKey.length > 0 && inputTf != null) {
                pageDrafts[lastPageKey] = isPlaceholder ? "" : inputTf.text;
            }

            // Unfocus input cleanly when switching pages
            if (isFocused && stage != null && stage.focus == inputTf) {
                stage.focus = null;
            }
            if (toastSprite != null) {
                toastSprite.visible = false;
            }

            lastPageKey = curKey;

            // Restore incoming page's draft (or empty placeholder if none)
            var savedDraft:String = pageDrafts.hasOwnProperty(curKey) ? String(pageDrafts[curKey]) : "";
            if (savedDraft.length > 0) {
                setInputCodeText(savedDraft);
            } else {
                setPlaceholderState(true);
            }
            edited = false;
            checkShaperSelectSync();
        }

        private function extractCurrentBoardShapes():Array {
            refreshLibCache();
            var cl:Object = getProp(perks, "CurrentLoadout");
            var shapes:Array = [];
            if (cl == null) return shapes;
            var n:int = int(cl.length);
            for (var i:int = 0; i < n; i++) {
                var entry:Object = cl[i];
                if (entry == null) continue;
                var sd:Object = getProp(entry, "shapeData");
                var cid:uint = extractCatalogId(sd, cachedShapeLibToCat);
                if (cid == 0) continue;
                var cell:int = int(entry["position"]);
                var rot:int = int(entry["rotation"]) & 3;
                if (cell < 0 || cell > 15) continue;
                var gems:Array = [];
                var gl:Object = getProp(entry, "gemList");
                if (gl != null) {
                    var gn:int = int(gl.length);
                    for (var j:int = 0; j < gn; j++) {
                        var ge:Object = gl[j];
                        if (ge == null) continue;
                        var gd:Object = getProp(ge, "gemData");
                        var gcid:uint = extractCatalogId(gd, cachedGemLibToCat);
                        if (gcid == 0) continue;
                        var rawSock:Object = getProp(ge, "sockIdx");
                        var sidx:int = (rawSock != null) ? int(rawSock) : 0;
                        if (sidx < 0 || sidx > 7) continue;
                        gems.push({ sockIdx: sidx, catalogId: gcid });
                    }
                }
                shapes.push({ catalogId: cid, cell: cell, rot: rot, gems: gems });
            }
            return shapes;
        }

        private function checkShaperSelectSync():void {
            if (applyQueue != null || lastPageKey.indexOf("p_") != 0 || inShaperSelect()) return;
            var pidStr:String = lastPageKey.substring(2);
            if (!changed.hasOwnProperty(pidStr)) return;
            var rec:Object = changed[pidStr];
            delete changed[pidStr];
            lastSynced = rec;
            if (edited) return; // the player was quicker: their stones stay, and their save counts
            try {
                var syncShapes:Array = savedShapes(rec.shapes as Array);
                var syncCode:String = encodeLoadout(syncShapes);
                var syncName:String = (rec.name != null) ? String(rec.name) : "";
                var curCode:String = encodeLoadout(extractCurrentBoardShapes());
                var curName:String = "";
                try {
                    var lf:Object = getProp(perks, "mcLoadoutField");
                    if (lf != null && "text" in lf) curName = String(lf["text"]);
                } catch (nfErr:Error) {}

                if (curCode == syncCode && (syncName.length == 0 || curName == syncName)) {
                    return; // Client already matches server
                }

                var decoded:Array = decodeLoadout(syncCode);
                if (decoded == null) return;
                var ext:Object = getExt();
                if (ext == null) return;

                ext.OnClearLoadout();
                refreshLibCache();
                if (hasMissingCatalogId(decoded)) {
                    try {
                        if ("OnSearchInput" in ext) ext.OnSearchInput("");
                    } catch (sErr:Error) {}
                    refreshLibCache();
                }

                applyQueue = decoded;
                applyIdx = 0;
                applyCooldown = 0;
                applyPlacedShapes = 0;
                applyPlacedGems = 0;
                applySkippedShapes = 0;
                applySkippedGems = 0;
                applyTotalDecoded = decoded.length;
                applyPageKey = lastPageKey;
                applyIsSync = true;
                applySyncName = syncName;
                stepApply();
            } catch (err:Error) {}
        }

        // the server's page as encodeLoadout takes it
        private function savedShapes(list:Array):Array {
            var out:Array = [];
            for (var i:int = 0; i < list.length; i++) {
                var gems:Array = [];
                var gs:Array = list[i].gems as Array;
                for (var j:int = 0; gs != null && j < gs.length; j++) {
                    gems.push({ sockIdx: int(gs[j].s), catalogId: uint(gs[j].id) });
                }
                out.push({ catalogId: uint(list[i].id), cell: int(list[i].cell), rot: int(list[i].rot) & 3, gems: gems });
            }
            return out;
        }

        private function setInputCodeText(txt:String):void {
            isPlaceholder = false;
            var fmt:TextFormat = new TextFormat(fontName, 11, 0xF2E6CA, false);
            fmt.align = TextFormatAlign.LEFT;
            inputTf.defaultTextFormat = fmt;
            inputTf.text = txt;
            inputTf.setTextFormat(fmt);
        }

        private function getExt():Object {
            if (perks == null) return null;
            try {
                if (perks.hasOwnProperty("ext") && perks["ext"] != null) return perks["ext"];
                if (perks.hasOwnProperty("mcPerksGrid") && perks["mcPerksGrid"] != null) {
                    var g:Object = perks["mcPerksGrid"];
                    if (g.hasOwnProperty("ext") && g["ext"] != null) return g["ext"];
                }
            } catch (err:Error) {}
            return null;
        }

        private function detectFont():void {
            try {
                if (perks.hasOwnProperty("mcLoadoutField") && perks["mcLoadoutField"] != null) {
                    var lf:Object = perks["mcLoadoutField"];
                    if (lf.hasOwnProperty("textField") && lf["textField"] is TextField) {
                        var fmt:TextFormat = TextField(lf["textField"]).defaultTextFormat;
                        if (fmt != null && fmt.font != null && fmt.font.length > 0) {
                            fontName = fmt.font;
                        }
                    }
                }
            } catch (err:Error) {}
        }

        private function positionBar():void {
            var bx:Number = 1035;
            var by:Number = 468;
            var trimPx:Number = 34;
            try {
                var sw:Object = getProp(perks, "mcSummaryWindow");
                var saveBtn:DisplayObject = getProp(perks, "mcSaveBtn") as DisplayObject;
                if (saveBtn != null && saveBtn.x > 800) {
                    bx = saveBtn.x;
                }
                if (saveBtn != null && saveBtn.y > 200) {
                    by = saveBtn.y - barH - 4;
                }
                if (!adjustedSummary) {
                    adjustedSummary = true;
                    if (sw != null && sw is DisplayObject) {
                        var swDo:DisplayObject = DisplayObject(sw);
                        if ("setSize" in sw && swDo.height > 120) {
                            sw["setSize"](swDo.width, swDo.height - trimPx);
                        } else if (swDo.height > 120) {
                            swDo.height = swDo.height - trimPx;
                        }
                    }
                    var sumTf:TextField = getProp(perks, "mcSummary") as TextField;
                    if (sumTf != null && sumTf.height > 100) {
                        sumTf.height = sumTf.height - trimPx;
                    }
                    var sb:Object = getProp(perks, "mcSummaryScrollBar");
                    if (sb != null && sb is DisplayObject) {
                        var sbDo:DisplayObject = DisplayObject(sb);
                        if ("setSize" in sb && sbDo.height > 80) {
                            sb["setSize"](sbDo.width, sbDo.height - trimPx);
                        } else if (sbDo.height > 80) {
                            sbDo.height = sbDo.height - trimPx;
                        }
                    }
                }
            } catch (err:Error) {}
            bar.x = bx;
            bar.y = by;
            toastSprite.x = bx;
            toastSprite.y = by - 22;
        }

        private function buildUI():void {
            bar = new Sprite();
            bar.mouseEnabled = true;
            bar.mouseChildren = true;
            drawPanel(bar.graphics, barW, barH, 0x0B1416, 0.94, 0x5E4E30);
            addChild(bar);

            // Input inset background
            inputBg = new Sprite();
            inputBg.x = inputX;
            inputBg.y = 3;
            inputBg.mouseEnabled = false;
            drawInputBg(false);
            bar.addChild(inputBg);

            // Code input TextField
            inputTf = new TextField();
            inputTf.type = TextFieldType.INPUT;
            inputTf.x = inputX + 4;
            inputTf.y = 4;
            inputTf.width = inputW - 8;
            inputTf.height = 18;
            inputTf.multiline = false;
            inputTf.wordWrap = false;
            inputTf.maxChars = 160;
            inputTf.embedFonts = true;
            inputTf.selectable = true;
            setPlaceholderState(true);
            inputTf.addEventListener(FocusEvent.FOCUS_IN, onInputFocusIn, false, 0, false);
            inputTf.addEventListener(FocusEvent.FOCUS_OUT, onInputFocusOut, false, 0, false);
            inputTf.addEventListener(Event.CHANGE, onInputChange, false, 0, false);
            inputTf.addEventListener(KeyboardEvent.KEY_DOWN, onInputKeyDown, false, 0, false);
            inputTf.addEventListener(MouseEvent.MOUSE_DOWN, onInputMouseDown, false, 0, false);
            bar.addChild(inputTf);

            // COPY button
            copyBtn = makeButton("COPY", copyX, 3, btnW, btnH, 0x16292D, 0x223E44, 0x0F1C1F, 0x8C7444, 0xF2E5C4);
            copyBtn.addEventListener(MouseEvent.CLICK, onCopyClick, false, 0, false);
            bar.addChild(copyBtn);

            // APPLY button
            applyBtn = makeButton("APPLY", applyX, 3, btnW, btnH, 0x332712, 0x4A391B, 0x20180B, 0xC8A252, 0xFFF4D4);
            applyBtn.addEventListener(MouseEvent.CLICK, onApplyClick, false, 0, false);
            bar.addChild(applyBtn);

            // Toast notification pill right below bar
            toastSprite = new Sprite();
            toastSprite.mouseEnabled = false;
            toastSprite.mouseChildren = false;
            toastSprite.visible = false;
            toastTf = new TextField();
            toastTf.x = 6;
            toastTf.y = 2;
            toastTf.width = barW - 12;
            toastTf.height = 17;
            toastTf.selectable = false;
            toastTf.mouseEnabled = false;
            toastTf.embedFonts = true;
            toastSprite.addChild(toastTf);
            addChild(toastSprite);
        }

        private function drawPanel(g:Graphics, w:Number, h:Number, bg:uint, a:Number, border:uint):void {
            g.clear();
            g.lineStyle(1, border, 0.95);
            g.beginFill(bg, a);
            g.drawRect(0, 0, w, h);
            g.endFill();
        }

        private function drawInputBg(focused:Boolean):void {
            if (inputBg == null) return;
            drawPanel(inputBg.graphics, inputW, btnH, 0x050A0C, 0.96, focused ? 0xCFA856 : 0x3D3423);
        }

        private function playInteractEvent(evId:int):void {
            try { ExternalInterface.call("Global.OnInteractEvent", evId); } catch (err:Error) {}
        }

        private function makeButton(label:String, bx:Number, by:Number, bw:Number, bh:Number,
                                    bgNorm:uint, bgOver:uint, bgDown:uint, border:uint, textCol:uint):Sprite {
            var sp:Sprite = new Sprite();
            sp.x = bx;
            sp.y = by;
            sp.buttonMode = true;
            sp.useHandCursor = true;
            sp.mouseChildren = false;

            var tf:TextField = new TextField();
            tf.x = 0;
            tf.y = 2;
            tf.width = bw;
            tf.height = bh - 2;
            tf.selectable = false;
            tf.mouseEnabled = false;
            tf.embedFonts = true;
            var fmt:TextFormat = new TextFormat(fontName, 11, textCol, true);
            fmt.align = TextFormatAlign.CENTER;
            tf.defaultTextFormat = fmt;
            tf.text = label;
            sp.addChild(tf);

            var drawState:Function = function(col:uint, bCol:uint):void {
                drawPanel(sp.graphics, bw, bh, col, 0.96, bCol);
            };
            drawState(bgNorm, border);

            sp.addEventListener(MouseEvent.ROLL_OVER, function(ev:MouseEvent):void {
                drawState(bgOver, 0xE6C372);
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
                drawState(bgOver, 0xE6C372);
            }, false, 0, false);
            sp.addEventListener(MouseEvent.CLICK, function(ev:MouseEvent):void {
                playInteractEvent(2);
            }, false, 10, false);
            return sp;
        }

        private function setPlaceholderState(ph:Boolean):void {
            isPlaceholder = ph;
            var fmt:TextFormat = new TextFormat(fontName, 11, ph ? 0x7A7362 : 0xF2E6CA, false);
            fmt.align = TextFormatAlign.LEFT;
            inputTf.defaultTextFormat = fmt;
            if (ph) {
                inputTf.text = PLACEHOLDER;
            }
            inputTf.setTextFormat(fmt);
        }

        private function onInputMouseDown(e:MouseEvent):void {
            e.stopImmediatePropagation();
        }

        private function onInputFocusIn(e:FocusEvent):void {
            isFocused = true;
            drawInputBg(true);
            setEscapeEnabled(false);
            if (isPlaceholder) {
                inputTf.text = "";
                setPlaceholderState(false);
            } else if (inputTf.text.length > 0) {
                inputTf.setSelection(0, inputTf.text.length);
            }
        }

        private function onInputChange(e:Event):void {
            if (!isPlaceholder && lastPageKey.length > 0) {
                pageDrafts[lastPageKey] = inputTf.text;
            }
        }

        private function onInputFocusOut(e:FocusEvent):void {
            isFocused = false;
            drawInputBg(false);
            setEscapeEnabled(true);
            var trimmed:String = trimAll(inputTf.text);
            if (trimmed.length == 0) {
                setPlaceholderState(true);
                if (lastPageKey.length > 0) pageDrafts[lastPageKey] = "";
            } else if (lastPageKey.length > 0) {
                pageDrafts[lastPageKey] = inputTf.text;
            }
        }

        private function onInputKeyDown(e:KeyboardEvent):void {
            if (e.keyCode == Keyboard.ENTER) {
                e.stopImmediatePropagation();
                doApply();
            } else if (e.keyCode == Keyboard.ESCAPE) {
                e.stopImmediatePropagation();
                if (stage != null) stage.focus = null;
            }
        }

        private function setEscapeEnabled(enabled:Boolean):void {
            try {
                var ext:Object = getExt();
                if (ext != null && ext.hasOwnProperty("SetEnableEscape")) {
                    ext.SetEnableEscape(enabled);
                }
            } catch (err:Error) {}
        }

        private function showToast(msg:String, bgCol:uint, borderCol:uint, textCol:uint, durMs:int = 2600):void {
            if (toastSprite == null || toastTf == null) return;
            drawPanel(toastSprite.graphics, barW, 20, bgCol, 0.96, borderCol);
            var fmt:TextFormat = new TextFormat(fontName, 11, textCol, true);
            fmt.align = TextFormatAlign.CENTER;
            toastTf.defaultTextFormat = fmt;
            toastTf.text = msg;
            toastTf.setTextFormat(fmt);
            toastSprite.visible = true;
            toastUntilMs = getTimer() + durMs;
        }

        private function trimAll(s:String):String {
            if (s == null) return "";
            var out:String = "";
            for (var i:int = 0; i < s.length; i++) {
                var ch:int = s.charCodeAt(i);
                if (ch > 32) out += s.charAt(i);
            }
            return out;
        }

        // -------------------------------------------------------------------
        // COPY: CurrentLoadout -> DG1-... -> Clipboard + Input Box
        // -------------------------------------------------------------------
        private function onCopyClick(e:MouseEvent):void {
            e.stopImmediatePropagation();
            try {
                refreshLibCache();
                var cl:Object = getProp(perks, "CurrentLoadout");
                if (cl == null) {
                    showToast("No active loadout found", 0x2B1212, 0xAA4444, 0xFFBBBB);
                    return;
                }

                var shapes:Array = [];
                var totalGems:int = 0;
                var n:int = int(cl.length);
                for (var i:int = 0; i < n; i++) {
                    var entry:Object = cl[i];
                    if (entry == null) continue;
                    var sd:Object = getProp(entry, "shapeData");
                    var cid:uint = extractCatalogId(sd, cachedShapeLibToCat);
                    if (cid == 0) continue;
                    var cell:int = int(entry["position"]);
                    var rot:int = int(entry["rotation"]) & 3;
                    if (cell < 0 || cell > 15) continue;

                    var gems:Array = [];
                    var gl:Object = getProp(entry, "gemList");
                    if (gl != null) {
                        var gn:int = int(gl.length);
                        for (var j:int = 0; j < gn; j++) {
                            var ge:Object = gl[j];
                            if (ge == null) continue;
                            var gd:Object = getProp(ge, "gemData");
                            var gcid:uint = extractCatalogId(gd, cachedGemLibToCat);
                            if (gcid == 0) continue;
                            var rawSock:Object = getProp(ge, "sockIdx");
                            var sidx:int = (rawSock != null) ? int(rawSock) : 0;
                            if (sidx < 0 || sidx > 7) continue;
                            gems.push({ sockIdx: sidx, catalogId: gcid });
                            totalGems++;
                        }
                    }
                    shapes.push({ catalogId: cid, cell: cell, rot: rot, gems: gems });
                }

                var code:String = encodeLoadout(shapes);
                try {
                    System.setClipboard(code);
                } catch (clipErr:Error) {}

                showToast("Copied! (" + shapes.length + " stones, " + totalGems + " sparks)", 0x102819, 0x4EA868, 0xC6F7D4);
            } catch (err:Error) {
                showToast("Copy error: " + err.message, 0x2B1212, 0xAA4444, 0xFFBBBB);
            }
        }

        // -------------------------------------------------------------------
        // APPLY: Input Box (DG1-...) -> Clear -> Place Stones & Sparks -> Save
        // -------------------------------------------------------------------
        private function onApplyClick(e:MouseEvent):void {
            e.stopImmediatePropagation();
            doApply();
        }

        private function doApply():void {
            try {
                if (applyQueue != null) {
                    return;
                }
                if (isPlaceholder) {
                    showToast("Paste a loadout code first", 0x2E2410, 0xB89342, 0xF8E4B0);
                    return;
                }
                var rawCode:String = trimAll(inputTf.text);
                if (rawCode.length == 0) {
                    showToast("Paste a loadout code first", 0x2E2410, 0xB89342, 0xF8E4B0);
                    return;
                }
                var decoded:Array = decodeLoadout(rawCode);
                if (decoded == null) {
                    showToast("Invalid loadout code", 0x2B1212, 0xB84646, 0xFFCCCC);
                    return;
                }
                var ext:Object = getExt();
                if (ext == null) {
                    showToast("Loadout interface unavailable", 0x2B1212, 0xB84646, 0xFFCCCC);
                    return;
                }

                // Clear board first (restores all owned counts & populates full ShapesData even if Fit-Only was checked)
                ext.OnClearLoadout();
                refreshLibCache();

                // If a search filter hid any required catalogId, clear search and re-scan
                if (hasMissingCatalogId(decoded)) {
                    try {
                        if ("OnSearchInput" in ext) ext.OnSearchInput("");
                    } catch (sErr:Error) {}
                    refreshLibCache();
                }

                // Consume the applied code from this page's bar immediately
                if (stage != null && stage.focus == inputTf) {
                    stage.focus = null;
                }
                setPlaceholderState(true);
                if (lastPageKey.length > 0) {
                    pageDrafts[lastPageKey] = "";
                }

                applyQueue = decoded;
                applyIdx = 0;
                applyCooldown = 0;
                applyPlacedShapes = 0;
                applyPlacedGems = 0;
                applySkippedShapes = 0;
                applySkippedGems = 0;
                applyTotalDecoded = decoded.length;
                applyPageKey = lastPageKey;
                applyIsSync = false;
                applySyncName = "";

                // Place the first stone immediately for instant tactile feedback, then stagger the rest
                stepApply();
            } catch (err:Error) {
                applyQueue = null;
                showToast("Apply error: " + err.message, 0x2B1212, 0xB84646, 0xFFCCCC, 3200);
            }
        }

        private function stepApply():void {
            if (applyQueue == null) return;
            try {
                if (getActivePageKey() != applyPageKey) {
                    applyQueue = null;
                    return;
                }
                if (applyCooldown > 0) {
                    applyCooldown--;
                    return;
                }
                var ext:Object = getExt();
                if (ext == null) {
                    applyQueue = null;
                    return;
                }
                if (applyIdx < applyQueue.length) {
                    var shapeCatToLib:Object = cachedShapeCatToLib;
                    var gemCatToLib:Object = cachedGemCatToLib;
                    var sh:Object = applyQueue[applyIdx];
                    applyIdx++;
                    var gems:Array = sh.gems as Array;
                    var catKey:String = String(uint(sh.catalogId));
                    if (!shapeCatToLib.hasOwnProperty(catKey)) {
                        applySkippedShapes++;
                        applySkippedGems += gems.length;
                    } else {
                        var sLibId:uint = uint(shapeCatToLib[catKey]);
                        var prevIds:Object = snapshotCurrentIds();
                        var zeroU:uint = 0;
                        var started:Boolean = Boolean(ext.OnStartShapeDragFromLib(sLibId, zeroU));
                        if (!started) {
                            applySkippedShapes++;
                            applySkippedGems += gems.length;
                        } else {
                            var cInt:int = int(sh.cell);
                            var rInt:int = int(sh.rot);
                            ext.OnDropDragShape(cInt, rInt);
                            var newInstId:uint = findNewShapeInstanceId(prevIds, cInt);
                            if (newInstId == 0) {
                                applySkippedShapes++;
                                applySkippedGems += gems.length;
                            } else {
                                applyPlacedShapes++;
                                for (var j:int = 0; j < gems.length; j++) {
                                    var gm:Object = gems[j];
                                    var gKey:String = String(uint(gm.catalogId));
                                    if (!gemCatToLib.hasOwnProperty(gKey)) {
                                        applySkippedGems++;
                                        continue;
                                    }
                                    var gLibId:uint = uint(gemCatToLib[gKey]);
                                    var gStarted:Boolean = Boolean(ext.OnStartGemDragFromLib(gLibId));
                                    if (!gStarted) {
                                        applySkippedGems++;
                                        continue;
                                    }
                                    var sockInt:int = int(gm.sockIdx);
                                    ext.OnDropDragGem(newInstId, sockInt);
                                    applyPlacedGems++;
                                }
                            }
                        }
                    }
                    if (applyIdx < applyQueue.length) {
                        applyCooldown = 1; // 2 frames per stone (~33ms at 60 FPS)
                        return;
                    }
                }

                // All stones processed: persist to Blaze via normal save flow
                var wasSync:Boolean = applyIsSync;
                var sName:String = applySyncName;
                applyQueue = null;
                applyIsSync = false;
                applySyncName = "";
                if (wasSync && applySkippedShapes + applySkippedGems > 0) {
                    // not saved: the server keeps the whole page, and the next look at this screen tries again
                    showToast("Couldn't load the page saved in Shaper select", 0x2B1212, 0xB84646, 0xFFCCCC, 3200);
                    return;
                }
                if (wasSync && sName.length > 0) {
                    try {
                        if ("OnSubmitLoadoutName" in ext) ext.OnSubmitLoadoutName(sName);
                        var lfSync:Object = getProp(perks, "mcLoadoutField");
                        if (lfSync != null && "text" in lfSync) lfSync["text"] = sName;
                    } catch (rnErr:Error) {}
                }
                ext.OnSaveLoadout();

                var totalMissing:int = applySkippedShapes + applySkippedGems;
                if (wasSync) {
                    showToast("Synced Shaper Select changes!", 0x102819, 0x4EA868, 0xC6F7D4);
                } else if (totalMissing == 0) {
                    showToast("Applied! (" + applyPlacedShapes + " stones, " + applyPlacedGems + " sparks)", 0x102819, 0x4EA868, 0xC6F7D4);
                } else if (applyPlacedShapes == 0 && applyTotalDecoded > 0) {
                    showToast("Could not place stones (unowned)", 0x2B1212, 0xB84646, 0xFFCCCC, 3200);
                } else {
                    showToast("Applied (" + applyPlacedShapes + " stones, " + totalMissing + " unowned)", 0x2E2410, 0xC8A252, 0xFFF0C4, 3200);
                }
            } catch (err:Error) {
                applyQueue = null;
                showToast("Apply error: " + err.message, 0x2B1212, 0xB84646, 0xFFCCCC, 3200);
            }
        }

        private function snapshotCurrentIds():Object {
            var map:Object = {};
            var cl:Object = getProp(perks, "CurrentLoadout");
            if (cl == null) return map;
            var n:int = int(cl.length);
            for (var i:int = 0; i < n; i++) {
                var entry:Object = cl[i];
                if (entry != null && entry.hasOwnProperty("id")) {
                    map[String(uint(entry["id"]))] = true;
                }
            }
            return map;
        }

        private function findNewShapeInstanceId(prevIds:Object, expectedCell:int):uint {
            var cl:Object = getProp(perks, "CurrentLoadout");
            if (cl == null) return 0;
            var fallback:uint = 0;
            var n:int = int(cl.length);
            for (var i:int = 0; i < n; i++) {
                var entry:Object = cl[i];
                if (entry == null || !entry.hasOwnProperty("id")) continue;
                var idVal:uint = uint(entry["id"]);
                if (idVal == 0 || prevIds.hasOwnProperty(String(idVal))) continue;
                if (entry.hasOwnProperty("position") && int(entry["position"]) == expectedCell) {
                    return idVal;
                }
                fallback = idVal;
            }
            return fallback;
        }

        private function refreshLibCache():void {
            mergeLibMaps(getProp(perks, "ShapesData"), "shapeData", cachedShapeCatToLib, cachedShapeLibToCat);
            mergeLibMaps(getProp(perks, "GemsData"), "gemData", cachedGemCatToLib, cachedGemLibToCat);
        }

        private function hasMissingCatalogId(decoded:Array):Boolean {
            for (var i:int = 0; i < decoded.length; i++) {
                var sh:Object = decoded[i];
                if (!cachedShapeCatToLib.hasOwnProperty(String(uint(sh.catalogId)))) return true;
                var gems:Array = sh.gems as Array;
                for (var j:int = 0; j < gems.length; j++) {
                    if (!cachedGemCatToLib.hasOwnProperty(String(uint(gems[j].catalogId)))) return true;
                }
            }
            return false;
        }

        private function mergeLibMaps(dp:Object, subKey:String, catToLib:Object, libToCat:Object):void {
            if (dp == null) return;
            var n:int = int(dp.length);
            for (var i:int = 0; i < n; i++) {
                var it:Object = dp[i];
                if (it == null) continue;
                var cid:uint = 0;
                var lid:uint = 0;
                var ok:Boolean = false;
                var rawCid:Object = getProp(it, "catalogId");
                var rawLid:Object = getProp(it, "id");
                if (rawCid != null && uint(rawCid) > 0 && rawLid != null) {
                    cid = uint(rawCid);
                    lid = uint(rawLid);
                    ok = true;
                } else {
                    var sub:Object = getProp(it, subKey);
                    if (sub != null) {
                        var subCid:Object = getProp(sub, "catalogId");
                        var subLid:Object = getProp(sub, "id");
                        if (subCid != null && uint(subCid) > 0 && subLid != null) {
                            cid = uint(subCid);
                            lid = uint(subLid);
                            ok = true;
                        }
                    }
                }
                if (ok && cid > 0) {
                    catToLib[String(cid)] = lid;
                    libToCat[String(lid)] = cid;
                }
            }
        }

        private function extractCatalogId(obj:Object, libToCat:Object):uint {
            if (obj == null) return 0;
            var rawCid:Object = getProp(obj, "catalogId");
            if (rawCid != null && uint(rawCid) > 0) {
                return uint(rawCid);
            }
            var rawLid:Object = getProp(obj, "id");
            if (rawLid != null) {
                var k:String = String(uint(rawLid));
                if (libToCat.hasOwnProperty(k)) {
                    return uint(libToCat[k]);
                }
            }
            return 0;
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

        // -------------------------------------------------------------------
        // Bit-packed prefix-free Base62 v2 codec (matches loadout_code.py bit-for-bit)
        // -------------------------------------------------------------------
        private function crc8(bytes:Array):uint {
            var crc:uint = 0xA5;
            for (var i:int = 0; i < bytes.length; i++) {
                crc ^= (uint(bytes[i]) & 0xFF);
                for (var b:int = 0; b < 8; b++) {
                    if ((crc & 0x80) != 0) {
                        crc = ((crc << 1) ^ 0x07) & 0xFF;
                    } else {
                        crc = (crc << 1) & 0xFF;
                    }
                }
            }
            return crc;
        }

        private function encodeLoadout(shapes:Array):String {
            // Canonical sort by (cell, rot, catalogId)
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
                    if (nbits == 8) {
                        bytes.push(cur & 0xFF);
                        cur = 0;
                        nbits = 0;
                    }
                }
            };

            writeBits(2, 3); // version = 2
            writeBits(uint(canon.length), 5);
            for (var i:int = 0; i < canon.length; i++) {
                var s:Object = canon[i];
                var cid:uint = uint(s.catalogId);
                var sKey:String = String(cid);
                if (shapeIdToIdx.hasOwnProperty(sKey)) {
                    writeBits(uint(shapeIdToIdx[sKey]), 7);
                } else {
                    writeBits(127, 7);
                    writeBits(cid, 32);
                }
                writeBits(uint(s.cell) & 0xF, 4);
                writeBits(uint(s.rot) & 0x3, 2);

                var gems:Array = (s.gems as Array).slice();
                gems.sort(function(ga:Object, gb:Object):int { return ga.sockIdx - gb.sockIdx; });
                if (gems.length > 7) gems.length = 7;
                writeBits(uint(gems.length), 3);
                if (gems.length > 0) {
                    var isSeq:Boolean = true;
                    for (var sChk:int = 0; sChk < gems.length; sChk++) {
                        if (int(gems[sChk].sockIdx) != sChk) {
                            isSeq = false;
                            break;
                        }
                    }
                    writeBits(isSeq ? 1 : 0, 1);
                    for (var j:int = 0; j < gems.length; j++) {
                        var g:Object = gems[j];
                        if (!isSeq) {
                            writeBits(uint(g.sockIdx) & 0x7, 3);
                        }
                        var gcid:uint = uint(g.catalogId);
                        var gKey:String = String(gcid);
                        if (gemIdToIdx.hasOwnProperty(gKey)) {
                            writeBits(uint(gemIdToIdx[gKey]), 4);
                        } else {
                            writeBits(15, 4);
                            writeBits(gcid, 32);
                        }
                    }
                }
            }
            if (nbits > 0) {
                bytes.push((cur << (8 - nbits)) & 0xFF);
            }
            bytes.push(crc8(bytes));
            return b62Encode(bytes);
        }

        private function decodeLoadout(code:String):Array {
            var raw:Array = b62Decode(code);
            if (raw == null || raw.length < 2) return null;

            var payload:Array = raw.slice(0, raw.length - 1);
            var wantCrc:uint = uint(raw[raw.length - 1]) & 0xFF;
            if (crc8(payload) != wantCrc) return null;

            var bitpos:int = 0;
            var totalBits:int = payload.length * 8;
            var overflow:Boolean = false;
            var readBits:Function = function(bits:int):uint {
                if (bitpos + bits > totalBits) {
                    overflow = true;
                    return 0;
                }
                var v:uint = 0;
                for (var bi:int = 0; bi < bits; bi++) {
                    var byteI:int = bitpos >> 3;
                    var bitI:int = 7 - (bitpos & 7);
                    v = (v << 1) | ((uint(payload[byteI]) >>> bitI) & 1);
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
                var cid:uint = 0;
                if (sc == 127) {
                    cid = readBits(32);
                } else if (sc < SHAPE_IDS.length) {
                    cid = uint(SHAPE_IDS[sc]);
                } else {
                    return null;
                }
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
                        var gcid:uint = 0;
                        if (gc == 15) {
                            gcid = readBits(32);
                        } else if (gc < GEM_IDS.length) {
                            gcid = uint(GEM_IDS[gc]);
                        } else {
                            return null;
                        }
                        if (overflow || sidx > 7) return null;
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
                    if (next.length > 0 || q > 0) {
                        next.push(q);
                    }
                }
                chars.push(B62.charAt(rem));
                num = next;
            }
            if (chars.length == 0) return "0";
            chars.reverse();
            return chars.join("");
        }

        private function b62Decode(s:String):Array {
            if (s == null || s.length < 3 || s.length > 128) return null;
            if (s.charCodeAt(0) == 48) return null; // reject leading '0'
            var le:Array = [];
            for (var i:int = 0; i < s.length; i++) {
                var ch:int = s.charCodeAt(i);
                var dv:* = b62DecodeMap[ch];
                if (dv === undefined) return null;
                var carry:int = int(dv);
                for (var j:int = 0; j < le.length; j++) {
                    var v:int = int(le[j]) * 62 + carry;
                    le[j] = v & 0xFF;
                    carry = v >>> 8;
                }
                while (carry > 0) {
                    le.push(carry & 0xFF);
                    carry >>>= 8;
                }
            }
            if (le.length < 2) return null;
            le.reverse();
            return le;
        }
    }
}

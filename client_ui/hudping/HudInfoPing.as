// Dawngate Reborn — League-style HUD & Scoreboard Information Pings + Live Tab Ally Spell Cooldowns.
//
// Injected into UI/Scaleform/CDN/swf/code/UIRuntime.gfx (charID=2006, depth=2006, right beside ParasiteTimerTip).
// Compiled with Apache Flex 4.16.1 mxmlc (-target-player=11.1 -swf-version=13).
//
// Features:
//   - Alt + Left-Click OR Ctrl + Left-Click on HUD & Shop (intercepted in capture phase so it never casts/buys/ranks)
//   - Plain Left-Click (or Alt/Ctrl + Left-Click) on Tab Scoreboard rows (portraits, levels, spells, items, consumables)
//   - Strict League timer format: Xs for abilities/spells/items/respawn/Parasite (including 120s)
//   - Silent team-only (~DS / ~DQ) Blaze sync for teammates' Battle Spell & Ultimate (R) exact cooldowns
//   - Live countdown overlay right on teammate Spell icons in Tab Scoreboard (strictly allies only, zero enemy CD leak)
//   - League 6-ping burst spam throttle with 5-second lockout and local-only chat notice
package {
    import flash.display.DisplayObject;
    import flash.display.DisplayObjectContainer;
    import flash.display.InteractiveObject;
    import flash.display.MovieClip;
    import flash.display.Shape;
    import flash.display.Sprite;
    import flash.display.Stage;
    import flash.events.Event;
    import flash.events.KeyboardEvent;
    import flash.events.MouseEvent;
    import flash.external.ExternalInterface;
    import flash.filters.DropShadowFilter;
    import flash.filters.GlowFilter;
    import flash.geom.ColorTransform;
    import flash.geom.Point;
    import flash.geom.Rectangle;
    import flash.text.TextField;
    import flash.text.TextFormat;
    import flash.text.TextFormatAlign;
    import flash.ui.Keyboard;
    import flash.utils.getDefinitionByName;
    import flash.utils.getQualifiedClassName;
    import flash.utils.getTimer;

    public class HudInfoPing extends MovieClip {
        private static const START_MS:int = 5000;
        private static const WALK_MS:int = 500;
        private static const LEAVE_MS:int = 1500;
        private static const LEFTOVER_MS:int = 3000;
        private static const POLL_MS:int = 250;
        private static const SYNC_MIN_MS:int = 1200;
        private static const HEARTBEAT_MS:int = 25000;
        private static const SPAM_WINDOW_MS:int = 5000;
        private static const SPAM_BURST:int = 6;
        private static const SPAM_LOCK_MS:int = 5000;

        // HUD Scale presets matching OptionHudScale indices 0..7 (default 3 = 100%)
        private static const HUD_SCALES:Array = [0.75, 0.80, 0.90, 1.00, 1.10, 1.25, 1.40, 1.50];
        private static const HUD_SCALE_DEFAULT_IDX:int = 3;
        private static const HUD_OPT_POLL_MS:int = 200;
        private static const HUD_OPT_FALLBACK_MS:int = 500;

        private static const ABILITY_KEYS:Array = ["Q", "W", "E", "R"];

        // SM_Map_v5 levelSize & exact 22 jungle camp world coordinates [wx, wy, nudgePxX, nudgePxY]
        // (matching modifier_Item_Vanquish_Watcher.campDefs; slight symmetric nudge on the 2 dense Fungus triplets)
        private static const LEVEL_W:Number = 525.434;
        private static const LEVEL_H:Number = 525.283;
        private static const CAMP_COORDS:Array = [
            [  68.0, -165.6,  0,  0],
            [ -67.6,  165.9,  0,  0],
            [ -59.4,  -57.4,  4,  1],
            [  59.0,   58.7, -4, -1],
            [-169.1,   61.5,  0,  0],
            [ 167.5,  -62.7,  0,  0],
            [ 176.1, -147.5,  0,  0],
            [-175.8,  147.9,  0,  0],
            [  65.7, -132.2,  0,  0],
            [ -65.0,  130.7,  0,  0],
            [  -4.8, -163.7,  0,  0],
            [   4.4,  164.7,  0,  0],
            [  54.1,   88.0,  0, -1],
            [ -54.4,  -88.7,  0,  1],
            [ -67.4,    3.3,  0,  0],
            [  67.6,   -3.2,  0,  0],
            [  86.4,   52.5,  5,  3],
            [ -87.5,  -52.6, -5, -3],
            [ 170.3,    8.9,  0,  0],
            [-170.9,   -9.4,  0,  0],
            [-219.8,   76.9,  0,  0],
            [ 221.0,  -76.5,  0,  0]
        ];

        // Role icon / internal name -> Dawngate localized Role name (from Tuning.RolesTuning.bin)
        private static const ROLE_MAP:Object = {
            "role_carry": "Gladiator",
            "gladiator": "Gladiator",
            "carry": "Gladiator",
            "role_support": "Tactician",
            "tactician": "Tactician",
            "support": "Tactician",
            "role_jungler": "Hunter",
            "hunter": "Hunter",
            "jungler": "Hunter",
            "role_roamer": "Predator",
            "predator": "Predator",
            "roamer": "Predator"
        };

        // Complete Dawngate portrait folder -> localized display name map (all 42 shapers incl. Rezen)
        private static const SHAPER_MAP:Object = {
            "alpha": "Fenmore",
            "artificer": "Petrus",
            "artist": "Zeri",
            "battlesisters": "Battle Sisters",
            "bloodmage": "Viyana",
            "creature": "Vex",
            "dancer": "Ashabel",
            "deepone": "Viridian",
            "desecrator": "Desecrator",
            "destroyer": "Destroyer",
            "doll": "Mina",
            "dreamer": "Dibs",
            "druid": "Marah",
            "enforcer": "Basko",
            "golem": "Faris",
            "guardian": "Raina",
            "gunman": "Varion",
            "highhuntress": "Nissa",
            "hutank": "Flin & Sgt. Buttersworth",
            "kingofmasks": "King of Masks",
            "loremaster": "Zalgus",
            "merchantprincess": "Mikella",
            "ooze": "Ooze",
            "otter": "Moya",
            "outlaw": "Ronan",
            "paladin": "Paladin",
            "salousthepenitent": "Salous",
            "penitent": "Salous",
            "planeswalker": "Lillin",
            "raider": "Kahgen",
            "savage": "Kensu",
            "sculptor": "Renzo",
            "shadowassassin": "Kindra",
            "shepherd": "Kel",
            "skycaptain": "Tess",
            "sloth": "Sloth",
            "snowqueen": "Sakari",
            "survivor": "Freia",
            "tidalqueen": "Amarynth",
            "warden": "Cerulean",
            "warlockknight": "Voluc",
            "weaponmaster": "Weapon Master",
            "weaver": "Rezen"
        };

        private var off:Boolean = false;
        private var errCnt:int = 0;
        private var t0:int = 0;
        private var lastWalk:int = -10000;

        // The full search of every HUD layer took one frame about 15 ms, twice a second for the whole match. It still
        // runs whole while a match's HUD comes up; after that it goes in small pieces, one a frame, and only while a
        // panel is missing.
        private static const WHOLE_WALK_MS:int = 10000;  // after the HUD comes up
        private static const STEP_NODES:int = 150;       // at most, in one frame
        private static const STEP_HITS:int = 6;
        private var hudUpAt:int = -1;
        private static const LAYERS:Array = ["hud", "hud2", "hud3", "hud4", "gameplay"];
        private var walkOn:Boolean = false;
        private var walkRoots:Array = [];   // still to come: [layer, depth, 0 any panel, 1 only scoreboard and shop, 2 to 6 the layer LAYERS[kind - 2]]
        private var walkQ:Array = [];       // the layer at hand, nearest clips first (a team mate's clip has the target
        private var walkAt:int = 0;         // panel's children too): [clip, depth left, kind]
        private var walkHit:int = 0;
        private var walkStepAt:int = 0;
        private var missTurn:int = 0;
        private var lastPoll:int = -10000;

        private var stageRef:Stage = null;
        private var listenersBound:Boolean = false;
        private var hudRoot:DisplayObjectContainer = null;
        private var lastMouseDownEvt:MouseEvent = null;
        private var buffHitProxy:Sprite = null;
        // The top bar takes no clicks itself. Its solid parts, each as [x, y, width, height] in the units of the game's own
        // clips: the crest (ScorePanel) and the K/D/A strip (mcRightSide)
        private static const CREST_PARTS:Array = [[16, 0, 556, 33], [155, 33, 278, 20], [238, 53, 112, 14], [262, 67, 64, 20]];
        private static const STRIP_PARTS:Array = [[4, 0, 408, 27]];
        private var crestCatcher:Sprite = null;
        private var stripCatcher:Sprite = null;
        private var proxyAreas:Array = [];  // its click areas (Shape), kept and moved
        private var proxyUsed:int = 0;
        private var proxyOwners:Array = []; // per click area: the game's button below it whose tooltip it covers, or null
        private var proxyOwner:InteractiveObject = null; // the button of the area being placed
        private var hoverBtn:InteractiveObject = null;   // the button that shows its tooltip through the catcher
        private var onCatcher:Boolean = false;           // the pointer is on the catcher
        private var passing:Boolean = false;             // the roll event under way is ours, not the game's
        private var barArea:Rectangle = null; // while the bar's buttons are gone through: the box around them so far
        private var inBar:Boolean = false;
        private var modKeysHeld:Boolean = false;
        private var lastProxySync:int = -10000;
        private var hud2Root:DisplayObjectContainer = null;
        private var hud3Root:DisplayObjectContainer = null;
        private var hud4Root:DisplayObjectContainer = null;
        private var gameplayRoot:DisplayObjectContainer = null;
        private var scoreboardHitEnabled:Boolean = false;

        // Discovered HUD panel references
        private var abilityPanel:DisplayObjectContainer = null;
        private var shaperPanel:DisplayObjectContainer = null;
        private var targetPanel:DisplayObjectContainer = null;
        private var scoreboard:DisplayObjectContainer = null;
        private var teamPanel:DisplayObjectContainer = null;
        private var enemyTeamPanel:DisplayObjectContainer = null;
        private var scorePanel:DisplayObjectContainer = null;
        private var buffsPanel:DisplayObjectContainer = null;
        private var targetBuffsPanel:DisplayObjectContainer = null;
        private var channelBarPanel:DisplayObjectContainer = null;
        private var hudMessagesPanel:DisplayObjectContainer = null;
        private var minimapPanel:DisplayObjectContainer = null;
        private var itemShop:DisplayObjectContainer = null;
        private var chatWinRef:DisplayObjectContainer = null;

        // Live anchored HUD scaling (OptionHudScale 0..7)
        private var hudScaleIdx:int = HUD_SCALE_DEFAULT_IDX;
        private var hudScale:Number = 1.0;
        private var hudEntries:Object = {};
        private var wasPlaying:Boolean = false;
        private var noMatch:Boolean = false; // the game said so: menus, lobby, Shaper select, loading
        private var playingSince:int = 0;
        private var lastPlayingAsk:int = -10000;
        private var leftAt:int = 0;
        private var wrappedPanels:Array = [];
        private var leftovers:Array = [];
        private var hudOptWasOpen:Boolean = false;
        private var lastHudOptCheck:int = -10000;
        private var lastHudOptRead:int = -10000;
        private var hudLastSW:Number = -1;
        private var hudLastSH:Number = -1;
        private var hudRebaseFrames:int = 0;
        private var hudInitialRead:Boolean = false;
        private var pingAlignRef:Object = null;
        private var pingBaseLblX:Number = 237.0;
        private var pingBaseValX:Number = 364.0;
        private var lastMmX:Number = -1;
        private var lastMmY:Number = -1;
        private var lastMmW:Number = -1;
        private var lastMmH:Number = -1;
        private var lastMmSync:int = 0;

        // Click suppression
        private var suppressUntil:int = 0;

        // Anti-spam burst limiter
        private var pingTimes:Array = [];
        private var spamLockUntil:int = 0;
        private var lastSpamNotice:int = -10000;

        // Own Spell / Ultimate sync state (for silent ~DS team broadcast)
        private var sentQuery:Boolean = false;
        private var lastSyncSentAt:int = -10000;
        private var lastSyncReqHandled:int = 0;
        private var prevRState:int = -99;
        private var prevS0:int = -99;
        private var prevS1:int = -99;
        private var prevS2:int = -99;
        private var prevSyncAt:int = 0;

        // Cached name lookups (asset ID -> display name) & last-known HP/Res caps for pinging while dead
        private var abilityNameCache:Object = {};
        private var itemNameCache:Object = {};
        private var cachedMaxHp:int = 0;
        private var cachedMaxRes:int = 0;
        private var cachedHasRes:Boolean = false;

        // Tab-triggered minimap jungle camp respawn timers
        private var campLayer:Sprite = null;
        private var campLabels:Array = null;
        private var campTabWasOpen:Boolean = false;
        private var lastCampPoll:int = -10000;
        private var campLastW:Number = -1;
        private var campLastH:Number = -1;
        private var isSpectating:Boolean = false;
        private var lastSpecCheck:int = -10000;
        private var lastFowDropIdx:int = -1;

        // Center-screen match pause / resume countdown banner
        private var pauseLayer:Sprite = null;
        private var pauseShadows:Array = null;
        private var pauseTF:TextField = null;
        private var pauseLastText:String = "";
        private var pauseLastSW:Number = -1;
        private var pauseLastSH:Number = -1;
        private var wasInMatchHud:Boolean = false;

        // The Death Recap window closes when the player is back
        private var ownDead:Boolean = false;
        private var recapAsks:int = 0;

        public function HudInfoPing() {
            super();
            mouseEnabled = false;
            mouseChildren = false;
            t0 = getTimer();
            addEventListener(Event.ENTER_FRAME, onFrame, false, 0, false);
        }

        private function onFrame(e:Event):void {
            if (off) {
                if (!nextMatch()) {
                    return;
                }
                off = false;
                errCnt = 0;
            }
            try {
                tick();
            } catch (err:Error) {
                errCnt++;
                try {
                    ExternalInterface.call("Assert", "HudInfoPing err: " + err.message);
                } catch (e2:Error) {
                }
                if (errCnt >= 15) {
                    off = true;
                    detachAll();
                }
            }
        }

        // Too many errors turned everything off: the next match starts afresh. True once, as that match begins.
        private function nextMatch():Boolean {
            var now:int = getTimer();
            if (now - lastPlayingAsk < WALK_MS) {
                return false;
            }
            lastPlayingAsk = now;
            try {
                var playing:* = ExternalInterface.call("Global.IsLocalUserPlayingGame");
                if (playing === true) {
                    return !wasPlaying;
                }
                if (playing === false && wasPlaying) {
                    wasPlaying = false;
                    resetMatchState();
                }
            } catch (err:Error) {
            }
            return false;
        }

        private function tick():void {
            var now:int = getTimer();
            if (now - t0 < START_MS) {
                return;
            }

            if (stageRef == null) {
                if (now - lastWalk < WALK_MS) {
                    return;
                }
                lastWalk = now;
                stageRef = findStage();
                if (stageRef == null) {
                    return;
                }
            }

            if (!listenersBound) {
                bindStageListeners();
            }

            if (matchJustLeft(now)) {
                return;
            }

            // Detect match end (previously found HUD removed from stage)
            if (hudRoot != null && hudRoot.stage == null) {
                wasInMatchHud = false;
                resetMatchState();
                return;
            }

            // Periodically discover any HUD panels across all HUD layers (hud, hud2=ItemShop, hud3=Scoreboard, hud4)
            if (walkOn) {
                walkMore();
            } else if (now - lastWalk >= WALK_MS) {
                lastWalk = now;
                if (hudUpAt < 0 || now - hudUpAt < WHOLE_WALK_MS || !onStage(hudRoot) || !onStage(scorePanel) || !onStage(minimapPanel)) {
                    discoverAllLayers();
                } else {
                    walkStart();
                }
            }

            var bus:Object = PingChatFmt.getBus(stageRef);

            var hasPlayerHud:Boolean = isOnScreen(abilityPanel);
            var hasSpecHud:Boolean = isOnScreen(minimapPanel) || isOnScreen(scorePanel);
            var hasAnyHudObj:Boolean = (abilityPanel != null && abilityPanel.stage != null) ||
                (minimapPanel != null && minimapPanel.stage != null) ||
                (scorePanel != null && scorePanel.stage != null);
            var inMatchHud:Boolean = (hudRoot != null && hudRoot.stage != null && hasAnyHudObj);

            // If a pause banner message arrived before the 500ms discovery tick, re-scan once before clearing
            if (!inMatchHud && bus != null && bus["pauseText"] != "") {
                lastWalk = now;
                discoverAllLayers();
                hasPlayerHud = isOnScreen(abilityPanel);
                hasSpecHud = isOnScreen(minimapPanel) || isOnScreen(scorePanel);
                hasAnyHudObj = (abilityPanel != null && abilityPanel.stage != null) ||
                    (minimapPanel != null && minimapPanel.stage != null) ||
                    (scorePanel != null && scorePanel.stage != null);
                inMatchHud = (hudRoot != null && hudRoot.stage != null && hasAnyHudObj);
            }

            if (!inMatchHud) {
                if (wasInMatchHud) {
                    wasInMatchHud = false;
                    resetMatchState();
                } else {
                    resetHudScale();
                    keepChatOnScreen(stageRef.stageWidth, stageRef.stageHeight);
                    clearJungleCampTimers();
                    clearPauseBanner();
                    if (bus != null && (bus["pauseText"] != "" || int(bus["pauseExpireAt"]) != 0)) {
                        bus["pauseText"] = "";
                        bus["pauseExpireAt"] = 0;
                    }
                }
                return;
            }
            if (!wasInMatchHud || now - lastSpecCheck >= WALK_MS) {
                lastSpecCheck = now;
                isSpectating = readIsSpectating();
            }
            if (!wasInMatchHud) {
                hudUpAt = now;
            }
            wasInMatchHud = true;

            // Center-screen pause / resume countdown banner (only while match HUD is actively visible)
            var hudVisible:Boolean = hasPlayerHud || hasSpecHud; // asked once per frame, above
            if (!hudVisible) {
                clearPauseBanner();
                if (bus != null && (bus["pauseText"] != "" || int(bus["pauseExpireAt"]) != 0)) {
                    bus["pauseText"] = "";
                    bus["pauseExpireAt"] = 0;
                }
            } else {
                updatePauseBanner(now, bus);
            }

            // Apply & maintain anchored HUD scaling (OptionHudScale) for both players and spectators.
            // Automatically unwraps chat & HUD panels when match HUD hides at Victory/Defeat so chat never drifts.
            updateHudScale(now, hudVisible);

            var activePlayerHud:Boolean = hasPlayerHud && !isSpectating;

            // Mark bus so ShopInfoPing only defers when HudInfoPing genuinely owns ItemShopUI on this stage
            bus["hudActive"] = activePlayerHud;
            bus["hudOwnsShop"] = (activePlayerHud && itemShop != null && itemShop.stage != null);

            // Publish live player Vim onto __dgPingBus so /vim cap checks in GameChatWindow always have exact gold
            if (activePlayerHud) {
                var liveVim:int = -1;
                if (shaperPanel != null) {
                    liveVim = parseDigits(stripHtml(textOf(getProp(shaperPanel, "mcCoins"))));
                }
                if (liveVim < 0 && itemShop != null) {
                    liveVim = parseDigits(stripHtml(textOf(getProp(itemShop, "mcAvailGold"))));
                }
                if (liveVim >= 0) {
                    bus["curVim"] = liveVim;
                }
            } else {
                bus["curVim"] = -1;
            }

            if (bus["lightningMode"] === true && stageRef != null) {
                patchMotivationHudTips(stageRef, 0);
            }

            if (activePlayerHud && modKeysHeld && (now - lastProxySync >= 100)) {
                lastProxySync = now;
                syncBuffHitProxy(true);
            }
            if (onCatcher) {
                hoverThrough(); // the button may have moved or gone (an item sold, a buff over)
            }

            // Minimap jungle camp timers: Tab-toggled for both players and spectators; spectators update live on vision mode changes
            var showCamps:Boolean = isOnScreen(scoreboard);
            var fowIdx:int = isSpectating ? readMinimapFowIndex() : -1;
            var fowChanged:Boolean = (isSpectating && showCamps && fowIdx != lastFowDropIdx);
            if (showCamps != campTabWasOpen) {
                campTabWasOpen = showCamps;
                if (showCamps) {
                    lastFowDropIdx = fowIdx;
                    updateJungleCampTimers(now, isSpectating);
                } else if (campLayer != null) {
                    campLayer.visible = false;
                    lastFowDropIdx = -1;
                }
            } else if (showCamps && (fowChanged || now - lastCampPoll >= POLL_MS)) {
                lastFowDropIdx = fowIdx;
                updateJungleCampTimers(now, isSpectating);
            }

            if (now - lastPoll < POLL_MS) {
                return;
            }
            lastPoll = now;

            // Update shared match time for Shop pings & fallback timestamps
            var mt:String = readMatchTime();
            if (mt != "") {
                bus["matchTime"] = mt;
            }

            // Keep newly appearing buff icons clickable while keeping empty buff slots pass-through (spectators too:
            // the watched Shaper's buffs)
            if (buffsPanel != null && buffsPanel.stage != null) {
                enableBuffsPanelHits(buffsPanel);
            }
            if (targetBuffsPanel != null && targetBuffsPanel.stage != null) {
                enableBuffsPanelHits(targetBuffsPanel);
            }

            if (!activePlayerHud) {
                return;
            }

            // Send one initial ~DQ sync request immediately once active player HUD mounts (never wait for match timer)
            if (!sentQuery && hudRoot != null && hudRoot.stage != null) {
                sentQuery = true;
                try {
                    ExternalInterface.call("MaxisChat.EXSendMessageToTeam", PingChatFmt.PREFIX_QUERY);
                } catch (qe:Error) {
                }
            }

            // Broadcast own Spell/R cooldown changes silently to teammates via ~DS
            checkOwnCooldownSync(now, bus);

            closeRecapOnRespawn();

            // Cache max HP/Resource while alive so Ctrl/Alt-clicking Health or Resource still works while dead
            cacheOwnHpResCaps();

            // Update live ally Spell cooldown overlays on Tab Scoreboard while visible
            if (isOnScreen(scoreboard) && ownBoard() == null) {
                updateScoreboardAllyOverlays(now, bus);
            }
        }

        // The game takes its panels off the stage when a match is left, but it can't take one that sits in our
        // scale wrapper. Such a panel stayed on the stage: visible over Home, and in the next match the pings
        // kept reading the old Shaper from it. So when the game says no match runs any more, the panels go back
        // to their own place, the game gets LEAVE_MS to remove them, and what is still there counts as a leftover.
        // Returns true while waiting.
        private function matchJustLeft(now:int):Boolean {
            if (leftAt != 0) {
                if (now - leftAt < LEAVE_MS) {
                    return true;
                }
                leftAt = 0;
                keepLeftovers();
                return false;
            }
            if (now - lastPlayingAsk < WALK_MS) {
                return false;
            }
            lastPlayingAsk = now;
            var playing:* = null;
            try {
                playing = ExternalInterface.call("Global.IsLocalUserPlayingGame");
            } catch (e:Error) {
            }
            noMatch = playing === false;
            if (playing === true) {
                if (!wasPlaying) {
                    wasPlaying = true;
                    errCnt = 0;
                    playingSince = now;
                }
                if (leftovers.length > 0 && now - playingSince >= LEFTOVER_MS) {
                    settleLeftovers();
                }
                return false;
            }
            if (playing !== false || !wasPlaying) {
                return false; // no answer: everything works as it did before
            }
            wasPlaying = false;
            resetMatchState();
            leftAt = now;
            return true;
        }

        // Every panel that was in a wrapper during this match. hudEntries can't tell: it is emptied as soon as the
        // panels are hidden, which happens on Leave before the game says that the match is over.
        private function noteWrapped(key:String, obj:DisplayObject):void {
            if (key == "chatWinRef") {
                return; // the only wrapped panel that outlives the match
            }
            for each (var w:Object in wrappedPanels) {
                if (w.obj == obj) {
                    return;
                }
            }
            wrappedPanels.push({ key: key, obj: obj });
        }

        private function keepLeftovers():void {
            for each (var w:Object in wrappedPanels) {
                var o:DisplayObject = w.obj as DisplayObject;
                if (o != null && o.stage != null && !isLeftover(o)) {
                    leftovers.push({ key: w.key, obj: o, shown: o.visible });
                    o.visible = false;
                }
            }
            wrappedPanels = [];
        }

        // In the next match: one new panel means that the game has built its HUD anew, so all leftovers go for good.
        // All of them, because a spectator who watches nobody has no new bar. With no new panel at all the game
        // still uses the old ones, so they come back.
        private function settleLeftovers():void {
            var old:Array = leftovers;
            var rebuilt:Boolean = false;
            var l:Object;
            for each (l in old) {
                var fresh:DisplayObject = panelNamed(l.key);
                if (fresh != null && fresh != l.obj && fresh.stage != null) {
                    rebuilt = true;
                }
            }
            leftovers = [];
            for each (l in old) {
                var o:DisplayObject = l.obj as DisplayObject;
                if (o == null || o.stage == null) {
                    continue;
                }
                if (!rebuilt) {
                    o.visible = l.shown;
                    continue;
                }
                try {
                    o.parent.removeChild(o);
                } catch (e:Error) {
                }
            }
        }

        private function panelNamed(key:String):DisplayObject {
            switch (key) {
                case "abilityPanel": return abilityPanel;
                case "buffsPanel": return buffsPanel;
                case "channelBarPanel": return channelBarPanel;
                case "shaperPanel": return shaperPanel;
                case "minimapPanel": return minimapPanel;
                case "scorePanel": return scorePanel;
                case "targetPanel": return targetPanel;
                case "targetBuffsPanel": return targetBuffsPanel;
                case "teamPanel": return teamPanel;
                case "enemyTeamPanel": return enemyTeamPanel;
                case "hudMessagesPanel": return hudMessagesPanel;
            }
            return null;
        }

        private function isLeftover(o:DisplayObject):Boolean {
            for each (var l:Object in leftovers) {
                if (l.obj == o) {
                    return true;
                }
            }
            return false;
        }

        private function resetMatchState():void {
            wasInMatchHud = false;
            hudUpAt = -1;
            walkOn = false;
            walkRoots = [];
            walkQ = [];
            walkAt = 0;
            resetHudScale();
            hudRoot = null;
            hud2Root = null;
            hud3Root = null;
            hud4Root = null;
            gameplayRoot = null;
            scoreboardHitEnabled = false;
            abilityPanel = null;
            shaperPanel = null;
            targetPanel = null;
            scoreboard = null;
            teamPanel = null;
            enemyTeamPanel = null;
            scorePanel = null;
            buffsPanel = null;
            targetBuffsPanel = null;
            channelBarPanel = null;
            hudMessagesPanel = null;
            minimapPanel = null;
            itemShop = null;
            chatWinRef = null;
            hudInitialRead = false;
            hudOptWasOpen = false;
            hudLastSW = -1;
            hudLastSH = -1;
            hudRebaseFrames = 0;
            sentQuery = false;
            prevRState = -99;
            prevS0 = -99;
            prevS1 = -99;
            prevS2 = -99;
            lastSyncSentAt = -10000;
            lastSyncReqHandled = 0;
            pingTimes = [];
            spamLockUntil = 0;
            isSpectating = false;
            ownDead = false;
            recapAsks = 0;
            lastSpecCheck = -10000;
            lastFowDropIdx = -1;
            cachedMaxHp = 0;
            cachedMaxRes = 0;
            cachedHasRes = false;
            clearJungleCampTimers();
            clearPauseBanner();
            clearBuffHitProxy();
            if (stageRef != null) {
                var bus:Object = PingChatFmt.getBus(stageRef);
                bus["allyCD"] = {};
                bus["matchTime"] = "";
                bus["hudActive"] = false;
                bus["hudOwnsShop"] = false;
                bus["pauseText"] = "";
                bus["pauseExpireAt"] = 0;
                bus["lightningMode"] = false;
            }
        }

        private function detachAll():void {
            resetHudScale();
            clearJungleCampTimers();
            clearPauseBanner();
            clearBuffHitProxy();
            if (stageRef != null && listenersBound) {
                try {
                    stageRef.removeEventListener(MouseEvent.MOUSE_DOWN, onStageMouseDown, true);
                    stageRef.removeEventListener(MouseEvent.MOUSE_DOWN, onStageMouseDown, false);
                    stageRef.removeEventListener(MouseEvent.MOUSE_UP, onStageMouseSuppress, true);
                    stageRef.removeEventListener(MouseEvent.MOUSE_UP, onStageMouseSuppress, false);
                    stageRef.removeEventListener(MouseEvent.CLICK, onStageMouseSuppress, true);
                    stageRef.removeEventListener(MouseEvent.CLICK, onStageMouseSuppress, false);
                    stageRef.removeEventListener(KeyboardEvent.KEY_DOWN, onStageKeyDown, true);
                    stageRef.removeEventListener(KeyboardEvent.KEY_DOWN, onStageKeyDown, false);
                    stageRef.removeEventListener(KeyboardEvent.KEY_UP, onStageKeyUp, true);
                    stageRef.removeEventListener(KeyboardEvent.KEY_UP, onStageKeyUp, false);
                    stageRef.removeEventListener(Event.DEACTIVATE, onStageDeactivate, false);
                    stageRef.removeEventListener(Event.RESIZE, onStageResize, false);
                } catch (e:Error) {
                }
                listenersBound = false;
            }
        }

        private function bindStageListeners():void {
            if (stageRef == null || listenersBound) {
                return;
            }
            stageRef.addEventListener(MouseEvent.MOUSE_DOWN, onStageMouseDown, true, 999999, false);
            stageRef.addEventListener(MouseEvent.MOUSE_DOWN, onStageMouseDown, false, 999999, false);
            stageRef.addEventListener(MouseEvent.MOUSE_UP, onStageMouseSuppress, true, 999999, false);
            stageRef.addEventListener(MouseEvent.MOUSE_UP, onStageMouseSuppress, false, 999999, false);
            stageRef.addEventListener(MouseEvent.CLICK, onStageMouseSuppress, true, 999999, false);
            stageRef.addEventListener(MouseEvent.CLICK, onStageMouseSuppress, false, 999999, false);
            stageRef.addEventListener(KeyboardEvent.KEY_DOWN, onStageKeyDown, true, 999999, false);
            stageRef.addEventListener(KeyboardEvent.KEY_DOWN, onStageKeyDown, false, 999999, false);
            stageRef.addEventListener(KeyboardEvent.KEY_UP, onStageKeyUp, true, 999999, false);
            stageRef.addEventListener(KeyboardEvent.KEY_UP, onStageKeyUp, false, 999999, false);
            stageRef.addEventListener(Event.DEACTIVATE, onStageDeactivate, false, 0, false);
            stageRef.addEventListener(Event.RESIZE, onStageResize, false, 999999, false);
            listenersBound = true;
        }

        private function onStageKeyDown(e:KeyboardEvent):void {
            if (e == null) return;
            if (e.keyCode == Keyboard.TAB && (scoreboard == null || scoreboard.stage == null)) {
                ensureScoreboardFound();
            }
            if (!isSpectating && (e.altKey || e.ctrlKey || e.keyCode == Keyboard.ALTERNATE || e.keyCode == Keyboard.CONTROL || e.keyCode == 18 || e.keyCode == 17)) {
                modKeysHeld = true;
                if (buffsPanel == null || buffsPanel.stage == null || targetBuffsPanel == null || targetBuffsPanel.stage == null) {
                    ensureBuffsPanelsFound();
                }
                syncBuffHitProxy(true);
            }
        }

        private function onStageKeyUp(e:KeyboardEvent):void {
            if (e == null) return;
            if (!e.altKey && !e.ctrlKey) {
                modKeysHeld = false;
                syncBuffHitProxy(false);
            }
        }

        private function onStageDeactivate(e:Event):void {
            modKeysHeld = false;
            syncBuffHitProxy(false);
        }

        // Tooltips while Alt or Ctrl is held. The catcher lies over the HUD's buttons, so the game told the button under
        // the pointer that the mouse had left, and its tooltip closed. The catcher now passes the hover on: the button
        // gets the same roll over and roll out the game would send. Q W E R are left out, HudBar draws their tooltip by
        // the pointer's place and never lost it.
        private function onProxyMove(e:MouseEvent):void {
            onCatcher = true;
            hoverThrough();
        }

        private function onProxyOut(e:MouseEvent):void {
            onCatcher = false;
            endHover();
        }

        private function hoverThrough():void {
            var found:InteractiveObject = null;
            if (buffHitProxy != null && buffHitProxy.visible && hudRoot != null) {
                var mx:Number = hudRoot.mouseX;
                var my:Number = hudRoot.mouseY;
                for (var i:int = 0; i < proxyUsed && found == null; i++) {
                    var a:Shape = proxyAreas[i];
                    if (proxyOwners[i] != null && mx >= a.x && my >= a.y &&
                        mx <= a.x + 100 * a.scaleX && my <= a.y + 100 * a.scaleY) {
                        found = proxyOwners[i];
                    }
                }
            }
            if (found === hoverBtn) {
                return;
            }
            endHover();
            if (found != null && found.stage != null) {
                roll(found, MouseEvent.ROLL_OUT); // whatever it still shows goes first: it keeps only one tooltip
                hoverBtn = found;
                roll(found, MouseEvent.ROLL_OVER);
                found.addEventListener(MouseEvent.ROLL_OUT, onGameRoll, false, 999999, false);
                found.addEventListener(MouseEvent.ROLL_OVER, onGameRoll, false, 999999, false);
            }
        }

        // The game's own roll event reaches the button while it shows its tooltip for us. Its roll out can come after the
        // catcher's roll over: the tooltip closes, and the next frame shows it again. Its roll over opens a second
        // tooltip, so ours goes first.
        private function onGameRoll(e:MouseEvent):void {
            if (passing) {
                return;
            }
            var b:InteractiveObject = hoverBtn;
            dropHover();
            if (e.type == MouseEvent.ROLL_OVER && b != null) {
                roll(b, MouseEvent.ROLL_OUT);
            }
        }

        private function dropHover():void {
            if (hoverBtn != null) {
                hoverBtn.removeEventListener(MouseEvent.ROLL_OUT, onGameRoll, false);
                hoverBtn.removeEventListener(MouseEvent.ROLL_OVER, onGameRoll, false);
                hoverBtn = null;
            }
        }

        private function endHover():void {
            var b:InteractiveObject = hoverBtn;
            dropHover();
            if (b != null) {
                roll(b, MouseEvent.ROLL_OUT);
            }
        }

        private function roll(b:InteractiveObject, type:String):void {
            passing = true;
            try {
                b.dispatchEvent(new MouseEvent(type, false, false));
            } catch (e:Error) {
            }
            passing = false;
        }

        /** The button that listens for the hover: the clip itself, or the one inside our group around it. */
        private static function hoverOwner(obj:Object):InteractiveObject {
            var o:InteractiveObject = obj as InteractiveObject;
            if (o == null || o.hasEventListener(MouseEvent.ROLL_OVER)) {
                return o;
            }
            var box:DisplayObjectContainer = obj as DisplayObjectContainer;
            for (var i:int = 0; box != null && i < box.numChildren; i++) {
                var c:InteractiveObject = box.getChildAt(i) as InteractiveObject;
                if (c != null && c.hasEventListener(MouseEvent.ROLL_OVER)) {
                    return c;
                }
            }
            return null;
        }

        private function disposeBuffHitProxy():void {
            onCatcher = false;
            endHover();
            if (buffHitProxy != null) {
                try {
                    buffHitProxy.removeEventListener(MouseEvent.MOUSE_MOVE, onProxyMove, false);
                    buffHitProxy.removeEventListener(MouseEvent.ROLL_OVER, onProxyMove, false);
                    buffHitProxy.removeEventListener(MouseEvent.ROLL_OUT, onProxyOut, false);
                    buffHitProxy.removeEventListener(MouseEvent.MOUSE_DOWN, onBuffBtnMouseDown, false);
                    if (buffHitProxy.parent != null) {
                        buffHitProxy.parent.removeChild(buffHitProxy);
                    }
                } catch (e:Error) {
                }
                buffHitProxy = null;
            }
            proxyAreas = [];
            proxyOwners = [];
            proxyUsed = 0;
        }

        private function makeCatcher(parts:Array):Sprite {
            var c:Sprite = new Sprite();
            c.name = "__dgTopBarCatcher";
            c.mouseChildren = false;
            for each (var p:Array in parts) {
                var area:Shape = new Shape(); // one shape per part, see addProxyArea
                area.graphics.beginFill(0x000000, 0.004);
                area.graphics.drawRect(0, 0, p[2], p[3]);
                area.graphics.endFill();
                area.x = p[0];
                area.y = p[1];
                c.addChild(area);
            }
            return c;
        }

        // Lays a catcher over the clip it stands for, below everything else of the HUD: a portrait or button that
        // overlaps the bar gets its own clicks.
        private function fitCatcher(c:Sprite, over:DisplayObject):void {
            if (!isOnScreen(over)) {
                dropCatcher(c);
                return;
            }
            var a:Point = hudRoot.globalToLocal(over.localToGlobal(new Point(0, 0)));
            var b:Point = hudRoot.globalToLocal(over.localToGlobal(new Point(100, 100)));
            var k:Number = (b.x - a.x) / 100;
            var wide:Point = hudRoot.globalToLocal(new Point(stageRef.stageHeight, 0));
            var zero:Point = hudRoot.globalToLocal(new Point(0, 0));
            if (!(k > 0.05) || k * 600 > wide.x - zero.x) { // a wrong size must not cover the ground
                dropCatcher(c);
                return;
            }
            c.x = a.x;
            c.y = a.y;
            c.scaleX = k;
            c.scaleY = (b.y - a.y) / 100;
            if (c.parent != hudRoot) {
                hudRoot.addChildAt(c, 0);
            }
        }

        private function dropCatcher(c:Sprite):void {
            if (c != null && c.parent != null) {
                c.parent.removeChild(c);
            }
        }

        private function syncTopBar(show:Boolean):void {
            if (!show) {
                dropCatcher(crestCatcher);
                dropCatcher(stripCatcher);
                return;
            }
            if (crestCatcher == null) {
                crestCatcher = makeCatcher(CREST_PARTS);
                stripCatcher = makeCatcher(STRIP_PARTS);
            }
            fitCatcher(crestCatcher, scorePanel);
            fitCatcher(stripCatcher, getProp(scorePanel, "mcRightSide") as DisplayObject);
        }

        private function clearBuffHitProxy():void {
            modKeysHeld = false;
            syncTopBar(false);
            disposeBuffHitProxy();
        }

        /**
         * One click area of the catcher: a small shape of its own that starts at its own (0,0) and is moved into place.
         * All areas used to be drawn into the catcher's one Graphics. The client counts the pen's start at (0,0) in, so that
         * shape reached from the stage's top left corner to the HUD bar and swallowed ground pings across the left and
         * middle of the screen. An area far larger than any HUD button is left out, so that one wrong size can't cover
         * the ground either. r is in stage pixels; returns 1 if the area is in use.
         */
        private function addProxyArea(r:Rectangle, pad:Number):int {
            if (r == null || !(r.width > 2) || !(r.height > 2) || stageRef == null) return 0;
            if (r.width > stageRef.stageHeight * 0.6 || r.height > stageRef.stageHeight * 0.15) return 0;
            if (inBar) {
                barArea = barArea == null ? r.clone() : barArea.union(r);
            }
            return placeProxyArea(r, pad);
        }

        private function placeProxyArea(r:Rectangle, pad:Number):int {
            var tl:Point = hudRoot.globalToLocal(new Point(r.x - pad, r.y - pad));
            var br:Point = hudRoot.globalToLocal(new Point(r.x + r.width + pad, r.y + r.height + pad));
            var area:Shape;
            if (proxyUsed < proxyAreas.length) {
                area = proxyAreas[proxyUsed];
            } else {
                area = new Shape();
                area.graphics.beginFill(0x000000, 0.004);
                area.graphics.drawRect(0, 0, 100, 100);
                area.graphics.endFill();
                proxyAreas.push(area);
                buffHitProxy.addChild(area);
            }
            proxyOwners[proxyUsed] = proxyOwner;
            proxyUsed++;
            area.x = tl.x;
            area.y = tl.y;
            area.scaleX = (br.x - tl.x) / 100;
            area.scaleY = (br.y - tl.y) / 100;
            area.visible = true;
            return 1;
        }

        /**
         * The bare parts of the HUD bar between and below its buttons (the rank marks beside Q W E R, the frame): the box
         * around the bar's own buttons, down to the screen's bottom edge. A click there sends nothing and pings nothing.
         */
        private function addBarArea():int {
            var b:Rectangle = barArea;
            barArea = null;
            inBar = false;
            if (b == null) return 0;
            var sh:Number = stageRef.stageHeight;
            if (sh - b.bottom > 0 && sh - b.bottom < sh * 0.03) {
                b.bottom = sh;
            }
            if (b.width > sh * 1.2 || b.height > sh * 0.18 || b.y < sh * 0.75) return 0;
            return placeProxyArea(b, 2);
        }

        /** The "48ms 144fps" text HudScore draws in the top right strip, which takes no clicks itself. */
        private function addNetTextArea():int {
            var rs:DisplayObjectContainer = getProp(scorePanel, "mcRightSide") as DisplayObjectContainer;
            if (rs == null || !isOnScreen(rs)) return 0;
            for (var i:int = 0; i < rs.numChildren; i++) {
                var t:TextField = rs.getChildAt(i) as TextField;
                if (t != null && t.visible && t.text != null && t.text.indexOf("ms") >= 0) {
                    var a:Point = rs.localToGlobal(new Point(t.x, t.y));
                    var c:Point = rs.localToGlobal(new Point(t.x + t.width, t.y + t.height));
                    return addProxyArea(new Rectangle(a.x, a.y, c.x - a.x, c.y - a.y), 0);
                }
            }
            return 0;
        }

        private function drawBuffProxyPanel(panel:DisplayObjectContainer):int {
            if (panel == null || !isOnScreen(panel)) return 0;
            var arr:Array = getProp(panel, "BuffButtons") as Array;
            var count:int = (arr != null && arr.length > 0) ? arr.length : 12;
            if (count > 12) count = 12;
            var drew:int = 0;
            for (var i:int = 0; i < count; i++) {
                var btn:Object = (arr != null && i < arr.length && arr[i] != null) ? arr[i] : getProp(panel, "mcB" + i);
                if (btn is DisplayObject && DisplayObject(btn).visible && DisplayObject(btn).alpha > 0.01) {
                    proxyOwner = hoverOwner(btn);
                    drew += addProxyArea(DisplayObject(btn).getBounds(stageRef), 2);
                    proxyOwner = null;
                }
            }
            return drew;
        }

        private function drawProxyObj(obj:Object, pad:Number, preferIcon:Boolean, passHover:Boolean = true):int {
            if (!(obj is DisplayObject) || !isOnScreen(DisplayObject(obj))) return 0;
            var target:DisplayObject = DisplayObject(obj);
            if (preferIcon) {
                var ic:DisplayObject = getProp(obj, "mcIcon") as DisplayObject;
                if (ic != null && ic.stage != null && ic.visible && ic.alpha > 0.01) {
                    var ir:Rectangle = ic.getBounds(stageRef);
                    if (ir != null && ir.width > 4 && ir.height > 4) {
                        target = ic;
                    }
                }
            }
            proxyOwner = passHover ? hoverOwner(obj) : null;
            var drew:int = addProxyArea(target.getBounds(stageRef), pad);
            proxyOwner = null;
            return drew;
        }

        /**
         * Dawngate's C++ engine only blocks 3D world clicks (and Alt+Click retreat pings) for objects inside
         * the `hud` layer (`hudRoot`) whose Scaleform hit-test is enabled. While Alt or Ctrl is held, we mirror
         * the exact screen bounds of visible buffs, abilities/passive/spells/consumables/ward/HP, open stats,
         * shaper slots, and the Recall button onto a transparent hit-catcher Sprite inside `hudRoot` so
         * Alt+Click and Ctrl+Click always reach HudInfoPing cleanly without triggering world pings or blocking
         * normal left-clicks/hovers when Alt/Ctrl are released.
         */
        private function syncBuffHitProxy(show:Boolean):void {
            if (!show || isSpectating || hudRoot == null || hudRoot.stage == null ||
                isChatInputFocused() || isOnScreen(itemShop) || isOnScreen(scoreboard)) {
                syncTopBar(false);
                onCatcher = false;
                endHover();
                if (buffHitProxy != null) {
                    buffHitProxy.visible = false;
                    buffHitProxy.mouseEnabled = false;
                    try {
                        var ioexOff:Object = getDefinitionByName("scaleform.gfx.InteractiveObjectEx");
                        if (ioexOff != null) ioexOff["setHitTestDisable"](buffHitProxy, true);
                    } catch (eo:Error) {
                    }
                }
                return;
            }
            if (buffHitProxy == null || buffHitProxy.parent !== hudRoot) {
                disposeBuffHitProxy();
                buffHitProxy = new Sprite();
                buffHitProxy.name = "__dgBuffHitProxy";
                buffHitProxy.mouseChildren = false;
                buffHitProxy.buttonMode = true;
                buffHitProxy.addEventListener(MouseEvent.MOUSE_DOWN, onBuffBtnMouseDown, false, 999999, false);
                buffHitProxy.addEventListener(MouseEvent.MOUSE_MOVE, onProxyMove, false, 0, false);
                buffHitProxy.addEventListener(MouseEvent.ROLL_OVER, onProxyMove, false, 0, false);
                buffHitProxy.addEventListener(MouseEvent.ROLL_OUT, onProxyOut, false, 0, false);
                hudRoot.addChild(buffHitProxy);
            } else if (hudRoot.getChildIndex(buffHitProxy) != hudRoot.numChildren - 1) {
                hudRoot.setChildIndex(buffHitProxy, hudRoot.numChildren - 1);
            }
            proxyUsed = 0;
            barArea = null;
            inBar = false;
            var drew:int = 0;
            if (isOnScreen(buffsPanel)) {
                drew += drawBuffProxyPanel(buffsPanel);
            }
            if (isOnScreen(targetBuffsPanel)) {
                drew += drawBuffProxyPanel(targetBuffsPanel);
            }
            inBar = true;
            if (isOnScreen(abilityPanel)) {
                var i:int;
                drew += drawProxyObj(unwrapHudBtn(abilityPanel, "mcPassive"), 2, true);
                for (i = 0; i < 4; i++) {
                    drew += drawProxyObj(unwrapHudBtn(abilityPanel, "mcAbility" + i), 2, true, false);
                }
                for (i = 0; i < 3; i++) {
                    drew += drawProxyObj(unwrapHudBtn(abilityPanel, "mcSpell" + i), 2, true);
                }
                drew += drawProxyObj(unwrapHudBtn(abilityPanel, "mcWard"), 3, true);
                for (i = 0; i < 2; i++) {
                    drew += drawProxyObj(unwrapHudBtn(abilityPanel, "mcCons" + i), 3, true);
                }
                var hpObj:Object = getProp(abilityPanel, "xmcHpResource");
                if (hpObj == null) hpObj = unwrapHudBtn(abilityPanel, "mcHpResource");
                drew += drawProxyObj(hpObj, 2, false);
                if (hpObj != null) {
                    drew += drawProxyObj(getProp(hpObj, "mcEmptyBar"), 2, false);
                    drew += drawProxyObj(getProp(hpObj, "mcResEmpty"), 2, false);
                }
            }
            if (isOnScreen(shaperPanel)) {
                var j:int;
                for (j = 0; j < 6; j++) {
                    drew += drawProxyObj(unwrapHudBtn(shaperPanel, "mcItem" + j), 2, true);
                }
                drew += drawProxyObj(unwrapHudBtn(shaperPanel, "mcIcon"), 2, true);
                drew += drawProxyObj(getProp(shaperPanel, "mcLevel"), 3, false);
                drew += drawProxyObj(unwrapHudBtn(shaperPanel, "mcRole"), 3, false);
                drew += drawProxyObj(unwrapHudBtn(shaperPanel, "mcPerk"), 3, false);
                drew += drawProxyObj(getProp(shaperPanel, "mcXpEmpty"), 3, false);
                inBar = false; // the shop button and the stats can stand outside the bar
                drew += drawProxyObj(unwrapHudBtn(shaperPanel, "mcShopBtn"), 2, false);
                var hudBus:Object = stageRef != null ? stageRef.getChildByName("__dgHudBus") : null;
                var cells:Array = (hudBus != null && hudBus.hasOwnProperty("statCells")) ? (hudBus["statCells"] as Array) : null;
                if (cells != null && cells.length > 0) {
                    for (j = 0; j < cells.length; j++) {
                        var sc:Object = cells[j];
                        if (sc == null) continue;
                        var addedStat:int = drawProxyObj(sc.tipObj, 2, false);
                        if (addedStat == 0) addedStat = drawProxyObj(sc.valueObj, 4, false);
                        drew += addedStat;
                    }
                } else {
                    for (j = 0; j < 6; j++) {
                        var stAdded:int = drawProxyObj(unwrapHudBtn(shaperPanel, "mcStatTip" + j), 2, false);
                        if (stAdded == 0) stAdded = drawProxyObj(getProp(shaperPanel, "mcStat" + j), 4, false);
                        drew += stAdded;
                    }
                }
            }
            inBar = false;
            syncTopBar(true);
            drew += addBarArea();
            drew += addNetTextArea();
            if (isOnScreen(minimapPanel)) {
                drew += drawProxyObj(unwrapHudBtn(minimapPanel, "mcReturnToBase"), 4, false);
            }
            for (var rest:int = proxyUsed; rest < proxyAreas.length; rest++) {
                proxyAreas[rest].visible = false;
            }
            buffHitProxy.visible = (drew > 0);
            buffHitProxy.mouseEnabled = (drew > 0);
            try {
                var ioexOn:Object = getDefinitionByName("scaleform.gfx.InteractiveObjectEx");
                if (ioexOn != null) ioexOn["setHitTestDisable"](buffHitProxy, drew == 0);
            } catch (e2:Error) {
            }
        }

        private function onStageResize(e:Event):void {
            // Runs before game HUD resize handlers (priority 999999): restore panels to 1.0 baselines
            // so Dawngate lays them out cleanly for the new stage dimensions, then re-scale after 2 frames.
            resetHudScale();
            hudLastSW = -1;
            hudLastSH = -1;
            hudRebaseFrames = 2;
        }

        private function onStageMouseSuppress(e:MouseEvent):void {
            if (getTimer() <= suppressUntil) {
                e.stopImmediatePropagation();
                e.preventDefault();
            }
        }

        // =========================================================================
        // Main Click Dispatch (Capture Phase)
        // =========================================================================
        private function onStageMouseDown(e:MouseEvent):void {
            if (e == null || e === lastMouseDownEvt) {
                return;
            }
            lastMouseDownEvt = e;
            if (isSpectating) {
                return;
            }
            // Left mouse button only (Scaleform MouseEventEx.buttonIdx == 0)
            if (e.hasOwnProperty("buttonIdx") && e["buttonIdx"] != 0) {
                return;
            }
            if (hudRoot == null || hudRoot.stage == null || abilityPanel == null || abilityPanel.stage == null) {
                // Front-end menus: clicking the top-left DAWNGATE logo while reviewing match details (history.html)
                // inside HomePageView must navigate the Home WebView back to home.html.
                if (isMainMenuLogoClick(e.target as DisplayObject)) {
                    resetHomePageToLanding();
                }
                return;
            }
            // Do not intercept while typing in chat
            if (isChatInputFocused()) {
                return;
            }

            var sx:Number = e.stageX;
            var sy:Number = e.stageY;
            var modHeld:Boolean = e.ctrlKey || e.altKey;
            if (!modHeld && modKeysHeld) {
                modKeysHeld = false;
                syncBuffHitProxy(false);
            }
            var handled:Boolean = false;

            // Lazy instant lookup for Scoreboard (hud3) & ItemShopUI (hud2) in case just opened before next 500ms tick
            if (scoreboard == null || scoreboard.stage == null) {
                ensureScoreboardFound();
            }
            if (modHeld && (itemShop == null || itemShop.stage == null)) {
                ensureItemShopFound();
            }
            if (modHeld && (targetPanel == null || targetPanel.stage == null)) {
                ensureTargetPanelFound();
            }
            if (modHeld && (buffsPanel == null || buffsPanel.stage == null || targetBuffsPanel == null || targetBuffsPanel.stage == null)) {
                ensureBuffsPanelsFound();
            }

            // 1. Tab Scoreboard: plain Left-Click OR Alt/Ctrl + Left-Click (excluding Close button)
            // Our own board (HudBoard) says itself what is under the mouse, from the sizes it drew; the check by place is for
            // the game's old board ("board": 0)
            var boardAt:Function = ownBoard();
            if (boardAt != null) {
                var zone:Object = boardAt(sx, sy);
                if (zone != null) {
                    if (handleBoardZone(zone)) {
                        consumeEvent(e);
                    }
                    return; // on the board nothing behind it is meant, also where a part has nothing to say
                }
            } else if (isOnScreen(scoreboard) && hitRect(scoreboard, sx, sy)) {
                var closeBtn:DisplayObject = getProp(scoreboard, "mcCloseButton") as DisplayObject;
                if (closeBtn == null || !hitRect(closeBtn, sx, sy)) {
                    handled = handleScoreboardClick(sx, sy);
                    if (handled) {
                        consumeEvent(e);
                        return;
                    }
                }
            }

            // 2. Everything else on HUD / Shop requires Alt + Click or Ctrl + Click
            if (!modHeld) {
                return;
            }
            // An enemy portrait of our own row (HudTeam): its own listener, right after this one, sends the ping
            if (e.target is DisplayObject && DisplayObject(e.target).name == "__dgFoe") {
                return;
            }

            // A click that landed on the HUD beside the open shop is the HUD's: its buttons carry mRollOverId like the
            // shop's items, so an ability came out as "Can purchase Shadoweave" and an ally's portrait as item "4"
            var onBar:Boolean = isDescendantOf(e.target as DisplayObject, abilityPanel) ||
                isDescendantOf(e.target as DisplayObject, shaperPanel) ||
                isDescendantOf(e.target as DisplayObject, teamPanel) ||
                isDescendantOf(e.target as DisplayObject, targetPanel);
            if (!onBar && isOnScreen(itemShop) && hitRect(itemShop, sx, sy)) {
                handled = handleItemShopClick(e.target as DisplayObject, sx, sy);
            }
            if (!handled && isOnScreen(abilityPanel)) {
                handled = handleAbilityPanelClick(sx, sy);
            }
            if (!handled && isOnScreen(shaperPanel)) {
                handled = handleShaperPanelClick(sx, sy);
            }
            if (!handled && isOnScreen(minimapPanel)) {
                handled = handleMinimapRecallClick(sx, sy);
            }
            if (!handled && isOnScreen(targetBuffsPanel)) {
                handled = handleBuffsClick(targetBuffsPanel, true, e.target as DisplayObject, sx, sy);
            }
            if (!handled && isOnScreen(targetPanel) && hitRect(targetPanel, sx, sy)) {
                handled = handleTargetPanelClick(sx, sy);
            }
            if (!handled && isOnScreen(teamPanel) && hitRect(teamPanel, sx, sy)) {
                handled = handleTeamPanelClick(sx, sy);
            }
            if (!handled && isOnScreen(enemyTeamPanel) && hitRect(enemyTeamPanel, sx, sy)) {
                handled = handleEnemyTeamPanelClick(sx, sy);
            }
            if (!handled && isOnScreen(scorePanel) && hitRect(scorePanel, sx, sy)) {
                handled = handleScorePanelClick(sx, sy);
            }
            if (!handled && isOnScreen(buffsPanel)) {
                handled = handleBuffsClick(buffsPanel, false, e.target as DisplayObject, sx, sy);
            }
            if (!handled && isOnScreen(minimapPanel)) {
                handled = handleMinimapParasiteClick(sx, sy);
            }

            if (handled) {
                consumeEvent(e);
            }
        }

        private function isMainMenuLogoClick(target:DisplayObject):Boolean {
            var cur:DisplayObject = target;
            for (var depth:int = 0; cur != null && depth < 10; depth++) {
                try {
                    if (cur.name == "mcButtonLogo") {
                        return true;
                    }
                    var qn:String = getQualifiedClassName(cur);
                    if (qn != null && qn.indexOf("MainMenuLogoButton") >= 0) {
                        return true;
                    }
                } catch (e:Error) {
                }
                cur = cur.parent;
            }
            return false;
        }

        private function resetHomePageToLanding():void {
            var js:String = "if(typeof goHome==='function'){goHome();}else if(location.href.indexOf('home.html')<0&&location.href.indexOf('profile.html')<0){location.href='home.html';}";
            var ran:Boolean = false;
            try {
                var gcCls:Object = getDefinitionByName("com.gravity.framework.component.GComponent");
                if (gcCls != null) {
                    var found:Array = [];
                    var seeds:Array = ["homePage", "homepage", "HomePage", "playerProfile"];
                    for (var si:int = 0; si < seeds.length; si++) {
                        var seed:Object = gcCls["find"](seeds[si]);
                        if (seed == null) continue;
                        var root:Object = seed;
                        for (var up:int = 0; up < 32 && root.parent != null; up++) {
                            root = root.parent;
                        }
                        collectHomePageViews(root, found, 0);
                        if (found.length > 0) break;
                    }
                    for (var hi:int = 0; hi < found.length; hi++) {
                        var hv:Object = found[hi];
                        var body:Object = getProp(hv, "bodyView");
                        var wv:Object = body != null ? (getProp(body, "webView") || getProp(body, "_web")) : null;
                        if (wv != null && wv.hasOwnProperty("executeJavascript")) {
                            wv["executeJavascript"](js);
                            ran = true;
                        }
                    }
                }
            } catch (e:Error) {
            }
            if (!ran && stageRef != null) {
                // Fallback: locate any visible maxis.WebView on stage (history.html has goHome() and not profile.html)
                try {
                    var q:Array = [stageRef];
                    var dq:Array = [0];
                    var qi:int = 0;
                    var visited:int = 0;
                    while (qi < q.length && visited < 2500) {
                        var cur:DisplayObjectContainer = q[qi] as DisplayObjectContainer;
                        var d:int = dq[qi];
                        qi++;
                        if (cur == null) continue;
                        var qn:String = getQualifiedClassName(cur);
                        if (qn != null && qn.indexOf("WebView") >= 0 && cur.hasOwnProperty("executeJavascript")) {
                            cur["executeJavascript"](js);
                        }
                        if (d < 10) {
                            var n:int = cur.numChildren;
                            for (var i:int = 0; i < n; i++) {
                                var ch:DisplayObject = cur.getChildAt(i);
                                if (ch is DisplayObjectContainer) {
                                    visited++;
                                    q.push(ch);
                                    dq.push(d + 1);
                                }
                            }
                        }
                    }
                } catch (e2:Error) {
                }
            }
        }

        private function collectHomePageViews(comp:Object, out:Array, depth:int):void {
            if (comp == null || depth > 20) return;
            try {
                var v:Object = getProp(comp, "view");
                if (v != null && getQualifiedClassName(v).indexOf("HomePageView") >= 0 && out.indexOf(v) < 0) {
                    out.push(v);
                }
                var ch:Object = getProp(comp, "children");
                var n:int = ch != null ? int(ch.length) : 0;
                for (var i:int = 0; i < n; i++) {
                    collectHomePageViews(ch[i], out, depth + 1);
                }
            } catch (e:Error) {
            }
        }

        private function consumeEvent(e:MouseEvent):void {
            suppressUntil = getTimer() + 350;
            e.stopImmediatePropagation();
            e.preventDefault();
        }

        // Unwrap a HudKit group holder Sprite back to the underlying game clip if needed
        private static function unwrapHudBtn(panel:Object, name:String):Object {
            var obj:Object = getProp(panel, name);
            if (obj == null) return null;
            if (obj is DisplayObjectContainer && !obj.hasOwnProperty("mRollOverId") && !obj.hasOwnProperty("mcIcon")) {
                var inner:DisplayObject = DisplayObjectContainer(obj).getChildByName(name);
                if (inner != null) return inner;
            }
            return obj;
        }

        // Hit-test a HUD icon button using its exact mcIcon bounds first (so HudBar's tight layout never overlaps neighbors)
        private function hitHudBtn(btn:Object, sx:Number, sy:Number, pad:Number = 2):Boolean {
            if (!(btn is DisplayObject) || !isOnScreen(DisplayObject(btn))) return false;
            var ic:DisplayObject = getProp(btn, "mcIcon") as DisplayObject;
            if (ic != null && ic.stage != null && ic.visible && ic.alpha > 0.01) {
                var ir:Rectangle = ic.getBounds(stageRef);
                if (ir != null && ir.width > 4 && ir.height > 4) {
                    return sx >= ir.x - pad && sx <= ir.x + ir.width + pad &&
                        sy >= ir.y - pad && sy <= ir.y + ir.height + pad;
                }
            }
            return hitRectPad(DisplayObject(btn), sx, sy, pad);
        }

        private static function itemAssetFromIcon(btn:Object):String {
            if (btn == null) return "";
            var ic:Object = getProp(btn, "mcIcon");
            var res:String = "";
            if (ic != null) {
                res = strProp(ic, "Resource");
                if (res == "") res = strProp(ic, "url");
            }
            if (res == "") {
                res = strProp(btn, "Resource");
                if (res == "") res = strProp(btn, "url");
            }
            if (res == "" || res == "null") return "";
            var sl:int = Math.max(res.lastIndexOf("/"), res.lastIndexOf("\\"));
            var base:String = sl >= 0 ? res.substr(sl + 1) : res;
            var dot:int = base.indexOf(".");
            if (dot > 0) base = base.substr(0, dot);
            if (base == "") return "";
            return base + ".Item";
        }

        // =========================================================================
        // 1. Own AbilityPanel (Q, W, E, R, Passive, Spells 0-2, Ward, Cons, HP/Res)
        // =========================================================================
        private function handleAbilityPanelClick(sx:Number, sy:Number):Boolean {
            var i:int;
            var btn:Object;

            // Q / W / E / R
            for (i = 0; i < 4; i++) {
                btn = unwrapHudBtn(abilityPanel, "mcAbility" + i);
                if (btn is DisplayObject && hitHudBtn(btn, sx, sy, 2)) {
                    var abId:String = strProp(btn, "mRollOverId");
                    var abName:String = getAbilityName(abId);
                    var label:String = ABILITY_KEYS[i] + (abName != "" ? " (" + abName + ")" : "");
                    if (!isAbilityLearned(i)) {
                        return sendPing("AB", label, "Not learned yet", "CD");
                    }
                    var cd:int = readButtonCooldown(btn);
                    if (cd > 0) {
                        return sendPing("AB", label, cd + "s", "CD");
                    }
                    var st:int = readButtonStacks(btn);
                    if (st >= 0) {
                        return sendPing("AB", label, st + (st == 1 ? " charge" : " charges"), st > 0 ? "OK" : "CD");
                    }
                    if (isOutOfResource(btn, abId)) {
                        return sendPing("AB", label, "Not enough Resource", "CD");
                    }
                    return sendPing("AB", label, "Ready", "OK");
                }
            }

            // Passive
            btn = unwrapHudBtn(abilityPanel, "mcPassive");
            if (btn is DisplayObject && hitHudBtn(btn, sx, sy, 2)) {
                var pId:String = strProp(btn, "mRollOverId");
                var pName:String = getAbilityName(pId);
                var pLabel:String = "Passive" + (pName != "" ? " (" + pName + ")" : "");
                var pCd:int = readButtonCooldown(btn);
                if (pCd > 0) {
                    return sendPing("AB", pLabel, pCd + "s", "CD");
                }
                return sendPing("AB", pLabel, "Ready", "OK");
            }

            // Own Battle Spells (Spell0..2: Vanquish, Blink, Stasis, etc.)
            for (i = 0; i < 3; i++) {
                btn = unwrapHudBtn(abilityPanel, "mcSpell" + i);
                if (btn is DisplayObject && hitHudBtn(btn, sx, sy, 2)) {
                    var spId:String = strProp(btn, "mRollOverId");
                    var roType:int = intProp(btn, "mRollOverType");
                    if (spId == "" || roType == 8) {
                        if (isSpellSlotOpen(i)) {
                            return sendPing("SP", "Spell " + String(i + 1), "No spell chosen yet", "CD");
                        }
                        return sendPing("SP", "Spell " + String(i + 1), "Not unlocked yet", "CD");
                    }
                    var spName:String = getSpellName(spId);
                    var spCd:int = readButtonCooldown(btn);
                    if (spCd > 0) {
                        return sendPing("SP", spName, spCd + "s", "CD");
                    }
                    return sendPing("SP", spName, "Ready", "OK");
                }
            }

            // Ward
            btn = unwrapHudBtn(abilityPanel, "mcWard");
            if (btn is DisplayObject && hitHudBtn(btn, sx, sy, 3)) {
                var wName:String = "Ward";
                var wCd:int = readButtonCooldown(btn);
                if (wCd > 0) {
                    return sendPing("IT", wName, wCd + "s", "CD");
                }
                var wSt:int = readButtonStacks(btn);
                if (wSt >= 0) {
                    return sendPing("IT", wName, wSt + (wSt == 1 ? " charge" : " charges"), wSt > 0 ? "OK" : "CD");
                }
                return sendPing("IT", wName, "Ready", "OK");
            }

            // Consumables (Cons0..1)
            for (i = 0; i < 2; i++) {
                btn = unwrapHudBtn(abilityPanel, "mcCons" + i);
                if (btn is DisplayObject && hitHudBtn(btn, sx, sy, 3)) {
                    var cId:String = strProp(btn, "mRollOverId");
                    if (cId == "") {
                        cId = itemAssetFromIcon(btn);
                    }
                    if (cId == "") {
                        return false;
                    }
                    var cName:String = getItemName(cId);
                    var cCd:int = readButtonCooldown(btn);
                    if (cCd > 0) {
                        return sendPing("IT", cName, cCd + "s", "CD");
                    }
                    var cSt:int = readButtonStacks(btn);
                    if (cSt > 0) {
                        return sendPing("IT", cName, cSt + (cSt == 1 ? " charge" : " charges"), "OK");
                    }
                    return sendPing("IT", cName, "Ready", "OK");
                }
            }

            // Health & Resource bars (works both alive and dead, even when native text fields clear on death)
            var hpRes:DisplayObject = (getProp(abilityPanel, "xmcHpResource") || unwrapHudBtn(abilityPanel, "mcHpResource")) as DisplayObject;
            if (hpRes != null) {
                var emptyHp:DisplayObject = getProp(hpRes, "mcEmptyBar") as DisplayObject;
                var emptyRes:DisplayObject = getProp(hpRes, "mcResEmpty") as DisplayObject;
                var hitResBar:Boolean = (emptyRes != null && emptyRes.stage != null && hitRectPad(emptyRes, sx, sy, 3));
                var hitHpBar:Boolean = (emptyHp != null && emptyHp.stage != null && hitRectPad(emptyHp, sx, sy, 3));
                var hitWhole:Boolean = (!hitResBar && !hitHpBar && hitRectPad(hpRes, sx, sy, 3));
                if (hitResBar || hitHpBar || hitWhole) {
                    var r:Rectangle = hpRes.getBounds(stageRef);
                    var cover:DisplayObject = getProp(abilityPanel, "mcResourceCover") as DisplayObject;
                    if (cover == null && hpRes.parent != null) {
                        cover = hpRes.parent.getChildByName("mcResourceCover");
                    }
                    var hasRes:Boolean = (cover == null || !cover.visible);
                    var maxRes:int = parseDigits(textOf(getProp(hpRes, "mcMaxRes")));
                    var curRes:int = parseDigits(textOf(getProp(hpRes, "mcCurRes")));
                    if (maxRes <= 0 && cachedMaxRes > 0 && (hasRes || cachedHasRes)) {
                        maxRes = cachedMaxRes;
                        hasRes = true;
                    }
                    if (curRes < 0) curRes = 0;
                    var wantRes:Boolean = hitResBar || (!hitHpBar && r != null && r.height > 4 && sy >= r.y + r.height * 0.56);
                    if (hasRes && maxRes > 0 && wantRes) {
                        var rPct:int = Math.max(0, Math.min(100, Math.round(curRes * 100 / maxRes)));
                        return sendPing("RS", String(rPct), curRes + " / " + maxRes, "Resource");
                    }
                    var maxHp:int = parseDigits(textOf(getProp(hpRes, "mcMaxHp")));
                    var curHp:int = parseDigits(textOf(getProp(hpRes, "mcCurHp")));
                    if (maxHp <= 0 && cachedMaxHp > 0) {
                        maxHp = cachedMaxHp;
                    }
                    if (curHp < 0) curHp = 0;
                    if (maxHp > 0) {
                        var hPct:int = Math.max(0, Math.min(100, Math.round(curHp * 100 / maxHp)));
                        return sendPing("HP", String(hPct), curHp + " / " + maxHp, "");
                    }
                }
            }

            return false;
        }

        // =========================================================================
        // 2. Own ShaperPanel (Open Stats, Items 0-5, Vim, Level/XP, Own Portrait)
        // =========================================================================
        private function handleStatsPanelClick(sx:Number, sy:Number):Boolean {
            var hudBus:Object = stageRef != null ? stageRef.getChildByName("__dgHudBus") : null;
            var cells:Array = (hudBus != null && hudBus.hasOwnProperty("statCells")) ? (hudBus["statCells"] as Array) : null;
            var i:int;
            if (cells != null && cells.length > 0) {
                for (i = 0; i < cells.length; i++) {
                    var sc:Object = cells[i];
                    if (sc == null) continue;
                    var tipD:DisplayObject = sc.tipObj as DisplayObject;
                    var valD:DisplayObject = sc.valueObj as DisplayObject;
                    var hitCell:Boolean = (tipD != null && isOnScreen(tipD) && hitRectPad(tipD, sx, sy, 3)) ||
                        (valD != null && isOnScreen(valD) && hitRectPad(valD, sx, sy, 5));
                    if (hitCell) {
                        var sVal:String = trim(stripHtml(textOf(valD)));
                        var sLbl:String = sc.label != null ? String(sc.label) : "Stat";
                        if (sVal != "") {
                            return sendPing("ST", sLbl, sVal, "");
                        }
                    }
                }
            }
            // Fallback for classic HUD (no HudShaper statCells)
            var fallbackNames:Array = ["Attack Damage", "Armor", "Magic Resistance", "Power", "Haste", "Movement Speed"];
            var roIds:Array = getProp(shaperPanel, "mStatsRolloverIds") as Array;
            for (i = 0; i < 6; i++) {
                var stTip:DisplayObject = unwrapHudBtn(shaperPanel, "mcStatTip" + i) as DisplayObject;
                var stValObj:DisplayObject = getProp(shaperPanel, "mcStat" + i) as DisplayObject;
                if ((stTip != null && isOnScreen(stTip) && hitRectPad(stTip, sx, sy, 3)) ||
                    (stValObj != null && isOnScreen(stValObj) && hitRectPad(stValObj, sx, sy, 5))) {
                    var fv:String = trim(stripHtml(textOf(stValObj)));
                    if (fv == "") continue;
                    var fl:String = fallbackNames[i];
                    if (roIds != null && i < roIds.length && roIds[i] != null) {
                        try {
                            var td:Object = ExternalInterface.call("Global.GetShaperStatTooltipData", roIds[i]);
                            if (td != null && td.title != null && String(td.title) != "") {
                                fl = trim(stripHtml(String(td.title)));
                            }
                        } catch (se:Error) {
                        }
                    }
                    return sendPing("ST", fl, fv, "");
                }
            }
            return false;
        }

        private function handleShaperPanelClick(sx:Number, sy:Number):Boolean {
            // Open bottom-left Stats panel
            if (handleStatsPanelClick(sx, sy)) {
                return true;
            }

            // Inventory Items 0..5
            for (var i:int = 0; i < 6; i++) {
                var btn:Object = unwrapHudBtn(shaperPanel, "mcItem" + i);
                if (btn is DisplayObject && hitHudBtn(btn, sx, sy, 2)) {
                    var itId:String = strProp(btn, "mRollOverId");
                    if (itId == "") {
                        return false;
                    }
                    var itName:String = getItemName(itId);
                    var itCd:int = readButtonCooldown(btn);
                    if (itCd > 0) {
                        return sendPing("IT", itName, itCd + "s", "CD");
                    }
                    if (itemHasActive(itId)) {
                        return sendPing("IT", itName, "Ready", "OK");
                    }
                    return sendPing("IT", itName, "", "NONE");
                }
            }

            // Current Vim (classic mcCoins or HudShaper's mcShopBtn laid over the new vimBox)
            var coinsObj:DisplayObject = getProp(shaperPanel, "mcCoins") as DisplayObject;
            var shopBtnObj:DisplayObject = unwrapHudBtn(shaperPanel, "mcShopBtn") as DisplayObject;
            if ((coinsObj != null && hitRectPad(coinsObj, sx, sy, 6)) ||
                (shopBtnObj != null && hitRectPad(shopBtnObj, sx, sy, 2))) {
                var vimVal:int = parseDigits(textOf(coinsObj));
                if (vimVal >= 0) {
                    return sendPing("VM", fmtNum(vimVal), "", "");
                }
            }

            // XP bar (Level + % to next level)
            var lvlObj:DisplayObject = getProp(shaperPanel, "mcLevel") as DisplayObject;
            var xpObj:DisplayObject = getProp(shaperPanel, "mcXp") as DisplayObject;
            var xpFull:DisplayObject = getProp(shaperPanel, "mcXpFull") as DisplayObject;
            var xpEmpty:DisplayObject = getProp(shaperPanel, "mcXpEmpty") as DisplayObject;
            if ((xpObj != null && hitRectPad(xpObj, sx, sy, 4)) ||
                (xpEmpty != null && hitRectPad(xpEmpty, sx, sy, 4))) {
                var lvl:int = parseDigits(textOf(lvlObj));
                if (lvl <= 0) lvl = 1;
                if (lvl >= 20) {
                    return sendPing("XP", String(lvl), "MAX", "");
                }
                var xpPct:int = computeXpPercent(xpFull, xpEmpty, xpObj);
                return sendPing("XP", String(lvl), String(xpPct), "");
            }

            // Own Level badge (mcLevel on Shaper icon -> Level only, matching Tab scoreboard)
            if (lvlObj != null && hitRectPad(lvlObj, sx, sy, 4)) {
                var badgeLvl:int = parseDigits(textOf(lvlObj));
                if (badgeLvl <= 0) badgeLvl = 1;
                return sendPing("RP", getLocalShaperName(), String(badgeLvl), "A_LVL");
            }

            // Own Role icon on ShaperPanel (Gladiator, Tactician, Hunter, Predator)
            var myRoleBtn:Object = unwrapHudBtn(shaperPanel, "mcRole");
            if (myRoleBtn is DisplayObject && hitRectPad(DisplayObject(myRoleBtn), sx, sy, 4)) {
                var myRoleName:String = resolveRoleName(myRoleBtn);
                if (myRoleName != "") {
                    return sendPing("RL", getLocalShaperName(), myRoleName, "A");
                }
            }

            // Own Loadout / Spiritstone passive icon (mcPerk) - checked before mcIcon!
            var myPerkBtn:Object = unwrapHudBtn(shaperPanel, "mcPerk");
            if (myPerkBtn is DisplayObject && hitRectPad(DisplayObject(myPerkBtn), sx, sy, 4)) {
                return sendPing("LD", getLocalShaperName(), readSpiritstonePassives(myPerkBtn), "S");
            }

            // Own Portrait (always Alive or Respawning in Xs; Level is pinged strictly from the level number box)
            var iconObj:DisplayObject = unwrapHudBtn(shaperPanel, "mcIcon") as DisplayObject;
            var nameObj:DisplayObject = getProp(shaperPanel, "mcName") as DisplayObject;
            if (iconObj != null && hitHudBtn(iconObj, sx, sy, 2)) {
                var myShaper:String = getLocalShaperName();
                var myResp:int = readButtonCooldown(iconObj);
                if (myResp > 0) {
                    return sendPing("RP", myShaper, "Respawning in " + myResp + "s", "A_DEAD");
                }
                return sendPing("RP", myShaper, "Alive", "A_OK");
            }
            if (nameObj != null && hitRect(nameObj, sx, sy)) {
                var myShaperN:String = getLocalShaperName();
                var myRespN:int = readButtonCooldown(iconObj);
                if (myRespN > 0) {
                    return sendPing("RP", myShaperN, "Respawning in " + myRespN + "s", "A_DEAD");
                }
                return sendPing("RP", myShaperN, "Alive", "A_OK");
            }

            return false;
        }

        // =========================================================================
        // 2b. Top-Left TargetPanel (Self, Ally, Enemy, or NPC)
        // =========================================================================
        private function handleTargetPanelClick(sx:Number, sy:Number):Boolean {
            if (targetPanel == null) return false;
            var now:int = getTimer();
            var bus:Object = PingChatFmt.getBus(stageRef);

            var tIcon:Object = getProp(targetPanel, "mcIcon");
            var tShaper:String = shaperNameFromButton(tIcon);
            var isShaperTarget:Boolean = (tShaper != "");
            if (!isShaperTarget) {
                tShaper = nonShaperNameFromTarget(tIcon, targetPanel);
            }
            var myShaper:String = getLocalShaperName();
            var isSelf:Boolean = (isShaperTarget && tShaper == myShaper);
            var isEnemy:Boolean = false;
            var tPlayerName:String = "";
            if (isShaperTarget && scoreboard != null) {
                var onBlue:Boolean = false;
                var onRed:Boolean = false;
                var bluePlayer:String = "";
                for (var bi:int = 0; bi < 5; bi++) {
                    var bRow:DisplayObjectContainer = getProp(scoreboard, "mcBlue" + bi) as DisplayObjectContainer;
                    if (bRow != null && bRow.visible && bRow.y < 625) {
                        var bp:String = trim(textOf(getProp(bRow, "mcName")));
                        var bs:String = resolveRowShaperName(bRow, bp);
                        if (bs == tShaper || bp == tShaper) {
                            onBlue = true;
                            bluePlayer = bp;
                        }
                    }
                    var rRow:DisplayObjectContainer = getProp(scoreboard, "mcRed" + bi) as DisplayObjectContainer;
                    if (rRow != null && rRow.visible && rRow.y < 625) {
                        var rp:String = trim(textOf(getProp(rRow, "mcName")));
                        var rs:String = resolveRowShaperName(rRow, rp);
                        if (rs == tShaper || rp == tShaper) {
                            onRed = true;
                        }
                    }
                }
                if (onRed && !onBlue) {
                    isEnemy = true;
                    isSelf = false;
                } else if (onBlue) {
                    tPlayerName = bluePlayer;
                    if (isLocalRow(bluePlayer, tShaper)) {
                        isSelf = true;
                    }
                }
            }
            var displayTarget:String = tShaper != "" ? tShaper : "Target";
            var sideTag:String = isShaperTarget ? (isEnemy ? "E" : "A") : "N";

            // (a) Items 0..5
            var i:int;
            for (i = 0; i < 6; i++) {
                var itBtn:Object = getProp(targetPanel, "mcItem" + i);
                if (itBtn is DisplayObject && DisplayObject(itBtn).visible && hitRect(DisplayObject(itBtn), sx, sy)) {
                    var itId:String = strProp(itBtn, "mRollOverId");
                    if (itId == "") return false;
                    var itName:String = getItemName(itId);
                    if (isSelf) {
                        var ownCd:int = readOwnItemCooldownBySlot(i);
                        if (ownCd <= 0) ownCd = readButtonCooldown(itBtn);
                        if (ownCd > 0) return sendPing("IT", itName, ownCd + "s", "CD");
                        if (itemHasActive(itId)) return sendPing("IT", itName, "Ready", "OK");
                        return sendPing("IT", itName, "", "NONE");
                    }
                    if (isEnemy) return sendPing("EI", displayTarget, itName, "");
                    return sendPing("AI", displayTarget, itName, "");
                }
            }

            // (b) Consumables 0..1
            for (i = 0; i < 2; i++) {
                var cBtn:Object = getProp(targetPanel, "mcCons" + i);
                if (cBtn is DisplayObject && DisplayObject(cBtn).visible && hitRect(DisplayObject(cBtn), sx, sy)) {
                    var cId:String = strProp(cBtn, "mRollOverId");
                    if (cId == "") return false;
                    var cName:String = getItemName(cId);
                    if (isSelf) {
                        var cCd:int = readButtonCooldown(cBtn);
                        if (cCd > 0) return sendPing("IT", cName, cCd + "s", "CD");
                        return sendPing("IT", cName, "Ready", "OK");
                    }
                    if (isEnemy) return sendPing("EI", displayTarget, cName, "");
                    return sendPing("AI", displayTarget, cName, "");
                }
            }

            // (c) Battle Spells 0..2
            for (i = 0; i < 3; i++) {
                var spBtn:Object = getProp(targetPanel, "mcSpell" + i);
                if (spBtn is DisplayObject && DisplayObject(spBtn).visible && hitRect(DisplayObject(spBtn), sx, sy)) {
                    var spId:String = strProp(spBtn, "mRollOverId");
                    if (spId == "") return false;
                    var spName:String = getSpellName(spId);
                    if (isEnemy) {
                        return sendPing("ES", displayTarget, spName, "");
                    }
                    var allyCd:int = getAllySpellCooldown(isSelf, tPlayerName, tShaper, i, now, bus);
                    if (isSelf) {
                        if (allyCd > 0) return sendPing("SP", spName, allyCd + "s", "CD");
                        return sendPing("SP", spName, "Ready", "OK");
                    }
                    if (allyCd > 0) return sendPing("AS", displayTarget, spName, allyCd + "s");
                    if (allyCd == 0) return sendPing("AS", displayTarget, spName, "Ready");
                    return sendPing("AS", displayTarget, spName, "");
                }
            }

            // (d) Loadout / Spiritstone passives (mcPerk) - checked before mcIcon!
            var tPerk:Object = getProp(targetPanel, "mcPerk");
            if (tPerk is DisplayObject && DisplayObject(tPerk).visible && hitRectPad(DisplayObject(tPerk), sx, sy, 4)) {
                return sendPing("LD", displayTarget, readSpiritstonePassives(tPerk), isSelf ? "S" : sideTag);
            }

            // (e) Role icon (mcRole)
            var tRole:Object = getProp(targetPanel, "mcRole");
            if (tRole is DisplayObject && DisplayObject(tRole).visible && hitRectPad(DisplayObject(tRole), sx, sy, 4)) {
                var rName:String = resolveRoleName(tRole);
                if (rName != "") {
                    return sendPing("RL", displayTarget, rName, sideTag);
                }
            }

            // (f) Health & Resource bars (mcHealthRes)
            var tHpRes:DisplayObject = getProp(targetPanel, "mcHealthRes") as DisplayObject;
            if (tHpRes != null && tHpRes.visible && hitRect(tHpRes, sx, sy)) {
                var hr:Rectangle = tHpRes.getBounds(stageRef);
                var maxRes:int = parseDigits(textOf(getProp(tHpRes, "mcMaxRes")));
                var curRes:int = parseDigits(textOf(getProp(tHpRes, "mcCurRes")));
                if (maxRes > 0 && hr != null && sy >= hr.y + hr.height * 0.56) {
                    var rPct:int = Math.max(0, Math.min(100, Math.round(curRes * 100 / maxRes)));
                    if (isSelf) return sendPing("RS", String(rPct), curRes + " / " + maxRes, "Resource");
                    return sendPing("TRS", displayTarget, String(rPct), sideTag);
                }
                var maxHp:int = parseDigits(textOf(getProp(tHpRes, "mcMaxHp")));
                var curHp:int = parseDigits(textOf(getProp(tHpRes, "mcCurHp")));
                if (maxHp > 0) {
                    var hPct:int = Math.max(0, Math.min(100, Math.round(curHp * 100 / maxHp)));
                    if (isSelf) return sendPing("HP", String(hPct), curHp + " / " + maxHp, "");
                    return sendPing("THP", displayTarget, String(hPct), sideTag);
                }
            }

            // (g) Level badge (mcLevel)
            var tLvlObj:DisplayObject = getProp(targetPanel, "mcLevel") as DisplayObject;
            if (tLvlObj != null && tLvlObj.visible && hitRectPad(tLvlObj, sx, sy, 4)) {
                var tLvl:int = parseDigits(textOf(tLvlObj));
                if (tLvl > 0) {
                    return sendPing("RP", displayTarget, String(tLvl), sideTag + "_LVL");
                }
            }

            // (h) Portrait Icon (mcIcon):
            //     - Shapers: top half = Level, bottom half = Alive / Respawning in Xs
            //     - Non-Shapers (Parasite, jungle creatures, minions, spirit workers, striders, wards, bindings):
            //       ping current Health (or Alive if no numeric HP)
            if (tIcon is DisplayObject && DisplayObject(tIcon).visible && hitRect(DisplayObject(tIcon), sx, sy)) {
                if (!isShaperTarget) {
                    return pingTargetUnitHealthOrStatus(tHpRes, displayTarget, sideTag);
                }
                var tir:Rectangle = DisplayObject(tIcon).getBounds(stageRef);
                if (tir != null && tir.height > 4 && sy < tir.y + tir.height * 0.5) {
                    var ilvl:int = parseDigits(textOf(tLvlObj));
                    if (ilvl > 0) {
                        return sendPing("RP", displayTarget, String(ilvl), sideTag + "_LVL");
                    }
                }
                var tResp:int = readButtonCooldown(tIcon);
                if (tResp > 0) {
                    return sendPing("RP", displayTarget, "Respawning in " + tResp + "s", sideTag + "_DEAD");
                }
                return sendPing("RP", displayTarget, "Alive", sideTag + "_OK");
            }

            // (i) Fallback: clicking anywhere else on TargetPanel (e.g. background / stats on Parasite, wards,
            //     minions, jungle creatures, spirit workers, striders) pings its Health or Alive status!
            if (!isShaperTarget) {
                return pingTargetUnitHealthOrStatus(tHpRes, displayTarget, sideTag);
            }

            return false;
        }

        private function pingTargetUnitHealthOrStatus(tHpRes:DisplayObject, displayTarget:String, sideTag:String):Boolean {
            if (tHpRes != null) {
                var maxHp:int = parseDigits(textOf(getProp(tHpRes, "mcMaxHp")));
                var curHp:int = parseDigits(textOf(getProp(tHpRes, "mcCurHp")));
                if (maxHp > 0) {
                    var hPct:int = Math.max(0, Math.min(100, Math.round(curHp * 100 / maxHp)));
                    return sendPing("THP", displayTarget, String(hPct), sideTag);
                }
            }
            return sendPing("RP", displayTarget, "Alive", sideTag + "_OK");
        }

        private function nonShaperNameFromTarget(tIcon:Object, panel:DisplayObjectContainer):String {
            // 1. Direct name text field if present
            var nm:String = trim(textOf(getProp(panel, "mcName")));
            if (nm != "") return nm;

            // 2. Inspect mcIcon Resource / url / mRollOverId / mTooltip
            var res:String = "";
            if (tIcon != null) {
                var ic:Object = getProp(tIcon, "mcIcon");
                if (ic != null) {
                    res = strProp(ic, "Resource");
                    if (res == "") res = strProp(ic, "url");
                }
                if (res == "") res = strProp(tIcon, "Resource");
                if (res == "") res = strProp(tIcon, "url");
                if (res == "") res = strProp(tIcon, "mRollOverId");
            }
            var low:String = res.toLowerCase();
            if (low != "") {
                if (low.indexOf("parasite") >= 0) return "Parasite";
                if (low.indexOf("flocklord") >= 0) return "Flocklord";
                if (low.indexOf("creepboar") >= 0 || low.indexOf("boar") >= 0) return "Boar";
                if (low.indexOf("creepdeer") >= 0 || low.indexOf("deer") >= 0) return "Stag";
                if (low.indexOf("creepfish") >= 0 || low.indexOf("fish") >= 0) return "Muck";
                if (low.indexOf("creepugger") >= 0 || low.indexOf("ugger") >= 0) return "Ugger";
                if (low.indexOf("fungus") >= 0) return "Fungus";
                if (low.indexOf("minion_follower") >= 0 || low.indexOf("worker") >= 0) return "Spirit Worker";
                if (low.indexOf("strider") >= 0 || low.indexOf("spirit_stage") >= 0) return "Strider";
                if (low.indexOf("melee") >= 0 && low.indexOf("minion") >= 0) return "Melee Minion";
                if (low.indexOf("ranged") >= 0 && low.indexOf("minion") >= 0) return "Ranged Minion";
                if (low.indexOf("ward") >= 0) return "Ward";
                if (low.indexOf("titan") >= 0) return "Binding";
                if (low.indexOf("coreblue") >= 0 || low.indexOf("corered") >= 0 || low.indexOf("guardian") >= 0) return "Guardian";

                // Generic basename cleanup (e.g. "foo_bar_portrait.dds" -> "Foo Bar")
                var sl:int = low.lastIndexOf("/");
                var base:String = sl >= 0 ? res.substring(sl + 1) : res;
                var dotPos:int = base.lastIndexOf(".");
                if (dotPos > 0) base = base.substring(0, dotPos);
                var bLow:String = base.toLowerCase();
                if (bLow.length > 9 && bLow.substr(bLow.length - 9) == "_portrait") {
                    base = base.substring(0, base.length - 9);
                    bLow = base.toLowerCase();
                }
                if (bLow.length > 5 && bLow.substr(bLow.length - 5) == "_icon") {
                    base = base.substring(0, base.length - 5);
                }
                base = trim(base.split("_").join(" "));
                if (base != "") {
                    return base.charAt(0).toUpperCase() + base.substring(1);
                }
            }
            return "Target";
        }

        private static const KNOWN_SPIRITSTONES:Array = [
            "Scavenger", "Brawler", "Ravager", "Adventurer", "Hoplite",
            "Outrider", "Berserker", "Reaper", "Warden", "Duelist",
            "Rogue", "Marauder", "Vanguard", "Colossus", "Spellweaver",
            "Piledriver", "Savant", "Mender", "Invigorate"
        ];

        private function readSpiritstonePassives(perkBtn:Object):String {
            var raw:String = "";
            var props:Array = ["mRollOverId", "tooltipText", "_tooltipText", "mTooltip", "tooltip"];
            for (var p:int = 0; p < props.length; p++) {
                var s:String = strProp(perkBtn, props[p]);
                if (s != "") {
                    raw = s;
                    break;
                }
            }
            if (raw == "") {
                return "No Spiritstone passive";
            }
            var found:Array = [];
            var seen:Object = {};
            // 1. Parse official Locale format: <font color="#FFFF99">PassiveName</font>:
            var lower:String = raw.toLowerCase();
            var idx:int = 0;
            while (idx >= 0) {
                var fStart:int = lower.indexOf("#ffff99", idx);
                if (fStart < 0) break;
                var gt:int = raw.indexOf(">", fStart);
                if (gt < 0) break;
                var fEnd:int = lower.indexOf("</font>", gt + 1);
                if (fEnd < 0) break;
                var after:String = trim(raw.substr(fEnd + 7, 3));
                var nm:String = trim(raw.substring(gt + 1, fEnd));
                if (nm != "" && after.charAt(0) == ":" && !seen[nm]) {
                    seen[nm] = true;
                    found.push(nm);
                }
                idx = fEnd + 7;
            }
            // 2. Fallback: plain text "PassiveName:" match against all Spiritstone passives
            if (found.length == 0) {
                for (var k:int = 0; k < KNOWN_SPIRITSTONES.length; k++) {
                    var ks:String = KNOWN_SPIRITSTONES[k];
                    if (raw.indexOf(ks + ":") >= 0 && !seen[ks]) {
                        seen[ks] = true;
                        found.push(ks);
                    }
                }
            }
            return found.length > 0 ? found.join(", ") : "No Spiritstone passive";
        }

        // =========================================================================
        // 3. Tab Scoreboard (Allies mcBlue0..4, Enemies mcRed0..4)
        // =========================================================================
        // HudBoard's "what is there" (zone(): null off the board), null while the game's old board is in use
        private function ownBoard():Function {
            var hudBus:Object = stageRef != null ? stageRef.getChildByName("__dgHudBus") : null;
            return hudBus != null && hudBus.hasOwnProperty("boardAt") ? hudBus["boardAt"] as Function : null;
        }

        // A click on a part of HudBoard. The lines are the ones the old board, the team portraits and the buffs already send,
        // so every client can show them.
        private function handleBoardZone(z:Object):Boolean {
            switch (String(z.kind)) {
            case "parasite":
                return z.left > 0 ? sendPing("OB", "Parasite", "Spawning in " + fmtMinSec(int(z.left)), "CD") : sendPing("BF", "Parasite", "", "");
            case "camp":
                var camp:String = String(z.camp);
                return sendPing("BF", z.pigs ? "Money Pigs (" + (z.top ? "Top" : "Bottom") + ")" : (camp.indexOf("The ") == 0 ? camp.substr(4) : camp) + " (" + z.name + " Buff)",
                    z.left > 0 ? "Back in " + fmtMinSec(int(z.left)) : "", z.pigs ? "" : z.ours ? "A:Our jungle" : "E:jungle");
            case "lane":
                return sendVimLead(String(z.lane), z.a, z.b, "");
            case "teams":
                return sendVimLead("Team Vim", z.a, z.b, " (" + thousands(z.a) + " to " + thousands(z.b) + ")");
            }
            var row:DisplayObjectContainer = z.clip as DisplayObjectContainer;
            if (row == null) {
                return false;
            }
            var enemy:Boolean = z.enemy === true, side:String = enemy ? "E" : "A";
            var who:String = resolveRowShaperName(row, String(z.who));
            if (who == "") {
                who = z.shaper != "" ? String(z.shaper) : String(z.who);
            }
            if (who == "") {
                return false;
            }
            var left:int = int(z.left);
            switch (String(z.kind)) {
            case "name":
                return sendPing("RP", who, z.off ? "Disconnected" : z.back > 0 ? "Respawning in " + int(z.back) + "s" : "Alive", side + (z.off || z.back > 0 ? "_DEAD" : "_OK"));
            case "level":
                return z.level > 0 && sendPing("RP", who, String(int(z.level)), side + "_LVL");
            case "role":
                return sendPing("RL", who, String(z.role), side);
            case "pay":
                return sendPing(enemy ? "EI" : "AI", who, "Bounty: " + int(z.pays) + " Vim", "");
            case "ult":
                if (enemy) {
                    return sendPing("ES", who, "Ultimate (R)", ""); // never an enemy's cooldown
                }
                return left == -3 ? sendPing("AI", who, "Ultimate (R)", "") :
                    sendPing("AR", who, left == -1 ? "Not learned yet" : left == -2 ? "On cooldown" : left > 0 ? shortTime(left) : "Ready", left == 0 ? "OK" : "CD");
            }
            var place:String = z.kind == "item" ? "mcItem" : z.kind == "cons" ? "mcCons" : z.kind == "spell" ? "mcSpell" : "";
            var id:String = place == "" ? "" : strProp(getProp(row, place + int(z.slot)), "mRollOverId");
            if (id == "") {
                return false;
            }
            if (z.kind == "spell") {
                var known:int = enemy ? -2 : getAllySpellCooldown(z.me === true, String(z.who), who, int(z.slot), getTimer(), PingChatFmt.getBus(stageRef));
                return enemy ? sendPing("ES", who, getSpellName(id), "") :
                    sendPing("AS", who, getSpellName(id), left > 0 ? shortTime(left) : known == 0 ? "Ready" : known > 0 ? shortTime(known) : "");
            }
            var thing:String = getItemName(id) + (z.count > 1 ? " (" + int(z.count) + ")" : "");
            var ownCd:int = z.me === true && z.kind == "item" ? readOwnItemCooldownBySlot(int(z.slot)) : 0;
            return sendPing(enemy ? "EI" : "AI", who, thing, ownCd > 0 ? ownCd + "s" : "");
        }

        private function sendVimLead(what:String, ours:Number, theirs:Number, more:String):Boolean {
            var even:Boolean = Math.abs(ours - theirs) < 50;
            return sendPing("OB", what, (even ? "Even" : thousands(ours - theirs) + " Vim " + (ours > theirs ? "ahead" : "behind")) + more,
                even ? "CD" : ours > theirs ? "ALLY" : "ENEMY");
        }

        private static function thousands(v:Number):String {
            var t:int = Math.round(Math.abs(v) / 100);
            return int(t / 10) + "." + t % 10 + "k";
        }

        private function shortTime(s:int):String {
            return s > 99 ? fmtMinSec(s) : s + "s";
        }

        private function handleScoreboardClick(sx:Number, sy:Number):Boolean {
            if (checkScoreboardTeam(false, sx, sy)) {
                return true;
            }
            if (checkScoreboardTeam(true, sx, sy)) {
                return true;
            }
            return false;
        }

        private function checkScoreboardTeam(isEnemy:Boolean, sx:Number, sy:Number):Boolean {
            var pfx:String = isEnemy ? "mcRed" : "mcBlue";
            var now:int = getTimer();
            var bus:Object = PingChatFmt.getBus(stageRef);

            for (var i:int = 0; i < 5; i++) {
                var row:DisplayObjectContainer = getProp(scoreboard, pfx + i) as DisplayObjectContainer;
                if (row == null || !row.visible || row.y >= 625) {
                    continue;
                }
                if (!hitRectPad(row, sx, sy, 2)) {
                    continue;
                }
                var rowPlayer:String = trim(textOf(getProp(row, "mcName")));
                var rowShaper:String = resolveRowShaperName(row, rowPlayer);
                if (rowShaper == "" && rowPlayer == "") {
                    continue;
                }
                var displayShaper:String = rowShaper != "" ? rowShaper : rowPlayer;
                var isSelf:Boolean = !isEnemy && isLocalRow(rowPlayer, rowShaper);

                // (a) Battle Spells 0..2 (e.g., Vanquish, Blink, Stasis)
                var s:int;
                for (s = 0; s < 3; s++) {
                    var spBtn:Object = getProp(row, "mcSpell" + s);
                    if (spBtn is DisplayObject && hitRect(DisplayObject(spBtn), sx, sy)) {
                        var spId:String = strProp(spBtn, "mRollOverId");
                        if (spId == "") {
                            return false;
                        }
                        var spName:String = getSpellName(spId);
                        if (isEnemy) {
                            // Strict League rule: NEVER reveal hidden enemy cooldowns
                            return sendPing("ES", displayShaper, spName, "");
                        }
                        // Ally Spell: read exact live seconds!
                        var allyCd:int = getAllySpellCooldown(isSelf, rowPlayer, rowShaper, s, now, bus);
                        if (allyCd > 0) {
                            return sendPing("AS", displayShaper, spName, allyCd + "s");
                        }
                        if (allyCd == 0) {
                            return sendPing("AS", displayShaper, spName, "Ready");
                        }
                        // Fallback if bot or unsynced
                        return sendPing("AS", displayShaper, spName, "");
                    }
                }

                // (b) Items 0..5 & Consumables 0..1
                for (s = 0; s < 6; s++) {
                    var itBtn:Object = getProp(row, "mcItem" + s);
                    if (itBtn is DisplayObject && hitRect(DisplayObject(itBtn), sx, sy)) {
                        var itId:String = strProp(itBtn, "mRollOverId");
                        if (itId == "") {
                            return false;
                        }
                        var itName:String = getItemName(itId);
                        if (isEnemy) {
                            return sendPing("EI", displayShaper, itName, "");
                        }
                        var selfItCd:int = isSelf ? readOwnItemCooldownBySlot(s) : 0;
                        return sendPing("AI", displayShaper, itName, selfItCd > 0 ? selfItCd + "s" : "");
                    }
                }
                for (s = 0; s < 2; s++) {
                    var cBtn:Object = getProp(row, "mcCons" + s);
                    if (cBtn is DisplayObject && hitRect(DisplayObject(cBtn), sx, sy)) {
                        var cId:String = strProp(cBtn, "mRollOverId");
                        if (cId == "") {
                            return false;
                        }
                        var cName:String = getItemName(cId);
                        if (isEnemy) {
                            return sendPing("EI", displayShaper, cName, "");
                        }
                        return sendPing("AI", displayShaper, cName, "");
                    }
                }

                // (c) Role (Gladiator, Tactician, Hunter, Predator)
                var roleBtn:Object = getProp(row, "mcRole");
                if (roleBtn is DisplayObject && hitRectPad(DisplayObject(roleBtn), sx, sy, 2)) {
                    var rName:String = resolveRoleName(roleBtn);
                    if (rName != "") {
                        return sendPing("RL", displayShaper, rName, isEnemy ? "E" : "A");
                    }
                }

                // (d) Level
                var lvlTf:DisplayObject = getProp(row, "mcLevel") as DisplayObject;
                if (lvlTf != null && hitRectPad(lvlTf, sx, sy, 4)) {
                    var lvlNum:int = parseDigits(textOf(lvlTf));
                    if (lvlNum > 0) {
                        return sendPing("RP", displayShaper, String(lvlNum), isEnemy ? "E_LVL" : "A_LVL");
                    }
                }

                // (d) Portrait or Player Name -> Alive / Respawning in Xs
                var portrait:DisplayObject = getProp(row, "mcPlayer") as DisplayObject;
                var nameTf:DisplayObject = getProp(row, "mcName") as DisplayObject;
                if ((portrait != null && hitRectPad(portrait, sx, sy, 2)) ||
                    (nameTf != null && hitRectPad(nameTf, sx, sy, 2))) {
                    var resp:int = readScoreboardRowRespawn(row, isEnemy, isSelf, displayShaper, i);
                    if (resp > 0) {
                        return sendPing("RP", displayShaper, "Respawning in " + resp + "s", isEnemy ? "E_DEAD" : "A_DEAD");
                    }
                    return sendPing("RP", displayShaper, "Alive", isEnemy ? "E_OK" : "A_OK");
                }
            }
            return false;
        }

        // =========================================================================
        // 4. Side TeamPanel & EnemyTeamPanel (Ultimates + Portraits)
        // =========================================================================
        private function handleTeamPanelClick(sx:Number, sy:Number):Boolean {
            var now:int = getTimer();
            var bus:Object = PingChatFmt.getBus(stageRef);

            for (var i:int = 0; i < 4; i++) {
                var mate:DisplayObjectContainer = getProp(teamPanel, "mcTeamMate" + i) as DisplayObjectContainer;
                if (mate == null || !mate.visible) {
                    continue;
                }
                if (!hitRectPad(mate, sx, sy, 4)) {
                    continue;
                }
                var iconBtn:Object = getProp(mate, "mcIcon");
                var shaperName:String = shaperNameFromButton(iconBtn);
                if (shaperName == "") shaperName = "Ally " + String(i + 1);

                // Check Ultimate indicator (mcUltOn / mcUltOff - use getBounds even when visible==false!)
                var ultOn:DisplayObject = getProp(mate, "mcUltOn") as DisplayObject;
                var ultOff:DisplayObject = getProp(mate, "mcUltOff") as DisplayObject;
                var hitUlt:Boolean = false;
                if (ultOn != null && hitRectPad(ultOn, sx, sy, 4)) hitUlt = true;
                else if (ultOff != null && hitRectPad(ultOff, sx, sy, 4)) hitUlt = true;

                if (hitUlt) {
                    var rCd:int = getAllyUltState(shaperName, now, bus);
                    if (rCd == -1) {
                        return sendPing("AR", shaperName, "Not learned yet", "CD");
                    }
                    if (rCd > 0) {
                        return sendPing("AR", shaperName, rCd + "s", "CD");
                    }
                    if (rCd == 0) {
                        return sendPing("AR", shaperName, "Ready", "OK");
                    }
                    // Fallback from native mcUltOn indicator (bots / not synced yet)
                    var ultReady:Boolean = (ultOn != null && ultOn.visible);
                    return sendPing("AR", shaperName, ultReady ? "Ready" : "On cooldown", ultReady ? "OK" : "CD");
                }

                // Ally Level badge (mcLevel / mcLevelBg on updated TeamPanel portraits)
                var mateLvlObj:DisplayObject = getProp(mate, "mcLevel") as DisplayObject;
                var mateLvlBg:DisplayObject = getProp(mate, "mcLevelBg") as DisplayObject;
                if ((mateLvlObj != null && mateLvlObj.visible && hitRectPad(mateLvlObj, sx, sy, 4)) ||
                    (mateLvlBg != null && mateLvlBg.visible && hitRectPad(mateLvlBg, sx, sy, 4))) {
                    var mateLvl:int = parseDigits(textOf(mateLvlObj));
                    if (mateLvl > 0) {
                        return sendPing("RP", shaperName, String(mateLvl), "A_LVL");
                    }
                }

                // Portrait -> Alive / Respawning in Xs
                var resp:int = readButtonCooldown(iconBtn);
                if (resp > 0) {
                    return sendPing("RP", shaperName, "Respawning in " + resp + "s", "A_DEAD");
                }
                return sendPing("RP", shaperName, "Alive", "A_OK");
            }
            return false;
        }

        private function handleEnemyTeamPanelClick(sx:Number, sy:Number):Boolean {
            for (var i:int = 0; i < 5; i++) {
                var en:DisplayObjectContainer = getProp(enemyTeamPanel, "mcEnemy" + i) as DisplayObjectContainer;
                if (en == null || !en.visible) {
                    continue;
                }
                if (!hitRectPad(en, sx, sy, 4)) {
                    continue;
                }
                var iconBtn:Object = getProp(en, "mcIcon");
                var shaperName:String = shaperNameFromButton(iconBtn);
                if (shaperName == "") shaperName = "Shaper";
                var resp:int = readButtonCooldown(iconBtn);
                if (resp > 0) {
                    return sendPing("RP", shaperName, "Respawning in " + resp + "s", "E_DEAD");
                }
                return sendPing("RP", shaperName, "Alive", "E_OK");
            }
            return false;
        }

        // =========================================================================
        // 5. ScorePanel (Ping ms + Spirit Wells)
        // =========================================================================
        private function handleScorePanelClick(sx:Number, sy:Number):Boolean {
            var pingTf:DisplayObject = getProp(scorePanel, "Ping") as DisplayObject;
            var pingLbl:DisplayObject = getProp(scorePanel, "PingLabel") as DisplayObject;
            var rs:DisplayObjectContainer = getProp(scorePanel, "mcRightSide") as DisplayObjectContainer;
            var hitPing:Boolean = (isOnScreen(pingTf) && hitRectPad(pingTf, sx, sy, 6)) ||
                (isOnScreen(pingLbl) && hitRectPad(pingLbl, sx, sy, 6));
            var netMs:int = -1;
            if (!hitPing && rs != null && rs.stage != null && rs.visible) {
                // HudScore hides mcPing/mcPingLabel and draws "48ms 144fps" in the right box of mcRightSide.mcBg2. Measured
                // in the strip's own units, as HudScore places that text: in stage pixels the box came out over the fifth
                // enemy portrait at HUD Scale 150 %
                var rp:Point = rs.globalToLocal(new Point(sx, sy));
                var bg2:DisplayObject = getProp(rs, "mcBg2") as DisplayObject;
                if (bg2 != null && bg2.stage != null) {
                    var br:Rectangle = bg2.getBounds(rs);
                    if (br.width > 20 && br.height > 8 &&
                        rp.x >= br.x + br.width * 0.72 && rp.x <= br.x + br.width + 2 &&
                        rp.y >= br.y - 2 && rp.y <= br.y + br.height) {
                        hitPing = true;
                    }
                }
                for (var ri:int = 0; ri < rs.numChildren; ri++) {
                    var rch:DisplayObject = rs.getChildAt(ri);
                    if (rch is TextField && rch.visible) {
                        var rt:String = TextField(rch).text;
                        if (rt != null && rt.indexOf("ms") >= 0) {
                            if (rp.x >= rch.x - 4 && rp.x <= rch.x + rch.width + 4 &&
                                rp.y >= rch.y - 4 && rp.y <= rch.y + rch.height + 4) {
                                hitPing = true;
                            }
                            if (netMs < 0) {
                                netMs = parseDigits(rt);
                            }
                        }
                    }
                }
            }
            if (hitPing) {
                var ms:int = parseDigits(textOf(pingTf));
                if (ms < 0 && rs != null) {
                    ms = parseDigits(textOf(getProp(rs, "mcPing")));
                }
                if (ms < 0) {
                    ms = netMs;
                }
                if (ms >= 0) {
                    return sendPing("MS", String(ms), "", "");
                }
            }

            // Spirit Wells (mcMineStatus0..3)
            for (var i:int = 0; i < 4; i++) {
                var well:DisplayObject = getProp(scorePanel, "mcMineStatus" + i) as DisplayObject;
                if (well != null && well.visible && hitRectPad(well, sx, sy, 4)) {
                    var st:Object = describeSpiritWell(well);
                    return sendPing("OB", "Spirit Well", st.text, st.tag);
                }
            }
            return false;
        }

        private function describeSpiritWell(well:DisplayObject):Object {
            var ownerMc:MovieClip = getProp(well, "mcOwner") as MovieClip;
            var statusMc:MovieClip = getProp(well, "mcStatus") as MovieClip;
            var sl:String = (statusMc != null && statusMc.currentLabel != null) ? String(statusMc.currentLabel) : "";
            var ol:String = (ownerMc != null && ownerMc.currentLabel != null) ? String(ownerMc.currentLabel) : "";
            if (sl == "locked") return {text: "Locked", tag: "CD"};
            if (sl == "danger") return {text: "Under Attack", tag: "CD"};
            if (ol == "BlueTeam") return {text: "Controlled by Allies", tag: "ALLY"};
            if (ol == "RedTeam") return {text: "Controlled by Enemies", tag: "ENEMY"};
            return {text: "Available", tag: "OK"};
        }

        // =========================================================================
        // 6. Buffs & TargetBuffs (Vanquish, Ward CD, Jungle buffs, active buffs, etc.)
        // =========================================================================
        private function isDescendantOf(node:DisplayObject, ancestor:DisplayObject):Boolean {
            var cur:DisplayObject = node;
            while (cur != null) {
                if (cur === ancestor) return true;
                cur = cur.parent;
            }
            return false;
        }

        private function handleBuffsClick(panel:DisplayObjectContainer, isTarget:Boolean, targetObj:DisplayObject, sx:Number, sy:Number):Boolean {
            var fn:String = isTarget ? "TargetBuffs.GetInfo" : "Buffs.GetInfo";
            var arr:Array = getProp(panel, "BuffButtons") as Array;
            var count:int = (arr != null && arr.length > 0) ? arr.length : 12;
            if (count > 12) count = 12;
            for (var i:int = 0; i < count; i++) {
                var btn:Object = (arr != null && i < arr.length && arr[i] != null) ? arr[i] : getProp(panel, "mcB" + i);
                if (btn is DisplayObject && DisplayObject(btn).visible && DisplayObject(btn).alpha > 0.01 &&
                    ((targetObj != null && isDescendantOf(targetObj, DisplayObject(btn))) || hitRectPad(DisplayObject(btn), sx, sy, 6))) {
                    var rawId:* = getProp(btn, "mRollOverId");
                    var slotIdx:int = i;
                    if (rawId is int && int(rawId) >= 0) {
                        slotIdx = int(rawId);
                    } else if (rawId != null && String(rawId) != "" && !isNaN(Number(rawId))) {
                        slotIdx = int(Number(rawId));
                    }
                    var info:Object = null;
                    try {
                        info = ExternalInterface.call(fn, int(slotIdx));
                    } catch (e:Error) {
                    }
                    if ((info == null || (info.name == null && info.description == null)) && slotIdx != i) {
                        try {
                            info = ExternalInterface.call(fn, int(i));
                        } catch (e2:Error) {
                        }
                    }
                    if (info != null) {
                        var bName:String = (info.name != null) ? trim(stripHtml(String(info.name))) : "";
                        if (bName == "" && info.description != null) {
                            bName = trim(stripHtml(String(info.description)));
                            var nl:int = bName.indexOf("\n");
                            if (nl > 0) bName = trim(bName.substring(0, nl));
                            if (bName.length > 48) bName = bName.substring(0, 45) + "...";
                        }
                        if (bName != "") {
                            var st:int = readButtonStacks(btn);
                            var remStr:String = formatBuffRemaining(info.timeRemaining, btn);
                            var tOwner:String = "";
                            if (isTarget) {
                                tOwner = resolveTargetBuffOwnerTag();
                            }
                            if (bName.toLowerCase() == "vanquish") {
                                if (!isTarget || tOwner == "") {
                                    // Own buff bar (above abilities) or top-left TargetBuffs when targeting own Shaper:
                                    // show live true damage value as "Vanquish (330)" (yellow parens, white value)
                                    return sendPing("VQ", bName, st > 0 ? String(st) : "", "");
                                }
                                // Another Shaper's Vanquish buff in top-left HUD: never show true damage value in chat ping
                                return sendPing("BF", bName, "", tOwner);
                            }
                            if (st > 0) {
                                bName = bName + " (" + st + (st == 1 ? " stack)" : " stacks)");
                            }
                            return sendPing("BF", bName, remStr, tOwner);
                        }
                    }
                }
            }
            return false;
        }

        private function resolveTargetBuffOwnerTag():String {
            if (targetPanel == null || targetPanel.stage == null) {
                ensureTargetPanelFound();
            }
            if (targetPanel == null) {
                return "";
            }
            var tIcon:Object = getProp(targetPanel, "mcIcon");
            var tShaper:String = shaperNameFromButton(tIcon);
            var isShaperTarget:Boolean = (tShaper != "");
            if (!isShaperTarget) {
                var npcName:String = nonShaperNameFromTarget(tIcon, targetPanel);
                return (npcName != "") ? ("N:" + npcName) : "";
            }
            var myShaper:String = getLocalShaperName();
            var isSelf:Boolean = (tShaper == myShaper);
            var isEnemy:Boolean = false;
            if (scoreboard == null || scoreboard.stage == null) {
                ensureScoreboardFound();
            }
            if (scoreboard != null) {
                var onBlue:Boolean = false;
                var onRed:Boolean = false;
                var bluePlayer:String = "";
                for (var bi:int = 0; bi < 5; bi++) {
                    var bRow:DisplayObjectContainer = getProp(scoreboard, "mcBlue" + bi) as DisplayObjectContainer;
                    if (bRow != null && bRow.visible && bRow.y < 625) {
                        var bp:String = trim(textOf(getProp(bRow, "mcName")));
                        var bs:String = resolveRowShaperName(bRow, bp);
                        if (bs == tShaper || bp == tShaper) {
                            onBlue = true;
                            bluePlayer = bp;
                        }
                    }
                    var rRow:DisplayObjectContainer = getProp(scoreboard, "mcRed" + bi) as DisplayObjectContainer;
                    if (rRow != null && rRow.visible && rRow.y < 625) {
                        var rp:String = trim(textOf(getProp(rRow, "mcName")));
                        var rs:String = resolveRowShaperName(rRow, rp);
                        if (rs == tShaper || rp == tShaper) {
                            onRed = true;
                        }
                    }
                }
                if (onRed && !onBlue) {
                    isEnemy = true;
                    isSelf = false;
                } else if (onBlue && isLocalRow(bluePlayer, tShaper)) {
                    isSelf = true;
                }
            }
            if (isSelf) {
                return "";
            }
            return (isEnemy ? "E:" : "A:") + tShaper;
        }

        private function formatBuffRemaining(rawInfoTime:*, btn:Object):String {
            var s:String = (rawInfoTime != null && rawInfoTime !== undefined) ? trim(stripHtml(String(rawInfoTime))) : "";
            if (s == "") {
                var tl:Object = getProp(btn, "mcTimeLeft");
                if (tl == null && btn.hasOwnProperty("TimerText")) {
                    tl = btn["TimerText"];
                }
                if (tl != null && (!(tl is DisplayObject) || DisplayObject(tl).visible)) {
                    s = trim(textOf(tl));
                }
            }
            if (s == "") {
                return "";
            }
            var low:String = s.toLowerCase();
            if (low.indexOf("time remaining:") == 0) {
                s = trim(s.substring(15));
            } else if (low.indexOf("remaining:") == 0) {
                s = trim(s.substring(10));
            }
            if (s == "" || s == "0" || s == "0s" || s == "0.0" || s == "0.0s" || s == "0:00") {
                return "";
            }
            var n:Number = Number(s);
            if (!isNaN(n)) {
                if (n <= 0.05) return "";
                return String(Math.ceil(n)) + "s";
            }
            return s;
        }

        // =========================================================================
        // 7a. Recall Button (bottom-right of HUD bar / minimap)
        // =========================================================================
        private function handleMinimapRecallClick(sx:Number, sy:Number):Boolean {
            if (minimapPanel == null) return false;
            var btn:Object = unwrapHudBtn(minimapPanel, "mcReturnToBase");
            if (btn is DisplayObject && isOnScreen(DisplayObject(btn)) && hitRectPad(DisplayObject(btn), sx, sy, 4)) {
                if (isCurrentlyRecalling()) {
                    return sendPing("RC", "Recalling", "", "ACTIVE");
                }
                return sendPing("RC", "Recall", "", "");
            }
            return false;
        }

        private static function collectTextRecursive(obj:DisplayObject, depth:int):String {
            if (obj == null || depth > 4) return "";
            if (obj is TextField) {
                var t:String = TextField(obj).text;
                return t != null ? t : "";
            }
            if (obj is DisplayObjectContainer) {
                var c:DisplayObjectContainer = DisplayObjectContainer(obj);
                var out:String = "";
                for (var i:int = 0; i < c.numChildren; i++) {
                    var sub:String = collectTextRecursive(c.getChildAt(i), depth + 1);
                    if (sub != "") out += " " + sub;
                }
                return out;
            }
            return "";
        }

        private function isCurrentlyRecalling():Boolean {
            // 1. Check active ChannelBar (channelBarMC1..5)
            if ((channelBarPanel == null || channelBarPanel.stage == null) && stageRef != null) {
                channelBarPanel = findByChildren(stageRef, "channelBarMC1", "channelBarMC2", 8);
            }
            if (channelBarPanel != null && channelBarPanel.stage != null) {
                for (var ci:int = 1; ci <= 5; ci++) {
                    var barMc:DisplayObject = getProp(channelBarPanel, "channelBarMC" + ci) as DisplayObject;
                    if (barMc != null && isOnScreen(barMc)) {
                        var rawTxt:String = stripHtml(collectTextRecursive(barMc, 0)).toLowerCase();
                        if (rawTxt.indexOf("recall") >= 0 || rawTxt.indexOf("return") >= 0 || rawTxt.indexOf("locus") >= 0) {
                            return true;
                        }
                        try {
                            var infoObj:Object = ExternalInterface.call("ChannelBar.GetChannelBarInfo", ci - 1);
                            if (infoObj != null) {
                                var infoStr:String = (String(infoObj.title || "") + " " + String(infoObj.name || "") + " " + String(infoObj.text || "")).toLowerCase();
                                if (infoStr.indexOf("recall") >= 0 || infoStr.indexOf("return") >= 0 || infoStr.indexOf("locus") >= 0) {
                                    return true;
                                }
                            }
                        } catch (ce:Error) {
                        }
                    }
                }
            }
            // 2. Check own Buffs panel for modifier_returntobase / Recall buff
            if (buffsPanel != null && buffsPanel.stage != null && isOnScreen(buffsPanel)) {
                var arr:Array = getProp(buffsPanel, "BuffButtons") as Array;
                var count:int = (arr != null && arr.length > 0) ? arr.length : 12;
                if (count > 12) count = 12;
                for (var bi:int = 0; bi < count; bi++) {
                    var b:Object = (arr != null && bi < arr.length && arr[bi] != null) ? arr[bi] : getProp(buffsPanel, "mcB" + bi);
                    if (!(b is DisplayObject) || !DisplayObject(b).visible || DisplayObject(b).alpha <= 0.01) continue;
                    var bRes:String = (strProp(b, "mRollOverId") + " " + itemAssetFromIcon(b)).toLowerCase();
                    if (bRes.indexOf("returntobase") >= 0 || bRes.indexOf("recall") >= 0) {
                        return true;
                    }
                    var slotIdx:int = bi;
                    var rawId:* = getProp(b, "mRollOverId");
                    if (rawId is int && int(rawId) >= 0) slotIdx = int(rawId);
                    else if (rawId != null && String(rawId) != "" && !isNaN(Number(rawId))) slotIdx = int(Number(rawId));
                    try {
                        var bInfo:Object = ExternalInterface.call("Buffs.GetInfo", int(slotIdx));
                        if (bInfo != null) {
                            var bn:String = stripHtml(String(bInfo.name || "") + " " + String(bInfo.description || "")).toLowerCase();
                            if (bn.indexOf("recall") >= 0 || bn.indexOf("return to base") >= 0 || bn.indexOf("returning to") >= 0) {
                                return true;
                            }
                        }
                    } catch (be:Error) {
                    }
                }
            }
            return false;
        }

        // =========================================================================
        // 7. Minimap Parasite Timer (Alt/Ctrl + Click over center Parasite pit)
        // =========================================================================
        private function handleMinimapParasiteClick(sx:Number, sy:Number):Boolean {
            var mcMap:DisplayObject = getProp(minimapPanel, "mcMinimap") as DisplayObject;
            if (mcMap == null) {
                return false;
            }
            var p0:Point = mcMap.localToGlobal(new Point(0, 0));
            var p1:Point = mcMap.localToGlobal(new Point(260, 260));
            var r:Rectangle = new Rectangle(p0.x, p0.y, p1.x - p0.x, p1.y - p0.y);
            if (r.width < 20 || r.height < 20) {
                r = mcMap.getBounds(stageRef);
            }
            // Center of mcMinimap (Parasite pit), scaled proportionally to the live minimap size (HUD Scale + HudMap +/-)
            var cx:Number = r.x + r.width * 0.5;
            var cy:Number = r.y + r.height * 0.5;
            var rx:Number = Math.max(24, r.width * 0.15);
            var ry:Number = Math.max(16, r.height * 0.09);
            if (Math.abs(sx - cx) > rx || Math.abs(sy - cy) > ry) {
                return false;
            }
            var secs:int = readParasiteSeconds();
            if (secs > 0) {
                return sendPing("OB", "Parasite", "Spawning in " + secs + "s", "CD");
            }
            return sendPing("OB", "Parasite", "Alive", "OK");
        }

        private function readParasiteSeconds():int {
            try {
                var raw:* = ExternalInterface.call("Global.GetAbilityDescription", "modifier_DG_ParasiteTimer");
                if (raw == null) return 0;
                var s:String = String(raw);
                var idx:int = s.indexOf("dgpara ");
                if (idx < 0) return 0;
                s = s.substring(idx + 7);
                if (s.charAt(0) == "<") {
                    var gt:int = s.indexOf(">");
                    if (gt >= 0) s = s.substring(gt + 1);
                }
                var v:int = parseInt(s, 10);
                return (!isNaN(v) && v > 0) ? v : 0;
            } catch (e:Error) {
            }
            return 0;
        }

        // =========================================================================
        // 8. ItemShopUI (hud2 — sharing stage with HUD)
        // =========================================================================
        private function handleItemShopClick(target:DisplayObject, sx:Number, sy:Number):Boolean {
            // 1. Walk up from click target looking for ItemShopRenderer (mAssetId) or CooldownIconButton (mRollOverId)
            var cur:DisplayObject = target;
            var depth:int = 0;
            while (cur != null && cur != itemShop && depth < 20) {
                if (cur.hasOwnProperty("mAssetId")) {
                    var aId:String = strProp(cur, "mAssetId");
                    if (aId != "") {
                        var itName:String = getItemName(aId);
                        var cost:int = parseDigits(textOf(getProp(cur, "mcCost")));
                        if (cost <= 0) cost = getItemPrice(aId);
                        return sendShopVimPing(itName, cost);
                    }
                }
                if (cur.hasOwnProperty("mRollOverId")) {
                    var rId:String = strProp(cur, "mRollOverId");
                    if (rId != "") {
                        var rn:String = cur.name != null ? String(cur.name) : "";
                        if (rn.indexOf("mcInv") == 0 || rn.indexOf("mcCons") == 0) {
                            return sendPing("IT", getItemName(rId), "", "NONE");
                        }
                        var pName:String = getItemName(rId);
                        var pCost:int = getItemPrice(rId);
                        return sendShopVimPing(pName, pCost);
                    }
                }
                cur = cur.parent;
                depth++;
            }

            // 2. Fallback bounding-box hit test on Recommended Items (mcRecItems.mcItem0..19)
            var rec:DisplayObjectContainer = getProp(itemShop, "mcRecItems") as DisplayObjectContainer;
            if (isOnScreen(rec) && hitRect(rec, sx, sy)) {
                for (var ri:int = 0; ri < 20; ri++) {
                    var rBtn:Object = getProp(rec, "mcItem" + ri);
                    if (rBtn is DisplayObject && DisplayObject(rBtn).visible && hitRect(DisplayObject(rBtn), sx, sy)) {
                        var recId:String = strProp(rBtn, "mRollOverId");
                        if (recId != "") {
                            return sendShopVimPing(getItemName(recId), getItemPrice(recId));
                        }
                    }
                }
            }

            // 3. Fallback bounding-box hit test on active tab's TileList item renderers
            var lists:Array = [
                getProp(itemShop, "mcTier1List"),
                getProp(itemShop, "mcTier2List"),
                getProp(itemShop, "mcTier3List"),
                getProp(itemShop, "mcConsumablesList"),
                getProp(itemShop, "mcResultsList")
            ];
            var itemsTab:Object = getProp(itemShop, "mcItemsTab");
            if (itemsTab != null) {
                lists.push(getProp(itemsTab, "mcTier1List"), getProp(itemsTab, "mcTier2List"), getProp(itemsTab, "mcTier3List"));
            }
            var consTab:Object = getProp(itemShop, "mcConsumablesTab");
            if (consTab != null) {
                lists.push(getProp(consTab, "mcConsumablesList"));
            }
            var srchTab:Object = getProp(itemShop, "mcSearchTab");
            if (srchTab != null) {
                lists.push(getProp(srchTab, "mcResultsList"));
            }
            for (var li:int = 0; li < lists.length; li++) {
                var lst:DisplayObjectContainer = lists[li] as DisplayObjectContainer;
                if (isOnScreen(lst) && hitRect(lst, sx, sy)) {
                    var hitRen:Object = findHitRenderer(lst, sx, sy, 4);
                    if (hitRen != null) {
                        var hId:String = strProp(hitRen, "mAssetId");
                        if (hId != "") {
                            var hCost:int = parseDigits(textOf(getProp(hitRen, "mcCost")));
                            if (hCost <= 0) hCost = getItemPrice(hId);
                            return sendShopVimPing(getItemName(hId), hCost);
                        }
                    }
                }
            }

            // 4. Own inventory / consumable slots inside shop
            var si:int;
            for (si = 0; si < 6; si++) {
                var inv:Object = getProp(itemShop, "mcInv" + si);
                if (inv is DisplayObject && hitRect(DisplayObject(inv), sx, sy)) {
                    var invId:String = strProp(inv, "mRollOverId");
                    if (invId != "") return sendPing("IT", getItemName(invId), "", "NONE");
                }
            }
            for (si = 0; si < 2; si++) {
                var cs:Object = getProp(itemShop, "mcCons" + si);
                if (cs is DisplayObject && hitRect(DisplayObject(cs), sx, sy)) {
                    var csId:String = strProp(cs, "mRollOverId");
                    if (csId != "") return sendPing("IT", getItemName(csId), "", "NONE");
                }
            }

            // 5. Current Vim inside shop (classic mcAvailGold OR ShopGuides' new gold Vim plate at 808,582 150x24)
            var avail:DisplayObject = getProp(itemShop, "mcAvailGold") as DisplayObject;
            var hitShopVim:Boolean = (avail != null && hitRectPad(avail, sx, sy, 6));
            if (!hitShopVim && itemShop != null && itemShop.stage != null) {
                var vimContainer:DisplayObject = (avail != null && avail.parent != null) ? avail.parent : itemShop;
                var lp:Point = vimContainer.globalToLocal(new Point(sx, sy));
                if (lp.x >= 802 && lp.x <= 964 && lp.y >= 576 && lp.y <= 612) {
                    hitShopVim = true;
                }
            }
            if (hitShopVim) {
                var sv:int = parseDigits(textOf(avail));
                if (sv >= 0) {
                    return sendPing("VM", fmtNum(sv), "", "");
                }
            }

            // 6. Purchase target preview strip
            var pt:DisplayObject = getProp(itemShop, "mcPurchaseTarget") as DisplayObject;
            if (pt != null && pt.visible && hitRect(pt, sx, sy)) {
                var ptId:String = strProp(pt, "mRollOverId");
                if (ptId != "") {
                    var cTxt:int = parseDigits(textOf(getProp(itemShop, "mcCostTxt")));
                    if (cTxt <= 0) cTxt = getItemPrice(ptId);
                    return sendShopVimPing(getItemName(ptId), cTxt);
                }
            }

            // 7. Fallback bounding-box walk across ShopGuides / ShopBrowse custom item cards, chips & bottom bar
            var customHit:Object = findHitRenderer(itemShop, sx, sy, 8);
            if (customHit != null) {
                var caId:String = strProp(customHit, "mAssetId");
                if (caId != "") {
                    var cCost:int = parseDigits(textOf(getProp(customHit, "mcCost")));
                    if (cCost <= 0) cCost = getItemPrice(caId);
                    return sendShopVimPing(getItemName(caId), cCost);
                }
                var crId:String = strProp(customHit, "mRollOverId");
                if (crId != "") {
                    var crn:String = customHit.name != null ? String(customHit.name) : "";
                    if (crn.indexOf("mcInv") == 0 || crn.indexOf("mcCons") == 0) {
                        return sendPing("IT", getItemName(crId), "", "NONE");
                    }
                    return sendShopVimPing(getItemName(crId), getItemPrice(crId));
                }
            }

            // 8. Right-side Current Selection panel (mcSelIcon + mcSelToolTip below "Current selection")
            var selIcon:DisplayObject = getProp(itemShop, "mcSelIcon") as DisplayObject;
            var selTip:DisplayObject = getProp(itemShop, "mcSelToolTip") as DisplayObject;
            var selShown:Boolean = (selIcon != null && selIcon.visible && selIcon.x < 3000) ||
                (selTip != null && selTip.visible && selTip.x < 3000);
            if (selShown) {
                var hitSel:Boolean = (selIcon != null && selIcon.visible && selIcon.x < 3000 && hitRectPad(selIcon, sx, sy, 4)) ||
                    (selTip != null && selTip.visible && selTip.x < 3000 && hitRectPad(selTip, sx, sy, 4));
                if (!hitSel && itemShop != null && itemShop.stage != null) {
                    var slp:Point = itemShop.globalToLocal(new Point(sx, sy));
                    if (slp.x >= 756 && slp.x <= 1010 && slp.y >= 146 && slp.y <= 574) {
                        hitSel = true;
                    }
                }
                if (hitSel) {
                    var shopBus:Object = itemShop.getChildByName("__dgShopBus");
                    var selAid:String = (shopBus != null && shopBus.hasOwnProperty("selAsset") && shopBus["selAsset"] != null) ? String(shopBus["selAsset"]) : "";
                    if (selAid == "" && pt != null) {
                        selAid = strProp(pt, "mRollOverId");
                    }
                    if (selAid == "" && selIcon != null) {
                        selAid = itemAssetFromIcon(selIcon);
                    }
                    if (selAid != "") {
                        if (shopBus != null && shopBus.hasOwnProperty("inSell") && shopBus["inSell"] === true) {
                            return sendPing("IT", getItemName(selAid), "", "NONE");
                        }
                        return sendShopVimPing(getItemName(selAid), getItemPrice(selAid));
                    }
                }
            }
            return false;
        }

        private function findHitRenderer(root:DisplayObjectContainer, sx:Number, sy:Number, maxDepth:int):Object {
            if (root == null || maxDepth < 0) return null;
            var n:int = root.numChildren;
            for (var i:int = n - 1; i >= 0; i--) {
                var ch:DisplayObject = root.getChildAt(i);
                if (ch == null || !ch.visible || ch.x > 3000) continue;
                if (ch.hasOwnProperty("mAssetId") && hitRect(ch, sx, sy)) {
                    if (strProp(ch, "mAssetId") != "") return ch;
                }
                if (ch.hasOwnProperty("mRollOverId") && hitRect(ch, sx, sy)) {
                    if (strProp(ch, "mRollOverId") != "") return ch;
                }
                if (ch is DisplayObjectContainer && maxDepth > 0) {
                    var found:Object = findHitRenderer(DisplayObjectContainer(ch), sx, sy, maxDepth - 1);
                    if (found != null) return found;
                }
            }
            return null;
        }

        private function sendShopVimPing(itemName:String, cost:int):Boolean {
            if (itemName == "") return false;
            var curVim:int = readCurrentVim();
            var need:int = cost > curVim ? (cost - curVim) : 0;
            return sendPing("SH", itemName, String(need), "");
        }

        private function readCurrentVim():int {
            if (isOnScreen(itemShop)) {
                var g:int = parseDigits(textOf(getProp(itemShop, "mcAvailGold")));
                if (g >= 0) return g;
            }
            if (shaperPanel != null) {
                var c:int = parseDigits(textOf(getProp(shaperPanel, "mcCoins")));
                if (c >= 0) return c;
            }
            return 0;
        }

        // =========================================================================
        // Live Ally Spell Cooldown Sync (~DS) & Tab Scoreboard Visual Overlays
        // =========================================================================
        private function checkOwnCooldownSync(now:int, bus:Object):void {
            if (abilityPanel == null || abilityPanel.stage == null || hudRoot == null || hudRoot.stage == null) {
                return;
            }
            if (String(bus["matchTime"] || "") == "") {
                return;
            }
            var rState:int = isAbilityLearned(3) ? readButtonCooldown(getProp(abilityPanel, "mcAbility3")) : -1;
            var s0:int = readOwnSpellState(0);
            var s1:int = readOwnSpellState(1);
            var s2:int = readOwnSpellState(2);

            // Predict what teammates currently think our CDs are based on linear 1s/s countdown
            var elapsed:Number = (prevSyncAt > 0) ? (now - prevSyncAt) / 1000.0 : 999.0;
            var changed:Boolean = false;
            if (prevRState == -99) {
                changed = true;
            } else {
                if (cdDiverged(prevRState, rState, elapsed)) changed = true;
                if (cdDiverged(prevS0, s0, elapsed)) changed = true;
                if (cdDiverged(prevS1, s1, elapsed)) changed = true;
                if (cdDiverged(prevS2, s2, elapsed)) changed = true;
            }

            // Also respond once if a reconnecting teammate sent ~DQ
            var reqAt:int = int(bus["syncReqAt"]);
            var wantReply:Boolean = (reqAt > lastSyncReqHandled && (now - reqAt) < 5000);
            // Gentle heartbeat every 25s only while an ult or battle spell is actively cooling down
            var anyActive:Boolean = (rState > 0 || s0 > 0 || s1 > 0 || s2 > 0);
            var heartbeat:Boolean = (anyActive && (now - lastSyncSentAt) >= HEARTBEAT_MS);

            if ((changed || wantReply || heartbeat) && (now - lastSyncSentAt) >= SYNC_MIN_MS) {
                prevRState = rState;
                prevS0 = s0;
                prevS1 = s1;
                prevS2 = s2;
                prevSyncAt = now;
                lastSyncSentAt = now;
                if (wantReply) {
                    lastSyncReqHandled = reqAt;
                }
                var sh:String = sanitizeField(getLocalShaperName());
                var wire:String = PingChatFmt.PREFIX_SYNC + sh + "|" + rState + "|" + s0 + "|" + s1 + "|" + s2;
                try {
                    ExternalInterface.call("MaxisChat.EXSendMessageToTeam", wire);
                } catch (e:Error) {
                }
            }
        }

        // The Death Recap window stayed open over the lane after the respawn until its X was clicked. When the own
        // portrait's respawn seconds run out it closes, the way its X does it. Looked at again on the next polls,
        // three times at most; a recap opened later in life is left alone.
        private function closeRecapOnRespawn():void {
            if (shaperPanel == null || shaperPanel.stage == null) {
                return;
            }
            var dead:Boolean = readButtonCooldown(unwrapHudBtn(shaperPanel, "mcIcon")) > 0;
            if (dead != ownDead) {
                ownDead = dead;
                recapAsks = dead ? 0 : 3;
            }
            if (recapAsks <= 0) {
                return;
            }
            recapAsks--;
            var recap:DisplayObject = findByChildren(stageRef, "mcTotalDamage", "mcTitleChart0", 8);
            if (recap == null || !isOnScreen(recap)) {
                recapAsks = 0;
                return;
            }
            try {
                ExternalInterface.call("DeathRecap.OnCloseClicked");
            } catch (e:Error) {
            }
        }

        private function cacheOwnHpResCaps():void {
            if (abilityPanel == null || abilityPanel.stage == null) return;
            var hpRes:Object = getProp(abilityPanel, "xmcHpResource");
            if (hpRes == null) hpRes = unwrapHudBtn(abilityPanel, "mcHpResource");
            if (hpRes == null) return;
            var mHp:int = parseDigits(textOf(getProp(hpRes, "mcMaxHp")));
            if (mHp > 0) cachedMaxHp = mHp;
            var cover:DisplayObject = getProp(abilityPanel, "mcResourceCover") as DisplayObject;
            if (cover == null && hpRes is DisplayObject && DisplayObject(hpRes).parent != null) {
                cover = DisplayObject(hpRes).parent.getChildByName("mcResourceCover");
            }
            var hasR:Boolean = (cover == null || !cover.visible);
            var mRes:int = parseDigits(textOf(getProp(hpRes, "mcMaxRes")));
            if (hasR && mRes > 0) {
                cachedMaxRes = mRes;
                cachedHasRes = true;
            }
        }

        private function cdDiverged(prev:int, cur:int, elapsedSec:Number):Boolean {
            if ((prev < 0) != (cur < 0)) return true; // unlocked / learned transition
            if (prev == 0 && cur > 0) return true;    // just cast!
            if (prev > 0 && cur == 0) {
                // Finished early (CDR / reset) vs natural expiry
                var pred0:Number = prev - elapsedSec;
                return pred0 > 2.5;
            }
            if (prev > 0 && cur > 0) {
                var pred:Number = prev - elapsedSec;
                return Math.abs(cur - pred) > 2.5;    // CDR jump or refresh
            }
            return false;
        }

        private function readOwnSpellState(slot:int):int {
            var btn:Object = getProp(abilityPanel, "mcSpell" + slot);
            if (btn == null) return -1;
            var id:String = strProp(btn, "mRollOverId");
            if (id == "" || intProp(btn, "mRollOverType") == 8) return -1;
            return readButtonCooldown(btn);
        }

        /** Updates live countdown numbers & dark scrim directly on ally Spell icons in Tab Scoreboard (allies ONLY!). */
        private function updateScoreboardAllyOverlays(now:int, bus:Object):void {
            for (var i:int = 0; i < 5; i++) {
                var row:DisplayObjectContainer = getProp(scoreboard, "mcBlue" + i) as DisplayObjectContainer;
                if (row == null || !row.visible || row.y >= 625) {
                    continue;
                }
                var rowPlayer:String = trim(textOf(getProp(row, "mcName")));
                var rowShaper:String = resolveRowShaperName(row, rowPlayer);
                var isSelf:Boolean = isLocalRow(rowPlayer, rowShaper);

                for (var s:int = 0; s < 3; s++) {
                    var spBtn:DisplayObjectContainer = getProp(row, "mcSpell" + s) as DisplayObjectContainer;
                    if (spBtn == null) {
                        continue;
                    }
                    var spId:String = strProp(spBtn, "mRollOverId");
                    var rem:int = (spId != "") ? getAllySpellCooldown(isSelf, rowPlayer, rowShaper, s, now, bus) : 0;
                    applySpellCooldownOverlay(spBtn, rem);
                }
            }
        }

        private function applySpellCooldownOverlay(btn:DisplayObjectContainer, remSec:int):void {
            var ov:Sprite = btn.getChildByName("__dgCdOv") as Sprite;
            if (remSec <= 0) {
                if (ov != null && ov.visible) {
                    ov.visible = false;
                }
                return;
            }
            if (ov == null) {
                ov = new Sprite();
                ov.name = "__dgCdOv";
                ov.mouseEnabled = false;
                ov.mouseChildren = false;

                var w:Number = 28;
                var h:Number = 28;
                var iconClip:DisplayObject = getProp(btn, "mcIcon") as DisplayObject;
                if (iconClip != null && iconClip.width > 8 && iconClip.height > 8) {
                    w = iconClip.width;
                    h = iconClip.height;
                    ov.x = iconClip.x;
                    ov.y = iconClip.y;
                }

                var bg:Shape = new Shape();
                bg.graphics.beginFill(0x000000, 0.62);
                bg.graphics.drawRect(0, 0, w, h);
                bg.graphics.endFill();
                ov.addChild(bg);

                var tf:TextField = new TextField();
                tf.name = "tf";
                tf.embedFonts = true;
                tf.selectable = false;
                tf.mouseEnabled = false;
                tf.width = w + 6;
                tf.height = 18;
                tf.x = -3;
                tf.y = Math.floor((h - 16) * 0.5);
                var fmt:TextFormat = new TextFormat("$Body", 11, 0xFFFFFF, true);
                fmt.align = TextFormatAlign.CENTER;
                tf.defaultTextFormat = fmt;
                tf.filters = [new GlowFilter(0x000000, 1.0, 2, 2, 5)];
                try {
                    var ioex:Object = getDefinitionByName("scaleform.gfx.InteractiveObjectEx");
                    ioex["setHitTestDisable"](tf, true);
                } catch (e:Error) {
                }
                ov.addChild(tf);
                btn.addChild(ov);
            }
            var txt:TextField = ov.getChildByName("tf") as TextField;
            var want:String = String(remSec);
            if (txt != null && txt.text != want) {
                txt.text = want;
            }
            ov.visible = true;
        }

        private function getAllySpellCooldown(isSelf:Boolean, playerName:String, shaperName:String, slot:int, now:int, bus:Object):int {
            if (isSelf) {
                return readOwnSpellState(slot);
            }
            var rec:Object = lookupAllyRecord(playerName, shaperName, bus);
            if (rec == null) {
                return -2;
            }
            var raw:int = (slot == 0) ? rec.s0 : ((slot == 1) ? rec.s1 : rec.s2);
            if (raw <= 0) return raw;
            var rem:int = Math.ceil(raw - (now - rec.atMs) / 1000.0);
            return rem > 0 ? rem : 0;
        }

        private function getAllyUltState(shaperName:String, now:int, bus:Object):int {
            var rec:Object = lookupAllyRecord("", shaperName, bus);
            if (rec == null) {
                return -2;
            }
            var raw:int = rec.r;
            if (raw <= 0) return raw;
            var rem:int = Math.ceil(raw - (now - rec.atMs) / 1000.0);
            return rem > 0 ? rem : 0;
        }

        private function lookupAllyRecord(playerName:String, shaperName:String, bus:Object):Object {
            if (bus == null || bus["allyCD"] == null) return null;
            var map:Object = bus["allyCD"];
            if (playerName != "") {
                var byP:Object = map["p:" + playerName.toLowerCase()];
                if (byP != null) return byP;
            }
            if (shaperName != "") {
                var byS:Object = map["s:" + shaperName.toLowerCase()];
                if (byS != null) return byS;
            }
            return null;
        }

        // =========================================================================
        // Ping Transport & Anti-Spam Throttle
        // =========================================================================
        private function sendPing(kind:String, a1:String, a2:String, a3:String):Boolean {
            var now:int = getTimer();
            var bus:Object = PingChatFmt.getBus(stageRef);

            if (now < spamLockUntil) {
                maybeShowSpamNotice(now, bus);
                return true;
            }
            // Prune pings older than SPAM_WINDOW_MS
            var fresh:Array = [];
            for (var i:int = 0; i < pingTimes.length; i++) {
                if (now - int(pingTimes[i]) < SPAM_WINDOW_MS) {
                    fresh.push(pingTimes[i]);
                }
            }
            pingTimes = fresh;
            if (pingTimes.length >= SPAM_BURST) {
                spamLockUntil = now + SPAM_LOCK_MS;
                maybeShowSpamNotice(now, bus);
                return true;
            }
            pingTimes.push(now);

            var ts:String = readMatchTime();
            var wire:String = PingChatFmt.PREFIX_PING +
                sanitizeField(kind) + "|" +
                sanitizeField(ts) + "|" +
                sanitizeField(a1) + "|" +
                sanitizeField(a2) + "|" +
                sanitizeField(a3);
            try {
                ExternalInterface.call("MaxisChat.EXSendMessageToTeam", wire);
            } catch (e:Error) {
            }
            return true;
        }

        private function maybeShowSpamNotice(now:int, bus:Object):void {
            if (now - lastSpamNotice < 1500) return;
            lastSpamNotice = now;
            var win:Object = bus != null ? bus["chatWin"] : null;
            if (win == null) {
                win = findActiveGameChat();
            }
            PingChatFmt.showLocalNotice(win, "You must wait before issuing more pings.");
        }

        // =========================================================================
        // Helper Readers & Lookups
        // =========================================================================
        private function findStage():Stage {
            try {
                var gi:Object = getDefinitionByName("com.gravity.framework.core.inject.GInjector");
                var isc:Class = getDefinitionByName("com.gravity.framework.core.IStageController") as Class;
                if (gi == null || isc == null) return null;
                var sc:Object = gi["getInstance"](isc);
                if (sc != null && sc.stage is Stage) {
                    return Stage(sc.stage);
                }
            } catch (e:Error) {
            }
            return null;
        }

        private function findNamedChild(root:DisplayObjectContainer, targetName:String, maxDepth:int):DisplayObjectContainer {
            var q:Array = [root];
            var dq:Array = [0];
            var qi:int = 0;
            var visited:int = 0;
            while (qi < q.length && visited < 4000) {
                var cur:DisplayObjectContainer = q[qi] as DisplayObjectContainer;
                var d:int = dq[qi];
                qi++;
                if (cur == null) continue;
                var n:int = cur.numChildren;
                for (var i:int = 0; i < n; i++) {
                    var ch:DisplayObject = cur.getChildAt(i);
                    if (ch == null) continue;
                    visited++;
                    if (ch is DisplayObjectContainer) {
                        if (ch.name == targetName) {
                            return DisplayObjectContainer(ch);
                        }
                        if (d + 1 < maxDepth) {
                            q.push(ch);
                            dq.push(d + 1);
                        }
                    }
                }
            }
            return null;
        }

        // The layers that are missing, all in one look through the stage: each the first of its name, nearest first.
        private function findLayers():void {
            var names:Array = [];
            if (hudRoot == null || hudRoot.stage == null) { hudRoot = null; names.push("hud"); }
            if (hud2Root == null || hud2Root.stage == null) { hud2Root = null; names.push("hud2"); }
            if (hud3Root == null || hud3Root.stage == null) { hud3Root = null; names.push("hud3"); }
            if (hud4Root == null || hud4Root.stage == null) { hud4Root = null; names.push("hud4"); }
            if (gameplayRoot == null || gameplayRoot.stage == null) { gameplayRoot = null; names.push("gameplay"); }
            if (names.length == 0) return;
            var found:Object = findNamedChildren(stageRef, names, 5);
            if (found["hud"] != null) hudRoot = found["hud"];
            if (found["hud2"] != null) hud2Root = found["hud2"];
            if (found["hud3"] != null) hud3Root = found["hud3"];
            if (found["hud4"] != null) hud4Root = found["hud4"];
            if (found["gameplay"] != null) gameplayRoot = found["gameplay"];
        }

        private function findNamedChildren(root:DisplayObjectContainer, names:Array, maxDepth:int):Object {
            var found:Object = {};
            var left:int = names.length;
            var q:Array = [root];
            var dq:Array = [0];
            var qi:int = 0;
            var visited:int = 0;
            while (qi < q.length && visited < 4000) {
                var cur:DisplayObjectContainer = q[qi] as DisplayObjectContainer;
                var d:int = dq[qi];
                qi++;
                if (cur == null) continue;
                var n:int = cur.numChildren;
                for (var i:int = 0; i < n; i++) {
                    var ch:DisplayObject = cur.getChildAt(i);
                    if (ch == null) continue;
                    visited++;
                    if (ch is DisplayObjectContainer) {
                        if (names.indexOf(ch.name) >= 0 && found[ch.name] == null) {
                            found[ch.name] = ch;
                            if (--left == 0) return found;
                        }
                        if (d + 1 < maxDepth) {
                            q.push(ch);
                            dq.push(d + 1);
                        }
                    }
                }
            }
            return found;
        }

        private function discoverAllLayers():void {
            findLayers();

            if (hudRoot != null) discoverPanels(hudRoot);
            if (hud2Root != null) discoverPanels(hud2Root);
            if (hud3Root != null) discoverPanels(hud3Root);
            if (hud4Root != null) discoverPanels(hud4Root);
            if (gameplayRoot != null) discoverPanels(gameplayRoot);

            // In the menus there is nothing to find: without a match and without any HUD panel the searches of the whole
            // stage below are left out (they ran twice a second on every menu screen). While a match loads, the first
            // panel in its layer brings them back.
            if (noMatch && abilityPanel == null && minimapPanel == null && scorePanel == null && shaperPanel == null &&
                    teamPanel == null && enemyTeamPanel == null && targetPanel == null) {
                if (chatWinRef != null && (chatWinRef.stage == null || !isRealGameChatWindow(chatWinRef))) {
                    unwrapHudEntry("chatWinRef");
                    chatWinRef = null;
                }
                if (chatWinRef == null) chatWinRef = findGameChatOnStage(null);
                return;
            }

            if (scoreboard == null || scoreboard.stage == null) ensureScoreboardFound();
            if (itemShop == null || itemShop.stage == null) ensureItemShopFound();
            if (chatWinRef != null && (chatWinRef.stage == null || !isRealGameChatWindow(chatWinRef))) {
                unwrapHudEntry("chatWinRef");
                chatWinRef = null;
            }
            if (chatWinRef == null) chatWinRef = findGameChatOnStage(stageRef);

            if (scoreboard != null && scoreboard.stage != null && !scoreboardHitEnabled) {
                enableScoreboardRowHits();
            }
            if (abilityPanel != null && abilityPanel.stage != null) {
                enableHpResourceHit();
            }
            if (shaperPanel != null && shaperPanel.stage != null) {
                enableShaperPanelHits();
            }
            if (targetPanel != null && targetPanel.stage != null) {
                enableTargetPanelHits();
            }
            if (buffsPanel != null && buffsPanel.stage != null) {
                enableBuffsPanelHits(buffsPanel);
            }
            if (targetBuffsPanel != null && targetBuffsPanel.stage != null) {
                enableBuffsPanelHits(targetBuffsPanel);
            }
            if (minimapPanel != null && minimapPanel.stage != null) {
                enableMinimapRecallHit();
            }
        }

        private static function onStage(o:DisplayObject):Boolean {
            return o != null && o.stage != null;
        }

        // discoverAllLayers() in pieces: this sets up what is to be looked through, walkMore() does a piece each frame
        private function walkStart():void {
            walkOn = true;
            walkStepAt = getTimer();
            walkHit = 0;
            walkRoots = [];
            walkQ = [];
            walkAt = 0;
            // as the whole search leaves them: nothing, when it is off the stage
            if (!onStage(scoreboard)) scoreboard = null;
            if (!onStage(itemShop)) itemShop = null;
            if (!onStage(hudRoot)) hudRoot = null;
            if (!onStage(hud2Root)) hud2Root = null;
            if (!onStage(hud3Root)) hud3Root = null;
            if (!onStage(hud4Root)) hud4Root = null;
            if (!onStage(gameplayRoot)) gameplayRoot = null;
            // a layer that is missing: one of them each time
            missTurn = (missTurn + 1) % 5;
            if (!onStage([hudRoot, hud2Root, hud3Root, hud4Root, gameplayRoot][missTurn])) {
                walkRoots.push([stageRef, 5, 2 + missTurn]);
            }
            if (!onStage(abilityPanel) || !onStage(shaperPanel) || !onStage(targetPanel) || !onStage(scoreboard) ||
                    !onStage(teamPanel) || !onStage(enemyTeamPanel) || !onStage(channelBarPanel) || !onStage(hudMessagesPanel) ||
                    !onStage(buffsPanel) || !onStage(targetBuffsPanel) || !onStage(itemShop)) {
                for each (var r:DisplayObjectContainer in [hudRoot, hud2Root, hud3Root, hud4Root, gameplayRoot]) {
                    if (onStage(r)) {
                        walkRoots.push([r, 7, 0]);
                    }
                }
                if (!onStage(scoreboard) || !onStage(itemShop)) {
                    walkRoots.push([stageRef, 8, 1]);
                }
            }
        }

        private function takeLayer(i:int, o:DisplayObjectContainer):void {
            switch (i) {
                case 0: hudRoot = o; break;
                case 1: hud2Root = o; break;
                case 2: hud3Root = o; break;
                case 3: hud4Root = o; break;
                case 4: gameplayRoot = o; break;
            }
        }

        private function walkMore():void {
            var from:int = getTimer();
            // a millisecond for each 33 since the last piece: a movie that runs seldom takes larger pieces, so a panel
            // is found as soon as in one that runs often
            var share:int = Math.max(1, Math.min(4, Math.round((from - walkStepAt) / 33)));
            walkStepAt = from;
            for (var k:int = 0; k < STEP_NODES * share; k++) {
                if (walkAt >= walkQ.length) {
                    walkQ = [];
                    walkAt = 0;
                    if (walkRoots.length == 0) {
                        break;
                    }
                    walkQ.push(walkRoots.shift());
                }
                if (k % 25 == 24 && getTimer() - from >= share) {
                    return; // the rest next frame
                }
                var at:Array = walkQ[walkAt++];
                var cur:DisplayObjectContainer = at[0] as DisplayObjectContainer;
                if (!onStage(cur) || (at[2] < 2 && isLeftover(cur))) {
                    continue;
                }
                if (at[2] >= 2) {
                    if (cur.name == LAYERS[at[2] - 2]) {
                        takeLayer(at[2] - 2, cur);
                        walkQ = [];
                        walkAt = 0;
                        continue;
                    }
                } else if (at[2] == 0) {
                    takePanel(cur);
                } else if (!onStage(scoreboard) && cur.getChildByName("mcBlue0") != null && cur.getChildByName("mcRed0") != null) {
                    scoreboard = cur;
                    scoreboardHitEnabled = false;
                } else if (!onStage(itemShop) && cur.getChildByName("mcAvailGold") != null && cur.getChildByName("mcItemsTab") != null) {
                    itemShop = cur;
                }
                if (at[1] > 0) {
                    for (var i:int = 0; i < cur.numChildren; i++) {
                        var ch:DisplayObjectContainer = cur.getChildAt(i) as DisplayObjectContainer;
                        if (ch != null) {
                            walkQ.push([ch, at[1] - 1, at[2]]);
                        }
                    }
                }
            }
            if (walkAt < walkQ.length || walkRoots.length > 0) {
                return;
            }
            // then the click areas, one panel a frame (the buffs have their own turn in tick)
            switch (walkHit++) {
                case 0:
                    if (chatWinRef != null && (chatWinRef.stage == null || !isRealGameChatWindow(chatWinRef))) {
                        unwrapHudEntry("chatWinRef");
                        chatWinRef = null;
                    }
                    if (chatWinRef == null) chatWinRef = findGameChatOnStage(stageRef);
                    break;
                case 1:
                    if (onStage(scoreboard) && !scoreboardHitEnabled) enableScoreboardRowHits();
                    break;
                case 2:
                    if (onStage(abilityPanel)) enableHpResourceHit();
                    break;
                case 3:
                    if (onStage(shaperPanel)) enableShaperPanelHits();
                    break;
                case 4:
                    if (onStage(targetPanel)) enableTargetPanelHits();
                    break;
                case 5:
                    if (onStage(minimapPanel)) enableMinimapRecallHit();
                    break;
            }
            if (walkHit >= STEP_HITS) {
                walkOn = false;
                lastWalk = getTimer();
            }
        }

        private function ensureScoreboardFound():void {
            if (stageRef == null) return;
            if (hud3Root == null || hud3Root.stage == null) {
                hud3Root = findNamedChild(stageRef, "hud3", 5);
            }
            if (hud3Root != null) {
                discoverPanels(hud3Root);
            }
            if (scoreboard == null || scoreboard.stage == null) {
                scoreboard = findByChildren(stageRef, "mcBlue0", "mcRed0", 8);
            }
            if (scoreboard != null && scoreboard.stage != null && !scoreboardHitEnabled) {
                enableScoreboardRowHits();
            }
            if (abilityPanel != null && abilityPanel.stage != null) {
                enableHpResourceHit();
            }
            if (shaperPanel != null && shaperPanel.stage != null) {
                enableShaperPanelHits();
            }
            if (targetPanel != null && targetPanel.stage != null) {
                enableTargetPanelHits();
            }
            if (buffsPanel != null && buffsPanel.stage != null) {
                enableBuffsPanelHits(buffsPanel);
            }
            if (targetBuffsPanel != null && targetBuffsPanel.stage != null) {
                enableBuffsPanelHits(targetBuffsPanel);
            }
            if (minimapPanel != null && minimapPanel.stage != null) {
                enableMinimapRecallHit();
            }
        }

        private function ensureItemShopFound():void {
            if (stageRef == null) return;
            if (hud2Root == null || hud2Root.stage == null) {
                hud2Root = findNamedChild(stageRef, "hud2", 5);
            }
            if (hud2Root != null) {
                discoverPanels(hud2Root);
            }
            if (itemShop == null || itemShop.stage == null) {
                itemShop = findByChildren(stageRef, "mcAvailGold", "mcItemsTab", 8);
            }
        }

        private function ensureTargetPanelFound():void {
            if (stageRef == null) return;
            if (hudRoot != null) {
                discoverPanels(hudRoot);
            }
            if (targetPanel == null || targetPanel.stage == null) {
                targetPanel = findByChildren(stageRef, "mcHealthRes", "mcIcon", 8);
            }
            if (targetPanel != null && targetPanel.stage != null) {
                enableTargetPanelHits();
            }
        }

        private function ensureBuffsPanelsFound():void {
            if (stageRef == null) return;
            if (gameplayRoot == null || gameplayRoot.stage == null) {
                gameplayRoot = findNamedChild(stageRef, "gameplay", 5);
            }
            if (gameplayRoot != null) {
                discoverPanels(gameplayRoot);
            }
            if (hudRoot != null) {
                discoverPanels(hudRoot);
            }
            // Full stage BFS collecting BOTH own Buffs (in gameplay) and TargetBuffs (in hud)
            if (buffsPanel == null || buffsPanel.stage == null || targetBuffsPanel == null || targetBuffsPanel.stage == null) {
                var q:Array = [stageRef];
                var dq:Array = [0];
                var qi:int = 0;
                var visited:int = 0;
                while (qi < q.length && visited < 5000) {
                    var cur:DisplayObjectContainer = q[qi] as DisplayObjectContainer;
                    var d:int = dq[qi];
                    qi++;
                    if (cur == null || isLeftover(cur)) continue;
                    if (cur.getChildByName("mcB0") != null && cur.getChildByName("mcB1") != null) {
                        var cs:String = String(cur);
                        var isTB:Boolean = (cs.indexOf("TargetBuffs") >= 0);
                        if (!isTB && cs.indexOf("Buffs") < 0 && stageRef.stageHeight > 200) {
                            var bb:Rectangle = cur.getBounds(stageRef);
                            isTB = (bb != null && bb.height > 0 && (bb.y + bb.height * 0.5) < stageRef.stageHeight * 0.5);
                        }
                        if (isTB) {
                            if (targetBuffsPanel == null || targetBuffsPanel.stage == null) targetBuffsPanel = cur;
                        } else {
                            if (buffsPanel == null || buffsPanel.stage == null) buffsPanel = cur;
                        }
                        if (buffsPanel != null && buffsPanel.stage != null && targetBuffsPanel != null && targetBuffsPanel.stage != null) {
                            break;
                        }
                    }
                    if (d < 10) {
                        var n:int = cur.numChildren;
                        for (var k:int = 0; k < n; k++) {
                            var ch:DisplayObject = cur.getChildAt(k);
                            if (ch is DisplayObjectContainer) {
                                visited++;
                                q.push(ch);
                                dq.push(d + 1);
                            }
                        }
                    }
                }
            }
            if (buffsPanel != null && buffsPanel.stage != null) {
                enableBuffsPanelHits(buffsPanel);
            }
            if (targetBuffsPanel != null && targetBuffsPanel.stage != null) {
                enableBuffsPanelHits(targetBuffsPanel);
            }
            if (minimapPanel != null && minimapPanel.stage != null) {
                enableMinimapRecallHit();
            }
        }

        private function onBuffBtnMouseDown(e:MouseEvent):void {
            if (e == null) return;
            if (e.ctrlKey || e.altKey) {
                onStageMouseDown(e);
            } else if (modKeysHeld) {
                modKeysHeld = false;
                syncBuffHitProxy(false);
            }
        }

        private function enableBuffsPanelHits(panel:DisplayObjectContainer):void {
            if (panel == null) return;
            try {
                // Keep panel background non-blocking so empty buff slots pass clicks to the 3D world,
                // while making visible buff buttons genuinely clickable so Scaleform HitTest catches Alt/Ctrl+Click.
                panel.mouseEnabled = false;
                panel.mouseChildren = true;
                var ioex:Object = getDefinitionByName("scaleform.gfx.InteractiveObjectEx");
                if (ioex != null) {
                    ioex["setHitTestDisable"](panel, false);
                }
                // Ensure ancestors up to stage allow child mouse hits without blocking empty world clicks
                var anc:DisplayObjectContainer = panel.parent;
                while (anc != null && anc !== stageRef) {
                    anc.mouseChildren = true;
                    if (ioex != null) {
                        try {
                            ioex["setHitTestDisable"](anc, false);
                        } catch (ae:Error) {
                        }
                    }
                    anc = anc.parent;
                }
                var arr:Array = getProp(panel, "BuffButtons") as Array;
                var subKids:Array = ["mcIcon", "mc_backing", "mcObj", "mcTimeLeft", "mcStacks", "mcMask", "mcMask0", "mcMask1", "mcTimer0", "mcTimer1", "mcActive", "mcGood", "mcBad"];
                for (var i:int = 0; i < 12; i++) {
                    var btn:Object = (arr != null && i < arr.length && arr[i] != null) ? arr[i] : getProp(panel, "mcB" + i);
                    if (btn == null) continue;
                    var isVis:Boolean = (btn is DisplayObject && DisplayObject(btn).visible && DisplayObject(btn).alpha > 0.01);
                    if (isVis) {
                        enableHitObj(ioex, btn);
                        if (btn is Sprite) {
                            Sprite(btn).buttonMode = true;
                            try {
                                Sprite(btn).removeEventListener(MouseEvent.MOUSE_DOWN, onBuffBtnMouseDown, false);
                                Sprite(btn).addEventListener(MouseEvent.MOUSE_DOWN, onBuffBtnMouseDown, false, 999999, true);
                            } catch (be:Error) {
                            }
                        }
                        for (var j:int = 0; j < subKids.length; j++) {
                            enableHitObj(ioex, getProp(btn, subKids[j]));
                        }
                    } else {
                        if (btn.hasOwnProperty("mouseEnabled")) btn["mouseEnabled"] = false;
                        if (ioex != null) {
                            ioex["setHitTestDisable"](btn, true);
                        }
                    }
                }
            } catch (e:Error) {
            }
        }

        private function enableScoreboardRowHits():void {
            if (scoreboard == null) return;
            try {
                var ioex:Object = getDefinitionByName("scaleform.gfx.InteractiveObjectEx");
                if (ioex == null) return;
                var prefixes:Array = ["mcBlue", "mcRed"];
                for (var p:int = 0; p < 2; p++) {
                    for (var i:int = 0; i < 5; i++) {
                        var row:Object = getProp(scoreboard, prefixes[p] + i);
                        if (row == null) continue;
                        var nObj:Object = getProp(row, "mcName");
                        var lObj:Object = getProp(row, "mcLevel");
                        var rObj:Object = getProp(row, "mcRole");
                        if (nObj != null) ioex["setHitTestDisable"](nObj, false);
                        if (lObj != null) ioex["setHitTestDisable"](lObj, false);
                        if (rObj != null) ioex["setHitTestDisable"](rObj, false);
                    }
                }
                scoreboardHitEnabled = true;
            } catch (e:Error) {
            }
        }

        private function enableHpResourceHit():void {
            if (abilityPanel == null) return;
            try {
                var hpRes:Object = getProp(abilityPanel, "mcHpResource");
                if (hpRes == null) return;
                if (hpRes.hasOwnProperty("mouseEnabled")) hpRes["mouseEnabled"] = true;
                if (hpRes.hasOwnProperty("mouseChildren")) hpRes["mouseChildren"] = true;
                var ioex:Object = getDefinitionByName("scaleform.gfx.InteractiveObjectEx");
                if (ioex != null) {
                    ioex["setHitTestDisable"](hpRes, false);
                    var kids:Array = ["mcEmptyBar", "mcFullBar", "mcResEmpty", "mcResFull", "mcCurHp", "mcMaxHp", "mcHpDivider", "mcCurRes", "mcMaxRes", "mcResDivider"];
                    for (var i:int = 0; i < kids.length; i++) {
                        var k:Object = getProp(hpRes, kids[i]);
                        if (k != null) {
                            ioex["setHitTestDisable"](k, false);
                        }
                    }
                }
            } catch (e:Error) {
            }
        }

        private function enableHitObj(ioex:Object, obj:Object):void {
            if (obj == null) return;
            if (obj.hasOwnProperty("mouseEnabled")) obj["mouseEnabled"] = true;
            if (obj.hasOwnProperty("mouseChildren")) obj["mouseChildren"] = true;
            if (ioex != null) {
                ioex["setHitTestDisable"](obj, false);
            }
        }

        private function enableShaperPanelHits():void {
            if (shaperPanel == null) return;
            try {
                var ioex:Object = getDefinitionByName("scaleform.gfx.InteractiveObjectEx");
                var kids:Array = [
                    "mcIcon", "mcLevel", "mcRole", "mcPerk", "mcXp", "mcXpEmpty", "mcXpFull",
                    "mcStatTip0", "mcStatTip1", "mcStatTip2", "mcStatTip3", "mcStatTip4", "mcStatTip5"
                ];
                for (var i:int = 0; i < kids.length; i++) {
                    var kObj:Object = unwrapHudBtn(shaperPanel, kids[i]);
                    enableHitObj(ioex, kObj);
                    if (kObj is DisplayObject && DisplayObject(kObj).parent != null && DisplayObject(kObj).parent !== shaperPanel) {
                        var par:DisplayObjectContainer = DisplayObject(kObj).parent;
                        par.mouseChildren = true;
                        if (ioex != null) ioex["setHitTestDisable"](par, false);
                    }
                }
            } catch (e:Error) {
            }
        }

        private function enableMinimapRecallHit():void {
            if (minimapPanel == null) return;
            try {
                var ioex:Object = getDefinitionByName("scaleform.gfx.InteractiveObjectEx");
                minimapPanel.mouseChildren = true;
                if (ioex != null) ioex["setHitTestDisable"](minimapPanel, false);
                var btn:Object = unwrapHudBtn(minimapPanel, "mcReturnToBase");
                if (btn is DisplayObject) {
                    var d:DisplayObject = DisplayObject(btn);
                    if (d.parent != null && d.parent !== minimapPanel) {
                        d.parent.mouseChildren = true;
                        if (ioex != null) ioex["setHitTestDisable"](d.parent, false);
                    }
                    enableHitObj(ioex, btn);
                }
            } catch (e:Error) {
            }
        }

        private function enableTargetPanelHits():void {
            if (targetPanel == null) return;
            try {
                var ioex:Object = getDefinitionByName("scaleform.gfx.InteractiveObjectEx");
                var kids:Array = [
                    "mcMainBg", "mcIcon", "mcLevel", "mcRole", "mcPerk", "mcHealthRes",
                    "mcItem0", "mcItem1", "mcItem2", "mcItem3", "mcItem4", "mcItem5",
                    "mcCons0", "mcCons1", "mcSpell0", "mcSpell1", "mcSpell2",
                    "mcStat0", "mcStat1", "mcStat2", "mcStat3", "mcStat4", "mcStat5"
                ];
                for (var i:int = 0; i < kids.length; i++) {
                    enableHitObj(ioex, getProp(targetPanel, kids[i]));
                }
                var hpRes:Object = getProp(targetPanel, "mcHealthRes");
                if (hpRes != null) {
                    var hpKids:Array = ["mcEmptyBar", "mcFullBar", "mcResEmpty", "mcResFull", "mcCurHp", "mcMaxHp", "mcHpDivider", "mcCurRes", "mcMaxRes", "mcResDivider"];
                    for (var j:int = 0; j < hpKids.length; j++) {
                        enableHitObj(ioex, getProp(hpRes, hpKids[j]));
                    }
                }
            } catch (e:Error) {
            }
        }

        private function findByChildren(root:DisplayObjectContainer, c1:String, c2:String, maxDepth:int):DisplayObjectContainer {
            var q:Array = [root];
            var dq:Array = [0];
            var qi:int = 0;
            var visited:int = 0;
            while (qi < q.length && visited < 5000) {
                var cur:DisplayObjectContainer = q[qi] as DisplayObjectContainer;
                var d:int = dq[qi];
                qi++;
                if (cur == null || isLeftover(cur)) continue;
                if (cur.getChildByName(c1) != null && cur.getChildByName(c2) != null) {
                    return cur;
                }
                if (d < maxDepth) {
                    var n:int = cur.numChildren;
                    for (var i:int = 0; i < n; i++) {
                        var ch:DisplayObject = cur.getChildAt(i);
                        if (ch is DisplayObjectContainer) {
                            visited++;
                            q.push(ch);
                            dq.push(d + 1);
                        }
                    }
                }
            }
            return null;
        }

        // cur becomes the panel its children say it is, unless that one is already known
        private function takePanel(cur:DisplayObjectContainer):void {
            if ((abilityPanel == null || abilityPanel.stage == null) && cur.getChildByName("mcAbility0") != null && cur.getChildByName("mcHpResource") != null) {
                abilityPanel = cur;
            } else if ((shaperPanel == null || shaperPanel.stage == null) && cur.getChildByName("mcCoins") != null && cur.getChildByName("mcItem0") != null) {
                shaperPanel = cur;
            } else if ((targetPanel == null || targetPanel.stage == null) && cur.getChildByName("mcHealthRes") != null && cur.getChildByName("mcIcon") != null) {
                targetPanel = cur;
            } else if ((scoreboard == null || scoreboard.stage == null) && cur.getChildByName("mcBlue0") != null && cur.getChildByName("mcRed0") != null) {
                scoreboard = cur;
                scoreboardHitEnabled = false;
            } else if ((teamPanel == null || teamPanel.stage == null) && cur.getChildByName("mcTeamMate0") != null) {
                teamPanel = cur;
            } else if (cur.getChildByName("mcEnemy0") != null) {
                // In Spectator mode both left and right team panels can expose mcEnemy0; anchor by screen side.
                var eb:Rectangle = (stageRef != null) ? cur.getBounds(stageRef) : null;
                var onLeft:Boolean = (eb != null && eb.width > 1 && stageRef.stageWidth > 200 && (eb.x + eb.width * 0.5) < stageRef.stageWidth * 0.5);
                if (onLeft) {
                    if (teamPanel == null || teamPanel.stage == null) teamPanel = cur;
                } else {
                    if (enemyTeamPanel == null || enemyTeamPanel.stage == null) enemyTeamPanel = cur;
                }
            } else if ((scorePanel == null || scorePanel.stage == null) && cur.getChildByName("mcMineStatus0") != null && cur.getChildByName("mcRightSide") != null) {
                scorePanel = cur;
            } else if ((minimapPanel == null || minimapPanel.stage == null) && cur.getChildByName("mcMinimap") != null) {
                minimapPanel = cur;
            } else if ((channelBarPanel == null || channelBarPanel.stage == null) && cur.getChildByName("channelBarMC1") != null) {
                channelBarPanel = cur;
            } else if ((hudMessagesPanel == null || hudMessagesPanel.stage == null) && cur.getChildByName("mcMsgFrame") != null && cur.getChildByName("txtMsg") != null) {
                hudMessagesPanel = cur;
            } else if (cur.getChildByName("mcB0") != null && cur.getChildByName("mcB1") != null) {
                var clsName:String = String(cur);
                if (clsName.indexOf("TargetBuffs") >= 0) {
                    if (targetBuffsPanel == null || targetBuffsPanel.stage == null) targetBuffsPanel = cur;
                } else {
                    if (buffsPanel == null || buffsPanel.stage == null) buffsPanel = cur;
                }
            } else if ((itemShop == null || itemShop.stage == null) && cur.getChildByName("mcAvailGold") != null && cur.getChildByName("mcItemsTab") != null) {
                itemShop = cur;
            }
        }

        private function discoverPanels(root:DisplayObjectContainer):void {
            var q:Array = [root];
            var dq:Array = [0];
            var qi:int = 0;
            var visited:int = 0;
            while (qi < q.length && visited < 4000) {
                var cur:DisplayObjectContainer = q[qi] as DisplayObjectContainer;
                var d:int = dq[qi];
                qi++;
                if (cur == null || isLeftover(cur)) continue;
                takePanel(cur);

                if (d < 7) {
                    var n:int = cur.numChildren;
                    for (var i:int = 0; i < n; i++) {
                        var ch:DisplayObject = cur.getChildAt(i);
                        if (ch is DisplayObjectContainer) {
                            visited++;
                            q.push(ch);
                            dq.push(d + 1);
                        }
                    }
                }
            }
        }

        private function getChatManager():Object {
            try {
                var cmCls:Object = getDefinitionByName("maxis.chat.manager.ChatManager");
                if (cmCls != null) {
                    return cmCls["GetChatManager"]();
                }
            } catch (e:Error) {
            }
            return null;
        }

        private function isRealGameChatWindow(obj:Object):Boolean {
            if (obj == null) return false;
            try {
                if (obj is DisplayObject) {
                    var nm:String = DisplayObject(obj).name;
                    if (nm == "m_postGameChat" || nm == "m_customGameChat" || nm == "m_practiceGameChat" ||
                        nm == "m_shaperSelectChat" || nm == "m_pvpLobbyChat") {
                        return false;
                    }
                    if (nm == "m_inGameChat") {
                        return true;
                    }
                }
                var qn:String = getQualifiedClassName(obj);
                if (qn != null) {
                    if (qn.indexOf("PostGame") >= 0 || qn.indexOf("LobbyChat") >= 0 ||
                        qn.indexOf("ShaperSelect") >= 0 || qn.indexOf("CustomGame") >= 0 ||
                        qn.indexOf("Practice") >= 0 || qn.indexOf("PvP") >= 0) {
                        return false;
                    }
                    if (qn == "Chat_GameChatWindow" || qn == "maxis.chat.windows::GameChatWindow" ||
                        (qn.length >= 16 && qn.substr(qn.length - 16) == "::GameChatWindow")) {
                        return true;
                    }
                }
                if (obj.hasOwnProperty("showWithoutFocus")) {
                    return true;
                }
            } catch (e:Error) {
            }
            return false;
        }

        private function isInGameChatContext():Boolean {
            try {
                var cm:Object = getChatManager();
                if (cm != null && cm.hasOwnProperty("GetContext")) {
                    return int(cm["GetContext"]()) == 5;
                }
            } catch (e:Error) {
            }
            return true;
        }

        private function unwrapContainerWraps(container:DisplayObjectContainer):void {
            if (container == null) return;
            for (var i:int = container.numChildren - 1; i >= 0; i--) {
                var ch:DisplayObject = container.getChildAt(i);
                if (ch is Sprite && ch.name != null && ch.name.indexOf("__dgHudWrap_") == 0) {
                    var sp:Sprite = Sprite(ch);
                    var insertAt:int = i;
                    while (sp.numChildren > 0) {
                        var inner:DisplayObject = sp.getChildAt(0);
                        container.addChildAt(inner, insertAt);
                        insertAt++;
                    }
                    if (sp.parent == container) {
                        container.removeChild(sp);
                    }
                }
            }
        }

        private function unwrapOrphanedChatWraps():void {
            try {
                var cm:Object = getChatManager();
                if (cm != null) {
                    var clip:DisplayObjectContainer = null;
                    if (cm.hasOwnProperty("GetClip")) {
                        clip = cm["GetClip"]() as DisplayObjectContainer;
                    }
                    if (clip != null) {
                        unwrapContainerWraps(clip);
                    }
                }
                if (chatWinRef != null && chatWinRef.parent != null && chatWinRef.parent.parent != null &&
                    chatWinRef.parent.name != null && chatWinRef.parent.name.indexOf("__dgHudWrap_") == 0) {
                    unwrapContainerWraps(chatWinRef.parent.parent);
                }
            } catch (e:Error) {
            }
        }

        private function clampChatWindowToStage(win:DisplayObject, sw:Number, sh:Number, allowNativeReposition:Boolean, cm:Object):void {
            if (win == null || win.stage == null || !win.visible || win.parent == null || sw < 200 || sh < 200) {
                return;
            }
            try {
                if (Math.abs(win.scaleX - 1.0) > 0.005 || Math.abs(win.scaleY - 1.0) > 0.005) {
                    win.scaleX = 1.0;
                    win.scaleY = 1.0;
                }
                var b:Rectangle = win.getBounds(stageRef);
                if (b == null || b.width < 20 || b.height < 20) {
                    return;
                }
                var offScreen:Boolean = (b.left < -12 || b.right > sw + 12 || b.top < -12 || b.bottom > sh + 12);
                if (!offScreen) {
                    return;
                }
                if (allowNativeReposition && cm != null && cm.hasOwnProperty("UpdateGameChatPosition")) {
                    try {
                        cm["UpdateGameChatPosition"]();
                    } catch (eu:Error) {
                    }
                    b = win.getBounds(stageRef);
                    if (b == null || (b.left >= -12 && b.right <= sw + 12 && b.top >= -12 && b.bottom <= sh + 12)) {
                        return;
                    }
                }
                var dx:Number = 0;
                var dy:Number = 0;
                if (b.left < 0) {
                    dx = -b.left;
                } else if (b.right > sw) {
                    dx = sw - b.right;
                }
                if (b.top < 0) {
                    dy = -b.top;
                } else if (b.bottom > sh) {
                    dy = sh - b.bottom;
                }
                if (Math.abs(dx) > 0.5 || Math.abs(dy) > 0.5) {
                    var p0:Point = win.parent.globalToLocal(new Point(0, 0));
                    var p1:Point = win.parent.globalToLocal(new Point(dx, dy));
                    win.x += (p1.x - p0.x);
                    win.y += (p1.y - p0.y);
                }
            } catch (ec:Error) {
            }
        }

        private function keepChatOnScreen(sw:Number, sh:Number):void {
            unwrapOrphanedChatWraps();
            if (stageRef == null || sw < 200 || sh < 200) {
                return;
            }
            try {
                var cm:Object = getChatManager();
                if (cm != null) {
                    var clip:DisplayObjectContainer = cm.hasOwnProperty("GetClip") ? (cm["GetClip"]() as DisplayObjectContainer) : null;
                    var ig:DisplayObject = getProp(cm, "m_inGameChat") as DisplayObject;
                    if (ig == null && clip != null) ig = clip.getChildByName("m_inGameChat");
                    clampChatWindowToStage(ig, sw, sh, true, cm);

                    var pg:DisplayObject = getProp(cm, "m_postGameChat") as DisplayObject;
                    if (pg == null && clip != null) pg = clip.getChildByName("m_postGameChat");
                    clampChatWindowToStage(pg, sw, sh, false, cm);
                } else if (chatWinRef != null) {
                    clampChatWindowToStage(chatWinRef, sw, sh, false, null);
                }
            } catch (e:Error) {
            }
        }

        private function findGameChatOnStage(root:DisplayObjectContainer):DisplayObjectContainer {
            var cm:Object = getChatManager();
            if (cm != null) {
                var direct:DisplayObjectContainer = getProp(cm, "m_inGameChat") as DisplayObjectContainer;
                if (direct == null && cm.hasOwnProperty("GetClip")) {
                    var clip:DisplayObjectContainer = cm["GetClip"]() as DisplayObjectContainer;
                    if (clip != null) {
                        direct = clip.getChildByName("m_inGameChat") as DisplayObjectContainer;
                    }
                }
                if (direct != null && direct.stage != null) {
                    return direct;
                }
            }
            if (stageRef != null) {
                var bus:Object = PingChatFmt.getBus(stageRef);
                if (bus != null && bus["chatWin"] is DisplayObjectContainer) {
                    var bw:DisplayObjectContainer = DisplayObjectContainer(bus["chatWin"]);
                    if (bw.stage != null && isRealGameChatWindow(bw)) {
                        return bw;
                    }
                }
            }
            if (root == null) return null; // only the quick ways above
            var q:Array = [root];
            var dq:Array = [0];
            var qi:int = 0;
            var visited:int = 0;
            while (qi < q.length && visited < 2500) {
                var cur:DisplayObjectContainer = q[qi] as DisplayObjectContainer;
                var d:int = dq[qi];
                qi++;
                if (cur == null) continue;
                if (cur.hasOwnProperty("m_chatText") && cur.hasOwnProperty("m_textInput") && isRealGameChatWindow(cur)) {
                    return cur;
                }
                if (d < 6) {
                    var n:int = cur.numChildren;
                    for (var i:int = 0; i < n; i++) {
                        var ch:DisplayObject = cur.getChildAt(i);
                        if (ch is DisplayObjectContainer) {
                            visited++;
                            q.push(ch);
                            dq.push(d + 1);
                        }
                    }
                }
            }
            return null;
        }

        private function findActiveGameChat():Object {
            if (chatWinRef != null && chatWinRef.stage != null) {
                return chatWinRef;
            }
            if (stageRef != null) {
                var bus:Object = PingChatFmt.getBus(stageRef);
                if (bus != null && bus["chatWin"] != null) {
                    return bus["chatWin"];
                }
            }
            return null;
        }

        private function isChatInputFocused():Boolean {
            try {
                var win:Object = findActiveGameChat();
                if (win != null && win.m_textInput != null && win.m_textInput.focused) {
                    return true;
                }
            } catch (e:Error) {
            }
            return false;
        }

        private function getLocalPlayerName():String {
            try {
                var cmCls:Object = getDefinitionByName("maxis.chat.manager.ChatManager");
                if (cmCls != null) {
                    var cm:Object = cmCls["GetChatManager"]();
                    if (cm != null) {
                        var p:Object = cm.GetLocalPersona();
                        if (p != null && p.m_persona != null) {
                            return String(p.m_persona);
                        }
                    }
                }
            } catch (e:Error) {
            }
            return "";
        }

        private function getLocalShaperName():String {
            if (shaperPanel != null) {
                var n:String = trim(textOf(getProp(shaperPanel, "mcName")));
                if (n != "") return n;
                var fromIc:String = shaperNameFromButton(getProp(shaperPanel, "mcIcon"));
                if (fromIc != "") return fromIc;
            }
            return "Shaper";
        }

        private function isLocalRow(rowPlayer:String, rowShaper:String):Boolean {
            var meP:String = getLocalPlayerName();
            if (meP != "" && rowPlayer != "" && rowPlayer.toLowerCase() == meP.toLowerCase()) {
                return true;
            }
            var meS:String = getLocalShaperName();
            if (meP == "" && meS != "" && rowShaper != "" && rowShaper.toLowerCase() == meS.toLowerCase()) {
                return true;
            }
            return false;
        }

        private function isAbilityLearned(idx:int):Boolean {
            if (abilityPanel == null) return true;
            var lvlMc:Object = getProp(abilityPanel, "mcAbilityLvl" + idx);
            if (lvlMc == null) return true;
            var pip1:DisplayObject = getProp(lvlMc, "mcLevel1") as DisplayObject;
            if (pip1 != null) {
                if (!pip1.visible || pip1.alpha <= 0.05) return false;
                var ct:ColorTransform = pip1.transform.colorTransform;
                if (ct != null) {
                    var sum:Number = ct.redMultiplier + ct.greenMultiplier + ct.blueMultiplier +
                        (ct.redOffset + ct.greenOffset + ct.blueOffset) / 255;
                    if (sum < 1.5) return false;
                }
                return true;
            }
            return true;
        }

        private function isOutOfResource(btn:Object, abId:String):Boolean {
            if (btn == null || abId == "") return false;
            try {
                if (btn.hasOwnProperty("Enabled") && btn["Enabled"] === true) return false;
                var cover:DisplayObject = getProp(abilityPanel, "mcResourceCover") as DisplayObject;
                if (cover != null && cover.visible) return false;
                var hpRes:Object = getProp(abilityPanel, "mcHpResource");
                if (hpRes == null) return false;
                var maxRes:int = parseDigits(textOf(getProp(hpRes, "mcMaxRes")));
                if (maxRes <= 0) return false;
                var curRes:int = parseDigits(textOf(getProp(hpRes, "mcCurRes")));
                var costRaw:* = ExternalInterface.call("Global.GetAbilityManaCost", abId);
                var cost:int = parseDigits(costRaw != null ? String(costRaw) : "");
                return cost > 0 && curRes < cost;
            } catch (e:Error) {
            }
            return false;
        }

        private function readOwnItemCooldownBySlot(slot:int):int {
            if (shaperPanel == null) return 0;
            return readButtonCooldown(getProp(shaperPanel, "mcItem" + slot));
        }

        private function readScoreboardRowRespawn(row:DisplayObjectContainer, isEnemy:Boolean, isSelf:Boolean, shaperName:String, rowIdx:int):int {
            // 1. Scoreboard row's own mcPlayer.mcTimeLeft
            var r1:int = readButtonCooldown(getProp(row, "mcPlayer"));
            if (r1 > 0) return r1;
            // 2. Fallback to ShaperPanel / TeamPanel / EnemyTeamPanel portrait TimerText
            if (isSelf && shaperPanel != null) {
                return readButtonCooldown(getProp(shaperPanel, "mcIcon"));
            }
            var targetLow:String = shaperName.toLowerCase();
            var i:int;
            if (!isEnemy && teamPanel != null) {
                for (i = 0; i < 4; i++) {
                    var mate:Object = getProp(teamPanel, "mcTeamMate" + i);
                    if (mate == null) continue;
                    var mIcon:Object = getProp(mate, "mcIcon");
                    if (shaperNameFromButton(mIcon).toLowerCase() == targetLow) {
                        var mCd:int = readButtonCooldown(mIcon);
                        if (mCd > 0) return mCd;
                    }
                }
            }
            if (isEnemy && enemyTeamPanel != null) {
                for (i = 0; i < 5; i++) {
                    var en:Object = getProp(enemyTeamPanel, "mcEnemy" + i);
                    if (en == null) continue;
                    var eIcon:Object = getProp(en, "mcIcon");
                    if (shaperNameFromButton(eIcon).toLowerCase() == targetLow || i == rowIdx) {
                        var eCd:int = readButtonCooldown(eIcon);
                        if (eCd > 0) return eCd;
                    }
                }
            }
            return 0;
        }

        /** An empty slot the player can fill: the game shows its plus. */
        private function isSpellSlotOpen(i:int):Boolean {
            var all:DisplayObject = getProp(abilityPanel, "mcSpellUnlock") as DisplayObject;
            var plus:DisplayObject = getProp(abilityPanel, "mcSpellRank" + i) as DisplayObject;
            return all != null && all.visible && plus != null && plus.visible;
        }

        private function readButtonCooldown(btn:Object):int {
            if (btn == null) return 0;
            var tf:Object = getProp(btn, "mcTimeLeft");
            if (tf == null && btn.hasOwnProperty("TimerText")) {
                tf = btn["TimerText"];
            }
            if (tf is DisplayObject && !DisplayObject(tf).visible) {
                return 0;
            }
            return parseTimerToSeconds(textOf(tf));
        }

        private function readButtonStacks(btn:Object):int {
            if (btn == null) return -1;
            var tf:Object = getProp(btn, "mcStacks");
            if (tf == null && btn.hasOwnProperty("StackText")) {
                tf = btn["StackText"];
            }
            if (tf is DisplayObject && !DisplayObject(tf).visible) {
                return -1;
            }
            var s:String = trim(textOf(tf));
            if (s == "") return -1;
            var v:int = parseInt(s, 10);
            return isNaN(v) ? -1 : v;
        }

        private function parseTimerToSeconds(raw:String):int {
            var s:String = trim(raw);
            if (s == "") return 0;
            var ci:int = s.indexOf(":");
            if (ci > 0) {
                var m:int = parseInt(s.substring(0, ci), 10);
                var sec:int = parseInt(s.substring(ci + 1), 10);
                if (!isNaN(m) && !isNaN(sec)) return m * 60 + sec;
            }
            var f:Number = parseFloat(s);
            if (!isNaN(f) && f > 0) {
                return Math.ceil(f);
            }
            return 0;
        }

        private function computeXpPercent(xpFull:DisplayObject, xpEmpty:DisplayObject, xpTextObj:DisplayObject):int {
            var txt:String = trim(textOf(xpTextObj));
            var slash:int = txt.indexOf("/");
            if (slash > 0) {
                var cur:int = parseDigits(txt.substring(0, slash));
                var tot:int = parseDigits(txt.substring(slash + 1));
                if (tot > 0) {
                    return Math.max(0, Math.min(99, Math.round(cur * 100 / tot)));
                }
            }
            if (xpFull != null && xpEmpty != null && xpEmpty.width > 1) {
                var ratio:Number = xpFull.width / xpEmpty.width;
                if (ratio >= 0 && ratio <= 1.05) {
                    return Math.max(0, Math.min(99, Math.round(ratio * 100)));
                }
            }
            return 0;
        }

        private function resolveRoleName(btn:Object):String {
            if (btn == null) return "";
            // 1. Check IconLoader resource path (e.g. UI/Icons/RolesIcons/textures/Role_Carry.dds)
            var ic:Object = getProp(btn, "mcIcon");
            var res:String = "";
            if (ic != null) {
                res = strProp(ic, "Resource");
                if (res == "") res = strProp(ic, "url");
            }
            if (res == "") {
                res = strProp(btn, "Resource");
                if (res == "") res = strProp(btn, "url");
            }
            if (res != "") {
                var low:String = res.toLowerCase();
                var sl:int = low.lastIndexOf("/");
                var base:String = sl >= 0 ? low.substring(sl + 1) : low;
                var dot:int = base.indexOf(".");
                if (dot > 0) base = base.substring(0, dot);
                if (ROLE_MAP.hasOwnProperty(base)) {
                    return String(ROLE_MAP[base]);
                }
            }
            // 2. Fallback: inspect mRollOverId text for role keyword
            var ro:String = strProp(btn, "mRollOverId").toLowerCase();
            if (ro != "") {
                if (ro.indexOf("gladiator") >= 0 || ro.indexOf("carry") >= 0) return "Gladiator";
                if (ro.indexOf("tactician") >= 0 || ro.indexOf("support") >= 0) return "Tactician";
                if (ro.indexOf("hunter") >= 0 || ro.indexOf("jungler") >= 0) return "Hunter";
                if (ro.indexOf("predator") >= 0 || ro.indexOf("roamer") >= 0) return "Predator";
            }
            return "";
        }

        private function resolveRowShaperName(row:DisplayObjectContainer, rowPlayer:String):String {
            var fromIcon:String = shaperNameFromButton(getProp(row, "mcPlayer"));
            if (fromIcon != "") return fromIcon;
            var ro:String = strProp(getProp(row, "mcPlayer"), "mRollOverId");
            if (ro != "" && ro.indexOf(" ") < 0 && ro.indexOf(".") < 0) {
                var mapped:String = mapShaperFolder(ro);
                if (mapped != "") return mapped;
            }
            return rowPlayer;
        }

        private function shaperNameFromButton(btn:Object):String {
            if (btn == null) return "";
            var ic:Object = getProp(btn, "mcIcon");
            var res:String = "";
            if (ic != null) {
                res = strProp(ic, "Resource");
                if (res == "") res = strProp(ic, "url");
            }
            if (res == "") {
                res = strProp(btn, "Resource");
                if (res == "") res = strProp(btn, "url");
            }
            if (res != "") {
                var low:String = res.toLowerCase();
                var hi:int = low.indexOf("heroes/");
                if (hi >= 0) {
                    var rest:String = low.substring(hi + 7);
                    var sl:int = rest.indexOf("/");
                    var folder:String = sl > 0 ? rest.substring(0, sl) : rest;
                    var found:String = mapShaperFolder(folder);
                    if (found != "") return found;
                }
                // Fallback: extract token before "_portrait"
                var pi:int = low.indexOf("_portrait");
                if (pi > 0) {
                    var lastSl:int = low.lastIndexOf("/", pi);
                    var tok:String = low.substring(lastSl + 1, pi);
                    var f2:String = mapShaperFolder(tok);
                    if (f2 != "") return f2;
                }
            }
            return "";
        }

        private function mapShaperFolder(key:String):String {
            var k:String = key.toLowerCase();
            if (k.indexOf("pc_") == 0) k = k.substr(3);
            if (SHAPER_MAP.hasOwnProperty(k)) {
                return String(SHAPER_MAP[k]);
            }
            return "";
        }

        private function getAbilityName(id:String):String {
            if (id == "") return "";
            if (abilityNameCache.hasOwnProperty(id)) return abilityNameCache[id];
            var out:String = "";
            try {
                var v:* = ExternalInterface.call("Global.GetAbilityName", id);
                if (v != null) {
                    var s:String = String(v);
                    if (s != "" && s.indexOf("*UNKNOWN") < 0 && s.charAt(0) != "^") {
                        out = stripHtml(s);
                    }
                }
            } catch (e:Error) {
            }
            if (out != "") abilityNameCache[id] = out;
            return out;
        }

        private function getItemName(id:String):String {
            if (id == "") return "";
            if (itemNameCache.hasOwnProperty(id)) return itemNameCache[id];
            var out:String = "";
            var lookupId:String = (id.indexOf(".Item") >= 0) ? id : (id + ".Item");
            try {
                var nc:Object = ExternalInterface.call("Global.GetItemNameColor", lookupId);
                if ((nc == null || nc.name == null) && lookupId != id) {
                    nc = ExternalInterface.call("Global.GetItemNameColor", id);
                }
                if (nc != null && nc.name != null) {
                    var s:String = String(nc.name);
                    if (s != "" && s.indexOf("*UNKNOWN") < 0 && s.charAt(0) != "^") {
                        out = stripHtml(s);
                    }
                }
            } catch (e:Error) {
            }
            if (out == "") {
                out = getAbilityName(id);
            }
            if (out == "") {
                var s2:String = id;
                if (s2.length > 5 && s2.substr(s2.length - 5) == ".Item") {
                    s2 = s2.substr(0, s2.length - 5);
                }
                var us:int = s2.indexOf("_");
                if (us >= 0) s2 = s2.substr(us + 1);
                out = s2.split("_").join(" ");
            }
            itemNameCache[id] = out;
            return out;
        }

        private function getSpellName(id:String):String {
            if (id == "") return "";
            var n:String = getAbilityName(id);
            if (n != "") return n;
            return getItemName(id);
        }

        private function getItemOrAbilityName(id:String):String {
            var n:String = getItemName(id);
            return n != "" ? n : getAbilityName(id);
        }

        private function getItemPrice(id:String):int {
            if (id == null || id == "") return 0;
            var key:String = (id.indexOf(".Item") >= 0) ? id : (id + ".Item");
            try {
                var p:* = ExternalInterface.call("Global.GetItemPurchasePrice", key);
                if (p != null) {
                    var n:int = parseDigits(stripHtml(String(p)));
                    if (n > 0) return n;
                }
            } catch (e:Error) {
            }
            return 0;
        }

        private function itemHasActive(id:String):Boolean {
            try {
                var acts:* = ExternalInterface.call("Global.GetItemActiveAbilities", id, 0);
                if (acts is Array && (acts as Array).length > 0) {
                    return true;
                }
            } catch (e:Error) {
            }
            return false;
        }

        private function readMatchTime():String {
            if (scorePanel == null) return "";
            var s:String = trim(textOf(getProp(scorePanel, "Time")));
            if (s.indexOf(":") > 0) {
                return s;
            }
            var rs:Object = getProp(scorePanel, "mcRightSide");
            if (rs != null) {
                var s2:String = trim(textOf(getProp(rs, "mcTime")));
                if (s2.indexOf(":") > 0) {
                    return s2;
                }
            }
            return "";
        }

        // =========================================================================
        // Geometry & String Utilities
        // =========================================================================
        private function isOnScreen(obj:DisplayObject):Boolean {
            if (obj == null || obj.stage == null) return false;
            var cur:DisplayObject = obj;
            while (cur != null) {
                if (!cur.visible || cur.alpha <= 0.01) return false;
                cur = cur.parent;
            }
            return true;
        }

        private function hitRect(obj:DisplayObject, sx:Number, sy:Number):Boolean {
            if (obj == null || stageRef == null || obj.stage == null) return false;
            var r:Rectangle = obj.getBounds(stageRef);
            return r.width > 0 && r.height > 0 && sx >= r.x && sx <= r.x + r.width && sy >= r.y && sy <= r.y + r.height;
        }

        private function hitRectPad(obj:DisplayObject, sx:Number, sy:Number, pad:Number):Boolean {
            if (obj == null || stageRef == null || obj.stage == null) return false;
            var r:Rectangle = obj.getBounds(stageRef);
            return r.width > 0 && r.height > 0 &&
                sx >= r.x - pad && sx <= r.x + r.width + pad &&
                sy >= r.y - pad && sy <= r.y + r.height + pad;
        }

        private static function getProp(obj:Object, name:String):* {
            if (obj == null) return null;
            try {
                if (obj.hasOwnProperty(name)) return obj[name];
                if (obj is DisplayObjectContainer) return DisplayObjectContainer(obj).getChildByName(name);
            } catch (e:Error) {
            }
            return null;
        }

        private static function strProp(obj:Object, name:String):String {
            var v:* = getProp(obj, name);
            return (v != null && v !== undefined) ? String(v) : "";
        }

        private static function intProp(obj:Object, name:String):int {
            var v:* = getProp(obj, name);
            return (v != null && v !== undefined) ? int(v) : 0;
        }

        private static function textOf(obj:Object):String {
            if (obj == null) return "";
            if (obj is TextField) return TextField(obj).text;
            try {
                if (obj.hasOwnProperty("text") && obj["text"] != null) return String(obj["text"]);
                if (obj is DisplayObjectContainer) {
                    var c:DisplayObjectContainer = DisplayObjectContainer(obj);
                    for (var i:int = 0; i < c.numChildren; i++) {
                        var ch:DisplayObject = c.getChildAt(i);
                        if (ch is TextField && TextField(ch).text != "") {
                            return TextField(ch).text;
                        }
                    }
                }
            } catch (e:Error) {
            }
            return "";
        }

        private static function parseDigits(s:String):int {
            if (s == null || s == "") return -1;
            var d:String = "";
            for (var i:int = 0; i < s.length; i++) {
                var c:int = s.charCodeAt(i);
                if (c >= 48 && c <= 57) {
                    d += s.charAt(i);
                } else if (d.length > 0 && c != 44 && c != 32) {
                    break;
                }
            }
            return d.length > 0 ? parseInt(d, 10) : -1;
        }

        private static function trim(s:String):String {
            if (s == null || s == "") return "";
            var a:int = 0, b:int = s.length;
            while (a < b && s.charCodeAt(a) <= 32) a++;
            while (b > a && s.charCodeAt(b - 1) <= 32) b--;
            return s.substring(a, b);
        }

        private static function stripHtml(s:String):String {
            if (s == null || s == "") return "";
            var out:String = "";
            var at:int = 0;
            while (true) {
                var a:int = s.indexOf("<", at);
                var b:int = a < 0 ? -1 : s.indexOf(">", a);
                if (b < 0) {
                    out += s.substr(at);
                    break;
                }
                out += s.substring(at, a);
                at = b + 1;
            }
            return trim(out);
        }

        private static function sanitizeField(s:String):String {
            if (s == null || s == "") return "";
            var out:String = "";
            for (var i:int = 0; i < s.length; i++) {
                var ch:String = s.charAt(i);
                if (ch == "|" || ch == "<" || ch == ">" || ch == "\r" || ch == "\n") out += " ";
                else out += ch;
            }
            return out;
        }

        private static function fmtMinSec(secs:int):String {
            var m:int = int(secs / 60);
            var r:int = secs - m * 60;
            return String(m) + (r < 10 ? ":0" : ":") + String(r);
        }

        // =========================================================================
        // Live Anchored HUD Scaling (OptionHudScale 0..7 -> 75%..150%)
        // =========================================================================
        private function resetHudScale():void {
            for (var key:String in hudEntries) {
                var e:Object = hudEntries[key];
                if (e != null && e.rg != null) {
                    try {
                        var so:DisplayObjectContainer = DisplayObjectContainer(e.obj);
                        var rgs:Sprite = Sprite(e.rg);
                        var rc:DisplayObject = e.rightChild as DisplayObject;
                        if (rc != null && rc.parent == rgs) {
                            so.addChildAt(rc, Math.min(int(e.rightIdx), so.numChildren));
                        }
                        if (rgs.parent != null) {
                            rgs.parent.removeChild(rgs);
                        }
                    } catch (er3:Error) {
                    }
                }
                if (e != null && e.wrap != null) {
                    try {
                        var wp:DisplayObjectContainer = DisplayObjectContainer(e.wrap).parent;
                        if (wp != null) {
                            var wi:int = wp.getChildIndex(DisplayObject(e.wrap));
                            if (DisplayObject(e.obj).parent == e.wrap) {
                                wp.addChildAt(DisplayObject(e.obj), wi);
                            }
                            wp.removeChild(DisplayObject(e.wrap));
                        }
                    } catch (ew:Error) {
                    }
                }
            }
            hudEntries = {};
            unwrapOrphanedChatWraps();
            lastMmX = -1;
            lastMmY = -1;
            lastMmW = -1;
            lastMmH = -1;
            syncMinimapRect(getTimer(), true);
        }

        private function readHudScaleOption(now:int):void {
            lastHudOptRead = now;
            var idx:int = -1;
            try {
                // Cross-movie primitive query via Global.ForceTranslateString hook in Dawngate.exe
                // (Options.GetGameSettings allocates its Object on Options.gfx's MovieView, so UIRuntime.gfx cannot receive it)
                var raw:* = ExternalInterface.call("Global.ForceTranslateString", "^DG!HudScale");
                if (raw != null && raw !== undefined) {
                    var rs:String = String(raw);
                    if (rs.length == 1 && rs >= "0" && rs <= "7") {
                        idx = int(rs);
                    }
                }
            } catch (e:Error) {
            }
            if (idx < 0 || idx >= HUD_SCALES.length) {
                idx = HUD_SCALE_DEFAULT_IDX;
            }
            hudInitialRead = true;
            if (idx != hudScaleIdx) {
                hudScaleIdx = idx;
                hudScale = Number(HUD_SCALES[idx]);
                if (Math.abs(hudScale - 1.0) < 0.001) {
                    resetHudScale();
                }
            }
        }

        private function updateHudScale(now:int, hudVisible:Boolean):void {
            if (stageRef == null) {
                return;
            }
            var sw:Number = stageRef.stageWidth;
            var sh:Number = stageRef.stageHeight;
            if (sw < 200 || sh < 200) {
                return;
            }

            // Detect stage dimension change missed by RESIZE listener
            if (hudLastSW > 0 && (Math.abs(sw - hudLastSW) > 1 || Math.abs(sh - hudLastSH) > 1)) {
                resetHudScale();
                hudRebaseFrames = 2;
                lastMmX = -1;
                lastMmY = -1;
                lastMmW = -1;
                lastMmH = -1;
            }
            hudLastSW = sw;
            hudLastSH = sh;

            // Read OptionHudScale on match start, right after Options closes, and on low-freq fallback
            if (!hudInitialRead) {
                readHudScaleOption(now);
            } else if (now - lastHudOptCheck >= HUD_OPT_POLL_MS) {
                lastHudOptCheck = now;
                var optOpen:Boolean = false;
                try {
                    optOpen = Boolean(ExternalInterface.call("Options.IsShown"));
                } catch (eo:Error) {
                }
                if (hudOptWasOpen && !optOpen) {
                    readHudScaleOption(now);
                } else if (optOpen || now - lastHudOptRead >= HUD_OPT_FALLBACK_MS) {
                    readHudScaleOption(now);
                }
                hudOptWasOpen = optOpen;
            }

            if (hudRebaseFrames > 0) {
                hudRebaseFrames--;
                return;
            }

            // Always keep Ping: left-aligned directly below FPS: at every HUD scale (including 100%)
            alignPingUnderFps();

            // When the match ends (Victory/Defeat overlay), Dawngate hides ALL in-game HUD panels while keeping
            // GameChatWindow on stage. Only unwrap when ALL HUD panels are hidden (in Spectator mode abilityPanel
            // is hidden while minimapPanel and scorePanel remain visible, so scaling stays active for spectators!).
            if (!hudVisible) {
                resetHudScale();
                keepChatOnScreen(sw, sh);
                return;
            }

            var hudBusScale:Object = stageRef.getChildByName("__dgHudBus");
            if (hudBusScale != null) {
                hudBusScale["hudScale"] = hudScale;
                if (Math.abs(hudScale - 1.0) < 0.001) {
                    hudBusScale["scoreScale"] = 1.0;
                }
            }
            var hudMapOwns:Boolean = (hudBusScale != null && hudBusScale.hasOwnProperty("hudMapActive") && hudBusScale["hudMapActive"] === true);
            var hudTeamOwns:Boolean = (hudBusScale != null && hudBusScale.hasOwnProperty("hudTeamActive") && hudBusScale["hudTeamActive"] === true);

            // If HudMap or HudTeam owns its panel (they say so on the bus, spectating or not), unwrap any stale wrapper so it scales cleanly with zero flicker
            if (hudMapOwns) {
                unwrapHudEntry("minimapPanel");
            }
            if (hudTeamOwns) {
                unwrapHudEntry("teamPanel");
                unwrapHudEntry("enemyTeamPanel");
            }

            // At 100% scale, keep all panels completely untouched (or restored once)
            if (Math.abs(hudScale - 1.0) < 0.001) {
                return;
            }

            var s:Number = hudScale;
            scaleHudPanel("abilityPanel", abilityPanel, 0.5, 1.0, false, false, false, sw, sh, s);
            scaleHudPanel("buffsPanel", buffsPanel, 0.5, 1.0, false, false, false, sw, sh, s);
            scaleHudPanel("channelBarPanel", channelBarPanel, 0.5, 1.0, false, false, false, sw, sh, s);
            scaleHudPanel("shaperPanel", shaperPanel, 0.0, 1.0, false, true, false, sw, sh, s);
            if (!hudMapOwns) {
                scaleHudPanel("minimapPanel", minimapPanel, 1.0, 1.0, false, true, false, sw, sh, s);
                syncMinimapRect(now, false);
            }
            scaleHudPanel("scorePanel", scorePanel, 0.5, 0.0, false, false, true, sw, sh, s);
            scaleHudPanel("targetPanel", targetPanel, 0.0, 0.0, false, false, false, sw, sh, s);
            scaleHudPanel("targetBuffsPanel", targetBuffsPanel, 0.0, 0.0, false, false, false, sw, sh, s);
            if (!hudTeamOwns) {
                scaleHudPanel("teamPanel", teamPanel, 0.0, 0.0, false, false, false, sw, sh, s);
                scaleHudPanel("enemyTeamPanel", enemyTeamPanel, 1.0, 0.0, false, false, false, sw, sh, s);
            }
            scaleHudPanel("hudMessagesPanel", hudMessagesPanel, 0.5, 0.0, true, false, false, sw, sh, s);
            if (chatWinRef != null && isRealGameChatWindow(chatWinRef) && isInGameChatContext()) {
                scaleHudPanel("chatWinRef", chatWinRef, 0.0, 1.0, false, false, false, sw, sh, s);
            } else {
                unwrapHudEntry("chatWinRef");
                unwrapOrphanedChatWraps();
            }
        }

        private function unwrapHudEntry(key:String):void {
            var old:Object = hudEntries[key];
            if (old == null) return;
            try {
                var wp:DisplayObjectContainer = DisplayObjectContainer(old.wrap).parent;
                if (wp != null) {
                    var wi:int = wp.getChildIndex(DisplayObject(old.wrap));
                    if (DisplayObject(old.obj).parent == old.wrap) {
                        wp.addChildAt(DisplayObject(old.obj), wi);
                    }
                    wp.removeChild(DisplayObject(old.wrap));
                }
            } catch (eu:Error) {
            }
            delete hudEntries[key];
        }

        // Keeps C++ MinimapUI / MinimapRenderer in sync with the scaled mcMinimap screen rect so clicks,
        // right-click move, camera drag, and pings match the visible minimap at every HUD scale and corner.
        private function syncMinimapRect(now:int, force:Boolean):void {
            if (minimapPanel == null || minimapPanel.stage == null) {
                return;
            }
            try {
                var mcMap:DisplayObject = getProp(minimapPanel, "mcMinimap") as DisplayObject;
                if (mcMap == null) {
                    mcMap = minimapPanel.getChildByName("mcMinimap");
                }
                if (mcMap == null) {
                    return;
                }
                var p0:Point = mcMap.localToGlobal(new Point(0, 0));
                var p1:Point = mcMap.localToGlobal(new Point(260, 260));
                var mx:Number = Math.round(p0.x);
                var my:Number = Math.round(p0.y);
                var mw:Number = Math.round(p1.x - p0.x);
                var mh:Number = Math.round(p1.y - p0.y);
                if (mw < 20 || mh < 20) {
                    return;
                }
                var changed:Boolean = (Math.abs(mx - lastMmX) > 0.25 || Math.abs(my - lastMmY) > 0.25 ||
                    Math.abs(mw - lastMmW) > 0.25 || Math.abs(mh - lastMmH) > 0.25);
                if (force || changed || (now - lastMmSync >= 500)) {
                    lastMmX = mx;
                    lastMmY = my;
                    lastMmW = mw;
                    lastMmH = mh;
                    lastMmSync = now;
                    ExternalInterface.call("Minimap.PositionChanged", mx, my);
                    ExternalInterface.call("Minimap.SizeChanged", mw, mh);
                }
            } catch (em:Error) {
            }
        }

        // Shifts mcPingLabel + mcPing right inside mcRightSide so 'P' of "Ping:" sits directly under 'F' of "FPS:".
        // In ScorePanel.gfx, both mcFPSLabel (x=299, right=361) and mcPingLabel (x=237, right=361) are RIGHT-aligned
        // to x=361, so the exact rightward shift is (mcPingLabel.textWidth - mcFPSLabel.textWidth).
        private function alignPingUnderFps():void {
            if (scorePanel == null || scorePanel.stage == null) {
                return;
            }
            try {
                var rightSide:DisplayObjectContainer = getProp(scorePanel, "mcRightSide") as DisplayObjectContainer;
                if (rightSide == null) {
                    rightSide = scorePanel.getChildByName("mcRightSide") as DisplayObjectContainer;
                }
                if (rightSide == null) {
                    return;
                }
                var fpsLbl:TextField = rightSide.getChildByName("mcFPSLabel") as TextField;
                var pingLbl:TextField = rightSide.getChildByName("mcPingLabel") as TextField;
                var pingVal:TextField = rightSide.getChildByName("mcPing") as TextField;
                if (fpsLbl == null || pingLbl == null || pingVal == null) {
                    return;
                }
                if (pingAlignRef != rightSide) {
                    pingAlignRef = rightSide;
                    pingBaseLblX = pingLbl.x;
                    pingBaseValX = pingVal.x;
                }
                if (fpsLbl.textWidth > 5 && pingLbl.textWidth > 5) {
                    var dx:Number = pingLbl.textWidth - fpsLbl.textWidth;
                    if (dx < 0) {
                        dx = 0;
                    } else if (dx > 24) {
                        dx = 24;
                    }
                    var targetLblX:Number = pingBaseLblX + dx;
                    var targetValX:Number = pingBaseValX + dx;
                    if (Math.abs(pingLbl.x - targetLblX) > 0.25) {
                        pingLbl.x = targetLblX;
                    }
                    if (Math.abs(pingVal.x - targetValX) > 0.25) {
                        pingVal.x = targetValX;
                    }
                }
            } catch (ep:Error) {
            }
        }

        // The game re-applies each panel's own scale/position every frame, so scaling the panels directly is
        // undone before it is drawn. Each panel is moved into a wrapper Sprite that carries the scale instead.
        private function scaleHudPanel(
            key:String,
            obj:DisplayObjectContainer,
            axFrac:Number,
            ayFrac:Number,
            pinBaseY:Boolean,
            detectCornerSwap:Boolean,
            isScorePanel:Boolean,
            sw:Number,
            sh:Number,
            s:Number
        ):void {
            var e:Object = hudEntries[key];
            if (obj == null || obj.stage == null || obj.parent == null) {
                return;
            }
            if (e != null && e.obj == obj && obj.parent != e.wrap) {
                // the game moved the panel out of our wrapper: drop the wrapper, rebuild next frame
                try { if (e.wrap.parent != null) e.wrap.parent.removeChild(e.wrap); } catch (er:Error) {}
                delete hudEntries[key];
                return;
            }
            if (e == null || e.obj != obj) {
                if (e != null) {
                    try { if (e.wrap.parent != null) e.wrap.parent.removeChild(e.wrap); } catch (er2:Error) {}
                }
                var p:DisplayObjectContainer = obj.parent;
                var ax:Number = axFrac;
                if (detectCornerSwap) {
                    var b:Rectangle = obj.getBounds(stageRef);
                    if (b != null && b.width > 1) {
                        ax = (b.x + b.width * 0.5 > sw * 0.5) ? 1.0 : 0.0;
                    }
                }
                var w:Sprite = new Sprite();
                w.name = "__dgHudWrap_" + key;
                w.mouseEnabled = false;
                var idx:int = p.getChildIndex(obj);
                p.addChildAt(w, idx);
                w.addChild(obj);
                e = { obj: obj, wrap: w, parent: p, ax: ax };
                hudEntries[key] = e;
                noteWrapped(key, obj);
                if (isScorePanel) {
                    buildScoreRightGroup(e, obj, sw);
                }
            }
            if (key == "abilityPanel") {
                s = fitAbilityScale(e, s, sw);
            }
            if (isScorePanel && e.rg != null) {
                s = updateScoreRightGroup(e, s, sw);
                var sBus:Object = stageRef != null ? stageRef.getChildByName("__dgHudBus") : null;
                if (sBus != null) {
                    sBus["scoreScale"] = s;
                }
            }
            var ap:Point = e.parent.globalToLocal(new Point(sw * Number(e.ax), sh * ayFrac));
            var wr:Sprite = Sprite(e.wrap);
            wr.scaleX = s;
            wr.scaleY = s;
            wr.x = ap.x * (1.0 - s);
            wr.y = pinBaseY ? (obj.y * (1.0 - s)) : (ap.y * (1.0 - s));
        }

        // Keeps the bottom-center panel from running into the bottom-left shaper panel and the minimap.
        private function fitAbilityScale(e:Object, s:Number, sw:Number):Number {
            try {
                var wr:Sprite = Sprite(e.wrap);
                if (wr.scaleX < 0.01) {
                    return s;
                }
                var b:Rectangle = DisplayObject(e.obj).getBounds(stageRef);
                if (b == null || b.width < 10) {
                    return s;
                }
                var nat:Number = b.width / wr.scaleX;
                var half:Number = sw * 0.5;
                var se:Object = hudEntries["shaperPanel"];
                if (se != null && se.wrap != null) {
                    var sb:Rectangle = DisplayObject(se.wrap).getBounds(stageRef);
                    if (sb != null && sb.width > 10 && sb.right < sw * 0.5) {
                        half = Math.min(half, sw * 0.5 - sb.right - 12);
                    }
                }
                var me:Object = hudEntries["minimapPanel"];
                if (me != null && me.wrap != null) {
                    var mb:Rectangle = DisplayObject(me.wrap).getBounds(stageRef);
                    if (mb != null && mb.width > 10 && mb.left > sw * 0.5) {
                        half = Math.min(half, mb.left - sw * 0.5 - 12);
                    }
                }
                return Math.min(s, Math.max(half * 2.0 / nat, 1.0));
            } catch (ef:Error) {
            }
            return s;
        }

        // Top bar (ScorePanel.gfx): top-center (mcBg, 584px) scales around top-center, while mcRightSide (mcBg2, 412px)
        // is wrapped inside rg so it inherits the exact same uniform scale while staying flush against the right screen edge.
        private function buildScoreRightGroup(e:Object, obj:DisplayObjectContainer, sw:Number):void {
            try {
                var rc:DisplayObject = getProp(obj, "mcRightSide") as DisplayObject;
                if (rc == null) {
                    rc = obj.getChildByName("mcRightSide");
                }
                if (rc == null || rc.parent != obj) {
                    return;
                }
                var cHalf:Number = 292.0;
                var mcBg:DisplayObject = obj.getChildByName("mcBg");
                if (mcBg != null) {
                    var bgB:Rectangle = mcBg.getBounds(stageRef);
                    if (bgB != null && bgB.width > 50) {
                        cHalf = bgB.width * 0.5;
                    }
                }
                var rWidth:Number = 412.0;
                var mcBg2:DisplayObject = (rc is DisplayObjectContainer) ? DisplayObjectContainer(rc).getChildByName("mcBg2") : null;
                var rB:Rectangle = (mcBg2 != null ? mcBg2 : rc).getBounds(stageRef);
                if (rB != null && rB.width > 50) {
                    rWidth = rB.width;
                }
                var rg:Sprite = new Sprite();
                rg.name = "__dgHudWrap_scoreRight";
                rg.mouseEnabled = false;
                var ri:int = obj.getChildIndex(rc);
                obj.addChildAt(rg, ri);
                rg.addChild(rc);
                e.rg = rg;
                e.rightChild = rc;
                e.rightIdx = ri;
                e.cHalf = cHalf;
                e.rWidth = rWidth;
            } catch (er:Error) {
            }
        }

        // Uniformly caps both top-center and top-right so they upscale cleanly together without ever colliding,
        // and offsets rg.x so mcRightSide's right edge stays flush with the right edge of the viewport.
        private function updateScoreRightGroup(e:Object, s:Number, sw:Number):Number {
            var sc:Number = s;
            try {
                var cHalf:Number = Number(e.cHalf);
                var rWidth:Number = Number(e.rWidth);
                if (s > 1.0 && (cHalf + rWidth) > 10.0) {
                    var sMax:Number = (sw * 0.5 - 14.0) / (cHalf + rWidth);
                    sc = Math.min(s, Math.max(1.0, sMax));
                }
                var rg:Sprite = Sprite(e.rg);
                var obj:DisplayObject = DisplayObject(e.obj);
                var ap:Point = e.parent.globalToLocal(new Point(sw * 0.5, 0));
                var rp:Point = e.parent.globalToLocal(new Point(sw, 0));
                var os:Number = (Math.abs(obj.scaleX) > 0.01) ? obj.scaleX : 1.0;
                rg.scaleX = 1.0;
                rg.scaleY = 1.0;
                rg.x = (rp.x - ap.x) * (1.0 - sc) / (sc * os);
                rg.y = 0;
            } catch (eu:Error) {
            }
            return sc;
        }

        private function clearPauseBanner():void {
            if (pauseLayer != null && pauseLayer.parent != null) {
                try {
                    pauseLayer.parent.removeChild(pauseLayer);
                } catch (e:Error) {
                }
            }
            pauseLayer = null;
            pauseShadows = null;
            pauseTF = null;
            pauseLastText = "";
            pauseLastSW = -1;
            pauseLastSH = -1;
        }

        private function makePauseTF(ioex:Object):TextField {
            var tf:TextField = new TextField();
            tf.embedFonts = true;
            tf.selectable = false;
            tf.mouseEnabled = false;
            tf.multiline = false;
            tf.wordWrap = false;
            if (ioex != null) {
                try {
                    ioex["setHitTestDisable"](tf, true);
                } catch (ie:Error) {
                }
            }
            return tf;
        }

        private function patchMotivationHudTips(container:DisplayObjectContainer, depth:int):void {
            if (container == null || depth > 2) return;
            var n:int = container.numChildren;
            for (var i:int = 0; i < n; i++) {
                var ch:DisplayObject = container.getChildAt(i);
                if (ch == null || !ch.visible) continue;
                try {
                    if (ch.hasOwnProperty("data") && ch.hasOwnProperty("applyData")) {
                        var td:Object = ch["data"];
                        if (td != null && td.leftLines is Array && td.leftLines.length > 1) {
                            var title:String = stripHtml(String(td.leftLines[0])).toLowerCase();
                            if (title == "motivation") {
                                var l1:String = td.leftLines[1] != null ? String(td.leftLines[1]) : "";
                                var l1Low:String = stripHtml(l1).toLowerCase();
                                if (l1 != "" && (l1Low.indexOf("sell") >= 0 || l1Low.indexOf("refund") >= 0)) {
                                    td.leftLines[1] = '<font color="#DD0000">Cannot be sold</font>';
                                    ch["applyData"](td);
                                }
                            }
                        }
                    }
                } catch (e:Error) {
                }
                if (ch is DisplayObjectContainer && ch != hudRoot && ch != abilityPanel && ch != minimapPanel && ch != scoreboard) {
                    patchMotivationHudTips(DisplayObjectContainer(ch), depth + 1);
                }
            }
        }

        private function updatePauseBanner(now:int, bus:Object):void {
            if (bus == null) { // tick() asks only in a match with its HUD on screen
                clearPauseBanner();
                return;
            }

            var txt:String = (bus["pauseText"] != null) ? String(bus["pauseText"]) : "";
            var exp:int = int(bus["pauseExpireAt"]);
            if (txt != "" && exp > 0 && now >= exp) {
                bus["pauseText"] = "";
                bus["pauseExpireAt"] = 0;
                txt = "";
            }

            if (txt == "") {
                if (pauseLayer != null) {
                    pauseLayer.visible = false;
                }
                pauseLastText = "";
                return;
            }

            // Attach as top child of hudRoot (above 3D world + HUD, below ItemShop/Scoreboard/Options/Chat,
            // and automatically hidden/removed with the match HUD layer when leaving a match)
            var targetParent:DisplayObjectContainer = hudRoot;
            var targetIdx:int = -1;

            if (pauseLayer == null || pauseLayer.parent != targetParent) {
                clearPauseBanner();
                pauseLayer = new Sprite();
                pauseLayer.name = "__dgPauseBanner";
                pauseLayer.mouseEnabled = false;
                pauseLayer.mouseChildren = false;
                var ioex:Object = null;
                try {
                    ioex = getDefinitionByName("scaleform.gfx.InteractiveObjectEx");
                    if (ioex != null) {
                        ioex["setHitTestDisable"](pauseLayer, true);
                    }
                } catch (ie:Error) {
                }
                // Crisp pure-vector black outline + drop shadow behind pure-white foreground text
                // (avoids Scaleform DX9 multi-filter render-target corruption on large TextFields)
                pauseShadows = [];
                for (var si:int = 0; si < 5; si++) {
                    var stf:TextField = makePauseTF(ioex);
                    pauseLayer.addChild(stf);
                    pauseShadows.push(stf);
                }
                pauseTF = makePauseTF(ioex);
                pauseLayer.addChild(pauseTF);
                if (targetIdx >= 0 && targetIdx <= targetParent.numChildren) {
                    targetParent.addChildAt(pauseLayer, targetIdx);
                } else {
                    targetParent.addChild(pauseLayer);
                }
                pauseLastSW = -1;
                pauseLastSH = -1;
                pauseLastText = "";
            }

            var sw:Number = stageRef.stageWidth > 100 ? stageRef.stageWidth : 1280;
            var sh:Number = stageRef.stageHeight > 100 ? stageRef.stageHeight : 720;
            if (sw != pauseLastSW || sh != pauseLastSH || txt != pauseLastText) {
                pauseLastSW = sw;
                pauseLastSH = sh;
                pauseLastText = txt;

                var tl:Point = targetParent.globalToLocal(new Point(0, 0));
                var br:Point = targetParent.globalToLocal(new Point(sw, sh));
                var localW:Number = Math.abs(br.x - tl.x);
                var localH:Number = Math.abs(br.y - tl.y);
                if (localW < 100) localW = sw;
                if (localH < 100) localH = sh;

                var fontSize:int = Math.max(34, Math.min(72, Math.round(localH * 0.055)));
                var fgFmt:TextFormat = new TextFormat("$Body", fontSize, 0xFFFFFF, true);
                fgFmt.align = TextFormatAlign.CENTER;
                var shFmt:TextFormat = new TextFormat("$Body", fontSize, 0x000000, true);
                shFmt.align = TextFormatAlign.CENTER;

                pauseTF.defaultTextFormat = fgFmt;
                pauseTF.textColor = 0xFFFFFF;
                pauseTF.text = txt;
                pauseTF.setTextFormat(fgFmt);

                var boxW:Number = Math.ceil(pauseTF.textWidth) + 48;
                var boxH:Number = Math.ceil(pauseTF.textHeight) + 24;
                if (boxW < 240) boxW = 240;
                if (boxH < fontSize + 16) boxH = fontSize + 16;

                var baseX:Number = Math.round(-boxW * 0.5);
                var baseY:Number = Math.round(-boxH * 0.5);
                pauseTF.width = boxW;
                pauseTF.height = boxH;
                pauseTF.x = baseX;
                pauseTF.y = baseY;

                var offsets:Array = [[-2, 0], [2, 0], [0, -2], [0, 2], [3, 4]];
                for (var oi:int = 0; oi < pauseShadows.length; oi++) {
                    var shTF:TextField = TextField(pauseShadows[oi]);
                    shTF.defaultTextFormat = shFmt;
                    shTF.textColor = 0x000000;
                    shTF.text = txt;
                    shTF.setTextFormat(shFmt);
                    shTF.width = boxW;
                    shTF.height = boxH;
                    shTF.x = baseX + Number(offsets[oi][0]);
                    shTF.y = baseY + Number(offsets[oi][1]);
                    shTF.alpha = (oi == 4) ? 0.75 : 0.92;
                }

                pauseLayer.x = Math.round((tl.x + br.x) * 0.5);
                pauseLayer.y = Math.round((tl.y + br.y) * 0.5);
            }
            pauseLayer.visible = true;
        }

        private function readIsSpectating():Boolean {
            try {
                var v:* = ExternalInterface.call("Global.IsPlayerSpectating");
                if (v === true || v == 1 || String(v) == "true") {
                    return true;
                }
                if (v === false || v == 0 || String(v) == "false") {
                    return false;
                }
            } catch (e:Error) {
            }
            if (minimapPanel != null) {
                var sp:* = getProp(minimapPanel, "_isSpectating");
                if (sp === true) {
                    return true;
                }
                var dd:DisplayObject = getProp(minimapPanel, "mcFoWDropDown") as DisplayObject;
                if (dd != null && dd.visible) {
                    return true;
                }
            }
            return false;
        }

        private function readMinimapFowIndex():int {
            if (minimapPanel == null) {
                return -1;
            }
            try {
                var dd:Object = getProp(minimapPanel, "mcFoWDropDown");
                if (dd != null && dd.hasOwnProperty("selectedIndex")) {
                    return int(dd["selectedIndex"]);
                }
            } catch (e:Error) {
            }
            return -1;
        }

        private function parseCampTimersInto(modName:String, out:Array):Boolean {
            var raw:String = "";
            try {
                var res:* = ExternalInterface.call("Global.GetAbilityDescription", modName);
                if (res != null && res !== undefined) {
                    raw = stripHtml(String(res));
                }
            } catch (ex:Error) {
                return false;
            }
            var idx:int = raw.indexOf("dgj ");
            if (idx < 0) {
                return false;
            }
            var parts:Array = raw.substring(idx + 4).split(",");
            for (var k:int = 0; k < 11; k++) {
                var packed:int = (k < parts.length) ? parseInt(trim(String(parts[k])), 10) : 0;
                if (isNaN(packed) || packed < 0) packed = 0;
                var remA:int = packed & 511;
                var remB:int = (packed >> 9) & 511;
                var aIdx:int = k * 2;
                var bIdx:int = aIdx + 1;
                if (remA > int(out[aIdx])) out[aIdx] = remA;
                if (remB > int(out[bIdx])) out[bIdx] = remB;
            }
            return true;
        }

        private function clearJungleCampTimers():void {
            if (campLayer != null && campLayer.parent != null) {
                try {
                    campLayer.parent.removeChild(campLayer);
                } catch (e:Error) {
                }
            }
            campLayer = null;
            campLabels = null;
            campTabWasOpen = false;
            lastCampPoll = -10000;
            campLastW = -1;
            campLastH = -1;
            lastFowDropIdx = -1;
        }

        private function updateJungleCampTimers(now:int, isSpecMode:Boolean = false):void {
            lastCampPoll = now;
            if (minimapPanel == null || minimapPanel.stage == null) {
                if (campLayer != null) campLayer.visible = false;
                return;
            }
            var mcMap:DisplayObject = minimapPanel.getChildByName("mcMinimap");
            if (mcMap == null) {
                if (campLayer != null) campLayer.visible = false;
                return;
            }

            if (campLayer == null || campLayer.parent != minimapPanel) {
                clearJungleCampTimers();
                campTabWasOpen = true;
                campLayer = new Sprite();
                campLayer.mouseEnabled = false;
                campLayer.mouseChildren = false;
                try {
                    var ioex:Object = getDefinitionByName("scaleform.gfx.InteractiveObjectEx");
                    if (ioex != null) {
                        ioex["setHitTestDisable"](campLayer, true);
                    }
                } catch (ie:Error) {
                }

                var fmt:TextFormat = new TextFormat("$Body", 9, 0xFFFFFF, true);
                fmt.align = TextFormatAlign.CENTER;
                var glow:Array = [new GlowFilter(0x000000, 1.0, 2, 2, 4, 1)];
                campLabels = [];
                for (var i:int = 0; i < CAMP_COORDS.length; i++) {
                    var tf:TextField = new TextField();
                    tf.embedFonts = true;
                    tf.selectable = false;
                    tf.mouseEnabled = false;
                    tf.width = 36;
                    tf.height = 14;
                    tf.alpha = 0.92;
                    tf.defaultTextFormat = fmt;
                    tf.filters = glow;
                    tf.visible = false;
                    try {
                        var ioex2:Object = getDefinitionByName("scaleform.gfx.InteractiveObjectEx");
                        if (ioex2 != null) {
                            ioex2["setHitTestDisable"](tf, true);
                        }
                    } catch (ie2:Error) {
                    }
                    campLayer.addChild(tf);
                    campLabels.push(tf);
                }

                minimapPanel.addChild(campLayer);
                campLastW = -1;
                campLastH = -1;
            }

            var gp0:Point = mcMap.localToGlobal(new Point(0, 0));
            var gp1:Point = mcMap.localToGlobal(new Point(260, 260));
            var lp0:Point = minimapPanel.globalToLocal(gp0);
            var lp1:Point = minimapPanel.globalToLocal(gp1);
            var mw:Number = Math.abs(lp1.x - lp0.x);
            var mh:Number = Math.abs(lp1.y - lp0.y);
            if (mw < 20 || mh < 20) {
                mw = (mcMap.width > 10) ? mcMap.width : 260;
                mh = (mcMap.height > 10) ? mcMap.height : 260;
                campLayer.x = mcMap.x;
                campLayer.y = mcMap.y;
            } else {
                campLayer.x = lp0.x;
                campLayer.y = lp0.y;
            }
            if (Math.abs(mw - campLastW) > 0.5 || Math.abs(mh - campLastH) > 0.5) {
                campLastW = mw;
                campLastH = mh;
                var cFontSz:int = Math.max(8, Math.min(14, Math.round(9 * mw / 260.0)));
                var cFmt:TextFormat = new TextFormat("$Body", cFontSz, 0xFFFFFF, true);
                cFmt.align = TextFormatAlign.CENTER;
                var cW:Number = Math.max(36, Math.round(36 * mw / 260.0));
                var cH:Number = Math.max(14, cFontSz + 5);
                for (var j:int = 0; j < CAMP_COORDS.length; j++) {
                    var cc:Array = CAMP_COORDS[j];
                    var px:Number = (0.5 + Number(cc[0]) / LEVEL_W) * mw + Number(cc[2]) * (mw / 260.0);
                    var py:Number = (0.5 - Number(cc[1]) / LEVEL_H) * mh + Number(cc[3]) * (mh / 260.0);
                    var lbl:TextField = TextField(campLabels[j]);
                    lbl.defaultTextFormat = cFmt;
                    lbl.setTextFormat(cFmt);
                    lbl.width = cW;
                    lbl.height = cH;
                    lbl.x = Math.round(px - cW * 0.5);
                    lbl.y = Math.round(py - cH * 0.5);
                }
            }

            var rems:Array = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0];
            parseCampTimersInto("modifier_DG_CampTimer1", rems);
            if (isSpecMode) {
                parseCampTimersInto("modifier_DG_CampTimer2", rems);
            }

            var anyVisible:Boolean = false;
            for (var ci:int = 0; ci < CAMP_COORDS.length; ci++) {
                var rem:int = int(rems[ci]);
                var ctf:TextField = TextField(campLabels[ci]);
                if (rem > 0) {
                    var cTxt:String = fmtMinSec(rem);
                    if (ctf.text != cTxt) ctf.text = cTxt;
                    ctf.visible = true;
                    anyVisible = true;
                } else {
                    ctf.visible = false;
                }
            }
            campLayer.visible = anyVisible;
        }

        private static function fmtNum(n:int):String {
            var s:String = String(n);
            if (s.length <= 3) return s;
            var out:String = "";
            var cnt:int = 0;
            for (var i:int = s.length - 1; i >= 0; i--) {
                if (cnt > 0 && cnt % 3 == 0) out = "," + out;
                out = s.charAt(i) + out;
                cnt++;
            }
            return out;
        }
    }
}

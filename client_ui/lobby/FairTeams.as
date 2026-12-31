// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 the OpenDawngateServer contributors.
//
// Fair teams in the custom game lobby. LobbyReady owns it, draws it on its overlay and hands it the server's events
// (server/internal/blaze/balance.go):
//     lobby.state {fair, mark?, players: [{name, fix?}]}
//         fair: the server makes the fair teams (without it this class does nothing and the game's own button works)
//         mark: this host may correct players (a list on the server); without it no menu and no arrows
//         fix: the host's own corrections, in the host's copy only
//     lobby.balanced {teams: [[name], [name]], fair?, more}            <- the server, to the host
//     lobby.balance, lobby.correct {name, step}                        -> the server, from the host
//
// Two parts (what players say about themselves is asked on Home, FirstQuestions.as):
//   - The host's right-click on a player: "Plays stronger" and "Plays weaker" above the game's own entries, in the game's
//     own menu; what the host has set shows as small arrows on the tile, on this screen only.
//   - The balance button: the server names the teams, and the players are moved with the lobby's own team switch, as a
//     drag does, one swap at a time. A line left of the invite icon says in words how even they are.
//
// The view's balance signal has one listener, the game's controller. It is replaced here (a listener can't be put before
// it), and whenever the server can't answer, the click goes on to the native the controller would have called.
//
// The server's strings go into .text only; names it sends are only compared with the lobby's own.
package {
    import flash.display.DisplayObject;
    import flash.display.Graphics;
    import flash.display.Shape;
    import flash.display.Sprite;
    import flash.events.MouseEvent;
    import flash.geom.Point;
    import flash.geom.Rectangle;
    import flash.text.TextField;
    import flash.text.TextFormat;
    import flash.utils.getDefinitionByName;
    import flash.utils.getTimer;

    import opendawngate.ServerChannel;

    public class FairTeams {
        private static const COMMON_CLASS:String = "maxis.constants.Common";
        private static const STRONGER:String = "Plays stronger";
        private static const WEAKER:String = "Plays weaker";
        private static const ID_STRONGER:String = "dg.fair.stronger"; // the game's own entries have other ids
        private static const ID_WEAKER:String = "dg.fair.weaker";
        private static const MAX_FIX:int = 3; // rating.MaxCorrection

        private static const WORDS:Object = {
            even: "Even teams",
            close: "Close teams",
            team0: "Closest possible, Mortal is stronger",
            team1: "Closest possible, Spirit is stronger"
        };
        private static const MORE:String = "Press again for other teams";

        private static const CREAM:uint = 0xE9E2D2;
        private static const DIM:uint = 0xA9A9A9;
        private static const UP:uint = 0x8FD46A;
        private static const DOWN:uint = 0xE0705A;

        private static const LINE_GAP:int = 18;      // between the line and the invite icon
        private static const SETTLE_MS:int = 1500;   // the lobby may show a moved player this much later

        private var channel:ServerChannel;
        private var say:Function;

        // the server's state
        private var on:Boolean = false;
        private var mayMark:Boolean = false; // the server lets this host correct players
        private var fixes:Object = {};       // a player's name -> the host's correction

        // the lobby as LobbyReady reads it, set at each draw
        private var view:Object = null;
        private var nb:Object = null;
        private var slots:Array = [];
        private var isAdmin:Boolean = false;
        private var drafting:Boolean = false;

        private var menuId:int = -1;
        private var menuFor:String = "";

        private var lineTf:TextField = null;
        private var moreTf:TextField = null;
        private var word:String = "";
        private var more:Boolean = false;
        private var said:String = "";        // the teams the line is about (teamsKey), "": no line
        private var saidAt:int = 0;

        private var marks:Object = {};       // a cell's key -> {s: Shape, n: the correction it shows}
        private var marked:Object = {};

        public function FairTeams(channel:ServerChannel, say:Function) {
            this.channel = channel;
            this.say = say;
        }

        public function setState(data:Object):void {
            on = data.fair === true;
            mayMark = data.mark === true;
            var next:Object = {};
            for each (var p:Object in data.players) {
                var n:int = int(p.fix);
                if (n != 0) {
                    next[String(p.name)] = Math.max(-MAX_FIX, Math.min(MAX_FIX, n));
                }
            }
            for (var k:String in next) {
                if (fixes[k] != next[k]) {
                    said = ""; // the line was about other values
                }
            }
            for (k in fixes) {
                if (fixes[k] != next[k]) {
                    said = "";
                }
            }
            fixes = next;
        }

        // the lobby closed: everything goes, the state with it
        public function detach():void {
            closeMenu();
            for each (var tf:TextField in [lineTf, moreTf]) {
                if (tf != null && tf.parent != null) {
                    tf.parent.removeChild(tf);
                }
            }
            lineTf = null;
            moreTf = null;
            marks = {};
            marked = {};
            on = false;
            fixes = {};
            said = "";
            slots = [];
            isAdmin = false;
            nb = null;
            view = null;
        }

        // ---- drawing: LobbyReady calls look first, beginMarks/mark/endMarks with its tiles, then draw ----

        public function look(view:Object, nb:Object, slots:Array, isAdmin:Boolean, drafting:Boolean):void {
            this.view = view;
            this.nb = nb;
            this.slots = slots;
            this.isAdmin = isAdmin;
            this.drafting = drafting;
        }

        public function draw(overlay:Sprite, up:Boolean):void {
            if (view == null) {
                return;
            }
            if (on && isAdmin) {
                takeButton();
            }
            if (menuId != -1 && !inLobby(menuFor)) {
                closeMenu();
            }
            drawLine(overlay, up);
        }

        private function inLobby(name:String):Boolean {
            for each (var o:Object in slots) {
                if (o.name == name) {
                    return true;
                }
            }
            return false;
        }

        // ---- the balance button ----

        // the view's balance signal calls onBalance alone (the controller adds its listener once, when the view is made)
        private function takeButton():void {
            var sig:Object = view.balanceTeamsSignal;
            if (sig == null || mine === sig && sig.numListeners == 1) {
                return;
            }
            sig.removeAll();
            sig.add(onBalance);
            mine = sig;
        }

        private var mine:Object = null; // the signal that calls onBalance

        private function onBalance():void {
            try {
                if (!on || !channel.call("lobby.balance")) {
                    said = "";
                    if (nb != null) {
                        nb.OnBalanceButtonClicked();
                    }
                }
            } catch (err:Error) {
                say("the balance button: " + err.message);
            }
        }

        // the server's teams: true when they are for the players who are here now, and everyone sits right
        public function balanced(data:Object):Boolean {
            if (view == null || !isAdmin || data == null) {
                return false;
            }
            var a:Array = data.teams as Array;
            if (a == null || a.length != 2 || !(a[0] is Array) || !(a[1] is Array)) {
                return false;
            }
            var want:Object = {};
            var n:int = 0;
            for (var t:int = 0; t < 2; t++) {
                for each (var name:Object in a[t]) {
                    want["n" + String(name)] = t;
                    n++;
                }
            }
            var go:Array = [[], []];         // the players who leave team 0 and team 1
            var used:Array = [{}, {}];
            var here:int = 0;
            for each (var o:Object in slots) {
                if (o.t > 1) {
                    continue;
                }
                here++;
                used[o.t][o.s] = true;
                var w:* = want["n" + o.name];
                if (w === undefined) {
                    return false; // someone came: the host presses again
                }
                if (int(w) != int(o.t)) {
                    go[o.t].push(int(o.s));
                }
            }
            if (here != n) {
                return false;
            }
            // each swap is about two seats of its own, so it doesn't matter when the lobby shows the one before
            while (go[0].length > 0 && go[1].length > 0) {
                move(0, go[0].shift(), 1, go[1].shift());
            }
            for (t = 0; t < 2; t++) {
                while (go[t].length > 0) {
                    var to:int = 0;
                    while (to < 5 && used[1 - t][to]) {
                        to++;
                    }
                    if (to == 5) {
                        break; // full: can't be, the server's teams have five seats
                    }
                    used[1 - t][to] = true;
                    move(t, go[t].shift(), 1 - t, to);
                }
            }
            word = data.fair != null && WORDS.hasOwnProperty(String(data.fair)) ? String(WORDS[String(data.fair)]) : "";
            more = data.more === true;
            said = key(a[0]) + "|" + key(a[1]);
            saidAt = getTimer();
            return true;
        }

        // as a drag's end: the view's own signal, whose controller calls SwapTeamSlots with these ints (the native takes
        // nothing else: "params.pArgs[0].IsInt()"). The other seat may be empty.
        private function move(t0:int, s0:int, t1:int, s1:int):void {
            view.teamSwitchSignal.dispatch(t0, s0, t1, s1);
        }

        private static function key(names:Array):String {
            var a:Array = [];
            for each (var n:Object in names) {
                a.push(String(n));
            }
            a.sort();
            return a.join("/");
        }

        private function teamsKey():String {
            var a:Array = [[], []];
            for each (var o:Object in slots) {
                if (o.t < 2) {
                    a[o.t].push(o.name);
                }
            }
            return key(a[0]) + "|" + key(a[1]);
        }

        // the host's line: right-aligned left of the invite icon, gone as soon as the teams are others
        private function drawLine(overlay:Sprite, up:Boolean):void {
            if (said != "" && teamsKey() != said && getTimer() - saidAt > SETTLE_MS) {
                said = "";
            }
            var inv:DisplayObject = view.inviteButton as DisplayObject;
            var show:Boolean = on && isAdmin && up && !drafting && said != "" && inv != null;
            if (lineTf == null) {
                if (!show) {
                    return;
                }
                lineTf = field("$Body", 24, CREAM);
                moreTf = field("$Body", 20, DIM);
                overlay.addChild(lineTf);
                overlay.addChild(moreTf);
            }
            lineTf.visible = show && word != "";
            moreTf.visible = show && more;
            if (!show) {
                return;
            }
            var r:Rectangle = inv.getBounds(overlay);
            var right:Number = r.x - LINE_GAP;
            var left:Number = 0;
            var cancel:DisplayObject = view.cancelButton as DisplayObject;
            if (cancel != null) {
                var c:Rectangle = cancel.getBounds(overlay);
                if (c.width > 20 && c.right < right) {
                    left = c.right + 10;
                }
            }
            var mid:Number = r.y + r.height / 2;
            var two:Boolean = lineTf.visible && moreTf.visible;
            if (lineTf.visible) {
                line(lineTf, word, word.length > 20 ? 20 : 24, CREAM, right, left, two ? mid - 17 : mid);
            }
            if (moreTf.visible) {
                line(moreTf, MORE, 20, DIM, right, left, two ? mid + 17 : mid);
            }
        }

        // one line that ends at right, smaller when it would start before left, and none when 12 is still too wide
        private static function line(tf:TextField, s:String, size:int, color:uint, right:Number, left:Number, mid:Number):void {
            while (true) {
                write(tf, "$Body", size, color, s);
                if (tf.textWidth + 6 <= right - left) {
                    break;
                }
                if (size <= 12) {
                    tf.visible = false;
                    return;
                }
                size--;
            }
            tf.x = Math.round(right - tf.textWidth - 4);
            tf.y = Math.round(mid - 2 - size * 0.62);
        }

        // ---- the host's right-click ----

        // A tile's right-click signal also calls this, after the view's own listener (LobbyReady adds it at the tile's
        // first draw), which has just opened the game's menu when it has entries: ours takes its place with the same
        // entries below the two of ours. For anyone but the host, and on a spectator, the game's menu stays.
        public function onRightClick(tile:Object, e:MouseEvent):void {
            try {
                if (!on || !mayMark || !isAdmin || drafting || view == null || nb == null || !channel.isOpen ||
                    tile.playerViewData == null || tile.parentContainer == null) {
                    return;
                }
                var at:Object = tile.parentContainer.data;
                var team:int = int(at.teamIdx);
                var slot:int = int(at.slotIdx);
                var name:String = String(tile.playerViewData.playerName);
                if (team > 1 || name == "") {
                    return;
                }
                var n:int = int(fixes[name]);
                var items:Array = [];
                if (n < MAX_FIX) {
                    items.push({id: ID_STRONGER, label: STRONGER});
                }
                if (n > -MAX_FIX) {
                    items.push({id: ID_WEAKER, label: WEAKER});
                }
                var game:Array = nb.OnSlotRightClicked(team, slot) as Array; // ints, as the view sends them
                for each (var o:Object in game) {
                    items.push(o);
                }
                var id:int = int(container().ShowContextMenu(tile.displayContainer, items, onMenuItem,
                    new Point(e.stageX, e.stageY), onMenuClosed));
                menuId = id;
                menuFor = name;
            } catch (err:Error) {
                say("the player's menu: " + err.message);
            }
        }

        private static function container():Object {
            return Object(getDefinitionByName(COMMON_CLASS)).GetContainer();
        }

        private function onMenuItem(e:Object):void {
            try {
                var id:* = e.itemData.id;
                if (id === ID_STRONGER || id === ID_WEAKER) {
                    channel.call("lobby.correct", {name: menuFor, step: id === ID_STRONGER ? 1 : -1});
                } else if (nb != null) {
                    nb.OnSlotContextOptionClicked(id);
                }
            } catch (err:Error) {
                say("the player's menu: " + err.message);
            }
        }

        private function onMenuClosed(id:int):void {
            if (id == menuId) {
                menuId = -1;
            }
        }

        private function closeMenu():void {
            if (menuId == -1) {
                return;
            }
            var id:int = menuId;
            menuId = -1;
            try {
                container().CloseContextMenu(id);
            } catch (err:Error) {
                say("the player's menu: " + err.message);
            }
        }

        // ---- the host's corrections on the tiles ----

        public function beginMarks():void {
            marked = {};
        }

        // The arrows for the tile in cell k: on the wins' line (its middle: mid) from x on, at most to end, where the ready
        // mark starts; a tile too narrow for that has them on the name's line, left of the kick button.
        public function mark(overlay:Sprite, k:String, name:String, cell:Rectangle, x:Number, end:Number, mid:Number):void {
            var n:int = on && isAdmin ? int(fixes[name]) : 0;
            if (n == 0) {
                return;
            }
            marked[k] = true;
            var m:Object = marks[k];
            if (m == null) {
                m = {s: new Shape(), n: 0};
                overlay.addChild(m.s);
                marks[k] = m;
            }
            if (m.n != n) {
                m.n = n;
                var g:Graphics = m.s.graphics;
                g.clear();
                g.beginFill(n > 0 ? UP : DOWN);
                for (var i:int = 0; i < Math.abs(n); i++) {
                    var a:Number = i * 17;
                    g.moveTo(a, n > 0 ? 12 : 0);
                    g.lineTo(a + 14, n > 0 ? 12 : 0);
                    g.lineTo(a + 7, n > 0 ? 0 : 12);
                    g.lineTo(a, n > 0 ? 12 : 0);
                }
                g.endFill();
            }
            var w:Number = Math.abs(n) * 17 - 3;
            x = Math.max(x, cell.x + cell.width * 0.41);
            if (x + w > end) {
                x = cell.right - 52 - w;
                mid = cell.y + cell.height * 0.25;
            }
            m.s.x = Math.round(x);
            m.s.y = Math.round(mid - 6);
            m.s.visible = true;
        }

        public function endMarks():void {
            for (var k:String in marks) {
                if (!marked[k]) {
                    marks[k].s.visible = false;
                }
            }
        }

        // ---- helpers ----

        private static function field(font:String, size:int, color:uint):TextField {
            var t:TextField = new TextField();
            t.embedFonts = true;
            t.selectable = false;
            t.mouseEnabled = false;
            t.multiline = false;
            t.wordWrap = false;
            t.defaultTextFormat = new TextFormat(font, size, color);
            return t;
        }

        // the text in a new format each time (the client loses a format that is read back), its field just big enough
        private static function write(t:TextField, font:String, size:int, color:uint, s:String):void {
            var f:TextFormat = new TextFormat(font, size, color);
            t.defaultTextFormat = f;
            t.width = 800;
            t.height = size * 1.5 + 4;
            t.text = s;
            t.setTextFormat(f);
            t.width = t.textWidth + 8;
        }
    }
}

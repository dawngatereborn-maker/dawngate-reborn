// Dawngate Reborn - pages saved in Shaper select, for the lobby's Loadouts screen (LoadoutShare in Perks.gfx).
//
// The game reads the loadout pages once, at login. Shaper select saves a page on the server (perk.save), so the lobby's
// screen has to ask for it: one short connection to the server's UI channel (Channel/dgchannel.json), the call
// perk.changed, and its answer with the pages the client doesn't have as they are stored
// (server/internal/blaze/perksync.go). An older server doesn't know the call and stays silent: the wait then ends.
//
// ServerChannel isn't used here: it needs the game's JSON class, which Perks.gfx doesn't have. A Socket of this client
// says connected at once and is quiet about a lost connection, so tick() watches it (see ServerChannel).
package {
    import flash.events.Event;
    import flash.events.IOErrorEvent;
    import flash.events.ProgressEvent;
    import flash.events.SecurityErrorEvent;
    import flash.external.ExternalInterface;
    import flash.net.Socket;
    import flash.net.URLLoader;
    import flash.net.URLRequest;
    import flash.utils.getDefinitionByName;
    import flash.utils.getTimer;

    public class LoadoutSync {
        private static const CONFIG:String = "Channel/dgchannel.json";
        private static const CONFIG_MAGIC:String = "dawngate-channel\t1";
        private static const CALL:String = "perk.changed";
        private static const WAIT_MS:int = 8000;
        private static const MAX_LINE:int = 65536;
        private static const MAX_LINES:int = 40;
        private static const MAX_DEPTH:int = 8;

        private var host:String = null;
        private var port:int = 0;
        private var loading:Boolean = false;
        private var wanted:Boolean = false;
        private var done:Function = null;
        private var sock:Socket = null;
        private var since:int = 0;
        private var asked:Boolean = false;
        private var inbox:String = "";
        private var lines:int = 0;

        // Asks for the changed pages; onPages(pages:Array) is told only when the server answers. A new ask ends the last.
        public function ask(onPages:Function):void {
            stop();
            done = onPages;
            wanted = true;
            if (host != null) {
                connect();
            } else {
                loadConfig();
            }
        }

        // once per frame
        public function tick():void {
            if (sock != null && (!sock.connected || getTimer() - since > WAIT_MS)) {
                stop();
            }
        }

        public function stop():void {
            wanted = false;
            done = null;
            var s:Socket = sock;
            sock = null;
            if (s == null) {
                return;
            }
            try {
                s.removeEventListener(Event.CONNECT, onConnect);
                s.removeEventListener(ProgressEvent.SOCKET_DATA, onData);
                s.removeEventListener(IOErrorEvent.IO_ERROR, onFail);
                s.removeEventListener(SecurityErrorEvent.SECURITY_ERROR, onFail);
                if (s.connected) {
                    s.close();
                }
            } catch (e:Error) {
            }
        }

        private function loadConfig():void {
            if (loading) {
                return;
            }
            loading = true;
            var l:URLLoader = new URLLoader();
            l.addEventListener(Event.COMPLETE, function(ev:Event):void {
                loading = false;
                readConfig(String(l.data));
                if (wanted && host != null) {
                    connect();
                }
            });
            var fail:Function = function(ev:Event):void { loading = false; };
            l.addEventListener(IOErrorEvent.IO_ERROR, fail);
            l.addEventListener(SecurityErrorEvent.SECURITY_ERROR, fail);
            try {
                l.load(new URLRequest(CONFIG));
            } catch (e:Error) {
                loading = false;
            }
        }

        private function readConfig(text:String):void {
            var rows:Array = text.split("\r").join("").split("\n");
            if (String(rows[0]) != CONFIG_MAGIC) {
                return;
            }
            var h:String = "";
            var p:int = 0;
            for (var i:int = 1; i < rows.length; i++) {
                var kv:Array = String(rows[i]).split("\t");
                if (kv.length == 2 && kv[0] == "host") {
                    h = String(kv[1]);
                } else if (kv.length == 2 && kv[0] == "port") {
                    p = int(kv[1]);
                }
            }
            if (h.length > 0 && p > 0) {
                host = h;
                port = p;
            }
        }

        private function connect():void {
            asked = false;
            inbox = "";
            lines = 0;
            since = getTimer();
            sock = new Socket();
            sock.addEventListener(Event.CONNECT, onConnect, false, 0, false);
            sock.addEventListener(ProgressEvent.SOCKET_DATA, onData, false, 0, false);
            sock.addEventListener(IOErrorEvent.IO_ERROR, onFail, false, 0, false);
            sock.addEventListener(SecurityErrorEvent.SECURITY_ERROR, onFail, false, 0, false);
            try {
                sock.connect(host, port);
            } catch (e:Error) {
                stop();
            }
        }

        private function onFail(e:Event):void {
            stop();
        }

        private function onConnect(e:Event):void {
            send("{\"call\":\"hello\",\"args\":{\"protocol\":1,\"name\":" + quote(playerName()) + "}}");
        }

        private function send(line:String):void {
            try {
                sock.writeUTFBytes(line + "\n");
                sock.flush();
            } catch (e:Error) {
                stop();
            }
        }

        // One character at a time: this client's readUTFBytes gives no more than it has, and a read may end anywhere.
        private function onData(e:ProgressEvent):void {
            while (sock != null && sock.bytesAvailable > 0) {
                var c:String = sock.readUTFBytes(1);
                if (c.length == 0) {
                    return;
                }
                if (c != "\n") {
                    inbox += c;
                    if (inbox.length > MAX_LINE) {
                        stop();
                    }
                    continue;
                }
                var line:String = inbox;
                inbox = "";
                if (++lines > MAX_LINES) {
                    stop();
                    return;
                }
                take(line);
            }
        }

        private function take(line:String):void {
            // the greeting's other events are none of ours
            if (line.indexOf("{\"event\":\"hello\"") == 0) {
                if (!asked) {
                    asked = true;
                    send("{\"call\":\"" + CALL + "\",\"args\":{}}");
                }
            } else if (line.indexOf("{\"event\":\"refused\"") == 0) {
                stop();
            } else if (asked && line.indexOf("{\"event\":\"" + CALL + "\"") == 0) {
                var pages:Array = null;
                try {
                    pages = parse(line)["data"]["pages"] as Array;
                } catch (e:Error) {
                }
                var f:Function = done;
                stop();
                if (pages != null && f != null) {
                    f(pages);
                }
            }
        }

        private function playerName():String {
            try {
                var cm:Object = getDefinitionByName("maxis.chat.manager.ChatManager")["GetChatManager"]();
                var name:String = String(cm.GetLocalPersona().m_persona);
                if (name.length > 0) {
                    return name;
                }
            } catch (e1:Error) {
            }
            try {
                var u:Object = ExternalInterface.call("MaxisChat.GetLocalUser");
                return u is String ? String(u) : String(u["m_persona"]);
            } catch (e2:Error) {
            }
            return "";
        }

        private function quote(s:String):String {
            var out:String = "\"";
            for (var i:int = 0; i < s.length; i++) {
                var c:int = s.charCodeAt(i);
                if (c >= 32 && c < 127 && c != 34 && c != 92) {
                    out += s.charAt(i);
                } else {
                    var hex:String = c.toString(16);
                    while (hex.length < 4) {
                        hex = "0" + hex;
                    }
                    out += "\\u" + hex;
                }
            }
            return out + "\"";
        }

        // -------------------------------------------------------------------
        // JSON, as much as the answer needs; anything odd throws and the answer is dropped
        // -------------------------------------------------------------------
        private var src:String = "";
        private var at:int = 0;

        public function parse(s:String):Object {
            src = s;
            at = 0;
            var v:* = value(0);
            if (at != src.length) {
                bad();
            }
            return v;
        }

        private function bad():void {
            throw new Error("json");
        }

        private function expect(c:int):void {
            if (src.charCodeAt(at++) != c) {
                bad();
            }
        }

        private function value(depth:int):* {
            if (depth > MAX_DEPTH || at >= src.length) {
                bad();
            }
            var c:int = src.charCodeAt(at);
            if (c == 34) {
                return text();
            }
            if (c == 123 || c == 91) {
                return c == 123 ? object(depth) : list(depth);
            }
            for each (var w:Array in [["true", true], ["false", false], ["null", null]]) {
                if (src.substr(at, String(w[0]).length) == w[0]) {
                    at += String(w[0]).length;
                    return w[1];
                }
            }
            var from:int = at;
            while (at < src.length && "+-.0123456789eE".indexOf(src.charAt(at)) >= 0) {
                at++;
            }
            if (at == from) {
                bad();
            }
            return Number(src.substring(from, at));
        }

        private function object(depth:int):Object {
            var o:Object = {};
            at++;
            if (src.charCodeAt(at) == 125) {
                at++;
                return o;
            }
            while (true) {
                if (src.charCodeAt(at) != 34) {
                    bad();
                }
                var k:String = text();
                expect(58);
                o[k] = value(depth + 1);
                if (src.charCodeAt(at) == 44) {
                    at++;
                    continue;
                }
                expect(125);
                return o;
            }
            return o;
        }

        private function list(depth:int):Array {
            var a:Array = [];
            at++;
            if (src.charCodeAt(at) == 93) {
                at++;
                return a;
            }
            while (true) {
                a.push(value(depth + 1));
                if (src.charCodeAt(at) == 44) {
                    at++;
                    continue;
                }
                expect(93);
                return a;
            }
            return a;
        }

        private function text():String {
            var out:String = "";
            at++;
            while (at < src.length) {
                var ch:String = src.charAt(at++);
                if (ch == "\"") {
                    return out;
                }
                if (ch != "\\") {
                    out += ch;
                    continue;
                }
                var e:String = src.charAt(at++);
                if (e == "u") {
                    out += String.fromCharCode(parseInt(src.substr(at, 4), 16));
                    at += 4;
                } else {
                    var i:int = "\"\\/bfnrt".indexOf(e);
                    if (i < 0 || e.length == 0) {
                        bad();
                    }
                    out += "\"\\/\b\f\n\r\t".charAt(i);
                }
            }
            bad();
            return out;
        }
    }
}

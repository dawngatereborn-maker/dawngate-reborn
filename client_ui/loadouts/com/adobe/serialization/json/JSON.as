// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 the OpenDawngateServer contributors.
//
// ServerChannel reads and writes its lines with the game's JSON class, which it looks up by name. Perks.gfx, the
// Loadouts screen's movie, doesn't have that class (LoadoutSync), so LoadoutGuides brings this one under the same name:
// encode and decode, as much as the channel uses. Where a movie around ours has the game's own, that one is found first,
// and it does the same. Only LoadoutGuides is compiled with it.
//
// What is decoded comes from a server, so anything odd throws, and ServerChannel drops the line. No regular expressions
// (Str.as says why).
package com.adobe.serialization.json {
    public class JSON {
        private static const MAX_DEPTH:int = 32;
        private static const NUMBER:String = "+-.0123456789eE";

        private static var src:String = "";
        private static var at:int = 0;

        public static function encode(v:Object):String {
            return write(v, 0);
        }

        public static function decode(s:String, strict:Boolean = true):* {
            src = s;
            at = 0;
            var v:* = value(0);
            skip();
            if (at != src.length) {
                bad();
            }
            src = "";
            return v;
        }

        // ---- writing ----

        private static function write(v:*, depth:int):String {
            if (v == null || depth > MAX_DEPTH) {
                return "null";
            }
            if (v is String) {
                return quote(v as String);
            }
            if (v is Boolean) {
                return v ? "true" : "false";
            }
            if (v is Number) {
                return isFinite(v) ? String(v) : "null";
            }
            var parts:Array = [];
            if (v is Array) {
                for (var i:int = 0; i < v.length; i++) {
                    parts.push(write(v[i], depth + 1));
                }
                return "[" + parts.join(",") + "]";
            }
            for (var k:String in v) {
                if (!(v[k] is Function)) {
                    parts.push(quote(k) + ":" + write(v[k], depth + 1));
                }
            }
            return "{" + parts.join(",") + "}";
        }

        private static function quote(s:String):String {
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

        // ---- reading ----

        private static function bad():void {
            throw new Error("json");
        }

        private static function skip():void {
            while (at < src.length && src.charCodeAt(at) <= 32) {
                at++;
            }
        }

        private static function value(depth:int):* {
            skip();
            if (depth > MAX_DEPTH || at >= src.length) {
                bad();
            }
            var c:int = src.charCodeAt(at);
            if (c == 34) {
                return text();
            }
            if (c == 123) {
                return object(depth);
            }
            if (c == 91) {
                return list(depth);
            }
            if (c == 116 && src.substr(at, 4) == "true") {
                at += 4;
                return true;
            }
            if (c == 102 && src.substr(at, 5) == "false") {
                at += 5;
                return false;
            }
            if (c == 110 && src.substr(at, 4) == "null") {
                at += 4;
                return null;
            }
            var from:int = at;
            while (at < src.length && NUMBER.indexOf(src.charAt(at)) >= 0) {
                at++;
            }
            var n:Number = at == from ? NaN : Number(src.substring(from, at));
            if (isNaN(n)) {
                bad();
            }
            return n;
        }

        // after a value in an object or a list: true for a comma, false for the end
        private static function more(end:int):Boolean {
            skip();
            var c:int = at < src.length ? src.charCodeAt(at++) : 0;
            if (c != 44 && c != end) {
                bad();
            }
            return c == 44;
        }

        private static function object(depth:int):Object {
            var o:Object = {};
            at++;
            skip();
            if (at < src.length && src.charCodeAt(at) == 125) {
                at++;
                return o;
            }
            do {
                skip();
                if (at >= src.length || src.charCodeAt(at) != 34) {
                    bad();
                }
                var k:String = text();
                skip();
                if (at >= src.length || src.charCodeAt(at++) != 58) {
                    bad();
                }
                o[k] = value(depth + 1);
            } while (more(125));
            return o;
        }

        private static function list(depth:int):Array {
            var a:Array = [];
            at++;
            skip();
            if (at < src.length && src.charCodeAt(at) == 93) {
                at++;
                return a;
            }
            do {
                a.push(value(depth + 1));
            } while (more(93));
            return a;
        }

        private static function text():String {
            var out:String = "";
            at++;
            while (at < src.length) {
                // the run up to the next quote or backslash in one piece
                var q:int = src.indexOf("\"", at);
                if (q < 0) {
                    bad();
                }
                var b:int = src.indexOf("\\", at);
                if (b < 0 || b > q) {
                    out += src.substring(at, q);
                    at = q + 1;
                    return out;
                }
                out += src.substring(at, b);
                var e:String = src.charAt(b + 1);
                at = b + 2;
                if (e == "u") {
                    var n:Number = parseInt(src.substr(at, 4), 16);
                    if (isNaN(n)) {
                        bad();
                    }
                    out += String.fromCharCode(n);
                    at += 4;
                } else {
                    var i:int = e == "" ? -1 : "\"\\/bfnrt".indexOf(e);
                    if (i < 0) {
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

  // ==== A match (match.js): the server puts this file into history.html and profile.html, so a match looks the same wherever
  // it opens. It takes from the page: list, make, clearNode, link, clock, num, load, picOf(seat), portrait(seat, size, level,
  // large), seatName, itemIcon(item, size, slot, seat), tipOn(node, item, box, row), tipText(node, text), tipRole(node, seat), ownName(), nameLink(div, seat), faceLink(node,
  // seat), renderMatch (draws the open tab anew), SEP, FACE and WIDE (a portrait's size, the page's width) and M (tab, seat, metric: what is chosen; lead: the page's own graph).

  // ---- The stats catalogue's labels (the match host's seat lines, gms/core/stats) ------------------------
  // A key not listed here is shown under Other stats with its own name; a later key needs only its label here.
  var LABELS = {
    kills: "Kills", deaths: "Deaths", assists: "Assists", creeps: "Creeps killed", gold: "Vim", level: "Level",
    damageDealt: "Damage dealt", damageDealtPhysical: "Physical", damageDealtMagical: "Magical", damageDealtTrue: "True damage",
    damageOverload: "From spell overload", largestHit: "Largest hit", overkill: "Overkill",
    damageToShapers: "To shapers", damageToMinions: "To minions", damageToJungle: "To jungle creatures",
    damageToObjectives: "To buff creatures and the parasite", damageToStructures: "To structures", damageToGuardian: "To the Guardian",
    damageToWells: "To wells", damageToWorkers: "To workers", damageToPets: "To pets",
    damageTaken: "Damage taken", damageTakenPhysical: "Physical", damageTakenMagical: "Magical", damageTakenTrue: "True damage",
    damageTakenFromShapers: "From shapers", damageTakenFromNpcs: "From creatures and structures",
    damageAbsorbed: "Absorbed by shields", shieldingDone: "Shields given (absorbed)",
    killsShapers: "Shapers killed", killsMinions: "Minions killed", killsJungle: "Jungle creatures killed",
    killsObjectives: "Buff creatures and parasites killed", killsStructures: "Structures destroyed", killsGuardian: "Guardian kills",
    killsWells: "Wells destroyed", killsWorkers: "Workers killed", killsPets: "Pets killed",
    timeDeadMs: "Time dead", wellsCaptured: "Wells captured",
    goldTotal: "Vim earned", goldStart: "Starting vim", goldPassive: "Passive income", goldFromMinion: "From minions",
    goldFromJungle: "From the jungle", goldFromObjective: "From objectives", goldFromTower: "From towers",
    goldFromPlayerKill: "From kills", goldFromAssist: "From assists", goldFromWorkers: "From workers",
    goldFromWellPassive: "From wells (over time)", goldFromWellBounty: "From well bounties", goldRole: "From the role",
    goldCheat: "From cheats", goldUnknown: "From other sources",
    xpTotal: "Experience earned", xpPassive: "Passive", xpFromMinion: "From minions", xpFromJungle: "From the jungle",
    xpFromObjective: "From objectives", xpFromTower: "From towers", xpFromPlayerKill: "From kills", xpFromAssist: "From assists",
    xpFromWorkers: "From workers", xpRole: "From the role", xpCheat: "From cheats", xpUnknown: "From other sources",
    goldRoleGladiatorLastHit: "Gladiator: last-hit vim", goldRoleGladiatorStored: "Gladiator: stored minions paid",
    goldRoleTacticianProximity: "Tactician: proximity vim", goldRoleTacticianHarass: "Tactician: harass vim",
    goldRolePredatorKill: "Predator: kill vim", goldRolePredatorAssist: "Predator: assist vim",
    goldRolePredatorWorkers: "Predator: worker vim", xpRolePredator: "Predator: extra experience",
    goldRoleHunterProc: "Hunter: vim procs", damageRoleHunterBonus: "Hunter: extra damage to creeps",
    healRoleHunter: "Hunter: heal on creep kills", goldRoleOther: "Other role vim",
    healingDone: "Healing done", healingSelf: "On self", healingAllies: "On allied shapers", healingOther: "On other allies",
    healingReceived: "Healing received", lifeDrain: "From life drain", overheal: "Overhealing",
    ccCausedMs: "Crowd control caused", ccEnduredMs: "Crowd control endured",
    wardsPlaced: "Wards placed",
    bestStreak: "Best kill streak", doubleKills: "Double kills", tripleKills: "Triple kills", tetraKills: "Tetra kills",
    omniKills: "Omni kills"
  };
  // Keys that are no row anywhere: playerFinish's that the page shows otherwise or that mean nothing to a player, and
  // the dropped ward keys (a ward can't be hit or killed in this build, so they were always 0; the host no longer
  // sends them, an older stored match may still hold them). A key the host sends is either labelled above or listed
  // here (TestHistoryPage checks it).
  var HIDDEN = {
    won: 1,             // the head's VICTORY/DEFEAT, the list's result
    team: 1,            // the scoreboard per team, the column colours
    durationMs: 1,      // the match's length in the head (durationSec)
    noun: 1,            // the shaper's asset id: its name is the seat's shaper
    role: 1,            // 1 + the role enum: the seat's roleName
    purchasesDropped: 1, // the purchases past the stored 150: a note on the Items tab
    damageToWards: 1,   // dropped: always 0
    killsWards: 1,      // dropped: always 0
    wardsDestroyed: 1   // dropped: always 0
  };
  // Crowd-control kinds (ccCaused<Kind>Ms, ccEndured<Kind>Ms).
  var CC_KINDS = { Stun: "Stuns and knock-ups", Root: "Roots", Slow: "Slows", Fear: "Fears", Silence: "Silences",
                   Knockback: "Knockbacks", Pin: "Pins", Suppression: "Suppressions" };
  var CC_ORDER = ["Stun", "Root", "Slow", "Fear", "Silence", "Knockback", "Pin", "Suppression"];
  // The list's own keys (a bot's playerFinish keys): shown in the scoreboard, never under Other stats.
  var BASIC = { kills: 1, deaths: 1, assists: 1, creeps: 1, gold: 1, level: 1 };
  // The scoreboard's own columns beyond the list's (renderOverview).
  var OVERVIEW_KEYS = ["damageDealt", "damageTaken", "healingDone", "timeDeadMs"];
  var OVERVIEW = { damageDealt: 1, damageTaken: 1, healingDone: 1, timeDeadMs: 1 };

  // The tabs and their groups. A group lists its keys in order (sub: shown indented as a part of the row above),
  // and takes any further key that starts with one of its prefixes (a target kind added later, say).
  var TABS = [
    { id: "overview", name: "Overview", wide: 11.7, groups: [   // below the scoreboards, only when some seat has a key
      { title: "Kill streaks", keys: ["bestStreak", "doubleKills", "tripleKills", "tetraKills", "omniKills"] } ] },
    { id: "items", name: "Items", wide: 8.7 },   // a seat's items at the end and its purchases (renderItems)
    { id: "damage", name: "Damage", wide: 9.9, groups: [
      { title: "Damage dealt", keys: ["damageDealt", "+damageDealtPhysical", "+damageDealtMagical", "+damageDealtTrue",
        "+damageOverload", "largestHit", "overkill"], prefixes: ["damageDealt"] },
      { title: "Damage dealt by target", keys: ["damageToShapers", "damageToMinions", "damageToJungle", "damageToObjectives",
        "damageToStructures", "damageToGuardian", "damageToWells", "damageToWorkers", "damageToPets"],
        prefixes: ["damageTo"] },
      { title: "Damage taken", keys: ["damageTaken", "+damageTakenPhysical", "+damageTakenMagical", "+damageTakenTrue",
        "damageTakenFromShapers", "damageTakenFromNpcs", "damageAbsorbed"], prefixes: ["damageTaken"] },
      { title: "Damage by source", sources: "damage" } ] },
    { id: "healing", name: "Healing", wide: 9.9, groups: [
      { title: "Healing", keys: ["healingDone", "+healingSelf", "+healingAllies", "+healingOther", "+lifeDrain", "overheal",
        "healingReceived", "shieldingDone"], prefixes: ["healing"] },
      { title: "Healing by source", sources: "heal" } ] },
    { id: "gold", name: "Vim & XP", wide: 10.7, groups: [
      { title: "Vim", keys: ["goldTotal", "+goldStart", "+goldPassive", "+goldFromMinion", "+goldFromJungle", "+goldFromObjective",
        "+goldFromTower", "+goldFromPlayerKill", "+goldFromAssist", "+goldFromWorkers", "+goldFromWellPassive",
        "+goldFromWellBounty", "+goldRole", "+goldCheat", "+goldUnknown"], prefixes: ["goldFrom"] },
      { title: "Role bonuses", keys: ["goldRoleGladiatorLastHit", "goldRoleGladiatorStored", "goldRoleTacticianProximity",
        "goldRoleTacticianHarass", "goldRolePredatorKill", "goldRolePredatorAssist", "goldRolePredatorWorkers",
        "xpRolePredator", "goldRoleHunterProc", "damageRoleHunterBonus", "healRoleHunter", "goldRoleOther"],
        prefixes: ["goldRole", "xpRole", "damageRole", "healRole"] },
      { title: "Experience", keys: ["xpTotal", "+xpPassive", "+xpFromMinion", "+xpFromJungle", "+xpFromObjective", "+xpFromTower",
        "+xpFromPlayerKill", "+xpFromAssist", "+xpFromWorkers", "+xpRole", "+xpCheat", "+xpUnknown"], prefixes: ["xpFrom"] } ] },
    { id: "cc", name: "Crowd control", wide: 13.9, groups: [
      { title: "Crowd control caused", cc: "ccCaused" },
      { title: "Crowd control endured", cc: "ccEndured" } ] },
    { id: "vision", name: "Vision & objectives", wide: 18.7, groups: [
      { title: "Vision", keys: ["wardsPlaced"] },
      { title: "Objectives", keys: ["wellsCaptured", "killsStructures", "killsGuardian", "killsObjectives", "killsWells"] },
      { title: "Creeps", keys: ["killsMinions", "killsJungle", "killsWorkers", "killsPets", "killsShapers"], prefixes: ["kills"] },
      { title: "Team objectives", teamEvents: true } ] },
    { id: "timeline", name: "Timeline", wide: 13.1 }
  ];
  var ROLE_WORDS = ["", "Gladiator", "Tactician", "Hunter", "Predator"];
  var SOURCE_KINDS = { basic: "basic attack", ability: "ability", item: "item", spell: "battle spell", perk: "spirit stone",
                       role: "role", other: "other" };

  // A stat's value as text: a time (a key ending in Ms) in seconds or minutes, everything else a whole number.
  function statText(key, v) {
    if (/Ms$/.test(key)) {
      var s = v / 1000;
      return s >= 60 ? clock(s) : (Math.round(s * 10) / 10) + " s";
    }
    return num(v);
  }

  // "damageToSomething" -> "damage To Something" for a key without a label.
  function keyWords(key) {
    return key.replace(/([a-z0-9])([A-Z])/g, "$1 $2").replace(/^./, function (c) { return c.toUpperCase(); });
  }

  function labelOf(key) {
    if (LABELS[key]) { return LABELS[key]; }
    var m = /^cc(Caused|Endured)([A-Za-z]+)Ms$/.exec(key);
    if (m) { return CC_KINDS[m[2]] || keyWords(m[2]); }
    return keyWords(key);
  }

  function shaperOf(s) { return s.shaper || (s.bot ? "Bot" : "?"); }

  function mySeat(m) {
    var ss = list(m.seats);
    for (var i = 0; i < ss.length; i++) { if (ss[i].you) { return ss[i]; } }
    return null;
  }

  // The seats in table order: the own team (else team 1), then the other, each by seat.
  function ordered(m) {
    var ss = list(m.seats).slice(0);
    ss.sort(function (a, b) { return a.team != b.team ? side(m, a.team) - side(m, b.team) : a.seat - b.seat; });
    return ss;
  }

  function reasonText(r) {
    if (r == "guardian") { return "the Guardian fell"; }
    if (r == "surrender") { return "surrender"; }
    if (r == "left") { return "its players left"; }
    if (r == "kills") { return "the kill race"; }
    if (r == "bindings") { return "the Binding race"; }
    if (r == "time") { return "the lead when time ran out"; }
    if (r == "suddenDeath") { return "sudden death"; }
    return r || "";
  }

  // A map's own victory (a kill race, a time limit, sudden death): the teams' kills, every seat's (bots too, the map
  // rule's measure), the winner's first: "20-17".
  var DASH = String.fromCharCode(8211); // an en dash, kept out of the ASCII source
  function killScore(m) {
    var k = [0, 0], ss = list(m.seats);
    for (var i = 0; i < ss.length; i++) {
      if (ss[i].team == 1 || ss[i].team == 2) { k[ss[i].team - 1] += ss[i].kills || 0; }
    }
    return m.winner == 2 ? k[1] + DASH + k[0] : k[0] + DASH + k[1];
  }

  // A Binding race's score (the teams' destructions of enemy Bindings), the winner's first: "3-1"; "" without one.
  function bindScore(m) {
    var b = m.bindings;
    if (!b || b.length != 2) { return ""; }
    return m.winner == 2 ? b[1] + DASH + b[0] : b[0] + DASH + b[1];
  }

  // How the winner won: "Team 1 won (the Guardian fell)", and for a map's own victory "Team 1 won the kill race 20-17",
  // "Team 1 won the Binding race 3-1", "Team 1 won on time 12-9" ("on time with more Bindings 2-1" when they decided),
  // "Team 1 won in sudden death"; to one of its players "Your team won ...".
  function winText(m) {
    var t = teamName(m, m.winner) + " won", b = bindScore(m);
    if (m.reason == "kills") { return t + " the kill race " + killScore(m); }
    if (m.reason == "bindings") { return t + " the Binding race" + (b ? " " + b : ""); }
    if (m.reason == "time" && b && m.bindings[0] != m.bindings[1]) { return t + " on time with more Bindings " + b; }
    if (m.reason == "time") { return t + " on time " + killScore(m); }
    if (m.reason == "suddenDeath") { return t + " in sudden death"; }
    var why = reasonText(m.reason);
    return t + (why ? " (" + why + ")" : "");
  }

  // The map's own rules the match played, as a badge ("Race 20, Lv 6", and "unrated" when its victory kept a game
  // unrated that would otherwise rate); null for none.
  function mapBadge(m) {
    if (!m.mapRules) { return null; }
    return make("span", "tag", m.mapRules + (m.mapUnrated ? SEP + "unrated" : ""));
  }

  // The player's own team comes first and is blue; of a match they weren't in, team 1.
  function ownTeam(m) { var me = mySeat(m); return me ? me.team : 1; }
  function side(m, team) { return team == ownTeam(m) ? 1 : 2; }
  function teamName(m, team) { return !mySeat(m) ? "Team " + team : side(m, team) == 1 ? ownName() : "Enemy team"; }

  // How it ended, in a few words (the whole sentence is in the last line, matchMore).
  function endText(m) {
    var b = bindScore(m);
    if (m.reason == "guardian") { return "Guardian destroyed"; }
    if (m.reason == "surrender") { return "Surrender"; }
    if (m.reason == "left") { return "Players left"; }
    if (m.reason == "kills") { return "Kill race " + killScore(m); }
    if (m.reason == "bindings") { return "Binding race" + (b ? " " + b : ""); }
    if (m.reason == "time") { return "Time ran out"; }
    return m.reason == "suddenDeath" ? "Sudden death" : "";
  }

  // The tabs as a table over the whole width; fn(id) opens one.
  function tabRow(tabs, chosen, fn) {
    var t = make("table", "mtabs"), tr = make("tr", ""), td;
    for (var i = 0; i < tabs.length; i++) {
      if (i) { tr.appendChild(make("td", "gap")); }
      td = make("td", "");
      td.style.width = tabs[i].wide + "%";
      td.appendChild(link(tabs[i].name, tabs[i].id == chosen ? "on" : "", (function (id) { return function () { fn(id); }; })(tabs[i].id)));
      tr.appendChild(td);
    }
    t.appendChild(make("tbody", "")).appendChild(tr);
    return t;
  }

  // The header: h a div, s the player's seat (null: none), links its buttons [[text, fn]].
  function matchHead(h, m, s, title, tone, when, links) {
    var k = [0, 0, 0], ss = list(m.seats), own = ownTeam(m), i, x, ch = s ? s.change : null; // what the match did to the player's rating; left out when not rated
    h = blankHead(h, title, when, links);
    h.className = "mh" + (tone == "win" || tone == "loss" ? " " + tone : "") + (s ? "" : " plain");
    h.ti.className = "ti head m " + tone;
    figure(h.fig, s);
    if (s) { h.insertBefore(portrait(s, h.face || 56, 0, true), h.ti); }
    if (typeof ch == "number") {
      h.ti.appendChild(make("span", "gained" + (ch > 0 ? " up" : ch < 0 ? " down" : ""), (ch > 0 ? "+" : ch < 0 ? String.fromCharCode(8722) : "") + Math.abs(ch) + " rating"));
    }
    for (i = 0; i < ss.length; i++) { if (ss[i].team == 1 || ss[i].team == 2) { k[ss[i].team] += ss[i].kills || 0; } }
    x = make("div", "sc head m");
    x.appendChild(make("span", "t1", k[own]));
    x.appendChild(document.createTextNode(" : "));
    x.appendChild(make("span", "t2", k[3 - own]));
    h.insertBefore(x, h.nav);
  }
  function blankHead(h, title, words, links) {
    var i, x;
    clearNode(h).className = "mh plain";
    h.fig = h.appendChild(make("div", "fig"));
    h.appendChild(make("div", "shade"));
    h.appendChild(make("div", "edge"));
    h.ti = h.appendChild(make("div", "ti head m", title));
    x = h.appendChild(make("div", "wo"));
    for (i = 0; i < words.length; i++) { if (words[i]) { x.appendChild(make("span", "", words[i])); } }
    h.nav = h.appendChild(make("div", "nav"));
    for (i = 0; i < links.length; i++) { h.nav.appendChild(link(links[i][0], "btn", links[i][1])); }
    return h;
  }
  // The Shaper's wide picture from its head on; without one the portrait, as wide as the place.
  function figure(f, s) {
    var p = s ? picOf(s) : "", i;
    if (!p) { return; }
    i = make("img", "");
    i.style.cssText = "left:-290px;top:" + (f.parentNode.face ? -86 : -81) + "px;width:810px";
    i.onerror = function () {
      i.style.cssText = "left:0;top:-110px;width:520px";
      load(i, "profileart/shaper_" + p + "_l.png");
    };
    i.src = "profileart/wide_" + p + ".png";
    f.appendChild(i);
  }

  // The last line: what the header has no room for.
  function matchMore(line, m, when) {
    var why = reasonText(m.reason), badge = mapBadge(m);
    line.className = "more2";
    line.appendChild(document.createTextNode((m.kindName || m.kind) + (m.rules ? " (Rules: " + m.rules + ")" : "") + SEP + m.map + SEP + when +
      (m.winner ? SEP + winText(m) : why ? SEP + why : "")));
    if (badge) { line.appendChild(badge); }
  }

  // The open tab's contents.
  function renderTab(body, m) {
    var tab = TABS[0], i;
    for (i = 0; i < TABS.length; i++) { if (TABS[i].id == M.tab) { tab = TABS[i]; } }
    M.tab = tab.id;
    if (tab.id == "overview") {
      renderOverview(body, m);
    } else if (tab.id == "items") {
      renderItems(body, m);
    } else if (tab.id == "timeline") {
      renderTimeline(body, m);
    } else {
      for (i = 0; i < tab.groups.length; i++) { renderGroup(body, m, tab.groups[i]); }
    }
  }

  function section(parent, title, more) {
    var s = make("div", "sect panel"), h;
    if (title) {
      h = make("div", "strip", title);
      if (more) { h.appendChild(make("span", "more", more)); }
      s.appendChild(h);
    }
    parent.appendChild(s);
    return s;
  }

  function noneBox(parent, text) {
    parent.appendChild(make("div", "none", text || "Not recorded for this match."));
  }

  function has(s, key) { return s.stats && typeof s.stats[key] == "number"; }

  function anyHas(m, key) {
    var ss = list(m.seats);
    for (var i = 0; i < ss.length; i++) { if (has(ss[i], key)) { return true; } }
    return false;
  }

  // Every key some seat of the match carries.
  function allKeys(m) {
    var seen = {}, keys = [], ss = list(m.seats);
    for (var i = 0; i < ss.length; i++) {
      for (var k in ss[i].stats) {
        if (ss[i].stats.hasOwnProperty(k) && !seen[k]) { seen[k] = 1; keys.push(k); }
      }
    }
    keys.sort();
    return keys;
  }

  // Is the key shown by some tab's group? (Else it goes under Other stats.)
  function knownKey(key) {
    if (BASIC[key] || OVERVIEW[key] || HIDDEN[key] || /^cc(Caused|Endured)/.test(key)) { return true; }
    for (var t = 0; t < TABS.length; t++) {
      var gs = list(TABS[t].groups);
      for (var g = 0; g < gs.length; g++) {
        var ks = list(gs[g].keys), ps = list(gs[g].prefixes);
        for (var i = 0; i < ks.length; i++) { if (ks[i].replace("+", "") == key) { return true; } }
        for (var p = 0; p < ps.length; p++) { if (key.indexOf(ps[p]) == 0) { return true; } }
      }
    }
    return false;
  }

  // The rows of a group: its keys that some seat carries, then any other key with one of its prefixes.
  function groupRows(m, group) {
    var rows = [], used = {}, ks = list(group.keys), keys = allKeys(m), i;
    for (i = 0; i < ks.length; i++) {
      var sub = ks[i].charAt(0) == "+", key = sub ? ks[i].substring(1) : ks[i];
      used[key] = 1;
      if (anyHas(m, key)) { rows.push({ key: key, sub: sub }); }
    }
    var ps = list(group.prefixes);
    for (i = 0; i < keys.length; i++) {
      if (used[keys[i]] || BASIC[keys[i]] || HIDDEN[keys[i]]) { continue; }
      for (var p = 0; p < ps.length; p++) {
        if (keys[i].indexOf(ps[p]) == 0 && keys[i] != ps[p] && !claimedElsewhere(keys[i], group)) {
          rows.push({ key: keys[i], sub: false });
          break;
        }
      }
    }
    return rows;
  }

  // A key listed by name in another group belongs there, not to this group's prefixes.
  function claimedElsewhere(key, group) {
    for (var t = 0; t < TABS.length; t++) {
      var gs = list(TABS[t].groups);
      for (var g = 0; g < gs.length; g++) {
        if (gs[g] == group) { continue; }
        var ks = list(gs[g].keys);
        for (var i = 0; i < ks.length; i++) { if (ks[i].replace("+", "") == key) { return true; } }
      }
    }
    return false;
  }

  function renderGroup(parent, m, group) {
    if (group.sources) { renderSources(parent, m, group); return; }
    if (group.teamEvents) { renderTeamEvents(parent, m, group.title); return; }
    var rows;
    if (group.cc) {
      rows = [];
      if (anyHas(m, group.cc + "Ms")) { rows.push({ key: group.cc + "Ms", sub: false }); }
      for (var i = 0; i < CC_ORDER.length; i++) {
        var k = group.cc + CC_ORDER[i] + "Ms";
        if (anyHas(m, k)) { rows.push({ key: k, sub: true }); }
      }
      var keys = allKeys(m);
      for (var j = 0; j < keys.length; j++) {
        var mm = new RegExp("^" + group.cc + "([A-Za-z]+)Ms$").exec(keys[j]);
        if (mm && !CC_KINDS[mm[1]]) { rows.push({ key: keys[j], sub: true }); }
      }
    } else {
      rows = groupRows(m, group);
    }
    if (!rows.length) { noneBox(section(parent, group.title)); return; }
    section(parent).appendChild(grid(m, rows, group.title, group.cc ? "in seconds, after tenacity" : ""));
  }

  // A player over a column: the portrait, the name in the team's colour.
  function seatHead(m, s, tag) {
    var b = make(tag, (s.you ? "mine" : ""));
    b.appendChild(portrait(s, 31));
    b.appendChild(make("div", "n t" + side(m, s.team), seatName(s)));
    return b;
  }

  // A table with a row per stat and a column per seat (the own team first); the row's best value stands out.
  function grid(m, rows, title, note) {
    var ss = ordered(m), t = make("table", "grid"), cg = make("colgroup", ""), i;
    var c0 = make("col", "");
    c0.style.width = 236 + "px";
    cg.appendChild(c0);
    for (i = 0; i < ss.length; i++) { cg.appendChild(make("col", "")); }
    t.appendChild(cg);
    function cls(i) { return (ss[i].you ? " mine" : "") + (i && ss[i].team != ss[i - 1].team ? " next" : ""); }
    var hr = make("tr", ""), lab = make("th", "lab", title);
    if (note) { lab.appendChild(make("span", "sub", note)); }
    hr.appendChild(lab);
    for (i = 0; i < ss.length; i++) {
      var th = seatHead(m, ss[i], "th");
      th.className = cls(i);
      hr.appendChild(th);
    }
    var thead = make("thead", "");
    thead.appendChild(hr);
    t.appendChild(thead);
    var tb = make("tbody", "");
    for (var r = 0; r < rows.length; r++) {
      var key = rows[r].key, tr = make("tr", ""), best = null;
      tr.appendChild(make("td", rows[r].sub ? "lab sub" : "lab", labelOf(key)));
      for (i = 0; i < ss.length; i++) {
        if (has(ss[i], key) && (best == null || ss[i].stats[key] > best)) { best = ss[i].stats[key]; }
      }
      for (i = 0; i < ss.length; i++) {
        var v = has(ss[i], key) ? ss[i].stats[key] : null;
        tr.appendChild(make("td", (v == null ? "dash" : v == best && v > 0 ? "best" : "") + cls(i), v == null ? "-" : statText(key, v)));
      }
      tb.appendChild(tr);
    }
    t.appendChild(tb);
    return t;
  }

  // The players to choose from: the whole match's columns, the chosen one marked.
  function seatPicker(parent, m, seats, pick) {
    var t = make("table", ""), tr = make("tr", "");
    t.id = "seatPick";
    for (var i = 0; i < seats.length; i++) {
      var td = seatHead(m, seats[i], "td");
      td.className = seats[i] == pick ? "on" : "";
      td.onclick = (function (seat) { return function () { M.seat = seat; renderMatch(); }; })(seats[i].seat);
      tr.appendChild(td);
    }
    t.appendChild(make("tbody", "")).appendChild(tr);
    parent.appendChild(t);
  }

  // The start of a player's line: the portrait with the level, the name, the Shaper.
  function seatCell(p) {
    var td = make("td", "name"), b = make("div", "seat"), sh = make("div", "s", shaperOf(p) + (p.roleName && !(p.role > 0) ? SEP + p.roleName : ""));
    b.appendChild(faceLink(portrait(p, FACE, p.level), p));
    if (p.bot && seatName(p) != "Bot") { sh.appendChild(make("span", "tag", "bot")); }
    if (p.left) { sh.appendChild(make("span", "tag", "left")); }
    b.appendChild(nameLink(make("div", "n", seatName(p)), p));
    b.appendChild(sh);
    td.appendChild(b);
    return td;
  }

  // ---- Overview: the scoreboard and the stats no tab shows -----------------------------------------------
  var HEAD_TIPS = ["Kills, deaths and assists", "Minions and jungle creatures killed", "Earned, to buy items with", "All damage dealt: the Damage tab says to whom",
    "All damage taken", "To self and others", "Time spent dead"];
  function renderOverview(parent, m) {
    var extra = OVERVIEW_KEYS;
    var extraHead = ["Damage", "Taken", "Healing", "Time dead"];
    var shown = [], all = ordered(m), own = ownTeam(m);
    for (var e = 0; e < extra.length; e++) { if (anyHas(m, extra[e])) { shown.push(e); } }
    var most = {}, tops = [extra[0], extra[2]];   // the most damage and healing of the match stands out
    for (var q = 0; q < tops.length; q++) {
      most[tops[q]] = 0;
      for (var r = 0; r < all.length; r++) { if (has(all[r], tops[q])) { most[tops[q]] = Math.max(most[tops[q]], all[r].stats[tops[q]]); } }
    }
    var withItems = anySeatItems(m);   // the items' column: only for a match that recorded inventories
    for (var n = 0; n < 2; n++) {
      var team = n ? 3 - own : own, ss = [], i;
      for (i = 0; i < all.length; i++) { if (all[i].team == team) { ss.push(all[i]); } }
      if (!ss.length) { continue; }
      var t = make("table", "score"), cg = make("colgroup", "");
      var widths = [withItems ? 0 : 192, 50, withItems ? itemsCellWidth() : 0].concat( [92, 48, 66]);
      for (i = 0; i < widths.length + shown.length; i++) {
        var c = make("col", ""), w = i < widths.length ? widths[i] : 81;
        if (w) { c.style.width = w + "px"; }   // the name takes the rest, without items the place they would have
        cg.appendChild(c);
      }
      t.appendChild(cg);
      var hr = make("tr", "top" + (n + 1)), heads = ["K / D / A", "CS", "Vim"];
      var th = make("th", "team t" + (n + 1), teamName(m, team));
      th.colSpan = 3;
      hr.appendChild(th);
      for (i = 0; i < heads.length; i++) { hr.appendChild(tipText(make("th", "", heads[i]), HEAD_TIPS[i])); }
      for (i = 0; i < shown.length; i++) { hr.appendChild(tipText(make("th", "", extraHead[shown[i]]), HEAD_TIPS[3 + shown[i]])); }
      var thead = make("thead", "");
      thead.appendChild(hr);
      t.appendChild(thead);
      var tb = make("tbody", "");
      for (i = 0; i < ss.length; i++) {
        var p = ss[i], tr = make("tr", p.you ? "mine" : "");
        tr.appendChild(seatCell(p));
        var rt = make("td", "");
        if (p.role > 0 && p.role < ROLE_WORDS.length) { rt.appendChild(tipRole(load(make("img", "role"), "profileart/role_" + Math.floor(p.role) + ".png"), p)); }
        tr.appendChild(rt);
        tr.appendChild(withItems ? itemsCell(p) : make("td", ""));
        tr.appendChild(make("td", "kda", p.kills + " / " + p.deaths + " / " + p.assists));
        tr.appendChild(make("td", "pay", num(p.cs)));
        tr.appendChild(make("td", "pay", num(p.gold)));
        for (var x = 0; x < shown.length; x++) {
          var key = extra[shown[x]];
          tr.appendChild(has(p, key) ? make("td", p.stats[key] > 0 && p.stats[key] == most[key] ? "best" : "", /Ms$/.test(key) ? clock(p.stats[key] / 1000) : statText(key, p.stats[key])) : make("td", "dash", "-"));
        }
        tb.appendChild(tr);
      }
      t.appendChild(tb);
      section(parent).appendChild(t);
    }
    if (!shown.length) {
      parent.appendChild(make("div", "none", "Damage, healing and the other detailed stats were not recorded for this match."));
    }
    var gs = TABS[0].groups;   // the overview's own groups: a section only when some seat has one of its keys
    for (var g = 0; g < gs.length; g++) {
      var rows = groupRows(m, gs[g]);
      if (rows.length) { section(parent).appendChild(grid(m, rows, gs[g].title)); }
    }
    var other = [], keys = allKeys(m);
    for (var j = 0; j < keys.length; j++) { if (!knownKey(keys[j])) { other.push({ key: keys[j], sub: false }); } }
    if (other.length) {
      section(parent).appendChild(grid(m, other, "Other stats"));
    }
  }

  // ---- Items: the inventory at the end and the purchases ------------------------------------------------------
  // game.json gives a seat items = [{slot, id, name, icon}] (the non-empty slots: 0-5 items, 6-8 battle spells, 9-10
  // consumables) and purchases = [{ms, kind, id, name, icon}] in match order (kind buy, sell or undo: a sale that
  // undid the last purchase); both absent for a match from before they were recorded. icon is the item's name; its
  // picture is the server's itemicons/<icon>.png, used only when that path is a plain file name there.
  function iconSize() { return 24; }
  var SLOTS = 11, ITEM_SLOTS = 6, SPELL_SLOTS = 3;
  var BUY_KINDS = { buy: "", sell: "Sold", undo: "Undone (refunded)" };

  // A seat's slots 0-10: the item in each, or null.
  function seatSlots(s) {
    var slots = [], xs = list(s.items), i;
    for (i = 0; i < SLOTS; i++) { slots.push(null); }
    for (i = 0; i < xs.length; i++) {
      var k = xs[i] ? xs[i].slot : -1;
      if (typeof k == "number" && k >= 0 && k < SLOTS && k == Math.floor(k)) { slots[k] = xs[i]; }
    }
    return slots;
  }

  function anySeatItems(m) {
    var ss = list(m.seats);
    for (var i = 0; i < ss.length; i++) { if (list(ss[i].items).length) { return true; } }
    return false;
  }

  function seatHasItemData(s) { return list(s.items).length > 0 || list(s.purchases).length > 0 || has(s, "purchasesDropped"); }

  // The scoreboard's cell: the six item slots, then the three battle spells (as the game's own scoreboard).
  function itemsCellWidth() { return (ITEM_SLOTS + SPELL_SLOTS) * (iconSize() + 3) + 10 + 16; }

  function itemsCell(s) {
    var td = make("td", "items"), slots = seatSlots(s), sz = iconSize();
    for (var i = 0; i < ITEM_SLOTS + SPELL_SLOTS; i++) {
      if (i == ITEM_SLOTS) { td.appendChild(make("span", "slotgap")); }
      var box = itemIcon(slots[i], sz, i, s);
      if (slots[i]) { tipOn(box, slots[i], box); }
      td.appendChild(box);
    }
    return td;
  }

  function msClock(ms) { return typeof ms == "number" && ms >= 0 ? clock(ms / 1000) : "-"; }

  function renderItems(parent, m) {
    var ss = ordered(m), withData = [], i;
    for (i = 0; i < ss.length; i++) { if (seatHasItemData(ss[i])) { withData.push(ss[i]); } }
    if (!withData.length) { noneBox(section(parent, "Items")); return; }
    var pick = null;
    for (i = 0; i < withData.length; i++) { if (withData[i].seat == M.seat) { pick = withData[i]; } }
    if (!pick) { for (i = 0; i < withData.length; i++) { if (withData[i].you) { pick = withData[i]; } } }
    if (!pick) { pick = withData[0]; }
    seatPicker(section(parent), m, withData, pick);

    // at the end of the match: items, battle spells, consumables
    var end = section(parent, "At the end of the match"), slots = seatSlots(pick);
    var groups = [["Items", 0, ITEM_SLOTS], ["Battle spells", ITEM_SLOTS, ITEM_SLOTS + SPELL_SLOTS], ["Consumables", ITEM_SLOTS + SPELL_SLOTS, SLOTS]];
    if (!list(pick.items).length) {
      noneBox(end, "No items at the end of the match.");
    } else {
      var box = make("div", "tiles");
      for (var g = 0; g < groups.length; g++) {
        var grp = make("div", "grp");
        grp.appendChild(make("div", "what", groups[g][0]));
        for (var k = groups[g][1]; k < groups[g][2]; k++) {
          var tile = make("div", "tile"), tbox = itemIcon(slots[k], 40);
          tile.appendChild(tbox);
          tile.appendChild(make("div", "nm", slots[k] ? slots[k].name || "?" : ""));
          if (slots[k]) { tipOn(tile, slots[k], tbox); }
          grp.appendChild(tile);
        }
        box.appendChild(grp);
      }
      end.appendChild(box);
    }

    // the purchases in match order
    var xs = list(pick.purchases), dropped = has(pick, "purchasesDropped") ? pick.stats.purchasesDropped : 0;
    var buys = section(parent, "Purchase order", xs.length ? xs.length + (xs.length == 1 ? " purchase or sale" : " purchases and sales") : "");
    if (!xs.length) {
      noneBox(buys, "No purchases recorded for this player.");
    } else {
      var t = make("table", "buys"), cg = make("colgroup", ""), widths = [70, 40, 0, 180];
      for (i = 0; i < widths.length; i++) { var c = make("col", ""); if (widths[i]) { c.style.width = widths[i] + "px"; } cg.appendChild(c); }
      t.appendChild(cg);
      var tb = make("tbody", "");
      for (i = 0; i < xs.length; i++) {
        var x = xs[i] || {}, kind = BUY_KINDS.hasOwnProperty(x.kind) ? x.kind : "buy", tr = make("tr", kind);
        tr.appendChild(make("td", "when", msClock(x.ms)));
        var it = make("td", "ic"), rbox = itemIcon(x, 24);
        it.appendChild(rbox);
        tr.appendChild(it);
        tipOn(tr, x, rbox, tr);
        tr.appendChild(make("td", "nm", x.name || "Unknown item"));
        tr.appendChild(make("td", kind, BUY_KINDS[kind]));
        tb.appendChild(tr);
      }
      t.appendChild(tb);
      buys.appendChild(t);
    }
    if (dropped > 0) {
      buys.appendChild(make("div", "muted small note", num(dropped) + " later " + (dropped == 1 ? "purchase was" : "purchases were") +
                            " not recorded (the history keeps the first 150 of a player)."));
    }
  }

  // ---- Damage and healing by source ------------------------------------------------------------------------
  function sourcesOf(s, what) {
    var out = [], xs = list(s.sources);
    for (var i = 0; i < xs.length; i++) { if (xs[i][what] > 0) { out.push(xs[i]); } }
    out.sort(function (a, b) { return b[what] - a[what]; });
    return out;
  }

  function renderSources(parent, m, group) {
    var what = group.sources, ss = ordered(m), withSrc = [];
    for (var i = 0; i < ss.length; i++) { if (sourcesOf(ss[i], what).length) { withSrc.push(ss[i]); } }
    if (!withSrc.length) { noneBox(section(parent, group.title)); return; }
    var pick = null;
    for (i = 0; i < withSrc.length; i++) { if (withSrc[i].seat == M.seat) { pick = withSrc[i]; } }
    if (!pick) { for (i = 0; i < withSrc.length; i++) { if (withSrc[i].you) { pick = withSrc[i]; } } }
    if (!pick) { pick = withSrc[0]; }
    var s = section(parent, group.title, shaperOf(pick) + SEP + seatName(pick));
    seatPicker(s, m, withSrc, pick);
    var xs = sourcesOf(pick, what), total = 0, top = xs[0][what];
    for (i = 0; i < xs.length; i++) { total += xs[i][what]; }
    var t = make("table", "src"), cg = make("colgroup", ""), widths = [230, 120, 0, 90, 60];
    for (i = 0; i < widths.length; i++) { var c = make("col", ""); if (widths[i]) { c.style.width = widths[i] + "px"; } cg.appendChild(c); }
    t.appendChild(cg);
    var tb = make("tbody", "");
    for (i = 0; i < xs.length; i++) {
      var x = xs[i], tr = make("tr", "");
      tr.appendChild(make("td", "lab", x.name || SOURCE_KINDS[x.kind] || "Other"));
      tr.appendChild(make("td", "muted small", SOURCE_KINDS[x.kind] || x.kind));
      var bt = make("td", ""), box = make("div", "barbox"), bar = make("div", what == "heal" ? "heal" : "");
      bar.style.width = Math.max(1, Math.round(100 * x[what] / top)) + "%";
      box.appendChild(bar);
      bt.appendChild(box);
      tr.appendChild(bt);
      tr.appendChild(make("td", "num", num(x[what])));
      tr.appendChild(make("td", "num muted", Math.round(100 * x[what] / total) + "%"));
      tb.appendChild(tr);
    }
    t.appendChild(tb);
    s.appendChild(t);
  }

  // ---- The timeline ---------------------------------------------------------------------------------------
  function seatByIndex(m, idx) {
    var ss = list(m.seats);
    for (var i = 0; i < ss.length; i++) { if (ss[i].seat == idx) { return ss[i]; } }
    return null;
  }

  function who(m, idx) {
    var s = seatByIndex(m, idx);
    return s ? shaperOf(s) + " (" + seatName(s) + ")" : "seat " + idx;
  }

  // Each team's gold per sample: the host's team lines, else the sum of its seats' lines.
  function teamGold(m, tl) {
    var n = list(tl.sec).length, g = { 1: null, 2: null }, i, j;
    var ts = list(tl.teams);
    for (i = 0; i < ts.length; i++) { if (list(ts[i].gold).length) { g[ts[i].team] = ts[i].gold; } }
    if (g[1] && g[2]) { return g; }
    var sum = { 1: [], 2: [] }, got = { 1: false, 2: false };
    for (j = 0; j < n; j++) { sum[1].push(0); sum[2].push(0); }
    var sl = list(tl.seats);
    for (i = 0; i < sl.length; i++) {
      var s = seatByIndex(m, sl[i].index);
      if (!s || !list(sl[i].gold).length) { continue; }
      got[s.team] = true;
      for (j = 0; j < n && j < sl[i].gold.length; j++) { sum[s.team][j] += sl[i].gold[j]; }
    }
    return { 1: g[1] || (got[1] ? sum[1] : null), 2: g[2] || (got[2] ? sum[2] : null) };
  }

  function renderTimeline(parent, m) {
    var tl = m.timeline;
    if (!tl || M.lead && !list(tl.sec).length) {
      if (M.lead) { return; } // the page says so itself
      noneBox(section(parent, "Timeline"), "No timeline was recorded for this match.");
      return;
    }
    var sec = list(tl.sec), n = sec.length;
    if (!n) {
      noneBox(section(parent, "Timeline"), "The match ended before its first minute: no samples.");
    } else {
      if (!M.lead) { renderLead(parent, m, tl, sec); }
      renderSpark(parent, m, tl, sec);
    }
    renderEvents(parent, m, tl);
  }

  function renderLead(parent, m, tl, sec) {
    var own = ownTeam(m), g = teamGold(m, tl), s = section(parent, "Vim lead", teamName(m, own) + " above the line, " + teamName(m, 3 - own).toLowerCase() + " below");
    if (!g[1] || !g[2]) { noneBox(s, "Not recorded for this match (the vim of one team is missing)."); return; }
    var n = sec.length, diff = [], top = 1, i;
    for (i = 0; i < n; i++) { diff.push((g[own][i] || 0) - (g[3 - own][i] || 0)); top = Math.max(top, Math.abs(diff[i])); }
    var box = make("div", "graph"), W = (s.clientWidth || WIDE) - 26, w = Math.max(2, Math.floor((W - 60) / n));
    box.appendChild(make("div", "mid", ""));
    for (i = 0; i < n; i++) {
      var h = Math.round(74 * Math.abs(diff[i]) / top), b = make("div", "b " + (diff[i] >= 0 ? "b1" : "b2"));
      b.style.left = (50 + i * w) + "px";
      b.style.width = Math.max(1, w - 2) + "px";
      b.style.height = Math.max(h, diff[i] ? 1 : 0) + "px";
      b.style.top = (diff[i] >= 0 ? 80 - h : 81) + "px";
      b.title = clock(sec[i]) + ": " + teamName(m, diff[i] >= 0 ? own : 3 - own) + " +" + num(Math.abs(diff[i]));
      box.appendChild(b);
      var every = n > 40 ? 10 : 5;
      if ((i + 1) % every == 0 || i == 0) {
        var ax = make("div", "ax", Math.round(sec[i] / 60) + "'");
        ax.style.left = (50 + i * w + Math.floor(w / 2)) + "px";
        box.appendChild(ax);
      }
    }
    var y1 = make("div", "yl t1", "+" + num(top)), y2 = make("div", "yl t2", "+" + num(top));
    y1.style.top = "4px";
    y2.style.bottom = "4px";
    box.appendChild(y1);
    box.appendChild(y2);
    s.appendChild(box);
  }

  function renderSpark(parent, m, tl, sec) {
    var metrics = [["gold", "Vim"], ["xp", "Experience"], ["cs", "Creeps"], ["level", "Level"]], have = [], sl = list(tl.seats), i, j;
    for (i = 0; i < metrics.length; i++) {
      for (j = 0; j < sl.length; j++) { if (list(sl[j][metrics[i][0]]).length) { have.push(metrics[i]); break; } }
    }
    var s = section(parent, "Per player", "over the match, by minute");
    if (!have.length) { noneBox(s); return; }
    var metric = have[0][0];
    for (i = 0; i < have.length; i++) { if (have[i][0] == M.metric) { metric = M.metric; } }
    var chips = make("div", "picks");
    for (i = 0; i < have.length; i++) {
      chips.appendChild(link(have[i][1], "chip" + (have[i][0] == metric ? " on" : ""),
        (function (v) { return function () { M.metric = v; renderMatch(); }; })(have[i][0])));
    }
    s.appendChild(chips);
    var rows = [], top = 1;
    for (j = 0; j < sl.length; j++) {
      var vs = list(sl[j][metric]), seat = seatByIndex(m, sl[j].index);
      if (!vs.length) { continue; }
      rows.push({ seat: seat, idx: sl[j].index, v: vs });
      for (i = 0; i < vs.length; i++) { top = Math.max(top, vs[i]); }
    }
    rows.sort(function (a, b) {
      var ta = a.seat ? a.seat.team : 3, tb = b.seat ? b.seat.team : 3;
      return ta != tb ? side(m, ta) - side(m, tb) : a.idx - b.idx;
    });
    var t = make("table", "score spark"), cg = make("colgroup", ""), widths = [220, 0, 90];
    for (i = 0; i < widths.length; i++) { var c = make("col", ""); if (widths[i]) { c.style.width = widths[i] + "px"; } cg.appendChild(c); }
    t.appendChild(cg);
    var tb = make("tbody", ""), W = (s.clientWidth || WIDE) - widths[0] - widths[2] - 12, n = sec.length;
    var w = Math.max(1, Math.floor(W / n));
    for (j = 0; j < rows.length; j++) {
      var r = rows[j], team = r.seat ? r.seat.team : 1, tr = make("tr", r.seat && r.seat.you ? "mine" : "");
      tr.appendChild(r.seat ? seatCell(r.seat) : make("td", "", "seat " + r.idx));
      var cellBox = make("td", ""), box = make("div", "sparkbox");
      for (i = 0; i < r.v.length && i < n; i++) {
        var b = make("div", "s" + side(m, team));
        b.style.left = (i * w) + "px";
        b.style.width = Math.max(1, w - 1) + "px";
        b.style.height = Math.max(1, Math.round(24 * r.v[i] / top)) + "px";
        box.appendChild(b);
      }
      cellBox.appendChild(box);
      tr.appendChild(cellBox);
      tr.appendChild(make("td", "", num(r.v[r.v.length - 1])));
      tb.appendChild(tr);
    }
    t.appendChild(tb);
    s.appendChild(t);
  }

  function eventText(m, e) {
    switch (e.kind) {
    case "kill": return e.a >= 0 ? who(m, e.a) + " killed " + who(m, e.b) : who(m, e.b) + " died";
    case "structure": return teamName(m, e.a) + " destroyed a structure";
    case "well": return teamName(m, e.a) + " took a well";
    case "guardian": return teamName(m, e.a) + " brought down the Guardian";
    }
    return e.kind;
  }

  function eventClass(m, e) {
    if (e.kind == "kill") {
      var s = seatByIndex(m, e.a >= 0 ? e.a : e.b);
      return s ? "t" + side(m, e.a >= 0 ? s.team : 3 - s.team) : "";
    }
    return e.a == 1 || e.a == 2 ? "t" + side(m, e.a) : "";
  }

  function renderEvents(parent, m, tl) {
    var es = list(tl.events), s = section(parent, "Events", es.length ? es.length + " events" : "");
    if (!es.length) { noneBox(s); return; }
    var box = make("div", "");
    box.id = "events";
    for (var i = 0; i < es.length; i++) {
      var p = make("p", eventClass(m, es[i]));
      p.appendChild(make("span", "when", clock(es[i].ms / 1000)));
      p.appendChild(document.createTextNode(eventText(m, es[i])));
      box.appendChild(p);
    }
    s.appendChild(box);
  }

  // Vision & objectives: what each team took, from the timeline's events.
  function renderTeamEvents(parent, m, title) {
    var es = m.timeline ? list(m.timeline.events) : [], c = { 1: {}, 2: {} }, any = false;
    for (var i = 0; i < es.length; i++) {
      var e = es[i];
      if (e.kind == "kill" || !(e.a == 1 || e.a == 2)) { continue; }
      c[e.a][e.kind] = (c[e.a][e.kind] || 0) + 1;
      any = true;
    }
    if (!any) { noneBox(section(parent, title)); return; }
    var s = section(parent), own = ownTeam(m), t = make("table", "grid"), rows = [["structure", "Structures destroyed"], ["well", "Wells taken"], ["guardian", "Guardian brought down"]];
    s.style.width = "520px";
    var hr = make("tr", "");
    hr.appendChild(make("th", "lab", title));
    hr.appendChild(make("th", "t1", teamName(m, own)));
    hr.appendChild(make("th", "t2", teamName(m, 3 - own)));
    var thead = make("thead", "");
    thead.appendChild(hr);
    t.appendChild(thead);
    var tb = make("tbody", "");
    for (var r = 0; r < rows.length; r++) {
      var tr = make("tr", "");
      tr.appendChild(make("td", "lab", rows[r][1]));
      tr.appendChild(make("td", "", c[own][rows[r][0]] || 0));
      tr.appendChild(make("td", "", c[3 - own][rows[r][0]] || 0));
      tb.appendChild(tr);
    }
    t.appendChild(tb);
    s.appendChild(t);
  }


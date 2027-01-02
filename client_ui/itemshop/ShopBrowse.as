// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 the OpenDawngateServer contributors.
//
// The item shop's Items and Consumables tabs as the shop rework's design draws them (shop rework, phase 2), in the
// shop's own movie beside ShopRefund, ShopInfoPing and ShopGuides.
//
// The game's own item lists, filter column and Recommended row stay in the movie but are hidden (ShopGuides hides
// them every frame); this class draws in their place, in the frame's bands (frame.png coordinates = the movie's):
//  - the second row of tabs (y 120-158): All, then one tab per Basic item in the game's order (Life, Resilience, Will,
//    Power, Time, Hunger), each with the item's own picture;
//  - Filter by stat (left, x 16-174): All items, then Offense / Utility / Defense, each with "All <group>" and the
//    shop's filter stats (dgitems.json's filter tags); on All a pick lists what matches, on a family tab it lights up;
//  - the centre (187,167 549x434): on All, Grid (the six families one under the other: the Basic item as the header, a
//    row for each Advanced item with its Legendaries beside it) or Classic (the 2014 shop's three columns and its own
//    filter column); on a family tab, its tree from the top down; a search shows every match by tier;
//  - Current selection (right): the item under the mouse, else the picked one: price, stats and passives as the game
//    tells them for its tooltips, then Builds from and Builds into; with neither, the pinned guide's next buy.
// Consumables: cards in one grid, no filter column, the game's own panel in Current selection.
//
// Every click is the game's: MaxisItemShop.OnItemClicked / OnConsClicked with the shop's own row id, then
// ShowSelectedItem, so the tooltip, the purchase strip and the price are the game's. A double click buys
// (OnBuySellClicked, unless the out-of-range banner shows), as the game's lists do.
// Rows (id, icon, name, price text) come from the shop's own data providers and from the full list ShopInfoPing binds
// while nothing is selected; prices from Global.GetItemPurchasePrice (the price with owned parts taken off, red when
// the vim isn't there), as ShopInfoPing reads them.
//
// The class shares state with ShopGuides through a MovieClip named __dgShopBus on the shop (two classes of one
// movie can't call each other's code safely): its tab, the item table, the rows, a select function, prices, held
// items and the pinned guide's next buy.
//
// Item table: DATA below, from the client's own dgitems.json (UI/Scaleform/Collection, zz_CollectionItems.snap) with
// the game's list order (ActiveItems_SM_Map_V5.ItemSet.bin): asset|tier|order|builds from|builds into|filter tags|
// groups|stats|name. Names and prices on screen are the game's own when the shop lists the item.
//
// Build: re/scripts/build_picker.py build shopbrowse (character and depth 2052 in ItemShopUI.gfx).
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
    import flash.events.MouseEvent;
    import flash.external.ExternalInterface;
    import flash.filters.GlowFilter;
    import flash.geom.ColorTransform;
    import flash.geom.Matrix;
    import flash.geom.Point;
    import flash.geom.Rectangle;
    import flash.net.URLRequest;
    import flash.text.TextField;
    import flash.text.TextFormat;
    import flash.utils.Dictionary;
    import flash.utils.getDefinitionByName;
    import flash.utils.getTimer;
    import opendawngate.ShopKit;
    import opendawngate.Str;

    public class ShopBrowse extends MovieClip {
        // Lightning custom games only (Amom's ShopInfoPing shows them there, and HudInfoPing sets __dgPingBus.lightningMode):
        // Energy's two other Legendaries and Motivation, which Energy becomes once the other five are owned. Never in
        // standard games or guides.
        private static const LIGHTNING_ORD:int = 200;
        private static const LIGHTNING:String =
            "Legendary_Progress|2|200|Advanced_Energy||42a|OUD||Progress^" +
            "Legendary_Action|2|201|Advanced_Energy||4832|OUD||Action^" +
            "Legendary_Motivation|2|202|Advanced_Energy||84032|OUD||Motivation";
        private var lightOn:Boolean = false;

        // the Lightning items in or out, as the game mode says
        private function lightning():void {
            var on:Boolean = false;
            try {
                var pb:Object = stage != null ? stage.getChildByName("__dgPingBus") : null;
                on = pb != null && pb.hasOwnProperty("lightningMode") && pb.lightningMode === true;
            } catch (err:Error) {
            }
            if (on == lightOn) {
                return;
            }
            lightOn = on;
            var energy:Object = items["advanced_energy"];
            for each (var k:String in ["legendary_progress", "legendary_action", "legendary_motivation"]) {
                var i:int = tiers[2].indexOf(k);
                var j:int = energy != null ? energy.into.indexOf(k) : -1;
                if (on && i < 0) {
                    tiers[2].push(k);
                    if (energy != null && j < 0) {
                        energy.into.push(k);
                    }
                } else if (!on && i >= 0) {
                    tiers[2].splice(i, 1);
                    if (j >= 0) {
                        energy.into.splice(j, 1);
                    }
                }
            }
            drawn = "";
        }

        private static const DATA:String =
            "Consumable_Potion_HealingPotion|3|12||||||Vitality Potion^Consumable_Flask_Vim|3|13||||||Flask of Moxie^" +
            "Consumable_Flask_Vision|3|14||||||Flask of Foresight^Consumable_Flask_Power|3|15||||||Flask of Prowess^" +
            "Basic_Life|0|18||Advanced_Vigor,Advanced_Purity,Advanced_Pride,Advanced_Growth|8|D|+100 Health;+5 Health Regen per 5 Seconds|Life^" +
            "Basic_Resilience|0|19||Advanced_Integrity,Advanced_Resolve,Advanced_Form,Advanced_Discipline|9|D|+18 Armor|Resilience^" +
            "Basic_Will|0|20||Advanced_Conviction,Advanced_Resolve,Advanced_Freedom,Advanced_Balance|a|D|+20 Magic Resistance|Will^" +
            "Basic_Power|0|21||Advanced_Might,Advanced_Command,Advanced_Control,Advanced_Aggression,Advanced_Force|0|O|+10 Power|Power^" +
            "Basic_Time|0|22||Advanced_Motion,Advanced_Clarity,Advanced_Inspiration,Advanced_Abolition,Advanced_Energy|4|U|+15 Haste|Time^" +
            "Basic_Hunger|0|23||Advanced_Desire,Advanced_Consumption|03|O|+5 Power|Hunger^" +
            "Advanced_Vigor|1|24|Basic_Life|Legendary_Rampancy,Legendary_Defiance,Legendary_Prosperity|8|D|+350 Health|Vigor^" +
            "Advanced_Purity|1|25|Basic_Life|Legendary_Devotion,Legendary_Harmony,Legendary_Pestilence|8|D|+250 Health|Purity^" +
            "Advanced_Pride|1|26|Basic_Life|Legendary_Glory,Legendary_Vengeance|89|D|+300 Health;+30 Armor|Pride^" +
            "Advanced_Growth|1|27|Basic_Life|Legendary_Creation,Legendary_Vibrance,Legendary_Rebirth|84|UD|+225 Health;+25 Health Regen per 5 Seconds;+20 Haste|Growth^" +
            "Advanced_Form|1|28|Basic_Resilience|Legendary_Preservation,Legendary_Adamance|90|OD|+40 Armor;+20 Power|Form^" +
            "Advanced_Integrity|1|29|Basic_Resilience|Legendary_Order|9|D|+55 Armor|Integrity^" +
            "Advanced_Discipline|1|30|Basic_Resilience|Legendary_Equilibrium,Legendary_Subjugation|947|UD|+40 Armor;+20 Haste|Discipline^" +
            "Advanced_Conviction|1|31|Basic_Will|Legendary_Retribution,Legendary_Faith|8a|D|+200 Health;+35 Magic Resistance|Conviction^" +
            "Advanced_Resolve|1|32|Basic_Resilience,Basic_Will|Legendary_Empathy,Legendary_Hope|9a|D|+40 Armor;+25 Magic Resistance|Resolve^" +
            "Advanced_Freedom|1|33|Basic_Will|Legendary_Stability,Legendary_Momentum|a4b|UD|+25 Magic Resistance;+20 Haste|Freedom^" +
            "Advanced_Might|1|34|Basic_Power|Legendary_Strife,Legendary_Decay|80|OD|+150 Health;+15 Power|Might^" +
            "Advanced_Command|1|35|Basic_Power|Legendary_Supremacy,Legendary_Wisdom,Legendary_Justice|0|O|+30 Power|Command^" +
            "Advanced_Aggression|1|36|Basic_Power|Legendary_Rage,Legendary_Judgement,Legendary_Destruction|01|O|+30 Power;+15 Defense Penetration|Aggression^" +
            "Advanced_Control|1|37|Basic_Power|Legendary_Pursuit,Legendary_Inevitability|0c|OU|+25 Power|Control^" +
            "Advanced_Force|1|38|Basic_Power|Legendary_Pain,Legendary_Hostility,Legendary_Divinity,Legendary_Dominance|02|O|+30 Power;+10 Mastery|Force^" +
            "Advanced_Motion|1|39|Basic_Time|Legendary_Fluidity,Legendary_Impulse,Legendary_Influence|45|U|+20 Haste;+5% Movement Speed|Motion^" +
            "Advanced_Balance|1|40|Basic_Will|Legendary_Oppression,Legendary_Valor,Legendary_Betrayal|a07|OUD|+30 Magic Resistance;+20 Power|Balance^" +
            "Advanced_Abolition|1|41|Basic_Time|Legendary_Conquest,Legendary_Ruin,Legendary_Finesse|04|OU|+20 Power;+20 Haste|Abolition^" +
            "Advanced_Inspiration|1|42|Basic_Time|Legendary_Corruption,Legendary_Grace,Legendary_Duress,Legendary_Furor|4|U|+30 Haste|Inspiration^" +
            "Advanced_Clarity|1|43|Basic_Time|Legendary_Zeal,Legendary_Fate,Legendary_Insight|4|U|+30 Haste|Clarity^" +
            "Advanced_Energy|1|44|Basic_Time|Legendary_Chaos,Legendary_Potency,Legendary_Resonance|42|OU|+25 Haste;+10 Mastery|Energy^" +
            "Advanced_Desire|1|45|Basic_Hunger|Legendary_Ambition,Legendary_Passion|093|OD|+10 Power;+25 Armor;+8% Lifedrain|Desire^" +
            "Advanced_Consumption|1|46|Basic_Hunger|Legendary_Voracity,Legendary_Assimilation|03|O|+35 Power;+10% Lifedrain|Consumption^" +
            "Legendary_Prosperity|2|47|Advanced_Vigor||89a|D|+450 Health;+20 Armor;+15 Magic Resistance|Prosperity^" +
            "Legendary_Defiance|2|48|Advanced_Vigor||8|D|+900 Health|Defiance^" +
            "Legendary_Rampancy|2|49|Advanced_Vigor||80|OD|+550 Health|Rampancy^" +
            "Legendary_Harmony|2|50|Advanced_Purity||846|UD|+325 Health;+20 Haste|Harmony^" +
            "Legendary_Devotion|2|51|Advanced_Purity||89a6|UD|+300 Health;+15 Armor|Devotion^" +
            "Legendary_Pestilence|2|52|Advanced_Purity||806c|OUD|+400 Health;+35 Power|Pestilence^" +
            "Legendary_Glory|2|53|Advanced_Pride||896|UD|+400 Health;+40 Armor|Glory^" +
            "Legendary_Vengeance|2|54|Advanced_Pride||890|OD|+400 Health;+30 Armor;+20 Power|Vengeance^" +
            "Legendary_Rebirth|2|55|Advanced_Growth||84|UD|+400 Health;+25 Health Regen per 5 Seconds;+35 Haste|Rebirth^" +
            "Legendary_Creation|2|56|Advanced_Growth||84|UD|+300 Health;+30 Health Regen per 5 Seconds;+30 Haste|Creation^" +
            "Legendary_Vibrance|2|57|Advanced_Growth||84|UD|+400 Health;+45 Health Regen per 5 Seconds;+25 Haste|Vibrance^" +
            "Legendary_Preservation|2|58|Advanced_Form||90|OD|+40 Armor;+35 Power|Preservation^" +
            "Legendary_Order|2|59|Advanced_Integrity||9|D|+90 Armor|Order^" +
            "Legendary_Equilibrium|2|60|Advanced_Discipline||947|UD|+80 Armor;+30 Haste|Equilibrium^" +
            "Legendary_Subjugation|2|61|Advanced_Discipline||9a47|UD|+55 Armor;+35 Magic Resistance;+25 Haste|Subjugation^" +
            "Legendary_Faith|2|62|Advanced_Conviction||8a|D|+325 Health;+50 Magic Resistance|Faith^" +
            "Legendary_Retribution|2|63|Advanced_Conviction||8a0|OD|+250 Health;+40 Magic Resistance;+10 Power|Retribution^" +
            "Legendary_Betrayal|2|64|Advanced_Balance||a047|OUD|+35 Magic Resistance;+30 Power;+20 Haste|Betrayal^" +
            "Legendary_Oppression|2|65|Advanced_Balance||8a067|OUD|+200 Health;+35 Magic Resistance;+25 Power|Oppression^" +
            "Legendary_Strife|2|66|Advanced_Might||80|OD|+250 Health;+30 Power|Strife^" +
            "Legendary_Adamance|2|67|Advanced_Form||907c|OUD|+60 Armor;+35 Power|Adamance^" +
            "Legendary_Valor|2|68|Advanced_Balance||a07|OUD|+40 Magic Resistance;+30 Power|Valor^" +
            "Legendary_Supremacy|2|69|Advanced_Command||0|O|+90 Power|Supremacy^" +
            "Legendary_Wisdom|2|70|Advanced_Command||0|O|+60 Power|Wisdom^" +
            "Legendary_Justice|2|71|Advanced_Command||80425|OUD|+200 Health;+30 Power;+20 Haste;+10 Mastery|Justice^" +
            "Legendary_Judgement|2|72|Advanced_Aggression||8017|OUD|+250 Health;+40 Power;+15 Defense Penetration|Judgement^" +
            "Legendary_Rage|2|73|Advanced_Aggression||01|O|+40 Power|Rage^" +
            "Legendary_Destruction|2|74|Advanced_Aggression||01|O|+60 Power|Destruction^" +
            "Legendary_Inevitability|2|75|Advanced_Control||80c|OUD|+500 Health;+30 Power|Inevitability^" +
            "Legendary_Pursuit|2|76|Advanced_Control||045c|OU|+45 Power;+25 Haste|Pursuit^" +
            "Legendary_Hostility|2|77|Advanced_Force||8026|OUD|+210 Health;+30 Power;+10 Mastery|Hostility^" +
            "Legendary_Pain|2|78|Advanced_Force||027|OU|+40 Power;+20 Mastery|Pain^" +
            "Legendary_Dominance|2|79|Advanced_Force||02|O|+60 Power;+20 Mastery|Dominance^" +
            "Legendary_Divinity|2|80|Advanced_Force||02|O|+55 Power;+20 Mastery|Divinity^" +
            "Legendary_Fluidity|2|81|Advanced_Motion||405|OU|+35 Haste;+15 Power;+10% Movement Speed|Fluidity^" +
            "Legendary_Influence|2|82|Advanced_Motion||8456|UD|+335 Health;+35 Haste;+5% Movement Speed|Influence^" +
            "Legendary_Impulse|2|83|Advanced_Motion||405|OU|+30 Haste;+10 Power;+5% Movement Speed|Impulse^" +
            "Legendary_Stability|2|84|Advanced_Freedom||8a45b|UD|+300 Health;+30 Magic Resistance;+20 Haste|Stability^" +
            "Legendary_Momentum|2|85|Advanced_Freedom||a04b|OUD|+25 Magic Resistance;+25 Power;+25 Haste|Momentum^" +
            "Legendary_Conquest|2|86|Advanced_Abolition||045|OU|+30 Power;+25 Haste;+5% Movement Speed|Conquest^" +
            "Legendary_Ruin|2|87|Advanced_Abolition||40|OU|+35 Haste;+25 Power|Ruin^" +
            "Legendary_Finesse|2|88|Advanced_Abolition||047|OU|+30 Power;+30 Haste|Finesse^" +
            "Legendary_Decay|2|89|Advanced_Might||801|OD|+200 Health;+30 Power;+10 Defense Penetration|Decay^" +
            "Legendary_Corruption|2|90|Advanced_Inspiration||407|OU|+40 Haste;+20 Power|Corruption^" +
            "Legendary_Furor|2|91|Advanced_Inspiration||846|UD|+125 Health;+30 Haste|Furor^" +
            "Legendary_Grace|2|92|Advanced_Inspiration||8465|UD|+200 Health;+35 Haste|Grace^" +
            "Legendary_Zeal|2|93|Advanced_Clarity||84|UD|+200 Health;+40 Haste|Zeal^" +
            "Legendary_Fate|2|94|Advanced_Clarity||84|UD|+200 Health;+50 Haste|Fate^" +
            "Legendary_Insight|2|95|Advanced_Clarity||4|U|+35 Haste|Insight^" +
            "Legendary_Duress|2|96|Advanced_Inspiration||047|OU|+30 Power;+30 Haste|Duress^" +
            "Legendary_Potency|2|97|Advanced_Energy||420|OU|+30 Haste;+20 Mastery;+10 Power|Potency^" +
            "Legendary_Chaos|2|98|Advanced_Energy||427|OU|+40 Haste;+15 Mastery|Chaos^" +
            "Legendary_Resonance|2|99|Advanced_Energy||42|OU|+45 Haste;+25 Mastery|Resonance^" +
            "Legendary_Empathy|2|100|Advanced_Resolve||9a6|UD|+90 Armor;+60 Magic Resistance|Empathy^" +
            "Legendary_Hope|2|101|Advanced_Resolve||9a|D|+60 Armor;+40 Magic Resistance|Hope^" +
            "Legendary_Passion|2|102|Advanced_Desire||903|OD|+50 Armor;+35 Power;+10% Lifedrain|Passion^" +
            "Legendary_Ambition|2|103|Advanced_Desire||0493|OUD|+25 Power;+25 Haste;+25 Armor;+10% Lifedrain|Ambition^" +
            "Legendary_Voracity|2|104|Advanced_Consumption||03|O|+50 Power;+10% Lifedrain|Voracity^" +
            "Legendary_Assimilation|2|105|Advanced_Consumption||013|O|+50 Power;+10 Defense Penetration;+10% Lifedrain|Assimilation";
        private static const FILTERS:Array = [["O", "Power"], ["O", "Defense Penetration"], ["O", "Mastery"],
            ["O", "Lifedrain"], ["U", "Haste"], ["U", "Movement Speed"], ["U", "Aura Items"],
            ["U", "Debuffing Effects"], ["D", "Health"], ["D", "Armor"], ["D", "Magic Resist"],
            ["D", "Disable Reduction"], ["U", "Slow"]];
        private static const GROUPS:Array = [["O", "Offense", 0xF08A3C, 0x8A4B2C], ["U", "Utility", 0x43C3D8, 0x2B6E78],
            ["D", "Defense", 0xE3B93C, 0x7D6A2C]];
        private static const BASES:Array = ["basic_life", "basic_resilience", "basic_will", "basic_power", "basic_time",
            "basic_hunger"];
        private static const BASE_GROUP:Array = ["D", "D", "D", "O", "U", "O"];
        private static const TIER_RGB:Array = [0x33CC00, 0x0066FF, 0x9933FF, 0xE9B44A];
        private static const TIER_NAME:Array = ["Basic", "Advanced", "Legendary"];
        private static const DATA_PROVIDERS:Array = ["TierBasicData", "TierAdvData", "TierLegendData", "ConsumableData"];
        private static const LISTS:Array = ["mcTier1List", "mcTier2List", "mcTier3List"];
        private static const INV:Array = ["mcInv0", "mcInv1", "mcInv2", "mcInv3", "mcInv4", "mcInv5"];
        private static const HOLDS:Array = ["mcInv0", "mcInv1", "mcInv2", "mcInv3", "mcInv4", "mcInv5", "mcCons0", "mcCons1"];
        private static const SEARCH_BOX:String = "__dgShopSearch";
        private static const BUS:String = "__dgShopBus";
        // the used part of the shop's atlas (ItemShopUI_I12.dds from 344,768), cut out by add_live_classes.py
        private static const ATLAS:String = "UI/Scaleform/HUD/dg/ShopCut.dds";
        // the shop atlas's own parts: the tabs, a card's frame, an item's box and the same when picked, the buttons, the flame
        private static const A_TAB:Rectangle = new Rectangle(67, 57, 138, 34);
        private static const A_TAB_ON:Rectangle = new Rectangle(206, 57, 136, 41);
        private static const A_FRAME:Rectangle = new Rectangle(67, 1, 56, 56);
        private static const A_SLOT:Rectangle = new Rectangle(260, 4, 36, 36);
        private static const A_SEL:Rectangle = new Rectangle(220, 98, 144, 27);
        private static const A_BTN_ON:Rectangle = new Rectangle(218, 96, 148, 31);
        private static const A_BTN_OFF:Rectangle = new Rectangle(368, 96, 148, 31);
        private static const A_VIM:Rectangle = new Rectangle(4, 208, 14, 22);
        private static const A_FLAME:Rectangle = new Rectangle(7, 212, 9, 16);
        // the frame's bands
        private static const MID_X:Number = 187, MID_Y:Number = 167, MID_W:Number = 549, MID_H:Number = 434;
        private static const RAIL_X:Number = 16, RAIL_Y:Number = 172, RAIL_W:Number = 158, RAIL_H:Number = 428;
        private static const SIDE_X:Number = 764, SIDE_BOTTOM:Number = 571;
        // colours (the shop's and the design's)
        private static const WHITE:uint = 0xFFFFFF, LABEL:uint = 0xF2F2F2, MUTED:uint = 0x9C9A9C;
        private static const KEY:uint = 0xECE6DA, ROW:uint = 0xE3DDCF, SOFT:uint = 0xCFC8B8, FAINT:uint = 0xA99F8C;
        private static const ACCENT:uint = 0x83F5EA, PRICE:uint = 0xEFE4C4, RED:uint = 0xE0201A, OWN:uint = 0x8FF08F;
        private static const VIM_RGB:uint = 0xFFD25E, SHORT_RGB:uint = 0xFF8F7F; // a price: the vim is there, or not
        private static const TIER_LINE:Array = [0x33CC00, 0x2F86FF, 0xA950FF, 0xE9B44A]; // round a picture
        private static const NAME_RGB:Array = [0x4FD62A, 0x5A9DFF, 0xC08CFF, 0xE9B44A];
        private static const FAMILY_RGB:Array = [0xC8323C, 0xD0702C, 0x8F4BB8, 0x3FA34A, 0x3F7FD0, 0xD3A52E]; // as BASES
        private static const SEL_GLOW:GlowFilter = new GlowFilter(ACCENT, 0.5, 10, 10, 1, 2);

        private var frames:int = 0;
        private var shop:Object = null;
        private var bus:MovieClip = null;
        private var items:Object = {};           // key (lower-case asset) -> {id, k, t, ord, frm, into, tags, grp, stats, name}
        private var tiers:Array = [[], [], [], []]; // keys in the game's order
        private var rows:Object = {};            // key -> the shop's row {id, assetID, name, costTxt, icon}
        private var iconKey:Object = {};         // icon path -> key
        private var prices:Object = {};          // key -> {p, ok}, cleared when the vim or the items held change
        // what is shown
        private var tab:String = "";
        private var tree:int = -1;               // -1 All, else BASES index
        private var view:String = "grid";
        private var filt:int = -1;               // FILTERS index
        private var grp:String = "";             // "O", "U", "D"
        private var query:String = "";
        private var sel:String = "";
        private var cpB:String = "", cpA:String = ""; // the Classic view's picked Basic and Advanced
        private var classicSel:String = ""; // the selection Classic last followed
        private var own:String = "";    // the owned item whose inventory slot was clicked last: its path is the one shown
        private var ownSel:String = ""; // the game's selection at that click (it may stay on it, or clear, or follow)
        // Classic's filter column, as the original shop's: an open group is itself a filter, and any number of its
        // stats can be ticked. An item has to match all of them.
        private var railOpen:Array = [0, 0, 0]; // Offense, Utility, Defense
        private var ticks:Object = {};          // FILTERS index -> true
        private var drawn:String = "";
        private var heldSig:String = "";
        private var liveItems:Array = []; // visible cards, classic rows, and grid icons refreshed in place as vim changes
        // parts
        private var layer:Sprite = null;         // everything of ours
        private var tabsBox:Sprite = null, strip:Sprite = null, rail:Sprite = null, railBody:Sprite = null;
        private var mid:Sprite = null, midBody:Sprite = null, midBar:Shape = null, side:Sprite = null;
        private var midScroll:Number = 0;
        private var tiles:Object = {};           // "kind:key" -> a tile kept between draws (its icon loads once)
        private var tipBase:Number = NaN;

        public function ShopBrowse() {
            for each (var line:String in (DATA + "^" + LIGHTNING).split("^")) {
                var f:Array = line.split("|");
                if (f.length < 9) {
                    continue;
                }
                var it:Object = {id: String(f[0]), k: String(f[0]).toLowerCase(), t: int(f[1]), ord: int(f[2]),
                    frm: low(f[3]), into: low(f[4]), tags: String(f[5]), grp: String(f[6]),
                    stats: f[7] == "" ? [] : String(f[7]).split(";"), name: String(f[8])};
                items[it.k] = it;
                if (it.ord < LIGHTNING_ORD) {
                    tiers[it.t].push(it.k);
                }
            }
            for each (var l:Array in tiers) {
                l.sort(function (a:String, b:String):int { return items[a].ord - items[b].ord; });
            }
            addEventListener(Event.ENTER_FRAME, onFrame, false, 0, false);
            addEventListener(Event.REMOVED_FROM_STAGE, onGone, false, 0, true);
            addEventListener(Event.ADDED_TO_STAGE, onBack, false, 0, true);
        }

        private static function low(s:String):Array {
            return s == "" ? [] : s.toLowerCase().split(",");
        }

        private function onFrame(e:Event):void {
            frames++;
            if (frames < 14) {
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
                    say("ShopBrowse: " + err.message);
                }
            }
        }

        private function hook():void {
            var s:Object = root;
            if (s == null || s.mcItemsTab == null || s.TierBasicData == null) {
                return;
            }
            shop = s;
            x = y = 0;
            bus = busOf(shop);
            bus.items = items;
            bus.tiers = tiers;
            bus.row = function (k:String):Object { return rows[k]; };
            bus.price = price;
            bus.held = held;
            bus.select = select;
            bus.selected = selectedKey;
            bus.keyOfIcon = keyOfIcon;
            bus.show = showItem;
            bus.home = function ():void { tabPick(-1)(); };
            for each (var n:String in INV) {
                if (shop[n] is DisplayObject) {
                    DisplayObject(shop[n]).addEventListener(MouseEvent.CLICK, slotClicker(n), false, 0, false); // strong: a closure
                }
            }
            layer = new Sprite();
            addChild(layer);
            tabsBox = new Sprite();
            strip = new Sprite();
            rail = new Sprite();
            mid = new Sprite();
            side = new Sprite();
            for each (var p:Sprite in [tabsBox, strip, rail, mid, side]) {
                layer.addChild(p);
            }
            rail.x = RAIL_X;
            rail.y = RAIL_Y;
            railBody = new Sprite();
            rail.addChild(railBody);
            mid.x = MID_X;
            mid.y = MID_Y;
            midBody = new Sprite();
            mid.addChild(midBody);
            mid.graphics.beginFill(0, 0.01);
            mid.graphics.drawRect(0, 0, MID_W, MID_H);
            mid.graphics.endFill();
            midBar = new Shape();
            mid.addChild(midBar);
            mid.addEventListener(MouseEvent.MOUSE_WHEEL, function (e:MouseEvent):void { wheel(e.delta < 0); });
            linkBox = new Sprite(); // a sprite of its own, so that it can be closed to the mouse
            noHit(linkBox);
            linkShape = new Shape();
            linkBox.addChild(linkShape);
            info = new MovieClip();
            info.name = "mcInvInfo"; // the ping code reads mRollOverId only under such a name (an owned item)
            info.mouseChildren = false;
            infoBig = new Sprite();
            infoBig.mouseChildren = false;
            noHit(infoBig); // the mouse goes on to info
            infoRows = new Sprite();
            info.x = infoBig.x = infoRows.x = SIDE_X;
            info.y = infoBig.y = infoRows.y = INFO_Y;
            layer.addChild(info);
            layer.addChild(infoBig);
            layer.addChild(infoRows);
            // Preload the shop atlas right at match start so UI chrome is decoded before first open
            withAtlas(function (bd:BitmapData):void {});
        }

        // the bus both shop classes share (whichever runs first makes it)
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

        // Fallback base costs matching AssetData.snap + zzz_ItemBalance.snap (used ONLY if both native
        // Global.GetItemPurchasePrice and r.costTxt fail to report a price).
        private static const BASE_COST:Object = {
            consumable_potion_healingpotion: 40, consumable_flask_vision: 150, consumable_flask_vim: 325,
            consumable_flask_power: 375, basic_will: 340, basic_life: 380, basic_power: 380,
            basic_resilience: 380, basic_time: 420, basic_hunger: 460,
            advanced_clarity: 900, advanced_might: 900, advanced_motion: 900, advanced_vigor: 900,
            advanced_conviction: 1000, advanced_integrity: 1000,
            advanced_command: 1200, advanced_control: 1200, advanced_desire: 1200,
            advanced_freedom: 1200, advanced_inspiration: 1200, advanced_purity: 1200,
            advanced_force: 1300,
            advanced_abolition: 1500, advanced_aggression: 1500, advanced_balance: 1500,
            advanced_consumption: 1500, advanced_discipline: 1500, advanced_energy: 1500,
            advanced_form: 1500, advanced_growth: 1500, advanced_pride: 1500, advanced_resolve: 1500,
            legendary_fluidity: 2100, legendary_impulse: 2100, legendary_order: 2100,
            legendary_creation: 2400, legendary_devotion: 2400, legendary_grace: 2400,
            legendary_influence: 2400, legendary_rage: 2400, legendary_rampancy: 2400,
            legendary_retribution: 2400, legendary_stability: 2400, legendary_strife: 2400, legendary_zeal: 2400,
            legendary_defiance: 2500, legendary_judgement: 2500, legendary_inevitability: 2600,
            legendary_assimilation: 2700, legendary_chaos: 2700, legendary_conquest: 2700,
            legendary_corruption: 2700, legendary_decay: 2700, legendary_duress: 2700,
            legendary_faith: 2700, legendary_furor: 2700, legendary_glory: 2700,
            legendary_harmony: 2700, legendary_momentum: 2700, legendary_oppression: 2700,
            legendary_passion: 2700, legendary_preservation: 2700, legendary_progress: 2700,
            legendary_pursuit: 2700, legendary_supremacy: 2700, legendary_valor: 2700, legendary_vibrance: 2700,
            legendary_pain: 2800,
            legendary_action: 3000, legendary_adamance: 3000, legendary_ambition: 3000,
            legendary_destruction: 3000, legendary_divinity: 3000, legendary_empathy: 3000,
            legendary_equilibrium: 3000, legendary_fate: 3000, legendary_finesse: 3000,
            legendary_hope: 3000, legendary_hostility: 3000, legendary_insight: 3000,
            legendary_pestilence: 3000, legendary_potency: 3000, legendary_resonance: 3000,
            legendary_ruin: 3000, legendary_subjugation: 3000, legendary_vengeance: 3000,
            legendary_voracity: 3000, legendary_wisdom: 3000,
            legendary_betrayal: 3300, legendary_dominance: 3300, legendary_justice: 3300,
            legendary_prosperity: 3300, legendary_rebirth: 3300, legendary_motivation: 1500
        };
        private var wasOpen:Boolean = false;
        private var marked:String = ""; // the pick the tiles were last marked for

        // ---- every frame ----

        private function tick():void {
            checkTip();
            checkHover();
            if (shop.visible != true) {
                wasOpen = false;
                if (boxFocus && stage != null) {
                    boxFocus = false; // closed by the game itself, without a press: the keys are the match's again
                    stage.focus = null;
                }
                // Preload all 95 item rows & lightning flag while closed so first shop open has zero blank items
                if (rowsCount < 80 && frames % 8 == 0) {
                    readRows();
                    lightning();
                }
                return;
            }
            var justOpened:Boolean = !wasOpen;
            if (justOpened) {
                wasOpen = true;
                prices = {}; // refresh live prices on every shop open
                itemText = {};
                infoDrawn = "";
                readRows();
                lightning();
            }
            if (layer != null && layer.visible) {
                fitTip(); // every frame so Current selection never flickers for 1-2 frames after a click
                if (hovCell !== hovDrawn && tab == "items") {
                    marks();
                    drawInfo();
                }
            }
            if (!justOpened && frames % 3 != 0) {
                return; // a click shows within three frames; nothing else here needs every frame
            }
            if (!justOpened && frames % (rowsCount < 80 ? 6 : 120) == 0) {
                readRows(); // often until the game has given every row, then seldom (each read walks its lists)
            }
            if (!justOpened && frames % 30 == 0) {
                lightning();
            }
            keepTyping();
            var t:String = String(bus.tab);
            var q:String = searchText();
            if (q != query) {
                query = q;
                midScroll = 0;
                if (q != "" && t != "items") {
                    t = bus.tab = "items"; // a search shows its results on Items
                }
            }
            var s:String = selectedKey();
            if (s != sel) {
                sel = s;
            }
            if (bus != null) {
                bus.selKey = sel;
                bus.selAsset = sel != "" ? assetOf(sel) : "";
            }
            var h:String = heldSignature();
            if (h != heldSig) {
                heldSig = h;
                prices = {};
                own = ""; // sold, refunded or moved: the slot clicked is not what it was
            }
            tab = t;
            bus.wide = t != "items" || tree >= 0; // where the search box stands: Grid and Classic are on All only
            layer.visible = t == "items" || t == "cons";
            if (!layer.visible) {
                return;
            }
            if (own != "") {
                if (sel == "" || sel == ownSel || sel == own) {
                    classicSel = sel; // the click on the owned item already set Classic's path
                } else {
                    own = ""; // something else was selected since
                }
            }
            if (view == "classic" && sel != classicSel) {
                // Classic follows the selection from anywhere (Grid, a tree, a guide, search), as the live shop's
                // columns do: the item's path is shown with its lines
                classicSel = sel;
                if (sel != "" && items[sel] != null && !matches(items[sel])) {
                    clearTicks();
                }
                if (sel != "" && items[sel] != null && items[sel].t >= 0 && items[sel].t <= 2) {
                    classicPick(sel);
                }
            }
            var sig:String = [t, tree, view, filt, grp, query, t == "cons" ? sel : "", cpB, cpA, heldSig, lightOn,
                rowsCount, railOpen.join(""), ticked().join(",")].join("/");
            if (sig != drawn) {
                drawn = sig;
                draw();
            } else if (t == "items" && sel + "/" + own != marked) {
                marks();
            }
            marked = sel + "/" + own;
            refreshLivePrices();
            drawInfo();
            fitTip();
        }

        // ---- the shop's rows ----

        private var rowsCount:int = 0;

        private function readRows():void {
            var n:int = 0;
            for each (var p:String in DATA_PROVIDERS) {
                n += take(shop[p]);
            }
            try {
                for each (var l:String in LISTS) {
                    n += take(shop.mcItemsTab[l].dataProvider); // ShopInfoPing's full list, when it shows
                }
            } catch (err:Error) {
            }
            var c:int = 0;
            for (var k:String in rows) {
                c++;
            }
            if (c != rowsCount) {
                rowsCount = c;
                bus.rowsCount = c;
            }
        }

        private function take(dp:Object):int {
            if (dp == null) {
                return 0;
            }
            var n:int = 0;
            for (var i:int = 0; i < dp.length; i++) {
                var r:Object = dp[i];
                if (r == null || !(r.assetID is String) || r.assetID == "") {
                    continue;
                }
                var k:String = key(String(r.assetID));
                if (items[k] == null) {
                    continue; // anything the table doesn't know stays out
                }
                rows[k] = r;
                if (r.icon is String && r.icon != "") {
                    iconKey[String(r.icon)] = k;
                    iconKey[key(String(r.icon))] = k; // the game may give the same icon as a path elsewhere
                }
                n++;
            }
            return n;
        }

        // asset ids come as "Basic_Power" or a path with an extension: the name alone, lower case
        private static function key(id:String):String {
            var s:String = id;
            var slash:int = Math.max(s.lastIndexOf("/"), s.lastIndexOf("\\"));
            if (slash >= 0) {
                s = s.substr(slash + 1);
            }
            var dot:int = s.indexOf(".");
            if (dot >= 0) {
                s = s.substr(0, dot);
            }
            return s.toLowerCase();
        }

        private function nameOf(k:String):String {
            var r:Object = rows[k];
            return r != null && r.name is String && r.name != "" ? stripHtml(String(r.name)) : String(items[k].name);
        }

        // the price as the game works it out for this player (owned parts off) and whether the vim is there
        private function price(k:String):Object {
            var c:Object = prices[k];
            if (c != null && c.p > 0) {
                return afford(c);
            }
            var p:int = -1;
            var ok:Boolean = true;
            var r:Object = rows[k];
            var aid:String = (r != null && r.assetID is String && r.assetID != "") ? String(r.assetID) : String(items[k].id);
            if (aid.length < 5 || aid.substr(aid.length - 5) != ".Item") {
                aid += ".Item";
            }
            try {
                var v:* = ExternalInterface.call("Global.GetItemPurchasePrice", aid);
                if (v != null && String(v) != "") {
                    var s:String = String(v);
                    p = digits(stripHtml(s));
                    var lo:String = s.toLowerCase();
                    ok = lo.indexOf("#dd0000") < 0;
                }
            } catch (err:Error) {
            }
            if (p <= 0 && r != null && r.costTxt is String && digits(stripHtml(String(r.costTxt))) > 0) { // no item is free
                p = digits(stripHtml(String(r.costTxt)));
                ok = String(r.costTxt).toLowerCase().indexOf("#dd0000") < 0;
            }
            if (p <= 0 && BASE_COST.hasOwnProperty(k)) {
                p = int(BASE_COST[k]);
                var vimFallback:int = vimNow();
                ok = vimFallback < 0 || vimFallback >= p;
            }
            c = {p: p, ok: ok};
            if (p > 0) {
                prices[k] = c;
            }
            return afford(c);
        }

        // whether the vim is there now (the price stays cached; the vim doesn't)
        private function afford(c:Object):Object {
            if (c.p >= 0) {
                var vim:int = vimNow();
                if (vim >= 0) {
                    c.ok = vim >= c.p;
                }
            }
            return c;
        }

        private function vimNow():int {
            var f:TextField = shop.mcAvailGold as TextField;
            var v:int = f != null ? digits(f.text) : -1;
            if (v >= 0) {
                return v;
            }
            if (stage != null) {
                var pbus:Object = stage.getChildByName("__dgPingBus");
                if (pbus != null && pbus.hasOwnProperty("curVim") && int(pbus["curVim"]) >= 0) {
                    return int(pbus["curVim"]);
                }
            }
            return -1;
        }

        private static function setLabelColor(t:TextField, rgb:uint):void {
            if (t == null) {
                return;
            }
            t.textColor = rgb;
            var fmt:TextFormat = t.defaultTextFormat;
            if (fmt != null) {
                fmt.color = rgb;
                t.defaultTextFormat = fmt;
                t.setTextFormat(fmt);
            }
        }

        private function refreshLivePrices():void {
            if (liveItems.length == 0) {
                return;
            }
            for each (var it:Object in liveItems) {
                if (it.kind == "cell") {
                    priceOn(it.c);
                    continue;
                }
                var p:Object = price(String(it.k));
                var np:int = int(p.p);
                var cant:Boolean = !p.ok && !Boolean(it.own);
                if (np == int(it.p) && cant == Boolean(it.cant)) {
                    continue;
                }
                it.p = np;
                it.cant = cant;
                if (it.kind == "card") {
                    setLabelColor(it.nm as TextField, cant ? MUTED : WHITE);
                    var prs:Sprite = it.pr as Sprite;
                    if (prs != null) {
                        clear(prs);
                        if (np >= 0) {
                            var tag:Sprite = priceTag(String(np), !cant, 12);
                            tag.x = Math.round((Number(it.w) - tagW) / 2);
                            prs.addChild(tag);
                        }
                    }
                }
            }
        }

        private static function digits(s:String):int {
            var d:String = Str.keep(s, Str.DIGITS);
            return d == "" ? -1 : int(d);
        }

        private static function stripHtml(s:String):String {
            return Str.plain(s);
        }

        // key -> how many the player holds (the six item slots and the two consumable slots)
        private function held():Object {
            var h:Object = {};
            for each (var n:String in HOLDS) {
                try {
                    var s:Object = shop[n];
                    var ic:String = s != null && s.mcIcon != null ? String(s.mcIcon.Resource) : "";
                    var k:String = keyOfIcon(ic);
                    if (k != "") {
                        h[k] = int(h[k]) + 1;
                    }
                } catch (err:Error) {
                }
            }
            return h;
        }

        // an icon as the game names it (a resource name or a path) -> our key
        private function keyOfIcon(ic:String):String {
            if (ic == null || ic == "" || ic == "null") {
                return "";
            }
            if (iconKey[ic] is String) {
                return iconKey[ic];
            }
            var k:String = key(ic);
            if (iconKey[k] is String) {
                return iconKey[k];
            }
            return items[k] != null ? k : "";
        }

        // what is held (not the vim: that changes every second and would redraw everything)
        private function heldSignature():String {
            var s:String = "";
            for each (var n:String in HOLDS) {
                try {
                    s += "|" + String(shop[n].mcIcon.Resource);
                } catch (err:Error) {
                }
            }
            return s;
        }

        // what the game shows as selected: the icon in Current selection
        private function selectedKey():String {
            try {
                var si:Object = shop.mcSelIcon;
                if (si != null && si.visible) {
                    var ic:String = String(si.Resource);
                    var sk:String = keyOfIcon(ic);
                    return sk != "" ? sk : sel;
                }
                var tip:DisplayObject = shop.mcSelToolTip as DisplayObject;
                if (tip != null && tip.visible && sel != "") {
                    return sel; // the game shows our pick's tip but no icon we know
                }
            } catch (err:Error) {
            }
            return "";
        }

        // A press on the search's X empties the box and takes the focus off it; the next word needed a click first. The box
        // gets the focus back here, after that press. Only for a real press: clearSearch's own doesn't bubble.
        private var clearHeard:DisplayObject = null;
        private var boxHeard:DisplayObject = null;
        private var clearedAt:int = -1;
        private var boxFocus:Boolean = false;

        private function keepTyping():void {
            var box:DisplayObjectContainer = shop.getChildByName(SEARCH_BOX) as DisplayObjectContainer;
            if (box == null || box.numChildren < 3) {
                return;
            }
            if (clearHeard != box.getChildAt(2)) {
                clearHeard = box.getChildAt(2);
                clearHeard.addEventListener(MouseEvent.MOUSE_DOWN, function (e:MouseEvent):void {
                    clearedAt = e.bubbles ? getTimer() : -1;
                }, false, 10, false); // before the box's own, which ends the event
            }
            if (boxHeard != box.getChildAt(1)) {
                boxHeard = box.getChildAt(1);
                boxHeard.addEventListener(FocusEvent.FOCUS_IN, function (e:Event):void { boxFocus = true; }, false, 0, false);
                boxHeard.addEventListener(FocusEvent.FOCUS_OUT, function (e:Event):void { boxFocus = false; }, false, 0, false);
            }
            if (clearedAt >= 0) {
                var late:Boolean = getTimer() - clearedAt > 500; // the shop was closed in between
                clearedAt = -1;
                if (!late && stage != null) {
                    stage.focus = box.getChildAt(1) as InteractiveObject;
                }
            }
        }

        private function searchText():String {
            var box:DisplayObjectContainer = shop.getChildByName(SEARCH_BOX) as DisplayObjectContainer;
            if (box == null || box.numChildren < 3 || !box.getChildAt(2).visible) {
                return ""; // its clear button shows while a search is on
            }
            var f:TextField = box.getChildAt(1) as TextField;
            return f != null ? Str.trim(f.text) : "";
        }

        // With an empty slot picked (by a click, or by ShopRefund after a refund) the game buys into that slot at the full
        // price, without the owned part taken off: it refuses an upgrade the shop shows as affordable, or takes too much.
        // The game drops the picked slot on a change of its tab, so there and back.
        private function noSlot():void {
            try {
                var now:uint = shop.mcSearchTab.visible ? 3 : shop.mcConsumablesTab.visible ? 2 : 1;
                var other:uint = now == 1 ? 2 : 1; // typed: the game drops the call without a word if it gets an int
                ExternalInterface.call("MaxisItemShop.OnTabChanged", other);
                ExternalInterface.call("MaxisItemShop.OnTabChanged", now);
            } catch (err:Error) {
                oops("slot", err);
            }
        }

        // a click: the game's own calls, as its lists make them
        private function select(k:String, buy:Boolean):Boolean {
            var r:Object = rows[k];
            var it:Object = items[k];
            if (r == null || it == null) {
                return false;
            }
            own = "";
            if (price(k).p < int(BASE_COST[k])) {
                noSlot();
            }
            var fn:String = it.t == 3 ? "MaxisItemShop.OnConsClicked" : "MaxisItemShop.OnItemClicked";
            var ok:Object = ExternalInterface.call(fn, r.id);
            if (!ok) {
                // The game says no to the item it still holds as its pick once it no longer offers it to buy (after a
                // purchase, or with an owned item up to sell), and the click did nothing. It takes it again after another
                for (var o:String in rows) {
                    if (o != k && items[o] != null && (items[o].t == 3) == (it.t == 3)) {
                        ExternalInterface.call(fn, rows[o].id);
                        ok = ExternalInterface.call(fn, r.id);
                        break;
                    }
                }
            }
            if (ok) {
                shop.ShowSelectedItem(String(r.assetID), String(r.icon));
                sel = k;
                if (bus != null) {
                    bus.selKey = sel;
                    bus.selAsset = assetOf(sel);
                }
            }
            if (buy && (shop.mcOOR == null || shop.mcOOR.visible == false)) {
                ExternalInterface.call("MaxisItemShop.OnBuySellClicked");
            }
            prices = {};
            return ok == true;
        }

        // ---- drawing ----

        private var hNow:Object = {};

        private function classicOn():Boolean {
            return tab == "items" && view == "classic" && tree < 0 && query == "";
        }

        private function draw():void {
            iconGen++;
            freeIcons(); // every pooled picture leaves its old parent before that parent is dropped
            liveItems = [];
            shownCells = [];
            units = [];
            links = [];
            hNow = held();
            clear(tabsBox);
            clear(strip);
            clear(railBody);
            clear(midBody);
            clear(side);
            midBody.addChild(linkBox);
            rail.visible = tab == "items";
            try {
                drawPanes();
            } catch (err:Error) {
                oops("pane " + tab + "/" + tree + "/" + view, err);
            }
            try {
                midScroll = Math.max(0, Math.min(midScroll, midMax));
                if (seek != "") {
                    toSeek();
                }
                showUnits();
                marks();
            } catch (err2:Error) {
                oops("fit", err2);
            }
            infoDrawn = "";
        }

        private function drawPanes():void {
            midMax = 0;
            say1(side, "Current selection", 15, KEY, 764, 137.5);
            if (tab != "items") {
                head("Consumables", 190, 13);
                drawCons();
                return;
            }
            drawTabs();
            if (tree < 0) {
                drawToggle();
            }
            drawRail();
            if (query != "") {
                drawMatches(searchHit, 4);
            } else if (tree >= 0) {
                drawTree(tree);
            } else if (view == "classic") {
                drawClassic();
            } else if (filtering()) {
                drawMatches(matches, 3);
            } else {
                drawAll();
            }
        }

        private function head(s:String, x:Number, size:Number = 11.5):TextField {
            var t:TextField = txt(size, LABEL);
            t.text = s.toUpperCase();
            t.x = x;
            t.y = 128;
            t.width = 400;
            strip.addChild(t);
            return t;
        }

        // a text of its own in p (ShopKit.put says what x and y mean)
        private static function say1(p:Sprite, s:String, size:Number, rgb:uint, x:Number, y:Number, at:int = -1):TextField {
            var t:TextField = txt(size, rgb);
            ShopKit.put(t, s, size, rgb, x, y, at);
            p.addChild(t);
            return t;
        }

        // a frame of the shop's own art in s, drawn anew
        private static function nine(s:Shape, r:Rectangle, sx:Number, sy:Number, dx:Number, dy:Number, w:Number, h:Number):Shape {
            box(s.graphics, 0, 0, w, h, 0, 0); // its size until the art is in
            withAtlas(function (bd:BitmapData):void {
                s.graphics.clear();
                ShopKit.nine(s.graphics, bd, r, sx, sy, dx, dy, w, h);
            });
            return s;
        }

        // the second row of tabs: All, then the six Basic items with their pictures
        private function drawTabs():void {
            for (var i:int = -1; i < BASES.length; i++) {
                var w:Number = i < 0 ? 58 : 108;
                var on:Boolean = query == "" ? tree == i : i < 0;
                var b:Sprite = new Sprite();
                b.x = i < 0 ? 12 : 74 + i * 112;
                b.y = 120;
                b.addChild(nine(new Shape(), on ? A_TAB_ON : A_TAB, 8, 4, 8, 4, w, on ? 38 : 35));
                var l:TextField = txt(13.5, KEY);
                var s:String = i < 0 ? "All" : String(items[BASES[i]].name); // our table's plain name
                var lw:Number = ShopKit.put(l, s, 13.5, on ? ACCENT : KEY, 0, 17.5);
                var at:Number = (w - lw - (i < 0 ? 0 : 27)) / 2;
                if (i >= 0) {
                    addArt(b, BASES[i], at, 7.5, 20);
                    at += 27;
                }
                l.x += at;
                b.addChild(l);
                button(b, tabPick(i));
                glowOn(b);
                tabsBox.addChild(b);
            }
        }

        // a button gets lighter under the mouse
        private static const LIGHT:ColorTransform = new ColorTransform(1.35, 1.35, 1.35, 1);
        private static const PLAIN:ColorTransform = new ColorTransform();
        private static function glowOn(b:Sprite):void {
            b.addEventListener(MouseEvent.ROLL_OVER, function (e:MouseEvent):void { b.transform.colorTransform = LIGHT; });
            b.addEventListener(MouseEvent.ROLL_OUT, function (e:MouseEvent):void { b.transform.colorTransform = PLAIN; });
        }

        private function tabPick(i:int):Function {
            return function ():void {
                clearSearch();
                toTree(i);
                midScroll = 0;
                drawn = "";
                if (i >= 0) {
                    own = "";
                    if (pathHere(sel) == null) {
                        select(BASES[i], false); // the tab's own item comes up, not one that isn't on this page
                    }
                } else {
                    seek = sel;
                }
            };
        }

        // The page follows an item picked outside it (a builds row, a tab): scrolled to where it shows, its family from the
        // top if that fits. An item the page doesn't hold (a search, a filter, another family) opens its own tree.
        private var seek:String = "";

        private function toSeek():void {
            var k:String = seek, at:Object = null, c:Object;
            seek = "";
            if (tab != "items" || k == "" || items[k] == null || items[k].t > 2) {
                return;
            }
            for each (c in shownCells) {
                if (c.k == k && (at == null || c.y < at.y)) {
                    at = c;
                }
            }
            if (at == null) {
                clearSearch();
                filt = -1;
                grp = "";
                toTree(BASES.indexOf(treeOf(k)));
                midScroll = 0;
                drawn = "";
                return;
            }
            if (fits(at.y, at.h)) {
                return;
            }
            var top:Number = at.y, to:Number = midMax;
            for each (c in shownCells) {
                if (c.fam == at.fam && c.y < top) {
                    top = c.y;
                }
            }
            if (at.y + at.h > top + MID_H) {
                top = at.y;
            }
            for each (var u:Number in units) {
                if (u <= top + 0.5 && (to > top + 0.5 || u > to)) {
                    to = u;
                }
            }
            midScroll = Math.min(to, midMax);
        }

        // a guide's item opened from the Guides tab: its Basic item's tree, scrolled to the top
        private function showItem(k:String):void {
            if (items[k] == null) {
                return;
            }
            clearSearch();
            if (items[k].t < 3) {
                var b:String = treeOf(k);
                toTree(BASES.indexOf(b));
            }
            sel = k;
            own = "";
            midScroll = 0;
            drawn = "";
        }

        // An owned item clicked in its inventory slot while Items is open: what it builds into comes up, in its Basic
        // item's tree, or in Classic's columns when Classic is the view. The game's own handler still selects the slot
        // for selling. On Guides and Consumables the page stays.
        private function slotClicker(n:String):Function {
            return function (e:MouseEvent):void {
                if (e.ctrlKey || e.altKey || isRightButton(e)) {
                    return; // the team ping, and the game's own right click
                }
                try {
                    showOwned(keyOfIcon(String(shop[n].mcIcon.Resource)));
                } catch (err:Error) {
                    oops("slot " + n, err);
                }
            };
        }

        private function showOwned(k:String):void {
            if (k == "" || items[k] == null || items[k].t > 2 || String(bus.tab) != "items") {
                return;
            }
            clearSearch();
            own = k;
            ownSel = sel;
            if (tree < 0 && view == "classic") {
                clearTicks();
                cpB = cpA = ""; // picked afresh: a second click on a Basic item would close it
                classicPick(k);
            } else if (tree < 0 || !pathSet(k)[BASES[tree]]) { // an item of two trees stays in the one that is open
                toTree(BASES.indexOf(treeOf(k)));
            }
            midScroll = 0;
            drawn = "";
        }

        private function clearSearch():void {
            var box:DisplayObjectContainer = shop.getChildByName(SEARCH_BOX) as DisplayObjectContainer;
            if (box != null && box.numChildren > 2 && box.getChildAt(2).visible) {
                // ShopInfoPing's own clear button puts its lists and placeholder back; it listens for the press, so a
                // CLICK did nothing and the results came back over the tab that was picked
                box.getChildAt(2).dispatchEvent(new MouseEvent(MouseEvent.MOUSE_DOWN, false));
            }
            query = "";
        }

        private static function groupRgb(g:String):uint {
            for each (var a:Array in GROUPS) {
                if (a[0] == g) {
                    return uint(a[2]);
                }
            }
            return 0x8A8170;
        }

        // Grid / Classic (only on All)
        private function drawToggle():void {
            for each (var v:Array in [["grid", "Grid", 410], ["classic", "Classic", 466]]) {
                var on:Boolean = view == v[0];
                var b:Sprite = new Sprite();
                b.x = Number(v[2]);
                b.y = 81;
                b.addChild(nine(new Shape(), on ? A_BTN_ON : A_BTN_OFF, 5, 5, 4, 4, 52, 35));
                say1(b, String(v[1]), 12, on ? WHITE : 0xDDD5C5, 26, 17.5, ShopKit.CENTER);
                button(b, viewPick(String(v[0])));
                glowOn(b);
                strip.addChild(b);
            }
        }

        private function viewPick(v:String):Function {
            return function ():void {
                if (v != view) { // the two filter columns work differently: each view starts without a filter
                    filt = -1;
                    grp = "";
                    clearTicks();
                }
                view = v;
                own = "";
                cpB = cpA = "";
                classicSel = ""; // Classic picks up the present selection
                midScroll = 0;
            };
        }

        // ---- FILTER BY STAT ----

        private function drawRail():void {
            say1(railBody, "Filter by stat", 12.5, FAINT, 8, 11);
            var gi:int, i:int, y:Number;
            if (classicRail()) {
                // the original shop's filter column: each group a header that opens and closes, its stats with tick
                // boxes; a stat no item left in the lists has is grey
                y = 26;
                for (gi = 0; gi < GROUPS.length; gi++) {
                    var open:Boolean = railOpen[gi] == 1;
                    railHead(String(GROUPS[gi][1]), gi, open, y);
                    y += 30;
                    for (i = 0; open && i < FILTERS.length; i++) {
                        if (FILTERS[i][0] == GROUPS[gi][0]) {
                            tickRow(String(FILTERS[i][1]), i, y);
                            y += 20;
                        }
                    }
                    y += open ? 6 : 0;
                }
                return;
            }
            railRow("All items", -1, "", 22, 20, 0);
            y = 42;
            for (gi = 0; gi < GROUPS.length; gi++) {
                var g:Array = GROUPS[gi] as Array;
                say1(railBody, String(g[1]), 14, KEY, 8, y + 13);
                y += 26;
                railRow("All " + String(g[1]).toLowerCase(), -1, String(g[0]), y, 19, uint(g[2]));
                y += 19;
                for (i = 0; i < FILTERS.length; i++) {
                    if (FILTERS[i][0] == g[0]) {
                        railRow(String(FILTERS[i][1]), i, "", y, 19, uint(g[3]));
                        y += 19;
                    }
                }
            }
        }

        private var midMax:Number = 0;

        // a Classic group header: a triangle that points right when closed and down when open
        private function railHead(label:String, gi:int, open:Boolean, y:Number):void {
            var b:Sprite = new Sprite();
            b.y = y;
            b.addChild(nine(new Shape(), A_BTN_OFF, 5, 5, 4, 4, RAIL_W, 26));
            var tr:Shape = new Shape();
            tr.graphics.beginFill(0x56C4B6);
            if (open) {
                tr.graphics.moveTo(8, 9.5);
                tr.graphics.lineTo(18, 9.5);
                tr.graphics.lineTo(13, 16.5);
                tr.graphics.lineTo(8, 9.5);
            } else {
                tr.graphics.moveTo(8, 8);
                tr.graphics.lineTo(15, 13);
                tr.graphics.lineTo(8, 18);
                tr.graphics.lineTo(8, 8);
            }
            tr.graphics.endFill();
            b.addChild(tr);
            say1(b, label, 14, open ? ACCENT : KEY, 25, 13);
            button(b, function ():void {
                railOpen[gi] = open ? 0 : 1;
                for (var i:int = 0; i < FILTERS.length; i++) {
                    if (FILTERS[i][0] == GROUPS[gi][0]) {
                        delete ticks[i];
                    }
                }
                filterChanged();
            });
            glowOn(b);
            railBody.addChild(b);
        }

        // a Classic stat with its tick box
        private function tickRow(label:String, f:int, y:Number):void {
            var on:Boolean = ticks[f] === true;
            var can:Boolean = on || anyWith(f);
            var b:Sprite = new Sprite();
            b.y = y;
            var gr:Graphics = b.graphics;
            box(gr, 0, 0, RAIL_W, 20, 0, 0.01);
            box(gr, 8, 3.5, 13, 13, on ? ACCENT : 0x6D6550);
            box(gr, 9, 4.5, 11, 11, 0x14110F);
            if (on) {
                box(gr, 11, 6.5, 7, 7, ACCENT);
            }
            say1(b, label, 13, on ? ACCENT : can ? ROW : 0x6F695F, 29, 10);
            if (can) {
                button(b, function ():void {
                    if (on) {
                        delete ticks[f];
                    } else {
                        ticks[f] = true;
                    }
                    filterChanged();
                });
            }
            railBody.addChild(b);
        }

        // a Classic filter was changed: the columns show what matches, not the picked item's path (as in the original)
        private function filterChanged():void {
            cpB = cpA = "";
            own = "";
            classicSel = sel;
            midScroll = 0;
        }

        // would any item stay if this stat were ticked too?
        private function anyWith(f:int):Boolean {
            for (var t:int = 0; t < 3; t++) { // the lists, not items: that one always holds the Lightning items
                for each (var k:String in tiers[t]) {
                    if (items[k].tags.indexOf(f.toString(16)) >= 0 && matches(items[k])) {
                        return true;
                    }
                }
            }
            return false;
        }

        private function ticked():Array {
            var l:Array = [];
            for (var i:int = 0; i < FILTERS.length; i++) {
                if (ticks[i] === true) {
                    l.push(i);
                }
            }
            return l;
        }

        private function clearTicks():void {
            railOpen = [0, 0, 0];
            ticks = {};
        }

        private function classicRail():Boolean {
            return view == "classic" && tree < 0;
        }

        // another tab; between Classic and a family tab the filter column changes, so it starts without a filter
        private function toTree(i:int):void {
            if (view == "classic" && (i < 0) != (tree < 0)) {
                filt = -1;
                grp = "";
                clearTicks();
            }
            tree = i;
        }

        private function filtering():Boolean {
            return classicRail() ? railOpen.indexOf(1) >= 0 : filt >= 0 || grp != "";
        }

        // a filter: its dot, its name, and a band behind the one that is on
        private function railRow(label:String, f:int, g:String, y:Number, h:Number, dot:uint):void {
            var on:Boolean = f >= 0 ? filt == f : (g != "" ? grp == g && filt < 0 : filt < 0 && grp == "");
            var b:Sprite = new Sprite();
            b.y = y;
            box(b.graphics, 0, 0, RAIL_W, h, 0, 0.01);
            var over:Shape = new Shape();
            box(over.graphics, 0, 0, RAIL_W, h, 0xFFFFFF, 0.05);
            over.visible = false;
            b.addChild(over);
            if (on) {
                var m:Matrix = new Matrix();
                m.createGradientBox(RAIL_W, h, 0, 0, 0);
                b.graphics.beginGradientFill(GradientType.LINEAR, [0x1F4A46, 0x15201F], [1, 0], [0, 255], m);
                b.graphics.drawRect(0, 0, RAIL_W, h);
                b.graphics.endFill();
                box(b.graphics, 0, 0, 2, h, ACCENT);
            }
            if (dot != 0) {
                b.graphics.beginFill(dot);
                b.graphics.drawCircle(12, h / 2, 4);
                b.graphics.endFill();
            }
            say1(b, label, 13, ROW, dot != 0 ? 24 : 8, h / 2);
            button(b, function ():void {
                // the one that is on goes off
                filt = on ? -1 : f;
                grp = on || f >= 0 ? "" : g;
                midScroll = 0;
            });
            if (!on) {
                b.addEventListener(MouseEvent.ROLL_OVER, function (e:MouseEvent):void { over.visible = true; });
                b.addEventListener(MouseEvent.ROLL_OUT, function (e:MouseEvent):void { over.visible = false; });
            }
            railBody.addChild(b);
        }

        private function matches(it:Object):Boolean {
            if (classicRail()) {
                for (var gi:int = 0; gi < GROUPS.length; gi++) {
                    if (railOpen[gi] == 1 && it.grp.indexOf(GROUPS[gi][0]) < 0) {
                        return false;
                    }
                }
                for each (var f:int in ticked()) {
                    if (it.tags.indexOf(f.toString(16)) < 0) {
                        return false;
                    }
                }
                return true;
            }
            if (filt >= 0 && it.tags.indexOf(filt.toString(16)) < 0) {
                return false;
            }
            if (grp != "" && it.grp.indexOf(grp) < 0) {
                return false;
            }
            return true;
        }

        private function searchHit(it:Object):Boolean {
            var q:String = query.toLowerCase();
            var hay:String = (nameOf(it.k) + " " + it.name + " " + it.stats.join(" ")).toLowerCase();
            for (var i:int = 0; i < it.tags.length; i++) {
                hay += " " + String(FILTERS[parseInt(it.tags.charAt(i), 16)][1]).toLowerCase();
            }
            return hay.indexOf(q) >= 0 && matches(it);
        }

        // ---- the centre ----

        // All: a family after the other. Its Basic item is the header; each Advanced item has a row of its own, with
        // what it builds into beside it.
        private function drawAll():void {
            var y:Number = 0;
            for (var fi:int = 0; fi < BASES.length; fi++) {
                var b:String = BASES[fi];
                bar(b, fi, y);
                var under:Number = y + 31;
                var first:Number = y;
                y += 36;
                var advs:Array = items[b].into;
                for (var i:int = 0; i < advs.length; i++) {
                    var a:String = advs[i];
                    var legs:Array = items[a].into;
                    var n:int = Math.ceil(legs.length / 3);
                    var c:Number = y + 18;
                    var l:Object = link(a, true);
                    l.segs.push([4, under, 4, c + 2 - under, -1, 0], [4, c - 2, 13, 4, y, 36]);
                    cell(a, fi, 17, y, 121, 36, 26, 5, 12.2, 7, 12);
                    if (legs.length > 0) {
                        var r:Object = link(a, false);
                        r.segs.push([138, c - 2, 34, 4, y, 36]);
                        if (n > 1) {
                            r.segs.push([150, c - 2, 4, 44, y, 76], [150, c + 38, 22, 4, y + 40, 36]);
                        }
                        for (var j:int = 0; j < legs.length; j++) {
                            var ry:Number = y + int(j / 3) * 40;
                            cell(legs[j], fi, 178 + (j % 3) * 125, ry, 121, 36, 26, 5, 12.2, 7, 12);
                            if (j % 3 == 0) {
                                r.heads.push([166, ry + 11, 174, ry + 18, 166, ry + 25, ry, 36]);
                            }
                        }
                    }
                    for (var s:int = 0; s < Math.max(1, n); s++) {
                        if (i > 0 || s > 0) {
                            units.push(y + s * 40);
                        }
                    }
                    y += Math.max(1, n) * 40 + 3;
                }
                units.push(first);
                y += 11;
            }
            room(y - 18);
        }

        // a tier as the game orders it: the Basic items' list, then each item's own list of what it builds into
        private function inOrder(t:int):Array {
            if (t == 0 || t == 3) {
                return tiers[t];
            }
            var l:Array = [];
            for each (var k:String in inOrder(t - 1)) {
                for each (var c:String in items[k].into) {
                    if (l.indexOf(c) < 0) {
                        l.push(c);
                    }
                }
            }
            return l;
        }

        // a filter or a search: only what matches, by tier
        private function drawMatches(fits:Function, tierCount:int):void {
            var y:Number = 0;
            for (var t:int = 0; t < tierCount; t++) {
                var l:Array = [];
                for each (var k:String in inOrder(t)) {
                    if (fits(items[k])) {
                        l.push(k);
                    }
                }
                if (l.length == 0) {
                    continue;
                }
                var h:Sprite = new Sprite();
                noHit(h);
                h.y = y;
                box(h.graphics, 0, 0, MID_W, 28, 0x4B4334);
                shade(h.graphics, 1, 1, MID_W - 2, 26, 0x2B2620, 0x1B181A, 255);
                say1(h, t < 3 ? String(TIER_NAME[t]) : "Consumables", 13.5, NAME_RGB[t], 6, 14);
                midBody.addChild(h);
                extents.push({o: h, y: y, h: 28});
                units.push(y);
                y += 33;
                for (var i:int = 0; i < l.length; i++) {
                    cell(l[i], familyOf(l[i]), Math.round(i % 4 * 142.67), y + int(i / 4) * 40, 121, 36, 26, 5, 12.2, 7, 12);
                    if (i % 4 == 0 && i > 0) {
                        units.push(y + int(i / 4) * 40);
                    }
                }
                y += Math.ceil(l.length / 4) * 40 + 8;
            }
            if (y == 0) {
                say1(midBody, "Nothing matches this search.", 13.5, SOFT, 8, 12.7);
            }
            room(y - 12);
        }

        // Classic, as in 2014: nothing picked, the Basic items only; a click opens the next column, green to what the item
        // builds into, brown back. With a filter the Basic items that don't match go dark and the other columns hold only
        // what matches.
        private static const COLS:Array = [0, 199, 399];
        private function drawClassic():void {
            var filtered:Boolean = filtering();
            var path:Boolean = cpB != "" && !filtered;
            var fits:Function = function (k:String, ...z):Boolean { return matches(items[k]); };
            var lists:Array = [tiers[0],
                path ? items[cpB].into : (filtered ? inOrder(1).filter(fits) : []),
                path && cpA != "" ? items[cpA].into : (filtered ? inOrder(2).filter(fits) : [])];
            var off:Array = [0, 0, 0];
            if (path) {
                off[1] = clampCol((lists[0] as Array).indexOf(cpB) + 0.5 - lists[1].length / 2, lists[1].length);
                if (cpA != "") {
                    off[2] = clampCol(off[1] + (lists[1] as Array).indexOf(cpA) + 0.5 - lists[2].length / 2, lists[2].length);
                }
            }
            var bottom:Number = 0;
            var rows1:int = 0;
            for (var c:int = 0; c < 3; c++) {
                var h:Sprite = new Sprite();
                noHit(h);
                say1(h, String(TIER_NAME[c]), 15, NAME_RGB[c], COLS[c] + 75, 13.25, ShopKit.CENTER);
                midBody.addChild(h);
                extents.push({o: h, y: 0, h: 30});
                var l:Array = lists[c];
                for (var i:int = 0; i < l.length; i++) {
                    var k:String = l[i];
                    var ry:Number = 30 + (i + off[c]) * 56;
                    var o:Object = cell(k, familyOf(k), COLS[c], ry, 150, 48, 36, 6, 13.4, 9, 13);
                    o.on = path && (k == cpB || k == cpA);
                    o.dim = filtered && !matches(items[k]);
                    bottom = Math.max(bottom, ry + 48);
                }
                rows1 = Math.max(rows1, l.length);
            }
            units.push(0);
            for (var u:int = 1; u < rows1; u++) {
                units.push(30 + u * 56);
            }
            if (path) {
                var bi:int = (lists[0] as Array).indexOf(cpB);
                if (cpA == "") {
                    for (var ai:int = 0; ai < lists[1].length; ai++) {
                        classicLink(0, bi, ai + off[1], GREEN, true);
                    }
                } else {
                    var at:Number = (lists[1] as Array).indexOf(cpA) + off[1];
                    classicLink(0, bi, at, BROWN, false);
                    for (var li:int = 0; li < lists[2].length; li++) {
                        classicLink(1, at, li + off[2], GREEN, true);
                    }
                }
            }
            room(bottom);
        }

        // a column starts where its picked item's branch is centred, but inside the seven rows that fit
        private static function clampCol(at:Number, n:int):Number {
            return Math.max(0, Math.min(7 - n, at));
        }

        private function classicLink(c:int, from:Number, to:Number, rgb:uint, arrow:Boolean):void {
            var x0:Number = COLS[c] + 150, x1:Number = COLS[c + 1] - 3, m:Number = x0 + 20;
            var p:Number = 54 + from * 56, q:Number = 54 + to * 56;
            var l:Object = link("", false);
            l.rgb = rgb;
            l.segs.push([x0, p - 2, m + 2 - x0, 4, p - 24, 48], [m - 2, Math.min(p, q) - 2, 4, Math.abs(q - p) + 4, -1, 0],
                [m - 2, q - 2, x1 - (arrow ? 3 : 0) - m + 2, 4, q - 24, 48]);
            if (arrow) {
                l.heads.push([x1 - 9, q - 7, x1 - 1, q, x1 - 9, q + 7, q - 24, 48]);
            }
        }

        private function classicPick(k:String):void {
            var it:Object = items[k];
            if (it.t == 0) {
                if (cpB == k && cpA == "") {
                    cpB = "";
                } else {
                    cpB = k;
                }
                cpA = "";
            } else if (it.t == 1) {
                cpB = (it.frm as Array).indexOf(cpB) >= 0 ? cpB : firstOf(it.frm);
                cpA = k;
            } else if (it.t == 2) {
                if (cpA != "" && (it.frm as Array).indexOf(cpA) >= 0) {
                    return;
                }
                cpA = firstOf(it.frm);
                var ai:Object = items[cpA];
                cpB = ai != null && (ai.frm as Array).indexOf(cpB) >= 0 ? cpB : (ai != null ? firstOf(ai.frm) : "");
            }
        }

        private function firstOf(l:Array):String {
            var c:Array = l.slice();
            c.sort(function (a:String, b:String):int { return items[a].ord - items[b].ord; });
            return c.length > 0 ? c[0] : "";
        }

        // a family tab: the Basic item on top, its Advanced items below it, and under each one what it builds into, every
        // item in its own box on a side line (so they read as choices, not as steps)
        private function drawTree(fi:int):void {
            var b:String = BASES[fi];
            var advs:Array = items[b].into;
            var n:int = advs.length;
            var five:Boolean = n > 4;
            var gap:Number = five ? 4 : 6, tw:Number = five ? 106 : 132, ind:Number = five ? 10 : 12, th:Number = five ? 36 : 50;
            var pad:Number = five ? 5 : 6, pic:Number = th - 2 * pad, fs:Number = five ? 10.3 : 11.5;
            var g1:Number = five ? 44 : 40, g2:Number = five ? 16 : 14, rg:Number = five ? 14 : 12;
            var tg:Number = five ? 6 : 8, ps:Number = five ? 11 : 12;
            var deep:int = 0;
            for each (var d:String in advs) {
                deep = Math.max(deep, items[d].into.length);
            }
            if (deep > 1) { // Energy's six in a Lightning game stand closer
                rg = Math.min(rg, Math.floor((MID_H - 4 - th * (deep + 2) - g1 - g2) / (deep - 1)));
            }
            var x0:Number = Math.floor((MID_W - n * tw - gap * (n - 1)) / 2);
            var y0:Number = Math.round((MID_H - th * (deep + 2) - g1 - g2 - rg * (deep - 1)) / 2);
            var y1:Number = y0 + th + g1, y2:Number = y1 + th + g2;
            var c:Number = x0 + (n * tw + gap * (n - 1)) / 2;
            cell(b, fi, Math.round(c - tw / 2), y0, tw, th, pic, pad, fs, tg, ps);
            for (var i:int = 0; i < n; i++) {
                var x:Number = x0 + i * (tw + gap), m:Number = x + tw / 2, bend:Number = y0 + th + 18;
                cell(advs[i], fi, x, y1, tw, th, pic, pad, fs, tg, ps);
                var l:Object = link(advs[i], true);
                l.segs.push([c - 2, y0 + th, 4, 20, -1, 0], [Math.min(c, m) - 2, bend - 2, Math.abs(m - c) + 4, 4, -1, 0],
                    [m - 2, bend - 2, 4, y1 - 4 - bend + 2, -1, 0]);
                l.heads.push([m - 7, y1 - 10, m, y1 - 3, m + 7, y1 - 10, 0, 0]);
                var legs:Array = items[advs[i]].into;
                for (var j:int = 0; j < legs.length; j++) {
                    var y:Number = y2 + j * (th + rg), s:Number = x + (five ? 4 : 5);
                    cell(legs[j], fi, x + ind, y, tw - ind, th, pic, pad, fs, tg, ps);
                    var r:Object = link(advs[i], false, legs[j]);
                    r.segs.push([s - 2, y1 + th, 4, y + th / 2 + 2 - y1 - th, -1, 0], [s - 2, y + th / 2 - 2, x + ind - s + 2, 4, -1, 0]);
                }
            }
        }

        // ---- the lines ----
        // One shape for all of them, drawn anew when the mouse, the pick or the scroll changes what they show: green leads
        // to what an item builds into, brown back to its Basic item, dark is off the path.
        private static const GREEN:uint = 0x3F7A35, BROWN:uint = 0x9A6317, UNLIT:uint = 0x1D2B1B;
        private var links:Array = [];      // {a, c: the items at its ends, back: it comes from the Basic item, rgb, segs, heads}
        private var linkBox:Sprite = null, linkShape:Shape = null;

        private function link(a:String, back:Boolean, c:String = ""):Object {
            var l:Object = {a: a, c: c, back: back, rgb: 0, segs: [], heads: []}; // segs: x, y, w, h, then its row (y, h; -1: cut)
            links.push(l);
            return l;
        }

        private function paintLinks(p:Object, k:String):void {
            var g:Graphics = linkShape.graphics;
            g.clear();
            for (var lit:int = 0; lit < 2; lit++) { // the lit ones over the dark ones
                for each (var l:Object in links) {
                    var on:Boolean = p == null || l.a == "" || (p[l.a] === true && (l.c == "" || p[l.c] === true));
                    if (on != (lit == 1)) {
                        continue;
                    }
                    var rgb:uint = l.rgb != 0 ? uint(l.rgb) :
                        !on ? UNLIT : p != null && l.back && items[k].t > 0 ? BROWN : GREEN;
                    for each (var s:Array in l.segs) {
                        if (s[4] >= 0) {
                            if (fits(s[4], s[5])) {
                                box(g, s[0], s[1], s[2], s[3], rgb);
                            }
                        } else {
                            var top:Number = Math.max(s[1], midScroll), end:Number = Math.min(s[1] + s[3], midScroll + MID_H);
                            box(g, s[0], top, s[2], end - top, rgb);
                        }
                    }
                    for each (var h:Array in l.heads) {
                        if (fits(h[6], h[7])) {
                            arrow(g, h[0], h[1], h[2], h[3], h[4], h[5], 1.75, rgb);
                        }
                    }
                }
            }
        }

        // an open arrowhead through three points, r to each side of its line, its tip pointed
        private static function arrow(g:Graphics, x0:Number, y0:Number, x1:Number, y1:Number, x2:Number, y2:Number, r:Number,
                                      rgb:uint):void {
            var d:Number = Math.sqrt((x1 - x0) * (x1 - x0) + (y1 - y0) * (y1 - y0));
            var e:Number = Math.sqrt((x2 - x1) * (x2 - x1) + (y2 - y1) * (y2 - y1));
            var ax:Number = -(y1 - y0) / d, ay:Number = (x1 - x0) / d, bx:Number = -(y2 - y1) / e, by:Number = (x2 - x1) / e;
            var k:Number = r / (1 + ax * bx + ay * by), tx:Number = (ax + bx) * k, ty:Number = (ay + by) * k;
            g.beginFill(rgb);
            g.moveTo(x0 + ax * r, y0 + ay * r);
            g.lineTo(x1 + tx, y1 + ty);
            g.lineTo(x2 + bx * r, y2 + by * r);
            g.lineTo(x2 - bx * r, y2 - by * r);
            g.lineTo(x1 - tx, y1 - ty);
            g.lineTo(x0 - ax * r, y0 - ay * r);
            g.lineTo(x0 + ax * r, y0 + ay * r);
            g.endFill();
        }

        private function treeOf(k:String):String {
            var it:Object = items[k];
            while (it != null && it.t > 0 && it.frm.length > 0) {
                it = items[it.frm[0]];
            }
            return it != null && it.t == 0 ? it.k : "";
        }

        private function pathSet(k:String):Object {
            var s:Object = {};
            s[k] = true;
            var up:Function = function (x:String):void {
                for each (var f:String in items[x].frm) {
                    s[f] = true;
                    up(f);
                }
            };
            var dn:Function = function (x:String):void {
                for each (var t:String in items[x].into) {
                    s[t] = true;
                    dn(t);
                }
            };
            up(k);
            dn(k);
            return s;
        }

        private function familyOf(k:String):int {
            return BASES.indexOf(treeOf(k));
        }

        private function drawCons():void {
            var l:Array = tiers[3];
            for (var i:int = 0; i < l.length; i++) {
                var c:Sprite = card(l[i], 103, ""); // wide enough for "Flask of Foresight"
                c.x = (i % 5) * 111;
                c.y = Math.floor(i / 5) * 86;
                midBody.addChild(c);
            }
        }

        // ---- scrolling ----
        // Without a mask (the client takes no clicks under one): the list moves from row to row, and only the rows that fit
        // wholly show. What is out of sight is hidden, so it takes no clicks either.
        private var units:Array = [];   // the heights a page can start at
        private var extents:Array = []; // what isn't a tile but scrolls with them: {o, y, h}

        private function room(end:Number):void {
            units.sort(Array.NUMERIC);
            midMax = 0;
            for each (var u:Number in units) {
                if (end <= MID_H) {
                    break;
                }
                midMax = u;
                if (end - u <= MID_H) {
                    break;
                }
            }
            midEnd = end;
        }

        private var midEnd:Number = 0;

        private function fits(y:Number, h:Number):Boolean {
            return h == 0 || (y >= midScroll - 0.5 && y + h <= midScroll + MID_H + 0.5);
        }

        private function showUnits():void {
            midBody.y = -midScroll;
            for each (var c:Object in shownCells) {
                c.s.visible = fits(c.y, c.h);
            }
            for each (var x:Object in extents) {
                x.o.visible = fits(x.y, x.h);
            }
            var g:Graphics = midBar.graphics;
            g.clear();
            if (midMax > 0) {
                var th:Number = Math.max(30, MID_H * MID_H / (MID_H + midMax));
                box(g, MID_W + 1, midScroll / midMax * (MID_H - th), 4, th, 0x6B6448);
            }
        }

        // the wheel: two rows at a time
        private function wheel(down:Boolean):void {
            var to:Number = midScroll;
            for (var n:int = 0; n < 2; n++) {
                var next:Number = down ? midMax : 0;
                for each (var u:Number in units) {
                    if (down ? u > to + 0.5 && u < next : u < to - 0.5 && u > next) {
                        next = u;
                    }
                }
                to = next;
            }
            if (to != midScroll) {
                midScroll = to;
                showUnits();
                marks();
            }
        }

        // ---- tiles ----
        // One tile per item and family, kept for the whole match (its picture loads once) and shared by every page: a page
        // that needs another size lays the same tile out anew.
        private var cells:Object = {};
        private var shownCells:Array = [];
        private var hovCell:Object = null;

        // x, y, w, h: its frame; pic: the picture with its coloured line; pad: the margin round it; fs, ps: the name's and
        // the price's letter size, gap between them
        private function cell(k:String, family:int, x:Number, y:Number, w:Number, h:Number, pic:Number, pad:Number, fs:Number,
                              gap:Number, ps:Number):Object {
            var c:Object = cellOf(k, family, false);
            var look:String = [w, h, pic, fs].join("/");
            if (c.look != look) {
                c.look = look;
                c.w = w;
                c.h = h;
                nine(c.bg, A_SLOT, 4, 4, 4, 4, w, h);
                nine(c.sl, A_SEL, 4, 4, 4, 4, w, h);
                place(c, pad, pad, pic);
                c.cx = (pad + pic + w) / 2;
                var top:Number = (h - (0.7 * fs + gap + 0.8 * ps)) / 2;
                // (a long name, "Flask of Foresight" in a search, gets smaller letters)
                for (var ns:Number = fs; ShopKit.put(c.nm, nameOf(k), ns, NAME_RGB[items[k].t], c.cx, top + 0.35 * fs,
                                                     ShopKit.CENTER) > w - pad - pic - 6 && ns > 8; ns -= 0.5) {
                }
                c.ps = ps;
                c.py = top + 0.7 * fs + gap + 0.4 * ps;
                c.p = -2;
            }
            return show(c, x, y);
        }

        // a family's header on All: its Basic item over the whole width, in the colour of its picture
        private function bar(k:String, family:int, y:Number):void {
            var c:Object = cellOf(k, family, true);
            if (c.look == "") {
                c.look = "bar";
                c.w = MID_W;
                c.h = 31;
                var g:Graphics = c.bg.graphics;
                shade(g, 0, 0, MID_W, 31, mix(FAMILY_RGB[family], 0.46), mix(FAMILY_RGB[family], 0.13), 191);
                box(g, 0, 0, MID_W, 2, FAMILY_RGB[family]);
                place(c, 4, 6, 21);
                c.nw = ShopKit.put(c.nm, nameOf(k), 17, 0xF4ECD9, 34, 16.5);
                c.ps = 13;
                c.py = 16.5;
                c.p = -2;
            }
            show(c, 0, y);
        }

        private function cellOf(k:String, family:int, isBar:Boolean):Object {
            var id:String = (isBar ? "bar/" : "") + family + "/" + k;
            var c:Object = cells[id];
            if (c == null) {
                var s:Sprite = new MovieClip(); // dynamic: it carries mAssetId
                c = cells[id] = {k: k, fam: family, s: s, bar: isBar, look: "", mark: "", bg: new Shape(), sl: new Shape(), ol: new Shape(),
                    fr: new Shape(), ic: null, nm: txt(12, WHITE), pr: txt(12, WHITE), st: new Shape(),
                    fl: crop(A_FLAME, 9, 16)};
                c.sl.visible = false;
                for each (var d:DisplayObject in [c.bg, c.sl, c.ol, c.fr, c.nm, c.fl, c.pr, c.st]) {
                    s.addChild(d);
                }
                tagItem(s, k);
                button(s, function ():void { pick(k); }, function ():void { select(k, true); });
                s.addEventListener(MouseEvent.ROLL_OVER, function (e:MouseEvent):void { hovCell = c; }, false, 0, false);
                s.addEventListener(MouseEvent.ROLL_OUT, function (e:MouseEvent):void {
                    if (hovCell === c) {
                        hovCell = null;
                    }
                }, false, 0, false);
            }
            if (c.ic == null && rows[k] != null) { // (the game may give an item's row late)
                c.ic = art(k, PIC, true);
                s = c.s;
                s.addChildAt(c.ic, s.getChildIndex(c.fr)); // the lines lie over the picture's own rim
                c.look = c.bar ? c.look : "";
                if (c.bar && c.look != "") {
                    place(c, 4, 6, 21);
                }
            }
            return c;
        }

        private static const PIC:Number = 32; // a picture's size when it loads; each page scales it

        // the picture at x, y: p wide with its 2 px coloured line and 1 px black one
        private function place(c:Object, x:Number, y:Number, p:Number):void {
            var g:Graphics = c.fr.graphics;
            g.clear();
            rim(g, x, y, p, p, 2, TIER_LINE[items[c.k].t]);
            rim(g, x + 2, y + 2, p - 4, p - 4, 1, 0);
            if (c.ic != null) {
                c.ic.x = x + 3;
                c.ic.y = y + 3;
                c.ic.scaleX = c.ic.scaleY = (p - 6) / PIC;
            }
            c.tx = x + p - 11;
            c.ty = y + p - 11;
        }

        private function show(c:Object, x:Number, y:Number):Object {
            c.s.x = x;
            c.s.y = y;
            c.y = y;
            c.on = c.dim = false;
            midBody.addChild(c.s);
            shownCells.push(c);
            var own:Boolean = hNow[c.k] > 0;
            if (c.own !== own || c.ticked != c.tx + "/" + c.ty) { // an item you hold: a tick on its picture
                c.own = own;
                c.ticked = c.tx + "/" + c.ty;
                var g:Graphics = c.st.graphics;
                g.clear();
                if (own) {
                    box(g, c.tx - 2, c.ty - 1, 13, 12, 0x0C0B0D, 0.85);
                    check(g, c.tx, c.ty, OWN);
                }
            }
            priceOn(c);
            liveItems.push({kind: "cell", k: c.k, c: c});
            return c;
        }

        // the price, when it changed
        private function priceOn(c:Object):void {
            var p:Object = price(c.k);
            var rgb:uint = p.ok || c.own ? VIM_RGB : SHORT_RGB;
            if (c.p === p.p && c.prgb === rgb) {
                return;
            }
            c.p = p.p;
            c.prgb = rgb;
            c.fl.visible = p.p >= 0;
            vimLine(c.fl, c.pr, p.p < 0 ? "" : String(p.p), c.ps, rgb, c.bar ? 43 + c.nw : c.cx, c.py, c.bar ? 5 : 4,
                c.bar ? ShopKit.LEFT : ShopKit.CENTER);
        }

        // the flame and the number beside it, together on x
        private static function vimLine(fl:DisplayObject, t:TextField, s:String, size:Number, rgb:uint, x:Number, y:Number,
                                        gap:Number, at:int):void {
            var fh:Number = size * 0.8, fw:Number = fh * 9 / 16;
            var w:Number = fw + gap + ShopKit.put(t, s, size, rgb, 0, y);
            var x0:Number = at < 0 ? x : at == 0 ? x - w / 2 : x - w;
            fl.scaleX = fl.scaleY = fh / 16;
            fl.x = x0;
            fl.y = y - fh / 2 - 0.6;
            t.x += x0 + fw + gap;
        }

        // The item pictures have a coloured rim of their own, 4 of their 64 px. art(): only what is inside it is size wide
        // and stands at 0,0; the rim sticks out and the frame drawn over it covers it (a mask would take the clicks).
        private function art(k:String, size:Number, own:Boolean = false):Sprite {
            var s:Sprite = icon(k, size * 8 / 7, own);
            var h:Sprite = new Sprite();
            s.x = s.y = -size / 14;
            h.addChild(s);
            return h;
        }

        // the same in p at x, y, its rim under one of this colour
        private function addArt(p:Sprite, k:String, x:Number, y:Number, size:Number, rgb:uint = 0):void {
            var a:Sprite = art(k, size);
            a.x = x;
            a.y = y;
            p.addChild(a);
            artRim(p, x, y, size, rgb);
        }

        private static function artRim(p:Sprite, x:Number, y:Number, size:Number, rgb:uint):void {
            var r:Shape = new Shape();
            var t:Number = size / 14 + (rgb == 0 ? 0.2 : 0.6); // (a little over it: its edge is soft)
            rim(r.graphics, x - t, y - t, size + 2 * t, size + 2 * t, t, rgb);
            p.addChild(r);
        }

        private static function shade(g:Graphics, x:Number, y:Number, w:Number, h:Number, from:uint, to:uint, end:int):void {
            var m:Matrix = new Matrix();
            m.createGradientBox(w, h, 0, x, y);
            g.beginGradientFill(GradientType.LINEAR, [from, to], [1, 1], [0, end], m);
            g.drawRect(x, y, w, h);
            g.endFill();
        }

        // a colour, this much of it over the shop's dark
        private static function mix(c:uint, a:Number):uint {
            return uint(((c >> 16) & 255) * a + 0x14 * (1 - a) + 0.5) << 16 | uint(((c >> 8) & 255) * a + 0x11 * (1 - a) + 0.5) << 8 |
                uint((c & 255) * a + 0x12 * (1 - a) + 0.5);
        }

        private function pick(k:String):void {
            if (!classicOn()) {
                select(k, false);
                return;
            }
            if (filtering() && matches(items[k])) {
                classicSel = k; // the filter stays, as in the original; an item it hides or darkens ends it
                select(k, false);
                return;
            }
            clearTicks();
            classicPick(k);
            classicSel = k; // picked here: not followed again
            select(k, false);
        }

        // What the mouse, the pick and a filter do to the tiles: off the path they step back, on it they get a thin line,
        // the pick has the shop's teal frame, a tab's filter matches a gold line.
        private function marks():void {
            var classic:Boolean = classicOn();
            var listed:Boolean = query != "" || (tree < 0 && !classic && filtering());
            var filter:Boolean = tree >= 0 && !listed && filtering();
            var on:String = own != "" ? own : sel;
            var k:String = hovCell != null ? String(hovCell.k) : on;
            var q:Object = null, p:Object = null;
            if (tab == "items" && !classic && !listed && !filter) {
                q = pathHere(on);
                p = pathHere(k);
                if (p == null) {
                    p = q;
                    k = on;
                }
            }
            for each (var c:Object in shownCells) {
                var path:Boolean = classic ? c.on : p != null && p[c.k] === true;
                var dim:Boolean = classic ? c.dim : filter ? !matches(items[c.k]) : q != null && q[c.k] !== true && !path;
                var gold:Boolean = filter && !dim;
                var picked:Boolean = c.k == sel;
                var hot:Boolean = c === hovCell;
                var mark:String = [path, dim, gold, picked, hot, c.look].join("/");
                if (mark == c.mark) {
                    continue;
                }
                c.mark = mark;
                var b:Number = c.bar ? (hot ? 1.2 : picked ? 1.3 : 1) : hot ? 1.25 : 1;
                c.s.transform.colorTransform = new ColorTransform(b, b, b, dim ? 0.42 : 1);
                c.bg.visible = c.bar || !picked;
                c.sl.visible = !c.bar && picked;
                var g:Graphics = c.ol.graphics;
                g.clear();
                if (!c.bar && gold) {
                    rim(g, -1.5, -1.5, c.w + 3, c.h + 3, 1.5, 0xF3C14B);
                } else if (!c.bar && path) {
                    rim(g, -1, -1, c.w + 2, c.h + 2, 1, 0x8F8A5E);
                }
            }
            paintLinks(p, k);
            hovDrawn = hovCell;
        }

        private var hovDrawn:Object = null;

        // the path of k, if the page shows it
        private function pathHere(k:String):Object {
            if (k == "" || items[k] == null || items[k].t > 2) {
                return null;
            }
            var p:Object = pathSet(k);
            return tree < 0 || p[BASES[tree]] === true ? p : null;
        }

        // A tile taken away under the mouse sends no roll out: the mouse is off it when it is gone, hidden or elsewhere.
        private function checkHover():void {
            if (hovCell != null && (layer == null || !layer.visible || !under(hovCell.s, hovCell.w, hovCell.h))) {
                hovCell = null;
            }
        }

        // a card (76 x 80, 72 in a tray): the framed icon, the name, the price
        private function card(k:String, w:Number, also:String):Sprite {
            var it:Object = items[k];
            var gk:String = it.t == 3 ? "" : treeGroup(k);
            var s:Sprite = keep("card" + w + ":" + k + ":" + also, function ():Sprite {
                var t:Sprite = new MovieClip(); // dynamic: it carries mAssetId
                t.addChild(glowShape(0, 0, w, 80));
                var g:Graphics = t.graphics;
                var m:Matrix = new Matrix();
                m.createGradientBox(w, 80, Math.PI / 2, 0, 0);
                g.beginFill(0);
                g.drawRoundRect(0, 0, w, 80, 6, 6);
                g.endFill();
                g.beginGradientFill(GradientType.LINEAR, [cardTop(gk), 0x141314, 0x141314], [1, 1, 1], [0, 184, 255], m);
                g.drawRoundRect(1, 1, w - 2, 78, 5, 5);
                g.endFill();
                g.beginFill(0xFFFFFF, 0.08);
                g.drawRect(2, 1, w - 4, 1);
                g.endFill();
                var fr:Sprite = new Sprite();
                fr.x = Math.round((w - 46) / 2);
                fr.y = 3;
                fr.graphics.beginFill(0);
                fr.graphics.drawRect(0, 0, 46, 46);
                fr.graphics.endFill();
                var ic:Sprite = icon(k, 38, true);
                ic.x = ic.y = 4;
                fr.addChild(ic);
                var bar:Shape = new Shape();
                bar.graphics.beginFill(TIER_RGB[it.t]);
                bar.graphics.drawRect(4, 39, 38, 3);
                bar.graphics.endFill();
                fr.addChild(crop(A_FRAME, 46, 46));
                fr.addChild(bar);
                t.addChild(fr);
                // a name too long for the card ("Flask of Foresight") gets smaller letters before it is cut
                var nm:TextField = txt(12.5, WHITE, w - 4, "center");
                nm.text = nameOf(k);
                for (var fs:Number = 11.5; nm.textWidth > w - 6 && fs >= 10; fs -= 0.75) {
                    nm = txt(fs, WHITE, w - 4, "center");
                    nm.text = nameOf(k);
                }
                nm.name = "nm";
                nm.text = clipTo(nameOf(k), nm, w - 6);
                nm.x = 2;
                nm.y = 49;
                t.addChild(nm);
                var pr:Sprite = new Sprite();
                pr.name = "pr";
                pr.y = 64;
                t.addChild(pr);
                if (also != "") {
                    var al:TextField = txt(10, ACCENT);
                    al.text = also;
                    al.x = 2;
                    al.y = 0;
                    al.width = al.textWidth + 8;
                    al.background = true;
                    al.backgroundColor = 0x000000;
                    al.height = 14;
                    t.addChild(al);
                }
                var st:Shape = new Shape();
                st.name = "st";
                t.addChild(st);
                return t;
            }, k, w, 80);
            var p:Object = price(k);
            var own:Boolean = hNow[k] > 0;
            var cant:Boolean = !p.ok && !own;
            var pt:Object = lastParts;
            setLabelColor(TextField(pt.nm), cant ? MUTED : WHITE);
            var prs:Sprite = Sprite(pt.pr);
            clear(prs);
            if (p.p >= 0) {
                var tag:Sprite = priceTag(String(p.p), !cant, 12);
                tag.x = Math.round((w - tagW) / 2);
                prs.addChild(tag);
            }
            liveItems.push({kind: "card", k: k, w: w, own: own, p: int(p.p), cant: cant, nm: pt.nm, pr: prs});
            var g:Graphics = Shape(pt.st).graphics;
            g.clear();
            if (k == sel) {
                rim(g, 0, 0, w, 80, 2, ACCENT);
            }
            if (own) {
                check(g, w - 13, 4, OWN);
            }
            DisplayObject(pt.gl).visible = k == sel;
            s.alpha = 1;
            s.visible = true;
            return s;
        }

        private function treeGroup(k:String):String {
            var b:String = treeOf(k);
            var i:int = BASES.indexOf(b);
            return i >= 0 ? BASE_GROUP[i] : "D";
        }

        // the card's top colour: its group's colour, 24 % over the card's dark
        private static function cardTop(g:String):uint {
            var c:uint = g == "" ? 0x8A8170 : groupRgb(g);
            var r:Number = ((c >> 16) & 255) * 0.24 + 0x1B * 0.76;
            var gg:Number = ((c >> 8) & 255) * 0.24 + 0x1A * 0.76;
            var b:Number = (c & 255) * 0.24 + 0x1B * 0.76;
            return (uint(r) << 16) | (uint(gg) << 8) | uint(b);
        }

        private static function check(g:Graphics, x:Number, y:Number, rgb:uint):void {
            path(g, [x, y + 5, x + 3.5, y + 8.5, x + 9.5, y + 1], 3, 0x000000, 0.6);
            path(g, [x, y + 5, x + 3.5, y + 8.5, x + 9.5, y + 1], 2, rgb, 1);
        }

        // ---- lines as fills ----
        // The client keeps a line style after lineStyle() with no arguments: every later shape in the same Graphics gets
        // a rim and a line from the corner. So no lineStyle here: lines, rims and ticks are filled shapes.
        private static function box(g:Graphics, x:Number, y:Number, w:Number, h:Number, rgb:uint, a:Number = 1):void {
            if (w <= 0 || h <= 0) {
                return;
            }
            g.beginFill(rgb, a);
            g.drawRect(x, y, w, h);
            g.endFill();
        }

        // a rectangle's rim, t wide, inside its edges
        private static function rim(g:Graphics, x:Number, y:Number, w:Number, h:Number, t:Number, rgb:uint):void {
            box(g, x, y, w, t, rgb);
            box(g, x, y + h - t, w, t, rgb);
            box(g, x, y + t, t, h - 2 * t, rgb);
            box(g, x + w - t, y + t, t, h - 2 * t, rgb);
        }

        // a line w wide from x0,y0 to x1,y1 (its ends reach w/2 past both points, so joined lines close their corners)
        private static function seg(g:Graphics, x0:Number, y0:Number, x1:Number, y1:Number, w:Number, rgb:uint,
                                    a:Number):void {
            var d:Number = Math.sqrt((x1 - x0) * (x1 - x0) + (y1 - y0) * (y1 - y0));
            if (!(d > 0)) {
                return;
            }
            var ux:Number = (x1 - x0) / d * w / 2, uy:Number = (y1 - y0) / d * w / 2;
            g.beginFill(rgb, a);
            g.moveTo(x0 - ux - uy, y0 - uy + ux);
            g.lineTo(x1 + ux - uy, y1 + uy + ux);
            g.lineTo(x1 + ux + uy, y1 + uy - ux);
            g.lineTo(x0 - ux + uy, y0 - uy - ux);
            g.lineTo(x0 - ux - uy, y0 - uy + ux);
            g.endFill();
        }

        // lines through the points [x, y, x, y, ...]
        private static function path(g:Graphics, p:Array, w:Number, rgb:uint, a:Number):void {
            for (var i:int = 0; i + 3 < p.length; i += 2) {
                seg(g, p[i], p[i + 1], p[i + 2], p[i + 3], w, rgb, a);
            }
        }

        // a tile made once and kept: its icon loads once; a click selects, a double click buys
        // Amom's Ctrl/Alt-click ping (HudInfoPing, ShopInfoPing) finds a shop item by walking up from the click to a clip
        // with mAssetId, as the game's rows carry it. No mId: with it ShopInfoPing would take the tile for a game row.
        private function assetOf(k:String):String {
            if (k == "" || items[k] == null) {
                return "";
            }
            var r:Object = rows[k];
            var aid:String = r != null && r.assetID is String && r.assetID != "" ? String(r.assetID) : String(items[k].id);
            if (aid != "" && (aid.length < 5 || aid.substr(aid.length - 5) != ".Item")) {
                aid += ".Item";
            }
            return aid;
        }

        private function tagItem(s:Sprite, k:String):void {
            var mc:MovieClip = s as MovieClip;
            if (mc != null) {
                mc.mAssetId = assetOf(k);
            }
        }

        // A tile's selection glow: a rim made once with its filter and only shown or hidden, so no filter is ever cleared
        // (an empty filter list threw on a text in the client).
        private static function glowShape(x:Number, y:Number, w:Number, h:Number):Shape {
            var gl:Shape = new Shape();
            gl.name = "gl";
            rim(gl.graphics, x, y, w, h, 2, ACCENT);
            gl.filters = [SEL_GLOW];
            gl.visible = false;
            return gl;
        }

        // Kept tiles hold their parts by reference (tileParts), made once: in the client, getChildByName gave null for a
        // kept card used again after its tray was dropped (Error #1009, build 14). A tile missing a part is made anew.
        private function keep(id:String, make:Function, k:String, w:Number, h:Number):Sprite {
            var s:Sprite = tiles[id] as Sprite;
            var pt:Object = tileParts[id];
            if (s != null && (pt == null || pt.st == null || pt.gl == null)) {
                s = null; // broken: make it again
            }
            if (s != null && s.parent != null) {
                s.parent.removeChild(s);
            }
            if (s == null) {
                s = make() as Sprite;
                tagItem(s, k);
                button(s, function ():void { select(k, false); }, function ():void { select(k, true); });
                hoverTip(s, k, w, h);
                tiles[id] = s;
                pt = {};
                for (var i:int = 0; i < s.numChildren; i++) {
                    var c:DisplayObject = s.getChildAt(i);
                    if (c.name == "nm" || c.name == "pr" || c.name == "st" || c.name == "gl" || c.name == "ic") {
                        pt[c.name] = c;
                    }
                }
                tileParts[id] = pt;
            }
            lastParts = pt;
            return s;
        }

        private var tileParts:Object = {};
        private var lastParts:Object = null; // the parts of the tile keep() returned last

        // ---- Current selection ----
        // On Items the panel is ours: the item under the mouse, else the picked one, with the game's own stats and passives
        // (the same calls as its tooltip), then what it builds from and into. On Consumables it is the game's.
        private static const PANEL:uint = 0x1B181A; // the stone behind the panel
        private static const INFO_Y:Number = 166, INFO_W:Number = 246, INFO_H:Number = 402;
        private var info:MovieClip = null;
        private var infoBig:Sprite = null; // the large picture, over info: info's own children didn't show it in the client
        private var infoRows:Sprite = null;
        private var infoDrawn:String = "";
        private var itemText:Object = {}; // key -> {s: stats, v: passives and actives}, as the game gives them

        private function drawInfo():void {
            if (tab != "items") {
                if (infoDrawn != "-") {
                    infoDrawn = "-";
                    clear(info);
                    clear(infoBig);
                    clear(infoRows);
                    info.mAssetId = info.mRollOverId = "";
                }
                return;
            }
            var k:String = hovCell != null ? String(hovCell.k) : sel;
            if (k != "" && (items[k] == null || (items[k].t == 3 && query == ""))) {
                k = ""; // (a potion picked on Consumables)
            }
            var nx:Object = bus.next;
            var next:String = nx != null && items[nx.k] != null ? String(nx.k) : "";
            var from:Array = k == "" ? [] : (items[k].frm as Array).slice();
            from.sort(function (a:String, b:String):int { return items[a].ord - items[b].ord; });
            var into:Array = k == "" ? [] : items[k].into;
            var sig:String = k + "/" + (k == "" ? next + "/" + (next != "" ? nx.author : "") : "") + "/" + (bus.inSell === true);
            // Lists are joined by hand: the client's concat puts a second list in as one entry, and its name was no item
            var all:Array = [k == "" ? next : k], r:String;
            for each (r in from) {
                all.push(r);
            }
            for each (r in into) {
                all.push(r);
            }
            for each (r in all) {
                if (items[r] != null) {
                    var p:Object = price(r);
                    sig += "/" + p.p + (p.ok ? "" : "!") + (rows[r] != null ? "" : "?");
                }
            }
            if (sig == infoDrawn) {
                return;
            }
            infoDrawn = sig;
            // Ctrl/Alt + click on the panel is the team ping for its item; on an owned item to sell, for the item held
            var sell:Boolean = bus.inSell === true && k == sel;
            info.mAssetId = k != "" && !sell ? assetOf(k) : "";
            info.mRollOverId = k != "" && sell ? assetOf(k) : "";
            try {
                for (var i:int = 0; i < 5; i++) {
                    clear(info);
                    clear(infoBig);
                    clear(infoRows);
                    artWait = [];
                    var end:Number = k == "" ? infoNone(next, next != "" ? String(nx.author) : "") :
                        infoItem(k, from, into, 1 - i * 0.07);
                    if (end <= INFO_H) {
                        break; // a long text gets smaller letters until it ends above the vim box
                    }
                }
                if (k != "") {
                    box(info.graphics, 0, 0, INFO_W, Math.min(end, INFO_H), 0, 0.01);
                }
            } catch (err:Error) {
                oops("info " + k, err);
            }
            var used:Object = {};
            for each (var w:Object in artWait) { // last and one by one: a picture that fails leaves the texts standing
                try {
                    var id:String = w.k + "/" + w.size;
                    used[id] = int(used[id]) + 1;
                    var a:Sprite = infoArt(w.k, w.size, id + "/" + used[id]);
                    a.x = w.x;
                    a.y = w.y;
                    w.p.addChildAt(a, w.at);
                } catch (err2:Error) {
                    oops("info picture " + w.k, err2);
                }
            }
            artWait = [];
        }

        // The panel's pictures are kept for the whole match like the tiles' (loaded at the same size, then scaled), not
        // taken from the pool: a pooled one left its old place at every redraw and could stay away.
        private var artWait:Array = []; // the pictures this drawing of the panel wants: {p, at, k, x, y, size}
        private var infoArts:Object = {};

        private function infoArt(k:String, size:Number, id:String):Sprite {
            var a:Sprite = infoArts[id];
            if (a == null) {
                a = art(k, PIC, true);
                a.scaleX = a.scaleY = size / PIC;
                noHit(a);
                if (rows[k] != null) { // (the game may give an item's row late: nothing to keep yet)
                    infoArts[id] = a;
                }
            }
            return a;
        }

        // a picture in the panel, its rim under one of the panel's colour; drawInfo puts it in
        private function panelArt(p:Sprite, k:String, x:Number, y:Number, size:Number):void {
            artWait.push({p: p, at: p.numChildren, k: k, x: x, y: y, size: size});
            artRim(p, x, y, size, PANEL);
        }

        private function infoNone(next:String, author:String):Number {
            var y:Number = para(info, [["Point at an item for its name, price and stats.", SOFT]], 0, 13.5, 18.225, 0);
            if (next == "") {
                return y;
            }
            y += 26;
            var t:TextField = txt(12.5, FAINT);
            var n:int = 41;
            do { // the author's name gives way, so the line always ends in "next buy"
                n--;
                ShopKit.put(t, "Pinned guide: " + clip(author, n) + ", next buy", 12.5, FAINT, 0, y + 4.375);
            } while (n > 4 && t.textWidth > INFO_W);
            info.addChild(t);
            return infoRow(next, y + 13.75, 1);
        }

        private function infoItem(k:String, from:Array, into:Array, z:Number):Number {
            var it:Object = items[k];
            panelArt(infoBig, k, 3, 3, 62);
            var pic:Shape = new Shape();
            rim(pic.graphics, 2, 2, 64, 64, 1, 0);
            rim(pic.graphics, 0, 0, 68, 68, 2, TIER_LINE[it.t]);
            infoBig.addChild(pic);
            say1(info, nameOf(k), 20, it.t == 2 ? 0xB974FF : TIER_LINE[it.t], 82, 14.1);
            say1(info, it.t < 3 ? String(TIER_NAME[it.t]) : "Consumable", 12.5, FAINT, 82, 34.5);
            priceIn(info, k, 15, 82, 54.9, ShopKit.LEFT);
            var d:Object = textOf(k);
            var y:Number = 84;
            for (var i:int = 0; i < d.s.length; i++) {
                y = para(info, d.s[i], y + (i > 0 ? 9 * z : 0), 13.5 * z, 18.225 * z, 0);
            }
            for each (var v:Array in d.v) {
                y = para(info, v, y + 13 * z, 12.5 * z, 17 * z, 7);
            }
            for each (var b:Array in [["Builds from", from], ["Builds into", into]]) {
                if (b[1].length > 0) {
                    y += 16 * z;
                    say1(info, String(b[0]), 13, FAINT, 0, y + 4.55);
                    y += 14.1;
                    for each (var r:String in b[1]) {
                        y = infoRow(r, y, z);
                    }
                }
            }
            return y;
        }

        private function priceIn(box:Sprite, k:String, size:Number, x:Number, y:Number, at:int):void {
            var p:Object = price(k);
            if (p.p < 0) {
                return;
            }
            var f:DisplayObject = crop(A_FLAME, 9, 16);
            var t:TextField = txt(size, WHITE);
            vimLine(f, t, String(p.p), size, p.ok ? VIM_RGB : SHORT_RGB, x, y, 4, at);
            box.addChild(f);
            box.addChild(t);
        }

        // an item in the panel: picture, name, price; a click picks it
        private function infoRow(k:String, y:Number, z:Number):Number {
            var h:Number = Math.round(27 * z);
            var s:Sprite = new MovieClip(); // dynamic: it carries mAssetId
            s.y = y;
            box(s.graphics, 0, 0, INFO_W, h, 0, 0.01);
            var over:Shape = new Shape();
            box(over.graphics, 0, 0, INFO_W, h, 0xFFFFFF, 0.06);
            over.visible = false;
            s.addChild(over);
            panelArt(s, k, 0, (h - 20) / 2, 20);
            say1(s, nameOf(k), 13, KEY, 28, h / 2);
            priceIn(s, k, 13, INFO_W - 6, h / 2, ShopKit.RIGHT);
            tagItem(s, k);
            button(s, function ():void {
                pick(k);
                seek = k;
                drawn = "";
            }, function ():void { select(k, true); });
            s.addEventListener(MouseEvent.ROLL_OVER, function (e:MouseEvent):void { over.visible = true; });
            s.addEventListener(MouseEvent.ROLL_OUT, function (e:MouseEvent):void { over.visible = false; });
            hoverTip(s, k, INFO_W, h);
            infoRows.addChild(s);
            return y + h;
        }

        // the item's stats and passives, each a list of [text, colour]
        private function textOf(k:String):Object {
            var d:Object = itemText[k];
            if (d != null) {
                return d;
            }
            d = {s: [], v: []};
            var id:String = assetOf(k);
            try {
                for each (var s:* in ExternalInterface.call("Global.GetItemStats", id) as Array) {
                    d.s.push(pieces2(String(s), ROW));
                }
                for each (var v:* in ExternalInterface.call("Global.GetItemPassiveModifiers", id, uint(0)) as Array) {
                    d.v.push(passive(pieces2(String(v), SOFT)));
                }
                for each (var a:* in ExternalInterface.call("Global.GetItemActiveAbilities", id, uint(0)) as Array) {
                    d.v.push(passive(pieces2(String(a), SOFT)));
                }
            } catch (err:Error) {
                oops("text " + k, err);
            }
            itemText[k] = d;
            return d;
        }

        // the game's "Unique Passive - Name: text" as the panel writes it: the name, then the text
        private static function passive(p:Array):Array {
            if (p.length > 2 && Str.trim(String(p[0][0])) == "Unique Passive" && Str.trim(String(p[1][0])) == "-") {
                p = p.slice(2);
                if (p.length > 1 && String(p[1][0]).charAt(0) == ":") {
                    p[1][0] = " " + Str.trim(String(p[1][0]).substr(1)) + (endsIn(String(p[1][0]), " ") ? " " : "");
                    p[0][2] = true; // the wider gap comes after it
                }
            }
            return p;
        }

        private static function endsIn(s:String, c:String):Boolean {
            return s.length > 0 && s.charAt(s.length - 1) == c;
        }

        // the game's html as [text, colour] pieces (no regular expressions: the client's are broken)
        private static function pieces2(s:String, base:uint):Array {
            var out:Array = [], rgb:Array = [base], i:int = 0;
            while (i < s.length) {
                var a:int = s.indexOf("<", i);
                var b:int = a < 0 ? -1 : s.indexOf(">", a);
                if (b < 0) {
                    a = b = s.length;
                }
                if (a > i) {
                    out.push([plainText(s.substring(i, a)), rgb[rgb.length - 1]]);
                }
                var tag:String = s.substring(a + 1, b).toLowerCase();
                if (tag.indexOf("font") == 0) {
                    var at:int = tag.indexOf("color");
                    var h:int = at < 0 ? -1 : tag.indexOf("#", at);
                    rgb.push(h < 0 ? rgb[rgb.length - 1] : uint(parseInt(tag.substr(h + 1, 6), 16)));
                } else if (tag.indexOf("/font") == 0 && rgb.length > 1) {
                    rgb.pop();
                } else if (tag.indexOf("br") == 0) {
                    out.push(["\n", base]);
                }
                i = b + 1;
            }
            return out;
        }

        private static function plainText(s:String):String {
            for each (var e:Array in [["&lt;", "<"], ["&gt;", ">"], ["&quot;", "\""], ["&apos;", "'"], ["&#39;", "'"],
                ["&nbsp;", " "], ["&amp;", "&"]]) {
                s = s.split(e[0]).join(e[1]);
            }
            return s;
        }

        // A paragraph of coloured pieces in box, its first letter at 0: broken into lines here, each run of one colour a text
        // of its own (the client measures a wrapped field's height wrong). Gives the y under its last line.
        private function para(box:Sprite, p:Array, y:Number, size:Number, line:Number, gap:Number):Number {
            var left:Number = p.length > 0 ? -ShopKit.before(String(p[0][0]), size) : 0;
            var x:Number = 0, mid:Number = y + 0.35 * size, space:Number = wide(" ", size);
            var run:String = "", runX:Number = 0, runRgb:uint = 0;
            var flush:Function = function ():void {
                if (run != "") {
                    say1(box, run, size, runRgb, left + runX + ShopKit.before(run, size), mid);
                }
                run = "";
            };
            var loose:Boolean = false; // a space stands before the next word
            for each (var c:Array in p) {
                var words:Array = String(c[0]).split("\r").join("").split("\n").join(" \n ").split(" ");
                for (var i:int = 0; i < words.length; i++) {
                    loose = loose || i > 0;
                    var w:String = words[i];
                    if (w == "") {
                        continue;
                    }
                    var ww:Number = w == "\n" ? 0 : wide(w, size);
                    if (w == "\n" || (loose && x > 0 && left + x + space + ww > INFO_W + 1)) {
                        flush();
                        x = 0;
                        mid += line;
                        loose = false;
                        if (w == "\n") {
                            continue;
                        }
                    }
                    var gapNow:Number = loose && x > 0 ? space : 0;
                    if (run != "" && runRgb == uint(c[1])) {
                        run += (gapNow > 0 ? " " : "") + w;
                    } else {
                        flush();
                        run = w;
                        runRgb = uint(c[1]);
                        runX = x + gapNow;
                    }
                    x += gapNow + ww;
                    loose = false;
                }
                if (c[2] === true) {
                    flush();
                    x += gap - space;
                }
            }
            flush();
            return mid + 0.35 * size;
        }

        private static var ruler:TextField = null;
        private static var widths:Object = {};
        private static function wide(s:String, size:Number):Number {
            var id:String = Math.round(size * 100) + s;
            if (widths[id] is Number) {
                return widths[id];
            }
            if (ruler == null) {
                ruler = txt(12, WHITE);
            }
            ShopKit.put(ruler, s == " " ? "n n" : s, size, 0, 0, 0);
            var w:Number = ruler.textWidth;
            if (s == " ") {
                ShopKit.put(ruler, "nn", size, 0, 0, 0);
                w -= ruler.textWidth;
            }
            return widths[id] = w;
        }

        // ---- the game's own panel, on Consumables ----

        // its text must end above the vim box: if it doesn't, its description gets a smaller letter size. Nothing is moved
        // or scaled (scaling the tooltip put the name behind the icon).
        private var lastTip:String = "";
        private function fitTip():void {
            var tip:DisplayObject = shop.mcSelToolTip as DisplayObject;
            if (tab != "cons" || sel == "" || items[sel] == null || tip == null || !tip.visible || tip.x > 3000) {
                return; // (x past 3000: put away while another tab shows)
            }
            var b:Rectangle = shown(tip, tip);
            var stamp:String = [sel, b.x, b.y, b.width, b.height, tip.x, tip.y, tip.scaleY].join("/");
            if (stamp != lastTip) {
                try {
                    shrinkText(tip, SIDE_BOTTOM - 14);
                } catch (err:Error) {
                    oops("shrink", err);
                }
                b = shown(tip, tip);
                lastTip = [sel, b.x, b.y, b.width, b.height, tip.x, tip.y, tip.scaleY].join("/");
            }
        }

        // The game's tooltip lays out its lines top down (ToolTip.applyData). Never touch native line Y positions
        // when the tooltip already fits above the bottom block (preventing the owned-item selection flicker); only
        // shrink and reflow description lines below the icon when the tooltip actually overflows limit.
        private static const SHRINK_STEPS:Array = [0.93, 0.87, 0.81, 0.75];
        private var tipSize:Dictionary = new Dictionary(true); // a line's own letter size, as the game made it
        private function shrinkText(tip:DisplayObject, limit:Number):void {
            var left:Array = (tip as Object).leftTextList as Array;
            var right:Array = (tip as Object).rightTextList as Array;
            if (left == null || left.length == 0) {
                return;
            }
            var desc:Array = [];
            var curBottom:Number = 0;
            for (var i:int = 0; i < left.length; i++) {
                var tf:TextField = left[i] as TextField;
                if (tf == null) {
                    return;
                }
                if (tf.x < 20) { // not moved beside the icon
                    desc.push(i);
                    if (tipSize[tf] == null) {
                        var f0:TextFormat = tf.length > 0 ? tf.getTextFormat(0, 1) : tf.defaultTextFormat;
                        tipSize[tf] = f0.size != null ? Number(f0.size) : 13;
                    }
                }
                if (tf.visible && tf.y + tf.height > curBottom) {
                    curBottom = tf.y + tf.height;
                }
            }
            if (desc.length == 0) {
                return;
            }
            // Already fits cleanly at its native layout: do not rewrite any line positions!
            if (tip.y + curBottom * tip.scaleY <= limit) {
                return;
            }
            var firstDesc:int = int(desc[0]);
            var baseY:Number = TextField(left[firstDesc]).y;
            var used:Number = 1;
            var y:Number = curBottom;
            for (var st:int = 0; st < SHRINK_STEPS.length; st++) {
                var k:Number = SHRINK_STEPS[st];
                for each (var di:int in desc) {
                    var t:TextField = left[di] as TextField;
                    var want:Number = Math.max(10, Math.round(Number(tipSize[t]) * k));
                    var fm:TextFormat = t.length > 0 ? t.getTextFormat(0, 1) : t.defaultTextFormat;
                    if (Number(fm.size) != want) {
                        var nf:TextFormat = new TextFormat();
                        nf.size = want;
                        t.setTextFormat(nf);
                    }
                }
                y = baseY;
                for (var j:int = firstDesc; j < left.length; j++) {
                    var lt:TextField = left[j] as TextField;
                    if (lt.y != y) {
                        lt.y = y;
                    }
                    var rt:TextField = right != null && j < right.length ? right[j] as TextField : null;
                    if (rt != null && rt.y != y) {
                        rt.y = y;
                    }
                    y += lt.height;
                }
                used = k;
                if (tip.y + y * tip.scaleY <= limit) {
                    break;
                }
            }
            if (used < 1) {
                log("[dgshop] info " + sel + ": text at " + Math.round(used * 100) + "% to fit above the block" +
                    (tip.y + y * tip.scaleY > limit ? " (still " + Math.round(tip.y + y * tip.scaleY - limit) + " px over)" : ""));
            }
        }

        // the bounds of what shows of o, in c's space: visible parts with some alpha only
        private static function shown(o:DisplayObject, c:DisplayObject):Rectangle {
            var r:Rectangle = new Rectangle();
            if (!o.visible || o.alpha <= 0.01) {
                return r;
            }
            var box:DisplayObjectContainer = o as DisplayObjectContainer;
            if (box == null || box.numChildren == 0) {
                return o.getBounds(c);
            }
            for (var i:int = 0; i < box.numChildren; i++) {
                var k:Rectangle = shown(box.getChildAt(i), c);
                if (k.width > 0 || k.height > 0) {
                    r = r.width == 0 && r.height == 0 ? k : r.union(k);
                }
            }
            return r;
        }

        // ---- small parts ----

        // a price: the shop's flame, then the number in the warm off-white with its glow (red: not enough vim)
        private static function priceTag(s:String, ok:Boolean, size:Number, flame:Boolean = true):Sprite {
            var p:Sprite = new Sprite();
            var x:Number = 0;
            if (flame && s != "") {
                var fh:Number = Math.round(size * 0.7);
                var f:DisplayObject = vim(fh);
                f.y = Math.round(size * 0.3);
                p.addChild(f);
                x = vimW(fh) + 3;
            }
            var t:TextField = txt(size, ok ? PRICE : RED);
            t.text = s;
            t.x = x - 2;
            t.y = -2;
            t.width = t.textWidth + 6;
            p.addChild(t); // no glow: a filter on every price costs frames in the client, and [] on a text threw there
            tagW = x + t.textWidth + 2;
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

        // an item's icon as the game loads it (img://, the shop row's icon), size x size
        // own: for a tile kept for the whole match (keep), which holds its icon for good, out of the pool
        private function icon(k:String, size:Number, own:Boolean = false):Sprite {
            var r:Object = rows[k];
            var path:String = r != null && r.icon is String ? String(r.icon) : "";
            if (path == "") {
                return new Sprite();
            }
            var s:Sprite = pooledIcon(path, size);
            if (own) {
                var list:Array = iconPool[path + "@" + size] as Array;
                list.splice(list.indexOf(s), 1);
            }
            return s;
        }


        // The shop movie leaving the stage (the match ends): stop every frame's work and let go of the pictures, so
        // nothing of the shop lives on in the client after the game.
        private function onGone(e:Event):void {
            removeEventListener(Event.ENTER_FRAME, onFrame);
            hideTip();
            releaseIcons();
            for each (var a:Sprite in infoArts) {
                try {
                    Loader(Sprite(a.getChildAt(0)).getChildAt(0)).unloadAndStop();
                } catch (err:Error) {
                }
            }
            infoArts = {};
        }

        private function onBack(e:Event):void {
            addEventListener(Event.ENTER_FRAME, onFrame, false, 0, false);
            drawn = ""; // the pooled pictures were let go: draw again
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

        private static function freeIcons():void {
            for each (var list:Array in iconPool) {
                for each (var f:Sprite in list) {
                    if (f.parent != null) {
                        f.parent.removeChild(f);
                    }
                }
            }
        }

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
                ld.width = size;
                ld.height = size;
            });
            try {
                ld.load(new URLRequest("img://" + path));
            } catch (err:Error) {
            }
            s.addChild(ld);
            list.push(s);
            iconGiven[s] = iconGen;
            return s;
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

        // ---- the item tooltip on hover ----
        // The game's own lists show an item's tooltip while the mouse is over it (ItemShopUI._OnItemRollOver). They are
        // hidden here, so the tiles ask for the same tooltip. One at a time; w and h are the tile's drawn size, since a
        // clip with a masked picture reports the whole atlas.
        private static const TIP_NAME:String = "dgShopHover";
        private static const TIP_TOP:int = 22; // the game keeps a tooltip this far from the screen's edge
        private var tipTile:Sprite = null, tipW:Number = 0, tipH:Number = 0;

        private function hoverTip(s:Sprite, k:String, w:Number, h:Number):void {
            s.addEventListener(MouseEvent.ROLL_OVER, function (e:MouseEvent):void {
                try {
                    showTip(s, k, w, h);
                } catch (err:Error) {
                    oops("tip", err);
                }
            }, false, 0, false);
            s.addEventListener(MouseEvent.ROLL_OUT, function (e:MouseEvent):void {
                if (tipTile == s) {
                    hideTip();
                }
            }, false, 0, false);
        }

        private function container():Object {
            return Object(getDefinitionByName("maxis.constants.Common")).GetContainer();
        }

        private function tileRect(s:Sprite, w:Number, h:Number):Object {
            var a:Point = s.localToGlobal(new Point(0, 0));
            var b:Point = s.localToGlobal(new Point(w, h));
            return {x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y};
        }

        private function showTip(s:Sprite, k:String, w:Number, h:Number):void {
            hideTip();
            var box:Object = container();
            if (box == null || stage == null || rows[k] == null) {
                return;
            }
            var common:Object = getDefinitionByName("maxis.constants.Common");
            var data:Object = Object(getDefinitionByName("maxis.ToolTipHelpers")).BuildItemShopItemTooltip(assetOf(k));
            var r:Object = tileRect(s, w, h);
            tipTile = s;
            tipW = w;
            tipH = h;
            var tip:Object = box.ShowToolTip(s, data, TIP_NAME, TIP_NAME, common.kToolTipAlign_TopCenter, null, r);
            if (tip != null && r.y - tip.height - 5 < TIP_TOP) { // no room above: below, else beside the tile
                var at:uint = common.kToolTipAlign_BottomCenter;
                if (r.y + r.height + tip.height + 5 > stage.stageHeight) {
                    at = r.x + r.width + tip.width + 5 < stage.stageWidth ? common.kToolTipAlign_Right :
                                                                             common.kToolTipAlign_Left;
                }
                box.HideToolTip(TIP_NAME); // shown afresh: the game's fade would pull a moved one back
                tip = box.ShowToolTip(s, data, TIP_NAME, TIP_NAME, at, null, r);
            }
            if (tip is InteractiveObject) {
                noHit(InteractiveObject(tip));
            }
        }

        private function hideTip():void {
            if (tipTile == null) {
                return;
            }
            tipTile = null;
            try {
                container().HideToolTip(TIP_NAME);
            } catch (err:Error) {
                oops("tip off", err);
            }
        }

        // A tile taken away under the mouse (a click draws the page anew, the list is scrolled, the shop closes) sends no
        // roll out: the tooltip goes when its tile is gone, hidden or no longer under the mouse.
        private function checkTip():void {
            if (tipTile == null) {
                return;
            }
            if (shop.visible != true || !under(tipTile, tipW, tipH)) {
                hideTip();
            }
        }

        // s, w x h, is on screen with the mouse on it
        private function under(s:Sprite, w:Number, h:Number):Boolean {
            if (stage == null || s.stage == null) {
                return false;
            }
            for (var o:DisplayObject = s; o != null; o = o.parent) {
                if (!o.visible) {
                    return false;
                }
            }
            var r:Object = tileRect(s, w, h);
            return stage.mouseX >= r.x - 1 && stage.mouseX <= r.x + r.width + 1 &&
                   stage.mouseY >= r.y - 1 && stage.mouseY <= r.y + r.height + 1;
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

        // a name cut to fit w pixels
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

        private static function clip(s:String, n:int):String {
            s = Str.line(s);
            return s.length > n ? s.substr(0, n - 1) + "\u2026" : s;
        }

        // a fault logged once per place (the next build sends [dgshop] lines to the server log)
        private static var oopsSeen:Object = {};

        private static function oops(where:String, err:Error):void {
            if (oopsSeen[where]) {
                return;
            }
            oopsSeen[where] = true;
            var m:String = "[dgshop] fault " + where + ": " + (err != null ? err.message : "");
            trace(m);
            say(m);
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

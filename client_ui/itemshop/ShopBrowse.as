// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 the OpenDawngateServer contributors.
//
// The item shop's Items and Consumables tabs as the shop rework's design draws them (shop rework, phase 2), in the
// shop's own movie beside ShopRefund, ShopInfoPing and ShopGuides.
//
// The game's own item lists, filter column and Recommended row stay in the movie but are hidden (ShopGuides hides
// them every frame); this class draws in their place, in the frame's bands (frame.png coordinates = the movie's):
//  - the item tree tabs (y 80-118): All, then one tab per base item in the game's Basic order (Life, Resilience,
//    Will, Power, Time, Hunger), each with the base item's own icon and a bar in its group's colour;
//  - FILTER BY STAT (left, x 16-172): All items, then Offense / Utility / Defense, each with "All <group>" and the
//    shop's 12 filter stats (dgitems.json's filter tags); a pick dims what doesn't match;
//  - the centre (186,166 552x434): on All, Grid (every item in Basic / Advanced / Legendary bands, the game's
//    order) or Classic (the live shop's three columns: a Basic narrows Advanced to its upgrades, an Advanced shows its
//    Legendaries, with the path lines); on a tree tab, the base item, its Advanced items and, beside each, a framed
//    tray of the Legendaries it builds into; a search shows every match as cards;
//  - Current selection (right): the game's own item tooltip (mcSelToolTip, scaled down to fit when it is long),
//    then Builds from / Builds into chips and the pinned guide's next buy (ShopGuides tells it).
// Consumables: the same cards in one grid, no filter column.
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
    import flash.events.IOErrorEvent;
    import flash.events.MouseEvent;
    import flash.external.ExternalInterface;
    import flash.filters.ColorMatrixFilter;
    import flash.filters.GlowFilter;
    import flash.geom.Matrix;
    import flash.geom.Rectangle;
    import flash.net.URLRequest;
    import flash.text.TextField;
    import flash.text.TextFormat;
    import flash.utils.Dictionary;
    import flash.utils.getDefinitionByName;
    import flash.utils.getQualifiedClassName;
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
            tiers[2].sort(shopOrder);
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
        private static const GROUPS:Array = [["O", "Offense", 0xE07A3A], ["U", "Utility", 0x36B5C9], ["D", "Defense", 0xD1AA45]];
        private static const BASES:Array = ["basic_life", "basic_resilience", "basic_will", "basic_power", "basic_time",
            "basic_hunger"];
        private static const BASE_GROUP:Array = ["D", "D", "D", "O", "U", "O"];
        private static const TIER_RGB:Array = [0x33CC00, 0x0066FF, 0x9933FF, 0xE9B44A];
        private static const TIER_NAME:Array = ["Basic", "Advanced", "Legendary"];
        private static const DATA_PROVIDERS:Array = ["TierBasicData", "TierAdvData", "TierLegendData", "ConsumableData"];
        private static const LISTS:Array = ["mcTier1List", "mcTier2List", "mcTier3List"];
        private static const INV:Array = ["mcInv0", "mcInv1", "mcInv2", "mcInv3", "mcInv4", "mcInv5"];
        private static const SEARCH_BOX:String = "__dgShopSearch";
        private static const BUS:String = "__dgShopBus";
        // the used part of the shop's atlas (ItemShopUI_I12.dds from 344,768), cut out by add_live_classes.py
        private static const ATLAS:String = "UI/Scaleform/HUD/dg/ShopCut.dds";
        // the shop atlas's own parts (frame.png's tabs, item frame, field, buttons)
        private static const A_TAB:Rectangle = new Rectangle(67, 58, 137, 33);
        private static const A_TAB_ON:Rectangle = new Rectangle(207, 58, 134, 33);
        private static const A_FRAME:Rectangle = new Rectangle(67, 1, 56, 56);
        private static const A_VIM:Rectangle = new Rectangle(4, 208, 14, 22);
        // the frame's bands
        private static const MID_X:Number = 186, MID_Y:Number = 166, MID_W:Number = 552, MID_H:Number = 434;
        private static const RAIL_X:Number = 16, RAIL_Y:Number = 166, RAIL_W:Number = 156, RAIL_H:Number = 434;
        private static const SIDE_X:Number = 766, SIDE_W:Number = 238, SIDE_BOTTOM:Number = 571;
        // colours (the shop's and the design's)
        private static const WHITE:uint = 0xFFFFFF, LABEL:uint = 0xF2F2F2, DIM:uint = 0xA79F93, MUTED:uint = 0x9C9A9C;
        private static const ACCENT:uint = 0x83F5EA, TEAL:uint = 0x3FB8B0, PRICE:uint = 0xEFE4C4, RED:uint = 0xFF7663;
        private static const LINE:uint = 0x3D382E, TREE_LINE:uint = 0x6B6250, OWN:uint = 0x8FF08F, LIT:uint = 0xFFD37A;
        private static const LIT_SOFT:Array = [0xA98A4C, 0x5E4E2E, 0x2E281C]; // fading out, without a filter
        private static const PRICE_GLOW:GlowFilter = new GlowFilter(0xFFC85A, 0.45, 4, 4, 1, 2);
        private static const SEL_GLOW:GlowFilter = new GlowFilter(ACCENT, 0.5, 10, 10, 1, 2);
        private static const DESAT:ColorMatrixFilter = new ColorMatrixFilter([
            0.43, 0.43, 0.04, 0, 0, 0.17, 0.62, 0.11, 0, 0, 0.17, 0.43, 0.30, 0, 0, 0, 0, 0, 1, 0]);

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
        private var affordSig:int = 0;

        // how many of the priced items the vim covers now
        private function affordable():int {
            var vim:int = vimNow();
            var n:int = 0;
            for each (var c:Object in prices) {
                if (c.p >= 0 && vim >= c.p) {
                    n++;
                }
            }
            return n;
        }
        // parts
        private var layer:Sprite = null;         // everything of ours
        private var tabsBox:Sprite = null, strip:Sprite = null, rail:Sprite = null, railBody:Sprite = null;
        private var mid:Sprite = null, midBody:Sprite = null, midBar:Shape = null, side:Sprite = null;
        private var railScroll:Number = 0, midScroll:Number = 0;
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
                l.sort(shopOrder);
            }
            addEventListener(Event.ENTER_FRAME, onFrame, false, 0, false);
            addEventListener(Event.REMOVED_FROM_STAGE, onGone, false, 0, true);
            addEventListener(Event.ADDED_TO_STAGE, onBack, false, 0, true);
        }

        // one order for the tabs, Grid and Classic: Life, Resilience, Will, Power, Time, Hunger; in each the Advanced
        // items as its tab shows them, and the Legendaries beside those they share an Advanced item with
        private function shopOrder(a:String, b:String):int {
            return rank(a) - rank(b);
        }

        private function rank(k:String):int {
            var it:Object = items[k];
            if (it.t == 0 || it.t > 2) {
                return it.t == 0 ? BASES.indexOf(k) : it.ord;
            }
            var b:String = treeOf(k);
            var a:String = it.t == 1 ? k : String(it.frm[0]);
            return BASES.indexOf(b) * 10000 + (items[b].into as Array).indexOf(a) * 100
                + (it.t == 1 ? 0 : (items[a].into as Array).indexOf(k));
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
                if (barDrag) {
                    dragBar();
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
            rail.graphics.beginFill(0, 0.01); // the wheel's area
            rail.graphics.drawRect(0, 0, RAIL_W, RAIL_H);
            rail.graphics.endFill();
            rail.addEventListener(MouseEvent.MOUSE_WHEEL, function (e:MouseEvent):void {
                railScroll = scrollBy(railBody, railScroll, e.delta, RAIL_H);
            });
            mid.x = MID_X;
            mid.y = MID_Y;
            midBody = new Sprite();
            mid.addChild(midBody);
            mid.graphics.beginFill(0, 0.01);
            mid.graphics.drawRect(0, 0, MID_W, MID_H);
            mid.graphics.endFill();
            midFixed = new Shape();
            mid.addChildAt(midFixed, 0);
            mid.addEventListener(MouseEvent.MOUSE_DOWN, barDown, false, 0, false);
            midBar = new Shape();
            mid.addChild(midBar);
            mid.addEventListener(MouseEvent.MOUSE_WHEEL, function (e:MouseEvent):void {
                if (gridShown()) {
                    var n:int = stops.indexOf(midScroll) + (e.delta > 0 ? -1 : 1); // a line at a time
                    midScroll = stops[Math.max(0, Math.min(n, stops.length - 1))];
                    clampMid();
                    return;
                }
                midScroll = scrollBy(midBody, midScroll, e.delta, MID_H);
                drawBar();
            });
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

        // ---- every frame ----

        private function tick():void {
            if (shop.visible != true) {
                wasOpen = false;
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
                readRows();
                lightning();
            }
            if (layer != null && layer.visible) {
                fitTip(); // every frame so Current Selection never flickers for 1-2 frames after a click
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
            layer.visible = t == "items" || t == "cons";
            if (!layer.visible) {
                return;
            }
            var nx:Object = bus.next;
            if (frames % 30 == 0) {
                affordSig = affordable(); // red prices turn back when the vim comes in: a redraw only then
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
            var sig:String = [t, tree, view, filt, grp, query, sel, own, cpB, cpA, heldSig, nx != null ? nx.k + nx.author : "",
                rowsCount, affordSig, railOpen.join(""), ticked().join(",")].join("/");
            if (sig != drawn) {
                drawn = sig;
                draw();
            }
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
            return f != null ? digits(f.text) : -1;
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
            for each (var n:String in INV.concat(["mcCons0", "mcCons1"])) {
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
            for each (var n:String in INV.concat(["mcCons0", "mcCons1"])) {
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

        private function searchText():String {
            var box:DisplayObjectContainer = shop.getChildByName(SEARCH_BOX) as DisplayObjectContainer;
            if (box == null || box.numChildren < 3 || !box.getChildAt(2).visible) {
                return ""; // its clear button shows while a search is on
            }
            var f:TextField = box.getChildAt(1) as TextField;
            return f != null ? Str.trim(f.text) : "";
        }

        // a click: the game's own calls, as its lists make them
        private function select(k:String, buy:Boolean):Boolean {
            var r:Object = rows[k];
            var it:Object = items[k];
            if (r == null || it == null) {
                return false;
            }
            own = "";
            var ok:Object = ExternalInterface.call(it.t == 3 ? "MaxisItemShop.OnConsClicked" : "MaxisItemShop.OnItemClicked", r.id);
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

        private function draw():void {
            iconGen++;
            freeIcons(); // every pooled picture leaves its old parent before that parent is dropped
            hNow = held();
            clear(tabsBox);
            clear(strip);
            clear(railBody);
            clear(midBody);
            midFixed.graphics.clear();
            clear(side);
            midBar.graphics.clear();
            rail.visible = tab == "items";
            try {
                drawPanes();
            } catch (err:Error) {
                oops("pane " + tab + "/" + tree + "/" + view, err);
            }
            try {
                fitRows(midBody, midScroll, MID_H);
                clampMid();
            } catch (err2:Error) {
                oops("fit", err2);
            }
            try {
                drawSide();
            } catch (err3:Error) {
                oops("side", err3);
            }
        }

        private function drawPanes():void {
            if (tab == "items") {
                drawTabs();
                head("Filter by stat", 18);
                drawRail();
                if (query != "") {
                    head("Search results", 190);
                    drawSearch();
                } else if (tree < 0) {
                    if (view == "classic") {
                        head("Pick an item to see its upgrades", 190);
                    }
                    drawToggle();
                    if (view == "classic") {
                        drawClassic();
                    } else {
                        drawGrid();
                    }
                } else {
                    head("Basic", 192);
                    head("Advanced", 288);
                    head("Legendary", 380);
                    drawTree(BASES[tree]);
                }
            } else {
                head("Consumables", 190, 13);
                drawCons();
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

        // the tree tabs: All 54 wide, the six base items share the rest of 14-742
        private function drawTabs():void {
            var x:Number = 14;
            for (var i:int = -1; i < BASES.length; i++) {
                var w:Number = i < 0 ? 54 : (742 - 72 - 5 * 4) / 6;
                var on:Boolean = query == "" && tree == i;
                var b:Sprite = new Sprite();
                b.x = Math.round(x);
                b.y = 80;
                b.addChild(slice3(on ? A_TAB_ON : A_TAB, 8, Math.round(w), 38));
                var label:TextField = txt(14, on ? WHITE : LABEL);
                label.text = i < 0 ? "All" : String(items[BASES[i]].name); // our table's plain name
                var iw:Number = i < 0 ? 0 : 29;
                fitText(label, w - iw - 10);
                var lw:Number = label.textWidth + 4;
                var lx:Number = Math.round((w - lw - iw) / 2);
                if (i >= 0) {
                    var ic:Sprite = icon(BASES[i], 24);
                    ic.x = lx;
                    ic.y = 7;
                    b.addChild(ic);
                }
                label.x = lx + iw - 2;
                label.y = 9;
                label.width = lw + 6;
                b.addChild(label);
                var gc:uint = i < 0 ? 0x8A8170 : groupRgb(BASE_GROUP[i]);
                var bar:Shape = new Shape();
                bar.graphics.beginFill(gc, on ? 1 : 0.5);
                bar.graphics.drawRect(0, 42, Math.round(w), 3);
                bar.graphics.endFill();
                if (on) {
                    bar.filters = [new GlowFilter(gc, 0.9, 8, 8, 1, 2)];
                }
                b.addChild(bar);
                button(b, tabPick(i));
                tabsBox.addChild(b);
                x += w + 4;
            }
        }

        // cut a label with an ellipsis until it is no wider than w
        private static function fitText(t:TextField, w:Number):void {
            var full:String = t.text;
            var n:int = full.length;
            while (n > 1 && t.textWidth > w) {
                n--;
                t.text = full.substr(0, n) + "\u2026";
            }
        }

        private function tabPick(i:int):Function {
            return function ():void {
                clearSearch();
                tree = i;
                midScroll = 0;
                drawn = "";
            };
        }

        // a guide's item opened from the Guides tab: its Basic item's tree, scrolled to the top
        private function showItem(k:String):void {
            if (items[k] == null) {
                return;
            }
            clearSearch();
            if (items[k].t < 3) {
                var b:String = treeOf(k);
                tree = BASES.indexOf(b);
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
                tree = BASES.indexOf(treeOf(k));
            }
            midScroll = 0;
            drawn = "";
        }

        private function clearSearch():void {
            var box:DisplayObjectContainer = shop.getChildByName(SEARCH_BOX) as DisplayObjectContainer;
            if (box != null && box.numChildren > 2 && box.getChildAt(2).visible) {
                // ShopInfoPing's own clear button puts its lists and placeholder back
                box.getChildAt(2).dispatchEvent(new MouseEvent(MouseEvent.CLICK, true));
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
            var x:Number = 612;
            for each (var v:Array in [["grid", "Grid", 46], ["classic", "Classic", 58]]) {
                var on:Boolean = view == v[0];
                var b:Sprite = new Sprite();
                b.x = x;
                b.y = 125;
                var g:Graphics = b.graphics;
                g.beginFill(on ? TEAL : 0x5D5640);
                g.drawRect(0, 0, Number(v[2]), 19);
                g.endFill();
                g.beginFill(on ? 0x2C4C4A : 0x1F1C1F);
                g.drawRect(1, 1, Number(v[2]) - 2, 17);
                g.endFill();
                var t:TextField = txt(11.5, on ? WHITE : LABEL, Number(v[2]), "center");
                t.text = String(v[1]);
                t.y = 1;
                b.addChild(t);
                button(b, viewPick(String(v[0])));
                strip.addChild(b);
                x += Number(v[2]) + 3;
            }
        }

        private function viewPick(v:String):Function {
            return function ():void {
                if (v != view) { // the two filter columns work differently: each view starts without a filter
                    filt = -1;
                    grp = "";
                    clearTicks();
                    railScroll = 0;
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
            var y:Number = 2;
            if (view != "classic") {
                y = railRow("All items", -1, "", y, 0, true);
            }
            for (var gi:int = 0; gi < GROUPS.length; gi++) {
                var g:Array = GROUPS[gi] as Array;
                if (view == "classic") {
                    // the original shop's filter column: each group a header that opens and closes, its stats with
                    // tick boxes; a stat no item left in the lists has is grey
                    var open:Boolean = railOpen[gi] == 1;
                    y = railHead(String(g[1]), gi, open, y);
                    for (var ti:int = 0; open && ti < FILTERS.length; ti++) {
                        if (FILTERS[ti][0] == g[0]) {
                            y = tickRow(String(FILTERS[ti][1]), ti, y);
                        }
                    }
                    continue;
                } else {
                    var h:TextField = txt(15, LABEL);
                    h.text = String(g[1]);
                    h.x = 2;
                    h.y = y + 3;
                    h.width = 150;
                    railBody.addChild(h);
                    y += 24;
                }
                y = railRow("All " + String(g[1]).toLowerCase(), -1, String(g[0]), y, uint(g[2]), true);
                for (var i:int = 0; i < FILTERS.length; i++) {
                    if (FILTERS[i][0] == g[0]) {
                        y = railRow(String(FILTERS[i][1]), i, "", y, uint(g[2]), false);
                    }
                }
            }
            fitRows(railBody, railScroll, RAIL_H);
            var over:Number = y - RAIL_H;
            if (over > 0) {
                var bar:Shape = new Shape();
                var th:Number = Math.max(30, RAIL_H * RAIL_H / (y + 4));
                bar.graphics.beginFill(0x5D5640, 0.9);
                bar.graphics.drawRect(RAIL_W - 6, railScroll / over * (RAIL_H - th), 4, th);
                bar.graphics.endFill();
                strip.addChild(bar);
                bar.x = RAIL_X;
                bar.y = RAIL_Y;
            }
            railMax = Math.max(0, over);
        }

        private var railMax:Number = 0, midMax:Number = 0;
        private var midFixed:Shape = null;

        // a Classic group header (150 x 24): framed, a triangle that points right when closed and down when open
        private function railHead(label:String, gi:int, open:Boolean, y:Number):Number {
            var b:Sprite = new Sprite();
            b.x = 2;
            b.y = y + 2;
            var gr:Graphics = b.graphics;
            gr.beginFill(0x2C2822);
            gr.drawRect(0, 0, 150, 24);
            gr.endFill();
            gr.beginFill(open ? 0x1C2A29 : 0x1A1715);
            gr.drawRect(1, 1, 148, 22);
            gr.endFill();
            gr.beginFill(TEAL);
            if (open) {
                gr.moveTo(7, 9);
                gr.lineTo(17, 9);
                gr.lineTo(12, 15);
                gr.lineTo(7, 9);
            } else {
                gr.moveTo(9, 7);
                gr.lineTo(15, 12);
                gr.lineTo(9, 17);
                gr.lineTo(9, 7);
            }
            gr.endFill();
            var t:TextField = txt(14, open ? TEAL : WHITE);
            t.text = label;
            t.x = 22;
            t.y = 2;
            t.width = 126;
            b.addChild(t);
            button(b, function ():void {
                railOpen[gi] = open ? 0 : 1;
                for (var i:int = 0; i < FILTERS.length; i++) {
                    if (FILTERS[i][0] == GROUPS[gi][0]) {
                        delete ticks[i];
                    }
                }
                filterChanged();
            });
            railBody.addChild(b);
            return y + 28;
        }

        // a Classic stat with its tick box
        private function tickRow(label:String, f:int, y:Number):Number {
            var on:Boolean = ticks[f] === true;
            var can:Boolean = on || anyWith(f);
            var b:Sprite = new Sprite();
            b.x = 2;
            b.y = y;
            var gr:Graphics = b.graphics;
            gr.beginFill(0, 0.01);
            gr.drawRect(0, 0, 150, 21);
            gr.endFill();
            gr.beginFill(on ? TEAL : 0x5D5640);
            gr.drawRect(4, 4, 13, 13);
            gr.endFill();
            gr.beginFill(0x14110F);
            gr.drawRect(5, 5, 11, 11);
            gr.endFill();
            if (on) {
                gr.beginFill(TEAL);
                gr.drawRect(7, 7, 7, 7);
                gr.endFill();
            }
            var t:TextField = txt(13, on ? TEAL : WHITE);
            t.text = label;
            t.x = 22;
            t.y = 0;
            t.width = 128;
            b.addChild(t);
            if (can) {
                button(b, function ():void {
                    if (on) {
                        delete ticks[f];
                    } else {
                        ticks[f] = true;
                    }
                    filterChanged();
                });
            } else {
                b.alpha = 0.35;
            }
            railBody.addChild(b);
            return y + 21;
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

        private function filtering():Boolean {
            return view == "classic" ? railOpen.indexOf(1) >= 0 : filt >= 0 || grp != "";
        }

        private function railRow(label:String, f:int, g:String, y:Number, dot:uint, bold:Boolean):Number {
            var on:Boolean = f >= 0 ? filt == f : (g != "" ? grp == g && filt < 0 : filt < 0 && grp == "");
            var b:Sprite = new Sprite();
            b.x = 2;
            b.y = y;
            var gr:Graphics = b.graphics;
            if (on) {
                var m:Matrix = new Matrix();
                m.createGradientBox(150, 21, 0, 0, 0);
                gr.beginGradientFill(GradientType.LINEAR, [0x1F4442, 0x15201F], [1, 1], [0, 255], m);
                gr.drawRect(0, 0, 150, 21);
                gr.endFill();
                gr.beginFill(ACCENT);
                gr.drawRect(0, 0, 2, 21);
                gr.endFill();
            } else {
                gr.beginFill(0, 0.01);
                gr.drawRect(0, 0, 150, 21);
                gr.endFill();
            }
            var tx:Number = 6;
            if (dot != 0) {
                gr.beginFill(dot, bold ? 1 : 0.5);
                gr.drawCircle(10, 10, 4);
                gr.endFill();
                tx = 20;
            }
            var t:TextField = txt(13, WHITE);
            t.text = label;
            t.x = tx;
            t.y = 0;
            t.width = 150 - tx;
            b.addChild(t);
            button(b, function ():void {
                filt = f;
                grp = f >= 0 ? "" : g;
                midScroll = 0;
            });
            railBody.addChild(b);
            return y + 21; // 21 a row: the whole column fits, no scrolling
        }

        private function matches(it:Object):Boolean {
            if (view == "classic") {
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

        // Grid: every item on one page, a panel for each tier. Inside a panel the items follow the tabs' order. A filter
        // lights up what matches, darkens the rest and brings the first match into view.
        private function drawGrid():void {
            head("Every item", 190);
            var y:Number = 0;
            var first:Number = -1;
            panels = [];
            stops = [];
            bands = [];
            for (var t:int = 0; t < 3; t++) {
                var l:Array = tiers[t];
                var top:Number = y;
                var h:TextField = txt(13, TIER_RGB[t]);
                h.text = String(TIER_NAME[t]).toUpperCase();
                h.x = 8;
                h.y = y + 1;
                h.width = 200;
                h.height = 20;
                midBody.addChild(h);
                y += PANEL_HEAD + 3;
                var row:Number = y;
                var col:int = 0;
                var fam:String = "";
                for (var i:int = 0; i < l.length; i++) {
                    var b:String = t == 2 ? treeOf(l[i]) : ""; // 59 Legendaries: a band for each Basic item they come from
                    if (col == 8 || b != fam) {
                        if (i > 0) {
                            row += BLOCK_H;
                        }
                        col = 0;
                    }
                    if (col == 0 && (t < 2 || b != fam)) { // a family's lines stay together
                        stops.push(i == 0 ? top : row + (t == 2 ? 1 : -2));
                    }
                    if (b != fam) {
                        if (fam != "") {
                            bands[bands.length - 1][1] = row;
                            row += 3;
                        }
                        bands.push([row, row]);
                        familyMark(b, row);
                        fam = b;
                    }
                    var c:Sprite = block(l[i]);
                    c.x = 51 + col * 61;
                    c.y = row;
                    midBody.addChild(c);
                    if (first < 0 && filtering() && matches(items[l[i]])) {
                        first = row;
                    }
                    col++;
                }
                y = row + BLOCK_H;
                if (fam != "") {
                    bands[bands.length - 1][1] = y;
                }
                y += 3;
                panels.push([top, y]);
                y += 8;
            }
            midMax = Math.max(0, y - 8 - MID_H);
            for each (var at:Number in stops) {
                if (at >= midMax) { // the last stop starts with a whole line too
                    midMax = at;
                    break;
                }
            }
            var now:String = filt + grp;
            if (now != litFor) {
                litFor = now;
                midScroll = first > MID_H - BLOCK_H ? Math.min(midMax, first - BLOCK_H) : 0;
            }
        }

        // the Basic item a band of Legendaries comes from, at its left
        private function familyMark(b:String, y:Number):void {
            var s:Sprite = new Sprite();
            s.y = y;
            var ic:Sprite = icon(b, 24);
            ic.x = 13;
            ic.y = 10;
            s.addChild(ic);
            var t:TextField = txt(10.5, WHITE);
            t.text = String(items[b].name);
            t.x = Math.round(25 - t.textWidth / 2) - 2;
            t.y = 36;
            t.width = t.textWidth + 6;
            t.height = 17;
            s.addChild(t);
            midBody.addChild(s);
        }

        // the tier panels behind the items. They are taller than the page, so they can't scroll with it (fitRows hides
        // what doesn't fit wholly): the part in view is drawn again at every scroll.
        private function drawPanels():void {
            if (!gridShown()) {
                return;
            }
            var g:Graphics = midFixed.graphics;
            g.clear();
            for (var t:int = 0; t < panels.length; t++) {
                var a:Number = Math.max(0, panels[t][0] - midScroll);
                var b:Number = Math.min(MID_H, panels[t][1] - midScroll);
                if (b - a < 2) {
                    continue;
                }
                g.beginFill(0x4A4436);
                g.drawRect(0, a, 540, b - a);
                g.endFill();
                g.beginFill(0x1B191B);
                g.drawRect(1, a + 1, 538, b - a - 2);
                g.endFill();
                if (t == 2) {
                    for each (var f:Array in bands) {
                        var fa:Number = Math.max(a + 1, f[0] - midScroll);
                        var fb:Number = Math.min(b - 1, f[1] - midScroll);
                        if (fb - fa > 1) {
                            g.beginFill(0x252226);
                            g.drawRect(2, fa, 536, fb - fa);
                            g.endFill();
                            g.beginFill(0x343036);
                            g.drawRect(2, fa, 47, fb - fa);
                            g.endFill();
                        }
                    }
                }
                var hb:Number = panels[t][0] - midScroll + PANEL_HEAD;
                if (hb - a > 2) {
                    g.beginFill(0x2A2622);
                    g.drawRect(1, a + 1, 538, hb - a - 1);
                    g.endFill();
                    g.beginFill(TIER_RGB[t]);
                    g.drawRect(1, hb - 1, 538, 1);
                    g.endFill();
                }
            }
        }

        private function gridShown():Boolean {
            return tab == "items" && tree < 0 && view == "grid" && query == "";
        }

        private static const PANEL_HEAD:Number = 21;
        private var stops:Array = [];  // where the page can rest: at the top of a line or family, so none is half gone
        private var bands:Array = [];  // the same for each family of Legendaries
        private var panels:Array = []; // each tier's top and bottom on the page

        // the scroll bar can be dragged, or clicked where to go
        private function barDown(e:MouseEvent):void {
            if (midMax > 0 && mid.mouseX > MID_W - 12 && stage != null) {
                barDrag = true;
                stage.addEventListener(MouseEvent.MOUSE_UP, barUp, false, 0, false);
            }
        }

        private function barUp(e:MouseEvent):void {
            barDrag = false;
            e.currentTarget.removeEventListener(MouseEvent.MOUSE_UP, barUp);
        }

        private function dragBar():void {
            var th:Number = Math.max(30, MID_H * MID_H / (MID_H + midMax));
            midScroll = (mid.mouseY - th / 2) / (MID_H - th) * midMax;
            clampMid();
        }

        private static const BLOCK_H:Number = 66;
        private var litFor:String = "-1"; // the filter the page was last scrolled for
        private var barDrag:Boolean = false;

        private static function groupName(g:String):String {
            for each (var a:Array in GROUPS) {
                if (a[0] == g) {
                    return String(a[1]);
                }
            }
            return "";
        }

        // an item on the Items page: picture, name and price under each other, no plate unless it is picked or lit (kept
        // and used again: a redraw of 90 new ones at every change of vim costs frames)
        private function block(k:String):Sprite {
            var it:Object = items[k];
            var w:Number = 60;
            var s:Sprite = keep("block:" + k, function ():Sprite {
                var t:Sprite = new MovieClip(); // dynamic: it carries mAssetId
                var st:Shape = new Shape();
                st.name = "st";
                t.addChild(st);
                t.addChild(glowShape(0, 0, w, BLOCK_H));
                var ic:Sprite = icon(k, 28, true);
                ic.x = 16;
                ic.y = 5;
                t.addChild(ic);
                var fr:Shape = crop(A_FRAME, 34, 34);
                fr.x = 13;
                fr.y = 2;
                t.addChild(fr);
                var size:Number = 12;
                var nm:TextField;
                do { // a long name gets smaller letters before it is cut
                    nm = txt(size, WHITE);
                    nm.width = w + 8;
                    nm.text = nameOf(k);
                    size -= 0.5;
                } while (nm.textWidth > w - 3 && size >= 9);
                clipTo(nameOf(k), nm, w + 1);
                nm.x = Math.round((w - nm.textWidth) / 2) - 2;
                nm.y = 34 + Math.max(0, Math.round((11.5 - size) * 0.9)); // small letters stand on the same line
                t.addChild(nm);
                var pr:Sprite = new Sprite();
                pr.name = "pr";
                t.addChild(pr);
                return t;
            }, k);
            var p:Object = price(k);
            var own:Boolean = hNow[k] > 0;
            var lit:Boolean = filtering() && matches(it);
            var on:Boolean = k == sel;
            var pt:Object = lastParts;
            var prs:Sprite = Sprite(pt.pr);
            clear(prs);
            if (p.p >= 0) {
                var tag:Sprite = priceTag(String(p.p), p.ok || own, 13);
                tag.x = Math.round((w - tagW) / 2);
                tag.y = 49;
                prs.addChild(tag);
            }
            var g:Graphics = Shape(pt.st).graphics;
            g.clear();
            g.beginFill(on ? ACCENT : LIT, on || lit ? 1 : 0.01); // the clear area takes the clicks
            g.drawRect(0, 0, w, BLOCK_H - 1);
            g.endFill();
            if (on || lit) {
                g.beginFill(on ? 0x203A39 : 0x3A2F18);
                g.drawRect(2, 2, w - 4, BLOCK_H - 5);
                g.endFill();
            }
            if (own) {
                check(prs.graphics, w - 14, 6, OWN);
            }
            DisplayObject(pt.gl).visible = false;
            s.visible = true;
            s.alpha = filtering() && !lit ? 0.25 : 1;
            return s;
        }

        // a stat filter in the trees: a warm light around what matches, the rest dark. Plain rims, no
        // glow filter: one per item costs frames in the client.
        private function lightUp(s:Sprite, k:String, w:Number):void {
            var old:DisplayObject = s.getChildByName("lit");
            if (old != null) {
                s.removeChild(old);
            }
            if (!filtering()) {
                return;
            }
            if (!matches(items[k])) {
                s.alpha = 0.2;
                return;
            }
            var l:Shape = new Shape();
            l.name = "lit";
            var h:Number = 80;
            for (var i:int = 3; i > 0; i--) {
                rim(l.graphics, -1 - i, -1 - i, w + 2 + 2 * i, h + 2 + 2 * i, 1, LIT_SOFT[i - 1]);
            }
            rim(l.graphics, -1, -1, w + 2, h + 2, 2, LIT);
            s.addChild(l);
        }

        // a tier's header: its name and count, then the cheapest to dearest price on the right
        private function band(t:int, l:Array, y:Number):Number {
            var h:TextField = txt(13, TIER_RGB[t]);
            h.text = String(TIER_NAME[t]).toUpperCase();
            h.x = 6;
            h.y = y;
            h.width = 200;
            midBody.addChild(h);
            var n:TextField = txt(14, DIM);
            n.text = String(l.length);
            n.x = 6 + h.textWidth + 10;
            n.y = y - 1;
            midBody.addChild(n);
            var ln:Shape = new Shape();
            ln.graphics.beginFill(LINE);
            ln.graphics.drawRect(6, y + 19, 540, 1);
            ln.graphics.endFill();
            midBody.addChild(ln);
            return y + 22;
        }

        // Classic: the live shop's three columns and its path behaviour
        private function drawClassic():void {
            // Nothing picked: the Basic items only. A filter: the Basic items that don't match go dark, the other two
            // columns hold only what matches.
            var filtered:Boolean = filtering();
            var path:Boolean = cpB != "" && !filtered;
            var fits:Function = function (k:String, ...z):Boolean { return matches(items[k]); };
            var lists:Array = [tiers[0],
                path ? items[cpB].into : (filtered ? tiers[1].filter(fits) : []),
                path && cpA != "" ? items[cpA].into : (filtered ? tiers[2].filter(fits) : [])];
            var off:Array = [0, 0, 0];
            if (path) {
                off[1] = Math.max(0, (lists[0] as Array).indexOf(cpB) + 0.5 - lists[1].length / 2);
                if (cpA != "") {
                    off[2] = Math.max(0, off[1] + (lists[1] as Array).indexOf(cpA) + 0.5 - lists[2].length / 2);
                }
            }
            var pos:Object = {};
            var bottom:Number = 0;
            for (var c:int = 0; c < 3; c++) {
                var cx:Number = 6 + c * 182;
                var h:TextField = txt(14, TIER_RGB[c], 175, "center");
                h.text = TIER_NAME[c];
                h.x = cx;
                h.y = 5;
                midBody.addChild(h);
                var hl:Shape = new Shape();
                hl.graphics.beginFill(LINE);
                hl.graphics.drawRect(cx, 27, 175, 1);
                hl.graphics.endFill();
                midBody.addChild(hl);
                var g:Graphics = midFixed.graphics; // the column rules stay put
                if (c < 2) {
                    g.beginFill(0x2C2822);
                    g.drawRect(cx + 178, 4, 1, MID_H - 8);
                    g.endFill();
                }
                var l:Array = lists[c];
                for (var i:int = 0; i < l.length; i++) {
                    var k:String = l[i];
                    var ry:Number = 30 + (i + off[c]) * 34;
                    var r:Sprite = crow(k, path && (k == cpB || k == cpA), filtered && !matches(items[k]), path);
                    r.x = cx;
                    r.y = ry;
                    midBody.addChild(r);
                    pos[k] = {l: cx, r: cx + rowW, y: ry + 17};
                    bottom = Math.max(bottom, ry + 34);
                }
            }
            if (path) {
                var lines:Shape = new Shape();
                if (cpA == "") {
                    for each (var a:String in items[cpB].into) {
                        link(lines.graphics, pos[cpB], pos[a], 0x3F7A35, false);
                    }
                } else {
                    link(lines.graphics, pos[cpB], pos[cpA], 0x9A6317, false);
                    for each (var lg:String in items[cpA].into) {
                        link(lines.graphics, pos[cpA], pos[lg], 0x3F7A35, true);
                    }
                }
                midBody.addChildAt(lines, 0);
            }
            midMax = Math.max(0, bottom + 4 - MID_H);
        }

        private static function link(g:Graphics, f:Object, t:Object, rgb:uint, arrow:Boolean):void {
            if (f == null || t == null) {
                return;
            }
            var mx:Number = f.r + (t.l - f.r) / 2;
            // 4 px lines as filled boxes (the client keeps a line style after lineStyle(), see rim)
            var x0:Number = Math.min(f.r, mx), y0:Number = Math.min(f.y, t.y), y1:Number = Math.max(f.y, t.y);
            box(g, x0, f.y - 2, Math.abs(mx - f.r) + 2, 4, rgb);
            box(g, mx - 2, y0 - 2, 4, y1 - y0 + 4, rgb);
            box(g, mx - 2, t.y - 2, t.l - (arrow ? 7 : 0) - mx + 2, 4, rgb);
            if (arrow) {
                g.beginFill(rgb);
                g.moveTo(t.l - 9, t.y - 6);
                g.lineTo(t.l, t.y);
                g.lineTo(t.l - 9, t.y + 6);
                g.lineTo(t.l - 9, t.y - 6);
                g.endFill();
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

        // a tree tab: the base item, its Advanced items in its own upgrade order, each with its Legendaries' tray
        private function drawTree(b:String):void {
            var advs:Array = items[b].into;
            var n:int = advs.length;
            var step:Number = Math.min(90, Math.floor((MID_H - 4) / Math.max(1, n))); // the tree always fits: no scrolling
            var hgt:Number = n * step - 4;
            var top:Number = Math.max(4, (MID_H - hgt) / 2);
            var on:String = own != "" ? own : sel;
            var path:Object = on != "" && treeOf(on) == b ? pathSet(on) : null;
            var g:Graphics = midBody.graphics;
            var base:Sprite = card(b, 76, "");
            base.x = 6;
            base.y = top + hgt / 2 - 40;
            cardW = 76;
            dimTo(base, b, path);
            midBody.addChild(base);
            g.beginFill(TREE_LINE);
            g.drawRect(82, base.y + 39, 9, 2);                    // base item to the bar
            g.drawRect(91, top + 39, 2, Math.max(2, hgt - 78));   // the bar
            g.endFill();
            legWant = legShown = 0;
            for (var i:int = 0; i < n; i++) {
                try {
                    treeRow(b, advs[i], top + i * step, path, g);
                } catch (err:Error) {
                    oops("tree row " + advs[i], err);
                }
            }
            midMax = Math.max(0, top + hgt + 4 - MID_H);
            log("[dgshop] tree " + b + " sel=" + sel + " legendaries " + legShown + "/" + legWant + " shown");
        }

        private var legWant:int = 0, legShown:int = 0;

        // one Advanced item of a tree: its card, the line from the bar, and the tray of its Legendaries
        private function treeRow(b:String, a:String, ry:Number, path:Object, g:Graphics):void {
            var other:Array = [];
            for each (var f:String in items[a].frm) {
                if (f != b) {
                    other.push(nameOf(f));
                }
            }
            var ac:Sprite = card(a, 76, other.length > 0 ? "+" + other.join(", ") : "");
            ac.x = 102;
            ac.y = ry + 3;
            cardW = 76;
            dimTo(ac, a, path);
            midBody.addChild(ac);
            g.beginFill(TREE_LINE);
            g.drawRect(91, ry + 42, 11, 2);   // bar to the Advanced item
            g.drawRect(178, ry + 42, 16, 2);  // Advanced item to its tray
            g.endFill();
            var legs:Array = items[a].into;
            // cards 72 wide, narrower when a tray would run past the pane (Energy's six in Lightning games)
            var lstep:Number = Math.min(84, Math.floor((MID_W - 194 - 8 - 4) / Math.max(1, legs.length)));
            var gap:Number = lstep >= 84 ? 12 : 6; // "or" between the cards only at full width
            var cw:Number = lstep - gap;
            var tw:Number = 4 + legs.length * cw + Math.max(0, legs.length - 1) * gap;
            // The tray is a plain shape in midBody, and its cards and "or" texts sit in midBody too, like the Advanced
            // cards: a kept card nested in a clip that a redraw drops broke in the client (build 14).
            // a stat filter alone decides what is dimmed (dimTo): the selected item's path must not dim what it matches
            var off:Boolean = !filtering() && path != null && !path[a];
            var tray:Shape = new Shape();
            tray.x = 194;
            tray.y = ry;
            var tg:Graphics = tray.graphics;
            tg.beginFill(0x451773);
            tg.drawRoundRect(0, 0, tw + 2, 86, 8, 8);
            tg.endFill();
            tg.beginFill(0x150B1E);
            tg.drawRoundRect(1, 1, tw, 84, 7, 7);
            tg.endFill();
            if (off) {
                tray.alpha = 0.25;
            }
            midBody.addChild(tray);
            for (var j:int = 0; j < legs.length; j++) {
                legWant++;
                try { // one card that fails can't take the rest of the tree down
                    var lc:Sprite = card(legs[j], cw, "");
                    lc.x = 194 + 3 + j * lstep;
                    lc.y = ry + 3;
                    cardW = cw;
                    dimTo(lc, legs[j], path);
                    if (off) {
                        lc.alpha = 0.25;
                    }
                    midBody.addChild(lc);
                    if (lc.visible && lc.alpha > 0.05 && lc.stage != null) {
                        legShown++;
                    }
                    if (j > 0 && gap == 12) {
                        var orTf:TextField = txt(10, 0x8A8478, 20, "center");
                        orTf.text = "or";
                        orTf.x = 194 + 3 + j * lstep - 16;
                        orTf.y = ry + 35;
                        if (off) {
                            orTf.alpha = 0.25;
                        }
                        midBody.addChild(orTf);
                    }
                } catch (err:Error) {
                    oops("tree card " + legs[j], err);
                }
            }
            // the arrow into the tray
            g.beginFill(TREE_LINE);
            g.moveTo(188, ry + 38);
            g.lineTo(194, ry + 43);
            g.lineTo(188, ry + 48);
            g.lineTo(188, ry + 38);
            g.endFill();
        }

        private var cardW:Number = 76;

        private function dimTo(s:Sprite, k:String, path:Object):void {
            if (filtering()) {
                lightUp(s, k, cardW);
            } else if (path != null && !path[k]) {
                s.alpha = 0.25;
            }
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

        // a search: every match as a card, Basic to Legendary, the game's order
        private function drawSearch():void {
            var y:Number = 4;
            var any:Boolean = false;
            var note:TextField = txt(14, DIM);
            note.text = "Results for \u201C" + clip(query, 30) + "\u201D";
            note.x = 6;
            note.y = y;
            note.width = 500;
            midBody.addChild(note);
            y += 24;
            for (var t:int = 0; t < 4; t++) {
                var l:Array = [];
                for each (var k:String in tiers[t]) {
                    if (searchHit(items[k])) {
                        l.push(k);
                    }
                }
                if (l.length == 0) {
                    continue;
                }
                any = true;
                if (t < 3) {
                    y = band(t, l, y);
                }
                for (var i:int = 0; i < l.length; i++) {
                    var c:Sprite = card(l[i], 76, "");
                    c.x = 6 + (i % 6) * 82;
                    c.y = y + Math.floor(i / 6) * 86;
                    midBody.addChild(c);
                }
                y += Math.ceil(l.length / 6) * 86 + 4;
            }
            if (!any) {
                var no:TextField = txt(14, DIM);
                no.text = "No item matches.";
                no.x = 6;
                no.y = y;
                no.width = 400;
                midBody.addChild(no);
            }
            midMax = Math.max(0, y - MID_H);
        }

        private function drawCons():void {
            var l:Array = tiers[3];
            for (var i:int = 0; i < l.length; i++) {
                var c:Sprite = card(l[i], 76, "");
                c.x = 1 + (i % 7) * 84;
                c.y = 1 + Math.floor(i / 7) * 86;
                midBody.addChild(c);
            }
            midMax = 0;
        }

        private function clampMid():void {
            midScroll = Math.max(0, Math.min(midScroll, midMax));
            if (gridShown()) {
                var near:Number = 0;
                for each (var at:Number in stops) {
                    if (Math.abs(at - midScroll) < Math.abs(near - midScroll)) {
                        near = at;
                    }
                }
                midScroll = near;
            }
            fitRows(midBody, midScroll, MID_H);
            drawPanels();
            drawBar();
        }

        private function drawBar():void {
            var g:Graphics = midBar.graphics;
            g.clear();
            if (midMax <= 0) {
                return;
            }
            var total:Number = MID_H + midMax;
            var th:Number = Math.max(30, MID_H * MID_H / total);
            g.beginFill(0x5D5640, 0.9);
            g.drawRect(MID_W - 8, 2 + midScroll / midMax * (MID_H - 4 - th), 4, th);
            g.endFill();
        }

        private function scrollBy(body:Sprite, at:Number, delta:int, room:Number):Number {
            var max:Number = body == midBody ? midMax : railMax;
            var v:Number = Math.max(0, Math.min(max, at - delta * 12));
            fitRows(body, v, room);
            return v;
        }

        // A list scrolls without a mask (the client hides what lies under a mask, though it takes its clicks): only the
        // parts that fit wholly show, the rest are hidden.
        private static function fitRows(body:Sprite, scroll:Number, room:Number):void {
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

        // ---- tiles ----

        // a grid icon (42): icon, the shop's item frame, the tier's bar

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
                var nm:TextField = txt(12.5, WHITE, w - 4, "center");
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
            }, k);
            var p:Object = price(k);
            var own:Boolean = hNow[k] > 0;
            var cant:Boolean = !p.ok && !own;
            var pt:Object = lastParts;
            TextField(pt.nm).textColor = WHITE;
            var prs:Sprite = Sprite(pt.pr);
            clear(prs);
            if (p.p >= 0) {
                var tag:Sprite = priceTag(String(p.p), !cant, 12);
                tag.x = Math.round((w - tagW) / 2);
                prs.addChild(tag);
            }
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

        private var rowW:Number = 0; // the last crow's drawn width

        // a Classic row (175 x 34): icon in its tier's colour, name in the tier's colour, the price
        private function crow(k:String, on:Boolean, dim:Boolean, path:Boolean):Sprite {
            var it:Object = items[k];
            var s:Sprite = new MovieClip(); // dynamic: it carries mAssetId
            var p:Object = price(k);
            var own:Boolean = hNow[k] > 0;
            var nm:TextField = txt(13, TIER_RGB[it.t]);
            nm.text = nameOf(k);
            nm.x = 37;
            nm.y = 1;
            nm.width = 135;
            var w:Number = path ? Math.min(173, 45 + Math.max(nm.textWidth, 40)) : 173;
            rowW = w;
            var g:Graphics = s.graphics;
            if (k == sel) {
                g.beginFill(0x203A39);
                g.drawRect(0, 0, w, 34);
                g.endFill();
                rim(g, 0, 0, w, 34, 1, TEAL);
            } else if (on) {
                g.beginFill(0xFFFFFF, 0.04);
                g.drawRect(0, 0, w, 34);
                g.endFill();
                rim(g, 0, 0, w, 34, 2, 0x8A7A55);
            } else {
                g.beginFill(0, 0.01);
                g.drawRect(0, 0, w, 34);
                g.endFill();
            }
            g.beginFill(0);
            g.drawRect(1, 0, 34, 34);
            g.endFill();
            g.beginFill(TIER_RGB[it.t]);
            g.drawRect(2, 1, 32, 32);
            g.endFill();
            var ic:Sprite = icon(k, 30);
            ic.x = 3;
            ic.y = 2;
            s.addChild(ic);
            s.addChild(nm);
            var pr:Sprite = priceTag(p.p >= 0 ? String(p.p) : "", p.ok || own, 12.5, false);
            pr.x = 37;
            pr.y = 16;
            s.addChild(pr);
            if (own) {
                g.beginFill(0x7AD47A);
                g.drawCircle(path ? 31 : w - 10, path ? 5 : 17, path ? 3.5 : 4);
                g.endFill();
            }
            if (dim) {
                s.alpha = 0.3;
            }
            tagItem(s, k);
            button(s, function ():void {
                if (filtering() && matches(it)) {
                    classicSel = k; // the filter stays, as in the original; an item it hides or darkens ends it
                    select(k, false);
                    return;
                }
                clearTicks();
                classicPick(k);
                classicSel = k; // picked here: not followed again
                select(k, false);
            }, function ():void { select(k, true); });
            return s;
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
        private function keep(id:String, make:Function, k:String):Sprite {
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

        private function drawSide():void {
            var hd:TextField = txt(15, LABEL);
            hd.text = "Current selection";
            hd.x = 764;
            hd.y = 126;
            hd.width = 240;
            side.addChild(hd);
            chipsFull = sideChips(false);
            chipsBlock = blockChips();
            chipsBlock.visible = false;
            chipsBar = barChips();
            chipsBar.visible = false;
            var it:Object = sel != "" ? items[sel] : null;
            var tipUp:Boolean = false;
            try {
                tipUp = it != null && shop.mcSelToolTip.visible == true && shop.mcSelToolTip.x < 3000;
            } catch (err:Error) {
            }
            // With an item, one fixed block for every item just above the vim box (fitTip makes the item's text fit
            // above it); with none, the pinned guide's next buy under the heading, as in the mock.
            chipsFull.y = CHIPS_FREE_Y;
            chipsFull.visible = !tipUp;
            chipsBlock.y = SIDE_BOTTOM - Number(chipsBlock.name);
            chipsBlock.visible = tipUp;
            side.addChild(chipsFull);
            side.addChild(chipsBlock);
            side.addChild(chipsBar);
            lastTip = "";
        }

        // Builds from, Builds into and the pinned guide's next buy; small: icons only (the mock's compact chips)
        private function sideChips(small:Boolean):Sprite {
            var chips:Sprite = new Sprite();
            chips.x = SIDE_X;
            var y:Number = 0;
            var it:Object = sel != "" ? items[sel] : null;
            if (it != null && tab == "items" && it.t < 3) {
                var from:Array = (it.frm as Array).slice();
                from.sort(function (a:String, b:String):int { return items[a].ord - items[b].ord; });
                y = chipRow(chips, "Builds from", from, y, small);
                y = chipRow(chips, "Builds into", it.into, y, small);
            }
            var nx:Object = bus.next;
            if (tab == "items" && nx != null && items[nx.k] != null) {
                y = chipRow(chips, "Pinned guide: " + clip(String(nx.author), 20) + ", next buy", [nx.k],
                    y + (y > 0 ? 4 : 0), small);
            }
            chips.name = String(y); // its height
            return chips;
        }

        private var chipsFull:Sprite = null, chipsBlock:Sprite = null, chipsBar:Sprite = null;

        // "Builds from" and "Builds into" in the bottom bar, under the selected item's name and vim line, for every item
        // alike: big icons (28 px in a 32 px frame), 16 px labels, one row each, at most BAR_PER icons
        // a row ("+N" past that). The item's text in the info panel never reaches here.
        private static const BAR_X:Number = 682, BAR_Y:Number = 686, BAR_ROW:Number = 34, BAR_ICONS_X:Number = 776;
        private static const BAR_PER:int = 6;
        private function barChips():Sprite {
            var box:Sprite = new Sprite();
            box.x = BAR_X;
            box.y = BAR_Y;
            var it:Object = sel != "" ? items[sel] : null;
            if (it == null || tab != "items" || it.t >= 3) {
                return box;
            }
            var from:Array = (it.frm as Array).slice();
            from.sort(function (a:String, b:String):int { return items[a].ord - items[b].ord; });
            var y:Number = 0;
            for each (var r:Array in [["Builds from", from], ["Builds into", it.into]]) {
                var l:Array = r[1] as Array;
                if (l.length == 0) {
                    continue;
                }
                var t:TextField = txt(16, LABEL);
                t.text = String(r[0]);
                t.y = y + 6;
                t.width = BAR_ICONS_X - BAR_X;
                box.addChild(t);
                for (var i:int = 0; i < l.length && i < BAR_PER; i++) {
                    var c:Sprite = bigChip(l[i]);
                    c.x = BAR_ICONS_X - BAR_X + i * 35;
                    c.y = y;
                    box.addChild(c);
                }
                if (l.length > BAR_PER) {
                    var more:TextField = txt(16, LABEL);
                    more.text = "+" + (l.length - BAR_PER);
                    more.x = BAR_ICONS_X - BAR_X + BAR_PER * 35;
                    more.y = y + 6;
                    box.addChild(more);
                }
                y += BAR_ROW;
            }
            return box;
        }

        private function bigChip(k:String):Sprite {
            var s:Sprite = new MovieClip(); // dynamic: it carries mAssetId
            var g:Graphics = s.graphics;
            box(g, 0, 0, 32, 32, TIER_RGB[items[k].t]);
            box(g, 1, 1, 30, 30, 0x201C20);
            var ic:Sprite = icon(k, 28);
            ic.x = 2;
            ic.y = 2;
            s.addChild(ic);
            tagItem(s, k);
            button(s, function ():void { select(k, false); }, function ():void { select(k, true); });
            return s;
        }

        // the bar's rows belong to the selected item: hidden while the bar shows another one (an owned item to sell)
        private function barFollows():void {
            if (chipsBar == null) {
                return;
            }
            var on:Boolean = sel != "" && tab == "items" && (bus == null || bus.inSell !== true);
            try {
                var tg:Object = shop.mcPurchaseTarget;
                if (on && tg != null && tg.visible == true && tg.mcIcon != null) {
                    var k:String = keyOfIcon(String(tg.mcIcon.Resource));
                    on = k == "" || k == sel;
                }
            } catch (err:Error) {
            }
            if (chipsBar.visible != on) {
                chipsBar.visible = on;
            }
        }

        // The fixed block: the same place and size for every item, its bottom on the vim box's top. One row each,
        // a label, then the icons (a second row only for more than BLOCK_PER icons): "Builds from", "Builds into",
        // and the pinned guide's next buy.
        private static const BLOCK_ROW:Number = 28, BLOCK_ICONS_X:Number = 80, BLOCK_PER:int = 6;
        private function blockChips():Sprite {
            var box:Sprite = new Sprite();
            box.x = SIDE_X;
            var it:Object = sel != "" ? items[sel] : null;
            var rowsOf:Array = []; // (Builds from / into: in the bottom bar, barChips)
            var nx:Object = bus.next;
            if (tab == "items" && nx != null && items[nx.k] != null) {
                rowsOf.push(["Next buy", [nx.k]]);
            }
            var y:Number = 0;
            for each (var r:Array in rowsOf) {
                var l:Array = r[1] as Array;
                if (l.length == 0) {
                    continue;
                }
                var t:TextField = txt(13, LABEL);
                t.text = String(r[0]);
                t.y = y + 4;
                t.width = BLOCK_ICONS_X;
                box.addChild(t);
                for (var i:int = 0; i < l.length; i++) {
                    var c:Sprite = chip(l[i], r[0] != "Next buy" || l.length > 1);
                    c.x = BLOCK_ICONS_X + (i % BLOCK_PER) * 26;
                    c.y = y + Math.floor(i / BLOCK_PER) * BLOCK_ROW;
                    box.addChild(c);
                }
                y += Math.ceil(l.length / BLOCK_PER) * BLOCK_ROW;
            }
            box.name = String(y + 4); // its height, with the gap to the vim box
            return box;
        }
        private static const CHIPS_FREE_Y:Number = 160, CHIPS_GAP:Number = 10;
        private var lastTip:String = "";

        private function chipRow(box:Sprite, label:String, l:Array, y:Number, small:Boolean = false):Number {
            if (l.length == 0) {
                return y;
            }
            var t:TextField = txt(13, LABEL);
            t.text = label;
            t.y = y;
            t.width = SIDE_W;
            box.addChild(t);
            y += 20;
            var x:Number = 0;
            for each (var k:String in l) {
                var c:Sprite = chip(k, small);
                if (x > 0 && x + c.width > SIDE_W) {
                    x = 0;
                    y += 29;
                }
                c.x = x;
                c.y = y;
                box.addChild(c);
                x += c.width + 4;
            }
            return y + 31;
        }

        private function chip(k:String, small:Boolean = false):Sprite {
            var s:Sprite = new MovieClip(); // dynamic: it carries mAssetId
            var ic:Sprite = icon(k, 19);
            ic.x = 2;
            ic.y = 3;
            s.addChild(ic);
            var w:Number = 22;
            if (!small) {
                var t:TextField = txt(12.5, WHITE);
                t.text = nameOf(k);
                t.x = 24;
                t.y = 3;
                t.width = t.textWidth + 8;
                s.addChild(t);
                w = 24 + t.textWidth + 10;
            }
            var g:Graphics = s.graphics;
            box(g, 0, 0, w + 1, 25, 0x403A30);
            box(g, 1, 1, w - 1, 23, 0x201C20);
            g.beginFill(TIER_RGB[items[k].t]);
            g.drawRect(2, 22, 19, 1);
            g.endFill();
            tagItem(s, k);
            button(s, function ():void { select(k, false); }, function ():void { select(k, true); });
            return s;
        }

        // the game's item tooltip: its size is that of its visible parts only (hidden backgrounds and old lines count in .height)
        private var tipSeen:String = "", tipStill:int = 0;

        // The game's info text stays at its own size and place (it lays the text out beside the 96 px icon; scaling
        // it put the name behind the icon). Builds from / into and the next buy go right under it: with names when
        // they fit above the vim box, icons only when not. Moved, never redrawn, and only when the text changes.
        private function fitTip():void {
            var tip:DisplayObject = shop.mcSelToolTip as DisplayObject;
            var ico:DisplayObject = shop.mcSelIcon as DisplayObject;
            barFollows();
            if (tip == null || !tip.visible || tip.x > 3000 || chipsBlock == null) { // (tick runs every 3rd frame)
                return; // (x past 3000: put away while another tab shows)
            }
            var b:Rectangle = shown(tip, tip);
            var stamp:String = [sel, b.x, b.y, b.width, b.height, tip.x, tip.y, tip.scaleY].join("/");
            if (stamp != lastTip) {
                lastTip = stamp;
                tipStill = 0;
                if (sel == "" || items[sel] == null) {
                    return;
                }
                chipsFull.visible = false;
                chipsBlock.visible = true;
                // the item's text must end above the block: if it doesn't, only its description (the lines under the
                // icon) gets a smaller letter size; the name and anything beside the icon keep theirs, and nothing is
                // scaled (scaling the tooltip put the name behind the icon)
                var limit:Number = chipsBlock.y - CHIPS_GAP;
                try {
                    shrinkText(tip, limit);
                } catch (err:Error) {
                    oops("shrink", err);
                }
                b = shown(tip, tip);
                lastTip = [sel, b.x, b.y, b.width, b.height, tip.x, tip.y, tip.scaleY].join("/");
            } else if (++tipStill == 10 && stamp != tipSeen) {
                tipSeen = stamp;
                logTip(tip, b);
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

        // one line per item, once its tooltip has held still for 10 frames: what the game made, for the fix-up thread
        private function logTip(tip:DisplayObject, b:Rectangle):void {
            var f:Function = function (n:Number):String { return String(Math.round(n * 10) / 10); };
            var rb:Function = function (r:Rectangle):String { return f(r.x) + "," + f(r.y) + "," + f(r.width) + "x" + f(r.height); };
            var l:String = "[dgshop] tip item=" + sel + " at=" + f(tip.x) + "," + f(tip.y) + " scale=" + f(tip.scaleX) + "/" +
                f(tip.scaleY) + " size=" + f(tip.width) + "x" + f(tip.height) + " shown=" + rb(b) +
                " all=" + rb(tip.getBounds(tip)) + " chips=" + (chipsBlock != null && chipsBlock.visible ? "block" : "free") + " parent=" + (tip.parent != null ? tip.parent.name : "");
            var ic:DisplayObject = shop.mcSelIcon as DisplayObject;
            if (ic != null) {
                l += " icon=" + f(ic.x) + "," + f(ic.y) + "," + f(ic.width) + "x" + f(ic.height) + (ic.visible ? "" : " hidden");
            }
            var box:DisplayObjectContainer = tip as DisplayObjectContainer;
            for (var i:int = 0; box != null && i < box.numChildren && i < 24; i++) {
                var c:DisplayObject = box.getChildAt(i);
                l += " | " + c.name + ":" + getQualifiedClassName(c).split("::").pop() + (c.visible ? "" : ":hidden") +
                    (c.alpha < 1 ? ":a" + f(c.alpha) : "") + ":" + rb(c.getBounds(tip)) +
                    (c is TextField ? ":\"" + TextField(c).text.substr(0, 24).split("\r").join(" ") + "\"" : "");
            }
            trace(l);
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
            releaseIcons();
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

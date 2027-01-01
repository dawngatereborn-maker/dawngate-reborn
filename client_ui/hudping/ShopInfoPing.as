// Dawngate Reborn — Item Shop Information Pings, Native In-Place Live Search,
// Default Show-All Item View, Filter Mouse-Wheel Scroll, and Lightning-Only Gating.
//
// Injected cleanly into UI/Scaleform/HUD/ItemShopUI.gfx (charID=2001, depth=2001, alongside OpenDawngateServer's
// ShopRefund at charID=2000).
//
// Features:
//   1. Alt/Ctrl + Left-Click info pings inside ItemShopUI (defers when HudInfoPing owns this stage).
//   2. Filter panel mouse-wheel scrolling anywhere over mcFilterMask (not just over the thin scrollbar).
//   3. Default shop view shows ALL Basic, Advanced, and Legendary items simultaneously with NO arrows/lines
//      until the player clicks an item (which opens that item's native upgrade tree & arrows).
//   4. Native In-Place Item Shop Search Bar (x=326..712, y=126, placeholder "Search items...", Ctrl+F shortcut):
//      - Filters Dawngate's own mcTier1List / mcTier2List / mcTier3List (on Items tab) or mcConsumablesList
//        (on Consumables tab) without switching tabs or showing a custom popup overlay.
//      - League-of-Legends-style filtering: item names, tiers, stats + aliases, passive/active names,
//        full descriptions, and multi-word AND queries, ranked by Relevance -> Price asc -> A-Z.
//      - Restores previous selection / show-all view cleanly when search text is deleted.
//   5. Lightning-only gating: shows Progress, Action, and Motivation in Lightning custom games (hiding them
//      otherwise), displays "Priceless" in exact native unaffordable red (#DD0000), font, and size for
//      Motivation (always last), blocks direct purchase until all 5 other Energy Legendaries + Energy are
//      owned, then auto-transforms Advanced_Energy -> Legendary_Motivation (0 Vim).
package {
    import flash.display.DisplayObject;
    import flash.display.DisplayObjectContainer;
    import flash.display.Graphics;
    import flash.display.MovieClip;
    import flash.display.Sprite;
    import flash.display.Stage;
    import flash.events.Event;
    import flash.events.FocusEvent;
    import flash.events.KeyboardEvent;
    import flash.events.MouseEvent;
    import flash.external.ExternalInterface;
    import flash.geom.Point;
    import flash.geom.Rectangle;
    import flash.text.TextField;
    import flash.text.TextFieldType;
    import flash.text.TextFormat;
    import flash.ui.Keyboard;
    import flash.utils.getDefinitionByName;
    import flash.utils.getTimer;

    public class ShopInfoPing extends MovieClip {
        private static const SPAM_WINDOW_MS:int = 5000;
        private static const SPAM_BURST:int = 6;
        private static const SPAM_LOCK_MS:int = 5000;

        private static const ASSET_MOTIVATION:String = "Legendary_Motivation.Item";
        private static const MOTIVATION_REQ_KEYS:Array = [
            "legendary_chaos", "legendary_potency", "legendary_resonance", "legendary_progress", "legendary_action"
        ];

        private static const PLACEHOLDER:String = "Search items...";
        private static const MOT_COST_LABEL:String = "Priceless";
        private static const MOT_COST_HTML:String = '<font color="#DD0000">Priceless</font>';
        private static const MOT_SELL_LABEL:String = "Cannot be sold";
        private static const MOT_SELL_HTML:String = '<font color="#DD0000">Cannot be sold</font>';
        private static const GLOW_AFFORDABLE:uint = 0xFFCC00;
        private static const GLOW_UNAFFORDABLE:uint = 0x880000;
        private static const LIST_Y0:Number = 26.0;
        private static const FILTER_WHEEL_STEP:Number = 30.0;

        // Complete 95-item LoL-style search catalog (name, tier, stats, aliases, passive names, full descriptions)
        private static const CATALOG:Array = [
            {a:"Consumable_Potion_HealingPotion.Item", n:"Vitality Potion", t:0, c:40, k:"vitality potion consumable consumables active use heal 150 health over 15 pot hp sustain", lx:0},
            {a:"Consumable_Flask_Vim.Item", n:"Flask of Moxie", t:0, c:325, k:"flask moxie consumable consumables active use increases maximum health 90 +15 level 120 addition regain 0 6% combat healing equal effect persists through death vim gold money economy", lx:0},
            {a:"Consumable_Flask_Vision.Item", n:"Flask of Foresight", t:0, c:150, k:"flask foresight consumable consumables active use allows sense presence nearby enemy shapers 240 eye will shift blue yellow red enemies draw closer effect persists through death ward stealth oracle sweep vision invisible reveal aura aoe", lx:0},
            {a:"Consumable_Flask_Power.Item", n:"Flask of Prowess", t:0, c:375, k:"flask prowess consumable consumables active use increases power 15 haste 25 120 effect persists through death elixir buff", lx:0},
            {a:"Basic_Will.Item", n:"Will", t:1, c:340, k:"will basic basics tier1 tier 1 t1 starter base component magic resist mr magical resistance defense defensive tank survive void stackable attempts reduce damage taken 10% amount reduced cannot exceed 10 stacked limit every beyond first 50% effective previous stack", lx:0},
            {a:"Basic_Life.Item", n:"Life", t:1, c:380, k:"life basic basics tier1 tier 1 t1 starter base component health hp max tank bruiser vitality regen hp5 regeneration sustain recovery defense defensive survive consume i stackable nearby enemy dies there 33% chance will healed 3 amount doubled melee shapers aura aoe", lx:0},
            {a:"Basic_Power.Item", n:"Power", t:1, c:380, k:"power basic basics tier1 tier 1 t1 starter base component ad ap attack damage ability dmg offense offensive carry mage assassin", lx:0},
            {a:"Basic_Resilience.Item", n:"Resilience", t:1, c:380, k:"resilience basic basics tier1 tier 1 t1 starter base component armor ar physical defense def tank defensive survive toughness i stackable reduces damage taken attacks 3 reduction doubled against shapers stacked every beyond first 50% effective previous stack", lx:0},
            {a:"Basic_Time.Item", n:"Time", t:1, c:420, k:"time basic basics tier1 tier 1 t1 starter base component haste attack speed cooldown reduction cdr ability ah lightning energy", lx:0},
            {a:"Basic_Hunger.Item", n:"Hunger", t:1, c:460, k:"hunger basic basics tier1 tier 1 t1 starter base component power ad ap attack damage ability dmg offense offensive carry mage assassin lifedrain defense defensive tank survive life leech stackable dealing causes restore 5 health amount healed doubled against shapers effect 0 cooldown", lx:0},
            {a:"Advanced_Clarity.Item", n:"Clarity", t:2, c:900, k:"clarity advanced tier2 tier 2 t2 epic mid component haste attack speed cooldown reduction cdr ability ah", lx:0},
            {a:"Advanced_Might.Item", n:"Might", t:2, c:900, k:"might advanced tier2 tier 2 t2 epic mid component health hp max life tank bruiser vitality power ad ap attack damage ability dmg offense offensive carry mage assassin soul collector unique killing minion creature worker permanently grants 4 bonus 0 5 bonuses stack 30 times", lx:0},
            {a:"Advanced_Motion.Item", n:"Motion", t:2, c:900, k:"motion advanced tier2 tier 2 t2 epic mid component haste attack speed cooldown reduction cdr ability ah movement move movespeed ms percent mobility boots", lx:0},
            {a:"Advanced_Vigor.Item", n:"Vigor", t:2, c:900, k:"vigor advanced tier2 tier 2 t2 epic mid component health hp max life tank bruiser vitality defense defensive survive consume ii stackable nearby enemy dies there 66% chance will healed 7 amount doubled melee shapers aura aoe", lx:0},
            {a:"Advanced_Conviction.Item", n:"Conviction", t:2, c:1000, k:"conviction advanced tier2 tier 2 t2 epic mid component health hp max life tank bruiser vitality magic resist mr magical resistance defense will defensive survive fervor stackable taking damage enemy shaper cause regenerate 40 over 10", lx:0},
            {a:"Advanced_Integrity.Item", n:"Integrity", t:2, c:1000, k:"integrity advanced tier2 tier 2 t2 epic mid component armor ar physical defense def tank defensive survive toughness ii unique reduces damage taken basic attacks 10%", lx:0},
            {a:"Advanced_Command.Item", n:"Command", t:2, c:1200, k:"command advanced tier2 tier 2 t2 epic mid component power ad ap attack damage ability dmg offense offensive carry mage assassin surge stackable using grants 10% increased 4 effect cooldown", lx:0},
            {a:"Advanced_Control.Item", n:"Control", t:2, c:1200, k:"control advanced tier2 tier 2 t2 epic mid component power ad ap attack damage ability dmg offense offensive carry mage assassin debuff debuffing utility frost i unique dealing will slow target 1 based on type used ranged basic attacks 15% melee 25% single abilities 20% aoe dot 10% cc", lx:0},
            {a:"Advanced_Desire.Item", n:"Desire", t:2, c:1200, k:"desire advanced tier2 tier 2 t2 epic mid component power ad ap attack damage ability dmg offense offensive carry mage assassin armor ar physical defense def tank lifedrain life drain lifesteal steal vamp omnivamp spellvamp heal healing sustain leech", lx:0},
            {a:"Advanced_Freedom.Item", n:"Freedom", t:2, c:1200, k:"freedom advanced tier2 tier 2 t2 epic mid component magic resist mr magical resistance defense will haste attack speed cooldown reduction cdr ability ah tenacity disable cc crowd control stun root slow stackable reduces duration all disabling effects except suppression 30% true damage mark", lx:0},
            {a:"Advanced_Inspiration.Item", n:"Inspiration", t:2, c:1200, k:"inspiration advanced tier2 tier 2 t2 epic mid component haste attack speed cooldown reduction cdr ability ah brilliance stackable spellbook spells 10%", lx:0},
            {a:"Advanced_Purity.Item", n:"Purity", t:2, c:1200, k:"purity advanced tier2 tier 2 t2 epic mid component health hp max life tank bruiser vitality defense defensive survive transfusion stackable transfuse allied shaper lowest percentage within 800 range healing 30 effect 15 cooldown", lx:0},
            {a:"Advanced_Force.Item", n:"Force", t:2, c:1300, k:"force advanced tier2 tier 2 t2 epic mid component power ad ap attack damage ability dmg offense offensive carry mage assassin mastery spell burst", lx:0},
            {a:"Advanced_Abolition.Item", n:"Abolition", t:2, c:1500, k:"abolition advanced tier2 tier 2 t2 epic mid component power ad ap attack damage ability dmg offense offensive carry mage assassin haste speed cooldown reduction cdr ah precision stackable basic attacks deal additional 20 bonus physical", lx:0},
            {a:"Advanced_Aggression.Item", n:"Aggression", t:2, c:1500, k:"aggression advanced tier2 tier 2 t2 epic mid component power ad ap attack damage ability dmg offense offensive carry mage assassin defense penetration def pen armor magic lethality shred", lx:0},
            {a:"Advanced_Balance.Item", n:"Balance", t:2, c:1500, k:"balance advanced tier2 tier 2 t2 epic mid component magic resist mr magical resistance defense will power ad ap attack damage ability dmg offense offensive carry mage assassin debuff debuffing utility thief stackable dealing causes steal target's reducing 3 increasing yours same amount 4 effect stacks 5 times", lx:0},
            {a:"Advanced_Consumption.Item", n:"Consumption", t:2, c:1500, k:"consumption advanced tier2 tier 2 t2 epic mid component power ad ap attack damage ability dmg offense offensive carry mage assassin lifedrain life drain lifesteal steal vamp omnivamp spellvamp heal healing sustain leech", lx:0},
            {a:"Advanced_Discipline.Item", n:"Discipline", t:2, c:1500, k:"discipline advanced tier2 tier 2 t2 epic mid component armor ar physical defense def tank haste attack speed cooldown reduction cdr ability ah debuff debuffing utility inner peace stackable dealing damage calms target reducing power 10 3", lx:0},
            {a:"Advanced_Energy.Item", n:"Energy", t:2, c:1500, k:"energy advanced tier2 tier 2 t2 epic mid component haste attack speed cooldown reduction cdr ability ah mastery spell burst offense offensive damage shock stackable whenever deal enemy zap additional 20 +50% magical effect 10 lightning", lx:0},
            {a:"Advanced_Form.Item", n:"Form", t:2, c:1500, k:"form advanced tier2 tier 2 t2 epic mid component armor ar physical defense def tank power ad ap attack damage ability dmg offense offensive carry mage assassin vanguard stackable abilities will deal additional equal 10%", lx:0},
            {a:"Advanced_Growth.Item", n:"Growth", t:2, c:1500, k:"growth advanced tier2 tier 2 t2 epic mid component health hp max life tank bruiser vitality regen hp5 regeneration sustain recovery haste attack speed cooldown reduction cdr ability ah", lx:0},
            {a:"Advanced_Pride.Item", n:"Pride", t:2, c:1500, k:"pride advanced tier2 tier 2 t2 epic mid component health hp max life tank bruiser vitality armor ar physical defense def offense offensive damage blaze stackable basic attacks set target ablaze causing take 30 magical over 3 stacking times", lx:0},
            {a:"Advanced_Resolve.Item", n:"Resolve", t:2, c:1500, k:"resolve advanced tier2 tier 2 t2 epic mid component armor ar physical defense def tank magic resist mr magical resistance will defensive survive shield wall stackable drop below 50% health gain 35 4 effect 30 cooldown barrier", lx:0},
            {a:"Legendary_Fluidity.Item", n:"Fluidity", t:3, c:2100, k:"fluidity legendary legendaries tier3 tier 3 t3 mythic final finished completed haste attack speed cooldown reduction cdr ability ah power ad ap damage dmg offense offensive carry mage assassin movement move movespeed ms percent mobility boots spirit walk unique through units without colliding", lx:0},
            {a:"Legendary_Impulse.Item", n:"Impulse", t:3, c:2100, k:"impulse legendary legendaries tier3 tier 3 t3 mythic final finished completed haste attack speed cooldown reduction cdr ability ah power ad ap damage dmg offense offensive carry mage assassin movement move movespeed ms percent mobility boots zealous charge unique melee shapers issuing command outside basic range will cause dash target enemy shaper ranged inside disengage dashing away effect 20", lx:0},
            {a:"Legendary_Order.Item", n:"Order", t:3, c:2100, k:"order legendary legendaries tier3 tier 3 t3 mythic final finished completed armor ar physical defense def tank defensive survive toughness iii unique reduces damage taken basic attacks 20%", lx:0},
            {a:"Legendary_Creation.Item", n:"Creation", t:3, c:2400, k:"creation legendary legendaries tier3 tier 3 t3 mythic final finished completed health hp max life tank bruiser vitality regen hp5 regeneration sustain recovery haste attack speed cooldown reduction cdr ability ah defense defensive survive vital blessing unique increases effectiveness lifedrain healing shielding effects on 30% shield barrier", lx:0},
            {a:"Legendary_Devotion.Item", n:"Devotion", t:3, c:2400, k:"devotion legendary legendaries tier3 tier 3 t3 mythic final finished completed health hp max life tank bruiser vitality armor ar physical defense def physicaldamagereduction magicaldamagereduction aura nearby ally team defensive survive unique allied shapers gain 15 magic resistance additionally will heal shaper lowest percentage within 45 +20% healing effect cooldown aoe", lx:0},
            {a:"Legendary_Grace.Item", n:"Grace", t:3, c:2400, k:"grace legendary legendaries tier3 tier 3 t3 mythic final finished completed health hp max life tank bruiser vitality haste attack speed cooldown reduction cdr ability ah offense offensive damage aura nearby ally team zephyr unique allied shapers gain which grants 40% increased movement upon scoring kill assist on enemy shaper brilliance stackable spellbook spells 10% aoe", lx:0},
            {a:"Legendary_Influence.Item", n:"Influence", t:3, c:2400, k:"influence legendary legendaries tier3 tier 3 t3 mythic final finished completed health hp max life tank bruiser vitality haste attack speed cooldown reduction cdr ability ah movement move movespeed ms percent mobility boots defense defensive survive commanding presence unique allied shapers within 1200 range 15% faster moving towards unstoppable effects slows reduced 35% slow cc ward stealth oracle sweep vision invisible reveal", lx:0},
            {a:"Legendary_Rage.Item", n:"Rage", t:3, c:2400, k:"rage legendary legendaries tier3 tier 3 t3 mythic final finished completed power ad ap attack damage ability dmg offense offensive carry mage assassin defensepenetration furious assault unique basic attacks abilities passively penetrate 50% target's bonus defenses", lx:0},
            {a:"Legendary_Rampancy.Item", n:"Rampancy", t:3, c:2400, k:"rampancy legendary legendaries tier3 tier 3 t3 mythic final finished completed health hp max life tank bruiser vitality offense offensive damage consume iii stackable nearby enemy dies there 100% chance will healed 12 amount doubled melee shapers juggernaut unique gain bonus power equal 1 5% maximum aura aoe", lx:0},
            {a:"Legendary_Retribution.Item", n:"Retribution", t:3, c:2400, k:"retribution legendary legendaries tier3 tier 3 t3 mythic final finished completed health hp max life tank bruiser vitality magic resist mr magical resistance defense will power ad ap attack damage ability dmg offense offensive carry mage assassin defensive survive fervor stackable taking enemy shaper cause regenerate 40 over 10 slayer unique 10% raw would dealt stored instead released bonus on next basic", lx:0},
            {a:"Legendary_Stability.Item", n:"Stability", t:3, c:2400, k:"stability legendary legendaries tier3 tier 3 t3 mythic final finished completed health hp max life tank bruiser vitality magic resist mr magical resistance defense will haste attack speed cooldown reduction cdr ability ah movementspeedpercentincrease defensive survive tenacity disable cc crowd control stun root slow swift recovery unique gain 40% bonus movement 1 whenever disabling effect slows expires stackable reduces duration all effects except suppression 30% true damage mark", lx:0},
            {a:"Legendary_Strife.Item", n:"Strife", t:3, c:2400, k:"strife legendary legendaries tier3 tier 3 t3 mythic final finished completed health hp max life tank bruiser vitality power ad ap attack damage ability dmg offense offensive carry mage assassin soul master unique whenever kill minion creature worker gain permanent bonus bonuses start 0 25 stack decreases 5% additional previous collector passive might carried forward included ward stealth oracle sweep vision invisible reveal", lx:0},
            {a:"Legendary_Zeal.Item", n:"Zeal", t:3, c:2400, k:"zeal legendary legendaries tier3 tier 3 t3 mythic final finished completed health hp max life tank bruiser vitality haste attack speed cooldown reduction cdr ability ah fast forward unique dealing damage basic attacks reduces all abilities 0 5 half effective against non-shaper ward stealth oracle sweep vision invisible reveal", lx:0},
            {a:"Legendary_Defiance.Item", n:"Defiance", t:3, c:2500, k:"defiance legendary legendaries tier3 tier 3 t3 mythic final finished completed health hp max life tank bruiser vitality defense defensive survive consume iii stackable nearby enemy dies there 100% chance will healed 12 amount doubled melee shapers cornered beast unique drop below 25% all non-ultimate abilities cooldowns reset long remain gain 50% cooldown reduction aura aoe", lx:0},
            {a:"Legendary_Judgement.Item", n:"Judgement", t:3, c:2500, k:"judgement legendary legendaries tier3 tier 3 t3 mythic final finished completed health hp max life tank bruiser vitality power ad ap attack damage ability dmg offense offensive carry mage assassin defense penetration def pen armor magic lethality shred debuff debuffing utility sundering strikes unique dealing reduces target's resist 5% 4 depending on if dealt was physical magical effect stacks times maximum reduction 20%", lx:0},
            {a:"Legendary_Inevitability.Item", n:"Inevitability", t:3, c:2600, k:"inevitability legendary legendaries tier3 tier 3 t3 mythic final finished completed health hp max life tank bruiser vitality power ad ap attack damage ability dmg offense offensive carry mage assassin debuff debuffing utility frost ii unique dealing will slow target 1 based on type used ranged basic attacks 25% melee 45% single abilities 35% aoe dot 15% cc", lx:0},
            {a:"Legendary_Assimilation.Item", n:"Assimilation", t:3, c:2700, k:"assimilation legendary legendaries tier3 tier 3 t3 mythic final finished completed power ad ap attack damage ability dmg offense offensive carry mage assassin defense penetration def pen armor magic lethality shred lifedrain life drain lifesteal steal vamp omnivamp spellvamp heal healing sustain leech defensive tank survive undying storm unique whenever score kill assist on enemy shaper instantly healed 100 +100%", lx:0},
            {a:"Legendary_Chaos.Item", n:"Chaos", t:3, c:2700, k:"chaos legendary legendaries tier3 tier 3 t3 mythic final finished completed haste attack speed cooldown reduction cdr ability ah mastery spell burst offense offensive damage debuff debuffing utility chain lightning unique dealing causes 75 +10% dealt magical 4 nearby enemies take 10% increased effect 6 aura aoe energy", lx:0},
            {a:"Legendary_Conquest.Item", n:"Conquest", t:3, c:2700, k:"conquest legendary legendaries tier3 tier 3 t3 mythic final finished completed power ad ap attack damage ability dmg offense offensive carry mage assassin haste speed cooldown reduction cdr ah movement move movespeed ms percent mobility boots aftermath unique using next basic within 6 will deal 70 +120% additional physical effect precision stackable attacks 20 bonus", lx:0},
            {a:"Legendary_Corruption.Item", n:"Corruption", t:3, c:2700, k:"corruption legendary legendaries tier3 tier 3 t3 mythic final finished completed haste attack speed cooldown reduction cdr ability ah power ad ap damage dmg offense offensive carry mage assassin debuff debuffing utility mortal strike unique dealing enemy will reducing effect heals shields regen lifedrain 50% brilliance stackable spellbook spells 10% antiheal anti-heal grievous wounds heal executioner morello shield barrier", lx:0},
            {a:"Legendary_Decay.Item", n:"Decay", t:3, c:2700, k:"decay legendary legendaries tier3 tier 3 t3 mythic final finished completed health hp max life tank bruiser vitality power ad ap attack damage ability dmg offense offensive carry mage assassin defense penetration def pen armor magic lethality shred spirit burn unique dealing abilities will deal 6% targets maximum over magical against non-shapers cannot exceed 320 total soul collector killing minion creature worker permanently grants 4 bonus 0 5 bonuses stack 30 times", lx:0},
            {a:"Legendary_Duress.Item", n:"Duress", t:3, c:2700, k:"duress legendary legendaries tier3 tier 3 t3 mythic final finished completed power ad ap attack damage ability dmg offense offensive carry mage assassin haste speed cooldown reduction cdr ah debuff debuffing utility netherbind unique applying disabling effect slows enemy shaper leaves netherbound 4 next time allied deals target mark consumed deal bonus true equal 4% target's maximum health 12 brilliance stackable spellbook spells 10% cc crowd control root stun slow", lx:0},
            {a:"Legendary_Faith.Item", n:"Faith", t:3, c:2700, k:"faith legendary legendaries tier3 tier 3 t3 mythic final finished completed health hp max life tank bruiser vitality magic resist mr magical resistance defense will defensive survive fervor stackable taking damage enemy shaper cause regenerate 40 over 10 arcane aegis unique every gain shield absorbs 25 effect continue stack until reaches value 375 barrier", lx:0},
            {a:"Legendary_Furor.Item", n:"Furor", t:3, c:2700, k:"furor legendary legendaries tier3 tier 3 t3 mythic final finished completed health hp max life tank bruiser vitality haste attack speed cooldown reduction cdr ability ah offense offensive damage aura nearby ally team windstrike unique all allied shapers 25% chance attacking triggering additional basic deals 50% brilliance stackable spellbook spells 10% aoe", lx:0},
            {a:"Legendary_Glory.Item", n:"Glory", t:3, c:2700, k:"glory legendary legendaries tier3 tier 3 t3 mythic final finished completed health hp max life tank bruiser vitality armor ar physical defense def aura nearby ally team offense offensive damage blazing unique wreathed flame dealing 20 +1 5% maximum magical enemies additional bonus equal 1 aoe", lx:0},
            {a:"Legendary_Harmony.Item", n:"Harmony", t:3, c:2700, k:"harmony legendary legendaries tier3 tier 3 t3 mythic final finished completed health hp max life tank bruiser vitality haste attack speed cooldown reduction cdr ability ah offense offensive damage defense defensive survive aura nearby ally team symbiosis unique allied shapers gain 10 regen allies under influence deal cooldowns reduced 0 25 whenever 20 power 2 effect triggered once every 5 aoe", lx:0},
            {a:"Legendary_Momentum.Item", n:"Momentum", t:3, c:2700, k:"momentum legendary legendaries tier3 tier 3 t3 mythic final finished completed magic resist mr magical resistance defense will power ad ap attack damage ability dmg offense offensive carry mage assassin haste speed cooldown reduction cdr ah defensive tank survive tenacity disable cc crowd control stun root slow unshakable unique every 30 gain shield prevent first disabling effect used against stackable reduces duration all effects except suppression 30% true mark barrier", lx:0},
            {a:"Legendary_Oppression.Item", n:"Oppression", t:3, c:2700, k:"oppression legendary legendaries tier3 tier 3 t3 mythic final finished completed health hp max life tank bruiser vitality magic resist mr magical resistance defense will power ad ap attack damage ability dmg offense offensive carry mage assassin aura nearby ally team debuff debuffing utility despair unique enemies reduced 15 thief stackable dealing causes steal target's reducing increasing yours same amount 4 effect stacks 5 times aoe", lx:0},
            {a:"Legendary_Passion.Item", n:"Passion", t:3, c:2700, k:"passion legendary legendaries tier3 tier 3 t3 mythic final finished completed armor ar physical defense def tank power ad ap attack damage ability dmg offense offensive carry mage assassin lifedrain life drain lifesteal steal vamp omnivamp spellvamp heal healing sustain leech blood fever unique abilities additional 15%", lx:0},
            {a:"Legendary_Preservation.Item", n:"Preservation", t:3, c:2700, k:"preservation legendary legendaries tier3 tier 3 t3 mythic final finished completed armor ar physical defense def tank power ad ap attack damage ability dmg offense offensive carry mage assassin defensive survive ablative unique gain five stacks ablation increasing 5 stack total 25 bonus enemy shaper basic attacks remove one but reduced 15% process refreshed upon exiting combat vanguard stackable abilities will deal additional equal 10%", lx:0},
            {a:"Legendary_Progress.Item", n:"Progress", t:3, c:2700, k:"progress legendary legendaries tier3 tier 3 t3 mythic final finished completed haste attack speed cooldown reduction cdr ability ah magic resist mr magical resistance defense will mastery spell burst static buildup attacks raw damage taken grant charge discharge lightning target nearby enemies iron stacking energy shock shield barrier aura aoe", lx:1},
            {a:"Legendary_Pursuit.Item", n:"Pursuit", t:3, c:2700, k:"pursuit legendary legendaries tier3 tier 3 t3 mythic final finished completed power ad ap attack damage ability dmg offense offensive carry mage assassin haste speed cooldown reduction cdr ah movementspeedpercentincrease debuff debuffing utility relentless unique dealing enemy will reduce movement 50 increase 2", lx:0},
            {a:"Legendary_Supremacy.Item", n:"Supremacy", t:3, c:2700, k:"supremacy legendary legendaries tier3 tier 3 t3 mythic final finished completed power ad ap attack damage ability dmg offense offensive carry mage assassin", lx:0},
            {a:"Legendary_Valor.Item", n:"Valor", t:3, c:2700, k:"valor legendary legendaries tier3 tier 3 t3 mythic final finished completed magic resist mr magical resistance defense will power ad ap attack damage ability dmg offense offensive carry mage assassin defensive tank survive debuff debuffing utility last stand unique grants 40 bonus based on missing health additionally would drop below 30% first gain shield absorbs 350 5 effect 60 cooldown thief stackable dealing causes steal target's reducing increasing yours same amount 4 stacks times barrier", lx:0},
            {a:"Legendary_Vibrance.Item", n:"Vibrance", t:3, c:2700, k:"vibrance legendary legendaries tier3 tier 3 t3 mythic final finished completed health hp max life tank bruiser vitality regen hp5 regeneration sustain recovery haste attack speed cooldown reduction cdr ability ah defense defensive survive wellspring unique every 1% missing increased", lx:0},
            {a:"Legendary_Pain.Item", n:"Pain", t:3, c:2800, k:"pain legendary legendaries tier3 tier 3 t3 mythic final finished completed power ad ap attack damage ability dmg offense offensive carry mage assassin mastery spell burst debuff debuffing utility mortal strike unique dealing enemy will reducing effect heals shields regen lifedrain 50% antiheal anti-heal grievous wounds heal reduction executioner morello shield barrier", lx:0},
            {a:"Legendary_Action.Item", n:"Action", t:3, c:3000, k:"action legendary legendaries tier3 tier 3 t3 mythic final finished completed health hp max life tank bruiser vitality haste attack speed cooldown reduction cdr ability ah lifedrain drain lifesteal steal vamp omnivamp spellvamp heal healing sustain leech mastery spell burst energy transfer basic enemy shaper magical damage heals lightning", lx:1},
            {a:"Legendary_Adamance.Item", n:"Adamance", t:3, c:3000, k:"adamance legendary legendaries tier3 tier 3 t3 mythic final finished completed armor ar physical defense def tank power ad ap attack damage ability dmg offense offensive carry mage assassin debuff debuffing utility lockdown unique taking enemy shapers builds stack 4 5 stacks will activate reducing nearby enemies' movespeed 30% speed 40% vanguard stackable abilities deal additional equal 10% aura aoe", lx:0},
            {a:"Legendary_Ambition.Item", n:"Ambition", t:3, c:3000, k:"ambition legendary legendaries tier3 tier 3 t3 mythic final finished completed power ad ap attack damage ability dmg offense offensive carry mage assassin haste speed cooldown reduction cdr ah armor ar physical defense def tank lifedrain life drain lifesteal steal vamp omnivamp spellvamp heal healing sustain leech desperate thirst unique grants bonus based on missing health maximum 30 10%", lx:0},
            {a:"Legendary_Destruction.Item", n:"Destruction", t:3, c:3000, k:"destruction legendary legendaries tier3 tier 3 t3 mythic final finished completed power ad ap attack damage ability dmg offense offensive carry mage assassin defensepenetration guard break unique increases defense penetration 30", lx:0},
            {a:"Legendary_Divinity.Item", n:"Divinity", t:3, c:3000, k:"divinity legendary legendaries tier3 tier 3 t3 mythic final finished completed power ad ap attack damage ability dmg offense offensive carry mage assassin mastery spell burst prodigy unique abilities will overload additional 7 5%", lx:0},
            {a:"Legendary_Empathy.Item", n:"Empathy", t:3, c:3000, k:"empathy legendary legendaries tier3 tier 3 t3 mythic final finished completed armor ar physical defense def tank magic resist mr magical resistance will aura nearby ally team defensive survive life link unique redirects 10% raw damage allied shapers would take instead effect deactivates below 25% health aoe", lx:0},
            {a:"Legendary_Equilibrium.Item", n:"Equilibrium", t:3, c:3000, k:"equilibrium legendary legendaries tier3 tier 3 t3 mythic final finished completed armor ar physical defense def tank haste attack speed cooldown reduction cdr ability ah debuff debuffing utility subdue unique dealing damage will reduce target's power 10 30%", lx:0},
            {a:"Legendary_Fate.Item", n:"Fate", t:3, c:3000, k:"fate legendary legendaries tier3 tier 3 t3 mythic final finished completed health hp max life tank bruiser vitality haste attack speed cooldown reduction cdr ability ah offense offensive damage collateral unique dealing basic attacks fires shrapnel enemies near target 40% initial dealt primary applies on-hit item effects but will propagate apply", lx:0},
            {a:"Legendary_Finesse.Item", n:"Finesse", t:3, c:3000, k:"finesse legendary legendaries tier3 tier 3 t3 mythic final finished completed power ad ap attack damage ability dmg offense offensive carry mage assassin haste speed cooldown reduction cdr ah debuff debuffing utility exploit weakness unique basic attacks deal additional 20 bonus physical causes all target increased 5% amplification applies stacks 5 times total 25%", lx:0},
            {a:"Legendary_Hope.Item", n:"Hope", t:3, c:3000, k:"hope legendary legendaries tier3 tier 3 t3 mythic final finished completed armor ar physical defense def tank magic resist mr magical resistance will defensive survive avatar unique drop below 50% health gain bonus equal well 10% damage reduction damaging enemy extends effect 1 maximum 6 30 cooldown", lx:0},
            {a:"Legendary_Hostility.Item", n:"Hostility", t:3, c:3000, k:"hostility legendary legendaries tier3 tier 3 t3 mythic final finished completed health hp max life tank bruiser vitality power ad ap attack damage ability dmg offense offensive carry mage assassin mastery spell burst aura nearby ally team violence unique allied shapers granted 15 10 aoe", lx:0},
            {a:"Legendary_Insight.Item", n:"Insight", t:3, c:3000, k:"insight legendary legendaries tier3 tier 3 t3 mythic final finished completed haste attack speed cooldown reduction cdr ability ah offense offensive damage eagle eye unique increases basic range 20% puncture attacks will deal additional 10% bonus true equal", lx:0},
            {a:"Legendary_Pestilence.Item", n:"Pestilence", t:3, c:3000, k:"pestilence legendary legendaries tier3 tier 3 t3 mythic final finished completed health hp max life tank bruiser vitality power ad ap attack damage ability dmg offense offensive carry mage assassin aura nearby ally team debuff debuffing utility plague host unique closest allied shaper within 800 units gains 10 regen becomes carrier infecting enemies whenever deal infection reduces victim's movement speed 20% deals 75 +40% magical over 2 apply same target once every 4 aoe", lx:0},
            {a:"Legendary_Potency.Item", n:"Potency", t:3, c:3000, k:"potency legendary legendaries tier3 tier 3 t3 mythic final finished completed haste attack speed cooldown reduction cdr ability ah mastery spell burst power ad ap damage dmg offense offensive carry mage assassin stormcall unique whenever enemy single-target struck lightning deals magical equal 20 +50% plus 5% target's maximum health effect 6 energy", lx:0},
            {a:"Legendary_Resonance.Item", n:"Resonance", t:3, c:3000, k:"resonance legendary legendaries tier3 tier 3 t3 mythic final finished completed haste attack speed cooldown reduction cdr ability ah mastery spell burst offense offensive damage static discharge unique basic attacks become charged dealing 15 +10% bonus magical before arcing random enemy within 450 range primary target equal 50% dealt lightning energy", lx:0},
            {a:"Legendary_Ruin.Item", n:"Ruin", t:3, c:3000, k:"ruin legendary legendaries tier3 tier 3 t3 mythic final finished completed haste attack speed cooldown reduction cdr ability ah power ad ap damage dmg offense offensive carry mage assassin giant killer unique basic attacks deal additional 20 +2% target's maximum health +8% bonus physical against non-shapers cannot exceed 225 hit", lx:0},
            {a:"Legendary_Subjugation.Item", n:"Subjugation", t:3, c:3000, k:"subjugation legendary legendaries tier3 tier 3 t3 mythic final finished completed armor ar physical defense def tank magic resist mr magical resistance will haste attack speed cooldown reduction cdr ability ah debuff debuffing utility power lock unique dealing damage reduces target's 10 all deal 10%", lx:0},
            {a:"Legendary_Vengeance.Item", n:"Vengeance", t:3, c:3000, k:"vengeance legendary legendaries tier3 tier 3 t3 mythic final finished completed health hp max life tank bruiser vitality armor ar physical defense def power ad ap attack damage ability dmg offense offensive carry mage assassin hellfire unique basic attacks ignite target dealing 30 magical over stacking times every third against affected will cause erupt flame 75 +30% enemy within 500 units", lx:0},
            {a:"Legendary_Voracity.Item", n:"Voracity", t:3, c:3000, k:"voracity legendary legendaries tier3 tier 3 t3 mythic final finished completed power ad ap attack damage ability dmg offense offensive carry mage assassin lifedrain life drain lifesteal steal vamp omnivamp spellvamp heal healing sustain leech rising hunger unique dealing basic attacks grants 7 1% 4 effect stacks 5 times maximum bonus 35 4%", lx:0},
            {a:"Legendary_Wisdom.Item", n:"Wisdom", t:3, c:3000, k:"wisdom legendary legendaries tier3 tier 3 t3 mythic final finished completed power ad ap attack damage ability dmg offense offensive carry mage assassin enlightenment unique gain 16 7% bonus equal 20% total", lx:0},
            {a:"Legendary_Betrayal.Item", n:"Betrayal", t:3, c:3300, k:"betrayal legendary legendaries tier3 tier 3 t3 mythic final finished completed magic resist mr magical resistance defense will power ad ap attack damage ability dmg offense offensive carry mage assassin haste speed cooldown reduction cdr ah debuff debuffing utility contempt unique basic attacks deal additional 40 bonus thief stackable dealing causes steal target's reducing increasing yours same amount 4 effect stacks 5 times", lx:0},
            {a:"Legendary_Dominance.Item", n:"Dominance", t:3, c:3300, k:"dominance legendary legendaries tier3 tier 3 t3 mythic final finished completed power ad ap attack damage ability dmg offense offensive carry mage assassin mastery spell burst obliterate unique critical strike increased 50% crit", lx:0},
            {a:"Legendary_Justice.Item", n:"Justice", t:3, c:3300, k:"justice legendary legendaries tier3 tier 3 t3 mythic final finished completed health hp max life tank bruiser vitality power ad ap attack damage ability dmg offense offensive carry mage assassin haste speed cooldown reduction cdr ah mastery spell burst overwhelming unique using grants 10% increased movespeed 20% effect 2 5", lx:0},
            {a:"Legendary_Prosperity.Item", n:"Prosperity", t:3, c:3300, k:"prosperity legendary legendaries tier3 tier 3 t3 mythic final finished completed health hp max life tank bruiser vitality armor ar physical defense def magic resist mr magical resistance will defensive survive consume iii stackable nearby enemy dies there 100% chance healed 12 amount doubled melee shapers endless bounty unique every 60 gain 25 2 these bonuses stack 10 times aura aoe", lx:0},
            {a:"Legendary_Rebirth.Item", n:"Rebirth", t:3, c:3300, k:"rebirth legendary legendaries tier3 tier 3 t3 mythic final finished completed health hp max life tank bruiser vitality regen hp5 regeneration sustain recovery haste attack speed cooldown reduction cdr ability ah defense defensive survive ashborn unique drop below 30% surge lifeforce recovering maximum over 5 effect 120 revive guardian angel ga resurrect death", lx:0},
            {a:"Legendary_Motivation.Item", n:"Motivation", t:3, c:1500, k:"motivation legendary legendaries tier3 tier 3 t3 mythic final finished completed health hp max life tank bruiser vitality power ad ap attack damage ability dmg offense offensive carry mage assassin haste speed cooldown reduction cdr ah lifedrain drain lifesteal steal vamp omnivamp spellvamp heal healing sustain leech mastery spell burst hammer transforms energy all owned chaos potency resonance progress action lower cooldowns potential shock damaging enemy zap magical triggers lightning thor priceless no price", lx:1}
        ];

        private var hooked:Boolean = false;
        private var frames:int = 0;
        private var shop:DisplayObjectContainer = null;
        private var stageRef:Stage = null;
        private var suppressUntil:int = 0;
        private var pingTimes:Array = [];
        private var spamLockUntil:int = 0;
        private var itemNameCache:Object = {};
        private var tickCount:int = 0;
        private var lastMotTransformAt:int = 0;
        private var lastMotClickAt:int = 0;
        private var wasShopVisible:Boolean = false;
        private var shopQueryCount:int = 0;
        private var lastShopQueryAt:int = 0;

        // One-time live C++ cItem* catalog cache (all 6 Basic + 23 Adv + 62 Leg + 4 Cons)
        private var harvestDone:Boolean = false;
        private var preloadedOnce:Boolean = false;
        private var liveByAsset:Object = {};
        private var liveByName:Object = {};
        private var parentsByAsset:Object = {};
        private var catalogByAsset:Object = null;

        // Native in-place search & default show-all state
        private var searchRoot:Sprite = null;
        private var searchBg:Sprite = null;
        private var searchBoxW:Number = 386;
        private var searchBoxH:Number = 28;
        private var searchTf:TextField = null;
        private var clearBtn:Sprite = null;
        private var motNoticeBox:Sprite = null;
        private var motLeftNote:TextField = null;
        private var motRightNote:TextField = null;
        private var sbHooked:Boolean = false;

        private var searchFocused:Boolean = false;
        private var searchActive:Boolean = false;
        private var browseAllActive:Boolean = false;
        private var browseAllLightning:Boolean = false;
        private var wasBrowseAllBeforeSearch:Boolean = false;
        private var currentQuery:String = "";
        private var savedTab:int = 1;
        private var userClickedResult:Boolean = false;
        private var clickedResultId:uint = 0;
        private var searchPathDrawnForId:uint = 0;
        private var pendingSearchClick:Boolean = false;
        private var lastEnterId:uint = 0;
        private var lastEnterAt:int = 0;

        // Fast double-click carry-through when transitioning out of browse-all on Click 1
        private var lastBrowseClickId:uint = 0;
        private var lastBrowseClickAt:int = 0;
        private var lastBrowseClickX:Number = 0;
        private var lastBrowseClickY:Number = 0;

        private var searchBasicDP:* = null;
        private var searchAdvDP:* = null;
        private var searchLegDP:* = null;
        private var searchConsDP:* = null;
        private var lastMatchList:Array = [];

        // Native Tier 3 (Legendary) Lightning-exclusive filter (keeps C++ TierLegendData/Path intact)
        private var legHooksInstalled:Boolean = false;
        private var isHarvesting:Boolean = false;
        private var nativeLegFilteredDP:* = null;
        private var nativeLegFilteredActive:Boolean = false;
        private var lastNativeLegSig:String = "";
        private var lastNativeLegLightning:Boolean = false;
        private var lastLegOldToNew:Object = null;
        private var savedRawBasicPath:Array = null;
        private var savedRawAdvPath:Array = null;
        private var savedRawLegPath:Array = null;
        private var inPathSync:Boolean = false;

        public function ShopInfoPing() {
            super();
            mouseEnabled = false;
            mouseChildren = true;
            addEventListener(Event.ENTER_FRAME, onFrame, false, 0, false);
        }

        private function onFrame(e:Event):void {
            try {
                frames++;
                if (frames < 10) return;
                if (!hooked) {
                    shop = root as DisplayObjectContainer;
                    stageRef = stage;
                    if (shop == null || stageRef == null) return;
                    hooked = true;
                    stageRef.addEventListener(MouseEvent.MOUSE_DOWN, onMouseDown, true, 999990, false);
                    stageRef.addEventListener(MouseEvent.MOUSE_UP, onMouseSuppress, true, 999990, false);
                    stageRef.addEventListener(MouseEvent.CLICK, onMouseSuppress, true, 999990, false);
                    stageRef.addEventListener(MouseEvent.MOUSE_WHEEL, onStageMouseWheel, true, 999990, false);
                    stageRef.addEventListener(KeyboardEvent.KEY_DOWN, onStageKeyDown, true, 999990, false);
                    buildSearchUI();
                    hookScrollbars();
                    installLegendHooks();
                    return;
                }

                var vis:Boolean = (shop != null && shop.visible);
                if (!vis && !wasShopVisible && !preloadedOnce && frames >= 12) {
                    // Pre-harvest all 95 items & populate full data providers while the shop is still closed
                    // so ShopBrowse and ShopGuides have every row, icon, and Recommended build ready before first open.
                    hideDeadSearchBtn();
                    if (!harvestDone) {
                        harvestAllItemsOnce();
                    }
                    if (harvestDone) {
                        if (!browseAllActive && isNativeUnselected()) {
                            enterBrowseAll();
                        }
                        preloadedOnce = true;
                    }
                }
                if (wasShopVisible && !vis) {
                    restoreSavedPaths();
                    inPathSync = false;
                    pendingSearchClick = false;
                    searchPathDrawnForId = 0;
                    if (searchActive || currentQuery != "") {
                        clearSearch(true, true);
                    }
                    if (browseAllActive) {
                        exitBrowseAll(false);
                    }
                    if (motNoticeBox != null) motNoticeBox.visible = false;
                }
                wasShopVisible = vis;

                if (vis) {
                    if (searchRoot == null) {
                        buildSearchUI();
                    } else if (searchRoot.parent == shop && shop.getChildIndex(searchRoot) != shop.numChildren - 1) {
                        shop.setChildIndex(searchRoot, shop.numChildren - 1);
                    }
                    if (!sbHooked) hookScrollbars();
                    if (!legHooksInstalled) installLegendHooks();
                    hideDeadSearchBtn();
                    if (!harvestDone && frames >= 12) {
                        harvestAllItemsOnce();
                    }
                    tickCount++;

                    if (searchActive) {
                        pinFilteredLayout();
                        if (!pendingSearchClick && clickedResultId != 0 && searchPathDrawnForId != clickedResultId && getCurrentTab() != 2) {
                            tryRedrawSearchPath();
                        }
                        if ((tickCount % 15) == 0) {
                            refreshActiveDPPrices();
                        }
                    } else if (harvestDone) {
                        if (browseAllActive) {
                            // If user clicked an item or a left-side filter, C++ populated native lists -> exit browse-all immediately!
                            if (!isNativeUnselected()) {
                                exitBrowseAll(true);
                            } else if (isLightningMode() != browseAllLightning) {
                                // Lightning flag just arrived -> rebuild browse-all to include Progress/Action/Motivation immediately
                                enterBrowseAll();
                            } else {
                                pinFilteredLayout();
                                if ((tickCount % 15) == 0) {
                                    refreshActiveDPPrices();
                                }
                            }
                        } else {
                            // Default unselected state (shop just opened or all filters unchecked) -> show ALL items with no arrows
                            if (isNativeUnselected()) {
                                enterBrowseAll();
                            }
                        }
                    }

                    // Run Lightning gating + Motivation "Priceless" every frame while shop is open (zero flicker)
                    enforceLightningShop();
                }
            } catch (err:Error) {
            }
        }

        private function hideDeadSearchBtn():void {
            var oldBtn:DisplayObject = getProp(shop, "mcSearchInputBtn") as DisplayObject;
            if (oldBtn != null && oldBtn.visible) {
                oldBtn.visible = false;
            }
        }

        private function hookScrollbars():void {
            if (sbHooked || shop == null) return;
            var names:Array = ["mcTier1Sb", "mcTier2Sb", "mcTier3Sb"];
            var count:int = 0;
            for (var i:int = 0; i < names.length; i++) {
                var sb:DisplayObject = getProp(shop, names[i]) as DisplayObject;
                if (sb != null) {
                    sb.addEventListener(Event.SCROLL, onFilteredTierScroll, false, -100, false);
                    count++;
                }
            }
            if (count > 0) sbHooked = true;
        }

        private function onFilteredTierScroll(e:Event):void {
            if (searchActive || browseAllActive) {
                pinFilteredLayout();
            }
        }

        // Scroll left-side Filters panel with mouse wheel anywhere over the filter area (not just over mcFilterSB)
        private function onStageMouseWheel(e:MouseEvent):void {
            if (shop == null || !shop.visible || stageRef == null) return;
            var sb:Object = getProp(shop, "mcFilterSB");
            if (sb == null || !(sb is DisplayObject) || !DisplayObject(sb).visible) return;
            var maskObj:DisplayObject = getProp(shop, "mcFilterMask") as DisplayObject;
            var overFilters:Boolean = false;
            if (maskObj != null) {
                if (hitRectPad(maskObj, e.stageX, e.stageY, 8)) {
                    overFilters = true;
                } else if (maskObj.width > 0 && maskObj.height > 0) {
                    var mx:Number = shop.mouseX;
                    var my:Number = shop.mouseY;
                    if (mx >= maskObj.x - 8 && mx <= maskObj.x + maskObj.width + 8 &&
                        my >= maskObj.y - 8 && my <= maskObj.y + maskObj.height + 8) {
                        overFilters = true;
                    }
                }
            }
            if (!overFilters && hitRectPad(DisplayObject(sb), e.stageX, e.stageY, 8)) {
                overFilters = true;
            }
            if (!overFilters) return;
            try {
                var curPos:Number = Number(sb["position"]);
                var nextPos:Number = curPos + (e.delta < 0 ? FILTER_WHEEL_STEP : -FILTER_WHEEL_STEP);
                sb["position"] = nextPos;
                if (Number(sb["position"]) != curPos) {
                    DisplayObject(sb).dispatchEvent(new Event(Event.SCROLL));
                }
                e.stopImmediatePropagation();
                e.preventDefault();
            } catch (err:Error) {
            }
        }

        private function shouldShowSearchPath():Boolean {
            return searchActive && clickedResultId != 0 && searchPathDrawnForId == clickedResultId && getCurrentTab() != 2;
        }

        private function pinFilteredLayout():void {
            if (shop == null) return;
            var wantPath:Boolean = shouldShowSearchPath();
            var p:DisplayObject = getProp(shop, "mcPath") as DisplayObject;
            if (p != null && p.visible != wantPath) p.visible = wantPath;
            var l1:DisplayObject = getProp(shop, "mcTier1List") as DisplayObject;
            var l2:DisplayObject = getProp(shop, "mcTier2List") as DisplayObject;
            var l3:DisplayObject = getProp(shop, "mcTier3List") as DisplayObject;
            if (l1 != null && l1.y != LIST_Y0) l1.y = LIST_Y0;
            if (l2 != null && l2.y != LIST_Y0) l2.y = LIST_Y0;
            if (l3 != null && l3.y != LIST_Y0) l3.y = LIST_Y0;
        }

        // True when C++ has no item selected and no filter active (native default shows only the 6 Basic items)
        private function isNativeUnselected():Boolean {
            if (shop == null) return false;
            var bArr:Array = snapshotDP(getProp(shop, "TierBasicData"));
            var aArr:Array = snapshotDP(getProp(shop, "TierAdvData"));
            var lArr:Array = snapshotDP(getProp(shop, "TierLegendData"));
            if (bArr.length < 6) return false;
            if (aArr.length > 0 || lArr.length > 0) return false;
            for (var i:int = 0; i < bArr.length; i++) {
                if (bArr[i] != null && bArr[i].selected === true) return false;
            }
            return true;
        }

        // Default shop browse view: show ALL Basic, Advanced, and Legendary items with NO arrows until an item is clicked
        private function enterBrowseAll():void {
            if (shop == null || !harvestDone) return;
            var lightning:Boolean = isLightningMode();
            var motUnlocked:Boolean = lightning && canTransformMotivation();
            var curVim:int = parseDigits(stripHtml(textOf(getProp(shop, "mcAvailGold"))));

            var bArr:Array = [];
            var aArr:Array = [];
            var lArr:Array = [];

            for (var i:int = 0; i < CATALOG.length; i++) {
                var it:Object = CATALOG[i];
                if (it.lx == 1 && !lightning) continue;
                var tier:int = int(it.t);
                if (tier == 0) continue;
                var live:Object = lookupLive(it);
                if (live == null || uint(live.id) == 0) continue;
                var entry:Object = buildDisplayEntry(live, int(it.c), curVim, motUnlocked, false);
                if (tier == 1) bArr.push(entry);
                else if (tier == 2) aArr.push(entry);
                else if (tier == 3) lArr.push(entry);
            }

            searchBasicDP = makeDataProvider(bArr);
            searchAdvDP = makeDataProvider(aArr);
            searchLegDP = makeDataProvider(lArr);

            bindListDP("mcTier1List", "mcTier1Sb", searchBasicDP, bArr.length);
            bindListDP("mcTier2List", "mcTier2Sb", searchAdvDP, aArr.length);
            bindListDP("mcTier3List", "mcTier3Sb", searchLegDP, lArr.length);

            browseAllActive = true;
            browseAllLightning = lightning;
            nativeLegFilteredActive = false;
            lastNativeLegSig = "";
            lastLegOldToNew = null;
            pinFilteredLayout();
        }

        private function exitBrowseAll(updatePaths:Boolean):void {
            if (!browseAllActive || shop == null) return;
            browseAllActive = false;
            var dp1:* = getProp(shop, "TierBasicData");
            var dp2:* = getProp(shop, "TierAdvData");
            bindListDP("mcTier1List", "mcTier1Sb", dp1, dp1 != null ? int(dp1.length) : 0);
            bindListDP("mcTier2List", "mcTier2Sb", dp2, dp2 != null ? int(dp2.length) : 0);
            syncNativeLegendDP(true, true);
            var p:DisplayObject = getProp(shop, "mcPath") as DisplayObject;
            if (p != null) p.visible = true;
            if (updatePaths && !inPathSync) {
                try {
                    shop["UpdatePathDisplay"](getProp(shop, "mCurrentTier"));
                } catch (e:Error) {
                }
            }
        }

        // =========================================================================
        // Silent One-Time Harvest of All 95 Live C++ cItem* Entries
        // =========================================================================
        private function recordLiveObj(d:Object, isCons:Boolean):void {
            if (d == null) return;
            var mid:uint = 0;
            try {
                mid = uint(d.id);
            } catch (e:Error) {
                mid = 0;
            }
            if (mid == 0) return;
            var aid:String = d.assetID != null ? String(d.assetID) : "";
            var iconRes:String = d.icon != null ? String(d.icon) : "";
            var dNameHtml:String = d.name != null ? String(d.name) : "";
            var dNamePlain:String = stripHtml(dNameHtml);
            var glow:uint = 0;
            try {
                glow = uint(d.glowColor);
            } catch (ge:Error) {
                glow = 0;
            }
            var rec:Object = {
                id: mid,
                assetID: aid,
                name: dNameHtml,
                plainName: dNamePlain,
                icon: iconRes,
                glowColor: glow,
                isCons: isCons
            };
            if (aid != "") {
                var al:String = aid.toLowerCase();
                liveByAsset[al] = rec;
                if (al.length > 5 && al.substr(al.length - 5) == ".item") {
                    liveByAsset[al.substr(0, al.length - 5)] = rec;
                }
            }
            if (dNamePlain != "") {
                liveByName[dNamePlain.toLowerCase()] = rec;
            }
        }

        private function ensureCatalogMap():void {
            if (catalogByAsset != null) return;
            catalogByAsset = {};
            for (var i:int = 0; i < CATALOG.length; i++) {
                var it:Object = CATALOG[i];
                catalogByAsset[String(it.a).toLowerCase()] = it;
            }
        }

        private function recordParentEdge(childObj:Object, parentAsset:String):void {
            if (childObj == null || childObj.assetID == null || parentAsset == "") return;
            var cl:String = String(childObj.assetID).toLowerCase();
            var pl:String = parentAsset.toLowerCase();
            if (cl == "" || pl == "" || cl == pl) return;
            var arr:Array = parentsByAsset[cl] as Array;
            if (arr == null) {
                parentsByAsset[cl] = [pl];
                return;
            }
            for (var i:int = 0; i < arr.length; i++) {
                if (arr[i] == pl) return;
            }
            arr.push(pl);
        }

        private function snapshotDP(dp:*):Array {
            var out:Array = [];
            if (dp == null) return out;
            var len:int = 0;
            try {
                len = int(dp.length);
            } catch (e:Error) {
                return out;
            }
            for (var i:int = 0; i < len; i++) {
                var d:Object = null;
                try {
                    d = dp[i];
                } catch (re:Error) {
                    continue;
                }
                if (d != null) out.push(d);
            }
            return out;
        }

        private function findSelectedInDP(dp:*, isCons:Boolean):Object {
            var arr:Array = snapshotDP(dp);
            for (var i:int = 0; i < arr.length; i++) {
                var d:Object = arr[i];
                if (d != null && d.selected === true && uint(d.id) != 0) {
                    return {
                        id: uint(d.id),
                        assetID: d.assetID != null ? String(d.assetID) : "",
                        icon: d.icon != null ? String(d.icon) : "",
                        isCons: isCons
                    };
                }
            }
            return null;
        }

        private function findCurrentSelection():Object {
            var s:Object = findSelectedInDP(getProp(shop, "TierLegendData"), false);
            if (s != null) return s;
            s = findSelectedInDP(getProp(shop, "TierAdvData"), false);
            if (s != null) return s;
            s = findSelectedInDP(getProp(shop, "TierBasicData"), false);
            if (s != null) return s;
            return findSelectedInDP(getProp(shop, "ConsumableData"), true);
        }

        private function harvestAllItemsOnce():void {
            if (harvestDone || shop == null) return;
            var basics:Array = snapshotDP(getProp(shop, "TierBasicData"));
            var cons:Array = snapshotDP(getProp(shop, "ConsumableData"));
            if (basics.length < 6) return;

            var origSel:Object = findCurrentSelection();
            var origTab:int = getCurrentTab();

            isHarvesting = true;
            try {
                for (var ci:int = 0; ci < cons.length; ci++) {
                    recordLiveObj(cons[ci], true);
                }
                var advIds:Array = [];
                var advAssets:Array = [];
                var seenAdv:Object = {};
                for (var bi:int = 0; bi < basics.length; bi++) {
                    var b:Object = basics[bi];
                    recordLiveObj(b, false);
                    var bId:uint = uint(b.id);
                    var bAsset:String = b.assetID != null ? String(b.assetID) : "";
                    if (bId == 0) continue;
                    try {
                        ExternalInterface.call("MaxisItemShop.OnItemClicked", bId);
                    } catch (be:Error) {
                        continue;
                    }
                    var advs:Array = snapshotDP(getProp(shop, "TierAdvData"));
                    for (var ai:int = 0; ai < advs.length; ai++) {
                        var a:Object = advs[ai];
                        recordLiveObj(a, false);
                        recordParentEdge(a, bAsset);
                        var aId:uint = uint(a.id);
                        if (aId != 0 && !seenAdv[aId]) {
                            seenAdv[aId] = true;
                            advIds.push(aId);
                            advAssets.push(a.assetID != null ? String(a.assetID) : "");
                        }
                    }
                }
                for (var k:int = 0; k < advIds.length; k++) {
                    try {
                        ExternalInterface.call("MaxisItemShop.OnItemClicked", uint(advIds[k]));
                    } catch (ae:Error) {
                        continue;
                    }
                    var advAsset:String = String(advAssets[k]);
                    var legs:Array = snapshotDP(getProp(shop, "TierLegendData"));
                    for (var li:int = 0; li < legs.length; li++) {
                        var lg:Object = legs[li];
                        recordLiveObj(lg, false);
                        recordParentEdge(lg, advAsset);
                    }
                }

                // Restore exact original selection synchronously within this same frame (zero flash, zero sound)
                try {
                    if (origSel != null && uint(origSel.id) != 0) {
                        ExternalInterface.call(origSel.isCons ? "MaxisItemShop.OnConsClicked" : "MaxisItemShop.OnItemClicked", uint(origSel.id));
                        shop["ShowSelectedItem"](String(origSel.assetID), String(origSel.icon));
                    } else {
                        resetNativeSelection();
                        shop["ShowSelectedItem"]("", "");
                        try {
                            shop["SetInteraction"](shop["kInteractNone"]);
                        } catch (se:Error) {
                        }
                    }
                    shop["SetActiveTab"](origTab);
                } catch (re:Error) {
                }
            } finally {
                isHarvesting = false;
            }

            harvestDone = true;
            if (origSel != null && uint(origSel.id) != 0) {
                syncNativeLegendDP(true, true);
                try {
                    shop["UpdatePathDisplay"](getProp(shop, "mCurrentTier"));
                } catch (upe:Error) {
                }
            }
        }

        private function resetNativeSelection():void {
            var fc:DisplayObjectContainer = getProp(shop, "mcFilterContainer") as DisplayObjectContainer;
            var tagData:* = null;
            if (fc != null && fc.numChildren > 0) {
                var cat0:Object = fc.getChildAt(0);
                if (cat0 != null) {
                    var tags:Array = getProp(cat0, "mTagButtons") as Array;
                    if (tags != null && tags.length > 0 && tags[0] != null) {
                        tagData = getProp(tags[0], "mOnClickData");
                    }
                    if (tagData == null) {
                        var catBtn:Object = getProp(cat0, "mcCategoryButton");
                        if (catBtn != null) {
                            tagData = getProp(catBtn, "mOnClickData");
                        }
                    }
                }
            }
            var idx:uint = (tagData != null) ? uint(tagData) : uint(0);
            ExternalInterface.call("MaxisItemShop.OnFilterClicked", idx);
            ExternalInterface.call("MaxisItemShop.OnFilterClicked", idx);
        }

        private function lookupLive(it:Object):Object {
            if (it == null) return null;
            var ak:String = it.a != null ? String(it.a).toLowerCase() : "";
            if (ak != "" && liveByAsset.hasOwnProperty(ak)) {
                return liveByAsset[ak];
            }
            if (ak.length > 5 && ak.substr(ak.length - 5) == ".item") {
                var shortKey:String = ak.substr(0, ak.length - 5);
                if (liveByAsset.hasOwnProperty(shortKey)) {
                    return liveByAsset[shortKey];
                }
            }
            var nk:String = it.n != null ? String(it.n).toLowerCase() : "";
            if (nk != "" && liveByName.hasOwnProperty(nk)) {
                return liveByName[nk];
            }
            return null;
        }

        private function getCurrentTab():int {
            var ct:DisplayObject = getProp(shop, "mcConsumablesTab") as DisplayObject;
            return (ct != null && ct.visible) ? 2 : 1;
        }

        // =========================================================================
        // Search Box UI (native tab-bar gap only — NO custom results popup!)
        // =========================================================================
        private function buildSearchUI():void {
            if (searchRoot != null || shop == null) return;
            hideDeadSearchBtn();

            var bx:Number = 326;
            var by:Number = 126;
            var bw:Number = 386;
            var bh:Number = 28;
            var consBtn:DisplayObject = getProp(shop, "mcConsTabBtn") as DisplayObject;
            var selLbl:DisplayObject = getProp(shop, "mcSelectionLabel") as DisplayObject;
            if (consBtn != null && selLbl != null) {
                var rightOfTabs:Number = consBtn.x + (consBtn.width > 60 && consBtn.width < 220 ? consBtn.width : 145);
                var leftOfSel:Number = selLbl.x;
                if (leftOfSel - rightOfTabs >= 220 && leftOfSel - rightOfTabs <= 520) {
                    bx = Math.round(rightOfTabs + 18);
                    bw = Math.round(leftOfSel - bx - 16);
                }
                if (consBtn.y >= 100 && consBtn.y <= 150) {
                    by = Math.round(consBtn.y + 3);
                }
            }

            searchRoot = new Sprite();
            searchRoot.name = "__dgShopSearch";
            searchRoot.mouseEnabled = false;
            searchRoot.mouseChildren = true;
            shop.addChild(searchRoot);

            searchBg = new Sprite();
            searchBg.x = bx;
            searchBg.y = by;
            searchBg.buttonMode = false;
            searchRoot.addChild(searchBg);
            drawSearchBox(bw, bh, false);

            searchTf = new TextField();
            searchTf.type = TextFieldType.INPUT;
            searchTf.embedFonts = true;
            searchTf.selectable = true;
            searchTf.mouseEnabled = true;
            searchTf.x = bx + 26;
            searchTf.y = by + 4;
            searchTf.width = bw - 52;
            searchTf.height = bh - 6;
            searchTf.multiline = false;
            searchTf.wordWrap = false;
            searchTf.maxChars = 48;
            searchTf.defaultTextFormat = makeFmt(14, 0x8BA0AC, "left");
            searchTf.text = PLACEHOLDER;
            searchTf.setTextFormat(searchTf.defaultTextFormat);
            searchTf.addEventListener(FocusEvent.FOCUS_IN, onSearchFocusIn, false, 0, false);
            searchTf.addEventListener(FocusEvent.FOCUS_OUT, onSearchFocusOut, false, 0, false);
            searchTf.addEventListener(Event.CHANGE, onSearchChanged, false, 0, false);
            searchRoot.addChild(searchTf);

            clearBtn = new Sprite();
            clearBtn.x = bx + bw - 22;
            clearBtn.y = by + 4;
            clearBtn.buttonMode = true;
            clearBtn.useHandCursor = true;
            clearBtn.visible = false;
            var cg:Graphics = clearBtn.graphics;
            cg.beginFill(0x000000, 0.01);
            cg.drawRect(0, 0, 18, 20);
            cg.endFill();
            cg.lineStyle(1.8, 0xC7A65E, 0.9);
            cg.moveTo(4, 5);
            cg.lineTo(13, 14);
            cg.moveTo(13, 5);
            cg.lineTo(4, 14);
            clearBtn.addEventListener(MouseEvent.MOUSE_DOWN, onClearClick, false, 0, false);
            searchRoot.addChild(clearBtn);

            searchBg.addEventListener(MouseEvent.MOUSE_DOWN, function(ev:MouseEvent):void {
                focusSearch();
            }, false, 0, false);

            // Bottom-strip notice shown only when Motivation is selected
            motNoticeBox = new Sprite();
            motNoticeBox.visible = false;
            motNoticeBox.mouseEnabled = false;
            motNoticeBox.mouseChildren = false;

            motLeftNote = new TextField();
            motLeftNote.embedFonts = true;
            motLeftNote.selectable = false;
            motLeftNote.mouseEnabled = false;
            motLeftNote.multiline = true;
            motLeftNote.wordWrap = true;
            motLeftNote.x = 594;
            motLeftNote.y = 696;
            motLeftNote.width = 166;
            motLeftNote.height = 44;
            motLeftNote.defaultTextFormat = makeFmt(11, 0xB2C4D0, "right");
            motLeftNote.text = "Transforms from Energy with all 5 Energy Legendaries";
            motNoticeBox.addChild(motLeftNote);

            motRightNote = new TextField();
            motRightNote.embedFonts = true;
            motRightNote.selectable = false;
            motRightNote.mouseEnabled = false;
            motRightNote.multiline = false;
            motRightNote.wordWrap = false;
            motRightNote.x = 834;
            motRightNote.y = 706;
            motRightNote.width = 165;
            motRightNote.height = 24;
            motRightNote.defaultTextFormat = makeFmt(14, 0xDD0000, "left");
            motRightNote.text = MOT_COST_LABEL;
            motNoticeBox.addChild(motRightNote);

            searchRoot.addChild(motNoticeBox);
        }

        private function drawSearchBox(bw:Number, bh:Number, focused:Boolean):void {
            searchBoxW = bw;
            searchBoxH = bh;
            if (searchBg == null) return;
            var g:Graphics = searchBg.graphics;
            g.clear();
            g.beginFill(focused ? 0x0E181F : 0x0A1116, 0.96);
            g.lineStyle(1.4, focused ? 0xC7A65E : 0x455863, 1.0);
            g.drawRect(0, 0, bw, bh);
            g.endFill();
            g.lineStyle(1, 0x030608, 0.8);
            g.drawRect(1, 1, bw - 2, bh - 2);
            var ic:uint = focused ? 0xE6C675 : 0x7A909E;
            g.lineStyle(1.7, ic, 0.95);
            g.drawCircle(13, 12, 4.5);
            g.moveTo(16.2, 15.2);
            g.lineTo(20.2, 19.2);
        }

        private function focusSearch():void {
            if (stageRef == null || searchTf == null) return;
            stageRef.focus = searchTf;
            if (searchTf.text == PLACEHOLDER) {
                searchTf.text = "";
            }
            searchTf.setSelection(0, searchTf.text.length);
        }

        private function onSearchFocusIn(e:FocusEvent):void {
            searchFocused = true;
            if (searchTf.text == PLACEHOLDER) {
                searchTf.text = "";
            }
            searchTf.defaultTextFormat = makeFmt(14, 0xF0F4F7, "left");
            searchTf.setTextFormat(searchTf.defaultTextFormat);
            drawSearchBox(searchBoxW, searchBoxH, true);
            if (!harvestDone) {
                harvestAllItemsOnce();
            }
        }

        private function onSearchFocusOut(e:FocusEvent):void {
            searchFocused = false;
            drawSearchBox(searchBoxW, searchBoxH, false);
            if (searchTf.text == "") {
                searchTf.defaultTextFormat = makeFmt(14, 0x8BA0AC, "left");
                searchTf.text = PLACEHOLDER;
                searchTf.setTextFormat(searchTf.defaultTextFormat);
            }
        }

        private function onSearchChanged(e:Event):void {
            if (searchTf == null) return;
            var q:String = searchTf.text;
            if (q == PLACEHOLDER) q = "";
            applyNativeSearch(q);
        }

        private function onClearClick(e:MouseEvent):void {
            e.stopImmediatePropagation();
            clearSearch(true, true);
        }

        private function clearSearch(dropFocus:Boolean, restoreNativeLists:Boolean):void {
            currentQuery = "";
            lastMatchList = [];
            if (clearBtn != null) clearBtn.visible = false;

            if (searchActive) {
                searchActive = false;
                searchPathDrawnForId = 0;
                pendingSearchClick = false;
                if (restoreNativeLists) {
                    restoreAfterSearch();
                } else {
                    reattachNativeDataProviders();
                }
            }

            userClickedResult = false;
            clickedResultId = 0;
            searchPathDrawnForId = 0;
            pendingSearchClick = false;

            if (searchTf != null) {
                if (dropFocus) {
                    if (stageRef != null && stageRef.focus == searchTf) {
                        stageRef.focus = null;
                    }
                    searchFocused = false;
                    searchTf.defaultTextFormat = makeFmt(14, 0x8BA0AC, "left");
                    searchTf.text = PLACEHOLDER;
                    searchTf.setTextFormat(searchTf.defaultTextFormat);
                    if (searchBg != null) {
                        drawSearchBox(searchBoxW, searchBoxH, false);
                    }
                } else {
                    searchTf.text = "";
                }
            }
        }

        private function onStageKeyDown(e:KeyboardEvent):void {
            if (shop == null || !shop.visible || searchTf == null) return;

            if (e.ctrlKey && e.keyCode == 70) {
                focusSearch();
                e.stopImmediatePropagation();
                e.preventDefault();
                return;
            }

            if (stageRef == null || stageRef.focus != searchTf) return;

            if (e.keyCode == Keyboard.ESCAPE) {
                clearSearch(true, true);
                e.stopImmediatePropagation();
                e.preventDefault();
                return;
            }

            if (e.keyCode == Keyboard.ENTER && lastMatchList.length > 0) {
                var topRec:Object = lastMatchList[0];
                if (topRec != null && uint(topRec.id) != 0) {
                    var now:int = getTimer();
                    var isMotLocked:Boolean = (String(topRec.assetID).toLowerCase() == ASSET_MOTIVATION.toLowerCase() && !canTransformMotivation());
                    var doBuy:Boolean = (!isMotLocked && lastEnterId == uint(topRec.id) && (now - lastEnterAt) < 1000);
                    lastEnterId = uint(topRec.id);
                    lastEnterAt = now;
                    try {
                        var fn:String = topRec.isCons ? "MaxisItemShop.OnConsClicked" : "MaxisItemShop.OnItemClicked";
                        userClickedResult = true;
                        clickedResultId = uint(topRec.id);
                        searchPathDrawnForId = 0;
                        pendingSearchClick = false;
                        syncSelectedHighlight();
                        ExternalInterface.call(fn, uint(topRec.id));
                        shop["ShowSelectedItem"](String(topRec.assetID), String(topRec.icon));
                        if (!topRec.isCons && clickedResultId != 0 && searchPathDrawnForId != clickedResultId) {
                            tryRedrawSearchPath();
                        }
                        updateMotivationSelectionUI(isLightningMode());
                        if (doBuy) {
                            var oor:DisplayObject = getProp(shop, "mcOOR") as DisplayObject;
                            if (oor == null || !oor.visible) {
                                ExternalInterface.call("MaxisItemShop.OnBuySellClicked");
                            }
                            lastEnterId = 0;
                        }
                    } catch (err:Error) {
                    }
                }
                e.stopImmediatePropagation();
                e.preventDefault();
                return;
            }

            e.stopPropagation();
        }

        // =========================================================================
        // Native In-Place Filtering of mcTier1List / mcTier2List / mcTier3List / mcConsumablesList
        // =========================================================================
        private function makeDataProvider(items:Array):* {
            try {
                var DPCls:Class = getDefinitionByName("scaleform.clik.data.DataProvider") as Class;
                return new DPCls(items);
            } catch (e:Error) {
            }
            return items;
        }

        private function buildDisplayEntry(rec:Object, fallbackCost:int, curVim:int, motUnlocked:Boolean, markSel:Boolean):Object {
            var aid:String = String(rec.assetID);
            var isMotLocked:Boolean = (aid.toLowerCase() == ASSET_MOTIVATION.toLowerCase() && !motUnlocked);
            var costHtml:String = "";
            var glowCol:uint = GLOW_UNAFFORDABLE;
            var livePrice:int = fallbackCost;
            if (isMotLocked) {
                costHtml = MOT_COST_HTML;
                livePrice = 999999;
            } else {
                var info:Object = getItemPriceInfo(aid, fallbackCost, curVim);
                livePrice = int(info.price);
                costHtml = '<font color="' + (info.canAfford ? "#FFFFFF" : "#DD0000") + '">' + String(livePrice) + '</font>';
                glowCol = info.canAfford ? GLOW_AFFORDABLE : GLOW_UNAFFORDABLE;
            }
            return {
                id: uint(rec.id),
                assetID: aid,
                name: String(rec.name),
                costTxt: costHtml,
                icon: String(rec.icon),
                glowColor: glowCol,
                selected: (markSel && clickedResultId != 0 && uint(rec.id) == clickedResultId),
                grayed: false,
                __sortPrice: livePrice,
                __baseCost: fallbackCost
            };
        }

        private static function computeMatchRank(nl:String, ql:String, tokens:Array):int {
            if (nl == ql) return 0;
            if (nl.indexOf(ql) == 0) return 1;
            if (nl.indexOf(ql) > 0) return 2;
            if (tokens.length > 1) {
                var allInName:Boolean = true;
                for (var i:int = 0; i < tokens.length; i++) {
                    if (tokens[i] != "" && nl.indexOf(tokens[i]) < 0) {
                        allInName = false;
                        break;
                    }
                }
                if (allInName) return 2;
            }
            return 3;
        }

        private static function sortMatches(arr:Array):Array {
            arr.sort(function(a:Object, b:Object):Number {
                if (a.rank != b.rank) return a.rank - b.rank;
                if (a.price != b.price) return a.price - b.price;
                if (a.nl < b.nl) return -1;
                if (a.nl > b.nl) return 1;
                return 0;
            });
            var out:Array = [];
            for (var i:int = 0; i < arr.length; i++) {
                out.push(arr[i].entry);
            }
            return out;
        }

        private function applyNativeSearch(rawQuery:String):void {
            currentQuery = trimStr(rawQuery);
            if (clearBtn != null) clearBtn.visible = (currentQuery.length > 0);

            if (currentQuery.length == 0) {
                if (searchActive) {
                    searchActive = false;
                    searchPathDrawnForId = 0;
                    pendingSearchClick = false;
                    restoreAfterSearch();
                    userClickedResult = false;
                    clickedResultId = 0;
                }
                lastMatchList = [];
                return;
            }

            if (!harvestDone) {
                harvestAllItemsOnce();
            }

            if (!searchActive) {
                wasBrowseAllBeforeSearch = browseAllActive;
                browseAllActive = false;
                nativeLegFilteredActive = false;
                lastNativeLegSig = "";
                lastLegOldToNew = null;
                savedTab = getCurrentTab();
                userClickedResult = false;
                clickedResultId = 0;
                searchPathDrawnForId = 0;
                pendingSearchClick = false;
                searchActive = true;
            }

            ensureCatalogMap();

            var ql:String = currentQuery.toLowerCase();
            var tokens:Array = splitWords(ql);
            var lightning:Boolean = isLightningMode();
            var motUnlocked:Boolean = lightning && canTransformMotivation();
            var curVim:int = parseDigits(stripHtml(textOf(getProp(shop, "mcAvailGold"))));
            var curTab:int = getCurrentTab();

            var bRaw:Array = [];
            var aRaw:Array = [];
            var lRaw:Array = [];
            var cRaw:Array = [];
            var tabMatches:Array = [];
            var seenAsset:Object = {};

            for (var i:int = 0; i < CATALOG.length; i++) {
                var it:Object = CATALOG[i];
                if (it.lx == 1 && !lightning) continue;
                var nl:String = String(it.n).toLowerCase();
                var kl:String = String(it.k);

                var matched:Boolean = true;
                for (var ti:int = 0; ti < tokens.length; ti++) {
                    var tok:String = tokens[ti];
                    if (tok == "") continue;
                    if (nl.indexOf(tok) < 0 && kl.indexOf(tok) < 0) {
                        matched = false;
                        break;
                    }
                }
                if (!matched) continue;

                var live:Object = lookupLive(it);
                if (live == null || uint(live.id) == 0) continue;

                var aidL:String = String(it.a).toLowerCase();
                seenAsset[aidL] = true;

                var rank:int = computeMatchRank(nl, ql, tokens);
                var entry:Object = buildDisplayEntry(live, int(it.c), curVim, motUnlocked, true);
                var sortPrice:int = (String(it.a) == ASSET_MOTIVATION) ? 999999 : int(entry.__sortPrice);
                var wrapped:Object = {entry: entry, live: live, rank: rank, price: sortPrice, nl: nl, aid: aidL};

                var tier:int = int(it.t);
                if (tier == 1) bRaw.push(wrapped);
                else if (tier == 2) aRaw.push(wrapped);
                else if (tier == 3) lRaw.push(wrapped);
                else cRaw.push(wrapped);

                if ((curTab == 2 && tier == 0) || (curTab != 2 && tier != 0)) {
                    tabMatches.push(wrapped);
                }
            }

            // Include required parent components upward (Legendary -> Advanced -> Basic) so players
            // can see what each matched item builds from. Ancestor-only rows sort after direct matches
            // (rank 4) and are not added to tabMatches so Enter still picks a direct match.
            addSearchAncestors(lRaw, aRaw, 2, seenAsset, lightning, curVim, motUnlocked);
            addSearchAncestors(aRaw, bRaw, 1, seenAsset, lightning, curVim, motUnlocked);

            tabMatches.sort(function(a:Object, b:Object):Number {
                if (a.rank != b.rank) return a.rank - b.rank;
                if (a.price != b.price) return a.price - b.price;
                return a.nl < b.nl ? -1 : (a.nl > b.nl ? 1 : 0);
            });
            lastMatchList = [];
            for (var mi:int = 0; mi < tabMatches.length; mi++) {
                lastMatchList.push(tabMatches[mi].live);
            }

            var bArr:Array = sortMatches(bRaw);
            var aArr:Array = sortMatches(aRaw);
            var lArr:Array = sortMatches(lRaw);
            var cArr:Array = sortMatches(cRaw);

            searchBasicDP = makeDataProvider(bArr);
            searchAdvDP = makeDataProvider(aArr);
            searchLegDP = makeDataProvider(lArr);
            searchConsDP = makeDataProvider(cArr);

            if (clickedResultId != 0 &&
                findItemInDP(searchBasicDP, clickedResultId) < 0 &&
                findItemInDP(searchAdvDP, clickedResultId) < 0 &&
                findItemInDP(searchLegDP, clickedResultId) < 0 &&
                findItemInDP(searchConsDP, clickedResultId) < 0) {
                clickedResultId = 0;
            }
            searchPathDrawnForId = 0;

            bindListDP("mcTier1List", "mcTier1Sb", searchBasicDP, bArr.length);
            bindListDP("mcTier2List", "mcTier2Sb", searchAdvDP, aArr.length);
            bindListDP("mcTier3List", "mcTier3Sb", searchLegDP, lArr.length);
            bindConsDP(searchConsDP);

            pinFilteredLayout();
        }

        private function addSearchAncestors(srcRaw:Array, dstRaw:Array, wantTier:int, seenAsset:Object, lightning:Boolean, curVim:int, motUnlocked:Boolean):void {
            for (var i:int = 0; i < srcRaw.length; i++) {
                var aidL:String = String(srcRaw[i].aid);
                var plist:Array = parentsByAsset[aidL] as Array;
                if (plist == null) continue;
                for (var pi:int = 0; pi < plist.length; pi++) {
                    var pl:String = String(plist[pi]);
                    if (seenAsset[pl]) continue;
                    var pIt:Object = catalogByAsset[pl];
                    if (pIt == null || int(pIt.t) != wantTier) continue;
                    if (pIt.lx == 1 && !lightning) continue;
                    var pLive:Object = lookupLive(pIt);
                    if (pLive == null || uint(pLive.id) == 0) continue;
                    seenAsset[pl] = true;
                    var pEntry:Object = buildDisplayEntry(pLive, int(pIt.c), curVim, motUnlocked, true);
                    dstRaw.push({
                        entry: pEntry,
                        live: pLive,
                        rank: 4,
                        price: int(pEntry.__sortPrice),
                        nl: String(pIt.n).toLowerCase(),
                        aid: pl
                    });
                }
            }
        }

        private function findItemInDP(dp:*, targetId:uint):int {
            if (dp == null || targetId == 0) return -1;
            var len:int = 0;
            try { len = int(dp.length); } catch (e:Error) { return -1; }
            for (var i:int = 0; i < len; i++) {
                var d:Object = null;
                try { d = dp[i]; } catch (re:Error) { continue; }
                if (d != null && uint(d.id) == targetId) return i;
            }
            return -1;
        }

        private function isInSearchTierLists(targetId:uint):Boolean {
            if (targetId == 0) return false;
            return findItemInDP(searchBasicDP, targetId) >= 0 ||
                   findItemInDP(searchAdvDP, targetId) >= 0 ||
                   findItemInDP(searchLegDP, targetId) >= 0;
        }

        private function tryRedrawSearchPath():void {
            if (shop == null || !searchActive || inPathSync || clickedResultId == 0 || getCurrentTab() == 2) return;
            if (!isInSearchTierLists(clickedResultId)) return;
            var sel:Object = findCurrentSelection();
            if (sel == null || sel.isCons || uint(sel.id) != clickedResultId) return;
            try {
                shop["UpdatePathDisplay"](getProp(shop, "mCurrentTier"));
            } catch (e:Error) {
            }
        }

        private function bindListDP(listProp:String, sbProp:String, dp:*, count:int):void {
            var lst:Object = getProp(shop, listProp);
            if (lst != null) {
                try {
                    lst["dataProvider"] = dp;
                    lst["scrollPosition"] = 0;
                    if (lst.hasOwnProperty("invalidateData")) lst["invalidateData"]();
                } catch (e:Error) {
                }
            }
            var sb:DisplayObject = getProp(shop, sbProp) as DisplayObject;
            if (sb != null) {
                try {
                    if (sb.hasOwnProperty("position")) sb["position"] = 0;
                } catch (se:Error) {
                }
                var showSb:Boolean = (count > 8);
                sb.visible = true;
                sb.alpha = showSb ? 1.0 : 0.0;
            }
        }

        private function bindConsDP(dp:*):void {
            var lst:Object = getProp(shop, "mcConsumablesList");
            if (lst != null) {
                try {
                    lst["dataProvider"] = dp;
                    if (lst.hasOwnProperty("invalidateData")) lst["invalidateData"]();
                } catch (e:Error) {
                }
            }
        }

        private function refreshActiveDPPrices():void {
            if ((!searchActive && !browseAllActive) || shop == null) return;
            var curVim:int = parseDigits(stripHtml(textOf(getProp(shop, "mcAvailGold"))));
            var motUnlocked:Boolean = isLightningMode() && canTransformMotivation();
            updateDPPrices("mcTier1List", searchBasicDP, curVim, motUnlocked);
            updateDPPrices("mcTier2List", searchAdvDP, curVim, motUnlocked);
            updateDPPrices("mcTier3List", searchLegDP, curVim, motUnlocked);
            if (searchActive) {
                updateDPPrices("mcConsumablesList", searchConsDP, curVim, motUnlocked);
            }
        }

        private function updateDPPrices(listProp:String, dp:*, curVim:int, motUnlocked:Boolean):void {
            if (dp == null) return;
            var len:int = 0;
            try {
                len = int(dp.length);
            } catch (e:Error) {
                return;
            }
            var dirty:Boolean = false;
            for (var i:int = 0; i < len; i++) {
                var d:Object = dp[i];
                if (d == null || d.assetID == null) continue;
                var aid:String = String(d.assetID);
                var want:String;
                var wantGlow:uint = GLOW_UNAFFORDABLE;
                if (aid.toLowerCase() == ASSET_MOTIVATION.toLowerCase() && !motUnlocked) {
                    want = MOT_COST_HTML;
                } else {
                    var fb:int = d.hasOwnProperty("__baseCost") ? int(d.__baseCost) : 0;
                    var info:Object = getItemPriceInfo(aid, fb, curVim);
                    want = '<font color="' + (info.canAfford ? "#FFFFFF" : "#DD0000") + '">' + String(info.price) + '</font>';
                    wantGlow = info.canAfford ? GLOW_AFFORDABLE : GLOW_UNAFFORDABLE;
                }
                if (d.costTxt != want || uint(d.glowColor) != wantGlow) {
                    d.costTxt = want;
                    d.glowColor = wantGlow;
                    dirty = true;
                }
            }
            if (dirty) {
                var lst:Object = getProp(shop, listProp);
                if (lst != null && lst.hasOwnProperty("invalidateData")) {
                    try {
                        lst["invalidateData"]();
                    } catch (ie:Error) {
                    }
                }
            }
        }

        private function syncSelectedHighlight():void {
            if (!searchActive || shop == null) return;
            var pairs:Array = [
                ["mcTier1List", searchBasicDP],
                ["mcTier2List", searchAdvDP],
                ["mcTier3List", searchLegDP],
                ["mcConsumablesList", searchConsDP]
            ];
            for (var p:int = 0; p < pairs.length; p++) {
                var dp:* = pairs[p][1];
                if (dp == null) continue;
                var len:int = 0;
                try { len = int(dp.length); } catch (e:Error) { continue; }
                var dirty:Boolean = false;
                for (var i:int = 0; i < len; i++) {
                    var d:Object = dp[i];
                    if (d == null) continue;
                    var wantSel:Boolean = (clickedResultId != 0 && uint(d.id) == clickedResultId);
                    if (d.selected !== wantSel) {
                        d.selected = wantSel;
                        dirty = true;
                    }
                }
                if (dirty) {
                    var lst:Object = getProp(shop, pairs[p][0]);
                    if (lst != null && lst.hasOwnProperty("invalidateData")) {
                        try { lst["invalidateData"](); } catch (ie:Error) {}
                    }
                }
            }
        }

        private function reattachNativeDataProviders():void {
            if (shop == null) return;
            var dp1:* = getProp(shop, "TierBasicData");
            var dp2:* = getProp(shop, "TierAdvData");
            var dpC:* = getProp(shop, "ConsumableData");
            bindListDP("mcTier1List", "mcTier1Sb", dp1, dp1 != null ? int(dp1.length) : 0);
            bindListDP("mcTier2List", "mcTier2Sb", dp2, dp2 != null ? int(dp2.length) : 0);
            syncNativeLegendDP(true, true);
            bindConsDP(dpC);
            var p:DisplayObject = getProp(shop, "mcPath") as DisplayObject;
            if (p != null) p.visible = true;
        }

        private function restoreAfterSearch():void {
            if (shop == null) return;
            bindConsDP(getProp(shop, "ConsumableData"));
            if (!userClickedResult && (wasBrowseAllBeforeSearch || isNativeUnselected())) {
                enterBrowseAll();
                return;
            }
            reattachNativeDataProviders();
            try {
                shop["UpdatePathDisplay"](getProp(shop, "mCurrentTier"));
            } catch (e:Error) {
            }
        }

        // =========================================================================
        // Lightning-Only Gating, Motivation "Priceless", & Auto-Transform
        // =========================================================================
        private function isLightningMode():Boolean {
            if (stageRef == null) return false;
            var bus:DisplayObject = stageRef.getChildByName("__dgPingBus");
            return bus != null && bus.hasOwnProperty("lightningMode") && bus["lightningMode"] === true;
        }

        private static function isLightningExclusiveObj(obj:Object):Boolean {
            if (obj == null) return false;
            if (obj.hasOwnProperty("mAssetId")) {
                var aid0:String = strProp(obj, "mAssetId").toLowerCase();
                if (aid0 == "") return false;
                return isLightningNameStr(aid0);
            }
            var rid:String = strProp(obj, "mRollOverId").toLowerCase();
            if (isLightningNameStr(rid)) return true;
            var ic:Object = getProp(obj, "mcIcon");
            if (ic != null) {
                var res:String = strProp(ic, "Resource").toLowerCase();
                if (isLightningNameStr(res)) {
                    return true;
                }
            }
            return false;
        }

        private static function isLightningDataObj(d:Object):Boolean {
            if (d == null) return false;
            var aid:String = d.assetID != null ? String(d.assetID).toLowerCase() : "";
            if (isLightningNameStr(aid)) return true;
            var ic:String = d.icon != null ? String(d.icon).toLowerCase() : "";
            return isLightningNameStr(ic);
        }

        private static function isMotivationObj(obj:Object):Boolean {
            if (obj == null) return false;
            if (obj.hasOwnProperty("mAssetId")) {
                var aid0:String = strProp(obj, "mAssetId").toLowerCase();
                if (aid0 == "") return false;
                return aid0.indexOf("legendary_motivation") >= 0;
            }
            var rid:String = strProp(obj, "mRollOverId").toLowerCase();
            if (rid.indexOf("legendary_motivation") >= 0) return true;
            var ic:Object = getProp(obj, "mcIcon");
            if (ic != null) {
                var res:String = strProp(ic, "Resource").toLowerCase();
                if (res.indexOf("legendary_motivation") >= 0) return true;
            }
            return false;
        }

        private function installLegendHooks():void {
            if (legHooksInstalled || shop == null) return;
            var dp3:* = getProp(shop, "TierLegendData");
            if (dp3 != null && dp3.hasOwnProperty("addEventListener")) {
                try {
                    dp3.addEventListener(Event.CHANGE, onNativeLegendDataChange, false, 999, false);
                } catch (e:Error) {
                }
            }
            try {
                shop.addEventListener("dgPathBefore", onPathBefore, false, 999, false);
                shop.addEventListener("dgPathAfter", onPathAfter, false, -999, false);
            } catch (e2:Error) {
            }
            if (dp3 != null) legHooksInstalled = true;
        }

        private function onNativeLegendDataChange(e:Event):void {
            if (isHarvesting || shop == null) return;
            try {
                if (browseAllActive && !isNativeUnselected()) {
                    exitBrowseAll(false);
                    return;
                }
                if (searchActive || browseAllActive) return;
                syncNativeLegendDP(false, true);
            } catch (err:Error) {
            }
        }

        // Binds a compact filtered DataProvider to mcTier3List in non-Lightning games without ever
        // mutating C++'s mTierLegendData (which C++ indexes via a parallel std::vector<cItem*>).
        // Returns true if the list binding or visible item-ID sequence changed.
        private function syncNativeLegendDP(forceResetScroll:Boolean, refreshSame:Boolean):Boolean {
            if (shop == null || searchActive || browseAllActive) return false;
            var nativeDP:* = getProp(shop, "TierLegendData");
            var lst:Object = getProp(shop, "mcTier3List");
            if (nativeDP == null || lst == null) return false;

            var lightning:Boolean = isLightningMode();
            var len:int = 0;
            try { len = int(nativeDP.length); } catch (e:Error) { len = 0; }

            var kept:Array = [];
            var oldToNew:Object = null;
            var removedAny:Boolean = false;
            var sigParts:Array = [];

            if (!lightning && len > 0) {
                for (var i:int = 0; i < len; i++) {
                    var d:Object = null;
                    try { d = nativeDP[i]; } catch (re:Error) { d = null; }
                    if (d == null) continue;
                    if (isLightningDataObj(d)) {
                        removedAny = true;
                        continue;
                    }
                    if (oldToNew == null) oldToNew = {};
                    oldToNew[String(i)] = kept.length;
                    kept.push(d);
                    sigParts.push(String(uint(d.id)));
                }
            }

            var sb:DisplayObject = getProp(shop, "mcTier3Sb") as DisplayObject;

            if (!removedAny) {
                lastLegOldToNew = null;
                var wasFiltered:Boolean = nativeLegFilteredActive;
                var needRebind:Boolean = (wasFiltered || lst["dataProvider"] != nativeDP);
                nativeLegFilteredActive = false;
                lastNativeLegSig = "";
                lastNativeLegLightning = lightning;
                if (needRebind) {
                    try {
                        lst["dataProvider"] = nativeDP;
                        lst["scrollPosition"] = 0;
                        if (lst.hasOwnProperty("invalidateData")) lst["invalidateData"]();
                    } catch (e1:Error) {
                    }
                    if (sb != null) {
                        try {
                            if (sb.hasOwnProperty("position")) sb["position"] = 0;
                        } catch (se1:Error) {
                        }
                        sb.visible = true;
                        sb.alpha = (len > 8) ? 1.0 : 0.0;
                    }
                    return true;
                }
                if (forceResetScroll) {
                    try { lst["scrollPosition"] = 0; } catch (e1b:Error) {}
                    if (sb != null) {
                        try {
                            if (sb.hasOwnProperty("position")) sb["position"] = 0;
                        } catch (se1b:Error) {
                        }
                        sb.visible = true;
                        sb.alpha = (len > 8) ? 1.0 : 0.0;
                    }
                }
                return false;
            }

            var sig:String = sigParts.join(",");
            var sameList:Boolean = (nativeLegFilteredActive && sig == lastNativeLegSig && nativeLegFilteredDP != null && lst["dataProvider"] == nativeLegFilteredDP);
            lastLegOldToNew = oldToNew;
            nativeLegFilteredActive = true;
            lastNativeLegSig = sig;
            lastNativeLegLightning = lightning;

            if (sameList) {
                if (refreshSame || forceResetScroll) {
                    try {
                        if (nativeLegFilteredDP.length == kept.length) {
                            for (var k:int = 0; k < kept.length; k++) {
                                nativeLegFilteredDP[k] = kept[k];
                            }
                        }
                        if (forceResetScroll) {
                            lst["scrollPosition"] = 0;
                            if (sb != null && sb.hasOwnProperty("position")) sb["position"] = 0;
                        }
                        if (lst.hasOwnProperty("invalidateData")) lst["invalidateData"]();
                    } catch (e2:Error) {
                    }
                }
                if (sb != null && kept.length <= 8) {
                    sb.alpha = 0.0;
                }
                return false;
            }

            try {
                nativeLegFilteredDP = makeDataProvider(kept);
                lst["dataProvider"] = nativeLegFilteredDP;
                lst["scrollPosition"] = 0;
                if (lst.hasOwnProperty("invalidateData")) lst["invalidateData"]();
            } catch (e3:Error) {
            }
            if (sb != null) {
                try {
                    if (sb.hasOwnProperty("position")) sb["position"] = 0;
                } catch (se3:Error) {
                }
                sb.visible = true;
                sb.alpha = (kept.length > 8) ? 1.0 : 0.0;
            }
            return true;
        }

        private function onPathBefore(e:Event):void {
            if (isHarvesting || shop == null || inPathSync) return;
            inPathSync = true;
            try {
                restoreSavedPaths();
                if (browseAllActive && !isNativeUnselected()) {
                    exitBrowseAll(false);
                }
                if (browseAllActive) return;

                if (searchActive) {
                    var sel:Object = findCurrentSelection();
                    var matchSel:Boolean = (isInSearchTierLists(clickedResultId) && getCurrentTab() != 2 && sel != null && !sel.isCons && uint(sel.id) == clickedResultId);
                    if (matchSel) {
                        savedRawBasicPath = remapPathByIds("TierBasicData", "TierBasicPath", searchBasicDP);
                        savedRawAdvPath = remapPathByIds("TierAdvData", "TierAdvPath", searchAdvDP);
                        savedRawLegPath = remapPathByIds("TierLegendData", "TierLegendPath", searchLegDP);
                        searchPathDrawnForId = clickedResultId;
                    } else {
                        savedRawBasicPath = clearPathTemp("TierBasicPath");
                        savedRawAdvPath = clearPathTemp("TierAdvPath");
                        savedRawLegPath = clearPathTemp("TierLegendPath");
                        searchPathDrawnForId = 0;
                    }
                    return;
                }

                syncNativeLegendDP(false, false);

                if (nativeLegFilteredActive && lastLegOldToNew != null) {
                    var pathArr:Array = getProp(shop, "TierLegendPath") as Array;
                    if (pathArr != null && pathArr.length > 0) {
                        savedRawLegPath = pathArr.slice();
                        var remapped:Array = [];
                        for (var i:int = 0; i < savedRawLegPath.length; i++) {
                            var key:String = String(int(savedRawLegPath[i]));
                            if (lastLegOldToNew.hasOwnProperty(key)) {
                                remapped.push(uint(lastLegOldToNew[key]));
                            }
                        }
                        pathArr.length = 0;
                        for (var j:int = 0; j < remapped.length; j++) {
                            pathArr.push(remapped[j]);
                        }
                    }
                }
            } catch (err:Error) {
                restoreSavedPaths();
                searchPathDrawnForId = 0;
            }
        }

        private function onPathAfter(e:Event):void {
            try {
                restoreSavedPaths();
                if (shop != null && !isHarvesting) {
                    var p:DisplayObject = getProp(shop, "mcPath") as DisplayObject;
                    if (p != null) {
                        if (browseAllActive) {
                            if (p.visible) p.visible = false;
                        } else if (searchActive) {
                            var want:Boolean = shouldShowSearchPath();
                            if (p.visible != want) p.visible = want;
                        }
                    }
                }
            } catch (err:Error) {
            }
            inPathSync = false;
        }

        private function clearPathTemp(pathProp:String):Array {
            var pathArr:Array = getProp(shop, pathProp) as Array;
            if (pathArr == null || pathArr.length == 0) return null;
            var saved:Array = pathArr.slice();
            pathArr.length = 0;
            return saved;
        }

        private function remapPathByIds(nativeDPProp:String, pathProp:String, searchDP:*):Array {
            var pathArr:Array = getProp(shop, pathProp) as Array;
            if (pathArr == null || pathArr.length == 0) return null;
            var saved:Array = pathArr.slice();
            var idToIdx:Object = {};
            if (searchDP != null) {
                var sLen:int = 0;
                try { sLen = int(searchDP.length); } catch (se:Error) { sLen = 0; }
                for (var si:int = 0; si < sLen; si++) {
                    var sd:Object = null;
                    try { sd = searchDP[si]; } catch (sre:Error) { continue; }
                    if (sd != null && uint(sd.id) != 0) {
                        idToIdx[String(uint(sd.id))] = si;
                    }
                }
            }
            var nativeDP:* = getProp(shop, nativeDPProp);
            var nLen:int = 0;
            if (nativeDP != null) {
                try { nLen = int(nativeDP.length); } catch (ne:Error) { nLen = 0; }
            }
            var remapped:Array = [];
            for (var i:int = 0; i < saved.length; i++) {
                var oi:int = int(saved[i]);
                if (oi < 0 || oi >= nLen) continue;
                var nd:Object = null;
                try { nd = nativeDP[oi]; } catch (nre:Error) { continue; }
                if (nd == null || uint(nd.id) == 0) continue;
                var key:String = String(uint(nd.id));
                if (idToIdx.hasOwnProperty(key)) {
                    remapped.push(uint(idToIdx[key]));
                }
            }
            pathArr.length = 0;
            for (var j:int = 0; j < remapped.length; j++) {
                pathArr.push(remapped[j]);
            }
            return saved;
        }

        private function restoreOnePath(pathProp:String, saved:Array):void {
            if (saved == null || shop == null) return;
            try {
                var pathArr:Array = getProp(shop, pathProp) as Array;
                if (pathArr != null) {
                    pathArr.length = 0;
                    for (var i:int = 0; i < saved.length; i++) {
                        pathArr.push(saved[i]);
                    }
                }
            } catch (err:Error) {
            }
        }

        private function restoreSavedPaths():void {
            restoreOnePath("TierBasicPath", savedRawBasicPath);
            restoreOnePath("TierAdvPath", savedRawAdvPath);
            restoreOnePath("TierLegendPath", savedRawLegPath);
            savedRawBasicPath = null;
            savedRawAdvPath = null;
            savedRawLegPath = null;
        }

        private static function isLightningNameStr(s:String):Boolean {
            if (s == "") return false;
            return s.indexOf("legendary_progress") >= 0 || s.indexOf("legendary_action") >= 0 || s.indexOf("legendary_motivation") >= 0;
        }

        private static function isMotivationNameStr(s:String):Boolean {
            if (s == "") return false;
            return s.indexOf("legendary_motivation") >= 0;
        }

        private function isSellMode():Boolean {
            var btn:DisplayObject = getProp(shop, "mcPurchaseBtn") as DisplayObject;
            return (btn != null && btn.x > 0 && btn.x < 700);
        }

        private function canTransformMotivation():Boolean {
            if (shop == null) return false;
            var owned:Object = {};
            for (var i:int = 0; i < 6; i++) {
                var slot:Object = getProp(shop, "mcInv" + i);
                if (slot == null) continue;
                var sid:String = strProp(slot, "mRollOverId").toLowerCase();
                var ic:Object = getProp(slot, "mcIcon");
                var res:String = ic != null ? strProp(ic, "Resource").toLowerCase() : "";
                var combined:String = sid + " " + res;
                if (combined.indexOf("advanced_energy") >= 0) owned["advanced_energy"] = true;
                if (combined.indexOf("legendary_chaos") >= 0) owned["legendary_chaos"] = true;
                if (combined.indexOf("legendary_potency") >= 0) owned["legendary_potency"] = true;
                if (combined.indexOf("legendary_resonance") >= 0) owned["legendary_resonance"] = true;
                if (combined.indexOf("legendary_progress") >= 0) owned["legendary_progress"] = true;
                if (combined.indexOf("legendary_action") >= 0) owned["legendary_action"] = true;
            }
            if (!owned["advanced_energy"]) return false;
            for (var r:int = 0; r < MOTIVATION_REQ_KEYS.length; r++) {
                if (!owned[MOTIVATION_REQ_KEYS[r]]) return false;
            }
            return true;
        }

        private function enforceLightningShop():void {
            restoreSavedPaths();
            inPathSync = false;
            var lightning:Boolean = isLightningMode();
            var now:int = getTimer();

            if (!lightning && shopQueryCount < 2 && (now - lastShopQueryAt) > 1500) {
                shopQueryCount++;
                lastShopQueryAt = now;
                try {
                    ExternalInterface.call("MaxisChat.EXSendMessageToTeam", "~DQ");
                } catch (qe:Error) {
                }
            }

            if (!searchActive && !browseAllActive && !isHarvesting) {
                var modeChanged:Boolean = (lightning != lastNativeLegLightning);
                var dpChanged:Boolean = syncNativeLegendDP(false, false);
                if (modeChanged || dpChanged) {
                    try {
                        shop["UpdatePathDisplay"](getProp(shop, "mCurrentTier"));
                    } catch (upe:Error) {
                    }
                }
            }

            var motUnlocked:Boolean = lightning && canTransformMotivation();

            if (lightning && !motUnlocked) {
                patchMotivationDataProvider();
            }

            walkFilter(shop, lightning, motUnlocked, 0);

            if (!lightning) {
                if (motNoticeBox != null) motNoticeBox.visible = false;
                return;
            }

            if (motUnlocked) {
                if (motNoticeBox != null) motNoticeBox.visible = false;
                if (now - lastMotTransformAt > 1500) {
                    if (!harvestDone) harvestAllItemsOnce();
                    var motLive:Object = liveByAsset["legendary_motivation.item"];
                    if (motLive != null && uint(motLive.id) != 0) {
                        lastMotTransformAt = now;
                        try {
                            ExternalInterface.call("MaxisItemShop.OnItemClicked", uint(motLive.id));
                            ExternalInterface.call("MaxisItemShop.OnBuySellClicked");
                        } catch (err:Error) {
                        }
                    }
                }
                return;
            }

            updateMotivationSelectionUI(lightning);
            patchMotivationHoverTooltip();
        }

        private function patchMotivationDataProvider():void {
            var dp:* = getProp(shop, "TierLegendData");
            if (dp == null) return;
            var len:int = 0;
            try {
                len = int(dp.length);
            } catch (e:Error) {
                return;
            }
            for (var i:int = 0; i < len; i++) {
                var d:Object = null;
                try {
                    d = dp[i];
                } catch (re:Error) {
                    continue;
                }
                if (d == null) continue;
                var aid:String = d.assetID != null ? String(d.assetID).toLowerCase() : "";
                var ic:String = d.icon != null ? String(d.icon).toLowerCase() : "";
                if (aid.indexOf("legendary_motivation") >= 0 || ic.indexOf("legendary_motivation") >= 0) {
                    if (d.costTxt != MOT_COST_HTML || uint(d.glowColor) != GLOW_UNAFFORDABLE) {
                        d.costTxt = MOT_COST_HTML;
                        d.glowColor = GLOW_UNAFFORDABLE;
                        if (!searchActive && !browseAllActive) {
                            var lst3:Object = getProp(shop, "mcTier3List");
                            if (lst3 != null && lst3.hasOwnProperty("invalidateData")) {
                                try {
                                    lst3["invalidateData"]();
                                } catch (ie:Error) {
                                }
                            }
                        }
                    }
                    break;
                }
            }
        }

        private function updateMotivationSelectionUI(lightning:Boolean):void {
            if (shop == null) return;
            var selling:Boolean = isSellMode();
            var pt:DisplayObject = getProp(shop, "mcPurchaseTarget") as DisplayObject;
            var ptIsMot:Boolean = (pt != null && pt.visible && isMotivationObj(pt));
            var selIcon:Object = getProp(shop, "mcSelIcon");
            var selIsMot:Boolean = (selIcon != null && strProp(selIcon, "Resource").toLowerCase().indexOf("legendary_motivation") >= 0);

            var motMatch:Boolean = (ptIsMot || (selIsMot && pt != null && pt.visible));
            var motSelectedForBuy:Boolean = lightning && !canTransformMotivation() && !selling && motMatch;
            var motSelectedForSell:Boolean = selling && motMatch;

            if (motSelectedForBuy || motSelectedForSell) {
                setChildVis("mcItemBase", false);
                setChildVis("mcCoins", false);
                setChildVis("mcCostTxt", false);
                setChildVis("mcUpgradeLink", false);
                setChildVis("mcPurchaseBtn", false);
                setChildVis("mcWarnIcon", false);
                setChildVis("mcWarningText", false);
                if (pt != null) pt.visible = true;
                if (motLeftNote != null) motLeftNote.visible = motSelectedForBuy;
                if (motRightNote != null) motRightNote.text = motSelectedForSell ? MOT_SELL_LABEL : MOT_COST_LABEL;
                if (motNoticeBox != null) motNoticeBox.visible = true;
            } else {
                if (motNoticeBox != null) motNoticeBox.visible = false;
            }
        }

        private function setChildVis(propName:String, vis:Boolean):void {
            var d:DisplayObject = getProp(shop, propName) as DisplayObject;
            if (d != null && d.visible != vis) {
                d.visible = vis;
            }
        }

        private function patchMotivationHoverTooltip():void {
            if (stageRef == null) return;
            scanTipContainer(stageRef, 0);
        }

        private function scanTipContainer(container:DisplayObjectContainer, depth:int):void {
            if (container == null || depth > 2) return;
            var n:int = container.numChildren;
            for (var i:int = 0; i < n; i++) {
                var ch:DisplayObject = container.getChildAt(i);
                if (ch == null || !ch.visible || ch == searchRoot) continue;
                try {
                    if (ch.hasOwnProperty("data") && ch.hasOwnProperty("applyData")) {
                        var td:Object = ch["data"];
                        if (td != null && td.leftLines is Array && td.rightLines is Array && td.leftLines.length > 1) {
                            var title:String = stripHtml(String(td.leftLines[0])).toLowerCase();
                            if (title == "motivation") {
                                var l1:String = td.leftLines[1] != null ? String(td.leftLines[1]) : "";
                                var l1Low:String = stripHtml(l1).toLowerCase();
                                if (l1 != "") {
                                    if (l1Low.indexOf("sell") >= 0 || l1Low.indexOf("refund") >= 0) {
                                        td.leftLines[1] = MOT_SELL_HTML;
                                        ch["applyData"](td);
                                    } else if (l1Low.indexOf("priceless") < 0 && l1Low.indexOf("cannot be sold") < 0) {
                                        td.leftLines[1] = MOT_COST_HTML;
                                        ch["applyData"](td);
                                    }
                                }
                            }
                        }
                    }
                } catch (e:Error) {
                }
                if (ch is DisplayObjectContainer && ch != shop) {
                    scanTipContainer(DisplayObjectContainer(ch), depth + 1);
                }
            }
        }

        private function walkFilter(container:DisplayObjectContainer, lightning:Boolean, motUnlocked:Boolean, depth:int):void {
            if (container == null || depth > 8) return;
            var n:int = container.numChildren;
            for (var i:int = 0; i < n; i++) {
                // this runs every frame while the shop is open: texts and shapes (most of it) hold no item
                var ch:DisplayObjectContainer = container.getChildAt(i) as DisplayObjectContainer;
                if (ch == null || ch == searchRoot) continue;

                if (ch.hasOwnProperty("mAssetId")) {
                    // Never touch mouseEnabled/mouseChildren on recycled CLIK ItemShopRenderers:
                    // CLIK's UIComponent.enabled caches _disabled and won't restore mouseEnabled=true
                    // when a renderer slot is reused for another Tier 2's Legendary items.
                    if (strProp(ch, "mAssetId") == "") continue;
                    if (!lightning && isLightningExclusiveObj(ch)) {
                        if (ch.visible) ch.visible = false;
                        continue;
                    }
                    var costField:TextField = getProp(ch, "mcCost") as TextField;
                    if (costField != null && lightning && !motUnlocked && isMotivationObj(ch)) {
                        if (costField.text != MOT_COST_LABEL) {
                            costField.htmlText = MOT_COST_HTML;
                        }
                    }
                    continue;
                }

                if ((ch.hasOwnProperty("mRollOverId") || getProp(ch, "mcIcon") != null) &&
                        String(ch.name).indexOf("mcInv") != 0 && String(ch.name).indexOf("mcCons") != 0 && isLightningExclusiveObj(ch)) {
                    if (!lightning) {
                        if (ch.visible) ch.visible = false;
                        continue;
                    } else {
                        if (!ch.visible) ch.visible = true;
                    }
                }

                walkFilter(ch, lightning, motUnlocked, depth + 1);
            }
        }

        // =========================================================================
        // Mouse capture (search interaction, browse-all click, Lightning guard, Pings)
        // =========================================================================
        private function onMouseSuppress(e:MouseEvent):void {
            if (e.type == MouseEvent.MOUSE_UP) {
                pendingSearchClick = false;
            }
            if (getTimer() <= suppressUntil) {
                e.stopImmediatePropagation();
                e.preventDefault();
            }
        }

        private function isInsideSearchUI(target:DisplayObject):Boolean {
            var cur:DisplayObject = target;
            while (cur != null) {
                if (cur == searchRoot) return true;
                cur = cur.parent;
            }
            return false;
        }

        private function isTargetOnShopMotivation(target:DisplayObject):Boolean {
            var cur:DisplayObject = target;
            var depth:int = 0;
            while (cur != null && cur != shop && depth < 12) {
                var nm:String = cur.name != null ? String(cur.name) : "";
                if (nm.indexOf("mcInv") == 0 || nm.indexOf("mcCons") == 0) return false;
                if (isMotivationObj(cur)) return true;
                cur = cur.parent;
                depth++;
            }
            return false;
        }

        private function isTargetOnInvMotivation(target:DisplayObject):Boolean {
            var cur:DisplayObject = target;
            var depth:int = 0;
            while (cur != null && cur != shop && depth < 12) {
                var nm:String = cur.name != null ? String(cur.name) : "";
                if (nm.indexOf("mcInv") == 0) {
                    return isMotivationObj(cur);
                }
                cur = cur.parent;
                depth++;
            }
            return false;
        }

        private function findShopRendererAncestor(target:DisplayObject):Object {
            var cur:DisplayObject = target;
            var depth:int = 0;
            while (cur != null && cur != shop && depth < 12) {
                var nm:String = cur.name != null ? String(cur.name) : "";
                if (nm.indexOf("mcInv") == 0 || nm.indexOf("mcCons") == 0) return null;
                if (cur.hasOwnProperty("mId") && cur.hasOwnProperty("mAssetId")) {
                    var mid:uint = uint(cur["mId"]);
                    if (mid != 0) return cur;
                }
                cur = cur.parent;
                depth++;
            }
            return null;
        }

        private function onMouseDown(e:MouseEvent):void {
            if (shop == null || !shop.visible || stageRef == null) return;

            var tgt:DisplayObject = e.target as DisplayObject;
            var isRight:Boolean = (e.hasOwnProperty("buttonIdx") && e["buttonIdx"] == 1);

            if (!isInsideSearchUI(tgt)) {
                if (stageRef.focus == searchTf) {
                    stageRef.focus = null;
                }
                if (searchActive) {
                    var c:DisplayObject = tgt;
                    while (c != null && c != shop) {
                        if (c.name == "mcFilterContainer") {
                            clearSearch(true, false);
                            break;
                        }
                        c = c.parent;
                    }
                    if (searchActive && !e.ctrlKey && !e.altKey) {
                        var ren:Object = findShopRendererAncestor(tgt);
                        if (ren != null) {
                            userClickedResult = true;
                            clickedResultId = uint(ren["mId"]);
                            searchPathDrawnForId = 0;
                            if (!isRight) pendingSearchClick = true;
                            syncSelectedHighlight();
                        }
                    }
                } else if (browseAllActive && !e.ctrlKey && !e.altKey && !isRight) {
                    // Remember Click 1 position so a fast double-click still buys even after tree expands
                    var bRen:Object = findShopRendererAncestor(tgt);
                    if (bRen != null && !isMotivationObj(bRen)) {
                        lastBrowseClickId = uint(bRen["mId"]);
                        lastBrowseClickAt = getTimer();
                        lastBrowseClickX = e.stageX;
                        lastBrowseClickY = e.stageY;
                    }
                } else if (!searchActive && !browseAllActive && !e.ctrlKey && !e.altKey && !isRight && lastBrowseClickId != 0) {
                    // Carry through Click 2 of a fast double-click that started in browse-all mode
                    var dt:int = getTimer() - lastBrowseClickAt;
                    if (dt < 380 && Math.abs(e.stageX - lastBrowseClickX) < 14 && Math.abs(e.stageY - lastBrowseClickY) < 14) {
                        var oor:DisplayObject = getProp(shop, "mcOOR") as DisplayObject;
                        if (oor == null || !oor.visible) {
                            try {
                                ExternalInterface.call("MaxisItemShop.OnBuySellClicked");
                            } catch (be:Error) {
                            }
                            lastBrowseClickId = 0;
                            suppressUntil = getTimer() + 200;
                            e.stopImmediatePropagation();
                            e.preventDefault();
                            return;
                        }
                    }
                    lastBrowseClickId = 0;
                }
            } else {
                return;
            }

            // Guard Motivation shop tiles (when locked) and owned inventory Motivation (cannot be sold)
            // against right-click and double-click buy/sell
            if ((isTargetOnShopMotivation(tgt) && !canTransformMotivation()) || isTargetOnInvMotivation(tgt)) {
                if (isRight) {
                    suppressUntil = getTimer() + 250;
                    e.stopImmediatePropagation();
                    e.preventDefault();
                    return;
                }
                var nowMs:int = getTimer();
                if (!e.ctrlKey && !e.altKey) {
                    if (nowMs - lastMotClickAt < 500) {
                        suppressUntil = nowMs + 200;
                        e.stopImmediatePropagation();
                        e.preventDefault();
                        return;
                    }
                    lastMotClickAt = nowMs;
                }
            }

            if (isBlockedDirectPurchase(tgt)) {
                suppressUntil = getTimer() + 250;
                e.stopImmediatePropagation();
                e.preventDefault();
                return;
            }

            if (e.hasOwnProperty("buttonIdx") && e["buttonIdx"] != 0) return;

            var modHeld:Boolean = e.ctrlKey || e.altKey;
            if (!modHeld) return;

            var bus:DisplayObject = stageRef.getChildByName("__dgPingBus");
            if (bus != null && bus.hasOwnProperty("hudOwnsShop") && bus["hudOwnsShop"] === true) {
                return;
            }

            var sx:Number = e.stageX;
            var sy:Number = e.stageY;
            var handled:Boolean = handleClick(tgt, sx, sy);
            if (handled) {
                suppressUntil = getTimer() + 350;
                e.stopImmediatePropagation();
                e.preventDefault();
            }
        }

        private function isBlockedDirectPurchase(target:DisplayObject):Boolean {
            if (target == null || shop == null) return false;
            var lightning:Boolean = isLightningMode();
            var selling:Boolean = isSellMode();
            var pt:Object = getProp(shop, "mcPurchaseTarget");
            var ptId:String = pt != null ? strProp(pt, "mRollOverId").toLowerCase() : "";
            var ptIsMot:Boolean = (pt != null && isMotivationObj(pt));

            var cur:DisplayObject = target;
            var depth:int = 0;
            while (cur != null && cur != shop && depth < 12) {
                var nm:String = cur.name != null ? String(cur.name) : "";
                if (nm == "mcBuySellBtn" || nm == "mcPurchaseBtn" || nm == "btnBuy" || nm == "btnPurchase") {
                    if (!selling) {
                        if (isLightningNameStr(ptId) && !lightning) return true;
                        if ((ptIsMot || isMotivationNameStr(ptId)) && !canTransformMotivation()) return true;
                    } else {
                        if (ptIsMot || isMotivationNameStr(ptId)) return true;
                    }
                }
                if (nm.indexOf("mcInv") != 0 && nm.indexOf("mcCons") != 0 && isLightningExclusiveObj(cur) && !lightning) return true;
                cur = cur.parent;
                depth++;
            }
            return false;
        }

        private function handleClick(target:DisplayObject, sx:Number, sy:Number):Boolean {
            var cur:DisplayObject = target;
            var depth:int = 0;
            while (cur != null && cur != shop && depth < 20) {
                if (cur.hasOwnProperty("mAssetId")) {
                    var aId:String = strProp(cur, "mAssetId");
                    if (aId != "") {
                        if (isMotivationNameStr(aId.toLowerCase()) && !canTransformMotivation()) {
                            return true;
                        }
                        var itName:String = getItemName(aId);
                        var cost:int = parseDigits(textOf(getProp(cur, "mcCost")));
                        if (cost <= 0) cost = getItemPrice(aId);
                        return sendShopPing(itName, cost);
                    }
                }
                if (cur.hasOwnProperty("mRollOverId")) {
                    var rId:String = strProp(cur, "mRollOverId");
                    if (rId != "") {
                        var rn:String = cur.name != null ? String(cur.name) : "";
                        if (rn.indexOf("mcInv") == 0 || rn.indexOf("mcCons") == 0) {
                            return sendRawPing("IT", getItemName(rId), "", "NONE");
                        }
                        if (isMotivationNameStr(rId.toLowerCase()) && !canTransformMotivation()) {
                            return true;
                        }
                        var pName:String = getItemName(rId);
                        var pCost:int = getItemPrice(rId);
                        return sendShopPing(pName, pCost);
                    }
                }
                cur = cur.parent;
                depth++;
            }

            var rec:DisplayObjectContainer = getProp(shop, "mcRecItems") as DisplayObjectContainer;
            if (rec != null && rec.visible && hitRectPad(rec, sx, sy, 2)) {
                for (var ri:int = 0; ri < 20; ri++) {
                    var rBtn:Object = getProp(rec, "mcItem" + ri);
                    if (rBtn is DisplayObject && DisplayObject(rBtn).visible && hitRectPad(DisplayObject(rBtn), sx, sy, 0)) {
                        var recId:String = strProp(rBtn, "mRollOverId");
                        if (recId != "") {
                            return sendShopPing(getItemName(recId), getItemPrice(recId));
                        }
                    }
                }
            }

            var avail:DisplayObject = getProp(shop, "mcAvailGold") as DisplayObject;
            var hitShopVim:Boolean = (avail != null && hitRectPad(avail, sx, sy, 6));
            if (!hitShopVim && shop != null && shop.stage != null) {
                var vimContainer:DisplayObject = (avail != null && avail.parent != null) ? avail.parent : shop;
                var lp:Point = vimContainer.globalToLocal(new Point(sx, sy));
                if (lp.x >= 802 && lp.x <= 964 && lp.y >= 576 && lp.y <= 612) {
                    hitShopVim = true;
                }
            }
            if (hitShopVim) {
                var sv:int = parseDigits(stripHtml(textOf(avail)));
                if (sv >= 0) {
                    return sendRawPing("VM", fmtNum(sv), "", "");
                }
            }

            var pt:DisplayObject = getProp(shop, "mcPurchaseTarget") as DisplayObject;
            if (pt != null && pt.visible && hitRectPad(pt, sx, sy, 2)) {
                var ptId:String = strProp(pt, "mRollOverId");
                if (ptId != "") {
                    if (isMotivationNameStr(ptId.toLowerCase()) && !canTransformMotivation()) {
                        return true;
                    }
                    var cTxt:int = parseDigits(stripHtml(textOf(getProp(shop, "mcCostTxt"))));
                    if (cTxt <= 0) cTxt = getItemPrice(ptId);
                    return sendShopPing(getItemName(ptId), cTxt);
                }
            }

            var customHit:Object = findHitAsset(shop, sx, sy, 8);
            if (customHit != null) {
                var caId:String = strProp(customHit, "mAssetId");
                if (caId != "") {
                    if (isMotivationNameStr(caId.toLowerCase()) && !canTransformMotivation()) {
                        return true;
                    }
                    var caCost:int = parseDigits(stripHtml(textOf(getProp(customHit, "mcCost"))));
                    if (caCost <= 0) caCost = getItemPrice(caId);
                    return sendShopPing(getItemName(caId), caCost);
                }
                var crId:String = strProp(customHit, "mRollOverId");
                if (crId != "") {
                    var crn:String = customHit.name != null ? String(customHit.name) : "";
                    if (crn.indexOf("mcInv") == 0 || crn.indexOf("mcCons") == 0) {
                        return sendRawPing("IT", getItemName(crId), "", "NONE");
                    }
                    if (isMotivationNameStr(crId.toLowerCase()) && !canTransformMotivation()) {
                        return true;
                    }
                    return sendShopPing(getItemName(crId), getItemPrice(crId));
                }
            }

            // Right-side Current Selection panel (mcSelIcon + mcSelToolTip below "Current selection")
            var selIcon:DisplayObject = getProp(shop, "mcSelIcon") as DisplayObject;
            var selTip:DisplayObject = getProp(shop, "mcSelToolTip") as DisplayObject;
            var selShown:Boolean = (selIcon != null && selIcon.visible && selIcon.x < 3000) ||
                (selTip != null && selTip.visible && selTip.x < 3000);
            if (selShown) {
                var hitSel:Boolean = (selIcon != null && selIcon.visible && selIcon.x < 3000 && hitRectPad(selIcon, sx, sy, 4)) ||
                    (selTip != null && selTip.visible && selTip.x < 3000 && hitRectPad(selTip, sx, sy, 4));
                if (!hitSel && shop != null) {
                    var slp:Point = shop.globalToLocal(new Point(sx, sy));
                    if (slp.x >= 756 && slp.x <= 1010 && slp.y >= 146 && slp.y <= 574) {
                        hitSel = true;
                    }
                }
                if (hitSel) {
                    var shopBus:Object = shop.getChildByName("__dgShopBus");
                    var selAid:String = (shopBus != null && shopBus.hasOwnProperty("selAsset") && shopBus["selAsset"] != null) ? String(shopBus["selAsset"]) : "";
                    if (selAid == "" && pt != null) {
                        selAid = strProp(pt, "mRollOverId");
                    }
                    if (selAid == "" && selIcon != null) {
                        var sRes:String = strProp(selIcon, "Resource");
                        if (sRes != "") {
                            var sSl:int = Math.max(sRes.lastIndexOf("/"), sRes.lastIndexOf("\\"));
                            var sBase:String = sSl >= 0 ? sRes.substr(sSl + 1) : sRes;
                            var sDot:int = sBase.indexOf(".");
                            if (sDot > 0) sBase = sBase.substr(0, sDot);
                            if (sBase != "") selAid = sBase + ".Item";
                        }
                    }
                    if (selAid != "") {
                        if (shopBus != null && shopBus.hasOwnProperty("inSell") && shopBus["inSell"] === true) {
                            return sendRawPing("IT", getItemName(selAid), "", "NONE");
                        }
                        if (isMotivationNameStr(selAid.toLowerCase()) && !canTransformMotivation()) {
                            return true;
                        }
                        return sendShopPing(getItemName(selAid), getItemPrice(selAid));
                    }
                }
            }
            return false;
        }

        private function findHitAsset(root:DisplayObjectContainer, sx:Number, sy:Number, maxDepth:int):Object {
            if (root == null || maxDepth < 0) return null;
            var n:int = root.numChildren;
            for (var i:int = n - 1; i >= 0; i--) {
                var ch:DisplayObject = root.getChildAt(i);
                if (ch == null || !ch.visible || ch.x > 3000) continue;
                if (ch.hasOwnProperty("mAssetId") && hitRectPad(ch, sx, sy, 0)) {
                    if (strProp(ch, "mAssetId") != "") return ch;
                }
                if (ch.hasOwnProperty("mRollOverId") && hitRectPad(ch, sx, sy, 0)) {
                    if (strProp(ch, "mRollOverId") != "") return ch;
                }
                if (ch is DisplayObjectContainer && maxDepth > 0) {
                    var found:Object = findHitAsset(DisplayObjectContainer(ch), sx, sy, maxDepth - 1);
                    if (found != null) return found;
                }
            }
            return null;
        }

        private function sendShopPing(itemName:String, cost:int):Boolean {
            if (itemName == "") return false;
            var curVim:int = parseDigits(stripHtml(textOf(getProp(shop, "mcAvailGold"))));
            if (curVim < 0) curVim = 0;
            var need:int = cost > curVim ? (cost - curVim) : 0;
            return sendRawPing("SH", itemName, String(need), "");
        }

        private function sendRawPing(kind:String, a1:String, a2:String, a3:String):Boolean {
            var now:int = getTimer();
            if (now < spamLockUntil) return true;
            var fresh:Array = [];
            for (var i:int = 0; i < pingTimes.length; i++) {
                if (now - int(pingTimes[i]) < SPAM_WINDOW_MS) fresh.push(pingTimes[i]);
            }
            pingTimes = fresh;
            if (pingTimes.length >= SPAM_BURST) {
                spamLockUntil = now + SPAM_LOCK_MS;
                return true;
            }
            pingTimes.push(now);

            var wire:String = "~DP|" + clean(kind) + "||" + clean(a1) + "|" + clean(a2) + "|" + clean(a3);
            try {
                ExternalInterface.call("MaxisChat.EXSendMessageToTeam", wire);
            } catch (e:Error) {
            }
            return true;
        }

        private function getItemName(id:String):String {
            if (id == "") return "";
            if (itemNameCache.hasOwnProperty(id)) return itemNameCache[id];
            var out:String = "";
            var key:String = (id.indexOf(".Item") >= 0) ? id : (id + ".Item");
            try {
                var nc:Object = ExternalInterface.call("Global.GetItemNameColor", key);
                if (nc != null && nc.name != null && String(nc.name) != "") {
                    out = stripHtml(String(nc.name));
                }
            } catch (e:Error) {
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

        private function getItemPriceInfo(id:String, fallbackCost:int, curVim:int):Object {
            var price:int = fallbackCost;
            var canAfford:Boolean = (curVim < 0 || curVim >= price);
            if (id != "") {
                var key:String = (id.indexOf(".Item") >= 0) ? id : (id + ".Item");
                try {
                    var p:* = ExternalInterface.call("Global.GetItemPurchasePrice", key);
                    if (p != null) {
                        var rawStr:String = String(p);
                        var n:int = parseDigits(stripHtml(rawStr));
                        if (n >= 0) {
                            price = n;
                            if (rawStr.indexOf("#DD0000") >= 0 || rawStr.indexOf("#dd0000") >= 0) {
                                canAfford = false;
                            } else if (rawStr.indexOf("#FFCC00") >= 0 || rawStr.indexOf("#ffcc00") >= 0) {
                                canAfford = true;
                            } else {
                                canAfford = (curVim < 0 || curVim >= price);
                            }
                        }
                    }
                } catch (e:Error) {
                }
            }
            return {price: price, canAfford: canAfford};
        }

        private function getItemPrice(id:String):int {
            return int(getItemPriceInfo(id, 0, -1).price);
        }

        private static function makeFmt(sz:int, col:uint, align:String):TextFormat {
            var tf:TextFormat = new TextFormat("$Body", sz, col, false);
            tf.align = align;
            return tf;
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

        private static function textOf(obj:Object):String {
            if (obj == null) return "";
            if (obj is TextField) return TextField(obj).text;
            try {
                if (obj.hasOwnProperty("text") && obj["text"] != null) return String(obj["text"]);
            } catch (e:Error) {
            }
            return "";
        }

        private static function trimStr(s:String):String {
            if (s == null || s == "") return "";
            var a:int = 0, b:int = s.length;
            while (a < b && s.charCodeAt(a) <= 32) a++;
            while (b > a && s.charCodeAt(b - 1) <= 32) b--;
            return s.substring(a, b);
        }

        private static function splitWords(s:String):Array {
            var out:Array = [];
            var cur:String = "";
            for (var i:int = 0; i < s.length; i++) {
                if (s.charCodeAt(i) <= 32) {
                    if (cur.length > 0) { out.push(cur); cur = ""; }
                } else {
                    cur += s.charAt(i);
                }
            }
            if (cur.length > 0) out.push(cur);
            return out;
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
            return trimStr(out);
        }

        private static function parseDigits(s:String):int {
            if (s == null || s == "") return -1;
            var d:String = "";
            for (var i:int = 0; i < s.length; i++) {
                var c:int = s.charCodeAt(i);
                if (c >= 48 && c <= 57) d += s.charAt(i);
                else if (d.length > 0 && c != 44 && c != 32) break;
            }
            return d.length > 0 ? parseInt(d, 10) : -1;
        }

        private static function clean(s:String):String {
            if (s == null || s == "") return "";
            var out:String = "";
            for (var i:int = 0; i < s.length; i++) {
                var ch:String = s.charAt(i);
                if (ch == "|" || ch == "<" || ch == ">" || ch == "\r" || ch == "\n") out += " ";
                else out += ch;
            }
            return out;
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

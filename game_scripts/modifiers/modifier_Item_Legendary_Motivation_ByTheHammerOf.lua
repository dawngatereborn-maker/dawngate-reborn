modifier_Item_Legendary_Motivation_ByTheHammerOf = nAbility.create()
modifier_Item_Legendary_Motivation_ByTheHammerOf.activationType = nActivationType.Unique
modifier_Item_Legendary_Motivation_ByTheHammerOf.duration = { 0 }
modifier_Item_Legendary_Motivation_ByTheHammerOf.deactivationType = nDeactivationType.OnAgentDestroyed
modifier_Item_Legendary_Motivation_ByTheHammerOf.localizedGroup = nUtil.SPID("ItemModifiers")
modifier_Item_Legendary_Motivation_ByTheHammerOf.localizedName = nUtil.ToGUID("0x0ef94e1a")
modifier_Item_Legendary_Motivation_ByTheHammerOf.localizedDescription = nUtil.ToGUID("0x0ef94e1b")

nAbility.RegisterAbility("modifier_Item_Legendary_Motivation_ByTheHammerOf")

modifier_Item_Legendary_Motivation_ByTheHammerOf[nAbilityFns.Tick] = function(myTable)
    nThread.WaitForever()
end

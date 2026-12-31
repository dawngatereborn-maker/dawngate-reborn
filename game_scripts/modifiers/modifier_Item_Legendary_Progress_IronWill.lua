modifier_Item_Legendary_Progress_IronWill = nAbility.create()
modifier_Item_Legendary_Progress_IronWill.activationType = nActivationType.Unique
modifier_Item_Legendary_Progress_IronWill.duration = { 0 }
modifier_Item_Legendary_Progress_IronWill.deactivationType = nDeactivationType.OnAgentDestroyed
modifier_Item_Legendary_Progress_IronWill.localizedGroup = nUtil.SPID("ItemModifiers")
modifier_Item_Legendary_Progress_IronWill.localizedName = nUtil.ToGUID("0x0ef94e15")
modifier_Item_Legendary_Progress_IronWill.localizedDescription = nUtil.ToGUID("0x0ef94e16")
modifier_Item_Legendary_Progress_IronWill.stackMod = nUtil.SPID("modifier_Item_Legendary_Progress_IronWill_Stacks")

nAbility.RegisterAbility("modifier_Item_Legendary_Progress_IronWill")

modifier_Item_Legendary_Progress_IronWill[nAbilityFns.Tick] = function(myTable)
    nThread.WaitForever()
end

modifier_Item_Legendary_Progress_IronWill[nAbilityFns.OnTookDamage] = function(myTable)
    local self = modifier_Item_Legendary_Progress_IronWill
    if nAbility.CheckDescriptors_AnyMatch(nDescriptors.IsMagicalDamage, myTable.tookDamageDescriptors) then
        nModifier.RequestModifier(myTable.myObjectID, myTable.myObjectID, self.stackMod, myTable.snapshot, 1, kZeroVector, nil)
    end
    return true
end

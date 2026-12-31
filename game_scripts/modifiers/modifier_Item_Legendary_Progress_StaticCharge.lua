modifier_Item_Legendary_Progress_StaticCharge = nAbility.create()
modifier_Item_Legendary_Progress_StaticCharge.activationType = nActivationType.Stacks
modifier_Item_Legendary_Progress_StaticCharge.maxStackCount = 4
modifier_Item_Legendary_Progress_StaticCharge.duration = { 0 }
modifier_Item_Legendary_Progress_StaticCharge.deactivationType = nBit.Or(nDeactivationType.OnAgentDeath, nDeactivationType.OnAgentDestroyed)
modifier_Item_Legendary_Progress_StaticCharge.descriptors = nDescriptors.IsBuff
modifier_Item_Legendary_Progress_StaticCharge.icon = "UI/Icons/ShopIcons/textures/Legendary_Progress.dds"
modifier_Item_Legendary_Progress_StaticCharge.localizedGroup = nUtil.SPID("ItemModifiers")
modifier_Item_Legendary_Progress_StaticCharge.localizedName = nUtil.ToGUID("0x0ef94e13")
modifier_Item_Legendary_Progress_StaticCharge.localizedDescription = nUtil.ToGUID("0x0ef94e14")

nAbility.RegisterAbility("modifier_Item_Legendary_Progress_StaticCharge")

modifier_Item_Legendary_Progress_StaticCharge[nAbilityFns.Tick] = function(myTable)
    nThread.WaitForever()
end

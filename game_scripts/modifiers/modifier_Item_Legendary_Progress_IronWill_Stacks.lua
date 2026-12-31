modifier_Item_Legendary_Progress_IronWill_Stacks = nAbility.create()
modifier_Item_Legendary_Progress_IronWill_Stacks.activationType = nActivationType.Multiple
modifier_Item_Legendary_Progress_IronWill_Stacks.maxStackCount = 5
modifier_Item_Legendary_Progress_IronWill_Stacks.duration = { 5.0 }
modifier_Item_Legendary_Progress_IronWill_Stacks.deactivationType = nBit.Or(nDeactivationType.OnDuration, nDeactivationType.OnAgentDeath)
modifier_Item_Legendary_Progress_IronWill_Stacks.descriptors = nDescriptors.IsBuff
modifier_Item_Legendary_Progress_IronWill_Stacks.icon = "UI/Icons/ShopIcons/textures/Legendary_Progress.dds"
modifier_Item_Legendary_Progress_IronWill_Stacks.localizedGroup = nUtil.SPID("ItemModifiers")
modifier_Item_Legendary_Progress_IronWill_Stacks.localizedName = nUtil.ToGUID("0x0ef94e15")
modifier_Item_Legendary_Progress_IronWill_Stacks.localizedDescription = nUtil.ToGUID("0x0ef94e17")

nAbility.RegisterAbility("modifier_Item_Legendary_Progress_IronWill_Stacks")

modifier_Item_Legendary_Progress_IronWill_Stacks[nAbilityFns.Tick] = function(myTable)
    nAttribute.AddAttributeModifier(myTable.myObjectID, nAttributeType.MagicalDamageReduction, 4.0, nAttributeOp.kAdd)
    nThread.WaitForever()
end

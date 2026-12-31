modifier_Artist_E_Charges = nAbility.create()
modifier_Artist_E_Charges.activationType = nActivationType.Stacks
modifier_Artist_E_Charges.maxStackCount = 2.0
modifier_Artist_E_Charges.duration = { 0.0 }
modifier_Artist_E_Charges.deactivationType = nBit.Or(nDeactivationType.OnDuration, nDeactivationType.OnAgentDestroyed)
modifier_Artist_E_Charges.descriptors = nDescriptors.IsBuff
modifier_Artist_E_Charges.icon = "Heroes/Artist/shared/ui/textures/artistMaster_e_active_full.dds"
modifier_Artist_E_Charges.localizedGroup = nUtil.SPID("Artist")
modifier_Artist_E_Charges.localizedName = nUtil.ToGUID("0x0e7821e4")
modifier_Artist_E_Charges.localizedDescription = nUtil.ToGUID("0x0e7821e5")

nAbility.RegisterAbility("modifier_Artist_E_Charges")

modifier_Artist_E_Charges[nAbilityFns.Tick] = function(myTable)
    nThread.WaitForever()
end

modifier_Artist_E_Charges[nAbilityFns.OnStackModifier] = function(myTable)
    nModifier.IncrementStackCount(kObjIDNone)
    return true
end

modifier_Artist_E_Charges[nAbilityFns.OnUnStackModifier] = function(myTable)
    nModifier.DecrementStackCount(kObjIDNone)
    return true
end

modifier_Artist_E_Weaken = nAbility.create()
modifier_Artist_E_Weaken.activationType = nActivationType.Unique
modifier_Artist_E_Weaken.duration = { 1.0 }
modifier_Artist_E_Weaken.descriptors = nDescriptors.IsDebuff
modifier_Artist_E_Weaken.localizedGroup = nUtil.SPID("Artist")
modifier_Artist_E_Weaken.localizedName = nUtil.ToGUID("0x0e7821e8")
modifier_Artist_E_Weaken.localizedDescription = nUtil.ToGUID("0x0e7821e9")
modifier_Artist_E_Weaken.icon = "Heroes/Artist/shared/ui/textures/artistMaster_e_active_full.dds"
modifier_Artist_E_Weaken.deactivationType = nBit.Or(nDeactivationType.OnDuration, nDeactivationType.OnAgentDeath, nDeactivationType.OnAgentDestroyed)
modifier_Artist_E_Weaken.damageReduction = { 0.08, 0.11, 0.14, 0.17, 0.20 }
modifier_Artist_E_Weaken.baseDuration = 1.0
modifier_Artist_E_Weaken.durationCoefficient = 0.0025

nAbility.RegisterAbility("modifier_Artist_E_Weaken")

modifier_Artist_E_Weaken[nAbilityFns.GetDuration] = function(myTable)
    local M = modifier_Artist_E_Weaken
    local pwr = nAttribute.GetAttributeValue(myTable.myCasterID, nAttributeType.Power) or 0.0
    return M.baseDuration + pwr * M.durationCoefficient
end

modifier_Artist_E_Weaken[nAbilityFns.TranslateToken] = function(myTable)
    local M = modifier_Artist_E_Weaken
    if myTable.token == "damageReduction" then
        return (nAbility.GetRankedValue(M.damageReduction, myTable.rank) or 0.08) * 100.0
    end
    return 0.0
end

modifier_Artist_E_Weaken[nAbilityFns.Tick] = function(myTable)
    nThread.WaitForever()
end

modifier_Artist_E_Weaken[nAbilityFns.ModifyDamageOutgoing] = function(myTable)
    local M = modifier_Artist_E_Weaken
    local red = nAbility.GetRankedValue(M.damageReduction, myTable.rank) or 0.08
    myTable.modifyDamage = myTable.modifyDamage * (1.0 - red)
    return myTable.modifyDamage
end

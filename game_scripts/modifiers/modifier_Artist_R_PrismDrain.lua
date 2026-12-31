modifier_Artist_R_PrismDrain = nAbility.create()
modifier_Artist_R_PrismDrain.duration = { 0.0 }
modifier_Artist_R_PrismDrain.activationType = nActivationType.Unique
modifier_Artist_R_PrismDrain.icon = "Heroes/Artist/shared/ui/textures/artistMaster_r_active_full.dds"
modifier_Artist_R_PrismDrain.localizedGroup = nUtil.SPID("Artist")
modifier_Artist_R_PrismDrain.localizedName = nUtil.ToGUID("0x0e7bf0cc")
modifier_Artist_R_PrismDrain.localizedDescription = nUtil.ToGUID("0x0e7bf0cd")
modifier_Artist_R_PrismDrain.deactivationType = nBit.Or(nDeactivationType.OnDuration, nDeactivationType.OnAgentDeath)
modifier_Artist_R_PrismDrain.descriptors = nDescriptors.IsDebuff
modifier_Artist_R_PrismDrain.damageDrain = { -10.0, -15.0, -20.0 }
modifier_Artist_R_PrismDrain.damageAdded = { 10.0, 15.0, 20.0 }
modifier_Artist_R_PrismDrain.damageDrainCoefficient = 0.025
modifier_Artist_R_PrismDrain.drainFX = nUtil.GetAsset("artist_ult_drain_effect.ServerEventDef")

nAbility.RegisterAbility("modifier_Artist_R_PrismDrain")

modifier_Artist_R_PrismDrain[nAbilityFns.TranslateToken] = function(myTable)
    local M = modifier_Artist_R_PrismDrain
    local tok = myTable.token
    if tok == "damageDrain" then
        return -1.0 * (nAbility.GetRankedValue(M.damageDrain, myTable.rank) or -10.0)
    elseif tok == "damageAdded" then
        return nAbility.GetRankedValue(M.damageAdded, myTable.rank) or 10.0
    elseif tok == "addDrain" then
        local pwr = nAttribute.GetAttributeValue(myTable.myObjectID, nAttributeType.Power) or 0.0
        return pwr * M.damageDrainCoefficient
    end
    return 0.0
end

modifier_Artist_R_PrismDrain[nAbilityFns.Tick] = function(myTable)
    nThread.WaitForever()
end

modifier_Artist_R_PrismDrain[nAbilityFns.Activate] = function(myTable)
    local M = modifier_Artist_R_PrismDrain
    if not nPlayer.IsPlayerControlledObject(myTable.myObjectID) then
        return
    end
    myTable.fxRemoval = nEffect.CreateEffect(true, M.drainFX, myTable.myObjectID, kZeroVector, kZeroVector, myTable.myObjectID, myTable.myTeam, 0.0, myTable.myCasterID, kZeroVector, 0.0)
    local zPwr = myTable.zeriPower or 0.0
    local drain = -zPwr * M.damageDrainCoefficient + (nAbility.GetRankedValue(M.damageDrain, myTable.rank) or -10.0)
    local added = -drain
    myTable.damageReductionMod = nAttribute.AddAttributeModifier(myTable.myObjectID, nAttributeType.Power, drain, nAttributeOp.kAdd)
    myTable.damageAddedMod = nAttribute.AddAttributeModifier(myTable.myCasterID, nAttributeType.Power, added, nAttributeOp.kAdd)
end

modifier_Artist_R_PrismDrain[nAbilityFns.Deactivate] = function(myTable)
    if myTable.fxRemoval ~= nil then
        nEffect.DestroyEffect(myTable.myObjectID, false, myTable.fxRemoval)
    end
    if myTable.damageReductionMod ~= nil then
        nAttribute.RemoveAttributeModifier(myTable.myObjectID, myTable.damageReductionMod)
    end
    if myTable.damageAddedMod ~= nil and nGameObject.Exists(myTable.myCasterID) then
        nAttribute.RemoveAttributeModifier(myTable.myCasterID, myTable.damageAddedMod)
    end
end

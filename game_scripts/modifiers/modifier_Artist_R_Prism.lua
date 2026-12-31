modifier_Artist_R_Prism = nAbility.create()
modifier_Artist_R_Prism.activationType = nActivationType.Unique
modifier_Artist_R_Prism.duration = { 5.0 }
modifier_Artist_R_Prism.deactivationType = nBit.Or(nDeactivationType.OnDuration, nDeactivationType.OnAgentDeath)
modifier_Artist_R_Prism.localizedGroup = nUtil.SPID("Artist")
modifier_Artist_R_Prism.localizedName = nUtil.ToGUID("0x0e7820cb")
modifier_Artist_R_Prism.localizedDescription = nUtil.ToGUID("0x0e7820cc")
modifier_Artist_R_Prism.icon = "Heroes/Artist/shared/ui/textures/artistMaster_r_active_full.dds"
modifier_Artist_R_Prism.radius = { 11.77 }
modifier_Artist_R_Prism.descriptors = nDescriptors.IsBuff
modifier_Artist_R_Prism.healthGranted = { 300.0, 400.0, 500.0 }
modifier_Artist_R_Prism.healthCoefficient = 1.15
modifier_Artist_R_Prism.auraMod = nUtil.SPID("modifier_Artist_R_PrismDrain")
modifier_Artist_R_Prism.ultEffect = nUtil.GetAsset("artist_ult_effect.ServerEventDef")

nAbility.RegisterAbility("modifier_Artist_R_Prism")

modifier_Artist_R_Prism[nAbilityFns.TranslateToken] = function(myTable)
    local M = modifier_Artist_R_Prism
    local tok = myTable.token
    if tok == "healthAdd" then
        local pwr = nAttribute.GetAttributeValue(myTable.myObjectID, nAttributeType.Power) or 0.0
        return pwr * M.healthCoefficient
    elseif tok == "health" then
        return nAbility.GetRankedValue(M.healthGranted, myTable.rank) or 300.0
    elseif tok == "radius" then
        return nAbility.GetRankedValue(M.radius, myTable.rank) or 11.77
    elseif tok == "duration" then
        return nAbility.GetRankedValue(M.duration, myTable.rank) or 5.0
    end
    return 0.0
end

modifier_Artist_R_Prism[nAbilityFns.Tick] = function(myTable)
    nThread.WaitForever()
end

modifier_Artist_R_Prism[nAbilityFns.Activate] = function(myTable)
    local M = modifier_Artist_R_Prism
    myTable.effectIdx = nEffect.CreateEffect(true, M.ultEffect, myTable.myObjectID, kZeroVector, kZeroVector, myTable.myCasterID, myTable.myCasterTeam, 0.0, kObjIDNone, kZeroVector, 0.0)
    local curPwr = nAttribute.GetAttributeValue(myTable.myCasterID, nAttributeType.Power) or 0.0
    local healthToAdd = curPwr * M.healthCoefficient + (nAbility.GetRankedValue(M.healthGranted, myTable.rank) or 300.0)
    myTable.healthModRemoval = nAttribute.AddAttributeModifier(myTable.myObjectID, nAttributeType.MaxHealth, healthToAdd, nAttributeOp.kAdd)
    myTable.auraPowerData = {}
    myTable.auraPowerData.zeriPower = curPwr
    myTable.auraRemoval = nAuraUtils.ApplyAuraToNearbyUnits(
        myTable.myObjectID,
        myTable.myTeam,
        nAbility.GetRankedValue(M.radius, myTable.rank),
        M.auraMod,
        myTable.rank,
        nTargetType.EnemyPlayers,
        myTable.auraPowerData
    )
end

modifier_Artist_R_Prism[nAbilityFns.Deactivate] = function(myTable)
    if myTable.effectIdx ~= nil then
        nEffect.DestroyEffect(myTable.myObjectID, false, myTable.effectIdx)
    end
    if myTable.healthModRemoval ~= nil then
        nAttribute.RemoveAttributeModifier(myTable.myObjectID, myTable.healthModRemoval)
    end
    if myTable.auraRemoval ~= nil then
        nAuraUtils.RemoveAura(myTable.auraRemoval)
    end
end

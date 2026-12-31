modifier_Artist_Q_Shred = nAbility.create()
modifier_Artist_Q_Shred.activationType = nActivationType.Unique
modifier_Artist_Q_Shred.duration = { 3.0 }
modifier_Artist_Q_Shred.icon = "Heroes/Artist/shared/ui/textures/artistMaster_q_active_full.dds"
modifier_Artist_Q_Shred.localizedGroup = nUtil.SPID("Artist")
modifier_Artist_Q_Shred.localizedName = nUtil.ToGUID("0x0f59904b")
modifier_Artist_Q_Shred.localizedDescription = nUtil.ToGUID("0x0f59904c")
modifier_Artist_Q_Shred.deactivationType = nBit.Or(nDeactivationType.OnDuration, nDeactivationType.OnAgentDeath)
modifier_Artist_Q_Shred.descriptors = nDescriptors.IsDebuff
modifier_Artist_Q_Shred.modifierPriority = nModifierPriorities.Slowed
modifier_Artist_Q_Shred.shredAmount = { -15.0, -20.0, -25.0, -30.0, -35.0 }
modifier_Artist_Q_Shred.shredCoefficient = -0.025
modifier_Artist_Q_Shred.effect = nUtil.GetAsset("artist_paintball_target_effect.ServerEventDef")
modifier_Artist_Q_Shred.mrShredEffect = nUtil.GetAsset("status_magic_resist_reduced_effect.ServerEventDef")

nAbility.RegisterAbility("modifier_Artist_Q_Shred")

modifier_Artist_Q_Shred[nAbilityFns.TranslateToken] = function(myTable)
    local M = modifier_Artist_Q_Shred
    local tok = myTable.token
    if tok == "shred" then
        return -1.0 * (nAbility.GetRankedValue(M.shredAmount, myTable.rank) or -15.0)
    elseif tok == "duration" then
        return nAbility.GetRankedValue(M.duration, myTable.rank) or 3.0
    elseif tok == "addShred" then
        local pwr = nAttribute.GetAttributeValue(myTable.myObjectID, nAttributeType.Power) or 0.0
        return -1.0 * (pwr * M.shredCoefficient)
    end
    return 0.0
end

modifier_Artist_Q_Shred[nAbilityFns.Tick] = function(myTable)
    nThread.WaitForever()
end

modifier_Artist_Q_Shred[nAbilityFns.Activate] = function(myTable)
    local M = modifier_Artist_Q_Shred
    local curPwr = nAttribute.GetAttributeValue(myTable.myCasterID, nAttributeType.Power) or 0.0
    local shred = curPwr * M.shredCoefficient + (nAbility.GetRankedValue(M.shredAmount, myTable.rank) or -15.0)
    myTable.magicShredRemoval = nAttribute.AddAttributeModifier(myTable.myObjectID, nAttributeType.MagicResistReductionFlatDecrease, shred, nAttributeOp.kAdd)
    myTable.effectRemoval = nEffect.CreateEffect(true, M.effect, myTable.myObjectID, kZeroVector, kZeroVector, myTable.myCasterID, myTable.myCasterTeam, 0.0, kObjIDNone, kZeroVector, 0.0)
    myTable.effectRemoval2 = nEffect.CreateEffect(true, M.mrShredEffect, myTable.myObjectID, kZeroVector, kZeroVector, myTable.myCasterID, myTable.myCasterTeam, 0.0, kObjIDNone, kZeroVector, 0.0)
end

modifier_Artist_Q_Shred[nAbilityFns.Deactivate] = function(myTable)
    if myTable.magicShredRemoval ~= nil then
        nAttribute.RemoveAttributeModifier(myTable.myObjectID, myTable.magicShredRemoval)
    end
    if myTable.effectRemoval ~= nil then
        nEffect.DestroyEffect(myTable.myObjectID, false, myTable.effectRemoval)
    end
    if myTable.effectRemoval2 ~= nil then
        nEffect.DestroyEffect(myTable.myObjectID, false, myTable.effectRemoval2)
    end
end

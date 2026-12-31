ability_Artist_E_Saturate = nAbility.create()
ability_Artist_E_Saturate.castType = nAbilityCastType.Target
ability_Artist_E_Saturate.interfaceType = nAbilityInterfaceType.CreatureTarget
ability_Artist_E_Saturate.cooldown = { 8.0, 8.0, 8.0, 8.0, 8.0 }
ability_Artist_E_Saturate.hasteCoefficient = 0.6
ability_Artist_E_Saturate.icon = "Heroes/Artist/shared/ui/textures/artistMaster_e_active_full.dds"
ability_Artist_E_Saturate.localizedGroup = nUtil.SPID("Artist")
ability_Artist_E_Saturate.localizedName = nUtil.ToGUID("0x0e7820c5")
ability_Artist_E_Saturate.localizedDescription = nUtil.ToGUID("0x0e7820c6")
ability_Artist_E_Saturate.localizedShortDescription = nUtil.ToGUID("0x0e4c991b")
ability_Artist_E_Saturate.range = { 17.65 }
ability_Artist_E_Saturate.requiresAgent = true
ability_Artist_E_Saturate.descriptors = nDescriptors.IsMagicalDamage
ability_Artist_E_Saturate.revealType = nAbilityRevealType.Always
ability_Artist_E_Saturate.shouldPursue = true
ability_Artist_E_Saturate.continuesAttack = true
ability_Artist_E_Saturate.cooldownType = nCooldownType.Manual
ability_Artist_E_Saturate.targetType = nBit.Or(nTargetType.EnemyPlayers, nTargetType.EnemyNPCs, nTargetType.AllyPlayers, nTargetType.Self)

ability_Artist_E_Saturate.damage = { 55.0, 100.0, 145.0, 190.0, 235.0 }
ability_Artist_E_Saturate.damageCoefficient = 0.60
ability_Artist_E_Saturate.healBase = { 25.0, 32.0, 39.0, 46.0, 53.0 }
ability_Artist_E_Saturate.healCoefficient = 0.18
ability_Artist_E_Saturate.timeToHit = 0.15
ability_Artist_E_Saturate.validationRange = 28.6
ability_Artist_E_Saturate.animationState = nUtil.SPID("artist_e_attack")
ability_Artist_E_Saturate.silenceMod = nUtil.SPID("modifier_Artist_E_Greyscale")
ability_Artist_E_Saturate.weakenMod = nUtil.SPID("modifier_Artist_E_Weaken")
ability_Artist_E_Saturate.healEffect = nUtil.GetAsset("bg_generic_heal_impact_effect.ServerEventDef")

nAbility.RegisterAbility("ability_Artist_E_Saturate")

ability_Artist_E_Saturate[nAbilityFns.TranslateToken] = function(myTable)
    local M = ability_Artist_E_Saturate
    local tok = myTable.token
    if tok == "damage" then
        return nAbility.GetRankedValue(M.damage, myTable.rank)
    elseif tok == "addDamage" then
        local pwr = nAttribute.GetAttributeValue(myTable.myObjectID, nAttributeType.Power) or 0.0
        return pwr * M.damageCoefficient
    elseif tok == "healBase" then
        return nAbility.GetRankedValue(M.healBase, myTable.rank)
    elseif tok == "addHeal" then
        local pwr = nAttribute.GetAttributeValue(myTable.myObjectID, nAttributeType.Power) or 0.0
        return pwr * M.healCoefficient
    end
    return 0.0
end

ability_Artist_E_Saturate[nAbilityFns.CanUse] = function(myTable)
    local me = myTable.myObjectID
    local tgt = myTable.myTargetID
    if tgt ~= nil and tgt ~= kObjIDNone then
        if nGameObject.ValidateFriendlyTarget(myTable.myTeam, tgt, false) then
            -- Ally cast requires at least 1 Inspiration
            local insp = nGameObject.GetResourcePoints(me) or 0.0
            if insp < 1.0 then
                return false
            end
        end
    end
    return true
end

ability_Artist_E_Saturate[nAbilityFns.Tick] = function(myTable)
    local M = ability_Artist_E_Saturate
    local me = myTable.myObjectID
    local tgt = myTable.myTargetID

    nGameObject.SetAnimationState(me, M.animationState)
    nThread.WaitForXSeconds(M.timeToHit, myTable.snapshot)
    if not nAbility.ValidateRange(M.validationRange) then
        return false
    end

    local isFriend = nGameObject.ValidateFriendlyTarget(myTable.myTeam, tgt, false)
    if isFriend then
        local insp = math.floor(nGameObject.GetResourcePoints(me) or 0.0)
        if insp < 1 then
            return false
        end
    end

    if not nAbility.PayCooldownAndMana(true, true) then
        return
    end

    if isFriend then
        local insp = math.floor(nGameObject.GetResourcePoints(me) or 0.0)
        if insp > 4 then insp = 4 end
        if insp >= 1 then
            nGameObject.SetResourcePoints(me, 0.0)
            local pwr = nAttribute.GetAttributeValue(me, nAttributeType.Power) or 0.0
            local perInsp = (nAbility.GetRankedValue(M.healBase, myTable.rank) or 25.0) + pwr * M.healCoefficient
            local totalHeal = perInsp * insp
            nGameObject.HealDamage(myTable.snapshot, tgt, totalHeal, 0.0, 0.0, false, false)
            nEffect.CreateEffect(false, M.healEffect, tgt, kZeroVector, kZeroVector, me, myTable.myTeam, 0.0, kObjIDNone, kZeroVector, 0.0)
        end
    else
        local dmg = nAbility.GetRankedValue(M.damage, myTable.rank) or 55.0
        nGameObject.TakeDamage(myTable.snapshot, tgt, dmg, M.damageCoefficient, M.descriptors, kZeroVector)
        nModifier.RequestModifier(tgt, me, M.silenceMod, myTable.snapshot, myTable.rank, kZeroVector, nil)
        nModifier.RequestModifier(tgt, me, M.weakenMod, myTable.snapshot, myTable.rank, kZeroVector, nil)
        local cur = nGameObject.GetResourcePoints(me) or 0.0
        local nxt = cur + 1.0
        if nxt > 4.0 then nxt = 4.0 end
        nGameObject.SetResourcePoints(me, nxt)
    end
end

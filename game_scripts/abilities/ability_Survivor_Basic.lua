require("Abilities!ability_Survivor_R_Execute.lua")

ability_Survivor_Basic = nAbility.create()
ability_Survivor_Basic.cooldown = { 1.4 }
ability_Survivor_Basic.range = { 3.83 }
ability_Survivor_Basic.descriptors = nBit.Or(nDescriptors.IsMelee, nDescriptors.IsBasic, nDescriptors.IsPhysicalDamage)
ability_Survivor_Basic.interfaceType = nAbilityInterfaceType.Targeted
ability_Survivor_Basic.shouldPursue = true
ability_Survivor_Basic.requiresAgent = true
ability_Survivor_Basic.selfInterruptible = true
ability_Survivor_Basic.revealType = nAbilityRevealType.Always
ability_Survivor_Basic.hasteCoefficient = 1.0
ability_Survivor_Basic.cooldownType = nCooldownType.Manual
ability_Survivor_Basic.targetType = nBit.Or(nTargetType.EnemyPlayers, nTargetType.EnemyNPCs, nTargetType.EnemyStructures)
ability_Survivor_Basic.ultModifier = nUtil.SPID("modifier_Survivor_R_Execute")
ability_Survivor_Basic.passiveModifier = nUtil.SPID("modifier_Survivor_Passive")
ability_Survivor_Basic.passiveMod = nUtil.SPID("modifier_Survivor_Passive")
ability_Survivor_Basic.qAbility = nUtil.SPID("ability_Survivor_Q_Bleed")
ability_Survivor_Basic.q1Mod = nUtil.SPID("modifier_Survivor_Q_Empowered")
ability_Survivor_Basic.q2Mod = nUtil.SPID("modifier_Survivor_Q_BleedNext")
ability_Survivor_Basic.qBleedMod = nUtil.SPID("modifier_Survivor_Q_Bleed")
ability_Survivor_Basic.q1Damage = { 10.0, 15.0, 20.0, 25.0, 30.0 }
ability_Survivor_Basic.q1Coefficient = 0.10
ability_Survivor_Basic.ragePerHit = { 5.0 }
ability_Survivor_Basic.doubleRageHit = 10.0
ability_Survivor_Basic.modRagePerHit = 20.0
ability_Survivor_Basic.timeToHit = 0.25
ability_Survivor_Basic.damage = { 61.0 }
ability_Survivor_Basic.damageCoefficient = 1.0
ability_Survivor_Basic.animationstate = "survivor_melee_attack"
ability_Survivor_Basic.animationstate2 = "survivor_melee_attack2"
ability_Survivor_Basic.ultanimationstate = "survivor_ult_attack"
ability_Survivor_Basic.ultanimationstate2 = "survivor_ult_attack2"
ability_Survivor_Basic.q2animationstate = "survivor_Q_attack2"
ability_Survivor_Basic.hitEffect = nUtil.GetAsset("survivor_basic_hit_effect.ServerEventDef")
ability_Survivor_Basic.ultHitEffect = nUtil.GetAsset("survivor_ult_melee_impact_effect.ServerEventDef")
ability_Survivor_Basic.qHitEffect = nUtil.GetAsset("survivor_enraged_hit_effect.ServerEventDef")
ability_Survivor_Basic.q2HitEffect = nUtil.GetAsset("survivor_enraged_hit_massive_effect.ServerEventDef")
ability_Survivor_Basic.energyThreshold = 50.0

nAbility.RegisterAbility("ability_Survivor_Basic")

ability_Survivor_Basic[nAbilityFns.TranslateToken] = function(self)
    local M = ability_Survivor_Basic
    self.translatedToken = 0.0
    if self.token == "ragePerHit" then
        self.translatedToken = nAbility.GetRankedValue(M.ragePerHit, self.rank)
    end
    return self.translatedToken
end

ability_Survivor_Basic[nAbilityFns.Tick] = function(self)
    local M = ability_Survivor_Basic
    local ultActive = nModifier.AgentHasModifierMatchingGUID(self.myObjectID, M.ultModifier)
    local isStructure = nGameObject.IsStructure(self.myTargetID)
    local q2Primed = (not isStructure) and nModifier.AgentHasModifierMatchingGUID(self.myObjectID, M.q2Mod)
    local isRightKey = nUtil.SPID("isRight")
    local isRight = nAgent.GetBlackboardData_Bool(self.myObjectID, isRightKey)
    if q2Primed then
        nGameObject.SetAnimationState(self.myObjectID, M.q2animationstate)
    elseif ultActive then
        if isRight then
            nGameObject.SetAnimationState(self.myObjectID, M.ultanimationstate)
            nAgent.SetBlackboardData_Bool(self.myObjectID, isRightKey, false, nPlayerMessageSendType.NoPlayers)
        else
            nGameObject.SetAnimationState(self.myObjectID, M.ultanimationstate2)
            nAgent.SetBlackboardData_Bool(self.myObjectID, isRightKey, true, nPlayerMessageSendType.NoPlayers)
        end
    else
        if isRight then
            nGameObject.SetAnimationState(self.myObjectID, M.animationstate)
            nAgent.SetBlackboardData_Bool(self.myObjectID, isRightKey, false, nPlayerMessageSendType.NoPlayers)
        else
            nGameObject.SetAnimationState(self.myObjectID, M.animationstate2)
            nAgent.SetBlackboardData_Bool(self.myObjectID, isRightKey, true, nPlayerMessageSendType.NoPlayers)
        end
    end

    nThread.WaitUntilTime(M.timeToHit, self.snapshot)
    nAbility.PayCooldownAndMana(true, true)

    local additionalDamage = 0.0
    local effectToUse = ultActive and M.ultHitEffect or M.hitEffect
    local survivorDamStat = nAttribute.GetAttributeValue(self.myObjectID, nAttributeType.Power) or 0.0

    if not isStructure then
        -- Ultimate missing-health execute bonus damage
        if ultActive and ability_Survivor_R_Execute ~= nil then
            local rRank = nAbility.GetAbilityRank(self.myObjectID, nUtil.SPID("ability_Survivor_R_Execute"))
            if rRank ~= nil and rRank > 0 then
                local healthMiss = nAbility.GetRankedValue(ability_Survivor_R_Execute.healthMissing, rRank) or 0.01
                local extraDam = nAbility.GetRankedValue(ability_Survivor_R_Execute.extraDamage, rRank) or 0.0
                local coeff = ability_Survivor_R_Execute.damageCoeff or 0.0
                local targetHp = nGameObject.GetHitPoints(self.myTargetID) or 0.0
                local targetMaxHp = nGameObject.GetMaxHitPoints(self.myTargetID) or 1.0
                local pctMissing = 0.0
                if targetMaxHp > 0.0 then
                    pctMissing = (targetMaxHp - targetHp) / targetMaxHp
                end
                local mult = math.floor(pctMissing / healthMiss)
                if mult > 0 then
                    additionalDamage = additionalDamage + (extraDam + survivorDamStat * coeff) * mult
                end
            end
        end

        -- Q1 Gouge 3s buff: +10/15/20/25/30 (+10% Power) additive AA physical damage
        local q1Active = false
        if nModifier.AgentHasModifierMatchingGUID(self.myObjectID, M.q1Mod) then
            local qRank = nAbility.GetAbilityRank(self.myObjectID, M.qAbility)
            if qRank ~= nil and qRank > 0 then
                local q1Base = nAbility.GetRankedValue(M.q1Damage, qRank) or 0.0
                additionalDamage = additionalDamage + q1Base + survivorDamStat * M.q1Coefficient
                q1Active = true
            end
        end

        -- Q2 Gouge recast empowered attack: applies 65/110/160/210/260 (+75% Power) 3s bleed
        local q2ID = nModifier.GetFirstModifierByGUID(self.myObjectID, M.q2Mod)
        if q2ID ~= nil and q2ID ~= kObjIDNone then
            nModifier.MarkForDelete(self.myObjectID, q2ID)
            local qRank = nAbility.GetAbilityRank(self.myObjectID, M.qAbility)
            if qRank ~= nil and qRank > 0 then
                nModifier.RequestModifier(self.myTargetID, self.myObjectID, M.qBleedMod, self.snapshot, qRank, kZeroVector, nil)
                nEffect.CreateEffect(false, M.q2HitEffect, self.myTargetID, kZeroVector, kZeroVector, self.myObjectID, self.myTeam, 0.0, kObjIDNone, kZeroVector, 0.0)
            end
        elseif q1Active then
            nEffect.CreateEffect(false, M.qHitEffect, self.myTargetID, kZeroVector, kZeroVector, self.myObjectID, self.myTeam, 0.0, kObjIDNone, kZeroVector, 0.0)
        end
    end

    local baseDmg = nAbility.GetRankedValue(M.damage, self.rank) or 61.0
    local totalDamage = baseDmg + additionalDamage
    nMelee.HitTarget(self.myObjectID, self.myTargetID, self.myTeam, self.snapshot, totalDamage, M.damageCoefficient, M.descriptors, effectToUse, nil, self.rank, true)

    -- Passive Mounting Fury stacks (2 on Shaper, 1 otherwise)
    nModifier.RequestModifier(self.myObjectID, self.myObjectID, M.passiveMod, kObjIDNone, self.rank, kZeroVector, nil)
    if nPlayer.IsPlayerControlledObject(self.myTargetID) then
        nModifier.RequestModifier(self.myObjectID, self.myObjectID, M.passiveMod, kObjIDNone, self.rank, kZeroVector, nil)
    end

    -- Rage generation on basic attack
    local currentRage = nGameObject.GetResourcePoints(self.myObjectID) or 0.0
    local rageToAdd = nAbility.GetRankedValue(M.ragePerHit, self.rank) or 5.0
    local newRage = currentRage + rageToAdd
    nGameObject.SetResourcePoints(self.myObjectID, newRage)
    if newRage >= M.energyThreshold then
        nGameObject.SetResourceColors(self.myObjectID, 14483456)
    else
        nGameObject.SetResourceColors(self.myObjectID, 14540253)
    end
end

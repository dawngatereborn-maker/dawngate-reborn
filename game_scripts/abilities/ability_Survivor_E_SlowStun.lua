require("Abilities!ability_Survivor_R_Execute.lua")

ability_Survivor_E_SlowStun = nAbility.create()
ability_Survivor_E_SlowStun.cooldown = { 13.0, 12.0, 11.0, 10.0, 9.0 }
ability_Survivor_E_SlowStun.range = { 5.0 }
ability_Survivor_E_SlowStun.reactivationResourcePointCost = { 50.0 }
ability_Survivor_E_SlowStun.descriptors = nBit.Or(nDescriptors.IsMelee, nDescriptors.IsPhysicalDamage)
ability_Survivor_E_SlowStun.hitDescriptors = nBit.Or(nDescriptors.IsMelee, nDescriptors.IsPhysicalDamage, nDescriptors.AppliesOnHitEffects)
ability_Survivor_E_SlowStun.interfaceType = nAbilityInterfaceType.CreatureTarget
ability_Survivor_E_SlowStun.reactivationInterfaceType = nAbilityInterfaceType.CreatureTarget
ability_Survivor_E_SlowStun.castType = nAbilityCastType.Target
ability_Survivor_E_SlowStun.shouldPursue = true
ability_Survivor_E_SlowStun.requiresAgent = true
ability_Survivor_E_SlowStun.requiresAgentOnReactivation = true
ability_Survivor_E_SlowStun.icon = "Heroes/Survivor/shared/ui/textures/survivor_e_active_full.dds"
ability_Survivor_E_SlowStun.reactivationIcon = "Heroes/Survivor/shared/ui/textures/survivor_e_active_full.dds"
ability_Survivor_E_SlowStun.localizedGroup = nUtil.SPID("Survivor")
ability_Survivor_E_SlowStun.localizedName = nUtil.ToGUID("0x0dc64e47")
ability_Survivor_E_SlowStun.localizedDescription = nUtil.ToGUID("0x0dc64e48")
ability_Survivor_E_SlowStun.localizedShortDescription = nUtil.ToGUID("0x0e4c991b")
ability_Survivor_E_SlowStun.maxActivationCount = 2
ability_Survivor_E_SlowStun.reactivationCooldown = 0.1
ability_Survivor_E_SlowStun.timetorelease = 0.0
ability_Survivor_E_SlowStun.revealType = nAbilityRevealType.Always
ability_Survivor_E_SlowStun.hasteCoefficient = 0.2
ability_Survivor_E_SlowStun.continuesAttack = true
ability_Survivor_E_SlowStun.reactivationContinuesAttack = true
ability_Survivor_E_SlowStun.cooldownType = nCooldownType.Manual
ability_Survivor_E_SlowStun.primaryModifier = nUtil.SPID("modifier_Survivor_E_Slow")
ability_Survivor_E_SlowStun.markerMod = nUtil.SPID("modifier_Survivor_E_CrippleMarker")
ability_Survivor_E_SlowStun.secondaryModifier = nUtil.SPID("modifier_Survivor_E_Stun")
ability_Survivor_E_SlowStun.ultModifier = nUtil.SPID("modifier_Survivor_R_Execute")
ability_Survivor_E_SlowStun.passiveMod = nUtil.SPID("modifier_Survivor_Passive")
ability_Survivor_E_SlowStun.qAbility = nUtil.SPID("ability_Survivor_Q_Bleed")
ability_Survivor_E_SlowStun.q1Mod = nUtil.SPID("modifier_Survivor_Q_Empowered")
ability_Survivor_E_SlowStun.q1Damage = { 10.0, 15.0, 20.0, 25.0, 30.0 }
ability_Survivor_E_SlowStun.q1Coefficient = 0.10
ability_Survivor_E_SlowStun.ragePerHit = 5.0
ability_Survivor_E_SlowStun.damage = { 40.0, 60.0, 80.0, 100.0, 120.0 }
ability_Survivor_E_SlowStun.damageCoefficient = 0.25
ability_Survivor_E_SlowStun.reactivationTime = { 3.0 }
ability_Survivor_E_SlowStun.timeToHit = 0.16
ability_Survivor_E_SlowStun.validationRange = 8.15
ability_Survivor_E_SlowStun.animationstate = "survivor_E_attack"
ability_Survivor_E_SlowStun.hitEffect = nUtil.GetAsset("survivor_e_stun_effect.ServerEventDef")
ability_Survivor_E_SlowStun.qHitEffect = nUtil.GetAsset("survivor_enraged_hit_effect.ServerEventDef")
ability_Survivor_E_SlowStun.abilityGUID = nUtil.SPID("ability_Survivor_E_SlowStun")
ability_Survivor_E_SlowStun.energyThreshold = 50.0

nAbility.RegisterAbility("ability_Survivor_E_SlowStun")

ability_Survivor_E_SlowStun[nAbilityFns.TranslateToken] = function(self)
    local M = ability_Survivor_E_SlowStun
    self.translatedToken = 0.0
    if self.token == "damage" then
        self.translatedToken = nAbility.GetRankedValue(M.damage, self.rank)
    elseif self.token == "addDamage" then
        local pwr = nAttribute.GetAttributeValue(self.myObjectID, nAttributeType.Power) or 0.0
        self.translatedToken = pwr * M.damageCoefficient
    elseif self.token == "cost" then
        self.translatedToken = nAbility.GetRankedValue(M.reactivationResourcePointCost, self.rank)
    end
    return self.translatedToken
end

ability_Survivor_E_SlowStun[nAbilityFns.GetIcon] = function(self)
    local M = ability_Survivor_E_SlowStun
    if self.currentActivationCount == 1 and self.reactivationState ~= nReactivationState.Done then
        return M.reactivationIcon
    end
    return M.icon
end

ability_Survivor_E_SlowStun[nAbilityFns.Activate] = function(self)
    self.hasHitAfterReactivation = false
    self.reactivationEndTime = 0.0
    self.hitEventOccured = false
end

ability_Survivor_E_SlowStun[nAbilityFns.Deactivate] = function(self)
    local M = ability_Survivor_E_SlowStun
    nAbility.SetToggleState(self.myObjectID, M.abilityGUID, false)
    if self.hitEventOccured then
        nAbility.PayCooldown(false, false)
    end
end

ability_Survivor_E_SlowStun[nAbilityFns.OnInterrupt] = function(self)
    if self.currentActivationCount == 1 then
        return 0.0
    end
    if self.hasHitAfterReactivation == true then
        return 0.0
    end
    nAbility.SetReactivationState(nReactivationState.Active)
    nAbility.RefundActivation()
    self.reactivationTimeRemaining = self.reactivationEndTime - nGameSimulator.GetGameTime()
    return self.reactivationTimeRemaining
end

ability_Survivor_E_SlowStun[nAbilityFns.Tick] = function(self)
    local M = ability_Survivor_E_SlowStun

    local function dealOnHitStrike()
        local baseDmg = nAbility.GetRankedValue(M.damage, self.rank) or 40.0
        local bonusDmg = 0.0
        local q1Active = false
        local isStructure = nGameObject.IsStructure(self.myTargetID)
        if not isStructure then
            local pwr = nAttribute.GetAttributeValue(self.myObjectID, nAttributeType.Power) or 0.0
            -- Apply active Q1 attack-booster bonus physical damage
            if nModifier.AgentHasModifierMatchingGUID(self.myObjectID, M.q1Mod) then
                local qRank = nAbility.GetAbilityRank(self.myObjectID, M.qAbility)
                if qRank ~= nil and qRank > 0 then
                    local q1Base = nAbility.GetRankedValue(M.q1Damage, qRank) or 0.0
                    bonusDmg = bonusDmg + q1Base + pwr * M.q1Coefficient
                    q1Active = true
                end
            end
            -- Apply active R missing-health execute bonus damage
            if nModifier.AgentHasModifierMatchingGUID(self.myObjectID, M.ultModifier) and ability_Survivor_R_Execute ~= nil then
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
                        bonusDmg = bonusDmg + (extraDam + pwr * coeff) * mult
                    end
                end
            end
        end

        nMelee.HitTarget(self.myObjectID, self.myTargetID, self.myTeam, self.snapshot, baseDmg + bonusDmg, M.damageCoefficient, M.hitDescriptors, M.hitEffect, nil, self.rank, true)
        if q1Active then
            nEffect.CreateEffect(false, M.qHitEffect, self.myTargetID, kZeroVector, kZeroVector, self.myObjectID, self.myTeam, 0.0, kObjIDNone, kZeroVector, 0.0)
        end

        -- Grant Mounting Fury stacks and basic-attack Rage (since E applies on-hit effects)
        nModifier.RequestModifier(self.myObjectID, self.myObjectID, M.passiveMod, kObjIDNone, self.rank, kZeroVector, nil)
        if nPlayer.IsPlayerControlledObject(self.myTargetID) then
            nModifier.RequestModifier(self.myObjectID, self.myObjectID, M.passiveMod, kObjIDNone, self.rank, kZeroVector, nil)
        end
        local curRage = nGameObject.GetResourcePoints(self.myObjectID) or 0.0
        local newRage = curRage + M.ragePerHit
        nGameObject.SetResourcePoints(self.myObjectID, newRage)
        if newRage >= M.energyThreshold then
            nGameObject.SetResourceColors(self.myObjectID, 14483456)
        else
            nGameObject.SetResourceColors(self.myObjectID, 14540253)
        end
    end

    if self.currentActivationCount == 1 then
        nAbility.SetReactivationState(nReactivationState.Wait)
        nGameObject.SetAnimationState(self.myObjectID, M.animationstate)
        nThread.WaitForXSeconds(M.timeToHit, self.snapshot)
        if not nAbility.ValidateRange(M.validationRange) then
            return false
        end
        if not nGameObject.ValidateHostileTarget(self.myTeam, self.myTargetID, false) then
            return
        end
        self.hitEventOccured = true
        local baseDmg = nAbility.GetRankedValue(M.damage, self.rank) or 40.0
        nMelee.HitTarget(self.myObjectID, self.myTargetID, self.myTeam, self.snapshot, baseDmg, M.damageCoefficient, M.descriptors, M.hitEffect, nil, self.rank, true)
        self.slowMod = nModifier.RequestModifier(self.myTargetID, self.myObjectID, M.primaryModifier, self.snapshot, self.rank, kZeroVector, nil)
        if self.slowMod ~= kObjIDNone then
            nModifier.RequestModifier(self.myTargetID, self.myObjectID, M.markerMod, self.snapshot, self.rank, kZeroVector, nil)
        end
        nAbility.ClearSpellShields(kObjIDNone)
        nAbility.ReleaseAgent()
        nAbility.SetReactivationState(nReactivationState.Active)
        nAbility.SetToggleState(self.myObjectID, M.abilityGUID, true)
        local rTime = nAbility.GetRankedValue(M.reactivationTime, self.rank) or 3.0
        self.reactivationEndTime = nGameSimulator.GetGameTime() + rTime
        nThread.WaitForXSeconds(rTime, self.snapshot)
    else
        self.isMarked = nModifier.AgentHasModifierMatchingGUID(self.myTargetID, M.markerMod)
        nGameObject.SetAnimationState(self.myObjectID, M.animationstate)
        local haste = nAttribute.GetAttributeValue(self.myObjectID, nAttributeType.Haste) or 0.0
        if haste < 0.0 then
            haste = 0.0
        end
        local hasteScale = 1.0 + haste * 0.01
        local e2TimeToHit = M.timeToHit / hasteScale
        if e2TimeToHit < 0.03 then
            e2TimeToHit = 0.03
        end
        nThread.WaitForXSeconds(e2TimeToHit, self.snapshot)
        if (not nAbility.ValidateRange(M.validationRange)) or (not nGameObject.ValidateHostileTarget(self.myTeam, self.myTargetID, false)) then
            nAbility.ReleaseAgent()
            nAbility.SetReactivationState(nReactivationState.Active)
            nAbility.RefundActivation()
            self.reactivationTimeRemaining = self.reactivationEndTime - nGameSimulator.GetGameTime()
            if self.reactivationTimeRemaining > 0.0 then
                nThread.WaitForXSeconds(self.reactivationTimeRemaining, self.snapshot)
            end
            return
        end
        if not nAbility.PayMana(true) then
            nAbility.ReleaseAgent()
            nAbility.SetReactivationState(nReactivationState.Active)
            nAbility.RefundActivation()
            self.reactivationTimeRemaining = self.reactivationEndTime - nGameSimulator.GetGameTime()
            if self.reactivationTimeRemaining > 0.0 then
                nThread.WaitForXSeconds(self.reactivationTimeRemaining, self.snapshot)
            end
            return
        end
        local curRage = nGameObject.GetResourcePoints(self.myObjectID) or 0.0
        if curRage >= M.energyThreshold then
            nGameObject.SetResourceColors(self.myObjectID, 14483456)
        else
            nGameObject.SetResourceColors(self.myObjectID, 14540253)
        end
        self.hasHitAfterReactivation = true
        dealOnHitStrike()
        if self.isMarked then
            nModifier.RequestModifier(self.myTargetID, self.myObjectID, M.secondaryModifier, self.snapshot, self.rank, kZeroVector, nil)
            self.debuffToRemove = nModifier.GetFirstModifierByGUID(self.myTargetID, M.markerMod)
            if self.debuffToRemove ~= nil and self.debuffToRemove ~= kObjIDNone then
                nModifier.MarkForDelete(self.myTargetID, self.debuffToRemove)
            end
        else
            nModifier.RequestModifier(self.myTargetID, self.myObjectID, M.primaryModifier, self.snapshot, self.rank, kZeroVector, nil)
        end
        nThread.WaitForXSeconds(M.timetorelease, self.snapshot)
        nAbility.SetReactivationState(nReactivationState.Done)
    end
end

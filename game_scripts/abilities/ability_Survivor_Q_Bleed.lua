ability_Survivor_Q_Bleed = nAbility.create()
ability_Survivor_Q_Bleed.cooldown = { 9.0, 8.0, 7.0, 6.0, 5.0 }
ability_Survivor_Q_Bleed.range = { 0.0 }
ability_Survivor_Q_Bleed.reactivationResourcePointCost = { 50.0 }
ability_Survivor_Q_Bleed.descriptors = nBit.Or(nDescriptors.IsMelee, nDescriptors.IsPhysicalDamage)
ability_Survivor_Q_Bleed.interfaceType = nAbilityInterfaceType.SelfCast
ability_Survivor_Q_Bleed.reactivationInterfaceType = nAbilityInterfaceType.SelfCast
ability_Survivor_Q_Bleed.castType = nAbilityCastType.Self
ability_Survivor_Q_Bleed.allowsMovement = true
ability_Survivor_Q_Bleed.faceTargetOnCreate = false
ability_Survivor_Q_Bleed.requiresAgent = false
ability_Survivor_Q_Bleed.requiresAgentOnReactivation = false
ability_Survivor_Q_Bleed.icon = "Heroes/Survivor/shared/ui/textures/survivor_q_active_full.dds"
ability_Survivor_Q_Bleed.reactivationIcon = "Heroes/Survivor/shared/ui/textures/survivor_q_active_full.dds"
ability_Survivor_Q_Bleed.localizedGroup = nUtil.SPID("Survivor")
ability_Survivor_Q_Bleed.localizedName = nUtil.ToGUID("0x0dc62ead")
ability_Survivor_Q_Bleed.localizedDescription = nUtil.ToGUID("0x0dc62eae")
ability_Survivor_Q_Bleed.localizedShortDescription = nUtil.ToGUID("0x0e4c98aa")
ability_Survivor_Q_Bleed.maxActivationCount = 2
ability_Survivor_Q_Bleed.reactivationCooldown = 0.1
ability_Survivor_Q_Bleed.revealType = nAbilityRevealType.Always
ability_Survivor_Q_Bleed.hasteCoefficient = 0.2
ability_Survivor_Q_Bleed.cooldownType = nCooldownType.Manual
ability_Survivor_Q_Bleed.primaryModifiers = { nUtil.SPID("modifier_Survivor_Q_Bleed") }
ability_Survivor_Q_Bleed.primaryModifier = nUtil.SPID("modifier_Survivor_Q_Bleed")
ability_Survivor_Q_Bleed.q1Mod = nUtil.SPID("modifier_Survivor_Q_Empowered")
ability_Survivor_Q_Bleed.q2Mod = nUtil.SPID("modifier_Survivor_Q_BleedNext")
ability_Survivor_Q_Bleed.basicGUID = nUtil.SPID("ability_Survivor_Basic")
ability_Survivor_Q_Bleed.abilityGUID = nUtil.SPID("ability_Survivor_Q_Bleed")
ability_Survivor_Q_Bleed.energyThreshold = 50.0
ability_Survivor_Q_Bleed.reactivationTime = { 3.0 }
ability_Survivor_Q_Bleed.q1Damage = { 10.0, 15.0, 20.0, 25.0, 30.0 }
ability_Survivor_Q_Bleed.q1Coefficient = 0.10
ability_Survivor_Q_Bleed.tickDamage = { 21.67, 36.67, 53.34, 70.0, 86.67 }
ability_Survivor_Q_Bleed.damageCoefficient = 0.25
ability_Survivor_Q_Bleed.q2CastEffect = nUtil.GetAsset("debug_battleSisters_sword_forward_effect.ServerEventDef")
ability_Survivor_Q_Bleed.hitEffect = nUtil.GetAsset("survivor_enraged_hit_effect.ServerEventDef")
ability_Survivor_Q_Bleed.secondaryHitEffect = nUtil.GetAsset("survivor_enraged_hit_massive_effect.ServerEventDef")

nAbility.RegisterAbility("ability_Survivor_Q_Bleed")

ability_Survivor_Q_Bleed[nAbilityFns.TranslateToken] = function(self)
    local M = ability_Survivor_Q_Bleed
    self.translatedToken = 0.0
    if self.token == "cost" then
        self.translatedToken = nAbility.GetRankedValue(M.reactivationResourcePointCost, self.rank)
    elseif self.token == "q1Damage" then
        self.translatedToken = nAbility.GetRankedValue(M.q1Damage, self.rank)
    elseif self.token == "q1AddDamage" then
        local pwr = nAttribute.GetAttributeValue(self.myObjectID, nAttributeType.Power) or 0.0
        self.translatedToken = pwr * M.q1Coefficient
    end
    return self.translatedToken
end

ability_Survivor_Q_Bleed[nAbilityFns.GetIcon] = function(self)
    local M = ability_Survivor_Q_Bleed
    if self.currentActivationCount == 1 and self.reactivationState ~= nReactivationState.Done then
        return M.reactivationIcon
    end
    return M.icon
end

ability_Survivor_Q_Bleed[nAbilityFns.Activate] = function(self)
    self.hitEventOccured = false
    self.reactivationEndTime = 0.0
    self.pendingReset = false
end

ability_Survivor_Q_Bleed[nAbilityFns.OnAbilityOnCooldown] = function(self)
    local M = ability_Survivor_Q_Bleed
    if self.abilityOnCooldown == M.basicGUID and self.pendingReset == true then
        nAbility.RemoveCooldownTime(self.myObjectID, M.basicGUID)
        self.pendingReset = false
    end
    return true
end

ability_Survivor_Q_Bleed[nAbilityFns.Deactivate] = function(self)
    local M = ability_Survivor_Q_Bleed
    self.pendingReset = false
    nAbility.SetToggleState(self.myObjectID, M.abilityGUID, false)
    if self.hitEventOccured then
        nAbility.PayCooldown(false, false)
    end
end

ability_Survivor_Q_Bleed[nAbilityFns.Tick] = function(self)
    local M = ability_Survivor_Q_Bleed

    local function resetBasicAttack()
        local basicID = nAbility.GetFirstAbilityByGUID(self.myObjectID, M.basicGUID)
        if basicID == kObjIDNone then
            self.pendingReset = false
            nAbility.RemoveCooldownTime(self.myObjectID, M.basicGUID)
        else
            self.pendingReset = true
        end
    end

    if self.currentActivationCount == 1 then
        self.hitEventOccured = true
        nAbility.SetToggleState(self.myObjectID, M.abilityGUID, true)
        nModifier.RequestModifier(self.myObjectID, self.myObjectID, M.q1Mod, self.snapshot, self.rank, kZeroVector, nil)
        nAbility.SetReactivationState(nReactivationState.Active)
        local dur = nAbility.GetRankedValue(M.reactivationTime, self.rank) or 3.0
        self.reactivationEndTime = nGameSimulator.GetGameTime() + dur
        nThread.WaitForXSeconds(dur, self.snapshot)
        nAbility.SetReactivationState(nReactivationState.Done)
    else
        nAbility.PayMana(true)
        local curRage = nGameObject.GetResourcePoints(self.myObjectID) or 0.0
        if curRage < M.energyThreshold then
            nGameObject.SetResourceColors(self.myObjectID, 14540253)
        end
        nAbility.SetReactivationState(nReactivationState.Wait)
        nEffect.CreateEffect(false, M.q2CastEffect, self.myObjectID, kZeroVector, kZeroVector, self.myObjectID, self.myTeam, 0.0, kObjIDNone, kZeroVector, 0.0)
        nModifier.RequestModifier(self.myObjectID, self.myObjectID, M.q2Mod, self.snapshot, self.rank, kZeroVector, nil)
        resetBasicAttack()
        local rem = (self.reactivationEndTime or 0.0) - nGameSimulator.GetGameTime()
        if rem > 0.05 then
            nThread.WaitForXSeconds(rem, self.snapshot)
        end
        local waits = 0
        while self.pendingReset and waits < 6 do
            nThread.WaitForXSeconds(0.05, self.snapshot)
            waits = waits + 1
        end
        nAbility.SetReactivationState(nReactivationState.Done)
    end
end

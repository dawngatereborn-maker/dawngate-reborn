modifier_Item_Legendary_Action_EnergyTransfer = nAbility.create()
modifier_Item_Legendary_Action_EnergyTransfer.activationType = nActivationType.Unique
modifier_Item_Legendary_Action_EnergyTransfer.duration = { 0 }
modifier_Item_Legendary_Action_EnergyTransfer.deactivationType = nDeactivationType.OnAgentDestroyed
modifier_Item_Legendary_Action_EnergyTransfer.localizedGroup = nUtil.SPID("ItemModifiers")
modifier_Item_Legendary_Action_EnergyTransfer.localizedName = nUtil.ToGUID("0x0ef94e18")
modifier_Item_Legendary_Action_EnergyTransfer.localizedDescription = nUtil.ToGUID("0x0ef94e19")
modifier_Item_Legendary_Action_EnergyTransfer.descriptors = nBit.Or(nDescriptors.IsMagicalDamage, nDescriptors.IsItem)
modifier_Item_Legendary_Action_EnergyTransfer.maxHealthRatio = 0.06
modifier_Item_Legendary_Action_EnergyTransfer.healRatio = 0.60
modifier_Item_Legendary_Action_EnergyTransfer.effectCooldown = 8.0
modifier_Item_Legendary_Action_EnergyTransfer.cooldownTimer = nUtil.SPID("modifier_Item_Legendary_Action_EnergyTransfer_Cooldown")
modifier_Item_Legendary_Action_EnergyTransfer.motivationAsset = nUtil.GetAsset("Legendary_Motivation.Item")
modifier_Item_Legendary_Action_EnergyTransfer.hitEffect = nUtil.GetAsset("drain_hit_impact_effect.ServerEventDef")
modifier_Item_Legendary_Action_EnergyTransfer.healEffect = nUtil.GetAsset("drain_heal_impact_effect.ServerEventDef")

nAbility.RegisterAbility("modifier_Item_Legendary_Action_EnergyTransfer")

local function _actHasMotivation(objID)
    local self = modifier_Item_Legendary_Action_EnergyTransfer
    local pid = nPlayer.GetPlayerIdForObject(objID)
    if pid ~= nil and pid >= 0 then
        return nPlayer.HasItem(pid, self.motivationAsset) == true
    end
    return false
end

modifier_Item_Legendary_Action_EnergyTransfer[nAbilityFns.TranslateToken] = function(myTable)
    local self = modifier_Item_Legendary_Action_EnergyTransfer
    local hasMot = _actHasMotivation(myTable.myObjectID)
    myTable.translatedToken = 0
    if myTable.token == "healthPercent" then
        myTable.translatedToken = self.maxHealthRatio * (hasMot and 1.5 or 1.0) * 100.0
    elseif myTable.token == "cooldown" then
        myTable.translatedToken = self.effectCooldown * (hasMot and 0.5 or 1.0)
    end
    return myTable.translatedToken
end

modifier_Item_Legendary_Action_EnergyTransfer[nAbilityFns.Tick] = function(myTable)
    nThread.WaitForever()
end

modifier_Item_Legendary_Action_EnergyTransfer[nAbilityFns.OnDealtDamage] = function(myTable)
    local self = modifier_Item_Legendary_Action_EnergyTransfer
    local target = myTable.dealtDamageTarget
    if target == myTable.myObjectID then return true end
    if not nAbility.ShouldProcOnHit(target, myTable.dealtDamageDescriptors) then return true end
    if not nPlayer.IsPlayerControlledObject(target) then return true end
    if nAbility.IsTimerRunning(self.cooldownTimer, myTable.myObjectID) then return true end

    local hasMot = _actHasMotivation(myTable.myObjectID)
    local dmgMult = hasMot and 1.5 or 1.0
    local cdMult = hasMot and 0.5 or 1.0

    local maxHP = nGameObject.GetMaxHitPoints(myTable.myObjectID) or 0
    local dmg = maxHP * self.maxHealthRatio * dmgMult
    if dmg > 0 then
        nGameObject.TakeDamage(myTable.snapshot, target, dmg, 0.0, self.descriptors, kZeroVector)
        nGameObject.HealDamage(myTable.snapshot, myTable.myObjectID, dmg * self.healRatio, 0)
        nEffect.CreateEffect(false, self.hitEffect, target, kZeroVector, kZeroVector, myTable.myObjectID, myTable.myTeam, 0, kObjIDNone, kZeroVector, 0)
        nEffect.CreateEffect(false, self.healEffect, myTable.myObjectID, kZeroVector, kZeroVector, myTable.myObjectID, myTable.myTeam, 0, kObjIDNone, kZeroVector, 0)
    end
    nAbility.ResetAbilityTimer(self.cooldownTimer, myTable.myObjectID, self.effectCooldown * cdMult, true)
    return true
end

modifier_Item_Legendary_Motivation_PotentialShock = nAbility.create()
modifier_Item_Legendary_Motivation_PotentialShock.activationType = nActivationType.Unique
modifier_Item_Legendary_Motivation_PotentialShock.duration = { 0 }
modifier_Item_Legendary_Motivation_PotentialShock.deactivationType = nDeactivationType.OnAgentDestroyed
modifier_Item_Legendary_Motivation_PotentialShock.localizedGroup = nUtil.SPID("ItemModifiers")
modifier_Item_Legendary_Motivation_PotentialShock.localizedName = nUtil.ToGUID("0x0ef94e1c")
modifier_Item_Legendary_Motivation_PotentialShock.localizedDescription = nUtil.ToGUID("0x0ef94e1d")
modifier_Item_Legendary_Motivation_PotentialShock.localizedDescriptionNoObject = nUtil.ToGUID("0x0ef94e1e")
modifier_Item_Legendary_Motivation_PotentialShock.descriptors = nBit.Or(nDescriptors.IsMagicalDamage, nDescriptors.IsItem)
modifier_Item_Legendary_Motivation_PotentialShock.baseDamage = 20.0
modifier_Item_Legendary_Motivation_PotentialShock.powerRatio = 0.50
modifier_Item_Legendary_Motivation_PotentialShock.effectCooldown = 10.0
modifier_Item_Legendary_Motivation_PotentialShock.cooldownTimer = nUtil.SPID("modifier_Item_Legendary_Motivation_PotentialShock_Cooldown")
modifier_Item_Legendary_Motivation_PotentialShock.onHitEffect = nUtil.GetAsset("item_chainLightning01_impact_effect.ServerEventDef")
modifier_Item_Legendary_Motivation_PotentialShock.potencyAsset = nUtil.GetAsset("Legendary_Potency.Item")
modifier_Item_Legendary_Motivation_PotentialShock.potencyCooldownTimer = nUtil.SPID("modifier_Item_Legendary_OnDamage_PercentMagicDamage_Cooldown")
modifier_Item_Legendary_Motivation_PotentialShock.potencyEffect = nUtil.GetAsset("item_potency_lightning_impact_strike.ServerEventDef")

nAbility.RegisterAbility("modifier_Item_Legendary_Motivation_PotentialShock")

modifier_Item_Legendary_Motivation_PotentialShock[nAbilityFns.TranslateToken] = function(myTable)
    local self = modifier_Item_Legendary_Motivation_PotentialShock
    myTable.translatedToken = 0
    if myTable.token == "baseDamage" then
        myTable.translatedToken = self.baseDamage
    elseif myTable.token == "scalingDamage" then
        local pwr = nAttribute.GetAttributeValue(myTable.myObjectID, nAttributeType.Power) or 0
        myTable.translatedToken = math.floor(pwr * self.powerRatio + 0.5)
    elseif myTable.token == "powerRatio" then
        myTable.translatedToken = self.powerRatio * 100.0
    elseif myTable.token == "cooldown" then
        myTable.translatedToken = self.effectCooldown
    end
    return myTable.translatedToken
end

modifier_Item_Legendary_Motivation_PotentialShock[nAbilityFns.Tick] = function(myTable)
    nThread.WaitForever()
end

modifier_Item_Legendary_Motivation_PotentialShock[nAbilityFns.OnDealtDamage] = function(myTable)
    local self = modifier_Item_Legendary_Motivation_PotentialShock
    local target = myTable.dealtDamageTarget
    if target == myTable.myObjectID then return true end
    if nAbility.CheckDescriptors_AnyMatch(nDescriptors.IsItem, myTable.dealtDamageDescriptors) then return true end
    if nGameObject.IsStructure(target) then return true end
    if nAbility.IsTimerRunning(self.cooldownTimer, myTable.myObjectID) then return true end

    -- Zap target for 20 (+50% Power) magical damage
    nGameObject.TakeDamage(myTable.snapshot, target, self.baseDamage, self.powerRatio, self.descriptors, kZeroVector)
    nEffect.CreateEffect(false, self.onHitEffect, target, kZeroVector, kZeroVector, myTable.myObjectID, myTable.myTeam, 0, kObjIDNone, kZeroVector, 0)
    nAbility.ResetAbilityTimer(self.cooldownTimer, myTable.myObjectID, self.effectCooldown, true)

    -- Also activate Potency's Stormcall if owned and off cooldown (boosted by By the Hammer Of: 1.5x dmg, 0.5x CD = 3s)
    local pid = nPlayer.GetPlayerIdForObject(myTable.myObjectID)
    if pid ~= nil and pid >= 0 and nPlayer.HasItem(pid, self.potencyAsset) == true then
        if not nAbility.IsTimerRunning(self.potencyCooldownTimer, myTable.myObjectID) then
            local targetMaxHP = nGameObject.GetMaxHitPoints(target) or 0
            local pctDmg = targetMaxHP * 0.05
            if not nPlayer.IsPlayerControlledObject(target) and pctDmg > 320.0 then
                pctDmg = 320.0
            end
            local potBase = (20.0 + pctDmg) * 1.5
            local potRatio = 0.50 * 1.5
            nGameObject.TakeDamage(myTable.snapshot, target, potBase, potRatio, self.descriptors, kZeroVector)
            nEffect.CreateEffect(false, self.potencyEffect, target, kZeroVector, kZeroVector, myTable.myObjectID, myTable.myTeam, 0, kObjIDNone, kZeroVector, 0)
            nAbility.ResetAbilityTimer(self.potencyCooldownTimer, myTable.myObjectID, 3.0, true)
        end
    end
    return true
end

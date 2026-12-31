modifier_Item_Legendary_OnDamage_PercentMagicDamage = nAbility.create()
modifier_Item_Legendary_OnDamage_PercentMagicDamage.activationType = nActivationType.Unique
modifier_Item_Legendary_OnDamage_PercentMagicDamage.duration = { 0 }
modifier_Item_Legendary_OnDamage_PercentMagicDamage.deactivationType = nDeactivationType.OnAgentDestroyed
modifier_Item_Legendary_OnDamage_PercentMagicDamage.localizedGroup = nUtil.SPID("ItemModifiers")
modifier_Item_Legendary_OnDamage_PercentMagicDamage.localizedName = nUtil.ToGUID("0x109efbb3")
modifier_Item_Legendary_OnDamage_PercentMagicDamage.localizedDescription = nUtil.ToGUID("0x109efbb4")
modifier_Item_Legendary_OnDamage_PercentMagicDamage.localizedDescriptionNoObject = nUtil.ToGUID("0x112885a3")
modifier_Item_Legendary_OnDamage_PercentMagicDamage.descriptors = nBit.Or(nDescriptors.IsMagicalDamage, nDescriptors.IsItem)
modifier_Item_Legendary_OnDamage_PercentMagicDamage.baseDamage = 20
modifier_Item_Legendary_OnDamage_PercentMagicDamage.powerRatio = 0.5
modifier_Item_Legendary_OnDamage_PercentMagicDamage.maxHealthDamageRatio = 0.05
modifier_Item_Legendary_OnDamage_PercentMagicDamage.maxNPCDamage = 320
modifier_Item_Legendary_OnDamage_PercentMagicDamage.effectCooldown = 6
modifier_Item_Legendary_OnDamage_PercentMagicDamage.cooldownTimer = nUtil.SPID("modifier_Item_Legendary_OnDamage_PercentMagicDamage_Cooldown")
modifier_Item_Legendary_OnDamage_PercentMagicDamage.onHitEffect = nUtil.GetAsset("item_potency_lightning_impact_strike.ServerEventDef")
modifier_Item_Legendary_OnDamage_PercentMagicDamage.itemAsset = nUtil.GetAsset("Legendary_Potency.Item")
modifier_Item_Legendary_OnDamage_PercentMagicDamage.wisdomAsset = nUtil.GetAsset("Legendary_Wisdom.Item")
modifier_Item_Legendary_OnDamage_PercentMagicDamage.motivationAsset = nUtil.GetAsset("Legendary_Motivation.Item")

nAbility.RegisterAbility("modifier_Item_Legendary_OnDamage_PercentMagicDamage")

local function _potHasMot(objID)
    local self = modifier_Item_Legendary_OnDamage_PercentMagicDamage
    local pid = nPlayer.GetPlayerIdForObject(objID)
    return pid ~= nil and pid >= 0 and nPlayer.HasItem(pid, self.motivationAsset) == true
end

modifier_Item_Legendary_OnDamage_PercentMagicDamage[nAbilityFns.TranslateToken] = function(myTable)
    local self = modifier_Item_Legendary_OnDamage_PercentMagicDamage
    local hasMot = _potHasMot(myTable.myObjectID)
    local dmgMult = hasMot and 1.5 or 1.0
    local cdMult = hasMot and 0.5 or 1.0
    myTable.translatedToken = 0
    if myTable.token == "baseDamage" then
        myTable.translatedToken = self.baseDamage * dmgMult
    elseif myTable.token == "scalingDamage" then
        myTable.playerIndex = nPlayer.GetPlayerIdForObject(myTable.myObjectID)
        myTable.hasItem = nPlayer.HasItem(myTable.playerIndex, self.itemAsset)
        myTable.hasWisdom = nPlayer.HasItem(myTable.playerIndex, self.wisdomAsset)
        myTable.myPower = nAttribute.GetAttributeValue(myTable.myObjectID, nAttributeType.Power)
        if myTable.hasItem == false then
            myTable.myPower = myTable.myPower + 10
            if myTable.hasWisdom == true then
                myTable.myPower = myTable.myPower + ((10 * 1.2) - 10)
            end
        end
        myTable.translatedToken = myTable.myPower * self.powerRatio * dmgMult
    elseif myTable.token == "powerRatio" then
        myTable.translatedToken = self.powerRatio * dmgMult * 100
    elseif myTable.token == "healthPercent" then
        myTable.translatedToken = self.maxHealthDamageRatio * dmgMult * 100
    elseif myTable.token == "cooldown" then
        myTable.translatedToken = self.effectCooldown * cdMult
    end
    return myTable.translatedToken
end

modifier_Item_Legendary_OnDamage_PercentMagicDamage[nAbilityFns.Tick] = function(myTable)
    nThread.WaitForever()
end

modifier_Item_Legendary_OnDamage_PercentMagicDamage[nAbilityFns.OnDealtDamage] = function(myTable)
    local self = modifier_Item_Legendary_OnDamage_PercentMagicDamage
    myTable.isItem = nAbility.CheckDescriptors_AnyMatch(nDescriptors.IsItem, myTable.dealtDamageDescriptors)
    myTable.isBasic = nAbility.CheckDescriptors_AnyMatch(nDescriptors.IsBasic, myTable.dealtDamageDescriptors)
    myTable.isAoE = nAbility.CheckDescriptors_AnyMatch(nDescriptors.IsAoE, myTable.dealtDamageDescriptors)
    myTable.isPlayer = nPlayer.IsPlayerControlledObject(myTable.dealtDamageTarget)

    if myTable.dealtDamageTarget ~= myTable.myObjectID
    and myTable.isItem == false
    and myTable.isBasic == false
    and myTable.isAoE == false
    and nGameObject.IsStructure(myTable.dealtDamageTarget) == false
    then
        if not nAbility.IsTimerRunning(self.cooldownTimer, myTable.myObjectID) then
            local hasMot = _potHasMot(myTable.myObjectID)
            local dmgMult = hasMot and 1.5 or 1.0
            local cdMult = hasMot and 0.5 or 1.0
            myTable.targetMaxHP = nGameObject.GetMaxHitPoints(myTable.dealtDamageTarget)
            myTable.damageFromPercent = myTable.targetMaxHP * self.maxHealthDamageRatio
            if myTable.isPlayer == false and myTable.damageFromPercent > self.maxNPCDamage then
                myTable.damageFromPercent = self.maxNPCDamage
            end
            myTable.totalDamage = (self.baseDamage + myTable.damageFromPercent) * dmgMult
            nGameObject.TakeDamage(myTable.snapshot, myTable.dealtDamageTarget, myTable.totalDamage, self.powerRatio * dmgMult, self.descriptors, kZeroVector)
            nEffect.CreateEffect(false, self.onHitEffect, myTable.dealtDamageTarget, kZeroVector, kZeroVector, myTable.myObjectID, myTable.myTeam, 0, kObjIDNone, kZeroVector, 0)
            nAbility.ResetAbilityTimer(self.cooldownTimer, myTable.myObjectID, self.effectCooldown * cdMult, true)
        end
    end
    return true
end

modifier_Item_Legendary_OnDamage_ChainLightning = nAbility.create()
modifier_Item_Legendary_OnDamage_ChainLightning.duration = { 0 }
modifier_Item_Legendary_OnDamage_ChainLightning.activationType = nActivationType.Unique
modifier_Item_Legendary_OnDamage_ChainLightning.deactivationType = nDeactivationType.OnAgentDestroyed
modifier_Item_Legendary_OnDamage_ChainLightning.localizedGroup = nUtil.SPID("ItemModifiers")
modifier_Item_Legendary_OnDamage_ChainLightning.localizedName = nUtil.ToGUID("0x0f3a46cc")
modifier_Item_Legendary_OnDamage_ChainLightning.localizedDescription = nUtil.ToGUID("0x0f3a46cd")
modifier_Item_Legendary_OnDamage_ChainLightning.descriptors = nDescriptors.IsMagicalDamage
modifier_Item_Legendary_OnDamage_ChainLightning.cooldownTimer = nUtil.SPID("timer_Item_Legendary_OnDamage_ChainLightning_Cooldown")
modifier_Item_Legendary_OnDamage_ChainLightning.lightningAbility = nUtil.SPID("ability_Item_Legendary_OnDamage_ChainLightning")
modifier_Item_Legendary_OnDamage_ChainLightning.damagePercent = 0.1
modifier_Item_Legendary_OnDamage_ChainLightning.rankOneLoc = nUtil.ToGUID("0x0f3a46cd")
modifier_Item_Legendary_OnDamage_ChainLightning.rankTwoLoc = nUtil.ToGUID("0x0f3b2100")
modifier_Item_Legendary_OnDamage_ChainLightning.effectCooldown = 6.0
modifier_Item_Legendary_OnDamage_ChainLightning.motivationAsset = nUtil.GetAsset("Legendary_Motivation.Item")

nAbility.RegisterAbility("modifier_Item_Legendary_OnDamage_ChainLightning")

local function _chHasMot(objID)
    local self = modifier_Item_Legendary_OnDamage_ChainLightning
    local pid = nPlayer.GetPlayerIdForObject(objID)
    return pid ~= nil and pid >= 0 and nPlayer.HasItem(pid, self.motivationAsset) == true
end

modifier_Item_Legendary_OnDamage_ChainLightning[nAbilityFns.TranslateToken] = function(myTable)
    local self = modifier_Item_Legendary_OnDamage_ChainLightning
    local hasMot = _chHasMot(myTable.myObjectID)
    myTable.translatedToken = nil
    if myTable.token == "percentDamage" then
        myTable.translatedToken = self.damagePercent * (hasMot and 1.5 or 1.0) * 100.0
    elseif myTable.token == "cooldown" then
        myTable.translatedToken = self.effectCooldown * (hasMot and 0.5 or 1.0)
    end
    return myTable.translatedToken
end

modifier_Item_Legendary_OnDamage_ChainLightning[nAbilityFns.GetLocalizedDescription] = function(myTable)
    local self = modifier_Item_Legendary_OnDamage_ChainLightning
    if myTable.rank == 1 then
        return self.rankOneLoc
    end
    return self.rankTwoLoc
end

modifier_Item_Legendary_OnDamage_ChainLightning[nAbilityFns.Tick] = function(myTable)
    nThread.WaitForever()
end

modifier_Item_Legendary_OnDamage_ChainLightning[nAbilityFns.OnDealtDamage] = function(myTable)
    local self = modifier_Item_Legendary_OnDamage_ChainLightning
    local isItem = nAbility.CheckDescriptors_AnyMatch(nDescriptors.IsItem, myTable.dealtDamageDescriptors)
    if myTable.dealtDamageTarget ~= myTable.myObjectID and isItem == false and nGameObject.IsStructure(myTable.dealtDamageTarget) == false then
        if not nAbility.IsTimerRunning(self.cooldownTimer, myTable.myObjectID) then
            local hasMot = _chHasMot(myTable.myObjectID)
            local dmgMult = hasMot and 1.5 or 1.0
            local cdMult = hasMot and 0.5 or 1.0
            local currentRank = nAbility.GetRank(myTable.myObjectID, self.lightningAbility)
            if currentRank == nil or currentRank < 1 then currentRank = myTable.rank or 2 end
            local damageToSend = (myTable.dealtDamageDamage or 0) * self.damagePercent
            if hasMot then
                -- Base 75.0 is inside ability_Item_Legendary_OnDamage_ChainLightning; add +50% of (75 + damageToSend)
                damageToSend = damageToSend * 1.5 + 75.0 * 0.5
            end
            local modParams = nTable.CreateTable()
            nTable.SetTableValue(modParams, "damageToAdd", damageToSend)
            nAbility.RequestAbility(myTable.myObjectID, self.lightningAbility, myTable.dealtDamageTarget, kZeroVector, myTable.rank or 2, nAbilitySlot.None, myTable.snapshot, modParams)
            nAbility.ResetAbilityTimer(self.cooldownTimer, myTable.myObjectID, self.effectCooldown * cdMult, true)
        end
    end
    return true
end

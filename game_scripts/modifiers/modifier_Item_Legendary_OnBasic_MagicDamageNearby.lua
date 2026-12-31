modifier_Item_Legendary_OnBasic_MagicDamageNearby = nAbility.create()
modifier_Item_Legendary_OnBasic_MagicDamageNearby.activationType = nActivationType.Unique
modifier_Item_Legendary_OnBasic_MagicDamageNearby.duration = { 0 }
modifier_Item_Legendary_OnBasic_MagicDamageNearby.deactivationType = nDeactivationType.OnAgentDestroyed
modifier_Item_Legendary_OnBasic_MagicDamageNearby.localizedGroup = nUtil.SPID("ItemModifiers")
modifier_Item_Legendary_OnBasic_MagicDamageNearby.localizedName = nUtil.ToGUID("0x10a2271a")
modifier_Item_Legendary_OnBasic_MagicDamageNearby.localizedDescription = nUtil.ToGUID("0x10a2271b")
modifier_Item_Legendary_OnBasic_MagicDamageNearby.localizedDescriptionNoObject = nUtil.ToGUID("0x11288e29")
modifier_Item_Legendary_OnBasic_MagicDamageNearby.descriptors = nBit.Or(nDescriptors.IsMagicalDamage, nDescriptors.IsItem)
modifier_Item_Legendary_OnBasic_MagicDamageNearby.baseDamage = 15.0
modifier_Item_Legendary_OnBasic_MagicDamageNearby.powerRatio = 0.1
modifier_Item_Legendary_OnBasic_MagicDamageNearby.effectCooldown = 10.0
modifier_Item_Legendary_OnBasic_MagicDamageNearby.damageDistance = 13.24
modifier_Item_Legendary_OnBasic_MagicDamageNearby.zapDamageModifier = 0.5
modifier_Item_Legendary_OnBasic_MagicDamageNearby.beamEffect = nUtil.GetAsset("item_resonance_beam_effect.ServerEventDef")
modifier_Item_Legendary_OnBasic_MagicDamageNearby.onHitEffect = nUtil.GetAsset("item_resonance_lighting_impact_effect.ServerEventDef")
modifier_Item_Legendary_OnBasic_MagicDamageNearby.fateID = nUtil.SPID("modifier_Item_Legendary_OnBasic_SpawnProjectiles")
modifier_Item_Legendary_OnBasic_MagicDamageNearby.myID = nUtil.SPID("modifier_Item_Legendary_OnBasic_MagicDamageNearby")
modifier_Item_Legendary_OnBasic_MagicDamageNearby.motivationAsset = nUtil.GetAsset("Legendary_Motivation.Item")

nAbility.RegisterAbility("modifier_Item_Legendary_OnBasic_MagicDamageNearby")

local function _resHasMot(objID)
    local self = modifier_Item_Legendary_OnBasic_MagicDamageNearby
    local pid = nPlayer.GetPlayerIdForObject(objID)
    return pid ~= nil and pid >= 0 and nPlayer.HasItem(pid, self.motivationAsset) == true
end

modifier_Item_Legendary_OnBasic_MagicDamageNearby[nAbilityFns.TranslateToken] = function(myTable)
    local self = modifier_Item_Legendary_OnBasic_MagicDamageNearby
    local mult = _resHasMot(myTable.myObjectID) and 1.5 or 1.0
    myTable.translatedToken = 0.0
    if myTable.token == "baseDamage" then
        myTable.translatedToken = self.baseDamage * mult
    elseif myTable.token == "scalingDamage" then
        local myPower = nAttribute.GetAttributeValue(myTable.myObjectID, nAttributeType.Power) or 0
        myTable.translatedToken = math.floor(myPower * self.powerRatio * mult)
    elseif myTable.token == "powerRatio" then
        myTable.translatedToken = self.powerRatio * mult * 100.0
    elseif myTable.token == "bounceRange" then
        myTable.translatedToken = math.floor(self.damageDistance * 34.0)
    elseif myTable.token == "zapPercent" then
        myTable.translatedToken = self.zapDamageModifier * mult * 100.0
    elseif myTable.token == "cooldown" then
        myTable.translatedToken = self.effectCooldown
    end
    return myTable.translatedToken
end

modifier_Item_Legendary_OnBasic_MagicDamageNearby[nAbilityFns.Tick] = function(myTable)
    nThread.WaitForever()
end

modifier_Item_Legendary_OnBasic_MagicDamageNearby[nAbilityFns.OnDealtDamage] = function(myTable)
    local self = modifier_Item_Legendary_OnBasic_MagicDamageNearby
    if nAbility.ShouldProcOnHit(myTable.dealtDamageTarget, myTable.dealtDamageDescriptors) ~= true then
        return true
    end
    local mult = _resHasMot(myTable.myObjectID) and 1.5 or 1.0
    local zappedAnotherTarget = false
    local newPosition = nGameObject.GetPosition(myTable.dealtDamageTarget)
    local objects = nObjectManager.GetObjectsInRadius(
        newPosition, self.damageDistance, nGetObjectsSortType.Distance,
        nBit.Or(nTargetType.EnemyPlayers, nTargetType.EnemyNPCs),
        myTable.myTeam, kObjIDNone, self.descriptors, 0
    )
    local numObjects = nUtil.GetGUIDArrayCount(objects)
    if numObjects >= 2 and myTable.dealtDamageAbility ~= self.fateID then
        local candidates = {}
        for _, obj in ipairs(objects) do
            if obj ~= myTable.dealtDamageTarget then
                candidates[#candidates + 1] = obj
            end
        end
        if #candidates > 0 then
            local pick = candidates[math.random(1, #candidates)]
            nEffect.CreateEffect(false, self.beamEffect, myTable.dealtDamageTarget, kZeroVector, kZeroVector, myTable.myObjectID, myTable.myTeam, 0, pick, kZeroVector, 0)
            nEffect.CreateEffect(false, self.onHitEffect, pick, kZeroVector, kZeroVector, myTable.myObjectID, myTable.myTeam, 0, kObjIDNone, kZeroVector, 0)
            local zapDamage = (myTable.dealtDamageDamage or 0) * self.zapDamageModifier * mult
            nGameObject.TakeDamage(myTable.snapshot, pick, zapDamage, 0.0, self.descriptors, kZeroVector)
            zappedAnotherTarget = true
        end
    end
    if not zappedAnotherTarget then
        nGameObject.TakeDamage(myTable.snapshot, myTable.dealtDamageTarget, self.baseDamage * mult, self.powerRatio * mult, self.descriptors, kZeroVector)
    end
    return true
end

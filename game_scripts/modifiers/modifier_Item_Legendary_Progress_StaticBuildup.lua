modifier_Item_Legendary_Progress_StaticBuildup = nAbility.create()
modifier_Item_Legendary_Progress_StaticBuildup.activationType = nActivationType.Unique
modifier_Item_Legendary_Progress_StaticBuildup.duration = { 0 }
modifier_Item_Legendary_Progress_StaticBuildup.deactivationType = nDeactivationType.OnAgentDestroyed
modifier_Item_Legendary_Progress_StaticBuildup.localizedGroup = nUtil.SPID("ItemModifiers")
modifier_Item_Legendary_Progress_StaticBuildup.localizedName = nUtil.ToGUID("0x0ef94e10")
modifier_Item_Legendary_Progress_StaticBuildup.localizedDescription = nUtil.ToGUID("0x0ef94e11")
modifier_Item_Legendary_Progress_StaticBuildup.localizedDescriptionNoObject = nUtil.ToGUID("0x0ef94e12")
modifier_Item_Legendary_Progress_StaticBuildup.descriptors = nBit.Or(nDescriptors.IsMagicalDamage, nDescriptors.IsItem, nDescriptors.IsAoE)
modifier_Item_Legendary_Progress_StaticBuildup.powerRatio = 0.20
modifier_Item_Legendary_Progress_StaticBuildup.damageDistance = 10.5
modifier_Item_Legendary_Progress_StaticBuildup.chargeMod = nUtil.SPID("modifier_Item_Legendary_Progress_StaticCharge")
modifier_Item_Legendary_Progress_StaticBuildup.motivationAsset = nUtil.GetAsset("Legendary_Motivation.Item")
modifier_Item_Legendary_Progress_StaticBuildup.beamEffect = nUtil.GetAsset("item_chainLightning01_beam_effect.ServerEventDef")
modifier_Item_Legendary_Progress_StaticBuildup.onHitEffect = nUtil.GetAsset("item_chainLightning01_impact_effect.ServerEventDef")

nAbility.RegisterAbility("modifier_Item_Legendary_Progress_StaticBuildup")

local _progStacks = {}
local _progMagicAccum = {}

local function _progHasMotivation(objID)
    local self = modifier_Item_Legendary_Progress_StaticBuildup
    local pid = nPlayer.GetPlayerIdForObject(objID)
    if pid ~= nil and pid >= 0 then
        return nPlayer.HasItem(pid, self.motivationAsset) == true
    end
    return false
end

local function _progBaseDmg(objID)
    local lvl = nGameObject.GetLevel(objID) or 1
    if lvl < 1 then lvl = 1 end
    if lvl > 20 then lvl = 20 end
    local base = 10.0 + (lvl - 1.0) * (200.0 / 19.0)
    if _progHasMotivation(objID) then
        base = base * 1.5
    end
    return base
end

local function _progAddStack(myTable, count)
    local self = modifier_Item_Legendary_Progress_StaticBuildup
    local id = myTable.myObjectID
    local cur = _progStacks[id] or 0
    cur = cur + count
    if cur > 4 then cur = 4 end
    _progStacks[id] = cur
    local m = nModifier.GetFirstModifierByGUID(id, self.chargeMod)
    if m == nil or m == kObjIDNone then
        m = nModifier.RequestModifier(id, id, self.chargeMod, myTable.snapshot, 1, kZeroVector, nil)
    end
    if m ~= nil and m ~= kObjIDNone then
        nModifier.SetStackCount(m, cur)
    end
end

modifier_Item_Legendary_Progress_StaticBuildup[nAbilityFns.TranslateToken] = function(myTable)
    local self = modifier_Item_Legendary_Progress_StaticBuildup
    local mult = _progHasMotivation(myTable.myObjectID) and 1.5 or 1.0
    myTable.translatedToken = 0
    if myTable.token == "baseDamage" then
        myTable.translatedToken = math.floor(_progBaseDmg(myTable.myObjectID) + 0.5)
    elseif myTable.token == "scalingDamage" then
        local pwr = nAttribute.GetAttributeValue(myTable.myObjectID, nAttributeType.Power) or 0
        myTable.translatedToken = math.floor(pwr * self.powerRatio * mult + 0.5)
    elseif myTable.token == "powerRatio" then
        myTable.translatedToken = self.powerRatio * mult * 100
    end
    return myTable.translatedToken
end

modifier_Item_Legendary_Progress_StaticBuildup[nAbilityFns.Tick] = function(myTable)
    nThread.WaitForever()
end

modifier_Item_Legendary_Progress_StaticBuildup[nAbilityFns.OnDealtDamage] = function(myTable)
    local self = modifier_Item_Legendary_Progress_StaticBuildup
    if myTable.dealtDamageTarget == myTable.myObjectID then return true end
    if not nAbility.ShouldProcOnHit(myTable.dealtDamageTarget, myTable.dealtDamageDescriptors) then return true end
    if nGameObject.IsStructure(myTable.dealtDamageTarget) then return true end

    local id = myTable.myObjectID
    local cur = _progStacks[id] or 0
    if cur >= 4 then
        _progStacks[id] = 0
        _progMagicAccum[id] = 0
        local m = nModifier.GetFirstModifierByGUID(id, self.chargeMod)
        if m ~= nil and m ~= kObjIDNone then
            nModifier.MarkForDelete(id, m)
        end

        local mult = _progHasMotivation(id) and 1.5 or 1.0
        local base = _progBaseDmg(id)
        local ratio = self.powerRatio * mult

        -- Primary target
        nGameObject.TakeDamage(myTable.snapshot, myTable.dealtDamageTarget, base, ratio, self.descriptors, kZeroVector)
        nEffect.CreateEffect(false, self.beamEffect, id, kZeroVector, kZeroVector, id, myTable.myTeam, 0, myTable.dealtDamageTarget, kZeroVector, 0)
        nEffect.CreateEffect(false, self.onHitEffect, myTable.dealtDamageTarget, kZeroVector, kZeroVector, id, myTable.myTeam, 0, kObjIDNone, kZeroVector, 0)

        -- Up to 3 other nearby enemies
        local pos = nGameObject.GetPosition(myTable.dealtDamageTarget)
        local tmask = nBit.Or(nTargetType.EnemyPlayers, nTargetType.EnemyNPCs)
        local objects = nObjectManager.GetObjectsInRadius(pos, self.damageDistance, nGetObjectsSortType.Distance, tmask, myTable.myTeam, kObjIDNone, self.descriptors, nGetObjectsFlags.CheckFoWVisibility)
        local extraHits = 0
        if objects ~= nil then
            for _, obj in ipairs(objects) do
                if extraHits >= 3 then break end
                if obj ~= myTable.dealtDamageTarget and obj ~= id and not nGameObject.IsStructure(obj) then
                    extraHits = extraHits + 1
                    nGameObject.TakeDamage(myTable.snapshot, obj, base, ratio, self.descriptors, kZeroVector)
                    nEffect.CreateEffect(false, self.beamEffect, myTable.dealtDamageTarget, kZeroVector, kZeroVector, id, myTable.myTeam, 0, obj, kZeroVector, 0)
                    nEffect.CreateEffect(false, self.onHitEffect, obj, kZeroVector, kZeroVector, id, myTable.myTeam, 0, kObjIDNone, kZeroVector, 0)
                end
            end
        end
    else
        _progAddStack(myTable, 1)
    end
    return true
end

modifier_Item_Legendary_Progress_StaticBuildup[nAbilityFns.OnTookDamage] = function(myTable)
    if not nAbility.CheckDescriptors_AnyMatch(nDescriptors.IsMagicalDamage, myTable.tookDamageDescriptors) then
        return true
    end
    local raw = myTable.tookDamageOriginalDamage
    if raw == nil or raw <= 0 then
        raw = myTable.tookDamageDamage or 0
    end
    if raw <= 0 then return true end
    local id = myTable.myObjectID
    local acc = (_progMagicAccum[id] or 0) + raw
    local gain = math.floor(acc / 200.0)
    if gain > 0 then
        acc = acc - gain * 200.0
        _progAddStack(myTable, gain)
    end
    _progMagicAccum[id] = acc
    return true
end

modifier_Artist_Passive = nAbility.create()
modifier_Artist_Passive.activationType = nActivationType.Unique
modifier_Artist_Passive.duration = { 0.0 }
modifier_Artist_Passive.deactivationType = nBit.Or(nDeactivationType.OnDuration, nDeactivationType.OnAgentDeath)
modifier_Artist_Passive.icon = "Heroes/Dreamer/shared/ui/textures/dreamer_p_active_full.dds"
modifier_Artist_Passive.localizedGroup = nUtil.SPID("Artist")
modifier_Artist_Passive.localizedName = nUtil.ToGUID("0x0e7821d8")
modifier_Artist_Passive.localizedDescription = nUtil.ToGUID("0x0e7821d9")
modifier_Artist_Passive.localizedShortDescription = nUtil.ToGUID("0x0e4c9928")
modifier_Artist_Passive.descriptors = nDescriptors.IsPassive

-- Drip and Action tuning: 10-90 (+20% Power) magical damage over levels 1..20
modifier_Artist_Passive.baseDamage = 5.7894737
modifier_Artist_Passive.damagePerLevel = 4.2105263
modifier_Artist_Passive.powerRatio = 0.20
modifier_Artist_Passive.cdReductionPerCast = 3.0
modifier_Artist_Passive.maxInspiration = 4.0
modifier_Artist_Passive.procFlags = nBit.Or(nDescriptors.IsMagicalDamage, nDescriptors.DoesNotGenerateDamageCallbacks, nDescriptors.IsSpellOverload)

-- W passive: +15% bonus stats (Power, Haste, Lifedrain, Armor, Magic Resist)
modifier_Artist_Passive.wPassivePercent = 0.15
modifier_Artist_Passive.tickRate = 0.1
modifier_Artist_Passive.bbWPwr = nUtil.SPID("zeriWPwr")
modifier_Artist_Passive.bbWHst = nUtil.SPID("zeriWHst")
modifier_Artist_Passive.bbWLD  = nUtil.SPID("zeriWLD")
modifier_Artist_Passive.bbWArm = nUtil.SPID("zeriWArm")
modifier_Artist_Passive.bbWMR  = nUtil.SPID("zeriWMR")
modifier_Artist_Passive.bbMPwr = nUtil.SPID("zeriMPwr")
modifier_Artist_Passive.bbMHst = nUtil.SPID("zeriMHst")
modifier_Artist_Passive.bbMLD  = nUtil.SPID("zeriMLD")
modifier_Artist_Passive.bbMArm = nUtil.SPID("zeriMArm")
modifier_Artist_Passive.bbMMR  = nUtil.SPID("zeriMMR")

modifier_Artist_Passive.qAbility = nUtil.SPID("ability_Artist_Q_Spatter")
modifier_Artist_Passive.wAbility = nUtil.SPID("ability_Artist_W_Shred")
modifier_Artist_Passive.eAbility = nUtil.SPID("ability_Artist_E_Saturate")
modifier_Artist_Passive.rAbility = nUtil.SPID("ability_Artist_R_Prism")
modifier_Artist_Passive.readyMod = nUtil.SPID("modifier_Artist_Passive_Ready")
modifier_Artist_Passive.cdMod = nUtil.SPID("modifier_Artist_Passive_Cooldown")
modifier_Artist_Passive.chargeMod = nUtil.SPID("modifier_Artist_E_Charges")
modifier_Artist_Passive.rechargeMod = nUtil.SPID("modifier_Artist_E_Recharge")
modifier_Artist_Passive.hitEffect = nUtil.GetAsset("resonance_impact_effect.ServerEventDef")
modifier_Artist_Passive.initDoneKey = nUtil.SPID("zeriInspInit")
modifier_Artist_Passive.eInitDoneKey = nUtil.SPID("zeriEChargeInit")

nAbility.RegisterAbility("modifier_Artist_Passive")

local function zeriClampInspiration(objId, delta)
    local cur = nGameObject.GetResourcePoints(objId) or 0.0
    local nxt = cur + delta
    if nxt > 4.0 then nxt = 4.0 end
    if nxt < 0.0 then nxt = 0.0 end
    nGameObject.SetResourcePoints(objId, nxt)
end

local function zeriUpdateWPassive(myTable)
    local M = modifier_Artist_Passive
    local me = myTable.myObjectID
    local wRank = nAbility.GetAbilityRank(me, M.wAbility) or 0
    if wRank < 1 then
        return
    end
    local attrs = {
        { nAttributeType.Power, "wModPower", "wAddPower", M.bbWPwr, M.bbMPwr },
        { nAttributeType.Haste, "wModHaste", "wAddHaste", M.bbWHst, M.bbMHst },
        { nAttributeType.LifeDrain, "wModLD", "wAddLD", M.bbWLD, M.bbMLD },
        { nAttributeType.PhysicalDamageReduction, "wModArmor", "wAddArmor", M.bbWArm, M.bbMArm },
        { nAttributeType.MagicalDamageReduction, "wModMR", "wAddMR", M.bbWMR, M.bbMMR },
    }
    for _, entry in ipairs(attrs) do
        local aType, modKey, addKey, myBB, museBB = entry[1], entry[2], entry[3], entry[4], entry[5]
        local prevAdd = myTable[addKey] or 0.0
        local museAdd = (nAgent.GetBlackboardData_Int(me, museBB) or 0) / 10000.0
        local total = nAttribute.GetAttributeValue(me, aType) or 0.0
        local base = nAttribute.GetBaseAttributeValue(me, aType) or 0.0
        local rawBonus = (total - prevAdd - museAdd) - base
        if rawBonus < 0.0 then rawBonus = 0.0 end
        local newAdd = rawBonus * M.wPassivePercent
        if myTable[modKey] == nil then
            myTable[modKey] = nAttribute.AddAttributeModifier(me, aType, newAdd, nAttributeOp.kAdd)
        else
            nAttribute.UpdateAttributeModifier(me, myTable[modKey], newAdd)
        end
        myTable[addKey] = newAdd
        nAgent.SetBlackboardData_Int(me, myBB, math.floor(newAdd * 10000.0 + 0.5), nPlayerMessageSendType.NoPlayers)
    end
end

local function zeriEnsureECharges(myTable)
    local M = modifier_Artist_Passive
    local me = myTable.myObjectID
    local eRank = nAbility.GetAbilityRank(me, M.eAbility) or 0
    if eRank < 1 then
        return
    end
    local eInited = nAgent.GetBlackboardData_Bool(me, M.eInitDoneKey)
    if not eInited then
        nAgent.SetBlackboardData_Bool(me, M.eInitDoneKey, true, nPlayerMessageSendType.NoPlayers)
        -- Grant 2 starting charges when E is first learned
        nModifier.RequestModifier(me, me, M.chargeMod, myTable.snapshot, 1, kZeroVector, nil)
        nModifier.RequestModifier(me, me, M.chargeMod, myTable.snapshot, 1, kZeroVector, nil)
        return
    end
    local cur = 0
    if nModifier.AgentHasModifierMatchingGUID(me, M.chargeMod) then
        local cid = nModifier.GetFirstModifierByGUID(me, M.chargeMod)
        if cid ~= nil and cid ~= kObjIDNone then
            cur = nModifier.GetStackCount(cid) or 0
        end
    end
    if cur < 2 and not nModifier.AgentHasModifierMatchingGUID(me, M.rechargeMod) then
        nModifier.RequestModifier(me, me, M.rechargeMod, myTable.snapshot, 1, kZeroVector, nil)
    end
end

modifier_Artist_Passive[nAbilityFns.TranslateToken] = function(myTable)
    local M = modifier_Artist_Passive
    local tok = myTable.token
    if tok == "currentDamage" then
        local lvl = nGameObject.GetPlayerLevel(myTable.myObjectID) or 1
        return M.baseDamage + lvl * M.damagePerLevel
    elseif tok == "addDamage" then
        local pwr = nAttribute.GetAttributeValue(myTable.myObjectID, nAttributeType.Power) or 0.0
        return pwr * M.powerRatio
    end
    return 0.0
end

modifier_Artist_Passive[nAbilityFns.Activate] = function(myTable)
    local M = modifier_Artist_Passive
    local me = myTable.myObjectID
    -- Start at 0 Inspiration on match start (preserves across respawn)
    if not nAgent.GetBlackboardData_Bool(me, M.initDoneKey) then
        nAgent.SetBlackboardData_Bool(me, M.initDoneKey, true, nPlayerMessageSendType.NoPlayers)
        nGameObject.SetResourcePoints(me, 0.0)
    end
    -- Start with Drip and Action ready on spawn/respawn
    if not nModifier.AgentHasModifierMatchingGUID(me, M.readyMod) and not nModifier.AgentHasModifierMatchingGUID(me, M.cdMod) then
        nModifier.RequestModifier(me, me, M.readyMod, myTable.snapshot, 1, kZeroVector, nil)
    end
    zeriUpdateWPassive(myTable)
    zeriEnsureECharges(myTable)
end

modifier_Artist_Passive[nAbilityFns.Tick] = function(myTable)
    local M = modifier_Artist_Passive
    while true do
        zeriUpdateWPassive(myTable)
        zeriEnsureECharges(myTable)
        nThread.WaitForXSeconds(M.tickRate, myTable.snapshot)
    end
end

modifier_Artist_Passive[nAbilityFns.Deactivate] = function(myTable)
    local M = modifier_Artist_Passive
    local me = myTable.myObjectID
    local keys = { "wModPower", "wModHaste", "wModLD", "wModArmor", "wModMR" }
    for _, k in ipairs(keys) do
        if myTable[k] ~= nil then
            nAttribute.RemoveAttributeModifier(me, myTable[k])
            myTable[k] = nil
        end
    end
    if nGameObject.Exists(me) then
        local bbs = { M.bbWPwr, M.bbWHst, M.bbWLD, M.bbWArm, M.bbWMR }
        for _, bb in ipairs(bbs) do
            nAgent.SetBlackboardData_Int(me, bb, 0, nPlayerMessageSendType.NoPlayers)
        end
    end
end

modifier_Artist_Passive[nAbilityFns.OnAbilityRankUp] = function(myTable)
    local M = modifier_Artist_Passive
    if myTable.rankUpAbility == M.wAbility then
        zeriUpdateWPassive(myTable)
    elseif myTable.rankUpAbility == M.eAbility then
        zeriEnsureECharges(myTable)
    end
    return true
end

modifier_Artist_Passive[nAbilityFns.OnDealtDamage] = function(myTable)
    local M = modifier_Artist_Passive
    local me = myTable.myObjectID
    local tgt = myTable.dealtDamageTarget
    if nAbility.ShouldProcOnHit(tgt, myTable.dealtDamageDescriptors) == true then
        if nPlayer.IsPlayerControlledObject(tgt) then
            if nModifier.AgentHasModifierMatchingGUID(me, M.readyMod) and not nModifier.AgentHasModifierMatchingGUID(me, M.cdMod) then
                local rID = nModifier.GetFirstModifierByGUID(me, M.readyMod)
                if rID ~= nil and rID ~= kObjIDNone then
                    nModifier.MarkForDelete(me, rID)
                end
                nModifier.RequestModifier(me, me, M.cdMod, myTable.snapshot, 1, kZeroVector, nil)
                local lvl = nGameObject.GetPlayerLevel(me) or 1
                local pwr = nAttribute.GetAttributeValue(me, nAttributeType.Power) or 0.0
                local dmg = M.baseDamage + lvl * M.damagePerLevel + pwr * M.powerRatio
                nGameObject.TakeDamage(myTable.snapshot, tgt, dmg, 0.0, M.procFlags, kZeroVector)
                nEffect.CreateEffect(false, M.hitEffect, tgt, kZeroVector, kZeroVector, me, myTable.myTeam, 0.0, kObjIDNone, kZeroVector, 0.0)
                zeriClampInspiration(me, 1.0)
            end
        end
    end
    return true
end

modifier_Artist_Passive[nAbilityFns.OnAbilityOnCooldown] = function(myTable)
    local M = modifier_Artist_Passive
    local me = myTable.myObjectID
    local ab = myTable.abilityOnCooldown
    if ab == M.qAbility or ab == M.wAbility or ab == M.eAbility or ab == M.rAbility then
        if nModifier.AgentHasModifierMatchingGUID(me, M.cdMod) then
            local cdID = nModifier.GetFirstModifierByGUID(me, M.cdMod)
            if cdID ~= nil and cdID ~= kObjIDNone then
                local rem = nModifier.GetRemainingDuration(cdID) or 0.0
                if rem <= M.cdReductionPerCast then
                    nModifier.MarkForDelete(me, cdID)
                    if not nModifier.AgentHasModifierMatchingGUID(me, M.readyMod) then
                        nModifier.RequestModifier(me, me, M.readyMod, myTable.snapshot, 1, kZeroVector, nil)
                    end
                else
                    nModifier.SetRemainingDuration(cdID, rem - M.cdReductionPerCast)
                end
            end
        end
    end
    return true
end

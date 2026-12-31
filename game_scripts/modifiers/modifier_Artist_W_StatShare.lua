modifier_Artist_W_StatShare = nAbility.create()
modifier_Artist_W_StatShare.duration = { 6.0 }
modifier_Artist_W_StatShare.activationType = nActivationType.Unique
modifier_Artist_W_StatShare.deactivationType = nBit.Or(nDeactivationType.OnDuration, nDeactivationType.OnAgentDeath, nDeactivationType.OnAgentDestroyed)
modifier_Artist_W_StatShare.icon = "Heroes/Artist/shared/ui/textures/artistMaster_w_active_full.dds"
modifier_Artist_W_StatShare.localizedGroup = nUtil.SPID("Artist")
modifier_Artist_W_StatShare.localizedName = nUtil.ToGUID("0x0e7820c3")
modifier_Artist_W_StatShare.localizedDescription = nUtil.ToGUID("0x0e7820c4")
modifier_Artist_W_StatShare.descriptors = nDescriptors.IsBuff

modifier_Artist_W_StatShare.statBoostPercent = { 0.04, 0.05, 0.06, 0.07, 0.08 }
modifier_Artist_W_StatShare.topStatExtraPercent = 0.15
modifier_Artist_W_StatShare.tickRate = 0.1
modifier_Artist_W_StatShare.ringEffect = nUtil.GetAsset("artist_butterfly_ring.ServerEventDef")
modifier_Artist_W_StatShare.butterflyEffect = nUtil.GetAsset("artist_butterflyFree.ServerEventDef")
modifier_Artist_W_StatShare.orbitNoun = nUtil.GetAsset("Ability_Artist_Orbit.Noun")
modifier_Artist_W_StatShare.bbWPwr = nUtil.SPID("zeriWPwr")
modifier_Artist_W_StatShare.bbWHst = nUtil.SPID("zeriWHst")
modifier_Artist_W_StatShare.bbWLD  = nUtil.SPID("zeriWLD")
modifier_Artist_W_StatShare.bbWArm = nUtil.SPID("zeriWArm")
modifier_Artist_W_StatShare.bbWMR  = nUtil.SPID("zeriWMR")
modifier_Artist_W_StatShare.bbMPwr = nUtil.SPID("zeriMPwr")
modifier_Artist_W_StatShare.bbMHst = nUtil.SPID("zeriMHst")
modifier_Artist_W_StatShare.bbMLD  = nUtil.SPID("zeriMLD")
modifier_Artist_W_StatShare.bbMArm = nUtil.SPID("zeriMArm")
modifier_Artist_W_StatShare.bbMMR  = nUtil.SPID("zeriMMR")

nAbility.RegisterAbility("modifier_Artist_W_StatShare")

local function museApplyStats(myTable)
    local M = modifier_Artist_W_StatShare
    local tgt = myTable.myObjectID
    local basePct = nAbility.GetRankedValue(M.statBoostPercent, myTable.rank) or 0.04

    -- Exact Vim per unit from Dawngate Basic/Advanced items:
    -- Power: 380/10 = 38.0, Haste: 420/15 = 28.0, Lifedrain: 5000/1.0 (50/1%), Armor: 380/18 = 21.111, MR: 340/20 = 17.0
    local defs = {
        { nAttributeType.Power, "mPower", "aPower", 38.0, M.bbMPwr, M.bbWPwr },
        { nAttributeType.Haste, "mHaste", "aHaste", 28.0, M.bbMHst, M.bbWHst },
        { nAttributeType.LifeDrain, "mLD", "aLD", 5000.0, M.bbMLD, M.bbWLD },
        { nAttributeType.PhysicalDamageReduction, "mArmor", "aArmor", 21.1111, M.bbMArm, M.bbWArm },
        { nAttributeType.MagicalDamageReduction, "mMR", "aMR", 17.0, M.bbMMR, M.bbWMR },
    }
    local rawBonuses = {}
    local bestIdx = 0
    local bestVim = 0.0
    for i, d in ipairs(defs) do
        local aType = d[1]
        local prevAdd = myTable[d[3]] or 0.0
        local pAdd = (nAgent.GetBlackboardData_Int(tgt, d[6]) or 0) / 10000.0
        local total = nAttribute.GetAttributeValue(tgt, aType) or 0.0
        local base = nAttribute.GetBaseAttributeValue(tgt, aType) or 0.0
        local raw = (total - prevAdd - pAdd) - base
        if raw < 0.0 then raw = 0.0 end
        rawBonuses[i] = raw
        local vim = raw * d[4]
        if vim > bestVim then
            bestVim = vim
            bestIdx = i
        end
    end
    for i, d in ipairs(defs) do
        local aType = d[1]
        local pct = basePct
        if i == bestIdx and bestVim > 0.0 then
            pct = pct + M.topStatExtraPercent
        end
        local newAdd = rawBonuses[i] * pct
        if myTable[d[2]] == nil then
            myTable[d[2]] = nAttribute.AddAttributeModifier(tgt, aType, newAdd, nAttributeOp.kAdd)
        else
            nAttribute.UpdateAttributeModifier(tgt, myTable[d[2]], newAdd)
        end
        myTable[d[3]] = newAdd
        nAgent.SetBlackboardData_Int(tgt, d[5], math.floor(newAdd * 10000.0 + 0.5), nPlayerMessageSendType.NoPlayers)
    end
end

modifier_Artist_W_StatShare[nAbilityFns.TranslateToken] = function(myTable)
    local M = modifier_Artist_W_StatShare
    if myTable.token == "statBoostPercent" then
        return (nAbility.GetRankedValue(M.statBoostPercent, myTable.rank) or 0.04) * 100.0
    elseif myTable.token == "topStatExtraPercent" then
        return M.topStatExtraPercent * 100.0
    end
    return 0.0
end

modifier_Artist_W_StatShare[nAbilityFns.Activate] = function(myTable)
    local M = modifier_Artist_W_StatShare
    local tgt = myTable.myObjectID
    myTable.ringIdx = nEffect.CreateEffect(true, M.ringEffect, tgt, kZeroVector, kZeroVector, myTable.myCasterID, myTable.myCasterTeam, 0.0, kObjIDNone, kZeroVector, 0.0)
    local spawnPos = nPetUtils.GetSpawnPositionOffsetFromParent(tgt, 60.0, 3.0)
    myTable.orb = nObjectManager.CreateObject(M.orbitNoun, myTable.myTeam, spawnPos, kIdentityQuaternion, 1.0, tgt)
    if myTable.orb ~= nil and myTable.orb ~= kObjIDNone then
        nGameObject.SetOwnerID(myTable.orb, tgt)
        myTable.bflyIdx = nEffect.CreateEffect(true, M.butterflyEffect, myTable.orb, kZeroVector, kZeroVector, myTable.myCasterID, myTable.myCasterTeam, 0.0, kObjIDNone, kZeroVector, 0.0)
    end
    museApplyStats(myTable)
end

modifier_Artist_W_StatShare[nAbilityFns.Tick] = function(myTable)
    local M = modifier_Artist_W_StatShare
    while true do
        nThread.WaitForXSeconds(M.tickRate, myTable.snapshot)
        museApplyStats(myTable)
    end
end

modifier_Artist_W_StatShare[nAbilityFns.Deactivate] = function(myTable)
    local M = modifier_Artist_W_StatShare
    local tgt = myTable.myObjectID
    local keys = { "mPower", "mHaste", "mLD", "mArmor", "mMR" }
    for _, k in ipairs(keys) do
        if myTable[k] ~= nil then
            nAttribute.RemoveAttributeModifier(tgt, myTable[k])
            myTable[k] = nil
        end
    end
    if nGameObject.Exists(tgt) and M.bbMPwr ~= nil then
        local bbs = { M.bbMPwr, M.bbMHst, M.bbMLD, M.bbMArm, M.bbMMR }
        for _, bb in ipairs(bbs) do
            nAgent.SetBlackboardData_Int(tgt, bb, 0, nPlayerMessageSendType.NoPlayers)
        end
    end
    if myTable.ringIdx ~= nil then
        nEffect.DestroyEffect(tgt, false, myTable.ringIdx)
        myTable.ringIdx = nil
    end
    if myTable.orb ~= nil and myTable.orb ~= kObjIDNone then
        if myTable.bflyIdx ~= nil and nGameObject.Exists(myTable.orb) then
            nEffect.DestroyEffect(myTable.orb, false, myTable.bflyIdx)
        end
        myTable.bflyIdx = nil
        nGameObject.MarkForDelete(myTable.orb)
        myTable.orb = nil
    end
end

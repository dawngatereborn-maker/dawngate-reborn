modifier_DG_ParasiteTimer = nAbility.create()
modifier_DG_ParasiteTimer.duration = { 0.0 }
modifier_DG_ParasiteTimer.activationType = nActivationType.Unique
modifier_DG_ParasiteTimer.deactivationType = 0
modifier_DG_ParasiteTimer.maxStackCount = 100000
modifier_DG_ParasiteTimer.localizedGroup = nUtil.SPID("ItemModifiers")
modifier_DG_ParasiteTimer.localizedDescription = nUtil.ToGUID("0x0ef94d99")
modifier_DG_ParasiteTimer.selfMod = nUtil.SPID("modifier_DG_ParasiteTimer")
modifier_DG_ParasiteTimer.predatorMod = nUtil.SPID("modifier_Role_Predator")
modifier_DG_ParasiteTimer.workerAsset = nUtil.GetAsset("Titan_Node_Follower.Noun")

nAbility.RegisterAbility("modifier_DG_ParasiteTimer")

modifier_DG_ParasiteTimer[nAbilityFns.Tick] = function(self)
    nThread.WaitForever()
end

-- Comeback mechanic #2b: Minion, jungle creature, and Spirit Well worker catch-up XP
-- (+10% at 2 levels below enemy team's average level, +20% at 3+ levels behind, 0% at 1 behind)
modifier_DG_ParasiteTimer[nAbilityFns.OnGrantXP] = function(self)
    local M = modifier_DG_ParasiteTimer
    local amt = self.grantXPAmount or 0.0
    if amt <= 0.0 then return amt end
    local tgt = self.grantXPTarget
    if tgt == nil or tgt == kObjIDNone or not nGameObject.Exists(tgt) then
        return amt
    end
    if nPlayer.IsPlayerControlledObject(tgt) or nGameObject.IsStructure(tgt) then
        return amt
    end
    local isEligible = nGameObject.IsMinion(tgt)
        or nGameObject.IsCreep(tgt)
        or (nGameObject.GetAssetFromObject(tgt) == M.workerAsset)
    if not isEligible then
        return amt
    end
    local me = self.myObjectID
    if me == nil or me == kObjIDNone or not nGameObject.Exists(me) then
        return amt
    end
    local myTeam = nGameObject.GetTeam(me)
    local myLvl = nGameObject.GetPlayerLevel(me) or 1
    local pids = nPlayer.GetPlayerIds()
    if pids == nil then return amt end
    local eSum = 0.0
    local eCnt = 0
    for _, pid in ipairs(pids) do
        local shaper = nPlayer.GetPlayerControlledObjectID(pid)
        if shaper ~= nil and shaper ~= kObjIDNone and nGameObject.Exists(shaper) then
            if nGameObject.GetTeam(shaper) ~= myTeam then
                local lvl = nGameObject.GetPlayerLevel(shaper) or 1
                eSum = eSum + lvl
                eCnt = eCnt + 1
            end
        end
    end
    if eCnt <= 0 then return amt end
    local diff = (eSum / eCnt) - myLvl
    if diff >= 3.0 then
        return amt * 1.20
    elseif diff >= 2.0 then
        return amt * 1.10
    end
    return amt
end

-- Comeback mechanic #3b: Disable shutdown bounties on the losing team
-- (losing team = behind by >= 15% of leading team's total Vim with a 3,000 Vim minimum)
modifier_DG_ParasiteTimer[nAbilityFns.OnGrantGold] = function(self)
    local M = modifier_DG_ParasiteTimer
    local amt = self.grantGoldAmount or 0.0
    if amt <= 210.0 then return amt end
    local tgt = self.grantGoldTarget
    if tgt == nil or tgt == kObjIDNone or not nGameObject.Exists(tgt) then
        return amt
    end
    if not nPlayer.IsPlayerControlledObject(tgt) then
        return amt
    end
    local me = self.myObjectID
    if me == nil or me == kObjIDNone or not nGameObject.Exists(me) then
        return amt
    end
    local myTeam = nGameObject.GetTeam(me)
    local tgtTeam = nGameObject.GetTeam(tgt)
    if tgtTeam == myTeam then return amt end
    local pids = nPlayer.GetPlayerIds()
    if pids == nil then return amt end
    local leadVim = 0.0
    local loseVim = 0.0
    for _, pid in ipairs(pids) do
        local shaper = nPlayer.GetPlayerControlledObjectID(pid)
        if shaper ~= nil and shaper ~= kObjIDNone and nGameObject.Exists(shaper) then
            local g = nPlayer.GetPlayerTotalGold(pid) or 0.0
            local t = nGameObject.GetTeam(shaper)
            if t == myTeam then
                leadVim = leadVim + g
            elseif t == tgtTeam then
                loseVim = loseVim + g
            end
        end
    end
    local deficit = leadVim - loseVim
    if deficit >= 3000.0 and deficit >= (leadVim * 0.15) then
        local isPred = nModifier.AgentHasModifierMatchingGUID(me, M.predatorMod)
        local isKiller = (self.grantGoldKiller == me)
        local cap = isKiller and (isPred and 450.0 or 300.0) or (isPred and 420.0 or 210.0)
        if amt > cap then
            return cap
        end
    end
    return amt
end

modifier_DG_ParasiteTimer[nAbilityFns.TranslateToken] = function(self)
    local M = modifier_DG_ParasiteTimer
    self.translatedToken = 0
    if self.token == "s" and nModifier ~= nil and nModifier.GetFirstModifierByGUID ~= nil then
        local me = self.myObjectID
        if me ~= nil and me ~= kObjIDNone then
            local modID = nModifier.GetFirstModifierByGUID(me, M.selfMod)
            if modID ~= nil and modID ~= kObjIDNone then
                local s = nModifier.GetStackCount(modID) or 0
                if s > 1 then
                    self.translatedToken = s - 1
                end
            end
        end
    end
    return self.translatedToken
end

modifier_DG_ParasiteTimer[nAbilityFns.OnDealtDamage] = function(self)
    if dgsim_mapfix ~= nil and dgsim_mapfix.OnMusicDamage ~= nil then
        dgsim_mapfix.OnMusicDamage(self.myObjectID, self.dealtDamageTarget, self.dealtDamageDamage)
    end
    return true
end

modifier_DG_ParasiteTimer[nAbilityFns.OnTookDamage] = function(self)
    if dgsim_mapfix ~= nil and dgsim_mapfix.OnMusicDamage ~= nil then
        dgsim_mapfix.OnMusicDamage(self.myObjectID, self.tookDamageAttacker, self.tookDamageDamage)
    end
    return true
end

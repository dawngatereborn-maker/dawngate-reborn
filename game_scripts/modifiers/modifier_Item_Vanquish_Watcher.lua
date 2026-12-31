modifier_Item_Vanquish_Watcher = nAbility.create()
modifier_Item_Vanquish_Watcher.duration = { 0.0 }
modifier_Item_Vanquish_Watcher.activationType = nActivationType.Unique
modifier_Item_Vanquish_Watcher.deactivationType = 0
modifier_Item_Vanquish_Watcher.descriptors = nDescriptors.IsPassive
modifier_Item_Vanquish_Watcher.vanquishAbility = nUtil.SPID("ability_Item_Vanquish")
modifier_Item_Vanquish_Watcher.vanquishBuff = nUtil.SPID("modifier_Item_Vanquish_Buff")
modifier_Item_Vanquish_Watcher.parasiteTimerMod = nUtil.SPID("modifier_DG_ParasiteTimer")
modifier_Item_Vanquish_Watcher.campTimerMods = {
    nUtil.SPID("modifier_DG_CampTimer1"),
    nUtil.SPID("modifier_DG_CampTimer2"),
    nUtil.SPID("modifier_DG_CampTimer3"),
    nUtil.SPID("modifier_DG_CampTimer4"),
    nUtil.SPID("modifier_DG_CampTimer5"),
    nUtil.SPID("modifier_DG_CampTimer6"),
    nUtil.SPID("modifier_DG_CampTimer7"),
    nUtil.SPID("modifier_DG_CampTimer8"),
    nUtil.SPID("modifier_DG_CampTimer9"),
    nUtil.SPID("modifier_DG_CampTimer10"),
    nUtil.SPID("modifier_DG_CampTimer11"),
}
-- Exact 22 SM_Map_v5 jungle camps (camp_timers=noun: buff 90/300, boar 210/300, small 90/180)
modifier_Item_Vanquish_Watcher.campDefs = {
    { x =   68.0, y = -165.6, first =  90, respawn = 300 },
    { x =  -67.6, y =  165.9, first =  90, respawn = 300 },
    { x =  -59.4, y =  -57.4, first =  90, respawn = 300 },
    { x =   59.0, y =   58.7, first =  90, respawn = 300 },
    { x = -169.1, y =   61.5, first =  90, respawn = 300 },
    { x =  167.5, y =  -62.7, first =  90, respawn = 300 },
    { x =  176.1, y = -147.5, first = 210, respawn = 300 },
    { x = -175.8, y =  147.9, first = 210, respawn = 300 },
    { x =   65.7, y = -132.2, first =  90, respawn = 180 },
    { x =  -65.0, y =  130.7, first =  90, respawn = 180 },
    { x =   -4.8, y = -163.7, first =  90, respawn = 180 },
    { x =    4.4, y =  164.7, first =  90, respawn = 180 },
    { x =   54.1, y =   88.0, first =  90, respawn = 180 },
    { x =  -54.4, y =  -88.7, first =  90, respawn = 180 },
    { x =  -67.4, y =    3.3, first =  90, respawn = 180 },
    { x =   67.6, y =   -3.2, first =  90, respawn = 180 },
    { x =   86.4, y =   52.5, first =  90, respawn = 180 },
    { x =  -87.5, y =  -52.6, first =  90, respawn = 180 },
    { x =  170.3, y =    8.9, first =  90, respawn = 180 },
    { x = -170.9, y =   -9.4, first =  90, respawn = 180 },
    { x = -219.8, y =   76.9, first =  90, respawn = 180 },
    { x =  221.0, y =  -76.5, first =  90, respawn = 180 },
}

nAbility.RegisterAbility("modifier_Item_Vanquish_Watcher")

function modifier_Item_Vanquish_Watcher.ComputeParasiteRemaining()
    local st = _G.dgsim_parasite_timer
    if st == nil then
        st = { seen = false, born = false, respawnAt = 0.0, activeDeath = false }
        _G.dgsim_parasite_timer = st
    end
    local para = (nDirector ~= nil and nDirector.GetParasiteID ~= nil) and nDirector.GetParasiteID() or kObjIDNone
    local paraExists = (para ~= nil and para ~= kObjIDNone and nGameObject.Exists(para))
    if paraExists then
        st.seen = true
    end
    if not st.seen then
        return 0
    end
    local now = (nGameSimulator ~= nil and nGameSimulator.GetMatchTime ~= nil) and nGameSimulator.GetMatchTime() or 0.0
    if now < 0.0 then now = 0.0 end

    -- Fallback if ability_Parasite_Death hook wasn't active yet
    if st.born and paraExists and not st.activeDeath then
        local alive = nGameObject.IsAlive(para)
        if not alive and st.respawnAt <= 0.0 then
            local rt = (ability_Parasite_Death ~= nil and ability_Parasite_Death.respawnTime) or 300.0
            st.respawnAt = now + rt
        elseif alive and st.respawnAt > 0.0 then
            st.respawnAt = 0.0
        end
    end

    -- Case 1: Dead and waiting to respawn (any stage 1/2/3)
    if st.activeDeath or st.respawnAt > 0.0 then
        local rem = math.ceil(st.respawnAt - now)
        if rem <= 0 then
            if not st.activeDeath then
                st.respawnAt = 0.0
            end
            return 0
        end
        return rem
    end

    -- Case 2: Initial spawn before first birth at rankOneTime (300s = 5:00)
    if not st.born then
        local rankOne = (modifier_Parasite_Passive_RankUpTimer ~= nil and modifier_Parasite_Passive_RankUpTimer.rankOneTime) or 300.0
        local hidden = 0.0
        if paraExists and nAttribute ~= nil and nAttributeType ~= nil and nAttributeType.HideHealthBar ~= nil then
            hidden = nAttribute.GetAttributeValue(para, nAttributeType.HideHealthBar) or 0.0
        end
        if (now >= rankOne and hidden <= 0.0) or (hidden <= 0.0 and now > 10.0) then
            st.born = true
            return 0
        end
        local rem = math.ceil(rankOne - now)
        if rem > rankOne then rem = math.ceil(rankOne) end
        if rem <= 0 then
            if hidden <= 0.0 then
                st.born = true
            end
            return 0
        end
        return rem
    end

    -- Case 3: Alive and hatched (including Stage 1->2 and Stage 2->3 upgrades)
    return 0
end

function modifier_Item_Vanquish_Watcher.SyncParasiteTimer()
    local M = modifier_Item_Vanquish_Watcher
    local paraGuid = M.parasiteTimerMod
    local rem = M.ComputeParasiteRemaining()
    local wantStacks = rem + 1
    local pids = nPlayer.GetPlayerIds()
    if pids == nil then return end
    for _, pid in ipairs(pids) do
        local shaper = nPlayer.GetPlayerControlledObjectID(pid)
        if shaper ~= nil and shaper ~= kObjIDNone and nGameObject.Exists(shaper) then
            local pMod = nModifier.GetFirstModifierByGUID(shaper, paraGuid)
            if pMod == nil or pMod == kObjIDNone then
                if nGameObject.IsAlive(shaper) then
                    local snap = nAttribute.CreateAttributeSnapshot_FromObject(shaper, kObjIDNone)
                    nModifier.RequestModifier(shaper, shaper, paraGuid, snap, 1, kZeroVector, nil)
                    nAttribute.RemoveAttributeSnapshot(snap)
                    pMod = nModifier.GetFirstModifierByGUID(shaper, paraGuid)
                end
            end
            if pMod ~= nil and pMod ~= kObjIDNone then
                local cur = nModifier.GetStackCount(pMod) or 0
                if cur ~= wantStacks then
                    nModifier.SetStackCount(pMod, wantStacks)
                end
            end
        end
    end
end

function modifier_Item_Vanquish_Watcher.SyncJungleTimers()
    local M = modifier_Item_Vanquish_Watcher
    local pst = _G.dgsim_parasite_timer
    if pst == nil or not pst.seen then return end

    local defs = M.campDefs
    local nCamps = #defs
    local st = _G.dgsim_jungle_timers
    if st == nil then
        st = { camps = {}, creepCamp = {} }
        for i = 1, nCamps do
            st.camps[i] = { state = 0, respawn1 = 0.0, respawn2 = 0.0, lastVis1 = false, lastVis2 = false, lastIds = nil }
        end
        _G.dgsim_jungle_timers = st
    end

    local now = (nGameSimulator ~= nil and nGameSimulator.GetMatchTime ~= nil) and nGameSimulator.GetMatchTime() or 0.0
    if now < 0.0 then now = 0.0 end

    local liveCnt = {}
    local curVis1 = {}
    local curVis2 = {}
    local curIds = {}
    for i = 1, nCamps do
        liveCnt[i] = 0
        curVis1[i] = false
        curVis2[i] = false
    end

    if nObjectManager ~= nil and nObjectManager.GetObjectIdByIndex ~= nil then
        local seen = {}
        for idx = 0, 1023 do
            local id = nObjectManager.GetObjectIdByIndex(idx)
            if id == nil or id == kObjIDNone then break end
            local key = tostring(id)
            if not seen[key] then
                seen[key] = true
                local aname = nGameObject.GetAssetName(id)
                if aname ~= nil and string.sub(aname, 1, 13) == "Creep_Jungle_" then
                    if nGameObject.IsAlive(id) then
                        local ci = st.creepCamp[key]
                        if ci == nil then
                            local pos = nGameObject.GetPosition(id)
                            if pos ~= nil then
                                local bestD2 = 22.0 * 22.0
                                for i = 1, nCamps do
                                    local dx = pos.x - defs[i].x
                                    local dy = pos.y - defs[i].y
                                    local d2 = dx * dx + dy * dy
                                    if d2 <= bestD2 then
                                        bestD2 = d2
                                        ci = i
                                    end
                                end
                                if ci ~= nil then
                                    st.creepCamp[key] = ci
                                end
                            end
                        end
                        if ci ~= nil then
                            liveCnt[ci] = liveCnt[ci] + 1
                            local lst = curIds[ci]
                            if lst == nil then
                                lst = {}
                                curIds[ci] = lst
                            end
                            lst[#lst + 1] = id
                            if nGameObject.IsVisibleToTeam ~= nil then
                                if nGameObject.IsVisibleToTeam(id, 1) then curVis1[ci] = true end
                                if nGameObject.IsVisibleToTeam(id, 2) then curVis2[ci] = true end
                            end
                        end
                    end
                end
            end
        end
    end

    local rem1 = {}
    local rem2 = {}
    for i = 1, nCamps do
        local cs = st.camps[i]
        local cd = defs[i]
        if liveCnt[i] > 0 then
            cs.state = 1
            cs.respawn1 = 0.0
            cs.respawn2 = 0.0
            cs.lastVis1 = curVis1[i]
            cs.lastVis2 = curVis2[i]
            cs.lastIds = curIds[i]
            rem1[i] = 0
            rem2[i] = 0
        else
            if cs.state == 1 then
                cs.state = 2
                local saw1 = cs.lastVis1
                local saw2 = cs.lastVis2
                if cs.lastIds ~= nil then
                    for _, oid in ipairs(cs.lastIds) do
                        if nGameObject.Exists(oid) and nGameObject.IsVisibleToTeam ~= nil then
                            if nGameObject.IsVisibleToTeam(oid, 1) then saw1 = true end
                            if nGameObject.IsVisibleToTeam(oid, 2) then saw2 = true end
                        end
                        st.creepCamp[tostring(oid)] = nil
                    end
                    cs.lastIds = nil
                end
                cs.lastVis1 = false
                cs.lastVis2 = false
                cs.respawn1 = saw1 and (now + cd.respawn) or 0.0
                cs.respawn2 = saw2 and (now + cd.respawn) or 0.0
            elseif cs.state == 0 and now >= cd.first + 5.0 then
                cs.state = 2
            end

            if cs.state == 0 then
                local r = math.ceil(cd.first - now)
                if r > cd.first then r = cd.first end
                if r < 0 then r = 0 end
                if r > 511 then r = 511 end
                rem1[i] = r
                rem2[i] = r
            else
                local r1 = 0
                if cs.respawn1 > 0.0 then
                    r1 = math.ceil(cs.respawn1 - now)
                    if r1 <= 0 then
                        r1 = 0
                        cs.respawn1 = 0.0
                    elseif r1 > 511 then
                        r1 = 511
                    end
                end
                local r2 = 0
                if cs.respawn2 > 0.0 then
                    r2 = math.ceil(cs.respawn2 - now)
                    if r2 <= 0 then
                        r2 = 0
                        cs.respawn2 = 0.0
                    elseif r2 > 511 then
                        r2 = 511
                    end
                end
                rem1[i] = r1
                rem2[i] = r2
            end
        end
    end

    local pack1 = {}
    local pack2 = {}
    for k = 1, 11 do
        local a = 2 * k - 1
        local b = 2 * k
        pack1[k] = rem1[a] + rem1[b] * 512 + 1
        pack2[k] = rem2[a] + rem2[b] * 512 + 1
    end

    local mods = M.campTimerMods
    local pids = nPlayer.GetPlayerIds()
    if pids == nil then return end
    for _, pid in ipairs(pids) do
        local shaper = nPlayer.GetPlayerControlledObjectID(pid)
        if shaper ~= nil and shaper ~= kObjIDNone and nGameObject.Exists(shaper) then
            local team = (nGameObject.GetTeam ~= nil) and nGameObject.GetTeam(shaper) or 0
            local pack = (team == 1) and pack1 or ((team == 2) and pack2 or nil)
            if pack ~= nil then
                local alive = nGameObject.IsAlive(shaper)
                for k = 1, 11 do
                    local mGuid = mods[k]
                    local mId = nModifier.GetFirstModifierByGUID(shaper, mGuid)
                    if (mId == nil or mId == kObjIDNone) and alive then
                        local snap = nAttribute.CreateAttributeSnapshot_FromObject(shaper, kObjIDNone)
                        nModifier.RequestModifier(shaper, shaper, mGuid, snap, 1, kZeroVector, nil)
                        nAttribute.RemoveAttributeSnapshot(snap)
                        mId = nModifier.GetFirstModifierByGUID(shaper, mGuid)
                    end
                    if mId ~= nil and mId ~= kObjIDNone then
                        local cur = nModifier.GetStackCount(mId) or 0
                        local want = pack[k]
                        if cur ~= want then
                            nModifier.SetStackCount(mId, want)
                        end
                    end
                end
            end
        end
    end
end

modifier_Item_Vanquish_Watcher[nAbilityFns.Tick] = function(self)
    local M = modifier_Item_Vanquish_Watcher
    local vanqGuid = M.vanquishAbility
    local buffGuid = M.vanquishBuff
    while true do
        local pids = nPlayer.GetPlayerIds()
        if pids ~= nil then
            for _, pid in ipairs(pids) do
                local shaper = nPlayer.GetPlayerControlledObjectID(pid)
                if shaper ~= nil and shaper ~= kObjIDNone and nGameObject.Exists(shaper) and nGameObject.IsAlive(shaper) then
                    local hasVanq =
                        (nAbility.GetAbilityGUIDFromSlot(shaper, nAbilitySlot.Spell1, nAbilityGUIDLookupType.Current) == vanqGuid)
                        or (nAbility.GetAbilityGUIDFromSlot(shaper, nAbilitySlot.Spell2, nAbilityGUIDLookupType.Current) == vanqGuid)
                        or (nAbility.GetAbilityGUIDFromSlot(shaper, nAbilitySlot.Spell3, nAbilityGUIDLookupType.Current) == vanqGuid)
                    if hasVanq and not nModifier.AgentHasModifierMatchingGUID(shaper, buffGuid) then
                        local snap = nAttribute.CreateAttributeSnapshot_FromObject(shaper, kObjIDNone)
                        nModifier.RequestModifier(shaper, shaper, buffGuid, snap, 1, kZeroVector, nil)
                        nAttribute.RemoveAttributeSnapshot(snap)
                    end
                end
            end
        end
        M.SyncParasiteTimer()
        M.SyncJungleTimers()
        nThread.WaitForXSeconds(0.25)
    end
end

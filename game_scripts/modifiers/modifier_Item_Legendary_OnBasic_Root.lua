modifier_Item_Legendary_OnBasic_Root = nAbility.create()
modifier_Item_Legendary_OnBasic_Root.duration = { 0.0 }
modifier_Item_Legendary_OnBasic_Root.activationType = nActivationType.Unique
modifier_Item_Legendary_OnBasic_Root.deactivationType = nDeactivationType.OnAgentDestroyed
modifier_Item_Legendary_OnBasic_Root.descriptors = nBit.Or(nDescriptors.IsTrueDamage, nDescriptors.IsItem)
modifier_Item_Legendary_OnBasic_Root.localizedGroup = nUtil.SPID("ItemModifiers")
modifier_Item_Legendary_OnBasic_Root.localizedName = nUtil.ToGUID("0x0fb5ce8d")
modifier_Item_Legendary_OnBasic_Root.localizedDescription = nUtil.ToGUID("0x0fb5ce8e")
modifier_Item_Legendary_OnBasic_Root.watcherMod = nUtil.SPID("modifier_Item_Legendary_OnBasic_Root_Counter")
modifier_Item_Legendary_OnBasic_Root.markMod = nUtil.SPID("modifier_Item_Legendary_OnBasic_Root_Root")
modifier_Item_Legendary_OnBasic_Root.cooldownTimer = nUtil.SPID("timer_Item_Legendary_OnBasic_Root_Cooldown")
modifier_Item_Legendary_OnBasic_Root.effectCooldown = 12.0
modifier_Item_Legendary_OnBasic_Root.markDuration = 4.0
modifier_Item_Legendary_OnBasic_Root.percentMaxHealth = 4.0

nAbility.RegisterAbility("modifier_Item_Legendary_OnBasic_Root")

modifier_Item_Legendary_OnBasic_Root[nAbilityFns.TranslateToken] = function(self)
    local M = modifier_Item_Legendary_OnBasic_Root
    local tok = self.token
    local val = 0.0
    if tok == "cooldown" then
        val = M.effectCooldown
    elseif tok == "duration" then
        val = M.markDuration
    elseif tok == "percentMaxHealth" then
        val = M.percentMaxHealth
    end
    self.translatedToken = val
    return val
end

modifier_Item_Legendary_OnBasic_Root[nAbilityFns.Tick] = function(self)
    local M = modifier_Item_Legendary_OnBasic_Root
    while true do
        local me = self.myObjectID
        if me ~= nil and me ~= kObjIDNone and nGameObject.Exists(me) then
            local myTeam = nGameObject.GetTeam(me)
            local pids = nPlayer.GetPlayerIds()
            if pids ~= nil then
                for _, pid in ipairs(pids) do
                    local enemy = nPlayer.GetPlayerControlledObjectID(pid)
                    if enemy ~= nil and enemy ~= kObjIDNone and enemy ~= me
                       and nGameObject.Exists(enemy) and nGameObject.IsAlive(enemy)
                       and nGameObject.GetTeam(enemy) ~= myTeam then
                        local w = nModifier.GetFirstModifierByGUIDAndCaster(enemy, M.watcherMod, me)
                        if w == nil or w == kObjIDNone then
                            nModifier.RequestModifier(enemy, me, M.watcherMod, self.snapshot, self.rank, kZeroVector, nil)
                        end
                    end
                end
            end
        end
        nThread.WaitForXSeconds(0.5)
    end
end

modifier_Item_Legendary_OnBasic_Root[nAbilityFns.Deactivate] = function(self)
    local M = modifier_Item_Legendary_OnBasic_Root
    local me = self.myObjectID
    if me == nil or me == kObjIDNone then return end
    local pids = nPlayer.GetPlayerIds()
    if pids == nil then return end
    for _, pid in ipairs(pids) do
        local enemy = nPlayer.GetPlayerControlledObjectID(pid)
        if enemy ~= nil and enemy ~= kObjIDNone and nGameObject.Exists(enemy) then
            local w = nModifier.GetFirstModifierByGUIDAndCaster(enemy, M.watcherMod, me)
            if w ~= nil and w ~= kObjIDNone then
                nModifier.MarkForDelete(enemy, w)
            end
        end
    end
end

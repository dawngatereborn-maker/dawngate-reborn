modifier_Item_Vanquish_Buff = nAbility.create()
modifier_Item_Vanquish_Buff.duration = { 0.0 }
modifier_Item_Vanquish_Buff.activationType = nActivationType.Unique
modifier_Item_Vanquish_Buff.deactivationType = 0
modifier_Item_Vanquish_Buff.maxStackCount = 10000
modifier_Item_Vanquish_Buff.descriptors = nDescriptors.IsBuff
modifier_Item_Vanquish_Buff.icon = "UI/Icons/ShopIcons/textures/Spell_Vanquish.dds"
modifier_Item_Vanquish_Buff.localizedGroup = nUtil.SPID("ItemModifiers")
modifier_Item_Vanquish_Buff.localizedName = nUtil.ToGUID("0x0ef94d7e")
modifier_Item_Vanquish_Buff.localizedDescription = nUtil.ToGUID("0x0ef94d7f")
modifier_Item_Vanquish_Buff.baseDamage = 300.0
modifier_Item_Vanquish_Buff.damagePerLevel = 30.0
modifier_Item_Vanquish_Buff.selfMod = nUtil.SPID("modifier_Item_Vanquish_Buff")
modifier_Item_Vanquish_Buff.vanquishAbility = nUtil.SPID("ability_Item_Vanquish")

nAbility.RegisterAbility("modifier_Item_Vanquish_Buff")

function modifier_Item_Vanquish_Buff.ComputeDamage(obj)
    local M = modifier_Item_Vanquish_Buff
    local base = (ability_Item_Vanquish and ability_Item_Vanquish.baseDamage) or M.baseDamage
    local perLvl = (ability_Item_Vanquish and ability_Item_Vanquish.damagePerLevel) or M.damagePerLevel
    local lvl = 1
    if obj ~= nil and obj ~= kObjIDNone and nGameObject ~= nil and nGameObject.GetPlayerLevel ~= nil then
        local l = nGameObject.GetPlayerLevel(obj)
        if l ~= nil and l > 0 then
            lvl = l
        end
    end
    return math.floor(base + perLvl * lvl + 0.5)
end

function modifier_Item_Vanquish_Buff.HasVanquish(obj)
    local g = modifier_Item_Vanquish_Buff.vanquishAbility
    if nAbility.GetAbilityGUIDFromSlot(obj, nAbilitySlot.Spell1, nAbilityGUIDLookupType.Current) == g then return true end
    if nAbility.GetAbilityGUIDFromSlot(obj, nAbilitySlot.Spell2, nAbilityGUIDLookupType.Current) == g then return true end
    if nAbility.GetAbilityGUIDFromSlot(obj, nAbilitySlot.Spell3, nAbilityGUIDLookupType.Current) == g then return true end
    return false
end

function modifier_Item_Vanquish_Buff.UpdateStacks(self)
    local M = modifier_Item_Vanquish_Buff
    local me = self.myObjectID
    if me == nil or me == kObjIDNone then return end
    local dmg = M.ComputeDamage(me)
    local modID = nModifier.GetFirstModifierByGUID(me, M.selfMod)
    local targetMod = (modID ~= nil and modID ~= kObjIDNone) and modID or kObjIDNone
    local cur = (targetMod ~= kObjIDNone) and (nModifier.GetStackCount(targetMod) or 0) or (self.lastVanqDmg or 0)
    if cur ~= dmg then
        self.lastVanqDmg = dmg
        nModifier.SetStackCount(targetMod, dmg)
    end
end

modifier_Item_Vanquish_Buff[nAbilityFns.TranslateToken] = function(self)
    local M = modifier_Item_Vanquish_Buff
    self.translatedToken = 0
    if self.token == "damage" then
        local me = self.myObjectID
        local dmg = 0
        if me ~= nil and me ~= kObjIDNone and nModifier ~= nil and nModifier.GetFirstModifierByGUID ~= nil then
            local modID = nModifier.GetFirstModifierByGUID(me, M.selfMod)
            if modID ~= nil and modID ~= kObjIDNone then
                local s = nModifier.GetStackCount(modID)
                if s ~= nil and s > 1 then
                    dmg = s
                end
            end
        end
        if dmg <= 1 then
            dmg = M.ComputeDamage(me)
        end
        self.translatedToken = dmg
    end
    return self.translatedToken
end

modifier_Item_Vanquish_Buff[nAbilityFns.Activate] = function(self)
    modifier_Item_Vanquish_Buff.UpdateStacks(self)
end

modifier_Item_Vanquish_Buff[nAbilityFns.Tick] = function(self)
    local M = modifier_Item_Vanquish_Buff
    while true do
        local me = self.myObjectID
        if me == nil or me == kObjIDNone or not nGameObject.Exists(me) then
            nModifier.MarkSelfForDelete()
            return
        end
        if not M.HasVanquish(me) then
            nModifier.MarkSelfForDelete()
            return
        end
        M.UpdateStacks(self)
        nThread.WaitForXSeconds(0.25)
    end
end

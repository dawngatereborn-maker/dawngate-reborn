modifier_DG_CampTimer2 = nAbility.create()
modifier_DG_CampTimer2.duration = { 0.0 }
modifier_DG_CampTimer2.activationType = nActivationType.Unique
modifier_DG_CampTimer2.deactivationType = 0
modifier_DG_CampTimer2.maxStackCount = 1000000
modifier_DG_CampTimer2.localizedGroup = nUtil.SPID("ItemModifiers")
modifier_DG_CampTimer2.localizedDescription = nUtil.ToGUID("0x0ef94d9a")
modifier_DG_CampTimer2.mods = {
    c1  = nUtil.SPID("modifier_DG_CampTimer1"),
    c2  = nUtil.SPID("modifier_DG_CampTimer2"),
    c3  = nUtil.SPID("modifier_DG_CampTimer3"),
    c4  = nUtil.SPID("modifier_DG_CampTimer4"),
    c5  = nUtil.SPID("modifier_DG_CampTimer5"),
    c6  = nUtil.SPID("modifier_DG_CampTimer6"),
    c7  = nUtil.SPID("modifier_DG_CampTimer7"),
    c8  = nUtil.SPID("modifier_DG_CampTimer8"),
    c9  = nUtil.SPID("modifier_DG_CampTimer9"),
    c10 = nUtil.SPID("modifier_DG_CampTimer10"),
    c11 = nUtil.SPID("modifier_DG_CampTimer11"),
}

nAbility.RegisterAbility("modifier_DG_CampTimer2")

modifier_DG_CampTimer2[nAbilityFns.Tick] = function(self)
    nThread.WaitForever()
end

modifier_DG_CampTimer2[nAbilityFns.TranslateToken] = function(self)
    local M = modifier_DG_CampTimer2
    self.translatedToken = 0
    local mGuid = M.mods[self.token]
    if mGuid ~= nil and nModifier ~= nil and nModifier.GetFirstModifierByGUID ~= nil then
        local me = self.myObjectID
        if me ~= nil and me ~= kObjIDNone then
            local modID = nModifier.GetFirstModifierByGUID(me, mGuid)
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

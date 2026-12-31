modifier_DG_CampTimer10 = nAbility.create()
modifier_DG_CampTimer10.duration = { 0.0 }
modifier_DG_CampTimer10.activationType = nActivationType.Unique
modifier_DG_CampTimer10.deactivationType = 0
modifier_DG_CampTimer10.maxStackCount = 1000000

nAbility.RegisterAbility("modifier_DG_CampTimer10")

modifier_DG_CampTimer10[nAbilityFns.Tick] = function(self)
    nThread.WaitForever()
end

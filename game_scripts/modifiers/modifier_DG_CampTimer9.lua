modifier_DG_CampTimer9 = nAbility.create()
modifier_DG_CampTimer9.duration = { 0.0 }
modifier_DG_CampTimer9.activationType = nActivationType.Unique
modifier_DG_CampTimer9.deactivationType = 0
modifier_DG_CampTimer9.maxStackCount = 1000000

nAbility.RegisterAbility("modifier_DG_CampTimer9")

modifier_DG_CampTimer9[nAbilityFns.Tick] = function(self)
    nThread.WaitForever()
end

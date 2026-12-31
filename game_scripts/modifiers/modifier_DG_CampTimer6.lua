modifier_DG_CampTimer6 = nAbility.create()
modifier_DG_CampTimer6.duration = { 0.0 }
modifier_DG_CampTimer6.activationType = nActivationType.Unique
modifier_DG_CampTimer6.deactivationType = 0
modifier_DG_CampTimer6.maxStackCount = 1000000

nAbility.RegisterAbility("modifier_DG_CampTimer6")

modifier_DG_CampTimer6[nAbilityFns.Tick] = function(self)
    nThread.WaitForever()
end

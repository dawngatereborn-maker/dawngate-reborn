modifier_DG_CampTimer5 = nAbility.create()
modifier_DG_CampTimer5.duration = { 0.0 }
modifier_DG_CampTimer5.activationType = nActivationType.Unique
modifier_DG_CampTimer5.deactivationType = 0
modifier_DG_CampTimer5.maxStackCount = 1000000

nAbility.RegisterAbility("modifier_DG_CampTimer5")

modifier_DG_CampTimer5[nAbilityFns.Tick] = function(self)
    nThread.WaitForever()
end

modifier_DG_CampTimer8 = nAbility.create()
modifier_DG_CampTimer8.duration = { 0.0 }
modifier_DG_CampTimer8.activationType = nActivationType.Unique
modifier_DG_CampTimer8.deactivationType = 0
modifier_DG_CampTimer8.maxStackCount = 1000000

nAbility.RegisterAbility("modifier_DG_CampTimer8")

modifier_DG_CampTimer8[nAbilityFns.Tick] = function(self)
    nThread.WaitForever()
end

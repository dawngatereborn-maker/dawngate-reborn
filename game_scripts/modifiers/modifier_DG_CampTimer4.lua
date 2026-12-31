modifier_DG_CampTimer4 = nAbility.create()
modifier_DG_CampTimer4.duration = { 0.0 }
modifier_DG_CampTimer4.activationType = nActivationType.Unique
modifier_DG_CampTimer4.deactivationType = 0
modifier_DG_CampTimer4.maxStackCount = 1000000

nAbility.RegisterAbility("modifier_DG_CampTimer4")

modifier_DG_CampTimer4[nAbilityFns.Tick] = function(self)
    nThread.WaitForever()
end

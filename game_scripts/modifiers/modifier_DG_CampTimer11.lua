modifier_DG_CampTimer11 = nAbility.create()
modifier_DG_CampTimer11.duration = { 0.0 }
modifier_DG_CampTimer11.activationType = nActivationType.Unique
modifier_DG_CampTimer11.deactivationType = 0
modifier_DG_CampTimer11.maxStackCount = 1000000

nAbility.RegisterAbility("modifier_DG_CampTimer11")

modifier_DG_CampTimer11[nAbilityFns.Tick] = function(self)
    nThread.WaitForever()
end

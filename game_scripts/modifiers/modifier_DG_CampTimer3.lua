modifier_DG_CampTimer3 = nAbility.create()
modifier_DG_CampTimer3.duration = { 0.0 }
modifier_DG_CampTimer3.activationType = nActivationType.Unique
modifier_DG_CampTimer3.deactivationType = 0
modifier_DG_CampTimer3.maxStackCount = 1000000

nAbility.RegisterAbility("modifier_DG_CampTimer3")

modifier_DG_CampTimer3[nAbilityFns.Tick] = function(self)
    nThread.WaitForever()
end

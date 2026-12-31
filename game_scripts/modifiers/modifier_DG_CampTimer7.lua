modifier_DG_CampTimer7 = nAbility.create()
modifier_DG_CampTimer7.duration = { 0.0 }
modifier_DG_CampTimer7.activationType = nActivationType.Unique
modifier_DG_CampTimer7.deactivationType = 0
modifier_DG_CampTimer7.maxStackCount = 1000000

nAbility.RegisterAbility("modifier_DG_CampTimer7")

modifier_DG_CampTimer7[nAbilityFns.Tick] = function(self)
    nThread.WaitForever()
end

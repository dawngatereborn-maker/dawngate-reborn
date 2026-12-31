modifier_Artist_E_Lockout = nAbility.create()
modifier_Artist_E_Lockout.activationType = nActivationType.Unique
modifier_Artist_E_Lockout.duration = { 5.0 }
modifier_Artist_E_Lockout.deactivationType = nBit.Or(nDeactivationType.OnDuration, nDeactivationType.OnAgentDeath, nDeactivationType.OnAgentDestroyed)

nAbility.RegisterAbility("modifier_Artist_E_Lockout")

modifier_Artist_E_Lockout[nAbilityFns.Tick] = function(myTable)
    nThread.WaitForever()
end

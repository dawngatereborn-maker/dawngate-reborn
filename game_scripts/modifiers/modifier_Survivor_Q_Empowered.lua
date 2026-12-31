modifier_Survivor_Q_Empowered = nAbility.create()
modifier_Survivor_Q_Empowered.duration = { 3.0 }
modifier_Survivor_Q_Empowered.descriptors = nDescriptors.IsBuff
modifier_Survivor_Q_Empowered.activationType = nActivationType.Unique
modifier_Survivor_Q_Empowered.deactivationType = nBit.Or(nDeactivationType.OnDuration, nDeactivationType.OnAgentDeath)
modifier_Survivor_Q_Empowered.icon = "Heroes/Survivor/shared/ui/textures/survivor_q_active_full.dds"
modifier_Survivor_Q_Empowered.localizedGroup = nUtil.SPID("Survivor")
modifier_Survivor_Q_Empowered.localizedName = nUtil.ToGUID("0x0dc62ead")
modifier_Survivor_Q_Empowered.localizedDescription = nUtil.ToGUID("0x0dc62ef0")
modifier_Survivor_Q_Empowered.bonusDamage = { 10.0, 15.0, 20.0, 25.0, 30.0 }
modifier_Survivor_Q_Empowered.bonusCoefficient = 0.10
modifier_Survivor_Q_Empowered.effect = nUtil.GetAsset("survivor_gouge1_effect.ServerEventDef")

nAbility.RegisterAbility("modifier_Survivor_Q_Empowered")

modifier_Survivor_Q_Empowered[nAbilityFns.Activate] = function(self)
    local M = modifier_Survivor_Q_Empowered
    self.qBloodEffect = nEffect.CreateEffect(true, M.effect, self.myObjectID, kZeroVector, kZeroVector, self.myCasterID, self.myCasterTeam, 0.0, kObjIDNone, kZeroVector, 0.0)
end

modifier_Survivor_Q_Empowered[nAbilityFns.Tick] = function(self)
    nThread.WaitForever()
end

modifier_Survivor_Q_Empowered[nAbilityFns.Deactivate] = function(self)
    if self.qBloodEffect ~= nil and self.qBloodEffect ~= kObjIDNone then
        nEffect.DestroyEffect(self.myObjectID, false, self.qBloodEffect)
        self.qBloodEffect = kObjIDNone
    end
end

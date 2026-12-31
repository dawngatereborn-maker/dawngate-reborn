modifier_Survivor_Q_BleedNext = nAbility.create()
modifier_Survivor_Q_BleedNext.duration = { 6.0 }
modifier_Survivor_Q_BleedNext.descriptors = nDescriptors.IsBuff
modifier_Survivor_Q_BleedNext.activationType = nActivationType.Unique
modifier_Survivor_Q_BleedNext.deactivationType = nBit.Or(nDeactivationType.OnDuration, nDeactivationType.OnAgentDeath)
modifier_Survivor_Q_BleedNext.icon = "Heroes/Survivor/shared/ui/textures/survivor_q_active_full.dds"
modifier_Survivor_Q_BleedNext.localizedGroup = nUtil.SPID("Survivor")
modifier_Survivor_Q_BleedNext.localizedName = nUtil.ToGUID("0x0dc62ef2")
modifier_Survivor_Q_BleedNext.localizedDescription = nUtil.ToGUID("0x0dc62ef1")

nAbility.RegisterAbility("modifier_Survivor_Q_BleedNext")

modifier_Survivor_Q_BleedNext[nAbilityFns.Tick] = function(self)
    nAttribute.AddAttributeModifier(self.myObjectID, nAttributeType.BasicRangeScale, 0.2611, nAttributeOp.kAdd)
    nThread.WaitForever()
end

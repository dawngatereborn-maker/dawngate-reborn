modifier_Artist_Passive_Cooldown = nAbility.create()
modifier_Artist_Passive_Cooldown.activationType = nActivationType.Unique
modifier_Artist_Passive_Cooldown.duration = { 15.0 }
modifier_Artist_Passive_Cooldown.deactivationType = nBit.Or(nDeactivationType.OnDuration, nDeactivationType.OnAgentDeath, nDeactivationType.OnAgentDestroyed)
modifier_Artist_Passive_Cooldown.descriptors = nDescriptors.IsBuff
modifier_Artist_Passive_Cooldown.icon = "Heroes/Dreamer/shared/ui/textures/dreamer_p_active_full.dds"
modifier_Artist_Passive_Cooldown.localizedGroup = nUtil.SPID("Artist")
modifier_Artist_Passive_Cooldown.localizedName = nUtil.ToGUID("0x0e7821e2")
modifier_Artist_Passive_Cooldown.localizedDescription = nUtil.ToGUID("0x0e7821e3")
modifier_Artist_Passive_Cooldown.readyMod = nUtil.SPID("modifier_Artist_Passive_Ready")

nAbility.RegisterAbility("modifier_Artist_Passive_Cooldown")

modifier_Artist_Passive_Cooldown[nAbilityFns.Tick] = function(myTable)
    nThread.WaitForever()
end

modifier_Artist_Passive_Cooldown[nAbilityFns.Deactivate] = function(myTable)
    local M = modifier_Artist_Passive_Cooldown
    if nGameObject.Exists(myTable.myObjectID) and nGameObject.IsAlive(myTable.myObjectID) then
        if not nModifier.AgentHasModifierMatchingGUID(myTable.myObjectID, M.readyMod) then
            nModifier.RequestModifier(myTable.myObjectID, myTable.myObjectID, M.readyMod, myTable.snapshot, 1, kZeroVector, nil)
        end
    end
end

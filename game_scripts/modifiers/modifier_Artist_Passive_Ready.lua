modifier_Artist_Passive_Ready = nAbility.create()
modifier_Artist_Passive_Ready.activationType = nActivationType.Unique
modifier_Artist_Passive_Ready.duration = { 0.0 }
modifier_Artist_Passive_Ready.deactivationType = nBit.Or(nDeactivationType.OnDuration, nDeactivationType.OnAgentDeath, nDeactivationType.OnAgentDestroyed)
modifier_Artist_Passive_Ready.descriptors = nDescriptors.IsBuff
modifier_Artist_Passive_Ready.icon = "Heroes/Dreamer/shared/ui/textures/dreamer_p_active_full.dds"
modifier_Artist_Passive_Ready.localizedGroup = nUtil.SPID("Artist")
modifier_Artist_Passive_Ready.localizedName = nUtil.ToGUID("0x0e7821e0")
modifier_Artist_Passive_Ready.localizedDescription = nUtil.ToGUID("0x0e7821e1")
modifier_Artist_Passive_Ready.brushEffect = nUtil.GetAsset("artist_brush_tip_effect.ServerEventDef")

nAbility.RegisterAbility("modifier_Artist_Passive_Ready")

modifier_Artist_Passive_Ready[nAbilityFns.Activate] = function(myTable)
    local M = modifier_Artist_Passive_Ready
    myTable.effectIdx = nEffect.CreateEffect(true, M.brushEffect, myTable.myObjectID, kZeroVector, kZeroVector, myTable.myCasterID, myTable.myCasterTeam, 0.0, kObjIDNone, kZeroVector, 0.0)
end

modifier_Artist_Passive_Ready[nAbilityFns.Tick] = function(myTable)
    nThread.WaitForever()
end

modifier_Artist_Passive_Ready[nAbilityFns.Deactivate] = function(myTable)
    if myTable.effectIdx ~= nil then
        nEffect.DestroyEffect(myTable.myObjectID, false, myTable.effectIdx)
        myTable.effectIdx = nil
    end
end

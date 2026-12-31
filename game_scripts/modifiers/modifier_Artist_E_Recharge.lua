modifier_Artist_E_Recharge = nAbility.create()
modifier_Artist_E_Recharge.activationType = nActivationType.Unique
modifier_Artist_E_Recharge.duration = { 10.0 }
modifier_Artist_E_Recharge.deactivationType = nBit.Or(nDeactivationType.OnDuration, nDeactivationType.OnAgentDestroyed)
modifier_Artist_E_Recharge.descriptors = nDescriptors.IsBuff
modifier_Artist_E_Recharge.icon = "Heroes/Artist/shared/ui/textures/artistMaster_e_active_full.dds"
modifier_Artist_E_Recharge.localizedGroup = nUtil.SPID("Artist")
modifier_Artist_E_Recharge.localizedName = nUtil.ToGUID("0x0e7821e6")
modifier_Artist_E_Recharge.localizedDescription = nUtil.ToGUID("0x0e7821e7")
modifier_Artist_E_Recharge.chargeMod = nUtil.SPID("modifier_Artist_E_Charges")

nAbility.RegisterAbility("modifier_Artist_E_Recharge")

modifier_Artist_E_Recharge[nAbilityFns.Tick] = function(myTable)
    nThread.WaitForever()
end

modifier_Artist_E_Recharge[nAbilityFns.Deactivate] = function(myTable)
    local M = modifier_Artist_E_Recharge
    if not nGameObject.Exists(myTable.myObjectID) then
        return
    end
    local cur = 0
    if nModifier.AgentHasModifierMatchingGUID(myTable.myObjectID, M.chargeMod) then
        local cid = nModifier.GetFirstModifierByGUID(myTable.myObjectID, M.chargeMod)
        if cid ~= nil and cid ~= kObjIDNone then
            cur = nModifier.GetStackCount(cid) or 0
        end
    end
    if cur < 2 then
        nModifier.RequestModifier(myTable.myObjectID, myTable.myObjectID, M.chargeMod, myTable.snapshot, 1, kZeroVector, nil)
    end
end

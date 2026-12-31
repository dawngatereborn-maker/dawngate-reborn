ability_Artist_R_Prism = nAbility.create()
ability_Artist_R_Prism.cooldown = { 115.0, 100.0, 85.0 }
ability_Artist_R_Prism.castType = nAbilityCastType.Target
ability_Artist_R_Prism.icon = "Heroes/Artist/shared/ui/textures/artistMaster_r_active_full.dds"
ability_Artist_R_Prism.localizedGroup = nUtil.SPID("Artist")
ability_Artist_R_Prism.localizedName = nUtil.ToGUID("0x0e7820c9")
ability_Artist_R_Prism.localizedDescription = nUtil.ToGUID("0x0e7820ca")
ability_Artist_R_Prism.localizedShortDescription = nUtil.ToGUID("0x0e4c9923")
ability_Artist_R_Prism.interfaceType = nAbilityInterfaceType.CreatureTarget
ability_Artist_R_Prism.targetType = nBit.Or(nTargetType.AllyPlayers, nTargetType.Self)
ability_Artist_R_Prism.revealType = nAbilityRevealType.Conditional
ability_Artist_R_Prism.hasteCoefficient = 0.6
ability_Artist_R_Prism.requiresAgent = true
ability_Artist_R_Prism.shouldPursue = true
ability_Artist_R_Prism.faceTargetOnCreate = false
ability_Artist_R_Prism.range = { 23.53 }
ability_Artist_R_Prism.prismMod = nUtil.SPID("modifier_Artist_R_Prism")
ability_Artist_R_Prism.wAbility = nUtil.SPID("ability_Artist_W_Shred")
ability_Artist_R_Prism.museMod = nUtil.SPID("modifier_Artist_W_StatShare")
ability_Artist_R_Prism.animationState = nUtil.SPID("artist_r_attack")

nAbility.RegisterAbility("ability_Artist_R_Prism")

ability_Artist_R_Prism[nAbilityFns.Tick] = function(myTable)
    local M = ability_Artist_R_Prism
    local me = myTable.myObjectID
    local tgt = myTable.myTargetID
    if tgt ~= me then
        local targetPosition = nGameObject.GetPosition(tgt)
        nLocomotion.TurnToFacePosition(me, targetPosition)
    end
    nGameObject.SetAnimationState(me, M.animationState)
    nModifier.RequestModifier(tgt, me, M.prismMod, myTable.snapshot, myTable.rank, kZeroVector, nil)
    local wRank = nAbility.GetAbilityRank(me, M.wAbility) or 0
    if wRank >= 1 then
        if nModifier.AgentHasModifierMatchingGUID(tgt, M.museMod) then
            local oldId = nModifier.GetFirstModifierByGUID(tgt, M.museMod)
            if oldId ~= nil and oldId ~= kObjIDNone then
                nModifier.MarkForDelete(tgt, oldId)
            end
        end
        nModifier.RequestModifier(tgt, me, M.museMod, myTable.snapshot, wRank, kZeroVector, nil)
    end
    nThread.WaitForXSeconds(0.2, myTable.snapshot)
end

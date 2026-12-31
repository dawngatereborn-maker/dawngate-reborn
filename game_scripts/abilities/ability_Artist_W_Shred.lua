ability_Artist_W_Shred = nAbility.create()
ability_Artist_W_Shred.castType = nAbilityCastType.Target
ability_Artist_W_Shred.cooldown = { 10.0, 10.0, 10.0, 10.0, 10.0 }
ability_Artist_W_Shred.icon = "Heroes/Artist/shared/ui/textures/artistMaster_w_active_full.dds"
ability_Artist_W_Shred.localizedGroup = nUtil.SPID("Artist")
ability_Artist_W_Shred.localizedName = nUtil.ToGUID("0x0e7820c1")
ability_Artist_W_Shred.localizedDescription = nUtil.ToGUID("0x0e7820c2")
ability_Artist_W_Shred.localizedShortDescription = nUtil.ToGUID("0x0e4c9915")
ability_Artist_W_Shred.requiresAgent = false
ability_Artist_W_Shred.hasteCoefficient = 0.6
ability_Artist_W_Shred.descriptors = nDescriptors.IsBuff
ability_Artist_W_Shred.range = { 17.65 }
ability_Artist_W_Shred.shouldPursue = true
ability_Artist_W_Shred.targetType = nTargetType.AllyPlayers
ability_Artist_W_Shred.interfaceType = nAbilityInterfaceType.CreatureTarget
ability_Artist_W_Shred.cooldownType = nCooldownType.Manual
ability_Artist_W_Shred.faceTargetOnCreate = false
ability_Artist_W_Shred.animationStateStationary = nUtil.SPID("artist_w_attack")
ability_Artist_W_Shred.animationState = nUtil.SPID("artist_w_attack_run")
ability_Artist_W_Shred.statShareMod = nUtil.SPID("modifier_Artist_W_StatShare")
ability_Artist_W_Shred.projectileEffect = nUtil.GetAsset("artist_butterfly_travel_effect.ServerEventDef")
ability_Artist_W_Shred.projectileNoun = nUtil.GetAsset("Ability_Fireball.Noun")
ability_Artist_W_Shred.projectileSpeed = 70.0
ability_Artist_W_Shred.particleOffset = nVector.create(0.0, 0.0, 7.0)

nAbility.RegisterAbility("ability_Artist_W_Shred")

local function zeriApplyMuse(tgt, caster, snap, rank)
    local M = ability_Artist_W_Shred
    if nModifier.AgentHasModifierMatchingGUID(tgt, M.statShareMod) then
        local oldId = nModifier.GetFirstModifierByGUID(tgt, M.statShareMod)
        if oldId ~= nil and oldId ~= kObjIDNone then
            nModifier.MarkForDelete(tgt, oldId)
        end
    end
    nModifier.RequestModifier(tgt, caster, M.statShareMod, snap, rank, kZeroVector, nil)
end

ability_Artist_W_Shred[nAbilityFns.CanUse] = function(myTable)
    local tgt = myTable.myTargetID
    if tgt ~= nil and tgt ~= kObjIDNone and tgt == myTable.myObjectID then
        return false
    end
    return true
end

ability_Artist_W_Shred[nAbilityFns.Tick] = function(myTable)
    local M = ability_Artist_W_Shred
    local me = myTable.myObjectID
    local tgt = myTable.myTargetID
    if tgt == nil or tgt == kObjIDNone or tgt == me then
        return false
    end
    if nGameObject.IsMoving(me) then
        nGameObject.SetOverlayAnimationState(me, M.animationState)
    else
        nGameObject.SetAnimationState(me, M.animationStateStationary)
    end
    nAbility.PayCooldownAndMana(true, true)

    -- Generate 1 Inspiration on cast
    local cur = nGameObject.GetResourcePoints(me) or 0.0
    local nxt = cur + 1.0
    if nxt > 4.0 then nxt = 4.0 end
    nGameObject.SetResourcePoints(me, nxt)

    local spawnPos = nGameObject.GetPosition(me) + M.particleOffset
    nProjectile.SpawnHomingProjectile(
        M, myTable, myTable.snapshot, M.projectileNoun, me, spawnPos, tgt, 0.0,
        nTargetType.AllyPlayers,
        M.projectileEffect, kNullAsset, kNullAsset, M.projectileSpeed,
        0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0,
        nil, myTable.rank, 1.0, kZeroVector, 0.0, 0.0, 0.0
    )
    nAbility.ReleaseAgent()
    nThread.WaitForAllProjectilesToEnd()
end

ability_Artist_W_Shred[nAbilityFns.OnProjectileEnd] = function(myTable)
    if nGameObject.Exists(myTable.myTargetID) and nGameObject.IsAlive(myTable.myTargetID) then
        zeriApplyMuse(myTable.myTargetID, myTable.myObjectID, myTable.snapshot, myTable.rank)
    end
end

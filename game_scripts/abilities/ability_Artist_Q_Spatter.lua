ability_Artist_Q_Spatter = nAbility.create()
ability_Artist_Q_Spatter.castType = nAbilityCastType.Circle
ability_Artist_Q_Spatter.icon = "Heroes/Artist/shared/ui/textures/artistMaster_q_active_full.dds"
ability_Artist_Q_Spatter.interfaceType = nAbilityInterfaceType.PositionMoveToRange
ability_Artist_Q_Spatter.cooldown = { 11.0, 10.0, 9.0, 8.0, 7.0 }
ability_Artist_Q_Spatter.localizedGroup = nUtil.SPID("Artist")
ability_Artist_Q_Spatter.localizedName = nUtil.ToGUID("0x0e7820bd")
ability_Artist_Q_Spatter.localizedDescription = nUtil.ToGUID("0x0e7820be")
ability_Artist_Q_Spatter.localizedShortDescription = nUtil.ToGUID("0x0e4c98aa")
ability_Artist_Q_Spatter.radius = { 5.45 }
ability_Artist_Q_Spatter.range = { 29.42 }
ability_Artist_Q_Spatter.requiresAgent = true
ability_Artist_Q_Spatter.shouldPursue = true
ability_Artist_Q_Spatter.hasteCoefficient = 0.6
ability_Artist_Q_Spatter.descriptors = nBit.Or(nDescriptors.IsAoE, nDescriptors.IsMagicalDamage)
ability_Artist_Q_Spatter.cooldownType = nCooldownType.Manual
ability_Artist_Q_Spatter.faceTargetOnCreate = false
ability_Artist_Q_Spatter.aoeDamage = { 65.0, 110.0, 155.0, 200.0, 245.0 }
ability_Artist_Q_Spatter.aoeCoefficient = 0.55
ability_Artist_Q_Spatter.projectileEffect = nUtil.GetAsset("artist_paintball_effect.ServerEventDef")
ability_Artist_Q_Spatter.projectileNoun = nUtil.GetAsset("Ability_Artist_Q.Noun")
ability_Artist_Q_Spatter.projectileSpeed = 28.0
ability_Artist_Q_Spatter.aoeRadius = 5.0
ability_Artist_Q_Spatter.animationState = nUtil.SPID("artist_q_attack")
ability_Artist_Q_Spatter.timeToHit = 0.15
ability_Artist_Q_Spatter.shredMod = { nUtil.SPID("modifier_Artist_Q_Shred"), nUtil.SPID("modifier_Artist_Q_Slow") }
ability_Artist_Q_Spatter.particleOffset = nVector.create(0.0, 0.0, 2.5)
ability_Artist_Q_Spatter.aoeEffect = nUtil.GetAsset("artist_paintball_aoe_splatter_effect.ServerEventDef")
ability_Artist_Q_Spatter.abilityGUID = nUtil.SPID("ability_Artist_Q_Spatter")

nAbility.RegisterAbility("ability_Artist_Q_Spatter")

ability_Artist_Q_Spatter[nAbilityFns.TranslateToken] = function(myTable)
    local M = ability_Artist_Q_Spatter
    local tok = myTable.token
    if tok == "aoeDamage" then
        return nAbility.GetRankedValue(M.aoeDamage, myTable.rank)
    elseif tok == "addDamage" then
        local pwr = nAttribute.GetAttributeValue(myTable.myObjectID, nAttributeType.Power) or 0.0
        return pwr * M.aoeCoefficient
    end
    return 0.0
end

ability_Artist_Q_Spatter[nAbilityFns.Activate] = function(myTable)
end

ability_Artist_Q_Spatter[nAbilityFns.Tick] = function(myTable)
    local M = ability_Artist_Q_Spatter
    nLocomotion.TurnToFacePosition(myTable.myObjectID, myTable.targetPosition)
    nGameObject.SetAnimationState(myTable.myObjectID, M.animationState)
    nThread.WaitForXSeconds(M.timeToHit, myTable.snapshot)
    local dir = nAbility.GetDirectionToTargetPosition()
    local myPos = nGameObject.GetPosition(myTable.myObjectID)
    local spawnPos = myPos + M.particleOffset
    local dist = nVector.distance(myPos, myTable.targetPosition)
    local maxR = nAbility.GetRankedValue(M.range, myTable.rank)
    if dist > maxR then dist = maxR end
    nAbility.PayCooldownAndMana(true, true)
    myTable.projectile = nProjectile.SpawnProjectile(
        M, myTable, myTable.snapshot, M.projectileNoun, myTable.myObjectID,
        spawnPos, dir, dist,
        nBit.Or(nTargetType.EnemyPlayers, nTargetType.EnemyNPCs),
        M.projectileEffect, kNullAsset, kNullAsset, M.projectileSpeed,
        0.0, 0.0, 0.0, 0.0, 0.0, 0.0,
        M.descriptors, nil, myTable.rank, 1.0, nProjectileFlags.IgnoreCreatureCollide
    )
    nAbility.ReleaseAgent()
    nThread.WaitForAllProjectilesToEnd()
end

ability_Artist_Q_Spatter[nAbilityFns.OnProjectileEnd] = function(myTable)
    local M = ability_Artist_Q_Spatter
    local pos = myTable.projectileEndFinalPosition
    local shapers = nObjectManager.GetObjectsInRadius(
        pos, M.aoeRadius, nGetObjectsSortType.None, nTargetType.EnemyPlayers,
        myTable.myTeam, kObjIDNone, kObjIDNone, 0, 0
    )
    local shaperHits = 0
    if shapers ~= nil then
        for _, u in ipairs(shapers) do
            if nGameObject.IsAlive(u) and nGameObject.ValidateHostileTarget(myTable.myTeam, u) then
                shaperHits = shaperHits + 1
            end
        end
    end
    nAreaEffectUtils.DamageEnemiesInArea(
        myTable.myObjectID, myTable.snapshot, myTable.myTeam, pos,
        M.aoeRadius, nAbility.GetRankedValue(M.aoeDamage, myTable.rank),
        M.aoeCoefficient, M.descriptors, M.shredMod, myTable.rank, kNullAsset, true
    )
    nEffect.CreateEffect(false, M.aoeEffect, kObjIDNone, pos, kZeroVector, myTable.myObjectID, myTable.myTeam, 0.0, kObjIDNone, kZeroVector, 0.0)
    if shaperHits > 0 then
        local cur = nGameObject.GetResourcePoints(myTable.myObjectID) or 0.0
        local nxt = cur + shaperHits
        if nxt > 4.0 then nxt = 4.0 end
        nGameObject.SetResourcePoints(myTable.myObjectID, nxt)
    end
end

ability_Artist_Q_Spatter[nAbilityFns.Deactivate] = function(myTable)
end

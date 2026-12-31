ability_Guardian_E_ChainLightning = nAbility.create()
ability_Guardian_E_ChainLightning.castType = nAbilityCastType.Target
ability_Guardian_E_ChainLightning.cooldown = { 12.0, 11.0, 10.0, 9.0, 8.0 }
ability_Guardian_E_ChainLightning.icon = "Heroes/Guardian/shared/ui/textures/guardian_e_active_full.dds"
ability_Guardian_E_ChainLightning.localizedGroup = nUtil.SPID("Guardian")
ability_Guardian_E_ChainLightning.localizedName = nUtil.ToGUID("0x0ebc7c4c")
ability_Guardian_E_ChainLightning.localizedDescription = nUtil.ToGUID("0x0ebc7c4d")
ability_Guardian_E_ChainLightning.localizedShortDescription = nUtil.ToGUID("0x0e4c991b")
ability_Guardian_E_ChainLightning.range = { 14.27 }
ability_Guardian_E_ChainLightning.interfaceType = nAbilityInterfaceType.CreatureTarget
ability_Guardian_E_ChainLightning.hasteCoefficient = 0.5
ability_Guardian_E_ChainLightning.requiresAgent = true
ability_Guardian_E_ChainLightning.shouldPursue = true
ability_Guardian_E_ChainLightning.continuesAttack = true
ability_Guardian_E_ChainLightning.descriptors = nDescriptors.IsPhysicalDamage
ability_Guardian_E_ChainLightning.cooldownType = nCooldownType.Manual
ability_Guardian_E_ChainLightning.chainDistance = 12.5
ability_Guardian_E_ChainLightning.damage = { 60.0, 100.0, 140.0, 180.0, 220.0 }
ability_Guardian_E_ChainLightning.damageCoefficient = 0.4
ability_Guardian_E_ChainLightning.beamEffect = nUtil.GetAsset("gunner_ult_beam_effect.ServerEventDef")
ability_Guardian_E_ChainLightning.animationState = nUtil.SPID("guardian_e_attack")
ability_Guardian_E_ChainLightning.timeToHit = 0.18
ability_Guardian_E_ChainLightning.projectileEffect = nUtil.GetAsset("guardian_shockwave_projectile_effect.ServerEventDef")
ability_Guardian_E_ChainLightning.impactEffect = nUtil.GetAsset("guardian_shockwave_impact_effect.ServerEventDef")
ability_Guardian_E_ChainLightning.projectileNoun = nUtil.GetAsset("Ability_Fireball.Noun")
ability_Guardian_E_ChainLightning.slowMod = nUtil.SPID("modifier_Guardian_E_Slow")
ability_Guardian_E_ChainLightning.chainMax = 3.0
ability_Guardian_E_ChainLightning.coneAngle = 90.0
ability_Guardian_E_ChainLightning.projectileSpeed = 50.0
ability_Guardian_E_ChainLightning.discPerHit = 5.0
ability_Guardian_E_ChainLightning.projectileOffset = nVector.create(0.0, 0.0, 2.5)

nAbility.RegisterAbility("ability_Guardian_E_ChainLightning")

ability_Guardian_E_ChainLightning[nAbilityFns.TranslateToken] = function(self)
    local M = ability_Guardian_E_ChainLightning
    self.translatedToken = 0.0
    if self.token == "addDamage" then
        self.translatedToken = nAttribute.GetAttributeValue(self.myObjectID, nAttributeType.Power)
        self.translatedToken = self.translatedToken * M.damageCoefficient
    elseif self.token == "damage" then
        self.translatedToken = nAbility.GetRankedValue(M.damage, self.rank)
    elseif self.token == "numProjectiles" then
        self.translatedToken = M.chainMax
    elseif self.token == "discPerHit" then
        self.translatedToken = M.discPerHit
    end
    return self.translatedToken
end

ability_Guardian_E_ChainLightning[nAbilityFns.Tick] = function(self)
    local M = ability_Guardian_E_ChainLightning
    nGameObject.SetAnimationState(self.myObjectID, M.animationState)
    nThread.WaitForXSeconds(M.timeToHit, self.snapshot)
    if not nAbility.PayCooldownAndMana(true, true) then
        return false
    end
    self.myPosition = nGameObject.GetPosition(self.myObjectID)
    self.projectileSpawnPosition = self.myPosition + M.projectileOffset
    self.myFacing = nGameObject.GetFacing(self.myObjectID)
    self.perpVector = nVector.create(self.myFacing.y, -self.myFacing.x, 0.0)
    self.projectileSpawnPosition = self.projectileSpawnPosition + self.myFacing * 2.0 + self.perpVector * 1.2
    nProjectile.SpawnHomingProjectile(
        M, self, self.snapshot, M.projectileNoun, self.myObjectID,
        self.projectileSpawnPosition, self.myTargetID, 0.0,
        nBit.Or(nTargetType.EnemyPlayers, nTargetType.EnemyNPCs),
        M.projectileEffect, M.impactEffect, kNullAsset, M.projectileSpeed,
        0.0, 0.0, nAbility.GetRankedValue(M.damage, self.rank), M.damageCoefficient,
        0.0, 0.0, M.descriptors, { M.slowMod },
        self.rank, 1.0, kZeroVector, 0.0, 0.0, 0.0
    )
    nAbility.ReleaseAgent()
    nThread.WaitForAllProjectilesToEnd()
end

ability_Guardian_E_ChainLightning[nAbilityFns.OnHitTarget] = function(self)
    local M = ability_Guardian_E_ChainLightning
    self.currentDisc = nGameObject.GetResourcePoints(self.myObjectID)
    self.discGoal = self.currentDisc + M.discPerHit
    nGameObject.SetResourcePoints(self.myObjectID, self.discGoal)
    if self.firstShot then
        self.firstShot = false
        self.objects = nConeUtils.GetObjectsInCone(
            self.hitTargetPosition, M.chainDistance, self.hitTargetDirection, M.coneAngle,
            nGetObjectsSortType.Distance,
            nBit.Or(nTargetType.EnemyPlayers, nTargetType.EnemyNPCs),
            self.myTeam, false
        )
        for _, obj in ipairs(self.objects) do
            if self.shotsFired < M.chainMax and obj ~= self.hitTargetObject then
                nProjectile.SpawnHomingProjectile(
                    M, self, self.snapshot, M.projectileNoun, self.myObjectID,
                    self.hitTargetPosition, obj, 0.0,
                    nBit.Or(nTargetType.EnemyPlayers, nTargetType.EnemyNPCs),
                    M.projectileEffect, M.impactEffect, kNullAsset, M.projectileSpeed,
                    0.0, 0.0, nAbility.GetRankedValue(M.damage, self.rank), M.damageCoefficient,
                    0.0, 0.0, M.descriptors, { M.slowMod },
                    self.rank, 1.0, kZeroVector, 0.0, 0.0, 0.0
                )
                self.shotsFired = self.shotsFired + 1.0
            end
        end
    end
end

ability_Guardian_E_ChainLightning[nAbilityFns.Activate] = function(self)
    local M = ability_Guardian_E_ChainLightning
    self.shotsFired = 0.0
    self.firstShot = true
end

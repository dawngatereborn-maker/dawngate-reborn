require("Abilities!ability_Golem_Q_BasicSwitch.lua")
ability_Golem_Basic = nAbility.create()
ability_Golem_Basic.cooldown = { 1.5 }
ability_Golem_Basic.descriptors = nBit.Or(nDescriptors.IsBasic, nDescriptors.IsPhysicalDamage, nDescriptors.IsProjectile)
ability_Golem_Basic.interfaceType = nAbilityInterfaceType.Targeted
ability_Golem_Basic.range = { 16.18 }
ability_Golem_Basic.requiresAgent = true
ability_Golem_Basic.selfInterruptible = true
ability_Golem_Basic.shouldPursue = true
ability_Golem_Basic.targetType = nBit.Or(nTargetType.EnemyPlayers, nTargetType.EnemyNPCs, nTargetType.EnemyStructures)
ability_Golem_Basic.revealType = nAbilityRevealType.Always
ability_Golem_Basic.hasteCoefficient = 0.2
ability_Golem_Basic.cooldownType = nCooldownType.Manual
ability_Golem_Basic.deactivationType = nDeactivationType.OnDuration
ability_Golem_Basic.finishOnDeath = true
ability_Golem_Basic.damage = { 54.0 }
ability_Golem_Basic.damageCoefficient = 0.2
ability_Golem_Basic.timeToHit = 0.2
ability_Golem_Basic.speed = 90.0
ability_Golem_Basic.animationStateOne = nUtil.SPID("golem_range_attack_one")
ability_Golem_Basic.animationStateTwo = nUtil.SPID("golem_range_attack_two")
ability_Golem_Basic.projectileEffect = nUtil.GetAsset("golem_cyber_blaster_projectile.ServerEventDef")
ability_Golem_Basic.hitEffect = nUtil.GetAsset("golem_cyber_hit_bite_effect.ServerEventDef")
ability_Golem_Basic.object = nUtil.GetAsset("Ability_Fireball.Noun")
ability_Golem_Basic.projectileOffset = nVector.create(0.0, 0.0, -2.5)
ability_Golem_Basic.parentAbility = nUtil.SPID("ability_Golem_Q_BasicSwitch")
ability_Golem_Basic.altBasicAbility = nUtil.SPID("ability_Golem_Basic_LaserMelee")
ability_Golem_Basic.thisAbility = nUtil.SPID("ability_Golem_Basic")
ability_Golem_Basic.magicalDescriptors = nBit.Or(
    nDescriptors.IsBasic,
    nDescriptors.IsProjectile,
    nDescriptors.IsMagicalDamage,
    nDescriptors.IgnoreBasicAttackScaling,
    nDescriptors.CanNotCrit,
    nDescriptors.DoesNotGenerateDamageCallbacks
)
ability_Golem_Basic.effectsMod = nUtil.SPID("modifier_Golem_Q_RangedEffects")

nAbility.RegisterAbility("ability_Golem_Basic")

ability_Golem_Basic[nAbilityFns.Tick] = function(myTable)
    local self = ability_Golem_Basic
    myTable.directionToTarget = nAbility.GetDirectionToTargetPosition()
    myTable.myPosition = nGameObject.GetPosition(myTable.myObjectID)
    myTable.myFacing = nGameObject.GetFacing(myTable.myObjectID)
    myTable.perpendicularVector = nVector.create(myTable.myFacing.y, -myTable.myFacing.x, myTable.myFacing.z)
    if nAgent.GetBlackboardData_Bool(myTable.myObjectID, nUtil.SPID("isRight")) then
        nGameObject.SetAnimationState(myTable.myObjectID, self.animationStateOne)
        nAgent.SetBlackboardData_Bool(myTable.myObjectID, nUtil.SPID("isRight"), false, nPlayerMessageSendType.NoPlayers)
        myTable.projectileSpawnPosition = myTable.myPosition + nVector.create(0.0, 0.0, 4.0) - myTable.perpendicularVector * 1.8 + myTable.myFacing * 2.5
    else
        nGameObject.SetAnimationState(myTable.myObjectID, self.animationStateTwo)
        nAgent.SetBlackboardData_Bool(myTable.myObjectID, nUtil.SPID("isRight"), true, nPlayerMessageSendType.NoPlayers)
        myTable.projectileSpawnPosition = myTable.myPosition + nVector.create(0.0, 0.0, 4.0) + myTable.perpendicularVector * 1.75 + myTable.myFacing * 2.0
    end
    nThread.WaitForXSeconds(self.timeToHit, myTable.snapshot)
    if nGameObject.IsStructure(myTable.myTargetID) then
        myTable.coeffToUse = 1.0
    else
        myTable.coeffToUse = self.damageCoefficient
    end
    myTable.sharedCooldown = nAbility.GetCooldownRemaining(myTable.myObjectID, kObjIDNone)
    nAbility.SetCooldownRemaining(myTable.myObjectID, myTable.sharedCooldown, self.altBasicAbility)
    myTable.myPosition = nGameObject.GetPosition(myTable.myObjectID)
    myTable.offset = myTable.myPosition - self.projectileOffset
    if not nAbility.PayCooldownAndMana(true, true) then
        return false
    end
    nProjectile.SpawnHomingProjectile(
        self, myTable, myTable.snapshot, self.object, myTable.myObjectID,
        myTable.projectileSpawnPosition, myTable.myTargetID, 500.0,
        nBit.Or(nTargetType.EnemyPlayers, nTargetType.EnemyNPCs, nTargetType.EnemyStructures),
        self.projectileEffect, kNullAsset, kNullAsset, self.speed,
        0.0, 0.0, 0.0, 0.0, 0.0, 0.0, self.descriptors, nil, myTable.rank, 1.0,
        kZeroVector, 0.0, 0.0, 0.0
    )
    myTable.parentRank = nAbility.GetAbilityRank(myTable.myObjectID, self.parentAbility)
    if myTable.parentRank > 0.0 then
        nModifier.RequestModifier(myTable.myObjectID, myTable.myObjectID, self.effectsMod, myTable.snapshot, myTable.rank, kZeroVector, nil)
    end
    nAbility.ReleaseAgent()
    nThread.WaitForAllProjectilesToEnd()
end

ability_Golem_Basic[nAbilityFns.OnHitTarget] = function(myTable)
    local self = ability_Golem_Basic
    nEffect.CreateEffect(false, self.hitEffect, myTable.hitTargetObject, kZeroVector, myTable.hitTargetDirection, myTable.myObjectID, myTable.myTeam, 0.0, kObjIDNone, kZeroVector, 0.0)
    myTable.parentRank = nAbility.GetAbilityRank(myTable.myObjectID, self.parentAbility)
    if myTable.parentRank > 0.0 then
        myTable.currentHitPoints = nGameObject.GetHitPoints(myTable.hitTargetObject)
        nAttribute.SetSnapshotSpawningAbilityGUID(myTable.snapshot, self.parentAbility)
        myTable.currentPower = nAttribute.GetAttributeValue(myTable.myObjectID, nAttributeType.Power)
        myTable.coefficientToUse = myTable.currentPower * ability_Golem_Q_BasicSwitch.percentCurrentCoefficient
        myTable.percentDamage = myTable.currentHitPoints * (nAbility.GetRankedValue(ability_Golem_Q_BasicSwitch.percentCurrentHealth, myTable.parentRank) + myTable.coefficientToUse)
        if not nPlayer.IsPlayerControlledObject(myTable.hitTargetObject) then
            if myTable.percentDamage > nAbility.GetRankedValue(ability_Golem_Q_BasicSwitch.maxDamage, myTable.parentRank) then
                myTable.percentDamage = nAbility.GetRankedValue(ability_Golem_Q_BasicSwitch.maxDamage, myTable.parentRank)
            end
        end
        myTable.damageToDeal = myTable.percentDamage + nAbility.GetRankedValue(ability_Golem_Q_BasicSwitch.baseMagicalDamage, myTable.parentRank)
        nGameObject.TakeDamage(myTable.snapshot, myTable.hitTargetObject, myTable.damageToDeal, 0.0, self.magicalDescriptors, kZeroVector)
        nAttribute.SetSnapshotSpawningAbilityGUID(myTable.snapshot, self.thisAbility)
    end
    nGameObject.TakeDamage(myTable.snapshot, myTable.hitTargetObject, nAbility.GetRankedValue(self.damage, myTable.rank), myTable.coeffToUse, self.descriptors, kZeroVector)
end

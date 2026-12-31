require("Abilities!ability_Golem_Q_BasicSwitch.lua")
ability_Golem_Basic_LaserMelee = nAbility.create()
ability_Golem_Basic_LaserMelee.cooldown = { 1.5 }
ability_Golem_Basic_LaserMelee.range = { 3.83 }
ability_Golem_Basic_LaserMelee.descriptors = nBit.Or(nDescriptors.IsMelee, nDescriptors.IsBasic, nDescriptors.IsPhysicalDamage)
ability_Golem_Basic_LaserMelee.interfaceType = nAbilityInterfaceType.Targeted
ability_Golem_Basic_LaserMelee.selfInterruptible = true
ability_Golem_Basic_LaserMelee.requiresAgent = true
ability_Golem_Basic_LaserMelee.shouldPursue = true
ability_Golem_Basic_LaserMelee.timetorelease = 0.0
ability_Golem_Basic_LaserMelee.revealType = nAbilityRevealType.Always
ability_Golem_Basic_LaserMelee.hasteCoefficient = 0.3
ability_Golem_Basic_LaserMelee.cooldownType = nCooldownType.Manual
ability_Golem_Basic_LaserMelee.targetType = nBit.Or(nTargetType.EnemyPlayers, nTargetType.EnemyNPCs, nTargetType.EnemyStructures)
ability_Golem_Basic_LaserMelee.timeToHit = 0.15
ability_Golem_Basic_LaserMelee.damage = { 59.0 }
ability_Golem_Basic_LaserMelee.damageCoefficient = 0.3
ability_Golem_Basic_LaserMelee.wAbility = nUtil.SPID("ability_Golem_W_CoreShield")
ability_Golem_Basic_LaserMelee.animationstate = nUtil.SPID("golem_melee_attack")
ability_Golem_Basic_LaserMelee.hitEffect = nUtil.GetAsset("golem_cyber_melee_impact_effect.ServerEventDef")
ability_Golem_Basic_LaserMelee.parentAbility = nUtil.SPID("ability_Golem_Q_BasicSwitch")
ability_Golem_Basic_LaserMelee.thisAbility = nUtil.SPID("ability_Golem_Basic_LaserMelee")
ability_Golem_Basic_LaserMelee.altBasicAbility = nUtil.SPID("ability_Golem_Basic")
ability_Golem_Basic_LaserMelee.magicalDescriptors = nBit.Or(
    nDescriptors.IsMelee,
    nDescriptors.IsMagicalDamage,
    nDescriptors.IsBasic,
    nDescriptors.IgnoreBasicAttackScaling,
    nDescriptors.CanNotCrit,
    nDescriptors.DoesNotGenerateDamageCallbacks
)

nAbility.RegisterAbility("ability_Golem_Basic_LaserMelee")

ability_Golem_Basic_LaserMelee[nAbilityFns.Tick] = function(myTable)
    local self = ability_Golem_Basic_LaserMelee
    nGameObject.SetAnimationState(myTable.myObjectID, self.animationstate)
    nThread.WaitUntilTime(self.timeToHit, myTable.snapshot)
    myTable.parentRank = nAbility.GetAbilityRank(myTable.myObjectID, self.parentAbility)
    if myTable.parentRank > 0.0 then
        myTable.damageToDeal = nAbility.GetRankedValue(ability_Golem_Q_BasicSwitch.meleeBaseMagicalDamage, myTable.parentRank)
        myTable.maxHitPoints = nGameObject.GetMaxHitPoints(myTable.myTargetID)
        myTable.currentHitPoints = nGameObject.GetHitPoints(myTable.myTargetID)
        myTable.missingHitPoints = myTable.maxHitPoints - myTable.currentHitPoints
        myTable.currentPower = nAttribute.GetAttributeValue(myTable.myObjectID, nAttributeType.Power)
        myTable.coefficientToUse = myTable.currentPower * ability_Golem_Q_BasicSwitch.percentMissingCoefficient
        myTable.percentHealthDamage = myTable.missingHitPoints * (nAbility.GetRankedValue(ability_Golem_Q_BasicSwitch.percentMissingHealth, myTable.parentRank) + myTable.coefficientToUse)
        if not nPlayer.IsPlayerControlledObject(myTable.myTargetID) then
            if myTable.percentHealthDamage > nAbility.GetRankedValue(ability_Golem_Q_BasicSwitch.maxDamage, myTable.parentRank) then
                myTable.percentHealthDamage = nAbility.GetRankedValue(ability_Golem_Q_BasicSwitch.maxDamage, myTable.parentRank)
            end
        end
        myTable.damageToDeal = myTable.damageToDeal + myTable.percentHealthDamage
    end
    if not nAbility.PayCooldownAndMana(true, true) then
        return false
    end
    myTable.sharedCooldown = nAbility.GetCooldownRemaining(myTable.myObjectID, kObjIDNone)
    nAbility.SetCooldownRemaining(myTable.myObjectID, myTable.sharedCooldown, self.altBasicAbility)
    if nGameObject.IsStructure(myTable.myTargetID) then
        myTable.coeffToUse = 1.0
    else
        myTable.coeffToUse = self.damageCoefficient
    end
    nMelee.HitTarget(myTable.myObjectID, myTable.myTargetID, myTable.myTeam, myTable.snapshot, nAbility.GetRankedValue(self.damage, myTable.rank), myTable.coeffToUse, self.descriptors, kNullAsset, nil, myTable.rank, true)
    myTable.targetPosition = nGameObject.GetPosition(myTable.myTargetID)
    myTable.myPosition = nGameObject.GetPosition(myTable.myObjectID)
    myTable.effectDirection = nVector.direction(myTable.targetPosition, myTable.myPosition)
    nEffect.CreateEffect(false, self.hitEffect, myTable.myTargetID, kZeroVector, myTable.effectDirection, myTable.myObjectID, myTable.myTeam, 0.0, kObjIDNone, kZeroVector, 0.0)
    if myTable.parentRank > 0.0 then
        nAttribute.SetSnapshotSpawningAbilityGUID(myTable.snapshot, self.parentAbility)
        nMelee.HitTarget(myTable.myObjectID, myTable.myTargetID, myTable.myTeam, myTable.snapshot, myTable.damageToDeal, 0.0, self.magicalDescriptors, kNullAsset, nil, myTable.rank, true)
        nAttribute.SetSnapshotSpawningAbilityGUID(myTable.snapshot, self.thisAbility)
    end
    nThread.WaitUntilTime(self.timetorelease, myTable.snapshot)
end

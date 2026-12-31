ability_Creature_W_HealthShredder = nAbility.create()
ability_Creature_W_HealthShredder.cooldown = { 20.0, 19.0, 18.0, 17.0, 16.0 }
ability_Creature_W_HealthShredder.interfaceType = nAbilityInterfaceType.SelfCast
ability_Creature_W_HealthShredder.castType = nAbilityCastType.Self
ability_Creature_W_HealthShredder.icon = "Heroes/Creature/shared/ui/textures/creature_w_active_full.dds"
ability_Creature_W_HealthShredder.localizedGroup = nUtil.SPID("Creature")
ability_Creature_W_HealthShredder.localizedName = nUtil.ToGUID("0x0eb1efea")
ability_Creature_W_HealthShredder.localizedDescription = nUtil.ToGUID("0x0eb1efeb")
ability_Creature_W_HealthShredder.localizedShortDescription = nUtil.ToGUID("0x0e4c9915")
ability_Creature_W_HealthShredder.faceTargetOnCreate = false
ability_Creature_W_HealthShredder.hasteCoefficient = 0.15
ability_Creature_W_HealthShredder.modifier = nUtil.SPID("modifier_Creature_W_HealthShredder")
ability_Creature_W_HealthShredder.percentHealth = { 0.03, 0.035, 0.04, 0.045, 0.05 }
ability_Creature_W_HealthShredder.powerRatio = 0.0002
ability_Creature_W_HealthShredder.maxCreepDamage = { 60.0, 75.0, 90.0, 105.0, 120.0 }
ability_Creature_W_HealthShredder.onHitDescriptors = nBit.Or(
    nDescriptors.IsBasic,
    nDescriptors.IsProjectile,
    nDescriptors.IsMagicalDamage,
    nDescriptors.IgnoreBasicAttackScaling,
    nDescriptors.CanNotCrit,
    nDescriptors.DoesNotGenerateDamageCallbacks
)
ability_Creature_W_HealthShredder.chargedMod = nUtil.SPID("modifier_Creature_W_Charged")
ability_Creature_W_HealthShredder.chargingMod = nUtil.SPID("modifier_Creature_W_Charging")
ability_Creature_W_HealthShredder.animationState = nUtil.SPID("creature_w_activation")
ability_Creature_W_HealthShredder.animationStateRun = nUtil.SPID("creature_w_activation_run")
ability_Creature_W_HealthShredder.wProjectileEffect = nUtil.GetAsset("creature_basic_augmented_projectile_effect.ServerEventDef")
ability_Creature_W_HealthShredder.wImpactEffect = nUtil.GetAsset("creature_basic_augmented_impact_effect.ServerEventDef")

nAbility.RegisterAbility("ability_Creature_W_HealthShredder")

ability_Creature_W_HealthShredder[nAbilityFns.Activate] = function(myTable)
    local self = ability_Creature_W_HealthShredder
    myTable.isMoving = nGameObject.IsMoving(myTable.myObjectID)
    if myTable.isMoving then
        nGameObject.SetOverlayAnimationState(myTable.myObjectID, self.animationStateRun)
    else
        nGameObject.SetAnimationState(myTable.myObjectID, self.animationState)
    end
    nModifier.RequestModifier(myTable.myObjectID, myTable.myObjectID, self.modifier, myTable.snapshot, myTable.rank, kZeroVector, nil)
    if nModifier.AgentHasModifierMatchingGUID(myTable.myObjectID, self.chargingMod) then
        myTable.chargingToRemove = nModifier.GetFirstModifierByGUID(myTable.myObjectID, self.chargingMod)
        nAbility.MarkForDelete(myTable.myObjectID, myTable.chargingToRemove)
    end
    if nModifier.AgentHasModifierMatchingGUID(myTable.myObjectID, self.chargedMod) then
        myTable.chargedToRemove = nModifier.GetFirstModifierByGUID(myTable.myObjectID, self.chargedMod)
        nAbility.MarkForDelete(myTable.myObjectID, myTable.chargedToRemove)
    end
end

ability_Creature_W_HealthShredder[nAbilityFns.Tick] = function(myTable)
    local self = ability_Creature_W_HealthShredder
end

ability_Creature_W_HealthShredder[nAbilityFns.TranslateToken] = function(myTable)
    local self = ability_Creature_W_HealthShredder
    myTable.translatedToken = 0.0
    if myTable.token == "baseDamage" then
        myTable.translatedToken = 100.0 * nAbility.GetRankedValue(self.percentHealth, myTable.rank)
    elseif myTable.token == "scalingDamage" then
        myTable.myPower = nAttribute.GetAttributeValue(myTable.myObjectID, nAttributeType.Power)
        myTable.translatedToken = myTable.myPower * self.powerRatio * 100.0
    elseif myTable.token == "creepDamage" then
        myTable.translatedToken = nAbility.GetRankedValue(self.maxCreepDamage, myTable.rank)
    end
    return myTable.translatedToken
end

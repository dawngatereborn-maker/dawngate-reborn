ability_Savage_Q_HauntedArrows = nAbility.create()
ability_Savage_Q_HauntedArrows.cooldown = { 1.0 }
ability_Savage_Q_HauntedArrows.interfaceType = nAbilityInterfaceType.SelfCast
ability_Savage_Q_HauntedArrows.castType = nAbilityCastType.Self
ability_Savage_Q_HauntedArrows.descriptors = nBit.Or(nDescriptors.DoesNotGenerateAbilityUsedCallback)
ability_Savage_Q_HauntedArrows.icon = "Heroes/Savage/shared/ui/textures/Savage_q_active_full.dds"
ability_Savage_Q_HauntedArrows.localizedGroup = nUtil.SPID("Savage")
ability_Savage_Q_HauntedArrows.localizedName = nUtil.ToGUID("0x866d7f80")
ability_Savage_Q_HauntedArrows.localizedDescription = nUtil.ToGUID("0xa114f0cd")
ability_Savage_Q_HauntedArrows.localizedShortDescription = nUtil.ToGUID("0x119ffeb9")
ability_Savage_Q_HauntedArrows.allowsMovement = true
ability_Savage_Q_HauntedArrows.faceTargetOnCreate = false
ability_Savage_Q_HauntedArrows.hasStaticCooldown = true
ability_Savage_Q_HauntedArrows.cooldownType = nCooldownType.Manual
ability_Savage_Q_HauntedArrows.hasteCoefficient = 0.15
ability_Savage_Q_HauntedArrows.damageArrowDamage = { 10.0, 15.0, 20.0, 25.0, 30.0 }
ability_Savage_Q_HauntedArrows.damageCoefficient = 0.1
ability_Savage_Q_HauntedArrows.slowArrowSlowPercentage = { 0.15, 0.2, 0.25, 0.3, 0.35 }
ability_Savage_Q_HauntedArrows.damageArrowsDescriptionGUID = nUtil.ToGUID("0xa114f0cd")
ability_Savage_Q_HauntedArrows.slowArrowsDescriptionGUID = nUtil.ToGUID("0x1115a4f8")
ability_Savage_Q_HauntedArrows.unLearnedDescriptionGUID = nUtil.ToGUID("0x1115a5b5")
ability_Savage_Q_HauntedArrows.resourceConsumed = 10.0
ability_Savage_Q_HauntedArrows.miniCooldown = 0.35
ability_Savage_Q_HauntedArrows.damageArrowDescriptors = nBit.Or(
    nDescriptors.IsMagicalDamage,
    nDescriptors.IgnoreBasicAttackScaling,
    nDescriptors.IsBasic,
    nDescriptors.CanNotCrit,
    nDescriptors.DoesNotGenerateDamageCallbacks
)
ability_Savage_Q_HauntedArrows.damageArrowsOnMod = nUtil.SPID("modifier_Savage_Q_HauntedArrows_DamageArrow")
ability_Savage_Q_HauntedArrows.slowArrowsOnMod = nUtil.SPID("modifier_Savage_Q_HauntedArrows_SlowArrow")
ability_Savage_Q_HauntedArrows.altIcon = "Heroes/Savage/shared/ui/textures/Savage_q_alternate_full.dds"
ability_Savage_Q_HauntedArrows.activateAnim = nUtil.SPID("savage_q_1_activate_overlay")
ability_Savage_Q_HauntedArrows.activateAnimAlt = nUtil.SPID("savage_q_2_activate_overlay")
ability_Savage_Q_HauntedArrows.damageActivateEffect = nUtil.GetAsset("savage_Q_damageArrows_activateEffect.ServerEventDef")
ability_Savage_Q_HauntedArrows.slowActivateEffect = nUtil.GetAsset("savage_Q_slowArrows_activateEffect.ServerEventDef")
ability_Savage_Q_HauntedArrows.basicGUID = nUtil.SPID("ability_Savage_Basic")

nAbility.RegisterAbility("ability_Savage_Q_HauntedArrows")

ability_Savage_Q_HauntedArrows[nAbilityFns.TranslateToken] = function(myTable)
    local self = ability_Savage_Q_HauntedArrows
    myTable.translatedToken = 0.0
    if myTable.token == "damage" then
        myTable.translatedToken = nAbility.GetRankedValue(self.damageArrowDamage, myTable.rank)
    elseif myTable.token == "powerRatio" then
        myTable.myPower = nAttribute.GetAttributeValue(myTable.myObjectID, nAttributeType.Power)
        myTable.translatedToken = myTable.myPower * self.damageCoefficient
    elseif myTable.token == "slow" then
        myTable.translatedToken = nAbility.GetRankedValue(self.slowArrowSlowPercentage, myTable.rank) * 100.0
    end
    return myTable.translatedToken
end

ability_Savage_Q_HauntedArrows[nAbilityFns.GetIcon] = function(myTable)
    local self = ability_Savage_Q_HauntedArrows
    myTable.hasDamageArrowsOn = nModifier.AgentHasModifierMatchingGUID(myTable.myObjectID, self.damageArrowsOnMod)
    myTable.hasSlowArrowsOn = nModifier.AgentHasModifierMatchingGUID(myTable.myObjectID, self.slowArrowsOnMod)
    if myTable.hasSlowArrowsOn then
        return self.altIcon
    end
    return self.icon
end

ability_Savage_Q_HauntedArrows[nAbilityFns.GetLocalizedDescription] = function(myTable)
    local self = ability_Savage_Q_HauntedArrows
    myTable.hasDamageArrowsOn = nModifier.AgentHasModifierMatchingGUID(myTable.myObjectID, self.damageArrowsOnMod)
    myTable.hasSlowArrowsOn = nModifier.AgentHasModifierMatchingGUID(myTable.myObjectID, self.slowArrowsOnMod)
    if myTable.hasDamageArrowsOn == true then
        return self.damageArrowsDescriptionGUID
    elseif myTable.hasSlowArrowsOn == true then
        return self.slowArrowsDescriptionGUID
    else
        return self.unLearnedDescriptionGUID
    end
end

ability_Savage_Q_HauntedArrows[nAbilityFns.Tick] = function(myTable)
    local self = ability_Savage_Q_HauntedArrows
    myTable.hasDamageArrowsOn = nModifier.AgentHasModifierMatchingGUID(myTable.myObjectID, self.damageArrowsOnMod)
    myTable.hasSlowArrowsOn = nModifier.AgentHasModifierMatchingGUID(myTable.myObjectID, self.slowArrowsOnMod)
    if myTable.hasDamageArrowsOn == true then
        myTable.damageArrowModID = nModifier.GetFirstModifierByGUID(myTable.myObjectID, self.damageArrowsOnMod)
        nModifier.MarkForDelete(myTable.myObjectID, myTable.damageArrowModID)
        nEffect.CreateEffect(false, self.slowActivateEffect, myTable.myObjectID, kZeroVector, kZeroVector, myTable.myObjectID, myTable.myTeam, 0.0, kObjIDNone, kZeroVector, 0.0)
        nModifier.RequestModifier(myTable.myObjectID, myTable.myObjectID, self.slowArrowsOnMod, myTable.snapshot, myTable.rank, kZeroVector, nil)
        nGameObject.SetOverlayAnimationState(myTable.myObjectID, self.activateAnimAlt)
    end
    if myTable.hasSlowArrowsOn == true then
        myTable.slowArrowModID = nModifier.GetFirstModifierByGUID(myTable.myObjectID, self.slowArrowsOnMod)
        nModifier.MarkForDelete(myTable.myObjectID, myTable.slowArrowModID)
        nEffect.CreateEffect(false, self.damageActivateEffect, myTable.myObjectID, kZeroVector, kZeroVector, myTable.myObjectID, myTable.myTeam, 0.0, kObjIDNone, kZeroVector, 0.0)
        nModifier.RequestModifier(myTable.myObjectID, myTable.myObjectID, self.damageArrowsOnMod, myTable.snapshot, myTable.rank, kZeroVector, nil)
        nGameObject.SetOverlayAnimationState(myTable.myObjectID, self.activateAnim)
    end
    nAbility.PayCooldown(true, false)
    myTable.currentBasicCooldown = nAbility.GetCooldownRemaining(myTable.myObjectID, self.basicGUID)
    if myTable.currentBasicCooldown < self.miniCooldown then
        nAbility.SetCooldownRemaining(myTable.myObjectID, self.miniCooldown, self.basicGUID)
    end
end

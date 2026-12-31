modifier_Item_Legendary_OnBasic_Root_Root = nAbility.create()
modifier_Item_Legendary_OnBasic_Root_Root.duration = { 4.0 }
modifier_Item_Legendary_OnBasic_Root_Root.activationType = nActivationType.UniqueResets
modifier_Item_Legendary_OnBasic_Root_Root.deactivationType = nBit.Or(
    nDeactivationType.OnDuration,
    nBit.Or(nDeactivationType.OnAgentDeath, nDeactivationType.OnAgentDestroyed)
)
modifier_Item_Legendary_OnBasic_Root_Root.descriptors = nDescriptors.IsDebuff
modifier_Item_Legendary_OnBasic_Root_Root.icon = "UI/Icons/ShopIcons/textures/Legendary_Duress.dds"
modifier_Item_Legendary_OnBasic_Root_Root.localizedGroup = nUtil.SPID("ItemModifiers")
modifier_Item_Legendary_OnBasic_Root_Root.localizedName = nUtil.ToGUID("0x0fb5ce8f")
modifier_Item_Legendary_OnBasic_Root_Root.localizedDescription = nUtil.ToGUID("0x0fb5cfc8")
modifier_Item_Legendary_OnBasic_Root_Root.parentMod = nUtil.SPID("modifier_Item_Legendary_OnBasic_Root")
modifier_Item_Legendary_OnBasic_Root_Root.percentMaxHealth = 0.04
modifier_Item_Legendary_OnBasic_Root_Root.damageDescriptors = nBit.Or(
    nDescriptors.IsTrueDamage,
    nBit.Or(
        nDescriptors.IsItem,
        nBit.Or(nDescriptors.CanNotCrit, nDescriptors.DoesNotGenerateDamageCallbacks)
    )
)
modifier_Item_Legendary_OnBasic_Root_Root.markEffect = nUtil.GetAsset("netherbind_root_marker2.ServerEventDef")
modifier_Item_Legendary_OnBasic_Root_Root.popEffect = nUtil.GetAsset("netherbind_root_marker1.ServerEventDef")

nAbility.RegisterAbility("modifier_Item_Legendary_OnBasic_Root_Root")

modifier_Item_Legendary_OnBasic_Root_Root[nAbilityFns.Activate] = function(self)
    local M = modifier_Item_Legendary_OnBasic_Root_Root
    local obj = self.myObjectID
    self.consumed = false
    self.markFX = nEffect.CreateEffect(
        true, M.markEffect, obj, kZeroVector, kZeroVector,
        self.myCasterID, self.myCasterTeam, 0.0, kObjIDNone, kZeroVector, 0.0
    )
end

modifier_Item_Legendary_OnBasic_Root_Root[nAbilityFns.Tick] = function(self)
    nThread.WaitForever()
end

modifier_Item_Legendary_OnBasic_Root_Root[nAbilityFns.OnTookDamage] = function(self)
    local M = modifier_Item_Legendary_OnBasic_Root_Root
    if self.consumed then return true end
    if (self.tookDamageDamage or 0.0) <= 0.0 then return true end
    if self.tookDamageDescriptors ~= nil
       and nAbility.CheckDescriptors_AnyMatch(nDescriptors.DoesNotGenerateDamageCallbacks, self.tookDamageDescriptors) then
        return true
    end

    local obj = self.myObjectID
    local atk = self.tookDamageAttacker
    if atk == nil or atk == kObjIDNone then return true end

    -- Resolve player-owned summons/pets/objects back to their controlling shaper
    if not nPlayer.IsPlayerControlledObject(atk) then
        local own = nGameObject.GetOwnerID(atk)
        if own ~= nil and own ~= kObjIDNone and nPlayer.IsPlayerControlledObject(own) then
            atk = own
        else
            return true
        end
    end

    if atk == obj then return true end
    if nGameObject.GetTeam(atk) ~= self.myCasterTeam then return true end
    -- Only allied shapers (not the Duress owner themselves) can consume the Netherbound mark
    if atk == self.myCasterID then return true end

    self.consumed = true
    if obj ~= nil and obj ~= kObjIDNone and nGameObject.Exists(obj) and nGameObject.IsAlive(obj) then
        local maxHP = nGameObject.GetMaxHitPoints(obj) or 0.0
        local bonusDmg = maxHP * M.percentMaxHealth
        if bonusDmg > 0.0 then
            local dmgSnap = nAttribute.CreateAttributeSnapshot_FromObject(atk, M.parentMod)
            nAttribute.SetSnapshotSpawningAbilityGUID(dmgSnap, M.parentMod)
            nGameObject.TakeDamage(dmgSnap, obj, bonusDmg, 0.0, M.damageDescriptors, kZeroVector)
            nAttribute.RemoveAttributeSnapshot(dmgSnap)
        end
        nEffect.CreateEffect(
            false, M.popEffect, obj, kZeroVector, kZeroVector,
            atk, self.myCasterTeam, 0.0, kObjIDNone, kZeroVector, 0.0
        )
    end
    nModifier.MarkSelfForDelete()
    return true
end

modifier_Item_Legendary_OnBasic_Root_Root[nAbilityFns.Deactivate] = function(self)
    local obj = self.myObjectID
    if self.markFX ~= nil and obj ~= nil and obj ~= kObjIDNone and nGameObject.Exists(obj) then
        nEffect.DestroyEffect(obj, true, self.markFX)
        self.markFX = nil
    end
end

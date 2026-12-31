modifier_Item_Legendary_OnBasic_Root_Counter = nAbility.create()
modifier_Item_Legendary_OnBasic_Root_Counter.duration = { 0.0 }
modifier_Item_Legendary_OnBasic_Root_Counter.activationType = nActivationType.StacksAndCasterUnique
modifier_Item_Legendary_OnBasic_Root_Counter.maxStackCount = 1
modifier_Item_Legendary_OnBasic_Root_Counter.deactivationType = nBit.Or(nDeactivationType.OnAgentDeath, nDeactivationType.OnAgentDestroyed)
modifier_Item_Legendary_OnBasic_Root_Counter.descriptors = nDescriptors.IsPassive
modifier_Item_Legendary_OnBasic_Root_Counter.selfMod = nUtil.SPID("modifier_Item_Legendary_OnBasic_Root_Counter")
modifier_Item_Legendary_OnBasic_Root_Counter.parentMod = nUtil.SPID("modifier_Item_Legendary_OnBasic_Root")
modifier_Item_Legendary_OnBasic_Root_Counter.markMod = nUtil.SPID("modifier_Item_Legendary_OnBasic_Root_Root")
modifier_Item_Legendary_OnBasic_Root_Counter.cooldownTimer = nUtil.SPID("timer_Item_Legendary_OnBasic_Root_Cooldown")
modifier_Item_Legendary_OnBasic_Root_Counter.effectCooldown = 12.0
modifier_Item_Legendary_OnBasic_Root_Counter.hardCCMask = nBit.Or(
    nDebuffDescriptors.IsRoot,
    nBit.Or(
        nDebuffDescriptors.IsStun,
        nBit.Or(
            nDebuffDescriptors.IsFear,
            nBit.Or(
                nDebuffDescriptors.IsSilence,
                nBit.Or(
                    nDebuffDescriptors.IsKnockback,
                    nBit.Or(nDebuffDescriptors.IsSuppression, nDebuffDescriptors.IsPin)
                )
            )
        )
    )
)

nAbility.RegisterAbility("modifier_Item_Legendary_OnBasic_Root_Counter")

modifier_Item_Legendary_OnBasic_Root_Counter[nAbilityFns.Activate] = function(self)
    self.pendingCC = {}
end

modifier_Item_Legendary_OnBasic_Root_Counter[nAbilityFns.Tick] = function(self)
    local M = modifier_Item_Legendary_OnBasic_Root_Counter
    while true do
        local pending = self.pendingCC
        if pending ~= nil and #pending > 0 then
            self.pendingCC = {}
            local obj = self.myObjectID
            local caster = self.myCasterID
            if caster == nil or caster == kObjIDNone or not nGameObject.Exists(caster)
               or not nModifier.AgentHasModifierMatchingGUID(caster, M.parentMod) then
                nModifier.MarkSelfForDelete()
                return
            end
            if obj ~= nil and obj ~= kObjIDNone and nGameObject.Exists(obj) and nGameObject.IsAlive(obj)
               and not nAbility.IsTimerRunning(M.cooldownTimer, caster) then
                for _, g in ipairs(pending) do
                    local applied = nModifier.GetFirstModifierByGUIDAndCaster(obj, g, caster)
                    if applied ~= nil and applied ~= kObjIDNone then
                        local snap = nAttribute.CreateAttributeSnapshot_FromObject(caster, M.parentMod)
                        nModifier.RequestModifier(obj, caster, M.markMod, snap, self.rank, kZeroVector, nil)
                        nAttribute.RemoveAttributeSnapshot(snap)
                        nAbility.ResetAbilityTimer(M.cooldownTimer, caster, M.effectCooldown, true)
                        break
                    end
                end
            end
        end
        nThread.WaitForXSeconds(0.03)
    end
end

modifier_Item_Legendary_OnBasic_Root_Counter[nAbilityFns.OnGainedModifier] = function(self)
    local M = modifier_Item_Legendary_OnBasic_Root_Counter
    local g = self.gainedModifier
    if g == nil or g == kObjIDNone or g == M.markMod or g == M.selfMod then
        return true
    end

    -- Check if the gained modifier is any disabling effect other than slows
    local isHardCC = false
    local dd = nAbility.GetDebuffDescriptors(g)
    if dd ~= nil and nAbility.CheckDebuffDescriptors_AnyMatch(M.hardCCMask, dd) then
        isHardCC = true
    else
        local prio = nModifier.GetModifierPriority(g)
        if prio ~= nil and (
            prio == nModifierPriorities.Stunned or
            prio == nModifierPriorities.Rooted or
            prio == nModifierPriorities.Terrified or
            prio == nModifierPriorities.Taunted or
            prio == nModifierPriorities.Silenced or
            prio == nModifierPriorities.Slept or
            prio == nModifierPriorities.Pinned or
            prio == nModifierPriorities.RaisedIntoTheAir or
            prio == nModifierPriorities.Knockedback or
            prio == nModifierPriorities.Pulled
        ) then
            isHardCC = true
        end
    end
    if not isHardCC then
        return true
    end

    -- Defer caster verification by 1 tick so the newly gained CC modifier is committed on the target
    if self.pendingCC == nil then
        self.pendingCC = {}
    end
    self.pendingCC[#self.pendingCC + 1] = g
    return true
end

modifier_Role_Predator = nAbility.create()
modifier_Role_Predator.activationType = nActivationType.UniqueIrreplaceable
modifier_Role_Predator.deactivationType = nDeactivationType.OnAgentDestroyed
modifier_Role_Predator.workerGoldModifier = 2.0
modifier_Role_Predator.workerXPModifier = 2.0
modifier_Role_Predator.workerAsset = nUtil.GetAsset("Titan_Node_Follower.Noun")
modifier_Role_Predator.predatorMod = nUtil.SPID("modifier_Role_Predator")

nAbility.RegisterAbility("modifier_Role_Predator")

modifier_Role_Predator[nAbilityFns.TranslateToken] = function(self)
    local M = modifier_Role_Predator
    self.translatedToken = 0.0
    if self.token == "workerMultiplier" then
        self.translatedToken = M.workerGoldModifier * 100.0
    end
    return self.translatedToken
end

modifier_Role_Predator[nAbilityFns.Tick] = function(self)
    nThread.WaitForever()
end

modifier_Role_Predator[nAbilityFns.OnGrantGold] = function(self)
    local M = modifier_Role_Predator
    local newGoldAmount = self.grantGoldAmount
    if self.grantGoldTarget ~= nil and self.grantGoldTarget ~= kObjIDNone then
        local grantGoldSourceAsset = nGameObject.GetAssetFromObject(self.grantGoldTarget)
        if grantGoldSourceAsset == M.workerAsset then
            newGoldAmount = self.grantGoldAmount * M.workerGoldModifier
        end
    end
    return newGoldAmount
end

modifier_Role_Predator[nAbilityFns.OnGrantXP] = function(self)
    local M = modifier_Role_Predator
    local newXPAmount = self.grantXPAmount
    if self.grantXPTarget ~= nil and self.grantXPTarget ~= kObjIDNone then
        local srcAsset = nGameObject.GetAssetFromObject(self.grantXPTarget)
        if srcAsset == M.workerAsset then
            newXPAmount = self.grantXPAmount * M.workerXPModifier
        end
    end
    return newXPAmount
end

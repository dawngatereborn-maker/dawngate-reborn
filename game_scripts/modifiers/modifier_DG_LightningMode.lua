modifier_DG_LightningMode = nAbility.create()
modifier_DG_LightningMode.activationType = nActivationType.Unique
modifier_DG_LightningMode.duration = { 0 }
modifier_DG_LightningMode.deactivationType = nDeactivationType.OnAgentDestroyed
modifier_DG_LightningMode.descriptors = nDescriptors.IsBuff
modifier_DG_LightningMode.icon = "UI/Icons/ShopIcons/textures/Advanced_Energy.dds"
modifier_DG_LightningMode.localizedGroup = nUtil.SPID("ItemModifiers")
modifier_DG_LightningMode.localizedName = nUtil.ToGUID("0x0ef94e20")
modifier_DG_LightningMode.localizedDescription = nUtil.ToGUID("0x0ef94e21")

nAbility.RegisterAbility("modifier_DG_LightningMode")

modifier_DG_LightningMode[nAbilityFns.Tick] = function(myTable)
    nThread.WaitForever()
end

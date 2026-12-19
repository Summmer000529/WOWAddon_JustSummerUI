local addonName, addon = ...
local hookedButton

function addon.ApplyActivityButton()
    local button = MinimapBackdrop and MinimapBackdrop.ExternalEventURLButton
    if not button or not PersonalSettingDB then return end
    if button ~= hookedButton then
        button:HookScript("OnShow", function(self)
            if PersonalSettingDB.hideActivityButton then self:Hide() end
        end)
        hookedButton = button
    end
    if PersonalSettingDB.hideActivityButton then
        button:Hide()
    elseif C_ExternalEventURL and C_ExternalEventURL.HasURL and C_ExternalEventURL.HasURL()
        and (not C_ExternalEventURL.CanShow or C_ExternalEventURL.CanShow()) then
        button:Show()
    end
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("ADDON_LOADED")
events:SetScript("OnEvent", function(_, event, loadedAddon)
    if event == "ADDON_LOADED" and loadedAddon == addonName then
        if type(PersonalSettingDB) ~= "table" then PersonalSettingDB = {} end
        if PersonalSettingDB.hideActivityButton == nil then PersonalSettingDB.hideActivityButton = true end
        addon.MythicPlus.InitSettings(PersonalSettingDB)
        addon.ApplyActivityButton()
    elseif event == "PLAYER_LOGIN" or loadedAddon == "Blizzard_Minimap" then
        addon.ApplyActivityButton()
    end
end)

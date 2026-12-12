local hookedButton

local function HideActivityButton()
    local button = MinimapBackdrop and MinimapBackdrop.ExternalEventURLButton
    if not button then
        return
    end

    if button ~= hookedButton then
        button:HookScript("OnShow", function(self)
            self:Hide()
        end)
        hookedButton = button
    end

    button:Hide()
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("ADDON_LOADED")
events:SetScript("OnEvent", function(_, event, addonName)
    if event == "PLAYER_LOGIN" or addonName == "Blizzard_Minimap" then
        HideActivityButton()
    end
end)

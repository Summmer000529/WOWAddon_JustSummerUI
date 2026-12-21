local _, addon = ...

local frame = CreateFrame("Frame", "PersonalSettingFrame", UIParent, "BasicFrameTemplateWithInset")
frame:SetSize(760, 480)
frame:SetPoint("CENTER")
frame:SetMovable(true)
frame:EnableMouse(true)
frame:RegisterForDrag("LeftButton")
frame:SetScript("OnDragStart", frame.StartMoving)
frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
frame:Hide()
tinsert(UISpecialFrames, "PersonalSettingFrame")

local background = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
background:SetAllPoints(frame)
background:SetColorTexture(0.055, 0.058, 0.055, 1)
local title = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
title:SetPoint("TOP", 0, -7)
title:SetText("JustSummer‘sUI · 插件设置")
local logo = frame:CreateTexture(nil, "OVERLAY")
logo:SetSize(18, 18)
logo:SetPoint("RIGHT", title, "LEFT", -6, 0)
logo:SetTexture("Interface\\AddOns\\PersonalSetting\\JSUI.tga")

local aside = CreateFrame("Frame", nil, frame)
aside:SetPoint("TOPLEFT", 10, -32)
aside:SetPoint("BOTTOMLEFT", 10, 12)
aside:SetWidth(200)
local divider = frame:CreateTexture(nil, "OVERLAY")
divider:SetColorTexture(0.56, 0.45, 0.27, 1)
divider:SetWidth(2)
divider:SetPoint("TOPLEFT", aside, "TOPRIGHT", 1, 0)
divider:SetPoint("BOTTOMLEFT", aside, "BOTTOMRIGHT", 1, 0)

local pages = {}
local function selectPage(selected)
    for _, page in ipairs(pages) do
        local active = page == selected
        page:SetShown(active)
        page.tab:SetBackdropColor(0.22, 0.20, 0.15, active and 1 or 0.2)
        page.tab:SetBackdropBorderColor(0.7, 0.65, 0.52, active and 1 or 0.35)
    end
end

local function createPage(name)
    local page = CreateFrame("Frame", nil, frame)
    page:SetPoint("TOPLEFT", aside, "TOPRIGHT", 3, 0)
    page:SetPoint("BOTTOMRIGHT", -10, 12)
    local heading = page:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    heading:SetPoint("TOPLEFT", 16, -18)
    heading:SetText(name)
    local line = page:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(0.42, 0.36, 0.24, 1)
    line:SetHeight(1)
    line:SetPoint("TOPLEFT", 16, -45)
    line:SetPoint("TOPRIGHT", -16, -45)

    local tab = CreateFrame("Button", nil, aside, "BackdropTemplate")
    tab:SetSize(170, 42)
    tab:SetPoint("TOPLEFT", 15, -16 - #pages * 46)
    tab:SetBackdrop({bgFile="Interface\\Buttons\\WHITE8X8", edgeFile="Interface\\DialogFrame\\UI-DialogBox-Border", edgeSize=12,
        insets={left=3, right=3, top=3, bottom=3}})
    local tabLabel = tab:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    tabLabel:SetPoint("LEFT", 13, 0)
    tabLabel:SetText(name)
    tab:SetScript("OnClick", function() selectPage(page) end)
    page.tab = tab
    table.insert(pages, page)
    return page
end

local main = createPage("小地图")
local checkbox = CreateFrame("CheckButton", nil, main, "UICheckButtonTemplate")
checkbox:SetPoint("TOPLEFT", 12, -58)
local label = main:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
label:SetPoint("TOPLEFT", 45, -65)
label:SetText("隐藏国服活动按钮")
local description = main:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
description:SetPoint("TOPLEFT", 16, -101)
description:SetPoint("RIGHT", -16, 0)
description:SetJustifyH("LEFT")
description:SetText("隐藏小地图旁的活动入口。关闭后，在活动入口可用时重新显示。")
checkbox:SetScript("OnClick", function(self)
    PersonalSettingDB.hideActivityButton = not not self:GetChecked()
    addon.ApplyActivityButton()
end)
main:SetScript("OnShow", function() checkbox:SetChecked(PersonalSettingDB.hideActivityButton) end)

addon.MinimapIcons.Setup(createPage("图标收纳"), function(page)
    selectPage(page)
    frame:Show()
end)
addon.MythicPlus.SetupPreview(createPage("地下城"))
addon.Waves.Setup(createPage("MDT 波次"))
selectPage(main)

SLASH_PERSONALSETTING1 = "/jsui"
SlashCmdList.PERSONALSETTING = function(message)
    local command, args = message:lower():match("^%s*(%S+)%s*(.-)%s*$")
    if command == "route" then
        addon.RouteCommand(args)
    elseif command == "waves" or command == "resume" or command == "pull" or command == "next" or command == "prev" or command == "resetpull" then
        addon.MythicPlus.PullCommand(command, args)
    else
        frame:SetShown(not frame:IsShown())
    end
end

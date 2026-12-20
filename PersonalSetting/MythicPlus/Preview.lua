local _, addon = ...
local MythicPlus = addon.MythicPlus
local minScale, maxScale = 70, 140

function MythicPlus.InitSettings(db)
    if type(db.mythicPlus) ~= "table" then db.mythicPlus = {} end
    local settings = db.mythicPlus
    if type(db.waves) ~= "table" then db.waves = {} end
    local w = db.waves
    w.enabled = w.enabled ~= false
    w.auto = w.auto ~= false
    w.mode = (w.mode == 2 or w.mode == 3) and w.mode or 1
    w.radius = (w.radius == 2 or w.radius == 4) and w.radius or 3
    w.opacity = (w.opacity == 60 or w.opacity == 80) and w.opacity or 100
    w.theme = w.theme == 1 and 1 or 0
    settings.enabled = settings.enabled == true
    if settings.dungeons == nil then settings.dungeons = settings.enabled end
    settings.dungeons = settings.dungeons == true
    settings.replace = settings.replace ~= false
    local percent = math.floor((tonumber(settings.scale) or 1) * 20 + 0.5) * 5
    settings.scale = math.max(minScale, math.min(maxScale, percent)) / 100
end

local function sampleBoss(id, name, defeated)
    local file
    if EJ_GetCreatureInfo then
        file = select(5, EJ_GetCreatureInfo(1, id))
    end
    return { id = id, name = name, icon = file or "Interface\\Icons\\INV_Misc_QuestionMark", defeated = defeated }
end

local function sampleData()
    return {
        name = "通天峰", level = 12, deaths = 3, forces = 78.21,
        affixes = {
            MythicPlus.GetAffix(10, "Spell_Shadow_ShadowWordPain"),
            MythicPlus.GetAffix(9, "Spell_Fire_FlameBolt"),
            MythicPlus.GetAffix(147, "Spell_Frost_ChainsOfIce"),
        },
        bosses = {
            sampleBoss(965, "兰吉特", true),
            sampleBoss(966, "阿拉卡纳斯", true),
            sampleBoss(967, "鲁克兰", false),
            sampleBoss(968, "高阶贤者维里克斯", false),
        },
    }
end

local function button(page, label, x)
    local control = CreateFrame("Button", nil, page, "UIPanelButtonTemplate")
    control:SetSize(116, 25)
    control:SetPoint("TOPLEFT", x, -122)
    control:SetText(label)
    return control
end

function MythicPlus.SetupPreview(page)
    local enable = CreateFrame("CheckButton", nil, page, "UICheckButtonTemplate")
    enable:SetPoint("TOPLEFT", 12, -55)
    local label = page:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    label:SetPoint("LEFT", enable, "RIGHT", 2, 0)
    label:SetText("大秘境")
    local dungeon = CreateFrame("CheckButton", nil, page, "UICheckButtonTemplate")
    dungeon:SetPoint("TOPLEFT", 130, -55)
    local dungeonLabel = page:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    dungeonLabel:SetPoint("LEFT", dungeon, "RIGHT", 2, 0)
    dungeonLabel:SetText("其他地下城")
    local replace = CreateFrame("CheckButton", nil, page, "UICheckButtonTemplate")
    replace:SetPoint("TOPLEFT", 285, -55)
    local replaceLabel = page:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    replaceLabel:SetPoint("LEFT", replace, "RIGHT", 2, 0)
    replaceLabel:SetText("替换原生副本内容")
    replace:SetScript("OnClick", function(self)
        PersonalSettingDB.mythicPlus.replace = not not self:GetChecked()
        MythicPlus.RefreshTracker()
    end)
    local help = page:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    help:SetPoint("TOPLEFT", 16, -420)
    help:SetText("本页使用模拟数据。取消替换可并排对照，未匹配的目标仍由游戏显示。")

    local caption = page:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    caption:SetPoint("TOPLEFT", 16, -98)
    caption:SetText("界面缩放")
    local slider = CreateFrame("Slider", nil, page)
    slider:SetOrientation("HORIZONTAL")
    slider:SetPoint("LEFT", caption, "RIGHT", 16, 0)
    slider:SetSize(230, 18)
    slider:SetMinMaxValues(minScale, maxScale)
    slider:SetValueStep(5)
    slider:SetObeyStepOnDrag(true)
    local line = slider:CreateTexture(nil, "BACKGROUND")
    line:SetSize(230, 3)
    line:SetPoint("CENTER")
    line:SetColorTexture(0.52, 0.41, 0.23)
    slider:SetThumbTexture("Interface\\Buttons\\UI-SliderBar-Button-Horizontal")
    slider:GetThumbTexture():SetSize(24, 24)
    local value = page:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    value:SetPoint("LEFT", slider, "RIGHT", 12, 0)

    local toggle = button(page, "预览效果", 16)
    local cycle = button(page, "切换计时档位", 144)
    local switch = button(page, "预览地下城", 272)
    local reset = button(page, "恢复默认", 400)
    local host = CreateFrame("Frame", nil, page)
    host:SetPoint("TOP", 0, -164)
    host:SetSize(360, 240)
    host:Hide()
    local panel, dungeonPanel
    local dungeonMode = false
    -- Frozen examples let the user compare colors without waiting for the timer.
    local times = { 28 * 60 + 25, 10 * 60 + 48, 3 * 60 + 36, -25 }
    local index = 1
    local function applyScale(percent)
        value:SetText(percent .. "%")
        if panel then panel:SetScale(percent / 100) end
        if dungeonPanel then dungeonPanel:SetScale(percent / 100) end
    end
    local function showPreview(show)
        if show and dungeonMode and not dungeonPanel then
            local data = sampleData()
            dungeonPanel = MythicPlus.CreateDungeonPanel(host)
            dungeonPanel:SetPoint("CENTER")
            MythicPlus.ShowDungeon(dungeonPanel, data.name, "英雄", data.bosses, 2, #data.bosses)
            dungeonPanel:SetScale(PersonalSettingDB.mythicPlus.scale)
        elseif show and not dungeonMode and not panel then
            local data = sampleData()
            panel = MythicPlus.CreatePanel(host, data.bosses)
            panel:SetPoint("CENTER")
            MythicPlus.SetDungeon(panel, data.name, data.level, data.affixes)
            MythicPlus.SetDeaths(panel, data.deaths)
            MythicPlus.SetForces(panel, data.forces)
            panel:SetScale(PersonalSettingDB.mythicPlus.scale)
        end
        if panel then panel:SetShown(not dungeonMode) end
        if dungeonPanel then dungeonPanel:SetShown(dungeonMode) end
        if show and not dungeonMode then MythicPlus.SetTime(panel, times[index], 36 * 60) end
        host:SetShown(show)
        toggle:SetText(show and "关闭预览" or "预览效果")
        switch:SetText(dungeonMode and "预览大秘境" or "预览地下城")
        cycle:SetEnabled(show and not dungeonMode)
    end
    local function refresh()
        local settings = PersonalSettingDB.mythicPlus
        enable:SetChecked(settings.enabled)
        dungeon:SetChecked(settings.dungeons)
        replace:SetChecked(settings.replace)
        dungeonMode = settings.dungeons and not settings.enabled
        local percent = math.floor(settings.scale * 100 + 0.5)
        slider:SetValue(percent)
        applyScale(percent)
        index = 1
        showPreview(settings.enabled or settings.dungeons)
    end
    page:SetScript("OnShow", refresh)
    local function changeMode(self)
        local settings = PersonalSettingDB.mythicPlus
        settings.enabled = not not enable:GetChecked()
        settings.dungeons = not not dungeon:GetChecked()
        dungeonMode = settings.dungeons and (self == dungeon or not settings.enabled)
        MythicPlus.ApplySettings()
        showPreview(settings.enabled or settings.dungeons)
    end
    enable:SetScript("OnClick", changeMode)
    dungeon:SetScript("OnClick", changeMode)
    slider:SetScript("OnValueChanged", function(_, percent)
        percent = math.floor(percent + 0.5)
        PersonalSettingDB.mythicPlus.scale = percent / 100
        MythicPlus.ApplySettings()
        applyScale(percent)
    end)
    toggle:SetScript("OnClick", function() showPreview(not host:IsShown()) end)
    switch:SetScript("OnClick", function()
        dungeonMode = not dungeonMode
        showPreview(true)
    end)
    cycle:SetScript("OnClick", function()
        index = index % #times + 1
        showPreview(true)
    end)
    reset:SetScript("OnClick", function()
        PersonalSettingDB.mythicPlus.enabled = false
        PersonalSettingDB.mythicPlus.dungeons = false
        PersonalSettingDB.mythicPlus.replace = true
        PersonalSettingDB.mythicPlus.scale = 1
        MythicPlus.ApplySettings()
        refresh()
    end)
end

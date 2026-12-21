local _, addon = ...
local MythicPlus = addon.MythicPlus
local active, isKey, coversList, panelHeight
local hooked, replaced
local modifier = "PersonalSettingDungeon"

-- Scenario bars are pooled by the module, so hiding their objective lines
-- leaves the bars visible. A reused bar may no longer belong to this line.
local function restoreProgressBars()
    local bars = replaced.module.usedProgressBars
    if not bars or not replaced.hiddenBars then return end
    for line, bar in pairs(replaced.hiddenBars) do
        if bars[line] == bar and bar.used then bar:Show() end
    end
end

local function restore()
    if not replaced then return end
    local module, first, list, stage = replaced.module, replaced.first, replaced.list, replaced.stage
    restoreProgressBars()
    replaced = nil
    first:SetHeight(first.height)
    if first.used then first:Show() end
    if list and list.used then list:Show() end
    if stage and stage.used then stage:Show() end
    module:ClearHeightModifier(modifier)
end

local function standalone(panel, scale)
    panel:SetParent(UIParent)
    panel:ClearAllPoints()
    panel:SetScale(scale)
    panel:SetClampedToScreen(true)
    if ObjectiveTrackerFrame then
        panel:SetPoint("TOPRIGHT", ObjectiveTrackerFrame, "TOPLEFT", -8, 0)
    else
        panel:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -300, -200)
    end
    panel:Show()
end

local function hasWidgets(block)
    local widgets = block and block.WidgetContainer
    return widgets and widgets:GetNumWidgetsShowing() > 0
end

local function visible(block)
    return block and block.used and block:IsShown()
end

local function heightOf(panel)
    local card = panel.waveBar
    return panel:GetHeight() + (card and card:IsShown() and card:GetHeight() or 0)
end

local function layout()
    local module = hooked
    if not active then return end
    local settings = PersonalSettingDB.mythicPlus
    local scale = settings.scale
    if not settings.replace or not module then
        return standalone(active, scale)
    end
    if module:IsCollapsed() or (module.parentContainer and module.parentContainer:IsCollapsed()) or module:IsSliding() then
        active:Hide()
        return
    end
    -- The challenge block, stage and objectives become available independently.
    -- Use the first available block even when no timer or criteria exist yet.
    local first = isKey and module.ChallengeModeBlock or module.StageBlock
    local stage = isKey and module.StageBlock
    if not visible(stage) then stage = nil end
    if isKey and not visible(first) then first = stage or module.ObjectivesBlock end
    if not visible(first) or not module:IsShown() or (not isKey and
        (not module.parentContainer or hasWidgets(first) or hasWidgets(module.TopWidgetContainerBlock)
        or hasWidgets(module.BottomWidgetContainerBlock))) then
        return standalone(active, scale)
    end
    if not isKey and C_Scenario and select(10, C_Scenario.GetInfo()) ~= LE_SCENARIO_TYPE_USE_DUNGEON_DISPLAY then
        return standalone(active, scale)
    end

    -- Place the panel inside the collapsible contents. Anchor it to the original
    -- block so Blizzard still owns the header, module order and all other quests.
    local list = coversList and module.ObjectivesBlock
    if list == first or not visible(list) then list = nil end
    if stage == first then stage = nil end
    active:SetParent(module.ContentsFrame)
    active:ClearAllPoints()
    active:SetClampedToScreen(false)
    active:SetScale(scale)
    active:SetPoint("TOPRIGHT", first, "TOPRIGHT")
    active:Show()

    local height = heightOf(active) * scale
    local delta = height - first.height
    if stage then
        delta = delta - stage.height + module.fromBlockOffsetY
        stage:Hide()
    end
    if list then
        delta = delta - list.height + module.fromBlockOffsetY
        list:Hide()
    end
    first:Hide()
    first:SetHeight(height)
    module:SetHeightModifier(modifier, delta)
    replaced = { module = module, first = first, list = list, stage = stage }
    if isKey and module.usedProgressBars then
        for line, bar in pairs(module.usedProgressBars) do
            local block = line.parentBlock
            if block and (block == first or block == list or block == stage) and bar.used and bar:IsShown() then
                replaced.hiddenBars = replaced.hiddenBars or {}
                replaced.hiddenBars[line] = bar
                bar:Hide()
            end
        end
    end
end

local function afterLayout(module)
    if not active or module ~= hooked then return end
    -- Blizzard has just rebuilt the blocks. Do not show stale blocks from the
    -- previous layout when the section has been collapsed or changed stages.
    if replaced then
        restoreProgressBars()
        replaced = nil
        module:ClearHeightModifier(modifier)
    end
    layout()
end

function MythicPlus.RefreshTracker()
    if not active then return end
    restore()
    local module = ScenarioObjectiveTracker
    if module and not hooked and module.ContentsFrame and module.EndLayout
        and module.SetHeightModifier and module.ClearHeightModifier then
        hooksecurefunc(module, "EndLayout", afterLayout)
        hooked = module
    end
    layout()
end

function MythicPlus.DisplayPanel(panel, key, covered)
    if active == panel and isKey == key and coversList == covered
        and panelHeight == heightOf(panel) then return end
    if active and active ~= panel then active:Hide() end
    active, isKey, coversList = panel, key, covered
    panelHeight = heightOf(panel)
    MythicPlus.RefreshTracker()
end

function MythicPlus.ReleasePanel(panel)
    addon.Waves.Release(panel)
    panel:Hide()
    if active ~= panel then return end
    active = nil
    restore()
end

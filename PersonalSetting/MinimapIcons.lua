local _, addon = ...
local Icons = {}
addon.MinimapIcons = Icons

local popup, launcher, settings, openSettings
local docked, items, rows = {}, {}, {}
local watched = {}
local page, perPage = 1, 16
local iconPath = "Interface\\AddOns\\PersonalSetting\\JSUI.tga"
local aliases = {
    MiliUIUF_MinimapButton = "MiliUI UnitFrames",
    MiliUIBT_MinimapButton = "MiliUI BossTimeline",
    MiliUICDM_MinimapButton = "MiliUI CooldownManager",
}

local function label(parent, font, x, y, value)
    local line = parent:CreateFontString(nil, "OVERLAY", font)
    line:SetPoint("TOPLEFT", x, -y)
    line:SetText(value)
    return line
end

-- Only accept named launchers. Tracking, queue buttons and map pins also
-- live under Minimap, so being a clickable child is not enough.
local function identify(button)
    if button == launcher or button:IsForbidden() or not button:IsObjectType("Button")
        or button:IsProtected() then return end
    local key = button:GetName()
    if not key then return end
    local name = key:match("^LibDBIcon10_(.+)$") or aliases[key]
    if not name then
        local owner = key:match("^(.+)[Mm]ini[Mm]apButton$")
        if owner then
            owner = owner:gsub("_$", "")
            if C_AddOns.IsAddOnLoaded(owner) then name = owner end
        end
    end
    if name then return key, name end
end

local function texture(button)
    -- MiliUI keeps its launcher artwork on the background layer.
    local icon = button.icon
    if type(icon) == "table" and icon.GetTexture then
        local file = icon:GetTexture()
        if file then return file end
    end
    for _, region in ipairs({button:GetRegions()}) do
        if region:IsObjectType("Texture") and region:GetDrawLayer() == "ARTWORK" then
            local file = region:GetTexture()
            if file then return file end
        end
    end
    return "Interface\\Icons\\INV_Misc_QuestionMark"
end

-- Fixed frames ignore ordinary strata/level changes. Retry only the
-- properties that stayed locked, preserving each button's lock policy.
local function setLayer(button, strata, level)
    button:SetFrameStrata(strata)
    if button:GetFrameStrata() ~= strata then
        button:SetFixedFrameStrata(false)
        button:SetFrameStrata(strata)
        button:SetFixedFrameStrata(true)
    end
    button:SetFrameLevel(level)
    if button:GetFrameLevel() ~= level then
        button:SetFixedFrameLevel(false)
        button:SetFrameLevel(level)
        button:SetFixedFrameLevel(true)
    end
end

local function collect()
    wipe(items)
    local function add(button)
        local key, name = identify(button)
        if key and (button:IsShown() or docked[button]) then
            items[#items+1] = {key = key, name = name, button = button}
        end
    end
    for _, button in ipairs({Minimap:GetChildren()}) do
        if not docked[button] then add(button) end
    end
    for button in pairs(docked) do add(button) end
    table.sort(items, function(a, b) return a.key < b.key end)
end

local function anchor(button, saved)
    local scale = button:GetScale()
    button:ClearAllPoints()
    button:SetPoint("CENTER", popup, "TOPLEFT", saved.x/scale, saved.y/scale)
end

local function dock(button)
    local saved = {
        parent = button:GetParent(), strata = button:GetFrameStrata(),
        level = button:GetFrameLevel(), scale = button:GetScale(), points = {},
    }
    for i = 1, button:GetNumPoints() do
        saved.points[i] = {button:GetPoint(i)}
    end
    if button:GetScript("OnDragStart") then
        saved.drag = button:GetName() == "SpellCanvasMinimapButton" and "RightButton" or "LeftButton"
        button:RegisterForDrag()
    end
    if button.showOnMouseover and button.fadeOut then
        saved.fade = true
        button.showOnMouseover = false
        button.fadeOut:Stop()
        button:SetAlpha(1)
    end
    docked[button] = saved
    button:ClearAllPoints()
    button:SetParent(popup)
    setLayer(button, popup:GetFrameStrata(), popup:GetFrameLevel()+2)
    button:SetScale(32 / math.max(1, button:GetWidth(), button:GetHeight()))
    -- Some addons (e.g. SpellCanvas) re-anchor on every OnShow. Keep
    -- their native positioning intact as soon as the button is released.
    if not watched[button] then
        watched[button] = true
        hooksecurefunc(button, "SetPoint", function(self, _, relative)
            local slot = docked[self]
            if slot and slot.x and relative ~= popup and self:GetParent() == popup then
                anchor(self, slot)
            end
        end)
    end
end

local function release(button)
    local saved = docked[button]
    docked[button] = nil
    button:ClearAllPoints()
    button:SetParent(saved.parent)
    button:SetScale(saved.scale)
    setLayer(button, saved.strata, saved.level)
    for _, point in ipairs(saved.points) do button:SetPoint(unpack(point)) end
    if saved.drag then button:RegisterForDrag(saved.drag) end
    if saved.fade then
        button.showOnMouseover = true
        button.fadeOut:Play()
    end
end

local function renderSettings()
    local pages = math.max(1, math.ceil(#items/perPage))
    page = math.min(page, pages)
    settings.prev:SetEnabled(page > 1)
    settings.next:SetEnabled(page < pages)
    settings.count:SetText(("已收纳 %d / %d     第 %d / %d 页"):format(
        settings.total, #items, page, pages))
    for i, row in ipairs(rows) do
        local item = items[(page-1)*perPage+i]
        row.item = item
        row:SetShown(item ~= nil)
        if item then
            row:SetChecked(settings.db.selected[item.key] == true)
            row:SetEnabled(not InCombatLockdown())
            row.icon:SetTexture(texture(item.button))
            row.name:SetText(item.name)
        end
    end
end

local function refresh()
    if not launcher then return end
    if InCombatLockdown() then return renderSettings() end
    collect()
    local n, total = 0, 0
    for _, item in ipairs(items) do
        local b = item.button
        if settings.db.selected[item.key] then
            total = total + 1
            if not docked[b] then dock(b) end
            if b:IsShown() then
                local slot = docked[b]
                slot.x, slot.y = 30 + n%5*40, -(50 + math.floor(n/5)*40)
                anchor(b, slot)
                n = n + 1
            end
        elseif docked[b] then
            release(b)
        end
    end
    settings.total = total
    popup:SetSize(math.max(158, math.min(n, 5)*40 + 20), 40 + math.ceil(n/5)*40)
    if n == 0 then popup:Hide() end
    launcher:SetShown(n > 0)
    if settings:IsVisible() then renderSettings() end
end

local function place()
    local angle = settings.db.angle
    launcher:ClearAllPoints()
    launcher:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle)*(Minimap:GetWidth()/2+5),
        math.sin(angle)*(Minimap:GetHeight()/2+5))
end

local function drag()
    local x, y = GetCursorPosition()
    local cx, cy = Minimap:GetCenter()
    local scale = Minimap:GetEffectiveScale()
    settings.db.angle = math.atan2(y/scale-cy, x/scale-cx)
    place()
end

local function init()
    local db = PersonalSettingDB
    db.minimapIcons = db.minimapIcons or {selected = {}, angle = math.rad(135)}
    settings.db = db.minimapIcons
    settings.total = 0
    popup = CreateFrame("Frame", "JsuiIconPopup", UIParent, "BackdropTemplate")
    popup:Hide()
    popup:SetFrameStrata("DIALOG")
    popup:SetClampedToScreen(true)
    popup:SetPoint("TOPRIGHT", Minimap, "TOPLEFT", -14, 0)
    popup:EnableMouse(true)
    popup:SetBackdrop({bgFile="Interface\\Buttons\\WHITE8X8",
        edgeFile="Interface\\Tooltips\\UI-Tooltip-Border", edgeSize=14,
        insets={left=3,right=3,top=3,bottom=3}})
    popup:SetBackdropColor(.035,.05,.08,.97)
    popup:SetBackdropBorderColor(.86,.65,.25)
    label(popup, "GameFontNormal", 14, 12, "Jsui · 插件图标")
    local close = CreateFrame("Button", nil, popup, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", 0, 0)
    tinsert(UISpecialFrames, "JsuiIconPopup")
    popup:SetScript("OnShow", function(self) self:RegisterEvent("GLOBAL_MOUSE_DOWN") end)
    popup:SetScript("OnHide", function(self) self:UnregisterEvent("GLOBAL_MOUSE_DOWN") end)
    popup:SetScript("OnEvent", function(self)
        if not self:IsMouseOver() and not launcher:IsMouseOver() then self:Hide() end
    end)

    launcher = CreateFrame("Button", "JsuiIconLauncher", Minimap)
    launcher:Hide()
    launcher:SetSize(32,32)
    launcher:SetFrameLevel(Minimap:GetFrameLevel()+10)
    launcher:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    launcher:RegisterForDrag("LeftButton")
    launcher:SetHighlightTexture(136477)
    local icon = launcher:CreateTexture(nil, "ARTWORK")
    icon:SetSize(22,22)
    icon:SetPoint("CENTER")
    icon:SetTexture(iconPath)
    local rim = launcher:CreateTexture(nil, "OVERLAY")
    rim:SetSize(52,52)
    rim:SetPoint("TOPLEFT")
    rim:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    launcher:SetScript("OnDragStart", function(self)
        popup:Hide()
        self:SetScript("OnUpdate", drag)
    end)
    launcher:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
    launcher:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText("JustSummer‘sUI")
        GameTooltip:AddLine("左键展开或收起，右键设置，拖动调整位置", 1,1,1)
        GameTooltip:Show()
    end)
    launcher:SetScript("OnLeave", function() GameTooltip:Hide() end)
    launcher:SetScript("OnClick", function(_, key)
        if key == "RightButton" then
            popup:Hide()
            openSettings(settings)
        elseif popup:IsShown() then
            popup:Hide()
        else
            refresh()
            if launcher:IsShown() then popup:Show() end
        end
    end)
    place()
    Minimap:HookScript("OnSizeChanged", place)
end

function Icons.Setup(parent, show)
    settings, openSettings = parent, show
    label(parent, "GameFontHighlight", 16, 62, "勾选后收进 Jsui 图标，取消勾选恢复原位。战斗中暂停调整。")
    for i = 1, perPage do
        local row = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
        row:SetSize(28,28)
        row:SetPoint("TOPLEFT", 12 + (i-1)%2*255, -92 - math.floor((i-1)/2)*35)
        row:SetHitRectInsets(0,-216,0,0)
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(21,21)
        row.icon:SetPoint("LEFT", 32, 0)
        row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        row.name:SetPoint("LEFT", 62, 0)
        row.name:SetWidth(180)
        row.name:SetJustifyH("LEFT")
        row.name:SetMaxLines(1)
        row:SetScript("OnClick", function(self)
            if not InCombatLockdown() then
                settings.db.selected[self.item.key] = self:GetChecked() or nil
            end
            refresh()
        end)
        row:Hide()
        rows[i] = row
    end
    settings.count = label(parent, "GameFontNormal", 16, 394, "")
    local function button(x, caption, action)
        local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
        b:SetSize(80,24)
        b:SetPoint("TOPRIGHT", x, -388)
        b:SetText(caption)
        b:SetScript("OnClick", action)
        return b
    end
    settings.prev = button(-188, "上一页", function()
        page = page-1
        renderSettings()
    end)
    settings.next = button(-102, "下一页", function()
        page = page+1
        renderSettings()
    end)
    button(-16, "刷新", refresh)
    parent:SetScript("OnShow", refresh)
end

local events = CreateFrame("Frame")
for _, event in ipairs({"PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "ADDON_LOADED",
    "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED"}) do events:RegisterEvent(event) end
local queued = false
events:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_LOGIN" then init() end
    if not launcher then return end
    if event == "PLAYER_REGEN_DISABLED" then
        if settings:IsVisible() then renderSettings() end
        return
    end
    if not queued then
        queued = true
        C_Timer.After(.5, function() queued = false refresh() end)
    end
end)

local _, addon = ...
local W, T, M = {}, addon.PullTracker, addon.MythicPlus
addon.Waves = W
local owner, active
local modes = {"双波", "单波", "全部"}
local palette = {"ff76d6", "54f7bf", "ffbe59", "76ccff", "e3a0ff", "ffff88"}

BINDING_HEADER_PSET_WAVES = "JustSummer‘sUI · MDT 波次"
BINDING_NAME_PSET_PREV = "上一波"
BINDING_NAME_PSET_NEXT = "下一波"
BINDING_NAME_PSET_MODE = "切换显示范围"
BINDING_NAME_PSET_AUTO = "从当前波继续自动累计"

-- MDT 6.3 exposes ShowInterface but not ShowEnemyInfoFrame. Use the map's
-- own hover card and pin button. Never click a map blip (that edits pulls).
local function pinMonster(frame, blip)
    if not blip.OnEnter or not blip.OnLeave then return end
    blip:OnEnter()
    blip:OnLeave()
    for _, card in ipairs({frame:GetChildren()}) do
        if card.kind == "hover" and card.blip == blip and card:IsShown() then
            local pin = card.content:Find("pin")
            if pin then pin:Click() end
            return
        end
    end
end

local function findMonster(request)
    local frame = MDTFrame
    if not frame or not frame:IsVisible() then return false end
    if request.ui and request.ui:GetCurrentSection() ~= "maps" then
        request.ui:SetCurrentSection("maps")
        return false
    end
    local db = MythicDungeonToolsAPI:GetDB()
    if db.currentDungeonIdx ~= request.dungeon then
        if not request.switched then
            for i = 1, 40 do
                local button = _G["MDTDungeonButton"..i]
                if button and button.dungeonIdx == request.dungeon and button:IsVisible() then
                    request.switched = true
                    button:Click()
                    break
                end
            end
        end
        return false
    end
    local map, mob = frame.mapPanelFrame, request.mob
    if not map or not map:IsVisible() then return false end
    for _, blip in ipairs({map:GetChildren()}) do
        if blip.enemyIdx == mob.index and blip.cloneIdx == mob.clone
            and blip.data and blip.data.id == mob.id and blip:IsShown() then
            pinMonster(frame, blip)
            return true
        end
    end
    return false
end

local latestDetail
function W.OpenMonster(slot)
    local api, pull = MythicDungeonToolsAPI, slot:GetParent().pull
    if InCombatLockdown() or not api or not api.ShowInterface or not pull then return end
    local mob = pull.monsters[slot.first]
    if not mob or not mob.id or not pull.dungeonIndex then return end
    local request = {mob = mob, dungeon = pull.dungeonIndex}
    latestDetail, slot.pendingDetail = request, request
    if not pcall(api.ShowInterface, api, true) then return end
    if api.RegisterUIInitializer then
        api:RegisterUIInitializer(function(ui) request.ui = ui end)
    end
    -- The UI and map are built asynchronously. Leave MDT open if its
    -- controls change or this spawn is unavailable on the displayed floor.
    local attempts = 0
    local function resolve()
        if latestDetail ~= request or slot.pendingDetail ~= request or InCombatLockdown()
            or not slot:IsVisible() or slot:GetParent().pull ~= pull then return end
        local ok, done = pcall(findMonster, request)
        attempts = attempts + 1
        if ok and not done and attempts < 20 then C_Timer.After(.1, resolve) end
    end
    C_Timer.After(.1, resolve)
end

function PersonalSettingWaveCommand(command)
    W.Command(command, "")
end

-- Match the renderer's sorted (enemy, clone) index for this floor.
local ranks = {}
local function sortedKeys(t)
    local keys = {}
    for key in pairs(t) do keys[#keys+1] = key end
    table.sort(keys)
    return keys
end

local function routeCodes(route)
    if route.codes ~= nil then return route.codes end
    local index = route.dungeonIndex
    local enemies = addon.RouteCatalog[index].enemies
    if not ranks[index] then
        local lookup, n = {}, 0
        for _, enemy in ipairs(sortedKeys(enemies)) do
            local positions = enemies[enemy].positions or {}
            lookup[enemy] = {}
            for _, clone in ipairs(sortedKeys(positions)) do
                if (positions[clone][3] or 1) == 1 then
                    n = n + 1
                    lookup[enemy][clone] = n
                end
            end
        end
        ranks[index] = lookup
    end
    route.codes = false
    if route.presetID > 65535 or route.count + #route.pulls - 1 > 5376 then return end
    local codes = {}
    for wave, pull in ipairs(route.pulls) do
        if wave > 1 then codes[#codes+1] = 0 end
        for _, entry in ipairs(pull.entries) do
            local rank = ranks[index][entry.enemyIndex][entry.clone]
            if not rank or rank > 511 then return end
            codes[#codes+1] = rank
        end
    end
    route.codes = codes
    return codes
end

-- 24 x 6 physical pixels. Repeat identity and controls on every page.
local PAGE_SIZE = 21
function W.Packet(route, current, nextWave, settings, page)
    local codes = routeCodes(route)
    local hash = route.signature
    local temple = route.mapID == 250
    local bytes = {temple and 1 or 2, temple and 250 or route.dungeonIndex,
        math.floor(hash / 65536), math.floor(hash / 256) % 256,
        hash % 256, current, nextWave, settings.mode, settings.theme, settings.radius, settings.opacity}
    local pages = 1
    if codes then
        pages = math.max(1, math.ceil(#codes / PAGE_SIZE))
        page = (page or 0) % pages
        bytes[1], bytes[2] = 5, route.dungeonIndex
        bytes[12], bytes[13] = math.floor(route.presetID / 256), route.presetID % 256
        bytes[14], bytes[15] = math.floor(#codes / 256), #codes % 256
        -- New local presets may not yet have a UID. Never mutate MDT to assign one.
        local uid = type(route.uid) == "string" and route.uid or ""
        for i = 1, 11 do bytes[15+i] = uid:byte(i) or 0 end
        bytes[27] = page
    end
    local check = 0
    if codes then
        for _, value in ipairs(bytes) do check = (check * 257 + value) % 65521 end
    else
        for _, value in ipairs(bytes) do check = (check * 31 + value) % 256 end
        bytes[12] = check
    end
    local cells, buffer, bits = {3,5,3}, 0, 0
    for _, byte in ipairs(bytes) do
        buffer, bits = buffer * 256 + byte, bits + 8
        while bits >= 3 do
            bits = bits - 3
            cells[#cells + 1] = math.floor(buffer / 2^bits)
            buffer = buffer % 2^bits
        end
    end
    if codes then
        for i = 1, PAGE_SIZE do
            local code = codes[page * PAGE_SIZE + i] or 0
            check = (check * 257 + code) % 65521
            cells[#cells+1] = math.floor(code / 64)
            cells[#cells+1] = math.floor(code / 8) % 8
            cells[#cells+1] = code % 8
        end
        for shift = 15, 0, -3 do cells[#cells+1] = math.floor(check / 2^shift) % 8 end
    else
        cells[#cells+1] = 6
    end
    return cells, pages
end

local function fit(strip)
    local scale = strip:GetParent():GetEffectiveScale()
    if GetPhysicalScreenSize then
        local width = GetPhysicalScreenSize()
        if width and width > 0 then
            scale = scale * width / (UIParent:GetWidth() * UIParent:GetEffectiveScale())
        end
    end
    if not scale or scale <= 0 then return end
    if strip.lastScale ~= scale then
        strip.lastScale = scale
        strip:SetScale(1 / scale)
    end
    -- Centering an even-height grid on a half-pixel title can duplicate rows.
    -- Snap the origin once, keeping the title as the relative anchor.
    local title = strip:GetParent().title
    local right = title:GetRight()
    local _, center = title:GetCenter()
    if issecretvalue(right) or issecretvalue(center) or not right or not center then return end
    local x, y = right * scale, center * scale
    local dx = math.floor(x + 8.5) - x
    local dy = math.floor(y + strip:GetHeight() / 2 + .5) - y
    if strip.dx ~= dx or strip.dy ~= dy then
        strip.dx, strip.dy = dx, dy
        strip:ClearAllPoints()
        strip:SetPoint("TOPLEFT", title, "RIGHT", dx, dy)
    end
end

-- v5: four red levels and two blue levels. Green balances linear sRGB
-- luminance to match gray 60, so page changes mostly shift hue.
local quietColors = {
    {36,67,44}, {36,64,76}, {52,63,44}, {52,60,76},
    {68,59,44}, {68,55,76}, {84,52,44}, {84,48,76},
}

local function paintPage(strip)
    local cells, pages = W.Packet(strip.route, strip.wave, strip.following, PersonalSettingDB.waves, strip.page)
    strip.pages = pages
    local step = #cells == 36 and 2 or 1
    local cols = 24 / step
    for i = #cells+1, strip.used or 0 do strip[i]:Hide() end
    strip.used = #cells
    for i, value in ipairs(cells) do
        local cell = strip[i]
        if not cell then
            cell = strip:CreateTexture(nil, "ARTWORK")
            strip[i] = cell
        end
        if cell.step ~= step then
            cell.step = step
            cell.symbol = nil
            cell:ClearAllPoints()
            cell:SetSize(step, step)
            cell:SetPoint("TOPLEFT", ((i-1)%cols)*step, -math.floor((i-1)/cols)*step)
        end
        if cell.symbol ~= value then
            cell.symbol = value
            if step == 1 and i > 6 then
                local rgb = quietColors[value+1]
                cell:SetColorTexture(rgb[1]/255, rgb[2]/255, rgb[3]/255, 1)
            else
                local high, low = i <= 3 and .88 or .68, i <= 3 and .18 or .32
                cell:SetColorTexture(value >= 4 and high or low,
                    value % 4 >= 2 and high or low, value % 2 == 1 and high or low, 1)
            end
        end
        cell:Show()
    end
end

local function create(panel)
    local bar = M.CreateWavePanel(panel, W.Command)
    local strip = CreateFrame("Frame", nil, bar)
    bar.strip = strip
    strip:SetSize(24, 6)
    strip:SetPoint("LEFT", bar.title, "RIGHT", 8, 0)
    strip:SetScript("OnShow", fit)
    strip:SetScript("OnUpdate", function(self, elapsed)
        if self.pages and self.pages > 1 then
            self.elapsed = (self.elapsed or 0) + elapsed
            if self.elapsed >= .1 then
                self.elapsed = 0
                self.page = (self.page + 1) % self.pages
                paintPage(self)
            end
        end
        self.delay = (self.delay or 0) + elapsed
        if self.delay >= .5 then
            self.delay = 0
            fit(self)
        end
    end)
    panel.waveBar = bar
    return bar
end

local function color(number, theme)
    return "|cff" .. palette[(number-1+theme*2)%6+1] .. number .. "|r"
end

function W.Show(panel, run)
    owner, active = panel, run
    local settings, route = PersonalSettingDB.waves, run.route
    local visible = settings.enabled and route and not run.finished
    if not visible then
        if panel.waveBar then panel.waveBar:Hide() end
        return
    end
    local bar = panel.waveBar or create(panel)
    bar:Show()
    local wave, note = T.Current(run)
    local manual = run.normal or run.manualPull or not settings.auto
    bar.auto:SetText(manual and "手动" or "自动")
    bar.auto:SetEnabled(not run.normal)
    bar.mode:SetText(modes[settings.mode])
    local valid = wave and route.pulls[wave]
    local following = valid and T.Next(route, wave, 1)
    local label = wave and "路线结束" or "等待进度"
    if valid then
        label = "第 " .. color(wave, settings.theme) .. "/" .. #route.pulls .. " 波"
        if note then label = label .. " ?" end
    end
    bar.text:SetText(label)
    M.ShowWaveMonsters(bar.monsters, valid, route.total)
    addon.WaveNotes.Show(bar, route, valid and wave)
    if not valid or not addon.OverlayDungeons[route.dungeonIndex] or #route.pulls > 255 then
        bar.strip:Hide()
        return
    end
    local strip = bar.strip
    local old = strip.route
    if not old or old.dungeonIndex ~= route.dungeonIndex or old.uid ~= route.uid
        or old.presetID ~= route.presetID or old.signature ~= route.signature then
        strip.page, strip.elapsed = 0, 0
    end
    strip.route, strip.wave, strip.following = route, wave, settings.mode == 1 and following or 0
    fit(strip)
    paintPage(strip)
    bar.strip:Show()
end

function W.Release(panel)
    if owner == panel then owner, active = nil, nil end
end

function W.Command(command, args)
    local run, settings = active, PersonalSettingDB.waves
    if not run or not run.route or not settings.enabled then
        return print(run and run.routeError or "请启用地下城和 MDT 波次面板，并选择有效路线。")
    end
    if command == "waves" then
        settings.mode = settings.mode % 3 + 1
    elseif command == "resume" then
        if run.normal then return print("普通地下城使用手动切波。") end
        if run.manualPull or not settings.auto then
            T.Resume(run)
        else
            run.manualPull = T.Current(run) or T.Next(run.route, 0, 1)
        end
    else
        local message = T.Command(run, command, args)
        if message then print(message) end
    end
    W.Show(owner, run)
end

function W.Setup(page)
    local buttons = {}
    local function option(key, title, values, labels)
        local b = CreateFrame("Button", nil, page, "UIPanelButtonTemplate")
        b:SetSize(265, 26)
        b:SetPoint("TOPLEFT", 16, -58-#buttons*34)
        local function refresh(change)
            local settings = PersonalSettingDB.waves
            for i, v in ipairs(values) do
                if v == settings[key] then
                    if change then i = i % #values + 1 end
                    settings[key] = values[i]
                    b:SetText(title .. "  " .. labels[i])
                    break
                end
            end
        end
        buttons[#buttons+1] = refresh
        b:SetScript("OnClick", function()
            refresh(true)
            if active and key == "auto" then
                active.manualPull, active.anchor, active.lastPercent = nil, nil, nil
            end
            M.RefreshRoute()
        end)
    end
    option("enabled", "波次面板与彩点", {true,false}, {"开启","关闭"})
    option("auto", "大秘境自动推算", {true,false}, {"开启","关闭"})
    option("mode", "小地图显示", {1,2,3}, modes)
    option("theme", "波次配色", {0,1}, {"粉色起始","橙色起始"})
    option("radius", "点位半径", {2,3,4}, {"小","中","大"})
    option("opacity", "不透明度", {60,80,100}, {"60%","80%","100%"})
    local help = page:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    help:SetPoint("TOPLEFT", 16, -280)
    help:SetWidth(455)
    help:SetJustifyH("LEFT")
    help:SetText("点击选项切换。普通地下城手动切波，大秘境可点击手动或自动切换。\n双波显示当前与下一波。彩点需要启动小地图定位程序。\n标题旁的色块用来同步设置，请保持可见。快捷键可在游戏按键设置中绑定。")
    page:SetScript("OnShow", function() for _, refresh in ipairs(buttons) do refresh(false) end end)
end

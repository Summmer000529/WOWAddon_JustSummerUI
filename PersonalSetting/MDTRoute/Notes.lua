local _, addon = ...
local N, M = {}, addon.MythicPlus
addon.WaveNotes = N

local function selected(dungeon)
    local api = MythicDungeonToolsAPI
    local db = api and api.GetDB and api:GetDB()
    if not db or not db.presets or not db.currentPreset then return end
    -- Only the in-game wave panel can fall back to a different route.
    local exact = dungeon == nil
    dungeon = dungeon or db.currentDungeonIdx
    local preset, id = addon.RoutePreset(db, dungeon, exact)
    if preset and type(preset.value) == "table" and preset.value.pulls then
        return preset, dungeon, id
    end
end

local function parse(obj)
    if type(obj) ~= "table" or not obj.n or type(obj.d) ~= "table" or not obj.d[4] then return end
    local s = obj.d[5]
    if type(s) ~= "string" then return end
    local number, body = s:match("^%s*%[[Pp](%d+)%]%s*(.*)$")
    return tonumber(number), body
end

local function find(preset, wave)
    local found, value
    for index, obj in pairs(preset.objects or {}) do
        local number, body = parse(obj)
        if number == wave then
            if found then return found, value, true end
            found, value = index, body
        end
    end
    return found, value
end

-- Anchor near the first spawn in MDT enemy/clone order, even
-- when editing another floor or when MDT's map has not been opened.
local function position(dungeon, pull)
    local data = addon.RouteCatalog[dungeon]
    if not data or C_AddOns.GetAddOnMetadata("MythicDungeonTools", "Version") ~= addon.RouteCatalogVersion then return end
    local best, enemy, clone
    for key, clones in pairs(pull) do
        local index = tonumber(key)
        local npc = index and data.enemies[index]
        if npc and type(clones) == "table" then
            for _, id in pairs(clones) do
                if npc.positions[id] and (not best or index < enemy or (index == enemy and id < clone)) then
                    best, enemy, clone = npc.positions[id], index, id
                end
            end
        end
    end
    return best
end

-- Use unscaled MDT coordinates. The entrance captures the whole square,
-- including the transparent corners. Reserve space for the pin as well.
local function freePoint(data, anchor, objects, ignore)
    local floor = anchor[3]
    local function overlaps(x, y, point, gap)
        return point[3] == floor and math.abs(x - point[1]) < gap and math.abs(y - point[2]) < gap
    end
    local function clear(x, y)
        if x < 9 or x > 831 or y < -546 or y > -9 then return false end
        if overlaps(x, y, data.entrance, data.entrance[4] + 9) then return false end
        for _, npc in pairs(data.enemies) do
            for _, spawn in pairs(npc.positions) do
                if overlaps(x, y, spawn, npc.boss and 30 or 17) then return false end
            end
        end
        for i, obj in pairs(objects) do
            if i ~= ignore and obj.n and obj.d and obj.d[4] and overlaps(x, y, obj.d, 18) then return false end
        end
        return true
    end
    for radius = 18, 90, 6 do
        for step = 0, 15 do
            local angle = step * math.pi / 8
            local x = anchor[1] + math.cos(angle) * radius
            local y = anchor[2] + math.sin(angle) * radius
            if clear(x, y) then return x, y end
        end
    end
end

-- MDT caches the text and array index on the visible map pins.
local function syncPin(preset, index, value, moved)
    local map = MDTFrame and MDTFrame.mapPanelFrame
    if not map or selected() ~= preset then return end
    for _, pin in ipairs({map:GetChildren()}) do
        if pin.noteIdx and pin.objectIndex and pin:IsShown() then
            if pin.objectIndex == index then
                if value then pin.tooltipText = value else pin:Hide() end
                if moved and MDTFrame.mapPanelTile1 then
                    local scale = pin:GetWidth() / 12
                    pin:ClearAllPoints()
                    pin:SetPoint("CENTER", MDTFrame.mapPanelTile1, "TOPLEFT", moved[1] * scale, moved[2] * scale)
                end
            elseif not value and pin.objectIndex > index then
                pin.objectIndex = pin.objectIndex - 1
            end
        end
    end
end

-- MDT 6.3 builds native pins only during a map redraw. Reactivate the
-- selected preset through its route list, even when filtered out of view.
local routes, pendingView
local function redraw(preset)
    local current, _, index = selected()
    local props = routes and routes.kitProps
    if current ~= preset or not props or not props.onActivate or not routes.Emit
        or not MDTFrame or InCombatLockdown() then return end
    local map, scroll = MDTFrame.mapPanelFrame, MDTFrame.scrollFrame
    if not map or not scroll then return end
    local view = {
        preset = preset, floor = preset.value.currentSublevel,
        scale = map:GetScale(), x = scroll:GetHorizontalScroll(), y = scroll:GetVerticalScroll(),
        maxX = scroll.maxX, maxY = scroll.maxY, zoomedIn = scroll.zoomedIn,
    }
    pendingView = view
    local db = MythicDungeonToolsAPI:GetDB()
    local difficulty = db.currentDifficulty
    routes:Emit("onActivate", {kind = "route", idx = index, key = index})
    -- UpdateMap synchronously loads the preset's saved key level.
    if selected() == preset then db.currentDifficulty = difficulty end
    C_Timer.After(1, function()
        if pendingView == view then pendingView = nil end
    end)
end

-- UpdateMap resets zoom immediately before refreshing the pull list.
local function restoreView()
    local view = pendingView
    pendingView = nil
    if not view or selected() ~= view.preset or view.preset.value.currentSublevel ~= view.floor then return end
    local map, scroll = MDTFrame.mapPanelFrame, MDTFrame.scrollFrame
    map:SetScale(view.scale)
    scroll.maxX, scroll.maxY, scroll.zoomedIn = view.maxX, view.maxY, view.zoomedIn
    scroll:SetHorizontalScroll(view.x)
    scroll:SetVerticalScroll(view.y)
end

local function write(preset, dungeon, wave, index, body)
    local objects = preset.objects
    if body == "" then
        if index then
            if index <= #objects then table.remove(objects, index) else objects[index] = nil end
            syncPin(preset, index)
            redraw(preset)
        end
        return true
    end
    local text = ("[P%d] %s"):format(wave, body)
    local point = position(dungeon, preset.value.pulls[wave])
    if index then
        local d = objects[index].d
        d[5] = text
        -- Only relocate pins still at our original automatic offset.
        local moved
        if point and d[3] == point[3] and math.abs(d[1] - point[1] - 12) < .01
            and math.abs(d[2] - point[2]) < .01 then
            local x, y = freePoint(addon.RouteCatalog[dungeon], point, objects, index)
            if x then d[1], d[2], moved = x, y, d end
        end
        syncPin(preset, index, text, moved)
    else
        if not point then return print("无法定位刷新点，请在 MDT 地图上手动添加 [P"..wave.."] 便签。") end
        objects = objects or {}
        local x, y = freePoint(addon.RouteCatalog[dungeon], point, objects)
        if not x then return print("附近没有空位，请在 MDT 地图上手动添加 [P"..wave.."] 便签。") end
        preset.objects = objects
        objects[#objects+1] = {n = true, d = {x, y, point[3], true, text}}
        redraw(preset)
    end
    return true
end

local function edit(preset, dungeon, wave, panel)
    if not preset or not wave or InCombatLockdown() then return end
    local pull = preset.value.pulls[wave]
    if not pull then return end
    local index, value, conflict = find(preset, wave)
    if conflict then return print("MDT 有多个 [P"..wave.."] 便签，请先在地图上合并。") end
    local key = panel and panel.key
    M.EditNote(wave, value or (panel and panel.value), function(input)
        if InCombatLockdown() then return end
        local current = selected(panel and dungeon or nil)
        local now, text, duplicate = find(preset, wave)
        if preset ~= current or preset.value.pulls[wave] ~= pull or duplicate
            or index ~= now or text ~= value or (panel and panel.key ~= key) then
            return print("路线、波次或便签已变化，请重新打开备注。")
        end
        local body = input:match("^%s*(.-)%s*$")
        if write(preset, dungeon, wave, index, body) then
            -- Only migrate a private note after explicit confirmation in the panel.
            local old = PersonalSettingDB.waves.notes
            if old and key and not index then old[key] = nil end
            M.RefreshRoute()
        end
    end)
end

function N.EditPanel(panel)
    edit(panel.preset, panel.dungeon, panel.wave, panel)
end

function N.Show(bar, route, wave)
    local preset = route.preset
    bar.notes.preset, bar.notes.dungeon = preset, route.dungeonIndex
    if not wave or not preset or type(preset.value) ~= "table" or not preset.value.pulls
        or preset.value.pulls[wave] ~= route.pulls[wave].source then
        return M.ShowWaveNote(bar)
    end
    local identity = route.uid and route.uid ~= "" and ("uid:" .. route.uid)
        or ("preset:" .. route.presetID .. ":" .. route.signature)
    local key = route.mapID .. ":" .. identity .. ":" .. wave
    local _, body, conflict = find(preset, wave)
    local old = PersonalSettingDB.waves.notes
    if conflict then body = "同一波有多条备注，请在 MDT 中合并" end
    M.ShowWaveNote(bar, key, wave, body or (old and old[key]))
end

-- MDT 6.3 reuses the pull tables when moving or inserting rows. Track
-- references only while this preset is open; never infer from NPC names.
local previous, order
local function trackOrder(preset)
    local pulls = preset.value.pulls
    local changed = previous ~= preset or #pulls ~= #order
    if not changed then
        for i, pull in ipairs(pulls) do
            if order[i] ~= pull then changed = true break end
        end
    end
    if not changed then return end
    if previous == preset then
        local indices, shared = {}, false
        for i, pull in ipairs(pulls) do indices[pull] = i end
        for _, pull in ipairs(order) do
            if indices[pull] then shared = true break end
        end
        if shared or #pulls < #order then
            for index, obj in pairs(preset.objects or {}) do
                local wave, body = parse(obj)
                if wave and order[wave] then
                    -- Keep deleted/merged pulls' text recoverable on the map.
                    local target = indices[order[wave]] or 0
                    if target ~= wave then
                        obj.d[5] = ("[P%d] %s"):format(target, body)
                        syncPin(preset, index, obj.d[5])
                    end
                end
            end
        end
        C_Timer.After(0, M.RefreshRoute)
    end
    previous, order = preset, {}
    for i, pull in ipairs(pulls) do order[i] = pull end
end

local buttons = {}
local function addButton(row)
    -- Leave the portrait and both forces fields untouched.
    local number = row.kitNumber
    local point, relative, anchor, x, y = number:GetPoint()
    number:ClearAllPoints()
    number:SetPoint(point, relative, anchor, x, y + 7)
    local b = CreateFrame("Button", nil, row)
    b:SetSize(22, 15)
    b:SetPoint("TOP", number, "CENTER", 0, -8)
    b:SetNormalFontObject("GameFontNormalSmall")
    b:SetHighlightFontObject("GameFontHighlightSmall")
    b:SetScript("OnClick", function()
        local item = row.kitItem
        local preset, dungeon = selected()
        if item and item.kind == "pull" and preset == previous then
            edit(preset, dungeon, item.index)
        end
    end)
    buttons[row] = b
    return b
end

local function paint(list)
    if InCombatLockdown() then return end
    local preset = selected()
    if not preset then return end
    trackOrder(preset)
    local marked = {}
    for _, obj in pairs(preset.objects or {}) do
        local wave = parse(obj)
        if wave then marked[wave] = true end
    end
    for _, row in pairs(list.kitRows) do
        local item = row.kitItem
        if row.kitNumber and item and item.kind == "pull" then
            local b = buttons[row] or addButton(row)
            local label = marked[item.index] and "注" or "+"
            if b.caption ~= label then
                b.caption = label
                b:SetText(label)
            end
            if b.locked then b:EnableMouse(true) b.locked = nil end
        end
    end
end

-- The UI addon and the virtualized rows are both created lazily.
local watcher = CreateFrame("Frame")
watcher:RegisterEvent("PLAYER_REGEN_DISABLED")
watcher:SetScript("OnEvent", function()
    for _, b in pairs(buttons) do
        b:EnableMouse(false)
        b.locked = true
    end
end)
local function install(list)
    hooksecurefunc(list, "SetItems", function(self)
        if pendingView then restoreView() end
        paint(self)
    end)
    list:HookScript("OnHide", function()
        previous, order = nil, nil
        C_Timer.After(0, M.RefreshRoute)
    end)
    list:HookScript("OnShow", paint)
    local elapsed = 0
    list:HookScript("OnUpdate", function(self, delta)
        elapsed = elapsed + delta
        if elapsed >= .2 then
            elapsed = 0
            paint(self)
        end
    end)
    paint(list)
end

local delay = 0
watcher:SetScript("OnUpdate", function(self, delta)
    delay = delay + delta
    if delay < .4 then return end
    delay = 0
    if not MDTSidePanel then return end
    for _, child in ipairs({MDTSidePanel:GetChildren()}) do
        if child.Find and child.kitChildren then
            local list = child:Find("pulls")
            if list and list.kitRows and list.SetItems then
                routes = child:Find("routes")
                self:SetScript("OnUpdate", nil)
                install(list)
                break
            end
        end
    end
end)

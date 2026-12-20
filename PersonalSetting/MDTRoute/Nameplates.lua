local _, addon = ...
local Plates = {}
addon.RoutePlates = Plates

local events = CreateFrame("Frame")
local run, watching, timer
local labels, shown, units = {}, {}, {}
local temple = addon.RouteCatalog[20]
local capture = addon.RouteCapture
local function readable(value)
    if not issecretvalue(value) then return value end
end

local function signature(unit)
    if readable(UnitIsPlayer(unit)) ~= false or readable(UnitCanAttack("player", unit)) ~= true
        or readable(UnitIsDeadOrGhost(unit)) ~= false then return end
    local level = readable(UnitLevel(unit))
    local class = readable(UnitClassification(unit))
    local power = readable(UnitPowerType(unit))
    local reaction = readable(UnitReaction(unit, "player"))
    if level and class and power and reaction then
        return table.concat({level, class, power, reaction}, "/"), level
    end
end

local function clear()
    for _, label in pairs(shown) do label:Hide() end
    wipe(shown)
end

local function mark(unit, plate, number)
    local label = labels[plate]
    if not label then
        label = plate:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        label:SetPoint("BOTTOM", plate, "TOP", 0, 30)
        label:SetTextColor(0.85, 0.89, 0.95)
        label:SetShadowOffset(1, -1)
        labels[plate] = label
    end
    label:SetText(("?  第 %d 波"):format(number))
    label:Show()
    shown[unit] = label
end

local function refresh(forceCombat)
    clear()
    if not watching then return end
    local combat = forceCombat or InCombatLockdown() or readable(UnitAffectingCombat("player"))
    if combat and PersonalSettingDB.templeCapture == false then return end
    local keys, visible = {}, {}
    for unit in pairs(units) do
        if C_NamePlate.GetNamePlateForUnit(unit) then
            local key = signature(unit)
            if key then
                keys[unit] = key
                visible[key] = (visible[key] or 0) + 1
            end
        end
    end
    capture.Observe(run, visible, combat)
    if combat or not PersonalSettingDB.templePlates or not run.route then return end
    local number, uncertain = addon.PullTracker.Current(run)
    local pull = run.route.pulls[number]
    if not pull or uncertain then return end
    local matches = addon.MatchCandidates(pull, visible, PersonalSettingDB.templeTraits or {})
    for unit, key in pairs(keys) do
        if matches[key] then
            local plate = C_NamePlate.GetNamePlateForUnit(unit)
            if plate then mark(unit, plate, number) end
        end
    end
end

local function schedule()
    if timer then return end
    timer = C_Timer.NewTimer(0.15, function()
        timer = nil
        refresh()
    end)
end

events:SetScript("OnEvent", function(_, event, unit)
    if event == "PLAYER_REGEN_DISABLED" then
        capture.Start(run)
        refresh(true)
    elseif event == "PLAYER_REGEN_ENABLED" then
        capture.Finish(run, "done")
    end
    if event == "NAME_PLATE_UNIT_REMOVED" or event == "NAME_PLATE_UNIT_ADDED" then
        units[unit] = event == "NAME_PLATE_UNIT_ADDED" or nil
        clear()
    end
    schedule()
end)

function Plates.Update(current)
    run = current
    local enabled = run and not run.finished and run.mapID == temple.mapID
        and (PersonalSettingDB.templePlates or PersonalSettingDB.templeCapture ~= false)
    if not enabled then
        if watching then
            if run and run.finished then capture.Finish(run, "completed") end
            capture.Stop()
            events:UnregisterAllEvents()
            if timer then timer:Cancel() end
            timer, watching = nil, nil
            clear()
            wipe(units)
        end
        return
    end
    if not watching then
        watching = true
        events:RegisterEvent("NAME_PLATE_UNIT_ADDED")
        events:RegisterEvent("NAME_PLATE_UNIT_REMOVED")
        events:RegisterEvent("PLAYER_REGEN_DISABLED")
        events:RegisterEvent("PLAYER_REGEN_ENABLED")
        for i = 1, 40 do
            local unit = "nameplate" .. i
            if C_NamePlate.GetNamePlateForUnit(unit) then units[unit] = true end
        end
    end
    refresh()
end

local picker
local function learn(args)
    local id = tonumber(args:match("^%d+$") or args:match("^forget (%d+)$") or "")
    local enemy
    for _, record in pairs(temple.enemies) do
        if record.id == id then enemy = record break end
    end
    if args ~= "" and (not enemy or enemy.boss) then
        return print("选中神庙小怪后输入 /pset learn NPC编号，删除用 /pset learn forget NPC编号。")
    end
    local traits = PersonalSettingDB.templeTraits or {}
    if args:match("^forget ") then
        traits[id] = nil
        refresh()
        return print("已移除特征", enemy.name)
    end
    local _, _, _, _, _, _, _, instance = GetInstanceInfo()
    if readable(instance) ~= 1877 or InCombatLockdown() then
        return print("请在塞塔里斯神庙脱战后记录。")
    end
    local key, level
    if readable(UnitExists("target")) then key, level = signature("target") end
    if not key then return print("请选择特征可读的存活敌方怪物。") end
    local actual = UnitCreatureID and readable(UnitCreatureID("target"))
    if args == "" then
        local route, err = addon.ReadRoute()
        if not route then return print(err) end
        if route.mapID ~= temple.mapID then return print("请在 MDT 中选择神庙路线。") end
        local choices, seen = {}, {}
        for _, pull in ipairs(route.pulls) do
            for _, entry in ipairs(pull.entries) do
                if not seen[entry.id] and not entry.boss and entry.level == level
                    and (not actual or actual == entry.id)
                    and (not traits[entry.id] or traits[entry.id] == key) then
                    choices[#choices + 1] = entry
                    seen[entry.id] = true
                end
            end
        end
        if #choices == 0 then return print("当前路线中没有特征相符的候选。") end
        if not picker then
            picker = CreateFrame("Frame", "PersonalSettingLearn", UIParent, "BasicFrameTemplateWithInset")
            picker:SetPoint("CENTER")
            picker:SetFrameStrata("DIALOG")
            tinsert(UISpecialFrames, picker:GetName())
            local title = picker:CreateFontString(nil, "OVERLAY", "GameFontNormal")
            title:SetPoint("TOP", 0, -6)
            title:SetText("按目标名称选择 · 点击后保存")
            picker:RegisterEvent("PLAYER_TARGET_CHANGED")
            picker:RegisterEvent("PLAYER_REGEN_DISABLED")
            picker:RegisterEvent("PLAYER_LEAVING_WORLD")
            picker:SetScript("OnEvent", function(self) self:Hide() end)
            picker.buttons = {}
        end
        for _, button in ipairs(picker.buttons) do button:Hide() end
        local rows = math.min(10, #choices)
        picker:SetSize(24 + 228 * math.ceil(#choices / rows), 46 + rows * 28)
        for i, entry in ipairs(choices) do
            local button = picker.buttons[i]
            if not button then
                button = CreateFrame("Button", nil, picker, "UIPanelButtonTemplate")
                button:SetSize(226, 26)
                button:SetPoint("TOPLEFT", 12 + math.floor((i-1)/10)*228, -32 - ((i-1)%10)*28)
                button:SetScript("OnClick", function(self)
                    picker:Hide()
                    if signature("target") ~= self.key then return print("目标已变，请重新选择。") end
                    learn(tostring(self.id))
                end)
                picker.buttons[i] = button
            end
            button.id, button.key = entry.id, key
            button:SetText(entry.name .. (traits[entry.id] and "（已记录）" or ""))
            button:Show()
        end
        picker:Show()
        return
    end
    if level ~= enemy.level then return print("目标等级与 MDT 中的 " .. enemy.name .. " 不符。") end
    if actual and actual ~= id then return print("目标 NPC 编号不符。") end
    if traits[id] and traits[id] ~= key then
        return print("已有不同特征，如需更正请先输入 /pset learn forget " .. id)
    end
    traits[id] = key
    PersonalSettingDB.templeTraits = traits
    refresh()
    print("已按指定编号记录", enemy.name, id, key)
end

function Plates.Command(command, args)
    if command == "capture" or command == "replay" then
        capture.Command(command, args)
        return Plates.Update(run)
    end
    if command == "learn" then return learn(args) end
    if args == "on" or args == "off" then
        PersonalSettingDB.templePlates = args == "on"
        Plates.Update(run)
    end
    local count = 0
    for _ in pairs(shown) do count = count + 1 end
    print("神庙候选提示", PersonalSettingDB.templePlates and "开启" or "关闭",
        "当前标记", count, "· /pset plates on 或 off")
    for _, enemy in ipairs(temple.enemies) do
        local key = PersonalSettingDB.templeTraits and PersonalSettingDB.templeTraits[enemy.id]
        if key then print(enemy.name, enemy.id, key) end
    end
end

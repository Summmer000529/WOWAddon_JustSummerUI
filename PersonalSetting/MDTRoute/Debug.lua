local _, addon = ...
local events = CreateFrame("Frame")
local enabled, pending, followup, focusTimer
local lastPeace, beforeCombat
local units, labels, active = {}, {}, {}
local version, build, _, interface = GetBuildInfo()
local addonVersion = C_AddOns.GetAddOnMetadata("PersonalSetting", "Version") or "?"
local client = ("%s.%s/%s"):format(version, build, interface)

-- Convert each return independently before any comparison or formatting.
local function readable(value)
    if issecretvalue(value) then return "secret" end
    if value == nil then return "nil" end
    return value
end

local function probe(fn, ...)
    if not fn then return "missing", "missing", "missing" end
    local ok, a, b, c = pcall(fn, ...)
    if not ok then return "error", "error", "error" end
    return readable(a), readable(b), readable(c)
end

local function center(plate)
    if not plate.GetCenter then return "missing" end
    local ok, x, y = pcall(plate.GetCenter, plate)
    x, y = readable(x), readable(y)
    if not ok then
        local detail = type(x) == "string" and x:gsub("[|%c]", " "):sub(1, 180) or "unknown"
        return "error centerError=" .. detail
    end
    if type(x) == "number" then x = ("%.1f"):format(x) end
    if type(y) == "number" then y = ("%.1f"):format(y) end
    return tostring(x) .. "," .. tostring(y)
end

local function comparable(value)
    if type(value) ~= "number" then return "-" end
    local ok = pcall(function() return value > 0 end)
    return ok and "yes" or "no"
end

local function hide(unit)
    if active[unit] then
        active[unit]:Hide()
        active[unit] = nil
    end
end

local function hideAll()
    for unit in pairs(active) do hide(unit) end
end

local function mark(unit, plate, id, points)
    local label = labels[plate]
    if not label then
        label = plate:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        label:SetPoint("BOTTOM", plate, "TOP", 0, 16)
        label:SetTextColor(1, 0.8, 0.2)
        labels[plate] = label
    end
    active[unit] = label
    label:SetText(("测%s  ID %s  分 %s"):format(unit:match("%d+") or "?", id, points))
    label:Show()
end

local function inspect(unit, plate, combat)
    local player = probe(UnitIsPlayer, unit)
    local attack = probe(UnitCanAttack, "player", unit)
    if player == true or attack == false then return end
    if player ~= false or attack ~= true then
        return ("%s player=%s attack=%s"):format(unit, tostring(player), tostring(attack))
    end

    local identity = probe(C_Secrets and C_Secrets.ShouldUnitIdentityBeSecret, unit)
    local id = probe(UnitCreatureID, unit)
    local guid = probe(UnitGUID, unit)
    local name = probe(UnitName, unit)
    local level = probe(UnitLevel, unit)
    local class = probe(UnitClassification, unit)
    local power, token = probe(UnitPowerType, unit)
    local points, second, percent = probe(C_ScenarioInfo.GetUnitCriteriaProgressValues, unit)
    local health = probe(UnitHealthMax, unit)
    local maximum = probe(UnitPowerMax, unit)
    local mana = probe(UnitPowerMax, unit, 0)
    local energy = probe(UnitPowerMax, unit, 3)
    local creature = probe(UnitCreatureType, unit)
    local family = probe(UnitCreatureFamily, unit)
    local reaction = probe(UnitReaction, unit, "player")
    local squared, valid = probe(UnitDistanceSquared, unit)
    local inRange, checked = probe(UnitInRange, unit)
    local interact = "skipped"
    if not combat then
        local near = probe(CheckInteractDistance, unit, 3)
        local far = probe(CheckInteractDistance, unit, 4)
        interact = tostring(near) .. "/" .. tostring(far)
    end
    local fields = {
        unit, "identitySecret=" .. tostring(identity), "id=" .. tostring(id),
        "guid=" .. tostring(guid), "name=" .. tostring(name), "level=" .. tostring(level),
        "class=" .. tostring(class), "power=" .. tostring(power) .. "/" .. tostring(token),
        "points=" .. tostring(points), "criteria2=" .. tostring(second), "pct=" .. tostring(percent),
        "comparable=" .. comparable(points) .. "/" .. comparable(percent),
        "hpMax=" .. tostring(health), "powerMax=" .. tostring(maximum),
        "manaMax=" .. tostring(mana), "energyMax=" .. tostring(energy),
        "maxComparable=" .. comparable(health) .. "/" .. comparable(maximum)
            .. "/" .. comparable(mana) .. "/" .. comparable(energy),
        "type=" .. tostring(creature), "family=" .. tostring(family), "reaction=" .. tostring(reaction),
        "distSq=" .. tostring(squared), "distValid=" .. tostring(valid),
        "inRange=" .. tostring(inRange), "checked=" .. tostring(checked), "interact3/4=" .. interact,
    }
    if plate then
        local marked = false
        if not combat then marked = pcall(mark, unit, plate, id, points) end
        fields[#fields + 1] = "marked=" .. tostring(marked)
        fields[#fields + 1] = "xy=" .. center(plate)
    else
        -- Only associate a target with a plate when the comparison is public.
        local match = "none"
        for token in pairs(units) do
            local same = probe(UnitIsUnit, unit, token)
            if same == true then
                match = token
                break
            elseif same ~= false then
                match = tostring(same)
            end
        end
        fields[#fields + 1] = "plate=" .. match
    end
    return table.concat(fields, " ")
end

local function history()
    if not PersonalSettingDB.plateSamples then PersonalSettingDB.plateSamples = {} end
    return PersonalSettingDB.plateSamples
end

local function sample(reason)
    hideAll()
    local fighting = probe(UnitAffectingCombat, "player")
    local combat = reason == "PLAYER_REGEN_DISABLED" or InCombatLockdown()
        or (fighting ~= false and fighting ~= "nil")
    local zone, _, difficulty, _, _, _, _, instance = GetInstanceInfo()
    local map = probe(C_ChallengeMode.GetActiveChallengeMapID)
    local key = probe(C_ChallengeMode.IsChallengeModeActive)
    local rows = {}
    for unit in pairs(units) do
        local plate = C_NamePlate.GetNamePlateForUnit(unit)
        if plate then
            local ok, row = pcall(inspect, unit, plate, combat)
            if not ok then row = unit .. " inspect=error" end
            if row then rows[#rows + 1] = row end
        end
    end
    table.sort(rows)
    local count = #rows
    for _, unit in ipairs({"target", "mouseover"}) do
        local exists = probe(UnitExists, unit)
        if exists == true then
            local ok, row = pcall(inspect, unit, nil, combat)
            rows[#rows + 1] = ok and (row or unit .. " filtered") or unit .. " inspect=error"
        else
            rows[#rows + 1] = unit .. " exists=" .. tostring(exists)
        end
    end
    local stamp = ("%.3f"):format(GetTime())
    if reason == "PLAYER_REGEN_DISABLED" then beforeCombat = lastPeace end
    local header = ("%s %s %s instance=%s difficulty=%s key=%s map=%s combat=%s %s count=%d v=%s t=%s pre=%s"):format(
        date("%Y-%m-%d %H:%M:%S"), client, tostring(readable(zone)), tostring(readable(instance)),
        tostring(readable(difficulty)), tostring(key), tostring(map), tostring(combat), reason, count,
        addonVersion, stamp, beforeCombat or "-")
    if not combat then lastPeace = stamp end
    table.insert(rows, 1, header)
    local log = history()
    log[#log + 1] = table.concat(rows, "\n")
    if #log > 500 then table.remove(log, 1) end
    return count
end

-- Group plate bursts and let the UI finish laying out before reading centers.
local function schedule()
    if pending then return end
    pending = C_Timer.NewTimer(0.35, function()
        pending = nil
        if enabled then sample("plates") end
    end)
end

local function discover()
    wipe(units)
    for i = 1, 40 do
        local unit = "nameplate" .. i
        if C_NamePlate.GetNamePlateForUnit(unit) then units[unit] = true end
    end
end

local function cancelTimers()
    if pending then pending:Cancel() end
    if followup then followup:Cancel() end
    if focusTimer then focusTimer:Cancel() end
    pending, followup, focusTimer = nil, nil, nil
end

events:SetScript("OnEvent", function(_, event, unit)
    if event == "NAME_PLATE_UNIT_ADDED" or event == "NAME_PLATE_UNIT_REMOVED" then
        hide(unit)
        units[unit] = event == "NAME_PLATE_UNIT_ADDED" or nil
        if not InCombatLockdown() then schedule() end
    elseif event == "PLAYER_TARGET_CHANGED" or event == "UPDATE_MOUSEOVER_UNIT" then
        -- Coalesce rapid mouse movement. Both tokens are sampled together.
        if not focusTimer then
            focusTimer = C_Timer.NewTimer(0.25, function()
                focusTimer = nil
                if enabled then sample("target/mouseover") end
            end)
        end
    else
        cancelTimers()
        if event ~= "PLAYER_REGEN_DISABLED" and event ~= "PLAYER_REGEN_ENABLED" then
            lastPeace, beforeCombat = nil, nil
        end
        if event == "PLAYER_ENTERING_WORLD" then discover() end
        sample(event)
        followup = C_Timer.NewTimer(2, function()
            followup = nil
            if enabled then sample(event .. "+2s") end
            if event == "PLAYER_REGEN_ENABLED" then beforeCombat = nil end
        end)
    end
end)

local exportFrame
local function export(page)
    local log = history()
    local pages = math.ceil(#log / 5)
    if pages == 0 then return print("暂无姓名板记录。") end
    if page < 1 or page > pages then return print("可导出页数", pages) end
    if not exportFrame then
        local frame = CreateFrame("Frame", "PersonalSettingPlateExport", UIParent, "BasicFrameTemplateWithInset")
        frame:SetSize(720, 420)
        frame:SetPoint("CENTER")
        frame:SetFrameStrata("DIALOG")
        tinsert(UISpecialFrames, frame:GetName())
        frame.heading = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        frame.heading:SetPoint("TOP", 0, -6)
        local scroll = CreateFrame("ScrollFrame", nil, frame, "UIPanelScrollFrameTemplate")
        scroll:SetPoint("TOPLEFT", 14, -36)
        scroll:SetPoint("BOTTOMRIGHT", -34, 16)
        local box = CreateFrame("EditBox", nil, scroll)
        box:SetWidth(666)
        box:SetMultiLine(true)
        box:SetFontObject(ChatFontNormal)
        box:SetAutoFocus(false)
        box:SetScript("OnEscapePressed", function() frame:Hide() end)
        scroll:SetScrollChild(box)
        frame.box = box
        exportFrame = frame
    end
    local last = #log - (page - 1) * 5
    exportFrame.heading:SetText(("姓名板记录 %d/%d（第 1 页最新）  Ctrl+C 复制  /pset debug export 页码"):format(page, pages))
    exportFrame:Show()
    local box = exportFrame.box
    box:SetText(table.concat(log, "\n\n", math.max(1, last - 4), last))
    box:SetFocus()
    box:HighlightText()
end

function addon.NameplateDebug(args)
    if args == "export" or args:match("^export %d+$") then
        return export(tonumber(args:match("%d+$")) or 1)
    elseif args == "clear" then
        if exportFrame then exportFrame:Hide() end
        wipe(history())
        lastPeace, beforeCombat = nil, nil
        print("已清空姓名板记录。")
    elseif args == "snap" then
        if not enabled then return print("请先输入 /pset debug on") end
        print("已记录姓名板数量", sample("manual"))
    elseif args == "status" then
        print("姓名板诊断", enabled and "开启" or "关闭", "快照数", #history())
    elseif args == "on" or (args == "" and not enabled) then
        if enabled then return print("姓名板诊断已开启。") end
        enabled = true
        lastPeace, beforeCombat = nil, nil
        for _, event in ipairs({
            "NAME_PLATE_UNIT_ADDED", "NAME_PLATE_UNIT_REMOVED", "PLAYER_ENTERING_WORLD",
            "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "CHALLENGE_MODE_START",
            "CHALLENGE_MODE_RESET", "CHALLENGE_MODE_COMPLETED",
            "PLAYER_TARGET_CHANGED", "UPDATE_MOUSEOVER_UNIT",
        }) do events:RegisterEvent(event) end
        discover()
        print("姓名板诊断已开启，当前记录数量", sample("start"), "手动采样 /pset debug snap")
    elseif args == "off" or args == "" then
        enabled = false
        events:UnregisterAllEvents()
        cancelTimers()
        hideAll()
        wipe(units)
        print("姓名板诊断已关闭，保留快照", #history(), "导出 /pset debug export")
    else
        print("/pset debug on | off | snap | status | export [页码] | clear")
    end
end

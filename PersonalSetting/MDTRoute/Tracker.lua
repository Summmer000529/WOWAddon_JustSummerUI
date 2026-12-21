local _, addon = ...
local Tracker = {}
addon.PullTracker = Tracker

function Tracker.Load(run)
    local route, err = addon.ReadRoute()
    if route and not run.normal and route.mapID ~= run.mapID then
        route, err = nil, "MDT 路线与当前钥匙不匹配。"
    end
    if route and C_AddOns.GetAddOnMetadata("MythicDungeonTools", "Version") ~= addon.RouteCatalogVersion then
        route, err = nil, "MDT 版本与刷新点索引不符，已暂停波次推算。"
    end
    local old = run.route
    if not route or not old or old.signature ~= route.signature or old.uid ~= route.uid or old.presetID ~= route.presetID
        or (run.manualPull and not route.pulls[run.manualPull]) then
        run.manualPull, run.anchor, run.lastPercent = nil, nil, nil
    end
    run.route, run.routeError = route, err
end

function Tracker.Next(route, number, step)
    for i = number + step, step > 0 and #route.pulls or 1, step do
        if route.pulls[i] and #route.pulls[i].entries > 0 then return i end
    end
end

local function selected(route)
    local pull = route.pulls[route.selected]
    if pull and #pull.entries > 0 then return route.selected end
    return Tracker.Next(route, 0, 1)
end

-- Boss progress is counted by encounter, not by individual NPCs in a pull.
-- The route is assumed to follow kill order. Only infer past boss pulls
-- when the number of boss pulls agrees with the scenario objectives.
local function estimate(run)
    local route = run.route
    if run.percent == nil then return end
    local progress = run.percent
    if run.anchor then
        local a = run.anchor
        if run.lastPercent then a.gained = a.gained + math.max(0, progress - run.lastPercent) end
        run.lastPercent = math.max(run.lastPercent or 0, progress)
        progress = a.base + a.gained
    end
    local killed, bossPulls = 0, 0
    for _, boss in ipairs(run.visibleBosses or {}) do
        if boss.defeated then killed = killed + 1 end
    end
    for _, pull in ipairs(route.pulls) do
        if pull.boss then bossPulls = bossPulls + 1 end
    end
    local known = run.visibleBosses and #run.visibleBosses == bossPulls
    local ordinal = 0
    for number, pull in ipairs(route.pulls) do
        if pull.boss then ordinal = ordinal + 1 end
        if #pull.entries > 0 and (not run.anchor or number >= run.anchor.wave) then
            local threshold = 100 * pull.cumulative / route.total
            if not run.anchor then threshold = math.min(100, threshold) end
            -- Compare at the same precision as the scenario fallback.
            if run.integerOnly then threshold = math.ceil(threshold) end
            if pull.points > 0 and progress + 0.000001 < threshold then return number end
            if pull.boss then
                if not known then return number, "首领待确认" end
                if killed < ordinal then return number end
            elseif pull.points == 0 then
                return number, "需手动确认"
            end
        end
    end
    return #route.pulls + 1
end

function Tracker.Current(run)
    if run.finished or not run.route then return end
    if run.manualPull then return run.manualPull end
    if run.normal or not PersonalSettingDB.waves.auto then return selected(run.route) end
    return estimate(run)
end

function Tracker.Label(run)
    if run.finished or not run.route then return end
    local number, note = Tracker.Current(run)
    if not number then return "MDT · 等待敌方部队进度" end
    local pull = run.route.pulls[number]
    if not pull then return "MDT · 已达路线末尾" end
    local detail = note or (pull.boss and "首领" or ("目标 %.2f%%"):format(
        math.min(100, pull.cumulative * 100 / run.route.total)))
    return ("%s %d/%d 波 · %s"):format((run.normal or run.manualPull or not PersonalSettingDB.waves.auto) and "手动" or "预计", number, #run.route.pulls, detail)
end

function Tracker.Command(run, command, args)
    if not run.route then return run.routeError end
    if command == "pull" and args == "" then
        local label = Tracker.Label(run)
        if label and run.manualPull and not run.normal then
            return label .. " · /jsui resume 从本波继续"
        end
        return label
    end
    if command == "resetpull" or (command == "pull" and args == "auto") then
        run.manualPull, run.anchor, run.lastPercent = nil, nil, nil
        if not run.normal then PersonalSettingDB.waves.auto = true end
    else
        local number
        if command == "next" or command == "prev" then
            local current = Tracker.Current(run) or selected(run.route)
            if not current then return "进度暂不可用，请用 /jsui pull 波次 手动指定。" end
            number = Tracker.Next(run.route, current, command == "next" and 1 or -1) or current
        elseif args:match("^%d+$") then
            number = tonumber(args)
        end
        if not number or not run.route.pulls[number] or #run.route.pulls[number].entries == 0 then
            return ("使用 /jsui pull 1 至 %d，或 /jsui resetpull 恢复自动推算。"):format(#run.route.pulls)
        end
        run.manualPull, run.anchor = number, nil
    end
end

-- Resume from the chosen wave. Carry excess forces into following waves.
function Tracker.Resume(run)
    if run.normal or not run.route then return end
    local wave = run.manualPull or Tracker.Current(run)
    PersonalSettingDB.waves.auto = true
    if not wave or not run.route.pulls[wave] then return end
    local previous = run.route.pulls[wave - 1]
    run.anchor = {wave = wave, base = previous and 100 * previous.cumulative / run.route.total or 0, gained = 0}
    run.lastPercent, run.manualPull = run.percent, nil
end

local api = MythicDungeonToolsAPI
if api and api.RegisterRouteChangedCallback then
    api:RegisterRouteChangedCallback(function()
        C_Timer.After(0, addon.MythicPlus.RefreshRoute)
    end)
end

local _, addon = ...
local Tracker = {}
addon.PullTracker = Tracker

function Tracker.Load(run)
    local route, err = addon.ReadRoute()
    if route and route.mapID ~= run.mapID then
        route, err = nil, "MDT 路线与当前钥匙不匹配。"
    end
    if route and C_AddOns.GetAddOnMetadata("MythicDungeonTools", "Version") ~= addon.RouteCatalogVersion then
        route, err = nil, "MDT 版本与刷新点索引不符，已暂停波次推算。"
    end
    local old = run.route
    if not route or not old or old.uid ~= route.uid or old.presetID ~= route.presetID
        or (run.manualPull and not route.pulls[run.manualPull]) then
        run.manualPull = nil
    end
    run.route, run.routeError = route, err
end

-- Boss progress is counted by encounter, not by individual NPCs in a pull.
-- The route is assumed to follow kill order. Only infer past boss pulls
-- when the number of boss pulls agrees with the scenario objectives.
local function estimate(run)
    local route = run.route
    if run.percent == nil then return end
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
        if #pull.entries > 0 then
            local threshold = math.min(100, 100 * pull.cumulative / route.total)
            -- Compare at the same precision as the scenario fallback.
            if run.integerOnly then threshold = math.ceil(threshold) end
            if pull.points > 0 and run.percent + 0.000001 < threshold then return number end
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
    return ("%s %d/%d 波 · %s"):format(run.manualPull and "手动" or "预计", number, #run.route.pulls, detail)
end

function Tracker.Command(run, command, args)
    if not run.route then return run.routeError end
    if command == "resetpull" or (command == "pull" and args == "auto") then
        run.manualPull = nil
    elseif command ~= "pull" or args ~= "" then
        local number
        if command == "next" or command == "prev" then
            local current = run.manualPull or estimate(run)
            if not current then return "进度暂不可用，请用 /pset pull 波次 手动指定。" end
            number = current + (command == "next" and 1 or -1)
        elseif args:match("^%d+$") then
            number = tonumber(args)
        end
        if not number or not run.route.pulls[number] then
            return ("使用 /pset pull 1 至 %d，或 /pset resetpull 恢复自动推算。"):format(#run.route.pulls)
        end
        run.manualPull = number
    end
    local hint = run.manualPull and " · /pset resetpull 恢复自动" or ""
    return Tracker.Label(run) .. hint
end

local api = MythicDungeonToolsAPI
if api and api.RegisterRouteChangedCallback then
    api:RegisterRouteChangedCallback(function()
        C_Timer.After(0, addon.MythicPlus.RefreshRoute)
    end)
end

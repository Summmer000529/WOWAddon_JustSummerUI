local _, addon = ...
local Capture = {}
addon.RouteCapture = Capture

local before, active, pending, latest
local function history()
    PersonalSettingDB.templeFights = PersonalSettingDB.templeFights or {}
    return PersonalSettingDB.templeFights
end

local function settle()
    if pending then
        pending:Cancel()
        pending = nil
    end
    latest = nil
end

function Capture.Stop()
    settle()
    if active then active.status = "interrupted" end
    active, before = nil, nil
end

-- Keep only the two pulls needed for replay, independent of subsequent MDT edits.
local function snapshot(pull)
    if not pull then return end
    local copy = {entries = {}, points = pull.points}
    for i, e in ipairs(pull.entries) do
        copy.entries[i] = {id = e.id, group = e.group, boss = e.boss}
    end
    return copy
end

function Capture.Start(run)
    if PersonalSettingDB.templeCapture == false or active then return end
    settle()
    local number, note = addon.PullTracker.Current(run)
    local route = run.route
    local pulls = route and route.pulls
    active = {
        time = date("%Y-%m-%d %H:%M:%S"), status = "open", before = before,
        during = {}, startPercent = run.percent, number = number, note = note,
        route = route and route.name, uid = route and route.uid, manual = run.manualPull ~= nil,
        current = number and snapshot(pulls[number]), following = number and snapshot(pulls[number + 1]),
    }
    before = nil
    local log = history()
    log[#log + 1] = active
    if #log > 100 then table.remove(log, 1) end
end

function Capture.Observe(run, visible, combat)
    if PersonalSettingDB.templeCapture == false then return end
    if combat and not active then Capture.Start(run) end
    if active and combat then
        -- A peak per signature avoids counting a reused unit token as a new kill.
        for key, n in pairs(visible) do
            active.during[key] = math.max(active.during[key] or 0, n)
        end
    elseif not active then
        before = visible
        if latest then
            latest.after = visible
            if run.percent then latest.endPercent = run.percent end
        end
    end
end

function Capture.Finish(run, status)
    if not active then return end
    latest, active = active, nil
    latest.status = status
    latest.endPercent = run.finished and 100 or run.percent
    pending = C_Timer.NewTimer(2, function()
        if run.percent and not run.finished then latest.endPercent = run.percent end
        latest, pending = nil, nil
    end)
end

function Capture.Command(command, args)
    local log = history()
    if command == "capture" then
        if args == "off" then Capture.Stop() end
        if args == "on" or args == "off" then PersonalSettingDB.templeCapture = args == "on" end
        print("神庙采集", PersonalSettingDB.templeCapture == false and "关闭" or "开启",
            "战斗记录", #log, "/100 · /pset replay 查看最近一场")
        return
    end
    local index = args == "" and #log or tonumber(args)
    local fight = log[index]
    if not fight then return print("找不到记录，当前战斗记录数", #log) end
    local delta = fight.startPercent and fight.endPercent
        and ("进度变化 %+.2f%%"):format(fight.endPercent - fight.startPercent) or "进度待定"
    local status = {done = "已脱战", completed = "已通关", interrupted = "采集中断", open = "未结束"}
    print(index, fight.time, (fight.route or "无路线"):gsub("|", "||"), fight.manual and "手动" or "预计",
        fight.number or "?", delta, status[fight.status] or "")
    for _, stage in ipairs({"before", "during", "after"}) do
        local visible = fight[stage]
        if visible then
            local hits, overlap, total = addon.ComparePulls(fight.current, fight.following, visible,
                PersonalSettingDB.templeTraits or {})
            local title = stage == "before" and "进战前" or stage == "during" and "战中特征峰值" or "脱战后"
            print(title, "候选", hits .. "/" .. total, "同时符合下一波", overlap)
        end
    end
end

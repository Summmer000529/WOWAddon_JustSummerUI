local _, addon = ...
local MythicPlus = addon.MythicPlus
local challenge = C_ChallengeMode
local events = CreateFrame("Frame")
local panel, run

local function readable(value)
    if issecretvalue and issecretvalue(value) then return nil end
    return value
end

function MythicPlus.GetAffix(id, fallback)
    local name, description, file
    if challenge and challenge.GetAffixInfo then
        name, description, file = challenge.GetAffixInfo(id)
    end
    return {
        name = name, description = description,
        icon = file or ("Interface\\Icons\\" .. (fallback or "INV_Misc_QuestionMark")),
    }
end

local function readForces()
    local step = C_ScenarioInfo.GetScenarioStepInfo()
    local count = step and readable(step.numCriteria)
    for i = 1, count or 0 do
        local info = C_ScenarioInfo.GetCriteriaInfo(i)
        if info and readable(info.isWeightedProgress) then
            if readable(info.completed) then return 100 end
            -- Weighted objectives can put raw points (e.g. "187%") in quantityString.
            local total = readable(info.totalQuantity)
            local formatted = readable(info.quantityString)
            local points = formatted and tonumber((formatted:gsub("%%", ""):gsub(",", ".")))
            if points and total and total > 0 then
                return math.min(100, math.max(0, points / total * 100))
            end
            -- The native weighted progress bar uses quantity as a percentage.
            local percent = readable(info.quantity)
            if percent and percent >= 0 and percent <= 100 then
                return percent, percent == math.floor(percent)
            end
        end
    end
end

local function displayProgress()
    local label = addon.PullTracker.Label(run)
    addon.RoutePlates.Update(run)
    MythicPlus.SetKeyBosses(panel, run.visibleBosses, label)
    MythicPlus.DisplayPanel(panel, true, run.visibleBosses ~= nil and not run.needForces)
end

local function updateForces()
    local percent, integerOnly = readForces()
    run.needForces = not percent
    run.percent, run.integerOnly = percent, integerOnly
    if percent then
        MythicPlus.SetForces(panel, percent, integerOnly)
    end
    if #run.bosses == 0 then
        local _, _, _, _, _, _, _, mapID = GetInstanceInfo()
        MythicPlus.ReadBosses(run.bosses, mapID)
    end
    run.visibleBosses = MythicPlus.MatchObjectives(run.bosses, true)
    displayProgress()
end

function MythicPlus.RefreshRoute()
    if not run or not run.limit or run.finished then return end
    addon.PullTracker.Load(run)
    updateForces()
end

function MythicPlus.PullCommand(command, args)
    if not run or not run.limit or run.finished then
        return print("请启用大秘境面板并开钥。副本外可用 /pset route 查看路线。")
    end
    addon.PullTracker.Load(run)
    local message = addon.PullTracker.Command(run, command, args)
    displayProgress()
    print(message)
end

local function updateDeaths()
    local count, lost = challenge.GetDeathCount()
    run.needDeaths = not readable(count)
    if not run.needDeaths then MythicPlus.SetDeaths(panel, count, readable(lost)) end
end

local function elapsedTime(id)
    local _, elapsed, kind = GetWorldElapsedTime(id)
    if readable(kind) == Enum.WorldElapsedTimerTypes.ChallengeMode then
        return readable(elapsed)
    end
end

local function updateTime()
    -- World elapsed time already includes deaths. Do not add timeLost a second time.
    local elapsed = run.timerID and elapsedTime(run.timerID)
    if not elapsed then
        for _, id in ipairs({ GetWorldElapsedTimers() }) do
            elapsed = elapsedTime(id)
            if elapsed then
                run.timerID = id
                break
            end
        end
    end
    if not elapsed then return end
    local remaining = run.limit - math.floor(elapsed)
    if remaining ~= run.remaining then
        run.remaining = remaining
        MythicPlus.SetTime(panel, remaining, run.limit)
    end
end

local function updateHeader()
    local level, ids = challenge.GetActiveKeystoneInfo()
    if not level or level <= 0 then return end
    local affixes = {}
    run.needAffixes = not ids or #ids == 0
    for _, affixID in ipairs(ids or {}) do
        local affix = MythicPlus.GetAffix(affixID)
        if not affix.name then run.needAffixes = true end
        affixes[#affixes + 1] = affix
    end
    MythicPlus.SetDungeon(panel, run.name, level, affixes)
end

local function loadDungeon()
    local id = challenge.GetActiveChallengeMapID()
    if not id or id == 0 then return end
    local name, _, limit = challenge.GetMapUIInfo(id)
    if not name or not limit or limit <= 0 then return end
    run.mapID, run.limit, run.name = id, limit, name
    if not panel then
        panel = MythicPlus.CreatePanel(UIParent)
    end
    MythicPlus.SetDungeon(panel, name, "--", {})
    run.needAffixes = true
    updateHeader()
    MythicPlus.SetTime(panel, nil)
    MythicPlus.SetForces(panel, nil)
    MythicPlus.SetDeaths(panel, nil)
    updateDeaths()
    addon.PullTracker.Load(run)
    updateForces()
    updateTime()
end

local function stop()
    addon.RoutePlates.Update(nil)
    events:SetScript("OnUpdate", nil)
    if panel then MythicPlus.ReleasePanel(panel) end
    run = nil
end

local function tick(_, delta)
    run.delay = run.delay + delta
    if run.delay < 0.2 then return end
    run.delay = 0
    if not run.limit then
        -- The start event may arrive before the map or keystone is available.
        run.attempts = run.attempts + 1
        if challenge.IsChallengeModeActive() then loadDungeon() end
        if not run.limit and run.attempts >= 75 then stop() end
        return
    end
    updateTime()
    run.ticks = run.ticks + 1
    if run.ticks % 5 == 0 then
        if run.needForces then updateForces() end
        if run.needDeaths then updateDeaths() end
        if run.needAffixes and run.ticks <= 75 then updateHeader() end
    end
end

local function start()
    stop()
    if not PersonalSettingDB.mythicPlus.enabled then return end
    run = { delay = 0, attempts = 0, ticks = 0, bosses = {} }
    events:SetScript("OnUpdate", tick)
    if challenge.IsChallengeModeActive() then loadDungeon() end
end

local function complete()
    if not run or not run.limit then return stop() end
    events:SetScript("OnUpdate", nil)
    run.finished = true
    local result = challenge.GetChallengeCompletionInfo()
    if result and result.mapChallengeModeID == run.mapID and result.time > 0 then
        MythicPlus.SetTime(panel, run.limit - math.floor(result.time / 1000), run.limit)
    else
        updateTime()
    end
    MythicPlus.SetForces(panel, 100)
    for _, boss in ipairs(run.visibleBosses or {}) do boss.defeated = true end
    run.needForces = false
    displayProgress()
end

function MythicPlus.ApplySettings()
    local settings = PersonalSettingDB.mythicPlus
    MythicPlus.UpdateDungeon()
    if not settings.enabled then
        stop()
    elseif run then
        MythicPlus.RefreshTracker()
    elseif challenge and challenge.IsChallengeModeActive() then
        start()
    end
end

for _, event in ipairs({
    "PLAYER_ENTERING_WORLD", "PLAYER_LEAVING_WORLD", "WORLD_STATE_TIMER_START",
    "CHALLENGE_MODE_START", "CHALLENGE_MODE_RESET", "CHALLENGE_MODE_COMPLETED",
    "CHALLENGE_MODE_DEATH_COUNT_UPDATED", "SCENARIO_UPDATE", "SCENARIO_CRITERIA_UPDATE",
    "PLAYER_REGEN_ENABLED",
}) do
    events:RegisterEvent(event)
end

events:SetScript("OnEvent", function(_, event)
    if not PersonalSettingDB or not PersonalSettingDB.mythicPlus or not PersonalSettingDB.mythicPlus.enabled then return end
    if event == "PLAYER_LEAVING_WORLD" or event == "CHALLENGE_MODE_RESET" then
        stop()
    elseif event == "PLAYER_ENTERING_WORLD" then
        stop()
        local _, _, difficulty = GetInstanceInfo()
        if difficulty == 8 or challenge.IsChallengeModeActive() then start() end
    elseif event == "CHALLENGE_MODE_START" then
        start()
    elseif event == "CHALLENGE_MODE_COMPLETED" then
        complete()
    elseif event == "PLAYER_REGEN_ENABLED" then
        MythicPlus.RefreshRoute()
    elseif event == "WORLD_STATE_TIMER_START" then
        if not run then MythicPlus.ApplySettings() end
        if run and run.limit and not run.finished then updateTime() end
    elseif run and run.limit and not run.finished then
        if event == "CHALLENGE_MODE_DEATH_COUNT_UPDATED" then
            updateDeaths()
            updateTime()
        else
            updateForces()
        end
    end
end)

local _, addon = ...
local MythicPlus = addon.MythicPlus
local journal = C_EncounterJournal
local events = CreateFrame("Frame")
local panel, instance
local keystoneStarted = false

local function readable(value)
    if issecretvalue and issecretvalue(value) then return nil end
    return value
end

local function stop()
    instance = nil
    if panel then MythicPlus.ReleasePanel(panel) end
end

-- Keep journal IDs (portraits and map completion) separate from combat encounter IDs.
local function addBoss(list, id, name, encounterID)
    if not id or not name then return end
    for _, boss in ipairs(list) do
        if boss.id == id then return end
    end
    local _, _, _, display, icon = EJ_GetCreatureInfo(1, id)
    table.insert(list, {
        id = id, name = name, encounterID = encounterID,
        display = display, icon = icon, defeated = false,
    })
end

function MythicPlus.ReadBosses(list, mapID)
    if not mapID or mapID == 0 then return end
    local journalID = journal.GetInstanceForGameMap(mapID)
    if journalID and journalID > 0 then
        for i = 1, 40 do
            local name, _, id, _, _, _, encounterID = EJ_GetEncounterInfoByIndex(i, journalID)
            if not name then break end
            addBoss(list, id, name, encounterID)
        end
    end
    if #list > 0 then return end

    -- The journal index can be empty before the player first opens the journal.
    -- Read map pins across floors without changing the player's journal selection.
    local map = C_Map.GetBestMapForUnit("player")
    if not map then return end
    local group = C_Map.GetMapGroupID(map)
    local floors = group and C_Map.GetMapGroupMembersInfo(group)
    local function readMap(uiMapID)
        for _, pin in ipairs(journal.GetEncountersOnMap(uiMapID) or {}) do
            local name, _, id, _, _, owner, encounterID = EJ_GetEncounterInfo(pin.encounterID)
            if not journalID or journalID == 0 or owner == journalID then
                addBoss(list, id, name, encounterID)
            end
        end
    end
    for _, floor in ipairs(floors or {}) do readMap(floor.mapID) end
    readMap(map)
end

-- Match by encounter identity or localized name, never by the order of the map pins.
-- An extra objective, spell or timer must remain visible in the native list.
function MythicPlus.MatchObjectives(bosses, key)
    if #bosses == 0 then return end
    local step = C_ScenarioInfo.GetScenarioStepInfo()
    local count = step and readable(step.numCriteria)
    if not count or count == 0 or (step.spells and #step.spells > 0) then return end
    local matches, used, forces = {}, {}, false
    for i = 1, count do
        local info = C_ScenarioInfo.GetCriteriaInfo(i)
        if not info or (readable(info.duration) or 0) > 0 then return end
        if readable(info.isWeightedProgress) then
            if not key or forces then return end
            forces = true
        else
            local description = readable(info.description)
            local asset = readable(info.assetID)
            local match
            for _, boss in ipairs(bosses) do
                if (asset and asset > 0 and asset == boss.encounterID)
                    or (description and description:find(boss.name, 1, true)) then
                    if match or used[boss] then return end
                    match = boss
                end
            end
            local completed = readable(info.completed)
            if not match or completed == nil then return end
            used[match] = true
            matches[#matches + 1] = match
            if completed then match.defeated = true end
        end
    end
    if #matches > 0 and (key or #matches == #bosses) then return matches end
end

local function stepProgress()
    local step = C_ScenarioInfo.GetScenarioStepInfo()
    local total = step and readable(step.numCriteria) or 0
    local done, nextGoal = 0, nil
    for i = 1, total do
        local info = C_ScenarioInfo.GetCriteriaInfo(i)
        if info and readable(info.completed) then
            done = done + 1
        elseif info and not nextGoal then
            nextGoal = readable(info.description)
        end
    end
    return done, total, nextGoal or (step and readable(step.title)) or "暂无可用的首领信息"
end

local function refresh()
    local bosses = instance.bosses
    if #bosses == 0 then MythicPlus.ReadBosses(bosses, instance.mapID) end
    local covered = MythicPlus.MatchObjectives(bosses, false)
    local done, total, objective = 0, #bosses, nil
    if total == 0 then
        done, total, objective = stepProgress()
    else
        for _, boss in ipairs(bosses) do
            if instance.kills[boss.encounterID] or readable(journal.IsEncounterComplete(boss.id)) then
                boss.defeated = true
            end
            if boss.defeated then done = done + 1 end
        end
    end
    MythicPlus.ShowDungeon(panel, instance.name, instance.difficulty, bosses, done, total, objective)
    if not instance.route then addon.PullTracker.Load(instance) end
    addon.Waves.Show(panel, instance)
    MythicPlus.DisplayPanel(panel, false, covered ~= nil)
end

function MythicPlus.RefreshDungeonRoute()
    if instance then
        addon.PullTracker.Load(instance)
        refresh()
    end
end

function MythicPlus.UpdateDungeon()
    local settings = PersonalSettingDB.mythicPlus
    if not settings.dungeons or keystoneStarted then return stop() end
    local name, kind, difficultyID, difficulty, _, _, _, mapID = GetInstanceInfo()
    if kind ~= "party" or difficultyID == 8 or not mapID or mapID == 0
        or C_ChallengeMode.IsChallengeModeActive() then
        return stop()
    end
    if not panel then panel = MythicPlus.CreateDungeonPanel(UIParent) end
    if instance and instance.mapID == mapID and instance.difficultyID == difficultyID then
        MythicPlus.RefreshTracker()
        return
    end
    instance = {
        normal = true, mapID = mapID, name = name, difficultyID = difficultyID, difficulty = difficulty or "地下城",
        bosses = {}, kills = {},
    }
    refresh()
    local current = instance
    C_Timer.After(1, function()
        if instance == current then refresh() end
    end)
end

for _, event in ipairs({
    "PLAYER_ENTERING_WORLD", "PLAYER_LEAVING_WORLD", "ZONE_CHANGED_NEW_AREA",
    "CHALLENGE_MODE_START", "CHALLENGE_MODE_RESET", "ENCOUNTER_END", "BOSS_KILL",
    "UPDATE_INSTANCE_INFO", "SCENARIO_UPDATE", "SCENARIO_CRITERIA_UPDATE",
}) do
    events:RegisterEvent(event)
end

events:SetScript("OnEvent", function(_, event, encounterID, _, _, _, success)
    if not PersonalSettingDB or not PersonalSettingDB.mythicPlus then return end
    if event == "PLAYER_LEAVING_WORLD" or event == "CHALLENGE_MODE_START" then
        keystoneStarted = event == "CHALLENGE_MODE_START"
        stop()
    elseif event == "PLAYER_ENTERING_WORLD" or event == "CHALLENGE_MODE_RESET" then
        keystoneStarted = false
        stop()
        MythicPlus.UpdateDungeon()
    elseif event == "ZONE_CHANGED_NEW_AREA" then
        MythicPlus.UpdateDungeon()
    elseif instance then
        if event == "BOSS_KILL" or (event == "ENCOUNTER_END" and readable(success) == 1) then
            local id = readable(encounterID)
            if id and id > 0 then instance.kills[id] = true end
        end
        refresh()
    end
end)

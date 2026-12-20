-- Run with Lua 5.1 from PersonalSetting/: lua ../tools/replay.lua <PersonalSetting.lua> [MythicDungeonTools.lua]
local function saved(path, name)
    local env = {}
    local chunk = assert(loadfile(path))
    setfenv(chunk, env)()
    return assert(env[name], "Missing " .. name)
end

local addon = {}
local function loadModule(name)
    assert(loadfile("MDTRoute/" .. name .. ".lua"))("PersonalSetting", addon)
end
loadModule("Matcher")
local db = saved(assert(arg[1], "SavedVariables path required"), "PersonalSettingDB")
local traits = db.templeTraits or {}
for i, fight in ipairs(db.templeFights or {}) do
    local delta = fight.endPercent and fight.startPercent and fight.endPercent - fight.startPercent
    print(i, fight.time, fight.route or "-", fight.number or "-", fight.status,
        delta and ("delta=%+.2f%%"):format(delta) or "delta=?")
    for _, stage in ipairs({"before", "during", "after"}) do
        if fight[stage] then
            local hits, overlap, total = addon.ComparePulls(fight.current, fight.following, fight[stage], traits)
            print(stage, "matched=" .. hits .. "/" .. total, "overlap=" .. overlap)
        end
    end
end

-- Legacy diagnostic rows lack route identity. Simulate them against the selected
-- temple preset as counterfactuals, without assigning a true pull to any sample.
if not arg[2] then return end
local mdt = saved(arg[2], "MythicDungeonToolsDB").global
MythicDungeonToolsAPI = {
    GetDB = function() return mdt end,
    GetDungeonName = function() return "Temple" end,
}
C_ChallengeMode = {GetActiveChallengeMapID = function() return 250 end}
function issecretvalue() return false end
function GetInstanceInfo() return "Temple", "party" end
loadModule("Catalog")
loadModule("Route")
local route = assert(addon.ReadRoute())
local samples = {}
for _, sample in ipairs(db.plateSamples or {}) do
    if sample:find("instance=1877 .*key=true .*combat=false") then
        local visible = {}
        for line in sample:gmatch("[^\n]+") do
            if line:match("^nameplate%d+ ") then
                local level, class, power = line:match("level=(%d+) class=(%a+) power=(%d+)/")
                local reaction = line:match("reaction=(%d+)")
                if level and reaction then
                    local key = table.concat({level, class, power, reaction}, "/")
                    visible[key] = (visible[key] or 0) + 1
                end
            end
        end
        if next(visible) then samples[#samples + 1] = visible end
    end
end
print("Legacy simulation", route.name, #samples, "snapshots")
for i, pull in ipairs(route.pulls) do
    local matches, ambiguous, identical = 0, 0, 0
    for _, sample in ipairs(samples) do
        local hits, overlap = addon.ComparePulls(pull, route.pulls[i+1], sample, traits)
        if hits > 0 then
            matches = matches + 1
            if overlap > 0 then ambiguous = ambiguous + 1 end
            if overlap == hits then identical = identical + 1 end
        end
    end
    if matches > 0 then
        print(i, "matched=" .. matches, "overlapNext=" .. ambiguous, "allAlsoNext=" .. identical)
    end
end

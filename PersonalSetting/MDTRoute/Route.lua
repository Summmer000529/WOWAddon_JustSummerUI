local _, addon = ...

-- Instance IDs work before inserting a key. Only send season two to the overlay.
local instances = {
    [1762]=17, [1877]=20, [2521]=42, [2813]=160,
    [2825]=161, [2859]=162, [2923]=163, [2993]=164,
}
addon.OverlayDungeons = {}
for _, index in pairs(instances) do addon.OverlayDungeons[index] = true end

local function hasSpawns(preset)
    local value = type(preset) == "table" and preset.value
    local pulls = type(value) == "table" and value.pulls
    if type(pulls) ~= "table" then return false end
    for _, pull in ipairs(pulls) do
        if type(pull) == "table" then
            for enemy, clones in pairs(pull) do
                if tonumber(enemy) and type(clones) == "table" and next(clones) then return true end
            end
        end
    end
    return false
end

function addon.RoutePreset(db, index, exact)
    local presets = db.presets[index] or {}
    local id = db.currentPreset[index] or 1
    local preset = presets[id]
    if exact or hasSpawns(preset) then return preset, id end
    -- MDT can materialize a default route containing one empty pull on zone-in.
    local only
    for key, item in pairs(presets) do
        if type(key) == "number" and hasSpawns(item) then
            if only then return end
            only = key
        end
    end
    if only then return presets[only], only end
end

local function dungeonIndex(api, db)
    local map = C_ChallengeMode.GetActiveChallengeMapID()
    local zone, kind, _, _, _, _, _, instanceID = GetInstanceInfo()
    if issecretvalue(map) or issecretvalue(zone) or issecretvalue(kind) then return end
    if map == 0 then map = nil end
    if not map and kind == "party" and not issecretvalue(instanceID) and instances[instanceID] then
        return instances[instanceID]
    end
    if not map and kind ~= "party" then return db.currentDungeonIdx end
    for index, data in pairs(addon.RouteCatalog) do
        if map == data.mapID then return index end
        if not map and (zone == api:GetDungeonName(index)
            or zone == C_ChallengeMode.GetMapUIInfo(data.mapID)) then
            return index
        end
    end
end

local function byIndex(a, b)
    if a.enemyIndex == b.enemyIndex then return a.clone < b.clone end
    return a.enemyIndex < b.enemyIndex
end

local function parsePull(data, source, number)
    local pull = {entries = {}, monsters = {}, points = 0, boss = false, skipped = 0}
    for key, clones in pairs(source) do
        local index = tonumber(key)
        if index then
            local enemy = data.enemies[index]
            if type(clones) ~= "table" then return nil, "波次数据格式异常。" end
            for _, clone in pairs(clones) do
                local group = enemy and enemy.groups[clone]
                if not enemy or type(clone) ~= "number" then
                    return nil, ("第 %d 波找不到怪物 %d 的刷新点 %s，请核对 MDT 版本和路线。"):format(
                        number, index, tostring(clone))
                end
                if group == nil then
                    pull.skipped = pull.skipped + 1
                else
                    local points = enemy.overrides and enemy.overrides[clone] or enemy.count
                    pull.entries[#pull.entries + 1] = {
                        enemyIndex = index, clone = clone, group = group, points = points,
                        id = enemy.id, name = enemy.name, level = enemy.level, boss = enemy.boss,
                    }
                    pull.points = pull.points + points
                    if enemy.boss then pull.boss = true end
                end
            end
        end
    end
    table.sort(pull.entries, byIndex)
    -- Preserve MDT enemy order and sum per-clone overrides before drawing the row.
    local monster
    for _, entry in ipairs(pull.entries) do
        if not monster or monster.index ~= entry.enemyIndex then
            monster = {
                index = entry.enemyIndex, name = entry.name, boss = entry.boss,
                id = entry.id, clone = entry.clone,
                displayId = data.enemies[entry.enemyIndex].displayId, count = 0, points = 0,
            }
            pull.monsters[#pull.monsters + 1] = monster
        end
        if monster.count == 0 then
            monster.unitPoints = entry.points
        elseif monster.unitPoints ~= entry.points then
            monster.unitPoints = nil
        end
        monster.count = monster.count + 1
        monster.points = monster.points + entry.points
    end
    return pull
end

-- Read on demand: MDT can edit the selected preset in place without switching routes.
function addon.ReadRoute()
    local api = MythicDungeonToolsAPI
    if not api or not api.GetDB then return nil, "请先启用 Mythic Dungeon Tools。" end
    local db = api:GetDB()
    if not db or not db.presets or not db.currentPreset then return nil, "MDT 尚未就绪。" end
    local index = dungeonIndex(api, db)
    local data = addon.RouteCatalog[index]
    if not data then return nil, "当前副本没有可用的 MDT 刷新点索引。" end
    local preset, presetID = addon.RoutePreset(db, index)
    local value = preset and preset.value
    if not value or type(value.pulls) ~= "table" then return nil, "请先在 MDT 中选择路线。" end
    if value.currentDungeonIdx and value.currentDungeonIdx ~= index then
        return nil, "MDT 路线与所在副本不一致。"
    end
    local route = {
        dungeon = api:GetDungeonName(index), mapID = data.mapID, presetID = presetID, uid = preset.uid,
        preset = preset, dungeonIndex = index,
        name = preset.text or "未命名路线", total = data.total, pulls = {}, points = 0, count = 0, skipped = 0,
    }
    for number, source in ipairs(value.pulls) do
        if type(source) ~= "table" then return nil, "MDT 波次格式异常。" end
        local pull, err = parsePull(data, source, number)
        if not pull then return nil, err end
        route.points = route.points + pull.points
        route.count = route.count + #pull.entries
        route.skipped = route.skipped + pull.skipped
        pull.dungeonIndex = index
        pull.source = source
        pull.cumulative = route.points
        route.pulls[number] = pull
    end
    if route.count == 0 then return nil, "这条 MDT 路线还没有添加怪物。" end
    route.selected = tonumber(value.currentPull) or 1
    -- Same ordered (wave, enemy, clone) checksum as the renderer.
    local signature = presetID
    for wave, pull in ipairs(route.pulls) do
        for _, entry in ipairs(pull.entries) do
            for _, v in ipairs({wave, entry.enemyIndex, entry.clone}) do
                signature = (signature * 257 + v) % 16777213
            end
        end
    end
    route.signature = signature
    return route
end

local function summary(route, number)
    local pull = route.pulls[number]
    return ("%02d%s  %d 项  +%d (%.2f%%)  累计 %.2f%%"):format(
        number, pull.boss and " 首领" or "", #pull.entries, pull.points,
        pull.points * 100 / route.total, pull.cumulative * 100 / route.total)
end

function addon.RouteCommand(args)
    if args ~= "" and not args:match("^%d+$") then
        return print("用 /jsui route 查看路线，/jsui route 1 查看第 1 波。")
    end
    local route, err = addon.ReadRoute()
    if not route then return print(err) end
    local version = C_AddOns.GetAddOnMetadata("MythicDungeonTools", "Version")
    if route.skipped > 0 then print("已跳过失效刷新点", route.skipped) end
    if version ~= addon.RouteCatalogVersion then
        print("MDT 版本与刷新点索引不一致，怪物和点数可能有误。索引版本", addon.RouteCatalogVersion)
    end
    print(("%s · %s  %d 波 / %d 项  %d/%d (%.2f%%)"):format(
        route.dungeon, route.name:gsub("|", "||"), #route.pulls, route.count,
        route.points, route.total, route.points * 100 / route.total))
    if args == "" then
        for number in ipairs(route.pulls) do print(summary(route, number)) end
        return print("输入 /jsui route 1 查看第 1 波的怪物、刷新点和分组。")
    end
    local number = tonumber(args)
    local pull = route.pulls[number]
    if not pull then return print("请输入 1 到 " .. #route.pulls .. " 之间的波次。") end
    print(summary(route, number))
    for _, entry in ipairs(pull.entries) do
        local group = entry.group == 0 and "未分组" or ("组 " .. entry.group)
        print(("%s%s  NPC %d  刷新点 %d  %s  +%d"):format(
            entry.name, entry.boss and "（首领）" or "", entry.id, entry.clone, group, entry.points))
    end
end

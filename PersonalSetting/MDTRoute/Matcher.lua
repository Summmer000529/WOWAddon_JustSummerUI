local _, addon = ...

-- The entrance sample established a group composition, not individual NPC identities.
local mana, rage = "90/elite/0/2", "90/elite/1/2"
function addon.MatchCandidates(pull, visible, learned)
    local expected, entrance = {}, {}
    for _, entry in ipairs(pull.entries) do
        if entry.group == 1 then entrance[entry.id] = true end
        local key = learned[entry.id]
        if key and not entry.boss then expected[key] = (expected[key] or 0) + 1 end
    end
    local matches = {}
    for key, count in pairs(expected) do
        if visible[key] and visible[key] <= count then matches[key] = true end
    end
    if entrance[134600] and entrance[134616] and entrance[134990]
        and visible[mana] == 1 and visible[rage] == 2 then
        local remaining = {[mana] = 1, [rage] = 2}
        for id in pairs(entrance) do
            local key = learned[id]
            if key then
                if not remaining[key] or remaining[key] == 0 then return matches end
                remaining[key] = remaining[key] - 1
            end
        end
        matches[mana], matches[rage] = true, true
    end
    return matches
end

-- Replay identical observations against adjacent pulls. Overlap is ambiguity,
-- not a measured error rate: the samples contain no verified spawn identities.
function addon.ComparePulls(current, following, visible, learned)
    local first = current and addon.MatchCandidates(current, visible, learned) or {}
    local second = following and addon.MatchCandidates(following, visible, learned) or {}
    local hits, overlap, total = 0, 0, 0
    for key, count in pairs(visible) do
        total = total + count
        if first[key] then
            hits = hits + count
            if second[key] then overlap = overlap + count end
        end
    end
    return hits, overlap, total
end

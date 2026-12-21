local _, addon = ...
local MythicPlus = {}
addon.MythicPlus = MythicPlus

local gold = { 1, 0.82, 0.3 }
local skull = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_8"
local maskPath = "Interface\\CharacterFrame\\TempPortraitAlphaMask"
local journalSheet = "Interface\\EncounterJournal\\UI-EncounterJournalTextures"
local contentWidth = 208
local titleSize, bodySize = 19, 18
local keyHeight, keyBossHeight = 158, 210

local function text(parent, size, point, x, y, color)
    local label = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    local font = label:GetFont()
    label:SetFont(font, size, "OUTLINE")
    label:SetPoint(point, x, y)
    if color then label:SetTextColor(unpack(color)) end
    return label
end

local function rect(parent, width, height, point, x, y, r, g, b)
    local texture = parent:CreateTexture(nil, "ARTWORK")
    texture:SetSize(width, height)
    texture:SetPoint(point, x, y)
    texture:SetColorTexture(r, g, b, 1)
    return texture
end

local function icon(parent, size, point, x, y, file)
    local texture = parent:CreateTexture(nil, "OVERLAY")
    texture:SetSize(size, size)
    texture:SetPoint(point, x, y)
    texture:SetTexture(file)
    return texture
end

-- Preserve both sets of corner scrolls. Only stretch the timer's middle band.
local function decorateFrame(panel)
    local atlas = C_Texture.GetAtlasInfo("ChallengeMode-Timer")
    local file = atlas and (atlas.file or atlas.filename)
    if not file then
        panel:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 14,
            insets = { left = 3, right = 3, top = 3, bottom = 3 },
        })
        panel:SetBackdropColor(0.035, 0.05, 0.08, 0.96)
        panel:SetBackdropBorderColor(1, 0.78, 0.34)
        return
    end

    local surface = panel:CreateTexture(nil, "BACKGROUND")
    surface:SetPoint("TOPLEFT", 8, -8)
    surface:SetPoint("BOTTOMRIGHT", -8, 8)
    surface:SetColorTexture(0.035, 0.05, 0.08, 0.96)
    -- The timer atlas has a dark band inside its lower rim. Sample only
    -- the clean interior for the fill, keeping the original corner art.
    local width = panel:GetWidth()
    local height = width * atlas.height / atlas.width
    local u = (atlas.rightTexCoord - atlas.leftTexCoord) / width
    local v = (atlas.bottomTexCoord - atlas.topTexCoord) / height
    local function piece(layer, left, right, top, bottom)
        local part = panel:CreateTexture(nil, layer)
        part:SetTexture(file)
        part:SetTexCoord(atlas.leftTexCoord + left*u, atlas.leftTexCoord + right*u,
            atlas.topTexCoord + top*v, atlas.topTexCoord + bottom*v)
        return part
    end
    local corner, rim, trim = 24, 10, 3
    local fill = piece("BORDER", corner, width-corner, 32, height-32)
    fill:SetPoint("TOPLEFT", corner, -rim)
    fill:SetPoint("BOTTOMRIGHT", -corner, rim)
    local top = piece("BORDER", corner, width-corner, trim, trim+rim)
    top:SetSize(width-2*corner, rim)
    top:SetPoint("TOP")
    local bottom = piece("BORDER", corner, width-corner, height-trim-rim, height-trim)
    bottom:SetSize(width-2*corner, rim)
    bottom:SetPoint("BOTTOM")
    for _, side in ipairs({"LEFT", "RIGHT"}) do
        local x = side == "LEFT" and 0 or width-corner
        local upper = piece("BORDER", x, x+corner, trim, trim+corner)
        upper:SetSize(corner, corner)
        upper:SetPoint("TOP"..side)
        local lower = piece("BORDER", x, x+corner, height-trim-corner, height-trim)
        lower:SetSize(corner, corner)
        lower:SetPoint("BOTTOM"..side)
        local edge = piece("BORDER", x, x+corner, trim+corner, height-trim-corner)
        edge:SetWidth(corner)
        edge:SetPoint("TOP"..side, 0, -corner)
        edge:SetPoint("BOTTOM"..side, 0, corner)
    end
end

local function divider(panel, y, ornate)
    local atlas = ornate and "ChallengeMode-RankLineDivider" or "ChallengeMode-ThinDivider"
    if not C_Texture.GetAtlasInfo(atlas) then
        return rect(panel, contentWidth, 1, "TOP", 0, -y, 0.54, 0.4, 0.16)
    end
    local line = panel:CreateTexture(nil, "ARTWORK")
    line:SetAtlas(atlas)
    line:SetSize(contentWidth, ornate and 9 or 3)
    line:SetPoint("CENTER", panel, "TOP", 0, -y)
    return line
end

local function bar(parent, y)
    local track = CreateFrame("StatusBar", nil, parent)
    track:SetSize(contentWidth, 6)
    track:SetPoint("TOP", 0, y)
    track:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
    track:SetMinMaxValues(0, 1)
    local background = track:CreateTexture(nil, "BACKGROUND")
    background:SetAllPoints()
    background:SetColorTexture(0.18, 0.22, 0.27, 1)
    return track
end

local function keyBar(parent, y)
    local track = bar(parent, y)
    local height = 9
    track:SetHeight(height)
    track:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
    track:GetStatusBarTexture():SetDrawLayer("BORDER")
    -- Scale the native scenario frame and its padding from its 191 x 17 fill.
    local atlas = "bonusobjectives-bar-frame-5"
    local info = C_Texture.GetAtlasInfo(atlas)
    if info then
        local border = track:CreateTexture(nil, "OVERLAY")
        local sx, sy = contentWidth / 191, height / 17
        border:SetAtlas(atlas)
        border:SetSize(info.width * sx, info.height * sy)
        border:SetPoint("LEFT", -8 * sx, -sy)
    end
    return track
end

local function circle(parent, texture)
    local mask = parent:CreateMaskTexture()
    mask:SetAllPoints(texture)
    mask:SetTexture(maskPath, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    texture:AddMaskTexture(mask)
end

local function openBossJournal(self, button)
    if button ~= "LeftButton" or InCombatLockdown() or not self.boss then return end
    -- The journal uses its own encounter and instance IDs, not the combat IDs.
    local id = self.boss.id
    if not id then return end
    EncounterJournal_LoadUI()
    local _, _, _, _, _, instanceID = EJ_GetEncounterInfo(id)
    if instanceID and EncounterJournal_OpenJournal then
        EncounterJournal_OpenJournal(nil, instanceID, id)
    end
end

local function bossPortrait(parent)
    local slot = CreateFrame("Button", nil, parent)
    slot:SetSize(46, 45)
    slot.portrait = slot:CreateTexture(nil, "ARTWORK")
    slot.portrait:SetSize(33, 33)
    slot.portrait:SetPoint("CENTER")
    circle(slot, slot.portrait)
    -- EncounterJournalPinTemplate uses a 50 x 49 rim over a 36 x 36 portrait.
    local function mapRing(layer, left, right, top, bottom)
        local ring = slot:CreateTexture(nil, "OVERLAY", nil, layer)
        ring:SetAllPoints()
        ring:SetTexture(journalSheet)
        ring:SetTexCoord(left, right, top, bottom)
        return ring
    end
    mapRing(1, 0.84960938, 0.97070313, 0.42871094, 0.48828125)
    local highlight = mapRing(2, 0.68945313, 0.81054688, 0.33300781, 0.39257813)
    highlight:SetBlendMode("ADD")
    highlight:Hide()
    slot.skull = icon(slot, 15, "BOTTOM", 0, 0, skull)
    slot.skull:SetDrawLayer("OVERLAY", 3)
    local function clearHover(self)
        highlight:Hide()
        if GameTooltip:GetOwner() == self then GameTooltip:Hide() end
    end
    slot:RegisterForClicks("LeftButtonUp")
    slot:SetScript("OnClick", openBossJournal)
    slot:EnableMouse(not InCombatLockdown())
    slot:RegisterEvent("PLAYER_REGEN_DISABLED")
    slot:RegisterEvent("PLAYER_REGEN_ENABLED")
    slot:SetScript("OnEvent", function(self, event)
        local inCombat = event == "PLAYER_REGEN_DISABLED"
        if inCombat then clearHover(self) end
        self:EnableMouse(not inCombat)
    end)
    slot:SetScript("OnEnter", function(self)
        if InCombatLockdown() or not self.boss then return end
        highlight:Show()
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(self.boss.name)
        GameTooltip:AddLine(self.boss.defeated and "已击杀" or "未击杀", 1, 1, 1)
        GameTooltip:AddLine("左键点击查看冒险指南", 1, 0.82, 0.3)
        GameTooltip:Show()
    end)
    slot:SetScript("OnLeave", clearHover)
    slot:SetScript("OnHide", clearHover)
    return slot
end

local function showBosses(panel, bosses)
    local slots = panel.bossSlots
    local spacing = math.min(52, contentWidth / math.max(1, #bosses))
    local scale = math.min(1, spacing / 46)
    for i, boss in ipairs(bosses) do
        local slot = slots[i] or bossPortrait(panel)
        slots[i] = slot
        slot:ClearAllPoints()
        slot:SetScale(scale)
        slot:SetPoint("CENTER", panel, "TOP", (i - (#bosses + 1) / 2) * spacing / scale,
            (37 - panel.bodyHeight) / scale)
        if slot.boss ~= boss then
            slot.boss = boss
            if boss.display and SetPortraitTextureFromCreatureDisplayID then
                SetPortraitTextureFromCreatureDisplayID(slot.portrait, boss.display)
            else
                slot.portrait:SetTexture(boss.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
            end
        end
        slot.portrait:SetDesaturated(boss.defeated)
        local shade = boss.defeated and 0.7 or 1
        slot.portrait:SetVertexColor(shade, shade, shade)
        slot.skull:SetShown(boss.defeated)
        slot:Show()
    end
    for i = #bosses + 1, #slots do slots[i]:Hide() end
end

local function affixSlot(panel, index)
    local slot = CreateFrame("Frame", nil, panel)
    slot:SetSize(17, 17)
    slot:SetPoint("TOPRIGHT", -73 - (index - 1) * 23, -45)
    slot.icon = slot:CreateTexture(nil, "ARTWORK")
    slot.icon:SetAllPoints()
    if C_Texture.GetAtlasInfo("ChallengeMode-AffixRing-Sm") then
        circle(slot, slot.icon)
        local ring = slot:CreateTexture(nil, "OVERLAY")
        ring:SetAtlas("ChallengeMode-AffixRing-Sm")
        ring:SetSize(23, 23)
        ring:SetPoint("CENTER")
    end
    slot:EnableMouse(true)
    slot:SetScript("OnEnter", function(self)
        if not self.name then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(self.name)
        if self.description then GameTooltip:AddLine(self.description, 1, 1, 1, true) end
        GameTooltip:Show()
    end)
    slot:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return slot
end

function MythicPlus.SetDungeon(panel, name, level, affixes)
    panel.title:SetText(name)
    panel.level:SetText("+" .. level)
    for i = 1, #affixes do
        local affix = affixes[#affixes - i + 1]
        local slot = panel.affixes[i] or affixSlot(panel, i)
        panel.affixes[i] = slot
        slot.name, slot.description = affix.name, affix.description
        slot.icon:SetTexture(affix.icon)
        slot:Show()
    end
    for i = #affixes + 1, #panel.affixes do panel.affixes[i]:Hide() end
end

function MythicPlus.SetDeaths(panel, count, lost)
    panel.deathInfo:SetShown(count ~= nil)
    if count then
        panel.deathInfo.count:SetText(count)
        panel.deathInfo.lost = lost
    end
end

function MythicPlus.SetForces(panel, percent, integerOnly)
    local fmt = integerOnly and "%.0f%%" or "%.2f%%"
    panel.percent:SetText(percent and string.format(fmt, percent) or "--%")
    panel.forces:SetValue((percent or 0) / 100)
end

local function createShell(parent, height)
    local panel = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    panel.bodyHeight = height
    panel:SetSize(250, height)
    decorateFrame(panel)
    divider(panel, 37, true)
    panel.bossSlots = {}
    panel.title = text(panel, titleSize, "TOP", 0, -13, gold)
    panel.title:SetWidth(contentWidth)
    panel.title:SetMaxLines(1)
    return panel
end

local function monsterTip(slot)
    if InCombatLockdown() then return end
    local row = slot:GetParent()
    GameTooltip:SetOwner(slot, "ANCHOR_RIGHT")
    for i = slot.first, slot.last do
        local mob = row.pull.monsters[i]
        if i == slot.first then
            GameTooltip:SetText(mob.name, 1, 1, 1)
        else
            GameTooltip:AddLine(mob.name, 1, 1, 1)
        end
        if mob.points > 0 and row.total > 0 then
            local total = 100 * mob.points / row.total
            -- Some clones award different points. Do not present an average as a unit value.
            local detail = mob.unitPoints
                and ("%dx +%.1f%% = +%.1f%%"):format(mob.count, 100 * mob.unitPoints / row.total, total)
                or ("%d 只合计 +%.1f%%"):format(mob.count, total)
            GameTooltip:AddLine(detail, .5, .7, 1)
        end
    end
    GameTooltip:Show()
end

local function hideMonsterTip(slot)
    if GameTooltip:GetOwner() == slot then GameTooltip:Hide() end
end

local function monsterSlot(row)
    local slot = CreateFrame("Button", nil, row)
    slot:EnableMouse(not InCombatLockdown())
    slot:RegisterEvent("PLAYER_REGEN_DISABLED")
    slot:RegisterEvent("PLAYER_REGEN_ENABLED")
    slot:SetScript("OnEvent", function(self, event)
        local combat = event == "PLAYER_REGEN_DISABLED"
        if combat then
            hideMonsterTip(self)
            self.pendingDetail = nil
        end
        self:EnableMouse(not combat)
    end)
    slot:RegisterForClicks("LeftButtonUp")
    slot:SetScript("OnClick", function(self)
        if InCombatLockdown() or self.first ~= self.last then return end
        hideMonsterTip(self)
        addon.Waves.OpenMonster(self)
    end)
    slot:SetScript("OnEnter", monsterTip)
    slot:SetScript("OnLeave", hideMonsterTip)
    slot:SetScript("OnHide", function(self)
        self.pendingDetail = nil
        hideMonsterTip(self)
    end)
    slot.rim = slot:CreateTexture(nil, "BACKGROUND")
    slot.rim:SetAllPoints()
    slot.rim:SetTexture(maskPath)
    slot.face = slot:CreateTexture(nil, "ARTWORK")
    slot.face:SetPoint("TOPLEFT", 1.5, -1.5)
    slot.face:SetPoint("BOTTOMRIGHT", -1.5, 1.5)
    circle(slot, slot.face)
    slot.count = text(slot, 14, "BOTTOMRIGHT", 1, -3)
    slot.more = text(slot, 14, "CENTER", 0, 0, gold)
    return slot
end

function MythicPlus.ShowWaveMonsters(row, pull, total)
    if row.pull == pull and row.total == total then return end
    row.pull, row.total = pull, total
    local mobs = pull and pull.monsters or {}
    local shown = math.min(#mobs, 7)
    row.percent:SetText(pull and ("%.1f%%"):format(100 * pull.cumulative / total) or "")
    local room = contentWidth - 17 - math.ceil(row.percent:GetStringWidth())
    local size = math.min(26, math.floor(room / math.max(1, shown)) - 1)
    for i = 1, math.max(shown, #row.slots) do
        local slot = row.slots[i] or monsterSlot(row)
        row.slots[i] = slot
        hideMonsterTip(slot)
        if i > shown then
            slot:Hide()
        else
            local mob = mobs[i]
            local overflow = i == shown and #mobs > shown
            slot.first, slot.last = i, overflow and #mobs or i
            slot:SetSize(size, size)
            slot:SetPoint("LEFT", 6 + (i-1)*(size+1), 0)
            slot.rim:SetShown(not overflow)
            slot.face:SetShown(not overflow)
            slot.more:SetText(overflow and ("+" .. (#mobs-i+1)) or "")
            slot.count:SetText(not overflow and not mob.boss and mob.count > 1 and tostring(mob.count) or "")
            if not overflow then
                if mob.boss then slot.rim:SetVertexColor(1, .78, .15)
                else slot.rim:SetVertexColor(.48, .5, .54) end
                if slot.displayId ~= mob.displayId or not slot.hasPortrait then
                    slot.displayId = mob.displayId
                    slot.face:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")
                    slot.hasPortrait = mob.displayId and SetPortraitTextureFromCreatureDisplayID
                        and pcall(SetPortraitTextureFromCreatureDisplayID, slot.face, mob.displayId)
                end
            end
            slot:Show()
        end
    end
end

local function createNoteEditor()
    local editor = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
    editor:SetSize(410, 264)
    editor:SetPoint("CENTER", UIParent, "CENTER")
    editor:SetFrameStrata("FULLSCREEN_DIALOG")
    editor:EnableMouse(true)
    editor:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 14,
        insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    editor:SetBackdropColor(.035, .05, .08, .98)
    editor:SetBackdropBorderColor(1, .78, .34)
    editor.title = text(editor, 15, "TOP", 0, -19, gold)
    local scroll = CreateFrame("ScrollFrame", nil, editor, "InputScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 24, -48)
    scroll:SetSize(350, 156)
    scroll.CharCount:Hide()
    local input = scroll.EditBox
    editor.scroll = scroll
    editor.input = input
    input:SetWidth(332)
    input:SetMultiLine(true)
    input:SetFontObject("GameFontHighlight")
    input:SetMaxLetters(0)
    input:SetMaxBytes(0)
    input:SetAutoFocus(false)
    local function close() editor:Hide() end
    local function save()
        if editor.commit and not InCombatLockdown() then editor.commit(input:GetText()) end
        close()
    end
    local function button(x, title, action)
        local b = CreateFrame("Button", nil, editor, "UIPanelButtonTemplate")
        b:SetSize(92, 23)
        b:SetPoint("BOTTOM", x, 18)
        b:SetText(title)
        b:SetScript("OnClick", action)
    end
    button(-53, "保存", save)
    button(53, "取消", close)
    input:SetScript("OnEnterPressed", nil)
    input:SetScript("OnEscapePressed", close)
    editor:RegisterEvent("PLAYER_REGEN_DISABLED")
    editor:SetScript("OnEvent", close)
    editor:SetScript("OnHide", function()
        editor.commit = nil
        input:ClearFocus()
    end)
    return editor
end

local noteEditor
function MythicPlus.EditNote(wave, value, commit)
    noteEditor = noteEditor or createNoteEditor()
    noteEditor.commit = commit
    noteEditor.title:SetText(("MDT · 第 %d 波备注"):format(wave))
    noteEditor.input:SetText(value or "")
    noteEditor:Show()
    noteEditor.input:SetFocus()
    noteEditor.input:SetCursorPosition(0)
    noteEditor.scroll:SetVerticalScroll(0)
end

local function createNotes(card)
    local notes = CreateFrame("Button", nil, card)
    notes:SetPoint("TOP", 0, -137)
    notes:SetSize(contentWidth, 36)
    notes.label = text(notes, bodySize, "TOPLEFT", 0, -2)
    notes.label:SetWidth(contentWidth)
    notes.label:SetJustifyH("LEFT")
    notes.label:SetWordWrap(true)
    notes.label:SetNonSpaceWrap(true)
    notes:RegisterEvent("PLAYER_REGEN_DISABLED")
    notes:RegisterEvent("PLAYER_REGEN_ENABLED")
    notes:SetScript("OnEvent", function(self, event)
        local combat = event == "PLAYER_REGEN_DISABLED"
        self:EnableMouse(not combat and self.key ~= nil)
        if not self.value then self.label:SetText(not combat and self.key and "点击添加备注" or "") end
    end)
    notes:SetScript("OnClick", function(self)
        if InCombatLockdown() or not self.key then return end
        addon.WaveNotes.EditPanel(self)
    end)
    return notes
end

function MythicPlus.ShowWaveNote(card, key, wave, value)
    local notes = card.notes
    if notes.key == key and notes.value == value and notes.ready then return end
    notes.key, notes.wave, notes.value, notes.ready = key, wave, value, true
    local editable = key ~= nil and not InCombatLockdown()
    notes:EnableMouse(editable)
    if value then
        notes.label:SetTextColor(1, 1, 1)
        notes.label:SetText((value:gsub("|", "||")))
    else
        notes.label:SetTextColor(.65, .65, .65)
        notes.label:SetText(editable and "点击添加备注" or "")
    end
    local height = math.max(36, math.ceil(notes.label:GetStringHeight()) + 4)
    notes:SetHeight(height)
    card:SetHeight(154 + height)
end

-- A separate, full-width card. Keep the dungeon frame's own height unchanged.
function MythicPlus.CreateWavePanel(panel, onClick)
    local card = CreateFrame("Frame", nil, panel, "BackdropTemplate")
    card:SetSize(panel:GetWidth(), 190)
    card:SetPoint("TOP", panel, "BOTTOM", 0, 0)
    decorateFrame(card)
    card.title = text(card, titleSize, "TOPLEFT", 21, -13, gold)
    card.title:SetText("MDT")
    divider(card, 37, true)

    local function button(x, y, width, size, command, caption)
        local b = CreateFrame("Button", nil, card)
        b:SetSize(width, 22)
        b:SetPoint("TOPLEFT", x, -y)
        local label = text(b, size, "CENTER", 0, 0, gold)
        b:SetFontString(label)
        label:SetText(caption)
        local function normal()
            if b:IsEnabled() then label:SetTextColor(unpack(gold))
            else label:SetTextColor(.53, .53, .53) end
        end
        b:SetScript("OnEnable", normal)
        b:SetScript("OnDisable", normal)
        b:SetScript("OnEnter", function()
            if b:IsEnabled() then label:SetTextColor(1, 1, 1) end
        end)
        b:SetScript("OnLeave", normal)
        b:SetScript("OnClick", function() onClick(command, "") end)
        return b
    end
    card.mode = button(141, 12, 44, 17, "waves", "双波")
    card.auto = button(187, 12, 44, 17, "resume", "手动")
    button(17, 46, 26, 21, "prev", "<")
    card.text = text(card, bodySize, "TOP", 0, -48)
    button(207, 46, 26, 21, "next", ">")

    -- The compact row always follows the selected pull, even in all-pulls mode.
    card.monsters = CreateFrame("Frame", nil, card)
    card.monsters:SetSize(contentWidth, 37)
    card.monsters:SetPoint("TOP", 0, -77)
    card.monsters.slots = {}
    card.monsters.percent = text(card.monsters, 16, "RIGHT", -5, 0, gold)
    divider(card, 123, true)
    card.notes = createNotes(card)
    return card
end

function MythicPlus.SetKeyBosses(panel, bosses, pullText)
    local shown = bosses and #bosses > 0
    local extra = pullText and 22 or 0
    if pullText and not panel.pullLabel then
        panel.pullLabel = text(panel, bodySize, "TOP", 0, -146, gold)
        panel.pullLabel:SetWidth(contentWidth)
        panel.pullLabel:SetMaxLines(1)
    end
    if panel.pullLabel then panel.pullLabel:SetText(pullText or "") end
    if shown and not panel.bossDivider then panel.bossDivider = divider(panel, keyBossHeight - 65, true) end
    if panel.bossDivider then
        panel.bossDivider:ClearAllPoints()
        panel.bossDivider:SetPoint("CENTER", panel, "TOP", 0, 65 - keyBossHeight - extra)
        panel.bossDivider:SetShown(not not shown)
    end
    panel.bodyHeight = (shown and keyBossHeight or keyHeight) + extra
    panel:SetHeight(panel.bodyHeight)
    showBosses(panel, bosses or {})
end

function MythicPlus.CreateDungeonPanel(parent)
    local panel = createShell(parent, 126)
    panel.difficulty = text(panel, bodySize, "TOPLEFT", 21, -44, gold)
    panel.objective = text(panel, bodySize, "BOTTOM", 0, 22)
    panel.objective:SetWidth(contentWidth)
    panel.objective:SetMaxLines(2)
    return panel
end

function MythicPlus.ShowDungeon(panel, name, difficulty, bosses, objective)
    panel.title:SetText(name)
    panel.difficulty:SetText(difficulty)
    panel.objective:SetText(objective or "")
    showBosses(panel, bosses)
end

function MythicPlus.CreatePanel(parent, bosses)
    local panel = createShell(parent, bosses and keyBossHeight or keyHeight)
    divider(panel, 68, false)
    panel.level = text(panel, 18, "TOPLEFT", 21, -44, gold)
    panel.affixes = {}
    local deaths = CreateFrame("Frame", nil, panel)
    panel.deathInfo = deaths
    deaths:SetSize(44, 18)
    deaths:SetPoint("TOPRIGHT", -21, -44)
    deaths.count = text(deaths, 14, "RIGHT", 0, 0)
    icon(deaths, 17, "LEFT", 4, 0, skull)
    rect(deaths, 1, 16, "LEFT", 0, 0, 0.54, 0.4, 0.16)
    deaths:EnableMouse(true)
    deaths:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("死亡次数")
        if self.lost then GameTooltip:AddLine("累计损失时间：" .. self.lost .. " 秒", 1, 1, 1) end
        GameTooltip:Show()
    end)
    deaths:SetScript("OnLeave", function() GameTooltip:Hide() end)

    panel.time = text(panel, 21, "TOPLEFT", 21, -74)
    panel.percent = text(panel, 21, "TOPRIGHT", -21, -74, { 0.35, 1, 0.76 })
    panel.timer = keyBar(panel, -109)
    -- The bar drains from the right. Mark the remaining fraction, not elapsed time.
    for i, label in ipairs({ "+2", "+3" }) do
        local x = panel.timer:GetWidth() * i / 5
        text(panel.timer, 11, "BOTTOM", x - panel.timer:GetWidth() / 2, 7, gold):SetText(label)
    end
    panel.forces = keyBar(panel, -128)
    panel.forces:SetStatusBarColor(0.04, 0.76, 0.49)
    if bosses then MythicPlus.SetKeyBosses(panel, bosses) end
    return panel
end

function MythicPlus.SetTime(panel, remaining, limit)
    if remaining == nil then
        panel.time:SetText("--:--")
        panel.time:SetTextColor(1, 1, 1)
        panel.timer:SetValue(0)
        return
    end
    local seconds = math.abs(remaining)
    local prefix = remaining < 0 and "+" or ""
    panel.time:SetText(string.format("%s%02d:%02d", prefix, math.floor(seconds / 60), seconds % 60))
    local fraction = remaining / limit
    panel.timer:SetValue(math.max(0, fraction))
    panel.time:SetTextColor(1, 1, 1)
    if fraction <= 0 then
        panel.time:SetTextColor(1, 0.28, 0.28)
    elseif fraction <= 0.2 then
        panel.timer:SetStatusBarColor(1, 0.68, 0.2)
    elseif fraction <= 0.4 then
        panel.timer:SetStatusBarColor(0.14, 0.62, 1)
    else
        panel.timer:SetStatusBarColor(0.66, 0.44, 1)
    end
end

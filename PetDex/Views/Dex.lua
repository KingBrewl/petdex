-- Dex tab, laid out like the Dungeon Journal:
--
--   Home    every family as a Journal instance button (with its model), and
--           the rare beasts
--   Family  an open book: the family's diet, abilities and what every pet
--           learns on the left page; its looks, grouped by model, on the right
--   Look    every beast you can tame the look from, with notes (what it
--           teaches, attack speed, respawn), a map pin and a Wowhead link on
--           the left; the beast's model in the Journal's paper frame on the right
--   Rares   every rare and unique beast, counted one by one
--
-- A breadcrumb bar in the window's header strip walks back up.
local _, ns = ...

local Skin = ns.Skin
local PAD = 16
local BUTTON_W, BUTTON_H, BUTTON_GAP = 174, 96, 12
local TILE_W, TILE_STAGE_H, TILE_H, TILE_GAP = 108, 86, 124, 8
local GROUP_H = 22
local ROW_H, ROW_GAP = 46, 4
local PAGE_TOP = 62 -- below a page's header band
local NOTES_H = 168 -- the look page's notes and buttons
local ANIMATIONS = { 0, 4, 5, 16 } -- stand, walk, run, attack
local TAMED_ICON = "Interface\\Icons\\Ability_Hunter_BeastTaming"
local CHECK_ICON = "Interface\\RaidFrame\\ReadyCheck-Ready"
local SEEN_ICON = "Interface\\Icons\\INV_Misc_Book_09"
local BOSS_TEXT = { 0.827, 0.659, 0.463 } -- the Journal's boss button text
-- Learned from a pet trainer rather than from a tamed beast.
local TRAINER_TAUGHT = {
    ["Growl"] = true, ["Great Stamina"] = true, ["Natural Armor"] = true, ["Arcane Resistance"] = true,
    ["Fire Resistance"] = true, ["Frost Resistance"] = true, ["Nature Resistance"] = true,
    ["Shadow Resistance"] = true,
}
local BASIC = { Bite = true, Claw = true, Dash = true, Dive = true }

---------------------------------------------------------------------------
-- Text helpers
---------------------------------------------------------------------------
local function SpeedLabel(speed)
    if speed <= 1.2 then return "fast" end
    if speed < 1.8 then return "quick" end
    if speed <= 2.0 then return "normal" end
    return "slow"
end

-- "8 h", "1-24 h", "45 min"
local function DurationText(minSeconds, maxSeconds)
    local function part(seconds)
        if seconds >= 3600 then return math.floor(seconds / 3600 + 0.5), "h" end
        return math.floor(seconds / 60 + 0.5), "min"
    end
    local low, lowUnit = part(minSeconds)
    local high, highUnit = part(maxSeconds)
    if low == high and lowUnit == highUnit then return low .. " " .. lowUnit end
    if lowUnit == highUnit then return low .. "-" .. high .. " " .. highUnit end
    return low .. " " .. lowUnit .. " - " .. high .. " " .. highUnit
end

local function RarityTag(rarity)
    if rarity == "rare" then return "  " .. Skin.Color(ns.RARITY_COLORS.rare, "Rare") end
    if rarity == "unique" then return "  " .. Skin.Color(ns.RARITY_COLORS.unique, "Unique") end
    return ""
end

-- Level and zone: "Level 30-31  ·  Stranglethorn Vale"
local function WhereText(beast)
    local parts = {}
    local level = ns.LevelText(beast)
    if level then table.insert(parts, "Level " .. level) end
    local zone = ns:GetBeastZone(beast)
    if zone then table.insert(parts, zone) end
    return table.concat(parts, "  ·  ")
end

-- The look a family is shown by on Home: your best one (tamed, then
-- documented), else its first look, as a silhouette.
local function FamilyShowcase(family)
    local best
    for _, group in ipairs(family.models) do
        for _, info in ipairs(group.looks) do
            if info.status == "tamed" then return info end
            if info.status and not best then best = info end
        end
    end
    return best or (family.models[1] and family.models[1].looks[1])
end

local function StageFor(info, npcID, displayID, rarity)
    return { npcID = npcID or info.npcID, displayID = displayID or info.displayID,
        state = info.status or "unknown", rarity = rarity or info.rarity, spirit = info.spirit }
end

---------------------------------------------------------------------------
-- Pager: the spellbook's page buttons with "Page 2 / 5" between them.
-- Position pager.next; the text and prev button follow it.
---------------------------------------------------------------------------
local function CreatePager(parent, onTurn)
    local pager = { page = 1, pages = 1 }
    pager.next = Skin.CreatePageButton(parent, "Next")
    pager.text = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    pager.text:SetPoint("RIGHT", pager.next, "LEFT", -6, 0)
    pager.prev = Skin.CreatePageButton(parent, "Prev")
    pager.prev:SetPoint("RIGHT", pager.text, "LEFT", -6, 0)
    function pager:Turn(delta)
        local before = self.page
        self.page = math.max(1, math.min(self.pages, self.page + delta))
        if self.page ~= before then
            Skin.PlaySound("page")
            onTurn()
        end
    end
    function pager:Set(pages)
        self.pages = math.max(1, pages)
        self.page = math.max(1, math.min(self.page, self.pages))
        local several = self.pages > 1
        self.text:SetText(several and ("Page %d / %d"):format(self.page, self.pages) or "")
        self.prev:SetShown(several)
        self.next:SetShown(several)
        self.prev:SetEnabled(self.page > 1)
        self.next:SetEnabled(self.page < self.pages)
    end
    pager.prev:SetScript("OnClick", function() pager:Turn(-1) end)
    pager.next:SetScript("OnClick", function() pager:Turn(1) end)
    parent:EnableMouseWheel(true)
    parent:SetScript("OnMouseWheel", function(_, delta) pager:Turn(-delta) end)
    return pager
end

---------------------------------------------------------------------------
-- View state and navigation
---------------------------------------------------------------------------
local view -- the one Dex view
local Show -- Show(page, args): switch page and refresh

local function Crumbs()
    local crumbs = { { text = "Home", onClick = function() Show("root") end } }
    if view.page == "family" then
        table.insert(crumbs, { text = view.familyName })
    elseif view.page == "rares" then
        table.insert(crumbs, { text = "Rare Beasts" })
    elseif view.page == "look" then
        local info = view.lookInfo
        if view.fromRares then
            table.insert(crumbs, { text = "Rare Beasts", onClick = function() Show("rares") end })
        elseif info then
            local family = info.family
            table.insert(crumbs, { text = family, onClick = function() Show("family", { family = family }) end })
        end
        table.insert(crumbs, { text = info and info.fullName or "?" })
    end
    return crumbs
end

---------------------------------------------------------------------------
-- Home: families as Journal instance buttons
---------------------------------------------------------------------------
local function FamilyTooltip(button)
    local entry = button.entry
    if not entry then return end
    GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
    if entry.rares then
        GameTooltip:SetText("Rare Beasts", 1, 1, 1)
        GameTooltip:AddLine(("%d of %d documented, %d tamed"):format(entry.seen, entry.total, entry.tamed), 1, 0.82, 0)
        GameTooltip:AddLine("Rare spawns and summoned beasts, counted one by one.", 0.8, 0.8, 0.8, true)
    else
        local family = entry.family
        GameTooltip:SetText(family.name, 1, 1, 1)
        GameTooltip:AddLine(("%d of %d looks documented, %d tamed"):format(family.seen, family.total, family.tamed),
            1, 0.82, 0)
        if family.rares.total > 0 then
            GameTooltip:AddLine(("Rare beasts: %d of %d tamed"):format(family.rares.tamed, family.rares.total),
                ns.RARITY_COLORS.rare[1], ns.RARITY_COLORS.rare[2], ns.RARITY_COLORS.rare[3])
        end
        local data = ns.FamilyData and ns.FamilyData[family.name]
        if data then GameTooltip:AddLine("Eats: " .. table.concat(data.diet, ", "), 0.8, 0.8, 0.8, true) end
        local special = ns.Families[family.name]
        if special then
            GameTooltip:AddLine(special.ability .. ": " .. special.effect, 0.8, 0.8, 0.8, true)
        end
        if family.total == 0 then
            GameTooltip:AddLine("New in WoW Forever: tame one to add its looks.", 0.6, 0.6, 0.6, true)
        end
    end
    GameTooltip:Show()
end

local function HomeButton(index)
    local root = view.root
    local button = root.buttons[index]
    if button then return button end
    button = CreateFrame("Button", nil, root)
    button:SetSize(BUTTON_W, BUTTON_H)
    -- Families the dex has no looks for show their icon instead of a model.
    button.emptyIcon = button:CreateTexture(nil, "ARTWORK")
    button.emptyIcon:SetSize(44, 44)
    button.emptyIcon:SetPoint("CENTER", 0, -4)
    button.emptyIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    button.emptyBg = button:CreateTexture(nil, "BACKGROUND")
    button.emptyBg:SetPoint("TOPLEFT", 6, -6)
    button.emptyBg:SetPoint("BOTTOMRIGHT", -6, 6)
    button.emptyBg:SetColorTexture(0.05, 0.04, 0.03, 1)
    button.stage = ns.CreateBeastStage(button, BUTTON_W - 14, BUTTON_H - 12)
    button.stage.frame:SetPoint("CENTER")
    -- The Journal's button frame and text, above the model.
    local over = CreateFrame("Frame", nil, button)
    over:SetAllPoints()
    over:SetFrameLevel(button.stage.model:GetFrameLevel() + 3)
    button.art = over:CreateTexture(nil, "ARTWORK")
    button.art:SetAllPoints()
    Skin.SetEJ(button.art, "DungeonButtonUp")
    button.glow = over:CreateTexture(nil, "OVERLAY")
    button.glow:SetAllPoints()
    Skin.SetEJ(button.glow, "DungeonButtonHighlight")
    button.glow:SetBlendMode("ADD")
    button.glow:Hide()
    button.name = over:CreateFontString(nil, "OVERLAY", "QuestTitleFontBlackShadow")
    button.name:SetPoint("TOP", 0, -12)
    button.name:SetWidth(150)
    button.count = over:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    button.count:SetPoint("BOTTOMLEFT", 10, 9)
    button.tamed = over:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    button.tamed:SetPoint("BOTTOMRIGHT", -10, 10)
    button.tamedIcon = over:CreateTexture(nil, "OVERLAY")
    button.tamedIcon:SetSize(14, 14)
    button.tamedIcon:SetPoint("RIGHT", button.tamed, "LEFT", -3, 0)
    button.tamedIcon:SetTexture(TAMED_ICON)
    button.tamedIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

    button:SetScript("OnEnter", function(self)
        self.glow:Show()
        FamilyTooltip(self)
    end)
    button:SetScript("OnLeave", function(self)
        self.glow:Hide()
        GameTooltip:Hide()
    end)
    button:SetScript("OnMouseDown", function(self) Skin.SetEJ(self.art, "DungeonButtonDown") end)
    button:SetScript("OnMouseUp", function(self) Skin.SetEJ(self.art, "DungeonButtonUp") end)
    button:SetScript("OnClick", function(self)
        Skin.PlaySound("tab")
        if self.entry.rares then
            Show("rares")
        else
            Show("family", { family = self.entry.family.name })
        end
    end)
    root.buttons[index] = button
    return button
end

local function FillHomeButton(button, entry)
    button.entry = entry
    local stage
    if entry.rares then
        button.name:SetText("Rare Beasts")
        button.count:SetText(("%d/%d"):format(entry.seen, entry.total))
        button.tamed:SetText(entry.tamed)
        stage = entry.showcase
        button.emptyIcon:SetTexture(TAMED_ICON)
    else
        local family = entry.family
        button.name:SetText(family.name)
        button.count:SetText(family.total > 0 and ("%d/%d"):format(family.seen, family.total) or "New")
        button.tamed:SetText(family.tamed)
        local info = FamilyShowcase(family)
        stage = info and StageFor(info)
        local data = ns.FamilyData and ns.FamilyData[family.name]
        button.emptyIcon:SetTexture(data and data.icon or TAMED_ICON)
    end
    button.stage:SetBeast(stage)
    button.stage.frame:SetShown(stage ~= nil)
    button.emptyIcon:SetShown(stage == nil)
    button.emptyBg:SetShown(stage == nil)
end

local function RefreshRoot()
    local root = view.root
    local families = view.families
    local entries = {}
    for _, family in ipairs(families) do
        table.insert(entries, { family = family })
    end
    -- The rare beasts, shown by your best one.
    local rares = ns:GetRareBeasts()
    local seen, tamed, showcase = 0, 0, nil
    for _, rare in ipairs(rares) do
        if rare.status then seen = seen + 1 end
        if rare.status == "tamed" then tamed = tamed + 1 end
        local better = rare.status == "tamed" and (not showcase or showcase.state ~= "tamed")
        if not showcase or better or (rare.status and showcase.state == "unknown") then
            local info = ns:GetLook(rare.lookID)
            showcase = { npcID = rare.npcID, displayID = ns:GetSourceDisplay(rare.lookID, rare.npcID),
                state = rare.status or "unknown", rarity = rare.rarity, spirit = info and info.spirit }
        end
    end
    if #rares > 0 then
        table.insert(entries, { rares = true, total = #rares, seen = seen, tamed = tamed, showcase = showcase })
    end

    local stats = ns:GetStats()
    root.counts:SetText(("Documented %d / %d looks   ·   %d tamed   ·   Rare beasts %d / %d tamed"):format(
        stats.seen, stats.total, stats.tamed, stats.raresTamed, stats.rares))

    -- As many buttons as fit, centred; pages for the rest.
    local width, height = root:GetWidth(), root:GetHeight()
    local columns = math.max(1, math.floor((width - 40 + BUTTON_GAP) / (BUTTON_W + BUTTON_GAP)))
    local rows = math.max(1, math.floor((height - 64 - 44 + BUTTON_GAP) / (BUTTON_H + BUTTON_GAP)))
    local perPage = columns * rows
    root.pager:Set(math.ceil(#entries / perPage))
    local usedColumns = math.min(columns, #entries)
    local x0 = math.floor((width - (usedColumns * BUTTON_W + (usedColumns - 1) * BUTTON_GAP)) / 2)
    local first = (root.pager.page - 1) * perPage
    local shown = 0
    for i = 1, perPage do
        local entry = entries[first + i]
        if not entry then break end
        shown = i
        local button = HomeButton(i)
        local column, row = (i - 1) % columns, math.floor((i - 1) / columns)
        button:ClearAllPoints()
        button:SetPoint("TOPLEFT", root, "TOPLEFT", x0 + column * (BUTTON_W + BUTTON_GAP),
            -(64 + row * (BUTTON_H + BUTTON_GAP)))
        FillHomeButton(button, entry)
        button:Show()
    end
    for i = shown + 1, #root.buttons do
        root.buttons[i]:Hide()
        root.buttons[i].stage:SetBeast(nil)
    end
end

local function CreateRoot()
    local root = CreateFrame("Frame", nil, view.inset)
    root:SetPoint("TOPLEFT", 3, -3)
    root:SetPoint("BOTTOMRIGHT", -3, 3)
    root.bg = root:CreateTexture(nil, "BACKGROUND")
    root.bg:SetAllPoints()
    if not Skin.SetAtlas(root.bg, "UI-EJ-Classic") then
        root.bg:SetColorTexture(0.09, 0.07, 0.05, 1)
    end
    root.title = root:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    root.title:SetPoint("TOPLEFT", 20, -15)
    root.title:SetText("Beast Families")
    root.counts = root:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    root.counts:SetPoint("TOPRIGHT", -20, -17)
    root.hint = root:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    root.hint:SetPoint("TOPLEFT", root.title, "BOTTOMLEFT", 0, -6)
    root.hint:SetText("Choose a family to see its looks, where to tame each one, and what it can learn.")
    root.buttons = {}
    root.pager = CreatePager(root, function() RefreshRoot() end)
    root.pager.next:SetPoint("BOTTOMRIGHT", -14, 8)
    view.root = root
end

---------------------------------------------------------------------------
-- Family: overview and abilities (left page), looks by model (right page)
---------------------------------------------------------------------------
local function AbilityRow(page, index)
    page.rows = page.rows or {}
    local row = page.rows[index]
    if row then return row end
    row = CreateFrame("Frame", nil, page)
    row:SetHeight(28)
    row.icon = Skin.CreateAbilityIcon(row, 22)
    row.icon:SetPoint("LEFT", 4, 0)
    row.name = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    row.name:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 10, 2)
    Skin.Ink(row.name)
    row.detail = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.detail:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -1)
    Skin.Ink(row.detail, Skin.INK_SOFT)
    page.rows[index] = row
    return row
end

-- "Ranks 1-8  ·  pet level 1-56"
local function RankText(entry)
    local count, low, high = 0, nil, nil
    for rank, data in pairs(entry.ranks) do
        count = math.max(count, rank)
        if data.level then
            low = math.min(low or data.level, data.level)
            high = math.max(high or data.level, data.level)
        end
    end
    local text = count > 1 and ("Ranks 1-%d"):format(count) or "One rank"
    if low then
        text = text .. (low == high and ("  ·  pet level %d"):format(low) or ("  ·  pet level %d-%d"):format(low, high))
    end
    return text
end

local function HighestSpell(entry)
    local best, spell = 0, nil
    for rank, data in pairs(entry.ranks) do
        if rank > best then best, spell = rank, data.spell end
    end
    return spell
end

local function RefreshFamilyLeft(family)
    local page = view.familyLeft
    page.title:SetText(family.name)
    local data = ns.FamilyData and ns.FamilyData[family.name]
    page.icon.icon:SetTexture(data and data.icon or TAMED_ICON)

    local lines = {}
    if data then table.insert(lines, "Eats: " .. table.concat(data.diet, ", ")) end
    local special = ns.Families[family.name]
    if special then
        table.insert(lines, ("Family ability: %s, %s."):format(special.ability, special.effect))
        table.insert(lines, "Moves with: " .. special.move)
    end
    if family.total > 0 then
        table.insert(lines, ("Looks: %d of %d documented, %d tamed"):format(family.seen, family.total, family.tamed))
    else
        table.insert(lines, "New in WoW Forever. Tame one and PetDex adds its look.")
    end
    if family.rares.total > 0 then
        table.insert(lines, ("Rare beasts: %d of %d tamed"):format(family.rares.tamed, family.rares.total))
    end
    page.overview:SetText(table.concat(lines, "\n"))

    -- What this family learns, family ability first.
    local names = {}
    for _, name in ipairs(ns.FamilyAbilities and ns.FamilyAbilities[family.name] or {}) do
        table.insert(names, name)
    end
    table.sort(names, function(a, b)
        if BASIC[a] ~= BASIC[b] then return not BASIC[a] end
        return a < b
    end)
    local previous = page.abilitiesHeader
    local shown = 0
    for i, name in ipairs(names) do
        local entry = ns.PetAbilities[name]
        if entry then
            shown = i
            local row = AbilityRow(page, i)
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", previous, "BOTTOMLEFT", i == 1 and 8 or 0, i == 1 and -6 or -2)
            row:SetPoint("RIGHT", page, "RIGHT", -24, 0)
            row.icon.icon:SetTexture(entry.icon or TAMED_ICON)
            row.name:SetText(BASIC[name] and name or (name .. "  " .. Skin.Color(Skin.INK_SOFT, "(family ability)")))
            row.detail:SetText(RankText(entry))
            Skin.SpellTooltip(row.icon, HighestSpell(entry),
                "Learn it by taming a beast that knows it, then teach it at Beast Training.")
            row:Show()
            previous = row
        end
    end
    for i = shown + 1, #(page.rows or {}) do page.rows[i]:Hide() end
    page.sharedHeader:ClearAllPoints()
    page.sharedHeader:SetPoint("TOPLEFT", previous, "BOTTOMLEFT", shown > 0 and -8 or 0, -12)
    page.sharedHeader:SetPoint("RIGHT", page, "RIGHT", -20, 0)

    -- What every pet can learn, as a row of icons.
    for i, name in ipairs(ns.SharedPetAbilities or {}) do
        local entry = ns.PetAbilities[name]
        local icon = page.shared[i]
        if not icon then
            icon = Skin.CreateAbilityIcon(page, 22)
            page.shared[i] = icon
        end
        icon:ClearAllPoints()
        icon:SetPoint("TOPLEFT", page.sharedHeader, "BOTTOMLEFT", 12 + (i - 1) * 30, -8)
        icon.icon:SetTexture(entry and entry.icon or TAMED_ICON)
        local how = TRAINER_TAUGHT[name] and "Learned from a pet trainer." or "Learned by taming a beast that knows it."
        Skin.SpellTooltip(icon, entry and HighestSpell(entry),
            ("%s%s  ·  %s"):format(name, entry and entry.passive and " (passive)" or "", how)
            .. (entry and ("\n" .. RankText(entry)) or ""))
        icon:Show()
    end
end

local function Tile(page, index)
    local tile = page.tiles[index]
    if tile then return tile end
    tile = CreateFrame("Button", nil, page.area)
    tile:SetSize(TILE_W, TILE_H)
    tile.stage = ns.CreateBeastStage(tile, TILE_W - 8, TILE_STAGE_H - 8)
    tile.stage.frame:SetPoint("TOP", 0, -4)
    tile.slot = Skin.FrameStage(tile, tile.stage)
    local overlay = CreateFrame("Frame", nil, tile)
    overlay:SetAllPoints(tile.stage.frame)
    overlay:SetFrameLevel(tile.stage.model:GetFrameLevel() + 5)
    tile.badge = overlay:CreateTexture(nil, "OVERLAY")
    tile.badge:SetSize(18, 18)
    tile.badge:SetPoint("TOPRIGHT", -2, -2)
    tile.badge:SetTexture(CHECK_ICON)
    tile.name = tile:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    tile.name:SetPoint("TOP", tile.stage.frame, "BOTTOM", 0, -8)
    tile.name:SetWidth(TILE_W)
    tile.name:SetWordWrap(false)
    tile.sub = tile:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    tile.sub:SetPoint("TOP", tile.name, "BOTTOM", 0, -2)
    tile.sub:SetWidth(TILE_W)
    tile.sub:SetWordWrap(false)
    Skin.Ink(tile.sub, Skin.INK_SOFT)
    local function Border(self, hover)
        local info = self.info
        local color = hover and Skin.BORDER_HOVER
            or (info and info.status == "tamed" and (ns.RARITY_COLORS[info.rarity] or Skin.BORDER_GOLD))
            or Skin.BORDER_GREY
        Skin.SetBorderColor(self.slot, color)
    end
    tile.UpdateBorder = Border
    tile:SetScript("OnEnter", function(self) Border(self, true) end)
    tile:SetScript("OnLeave", function(self) Border(self) end)
    tile:SetScript("OnClick", function(self)
        Skin.PlaySound("select")
        Show("look", { lookID = self.info.lookID })
    end)
    page.tiles[index] = tile
    return tile
end

local function GroupLabel(page, index)
    local label = page.labels[index]
    if label then return label end
    label = page.area:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    Skin.Ink(label)
    page.labels[index] = label
    return label
end

-- Rows of the right page: a label per model, then rows of tiles, cut into
-- pages that fit.
local function BuildLookPages(family, columns, height)
    local rows = {}
    for _, group in ipairs(family.models) do
        table.insert(rows, { label = group, height = GROUP_H })
        for first = 1, #group.looks, columns do
            local looks = {}
            for i = first, math.min(first + columns - 1, #group.looks) do
                table.insert(looks, group.looks[i])
            end
            table.insert(rows, { looks = looks, height = TILE_H + TILE_GAP })
        end
    end
    local pages, current, used = {}, {}, 0
    for i, row in ipairs(rows) do
        local needed = row.height + ((row.label and rows[i + 1]) and rows[i + 1].height or 0)
        if used + needed > height and #current > 0 then
            table.insert(pages, current)
            current, used = {}, 0
        end
        table.insert(current, row)
        used = used + row.height
    end
    if #current > 0 then table.insert(pages, current) end
    return pages
end

local function RefreshFamilyRight(family)
    local page = view.familyRight
    page.title:SetText(("Looks  ·  %d"):format(family.total))
    local width, height = page.area:GetWidth(), page.area:GetHeight()
    local columns = math.max(1, math.floor((width + TILE_GAP) / (TILE_W + TILE_GAP)))
    local pages = BuildLookPages(family, columns, height)
    page.pager:Set(#pages)
    page.empty:SetShown(#pages == 0)
    local tileIndex, labelIndex, y = 0, 0, 0
    for _, row in ipairs(pages[page.pager.page] or {}) do
        if row.label then
            labelIndex = labelIndex + 1
            local label = GroupLabel(page, labelIndex)
            label:ClearAllPoints()
            label:SetPoint("TOPLEFT", page.area, "TOPLEFT", 0, -y - 4)
            label:SetText(("%s   %s"):format(row.label.name, Skin.Color(Skin.INK_SOFT,
                ("%d/%d documented  ·  %d tamed"):format(row.label.seen, row.label.total, row.label.tamed))))
            label:Show()
        else
            for column, info in ipairs(row.looks) do
                tileIndex = tileIndex + 1
                local tile = Tile(page, tileIndex)
                tile:ClearAllPoints()
                tile:SetPoint("TOPLEFT", page.area, "TOPLEFT", (column - 1) * (TILE_W + TILE_GAP), -y)
                tile.info = info
                tile.stage:SetBeast(StageFor(info))
                tile.badge:SetShown(info.status == "tamed")
                tile.name:SetText(info.label)
                Skin.Ink(tile.name, Skin.INK_RARITY[info.rarity])
                local sources = #info.npcs
                tile.sub:SetText(info.status == "tamed" and "Tamed"
                    or (sources == 1 and "1 beast" or (sources .. " beasts")))
                tile:UpdateBorder()
                tile:Show()
            end
        end
        y = y + row.height
    end
    for i = tileIndex + 1, #page.tiles do
        page.tiles[i]:Hide()
        page.tiles[i].stage:SetBeast(nil)
    end
    for i = labelIndex + 1, #page.labels do page.labels[i]:Hide() end
end

local function CreateFamilyPages()
    local left = CreateFrame("Frame", nil, view.book.left)
    left:SetAllPoints()
    left.title = Skin.CreatePageHeader(left, "left")
    left.title:SetPoint("LEFT", left.title.band, "LEFT", 58, 1)
    left.icon = Skin.CreateAbilityIcon(left, 30)
    left.icon:SetPoint("LEFT", left.title.band, "LEFT", 20, 0)
    local overviewHeader = Skin.CreateSectionHeader(left, "Overview")
    overviewHeader:SetPoint("TOPLEFT", 20, -PAGE_TOP)
    overviewHeader:SetPoint("RIGHT", -20, 0)
    left.overview = Skin.CreatePageText(left, "GameFontHighlight")
    left.overview:SetPoint("TOPLEFT", overviewHeader, "BOTTOMLEFT", 10, -8)
    left.overview:SetPoint("RIGHT", -24, 0)
    left.abilitiesHeader = Skin.CreateSectionHeader(left, "Abilities it can learn")
    left.abilitiesHeader:SetPoint("TOPLEFT", left.overview, "BOTTOMLEFT", -10, -12)
    left.abilitiesHeader:SetPoint("RIGHT", -20, 0)
    left.sharedHeader = Skin.CreateSectionHeader(left, "Every pet can learn")
    left.shared = {}
    view.familyLeft = left

    local right = CreateFrame("Frame", nil, view.book.right)
    right:SetAllPoints()
    right.title = Skin.CreatePageHeader(right, "right")
    right.area = CreateFrame("Frame", nil, right)
    right.area:SetPoint("TOPLEFT", 26, -PAGE_TOP)
    right.area:SetPoint("BOTTOMRIGHT", -20, 44)
    right.tiles, right.labels = {}, {}
    right.empty = Skin.CreatePageText(right, "GameFontHighlight", Skin.INK_SOFT)
    right.empty:SetPoint("TOPLEFT", right.area, "TOPLEFT", 0, -6)
    right.empty:SetPoint("RIGHT", -24, 0)
    right.empty:SetText("PetDex doesn't know this family's looks yet. They join the dex as you tame them.")
    right.pager = CreatePager(right, function() RefreshFamilyRight(view.family) end)
    right.pager.next:SetPoint("BOTTOMRIGHT", -16, 8)
    Skin.Ink(right.pager.text)
    view.familyRight = right
end

---------------------------------------------------------------------------
-- Look: where to tame it (left page), the model (right page)
---------------------------------------------------------------------------
local function SourceRow(parent, rows, index, onClick)
    local row = rows[index]
    if row then return row end
    row = CreateFrame("Button", nil, parent)
    row:SetHeight(ROW_H)
    row.art = row:CreateTexture(nil, "BACKGROUND")
    row.art:SetAllPoints()
    Skin.SetEJ(row.art, "BossButtonUp")
    row.selected = row:CreateTexture(nil, "BORDER")
    row.selected:SetAllPoints()
    Skin.SetEJ(row.selected, "BossButtonHighlight")
    row.selected:SetBlendMode("ADD")
    row.selected:SetVertexColor(1, 0.82, 0, 0.8)
    local highlight = row:CreateTexture(nil, "HIGHLIGHT")
    highlight:SetAllPoints()
    Skin.SetEJ(highlight, "BossButtonHighlight")
    highlight:SetBlendMode("ADD")
    row.name = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    row.name:SetPoint("TOPLEFT", 16, -8)
    row.name:SetPoint("RIGHT", -44, 0)
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)
    row.sub = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.sub:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -3)
    row.sub:SetPoint("RIGHT", -44, 0)
    row.sub:SetJustifyH("LEFT")
    row.sub:SetWordWrap(false)
    row.sub:SetTextColor(BOSS_TEXT[1], BOSS_TEXT[2], BOSS_TEXT[3])
    row.status = row:CreateTexture(nil, "OVERLAY")
    row.status:SetSize(20, 20)
    row.status:SetPoint("RIGHT", -16, 0)
    row:SetScript("OnMouseDown", function(self) Skin.SetEJ(self.art, "BossButtonDown") end)
    row:SetScript("OnMouseUp", function(self) Skin.SetEJ(self.art, "BossButtonUp") end)
    row:SetScript("OnClick", onClick)
    rows[index] = row
    return row
end

local function FillSourceRow(row, beast, rarity, status, selected)
    local color = ns.RARITY_COLORS[rarity] or ns.RARITY_COLORS.common
    row.name:SetText(beast.name .. (beast.elite and "  " .. Skin.Color({ 1, 0.82, 0 }, "Elite") or "")
        .. RarityTag(rarity))
    row.name:SetTextColor(color[1], color[2], color[3])
    row.status:SetShown(status ~= nil)
    if status == "tamed" then
        row.status:SetTexture(CHECK_ICON)
        row.status:SetTexCoord(0, 1, 0, 1)
    elseif status then
        row.status:SetTexture(SEEN_ICON)
        row.status:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    end
    row.selected:SetShown(selected)
end

-- Notes on one beast: what it teaches, how it fights, where and when.
local function SourceNotes(source)
    local beast, record = source.beast, source.record
    local lines = {}
    local taught = ns:TaughtText(source.npcID)
    local _, from = ns:GetTaught(source.npcID)
    if taught then
        table.insert(lines, "Teaches when tamed: " .. taught .. (from == "recorded" and "  (recorded)" or ""))
    elseif from then
        table.insert(lines, "Teaches no abilities when tamed.")
    else
        table.insert(lines, "Tame it to record what it teaches.")
    end
    local measured = record and record.speed
    local speed = measured or beast.speed or 2.0
    local combat = ("Attack speed %.1fs (%s)"):format(speed, SpeedLabel(speed))
    if beast.school then combat = combat .. ("  ·  deals %s damage"):format(beast.school) end
    table.insert(lines, combat)
    if beast.spawns == 0 then
        table.insert(lines, source.rarity == "unique" and "Summoned: no fixed spawn." or "No known spawn point.")
    elseif beast.spawns then
        local text = beast.spawns == 1 and "1 spawn point" or (beast.spawns .. " spawn points")
        if beast.respawn then
            text = text .. ", respawns every " .. DurationText(beast.respawn[1], beast.respawn[2])
        end
        table.insert(lines, text .. ".")
    end
    if beast.elite then table.insert(lines, Skin.Color(Skin.INK_WARN, "Elite: bring help.")) end
    if beast.note then table.insert(lines, beast.note .. ".") end
    local minLevel = ns.MinLevel(beast)
    if minLevel and ns.playerClass == "HUNTER" then
        local level = UnitLevel("player") or 0
        if level >= minLevel then
            table.insert(lines, Skin.Color(Skin.INK_GOOD, "You can tame it now."))
        else
            table.insert(lines, Skin.Color(Skin.INK_WARN, ("Tameable at level %d (you're %d)."):format(minLevel, level)))
        end
    end
    if record and record.tamed then
        table.insert(lines, ("Tamed %s%s."):format(date("%d %b %Y", record.tamed),
            record.firstTamedBy and (" by " .. (strsplit("-", record.firstTamedBy))) or ""))
    elseif record and record.seen then
        table.insert(lines, ("Seen %s%s."):format(date("%d %b %Y", record.seen),
            (record.lastZone and record.lastZone ~= "") and (" in " .. record.lastZone) or ""))
    end
    return table.concat(lines, "\n")
end

local function SelectedSource()
    for _, source in ipairs(view.sources or {}) do
        if source.npcID == view.npcID then return source end
    end
    return view.sources and view.sources[1]
end

local function RefreshLookRight()
    local page = view.lookRight
    local info, source = view.lookInfo, SelectedSource()
    local width = math.max(100, page:GetWidth() - 48)
    local height = math.max(100, page:GetHeight() - 24 - 46)
    page.stage:SetStageSize(width, height)
    if source then
        page.stage:SetBeast(StageFor(info, source.npcID, source.displayID, source.rarity))
        if page.stage.size then page.stage:Fit() end
        page.frame.name:SetText(info.status and source.beast.name or "???")
    else
        page.stage:SetBeast(nil)
        page.frame.name:SetText("")
    end
    page.hint:SetText(info.status and "Drag to turn, scroll to zoom"
        or "Undocumented: target one in the wild to see it in colour")
end

local function RefreshLookLeft()
    local page = view.lookLeft
    local info = view.lookInfo
    page.title:SetText(info.fullName)
    local statusText
    if info.status == "tamed" then
        statusText = Skin.Color(Skin.INK_GOOD, "Tamed")
    elseif info.status then
        statusText = "Documented, not tamed yet"
    else
        statusText = Skin.Color(Skin.INK_SOFT, "Not documented yet: target one in the wild")
    end
    local rarity = info.rarity ~= "common" and ("  ·  " .. Skin.Color(Skin.INK_RARITY[info.rarity],
        ns.DexUI.RARITY_LABELS[info.rarity] .. " look")) or ""
    page.summary:SetText(("%s  ·  %s model%s\n%s"):format(info.family, info.modelName, rarity, statusText))
    page.sourcesHeader.text:SetText(("Where to tame it  (%d)"):format(#view.sources))

    -- Source rows between the header and the notes.
    local room = page:GetHeight() - (PAGE_TOP + 40 + 26 + 6) - NOTES_H - 8
    local perPage = math.max(1, math.floor(room / (ROW_H + ROW_GAP)))
    if page.focusIndex then
        -- Opened on one beast: turn to its row.
        page.pager.page = math.ceil(page.focusIndex / perPage)
        page.focusIndex = nil
    end
    page.pager:Set(math.ceil(#view.sources / perPage))
    local first = (page.pager.page - 1) * perPage
    local selected = SelectedSource()
    local shown = 0
    for i = 1, perPage do
        local source = view.sources[first + i]
        if not source then break end
        shown = i
        local row = SourceRow(page, page.rows, i, function(self)
            if view.npcID ~= self.npcID then
                Skin.PlaySound("select")
                view.npcID = self.npcID
                RefreshLookLeft()
                RefreshLookRight()
            end
        end)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", page.sourcesHeader, "BOTTOMLEFT", 0, -6 - (i - 1) * (ROW_H + ROW_GAP))
        row:SetPoint("RIGHT", page, "RIGHT", -20, 0)
        row.npcID = source.npcID
        FillSourceRow(row, source.beast, source.rarity, source.status, source == selected)
        row.sub:SetText(WhereText(source.beast))
        row:Show()
    end
    for i = shown + 1, #page.rows do page.rows[i]:Hide() end

    if selected then
        page.notesHeader.text:SetText(selected.beast.name)
        page.notes:SetText(SourceNotes(selected))
        local beast = selected.beast
        page.pin:SetEnabled((beast.spawns or 0) > 0 and beast.map ~= nil)
    end
    page.notesHeader:SetShown(selected ~= nil)
    page.notes:SetShown(selected ~= nil)
    page.pin:SetShown(selected ~= nil)
    page.wowhead:SetShown(selected ~= nil)
end

local function CreateLookPages()
    local left = CreateFrame("Frame", nil, view.book.left)
    left:SetAllPoints()
    left.title = Skin.CreatePageHeader(left, "left")
    left.summary = Skin.CreatePageText(left, "GameFontHighlight")
    left.summary:SetPoint("TOPLEFT", 30, -PAGE_TOP + 4)
    left.summary:SetPoint("RIGHT", -24, 0)
    left.sourcesHeader = Skin.CreateSectionHeader(left, "Where to tame it")
    left.sourcesHeader:SetPoint("TOPLEFT", 20, -PAGE_TOP - 40)
    left.sourcesHeader:SetPoint("RIGHT", -20, 0)
    left.rows = {}
    left.pager = CreatePager(left, function() RefreshLookLeft() end)
    left.pager.next:SetPoint("RIGHT", left.sourcesHeader, "RIGHT", 4, 0)
    left.pager.prev:SetSize(26, 26)
    left.pager.next:SetSize(26, 26)
    left.pager.text:SetFontObject("GameFontHighlightSmall")

    -- Notes about the selected beast, and its buttons, at the bottom.
    left.pin = CreateFrame("Button", nil, left, "UIPanelButtonTemplate")
    left.pin:SetSize(120, 22)
    left.pin:SetPoint("BOTTOMLEFT", 26, 16)
    left.pin:SetText("Show on map")
    left.pin:SetScript("OnClick", function()
        local source = SelectedSource()
        if source then
            ns:PinLook({ beast = source.beast, label = source.beast.name, status = view.lookInfo.status })
        end
    end)
    left.wowhead = CreateFrame("Button", nil, left, "UIPanelButtonTemplate")
    left.wowhead:SetSize(120, 22)
    left.wowhead:SetPoint("LEFT", left.pin, "RIGHT", 8, 0)
    left.wowhead:SetText("Wowhead link")
    left.wowhead:SetScript("OnClick", function()
        local source = SelectedSource()
        if source then ns:ShowWowheadLink(source.npcID) end
    end)
    left.notesHeader = Skin.CreateSectionHeader(left, "")
    left.notesHeader:SetPoint("BOTTOMLEFT", 20, NOTES_H - 10)
    left.notesHeader:SetPoint("RIGHT", -20, 0)
    left.notes = Skin.CreatePageText(left, "GameFontHighlightSmall")
    left.notes:SetPoint("TOPLEFT", left.notesHeader, "BOTTOMLEFT", 10, -6)
    left.notes:SetPoint("RIGHT", -24, 0)
    left.notes:SetSpacing(3)
    view.lookLeft = left

    local right = CreateFrame("Frame", nil, view.book.right)
    right:SetAllPoints()
    right.stage = ns.CreateBeastStage(right, 300, 300)
    right.stage.frame:SetPoint("TOP", 0, -24)
    right.stage:EnableTurning()
    right.frame = Skin.FrameModel(right, right.stage)
    right.hint = Skin.CreatePageText(right, "GameFontHighlightSmall", Skin.INK_SOFT)
    right.hint:SetPoint("BOTTOMLEFT", 28, 20)
    right.animate = CreateFrame("Button", nil, right, "UIPanelButtonTemplate")
    right.animate:SetSize(90, 22)
    right.animate:SetPoint("BOTTOMRIGHT", -24, 16)
    right.animate:SetText("Animate")
    right.animIndex = 1
    right.animate:SetScript("OnClick", function()
        right.animIndex = right.animIndex % #ANIMATIONS + 1
        right.stage:PlayAnimation(ANIMATIONS[right.animIndex])
    end)
    view.lookRight = right
end

---------------------------------------------------------------------------
-- Rare beasts: one row each, across both pages
---------------------------------------------------------------------------
local RefreshRares

-- Rows that fit below a page's list heading (the left page's heading sits
-- under the intro text), above the pager.
local function RareRows(page)
    local above = PAGE_TOP - 6
    if page.intro then
        above = PAGE_TOP - 4 + page.intro:GetStringHeight() + 10 + 26
    end
    return math.max(1, math.floor((page:GetHeight() - above - 6 - 44) / (ROW_H + ROW_GAP)))
end

RefreshRares = function()
    local left, right = view.raresLeft, view.raresRight
    local rares = ns:GetRareBeasts()
    view.rares = rares
    local counts = { rare = { total = 0, tamed = 0, seen = 0 }, unique = { total = 0, tamed = 0, seen = 0 } }
    for _, rare in ipairs(rares) do
        local c = counts[rare.rarity]
        c.total = c.total + 1
        if rare.status then c.seen = c.seen + 1 end
        if rare.status == "tamed" then c.tamed = c.tamed + 1 end
    end
    left.intro:SetText(("Rare spawns and summoned beasts, counted one by one: many wear a common look, so "
        .. "they each get their own entry here.\n%s: %d of %d tamed, %d seen.   %s: %d of %d tamed."):format(
        Skin.Color(Skin.INK_RARITY.rare, "Rare"), counts.rare.tamed, counts.rare.total, counts.rare.seen,
        Skin.Color(Skin.INK_RARITY.unique, "Unique"), counts.unique.tamed, counts.unique.total))

    local leftRows, rightRows = RareRows(left), RareRows(right)
    local perPage = leftRows + rightRows
    right.pager:Set(math.ceil(#rares / perPage))
    local first = (right.pager.page - 1) * perPage
    local shownLeft, shownRight = 0, 0
    for i = 1, perPage do
        local rare = rares[first + i]
        if not rare then break end
        local onLeft = i <= leftRows
        local page = onLeft and left or right
        local index = onLeft and i or (i - leftRows)
        local row = SourceRow(page, page.rows, index, function(self)
            Skin.PlaySound("select")
            Show("look", { lookID = self.lookID, npcID = self.npcID, fromRares = true })
        end)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", page.listTop, "BOTTOMLEFT", 0, -6 - (index - 1) * (ROW_H + ROW_GAP))
        row:SetPoint("RIGHT", page, "RIGHT", -20, 0)
        row.npcID, row.lookID = rare.npcID, rare.lookID
        FillSourceRow(row, rare.beast, rare.rarity, rare.status, false)
        local where = WhereText(rare.beast)
        row.sub:SetText((rare.beast.family or "?") .. (where ~= "" and ("  ·  " .. where) or ""))
        row:Show()
        if onLeft then shownLeft = index else shownRight = index end
    end
    for i = shownLeft + 1, #left.rows do left.rows[i]:Hide() end
    for i = shownRight + 1, #right.rows do right.rows[i]:Hide() end
end

local function CreateRarePages()
    local left = CreateFrame("Frame", nil, view.book.left)
    left:SetAllPoints()
    left.title = Skin.CreatePageHeader(left, "left")
    left.title:SetText("Rare Beasts")
    left.intro = Skin.CreatePageText(left, "GameFontHighlightSmall")
    left.intro:SetPoint("TOPLEFT", 30, -PAGE_TOP + 4)
    left.intro:SetPoint("RIGHT", -24, 0)
    left.listTop = Skin.CreateSectionHeader(left, "Beasts")
    left.listTop:SetPoint("TOPLEFT", left.intro, "BOTTOMLEFT", -10, -10)
    left.listTop:SetPoint("RIGHT", -20, 0)
    left.rows = {}
    view.raresLeft = left

    local right = CreateFrame("Frame", nil, view.book.right)
    right:SetAllPoints()
    right.title = Skin.CreatePageHeader(right, "right")
    right.title:SetText("Rare Beasts")
    right.listTop = CreateFrame("Frame", nil, right)
    right.listTop:SetPoint("TOPLEFT", 20, -PAGE_TOP + 6)
    right.listTop:SetPoint("RIGHT", -20, 0)
    right.listTop:SetHeight(1)
    right.rows = {}
    right.pager = CreatePager(right, function() RefreshRares() end)
    right.pager.next:SetPoint("BOTTOMRIGHT", -16, 8)
    Skin.Ink(right.pager.text)
    view.raresRight = right
end

---------------------------------------------------------------------------
-- Pages
---------------------------------------------------------------------------
local function FindFamily(name)
    for _, family in ipairs(view.families) do
        if family.name == name then return family end
    end
end

local function RefreshPage()
    local page = view.page
    view.root:SetShown(page == "root")
    view.book:SetShown(page ~= "root")
    view.familyLeft:SetShown(page == "family")
    view.familyRight:SetShown(page == "family")
    view.lookLeft:SetShown(page == "look")
    view.lookRight:SetShown(page == "look")
    view.raresLeft:SetShown(page == "rares")
    view.raresRight:SetShown(page == "rares")
    if page ~= "look" then view.lookRight.stage:SetBeast(nil) end

    if page == "root" then
        RefreshRoot()
    elseif page == "family" then
        RefreshFamilyLeft(view.family)
        RefreshFamilyRight(view.family)
    elseif page == "look" then
        RefreshLookLeft()
        RefreshLookRight()
    elseif page == "rares" then
        RefreshRares()
    end
    view.nav:SetCrumbs(Crumbs())
end

-- Re-read the collection and keep the page valid.
local function Reload()
    view.families = ns:GetDexFamilies()
    if view.page == "family" then
        view.family = FindFamily(view.familyName)
        if not view.family then view.page = "root" end
    elseif view.page == "look" then
        view.lookInfo = view.lookID and ns:GetLookInfo(view.lookID)
        if not view.lookInfo then
            view.page = "root"
        else
            view.sources = ns:GetLookSources(view.lookID)
        end
    end
end

-- Go to a page. args: { family } | { lookID, npcID, fromRares }
Show = function(page, args)
    args = args or {}
    if page == "family" then
        if view.familyName ~= args.family then view.familyRight.pager.page = 1 end
        view.familyName = args.family
    elseif page == "look" then
        if view.lookID ~= args.lookID then view.lookLeft.pager.page = 1 end
        view.lookID = args.lookID
        view.npcID = args.npcID
        view.fromRares = args.fromRares
    end
    view.page = page
    Reload()
    -- Open on the source asked for: its row's page.
    if view.page == "look" and view.npcID then
        for i, source in ipairs(view.sources) do
            if source.npcID == view.npcID then view.lookLeft.focusIndex = i end
        end
    end
    RefreshPage()
end

local function Create(parent)
    local ui = ns.DexUI
    view = CreateFrame("Frame", nil, parent)
    view.page = "root"

    -- Breadcrumbs in the window's header strip, like the Journal's nav bar.
    view.nav = Skin.CreateBreadcrumbs(view)
    view.nav:SetPoint("TOPLEFT", view, "TOPLEFT", ui.HEADER_LEFT + 12, -(ui.TITLE_HEIGHT + 12))
    view.nav:SetPoint("RIGHT", view, "RIGHT", -20, 0)

    view.inset = Skin.CreateInset(view)
    view.inset:SetPoint("TOPLEFT", view, "TOPLEFT", ui.INSET.left, -ui.BODY_TOP)
    view.inset:SetPoint("BOTTOMRIGHT", view, "BOTTOMRIGHT", -ui.INSET.right, ui.INSET.bottom)

    CreateRoot()
    view.book = Skin.CreateJournalPages(view.inset)
    view.book:SetPoint("TOPLEFT", 3, -3)
    view.book:SetPoint("BOTTOMRIGHT", -3, 3)
    CreateFamilyPages()
    CreateLookPages()
    CreateRarePages()
    return view
end

local function Refresh(_, focus)
    if focus and focus.lookID then
        Show("look", { lookID = focus.lookID, npcID = focus.npcID, fromRares = focus.fromRares })
        return
    elseif focus and focus.family then
        Show("family", { family = focus.family })
        return
    elseif focus and focus.rares then
        Show("rares")
        return
    end
    Reload()
    RefreshPage()
end

ns.DexViews.dex = { Create = Create, Refresh = Refresh, ownsHeader = true }

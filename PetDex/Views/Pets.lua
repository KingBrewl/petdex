-- Pet Care tab: looking after your pet, in one place.
--
-- Care (first bookmark): your active pet and stable on the left; the open
-- book shows what the pet needs (happiness, food, training points, level)
-- on the left page, and its model with every ability checked against the
-- best rank for its level on the right (PetCare.lua does the checking).
--
-- Ability guide (second bookmark): every pet ability by rank and the beasts
-- that teach it (Views/Training.lua), opened on an ability from the care
-- page.
local _, ns = ...

local Skin
local LIST_WIDTH = 230
local ROW_HEIGHT = 40
local CHECK_HEIGHT = 40
local ABILITY_HEIGHT = 36
local PAGE_TOP = 62
local QUEST_HIGHLIGHT = "Interface\\QuestFrame\\UI-QuestLogTitleHighlight"
local TAMED_ICON = "Interface\\Icons\\Ability_Hunter_BeastTaming"
local STATUS_ICONS = {
    good = "Interface\\RaidFrame\\ReadyCheck-Ready",
    warn = "Interface\\RaidFrame\\ReadyCheck-Waiting",
    bad = "Interface\\RaidFrame\\ReadyCheck-NotReady",
    missing = "Interface\\RaidFrame\\ReadyCheck-Waiting",
    info = "Interface\\RaidFrame\\ReadyCheck-Waiting",
}

local function ActivePetEntry()
    if not UnitExists("pet") then return end
    local char = ns.GetCharData()
    local guid = UnitGUID("pet")
    local npcID = guid and not ns.IsSecret(guid) and char.pets[guid]
    local name = ns.SafeCall(UnitName, "pet") or "Your pet"
    npcID = npcID or (name and char.petNames[name])
    return { active = true, name = name, level = ns.SafeCall(UnitLevel, "pet"),
        family = ns.SafeCall(UnitCreatureFamily, "pet"), npcID = npcID }
end

local function PetList()
    local list = {}
    local active = ActivePetEntry()
    if active then table.insert(list, active) end
    for _, pet in ipairs(ns.GetCharData().stable) do
        -- The stable lists the active pet too (slot 0 on Classic, one of the
        -- call slots on Forever); it's already first in the list.
        if not active or (pet.slot ~= 0 and pet.name ~= active.name) then
            table.insert(list, { name = pet.name, level = pet.level, family = pet.family,
                npcID = pet.npcID, icon = pet.icon, slot = pet.slot })
        end
    end
    return list
end

---------------------------------------------------------------------------
-- Rows
---------------------------------------------------------------------------
local function PetRow(view, index)
    local row = view.rows[index]
    if row then return row end
    row = CreateFrame("Button", nil, view.list)
    row:SetHeight(ROW_HEIGHT)
    row:SetHighlightTexture(QUEST_HIGHLIGHT, "ADD")
    row.selected = row:CreateTexture(nil, "BACKGROUND")
    row.selected:SetAllPoints()
    row.selected:SetTexture(QUEST_HIGHLIGHT)
    row.selected:SetBlendMode("ADD")
    row.selected:SetVertexColor(1, 0.82, 0, 0.6)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(30, 30)
    row.icon:SetPoint("LEFT", 6, 0)
    row.name = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    row.name:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 8, -1)
    row.sub = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.sub:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -3)
    row:SetScript("OnClick", function(self)
        Skin.PlaySound("select")
        view.selectedKey = self.key
        ns.DexViews.pets.Refresh(view)
    end)
    view.rows[index] = row
    return row
end

-- A line with a status icon, a title and a sentence of advice.
local function StatusLine(parent, pool, index, height)
    local line = pool[index]
    if line then return line end
    line = CreateFrame("Button", nil, parent)
    line:SetHeight(height)
    line.icon = Skin.CreateAbilityIcon(line, 22)
    line.icon:SetPoint("TOPLEFT", 4, -4)
    line.icon:EnableMouse(false)
    line.status = line:CreateTexture(nil, "OVERLAY")
    line.status:SetSize(16, 16)
    line.status:SetPoint("BOTTOMRIGHT", line.icon, "BOTTOMRIGHT", 6, -6)
    line.title = line:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    line.title:SetPoint("TOPLEFT", line.icon, "TOPRIGHT", 12, 2)
    line.title:SetPoint("RIGHT", -4, 0)
    line.title:SetJustifyH("LEFT")
    line.title:SetWordWrap(false)
    line.text = line:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    line.text:SetPoint("TOPLEFT", line.title, "BOTTOMLEFT", 0, -2)
    line.text:SetPoint("RIGHT", -4, 0)
    line.text:SetJustifyH("LEFT")
    line.text:SetJustifyV("TOP")
    line.text:SetHeight(height - 18)
    Skin.Ink(line.text, Skin.INK_SOFT)
    pool[index] = line
    return line
end

local STATUS_INK = {
    good = function() return Skin.INK_GOOD end,
    warn = function() return Skin.INK_WARN end,
    missing = function() return Skin.INK_WARN end,
    bad = function() return { 0.7, 0.05, 0.05 } end,
    info = function() return Skin.INK end,
}

---------------------------------------------------------------------------
-- Care pages
---------------------------------------------------------------------------
local function DescribePet(pet)
    local lines = {}
    local beast = pet.npcID and ns:GetBeast(pet.npcID)
    table.insert(lines, ("Level %s %s"):format(pet.level or "?", pet.family or ""))
    if beast then
        local zone = ns:GetBeastZone(beast)
        table.insert(lines, ("Tamed from %s%s"):format(beast.name, zone and (", " .. zone) or ""))
    else
        table.insert(lines, Skin.Color(Skin.INK_SOFT, "PetDex doesn't know which beast it came from."))
    end
    return lines
end

local function FillLeftPage(view, pet, care)
    local page = view.book.left
    page.title:SetText(pet.name or "?")
    page.icon.icon:SetTexture(pet.icon or (pet.active and ns.Pet.Icon()) or TAMED_ICON)
    local lines = DescribePet(pet)
    if care then
        if care.loyalty then table.insert(lines, care.loyalty) end
        if care.trainingPoints then
            table.insert(lines, ("Training points: %d of %d free"):format(care.trainingPoints.free,
                care.trainingPoints.total))
        end
        local foods = ns.Pet.FoodTypes()
        local data = care.family and ns.FamilyData and ns.FamilyData[care.family]
        if #foods == 0 and data then foods = data.diet end
        if #foods > 0 then table.insert(lines, "Eats: " .. table.concat(foods, ", ")) end
    end
    page.summary:SetText(table.concat(lines, "\n"))

    local checks = {}
    if care then
        for _, check in ipairs(care.checks) do table.insert(checks, check) end
    elseif pet.slot then
        table.insert(checks, { status = "info", title = ("In stable slot %d"):format(pet.slot),
            text = "Call it out to check its happiness and abilities.", icon = pet.icon or TAMED_ICON })
    end
    if care and #checks == 0 then
        table.insert(checks, { status = "good", title = "All good",
            text = "Nothing needs doing right now.", icon = TAMED_ICON })
    end
    page.checksHeader.text:SetText(care and care.attention > 0
        and ("Needs attention  (%d)"):format(care.attention) or "Care")
    -- Lines fit below the summary and the heading.
    local above = PAGE_TOP - 4 + page.summary:GetStringHeight() + 12 + 26 + 6
    local fit = math.max(1, math.floor((page:GetHeight() - above - 16) / CHECK_HEIGHT))
    local shown = 0
    for i, check in ipairs(checks) do
        if i > fit then break end
        shown = i
        local line = StatusLine(page, page.checks, i, CHECK_HEIGHT)
        line:ClearAllPoints()
        line:SetPoint("TOPLEFT", page.checksHeader, "BOTTOMLEFT", 8, -6 - (i - 1) * CHECK_HEIGHT)
        line:SetPoint("RIGHT", page, "RIGHT", -24, 0)
        line.icon.icon:SetTexture(check.icon or TAMED_ICON)
        line.status:SetTexture(STATUS_ICONS[check.status])
        line.title:SetText(check.title)
        Skin.Ink(line.title, STATUS_INK[check.status]())
        line.text:SetText(check.text)
        line:SetScript("OnClick", nil)
        line:Show()
    end
    for i = shown + 1, #page.checks do page.checks[i]:Hide() end
end

local function FillRightPage(view, pet, care)
    local page = view.book.right
    local width = math.max(100, page:GetWidth() - 48)
    local modelHeight = math.max(120, math.floor(page:GetHeight() * 0.42))
    page.stage:SetStageSize(width, modelHeight)
    local lookID = pet.npcID and ns:GetLooks(pet.npcID)[1]
    local info = lookID and ns:GetLookInfo(lookID)
    if info then
        page.stage:SetBeast({ npcID = pet.npcID, displayID = ns:GetSourceDisplay(lookID, pet.npcID) or info.displayID,
            state = "tamed", rarity = info.rarity, spirit = info.spirit })
        if page.stage.size then page.stage:Fit() end
    else
        page.stage:SetBeast(nil)
    end
    page.frame.name:SetText(pet.name or "")
    page.open:SetShown(lookID ~= nil)
    page.open.lookID, page.open.npcID = lookID, pet.npcID

    local abilities = care and care.abilities or {}
    page.abilitiesHeader.text:SetText(care and "Abilities" or "Abilities (call it out to check)")
    local top = 24 + modelHeight + 14 + 26
    local fit = math.max(1, math.floor((page:GetHeight() - top - 20) / ABILITY_HEIGHT))
    local shown = 0
    for i, item in ipairs(abilities) do
        if i > fit then break end
        shown = i
        local line = StatusLine(page, page.abilities, i, ABILITY_HEIGHT)
        line:ClearAllPoints()
        line:SetPoint("TOPLEFT", page.abilitiesHeader, "BOTTOMLEFT", 8, -6 - (i - 1) * ABILITY_HEIGHT)
        line:SetPoint("RIGHT", page, "RIGHT", -24, 0)
        line.icon.icon:SetTexture(item.icon or TAMED_ICON)
        line.status:SetTexture(STATUS_ICONS[item.status])
        local title
        if item.status == "missing" then
            title = item.name .. "  " .. Skin.Color(Skin.INK_WARN, "not learned")
        elseif item.status == "warn" then
            title = ("%s  Rank %d  %s"):format(item.name, item.rank, Skin.Color(Skin.INK_WARN,
                ("-> Rank %d"):format(item.best)))
        else
            title = ("%s  Rank %d"):format(item.name, item.rank)
        end
        if item.passive then title = title .. "  " .. Skin.Color(Skin.INK_SOFT, "(passive)") end
        line.title:SetText(title)
        Skin.Ink(line.title)
        line.text:SetText(item.advice or "")
        line.ability = item.name
        line:SetScript("OnClick", function(self)
            Skin.PlaySound("select")
            view.ShowGuide(self.ability)
        end)
        line:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(item.name, 1, 1, 1)
            GameTooltip:AddLine(item.advice or "", 1, 0.82, 0, true)
            GameTooltip:AddLine("Click to see every rank and the beasts that teach it.", 0.7, 0.7, 0.7, true)
            GameTooltip:Show()
        end)
        line:SetScript("OnLeave", function() GameTooltip:Hide() end)
        line:Show()
    end
    for i = shown + 1, #page.abilities do page.abilities[i]:Hide() end
    page.more:SetShown(#abilities > fit)
    page.more:SetText(("+%d more: see the ability guide"):format(#abilities - fit))
end

local function CreateCare(view)
    local ui = ns.DexUI
    local care = CreateFrame("Frame", nil, view)
    care:SetAllPoints()
    view.care = care

    local list = Skin.CreateInset(care)
    list:SetPoint("TOPLEFT", view, "TOPLEFT", ui.INSET.left, -ui.BODY_TOP)
    list:SetPoint("BOTTOMLEFT", view, "BOTTOMLEFT", ui.INSET.left, ui.INSET.bottom)
    list:SetWidth(LIST_WIDTH)
    view.list = list
    local listTitle = Skin.CreateHeading(list, "Your pets", "GameFontNormalLarge")
    listTitle:SetPoint("TOPLEFT", ui.PAD, -ui.PAD)
    listTitle.divider:SetPoint("RIGHT", list, "RIGHT", -ui.PAD, 0)
    view.listHint = list:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    view.listHint:SetPoint("BOTTOMLEFT", ui.PAD, ui.PAD)
    view.listHint:SetPoint("RIGHT", list, "RIGHT", -ui.PAD, 0)
    view.listHint:SetJustifyH("LEFT")
    view.listHint:SetText("Visit a stable master to update your stable here.")
    view.rows = {}

    local inset = Skin.CreateInset(care)
    inset:SetPoint("TOPLEFT", list, "TOPRIGHT", 2, 0)
    inset:SetPoint("BOTTOMRIGHT", view, "BOTTOMRIGHT", -ui.INSET.right, ui.INSET.bottom)
    local book = Skin.CreateJournalPages(inset)
    book:SetPoint("TOPLEFT", 3, -3)
    book:SetPoint("BOTTOMRIGHT", -3, 3)
    view.book = book

    local left = book.left
    left.title = Skin.CreatePageHeader(left, "left")
    left.title:SetPoint("LEFT", left.title.band, "LEFT", 58, 1)
    left.icon = Skin.CreateAbilityIcon(left, 30)
    left.icon:SetPoint("LEFT", left.title.band, "LEFT", 20, 0)
    left.summary = Skin.CreatePageText(left, "GameFontHighlight")
    left.summary:SetPoint("TOPLEFT", 30, -PAGE_TOP + 4)
    left.summary:SetPoint("RIGHT", -24, 0)
    left.checksHeader = Skin.CreateSectionHeader(left, "Care")
    left.checksHeader:SetPoint("TOPLEFT", left.summary, "BOTTOMLEFT", -10, -12)
    left.checksHeader:SetPoint("RIGHT", -20, 0)
    left.checks = {}

    local right = book.right
    right.stage = ns.CreateBeastStage(right, 300, 200)
    right.stage.frame:SetPoint("TOP", 0, -24)
    right.stage:EnableTurning()
    right.frame = Skin.FrameModel(right, right.stage)
    right.open = CreateFrame("Button", nil, right, "UIPanelButtonTemplate")
    right.open:SetSize(120, 20)
    right.open:SetPoint("TOPRIGHT", right.stage.frame, "TOPRIGHT", -8, -8)
    right.open:SetFrameLevel(right.frame:GetFrameLevel() + 2)
    right.open:SetText("Open in the Dex")
    right.open:SetScript("OnClick", function(self)
        if self.lookID then ns:OpenDexAt(self.lookID, self.npcID) end
    end)
    right.abilitiesHeader = Skin.CreateSectionHeader(right, "Abilities")
    right.abilitiesHeader:SetPoint("TOPLEFT", right.stage.frame, "BOTTOMLEFT", -4, -14)
    right.abilitiesHeader:SetPoint("RIGHT", -20, 0)
    right.abilities = {}
    right.more = Skin.CreatePageText(right, "GameFontHighlightSmall", Skin.INK_SOFT)
    right.more:SetPoint("BOTTOMRIGHT", -24, 12)

    view.empty = book:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    view.empty:SetPoint("CENTER")
    view.empty:SetWidth(400)
    Skin.Ink(view.empty)
end

local function RefreshCare(view)
    local ui = ns.DexUI
    local pets = PetList()
    if ns.playerClass ~= "HUNTER" then
        pets = {}
        view.empty:SetText("Only hunters have pets to look after.\n\nAnyone can still document beasts in the Dex.")
    else
        view.empty:SetText("No pet yet.\n\nAt level 10, your class trainer sends you to learn Tame Beast. Then "
            .. "target a beast at or below your level and cast it. Look in the Hunt tab for beasts near you.")
    end

    -- Keep the selection by key (active, or stable slot), else the first.
    local selected
    for i, pet in ipairs(pets) do
        pet.key = pet.active and "active" or ("slot" .. (pet.slot or i))
        if pet.key == view.selectedKey then selected = pet end
    end
    selected = selected or pets[1]
    view.selectedKey = selected and selected.key

    local y = ui.PAD + 34
    for i, pet in ipairs(pets) do
        local row = PetRow(view, i)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", view.list, "TOPLEFT", ui.PAD - 6, -y)
        row:SetPoint("RIGHT", view.list, "RIGHT", -ui.PAD + 6, 0)
        row.key = pet.key
        row.name:SetText(pet.name or "?")
        row.sub:SetText(("%s%s %s"):format(pet.active and "|cff40ff40Active|r  ·  " or "",
            pet.level and ("Level " .. pet.level) or "", pet.family or ""))
        row.icon:SetTexture(pet.icon or (pet.active and ns.Pet.Icon()) or TAMED_ICON)
        row.selected:SetShown(pet == selected)
        Skin.Stripe(row, i)
        row:Show()
        y = y + ROW_HEIGHT + 2
    end
    for i = #pets + 1, #view.rows do view.rows[i]:Hide() end

    view.empty:SetShown(selected == nil)
    view.book.left:SetShown(selected ~= nil)
    view.book.right:SetShown(selected ~= nil)
    if not selected then
        view.book.right.stage:SetBeast(nil)
        return
    end
    local care = selected.active and ns:GetPetCare() or nil
    FillLeftPage(view, selected, care)
    FillRightPage(view, selected, care)
end

---------------------------------------------------------------------------
-- View
---------------------------------------------------------------------------
local function Create(parent)
    Skin = ns.Skin
    local ui = ns.DexUI
    local view = CreateFrame("Frame", nil, parent)
    view.mode = "care"
    CreateCare(view)
    view.guide = ns.AbilityGuide.Create(view)
    view.guide:SetAllPoints()

    -- The Journal's bookmarks on the window's right edge.
    view.careTab = Skin.CreateSideTab(view, "Model", "Pet care")
    view.careTab:SetPoint("TOPLEFT", view, "TOPRIGHT", -5, -(ui.BODY_TOP + 4))
    view.guideTab = Skin.CreateSideTab(view, "Abilities", "Ability guide")
    view.guideTab:SetPoint("TOP", view.careTab, "BOTTOM", 0, 2)
    local function SetMode(mode)
        if view.mode ~= mode then Skin.PlaySound("tab") end
        view.mode = mode
        ns.DexViews.pets.Refresh(view)
    end
    view.careTab:SetScript("OnClick", function() SetMode("care") end)
    view.guideTab:SetScript("OnClick", function() SetMode("guide") end)
    -- Open the guide on one ability (from an ability line).
    function view.ShowGuide(ability)
        view.mode = "guide"
        ns.AbilityGuide.Select(view.guide, ability)
        ns.DexViews.pets.Refresh(view)
    end
    return view
end

local function Refresh(view, focus)
    if focus and focus.ability then
        view.mode = "guide"
        ns.AbilityGuide.Select(view.guide, focus.ability)
    elseif focus and focus.care then
        view.mode = "care"
    end
    view.care:SetShown(view.mode == "care")
    view.guide:SetShown(view.mode == "guide")
    view.careTab:SetSelected(view.mode == "care")
    view.guideTab:SetSelected(view.mode == "guide")
    if view.mode == "care" then
        RefreshCare(view)
    else
        view.book.right.stage:SetBeast(nil)
        ns.AbilityGuide.Refresh(view.guide)
    end
end

ns.DexViews.pets = { Create = Create, Refresh = Refresh }

-- Keep the tab current while it's open: pet summoned, dismissed, renamed,
-- fed, levelled, or the stable changed. Pet events fire often in combat,
-- so refreshes are coalesced.
local queued = false
local function Update()
    if queued or not (ns.db and ns.db.settings.tab == "pets") then return end
    queued = true
    C_Timer.After(0.5, function()
        queued = false
        ns:OnCollectionChanged()
    end)
end
for _, event in ipairs({ "UNIT_PET", "PET_STABLE_UPDATE", "UNIT_HAPPINESS", "PET_BAR_UPDATE", "UNIT_NAME_UPDATE" }) do
    ns:On(event, Update)
end

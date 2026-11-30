-- Overview tab, a home page for hunters new and old, laid out like the
-- Adventure Guide's suggested content: one large pane and two small ones.
--
--   Your pet         its model, mood, and what needs doing (Pet Care)
--   Getting started  a checklist from learning Tame Beast to a happy,
--                    trained pet, with the next step lit up
--   Your collection  totals, rares, and the Daily Tame Challenge
--
-- Recent discoveries run along the bottom.
local _, ns = ...

local Skin
local RECENT_COUNT = 4
local GOLD = { 0.9, 0.7, 0.15 }
local GREEN = { 0.25, 0.7, 0.25 }
local TAMED_ICON = "Interface\\Icons\\Ability_Hunter_BeastTaming"
local DONE_ICON = "Interface\\RaidFrame\\ReadyCheck-Ready"
local TODO_ICON = "Interface\\RaidFrame\\ReadyCheck-Waiting"
local TAME_BEAST_SPELL, BEAST_TRAINING_SPELL = 1515, 5149

local function TimeAgo(timestamp)
    local seconds = time() - timestamp
    if seconds < 60 then return "just now" end
    if seconds < 3600 then return ("%d min ago"):format(seconds / 60) end
    if seconds < 86400 then return ("%d h ago"):format(seconds / 3600) end
    return ("%d days ago"):format(seconds / 86400)
end

local function Knows(spellID)
    if IsPlayerSpell and ns.SafeCall(IsPlayerSpell, spellID) then return true end
    if IsSpellKnown and ns.SafeCall(IsSpellKnown, spellID) then return true end
    return false
end

-- Looks documented most recently, newest first (by first sighting).
local function RecentDiscoveries(limit)
    local found, seenLook = {}, {}
    for npcID, record in pairs(ns.db.beasts) do
        local discovered = ns.db.discovered[npcID]
        local inDex = ns.Beasts[npcID] or (discovered and discovered.verified)
        if record.seen and inDex then
            for _, lookID in ipairs(ns:GetLooks(npcID)) do
                if ns:GetLookStatus(lookID) then
                    table.insert(found, { lookID = lookID, npcID = npcID, time = record.seen })
                end
            end
        end
    end
    table.sort(found, function(a, b) return a.time > b.time end)
    local result = {}
    for _, entry in ipairs(found) do
        if not seenLook[entry.lookID] then
            seenLook[entry.lookID] = true
            table.insert(result, entry)
            if #result >= limit then break end
        end
    end
    return result
end

-- The new hunter's path, in order. Each: { title, text, done }.
local function GettingStarted(stats)
    local steps = {}
    local function Step(title, text, done) table.insert(steps, { title = title, text = text, done = done }) end
    local level = UnitLevel("player") or 0
    if ns.playerClass ~= "HUNTER" then
        Step("Document beasts", "Target beasts in the wild to add them to your Dex.", stats.seen >= 1)
        Step("Find a rare", "Rare beasts have one spawn point. The Dex's Rare Beasts page lists them all.",
            stats.raresSeen >= 1)
        Step("Hunters tame", "Only hunters can tame beasts, but anyone can fill in the Dex.", true)
        return steps
    end
    local char = ns.GetCharData()
    local hasPet = UnitExists("pet") or stats.tamed > 0 or #char.stable > 0
    Step("Learn Tame Beast", level < 10 and "At level 10, your class trainer starts the taming quests."
        or "Ask your class trainer about the taming quests.", Knows(TAME_BEAST_SPELL) or hasPet)
    Step("Tame your first pet", "Target a beast at or below your level and cast Tame Beast. The Hunt tab lists "
        .. "beasts near you.", hasPet)
    local happiness = UnitExists("pet") and ns.Pet.Happiness()
    Step("Keep it happy", "Use Feed Pet with food it likes. A happy pet deals 25% more damage.",
        happiness == 3 or (not UnitExists("pet") and hasPet))
    Step("Learn Beast Training", "Your trainer teaches it at level 12. It spends training points on abilities.",
        Knows(BEAST_TRAINING_SPELL) or next(char.training or {}) ~= nil)
    Step("Open Beast Training once", "Then PetDex knows the ranks you've learned and tells you what to teach.",
        next(char.training or {}) ~= nil)
    Step("Visit a stable master", "Keep more pets, and let PetDex see your stable.", char.stableVisited ~= nil)
    Step("Document 25 beasts", "Target beasts in the wild: each one you document fills in the Dex.",
        stats.seen >= 25)
    return steps
end

---------------------------------------------------------------------------
-- Panes
---------------------------------------------------------------------------
-- The Adventure Guide's pane art, or a dark panel where the client lacks it.
local function CreatePane(parent, atlas, title)
    local pane = CreateFrame("Frame", nil, parent)
    pane.bg = pane:CreateTexture(nil, "BACKGROUND")
    pane.bg:SetAllPoints()
    if not Skin.SetAtlas(pane.bg, atlas) then
        pane.bg:Hide()
        local panel = Skin.CreateFrame("Frame", pane, "panel")
        panel:SetAllPoints()
        panel:SetFrameLevel(pane:GetFrameLevel())
    end
    pane.title = pane:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    pane.title:SetPoint("TOPLEFT", 22, -20)
    pane.title:SetText(title)
    return pane
end

local function Button(parent, text, width, onClick)
    local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    button:SetSize(width, 22)
    button:SetText(text)
    button:SetScript("OnClick", function()
        Skin.PlaySound("tab")
        onClick()
    end)
    return button
end

local function CreatePetPane(view, parent)
    local pane = CreatePane(parent, "adventureguide-pane-large", "Your pet")
    pane.stage = ns.CreateBeastStage(pane, 200, 160)
    pane.stage.frame:SetPoint("TOP", 0, -52)
    pane.stage:EnableTurning()
    pane.frame = Skin.FrameModel(pane, pane.stage)
    pane.lines = pane:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    pane.lines:SetPoint("TOPLEFT", pane.stage.frame, "BOTTOMLEFT", 0, -10)
    pane.lines:SetPoint("RIGHT", -22, 0)
    pane.lines:SetJustifyH("LEFT")
    pane.lines:SetJustifyV("TOP")
    pane.lines:SetSpacing(3)
    pane.empty = pane:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    pane.empty:SetPoint("TOPLEFT", pane.title, "BOTTOMLEFT", 0, -20)
    pane.empty:SetPoint("RIGHT", -22, 0)
    pane.empty:SetJustifyH("LEFT")
    pane.empty:SetSpacing(3)
    pane.care = Button(pane, "Pet Care", 110, function() ns:OpenDexTab("pets", { care = true }) end)
    pane.care:SetPoint("BOTTOMRIGHT", -22, 18)
    pane.hunt = Button(pane, "Beasts near you", 130, function() ns:OpenDexTab("hunt") end)
    pane.hunt:SetPoint("RIGHT", pane.care, "LEFT", -6, 0)
    view.petPane = pane
end

local function CreateStartPane(view, parent)
    local pane = CreatePane(parent, "adventureguide-pane-small", "Getting started")
    pane.steps = {}
    for i = 1, 7 do
        local step = CreateFrame("Frame", nil, pane)
        step:SetHeight(18)
        step.icon = step:CreateTexture(nil, "ARTWORK")
        step.icon:SetSize(14, 14)
        step.icon:SetPoint("LEFT")
        step.text = step:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        step.text:SetPoint("LEFT", step.icon, "RIGHT", 6, 0)
        step.text:SetPoint("RIGHT")
        step.text:SetJustifyH("LEFT")
        step.text:SetWordWrap(false)
        step:SetScript("OnEnter", function(self)
            if not self.info then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(self.info.title, 1, 1, 1)
            GameTooltip:AddLine(self.info.text, 1, 0.82, 0, true)
            GameTooltip:Show()
        end)
        step:SetScript("OnLeave", function() GameTooltip:Hide() end)
        pane.steps[i] = step
    end
    pane.next = pane:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    pane.next:SetJustifyH("LEFT")
    pane.next:SetJustifyV("TOP")
    pane.next:SetSpacing(2)
    view.startPane = pane
end

local function CreateCollectionPane(view, parent)
    local pane = CreatePane(parent, "adventureguide-pane-small", "Your collection")
    local function Bar(label, color)
        local text = pane:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        text:SetText(label)
        local bar = Skin.CreateSkillBar(pane, 18, color)
        bar.label = text
        return bar
    end
    pane.seen = Bar("Looks documented", GOLD)
    pane.tamed = Bar("Looks tamed", GREEN)
    pane.rares = Bar("Rare beasts tamed", ns.RARITY_COLORS.rare)
    pane.challenge = pane:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    pane.challenge:SetJustifyH("LEFT")
    pane.dex = Button(pane, "Open the Dex", 110, function() ns:OpenDexTab("dex") end)
    pane.dex:SetPoint("BOTTOMRIGHT", -22, 16)
    pane.spin = Button(pane, "Daily Tame Challenge", 170, function() ns:OpenDexTab("challenge", { roll = true }) end)
    pane.spin:SetPoint("RIGHT", pane.dex, "LEFT", -6, 0)
    view.collectionPane = pane
end

-- Lay the panes out for the current size: large on the left, two small
-- stacked on the right, recent discoveries along the bottom.
local function Layout(view)
    local area = view.area
    local width, height = area:GetWidth(), area:GetHeight()
    local bottom = 64
    local gap = 12
    local largeWidth = math.floor((width - gap) * 0.42)
    local smallWidth = width - gap - largeWidth
    local smallHeight = math.floor((height - bottom - gap) / 2)
    local pet, start, collection = view.petPane, view.startPane, view.collectionPane
    pet:ClearAllPoints()
    pet:SetPoint("TOPLEFT")
    pet:SetSize(largeWidth, height - bottom)
    start:ClearAllPoints()
    start:SetPoint("TOPLEFT", pet, "TOPRIGHT", gap, 0)
    start:SetSize(smallWidth, smallHeight)
    collection:ClearAllPoints()
    collection:SetPoint("TOPLEFT", start, "BOTTOMLEFT", 0, -gap)
    collection:SetSize(smallWidth, smallHeight)

    pet.stage:SetStageSize(largeWidth - 44, math.max(100, math.floor((height - bottom) * 0.45)))
    if pet.stage.size then pet.stage:Fit() end

    -- Steps in two columns when there's room.
    local columns = smallWidth > 520 and 2 or 1
    local columnWidth = math.floor((smallWidth - 44 - (columns - 1) * 12) / columns)
    local perColumn = math.ceil(#start.steps / columns)
    for i, step in ipairs(start.steps) do
        local column, row = math.floor((i - 1) / perColumn), (i - 1) % perColumn
        step:ClearAllPoints()
        step:SetPoint("TOPLEFT", start.title, "BOTTOMLEFT", column * (columnWidth + 12), -10 - row * 19)
        step:SetWidth(columnWidth)
    end
    start.next:ClearAllPoints()
    start.next:SetPoint("TOPLEFT", start.title, "BOTTOMLEFT", 0, -14 - perColumn * 19)
    start.next:SetPoint("RIGHT", start, "RIGHT", -22, 0)

    -- Collection bars side by side when there's room.
    local bars = { collection.seen, collection.tamed, collection.rares }
    local barWidth = math.floor((smallWidth - 44 - 2 * 12) / 3)
    for i, bar in ipairs(bars) do
        bar.label:ClearAllPoints()
        bar.label:SetPoint("TOPLEFT", collection.title, "BOTTOMLEFT", (i - 1) * (barWidth + 12), -14)
        bar:ClearAllPoints()
        bar:SetPoint("TOPLEFT", bar.label, "BOTTOMLEFT", -2, -3)
        bar:SetWidth(barWidth)
    end
    collection.challenge:ClearAllPoints()
    collection.challenge:SetPoint("TOPLEFT", collection.seen, "BOTTOMLEFT", 2, -14)
    collection.challenge:SetPoint("RIGHT", collection, "RIGHT", -22, 0)
end

local function Create(parent)
    Skin = ns.Skin
    local ui = ns.DexUI
    local view = CreateFrame("Frame", nil, parent)
    local inset = Skin.CreateInset(view)
    inset:SetPoint("TOPLEFT", view, "TOPLEFT", ui.INSET.left, -ui.BODY_TOP)
    inset:SetPoint("BOTTOMRIGHT", view, "BOTTOMRIGHT", -ui.INSET.right, ui.INSET.bottom)
    local bg = inset:CreateTexture(nil, "BACKGROUND", nil, 1)
    bg:SetPoint("TOPLEFT", 3, -3)
    bg:SetPoint("BOTTOMRIGHT", -3, 3)
    if not Skin.SetAtlas(bg, "UI-EJ-Classic") then bg:SetColorTexture(0.09, 0.07, 0.05, 1) end

    view.area = CreateFrame("Frame", nil, inset)
    view.area:SetPoint("TOPLEFT", 16, -14)
    view.area:SetPoint("BOTTOMRIGHT", -16, 12)
    CreatePetPane(view, view.area)
    CreateStartPane(view, view.area)
    CreateCollectionPane(view, view.area)

    -- Recent discoveries along the bottom.
    local recentTitle = view.area:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    recentTitle:SetPoint("BOTTOMLEFT", 4, 40)
    recentTitle:SetText("Recent discoveries")
    view.recentEmpty = view.area:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    view.recentEmpty:SetPoint("LEFT", recentTitle, "RIGHT", 12, 0)
    view.recentEmpty:SetText("Target beasts in the wild to document them.")
    view.recent = {}
    for i = 1, RECENT_COUNT do
        local entry = Skin.CreateFrame("Button", view.area, "slot")
        entry:SetHeight(34)
        entry.name = entry:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        entry.name:SetPoint("TOPLEFT", 8, -5)
        entry.name:SetPoint("RIGHT", -8, 0)
        entry.name:SetJustifyH("LEFT")
        entry.name:SetWordWrap(false)
        entry.sub = entry:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        entry.sub:SetPoint("TOPLEFT", entry.name, "BOTTOMLEFT", 0, -2)
        entry.sub:SetPoint("RIGHT", -8, 0)
        entry.sub:SetJustifyH("LEFT")
        entry.sub:SetWordWrap(false)
        entry:SetScript("OnEnter", function(self) Skin.SetBorderColor(self, Skin.BORDER_HOVER) end)
        entry:SetScript("OnLeave", function(self) Skin.SetBorderColor(self, Skin.BORDER_GREY) end)
        entry:SetScript("OnClick", function(self)
            Skin.PlaySound("select")
            ns:OpenDexAt(self.lookID, self.npcID)
        end)
        view.recent[i] = entry
    end
    return view
end

local function RefreshPet(view)
    local pane = view.petPane
    local care = ns.playerClass == "HUNTER" and ns:GetPetCare()
    pane.stage.frame:SetShown(care ~= nil)
    pane.frame:SetShown(care ~= nil)
    pane.lines:SetShown(care ~= nil)
    pane.empty:SetShown(not care)
    if not care then
        pane.stage:SetBeast(nil)
        if ns.playerClass ~= "HUNTER" then
            pane.empty:SetText("Only hunters have pets.\n\nYou can still fill in the Dex: target beasts in the "
                .. "wild to document them, and hunt down the rares.")
        else
            local char = ns.GetCharData()
            pane.empty:SetText(#char.stable > 0
                and "Your pet is resting. Call it with Call Pet to check how it's doing."
                or "No pet yet.\n\nAt level 10, your class trainer teaches you to tame a beast. Pick one at or "
                .. "below your level: the Hunt tab lists beasts near you, and the Dex shows what each family learns.")
        end
        pane.care:SetShown(ns.playerClass == "HUNTER")
        return
    end
    pane.care:Show()
    local char = ns.GetCharData()
    local guid = UnitGUID("pet")
    local npcID = (guid and not ns.IsSecret(guid) and char.pets[guid]) or char.petNames[care.name]
    local lookID = npcID and ns:GetLooks(npcID)[1]
    local info = lookID and ns:GetLookInfo(lookID)
    if info then
        pane.stage:SetBeast({ npcID = npcID, displayID = ns:GetSourceDisplay(lookID, npcID) or info.displayID,
            state = "tamed", rarity = info.rarity, spirit = info.spirit })
    else
        pane.stage:SetBeast(nil)
    end
    pane.frame.name:SetText(care.name)
    local lines = { ("Level %s %s"):format(care.level or "?", care.family or "") }
    local todo = {}
    for _, check in ipairs(care.checks) do
        if check.status == "warn" or check.status == "bad" then
            table.insert(todo, Skin.Color(check.status == "bad" and { 1, 0.3, 0.3 } or { 1, 0.6, 0.2 }, check.title))
        end
    end
    for _, item in ipairs(care.abilities) do
        if item.status == "warn" then
            table.insert(todo, Skin.Color({ 1, 0.6, 0.2 }, ("%s Rank %d -> %d"):format(item.name, item.rank, item.best)))
        elseif item.status == "missing" then
            table.insert(todo, Skin.Color({ 1, 0.6, 0.2 }, item.name .. " not learned"))
        end
    end
    if #todo == 0 then
        table.insert(lines, Skin.Color({ 0.25, 1, 0.25 }, "All good: happy, and its abilities are up to date."))
    else
        table.insert(lines, ("Needs attention: %s"):format(table.concat(todo, ", ", 1, math.min(#todo, 4))
            .. (#todo > 4 and (" and %d more"):format(#todo - 4) or "")))
    end
    pane.lines:SetText(table.concat(lines, "\n"))
end

local function RefreshStart(view, stats)
    local pane = view.startPane
    local steps = GettingStarted(stats)
    local nextStep
    for i, step in ipairs(pane.steps) do
        local info = steps[i]
        step.info = info
        if info then
            step.icon:SetTexture(info.done and DONE_ICON or TODO_ICON)
            step.text:SetText(info.title)
            if info.done then
                step.text:SetTextColor(0.6, 0.6, 0.6)
            elseif not nextStep then
                nextStep = info
                step.text:SetTextColor(1, 0.82, 0)
            else
                step.text:SetTextColor(1, 1, 1)
            end
            step:Show()
        else
            step:Hide()
        end
    end
    pane.next:SetText(nextStep and ("Next: " .. nextStep.text) or "You know the ropes. Happy hunting!")
end

local function RefreshCollection(view, stats)
    local pane = view.collectionPane
    pane.seen:SetProgress(stats.seen, stats.total)
    pane.tamed:SetProgress(stats.tamed, stats.total)
    pane.rares:SetProgress(stats.raresTamed, stats.rares)
    local active = ns:GetActiveChallenge()
    if active then
        pane.challenge:SetText(("Tame challenge: |cffffffff%s|r, %s so far"):format(ns:ChallengeName(active),
            ns.DurationShort(time() - active.started)))
    else
        local done = #ns:GetChallengeHistory()
        pane.challenge:SetText(done > 0 and ("Daily Tame Challenges completed: %d. Roll for another?"):format(done)
            or "Feeling lucky? Roll the Daily Tame Challenge for a beast to go and tame.")
    end
end

local function RefreshRecent(view)
    local recent = RecentDiscoveries(RECENT_COUNT)
    view.recentEmpty:SetShown(#recent == 0)
    local width = view.area:GetWidth()
    local entryWidth = math.floor((width - (RECENT_COUNT - 1) * 8) / RECENT_COUNT)
    for i, entry in ipairs(view.recent) do
        local data = recent[i]
        local info = data and ns:GetLookInfo(data.lookID)
        entry:ClearAllPoints()
        entry:SetPoint("BOTTOMLEFT", view.area, "BOTTOMLEFT", (i - 1) * (entryWidth + 8), 0)
        entry:SetWidth(entryWidth)
        if info then
            local beast = ns:GetBeast(data.npcID)
            local rarity = beast and beast.rarity or info.rarity
            local color = ns.RARITY_COLORS[rarity] or ns.RARITY_COLORS.common
            entry.lookID, entry.npcID = data.lookID, data.npcID
            entry.name:SetText(beast and beast.name or info.fullName)
            entry.name:SetTextColor(color[1], color[2], color[3])
            entry.sub:SetText(("%s  ·  %s"):format(info.fullName, TimeAgo(data.time)))
            entry:Show()
        else
            entry:Hide()
        end
    end
end

local function Refresh(view)
    local stats = ns:GetStats()
    Layout(view)
    RefreshPet(view)
    RefreshStart(view, stats)
    RefreshCollection(view, stats)
    RefreshRecent(view)
end

ns.DexViews.overview = { Create = Create, Refresh = Refresh }

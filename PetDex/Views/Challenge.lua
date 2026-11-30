-- Daily Tame tab: the Daily Tame Challenge (Challenge.lua does the rules).
--
-- The roll happens full screen: the screen dims, a strip of beast cards
-- shoots past a gold marker, slows down, ticking at every card, and stops
-- on the beast you're going to tame. Its model rises below with where to
-- find it; accept the challenge, pin it, or roll again.
--
-- The tab is the home base:
--   top     a still strip of what a roll can land on
--   left    what can be rolled (options), and how many beasts that is
--   middle  your last roll, and the Roll button
--   right   the current challenge with its timer, and the ones you've done
--
-- /petdex roll (or spin) rolls.
local _, ns = ...

local Skin
local SIDE_WIDTH = 250
local HISTORY_ROWS = 8
local PREVIEW_TOP, PREVIEW_HEIGHT = 46, 156

local STRIP_CARDS = 56 -- cards in one roll
local WIN_INDEX = 50 -- the card it stops on (a few more follow it)
local LEAD_CARDS = 3 -- cards left of the marker before it starts
local ROLL_TIME = 7 -- seconds
local TICK_GAP = 0.03 -- at most one tick sound this often
local CARD_GAP = 8

local view, overlay

local function WhereText(beast)
    if not beast then return "" end
    local parts = { beast.family or "" }
    local level = ns.LevelText(beast)
    if level then table.insert(parts, "Level " .. level) end
    local zone = ns:GetBeastZone(beast)
    if zone then table.insert(parts, zone) end
    return table.concat(parts, "  ·  ")
end

-- Newer clients take colour objects, older ones SetGradientAlpha.
local function Gradient(texture, orientation, from, to)
    texture:SetColorTexture(1, 1, 1, 1)
    if CreateColor and pcall(texture.SetGradient, texture, orientation,
        CreateColor(from[1], from[2], from[3], from[4]), CreateColor(to[1], to[2], to[3], to[4])) then
        return
    end
    if texture.SetGradientAlpha and pcall(texture.SetGradientAlpha, texture, orientation,
        from[1], from[2], from[3], from[4], to[1], to[2], to[3], to[4]) then
        return
    end
    texture:SetColorTexture(to[1], to[2], to[3], (from[4] + to[4]) / 2)
end

local function EntryRarity(entry)
    if entry.rare and entry.beast then return entry.beast.rarity or "rare" end
    return entry.info and entry.info.rarity or "common"
end

local function EntryName(entry)
    return entry and ns:ChallengeName(entry) or ""
end

-- The lines under a rolled beast: what it is, where, what it teaches.
local function EntryDetails(entry)
    local lines = {}
    if entry.rare then
        local rarity = EntryRarity(entry)
        table.insert(lines, Skin.Color(ns.RARITY_COLORS[rarity] or ns.RARITY_COLORS.rare,
            (rarity == "unique" and "Unique" or "Rare") .. " beast"))
    elseif entry.beast then
        table.insert(lines, ("Tame it from %s"):format(entry.beast.name))
    end
    table.insert(lines, WhereText(entry.beast))
    local taught = ns:TaughtText(entry.npcID)
    if taught then table.insert(lines, "Teaches " .. taught) end
    return table.concat(lines, "\n")
end

local function StageBeast(entry)
    local info = entry.info
    return { npcID = entry.npcID, displayID = ns:GetSourceDisplay(entry.lookID, entry.npcID)
        or (info and info.displayID), state = "seen", rarity = EntryRarity(entry), spirit = info and info.spirit }
end

---------------------------------------------------------------------------
-- The strip: a row of beast cards behind a gold marker. One on the tab
-- (still), one full screen (rolling), at different sizes.
---------------------------------------------------------------------------
local Strip = {}
Strip.__index = Strip

-- big: the full-screen size, with larger text.
local function CreateStrip(parent, cardW, cardH, big)
    local self = setmetatable({ cardW = cardW, cardH = cardH, step = cardW + CARD_GAP, big = big,
        cards = {}, entries = {}, offset = 0 }, Strip)
    local frame = Skin.CreateFrame("Frame", parent, "panel")
    frame:SetHeight(cardH + 16)
    self.frame = frame
    local clip = CreateFrame("Frame", nil, frame)
    clip:SetPoint("TOPLEFT", 5, -5)
    clip:SetPoint("BOTTOMRIGHT", -5, 5)
    if clip.SetClipsChildren then pcall(clip.SetClipsChildren, clip, true) end
    local floor = clip:CreateTexture(nil, "BACKGROUND")
    floor:SetAllPoints()
    Gradient(floor, "VERTICAL", { 0.02, 0.02, 0.025, 1 }, { 0.09, 0.08, 0.07, 1 })
    self.clip = clip

    -- Above the cards: the edges fade to dark, and the gold marker.
    local over = CreateFrame("Frame", nil, frame)
    over:SetAllPoints(clip)
    over:SetFrameLevel(clip:GetFrameLevel() + 20)
    local fade = math.floor(cardW * 0.6)
    local leftFade = over:CreateTexture(nil, "OVERLAY")
    leftFade:SetPoint("TOPLEFT")
    leftFade:SetPoint("BOTTOMLEFT")
    leftFade:SetWidth(fade)
    Gradient(leftFade, "HORIZONTAL", { 0, 0, 0, 0.95 }, { 0, 0, 0, 0 })
    local rightFade = over:CreateTexture(nil, "OVERLAY")
    rightFade:SetPoint("TOPRIGHT")
    rightFade:SetPoint("BOTTOMRIGHT")
    rightFade:SetWidth(fade)
    Gradient(rightFade, "HORIZONTAL", { 0, 0, 0, 0 }, { 0, 0, 0, 0.95 })
    local glow = over:CreateTexture(nil, "OVERLAY", nil, 1)
    glow:SetPoint("TOP")
    glow:SetPoint("BOTTOM")
    glow:SetWidth(big and 26 or 16)
    glow:SetColorTexture(1, 0.82, 0, 0.18)
    glow:SetBlendMode("ADD")
    local marker = over:CreateTexture(nil, "OVERLAY", nil, 2)
    marker:SetPoint("TOP", 0, 6)
    marker:SetPoint("BOTTOM", 0, -6)
    marker:SetWidth(big and 4 or 3)
    marker:SetColorTexture(1, 0.82, 0, 1)
    self.flash = over:CreateTexture(nil, "OVERLAY", nil, 3)
    self.flash:SetAllPoints()
    self.flash:SetColorTexture(1, 0.82, 0, 0.25)
    self.flash:SetBlendMode("ADD")
    self.flash:SetAlpha(0)
    self.empty = over:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    self.empty:SetPoint("CENTER")
    self.empty:SetText("Nothing to roll for")
    self.empty:Hide()

    frame:SetScript("OnUpdate", function(_, elapsed) self:OnUpdate(elapsed) end)
    clip:SetScript("OnSizeChanged", function() self:Place(self.offset) end)
    return self
end

function Strip:Card(index)
    local card = self.cards[index]
    if card then return card end
    local w, h = self.cardW, self.cardH
    card = Skin.CreateFrame("Frame", self.clip, "slot")
    card:SetSize(w, h)
    -- The rarity glow rising from the bottom, and the bar under it.
    card.glow = card:CreateTexture(nil, "ARTWORK", nil, 1)
    card.glow:SetPoint("BOTTOMLEFT", 3, 3)
    card.glow:SetPoint("BOTTOMRIGHT", -3, 3)
    card.glow:SetHeight(h * 0.6)
    card.bar = card:CreateTexture(nil, "ARTWORK", nil, 2)
    card.bar:SetPoint("BOTTOMLEFT", 3, 3)
    card.bar:SetPoint("BOTTOMRIGHT", -3, 3)
    card.bar:SetHeight(self.big and 7 or 5)
    card.icon = card:CreateTexture(nil, "ARTWORK", nil, 3)
    local iconSize = math.floor(w * 0.47)
    card.icon:SetSize(iconSize, iconSize)
    card.icon:SetPoint("TOP", 0, -math.floor(h * 0.1))
    card.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    card.name = card:CreateFontString(nil, "OVERLAY", self.big and "GameFontHighlightLarge" or "GameFontHighlightSmall")
    card.name:SetPoint("TOP", card.icon, "BOTTOM", 0, self.big and -12 or -8)
    card.name:SetWidth(w - 16)
    card.name:SetHeight(self.big and 44 or 26)
    card.name:SetJustifyV("TOP")
    card.family = card:CreateFontString(nil, "OVERLAY", self.big and "GameFontNormal" or "GameFontDisableSmall")
    card.family:SetPoint("BOTTOM", 0, self.big and 20 or 13)
    card.family:SetWidth(w - 12)
    card.family:SetWordWrap(false)
    card.flash = card:CreateTexture(nil, "OVERLAY")
    card.flash:SetAllPoints()
    card.flash:SetColorTexture(1, 0.82, 0, 1)
    card.flash:SetBlendMode("ADD")
    card.flash:SetAlpha(0)
    self.cards[index] = card
    return card
end

function Strip:Fill(card, entry)
    local rarity = EntryRarity(entry)
    local color = ns.RARITY_COLORS[rarity] or ns.RARITY_COLORS.common
    local family = entry.beast and entry.beast.family
    local data = family and ns.FamilyData and ns.FamilyData[family]
    card.icon:SetTexture(data and data.icon or "Interface\\Icons\\Ability_Hunter_BeastTaming")
    card.name:SetText(EntryName(entry))
    card.family:SetText(entry.rare and ((rarity == "unique" and "Unique " or "Rare ") .. (family or "")) or (family or ""))
    card.bar:SetColorTexture(color[1], color[2], color[3], 1)
    Gradient(card.glow, "VERTICAL", { color[1], color[2], color[3], 0.4 }, { color[1], color[2], color[3], 0 })
    Skin.SetBorderColor(card, Skin.BORDER_GREY)
    card:SetAlpha(1)
    card.flash:SetAlpha(0)
end

-- Place every card for an offset (pixels scrolled). Cards off the strip
-- are hidden; the strip also clips them where the client can.
function Strip:Place(offset)
    self.offset = offset
    local width = self.clip:GetWidth()
    local center = width / 2
    for i, card in ipairs(self.cards) do
        local x = center - self.cardW / 2 + (i - 1) * self.step - offset
        if i > #self.entries or x > width or x + self.cardW < 0 then
            card:Hide()
        else
            card:ClearAllPoints()
            card:SetPoint("LEFT", self.clip, "LEFT", x, 0)
            card:Show()
        end
    end
end

-- Fill the strip with random beasts from the pool; winner at WIN_INDEX.
function Strip:Build(pool, winner)
    self.entries = {}
    self.empty:SetShown(#pool == 0)
    if #pool > 0 then
        for i = 1, STRIP_CARDS do
            self.entries[i] = pool[math.random(#pool)]
        end
        if winner then self.entries[WIN_INDEX] = winner end
    end
    for i, entry in ipairs(self.entries) do
        self:Fill(self:Card(i), entry)
    end
    self.landed = nil
    self:Place(LEAD_CARDS * self.step)
end

-- Roll: fast at first, easing out to a stop somewhere inside the winning
-- card (not always dead centre). onLand(entry) when it stops.
function Strip:Roll(pool, onLand)
    self:Build(pool, pool[math.random(#pool)])
    self.startOffset = LEAD_CARDS * self.step
    local slack = math.floor(self.cardW * 0.42)
    self.endOffset = (WIN_INDEX - 1) * self.step + math.random(-slack, slack)
    self.time, self.lastCard, self.lastTick = 0, nil, nil
    self.onLand = onLand
    self.rolling = true
    Skin.PlaySound("spin")
end

-- Stop now on the winner (the roll was skipped or closed).
function Strip:Finish()
    if not self.rolling then return end
    self.time = ROLL_TIME
    self:OnUpdate(0)
end

local function EaseOut(t)
    return 1 - (1 - t) ^ 4 -- quartic: a hard start and a long slow finish
end

function Strip:OnUpdate(elapsed)
    if self.flash:GetAlpha() > 0 then
        self.flash:SetAlpha(math.max(0, self.flash:GetAlpha() - elapsed * 1.2))
    end
    local landed = self.landed
    if landed and landed.flash:GetAlpha() > 0 then
        landed.flash:SetAlpha(math.max(0, landed.flash:GetAlpha() - elapsed * 0.8))
    end
    if not self.rolling then return end
    self.time = self.time + elapsed
    local t = math.min(1, self.time / ROLL_TIME)
    local offset = self.startOffset + (self.endOffset - self.startOffset) * EaseOut(t)
    self:Place(offset)
    -- A tick each time a new card passes the marker.
    local under = math.floor((offset + self.cardW / 2) / self.step)
    if under ~= self.lastCard then
        self.lastCard = under
        if t < 1 and self.time - (self.lastTick or -1) >= TICK_GAP then
            self.lastTick = self.time
            Skin.PlaySound("tick")
        end
    end
    if t >= 1 then
        self.rolling = false
        Skin.PlaySound("land")
        for i, card in ipairs(self.cards) do
            if i == WIN_INDEX then
                Skin.SetBorderColor(card, Skin.BORDER_GOLD)
                card.flash:SetAlpha(0.6)
                self.landed = card
            else
                card:SetAlpha(0.45)
            end
        end
        self.flash:SetAlpha(1)
        if self.onLand then self.onLand(self.entries[WIN_INDEX]) end
    end
end

---------------------------------------------------------------------------
-- The tab's last roll
---------------------------------------------------------------------------
local function ShowResult(entry)
    view.result = entry
    if not entry then
        view.stage:SetBeast(nil)
        view.modelFrame.name:SetText("")
        view.details:SetText("No roll yet today. Feeling lucky?")
        view.accept:Hide()
        view.pin:Hide()
        return
    end
    view.stage:SetBeast(StageBeast(entry))
    view.modelFrame.name:SetText(EntryName(entry))
    view.details:SetText(EntryDetails(entry))
    view.accept:SetShown(not view.accepted)
    view.pin:SetShown(entry.beast and (entry.beast.spawns or 0) > 0 and entry.beast.map ~= nil)
end

local function Accept(entry)
    if not entry then return end
    ns:StartChallenge(entry)
    Skin.PlaySound("pin")
    view.accepted = true
    view.accept:Hide()
end

local function Pin(entry)
    if entry and entry.beast then
        ns:PinLook({ beast = entry.beast, label = entry.beast.name, status = "seen" })
    end
end

---------------------------------------------------------------------------
-- Full screen roll
---------------------------------------------------------------------------
local Roll

local function ShowReveal(entry)
    overlay.result = entry
    overlay.reveal:Show()
    overlay.reveal:SetAlpha(0)
    overlay.revealFade = 0
    overlay.stage:SetBeast(StageBeast(entry))
    overlay.modelFrame.name:SetText(EntryName(entry))
    overlay.details:SetText(EntryDetails(entry))
    overlay.status:SetText("")
    overlay.accept:Show()
    overlay.pin:SetShown(entry.beast and (entry.beast.spawns or 0) > 0 and entry.beast.map ~= nil)
    overlay.again:Show()
end

local function CreateOverlay()
    overlay = CreateFrame("Frame", "PetDexDailyTame", UIParent)
    overlay:SetAllPoints(UIParent)
    overlay:SetFrameStrata("FULLSCREEN_DIALOG")
    overlay:EnableMouse(true)
    overlay:Hide()
    table.insert(UISpecialFrames, "PetDexDailyTame") -- Escape closes it
    local dim = overlay:CreateTexture(nil, "BACKGROUND")
    dim:SetAllPoints()
    dim:SetColorTexture(0, 0, 0, 0.88)
    -- The Journal's Classic art, faintly, behind it all.
    local art = overlay:CreateTexture(nil, "BACKGROUND", nil, 1)
    art:SetPoint("CENTER")
    art:SetSize(1180, 640)
    if Skin.SetAtlas(art, "UI-EJ-Classic") then art:SetAlpha(0.35) else art:Hide() end

    local close = CreateFrame("Button", nil, overlay, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -30, -30)
    close:SetScale(1.4)
    close:SetScript("OnClick", function() overlay:Hide() end)

    -- The strip is the show: big, and in the middle of the screen.
    overlay.strip = CreateStrip(overlay, 230, 260, true)
    overlay.strip.frame:SetPoint("LEFT", 40, 0)
    overlay.strip.frame:SetPoint("RIGHT", -40, 0)
    overlay.strip.frame:SetPoint("CENTER", 0, 20)

    -- Title and status just above it.
    overlay.subtitle = overlay:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
    overlay.subtitle:SetPoint("BOTTOM", overlay.strip.frame, "TOP", 0, 16)
    local title = overlay:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
    title:SetPoint("BOTTOM", overlay.subtitle, "TOP", 0, 10)
    title:SetText("Daily Tame Challenge")
    if _G.QuestFont_Super_Huge then pcall(title.SetFontObject, title, "QuestFont_Super_Huge") end
    title:SetTextColor(1, 0.82, 0)

    -- The beast it lands on: a compact bar near the bottom.
    local reveal = CreateFrame("Frame", nil, overlay)
    reveal:SetPoint("BOTTOM", 0, 36)
    reveal:SetSize(640, 150)
    reveal:Hide()
    overlay.reveal = reveal
    overlay.stage = ns.CreateBeastStage(reveal, 170, 150)
    overlay.stage.frame:SetPoint("LEFT", 0, 0)
    overlay.stage:EnableTurning()
    overlay.modelFrame = Skin.FrameModel(reveal, overlay.stage)
    overlay.details = reveal:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    overlay.details:SetPoint("TOPLEFT", overlay.stage.frame, "TOPRIGHT", 20, -6)
    overlay.details:SetPoint("RIGHT", reveal, "RIGHT", 0, 0)
    overlay.details:SetJustifyH("LEFT")
    overlay.details:SetJustifyV("TOP")
    overlay.details:SetSpacing(3)
    overlay.status = reveal:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    overlay.status:SetPoint("TOPLEFT", overlay.details, "BOTTOMLEFT", 0, -10)

    local function Button(text, width, onClick)
        local button = CreateFrame("Button", nil, reveal, "UIPanelButtonTemplate")
        button:SetSize(width, 24)
        button:SetText(text)
        button:SetScript("OnClick", onClick)
        return button
    end
    overlay.accept = Button("Accept challenge", 150, function()
        Accept(overlay.result)
        overlay.accept:Hide()
        overlay.status:SetText("Challenge accepted! Good hunting.")
    end)
    overlay.accept:SetPoint("BOTTOMLEFT", overlay.stage.frame, "BOTTOMRIGHT", 20, 4)
    overlay.pin = Button("Show on map", 120, function()
        Pin(overlay.result)
        overlay:Hide()
    end)
    overlay.pin:SetPoint("LEFT", overlay.accept, "RIGHT", 6, 0)
    overlay.again = Button("Roll again", 110, function() Roll() end)
    overlay.again:SetPoint("LEFT", overlay.pin, "RIGHT", 6, 0)

    overlay:SetScript("OnUpdate", function(_, elapsed)
        if overlay.revealFade then
            overlay.revealFade = overlay.revealFade + elapsed * 2.5
            reveal:SetAlpha(math.min(1, overlay.revealFade))
            if overlay.revealFade >= 1 then overlay.revealFade = nil end
        end
    end)
    -- Closed mid-roll: stop on the winner, so the roll still counts.
    overlay:SetScript("OnHide", function()
        overlay.strip:Finish()
        Skin.PlaySound("close")
    end)
end

-- Roll full screen. The result lands on the tab too.
Roll = function()
    if not overlay then CreateOverlay() end
    if overlay.strip.rolling then return end
    local pool = ns:GetChallengePool()
    overlay:Show()
    overlay.reveal:Hide()
    overlay.stage:SetBeast(nil)
    if #pool == 0 then
        overlay.strip:Build(pool)
        overlay.subtitle:SetText("Nothing to roll for: every beast these options allow is tamed, or none are "
            .. "documented yet. Change the options on the Daily Tame tab.")
        return
    end
    overlay.subtitle:SetText(("Rolling for one of %d beasts..."):format(#pool))
    if view then
        view.accepted = false
        view.accept:Hide()
    end
    overlay.strip:Roll(pool, function(entry)
        overlay.subtitle:SetText("Today's beast:")
        ShowReveal(entry)
        if view then ShowResult(entry) end
    end)
end
ns.RollDailyTame = function() Roll() end

---------------------------------------------------------------------------
-- Tab
---------------------------------------------------------------------------
local function UpdatePoolCount()
    local count = #ns:GetChallengePool()
    view.poolCount:SetText(("%d %s to roll for"):format(count, count == 1 and "beast" or "beasts"))
end

-- A still strip of what a roll can land on. Rebuilt only when it's empty
-- or the options change (rebuild), so other refreshes don't reshuffle it.
local function ShowPreview(rebuild)
    if not rebuild and #view.preview.entries > 0 then return end
    view.preview:Build(ns:GetChallengePool())
end

local function CreateOption(parent, anchor, key, label, tooltip)
    local check = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    check:SetSize(26, 26)
    check:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -6)
    local text = check.text or check.Text or parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    text:ClearAllPoints()
    text:SetPoint("LEFT", check, "RIGHT", 2, 1)
    text:SetFontObject("GameFontHighlight")
    text:SetText(label)
    check:SetScript("OnClick", function(self)
        ns:GetChallengeOptions()[key] = self:GetChecked() and true or false
        Skin.PlaySound("select")
        UpdatePoolCount()
        ShowPreview(true)
    end)
    check:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(label, 1, 1, 1)
        GameTooltip:AddLine(tooltip, 1, 0.82, 0, true)
        GameTooltip:Show()
    end)
    check:SetScript("OnLeave", function() GameTooltip:Hide() end)
    check.key = key
    return check
end

local function RefreshActive()
    local active = ns:GetActiveChallenge()
    view.activeName:SetText(active and ns:ChallengeName(active) or "No challenge yet")
    if active then
        local beast = ns:GetBeast(active.npcID)
        view.activeInfo:SetText(("%s\n%s"):format(beast and ("Tame it from " .. beast.name) or "",
            WhereText(beast)))
    else
        view.activeInfo:SetText("Roll, then accept the beast it lands on.")
    end
    view.timer:SetShown(active ~= nil)
    view.activeDex:SetShown(active ~= nil)
    view.giveUp:SetShown(active ~= nil)

    local history = ns:GetChallengeHistory()
    for i = 1, HISTORY_ROWS do
        local row = view.history[i]
        local done = history[i]
        if done then
            row.name:SetText(ns:ChallengeName(done))
            row.time:SetText(ns.DurationShort(done.finished - done.started))
            row:Show()
        else
            row:Hide()
        end
    end
    view.historyEmpty:SetShown(#history == 0)
    view.historyTitle:SetText(#history > 0 and ("Completed  (%d)"):format(#history) or "Completed")
end

local function Create(parent)
    Skin = ns.Skin
    local ui = ns.DexUI
    view = CreateFrame("Frame", nil, parent)
    local inset = Skin.CreateInset(view)
    inset:SetPoint("TOPLEFT", view, "TOPLEFT", ui.INSET.left, -ui.BODY_TOP)
    inset:SetPoint("BOTTOMRIGHT", view, "BOTTOMRIGHT", -ui.INSET.right, ui.INSET.bottom)
    local bg = inset:CreateTexture(nil, "BACKGROUND", nil, 1)
    bg:SetPoint("TOPLEFT", 3, -3)
    bg:SetPoint("BOTTOMRIGHT", -3, 3)
    if not Skin.SetAtlas(bg, "UI-EJ-Classic") then bg:SetColorTexture(0.09, 0.07, 0.05, 1) end

    local title = inset:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
    title:SetPoint("TOP", 0, -12)
    title:SetText("Daily Tame Challenge")
    view.preview = CreateStrip(inset, 124, PREVIEW_HEIGHT - 16)
    view.preview.frame:SetPoint("TOPLEFT", 14, -PREVIEW_TOP)
    view.preview.frame:SetPoint("TOPRIGHT", -14, -PREVIEW_TOP)
    local below = PREVIEW_TOP + PREVIEW_HEIGHT + 12

    -- Left: options.
    local options = Skin.CreateFrame("Frame", inset, "panel")
    options:SetPoint("TOPLEFT", 14, -below)
    options:SetPoint("BOTTOMLEFT", 14, 14)
    options:SetWidth(SIDE_WIDTH)
    local optionsTitle = Skin.CreateHeading(options, "What can be rolled", "GameFontNormalLarge")
    optionsTitle:SetPoint("TOPLEFT", 16, -16)
    optionsTitle.divider:SetPoint("RIGHT", options, "RIGHT", -16, 0)
    view.options = {}
    local anchor = optionsTitle
    for _, option in ipairs({
        { "seenOnly", "Only beasts I've documented", "Beasts you've already targeted in the wild." },
        { "levelOnly", "Only beasts I can tame now", "Beasts at or below your level." },
        { "rares", "Include rare beasts", "Rare and unique beasts you haven't tamed, each on its own." },
    }) do
        local check = CreateOption(options, anchor, option[1], option[2], option[3])
        if anchor == optionsTitle then
            check:ClearAllPoints()
            check:SetPoint("TOPLEFT", optionsTitle, "BOTTOMLEFT", -4, -14)
        end
        table.insert(view.options, check)
        anchor = check
    end
    view.poolCount = options:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    view.poolCount:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 4, -14)

    -- Right: the current challenge and the finished ones.
    local side = Skin.CreateFrame("Frame", inset, "panel")
    side:SetPoint("TOPRIGHT", -14, -below)
    side:SetPoint("BOTTOMRIGHT", -14, 14)
    side:SetWidth(SIDE_WIDTH + 20)
    local activeTitle = Skin.CreateHeading(side, "Current challenge", "GameFontNormalLarge")
    activeTitle:SetPoint("TOPLEFT", 16, -16)
    activeTitle.divider:SetPoint("RIGHT", side, "RIGHT", -16, 0)
    view.activeName = side:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    view.activeName:SetPoint("TOPLEFT", activeTitle, "BOTTOMLEFT", 0, -14)
    view.activeName:SetPoint("RIGHT", side, "RIGHT", -16, 0)
    view.activeName:SetJustifyH("LEFT")
    view.activeName:SetTextColor(1, 1, 1)
    view.activeInfo = side:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    view.activeInfo:SetPoint("TOPLEFT", view.activeName, "BOTTOMLEFT", 0, -4)
    view.activeInfo:SetPoint("RIGHT", side, "RIGHT", -16, 0)
    view.activeInfo:SetJustifyH("LEFT")
    view.activeInfo:SetSpacing(2)
    view.timer = side:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
    view.timer:SetPoint("TOPLEFT", view.activeInfo, "BOTTOMLEFT", 0, -8)
    view.activeDex = CreateFrame("Button", nil, side, "UIPanelButtonTemplate")
    view.activeDex:SetSize(110, 22)
    view.activeDex:SetPoint("TOPLEFT", view.timer, "BOTTOMLEFT", -2, -8)
    view.activeDex:SetText("Show in Dex")
    view.activeDex:SetScript("OnClick", function()
        local active = ns:GetActiveChallenge()
        if active then ns:OpenDexAt(active.lookID, active.npcID) end
    end)
    view.giveUp = CreateFrame("Button", nil, side, "UIPanelButtonTemplate")
    view.giveUp:SetSize(90, 22)
    view.giveUp:SetPoint("LEFT", view.activeDex, "RIGHT", 6, 0)
    view.giveUp:SetText("Give up")
    view.giveUp:SetScript("OnClick", function() ns:AbandonChallenge() end)
    -- The clock ticks while the tab is open.
    side:SetScript("OnUpdate", function(self, elapsed)
        self.elapsed = (self.elapsed or 1) + elapsed
        if self.elapsed < 0.5 then return end
        self.elapsed = 0
        local active = ns:GetActiveChallenge()
        if active then view.timer:SetText(ns.DurationShort(time() - active.started)) end
    end)

    view.historyTitle = Skin.CreateHeading(side, "Completed")
    view.historyTitle:SetPoint("TOPLEFT", activeTitle, "BOTTOMLEFT", 0, -150)
    view.historyTitle.divider:SetPoint("RIGHT", side, "RIGHT", -16, 0)
    view.historyEmpty = side:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    view.historyEmpty:SetPoint("TOPLEFT", view.historyTitle, "BOTTOMLEFT", 0, -12)
    view.historyEmpty:SetText("No challenges completed yet.")
    view.history = {}
    for i = 1, HISTORY_ROWS do
        local row = CreateFrame("Frame", nil, side)
        row:SetHeight(18)
        row:SetPoint("TOPLEFT", view.historyTitle, "BOTTOMLEFT", -6, -8 - (i - 1) * 18)
        row:SetPoint("RIGHT", side, "RIGHT", -10, 0)
        Skin.Stripe(row, i)
        row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.name:SetPoint("LEFT", 6, 0)
        row.name:SetPoint("RIGHT", -70, 0)
        row.name:SetJustifyH("LEFT")
        row.name:SetWordWrap(false)
        row.time = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        row.time:SetPoint("RIGHT", -6, 0)
        view.history[i] = row
    end

    -- Middle: your last roll, and the Roll button.
    local middle = CreateFrame("Frame", nil, inset)
    middle:SetPoint("TOPLEFT", options, "TOPRIGHT", 14, 0)
    middle:SetPoint("BOTTOMRIGHT", side, "BOTTOMLEFT", -14, 0)
    view.middle = middle
    view.stage = ns.CreateBeastStage(middle, 300, 200)
    view.stage.frame:SetPoint("TOP", 0, 0)
    view.stage:EnableTurning()
    view.modelFrame = Skin.FrameModel(middle, view.stage)
    view.details = middle:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    view.details:SetPoint("TOP", view.stage.frame, "BOTTOM", 0, -8)
    view.details:SetWidth(420)
    view.details:SetSpacing(2)

    view.rollButton = CreateFrame("Button", nil, middle, "UIPanelButtonTemplate")
    view.rollButton:SetSize(170, 32)
    view.rollButton:SetPoint("BOTTOM", 0, 4)
    view.rollButton:SetText("Roll!")
    if view.rollButton:GetFontString() then view.rollButton:GetFontString():SetFontObject("GameFontNormalLarge") end
    view.rollButton:SetScript("OnClick", function() Roll() end)
    view.accept = CreateFrame("Button", nil, middle, "UIPanelButtonTemplate")
    view.accept:SetSize(150, 24)
    view.accept:SetPoint("BOTTOMLEFT", view.rollButton, "TOP", 3, 8)
    view.accept:SetText("Accept challenge")
    view.accept:SetScript("OnClick", function() Accept(view.result) end)
    view.pin = CreateFrame("Button", nil, middle, "UIPanelButtonTemplate")
    view.pin:SetSize(110, 24)
    view.pin:SetPoint("BOTTOMRIGHT", view.rollButton, "TOP", -3, 8)
    view.pin:SetText("Show on map")
    view.pin:SetScript("OnClick", function() Pin(view.result) end)
    ShowResult(nil)
    return view
end

local function Refresh(_, focus)
    -- The model gets what's left above the details and buttons.
    local middle = view.middle
    local width = math.max(160, math.min(440, middle:GetWidth()))
    local height = math.max(100, middle:GetHeight() - 8 - 52 - 32 - 40)
    view.stage:SetStageSize(width, height)
    if view.stage.size then view.stage:Fit() end
    local options = ns:GetChallengeOptions()
    for _, check in ipairs(view.options) do check:SetChecked(options[check.key]) end
    UpdatePoolCount()
    RefreshActive()
    ShowPreview()
    if focus and focus.roll then Roll() end
end

ns.DexViews.challenge = { Create = Create, Refresh = Refresh }

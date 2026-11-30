-- Native look and sound: backdrops, bars, buttons and UI sounds built from
-- art and sounds the game itself uses, so PetDex feels like part of the UI.
local _, ns = ...

local Skin = {}
ns.Skin = Skin

local BACKDROP_TEMPLATE = BackdropTemplateMixin and "BackdropTemplate" or nil

-- Backdrop styles. Every file here ships with the game.
local BACKDROPS = {
    -- Dark panel with a tooltip border: sections, boxes, toasts.
    panel = {
        bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true, tileSize = 32, edgeSize = 14,
        insets = { left = 3, right = 3, top = 3, bottom = 3 },
    },
    -- Item-slot-like tile: a border that takes a colour (rarity, selection).
    slot = {
        bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true, tileSize = 16, edgeSize = 12,
        insets = { left = 3, right = 3, top = 3, bottom = 3 },
    },
    -- The classic gold dialog frame (fallback window border).
    dialog = {
        bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
        edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
        tile = true, tileSize = 32, edgeSize = 32,
        insets = { left = 11, right = 12, top = 12, bottom = 11 },
    },
}

Skin.BORDER_GREY = { 0.45, 0.45, 0.45 }
Skin.BORDER_GOLD = { 1, 0.82, 0 }
Skin.BORDER_HOVER = { 0.75, 0.75, 0.75 }

-- CreateFrame with the backdrop template where the client needs one.
function Skin.CreateFrame(frameType, parent, style, name, template)
    local templates = template
    if BACKDROP_TEMPLATE then
        templates = template and (template .. "," .. BACKDROP_TEMPLATE) or BACKDROP_TEMPLATE
    end
    local frame = CreateFrame(frameType or "Frame", name, parent, templates)
    if style then
        Skin.SetBackdrop(frame, style)
    end
    return frame
end

function Skin.SetBackdrop(frame, style)
    if not frame.SetBackdrop then return end
    frame:SetBackdrop(BACKDROPS[style])
    if style == "slot" then
        -- The tooltip background is white art that the game tints dark.
        frame:SetBackdropColor(0.04, 0.04, 0.05, 0.92)
    else
        frame:SetBackdropColor(1, 1, 1, 1)
    end
    local grey = Skin.BORDER_GREY
    frame:SetBackdropBorderColor(grey[1], grey[2], grey[3], 1)
end

function Skin.SetBorderColor(frame, color)
    if frame.SetBackdropBorderColor then
        frame:SetBackdropBorderColor(color[1], color[2], color[3], 1)
    end
end

-- A recessed panel like the ones inside Blizzard's own windows
-- (InsetFrameTemplate), or a dark panel where the client lacks it.
function Skin.CreateInset(parent)
    local ok, inset = pcall(CreateFrame, "Frame", nil, parent, "InsetFrameTemplate")
    if ok and inset then
        return inset
    end
    return Skin.CreateFrame("Frame", parent, "panel")
end

-- Put a slot-style border behind a beast stage. The stage is raised above
-- the border so the border's background can't cover it.
function Skin.FrameStage(parent, stage)
    local border = Skin.CreateFrame("Frame", parent, "slot")
    border:SetPoint("TOPLEFT", stage.frame, "TOPLEFT", -4, 4)
    border:SetPoint("BOTTOMRIGHT", stage.frame, "BOTTOMRIGHT", 4, -4)
    local level = parent:GetFrameLevel()
    border:SetFrameLevel(level + 1)
    stage.frame:SetFrameLevel(level + 3)
    stage.model:SetFrameLevel(level + 4)
    return border
end

-- A status bar in the game's own bar texture, on a dark track.
function Skin.CreateBar(parent, height, color)
    local bar = CreateFrame("StatusBar", nil, parent)
    bar:SetHeight(height)
    bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
    bar:SetStatusBarColor(color[1], color[2], color[3])
    bar:SetMinMaxValues(0, 1)
    local track = bar:CreateTexture(nil, "BACKGROUND")
    track:SetAllPoints()
    track:SetColorTexture(0, 0, 0, 0.55)
    return bar
end

-- A progress bar like the character window's Skills and Reputation bars:
-- the skill bar texture in a thin slot border, with text centred on it
-- (bar.text). Fill and text are set with bar:SetProgress(value, max).
function Skin.CreateSkillBar(parent, height, color)
    local holder = Skin.CreateFrame("Frame", parent, "slot")
    holder:SetHeight(height)
    local bar = CreateFrame("StatusBar", nil, holder)
    bar:SetPoint("TOPLEFT", 3, -3)
    bar:SetPoint("BOTTOMRIGHT", -3, 3)
    bar:SetStatusBarTexture("Interface\\PaperDollInfoFrame\\UI-Character-Skills-Bar")
    bar:SetStatusBarColor(color[1], color[2], color[3])
    bar:SetMinMaxValues(0, 1)
    local track = bar:CreateTexture(nil, "BACKGROUND")
    track:SetAllPoints()
    track:SetTexture("Interface\\PaperDollInfoFrame\\UI-Character-Skills-Bar")
    track:SetVertexColor(color[1] * 0.25, color[2] * 0.25, color[3] * 0.25, 0.8)
    holder.text = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    holder.text:SetPoint("CENTER", 0, 1)
    holder.bar = bar
    function holder:SetProgress(value, max, label)
        bar:SetValue(max > 0 and value / max or 0)
        self.text:SetText(label or ("%d / %d"):format(value, max))
    end
    return holder
end

-- A section heading in gold with the quest log's divider ornament under it.
function Skin.CreateHeading(parent, text, template)
    local heading = parent:CreateFontString(nil, "OVERLAY", template or "GameFontNormal")
    heading:SetText(text)
    local divider = parent:CreateTexture(nil, "ARTWORK")
    divider:SetTexture("Interface\\QuestFrame\\UI-HorizontalBreak")
    divider:SetHeight(12)
    divider:SetPoint("TOPLEFT", heading, "BOTTOMLEFT", -6, -1)
    heading.divider = divider
    return heading
end

-- A column heading button like the Who list's (WhoFrameColumnHeaderTemplate),
-- or plain gold text where the client lacks it.
local headerCount = 0
function Skin.CreateColumnHeader(parent, text, width)
    headerCount = headerCount + 1
    local ok, header = pcall(CreateFrame, "Button", "PetDexColumnHeader" .. headerCount, parent,
        "WhoFrameColumnHeaderTemplate")
    if ok and header then
        header:SetText(text)
        if WhoFrameColumn_SetWidth then
            pcall(WhoFrameColumn_SetWidth, header, width)
        else
            header:SetWidth(width)
        end
        header:Disable() -- headings only; the list has a fixed order
        local fontString = header:GetFontString()
        if fontString then fontString:SetTextColor(1, 0.82, 0) end
        return header
    end
    local plain = CreateFrame("Frame", nil, parent)
    plain:SetSize(width, 20)
    local label = plain:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    label:SetPoint("LEFT", 6, 0)
    label:SetText(text)
    return plain
end

-- Alternating row shading, as in Blizzard's long lists.
function Skin.Stripe(row, index)
    if not row.stripe then
        row.stripe = row:CreateTexture(nil, "BACKGROUND")
        row.stripe:SetAllPoints()
        row.stripe:SetColorTexture(1, 1, 1, 0.04)
    end
    row.stripe:SetShown(index % 2 == 0)
end

-- The spellbook's round previous/next page buttons. direction: "Prev"/"Next".
function Skin.CreatePageButton(parent, direction)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(32, 32)
    local base = "Interface\\Buttons\\UI-SpellbookIcon-" .. direction .. "Page-"
    button:SetNormalTexture(base .. "Up")
    button:SetPushedTexture(base .. "Down")
    button:SetDisabledTexture(base .. "Disabled")
    button:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
    return button
end

-- UI sounds by purpose; the first SOUNDKIT entry this client knows plays.
local SOUNDS = {
    open = { "IG_SPELLBOOK_OPEN", "IG_CHARACTER_INFO_OPEN" },
    close = { "IG_SPELLBOOK_CLOSE", "IG_CHARACTER_INFO_CLOSE" },
    page = { "IG_ABILITY_PAGE_TURN", "IG_SPELLBOOK_OPEN" },
    tab = { "IG_CHARACTER_INFO_TAB", "IG_MAINMENU_OPTION_CHECKBOX_ON" },
    select = { "IG_MAINMENU_OPTION_CHECKBOX_ON", "U_CHAT_SCROLL_BUTTON" },
    pin = { "UI_MAP_WAYPOINT_SUPER_TRACK_ON", "MAP_PING" },
    -- Daily Tame Challenge roll: a tick per card, a fanfare on landing.
    tick = { "U_CHAT_SCROLL_BUTTON", "IG_MAINMENU_OPTION_CHECKBOX_ON" },
    spin = { "UI_GARRISON_MISSION_COMPLETE_ENCOUNTER_CHANCE", "IG_QUEST_LIST_OPEN", "IG_SPELLBOOK_OPEN" },
    land = { "UI_LEGENDARY_LOOT_TOAST", "UI_EPICLOOT_TOAST", "LEVELUPSOUND", "IG_QUEST_LIST_COMPLETE" },
}

function Skin.PlaySound(purpose)
    if not PlaySound or not SOUNDKIT then return end
    for _, key in ipairs(SOUNDS[purpose] or {}) do
        local sound = SOUNDKIT[key]
        if sound and pcall(PlaySound, sound) then
            return
        end
    end
end

---------------------------------------------------------------------------
-- Dungeon Journal art
--
-- The Journal's pieces live in two files, addressed by texture coordinates.
-- The coordinates are copied from Blizzard_EncounterJournal.xml as WoW
-- Forever ships it (1.60.1), so every piece is the game's own.
---------------------------------------------------------------------------
local EJ_FILE = "Interface\\EncounterJournal\\UI-EncounterJournalTextures"
local EJ = {
    -- key = { left, right, top, bottom, width, height }
    DungeonButtonUp = { 0.00195313, 0.34179688, 0.42871094, 0.52246094, 174, 96 },
    DungeonButtonDown = { 0.00195313, 0.34179688, 0.33300781, 0.42675781, 174, 96 },
    DungeonButtonHighlight = { 0.34570313, 0.68554688, 0.33300781, 0.42675781, 174, 96 },
    DungeonNameBg = { 0.34570313, 0.84570313, 0.42871094, 0.49121094, 256, 64 },
    BossButtonUp = { 0.00195313, 0.63671875, 0.21386719, 0.26757813, 325, 55 },
    BossButtonDown = { 0.00195313, 0.63671875, 0.10253906, 0.15625000, 325, 55 },
    BossButtonHighlight = { 0.00195313, 0.63671875, 0.15820313, 0.21191406, 325, 55 },
    BossNameShadow = { 0.00195313, 0.77343750, 0.26953125, 0.33105469, 395, 63 },
    LeftPageHeader = { 0, 0.755859375, 0.9599609375, 1, 387, 41 },
    RightPageHeader = { 0.755859375, 0, 0.9599609375, 1, 387, 41 },
    HeaderOverview = { 0.359375, 0.99609375, 0.8525390625, 0.880859375, 327, 30 },
    TabUnselected = { 0.25585938, 0.37890625, 0.90332031, 0.95898438, 63, 57 },
    TabSelected = { 0.12890625, 0.25195313, 0.90332031, 0.95898438, 63, 57 },
    TabHighlight = { 0.00195313, 0.12500000, 0.90332031, 0.95898438, 63, 57 },
    TabAbilitiesSelected = { 0.806640625, 0.8984375, 0.70703125, 0.748046875, 48, 43 },
    TabAbilitiesUnselected = { 0.904296875, 0.99609375, 0.70703125, 0.748046875, 48, 43 },
    TabModelSelected = { 0.8046875, 0.900390625, 0.662109375, 0.705078125, 48, 43 },
    TabModelUnselected = { 0.90234375, 1, 0.662109375, 0.705078125, 48, 43 },
    TabBossSelected = { 0.90234375, 0.99609375, 0.26953125, 0.31152344, 48, 43 },
    TabBossUnselected = { 0.85546875, 0.94921875, 0.52441406, 0.56640625, 48, 43 },
    TabLootSelected = { 0.63281250, 0.72656250, 0.61816406, 0.66015625, 48, 43 },
    TabLootUnselected = { 0.73046875, 0.82421875, 0.61816406, 0.66015625, 48, 43 },
    AbilityIconBorder = { 0.00195313, 0.04101563, 0.00097656, 0.02050781, 20, 20 },
}
Skin.EJ = EJ

-- Draw one Journal piece on a texture. sized: also give it the piece's size.
function Skin.SetEJ(texture, key, sized)
    local piece = EJ[key]
    texture:SetTexture(EJ_FILE)
    texture:SetTexCoord(piece[1], piece[2], piece[3], piece[4])
    if sized then texture:SetSize(piece[5], piece[6]) end
    return texture
end

-- Use an atlas when the client has it; returns false (and does nothing)
-- when it doesn't.
function Skin.SetAtlas(texture, atlas)
    if texture.SetAtlas and C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(atlas) then
        return pcall(texture.SetAtlas, texture, atlas) and true or false
    end
    return false
end

-- Ink for text on parchment: dark, without the drop shadow light fonts use.
Skin.INK = { 0.18, 0.11, 0.05 }
Skin.INK_SOFT = { 0.38, 0.27, 0.15 }
Skin.INK_GOOD = { 0.05, 0.38, 0.05 }
Skin.INK_WARN = { 0.6, 0.18, 0.02 }
Skin.PAGE_TITLE = { 0.902, 0.788, 0.671 } -- the Journal's titles, on its dark header bands
Skin.INK_RARITY = {
    common = { 0.18, 0.11, 0.05 },
    rare = { 0, 0.3, 0.68 },
    unique = { 0.44, 0.12, 0.62 },
}

-- "|cffRRGGBBtext|r" in a colour.
function Skin.Color(color, text)
    return ("|cff%02x%02x%02x%s|r"):format(math.floor(color[1] * 255), math.floor(color[2] * 255),
        math.floor(color[3] * 255), text)
end

function Skin.Ink(fontString, color)
    color = color or Skin.INK
    fontString:SetTextColor(color[1], color[2], color[3])
    fontString:SetShadowOffset(0, 0)
    return fontString
end

-- The Journal's open book: two parchment pages filling parent. Returns the
-- frame, with .left and .right page frames to lay content out in.
function Skin.CreateJournalPages(parent)
    local book = CreateFrame("Frame", nil, parent)
    book.bg = book:CreateTexture(nil, "BACKGROUND")
    book.bg:SetAllPoints()
    book.bg:SetTexture("Interface\\EncounterJournal\\UI-EJ-JournalBG")
    book.bg:SetTexCoord(0, 0.766601562, 0, 0.830078125)
    book.left = CreateFrame("Frame", nil, book)
    book.left:SetPoint("TOPLEFT")
    book.left:SetPoint("BOTTOMRIGHT", book, "BOTTOM", -4, 0)
    book.right = CreateFrame("Frame", nil, book)
    book.right:SetPoint("TOPRIGHT")
    book.right:SetPoint("BOTTOMLEFT", book, "BOTTOM", 4, 0)
    return book
end

-- A page's dark header band (the Journal's page header shadow) with a title.
function Skin.CreatePageHeader(page, side)
    local band = page:CreateTexture(nil, "BACKGROUND", nil, 3)
    Skin.SetEJ(band, side == "right" and "RightPageHeader" or "LeftPageHeader")
    band:SetHeight(41)
    band:SetPoint("TOPLEFT", 0, -11)
    band:SetPoint("TOPRIGHT", 0, -11)
    local title = page:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("LEFT", band, "LEFT", 24, 1)
    title:SetPoint("RIGHT", band, "RIGHT", -16, 1)
    title:SetJustifyH("LEFT")
    title:SetWordWrap(false)
    title:SetTextColor(Skin.PAGE_TITLE[1], Skin.PAGE_TITLE[2], Skin.PAGE_TITLE[3])
    title.band = band
    return title
end

-- A section heading on parchment: the Journal's "Overview" band, with text.
function Skin.CreateSectionHeader(parent, text, width)
    local header = CreateFrame("Frame", nil, parent)
    header:SetSize(width or 327, 26)
    local band = header:CreateTexture(nil, "BACKGROUND")
    Skin.SetEJ(band, "HeaderOverview")
    band:SetAllPoints()
    header.text = header:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    header.text:SetPoint("LEFT", 12, 0)
    header.text:SetText(text or "")
    return header
end

-- Text on parchment that wraps to its anchors' width.
function Skin.CreatePageText(parent, template, color)
    local text = parent:CreateFontString(nil, "OVERLAY", template or "GameFontHighlight")
    text:SetJustifyH("LEFT")
    text:SetJustifyV("TOP")
    text:SetSpacing(2)
    Skin.Ink(text, color)
    return text
end

-- The paper frame the Journal puts around a boss model, and the dark band
-- its name sits on, over a beast stage. Returns the overlay; .name is the
-- name string.
function Skin.FrameModel(parent, stage)
    local overlay = CreateFrame("Frame", nil, parent)
    overlay:SetPoint("TOPLEFT", stage.frame, "TOPLEFT", -2, 2)
    overlay:SetPoint("BOTTOMRIGHT", stage.frame, "BOTTOMRIGHT", 2, -2)
    overlay:SetFrameLevel(stage.model:GetFrameLevel() + 2)
    local paper = overlay:CreateTexture(nil, "OVERLAY")
    paper:SetTexture("Interface\\EncounterJournal\\UI-EJ-BossModelPaperFrame")
    paper:SetTexCoord(0.767578125, 0, 0, 0.828125)
    paper:SetAllPoints()
    local shadow = overlay:CreateTexture(nil, "OVERLAY", nil, 1)
    Skin.SetEJ(shadow, "BossNameShadow")
    shadow:SetPoint("BOTTOMLEFT", 4, 2)
    shadow:SetPoint("BOTTOMRIGHT", -4, 2)
    shadow:SetHeight(56)
    local name = overlay:CreateFontString(nil, "OVERLAY", "QuestTitleFontBlackShadow")
    name:SetPoint("BOTTOMLEFT", 12, 10)
    name:SetPoint("BOTTOMRIGHT", -12, 10)
    name:SetJustifyH("CENTER")
    name:SetWordWrap(false)
    overlay.name = name
    overlay.shadow = shadow
    -- Clicks go through to the model, so it can still be turned.
    overlay:EnableMouse(false)
    return overlay
end

-- A bookmark tab on the window's right edge, like the Journal's. glyph: a
-- Journal glyph ("Abilities", "Model", "Boss", "Loot") or an icon file.
function Skin.CreateSideTab(parent, glyph, tooltip)
    local tab = CreateFrame("Button", nil, parent)
    tab:SetSize(63, 57)
    tab.normal = tab:CreateTexture(nil, "BACKGROUND")
    tab.normal:SetAllPoints()
    local highlight = tab:CreateTexture(nil, "HIGHLIGHT")
    highlight:SetAllPoints()
    Skin.SetEJ(highlight, "TabHighlight")
    highlight:SetBlendMode("ADD")
    tab.icon = tab:CreateTexture(nil, "ARTWORK")
    if EJ["Tab" .. glyph .. "Selected"] then
        tab.glyph = glyph
        tab.icon:SetSize(48, 43)
        tab.icon:SetPoint("CENTER", -4, 0)
    else
        tab.icon:SetTexture(glyph)
        tab.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        tab.icon:SetSize(26, 26)
        tab.icon:SetPoint("CENTER", -5, 0)
    end
    function tab:SetSelected(selected)
        Skin.SetEJ(self.normal, selected and "TabSelected" or "TabUnselected")
        if self.glyph then
            Skin.SetEJ(self.icon, "Tab" .. self.glyph .. (selected and "Selected" or "Unselected"))
        else
            self.icon:SetDesaturated(not selected)
            self.icon:SetAlpha(selected and 1 or 0.75)
        end
    end
    tab:SetSelected(false)
    if tooltip then
        tab:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(tooltip, 1, 1, 1)
            GameTooltip:Show()
        end)
        tab:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end
    return tab
end

-- Show a spell's tooltip when region is hovered (plus a line of our own).
function Skin.SpellTooltip(region, spellID, extra)
    region:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if spellID and GameTooltip.SetSpellByID and pcall(GameTooltip.SetSpellByID, GameTooltip, spellID) then
            if extra then GameTooltip:AddLine(extra, 1, 0.82, 0, true) end
        elseif extra then
            GameTooltip:SetText(extra, 1, 1, 1, 1, true)
        end
        GameTooltip:Show()
    end)
    region:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

-- A spell icon in the Journal's ability border.
function Skin.CreateAbilityIcon(parent, size)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(size, size)
    button.icon = button:CreateTexture(nil, "ARTWORK")
    button.icon:SetAllPoints()
    button.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    button.border = button:CreateTexture(nil, "OVERLAY")
    Skin.SetEJ(button.border, "AbilityIconBorder")
    button.border:SetPoint("TOPLEFT", -3, 3)
    button.border:SetPoint("BOTTOMRIGHT", 3, -3)
    return button
end

-- A simple breadcrumb bar like the Journal's: Home > Cat > Black Panther.
-- crumbs: { { text, onClick }, ... }; the last one is the current page.
function Skin.CreateBreadcrumbs(parent)
    local bar = CreateFrame("Frame", nil, parent)
    bar:SetHeight(28)
    bar.buttons = {}
    function bar:SetCrumbs(crumbs)
        local previous
        for i, crumb in ipairs(crumbs) do
            local button = self.buttons[i]
            if not button then
                button = CreateFrame("Button", nil, self, "UIPanelButtonTemplate")
                button:SetHeight(24)
                button.arrow = self:CreateFontString(nil, "OVERLAY", "GameFontNormal")
                button.arrow:SetText(">")
                self.buttons[i] = button
            end
            button:SetText(crumb.text)
            local fontString = button:GetFontString()
            button:SetWidth(math.max(60, (fontString and fontString:GetStringWidth() or 60) + 28))
            button:ClearAllPoints()
            button.arrow:ClearAllPoints()
            if previous then
                button.arrow:SetPoint("LEFT", previous, "RIGHT", 4, 0)
                button.arrow:Show()
                button:SetPoint("LEFT", button.arrow, "RIGHT", 4, 0)
            else
                button.arrow:Hide()
                button:SetPoint("LEFT", 0, 0)
            end
            local isCurrent = i == #crumbs
            button:SetEnabled(not isCurrent and crumb.onClick ~= nil)
            button:SetScript("OnClick", function()
                if crumb.onClick then
                    Skin.PlaySound("page")
                    crumb.onClick()
                end
            end)
            button:Show()
            previous = button
        end
        for i = #crumbs + 1, #self.buttons do
            self.buttons[i]:Hide()
            self.buttons[i].arrow:Hide()
        end
    end
    return bar
end

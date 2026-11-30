-- The PetDex window (/petdex): Blizzard's standard frame, tabs along the
-- bottom, a header strip and the current tab's view. Each tab's view lives
-- in Views/ and registers ns.DexViews[key] = { Create(parent), Refresh(view,
-- focus), ownsHeader }.
--
-- focus is how other parts open a tab at something: { lookID, npcID } or
-- { family } or { rares = true } on the Dex.
local _, ns = ...

local WIDTH, HEIGHT = 1060, 660
local TITLE_HEIGHT, HEADER_HEIGHT = 34, 50
local BODY_TOP = TITLE_HEIGHT + HEADER_HEIGHT
local PAD = 16
local MIN_WIDTH, MIN_HEIGHT = 880, 560
local MAX_WIDTH, MAX_HEIGHT = 2000, 1300
local PORTRAIT_WIDTH = 56 -- room the native window's round portrait takes

local RARITY_LABELS = { common = "Common", rare = "Rare", unique = "Unique" }
local TAMED_ICON = "Interface\\Icons\\Ability_Hunter_BeastTaming"
local WOWHEAD_NPC_URL = "https://www.wowhead.com/forever/npc=%d"
local Skin = ns.Skin

-- Space taken by the window's border, set when the window is built (the
-- native frame and the dialog fallback have different borders).
local INSET = { left = 0, right = 0, bottom = 0 }

local TABS = {
    { key = "overview", label = "Overview" },
    { key = "dex", label = "Dex" },
    { key = "hunt", label = "Hunt" },
    { key = "pets", label = "Pet Care" },
    { key = "challenge", label = "Daily Tame" },
    { key = "profile", label = "Profile" },
}
-- Tabs that were merged into another.
local RENAMED_TABS = { training = "pets" }

ns.DexViews = ns.DexViews or {}
local views = {}
local currentTab
local frame

---------------------------------------------------------------------------
-- Header: collection totals, for tabs that don't use the strip themselves
---------------------------------------------------------------------------
local function UpdateHeader()
    local spec = ns.DexViews[currentTab]
    local owned = spec and spec.ownsHeader
    frame.header:SetShown(not owned)
    if owned then return end
    local stats = ns:GetStats()
    frame.headerTotal:SetText(("Documented %d / %d looks"):format(stats.seen, stats.total))
    local score = ns.GetScore and ns:GetScore()
    if score then
        frame.headerSeen:SetText(("%d tamed   ·   Rank %d  %s   ·   %d points"):format(stats.tamed, score.rank,
            ns.RankTitle(score.rank), score.total))
    else
        frame.headerSeen:SetText(("%d tamed"):format(stats.tamed))
    end
    for rarity, label in pairs(frame.rarityCounters) do
        local counts = stats.byRarity[rarity]
        label:SetText(("%s beasts  %d/%d"):format(RARITY_LABELS[rarity], counts.seen, counts.total))
    end
end

-- Rebuild the header and the current tab's view.
local function Refresh(focus)
    UpdateHeader()
    local view, spec = views[currentTab], ns.DexViews[currentTab]
    if view and spec and spec.Refresh then
        spec.Refresh(view, focus)
    end
end

---------------------------------------------------------------------------
-- Window
---------------------------------------------------------------------------
-- Size and position are remembered in ns.db.settings.window.
local function SaveGeometry()
    local point, _, relativePoint, x, y = frame:GetPoint()
    ns.db.settings.window = {
        width = math.floor(frame:GetWidth() + 0.5), height = math.floor(frame:GetHeight() + 0.5),
        point = point, relativePoint = relativePoint, x = x, y = y,
    }
end

local function RestoreGeometry()
    local saved = ns.db.settings.window
    local width = saved and saved.width or WIDTH
    local height = saved and saved.height or HEIGHT
    frame:SetSize(math.max(MIN_WIDTH, math.min(MAX_WIDTH, width)), math.max(MIN_HEIGHT, math.min(MAX_HEIGHT, height)))
    frame:ClearAllPoints()
    if saved and saved.point then
        frame:SetPoint(saved.point, UIParent, saved.relativePoint, saved.x, saved.y)
    else
        frame:SetPoint("CENTER")
    end
end

local function CreateResizeGrip()
    frame:SetResizable(true)
    if frame.SetResizeBounds then
        frame:SetResizeBounds(MIN_WIDTH, MIN_HEIGHT, MAX_WIDTH, MAX_HEIGHT)
    else
        pcall(frame.SetMinResize, frame, MIN_WIDTH, MIN_HEIGHT)
        pcall(frame.SetMaxResize, frame, MAX_WIDTH, MAX_HEIGHT)
    end
    local grip = CreateFrame("Button", nil, frame)
    grip:SetSize(16, 16)
    grip:SetPoint("BOTTOMRIGHT", -2, 2)
    grip:SetFrameLevel(frame:GetFrameLevel() + 20)
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    grip:SetScript("OnMouseDown", function() frame:StartSizing("BOTTOMRIGHT") end)
    grip:SetScript("OnMouseUp", function()
        frame:StopMovingOrSizing()
        SaveGeometry()
        Refresh()
    end)
end

-- Blizzard's standard window (portrait, title, close button) when this
-- client has the template; otherwise a frame with the classic gold dialog
-- border. Returns the frame and whether it's the native template.
local function CreateWindowFrame()
    local ok, native = pcall(CreateFrame, "Frame", "PetDexFrame", UIParent, "ButtonFrameTemplate")
    if ok and native then
        if native.Inset then native.Inset:Hide() end
        local portrait = native.portrait or (native.PortraitContainer and native.PortraitContainer.portrait)
        if native.SetPortraitToAsset then
            pcall(native.SetPortraitToAsset, native, TAMED_ICON)
        elseif portrait and SetPortraitToTexture then
            pcall(SetPortraitToTexture, portrait, TAMED_ICON)
        elseif portrait then
            portrait:SetTexture(TAMED_ICON)
        end
        if native.SetTitle then
            pcall(native.SetTitle, native, "PetDex")
        else
            local titleText = native.TitleText or (native.TitleContainer and native.TitleContainer.TitleText)
            if titleText then titleText:SetText("PetDex") end
        end
        INSET.left, INSET.right, INSET.bottom = 4, 6, 4
        return native, true
    end
    local plain = Skin.CreateFrame("Frame", UIParent, "dialog", "PetDexFrame")
    INSET.left, INSET.right, INSET.bottom = 11, 11, 11
    return plain, false
end

local ShowTab

local function CreateTabs()
    frame.tabs = {}
    local blizzardTabs = true
    -- Newer tab art (atlases) sits side by side; the older art is drawn to
    -- overlap its neighbour.
    local gap = -15
    for index, tab in ipairs(TABS) do
        local name = "PetDexFrameTab" .. index
        local ok, button = pcall(CreateFrame, "Button", name, frame, "PanelTabButtonTemplate")
        if not ok then
            ok, button = pcall(CreateFrame, "Button", name, frame, "CharacterFrameTabButtonTemplate")
        end
        if not ok then
            blizzardTabs = false
            button = CreateFrame("Button", name, frame, "UIPanelButtonTemplate")
            button:SetSize(96, 24)
        end
        if index == 1 and blizzardTabs then
            local left = button.Left or button.LeftActive or _G[name .. "Left"]
            local atlas = left and left.GetAtlas and left:GetAtlas()
            if atlas and atlas ~= "" then gap = 3 end
        end
        button:SetID(index)
        button:SetText(tab.label)
        button.blizzard = blizzardTabs
        if blizzardTabs and PanelTemplates_TabResize then
            pcall(PanelTemplates_TabResize, button, 0)
        end
        if index == 1 then
            button:SetPoint("TOPLEFT", frame, "BOTTOMLEFT", 12, blizzardTabs and 2 or -2)
        else
            button:SetPoint("LEFT", frame.tabs[index - 1], "RIGHT", blizzardTabs and gap or 4, 0)
        end
        button:SetScript("OnClick", function()
            if currentTab ~= tab.key then
                Skin.PlaySound("tab")
            end
            ShowTab(tab.key)
        end)
        frame.tabs[index] = button
    end
    frame.numTabs = #TABS
    if blizzardTabs and PanelTemplates_SetNumTabs then
        pcall(PanelTemplates_SetNumTabs, frame, #TABS)
    end
end

-- Show one tab's view (built on first use) and refresh it.
ShowTab = function(key, focus)
    key = RENAMED_TABS[key] or key
    if not ns.DexViews[key] then key = "overview" end
    currentTab = key
    ns.db.settings.tab = key
    if not views[key] then
        local spec = ns.DexViews[key]
        if spec and spec.Create then
            views[key] = spec.Create(frame)
            views[key]:SetAllPoints()
        end
    end
    for viewKey, view in pairs(views) do
        view:SetShown(viewKey == key)
    end
    for index, tab in ipairs(TABS) do
        if tab.key == key and PanelTemplates_SetTab then
            pcall(PanelTemplates_SetTab, frame, index)
        end
    end
    Refresh(focus)
end

local function CreateWindow()
    local native
    frame, native = CreateWindowFrame()
    frame:SetFrameStrata("DIALOG") -- above action bars and unit frames
    frame:SetToplevel(true)
    frame:SetMovable(true)
    frame:SetClampedToScreen(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", function()
        frame:StopMovingOrSizing()
        SaveGeometry()
    end)
    table.insert(UISpecialFrames, "PetDexFrame") -- Escape closes it
    RestoreGeometry()
    CreateResizeGrip()
    ns.DexUI.HEADER_LEFT = INSET.left + (native and PORTRAIT_WIDTH or 0)

    if not native then
        -- Dialog fallback: the classic header plate and a close button.
        local plate = frame:CreateTexture(nil, "ARTWORK")
        plate:SetTexture("Interface\\DialogFrame\\UI-DialogBox-Header")
        plate:SetSize(256, 64)
        plate:SetPoint("TOP", 0, 12)
        local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        title:SetPoint("TOP", plate, "TOP", 0, -14)
        title:SetText("PetDex")
        local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
        close:SetPoint("TOPRIGHT", -4, -4)
    end

    -- Header, starting right of the native window's round portrait (the
    -- portrait is drawn on the window, so a panel over it would hide it).
    local header = native and CreateFrame("Frame", nil, frame) or Skin.CreateFrame("Frame", frame, "panel")
    header:SetPoint("TOPLEFT", ns.DexUI.HEADER_LEFT, -TITLE_HEIGHT)
    header:SetPoint("TOPRIGHT", -INSET.right, -TITLE_HEIGHT)
    header:SetHeight(HEADER_HEIGHT)
    frame.header = header
    frame.headerTotal = header:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    frame.headerTotal:SetPoint("LEFT", 16, 6)
    frame.headerSeen = header:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    frame.headerSeen:SetPoint("TOPLEFT", frame.headerTotal, "BOTTOMLEFT", 0, -3)
    frame.rarityCounters = {}
    local previous
    for _, rarity in ipairs({ "unique", "rare" }) do
        local label = header:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        if previous then
            label:SetPoint("RIGHT", previous, "LEFT", -24, 0)
        else
            label:SetPoint("RIGHT", -20, 0)
        end
        local color = ns.RARITY_COLORS[rarity]
        label:SetTextColor(color[1], color[2], color[3])
        frame.rarityCounters[rarity] = label
        previous = label
    end

    -- Lay out again while the window is being resized (a few times a
    -- second), not only when the grip is let go.
    local relayoutQueued = false
    frame:SetScript("OnSizeChanged", function()
        if relayoutQueued or not currentTab then return end
        relayoutQueued = true
        C_Timer.After(0.05, function()
            relayoutQueued = false
            Refresh()
        end)
    end)

    CreateTabs()
    frame:SetScript("OnShow", function()
        Skin.PlaySound("open")
        ShowTab(currentTab or ns.db.settings.tab or "overview")
    end)
    frame:SetScript("OnHide", function() Skin.PlaySound("close") end)
end

-- Called by Collection.lua when a look is newly seen or tamed.
function ns:OnCollectionChanged()
    if frame and frame:IsShown() then
        Refresh()
    end
end

-- Change a tab's label (e.g. "Pet Care (2)" when the pet needs attention).
function ns:SetTabLabel(key, text)
    if not frame then return end
    for index, tab in ipairs(TABS) do
        if tab.key == key then
            local button = frame.tabs[index]
            button:SetText(text or tab.label)
            if button.blizzard and PanelTemplates_TabResize then
                pcall(PanelTemplates_TabResize, button, 0)
            end
        end
    end
end

---------------------------------------------------------------------------
-- Copy a link: addons can't open a browser, so show the URL ready to copy.
---------------------------------------------------------------------------
StaticPopupDialogs = StaticPopupDialogs or {}
StaticPopupDialogs.PETDEX_COPY_LINK = {
    text = "%s\n\nPress Ctrl+C to copy the link.",
    button1 = OKAY or "Okay",
    hasEditBox = 1,
    editBoxWidth = 340,
    OnShow = function(self, data)
        local editBox = self.editBox or self.EditBox or (self.GetEditBox and self:GetEditBox())
        if editBox then
            editBox:SetText(data or "")
            editBox:HighlightText()
            editBox:SetFocus()
        end
    end,
    EditBoxOnEnterPressed = function(self) self:GetParent():Hide() end,
    EditBoxOnEscapePressed = function(self) self:GetParent():Hide() end,
    timeout = 0,
    whileDead = 1,
    hideOnEscape = 1,
    preferredIndex = 3,
}

function ns:ShowLink(title, url)
    if StaticPopup_Show then
        StaticPopup_Show("PETDEX_COPY_LINK", title, nil, url)
    else
        self:Print(title .. ": " .. url)
    end
end

-- The beast's page on Wowhead's WoW Forever database.
function ns:ShowWowheadLink(npcID)
    local beast = self:GetBeast(npcID)
    self:ShowLink((beast and beast.name or "Beast") .. " on Wowhead", WOWHEAD_NPC_URL:format(npcID))
end

---------------------------------------------------------------------------
-- Opening the window
---------------------------------------------------------------------------
-- Layout and helpers the views share.
ns.DexUI = {
    BODY_TOP = BODY_TOP,
    TITLE_HEIGHT = TITLE_HEIGHT,
    HEADER_HEIGHT = HEADER_HEIGHT,
    INSET = INSET, -- filled in when the window is built
    HEADER_LEFT = 0, -- likewise
    PAD = PAD,
    LevelText = function(beast) return ns.LevelText(beast) end,
    RARITY_LABELS = RARITY_LABELS,
}

function ns:HideDex()
    if frame then frame:Hide() end
end

function ns:ToggleDex()
    if not frame then
        CreateWindow()
        frame:Hide()
    end
    frame:SetShown(not frame:IsShown())
end

-- Show the window on a tab, without the usual OnShow refresh first.
local function OpenOn(key, focus)
    if not frame then
        CreateWindow()
        frame:Hide()
    end
    if frame:IsShown() then
        ShowTab(key, focus)
        return
    end
    local onShow = frame:GetScript("OnShow")
    frame:SetScript("OnShow", nil)
    frame:Show()
    frame:SetScript("OnShow", onShow)
    Skin.PlaySound("open")
    ShowTab(key, focus)
end

-- Open the dex on one look (from a toast or the other tabs); npcID picks
-- which of its beasts to show.
function ns:OpenDexAt(lookID, npcID)
    OpenOn("dex", { lookID = lookID, npcID = npcID })
end

-- Open the window on a tab by key (e.g. "profile" from an achievement toast).
function ns:OpenDexTab(key, focus)
    OpenOn(key, focus)
end

-- Open the Dex on a family's page.
function ns:OpenDexFamily(familyName)
    OpenOn("dex", { family = familyName })
end

-- Open the Dex on the rare beasts.
function ns:OpenDexRares()
    OpenOn("dex", { rares = true })
end

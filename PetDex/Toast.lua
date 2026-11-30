-- Toasts: a short popup when a beast joins the dex (first seen) or is tamed.
-- Shows the beast's model, its name in rarity colour and the new progress.
-- Several in a row queue up; hovering keeps one open; clicking opens the dex
-- on that beast. Toggle with /petdex toasts.
local _, ns = ...

local WIDTH, HEIGHT = 340, 92
local SHOW_TIME, FADE_TIME = 4, 0.6
local GOLD = { 1, 0.82, 0 }

local toast
local queue = {}
local current

-- The game's own reward sounds, best first per tier; the first one this
-- client's SOUNDKIT knows is played. Bigger finds, bigger sounds.
local SOUNDS = {
    seen = { "UI_LOOT_TOAST_LESSER_ITEM_WON_01", "UI_EPICLOOT_TOAST", "IG_QUEST_LIST_COMPLETE" },
    rare = { "UI_EPICLOOT_TOAST", "UI_LEGENDARY_LOOT_TOAST", "IG_QUEST_LIST_COMPLETE" },
    tamed = { "UI_LEGENDARY_LOOT_TOAST", "UI_EPICLOOT_TOAST", "LEVELUPSOUND", "IG_QUEST_LIST_COMPLETE" },
}

local function PlayToastSound(kind, rarity)
    if not PlaySound or not SOUNDKIT then return end
    local tier = kind == "tamed" and "tamed" or (rarity ~= "common" and "rare" or "seen")
    for _, key in ipairs(SOUNDS[tier]) do
        local sound = SOUNDKIT[key]
        if sound and pcall(PlaySound, sound, "SFX") then
            ns:Debug("toast sound", tier, key)
            return
        end
    end
end

-- "Cat 13/51  ·  PetDex 120/588" (documented counts).
local function ProgressText(info)
    local total, seen, familySeen, familyTotal = 0, 0, 0, 0
    for _, family in ipairs(ns:GetDexFamilies()) do
        total = total + family.total
        seen = seen + family.seen
        if family.name == info.family then
            familySeen, familyTotal = family.seen, family.total
        end
    end
    return ("%s %d/%d  ·  PetDex %d/%d"):format(info.family, familySeen, familyTotal, seen, total)
end

local ShowNext

local function Finish()
    toast:Hide()
    current = nil
    ShowNext()
end

local function CreateToast()
    -- A native panel, with the model in an item-slot frame.
    toast = ns.Skin.CreateFrame("Button", UIParent, "panel", "PetDexToast")
    toast:SetSize(WIDTH, HEIGHT)
    toast:SetPoint("TOP", 0, -150)
    toast:SetFrameStrata("HIGH")
    toast:Hide()

    toast.stage = ns.CreateBeastStage(toast, 76, 76)
    toast.stage.frame:SetPoint("LEFT", 12, 0)
    toast.slot = ns.Skin.FrameStage(toast, toast.stage)
    -- Achievements and rank-ups show an icon in the slot instead.
    toast.icon = toast.slot:CreateTexture(nil, "ARTWORK")
    toast.icon:SetPoint("TOPLEFT", toast.stage.frame, "TOPLEFT", 4, -4)
    toast.icon:SetPoint("BOTTOMRIGHT", toast.stage.frame, "BOTTOMRIGHT", -4, 4)
    toast.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

    toast.title = toast:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    toast.title:SetPoint("TOPLEFT", toast.stage.frame, "TOPRIGHT", 12, -4)
    toast.name = toast:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    toast.name:SetPoint("TOPLEFT", toast.title, "BOTTOMLEFT", 0, -3)
    toast.name:SetPoint("RIGHT", -10, 0)
    toast.name:SetJustifyH("LEFT")
    toast.name:SetWordWrap(false)
    toast.sub = toast:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    toast.sub:SetPoint("TOPLEFT", toast.name, "BOTTOMLEFT", 0, -3)
    toast.progress = toast:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    toast.progress:SetPoint("TOPLEFT", toast.sub, "BOTTOMLEFT", 0, -4)

    toast:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    toast:SetScript("OnClick", function(_, button)
        if button == "LeftButton" and current then
            if current.lookID and ns.OpenDexAt then
                ns:OpenDexAt(current.lookID)
            elseif ns.OpenDexTab then
                ns:OpenDexTab("profile")
            end
        end
        Finish()
    end)
    toast:SetScript("OnUpdate", function(self, elapsed)
        -- Hovering holds the toast fully visible.
        if self:IsMouseOver() then
            self.elapsed = math.min(self.elapsed, SHOW_TIME)
            self:SetAlpha(1)
            return
        end
        self.elapsed = self.elapsed + elapsed
        if self.elapsed <= SHOW_TIME then return end
        local alpha = 1 - (self.elapsed - SHOW_TIME) / FADE_TIME
        if alpha <= 0 then
            Finish()
        else
            self:SetAlpha(alpha)
        end
    end)
end

-- Achievement or rank-up: an icon, a gold title and the points.
local ACHIEVEMENT_ICON = "Interface\\Icons\\INV_Misc_Book_09"
local RANK_ICON = "Interface\\Icons\\Ability_Hunter_BeastTaming"

local function ShowMilestone(entry)
    if not toast then CreateToast() end
    current = entry
    toast.stage:SetBeast(nil)
    toast.stage.frame:Hide()
    toast.icon:Show()
    local score = ns:GetScore()
    if entry.kind == "achievement" then
        local def = entry.achievement
        toast.icon:SetTexture(ACHIEVEMENT_ICON)
        toast.title:SetText("Achievement earned!")
        toast.name:SetText(def.name)
        toast.sub:SetText(def.desc)
        toast.progress:SetText(("+%d points  ·  %d total"):format(def.points, score.total))
    else
        toast.icon:SetTexture(RANK_ICON)
        toast.title:SetText("Rank up!")
        toast.name:SetText(("Rank %d  ·  %s"):format(entry.rank, ns.RankTitle(entry.rank)))
        toast.sub:SetText(("%d points"):format(score.total))
        toast.progress:SetText(entry.rank < ns.MAX_RANK
            and ("%d points to rank %d"):format(ns.RankThreshold(entry.rank + 1) - score.total, entry.rank + 1)
            or "The highest rank")
    end
    toast.name:SetTextColor(1, 0.82, 0)
    ns.Skin.SetBorderColor(toast, GOLD)
    ns.Skin.SetBorderColor(toast.slot, GOLD)
    toast.elapsed = 0
    toast:SetAlpha(1)
    toast:Show()
    PlayToastSound("tamed", "unique")
end

ShowNext = function()
    local entry = table.remove(queue, 1)
    if not entry then return end
    if entry.kind == "achievement" or entry.kind == "rank" then
        ShowMilestone(entry)
        return
    end
    local info = ns:GetLookInfo(entry.lookID)
    if not info then
        ShowNext()
        return
    end
    if not toast then CreateToast() end
    current = entry
    toast.icon:Hide()
    toast.stage.frame:Show()

    -- A rare or unique NPC is announced by its own name, rarity and model.
    local rareBeast = entry.npcID and ns:GetBeast(entry.npcID)
    local rarity = rareBeast and rareBeast.rarity or info.rarity
    local rarityColor = ns.RARITY_COLORS[rarity] or ns.RARITY_COLORS.common
    local rare = rarity ~= "common"
    local title
    if entry.kind == "tamed" then
        title = rare and ((rarity == "unique" and "Unique" or "Rare") .. " beast tamed!") or "Beast tamed!"
    elseif rare then
        title = (rarity == "unique" and "Unique" or "Rare") .. " beast documented!"
    else
        title = "New beast documented"
    end
    if entry.challenge then
        title = ("Challenge complete!  (%s)"):format(ns.DurationShort and ns.DurationShort(entry.challenge) or "")
    end
    toast.title:SetText(title)
    toast.name:SetText(rareBeast and rareBeast.name or info.fullName)
    toast.name:SetTextColor(rarityColor[1], rarityColor[2], rarityColor[3])
    local zone = ns:GetBeastZone(rareBeast or info.beast)
    toast.sub:SetText(zone and (info.family .. "  ·  " .. zone) or info.family)
    toast.progress:SetText(ProgressText(info))
    local accent = (entry.kind == "tamed" or rare) and rarityColor or GOLD
    ns.Skin.SetBorderColor(toast, accent)
    ns.Skin.SetBorderColor(toast.slot, accent)

    toast.stage:SetBeast({ npcID = entry.npcID or info.npcID,
        displayID = entry.npcID and ns:GetSourceDisplay(entry.lookID, entry.npcID) or info.displayID,
        state = entry.kind == "tamed" and "tamed" or "seen", rarity = rarity, spirit = info.spirit })
    toast.elapsed = 0
    toast:SetAlpha(1)
    toast:Show()
    PlayToastSound(entry.kind, rarity)
end

function ns:ShowAchievementToast(def)
    if not self.db.settings.toasts then return end
    table.insert(queue, { kind = "achievement", achievement = def })
    if not current then ShowNext() end
end

function ns:ShowRankToast(rank)
    if not self.db.settings.toasts then return end
    table.insert(queue, { kind = "rank", rank = rank })
    if not current then ShowNext() end
end

-- /petdex testtoast [rare|unique|tamed]: preview a toast and its sound with
-- a random beast of that rarity, without touching the collection.
function ns:TestToast(kind)
    if kind == "achievement" then
        table.insert(queue, { kind = "achievement",
            achievement = { name = "Rare Sighting", desc = "Document a rare beast", points = 10 } })
        if not current then ShowNext() end
        return
    elseif kind == "rank" then
        table.insert(queue, { kind = "rank", rank = 5 })
        if not current then ShowNext() end
        return
    end
    local rarity = (kind == "rare" or kind == "unique") and kind or "common"
    local picks = {}
    self:ForEachLook(function(lookID, look)
        if look and look.rarity == rarity then
            picks[#picks + 1] = lookID
        end
    end)
    if #picks == 0 then
        self:Print("No beast of that rarity to show.")
        return
    end
    table.insert(queue, { lookID = picks[math.random(#picks)], kind = kind == "tamed" and "tamed" or "seen" })
    if not current then
        ShowNext()
    end
end

-- Called by Collection.lua. kind: "seen" (newly documented) or "tamed".
-- npcID: a rare or unique beast, announced by its own name.
function ns:ShowDiscovery(lookID, kind, npcID)
    if not self.db.settings.toasts then return end
    -- A tame replaces a queued "documented" toast for the same look.
    for i = #queue, 1, -1 do
        if queue[i].lookID == lookID then
            table.remove(queue, i)
        end
    end
    table.insert(queue, { lookID = lookID, kind = kind, npcID = npcID })
    if not current then
        ShowNext()
    end
end

-- A completed Daily Tame Challenge (Challenge.lua): the beast, gold, the big sound.
function ns:ShowChallengeToast(lookID, npcID, seconds)
    if not self.db.settings.toasts then return end
    table.insert(queue, { lookID = lookID, kind = "tamed", npcID = npcID, challenge = seconds })
    if not current then ShowNext() end
end

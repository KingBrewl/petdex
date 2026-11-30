-- Collection model.
--
-- Facts are recorded per NPC (the game identifies units by NPC ID): what the
-- player has seen and tamed, plus beasts learned in game that the shipped data
-- doesn't cover. Dex entries are LOOKS, and a look's status is derived from
-- the NPCs that wear it, so correcting the NPC -> look data fixes everyone's
-- dex without touching saved variables.
--
-- A look is one model in one skin (Data/Looks.lua groups the display IDs the
-- game draws the same way), like Petopia's: "Panther: Black Spotted". Every
-- NPC wearing it is a place to tame it.
--
-- Rare and unique beasts are a second collection, counted per NPC: a rare
-- often wears a common look (The Rake looks like any Savannah Prowler), and
-- it still deserves its own entry.
local _, ns = ...

local RARITY_RANK = { common = 1, rare = 2, unique = 3 }
local RARITY_ORDER = { unique = 1, rare = 2, common = 3 }

---------------------------------------------------------------------------
-- Look index, built once from shipped data
---------------------------------------------------------------------------
local lookNPCs = {} -- [lookID] = { npcID, ... }, most widespread first
local npcLooks = {} -- [npcID] = { lookID, ... } in the beast's own order
local lookDisplay = {} -- [lookID] = { [npcID] = displayID that NPC wears }

-- Display IDs that draw the same model and skin share one look ID.
local function LookOf(displayID)
    return (ns.DisplayLook and ns.DisplayLook[displayID]) or displayID
end

for npcID, beast in pairs(ns.Beasts) do
    local list, added = {}, {}
    for _, displayID in ipairs(beast.looks or {}) do
        local lookID = LookOf(displayID)
        if not added[lookID] then
            added[lookID] = true
            table.insert(list, lookID)
            lookNPCs[lookID] = lookNPCs[lookID] or {}
            table.insert(lookNPCs[lookID], npcID)
            lookDisplay[lookID] = lookDisplay[lookID] or {}
            lookDisplay[lookID][npcID] = displayID
        end
    end
    npcLooks[npcID] = list
end

-- The NPC with the most spawn points comes first: it's the one a look is
-- shown through (the commonest place to find it), ties by lowest ID.
local function BySpawns(a, b)
    local spawnsA, spawnsB = ns.Beasts[a].spawns or 0, ns.Beasts[b].spawns or 0
    if spawnsA ~= spawnsB then return spawnsA > spawnsB end
    return a < b
end

for lookID, npcs in pairs(lookNPCs) do
    table.sort(npcs, BySpawns)
    if not ns.Looks[lookID] then
        local first = ns.Beasts[npcs[1]]
        local data = ns.LookData and ns.LookData[lookID]
        local look = {
            family = first.family,
            -- Model group and skin from the game's files; NPC name as a
            -- fallback for looks the generated data doesn't know.
            model = (data and data.model) or first.model or first.family,
            modelName = (data and (data.modelName)) or first.model or first.family,
            skin = data and data.skin,
            displayID = lookDisplay[lookID][npcs[1]],
        }
        if data then
            look.label = look.skin or look.modelName
            look.fullName = look.skin and (look.skin .. " " .. look.modelName) or look.modelName
        else
            look.label, look.fullName = first.name, first.name
        end
        for _, npcID in ipairs(npcs) do
            if ns.Beasts[npcID].spirit then look.spirit = true end
        end
        ns.Looks[lookID] = look
    end
end

-- A look is only as rare as the most common NPC that wears it.
for lookID, look in pairs(ns.Looks) do
    if not look.rarity then
        local rarity
        for _, npcID in ipairs(lookNPCs[lookID] or {}) do
            local npcRarity = ns.Beasts[npcID].rarity or "common"
            if not rarity or RARITY_RANK[npcRarity] < RARITY_RANK[rarity] then
                rarity = npcRarity
            end
        end
        look.rarity = rarity or "common"
    end
end

-- NPCs we have no look data for (discovered in game, or shipped without
-- looks) stand in as their own look, "npc:<id>", until the data covers them.
local function StandInNPC(lookID)
    return type(lookID) == "string" and tonumber(lookID:match("^npc:(%d+)$"))
end

---------------------------------------------------------------------------
-- NPCs
---------------------------------------------------------------------------
function ns:GetBeast(npcID)
    return ns.Beasts[npcID] or self.db.discovered[npcID]
end

function ns:GetRecord(npcID, create)
    local record = self.db.beasts[npcID]
    if not record and create then
        record = {}
        self.db.beasts[npcID] = record
    end
    return record
end

-- NPC-level "tamed", "seen" or nil: has this NPC been tamed or seen at all.
function ns:GetStatus(npcID)
    local record = self.db.beasts[npcID]
    if not record then return nil end
    if record.tamed then return "tamed" end
    if record.seen then return "seen" end
end

-- Zone name for a beast: given in data, learned in game (discovered beasts),
-- or worked out from its spawn point (map, x, y in world coordinates).
local zoneCache = {}
function ns:GetBeastZone(beast)
    if not beast then return end
    if beast.zone then return beast.zone end
    for zone in pairs(beast.zones or {}) do
        return zone
    end
    if not beast.map then return end
    local key = beast.map .. ":" .. beast.x .. ":" .. beast.y
    if zoneCache[key] == nil then
        zoneCache[key] = ns:ZoneFromSpawn(beast) or false -- Map.lua
    end
    return zoneCache[key] or nil
end

-- Lowest level a beast spawns at.
function ns.MinLevel(beast)
    local level = beast and beast.level
    if type(level) == "table" then return level[1] end
    return level or (beast and beast.minLevel)
end

-- "30-31", "60", or nil.
function ns.LevelText(beast)
    if not beast then return end
    local level = beast.level
    if type(level) == "table" then
        return level[1] == level[2] and tostring(level[1]) or (level[1] .. "-" .. level[2])
    elseif level then
        return tostring(level)
    elseif beast.minLevel then
        return beast.minLevel == beast.maxLevel and tostring(beast.minLevel)
            or (beast.minLevel .. "-" .. beast.maxLevel)
    end
end

-- Can the player tame this beast at their level? (Hunters tame beasts up to
-- their own level.)
function ns:CanTameNow(beast)
    local minLevel = ns.MinLevel(beast)
    return minLevel ~= nil and (UnitLevel("player") or 0) >= minLevel
end

-- What taming a beast teaches: { { name, rank = "Rank 4", passive } },
-- and where that comes from: "recorded" (seen in game right after a tame,
-- so it's Forever's own behaviour) or "data" (game data: Classic's spell
-- sets, Data/PetSpells.lua). Nil when neither knows the beast.
function ns:GetTaught(npcID)
    local recorded = self.db.taught[npcID]
    if recorded then
        return recorded.abilities or {}, "recorded"
    end
    local beast = ns.Beasts[npcID]
    if not beast then return end
    local set = beast.petSpells and ns.PetSpellSets and ns.PetSpellSets[beast.petSpells]
    local list = {}
    for _, ability in ipairs(set or {}) do
        table.insert(list, { name = ability.name, rank = ability.rank and ("Rank " .. ability.rank) or nil,
            chance = ability.chance })
    end
    return list, "data"
end

-- "Cower 3, Prowl 1" for a beast, or nil when nothing is known.
function ns:TaughtText(npcID)
    local list = self:GetTaught(npcID)
    if not list or #list == 0 then return end
    local parts = {}
    for _, ability in ipairs(list) do
        if not ability.passive then
            local text = ability.name .. (ability.rank and (" " .. ns.RankNumber(ability.rank)) or "")
            if ability.chance and ability.chance < 100 then
                text = text .. (" (%d%%)"):format(ability.chance)
            end
            table.insert(parts, text)
        end
    end
    return #parts > 0 and table.concat(parts, ", ") or nil
end

-- Spawn rarity of the NPC (rare spawns are worth announcing even when their
-- look is common).
function ns:IsRare(npcID)
    local beast = self:GetBeast(npcID)
    return beast ~= nil and (beast.rarity == "rare" or beast.rarity == "unique")
end

---------------------------------------------------------------------------
-- Looks
---------------------------------------------------------------------------
function ns:GetLooks(npcID)
    local list = npcLooks[npcID]
    if list and #list > 0 then
        return list
    end
    return { "npc:" .. npcID }
end

function ns:GetLookNPCs(lookID)
    local npcID = StandInNPC(lookID)
    if npcID then
        return { npcID }
    end
    return lookNPCs[lookID] or {}
end

-- The display ID an NPC wears for a look (NPCs of one look can differ in
-- size), for drawing that NPC.
function ns:GetSourceDisplay(lookID, npcID)
    local displays = lookDisplay[lookID]
    return displays and displays[npcID]
end

-- { label, fullName, family, model, modelName, skin, displayID, spirit,
--   rarity, standIn } or nil
function ns:GetLook(lookID)
    local npcID = StandInNPC(lookID)
    if not npcID then
        return ns.Looks[lookID]
    end
    local beast = self:GetBeast(npcID)
    if beast then
        return { label = beast.name, fullName = beast.name, family = beast.family, model = beast.model,
            modelName = beast.model, spirit = beast.spirit, rarity = beast.rarity or "common", standIn = true }
    end
end

-- A look confirmed in record.looks: keyed by look ID, or (saved before
-- looks were grouped) by any display ID of the look.
local function ConfirmedLook(record, lookID)
    local confirmed = record.looks
    if not confirmed then return end
    local status = confirmed[lookID]
    local data = type(lookID) == "number" and ns.LookData and ns.LookData[lookID]
    for _, displayID in ipairs(data and data.displays or {}) do
        local saved = confirmed[displayID]
        if saved == "tamed" then return "tamed" end
        status = status or saved
    end
    return status
end

-- Does this NPC record show this look? An NPC with a single look always shows
-- it; for NPCs with several, only looks confirmed in record.looks count.
local function RecordLookStatus(npcID, record, lookID)
    local confirmed = ConfirmedLook(record, lookID)
    if confirmed then
        return confirmed
    end
    if #ns:GetLooks(npcID) == 1 then
        if record.tamed then return "tamed" end
        if record.seen then return "seen" end
    end
end

-- "tamed", "seen" or nil
function ns:GetLookStatus(lookID)
    local status
    for _, npcID in ipairs(self:GetLookNPCs(lookID)) do
        local record = self.db.beasts[npcID]
        local npcStatus = record and RecordLookStatus(npcID, record, lookID)
        if npcStatus == "tamed" then
            return "tamed"
        end
        status = status or npcStatus
    end
    return status
end

-- Only discovered beasts proven tameable are in the dex.
local function InDex(npcID)
    local discovered = ns.db.discovered[npcID]
    return ns.Beasts[npcID] ~= nil or (discovered ~= nil and discovered.verified)
end

-- Calls fn(lookID, look) for every look in the collection: shipped looks,
-- shipped NPCs without look data, and discovered beasts proven tameable.
-- Returns the number of discovered beasts still waiting to be verified.
function ns:ForEachLook(fn)
    for lookID, look in pairs(ns.Looks) do
        fn(lookID, look)
    end
    for npcID, beast in pairs(ns.Beasts) do
        if not beast.looks or #beast.looks == 0 then
            local lookID = "npc:" .. npcID
            fn(lookID, self:GetLook(lookID))
        end
    end
    local unverified = 0
    for npcID, beast in pairs(self.db.discovered) do
        if beast.verified then
            local lookID = "npc:" .. npcID
            fn(lookID, self:GetLook(lookID))
        else
            unverified = unverified + 1
        end
    end
    return unverified
end

---------------------------------------------------------------------------
-- Dex view: families -> models -> looks -> sources
---------------------------------------------------------------------------
-- Everything the dex shows about one look. npcID is a representative NPC
-- (used to load the model when there's no display ID, and for zone/level).
function ns:GetLookInfo(lookID)
    local look = self:GetLook(lookID)
    if not look then return end
    local npcs = self:GetLookNPCs(lookID)
    local npcID = npcs[1]
    local beast = npcID and self:GetBeast(npcID)
    return {
        lookID = lookID,
        label = look.label,
        fullName = look.fullName or look.label,
        family = look.family or "Unknown",
        model = look.model or look.family or "Unknown",
        modelName = look.modelName or look.model or look.family or "Unknown",
        skin = look.skin,
        rarity = look.rarity or "common",
        spirit = look.spirit,
        displayID = look.displayID or (type(lookID) == "number" and lookID or nil),
        npcID = npcID,
        npcs = npcs,
        beast = beast,
        record = npcID and self.db.beasts[npcID],
        status = self:GetLookStatus(lookID),
    }
end

-- Every NPC that wears a look, as the look page lists them: { npcID, beast,
-- status, rarity, displayID }. Rares and uniques first, then by level.
function ns:GetLookSources(lookID)
    local sources = {}
    for _, npcID in ipairs(self:GetLookNPCs(lookID)) do
        local beast = self:GetBeast(npcID)
        if beast then
            table.insert(sources, {
                npcID = npcID, beast = beast, rarity = beast.rarity or "common",
                status = self:GetStatus(npcID), record = self.db.beasts[npcID],
                displayID = self:GetSourceDisplay(lookID, npcID),
            })
        end
    end
    table.sort(sources, function(a, b)
        local ra, rb = RARITY_ORDER[a.rarity] or 9, RARITY_ORDER[b.rarity] or 9
        if ra ~= rb then return ra < rb end
        local la, lb = ns.MinLevel(a.beast) or 0, ns.MinLevel(b.beast) or 0
        if la ~= lb then return la < lb end
        return a.beast.name < b.beast.name
    end)
    return sources
end

local function NewCounts(fields)
    fields.total, fields.seen, fields.tamed = 0, 0, 0
    return fields
end

local function CountInto(group, status)
    group.total = group.total + 1
    if status then group.seen = group.seen + 1 end
    if status == "tamed" then group.tamed = group.tamed + 1 end
end

-- Sorted list of families: { name, total, seen, tamed, rares = { total,
-- seen, tamed }, models = { { name, key, total, seen, tamed, looks = {
-- lookInfo, ... } }, ... } }. Looks sort rarest first. "seen" counts every
-- documented look, tamed ones included. Families the game has but the dex
-- has no looks for yet (new in Forever) are listed empty.
function ns:GetDexFamilies()
    local byName = {}
    local function Family(name)
        local family = byName[name]
        if not family then
            family = NewCounts({ name = name, models = {}, byModel = {}, rares = NewCounts({}) })
            byName[name] = family
        end
        return family
    end
    self:ForEachLook(function(lookID)
        local info = self:GetLookInfo(lookID)
        if not info then return end
        local family = Family(info.family)
        local group = family.byModel[info.model]
        if not group then
            group = NewCounts({ name = info.modelName, key = info.model, looks = {} })
            family.byModel[info.model] = group
            table.insert(family.models, group)
        end
        table.insert(group.looks, info)
        CountInto(group, info.status)
        CountInto(family, info.status)
    end)
    for _, rare in ipairs(self:GetRareBeasts()) do
        CountInto(Family(rare.beast.family or "Unknown").rares, rare.status)
    end
    for name in pairs(ns.FamilyData or {}) do
        Family(name)
    end

    local families = {}
    for _, family in pairs(byName) do
        family.byModel = nil
        table.sort(family.models, function(a, b) return a.name < b.name end)
        for _, group in ipairs(family.models) do
            table.sort(group.looks, function(a, b)
                local ra, rb = RARITY_ORDER[a.rarity] or 9, RARITY_ORDER[b.rarity] or 9
                if ra ~= rb then return ra < rb end
                return a.label < b.label
            end)
        end
        table.insert(families, family)
    end
    table.sort(families, function(a, b) return a.name < b.name end)
    return families
end

-- Every rare and unique beast, counted per NPC: { npcID, beast, rarity,
-- status, lookID }. Uniques first, then by family and level.
function ns:GetRareBeasts()
    local list = {}
    local function consider(npcID, beast)
        if (beast.rarity == "rare" or beast.rarity == "unique") and InDex(npcID) then
            table.insert(list, { npcID = npcID, beast = beast, rarity = beast.rarity,
                status = self:GetStatus(npcID), lookID = self:GetLooks(npcID)[1] })
        end
    end
    for npcID, beast in pairs(ns.Beasts) do consider(npcID, beast) end
    for npcID, beast in pairs(self.db.discovered) do consider(npcID, beast) end
    table.sort(list, function(a, b)
        local ra, rb = RARITY_ORDER[a.rarity] or 9, RARITY_ORDER[b.rarity] or 9
        if ra ~= rb then return ra < rb end
        local fa, fb = a.beast.family or "", b.beast.family or ""
        if fa ~= fb then return fa < fb end
        local la, lb = ns.MinLevel(a.beast) or 0, ns.MinLevel(b.beast) or 0
        if la ~= lb then return la < lb end
        return a.beast.name < b.beast.name
    end)
    return list
end

-- Award any achievements (Points.lua), then let the dex window refresh.
local function NotifyChanged()
    if ns.CheckAchievements then
        ns:CheckAchievements()
    end
    if ns.OnChallengeProgress then
        ns:OnChallengeProgress()
    end
    if ns.OnCollectionChanged then
        ns:OnCollectionChanged()
    end
end

-- Looks of this NPC that are documented ("seen" or "tamed"), or tamed only.
local function LooksWith(npcID, tamedOnly)
    local found = {}
    for _, lookID in ipairs(ns:GetLooks(npcID)) do
        local status = ns:GetLookStatus(lookID)
        if status == "tamed" or (status and not tamedOnly) then
            found[lookID] = true
        end
    end
    return found
end

-- Tell the toast about each look that just joined the dex (kind "seen") or
-- was just tamed (kind "tamed"). A rare or unique NPC gets its own toast
-- the first time, even when its look was already in the dex.
local function Announce(npcID, before, after, kind, firstForNPC)
    if not ns.ShowDiscovery or not InDex(npcID) then return end
    local announced = false
    for lookID in pairs(after) do
        if not before[lookID] then
            ns:ShowDiscovery(lookID, kind, ns:IsRare(npcID) and npcID or nil)
            announced = true
        end
    end
    if not announced and firstForNPC and ns:IsRare(npcID) then
        ns:ShowDiscovery(ns:GetLooks(npcID)[1], kind, npcID)
    end
end

---------------------------------------------------------------------------
-- Recording
---------------------------------------------------------------------------

-- Record or update a beast that isn't in Data/Beasts.lua.
-- info: { name, family, level, zone, classification, tamed }
function ns:Discover(npcID, info)
    if ns.Beasts[npcID] then return end
    local beast = self.db.discovered[npcID]
    if not beast then
        beast = { name = info.name, family = info.family, zones = {}, rarity = "common" }
        self.db.discovered[npcID] = beast
        self:Debug("discovered beast not in data:", info.name, npcID)
    end
    beast.family = beast.family or info.family
    if info.level and info.level > 0 then
        beast.minLevel = math.min(beast.minLevel or info.level, info.level)
        beast.maxLevel = math.max(beast.maxLevel or info.level, info.level)
    end
    if info.zone and info.zone ~= "" then
        beast.zones[info.zone] = true
    end
    if info.classification == "rare" or info.classification == "rareelite" then
        beast.rarity = "rare"
    end
    -- A beast with a pet family isn't necessarily tameable; a real tame proves it.
    if info.tamed then
        beast.verified = true
    end
end

-- Remember exactly which look was seen or tamed, when we know it
-- (info.lookID). Never downgrades a tamed look to seen.
local function ConfirmLook(record, lookID, status)
    if not lookID then return end
    lookID = type(lookID) == "number" and LookOf(lookID) or lookID
    record.looks = record.looks or {}
    if record.looks[lookID] ~= "tamed" then
        record.looks[lookID] = status
    end
end

function ns:MarkSeen(npcID, info)
    self:Discover(npcID, info)
    local before = LooksWith(npcID)
    local record = self:GetRecord(npcID, true)
    local now = time()
    local firstSighting = not record.seen
    if firstSighting then
        record.seen = now
        if self:IsRare(npcID) and self.db.settings.announce then
            self:Print("First sighting of a rare:", "|cff0070dd" .. info.name .. "|r")
        end
    end
    record.lastSeen = now
    record.lastZone = info.zone
    if info.speed then
        record.speed = info.speed -- measured in game (Tracking.lua)
    end
    ConfirmLook(record, info.lookID, "seen")
    if firstSighting then
        Announce(npcID, before, LooksWith(npcID), "seen", true)
        NotifyChanged()
    end
end

-- source: "tame" (watched it happen), "pet" or "stable" (matched an existing pet)
-- info.lookID: the exact look, if known.
-- Returns true if this added a new look (or a new rare) to the collection.
function ns:MarkTamed(npcID, info, source)
    info.tamed = true
    self:Discover(npcID, info)
    local before = LooksWith(npcID, true)
    local record = self:GetRecord(npcID, true)
    local firstTame = not record.tamed
    local now = time()
    record.seen = record.seen or now
    record.tamed = record.tamed or now
    record.firstTamedBy = record.firstTamedBy or ns.charKey
    record.source = record.source or source
    if source == "tame" then
        record.tameCount = (record.tameCount or 0) + 1
    end
    ConfirmLook(record, info.lookID, "tamed")

    local after = LooksWith(npcID, true)
    local isNew = false
    for lookID in pairs(after) do
        if not before[lookID] then
            isNew = true
        end
    end
    local newRare = firstTame and self:IsRare(npcID)
    -- Toast only tames watched as they happen, not pets found at login.
    if source == "tame" then
        Announce(npcID, before, after, "tamed", firstTame)
    end
    if (isNew or newRare) and self.db.settings.announce then
        local stats = self:GetStats()
        if newRare then
            self:Print(("Tamed the rare |cff0070dd%s|r! (%d/%d rares tamed)"):format(info.name, stats.raresTamed,
                stats.rares))
        else
            self:Print(("Added %s to your collection! (%d/%d looks)"):format(info.name, stats.tamed, stats.total))
        end
    end
    if isNew or firstTame then
        NotifyChanged()
    end
    return isNew or newRare
end

-- Find a beast by name (and family, if given). Returns an npcID only when
-- exactly one beast matches, so renamed or ambiguous pets stay unmatched.
function ns:MatchByName(name, family)
    if not name then return end
    local found, count = nil, 0
    local function check(npcID, beast)
        if beast.name == name and (not family or not beast.family or beast.family == family) then
            found, count = npcID, count + 1
        end
    end
    for npcID, beast in pairs(ns.Beasts) do check(npcID, beast) end
    for npcID, beast in pairs(self.db.discovered) do check(npcID, beast) end
    if count == 1 then
        return found
    end
end

---------------------------------------------------------------------------
-- Stats: looks, plus rare and unique beasts counted per NPC
---------------------------------------------------------------------------
function ns:GetStats()
    local stats = { total = 0, seen = 0, tamed = 0, rares = 0, raresSeen = 0, raresTamed = 0,
        byRarity = { rare = NewCounts({}), unique = NewCounts({}) } }
    stats.unverified = self:ForEachLook(function(lookID)
        CountInto(stats, self:GetLookStatus(lookID))
    end)
    for _, rare in ipairs(self:GetRareBeasts()) do
        CountInto(stats.byRarity[rare.rarity], rare.status)
        stats.rares = stats.rares + 1
        if rare.status then stats.raresSeen = stats.raresSeen + 1 end
        if rare.status == "tamed" then stats.raresTamed = stats.raresTamed + 1 end
    end
    return stats
end

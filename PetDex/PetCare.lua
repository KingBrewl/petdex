-- Pet care: what the active pet needs, for the Pet Care tab and a gentle
-- reminder in chat.
--
-- - Happiness (a happy pet deals 125% damage, an unhappy one 75% and loses
--   loyalty), with what it eats.
-- - Training points left to spend, or overspent.
-- - Abilities below the best rank for the pet's level: Claw Rank 2 on a
--   level 50 pet should be Rank 7. Rank levels come from the game data
--   (Data/PetAbilities.lua). Whether the hunter already knows the better
--   rank comes from the Beast Training window (char.training); if not, the
--   advice names beasts that teach it.
-- - Family abilities the pet could have learned by now and hasn't.
local _, ns = ...

-- Learned from a pet trainer rather than from a tamed beast.
local TRAINER_TAUGHT = {
    ["Growl"] = true, ["Great Stamina"] = true, ["Natural Armor"] = true, ["Arcane Resistance"] = true,
    ["Fire Resistance"] = true, ["Frost Resistance"] = true, ["Nature Resistance"] = true,
    ["Shadow Resistance"] = true,
}
-- Families learn one of these each; knowing either is enough.
local EITHER = { Bite = "Claw", Claw = "Bite" }

-- Game API calls go through PetAPI.lua (Forever's C_PetInfo and friends).
local function Call(...)
    return ns.SafeCall(...)
end

-- Highest rank of an ability a pet of this level can use, and the level it
-- needs. Ranks the data has no level for are skipped.
function ns:BestRankFor(name, petLevel)
    local entry = ns.PetAbilities and ns.PetAbilities[name]
    if not entry or not petLevel then return end
    local best, bestLevel
    for rank, data in pairs(entry.ranks) do
        if data.level and data.level <= petLevel and (not best or rank > best) then
            best, bestLevel = rank, data.level
        end
    end
    return best, bestLevel
end

-- Pet level a rank needs, if known.
function ns:RankLevel(name, rank)
    local entry = ns.PetAbilities and ns.PetAbilities[name]
    local data = entry and entry.ranks[rank]
    return data and data.level
end

-- Beasts that teach an ability at this rank or better, best to go for
-- first: ones you can tame now, then the most widespread. { npcID, rank }.
function ns:FindTeachers(name, minRank, limit)
    local found = {}
    local function consider(npcID)
        for _, ability in ipairs(self:GetTaught(npcID) or {}) do
            local rank = ns.RankNumber(ability.rank)
            if ability.name == name and rank >= minRank then
                table.insert(found, { npcID = npcID, rank = rank, beast = self:GetBeast(npcID) })
                return
            end
        end
    end
    for npcID in pairs(ns.Beasts) do consider(npcID) end
    for npcID in pairs(self.db.taught) do
        if not ns.Beasts[npcID] then consider(npcID) end
    end
    table.sort(found, function(a, b)
        local nowA, nowB = self:CanTameNow(a.beast), self:CanTameNow(b.beast)
        if nowA ~= nowB then return nowA end
        if a.rank ~= b.rank then return a.rank < b.rank end
        local spawnsA, spawnsB = a.beast and a.beast.spawns or 0, b.beast and b.beast.spawns or 0
        if spawnsA ~= spawnsB then return spawnsA > spawnsB end
        return a.npcID < b.npcID
    end)
    local result = {}
    for i = 1, math.min(limit or #found, #found) do result[i] = found[i] end
    return result
end

-- "Panther (level 32-33, Stranglethorn Vale)"
local function TeacherText(teacher)
    local beast = teacher.beast
    if not beast then return "a beast PetDex recorded" end
    local parts = {}
    local level = ns.LevelText(beast)
    if level then table.insert(parts, "level " .. level) end
    local zone = ns:GetBeastZone(beast)
    if zone then table.insert(parts, zone) end
    return beast.name .. (#parts > 0 and (" (" .. table.concat(parts, ", ") .. ")") or "")
end
ns.TeacherText = TeacherText

local HAPPINESS = {
    [1] = { status = "bad", title = "Unhappy", text = "Deals 75% damage and is losing loyalty. Feed it now." },
    [2] = { status = "warn", title = "Content", text = "Feed it to make it happy: +25% damage." },
    [3] = { status = "good", title = "Happy", text = "Deals 125% damage. Keep it fed." },
}

-- Everything the Pet Care tab shows about the active pet, or nil when
-- there's no pet out. { name, level, family, checks = { { status, title,
-- text, icon } }, abilities = { { name, rank, best, bestLevel, known,
-- passive, icon, status, advice, teachers } }, attention }
function ns:GetPetCare()
    if not UnitExists("pet") then return end
    local care = { checks = {}, abilities = {}, attention = 0 }
    care.name = Call(UnitName, "pet") or "Your pet"
    care.level = Call(UnitLevel, "pet")
    care.family = Call(UnitCreatureFamily, "pet")
    local playerLevel = UnitLevel("player") or 0
    local char = ns.GetCharData()
    local known = char.training or {}
    local knowsTraining = next(known) ~= nil

    local function Check(status, title, text, icon)
        table.insert(care.checks, { status = status, title = title, text = text, icon = icon })
        if status ~= "good" and status ~= "info" then care.attention = care.attention + 1 end
    end

    -- Happiness and food.
    local happiness = ns.Pet.Happiness()
    local foods = ns.Pet.FoodTypes()
    local familyData = care.family and ns.FamilyData and ns.FamilyData[care.family]
    if #foods == 0 and familyData then foods = familyData.diet end
    local diet = #foods > 0 and (" Eats: " .. table.concat(foods, ", ") .. ".") or ""
    local mood = happiness and HAPPINESS[happiness]
    if mood then
        Check(mood.status, mood.title, mood.text .. (mood.status ~= "good" and diet or ""),
            "Interface\\Icons\\Ability_Hunter_BeastTraining")
    end

    -- Training points.
    local total, spent = ns.Pet.TrainingPoints()
    if total then
        local free = total - (spent or 0)
        if free < 0 then
            Check("bad", "Training points overspent",
                ("%d over. Some abilities stop working until its loyalty grows."):format(-free),
                "Interface\\Icons\\Ability_Hunter_BeastTraining")
        elseif free > 0 then
            Check("warn", ("%d training points to spend"):format(free),
                "Spend them at Beast Training on new abilities or ranks.",
                "Interface\\Icons\\Ability_Hunter_BeastTraining")
        end
        care.trainingPoints = { total = total, free = free }
    end
    care.loyalty = ns.Pet.Loyalty()

    -- Level.
    if care.level and playerLevel - care.level >= 4 then
        Check("warn", ("%d levels below you"):format(playerLevel - care.level),
            "Pets earn more experience while behind you; take it hunting.", "Interface\\Icons\\Spell_Holy_BlessingOfStamina")
    end
    if not knowsTraining and ns.playerClass == "HUNTER" then
        Check("info", "Open Beast Training once",
            "Then PetDex knows which ability ranks you've learned and can tell you what to teach.",
            "Interface\\Icons\\Ability_Hunter_BeastTraining")
    end

    -- Abilities: each known one against the best rank for the pet's level.
    local has = {}
    for _, ability in ipairs(ns:GetPetAbilities()) do
        local entry = ns.PetAbilities and ns.PetAbilities[ability.name]
        if entry then
            local rank = ns.RankNumber(ability.rank)
            has[ability.name] = math.max(has[ability.name] or 0, rank)
        end
    end
    for name, rank in pairs(has) do
        local entry = ns.PetAbilities[name]
        local best, bestLevel = ns:BestRankFor(name, care.level)
        local item = { name = name, rank = rank, best = best, bestLevel = bestLevel, known = known[name],
            passive = entry.passive, icon = entry.icon, spell = entry.ranks[rank] and entry.ranks[rank].spell }
        if best and best > rank then
            item.status = "warn"
            care.attention = care.attention + 1
            if TRAINER_TAUGHT[name] then
                item.advice = ("Rank %d is ready (pet level %d): learn it from a pet trainer."):format(best, bestLevel)
            elseif known[name] and known[name] >= best then
                item.advice = ("You know Rank %d: teach it at Beast Training."):format(best)
            else
                local teachers = ns:FindTeachers(name, best, 2)
                item.teachers = teachers
                local parts = {}
                if known[name] and known[name] > rank then
                    table.insert(parts, ("You know Rank %d: teach it at Beast Training."):format(known[name]))
                end
                if #teachers > 0 then
                    table.insert(parts, ("For Rank %d, tame %s."):format(best, TeacherText(teachers[1])))
                else
                    table.insert(parts, ("Rank %d is ready at pet level %d."):format(best, bestLevel))
                end
                item.advice = table.concat(parts, " ")
            end
        else
            item.status = "good"
            local nextLevel = ns:RankLevel(name, rank + 1)
            local maxRank = 0
            for r in pairs(entry.ranks) do maxRank = math.max(maxRank, r) end
            if nextLevel then
                item.advice = ("Best rank for its level. Rank %d at pet level %d."):format(rank + 1, nextLevel)
            elseif rank < maxRank then
                -- The game data doesn't say what level the next rank needs.
                item.advice = ("Rank %d of %d.%s"):format(rank, maxRank,
                    TRAINER_TAUGHT[name] and " Higher ranks come from a pet trainer." or "")
            else
                item.advice = "Highest rank."
            end
        end
        table.insert(care.abilities, item)
    end

    -- Family abilities it could have by now.
    for _, name in ipairs(care.family and ns.FamilyAbilities and ns.FamilyAbilities[care.family] or {}) do
        local other = EITHER[name]
        local hasOther = other and has[other]
        if not has[name] and not hasOther then
            local best, bestLevel = ns:BestRankFor(name, care.level)
            if best then
                local entry = ns.PetAbilities[name]
                local item = { name = name, rank = 0, best = best, bestLevel = bestLevel, known = known[name],
                    icon = entry.icon, status = "missing", spell = entry.ranks[best] and entry.ranks[best].spell }
                local teachers = (known[name] and known[name] >= 1) and {} or ns:FindTeachers(name, 1, 2)
                item.teachers = teachers
                if known[name] then
                    item.advice = ("Not learned. You know Rank %d: teach it at Beast Training."):format(
                        math.min(known[name], best))
                elseif #teachers > 0 then
                    item.advice = ("Not learned. Tame %s to learn it."):format(TeacherText(teachers[1]))
                else
                    item.advice = ("Not learned. Rank 1 needs pet level %d."):format(ns:RankLevel(name, 1) or bestLevel)
                end
                care.attention = care.attention + 1
                table.insert(care.abilities, item)
            end
        end
    end
    local ORDER = { missing = 1, warn = 2, good = 3 }
    table.sort(care.abilities, function(a, b)
        if a.status ~= b.status then return (ORDER[a.status] or 9) < (ORDER[b.status] or 9) end
        if (a.passive or false) ~= (b.passive or false) then return not a.passive end
        return a.name < b.name
    end)
    return care
end

---------------------------------------------------------------------------
-- Reminders: the tab label shows how many things need doing, and chat
-- mentions new ability upgrades once (e.g. after a pet level up).
---------------------------------------------------------------------------
local queued = false
local function UpdateReminders()
    queued = false
    if ns.playerClass ~= "HUNTER" or not ns.db then return end
    local care = ns:GetPetCare()
    if ns.SetTabLabel then
        ns:SetTabLabel("pets", care and care.attention > 0 and ("Pet Care (%d)"):format(care.attention) or nil)
    end
    if not care then return end
    local upgrades, keys = {}, {}
    for _, item in ipairs(care.abilities) do
        if item.status == "warn" or item.status == "missing" then
            table.insert(keys, item.name .. ":" .. item.best)
            table.insert(upgrades, item.status == "missing" and (item.name .. " (not learned)")
                or ("%s %d -> %d"):format(item.name, item.rank, item.best))
        end
    end
    table.sort(keys)
    local key = care.name .. "|" .. table.concat(keys, ",")
    local char = ns.GetCharData()
    if #upgrades > 0 and char.careNotice ~= key and ns.db.settings.announce then
        ns:Print(("%s can learn better abilities: %s. Open |cffffd100/petdex|r, Pet Care."):format(care.name,
            table.concat(upgrades, ", ")))
    end
    char.careNotice = key
end

local function Queue()
    if queued then return end
    queued = true
    C_Timer.After(2, UpdateReminders)
end
for _, event in ipairs({ "UNIT_PET", "PET_BAR_UPDATE", "UNIT_HAPPINESS", "PLAYER_ENTERING_WORLD" }) do
    ns:On(event, Queue)
end
ns:On("UNIT_LEVEL", function(_, unit)
    if unit == "pet" then Queue() end
end)
-- The Beast Training window tells us which ranks the hunter knows.
ns:On("CRAFT_CLOSE", Queue)

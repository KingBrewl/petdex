-- The hunter pet API, for both engines.
--
-- WoW Forever runs on the modern engine with its own ("camelot") interface,
-- and its pet functions moved into namespaces, as Forever's own UI code
-- shows (Blizzard_FrameXML/PetHappiness.lua, Blizzard_StableUI,
-- Blizzard_TrainerUI, Blizzard_PlayerSpells):
--   happiness, diet, loyalty, training points   C_PetInfo
--   stable pets                                 C_StableInfo (tables, not lists)
--   the pet's spellbook                         C_SpellBook, Enum.SpellBookSpellBank.Pet
--   Beast Training                              the trainer window (TRAINER_SHOW,
--                                               C_Trainer.GetTrainerType() == Pet),
--                                               not Classic's Craft window
-- Each function here tries Forever's API first, then the old global, so
-- the addon keeps working on either.
local _, ns = ...

local Pet = {}
ns.Pet = Pet

-- Calls fn safely; nothing on a missing function, an error or a secret
-- value. Counts returns itself, since APIs can return nils in between.
local function Pack(...)
    return select("#", ...), { ... }
end

local function Call(fn, ...)
    if type(fn) ~= "function" then return end
    local count, results = Pack(pcall(fn, ...))
    if not results[1] then return end
    for i = 2, count do
        if ns.IsSecret(results[i]) then return end
    end
    return unpack(results, 2, count)
end
ns.SafeCall = Call

local function Namespace(name, key)
    local space = _G[name]
    return space and space[key]
end

-- 1 unhappy, 2 content, 3 happy; and the damage percent when the API says.
function Pet.Happiness()
    local happiness, damage = Call(Namespace("C_PetInfo", "GetPetHappiness"))
    if happiness then return happiness, damage end
    return Call(GetPetHappiness)
end

-- { "Meat", "Fish", ... }
function Pet.FoodTypes()
    local foods = Call(Namespace("C_PetInfo", "GetPetFoodTypes"))
    if type(foods) == "table" then return foods end
    return { Call(GetPetFoodTypes) }
end

function Pet.Loyalty()
    local loyalty = Call(Namespace("C_PetInfo", "GetPetLoyalty"))
    if loyalty and loyalty ~= "" then return loyalty end
    loyalty = Call(GetPetLoyalty)
    return loyalty ~= "" and loyalty or nil
end

-- total, spent
function Pet.TrainingPoints()
    local total, spent = Call(Namespace("C_PetInfo", "GetPetTrainingPoints"))
    if total then return total, spent or 0 end
    return Call(GetPetTrainingPoints)
end

function Pet.Icon()
    return Call(GetPetIcon) or Call(Namespace("C_PetInfo", "GetPetIcon"))
end

---------------------------------------------------------------------------
-- The pet's spellbook
---------------------------------------------------------------------------
-- spellID -> { name, rank } for every pet ability rank (Data/PetAbilities.lua),
-- for when the spellbook gives an ID but no "Rank 4".
local rankOfSpell
local function RankOfSpell(spellID)
    if not rankOfSpell then
        rankOfSpell = {}
        for name, entry in pairs(ns.PetAbilities or {}) do
            for rank, data in pairs(entry.ranks) do
                rankOfSpell[data.spell] = { name = name, rank = rank }
            end
        end
    end
    return spellID and rankOfSpell[spellID]
end

local function RankText(subName, spellID)
    if subName and subName:match("%d") then return subName end
    local known = RankOfSpell(spellID)
    return known and ("Rank " .. known.rank) or nil
end

-- { { name, rank = "Rank 4", passive, spellID }, ... }
function Pet.Abilities()
    local abilities = {}
    local HasPetSpells = Namespace("C_SpellBook", "HasPetSpells")
    local GetItemInfo = Namespace("C_SpellBook", "GetSpellBookItemInfo")
    local bank = Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Pet
    local count = HasPetSpells and Call(HasPetSpells)
    if count and count > 0 and GetItemInfo and bank then
        for i = 1, count do
            local info = Call(GetItemInfo, i, bank)
            local known = info and RankOfSpell(info.spellID)
            local name = info and (info.name or (known and known.name))
            if name then
                table.insert(abilities, { name = name, rank = RankText(info.subName, info.spellID),
                    passive = info.isPassive and true or nil, spellID = info.spellID })
            end
        end
        return abilities
    end
    -- The old spellbook.
    count = Call(HasPetSpells or _G.HasPetSpells)
    if not count or count == 0 then return abilities end
    local bookType = BOOKTYPE_PET or "pet"
    for i = 1, count do
        local name, rank = Call(GetSpellBookItemName, i, bookType)
        if not name then
            name, rank = Call(GetSpellName, i, bookType)
        end
        if name then
            table.insert(abilities, { name = name, rank = (rank ~= "" and rank) or nil,
                passive = Call(IsPassiveSpell, i, bookType) and true or nil })
        end
    end
    return abilities
end

---------------------------------------------------------------------------
-- Stable
---------------------------------------------------------------------------
-- Pets in the stable: { slot, name, level, family, icon, creatureID }.
function Pet.StablePets()
    local pets = {}
    local GetInfo = Namespace("C_StableInfo", "GetStablePetInfo")
    if GetInfo then
        local slots = (Constants and Constants.PetConsts and Constants.PetConsts.NUM_PET_SLOTS_HUNTER) or 25
        for slot = 0, slots do
            local info = Call(GetInfo, slot)
            if type(info) == "table" and info.name then
                table.insert(pets, { slot = info.slotID or slot, name = info.name, level = info.level,
                    family = info.familyName, icon = info.icon, creatureID = info.creatureID })
            end
        end
        return pets
    end
    if not GetStablePetInfo then return pets end
    local slots = Call(GetNumStableSlots) or 0
    for slot = 0, slots do -- slot 0 is the active pet
        local icon, name, level, family = Call(GetStablePetInfo, slot)
        if name then
            table.insert(pets, { slot = slot, name = name, level = level, family = family, icon = icon })
        end
    end
    return pets
end

---------------------------------------------------------------------------
-- Beast Training: the abilities the hunter has learned, by highest rank
---------------------------------------------------------------------------
-- Forever opens Beast Training in the trainer window, as a pet trainer with
-- no NPC behind it. Every ability listed there is one the hunter knows
-- (rows the pet already has may be filtered out, but the pet's spellbook
-- covers those). Returns { [name] = rank } or nil when this isn't Beast
-- Training.
function Pet.ReadBeastTraining()
    local GetTrainerType = Namespace("C_Trainer", "GetTrainerType")
    local petType = Enum and Enum.TrainerType and Enum.TrainerType.Pet
    if GetTrainerType and petType ~= nil and Call(GetTrainerType) ~= petType then return end
    -- A pet trainer NPC sells ranks you don't know yet; only the window
    -- opened from the spell lists what you know.
    if UnitExists("npc") then return end
    local count = Call(GetNumTrainerServices) or 0
    local known = {}
    for i = 1, count do
        local name, kind, _, _, subText = Call(GetTrainerServiceInfo, i)
        if name and kind ~= "header" then
            -- "Claw" with "Rank 7", or "Claw (Rank 7)".
            local base, inName = name:match("^(.-)%s*%((.-)%)$")
            local ability = base or name
            if ns.PetAbilities and ns.PetAbilities[ability] then
                local rank = ns.RankNumber(subText ~= "" and subText or inName)
                known[ability] = math.max(known[ability] or 0, rank)
            end
        end
    end
    return next(known) and known or nil
end

---------------------------------------------------------------------------
-- /petdex petinfo: what this client's pet API returns, for bug reports.
---------------------------------------------------------------------------
function Pet.Report()
    local function has(space, key) return Namespace(space, key) and "yes" or "no" end
    ns:Print("Pet API on this client:")
    print(("  C_PetInfo: %s   C_StableInfo: %s   C_SpellBook pet bank: %s   C_Trainer: %s"):format(
        has("C_PetInfo", "GetPetHappiness"), has("C_StableInfo", "GetStablePetInfo"),
        (Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Pet) and "yes" or "no",
        has("C_Trainer", "GetTrainerType")))
    if not UnitExists("pet") then
        print("  No pet out.")
    else
        local happiness, damage = Pet.Happiness()
        local total, spent = Pet.TrainingPoints()
        print(("  Happiness %s%s, loyalty %s, training points %s/%s, eats %s"):format(tostring(happiness),
            damage and (" (" .. damage .. "% damage)") or "", tostring(Pet.Loyalty()), tostring(total),
            tostring(spent), table.concat(Pet.FoodTypes(), ", ")))
        local list = {}
        for _, ability in ipairs(Pet.Abilities()) do
            table.insert(list, ability.name .. (ability.rank and (" " .. ability.rank) or "")
                .. (ability.passive and " (passive)" or ""))
        end
        print("  Abilities: " .. (#list > 0 and table.concat(list, ", ") or "none found"))
    end
    local training = ns.GetCharData().training
    local list = {}
    for name, rank in pairs(training or {}) do table.insert(list, name .. " " .. rank) end
    table.sort(list)
    print("  Beast Training ranks known: " .. (#list > 0 and table.concat(list, ", ")
        or "not read yet (open Beast Training)"))
    print(("  Stable: %d pets read"):format(#Pet.StablePets()))
end

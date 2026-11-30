-- The Daily Tame Challenge: roll for a beast you haven't tamed, then go and
-- tame the one it lands on. Made for streams and short videos: a roll, a
-- target, a timer, and a fanfare when it's done.
--
-- The pool is untamed looks (and, if chosen, untamed rare beasts), each
-- with one beast to go and tame: one you can tame now if there is one,
-- the most widespread otherwise. Options: only looks you've documented,
-- only beasts you can tame at your level, rares included.
--
-- Saved in ns.db.challenge (account-wide):
--   options  { seenOnly, levelOnly, rares }
--   active   { lookID, npcID, rare, started, char }
--   history  { { lookID, npcID, rare, started, finished, char }, ... } newest first
local _, ns = ...

local HISTORY_LIMIT = 50
local DEFAULT_OPTIONS = { seenOnly = true, levelOnly = true, rares = true }

local function State()
    local state = ns.db.challenge
    if not state then
        state = { history = {} }
        ns.db.challenge = state
    end
    state.options = state.options or {}
    for key, value in pairs(DEFAULT_OPTIONS) do
        if state.options[key] == nil then state.options[key] = value end
    end
    state.history = state.history or {}
    return state
end

function ns:GetChallengeOptions()
    return State().options
end

function ns:GetChallengeHistory()
    return self.db and State().history or {}
end

function ns:GetActiveChallenge()
    return self.db and State().active
end

-- "45s", "12m 30s", "1h 05m", "2d 3h"
function ns.DurationShort(seconds)
    seconds = math.max(0, math.floor(seconds or 0))
    if seconds < 60 then return seconds .. "s" end
    if seconds < 3600 then return ("%dm %02ds"):format(seconds / 60, seconds % 60) end
    if seconds < 86400 then return ("%dh %02dm"):format(seconds / 3600, (seconds % 3600) / 60) end
    return ("%dd %dh"):format(seconds / 86400, (seconds % 86400) / 3600)
end

-- The beast to send the hunter to for a look: tameable now first, then the
-- most spawn points. With levelOnly, only beasts tameable now count.
local function PickSource(lookID, levelOnly)
    local best, bestScore
    for _, source in ipairs(ns:GetLookSources(lookID)) do
        local beast = source.beast
        local now = ns:CanTameNow(beast)
        if not levelOnly or now then
            local score = (now and 100000 or 0) + (beast.spawns or 0) * 10 - (beast.elite and 500 or 0)
            if not bestScore or score > bestScore then
                best, bestScore = source, score
            end
        end
    end
    return best
end

-- Everything a roll can land on: { lookID, npcID, rare, info, beast }.
function ns:GetChallengePool(options)
    options = options or self:GetChallengeOptions()
    local pool = {}
    self:ForEachLook(function(lookID)
        local status = self:GetLookStatus(lookID)
        if status ~= "tamed" and (status or not options.seenOnly) then
            local source = PickSource(lookID, options.levelOnly)
            if source then
                table.insert(pool, { lookID = lookID, npcID = source.npcID, beast = source.beast,
                    info = self:GetLookInfo(lookID) })
            end
        end
    end)
    if options.rares then
        for _, rare in ipairs(self:GetRareBeasts()) do
            local beast = rare.beast
            if rare.status ~= "tamed" and (rare.status or not options.seenOnly)
                and (not options.levelOnly or self:CanTameNow(beast)) then
                table.insert(pool, { lookID = rare.lookID, npcID = rare.npcID, rare = true, beast = beast,
                    info = self:GetLookInfo(rare.lookID) })
            end
        end
    end
    return pool
end

-- What the challenge is called: the rare's name, or the look's.
function ns:ChallengeName(entry)
    if entry.rare then
        local beast = self:GetBeast(entry.npcID)
        return beast and beast.name or "?"
    end
    local info = self:GetLookInfo(entry.lookID)
    return info and info.fullName or "?"
end

function ns:StartChallenge(entry)
    State().active = { lookID = entry.lookID, npcID = entry.npcID, rare = entry.rare, started = time(),
        char = ns.charKey }
    self:Print(("Challenge accepted: tame %s! Find %s%s."):format(self:ChallengeName(entry),
        entry.beast and entry.beast.name or "it",
        entry.beast and ns:GetBeastZone(entry.beast) and (" in " .. ns:GetBeastZone(entry.beast)) or ""))
    if self.OnCollectionChanged then self:OnCollectionChanged() end
end

function ns:AbandonChallenge()
    local state = State()
    if state.active then
        self:Print(("Gave up on %s."):format(self:ChallengeName(state.active)))
    end
    state.active = nil
    if self.OnCollectionChanged then self:OnCollectionChanged() end
end

local function IsDone(active)
    if active.rare then
        return ns:GetStatus(active.npcID) == "tamed"
    end
    return ns:GetLookStatus(active.lookID) == "tamed"
end

-- Called by Collection.lua whenever the collection changes.
function ns:OnChallengeProgress()
    local state = State()
    local active = state.active
    if not active or not IsDone(active) then return end
    state.active = nil
    active.finished = time()
    table.insert(state.history, 1, active)
    while #state.history > HISTORY_LIMIT do table.remove(state.history) end
    local seconds = active.finished - active.started
    self:Print(("|cffffd100Challenge complete!|r Tamed %s in %s."):format(self:ChallengeName(active),
        ns.DurationShort(seconds)))
    if self.ShowChallengeToast then
        self:ShowChallengeToast(active.lookID, active.rare and active.npcID or nil, seconds)
    end
    if self.CheckAchievements then self:CheckAchievements() end
end

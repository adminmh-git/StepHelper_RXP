-- RXP Step Helper - repairs RestedXP's own "Missing pre-requisites" warning
--
-- RestedXP (functions.lua) asks Questie with colon calls: db:GetQuest(id), db:IsDoable(id). Questie 12 defines
-- both as plain functions, QuestieDB.GetQuest(questId) and QuestieDB.IsDoable(questId, ...), so the colon call hands
-- Questie its own module table as the quest id, Questie answers nil, and RestedXP silently skips its pre-quest check
-- (red icon + tooltip on the step), its Questie quest names and its Questie objectives.
--
-- The fix wraps the two functions: a call whose first argument is the QuestieDB module itself is a colon call and
-- gets the module dropped; every other call goes through untouched. It is only installed after a probe has shown
-- that Questie's GetQuest really is the plain-function kind, so a Questie that goes back to colon functions is left
-- alone.
--
-- The quest RestedXP gets back is made safe for the code paths that were dead until now: RestedXP does
-- db:GetQuest(preQuestId).name and db:GetItem(objectiveItemId).name without nil checks, so pre-quests and item
-- objectives Questie doesn't know are left out of the copy it sees.
local ADDON, ns = ...
local Shim = {}
ns.Shim = Shim

Shim.status = "waiting for Questie"
Shim.colonCalls = 0

local DB
local wrappedGetQuest, wrappedIsDoable, origGetQuest, origIsDoable
local decided -- "installed" or "notneeded" once known
local probeTries, nextProbe = 0, 0

-- Quests every Classic-based Questie database has (starting-zone quests of all races)
local PROBE_IDS = { 783, 4641, 747, 364, 456, 3901 }

local safeCopies = setmetatable({}, { __mode = "k" })

local function questExists(id)
    local ok, name = pcall(DB.QueryQuestSingle, id, "name")
    return ok and name ~= nil
end

local function itemExists(id)
    if type(DB.GetItem) ~= "function" then return true end
    local ok, item = pcall(DB.GetItem, DB, id)
    return ok and type(item) == "table" and item.name ~= nil
end

-- Keeps only known quests; a negative id ("must be completed") becomes its positive id for RestedXP
local function knownQuests(list)
    if type(list) ~= "table" then return list, false end
    local out, changed = {}, false
    for _, id in ipairs(list) do
        if type(id) == "number" and id < 0 then
            id = -id
            changed = true
        end
        if type(id) == "number" and questExists(id) then
            out[#out + 1] = id
        else
            changed = true
        end
    end
    return out, changed
end

local function knownObjectives(list)
    if type(list) ~= "table" then return list, false end
    local out, changed = {}, false
    for i, o in pairs(list) do
        if type(o) == "table" and o.Type == "item" and not itemExists(o.Id) then
            -- No Text: RestedXP then reads the objective from the game instead
            out[i] = { Type = "unknown", Id = o.Id }
            changed = true
        else
            out[i] = o
        end
    end
    return out, changed
end

local function safeQuest(q)
    if type(q) ~= "table" then return q end
    local cached = safeCopies[q]
    if cached then return cached end
    local single, c1 = knownQuests(q.preQuestSingle)
    local group, c2 = knownQuests(q.preQuestGroup)
    local objectives, c3 = knownObjectives(q.ObjectiveData)
    local result = q
    if c1 or c2 or c3 then
        result = setmetatable({
            preQuestSingle = single,
            preQuestGroup = group,
            ObjectiveData = objectives,
        }, { __index = q })
    end
    safeCopies[q] = result
    return result
end
Shim.SafeQuest = safeQuest

local function makeGetQuest(orig)
    return function(first, ...)
        if first == DB then
            Shim.colonCalls = Shim.colonCalls + 1
            local ok, q = pcall(orig, ...)
            if not ok then return nil end
            return safeQuest(q)
        end
        return orig(first, ...)
    end
end

local function makeIsDoable(orig)
    return function(first, ...)
        if first == DB then
            local ok, doable = pcall(orig, ...)
            if ok then return doable end
            return true -- unknown: no warning rather than a wrong one
        end
        return orig(first, ...)
    end
end

-- "plain", "colon" or nil (Questie not ready yet)
local function probe()
    for _, id in ipairs(PROBE_IDS) do
        local okPlain, plain = pcall(DB.GetQuest, id)
        if okPlain and type(plain) == "table" and plain.Id == id then return "plain" end
        local okColon, colon = pcall(DB.GetQuest, DB, id)
        if okColon and type(colon) == "table" and colon.Id == id then return "colon" end
    end
end

local function install()
    origGetQuest, origIsDoable = DB.GetQuest, DB.IsDoable
    wrappedGetQuest = makeGetQuest(origGetQuest)
    DB.GetQuest = wrappedGetQuest
    if type(origIsDoable) == "function" then
        wrappedIsDoable = makeIsDoable(origIsDoable)
        DB.IsDoable = wrappedIsDoable
    end
end

-- Called on login and then every tick: decides once, and re-installs if Questie replaced the functions
function Shim.Ensure()
    if decided == "installed" then
        if DB.GetQuest ~= wrappedGetQuest and type(DB.GetQuest) == "function" then
            install()
            ns.Debug("Questie fix re-installed")
        end
        return
    end
    if decided then return end
    if GetTime() < nextProbe then return end
    DB = ns.Data.QuestieDB()
    if not DB or type(DB.GetQuest) ~= "function" or type(DB.QueryQuestSingle) ~= "function" then
        Shim.status = "Questie not loaded"
        return
    end
    local kind = probe()
    if kind == "plain" then
        install()
        decided = "installed"
        Shim.status = "active (RestedXP's pre-quest warning works again)"
    elseif kind == "colon" then
        decided = "notneeded"
        Shim.status = "not needed (this Questie accepts RestedXP's calls)"
    else
        -- Questie's database is not ready yet: every tick for a minute, then every 5 seconds
        probeTries = probeTries + 1
        if probeTries >= 120 then
            nextProbe = GetTime() + 5
            Shim.status = "waiting for Questie's database"
        end
    end
end

function Shim.IsActive()
    return decided == "installed"
end

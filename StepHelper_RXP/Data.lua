-- RXP Step Helper - Questie lookups: quests, NPC/object positions, pre-quest chains
-- Everything is read through Questie's own modules (QuestieDB, ZoneDB) and the LibQuestieDB name index, always
-- inside pcall, so a Questie update can at worst make a line disappear.
local ADDON, ns = ...
local Data = {}
ns.Data = Data

local function mod(name)
    local L = _G.QuestieLoader
    if type(L) ~= "table" or type(L.ImportModule) ~= "function" then return end
    local ok, m = pcall(L.ImportModule, L, name)
    if ok and type(m) == "table" then return m end
end
Data.Module = mod

function Data.QuestieDB()
    return mod("QuestieDB")
end

local function call(fn, ...)
    if type(fn) ~= "function" then return end
    local ok, a, b, c = pcall(fn, ...)
    if ok then return a, b, c end
end

local function query(kind, id, field)
    local DB = mod("QuestieDB")
    if not DB or type(id) ~= "number" then return end
    return (call(DB[kind], id, field))
end

function Data.Quest(id, field) return query("QueryQuestSingle", id, field) end
function Data.Npc(id, field) return query("QueryNPCSingle", id, field) end
function Data.Object(id, field) return query("QueryObjectSingle", id, field) end

function Data.Available()
    local DB = mod("QuestieDB")
    return DB ~= nil and type(DB.QueryQuestSingle) == "function"
end

function Data.QuestName(id)
    return Data.Quest(id, "name")
end

---------------------------------------------------------------------------
-- Quest state (RestedXP's own helpers first, so both addons agree)
---------------------------------------------------------------------------
function Data.IsOnQuest(id)
    local R = _G.RXP
    if type(R) == "table" and type(R.IsOnQuest) == "function" then
        local ok, v = pcall(R.IsOnQuest, id)
        if ok then return v and true or false end
    end
    if C_QuestLog and C_QuestLog.IsOnQuest then
        return C_QuestLog.IsOnQuest(id) and true or false
    end
    return false
end

-- Turned in during this session: the game and Questie take a moment to report them as completed
Data.recentTurnIn = {}

function Data.IsComplete(id)
    if Data.recentTurnIn[id] then return true end
    local Q = _G.Questie
    local complete = type(Q) == "table" and type(Q.db) == "table" and type(Q.db.char) == "table" and Q.db.char.complete
    if type(complete) == "table" and complete[id] then return true end
    local R = _G.RXP
    if type(R) == "table" and type(R.IsQuestTurnedIn) == "function" then
        local ok, v = pcall(R.IsQuestTurnedIn, id)
        if ok and v then return true end
    end
    if C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted then
        return C_QuestLog.IsQuestFlaggedCompleted(id) and true or false
    end
    return false
end

-- Questie's verdict on a quest: state (QuestieDB.DoableStates), brief text, unavailable flag
function Data.Doable(id)
    local DB = mod("QuestieDB")
    if not DB or type(DB.IsDoableVerbose) ~= "function" then return end
    local text, unavailable, state = call(DB.IsDoableVerbose, id, true, true)
    return state, text, unavailable
end

function Data.States()
    local DB = mod("QuestieDB")
    return DB and type(DB.DoableStates) == "table" and DB.DoableStates or nil
end

-- Not limited to another race or class (alternative pre-quests are often per race)
function Data.ForPlayer(id)
    local S = Data.States()
    if not S then return true end
    local state = Data.Doable(id)
    return not (state == S.WRONG_RACE or state == S.WRONG_CLASS)
end

---------------------------------------------------------------------------
-- Positions. A location is { map = uiMapID, x = 0-100, y = 0-100, dungeon = name? }
---------------------------------------------------------------------------
local function playerPos()
    if not (C_Map and C_Map.GetBestMapForUnit) then return end
    local map = C_Map.GetBestMapForUnit("player")
    if not map then return end
    local pos = C_Map.GetPlayerMapPosition and C_Map.GetPlayerMapPosition(map, "player")
    if pos and pos.x then
        return map, pos.x * 100, pos.y * 100
    end
    return map
end
Data.PlayerPos = playerPos

local function areaToLoc(areaId, x, y)
    local ZoneDB = mod("ZoneDB")
    if not ZoneDB then return end
    if type(x) == "number" and type(y) == "number" and x >= 0 and y >= 0 then
        local map = call(ZoneDB.GetUiMapIdByAreaId, ZoneDB, areaId)
        if map then return { map = map, x = x, y = y } end
    end
    -- An instance spawn: point at the dungeon entrance instead
    local entrances = call(ZoneDB.GetDungeonLocation, ZoneDB, areaId)
    local e = type(entrances) == "table" and entrances[1]
    if type(e) == "table" and type(e[2]) == "number" then
        local map = call(ZoneDB.GetUiMapIdByAreaId, ZoneDB, e[1])
        if map then
            local name = call(ZoneDB.GetLocalizedDungeonName, ZoneDB, areaId)
            return { map = map, x = e[2], y = e[3], dungeon = name or "dungeon" }
        end
    end
end

local MAX_POINTS = 200

-- The spawn to show: the nearest one on the player's map, else the area with the most spawn points (where the
-- NPC mainly stands), ties going to the lowest area id so the answer is stable.
function Data.BestSpawn(spawns, near)
    if type(spawns) ~= "table" then return end
    local pmap, px, py = playerPos()
    if near and near.map then pmap, px, py = near.map, near.x, near.y end
    local areas = {}
    for areaId in pairs(spawns) do
        if type(areaId) == "number" then areas[#areas + 1] = areaId end
    end
    table.sort(areas)
    local nearest, nearestD, main, mainCount = nil, nil, nil, -1
    local seen = 0
    for _, areaId in ipairs(areas) do
        local coords = spawns[areaId]
        if type(coords) == "table" then
            local count, firstLoc = 0, nil
            for _, c in ipairs(coords) do
                seen = seen + 1
                if seen > MAX_POINTS then break end
                if type(c) == "table" and type(c[1]) == "number" then
                    local loc = areaToLoc(areaId, c[1], c[2])
                    if loc then
                        count = count + 1
                        firstLoc = firstLoc or loc
                        if pmap and px and loc.map == pmap and not loc.dungeon then
                            local d = (loc.x - px) ^ 2 + (loc.y - py) ^ 2
                            if not nearestD or d < nearestD then nearest, nearestD = loc, d end
                        end
                    end
                end
            end
            if firstLoc and count > mainCount then main, mainCount = firstLoc, count end
        end
    end
    return nearest or main
end

-- position, name, and whether the NPC walks a route (Questie has waypoints for it)
function Data.NpcLoc(id, near)
    local waypoints = Data.Npc(id, "waypoints")
    return Data.BestSpawn(Data.Npc(id, "spawns"), near), Data.Npc(id, "name"),
        type(waypoints) == "table" and next(waypoints) ~= nil
end

function Data.ObjectLoc(id, near)
    return Data.BestSpawn(Data.Object(id, "spawns"), near), Data.Object(id, "name")
end

local function itemName(id)
    local f = (C_Item and C_Item.GetItemInfo) or _G.GetItemInfo
    local name = f and f(id)
    return name or query("QueryItemSingle", id, "name") or ("item " .. id)
end

-- Who starts (who = "start") or ends (who = "finish") a quest:
-- { kind = "npc"|"object"|"item", id, name, loc? }
function Data.QuestGiver(qid, who, near)
    local by = Data.Quest(qid, who == "finish" and "finishedBy" or "startedBy")
    if type(by) ~= "table" then return end
    local fallback
    for _, id in ipairs(type(by[1]) == "table" and by[1] or {}) do
        local loc, name, patrols = Data.NpcLoc(id, near)
        if name and loc then return { kind = "npc", id = id, name = name, loc = loc, patrols = patrols } end
        if name then fallback = fallback or { kind = "npc", id = id, name = name } end
    end
    for _, id in ipairs(type(by[2]) == "table" and by[2] or {}) do
        local loc, name = Data.ObjectLoc(id, near)
        if name and loc then return { kind = "object", id = id, name = name, loc = loc } end
        if name then fallback = fallback or { kind = "object", id = id, name = name } end
    end
    if fallback then return fallback end
    if who ~= "finish" and type(by[3]) == "table" and type(by[3][1]) == "number" then
        return { kind = "item", id = by[3][1], name = itemName(by[3][1]) }
    end
end

---------------------------------------------------------------------------
-- NPC by name (LibQuestieDB name index, warmed in the background after login)
---------------------------------------------------------------------------
local lib
function Data.Lib()
    if lib ~= nil then return lib or nil end
    if type(_G.GetLibQuestieDB) == "function" then
        local ok, l = pcall(_G.GetLibQuestieDB, 6, ADDON)
        if ok and type(l) == "table" then lib = l return l end
    end
    if type(_G.LibQuestieDB) == "table" then lib = _G.LibQuestieDB return lib end
    if Data.Available() then lib = false end
end

function Data.WarmNameIndex()
    local l = Data.Lib()
    local npc = l and l.Npc
    if type(npc) ~= "table" or type(npc.BuildNameIndexAsync) ~= "function" then return end
    local co = coroutine.create(function() npc.BuildNameIndexAsync(400) end)
    local function step()
        local ok, err = coroutine.resume(co)
        if not ok then
            ns.Debug("name index:", err)
        elseif coroutine.status(co) ~= "dead" then
            C_Timer.After(0, step)
        end
    end
    C_Timer.After(5, step)
end

function Data.NpcIdsByName(name)
    if type(name) ~= "string" or name == "" then return end
    local id = tonumber(name)
    if id then return { id } end
    local l = Data.Lib()
    local npc = l and l.Npc
    if type(npc) ~= "table" or type(npc.IdsByName) ~= "function" then return end
    local ok, ids = pcall(npc.IdsByName, name)
    if ok and type(ids) == "table" then return ids end
end

local function dist2(a, b)
    if not (a and b) or a.map ~= b.map then return math.huge end
    return (a.x - b.x) ^ 2 + (a.y - b.y) ^ 2
end
Data.Dist2 = dist2

-- The NPC with this name whose spawn is nearest to `near` (the guide's point, or the player):
-- { id, name, loc } or nil
function Data.NpcByName(name, near)
    local ids = Data.NpcIdsByName(name)
    if not ids then return end
    local best, bestD
    for i, id in ipairs(ids) do
        if i > 25 then break end
        local loc, npcName, patrols = Data.NpcLoc(id, near)
        if loc then
            local d = near and dist2(loc, near) or 0
            if not best or d < bestD then
                best, bestD = { id = id, name = npcName or name, loc = loc, patrols = patrols }, d
            end
        end
    end
    return best
end

---------------------------------------------------------------------------
-- Pre-quests (mirrors QuestieDB:IsPreQuestSingleFulfilled / IsPreQuestGroupFulfilled)
---------------------------------------------------------------------------

-- The pre-quests still missing for qid: one id per unmet requirement
function Data.MissingPre(qid)
    local miss = {}
    local single = Data.Quest(qid, "preQuestSingle")
    if type(single) == "table" and #single > 0 then
        for _, p in ipairs(single) do
            if Data.IsComplete(p) then return miss end
        end
        local pick
        for _, p in ipairs(single) do
            if Data.IsOnQuest(p) then pick = p break end
        end
        if not pick then
            for _, p in ipairs(single) do
                if Data.ForPlayer(p) then pick = p break end
            end
        end
        miss[1] = pick or single[1]
        return miss
    end
    local group = Data.Quest(qid, "preQuestGroup")
    if type(group) == "table" then
        for _, p in ipairs(group) do
            if type(p) == "number" then
                if p < 0 then
                    if not Data.IsComplete(-p) then miss[#miss + 1] = -p end
                elseif not Data.IsComplete(p) then
                    local exclusive = Data.Quest(p, "exclusiveTo")
                    local anyDone = false
                    if type(exclusive) == "table" then
                        for _, e in ipairs(exclusive) do
                            if Data.IsComplete(e) then anyDone = true break end
                        end
                    end
                    if not anyDone then miss[#miss + 1] = p end
                end
            end
        end
    end
    return miss
end

-- The chain from the first quest you have to get to qid: { root, ..., qid }. The root is either in your quest log
-- (finish it first) or a quest you can pick up now.
function Data.Chain(qid)
    local chain, seen, cur = { qid }, { [qid] = true }, qid
    for _ = 1, 20 do
        local p = Data.MissingPre(cur)[1]
        if not p or seen[p] then break end
        seen[p] = true
        table.insert(chain, 1, p)
        if Data.IsOnQuest(p) then break end
        cur = p
    end
    return chain
end

---------------------------------------------------------------------------
-- Sharing: can one player pick a quest up and share it with the group?
-- Sources, most trusted first:
--   "game"     what the client said (C_QuestLog.IsPushableQuest) while the quest was in one of your characters'
--              quest logs; remembered account-wide in StepHelper_RXPDB.share
--   "journal"  ForeverDungeonJournal's hand-checked list (dungeon quests), when that addon is loaded
--   "questie"  Questie's quest flags. Those come from Classic: "shareable" matched every one of the ~240 quests the
--              journal checked; "not shareable" was right for about nine in ten (Forever made some shareable).
--              Forever's own quests have no flags in Questie.
---------------------------------------------------------------------------
local FLAG_PARTY_ACCEPT = 2 -- the others in the group are asked to accept too when one player accepts
local FLAG_SHARABLE = 8
local CUSTOM_QUEST_IDS = 60000 -- Forever's own quests start here; below, a quest without flags has the value 0

local function hasFlag(flags, flag)
    return (flags % (2 * flag)) >= flag
end

local function secret(v)
    return type(_G.issecretvalue) == "function" and _G.issecretvalue(v) or false
end

-- verdict: "yes" | "party" | "no" | nil (unknown); source: "game" | "journal" | "questie"
function Data.Share(qid)
    if type(qid) ~= "number" then return end
    local learned = ns.db and type(ns.db.share) == "table" and ns.db.share[qid]
    if learned ~= nil then return learned and "yes" or "no", "game" end
    local fdj = _G.ForeverDungeonJournal_NS
    local audit = type(fdj) == "table" and type(fdj.QUEST_SHAREABILITY_AUDIT) == "table" and fdj.QUEST_SHAREABILITY_AUDIT
    if audit and type(audit[qid]) == "boolean" then return audit[qid] and "yes" or "no", "journal" end
    local flags = Data.Quest(qid, "questFlags")
    if type(flags) ~= "number" then
        if flags ~= nil or qid >= CUSTOM_QUEST_IDS or not Data.QuestName(qid) then return end
        flags = 0
    end
    if hasFlag(flags, FLAG_SHARABLE) then return "yes", "questie" end
    if hasFlag(flags, FLAG_PARTY_ACCEPT) then return "party", "questie" end
    return "no", "questie"
end

local function pushable(id)
    local QL = C_QuestLog
    if not (QL and type(QL.IsPushableQuest) == "function") then return end
    local ok, r = pcall(QL.IsPushableQuest, id)
    if ok and not secret(r) and type(r) == "boolean" then return r end
end

local function logQuestIds()
    local ids = {}
    local QL = C_QuestLog
    if QL and type(QL.GetNumQuestLogEntries) == "function" and type(QL.GetInfo) == "function" then
        for i = 1, QL.GetNumQuestLogEntries() or 0 do
            local info = QL.GetInfo(i)
            if type(info) == "table" and not info.isHeader and type(info.questID) == "number"
                and not secret(info.questID) and info.questID > 0 then
                ids[#ids + 1] = info.questID
            end
        end
    elseif type(_G.GetNumQuestLogEntries) == "function" and type(_G.GetQuestLogTitle) == "function" then
        for i = 1, _G.GetNumQuestLogEntries() or 0 do
            local _, _, _, isHeader, _, _, _, id = _G.GetQuestLogTitle(i)
            if not isHeader and type(id) == "number" and id > 0 then ids[#ids + 1] = id end
        end
    end
    return ids
end

-- A "yes" is stored at once and never turned into a "no". A "no" is only stored while you are in a group (in case
-- the client answers "no" to everything when there is nobody to share with), and only once the quest has been seen
-- as not shareable for a few seconds (right after accepting, the client may not have the quest's data yet).
local SHARE_NO_AFTER = 3
local noSince = {}

-- Reads the shareability of every quest in your log. Returns whether something new was learned, and whether a
-- "no" is still waiting to be confirmed (then call again in a moment).
function Data.LearnShare()
    if not ns.db then return false, false end
    ns.db.share = type(ns.db.share) == "table" and ns.db.share or {}
    local known, changed, waiting, now = ns.db.share, false, false, GetTime()
    local inGroup = type(IsInGroup) == "function" and IsInGroup() and true or false
    for _, id in ipairs(logQuestIds()) do
        local r = pushable(id)
        if r == true then
            noSince[id] = nil
            if known[id] ~= true then known[id], changed = true, true end
        elseif r == false and known[id] == nil and inGroup then
            noSince[id] = noSince[id] or now
            if now - noSince[id] >= SHARE_NO_AFTER then
                known[id], changed, noSince[id] = false, true, nil
            else
                waiting = true
            end
        end
    end
    return changed, waiting
end

function Data.LearnedShareCount()
    local n = 0
    for _ in pairs(ns.db and type(ns.db.share) == "table" and ns.db.share or {}) do n = n + 1 end
    return n
end

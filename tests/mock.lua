-- Minimal WoW client + RestedXP + Questie + Shortest Path Forever stand-ins for the tests.
-- Names in the fake data are made up.
MOCK = { time = 1000, prints = {}, navigations = {}, pins = {}, resumes = 0, updateMaps = 0, combat = false,
    timers = {}, tickers = {} }
local M = MOCK

function GetTime() return M.time end
function InCombatLockdown() return M.combat end
function IsInInstance() return false end
function IsInGroup() return M.inGroup == true end
function print(...)
    local t = {}
    for i = 1, select("#", ...) do t[#t + 1] = tostring(select(i, ...)) end
    M.prints[#M.prints + 1] = table.concat(t, " ")
end
function hooksecurefunc(tbl, name, fn)
    local orig = tbl[name]
    tbl[name] = function(...)
        local a, b, c = orig(...)
        fn(...)
        return a, b, c
    end
end
SlashCmdList = {}
BackdropTemplateMixin = {}
C_AddOns = { GetAddOnMetadata = function() return "1.0.0" end }

---------------------------------------------------------------------------
-- Frames: every method exists; the few the addon reads back keep state
---------------------------------------------------------------------------
local Frame = {}
local function newObject(kind)
    local o = setmetatable({ kind = kind, shown = kind ~= "Frame", scripts = {}, points = {}, w = 300, h = 20,
        scale = 1, text = nil }, Frame)
    return o
end
-- Unknown methods (capitalised) are no-ops; unknown fields are nil, as on a real frame
Frame.__index = function(self, key)
    local m = rawget(Frame, key)
    if m then return m end
    if type(key) == "string" and key:match("^%u") then return function() end end
end
function Frame:GetParent() return self.parent end
function Frame:Show() self.shown = true end
function Frame:Hide() self.shown = false end
function Frame:SetShown(v) self.shown = v and true or false end
function Frame:IsShown() return self.shown end
function Frame:SetScript(name, fn) self.scripts[name] = fn end
function Frame:GetScript(name) return self.scripts[name] end
function Frame:SetText(t) self.text = t end
function Frame:GetText() return self.text end
-- rendered width: 5 px per visible character (colour codes and atlas icons don't count, as in the client)
function Frame:GetUnboundedStringWidth()
    local s = (self.text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|A.-|a", "")
    return #s * 5
end
function Frame:SetWidth(w) self.w = w end
function Frame:SetHeight(h) self.h = h end
function Frame:SetSize(w, h) self.w, self.h = w, h end
function Frame:GetWidth() return self.w end
function Frame:GetHeight() return self.h end
function Frame:SetScale(s) self.scale = s end
function Frame:GetEffectiveScale() return self.scale end
function Frame:GetBottom() return self.bottom or 500 end
function Frame:GetTop() return self.top or ((self.bottom or 500) + 60) end
function Frame:GetLeft() return self.left or 100 end
function Frame:GetFrameStrata() return "MEDIUM" end
function Frame:ClearAllPoints() self.points = {} end
function Frame:SetPoint(...) self.points[#self.points + 1] = { ... } end
function Frame:GetPoint(i) local p = self.points[i or 1] if p then return p[1], p[2], p[3], p[4], p[5] end end
function Frame:RegisterEvent(e) M.events = M.events or {} M.events[e] = M.events[e] or {} table.insert(M.events[e], self) end
function Frame:CreateFontString() return newObject("FontString") end
function Frame:CreateTexture() return newObject("Texture") end
function Frame:Click(button) local f = self.scripts.OnClick if f then f(self, button or "LeftButton") end end

M.frames = {}
function CreateFrame(kind, name, parent)
    local f = newObject(kind)
    f.name, f.parent = name, parent
    if name then _G[name] = f end
    M.frames[#M.frames + 1] = f
    return f
end
UIParent = newObject("Frame")
UIParent.shown = true
GameTooltip = newObject("GameTooltip")

function M.Fire(event, ...)
    for _, f in ipairs(M.events and M.events[event] or {}) do
        local h = f.scripts.OnEvent
        if h then h(f, event, ...) end
    end
end

C_Timer = {
    After = function(_, fn) M.timers[#M.timers + 1] = fn end,
    NewTicker = function(_, fn) M.tickers[#M.tickers + 1] = fn return {} end,
}
function M.Advance(sec)
    M.time = M.time + sec
    for _, fn in ipairs(M.tickers) do fn() end
end

---------------------------------------------------------------------------
-- Map / quest log
---------------------------------------------------------------------------
M.mapNames = { [1413] = "The Barrens", [1411] = "Durotar", [1454] = "Orgrimmar", [1440] = "Ashenvale",
    [1421] = "Silverpine Forest" }
M.player = { map = 1413, x = 0.50, y = 0.50 }
M.onQuest, M.completed = {}, {}
C_Map = {
    GetMapInfo = function(id) return M.mapNames[id] and { name = M.mapNames[id] } end,
    GetBestMapForUnit = function() return M.player.map end,
    GetPlayerMapPosition = function() return { x = M.player.x, y = M.player.y } end,
    CanSetUserWaypointOnMap = function() return true end,
    SetUserWaypoint = function(p) M.pins[#M.pins + 1] = p end,
}
UiMapPoint = { CreateFromCoordinates = function(map, x, y) return { map = map, x = x, y = y } end }
C_SuperTrack = { SetSuperTrackedUserWaypoint = function() end }
-- M.log: quest ids in the quest log (shown to the share scan); M.pushable[id]: what IsPushableQuest answers
M.log, M.pushable = {}, {}
C_QuestLog = {
    IsOnQuest = function(id) return M.onQuest[id] == true end,
    IsQuestFlaggedCompleted = function(id) return M.completed[id] == true end,
    GetNumQuestLogEntries = function() return #M.log + 1 end,
    GetInfo = function(i)
        if i == 1 then return { title = "The Barrens", isHeader = true } end
        local id = M.log[i - 1]
        return id and { title = "Quest " .. id, questID = id, isHeader = false }
    end,
    IsPushableQuest = function(id) return M.pushable[id] == true end,
}

---------------------------------------------------------------------------
-- Questie
---------------------------------------------------------------------------
-- area ids -> uiMapIDs
local areaToMap = { [17] = 1413, [14] = 1411, [1637] = 1454, [331] = 1440, [130] = 1421 }
M.quests = {
    -- [id] = { name, startedBy, finishedBy, preQuestSingle, preQuestGroup, exclusiveTo }
    [100] = { name = "Bones of the Grove", startedBy = { { 1001 } }, finishedBy = { { 1001 } } },
    [101] = { name = "Grove Remembrance", startedBy = { { 1001 } }, finishedBy = { { 1002 } }, preQuestSingle = { 100 } },
    [200] = { name = "Tilly's First Letter", startedBy = { { 1003 } }, finishedBy = { { 1003 } } },
    [201] = { name = "Tilly's Second Letter", startedBy = { { 1003 } }, finishedBy = { { 1003 } }, preQuestSingle = { 200 } },
    [202] = { name = "Tilly's Last Letter", startedBy = { { 1004 } }, finishedBy = { { 1004 } }, preQuestSingle = { 201 } },
    [300] = { name = "Crypt Patrol", startedBy = { { 1005 } }, finishedBy = { { 1005 } } },
    [400] = { name = "Group Part A", startedBy = { { 1003 } }, finishedBy = { { 1003 } } },
    [401] = { name = "Group Part B", startedBy = { { 1003 } }, finishedBy = { { 1003 } } },
    [402] = { name = "Group Finale", startedBy = { { 1003 } }, finishedBy = { { 1003 } }, preQuestGroup = { 400, -401, 9999 } },
    [783] = { name = "Probe Quest", startedBy = { { 1001 } }, finishedBy = { { 1001 } } },
    -- sharing: questFlags 8 = shareable, 2 = party accept, none below 60000 = 0; Forever's own quests have none
    [600] = { name = "Shared Hunt", startedBy = { { 1001 } }, finishedBy = { { 1001 } }, questFlags = 8 },
    [601] = { name = "Lonely Errand", startedBy = { { 1001 } }, finishedBy = { { 1001 } } },
    [602] = { name = "Escort the Mule", startedBy = { { 1001 } }, finishedBy = { { 1001 } }, questFlags = 2 },
    [603] = { name = "Shared Hunt Two", startedBy = { { 1001 } }, finishedBy = { { 1001 } }, questFlags = 10 },
    [604] = { name = "Raid Errand", startedBy = { { 1001 } }, finishedBy = { { 1001 } }, questFlags = 64 },
    [605] = { name = "Shared Follow-up", startedBy = { { 1001 } }, finishedBy = { { 1002 } }, questFlags = 8,
        preQuestSingle = { 600 } },
    [90001] = { name = "Riverbank Trouble", startedBy = { { 1001 } }, finishedBy = { { 1001 } } },
}
M.npcs = {
    [1001] = { name = "Aldric Stone", spawns = { [17] = { { 45.0, 58.0 } } } },
    [1002] = { name = "Bren Harrow", spawns = { [17] = { { 60.0, 30.0 } } } },
    [1003] = { name = "Tilly Brook", spawns = { [1637] = { { 52.0, 41.0 } } } },
    [1004] = { name = "Mirelle Dawn", spawns = { [331] = { { 12.0, 80.0 } } } },
    [1005] = { name = "Dorin Ash", spawns = { [209] = { { -1, -1 } } } }, -- inside Shadowfang Keep
    [1006] = { name = "Gann Wanderer", spawns = { [17] = { { 47.0, 62.0 } } },
        waypoints = { [17] = { { { 47.0, 62.0 }, { 47.5, 66.0 } } } } },
}
M.items = { [5000] = { name = "Known Item" } }
M.questieComplete = {}
Questie = { db = { char = { complete = M.questieComplete } } }

local DoableStates = { AVAILABLE = 0, COMPLETED = 1, QUEST_LOG = 2, WRONG_RACE = 6, NO_PREQUESTSINGLE = 7,
    WRONG_CLASS = 8, MISSING_REPUTATION = 9, NO_PREQUESTGROUP = 11 }
M.doableOverride = {}

local QuestieDB = { DoableStates = DoableStates, plainStyle = true }
function QuestieDB.QueryQuestSingle(id, field)
    if M.questieBroken then error("questie broke") end
    local q = M.quests[id]
    return q and q[field]
end
function QuestieDB.QueryNPCSingle(id, field)
    local n = M.npcs[id]
    return n and n[field]
end
function QuestieDB.QueryObjectSingle() return nil end
function QuestieDB.QueryItemSingle(id, field) local i = M.items[id] return i and i[field] end
-- Questie 12: plain functions
local function getQuest(questId)
    local q = M.quests[questId]
    if not q then return nil end
    M.questObjects = M.questObjects or {}
    if not M.questObjects[questId] then
        M.questObjects[questId] = { Id = questId, name = q.name, preQuestSingle = q.preQuestSingle,
            preQuestGroup = q.preQuestGroup, ObjectiveData = q.ObjectiveData }
    end
    return M.questObjects[questId]
end
function QuestieDB.GetQuest(a, b)
    if M.colonStyle then return getQuest(b) end
    return getQuest(a)
end
function QuestieDB.IsDoable(a, b)
    local questId = M.colonStyle and b or a
    if type(questId) ~= "number" then error("IsDoable got a " .. type(questId)) end
    return M.doableOverride[questId] ~= false
end
function QuestieDB:GetItem(id) return M.items[id] end
function QuestieDB.IsDoableVerbose(questId)
    local st = M.doableOverride[questId]
    if type(st) == "number" then return "Unavailable: something", true, st end
    return "Available", false, DoableStates.AVAILABLE
end

local ZoneDB = {}
function ZoneDB:GetUiMapIdByAreaId(area) return areaToMap[area] end
function ZoneDB:GetDungeonLocation(area) if area == 209 then return { { 130, 44.8, 67.8 } } end end
function ZoneDB:GetLocalizedDungeonName(area) if area == 209 then return "Shadowfang Keep" end end

QuestieLoader = { modules = { QuestieDB = QuestieDB, ZoneDB = ZoneDB } }
function QuestieLoader:ImportModule(name) return self.modules[name] end
M.QuestieDB = QuestieDB

function GetLibQuestieDB()
    return {
        Npc = {
            IdsByName = function(name)
                local ids = {}
                for id, n in pairs(M.npcs) do if n.name == name then ids[#ids + 1] = id end end
                table.sort(ids)
                return #ids > 0 and ids or nil
            end,
            BuildNameIndexAsync = function() end,
        },
    }
end

---------------------------------------------------------------------------
-- RestedXP
---------------------------------------------------------------------------
RXPCData = { currentGuideName = "26-28 Ashenvale", currentStep = 1 }
RXP = {
    RXPFrame = newObject("Frame"),
    arrowFrame = {},
    activeWaypoints = {},
    isHidden = false,
}
RXP.RXPFrame.shown = true
RXP.RXPFrame.activeSteps = {}
-- the current steps: above the window ("TOP") or hanging below it ("BOTTOM")
RXP.RXPFrame.CurrentStepFrame = newObject("Frame")
RXP.RXPFrame.CurrentStepFrame.shown = true
function M.StepsAt(anchor, guideBottom, guideTop, height)
    local g, s = RXP.RXPFrame, RXP.RXPFrame.CurrentStepFrame
    g.bottom, g.top, g.left = guideBottom, guideTop, 100
    s.left = 103
    if anchor == "TOP" then
        s.bottom, s.top = guideTop - 20, guideTop - 20 + height
    else
        s.top, s.bottom = guideBottom, guideBottom - height
    end
    s.anchor = anchor
end
M.StepsAt("TOP", 500, 560, 120)
function RXP.IsOnQuest(id) return C_QuestLog.IsOnQuest(id) end
function RXP.IsQuestTurnedIn(id) return M.completed[id] == true end
function RXP.UpdateMap() M.updateMaps = M.updateMaps + 1 end
function RXP.SetStep() end
function RXP.UpdateStepCompletion() end
function RXP.ReloadStep() end

-- Builds a step the way RestedXP's parser leaves it: { tag = ..., questId = ... } elements
function M.Step(index, elements, extra)
    local step = { index = index, active = true, elements = {} }
    for k, v in pairs(extra or {}) do step[k] = v end
    for _, e in ipairs(elements) do
        e.step = step
        step.elements[#step.elements + 1] = e
    end
    return step
end

function M.SetSteps(steps)
    RXP.RXPFrame.activeSteps = steps
    RXP.activeWaypoints = {}
    RXP.arrowFrame.element = nil
    for _, s in ipairs(steps) do
        for _, e in ipairs(s.elements) do
            if e.tag == "goto" then
                RXP.activeWaypoints[#RXP.activeWaypoints + 1] = e
                RXP.arrowFrame.element = RXP.arrowFrame.element or e
            end
        end
    end
end

---------------------------------------------------------------------------
-- Shortest Path Forever
---------------------------------------------------------------------------
M.spfOwner = "RestedXP"
ShortestPathForever = {
    API = {
        Navigate = function(owner, map, x, y, title)
            if M.combat then return false end
            M.navigations[#M.navigations + 1] = { owner = owner, map = map, x = x, y = y, title = title }
            M.spfOwner = owner
            return true
        end,
        CurrentStop = function(owner)
            if M.spfOwner == owner then return 1 end
            return nil, "none"
        end,
        ResumeRestedXP = function()
            M.resumes = M.resumes + 1
            if M.resumeFails then return nil, "none" end
            M.spfOwner = "RestedXP"
            return true
        end,
    },
}

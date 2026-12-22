-- RXP Step Helper - reads RestedXP's active steps and builds the helper lines
--
-- RestedXP internals used (RXPGuides v4.11.44; RestedXP exposes its addon table as the global RXP):
--   RXP.RXPFrame.activeSteps   the steps shown right now (step.active, step.tip for the tip window)
--   step.elements[i].tag       "accept" | "turnin" | "complete" | "goto" | "target" | ...
--   element.questId            quest of accept/turnin/complete; element.skipIfMissing for ".turnin -id"
--   goto element               .zone (uiMapID), .x, .y (0-100); RXP.arrowFrame.element is the arrow's goto
--   target element             .targets = { "Npc Name" | "12345" }
--   element.skip = true        what ticking the element's checkbox does; then RXP.updateSteps + RXP.UpdateMap()
local ADDON, ns = ...
local Steps = {}
ns.Steps = Steps

local MAX_ROWS = 10
local ALT_DISTANCE = 3 -- map percent between the guide's point and Questie's NPC before Questie's is shown too
local AUTOSKIP_DELAY = 3 -- seconds a quest must stay blocked before auto-skip acts on it

-- Questie verdicts worth showing for a quest the guide wants you to accept (pre-quests are handled on their own)
local SHOWN_STATES = {
    "EXCEED_REPUTATION", "MISSING_REPUTATION", "WRONG_RACE", "WRONG_CLASS", "PROFESSION_SKILL",
    "PROFESSION_MISSING", "PROFESSION_RANK", "PROFESSION_SPECIALIZATION", "PARENT_INACTIVE",
    "NEXTQUESTINCHAIN_ACTIVE_OR_COMPLETED", "EXCLUSIVE_COMPLETED", "EXCLUSIVE_IN_QUEST_LOG", "SPELL_MISSING",
    "SPELL_KNOWN", "BREADCRUMB_FOLLOWUP", "BREADCRUMB_ACTIVE", "LEVEL_TOO_LOW", "DISABLING_QUEST_COMPLETED",
    "ENABLING_QUEST_MISSING", "DISABLED_BY",
}

local C = {
    name = "|cffffd200",
    grey = "|cff9d9d9d",
    red = "|cffff4040",
    orange = "|cffffa500",
    blue = "|cff66ccff",
    green = "|cff40ff40",
}
local PIN = "|A:Waypoint-MapPin-ChatIcon:13:13|a "

local function R()
    local r = _G.RXP
    if type(r) == "table" then return r end
end

function Steps.ActiveSteps()
    local out = {}
    local r = R()
    local frame = r and r.RXPFrame
    local list = type(frame) == "table" and frame.activeSteps
    if type(list) ~= "table" then return out end
    for _, step in ipairs(list) do
        if type(step) == "table" and step.active and not step.tip and not step.hidewindow
            and type(step.elements) == "table" then
            out[#out + 1] = step
        end
    end
    return out
end

local function isDone(el)
    return el.completed or el.skip
end

-- What changes the lines: guide, step, element states, the arrow's target, the player's zone, the resume line
function Steps.Signature()
    local c = _G.RXPCData
    local parts = { tostring(c and c.currentGuideName), tostring(c and c.currentStep) }
    for _, step in ipairs(Steps.ActiveSteps()) do
        parts[#parts + 1] = tostring(step.index)
        for _, el in ipairs(step.elements) do
            parts[#parts + 1] = isDone(el) and "x" or "o"
        end
    end
    local r = R()
    local arrow = r and r.arrowFrame
    parts[#parts + 1] = tostring(arrow and arrow.element)
    parts[#parts + 1] = ns.Nav.ShowResume() and "R" or "-"
    parts[#parts + 1] = tostring(C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player"))
    parts[#parts + 1] = ns.db and ((ns.db.autoSkip and "a" or "") .. (ns.db.showAlt and "q" or "")) or ""
    parts[#parts + 1] = Steps.ShowShare() and "s" or "-"
    return table.concat(parts, ",")
end

-- RestedXP calls SetStep when it changes steps: refresh right away instead of on the next tick. (Element changes
-- are caught by the signature; hooking RestedXP's frequent updates would rebuild the lines all the time.)
function Steps.Hook()
    local r = R()
    if r and type(r.SetStep) == "function" then
        hooksecurefunc(r, "SetStep", ns.MarkDirty)
    end
end

---------------------------------------------------------------------------
-- Step contents
---------------------------------------------------------------------------
local function stepGoto(step)
    local r = R()
    local arrowEl = r and r.arrowFrame and r.arrowFrame.element
    if type(arrowEl) == "table" and arrowEl.step == step and type(arrowEl.zone) == "number"
        and type(arrowEl.x) == "number" and type(arrowEl.y) == "number" then
        return { map = arrowEl.zone, x = arrowEl.x, y = arrowEl.y }
    end
    local open, last
    for _, el in ipairs(step.elements) do
        if el.tag == "goto" and type(el.zone) == "number" and type(el.x) == "number" and type(el.y) == "number" then
            last = el
            if not open and not isDone(el) then open = el end
        end
    end
    local el = open or last
    if el then return { map = el.zone, x = el.x, y = el.y } end
end

local function stepTarget(step)
    for _, el in ipairs(step.elements) do
        local t = el.targets
        if type(t) == "table" and t[1] ~= nil and t[1] ~= "" then
            return tostring(t[1]), t
        end
    end
end

local function questElements(step)
    local list = {}
    for _, el in ipairs(step.elements) do
        local tag = el.tag
        if (tag == "accept" or tag == "turnin" or tag == "complete") and type(el.questId) == "number" then
            list[#list + 1] = el
        end
    end
    return list
end

local function questName(id, el)
    local name = ns.Data.QuestName(id)
    if not name and el and type(el.title) == "string" and el.title ~= "" then name = el.title end
    return name or ("quest " .. id)
end

local function differs(a, b)
    if not (a and b) then return false end
    if a.map ~= b.map then return true end
    return ns.Data.Dist2(a, b) > ALT_DISTANCE * ALT_DISTANCE
end

local function giverText(giver)
    if not giver then return C.grey .. "unknown (not in Questie)|r" end
    if giver.kind == "item" then
        return "from the item " .. C.name .. giver.name .. "|r"
    end
    if giver.loc then
        return C.name .. giver.name .. "|r " .. ns.Nav.Describe(giver.loc)
    end
    return C.name .. giver.name .. "|r " .. C.grey .. "(position unknown)|r"
end

local function addRow(rows, row)
    if #rows < MAX_ROWS then rows[#rows + 1] = row end
end

---------------------------------------------------------------------------
-- "Where is the NPC" line
---------------------------------------------------------------------------
local function npcRows(step, quests, rows, shown)
    local target = stepTarget(step)
    local giver
    for _, el in ipairs(quests) do
        if el.tag == "turnin" then
            giver = ns.Data.QuestGiver(el.questId, "finish")
            if giver then break end
        end
    end
    if not giver then
        for _, el in ipairs(quests) do
            if el.tag == "accept" then
                giver = ns.Data.QuestGiver(el.questId, "start")
                if giver then break end
            end
        end
    end
    if giver and giver.kind == "item" then giver = nil end
    if not target and not giver then return end

    local guideLoc = stepGoto(step)
    local name = target or giver.name
    local tonumberName = tonumber(name)
    -- Questie's position of the NPC you talk to: by the target's name, else the quest giver
    local npc
    if target then
        npc = ns.Data.NpcByName(target, guideLoc)
        if npc and tonumberName then name = npc.name end
    end
    if not npc and giver and (not target or giver.name == target) then
        npc = giver
    end
    if tonumber(name) then name = "NPC " .. name end

    local loc = guideLoc or (npc and npc.loc)
    local key = name .. "@" .. (loc and string.format("%d:%.0f:%.0f", loc.map, loc.x, loc.y) or "?")
    if shown[key] then return end
    shown[key] = true

    local patrols = npc and npc.patrols
    if loc then
        local source = guideLoc and "" or (" " .. C.grey .. "(Questie)|r")
        if patrols then source = source .. " " .. C.orange .. "walks around|r" end
        local tooltip = {
            name,
            ns.Nav.Describe(loc),
            guideLoc and "Position from the guide" or "Position from Questie (the guide has none)",
        }
        if patrols then tooltip[#tooltip + 1] = "This NPC walks a route: look along the road nearby." end
        tooltip[#tooltip + 1] = " "
        tooltip[#tooltip + 1] = "Left-click: route there (Shortest Path Forever)"
        tooltip[#tooltip + 1] = "Right-click: map pin + world map"
        addRow(rows, {
            kind = "loc",
            text = PIN .. C.name .. name .. "|r  " .. ns.Nav.Describe(loc) .. source,
            loc = loc,
            title = name,
            tooltip = tooltip,
        })
    else
        addRow(rows, {
            kind = "loc",
            text = PIN .. C.name .. name .. "|r  " .. C.grey .. "position unknown (not in the guide or Questie)|r",
            title = name,
        })
    end

    if ns.db.showAlt and guideLoc and npc and npc.loc and differs(guideLoc, npc.loc) then
        addRow(rows, {
            kind = "alt",
            indent = true,
            text = C.grey .. "Questie has " .. name .. " at|r " .. ns.Nav.Describe(npc.loc),
            loc = npc.loc,
            title = name .. " (Questie)",
            tooltip = {
                "Questie's position differs from the guide",
                "The NPC may walk around, or Forever moved it.",
                ns.Nav.Describe(npc.loc),
                " ",
                "Left-click: route there",
                "Right-click: map pin + world map",
            },
        })
    end
end

---------------------------------------------------------------------------
-- Can one of the group pick the quest up and share it?
---------------------------------------------------------------------------
function Steps.ShowShare()
    local mode = ns.db and ns.db.shareInfo
    if mode == "always" then return true end
    if mode == "group" then return type(IsInGroup) == "function" and IsInGroup() and true or false end
    return false
end

local SHARE_SOURCE = {
    game = "seen in the game",
    journal = "DungeonJournal's list",
    questie = "Questie",
}

local function shareText(verdict, source)
    local from = SHARE_SOURCE[source] or ""
    if verdict == "yes" then return C.green .. "shareable|r " .. C.grey .. "(" .. from .. ")|r" end
    if verdict == "party" then
        return C.green .. "group quest:|r when one of you accepts, the others nearby are asked too " ..
            C.grey .. "(" .. from .. ")|r"
    end
    if verdict == "no" and source == "questie" then
        return C.orange .. "probably not shareable|r " .. C.grey .. "(Questie's Classic data, Forever may differ)|r"
    end
    if verdict == "no" then return C.red .. "not shareable|r " .. C.grey .. "(" .. from .. ")|r" end
    return C.grey .. "unknown (no data for this quest yet)|r"
end

local function nameList(list)
    local names = {}
    for _, q in ipairs(list) do names[#names + 1] = q.name end
    return table.concat(names, ", ")
end

-- Pre-quests that are neither done nor in your quest log. One in the log is not "missing": the guide usually has
-- you turn it in and take the follow-up at the same NPC.
local function missingPre(id)
    local out = {}
    for _, p in ipairs(ns.Data.MissingPre(id)) do
        if not ns.Data.IsOnQuest(p) then out[#out + 1] = p end
    end
    return out
end

local function shareRows(step, quests, rows)
    if not Steps.ShowShare() then return end
    local all, yes, no, unknown = {}, {}, {}, {}
    local allParty, allSure = true, true
    for _, el in ipairs(quests) do
        local id = el.questId
        if el.tag == "accept" and not isDone(el) and not ns.Data.IsOnQuest(id) and not ns.Data.IsComplete(id)
            and #missingPre(id) == 0 then
            local verdict, source = ns.Data.Share(id)
            local q = { id = id, name = questName(id, el), verdict = verdict, source = source }
            all[#all + 1] = q
            if verdict == "yes" or verdict == "party" then
                yes[#yes + 1] = q
                if verdict ~= "party" then allParty = false end
            elseif verdict == "no" then
                no[#no + 1] = q
                if source == "questie" then allSure = false end
            else
                unknown[#unknown + 1] = q
            end
        end
    end
    if #all == 0 then return end

    local tooltip = { #all == 1 and "Sharing this quest" or "Sharing these quests" }
    for _, q in ipairs(all) do
        tooltip[#tooltip + 1] = q.name .. ": " .. shareText(q.verdict, q.source)
    end
    tooltip[#tooltip + 1] = " "
    tooltip[#tooltip + 1] = "A shared quest only reaches the others if they meet its requirements too (level, pre-quests)."
    tooltip[#tooltip + 1] = "What the game says about a quest in your log is remembered for all your characters."
    tooltip[#tooltip + 1] = "/rxph share: show this line always, only in a group, or never"

    local function row(text)
        addRow(rows, { kind = "share", indent = true, text = text, tooltip = tooltip })
    end
    local n = #all
    if #yes == n then
        if allParty then
            row(C.green .. "Group quest|r - when one of you accepts, the others nearby are asked too")
        elseif n == 1 then
            row(C.green .. "Shareable|r - one of you picks it up and shares it")
        else
            row(C.green .. "All " .. n .. " shareable|r - one of you picks them up and shares them")
        end
    elseif #no == n then
        local text = (allSure and C.red or C.orange) .. "Not shareable|r - everyone picks " ..
            (n == 1 and "it" or "them") .. " up"
        if not allSure then text = text .. C.grey .. " (Questie)|r" end
        row(text)
    elseif #unknown == n then
        row(C.grey .. "Shareable: unknown - try sharing " .. (n == 1 and "it" or "them") .. "|r")
    else
        if #yes > 0 then row(C.green .. "Shareable:|r " .. nameList(yes)) end
        if #no > 0 then
            row((allSure and C.red or C.orange) .. "Everyone picks up:|r " .. nameList(no) ..
                (allSure and "" or (C.grey .. " (Questie)|r")))
        end
        if #unknown > 0 then row(C.grey .. "Shareable unknown:|r " .. nameList(unknown)) end
    end
end

---------------------------------------------------------------------------
-- Quests you can't do yet
---------------------------------------------------------------------------
local autoSkipped = setmetatable({}, { __mode = "k" })
local blockedSince = setmetatable({}, { __mode = "k" })

-- Auto-skip only what has stayed blocked for a few seconds: right after a turn-in the game takes a moment to report
-- the quest as completed, and a follow-up quest must not be skipped in that moment
local function autoSkip(el, why)
    if not ns.db.autoSkip or autoSkipped[el] then return end
    local now = GetTime()
    blockedSince[el] = blockedSince[el] or now
    if now - blockedSince[el] < AUTOSKIP_DELAY then
        ns.MarkDirty() -- look again on the next tick
        return
    end
    autoSkipped[el] = true
    Steps.Skip({ el }, why)
end

function Steps.Skip(elements, why)
    local r = R()
    if not r then return end
    for _, el in ipairs(elements) do
        el.skip = true
    end
    r.updateSteps = true
    if type(r.UpdateMap) == "function" then
        pcall(r.UpdateMap)
    end
    if why then ns.Print(why) end
    ns.MarkDirty()
end

local function chainTooltip(qid, chain)
    local lines = { "Pre-quest chain for " .. questName(qid) .. ":" }
    for i, id in ipairs(chain) do
        local status
        if ns.Data.IsComplete(id) then
            status = C.green .. "done|r"
        elseif ns.Data.IsOnQuest(id) then
            status = C.orange .. "in your quest log|r"
        elseif i == #chain then
            status = C.grey .. "this step|r"
        else
            status = C.red .. "missing|r"
        end
        lines[#lines + 1] = string.format("%d. %s (%d) - %s", i, questName(id), id, status)
    end
    return lines
end

-- The line under a blocked quest: where to go to get the chain going
local function startRow(root, chain)
    if ns.Data.IsOnQuest(root) then
        local giver = ns.Data.QuestGiver(root, "finish")
        return {
            kind = "start",
            indent = true,
            text = C.grey .. "In your log:|r " .. questName(root) .. C.grey .. " - turn in at|r " .. giverText(giver),
            loc = giver and giver.loc,
            title = giver and giver.name,
            tooltip = chainTooltip(chain[#chain], chain),
        }
    end
    local giver = ns.Data.QuestGiver(root, "start")
    return {
        kind = "start",
        indent = true,
        text = C.grey .. "Start:|r " .. questName(root) .. C.grey .. " at|r " .. giverText(giver),
        loc = giver and giver.loc,
        title = giver and giver.name,
        tooltip = chainTooltip(chain[#chain], chain),
    }
end

local function blockedRows(step, quests, rows, accepting)
    local S = ns.Data.States()
    local shownStates = {}
    if S then
        for _, key in ipairs(SHOWN_STATES) do
            if S[key] then shownStates[S[key]] = true end
        end
    end
    for _, el in ipairs(quests) do
        local id = el.questId
        if not isDone(el) and not ns.Data.IsOnQuest(id) and not ns.Data.IsComplete(id) then
            local missing = missingPre(id)
            if el.tag == "accept" then
                if #missing > 0 then
                    local chain = ns.Data.Chain(missing[1])
                    chain[#chain + 1] = id
                    local more = #missing > 1 and (C.grey .. string.format(" (+%d more)", #missing - 1) .. "|r") or ""
                    addRow(rows, {
                        kind = "prereq",
                        text = C.red .. "Missing pre-quest:|r " .. questName(missing[1]) .. more,
                        skip = { el },
                        skipWhy = "skipped " .. questName(id, el) .. " (pre-quest " .. questName(missing[1]) .. " missing)",
                        tooltip = chainTooltip(id, chain),
                    })
                    addRow(rows, startRow(chain[1], chain))
                    if not ns.Data.IsOnQuest(chain[1]) then
                        autoSkip(el, "auto-skipped " .. questName(id, el) .. " (pre-quest " ..
                            questName(missing[1]) .. " missing, /rxph autoskip to turn this off)")
                    end
                else
                    local state, text = ns.Data.Doable(id)
                    if state and shownStates[state] then
                        addRow(rows, {
                            kind = "unavail",
                            text = C.orange .. "Questie:|r " .. tostring(text) .. C.grey .. " - " .. questName(id, el) .. "|r",
                            skip = { el },
                            skipWhy = "skipped " .. questName(id, el),
                            tooltip = {
                                questName(id, el) .. " (" .. id .. ")",
                                "Questie thinks you can't accept this quest right now:",
                                tostring(text),
                            },
                        })
                    end
                end
            elseif not el.skipIfMissing and not step.optional and not accepting[id] then
                -- turnin / complete for a quest you don't have
                local verb = el.tag == "turnin" and "turn in" or "do"
                addRow(rows, {
                    kind = "notinlog",
                    text = C.orange .. "Not in your quest log:|r " .. questName(id, el),
                    skip = { el },
                    skipWhy = "skipped " .. questName(id, el) .. " (not in your quest log)",
                    tooltip = {
                        "The guide wants you to " .. verb .. " " .. questName(id, el) .. " (" .. id .. ")",
                        "but it is not in your quest log.",
                        "Pick it up first, or skip the step.",
                    },
                })
                if #missing > 0 then
                    local chain = ns.Data.Chain(missing[1])
                    chain[#chain + 1] = id
                    addRow(rows, startRow(chain[1], chain))
                    if not ns.Data.IsOnQuest(chain[1]) then
                        autoSkip(el, "auto-skipped " .. questName(id, el) .. " (not in your log, pre-quest " ..
                            questName(missing[1]) .. " missing)")
                    end
                else
                    local giver = ns.Data.QuestGiver(id, "start")
                    local verdict = Steps.ShowShare() and ns.Data.Share(id)
                    local shared = verdict == "yes" and (C.green .. "  - or have it shared|r") or ""
                    addRow(rows, {
                        kind = "start",
                        indent = true,
                        text = C.grey .. "Pick up at|r " .. giverText(giver) .. shared,
                        loc = giver and giver.loc,
                        title = giver and giver.name,
                    })
                end
            end
        end
    end
end

---------------------------------------------------------------------------
function Steps.BuildRows()
    local rows = {}
    if ns.Nav.ShowResume() then
        addRow(rows, {
            kind = "resume",
            text = C.blue .. "Arrow lost - click to follow the RestedXP route again|r",
            tooltip = {
                "Shortest Path Forever is not following the guide",
                "It stops after a map click, Nearby, a focused quest or a route from this addon.",
                "Click: Resume RestedXP guide",
            },
        })
    end
    if not ns.Data.Available() then
        return rows
    end
    local shown = {}
    local active = Steps.ActiveSteps()
    -- quests an active step is about to have you accept: their turn-in steps are not "missing" anything
    local accepting = {}
    for _, step in ipairs(active) do
        for _, el in ipairs(step.elements) do
            if el.tag == "accept" and type(el.questId) == "number" and not isDone(el) then
                accepting[el.questId] = true
            end
        end
    end
    for _, step in ipairs(active) do
        local quests = questElements(step)
        local ok, err = pcall(npcRows, step, quests, rows, shown)
        if not ok then
            ns.lastError = "npc line: " .. tostring(err)
            ns.Debug(ns.lastError)
        end
        ok, err = pcall(shareRows, step, quests, rows)
        if not ok then
            ns.lastError = "share line: " .. tostring(err)
            ns.Debug(ns.lastError)
        end
        ok, err = pcall(blockedRows, step, quests, rows, accepting)
        if not ok then
            ns.lastError = "quest lines: " .. tostring(err)
            ns.Debug(ns.lastError)
        end
        if #rows >= MAX_ROWS then break end
    end
    return rows
end

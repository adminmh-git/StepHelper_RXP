-- RXP Step Helper - /rxph
local ADDON, ns = ...

local function onOff(v)
    return v and "|cff40ff40on|r" or "|cffff4040off|r"
end

local SHARE_MODES = { group = "only in a group", always = "always", off = "off" }
local SHARE_NEXT = { group = "always", always = "off", off = "group" }

local function shareMode()
    return "|cff40ff40" .. (SHARE_MODES[ns.db.shareInfo] or tostring(ns.db.shareInfo)) .. "|r"
end

local function help()
    ns.Print("commands:")
    print("  /rxph on | off - show or hide the helper lines (now " .. onOff(ns.db.enabled) .. ")")
    print("  /rxph autoskip - skip quests whose pre-quest you don't have automatically (now " ..
        onOff(ns.db.autoSkip) .. ")")
    print("  /rxph alt - also show Questie's NPC position when it differs from the guide (now " ..
        onOff(ns.db.showAlt) .. ")")
    print("  /rxph share [group | always | off] - whether quests to accept can be shared with the group (now " ..
        shareMode() .. ")")
    print("  /rxph where <npc name> - find an NPC in Questie and route there")
    print("  /rxph resume - Shortest Path Forever follows the RestedXP guide again")
    print("  /rxph unlock | lock | reset - move the panel freely / attach it to the RestedXP window again")
    print("  /rxph status - what is loaded and working")
end

local function where(name)
    if name == "" then
        ns.Print("usage: /rxph where <npc name>, for example /rxph where Thrall")
        return
    end
    if not ns.Data.Available() then
        ns.Print("needs Questie")
        return
    end
    local ids = ns.Data.NpcIdsByName(name)
    if not ids or #ids == 0 then
        ns.Print("no NPC called \"" .. name .. "\" in Questie (the name must match exactly, upper/lower case too)")
        return
    end
    local map, x, y = ns.Data.PlayerPos()
    local near = map and x and { map = map, x = x, y = y } or nil
    local found = ns.Data.NpcByName(name, near)
    if not found then
        ns.Print(name .. ": Questie knows the NPC but has no position for it")
        return
    end
    if #ids > 1 then
        ns.Print(string.format("%d NPCs are called %s, taking the nearest", #ids, name))
    end
    ns.Nav.GoTo(found.loc, found.name)
end

local function status()
    ns.Print("version " .. tostring(C_AddOns and C_AddOns.GetAddOnMetadata and
        C_AddOns.GetAddOnMetadata(ADDON, "Version") or "?"))
    print("  panel: " .. onOff(ns.db.enabled) .. ", auto-skip: " .. onOff(ns.db.autoSkip) ..
        ", Questie position line: " .. onOff(ns.db.showAlt) .. (ns.db.detached and ", panel unlocked" or ""))
    print("  RestedXP: " .. (type(_G.RXP) == "table" and "loaded" or "|cffff4040missing|r") ..
        ", Questie: " .. (ns.Data.Available() and "loaded" or "|cffff4040missing|r") ..
        ", Shortest Path Forever: " .. (ns.Nav.HasSPF() and "loaded" or "not loaded (map pins instead)"))
    print("  RestedXP pre-quest warning fix: " .. ns.Shim.status ..
        (ns.Shim.IsActive() and (" - " .. ns.Shim.colonCalls .. " RestedXP calls repaired so far") or ""))
    print("  share line: " .. shareMode() .. ", quests seen in the game: " .. ns.Data.LearnedShareCount() ..
        ", DungeonJournal's list: " ..
        (type(_G.ForeverDungeonJournal_NS) == "table" and type(_G.ForeverDungeonJournal_NS.QUEST_SHAREABILITY_AUDIT)
            == "table" and "loaded" or "not loaded"))
    print("  name index: " .. (ns.Data.Lib() and "LibQuestieDB" or "not available"))
    if ns.lastError then print("  last error: " .. ns.lastError) end
end

SLASH_STEPHELPERRXP1 = "/rxph"
SlashCmdList.STEPHELPERRXP = function(msg)
    msg = (msg or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local cmd, rest = msg:match("^(%S*)%s*(.-)$")
    cmd = (cmd or ""):lower()
    if cmd == "on" or cmd == "off" then
        ns.db.enabled = cmd == "on"
        ns.Print("helper lines " .. onOff(ns.db.enabled))
    elseif cmd == "autoskip" then
        ns.db.autoSkip = not ns.db.autoSkip
        ns.Print("auto-skip for quests with a missing pre-quest " .. onOff(ns.db.autoSkip))
    elseif cmd == "alt" then
        ns.db.showAlt = not ns.db.showAlt
        ns.Print("Questie position line " .. onOff(ns.db.showAlt))
    elseif cmd == "share" then
        local mode = rest:lower()
        if SHARE_MODES[mode] then
            ns.db.shareInfo = mode
        elseif mode == "" then
            ns.db.shareInfo = SHARE_NEXT[ns.db.shareInfo] or "group"
        else
            ns.Print("usage: /rxph share group | always | off")
            return
        end
        ns.Print("share line " .. shareMode())
    elseif cmd == "where" then
        where(rest)
    elseif cmd == "resume" then
        ns.Nav.Resume()
    elseif cmd == "unlock" then
        ns.db.detached = true
        ns.Print("panel unlocked: drag it with the left mouse button, /rxph lock attaches it to RestedXP again")
    elseif cmd == "lock" then
        ns.db.detached = false
        ns.Print("panel attached to the RestedXP window")
    elseif cmd == "reset" then
        ns.db.detached, ns.db.point = false, nil
        ns.Print("panel position reset")
    elseif cmd == "status" then
        status()
    elseif cmd == "debug" then
        ns.db.debug = not ns.db.debug
        ns.Print("debug " .. onOff(ns.db.debug))
    else
        help()
    end
    ns.UI.ResetLayout()
    ns.MarkDirty()
end

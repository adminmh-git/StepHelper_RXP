-- RXP Step Helper - core: settings, events, refresh loop
local ADDON, ns = ...
ns.ADDON = ADDON

local DEFAULTS = {
    enabled = true,   -- show the helper panel
    autoSkip = false, -- skip steps whose quest needs a pre-quest you don't have
    showAlt = true,   -- show Questie's NPC position when it differs from the guide's
    detached = false, -- panel moved away from the RestedXP window
    debug = false,
}

local PREFIX = "|cff33ccffRXP Step Helper:|r"

function ns.Print(...)
    print(PREFIX, ...)
end

function ns.Debug(...)
    if ns.db and ns.db.debug then
        print(PREFIX, "|cff999999[debug]|r", ...)
    end
end

-- Errors in this addon must never break RestedXP: everything runs through here, and each kind of error is
-- reported once per session.
local reported = {}
function ns.SafeCall(tag, fn, ...)
    local ok, err = pcall(fn, ...)
    if not ok then
        ns.lastError = tag .. ": " .. tostring(err)
        if not reported[tag] then
            reported[tag] = true
            ns.Print("|cffff4040error in " .. tag .. " (shown once):|r " .. tostring(err))
        end
    end
    return ok
end

ns.dirty = true
function ns.MarkDirty()
    ns.dirty = true
end

function ns.InitDB()
    StepHelper_RXPDB = type(StepHelper_RXPDB) == "table" and StepHelper_RXPDB or {}
    for k, v in pairs(DEFAULTS) do
        if StepHelper_RXPDB[k] == nil then
            StepHelper_RXPDB[k] = v
        end
    end
    ns.db = StepHelper_RXPDB
end

local lastSig
function ns.Tick()
    if not ns.db then return end
    ns.SafeCall("questie fix", ns.Shim.Ensure)
    if not ns.db.enabled then
        ns.UI.Hide()
        return
    end
    local sig
    ns.SafeCall("signature", function() sig = ns.Steps.Signature() end)
    if ns.dirty or sig ~= lastSig then
        lastSig, ns.dirty = sig, false
        ns.SafeCall("refresh", ns.Refresh)
    end
    ns.SafeCall("layout", ns.UI.UpdateLayout)
end

function ns.Refresh()
    local rows = ns.Steps.BuildRows()
    ns.UI.Render(rows)
end

local QUEST_EVENTS = {
    QUEST_LOG_UPDATE = true,
    QUEST_ACCEPTED = true,
    QUEST_TURNED_IN = true,
    QUEST_REMOVED = true,
    ZONE_CHANGED_NEW_AREA = true,
    PLAYER_LEVEL_UP = true,
}

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")
for event in pairs(QUEST_EVENTS) do
    events:RegisterEvent(event)
end
events:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 == ADDON then
            ns.InitDB()
        end
    elseif event == "PLAYER_LOGIN" then
        if not ns.db then ns.InitDB() end
        ns.SafeCall("questie fix", ns.Shim.Ensure)
        ns.SafeCall("ui", ns.UI.Create)
        ns.SafeCall("hooks", ns.Steps.Hook)
        ns.SafeCall("name index", ns.Data.WarmNameIndex)
        ns.ticker = C_Timer.NewTicker(0.5, function() ns.SafeCall("tick", ns.Tick) end)
    elseif QUEST_EVENTS[event] then
        if event == "QUEST_TURNED_IN" and type(arg1) == "number" then
            ns.Data.recentTurnIn[arg1] = true
        end
        ns.MarkDirty()
    end
end)

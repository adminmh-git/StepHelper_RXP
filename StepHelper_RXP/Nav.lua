-- RXP Step Helper - routing: Shortest Path Forever when it is there, Blizzard's map pin otherwise
local ADDON, ns = ...
local Nav = {}
ns.Nav = Nav

local OWNER = "RXP Step Helper"
local RXP_OWNER = "RestedXP" -- the owner SPF's RestedXP bridge routes under
local RESUME_DELAY = 3 -- seconds the guide route must be gone before the "arrow lost" line shows

local function api()
    local spf = _G.ShortestPathForever
    if type(spf) == "table" and type(spf.API) == "table" then return spf.API end
end

function Nav.HasSPF()
    return api() ~= nil
end

function Nav.ZoneName(map)
    local info = map and C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(map)
    return info and info.name or ("map " .. tostring(map))
end

function Nav.Describe(loc)
    if not loc then return "?" end
    local zone = Nav.ZoneName(loc.map)
    if loc.dungeon then
        return string.format("%s (entrance in %s %.1f, %.1f)", loc.dungeon, zone, loc.x, loc.y)
    end
    return string.format("%s %.1f, %.1f", zone, loc.x, loc.y)
end

function Nav.Pin(loc, title)
    if not (loc and loc.map) then return false end
    if C_Map and C_Map.CanSetUserWaypointOnMap and C_Map.CanSetUserWaypointOnMap(loc.map) and UiMapPoint then
        C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(loc.map, loc.x / 100, loc.y / 100))
        if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then
            C_SuperTrack.SetSuperTrackedUserWaypoint(true)
        end
        ns.Print(string.format("map pin set: %s - %s", title or "?", Nav.Describe(loc)))
        return true
    end
    ns.Print(string.format("%s - %s (no map pin possible on this map)", title or "?", Nav.Describe(loc)))
    return false
end

-- Left-click: a Shortest Path Forever route, else the map pin
function Nav.GoTo(loc, title)
    if not (loc and loc.map) then return false end
    local A = api()
    if A and type(A.Navigate) == "function" then
        if InCombatLockdown() then
            ns.Print("no new route in combat - try again after the fight")
            return false
        end
        local ok, started = pcall(A.Navigate, OWNER, loc.map, loc.x / 100, loc.y / 100, title)
        if ok and started then
            ns.Print(string.format("route to %s - %s", title or "?", Nav.Describe(loc)))
            return true
        end
        ns.Debug("SPF Navigate refused:", tostring(started))
    end
    return Nav.Pin(loc, title)
end

-- Right-click: the map pin and the world map opened on that zone
function Nav.ShowOnMap(loc, title)
    if not (loc and loc.map) then return end
    Nav.Pin(loc, title)
    if InCombatLockdown() then return end
    if type(_G.OpenWorldMap) == "function" then
        pcall(_G.OpenWorldMap, loc.map)
    elseif WorldMapFrame and WorldMapFrame.SetMapID then
        if not WorldMapFrame:IsShown() and ToggleWorldMap then ToggleWorldMap() end
        WorldMapFrame:SetMapID(loc.map)
    end
end

-- SPF should follow the RestedXP guide, but its route went elsewhere (a map click, Nearby, our own route...)
local lostSince
function Nav.GuideRouteLost()
    local A = api()
    if not A or type(A.CurrentStop) ~= "function" then return false end
    local R = _G.RXP
    if type(R) ~= "table" or type(R.activeWaypoints) ~= "table" or #R.activeWaypoints == 0 then return false end
    if R.isHidden then return false end
    if IsInInstance and IsInInstance() then return false end
    local ok, index, why = pcall(A.CurrentStop, RXP_OWNER)
    if not ok or index or why == "loading" then return false end
    return true
end

-- A resume that did not work (SPF's RestedXP following switched off, no route to the step) hides the line until
-- the guide moves to another step
local suppressedFor
local function stepKey()
    local c = _G.RXPCData
    return c and (tostring(c.currentGuideName) .. "#" .. tostring(c.currentStep)) or "?"
end

-- The same, but only once it has lasted a few seconds (SPF replans for a moment after every step)
function Nav.ShowResume()
    if not Nav.GuideRouteLost() then
        lostSince = nil
        return false
    end
    if suppressedFor and suppressedFor == stepKey() then return false end
    suppressedFor = nil
    lostSince = lostSince or GetTime()
    return GetTime() - lostSince >= RESUME_DELAY
end

function Nav.Resume()
    local A = api()
    if not A or type(A.ResumeRestedXP) ~= "function" then
        ns.Print("Shortest Path Forever is not loaded")
        return
    end
    local ok, followed, why = pcall(A.ResumeRestedXP)
    if ok and followed then
        ns.Print("following the RestedXP guide route again")
    elseif ok and why == "combat" then
        ns.Print("can't resume in combat - try again after the fight")
    else
        ns.Print("Shortest Path Forever could not take the guide route back (RestedXP following off in its " ..
            "Guidance settings, or no route to this step)")
        suppressedFor = stepKey()
    end
    lostSince = nil
    ns.MarkDirty()
end

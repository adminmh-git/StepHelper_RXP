-- RXP Step Helper - the panel under the RestedXP window
local ADDON, ns = ...
local UI = {}
ns.UI = UI

local ROW_H = 16
local PAD = 4
local INDENT = 12
local SKIP_W = 40
local MIN_W, MAX_W = 240, 520

local frame
local rows = {}
local layoutKey

local function savePosition()
    local point, _, relPoint, x, y = frame:GetPoint(1)
    ns.db.point = { point, relPoint, x, y }
end

local function onClick(self, button)
    local d = self.data
    if not d then return end
    if d.kind == "resume" then
        ns.Nav.Resume()
        return
    end
    if not d.loc then return end
    if button == "RightButton" then
        ns.Nav.ShowOnMap(d.loc, d.title)
    else
        ns.Nav.GoTo(d.loc, d.title)
    end
end

local function onEnter(self)
    local d = self.data
    if not (d and d.tooltip) then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    for i, line in ipairs(d.tooltip) do
        if i == 1 then
            GameTooltip:SetText(line, 1, 0.82, 0)
        else
            GameTooltip:AddLine(line, 1, 1, 1, true)
        end
    end
    GameTooltip:Show()
end

local function onLeave()
    GameTooltip:Hide()
end

local function dragStart()
    if ns.db.detached then frame:StartMoving() end
end

local function dragStop()
    if ns.db.detached then
        frame:StopMovingOrSizing()
        savePosition()
    end
end

local function getRow(i)
    if rows[i] then return rows[i] end
    local row = CreateFrame("Button", nil, frame)
    row:SetHeight(ROW_H)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row:RegisterForDrag("LeftButton")

    local text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    text:SetJustifyH("LEFT")
    text:SetWordWrap(false)
    text:SetPoint("LEFT", row, "LEFT", 0, 0)
    text:SetPoint("RIGHT", row, "RIGHT", 0, 0)
    row.text = text

    local hl = row:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints(row)
    hl:SetColorTexture(1, 1, 1, 0.08)

    local skip = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
    skip:SetSize(SKIP_W, ROW_H - 1)
    skip:SetPoint("RIGHT", row, "RIGHT", 0, 0)
    skip:SetText("Skip")
    skip:SetNormalFontObject("GameFontNormalSmall")
    skip:SetHighlightFontObject("GameFontHighlightSmall")
    skip:SetScript("OnClick", function(self)
        local d = self:GetParent().data
        if d and d.skip then ns.Steps.Skip(d.skip, d.skipWhy) end
    end)
    skip:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Skip this quest in the guide", 1, 0.82, 0)
        GameTooltip:AddLine("Same as ticking its box in the RestedXP window.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    skip:SetScript("OnLeave", onLeave)
    row.skip = skip

    row:SetScript("OnClick", onClick)
    row:SetScript("OnEnter", onEnter)
    row:SetScript("OnLeave", onLeave)
    row:SetScript("OnDragStart", dragStart)
    row:SetScript("OnDragStop", dragStop)
    rows[i] = row
    return row
end

function UI.Create()
    if frame then return end
    frame = CreateFrame("Frame", "StepHelperRXPFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:SetSize(300, 2 * PAD)
    if frame.SetBackdrop then
        frame:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Buttons\\WHITE8X8",
            edgeSize = 1,
        })
        frame:SetBackdropColor(0, 0, 0, 0.7)
        frame:SetBackdropBorderColor(0.35, 0.35, 0.35, 0.9)
    end
    frame:Hide()
    UI.frame = frame
end

function UI.Hide()
    if frame then frame:Hide() end
end

function UI.Render(list)
    UI.Create()
    UI.rows = list
    local need = 0
    for i, d in ipairs(list) do
        local row = getRow(i)
        row.data = d
        row.text:SetText(d.text or "")
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD + (d.indent and INDENT or 0), -PAD - (i - 1) * ROW_H)
        row:SetPoint("RIGHT", frame, "RIGHT", -PAD, 0)
        row.skip:SetShown(d.skip ~= nil)
        row.text:SetPoint("RIGHT", row, "RIGHT", d.skip and -(SKIP_W + 4) or 0, 0)
        row:Show()
        -- the width this line needs untruncated: the panel grows past the RestedXP window's width up to MAX_W
        local fs = row.text
        local w = (fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth()) or fs:GetStringWidth() or 0
        w = w + (d.indent and INDENT or 0) + (d.skip and (SKIP_W + 4) or 0) + 2 * PAD + 4
        if w > need then need = w end
    end
    UI.needWidth = need
    for i = #list + 1, #rows do
        rows[i]:Hide()
        rows[i].data = nil
    end
    frame:SetHeight(2 * PAD + #list * ROW_H)
    layoutKey = nil
    UI.UpdateLayout()
end

-- Shown with the RestedXP window; attached under it (above it when there is no room below), or where the
-- player dragged it after /rxph unlock
function UI.UpdateLayout()
    if not frame then return end
    local R = _G.RXP
    local guide = type(R) == "table" and R.RXPFrame
    local count = UI.rows and #UI.rows or 0
    local visible = ns.db.enabled and count > 0 and guide and not R.isHidden
        and (guide:IsShown() or ns.db.detached)
    if not visible then
        frame:Hide()
        return
    end

    local key
    if ns.db.detached then
        key = "detached"
    else
        -- RestedXP shows its current steps above the window, or below it when the window sits near the top of the
        -- screen (CurrentStepFrame.anchor "TOP" / "BOTTOM"). Go under whichever of the two reaches lowest, or over
        -- whichever reaches highest when there is no room below, so the lines never cover a step.
        local scale = guide:GetEffectiveScale()
        local lowFrame, lowEdge = guide, guide:GetBottom()
        local highFrame, highEdge = guide, guide:GetTop()
        local steps = guide.CurrentStepFrame
        if type(steps) == "table" and steps.IsShown and steps:IsShown() then
            local b, t = steps:GetBottom(), steps:GetTop()
            if b and (not lowEdge or b < lowEdge) then lowFrame, lowEdge = steps, b end
            if t and (not highEdge or t > highEdge) then highFrame, highEdge = steps, t end
        end
        local below = (lowEdge or 0) * scale > frame:GetHeight() * scale + 10
        local anchor = below and lowFrame or highFrame
        -- keep the left edge on the RestedXP window's, whatever frame the lines hang from
        local dx = (guide:GetLeft() or 0) - (anchor:GetLeft() or 0)
        local width = math.max(MIN_W, math.min(math.max(guide:GetWidth(), UI.needWidth or 0), MAX_W))
        key = string.format("%s:%s:%.0f:%.0f:%.3f:%d", below and "b" or "a", anchor == guide and "g" or "s", dx,
            width, scale, count)
        if key ~= layoutKey then
            frame:SetScale(scale / UIParent:GetEffectiveScale())
            frame:SetWidth(width)
            frame:SetFrameStrata(guide:GetFrameStrata())
            frame:ClearAllPoints()
            if below then
                frame:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", dx, -2)
            else
                frame:SetPoint("BOTTOMLEFT", anchor, "TOPLEFT", dx, 2)
            end
        end
    end
    if key ~= layoutKey then
        if key == "detached" then
            frame:SetScale(ns.db.scale or 1)
            frame:SetWidth(math.max(MIN_W, math.min(math.max(ns.db.width or 320, UI.needWidth or 0), MAX_W)))
            frame:ClearAllPoints()
            local p = ns.db.point
            if type(p) == "table" and p[1] then
                frame:SetPoint(p[1], UIParent, p[2], p[3], p[4])
            else
                frame:SetPoint("CENTER", UIParent, "CENTER", 0, -150)
            end
        end
        layoutKey = key
    end
    frame:Show()
end

function UI.ResetLayout()
    layoutKey = nil
end

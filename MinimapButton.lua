-- AoE King: button next to the minimap.
-- 1) The game's addon compartment (## AddonCompartmentFunc in the .toc).
-- 2) LibDataBroker + LibDBIcon, if another addon already loaded those libraries
--    (that is what minimap button collectors show).
-- 3) Without LibDBIcon: our own draggable button on the minimap edge.
-- Left click: settings. Right click: ground areas on/off.
local ADDON, ns = ...
local B = {}
ns.MinimapButton = B

local ICON = "Interface\\AddOns\\AoEKing\\Media\\logo"
local NAME = "AoE King"

local function onClick(button)
    if button == "RightButton" then
        ns.ToggleGround()
    else
        ns.Config.Toggle()
    end
end
B.Click = onClick

local function hint(tt)
    tt:AddLine(NAME)
    tt:AddLine(ns.L.BUTTON_LEFT, 1, 1, 1)
    tt:AddLine(ns.L.BUTTON_RIGHT, 1, 1, 1)
end
B.Hint = hint

local ownButton
local function placeButton()
    local ang = math.rad(ns.db.minimap.minimapPos or 220)
    local r = (Minimap:GetWidth() / 2) + 5
    ownButton:ClearAllPoints()
    ownButton:SetPoint("CENTER", Minimap, "CENTER", math.cos(ang) * r, math.sin(ang) * r)
end

local function createOwnButton()
    if ownButton or not Minimap then return end
    ownButton = CreateFrame("Button", "AoEKingMinimapButton", Minimap)
    ownButton:SetSize(31, 31)
    ownButton:SetFrameStrata("MEDIUM")
    ownButton:SetFrameLevel(8)
    ownButton:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    ownButton:RegisterForDrag("LeftButton")
    local back = ownButton:CreateTexture(nil, "BACKGROUND")
    back:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    back:SetSize(24, 24)
    back:SetPoint("CENTER", 0, 1)
    local icon = ownButton:CreateTexture(nil, "ARTWORK")
    icon:SetTexture(ICON)
    icon:SetSize(20, 20)
    icon:SetPoint("CENTER", 0, 1)
    local rim = ownButton:CreateTexture(nil, "OVERLAY")
    rim:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    rim:SetSize(53, 53)
    rim:SetPoint("TOPLEFT")
    ownButton:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    ownButton:SetScript("OnClick", function(_, button) ns.Safe("minimap", onClick, button) end)
    ownButton:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        hint(GameTooltip)
        GameTooltip:Show()
    end)
    ownButton:SetScript("OnLeave", function() GameTooltip:Hide() end)
    ownButton:SetScript("OnDragStart", function(self)
        self:SetScript("OnUpdate", function()
            local mx, my = Minimap:GetCenter()
            local cx, cy = GetCursorPosition()
            local s = Minimap:GetEffectiveScale()
            ns.db.minimap.minimapPos = math.deg(math.atan2(cy / s - my, cx / s - mx)) % 360
            placeButton()
        end)
    end)
    ownButton:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
    placeButton()
    ownButton:SetShown(not ns.db.minimap.hide)
end

function B.Init()
    local LDB = LibStub and LibStub("LibDataBroker-1.1", true)
    local DBIcon = LibStub and LibStub("LibDBIcon-1.0", true)
    if LDB then
        B.obj = B.obj or LDB:NewDataObject(NAME, {
            type = "launcher",
            text = NAME,
            icon = ICON,
            OnClick = function(_, button) ns.Safe("minimap", onClick, button) end,
            OnTooltipShow = function(tt) hint(tt) end,
        })
    end
    if DBIcon and B.obj then
        if not DBIcon:IsRegistered(NAME) then DBIcon:Register(NAME, B.obj, ns.db.minimap) end
        B.mode = "LibDBIcon"
    else
        createOwnButton()
        B.mode = ownButton and "ownButton" or "none"
    end
end

-- Called by the game's addon compartment (set in the .toc).
function AoEKing_OnCompartmentClick(_, button)
    ns.Safe("compartment", onClick, button)
end
function AoEKing_OnCompartmentEnter(_, frame)
    GameTooltip:SetOwner(frame or UIParent, "ANCHOR_LEFT")
    hint(GameTooltip)
    GameTooltip:Show()
end
function AoEKing_OnCompartmentLeave()
    GameTooltip:Hide()
end

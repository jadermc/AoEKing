-- Minimal WoW: Forever API simulator (1.60.1 / interface 16001) for tests outside the game.
-- Reproduces what matters to AoE King: frames, events, positions, totems and secret values.
local M = {}

M.time = 100
M.combat = false
M.instance, M.instanceType = false, nil
M.positions = {}        -- [unit] = { n, w, map }
M.facing = 0
M.totems = {}          -- [slot] = { name, start, duration, icon, id }
M.multicast = {}       -- [slot] = { ids }
M.spells = {}          -- [id] = { name, icon, desc }
M.group = {}           -- list of units "party1".. with class token
M.plates = {}          -- [unit] = nameplate frame
M.names = {}           -- [unit] = name (or secret)
M.owners = {}           -- [unit] = true/false (UnitIsOwnerOrControllerOfUnit)
M.guids = {}            -- [unit] = GUID
M.mouse = {}            -- [button] = true while held
M.cvars = {}
M.enemies = {}
M.loadedAddons = {}
M.libstub = nil
M.zoom = 15
M.printed = {}
M.frames = {}
M.tickers = {}
M.secrets = setmetatable({}, { __mode = "k" })

-- secret value: comparing or adding errors, like in the game
local mtSecret = {
    __lt = function() error("attempt to compare a secret value") end,
    __le = function() error("attempt to compare a secret value") end,
    __add = function() error("attempt to perform arithmetic on a secret value") end,
    __sub = function() error("attempt to perform arithmetic on a secret value") end,
    __concat = function() error("attempt to concatenate a secret value") end,
    __tostring = function() return "<secret>" end,
}
function M.Secret()
    local s = setmetatable({}, mtSecret)
    M.secrets[s] = true
    return s
end

-- Generic frames: any unknown method is accepted and recorded.
local Frame = {}
local mtFrame = {
    __index = function(self, k)
        local f = Frame[k]
        if f then return f end
        -- only API methods (starting with an uppercase letter) get a generic function
        if type(k) ~= "string" or not k:match("^%u") then return nil end
        return function(obj, ...)
            obj._calls[k] = { ... }
            return nil
        end
    end,
}

local function newObject(kind, name, parentFrame)
    local o = setmetatable({
        _type = kind, _name = name, _parent = parentFrame, _scripts = {}, _calls = {},
        _shown = true, _w = 0, _h = 0, _points = {}, _events = {}, _children = {},
        _value = 0, _min = 0, _max = 1,
    }, mtFrame)
    if parentFrame and parentFrame._children then table.insert(parentFrame._children, o) end
    table.insert(M.frames, o)
    return o
end
M.New = newObject

function Frame:SetScript(k, fn) self._scripts[k] = fn end
function Frame:GetScript(k) return self._scripts[k] end
function Frame:HookScript(k, fn) self._scripts[k] = fn end
function Frame:Show() self._shown = true end
function Frame:Hide() self._shown = false end
function Frame:SetShown(v) self._shown = v and true or false end
function Frame:IsShown()
    if not self._shown then return false end
    if self._parent and self._parent.IsShown then return self._parent:IsShown() end
    return true
end
function Frame:IsVisible() return self:IsShown() end
function Frame:SetSize(w, h) self._w, self._h = w, h end
function Frame:SetWidth(w) self._w = w end
function Frame:SetHeight(h) self._h = h end
function Frame:GetWidth() return self._w end
function Frame:GetHeight() return self._h end
function Frame:SetPoint(...)
    local p = { ... }
    self._lastPoint = p
    if p[2] and p[2] == M.navFrame then
        if M.navAnchorError then error(M.navAnchorError, 0) end
        M.hung = self
    end
    for i, old in ipairs(self._points) do
        if old[1] == p[1] then self._points[i] = p return end -- a point set again replaces the old one
    end
    table.insert(self._points, p)
end
function Frame:ClearAllPoints() self._points = {} end
function Frame:SetAllPoints() self._points = { { "ALL" } } end
function Frame:GetPoint() local p = self._points[1] or { "CENTER", nil, "CENTER", 0, 0 } return p[1], p[2], p[3], p[4], p[5] end
function Frame:CreateTexture(name) return newObject("Texture", name, self) end
function Frame:CreateFontString(name) return newObject("FontString", name, self) end
function Frame:CreateMaskTexture(name) return newObject("MaskTexture", name, self) end
function Frame:CreateLine(name) return newObject("Line", name, self) end
function Frame:SetStartPoint(p, rel, x, y) self._start = { x, y } end
function Frame:SetEndPoint(p, rel, x, y) self._end = { x, y } end
function Frame:SetThickness(t) self._thick = t end
function Frame:SetSnapToPixelGrid(v) self._snap = v end
function Frame:SetTexelSnappingBias(v) self._texelBias = v end
function Frame:SetText(t) self._text = t end
function Frame:GetText() return self._text end
function Frame:SetTexture(t) self._texture = t end
function Frame:SetAlpha(a) self._alpha = a end
function Frame:GetAlpha() return self._alpha or 1 end
function Frame:SetVertexColor(r, g, b, a) self._color = { r, g, b, a } end
function Frame:SetColorTexture(r, g, b, a) self._color = { r, g, b, a } end
function Frame:SetRotation(r) self._rotation = r end
function Frame:RegisterEvent(e)
    if M.refusedEvent == e then return false end
    self._events[e] = true
    return true
end
function Frame:RegisterUnitEvent(e) self._events[e] = true end
function Frame:UnregisterEvent(e) self._events[e] = nil end
function Frame:SetMinMaxValues(a, b) self._min, self._max = a, b end
function Frame:GetValue() return self._value end
function Frame:SetValue(v)
    if v < self._min then v = self._min end
    if v > self._max then v = self._max end
    self._value = v
    local s = self._scripts.OnValueChanged
    if s then s(self, v) end
end
function Frame:SetNormalTexture(t) self._normal = newObject("Texture", nil, self) self._normal._texture = t end
function Frame:GetNormalTexture() return self._normal end
function Frame:StartMoving() end
function Frame:StopMovingOrSizing() end
function Frame:GetCenter() return self._cx, self._cy end
function Frame:SetScale(s) self._scale = s self._calls.SetScale = { s } end
function Frame:GetScale() return self._scale or 1 end
function Frame:GetEffectiveScale() return self._scale or 1 end
function Frame:SetTexCoord(...) self._coord = { ... } end
function Frame:SetVertexOffset(i, x, y) self._vert = self._vert or {} self._vert[i] = { x, y } end
function Frame:Click() local s = self._scripts.OnClick if s then s(self, "LeftButton") end end

function M.Install()
    local G = _G
    G.UIParent = newObject("Frame", "UIParent")
    G.Minimap = newObject("Frame", "Minimap")
    G.Minimap._w, G.Minimap._h = 140, 140
    G.GetLocale = function() return M.locale or "enUS" end
    G.GetRealmName = function() return "Nightslayer" end
    G.GetCursorPosition = function() return 0, 0 end
    G.UnitCanAttack = function(_, u) return M.enemies[u] or false end
    G.IsAddOnLoaded = function(n) return M.loadedAddons[n] or false end
    G.LibStub = M.libstub
    G.UIParent._w, G.UIParent._h = 1920, 1080
    -- CVars that exist on Forever (nameplateShowFriendlyTotems does NOT exist there)
    M.cvars = { nameplateShowFriendlyPlayerTotems = "0", nameplateShowFriends = "0", nameplateShowAll = "0",
        nameplateShowEnemyTotems = "0", cameraFov = "90", showInGameNavigation = "1" }
    G.GetCVar = function(k) return M.cvars[k] end
    G.SetCVar = function(k, v)
        if M.combat then error("SetCVar is blocked in combat.") end
        M.cvars[k] = tostring(v)
    end
    G.GetCameraZoom = function() return M.zoom end
    G.IsPlayerMoving, G.GetUnitSpeed = nil, nil
    G.UnitName = function(u) if u == "player" then return "Muumuu" end return M.names[u] end
    G.UnitIsOwnerOrControllerOfUnit = function(_, u) return M.owners[u] end
    G.UnitGUID = function(u) return M.guids[u] end
    G.UnitIsPlayer = function(u) return u == "player" or (type(u) == "string" and u:find("^party%d") ~= nil) end
    G.IsMounted = function() return M.mounted or false end
    G.UnitRace = function() return M.race or "Orc", M.race or "Orc" end
    M.auras = {}
    G.C_UnitAuras = { GetAuraDataByIndex = function(unit, i, filter)
        if unit ~= "player" then return nil end
        local n = M.auras[i]
        if type(n) == "table" then return n end
        if n then return { name = n } end
    end }
    G.UnitIsDeadOrGhost = function() return false end
    M.loc = nil
    G.C_LossOfControl = {
        GetActiveLossOfControlDataCount = function() return M.loc and #M.loc or 0 end,
        GetActiveLossOfControlData = function(i) return M.loc and M.loc[i] end,
    }
    -- navigation marker (Forever): the map pin and the frame the game puts at its spot on screen
    M.mapW, M.mapH = 2000, 1500
    M.userPin, M.superPin, M.superQuest, M.navValid, M.navClamped = nil, false, 0, true, false
    M.navFrame = newObject("Frame", nil, nil)
    M.navFrame._cx, M.navFrame._cy = 0, 0
    M.navSetCount = 0
    G.C_Map = G.C_Map or {}
    G.UiMapPoint = { CreateFromCoordinates = function(id, x, y) return { uiMapID = id, position = { x = x, y = y } } end }
    G.C_Map.CanSetUserWaypointOnMap = function() return M.navOn end
    G.C_Map.GetBestMapForUnit = function() return 1415 end
    G.C_Map.GetPlayerMapPosition = function()
        local p = M.positions.player
        return { x = 0.5 - p[2] / M.mapW, y = 0.5 - p[1] / M.mapH }
    end
    G.C_Map.GetMapWorldSize = function() return M.mapW, M.mapH end
    -- not protected on Forever (wowless API data): works in combat too
    G.C_Map.SetUserWaypoint = function(pt)
        M.userPin = pt
        M.navSetCount = M.navSetCount + 1
    end
    G.C_Map.ClearUserWaypoint = function() M.userPin = nil end
    M.worldMapShown = false
    G.WorldMapFrame = { IsShown = function() return M.worldMapShown end }
    G.C_Map.HasUserWaypoint = function() return M.userPin ~= nil end
    G.C_Map.GetUserWaypoint = function() return M.userPin end
    G.C_SuperTrack = {
        SetSuperTrackedUserWaypoint = function(v) M.superPin = v and true or false; if v then M.superQuest = 0 end end,
        IsSuperTrackingUserWaypoint = function() return M.superPin end,
        GetSuperTrackedQuestID = function() return M.superQuest end,
        SetSuperTrackedQuestID = function(q) M.superQuest = q; M.superPin = false end,
    }
    G.C_Navigation = {
        GetFrame = function() if M.navOn and M.userPin and M.superPin then return M.navFrame end end,
        HasValidScreenPosition = function() return M.navValid end,
        WasClampedToScreen = function() return M.navClamped end,
    }
    -- world position of the pin (north, west), from its map coordinates
    function M.PinWorld()
        if not M.userPin then return nil end
        return (0.5 - M.userPin.position.y) * M.mapH, (0.5 - M.userPin.position.x) * M.mapW
    end
    G.IsMouseButtonDown = function(b) return M.mouse[b] == true end
    -- the game's camera/movement functions that key bindings call in Lua (Forever: all 42 can be hooked)
    for _, name in ipairs({ "CameraOrSelectOrMoveStart", "CameraOrSelectOrMoveStop", "TurnOrActionStart",
        "MoveForwardStart", "MoveForwardStop", "MoveBackwardStart", "MoveBackwardStop",
        "StrafeLeftStart", "StrafeLeftStop", "StrafeRightStart", "StrafeRightStop",
        "TurnOrActionStop", "MouselookStart", "MouselookStop", "CameraZoomIn", "CameraZoomOut",
        "MoveViewLeftStart", "MoveViewLeftStop", "MoveViewRightStart", "MoveViewRightStop", "MoveViewUpStart",
        "MoveViewUpStop", "MoveViewDownStart", "MoveViewDownStop", "MoveViewInStart", "MoveViewInStop",
        "MoveViewOutStart", "MoveViewOutStop", "SetView", "ResetView", "FlipCameraYaw" }) do
        if not M["orig_" .. name] then G[name] = function() end end
    end
    M.mouselook = false
    G.IsMouselooking = function() return M.mouselook end
    G.hooksecurefunc = function(where, name, fn)
        if type(where) == "string" then where, name, fn = G, where, name end
        local orig = where[name]
        if type(orig) ~= "function" then error("hooksecurefunc: no function " .. tostring(name)) end
        where[name] = function(...)
            orig(...)
            fn(...)
        end
    end
    -- the action bars: M.actions[slot] = { kind, id, sub }, M.macros[index] = the spell it casts
    M.actions, M.macros = {}, {}
    G.UseAction = function() end
    G.CastSpellByName, G.CastSpellByID, G.CastSpell = function() end, function() end, function() end
    G.GetActionInfo = function(slot) local a = M.actions[slot] if a then return a[1], a[2], a[3] end end
    G.GetMacroSpell = function(index) return M.macros[index] end
    -- like Forever: SaveView(n) writes the current camera into cameraPitch/Yaw/Distance<A..E>
    G.SaveView = function(i)
        local L = string.char(64 + i)
        if M.liveCamera then
            M.cvars["cameraPitch" .. L] = tostring(M.liveCamera.pitch)
            M.cvars["cameraDistance" .. L] = tostring(M.liveCamera.dist)
            M.cvars["cameraYaw" .. L] = tostring(M.liveCamera.yaw or 0)
        end
        if i == 5 and M.camPitch then M.cvars.cameraSavedPitch = tostring(M.camPitch) end
    end
    G.C_Console = { GetAllCommands = function()
        return { { command = "cameraSavedPitch" }, { command = "cameraFov" }, { command = "nameplateShowAll" } }
    end }
    G.C_NamePlate = {
        GetNamePlateForUnit = function(u) return M.plates[u] end,
        GetNamePlates = function()
            local l = {}
            for _, p in pairs(M.plates) do l[#l + 1] = p end
            return l
        end,
    }
    G.CreateFrame = function(kind, name, parentFrame) local f = newObject(kind, name, parentFrame) if name then G[name] = f end return f end
    G.GetTime = function() return M.time end
    if G.time == nil then G.time = os.time end
    G.InCombatLockdown = function() return M.combat end
    G.IsInInstance = function() return M.instance, M.instanceType end
    G.issecretvalue = function(v) return M.secrets[v] == true end
    G.UnitPosition = function(u)
        if M.instance then return nil, nil, nil, 389 end
        local p = M.positions[u]
        if not p then return nil end
        return p[1], p[2], 0, p[3]
    end
    G.GetPlayerFacing = function() if M.instance then return nil end return M.facing end
    G.GetTotemInfo = function(slot)
        local t = M.totems[slot]
        if M.combat then
            return M.Secret(), M.Secret(), M.Secret(), M.Secret(), M.Secret(), M.Secret(), M.Secret()
        end
        if not t then return true, "", 0, 0, nil, 1, nil end
        return true, t.name, t.start, t.duration, t.icon, 1, t.id
    end
    G.GetTotemDuration = function(slot)
        if not M.totems[slot] then return nil end
        return { durationObject = true, slot = slot }
    end
    G.GetMultiCastTotemSpells = function(slot)
        local l = M.multicast[slot] or {}
        return unpack(l)
    end
    G.C_Spell = {
        GetSpellName = function(id) local m = M.spells[id] return m and m.name end,
        GetSpellTexture = function(id) local m = M.spells[id] return m and m.icon end,
        GetSpellDescription = function(id) local m = M.spells[id] return m and m.desc end,
    }
    G.IsInGroup = function() return #M.group > 0 end
    G.IsInRaid = function() return M.raid == true end
    G.UnitExists = function(u)
        if M.plates[u] then return true end
        for _, g in ipairs(M.group) do if g.unit == u then return true end end
        return u == "player"
    end
    G.UnitIsUnit = function(a, b) return a == b end
    G.UnitClass = function(u)
        for _, g in ipairs(M.group) do if g.unit == u then return g.classToken, g.classToken end end
        return "Shaman", "SHAMAN"
    end
    G.RAID_CLASS_COLORS = { SHAMAN = { r = 0, g = 0.44, b = 0.87 }, WARRIOR = { r = 0.78, g = 0.61, b = 0.43 } }
    G.C_Timer = {
        NewTicker = function(_, fn) table.insert(M.tickers, fn) return {} end,
        After = function(_, fn) fn() end,
    }
    G.C_AddOns = { GetAddOnMetadata = function() return "0.4.0" end,
        IsAddOnLoaded = function(n) return M.loadedAddons[n] or false end }
    G.GetBuildInfo = function() return "1.60.1", "71139", "Nov 2026", 16001 end
    G.print = function(...)
        local t = {}
        for i = 1, select("#", ...) do t[#t + 1] = tostring(select(i, ...)) end
        table.insert(M.printed, table.concat(t, " "))
    end
    G.date = function(f)
        if f == "%Y%m%d" then return M.today or "20270115" end -- the season tests choose the day
        return os.date(f)
    end
    G.debugstack = function() return "stack" end
    G.SlashCmdList = {}
    G.UISpecialFrames = {}
    G.tinsert = table.insert
    G.GameTooltip = newObject("GameTooltip", "GameTooltip")
    G.ColorPickerFrame = newObject("Frame", "ColorPickerFrame")
    G.ColorPickerFrame.GetColorRGB = function() return M.pickedColor[1], M.pickedColor[2], M.pickedColor[3] end
    G.ColorPickerFrame.GetColorAlpha = function() return M.pickedColor[4] end
    G.ColorPickerFrame.SetupColorPickerAndShow = function(_, info) M.colorInfo = info end
    M.pickedColor = { 1, 0, 1, 0.5 }
    G.Settings = {
        RegisterCanvasLayoutCategory = function(p, name) M.category = { p = p, name = name } return M.category end,
        RegisterAddOnCategory = function(c) M.registeredCategory = c end,
    }
end

-- Fires an event on every frame that registered it.
function M.FireEvent(name, ...)
    for _, f in ipairs(M.frames) do
        if f._events[name] and f._scripts.OnEvent then f._scripts.OnEvent(f, name, ...) end
    end
end

-- Runs a frame's OnUpdate for "seconds".
function M.Update(frame, seconds)
    local s = frame._scripts.OnUpdate
    if s then s(frame, seconds or 0.1) end
end

-- Creates a unit's nameplate at screen position (x, y)
function M.NewPlate(unit, name, x, y, mine)
    local p = newObject("Frame", nil, nil)
    p._cx, p._cy = x, y
    p.namePlateUnitToken = unit
    p.UnitFrame = newObject("Frame", nil, p) -- the game's look of the plate (name, bar)
    M.plates[unit] = p
    M.names[unit] = name
    M.owners[unit] = mine
    M.guids[unit] = "Creature-0-1-2-3-" .. unit .. "-" .. tostring(M.time)
    return p
end

function M.Advance(seconds) M.time = M.time + seconds end

-- The game's work between the addons and the picture: a frame that reaches to the marker changes its size with
-- it, and is told. Returns true when somebody was.
function M.Layout()
    local f, from, to = M.hung, nil, nil
    for _, p in ipairs(f and f._points or {}) do
        if p[2] == M.navFrame then to = p elseif p[1] == "BOTTOMLEFT" then from = p end
    end
    if not (from and to) then return false end
    local k = M.navFrame:GetEffectiveScale() / UIParent:GetEffectiveScale()
    local w, h = M.navFrame._cx * k - from[4], M.navFrame._cy * k - from[5]
    if w == f._w and h == f._h then return false end
    f._w, f._h = w, h
    local told = f._scripts.OnSizeChanged
    if told then told(f, w, h) end
    return told ~= nil
end

function M.Load(folder, files)
    local ns = {}
    for _, file in ipairs(files) do
        local fn, err = loadfile(folder .. "/" .. file)
        if not fn then error("failed to load " .. file .. ": " .. tostring(err)) end
        fn("AoEKing", ns)
    end
    return ns
end

return M

-- One-session visual preset. No camera control, resolution changes or external shaders.
-- beta5: three strengths (2x, 5x, 8x) tuned on the owner's three reference clips. The
-- references keep the blacks, lift mids and highlights (S curve), sharpen detail about 4x,
-- deepen contact shadows and remove part of the scene's colour cast. Only night adds a vignette.
-- beta8: a fourth strength, 10x, pushes every setting further and adds a simulated lens
-- fringe (the UI cannot shift the scene's colour channels, so a fixed ring tints the edges).
local _, ns = ...
local F = { active = false, owned = {} }
ns.Cinema = F
local MEDIA = "Interface\\AddOns\\AoEKing\\Media\\"
local overlay

F.LEVELS = { 2, 5, 8, 10 }
local STEP = { [2] = 1, [5] = 2, [8] = 3, [10] = 4 }

function F.Level()
    local n = AoEKingDB and AoEKingDB.cinemaLevel
    return STEP[n] and n or 2
end

-- Scope all writes (including recovery from SavedVariables) to this allowlist.
-- Never lower a stronger setting the player already uses. s = 1, 2, 3, 4 for 2x, 5x, 8x, 10x.
local function raise(x, step, ceiling)
    return math.max(x, math.min(x + step, ceiling))
end
local function pick(s, a, b, c, d)
    if s == 1 then return a elseif s == 2 then return b elseif s == 3 then return c end
    return d
end
local controls = {
    -- quality levels first: a client may adjust related settings when they change
    { "graphicsSSAO", 0, 4, function(x, s) return s == 1 and x or math.max(x, pick(s, 0, 2, 3, 4)) end },
    { "graphicsShadowQuality", 0, 5, function(x, s) return s == 1 and x or math.max(x, pick(s, 0, 3, 4, 5)) end },
    -- beta15 review of three night clips: the filter opens the mist and the lit paths and keeps
    -- the darkest areas dark, so every strength leans on gamma, with less contrast than beta8.
    -- Lamps do gain a halo (near 50 pixels at most), so 10x has a higher glow floor.
    { "Contrast", 0, 100, function(x, s) return raise(x, pick(s, 4, 8, 11, 14), pick(s, 58, 63, 68, 72)) end, sdr = true },
    -- beta15 no longer changes Brightness; the entry stays so a log left by beta14 is restored
    { "Brightness", 0, 100, function(x) return x end, sdr = true },
    { "Gamma", 0.3, 2.8, function(x, s)
        return raise(x, pick(s, 0.08, 0.18, 0.30, 0.45), pick(s, 1.34, 1.46, 1.61, 1.80))
    end, sdr = true },
    { "specular", 0, 1, function() return 1 end },
    { "reflectionMode", 0, 3, function() return 3 end },
    { "assaoShadowMult", 0, 5, function(x, s) return raise(x, pick(s, 0.1, 0.3, 0.5, 0.8), pick(s, 1.9, 1.9, 1.9, 2.4)) end },
    { "bloomEnable", 0, 1, function() return 1 end },
    { "bloomUserMult", 0, 1, function(x, s) return math.max(x, pick(s, 0.40, 0.45, 0.60, 0.80)) end },
    -- lower is sharper here (0 = strongest); -1 means sharpening off
    { "ResampleSharpness", -1, 2, function(x, s)
        local t = pick(s, 0.4, 0.2, 0.05, 0)
        return x < 0 and t or math.min(x, t)
    end },
    { "ResampleAlwaysSharpen", 0, 1, function() return 1 end },
}

local function read(key)
    local get = C_CVar and C_CVar.GetCVar or GetCVar
    if not get then return end
    local ok, value = pcall(get, key)
    if ok and value and not (issecretvalue and issecretvalue(value)) then
        return tonumber(value)
    end
end
local function valid(spec, x)
    return type(x) == "number" and x >= spec[2] and x <= spec[3]
end
local function same(x, y)
    return x and y and math.abs(x - y) < 0.00001
end
local function write(key, value)
    local set = C_CVar and C_CVar.SetCVar or SetCVar
    if set then pcall(set, key, tostring(value)) end
    return read(key)
end
function F.ZoneAllowed()
    if not IsInInstance then return true end
    local inside, kind = IsInInstance()
    return not inside or kind == "party"
end

local function inCombat()
    return InCombatLockdown and InCombatLockdown()
end
local function refresh()
    if ns.Config and ns.Config.RefreshCinema then ns.Config.RefreshCinema() end
    if F.RefreshMonitor then F.RefreshMonitor() end
end

-- Writes the chosen strength. Called on activation and on every strength change.
-- The log keeps the player's original value. A value changed by the player while the
-- preset is on belongs to the player and is no longer touched or restored.
local function apply()
    local s = STEP[F.Level()]
    local hdr = read("HDROutput") == 1
    local log = AoEKingDB.cinemaRestore or {}
    AoEKingDB.cinemaRestore = log
    F.pending = nil
    for _, spec in ipairs(controls) do
        local key = spec[1]
        local current = read(key)
        local pair = type(log[key]) == "table" and log[key] or nil
        if pair and not same(current, pair.applied) then
            log[key], pair = nil, nil
            F.owned[key] = true
        end
        local base = pair and pair.before or current
        if not F.owned[key] and valid(spec, base) and not (hdr and spec.sdr) then
            local target = spec[4](base, s)
            if not same(current, target) then current = write(key, target) end
            if same(current, base) then
                log[key] = nil
            elseif valid(spec, current) then
                log[key] = { before = base, applied = current }
            end
        end
    end
    if not next(log) then AoEKingDB.cinemaRestore = nil end
end

-- Keep only changed values. A game option edited by the player while the preset
-- is on takes precedence. Keep failed restores for combat end or next login.
function F.Recover()
    if inCombat() then return end
    if F.active then
        if F.pending then apply() refresh() end
        return
    end
    if not AoEKingDB or not AoEKingDB.cinemaRestore then return end
    local log = AoEKingDB.cinemaRestore
    local retry
    for i = #controls, 1, -1 do
        local spec = controls[i]
        local key = spec[1]
        local pair = type(log) == "table" and log[key]
        if type(pair) == "table" and valid(spec, pair.before) and valid(spec, pair.applied) then
            local current = read(key)
            if same(current, pair.applied) then
                current = write(key, pair.before)
                if not same(current, pair.before) and valid(spec, current) then pair.applied = current end
            else
                -- A different value belongs to the user or another addon.
                if current then pair = nil end
            end
            if pair and not same(current, pair.before) then
                retry = retry or {}
                retry[key] = pair
            end
        end
    end
    AoEKingDB.cinemaRestore = retry
    refresh()
end

-- Screen layers. The UI cannot read a scene's pixels, so the grade follows the
-- time of day and indoor state. Each entry: grade RGB (MOD, removes the cast),
-- vignette alpha, sky haze alpha, lens fringe alpha. Columns are 2x, 5x, 8x and 10x.
local PALETTE = {
    day    = { { 0.99, 1.00, 1.00, 0.00, 0.03, 0 }, { 0.97, 1.00, 1.00, 0.04, 0.06, 0 },
               { 0.95, 1.00, 1.00, 0.08, 0.09, 0 }, { 0.93, 1.00, 1.00, 0.12, 0.09, 0.18 } },
    inside = { { 0.97, 1.00, 1.00, 0.08, 0.00, 0 }, { 0.94, 0.99, 1.00, 0.15, 0.00, 0 },
               { 0.90, 0.98, 1.00, 0.22, 0.00, 0 }, { 0.87, 0.97, 1.00, 0.28, 0.00, 0.12 } },
    -- beta15: lamps go from amber to near white in the clips, so the night is only slightly warm
    night  = { { 1.00, 0.99, 0.98, 0.20, 0.00, 0 }, { 1.00, 0.98, 0.96, 0.32, 0.00, 0 },
               { 1.00, 0.98, 0.94, 0.45, 0.00, 0 }, { 1.00, 0.97, 0.92, 0.55, 0.00, 0.10 } },
}
local N = 6
F.PALETTE = PALETTE
local function mix(out, a, b, t)
    for i = 1, N do out[i] = a[i] + (b[i] - a[i]) * t end
end
local function sample(f)
    f.check = 0
    local s = STEP[F.Level()]
    local hour, minute
    if GetGameTime then hour, minute = GetGameTime() end
    local time = (hour or 12) + (minute or 0) / 60
    local daylight = math.max(0, math.min(1, (7.5 - math.abs(time - 12.5)) / 2))
    if IsIndoors and IsIndoors() then
        mix(f.target, PALETTE.inside[s], PALETTE.inside[s], 0)
    else
        mix(f.target, PALETTE.night[s], PALETTE.day[s], daylight)
    end
    for i = 1, N do
        if f.target[i] ~= f.current[i] then
            f.fade = 0
            for j = 1, N do f.start[j] = f.current[j] end
            return
        end
    end
end
local function paintLayers(f)
    local p = f.current
    f.grade:SetVertexColor(p[1], p[2], p[3], 1)
    f.rim:SetVertexColor(0.01, 0.01, 0.03, p[4])
    -- beta8: a blue-gray haze; the day example darkens the top of the screen instead of lifting it
    f.haze:SetVertexColor(0.55, 0.62, 0.70, p[5])
    f.prism:SetVertexColor(1, 1, 1, p[6])
end
local function tick(f, dt)
    f.check = f.check + dt
    if f.check >= 2 then sample(f) end
    if f.fade >= 1 then return end
    f.fade = math.min(1, f.fade + dt / 0.85)
    local t = f.fade
    mix(f.current, f.start, f.target, t * t * (3 - 2 * t))
    paintLayers(f)
end
local function create()
    local f = CreateFrame("Frame", nil, UIParent)
    f:Hide()
    f:SetAllPoints(UIParent)
    f:SetFrameStrata("BACKGROUND")
    f:SetFrameLevel(0)
    f:EnableMouse(false)
    -- beta8: the coloured lens fringe of 10x sits under the vignette, so dark corners stay dark
    f.prism = f:CreateTexture(nil, "BACKGROUND", nil, -1)
    f.prism:SetAllPoints(f)
    f.prism:SetTexture(MEDIA .. "cinema-prism")
    f.rim = f:CreateTexture(nil, "BACKGROUND")
    f.rim:SetAllPoints(f)
    f.rim:SetTexture(MEDIA .. "cinema-rim")
    f.haze = f:CreateTexture(nil, "ARTWORK")
    f.haze:SetAllPoints(f)
    f.haze:SetTexture(MEDIA .. "cinema-light")
    f.grade = f:CreateTexture(nil, "OVERLAY")
    f.grade:SetAllPoints(f)
    f.grade:SetTexture("Interface\\Buttons\\WHITE8X8")
    f.grade:SetBlendMode("MOD")
    f.start, f.current, f.target, f.fade, f.check = {}, {}, {}, 1, 0
    f:SetScript("OnUpdate", tick)
    return f
end

-- ===== Small window (beta6) ================================================
-- A small movable window that opens with the filter. beta14 (owner): only On/Off and the four
-- strengths, no live values, and a more opaque background.
local monitor
local PAD, GAP, SWITCH_W, LEVEL_W, BUTTON_H = 10, 6, 56, 46, 26

local function paintButton(b, on, r, g, blue)
    b.bg:SetColorTexture(on and r or 0.09, on and g or 0.10, on and blue or 0.13, 1)
    b.edge:SetColorTexture(on and 0.45 or 0.22, on and 0.85 or 0.24, on and 0.45 or 0.28, 1)
    b.text:SetTextColor(on and 1 or 0.72, on and 1 or 0.72, on and 1 or 0.72)
end

-- Called by refresh() on every change of the filter, so the window needs no timer.
local function monitorUpdate()
    local m = monitor
    if not m then return end
    m.switch.text:SetText(F.active and "On" or "Off")
    paintButton(m.switch, F.active, 0.08, 0.34, 0.16)
    local level = F.Level()
    for n, b in pairs(m.levels) do paintButton(b, n == level, 0.25, 0.08, 0.34) end
end

local function savePosition(m)
    local point, _, rel, x, y = m:GetPoint()
    AoEKingDB.cinemaMonitor = { point or "RIGHT", rel or point or "RIGHT", x or 0, y or 0 }
end

local function createMonitor()
    local m = CreateFrame("Frame", "AoEKingFilterMonitor", UIParent)
    m:SetSize(2 * PAD + SWITCH_W + #F.LEVELS * (GAP + LEVEL_W), 30 + BUTTON_H + PAD)
    m:SetFrameStrata("FULLSCREEN")
    local pos = AoEKingDB.cinemaMonitor
    if type(pos) == "table" and type(pos[3]) == "number" and type(pos[4]) == "number" then
        m:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
    else
        m:SetPoint("RIGHT", UIParent, "RIGHT", -40, 120)
    end
    m:SetClampedToScreen(true)
    m:SetMovable(true)
    m:EnableMouse(true)
    m:RegisterForDrag("LeftButton")
    m:SetScript("OnDragStart", m.StartMoving)
    m:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() savePosition(self) end)
    local bg = m:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(m)
    bg:SetColorTexture(0.03, 0.05, 0.08, 0.97)
    for _, side in ipairs({ { "TOPLEFT", "TOPRIGHT", true }, { "BOTTOMLEFT", "BOTTOMRIGHT", true },
        { "TOPLEFT", "BOTTOMLEFT" }, { "TOPRIGHT", "BOTTOMRIGHT" } }) do
        local t = m:CreateTexture(nil, "BORDER")
        t:SetPoint(side[1])
        t:SetPoint(side[2])
        if side[3] then t:SetHeight(1) else t:SetWidth(1) end
        t:SetColorTexture(0.42, 0.26, 0.56, 1)
    end
    m.title = m:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    m.title:SetPoint("TOPLEFT", 10, -8)
    m.title:SetText("AoE King")
    m.close = CreateFrame("Button", nil, m)
    m.close:SetSize(20, 20)
    m.close:SetPoint("TOPRIGHT", -3, -3)
    local x = m.close:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    x:SetPoint("CENTER")
    x:SetText("x")
    x:SetTextColor(0.75, 0.75, 0.75)
    m.close:SetScript("OnEnter", function() x:SetTextColor(1, 0.35, 0.3) end)
    m.close:SetScript("OnLeave", function() x:SetTextColor(0.75, 0.75, 0.75) end)
    m.close:SetScript("OnClick", function() m:Hide() end)
    local function smallButton(caption, x0, width, onClick)
        local b = CreateFrame("Button", nil, m)
        b:SetSize(width, BUTTON_H)
        b:SetPoint("TOPLEFT", x0, -30)
        b.bg = b:CreateTexture(nil, "BACKGROUND")
        b.bg:SetAllPoints(b)
        b.edge = b:CreateTexture(nil, "BORDER")
        b.edge:SetPoint("BOTTOMLEFT")
        b.edge:SetPoint("BOTTOMRIGHT")
        b.edge:SetHeight(2)
        b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        b.text:SetPoint("CENTER")
        b.text:SetText(caption)
        b:SetScript("OnClick", function() ns.Safe("cinema", onClick) end)
        return b
    end
    -- Off keeps this window open, so the same button can turn the filter on again
    m.switch = smallButton("Off", PAD, SWITCH_W, function() F.Toggle(true) end)
    m.levels = {}
    for i, n in ipairs(F.LEVELS) do
        m.levels[n] = smallButton(n .. "x", PAD + SWITCH_W + GAP + (i - 1) * (LEVEL_W + GAP), LEVEL_W,
            function() F.SetLevel(n) end)
    end
    m:Hide()
    return m
end

F.RefreshMonitor = monitorUpdate

function F.ShowMonitor()
    monitor = monitor or createMonitor()
    F.monitor = monitor
    monitorUpdate()
    monitor:Show()
end

-- keepWindow: the small window stays when its own button turned the filter off
function F.Stop(keepWindow)
    F.active, F.pending = false, nil
    if overlay then overlay:Hide() end
    if monitor and keepWindow ~= true then monitor:Hide() end
    F.Recover()
    refresh()
end

-- 2x, 5x, 8x or 10x. The layers change at once. Graphics settings wait for the end of combat.
function F.SetLevel(n)
    if not STEP[n] then return end
    AoEKingDB.cinemaLevel = n
    if F.active then
        sample(overlay)
        if inCombat() then F.pending = true else apply() end
    end
    refresh()
end

function F.Toggle(keepWindow)
    if F.active then return F.Stop(keepWindow) end
    if inCombat() or not F.ZoneAllowed() then return ns.Notify(ns.L.CINEMA_WORLD) end
    F.Recover()
    if AoEKingDB.cinemaRestore then return ns.Notify(ns.L.CINEMA_RESTORE) end
    overlay = overlay or create()
    local neutral = { 1, 1, 1, 0, 0, 0 }
    for i = 1, N do overlay.current[i] = neutral[i] end
    sample(overlay)
    tick(overlay, 0)
    F.owned = {}
    apply()
    F.active, F.layer = true, overlay
    overlay:Show()
    F.ShowMonitor()
    refresh()
end

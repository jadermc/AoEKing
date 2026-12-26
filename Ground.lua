-- AoE King: GROUND MODE – paints each totem area on the ground, in perspective, on your screen only.
--
-- Why this way (and not with raid markers):
--  * World/target markers belong to the game: fixed size, shared with the group, and
--    PlaceRaidMarker/SetRaidTarget are protected (an addon cannot call them by itself).
--  * The game places the totem's nameplate at the totem's 3D point. With that screen
--    position, the distance to the totem (UnitPosition) and the camera zoom (GetCameraZoom), the addon
--    works out the camera yaw and tilt and projects the ground circle in perspective.
--    The texture (disc + outline) is warped with Texture:SetVertexOffset,
--    in a grid of pieces, to follow the perspective.
--  * It is UI drawing over the world: it lives on YOUR screen; every group member has their own.
--  * Game limits: in dungeons and raids your position and friendly nameplates are protected.
--  * On Forever the game refuses to MEASURE nameplates ("Can't measure restricted regions" from
--    GetCenter). So each area lives in a box that is a CHILD of the totem's nameplate: the game moves
--    it with the totem, no measuring needed. Only the shape comes from the camera model. When a plate
--    can be measured (pcall), it also calibrates the camera.
local ADDON, ns = ...
local G = {}
ns.Ground = G

local MEDIA = "Interface\\AddOns\\" .. ADDON .. "\\Media\\"
local GRID = 4 -- pieces per side (4x4 = 16 textures per area)
local rad, sin, cos, tan, sqrt, abs = math.rad, math.sin, math.cos, math.tan, math.sqrt, math.abs

local layer
local plates = {}      -- [unit] = { kind = "mine"|"other"|"enemy", e, key, radius, icon }
local drawings = {}    -- [area id] = { fillTexture = {16}, outline = {16}, icon, text }
local cam = { yaw = nil, pitch = nil, ok = false } -- current camera estimate
local bound = {}       -- [guid] = element: plates proven to be MY totem (see G.Identify)
local seenAt = {}      -- [unit] = GetTime() when the nameplate appeared
local refused = {}     -- [unit] = true: the game refused to measure this nameplate
G._refused = refused
G.SPAWN_WINDOW = 2.5   -- s: a totem plate that appears this soon after my cast is my totem

G._plates, G._drawings, G._cam, G._bound = plates, drawings, cam, bound

local function isSecret(v) return ns.Tracker.IsSecret(v) end

-- ===== Camera (pure geometry, testable) ====================================
-- World relative to the player: n (north), w (west), z (height), in yards.
-- c = { yaw, pitch, zoom, target (height of the point the camera aims at), f, cx, cy }
-- yaw: where the camera looks (0 = north, counter-clockwise, like GetPlayerFacing).
-- The sines and cosines stay from one call to the next: in a frame every point has the same camera.
local lastYaw, lastPitch, cosYaw, sinYaw, cosPitch, sinPitch
function G.Project(c, n, w, z)
    local yaw, pitch, zoom = c.yaw, c.pitch, c.zoom
    if yaw ~= lastYaw or pitch ~= lastPitch then
        cosYaw, sinYaw, cosPitch, sinPitch = cos(yaw), sin(yaw), cos(pitch), sin(pitch)
        lastYaw, lastPitch = yaw, pitch
    end
    local Fn, Fw = cosYaw, sinYaw                  -- forward
    local Rn, Rw = Fw, -Fn                         -- right
    local cp, sp = cosPitch, sinPitch
    local Cn, Cw, Cz = -zoom * cp * Fn, -zoom * cp * Fw, c.target + zoom * sp
    local vn, vw, vz = n - Cn, w - Cw, z - Cz
    local forward = vn * Fn + vw * Fw
    local xc = vn * Rn + vw * Rw
    local yc = forward * sp + vz * cp
    local zc = forward * cp - vz * sp
    if zc < 0.3 then return nil end
    return c.cx + c.f * xc / zc, c.cy + c.f * yc / zc, zc
end

-- Inverse: screen point (mx, my) -> world point at height z (relative to the player).
function G.Unproject(c, mx, my, z)
    local Fn, Fw = cos(c.yaw), sin(c.yaw)
    local Rn, Rw = sin(c.yaw), -cos(c.yaw)
    local cp, sp = cos(c.pitch), sin(c.pitch)
    local Cn, Cw, Cz = -c.zoom * cp * Fn, -c.zoom * cp * Fw, c.target + c.zoom * sp
    local a, b = (mx - c.cx) / c.f, (my - c.cy) / c.f
    -- ray direction = forward + a*right + b*up
    local dn = cp * Fn + a * Rn + b * sp * Fn
    local dw = cp * Fw + a * Rw + b * sp * Fw
    local dz = -sp + b * cp
    if dz > -1e-3 then return nil end -- the ray does not go down to the ground
    local t = (z - Cz) / dz
    if t <= 0 then return nil end
    return Cn + t * dn, Cw + t * dw
end

-- Finds the camera so that every point { n, w, z, mx, my } lands on its screen spot.
-- Gauss-Newton least squares with a numeric Jacobian. Free parameters: yaw always; pitch unless
-- onlyYaw (totems too close to tell the tilt); zoom when solveZoom (2+ totems spread apart:
-- indoors the camera collides with walls and GetCameraZoom is longer than the real distance).
-- Returns yaw, pitch, rms error in px, zoom.
local LIMITS = { { -math.huge, math.huge }, { rad(3), rad(88) }, { 0.5, 60 } }
local function solveLinear(A, b, n)
    for i = 1, n do
        local best = i
        for r = i + 1, n do if abs(A[r][i]) > abs(A[best][i]) then best = r end end
        if abs(A[best][i]) < 1e-12 then return nil end
        A[i], A[best], b[i], b[best] = A[best], A[i], b[best], b[i]
        for r = i + 1, n do
            local f = A[r][i] / A[i][i]
            for k = i, n do A[r][k] = A[r][k] - f * A[i][k] end
            b[r] = b[r] - f * b[i]
        end
    end
    local x = {}
    for i = n, 1, -1 do
        local v = b[i]
        for k = i + 1, n do v = v - A[i][k] * x[k] end
        x[i] = v / A[i][i]
    end
    return x
end

G.SolveLinear = solveLinear

function G.Solve(c, pts, yaw0, pitch0, onlyYaw, solveZoom)
    local p = { yaw0, pitch0, c.zoom }
    local free = { 1 }
    if not onlyYaw then free[#free + 1] = 2 end
    if solveZoom then free[#free + 1] = 3 end
    local nf = #free
    local h = 1e-4
    local function residuals(q)
        c.yaw, c.pitch, c.zoom = q[1], q[2], q[3]
        local r = {}
        for i, pt in ipairs(pts) do
            local x, y = G.Project(c, pt.n, pt.w, pt.z)
            if not x then return nil end
            r[2 * i - 1], r[2 * i] = x - pt.mx, y - pt.my
        end
        return r
    end
    for _ = 1, 30 do
        local r = residuals(p)
        if not r then return nil end
        local J = {}
        for j, idx in ipairs(free) do
            local q = { p[1], p[2], p[3] }
            local step = idx == 3 and 1e-3 or h
            q[idx] = q[idx] + step
            local rq = residuals(q)
            if not rq then return nil end
            J[j] = {}
            for i = 1, #r do J[j][i] = (rq[i] - r[i]) / step end
        end
        local A, b = {}, {}
        for a = 1, nf do
            A[a], b[a] = {}, 0
            for i = 1, #r do b[a] = b[a] - J[a][i] * r[i] end
            for k = 1, nf do
                local v = 0
                for i = 1, #r do v = v + J[a][i] * J[k][i] end
                A[a][k] = v
            end
        end
        local d = solveLinear(A, b, nf)
        if not d then return nil end
        -- limited step (angles in rad, zoom in yards / 10)
        local m = 0
        for j, idx in ipairs(free) do m = math.max(m, abs(d[j]) / (idx == 3 and 10 or 1)) end
        if m > 0.3 then for j = 1, nf do d[j] = d[j] * 0.3 / m end end
        for j, idx in ipairs(free) do
            p[idx] = math.max(LIMITS[idx][1], math.min(LIMITS[idx][2], p[idx] + d[j]))
        end
        if m < 1e-7 then break end
    end
    local r = residuals(p)
    if not r then return nil end
    local sum = 0
    for i = 1, #r do sum = sum + r[i] * r[i] end
    c.yaw, c.pitch, c.zoom = p[1], p[2], p[3]
    return p[1], p[2], sqrt(sum / #r), p[3]
end

G.NEAR = 2 -- yd: points closer to the camera than this are not used for pieces or outline ends

-- Grid covering the square [-r, r] around (tn, tw), aligned to the camera, projected on screen.
-- Returns a list of cells { ul, ll, ur, lr = {x, y}, u0, u1, v0, v1 } or false (behind the camera).
function G.Grid(c, tn, tw, r, k)
    local Fn, Fw = cos(c.yaw), sin(c.yaw)
    local Rn, Rw = sin(c.yaw), -cos(c.yaw)
    local pts = {}
    for i = 0, k do        -- i: left -> right
        pts[i] = {}
        for j = 0, k do    -- j: near -> far
            local a = -r + 2 * r * i / k
            local b = -r + 2 * r * j / k
            local x, y, zc = G.Project(c, tn + a * Rn + b * Fn, tw + a * Rw + b * Fw, 0)
            -- 0.4.23: a corner almost at the camera projects thousands of pixels away and its piece covers
            -- the screen (the haze in the sky, the player's camera low on his totems): such pieces are left out
            pts[i][j] = (x and zc >= G.NEAR) and { x, y } or false
        end
    end
    local cells = {}
    for i = 0, k - 1 do
        for j = 0, k - 1 do
            local ll, lr, ul, ur = pts[i][j], pts[i + 1][j], pts[i][j + 1], pts[i + 1][j + 1]
            local cell = false
            if ll and lr and ul and ur then
                cell = {
                    ul = { ul[1], ul[2] }, ll = { ll[1], ll[2] }, ur = { ur[1], ur[2] }, lr = { lr[1], lr[2] },
                    u0 = i / k, u1 = (i + 1) / k,
                    v0 = 1 - (j + 1) / k, v1 = 1 - j / k, -- top of the texture = far side
                }
            end
            cells[#cells + 1] = cell
        end
    end
    return cells
end

-- ===== Nameplates ==========================================================
local function baseName(n)
    return (n:gsub("%s+[IVX]+$", "")) -- "Magma Totem II" -> "Magma Totem"
end

local function bool(v)
    if v == nil or isSecret(v) then return nil end
    return v and true or false
end

-- Classifies a nameplate: my totem, another party Shaman's totem or an enemy totem.
-- Which of my totems (element) a totem name belongs to, or nil.
local function myElementByName(name)
    local base = baseName(name)
    for e, reg in pairs(ns.Tracker.active) do
        if not reg.test and reg.name then
            local rb = baseName(reg.name)
            if base == rb or name:find(rb, 1, true) == 1 then return e, reg end
        end
    end
end

local function plateGUID(unit)
    local g = UnitGUID and UnitGUID(unit)
    if g == nil or isSecret(g) then return nil end
    return g
end

-- Is the plate of this GUID on the screen now?
local function plateShown(guid)
    for u in pairs(seenAt) do
        if UnitExists(u) and plateGUID(u) == guid then return true end
    end
    return false
end

local function bind(reg, e, guid, why)
    if guid then
        if reg.guid and reg.guid ~= guid then bound[reg.guid] = nil end
        reg.guid = guid
        bound[guid] = e
    end
    if ns.Recorder then ns.Recorder.Event("bind", e, guid, why) end
end

-- What a nameplate is: "mine" (my totem, proven), "candidate" (a totem named like one of mine,
-- owner not proven: decided by position in G.Update), "other" (someone else's) or "enemy".
-- Proof that a plate is MY totem, in order:
--   1. its GUID was already bound to my totem of that element;
--   2. the game says I own it (UnitIsOwnerOrControllerOfUnit = true);
--   3. it appeared within SPAWN_WINDOW seconds of my cast of that totem, or of Totemic Call.
-- The owner check alone is not trusted: on Forever it may answer false/nil for totems, and in
-- cities other Shamans drop totems with the same name.
function G.Identify(unit)
    plates[unit] = nil
    if not UnitExists(unit) then return end
    local name = UnitName(unit)
    if name == nil or isSecret(name) then return end
    local guid = plateGUID(unit)
    local owner = UnitIsOwnerOrControllerOfUnit and bool(UnitIsOwnerOrControllerOfUnit("player", unit))
    local enemy = UnitCanAttack and bool(UnitCanAttack("player", unit))
    local T = ns.Tracker
    local info
    if guid and bound[guid] then
        local e = bound[guid]
        local reg = T.active[e]
        if reg and reg.guid == guid then
            info = { kind = "mine", e = e, why = "guid" }
        else
            bound[guid] = nil
        end
    end
    if not info and not enemy then
        local e, reg = myElementByName(name)
        if e then
            local appeared = seenAt[unit] or GetTime()
            local moved = reg.moved ~= nil and abs(appeared - reg.moved) <= G.SPAWN_WINDOW
            local fresh = moved or abs(appeared - (reg.created or -1e9)) <= G.SPAWN_WINDOW
            if moved and guid and reg.guid and reg.guid ~= guid and not plateShown(reg.guid) then
                bind(reg, e, guid, "call") -- Totemic Call made a new creature of the same totem
                info = { kind = "mine", e = e, why = "call" }
            elseif reg.guid and guid and reg.guid ~= guid then
                info = nil -- my totem of this element is already bound to another plate
            elseif owner == true then
                bind(reg, e, guid, "owner")
                info = { kind = "mine", e = e, why = "owner" }
            elseif fresh and not reg.guid then
                bind(reg, e, guid, "spawn")
                info = { kind = "mine", e = e, why = "spawn" }
            else
                info = { kind = "candidate", e = e }
            end
        end
    end
    if not info then
        local t = T.TotemByName(name)
        if t then
            t.kind = enemy and "enemy" or "other"
            info = t
        end
    end
    if info then
        info.guid, info.owner = guid, owner
        if info.kind == "candidate" then
            local t = T.TotemByName(name)
            if t then info.radius, info.icon, info.key = t.radius, t.icon, t.key end
        end
    end
    plates[unit] = info
    if info and ns.Recorder then
        ns.Recorder.Event("plate", unit, name, guid, owner, info.kind, info.e)
    end
    return info
end

-- A totem of mine was registered (cast): plates that appeared just before the cast event count.
function G.OnTotemRegistered(element)
    G._consecErrors, G._paused = 0, false
    local reg = ns.Tracker.active[element]
    if reg and reg.guid then bound[reg.guid] = nil; reg.guid = nil end
    for u in pairs(seenAt) do
        if UnitExists(u) then G.Identify(u) else seenAt[u] = nil end
    end
end

-- Debug: what each visible nameplate is (for /aoe plates).
function G.Describe()
    local out = {}
    if not (C_NamePlate and C_NamePlate.GetNamePlates) then return out end
    for _, p in ipairs(C_NamePlate.GetNamePlates() or {}) do
        local u = p.namePlateUnitToken or (p.UnitFrame and p.UnitFrame.unit)
        if u then
            local name = UnitName(u)
            local mine = UnitIsOwnerOrControllerOfUnit and UnitIsOwnerOrControllerOfUnit("player", u)
            local info = plates[u]
            local x, y = p:GetCenter()
            out[#out + 1] = string.format("%s: %s | owner=%s | guid=%s | %s | %s", u,
                isSecret(name) and "<secret>" or tostring(name),
                isSecret(mine) and "<secret>" or tostring(mine),
                plateGUID(u) and "yes" or "no",
                info and (info.kind .. (info.e and (" #" .. info.e) or "") .. (info.why and (" " .. info.why) or "")) or "-",
                (x and not isSecret(x)) and string.format("%.0f,%.0f", x, y) or "?")
        end
    end
    return out
end

function G.RescanAll()
    for u in pairs(plates) do plates[u] = nil end
    for g in pairs(bound) do
        local reg = ns.Tracker.active[bound[g]]
        if not (reg and reg.guid == g) then bound[g] = nil end
    end
    if not (C_NamePlate and C_NamePlate.GetNamePlates) then return end
    for _, p in ipairs(C_NamePlate.GetNamePlates() or {}) do
        local u = p.namePlateUnitToken or (p.UnitFrame and p.UnitFrame.unit)
        if u then G.Identify(u) end
    end
end

function G.OnPlateAdded(unit)
    seenAt[unit] = GetTime()
    G.Identify(unit)
end
function G.OnPlateRemoved(unit)
    plates[unit], seenAt[unit] = nil, nil
    refused[unit] = nil
    -- nameplate frames are reused for other units: take our boxes off this one
    for _, d in pairs(drawings) do
        if d.attachedUnit == unit then G._hideDrawing(d) end
    end
end

-- ===== Nameplate settings (CVars) ==========================================
-- Forever: friendly totem nameplates = nameplateShowFriendlyPlayerTotems, and they need
-- friendly player nameplates (nameplateShowFriends). Without "always show" (nameplateShowAll)
-- nameplates only show in combat. Retail names are kept as a fallback (if they exist).
-- The inset CVars stop the game from pinning nameplates to the top/bottom screen edge: a pinned
-- plate is not at the totem, and anchoring to it makes the area slide with the camera.
local CVARS = {
    nameplateOtherTopInset = "-1",
    nameplateOtherBottomInset = "-1",
    nameplateLargeTopInset = "-1",
    nameplateLargeBottomInset = "-1",
    nameplateShowFriendlyPlayerTotems = "1",
    nameplateShowFriends = "1",
    nameplateShowAll = "1",
    nameplateShowEnemyTotems = "1",
    nameplateShowFriendlyTotems = "1",
}
G.CVARS = CVARS
-- Optional: nameplates at the unit's feet instead of above its head. The totem's plate is then at
-- the area's center, so the camera angle no longer matters for where the area sits.
local AT_BASE = "nameplateOtherAtBase"
G.AT_BASE = AT_BASE

-- These settings belong to the account, not to the character, so the player's own values are kept once for the
-- account (AoEKingDB.savedCVars). They used to be kept per character: a second character then stored the values
-- this addon had set as if they were the player's.
local applied = {} -- what this session set; a different value later is the player's own choice
local function originals()
    local db = AoEKingDB
    if type(db.savedCVars) == "table" then return db.savedCVars end
    local found
    for _, prof in pairs(db.profiles or {}) do
        local old = type(prof) == "table" and type(prof.ground) == "table" and prof.ground.savedCVars
        if type(old) == "table" then
            found = found or {}
            for k, v in pairs(old) do
                -- of two characters, the one that saw something else than our own value saw the player's
                if found[k] == nil or found[k] == (CVARS[k] or "1") then found[k] = v end
            end
            prof.ground.savedCVars = nil
        end
    end
    db.savedCVars = found
    return found
end

-- Circles exist only for the open classes, or for other players' totems when that is turned on.
function G.HasCircles()
    local c = ns.db and ns.db.ground
    if not (c and c.enabled) then return false end
    if c.others or c.enemies then return true end
    local ok, _, class = pcall(UnitClass, "player")
    if not ok or class == nil or ns.Tracker.IsSecret(class) then return true end
    for _, file in ipairs(ns.Config.CLASS_OPEN) do if file == class then return true end end
    return false
end

function G.WantsPlates()
    local c = ns.db.ground
    if not (c.enabled and c.autoPlates) then return false end
    return G.HasCircles()
end

-- keep: at logout the values go back but stay on record, in case the next session ends in a crash.
function G.SetPlateCVars(turnOn, keep)
    if not (GetCVar and SetCVar) or InCombatLockdown() then return false end
    local c, orig = ns.db.ground, originals()
    if turnOn then
        orig = orig or {}
        AoEKingDB.savedCVars = orig
        local targets = {}
        for k, v in pairs(CVARS) do targets[k] = v end
        if c.platesAtBase then targets[AT_BASE] = "1" end
        for k, v in pairs(targets) do
            local current = GetCVar(k)
            if current ~= nil then
                if applied[k] and current ~= v then
                    orig[k] = current -- changed by the player since: left alone until the next login
                else
                    if orig[k] == nil or current ~= v then orig[k] = current end
                    if current ~= v then pcall(SetCVar, k, v) end
                    applied[k] = GetCVar(k) == v or nil
                end
            end
        end
        -- "at the feet" turned off again: give the player's own value back
        if not c.platesAtBase and orig[AT_BASE] ~= nil then
            pcall(SetCVar, AT_BASE, orig[AT_BASE])
            orig[AT_BASE], applied[AT_BASE] = nil, nil
        end
    elseif orig then
        for k, v in pairs(orig) do
            if not applied[k] or GetCVar(k) == (CVARS[k] or "1") then pcall(SetCVar, k, v) end
            applied[k] = nil
        end
        if not keep then AoEKingDB.savedCVars = nil end
    end
    return true
end

-- ===== Drawing =============================================================

local function homeBox(box)
    box:SetParent(layer)
    if box.SetIgnoreParentScale then box:SetIgnoreParentScale(false) end
    if box.SetIgnoreParentAlpha then box:SetIgnoreParentAlpha(false) end
    box:SetScale(1)
    box:ClearAllPoints()
    box:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", 0, 0)
    box:Show()
end

-- The outline is drawn with Line objects of a fixed thickness in screen pixels along the projected
-- circle: thin at any size (a stretched ring texture got thick on big areas, 18:18).
local SEGMENTS = 36 -- 0.4.23: 56 -> 36 (a 500 px circle stays round within ~2 px; 40% fewer calls)
G.OUTLINE_PX = 1.5

-- 0.4.16: no snapping to the screen's pixel grid. By default the game rounds every piece to whole pixels, so a
-- thin line whose true place moves by 0.3 px jumps a full pixel, and back: the shimmer ("as linhas oscilando")
-- in the player's 19:52 video, where the camera was still and the arcs moved only 0.5-1 px.
local function smooth(obj)
    if obj.SetSnapToPixelGrid then pcall(obj.SetSnapToPixelGrid, obj, false) end
    if obj.SetTexelSnappingBias then pcall(obj.SetTexelSnappingBias, obj, 0) end
    return obj
end

-- 0.4.18: the game is only called when a value really changes. Every call that moves a piece makes the
-- game lay the interface out again; 0.4.17 made ~480 of them per area on every frame even with nothing
-- moving (placing a totem used to cause a severe frame rate drop).
local EPS = 0.01 -- px: smaller changes are not sent
local function same(a, b) return a ~= nil and b ~= nil and abs(a - b) < EPS end
local function show(r) if not r._on then r._on = true r:Show() end end
local function hide(r) if r._on ~= false then r._on = false r:Hide() end end
G._show, G._hide = show, hide
G.calls = 0 -- pieces sent to the game (measured by the developer panel)

local function newDrawing(id)
    local d = { fillTexture = {}, outline = {}, lines = {} }
    -- every piece is placed relative to d.box's bottom-left corner: at the screen's bottom-left
    -- (measured mode) or at the nameplate's center (attached mode)
    d.box = CreateFrame("Frame", nil, layer)
    d.box:SetSize(1, 1)
    homeBox(d.box)
    for i = 1, GRID * GRID do
        d.fillTexture[i] = smooth(d.box:CreateTexture(nil, "BACKGROUND", nil, 1))
    end
    if d.box.CreateLine then
        for i = 1, SEGMENTS do d.lines[i] = smooth(d.box:CreateLine(nil, "BORDER")) end
    end
    d.icon = d.box:CreateTexture(nil, "ARTWORK")
    d.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    d.text = d.box:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    drawings[id] = d
    return d
end

-- Back to the screen layer (the nameplate went away or the area is drawn from measurements).
local function showPlateLook(d)
    if d.hiddenLook then
        pcall(d.hiddenLook.SetAlpha, d.hiddenLook, 1)
        d.hiddenLook = nil
    end
end

local function detach(d, keepLook)
    if not keepLook then showPlateLook(d) end
    if not d.attached then return end
    d.attached, d.attachedUnit = nil, nil
    pcall(homeBox, d.box)
end

-- The area's box becomes a child of the nameplate: the game moves it with the totem.
-- 0.4.23: the
-- totem's name and bar are hidden while the area is drawn on its plate, so the plate shows only the circle.
-- The plate frame is the game's; only its look (UnitFrame) is faded, and given back when we let go of it.
local function hidePlateLook(d, plate)
    if not ns.db.ground.hideTotemPlates then showPlateLook(d) return end
    local uf = plate and plate.UnitFrame
    if type(uf) == "table" and uf.SetAlpha and d.hiddenLook ~= uf then
        showPlateLook(d)
        if pcall(uf.SetAlpha, uf, 0) then d.hiddenLook = uf end
    end
end

-- the plate's look hidden without hanging the area on it (nav mode: the area is drawn from the camera)
function G.HidePlateLook(id, plate)
    local d = drawings[id] or newDrawing(id)
    hidePlateLook(d, plate)
end

local function attach(d, plate, unit)
    if d.attached == plate then hidePlateLook(d, plate) return true end
    local ok = pcall(function()
        d.box:SetParent(plate)
        if d.box.SetIgnoreParentScale then d.box:SetIgnoreParentScale(true) end
        if d.box.SetIgnoreParentAlpha then d.box:SetIgnoreParentAlpha(true) end
        d.box:SetScale(UIParent:GetEffectiveScale())
        d.box:ClearAllPoints()
        d.box:SetPoint("BOTTOMLEFT", plate, "CENTER", 0, 0)
        d.box:Show()
    end)
    if ok then
        d.attached, d.attachedUnit = plate, unit
        hidePlateLook(d, plate)
        return true
    end
    d.attached = true -- force detach to run
    detach(d)
    if ns.Recorder then ns.Recorder.Event("attachFailed", unit) end
    return false
end

local function hideLines(d)
    for i = 1, #d.lines do hide(d.lines[i]) end
end

-- d.hidden: every piece is already hidden (with no totem this runs every frame). drawArea clears it.
local function hideDrawing(d)
    if d.hidden and not d.attached and not d.hiddenLook then return end
    for i = 1, #d.fillTexture do hide(d.fillTexture[i]) end
    hideLines(d)
    if d.disc then hide(d.disc) hide(d.ring) end
    hide(d.icon)
    if d.iconFrame then hide(d.iconFrame) end
    hide(d.text)
    d.sig = nil
    detach(d)
    d.hidden = true
end

local function hideAll()
    for _, d in pairs(drawings) do hideDrawing(d) end
end
G._hideAll = function() hideAll() end
G._hideDrawing = function(d) hideDrawing(d) end

-- Puts a texture with its 4 corners at the given screen points (per-vertex warp). Only what changed is
-- sent: the anchor (top-left corner), the texture coordinates and the three other corners.
local function warpQuad(tex, x0, y0, llx, lly, urx, ury, lrx, lry, u0, u1, v0, v1, box)
    local k = tex._k
    if not k then
        k = {}
        tex._k = k
        tex:ClearAllPoints()
        tex:SetSize(1, 1)
        -- vertices: 1 = top-left, 2 = bottom-left, 3 = top-right, 4 = bottom-right
        tex:SetVertexOffset(1, 0, 0)
    end
    if k.box ~= box or not same(k.x0, x0) or not same(k.y0, y0) then
        tex:SetPoint("TOPLEFT", box, "BOTTOMLEFT", x0, y0)
        k.box, k.x0, k.y0 = box, x0, y0
        G.calls = G.calls + 1
    end
    if k.u0 ~= u0 or k.u1 ~= u1 or k.v0 ~= v0 or k.v1 ~= v1 then
        tex:SetTexCoord(u0, u1, v0, v1)
        k.u0, k.u1, k.v0, k.v1 = u0, u1, v0, v1
        G.calls = G.calls + 1
    end
    local ax, ay = llx - x0, lly - (y0 - 1)
    if not same(k.ax, ax) or not same(k.ay, ay) then
        tex:SetVertexOffset(2, ax, ay); k.ax, k.ay = ax, ay; G.calls = G.calls + 1
    end
    local bx, by = urx - (x0 + 1), ury - y0
    if not same(k.bx, bx) or not same(k.by, by) then
        tex:SetVertexOffset(3, bx, by); k.bx, k.by = bx, by; G.calls = G.calls + 1
    end
    local cx, cy = lrx - (x0 + 1), lry - (y0 - 1)
    if not same(k.cx, cx) or not same(k.cy, cy) then
        tex:SetVertexOffset(4, cx, cy); k.cx, k.cy = cx, cy; G.calls = G.calls + 1
    end
    show(tex)
end

local function setColor(tex, r, g, b, a)
    local k = tex._c
    if k and k[1] == r and k[2] == g and k[3] == b and same(k[4], a) then return end
    tex:SetVertexColor(r, g, b, a)
    tex._c = { r, g, b, a }
    G.calls = G.calls + 1
end

-- The fill of one area: the pieces of G.Grid, placed without making tables (G.Grid made ~17 KB per area and frame).
-- Returns how many pieces are in front of the camera (on the screen or beyond its edges).
local cornerX, cornerY = {}, {} -- kept from call to call; x = false: too close to the camera or behind it
local function drawFill(d, c, tn, tw, r, ox, oy, cr, fill, SW, SH)
    local k, side = GRID, GRID + 1
    local Fn, Fw = cos(c.yaw), sin(c.yaw)
    local Rn, Rw = Fw, -Fn
    for i = 0, k do        -- i: left -> right
        for j = 0, k do    -- j: near -> far
            local a = -r + 2 * r * i / k
            local b = -r + 2 * r * j / k
            local x, y, zc = G.Project(c, tn + a * Rn + b * Fn, tw + a * Rw + b * Fw, 0)
            local at = i * side + j + 1
            if x and zc >= G.NEAR then cornerX[at], cornerY[at] = x, y else cornerX[at] = false end
        end
    end
    local BIG = 3 * math.max(SW, SH)
    local n = 0
    for i = 0, k - 1 do
        for j = 0, k - 1 do
            local pf = d.fillTexture[i * k + j + 1]
            local ll = i * side + j + 1
            local ul, lr, ur = ll + 1, ll + side, ll + side + 1
            local llx, lrx, ulx, urx = cornerX[ll], cornerX[lr], cornerX[ul], cornerX[ur]
            local draw = false
            if llx and lrx and ulx and urx then
                local lly, lry, uly, ury = cornerY[ll], cornerY[lr], cornerY[ul], cornerY[ur]
                n = n + 1 -- the area is still there, even when only this piece is off screen
                -- a piece wholly beyond one screen edge is not drawn. The test uses the camera model's screen
                -- (before the shift to the nameplate), so it also works on a plate (0.4.19 skipped plates)
                local minx, maxx = math.min(ulx, llx, urx, lrx), math.max(ulx, llx, urx, lrx)
                local miny, maxy = math.min(uly, lly, ury, lry), math.max(uly, lly, ury, lry)
                if not (maxx < -4 or minx > SW + 4 or maxy < -4 or miny > SH + 4 or maxx - minx > BIG or maxy - miny > BIG) then
                    draw = true
                    if not pf._tex then pf:SetTexture(MEDIA .. "disc") pf._tex = true end
                    -- top of the texture = far side
                    warpQuad(pf, ulx + ox, uly + oy, llx + ox, lly + oy, urx + ox, ury + oy, lrx + ox, lry + oy,
                        i / k, (i + 1) / k, 1 - (j + 1) / k, 1 - j / k, d.box)
                    setColor(pf, cr[1], cr[2], cr[3], fill)
                end
            end
            if not draw then hide(pf) end
        end
    end
    return n
end

function G.Create()
    if layer then return layer end
    layer = CreateFrame("Frame", "AoEKingGround", UIParent)
    layer:SetAllPoints(UIParent)
    layer:SetFrameStrata("BACKGROUND") -- below all of the UI, above the world
    layer:SetFrameLevel(0)
    if layer.EnableMouse then layer:EnableMouse(false) end
    -- every frame: the drawing must move with the camera on the frame it moves (at 30 updates a second
    -- a 100 fps client showed the circle 3-4 frames late: ~27 px at 45 deg/s), and the camera tracker
    -- reads one marker point per frame. Stop after MAX_CONSEC_ERRORS consecutive failures so a patch
    -- mismatch never tanks the client's FPS.
    G.MAX_CONSEC_ERRORS = 5
    G._consecErrors, G._paused = 0, false
    layer:SetScript("OnUpdate", function(_, elapsed)
        if G._paused then return end
        G.elapsed = elapsed
        local t0 = debugprofilestop and debugprofilestop()
        local ok = ns.Safe("ground", G.Update)
        if ok then
            G._consecErrors = 0
        else
            G._consecErrors = (G._consecErrors or 0) + 1
            if G._consecErrors >= G.MAX_CONSEC_ERRORS then
                G._paused = true
                hideAll()
            end
        end
        if t0 and ns.Dev then ns.Dev.Frame(debugprofilestop() - t0) end
    end)
    G.Apply()
    return layer
end

function G.Apply()
    if not layer then return end
    G._consecErrors, G._paused = 0, false
    local c = ns.db.ground
    layer:SetShown(c.enabled and true or false)
    -- off, or not needed: the player's nameplate settings come back. In combat they cannot change; the end of
    -- the fight calls this again.
    G.SetPlateCVars(G.WantsPlates())
    -- nothing updates the layer while it is hidden: the totems' name and bar must come back now
    if not c.enabled then hideAll() end
    -- ground areas off: the player's own pin / tracked quest / marker setting come back
    if not c.enabled and ns.Nav then ns.Nav.Release("groundOff") end
end

G.FOV_FACTOR = 0.6
local function fov()
    local v = GetCVar and tonumber(GetCVar("cameraFov") or "")
    return (v and v > 20 and v < 150) and v or 90
end

-- Base camera (yaw/pitch set later).
function G.BaseCamera()
    local c = ns.db.ground
    local zoom = GetCameraZoom and GetCameraZoom() or 15
    if zoom == nil or isSecret(zoom) then zoom = 15 end
    local width, height = UIParent:GetWidth(), UIParent:GetHeight()
    -- Forever: the vertical field of view is 0.6 x cameraFov (fitted by another Forever addon on the
    -- navigation marker; with 90 that is 54 deg). Using 90 deg made every area about 2x too small.
    local f = (height / 2) / tan(rad(fov() * G.FOV_FACTOR) / 2)
    -- the camera aims above the feet: measured 2.25 yd for a Tauren, learned per character (Track.lua)
    local target = ns.Track and ns.Track.AimHeight() or c.cameraHeight
    return { zoom = math.max(zoom, 0.5), target = target, f = f, cx = width / 2, cy = height / 2 }
end

-- ===== Live camera (Forever: no API gives the camera angle) =====
-- SaveView(n) makes the game write the current camera into the CVars of saved view n:
-- cameraPitch<L>, cameraYaw<L>, cameraDistance<L> with L = A..E for views 1..5 (degrees, yards).
-- Found in the player's config-cache.wtf: SaveView(5) from the 0.4.3 probe wrote cameraPitchE / cameraYawE /
-- cameraDistanceE. (cameraSavedPitch is only written at logout: 0.4.4–0.4.7 read it and it never moved.)
-- Side effect: the chosen camera view slot (default 5) holds the current camera.
local live = { t = -1, pitch = nil, dist = nil, yaw = nil, firstPitch = nil, pitchMoved = false, distMoved = false }
G._live = live
local function viewLetter(n) return string.char(64 + math.max(1, math.min(5, n or 5))) end
G.ViewLetter = viewLetter
function G.LiveCamera()
    local c = ns.db.ground
    -- Saving a view overwrites a player preset. Only an explicit developer recording may do this.
    if not (ns.RecorderModule and ns.RecorderModule.CameraProbeActive()) then return nil end
    if not c.livePitch or not SaveView or not GetCVar then return nil end
    if ns.Probe and ns.Probe.active then return nil end -- view 5 holds the camera to restore
    local now = GetTime()
    if now - live.t < 0.05 then return live.pitch, live.dist, live.yaw end
    live.t = now
    local view = c.liveView or 5
    local ok = pcall(SaveView, view)
    if not ok then live.pitch, live.dist, live.yaw = nil, nil, nil return nil end
    local L = viewLetter(view)
    local p = tonumber(GetCVar("cameraPitch" .. L) or "")
    local d = tonumber(GetCVar("cameraDistance" .. L) or "")
    local y = tonumber(GetCVar("cameraYaw" .. L) or "")
    if p and p > -89.5 and p < 89.5 then
        if live.firstPitch == nil then live.firstPitch = p
        elseif abs(p - live.firstPitch) > 0.05 then live.pitchMoved = true end
        live.pitch = p
    else
        live.pitch = nil
    end
    if d and d > 0.3 and d < 120 then
        if live.dist and abs(d - live.dist) > 0.05 then live.distMoved = true end
        live.dist = d
    end
    live.yaw = y
    return live.pitch, live.dist, live.yaw
end

-- Updates the camera estimate from my totems' nameplates (exposed for the tests).
-- pts = { { n, w, z, mx, my, dist } } relative to the player.
--  * totem 6+ yd away: yaw and tilt; closer: only the yaw (the tilt keeps its last value);
--  * 2+ totems spread 4+ yd apart: the camera distance too (walls shorten it indoors).
-- The result is kept relative to the character's facing, so turning with the keyboard (camera
-- and character turn together) keeps it valid while no nameplate is visible.
G.MAX_RMS = 30 -- px: above this the solution is rejected (totem position too far off)
function G.Calibrate(base, pts)
    local c = ns.db.ground
    local facing = ns.Tracker.Facing() or 0
    local yaw0 = cam.yaw or facing
    local pitch0 = cam.pitch or rad(c.tilt)
    if not c.autoCalibrate then
        base.yaw, base.pitch = facing, rad(c.tilt)
        return false, "manual"
    end
    local far, spread = 0, 0
    for i, p in ipairs(pts) do
        if p.dist > far then far = p.dist end
        for k = i + 1, #pts do
            local q = pts[k]
            spread = math.max(spread, sqrt((p.n - q.n) ^ 2 + (p.w - q.w) ^ 2))
        end
    end
    if cam.zoom and cam.zoomSetting == base.zoom then base.zoom = cam.zoom end
    if far < 1.5 then
        base.yaw, base.pitch = yaw0, pitch0
        return false, "tooClose"
    end
    local onlyYaw = far < 6
    local withZoom = not onlyYaw and #pts >= 2 and spread >= 4
    local zoomSetting = base.zoom
    local z0 = base.zoom
    local y, p, rms, z = G.Solve(base, pts, yaw0, pitch0, onlyYaw, withZoom)
    if not y or rms > G.MAX_RMS then
        base.zoom = z0
        y, p, rms, z = G.Solve(base, pts, facing, pitch0, onlyYaw, withZoom)
    end
    if y and rms <= G.MAX_RMS then
        if cam.yaw and c.smooth then
            local dy = (y - cam.yaw + math.pi) % (2 * math.pi) - math.pi
            y = cam.yaw + dy * 0.7
            p = cam.pitch + (p - cam.pitch) * 0.7
        end
        cam.yaw, cam.pitch, cam.ok, cam.rms = y, p, true, rms
        cam.yawOffset = (y - facing + math.pi) % (2 * math.pi) - math.pi
        cam.time = GetTime()
        if withZoom then cam.zoom, cam.zoomSetting = z, GetCameraZoom and GetCameraZoom() or z end
        base.yaw, base.pitch, base.zoom = y, p, (withZoom and z) or base.zoom
        return true, withZoom and "full" or (onlyYaw and "yaw" or "yawPitch")
    end
    base.yaw, base.pitch, base.zoom = yaw0, pitch0, z0
    return false, "rejected"
end

-- The camera was moved with the mouse (left drag orbits the camera alone; right drag changes
-- the tilt): the last calibration no longer holds once the nameplates are gone.
local function cameraDragged()
    if not IsMouseButtonDown then return false end
    return IsMouseButtonDown("LeftButton") or IsMouseButtonDown("RightButton")
end

-- Without any nameplate of mine: may the last calibration still be used?
function G.HoldValid()
    local c = ns.db.ground
    if not (cam.ok and c.keepWithoutPlate and cam.time) then return false end
    -- a short loss (the marker being moved back to the middle of the view, one bad frame) is
    -- bridged even while the camera is being dragged: falling back would make the area jump
    if (GetTime() - cam.time) <= 0.35 then return true end
    if cam.draggedAt and cam.draggedAt >= cam.time then return false end
    return (GetTime() - cam.time) <= (c.holdSeconds or 10)
end

-- Nameplates pinned to the screen edge (only when the inset CVars could not be turned off).
local function pinned(y, height)
    local bottom = GetCVar and tonumber(GetCVar("nameplateOtherBottomInset") or "")
    local top = GetCVar and tonumber(GetCVar("nameplateOtherTopInset") or "")
    if bottom and bottom > 0 and y <= height * bottom + 2 then return true end
    if top and top > 0 and y >= height * (1 - top) - 2 then return true end
    return false
end
G._pinned = pinned

local function timerText(s)
    if s >= 60 then return string.format("%d:%02d", math.floor(s / 60), math.floor(s % 60)) end
    return tostring(math.floor(s + 0.5))
end

-- How many of the group (you included) are inside the radius around (n, w).
function G.CountInside(n, w, radius, pn, pw, map)
    local inside, total = 0, 1
    if (pn - n) ^ 2 + (pw - w) ^ 2 <= radius * radius then inside = 1 end
    if not (IsInGroup and IsInGroup()) then return inside, total end
    local prefix, max = "party", 4
    if IsInRaid and IsInRaid() then prefix, max = "raid", 40 end
    for i = 1, max do
        local u = prefix .. i
        if UnitExists(u) and not UnitIsUnit(u, "player") then
            total = total + 1
            local un, uw, _, um = UnitPosition(u)
            if un and not isSecret(un) and not isSecret(uw) and um == map then
                if (un - n) ^ 2 + (uw - w) ^ 2 <= radius * radius then inside = inside + 1 end
            end
        end
    end
    return inside, total
end

-- Outline strength for a fill level: Light 2% -> 0.30, Medium 3% -> 0.45, High 4% -> 0.60,
-- Very high 5% -> 0.75.
function G.LineAlpha(opacity)
    return math.max(0.2, math.min(0.8, (opacity or 0.04) * 15))
end

-- How many of my areas overlap each one (itself included), for the fill share.
function G.Shares(active, map)
    local out = {}
    for e, r in pairs(active) do
        if r.n and r.map == map and (r.radius or 0) > 0 then
            local k = 1
            for e2, r2 in pairs(active) do
                if e2 ~= e and r2.n and r2.map == map and (r2.radius or 0) > 0 then
                    local dn, dw = r.n - r2.n, r.w - r2.w
                    if dn * dn + dw * dw < (r.radius + r2.radius) ^ 2 then k = k + 1 end
                end
            end
            out[e] = k
        end
    end
    return out
end

-- 0.4.22: on a nameplate the area is ONE transparent disc and ONE
-- ring, children of the totem's plate. The game carries them with the totem (no marker, no pin, no tremor).
-- Their size comes from the camera model: zoom (GetCameraZoom, real) and facing (real); the tilt is the
-- last measured one or the tilt setting (the game gives no camera tilt without the marker).
-- Returns the ellipse center (relative to the projection origin), width and height in pixels.
local DISC_STEPS = 48 -- 24 missed the extremes of big ellipses by up to 4 px
local discCos, discSin = {}, {}
for k = 1, DISC_STEPS do
    local t = 2 * math.pi * (k - 1) / DISC_STEPS
    discCos[k], discSin[k] = cos(t), sin(t)
end
function G.DiscShape(base, tn, tw, r, z)
    z = z or 0
    local cx, cy, zc = G.Project(base, tn, tw, z)
    if not cx then return nil end
    -- the circle's edge projected point by point: the disc fills the box it makes on screen (the near
    -- half is bigger in perspective, so the box is wider and its middle is nearer than the totem's spot)
    local minx, maxx, miny, maxy, got = 1e9, -1e9, 1e9, -1e9, 0
    for k = 1, DISC_STEPS do
        local x, y, zk = G.Project(base, tn + r * discCos[k], tw + r * discSin[k], z)
        if x and zk >= G.NEAR then
            got = got + 1
            if x < minx then minx = x end
            if x > maxx then maxx = x end
            if y < miny then miny = y end
            if y > maxy then maxy = y end
        end
    end
    if got < DISC_STEPS then
        -- part of the circle is behind the camera (you stand in a big area with the camera low):
        -- keep the visible side and stretch to the bottom of the screen
        if got < 3 then
            local w = 2 * base.f * r / zc
            return cx, cy, w, math.max(w * 0.5, 4)
        end
        miny = math.min(miny, -base.cy)
    end
    return (minx + maxx) / 2, (miny + maxy) / 2, math.max(maxx - minx, 4), math.max(maxy - miny, 4)
end

G.NEUTRAL = { 0.86, 0.86, 0.86 } -- the fill of the stretched plate: a light neutral grey, never the icon
local DISC_EPS = 0.3 -- px: smaller changes cannot be seen and are not sent
local function moved(a, b) return a == nil or b == nil or abs(a - b) >= DISC_EPS end

local function hideDisc(d)
    if d.disc then hide(d.disc) hide(d.ring) end
end

local function drawDisc(d, base, a, ox, oy, cr, fill, line, z)
    local x, y, w, h = G.DiscShape(base, a.n, a.w, a.radius, z)
    if not x then hideDisc(d) return false end
    x, y = x + ox, y + oy
    if not d.disc then
        d.disc = smooth(d.box:CreateTexture(nil, "BACKGROUND", nil, 1))
        d.ring = smooth(d.box:CreateTexture(nil, "BORDER"))
        d.ring:SetTexture(MEDIA .. "ring")
        d.disc:SetTexture(MEDIA .. "disc")
        d.dk = {}
    end
    local k = d.dk
    if k.box ~= d.box or moved(k.x, x) or moved(k.y, y) then
        d.disc:ClearAllPoints()
        d.disc:SetPoint("CENTER", d.box, "BOTTOMLEFT", x, y)
        d.ring:ClearAllPoints()
        d.ring:SetPoint("CENTER", d.box, "BOTTOMLEFT", x, y)
        k.box, k.x, k.y = d.box, x, y
        G.calls = G.calls + 2
    end
    if moved(k.w, w) or moved(k.h, h) then
        d.disc:SetSize(w, h)
        d.ring:SetSize(w, h)
        k.w, k.h = w, h
        G.calls = G.calls + 2
    end
    -- the fill is a neutral color, the same for every totem.
    -- The ring and the icon frame use the element color.
    local nc = G.NEUTRAL
    setColor(d.disc, nc[1], nc[2], nc[3], fill)
    show(d.disc)
    if ns.db.ground.outline then
        setColor(d.ring, cr[1], cr[2], cr[3], math.min(0.9, line))
        show(d.ring)
    else
        hide(d.ring)
    end
    return true
end

-- Draws one area (center relative to the player). ox/oy: fine correction from the nameplate.
local function drawArea(id, base, a, ox, oy, used)
    local c = ns.db.ground
    local d = drawings[id] or newDrawing(id)
    d.hidden = nil
    if a.plate then
        if not attach(d, a.plate, a.unit) then return end
    else
        -- 0.4.28: in nav mode the area is drawn from the camera, and the totem's plate keeps its look hidden
        -- (before, this detach gave the look back every frame right after it was hidden: names and bars
        -- stayed on screen in the live client)
        detach(d, a.lookPlate ~= nil)
        if a.lookPlate then hidePlateLook(d, a.lookPlate) end
    end
    local cr = a.color
    local inside = a.dist <= (a.radius or 0)
    -- the fill is exactly the chosen level; where k of your areas overlap, each one gets a share so
    -- the pile is never stronger than the level (1 - (1 - t)^(1/k) per layer)
    local fill = math.min(1, c.opacity * (cr[4] or 1))
    if (a.share or 1) > 1 then fill = 1 - (1 - fill) ^ (1 / a.share) end
    -- the line follows the level too: faint on Light, clear on Very high; a bit clearer inside
    local line = G.LineAlpha(c.opacity) * (cr[4] or 1) * (inside and 1.2 or 1)
    local n = 0
    if (a.radius or 0) > 0 and a.onPlate then
        -- 0.4.24:
        -- the totem's plate itself, stretched and flattened to the area. 0.4.27: in the ground's plane at
        -- the totem's feet (a.plateZ = 0), placed from the
        -- game's plate point.
        d.sig = nil
        for i = 1, #d.fillTexture do hide(d.fillTexture[i]) end
        hideLines(d)
        local plateFill = math.max(c.opacity or 0, c.plateFill or 0.08) * (cr[4] or 1)
        -- overlapping plates share it, so the pile is never stronger than one (like the fill)
        if (a.share or 1) > 1 then plateFill = 1 - (1 - plateFill) ^ (1 / a.share) end
        if drawDisc(d, base, a, ox, oy, cr, plateFill, math.max(line, 0.75), a.plateZ) then n = 1 end
    elseif (a.radius or 0) > 0 and (d.attached or G._mode == "pin") and c.style == "plate" then
        d.sig = nil
        for i = 1, #d.fillTexture do hide(d.fillTexture[i]) end
        hideLines(d)
        if drawDisc(d, base, a, ox, oy, cr, fill, line) then n = 1 end
    elseif (a.radius or 0) > 0 then
        hideDisc(d)
        -- nothing that shapes the area changed (still camera, parked marker): the pieces stay as they are
        local sig = string.format("%.5f|%.5f|%.4f|%.4f|%.3f|%.3f|%.3f|%.4f|%.4f|%.3f|%.2f|%.2f|%.4f|%.4f|%s|%s|%s|%s|%s|%s",
            base.yaw or 0, base.pitch or 0, base.zoom or 0, base.target or 0, base.f or 0, base.cx or 0, base.cy or 0,
            a.n, a.w, a.radius, ox, oy, fill, line, tostring(cr[1]), tostring(cr[2]), tostring(cr[3]),
            tostring(c.outline), tostring(d.attached), tostring(#d.lines))
        if sig == d.sig then
            n = d.n or 0
        else
            d.sig = sig
            local SW, SH = (UIParent:GetWidth() or 1e5) + 2, (UIParent:GetHeight() or 1e5) + 2
            -- 0.4.23: a fill nobody can see (below 1.5%) is not drawn at all: only the outline is sent
            if fill >= 0.015 then
                n = n + drawFill(d, base, a.n, a.w, a.radius, ox, oy, cr, fill, SW, SH)
            else
                for i = 1, #d.fillTexture do hide(d.fillTexture[i]) end
            end
            if c.outline and #d.lines > 0 then
                -- the outline counts too: with several totems on one spot the fill is too faint to be drawn, and
                -- the whole area went out as soon as its center was behind the camera
                n = n + G.DrawOutline(d, base, a.n, a.w, a.radius, ox, oy, cr, math.min(0.9, line))
            else
                hideLines(d)
            end
            d.n = n
        end
    else
        d.sig = nil
        for i = 1, #d.fillTexture do hide(d.fillTexture[i]) end
        hideLines(d)
        hideDisc(d)
    end
    -- center: icon and text (timer · counter)
    local cx, cy = G.Project(base, a.n, a.w, a.onPlate and a.plateZ or 0)
    if cx then
        cx, cy = cx + ox, cy + oy
        local showIcon = a.icon and (c.centerIcon or (a.radius or 0) <= 0)
        if showIcon then
            if d.iconTex ~= a.icon then
                d.icon:SetTexture(a.icon)
                d.icon:SetSize(22, 22)
                d.icon:SetAlpha(0.95)
                d.iconTex = a.icon
            end
            if d.iconBox ~= d.box or not same(d.iconX, cx) or not same(d.iconY, cy) then
                d.icon:ClearAllPoints()
                d.icon:SetPoint("CENTER", d.box, "BOTTOMLEFT", cx, cy + 6)
                d.iconBox, d.iconX, d.iconY = d.box, cx, cy
                G.calls = G.calls + 1
            end
            show(d.icon)
            -- the icon's frame in the element's color (water blue, earth brown, fire red, air ice white)
            if not d.iconFrame then
                d.iconFrame = d.box:CreateTexture(nil, "ARTWORK", nil, -1)
                d.iconFrame:SetColorTexture(1, 1, 1, 1)
                d.iconFrame:SetPoint("TOPLEFT", d.icon, "TOPLEFT", -2, 2)
                d.iconFrame:SetPoint("BOTTOMRIGHT", d.icon, "BOTTOMRIGHT", 2, -2)
            end
            setColor(d.iconFrame, cr[1], cr[2], cr[3], 1)
            show(d.iconFrame)
        else
            hide(d.icon)
            if d.iconFrame then hide(d.iconFrame) end
        end
        local parts = {}
        if c.timer and a.expires then
            local remaining = a.expires - GetTime()
            if remaining > 0 then parts[#parts + 1] = timerText(remaining) end
        end
        if c.counter and a.count and (a.radius or 0) > 0 then
            local insideCount, total = G.CountInside(a.worldN, a.worldW, a.radius, a.pn, a.pw, a.map)
            if total > 1 then parts[#parts + 1] = insideCount .. "/" .. total end
        end
        if #parts > 0 then
            local txt = table.concat(parts, " · ")
            if d.txt ~= txt then d.text:SetText(txt) d.txt = txt G.calls = G.calls + 1 end
            local ty = cy - (showIcon and 6 or -6)
            if d.textBox ~= d.box or not same(d.textX, cx) or not same(d.textY, ty) then
                d.text:ClearAllPoints()
                d.text:SetPoint("TOP", d.box, "BOTTOMLEFT", cx, ty)
                d.textBox, d.textX, d.textY = d.box, cx, ty
                G.calls = G.calls + 1
            end
            show(d.text)
        else
            hide(d.text)
        end
    else
        hide(d.icon)
        if d.iconFrame then hide(d.iconFrame) end
        hide(d.text)
    end
    if n > 0 or d.icon._on then used[id] = true end
    d.cx, d.cy = cx, cy
end

-- The circle's edge projected point by point and joined with thin lines (fixed pixel thickness).
-- Returns how many of its pieces are in front of the camera (on the screen or beyond its edges).
local edgeCos, edgeSin = {}, {} -- the outline's points never change their angle
for k = 0, SEGMENTS do
    local t = 2 * math.pi * k / SEGMENTS
    edgeCos[k], edgeSin[k] = cos(t), sin(t)
end
function G.DrawOutline(d, c, tn, tw, r, ox, oy, cr, alpha)
    local SW, SH = (UIParent:GetWidth() or 1e5) + 2, (UIParent:GetHeight() or 1e5) + 2
    local scale = 1
    local ok, es = pcall(d.box.GetEffectiveScale, d.box)
    if ok and type(es) == "number" and es > 0 then scale = es end
    local thick = G.OUTLINE_PX / scale
    local px, py, pmx, pmy
    local n, sent = 0, 0
    local box, red, green, blue = d.box, cr[1], cr[2], cr[3]
    for k = 0, SEGMENTS do
        local x, y, zc = G.Project(c, tn + r * edgeCos[k], tw + r * edgeSin[k], 0)
        if x and zc < G.NEAR then x = nil end
        local mx, my = x, y -- the camera model's screen (for the off-screen test, also on a plate)
        if x then x, y = x + ox, y + oy end
        if k > 0 then
            local ln = d.lines[k]
            if px and x then n = n + 1 end
            -- a segment wholly beyond one screen edge is not drawn (big areas are mostly off screen when the
            -- camera is low: 0.4.18 updated ~690 pieces a frame while turning, half of them invisible)
            local off = pmx and mx and ((pmx < -2 and mx < -2) or (pmx > SW and mx > SW)
                or (pmy < -2 and my < -2) or (pmy > SH and my > SH))
            if px and x and not off then
                local L = ln._k
                if not L then L = {} ln._k = L end
                -- "not same(...)" written out: 5 calls less per segment
                local a, b, e, f = L.a, L.b, L.c, L.d
                local new = L.box ~= box
                if new or not (a - px < EPS and px - a < EPS and b - py < EPS and py - b < EPS) then
                    ln:SetStartPoint("BOTTOMLEFT", box, px, py)
                    L.a, L.b = px, py
                    sent = sent + 1
                end
                if new or not (e - x < EPS and x - e < EPS and f - y < EPS and y - f < EPS) then
                    ln:SetEndPoint("BOTTOMLEFT", box, x, y)
                    L.c, L.d = x, y
                    sent = sent + 1
                end
                if new then L.box = box end
                if L.t ~= thick and not same(L.t, thick) then ln:SetThickness(thick) L.t = thick end
                if L.r ~= red or L.g ~= green or L.bl ~= blue or (L.al ~= alpha and not same(L.al, alpha)) then
                    ln:SetColorTexture(red, green, blue, alpha)
                    L.r, L.g, L.bl, L.al = red, green, blue, alpha
                end
                if not ln._on then show(ln) end
            else
                hide(ln)
            end
        end
        px, py = x, y
        pmx, pmy = mx, my
    end
    G.calls = G.calls + sent
    return n
end

-- Screen position of a nameplate, or nil when the game refuses to measure it ("Can't measure
-- restricted regions", the normal case on Forever). A refused plate is not asked again until it
-- is removed and added back.
local function measure(plate, unit, uiScale)
    if refused[unit] then return nil end
    local ok, px, py = pcall(plate.GetCenter, plate)
    if not ok then
        refused[unit] = true
        G._refusedCount = (G._refusedCount or 0) + 1
        if ns.Recorder then ns.Recorder.Event("measureRefused", unit) end
        return nil
    end
    if not px or isSecret(px) or isSecret(py) then return nil end
    local ok2, sc = pcall(plate.GetEffectiveScale, plate)
    if not ok2 or not sc or isSecret(sc) then return nil end
    local k = sc / uiScale
    return px * k, py * k
end

local function onlyTestTotems()
    local any = false
    for _, reg in pairs(ns.Tracker.active) do
        if not reg.test then return false end
        any = true
    end
    return any
end

-- 0.4.23 camera from the held spot, every frame. The spot is on the ground and exact, so (unlike a nameplate,
-- whose height is a guess) it gives the camera even close to you:
--  * 1.5+ yd away: yaw and tilt together (2 numbers from the spot's 2 screen coordinates);
--  * closer: the tilt alone (from its height on screen), the yaw from your facing and the last offset.
-- 0.4.22 kept the last tilt while you stood on your totems: with the camera lowered meanwhile, the circle
-- was drawn as if seen from above and went up into the sky (01:46).
function G.SolvePitch(base, n, w, my, pitch0)
    -- Looking up, the camera goes down to the ground and then slides IN along it (the game never puts it
    -- under the ground): below the tilt where it touches the ground, its distance is aim / sin(-tilt).
    -- Seen in the live client: camera low, looking up, the spot 70 px from any camera at the full zoom.
    local zoom0, target = base.zoom or 15, base.target or 1.8
    local GROUND = 0.3 -- yd: the camera stays this far above the ground
    local touch = -math.asin(math.min(0.95, (target - GROUND) / math.max(zoom0, 1)))
    local lo, hi = rad(-60), rad(89.5)
    local function setCam(p)
        base.pitch = p
        if p < touch then base.zoom = math.max(0.5, math.min(zoom0, (target - GROUND) / math.sin(-p)))
        else base.zoom = zoom0 end
    end
    -- scan, then refine around the best: the spot's height on screen is not monotonic near your feet
    local function miss(p)
        setCam(p)
        local _, y = G.Project(base, n, w, 0)
        return y and abs(y - my) or 1e9
    end
    local best, bestE = pitch0, miss(pitch0)
    local STEPS = 46
    for i = 0, STEPS do
        local p = lo + (hi - lo) * i / STEPS
        local e = miss(p)
        if e < bestE then best, bestE = p, e end
    end
    local a, b = math.max(lo, best - (hi - lo) / STEPS), math.min(hi, best + (hi - lo) / STEPS)
    for _ = 1, 24 do
        local m1, m2 = a + (b - a) / 3, b - (b - a) / 3
        if miss(m1) < miss(m2) then b = m2 else a = m1 end
    end
    local p = (a + b) / 2
    local e = miss(p)
    if e > bestE then p, e = best, bestE end
    setCam(p)
    return p, e
end

-- 0.4.26: the game runs these functions in Lua when you press the camera keys and buttons (all 42 hooked
-- on Forever, none refused). How far the mouse moves while a button is held is NOT readable (the game locks
-- the cursor: 100 px in 4 s of dragging, 09:18), but WHEN the camera can change is: a mouse button
-- held (or just let go), the wheel, the view keys. Without them the tilt cannot change by itself.
G.CamInput = { holds = {}, lastT = -1e9, count = 0 }
local CAM_HOLDS = {
    { "CameraOrSelectOrMoveStart", "CameraOrSelectOrMoveStop", "left" },
    { "TurnOrActionStart", "TurnOrActionStop", "right" },
    { "MoveViewLeftStart", "MoveViewLeftStop", "viewLeft" }, { "MoveViewRightStart", "MoveViewRightStop", "viewRight" },
    { "MoveViewUpStart", "MoveViewUpStop", "viewUp" }, { "MoveViewDownStart", "MoveViewDownStop", "viewDown" },
    { "MoveViewInStart", "MoveViewInStop", "viewIn" }, { "MoveViewOutStart", "MoveViewOutStop", "viewOut" },
}
local CAM_TAPS = { "CameraZoomIn", "CameraZoomOut", "SetView", "ResetView", "FlipCameraYaw", "MouselookStart", "MouselookStop" }
function G.HookCameraInput()
    if G.CamInput.hooked or type(hooksecurefunc) ~= "function" then return end
    local I = G.CamInput
    local function touch() I.lastT, I.count = GetTime(), I.count + 1 end
    for _, h in ipairs(CAM_HOLDS) do
        local key = h[3]
        if type(_G[h[1]]) == "function" then pcall(hooksecurefunc, h[1], function() I.holds[key] = GetTime() touch() end) end
        if type(_G[h[2]]) == "function" then pcall(hooksecurefunc, h[2], function() I.holds[key] = nil touch() end) end
    end
    for _, name in ipairs(CAM_TAPS) do
        if type(_G[name]) == "function" then pcall(hooksecurefunc, name, touch) end
    end
    I.hooked = true
end
-- the camera may be changing because of you: a button or view key held, mouselook, or one just used
-- 0.4.28: a hold whose "Stop" never comes no longer counts forever (the player's mouse wheel runs
-- MoveViewOutStart with no Stop: the camera was "moving" for good). The mouse buttons are asked directly;
-- a view key counts for 1 s, after that the readings themselves tell a moving camera (Track.lua).
local BUTTON = { left = "LeftButton", right = "RightButton" }
function G.CameraInputActive()
    local I = G.CamInput
    if IsMouselooking and IsMouselooking() then return true end
    local now = GetTime()
    for key, t in pairs(I.holds) do
        local b = BUTTON[key]
        local down
        if b and IsMouseButtonDown then
            local ok, v = pcall(IsMouseButtonDown, b)
            down = ok and v
            if ok and not v then I.holds[key] = nil end
        else
            down = type(t) == "number" and now - t < 1.0
        end
        if down then return true end
    end
    return now - I.lastT < 0.3
end

local HOLD_PX = 1.5 -- px: a camera that still puts the spot within this of where the game draws it is kept

local pinMemo = {}
function G.SolvePin(base, pin, facing)
    -- nothing moved (same spot on screen, same facing, zoom and aim): the last answer still holds
    local m = pinMemo
    if m.how and abs(m.mx - pin.mx) < 0.05 and abs(m.my - pin.my) < 0.05 and abs(m.n - pin.n) < 0.01
        and abs(m.w - pin.w) < 0.01 and abs(m.f - facing) < 1e-4 and m.zoom == base.zoom and m.target == base.target then
        base.yaw, base.pitch, base.zoom = m.yaw, m.pitch, m.camZoom
        return m.ok, m.how
    end
    local zoomIn = base.zoom
    local ok, how = G.SolvePinNow(base, pin, facing)
    m.mx, m.my, m.n, m.w, m.f, m.zoom, m.target = pin.mx, pin.my, pin.n, pin.w, facing, zoomIn, base.target
    m.yaw, m.pitch, m.camZoom, m.ok, m.how = base.yaw, base.pitch, base.zoom, ok, how
    return ok, how
end

local function keepCam(base, facing, zoomNow)
    cam.ok, cam.time = true, GetTime()
    cam.yaw, cam.pitch = base.yaw, base.pitch
    cam.yawOffset = (base.yaw - facing + math.pi) % (2 * math.pi) - math.pi
    cam.zoomRead, cam.zoomUsed = zoomNow, base.zoom
end

function G.SolvePinNow(base, pin, facing)
    local c = ns.db.ground
    local zoomNow = base.zoom
    local pt = { n = pin.n, w = pin.w, z = 0, mx = pin.mx, my = pin.my }
    -- 1) the camera we have still puts the spot where the game draws it: nothing changed, keep it
    --    (no new answer from a weak reading: this is what made the circle tremble on top of the pin)
    if cam.ok and cam.pitch and cam.yawOffset and cam.zoomRead == zoomNow then
        base.yaw, base.pitch, base.zoom = facing + cam.yawOffset, cam.pitch, cam.zoomUsed or zoomNow
        local x, y = G.Project(base, pin.n, pin.w, 0)
        if x and abs(x - pin.mx) <= HOLD_PX and abs(y - pin.my) <= HOLD_PX then
            G._pinErr = math.max(abs(x - pin.mx), abs(y - pin.my))
            cam.time = GetTime()
            return true, "held"
        end
        base.zoom = zoomNow
    end
    -- 2) no camera input from you: the tilt cannot have changed. Only the yaw did (you turned, or the camera
    --    swung behind you while walking): solve the yaw alone, with the tilt and distance kept
    if not G.CameraInputActive() and cam.ok and cam.pitch and cam.yawOffset then
        base.pitch = cam.pitch
        base.zoom = (cam.zoomRead == zoomNow and cam.zoomUsed) or zoomNow
        local y, _, rms = G.Solve(base, { pt }, facing + cam.yawOffset, cam.pitch, true, false)
        if y and rms <= HOLD_PX * 2 then
            G._pinErr = rms
            base.yaw, base.pitch = y, cam.pitch
            keepCam(base, facing, zoomNow)
            return true, "yaw"
        end
        base.zoom = zoomNow
    end
    -- 3) you moved the camera (or the yaw alone does not explain the spot): measure everything again
    local ok, how = G.SolvePinFull(base, pin, facing)
    if ok then keepCam(base, facing, zoomNow) end
    return ok, how
end

function G.SolvePinFull(base, pin, facing)
    local c = ns.db.ground
    local yaw0 = facing + ((cam.ok and cam.yawOffset) or 0)
    local pitch0 = cam.pitch or rad(c.tilt)
    if pin.dist >= 1.5 then
        -- the pitch may go below zero here (camera looking up) and up to 89.5 (straight down, the player's drag
        -- 09:20): the usual limits (3..88 deg) are lifted for the pin
        local keepLo, keepHi = LIMITS[2][1], LIMITS[2][2]
        LIMITS[2][1] = -math.asin(math.min(0.9, (base.target or 1.8) / math.max(base.zoom or 15, 1)))
        LIMITS[2][2] = rad(89.5)
        local pts = { { n = pin.n, w = pin.w, z = 0, mx = pin.mx, my = pin.my } }
        local y, p, rms = G.Solve(base, pts, yaw0, pitch0, false, false)
        if (not y or rms > 3) and GetTime() - (G._multiT or -1e9) > 0.25 then
            -- a drag can turn the camera far from where it was (130 deg in the live test): start from
            -- several yaws and tilts and keep the best answer (at most 4 times a second: when the camera
            -- is pressed against the ground no start fits, and this must not run every frame)
            G._multiT = GetTime()
            for k = 0, 7 do
                for _, pp in ipairs({ 15, 45, 75, 88 }) do
                    local y2, p2, r2 = G.Solve(base, pts, facing + k * math.pi / 4, rad(pp), false, false)
                    if y2 and (not rms or r2 < rms) then y, p, rms = y2, p2, r2 end
                    if rms and rms <= 0.5 then break end
                end
                if rms and rms <= 0.5 then break end
            end
        end
        LIMITS[2][1], LIMITS[2][2] = keepLo, keepHi
        G._pinErr = rms
        if y and rms <= 3 then
            cam.yaw, cam.pitch, cam.ok, cam.rms, cam.time = y, p, true, rms, GetTime()
            cam.yawOffset = (y - facing + math.pi) % (2 * math.pi) - math.pi
            base.yaw, base.pitch = y, p
            return true, "yawPitch"
        end
    end
    base.yaw = yaw0
    local p, err = G.SolvePitch(base, pin.n, pin.w, pin.my, pitch0)
    G._pinErr = err
    -- the best tilt is used even when it misses: a stale one (0.4.23 first try) was far worse. A big miss means
    -- the camera is nearer than the zoom (a wall or a hill behind you): the closest tilt is still the best guess
    if err < 1e8 then
        cam.yaw, cam.pitch, cam.ok, cam.time = yaw0, p, true, GetTime()
        base.pitch = p
        return true, err <= 3 and "pitch" or "pitch~"
    end
    base.pitch = pitch0
    return false, "kept"
end

-- A new element must not pull the reference back under the player's feet.
-- Keep the current object until it expires or is recast. Only switch a near-
-- pivot reference if there is already a substantially better one in range.
local reference
function G.PinSpot(map, pn, pw)
    local best, bestScore, held, heldDistance
    for _, reg in pairs(ns.Tracker.active) do
        if not reg.test and reg.map == map and reg.n and reg.w then
            local distance = pn and pw and sqrt((reg.n - pn)^2 + (reg.w - pw)^2) or 0
            -- Favor an observable baseline without choosing a distant offscreen pin.
            local score = math.min(distance, 14) - math.max(0, distance - 20)
            if reg == reference then held, heldDistance = reg, distance end
            if not best or score > bestScore or (score == bestScore and (reg.element or 5) < (best.element or 5)) then
                best, bestScore = reg, score
            end
        end
    end
    if held and ((heldDistance >= 1.5 and heldDistance <= 24) or bestScore < 5) then best = held end
    reference = best
    return best
end

-- 0.4.23 fixed pin: the middle of my totems on this map, held by the game's marker (Nav.Hold).
function G.PinUpdate(base, pn, pw, map, uiScale)
    local N = ns.Nav
    if not (N and N.Available()) or N.probe then return nil end
    local spot = G.PinSpot(map, pn, pw)
    if not spot then
        if N.state.ours or N.state.saved then N.Release("notNeeded") end
        return nil
    end
    return N.Hold(pn, pw, map, spot.n, spot.w, uiScale)
end

local UNREADABLE = { clamped = true, invalid = true, stale = true, lost = true } -- reasons of Camera.lua
-- The recording is only a log: when it fails it stops, and the circles stay.
local function record(...)
    local ok, err = pcall(ns.Recorder.Sample, ...)
    if ok then return end
    ns.Recorder = nil
    ns.Safe("recorder", error, err, 0)
end

local update
function G.Update()
    local ok, err = pcall(update)
    if not ok then
        hideAll() -- never leave areas frozen on the screen
        error(err, 0)
    end
end

update = function()
    if not layer or not layer:IsShown() then return end
    local c, T = ns.db.ground, ns.Tracker
    local pn, pw, map = T.PlayerPosition()
    if not pn then
        hideAll()
        G._mode, cam.ok = "noPosition", false
        if ns.Track and ns.Track.state.placed then ns.Track.Reset() ns.Camera.Reset() end
        -- no position (instances): the marker is no use, and its pin must not stay on the map (0.4.31)
        if ns.Nav and (ns.Nav.state.ours or ns.Nav.state.saved) then ns.Nav.Release("noPosition") end
        if IsInInstance and IsInInstance() and not G._notifiedNoPos and G.HasCircles() then
            G._notifiedNoPos = true
            ns.Notify(ns.L.NO_POSITION_SHORT)
        end
        return
    end
    G._notifiedNoPos = false
    local base = G.BaseCamera()
    local uiScale = UIParent:GetEffectiveScale()
    local height = UIParent:GetHeight()
    if cameraDragged() then cam.draggedAt = GetTime() end

    -- 1) nameplates on screen. Measured ones calibrate the camera; refused ones (Forever) carry
    --    the area as its parent (attached mode).
    local onScreen, otherPlates, candidates, pts = {}, {}, {}, {}
    for unit, info in pairs(plates) do
        local plate = C_NamePlate and C_NamePlate.GetNamePlateForUnit and C_NamePlate.GetNamePlateForUnit(unit)
        if plate and plate:IsShown() then
            local px, py = measure(plate, unit, uiScale)
            local measured = px ~= nil
            local reg = info.e and T.active[info.e]
            local item = { u = unit, info = info, x = px, y = py, plate = plate, measured = measured, reg = reg }
            if measured and pinned(py, height) then
                -- pinned to the screen edge: not at the totem, ignored
            elseif info.kind == "mine" and reg and reg.n and reg.map == map then
                onScreen[info.e] = item
            elseif info.kind == "candidate" and reg and reg.n and reg.map == map then
                candidates[#candidates + 1] = item
            else
                otherPlates[#otherPlates + 1] = item
            end
        end
    end
    -- candidates (named like my totem, owner not proven): the measured one nearest to where my
    -- totem should be on screen; a single candidate is taken as it is.
    if #candidates > 0 then
        local guess = {}
        for k, v in pairs(base) do guess[k] = v end
        local haveCam = false
        if cam.ok and G.HoldValid() then
            guess.yaw, guess.pitch = (T.Facing() or 0) + (cam.yawOffset or 0), cam.pitch
            haveCam = true
        end
        local perElement = {}
        for _, cd in ipairs(candidates) do
            local e = cd.info.e
            perElement[e] = perElement[e] or {}
            table.insert(perElement[e], cd)
        end
        for e, list in pairs(perElement) do
            local reg = T.active[e]
            local pick
            if not onScreen[e] then
                if #list == 1 then
                    pick = list[1]
                elseif haveCam then
                    local ex, ey = G.Project(guess, reg.n - pn, reg.w - pw, c.plateHeight)
                    local best = 1e9
                    if ex then
                        for _, cd in ipairs(list) do
                            if cd.measured then
                                local dd = sqrt((cd.x - ex) ^ 2 + (cd.y - ey) ^ 2)
                                if dd < best then best, pick = dd, cd end
                            end
                        end
                        if best > 160 then pick = nil end
                    end
                end
            end
            for _, cd in ipairs(list) do
                if cd == pick then
                    cd.guessed = true
                    onScreen[e] = cd
                else
                    otherPlates[#otherPlates + 1] = cd
                end
            end
        end
    end
    local attachedOnly = false
    for e, it in pairs(onScreen) do
        it.dist = sqrt((it.reg.n - pn) ^ 2 + (it.reg.w - pw) ^ 2)
        if it.measured then
            pts[#pts + 1] = { n = it.reg.n - pn, w = it.reg.w - pw, z = c.plateHeight, mx = it.x, my = it.y, dist = it.dist }
        else
            attachedOnly = true
        end
    end
    attachedOnly = attachedOnly and #pts == 0

    if ns.RadiusCheck then ns.RadiusCheck.Update(pn, pw, map) end
    -- the game's navigation marker: a world point the game projects for us (Nav.lua)
    local wantNav = false
    local areaPts = {}
    for _, reg in pairs(T.active) do
        if not reg.test and reg.n and reg.w and reg.map == map then
            wantNav = true
            -- my areas' centers: the tracker also puts the marker there now and then, so the camera is
            -- measured (and checked) exactly where it is drawn, not only ahead of the character
            areaPts[#areaPts + 1] = { reg.n - pn, reg.w - pw, reg.radius }
        end
    end
    if ns.Track then ns.Track.areas = areaPts end
    if ns.Dev and ns.Dev.Pos then ns.Dev.Pos(pn, pw) end
    -- several marker points per second give yaw, pitch and the real camera distance (Track.lua)
    local tt0 = ns.Dev and debugprofilestop and debugprofilestop()
    local trk, pin
    local solver = c.navAnchor ~= "off" and c.microPin ~= false and not c.oldTracker and "camera" or "track"
    if solver ~= G._solver then
        -- another way of finding the camera was chosen: it starts from nothing
        if G._solver then ns.Track.Reset() ns.Camera.Reset() end
        G._solver = solver
    end
    if solver == "camera" then
        -- The pin stays a few yards ahead of you in the view and gives the camera (Camera.lua).
        ns.Track.micro = nil
        trk = ns.Camera.Update(base, pn, pw, map, T.Facing() or 0, uiScale, wantNav, G.elapsed)
        local why = not trk and ns.Camera.state.reason
        if why == "starting" and #pts == 0 then
            -- The first frames after a totem: a guess now would jump as soon as the camera is known.
            hideAll()
            G._mode, G._track, G._pin = "starting", nil, nil
            if ns.Recorder then record(base, onScreen, otherPlates, pn, pw) end
            return
        end
        -- my pin is on the map but cannot be read: the last camera says nothing about the one now
        if why and UNREADABLE[why] then cam.ok = false end
    elseif c.navAnchor == "fixed" and c.microPin ~= false then
        -- Start on one fixed totem and keep it as the reference through a turn.
        local spot = G.PinSpot(map, pn, pw)
        if wantNav and spot then
            ns.Track.micro = ns.Track.micro or {}
            ns.Track.micro.n, ns.Track.micro.w = spot.n, spot.w
            trk = ns.Track.Update(base, pn, pw, map, T.Facing() or 0, uiScale, wantNav)
        else
            ns.Track.micro = nil
            trk = ns.Track.Update(base, pn, pw, map, T.Facing() or 0, uiScale, false)
        end
    elseif c.navAnchor == "fixed" then
        ns.Track.micro = nil
        -- the marker never moves around to measure: it stays on my totems (still pin on the minimap)
        if ns.Track and ns.Track.state and (ns.Track.state.placed or ns.Track.state.ok) then ns.Track.Reset() end
        pin = wantNav and G.PinUpdate(base, pn, pw, map, uiScale)
        if not wantNav and ns.Nav and (ns.Nav.state.ours or ns.Nav.state.saved) then ns.Nav.Release("notNeeded") end
    else
        if ns.Track then ns.Track.micro = nil end
        trk = ns.Track and ns.Track.Update(base, pn, pw, map, T.Facing() or 0, uiScale, wantNav)
    end
    if tt0 then ns.Dev.Track(debugprofilestop() - tt0) end
    G._track, G._pin = trk, pin
    if not trk and ns.Track and ns.Track.micro and ns.Track.Reason() == "lost" then
        cam.ok = false
        if #pts == 0 then
            hideAll()
            G._mode = "noAnchor"
            if ns.Recorder then record(base, onScreen, otherPlates, pn, pw) end
            return
        end
    end

    local calibrated, how = false, nil
    if #pts > 0 or trk or pin then G._noAnchorSince = nil end
    local pinOX, pinOY = 0, 0
    if pin then
        -- the camera from that one ground spot (zoom from the game, yaw/tilt solved when the spot is far
        -- enough from you; close to it the last ones are kept, turning with your facing)
        local facing = T.Facing() or 0
        calibrated, how = G.SolvePin(base, pin, facing)
        -- the spot is exact (the game drew it): whatever the shape model says, the areas sit there
        local x, y = G.Project(base, pin.n, pin.w, 0)
        if x then pinOX, pinOY = pin.mx - x, pin.my - y end
        G._mode = "pin"
        G._pinHow = how
    elseif #pts == 0 and trk then
        local facing = T.Facing() or 0
        cam.yaw, cam.pitch, cam.ok, cam.rms, cam.time = trk.yaw, trk.pitch, true, trk.rms, GetTime()
        cam.zoom = trk.dist
        cam.yawOffset = (trk.yaw - facing + math.pi) % (2 * math.pi) - math.pi
        base.yaw, base.pitch, base.zoom, base.target = trk.yaw, trk.pitch, trk.dist, trk.ht
        base.pn, base.pw = trk.pn, trk.pw -- where you are in the picture this frame is drawn on
        calibrated, how = true, "nav"
        G._mode = "nav"
    end
    if G._mode == "pin" and pin then
        -- drawn below from the held spot
    elseif calibrated then
        -- camera solved from the navigation marker
    elseif #pts > 0 then
        calibrated, how = G.Calibrate(base, pts)
        G._mode = calibrated and how or ("plate-" .. tostring(how))
    elseif G.HoldValid() then
        base.yaw, base.pitch = (T.Facing() or 0) + (cam.yawOffset or 0), cam.pitch
        if cam.zoom and cam.zoomSetting == base.zoom then base.zoom = cam.zoom end
        G._mode = attachedOnly and "attached+hold" or "hold"
    elseif attachedOnly then
        -- the game places each area at its nameplate; the model (facing + camera tilt + zoom)
        -- only gives the shape, so the area cannot slide away from the totem
        local lp, ld, ly = G.LiveCamera()
        local facing = T.Facing() or 0
        -- 0.4.9: a saved-view value is used only after it has been seen changing. A stale value
        -- (left from an older session) made the camera 2-3x too far and far totems' circles too small.
        if not live.pitchMoved then lp, ly = nil, nil end
        if not live.distMoved then ld = nil end
        base.yaw = facing
        if ly and c.liveYaw then base.yaw = facing + (c.liveYawSign or 1) * rad(ly) end
        -- a camera looking up from below the horizon cannot show the ground circle: keep it flat-ish
        base.pitch = rad(lp and math.max(lp, 3) or c.tilt)
        if not lp and cam.ok then
            -- 0.4.11: the last REAL camera (from the navigation marker) is a far better guess than the
            -- tilt setting; switching to the setting made the circle change its angle
            base.pitch = cam.pitch
            base.yaw = facing + (cam.yawOffset or 0)
        end
        if ld then base.zoom = math.max(ld, 0.5) end
        G._mode = lp and "attached+live" or (cam.ok and "attached+last" or "attached")
    elseif c.estimate or onlyTestTotems() then
        -- test totems are a preview without real totems: they always use the estimate
        base.yaw, base.pitch = T.Facing() or 0, rad(c.tilt)
        G._mode = "estimate"
    else
        -- no anchor: drawing now would glue the areas to the screen (they would follow the camera)
        hideAll()
        G._mode = "noAnchor"
        local mineActive = false
        for _, reg in pairs(T.active) do if not reg.test and reg.map == map then mineActive = true end end
        if mineActive then
            G._noAnchorSince = G._noAnchorSince or GetTime()
            if not G._warnedNoAnchor and GetTime() - G._noAnchorSince > 3 then
                G._warnedNoAnchor = true
                ns.Notify(ns.L.NO_ANCHOR)
            end
        else
            G._noAnchorSince = nil
        end
        if ns.Recorder then record(base, onScreen, otherPlates, pn, pw) end
        return
    end

    local used = {}
    local now = GetTime()
    local plateZ = c.platesAtBase and 0 or c.plateHeight
    local plateDY = c.plateOffsetPx or 0
    -- the camera is only trusted for world-fixed points when it was measured (or held)
    local cameraTrusted = G._mode ~= "attached" and G._mode ~= "estimate" and G._mode ~= "attached+live"
    local function shapeCamera(tn, tw, z)
        local x, y = G.Project(base, tn, tw, z)
        if x then return base, x, y end
        -- the model puts it behind the camera while the game shows its plate: look toward it
        local b2 = {}
        for k, v in pairs(base) do b2[k] = v end
        b2.yaw = math.atan2(tw, tn)
        x, y = G.Project(b2, tn, tw, z)
        if x then return b2, x, y end
    end
    G._lastBase = base
    -- 2) my totems
    local shares = G.Shares(T.active, map)
    local youN, youW = base.pn or pn, base.pw or pw
    for e, reg in pairs(T.active) do
        if reg.n and reg.map == map then
            local tn, tw = reg.n - youN, reg.w - youW
            local a = {
                n = tn, w = tw, radius = reg.radius or 0, color = T.ColorOf(reg.key, e),
                icon = reg.icon, expires = reg.expires, dist = sqrt(tn * tn + tw * tw),
                count = true, worldN = reg.n, worldW = reg.w, pn = pn, pw = pw, map = map,
                share = shares[e],
            }
            local it = onScreen[e]
            if G._mode == "pin" then
                -- 0.4.23: the camera comes from the held marker spot. On the totem's own plate when the game
                -- shows it (the plate becomes the circle); otherwise placed by the marker spot itself.
                -- 0.4.27 (09:26, on a cliff above his totems: the circles floated at HIS height): the
                -- game does not give heights on Forever (always 0) and puts the marker at the player's height,
                -- so the marker only gives the CAMERA. Where the area is comes from the totem's own plate,
                -- the one thing the game puts AT the totem, and the circle is lowered from it to the totem's
                -- feet: altitude zero, glued to the ground. No plate for that totem -> no circle (never at a
                -- guessed height).
                local b, px, py
                if it and not it.measured then b, px, py = shapeCamera(tn, tw, plateZ) end
                if b then
                    a.plate, a.unit = it.plate, it.u
                    a.onPlate, a.plateZ = c.style ~= "perspective", 0
                    drawArea("e" .. e, b, a, -px, -py - plateDY, used)
                elseif c.pinFallback then
                    drawArea("e" .. e, base, a, pinOX, pinOY, used)
                end
            elseif G._mode == "nav" then
                if it and it.plate and c.hideTotemPlates then a.lookPlate = it.plate end
                -- 0.4.16: with the camera measured from the marker the area is drawn where its ground is.
                -- Hanging it on the totem's nameplate (as before) put it at the plate's height guess
                -- (2.5 yd for every totem; the real one is unknown and cannot be measured on Forever):
                -- an offset that changed with the camera's angle and distance.
                drawArea("e" .. e, base, a, 0, 0, used)
            elseif it and not it.measured then
                local b, px, py = shapeCamera(tn, tw, plateZ)
                if b then
                    a.plate, a.unit = it.plate, it.u
                    drawArea("e" .. e, b, a, -px, -py - plateDY, used)
                end
            elseif it then
                local ox, oy = 0, 0
                local x, y = G.Project(base, tn, tw, c.plateHeight)
                if x then ox, oy = it.x - x, it.y - y end
                drawArea("e" .. e, base, a, ox, oy, used)
            elseif cameraTrusted or reg.test then
                drawArea("e" .. e, base, a, 0, 0, used)
            end
        end
    end
    -- 3) other Shamans' totems (not in raids) and enemy totems
    local inRaid = IsInRaid and IsInRaid()
    for _, o in ipairs(otherPlates) do
        local kind = o.info.kind
        local allowed = (kind == "other" and c.others and not inRaid) or (kind == "enemy" and c.enemies)
        if allowed then
            local a = { radius = o.info.radius or 0, icon = o.info.icon,
                color = kind == "enemy" and c.enemiesColor or c.othersColor }
            if o.measured then
                local tn, tw = G.Unproject(base, o.x, o.y, c.plateHeight)
                if tn then
                    a.n, a.w, a.dist = tn, tw, sqrt(tn * tn + tw * tw)
                    drawArea("u" .. o.u, base, a, 0, 0, used)
                end
            else
                -- where it is is unknown: attached to its plate, shaped as if it stood beside you
                local b, px, py = shapeCamera(0, 0, plateZ)
                if b then
                    a.n, a.w, a.dist, a.plate, a.unit = 0, 0, 1e9, o.plate, o.u
                    drawArea("u" .. o.u, b, a, -px, -py - plateDY, used)
                end
            end
        end
    end

    for id, d in pairs(drawings) do if not used[id] then hideDrawing(d) end end
    G._lastCalibrated = calibrated
    if ns.Recorder then
        if G._mode ~= G._recMode then
            G._recMode = G._mode
            ns.Recorder.Event("mode", G._mode, ns.Nav and ns.Nav.Reason() or "-", GetCameraZoom and GetCameraZoom() or -1)
        end
        record(base, onScreen, otherPlates, pn, pw)
    end
end

-- listen to the camera keys and buttons from the start (post-hooks: nothing you press is changed)
G.HookCameraInput()

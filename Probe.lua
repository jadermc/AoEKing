-- AoE King: CAMERA PROBE (measurement for the developer). "/aoe probe" moves the camera by itself
-- (MoveView*/CameraZoom*/SetView are not protected on Forever) for about 32 seconds while the game's
-- navigation marker is put, frame after frame, on 36 known ground points around the player. Each
-- frame records where the game drew the marker. Offline this gives, from the real client:
--   * how many frames the marker lags after the waypoint moves;
--   * the true camera model (vertical field of view, aim height, marker height) by fitting all points;
--   * the real camera distance when walls or roofs push the camera in (GetCameraZoom does not see it);
--   * how far the addon's own camera was from the truth while it was drawing.
-- The player must stand still and not touch the mouse. Out of combat only. The camera goes back to where
-- it was (saved view 5). Data: AoEKingDB.probes (last 3 runs), written on /reload or logout.
local ADDON, ns = ...
local P = {}
ns.Probe = P

local MAX_ROWS = 7000
local RADII = { 8, 16, 24 }
local DIRS = 12
local points = {}
for _, r in ipairs(RADII) do
    for k = 0, DIRS - 1 do
        local a = 2 * math.pi * k / DIRS
        points[#points + 1] = { r * math.cos(a), r * math.sin(a), r }
    end
end
P.points = points

-- schedule: { from, to, what, arg }  (seconds since start)
--   hold = each point kept N frames (lag), every = a new point every frame
-- Forever (probe 1, 12/12): MoveViewUpStart(0.2) moved the tilt ~60 deg in 0.15 s and MoveViewDown points
-- the camera at the sky, so tilt is changed with short pulses only.
local SCRIPT = {
    { 0, 3, "hold", 6 },
    { 3, 6, "every" },
    { 6, 12, "yawLeft", 0.25 },
    { 12, 12.05, "pitchUp", 0.05 },
    { 12.05, 14, "every" },
    { 14, 14.05, "pitchDown", 0.05 },
    { 14.05, 16, "every" },
    { 16, 17, "zoomOut", 4 },
    { 17, 19, "every" },
    { 19, 20, "zoomIn", 8 },
    { 20, 22, "every" },
    { 22, 23, "zoomOut", 4 },
    { 23, 28, "yawRight", 0.5 },
    { 28, 32, "hold", 6 },
}
P.SCRIPT = SCRIPT
local DURATION = 32

local run, frame, active
P.active = false
function P._frame() return frame end
function P._run() return run end

local now = function() return (GetTimePreciseSec and GetTimePreciseSec()) or GetTime() end

local function isSecret(v) return ns.Tracker.IsSecret(v) end
local function num(v, k)
    if v == nil or isSecret(v) or type(v) ~= "number" then return "" end
    local m = 10 ^ (k or 2)
    return tostring(math.floor(v * m + 0.5) / m)
end

local function stopCamera()
    for _, fn in ipairs({ "MoveViewLeftStop", "MoveViewRightStop", "MoveViewUpStop", "MoveViewDownStop" }) do
        if _G[fn] then pcall(_G[fn]) end
    end
end

local function cvars()
    local out = {}
    for _, k in ipairs({ "cameraFov", "cameraIndirectVisibility", "cameraIndirectOffset", "test_cameraOverShoulder",
        "test_cameraDynamicPitch", "test_cameraHeadMovementStrength", "cameraSmoothStyle", "cameraYawMoveSpeed",
        "cameraPitchMoveSpeed", "cameraZoomSpeed", "cameraDistanceMaxZoomFactor", "cameraCollisionSmoothing" }) do
        out[k] = GetCVar and GetCVar(k) or nil
    end
    return out
end

local function phaseAt(t)
    for i, s in ipairs(SCRIPT) do
        if t >= s[1] and t < s[2] then return i, s end
    end
end

-- camera commands when a phase starts
local function enterPhase(s)
    stopCamera()
    local what, arg = s[3], s[4]
    if what == "yawLeft" and MoveViewLeftStart then MoveViewLeftStart(arg)
    elseif what == "pitchUp" and MoveViewUpStart then MoveViewUpStart(arg)
    elseif what == "pitchDown" and MoveViewDownStart then MoveViewDownStart(arg)
    elseif what == "zoomOut" and CameraZoomOut then CameraZoomOut(arg)
    elseif what == "zoomIn" and CameraZoomIn then CameraZoomIn(arg)
    elseif what == "yawRight" and MoveViewRightStart then MoveViewRightStart(arg)
    end
end

function P.Stop(why)
    if not active then return end
    active, P.active = false, false
    stopCamera()
    if ns.Nav then ns.Nav.probe = false end
    if run then
        run.stopped = why or "done"
        run.rowsCount = #run.rows
        if SetView and run.savedView then pcall(SetView, 5) end
        if ns.Nav and ns.Nav.Release then ns.Nav.Release("probeDone") end
    end
    if frame then frame:SetScript("OnUpdate", nil) end
    ns.Notify(string.format(ns.L.PROBE_DONE, run and #run.rows or 0))
end

local function onUpdate()
    if not active then return end
    ns.Safe("probe", function()
        local t = now() - run.t0
        if InCombatLockdown and InCombatLockdown() then P.Stop("combat") return end
        if t >= DURATION or #run.rows >= MAX_ROWS then P.Stop("done") return end
        local i, s = phaseAt(t)
        if i ~= run.phase then
            run.phase = i
            enterPhase(s)
            run.events[#run.events + 1] = string.format("%s|phase|%d|%s", num(t, 4), i, s[3])
        end
        -- 1) read where the game draws the waypoint set before
        local f = C_Navigation.GetFrame()
        local mx, my, valid, clamped = "", "", "", ""
        if f then
            local ok, x, y = pcall(f.GetCenter, f)
            local ok2, sc = pcall(f.GetEffectiveScale, f)
            if ok and x and not isSecret(x) and ok2 and sc and not isSecret(sc) then
                local k = sc / UIParent:GetEffectiveScale()
                mx, my = num(x * k, 2), num(y * k, 2)
            end
            valid = C_Navigation.HasValidScreenPosition and (C_Navigation.HasValidScreenPosition() and "1" or "0") or ""
            clamped = C_Navigation.WasClampedToScreen and (C_Navigation.WasClampedToScreen() and "1" or "0") or ""
        end
        local pn, pw = ns.Tracker.PlayerPosition()
        local cam = ns.Ground._cam or {}
        -- 2) choose this frame's point
        local idx = run.idx
        if s and s[3] == "hold" then
            run.held = (run.held or 0) + 1
            if run.held >= s[4] then run.held = 0 idx = (idx % #points) + 1 end
        else
            idx = ((idx + 7 - 1) % #points) + 1 -- 7 and 36 share no factor: every point, mixed order
        end
        if idx ~= run.idx then
            local pt = points[idx]
            local placed = ns.Nav.PlaceAt(run.pn, run.pw, pt[1], pt[2])
            if placed then run.idx = idx end
        end
        run.rows[#run.rows + 1] = table.concat({
            num(t, 4), tostring(run.idx), mx, my, valid, clamped,
            num(GetCameraZoom and GetCameraZoom() or nil, 3), num(ns.Tracker.Facing(), 4),
            num(pn and (pn - run.pn), 3), num(pw and (pw - run.pw), 3),
            num(cam.yaw, 4), num(cam.pitch, 4), num(cam.zoom, 3), tostring(ns.Ground._mode or ""),
        }, "|")
    end)
end

function P.Start()
    if active then P.Stop("restart") return end
    local L = ns.L
    if InCombatLockdown and InCombatLockdown() then ns.Notify(L.PROBE_COMBAT) return end
    if not (ns.Nav and ns.Nav.Available()) then ns.Notify(L.PROBE_NO_NAV) return end
    local pn, pw, map = ns.Tracker.PlayerPosition()
    if not pn then ns.Notify(L.TEST_NO_POSITION) return end
    AoEKingDB.probes = AoEKingDB.probes or {}
    while #AoEKingDB.probes >= 3 do table.remove(AoEKingDB.probes, 1) end
    local W, H = UIParent:GetWidth(), UIParent:GetHeight()
    run = {
        started = date and date("%Y-%m-%d %H:%M:%S") or "?", addon = ns.version,
        t0 = now(), pn = pn, pw = pw, map = map, idx = 0, phase = nil,
        ui = { W, H }, uiScale = UIParent:GetEffectiveScale(),
        physical = { GetPhysicalScreenSize and GetPhysicalScreenSize() },
        zoom0 = GetCameraZoom and GetCameraZoom() or nil, facing0 = ns.Tracker.Facing(),
        cvars = cvars(), points = points, script = SCRIPT, rows = {}, events = {},
        columns = "t|idx|mx|my|valid|clamped|zoom|facing|dn|dw|camYaw|camPitch|camZoom|mode",
        zone = GetZoneText and GetZoneText() or nil, subzone = GetSubZoneText and GetSubZoneText() or nil,
        indoors = IsIndoors and IsIndoors() or nil,
    }
    run.savedView = SaveView and pcall(SaveView, 5) or false
    AoEKingDB.probes[#AoEKingDB.probes + 1] = run
    ns.Nav.probe = true
    active, P.active = true, true
    frame = frame or CreateFrame("Frame")
    frame:SetScript("OnUpdate", onUpdate)
    ns.Notify(string.format(L.PROBE_START, DURATION))
end

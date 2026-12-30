-- AoE King - developer tools for the live sessions with the owner (removed for the beta, like Probe.lua).
--   /aoe perf            panel: FPS, AoE King's time per frame, the game's addon profiler, marker and camera
--   /aoe perf marker     marker on/off (to compare the game's speed with and without it)
--   /aoe pin scan        lists minimap pieces that look like the waypoint pin (is it a frame we can hide?)
--   /aoe pin poi         minimap "Points of interest" tracking off / back on (does it hide the pin?)
--   /aoe pin icons <n>   Minimap:SetIconScale(n%) test (all minimap icons; 100 = normal)
--   /aoe pin near <n>    marker points at n% of their distance: close to the character = pin under the arrow
local addonName, ns = ...
local D = {}
ns.Dev = D

local frames = { n = 0, sum = 0, peak = 0, track = 0, trackPeak = 0 }
-- how often the reported player position changes while moving (every frame, or in steps?)
local pos = { frames = 0, changes = 0, maxStep = 0, lastN = nil, lastW = nil }
function D.Pos(n, w)
    -- Forever sometimes answers the speed as a secret value (seen 13/12 01:04: it broke the ground update)
    local sp = GetUnitSpeed and GetUnitSpeed("player")
    if sp == nil or (issecretvalue and issecretvalue(sp)) or (ns.Tracker.IsSecret and ns.Tracker.IsSecret(sp)) then return end
    local moving = sp > 0
    if moving then
        pos.frames = pos.frames + 1
        if pos.lastN and (n ~= pos.lastN or w ~= pos.lastW) then
            pos.changes = pos.changes + 1
            local step = math.sqrt((n - pos.lastN) ^ 2 + (w - pos.lastW) ^ 2)
            if step > pos.maxStep then pos.maxStep = step end
        end
    end
    pos.lastN, pos.lastW = n, w
end
function D.Track(ms)
    frames.track = frames.track + ms
    if ms > frames.trackPeak then frames.trackPeak = ms end
end
function D.Frame(ms)
    frames.n = frames.n + 1
    frames.sum = frames.sum + ms
    if ms > frames.peak then frames.peak = ms end
    if D.trace then pcall(D.TraceFrame, ms) end
end

-- The tracker at work: its state, its counters, its edge check, and whether it is the new one (Camera.lua,
-- since 0.5.0-beta9). Track.lua still does the other marker modes and "/aoe pin old".
local function tracker()
    local C, K = ns.Camera, ns.Track
    if C and ns.Ground and ns.Ground._solver == "camera" then return C.state, C.stats, C.checks, true end
    return K and K.state or {}, K and K.stats or { place = 0, restart = 0 }, K and K.far, false
end

-- 0.4.28 per-frame trace (/aoe pin trace <s>): The area oscillated during camera motion. One row per frame:
-- the drawn camera, the player, the marker's reading and the game's own position of my first area's center
-- and edge as drawn, to see where the shaking comes from. Read from SavedVariables after a /reload.
function D.TraceFrame(ms)
    local K, G, T = ns.Track, ns.Ground, ns.Tracker
    local st, _, far, new = tracker()
    local rows = D.trace.rows
    if GetTime() > D.trace.untilT or #rows >= 2400 then
        D.trace = nil
        print("|cffffd200AoE King dev|r trace done (" .. #rows .. " frames): /reload to save it")
        return
    end
    local pn, pw = T.PlayerPosition()
    local b = G._lastBase
    local cx, cy, ex, ey = -1, -1, -1, -1
    local reg
    for e = 1, 4 do reg = T.active[e] if reg and reg.n then break end end
    if b and reg and pn then
        local x, y = G.Project(b, reg.n - pn, reg.w - pw, 0)
        if x then cx, cy = x, y end
        local x2, y2 = G.Project(b, reg.n - pn + (reg.radius or 20), reg.w - pw, 0)
        if x2 then ex, ey = x2, y2 end
    end
    local r = K and K.lastRow
    local fresh = r and r.t == (st.lastReading or -1) and GetTime() - r.t < 0.05
    if new then
        local f = ns.Camera.frame
        r, fresh = { key = f.visit and "edge" or "pin", mx = f.x, my = f.y, n = f.n, w = f.w }, f.x ~= nil
    end
    local zoom = GetCameraZoom and GetCameraZoom()
    if type(zoom) ~= "number" or (issecretvalue and issecretvalue(zoom)) then zoom = -1 end
    local face = T.Facing() or -1
    rows[#rows + 1] = string.format("%.3f|%s|%s|%.3f|%.5f|%.5f|%.3f|%.3f|%.4f|%.4f|%.3f|%.4f|%.2f|%s|%s|%.2f|%.2f|%.2f|%.2f|%s|%.2f|%.2f|%.3f|%.3f|%.2f",
        GetTime(), tostring(G._mode), tostring(st.how), st.rms or -1, st.yaw or 0, st.pitch or 0, st.dist or -1,
        b and b.target or -1, pn or 0, pw or 0, zoom, face, ms,
        tostring(G.CameraInputActive and G.CameraInputActive()), st.parked and "P" or "-",
        cx, cy, ex, ey,
        fresh and tostring(r.key) or "-", fresh and r.mx or -1, fresh and r.my or -1, fresh and r.n or 0, fresh and r.w or 0,
        (far and far.lastT == GetTime()) and far.last or -1)
end

local panel, text
local last = { t = 0, place = 0, restart = 0, fits = 0, calls = 0 }

local function metric(fn, ...)
    if not (C_AddOnProfiler and C_AddOnProfiler[fn]) then return nil end
    local ok, v = pcall(C_AddOnProfiler[fn], ...)
    if ok and type(v) == "number" then return v end
    return nil
end

local function topAddons()
    if not (C_AddOnProfiler and C_AddOnProfiler.GetTopKAddOnsForMetric and Enum and Enum.AddOnProfilerMetric) then
        return "profiler: n/a"
    end
    local ok, list = pcall(C_AddOnProfiler.GetTopKAddOnsForMetric, Enum.AddOnProfilerMetric.RecentAverageTime, 5)
    if not ok or type(list) ~= "table" then return "profiler: n/a" end
    local out = {}
    for _, item in ipairs(list) do
        local name, value
        if type(item) == "table" then
            for _, v in pairs(item) do
                if type(v) == "string" then name = v elseif type(v) == "number" then value = v end
            end
        end
        if name then out[#out + 1] = string.format("%s %.2f", name, value or 0) end
    end
    return "top: " .. table.concat(out, ", ")
end

local function refresh()
    local now = GetTime()
    local dt = now - last.t
    if dt < 0.5 then return end
    local K = ns.Track
    local st, stats, far, new = tracker()
    local fits = K and K.fitIterations or 0
    local calls = ns.Ground.calls or 0
    local fps = GetFramerate and GetFramerate() or 0
    local lines = {}
    lines[#lines + 1] = string.format("FPS %.0f   frame %.1f ms", fps, fps > 0 and 1000 / fps or 0)
    lines[#lines + 1] = string.format("AoE King %.3f ms/frame (peak %.2f)  camera %.3f (peak %.2f)  pieces %d/s",
        frames.n > 0 and frames.sum / frames.n or 0, frames.peak, frames.n > 0 and frames.track / frames.n or 0,
        frames.trackPeak, (calls - last.calls) / dt)
    local metricId = Enum and Enum.AddOnProfilerMetric and Enum.AddOnProfilerMetric.RecentAverageTime
    if metricId then
        local mine = metric("GetAddOnMetric", addonName, metricId)
        local all = metric("GetOverallMetric", metricId)
        local app = metric("GetApplicationMetric", metricId)
        lines[#lines + 1] = string.format("profiler: AoE King %s   all addons %s   game %s",
            mine and string.format("%.3f", mine) or "-", all and string.format("%.3f", all) or "-",
            app and string.format("%.2f", app) or "-")
        lines[#lines + 1] = topAddons()
    end
    local pin = C_Map and C_Map.HasUserWaypoint and C_Map.HasUserWaypoint()
    lines[#lines + 1] = string.format("marker %.0f moves/s   parked %s   pin set %s   restarts %.1f/s   jumps %.1f/s",
        (stats.place - last.place) / dt, st.parked and "yes" or "no", pin and "yes" or "no",
        ((stats.restart or stats.start) - last.restart) / dt, ((stats.jump or stats.surprise or 0) - (last.jump or 0)) / dt)
    if new then
        local aim, own, key = ns.Camera.AimHeight()
        lines[#lines + 1] = string.format("new tracker: views %d  lead %d  %s %.2f%s%s%s%s", st.bank and #st.bank or 0, ns.Camera.Lead(),
            key, aim, own and "" or " (guess)", ns.Camera.late and "  LATE PIN" or "", st.numb and "  stunned" or "", st.walls and "  wall" or "")
        if far.n > 0 then -- not cleared here: a recording may be counting
            lines[#lines + 1] = string.format("EDGE CHECK: error %.1f px avg, %.1f max, last %.1f  %d checks", far.sum / far.n, far.max, far.last, far.n)
        end
    end
    local fr = not new and K and K.FAR and far
    if fr and not D.log then
        lines[#lines + 1] = string.format("EDGE CHECK (%g yd): error %.1f px avg, %.1f max  %d checks",
            K.FAR, fr.n > 0 and fr.sum / fr.n or 0, fr.max, fr.n)
        fr.n, fr.sum, fr.max = 0, 0, 0
    end
    local ck = K and K.checks
    if ck then
        lines[#lines + 1] = string.format("AREA CHECK: error %.1f px avg, %.1f max  (before the frame's fit %.1f)  %d checks",
            ck.n > 0 and ck.sum / ck.n or 0, ck.max, ck.n > 0 and ck.lagSum / ck.n or 0, ck.n)
        ck.n, ck.sum, ck.max, ck.lagSum = 0, 0, 0, 0
    end
    lines[#lines + 1] = string.format("position: changed in %d of %d moving frames, biggest step %.2f yd",
        pos.changes, pos.frames, pos.maxStep)
    pos.frames, pos.changes, pos.maxStep = 0, 0, 0
    lines[#lines + 1] = string.format("camera %s  %.2f px  dist %.1f  aim %.2f  fits %.1f/frame",
        tostring(st.how or st.reason or "-"), st.rms or 0, st.dist or 0, K and K.AimHeight() or 0,
        frames.n > 0 and (fits - last.fits) / frames.n or 0)
    -- camera tilt candidates without the marker: the character's aim pitch (follows the camera while
    -- the right mouse button turns it?), the zoom and the facing
    local function num(f, ...)
        if not f then return nil end
        local ok, v = pcall(f, ...)
        if ok and type(v) == "number" and not (issecretvalue and issecretvalue(v)) then return v end
        return nil
    end
    local up, zoom, face = num(GetUnitPitch, "player"), num(GetCameraZoom), num(GetPlayerFacing)
    local ml = IsMouselooking and IsMouselooking()
    local G = ns.Ground
    if G and G._mode == "pin" and G._lastBase then
        local pin = G._pin
        lines[#lines + 1] = string.format("PIN: %s  input %s  tilt %.1f°  yaw-facing %.1f°  spot %.1f yd  miss %.1f px",
            tostring(G._pinHow), tostring(G.CameraInputActive and G.CameraInputActive()), math.deg(G._lastBase.pitch or 0),
            math.deg(((G._lastBase.yaw or 0) - (face or 0) + math.pi) % (2 * math.pi) - math.pi),
            pin and pin.dist or -1, G._pinErr or 0)
    end
    lines[#lines + 1] = string.format("PITCH: unit %s   mouselook %s   zoom %s   facing %s",
        up and string.format("%.1f°", math.deg(up)) or "-", tostring(ml), zoom and string.format("%.1f", zoom) or "-",
        face and string.format("%.1f°", math.deg(face)) or "-")
    -- the nameplates' own scale (the game sets it from the distance when the scale CVars allow it)
    if C_NamePlate and C_NamePlate.GetNamePlates then
        local parts = {}
        for _, pl in ipairs(C_NamePlate.GetNamePlates() or {}) do
            local u = pl.namePlateUnitToken
            local nm = u and UnitName(u)
            if type(nm) ~= "string" or (issecretvalue and issecretvalue(nm)) then nm = "?" end
            local okS, sc = pcall(pl.GetScale, pl)
            local okE, es = pcall(pl.GetEffectiveScale, pl)
            local okW, wd = pcall(pl.GetWidth, pl)
            local uf = pl.UnitFrame
            local okU, us = false, nil
            if uf then okU, us = pcall(uf.GetScale, uf) end
            local function f3(ok, v)
                if not ok then return "X" end
                if type(v) ~= "number" or (issecretvalue and issecretvalue(v)) then return "s" end
                return string.format("%.3f", v)
            end
            parts[#parts + 1] = string.format("%s %s/%s/%s/%s", nm:sub(1, 8), f3(okS, sc), f3(okE, es), f3(okU, us), f3(okW, wd))
            if #parts >= 4 then break end
        end
        lines[#lines + 1] = "PLATES (scale/eff/unitframe/width): " .. table.concat(parts, "  ")
        local kinds, total = {}, 0
        for u, info in pairs(ns.Ground._plates or {}) do
            total = total + 1
            local k = (info.kind or "?") .. (info.e and tostring(info.e) or "")
            local g = info.guid
            local gt = g and g:sub(-5) or "nil"
            kinds[#kinds + 1] = u:gsub("nameplate", "") .. "=" .. k .. "/" .. gt .. "/" .. tostring(info.owner)
        end
        table.sort(kinds)
        local shown = 0
        for _, pl in ipairs(C_NamePlate.GetNamePlates() or {}) do shown = shown + 1 end
        lines[#lines + 1] = string.format("PLATE KINDS (%d known, %d plates): %s", total, shown, table.concat(kinds, " "))
    end
    D.InputLines(lines)
    text:SetText(table.concat(lines, "\n"))
    panel:SetHeight((text:GetStringHeight() or (#lines * 17)) + 12)
    last.t, last.place, last.restart, last.fits, last.calls, last.jump = now, stats.place, stats.restart or stats.start, fits, calls,
        stats.jump or stats.surprise or 0
    frames.n, frames.sum, frames.peak, frames.track, frames.trackPeak = 0, 0, 0, 0, 0
end

function D.TogglePanel()
    if not panel then
        panel = CreateFrame("Frame", "AoEKingDevPanel", UIParent)
        panel:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 8, -120)
        panel:SetSize(560, 100)
        panel:SetFrameStrata("TOOLTIP")
        local bg = panel:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(0, 0, 0, 0.75)
        text = panel:CreateFontString(nil, "OVERLAY")
        text:SetFont("Fonts\\ARIALN.TTF", 15, "")
        text:SetPoint("TOPLEFT", 6, -6)
        text:SetJustifyH("LEFT")
        text:SetTextColor(1, 1, 1)
        panel:SetScript("OnUpdate", refresh)
        if C_AddOnProfiler and C_AddOnProfiler.IsEnabled then
            local ok, on = pcall(C_AddOnProfiler.IsEnabled)
            print("|cffffd200AoE King dev|r profiler enabled: " .. tostring(ok and on))
        end
        return
    end
    panel:SetShown(not panel:IsShown())
end

function D.ToggleMarker()
    local g = ns.db.ground
    D.savedAnchor = D.savedAnchor or g.navAnchor
    if g.navAnchor == "off" then
        g.navAnchor = D.savedAnchor ~= "off" and D.savedAnchor or "fixed"
    else
        g.navAnchor = "off"
    end
    print("|cffffd200AoE King dev|r marker: " .. g.navAnchor)
end

-- Minimap pieces whose texture or atlas looks like a waypoint pin.
local function describe(r)
    local tex, atlas
    if r.GetAtlas then local ok, a = pcall(r.GetAtlas, r) if ok then atlas = a end end
    if r.GetTexture then local ok, t = pcall(r.GetTexture, r) if ok then tex = t end end
    return tostring(r.GetName and r:GetName() or "?"), tostring(atlas or ""), tostring(tex or "")
end

function D.PinScan()
    if not Minimap then print("no Minimap") return end
    local found, total = {}, 0
    local function visit(f, depth)
        if depth > 4 then return end
        local regions = { f:GetRegions() }
        for _, r in ipairs(regions) do
            total = total + 1
            local name, atlas, tex = describe(r)
            local key = (name .. atlas .. tex):lower()
            if key:find("waypoint") or key:find("pin") or key:find("supertrack") or key:find("navigation") then
                found[#found + 1] = string.format("%s atlas=%s tex=%s shown=%s", name, atlas, tex,
                    tostring(r.IsShown and r:IsShown()))
            end
        end
        for _, c in ipairs({ f:GetChildren() }) do
            total = total + 1
            local name = tostring(c:GetName())
            if name:lower():find("pin") or name:lower():find("waypoint") then
                found[#found + 1] = string.format("frame %s shown=%s", name, tostring(c:IsShown()))
            end
            visit(c, depth + 1)
        end
    end
    visit(Minimap, 0)
    if MinimapCluster then visit(MinimapCluster, 0) end
    print(string.format("|cffffd200AoE King dev|r minimap pieces %d, pin-like %d", total, #found))
    for i = 1, math.min(#found, 12) do print("  " .. found[i]) end
    ns.db.devPinScan = found
end

function D.PinPOI()
    if not (C_Minimap and C_Minimap.GetNumTrackingTypes and C_Minimap.GetTrackingFilter) then print("no tracking API") return end
    for i = 1, C_Minimap.GetNumTrackingTypes() do
        local ok, f = pcall(C_Minimap.GetTrackingFilter, i)
        local id = ok and type(f) == "table" and (f.filterID or f.trackingType) or (ok and f)
        if id == 8192 then
            local info = C_Minimap.GetTrackingInfo(i)
            local active = type(info) == "table" and info.active
            C_Minimap.SetTracking(i, not active)
            print(string.format("|cffffd200AoE King dev|r tracking '%s' -> %s", type(info) == "table" and tostring(info.name) or "?",
                tostring(not active)))
            return
        end
    end
    print("|cffffd200AoE King dev|r POI tracking type not found")
end

local function pct(s, default)
    s = tonumber(s) or default
    if s > 1 then s = s / 100 end -- whole numbers are percent: "5" = 0.05
    return s
end

function D.PinIcons(s)
    s = pct(s, 1)
    if Minimap and Minimap.SetIconScale then
        Minimap:SetIconScale(s)
        print("|cffffd200AoE King dev|r Minimap:SetIconScale(" .. s .. ")")
    end
end

function D.PinNear(s)
    ns.Track.candidateScale = math.max(0.05, math.min(1, pct(s, 1)))
    print("|cffffd200AoE King dev|r marker points x" .. ns.Track.candidateScale)
end

-- The waypoint placed on the continent map (or another map) instead of the zone's: does the minimap
-- still draw its pin, and does the game still project it on the screen? (/aoe pin kal [up|clear])
function D.PinContinent(arg)
    if arg == "clear" then
        if C_Map.ClearUserWaypoint then C_Map.ClearUserWaypoint() end
        print("|cffffd200AoE King dev|r waypoint cleared")
        return
    end
    local zone = C_Map.GetBestMapForUnit("player")
    local target = zone
    if arg ~= "zone" then
        local info = zone and C_Map.GetMapInfo(zone)
        target = info and info.parentMapID or zone
        if arg == "world" then
            local i2 = target and C_Map.GetMapInfo(target)
            target = i2 and i2.parentMapID or target
        end
    end
    local p = target and C_Map.GetPlayerMapPosition(target, "player")
    if not p then print("|cffffd200AoE King dev|r no position on map " .. tostring(target)) return end
    local x, y = p:GetXY()
    local info = C_Map.GetMapInfo(target)
    local ok, err = pcall(C_Map.SetUserWaypoint, UiMapPoint.CreateFromCoordinates(target, x + 0.0004, y))
    C_SuperTrack.SetSuperTrackedUserWaypoint(true)
    print(string.format("|cffffd200AoE King dev|r waypoint on map %s (%s) set=%s %s", tostring(target),
        tostring(info and info.name), tostring(ok), tostring(err or "")))
    C_Timer.After(0.5, function()
        local f = C_Navigation.GetFrame and C_Navigation.GetFrame()
        local fx, fy
        if f then fx, fy = f:GetCenter() end
        local wp = C_Map.GetUserWaypoint()
        print(string.format("|cffffd200AoE King dev|r nav frame %s,%s dist %s valid %s map %s", tostring(fx and math.floor(fx)),
            tostring(fy and math.floor(fy)), tostring(C_Navigation.GetDistance and C_Navigation.GetDistance()),
            tostring(C_Navigation.HasValidScreenPosition and C_Navigation.HasValidScreenPosition()), tostring(wp and wp.uiMapID)))
    end)
end

-- Other sources of the camera, without the marker (/aoe pin cam): the spectator camera API and the
-- unit position with height. Prints what each returns.
function D.PinCamera()
    local function show(label, fn, ...)
        if not fn then print("|cffffd200AoE King dev|r " .. label .. ": missing") return end
        local r = { pcall(fn, ...) }
        local out = {}
        for i = 2, math.min(#r, 9) do out[#out + 1] = type(r[i]) == "number" and string.format("%.3f", r[i]) or tostring(r[i]) end
        print(string.format("|cffffd200AoE King dev|r %s: ok=%s %s", label, tostring(r[1]), table.concat(out, " ")))
    end
    local C = C_Commentator or {}
    show("Commentator.GetCamera", C.GetCamera)
    show("Commentator.GetCameraPosition", C.GetCameraPosition)
    show("Commentator.GetCameraCollision", C.GetCameraCollision)
    show("UnitPosition(player)", UnitPosition, "player")
    show("GetCameraZoom", GetCameraZoom)
    show("GetCameraFOVDefaults", GetCameraFOVDefaults)
end

local function normalize()
    -- an earlier developer build wrote "auto", which is not one of the values ("always" | "free" | "off")
    if ns.db and ns.db.ground and ns.db.ground.navAnchor == "auto" then ns.db.ground.navAnchor = "always" end
end

-- The waypoint far ahead, beyond the minimap's radius but still on the screen (/aoe pin far <yd>):
-- does the minimap show anything at its edge, and does the game still give its screen position?
function D.PinFar(yd)
    yd = tonumber(yd) or 300
    ns.db.ground.navAnchor = "off"
    local zone = C_Map.GetBestMapForUnit("player")
    local p = zone and C_Map.GetPlayerMapPosition(zone, "player")
    local facing = GetPlayerFacing and GetPlayerFacing() or 0
    local mw, mh = C_Map.GetMapWorldSize(zone)
    if not (p and mw and mw > 0) then print("|cffffd200AoE King dev|r no position") return end
    local x, y = p:GetXY()
    -- facing 0 = north, counter-clockwise (toward west); map x grows east, y grows south
    local dn, dw = math.cos(facing) * yd, math.sin(facing) * yd
    local dx, dy = -dw / mw, -dn / mh
    C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(zone, x + dx, y + dy))
    C_SuperTrack.SetSuperTrackedUserWaypoint(true)
    local radius = C_Minimap.GetViewRadius and C_Minimap.GetViewRadius()
    print(string.format("|cffffd200AoE King dev|r waypoint %d yd ahead, minimap radius %s yd (marker off)", yd, tostring(radius)))
    C_Timer.After(0.5, function()
        local f = C_Navigation.GetFrame and C_Navigation.GetFrame()
        local fx, fy
        if f then fx, fy = f:GetCenter() end
        print(string.format("|cffffd200AoE King dev|r nav frame %s,%s dist %s valid %s clamped %s", tostring(fx and math.floor(fx)),
            tostring(fy and math.floor(fy)), tostring(C_Navigation.GetDistance and C_Navigation.GetDistance()),
            tostring(C_Navigation.HasValidScreenPosition and C_Navigation.HasValidScreenPosition()),
            tostring(C_Navigation.WasClampedToScreen and C_Navigation.WasClampedToScreen())))
    end)
end

-- The camera from saved views (/aoe pin view): AVR (2010) called SaveView(5) and read cameraPitchD /
-- cameraYawD / cameraDistanceD every frame. Prints every suffix so a live one can be spotted.
function D.PinView()
    local okSave = pcall(SaveView, 5)
    local parts = {}
    for _, suf in ipairs({ "A", "B", "C", "D", "E" }) do
        local p, y, d = GetCVar("cameraPitch" .. suf), GetCVar("cameraYaw" .. suf), GetCVar("cameraDistance" .. suf)
        parts[#parts + 1] = string.format("%s:%s/%s/%s", suf, tostring(p and string.format("%.1f", tonumber(p) or -1) or "-"),
            tostring(y and string.format("%.1f", tonumber(y) or -1) or "-"), tostring(d and string.format("%.1f", tonumber(d) or -1) or "-"))
    end
    print(string.format("|cffffd200AoE King dev|r SaveView(5)=%s %s", tostring(okSave), table.concat(parts, " ")))
    print(string.format("|cffffd200AoE King dev|r saved pitch %s dist %s yaw %s  zoom %.1f facing %.2f",
        tostring(GetCVar("cameraSavedPitch")), tostring(GetCVar("cameraSavedDistance")), tostring(GetCVar("cameraSavedYaw")),
        GetCameraZoom and GetCameraZoom() or -1, GetPlayerFacing and GetPlayerFacing() or -1))
end

-- Option A test (/aoe hud): the radar made into a heads-up display around the character: big, no
-- background, no legend, centered where the character stands; the ground drawing is hidden meanwhile.
-- Run again to put everything back.
function D.Hud(rest)
    local db = ns.db
    if D.hudSaved then
        for k, v in pairs(D.hudSaved) do db[k] = v end
        db.ground.enabled = D.hudGround
        D.hudSaved = nil
        print("|cffffd200AoE King dev|r HUD off (radar and ground as before)")
    else
        D.hudSaved = { enabled = db.enabled, size = db.size, range = db.range,
            legend = db.legend, pos = db.pos, onlyWithTotem = db.onlyWithTotem }
        D.hudGround = db.ground.enabled
        local size = tonumber(rest) or 560
        db.enabled, db.size, db.range, db.legend = true, size, 32, false
        db.pos = { point = "CENTER", relPoint = "CENTER", x = 0, y = -40 }
        db.ground.enabled = false
        print("|cffffd200AoE King dev|r HUD on (" .. size .. " px, 32 yd to the edge); ground drawing hidden")
    end
    if ns.Ground and ns.Ground.Apply then ns.Ground.Apply() end
    ns.Radar.Create()
    ns.Radar.ApplyConfig()
end

-- ===== Input lab =====
-- Which of the game's movement/camera functions run in Lua when the player presses the keys/buttons
-- (post-hooks: nothing is blocked or changed), whether the mouse buttons can be read, and whether the
-- cursor position still moves while the camera is dragged.
D.input = { counts = {}, last = nil, lastT = 0, hooked = {} }
local HOOKS = {
    "CameraOrSelectOrMoveStart", "CameraOrSelectOrMoveStop", "TurnOrActionStart", "TurnOrActionStop",
    "MouselookStart", "MouselookStop", "CameraZoomIn", "CameraZoomOut",
    "MoveViewLeftStart", "MoveViewLeftStop", "MoveViewRightStart", "MoveViewRightStop",
    "MoveViewUpStart", "MoveViewUpStop", "MoveViewDownStart", "MoveViewDownStop",
    "MoveViewInStart", "MoveViewInStop", "MoveViewOutStart", "MoveViewOutStop",
    "TurnLeftStart", "TurnLeftStop", "TurnRightStart", "TurnRightStop",
    "MoveForwardStart", "MoveForwardStop", "MoveBackwardStart", "MoveBackwardStop",
    "StrafeLeftStart", "StrafeLeftStop", "StrafeRightStart", "StrafeRightStop",
    "ToggleAutoRun", "StartAutoRun", "StopAutoRun", "JumpOrAscendStart", "PitchUpStart", "PitchDownStart",
    "SetView", "ResetView", "SaveView", "FlipCameraYaw", "CameraZoomIn",
}
function D.InputInit()
    local I = D.input
    for _, name in ipairs(HOOKS) do
        if not I.hooked[name] and type(_G[name]) == "function" then
            local ok = pcall(hooksecurefunc, name, function(...)
                I.counts[name] = (I.counts[name] or 0) + 1
                I.last, I.lastT = name, GetTime()
                local arg = ...
                I.lastArg = arg
            end)
            I.hooked[name] = ok and "hooked" or "refused"
        elseif type(_G[name]) ~= "function" then
            I.hooked[name] = I.hooked[name] or "missing"
        end
    end
    -- the cursor while a mouse button is held (does it still move?)
    I.cx, I.cy, I.travel, I.dragTravel = nil, nil, 0, 0
end

function D.InputFrame()
    local I = D.input
    local x, y = GetCursorPosition()
    local L = IsMouseButtonDown and IsMouseButtonDown("LeftButton")
    local R = IsMouseButtonDown and IsMouseButtonDown("RightButton")
    if type(x) == "number" and not (issecretvalue and issecretvalue(x)) then
        if I.cx then
            local d = math.abs(x - I.cx) + math.abs(y - I.cy)
            I.travel = I.travel + d
            if L or R or (IsMouselooking and IsMouselooking()) then I.dragTravel = I.dragTravel + d end
        end
        I.cx, I.cy = x, y
    end
    I.L, I.R = L, R
    -- GetCursorDelta (found by /aoe pin api, 10:40): how far the mouse moved, also while the cursor is locked?
    if GetCursorDelta then
        local ok, ddx, ddy = pcall(GetCursorDelta)
        if ok and type(ddx) == "number" and not (issecretvalue and issecretvalue(ddx)) then
            local m = math.abs(ddx) + math.abs(ddy or 0)
            I.delta = (I.delta or 0) + m
            if L or R or (IsMouselooking and IsMouselooking()) then
                I.dragDelta = (I.dragDelta or 0) + m
                I.dragDX, I.dragDY = (I.dragDX or 0) + ddx, (I.dragDY or 0) + (ddy or 0)
            end
            I.deltaFrames = (I.deltaFrames or 0) + ((m > 0) and 1 or 0)
        elseif not ok or (issecretvalue and issecretvalue(ddx)) then
            I.deltaState = ok and "secret" or "error"
        end
    end
end

function D.InputLines(lines)
    local I = D.input
    local hooked, refused, missing = 0, 0, 0
    for _, v in pairs(I.hooked) do
        if v == "hooked" then hooked = hooked + 1 elseif v == "refused" then refused = refused + 1 else missing = missing + 1 end
    end
    lines[#lines + 1] = string.format("INPUT: hooks %d ok / %d refused / %d missing   L %s  R %s  look %s   cursor %s,%s  travel %d  while dragging %d",
        hooked, refused, missing, tostring(I.L), tostring(I.R), tostring(IsMouselooking and IsMouselooking()),
        I.cx and string.format("%.0f", I.cx) or "-", I.cy and string.format("%.0f", I.cy) or "-", I.travel or 0, I.dragTravel or 0)
    local seen = {}
    for name, n in pairs(I.counts) do seen[#seen + 1] = name:gsub("Start", "+"):gsub("Stop", "-") .. "=" .. n end
    table.sort(seen)
    lines[#lines + 1] = "CALLED: " .. (#seen > 0 and table.concat(seen, " ") or "nothing yet") ..
        (I.last and string.format("   last %s(%s) %.1fs ago", I.last, tostring(I.lastArg), GetTime() - I.lastT) or "")
end

function D.Command(rest)
    normalize()
    local a, b = (rest or ""):match("^(%S*)%s*(.-)$")
    a = (a or ""):lower()
    if a == "marker" then return D.ToggleMarker() end
    return D.TogglePanel()
end

function D.PinCommand(rest)
    normalize()
    local a, b = (rest or ""):match("^(%S*)%s*(.-)$")
    a = (a or ""):lower()
    if a == "poi" then return D.PinPOI() end
    if a == "icons" then return D.PinIcons(b) end
    if a == "near" then return D.PinNear(b) end
    if a == "kal" then return D.PinContinent((b or ""):lower()) end
    if a == "cam" then return D.PinCamera() end
    if a == "threat" then
        -- 0.4.30: what Forever lets the cleansing-totem warning read, right here and now
        local function sec(v) return issecretvalue and issecretvalue(v) end
        local auras, secretAuras, kinds = 0, 0, {}
        for i = 1, 40 do
            local ok, au = pcall(C_UnitAuras.GetAuraDataByIndex, "player", i, "HARMFUL")
            if not ok or au == nil then break end
            if sec(au) or sec(au.dispelName) then secretAuras = secretAuras + 1
            else auras = auras + 1 if au.dispelName then kinds[#kinds + 1] = tostring(au.dispelName) end end
        end
        local loc = "-"
        if C_LossOfControl and C_LossOfControl.GetActiveLossOfControlDataCount then
            local ok, n = pcall(C_LossOfControl.GetActiveLossOfControlDataCount)
            loc = ok and (sec(n) and "secret" or tostring(n)) or "error"
        end
        local plates, names, hidden = 0, 0, 0
        for i = 1, 40 do
            local u = "nameplate" .. i
            if UnitExists(u) then
                plates = plates + 1
                local n = UnitName(u)
                if n == nil or sec(n) then hidden = hidden + 1 else names = names + 1 end
            end
        end
        local tn = UnitExists("target") and UnitName("target")
        local inst = { pcall(GetInstanceInfo) }
        print(string.format("|cffffd200AoE threat|r debuffs readable %d (secret %d) types %s | loss of control %s | combat %s",
            auras, secretAuras, table.concat(kinds, ","), loc, tostring(InCombatLockdown())))
        print(string.format("|cffffd200AoE threat|r plates %d names %d hidden %d | target %s | instance %s %s | learned %d",
            plates, names, hidden, tn == nil and "-" or (sec(tn) and "secret" or tn),
            inst[1] and (sec(inst[2]) and "secret" or tostring(inst[2])) or "error", inst[1] and tostring(inst[3]) or "",
            (function() local c = 0 for _ in pairs(AoEKingDB.threats or {}) do c = c + 1 end return c end)()))
        ns.db.devThreat = ns.db.devThreat or {}
        table.insert(ns.db.devThreat, string.format("%s auras %d/%d types %s loc %s plates %d/%d/%d target %s inst %s combat %s",
            date and date("%H:%M:%S") or "", auras, secretAuras, table.concat(kinds, ","), loc, plates, names, hidden,
            tn == nil and "-" or (sec(tn) and "secret" or tn), inst[1] and (sec(inst[2]) and "secret" or tostring(inst[2])) or "error",
            tostring(InCombatLockdown())))
        return
    end
    if a == "why" then
        -- 0.4.28: why nothing is drawn (the live client: nothing for the first ~30 s after a reload)
        local G, K, N, T = ns.Ground, ns.Track, ns.Nav, ns.Tracker
        local g = ns.db.ground
        local na = 0
        for _ in pairs(T.active) do na = na + 1 end
        local np = 0
        for _ in pairs(G._plates or {}) do np = np + 1 end
        local pn, pw, map = T.PlayerPosition()
        local spot = pn and G.PinSpot and G.PinSpot(map)
        print(string.format("|cffffd200AoE why|r mode %s  active %d  plates %d  layer %s/%s  enabled %s  anchor %s micro %s",
            tostring(G._mode), na, np, tostring(AoEKingGround and AoEKingGround:IsShown()), tostring(AoEKingGround and AoEKingGround:IsVisible()),
            tostring(g.enabled), tostring(g.navAnchor), tostring(g.microPin)))
        print(string.format("|cffffd200AoE why|r pos %s map %s  spot %s  nav %s avail %s probe %s  track %s/%s  micro %s",
            tostring(pn and math.floor(pn)), tostring(map), tostring(spot and spot.n and math.floor(spot.n)),
            tostring(N and N.Reason and N.Reason()), tostring(N and N.Available and N.Available()), tostring(N and N.probe),
            tostring(K and K.state and K.state.how), tostring(K and K.state and K.state.reason), tostring(K and K.micro and "set")))
        local st, stats, _, new = tracker()
        print(string.format("|cffffd200AoE why|r tracker %s  %s/%s  starts %s surprises %s  views %s", new and "new" or "old",
            tostring(st.how), tostring(st.reason), tostring(stats.start or stats.restart), tostring(stats.surprise or stats.jump),
            tostring(st.bank and #st.bank)))
        for e, reg in pairs(T.active) do
            print(string.format("|cffffd200AoE why|r  e%s map %s n %s test %s", tostring(e), tostring(reg.map), tostring(reg.n and math.floor(reg.n)), tostring(reg.test)))
        end
        return
    end
    if a == "far" then return D.PinFar(b) end
    if a == "view" then return D.PinView() end
    if a == "api" then
        -- /aoe pin api: every function the game gives addons on this client, the camera/screen/world related
        -- ones called (getters only, no arguments, protected), all saved to SavedVariables (devAPI)
        local KEY = { "camera", "view", "zoom", "pitch", "yaw", "project", "screen", "world", "cursor", "navigat",
            "waypoint", "position", "ground", "terrain", "height", "depth", "ray", "pick", "frustum", "matrix", "fov",
            "angle", "facing", "orient", "transform", "viewport", "scene", "actor", "decal", "marker", "highlight",
            "circle", "reticle", "targeting", "spot", "distance", "range", "coord", "location", "point", "pixel",
            "ui3d", "model", "look", "follow", "collision", "elevation", "altitude", "vector", "aim" }
        local VERB_OK = { "^Get", "^Is", "^Has", "^Can", "^Was", "^Should", "^Does" }
        local function wanted(name)
            local l = name:lower()
            for _, k in ipairs(KEY) do if l:find(k, 1, true) then return true end end
            return false
        end
        local function getter(fn)
            for _, v in ipairs(VERB_OK) do if fn:find(v) then return true end end
            return false
        end
        local function show(v)
            if issecretvalue and issecretvalue(v) then return "SECRET" end
            local t = type(v)
            if t == "number" then return string.format("%.4g", v) end
            if t == "string" then return '"' .. v:sub(1, 40) .. '"' end
            if t == "table" then
                local n, parts = 0, {}
                for k2, v2 in pairs(v) do
                    n = n + 1
                    if n <= 6 then parts[#parts + 1] = tostring(k2) .. "=" .. ((issecretvalue and issecretvalue(v2)) and "S" or tostring(v2)) end
                end
                return "{" .. table.concat(parts, ",") .. (n > 6 and ",..." or "") .. "}"
            end
            return tostring(v)
        end
        -- 1) collect first (calling a function while walking _G can add globals and break the walk)
        local list, total = {}, 0
        local namespaces = {}
        for k, v in pairs(_G) do
            if type(k) == "string" then
                if type(v) == "function" then
                    total = total + 1
                    list[#list + 1] = { k, v, k }
                elseif type(v) == "table" and k:find("^C_") then
                    namespaces[#namespaces + 1] = k
                end
            end
        end
        for _, ns2 in ipairs(namespaces) do
            local t = _G[ns2]
            for k2, v2 in pairs(t) do
                if type(k2) == "string" and type(v2) == "function" then
                    total = total + 1
                    list[#list + 1] = { ns2 .. "." .. k2, v2, k2 }
                end
            end
        end
        local result = { total = total, namespaces = #namespaces, hits = {}, called = {}, build = select(4, GetBuildInfo()) }
        ns.db.devAPI = result -- saved even if a call below breaks
        -- 2) the related ones; getters called with no arguments, each protected
        for _, item in ipairs(list) do
            local full, fn, short = item[1], item[2], item[3]
            if wanted(full) then
                result.hits[#result.hits + 1] = full
                if getter(short) then
                    local res = { pcall(fn) }
                    local ok = table.remove(res, 1)
                    local outv = {}
                    for i = 1, math.min(#res, 6) do outv[#outv + 1] = show(res[i]) end
                    result.called[#result.called + 1] = full .. " -> " .. (ok and ("[" .. table.concat(outv, ", ") .. "]")
                        or ("error: " .. tostring(res[1]):sub(1, 70)))
                end
            end
        end
        table.sort(result.hits)
        table.sort(result.called)
        print(string.format("|cffffd200AoE King dev|r API: %d functions (%d C_ groups), %d related, %d getters called (reload to write)",
            total, #namespaces, #result.hits, #result.called))
        return
    end
    if a == "self" then
        -- /aoe pin self: is the player's OWN nameplate (personal resource display) measurable? With it and the
        -- pin there would be two exact points every frame. Turns nameplateShowSelf on for the test and back.
        local out = {}
        local before = GetCVar("nameplateShowSelf")
        pcall(SetCVar, "nameplateShowSelf", "1")
        C_Timer.After(0.6, function()
            local pl = C_NamePlate.GetNamePlateForUnit("player")
            out[#out + 1] = "nameplateShowSelf " .. tostring(before) .. " -> 1; plate for player: " .. tostring(pl)
            if pl then
                for _, m in ipairs({ "GetCenter", "GetLeft", "GetBottom", "IsAnchoringRestricted", "IsForbidden", "IsVisible" }) do
                    local res = { pcall(pl[m], pl) }
                    local parts = {}
                    for i = 1, #res do parts[#parts + 1] = tostring(res[i]):sub(1, 90) end
                    out[#out + 1] = "player plate:" .. m .. " -> " .. table.concat(parts, ", ")
                end
            end
            local prd = _G.PersonalResourceDisplayFrame
            out[#out + 1] = "PersonalResourceDisplayFrame: " .. tostring(prd)
            if prd then
                for _, m in ipairs({ "GetCenter", "IsAnchoringRestricted", "IsVisible", "GetNumPoints" }) do
                    local res = { pcall(prd[m], prd) }
                    local parts = {}
                    for i = 1, #res do parts[#parts + 1] = tostring(res[i]):sub(1, 90) end
                    out[#out + 1] = "PRD:" .. m .. " -> " .. table.concat(parts, ", ")
                end
                local okp, p1, rel, p2, x, y = pcall(prd.GetPoint, prd, 1)
                out[#out + 1] = "PRD:GetPoint(1) -> " .. tostring(okp) .. " " .. tostring(p1) .. " " .. tostring(rel and (rel.GetName and rel:GetName() or rel)) .. " " .. tostring(p2) .. " " .. tostring(x) .. " " .. tostring(y)
            end
            pcall(SetCVar, "nameplateShowSelf", before or "0")
            out[#out + 1] = "nameplateShowSelf back to " .. tostring(GetCVar("nameplateShowSelf"))
            ns.db.devSelf = out
            for _, l in ipairs(out) do print("|cffffd200AoE|r " .. l) end
        end)
        return
    end
    if a == "size" then
        -- /aoe pin size: a frame of ours stretched from a nameplate's center to the screen's top right corner.
        -- Its size would tell where the plate is: GetSize/GetWidth, and the OnSizeChanged callback.
        local out = {}
        local function ser(v)
            if issecretvalue and issecretvalue(v) then return "SECRET" end
            if type(v) == "number" then return string.format("%.4g", v) end
            return tostring(v)
        end
        local pl
        for i = 1, 40 do
            pl = C_NamePlate.GetNamePlateForUnit("nameplate" .. i)
            if pl then break end
        end
        if not pl then print("|cffffd200AoE King dev|r no nameplate on screen") return end
        D.sizeLog = {}
        if not D.sizeF then
            D.sizeF = CreateFrame("Frame", nil, UIParent)
            D.sizeF:SetScript("OnSizeChanged", function(_, w, h)
                if #D.sizeLog < 20 then D.sizeLog[#D.sizeLog + 1] = "OnSizeChanged " .. ser(w) .. " x " .. ser(h) end
            end)
            -- a second one between two plates (if there are two)
            D.sizeG = CreateFrame("Frame", nil, UIParent)
            D.sizeG:SetScript("OnSizeChanged", function(_, w, h)
                if #D.sizeLog < 20 then D.sizeLog[#D.sizeLog + 1] = "G OnSizeChanged " .. ser(w) .. " x " .. ser(h) end
            end)
        end
        local F = D.sizeF
        F:ClearAllPoints()
        local ok1, e1 = pcall(F.SetPoint, F, "BOTTOMLEFT", pl, "CENTER")
        local ok2, e2 = pcall(F.SetPoint, F, "TOPRIGHT", UIParent, "TOPRIGHT")
        out[#out + 1] = "anchor to plate: " .. tostring(ok1) .. " " .. tostring(e1) .. " / " .. tostring(ok2)
        C_Timer.After(0.2, function()
            local r = {}
            for _, m in ipairs({ "GetSize", "GetWidth", "GetHeight", "GetRect", "GetCenter", "IsAnchoringRestricted", "IsRectValid" }) do
                local res = { pcall(F[m], F) }
                local parts = {}
                for i = 1, #res do parts[#parts + 1] = ser(res[i]) end
                r[#r + 1] = "F:" .. m .. " -> " .. table.concat(parts, ", ")
            end
            for _, l in ipairs(D.sizeLog) do r[#r + 1] = l end
            for _, l in ipairs(r) do out[#out + 1] = l end
            out[#out + 1] = string.format("screen %d x %d (UI %.1f x %.1f)", GetScreenWidth(), GetScreenHeight(), UIParent:GetWidth(), UIParent:GetHeight())
            ns.db.devSize = out
            for _, l in ipairs(out) do print("|cffffd200AoE|r " .. l) end
        end)
        return
    end
    if a == "over" then
        -- /aoe pin over: can a nameplate's place on screen be found with IsMouseOver offsets (a yes/no test
        -- against the cursor, which we can read)? Also every getter method of the plate and of our box on it.
        local out = {}
        local function ser(v)
            if issecretvalue and issecretvalue(v) then return "SECRET" end
            if type(v) == "number" then return string.format("%.4g", v) end
            return tostring(v)
        end
        local function rec(label, ok, ...)
            local parts = { tostring(ok) }
            for i = 1, math.min(select("#", ...), 6) do parts[#parts + 1] = ser((select(i, ...))) end
            out[#out + 1] = label .. " -> " .. table.concat(parts, ", ")
        end
        local cx, cy = GetCursorPosition()
        local sc = UIParent:GetEffectiveScale()
        cx, cy = cx / sc, cy / sc
        out[#out + 1] = string.format("cursor (UI units) %.1f, %.1f", cx, cy)
        -- binary search one edge: the smallest offset that still puts the cursor inside
        local function edge(frame, which)
            local BIG = 10000
            local function over(off)
                local t, b, l, r = BIG, -BIG, -BIG, BIG
                if which == "left" then l = off elseif which == "right" then r = off
                elseif which == "top" then t = off else b = off end
                local ok, v = pcall(frame.IsMouseOver, frame, t, b, l, r)
                if not ok then return nil, v end
                if issecretvalue and issecretvalue(v) then return nil, "secret" end
                return v
            end
            local lo, hi = -BIG, BIG
            -- inside(off) is monotonic: for left, larger off moves the edge right (cursor leaves)
            local a0, err = over(0)
            if a0 == nil then return nil, err end
            for _ = 1, 40 do
                local mid = (lo + hi) / 2
                local inside = over(mid)
                if inside == nil then return nil, "nil" end
                if which == "left" or which == "bottom" then
                    if inside then lo = mid else hi = mid end
                else
                    if inside then hi = mid else lo = mid end
                end
            end
            return (lo + hi) / 2
        end
        local function probe(label, f)
            if not f then return end
            rec(label .. ":IsMouseOver()", pcall(f.IsMouseOver, f))
            for _, m in ipairs({ "GetLeft", "GetRight", "GetTop", "GetBottom", "GetCenter", "GetRect", "GetScaledRect",
                "GetSize", "IsRectValid", "IsAnchoringRestricted", "GetNumPoints", "IsVisible", "GetEffectiveScale" }) do
                if f[m] then rec(label .. ":" .. m, pcall(f[m], f)) end
            end
            local L, eL = edge(f, "left")
            local R, eR = edge(f, "right")
            local T, eT = edge(f, "top")
            local B, eB = edge(f, "bottom")
            if L and R and T and B then
                -- rect edge = cursor - offset (left/bottom) or cursor - offset (right/top)
                out[#out + 1] = string.format("%s FOUND by IsMouseOver: left %.2f right %.2f top %.2f bottom %.2f -> center %.1f, %.1f",
                    label, cx - L, cx - R, cy - T, cy - B, (cx - L + cx - R) / 2, (cy - T + cy - B) / 2)
            else
                out[#out + 1] = label .. " edges: " .. tostring(eL or L) .. " / " .. tostring(eR or R) .. " / " .. tostring(eT or T) .. " / " .. tostring(eB or B)
            end
        end
        local n = 0
        for i = 1, 40 do
            local u = "nameplate" .. i
            local pl = C_NamePlate.GetNamePlateForUnit(u)
            if pl and n < 3 then
                n = n + 1
                probe(u .. ".plate", pl)
                probe(u .. ".UnitFrame", pl.UnitFrame)
            end
        end
        -- our own box hanging on a plate
        for id, d in pairs(ns.Ground._drawings or {}) do
            if d.attached then probe("ourBox." .. id, d.box) break end
        end
        -- control: a plain frame of ours at a known place
        if not D.ctrl then
            D.ctrl = CreateFrame("Frame", nil, UIParent)
            D.ctrl:SetSize(100, 40)
            D.ctrl:SetPoint("CENTER", UIParent, "BOTTOMLEFT", 300, 200)
        end
        probe("control(300,200 100x40)", D.ctrl)
        ns.db.devOver = out
        for _, line in ipairs(out) do print("|cffffd200AoE|r " .. line) end
        return
    end
    if a == "funcs" then
        -- /aoe pin funcs: the camera/world functions found by /aoe pin api that need arguments or a state
        local function ser(v, depth)
            depth = depth or 0
            if issecretvalue and issecretvalue(v) then return "SECRET" end
            local t = type(v)
            if t == "number" then return string.format("%.4g", v) end
            if t == "string" then return '"' .. v:sub(1, 50) .. '"' end
            if t == "table" and depth < 3 then
                local parts, n = {}, 0
                for k2, v2 in pairs(v) do
                    n = n + 1
                    if n <= 12 then parts[#parts + 1] = tostring(k2) .. "=" .. ser(v2, depth + 1) end
                end
                return "{" .. table.concat(parts, ",") .. (n > 12 and ",..." or "") .. "}"
            end
            return tostring(v)
        end
        local out = {}
        local function rec(label, ...)
            local n = select("#", ...)
            local parts = {}
            for i = 1, math.min(n, 8) do parts[#parts + 1] = ser((select(i, ...))) end
            out[#out + 1] = label .. " -> " .. table.concat(parts, ", ")
        end
        local M = C_NamePlateManager
        for i = 1, 40 do
            local u = "nameplate" .. i
            if UnitExists(u) and M and M.IsNamePlateUnitBehindCamera then
                rec("BehindCamera(" .. u .. ")", pcall(M.IsNamePlateUnitBehindCamera, u))
                rec("  hit insets(" .. u .. ")", pcall(M.GetNamePlateHitTestInsets, u))
            end
        end
        if M then for k in pairs(M) do out[#out + 1] = "C_NamePlateManager." .. tostring(k) end end
        rec("GetWorldCursor", pcall(C_TooltipInfo.GetWorldCursor))
        rec("GetCursorCenterPosition", pcall(GetCursorCenterPosition))
        rec("IsCursorVisible", pcall(IsCursorVisible))
        rec("Nav.GetDistance", pcall(C_Navigation.GetDistance))
        rec("Nav.GetTargetState", pcall(C_Navigation.GetTargetState))
        rec("Nav.GetNearestPartyMemberToken", pcall(C_Navigation.GetNearestPartyMemberToken))
        rec("GetUICameraInfo(1)", pcall(GetUICameraInfo, 1))
        rec("ModelSceneCameraInfo(1)", pcall(C_ModelInfo.GetModelSceneCameraInfoByID, 1))
        rec("Commentator.GetCamera", pcall(C_Commentator.GetCamera))
        rec("Commentator.GetCameraPosition", pcall(C_Commentator.GetCameraPosition))
        rec("UnitHasMouseoverHighlight(player)", pcall(UnitHasMouseoverHighlight, "player"))
        rec("UnitIsInInteractRange(target)", pcall(UnitIsInInteractRange, "target"))
        -- does SetCursorPosition move the cursor an addon can then read (a screen probe)?
        -- (SetCursorPosition removed: blocked for addons, it opened the "action blocked" popup)
        ns.db.devFuncs = out
        for _, line in ipairs(out) do print("|cffffd200AoE|r " .. line) end
        return
    end
    if a == "input" then
        -- /aoe pin input: what the input lab saw (to chat and SavedVariables), then starts counting again
        local I, out = D.input, {}
        for name, n in pairs(I.counts) do out[#out + 1] = name .. "=" .. n end
        table.sort(out)
        local miss = {}
        for name, v in pairs(I.hooked) do if v ~= "hooked" then miss[#miss + 1] = name .. ":" .. v end end
        print("|cffffd200AoE King dev|r called: " .. (#out > 0 and table.concat(out, " ") or "nothing"))
        if #miss > 0 then print("|cffffd200AoE King dev|r not hooked: " .. table.concat(miss, " ")) end
        print(string.format("|cffffd200AoE King dev|r cursor travel %d, while a button was held %d", I.travel or 0, I.dragTravel or 0))
        print(string.format("|cffffd200AoE King dev|r GetCursorDelta: total %.1f, while a button was held %.1f (sum x %.1f, y %.1f), frames with movement %d %s",
            I.delta or 0, I.dragDelta or 0, I.dragDX or 0, I.dragDY or 0, I.deltaFrames or 0, I.deltaState or ""))
        ns.db.devInput = { called = out, notHooked = miss, travel = I.travel, dragTravel = I.dragTravel,
            delta = I.delta, dragDelta = I.dragDelta, dragDX = I.dragDX, dragDY = I.dragDY }
        I.counts, I.travel, I.dragTravel = {}, 0, 0
        I.delta, I.dragDelta, I.dragDX, I.dragDY, I.deltaFrames = 0, 0, 0, 0, 0
        return
    end
    if a == "uf" then
        -- how a totem nameplate is built on Forever (/aoe pin uf): saved to SavedVariables (devUF)
        local out = {}
        local function desc(o)
            local ok, t = pcall(o.GetObjectType, o)
            local okN, nm = pcall(o.GetName, o)
            local okW, w = pcall(o.GetWidth, o)
            local okH, h = pcall(o.GetHeight, o)
            local okP, np = pcall(o.GetNumPoints, o)
            local pts = {}
            if okP and np then
                for i = 1, np do
                    local okI, pt, rel, rp, x, y = pcall(o.GetPoint, o, i)
                    local rn = okI and rel and (pcall(rel.GetName, rel) and rel:GetName() or tostring(rel)) or "?"
                    pts[#pts + 1] = okI and string.format("%s>%s.%s(%s,%s)", tostring(pt), tostring(rn), tostring(rp), tostring(x), tostring(y)) or "X"
                end
            end
            local tex = ""
            if ok and t == "Texture" then
                local okT, f = pcall(o.GetTexture, o)
                local okA, at = pcall(o.GetAtlas, o)
                tex = " tex=" .. tostring(okT and f) .. " atlas=" .. tostring(okA and at)
            end
            return string.format("%s %s %sx%s pts[%s]%s", tostring(ok and t), tostring(okN and nm),
                tostring(okW and w), tostring(okH and h), table.concat(pts, ";"), tex)
        end
        for _, pl in ipairs(C_NamePlate.GetNamePlates() or {}) do
            local uf = pl.UnitFrame
            out[#out + 1] = "PLATE " .. desc(pl)
            if type(uf) == "table" then
                out[#out + 1] = " UF " .. desc(uf)
                for k, v in pairs(uf) do
                    if type(v) == "table" and type(k) == "string" and v.GetObjectType then
                        out[#out + 1] = "  ." .. k .. " = " .. desc(v)
                        for k2, v2 in pairs(v) do
                            if type(v2) == "table" and type(k2) == "string" and v2.GetObjectType then
                                out[#out + 1] = "    ." .. k .. "." .. k2 .. " = " .. desc(v2)
                            end
                        end
                    end
                end
            end
            break
        end
        ns.db.devUF = out
        print(string.format("|cffffd200AoE King dev|r %d lines saved (reload to write)", #out))
        return
    end
    if a == "mode" then
        -- /aoe pin mode fixed|always|free|off: how the map pin is used
        if b == "fixed" or b == "always" or b == "free" or b == "off" then ns.db.ground.navAnchor = b end
        print("|cffffd200AoE King dev|r navAnchor = " .. tostring(ns.db.ground.navAnchor))
        return
    end
    if a == "zoom" then
        -- /aoe pin zoom <yards>: positive zooms out, negative zooms in
        local n = tonumber(b) or 0
        if n > 0 then CameraZoomOut(n) elseif n < 0 then CameraZoomIn(-n) end
        return
    end
    if a == "plate" then
        -- the game's distance scaling of nameplates (/aoe pin plate <min> <max> <minDist> <maxDist>, or off)
        local names = { "nameplateMinScale", "nameplateMaxScale", "nameplateMinScaleDistance", "nameplateMaxScaleDistance" }
        if b == "off" then
            if D.plateSaved then
                for k, v in pairs(D.plateSaved) do pcall(SetCVar, k, v) end
                D.plateSaved = nil
            end
        else
            if not D.plateSaved then
                D.plateSaved = {}
                for _, k in ipairs(names) do D.plateSaved[k] = GetCVar(k) end
            end
            local i = 0
            for v in (b or ""):gmatch("%S+") do
                i = i + 1
                if names[i] then pcall(SetCVar, names[i], v) end
            end
        end
        local out = {}
        for _, k in ipairs(names) do out[#out + 1] = k:gsub("nameplate", "") .. "=" .. tostring(GetCVar(k)) end
        print("|cffffd200AoE King dev|r " .. table.concat(out, " "))
        return
    end
    if a == "base" then
        -- nameplates at the units' feet (/aoe pin base 0|1|2): with the plate at the totem's foot the area's
        -- center needs no camera at all
        local before = GetCVar and GetCVar("nameplateOtherAtBase")
        if b ~= "" then pcall(SetCVar, "nameplateOtherAtBase", b) end
        print(string.format("|cffffd200AoE King dev|r nameplateOtherAtBase %s -> %s", tostring(before),
            tostring(GetCVar and GetCVar("nameplateOtherAtBase"))))
        return
    end
    if a == "cvars" then
        -- every console variable whose name has the pattern (/aoe pin cvars nameplate)
        local list = ConsoleGetAllCommands and ConsoleGetAllCommands() or (C_Console and C_Console.GetAllCommands and C_Console.GetAllCommands())
        if not list then print("|cffffd200AoE King dev|r no console list") return end
        local pat, out = (b or ""):lower(), {}
        for _, info in ipairs(list) do
            local name = info.command or info.name
            if name and name:lower():find(pat, 1, true) and (info.commandType == nil or info.commandType == 0 or (Enum and Enum.ConsoleCommandType and info.commandType == Enum.ConsoleCommandType.Cvar)) then
                out[#out + 1] = name .. "=" .. tostring(GetCVar(name))
            end
        end
        table.sort(out)
        ns.db.devCVars = out -- read from SavedVariables after a reload
        for i = 1, #out, 6 do print("|cffffd200AoE|r " .. table.concat(out, "  ", i, math.min(#out, i + 5))) end
        print(string.format("|cffffd200AoE King dev|r %d cvars with '%s'", #out, pat))
        return
    end
    if a == "look" then
        if IsMouselooking() then MouselookStop() else MouselookStart() end
        return
    end
    if a == "micro" then
        -- 0.4.28: the micro marker's spread (yd) or off (the 0.4.23 still pin)
        local g = ns.db.ground
        if b == "off" then g.microPin = false
        elseif b == "on" then g.microPin = nil
        elseif tonumber(b) then g.microPin = nil ns.Track.MICRO_R = tonumber(b) end
        print(string.format("|cffffd200AoE King dev|r micro marker %s, %.1f yd", g.microPin == false and "off" or "on", ns.Track.MICRO_R))
        return
    end
    if a == "edge" then
        -- 0.4.28: check the drawn circle at its edge: the marker visits a point <yd> from the totem now and then
        -- (the new tracker visits the edge of the areas themselves: "on", a number or "off")
        local r = tonumber(b)
        if ns.Camera and ns.Ground._solver == "camera" then
            local C = ns.Camera
            C.edge, C.checks = (b == "on" or r and r > 0) and "dev" or nil, { n = 0, sum = 0, max = 0 }
            print("|cffffd200AoE King dev|r edge check of the new tracker " .. (C.edge and "on" or "off"))
            return
        end
        ns.Track.FAR = (r and r > 0) and r or nil
        ns.Track.far.n, ns.Track.far.sum, ns.Track.far.max = 0, 0, 0
        print("|cffffd200AoE King dev|r edge check " .. (ns.Track.FAR and (ns.Track.FAR .. " yd") or "off"))
        return
    end
    if a == "old" or a == "lead" or a == "jump" then
        -- the new tracker's switches: /aoe pin old on|off (back to Track.lua), /aoe pin lead 0|1|2 (frames to
        -- draw ahead), /aoe pin jump on|off (the circles stay on the ground while you jump)
        local g = ns.db.ground
        if a == "old" and (b == "on" or b == "off") then g.oldTracker = b == "on" or nil end
        if a == "lead" and tonumber(b) then g.lead = tonumber(b) end
        if a == "jump" and b == "on" then g.jumpArc = nil elseif a == "jump" and b == "off" then g.jumpArc = false end
        print(string.format("|cffffd200AoE King dev|r old tracker %s, lead %d, jump %s", g.oldTracker and "on" or "off",
            ns.Camera.Lead(), g.jumpArc == false and "off" or "on"))
        return
    end
    if a == "trace" then
        local secs = tonumber(b) or 15
        D.trace = { untilT = GetTime() + secs, rows = {} }
        ns.db.devTrace = { started = date and date("%H:%M:%S"), r = ns.Track.MICRO_R, rows = D.trace.rows,
            cols = "t|mode|how|rms|yaw|pitch|dist|aim|pn|pw|zoom|facing|ms|input|parked|cx|cy|ex|ey|key|mx|my|rn|rw|edge" }
        print("|cffffd200AoE King dev|r trace on for " .. secs .. " s")
        return
    end
    if a == "log" then
        -- 0.4.28: twice a second, what the camera fit did (read from SavedVariables after a reload)
        D.log = not D.log
        if D.log then ns.db.devLog = { started = date and date("%H:%M:%S"), r = ns.Track.MICRO_R, rows = {} } D.logT = 0 end
        print("|cffffd200AoE King dev|r log " .. (D.log and "on" or "off"))
        return
    end
    return D.PinScan()
end

-- the input lab listens from the start (post-hooks only: nothing the player does is changed). Its own
-- frame: the ground's update does not run when no totem is down
pcall(D.InputInit)
D.inputFrame = CreateFrame("Frame")
D.inputFrame:SetScript("OnUpdate", function(_, el)
    pcall(D.InputFrame)
    if D.log then pcall(D.LogFrame, el) end
end)

-- 0.4.28 log: one row per half second
local lg = { frames = 0, how = {}, maxCheck = 0, sumCheck = 0, nCheck = 0 }
function D.LogFrame(el)
    local K, G = ns.Track, ns.Ground
    local st, _, far, new = tracker()
    lg.frames = lg.frames + 1
    local h = tostring(G and G._mode or "-") .. "/" .. tostring(st.how or st.reason or "-")
    lg.how[h] = (lg.how[h] or 0) + 1
    if new and far.n ~= lg.seen then -- at most one check per frame; the numbers belong to the recorder
        lg.seen = far.n
        if far.n > 0 then
            lg.sumFar, lg.nFar, lg.maxFar = (lg.sumFar or 0) + far.last, (lg.nFar or 0) + 1, math.max(lg.maxFar or 0, far.last)
        end
    end
    local fr = not new and far
    if fr and fr.n > 0 then
        lg.sumFar, lg.nFar = (lg.sumFar or 0) + fr.sum, (lg.nFar or 0) + fr.n
        if fr.max > (lg.maxFar or 0) then lg.maxFar = fr.max end
        fr.n, fr.sum, fr.max = 0, 0, 0
    end
    local ck = K and K.checks
    if ck and ck.n > 0 then
        lg.sumCheck, lg.nCheck = lg.sumCheck + ck.sum, lg.nCheck + ck.n
        if ck.max > lg.maxCheck then lg.maxCheck = ck.max end
        ck.n, ck.sum, ck.max, ck.lagSum = 0, 0, 0, 0
    end
    D.logT = (D.logT or 0) + el
    if D.logT < 0.5 then return end
    local hows = {}
    for k, v in pairs(lg.how) do hows[#hows + 1] = k .. "=" .. v end
    table.sort(hows)
    local rows = ns.db.devLog and ns.db.devLog.rows
    if rows and #rows < 1200 then
        local zoom = GetCameraZoom and GetCameraZoom()
        rows[#rows + 1] = string.format("%.1f fps %.0f | %s | rms %.2f dist %.1f zoom %s | check avg %.2f max %.2f n %d | edge avg %.2f max %.2f n %d | parked %s input %s",
            GetTime(), lg.frames / D.logT, table.concat(hows, " "), st.rms or -1, st.dist or -1,
            (type(zoom) == "number" and not (issecretvalue and issecretvalue(zoom))) and string.format("%.1f", zoom) or "?",
            lg.nCheck > 0 and lg.sumCheck / lg.nCheck or -1, lg.maxCheck, lg.nCheck,
            (lg.nFar or 0) > 0 and lg.sumFar / lg.nFar or -1, lg.maxFar or 0, lg.nFar or 0, st.parked and "y" or "n",
            tostring(G and G.CameraInputActive and G.CameraInputActive()))
    end
    D.logT, lg.frames, lg.how, lg.maxCheck, lg.sumCheck, lg.nCheck = 0, 0, {}, 0, 0, 0
    lg.maxFar, lg.sumFar, lg.nFar = 0, 0, 0
end

-- Keep the legacy radius override available only for development comparisons.
local function radius(rest)
    local name, yards = rest:match("^(.-)%s+(%d+)$")
    if not name then name = rest end
    name = name:lower()
    if name == "" then ns.Notify(ns.L.RADIUS_USAGE) return end
    local target
    for _, info in ipairs(ns.Tracker.KnownTotems()) do
        if info.name:lower():find(name, 1, true) then target = info break end
    end
    if not target then
        for id, d in pairs(ns.TOTEMS) do
            local info = ns.Tracker.Info(id)
            if info and (info.name:lower():find(name, 1, true) or d.key == name) then target = info break end
        end
    end
    if not target then ns.Notify(string.format(ns.L.RADIUS_NOT_FOUND, name)) return end
    if yards then
        ns.db.radii[target.key] = math.max(0, math.min(100, tonumber(yards)))
        ns.Notify(string.format(ns.L.RADIUS_SET, target.name, ns.db.radii[target.key]))
    else
        ns.db.radii[target.key] = nil
        ns.Notify(string.format(ns.L.RADIUS_DEFAULT, target.name))
    end
    ns.ApplyAll()
end

-- Diagnostics to confirm in the real game what the API allows.
local probeTexture
local function status()
    local L = ns.L
    local T = ns.Tracker
    probeTexture = probeTexture or UIParent:CreateTexture()
    local n, w, map = T.PlayerPosition()
    local d = T.Facing()
    local build = GetBuildInfo and select(4, GetBuildInfo()) or "?"
    local yesText, noText = L.YES, L.NO
    ns.Notify(string.format("v%s | interface %s | %s", ns.version, tostring(build), ns.profileKey or "?"))
    print(string.format("  %s: %s | %s: %s | %s: %s | %s: %s", L.ST_POSITION,
        n and string.format("%.1f, %.1f (%s)", n, w, tostring(map)) or ("|cffff8866" .. L.HIDDEN .. "|r"),
        L.ST_FACING, d and string.format("%.2f", d) or ("|cffff8866" .. L.HIDDEN .. "|r"),
        L.ST_COMBAT, InCombatLockdown() and yesText or noText,
        L.ST_INSTANCE, (IsInInstance and IsInInstance()) and yesText or noText))
    local c = ns.db.ground
    local nMine, nOthers = 0, 0
    for _, info in pairs(ns.Ground._plates) do
        if info.kind == "mine" then nMine = nMine + 1 else nOthers = nOthers + 1 end
    end
    local cam = ns.Ground._cam
    print(string.format("  %s: %s | %s: %d/%d | %s: %s | zoom %s | SetVertexOffset: %s",
        L.ST_GROUND, c.enabled and yesText or noText, L.ST_PLATES, nMine, nOthers,
        L.ST_CAMERA, (cam.ok and string.format("%.0f°", math.deg(cam.pitch)) or L.ST_ESTIMATED) .. " [" .. tostring(ns.Ground._mode) .. "]"
            .. (function()
                -- real camera read with SaveView(1): tilt it and run /aoe status again; the number must change
                local lp, ld, ly = ns.Ground.LiveCamera()
                local lv = ns.Ground._live
                local nav = ns.Nav and (" | nav: " .. tostring(ns.Nav.Reason())) or ""
                local K = ns.Track
                if K then
                    local s = K.state
                    nav = nav .. string.format(" | track: %s, aim %.2f yd%s%s", tostring(K.Reason()), K.AimHeight(),
                        s.ok and string.format(", %.1f px, dist %.1f yd", s.rms or 0, s.dist or 0) or "",
                        s.parked and ", marker parked" or (s.how and (", " .. s.how) or ""))
                end
                if not lp then return nav .. " | live: -" end
                return nav .. string.format(" | live: %.1f° %.1f yd yaw %.1f°%s", lp, ld or 0, ly or 0, lv.pitchMoved and " (moving)" or "")
            end)(),
        GetCameraZoom and string.format("%.1f", GetCameraZoom()) or "?",
        probeTexture.SetVertexOffset and yesText or "|cffff8866" .. noText .. "|r"))
    local cv = {}
    for k in pairs(ns.Ground.CVARS) do cv[#cv + 1] = k .. "=" .. tostring(GetCVar and GetCVar(k)) end
    table.sort(cv)
    print("  CVars: " .. table.concat(cv, ", "))
    print("  " .. L.ST_BUTTON .. ": " .. tostring(ns.MinimapButton.mode))
    for _, reg in ipairs(T.List()) do
        local dist = (n and reg.n and reg.map == map) and string.format(L.YARDS1, ns.Geo.Distance(n, w, reg.n, reg.w)) or "?"
        print(string.format("  [%s] %s %s, %s%s", L.ELEMENT[reg.element] or (reg.area and "AoE") or "?",
            T.DisplayName(reg), string.format(L.YARDS, reg.radius or 0), dist, reg.test and (" (" .. L.TEST .. ")") or ""))
    end
    local log = ns.log
    if #log > 0 then
        print("  " .. L.ST_ERRORS .. ":")
        for i = math.max(1, #log - 4), #log do print("   " .. log[i]) end
    end
end

D.commands = {
    test = function()
        local L = ns.L
        local ok, isOn = ns.Tracker.ToggleTest()
        if not ok then ns.Notify(L.TEST_NO_POSITION)
        elseif ns.Tracker.OwnAreas() then ns.Notify(isOn and L.TEST_AREA_ON or L.TEST_AREA_OFF)
        else ns.Notify(isOn and L.TEST_ON or L.TEST_OFF) end
        ns.Radar.UpdateVisibility()
    end,
    status = status,
    plates = function()
        local list = ns.Ground.Describe()
        ns.Notify(string.format(ns.L.PLATES_SEEN, #list))
        for _, line in ipairs(list) do print("  " .. line) end
    end,
    record = function(rest)
        local R = ns.RecorderModule
        if rest == "clear" then R.Clear()
        elseif rest == "stop" or (rest == "" and R.Active()) then R.Stop("command")
        else R.Start(rest) end
    end,
    radius = radius,
    -- developer tools (removed for the beta): save the recordings to disk = /reload
    save = function() if ReloadUI then ReloadUI() end end,
    perf = function(rest) if ns.Dev then ns.Dev.Command(rest) end end,
    pin = function(rest) if ns.Dev then ns.Dev.PinCommand(rest) end end,
    hud = function(rest) if ns.Dev then ns.Dev.Hud(rest) end end,
    probe = function(rest)
        if rest == "stop" then ns.Probe.Stop("command") else ns.Probe.Start() end
    end,
}

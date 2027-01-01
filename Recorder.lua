-- AoE King: FIELD RECORDER. "/aoe record [seconds]" saves, 5 times a second, what the addon
-- sees and decides: camera settings, my totems, totem nameplates (screen position, owner, GUID),
-- the camera it solved and where it drew each area. It goes to AoEKingDB.diag, which the game
-- writes to WTF\Account\<account>\SavedVariables\AoEKing.lua on /reload or logout.
-- A recording you start yourself also keeps every frame (data.frames: what the camera solver read, enough to
-- replay it later) and compares the drawn circles with the game twice a second (Camera.lua, C.edge).
-- The command is in the test builds only (TestBuild.lua).
-- Used to fix problems from real measurements instead of guesses. Nothing leaves the PC.
local ADDON, ns = ...
local R = {}
ns.RecorderModule = R -- ns.Recorder is set only while recording (cheap nil checks elsewhere)

local RATE = 0.2          -- s between samples
local MAX_SAMPLES = 1500
local MAX_EVENTS = 2000
local MAX_FRAMES = 12000  -- about 1.5 MB
local KEEP = 86400        -- s: a recording made by hand is not replaced by an automatic one for a day
R.MAX_AGE = 7 * 86400     -- s: drop old recordings automatically after 7 days
local data, untilT, lastT
local instanceText, instanceT

local function isSecret(v) return ns.Tracker.IsSecret(v) end

-- Value safe to save: secret values and functions become text, numbers are rounded.
local function clean(v)
    if v == nil then return "nil" end
    if isSecret(v) then return "<secret>" end
    local t = type(v)
    if t == "number" then return math.floor(v * 1000 + 0.5) / 1000 end
    if t == "string" or t == "boolean" then return v end
    return tostring(v)
end

local function round(v, k)
    if v == nil or isSecret(v) or type(v) ~= "number" then return clean(v) end
    local m = 10 ^ (k or 2)
    return math.floor(v * m + 0.5) / m
end

local CVARS = {
    "cameraFov", "cameraDistanceMaxZoomFactor", "cameraSmoothStyle", "cameraPitchMoveSpeed",
    "test_cameraOverShoulder", "test_cameraDynamicPitch", "cameraIndirectVisibility",
    "nameplateOtherTopInset", "nameplateOtherBottomInset", "nameplateLargeTopInset",
    "nameplateLargeBottomInset", "nameplateOtherAtBase", "nameplateShowAll", "nameplateShowFriends",
    "nameplateShowFriendlyPlayerTotems", "nameplateShowEnemyTotems", "nameplateGlobalScale",
    "nameplateMinScale", "nameplateMaxScale", "nameplateSelectedScale", "uiScale", "useUiScale",
    "cameraZoomSpeed", "cameraYawMoveSpeed", "showInGameNavigation", "gxVSync", "LowLatencyMode",
}

-- Camera probe: SaveView(5) makes the game write the current camera (pitch, distance, maybe yaw)
-- into CVars (old LibCamera trick). If Forever still does it, the addon can read the real camera.
-- Side effect: overwrites saved camera view 5. Only with "/aoe record <s> probe".
local cameraCVarNames
local function listCameraCVars()
    if cameraCVarNames then return cameraCVarNames end
    cameraCVarNames = {}
    local all
    if C_Console and C_Console.GetAllCommands then
        local ok, list = pcall(C_Console.GetAllCommands)
        if ok then all = list end
    end
    if type(all) == "table" then
        for _, c in ipairs(all) do
            local name = type(c) == "table" and c.command or c
            if type(name) == "string" then
                local l = name:lower()
                if l:find("camera", 1, true) or l:find("view", 1, true) then
                    cameraCVarNames[#cameraCVarNames + 1] = name
                end
            end
        end
    end
    for _, k in ipairs({ "cameraSavedPitch", "cameraSavedDistance", "cameraSavedYaw", "cameraView",
        "cameraYawMoveSpeed", "cameraPitchMoveSpeed", "cameraDistanceMax", "cameraZoomSpeed" }) do
        cameraCVarNames[#cameraCVarNames + 1] = k
    end
    return cameraCVarNames
end

local function readCameraCVars()
    local out = {}
    for _, k in ipairs(listCameraCVars()) do
        local ok, v = pcall(GetCVar, k)
        if ok and v ~= nil then out[k] = clean(v) end
    end
    return out
end

-- With the option on (Shaman tab; off by default since beta17) it records by itself for 120 s after each login
-- or /reload (quiet), so every test comes with numbers.
function R.AutoStart()
    local g = ns.db and ns.db.ground
    if not (g and g.autoRecord and g.enabled) or R.Active() then return end
    local old = AoEKingDB.diag
    if type(old) == "table" and old.auto == false and time and time() - (tonumber(old.stamp) or 0) < KEEP then return end
    R.Start("120", true)
end

function R.Start(arg, quiet)
    local secondsText, probe = tostring(arg or ""):match("^(%S*)%s*(%S*)$")
    local seconds = math.max(10, math.min(300, tonumber(secondsText) or 60))
    local g = ns.db.ground
    local w, h = UIParent:GetWidth(), UIParent:GetHeight()
    local pw, ph
    if GetPhysicalScreenSize then pw, ph = GetPhysicalScreenSize() end
    data = {
        addon = ns.version, started = date and date("%Y-%m-%d %H:%M:%S") or "?",
        build = GetBuildInfo and { GetBuildInfo() } or {}, locale = GetLocale and GetLocale() or "?",
        language = ns.language,
        screen = { ui = { round(w, 1), round(h, 1) }, physical = { clean(pw), clean(ph) },
            scale = round(UIParent:GetEffectiveScale(), 4) },
        cvars = {}, settings = {}, group = IsInGroup and IsInGroup() or false,
        raid = IsInRaid and IsInRaid() or false, samples = {}, events = {},
        stamp = time and time() or nil, modes = {},
    }
    if not quiet then
        -- Optional developer-only counters for the raw personal APIs, independent of rendering.
        if tostring(ns.version):find("beta", 1, true) and ns.Tracker.Class() == "SHAMAN" then
            data.dungeon = { checks = 0, readable = 0 }
        end
        data.columns = "t|dt|n|w|unitN|unitW|facing|zoom|flags|readX|readY|pinN|pinW|mode|how|yaw|pitch|dist|aim|drawnN|drawnW|hearX|hearY|fix"
        data.frames = {}
        if ns.Camera then
            ns.Camera.checks = { n = 0, sum = 0, max = 0 }
            ns.Camera.edge = ns.Camera.edge or "record"
        end
    end
    for _, k in ipairs(CVARS) do data.cvars[k] = clean(GetCVar and GetCVar(k)) end
    for k, v in pairs(g) do
        if type(v) ~= "table" then data.settings[k] = clean(v) end
    end
    data.radii, data.radiusChecks = {}, {}
    for k, v in pairs(ns.db.radii or {}) do data.radii[k] = clean(v) end
    data.probe = ns.Probe ~= nil and probe == "probe"
    if data.probe then
        data.cameraBefore = readCameraCVars()
        data.cameraNames = #listCameraCVars()
    end
    AoEKingDB.diag = data
    untilT, lastT, instanceText, instanceT = GetTime() + seconds, 0, nil, nil
    ns.Recorder = R
    R.Event("start", seconds)
    for e, reg in pairs(ns.Tracker.active) do
        R.Event("totem", e, reg.name, reg.n, reg.w, reg.guid, reg.test or false)
    end
    data.auto = quiet and true or false
    if not quiet then ns.Notify(string.format(ns.L.REC_START, seconds)) end
end

function R.Stop(reason)
    if not data then return end
    ns.Recorder = nil
    R.Event("stop", reason or "command")
    data.stopped = reason or "command"
    if data.auto then return end
    ns.Notify(string.format(ns.L.REC_DONE, #data.samples))
    local K = ns.Camera
    if not K then return end
    if K.edge == "record" then K.edge = nil end
    local k = K.checks
    if k.n > 0 then
        -- in the pixels of your monitor
        local px = tonumber(data.screen.physical[2]) and data.screen.physical[2] / data.screen.ui[2] or 1
        data.edge = { n = k.n, mean = round(k.sum / k.n * px, 2), max = round(k.max * px, 2) }
        ns.Notify(string.format(ns.L.REC_EDGE, k.n, k.sum / k.n * px, k.max * px))
    end
end

function R.Active() return ns.Recorder == R end

function R.Dungeon()
    return R.Active() and data and data.dungeon
end

-- Where your position is hidden there are no samples: keep what the addon knows of your place and your view there,
-- each time it changes (the lines of /aoe diag: no names, no coordinates).
local INSTANCE_EVERY = 0.5
local function instanceState(now)
    if data.auto or not ns.Instance.state.kind or now - (instanceT or 0) < INSTANCE_EVERY then return end
    instanceT = now
    local lines = {}
    ns.Instance.Report(lines)
    local text = table.concat(lines, " ; ")
    if text == "" or text == instanceText then return end
    instanceText = text
    R.Event("instance", ns.Ground._mode or "-", text)
end

-- No ground frames arrive while position is hidden. Finish on time even in that case.
function R.CheckTime()
    if not R.Active() then return end
    local now = GetTime()
    if now >= untilT then R.Stop("time") else instanceState(now) end
end

-- "/aoe record [seconds]", "/aoe record stop", "/aoe record clear"
function R.Command(rest)
    if rest == "clear" then R.Clear()
    elseif rest == "stop" or (rest == "" and R.Active()) then R.Stop("command")
    else R.Start(rest) end
end

-- Removes stale automatic recordings and recordings older than MAX_AGE on login.
function R.Cleanup()
    local old = AoEKingDB and AoEKingDB.diag
    if type(old) ~= "table" then return end
    local stamp = tonumber(old.stamp)
    local expired = stamp and time and (time() - stamp) > R.MAX_AGE
    if expired or (old.auto == true and not (ns.db and ns.db.ground and ns.db.ground.autoRecord)) then
        if data == old then data = nil; ns.Recorder = nil end
        AoEKingDB.diag = nil
    end
end

-- ===== Diary of the casts (test versions only) =====
-- The last casts of Strength of Earth (its bonus shows on you; another totem would end its watch): the way run just before, what the place was taken from, and
-- where you were each time the bonus came or went. Everything is measured from the totem: no coordinates, no names.
local CASTS, LOOKS, BEFORE = 14, 130, 2.5
local entry, watched, looked, had, spoke

local function look(t, has, left, pn, pw)
    if #entry.looks >= LOOKS then return end
    spoke = t
    entry.looks[#entry.looks + 1] = string.format("%.2f %.2f %.2f %s %s", t - watched.created, pn - watched.n,
        pw - watched.w, has == nil and "?" or has and "yes" or "no", left and string.format("%.1f", left) or "-")
end

local function watch()
    if not watched then return end
    local T, t = ns.Tracker, GetTime()
    if T.active[watched.element] ~= watched or watched.moved or (watched.expires and t >= watched.expires) then
        watched = nil
        return
    end
    local pn, pw, map = T.PlayerPosition()
    if not pn or map ~= watched.map then return end
    local has, left = ns.RadiusCheck.HasBuff(watched.name)
    local d = math.sqrt((pn - watched.n) ^ 2 + (pw - watched.w) ^ 2)
    if has ~= had then
        if looked then look(looked.t, had, nil, looked.n, looked.w) end -- where you still were without the news
        look(t, has, left, pn, pw)
        had = has
    elseif t - spoke >= 1 and math.abs(d - (watched.radius or 0)) <= 8 then
        look(t, has, left, pn, pw)
    end
    looked = looked or {}
    looked.t, looked.n, looked.w = t, pn, pw
end

local function writeCast(reg, back, wait, why, how)
    if reg.test or reg.key ~= "strength" or not reg.n or not why then return end
    local list = type(AoEKingDB.casts) == "table" and AoEKingDB.casts or {}
    AoEKingDB.casts = list
    while #list >= CASTS do table.remove(list, 1) end
    local _, home, world
    if GetNetStats then _, _, home, world = GetNetStats() end
    entry = { v = ns.version, key = clean(reg.key), radius = clean(reg.radius), back = clean(back), wait = clean(wait),
        why = why, how = how, home = clean(home), world = clean(world), at = date and date("%H:%M:%S") or nil, way = {}, looks = {} }
    list[#list + 1] = entry
    -- s before now, place from the totem, facing; at each news for the server: why, how long before now, and
    -- the later of the two beats
    local t, i, last = GetTime(), 1, nil
    local p = ns.Tracker.Kept(1)
    while p and t - p.t <= BEFORE do
        local told = p.told and p.told ~= last and string.format(" %s %.3f %.3f", tostring(p.why), t - p.told, t - (p.since or p.told)) or ""
        last = p.told
        entry.way[i] = string.format("%.3f %.2f %.2f %.3f%s", t - p.t, p.n - reg.n, p.w - reg.w, p.facing or -1, told)
        i = i + 1
        p = ns.Tracker.Kept(i)
    end
    watched, looked, spoke = reg, nil, t
    had = "first"
    watch()
end

-- On at login in a test version; any other version forgets what one of them left.
local ticking
function R.StartDiary()
    if not tostring(ns.version):find("beta", 1, true) then
        ns.Diary = nil
        if AoEKingDB then AoEKingDB.casts = nil end
        return
    end
    ns.Diary = writeCast
    if ticking or not (C_Timer and C_Timer.NewTicker) then return end
    ticking = true
    C_Timer.NewTicker(0.1, function() if watched then ns.Safe("diary", watch) end end)
end

function R.Clear()
    if R.Active() then R.Stop("clear") end
    data = nil
    if AoEKingDB then AoEKingDB.diag = nil end
    ns.Notify(ns.L.REC_CLEARED)
end

function R.CameraProbeActive()
    return R.Active() and data and data.probe
end

function R.Event(kind, ...)
    if not data or #data.events >= MAX_EVENTS then return end
    local e = { round(GetTime(), 2), kind }
    for i = 1, select("#", ...) do e[#e + 1] = clean((select(i, ...))) end
    data.events[#data.events + 1] = e
end

-- One line per frame. Flags: L, R mouse buttons, C the camera is being moved, F in the air, I indoors, E the
-- pin was on the edge of a circle, * the position is the rounded one. hearX, hearY: where ns.Nav.Watch heard the
-- marker of the picture that readX, readY belong to, before it was drawn (0: nothing); fix: by how many pixels the
-- guess missed it there (0: nothing to mend, -1: nothing heard).
local function yes(ask, ...)
    local v = ask and ask(...)
    return not isSecret(v) and v and true or false
end

local function frame(t, base, pn, pw, how)
    local list, K = data.frames, ns.Camera
    if #list >= MAX_FRAMES then return end
    local fr, trk = K.frame, ns.Ground._track or {}
    local ok, un, uw = pcall(UnitPosition, "player")
    if not ok or isSecret(un) or isSecret(uw) then un, uw = nil, nil end
    local zoom = GetCameraZoom and GetCameraZoom()
    if isSecret(zoom) then zoom = nil end
    local flags = (yes(IsMouseButtonDown, "LeftButton") and "L" or "") .. (yes(IsMouseButtonDown, "RightButton") and "R" or "")
        .. (ns.Ground.CameraInputActive() and "C" or "") .. (yes(IsFalling) and "F" or "") .. (yes(IsIndoors) and "I" or "")
        .. (fr.visit and "E" or "") .. (ns.Tracker.fine and ns.Tracker.fine.used and "" or "*")
    list[#list + 1] = string.format(
        "%.4f|%.5f|%.4f|%.4f|%.3f|%.3f|%.5f|%.3f|%s|%.2f|%.2f|%.4f|%.4f|%s|%s|%.5f|%.5f|%.3f|%.3f|%.4f|%.4f|%.2f|%.2f|%.2f",
        t, ns.Ground.elapsed or 0, pn or 0, pw or 0, un or 0, uw or 0, ns.Tracker.Facing() or -1, tonumber(zoom) or -1,
        flags, fr.x or 0, fr.y or 0, fr.n or 0, fr.w or 0, tostring(ns.Ground._mode), how,
        trk.yaw or 0, trk.pitch or 0, trk.dist or 0, trk.ht or 0, trk.pn or 0, trk.pw or 0,
        fr.hx or 0, fr.hy or 0, fr.fix or -1)
end

-- Called by Ground.Update every frame while recording; keeps one sample every RATE seconds.
function R.Sample(base, onScreen, otherPlates, pn, pw)
    if not data then return end
    local t = GetTime()
    if t >= untilT then R.Stop("time") return end
    local K = ns.Track and ns.Track.state or {}
    local how = tostring(K.ok and K.how or K.lastWhy or K.reason)
    -- how many frames each kind of drawing had
    local kind = tostring(ns.Ground._mode) .. "/" .. how
    data.modes[kind] = (data.modes[kind] or 0) + 1
    if data.frames and ns.Camera then frame(t, base, pn, pw, how) end
    if t - lastT < RATE then return end
    lastT = t
    if #data.samples >= MAX_SAMPLES then R.Stop("full") return end
    local G, T = ns.Ground, ns.Tracker
    local cam = G._cam
    local s = {
        t = round(t, 2), mode = clean(G._mode), p = { round(pn), round(pw) },
        facing = round(T.Facing(), 4), zoomSet = round(GetCameraZoom and GetCameraZoom(), 3),
        cam = { yaw = round(base.yaw, 4), pitch = round(base.pitch, 4), zoom = round(base.zoom, 3),
            rms = round(cam.rms, 2) },
        combat = InCombatLockdown() or false, drag = (cam.draggedAt and (t - cam.draggedAt) < 0.25) or false,
        mine = {}, others = {},
    }
    local n = 0
    if C_NamePlate and C_NamePlate.GetNamePlates then
        for _ in ipairs(C_NamePlate.GetNamePlates() or {}) do n = n + 1 end
    end
    s.allPlates = n
    -- raw camera CVars of saved views 1 and 5 (does SaveView refresh them?) and the zoom
    local raw = {}
    for _, k in ipairs({ "cameraPitchA", "cameraDistanceA", "cameraYawA", "cameraPitchE", "cameraDistanceE",
        "cameraYawE", "cameraSavedPitch", "cameraSavedDistance", "cameraFov" }) do
        local ok, v = pcall(GetCVar, k)
        raw[k] = ok and clean(v) or "err"
    end
    s.raw = raw
    local lv = G._live
    s.live = { pitch = round(lv.pitch, 3), dist = round(lv.dist, 3), yaw = round(lv.yaw, 3),
        pitchMoved = lv.pitchMoved, distMoved = lv.distMoved }
    s.refused = G._refusedCount or 0
    if ns.Nav then
        local st = ns.Nav.state
        s.nav = { reason = clean(ns.Nav.Reason()), ours = st.ours or false,
            at = st.n and { round(st.n - pn, 1), round(st.w - pw, 1) } or nil }
        local K = ns.Track
        if K then
            local ks = K.state
            s.track = { reason = clean(K.Reason()), ok = ks.ok, rms = round(ks.rms, 2), dist = round(ks.dist, 2),
                yaw = round(ks.yaw, 4), pitch = round(ks.pitch, 4), yawRate = round(ks.yawRate, 3),
                aim = round(K.AimHeight(), 3), readings = #K.buf, how = ks.parked and "parked" or ks.how,
                lockedAim = round(ks.lockedHt, 4), noise = round(ks.noise, 4),
                gap = round(ks.resume, 3), missing = ks.resume and ks.lastWhy or nil,
                placements = K.stats and K.stats.place or nil, precise = ks.precise or false,
                cal = ks.lastCal and { round(ks.lastCal.ht, 3), round(ks.lastCal.rms, 2), ks.lastCal.n } or nil }
            local C = G._solver == "camera" and ns.Camera
            if C then
                local cs, m = C.state, s.track
                m.aim, m.readings, m.placements = round((C.AimHeight()), 3), cs.seen or 0, C.stats.place
                m.starts, m.surprises, m.checks = C.stats.start, C.stats.surprise, C.stats.check
                m.sizes, m.gain, m.sick = C.stats.size, round(C.stats.gain, 1), round(C.stats.sick, 1)
                m.views, m.lead, m.late = cs.bank and #cs.bank or 0, C.Lead(), C.late or false
                m.numb, m.walls, m.body = cs.numb or false, cs.walls or false, C.AimKey()
                m.edge = C.checks.n > 0 and { C.checks.n, round(C.checks.sum / C.checks.n, 2), round(C.checks.max, 2) } or nil
                m.word = C.WordReport()
            end
        end
    end
    for e, reg in pairs(T.active) do
        -- Keep one comparison per spell, even when the text arrives after the cast.
        -- A measured radius and a radius in the tooltip can disagree.
        if reg.spell then
            local check = data.radiusChecks[reg.spell] or {}
            data.radiusChecks[reg.spell] = check
            local entry = ns.TOTEMS[reg.spell]
            check.key, check.used = reg.key, reg.radius
            check.tooltip = T.spellRadius[reg.spell]
            check.learned = ns.db.learnedRadii and ns.db.learnedRadii[reg.key]
            check.classic = entry and entry.radius
        end
        -- A cast in an instance has no coordinates even after the player returns to the open world.
        local dist
        if reg.n and reg.w and pn and pw then
            dist = math.sqrt((reg.n - pn) ^ 2 + (reg.w - pw) ^ 2)
        end
        local m = { name = clean(reg.name), at = { round(reg.n), round(reg.w) }, guid = reg.guid and true or false,
            age = round(t - (reg.created or t), 1), test = reg.test or false,
            dist = round(dist, 2), radius = clean(reg.radius),
            left = reg.expires and round(reg.expires - t, 1) or "?" }
        -- does the player have this totem's buff right now? (true radius check)
        if ns.RadiusCheck then
            local ok, has, left = pcall(ns.RadiusCheck.HasBuff, reg.name)
            if ok and has ~= nil then m.buff, m.buffLeft = has, left and round(left, 1) else m.buff = "?" end
        end
        local it = onScreen[e]
        if it and it.measured then
            m.plate = { round(it.x, 1), round(it.y, 1), it.guessed and "guess" or "proven" }
        elseif it then
            m.plate = { "attached", clean(it.u), it.guessed and "guess" or "proven" }
        end
        local d = G._drawings["e" .. e]
        if d and d.icon:IsShown() and d.cx then
            -- attached: relative to the nameplate center; otherwise screen position
            m.drawn = { round(d.cx, 1), round(d.cy, 1), d.attached and "rel" or "abs" }
        end
        s.mine[tostring(e)] = m
    end
    for i, o in ipairs(otherPlates) do
        if i > 12 then break end
        s.others[i] = { clean(o.info.kind), clean(UnitName(o.u)), o.measured and round(o.x, 1) or "attached",
            o.measured and round(o.y, 1) or "attached", clean(o.info.owner), o.info.guid and true or false }
    end
    if data.probe then
        local ok, err = pcall(SaveView, 5)
        s.saveView = ok and true or clean(err)
        local now = readCameraCVars()
        local changed = {}
        for k, v in pairs(now) do
            if data.cameraBefore[k] ~= v then changed[k] = v end
        end
        s.camCVars = changed -- only what differs from the start (pitch/yaw/distance if they update)
    end
    data.samples[#data.samples + 1] = s
end

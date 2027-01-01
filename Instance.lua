-- Personal effects in party/raid maps. All coordinates here are private to the
-- current reference frame. No position of another unit, no saved world origin.
local _, ns = ...
local T = ns.Tracker
local I = {}
ns.Instance = I
local number, secret = T.IsNumber, T.IsSecret
local abs, sin, cos, sqrt = math.abs, math.sin, math.cos, math.sqrt
local function ask(fn, ...)
    if type(fn) ~= "function" then return end
    local ok, v = pcall(fn, ...)
    if ok and not secret(v) then return v end
end

-- Unknown/pvp/arena/scenario are closed. In particular a missing type never
-- silently turns an instance into an outdoor map.
function I.Kind()
    if type(IsInInstance) ~= "function" then return "blocked" end
    local ok, inside, kind = pcall(IsInInstance)
    if not ok or secret(inside) then return "blocked" end
    if inside == false then return nil end
    if inside and not secret(kind) and (kind == "party" or kind == "raid") then return kind end
    return "blocked"
end

local s, serial = {}, 0
I.state = s
local directions = {}
local view -- camera parameters only, never an outdoor position
-- Two-point measurements depend on a local obstruction. They must not
-- survive moving past that obstruction, even if the requested zoom is stable.
local function losePair()
    if s.pair then s.pair.invalid = true end
    if view and view.fixed then
        view = nil
        ns.Ground._notifiedAlign = nil
        ns.Aim.ForgetCamera()
    end
end
local last = {} -- anonymous per-zone-type diagnostics, memory only
local function newOrigin()
    s.survey = nil
    losePair()
    serial = serial - 1 -- disjoint from normal map ids, never reused during this session
    s.map, s.n, s.w, s.distance, s.travel = serial, 0, 0, 0, 0
    s.step, s.start, s.stop, s.at, s.t = nil, nil, nil, nil, nil
    s.extended = nil
    s.watchN, s.watchW, s.stillN, s.stillW = nil, nil, nil, nil
    T.ForgetTrail()
end

local function clear(kind)
    if view and view.how=="rays" then view=nil end
    for k in pairs(s) do s[k] = nil end
    for k in pairs(directions) do directions[k] = nil end
    s.kind = kind
    newOrigin()
end

function I.Outside()
    if s.kind then clear(nil) end
end

function I.Zone()
    local kind = I.Kind()
    if kind or s.kind then
        clear(kind)
        T.Clear()
        ns.Ground._hideAll()
        ns.Ground._lastBase, ns.Ground._cam.ok = nil, false
        ns.Ground._track, ns.Ground._pin = nil, nil
        ns.Ground._notifiedAlign, ns.Ground._notifiedLocal, ns.Ground._notifiedNoPos = nil, nil, nil
        ns.Ground._lastAlignHint = nil
        ns.Track.Reset()
        ns.Camera.Reset()
        if ns.Nav.state.ours or ns.Nav.state.saved then ns.Nav.Release("instance") end
        ns.Ground.RescanAll()
        ns.Ground.Apply()
    end
end

-- UnitPosition and the UI map can have different permissions. The map's own
-- dimensions convert its normalized axes (east, south) to yards (north, west).
-- No guessed map size, best-guess map id, or zero placeholder.
local function readMap(m)
    if not C_Map then return end
    local ui = ask(C_Map.GetBestMapForUnit, "player")
    if not number(ui) or ui <= 0 then return end
    m.ui = ui
    local p = ask(C_Map.GetPlayerMapPosition, ui, "player")
    if type(p) ~= "table" or not number(p.x) or not number(p.y)
        or p.x <= 0 or p.y <= 0 or p.x >= 1 or p.y >= 1 then return end
    if not C_Map.GetMapWorldSize then return end
    local ok, width, height = pcall(C_Map.GetMapWorldSize, ui)
    if not ok or not number(width) or not number(height) or width <= 0 or height <= 0
        or width > 100000 or height > 100000 then return end
    m.x, m.y, m.width, m.height = p.x, p.y, width, height
end

local function readUnit()
    if not UnitPosition then return nil, nil, nil, "unavailable" end
    local ok, n, w, z, map = pcall(UnitPosition, "player")
    if not ok then return nil, nil, nil, "unavailable" end
    if secret(n) or secret(w) or secret(map) then return nil, nil, nil, "hidden" end
    if not number(n) or not number(w) or not number(map) or map < 0 or (n == 0 and w == 0)
        or abs(n) > 100000 or abs(w) > 100000 then
        return nil, nil, nil, "noPosition"
    end
    if not number(z) or abs(z)>100000 then z = nil end
    return n, w, map, "readable", z
end

local function logProbe(why)
    local probe = s.kind == "party" and ns.Recorder and ns.Recorder.Dungeon()
    if not probe or (s.probe == probe and s.checked == s.at) then return end
    s.probe, s.checked = probe, s.at
    probe.checks = probe.checks + 1
    probe[why] = (probe[why] or 0) + 1
    if why ~= probe.last then
        probe.last = why
        ns.Recorder.Event("dungeon", why)
    end
end

-- Only actual speed and explicitly observed walking inputs can carry a local
-- origin through a short step. No default run speed and no coasting on old data.
-- Some clients dispatch movement bindings internally without invoking the
-- global Start/Stop hooks. Query only the four configured walking actions, only
-- for a reported step. No OnKeyDown handler, key history or default WASD.
local function held(action, key)
    if secret(key) then return nil end
    if key == nil then return false end
    if type(key) ~= "string" or key:find("-",1,true) then return nil end
    local down = ask(IsKeyDown, key)
    if down == false then return false end
    if down ~= true then return nil end
    local binding
    if type(GetBindingAction) == "function" then binding = ask(GetBindingAction, key, true)
    elseif C_KeyBindings then binding = ask(C_KeyBindings.GetBindingByKey, key) end
    if binding == action then return true end
end

local function pressed(action)
    local ok, a, b = pcall(GetBindingKey, action)
    if not ok then return end
    local first, second = held(action,a), held(action,b)
    if first == true or second == true then return 1 end
    if first == false and second == false then return 0 end
end

local function direction(poll)
    local f = (directions.MoveForward or 0) - (directions.MoveBackward or 0)
    local l = (directions.StrafeLeft or 0) - (directions.StrafeRight or 0)
    local via = "hooks"
    if poll and not next(directions) then
        if type(GetBindingKey) ~= "function" or type(IsKeyDown) ~= "function"
            or (IsModifierKeyDown and ask(IsModifierKeyDown) ~= false) then return end
        if GetCurrentKeyBoardFocus then
            local ok, focus = pcall(GetCurrentKeyBoardFocus)
            if not ok or secret(focus) or focus then return end
        end
        local forward, back = pressed("MOVEFORWARD"),pressed("MOVEBACKWARD")
        local left, right = pressed("STRAFELEFT"),pressed("STRAFERIGHT")
        if not forward or not back or not left or not right or forward+back>1 or left+right>1 then return end
        f, l, via = forward-back, left-right, "bindings"
    elseif (directions.MoveForward and directions.MoveBackward)
        or (directions.StrafeLeft and directions.StrafeRight) then return end
    if f == 0 and l == 0 then return end
    local k = 1 / sqrt(f*f + l*l)
    if poll then s.input = via end
    return f*k, l*k
end

function I.HookMovement()
    if I.hooked or type(hooksecurefunc) ~= "function" then return end
    for _, key in ipairs({"MoveForward","MoveBackward","StrafeLeft","StrafeRight"}) do
        local name = key
        for _, action in ipairs({"Start","Stop"}) do
            local down = action == "Start"
            if type(_G[name..action]) == "function" then
                pcall(hooksecurefunc, name..action, function()
                    if s.kind and s.kind ~= "blocked" then
                        if down then
                            directions[name] = 1
                            s.rest, s.at = nil, nil
                        else directions[name] = nil end
                    end
                end)
            end
        end
    end
    I.hooked = true
end

-- A published flag that refuses the read is not evidence of grounded motion.
local function unsafe(fn, ...)
    if type(fn) ~= "function" then return false end
    local ok, v = pcall(fn, ...)
    return not ok or secret(v) or v == true
end

local function motion(hasPoint)
    local moving, speed = ask(IsPlayerMoving), ask(GetUnitSpeed, "player")
    s.eventOnly = nil
    s.motionRead = moving == true or moving == false
    if s.controlLost then return end
    if number(speed) and (speed < 0 or speed > 20) then return end
    if not number(speed) then speed = nil end
    if moving ~= true and moving ~= false then
        if speed then moving = speed > 0
        elseif hasPoint and s.walkEvent and I.hasMoveEvents then
            moving, s.eventOnly = true, "move"
        elseif s.rest and I.hasMoveEvents and not direction() then
            -- A synchronous STOP is positive evidence even on clients that
            -- hide both motion queries. Never assume rest on login or zoning.
            moving, s.eventOnly = false, "stop"
        else return end
    end
    if moving or (speed and speed > 0) then s.rest = nil end
    if (speed and (speed > 0) ~= moving) or unsafe(IsFalling) or unsafe(IsFlying) or unsafe(IsSwimming)
        or unsafe(UnitInVehicle, "player") or unsafe(UnitOnTaxi, "player") then return end
    return moving, speed
end

-- Positions without facing still give a distance. On a short, straight,
-- explicitly directed step use the chord from the start, not a sum of tiny
-- rounded changes. Reject a bend, a stalled sample or a discontinuity.
local function measuredStep(step, north, west, dt, speed, t)
    if not north or not step.n then return end
    local dn,dw = north-step.n,west-step.w
    local span = sqrt(dn*dn+dw*dw)
    local ds = span - step.span
    if ds < -0.04 or ds > 20*dt+0.16 then return end
    -- Intersect the directions compatible with each displacement. The first
    -- 0.65 yd can be rounded by 0.1 yd. Extrapolating that tiny baseline to
    -- the far rim used to reject straight runs after only a few yards.
    -- The start and end of a rounded chord each contribute at most 0.071 yd.
    if span > 0.30 then
        local angle = math.atan2(dw,dn)
        local margin = math.asin(0.15/span)
        if not step.axis then
            step.axis,step.lo,step.hi = angle,-margin,margin
        else
            local delta = (angle-step.axis+math.pi)%(2*math.pi)-math.pi
            step.lo,step.hi = math.max(step.lo,delta-margin),math.min(step.hi,delta+margin)
            if step.lo > step.hi then return end
        end
    end
    if speed then
        step.expected = step.expected + dt*speed
        if abs(span-step.expected) > 0.30 then return end
    end
    if ds > 0.005 then step.last = t end
    if t-step.last > 0.12 then return end
    step.span = span
    return ds
end

-- Walking to a pull does not use up a circle's travel allowance. A new
-- placement must never extend the lifetime of an older fixed reference.
function I.Placed(slot, map)
    if s.source ~= "local" or s.map ~= map or s.step or s.moving ~= false then return end
    for key, reg in pairs(T.active) do
        if (slot and key ~= slot or not slot and reg.area) and reg.map == map and reg.n and not reg.test then return end
    end
    if ns.Aim.click and ns.Aim.click.map == map then return end
    s.travel, s.distance, s.extended = 0, 0, nil
end

local function walk(t, facing, moving, speed, f, l, north, west)
    if moving == nil then return false end
    local dt = s.t and t - s.t or 0
    if dt < 0 or dt > 0.25 then return false end
    if not moving and not s.step then return not s.start end
    if s.turning or s.looking or s.dragging then return false end
    if dt > 0.10 then return false end
    if moving and (not f or (not speed and not north)) then return false end
    local step = s.step
    if not step then
        -- One uninterrupted line can reach the far edge of a 30 yd totem.
        -- With no position, require independent movement events, live motion,
        -- a stable speed and continuous monitoring of turns and control.
        local started = s.start and s.t and s.start >= s.t and s.start <= t
        step = {n=s.watchN,w=s.watchW,span=0,last=t,expected=0,initial=speed,heading=s.angle or facing,
            long=s.travel==0 and (north~=nil or (started and I.hasMoveEvents and I.hasTurnEvents))}
        s.step = step
        dt = s.start and math.min(dt, math.max(0, t - s.start)) or dt * 0.5
    elseif not moving then
        dt = s.stop and math.min(dt, math.max(0, s.stop - s.t)) or dt * 0.5
        f, l, speed = step.f, step.l, step.speed
    elseif f ~= step.f or l ~= step.l or (not speed) ~= (not step.speed) or (speed and abs(speed - step.speed) > 0.5) then
        return false
    end
    if abs((facing-step.heading+math.pi)%(2*math.pi)-math.pi) > 0.01 then return false end
    local ds
    if step.n or north then
        ds = measuredStep(step,north,west,dt,speed,t)
        if not ds then return false end
        s.metric = "chord"
    else
        if not speed then return false end
        if not s.motionRead or dt>0.050001 or abs(speed-step.initial)>0.05
            or (moving and not s.walkEvent) or (not moving and not s.stop) then step.long=false end
        ds, s.metric = speed * dt, "speed"
    end
    s.travel, s.distance = s.travel + dt, s.distance + ds
    if s.travel > 1.25 or s.distance > 9 then
        if not step.long or s.travel > 6 or s.distance > 40 then return false end
        s.extended = true
    end
    s.n, s.w = s.n + ds*(f*cos(facing)-l*sin(facing)), s.w + ds*(f*sin(facing)+l*cos(facing))
    step.f, step.l, step.speed = f, l, speed
    s.start, s.stop = nil, nil
    if not moving then s.step = nil end
    return true
end

function I.ZoomChanged()
    s.survey = nil
    ns.InstanceGuide.Cancel()
    -- A view inferred from two cursor indications is valid at one distance.
    -- A single-point pitch can still follow a readable zoom slider.
    losePair()
end

function I.Rotate()
    s.survey = nil
    ns.InstanceGuide.Cancel()
    losePair()
    view = nil
    if s.kind and s.kind ~= "blocked" then
        ns.Ground._notifiedAlign = nil
        ns.Aim.ForgetCamera()
        if s.relative then newOrigin() end
    end
end

-- Blinks, charges and relocations do not follow walking speed. Only discard
-- local frames. Measured coordinates handle displacement on their own.
local displacement = {
    [1953]=true, [36554]=true, [100]=true, [6178]=true, [11578]=true,
    [20252]=true, [20616]=true, [20617]=true, [25272]=true, [25275]=true,
}
function I.Spell(id)
    if displacement[id] and s.source == "local" then s.rest = nil newOrigin() end
end

local function checkLook()
    if unsafe(IsMouselooking) then return true end
    local holds = ns.Ground.CamInput.holds
    local now = GetTime()
    if holds.right and now-holds.right > 0.08 and unsafe(IsMouseButtonDown,"RightButton") then return true end
    if holds.left and now-holds.left > 0.08 and not ns.Aim.Wants() and unsafe(IsMouseButtonDown,"LeftButton") then return true end
    return false
end

function I.Event(event)
    if event == "PLAYER_STARTED_MOVING" or event == "PLAYER_STARTED_TURNING" or event == "PLAYER_CONTROL_LOST" then
        s.survey = nil
        ns.InstanceGuide.Cancel()
        losePair()
    end
    if event == "PLAYER_STARTED_LOOKING" then I.Rotate() s.looking = true
    elseif event == "PLAYER_STOPPED_LOOKING" then s.looking = nil
    elseif event == "PLAYER_STARTED_TURNING" then
        if s.relative then newOrigin() end
        s.turning = true
    elseif event == "PLAYER_STOPPED_TURNING" then s.turning = nil
    elseif event == "PLAYER_CONTROL_LOST" or event == "PLAYER_CONTROL_GAINED" then
        s.controlLost, s.rest, s.walkEvent = event == "PLAYER_CONTROL_LOST", nil, nil
        if s.source == "local" then newOrigin() end
    elseif event == "PLAYER_STARTED_MOVING" then s.start, s.stop, s.rest, s.walkEvent = GetTime(), nil, nil, true
    elseif event == "PLAYER_STOPPED_MOVING" then
        if s.source == "local" and not s.step then newOrigin() end -- entire step between samples
        s.stop, s.start, s.rest, s.walkEvent = GetTime(), nil, not s.controlLost, nil
    end
    s.at = nil
end

-- Some maps can return a placeholder or a stale point while the player
-- keeps running. Do not carry an old cast along with the moving player.
-- Keep the guard across origin resets until the point changes or we stop.
local function frozen(source, n, w, moving, speed, t)
    if not moving or source ~= "unit" and source ~= "map" then
        s.checkN = nil
    elseif not s.checkN or s.checkSource ~= source or (n-s.checkN)^2 + (w-s.checkW)^2 > 0.0004 then
        s.checkN,s.checkW,s.checkSource,s.checkAt,s.unseen = n,w,source,t,0
    else
        s.unseen = s.unseen + (speed or 0)*math.max(0,t-(s.t or t))
        return s.unseen > 0.9 or t-s.checkAt > 0.3
    end
end

function I.Position(kind)
    if s.kind ~= kind then clear(kind) end
    if kind == "blocked" then return nil end
    local t = GetTime()
    if s.at ~= t then
        local n, w, id, why, z = readUnit()
        local unitID = id
        local face, m = ask(GetPlayerFacing), s.coords or {}
        if not number(face) or abs(face) > 2*math.pi+0.01 then face = nil end
        if checkLook() then
            if not s.dragging then I.Rotate() end
            s.dragging = true
        else s.dragging = nil end
        m.ui, m.x, m.y, m.width, m.height = nil, nil, nil, nil, nil
        if not pcall(readMap, m) then m.x = nil end
        s.coords = m
        local source = "local"
        if face and n then source = "unit"
        elseif face and m.x then
            n, w, id = -m.y * m.height, -m.x * m.width, m.ui
            source = "map"
        end
        local watchN,watchW = n,w
        if not n and m.x then watchN,watchW = -m.y*m.height,-m.x*m.width end
        local moving, speed = motion(watchN ~= nil)
        local stale = frozen(source,n,w,moving,speed,t)
        if stale then source = "none" end
        local blocked = s.turning or s.looking or s.dragging
        local f, l
        if source == "local" and not blocked and moving and (speed or watchN) then f,l = direction(true) end
        -- A stationary orbit changes the projection, not the totems' world
        -- axes. Require a live heading and positive evidence of rest. Never
        -- integrate a step through the turn or reuse the camera while looking.
        local stillTurn = blocked and face ~= nil and moving == false and (s.motionRead or speed == 0)
            and not (s.walkEvent or s.step or s.start)
        if source == "local" and ((blocked and not stillTurn) or moving == nil or (moving and not f)) then
            source = "none"
        end
        local changed = source ~= s.source or id ~= s.id or s.ui ~= m.ui or (face == nil) ~= s.relative
            or ((source == "map" or source == "local" and not n) and (m.width ~= s.width or m.height ~= s.height))
        -- A lift or stairs can leave the map ID and horizontal position
        -- unchanged. Do not carry a flat-ground overlay onto a different level.
        local levelChange = z and s.floorZ and abs(z-s.floorZ)>0.5
            or m.ui and s.floorUI and m.ui~=s.floorUI or unitID and s.floorID and unitID~=s.floorID
        if changed or levelChange then
            if levelChange then s.loss = "height" end
            if s.ui ~= m.ui then s.navOff, s.noRead = nil, nil end
            newOrigin()
        end
        -- A turn can lose the origin without changing floors. A change of
        -- floor also invalidates any later manual sighting of an old totem.
        if not s.level or levelChange then
            s.level,s.floorZ,s.floorUI,s.floorID = s.map,z,m.ui,unitID
        else
            s.floorZ,s.floorUI,s.floorID = s.floorZ or z,s.floorUI or m.ui,s.floorID or unitID
        end
        s.source, s.id, s.relative, s.ui, s.width, s.height = source, id, face == nil, m.ui, m.width, m.height
        s.unit, s.speed, s.moving = (why == "readable"), speed ~= nil, moving
        if source == "none" then
            s.loss = stale and "frozen" or blocked and "turn" or moving and "direction" or "motion"
        elseif source == "local" then
            local shifted = not moving and not s.step and watchN and s.stillN
                and (watchN-s.stillN)^2+(watchW-s.stillW)^2 > 0.04
            if shifted or not walk(t,face or 0,moving,speed,f,l,watchN,watchW) then
                newOrigin()
                s.loss = shifted and "displaced" or "step"
                if moving then s.source = "none" end
            end
            if moving or not watchN then s.stillN,s.stillW = nil,nil
            elseif not s.stillN then s.stillN,s.stillW = watchN,watchW end
            s.watchN, s.watchW = watchN, watchW
        else
            if s.t and (t - s.t > 0.35 or (n-s.n)^2+(w-s.w)^2 > (80*math.max(t-s.t,0.02))^2) then
                newOrigin()
            end
            s.n, s.w = n, w
        end
        local anchor = s.pair or (view and view.fixed)
        if anchor and (moving ~= false or blocked or anchor.map ~= s.map or (s.n-anchor.n)^2 + (s.w-anchor.w)^2 > 0.01
                or abs((face or 0)-anchor.angle) > 0.005) then losePair() end
        s.at, s.t, s.angle = t, t, face or 0
        s.why = why == "readable" and not face and "noFacing" or why
        if s.source ~= "none" then T.Remember(t, s.n, s.w, s.map) end
    end
    logProbe(s.why)
    if s.source ~= "none" then return s.n, s.w, s.map end
end

-- The marker solver is used only on maps permitting waypoints, with readable
-- player map coordinates and heading. Never disturb a personal marker here.
function I.CanNavigate()
    if (s.source ~= "unit" and s.source ~= "map") or not s.coords.x or not ns.Nav.Available()
        or s.navOff or ns.Nav.state.pending then return false end
    if ask(C_Map.CanSetUserWaypointOnMap, s.ui) ~= true then return false end
    if ns.Nav.state.ours then
        if ask(C_SuperTrack.IsSuperTrackingUserWaypoint) ~= true or ns.Nav.QuestBusy() then
            s.navOff = "untracked"
            return false
        end
    else
        if ns.Nav.UserBusy() then return false end
        if ask(C_SuperTrack.IsSuperTrackingUserWaypoint) ~= false then return false end
        if C_SuperTrack.IsSuperTrackingAnything and ask(C_SuperTrack.IsSuperTrackingAnything) ~= false then return false end
        local ok, frame = pcall(C_Navigation.GetFrame)
        if not ok or secret(frame) then s.navOff = "refused" return false end
    end
    return true
end

function I.CheckMarker(trk)
    local st, t = ns.Camera.state, GetTime()
    if st.why == "refused" or st.why == "untracked" or st.why == "userWaypoint" then
        s.navOff = st.why
    elseif ns.Nav.state.ours then
        if st.readT == t then s.noRead = nil
        else
            s.noRead = s.noRead or t
            if t - s.noRead >= 0.65 then s.navOff = "unreadable" end
        end
    else s.noRead = nil end
    if s.navOff then
        ns.Nav.Release("instance")
        ns.Camera.Reset()
        return nil
    end
    return trk
end

-- Measured camera angles survive a portal while the view is unchanged. Never
-- import a position, or read a stale cameraSavedPitch / write a SaveView slot.
function I.Observe(base, facing, zoom)
    if checkLook() or not number(facing) or not number(zoom) or not number(base.pitch) or not number(base.yaw)
        or not number(base.zoom) or abs(zoom - base.zoom) > 0.25 then view = nil return end
    local offset = (base.yaw-facing+math.pi) % (2*math.pi)-math.pi
    if abs(offset) > math.rad(3) or base.pitch < math.rad(5) or base.pitch > math.pi/2 then view = nil return end
    view = view or {}
    view.fixed,view.distance = nil,nil
    view.pitch, view.offset, view.how = base.pitch, offset, "held"
    view.target, view.body = base.target, ns.Camera.AimKey()
end

-- A known ground reticle gives a longer baseline than the feet alone. The
-- player puts its near edge at the boots, center straight ahead. The cursor
-- ray then intersects a circle of known radius about the player. Solve only
-- the forward branch. A small lateral offset of the cursor is accounted for.
local function edgePitch(base, x, y, h, radius)
    local a, b = (x-base.cx)/base.f, (y-base.cy)/base.f
    local lo, hi = math.rad(5), math.pi/2
    for i=1,32 do
        local mid = (lo+hi)/2
        local sn, cs = sin(mid), cos(mid)
        local dz = sn - b*cs
        if dz <= 0 then
            lo = mid
        else
            local forward = (h*cs + b*(base.zoom + h*sn))/dz
            local right = a*(base.zoom + forward*cs + h*sn)
            if forward > 0 and forward^2 + right^2 > radius^2 then lo = mid else hi = mid end
        end
    end
    base.target, base.yaw, base.pitch = h, 0, (lo+hi)/2
    local n, w = ns.Ground.Unproject(base, x, y, 0)
    if n and n > 0 and abs(w) < radius*0.15 and abs(sqrt(n*n+w*w)-radius) < 0.001 then
        return base.pitch
    end
end

-- From the feet alone we know K = (D+H sin(p))/cos(p) = H/q0.
-- At the second point, x = a and y = b in focal-length units. For a center
-- F yards ahead we have tan(p) = b + (H+b*K)/F, lateral = a*(K+F)*cos(p).
-- The near green edge touches the feet, so F^2+lateral^2 = R^2. This also
-- solves D when the camera has been pushed closer without changing the slider.
local function pairedView(base, x, y, height, radius, sample)
    local a, b = (x-base.cx)/base.f, (y-base.cy)/base.f
    local k = height/sample.q
    if b + sample.q < 0.01 then return end
    local forward, pitch = radius
    for i=1,8 do
        pitch = math.atan(b + (height+b*k)/forward)
        local w = a*(k+forward)*cos(pitch)
        if abs(w) > radius*0.15 then return end
        forward = sqrt(radius*radius-w*w)
    end
    local distance = k*cos(pitch)-height*sin(pitch)
    local upper = base.zoomRead and base.zoom+0.35 or 40
    if pitch < math.rad(5) or pitch > math.rad(88) or distance < 2 or distance > upper then return end
    base.zoom, base.pitch, base.target, base.yaw = distance, pitch, height, 0
    local n,w = ns.Ground.Unproject(base,x,y,0)
    if not n or n <= 0 or abs(sqrt(n*n+w*w)-radius) > 0.001 then return end
    return pitch,distance
end

local function sameView(sample, base, body)
    return not sample.invalid and sample.body == body and sample.map == s.map
        and sample.zoomRead == base.zoomRead and (not base.zoomRead or sample.zoom == base.zoom)
        and sample.f == base.f and sample.cx == base.cx and sample.cy == base.cy
end

-- Alternatively use the feet: q = (cy-y)/f = H cos(p)/(D+H sin(p)).
-- Neither method writes a preset, consumes a spell or moves the camera.
function I.RestHint()
    return (s.kind=="party" or s.kind=="raid") and I.hasMoveEvents
        and s.moving==nil and not s.controlLost and not s.looking and not s.turning and not s.dragging
end

-- Vertical offsets below screen center in UI units. For a known zoom the
-- equation above decreases monotonically from the lowest usable pitch to
-- straight down. The two-point mode measures the distance independently.
local minPitch = math.rad(5)
function I.FeetBand(base,h,scale,two)
    if not number(scale) or scale <= 0 or not number(h) or h <= 0 or not base.fovRead
        or (base.zoomRead and base.zoom < 2) then return end
    if two then
        if not base.zoomRead and not ns.Ground.CamInput.watchZoom then return end
        return 10/scale, math.min(base.cy,base.f*h/2)
    end
    if base.zoomRead then
        return 0, math.min(base.cy,base.f*h*cos(minPitch)/(base.zoom+h*sin(minPitch)))
    end
end

function I.Align(two, guide, line)
    local kind = I.Kind()
    if not kind or kind == "blocked" then ns.Notify(ns.L.ALIGN_ZONE) return end
    local base = ns.Ground.BaseCamera()
    local ok, mx, my = pcall(GetCursorPosition)
    local scale = UIParent:GetEffectiveScale()
    local h, _, body = ns.Camera.AimHeight()
    -- Refresh a motion flag that can become readable after the login scan
    -- but before a calibration key press on that very same frame.
    s.at = nil
    I.Position(kind)
    local moving = s.moving
    local targeting = ask(SpellIsTargeting)
    local function failed(reason)
        if guide and not targeting and reason == "feet" then return nil, reason end
        local hint = targeting and ns.L.ALIGN_EDGE or ns.L.ALIGN_HINT
        if not targeting and guide then
            if I.RestHint() then hint = ns.L.STOP_HINT
            elseif moving or s.turning or s.looking or s.dragging then hint = ns.L.GUIDE_STILL
            elseif moving == nil or s.source == "none" then hint = ns.L.NO_POSITION_SHORT
            elseif not base.fovRead then hint = ns.L.GUIDE_FOV
            elseif base.zoomRead and base.zoom < 2 then hint = ns.L.GUIDE_ZOOM end
        end
        ns.Notify(I.RestHint() and ns.L.STOP_HINT or hint)
    end
    -- Together the two points determine distance without a zoom read. Only
    -- permit that when both keyboard and wheel zoom can invalidate the pair.
    local pairMode = (two and not targeting) or (targeting and s.pair)
    if not base.zoomRead and (not pairMode or not ns.Ground.CamInput.watchZoom) then
        ns.Notify(ns.L.ALIGN_RETRY)
        return
    end
    if not ok or not number(mx) or not number(my) or not number(scale) or scale <= 0
        or not number(h) or h <= 0 or not base.fovRead or (base.zoomRead and base.zoom < 2)
        or moving ~= false or s.looking or s.turning or s.dragging or s.source == "none" or unsafe(IsMouselooking)
        or unsafe(SpellIsTargeting) and not targeting then return failed() end
    if abs(mx/scale-base.cx) > 32/scale or my <= 0 or my >= 2*base.cy*scale
        or guide and not targeting and not ns.InstanceGuide.WorldPoint() then return failed("feet") end
    local pitch, fixed, distance
    if targeting then
        ns.Aim.Poll()
        local hand = ns.Aim.hand
        local d = hand and hand.on and hand.id and ns.AREAS[hand.id]
        if not d or not d.aimed or hand.click or d.radius < 3 then return failed() end
        local radius = T.DefaultRadius(hand.id)
        if not number(radius) or radius < 3 then return failed() end
        if s.pair then
            fixed, s.pair = s.pair, nil
            if sameView(fixed,base,body) and fixed.h == h and GetTime()-fixed.t <= 30 then
                pitch,distance = pairedView(base,mx/scale,my/scale,h,radius,fixed)
            end
            if not distance then
                ns.Ground._notifiedAlign = nil
                ns.Notify(ns.L.ALIGN_RETRY)
                return
            end
        else
            pitch = edgePitch(base, mx/scale, my/scale, h, radius)
        end
    else
        s.pair = nil
        local gap = base.cy-my/scale
        -- Only the click guide can supply a manually adjusted line. Validate
        -- the click and the view again even when the cursor is off the line.
        if guide and not two and number(line) then gap = line end
        local q = gap/base.f
        if two then
            if q*base.f*scale < 10 or q > h/2 then return failed("feet") end
            s.pair = {q=q,zoomRead=base.zoomRead,zoom=base.zoomRead and base.zoom,f=base.f,cx=base.cx,cy=base.cy,map=s.map,n=s.n,w=s.w,
                angle=s.angle,body=body,h=h,t=GetTime()}
            view = nil
            ns.Aim.ForgetCamera()
            ns.Ground._notifiedAlign = true
            ns.Notify(ns.L.ALIGN_SECOND)
            return true
        end
        local ratio = q*base.zoom/(h*sqrt(1+q*q))
        if q < 0 or ratio > 1 then return failed("feet") end
        pitch = math.acos(ratio) - math.atan(q)
    end
    if not number(pitch) or pitch < minPitch then return failed("feet") end
    s.survey = nil
    view = {pitch=pitch, offset=0, how=fixed and "pair" or targeting and "edge" or "feet",
        fixed=fixed, distance=distance}
    ns.Aim.ForgetCamera()
    ns.Ground._notifiedLocal = true
    ns.Notify(fixed and ns.L.ALIGN_FIXED or ns.L.ALIGN_OK)
    return true
end

-- An unknown heading needs explicit confirmation that the camera is
-- behind the character. A known heading must agree with both measurements.
function I.ReadView(base,scale,confirm)
    if view or (s.kind~="party" and s.kind~="raid") then return end
    if not confirm then ns.InstanceView.Poll(base,scale) end
    local pitch,yaw=ns.InstanceView.Reading(base,scale)
    if not pitch or s.relative and not confirm then return end
    local offset=s.relative and 0 or (yaw-s.angle+math.pi)%(2*math.pi)-math.pi
    if abs(offset)>math.rad(3) then s.rays="offAxis" return end
    view={pitch=pitch,offset=offset,how="rays"}
    s.survey=nil
    s.rays="used"
    ns.Aim.ForgetCamera()
    if confirm then ns.Notify(ns.L.ALIGN_OK) end
    return true
end

function I.Camera(base)
    if not view or not base.fovRead or (not view.fixed and (not base.zoomRead or base.zoom < 2)) or s.looking or s.turning
        or s.dragging or not s.angle or unsafe(IsMouselooking) then return end
    local h, _, body = ns.Camera.AimHeight()
    if view.fixed then
        if not sameView(view.fixed, base, body) or h ~= view.fixed.h then losePair() return end
        base.zoom, base.fixedDistance = view.distance, not base.zoomRead
    end
    if body == view.body and number(view.target) then h = view.target end
    if not number(h) or h <= 0 then return end
    base.pitch, base.yaw, base.target = view.pitch, s.angle + view.offset, h
    base.pn, base.pw = s.n, s.w
    return view.how
end

-- A user can point out a lost totem without recasting it. Only an actual
-- personal cast in a still occupied slot qualifies. Never relocate a circle
-- still in our frame, retime the spell or create a synthetic slot.
local function lostTotem(slot)
    local reg = T.active[slot]
    if not reg or reg.area or reg.test or reg.guess or not reg.spell or not reg.level or reg.level ~= s.level
        or (reg.n and reg.map == s.map) or (reg.expires and reg.expires <= GetTime()) then return end
    if not InCombatLockdown() and GetTotemInfo then
        local ok, have, _, start, dur, _, _, id = pcall(GetTotemInfo, slot)
        if not ok or secret(have) or not have or not number(start) or not number(dur) or dur <= 0
            or start+dur <= GetTime() or not number(id) or id ~= reg.spell then return end
        -- Recasting the same rank also replaces the physical totem.
        if reg.slotStart and abs(reg.slotStart-start) > 0.05 then return end
        return reg, start
    else
        local ok, empty = pcall(T.IsSlotEmpty,slot)
        if not ok or empty ~= false then return end
    end
    return reg
end

I.LostTotem = lostTotem

function I.RecoveryHint()
    if not s.level or s.source=="none" or s.moving~=false or s.turning or s.looking or s.dragging then return end
    for i=1,4 do
        if lostTotem(i) then return view and ns.L.STATUS_ANCHOR or ns.L.STATUS_ALIGN end
    end
end

function I.Anchor(arg, guide, expected)
    local kind = I.Kind()
    if not kind or kind == "blocked" then ns.Notify(ns.L.ALIGN_ZONE) return end
    local function fail() ns.Notify(ns.L.ANCHOR_HINT) end
    if not ns.db.ground.enabled or not (arg=="" or arg:match("^[1-4]$")) then return fail() end
    s.at = nil
    local pn,pw,map = I.Position(kind)
    if not pn or s.moving ~= false or s.turning or s.looking or s.dragging or s.pair
        or unsafe(SpellIsTargeting) or ns.Aim.Wants() then return fail() end
    local slot,reg
    for i=1,4 do
        if arg=="" or i==tonumber(arg) then
            local r = lostTotem(i)
            if r then
                if reg then
                    if guide then return nil, "choose" end
                    ns.Notify(ns.L.ANCHOR_CHOOSE)
                    return
                end
                slot,reg = i,r
            end
        end
    end
    if not reg or expected and reg ~= expected then return fail() end
    local G = ns.Ground
    local base = G.BaseCamera()
    if not I.Camera(base) then
        if guide then return nil, "feet", slot end
        ns.Notify(ns.L.ALIGN_HINT)
        return
    end
    if guide and not ns.InstanceGuide.WorldPoint() then return nil, "base", slot end
    local ok,x,y = pcall(GetCursorPosition)
    local scale = UIParent:GetEffectiveScale()
    if not ok or not number(x) or not number(y) or not number(scale) or scale<=0
        or x<=0 or y<=0 or x>=2*base.cx*scale or y>=2*base.cy*scale then return fail() end
    local function badPoint()
        if guide then return nil, "base", slot end
        return fail()
    end
    local n,w = G.Unproject(base,x/scale,y/scale,0)
    if not number(n) or not number(w) or n*n+w*w > 45^2 then return badPoint() end
    -- For a nearby totem selected in the guide, check the whole cursor
    -- pixel against the 0.2 yd limit. The farthest point of this projected
    -- quadrilateral is a corner. Apply offsets before converting to UI units.
    -- Keep a full pixel of headroom for distant or unconfirmed clicks.
    local function precise(dx,dy)
        local n2,w2 = G.Unproject(base,(x+dx)/scale,(y+dy)/scale,0)
        return number(n2) and number(w2) and (n2-n)^2+(w2-w)^2 <= 0.2^2
    end
    if guide and expected and n*n+w*w <= 5^2 then
        for dx=-0.5,0.5 do
            for dy=-0.5,0.5 do
                if not precise(dx,dy) then return badPoint() end
            end
        end
    elseif not precise(0,1) then return badPoint() end
    reg.n,reg.w,reg.map = pn+n,pw+w,map
    I.Placed(slot,map)
    s.marked = true
    ns.Notify(ns.L.ANCHOR_OK:format(ns.L.ELEMENT[slot]))
    return true
end

-- No names, IDs, positions, distances, cursor or timestamps. Keep only
-- permission states and the last camera mode used in each instance type.
function I.Note(mode)
    if s.kind ~= "party" and s.kind ~= "raid" then return end
    local d = last[s.kind] or {}
    last[s.kind] = d
    d.source, d.input, d.metric = s.source or "none", s.input or "-", s.metric or "-"
    d.unit, d.map, d.reason = s.unit, s.coords and s.coords.x ~= nil, s.why
    d.facing, d.motion, d.speed = not s.relative, s.moving ~= nil, s.speed
    d.nav, d.loss, d.eventOnly = s.navOff or "-", s.loss or "-", s.eventOnly
    d.extended = s.extended
    d.marked, d.rays = s.marked, s.rays
    if mode == "nav" then d.camera = "marker"
    elseif mode == "instance" and view then d.camera = view.how
    elseif mode == "noPosition" or mode == "noAnchor" or not view then d.camera = "none" end
end

local function yn(v) return v and "yes" or "no" end
function I.Report(lines)
    for _,kind in ipairs({"party","raid"}) do
        local d = last[kind]
        if d then
            lines[#lines+1] = string.format(
                "%s: position=%s unit=%s map=%s facing=%s motion=%s speed=%s camera=%s unitRead=%s guide=%s navStop=%s lastLoss=%s lastStep=%s metric=%s longStep=%s marked=%s viewScan=%s",
                kind,d.source,yn(d.unit),yn(d.map),yn(d.facing),d.eventOnly or yn(d.motion),yn(d.speed),d.camera or "-",
                d.reason or "-",s.kind==kind and ns.InstanceGuide.mode or "-",d.nav,d.loss,d.input,d.metric,yn(d.extended),yn(d.marked),d.rays or "-")
        end
    end
end

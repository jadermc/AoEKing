-- The ground circles while you and the camera move (Camera.lua). The loop keeps the game's own order: the addon
-- reads what the LAST picture showed, and what it draws is seen on the NEXT one. On every frame the drawn
-- outline is compared with where the same points of the ground really are in that picture.
-- MEASURE=1 prints the numbers without checking them; OLD=1 does it with the old tracker (Track.lua);
-- TRACE=1 prints every frame, SEED=<n> takes other random numbers, TOLD=<how> lets the marker speak up before the
-- picture (see start).
return function(test, setup, M, current, cast, visibleCount, eq, near, truthy, out)
    local pi, rad, floor, abs, sqrt = math.pi, math.rad, math.floor, math.abs, math.sqrt
    local sin, cos, min, max = math.sin, math.cos, math.min, math.max
    local W, H = 1920, 1080
    local MEASURE, TRACE = os.getenv("MEASURE"), os.getenv("TRACE")
    local SEED = tonumber(os.getenv("SEED") or "") or 413
    local TOLD = os.getenv("TOLD")

    -- the same "random" numbers on every computer
    local seed = 1
    local function rnd() seed = seed * 16807 % 2147483647 return seed / 2147483647 end
    local function gauss() return sqrt(-2 * math.log(rnd())) * cos(2 * pi * rnd()) end

    -- A picture of the game: c = { yaw, pitch, dist, ht = aim height, f, n, w, z = your feet }. Where a point of
    -- the world is on it, in pixels, y upwards. Written here again on purpose, not taken from the addon.
    local function project(c, n, w, z)
        local dn, dw, up = n - c.n, w - c.w, z - c.z - c.ht
        local ahead, right = dn * cos(c.yaw) + dw * sin(c.yaw), dn * sin(c.yaw) - dw * cos(c.yaw)
        local depth = c.dist + ahead * cos(c.pitch) - up * sin(c.pitch)
        if depth < 0.3 then return nil end
        return W / 2 + c.f * right / depth, H / 2 + c.f * (ahead * sin(c.pitch) + up * cos(c.pitch)) / depth
    end
    local function onScreen(x, y) return x and x > 0 and x < W and y > 0 and y < H end

    -- ------------------------------------------------------------------------------------------------
    -- The world. o: zoom, pitch (degrees), yaw, facing, n, w = you (the totem stands at 0, 0), fps,
    -- ht = the real aim height, saved = the one in the settings (false: none yet), fov, stretch = real
    -- distance / wanted distance, rounded = only the rounded position exists, noise, late = a moved pin shows
    -- one picture later, thought = the addon believes that it does, totems = more than one, zoomSpeed,
    -- mouse = its reports per second, limit = something in the way of the camera from the start,
    -- reel = how far the zoom has got at the start, told = what a frame that hangs on the marker hears of the coming
    -- picture: nil nothing at all, "once", "twice" (the old place first), "parked" (nothing when the pin was moved
    -- in this frame), "old" (only the place of the picture before)
    -- ------------------------------------------------------------------------------------------------
    local function start(o)
        seed = o.seed or SEED
        if o.told == nil then o.told = TOLD end
        M.falling, M.form, M.mounted = false, nil, nil
        JumpOrAscendStart = not o.noJumpKey and function() end or nil
        IsFalling = function() if o.secret then return M.Secret() end return M.falling end
        GetShapeshiftFormID = function() return M.form end
        setup()
        local ns = current()
        UnitPosition = function(u)
            local p = M.positions[u]
            if p then return floor(p[1] * 10 + 0.5) / 10, floor(p[2] * 10 + 0.5) / 10, 0, p[3] end
        end
        if not o.rounded then
            CreateVector2D = function(x, y) return { x = x, y = y, GetXY = function(s) return s.x, s.y end } end
            C_Map.GetWorldPosFromMapPos = function(_, v)
                return 1, CreateVector2D((0.5 - v.y) * M.mapH, (0.5 - v.x) * M.mapW)
            end
        end
        if o.zoomSpeed then M.cvars.cameraZoomSpeed = tostring(o.zoomSpeed) end
        M.navOn = true
        ns.db.ground.aimHeight = o.saved == nil and 2.234 or o.saved or nil
        if os.getenv("OLD") then ns.db.ground.oldTracker = true end
        for id, slot in pairs(o.totems or { [8075] = 2 }) do cast(slot, id) end
        local w = { o = o, t = 0, fps = o.fps or 60, n = o.n or 0, w = o.w or 0, z = 0, zoom = o.zoom or 35,
            yaw = o.yaw or 0.3, pitch = rad(o.pitch or 35), ht = o.ht or 2.25, noise = o.noise or 0.015 }
        w.facing = o.facing or w.yaw
        w.f = H / 2 / math.tan(rad(90 * (o.fov or 0.599)) / 2)
        w.reel = o.reel or w.zoom
        w.limit = o.limit
        w.dist = min(w.reel * (o.stretch or 1.0035), o.limit or 1e9)
        if o.thought then ns.Camera.late = true end
        w.shown = { yaw = w.yaw, pitch = w.pitch, dist = w.dist, ht = w.ht, f = w.f, n = w.n, w = w.w, z = 0, facing = w.facing }
        return w, ns
    end

    local function stop()
        JumpOrAscendStart, IsFalling, GetShapeshiftFormID, CreateVector2D, C_Map.GetWorldPosFromMapPos = nil, nil, nil, nil, nil
        M.falling, M.form, M.mounted, M.mouse, M.mouselook, M.navValid, M.navClamped = false, nil, nil, {}, false, true, false
        M.worldMapShown, M.navAnchorError = false, nil
        time = nil
    end

    local function press(button, down)
        if (M.mouse[button] or false) == down then return end
        M.mouse[button] = down or nil
        if button == "LeftButton" then
            if down then CameraOrSelectOrMoveStart() else CameraOrSelectOrMoveStop() end
        else
            M.mouselook = down
            if down then TurnOrActionStart() else TurnOrActionStop() end
        end
    end

    -- The game puts its marker where the picture it is about to draw has the pin: there the next frame reads it.
    local function marker(w)
        w.dt = w.nextdt or max(0.3, 1 + 0.08 * gauss()) / w.fps
        local seen = w.shown
        local pn, pw = M.PinWorld()
        if w.o.late then pn, pw, w.pn, w.pw = w.pn, w.pw, pn, pw end
        local x, y
        if pn then x, y = project(seen, pn, pw, seen.z) end
        M.navValid, M.navClamped = pn ~= nil and not w.blind, false
        if not M.navFrame then return end
        if x and x > 15 and x < W - 15 and y > 15 and y < H - 15 then
            M.navFrame._cx, M.navFrame._cy = x + w.noise * gauss(), y + w.noise * gauss()
        else
            M.navClamped, M.navFrame._cx, M.navFrame._cy = true, 0, 0
        end
    end

    -- One frame: w.L, w.R = mouse buttons, w.limit = something in the way of the camera, w.blind = the pin cannot
    -- be read, w.key = the jump key, w.up = in the air, w.stun
    local function frame(w, move)
        if not w.dt then marker(w) end
        local dt, seen = w.dt, w.shown
        w.t = w.t + dt
        -- the world moves on
        local yaw, pitch = w.yaw, w.pitch
        if move then move(w.t, dt, w) end
        local part = 1
        if w.o.mouse then part = max(0, 1 - (w.t - floor(w.t * w.o.mouse) / w.o.mouse) / dt) end
        -- a slow mouse has not told everything yet, or nothing at all in this frame
        if part > 0 then yaw, pitch = yaw + (w.yaw - yaw) * part, pitch + (w.pitch - pitch) * part else yaw, pitch = seen.yaw, seen.pitch end
        if w.R and not w.stun then w.facing = yaw end
        local step = (w.o.zoomSpeed or 20) * dt
        w.reel = w.reel + max(-step, min(step, w.zoom - w.reel))
        local want = w.reel * (w.o.stretch or 1.0035)
        w.dist = min(want, w.dist + 20 * dt, w.limit or 1e9)
        press("LeftButton", w.L and true or false)
        press("RightButton", w.R and true or false)
        w.shown = { yaw = yaw, pitch = pitch, dist = w.dist, ht = w.ht, f = w.f, n = w.n, w = w.w, z = w.z,
            facing = w.facing, up = w.up }
        -- your position and your facing are those of the picture that is being made now
        M.positions.player = { w.n, w.w, 1 }
        if w.facing ~= w.last then w.last, w.off = w.facing, M.mouselook and (w.o.facingNoise or 0.0001) * gauss() or 0 end
        M.facing = (w.facing + w.off) % (2 * pi)
        M.falling = w.up or false
        M.zoom = w.zoom
        M.Advance(dt)
        if w.key then w.key = nil JumpOrAscendStart() end
        local told, pins = w.o.told, M.navSetCount
        M.Update(AoEKingGround, dt)
        if told == "twice" or told == "old" then M.Layout() end
        marker(w)
        if told == "once" or told == "twice" or told == "parked" and pins == M.navSetCount then M.Layout() end
    end

    -- how far the drawn outline of one totem is from the ground: worst, mean, points drawn, points to be seen
    local function offBy(w, slot)
        local ns = current()
        local reg, d = ns.Tracker.active[slot], ns.Ground._drawings["e" .. slot]
        local lines = d and d.lines or {}
        local count = ns.Ground.SECTORS -- same world-space checkpoints regardless of refinement
        local worst, sum, n, visible = 0, 0, 0, 0
        for k = 1, count do
            local a = 2 * pi * k / count
            local x, y = project(w.shown, reg.n + reg.radius * cos(a), reg.w + reg.radius * sin(a), 0)
            if onScreen(x, y) then
                visible = visible + 1
                local ln = lines[k]
                if ln and ln:IsShown() and ln._end then
                    local e = sqrt((x - ln._end[1]) ^ 2 + (y - ln._end[2]) ^ 2)
                    worst, sum, n = max(worst, e), sum + e, n + 1
                end
            end
        end
        return worst, n > 0 and sum / n or 0, n, visible
    end

    -- Runs a scenario; o.seconds long, measured from o.settle on. Counts the frames without the circle, the
    -- error of the others and what the pin did.
    local function run(o, move, each)
        local w, ns = start(o)
        local r = { worst = 0, mean = 0, n = 0, hidden = 0, far = 0, writes = 0, path = 0, hops = 0, w = w, ns = ns }
        local settle = o.settle or 0.5
        local ln, lw, writes
        while w.t < (o.seconds or 4) do
            frame(w, move)
            local worst, mean, n, visible = offBy(w, o.slot or 2)
            if n > 0 and not r.first then r.first = w.t end
            if TRACE then
                local st, c, pn, pw = ns.Camera.state, w.shown, M.PinWorld()
                local p = st.shown or {}
                out(string.format("%.3f %-9s %-9s off %6.1f  yaw %7.2f (%+6.2f) pitch %6.2f (%+6.2f) dist %5.2f (%+5.2f) aim %.2f (%+.2f) pin %+6.1f %+6.1f %s%s views %d surprises %d",
                    w.t, tostring(ns.Ground._mode), tostring(st.how or st.reason), n > 0 and worst or -1,
                    math.deg(c.yaw), math.deg(((p.yaw or 0) - c.yaw + pi) % (2 * pi) - pi), math.deg(c.pitch), math.deg((p.pitch or 0) - c.pitch),
                    c.dist, (p.dist or 0) - c.dist, c.ht, (p.ht or 0) - c.ht, (pn or 0) - c.n, (pw or 0) - c.w,
                    ns.Camera.late and "LATE " or "", M.navClamped and "OFFSCREEN" or "", #(st.bank or {}), ns.Camera.stats.surprise or 0))
            end
            if w.t > settle then
                writes = writes or M.navSetCount
                r.n = r.n + 1
                if visible >= 3 and n == 0 then r.hidden = r.hidden + 1 end
                if n > 0 then
                    if worst > r.worst then r.worst, r.at = worst, w.t end
                    if worst > 40 then r.far = r.far + 1 end
                    r.mean = r.mean + mean
                end
                local pn, pw = M.PinWorld()
                if ln and pn then
                    local q = sqrt((pn - ln) ^ 2 + (pw - lw) ^ 2)
                    r.path, r.hops = r.path + q, r.hops + (q > 1 and 1 or 0)
                end
                ln, lw = pn, pw
                if each then each(w.t, w, ns, worst, n) end
            end
        end
        local s = w.t - settle
        r.mean, r.writes, r.path, r.hops = r.mean / max(1, r.n - r.hidden), (M.navSetCount - writes) / s, r.path / s, r.hops / s
        return r
    end

    local function report(name, r)
        out(string.format("        %-41s off by %.1f px on average, %.1f at most, %d of %d frames over 40; %d hidden, first after %.2f s; pin %.1f writes, %.1f yd, %.1f hops a second",
            name, r.mean, r.worst, r.far, r.n, r.hidden, r.first or -1, r.writes, r.path, r.hops))
    end

    -- limits: mean, worst, far (frames more than 40 pixels off), hidden frames (these two: 0 unless given),
    -- first = when the first circle must be there (0.2 s; longer when something has to be measured before)
    local function check(name, r, o)
        report(name, r)
        if MEASURE then return r end
        truthy(r.n > 60, "enough frames")
        truthy(r.first and r.first < (o.first or 0.2), "the circle appears at once: " .. tostring(r.first))
        truthy(r.hidden <= (o.hidden or 0), string.format("%d frames without the circle", r.hidden))
        truthy(r.mean < o.mean, string.format("%.2f px off on average (limit %.1f)", r.mean, o.mean))
        truthy(r.worst < o.worst, string.format("%.1f px off after %.2f s (limit %.1f)", r.worst, r.at or 0, o.worst))
        truthy(r.far <= (o.far or 0), string.format("%d frames more than 40 px off (limit %d)", r.far, o.far or 0))
        return r
    end

    local function case(name, fn)
        test("beta9 circles: " .. name, function()
            local ok, err = pcall(fn)
            stop()
            if not ok then error(err, 0) end
        end)
    end

    -- ------------------------------------------------------------------------------------------------
    -- Camera moves
    -- ------------------------------------------------------------------------------------------------
    local function wrap(a) return (a + pi) % (2 * pi) - pi end
    local function go(w, dt, dir, speed)
        w.n, w.w = w.n + (speed or 7) * dt * cos(dir), w.w + (speed or 7) * dt * sin(dir)
    end

    -- A character between two totems, panning in bursts and stopping
    -- abruptly with the mouse still held. Vary the view and frame rate.
    for _, fps in ipairs({30, 60, 120}) do
        for _, stepped in ipairs({false,true}) do
            local name = ("two circles, %s at %d fps"):format(stepped and "steps" or "braking",fps)
            case(name, function()
                local o = {fps=fps, zoom=29, pitch=32, saved=2.252, ht=2.252, n=-7, w=4,
                    seconds=6, settle=1, totems={[8227]=1,[8512]=4}, slot=4}
                local rebound, held, samples, last, previous, before = 0,0,0
                local r=run(o,function(t,dt,w)
                    w.L = t>0.8
                    local s=max(0,t-1)
                    local i=floor(s/0.62)
                    local u=min(1,(s-i*0.62)/0.345)
                    if stepped then u=floor(u*5)/5 end
                    local a=(i%2==0 and u or 1-u)
                    w.yaw=0.3+rad(85)*a
                    w.pitch=rad(32+26*a)
                end,function(t,w,ns,worst,n)
                    local view=ns.Camera.state.shown
                    if view and n>0 and previous and before and previous.pitch==w.pitch and before.pitch==w.pitch then
                        local jump=abs(view.pitch-last.pitch)*w.f
                        rebound=max(rebound,jump)
                        held=held+jump
                        samples=samples+1
                    end
                    last,before,previous=view,previous,w.shown
                end)
                report(name,r)
                out(("          held pitch motion: max %.2f mean %.2f frames %d"):format(rebound,held/max(1,samples),samples))
            end)
        end
    end

    -- the wild swing of the older tests: up to 360 degrees a second, tilting at the same time
    local function swing(o)
        local y0, p0 = rad(o.angle or 11), rad(o.pitch or 35)
        return function(t, _, w)
            t = max(0, min(o.stop or 99, t) - (o.early and 0 or 1))
            w.L = t > 0 and w.t < (o.stop or 99)
            if o.steps then t = floor(t * 10) / 10 end
            w.yaw = y0 + rad(o.wide or 95) * sin(3.8 * t)
            w.pitch = p0 + rad(o.amp or 24) * sin(5.2 * t)
        end
    end

    -- a slow, even orbit
    local function orbit(speed, tilt, button)
        return function(t, dt, w)
            w[button or "L"] = t > 0.4
            if t <= 0.4 then return end
            w.yaw = w.yaw + rad(speed) * dt
            w.pitch = rad((w.o.pitch or 35) + (tilt or 0) * sin(1.3 * (t - 0.4)))
        end
    end

    -- a fight: running between points around the totem with quick turns, now and then standing and looking around
    local function fight(o)
        o = o or {}
        return function(t, dt, w)
            local k = floor(t / 0.9)
            if k ~= w.k then
                w.k, w.stand = k, k % 4 == 3
                local a, q = 2 * pi * rnd(), 3 + (o.reach or 15) * rnd()
                w.turn = wrap(math.atan2(q * sin(a) - w.w, q * cos(a) - w.n) - w.yaw)
                w.tilt = rad((o.low or 22) + ((o.high or 48) - (o.low or 22)) * rnd()) - w.pitch
            end
            local function part(x) x = max(0, min(1, x / 0.5)) return x * x * (3 - 2 * x) end
            local u = part(t - k * 0.9) - part(t - dt - k * 0.9)
            w.yaw, w.pitch = w.yaw + w.turn * u, w.pitch + w.tilt * u
            w.R, w.L = not w.stand, w.stand
            if not w.stand then
                w.facing = w.yaw
                go(w, dt, w.facing)
            end
            if o.also then o.also(t, dt, w) end
        end
    end

    -- mean, worst (UI pixels) and far (pictures with more than 40): a good third more than the worst of nine runs
    -- with other random numbers. The largest errors last one picture: a sudden, very fast start of a turn.
    for _, o in ipairs({
        { "swing, totem 14 yd ahead", mean = 3.8, worst = 90, far = 4, n = -14 },
        { "swing, 30 frames a second", mean = 11.4, worst = 170, far = 4, n = -14, fps = 30 },
        { "swing, 120 frames a second", mean = 2.1, worst = 65, far = 3, n = -14, fps = 120 },
        { "swing before anything was read", mean = 3.9, worst = 20, far = 0, n = -14, early = true },
        { "swing next to the totem", mean = 4.1, worst = 115, far = 4, n = -3 },
        { "swing on the totem", mean = 4.1, worst = 110, far = 4, n = -0.5 },
        { "swing, totem beside you", mean = 3.4, worst = 130, far = 3, n = -14, angle = 85 },
        { "swing, totem behind you", mean = 3.4, worst = 125, far = 4, n = -14, angle = 180 },
        { "swing, close camera", mean = 5.6, worst = 165, far = 4, n = -8, zoom = 15 },
        { "swing, far camera", mean = 3.8, worst = 85, far = 3, n = -14, zoom = 39 },
        { "sudden stops", mean = 3.1, worst = 95, far = 4, n = -14, stop = 2.6 },
        { "sudden stops next to the totem", mean = 3.5, worst = 115, far = 4, n = -3, stop = 2.6 },
        { "mouse steps of 100 ms", mean = 36.8, worst = 600, far = 115, n = -14, steps = true, wide = 30, amp = 8 },
        { "noisy readings", mean = 5.2, worst = 120, far = 4, n = -14, noise = 0.3 },
        { "no aim height yet", mean = 3.7, worst = 90, far = 3, n = -14, saved = false },
        { "swing, a moved pin shows a picture later", first = 0.45, mean = 3.7, worst = 80, far = 3, n = -14, late = true },
        { "swing, slow mouse, 60 fps", mean = 9.5, worst = 165, far = 13, n = -14, mouse = 125 },
        { "swing, slow mouse, 144 fps", mean = 6.6, worst = 360, far = 7, n = -14, mouse = 125, fps = 144 },
        { "swing, slow mouse, 240 fps", mean = 8.7, worst = 470, far = 10, n = -14, mouse = 125, fps = 240 },
    }) do
        case(o[1], function()
            o.yaw = rad(o.angle or 11)
            check(o[1], run(o, swing(o)), o)
        end)
    end

    -- What the recording of December 23, 2026 (33 pictures a second) taught: only the pin is a picture late. Your
    -- position and your facing are already those of the picture being made. With the right button held the facing
    -- is the camera, so nothing has to be guessed. The camera of beta10 treated all three as late.
    local function flick(t, dt, w) -- the right button: eight sudden turns, still in between
        local k = floor(t / 0.5)
        if k ~= w.k then w.k, w.turn = k, (k % 2 == 0 and 1 or -1) * rad(50 + 60 * rnd()) end
        w.R = t > 0.4
        if w.R and t % 0.5 < 0.2 then w.yaw = w.yaw + w.turn * dt / 0.2 end
        w.facing = w.R and w.yaw or w.facing
    end
    for _, o in ipairs({
        { "timing: sudden turns with the right button", mean = 1.5, worst = 10, move = flick },
        { "timing: sudden turns with the right button while running", mean = 1.6, worst = 10, n = 0, move = function(t, dt, w) flick(t, dt, w) go(w, dt, w.facing) end },
        { "timing: turning, running sideways", mean = 1.3, worst = 10, n = 0, move = function(t, dt, w)
            w.R, w.yaw = true, w.yaw + 3 * cos(2.5 * t) * dt
            go(w, dt, w.yaw + pi / 2)
        end },
        { "timing: running and jumping in a turn", mean = 2.8, worst = 14, n = 0, move = function(t, dt, w)
            w.R, w.yaw = true, w.yaw + 2 * cos(2 * t) * dt
            go(w, dt, w.yaw)
            local u = t % 1.4 - 0.5
            w.key = u >= 0 and not w.up and u < 0.1 or nil
            w.up = u >= 0 and u < 0.8
            w.z = w.up and max(0, 7.96 * u - 9.95 * u * u) or 0
        end },
        { "timing: the keyboard turns you", mean = 1.6, worst = 10, move = function(t, dt, w)
            if t % 1.5 > 0.7 then w.yaw = w.yaw + pi * dt end
            w.facing = w.yaw
        end },
        { "timing: the wheel while you run and turn", mean = 1.8, worst = 28, n = 0, seconds = 6, move = function(t, dt, w)
            w.R, w.yaw, w.zoom = true, w.yaw + 1.5 * cos(2 * t) * dt, floor(t) % 2 == 0 and 35 or 20
            go(w, dt, w.yaw)
        end },
        -- in and, once the circles have settled again, out: the second time the camera distance is already set free
        { "timing: the wheel twice, standing and looking around", mean = 1.6, worst = 10, seconds = 7, move = function(t, dt, w)
            w.L, w.yaw = true, w.yaw + rad(50) * cos(1.1 * t) * dt
            w.zoom = t > 1.5 and t < 4.5 and 20 or 39
        end, zoom = 39 },
        { "timing: the wheel twice, running straight", mean = 1.6, worst = 10, seconds = 7, move = function(t, dt, w)
            w.zoom = t > 1.5 and t < 4.5 and 20 or 39
            go(w, dt, w.facing)
        end, zoom = 39 },
    }) do
        o.fps, o.n = 33, o.n or -10
        case(o[1], function() check(o[1], run(o, o.move), o) end)
    end

    for _, o in ipairs({
        { "standing still", mean = 1.8, worst = 10, far = 0, move = function() end },
        { "slow orbit", mean = 2.0, worst = 10, far = 0, move = orbit(40, 8) },
        { "half a turn a second", mean = 2.0, worst = 10, far = 0, move = orbit(180, 8) },
        { "slow orbit, seen from above", mean = 1.6, worst = 10, far = 0, pitch = 84, move = orbit(60, 5) },
        { "slow orbit near the ground", mean = 2.7, worst = 10, far = 0, pitch = 8, move = orbit(60, 5) },
        { "running and turning", mean = 1.6, worst = 10, far = 0, n = 0, move = function(t, dt, w)
            w.R = true
            w.yaw, w.pitch = w.yaw + 1.7 * cos(1.3 * t) * dt, rad(35 + 12 * sin(1.1 * t))
            go(w, dt, w.yaw)
        end },
        { "running, only the rounded position", mean = 2.0, worst = 10, far = 0, n = 0, rounded = true, move = function(t, dt, w)
            w.R = true
            w.yaw = w.yaw + 0.6 * cos(1.3 * t) * dt
            go(w, dt, w.yaw)
        end },
        { "turning with the keyboard", mean = 3.0, worst = 70, far = 6, n = -10, move = function(t, dt, w)
            if t % 1.5 > 0.7 then w.yaw = w.yaw + pi * dt end
            w.facing = w.yaw
        end },
        { "fight", mean = 3.4, worst = 30, far = 0, seconds = 6, move = fight() },
        { "fight, 30 frames a second", mean = 10.9, worst = 85, far = 18, seconds = 6, fps = 30, move = fight() },
        { "fight, four totems", mean = 3.4, worst = 30, far = 0, seconds = 6, totems = { [8190] = 1, [8075] = 2, [5394] = 3, [999001] = 4 }, move = fight() },
        { "fight, close camera", mean = 4.8, worst = 30, far = 0, seconds = 6, zoom = 14, move = fight({ reach = 6 }) },
        { "fight, wrong aim height saved", mean = 3.1, worst = 30, far = 0, seconds = 6, saved = 3.1, move = fight() },
        { "fight, wider field of view", mean = 14.9, worst = 95, far = 42, seconds = 6, fov = 0.615, move = fight() },
        { "fight, camera 1 % closer than asked", mean = 10.0, worst = 40, far = 0, seconds = 6, stretch = 0.99, move = fight() },
        { "fight, a moved pin shows a picture later", first = 0.45, mean = 3.8, worst = 60, far = 6, hidden = 6, seconds = 6, late = true, move = fight() },
        { "standing, a moved pin shows a picture later", first = 0.45, mean = 1.8, worst = 10, far = 0, late = true, move = function() end },
        { "slow orbit, a moved pin shows a picture later", first = 0.45, mean = 1.8, worst = 10, far = 0, late = true, move = orbit(40, 8) },
        { "fight, slow mouse, 144 fps", mean = 5.2, worst = 80, far = 22, seconds = 6, fps = 144, mouse = 125, move = fight() },
        { "fight, wheel", mean = 8.6, worst = 80, far = 9, seconds = 6, move = fight({ also = function(t, _, w) w.zoom = floor(t) % 2 == 0 and 35 or 20 end }) },
        { "fight, fast wheel", mean = 9.0, worst = 105, far = 36, seconds = 6, zoomSpeed = 50, move = fight({ also = function(t, _, w) w.zoom = floor(t) % 2 == 0 and 35 or 20 end }) },
        { "standing, a wall pulls the camera in", mean = 8.6, worst = 265, far = 25, move = function(t, dt, w)
            orbit(50)(t, dt, w)
            w.limit = 35 - 16 * max(0, sin(2 * (t - 1)))
        end },
        { "fight, a wall behind the camera", mean = 6.3, worst = 590, far = 9, seconds = 6, move = fight({ also = function(t, _, w)
            w.limit = t > 1.5 and t < 4 and 22 or nil
        end }) },
        { "a wall lets the camera go while nobody touches it", mean = 2.3, worst = 40, far = 0, seconds = 6, limit = 22, move = function(t, dt, w)
            if t < 1.5 then orbit(50)(t, dt, w) else w.L = false end
            w.limit = t < 3 and 22 or nil
        end },
        { "the view turns on its own in front of a wall", mean = 6.3, worst = 470, far = 2, seconds = 6, move = function(t, dt, w)
            w.limit = t > 1 and 20 or nil
            if t > 2.5 and t < 3.5 then w.yaw = w.yaw + 0.8 * dt end
        end },
        { "the view jumps in front of a wall", mean = 10.5, worst = 1550, far = 4, seconds = 6, move = function(t, dt, w)
            w.limit = t > 1 and 20 or nil
            if t > 2.5 and not w.done then w.done, w.yaw, w.pitch = true, w.yaw + 1.6, rad(50) end
        end },
        { "the view jumps by half a turn, a wall close behind you", mean = 10.8, worst = 460, far = 12, hidden = 32, zoom = 15, seconds = 6, move = function(t, dt, w)
            w.limit = t > 1 and 6 or nil
            if t > 2.5 and not w.done then w.done, w.yaw = true, w.yaw + 3.1 end
        end },
        { "into first person and back", mean = 5.9, worst = 40, far = 0, zoom = 12, pitch = 15, seconds = 5, move = function(t, dt, w)
            orbit(30)(t, dt, w)
            w.zoom = t > 1 and t < 2.8 and 0 or 12
        end },
        { "stunned with the mouse held", mean = 2.0, worst = 15, far = 0, n = -8, seconds = 5, move = function(t, dt, w)
            w.R, w.stun = t > 0.4, t > 1.5 and t < 3
            if w.R then w.yaw = w.yaw + 1.2 * cos(1.5 * t) * dt end
            if not w.stun then go(w, dt, w.facing, 4) end
        end },
        { "a saved view", mean = 18.8, worst = 1325, far = 4, seconds = 3, move = function(t, dt, w)
            if t > 1.5 and not w.done then w.done, w.yaw, w.pitch, w.zoom, w.reel = true, 2.1, rad(52), 21, 21 end
        end },
    }) do
        case(o[1], function() check(o[1], run(o, o.move), o) end)
    end

    -- Four seconds of a camera as it moved in the real game (running, with the right button held): yaw and
    -- pitch in tenths of a degree, position in hundredths of a yard from the totem, 20 times a second
    local PATH = [[
        284 655 -1416 2551 284 655 -1405 2588 283 655 -1393 2630 282 656 -1381 2669 282 656 -1375 2689
        282 656 -1366 2721 284 657 -1355 2755 261 636 -1344 2791 199 599 -1332 2824 127 561 -1321 2858
        61 529 -1313 2893 31 515 -1316 2925 9 501 -1316 2960 -12 485 -1317 2998 -23 476 -1315 3035
        -23 476 -1315 3057 -33 469 -1312 3102 -37 466 -1311 3129 -41 463 -1308 3169 -43 461 -1305 3206
        -45 459 -1303 3239 -51 455 -1300 3267 -55 453 -1295 3319 -55 453 -1292 3358 -55 453 -1289 3391
        -55 453 -1286 3423 -55 453 -1283 3455 -55 453 -1280 3483 -55 453 -1277 3517 -55 453 -1273 3558
        -55 453 -1270 3583 -55 453 -1267 3616 -55 453 -1263 3657 -55 453 -1259 3698 -55 453 -1255 3736
        -55 453 -1253 3761 -55 453 -1249 3798 -55 453 -1247 3828 -55 453 -1243 3869 -55 453 -1238 3912
        -55 453 -1236 3939 -55 453 -1232 3974 -55 453 -1228 4025 -55 453 -1224 4056 -55 453 -1222 4086
        -55 453 -1218 4124 -55 453 -1215 4153 -55 453 -1212 4185 -57 451 -1208 4227 -92 437 -1204 4260
        -163 415 -1199 4283 -267 387 -1194 4298 -279 385 -1194 4298 -293 380 -1194 4298 -347 364 -1195 4297
        -412 343 -1196 4296 -472 320 -1197 4294 -505 307 -1198 4293 -546 297 -1199 4292 -566 292 -1198 4293
        -581 288 -1190 4298 -609 281 -1157 4317 -659 274 -1109 4326 -672 271 -1080 4312 -673 270 -1067 4306
        -684 268 -1029 4291 -697 266 -987 4272 -710 261 -967 4263 -720 261 -937 4248 -756 260 -907 4230
        -799 258 -878 4212 -827 257 -852 4192 -847 252 -806 4155 -868 246 -779 4130 -883 240 -763 4115
        -887 237 -748 4101 -909 230 -713 4065 -917 228 -694 4045 -924 223 -667 4016 -934 218 -644 3990
        -946 214 -624 3966 -964 209 -605 3942 -982 204 -568 3894 -982 204 -553 3874 -986 203 -537 3852
    ]]
    case("a camera path from the game", function()
        local v = {}
        for x in PATH:gmatch("%-?%d+") do v[#v + 1] = tonumber(x) end
        local last = #v / 4
        local function at(t, c)
            local k = max(1, min(last - 1, floor(t / 0.05) + 1))
            local u = max(0, min(1, t / 0.05 - (k - 1)))
            local function p(i) return v[(max(1, min(last, i)) - 1) * 4 + c] end
            local a, b, d, e = p(k - 1), p(k), p(k + 1), p(k + 2)
            return b + 0.5 * u * (d - a + u * (2 * a - 5 * b + 4 * d - e + u * (3 * (b - d) + e - a)))
        end
        local o = { n = at(0, 3) / 100, w = at(0, 4) / 100, yaw = rad(at(0, 1) / 10), pitch = at(0, 2) / 10, zoom = 39,
            totems = { [999001] = 4 }, slot = 4, seconds = 0.6 + (last - 1) * 0.05 }
        for fps, limits in pairs({
            [40] = { mean = 4.9, worst = 115, far = 4 },
            [60] = { mean = 3.2, worst = 55, far = 1 },
            [100] = { mean = 2.4, worst = 30, far = 0 },
        }) do
            o.fps = fps
            check("a camera path from the game, " .. fps .. " fps", run(o, function(t, _, w)
                t = t - 0.6
                w.R = t > 0
                w.yaw, w.pitch = rad(at(t, 1) / 10), rad(at(t, 2) / 10)
                w.n, w.w = at(t, 3) / 100, at(t, 4) / 100
                w.facing = w.yaw
            end), limits)
        end
    end)

    for _, angle in ipairs({ 90, 180, 270 }) do
        local name = "start, the camera looks " .. angle .. " degrees away from you"
        case(name, function()
            check(name, run({ yaw = rad(angle), facing = 0, n = -14, settle = 0.25, seconds = 1.5 }, function() end),
                { mean = 2, worst = 10 })
        end)
    end

    -- ------------------------------------------------------------------------------------------------
    -- Something is wrong at the start: the aim height in the settings, the distance (a wall), the timing of the
    -- pin. The first circle may take a moment; after that it is as good as always.
    -- ------------------------------------------------------------------------------------------------
    local function looking(t, dt, w)
        w.R = true
        w.yaw = w.yaw + 2.5 * cos(2 * t) * dt
    end
    for _, o in ipairs({
        { "aim height saved 2 yd too low", ht = 2.6, saved = 0.6 },
        { "aim height saved 1 yd too low", ht = 2.6, saved = 1.6 },
        { "aim height saved 1.5 yd too high", ht = 2.6, saved = 4.1 },
        { "aim height saved 2 yd too high", ht = 2.6, saved = 4.6 },
        { "a body of 1 yd, no aim height yet", ht = 0.7, saved = false },
        { "a body of 7 yd, no aim height yet", ht = 5, saved = false },
        { "a start against a wall", zoom = 30, limit = 9 },
        { "a start against a wall, seen from the side", zoom = 30, limit = 6, facing = 1.3 },
        { "a start against a wall, no aim height yet", zoom = 30, limit = 6, facing = 1.3, saved = false },
        { "the pin was thought to be late", thought = true },
    }) do
        for _, how in ipairs({ "standing", "looking around" }) do
            local name = o[1] .. ", " .. how
            case(name, function()
                local x = { n = -8, settle = 1, seconds = 3.5 }
                for k, v in pairs(o) do x[k] = v end
                local r = run(x, how == "standing" and function() end or looking)
                check(name, r, { first = 0.4, mean = 8, worst = 45 })
                local ns = r.ns
                if MEASURE then
                    return out(string.format("        aim height %.2f, really %.2f; starts %d, sizes %d%s", ns.db.ground.aimHeight or -1,
                        r.w.ht, ns.Camera.stats.start, ns.Camera.stats.size, ns.Camera.late and " LATE" or ""))
                end
                if o.ht then near(ns.db.ground.aimHeight, o.ht, 0.15, "the right aim height is saved") end
                eq(ns.Camera.late or false, false, "the pin is on time")
            end)
        end
    end

    -- The very first start, before any aim height is known: you face another way than the camera, and the zoom is
    -- still on its way or a wall is in between.
    for _, o in ipairs({
        { "seen from the side, the zoom on its way", zoom = 25, reel = 27, pitch = 40, ht = 0.9, facing = 2.05 },
        { "seen from the side, a wall far back", zoom = 38, limit = 30.4, pitch = 10, ht = 3.4, facing = 2.05 },
        { "seen from the front, a wall close behind", zoom = 15, limit = 9.4, pitch = 25, ht = 3.4, facing = 3.5 },
        { "a tall body right in front of the camera", zoom = 15, limit = 3, pitch = 10, ht = 3.4, facing = -0.5 },
    }) do
        for _, how in ipairs({ { "standing", 3, 10, 0 }, { "looking around", 14, 62, 2 } }) do
            local name = "first start, " .. o[1] .. ", " .. how[1]
            case(name, function()
                local x = { n = -4, w = 1.5, yaw = 0.4, saved = false, settle = 1, seconds = 3.5 }
                for k, v in pairs(o) do x[k] = v end
                local r = run(x, how[1] == "standing" and function() end or looking)
                check(name, r, { first = 0.4, mean = how[2], worst = how[3], far = how[4] })
                if how[1] == "standing" and not MEASURE then
                    near(r.ns.db.ground.aimHeight, o.ht, 0.15, "the right aim height is saved")
                end
            end)
        end
    end

    -- ------------------------------------------------------------------------------------------------
    -- The body changes its size with the circles on the ground (Bloodlust, a potion, a costume). The camera then
    -- aims higher or lower.
    -- ------------------------------------------------------------------------------------------------
    local function strafing(t, dt, w) go(w, dt, 0.9 * t) end
    local function circling(t, dt, w)
        w.R, w.yaw = true, w.yaw + 0.8 * dt
        w.facing = w.yaw
        go(w, dt, w.yaw + pi)
    end
    for _, o in ipairs({
        { "smaller by 0.7 yd, standing", more = -0.7 },
        { "larger by 0.7 yd, standing", more = 0.7 },
        { "larger by 1.5 yd, standing", more = 1.5 },
        { "smaller by 1.2 yd in a fight", more = -1.2, move = fight(), settle = 5 },
        { "larger by 1.5 yd in a fight", more = 1.5, move = fight(), settle = 5 },
        { "larger by 3 yd in a fight", more = 3, move = fight(), settle = 5 },
        { "larger by 0.7 yd in a fight", more = 0.7, move = fight(), settle = 5 },
        { "smaller by 0.7 yd in a fight", more = -0.7, move = fight(), settle = 5 },
        { "smaller by 0.7 yd, turning the view", more = -0.7, move = orbit(60, 10, "L"), settle = 5 },
        { "larger by 0.7 yd, turning the view", more = 0.7, move = orbit(60, 10, "L"), settle = 5 },
        -- (takes a moment longer now and then: at first the swing itself explains the difference)
        { "smaller by 0.7 yd, swinging the view", more = -0.7, move = swing({ amp = 12 }), settle = 5, mean = 6.5,
            worst = 125, far = 30 },
        { "larger by 0.7 yd, swinging the view", more = 0.7, move = swing({ amp = 12 }), settle = 5 },
        { "larger by 0.7 yd, strafing", more = 0.7, move = strafing, settle = 5 },
        -- (looks like a wall behind the camera at first)
        { "larger by 2 yd all at once, turning the view", more = 2, time = 0.02, move = orbit(60, 10, "L"), settle = 5 },
        { "smaller by 1.4 yd all at once, turning the view", more = -1.4, time = 0.02, move = orbit(60, 10, "L"), settle = 5 },
        { "larger by 1.4 yd all at once, turning the view, camera close", more = 1.4, time = 0.02, move = orbit(60, 10, "L"),
            zoom = 15, settle = 3 },
        { "larger by 2 yd, turning the view slowly, camera close", more = 2, move = orbit(20, 0, "L"), zoom = 15, settle = 3 },
        { "smaller by 0.7 yd, running in a circle", more = -0.7, move = circling, settle = 5 },
    }) do
        case(o[1], function()
            local r = run({ settle = o.settle or 3.5, seconds = o.move and 9 or 5.5, zoom = o.zoom }, function(t, dt, w)
                if o.move then o.move(t, dt, w) end
                w.ht = 2.25 + o.more * max(0, min(1, (t - 2) / (o.time or 0.5)))
            end)
            check(o[1], r, { first = 0.2, mean = o.mean or 3, worst = o.worst or 30, far = o.far })
            local C, saved = r.ns.Camera, r.ns.db.ground.aimHeight
            if MEASURE then return out(string.format("        aim height %.2f, really %.2f; measured again %d times", saved, r.w.ht, C.stats.size)) end
            truthy(C.stats.size >= 1, "the aim height was measured again")
            near(saved, r.w.ht, 0.2, "and saved")
        end)
    end
    case("a long fight, nothing changes: the aim height is not measured again", function()
        local r = run({ seconds = 20 }, fight())
        check("a long fight", r, { mean = 3.4, worst = 40 })
        eq(r.ns.Camera.stats.size, 0, "not measured again")
        eq(r.ns.Camera.stats.start, 1, "one start")
        eq(r.ns.db.ground.aimHeight, 2.234, "the settings stay")
    end)

    -- ------------------------------------------------------------------------------------------------
    -- The pin cannot be read for a while
    -- ------------------------------------------------------------------------------------------------
    case("a short gap in the readings goes unnoticed", function()
        check("a gap of 80 ms", run({}, function(t, dt, w)
            orbit(90)(t, dt, w)
            w.blind = t % 1 > 0.5 and t % 1 < 0.58
        end), { mean = 2.5, worst = 15 })
    end)

    case("a long gap: no circle rather than a wrong one, and it comes back at once", function()
        local gone, back = 0
        local r = run({}, function(t, dt, w)
            orbit(90)(t, dt, w)
            w.blind = t > 1.5 and t < 2.3
        end, function(t, w, _, worst, n)
            if t > 1.7 and t < 2.3 then gone = gone + (n == 0 and 1 or 0) end
            if t > 2.3 and n > 0 then back = back or t end
        end)
        check("a gap of 800 ms", r, { mean = 2.5, worst = 30, hidden = 55 })
        if MEASURE then
            return out(string.format("        hidden in %d frames, back after %.3f s", gone, (back or 99) - 2.3))
        end
        truthy(gone >= 34, "nothing drawn without a reading: " .. gone .. " of 36 frames")
        truthy(back and back - 2.3 < 0.2, "back at once: " .. tostring(back))
    end)

    -- ------------------------------------------------------------------------------------------------
    -- Jumping: the camera and the pin go up with you, the circles stay on the ground
    -- ------------------------------------------------------------------------------------------------
    -- times = when the jump key is pressed; silent = up without the key (a knockback)
    local function jumping(times, also, silent)
        return function(t, dt, w)
            if also then also(t, dt, w) end
            for _, at in ipairs(times) do
                if t >= at and t - dt < at then w.leapt, w.key = t, not silent end
            end
            local q = w.leapt and t - w.leapt
            w.up = q and q < 0.825 or false
            w.z = w.up and max(0, 7.9555 * q - 9.645 * q * q) or 0
        end
    end
    local function running(t, dt, w)
        w.R = t > 0.3
        w.yaw = w.yaw + 1.2 * cos(1.7 * t) * dt
        w.facing = w.yaw
        go(w, dt, w.yaw)
    end
    for _, o in ipairs({
        { "jumping on the spot", times = { 1, 2.5 } },
        { "jumping while the camera turns", times = { 1, 2.5 }, also = orbit(70, 8) },
        { "jumping while running", times = { 1, 2.5 }, also = running },
        { "one jump after the other", times = { 1, 1.85, 2.7 }, also = running },
    }) do
        case(o[1], function()
            check(o[1], run(o, jumping(o.times, o.also)), { mean = 2.5, worst = 15 })
            local plain = run(o, function(t, dt, w)
                current().db.ground.jumpArc = false
                jumping(o.times, o.also)(t, dt, w)
            end)
            report("  the same without the correction", plain)
            if not MEASURE then truthy(plain.worst > 30, "the jump is part of this test: " .. plain.worst) end
        end)
    end
    case("in the air without a jump key", function()
        for _, o in ipairs({ { silent = true }, { secret = true }, { noJumpKey = true, silent = true } }) do
            local off = 0
            local r = run(o, jumping({ 1, 2.5 }, nil, o.silent), function(_, _, ns)
                local st = ns.Camera.state
                off = max(off, abs(st.shown.ht - st.ht))
            end)
            report("in the air without a key", r)
            eq(off, 0, "no jump, no height added")
            eq(r.hidden, 0, "the circle stays")
        end
    end)

    -- ------------------------------------------------------------------------------------------------
    -- Another body: the camera aims at another height
    -- ------------------------------------------------------------------------------------------------
    for _, o in ipairs({
        { "an animal form", key = "aimHeightForm16", ht = 1.3, set = function(on) M.form = on and 16 or nil end },
        { "a mount", key = "aimHeightMounted", ht = 3.6, set = function(on) M.mounted = on end },
    }) do
        case(o[1] .. " has its own aim height", function()
            local own = { seconds = 7 }
            local learned
            local r = run(own, function(t, dt, w)
                fight()(t, dt, w)
                local on = t > 1.5 and t < 4.5
                o.set(on)
                local want = on and o.ht or 2.25
                w.ht = w.ht + max(-6 * dt, min(6 * dt, want - w.ht))
            end, function(t, _, ns)
                if t > 4.4 and not learned then learned = ns.db.ground[o.key] or 0 end
            end)
            check(o[1], r, { mean = 6, worst = 130, far = 16 })
            if MEASURE then
                return out("        learned " .. tostring(learned) .. ", on foot " .. tostring(r.ns.db.ground.aimHeight))
            end
            near(learned, o.ht, 0.1, "learned for this body")
            eq(r.ns.db.ground.aimHeight, 2.234, "on foot nothing changed")
        end)
    end

    -- ------------------------------------------------------------------------------------------------
    -- Drawing
    -- ------------------------------------------------------------------------------------------------
    case("the totems stand behind the camera: every outline that reaches the picture is drawn", function()
        local checked, missing = 0, 0
        run({ n = 18, zoom = 12, pitch = 25, yaw = 0, seconds = 1.5, totems = { [8075] = 2, [5394] = 3, [999001] = 4 } },
            function(t, dt, w) w.R = t > 0.4 end, function(t, w, ns)
                ns.db.ground.centerIcon = false
                if t < 0.7 then return end
                for slot = 2, 4 do
                    local _, _, n, visible = offBy(w, slot)
                    if visible >= 3 then
                        checked = checked + 1
                        if n < 3 then missing = missing + 1 end
                    end
                end
            end)
        truthy(checked > 100, "enough outlines in the picture: " .. checked)
        eq(missing, 0, "outlines not drawn")
    end)

    case("nothing moves: the pin stays and nothing is drawn again", function()
        local before, again = nil, 0
        local r = run({ seconds = 5, settle = 2 }, function() end, function(_, _, ns)
            local e = ns.Ground._drawings.e2.lines[5]._end
            if before and e ~= before then again = again + 1 end
            before = e
        end)
        eq(r.writes, 0, "the pin on the minimap stays")
        eq(r.path, 0, "the pin on the minimap stays")
        -- (the reading itself trembles by 0.015 pixels in this test)
        truthy(again <= 20, "drawn again in " .. again .. " of 180 frames")
    end)

    -- ------------------------------------------------------------------------------------------------
    -- The world map is open (the pin cannot be moved then), or you choose a quest (the game follows it, not the pin)
    -- ------------------------------------------------------------------------------------------------
    local function back(o, move, from)
        local r, seen = { missing = 0, worst = 0, far = 0 }, false
        r.run = run(o, move, function(t, _, _, worst, n)
            if t < from then return end
            if n > 0 then
                r.first, r.worst, r.far = r.first or t - from, max(r.worst, worst), r.far + (worst > 40 and 1 or 0)
            elseif r.first then r.missing = r.missing + 1 end
        end)
        out(string.format("        back after %.2f s, then %.1f px off at most, %d frames over 40, %d hidden", r.first or -1, r.worst, r.far, r.missing))
        return r
    end

    for _, saved in ipairs({ 2.234, 1.8 }) do
        case("the world map opens just when the circles start, aim height " .. saved, function()
            local r = back({ n = -8, w = 3, saved = saved, seconds = 7, settle = 0 }, function(t)
                M.worldMapShown = t > 0.02 and t < 4
            end, 4)
            if MEASURE then return end
            truthy(r.first and r.first < 0.4, "the circle comes when the map is closed: " .. tostring(r.first))
            truthy(r.worst < 60 and r.far <= 2, string.format("and it is right: %.1f px, %d frames over 40", r.worst, r.far))
            eq(r.missing, 0, "and stays")
        end)
    end

    for _, o in ipairs({
        { "a quest chosen on the world map", close = 3 },
        { "a quest chosen in the quest log", close = 2 },
    }) do
        case(o[1] .. ": the circles stay, and later the game follows it", function()
            local r = back({ seconds = 6, settle = 0 }, function(t, dt, w)
                orbit(40, 8)(t, dt, w)
                M.worldMapShown = t > 1 and t < o.close and o.close > 2
                if t > 2 and not w.asked then w.asked = true C_SuperTrack.SetSuperTrackedQuestID(4242) end
            end, o.close)
            if not MEASURE then
                truthy(r.first and r.first < 0.4, "the circle is there: " .. tostring(r.first))
                truthy(r.worst < 18, "and it is right: " .. r.worst)
                eq(r.missing, 0, "and stays")
            end
            eq(M.superPin, true, "the pin is followed while the circles are out")
            M.totems[2] = nil
            M.Advance(2)
            M.FireEvent("PLAYER_TOTEM_UPDATE", 2)
            for _ = 1, 30 do M.Advance(1 / 60) M.Update(AoEKingGround, 1 / 60) end
            eq(M.superQuest, 4242, "the quest is followed again")
            eq(M.userPin, nil, "our pin is gone")
        end)
    end

    -- ------------------------------------------------------------------------------------------------
    -- A real hand
    -- ------------------------------------------------------------------------------------------------
    -- Two seconds out of a recording of play, standing, with the left button held. For every picture: its time in ms,
    -- then how far the view turned and tilted, in 0.01 degrees. It starts, stops and jerks as no even swing does: a
    -- rule for the next step that helped in the made-up swings was worse than none here.
    local HAND = [[
        9 68 15, 10 157 0, 10 68 0, 9 89 0, 10 68 0, 10 158 0, 10 67 0, 11 113 -30, 10 89 -15, 10 158 -27, 9 113 -3,
        9 112 -45, 9 45 -15, 9 112 -15, 11 136 -15, 10 67 0, 9 90 -45, 10 45 0, 12 225 -15, 9 90 0, 9 158 0, 10 134 0,
        9 158 0, 11 337 0, 12 158 0, 9 247 0, 9 180 0, 10 450 0, 11 248 0, 12 382 0, 10 247 0, 9 136 0, 11 157 0,
        11 383 0, 9 202 0, 10 248 0, 11 135 0, 11 405 0, 12 180 0, 10 315 0, 10 134 0, 12 113 0, 9 157 0, 12 315 45,
        13 91 0, 12 270 15, 11 67 0, 11 165 20, 10 165 20, 9 165 20, 9 45 0, 9 113 30, 8 45 0, 12 135 0, 11 67 15,
        11 23 0, 11 0 0, 12 0 0, 11 0 2, 10 0 -2, 12 0 0, 10 0 0, 10 0 0, 10 0 0, 14 0 0, 15 0 0, 12 0 0, 11 0 0,
        10 0 0, 11 0 0, 9 0 0, 9 0 0, 8 0 0, 8 0 0, 9 0 0, 9 0 0, 8 0 0, 11 0 0, 11 0 0, 10 0 0, 10 0 0, 10 0 0,
        12 0 0, 10 0 0, 11 0 0, 9 0 0, 9 0 0, 12 0 0, 10 0 0, 9 67 30, 10 68 30, 12 112 60, 11 45 30, 12 90 90,
        10 83 125, 9 82 125, 12 83 125, 10 90 210, 9 45 105, 10 0 90, 11 0 75, 10 0 150, 9 0 75, 9 0 60, 8 0 75,
        10 0 60, 9 0 90, 9 -23 121, 10 -22 122, 10 -22 12, 11 0 75, 10 0 30, 10 -23 76, 10 -22 74, 9 0 45, 10 -23 75,
        9 -67 90, 13 -68 181, 17 -45 120, 9 -45 120, 8 -45 120, 11 -45 195, 8 -67 105, 10 0 135, 9 -23 105, 8 -22 135,
        9 0 135, 8 -45 105, 8 -68 195, 11 -67 164, 10 -45 361, 10 -79 308, 12 -79 307, 9 -22 270, 8 0 226, 9 -90 225,
        9 0 255, 9 0 255, 8 0 255, 8 -23 255, 12 -45 510, 10 -45 165, 12 1 75, 11 -1 0, 9 0 0, 14 0 0, 12 0 0, 13 0 0,
        9 0 0, 12 0 0, 11 -91 0, 11 0 0, 11 0 0, 10 -21 0, 9 0 0, 12 0 0, 10 0 0, 11 -22 0, 11 0 0, 11 0 0, 11 0 0,
        13 0 0, 10 0 0, 13 0 0, 14 0 0, 12 0 0, 10 0 0, 11 -24 0, 10 -113 0, 10 -180 0, 8 -134 -60, 9 -202 -105,
        8 -271 -150, 9 -248 -135, 9 -247 -135, 9 -315 -195, 8 -315 -180, 9 -630 -390, 8 -315 -240, 11 -292 -240,
        11 -315 -240, 10 -518 -510, 10 -292 -316, 11 -203 -210, 8 -157 -285, 11 -150 -270, 11 -150 -270, 13 -150 -270,
        9 -68 -240, 9 -67 -105, 11 -45 -135, 13 -45 -150, 10 -112 -120, 9 -23 -105, 10 -45 -105, 9 -90 -210,
        10 -23 -135, 10 -67 -150, 12 -68 -150, 11 -67 -151, 13 -135 -225, 11 -67 -135, 12 -68 -135, 11 -67 -240,
        11 -91 -120, 12 -67 -240, 11 -113 -105, 10 -22 -105, 13 -53 -134, 16 -52 -134, 11 -53 -134, 10 -45 -63,
        13 -22 -15, 12 -23 0, 11 0 0, 11 -22 -15, 10 0 0, 11 -45 0]]
    local function handed(together, told)
        local steps, k = {}, 0
        for dt, yaw, pitch in HAND:gmatch("(%d+) (%-?%d+) (%-?%d+)") do
            local i = floor(k / together) + 1
            local s = steps[i] or { 0, 0, 0 }
            steps[i], k = { s[1] + dt / 1000, s[2] + rad(yaw / 100), s[3] + rad(pitch / 100) }, k + 1
        end
        local at, last = 0, 0
        for _, s in ipairs(steps) do last = last + s[1] end
        return { told = told, fps = 100 / together, zoom = 16.1, yaw = rad(-11), pitch = 12.5, saved = 2.252, ht = 2.252,
            n = -7, w = 4, seconds = 1 + last, settle = 1, totems = { [8227] = 1, [8512] = 4 }, slot = 4 }, function(t, _, w)
            w.L = t > 0.5
            if t > 0.8 and steps[at + 1] then
                at = at + 1
                w.yaw, w.pitch = w.yaw + steps[at][2], w.pitch + steps[at][3]
                w.nextdt = (steps[at + 1] or steps[at])[1]
            end
        end
    end
    for _, c in ipairs({
        -- pictures a second; mean, worst and pictures over 40 px when the marker never speaks up, then when it does
        -- (1.1.2-beta1: 5.6, 58.3 and 5; 8.6, 59.2 and 5; 13.5, 123.3 and 10)
        { 100, 1, { 5.5, 76, 6 }, { 0.6, 4, 0 } }, { 50, 2, { 8.5, 76, 7 }, { 0.6, 4, 0 } },
        { 33, 3, { 13.4, 128, 9 }, { 0.6, 4, 0 } },
    }) do
        local name = ("a real hand, %d fps"):format(c[1])
        case(name, function()
            for i, told in ipairs({ false, "once" }) do
                local o, move = handed(c[2], told)
                local l = c[i + 2]
                check(name .. (told and ", told" or ""), run(o, move), { mean = l[1], worst = l[2], far = l[3] })
            end
        end)
    end

    -- ------------------------------------------------------------------------------------------------
    -- The marker of the picture that is being made (ns.Nav.Watch, ns.Camera.Late)
    -- ------------------------------------------------------------------------------------------------
    -- a hand that nudges the view up and down and holds it, as in a player's video of 1.1.2-beta1
    local function nudge(stepped)
        return function(t, _, w)
            w.L = t > 0.8
            local s = max(0, t - 1)
            local i = floor(s / 0.36)
            local u = min(1, (s - i * 0.36) * (stepped and 1000 or 5))
            w.pitch = rad(45 + (stepped and 2.1 or 14) * (i % 2 == 0 and u or 1 - u))
        end
    end
    local function nudged(told, fps, settle)
        return { told = told, fps = fps, zoom = 25, pitch = 45, saved = 2.252, ht = 2.252, n = -7, w = 4,
            seconds = 5, settle = settle or 1, totems = { [8227] = 1, [8512] = 4 }, slot = 4 }
    end
    -- how far the circle moves in a picture in which the view stands still
    local function still()
        local last, view, k = nil, nil, { n = 0, sum = 0, max = 0 }
        return k, function(_, w, ns, _, n)
            local now = ns.Camera.state.shown
            if last and now and n > 0 and last.pitch == w.shown.pitch and last.yaw == w.shown.yaw then
                local jump = (abs(now.pitch - view.pitch) + abs(wrap(now.yaw - view.yaw))) * w.f
                k.n, k.sum, k.max = k.n + 1, k.sum + jump, max(k.max, jump)
            end
            last, view = w.shown, now
        end
    end
    for _, c in ipairs({
        -- frames a second, in steps; then mean, worst and the largest jump while the view stands still: first when the
        -- marker never speaks up, then when it does (1.1.2-beta1 in steps: jumps of 98, 98, 101 and 511.5)
        { 30, true, { 3.8, 33, 72 }, { 0.8, 4, 4 } }, { 40, true, { 3, 33, 72 }, { 0.8, 4, 4 } },
        { 60, true, { 2.3, 33, 64 }, { 0.8, 4, 4 } }, { 120, true, { 1.4, 33, 62 }, { 0.8, 4, 4 } },
        { 30, false, { 5.5, 40, 49 }, { 1, 6, 5 } }, { 40, false, { 3.6, 33, 42 }, { 1, 6, 5 } },
        { 60, false, { 2, 22, 30 }, { 1, 6, 5 } }, { 120, false, { 1.1, 11, 14 }, { 0.9, 10, 5 } },
    }) do
        local name = ("the view is nudged %s, %d fps"):format(c[2] and "in steps" or "smoothly", c[1])
        case(name, function()
            for i, told in ipairs({ false, "once" }) do
                local k, each = still()
                -- (with the word: without the first nudges, in which it still has to prove itself)
                local r, l = run(nudged(told, c[1], told and 2.2), nudge(c[2]), each), c[i + 2]
                check(name .. (told and ", told" or ""), r, { mean = l[1], worst = l[2] })
                out(string.format("          jumps while the view stands still: %.2f px on average, %.2f at most", k.sum / max(1, k.n), k.max))
                if not MEASURE then truthy(k.max < l[3], "jumps by " .. k.max .. " px while the view stands still") end
            end
        end)
    end

    local function sway(t, _, w)
        w.L = t > 0.5
        w.yaw, w.pitch = 0.3 + 0.4 * sin(2 * t), rad(45 + 8 * sin(3 * t))
    end
    local function swayed(o)
        o.told, o.zoom, o.pitch, o.saved, o.ht = "once", 25, 45, 2.252, 2.252
        o.seconds, o.settle = o.seconds or 6, o.settle or 1
        return o
    end

    case("the marker speaks up twice in a picture: as good as once", function()
        local a, b = run(nudged("once", 60), nudge()), run(nudged("twice", 60), nudge())
        near(b.mean, a.mean, 0.01, "mean")
        near(b.worst, a.worst, 0.01, "worst")
        truthy(b.ns.Nav.watch.twice > 60, "twice " .. b.ns.Nav.watch.twice)
        eq(b.ns.Nav.watch.wrong, 0, "wrong")
    end)

    case("the marker only tells of the picture before: nobody believes it", function()
        local a, b = run(nudged(false, 60), nudge()), run(nudged("old", 60), nudge())
        near(b.mean, a.mean, 1e-6, "mean")
        near(b.worst, a.worst, 1e-6, "worst")
        eq(b.ns.Camera.lates.n, 0, "used")
        truthy(b.ns.Nav.watch.wrong > 20, "wrong " .. b.ns.Nav.watch.wrong)
    end)

    case("the marker says nothing in the pictures in which the pin moved", function()
        local r = run(nudged("parked", 60), nudge())
        check("no word when the pin moved", r, { mean = 1.1, worst = 18 })
        truthy(r.ns.Nav.watch.missed > 0 and r.ns.Nav.watch.wrong == 0, r.ns.Camera.WordReport())
    end)

    for _, gap in ipairs({ 0, 5 }) do
        local name = "the game makes a new marker while the view turns, " .. gap .. " frames without one"
        case(name, function()
            local left, old, heard
            local r = run(swayed({}), function(t, dt, w)
                sway(t, dt, w)
                if t > 3 and not old then
                    old, left = M.navFrame, gap
                    M.FireEvent("NAVIGATION_FRAME_DESTROYED")
                    M.navFrame = nil
                end
                if left == 0 then
                    M.navFrame = CreateFrame("Frame")
                    M.navFrame._cx, M.navFrame._cy = old._cx, old._cy
                    M.FireEvent("NAVIGATION_FRAME_CREATED")
                    heard = current().Nav.watch.heard
                end
                if left then left = left - 1 end
            end)
            check(name, r, { mean = 1.1, worst = 6 })
            truthy(r.ns.Nav.watch.heard > heard + 150, "the new marker is heard: " .. r.ns.Nav.watch.heard - heard)
            eq(r.ns.Nav.watch.good, r.ns.Nav.watch.need, "and believed")
            eq(#r.ns.log, 0, table.concat(r.ns.log, " | "))
        end)
    end

    for _, how in ipairs({ "secret", "refused", "gone" }) do
        case("the marker is " .. how .. " for a moment: no error, and then it is used again", function()
            local read, used
            -- (after an error it is left alone for 10 s)
            local r = run(swayed({ seconds = how == "refused" and 14 or 6 }), function(t, dt, w)
                sway(t, dt, w)
                read = read or C_Navigation.GetFrame
                C_Navigation.GetFrame = (t < 2 or t > 2.5) and read or function()
                    if how == "secret" then return M.Secret() elseif how == "refused" then error("refused", 0) end
                end
                if t > 2 and not used then used = current().Camera.lates.n end
            end)
            check("the marker is " .. how .. " for a moment", r, { mean = 2.2, worst = 75, far = 7, hidden = 24 })
            truthy(r.ns.Camera.lates.n > used + 100, "used again: " .. r.ns.Camera.WordReport())
            eq(#r.ns.log, 0, table.concat(r.ns.log, " | "))
        end)
    end

    case("the game does not let a frame hang on the marker: the circles stay, and it is tried again later", function()
        local r = run(swayed({ fps = 30, seconds = 13 }), function(t, dt, w)
            M.navAnchorError = t < 4 and "refused" or nil
            sway(t, dt, w)
        end, function(t, _, ns)
            local h = ns.Nav.watch
            if t > 5 and t < 10 then
                eq(h.error, "refused")
                eq(h.heard, 0, "heard")
            end
        end)
        check("no frame on the marker for 10 s", r, { mean = 1.3, worst = 13 })
        truthy(r.ns.Camera.lates.n > 30, "used later: " .. r.ns.Camera.WordReport())
        eq(#r.ns.log, 0, table.concat(r.ns.log, " | "))
    end)

    case("an error while the word is used: said once, and the circles stay with the guess", function()
        local broken = function() error("broken", 0) end
        local r = run(swayed({ settle = 2.5 }), function(t, dt, w)
            sway(t, dt, w)
            if t > 2 then current().Camera.Late = broken end
        end)
        check("an error while the word is used", r, { mean = 1.1, worst = 10 })
        eq(#r.ns.log, 1, table.concat(r.ns.log, " | "))
        truthy(r.ns.log[1]:find("late", 1, true), r.ns.log[1])
        truthy(not r.ns.Ground._paused, "the circles were switched off")
    end)

    case("a word that comes long after the frame, or too often, is not used", function()
        local w, ns = start(swayed({}))
        for _ = 1, 90 do frame(w, sway) end
        local h, c = ns.Nav.watch, ns.Camera
        eq(h.good, h.need, "believed")
        w.o.told = false
        frame(w, sway)
        local shown, hear, calls = c.state.shown, h.frame._scripts.OnSizeChanged, 0
        M.Advance(0.06)
        truthy(M.Layout(), "the marker spoke up")
        eq(c.state.shown, shown, "a late word was used")
        frame(w, sway)
        local late = c.Late
        c.Late = function(...) calls = calls + 1 return late(...) end
        for k = 1, 50 do hear(h.frame, 900 + k, 500) end
        truthy(calls > 0 and calls <= 4, "used " .. calls .. " times in one picture")
        c.Late = late
    end)

    case("a jump, a walk and a turn with the word", function()
        for _, c in ipairs({
            { "a jump while the view turns", { mean = 2.1, worst = 13 }, function(t, dt, w)
                sway(t, dt, w)
                local s = (t - 1.5) % 1.5
                if t > 1.5 and s < dt then w.key = true end
                local up = t > 1.5 and s < 0.8
                w.up, w.z = up, up and 7.9 * s - 9.85 * s * s or 0
            end },
            { "a walk while the view turns", { mean = 1, worst = 6 }, function(t, dt, w)
                sway(t, dt, w)
                if t > 1 then go(w, dt, 2 * t, 7) end
            end },
            { "running with the right button", { mean = 1.1, worst = 5 }, function(t, dt, w)
                w.R = t > 0.5
                w.yaw = 0.3 + 0.6 * sin(1.5 * t)
                if t > 1 then go(w, dt, w.yaw, 7) end
            end },
        }) do
            local r = run(swayed({ settle = 1.2 }), c[3])
            check(c[1] .. ", told", r, c[2])
            truthy(r.ns.Nav.watch.wrong == 0, r.ns.Camera.WordReport())
        end
    end)

    -- ------------------------------------------------------------------------------------------------
    -- Settings, self-check, recording, developer commands
    -- ------------------------------------------------------------------------------------------------
    case("another marker mode and back", function()
        local worstLater, missing = 0, 0
        local r = run({ seconds = 5 }, function(t, dt, w)
            orbit(60)(t, dt, w)
            current().db.ground.oldTracker = t > 1.5 and t < 2.5
        end, function(t, _, ns, worst, n)
            if t > 2 and t < 2.4 then eq(ns.Ground._solver, "track", "the other tracker") end
            if t > 2.65 then
                worstLater = max(worstLater, worst)
                missing = missing + (n == 0 and 1 or 0)
            end
        end)
        eq(r.ns.Ground._solver, "camera", "back")
        truthy(worstLater < 15, "off after coming back: " .. worstLater)
        eq(missing, 0, "hidden after coming back")
    end)

    case("the self-check tells how far the circles are off", function()
        for _, fov in ipairs({ 0.599, 0.64 }) do
            local r = run({ seconds = 8, fov = fov }, fight(), function(_, _, ns) ns.Camera.edge = "dev" end)
            local k = r.ns.Camera.checks
            report("fov " .. fov, r)
            local mean = k.sum / max(1, k.n)
            out(string.format("        self-check: %d times, %.2f on average, %.2f at most", k.n, mean, k.max))
            if not MEASURE then
                truthy(k.n >= 4, "checked " .. k.n .. " times")
                if fov == 0.599 then
                    truthy(mean < 5 and k.max < 25, "a good camera: " .. mean .. ", " .. k.max)
                else
                    truthy(mean > r.mean / 2 and mean < r.mean * 2, "a wrong camera: " .. mean .. ", really " .. r.mean)
                end
            end
        end
        local r = run({ seconds = 2 }, fight())
        eq(r.ns.Camera.checks.n, 0, "off by default")
        eq(r.ns.Camera.edge, nil, "off by default")
    end)

    case("a manual recording: every frame, the self-check, and it is kept for a day", function()
        local day = 0
        time = function() return 1.7e9 + floor(M.time) + day end
        local r = run({ seconds = 12, settle = 0.5 }, function(t, dt, w)
            fight()(t, dt, w)
            if t > 0.6 and not w.asked then w.asked = true SlashCmdList.AOEKING("record 10") end
        end)
        local d = AoEKingDB.diag
        eq(r.ns.Camera.edge, nil, "the self-check ends with the recording")
        eq(d.auto, false, "a manual recording")
        truthy(#d.frames > 560 and #d.frames <= 610, "every frame: " .. #d.frames)
        local _, bars = d.frames[100]:gsub("|", "")
        local _, commas = d.columns:gsub("|", "")
        eq(bars, commas, "one value for each column")
        truthy(d.edge and d.edge.n >= 15, "the circles were compared with the game")
        local told
        for _, line in ipairs(M.printed) do told = told or line:find("Circles compared with the game " .. d.edge.n .. " times", 1, true) end
        truthy(told, "the result is in the chat")
        -- with the option on, fights record on their own; for a day this one is worth more
        r.ns.db.ground.autoRecord = true
        r.ns.RecorderModule.AutoStart()
        eq(AoEKingDB.diag, d, "kept")
        day = 86401
        r.ns.RecorderModule.AutoStart()
        truthy(AoEKingDB.diag ~= d, "a day later it is replaced")
        eq(AoEKingDB.diag.auto, true, "an automatic one")
        eq(AoEKingDB.diag.frames, nil, "without the frames")
        eq(r.ns.Camera.edge, nil, "and without the self-check")
    end)

    case("a recording keeps what was heard of every picture, and what the next frame read there", function()
        local r = run({ told = "once", seconds = 8 }, function(t, dt, w)
            fight()(t, dt, w)
            if t > 0.6 and not w.asked then w.asked = true SlashCmdList.AOEKING("record 10") end
        end)
        SlashCmdList.AOEKING("record stop")
        local d, at, count = AoEKingDB.diag, {}, 0
        for name in d.columns:gmatch("[^|]+") do count = count + 1 at[name] = count end
        local heard, mended, off = 0, 0, 0
        for _, line in ipairs(d.frames) do
            local v = {}
            for value in line:gmatch("[^|]+") do v[#v + 1] = tonumber(value) or value end
            eq(#v, count, "one value for each column")
            local hx, hy, x, y, fix = v[at.hearX], v[at.hearY], v[at.readX], v[at.readY], v[at.fix]
            if hx ~= 0 and x ~= 0 then heard, off = heard + 1, max(off, abs(hx - x), abs(hy - y)) end
            if fix > 0 then mended = mended + 1 end
        end
        truthy(heard > 0.9 * #d.frames, "heard in " .. heard .. " of " .. #d.frames .. " pictures")
        truthy(off < 0.021, "heard " .. off .. " away from what was read")
        truthy(mended > 20, "mended in " .. mended .. " pictures")
        local word = d.samples[#d.samples].track.word
        truthy(word:find("proven=yes", 1, true), word)
        truthy(r.ns.DiagnosticReport():find("\npicture: proven=yes heard=%d+ agreed=%d+ wrong=0"), "the diagnostic")
    end)

    case("the developer commands", function()
        local done = {}
        local said = {}
        local r = run({ seconds = 6 }, function(t, dt, w)
            orbit(60)(t, dt, w)
            local ns = current()
            if not ns.Dev then return end
            for at, line in pairs({
                [1.0] = "why", [1.1] = "trace 1", [1.5] = "edge on", [2.5] = "edge off", [2.6] = "old on", [3.2] = "old off",
                [3.4] = "lead 2", [3.8] = "lead 1", [4.0] = "jump off", [4.3] = "jump on", [4.5] = "log", [5.0] = "log", [5.2] = "panel",
                [5.6] = "panel",
            }) do
                if t >= at and not done[at] then
                    done[at] = true
                    M.printed = {}
                    if line == "panel" then ns.Dev.TogglePanel() else ns.Dev.PinCommand(line) end
                    said[line] = table.concat(M.printed, "\n")
                end
            end
        end, function(t, _, ns)
            local g = ns.db.ground
            if t > 1.6 and t < 2.4 then truthy(ns.Camera.edge, "edge on") end
            if t > 2.7 and t < 3.1 then eq(ns.Ground._solver, "track", "the old tracker") end
            if t > 3.5 and t < 3.7 then eq(g.lead, 2, "two frames ahead") end
            if t > 4.1 and t < 4.2 then eq(g.jumpArc, false, "no jump correction") end
        end)
        if not r.ns.Dev then return end -- the public build has no developer commands
        local g = r.ns.db.ground
        eq(r.ns.Camera.edge, nil, "edge off")
        eq(r.ns.Ground._solver, "camera", "the new tracker again")
        truthy(not g.oldTracker, "the new tracker again")
        truthy(g.lead == nil or g.lead == 1, "one frame ahead: " .. tostring(g.lead))
        eq(g.jumpArc, nil, "jump correction on")
        if MEASURE then for k, v in pairs(said) do out("        " .. k .. ": " .. v) end end
        truthy(#(said.why or "") > 20, "pin why says something")
    end)
end

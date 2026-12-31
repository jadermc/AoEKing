-- AoE King: CAMERA TRACKER from the game's navigation marker, several points per second.
-- (Since 0.5.0-beta9 Camera.lua does this work for the normal marker mode. This tracker stays for the modes
-- "always" and "free" and as a comparison for developers: /aoe pin old on.)
-- Measured on Forever with /aoe probe (12/12, Azshara, 103 fps, 854 readings):
--   * the game draws a moved waypoint one frame later, but with the CURRENT frame's camera (current for the
--     addon: everything it reads is one frame old on the screen, see point 4 in Camera.lua);
--   * the camera model (G.Project) fits the client to 0.92 px over 298 points;
--   * the camera aims 2.25 yd above the feet for a Tauren (the addon used 1.8 for everybody);
--   * one point per frame (the old way) gave 52 px median / 400 px worst errors on a 20 yd circle.
-- So the marker visits a few spread ground points in front of the camera, one per frame. The last
-- readings (about 0.1 s) are fitted together: yaw, pitch and their rates, plus the REAL camera
-- distance (roofs and walls push the camera in; GetCameraZoom does not see it). On the same data this
-- gives 1.2 px median / 4 px worst while turning at 45 deg/s. Out of combat and with the map closed only:
-- in combat the marker stays where it is and that single point keeps the angles (distance held).
-- The aim height is learned while the camera is fairly still and saved for the character (race,
-- mount and model change it).
local ADDON, ns = ...
local K = {}
ns.Track = K

local cos, sin, abs, sqrt, rad = math.cos, math.sin, math.abs, math.sqrt, math.rad
local WINDOW = 0.12      -- s of readings in the fit
local EXT_WINDOW = 0.3   -- when the short window has fewer than 3 different points
local SHORT_WINDOW = 0.05 -- newest readings, for a camera that just changed its distance
local HOLD = 0.35        -- s the last good camera is carried on through a gap
local MAX_BUF = 160 -- 0.4.28: a still camera averages up to STILL_MAX s of readings
local STILL_MAX = 1.2 -- s
local CAL_WINDOW = 0.45  -- s of readings for learning the aim height
local RACE_AIM = { Tauren = 2.25 } -- measured; others start at 1.8 and learn
K.DEFAULT_AIM = 1.8

-- ground points (forward, right) in yards from the player, along the camera's view; mixed near/far
-- and left/right so consecutive readings constrain everything
local CANDIDATES = {
    { 12, 0 }, { 20, -6 }, { 8, 5 }, { 26, 4 }, { 14, -8 }, { 10, -3 }, { 18, 7 }, { 6, 0 },
    { 16, 3 }, { 22, -2 }, { 9, -6 }, { 13, 8 },
}
K.CANDIDATES = CANDIDATES

local buf = {}           -- readings { t, n, w, mx, my, key }
local st = {
    ok = false, yaw = nil, yawRate = 0, pitch = nil, pitchRate = 0, dist = nil, zoomAtDist = nil,
    t = -1, rms = nil, idx = 0, placed = nil, placedFrame = -1, frame = 0, calT = -1, calCount = 0,
    reason = "off",
}
K.state, K.buf = st, buf

local PARK_AFTER = 0.5   -- s of a still camera before the marker stops moving (calm minimap)
local PARK_TOL = 0.75    -- px: the parked point moved more than this = the camera moved

local function wrapPi(a) return (a + math.pi) % (2 * math.pi) - math.pi end

local function isMounted()
    if not IsMounted then return false end
    local ok, v = pcall(IsMounted)
    return ok and not ns.Tracker.IsSecret(v) and v == true
end

function K.AimHeight()
    local g = ns.db and ns.db.ground
    local mounted = isMounted()
    local v = g and g[mounted and "aimHeightMounted" or "aimHeight"]
    if type(v) == "number" then return v end
    if mounted and g and type(g.aimHeight) == "number" then return g.aimHeight + 1 end -- until learned
    local race = UnitRace and select(2, UnitRace("player"))
    return (RACE_AIM[race or ""] or K.DEFAULT_AIM) + (mounted and 1 or 0)
end

function K.Reset()
    for i = #buf, 1, -1 do buf[i] = nil end
    st.ok, st.yaw, st.pitch, st.dist, st.placed, st.rms = false, nil, nil, nil, nil, nil
    st.distTrusted, st.zoomAtTrusted, st.goodT = nil, nil, nil
    st.yawRate, st.pitchRate = 0, 0
    st.parked, st.stillSince = nil, nil
    st.how, st.precise, st.followStill, st.noise, st.lastReading = nil, nil, nil, nil, nil
    st.changeT, st.lastZoom, st.zoomChangedT, st.distRate = nil, nil, nil, nil
    st.idleT, st.lastWhy, st.unparkedT, st.jumpT = nil, nil, nil, nil
    st.htFit, st.htFitT, st.lastPn, st.lastPw, st.lastFacing = nil, nil, nil, nil, nil
    st.lockedHt, st.lockedMount, st.sampleT = nil, nil, nil
    st.accelT, st.accelY, st.accelP, st.resume = nil, nil, nil, nil
    st.stepT, st.cadence, st.entryPitchRate = nil, nil, nil
end

-- ---- least squares (Levenberg-Marquardt, numeric Jacobian) ----------------------------------------
-- params: names in `free`; base camera c (f, cx, cy) is reused.
local function residuals(c, p, rows, now, out)
    local n = 0
    for i = 1, #rows do
        local m = rows[i]
        local dt = m.t - now
        c.yaw = p.yaw + p.yawRate * dt
        c.pitch = p.pitch + p.pitchRate * dt
        c.zoom, c.target = p.dist + (p.distRate or 0) * dt, p.ht
        local x, y = ns.Ground.Project(c, m.n, m.w, 0)
        if not x then return nil end
        out[n + 1], out[n + 2] = x - m.mx, y - m.my
        n = n + 2
    end
    return n
end

local LIMITS = {
    yaw = { -math.huge, math.huge }, yawRate = { -8, 8 }, pitch = { rad(-30), rad(89) }, pitchRate = { -6, 6 },
    dist = { 0.4, 60 }, ht = { 0.6, 5 }, distRate = { -40, 40 },
}
local STEP = { yaw = 1e-4, yawRate = 1e-3, pitch = 1e-4, pitchRate = 1e-3, dist = 1e-3, ht = 1e-3, distRate = 1e-3 }

-- Reused between calls: building new tables on every iteration made garbage for the game to collect
-- (0.4.18: 13.8 iterations per frame while turning, 4.5-6.4 ms per frame, 60 ms spikes on a restart).
local R0, R1, JM, AM, BV, TRIAL = {}, {}, {}, {}, {}, {}
-- Trial projections must never change the actual zoom used by this frame.
local projection = {}
function K.Fit(base, p, free, rows, now, iterations)
    local c = projection
    c.f, c.cx, c.cy = base.f, base.cx, base.cy
    local r0, r1 = R0, R1
    local n = residuals(c, p, rows, now, r0)
    if not n then return nil end
    local nf = #free
    if n < nf then return nil end
    local lambda = 1e-3
    local function cost(r, len) local s = 0 for i = 1, len do s = s + r[i] * r[i] end return s end
    local c0 = cost(r0, n)
    -- A tiny marker motion is amplified at the rim of a large area.
    -- Resolve a drifting micro marker down to its measured 0.01 px noise.
    local drift = K.micro and st.precise and not st.turning
    local threshold = (p.fine and 1e-6 or drift and 1e-4 or 4e-4)*n
    for _ = 1, iterations or 8 do
        if c0 < threshold then break end
        K.fitIterations = (K.fitIterations or 0) + 1
        local J = JM
        for j, name in ipairs(free) do
            local keep = p[name]
            p[name] = keep + STEP[name]
            if not residuals(c, p, rows, now, r1) then p[name] = keep return nil end
            p[name] = keep
            local Jj = J[j]
            if not Jj then Jj = {} J[j] = Jj end
            local st_ = STEP[name]
            for i = 1, n do Jj[i] = (r1[i] - r0[i]) / st_ end
        end
        -- (J'J + lambda diag) d = -J'r
        local A, bvec = AM, BV
        for a_ = 1, nf do
            local Ja = J[a_]
            local row = A[a_]
            if not row then row = {} A[a_] = row end
            local s_ = 0
            for i = 1, n do s_ = s_ + Ja[i] * r0[i] end
            bvec[a_] = -s_
            for bb = 1, nf do
                local Jb = J[bb]
                local t = 0
                for i = 1, n do t = t + Ja[i] * Jb[i] end
                row[bb] = t
            end
            row[a_] = row[a_] * (1 + lambda) + 1e-9
        end
        local d = ns.Ground.SolveLinear(A, bvec, nf)
        if not d then return nil end
        local trial = TRIAL
        for k in pairs(trial) do trial[k] = nil end
        for k, v in pairs(p) do trial[k] = v end
        for j, name in ipairs(free) do
            local v = trial[name] + d[j]
            local lim = LIMITS[name]
            trial[name] = math.max(lim[1], math.min(lim[2], v))
        end
        local nn = residuals(c, trial, rows, now, r1)
        local c1 = nn and cost(r1, nn) or math.huge
        if c1 < c0 then
            for k, v in pairs(trial) do p[k] = v end
            for i = 1, n do r0[i] = r1[i] end
            local gain = c0 - c1
            c0 = c1
            lambda = math.max(1e-7, lambda * 0.3)
            -- converged: the last step gained less than 1% (was: less than 1e-6 px^2, i.e. never)
            if gain < 1e-6 or gain < 0.01 * c0 then break end
        else
            lambda = lambda * 10
            if lambda > 1e6 then break end
        end
    end
    return sqrt(c0 / n), n
end

-- ---- readings and points -------------------------------------------------------------------------
local function distinct(rows)
    local seen, n = {}, 0
    for i = 1, #rows do
        local k = rows[i].key
        if not seen[k] then seen[k] = true n = n + 1 end
    end
    return n
end

local function recent(now, span)
    local out = {}
    for i = 1, #buf do if now - buf[i].t <= span then out[#out + 1] = buf[i] end end
    return out
end

-- Use the wider pattern for calibration and noisy readings only. Once
-- calibrated, hold one waypoint during turns unless the viewing angle
-- makes that point ambiguous. Keep corrections close to the same totem.
local FINE_RADIUS = 0.18
K.MICRO_R = 1.5
-- Use all seven readings to constrain the turn. Skipping one vertex at each step spreads
-- consecutive samples across both axes without increasing the marker's radius.
local MICRO = {}
for i = 0, 6 do
    local angle = i * 4 * math.pi / 7
    MICRO[i + 1] = { cos(angle), sin(angle) }
end
-- Developer check (/aoe pin edge <yd>): now and then the marker goes to a point on the area's EDGE, read
-- but never fitted: the error there is the real error of the drawn circle, measured by the game itself.
K.FAR = nil
K.far = { n = 0, sum = 0, max = 0, last = 0 }
local function nextMicro()
    local m = K.micro
    if K.FAR then
        st.farTurn = (st.farTurn or 0) + 1
        if st.farTurn % 6 == 0 then
            st.farA = ((st.farA or 0) + 2.4) % (2 * math.pi)
            return m.n - st.pn + K.FAR * cos(st.farA), m.w - st.pw + K.FAR * sin(st.farA), 3000
        end
    end
    st.idx = st.idx % #MICRO + 1
    local o = MICRO[st.idx]
    local r = st.precise and not K.FAR and (st.lockedHt or #buf >= 8) and FINE_RADIUS or K.MICRO_R
    if st.how == "follow" and not K.FAR then
        -- Near tangency pick the point with the strongest angular response
        -- next frame. The two factors approximate the projection Jacobian.
        local yaw = st.yaw + st.yawRate * st.interval
        local n, w = m.n - st.pn, m.w - st.pw
        local pitch = st.pitch
        local far = n*n+w*w > 36
        if far then pitch = pitch + st.pitchRate * st.interval end
        local cy, sy, cp = cos(yaw), sin(yaw), cos(pitch)
        local f = n*cy + w*sy
        local bias = st.ht*sin(pitch) + (n*n+w*w+st.ht*st.ht)/st.dist
        local z = f*cp + bias
        if abs(f) < 2 or abs(z) < 1.2 then
            local best, score
            for i, point in ipairs(MICRO) do
                local a = f + r * (point[1]*cy + point[2]*sy)
                local correction = far and r*(r+2*(n*point[1]+w*point[2]))/st.dist or 0
                local quality = abs(a * (a*cp + bias + correction))
                if far and abs(z) < 1.2 and (st.noise or 0) > 0.08 then
                    -- Alternate sides of the tangent only for noisy samples.
                    local sign = st.frame % 2 == 0 and 1 or -1
                    quality = sign * (a*cp + bias + correction)
                elseif st.placed and st.placed.key == 2000+i then
                    quality = quality * 1.06
                end
                if not score or quality > score then best, score = i, quality end
            end
            st.idx, o = best, MICRO[best]
        elseif st.placed and (st.placed.wn - m.n)^2 + (st.placed.ww - m.w)^2 <= (r+0.003)^2 then
            return
        end
    end
    return m.n - st.pn + o[1] * r, m.w - st.pw + o[2] * r, 2000 + st.idx
end

-- next candidate whose spot is inside the middle of the screen (with the current camera)
local function nextPoint(base, yaw)
    if K.micro then return nextMicro() end
    local W, H = UIParent:GetWidth(), UIParent:GetHeight()
    local Fn, Fw = cos(yaw), sin(yaw)
    local Rn, Rw = sin(yaw), -cos(yaw)
    -- every third point: the center of one of my areas, when it is on the screen. Its reading is the truth
    -- of where that area's ground is on the screen right now (0.4.20: while running and turning, the camera
    -- fitted to points ahead of the character put the areas behind it ~100 px off, with 0.8 px residuals)
    local areas = K.areas
    st.turn = (st.turn or 0) + 1
    if st.ok and areas and #areas > 0 and st.turn % 3 == 0 then
        for _ = 1, #areas do
            st.areaIdx = (st.areaIdx or 0) % #areas + 1
            local a = areas[st.areaIdx]
            local x, y = ns.Ground.Project(base, a[1], a[2], 0)
            if x and x > W * 0.05 and x < W * 0.95 and y > H * 0.06 and y < H * 0.94 then
                return a[1], a[2], 1000 + st.areaIdx
            end
        end
    end
    for _ = 1, #CANDIDATES do
        st.idx = st.idx % #CANDIDATES + 1
        local sc = K.candidateScale or 1 -- developer test: points close to the character (/aoe pin near)
        local f, r = CANDIDATES[st.idx][1] * sc, CANDIDATES[st.idx][2] * sc
        local dn, dw = f * Fn + r * Rn, f * Fw + r * Rw
        if not st.ok then return dn, dw, st.idx end
        local x, y = ns.Ground.Project(base, dn, dw, 0)
        if x and x > W * 0.1 and x < W * 0.9 and y > H * 0.12 and y < H * 0.88 then return dn, dw, st.idx end
    end
    -- nothing safe: the nearest point straight ahead
    st.idx = 8
    return 6 * Fn, 6 * Fw, 8
end

-- The camera now from the readings in `buf` (state in `st`). Separate from K.Update so the replay tool
-- (tools/track_replay.lua) runs exactly this code on real /aoe probe readings.
-- Several points: first that fits within 3 px wins:
--   1. yaw, pitch, their rates and the distance on the last 0.12 s (the normal case);
--   1b. the same with the aim height free, when 1 is above 1.5 px (the saved aim height is wrong);
--   2. yaw, pitch and distance on the newest 0.05 s: a camera that hit a wall or ceiling changes its
--      distance at once, and an older window mixes both distances (probe 2: 60-150 px rms at the hits);
--   3. a restart from several directions (first frame, very fast turn).
-- One or two points: the angles from the newest, with the trusted distance.
K.opts = { short = true } -- the ladder's step 2 (off only in the replay comparison)
K.stats = { place = 0, restart = 0 } -- counted for the developer panel
K.checks = { n = 0, sum = 0, max = 0, lagSum = 0, last = 0 } -- area-center checks (developer panel)
local JUMP_PX = 4 -- the newest reading this far from where the camera was heading = the camera jumped
-- the angles and their rates with the distance kept (0.4.28). Accepted only when the readings agree with it
-- (a wall pushing the camera in misses them, and the full fit with the distance free takes over).
-- Accepted within 3x the readings' own noise (live on Forever: 0.01 px rms, so 0.5 px): the game can change
-- the distance by itself (easing the camera back out after a wall or a tree) and a loose limit kept the old
-- distance through that.
local function movingOk() return math.max(0.5, 3 * (st.noise or 0.5)) end
local function movingFit(base, p, rows, now, trusted)
    local q = { yaw = p.yaw, yawRate = p.yawRate, pitch = p.pitch, pitchRate = p.pitchRate, dist = trusted, ht = p.ht }
    local r = K.Fit(base, q, { "yaw", "yawRate", "pitch", "pitchRate" }, rows, now, 4)
    if not r or r > movingOk() then return false end

    for k, v in pairs(q) do p[k] = v end
    p.rms = r
    return true
end

-- The measured ray can intersect the sphere around the camera's pivot
-- twice. Each depth leaves two possible signs of the horizontal forward
-- coordinate. Start on the branch nearest the predicted pose so a turn
-- starting broadside cannot flip the drawing to the other side.
local function nearestPose(base, m, dist, ht, yaw, pitch, repeated)
    local x, y = (m.mx - base.cx) / base.f, (m.my - base.cy) / base.f
    local horizontal = m.n*m.n + m.w*m.w
    local a = 1 + x*x + y*y
    local disc = dist*dist - a * (dist*dist - horizontal - ht*ht)
    if disc <= 0 then return yaw, pitch end
    local root = sqrt(disc)
    local axis = math.atan2(m.w, m.n)
    local best, by, bp = math.huge, yaw, pitch
    for i = -1, 1, 2 do
        local depth = (dist + i*root) / a
        local right = depth*x
        if depth > 0.3 then
            -- A subpixel error at tangency can make the squared forward
            -- distance slightly negative. Keep that branch at its limit.
            local f = sqrt(math.max(0, horizontal - right*right))
            for j = -1, 1, 2 do
                local p = wrapPi(math.atan2(depth*y, depth-dist) + math.atan2(ht, j*f))
                local dy = wrapPi(axis + math.atan2(right, j*f) - yaw)
                local cost = dy*dy + 2*(pitch-p)^2
                if repeated and horizontal > ht*ht then
                    -- Stepped mouse input can leave identical readings in
                    -- between jumps. Use the recent direction to choose a
                    -- branch, without moving the drawing during those pauses.
                    local yStep = st.stepYaw + 0.8*(st.stepYaw - st.priorYaw)
                    local pStep = st.stepPitch + 0.8*(st.stepPitch - st.priorPitch)
                    cost = (dy - 0.7*yStep)^2 + 2*(pitch + 0.7*pStep - p)^2
                end
                if st.resume and st.lastWhy == "clamped" then
                    -- A reference can reappear across the screen after an orbit.
                    -- Discount the old yaw first, then relax the pitch prior
                    -- toward the same neutral elevation as a cold start.
                    local gap = math.min(0.5, st.resume)
                    local center = pitch + (rad(35)-pitch)*math.min(1, math.max(0, (gap-0.2)*4))
                    -- At the side edge, a short continuation of the incoming
                    -- tilt is more informative than a neutral elevation.
                    if abs(x) > abs(y) then center = pitch + (st.entryPitchRate or 0)*math.min(gap*0.4, 0.08) end
                    cost = dy*dy/(1+60*gap*gap) + 3*(center-p)^2
                end
                if p >= LIMITS.pitch[1] and p <= LIMITS.pitch[2] and cost < best then
                    best, by, bp = cost, yaw + dy, p
                end
            end
        end
    end
    return by, bp
end

-- Once scale is calibrated, solve the angles against this frame's projection.
-- Near a side view a single marker barely constrains one axis. Regularize
-- that axis toward the predicted angle instead of fitting a different zoom.
local function follow(base, now, ht, m)
    local dt = now - st.t
    if not (dt > 0 and dt < 0.12) then return end
    st.interval, st.ht = dt, ht
    local dist = st.distTrusted * base.zoom / st.zoomAtTrusted
    -- A sudden stop can have the same projection as a continued turn on
    -- the other side of a tangent. Prefer the measured stationary pose.
    local prior = { yaw = st.yaw, pitch = st.pitch, zoom = dist, target = ht, f = base.f, cx = base.cx, cy = base.cy }
    local px, py = ns.Ground.Project(prior, m.n, m.w, 0)
    local settle = st.lockedHt and math.max(0.002, 3 * st.noise) or 0.05
    if st.turning or abs(st.yawRate) + abs(st.pitchRate) > 0.1 then settle = 0.05 end
    if px and abs(px - m.mx) < settle and abs(py - m.my) < settle then
        st.yawRate, st.pitchRate = 0, 0
        st.followStill = (st.followStill or 0) + 1
    else
        st.followStill = 0
    end
    local yaw0 = st.yaw + dt * st.yawRate
    local pitch0 = st.pitch + dt * st.pitchRate
    -- Near a tangent, two poses can have the same projection over
    -- several frames. Carry only small, consistent changes in velocity.
    local far = m.n*m.n + m.w*m.w > 36 and st.lockedHt
    if far and st.accelT == st.t and st.followStill == 0 then
        yaw0 = yaw0 + 1.25 * dt * st.accelY
        pitch0 = pitch0 + 1.25 * dt * st.accelP
    end
    local yaw, pitch = yaw0, pitch0
    local repeated = not st.resume and st.cadence and now-st.stepT < 0.16
        and abs(now-st.stepT-st.cadence) < 0.032
    local fromRest = st.yawRate == 0 and st.pitchRate == 0
    if repeated and px and (px-m.mx)^2 + (py-m.my)^2 > 25 then fromRest = true end
    if fromRest and (not px or abs(px-m.mx) > 1 or abs(py-m.my) > 1) then
        yaw, pitch = nearestPose(base, m, dist, ht, yaw0, pitch0, repeated)
    end
    local f = base.f
    local lambda = 1.5 + (st.lockedHt and math.max(0, st.noise - 0.02)^2 * 1000 or 0)
    if far then lambda = lambda + 30 end
    local rms
    for i = 1, 6 do
        local forward = m.n * cos(yaw) + m.w * sin(yaw)
        local right = m.n * sin(yaw) - m.w * cos(yaw)
        local cp, sp = cos(pitch), sin(pitch)
        local up = forward * sp - ht * cp
        local depth = dist + forward * cp + ht * sp
        if depth < 0.3 then return end
        local x, y = right * f / depth, up * f / depth
        local dx, dy = m.mx - base.cx - x, m.my - base.cy - y
        rms = sqrt((dx*dx + dy*dy) * 0.5)
        if rms < 0.001 or i == 6 or st.followStill > 0 then break end
        local a, b = (f * forward + x * right * cp) / depth, x * up / depth
        local c, d = right * (y * cp - f * sp) / depth, (f * (depth - dist) + y * up) / depth
        local aa, ab, bb = a*a+c*c+lambda, a*b+c*d, b*b+d*d+lambda
        local u, v = a*dx+c*dy+lambda*(yaw0-yaw), b*dx+d*dy+lambda*(pitch0-pitch)
        local det = aa*bb - ab*ab
        yaw = yaw + (u*bb - v*ab)/det
        pitch = math.max(LIMITS.pitch[1], math.min(LIMITS.pitch[2], pitch + (v*aa - u*ab)/det))
    end
    if rms > 2 then return end
    if fromRest and not st.resume and abs(yaw-st.yaw)+abs(pitch-st.pitch) > 0.08 then
        local interval = st.stepT and now-st.stepT
        st.cadence = interval and interval > 0.04 and interval < 0.16 and interval or nil
        st.priorYaw, st.priorPitch = st.stepYaw, st.stepPitch
        st.stepT, st.stepYaw, st.stepPitch = now, yaw-st.yaw, pitch-st.pitch
    end
    local function rate(old, delta)
        return math.max(-10, math.min(10, 0.2 * old + 0.8 * delta / dt))
    end
    local function velocityChange(delta, rate, old)
        local v = delta / dt - rate
        if abs(v) > 0.9 then return 0 end
        return 0.5 * (old or 0) + 0.4 * v
    end
    st.accelY = velocityChange(yaw - st.yaw, st.yawRate, st.accelY)
    st.accelP = velocityChange(pitch - st.pitch, st.pitchRate, st.accelP)
    st.accelT = now
    st.yawRate, st.pitchRate = rate(st.yawRate, yaw-st.yaw), rate(st.pitchRate, pitch-st.pitch)
    st.yaw, st.pitch, st.dist, st.rms, st.t = wrapPi(yaw), pitch, dist, rms, now
    st.zoomAtDist, st.distRate, st.goodT, st.reason, st.how = base.zoom, 0, now, "ok", "follow"
    return { yaw = st.yaw, pitch = pitch, dist = dist, ht = ht, rms = rms, points = 1, how = "follow" }
end

function K.Solve(base, now, facing, zoom, ht)
    -- the camera jumped (a mouse drag moves it in steps; a flick turns it many degrees in one frame): the
    -- readings from before the jump describe another camera, and fitting them together left the areas
    -- 11 px (32 max) off while dragging (the player's live test, 0.4.20). Keep only the newest reading: with the
    -- distance known, one point gives the new angles exactly.
    local newest = buf[#buf]
    if K.micro and not K.FAR and st.ok and st.distTrusted and st.precise and newest and newest.t == now
        and (st.lockedHt or (st.turning and not (st.zoomChangedT and now - st.zoomChangedT < 0.5))) then
        local out = follow(base, now, ht, newest)
        if out then return out end
    end
    -- only from a usable camera (last fit under 3 px), and not again for 0.05 s: a wrong
    -- distance or aim height also misses every new reading, and those need the older readings to be fixed
    if st.ok and st.yaw and newest and newest.t == now and #buf > 1 and (st.rms or 9) < 3
        and (st.how == "full" or st.how == "single" or st.how == "moving") and not (st.jumpT and now - st.jumpT < 0.05) then
        local dt = now - st.t
        local c = { yaw = st.yaw + st.yawRate * dt, pitch = st.pitch + st.pitchRate * dt,
            zoom = st.dist and st.zoomAtDist and (st.dist * zoom / st.zoomAtDist) or zoom,
            target = (st.htFit and st.htFitT and now - st.htFitT < 3) and st.htFit or ht, f = base.f, cx = base.cx, cy = base.cy }
        local x, y = ns.Ground.Project(c, newest.n, newest.w, 0)
        -- a miss well beyond what the current fit leaves anyway (running + dragging fits at ~2.7 px)
        local lim = math.max(JUMP_PX, 3 * (st.rms or 0))
        if x and (abs(x - newest.mx) > lim or abs(y - newest.my) > lim) then
            for i = #buf - 1, 1, -1 do table.remove(buf, i) end
            K.stats.jump = (K.stats.jump or 0) + 1
            st.jumpT = now
        end
    end
    -- 0.4.28: nothing moved the camera for a while (no camera input, same facing, place and zoom): its
    -- readings all describe the same camera, so all of them are fitted together (up to STILL_MAX s). The
    -- marker's points are close together (around one totem), and averaging is what beats the reading noise.
    local changing = not st.changeT or now - st.changeT <= WINDOW -- something just moved the camera
    local win = WINDOW
    -- 0.4.28 micro marker: only as long as the readings need it. Live on Forever they are exact to 0.01 px,
    -- the short window is exact already, and a long one lags whenever the game moves the camera by itself
    -- (easing it back out after a tree: 23 px at the area's edge for a second in the live client).
    local longest = STILL_MAX
    if K.micro then longest = WINDOW + math.max(0, math.min(1, ((st.noise or 0.5) - 0.05) / 0.25)) * (STILL_MAX - WINDOW) end
    if st.changeT and now - st.changeT > WINDOW then win = math.min(longest, now - st.changeT) end
    local rows = recent(now, win)
    local d = distinct(rows)
    if d < 3 then
        -- few clean readings this instant (points off screen, low fps): a slightly longer stretch
        rows = recent(now, EXT_WINDOW)
        d = distinct(rows)
    end
    -- the distance trusted for a single point: from the last good several-point fit, scaled by any zoom
    -- change since (GetCameraZoom alone is wrong under roofs, and 7% off outdoors in the player's recording)
    local trusted = st.distTrusted and st.zoomAtTrusted and (st.distTrusted * zoom / st.zoomAtTrusted) or nil
    -- an aim height just fitted (step 1b) is used until the saved one catches up
    if st.htFit and st.htFitT and now - st.htFitT < 3 then ht = st.htFit end
    local p = {
        yaw = st.yaw or (facing or 0), yawRate = st.yawRate or 0, pitch = st.pitch or rad(35), pitchRate = st.pitchRate or 0,
        dist = st.dist and st.zoomAtDist and (st.dist * zoom / st.zoomAtDist) or zoom, ht = ht,
    }
    if st.t > 0 and st.yaw then
        -- start from the last motion carried to now
        local dt = now - st.t
        p.yaw, p.pitch = st.yaw + st.yawRate * dt, math.max(LIMITS.pitch[1], math.min(LIMITS.pitch[2], st.pitch + st.pitchRate * dt))
    end
    -- the marker could not move for a few frames (world map open): its one point keeps the angles at once
    -- with the trusted distance; older readings of other points would mix a still and a moving camera
    local stuck = st.placed and (st.frame - st.placedFrame) > 2
    local function single()
        if #rows < 1 then return nil end
        local q = { yaw = p.yaw, yawRate = 0, pitch = p.pitch, pitchRate = 0, dist = trusted or p.dist or zoom, ht = ht }
        local one = { rows[#rows] }
        local r = K.Fit(base, q, { "yaw", "pitch" }, one, now, st.ok and 8 or 15)
        if not r or r > 3 then
            -- far from the last camera (first frame): a few starts
            for k = 0, 7 do
                local q2 = { yaw = (facing or 0) + k * math.pi / 4, yawRate = 0, pitch = rad(35), pitchRate = 0, dist = q.dist, ht = ht }
                local r2 = K.Fit(base, q2, { "yaw", "pitch" }, one, now, 15)
                if r2 and (not r or r2 < r) then r, q = r2, q2 end
            end
        end
        if r and r <= 3 then return r, q end
    end
    local rms, how
    if stuck and trusted then
        rms, p = single()
        how = "single"
    elseif d >= 3 and #rows >= 4 and trusted and changing and st.ok and K.opts.moving ~= false
        and not (st.zoomChangedT and now - st.zoomChangedT < 0.8)
        -- A wall can push the actual camera well inside its zoom setting.
        -- When the game releases it, fitting only angles would bend the circle.
        and not (K.micro and st.precise and not st.turning and trusted < zoom - 0.5)
        and movingFit(base, p, rows, now, trusted) then
        -- 0.4.28: the camera is moving (a drag, a turn): its distance does not change with it (only the zoom
        -- or a wall changes it), so the distance learned while still is kept and only the angles and their
        -- rates are fitted. The marker's points are close together (one totem), and with the distance free
        -- too the reading noise (+-1 px) bent the fit: 9 px off (33 max) while orbiting; with it kept, see tests.
        rms, how = p.rms, "moving"
    elseif d >= 3 and #rows >= 4 then
        if K.micro and win < 2 * WINDOW and K.opts.distRate ~= false
            and not (ns.Ground.CameraInputActive and ns.Ground.CameraInputActive()) then
            -- 0.4.28: on the short window the camera's distance may be changing by itself (the game easing it
            -- back out after a tree or a wall): fitted with a rate, or the drawing lags behind it
            p.distRate = st.distRate or 0
            rms = K.Fit(base, p, { "yaw", "yawRate", "pitch", "pitchRate", "dist", "distRate" }, rows, now, st.ok and 6 or 12)
        else
            p.distRate = nil
            rms = K.Fit(base, p, { "yaw", "yawRate", "pitch", "pitchRate", "dist" }, rows, now, st.ok and 4 or 12)
        end
        how = "full"
        -- the readings' own noise: what a clean fit leaves while nothing moves the camera
        if rms and rms < 3 and d >= 4 and now - (st.changeT or now) > WINDOW then
            st.noise = st.noise and (st.noise + 0.05 * (rms - st.noise)) or rms
        end
        st.badFrames = (not rms or rms > 1.5) and (st.badFrames or 0) + 1 or 0
        if st.badFrames >= 10 and d >= 4 and #rows >= 6 and not (st.aimT and now - st.aimT < 0.5) then
            st.aimT = now
            -- 1b) the aim height itself is wrong (another race or form, a bad saved value): with it free the
            -- readings fit again. Without this, 0.55 yd off kept every fit above 3 px and nothing was learned.
            local q = { yaw = p.yaw, yawRate = p.yawRate, pitch = p.pitch, pitchRate = p.pitchRate, dist = p.dist, ht = ht }
            local r = K.Fit(base, q, { "yaw", "yawRate", "pitch", "pitchRate", "dist", "ht" }, rows, now, 12)
            if r and r < 1.5 and (not rms or r < 0.5 * rms) then rms, p, how = r, q, "aim" end
        end
        if not rms or rms > 3 then
            -- 2) newest readings only, distance free (a camera bumped by a wall)
            local short = K.opts.short and recent(now, SHORT_WINDOW) or {}
            if #short < 3 then short = { rows[#rows - 2], rows[#rows - 1], rows[#rows] } end
            if K.opts.short and distinct(short) >= 2 then
                local q = { yaw = p.yaw, yawRate = p.yawRate, pitch = p.pitch, pitchRate = p.pitchRate, dist = p.dist, ht = ht }
                local r = K.Fit(base, q, { "yaw", "pitch", "dist" }, short, now, 10)
                if r and r <= 3 and (not rms or r < rms) then rms, p, how = r, q, "short" end
            end
        end
        if (not rms or rms > 3) and not st.ok and not (st.restartT and now - st.restartT < 1) then
            -- 3) lost (first frame, no camera for 0.35 s): restart from several directions, keep the best.
            -- Only when lost, at most once a second (0.4.18: twice a second while turning, 60 ms each).
            st.restartT = now
            K.stats.restart = K.stats.restart + 1
            local best, bestP
            for k = 0, 7 do
                for _, pp in ipairs({ rad(25), rad(55) }) do
                    local q = { yaw = (facing or 0) + k * math.pi / 4, yawRate = 0, pitch = pp, pitchRate = 0,
                        dist = p.dist, ht = ht }
                    local r = K.Fit(base, q, { "yaw", "yawRate", "pitch", "pitchRate", "dist" }, rows, now, 8)
                    if r and (not best or r < best) then best, bestP = r, q end
                end
            end
            if best and best < (rms or math.huge) then rms, p, how = best, bestP, "restart" end
        end
    elseif #rows >= 1 and (trusted or not st.ok) and not (K.micro and st.ok) then
        -- (0.4.28: not with the micro marker once the camera is known: one point next to the camera's pivot
        -- solved alone was up to 80 px off; the last camera is held for the 2-3 frames until 3 points)
        -- one or two points only (the marker could not move, points off the screen, first frames):
        -- the angles from the newest, distance trusted. Not as a rescue for a failed several-point fit:
        -- on the probes it picked a stale distance there and missed by hundreds of pixels.
        rms, p = single()
        how = "single"
    end

    local good = rms and rms <= 3
    st.how = good and how or nil
    if good then
        st.ok, st.yaw, st.pitch, st.dist, st.t, st.rms = true, wrapPi(p.yaw), p.pitch, p.dist, now, rms
        st.distRate = p.distRate or 0
        st.yawRate, st.pitchRate, st.zoomAtDist = p.yawRate or 0, p.pitchRate or 0, zoom
        if K.micro and not K.FAR and st.turning and not st.distTrusted and how == "single" and rms < 0.05
            and (K.micro.n - st.pn)^2 + (K.micro.w - st.pw)^2 > 4 then
            -- If a drag preceded the first sample, a short moving fit cannot
            -- separate a zoom error from acceleration. Use the requested
            -- distance provisionally until we can measure a stationary pose.
            -- A point right below the pivot still needs multiple angles.
            st.distTrusted, st.zoomAtTrusted, st.trustedT, st.precise = zoom, zoom, now, true
        end
        if how == "full" and d >= 4 and rms < 0.8 and not stuck then
            -- smoothed: one fit across a sudden change (map opened, camera bumped) must not bend it
            local prev = st.distTrusted and st.zoomAtTrusted and (st.distTrusted * zoom / st.zoomAtTrusted)
            st.distTrusted = prev and (prev + 0.25 * (p.dist - prev)) or p.dist
            st.zoomAtTrusted, st.trustedT = zoom, now
            st.precise = rms < 0.05 or (st.precise and rms < 0.08)
        end
        st.goodT = now
        st.reason = "ok"
        if how == "aim" then st.htFit, st.htFitT = p.ht, now end
        if how == "full" or how == "aim" then K.Learn(base, now, ht) end
        return { yaw = st.yaw, pitch = st.pitch, dist = st.dist, ht = p.ht or ht, rms = rms, points = d, how = how }
    end
    if st.ok and st.goodT and now - st.goodT > HOLD then
        st.ok = false
        st.reason = st.lastWhy or "lost"
    end
    if st.ok and st.goodT and now - st.goodT <= HOLD then
        -- a short gap (no clean reading this frame): the same camera carried on with its motion, so the
        -- drawing never switches to another method for a frame (the 0.4.14 flicker)
        local dt = now - st.t
        return { yaw = wrapPi(st.yaw + st.yawRate * dt), pitch = st.pitch + st.pitchRate * dt, dist = st.dist, ht = ht,
            rms = st.rms, points = d, held = true, how = "held" }
    end
    return nil
end

-- A tiny vertical aim error looks like a zoom change over several closely
-- spaced points. Resolve it during the opening sweep, while the points
-- are still spread out. Keep the correction local to this set of totems.
local function lockCamera(base, now, ht)
    if #buf < 8 or st.lockedHt or not st.ok or st.lastReading ~= now
        or (st.sampleT and now - st.sampleT < 0.12) then return end
    local rows = recent(now, 0.4)
    if #rows < 8 or distinct(rows) < 6 then return end
    st.sampleT = now
    local p = { yaw=st.yaw, pitch=st.pitch, dist=st.dist, ht=ht, yawRate=0, pitchRate=0, fine=true }
    local rms = K.Fit(base, p, { "yaw", "pitch", "dist", "ht" }, rows, now, 6)
    if not rms or rms > 0.65 or abs(p.ht - ht) > 0.12 then return end
    local moving = K.Fit(base, { yaw=p.yaw, pitch=p.pitch, dist=p.dist, ht=p.ht,
        yawRate=0, pitchRate=0, fine=true }, { "yaw", "pitch", "yawRate", "pitchRate" }, rows, now, 3)
    if not moving or (rms > 0.001 and moving < 0.72*rms) then return end
    if rms > 0.04 and (#rows < 11 or now - st.changeT < 0.24) then return end
    -- Prefer the nominal camera distance and the saved height whenever
    -- those estimates already explain the observations at the noise floor.
    local function prefer(zoom, target, free)
        local q = { yaw=p.yaw, pitch=p.pitch, dist=zoom, ht=target, yawRate=0, pitchRate=0, fine=true }
        local r = K.Fit(base, q, free, rows, now, 4)
        if r and r <= math.max(0.001, rms*1.15) then p, rms = q, r end
    end
    prefer(base.zoom, p.ht, { "yaw", "pitch", "ht" })
    prefer(p.dist, ht, { "yaw", "pitch" })
    local q = {yaw=p.yaw, pitch=p.pitch, dist=base.zoom, ht=ht, yawRate=0, pitchRate=0, fine=true}
    local nominal = K.Fit(base, q, {"yaw", "pitch"}, rows, now, 4)
    if nominal and abs(p.ht-ht) < 0.006 and nominal <= math.max(0.018, 1.3*rms) then p, rms = q, nominal end
    st.yaw, st.pitch, st.dist, st.rms = p.yaw, p.pitch, p.dist, rms
    st.yawRate, st.pitchRate, st.distRate, st.noise = 0, 0, 0, rms
    st.t, st.goodT, st.reason, st.how = now, now, "ok", "full"
    st.distTrusted, st.zoomAtTrusted, st.zoomAtDist = p.dist, base.zoom, base.zoom
    st.lockedHt, st.lockedMount, st.precise = p.ht, K.AimKey(), true
    return {yaw=p.yaw, pitch=p.pitch, dist=p.dist, ht=p.ht, rms=rms, points=#rows, how="full"}
end

-- Called every frame by Ground.Update. Returns the camera { yaw, pitch, dist, ht, rms } for drawing now,
-- or nil (and why) when the marker gives nothing usable.
function K.Update(base, pn, pw, map, facing, uiScale, wanted)
    local N = ns.Nav
    local g = ns.db.ground
    st.frame = st.frame + 1
    if not wanted or g.navAnchor == "off" or not (N and N.Available()) or N.probe then
        if N and not N.probe and (N.state.ours or N.state.saved) then N.Release(wanted and "off" or "notNeeded") end
        st.reason = N and N.probe and "probe" or "off"
        if not wanted then K.Reset() end
        return nil
    end
    if g.navAnchor == "free" and N.UserBusy and N.UserBusy() then
        st.reason, N.state.reason = "userWaypoint", "userWaypoint"
        return nil
    end
    local now = (GetTimePreciseSec and GetTimePreciseSec()) or GetTime()
    if st.lockedHt and st.lockedMount ~= K.AimKey() then K.Reset() end
    local ht = st.lockedHt or K.AimHeight()
    if st.lastZoom and abs((base.zoom or 0) - st.lastZoom) > 0.01 then st.zoomChangedT = now end
    st.lastZoom = base.zoom
    -- the last moment anything could have moved the camera: your camera input, turning, walking, zooming
    st.turning = (ns.Ground.CameraInputActive and ns.Ground.CameraInputActive())
        or (st.lastFacing and abs(wrapPi((facing or 0) - st.lastFacing)) > 1e-4)
    local moved = st.turning
        or (st.lastPn and (abs(pn - st.lastPn) > 0.01 or abs(pw - st.lastPw) > 0.01))
        or (st.zoomChangedT == now)
    if moved or not st.changeT then st.changeT = now end
    st.lastFacing, st.lastPn, st.lastPw = facing or 0, pn, pw
    -- 1) the point placed at least one frame ago, where the game draws it now (with today's camera)
    local check, far, holdPoint
    if st.placed and st.frame - st.placedFrame >= 1 and N.state.ours and N.state.map == map then
        local x, y = N.Measure(uiScale)
        if x and st.placed.key >= 3000 then
            far = { n = st.placed.wn - pn, w = st.placed.ww - pw, x = x, y = y }
        elseif x then
            K.AddReading(now, st.placed.wn - pn, st.placed.ww - pw, x, y, st.placed.key, base.zoom)
            if st.placed.key >= 1000 then
                -- an area's center: where the camera before this reading would have put it (lag)
                check = { n = st.placed.wn - pn, w = st.placed.ww - pw, x = x, y = y }
                if st.ok and st.yaw then
                    local dt = now - st.t
                    local c = { yaw = st.yaw + st.yawRate * dt, pitch = st.pitch + st.pitchRate * dt, zoom = st.dist,
                        target = st.htFit or ht, f = base.f, cx = base.cx, cy = base.cy }
                    local px, py = ns.Ground.Project(c, check.n, check.w, 0)
                    if px then check.lag = sqrt((px - x) ^ 2 + (py - y) ^ 2) end
                end
            end
        else
            st.lastWhy = y
            -- Swapping positions on every failed read makes the minimap
            -- dance while the waypoint is clamped. Keep reading the same
            -- point until it is visible again or its totem changes.
            holdPoint = y == "stale" or (K.micro and not K.FAR and
                (st.placed.wn - K.micro.n)^2 + (st.placed.ww - K.micro.w)^2 <= (K.MICRO_R+0.003)^2)
        end
    end
    -- Retain the calibrated scale, but never extrapolate through a gap.
    -- A single duplicate after moving a pin gets one frame to catch up.
    if holdPoint and st.lastWhy ~= "stale" and st.lastReading then
        if not st.resume then st.entryPitchRate, st.stepT, st.cadence = st.pitchRate, nil, nil end
        st.t, st.reason, st.resume = now, "lost", now - st.lastReading
        st.yawRate, st.pitchRate, st.accelT = 0, 0, nil
        return nil
    end
    -- 2) the camera now
    local out
    if st.parked then out = K.CheckParked(base, now, pn, pw, ht) end
    if not out and K.micro and not K.FAR then out = lockCamera(base, now, ht) end
    if not out then out = K.Solve(base, now, facing, base.zoom, ht) end
    if st.resume and st.lastReading == now then
        -- The displacement over the whole gap is not a one-frame velocity.
        st.resume, st.accelT, st.yawRate, st.pitchRate = nil, nil, 0, 0
    end
    if K.micro and not K.FAR and st.turning and out and st.lastReading == now then
        local m = buf[#buf]
        local x, y = ns.Ground.Project({ yaw=out.yaw, pitch=out.pitch, zoom=out.dist, target=out.ht,
            f=base.f, cx=base.cx, cy=base.cy }, m.n, m.w, 0)
        if not x or (x-m.mx)^2 + (y-m.my)^2 > 16 then
            st.reason, out = "lost", nil
        end
    end
    if check and out then
        -- and where the camera drawn this frame puts it: the error the player sees at that area
        local c = { yaw = out.yaw, pitch = out.pitch, zoom = out.dist, target = out.ht, f = base.f, cx = base.cx, cy = base.cy }
        local px, py = ns.Ground.Project(c, check.n, check.w, 0)
        if px then
            local e = sqrt((px - check.x) ^ 2 + (py - check.y) ^ 2)
            K.checks.n = K.checks.n + 1
            K.checks.sum = K.checks.sum + e
            if e > K.checks.max then K.checks.max = e end
            K.checks.lagSum = K.checks.lagSum + (check.lag or 0)
            K.checks.last = e
        end
    end
    if far and out then
        local c = { yaw = out.yaw, pitch = out.pitch, zoom = out.dist, target = out.ht, f = base.f, cx = base.cx, cy = base.cy }
        local px, py = ns.Ground.Project(c, far.n, far.w, 0)
        if px then
            local e = sqrt((px - far.x) ^ 2 + (py - far.y) ^ 2)
            K.far.n, K.far.sum, K.far.last = K.far.n + 1, K.far.sum + e, e
            K.far.lastT = GetTime()
            if e > K.far.max then K.far.max = e end
        end
    end
    -- still camera: the marker parks on one point (the minimap pin stops dancing) until that point moves
    -- (micro marker: only a camera that really stands still; a slow drift, 0.5 deg/s, parked and unparked
    -- every ~0.7 s, each time restarting its rate from zero: small steps of the circle)
    -- Tiny changes in the fitted rates can be measurement noise. Verify
    -- that a single, stationary camera explains an entire sample window
    -- before parking. This also keeps a quiet minimap quiet during idle.
    if K.micro and st.precise and not K.FAR and not st.parked and out and out.how == "full"
        and now - st.changeT > 0.35 and (not st.idleT or now - st.idleT > 0.15) then
        st.idleT = now
        local rows = recent(now, 0.35)
        if #rows >= 8 and distinct(rows) >= 5 then
            local p = { yaw=out.yaw, pitch=out.pitch, dist=out.dist, ht=out.ht, yawRate=0, pitchRate=0, fine=true }
            local rms = K.Fit(base, p, { "yaw", "pitch", "dist" }, rows, now, 4)
            local moving
            if rms and rms < 0.018 then
                local q = { yaw=p.yaw, pitch=p.pitch, dist=p.dist, ht=p.ht, yawRate=0, pitchRate=0, fine=true }
                moving = K.Fit(base, q, { "yaw", "pitch", "yawRate", "pitchRate" }, rows, now, 4)
            end
            if moving and moving >= 0.75 * rms then
                st.yaw, st.pitch, st.dist, st.rms = p.yaw, p.pitch, p.dist, rms
                st.yawRate, st.pitchRate, st.distRate = 0, 0, 0
                st.distTrusted, st.zoomAtTrusted, st.parked = p.dist, base.zoom, true
                out.yaw, out.pitch, out.dist, out.rms = p.yaw, p.pitch, p.dist, rms
            end
        end
    end
    local still = K.micro and 0.002 or 0.01
    if not st.parked and not K.FAR and out and out.how == "full" and out.rms < 1 and st.distTrusted
        and abs(st.yawRate or 0) < still and abs(st.pitchRate or 0) < still
        and not (st.zoomChangedT and now - st.zoomChangedT < 0.8) then
        st.stillSince = st.stillSince or now
        -- parked on an ordinary point (ahead, far from the character): an area's center is close to the
        -- character, where a slow turn moves the point less and is noticed later
        if now - st.stillSince >= PARK_AFTER and st.placed and (st.placed.key < 1000 or st.placed.key >= 2000) then st.parked = true end
    elseif not st.parked then
        st.stillSince = nil
    end
    if out and out.how == "follow" and st.followStill >= 3 then st.parked = true end
    if st.parked and K.micro and st.placed and ((st.placed.wn - K.micro.n)^2
        + (st.placed.ww - K.micro.w)^2 > K.MICRO_R^2 + 0.001) then
        -- The totem carrying the parked waypoint was replaced or recalled.
        st.parked, st.stillSince = nil, nil
    end
    if st.parked or holdPoint then return out end
    -- 3) next point (never with the world map open: the old one stays)
    local yaw = (st.ok and st.yaw) or (facing or 0)
    local cam = { yaw = yaw, pitch = st.pitch or rad(35), zoom = st.dist or base.zoom, target = ht, f = base.f, cx = base.cx, cy = base.cy }
    st.pn, st.pw = pn, pw
    local dn, dw, key = nextPoint(cam, yaw)
    if not dn or (st.placed and N.state.ours and N.state.map == map
        and abs(st.placed.tn - (pn + dn)) < 1e-5 and abs(st.placed.tw - (pw + dw)) < 1e-5) then return out end
    local ok = N.PlaceAt(pn, pw, dn, dw, map)
    if ok then
        st.placed = { wn = N.state.n or pn + dn, ww = N.state.w or pw + dw, tn = pn + dn, tw = pw + dw, key = key }
        st.placedFrame = st.frame
        K.stats.place = K.stats.place + 1
    end
    return out
end

-- Parked marker: the camera is the same as long as the parked point stays where the last camera puts it
-- (within PARK_TOL). Moving the camera, the character or the zoom moves it: then the marker starts
-- visiting points again at once and this frame is solved from the readings as usual.
function K.CheckParked(base, now, pn, pw, ht)
    local m = buf[#buf]
    local fresh = m and st.lastReading == now and st.placed and m.key == st.placed.key
    if fresh and st.ok then
        local c = { yaw = st.yaw, pitch = st.pitch, zoom = st.dist, target = ht, f = base.f, cx = base.cx, cy = base.cy }
        local x, y, depth = ns.Ground.Project(c, m.n, m.w, 0)
        -- 0.4.28: the tolerance follows the readings' own noise (the long fit's residual): a noisy reading
        -- of a still camera is not a move (it unparked and re-solved from one point: 70-110 px spikes)
        local tol = math.max(PARK_TOL, 3 * (st.rms or 0))
        if K.micro then
            -- 0.4.28 (the player's 12:04 video: the circle stood still, then jumped; stair steps while the camera
            -- drifted): the micro points sit next to the camera's pivot, where a turn barely moves them. A
            -- 0.75 px tolerance there let the area's edge, 20 yd away, drift ~30 px before anything moved.
            -- The tolerance at the point is the edge's allowance scaled by the lever (point vs edge distance
            -- from the pivot), never under 4x the readings' own noise (live 0.01 px).
            local lever = math.sqrt(m.n * m.n + m.w * m.w) + 0.5
            local edge = (K.EDGE_R or 20) + lever
            tol = math.max(4 * (st.noise or 0.05), 0.5 * lever / edge, 0.02)
        end
        -- Obstacles can push the camera in and the game eases it back out.
        -- Without input, accept only plausible radial motion about the
        -- screen center, never beyond the requested zoom.
        if x and K.micro and st.precise and st.changeT ~= now and st.dist <= base.zoom + 0.03
            and (abs(x - m.mx) > tol or abs(y - m.my) > tol) then
            local dx, dy = m.mx - base.cx, m.my - base.cy
            local r2 = dx*dx + dy*dy
            if r2 > 16 then
                local scale = ((x - m.mx)*dx + (y - m.my)*dy) / r2
                local step = depth * scale
                local miss = abs((x - m.mx)*dy - (y - m.my)*dx) / sqrt(r2)
                if step > -45 * (now - st.t) and step < 15 * (now - st.t)
                    and st.dist + step > 2 and st.dist + step <= base.zoom + 0.03 and miss < 0.05 then
                    st.dist = math.min(base.zoom, st.dist + step)
                    st.distTrusted, st.zoomAtTrusted, st.zoomAtDist = st.dist, base.zoom, base.zoom
                    c.zoom = st.dist
                    x, y = ns.Ground.Project(c, m.n, m.w, 0)
                end
            end
        end
        if x and abs(x - m.mx) <= tol and abs(y - m.my) <= tol then
            st.t, st.goodT, st.reason = now, now, "ok"
            st.yawRate, st.pitchRate = 0, 0
            return { yaw = st.yaw, pitch = st.pitch, dist = st.dist, ht = ht, rms = st.rms, points = 1, how = "parked" }
        end
    end
    st.parked, st.stillSince = nil, nil
    st.unparkedT = now
    st.changeT = now -- 0.4.28: the camera changed: back to the short window
    -- the readings of the parked point are older than the camera's change: only the newest one counts
    -- (micro marker: the last WINDOW of them is kept; they are exact readings of a slowly drifting camera
    -- and give its rate at once)
    local keepAfter = K.micro and (now - WINDOW) or math.huge
    for i = #buf - 1, 1, -1 do if buf[i].t < keepAfter then table.remove(buf, i) end end
    return nil
end

function K.AddReading(t, n, w, mx, my, key, zoom)
    buf[#buf + 1] = { t = t, n = n, w = w, mx = mx, my = my, key = key, zoom = zoom }
    K.lastRow = buf[#buf]
    while #buf > MAX_BUF do table.remove(buf, 1) end
    st.lastReading = t
end

-- Aim height: fitted with everything else on the last ~0.45 s, only when it can be trusted: camera turning
-- slowly, zoom not changing (a zoom in progress bent it to 2.8 yd in the player's recording), many spread readings
-- and a clean fit. One odd estimate does not move it: three in a row on the same side do. Kept per
-- character, apart for on foot and mounted (the camera aims higher on a mount).
local function aimKey() return isMounted() and "aimHeightMounted" or "aimHeight" end
K.AimKey = aimKey

function K.Learn(base, now, ht)
    if now - st.calT < 0.3 then return end
    if abs(st.yawRate or 0) > 0.5 or abs(st.pitchRate or 0) > 0.3 then return end
    local rows = recent(now, CAL_WINDOW)
    if #rows < 12 or distinct(rows) < 6 then return end
    local z0, z1 = math.huge, -math.huge
    for i = 1, #rows do
        local z = rows[i].zoom or 0
        if z < z0 then z0 = z end
        if z > z1 then z1 = z end
    end
    if z1 - z0 > 0.01 then return end
    if st.zoomChangedT and now - st.zoomChangedT < 0.8 then return end -- the camera still gliding to the zoom
    st.calT = now
    local p = { yaw = st.yaw, yawRate = st.yawRate, pitch = st.pitch, pitchRate = st.pitchRate, dist = st.dist, ht = ht }
    local rms = K.Fit(base, p, { "yaw", "yawRate", "pitch", "pitchRate", "dist", "ht" }, rows, now, 12)
    if not rms or rms > 1.0 then return end
    st.lastCal = { ht = p.ht, rms = rms, n = #rows, t = now }
    local diff = p.ht - ht
    local adopt
    if abs(diff) > 0.3 then
        -- far from what is known: needs confirming by three estimates that agree with each other
        local side = diff > 0 and 1 or -1
        if st.suspectSide == side then st.suspect = (st.suspect or 0) + 1 else st.suspectSide, st.suspect, st.suspectVals = side, 1, {} end
        st.suspectVals = st.suspectVals or {}
        table.insert(st.suspectVals, p.ht)
        while #st.suspectVals > 3 do table.remove(st.suspectVals, 1) end
        if st.suspect < 3 then return end
        local lo, hi, sum = math.huge, -math.huge, 0
        for _, v in ipairs(st.suspectVals) do lo, hi, sum = math.min(lo, v), math.max(hi, v), sum + v end
        if hi - lo > 0.15 then return end
        -- confirmed: the known value was wrong (an older version learned it badly, another form or race);
        -- 0.4.15 crept there in 30% steps and drew with the wrong height for 8 s (the player's test, 1.7 -> 2.25)
        adopt = sum / #st.suspectVals
        st.suspect, st.suspectVals = 0, {}
    else
        st.suspect = 0
    end
    st.calCount = st.calCount + 1
    local a = st.calCount < 8 and 0.3 or 0.1
    local new = adopt or (ht + a * diff)
    ns.db.ground[aimKey()] = math.floor(new * 1000 + 0.5) / 1000
end

function K.Reason() return st.reason end

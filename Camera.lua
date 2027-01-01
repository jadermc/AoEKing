-- Camera.lua: finds the real camera (yaw, pitch, distance) on every frame, for the ground circles.
--
-- An addon can read neither the camera nor where a point of the world is on the screen. It can read where
-- the game draws your own map pin. One pin on a known spot of the ground gives one screen position per
-- frame: enough for yaw and pitch. Four things keep the result steady:
--  1. The pin stays AHEAD of you in the view. There, one screen position has one answer. Beside or behind
--     you it has two, and a tracker can take the wrong one and keep it (the old one did, on a totem).
--  2. A small Kalman filter carries yaw, pitch, their speeds, the real distance and the aim height from one
--     frame to the next. Quick side steps of the pin show the real distance when a wall pushes the camera in.
--  3. When a reading is not what was expected, several explanations run side by side (a wall, a faster
--     hand, a jump of the view, a wrong reading) until the next readings show which one is true.
--  4. The pin is read one frame late: it shows the last picture. Your position and your facing are not late:
--     they are those of the picture being drawn now. So a pin reading goes with where you were a frame ago, the
--     circles are drawn from where you are now, and while the right button turns you, your facing is the yaw of
--     this very picture. Only what no addon can read yet (the pitch, a turn with the left button) is guessed
--     one frame ahead.
--
-- Same model as Ground.lua: you are at (0, 0), forward f and right r in the view, heights from your feet.
--   depth = D + f*cos(pitch) + ht*sin(pitch),  x = F*r/depth,  y = F*(f*sin(pitch) - ht*cos(pitch))/depth
local ADDON, ns = ...
local C = {}
ns.Camera = C

local cos, sin, atan2, abs, sqrt, pi = math.cos, math.sin, math.atan2, math.abs, math.sqrt, math.pi
local max, min, rad, floor, exp, log = math.max, math.min, math.rad, math.floor, math.exp, math.log
local function wrap(a) return (a + pi) % (2 * pi) - pi end
local function clamp(v, lo, hi) return v < lo and lo or v > hi and hi or v end

local PITCH_MIN, PITCH_MAX = rad(-30), rad(89.6)
local NOISE = 0.25      -- px: error of one reading, a little more than the real one
local NOISE_ROUGH = 1.2 -- px: the same when only the rounded player position is known
local FACING = 0.006    -- rad: while the right button turns you, your facing is the camera's yaw
local TRUST = 0.01      -- rad: as long as your facing is this close to the yaw, it is taken for it
local LOST = 0.12       -- s without a reading before starting again
local START = 0.25      -- s: how long a start may take before the caller draws something else
local SURPRISE = 30     -- chi square of a reading that the prediction does not explain
local LIMIT = 200       -- the same when no explanation fits: the reading does not count as understood
local DROP = 25         -- an explanation this much worse than the best one is forgotten
local AIM_LEARN, AIM_CHECK = 0.6, 0.15 -- yd: how far the aim height may be from the first guess / from the saved one
local SHAKY = 0.01 -- rad: how far the view may seem to jump while nothing moves
local SICK = 60 -- how much more than the usual a pose may need to be excused before it is given up as wrong
local AIM_TIME = 3      -- s: longest search for the aim height in one go
local DOUBT = 2.5 -- how much better a changed body has to explain the readings before the height is measured again
local AIM_MIN, AIM_MAX = 0.4, 7 -- yd: what the aim height of any body, mount or animal form can be
local AIMS = { { 1.1, 0.6 }, { 2.3, 0.6 }, { 3.6, 0.8 }, { 5.3, 1 } } -- where to look for it when the known one proves wrong
local HAND_Y, HAND_P = 400, 150 -- the roughest movement of the view (noise of the angular speeds, rad^2/s^3)
local PUSH = 3000       -- the same for the distance when something pushes the camera (yd^2/s^3)
local LEAP_Y, LEAP_P = 0.15 ^ 2, 0.06 ^ 2 -- rad^2: a pull of the hand between two pictures
local JERK = 0.004 ^ 2  -- s^2: the most a slow mouse may be off, see C.jerk

local st = { ok = false, reason = "off" }
local fr = {}           -- what is known about this frame (the table is reused)
C.state, C.frame = st, fr
C.stats = { shaky = 0, start = 0, place = 0, surprise = 0, check = 0, size = 0, prove = 0, gain = 0, sick = 0 }
C.checks = { n = 0, sum = 0, max = 0 } -- C.edge: the drawn circles compared with the game, in UI pixels
C.lates = { n = 0, sum = 0, max = 0 } -- the pictures put right by C.Late, and by how many UI pixels

-- A yes/no answer of the game; nil when the game hides it from addons.
local function flag(ask)
    if not ask then return nil end
    local ok, v = pcall(ask)
    if not ok or ns.Tracker.IsSecret(v) then return nil end
    return v
end

-- A jump takes the camera and the pin up with you, but the circles have to stay on the ground. Every jump
-- follows the same curve, so the key and the time since then tell how high you are.
local JUMP, GRAVITY = 7.9555, 19.29 -- yd/s, yd/s^2
local air = { h = 0 }
local function rise(now, dt)
    if flag(IsFalling) then
        local key, from = air.key, air.from
        if not air.up then air.up, air.from = true, key and now - key < 0.2 and key or nil
        elseif from and abs(key - from - 0.85) < 0.05 then air.from = key end -- the next jump, right at the landing
        local t = air.from and now - air.from
        air.h = t and max(0, (JUMP - GRAVITY / 2 * t) * t) or 0
    else
        air.up, air.h = nil, max(0, air.h - 12 * dt) -- on higher ground than before: the circles follow quickly
    end
    return ns.db.ground.jumpArc ~= false and air.h or 0
end
if hooksecurefunc and type(JumpOrAscendStart) == "function" then
    pcall(hooksecurefunc, "JumpOrAscendStart", function() air.key = GetTime() end)
end

function C.Reset()
    for k in pairs(st) do st[k] = nil end
    st.ok, st.reason = false, "off"
end

-- ---------------------------------------------------------------------------------------------------
-- The filter: x = { yaw, pitch, yaw speed, pitch speed, distance, aim height, distance speed }, p = its
-- covariance.
-- loose = the distance is its own (something is in the way); otherwise it is that of the wheel.
-- score = how badly it explains the readings so far (-2 log likelihood, the past fades).
-- Many mice report only 125 times a second: from picture to picture even a smooth turn then goes in jerks.
-- x[8], x[9] = how far yaw and pitch of this picture are off the smooth turn, C.jerk = how much of that to
-- expect: the square of so many seconds of the turn. size = 7 leaves both out (a fast mouse).
-- ---------------------------------------------------------------------------------------------------
C.jerk = 0
C.sure = 0 -- how often the timing of a moved pin was confirmed (C.late = it shows one picture later than usual)
local size = 7

local function newFilter()
    local F = { x = { 0, 0, 0, 0, 0, 0, 0, 0, 0 }, p = {}, score = 0 }
    for i = 1, 9 do F.p[i] = { 0, 0, 0, 0, 0, 0, 0, 0, 0 } end
    return F
end

local function assign(to, from)
    for i = 1, size do
        to.x[i] = from.x[i]
        local a, b = to.p[i], from.p[i]
        a[1], a[2], a[3], a[4], a[5], a[6], a[7] = b[1], b[2], b[3], b[4], b[5], b[6], b[7]
        if size > 7 then a[8], a[9] = b[8], b[9] end
    end
    to.score, to.loose, to.ramp, to.under, to.sure, to.held = from.score, from.loose, from.ramp, from.under, from.sure, from.held
    return to
end

-- The angular speeds change by themselves: the hand on the mouse.
local function stir(F, dt, qy, qp)
    local p = F.p
    local a, b = dt * dt * dt / 3, dt * dt / 2
    p[1][1], p[1][3], p[3][1], p[3][3] = p[1][1] + qy * a, p[1][3] + qy * b, p[3][1] + qy * b, p[3][3] + qy * dt
    p[2][2], p[2][4], p[4][2], p[4][4] = p[2][2] + qp * a, p[2][4] + qp * b, p[4][2] + qp * b, p[4][4] + qp * dt
end

local function predict(F, dt, qy, qp, qd, qv)
    local x, p = F.x, F.p
    x[1], x[2], x[5] = x[1] + x[3] * dt, x[2] + x[4] * dt, x[5] + x[7] * dt
    if x[2] < PITCH_MIN or x[2] > PITCH_MAX then x[2], x[4] = clamp(x[2], PITCH_MIN, PITCH_MAX), 0 end
    local a, b, c, d, e, g = p[1], p[2], p[3], p[4], p[5], p[7]
    for j = 1, 7 do a[j], b[j], e[j] = a[j] + dt * c[j], b[j] + dt * d[j], e[j] + dt * g[j] end
    for i = 1, 7 do
        local r = p[i]
        r[1], r[2], r[5] = r[1] + dt * r[3], r[2] + dt * r[4], r[5] + dt * r[7]
    end
    stir(F, dt, qy, qp)
    e[5] = e[5] + qd * dt
    if qv then
        -- the speed of the distance fades by itself
        local k = exp(-dt / 0.3)
        x[7] = x[7] * k
        for i = 1, 7 do p[i][7] = p[i][7] * k end
        for j = 1, 7 do g[j] = g[j] * k end
        g[7] = g[7] + qv * dt
    end
    x[8], x[9] = 0, 0
    if size > 7 then
        local u, v = p[8], p[9]
        for i = 1, 9 do u[i], v[i], p[i][8], p[i][9] = 0, 0, 0, 0 end
        u[8], v[9] = C.jerk * x[3] * x[3], C.jerk * x[4] * x[4]
    end
end

-- One number that was read: v = read - expected, h = how it changes with yaw, pitch, distance and aim height.
local gain, cost = { 0, 0, 0, 0, 0, 0, 0, 0, 0 }, 0
local function scalar(F, h1, h2, h5, h6, v, s2)
    local x, p, g = F.x, F.p, gain
    for i = 1, size do
        local row = p[i]
        g[i] = row[1] * h1 + row[2] * h2 + row[5] * h5 + row[6] * h6
        if size > 7 then g[i] = g[i] + row[8] * h1 + row[9] * h2 end
    end
    local S = s2 + h1 * g[1] + h2 * g[2] + h5 * g[5] + h6 * g[6]
    if size > 7 then S = S + h1 * g[8] + h2 * g[9] end
    local k = v / S
    for i = 1, size do
        local row, gi = p[i], g[i] / S
        x[i] = x[i] + g[i] * k
        for j = 1, size do row[j] = row[j] - gi * g[j] end
    end
    cost = cost + v * k + log(S)
    return v * k
end

-- Screen position of a pin at (n, w) from you, from the middle of the screen, and how it changes.
local function project(x, f, n, w)
    local cy, sy, cp, sp = cos(x[1]), sin(x[1]), cos(x[2]), sin(x[2])
    local fwd, r = n * cy + w * sy, n * sy - w * cy
    local up, q = fwd * sp - x[6] * cp, fwd * cp + x[6] * sp
    local dep = x[5] + q
    if dep < 0.5 then return nil end
    local px, py = f * r / dep, f * up / dep
    return px, py,
        (f * fwd + px * r * cp) / dep, px * up / dep, -px / dep, -px * sp / dep,
        r * (py * cp - f * sp) / dep, (f * q + py * up) / dep, -py / dep, (-f * cp - py * sp) / dep
end
C.Project = project

-- Takes one reading into the filter. Returns its chi square (small = as expected), or nil when impossible.
-- F.dy, F.dp = by how much yaw and pitch were not where they were expected, at the distance and the aim height
-- that are known now. F.ey, F.ep = the same, squared, without what the reading and the jerks explain.
local prior, at = newFilter(), { 0, 0, 0, 0, 0, 0 }
local function correct(F, n, w)
    local f, mx, my, s2, facing = fr.f, fr.mx, fr.my, fr.s2, fr.yaw
    assign(prior, F)
    local x = F.x
    at[1], at[2], at[5], at[6] = x[1] + x[8], x[2] + x[9], x[5], x[6]
    local jy, jp = 0, 0
    if size > 7 then jy, jp = 6 * F.p[8][8], 6 * F.p[9][9] end
    local chi
    local my1, mp1, vy, vp, ky, kp, hy, hp, D0, h0 = 0, 0, 0, 0, 0, 0, 0, 0, x[5], x[6]
    F.ef = nil
    for turn = 1, 6 do
        if turn > 1 then assign(F, prior) end
        chi, cost = 0, 0
        local px, py, a1, a2, a5, a6, b1, b2, b5, b6 = project(at, f, n, w)
        if not px then assign(F, prior) return nil end
        if turn == 1 then
            local det = a1 * b2 - a2 * b1
            if abs(det) > 100 then
                local dx, dy, v = mx - px, my - py, 4 * s2 / (det * det)
                my1, mp1 = (dx * b2 - dy * a2) / det, (dy * a1 - dx * b1) / det
                vy, vp = v * (b2 * b2 + a2 * a2), v * (a1 * a1 + b1 * b1)
                ky, kp = -(a5 * b2 - b5 * a2) / det, -(a1 * b5 - b1 * a5) / det
                hy, hp = -(a6 * b2 - b6 * a2) / det, -(a1 * b6 - b1 * a6) / det
                if fr.facing then F.ef = wrap(fr.facing - x[1] - my1) end
            end
        end
        if facing then chi = scalar(F, 1, 0, 0, 0, wrap(facing - x[1] - x[8]), FACING * FACING) end
        chi = chi + scalar(F, a1, a2, a5, a6, mx - px - a1 * (x[1] + x[8] - at[1]) - a2 * (x[2] + x[9] - at[2])
            - a5 * (x[5] - at[5]) - a6 * (x[6] - at[6]), s2)
        chi = chi + scalar(F, b1, b2, b5, b6, my - py - b1 * (x[1] + x[8] - at[1]) - b2 * (x[2] + x[9] - at[2])
            - b5 * (x[5] - at[5]) - b6 * (x[6] - at[6]), s2)
        x[2], x[5], x[6] = clamp(x[2], PITCH_MIN, PITCH_MAX), max(0, x[5]), clamp(x[6], AIM_MIN, AIM_MAX)
        local yaw, pitch = x[1] + x[8], x[2] + x[9]
        local move = max(abs(yaw - at[1]), abs(pitch - at[2]), abs(x[5] - at[5]), abs(x[6] - at[6]))
        at[1], at[2], at[5], at[6] = yaw, pitch, x[5], x[6]
        if move < 1e-6 then break end
    end
    if x[1] ~= x[1] or x[2] ~= x[2] or x[5] ~= x[5] then assign(F, prior) return nil end
    F.dy, F.dp = my1 + ky * (x[5] - D0) + hy * (x[6] - h0), mp1 + kp * (x[5] - D0) + hp * (x[6] - h0)
    F.ey, F.ep = max(0, F.dy ^ 2 - vy - jy), max(0, F.dp ^ 2 - vp - jp)
    return chi
end

-- The same, with the score.
local function take(F, n, w, extra)
    F.chi, F.other, F.wrong = correct(F, n, w), nil, nil
    F.cost = (F.chi and min(cost, 1000) or 1000) + (extra or 0)
    F.score = F.score + F.cost
    F.chi = F.chi or 1000
    F.toll = F.chi + (extra or 0)
    return F
end

-- Every (yaw, pitch) that shows a pin at (n, w) on the screen at (mx, my), for a known distance and aim height.
local function poses(f, D, ht, n, w, mx, my)
    local out = {}
    local x, y = mx / f, my / f
    local a, h = 1 + x * x + y * y, n * n + w * w
    local root = D * D - a * (D * D - h - ht * ht)
    if root < 0 then return out end
    root = sqrt(root)
    for s = -1, 1, 2 do
        local dep = (D + s * root) / a
        local r = dep * x
        local f2 = h - r * r
        if dep > 0.3 and f2 >= 0 then
            for t = -1, 1, 2 do
                local fwd = t * sqrt(f2)
                local pitch = wrap(atan2(dep * y, dep - D) + atan2(ht, fwd))
                if pitch > PITCH_MIN and pitch < PITCH_MAX then
                    out[#out + 1] = { wrap(atan2(w, n) + atan2(r, fwd)), pitch }
                end
            end
        end
    end
    return out
end
C.Poses = poses

-- The aim height is fixed for this filter from now on.
local function lockAim(F, ht)
    F.x[6] = ht
    for i = 1, 9 do F.p[i][6], F.p[6][i] = 0, 0 end
end

-- It is certain again (pitch: only as far as it shows from here). When it was doubted for nothing, the next
-- doubt needs more to go on.
local function settle(F, ht, pitch)
    if st.was then
        C.doubt = abs(ht - st.was) < 0.15 and 6 * C.doubt or DOUBT
        st.was = nil
    end
    lockAim(F, ht)
    st.aim, st.aimP, st.fails, st.failT, st.shaky, st.clean = nil, pitch, nil, nil, nil, nil
end

-- ---------------------------------------------------------------------------------------------------
-- Where the pin goes
-- ---------------------------------------------------------------------------------------------------
-- Closest and farthest useful spot ahead of you, in yards, inside the screen at this pitch.
local EDGE = 0.85 * math.tan(rad(27))
local function zone(D, pitch, ht)
    local s = min(1, D / 35)
    local lo, hi = max(3.5, 5 * s), max(7, 15 * s)
    local cp, sp = cos(pitch), sin(pitch)
    lo = max(lo, (ht * cp - EDGE * (D + ht * sp)) / max(0.2, sp + EDGE * cp))
    if sp > EDGE * cp + 0.05 then hi = min(hi, (EDGE * (D + ht * sp) + ht * cp) / (sp - EDGE * cp)) end
    return lo, max(lo + 1, hi), s
end

local function wish(F, fwd, r)
    local x = F.x
    local lo, hi, s = zone(x[5], x[2], x[6])
    local side = (r or 0) >= 0 and 1 or -1
    if st.check then
        st.beat = (st.beat or 0) + 1
        if st.beat == 1 and not st.aim and not st.walls then
            -- in the open a small step first (it hardly shows on the minimap), to where the turning view
            -- will look: the pin has to go there anyway
            local ahead = clamp(fwd, lo, hi)
            local to = clamp(r + (x[3] > 0 and -2 or 2) * s, -0.6 * ahead, 0.6 * ahead)
            if abs(to - r) > s then
                st.flip = to > r and 1 or -1
                return ahead, to, true
            end
        end
        -- left and right of the view on alternate frames: the best base for the distance
        st.flip = -(st.flip or side)
        if st.aim and st.beat % 2 == 0 then
            -- near and far: the best base for the aim height
            return st.beat % 4 == 0 and lo or hi, 0, true
        end
        return clamp(8 * s, lo, hi), max(2, 4 * s) * st.flip, true
    end
    st.beat = nil
    if st.hop then
        -- to the other end, on the side the view turns to: near and far together show the aim height (resize)
        st.hop, st.hopT = nil, st.now
        local to = 2 * fwd > lo + hi and lo + 1.5 * s or hi
        return to, clamp(r - to * x[3], -0.6 * to, 0.6 * to), true
    end
    local ahead = clamp(fwd, lo, hi)
    local R = clamp(r, -0.6 * ahead, 0.6 * ahead)
    if ahead == fwd and R == r then return nil end
    if fwd < 0.5 * lo or fwd > hi + 10 or abs(r) > 1.2 * max(fwd, lo) + 4 then
        return clamp(9 * s, lo, hi), max(2, 3 * s) * side, true
    end
    if ahead ~= fwd then ahead = ahead + (ahead == lo and 0.25 or -0.25) * s end
    if R ~= r then R = R - (R > 0 and 0.25 or -0.25) * s end
    return ahead, R
end

-- ---------------------------------------------------------------------------------------------------
-- Several explanations side by side
-- ---------------------------------------------------------------------------------------------------
local function keepBest(bank, room)
    table.sort(bank, function(a, b) return a.score < b.score end)
    local low = bank[1].score
    for i = #bank, 2, -1 do
        local F, drop = bank[i], bank[i].score > low + DROP or i > room
        for j = 1, i - 1 do
            local B = bank[j]
            if drop then break end
            drop = abs(wrap(B.x[1] - F.x[1])) < 0.01 and abs(B.x[2] - F.x[2]) < 0.01 and B.loose == F.loose
                and abs(B.x[5] - F.x[5]) < 0.02 * B.x[5] and abs(B.x[6] - F.x[6]) < 0.05
        end
        if drop then table.remove(bank, i) end
    end
    for _, F in ipairs(bank) do F.score = 0.95 * (F.score - low) end
end

-- Every pose that shows the pin where it was read, at the distance D.
local function addPoses(bank, D, sD, loose, ht, sHt, n, w, extra)
    for _, q in ipairs(poses(fr.f, D, ht, n, w, fr.mx, fr.my)) do
        local F = newFilter()
        local x, p = F.x, F.p
        x[1], x[2], x[5], x[6] = q[1], q[2], D, ht
        p[1][1], p[2][2], p[3][3], p[4][4], p[5][5], p[6][6] = 1, 1, 4, 2, sD * sD, sHt * sHt
        F.loose = loose
        bank[#bank + 1] = take(F, n, w, extra)
    end
end

-- The distance becomes unsure by s. until now a wrong distance was taken up by yaw and pitch, so they move
-- with it: for each distance the pose that shows the pin (n, w) at the same place.
local function loosen(F, s, n, w)
    local x, p = F.x, F.p
    F.loose, F.ramp = true, nil
    local px, _, a1, a2, a5, _, b1, b2, b5 = project(x, fr.f, n, w)
    local det = px and a1 * b2 - a2 * b1 or 0
    local k1, k2 = 0, 0
    if abs(det) > 100 then k1, k2 = -(a5 * b2 - b5 * a2) / det, -(a1 * b5 - b1 * a5) / det end
    s = s * s
    p[1][1], p[1][2] = p[1][1] + s * k1 * k1, p[1][2] + s * k1 * k2
    p[2][1], p[2][2] = p[2][1] + s * k1 * k2, p[2][2] + s * k2 * k2
    p[1][5], p[5][1], p[2][5], p[5][2] = p[1][5] + s * k1, p[5][1] + s * k1, p[2][5] + s * k2, p[5][2] + s * k2
    p[5][5], p[7][7] = p[5][5] + s, p[7][7] + 100
    return F
end

-- The reading was far from what was expected: other explanations, from the state before it (pre).
local function explain(bank, pre, n, w)
    C.stats.surprise = C.stats.surprise + 1
    local function copy()
        local A = assign(newFilter(), pre)
        bank[#bank + 1] = A
        return A
    end
    local A = copy()                                    -- the hand got faster
    stir(A, fr.dt, HAND_Y, HAND_P)
    take(A, n, w, 1)
    A = copy()                                          -- something pushed the camera in, or no longer does
    A.p[5][5], A.p[7][7], A.loose, A.ramp = A.p[5][5] + (0.3 * max(3, A.x[5])) ^ 2, A.p[7][7] + 100, true, nil
    take(A, n, w, 3)
    if st.ln and not pre.loose then                     -- the same, but some time ago
        take(loosen(copy(), 0.2 * pre.x[5], st.ln - st.rn, st.lw - st.rw), n, w, 3)
    end
    if st.an and (st.an ~= st.sn or st.aw ~= st.sw) then -- the pin was still at its old place
        take(copy(), st.an - st.rn, st.aw - st.rw, 4).other = true
    end
    A = copy()                                          -- the reading was wrong
    A.score, A.chi, A.toll, A.wrong = A.score + 22, 0, 22, true
    addPoses(bank, pre.x[5], max(0.02, 0.01 * pre.x[5], sqrt(max(0, pre.p[5][5]))), pre.loose, pre.x[6],
        sqrt(max(0, pre.p[6][6])), n, w, pre.score + 6) -- the view jumped
    if abs(fr.zoom - pre.x[5]) > 0.02 * fr.zoom then
        addPoses(bank, fr.zoom, max(0.02, 0.01 * fr.zoom), nil, pre.x[6], sqrt(max(0, pre.p[6][6])), n, w, pre.score + 6)
    end
    local D = st.checkD                                 -- (or a moment ago already, and was taken for a wall)
    if pre.loose and D and abs(D - pre.x[5]) > 0.05 * D then
        addPoses(bank, D, 0.02 * D, true, pre.x[6], sqrt(max(0, pre.p[6][6])), n, w, pre.score + 6)
    end
end

local function sigma(F, i) return sqrt(max(0, F.p[i][i])) end
local function pull(F, zoom) return scalar(F, 0, 0, 1, 0, zoom - F.x[5], max(0.02, 0.004 * zoom) ^ 2) end
-- (the distance is that of the wheel again)
local function tie(F, zoom)
    F.loose, F.ramp, F.x[7] = nil, nil, 0
    for i = 1, 7 do F.p[i][7], F.p[7][i] = 0, 0 end
    return pull(F, zoom)
end

-- The distance is that of the wheel, unless the readings say otherwise.
local function decide(bank, zoom, now)
    local T, L, iT, iL
    for i, F in ipairs(bank) do
        if F.loose then if not L then L, iL = F, i end elseif not T then T, iT = F, i end
    end
    if T and L and L.score > T.score + 7 then
        table.remove(bank, iL)
    elseif L then
        local s = sigma(L, 5)
        local known = s < 0.013 * max(4, L.x[5])
        if L.ramp then
            if L.under then L.sure, known = known and now or L.sure, false else known = known or now - (L.sure or -9) < 0.3 end
        end
        if known then
            local near = abs(L.x[5] - zoom) < max(0.012 * zoom, 2.5 * s)
            if near then
                if not T then tie(L, zoom)
                elseif T.score < L.score + 9 then table.remove(bank, iL) end
            elseif T and T.score > L.score + 6 then table.remove(bank, iT) end
        end
    end
    if #bank > 1 then
        st.doubt = st.doubt or now
        if now - st.doubt > 0.4 then
            for i = #bank, 2, -1 do bank[i] = nil end
        end
    end
    if #bank == 1 then st.doubt = nil end
end

-- ---------------------------------------------------------------------------------------------------
-- One frame
-- ---------------------------------------------------------------------------------------------------
-- How many frames the pin reading is behind the picture (developer setting; 1 = what the recordings show).
function C.Lead()
    local v = ns.db and ns.db.ground and ns.db.ground.lead
    return type(v) == "number" and v or 1
end

local function mirror()
    -- the status text, the recorder and the developer panel read the tracker's state from one place
    local k = ns.Track and ns.Track.state
    if not k then return end
    k.ok, k.reason, k.how, k.lastWhy = st.ok, st.reason, st.how, st.why
    k.yaw, k.pitch, k.dist, k.yawRate, k.lockedHt, k.rms = st.yaw, st.pitch, st.dist, st.yawRate, st.ht, st.rms or 0
    k.placed = st.mn and { key = 2000, wn = st.mn, ww = st.mw } or nil
    k.resume = not st.ok and st.readT and GetTime() - st.readT or nil -- s without a reading
end

local function fail(reason)
    st.ok, st.reason = false, reason
    mirror()
    return nil
end

-- The last steps of the view, the three ways to tell the next one and how far each was off lately, see follow.
local trail = { n = 0, still = 0, y = {}, p = {}, t = {}, ty = {}, tp = {}, off = { 0.1, 0.1, 0.1 } }
local function restart()
    -- the next start takes less for granted (see begin), until the aim height is settled
    if st.bank and st.aim then st.fails = (st.fails or 0) + 1 end
    st.resting, st.goY, st.goP, trail.n, trail.still, trail.told = nil, nil, nil, 0, 0, nil
    st.bank, st.check, st.doubt, st.glide, st.wd, st.wp, st.odd = nil, nil, nil, nil, nil, nil, nil
    -- and after the second failure in a row it begins on another side of you: a pin that shows exactly sideways
    -- in the view has no exact pose
    st.spot = st.aim and max(0, (st.fails or 0) - 1) or 0
    st.from, st.good, st.on, st.ow, st.aim, st.bodyT, st.out, st.again = nil, nil, nil, nil, nil, nil, nil, nil
    st.seen, st.lx, st.sick, st.free, st.prove, st.proveT, st.shaky, st.clean = nil, nil, nil, nil, nil, nil, nil, nil
    C.stats.start = C.stats.start + 1
end

-- Position and speed. The rounded position moves in steps of 0.1 yd: it is smoothed, never by more than the rounding.
local function motion(pn, pw, dt)
    local rough = not (ns.Tracker.fine and ns.Tracker.fine.used)
    if not st.cn or rough ~= st.rough then
        st.cn, st.cw, st.vn, st.vw, st.rough = pn, pw, 0, 0, rough
        return
    end
    if not rough then
        st.vn, st.vw = (pn - st.cn) / dt, (pw - st.cw) / dt
        st.cn, st.cw = pn, pw
        return
    end
    local n, w = st.cn + st.vn * dt, st.cw + st.vw * dt
    local en, ew = pn - n, pw - w
    st.cn, st.cw = clamp(n + 0.25 * en, pn - 0.05, pn + 0.05), clamp(w + 0.25 * ew, pw - 0.05, pw + 0.05)
    st.vn, st.vw = st.vn + 0.035 * en / dt, st.vw + 0.035 * ew / dt
end

-- How rough the hand moves: known at once when it gets rougher, forgotten within some tenths of a second.
local function hand(key, miss, low, high)
    local dt = fr.dt
    st[key] = clamp(max((st[key] or high) * exp(-dt / 0.15), 1.6 * miss / (dt * dt * dt)), low, high)
end

-- The game shows a moved pin in the next picture. Should it ever take one more (C.late), this tells: when the
-- pin made one single step, the reading makes one too, in the first picture or in the second. Returns true when
-- it was the other one than assumed: then everything known so far rests on the wrong pictures.
local function timing(zoom)
    local n, w, x, y = ns.Nav.state.n, ns.Nav.state.w, fr.x, fr.y
    local h = st.steps or {}
    st.steps = h
    -- a, b, c: how far (squared) the pin went before the last picture, before the one ahead of it and so on
    local a, b, c = n and h.n and (n - h.n) ^ 2 + (w - h.w) ^ 2, h.a, h.b
    local second, first = x and h.x and (x - h.x) ^ 2 + (y - h.y) ^ 2, h.step
    h.n, h.w, h.x, h.y, h.a, h.b, h.step = n, w, x, y, a, b, second
    if not (a and b and c and first and second) or b < 1 or max(a, c) > 0.01 * b then return end
    local seen = (0.2 * fr.f / (zoom + 5)) ^ 2 * b
    local late
    if first > seen and second < 0.04 * first then late = false
    elseif second > seen and first < 0.04 * second then late = true
    else return end
    if late == (C.late or false) then C.sure = min(3, C.sure + 1)
    elseif C.sure > 0 then C.sure = C.sure - 1
    else
        C.late, C.shown = late, 0
        return true
    end
end

-- The same in the middle of a turn, for C.Late: a moved pin was read close to the place it has now, seen with the
-- view that was expected, and far from the one it had (x = that view; n, w = the pin from you).
C.shown = 0
local function witness(x, n, w)
    local px, py = project(x, fr.f, n, w)
    local qx, qy = project(x, fr.f, st.an - st.rn, st.aw - st.rw)
    if not (px and qx) then return end
    local way = (px - qx) ^ 2 + (py - qy) ^ 2
    if way < 30 * 30 then return end
    if (px - fr.mx) ^ 2 + (py - fr.my) ^ 2 < 0.04 * way then C.shown = min(3, C.shown + 1)
    elseif (qx - fr.mx) ^ 2 + (qy - fr.my) ^ 2 < 0.04 * way then C.shown = 0 end
end

-- How jerky the turn is (C.jerk). As long as too little is allowed for it, the view is ahead of what was
-- expected in one picture and behind in the next; when it is too much, it stays on one side.
local function jerks(F)
    local a, b, v = F.dy, F.dp, F.x[3] ^ 2 + F.x[4] ^ 2
    st.v2 = (st.v2 or v) + (v - (st.v2 or v)) * min(1, fr.dt / 0.1)
    if fr.input and not F.loose and not F.ramp and a and st.dy and st.v2 > 0.3 then
        C.jerk = clamp(C.jerk * (1 - 0.5 * fr.dt) - 0.05 * clamp((a * st.dy + b * st.dp) / st.v2, -JERK, JERK), 0, JERK)
    end
    st.dy, st.dp = a, b
end

-- True when the view stands where it stood in the picture before: you stopped, or the mouse has not reported
-- since. Then nothing else has to explain why it is not where the turn would have brought it.
local was = {}
local function stood(n, w, tol)
    local px, py = project(was, fr.f, n, w)
    return px and abs(px - fr.mx) < (tol or 3) and abs(py - fr.my) < (tol or 3)
end

-- A second opinion while everything is settled: the same camera, with the aim height free. When that explains the
-- readings better, your body has changed its size (Bloodlust, a potion, a costume): the height is measured again.
-- With the pin always at the same distance a wrong height looks like another pitch. It shows when the pin goes from
-- near to far or back, so the pin does that now and then: only while the view or you move, never at rest.
C.doubt = DOUBT -- (more after each measurement that found nothing new)
local other = newFilter()
local function resize(bank, zoom, qy, qp, n, w, now)
    local F = bank[1]
    local x, p = other.x, other.p
    st.hop = nil
    if st.aim then st.free, st.known = nil, nil return end
    -- what is known about the height gets old (slowly: a height that is free to run explains everything; at rest
    -- C.Update sees a change at once)
    if st.known and (fr.input or fr.moving) then p[6][6] = p[6][6] + 0.01 * fr.dt end
    -- Something holds the camera in, says the pin going left and right. After such a check, at most every two seconds,
    -- it goes from near to far (or the other way) and back: when that does not fit, there is no wall, but a height nobody
    -- told us about. Then a new start, which tries others.
    if st.prove == 2 and F.loose and not bank[2] and F.chi > SURPRISE then
        st.again, st.fails, st.prove = true, (st.fails or 0) + 1, nil
        C.stats.prove = C.stats.prove + 1
    end
    if st.check or bank[2] or F.loose or st.glide then
        st.free = nil
        if st.prove and not (st.check or bank[2] or st.glide) then st.hop, st.prove = true, st.prove == 1 and 2 or nil end
        return
    end
    st.prove = nil
    if not st.free then
        if F.chi < SURPRISE then
            local h, v = x[6], p[6][6]
            assign(other, F)
            st.free = true
            if st.known then
                -- after a break: the height as far as it was known before, and the pitch that goes with it
                local _, _, _, _, _, _, _, b2, _, b6 = project(x, fr.f, n, w)
                if b2 and abs(b2) > 20 then
                    local k = -b6 / b2
                    x[2], x[6] = clamp(x[2] + k * (h - x[6]), PITCH_MIN, PITCH_MAX), h
                    p[2][2], p[2][6], p[6][2], p[6][6] = p[2][2] + k * k * v, k * v, k * v, v
                end
            else st.known, st.gain = true, 0 end
        end
        return
    end
    -- a surprise without such a hop is something else (a wall, the hand): it must not touch what is known about the
    -- height. And without a hop a better fit counts little
    local hop = st.ln and (st.sn - st.ln) ^ 2 + (st.sw - st.lw) ^ 2 > (0.1 * x[5]) ^ 2
    if F.chi > SURPRISE and not hop then st.free = nil return end
    predict(other, fr.dt, qy, qp, 0.004)
    take(other, n, w)
    pull(other, zoom)
    local gain = F.cost - other.cost
    st.gain = max(0, st.gain + (hop and gain or min(gain, 0.5)))
    C.stats.gain = max(C.stats.gain, st.gain)
    if other.chi > SURPRISE then st.free = nil
    elseif st.gain > C.doubt and abs(x[6] - F.x[6]) > 0.12 then
        st.was = F.x[6]
        assign(F, other)
        F.chi, F.toll, F.wrong = other.chi, other.toll, nil
        F.dy, F.dp, F.ey, F.ep, F.ef = other.dy, other.dp, other.ey, other.ep, other.ef
        st.free, st.aim, st.aimT, st.bodyT, st.aimP = nil, true, now, now, nil
        C.stats.size = C.stats.size + 1
    else
        st.hop = (p[6][6] > 0.15 ^ 2 or st.gain > 1) and (fr.input or fr.moving) and now - (st.hopT or 0) > 0.3
    end
end

-- Yaw and pitch stand still: neither speed nor doubt.
local function hold(F)
    local x, p = F.x, F.p
    x[3], x[4] = 0, 0
    for i = 1, 7 do p[3][i], p[4][i], p[i][3], p[i][4] = 0, 0, 0, 0 end
    p[3][3], p[4][4] = 1e-6, 1e-6
end

-- What the last frame showed, for all explanations.
local function advance(bank, zoom, now)
    local dt, moving = fr.dt, fr.moving
    if fr.input ~= st.input or fr.turned ~= st.turned then
        st.input, st.turned = fr.input, fr.turned
        if fr.input or fr.turned then st.qy, st.qp = HAND_Y, HAND_P end
    end
    local active = fr.input or fr.turned
    hand("qy", bank[1].ey or 0, active and 12 or moving and 0.5 or 0.02, HAND_Y)
    hand("qp", bank[1].ep or 0, active and 5 or moving and 0.2 or 0.02, HAND_P)
    -- pressed against something: the distance changes as the camera turns or you walk
    local x = bank[1].x
    local sg = 25 * sqrt(x[3] * x[3] + x[4] * x[4]) * dt + 0.5 * fr.speed * dt
    local free = (active or moving) and 1 + sg * sg / dt or 0.05
    local pace = (active or moving) and PUSH or 0
    local rate = 0
    if st.glide then
        rate = C.ZoomSpeed() * dt
        free = free + (0.6 * rate) ^ 2 / dt
    end
    st.slack, st.leapt = free, nil
    was[1], was[2], was[5], was[6] = x[1] + x[8], x[2] + x[9], x[5], x[6]
    local drag = fr.input and fr.mx and not st.glide and not st.aim and not bank[1].loose and not fr.moving
    local resting = drag and stood(st.sn - st.rn, st.sw - st.rw, 0.8)
    local stopped = resting and (dt > 0.008 or size == 7 or (st.resting or 0) > 0.014) and max(abs(x[3]), abs(x[4])) * dt * fr.f > 4
    local jump = drag and not resting and not (C.late and bank[2]) and (st.resting or 0) > 0.014
    st.resting = resting and (st.resting or 0) + dt or nil
    local qy, qp = st.qy, st.qp
    -- Something holds the camera in and nobody touches it: then only the distance changes. When a reading says
    -- otherwise, the view turns by itself (a saved view, for example): for a second nothing is taken for granted.
    if active or moving or st.odd and now - st.odd > 1 then st.odd = nil end
    st.still = not (active or moving or st.glide) and st.restT and now - st.restT > 0.05
    st.calm = st.still and not st.odd
    for _, F in ipairs(bank) do
        if F.ramp then
            local way = (st.zoomGoal or zoom) - F.x[5]
            F.was5 = F.x[5]
            F.x[5], F.under = F.x[5] + clamp(way, -rate, rate), abs(way) > rate
        end
        if stopped and F == bank[1] then
            x[1], x[2] = was[1], was[2]
            hold(F)
            predict(F, dt, 0, 0, 0.004)
        elseif st.calm and F.loose then
            hold(F)
            predict(F, dt, 0, 0, 1, PUSH)
        else
            predict(F, dt, qy, qp, F.loose and free or 0.004, F.loose and pace)
        end
    end
    if not fr.mx then
        if fr.yaw then
            for _, F in ipairs(bank) do scalar(F, 1, 0, 0, 0, wrap(fr.yaw - F.x[1] - F.x[8]), FACING * FACING) end
        end
        return
    end
    local n, w = st.sn - st.rn, st.sw - st.rw
    if jump then
        local P = bank[1].p
        P[1][1], P[2][2] = P[1][1] + LEAP_Y, P[2][2] + LEAP_P
    end
    if st.an and not bank[1].loose then witness(bank[1].x, n, w) end
    st.pre = assign(st.pre or newFilter(), bank[1])
    for _, F in ipairs(bank) do take(F, n, w) end
    if jump then
        local y, p = wrap(x[1]-was[1])/dt, (x[2]-was[2])/dt
        if abs(y)>7 or abs(p)>3 then
            hold(bank[1])
            st.leapt = true
        else
            x[3], x[4] = y, p
        end
    end
    for _, F in ipairs(bank) do
        -- the readings do not follow the wheel's glide: something holds the camera
        if F.ramp and F.under and F.was5 then
            F.held = abs(F.x[5] - F.was5) < 0.4 * rate and (F.held or 0) + 1 or 0
            if F.held > 2 then F.ramp = nil end
        end
    end
    resize(bank, zoom, qy, qp, n, w, now)
    local best = bank[1]
    for _, F in ipairs(bank) do if F.score < best.score then best = F end end
    if best.chi > SURPRISE and not (fr.input and stood(n, w)) then
        st.odd = best.loose and now
        explain(bank, st.pre, n, w)
    end
    keepBest(bank, st.fails and (st.seen or 0) < 4 and 16 or 8)
    jerks(bank[1])
    -- and when something else turns you (fear), it says nothing either
    local e = bank[1].ef
    if fr.facing and e then
        st.fe = (st.fe or 0) + (min(e * e, 0.01) - (st.fe or 0)) * min(1, dt / 0.2)
        if st.fe > 0.03 ^ 2 then st.numb = true elseif st.fe < 0.015 ^ 2 then st.numb = nil end
    end
    st.seen = (st.seen or 0) + 1
    -- a pose that goes on needing excuses is a wrong one, even when each single excuse is fine. After the start this
    -- counts only while nobody turns the camera: a slow mouse at 240 frames a second needs them all the time.
    st.sick = (st.aim or not fr.input) and max(0, (st.sick or 0) + min(22, bank[1].toll) - 3) or 0
    C.stats.sick = max(C.stats.sick, st.sick)
    if st.sick > SICK or st.aim and st.seen == 2 and bank[1].toll > 16 then st.again = true end
    -- At rest one pose has to explain every reading. When the view seems to jump with the pin instead, the first
    -- readings were not what they seemed (the camera was still on its way): again, for some seconds at most.
    if st.aim then
        local F = bank[1]
        local jump = max(abs(F.dy or 0), abs(F.dp or 0)) > SHAKY
        st.clean = (F.chi < 6 or not st.still) and not (jump and st.still) and (st.clean or 0) + 1 or 0
        if st.still and st.seen > 4 then
            st.shaky = max(0, (st.shaky or 0) + (jump and 1 or -0.5))
            if st.shaky >= 4 and now - (st.failT or now) < 4 then
                C.stats.shaky = C.stats.shaky + 1
                st.failT = st.failT or now
                st.again = true
            end
        else st.shaky = nil end
    end
    -- a pose that explains its readings no more (or never did) is given up soon
    if not bank[1].wrong and bank[1].chi < LIMIT then st.good = now elseif st.seen < 4 then st.again = true end
end

-- Where the view will be in the picture that is being made, seen from the last one. A hand does not move evenly and
-- the mouse reports when it wants to, so the last step alone says little. There are three ways to tell: the speed
-- of the filter (best for an even turn), the mean of the last 28 ms, a little less (best for a hand: measured in a
-- recording of real play), and no step at all (best when the view moves now and then). The less a way was off
-- lately, the more it counts. F = false: nothing to go by yet, then it is the speed of the filter.
-- SPAN and LATELY in seconds, FADE = how much of the mean goes on, FINE in square UI pixels.
local SPAN, FADE, LATELY, FINE, STEPS = 0.028, 0.9, 0.08, 0.03, 12
local function follow(F, dt, later)
    local T = trail
    st.goY, st.goP = nil, nil
    if not F then T.n, T.still, T.told = 0, 0, nil return end
    local x, f = F.x, fr.f
    local ny, np = x[1] + x[8], x[2] + x[9] -- the view of the last picture
    local y, p = wrap(ny - was[1]), np - was[2]
    local still = max(abs(y), abs(p)) * f < 0.8
    if T.told and not (still and T.told * f < 0.8) then
        local keep = exp(-dt / LATELY)
        for i = 1, 3 do
            T.off[i] = keep * T.off[i] + (1 - keep) * f * f * (wrap(T.ty[i] - ny) ^ 2 + (T.tp[i] - np) ^ 2)
        end
    end
    local i = T.n % STEPS + 1
    T.n, T.y[i], T.p[i], T.t[i], T.still = T.n + 1, y, p, dt, still and T.still + dt or 0
    local left, k = SPAN, T.n
    y, p = 0, 0
    while left > 0 and k > max(0, T.n - STEPS) do
        i = (k - 1) % STEPS + 1
        local part = min(1, left / T.t[i])
        y, p, left, k = y + part * T.y[i], p + part * T.p[i], left - T.t[i], k - 1
    end
    if left > 0 then T.told = nil return end
    -- (at a high frame rate a slow mouse leaves pictures out in the middle of a turn)
    local go = (st.leapt or still and (dt > 0.008 or T.still > 0.014)) and 0 or later * FADE / SPAN
    T.ty[1], T.tp[1] = x[1] + x[3] * later, x[2] + x[4] * later
    T.ty[2], T.tp[2] = ny + y * go, np + p * go
    T.ty[3], T.tp[3] = ny, np
    T.told = max(abs(x[3]), abs(x[4])) * later
    local sum = 0
    y, p = 0, 0
    for w = 1, 3 do
        local much = 1 / (FINE + T.off[w]) ^ 3
        sum, y, p = sum + much, y + much * (T.ty[w] - x[1]), p + much * (T.tp[w] - x[2])
    end
    st.goY, st.goP = y / sum, p / sum
end

-- The first reading: every pose that explains it, at the wanted distance and closer (a wall).
-- After a start that came to nothing also closer ones, and other aim heights: another mount, a costume or a
-- potion can have changed the one that is known.
local function begin(zoom, facing, now)
    local n, w = st.sn - st.rn, st.sw - st.rw
    local bank, ht, saved = {}, C.AimHeight()
    for i, k in ipairs({ 1, 0.7, 0.45, 0.3, 0.2 }) do
        if i > 3 and not st.fails then break end
        local D = k * zoom
        local sD = (i == 1 and 0.02 or 0.15) * max(2, D)
        addPoses(bank, D, sD, i > 1, ht, saved and AIM_CHECK or AIM_LEARN, n, w, 3 * (i - 1))
        for _, a in ipairs(st.fails and AIMS or {}) do addPoses(bank, D, sD, i > 1, a[1], a[2], n, w, 3 * (i - 1) + 2) end
    end
    for _, F in ipairs(bank) do F.score = F.score + wrap(F.x[1] - facing) ^ 2 end
    if #bank > 0 then keepBest(bank, st.fails and 30 or 10) end
    if #bank == 0 or bank[1].chi > SURPRISE then
        -- nothing explains it (your facing may rule them all out): the picture is not up to date yet, something
        -- else turns you, or something is in the way. Then another spot, and less is taken for granted.
        st.tries = (st.tries or 0) + 1
        if st.tries > 4 then
            st.tries, st.from, st.fails = nil, nil, (st.fails or 0) + 1
            if #bank > 0 then st.numb = true end
        end
        return
    end
    st.tries = nil
    st.bank, st.good, st.check, st.checkT, st.seen, st.second = bank, now, true, now, 1, nil
    st.aim, st.aimT, st.aimP, st.body = true, now, nil, C.AimKey()
end

-- How fast the wheel moves the camera, in yards per second.
function C.ZoomSpeed()
    local v = GetCVar and tonumber(GetCVar("cameraZoomSpeed"))
    return v and v > 1 and v or 20
end

-- The point of your body the camera aims at: on foot, mounted and each animal form have their own height.
function C.AimKey()
    local key = ns.Track.AimKey()
    local form = key == "aimHeight" and flag(GetShapeshiftFormID)
    return type(form) == "number" and form > 0 and key .. "Form" .. form or key
end

-- Returns the height, whether it was measured before, and its name in the settings.
function C.AimHeight()
    local key = C.AimKey()
    local v = ns.db.ground[key]
    if type(v) == "number" then return v, true, key end
    return ns.Track.AimHeight(), false, key
end

-- The self-check. While somebody asks for it (C.edge: a recording), the pin visits the edge of one of your
-- circles for one picture, twice a second. There the game shows where that spot of the ground really is, so
-- the error of the circle as it was drawn is known. The tracker learns nothing from these readings.
local function edgeSpot(x, pn, pw, cx, cy)
    local areas = ns.Track.areas
    if not areas or #areas == 0 then return nil end
    for _ = 1, 6 do
        st.around = (st.around or 0) + 1
        local a = areas[st.around % #areas + 1]
        local n, w = a[1] + (a[3] or 20) * cos(2.4 * st.around), a[2] + (a[3] or 20) * sin(2.4 * st.around)
        local px, py = project(x, fr.f, n, w)
        if px and n * n + w * w > 16 and abs(px) < 0.85 * cx and abs(py) < 0.85 * cy then return pn + n, pw + w end
    end
end

local function compare(n, w, mx, my, now)
    local o, k = st.guess or st.shown, C.checks
    if not o then return end
    at[1], at[2], at[5], at[6] = o.yaw, o.pitch, o.dist, o.ht
    local px, py = project(at, fr.f, n - o.pn, w - o.pw)
    if not px then return end
    local e = sqrt((px - mx) ^ 2 + (py - my) ^ 2)
    k.n, k.sum, k.max, k.last, k.lastT = k.n + 1, k.sum + e, max(k.max, e), e, now
    if ns.Recorder then ns.Recorder.Event("edge", e, n - o.pn, w - o.pw, px - mx, py - my) end
end

function C.Update(base, pn, pw, map, facing, uiScale, wanted, elapsed)
    local N = ns.Nav
    local g = ns.db and ns.db.ground
    if not wanted or (g and g.navAnchor == "off") or not (N and N.Available()) or N.probe then
        if N and not N.probe and (N.state.ours or N.state.saved) then N.Release(wanted and "off" or "notNeeded") end
        C.Reset()
        return fail(N and N.probe and "probe" or "off")
    end
    if g and g.navAnchor == "free" and N.UserBusy and N.UserBusy() then
        N.state.reason = "userWaypoint"
        C.Reset()
        return fail("userWaypoint")
    end
    st.frame = (st.frame or 0) + 1
    local now = GetTime()
    if st.map ~= map or st.cn and abs(pn - st.cn) + abs(pw - st.cw) > 30 or st.now and now - st.now > 1 then
        local frame = st.frame
        C.Reset()
        st.map, st.frame = map, frame
        restart()
    end
    st.now = now

    -- The reading belongs to the picture of the last frame, so the time between two readings is the last frame's.
    local lead = C.Lead()
    local step = clamp(elapsed or 1 / 60, 0.001, 0.2)
    local dt = lead > 0 and st.step or step
    st.step = step
    -- where you were and where you looked in the picture the reading shows, and how fast you were
    local rn, rw, seen, before, gone = st.cn, st.cw, st.facing, st.facing0, fr.pace or 0
    motion(pn, pw, step)
    local cn, cw = st.cn, st.cw
    if not rn or lead <= 0 then rn, rw = cn, cw end
    if not seen or lead <= 0 then seen, before = facing, st.facing end
    st.rn, st.rw = rn, rw
    local zoom = base.zoom
    local right = ns.Ground.CameraButton(IsMouselooking) or ns.Ground.CameraButton(IsMouseButtonDown,"RightButton")
    st.rightT = right and (st.rightT or now) or nil
    local steer = right and now - st.rightT > 0.03
    local look = steer
    if lead > 0 then look = st.steer end
    st.steer = steer
    -- stunned, the right button turns the camera but not you: a facing that stands still says nothing
    fr.facing = look and before and seen ~= before and seen or nil
    if fr.facing then st.turnT = now end
    if not look then st.fe, st.numb = nil, nil elseif st.numb or now - (st.turnT or -9) > 0.1 then look = false end
    fr.f, fr.dt, fr.zoom, fr.s2 = base.f, dt, zoom, st.rough and NOISE_ROUGH ^ 2 or NOISE ^ 2
    fr.yaw = not st.numb and fr.facing or nil
    -- (what begins in this frame is not in the reading yet, what ended in it still is)
    local touch = ns.Ground.CameraInputActive() and true or false
    fr.input = touch or st.touch and lead > 0 or false
    st.touch = touch
    local turn = st.facing and wrap(facing - st.facing) or 0
    fr.turned = abs(turn) > 1e-4 or before and abs(wrap(seen - before)) > 1e-4 or false
    size = fr.input and C.jerk > 0.0004 ^ 2 and 9 or 7
    fr.pace = sqrt(st.vn * st.vn + st.vw * st.vw)
    fr.speed = max(fr.pace, lead > 0 and gone or 0)
    fr.moving = fr.speed > 0.2 or fr.turned
    st.facing0, st.facing = st.facing, facing
    if st.zoom and abs(zoom - st.zoom) > 0.01 then
        if not st.glide and st.bank then
            for _, F in ipairs(st.bank) do
                if not F.loose or abs(F.x[5] - st.zoom) < max(0.02 * st.zoom, 2.5 * sigma(F, 5)) then
                    F.loose, F.ramp, F.sure, F.held = true, true, nil, nil
                end
            end
        end
        st.glide = now
    elseif st.glide and now - st.glide > 1.5 then
        st.glide = nil
        for _, F in ipairs(st.bank or {}) do F.ramp = nil end
    end
    st.zoomGoal = lead > 0 and st.zoom or zoom -- (the reading shows the picture before: there the wheel was still at this)
    st.zoom = zoom

    -- 1) What the last frame showed.
    fr.mx, fr.my, st.why = nil, nil, nil
    -- the pin's place in the last reading, in this one, and the other place it may still (or already) be at
    st.ln, st.lw, st.sn, st.sw, st.an, st.aw = st.sn, st.sw, st.mn, st.mw, st.on, st.ow
    if C.late then st.sn, st.sw, st.an, st.aw = st.on, st.ow, st.mn, st.mw end
    local en, ew = st.en, st.ew -- the last picture had the pin on the edge of a circle
    st.en, st.ew = nil, nil
    fr.x, fr.y, fr.n, fr.w, fr.visit = nil, nil, en or st.sn, ew or st.sw, en
    fr.hx, fr.hy, fr.fix = nil, nil, st.fix
    if st.fix then
        local k = C.lates
        k.n, k.sum, k.max, st.fix = k.n + 1, k.sum + st.fix, max(k.max, st.fix), nil
    end
    if st.sn and st.frame > st.mframe and N.state.ours then
        local x, y = N.Measure(uiScale)
        if x then fr.x, fr.y = x - base.cx, y - base.cy end
        if N.watch.lastX then fr.hx, fr.hy = N.watch.lastX - base.cx, N.watch.lastY - base.cy end
        if en then
            if x then
                compare(en, ew, fr.x, fr.y, now)
                st.readT = now
            end
            x = nil
        elseif x and st.seen == 1 and st.lx then
            -- the second spot of a start: the picture must show the move
            local d = (st.sn - st.ln) ^ 2 + (st.sw - st.lw) ^ 2
            if d > 0.25 and (x - st.lx) ^ 2 + (y - st.ly) ^ 2 < (0.2 * fr.f / (zoom + 5)) ^ 2 * d then
                x, y = nil, "stale"
            end
        end
        if x then
            fr.mx, fr.my, st.lx, st.ly, st.readT = x - base.cx, y - base.cy, x, y, now
        elseif not en then st.why = y end
    end
    if timing(zoom) then
        restart()
        fr.mx, fr.my = nil, nil
    end
    if st.bank then
        local F = st.bank[1]
        advance(st.bank, zoom, now)
        follow(st.bank[1] == F and not F.loose and not st.aim and (fr.input or fr.turned) and F, dt, lead * step)
        if st.why == "clamped" then
            -- out of the screen although it should be well inside: the view jumped (a saved view)
            local px, py = project(st.bank[1].x, fr.f, st.sn - rn, st.sw - rw)
            st.out = px and abs(px) < 0.8 * base.cx and abs(py) < 0.8 * base.cy and (st.out or 0) + 1 or 0
        else st.out = 0 end
        if now - (st.good or now) > LOST or st.out > 1 or st.again then restart() end
    elseif fr.mx then
        -- after two starts that came to nothing the pin rests first: then it is certain where it was read
        st.rest = (st.rest or 0) + 1
        if (st.fails or 0) < 2 or st.rest > 3 then begin(zoom, seen, now) end
    end

    -- 2) The distance: that of the wheel, unless something is in the way.
    local bank = st.bank
    if bank then
        decide(bank, zoom, now)
        for _, F in ipairs(bank) do
            local x = F.x
            x[3], x[4] = clamp(x[3], -15, 15), clamp(x[4], -10, 10)
            if not F.loose then pull(F, zoom) elseif not st.glide then x[5] = min(x[5], 1.03 * zoom) end
        end
    end
    local F = bank and bank[1]
    if F then
        local x, p = F.x, F.p
        local body = C.AimKey()
        if body ~= st.body then
            -- mounted, dismounted, another form: the camera moves to the new height
            local new = C.AimHeight()
            for _, B in ipairs(bank) do B.p[6][6] = B.p[6][6] + max(0.3, abs(new - B.x[6])) ^ 2 end
            st.body, st.aim, st.aimT, st.bodyT, st.aimP = body, true, now, now, nil
        end
        if st.bodyT and now - st.bodyT < 0.8 then
            for _, B in ipairs(bank) do B.p[6][6] = B.p[6][6] + dt end
        else st.bodyT = nil end
        if not F.loose and #bank == 1 and st.glide and abs(x[5] - zoom) < max(0.05, 0.02 * zoom) then st.glide = nil end
        local ask
        if fr.mx and look and not F.loose and not st.check then
            -- your facing tells the yaw: a wrong distance shows as a yaw that does not match it
            local _, _, a1, a2, a5, _, b1, b2, b5 = project(x, fr.f, st.sn - rn, st.sw - rw)
            if a1 then
                local det = a1 * b2 - a2 * b1
                local k5 = abs(det) > 1 and -(a5 * b2 - b5 * a2) / det or 0
                st.wd, st.wp = st.wd or 0, (st.wp or 0.25) + dt
                local k = st.wp * k5 / (k5 * k5 * st.wp + 0.007 ^ 2)
                st.wd = st.wd + k * (wrap(seen - x[1] - x[8]) - k5 * st.wd)
                st.wp = st.wp * (1 - k * k5)
                ask = abs(st.wd) > max(0.02 * zoom, 4 * sqrt(st.wp))
            end
        else st.wd, st.wp = nil, nil end
        if F.loose and not st.glide and #bank == 1 then st.wallT = now end
        st.walls = now - (st.wallT or -9) < 5 or flag(IsIndoors)
        if not look and not st.check and #bank == 1 then
            -- only the left button turns the camera, or nothing: a change of distance looks like a change of
            -- the pitch. Walls come together, so soon after one (and indoors) this is looked at more often.
            local since = now - (st.checkT or 0)
            local walls = st.walls
            local dp = abs(x[2] - (st.checkP or x[2]))
            if not F.loose then
                ask = since > (walls and 0.06 or 0.1) and dp > (walls and 0.012 or 0.045)
                    or since > (walls and 0.25 or 0.5) and fr.input and abs(x[3]) > 0.05
            elseif not fr.input and not fr.turned and since > 0.06
                and (dp > 0.01 or abs(wrap(x[1] - (st.checkY or x[1]))) > 0.02) then
                loosen(F, 0.05 * x[5], st.sn - rn, st.sw - rw)
            elseif st.calm and since > 0.06
                and abs(x[5] - (st.checkD or x[5])) > (abs(x[7]) < 2 and 0.02 or 0.07) * x[5] then
                loosen(F, 0.05 * x[5], st.sn - rn, st.sw - rw) -- is it really the distance? The pin tells.
            end
        end
        local size
        if fr.input or fr.moving or st.glide then st.restT, st.restP = now, nil
        elseif not st.restT then st.restT = now
        elseif not st.check and not F.loose and #bank == 1 and now - st.restT > 0.25 then
            -- nobody touches the camera: when the picture moves all the same, a wall came near, or your body has
            -- changed its size
            st.restP = st.restP or x[2]
            size = abs(x[2] - st.restP) > 0.01 * C.doubt / DOUBT
            if size then st.restP = nil end
        end
        -- A wall only ever brings the camera closer. Farther away than the wheel says: your body has grown.
        if F.loose and #bank == 1 and not (st.glide or st.aim) and x[5] > 1.02 * zoom then
            st.farT = st.farT or now
            if now - st.farT > 0.15 * C.doubt / DOUBT then
                tie(F, zoom)
                size, st.farT = true, nil
            end
        else st.farT = nil end
        if (ask or size) and #bank == 1 then
            local L = loosen(assign(newFilter(), F), 0.2 * x[5], st.sn - rn, st.sw - rw)
            L.score = F.score + 5
            bank[2] = L
            C.stats.check = C.stats.check + 1
        end
        if size then
            for _, B in ipairs(bank) do B.p[6][6] = AIM_LEARN ^ 2 end
            st.was, st.aim, st.aimT, st.bodyT, st.aimP = x[6], true, now, now, nil
            C.stats.size = C.stats.size + 1
        end
        local sD = sigma(F, 5)
        if st.aim or #bank > 1 or F.loose and sD > (st.check and 0.012 or 0.025) * max(4, x[5]) then st.check = true
        elseif st.check then
            st.check, st.checkT, st.checkY, st.checkP, st.checkD, st.wd, st.wp = nil, now, x[1], x[2], x[5], nil, nil
            if F.loose and now - (st.proveT or -9) > 2 then st.prove, st.proveT = 1, now end
        end
        if st.aimP and abs(x[2] - st.aimP) > 0.25 then st.aim, st.aimT, st.aimP, p[6][6] = true, now, nil, AIM_CHECK ^ 2 end
        if st.aim and flag(IsFalling) then
            for _, B in ipairs(bank) do B.p[6][6] = max(B.p[6][6], AIM_CHECK ^ 2) end
        elseif st.aim and #bank == 1 and not st.bodyT then
            local s, old, saved, key = sigma(F, 6), C.AimHeight()
            if now - st.aimT > AIM_TIME and s > 0.04 then
                -- it hardly shows from here (from right above): again when the view has changed
                settle(F, saved and abs(x[6] - old) < 3 * s and old or x[6], x[2])
            elseif saved and s < 0.04 and abs(x[6] - old) < max(0.06, 3 * s) then
                settle(F, old)
            elseif s < 0.012 and (st.clean or 0) > 2 then
                local new = floor(x[6] * 1000 + 0.5) / 1000
                ns.db.ground[key] = new
                settle(F, new)
            end
        end
    end

    -- 3) The pin for the picture of this frame, and the yaw it will have.
    local later = lead * step
    local yn = facing
    st.sureYaw = nil
    if F then
        local x = F.x
        yn = x[1] + (st.goY or x[3] * later)
        if lead > 0 then
            -- When your facing explained the last picture, it tells this one as well: the right button is held (a
            -- stun or fear shows at once as a difference), or the keys turn you and the camera comes along.
            if fr.mx then
                local miss = wrap(seen - x[1] - x[8])
                st.leads = look and abs(miss) < TRUST
                    or not fr.input and st.miss and abs(wrap(miss - st.miss)) < 0.002 + 0.1 * abs(wrap(seen - (before or seen)))
                st.miss = miss
            elseif not fr.visit then st.leads = nil end
            -- (after a rest the first turn shows in the facing at once: held, the button turns both)
            if st.leads and (steer or not (look or touch))
                or right and st.miss and abs(st.miss) < TRUST and abs(turn) > 1e-4 then
                yn = facing - st.miss
                st.sureYaw = yn
            end
        end
    end
    local ahead, side, jump
    local need = (C.late or (st.fails or 0) > 1) and 3 or 2
    if not F then
        -- (after a round of four: farther away. Right behind a tall body the near ones are below the screen)
        local a = clamp(0.25 * zoom, 3.5, 5) * (1 + floor((st.spot or 0) / 4) % 3)
        if not st.mn or st.why == "clamped" or st.why == "invalid" or st.why == "notPlaced"
            or st.why == "untracked" or not st.from then
            st.spot = (st.spot or 0) + 1
            -- (never a right angle apart: that is the step to the second spot)
            local dir = ({ 0, 1.8, pi, -1.8 })[(st.spot - 1) % 4 + 1]
            yn = facing + dir
            ahead, side, jump, st.from, st.rest = a, 0, true, now, 0
        end
    elseif st.seen < need then
        -- the second spot, at a right angle to the first: only the true pose explains both. A close camera
        -- sees less: a smaller angle, towards the middle of the screen.
        if not st.second or st.why == "clamped" or st.why == "invalid" then
            st.second = st.second or (fr.mx or 0) < 0 and zoom < 15 and -1 or 1
            local n, w, D = st.mn - cn, st.mw - cw, zoom
            if st.fails then for _, B in ipairs(bank) do D = min(D, B.x[5]) end end
            yn = atan2(w, n) + st.second * pi / 2 * clamp(D / 15, 0.2, 1)
            ahead, side, jump = sqrt(n * n + w * w), 0, true
        end
    else
        local n, w = st.mn - cn, st.mw - cw
        local fwd, r = n * cos(yn) + w * sin(yn), n * sin(yn) - w * cos(yn)
        ahead, side, jump = wish(F, fwd, r)
        if st.why == "clamped" then ahead, side, jump = zone(F.x[5], F.x[2], F.x[6]), 0, true
        elseif st.why == "untracked" and not ahead then ahead, side = fwd, r end -- you chose a quest: tracked again
        if ahead and not jump then
            local dF, dR = ahead - fwd, side - r
            local q = sqrt(dF * dF + dR * dR)
            if q > 1.5 then ahead, side = fwd + dF / q * 1.5, r + dR / q * 1.5 end
        end
        if en then
            if not ahead then ahead, side = fwd, r end -- back from the edge
        elseif C.edge and not (jump or st.check or bank[2] or C.late or st.why or flag(IsFalling))
            and air.h == 0 and now - (st.edgeT or 0) > 0.5 then
            local vn, vw = edgeSpot(F.x, pn, pw, base.cx, base.cy)
            if vn and N.PlaceAt(cn, cw, vn - cn, vw - cw, map) then
                st.en, st.ew, st.edgeT, st.mframe, ahead = N.state.n, N.state.w, now, st.frame, nil
            end
        end
    end
    st.on, st.ow = en or st.mn, ew or st.mw
    if ahead then
        local Mn, Mw = cn + ahead * cos(yn) + side * sin(yn), cw + ahead * sin(yn) - side * cos(yn)
        local ok, why = N.PlaceAt(cn, cw, Mn - cn, Mw - cw, map)
        if ok then
            st.mn, st.mw, st.mframe = N.state.n, N.state.w, st.frame
            C.stats.place = C.stats.place + 1
        else
            -- The world map is open: the pin stays where it is. A start that has not seen its second spot has proven
            -- nothing yet, and the search for the aim height waits as well.
            st.why, st.aimT = why, now
            if en then st.mn, st.mw = en, ew end
            if F and st.seen < need then st.seen, st.second = 0, nil end
            if not F and why ~= "edgeOfMap" then st.spot = st.spot - 1 end -- (not tried yet)
        end
    end

    if not F or st.seen < need then
        st.began = st.began or now
        return fail(now - st.began < START and "starting" or st.why or "lost")
    end
    st.began = nil

    -- 4) The camera of the picture this frame is drawn on.
    local x = F.x
    st.ok, st.reason = true, "ok"
    st.how = st.check and "sweep" or F.loose and "blocked" or "ekf"
    st.yaw, st.pitch, st.dist, st.ht, st.yawRate = wrap(x[1]), x[2], x[5], x[6], x[3]
    st.rms = 0
    mirror()
    local yaw, pitch = wrap(yn), clamp(x[2] + (st.goP or x[4] * later), PITCH_MIN, PITCH_MAX)
    local hn, hw = cn, cw
    local rate = C.ZoomSpeed() * later -- the wheel is still at work: this picture has one more step of it
    local far = F.ramp and x[5] + clamp(zoom - x[5], -rate, rate) or x[5]
    st.lift, st.guess = rise(now, step), nil
    local ht = x[6] + st.lift
    local o = st.shown
    if o and (abs(wrap(yaw - o.yaw)) + abs(pitch - o.pitch)) * fr.f < 0.3
        and abs(far - o.dist) + abs(ht - o.ht) + abs(hn - o.pn) + abs(hw - o.pw) < 0.004 then
        o.how = st.how -- less than you can see: nothing to draw again
        return o
    end
    st.shown = { yaw = yaw, pitch = pitch, dist = far, ht = ht, rms = 0, points = 1, how = st.how, pn = hn, pw = hw }
    return st.shown
end

-- The picture itself. After the addons ran the game puts its marker on its spot of the coming picture, and
-- ns.Nav.Watch hears where (mx, my = from the middle of the screen). With that the camera is known instead of
-- guessed, also in the picture in which a turn begins, stops or changes its mind.
-- Returns the camera to draw again with, or nil when what is drawn is right already. The word can come twice for
-- one picture: every time it starts from the guess of this frame, and a word that nothing explains (or none: mx =
-- nil) brings the guess back. The tracker itself learns nothing here, the next frame reads the same place anyway.
local GLANCE, GLANCE_ROUGH = 0.3, 3 -- px: less than this is not worth a second drawing (rough: see motion)
local fresh = newFilter()

-- How this picture can differ from the guess, the most likely first. Returns false when there is no such way.
local function expect(way, F, g)
    local x, p, dt = fresh.x, fresh.p, st.step
    local hand = st.touch or fr.input or fr.turned
    fr.yaw = nil
    assign(fresh, F)
    if way == 1 then
        if F.loose and st.calm and not hand then -- something holds the camera, and only that can have moved
            hold(fresh)
            predict(fresh, dt, 0, 0, 1, PUSH)
        else
            predict(fresh, dt, st.qy, st.qp, F.loose and max(1, st.slack or 1) or 0.004, F.loose and PUSH)
        end
        fr.yaw = st.sureYaw
    elseif way == 2 and not hand then -- nobody touches it: a wall
        hold(fresh)
        predict(fresh, dt, 0, 0, (0.3 * max(3, g.dist)) ^ 2 / dt, PUSH)
    elseif way == 2 or way == 3 and not hand then -- the view turned all the same, or your facing does not tell
        predict(fresh, dt, HAND_Y, HAND_P, F.loose and max(1, st.slack or 1) or 0.004, F.loose and PUSH)
    elseif way == 3 and not F.loose then -- a hand can also pull the view to another place between two pictures
        predict(fresh, dt, HAND_Y, HAND_P, 0.004)
        p[1][1], p[2][2] = p[1][1] + LEAP_Y, p[2][2] + LEAP_P
    else return false end
    x[1], x[2], x[5], x[8], x[9] = g.yaw, g.pitch, g.dist, 0, 0
    return true
end

-- By how many pixels the guess misses, or nil when the word says nothing.
local function missed(g, n, w, n0, w0, mx, my)
    at[1], at[2], at[5], at[6] = g.yaw, g.pitch, g.dist, g.ht - st.lift -- (a jump lifts the pin with you)
    local px, py = project(at, fr.f, n, w)
    if not px then return nil end
    local miss = sqrt((px - mx) ^ 2 + (py - my) ^ 2)
    if st.mframe == st.frame and C.sure < 1 and C.shown < 2 then
        -- the pin was moved just now, and whether this picture shows it there already is not proven yet
        local qx, qy = project(at, fr.f, n0, w0)
        if qx and sqrt((qx - mx) ^ 2 + (qy - my) ^ 2) < miss then return nil end
    end
    return miss
end

function C.Late(mx, my)
    local F, g, o = st.bank and st.bank[1], st.guess or st.shown, st.shown
    if not (st.ok and F and g and st.lift) or C.Lead() <= 0 then return nil end
    local n, w, n0, w0 = st.en or st.mn, st.ew or st.mw, st.on, st.ow
    if C.late then n, w, n0, w0 = n0, w0, n, w end
    if not (n and n0) then return nil end
    n, w, n0, w0 = n - st.cn, w - st.cw, n0 - st.cn, w0 - st.cw
    local yaw, pitch, dist, ht, x = g.yaw, g.pitch, g.dist, g.ht, fresh.x
    local miss = mx and missed(g, n, w, n0, w0, mx, my)
    st.fix = miss and 0
    if miss and miss > (st.rough and GLANCE_ROUGH or GLANCE) then
        local kx, ky, kf, kb = fr.mx, fr.my, fr.yaw, fr.facing
        fr.mx, fr.my, fr.facing, st.fix = mx, my, nil, nil
        for way = 1, 3 do
            local chi = expect(way, F, g) and correct(fresh, n, w)
            if chi and chi < SURPRISE then
                yaw, pitch, dist, ht = wrap(x[1] + x[8]), clamp(x[2] + x[9], PITCH_MIN, PITCH_MAX), x[5], x[6] + st.lift
                st.fix = miss
                break
            end
        end
        fr.mx, fr.my, fr.yaw, fr.facing = kx, ky, kf, kb
    end
    if (abs(wrap(yaw - o.yaw)) + abs(pitch - o.pitch)) * fr.f < 0.3 and abs(dist - o.dist) + abs(ht - o.ht) < 0.004 then
        return nil
    end
    st.guess = g
    st.shown = { yaw = yaw, pitch = pitch, dist = dist, ht = ht, rms = 0, points = 1, how = g.how, pn = g.pn, pw = g.pw }
    return st.shown
end

-- For /aoe diag and the recordings: does that word come, is it right, and what did it mend (UI pixels)?
function C.WordReport()
    local h, k = ns.Nav.watch, C.lates
    return string.format("proven=%s heard=%d agreed=%d wrong=%d missed=%d twice=%d used=%d mean=%.1f max=%.1f%s",
        h.good >= h.need and "yes" or "no", h.heard, h.agreed, h.wrong, h.missed, h.twice,
        k.n, k.n > 0 and k.sum / k.n or 0, k.max, h.error and " error=" .. h.error or "")
end

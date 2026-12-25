-- Replays real /aoe probe readings through Track.lua's fit (the code that runs in the game) and prints
-- the camera it finds each frame. Usage: lua5.1 tools/probe_replay.lua <AoEKing.lua> <aimHeight> <fovFactor>
local sv, ht, k = arg[1], tonumber(arg[2] or "2.25"), tonumber(arg[3] or "0.6")
dofile(sv)
local run = AoEKingDB.probes[#AoEKingDB.probes]
-- minimal addon namespace: Ground.lua (projection, linear solver) and Track.lua (fit)
local ns = { Tracker = { IsSecret = function() return false end }, db = { ground = {} } }
GetCVar = function() return "90" end
for _, f in ipairs({ "Ground.lua", "Track.lua" }) do assert(loadfile(f))("AoEKing", ns) end
ns.Ground.FOV_FACTOR = k
local W, H = run.ui[1], run.ui[2]
local f = (H / 2) / math.tan(math.rad(90 * k) / 2)
local base = { f = f, cx = W / 2, cy = H / 2, target = ht }
local rows = {}
for _, line in ipairs(run.rows) do
    local c = {}
    for v in (line .. "|"):gmatch("([^|]*)|") do c[#c + 1] = v end
    rows[#rows + 1] = { t = tonumber(c[1]), idx = tonumber(c[2]), mx = tonumber(c[3]), my = tonumber(c[4]),
        valid = c[5] == "1", clamped = c[6] == "1", zoom = tonumber(c[7]) }
end
local buf, p = {}, nil
local out = {}
for i = 2, #rows do
    local r, prev = rows[i], rows[i - 1]
    if r.valid and not r.clamped and r.mx and prev.idx and prev.idx > 0 then
        local pt = run.points[prev.idx]
        buf[#buf + 1] = { t = r.t, n = pt[1], w = pt[2], mx = r.mx, my = r.my, key = prev.idx }
    end
    local win, seen, d = {}, {}, 0
    for _, m in ipairs(buf) do
        if r.t - m.t <= 0.12 then
            win[#win + 1] = m
            if not seen[m.key] then seen[m.key] = true d = d + 1 end
        end
    end
    if d >= 3 and #win >= 4 then
        if not p then
            -- first solve: several starts
            local best
            for a = 0, 7 do
                for _, pp in ipairs({ 0.35, 0.7, 1.1 }) do
                    local q = { yaw = a * math.pi / 4, yawRate = 0, pitch = pp, pitchRate = 0, dist = r.zoom, ht = ht }
                    local rms = ns.Track.Fit(base, q, { "yaw", "yawRate", "pitch", "pitchRate", "dist" }, win, r.t, 30)
                    if rms and (not best or rms < best) then best, p = rms, q end
                end
            end
        end
        local q = { yaw = p.yaw, yawRate = p.yawRate, pitch = p.pitch, pitchRate = p.pitchRate, dist = p.dist, ht = ht }
        local dt = r.t - (p.t or r.t)
        q.yaw, q.pitch = q.yaw + q.yawRate * dt, q.pitch + q.pitchRate * dt
        local rms = ns.Track.Fit(base, q, { "yaw", "yawRate", "pitch", "pitchRate", "dist" }, win, r.t, 6)
        if rms then
            q.t = r.t
            p = q
            out[#out + 1] = string.format("%d,%.5f,%.6f,%.6f,%.4f,%.3f,%d", i, r.t, q.yaw, q.pitch, q.dist, rms, d)
        end
    end
end
print("row,t,yaw,pitch,dist,rms,points")
print(table.concat(out, "\n"))

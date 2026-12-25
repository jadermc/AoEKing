-- Replays real /aoe probe readings through Track.lua's K.Solve (the exact code that runs in the game) and
-- prints the camera it gives each frame.
-- Usage: lua5.1 tools/track_replay.lua <AoEKing.lua> <probe index> <aimHeight> <fovFactor>
local sv, which, ht, k = arg[1], tonumber(arg[2] or "0"), tonumber(arg[3] or "2.25"), tonumber(arg[4] or "0.6")
dofile(sv)
local probes = AoEKingDB.probes
local run = probes[which > 0 and which or #probes]
local ns = { Tracker = { IsSecret = function() return false end }, db = { ground = { aimHeight = ht } } }
GetCVar = function() return "90" end
for _, f in ipairs({ "Ground.lua", "Track.lua" }) do assert(loadfile(f))("AoEKing", ns) end
ns.Ground.FOV_FACTOR = k
local K = ns.Track
if os.getenv("LADDER") == "old" then K.opts.short, K.opts.single = false, false end
local W, H = run.ui[1], run.ui[2]
local f = (H / 2) / math.tan(math.rad(90 * k) / 2)
local base = { f = f, cx = W / 2, cy = H / 2, target = ht }
local rows = {}
for _, line in ipairs(run.rows) do
    local c = {}
    for v in (line .. "|"):gmatch("([^|]*)|") do c[#c + 1] = v end
    rows[#rows + 1] = { t = tonumber(c[1]), idx = tonumber(c[2]), mx = tonumber(c[3]), my = tonumber(c[4]),
        valid = c[5] == "1", clamped = c[6] == "1", zoom = tonumber(c[7]), facing = tonumber(c[8]) }
end
local st = K.state
print("row,t,yaw,pitch,dist,rms,how,aim")
for i = 2, #rows do
    local r, prev = rows[i], rows[i - 1]
    st.frame = st.frame + 1
    -- the tracker moves its marker every frame in the game; the probe sometimes holds one point
    st.placed, st.placedFrame = { key = prev.idx }, st.frame - 1
    if r.valid and not r.clamped and r.mx and prev.idx and prev.idx > 0 then
        local pt = run.points[prev.idx]
        K.AddReading(r.t, pt[1], pt[2], r.mx, r.my, prev.idx, r.zoom)
    end
    -- like the game: the aim height the tracker has learned so far (starts at the given value)
    local cam = K.Solve(base, r.t, r.facing or 0, r.zoom or 20, K.AimHeight())
    if cam then
        print(string.format("%d,%.5f,%.6f,%.6f,%.4f,%.3f,%s,%.3f", i, r.t, cam.yaw, cam.pitch, cam.dist, cam.rms or -1, cam.how, ns.db.ground.aimHeight))
    else
        print(string.format("%d,%.5f,,,,,none,%.3f", i, r.t, ns.db.ground.aimHeight))
    end
end

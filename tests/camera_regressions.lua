-- Same 20 yd outline as the rapid-turn tests. Check both availability and
-- alignment. Count calls to the game, including rewrites to the same point.
return function(test, run, M, truth, current, eq, assertTrue, out, cast)
    local function motion(o)
        math.randomseed(413)
        local writes, blocked, missing, blockedWrites, radius = 0, 0, 0, 0, 0
        local fps = o.fps or 60
        local frames = fps*4
        local start = o.early and 1 or fps
        local function unavailable()
            return M.navClamped or not M.navValid
        end
        run({name = o.name, zoom = o.zoom or 39, pitch = 35, player = {6-o.range, 2, 1},
            frames = frames, settle = fps, fps = fps, noise = o.noise or 0.02, ht = o.ht or 2.25, free = true,
            each = function(i)
                if i == 1 then current().db.ground.aimHeight = o.saved or 2.234 end
                if o.multiple and i == fps+18 then cast(1, 8190) end
                if o.multiple and i == fps+26 then cast(3, 5394) end
                if i == fps+1 then
                    local set = C_Map.SetUserWaypoint
                    C_Map.SetUserWaypoint = function(pt)
                        writes = writes + 1
                        if unavailable() then blockedWrites = blockedWrites + 1 end
                        return set(pt)
                    end
                end
                if i == start and not o.rest and not o.bump then
                    M.mouse.LeftButton = true
                    CameraOrSelectOrMoveStart()
                end
                if i == o.stop then
                    M.mouse.LeftButton = nil
                    CameraOrSelectOrMoveStop()
                end
                local t = math.max(0, (math.min(o.stop or frames, i)-start)/fps)
                if o.steps then t = math.floor(t*10)/10 end
                if o.rest or o.bump then t = 0 end
                if o.bump then truth.dist = 39 - math.max(0, math.min(8, (i-70)*0.18)) end
                truth.yaw = (o.angle and math.rad(o.angle) or 0.2) + math.rad(95)*math.sin(3.8*t)
                truth.pitch = math.rad(35+24*math.sin(5.2*t))
            end,
            after = function(i,n,w)
                if i <= fps then return end
                if unavailable() then blocked = blocked+1 end
                if current().Ground._mode ~= "nav" then missing = missing+1 end
                radius = math.max(radius, math.sqrt((n-6)^2+(w-2)^2))
            end,
            check = function(worst, avg, _, count)
                out(string.format("          reads %d, hidden %d, clamped %d, writes %d (%d clamped), radius %.4f",
                    count, missing, blocked, writes, blockedWrites, radius))
                if o.clamp then assertTrue(blocked > 0, "must exercise loss and recovery") end
                eq(missing, blocked, "draw on every available reading")
                eq(count, frames-fps-blocked, "all available outlines measured")
                eq(blockedWrites, 0, "never move a clamped waypoint")
                if o.rest then eq(writes, 0, "no idle waypoint writes") end
                assertTrue(radius <= 0.181 and writes < fps, "small and infrequent waypoint changes")
                assertTrue(worst < o.limit and avg < (o.mean or 3), "outline drift")
            end,
        })
    end
    for _, case in ipairs({
        {name="saved height and rapid tilt", range=14, limit=10},
        {name="drag before first reading", range=14, early=true, limit=36, mean=5},
        {name="side view with noisy readings", range=14, ht=1.8, saved=1.8, angle=85, noise=0.08, stop=160, limit=38},
        {name="orbit across a tangent", range=14, ht=1.8, saved=1.8, angle=80, stop=160, limit=15},
        {name="unobstructed after side exit", range=14, zoom=26.95, angle=90, clamp=true, limit=12},
        {name="return on opposite side", range=14, zoom=26.95, angle=225, clamp=true, limit=12},
        {name="obstacle moving camera inward", range=14, ht=1.8, saved=1.8, angle=10, bump=true, limit=5},
        {name="idle with noise", range=8, noise=0.1, rest=true, limit=6},
        {name="two more totems during a turn", range=8, multiple=true, zoom=26.95, stop=160, limit=12},
        {name="stepped input at 100 ms", range=14, steps=true, zoom=26.95, limit=10},
        {name="stepped input near the player", range=3, steps=true, zoom=26.95, limit=25},
        {name="stepped input near a tangent", range=6, steps=true, zoom=39, limit=32},
        {name="return near horizontal screen edge", range=14, zoom=15, clamp=true, limit=10},
    }) do
        test("beta3 motion: " .. case.name, function() motion(case) end)
    end
end

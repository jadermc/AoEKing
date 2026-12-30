-- Where a totem cast on the run is put. The "cast" event comes after the server's answer, and the server had the
-- player further back still (it hears of a running player about twice a second): T.CastPosition.
return function(test, setup, M, current, eq, truthy, near)
    local EARTH, MAGMA, CALL = 8075, 8190, 437009
    local RUN, DT = 7, 1 / 60

    -- Runs north at RUN yd/s from 0,0 for the given seconds; a frame of the addon at every step.
    local function go(seconds, speed, dt)
        dt = dt or DT
        for _ = 1, math.floor(seconds / dt + 0.5) do
            M.Advance(dt)
            local p = M.positions.player
            M.positions.player = { p[1] + (speed or RUN) * dt, p[2], p[3] }
            current().Tracker.PlayerPosition()
        end
    end
    local function begin(opts)
        setup(opts or { spawn = true })
        M.positions.player, M.facing = { 0, 0, 1 }, 0
        return current().Tracker
    end
    local function sent(id, guid) M.FireEvent("UNIT_SPELLCAST_SENT", "player", "", guid or "g1", id) end
    local function done(id, guid) M.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", guid or "g1", id) end
    -- where the player stood, going by where the totem was put
    local function from(T, element, facing)
        local reg = T.active[element]
        truthy(reg, "registered")
        local dn, dw = T.SpawnPoint(element, 0, 0, facing or 0)
        return reg.n - dn, reg.w - dw
    end

    test("cast on the run: the totem is where the server had you, not where you are by now", function()
        local T = begin()
        go(3)
        local at = M.positions.player[1]
        sent(EARTH) go(0.2) done(EARTH)
        local n, w = from(T, 2)
        near(n, at - RUN * T.STALE, 0.02) near(w, 0, 1e-6)
    end)

    test("cast on the run: with no word of when it left, half a second before the event", function()
        local T = begin()
        go(3)
        local at = M.positions.player[1]
        done(EARTH)
        near(from(T, 2), at - RUN * T.CAST_BACK, 0.02)
    end)

    test("cast standing still, after a run and before one: exactly at you", function()
        local T = begin()
        go(2) go(1.2, 0)
        local at = M.positions.player[1]
        sent(EARTH) go(0.2, 0) done(EARTH)
        near(from(T, 2), at, 1e-6, "standing")
        -- off again while the server answers: the totem does not follow
        go(1, 0)
        sent(MAGMA, "g2") go(0.2) done(MAGMA, "g2")
        near(from(T, 1), at, 1e-6, "left before the answer")
    end)

    test("the facing is the one of the moment the cast left", function()
        local T = begin()
        go(1, 0)
        M.facing = 1.2 go(0.1, 0)
        sent(EARTH)
        for i = 1, 12 do M.facing = 1.2 + i * 0.1 go(DT, 0) end
        done(EARTH)
        local n, w = from(T, 2, 1.2)
        near(n, 0, 1e-6) near(w, 0, 1e-6)
    end)

    test("a key pressed again does not change where the first cast left", function()
        local T = begin()
        go(2)
        local at = M.positions.player[1]
        sent(EARTH, "g1") go(0.1) sent(EARTH, "g2") go(0.1) done(EARTH, "g1")
        near(from(T, 2), at - RUN * T.STALE, 0.02)
    end)

    test("another spell's cast, an old one, a secret one: not taken for this totem's", function()
        for _, what in ipairs({ "other", "old", "secret id", "secret guid" }) do
            local T = begin()
            go(2)
            if what == "other" then sent(MAGMA) go(0.1) elseif what == "old" then sent(EARTH, "g0") go(3)
            elseif what == "secret id" then M.FireEvent("UNIT_SPELLCAST_SENT", "player", "", "g1", M.Secret()) go(0.1)
            else M.FireEvent("UNIT_SPELLCAST_SENT", "player", M.Secret(), M.Secret(), EARTH) go(0.1) end
            local at = M.positions.player[1]
            done(EARTH)
            local back = what == "secret guid" and 0.1 + T.STALE or T.CAST_BACK
            near(from(T, 2), at - RUN * back, 0.02, what)
            eq(#current().log, 0, table.concat(current().log, " | "))
        end
    end)

    test("a portal, a long pause or another map: nothing from before is used", function()
        local T = begin()
        go(2)
        M.Advance(DT) M.positions.player = { 900, 40, 1 }
        done(EARTH)
        local n, w = from(T, 2)
        near(n, 900, 1e-6, "portal") near(w, 40, 1e-6, "portal")
        go(1)
        M.Advance(5) -- no picture for five seconds
        M.positions.player = { 950, 40, 1 }
        done(MAGMA)
        near(from(T, 1), 950, 1e-6, "pause")
        go(1)
        M.Advance(DT)
        local p = M.positions.player
        M.positions.player = { p[1], p[2], 0 }
        done(EARTH)
        near(from(T, 2), p[1], 1e-6, "map") eq(T.active[2].map, 0, "map")
    end)

    test("nothing was being drawn: the position of the cast itself", function()
        local T = begin()
        M.Advance(10)
        M.positions.player = { 50, 0, 1 }
        sent(EARTH)
        M.Advance(0.6)
        M.positions.player = { 54.2, 0, 1 }
        done(EARTH)
        near(from(T, 2), 50, 1e-6)
    end)

    test("Totemic Call on the run: the totems are brought to where the server had you", function()
        local T = begin()
        M.spells[CALL] = { name = "Totemic Call", icon = 3, desc = "Relocates your active totems to your location." }
        sent(EARTH) done(EARTH)
        go(4)
        local at = M.positions.player[1]
        sent(CALL, "c") go(0.15) done(CALL, "c")
        near(from(T, 2), at - RUN * T.STALE, 0.02)
    end)

    test("a totem known only by its slot on the run: not ahead of you", function()
        local T = begin()
        go(2)
        local at = M.positions.player[1]
        M.totems[2] = { name = "Strength of Earth Totem", start = M.time, duration = 120, icon = 1, id = EARTH }
        M.FireEvent("PLAYER_TOTEM_UPDATE", 2)
        near(from(T, 2), at - RUN * T.CAST_BACK, 0.02)
        truthy(T.active[2].guess, "a guess")
    end)

    -- A server that hears of the player every half second: every network and every moment of the cast.
    test("cast on the run: never more than 2.2 yd off, at any speed of the network", function()
        local worst, sum, count, oldSum = 0, 0, 0, 0
        for _, wait in ipairs({ 0.03, 0.08, 0.15, 0.25, 0.4 }) do
            for phase = 0, 9 do
                local T = begin()
                go(2 + phase * 0.05)
                local at, t = M.positions.player[1], 2 + phase * 0.05
                local real = at - RUN * (t % 0.5)
                sent(EARTH) go(wait) done(EARTH)
                local err = math.abs(from(T, 2) - real)
                worst, sum, count = math.max(worst, err), sum + err, count + 1
                oldSum = oldSum + math.abs(M.positions.player[1] - real)
            end
        end
        truthy(worst <= 2.2, "worst " .. worst)
        truthy(sum / count < oldSum / count / 2.5, "mean " .. sum / count .. ", before " .. oldSum / count)
    end)

    test("the key pressed before the last cooldown ended: the server took the cast later, not at the key", function()
        local T = begin()
        go(3)
        M.facing = 1 sent(EARTH) go(0.2) M.facing = 0 go(0.6)
        done(EARTH)
        -- taken 0.5 s before the event, 0.3 after the key; the last the server heard was the turn back, 0.2 after it
        local n, w = from(T, 2)
        near(n, RUN * 3.2, 0.25) near(w, 0, 1e-6, "facing of that moment")
    end)

    -- D1 of the review: a stop reaches the server at once, so half a second of doubt is not subtracted from it.
    test("stopped just before the key, or at it: exactly at you", function()
        for _, stood in ipairs({ 0, 0.05, 0.1, 0.2 }) do
            for _, wait in ipairs({ 0.05, 0.2, 0.4 }) do
                local T = begin()
                go(2) go(stood, 0)
                local at = M.positions.player[1]
                sent(EARTH) go(wait, 0) done(EARTH)
                near(from(T, 2), at, 1e-6, stood .. " s before, answer in " .. wait)
            end
        end
        local T = begin()
        go(2) go(T.CAST_BACK - T.STALE + 0.05, 0)
        done(EARTH)
        near(from(T, 2), M.positions.player[1], 1e-6, "no word of when it left")
    end)

    test("a stop as short as 0.05 s at the key counts as a stop", function()
        local T = begin()
        go(2)
        local at = M.positions.player[1]
        sent(EARTH) go(0.05, 0) go(0.35) done(EARTH)
        near(from(T, 2), at, 1e-6)
    end)

    test("off at a run right after the key: the totem stays where you stood", function()
        local T = begin()
        go(1, 0) sent(EARTH) go(0.4) done(EARTH)
        near(from(T, 2), 0, 1e-6)
    end)

    test("the game's latency tells a slow answer from a key pressed too early", function()
        local saved, home, world = GetNetStats, 40, 60
        GetNetStats = function() return 0, 0, home, world end
        local ok, err = pcall(function()
            local T = begin()
            go(3)
            local function off(wait)
                local left = M.positions.player[1]
                sent(EARTH) go(wait) done(EARTH)
                return M.positions.player[1] - from(T, 2), M.positions.player[1] - left
            end
            near(off(0.4), RUN * (0.06 + T.WAIT_OVER + T.STALE), 0.02, "fast network, early key")
            home, world = 700, 650
            local back, ran = off(0.8)
            near(back, ran + RUN * T.STALE, 0.02, "slow network")
            for _, v in ipairs({ 0, "secret" }) do
                home, world = 0, v == "secret" and M.Secret() or 0
                near(off(0.8), RUN * (T.WAIT_MAX + T.STALE), 0.02, "latency " .. v)
            end
            eq(#current().log, 0, table.concat(current().log, " | "))
        end)
        GetNetStats = saved
        if not ok then error(err, 0) end
    end)

    test("the two events of a cast named differently: the last press of that spell", function()
        local T = begin()
        go(2)
        local at = M.positions.player[1]
        sent(EARTH, "a") go(0.2) done(EARTH, "b")
        near(from(T, 2), at - RUN * T.STALE, 0.02)
    end)

    -- ===== What the server was told =====
    -- From standing, so that the beat is known. dn, dw: the direction of the run.
    -- The rules alone, unless said otherwise (T.TRUST).
    local function stand(trust) local T = begin() T.TRUST = trust or 1 go(1, 0) return T end
    local function run(seconds, dn, dw, dt)
        dt = dt or DT
        for _ = 1, math.floor(seconds / dt + 0.5) do
            M.Advance(dt)
            local p = M.positions.player
            M.positions.player = { p[1] + (dn or 1) * RUN * dt, p[2] + (dw or 0) * RUN * dt, p[3] }
            current().Tracker.PlayerPosition()
        end
    end
    local FRAME = RUN * DT + 0.01 -- yd: one picture

    test("clock: cast on the run, the totem is at the last half second counted from the start", function()
        for _, ran in ipairs({ 0.1, 0.45, 0.55, 0.95, 1.2, 1.9, 2.3 }) do
            for _, wait in ipairs({ 0.05, 0.3, 0.45 }) do
                local T = stand()
                run(ran) sent(EARTH) run(wait) done(EARTH)
                near(from(T, 2), RUN * math.floor(ran / 0.5) * 0.5, (1 + ran) * FRAME, ran .. " s of run, answer in " .. wait)
            end
        end
    end)

    test("clock: a quarter of the place comes from the middle of a beat: never more than 0.5 yd from the rules", function()
        for i = 0, 12 do
            local T = stand(0.75)
            local ran = 1.07 + i * 0.06
            run(ran) sent(EARTH) run(0.3) done(EARTH)
            local n, told = from(T, 2), RUN * math.floor(ran / 0.5 + 1e-6) * 0.5
            local mid = RUN * (ran - 0.25)
            near(n, told * 0.75 + mid * 0.25, 2 * FRAME, ran .. " s")
            truthy(math.abs(n - told) <= 0.5 + 2 * FRAME, ran .. " s: " .. n - told)
        end
        local T = begin()
        eq(T.TRUST, 0.75)
        go(1, 0) run(1) run(0.4, 0) sent(EARTH) run(0.2, 0) done(EARTH)
        near(from(T, 2), M.positions.player[1], 1e-6, "standing: exact")
        T = begin()
        go(1, 0) run(1) run(0.2, 0)
        local at = M.positions.player[1]
        sent(EARTH) run(0.2) done(EARTH)
        near(from(T, 2), at, 1e-6, "stopped just before the key, off at it: exact")
        T = begin()
        go(1, 0) run(1) run(0.2, 0) M.facing = M.facing + 0.2 run(DT, 0)
        at = M.positions.player[1]
        sent(EARTH) run(0.2) done(EARTH)
        near(from(T, 2, M.facing), at, 1e-6, "the same after a turn on the spot")
    end)

    test("clock: cast in the last moment of a stop: where you stopped", function()
        local T = stand()
        run(0.8) run(0.3, 0)
        sent(EARTH) run(0.3) done(EARTH)
        near(from(T, 2), RUN * 0.8, FRAME)
    end)

    test("clock: a key pressed too early: counted back by the time the answers have been taking", function()
        local T = stand()
        for i = 1, 3 do sent(EARTH, "g" .. i) run(0.3, 0) done(EARTH, "g" .. i) end
        run(1.25) sent(EARTH, "q") run(0.8) done(EARTH, "q") -- taken 1.75 s after the start; the beat was at 1.5
        near(from(T, 2), RUN * 1.5, 3 * FRAME)
        T = stand()
        for i = 1, 3 do sent(EARTH, "h" .. i) run(0.3, 0) done(EARTH, "h" .. i) end
        run(0.75) sent(EARTH, "r") run(0.8) done(EARTH, "r") -- taken at 1.25: 1.17 to 1.33, one beat
        near(from(T, 2), RUN * 1, 3 * FRAME)
        T = stand()
        for i = 1, 3 do sent(EARTH, "i" .. i) run(0.3, 0) done(EARTH, "i" .. i) end
        run(0.53) sent(EARTH, "s") run(0.8) done(EARTH, "s") -- taken at 1.03, the beat was at 1.0: too near to tell
        near(from(T, 2), RUN * 0.75, 3 * FRAME)
    end)

    test("clock: another key, a jump and a landing start the half second again", function()
        local T = stand()
        run(0.7) run(0.3, 0.7071, 0.7071) sent(EARTH) run(0.3, 0.7071, 0.7071) done(EARTH)
        local n, w = from(T, 2)
        near(n, RUN * 0.7, 0.2, "key") near(w, 0, 0.2, "key")
        for _, what in ipairs({ "jump", "landing" }) do
            local saved, falling = IsFalling, what == "landing"
            IsFalling = function() return falling end
            local ok, err = pcall(function()
                T = stand()
                run(0.8) falling = not falling run(0.3) sent(EARTH) run(0.3) done(EARTH)
                near(from(T, 2), RUN * 0.8, 2 * FRAME, what)
            end)
            IsFalling = saved
            if not ok then error(err, 0) end
        end
    end)

    test("clock: turning tells the server again, and the course of a turn is not another key", function()
        local T = stand()
        local n, w
        run(0.7)
        for i = 1, 40 do -- 1.8 rad a second, running ahead all the time
            M.facing = M.facing + 0.03
            run(DT, math.cos(M.facing), math.sin(M.facing))
        end
        local here = M.positions.player
        sent(EARTH) done(EARTH)
        n, w = from(T, 2, M.facing)
        truthy(math.sqrt((n - here[1]) ^ 2 + (w - here[2]) ^ 2) <= RUN * 0.15, "at most an eighth of a second old")
        -- a slow turn, 0.05 rad in all: no news
        T = stand()
        run(0.7)
        for i = 1, 10 do M.facing = M.facing + 0.005 run(DT) end
        sent(EARTH) done(EARTH)
        near(from(T, 2, M.facing), RUN * 0.5, FRAME, "slow turn")
        -- 0.08 rad: still no news; 0.15 rad: one, when it passes 0.1 (the seventh of ten pictures)
        for _, c in ipairs({ { 0.008, 0.5 }, { 0.015, 0.7 + 7 * DT } }) do
            T = stand()
            run(0.7)
            for i = 1, 10 do M.facing = M.facing + c[1] run(DT) end
            sent(EARTH) done(EARTH)
            near(from(T, 2, M.facing), RUN * c[2], 1.5 * FRAME, "turn of " .. c[1] * 10)
        end
    end)

    test("clock: one slow picture with no news of the place is not a stop, two are", function()
        for _, still in ipairs({ 1, 2 }) do
            local T = stand()
            run(0.7, 1, 0, 1 / 30)
            run(still / 30, 0, 0, 1 / 30)
            local at = M.positions.player[1]
            run(1 / 30, 1, 0, 1 / 30)
            T.PlayerPosition()
            run(0.1, 1, 0, 1 / 30) sent(EARTH) run(0.2, 1, 0, 1 / 30) done(EARTH)
            near(from(T, 2), still == 1 and RUN * 0.5 or at, RUN / 30 + 0.02, still .. " still")
        end
    end)

    test("clock: a long straight run is never more than half a beat off, whether the beats slip or not", function()
        for _, fps in ipairs({ 30, 60, 144 }) do
            local dt = 1 / fps
            local slip, due, last = 0.5, 0.5, 0
            local T = stand()
            local start = M.time
            for i = 1, 12 * fps do
                run(dt, 1, 0, dt)
                local t = M.time - start
                if t >= slip then last, slip = M.positions.player[1], t + 0.5 end
                if t >= due then due = due + 0.5 end
                if i % 97 == 0 then
                    local exact = RUN * (due - 0.5)
                    M.FireEvent("UNIT_SPELLCAST_SENT", "player", "", "g" .. i, EARTH)
                    M.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "g" .. i, EARTH)
                    local n = from(T, 2)
                    truthy(math.abs(n - last) <= RUN * 0.25 + 0.4, fps .. " fps, slip: " .. n - last)
                    truthy(math.abs(n - exact) <= RUN * 0.25 + 0.4, fps .. " fps, exact: " .. n - exact)
                end
            end
        end
    end)

    test("clock: after a portal in the middle of a run the beat is not known: the old rule, until the next news", function()
        local T = stand()
        run(1.3)
        M.Advance(DT) M.positions.player = { 900, 0, 1 } T.PlayerPosition()
        run(1)
        local at = M.positions.player[1]
        sent(EARTH) run(0.2) done(EARTH)
        near(from(T, 2), at - RUN * T.STALE, 0.05, "not known")
        run(0.2, 0) run(0.3) sent(MAGMA, "g2") run(0.2) done(MAGMA, "g2")
        near(from(T, 1), M.positions.player[1] - RUN * 0.5, FRAME, "known again")
        T = stand()
        run(1.3)
        M.Advance(DT) M.positions.player = { 900, 0, 1 } T.PlayerPosition()
        run(0.4) M.facing = M.facing + 0.2 run(DT)
        at = M.positions.player[1]
        run(0.3) sent(EARTH) run(0.2) done(EARTH)
        near(from(T, 2, M.facing), at, FRAME, "a turn is news too")
    end)

    test("clock: hidden facing, fall or position: nothing breaks and standing casts stay exact", function()
        local saved = IsFalling
        IsFalling = function() return M.Secret() end
        local ok, err = pcall(function()
            local T = stand()
            M.facing = M.Secret()
            run(0.7) sent(EARTH) run(0.2) done(EARTH)
            M.facing = 0
            run(1, 0)
            local at = M.positions.player[1]
            sent(EARTH, "g2") run(0.2, 0) done(EARTH, "g2")
            near(from(T, 2), at, 1e-6)
            eq(#current().log, 0, table.concat(current().log, " | "))
        end)
        IsFalling = saved
        if not ok then error(err, 0) end
    end)

    test("diary of casts: only in a test version, without your place in the world or any name", function()
        local T = stand()
        local ns = current()
        M.positions.player = { 4321, -8765, 1 }
        ns.version = "9.9.9-beta1" ns.RecorderModule.StartDiary()
        local tick = M.tickers[#M.tickers]
        go(1, 0) run(1) sent(EARTH) run(0.3) done(EARTH)
        local reg, list = T.active[2], AoEKingDB.casts
        eq(#list, 1, "one cast") eq(list[1].why, "beat")
        near(list[1].wait, 0.3, 0.02) truthy(#list[1].way > 50, "the way before: " .. #list[1].way)
        truthy(#list[1].looks == 1 and list[1].looks[1]:find("no", 1, true), "no bonus yet")
        M.auras[1] = { name = reg.name:gsub(" Totem.*$", ""), expirationTime = M.time + 60 }
        run(0.2) tick()
        truthy(list[1].looks[#list[1].looks]:find("yes", 1, true), "the bonus came")
        local function check(v)
            if type(v) == "table" then for _, x in pairs(v) do check(x) end return end
            v = tostring(v)
            truthy(not v:find("43%d%d") and not v:find("87%d%d") and not v:find("Totem") and not v:find("g1"), v)
        end
        check(list)
        for i = 1, 40 do run(0.1) sent(EARTH, "m" .. i) done(EARTH, "m" .. i) for _ = 1, 9 do tick() end end
        truthy(#AoEKingDB.casts <= 14, "kept: " .. #AoEKingDB.casts)
        -- a totem of another element neither takes a place nor ends the watch
        local kept, looks = #list, #list[#list].looks
        sent(MAGMA, "f") done(MAGMA, "f")
        M.auras[1] = nil
        run(0.2) tick()
        eq(#list, kept, "Strength only")
        truthy(#list[#list].looks > looks, "still watched")
        T.Clear() tick()
        eq(#ns.log, 0, table.concat(ns.log, " | "))
        ns.version = "9.9.9" ns.RecorderModule.StartDiary()
        eq(AoEKingDB.casts, nil, "forgotten by the public version") eq(ns.Diary, nil)
        sent(EARTH, "z") run(0.1) done(EARTH, "z")
        eq(AoEKingDB.casts, nil, "nothing written")
    end)

    -- "_" written as a global taints the game's own windows. Read from the compiled files: every path is covered.
    test("no file writes a global \"_\"", function()
        local function scan(path)
            local s, p, found = string.dump(assert(loadfile(path))), 13, nil
            local wide = s:byte(9)
            local function num(k)
                local v = 0
                for i = k, 1, -1 do v = v * 256 + s:byte(p + i - 1) end
                p = p + k
                return v
            end
            local function str()
                local l = num(wide)
                local r = l > 0 and s:sub(p, p + l - 2) or nil
                p = p + l
                return r
            end
            local function fn()
                str() num(4) num(4) p = p + 4
                local code, k = {}, {}
                for i = 1, num(4) do code[i] = num(4) end
                for i = 1, num(4) do
                    local t = num(1)
                    if t == 1 then num(1) elseif t == 3 then p = p + 8 elseif t == 4 then k[i] = str() end
                end
                for _ = 1, num(4) do fn() end
                for _ = 1, num(4) do num(4) end
                for _ = 1, num(4) do str() num(4) num(4) end
                for _ = 1, num(4) do str() end
                for _, c in ipairs(code) do
                    if c % 64 == 7 and k[math.floor(c / 16384) + 1] == "_" then found = path end
                end
            end
            fn()
            return found
        end
        local seen = 0
        for line in io.lines("AoEKing.toc") do
            local f = line:match("^([%w_\\/]+%.lua)%s*$")
            if f then seen = seen + 1 eq(scan((f:gsub("\\", "/"))), nil) end
        end
        truthy(seen >= 15, "files: " .. seen)
    end)

    -- What the recordings and the videos allow: the bonus of 24 and 28 December asks for 0.49 to 0.85 s in all, with
    -- answers of 0.30 to 0.47 s.
    test("the times agree with what was measured in the game; enough positions are kept for them", function()
        local T = begin()
        truthy(T.CAST_BACK >= 0.49 and T.CAST_BACK <= 0.85, "CAST_BACK")
        truthy(0.30 + T.STALE >= 0.49 and 0.47 + T.STALE <= 0.85, "STALE")
        go(3, RUN, 1 / 144)
        local n, _, _, _, at = T.PositionAt(M.time - 1.5)
        near(at, M.time - 1.5, 1e-6, "kept at 144 pictures a second") near(n, M.positions.player[1] - RUN * 1.5, 0.05)
    end)

    test("the kept positions create nothing while you play", function()
        local T = begin()
        go(4)
        collectgarbage() collectgarbage("stop")
        local a = collectgarbage("count")
        for i = 1, 2000 do T.Remember(M.time + i * DT, i * 0.1, 0, 1) end
        local b = collectgarbage("count")
        collectgarbage("restart")
        truthy(b - a < 1, "KB: " .. (b - a))
    end)

    test("recording: the totem's buff is yes, no or cannot tell (it was always \"?\" while absent)", function()
        local T = begin()
        go(1)
        done(EARTH)
        SlashCmdList.AOEKING("record 20")
        local function state()
            M.Advance(1.1)
            M.Update(AoEKingGround, 0.25)
            local samples = AoEKingDB.diag.samples
            local m = samples[#samples].mine["2"]
            return m.buff, m.buffLeft
        end
        local name = T.active[2].name:gsub(" Totem.*$", "")
        eq((state()), false, "no buff")
        M.auras[1] = { name = name, expirationTime = M.time + 60 }
        local has, left = state()
        eq(has, true, "buff")
        truthy(type(left) == "number" and left > 50 and left < 60, "left " .. tostring(left))
        M.auras[1] = { name = M.Secret() }
        eq((state()), "?", "hidden name")
    end)
end

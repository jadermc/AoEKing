-- Navigation regressions shared by the private and public test runs.
return function(test, setup, M, current, eq, truthy, near)
    local function ready()
        setup()
        M.navOn = true
        local nav = current().Nav
        truthy(nav.PlaceAt(0, 0, 3, 0, 1))
        return nav, M.navFrame
    end

    test("nav: only the first unchanged screen reading after a move is stale", function()
        local nav, frame = ready()
        frame._cx, frame._cy = 963.4, 494.23
        eq(nav.Measure(1), 963.4)
        truthy(nav.PlaceAt(0, 0, 3.02, 0, 1))
        local x, reason = nav.Measure(1)
        eq(x, nil)
        eq(reason, "stale")
        for i = 1, 50 do eq(nav.Measure(1), 963.4) end
        truthy(nav.PlaceAt(0, 0, 3.06, 0, 1))
        frame._cy = 495
        eq(nav.Measure(1), 963.4, "one axis is enough to distinguish a new reading")
    end)

    test("nav: reject partial, nonfinite, restricted and unrelated screen positions", function()
        local nav, frame = ready()
        local function rejected(x, y, scale, ui)
            frame._cx, frame._cy, frame._scale = x, y, scale
            eq(nav.Measure(ui), nil)
        end
        rejected(5, nil, 1, 1)
        rejected(10, 20, 0, 1)
        rejected(10, 20, 1, 0)
        rejected(math.huge, 20, 1, 1)
        rejected(0 / 0, 20, 1, 1)
        local secret = {}
        M.secrets[secret] = true
        rejected(10, secret, 1, 1)
        M.secrets[secret] = nil
        M.navClamped = true
        rejected(10, 20, 1, 1)
        M.navClamped, M.navValid = false, false
        rejected(10, 20, 1, 1)
        M.navValid, M.superPin = true, false
        C_Navigation.GetFrame = function() return frame end
        rejected(10, 20, 1, 1)
    end)

    test("nav: explicit rejection by the game preserves the last accepted waypoint", function()
        local nav = ready()
        local y = AoEKingDB.ownPin.y
        C_Map.SetUserWaypoint = function() return false end
        eq(nav.PlaceAt(0, 0, 3.13, 0, 1), false)
        eq(AoEKingDB.ownPin.y, y)
        eq(nav.state.n, 3)
        truthy(nav.IsOwnPin(M.userPin))
        nav.Release("done")
        eq(M.userPin, nil)
        eq(nav.PlaceAt(0, 0, 3, 0, 1), false)
        eq(nav.state.saved, nil)
        eq(AoEKingDB.ownPin, nil)
    end)

    test("nav: use the position stored by the game after coordinate rounding", function()
        setup()
        local nav, set = current().Nav, C_Map.SetUserWaypoint
        M.mapW, M.mapH = 12000, 8000
        -- Simulate the spacing of adjacent floats in [0.5, 1).
        local function rounded(n) return math.floor(n * 2^24 + 0.5) / 2^24 end
        C_Map.SetUserWaypoint = function(p)
            set(UiMapPoint.CreateFromCoordinates(p.uiMapID, rounded(p.position.x), rounded(p.position.y)))
            return true
        end
        for i = 1, 100 do
            truthy(nav.PlaceAt(0, 0, -3 + 0.18 * math.sin(i), -2 + 0.18 * math.cos(i), 1))
            local n, w = M.PinWorld()
            near(nav.state.n, n, 1e-9)
            near(nav.state.w, w, 1e-9)
        end
    end)

    test("nav: a replacement player pin just 0.09 yd away also takes priority", function()
        local nav = ready()
        local p = M.userPin.position
        local replacement = UiMapPoint.CreateFromCoordinates(1415, p.x + 0.09 / M.mapW, p.y)
        C_Map.SetUserWaypoint(replacement)
        eq(nav.PlaceAt(0, 0, 3.03, 0, 1), false)
        nav.Release("done")
        eq(M.userPin, replacement)
    end)
    test("nav: leave an unreadable personal pin alone and resume once it is visible", function()
        local ns = setup()
        M.navOn = true
        local nav, get = ns.Nav, C_Map.GetUserWaypoint
        local pin = UiMapPoint.CreateFromCoordinates(1415, 0.6, 0.4)
        C_Map.SetUserWaypoint(pin)
        for _, fn in ipairs({function() return M.Secret() end, function() error("unavailable") end,
                function() return nil end, function() return {uiMapID=1415, position=M.Secret()} end}) do
            C_Map.GetUserWaypoint = fn
            eq(nav.PlaceAt(0, 0, 3, 0, 1), false)
            eq(M.userPin, pin)
            eq(AoEKingDB.ownPin, nil)
        end
        C_Map.GetUserWaypoint = get
        truthy(nav.PlaceAt(0, 0, 3, 0, 1))
        local own = M.userPin
        C_Map.GetUserWaypoint = function() return M.Secret() end
        nav.Release("done")
        eq(M.userPin, own)
        truthy(nav.state.pending)
        C_Map.GetUserWaypoint = get
        nav.Retry()
        eq(M.userPin, pin)
        eq(AoEKingDB.ownPin, nil)
    end)

    test("nav: restricted navigation or camera readings do not break the next frame", function()
        local nav, frame = ready()
        local ns = current()
        local get, mounted, cvar = C_Navigation.GetFrame, IsMounted, GetCVar
        for _, fn in ipairs({function() return M.Secret() end, function() error("unavailable") end}) do
            C_Navigation.GetFrame, IsMounted = fn, fn
            eq(nav.Measure(1), nil)
            eq(ns.Track.AimKey(), "aimHeight")
            GetCVar = function(k)
                if k == "cameraFov" then return fn() end
                return cvar(k)
            end
            truthy(ns.DiagnosticReport():find("cameraFov=?", 1, true))
        end
        C_Navigation.GetFrame, IsMounted, GetCVar = get, mounted, cvar
        frame._cx, frame._cy = 800, 500
        eq(nav.Measure(1), 800)
    end)

    for _, case in ipairs({"secret", "exception", "refused", "quest", "new pin", "reload", "tracking retry"}) do
        test("nav: verify a restored pin before changing tracking after " .. case, function()
            local ns = setup({playerBuild=true})
            M.navOn = true
            local nav, get, set = ns.Nav, C_Map.GetUserWaypoint, C_Map.SetUserWaypoint
            local old = UiMapPoint.CreateFromCoordinates(1415, 0.58, 0.42)
            local other = UiMapPoint.CreateFromCoordinates(1415, 0.58001, 0.42)
            set(old)
            if case == "quest" then M.superQuest = 7878 end
            truthy(nav.PlaceAt(0, 0, 3, 0, 1))
            local n = 0
            local track = C_SuperTrack.SetSuperTrackedUserWaypoint
            if case == "refused" then
                C_Map.ClearUserWaypoint()
                C_Map.SetUserWaypoint = function() return false end
            elseif case == "tracking retry" then
                C_SuperTrack.SetSuperTrackedUserWaypoint = function() return false end
            else
                C_Map.GetUserWaypoint = function()
                    n = n + 1
                    if n ~= 2 then return get() end
                    if case == "exception" then error("unavailable") end
                    return M.Secret()
                end
            end
            nav.Release("done")
            truthy(nav.state.pending and AoEKingDB.ownPin and AoEKingDB.ownPin.previous)
            local writes = M.navSetCount
            if case == "new pin" then set(other) end
            C_Map.GetUserWaypoint, C_Map.SetUserWaypoint = get, set
            C_SuperTrack.SetSuperTrackedUserWaypoint = track
            if case == "reload" then
                ns = setup({playerBuild=true, db=AoEKingDB, userPin=M.userPin})
                nav = ns.Nav
            end
            nav.Retry()
            eq(nav.state.pending, nil)
            eq(AoEKingDB.ownPin, nil)
            if case == "new pin" then
                eq(M.userPin, other)
                truthy(M.superPin)
            else
                eq(M.userPin, old)
                eq(M.superPin, false)
                if case == "quest" then eq(M.superQuest, 7878) end
                if case ~= "refused" and case ~= "reload" then eq(M.navSetCount, writes) end
            end
        end)
    end
    for _, action in ipairs({"release", "next placement", "reload"}) do
        test("nav: unreadable first placement respects a close new pin at " .. action, function()
            local ns = setup({playerBuild=true})
            M.navOn = true
            local nav, get = ns.Nav, C_Map.GetUserWaypoint
            C_Map.GetUserWaypoint = function() return M.Secret() end
            eq(nav.PlaceAt(0, 0, 3, 0, 1), false)
            eq(nav.Measure(1), nil)
            eq(M.superPin, false)
            C_Map.GetUserWaypoint = get
            local pos = M.userPin.position
            local replacement = UiMapPoint.CreateFromCoordinates(1415, pos.x + 0.09/M.mapW, pos.y)
            C_Map.SetUserWaypoint(replacement)
            if action == "next placement" then eq(nav.PlaceAt(0, 0, 3.1, 0, 1), false) end
            if action == "reload" then
                ns = setup({playerBuild=true, db=AoEKingDB, userPin=replacement})
            else
                nav.Release("done")
            end
            eq(AoEKingDB.ownPin, nil)
            eq(M.userPin, replacement)
            eq(M.superPin, false)
        end)
    end
end

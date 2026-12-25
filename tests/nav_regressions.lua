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
end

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

    local function native(label, fn)
        test("nav: native diamond "..label,function()
            local saved, enums = SuperTrackedFrame, Enum
            local ok, err = pcall(function()
                setup()
                local nav = current().Nav
                M.navOn = true
                local visual = {
                    navFrame = M.navFrame, calls = 0,
                    ForceTransparentUntil = function(self,t) self.calls = self.calls+1 self.transparentUntil=t end,
                }
                Enum = {SuperTrackingType={UserWaypoint=1, Quest=0, Corpse=2}}
                SuperTrackedFrame = visual
                C_SuperTrack.GetHighestPrioritySuperTrackingType = function() return 1 end
                M.navFrame._cx,M.navFrame._cy = 1083,714
                fn(nav,visual)
                truthy(M.navFrame:IsShown())
                eq(M.navFrame:GetAlpha(),1)
                eq(#current().log,0)
            end)
            SuperTrackedFrame, Enum = saved, enums
            if not ok then error(err,0) end
        end)
    end

    for _, setting in ipairs({"1","0","absent"}) do
        native("fades only while measuring the owned point with navigation "..setting,function(nav,visual)
            if setting=="absent" then M.cvars.showInGameNavigation=nil
            else M.cvars.showInGameNavigation=setting end
            local before=M.cvars.showInGameNavigation
            truthy(nav.PlaceAt(0,0,12,0,1))
            for i=1,75 do
                local x,y = nav.Measure(1)
                eq(x,1083) eq(y,714)
                truthy(visual.transparentUntil>M.time and visual.transparentUntil<=M.time+0.151)
                M.Advance(1/60)
            end
            truthy(visual.calls>1 and visual.calls<25)
            local count=visual.calls
            nav.Release("done")
            M.Advance(0.16)
            eq(nav.Measure(1),nil)
            truthy(visual.transparentUntil<M.time)
            eq(visual.calls,count) eq(M.cvars.showInGameNavigation,before)
            eq(M.userPin,nil)
        end)
    end
    for _,case in ipairs({"quest","corpse","secret","wrong frame","protected","forbidden","user replacement",
            "unconfirmed","other fade","missing function","tracking unknown","blocked visual","frame itself"}) do
        native("leaves other visuals alone during "..case,function(nav,visual)
            truthy(nav.PlaceAt(0,0,12,0,1))
            if case=="quest" then C_SuperTrack.GetHighestPrioritySuperTrackingType=function() return 0 end
            elseif case=="corpse" then C_SuperTrack.GetHighestPrioritySuperTrackingType=function() return 2 end
            elseif case=="secret" then C_SuperTrack.GetHighestPrioritySuperTrackingType=function() return M.Secret() end
            elseif case=="wrong frame" then visual.navFrame={}
            elseif case=="protected" then visual.IsProtected=function() return true end
            elseif case=="forbidden" then visual.IsForbidden=function() return true end
            elseif case=="user replacement" then M.userPin=UiMapPoint.CreateFromCoordinates(1415,0.12,0.12)
            elseif case=="unconfirmed" then AoEKingDB.ownPin.confirmed=false
            elseif case=="other fade" then visual.transparentUntil=M.time+2
            elseif case=="missing function" then visual.ForceTransparentUntil=nil
            elseif case=="tracking unknown" then C_SuperTrack.IsSuperTrackingUserWaypoint=nil
            elseif case=="blocked visual" then visual.ForceTransparentUntil=function() error("unavailable") end
            elseif case=="frame itself" then
                SuperTrackedFrame=M.navFrame
                SuperTrackedFrame.navFrame=M.navFrame
                SuperTrackedFrame.ForceTransparentUntil=function() visual.calls=visual.calls+1 end
            end
            local x=nav.Measure(1)
            if case~="user replacement" then eq(x,1083) end
            eq(visual.calls,0)
        end)
    end
    for _,defer in ipairs({false,true}) do
        native("survives a loading screen with deferred restore "..tostring(defer),function(nav,visual)
            local user=UiMapPoint.CreateFromCoordinates(1415,0.43,0.58)
            M.userPin,M.superPin=user,true
            truthy(nav.PlaceAt(0,0,9,0,1))
            nav.Measure(1)
            M.worldMapShown=defer
            M.FireEvent("PLAYER_LEAVING_WORLD")
            truthy(not nav.Available())
            local before=M.navSetCount
            M.worldMapShown=false
            truthy(not nav.PlaceAt(0,0,15,0,1))
            eq(M.navSetCount,before)
            M.instance,M.instanceType=true,"party"
            M.FireEvent("PLAYER_ENTERING_WORLD")
            truthy(nav.Available()) eq(AoEKingDB.ownPin,nil)
            eq(M.userPin.position.x,user.position.x) eq(M.userPin.position.y,user.position.y)
            truthy(M.superPin)
            M.Advance(0.17)
            truthy(visual.transparentUntil<M.time)
        end)
    end
end

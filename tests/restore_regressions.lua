-- What the addon changes in the game must come back: nameplate settings, the plate's look, the pin and the quest.
return function(test, setup, M, TRUTH, current, cast, frames, eq, truthy, near)
    local PLATES = { "nameplateShowAll", "nameplateShowFriends", "nameplateShowEnemyTotems", "nameplateShowFriendlyPlayerTotems" }
    local function plates(want, note)
        for _, k in ipairs(PLATES) do eq(M.cvars[k], want, k .. " " .. note) end
    end
    local function tick() for _, f in ipairs(M.tickers) do f() end end
    test("restore: an unavailable totem slot cannot interrupt other slots or reuse a replaced cast", function()
        setup({playerBuild=true})
        local T = current().Tracker
        M.positions.player = {10,20,1}
        cast(1,8227) cast(2,8075) cast(4,8512)
        local read = GetTotemInfo
        GetTotemInfo = function(i)
            if i==1 or i==4 then error("unavailable") end
            return read(i)
        end
        T.SaveForReload()
        eq(current().db.keptTotems[4].start,M.totems[4].start)
        T.Clear()
        M.totems[4].start=M.totems[4].start+1
        GetTotemInfo = function(i)
            if i==1 then error("unavailable") end
            return read(i)
        end
        eq(T.RestoreAfterReload(),1)
        GetTotemInfo = read
        truthy(T.active[2])
        eq(T.active[1],nil)
        eq(T.active[4],nil)
    end)
    -- a new session of the game: its settings and the saved file stay, the character may be another one
    local function relog(opts)
        local kept, unitName, class, install = M.cvars, nil, nil, M.Install
        M.Install = function(...)
            install(...)
            if not opts.fresh then for k, v in pairs(kept) do M.cvars[k] = v end end
            if opts.name then UnitName = function() return opts.name end end
            if opts.class then UnitClass = function() return opts.class, opts.class end end
        end
        local ok, err = pcall(setup, { db = opts.db })
        M.Install = install
        if not ok then error(err, 0) end
    end
    local function totem(slot, id)
        M.positions.player = { 6, 2, 1 }
        cast(slot, id)
        M.positions.player = { 0, 0, 1 }
    end
    local function scene(before)
        setup()
        M.navOn = true
        current().db.ground.smooth = false
        if before then before() end
        M.zoom, M.facing = 18, 0.2
        totem(2, 8075)
        TRUTH.yaw, TRUTH.pitch, TRUTH.ht, TRUTH.dist = 0.3, math.rad(35), nil, nil
        frames(90, 60)
        eq(current().Ground._mode, "nav")
        truthy(current().Nav.state.ours)
    end
    local function allGone()
        for e = 1, 4 do
            if M.totems[e] then M.totems[e] = nil M.FireEvent("PLAYER_TOTEM_UPDATE", e) end
        end
        frames(30, 60) tick() frames(5, 60)
    end
    local function drawn()
        local n = 0
        for _, d in pairs(current().Ground._drawings) do
            for _, ln in ipairs(d.lines) do if ln:IsShown() then n = n + 1 end end
        end
        return n
    end
    local function posed(name, fn)
        test(name, function()
            local s = { TRUTH.yaw, TRUTH.pitch, TRUTH.ht, TRUTH.dist }
            local ok, err = pcall(fn)
            TRUTH.yaw, TRUTH.pitch, TRUTH.ht, TRUTH.dist = s[1], s[2], s[3], s[4]
            if not ok then error(err, 0) end
        end)
    end

    -- nameplate settings ------------------------------------------------------------------------------------
    test("restore: a second character does not take our nameplate values for the player's", function()
        setup()
        plates("1", "on")
        relog({ db = AoEKingDB, name = "Second" }) -- no clean end of the first session: the values are still ours
        current().ToggleGround()
        plates("0", "back on the second character")
    end)

    test("restore: originals kept per character by older versions are found again", function()
        local prof = { ground = { savedCVars = { nameplateShowAll = "0", nameplateShowFriends = "1",
            nameplateShowEnemyTotems = "0", nameplateShowFriendlyPlayerTotems = "0" } } }
        local bad = { ground = { savedCVars = { nameplateShowAll = "1", nameplateShowFriends = "1",
            nameplateShowEnemyTotems = "1", nameplateShowFriendlyPlayerTotems = "1" } } }
        setup()
        relog({ db = { version = 11, profiles = { ["A - R"] = prof, ["B - R"] = bad } }, name = "Second" })
        current().ToggleGround()
        eq(M.cvars.nameplateShowAll, "0") eq(M.cvars.nameplateShowFriends, "1")
        eq(M.cvars.nameplateShowEnemyTotems, "0") eq(M.cvars.nameplateShowFriendlyPlayerTotems, "0")
    end)

    test("restore: logging out gives the nameplate settings back, the next login sets them again", function()
        setup()
        M.FireEvent("PLAYER_LOGOUT")
        plates("0", "after logout")
        relog({ db = AoEKingDB })
        plates("1", "next login")
        M.FireEvent("PLAYER_LOGOUT")
        plates("0", "after the second logout")
    end)

    test("restore: a crash after a clean logout does not lose the player's nameplate settings", function()
        setup()
        M.cvars.nameplateShowFriends = "0"
        M.FireEvent("PLAYER_LOGOUT")
        local copy = current().Profile.Copy
        local file = copy(AoEKingDB) -- what the game wrote; a crash writes nothing more
        relog({ db = copy(file) })
        plates("1", "second session")
        relog({ db = copy(file) }) -- after the crash the settings are still ours
        M.FireEvent("PLAYER_LOGOUT")
        plates("0", "after the crash and a clean logout")
        M.cvars.nameplateShowFriends = "2" -- changed while the addon was away: that is the player's value now
        relog({ db = AoEKingDB })
        eq(M.cvars.nameplateShowFriends, "1")
        M.FireEvent("PLAYER_LOGOUT")
        eq(M.cvars.nameplateShowFriends, "2", "the newer choice")
    end)

    test("restore: a class without circles keeps its nameplates, unless other players' totems are on", function()
        setup()
        relog({ fresh = true, class = "MAGE" })
        plates("0", "mage")
        current().db.ground.enemies = true
        current().ApplyAll()
        plates("1", "enemy totems on")
    end)

    test("restore: off in the window, or without the nameplate option, gives the settings back after the fight", function()
        for _, field in ipairs({ "enabled", "autoPlates" }) do
            setup()
            M.combat = true
            current().db.ground[field] = false
            current().ApplyAll()
            plates("1", field .. " in combat")
            M.combat = false
            M.FireEvent("PLAYER_REGEN_ENABLED")
            plates("0", field .. " after the fight")
        end
    end)

    test("restore: a nameplate setting the player changes meanwhile stays", function()
        setup()
        M.cvars.nameplateShowAll = "0" -- was already "0" before the addon
        M.FireEvent("PLAYER_REGEN_ENABLED")
        eq(M.cvars.nameplateShowAll, "0")
        eq(M.cvars.nameplateShowFriends, "1", "the others are still needed")
        current().ToggleGround()
        plates("0", "off")
        setup()
        M.cvars.nameplateShowFriends = "2"
        M.FireEvent("PLAYER_LOGOUT")
        eq(M.cvars.nameplateShowFriends, "2", "not overwritten with an older value")
    end)

    posed("restore: areas off with a totem out show its name and bar again", function()
        scene()
        local ground = current().Ground
        local cam = ground.BaseCamera()
        cam.yaw, cam.pitch, cam.target = TRUTH.yaw, TRUTH.pitch, 1.8
        local x, y = ground.Project(cam, 6, 2, current().db.ground.plateHeight)
        local p = M.NewPlate("nameplate9", "Strength of Earth Totem", x, y, nil)
        p.GetCenter = function() error("GetCenter(): Can't measure restricted regions") end -- as the game does
        M.FireEvent("NAME_PLATE_UNIT_ADDED", "nameplate9")
        frames(10, 60)
        eq(p.UnitFrame._alpha, 0, "hidden while the circle is on")
        current().db.ground.enabled = false
        current().ApplyAll()
        eq(p.UnitFrame._alpha, 1, "the game gives this frame to another unit later")
        eq(drawn(), 0)
    end)

    -- pin and quest -----------------------------------------------------------------------------------------
    local function removed() -- what the map does when the pin is clicked (Blizzard_SharedMapDataProviders)
        C_Map.ClearUserWaypoint()
        C_SuperTrack.SetSuperTrackedUserWaypoint(false)
    end

    posed("restore: our pin removed from the map: circles come back with the next totem", function()
        scene(function() M.superQuest = 777 end)
        truthy(drawn() > 0)
        removed()
        frames(60, 60)
        eq(M.userPin, nil, "not put back over the click")
        totem(1, 8190)
        frames(90, 60)
        eq(current().Ground._mode, "nav")
        truthy(drawn() > 0, "circles again in the same fight")
        allGone()
        eq(M.userPin, nil) eq(M.superQuest, 777)
        eq(AoEKingDB.ownPin, nil)
    end)

    posed("restore: our pin removed from the map: the player's own pin and quest still come back", function()
        local mine = UiMapPoint.CreateFromCoordinates(1415, 0.31, 0.72)
        scene(function() M.userPin, M.superQuest = mine, 777 end)
        removed()
        frames(30, 60)
        allGone()
        eq(M.userPin, mine) eq(M.superQuest, 777) eq(M.superPin, false)
    end)

    posed("restore: a pin placed after ours was removed wins, also after the next totem", function()
        scene(function() M.superQuest = 777 end)
        removed()
        frames(10, 60)
        totem(1, 8190)
        local new = UiMapPoint.CreateFromCoordinates(1415, 0.9, 0.1)
        C_Map.SetUserWaypoint(new)
        C_SuperTrack.SetSuperTrackedUserWaypoint(false)
        frames(90, 60)
        eq(M.userPin, new)
        allGone()
        eq(M.userPin, new)
        eq(M.superQuest, 777, "a hand-placed pin is not followed: the quest is again")
    end)

    posed("restore: a pin the player was not following comes back not followed", function()
        for _, followed in ipairs({ false, true }) do
            local mine = UiMapPoint.CreateFromCoordinates(1415, 0.31, 0.72)
            scene(function() M.userPin, M.superPin = mine, followed end)
            eq(M.superPin, true)
            allGone()
            eq(M.userPin, mine)
            eq(M.superPin, followed)
        end
    end)

    posed("recorder: a failing recording stops, the circles stay", function()
        scene()
        local ns = current()
        if not ns.RecorderModule.Active() then ns.RecorderModule.Start("60", true) end
        local calls, sample = 0, ns.RecorderModule.Sample
        ns.RecorderModule.Sample = function() calls = calls + 1 error("recording failed") end
        frames(30, 60)
        ns.RecorderModule.Sample = sample
        eq(calls, 1)
        truthy(drawn() > 0)
        eq(#ns.log, 1, "logged once")
    end)
end

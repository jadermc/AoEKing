-- Areas that are not totems (a Paladin's Consecration): where they stand, when they leave, what the game must not add.
return function(test, setup, M, TRUTH, current, cast, frames, eq, truthy, near)
    local CONS, SLOT = 26573, 5
    local function as(class, opts)
        local install = M.Install
        M.Install = function(...)
            install(...)
            UnitClass = function(u) if u == "player" then return class, class end end
        end
        local ok, err = pcall(setup, opts)
        M.Install = install
        if not ok then error(err, 0) end
        M.positions.player, M.facing = { 0, 0, 1 }, 0
        return current().Tracker
    end
    local function done(id) M.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "g1", id) end
    local function clean() eq(#current().log, 0, table.concat(current().log, " | ")) end

    test("Consecration: at your feet, 8 yd, leaves after 8 s by itself", function()
        local T = as("PALADIN")
        M.positions.player = { 40, -12, 1 }
        for _ = 1, 60 do M.Advance(1 / 60) T.PlayerPosition() end
        done(CONS)
        local reg = T.active[SLOT]
        truthy(reg and reg.area, "registered")
        eq(reg.n, 40) eq(reg.w, -12) eq(reg.radius, 8)
        near(reg.expires - M.time, 8, 1e-6)
        M.Advance(7.9) M.Update(AoEKingGround, 0.05) truthy(T.active[SLOT], "still there")
        M.Advance(0.2) M.Update(AoEKingGround, 0.05) eq(T.active[SLOT], nil, "gone")
        for _, id in ipairs({ 20116, 20922, 20923, 20924 }) do
            done(id)
            eq(T.active[SLOT].spell, id) eq(T.active[SLOT].radius, 8)
        end
        clean()
    end)

    test("Consecration: cast on the run it is where the server had you, like the totems", function()
        local T = as("PALADIN")
        for _ = 1, 180 do
            M.Advance(1 / 60)
            M.positions.player = { M.positions.player[1] + 7 / 60, 0, 1 }
            T.PlayerPosition()
        end
        done(CONS)
        near(T.active[SLOT].n, M.positions.player[1] - 7 * T.CAST_BACK, 0.02)
        eq(T.active[SLOT].w, 0)
        -- with the moment the key was pressed, that moment counts
        local function go(seconds, speed)
            for _ = 1, math.floor(seconds * 60 + 0.5) do
                M.Advance(1 / 60)
                M.positions.player = { M.positions.player[1] + speed / 60, 0, 1 }
                T.PlayerPosition()
            end
        end
        local function sent() M.FireEvent("UNIT_SPELLCAST_SENT", "player", "", "g1", CONS) end
        go(2, 7)
        local at = M.positions.player[1]
        sent() go(0.1, 7) done(CONS)
        near(T.active[SLOT].n, at - 7 * T.STALE, 0.02, "on the run")
        go(1, 7) go(0.1, 0)
        at = M.positions.player[1]
        sent() go(0.1, 0) done(CONS)
        near(T.active[SLOT].n, at, 1e-6, "stopped just before")
    end)

    test("Paladin: the game's nameplate settings are left alone", function()
        as("PALADIN")
        local G, ground = current().Ground, current().db.ground
        eq(G.WantsPlates(), false)
        ground.others = true eq(G.WantsPlates(), true, "other players' totems need them") ground.others = false
        as("SHAMAN") eq(current().Ground.WantsPlates(), true)
    end)

    test("Consecration: drawn on the ground with the marker's camera; no party count; the pin leaves with it", function()
        local yaw, pitch, ht, dist = TRUTH.yaw, TRUTH.pitch, TRUTH.ht, TRUTH.dist
        local ok, err = pcall(function()
            as("PALADIN")
            M.navOn = true
            current().db.ground.smooth = false
            M.zoom, M.facing = 18, 0.2
            TRUTH.yaw, TRUTH.pitch, TRUTH.ht, TRUTH.dist = 0.3, math.rad(35), nil, nil
            M.group = { { unit = "party1", name = "Friend", classToken = "WARRIOR" } }
            M.positions.party1 = { 5, 2, 1 }
            M.positions.player = { 6, 2, 1 }
            done(CONS)
            M.positions.player = { 0, 0, 1 }
            frames(90, 60)
            local G = current().Ground
            eq(G._mode, "nav") truthy(current().Nav.state.ours, "marker placed")
            local d = G._drawings["e" .. SLOT]
            truthy(d and d.icon:IsShown(), "drawn")
            eq(d.txt, "7", "only the time left: no party count for an area that hurts enemies")
            local x, y = G.Project(G._lastBase, 6, 2, 0)
            near(d.cx, x, 1.5) near(d.cy, y, 1.5)
            frames(8 * 60, 60)
            eq(d.icon:IsShown(), false, "gone after its time")
            frames(120, 60)
            truthy(not current().Nav.state.ours, "pin given back")
            clean()
        end)
        TRUTH.yaw, TRUTH.pitch, TRUTH.ht, TRUTH.dist = yaw, pitch, ht, dist
        if not ok then error(err, 0) end
    end)

    test("Consecration: an empty totem slot does not take it away before its time", function()
        local T = as("PALADIN")
        done(CONS)
        M.Advance(3) T.Sweep()
        truthy(T.active[SLOT], "after 3 s")
        M.Advance(5.1) T.Sweep()
        eq(T.active[SLOT], nil, "after 8 s")
        clean()
    end)

    test("Paladin: a totem slot the game fills with the area does not become a totem", function()
        local T = as("PALADIN")
        done(CONS)
        M.totems[1] = { name = "Consecration", start = M.time, duration = 8 }
        M.FireEvent("PLAYER_TOTEM_UPDATE", 1)
        eq(T.active[1], nil) truthy(T.active[SLOT])
        M.combat = true
        M.FireEvent("PLAYER_TOTEM_UPDATE", 1)
        eq(T.active[1], nil)
        clean()
    end)

    test("Consecration: after a /reload it comes back only for the seconds it still has", function()
        local T = as("PALADIN")
        M.positions.player = { 3, 4, 1 }
        done(CONS)
        local ends = T.active[SLOT].expires
        T.SaveForReload()
        T.Clear()
        M.Advance(3)
        eq(T.RestoreAfterReload(), 1)
        near(T.active[SLOT].expires, ends, 1e-6) eq(T.active[SLOT].n, 3) truthy(T.active[SLOT].area)
        T.SaveForReload()
        T.Clear()
        M.Advance(6)
        eq(T.RestoreAfterReload(), 0) eq(T.active[SLOT], nil)
        clean()
    end)

    test("Consecration: in an instance, after a map change and in combat nothing breaks", function()
        local T = as("PALADIN")
        M.instance = true
        done(CONS)
        eq(T.active[SLOT].n, nil)
        M.Update(AoEKingGround, 0.05)
        M.instance = false
        M.Advance(9) T.Sweep() eq(T.active[SLOT], nil)
        M.combat = true
        done(CONS) truthy(T.active[SLOT].n)
        M.FireEvent("PLAYER_REGEN_ENABLED")
        M.positions.player = { 0, 0, 2 }
        M.Advance(0.1)
        T.OnMapChanged() eq(T.active[SLOT], nil)
        clean()
    end)

    test("areas: Shaman slots do not change; classes with only group notices have no ground area", function()
        local T = as("SHAMAN")
        eq(T.OwnAreas(), nil)
        cast(2, 8075)
        truthy(T.active[2] and not T.active[2].area) eq(T.active[SLOT], nil)
        truthy(current().Ground.HasCircles())
        as("PALADIN") truthy(current().Ground.HasCircles(), "paladin open")
        as("WARRIOR") eq(current().Ground.HasCircles(), false)
    end)

    test("Paladin tab: switch, color, test area and the texts in every language", function()
        local T = as("PALADIN")
        SlashCmdList.AOEKING("config")
        local C, ns = current().Config, current()
        C._nav.paladin:Click()
        eq(C.currentTab, "paladin")
        local ui = C._areaPages.PALADIN
        truthy(ui.master:IsShown() and ui.swatches.consecration, "page")
        C._updateStatus() eq(ui.status._text, "Waiting for your spells")
        eq(C._testBtn.caption._text, "Show test area")
        C._testBtn:Click()
        truthy(T.active[SLOT] and T.active[SLOT].test, "test area") eq(T.active[2], nil)
        C._testBtn:Click() eq(T.active[SLOT], nil)
        ns.db.areaColors.consecration = { 1, 0, 0, 1 }
        done(CONS) eq(T.ColorOf(T.active[SLOT].key, SLOT)[2], 0, "own color")
        C._nav.shaman:Click() eq(C._testBtn.caption._text, "Show test totems")
        ui.master:Click() eq(ns.db.ground.enabled, false)
        C._updateStatus() eq(ui.status._text, "Off") eq(C._status._text, "Off")
        for loc, t in pairs(ns.LOCALES) do
            for _, k in ipairs({ "AREA_CIRCLE", "AREA_HINT", "STATUS_WAITING_AREA", "STATUS_AREA", "STATUS_HIDDEN_AREA",
                "SHOW_TEST_AREA", "TEST_AREA_ON", "TEST_AREA_OFF" }) do
                truthy(rawget(t, k), loc .. " " .. k)
            end
        end
        clean()
    end)
end

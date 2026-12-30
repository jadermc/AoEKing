-- When was the key of a cast pressed (Keys.lua)? Forever says UNIT_SPELLCAST_SENT only together with the server's
-- answer, 0.33 to 0.43 s after the key (recording of 2026-12-29): a totem cast on the run stood too far on.
return function(test, setup, M, current, eq, truthy, near)
    local EARTH, MAGMA, CALL, BOLT = 8075, 8190, 437009, 12345
    local RUN, DT, TRIP = 7, 1 / 60, 0.313 + 0.06

    local function go(seconds, speed)
        for _ = 1, math.floor(seconds / DT + 0.5) do
            M.Advance(DT)
            local p = M.positions.player
            M.positions.player = { p[1] + (speed or RUN) * DT, p[2], p[3] }
            current().Tracker.PlayerPosition()
        end
    end
    local function begin(home, world, class)
        local install = M.Install
        M.Install = function(...)
            install(...)
            if class then UnitClass = function() return class, class end end
        end
        local ok, err = pcall(setup, { spawn = true })
        M.Install = install
        if not ok then error(err, 0) end
        if home then GetNetStats = function() return 0, 0, home, world end else GetNetStats = nil end
        M.positions.player, M.facing = { 0, 0, 1 }, 0
        return current().Tracker, current().Keys
    end
    -- a key of the action bar
    local function press(id, kind, sub)
        M.actions[1] = { kind or "spell", id, sub }
        UseAction(1, nil, "LeftButton", true)
    end
    -- like Forever: both events in one picture
    local function answer(id, guid)
        M.FireEvent("UNIT_SPELLCAST_SENT", "player", "", guid or "g1", id)
        M.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", guid or "g1", id)
    end
    local function from(T, element, facing)
        local reg = T.active[element]
        truthy(reg, "registered")
        local dn, dw = T.SpawnPoint(element, 0, 0, facing or 0)
        return reg.n - dn, reg.w - dw
    end
    local function here() return M.positions.player[1] end
    local function noError() eq(#current().log, 0, table.concat(current().log, " | ")) end
    local function keyTest(name, fn)
        test("key: " .. name, function()
            local ok, err = pcall(fn)
            GetNetStats = nil
            if not ok then error(err, 0) end
        end)
    end

    keyTest("\"sent\" with the answer: a totem cast on the run counts from the key", function()
        local T = begin(153, 313)
        go(3.1)
        local at = here()
        press(EARTH) go(0.37) answer(EARTH)
        local n, w = from(T, 2)
        near(n, at - RUN * 0.2, RUN * 0.35, "the server's place at the key, not after it")
        truthy(n <= at + 1e-6, "never past the key") near(w, 0, 1e-6)
        noError()
    end)

    keyTest("the same place as if the game said \"sent\" at the key", function()
        for _, start in ipairs({ 2, 2.13, 2.27, 2.4, 2.49 }) do
            local places = {}
            for i = 1, 2 do
                local T = begin(153, 313)
                go(1, 0) go(start)
                if i == 1 then M.FireEvent("UNIT_SPELLCAST_SENT", "player", "", "g1", EARTH) else press(EARTH) end
                go(0.37)
                if i == 1 then M.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "g1", EARTH) else answer(EARTH) end
                places[i] = from(T, 2)
            end
            near(places[2], places[1], 1e-6, "run of " .. start)
        end
    end)

    keyTest("no key heard: counted back by the time an answer takes", function()
        for _, start in ipairs({ 2, 2.2, 2.35 }) do
            local T = begin(153, 313)
            go(1, 0) go(start)
            local at = here()
            press(EARTH) go(0.383) answer(EARTH)
            local heard = from(T, 2)
            T = begin(153, 313)
            go(1, 0) go(start) go(0.383) answer(EARTH)
            local n = from(T, 2)
            truthy(n < at + 0.3, "not at the answer")
            near(n, heard, 1.5, "run of " .. start) -- right after a beat, 0.01 s more or less is half of one
        end
    end)

    keyTest("standing: at you, with a key or without, whatever the latency", function()
        for _, net in ipairs({ false, { 153, 313 }, { 20, 25 }, { 900, 1200 } }) do
            for _, keyed in ipairs({ true, false }) do
                local T = begin(net and net[1], net and net[2])
                go(2) go(2, 0)
                local at = here()
                if keyed then press(EARTH) end
                go(0.37, 0) answer(EARTH)
                near(from(T, 2), at, 1e-6)
                noError()
            end
        end
    end)

    keyTest("standing at the key, off before the answer: where you stood", function()
        local T = begin(153, 313)
        go(2) go(1.5, 0)
        local at = here()
        press(EARTH) go(0.05, 0) go(0.32) answer(EARTH)
        near(from(T, 2), at, 1e-6)
    end)

    keyTest("running at the key, standing before the answer: still on the way", function()
        local T = begin(153, 313)
        go(1, 0) go(2.3)
        local at = here()
        press(EARTH) go(0.2) go(0.17, 0) answer(EARTH)
        local n = from(T, 2)
        truthy(n <= at + 1e-6 and n > at - RUN * 0.55, "n=" .. n .. " key=" .. at)
    end)

    keyTest("the facing of the key", function()
        local T = begin(153, 313)
        go(1, 0)
        M.facing = 0.4 go(0.1, 0)
        press(EARTH)
        for i = 1, 22 do M.facing = 0.4 + i * 0.05 go(DT, 0) end
        answer(EARTH)
        local n, w = from(T, 2, 0.4)
        near(n, 0, 1e-6) near(w, 0, 1e-6)
    end)

    keyTest("pressed again and again: the press the answer belongs to", function()
        local T = begin(153, 313)
        go(1, 0) go(2.05)
        press(EARTH)
        local first = { current().Tracker.PlayerPosition() }
        go(0.12) press(EARTH) go(0.12) press(EARTH) go(0.13) answer(EARTH)
        local n = from(T, 2)
        truthy(n <= first[1] + 1e-6, "not a later press")
        -- the presses that did nothing do not count for the next cast of the same totem
        go(1.6) go(2, 0)
        local at = here()
        answer(EARTH, "g2")
        near(from(T, 2), at, 1e-6)
    end)

    keyTest("pressed during the cooldown of the cast before: taken when it ends", function()
        local T, K = begin(153, 313)
        go(1, 0) go(2)
        press(BOLT) go(0.37) answer(BOLT)
        go(0.35)
        local pressed = here()
        press(EARTH)
        go(0.65 + 0.38) -- the cooldown of 1.5 s ends 0.4 s after the press and the answer takes its time
        local at = here() - RUN * TRIP
        answer(EARTH, "g2")
        local n = from(T, 2)
        truthy(n > pressed + 0.5, "not at the press: " .. n .. " / " .. pressed)
        near(n, at - RUN * 0.25, RUN * 0.3)
        truthy(K.Trip() < TRIP + 1e-6, "a press that waited teaches nothing about the answer's time")
    end)

    keyTest("macros: named by the game, by their index, or not at all", function()
        for _, how in ipairs({ "sub", "index", "unknown", "secret" }) do
            local T = begin(153, 313)
            go(1, 0) go(2.3)
            local at = here()
            M.macros[7] = how == "index" and EARTH or nil
            if how == "sub" then press(EARTH, "macro", "spell")
            elseif how == "secret" then press(M.Secret(), M.Secret(), M.Secret())
            else press(7, "macro", "") end
            go(0.37) answer(EARTH)
            truthy(from(T, 2) <= at + 1e-6, how)
            noError()
        end
    end)

    keyTest("another spell's key, an item's, an empty slot: not this totem's", function()
        local T, K = begin(153, 313)
        go(1, 0) go(2)
        press(MAGMA) press(4390, "item") UseAction(9)
        go(0.37)
        local _, back, held = K.Heard(EARTH, GetTime(), 0, true)
        near(back, TRIP, 1e-6) eq(held, false)
        eq((K.Heard(EARTH, GetTime(), 0, true)), nil)
        truthy((K.Heard(MAGMA, GetTime(), 0, true)), "that one was heard")
    end)

    keyTest("the slot event first: the press is still there for the cast event", function()
        local T = begin(153, 313)
        go(1, 0) go(2.3)
        press(EARTH)
        local at = here()
        go(0.37)
        M.totems[2] = { name = "Strength of Earth Totem", start = M.time, duration = 120, icon = 1, id = EARTH }
        M.FireEvent("PLAYER_TOTEM_UPDATE", 2)
        answer(EARTH)
        truthy(from(T, 2) <= at + 1e-6)
        -- in combat the slot says nothing: the cast event puts it right
        T = begin(153, 313)
        go(1, 0) go(2.3)
        M.combat = true
        press(EARTH)
        at = here()
        go(0.37)
        M.totems[2] = { name = "Strength of Earth Totem", start = M.time, duration = 120, icon = 1, id = EARTH }
        M.FireEvent("PLAYER_TOTEM_UPDATE", 2)
        answer(EARTH)
        eq(T.active[2].spell, EARTH)
        truthy(from(T, 2) <= at + 1e-6)
        M.combat = false
        noError()
    end)

    keyTest("Totemic Call and an area on the ground count from the key too", function()
        local T = begin(153, 313)
        go(1, 0)
        answer(EARTH) go(0.5, 0) go(2.3)
        local at = here()
        press(CALL) go(0.37) answer(CALL, "g2")
        truthy(from(T, 2) <= at + 1e-6 and from(T, 2) > at - RUN * 0.55, "call")
        T = begin(153, 313, "PALADIN")
        go(1, 0) go(2.3)
        at = here()
        press(20924) go(0.37) answer(20924)
        local reg = T.active[current().AREAS[20924].slot]
        truthy(reg and reg.n <= at + 1e-6 and reg.n > at - RUN * 0.55, "consecration")
    end)

    keyTest("the answer's time is learned from clean casts, within limits", function()
        local T, K = begin(153, 313)
        go(1, 0)
        for i = 1, 12 do
            press(EARTH) go(0.4, 0) answer(EARTH, "g" .. i) go(2, 0)
        end
        near(K.Trip(), 0.4, 0.01)
        for i = 1, 12 do
            press(EARTH) go(0.9, 0) answer(EARTH, "h" .. i) go(2, 0)
        end
        near(K.Trip(), 0.4, 0.01, "far off: something else held it")
        truthy(T.active[2])
    end)

    keyTest("no latency known: the key alone is enough", function()
        local T = begin()
        go(1, 0) go(2.3)
        local at = here()
        press(EARTH) go(0.37) answer(EARTH)
        truthy(from(T, 2) <= at + 1e-6)
        GetNetStats = function() return M.Secret(), M.Secret(), M.Secret(), M.Secret() end
        go(2.2)
        at = here()
        press(EARTH) go(0.37) answer(EARTH, "g2")
        truthy(from(T, 2) <= at + 1e-6)
        noError()
    end)

    keyTest("what it listens to stays as it was, and a missing function is no error", function()
        local heard = 0
        setup()
        UseAction, CastSpellByName, CastSpellByID, CastSpell = function() heard = heard + 1 return 5 end, nil, nil, nil
        local ns = current()
        ns.Keys.listening = nil
        ns.Keys.Listen()
        M.actions[3] = { "spell", EARTH }
        UseAction(3)
        eq(heard, 1)
        noError()
    end)
end

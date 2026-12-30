-- Beta17: Totemic Call, asking before a restore, login in separate steps, what the addon keeps about enemies.
return function(test, setup, M, current, cast, eq, truthy, near)
    local CALL = 437009
    local MAGMA, EARTH = 8190, 8075

    local function slotEvent(slot) M.FireEvent("PLAYER_TOTEM_UPDATE", slot) end
    local function call() M.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "call", CALL) end
    local function printed(text)
        for _, line in ipairs(M.printed) do if line:find(text, 1, true) then return true end end
        return false
    end
    local function plate(unit, name, guid)
        M.plates[unit], M.names[unit], M.guids[unit] = true, name, guid
        M.FireEvent("NAME_PLATE_UNIT_ADDED", unit)
    end
    local function unplate(unit)
        M.FireEvent("NAME_PLATE_UNIT_REMOVED", unit)
        M.plates[unit], M.names[unit], M.guids[unit] = nil, nil, nil
    end

    -- Magma and Strength of Earth cast at 0,0; ten seconds later the player is 25 yd north of them
    local function scene(callName, opts)
        setup(opts or { spawn = true })
        M.spells[CALL] = { name = callName, icon = 3, desc = "Relocates your active totems to your location." }
        cast(1, MAGMA) slotEvent(1)
        cast(2, EARTH) slotEvent(2)
        M.Advance(10)
        M.positions.player = { 25, 0, 1 }
        M.facing = 0.7
        return current().Tracker
    end
    local function moved(T, before, note)
        for element, was in pairs(before) do
            local reg = T.active[element]
            truthy(reg, note .. ": still there")
            local n, w = T.SpawnPoint(element, 25, 0, 0.7)
            near(reg.n, n, 1e-6, note .. ": north") near(reg.w, w, 1e-6, note .. ": west")
            for _, k in ipairs({ "key", "name", "spell", "radius", "expires", "created" }) do
                eq(reg[k], was[k], note .. ": same " .. k)
            end
        end
        eq(T.active[3], nil, note .. ": nothing new") eq(T.active[4], nil, note .. ": nothing new")
        eq(#current().log, 0, table.concat(current().log, " | "))
    end
    local function copy(T)
        local out = {}
        for e, r in pairs(T.active) do out[e] = {} for k, v in pairs(r) do out[e][k] = v end end
        truthy(out[1] and out[2], "two totems")
        return out
    end

    for _, name in ipairs({ "Totemic Call", "Chamado Tot\195\170mico" }) do
        for _, combat in ipairs({ false, true }) do
            for _, order in ipairs({ "cast only", "cast first", "slots first", "emptied, slots first", "cast, emptied, filled" }) do
                local title = name .. ", " .. (combat and "combat" or "no combat") .. ", " .. order
                test("Totemic Call moves the circles: " .. title, function()
                    local T = scene(name)
                    local before = copy(T)
                    M.combat = combat
                    local function empty()
                        local kept = { M.totems[1], M.totems[2] }
                        for s = 1, 2 do M.totems[s] = nil slotEvent(s) end
                        for s = 1, 2 do M.totems[s] = kept[s] end
                    end
                    if order == "cast only" then call()
                    elseif order == "cast first" then call() slotEvent(1) slotEvent(2)
                    elseif order == "slots first" then slotEvent(1) slotEvent(2) M.Advance(0.05) call()
                    elseif order == "emptied, slots first" then empty() slotEvent(1) slotEvent(2) M.Advance(0.05) call()
                    else call() empty() M.Advance(0.05) slotEvent(1) slotEvent(2) end
                    moved(T, before, title)
                    M.Advance(3)
                    T.Sweep()
                    moved(T, before, title .. ", 3 s later")
                end)
            end
        end
    end

    test("Totemic Call: a totem cast afterwards is a new one, and one that ended does not come back", function()
        local T = scene("Totemic Call")
        call()
        M.Advance(2)
        M.positions.player = { 60, 0, 1 }
        cast(1, MAGMA) slotEvent(1)
        eq(T.active[1].moved, nil)
        near(T.active[1].n, (T.SpawnPoint(1, 60, 0, 0.7)), 1e-6)
        M.totems[2] = nil slotEvent(2)
        eq(T.active[2], nil, "gone")
        M.Advance(5)
        call()
        eq(T.active[2], nil, "still gone")
        truthy(T.active[1].moved)
    end)

    test("Totemic Call: with no totem up nothing is drawn, and it is never taken for a totem", function()
        setup()
        M.spells[CALL] = { name = "Totemic Call", icon = 3 }
        local T = current().Tracker
        eq(T.IsTotem(CALL), false)
        call()
        eq(next(T.active), nil)
        -- a totem from another source right after it is not mistaken for the call
        M.totems[3] = { name = "Healing Stream Totem", start = M.time, duration = 60, icon = 1, id = 5394 }
        slotEvent(3)
        eq(T.active[3].spell, 5394)
    end)

    test("Totemic Call in a dungeon (no position) keeps name and size", function()
        local T = scene("Totemic Call")
        local radius, name = T.active[1].radius, T.active[1].name
        M.instance, M.combat = true, true
        call() slotEvent(1) slotEvent(2)
        eq(T.active[1].radius, radius) eq(T.active[1].name, name)
        eq(#current().log, 0, table.concat(current().log, " | "))
    end)

    test("Totemic Call: the totem's nameplate stays mine, with the same creature or a new one", function()
        local T = scene("Totemic Call")
        local G = current().Ground
        plate("nameplate1", "Magma Totem", "Creature-old")
        M.owners.nameplate1 = true
        eq(G.Identify("nameplate1").kind, "mine")
        eq(T.active[1].guid, "Creature-old")
        call()
        eq(G.Identify("nameplate1").kind, "mine", "same creature")
        -- the game made a new creature: the old plate goes, one with another GUID comes
        unplate("nameplate1")
        M.owners.nameplate1 = nil
        M.Advance(0.3)
        plate("nameplate2", "Magma Totem", "Creature-new")
        eq(G.Identify("nameplate2").kind, "mine", "new creature")
        eq(T.active[1].guid, "Creature-new")
        -- another Shaman's Magma Totem that shows up while mine is on the screen is not mine
        plate("nameplate3", "Magma Totem", "Creature-other")
        eq(G.Identify("nameplate3").kind, "other")
        eq(T.active[1].guid, "Creature-new")
    end)

    test("Totemic Call: no radius is measured from a place we did not see", function()
        local T = scene("Totemic Call")
        local ns = current()
        call()
        M.Advance(5)
        ns.RadiusCheck.Reset()
        M.auras = { { name = "Magma", expirationTime = M.time + 60 } }
        ns.RadiusCheck.Update(25, 0, T.active[1].map)
        eq(next(ns.RadiusCheck._state), nil)
    end)

    test("restore asks first: the button and /aoe reset need a second request", function()
        setup()
        local ns = current()
        ns.db.ground.fill = 0.77
        ns.Config.Open("shaman")
        local b = ns.Config._restoreBtn
        b:Click()
        eq(ns.db.ground.fill, 0.77, "one click changes nothing")
        eq(b.caption._text, ns.L.RESTORE_CONFIRM)
        M.Advance(9)
        M.Update(AoEKingConfig, 0.6)
        eq(b.caption._text, ns.L.RESTORE_DEFAULTS, "the question goes away")
        b:Click()
        eq(ns.db.ground.fill, 0.77, "a late click asks again")
        b:Click()
        truthy(ns.db.ground.fill ~= 0.77, "restored")
        eq(b.caption._text, ns.L.RESTORE_DEFAULTS)
        ns.db.ground.fill = 0.77
        M.printed = {}
        SlashCmdList.AOEKING("reset")
        eq(ns.db.ground.fill, 0.77)
        truthy(printed("/aoe reset"), "the chat says how to confirm")
        SlashCmdList.AOEKING("reset")
        truthy(ns.db.ground.fill ~= 0.77)
        eq(#ns.log, 0, table.concat(ns.log, " | "))
    end)

    test("the first notice ends with the next step", function()
        setup()
        M.FireEvent("PLAYER_ENTERING_WORLD")
        M.printed = {}
        current().Config._notice.accept:Click()
        truthy(printed(current().L.CLASS.SHAMAN), "names the Shaman tab")
        truthy(not printed(current().L.SHOW_TEST), "no prompt to use a test button")
    end)

    test("new texts exist in the six languages", function()
        setup()
        for code, t in pairs(current().LOCALES) do
            for _, k in ipairs({ "RESTORE_CONFIRM", "RESET_CONFIRM", "FIRST_STEP",
                "NOTICE_DONT_SHOW", "WINDOW_SCALE", "SECTION_DIAGNOSTICS", "SHOW_DEV_TOOLS", "REC_CLEARED",
                "COPY_DIAG", "DIAG_HINT", "DIAG_TITLE", "DIAG_HOW" }) do
                truthy(type(rawget(t, k)) == "string", code .. " " .. k)
            end
            truthy(t.RESET_CONFIRM:format(8):find("/aoe reset", 1, true), code)
            local step = t.FIRST_STEP:format("TABX")
            truthy(step:find("TABX", 1, true) and not step:find(t.SHOW_TEST, 1, true), code)
        end
    end)

    test("login: a step that fails does not take the circles away", function()
        local load = M.Load
        M.Load = function(...)
            local ns = load(...)
            ns.Radar.Create = function() error("radar broke") end
            ns.MinimapButton.Init = function() error("minimap broke") end
            return ns
        end
        local ok, err = pcall(setup)
        M.Load = load
        truthy(ok, err)
        local ns = current()
        eq(#ns.log, 2, table.concat(ns.log, " | "))
        truthy(AoEKingGround, "the drawing exists")
        cast(1, MAGMA) slotEvent(1)
        truthy(ns.Tracker.active[1], "totems are followed")
    end)

    test("recording after login is off until the player asks", function()
        setup()
        eq(current().db.ground.autoRecord, false)
        current().RecorderModule.AutoStart()
        eq(current().RecorderModule.Active(), false)
    end)

    test("cleansing warning: other players are never kept, and the list has a limit", function()
        setup()
        local A = current().Advisor
        M.enemies.target, M.plates.target = true, true
        local function hit(name)
            M.names.target = name
            M.auras = { { name = "Poison", dispelName = "Poison" } } A.Evaluate()
            M.auras = {} A.Evaluate()
        end
        local isPlayer = UnitIsPlayer
        UnitIsPlayer = function() return true end
        hit("Some Rogue")
        UnitIsPlayer = function() return M.Secret(false) end
        hit("Unknown One")
        UnitIsPlayer = isPlayer
        eq(next(AoEKingDB.threats or {}), nil)
        hit("Often") hit("Often")
        for i = 1, A.MAX_THREATS + 20 do hit("Enemy " .. i) end
        local n = 0
        for _ in pairs(AoEKingDB.threats) do n = n + 1 end
        eq(n, A.MAX_THREATS)
        eq(AoEKingDB.threats["Often"].poison, 2, "the most seen stays")
        truthy(AoEKingDB.threats["Enemy " .. (A.MAX_THREATS + 20)], "the newest is kept")
    end)
end

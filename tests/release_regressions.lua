-- Release 1.0 readiness regressions: dynamic Spell-ID radii (R2/R3), disclaimer "Don't show again" (R4),
-- FIRST_STEP clarity (R6), auto-record off & privacy & v12 migration (R8), accurate pin solver for free/always,
-- full-size resizable/saved window & hidden dev tools, DLSS 5 text, startup resilience & OnUpdate circuit breaker.
return function(test, setup, M, current, cast, eq, truthy, near)
    local function printed(text)
        for _, line in ipairs(M.printed) do if line:find(text, 1, true) then return true end end
        return false
    end

    -- R2: ptBR swapped placeholders & dynamic Spell-ID radius for all classes/skills
    test("release R2: ptBR swapped Strength of Earth & Grace of Air read real radius dynamically", function()
        setup()
        local ns = current()
        local parse = ns.Geo.RadiusFromText
        -- Real WoW Forever 1.60.1 ptBR swapped tooltips across all 8 ranks
        local swapped = {
            { 8075,  "Evoca um Totem da Força da Terra com 5 pontos de vida aos pés do lançador. O totem aumenta em 30 a Força dos integrantes do grupo ou do raide em um raio de 7 m. Dura 5 min.", 30 },
            { 8160,  "Evoca um Totem da Força da Terra com 5 pontos de vida aos pés do lançador. O totem aumenta em 30 a Força dos integrantes do grupo ou do raide em um raio de 14 m. Dura 5 min.", 30 },
            { 8161,  "Evoca um Totem da Força da Terra com 5 pontos de vida aos pés do lançador. O totem aumenta em 30 a Força dos integrantes do grupo ou do raide em um raio de 25 m. Dura 5 min.", 30 },
            { 10442, "Evoca um Totem da Força da Terra com 5 pontos de vida aos pés do lançador. O totem aumenta em 30 a Força dos integrantes do grupo ou do raide em um raio de 42 m. Dura 5 min.", 30 },
            { 25361, "Evoca um Totem da Força da Terra com 5 pontos de vida aos pés do lançador. O totem aumenta em 30 a Força dos integrantes do grupo ou do raide em um raio de 53 m. Dura 5 min.", 30 },
            { 8835,  "Evoca um Totem da Graça do Ar com 5 pontos de vida aos pés do lançador. O totem aumenta em 30 a Agilidade dos integrantes do grupo ou do raide em um raio de 49 m. Dura 5 min.", 30 },
            { 10627, "Evoca um Totem da Graça do Ar com 5 pontos de vida aos pés do lançador. O totem aumenta em 30 a Agilidade dos integrantes do grupo ou do raide em um raio de 77 m. Dura 5 min.", 30 },
            { 25359, "Evoca um Totem da Graça do Ar com 5 pontos de vida aos pés do lançador. O totem aumenta em 30 a Agilidade dos integrantes do grupo ou do raide em um raio de 89 m. Dura 5 min.", 30 },
            -- Enhancing Totems (+15%): stat 7->8.05 or 53->61; first number stays the live radius
            { 8075,  "aumentando em 30 a Força dos integrantes do grupo em um raio de 8.05 m.", 30 },
            { 25361, "aumenta em 30 a Força dos integrantes do grupo em um raio de 61 m.", 30 },
            -- Future Blizzard range update (e.g. buffed to 40 yd while still swapped)
            { 25361, "aumenta em 40 a Força dos integrantes do grupo em um raio de 53 m.", 40 },
            -- Future Blizzard swap fix (stat=53 first, radius=35 after "em um raio de")
            { 25361, "aumenta em 53 a Força dos integrantes do grupo em um raio de 35 m.", 35 },
            -- Spell ID nil fallback stays safe for non-swapped text
            { nil,   "em um raio de 20 m.", 20 },
        }
        for i, row in ipairs(swapped) do
            eq(parse(row[2], row[1]), row[3], "case " .. i)
        end
    end)

    test("release R2: SpellRadius works dynamically for any class/skill by Spell ID and tracks Blizzard updates", function()
        setup()
        local T = current().Tracker
        local FROST_TRAP, CONSECRATION = 13809, 26573
        M.spells[FROST_TRAP] = { name = "Frost Trap", desc = "Places a frost trap that creates an ice slick affecting enemies within 10 yards." }
        M.spells[CONSECRATION] = { name = "Consecration", desc = "Consagra o solo abaixo do Paladino em um raio de 8 m." }
        eq(T.SpellRadius(FROST_TRAP), 10)
        eq(T.SpellRadius(CONSECRATION), 8)
        -- Blizzard patches Frost Trap from 10 yd -> 14 yd and Consecration from 8 m -> 12 m
        M.spells[FROST_TRAP].desc = "Places a frost trap that creates an ice slick affecting enemies within 14 yards."
        M.spells[CONSECRATION].desc = "Consagra o solo abaixo do Paladino em um raio de 12 m."
        M.FireEvent("SPELLS_CHANGED")
        eq(T.SpellRadius(FROST_TRAP), 14, "auto-updated Frost Trap")
        eq(T.SpellRadius(CONSECRATION), 12, "auto-updated Consecration")
        -- TotemByName also pulls dynamic tooltip radius instead of a stale static table
        M.spells[8160].desc = "Increases the Strength of party members within 38 yards."
        M.FireEvent("SPELLS_CHANGED")
        local byName = T.TotemByName("Strength of Earth Totem")
        truthy(byName and byName.radius == 38, "TotemByName uses dynamic Spell-ID radius")
        -- Unknown totem spells recognized in Spanish and Russian
        M.spells[999101] = { name = "Tótem de prueba" }
        M.spells[999102] = { name = "Тотем проверки" }
        truthy(T.IsTotem(999101), "Spanish Tótem recognized")
        truthy(T.IsTotem(999102), "Russian Тотем recognized")
    end)

    -- R3: Forever fallback table values
    test("release R3: Forever fallback radii, Searing durations, and Mana Tide R4 are accurate", function()
        setup()
        local ns = current()
        for _, id in ipairs({ 8075, 8160, 8071, 8835, 15107, 10595, 8184, 8181, 25908, 5394, 5675, 8166, 8170 }) do
            local d = ns.TOTEMS[id]
            truthy(d, "missing totem " .. id)
            eq(d.radius, 30, "Forever 30 yd fallback for " .. id)
            eq(d.dur, 300, "Forever 300 s fallback for " .. id)
        end
        local searing = { [3599] = 30, [6363] = 35, [6364] = 40, [6365] = 45, [10437] = 50, [10438] = 55 }
        for id, dur in pairs(searing) do
            eq(ns.TOTEMS[id].dur, dur, "Searing duration " .. id)
        end
        local mt4 = ns.TOTEMS[1325256]
        truthy(mt4 and mt4.key == "manatide" and mt4.element == 3 and mt4.radius == 30 and mt4.dur == 12, "Mana Tide R4")
    end)

    -- R4: Disclaimer mentions dungeons/raids/BGs and only stops appearing when checkbox is checked
    test("release R4: disclaimer mentions dungeons/raids/BGs and requires 'Don't show again' checkbox", function()
        setup()
        local ns = current()
        -- All 6 locales mention dungeon/raid/BG limits in NOTICE_LIMITS
        local markers = {
            enUS = "dungeons", ptBR = "masmorras", deDE = "Dungeons",
            esES = "mazmorras", frFR = "donjons", ruRU = "подземельях",
        }
        for code, word in pairs(markers) do
            truthy(ns.LOCALES[code].NOTICE_LIMITS:find(word, 1, true), code .. " mentions " .. word)
        end
        M.FireEvent("PLAYER_ENTERING_WORLD")
        local n1 = ns.Config._notice
        truthy(n1 and n1:IsShown() and n1.dontShow and not n1.dontShow.checked)
        -- Unchecked OK hides for current session only
        n1.accept:Click()
        truthy(not n1:IsShown() and not AoEKingDB.noticeAccepted)
        M.FireEvent("ZONE_CHANGED_NEW_AREA")
        truthy(not n1:IsShown(), "stays dismissed during the same session")
        -- Next session shows it again
        local db = AoEKingDB
        setup({ db = db })
        M.FireEvent("PLAYER_ENTERING_WORLD")
        local n2 = current().Config._notice
        truthy(n2 and n2:IsShown())
        -- Checking "Don't show again" suppresses future sessions
        n2.dontShow:Click()
        truthy(n2.dontShow.checked)
        n2.accept:Click()
        truthy(not n2:IsShown() and db.noticeAccepted == true)
        setup({ db = db })
        M.FireEvent("PLAYER_ENTERING_WORLD")
        eq(current().Config._notice, nil)
    end)

    -- R8: Auto-record off, v12 migration, 7-day cleanup, /aoe record clear, no player names/GUIDs logged
    test("release R8: v12 migration disables autoRecord, cleans auto diag, expires >7d, /aoe record clear, no player names", function()
        local nowEpoch = (time or os.time)()
        local oldDB = {
            version = 11,
            diag = { auto = true, stamp = nowEpoch, samples = { { t = 1 } } },
            profiles = {
                ["Muumuu - Nightslayer"] = {
                    ground = { autoRecord = true, navAnchor = "always" },
                },
            },
        }
        setup({ db = oldDB })
        local ns = current()
        eq(AoEKingDB.version, 13)
        eq(ns.db.ground.autoRecord, false, "autoRecord disabled by v12")
        eq(ns.db.ground.navAnchor, "fixed", "always migrated to fixed by v12")
        eq(AoEKingDB.diag, nil, "old auto-recording deleted by v12")

        -- Recent manual recording survives v12 and Cleanup; >7d recording expires on login
        local manualDB = {
            version = 11,
            diag = { auto = false, stamp = nowEpoch - 3600, samples = { { t = 1 } } },
            profiles = { ["Muumuu - Nightslayer"] = { ground = { autoRecord = false } } },
        }
        setup({ db = manualDB })
        truthy(AoEKingDB.diag and #AoEKingDB.diag.samples == 1, "recent manual diag kept")

        local staleDB = {
            version = 12,
            diag = { auto = false, stamp = nowEpoch - (8 * 86400), samples = { { t = 1 } } },
            profiles = { ["Muumuu - Nightslayer"] = { ground = {} } },
        }
        setup({ db = staleDB })
        eq(AoEKingDB.diag, nil, "recording older than 7 days auto-expired on login")

        -- /aoe record clear stops recording and deletes saved diag
        SlashCmdList.AOEKING("record 30")
        truthy(current().RecorderModule.Active() and AoEKingDB.diag)
        M.printed = {}
        SlashCmdList.AOEKING("record clear")
        eq(current().RecorderModule.Active(), false)
        eq(AoEKingDB.diag, nil)
        truthy(printed(current().L.REC_CLEARED), "confirms clear")

        -- Ground.Identify never logs non-totem player names or GUIDs
        SlashCmdList.AOEKING("record 30")
        M.plates.nameplate1, M.names.nameplate1, M.guids.nameplate1 = true, "SecretPlayerName", "Player-1234-ABCD"
        eq(current().Ground.Identify("nameplate1"), nil)
        local events = AoEKingDB.diag.events or {}
        for _, ev in ipairs(events) do
            for _, v in ipairs(ev) do
                truthy(tostring(v) ~= "SecretPlayerName" and tostring(v) ~= "Player-1234-ABCD", "no player PII in diag")
            end
        end
        -- Totem plate IS still recorded when recording
        cast(1, 8190)
        M.plates.nameplate2, M.names.nameplate2, M.guids.nameplate2 = true, "Magma Totem", "Creature-0-1-1-1-2523-1"
        M.owners.nameplate2 = true
        truthy(current().Ground.Identify("nameplate2"))
        local foundTotem = false
        for _, ev in ipairs(AoEKingDB.diag.events or {}) do
            if ev[2] == "plate" and ev[7] == "mine" then foundTotem = true end
        end
        truthy(foundTotem, "own totem plate still logged when recording")
    end)

    -- Pin solver: "free" and "always" both use accurate Camera.lua solver; "free" yields to player pin
    test("release pin solver: 'free' and 'always' use Camera.lua; 'free' respects player pin", function()
        setup()
        local ns = current()
        M.navOn = true
        M.positions.player = { 0, 0, 1 }
        cast(1, 8190)

        -- "free" uses camera solver and places pin when free
        ns.db.ground.navAnchor = "free"
        M.Update(AoEKingGround, 0.05)
        eq(ns.Ground._solver, "camera", "'free' uses Camera.lua")

        -- "free" yields when player already has a pin
        ns.Nav.Release()
        M.userPin = { uiMapID = 1415, position = { x = 0.25, y = 0.75 } }
        M.superPin = true
        M.Advance(0.2)
        M.Update(AoEKingGround, 0.05)
        eq(M.userPin.position.x, 0.25, "player waypoint untouched in 'free'")
        eq(ns.Nav.Reason(), "userWaypoint")

        -- Even forced "always" routes to Camera.lua (not legacy Track.lua)
        M.userPin, M.superPin = nil, false
        ns.db.ground.navAnchor = "always"
        M.Advance(0.2)
        M.Update(AoEKingGround, 0.05)
        eq(ns.Ground._solver, "camera", "'always' uses Camera.lua")

        -- UI has only 3 choices (no "always")
        ns.Config.Open("shaman")
        eq(#ns.Config._navAnchor.buttons, 3)
        eq(ns.Config._navAnchor.buttons[1].value, "fixed")
        eq(ns.Config._navAnchor.buttons[2].value, "free")
        eq(ns.Config._navAnchor.buttons[3].value, "off")
    end)

    -- Window: full size (1048x736), scale selector, saved position, dev tools hidden by default, DLSS 5
    test("release window: full size 1048x736, scale, saved position, hidden dev tools, DLSS 5", function()
        setup()
        local ns = current()
        ns.Config.Open("shaman")
        local C = ns.Config
        eq(AoEKingConfig:GetWidth(), 1048)
        eq(AoEKingConfig:GetHeight(), 736)
        eq(C._pages.welcome.art:GetWidth(), 736)
        near(AoEKingConfig:GetScale(), 1.0, 1e-6)
        eq(ns.db.ground.showDevTools, false)
        truthy(C._devBox and not C._devBox:IsShown(), "dev tools hidden by default")
        C._showDevTools:Click()
        eq(ns.db.ground.showDevTools, true)
        truthy(C._devBox:IsShown(), "dev tools shown when toggled")
        C._showDevTools:Click()
        eq(ns.db.ground.showDevTools, false)
        truthy(not C._devBox:IsShown(), "dev tools hidden again")

        -- Window scale selector applies and persists
        truthy(C._windowScale and #C._windowScale.buttons == 4)
        C._windowScale.buttons[2]:Click() -- 0.85
        near(AoEKingDB.windowScale, 0.85, 1e-6)
        near(AoEKingConfig:GetScale(), 0.85, 1e-6)

        -- Dragging saves window position and restores it next session
        AoEKingConfig:ClearAllPoints()
        AoEKingConfig:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", 210, 640)
        AoEKingConfig._scripts.OnDragStop(AoEKingConfig)
        local pos = AoEKingDB.windowPos
        truthy(pos and pos.point == "TOPLEFT" and pos.relPoint == "BOTTOMLEFT" and pos.x == 210 and pos.y == 640)

        local db = AoEKingDB
        setup({ db = db })
        current().Config.Open("welcome")
        local restored = AoEKingConfig._points[1]
        eq(restored[1], "TOPLEFT") eq(restored[3], "BOTTOMLEFT") eq(restored[4], 210) eq(restored[5], 640)
        near(AoEKingConfig:GetScale(), 0.85, 1e-6)

        -- Q4/Q5: DLSS 5 in all 6 locales, preserved jokes/phrases
        for code, t in pairs(current().LOCALES) do
            truthy(t.CINEMA_HINT:find("DLSS 5", 1, true), code .. " has DLSS 5")
            truthy(not t.CINEMA_HINT:find("DLLS 5", 1, true), code .. " has no DLLS 5")
        end
        eq(current().LOCALES.ptBR.CINEMA_BUTTON, "NÃO CLIQUE AQUI (expedimental)")
        eq(current().LOCALES.ptBR.WELCOME_TEXT, "Bem vindos viajantes, junte-se a minha fogueira")
    end)

    -- Startup resilience, error burst throttling, and OnUpdate circuit breaker
    test("release resilience: Safe throttles burst errors, SafeRegisterEvent isolates failures, OnUpdate circuit breaker pauses & recovers", function()
        setup()
        local ns = current()
        -- Burst throttling in ns.Safe: 10 identical errors log 3 + 1 "(throttled)" marker within 10 s
        ns.log = {}
        ns.lastStacks = {}
        for _ = 1, 10 do
            ns.Safe("burstTest", function() error("boom") end)
        end
        eq(#ns.log, 4, "3 logged + 1 throttled marker per 10s window")
        truthy(ns.log[1]:find("[v" .. ns.version .. " burstTest]", 1, true), "version and context included")
        truthy(ns.log[4]:find("(throttled)", 1, true), "4th line marks throttling")
        eq(#ns.lastStacks, 3, "stacks capped at burst limit")
        M.Advance(11)
        ns.Safe("burstTest", function() error("boom") end)
        eq(#ns.log, 5, "logs again after 10s window expires")

        -- SafeRegisterEvent isolates an unsupported event without breaking others
        local ef = ns.EventFrame
        local origReg = ef.RegisterEvent
        local okEvents = {}
        ef.RegisterEvent = function(self, ev)
            if ev == "BAD_EVENT" then error("unknown event") end
            okEvents[ev] = true
            return origReg(self, ev)
        end
        eq(ns.SafeRegisterEvent("BAD_EVENT"), false)
        eq(ns.SafeRegisterEvent("PLAYER_LOGIN"), true)
        truthy(okEvents.PLAYER_LOGIN)
        ef.RegisterEvent = origReg

        -- Ground OnUpdate circuit breaker pauses after MAX_CONSEC_ERRORS and resets on G.Apply()
        local G = ns.Ground
        local origUpdate = G.Update
        local attempts = 0
        G.Update = function()
            attempts = attempts + 1
            error("update exploded")
        end
        M.positions.player = { 0, 0, 1 }
        cast(1, 8190)
        for _ = 1, 12 do
            M.Advance(0.1)
            M.Update(AoEKingGround, 0.1)
        end
        eq(G._paused, true, "paused after consecutive OnUpdate errors")
        eq(attempts, G.MAX_CONSEC_ERRORS, "stopped calling failing Update after threshold")
        -- Recover cleanly when Apply() is called
        G.Update = origUpdate
        G.Apply()
        eq(G._paused, false)
        eq(G._consecErrors, 0)
        M.Advance(0.1)
        M.Update(AoEKingGround, 0.1)
        eq(G._paused, false, "runs cleanly after recovery")
    end)

    -- R9: Copy diagnostic button & popup, strict zero-PII guarantee, geterrorhandler forwarding, version log reset
    test("release R9: Copy diagnostic report has version/errors/settings, zero PII, forwards to geterrorhandler, clears old version logs", function()
        local oldDB = {
            version = 12,
            lastVersion = "0.5.0-beta17",
            log = { "20/12 12:00:00 [v0.5.0-beta17 old] stale error from old version" },
            profiles = { ["Muumuu - Nightslayer"] = { ground = { enabled = true } } },
        }
        setup({ db = oldDB })
        local ns = current()
        eq(#ns.log, 0, "stale error log cleared on version change")
        eq(AoEKingDB.lastVersion, ns.version, "lastVersion updated")

        -- Forward unique errors once to geterrorhandler (BugSack compatible), throttled on bursts
        local forwarded = {}
        local origGetErr = _G.geterrorhandler
        _G.geterrorhandler = function()
            return function(msg) forwarded[#forwarded + 1] = msg end
        end
        for _ = 1, 5 do
            ns.Safe("diagTest", function() error("bad target Player-1234-ABCD99") end)
        end
        _G.geterrorhandler = origGetErr
        eq(#forwarded, 1, "geterrorhandler called once per unique error")
        truthy(forwarded[1]:find("v" .. ns.version, 1, true), "forwarded message carries version")

        -- Same version preserves current log on reload
        local sameDB = AoEKingDB
        setup({ db = sameDB })
        ns = current()
        truthy(#ns.log > 0, "same-version error log preserved across reload")

        -- Put sensitive character position, player plates, and totem active
        M.positions.player = { 1234.56, -7890.12, 1 }
        M.plates.nameplate1, M.names.nameplate1, M.guids.nameplate1 = true, "OtherHeroName", "Player-9999-BEEF"
        cast(1, 8190)

        -- Button is visible even when developer tools are hidden
        ns.Config.Open("shaman")
        truthy(ns.Config._devBox and not ns.Config._devBox:IsShown(), "dev tools hidden")
        truthy(ns.Config._copyDiagBtn and ns.Config._copyDiagBtn:IsShown(), "Copy diagnostic visible without dev tools")

        ns.Config._copyDiagBtn:Click()
        local pop = ns.Config._diagPopup
        truthy(pop and pop:IsShown(), "diagnostic popup opened")
        local txt = pop.box.edit:GetText()
        truthy(txt:find("addon=" .. ns.version, 1, true), "contains addon version")
        truthy(txt:find("class=SHAMAN", 1, true), "contains class token")
        truthy(txt:find("locale=", 1, true) and txt:find("language=", 1, true), "contains locale/language")
        truthy(txt:find("ground:", 1, true) and txt:find("cvars:", 1, true), "contains settings and cvars")
        truthy(txt:find("diagTest", 1, true), "contains error log entry")
        truthy(txt:find("<player-guid>", 1, true), "scrubbed player GUID from error")

        -- Zero PII: no character name, no realm, no other player names, no player GUIDs, no coordinates
        for _, forbidden in ipairs({ "Muumuu", "Nightslayer", "OtherHeroName", "Player-1234-ABCD99", "Player-9999-BEEF", "1234.56", "7890.12" }) do
            truthy(not txt:find(forbidden, 1, true), "must not leak PII: " .. forbidden)
        end

        pop.close:Click()
        truthy(not pop:IsShown(), "popup closes")

        -- /aoe diag opens the popup directly
        SlashCmdList.AOEKING("diag")
        truthy(pop:IsShown(), "/aoe diag opens popup")
        pop.close:Click()
    end)

    -- 1.0.0 release polish: clean non-beta titles across all 6 locales, /aoe diag in help, and one-time instance chat notice
    test("release 1.0.0: no beta labels in Shaman/Advisor titles, /aoe diag in help, and one-time instance notice", function()
        setup()
        local ns = current()
        for code, t in pairs(ns.LOCALES) do
            local s = (t.SHAMAN_CIRCLE or ""):lower()
            local a = (t.ADVISOR_TITLE or ""):lower()
            truthy(not s:find("beta", 1, true) and not s:find("bêta", 1, true) and not s:find("бета", 1, true), code .. " SHAMAN_CIRCLE has no beta")
            truthy(not a:find("beta", 1, true) and not a:find("bêta", 1, true) and not a:find("бета", 1, true), code .. " ADVISOR_TITLE has no beta")
            local hasDiag = false
            for _, line in ipairs(t.HELP or {}) do
                if line:find("/aoe diag", 1, true) then hasDiag = true break end
            end
            truthy(hasDiag, code .. " HELP lists /aoe diag")
        end

        -- Entering an instance notifies once (no spam across frames), then resets back in the open world
        M.positions.player = { 0, 0, 1 }
        M.instance, M.instanceType = false, nil
        M.Update(AoEKingGround, 0.05)
        M.printed = {}

        M.instance, M.instanceType = true, "party"
        M.positions.player = nil
        M.Update(AoEKingGround, 0.05)
        M.Update(AoEKingGround, 0.05)
        M.Update(AoEKingGround, 0.05)
        local hits = 0
        for _, line in ipairs(M.printed) do
            if line:find(ns.L.NO_POSITION_SHORT, 1, true) then hits = hits + 1 end
        end
        eq(hits, 1, "instance notice shown once, never spammed")

        -- Returning to open world resets the one-time guard for the next instance entry
        M.instance, M.instanceType = false, nil
        M.positions.player = { 0, 0, 1 }
        M.Update(AoEKingGround, 0.05)
        M.printed = {}
        M.instance, M.instanceType = true, "raid"
        M.positions.player = nil
        M.Update(AoEKingGround, 0.05)
        hits = 0
        for _, line in ipairs(M.printed) do
            if line:find(ns.L.NO_POSITION_SHORT, 1, true) then hits = hits + 1 end
        end
        eq(hits, 1, "instance notice shown again on a new instance entry")

        -- Non-open class with others/enemies off stays silent in instances
        M.instance, M.instanceType = false, nil
        M.positions.player = { 0, 0, 1 }
        M.Update(AoEKingGround, 0.05)
        local origClass = _G.UnitClass
        _G.UnitClass = function() return "Warrior", "WARRIOR", 1 end
        M.printed = {}
        M.instance, M.instanceType = true, "party"
        M.positions.player = nil
        M.Update(AoEKingGround, 0.05)
        _G.UnitClass = origClass
        hits = 0
        for _, line in ipairs(M.printed) do
            if line:find(ns.L.NO_POSITION_SHORT, 1, true) then hits = hits + 1 end
        end
        eq(hits, 0, "coming-soon class does not receive Shaman circle instance notice")
    end)
end

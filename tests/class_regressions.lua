-- Integration tests for the new class pages, personal ground effects and opt-in diagnostics.
return function(test, setup, M, truth, cast, frames, eq, check, near)
    local function scenario(title, class, fn)
        test("classes: " .. title, function()
            local old, install = {}, M.Install
            local keys = { "SpellIsTargeting", "IsPlayerSpell", "GetShapeshiftForm", "GetShapeshiftFormInfo", "GetMacroBody",
                "UnitChannelInfo", "UnitCastingInfo", "UnitPosition", "GetPlayerFacing", "GetCursorPosition",
                "UnitClass", "UnitExists", "UnitIsConnected", "UnitIsDeadOrGhost", "GetNetStats", "IsResting" }
            for _, k in ipairs(keys) do old[k] = _G[k] end
            local y, p, h, d = truth.yaw, truth.pitch, truth.ht, truth.dist
            local mounted = M.mounted
            M.mounted = false
            M.Install = function(...)
                install(...)
                local other = UnitClass
                UnitClass = function(u)
                    if u == "player" then return class, class end
                    return other(u)
                end
                C_AddOns.GetAddOnMetadata = function() return "1.1.1-beta4" end
            end
            local ok, err = pcall(function()
                local ns = setup()
                M.Install = install
                truth.yaw, truth.pitch, truth.ht, truth.dist = 0.3, math.rad(35), nil, nil
                M.zoom, M.facing = 18, 0.2
                ns.db.ground.smooth = false
                fn(ns, ns.Tracker, ns.Ground)
                eq(#ns.log, 0, table.concat(ns.log, " | "))
            end)
            M.Install, M.instance, M.instanceType, M.mounted = install, false, nil, mounted
            truth.yaw, truth.pitch, truth.ht, truth.dist = y, p, h, d
            for _, k in ipairs(keys) do _G[k] = old[k] end
            if not ok then error(err, 0) end
        end)
    end
    local function done(id) M.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "g1", id) end

    scenario("one primary per class, extras opt in, buttons and movable notice", "HUNTER", function(ns)
        local C = ns.Config
        C.Open("hunter")
        for _, class in ipairs(C.CLASS_OPEN) do
            local count = ns.db.helps["reach" .. class] and 1 or 0
            for _, d in ipairs(ns.Tracker.AreasFor(class) or {}) do
                local ui = C._areaPages[class]
                check(ui.switches[d.key] and ui.swatches[d.key], d.key)
                if ns.Tracker.Shown(d) then count = count + 1 end
            end
            if class ~= "SHAMAN" then eq(count, class == "MISC" and 0 or 1, class) end
        end
        local page = C._areaPages.HUNTER
        page.ready:Click() page.petFar:Click() page.reachHUNTER:Click()
        check(ns.db.helps.ready and ns.db.helps.petFar and ns.db.helps.reachHUNTER)
        page.move:Click()
        check(ns.Notice.unlocked and ns.Notice._frame():IsShown())
        check(ns.Notice._frame() ~= C._notice, "two separate notices")
        page.move:Click()
        check(not ns.Notice.unlocked and not ns.Notice._frame():IsShown())
        C._areaPages.MISC.switches.thrown:Click()
        eq(ns.db.areas.thrown, true)
        local text = ns.Profile.Export()
        ns.Profile.Restore()
        eq(ns.db.areas.thrown, false)
        check(ns.Profile.Import(text)) eq(ns.db.areas.thrown, true)
    end)

    scenario("trap families, duration after trigger, single-target marks", "HUNTER", function(ns, T)
        ns.Config.Open("hunter")
        local switches = ns.Config._areaPages.HUNTER.switches
        local fire, ice = ns.AREAS[13813].slot, ns.AREAS[13809].slot
        done(13813) done(13809)
        eq(T.active[fire].radius, 10) eq(T.active[ice], nil)
        near(T.active[fire].expires, M.time + 60)
        switches.frosttrap:Click() done(13809)
        check(T.active[fire] and T.active[ice])
        M.Advance(4) M.FireEvent("SPELL_UPDATE_COOLDOWN", 13810)
        near(T.active[ice].expires, M.time + 30)
        done(13812) near(T.active[fire].expires, M.time + 20)
        M.Advance(5) done(13812) near(T.active[fire].expires, M.time + 15)
        switches.freezingtrap:Click() done(1499) eq(T.active[ice].radius, 0)
        done(13810) check(T.active[ice], "late other effect")
        done(3355) eq(T.active[ice], nil)
        switches.immolationtrap:Click() done(13795) eq(T.active[fire].radius, 0)
        done(13797) eq(T.active[fire], nil)
    end)

    scenario("trap placement cooldown, rank changes and duplicate signals", "HUNTER", function(ns, T)
        local slot = ns.AREAS[13813].slot
        local function cooldown(id) M.FireEvent("SPELL_UPDATE_COOLDOWN", id) end
        ns.RecorderModule.Start("60")
        cooldown(13813) done(13813) cooldown(13813)
        local reg = T.active[slot]
        eq(T.TrapPhase(reg), ns.L.TRAP_WAIT)
        near(reg.expires, M.time + 60)
        M.Advance(3)
        cooldown(M.Secret()) cooldown(14316) done(14314)
        eq(reg.wentOff, nil)
        cooldown(13813)
        eq(T.TrapPhase(reg), ns.L.TRAP_WAIT)
        near(reg.expires, M.time + 57)
        M.Advance(5)
        cooldown(13813) done(13812) done(1334727)
        eq(T.TrapPhase(reg), ns.L.TRAP_ACTIVE)
        near(reg.expires, M.time + 20)
        done(14317)
        local nextTrap = T.active[slot]
        done(1334727)
        eq(nextTrap.wentOff, nil, "earlier rank cannot trigger the replacement")
        done(1334709)
        eq(T.TrapPhase(nextTrap), ns.L.TRAP_ACTIVE)
        near(nextTrap.expires, M.time + 20)
        local recorded, triggered = 0, 0
        for _, e in ipairs(AoEKingDB.diag.events) do
            if e[2] == "trapCD" then recorded = recorded + 1 end
            if e[2] == "trap" then triggered = triggered + 1 end
        end
        eq(recorded, 5) eq(triggered, 2)
    end)

    scenario("placement cooldown never consumes a single-target trap or starts Frost", "HUNTER", function(ns, T)
        for _, id in ipairs({1499, 13795, 13809}) do
            local d = ns.AREAS[id]
            ns.db.areas[d.key] = true
            done(id)
            local r = T.active[d.slot]
            M.Advance(4)
            M.FireEvent("SPELL_UPDATE_COOLDOWN", id)
            eq(T.active[d.slot], r)
            check(T.WaitingTrap(r))
            near(r.expires, M.time + 56)
        end
    end)

    scenario("waiting trap changes from dashed to continuous on ground and radar without camera motion", "HUNTER", function(ns, T, G)
        M.navOn = true
        ns.db.enabled = true
        local slot = ns.AREAS[13813].slot
        M.positions.player = { 12, 0, 1 }
        done(13813)
        M.positions.player = { 0, 0, 1 }
        frames(90, 60)
        local function verify(waiting)
            frames(3, 60)
            ns.Radar.Update()
            local d, a = G._drawings["e" .. slot], ns.Radar._areas[slot]
            eq(d.waiting, waiting)
            check(a.outline:IsShown())
            check(a.outline._texture:find(waiting and "ring%-wait$" or "ring$"))
            local shown = 0
            for k, line in ipairs(d.lines) do
                if line:IsShown() then
                    if waiting then eq(math.ceil(line._k.hi) % 2, 1) end
                    shown = shown + 1
                    near(line._color[4], 0.60)
                end
            end
            check(shown > 0)
            return shown
        end
        local count = verify(true)
        M.FireEvent("SPELL_UPDATE_COOLDOWN", 13813)
        eq(verify(true), count)
        done(13812)
        check(verify(false) > count)
        local expires = T.active[slot].expires
        M.Advance(4) done(1334727)
        eq(T.active[slot].expires, expires)
    end)

    scenario("a natural timeout or expired trap never starts the active timer", "HUNTER", function(ns, T)
        done(13813)
        local slot = ns.AREAS[13813].slot
        M.Advance(59.8) M.FireEvent("SPELL_UPDATE_COOLDOWN", 13813)
        eq(T.active[slot].wentOff, nil)
        M.Advance(0.3) done(13812) T.Expire()
        eq(T.active[slot], nil)
    end)

    scenario("Priest page exposes only usable skills and never fakes a totem", "PRIEST", function(ns, T)
        ns.Config.Open("priest")
        eq(ns.Config._areaPages.PRIEST.switches.lightwell, nil)
        eq(ns.Config._testBtn:IsShown(), false)
        eq(T.ToggleTest(), false)
        eq(next(T.active), nil)
        IsPlayerSpell = function(id) return id == 724 end
        check(T.AreasFor("PRIEST"))
    end)

    scenario("radar skips unreadable group positions and keeps the area", "SHAMAN", function(ns, T)
        ns.db.enabled, ns.db.group = true, true
        M.group = { { unit = "party1" }, { unit = "party2" }, { unit = "party3" } }
        local orig = UnitPosition
        UnitPosition = function(u)
            if u == "party1" then error("restricted") end
            if u == "party2" then return 10, nil, 0, 1 end
            if u == "party3" then return 5, 3, 0, M.Secret() end
            return orig(u)
        end
        T.Register(2, 8075, 4, 3, 1)
        ns.Radar.ApplyConfig()
        ns.Radar.Update()
        check(ns.Radar._areas[2].outline:IsShown())
        eq(#ns.Radar._points, 0)
    end)

    scenario("Warrior gets a group page with no fake totem preview", "WARRIOR", function(ns, T, G)
        ns.Config.FirstRun()
        ns.Config._notice.accept:Click()
        ns.Config.Open("warrior")
        eq(ns.Config._testBtn:IsShown(), false)
        eq(G.HasCircles(), false)
        check(ns.Config._areaPages.WARRIOR.reachWARRIOR)
        M.group = { { unit = "party1", classToken = "WARRIOR" }, { unit = "party2" } }
        M.names.party1, M.names.party2 = "Friend", "Hidden"
        M.positions.party1 = { 24, 2, 1 }
        done(6673) ns.Reach.Tick()
        local line = ns.Notice.Text("reachbattleshout")
        check(line and line:find("1/2") and line:find("Friend") and not line:find("Hidden"), line)
        M.positions.party1 = { 10, 2, 1 }
        ns.Reach.Tick() eq(ns.Notice.Text("reachbattleshout"), line)
    end)

    for _, case in ipairs({ { "PALADIN", "STATUS_HIDDEN_AREA" }, { "SHAMAN", "NO_ANCHOR" } }) do
        local class, text = case[1], case[2]
        scenario("without a camera the chat speaks of your areas, of totems only to a Shaman: " .. class, class, function(ns, T)
            ns.db.ground.navAnchor = "off"
            if class == "SHAMAN" then cast(2, 8075) else done(26573) end
            check(next(T.active), "an area is up")
            M.printed = {}
            frames(270, 60)
            local said = {}
            for _, line in ipairs(M.printed) do
                for _, key in ipairs({ "STATUS_HIDDEN_AREA", "NO_ANCHOR" }) do
                    if line:find(ns.L[key], 1, true) then said[#said + 1] = key end
                end
            end
            eq(table.concat(said, " "), text)
        end)
    end

    scenario("Paladin aura has an outline only, off by default", "PALADIN", function(ns, T, G)
        M.navOn = true
        GetShapeshiftForm = function() return 1 end
        GetShapeshiftFormInfo = function() return 0, true, true, 465 end
        eq(ns.Reach.Rings(0, 0, 1), nil)
        ns.Config.Open("paladin")
        ns.Config._areaPages.PALADIN.auraRing:Click()
        eq(ns.Reach.Rings(0, 0, 1)[1].radius, 30)
        frames(90, 60)
        local drawing = G._drawings.aura
        check(drawing, "aura drawn")
        eq(drawing.fillTexture, nil)
        local visible = false
        for _, line in ipairs(drawing.lines) do if line:IsShown() then visible = true end end
        check(visible, "outline")
        ns.Config._areaPages.PALADIN.auraRing:Click()
        frames(2, 60)
        for _, line in ipairs(drawing.lines) do eq(line:IsShown(), false) end
    end)

    scenario("Shaman names, optional Fire Nova and cast reception in diary", "SHAMAN", function(ns, T, G)
        M.navOn = true
        GetNetStats = function() return 0, 0, 153, 313 end
        M.group = { { unit = "party1", classToken = "WARRIOR" } }
        M.names.party1, M.positions.party1 = "Friend", { 50, 0, 1 }
        ns.RecorderModule.Start("60")
        frames(16, 60)
        M.actions[1] = { "spell", 8075 }
        M.FireEvent("GLOBAL_MOUSE_DOWN", "LeftButton")
        UseAction(1)
        frames(22, 60)
        M.FireEvent("UNIT_SPELLCAST_SENT", "player", "", "cast", 8075)
        cast(2, 8075)
        eq(AoEKingDB.casts[1].how, "key")
        local event
        for _, e in ipairs(AoEKingDB.diag.events) do if e[2] == "cast" then event = e end end
        check(event and event[15]:find("mouseDown") and event[15]:find("key"))
        frames(90, 60)
        local d = G._drawings.e2
        check(d and d.names and d.names._text:find("Friend") and d.txt:find("1/2"), "names and count")
        IsPlayerSpell = function(id) return id == 408341 end
        cast(1, 8190)
        eq(ns.Reach.Rings(0, 0, 1), nil)
        ns.db.helps.fireNova = true
        local ring = ns.Reach.Rings(0, 0, 1)[1]
        eq(ring.n, T.active[1].n) eq(ring.radius, 10) check(not ring.you)
    end)

    scenario("totem party count and names agree on nearby living members of this party", "SHAMAN", function(ns, T, G)
        M.navOn, M.raid = true, true
        M.group = { { unit = "party1" }, { unit = "party2" }, { unit = "party3" }, { unit = "party4" },
            { unit = "raid6" } }
        M.names.party1, M.positions.party1 = "Inside", { 5, 0, 1 }
        M.names.party2, M.positions.party2 = "Outside", { 35, 0, 1 }
        M.names.party3, M.positions.party3 = "Dead", { 35, 0, 1 }
        M.names.party4, M.positions.party4 = "Far", { 130, 0, 1 }
        M.names.raid6, M.positions.raid6 = "Other", { 35, 0, 1 }
        UnitIsDeadOrGhost = function(u) return u == "party3" end
        UnitIsConnected = function(u) return true end
        cast(2, 8075)
        frames(90, 60)
        local d = G._drawings.e2
        check(d.txt:find("2/3"), d.txt)
        check(d.names._text:find("Outside") and not d.names._text:find("Dead") and not d.names._text:find("Far"))
        M.positions.party4 = { 28, 0, 1 }
        UnitIsConnected = function(u) return u ~= "party4" end
        ns.db.helps.groupNames = false
        frames(18, 60)
        check(d.txt:find("2/3"), d.txt)
        eq(d.names:IsShown(), false)
        ns.db.helps.groupNames = true
        M.positions.party2 = { 12, 0, 1 }
        frames(18, 60)
        check(d.txt:find("3/3"), d.txt)
        eq(d.names:IsShown(), false)
    end)

    scenario("totem party skips a restricted ally without losing the circle", "SHAMAN", function(ns, T, G)
        M.navOn = true
        M.group = { { unit = "party1" }, { unit = "party2" }, { unit = "party3" }, { unit = "party4" } }
        M.names.party1, M.positions.party1 = "Outside", { 32, 0, 1 }
        M.positions.party2 = { M.Secret(), M.Secret(), 1 }
        M.positions.party3 = { 8, 0, 2 }
        local pos = UnitPosition
        UnitPosition = function(u)
            if u == "party4" then error("unavailable") end
            return pos(u)
        end
        cast(2, 8075)
        frames(90, 60)
        local d = G._drawings.e2
        check(d and d.icon:IsShown() and d.txt:find("1/2") and d.names._text:find("Outside"), "ally unavailable")
        M.positions.party1 = nil
        frames(18, 60)
        check(d.icon:IsShown() and not d.txt:find("/") and not d.names:IsShown())
    end)

    scenario("totem party shares reads across totems and drops old names on roster change", "SHAMAN", function(ns, T, G)
        M.navOn = true
        M.group = { { unit = "party1" } }
        M.names.party1, M.positions.party1 = "Outside", { 52, 0, 1 }
        cast(2, 8075)
        cast(3, 5394)
        frames(90, 60)
        local a, b = G._drawings.e2, G._drawings.e3
        check(a.txt:find("1/2") and b.txt:find("1/2"))
        check(a.names._text:find("Outside") and (not b.names or not b.names:IsShown()))
        local pos, reads = UnitPosition, 0
        UnitPosition = function(u)
            if u == "party1" then reads = reads + 1 end
            return pos(u)
        end
        M.names.party1 = "Replacement"
        M.FireEvent("GROUP_ROSTER_UPDATE")
        frames(4, 60)
        eq(reads, 1)
        check(a.names._text:find("Replacement") and not a.names._text:find("Outside"))
        ns.db.ground.counter = false
        frames(12, 60)
        eq(reads, 1)
        check(not a.names:IsShown() and not a.txt:find("/"))
    end)

    scenario("pet warning requires sustained distance and clears promptly", "HUNTER", function(ns)
        local exists = UnitExists
        UnitExists = function(u) return u == "pet" or exists(u) end
        M.positions.pet = { 50, 0, 1 }
        ns.db.helps.petFar = true
        ns.Ready.Tick() eq(ns.Notice.Text("pet"), nil)
        M.Advance(2) ns.Ready.Tick()
        check(ns.Notice.Text("pet") and ns.Notice.Text("pet"):find("50"))
        M.positions.pet = { 3, 0, 1 }
        ns.Ready.Tick() eq(ns.Notice.Text("pet"), nil)
    end)

    scenario("Mage before the pull is optional and silent in combat", "MAGE", function(ns)
        IsPlayerSpell = function(id) return id == 168 end
        ns.Ready.Tick() eq(ns.Notice.Text("ready"), nil)
        ns.db.helps.ready = true
        ns.Ready.Tick() check(ns.Notice.Text("ready"):find(ns.L.PULL_ARMOR, 1, true))
        M.combat = true
        ns.Ready.Tick() eq(ns.Notice.Text("ready"), nil)
        M.combat, M.auras = false, { { spellId = 168 } }
        ns.Ready.Tick() eq(ns.Notice.Text("ready"), nil)
    end)

    local function point(ns, kind, id)
        M.navOn = true
        local aiming = true
        SpellIsTargeting = function() return aiming end
        M.actions[1] = { kind, id }
        UseAction(1)
        frames(90, 60)
        local G = ns.Ground
        eq(G._mode, "nav", "camera while aiming")
        local x, y = G.Project(G._lastBase, 10, 2, 0)
        local s = UIParent:GetEffectiveScale()
        GetCursorPosition = function() return x * s, y * s end
        M.FireEvent("GLOBAL_MOUSE_DOWN", "LeftButton")
        aiming = false
    end

    scenario("dynamite opt-in, immediate answer, projected click and live switch", "SHAMAN", function(ns, T)
        SpellIsTargeting = function() return true end
        ns.Aim.Poll()
        check(not ns.Aim.Wants(), "unrelated cursor should not claim the waypoint")
        ns.db.areas.thrown = true
        ns.RecorderModule.Start("60")
        point(ns, "item", 4358)
        done(4054) -- before the next frame
        local slot = ns.AREAS[4054].slot
        local reg = T.active[slot]
        check(reg, "no dynamite")
        local events = AoEKingDB.diag.events
        eq(events[#events][2], "aimResult") eq(events[#events][5], "seen")
        near(reg.n, 10, 0.1) near(reg.w, 2, 0.1)
        eq(reg.radius, 5) near(reg.expires, M.time + 3 + math.sqrt(104) / 14, 0.01) -- 3 s from the blast, 14 yd a second
        ns.db.areas.thrown = false
        frames(2, 60) eq(T.active[slot], nil)
    end)

    scenario("Blizzard follows a confirmed click and ends on interruption", "MAGE", function(ns, T)
        point(ns, "spell", 10)
        ns.Aim.Poll()
        local slot = ns.AREAS[10].slot
        eq(T.active[slot], nil)
        UnitChannelInfo = function() return "Blizzard", nil, nil, nil, (GetTime() + 8) * 1000 end
        M.FireEvent("UNIT_SPELLCAST_CHANNEL_START", "player", "g1", 10)
        eq(T.active[slot].aim, "channel")
        frames(25, 60) check(T.active[slot])
        UnitChannelInfo = function() end
        frames(25, 60) eq(T.active[slot], nil)
    end)

    scenario("Distraction cancelled without a cast leaves no marker", "ROGUE", function(ns, T)
        point(ns, "spell", 1725)
        frames(140, 60)
        eq(next(T.active), nil) check(not ns.Aim.Wants() and not ns.Nav.state.ours)
    end)

    scenario("uncalibrated cursor and absent click are logged without inventing an area", "MAGE", function(ns, T)
        ns.RecorderModule.Start("60")
        M.navOn = false
        local events = AoEKingDB.diag.events
        done(10)
        eq(events[#events][5], "noClick")
        M.actions[1], M.macros[7] = { "macro", 7, "" }, 10
        GetMacroBody = function() return "/cast [@cursor] Blizzard" end
        GetCursorPosition = function() return 960, 400 end
        UseAction(1)
        done(10)
        M.Advance(1.6)
        ns.Aim.Poll()
        eq(events[#events][5], "noCamera")
        eq(next(T.active), nil) check(not ns.Aim.Wants())
    end)

    scenario("personal dungeon measurements work with and without a manual Shaman recording", "SHAMAN", function(ns, T, G)
        M.instance, M.instanceType, M.navOn = true, "party", true
        local calls = 0
        UnitPosition = function(u)
            if u ~= "player" then calls = calls + 1 end
            return 0.001, 0.001, 0, 1
        end
        GetPlayerFacing = function() return 0 end
        near(T.PlayerPosition(), 0.001)
        ns.RecorderModule.Start("120", true)
        eq(AoEKingDB.diag.dungeon, nil) near(T.PlayerPosition(), 0.001)
        ns.RecorderModule.Stop("manual")
        ns.RecorderModule.Start("120")
        local d = AoEKingDB.diag.dungeon
        near(T.PlayerPosition(), 0.001)
        eq(d.checks, 1) eq(d.readable, 1)
        cast(2, 8075)
        frames(90, 60)
        eq(G._mode, "nav")
        check(G._drawings.e2 and G._drawings.e2.icon:IsShown(), "measured totem")
        eq(calls, 0)
        ns.RecorderModule.Stop("manual")
        frames(2, 60)
        eq(G._mode, "nav")
        check(G._drawings.e2.icon:IsShown())
        ns.version = "1.1.0"
        ns.RecorderModule.Start("120")
        eq(AoEKingDB.diag.dungeon, nil) near(T.PlayerPosition(), 0.001)
    end)

    scenario("dungeon counters report raw data, stay private to party and time out without frames", "SHAMAN", function(ns, T, G)
        M.instance, M.instanceType = true, "party"
        C_Map.GetPlayerMapPosition = function() return nil end
        ns.RecorderModule.Start("10")
        local d = AoEKingDB.diag.dungeon
        local function unavailable(why, fn)
            UnitPosition = fn
            frames(1, 60)
            eq(d.last, why) eq(G._mode, "noPosition")
        end
        unavailable("noFacing", function() return 1, 2, 0, 1 end)
        GetPlayerFacing = function() return 0 end
        unavailable("noPosition", function() return 0, 0, 0, 1 end)
        unavailable("hidden", function() return M.Secret(), M.Secret(), 0, 1 end)
        unavailable("unavailable", function() error("restricted") end)
        UnitPosition = function() return 1, 2, 0, 1 end
        local checks = d.checks
        M.instanceType = "raid"
        frames(1, 60) near(T.PlayerPosition(), 1) eq(d.checks, checks)
        for _, kind in ipairs({ "arena", "pvp" }) do
            M.instanceType = kind
            frames(1, 60) eq(T.PlayerPosition(), nil) eq(d.checks, checks)
        end
        M.instanceType = "party"
        M.Advance(11)
        for _, tick in ipairs(M.tickers) do tick() end
        check(not ns.RecorderModule.Active()) near(T.PlayerPosition(), 1)
        eq(AoEKingDB.diag.stopped, "time")
    end)
end

-- Coverage is a distance observation, never evidence that a player received the effect.
return function(test, setup, M, _, _, _, eq, check)
    local function scenario(title, class, fn)
        test("reach beta4: " .. title, function()
            local ns = setup()
            local keys = { "UnitClass", "UnitIsUnit", "UnitFullName", "UnitPosition", "UnitInRange",
                "GetNumGroupMembers", "GetRaidRosterInfo", "UnitChannelInfo", "UnitCastingInfo",
                "GetShapeshiftForm", "GetShapeshiftFormInfo", "IsMounted" }
            local old = {}
            for _, k in ipairs(keys) do old[k] = _G[k] end
            UnitClass = function(u)
                if u == "player" then return class, class end
                return old.UnitClass(u)
            end
            ns.db.helps["reach" .. class] = true
            local function add(unit, name, n, map)
                M.group[#M.group + 1] = { unit = unit }
                M.names[unit], M.guids[unit] = name, "GUID:" .. unit
                if n then M.positions[unit] = { n, 0, map or 1 } end
            end
            local function line(key)
                ns.Reach.Tick()
                return ns.Notice.Text("reach" .. key)
            end
            local ok, err = pcall(fn, ns, add, line)
            for _, k in ipairs(keys) do _G[k] = old[k] end
            if not ok then error(err, 0) end
            eq(#ns.log, 0, table.concat(ns.log, " | "))
        end)
    end
    local function event(what, id, token, target)
        if what == "SENT" then M.FireEvent("UNIT_SPELLCAST_SENT", "player", target, token, id)
        else M.FireEvent("UNIT_SPELLCAST_" .. what, "player", token, id) end
    end
    local function raid(groups)
        M.raid = true
        GetNumGroupMembers = function() return #groups end
        GetRaidRosterInfo = function(i) return M.names["raid" .. i], 0, groups[i] end
        UnitIsUnit = function(u, v) return u == v or (u == "raid1" and v == "player") end
    end
    local function includes(line, part)
        check(line and line:find(part, 1, true), tostring(line) .. " needs " .. part)
    end

    scenario("Prayer follows the actual portrait through selection and roster changes", "PRIEST", function(ns, add, line)
        add("party1", "Ana", 30) add("party2", "Bia", 55) add("party3", "Caio", -15)
        M.names.target, M.positions.target = "Caio", M.positions.party3
        event("SENT", 596, "a", "Ana")
        event("START", 596, "a")
        local text = line("prayer")
        includes(text, "Ana") includes(text, "3/4") includes(text, "Caio")
        check(not text:find("Bia"))
        M.names.target, M.positions.target = "Bia", M.positions.party2
        for _, t in ipairs({ M.names, M.positions, M.guids }) do t.party2, t.party1 = t.party1, t.party2 end
        eq(line("prayer"), text)
        M.positions.party2[1] = 20
        includes(line("prayer"), "4/4")
        event("SUCCEEDED", 596, "a")
        M.positions.party2[1] = 30
        includes(line("prayer"), "4/4")
        M.Advance(3.1) eq(line("prayer"), nil)
    end)

    scenario("Prayer separates another raid party and its pets", "PRIEST", function(ns, add, line)
        raid({1, 2, 2, 1, 2})
        add("raid1", "Muumuu", 0) add("raid2", "Ana", 30) add("raid3", "Bia", 55)
        add("raid4", "Unrelated", -40) add("raid5", "Caio", -15)
        add("raidpet1", "OtherPet", -45) add("raidpet2", "Wolf", 70) add("raidpet3", "Bear", -20)
        event("SENT", 596, "a", "Ana") event("START", 596, "a")
        local text = line("prayer")
        includes(text, "2/3") includes(text, "Caio") includes(text, ns.L.REACH_PETS .. " 1/2")
        includes(text, "Bear") check(not text:find("OtherPet") and not text:find("Unrelated"))
        GetRaidRosterInfo = function() return "Ana", 0, M.Secret() end
        eq(line("prayer"), nil)
    end)

    scenario("Ambiguous names, secrets, missing target and unrelated cast are not evidence", "PRIEST", function(ns, add, line)
        add("party1", "Ana", 30) add("party2", "Ana", 55) add("party3", "Caio", -15)
        UnitFullName = function(u) return UnitName(u), u == "party1" and "Realm" or "Other" end
        for _, target in ipairs({ "", M.Secret(), "Ana", "Nobody" }) do
            event("SENT", 596, "a", target) event("START", 596, "a")
            eq(line("prayer"), nil)
        end
        event("SENT", 596, "b", "Ana-Realm") event("START", 596, "c")
        eq(line("prayer"), nil)
        event("START", 596, "b")
        includes(line("prayer"), "Caio")
        event("INTERRUPTED", 596, "c")
        includes(line("prayer"), "Caio")
        event("INTERRUPTED", 596, "b")
        eq(ns.Notice.Text("reachprayer"), nil)
    end)

    scenario("Hidden or absent cast tokens never connect two prayers", "PRIEST", function(ns, add, line)
        add("party1", "Ana", 30) add("party2", "Bia", 55) add("party3", "Caio", -15)
        event("SENT", 596, M.Secret(), "Ana") event("START", 596, "b")
        eq(line("prayer"), nil)
        event("SENT", 596, "c", "Ana") event("FAILED", 596, M.Secret())
        event("START", 596, M.Secret())
        eq(line("prayer"), nil)
        event("SENT", 596, nil, "Ana") event("START", 596, nil)
        eq(line("prayer"), nil)
        event("SENT", 596, "d", "Caio") event("START", 596, "d")
        includes(line("prayer"), "Bia")
        event("INTERRUPTED", 596, nil)
        includes(line("prayer"), "Bia")
    end)

    scenario("Only measured players count, a restricted center hides the estimate", "PRIEST", function(ns, add, line)
        add("party1", "Ana", 30) add("party2", "Bia", 55) add("party3", "Caio", -15)
        add("party4", "Hidden", 24)
        local pos = UnitPosition
        UnitPosition = function(u)
            if u == "party2" then error("restricted") end
            if u == "party4" then return M.Secret(), 0, 0, 1 end
            return pos(u)
        end
        event("SENT", 596, "a", "Ana") event("START", 596, "a")
        local text = line("prayer")
        includes(text, "2/3") includes(text, "Caio") includes(text, string.format(ns.L.REACH_UNKNOWN, 2))
        check(not text:find("Bia") and not text:find("Hidden"))
        M.positions.party1[1] = M.Secret()
        eq(line("prayer"), nil)
    end)

    scenario("A late SENT binds only its cast, and a stale completion cannot erase another", "PRIEST", function(ns, add, line)
        add("party1", "Ana", 30) add("party2", "Bia", 55) add("party3", "Caio", -15)
        event("START", 596, "a")
        eq(line("prayer"), nil)
        event("SENT", 596, "a", "Ana")
        includes(line("prayer"), "Caio")
        event("SENT", 596, "b", "Caio") event("START", 596, "b")
        event("SUCCEEDED", 596, "a")
        includes(line("prayer"), "Bia")
        event("FAILED", 596, "b") eq(line("prayer"), nil)
    end)

    scenario("Self-targeted Prayer may use a checked 40 yard reading, never a hidden result", "PRIEST", function(ns, add, line)
        add("party1", "Ana", 30) add("party2", "Bia", 55) add("party3", "Caio", -15)
        M.instance, M.instanceType = true, "party"
        local positions = 0
        UnitPosition = function() positions = positions + 1 error("restricted") end
        UnitInRange = function(u)
            if u == "party3" then return M.Secret(), true end
            return u == "party1", true
        end
        ns.Reach.OnSent("player", "Muumuu", "a", 596)
        ns.Reach.OnCast(596, "start", "a")
        local text = line("prayer")
        includes(text, "2/3") includes(text, "Bia") check(not text:find("Caio"))
        ns.Reach.OnSent("player", "Ana", "b", 596)
        ns.Reach.OnCast(596, "start", "b")
        eq(line("prayer"), nil) eq(positions, 0)
        M.instance, M.instanceType = false, nil
    end)

    scenario("Wild Growth instant uses the ally's group and the provisional heal radius", "DRUID", function(ns, add, line)
        add("party1", "Ana", 30) add("party2", "Bia", 73) add("party3", "Caio", 74)
        add("partypet1", "Wolf", 32)
        M.spells[408120] = { desc = "40 yards" }
        event("SENT", 408120, "a", "Ana") event("SUCCEEDED", 408120, "a")
        local text = line("wildgrowth")
        includes(text, "3/4") includes(text, "Caio") includes(text, ns.L.REACH_PETS .. " 1/1")
        check(not text:find("Bia")) eq(ns.Reach.Rings(0, 0, 1), nil)
    end)

    scenario("Wild Growth cannot inherit another instant heal's target", "DRUID", function(ns, add, line)
        add("party1", "Ana", 30) add("party2", "Bia", 55) add("party3", "Caio", -15)
        event("SENT", 408120, "a", "Ana") event("SUCCEEDED", 408120, M.Secret())
        eq(line("wildgrowth"), nil)
        event("SENT", 408120, "", "Ana") event("SUCCEEDED", 408120, "")
        eq(line("wildgrowth"), nil)
        event("SENT", 408120, "b", "Caio") event("SUCCEEDED", 408120, "b")
        includes(line("wildgrowth"), "Bia")
    end)

    scenario("Tranquility stays on the druid and ends with the channel", "DRUID", function(ns, add, line)
        add("party1", "Ana", 20) add("party2", "Bia", 21)
        UnitChannelInfo = function() return "Tranquility", nil, nil, nil, (M.time + 10) * 1000 end
        event("SUCCEEDED", 740, "a") eq(line("tranquility"), nil)
        event("CHANNEL_START", 740, "a")
        includes(line("tranquility"), "2/3")
        includes(line("tranquility"), "Bia")
        event("CHANNEL_STOP", 740, "a") eq(ns.Notice.Text("reachtranquility"), nil)
        event("SUCCEEDED", 740, "a") eq(line("tranquility"), nil)
    end)

    scenario("Tranquility disappears when another channel replaces it without STOP", "DRUID", function(ns, add, line)
        add("party1", "Ana", 20)
        local id = 740
        UnitChannelInfo = function() return "Channel", nil, nil, nil, (M.time + 10) * 1000, nil, nil, id end
        event("CHANNEL_START", 740, "a")
        M.Advance(0.5) check(line("tranquility"))
        id = 16914
        M.Advance(0.5) eq(line("tranquility"), nil)
    end)

    scenario("Prayer disappears when a new cast replaces it without STOP", "PRIEST", function(ns, add, line)
        add("party1", "Ana", 20)
        local id = 596
        UnitCastingInfo = function() return "Cast", nil, nil, nil, (M.time + 10) * 1000, nil, nil, nil, id end
        event("SENT", 596, "a", "Ana") event("START", 596, "a")
        M.Advance(0.5) check(line("prayer"))
        id = 2061
        M.Advance(0.5) eq(line("prayer"), nil)
    end)

    scenario("Battle Shout remembers application across raid groups and measures again near renewal", "WARRIOR", function(ns, add, line)
        raid({1, 1, 2})
        add("raid1", "Muumuu", 0) add("raid2", "Ana", 22) add("raid3", "Bia", 26)
        M.spells[6673] = { desc = "within 25 yards" }
        event("SUCCEEDED", 6673, "a")
        M.positions.raid2[1], M.positions.raid3[1] = 26, 22
        local text = line("battleshout")
        includes(text, ns.L.REACH_CAST) includes(text, "2/3") includes(text, "Bia")
        check(not text:find("Ana"))
        M.Advance(4) eq(line("battleshout"), nil)
        M.Advance(162) text = line("battleshout")
        includes(text, ns.L.REACH_NOW) includes(text, "Ana") check(not text:find("Bia"))
        eq(ns.Reach.Rings(0, 0, 1), nil)
    end)

    scenario("Resistance auras cover the raid, Devotion only the local party", "PALADIN", function(ns, add, line)
        raid({1, 1, 2})
        add("party1", "Ana", 36)
        add("raid1", "Muumuu", 0) add("raid2", "Ana", 36) add("raid3", "Bia", 43)
        local id = 465
        GetShapeshiftForm = function() return 1 end
        GetShapeshiftFormInfo = function() return 0, true, true, id end
        includes(line("aura"), "1/2")
        for _, rank in ipairs({ 19876, 19895, 19896, 19888, 19897, 19898, 19891, 19899, 19900 }) do
            id = rank
            local text = line("aura")
            includes(text, "1/3") includes(text, "Ana") includes(text, "Bia")
        end
        id = 10293
        local text = line("aura")
        includes(text, "1/2") check(not text:find("Bia"))
        eq(ns.Reach.Rings(0, 0, 1), nil)
    end)

    scenario("A partial or restricted pet position clears the distance warning", "HUNTER", function(ns, add)
        add("pet", "Wolf", 52)
        IsMounted = function() return false end
        ns.db.helps.petFar = true
        ns.Ready.Tick() M.Advance(2) ns.Ready.Tick()
        includes(ns.Notice.Text("pet"), "52")
        M.positions.pet[2] = nil
        ns.Ready.Tick() eq(ns.Notice.Text("pet"), nil)
        M.positions.pet = { 52, 0, M.Secret() }
        ns.Ready.Tick() eq(ns.Notice.Text("pet"), nil)
        M.positions.pet = { 52, M.Secret(), 1 }
        ns.Ready.Tick() eq(ns.Notice.Text("pet"), nil)
        M.positions.pet = { math.huge, 0, 1 }
        ns.Ready.Tick() M.Advance(2) ns.Ready.Tick() eq(ns.Notice.Text("pet"), nil)
        M.positions.pet = { 52, 0, 1 }
        ns.Ready.Tick() M.Advance(2) ns.Ready.Tick()
        includes(ns.Notice.Text("pet"), "52")
    end)

    -- SpellEffect and SpellRadius of 1.60.1.71619 (Wild Growth has two sizes there: 43.5 is the one of its heal)
    scenario("the sizes are the ones of the client's tables", "WARRIOR", function(ns)
        local seen = {}
        for class, list in pairs(ns.REACHES) do for _, d in ipairs(list) do seen[class .. " " .. d.key] = d.radius end end
        for key, radius in pairs({ ["PALADIN aura"] = 30, ["HUNTER pack"] = 30, ["HUNTER trueshot"] = 45, ["WARRIOR battleshout"] = 20,
            ["PRIEST prayer"] = 40, ["DRUID moonkin"] = 45, ["DRUID tranquility"] = 20, ["DRUID wildgrowth"] = 43.5 }) do
            eq(seen[key], radius, key)
            seen[key] = nil
        end
        eq(next(seen), nil, "one more reach without a size here")
    end)

    scenario("No restricted positions or 40 yard shortcut for Battle Shout", "WARRIOR", function(ns, add, line)
        add("party1", "Ana", 30)
        M.instance, M.instanceType = true, "party"
        local calls = 0
        UnitPosition = function() calls = calls + 1 error("restricted") end
        UnitInRange = function() calls = calls + 1 return false, true end
        ns.Reach.OnCast(6673, "done", "a")
        eq(line("battleshout"), nil) eq(calls, 0)
        M.instance, M.instanceType = false, nil
    end)
end

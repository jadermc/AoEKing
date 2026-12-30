-- Independent fixtures: a wrong item/spell pairing or radius in Data.lua must fail.
-- The ground tracker solves the camera from the simulated waypoint for every class.
return function(test, setup, M, truth, _, frames, eq, check, near)
    local thrown = { -- item, spell, blast radius in yards, yards a second in the air when they are not 14
        {4358,4054,5}, {4365,4061,5}, {4378,4062,5}, {10507,12419,5}, {18641,23063,5},
        {6714,8331,5}, {18588,23000,5}, {4360,4064,3}, {4370,4065,5}, {4374,4066,3},
        {4380,4067,5}, {4390,4068,3,25}, {4394,4069,5}, {10514,12421,8}, {10562,12543,3},
        {10586,12562,10}, {15993,19769,3,25}, {16005,19784,5}, {16040,19821,5}, {4852,5134,5},
        {13180,17291,5,0}, {260792,1269155,5}, {260793,1269161,3}, {260795,1269192,5},
        {260797,1269216,3}, {260798,1269264,5}, {260802,1269268,5}, {260803,1269270,5},
        {260805,1269272,5}, {260809,1269278,8}, {260814,1269282,5}, {260816,1269330,3,25},
        {260817,1269334,5}, {260818,1269337,5}, {284868,1317268,3,25},
    }
    -- key, radius, seconds shown, ranks, optional channel or trap effect IDs and duration
    local matrix = {
        { "SHAMAN", "35 thrown items", {} },
        { "HUNTER", "12 trap ranks", {
            { "explosivetrap", 10, 60, {13813,14316,14317}, {13812,14314,14315}, 20 },
            { "frosttrap", 10, 60, {13809}, {13810}, 30 },
            { "freezingtrap", 0, 60, {1499,14310,14311}, {3355,14308,14309} },
            { "immolationtrap", 0, 60, {13795,14302,14303,14304,14305}, {13797,14298,14299,14300,14301} },
        }},
        { "HUNTER", "Volley and Flare", {
            { "volley", 8, 6, {1510,14294,14295}, "channel" },
            { "flare", 10, 30, {1543} },
        }},
        { "MAGE", "Blizzard and Flamestrike", {
            { "blizzard", 8, 8, {10,6141,8427,10185,10186,10187}, "channel" },
            { "flamestrike", 5, 8, {2120,2121,8422,8423,10215,10216} },
        }},
        { "WARLOCK", "Rain of Fire and Inferno", {
            { "rainoffire", 8, 8, {5740,6219,11677,11678}, "channel" },
            { "inferno", 10, 3, {1122} },
        }},
        { "DRUID", "Hurricane", { { "hurricane", 8, 10, {16914,17401,17402}, "channel" } } },
        { "ROGUE", "Distract", { { "distract", 10, 1.5, {1725} } } },
    }

    -- A known, flat scene. Compute its screen coordinates without consulting the
    -- solved camera or calling either of the addon's projection functions.
    local function cursor(n, w, scale)
        local ca, sa = math.cos(truth.yaw), math.sin(truth.yaw)
        local cp, sp = math.cos(truth.pitch), math.sin(truth.pitch)
        local front, right = ca*n + sa*w, sa*n - ca*w
        local depth = M.zoom + cp*front + sp*truth.ht
        local unit = 540 / math.tan(math.rad(27)) / depth
        return scale * (960 + unit*right), scale * (540 + unit*(sp*front - cp*truth.ht))
    end

    local function run(ns, batch, index)
        local class, rows = batch[1], batch[3]
        local T, A = ns.Tracker, ns.Aim
        local targeting, x, y, count = false, 0, 0, 0
        M.navOn, M.zoom, M.facing = true, 15 + index, 0.2
        truth.yaw, truth.pitch, truth.ht, truth.dist = 0.3, math.rad(35), 1.8, nil
        ns.db.ground.smooth = false
        SpellIsTargeting = function() return targeting end
        GetCursorPosition = function() return x, y end
        UnitChannelInfo = function() end
        local function exercise(key, id, radius, seconds, item, channel, effect, burns, speed)
            count = count + 1
            local tag = key .. " " .. id
            local data = ns.AREAS[id]
            check(data, tag)
            eq(data.class, item and "MISC" or class, tag)
            eq(data.key, key, tag)
            eq(not not data.channel, channel, tag)
            eq(not not data.trap, effect ~= nil, tag)
            ns.db.areas[key] = true
            local scale = ({0.75, 1, 0.9})[(count - 1) % 3 + 1]
            UIParent:SetScale(scale)
            M.navFrame:SetScale(scale) -- the mock does not inherit UIParent's scale
            local n, w = 6 + count % 8, count % 7 - 3
            if speed and speed > 0 then seconds = seconds + math.sqrt(n*n + w*w) / speed end -- until it lands
            x, y = cursor(n, w, scale)
            targeting = true
            M.actions[1] = {item and "item" or "spell", item or id}
            UseAction(1)
            frames(count == 1 and 90 or 4, 60)
            eq(ns.Ground._mode, "nav", tag)
            check(A.Wants(), tag)
            eq(A.hand.id, id, tag .. " action identity")
            eq(A.hand.item, item, tag .. " item identity")
            local old = T.active[data.slot]
            -- The button goes down on one spot and comes up on another, up to half a second later: the game takes the last.
            x, y = cursor(n - 2, w + 3, scale)
            M.FireEvent("GLOBAL_MOUSE_DOWN", "LeftButton")
            M.mouse.LeftButton = true
            CameraOrSelectOrMoveStart()
            frames(({ 1, 5, 32 })[count % 3 + 1], 60)
            x, y = cursor(n, w, scale)
            M.mouse.LeftButton = nil
            M.FireEvent("GLOBAL_MOUSE_UP", "LeftButton")
            CameraOrSelectOrMoveStop()
            targeting, x, y = false, 64, 80
            A.Poll()
            eq(T.active[data.slot], old, tag .. " unconfirmed click")
            local function event(what, spell)
                M.FireEvent("UNIT_SPELLCAST_" .. what, "player", tag, spell or id)
            end
            if item or key == "flamestrike" or key == "inferno" then
                event("START")
                eq(T.active[data.slot], old, tag .. " premature replacement")
            end
            M.Advance(0.1)
            event("SUCCEEDED")
            if channel then event("CHANNEL_START") end
            local reg = T.active[data.slot]
            check(reg and reg ~= old, tag .. " no fresh result")
            eq(reg.spell, id, tag) eq(reg.radius, radius, tag)
            eq(reg.aim, channel and "channel" or "done", tag)
            near(reg.n, n, 0.1, tag .. " north") near(reg.w, w, 0.1, tag .. " west")
            near(reg.expires, GetTime() + seconds, speed and 0.01 or 1e-5, tag)
            if channel then
                event("CHANNEL_STOP")
                eq(T.active[data.slot], nil, tag .. " channel stopped")
            elseif effect then
                eq(reg.wentOff, nil, tag)
                M.Advance(0.2)
                event("SUCCEEDED", effect)
                if burns then
                    eq(T.active[data.slot], reg, tag)
                    near(reg.expires, GetTime() + burns, 1e-5, tag .. " triggered")
                else
                    eq(T.active[data.slot], nil, tag .. " single target")
                end
            end
        end
        if class == "SHAMAN" then
            local covered = {}
            for _, t in ipairs(thrown) do
                check(not covered[t[1]], "duplicate item " .. t[1])
                covered[t[1]] = true
                exercise("thrown", t[2], t[3], 3, t[1], false, nil, nil, t[4] or 14)
            end
            for id in pairs(ns.THROWN) do check(covered[id], "untested item " .. id) end
            local spells = {}
            for _, group in ipairs(matrix) do
                for _, row in ipairs(group[3]) do
                    for _, id in ipairs(row[4]) do
                        check(not spells[id], "duplicate spell " .. id)
                        spells[id] = true
                    end
                end
            end
            for id, d in pairs(ns.AREAS) do
                if d.class ~= "MISC" and (d.aimed or d.trap) then check(spells[id], "untested spell " .. id) end
            end
        else
            for _, row in ipairs(rows) do
                for rank, id in ipairs(row[4]) do
                    local effect = type(row[5]) == "table" and row[5][rank] or nil
                    exercise(row[1], id, row[2], row[3], nil, row[5] == "channel", effect, row[6])
                end
            end
        end
        eq(#ns.log, 0, table.concat(ns.log, " | "))
    end

    for index, batch in ipairs(matrix) do
        test("aim matrix: " .. batch[2], function()
            local install, mounted = M.Install, M.mounted
            local navOn, zoom, facing = M.navOn, M.zoom, M.facing
            local yaw, pitch, ht, dist = truth.yaw, truth.pitch, truth.ht, truth.dist
            local fields = {"UnitClass", "SpellIsTargeting", "GetCursorPosition", "UnitChannelInfo"}
            local old = {}
            for _, k in ipairs(fields) do old[k] = _G[k] end
            M.mounted = false
            M.Install = function()
                install()
                local other = UnitClass
                UnitClass = function(u)
                    if u == "player" then return batch[1], batch[1] end
                    return other(u)
                end
            end
            local ok, err = pcall(function() run(setup(), batch, index) end)
            M.Install, M.mounted = install, mounted
            M.navOn, M.zoom, M.facing = navOn, zoom, facing
            truth.yaw, truth.pitch, truth.ht, truth.dist = yaw, pitch, ht, dist
            UIParent:SetScale(1)
            M.navFrame:SetScale(1)
            for _, k in ipairs(fields) do _G[k] = old[k] end
            if not ok then error(err, 0) end
        end)
    end
end

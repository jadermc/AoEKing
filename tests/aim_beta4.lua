-- Real action hooks, cursor events and spell confirmations. Inject a known, flat, calibrated camera
-- to vary click timing independently of the navigation solver (covered separately by class_regressions).
return function(test, setup, M, _, _, _, eq, check, near)
    local function scenario(title, fn)
        test("aim4: " .. title, function()
            local old = {}
            local fields = { "SpellIsTargeting", "GetMacroBody", "GetMacroIndexByName", "GetActionText", "GetCursorPosition",
                "UnitChannelInfo", "UnitCastingInfo", "UnitClass", "UnitPosition" }
            for _, k in ipairs(fields) do old[k] = _G[k] end
            local ok, err = pcall(function()
                local ns = setup()
                local A, T = ns.Aim, ns.Tracker
                local c = { pn = 0, pw = 0, yaw = 0.3, pitch = math.rad(35), zoom = 18, target = 2.2,
                    f = 1060, cx = 960, cy = 540 }
                local mouse = { x = 810, y = 420, on = false }
                GetCursorPosition = function() return mouse.x * UIParent:GetEffectiveScale(), mouse.y * UIParent:GetEffectiveScale() end
                SpellIsTargeting = function() return mouse.on end
                local function aim(id, item, skipCamera)
                    ns.db.areas[ns.AREAS[id].key] = true
                    mouse.on = true
                    M.actions[1] = { item and "item" or "spell", item or id }
                    UseAction(1)
                    A.Poll()
                    check(A.Wants(), "native targeting failed to request calibration")
                    if not skipCamera then A.Camera(c) end
                end
                local function click(n, w)
                    mouse.x, mouse.y = ns.Ground.Project(c, n or 9, w or 4, 0)
                    M.FireEvent("GLOBAL_MOUSE_DOWN", "LeftButton")
                    mouse.on = false
                end
                fn(ns, A, T, c, mouse, aim, click)
                eq(#ns.log, 0, table.concat(ns.log, " | "))
            end)
            M.mouse = {}
            for _, k in ipairs(fields) do _G[k] = old[k] end
            M.instance = false
            if not ok then error(err, 0) end
        end)
    end
    local function event(what, id, cast)
        M.FireEvent("UNIT_SPELLCAST_" .. what, "player", cast or "first", id)
    end
    local function active(ns, id) return ns.Tracker.active[ns.AREAS[id].slot] end

    scenario("dynamite records green cursor, scaled click, camera and confirmed blast only", function(ns, A, T, c, mouse, aim, click)
        ns.RecorderModule.Start("60")
        UIParent:SetScale(0.75)
        aim(4054, 4358)
        eq(next(T.active), nil)
        M.Advance(0.04)
        click(13, -3.25)
        mouse.x, mouse.y = 1800, 120
        A.Poll()
        eq(next(T.active), nil)
        M.positions.player = { 1, 1, 1 }
        M.Advance(0.2)
        event("SUCCEEDED", 4054)
        local r = active(ns, 4054)
        near(r.n, 13) near(r.w, -3.25) eq(r.radius, 5)
        local events = {}
        for _, e in ipairs(AoEKingDB.diag.events) do events[e[2]] = e end
        eq(events.aimClick[4], 4358) eq(events.aimClick[6], 810) eq(events.aimClick[7], 420)
        near(events.aimClick[12], 0.04)
        near(events.aimProjection[10], 13) near(events.aimProjection[11], -3.25)
        eq(events.aimProjection[17], 1060)
        eq(events.aimResult[5], "seen") eq(events.aimResult[12], 5)
        near(events.aimResult[13], 0.2)
        local review = assert(loadfile("tools/aim_review.lua"))
        local rows = review(AoEKingDB.diag, 1920, 1080)
        eq(#rows, 1)
        local row = rows[1]
        near(row.x, events.aimClick[8], 0.01)
        near(row.y, 1080 - events.aimClick[9], 0.01)
        check(row.left < row.x and row.right > row.x and row.top < row.y and row.bottom > row.y)
        local small = review(AoEKingDB.diag, 960, 540)[1]
        near(small.left, row.left / 2)
        near(small.bottom, row.bottom / 2)
        eq(#review({events = {events.aimProjection}}, 1920, 1080), 0)
        events.aimResult[14] = events.aimResult[14] + 0.1
        eq(#review(AoEKingDB.diag, 1920, 1080), 0)
    end)

    scenario("item radii stay distinct through a cast and a late camera", function(ns, A, T, c, mouse, aim, click)
        for _, pair in ipairs({ { 4068, 4390, 3, 25 }, { 12421, 10514, 8, 14 }, { 17291, 13180, 5 } }) do
            local id = pair[1]
            aim(id, pair[2], true)
            click()
            event("START", id)
            event("SUCCEEDED", id)
            eq(active(ns, id), nil)
            A.Camera(c)
            local r = active(ns, id)
            eq(r.radius, pair[3]) eq(r.coming, nil)
            -- it flies 9 yd north and 4 west, and the circle stays 3 s from the moment it blows up
            near(r.expires, GetTime() + 3 + (pair[4] and math.sqrt(97) / pair[4] or 0), 1e-6)
            T.Clear()
        end
    end)

    scenario("right-click, ESC, unrelated clicks and absent confirmations do not produce a target", function(ns, A, T, c, mouse, aim, click)
        M.FireEvent("GLOBAL_MOUSE_DOWN", "LeftButton")
        aim(4054, 4358)
        mouse.on = false
        A.Poll()
        check(not A.Wants())
        aim(4054, 4358)
        M.FireEvent("GLOBAL_MOUSE_DOWN", "RightButton")
        mouse.on = false
        A.Poll()
        check(not A.Wants())
        aim(4054, 4358)
        click()
        A.Poll()
        M.Advance(A.WAIT + 0.1)
        A.Poll()
        event("SUCCEEDED", 4054)
        eq(next(T.active), nil)
    end)

    scenario("trap at a confirmed click, no fallback to feet for a hidden cursor", function(ns, A, T, c, mouse, aim, click)
        aim(13813)
        click(11, 2)
        event("SUCCEEDED", 13813)
        local trap = active(ns, 13813)
        near(trap.n, 11) near(trap.w, 2) near(trap.expires, GetTime() + 60)
        aim(13813)
        GetCursorPosition = function() return M.Secret(), M.Secret() end
        click()
        event("SUCCEEDED", 13813, "other")
        eq(next(T.active), nil)
    end)

    scenario("a lost targeted click never becomes a trap at the feet or blocks the next direct trap", function(ns, A, T, c, mouse, aim)
        aim(13813)
        mouse.on = false
        A.Poll()
        event("SUCCEEDED", 13813, "missing")
        eq(active(ns, 13813), nil)
        UseAction(1)
        event("SUCCEEDED", 13813, "direct")
        check(active(ns, 13813) and not active(ns, 13813).aim, "direct placement lost")
    end)

    scenario("same frame trap confirmation before GLOBAL_MOUSE_DOWN", function(ns, A, T, c, mouse, aim, click)
        aim(13813)
        event("SUCCEEDED", 13813)
        eq(next(T.active), nil)
        click(14, -5)
        A.Poll()
        near(active(ns, 13813).n, 14) near(active(ns, 13813).w, -5)
    end)

    scenario("first click comes before any targeting frame and is projected only once calibrated", function(ns, A, T, c, mouse, aim, click)
        ns.db.areas.thrown = true
        mouse.on = true
        M.actions[1] = { "item", 4358 }
        UseAction(1)
        click(15, -4)
        event("SUCCEEDED", 4054)
        eq(next(T.active), nil)
        A.Poll()
        A.Camera(c)
        near(active(ns, 4054).n, 15) near(active(ns, 4054).w, -4)
    end)

    scenario("stop, replacement and out of order events never extend a former channel", function(ns, A, T, c, mouse, aim, click)
        for _, id in ipairs({ 10, 1510, 16914, 5740 }) do
            local deadline = GetTime() + 4
            UnitChannelInfo = function() return "Channel", nil, nil, nil, deadline * 1000, nil, nil, id end
            aim(id)
            click()
            event("SUCCEEDED", id)
            event("CHANNEL_START", id)
            near(active(ns, id).expires, deadline)
            event("CHANNEL_STOP", id, "older")
            check(active(ns, id))
            event("CHANNEL_START", 12345, "new")
            eq(active(ns, id), nil)
            aim(id)
            click()
            event("CHANNEL_START", id, "second")
            event("SUCCEEDED", id, "second")
            check(active(ns, id))
            event("CHANNEL_STOP", id, "second")
            eq(active(ns, id), nil)
        end
    end)

    scenario("channel identity and changing duration with no stop event", function(ns, A, T, c, mouse, aim, click)
        local id, ends = 10, GetTime() + 6
        UnitChannelInfo = function() return "Channel", nil, nil, nil, ends * 1000, nil, nil, id end
        aim(10)
        click()
        event("CHANNEL_START", 10)
        ends = GetTime() + 3
        A.Poll()
        near(active(ns, 10).expires, ends)
        id = 12345
        A.Poll()
        eq(next(T.active), nil)
    end)

    scenario("a late stop for a former channel cannot eat the next click on the same spell", function(ns, A, T, c, mouse, aim, click)
        aim(10)
        click(5, 0)
        event("CHANNEL_START", 10)
        aim(10)
        click(12, 3)
        event("CHANNEL_STOP", 10)
        event("CHANNEL_START", 10, "other")
        A.Poll()
        near(active(ns, 10).n, 12)
        near(active(ns, 10).w, 3)
    end)

    scenario("an old STOP delivered twice leaves the new click alone", function(ns, A, T, c, mouse, aim, click)
        aim(10) click(7, 0) event("CHANNEL_START", 10, "A")
        event("CHANNEL_STOP", 10, "A")
        aim(10) click(11, 13) event("CHANNEL_STOP", 10, "A")
        event("CHANNEL_START", 10, "B")
        near(active(ns, 10).n, 11) near(active(ns, 10).w, 13)
    end)

    scenario("fresh camera uses the player at click and rejects a map change", function(ns, A, T, c, mouse, aim, click)
        aim(4054, 4358)
        M.Advance(0.2)
        M.positions.player = { 1.4, 0, 1 }
        click(9, 4) event("SUCCEEDED", 4054)
        near(active(ns, 4054).n, 10.4) near(active(ns, 4054).w, 4)
        T.Clear()
        aim(4054, 4358)
        M.positions.player = { 12, 0, 2 }
        click() event("SUCCEEDED", 4054)
        eq(active(ns, 4054), nil) eq(A.click.lost, "map")
    end)

    scenario("a zoom, a turn or another interface scale since the sample needs a new measurement", function(ns, A, T, c, mouse, aim, click)
        for _, change in ipairs({ "zoom", "facing", "scale" }) do
            aim(4054, 4358)
            if change == "scale" then UIParent._scale = 0.8 else M[change] = M[change] + 0.5 end
            click() event("SUCCEEDED", 4054)
            eq(active(ns, 4054), nil)
            A.Poll() A.Camera(c)
            eq(A.last.how, "late")
            T.Clear()
            UIParent._scale = nil
        end
    end)

    scenario("a late camera is rejected after movement, changed map or zoom", function(ns, A, T, c, mouse, aim, click)
        for _, change in ipairs({ "map", "position", "zoom" }) do
            aim(4054, 4358, true)
            click()
            if change == "map" then M.positions.player[3] = 2
            elseif change == "position" then M.positions.player[1] = 5
            else M.zoom = M.zoom + 5 end
            M.Advance(0.05)
            event("SUCCEEDED", 4054)
            A.Poll()
            A.Camera(c)
            eq(next(T.active), nil)
            eq(A.click.lost, "moved")
        end
    end)

    scenario("interruption removes a pending cast before and after camera calibration", function(ns, A, T, c, mouse, aim, click)
        for _, late in ipairs({ true, false }) do
            aim(2120, nil, late)
            click()
            local guid = late and "late" or "early"
            event("START", 2120, guid)
            eq(active(ns, 2120), nil)
            check(A.click and A.click.answer and A.click.answer.what == "start")
            if not late then near(A.click.n, 9) end
            event("INTERRUPTED", 2120, guid)
            eq(A.click, nil)
            A.Camera(c)
            eq(next(T.active), nil)
        end
    end)

    scenario("player and cursor macros differ, ambiguous or unreadable targets require a click", function(ns, A, T, c, mouse)
        local body = "/cast [@player] Flare"
        GetMacroIndexByName = function(name) if name == "Flare Macro" then return 6 end end
        GetMacroBody = function(index) if index == 6 then return body end end
        GetActionText = function() return "Flare Macro" end
        ns.db.areas.flare = true
        M.actions[1] = { "macro", 1543, "spell" }
        mouse.x, mouse.y = ns.Ground.Project(c, 14, 6, 0)
        UseAction(1)
        event("SUCCEEDED", 1543)
        near(active(ns, 1543).n, 0) near(active(ns, 1543).w, 0)
        T.Clear()
        body = "#showtooltip\n/cast [target=cursor] Flare"
        UseAction(1)
        mouse.x, mouse.y = 10, 10
        A.Camera(c)
        event("SUCCEEDED", 1543)
        near(active(ns, 1543).n, 14) near(active(ns, 1543).w, 6)
        T.Clear()
        for _, s in ipairs({ "/cast [mod:alt,@player][@cursor] Flare", M.Secret(), "/cast Flare" }) do
            body = s
            UseAction(1)
            A.Camera(c)
            event("SUCCEEDED", 1543)
            eq(next(T.active), nil)
        end
    end)

    scenario("Distract confirms the point briefly, its clock works without a known point", function(ns, A, T, c, mouse, aim, click)
        aim(1725)
        click()
        event("SUCCEEDED", 1725)
        near(active(ns, 1725).expires, GetTime() + A.CONFIRM)
        check(ns.Notice.Text("distract"):find("10s", 1, true))
        M.Advance(2)
        T.Expire()
        A.Poll()
        eq(next(T.active), nil)
        check(ns.Notice.Text("distract"):find("8s", 1, true))
        M.Advance(8)
        A.Poll()
        eq(ns.Notice.Text("distract"), nil)
        event("SUCCEEDED", 1725)
        eq(next(T.active), nil)
        check(ns.Notice.Text("distract"))
        A.Reset()
        eq(ns.Notice.Text("distract"), nil)
    end)

    scenario("a cancelled cast never overwrites a previous area", function(ns, A, T, c, mouse, aim, click)
        aim(2120) click(4, 5) event("SUCCEEDED", 2120, "prev")
        local prev = active(ns, 2120)
        aim(2120) click(10, 8) event("START", 2120, "new")
        eq(active(ns, 2120), prev)
        event("INTERRUPTED", 2120, "new")
        eq(active(ns, 2120), prev)
    end)

    scenario("late channel stop after replacement cannot eat a new click", function(ns, A, T, c, mouse, aim, click)
        aim(10) click(5, 0) event("CHANNEL_START", 10, "one")
        event("CHANNEL_START", 12345, "two")
        aim(10) click(11, 3) A.Poll()
        event("CHANNEL_STOP", 10, "one")
        event("CHANNEL_START", 10, "three")
        near(active(ns, 10).n, 11)
    end)

    scenario("a late channel confirmation never redraws a stopped channel", function(ns, A, T, c, mouse, aim, click)
        aim(10) click(5, 0) event("CHANNEL_START", 10, "one")
        event("CHANNEL_STOP", 10, "one")
        aim(10) click(11, 3) A.Poll()
        event("SUCCEEDED", 10, "one")
        eq(next(T.active), nil)
        event("CHANNEL_START", 10, "two")
        near(active(ns, 10).n, 11)
    end)

    scenario("macros reject later UI scale changes", function(ns, A, T, c, mouse, aim, click)
        ns.db.areas.thrown = true
        A.Pressed(4054, nil, "cursor")
        UIParent:SetScale(0.5)
        A.Poll()
        A.Camera(c)
        event("SUCCEEDED", 4054)
        eq(next(T.active), nil)
    end)

    scenario("a late camera cannot project after a map change", function(ns, A, T, c, mouse, aim, click)
        aim(4054, 4358, true) click(4, 2)
        event("SUCCEEDED", 4054)
        A.Camera(c, 3)
        eq(next(T.active), nil)
    end)

    scenario("a long cast retains the click until impact and starts the timer then", function(ns, A, T, c, mouse, aim, click)
        for _, id in ipairs({ 2120, 1122, 4054 }) do
            local ends = GetTime() + 3
            UnitCastingInfo = function() return "Cast", nil, nil, nil, ends * 1000, nil, nil, nil, id end
            aim(id, id == 4054 and 4358 or nil, true)
            click(11, -3)
            event("START", id)
            A.Poll() A.Camera(c)
            eq(active(ns, id), nil)
            mouse.x, mouse.y = 0, 0
            M.Advance(3.1)
            A.Poll()
            eq(active(ns, id), nil)
            event("SUCCEEDED", id)
            local r = active(ns, id)
            near(r.n, 11) near(r.w, -3)
            near(r.expires, GetTime() + ns.AREAS[id].dur + (id == 4054 and math.sqrt(130) / 14 or 0))
        end
    end)

    scenario("duplicate success during the next targeting session leaves the cursor alone", function(ns, A, T, c, mouse, aim, click)
        for _, id in ipairs({ 10, 4054, 13813 }) do
            aim(id) click(4, 7)
            event("SUCCEEDED", id, "old")
            aim(id)
            event("SUCCEEDED", id, "old")
            M.Advance(0.06) A.Poll()
            check(A.hand and A.hand.on, "lost aim")
            click(11, 3)
            event("SUCCEEDED", id, "new")
            near(active(ns, id).n, 11)
        end
    end)

    scenario("a stalled frame after release does not discard a calibrated click", function(ns, A, T, c, mouse, aim, click)
        for _, id in ipairs({ 13813, 4054 }) do
            aim(id, id == 4054 and 4358 or nil)
            click(13, 2)
            M.Advance(0.32)
            event("SUCCEEDED", id)
            near(active(ns, id).n, 13)
        end
    end)

    scenario("an invalid click with a persistent reticle is never reused", function(ns, A, T, c, mouse, aim, click)
        aim(4054, 4358)
        click(8, -2)
        mouse.on = true
        M.Advance(0.32)
        A.Poll()
        mouse.on = false
        A.Poll()
        event("SUCCEEDED", 4054)
        eq(active(ns, 4054), nil)
    end)

    -- The game takes the place when the button is let go. Every aimed spell of every class, and what they all throw.
    local aimed = { { 10 }, { 2120 }, { 5740 }, { 1122 }, { 16914 }, { 1510 }, { 1543 }, { 13813 }, { 1725 },
        { 4054, 4358 }, { 4064, 4360 }, { 4068, 4390 }, { 17291, 13180 } }
    local function down(mouse, c, ns, n, w)
        mouse.x, mouse.y = ns.Ground.Project(c, n, w, 0)
        M.FireEvent("GLOBAL_MOUSE_DOWN", "LeftButton")
        M.mouse.LeftButton = true
        CameraOrSelectOrMoveStart()
    end
    local function wait(A, c, seconds)
        for _ = 1, math.floor(seconds * 50 + 0.5) do
            M.Advance(0.02)
            A.Poll()
            A.Camera(c)
        end
    end
    local function up(mouse, c, ns, n, w, still)
        if n then mouse.x, mouse.y = ns.Ground.Project(c, n, w, 0) end
        M.mouse.LeftButton = nil
        CameraOrSelectOrMoveStop() -- before or after the event, both must do
        M.FireEvent("GLOBAL_MOUSE_UP", "LeftButton")
        mouse.on = still or false
    end
    local function answer(id)
        UnitChannelInfo = function()
            if ({ [10] = 1, [5740] = 1, [16914] = 1, [1510] = 1 })[id] then return "Channel", nil, nil, nil, (GetTime() + 5) * 1000, nil, nil, id end
        end
        event("SUCCEEDED", id, "release")
    end

    scenario("the point is where the button is let go, however long it was held", function(ns, A, T, c, mouse, aim)
        for _, s in ipairs(aimed) do
            for _, held in ipairs({ 0.02, 0.2, 0.26, 1.4, 5 }) do
                local id = s[1]
                aim(id, s[2])
                down(mouse, c, ns, 6, -3)
                wait(A, c, held)
                up(mouse, c, ns, 13, 4)
                mouse.x, mouse.y = 40, 900 -- the mouse goes on after the click
                M.Advance(0.02)
                A.Poll()
                eq(active(ns, id), nil, id)
                M.Advance(0.3) -- the server's answer
                answer(id)
                local r = active(ns, id)
                check(r, id .. " held " .. held .. ": no circle")
                near(r.n, 13) near(r.w, 4)
                eq(A.last.how, "seen")
                T.Clear()
            end
        end
    end)

    scenario("running while the button is down: the circle is measured from where you let it go", function(ns, A, T, c, mouse, aim)
        for _, id in ipairs({ 10, 1510, 5740, 13813 }) do
            M.positions.player = { 0, 0, 1 }
            aim(id)
            down(mouse, c, ns, 9, 2)
            M.positions.player = { 2.5, -1, 1 }
            wait(A, c, 0.36)
            up(mouse, c, ns)
            A.Poll()
            answer(id)
            near(active(ns, id).n, 11.5) near(active(ns, id).w, 1)
            T.Clear()
        end
        M.positions.player = { 0, 0, 1 }
    end)

    scenario("a release that cannot be measured keeps the point of the press", function(ns, A, T, c, mouse, aim)
        for _, why in ipairs({ "no new camera", "hidden cursor", "right button", "zoom", "sky" }) do
            aim(4054, 4358)
            local get = GetCursorPosition
            M.Advance(why == "no new camera" and 0.2 or 0.01)
            down(mouse, c, ns, 10, 3)
            near(A.hand.click.n, 10)
            M.Advance(0.1)
            mouse.x = mouse.x + 150 -- measured in spite of all, the release would land somewhere else
            if why == "hidden cursor" then GetCursorPosition = function() return M.Secret(), M.Secret() end
            elseif why == "right button" then TurnOrActionStart()
            elseif why == "zoom" then M.zoom = M.zoom + 3
            elseif why == "sky" then mouse.x, mouse.y = 960, 1079 end
            up(mouse, c, ns)
            A.Poll()
            GetCursorPosition = get
            answer(4054)
            check(active(ns, 4054), why)
            near(active(ns, 4054).n, 10) near(active(ns, 4054).w, 3)
            T.Clear()
        end
    end)

    scenario("a slow click whose release cannot be measured shows nothing instead of an old place", function(ns, A, T, c, mouse, aim)
        aim(4054, 4358)
        down(mouse, c, ns, 10, 3)
        wait(A, c, 0.6)
        M.zoom = M.zoom + 3
        up(mouse, c, ns)
        A.Poll()
        M.zoom = M.zoom + 3 -- and the camera goes on moving
        A.Poll()
        A.Camera(c)
        answer(4054)
        eq(active(ns, 4054), nil)
    end)

    scenario("a camera found only after the release still gives its point", function(ns, A, T, c, mouse, aim)
        for _, s in ipairs(aimed) do
            local id = s[1]
            aim(id, s[2], true)
            down(mouse, c, ns, 6, -3)
            M.Advance(0.7)
            A.Poll()
            up(mouse, c, ns, 12, 5)
            mouse.x, mouse.y = 40, 900
            A.Poll()
            answer(id)
            eq(active(ns, id), nil)
            A.Camera(c)
            near(active(ns, id).n, 12) near(active(ns, id).w, 5)
            eq(A.last.how, "late")
            T.Clear()
        end
    end)

    scenario("out of range or a dragged camera: the reticle stays and only the next click counts", function(ns, A, T, c, mouse, aim)
        for _, s in ipairs(aimed) do
            local id = s[1]
            aim(id, s[2])
            down(mouse, c, ns, 6, -3)
            wait(A, c, 0.3)
            up(mouse, c, ns, 20, 9, true)
            wait(A, c, 0.5)
            eq(active(ns, id), nil)
            down(mouse, c, ns, 7, 1)
            wait(A, c, 0.08)
            up(mouse, c, ns, 7.5, 1.5)
            A.Poll()
            answer(id)
            near(active(ns, id).n, 7.5) near(active(ns, id).w, 1.5)
            T.Clear()
            -- and if the reticle is given up instead, nothing is left behind for the next cast
            aim(id, s[2])
            down(mouse, c, ns, 6, -3)
            up(mouse, c, ns, 6, -3, true)
            wait(A, c, 0.5)
            mouse.on = false
            A.Poll()
            check(not (A.click and A.click.n), "point left behind")
            A.click = nil
        end
    end)

    scenario("the button that picks the spell on the bar is not a click on the ground", function(ns, A, T, c, mouse, aim)
        -- let go before the reticle is there: nothing begins
        ns.db.areas.blizzard = true
        mouse.on = true
        M.actions[1] = { "spell", 10 }
        UseAction(1)
        M.FireEvent("GLOBAL_MOUSE_UP", "LeftButton")
        eq(A.hand, nil)
        A.Poll()
        A.Camera(c)
        -- bars that cast on the way down: it is let go with the reticle already up
        mouse.x, mouse.y = 900, 40
        M.FireEvent("GLOBAL_MOUSE_UP", "LeftButton")
        wait(A, c, 0.4)
        down(mouse, c, ns, 9, -4)
        up(mouse, c, ns)
        A.Poll()
        answer(10)
        near(active(ns, 10).n, 9) near(active(ns, 10).w, -4)
        T.Clear()
        aim(10)
        M.FireEvent("GLOBAL_MOUSE_UP", "LeftButton")
        wait(A, c, 0.4)
        mouse.on = false -- ESC
        A.Poll()
        answer(10)
        eq(active(ns, 10), nil)
    end)

    scenario("the right button cancels when it goes down, not when it comes up", function(ns, A, T, c, mouse, aim)
        aim(10)
        down(mouse, c, ns, 9, -4)
        M.FireEvent("GLOBAL_MOUSE_UP", "RightButton")
        check(A.hand.click)
        up(mouse, c, ns)
        M.FireEvent("GLOBAL_MOUSE_UP", "RightButton")
        A.Poll()
        answer(10)
        near(active(ns, 10).n, 9)
        T.Clear()
        aim(10)
        down(mouse, c, ns, 9, -4)
        M.FireEvent("GLOBAL_MOUSE_DOWN", "RightButton")
        eq(A.hand.click, nil)
        mouse.on = false
        A.Poll()
        eq(A.click, nil)
        M.FireEvent("GLOBAL_MOUSE_UP", M.Secret())
    end)

    scenario("press and release are both recorded and reviewed as one throw", function(ns, A, T, c, mouse, aim)
        ns.RecorderModule.Start("60")
        aim(4064, 4360)
        down(mouse, c, ns, 6, -3)
        wait(A, c, 0.1)
        up(mouse, c, ns, 12, 5)
        A.Poll()
        M.Advance(0.3)
        answer(4064)
        local events, count = {}, {}
        for _, e in ipairs(AoEKingDB.diag.events) do events[e[2]], count[e[2]] = e, (count[e[2]] or 0) + 1 end
        eq(count.aimClick, 1) eq(count.aimUp, 1) eq(count.aimProjection, 2) eq(count.aimResult, 1)
        eq(events.aimClick[15], false)
        near(events.aimUp[15], 0.1)
        near(events.aimResult[14], events.aimProjection[4])
        local rows = assert(loadfile("tools/aim_review.lua"))(AoEKingDB.diag, 1920, 1080)
        eq(#rows, 1)
        local x, y = ns.Ground.Project(c, 12, 5, 0)
        near(rows[1].x, x, 0.01) near(rows[1].y, 1080 - y, 0.01)
    end)

    scenario("sizes come from the text of each item, except the one whose text is wrong", function(ns, A, T)
        for _, s in ipairs({ { 17291, 10, 5 }, { 4054, 5, 5 }, { 12421, 8, 8 }, { 4064, 4, 4 }, { 4064, 30, 3 } }) do
            M.spells[s[1]] = { name = "Thrown", icon = 1, desc = "Damage to all targets in a " .. s[2] .. " yard radius." }
            T.ForgetTextRadii()
            eq(T.DefaultRadius(s[1]), s[3], s[1])
            M.spells[s[1]] = nil
        end
    end)

    scenario("an item the addon does not know has no flight time to add", function(ns, A, T, c, mouse, aim)
        M.spells[999001] = { name = "New Bomb", icon = 1, desc = "Hits everything in a 6 yard radius." }
        local spell = C_Item and C_Item.GetItemSpell
        C_Item = C_Item or {}
        C_Item.GetItemSpell = function(item) if item == 888001 then return "New Bomb", 999001 end end
        ns.db.areas.thrown, mouse.on = true, true
        M.actions[1] = { "item", 888001 }
        UseAction(1)
        A.Poll()
        A.Camera(c)
        down(mouse, c, ns, 9, 4)
        up(mouse, c, ns)
        A.Poll()
        answer(999001)
        C_Item.GetItemSpell, M.spells[999001] = spell, nil
        local r = active(ns, 999001)
        eq(r.radius, 6) near(r.n, 9) near(r.expires, GetTime() + 3)
    end)
end

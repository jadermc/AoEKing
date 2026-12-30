-- Aimed spells while the view and the character move, with the camera measured from the game's marker, picture by picture.
-- As in the game, the marker read now still shows the picture before; position and facing are the ones of now.
-- The spot to hit comes from the picture on the screen and the geometry in this file, never from the addon's own.
return function(test, setup, M, truth, eq, check, navSync)
    local FOCUS = 540 / math.tan(math.rad(27))
    local FIELDS = { "SpellIsTargeting", "GetCursorPosition", "UnitChannelInfo" }

    local function scenario(title, fps, fn)
        test(("aim motion: %s, %d fps"):format(title, fps), function()
            local navOn, zoom, facing, mounted = M.navOn, M.zoom, M.facing, M.mounted
            local yaw, pitch, ht, dist = truth.yaw, truth.pitch, truth.ht, truth.dist
            local old = {}
            for _, k in ipairs(FIELDS) do old[k] = _G[k] end
            local ok, err = pcall(function()
                M.mounted = false
                local ns = setup()
                M.navOn, M.zoom, M.facing = true, 18, 0.3
                truth.yaw, truth.pitch, truth.ht, truth.dist = 0.3, math.rad(35), 1.8, nil
                M.positions.player = { 0, 0, 1 }
                ns.db.areas.thrown, ns.db.areas.blizzard = true, true
                ns.Ground.Apply()

                -- view: the mouse turns only the camera. turn: the keys turn character and camera. In radians a second.
                local S = { x = 900, y = 480, view = 0, turn = 0, run = 0 }
                local targeting, last = false, nil
                SpellIsTargeting = function() return targeting end
                GetCursorPosition = function() return S.x, S.y end
                UnitChannelInfo = function() end
                local function picture()
                    return { n = M.positions.player[1], w = M.positions.player[2], yaw = truth.yaw, pitch = truth.pitch }
                end
                local function step(part)
                    M.facing = M.facing + part * S.turn / fps
                    M.positions.player = { M.positions.player[1] + part * S.run / fps, M.positions.player[2], 1 }
                end
                function S.wait(seconds)
                    for _ = 1, math.max(1, math.floor(seconds * fps + 0.5)) do
                        step(1)
                        truth.yaw = truth.yaw + (S.view + S.turn) / fps
                        local now, seen = picture(), last or picture()
                        truth.yaw, truth.pitch = seen.yaw, seen.pitch
                        navSync(seen.n, seen.w)
                        truth.yaw, truth.pitch = now.yaw, now.pitch
                        last = now
                        M.Advance(1 / fps)
                        M.Update(AoEKingGround, 1 / fps)
                    end
                end
                -- The level ground under the mouse, in the picture the player is looking at.
                local function under()
                    local x, y = (S.x - 960) / FOCUS, (S.y - 540) / FOCUS
                    local ca, sa = math.cos(last.yaw), math.sin(last.yaw)
                    local cp, sp = math.cos(last.pitch), math.sin(last.pitch)
                    local front = (cp * truth.ht + y * (M.zoom + sp * truth.ht)) / (sp - y * cp)
                    local right = x * (M.zoom + cp * front + sp * truth.ht)
                    return last.n + ca * front + sa * right, last.w + sa * front - ca * right
                end
                function S.aim(id, item)
                    targeting = true
                    M.actions[1] = { item and "item" or "spell", item or id }
                    UseAction(1)
                end
                function S.press()
                    M.FireEvent("GLOBAL_MOUSE_DOWN", "LeftButton")
                    M.mouse.LeftButton = true
                    CameraOrSelectOrMoveStart()
                end
                -- ahead: the game has already moved the character for the next picture when the event comes.
                function S.letGo(ahead)
                    local n, w = under()
                    if ahead then step(1) end
                    M.mouse.LeftButton = nil
                    M.FireEvent("GLOBAL_MOUSE_UP", "LeftButton")
                    if ahead then step(-1) end
                    CameraOrSelectOrMoveStop()
                    targeting = false
                    return n, w
                end
                function S.expect(id, n, w, limit)
                    local reg = ns.Tracker.active[ns.AREAS[id].slot]
                    check(reg, "no circle: " .. tostring(ns.Aim.click and ns.Aim.click.lost))
                    local off = math.sqrt((reg.n - n) ^ 2 + (reg.w - w) ^ 2)
                    check(off < limit, ("the circle is %.2f yd off"):format(off))
                end
                -- Hold the button for a while, with the mouse somewhere else at the end.
                function S.throw(limit, moving, rest, ahead)
                    S.aim(4054, 4358)
                    S.wait(1.5)
                    S.press()
                    for k, v in pairs(moving) do S[k] = v end
                    S.wait(0.8)
                    if rest then
                        for k in pairs(moving) do S[k] = 0 end
                        S.wait(rest)
                    end
                    S.x, S.y = 1150, 650
                    local n, w = S.letGo(ahead)
                    S.wait(0.4)
                    for k in pairs(moving) do S[k] = 0 end
                    S.wait(0.6)
                    M.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "g", 4054)
                    S.expect(4054, n, w, limit)
                end
                fn(S)
                eq(#ns.log, 0, table.concat(ns.log, " | "))
            end)
            M.mouse = {}
            M.navOn, M.zoom, M.facing, M.mounted = navOn, zoom, facing, mounted
            truth.yaw, truth.pitch, truth.ht, truth.dist = yaw, pitch, ht, dist
            for _, k in ipairs(FIELDS) do _G[k] = old[k] end
            if not ok then error(err, 0) end
        end)
    end

    local HALF_TURN = math.pi -- a second, as with the turn keys
    for _, fps in ipairs({ 144, 60, 30, 15 }) do
        scenario("view dragged with the button down, let go at rest", fps, function(S) S.throw(0.1, { view = 1.5 }, 0.2) end)
        scenario("let go while the view still turns", fps, function(S) S.throw(0.1, { view = 1.5 }) end)
        scenario("let go on the run", fps, function(S) S.throw(0.1, { run = 7 }) end)
        scenario("let go while the character turns", fps, function(S) S.throw(0.1, { turn = HALF_TURN }) end)
        scenario("let go while turning on the run", fps, function(S) S.throw(0.1, { turn = HALF_TURN, run = 7 }) end)
    end
    -- One picture late: at worst the way of the character, and of the aimed spot around it, in that picture.
    for _, row in ipairs({ { 144, 0.4 }, { 60, 0.8 }, { 30, 1.5 } }) do
        local fps, limit = row[1], row[2]
        scenario("on the run, character one picture ahead", fps, function(S) S.throw(limit / 2, { run = 7 }, nil, true) end)
        scenario("turning, character one picture ahead", fps, function(S) S.throw(limit, { turn = HALF_TURN }, nil, true) end)
    end
    for _, pictures in ipairs({ 1, 3, 12 }) do
        scenario(("first throw after a login, clicked after %d picture(s)"):format(pictures), 60, function(S)
            S.aim(4054, 4358)
            S.wait(pictures / 60)
            S.press()
            S.wait(4 / 60)
            local n, w = S.letGo()
            S.wait(1)
            M.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "g", 4054)
            S.expect(4054, n, w, 0.1)
        end)
    end
    scenario("five Blizzards in a row", 60, function(S)
        for i = 1, 5 do
            S.aim(10)
            S.x, S.y = 700 + 90 * i, 640 - 40 * i
            S.wait(0.2)
            S.press()
            S.wait(0.08)
            S.x = S.x + 25
            local n, w = S.letGo()
            S.wait(0.1)
            M.FireEvent("UNIT_SPELLCAST_CHANNEL_START", "player", "b" .. i, 10)
            M.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "b" .. i, 10)
            S.expect(10, n, w, 0.1)
        end
    end)
end

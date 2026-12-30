-- Exercise the actual drawing objects, including hot changes smaller than the pixel cache tolerance.
return function(test, setup, M, truth, cast, frames, eq, check, near)
    local strengths = { 0.01, 0.02, 0.025, 0.03 }

    local function audit(name, run)
        test("independent beta4: " .. name, function()
            local y, p, h, dist = truth.yaw, truth.pitch, truth.ht, truth.dist
            local mounted, targeting, position = M.mounted, SpellIsTargeting, GetCursorPosition
            truth.yaw, truth.pitch, truth.ht, truth.dist = 0.3, math.rad(35), nil, nil
            M.mounted = false
            local ok, why = pcall(run)
            M.mounted, SpellIsTargeting, GetCursorPosition = mounted, targeting, position
            truth.yaw, truth.pitch, truth.ht, truth.dist = y, p, h, dist
            if not ok then error(why, 0) end
        end)
    end

    local expectedAlpha = { [0.01] = 0.30, [0.02] = 0.45, [0.025] = 0.60, [0.03] = 0.75 }
    local function visibleEdge(d, setting, where)
        local alpha = expectedAlpha[setting]
        check(d, where .. " missing")
        check(not (d.disc and d.disc:IsShown()), where .. " disc")
        if d.fillTexture and d.fillTexture.IsShown then
            check(not d.fillTexture:IsShown(), where .. " fill")
        else
            for _, cell in ipairs(d.fillTexture or {}) do
                check(not cell:IsShown(), where .. " grid cell")
            end
        end
        local count = 0
        local function edge(piece)
            if piece and piece.IsShown and piece:IsShown() then
                near(piece._color[4] * piece:GetAlpha(), alpha, 1e-8, where .. " alpha")
                local rgb = piece._color
                near(math.max(rgb[1], rgb[2], rgb[3]), 1, 1e-8, where .. " peak")
                check(math.min(rgb[1], rgb[2], rgb[3]) >= 0.2, where .. " color")
                count = count + 1
            end
        end
        edge(d.ring)
        edge(d.outline)
        for _, line in ipairs(d.lines or {}) do edge(line) end
        check(count > 0, where .. " has no visible edge")
    end

    audit("the player sees a named edge strength even in diagnostics", function()
        local ns = setup()
        for _, level in ipairs(ns.OPACITY_LEVELS) do
            ns.db.ground.opacity = level.value
            local report = ns.DiagnosticReport()
            check(report:find("edge=" .. ns.L[level.key], 1, true))
            check(not report:find("opacity=", 1, true))
        end
    end)

    audit("overlapping totems inside and outside keep the selected border on ground and radar", function()
        local ns = setup({ radar = true })
        M.navOn, M.facing, M.zoom = true, 0.2, 18
        ns.db.ground.smooth = false
        -- Stale settings must not revive a fill, suppress the border or provide a fifth level.
        ns.db.fill, ns.db.ground.plateFill, ns.db.ground.outline = 1, 1, false
        ns.db.colors[1][4], ns.db.colors[2][4] = 0.1, 0.5
        M.positions.player = { 11, 1, 1 }
        cast(1, 8190)
        cast(2, 8160)
        M.positions.player = { 0, 0, 1 }
        frames(90, 60)
        eq(ns.Ground._mode, "nav")
        for _, level in ipairs({ 1, 2, 3, 4, 3, 2, 1 }) do
            local alpha = strengths[level]
            ns.db.ground.opacity = alpha
            frames(4, 60)
            M.Update(ns.Radar.Frame(), 0.1)
            for i = 1, 2 do
                visibleEdge(ns.Ground._drawings["e" .. i], alpha, "ground " .. i)
                visibleEdge(ns.Radar._areas[i], alpha, "radar " .. i)
            end
        end
        eq(#ns.log, 0, table.concat(ns.log, " | "))
    end)

    audit("unmeasurable totem nameplate draws just the ring and accepts small changes", function()
        local ns = setup()
        local g = ns.db.ground
        g.smooth, g.platesAtBase, g.navAnchor, g.style = false, false, "off", "plate"
        M.facing, g.tilt = truth.yaw, math.deg(truth.pitch)
        M.positions.player = { 12, 4, 1 }
        cast(1, 8190)
        M.positions.player = { 0, 0, 1 }
        M.Advance(0.3)
        local plate = M.NewPlate("nameplate13", "Magma Totem", 820, 560, true)
        plate.GetCenter = function() error("measurement restricted") end
        M.FireEvent("NAME_PLATE_UNIT_ADDED", "nameplate13")
        for _, alpha in ipairs(strengths) do
            g.opacity = alpha
            frames(40, 60)
            local d = ns.Ground._drawings.e1
            check(d and d.attached == plate, "nameplate never attached")
            check(d.ring and d.ring:IsShown(), "nameplate ring")
            visibleEdge(d, alpha, "nameplate")
        end
        eq(#ns.log, 0, table.concat(ns.log, " | "))
    end)

    audit("only four border strengths survive import and each round-trips", function()
        local ns = setup()
        eq(#ns.OPACITY_LEVELS, #strengths)
        local allowed = {}
        for i, alpha in ipairs(strengths) do
            allowed[alpha] = true
            eq(ns.OPACITY_LEVELS[i].value, alpha)
            ns.db.ground.opacity = alpha
            local copy = ns.Profile.Export()
            ns.Profile.Restore()
            check(ns.Profile.Import(copy))
            eq(ns.db.ground.opacity, alpha, "round-trip " .. i)
        end
        for _, v in ipairs({ -3, 0, 0.022, 0.999 }) do
            ns.Profile.Import("AOEK2:ground.opacity=" .. v .. ";ground.outline=n;ground.plateFill=1;fill=1")
            check(allowed[ns.db.ground.opacity], "free opacity after import " .. v)
        end
    end)

    audit("throw uses the clicked location and the item radius, then releases the marker", function()
        local ns = setup()
        local spell = 12421
        local area = ns.AREAS[spell]
        eq(ns.db.areas.thrown, false, "opt in")
        ns.db.areas.thrown, ns.db.ground.opacity = true, strengths[3]
        M.navOn, M.facing, M.zoom = true, 0.2, 18
        local aiming = true
        SpellIsTargeting = function() return aiming end
        M.actions[1] = { "item", 10514 }
        UseAction(1)
        frames(90, 60)
        eq(ns.Tracker.active[area.slot], nil, "no throw before click")
        eq(ns.Ground._mode, "nav")
        local x, y = ns.Ground.Project(ns.Ground._lastBase, 12, 3, 0)
        local s = UIParent:GetEffectiveScale()
        GetCursorPosition = function() return x * s, y * s end
        M.FireEvent("GLOBAL_MOUSE_DOWN", "LeftButton")
        aiming = false
        GetCursorPosition = function() return 120, 130 end
        M.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "bomb", spell)
        frames(10, 60)
        local r = ns.Tracker.active[area.slot]
        check(r, "confirmed throw")
        near(r.n, 12, 0.15, "north")
        near(r.w, 3, 0.15, "west")
        eq(r.radius, 8)
        visibleEdge(ns.Ground._drawings["e" .. area.slot], strengths[3], "throw")
        frames(240, 60)
        eq(ns.Tracker.active[area.slot], nil, "throw expired")
        check(not ns.Nav.state.ours, "marker released")
        eq(#ns.log, 0, table.concat(ns.log, " | "))
    end)
end

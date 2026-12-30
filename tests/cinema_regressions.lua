-- Exercise the real welcome button and graphics settings with the WoW mock.
return function(test, setup, M, current, eq, truthy, near)
    local function open()
        local ns = setup()
        ns.Config.Open("welcome")
        M.cvars.Contrast, M.cvars.Brightness = "50", "50"
        M.cvars.ResampleAlwaysSharpen, M.cvars.ResampleSharpness = "0", "-1"
        M.cvars.specular, M.cvars.reflectionMode = "0", "1"
        M.cvars.assaoShadowMult, M.cvars.bloomEnable, M.cvars.bloomUserMult = "1.1", "0", "0.3"
        M.cvars.Gamma, M.cvars.graphicsSSAO, M.cvars.graphicsShadowQuality = "1", "1", "2"
        AoEKingDB.cinemaLevel = nil
        return ns.Cinema, ns.Config._cinema, ns.Config._pages.welcome.art
    end

    test("cinema: one localized welcome toggle changes the artwork and reuses the layer", function()
        local f, b, art = open()
        local ns = current()
        ns.Config._languageRows.ptBR:Click()
        eq(b.caption._text, "NÃO CLIQUE AQUI (expedimental)")
        eq(b.status._text, ns.L.CINEMA_OFF)
        local unlit = art._texture
        b:Click()
        truthy(f.active and f.layer:IsShown())
        truthy(art._texture:find("campfire-lit", 1, true))
        eq(b.status._text, ns.L.CINEMA_ON)
        local layer = f.layer
        eq(layer._calls.EnableMouse[1], false)
        eq(layer._calls.SetFrameStrata[1], "BACKGROUND")
        ns.Config._languageRows.deDE:Click()
        eq(b.status._text, ns.L.CINEMA_ON)
        b:Click()
        eq(art._texture, unlit)
        truthy(not layer:IsShown())
        b:Click()
        eq(f.layer, layer)
        ns.Restore()
        eq(f.active, false)
        eq(#ns.log, 0)
    end)

    test("cinema: restore all changed CVars except player edits", function()
        local f, b = open()
        local original = {}
        for k,v in pairs(M.cvars) do original[k] = v end
        b:Click()
        eq(M.cvars.Contrast, "54")
        eq(M.cvars.Gamma, "1.08")
        eq(M.cvars.graphicsSSAO, "1")
        eq(M.cvars.reflectionMode, "3")
        eq(M.cvars.ResampleAlwaysSharpen, "1")
        eq(M.cvars.cameraFov, original.cameraFov)
        eq(M.cvars.showInGameNavigation, original.showInGameNavigation)
        M.cvars.Brightness = "45"
        b:Click()
        eq(AoEKingDB.cinemaRestore, nil)
        for k,v in pairs(original) do eq(M.cvars[k], k == "Brightness" and "45" or v, k) end
    end)

    test("cinema: dungeon transitions preserve the effect and raid entry stops it", function()
        local f, b = open()
        current().Config._languageRows.ptBR:Click()
        eq(current().Config._nick._text, "by Muumuuhummuh Bonebreaker")
        truthy(not b.warning:IsShown())
        b:Click()
        local saved = AoEKingDB.cinemaRestore
        M.instance, M.instanceType, M.combat = true, "party", true
        M.FireEvent("PLAYER_ENTERING_WORLD")
        M.FireEvent("ZONE_CHANGED_NEW_AREA")
        truthy(f.active and f.layer:IsShown() and b.warning:IsShown())
        eq(b.status._text, "ON")
        eq(b.warning._text, "(filtro DLSS 5, seu fps pode cair)")
        eq(AoEKingDB.cinemaRestore, saved)
        M.combat = false
        b:Click()
        truthy(not f.active and not b.warning:IsShown())
        eq(M.cvars.Contrast, "50")
        b:Click()
        truthy(f.active)
        M.instance = false
        M.FireEvent("PLAYER_ENTERING_WORLD")
        truthy(f.active)
        M.instance, M.instanceType = true, "raid"
        M.FireEvent("PLAYER_ENTERING_WORLD")
        truthy(not f.active)
        b:Click()
        truthy(not f.active)
        M.instance, M.instanceType = false, nil
        eq(#current().log, 0)
    end)

    test("cinema: no activation in combat or unknown instances, deferred restoration after combat", function()
        local f, b = open()
        M.combat = true
        b:Click()
        eq(f.active, false)
        M.combat, M.instance = false, true
        b:Click()
        eq(f.active, false)
        eq(AoEKingDB.cinemaRestore, nil)
        M.instance = false
        b:Click()
        M.combat, M.instance = true, true
        M.FireEvent("PLAYER_ENTERING_WORLD")
        eq(f.active, false)
        truthy(not f.layer:IsShown())
        eq(b.status._text, current().L.CINEMA_PENDING)
        M.combat = false
        M.FireEvent("PLAYER_REGEN_ENABLED")
        eq(AoEKingDB.cinemaRestore, nil)
        eq(M.cvars.Contrast, "50")
        eq(b.status._text, current().L.CINEMA_OFF)
    end)

    test("cinema: no SDR adjustments in HDR, unsupported settings and stronger preferences preserved", function()
        local f, b = open()
        M.cvars.HDROutput, M.cvars.ResampleSharpness = "1", "0.1"
        M.cvars.assaoShadowMult, M.cvars.specular, M.cvars.bloomEnable = "3", nil, M.Secret()
        local secret = M.cvars.bloomEnable
        b:Click()
        truthy(f.active)
        eq(M.cvars.Contrast, "50")
        eq(M.cvars.Brightness, "50")
        eq(M.cvars.Gamma, "1")
        eq(M.cvars.ResampleSharpness, "0.1")
        eq(M.cvars.assaoShadowMult, "3")
        eq(M.cvars.specular, nil)
        eq(M.cvars.bloomEnable, secret)
        M.FireEvent("PLAYER_LOGOUT")
        eq(AoEKingDB.cinemaRestore, nil)
        eq(M.cvars.reflectionMode, "1")
    end)

    test("cinema: blocked restores survive until login, only known numeric settings are written", function()
        local f, b = open()
        b:Click()
        local original = SetCVar
        SetCVar = function(k, v)
            if k == "Contrast" then error("blocked") end
            original(k, v)
        end
        b:Click()
        b:Click()
        SetCVar = original
        truthy(not f.active and AoEKingDB.cinemaRestore.Contrast)
        AoEKingDB.cinemaRestore.cameraFov = {before=75, applied=90}
        AoEKingDB.cinemaRestore.Brightness = {before=999, applied=50}
        M.FireEvent("PLAYER_LOGIN")
        eq(AoEKingDB.cinemaRestore, nil)
        eq(M.cvars.Contrast, "50")
        eq(M.cvars.Brightness, "50")
        eq(M.cvars.cameraFov, "90")
    end)

    test("cinema: day, interior and night grades crossfade without changing the camera", function()
        local f, b = open()
        local indoor, hour = false, 12
        local time, inside = GetGameTime, IsIndoors
        GetGameTime = function() return hour, 0 end
        IsIndoors = function() return indoor end
        b:Click()
        local l = f.layer
        eq(l.grade._calls.SetBlendMode[1], "MOD")
        M.Update(l, 1.9)
        local day, dayRim = l.grade._color, l.rim._color[4]
        indoor = true
        M.Update(l, 0.2)
        M.Update(l, 1.7)
        local warm = l.grade._color
        hour, indoor = 23, false
        M.Update(l, 2)
        M.Update(l, 1)
        GetGameTime, IsIndoors = time, inside
        local night, nightRim = l.grade._color, l.rim._color[4]
        -- warm light loses red, night loses blue, no layer lifts the blacks
        truthy(warm[1] < warm[3] and night[3] < night[1])
        truthy(day[1] <= 1 and day[2] <= 1 and day[3] <= 1)
        truthy(nightRim > dayRim)
        eq(l.rim._color[1] < 0.05 and l.rim._color[2] < 0.05, true)
        near(M.zoom, 15)
        b:Click()
    end)

    test("cinema: 2x, 5x and 8x appear under ON, grow stronger and restore the original settings", function()
        local f, b = open()
        local original = {}
        for k, v in pairs(M.cvars) do original[k] = v end
        truthy(not b.levelRow:IsShown())
        b:Click()
        truthy(b.levelRow:IsShown())
        eq(f.Level(), 2)
        eq(b.levels[2].edge.role, "ok")
        local hour = 23
        local time = GetGameTime
        GetGameTime = function() return hour, 0 end
        local function settle() M.Update(f.layer, 2) M.Update(f.layer, 1) end
        local function measure()
            settle()
            local g, rim = f.layer.grade._color, f.layer.rim._color[4]
            return { contrast = tonumber(M.cvars.Contrast), gamma = tonumber(M.cvars.Gamma),
                sharp = tonumber(M.cvars.ResampleSharpness), ao = tonumber(M.cvars.assaoShadowMult),
                bloom = tonumber(M.cvars.bloomUserMult), blue = g[3], rim = rim }
        end
        local two = measure()
        b.levels[5]:Click()
        eq(AoEKingDB.cinemaLevel, 5)
        eq(b.levels[5].edge.role, "ok")
        eq(b.levels[2].edge.role, "cardEdge")
        local five = measure()
        b.levels[8]:Click()
        local eight = measure()
        for _, k in ipairs({ "contrast", "gamma", "ao", "bloom", "rim" }) do
            truthy(two[k] < five[k] and five[k] < eight[k], k)
        end
        truthy(two.sharp > five.sharp and five.sharp > eight.sharp)
        truthy(two.blue > five.blue and five.blue > eight.blue)
        eq(M.cvars.Brightness, "50")  -- beta15: never changed
        eq(M.cvars.Contrast, "61")
        eq(M.cvars.graphicsSSAO, "3")
        eq(M.cvars.graphicsShadowQuality, "4")
        -- back to 2x puts the untouched values back, the log keeps the player's originals
        b.levels[2]:Click()
        eq(M.cvars.Brightness, "50")
        eq(M.cvars.graphicsSSAO, "1")
        eq(M.cvars.Contrast, "54")
        eq(AoEKingDB.cinemaRestore.Contrast.before, 50)
        -- a player edit while on wins over later strength changes
        b.levels[5]:Click()
        M.cvars.Contrast = "40"
        b.levels[8]:Click()
        eq(M.cvars.Contrast, "40")
        -- strength changes in combat move the layers now and the settings after combat
        M.combat = true
        b.levels[2]:Click()
        eq(M.cvars.Gamma, "1.3")
        M.combat = false
        M.FireEvent("PLAYER_REGEN_ENABLED")
        eq(M.cvars.Gamma, "1.08")
        b:Click()
        truthy(not b.levelRow:IsShown())
        eq(AoEKingDB.cinemaRestore, nil)
        for k, v in pairs(original) do eq(M.cvars[k], k == "Contrast" and "40" or v, k) end
        -- the choice is kept for the account
        b.levels[8]:Click()
        b:Click()
        eq(f.Level(), 8)
        eq(b.levels[8].edge.role, "ok")
        eq(M.cvars.graphicsSSAO, "3")
        b:Click()
        GetGameTime = time
        eq(#current().log, 0)
    end)

    test("beta6: the nick is small and blue under the language button, in every theme and tab", function()
        local ns = setup()
        ns.Config.Open("welcome")
        local C = ns.Config
        local nick = C._nick
        eq(nick._text, "by Muumuuhummuh Bonebreaker")
        eq(nick._parent, C._languageButton._parent)
        local p, b = nick._points[1], C._languageButton._points[1]
        eq(p[1], "BOTTOMLEFT")
        truthy(p[3] < b[3], "below the language button")
        for _, theme in ipairs(C.THEME_ORDER) do
            C._themeButtons[theme]:Click()
            local c = nick._calls.SetTextColor
            truthy(c and c[3] == 1 and c[3] > c[2] and c[2] > c[1], theme)
        end
        C._nav.shaman:Click()
        truthy(nick:IsShown())
        -- the old credit badge of the Welcome footer is gone
        eq(C._welcomeCredit, nil)
        eq(C._creditBadge, nil)
    end)

    test("beta6: class icons keep their own colors and Misc uses the game's bomb icon", function()
        local ns = setup()
        ns.Config.Open("welcome")
        local count = 0
        for key, b in pairs(ns.Config._nav) do
            count = count + 1
            if key == "misc" then
                eq(b.icon._texture, "Interface\\Icons\\INV_Misc_Bomb_06")
            else
                truthy(b.icon._texture:match("\\Media\\icon%-" .. key .. "$"), key)
                local art = io.open("Media/icon-" .. key .. ".tga", "rb")
                truthy(art, key) art:close()
            end
            local c = b.icon._color
            if c and not b.soon then truthy(c[1] == c[2] and c[2] == c[3], key .. " is not tinted") end
        end
        eq(count, 11)
    end)

    test("beta6: Welcome turns a suggestion into a ready message to copy", function()
        local ns = setup()
        ns.Config.Open("welcome")
        local C = ns.Config
        local fb = C._feedback
        truthy(fb:IsShown() and fb.hint:IsShown())
        eq(fb.hint._text, "Write your suggestion for the next update here")
        -- an empty box only focuses the field, no popup
        fb.send:Click()
        eq(C._feedbackPopup, nil)
        fb.edit:SetText("  more totems\nplease  ")
        fb.edit._scripts.OnTextChanged(fb.edit, true)
        truthy(not fb.hint:IsShown())
        eq(AoEKingDB.feedbackDraft, "  more totems\nplease  ")
        fb.send:Click()
        local popup = C._feedbackPopup
        truthy(popup and popup:IsShown())
        local msg = popup.message.edit:GetText()
        eq(msg, "[AoE King " .. ns.version .. " · SHAMAN · enUS] more totems please")
        eq(popup.url.edit:GetText(), C.FEEDBACK_URL)
        truthy(C.FEEDBACK_URL:find("^https://www%.curseforge%.com/wow/addons/"))
        -- the copy boxes cannot be edited by mistake
        popup.message.edit:SetText("oops")
        popup.message.edit._scripts.OnTextChanged(popup.message.edit, true)
        eq(popup.message.edit:GetText(), msg)
        -- the field is clean again and the draft is gone
        eq(fb.edit:GetText(), "")
        eq(AoEKingDB.feedbackDraft, nil)
        truthy(fb.hint:IsShown())
        popup.close:Click()
        truthy(not popup:IsShown())
        -- other tabs keep the test and restore buttons instead
        C._nav.shaman:Click()
        truthy(not fb:IsShown() and C._testBtn:IsShown())
        -- translated hint, and a half-written idea survives a new session
        C._languageRows.ptBR:Click()
        eq(fb.hint._text, "Escreva aqui sua sugestão para o próximo update")
        AoEKingDB.feedbackDraft = "rascunho"
        local db = AoEKingDB
        ns = setup({ db = db })
        ns.Config.Open("welcome")
        eq(ns.Config._feedback.edit:GetText(), "rascunho")
        truthy(not ns.Config._feedback.hint:IsShown())
    end)

    test("beta15: brightness lowered by beta14 is put back on login", function()
        open()
        eq(M.cvars.Brightness, "50")
        M.cvars.Brightness = "47"
        AoEKingDB.cinemaRestore = { Brightness = { before = 50, applied = 47 } }
        M.FireEvent("PLAYER_LOGIN")
        eq(M.cvars.Brightness, "50")
        eq(AoEKingDB.cinemaRestore, nil)
    end)

    test("beta15: the night stays only slightly warm at every strength", function()
        local f = open()
        for i, c in ipairs(f.PALETTE.night) do
            truthy(c[1] == 1 and c[2] >= 0.97 and c[3] >= 0.92 and c[3] < 1, i)
        end
    end)

    test("beta14: the small window has only On/Off and the four strengths", function()
        local f, b = open()
        local ns = current()
        eq(f.monitor, nil)
        b:Click()
        local m = f.monitor
        truthy(m and m:IsShown())
        eq(m.title._text, "AoE King")
        eq(m._calls.SetMovable[1], true)
        eq(m._calls.RegisterForDrag[1], "LeftButton")
        eq(m._calls.SetClampedToScreen[1], true)
        -- nothing but the name, the X, On/Off and the strengths
        eq(m.rows, nil) eq(m.subtitle, nil) eq(f.MonitorValues, nil)
        eq(m._scripts.OnUpdate, nil)
        eq(m.switch.text._text, "On")
        for _, n in ipairs({ 2, 5, 8, 10 }) do eq(m.levels[n].text._text, n .. "x") end
        truthy(m:GetHeight() < 70 and m:GetWidth() < 300, "small")
        eq(m.levels[2].bg._color[1], 0.25)
        -- a click on 5x in the small window changes the filter at once
        m.levels[5]:Click()
        eq(AoEKingDB.cinemaLevel, 5)
        eq(b.levels[5].edge.role, "ok")
        eq(M.cvars.Contrast, "58")
        eq(m.levels[5].bg._color[1], 0.25)
        truthy(m.levels[2].bg._color[1] < 0.25)
        -- Off restores the game's settings and leaves the window there; On brings the filter back
        m.switch:Click()
        truthy(not f.active and m:IsShown())
        eq(m.switch.text._text, "Off")
        eq(M.cvars.Contrast, "50")
        eq(AoEKingDB.cinemaRestore, nil)
        m.levels[8]:Click()
        eq(AoEKingDB.cinemaLevel, 8)
        eq(M.cvars.Contrast, "50", "a strength chosen while off waits for On")
        m.levels[5]:Click()
        m.switch:Click()
        truthy(f.active and m:IsShown())
        eq(m.switch.text._text, "On")
        eq(M.cvars.Contrast, "58")
        -- dragging saves the place; the X hides it; the next activation shows it again
        m:ClearAllPoints()
        m:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", 300, 500)
        m._scripts.OnDragStop(m)
        local pos = AoEKingDB.cinemaMonitor
        eq(pos[1], "TOPLEFT") eq(pos[2], "BOTTOMLEFT") eq(pos[3], 300) eq(pos[4], 500)
        m.close:Click()
        truthy(not m:IsShown() and f.active)
        b:Click()
        truthy(not m:IsShown() and not f.active)
        b:Click()
        truthy(m:IsShown())
        -- a raid stops the filter and closes the small window
        M.instance, M.instanceType = true, "raid"
        M.FireEvent("PLAYER_ENTERING_WORLD")
        truthy(not f.active and not m:IsShown())
        M.instance, M.instanceType = false, nil
        eq(AoEKingDB.cinemaRestore, nil)
        -- a new session opens the small window where the player left it
        local db = AoEKingDB
        ns = setup({ db = db })
        ns.Config.Open("welcome")
        ns.Config._cinema:Click()
        local p = ns.Cinema.monitor._points[1]
        eq(p[1], "TOPLEFT") eq(p[3], "BOTTOMLEFT") eq(p[4], 300) eq(p[5], 500)
        ns.Cinema.Stop()
        eq(#ns.log, 0)
    end)

    test("beta8: 10x is the strongest step, adds the lens fringe and still restores everything", function()
        local f, b = open()
        local ns = current()
        local original = {}
        for k, v in pairs(M.cvars) do original[k] = v end
        eq(f.LEVELS[#f.LEVELS], 10)
        b:Click()
        truthy(b.levels[10] and b.levelRow:IsShown())
        eq(b.levelRow:GetWidth(), 452)
        local function measure()
            M.Update(f.layer, 2) M.Update(f.layer, 1)
            return { contrast = tonumber(M.cvars.Contrast), gamma = tonumber(M.cvars.Gamma),
                sharp = tonumber(M.cvars.ResampleSharpness), ao = tonumber(M.cvars.assaoShadowMult),
                bloom = tonumber(M.cvars.bloomUserMult), rim = f.layer.rim._color[4],
                red = f.layer.grade._color[1], fringe = f.layer.prism._color[4] }
        end
        b.levels[8]:Click()
        local eight = measure()
        eq(eight.fringe, 0)
        b.levels[10]:Click()
        eq(AoEKingDB.cinemaLevel, 10)
        eq(b.levels[10].edge.role, "ok")
        eq(b.levels[8].edge.role, "cardEdge")
        local ten = measure()
        for _, k in ipairs({ "contrast", "gamma", "ao", "bloom", "rim", "fringe" }) do
            truthy(ten[k] > eight[k], k)
        end
        truthy(ten.sharp < eight.sharp and ten.red < eight.red)
        eq(M.cvars.graphicsSSAO, "4")
        eq(M.cvars.graphicsShadowQuality, "5")
        eq(M.cvars.Brightness, "50")
        eq(M.cvars.Contrast, "64")
        eq(M.cvars.Gamma, "1.45")
        -- beta15 video review: lamps gain a halo at night; blue-gray day haze
        eq(M.cvars.bloomUserMult, "0.8")
        local l = f.layer
        eq(l.haze._color[1], 0.55) eq(l.haze._color[2], 0.62) eq(l.haze._color[3], 0.70)
        -- the fringe is a colour texture under the vignette, never a lifted full-screen tint
        truthy(l.prism._texture:find("\\Media\\cinema%-prism$"))
        eq(l.prism._calls.SetBlendMode, nil)
        local art = assert(io.open("Media/cinema-prism.tga", "rb"))
        local data = art:read("*a")
        art:close()
        local function pixel(col, row)
            local i = 18 + (row * 256 + col) * 4
            return data:byte(i + 3), data:byte(i + 2), data:byte(i + 1), data:byte(i + 4)
        end
        local _, _, _, centre = pixel(128, 64)
        eq(centre, 0)
        local r, g, blue, corner = pixel(0, 0)
        truthy(corner > 200 and r > g and r > blue, "red outside")
        r, g, blue = pixel(128, 0)
        truthy(blue > r and g > r, "cyan inside")
        -- the small window shows 10x
        local m = f.monitor
        eq(m.levels[10].bg._color[1], 0.25)
        truthy(m.levels[8].bg._color[1] < 0.25)
        -- 10x is kept for the account and everything goes back when the filter is off
        b:Click()
        eq(AoEKingDB.cinemaRestore, nil)
        for k, v in pairs(original) do eq(M.cvars[k], v, k) end
        eq(f.Level(), 10)
        b:Click()
        eq(M.cvars.graphicsSSAO, "4")
        b:Click()
        -- an unknown saved strength falls back to 2x
        AoEKingDB.cinemaLevel = 9
        eq(f.Level(), 2)
        eq(#current().log, 0)
    end)
end

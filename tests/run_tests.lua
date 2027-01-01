-- Automated tests of AoE King with the API simulator.
-- Usage (in the project folder): lua5.1 tests/run_tests.lua
package.path = "./tests/?.lua;" .. package.path
local M = require("wow_mock")
local function out(s) io.write(s, "\n") end

local total, failures = 0, {}
local ONLY = os.getenv("ONLY") -- run only the tests whose name contains this text
-- SHARD=2/6 runs every sixth test, starting with the second: six processes side by side cover them all.
local part, parts = (os.getenv("SHARD") or ""):match("^(%d+)/(%d+)$")
local index = 0
local function test(name, fn)
    if ONLY and not name:find(ONLY, 1, true) then return end
    index = index + 1
    if parts and (index - part) % parts ~= 0 then return end
    total = total + 1
    local ok, err = pcall(fn)
    if ok then
        out("  ok   " .. name)
    else
        out("  FAIL " .. name .. "\n        " .. tostring(err))
        failures[#failures + 1] = name
    end
end
local function eq(a, b, msg)
    if a ~= b then error((msg or "") .. " expected=" .. tostring(b) .. " got=" .. tostring(a), 2) end
end
local function near(a, b, tol, msg)
    if type(a) ~= "number" or math.abs(a - b) > (tol or 1e-6) then
        error((msg or "") .. " expected~" .. tostring(b) .. " got=" .. tostring(a), 2)
    end
end
local function truthy(v, msg) if not v then error(msg or "expected true", 2) end end

-- File list from the .toc
local files = {}
for line in io.lines("AoEKing.toc") do
    if not line:match("^##") and line:match("%S") then files[#files + 1] = line:match("^%s*(.-)%s*$") end
end

-- Totem names as an English client shows them
local SPELLS = {
    [8160] = { name = "Strength of Earth Totem", icon = 136023, desc = "Increases the Strength of party members within 20 yards." },
    [8075] = { name = "Strength of Earth Totem", icon = 136023, desc = "Increases the Strength of party members within 20 yards." },
    [8190] = { name = "Magma Totem", icon = 135826 },
    [5394] = { name = "Healing Stream Totem", icon = 135127 },
    [8512] = { name = "Windfury Totem", icon = 136114 },
    [8227] = { name = "Flametongue Totem", icon = 136040 },
    [999001] = { name = "Gale Totem", icon = 1, desc = "Speeds up allies within 25 yards." },
    [999002] = { name = "Mystery Totem", icon = 2 },
    [12345] = { name = "Lightning Bolt", icon = 3 },
    [8166] = { name = "Poison Cleansing Totem", icon = 136070 },
    [8143] = { name = "Tremor Totem", icon = 136108 },
}

-- Fresh environment for each scenario
local ns
local function setup(opts)
    opts = opts or {}
    M.time, M.combat, M.instance, M.instanceType, M.raid = 100, false, false, nil, false
    M.positions = { player = { 0, 0, 1 } }
    M.facing = 0
    M.totems, M.multicast, M.group, M.printed, M.frames, M.tickers = {}, {}, {}, {}, {}, {}
    M.plates, M.names, M.owners, M.zoom, M.enemies, M.loadedAddons = {}, {}, {}, 15, {}, {}
    M.guids, M.mouse, M.liveCamera = {}, {}, nil
    M.navOn = false
    M.auras = {}
    if not opts.keepLib then M.libstub = nil end
    M.spells = {}
    for k, v in pairs(SPELLS) do
        local copy = {}
        for fk, fv in pairs(v) do copy[fk] = fv end
        M.spells[k] = copy
    end
    M.multicast = { [1] = { 8190, 8227 }, [2] = { 8160 }, [3] = { 5394 }, [4] = { 999001 } }
    if opts.totems then M.totems = opts.totems end
    if opts.time then M.time = opts.time end
    AoEKingDB = opts.db
    M.Install()
    GetNormalizedRealmName = nil
    if opts.realm ~= nil then GetRealmName = function() return opts.realm end end
    if opts.normalized then GetNormalizedRealmName = function() return opts.normalized end end
    if opts.userPin then M.userPin = opts.userPin end -- the game keeps the map pin across a /reload
    local modules = files
    if opts.playerBuild or opts.englishOnly then
        modules = {}
        for _, name in ipairs(files) do
            local dev = name == "Dev.lua" or name == "Probe.lua"
                or name == "TestBuild.lua" and opts.playerBuild ~= "test"
            if not (opts.playerBuild and dev) and not (opts.englishOnly and name:match("^Locale%-")) then
                modules[#modules + 1] = name
            end
        end
    end
    ns = M.Load(".", modules)
    M.FireEvent("PLAYER_LOGIN")
    -- most scenarios place totems at exact spots; the spawn offset has its own tests
    if not opts.spawn then ns.db.ground.spawnOffset = false end
    if opts.radar then
        ns.db.enabled = true
        ns.Radar.ApplyConfig()
    end
    return ns
end

local function radar() return ns.Radar.Frame() end
local function visibleCount(d)
    local n = 0
    if d.ring and d.ring:IsShown() then n = n + 1 end
    for _, ln in ipairs(d.lines or {}) do if ln:IsShown() then n = n + 1 end end
    return n
end
local function firstVisible(d)
    if d.ring and d.ring:IsShown() then return d.ring end
    for _, ln in ipairs(d.lines or {}) do if ln:IsShown() then return ln end end
end
local function cast(slot, id, start, duration)
    M.totems[slot] = { name = SPELLS[id].name, start = start or M.time, duration = duration or 120, icon = SPELLS[id].icon, id = id }
    M.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", id)
end

-- Without a usable marker the camera solver gives up after a quarter of a second; only then something else
-- (a nameplate, the last calibration) may be drawn.
local function giveUp()
    for _ = 1, 20 do
        M.Advance(1 / 60)
        M.Update(AoEKingGround, 1 / 60)
    end
end

-- Pure helpers also need the addon loaded when the first scenario is skipped.
if ONLY or parts then setup() end
out("AoE King – tests")

-- 1. Geometry --------------------------------------------------------------
test("geo: north up without rotation", function()
    setup()
    local x, y = ns.Geo.ToScreen(10, 0, nil, false)
    near(x, 0) near(y, 10)
    x, y = ns.Geo.ToScreen(0, 10, nil, false) -- 10 yards west = left
    near(x, -10) near(y, 0)
end)

test("geo: facing west, north is to the right", function()
    local x, y = ns.Geo.ToScreen(10, 0, math.pi / 2, true)
    near(x, 10, 1e-9) near(y, 0, 1e-9)
    x, y = ns.Geo.ToScreen(0, 10, math.pi / 2, true) -- west = forward = up
    near(x, 0, 1e-9) near(y, 10, 1e-9)
end)

test("geo: facing south, north is behind (down)", function()
    local x, y = ns.Geo.ToScreen(10, 0, math.pi, true)
    near(x, 0, 1e-9) near(y, -10, 1e-9)
end)

test("geo: Ahead agrees with ToScreen (a point ahead shows up)", function()
    for _, dir in ipairs({ 0, 0.7, 2, 3.5, 5.9 }) do
        local n, w = ns.Geo.Ahead(0, 0, dir, 12, 0)
        local x, y = ns.Geo.ToScreen(n, w, dir, true)
        near(x, 0, 1e-9, "x dir=" .. dir) near(y, 12, 1e-9, "y dir=" .. dir)
    end
end)

test("geo: layout computes size, position and inside/outside", function()
    local recs = { { id = 1, n = 10, w = 0, map = 1, radius = 20 }, { id = 2, n = 0, w = 30, map = 1, radius = 8 } }
    local l, ppy = ns.Geo.Layout(recs, 0, 0, 1, nil, false, 200, 40)
    near(ppy, 2.5)
    near(l[1].diameter, 100) near(l[1].y, 25) eq(l[1].inside, true)
    near(l[2].x, -75) eq(l[2].inside, false) near(l[2].dist, 30)
end)

test("geo: a totem on another map is not drawn", function()
    local l = ns.Geo.Layout({ { id = 1, n = 1, w = 1, map = 2, radius = 20 } }, 0, 0, 1, 0, true, 200, 40)
    eq(l[1].visible, false)
end)

test("geo: radius read from the spell text (several languages)", function()
    eq(ns.Geo.RadiusFromText("party members within 20 yards"), 20)
    eq(ns.Geo.RadiusFromText("membros do grupo a até 30 metros"), 30)
    eq(ns.Geo.RadiusFromText("num raio de 8 m."), 8)
    eq(ns.Geo.RadiusFromText("no number"), nil)
    eq(ns.Geo.RadiusFromText(nil), nil)
end)

-- 2. Startup ---------------------------------------------------------------
test("login: English commands and radius parsing work without translation files", function()
    setup({playerBuild = true, englishOnly = true})
    eq(ns.language, "enUS")
    eq(#ns.languages, 1)
    eq(type(ns.Commands.align), "function")
    eq(type(ns.Commands.anchor), "function")
    eq(ns.Geo.RadiusFromText("party members within 20 yards"), 20)
    eq(ns.Geo.RadiusFromText("no range"), nil)
    eq(#ns.log, 0)
end)

test("login: profile, radar, events and game options", function()
    setup()
    truthy(ns.db and ns.db.size == 220, "default profile")
    truthy(radar(), "radar created")
    eq(radar()._w, 220)
    truthy(ns.EventFrame._events.PLAYER_TOTEM_UPDATE, "PLAYER_TOTEM_UPDATE")
    truthy(ns.EventFrame._events.UNIT_SPELLCAST_SUCCEEDED, "UNIT_SPELLCAST_SUCCEEDED")
    truthy(M.registeredCategory, "category in the game options")
    eq(#M.tickers, 2, "sweep + the cleansing totems warning (0.4.30)")
    eq(radar():IsShown(), false, "radar is off by default")
    eq(ns.profileKey, "Muumuu - Nightslayer")
end)

test("login: an existing profile is completed without losing changes", function()
    setup({ db = { profiles = { ["Muumuu - Nightslayer"] = { size = 300, colors = { [1] = { 0, 1, 0, 1 } }, radii = { strength = 25 } } } } })
    eq(ns.db.size, 300)
    eq(ns.db.colors[1][2], 1)
    truthy(ns.db.colors[3], "water color filled in")
    eq(ns.db.radii.strength, nil, "0.4.30: sizes are read from the spells, no longer set by hand")
    eq(ns.db.range, 40)
    truthy(ns.db.ground.counter ~= nil, "new ground field filled in")
end)

test("login: v0.3 profile (Portuguese keys) is migrated", function()
    setup({ db = { versao = 3, log = {}, perfis = { ["Muumuu - Nightslayer"] = {
        cores = { [2] = { 0.1, 0.2, 0.3, 1 } }, raios = { magma = 9, ["Gale Totem"] = 22 },
        chao = { ativo = false, opacidade = 0.18, inclinacao = 50, ajuste = 1.4, estilo = "marcador" },
        minimapa = { hide = true },
    } } } })
    near(ns.db.colors[2][2], 0.2, 1e-9)
    eq(ns.db.radii.magma, nil, "0.4.30: sizes are read from the spells")
    eq(ns.db.ground.enabled, false)
    eq(ns.db.ground.tilt, 50)
    near(ns.db.ground.opacity, 0.03, 1e-9, "opacity snapped to a level")
    eq(ns.db.ground.radiusScale, nil, "old global scale dropped")
    eq(ns.db.ground.estilo, nil)
    eq(ns.db.minimap.hide, true)
    eq(AoEKingDB.perfis, nil)
end)

-- 3. Totems ----------------------------------------------------------------
test("totem: casting Strength of Earth stores its spot and 20 yd radius", function()
    setup({ radar = true })
    M.positions.player = { 50, 20, 1 }
    cast(2, 8160)
    M.FireEvent("PLAYER_TOTEM_UPDATE", 2)
    local r = ns.Tracker.active[2]
    truthy(r, "record created")
    eq(r.n, 50) eq(r.w, 20) eq(r.radius, 20) eq(r.name, "Strength of Earth Totem")
    eq(radar():IsShown(), true)
end)

test("totem: spawns ~3 yd away at a fixed angle per element", function()
    setup({ spawn = true })
    M.positions.player = { 0, 0, 1 }
    M.facing = 0 -- facing north
    cast(1, 8227) -- Fire: front-left
    cast(2, 8160) -- Earth: front-right
    cast(3, 5394) -- Water: back-right
    cast(4, 8512) -- Air: back-left
    local d = 3 / math.sqrt(2)
    local A = ns.Tracker.active
    near(A[1].n, d, 1e-9, "fire north") near(A[1].w, d, 1e-9, "fire west (left)")
    near(A[2].n, d, 1e-9, "earth north") near(A[2].w, -d, 1e-9, "earth east (right)")
    near(A[3].n, -d, 1e-9, "water south") near(A[3].w, -d, 1e-9, "water east")
    near(A[4].n, -d, 1e-9, "air south") near(A[4].w, d, 1e-9, "air west")
    -- facing west: Fire (front-left) lands south-west
    M.facing = math.pi / 2
    cast(1, 8190)
    near(A[1].n, -d, 1e-9) near(A[1].w, d, 1e-9)
    -- distance is configurable
    ns.db.ground.spawnDistance = 5
    M.facing = 0
    cast(2, 8160)
    near(math.sqrt(A[2].n ^ 2 + A[2].w ^ 2), 5, 1e-9)
end)

test("radar: walking 10 yd north puts the totem 10 yd below", function()
    setup({ radar = true })
    M.positions.player = { 50, 20, 1 }
    cast(2, 8160)
    M.positions.player = { 60, 20, 1 }
    M.Advance(0.2)
    M.Update(radar(), 0.1)
    local a = ns.Radar._areas[2]
    truthy(a, "area drawn")
    local ppy = (220 / 2) / 40
    local p = a.outline._lastPoint
    near(p[4], 0, 1e-9, "x") near(p[5], -10 * ppy, 1e-9, "y")
    near(a.outline._w, 40 * ppy, 1e-9, "diameter")
    local txt = ns.Radar._lines[1].text._text
    truthy(txt:find("inside"), "legend: " .. tostring(txt))
    M.positions.player = { 80, 20, 1 } -- 30 yd away, radius 20
    M.Update(radar(), 0.1)
    eq(a.outline._color[4], 0.60, "constant border")
    truthy(ns.Radar._lines[1].text._text:find("outside"), "legend says outside")
end)

test("combat: secret values do not break anything and the totem stays", function()
    setup({ radar = true })
    cast(2, 8160)
    M.combat = true
    M.Advance(5)
    M.FireEvent("PLAYER_TOTEM_UPDATE", 2)
    for _, fn in ipairs(M.tickers) do fn() end
    M.Update(radar(), 0.1)
    truthy(ns.Tracker.active[2], "totem kept")
    eq(#ns.log, 0, table.concat(ns.log, " | "))
    -- slot empties (GetTotemDuration nil): the totem goes away
    M.totems[2] = nil
    M.Advance(2)
    M.FireEvent("PLAYER_TOTEM_UPDATE", 2)
    eq(ns.Tracker.active[2], nil)
    for _, fn in ipairs(M.tickers) do fn() end
    eq(radar():IsShown(), false, "radar hides with no totem")
    -- secret spell id / slot are ignored without errors
    M.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "c", M.Secret())
    M.FireEvent("PLAYER_TOTEM_UPDATE", M.Secret())
    eq(#ns.log, 0)
end)

test("a normal spell (not a totem) is ignored", function()
    setup()
    M.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "c", 12345)
    eq(next(ns.Tracker.active), nil)
end)

test("new Forever totem: element from the spellbook, radius from its text", function()
    setup()
    cast(4, 999001)
    local r = ns.Tracker.active[4]
    truthy(r, "registered as Air")
    eq(r.radius, 25)
end)

test("unknown totem: the cast is matched with the slot that changed", function()
    setup()
    M.positions.player = { 5, 6, 1 }
    M.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "c", 999002)
    eq(next(ns.Tracker.active), nil, "still pending")
    M.positions.player = { 9, 9, 1 } -- walked a bit before the event
    M.totems[3] = { name = "Mystery Totem", start = 100, duration = 60, icon = 2, id = 999002 }
    M.Advance(0.2)
    M.FireEvent("PLAYER_TOTEM_UPDATE", 3)
    local r = ns.Tracker.active[3]
    truthy(r, "registered as Water")
    eq(r.n, 5) eq(r.w, 6) eq(r.radius, 20)
end)

test("Call of the Elements: several slots at once", function()
    setup()
    M.positions.player = { 1, 2, 1 }
    M.totems[1] = { name = "Magma Totem", start = 100, duration = 20, icon = 135826, id = 8190 }
    M.totems[2] = { name = "Strength of Earth Totem", start = 100, duration = 120, icon = 136023, id = 8160 }
    M.totems[3] = { name = "Healing Stream Totem", start = 100, duration = 60, icon = 135127, id = 5394 }
    M.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "c", 66842)
    for s = 1, 3 do M.FireEvent("PLAYER_TOTEM_UPDATE", s) end
    eq(ns.Tracker.active[1].radius, 8, "magma 8 yd")
    eq(ns.Tracker.active[2].radius, 20)
    eq(ns.Tracker.active[3].name, "Healing Stream Totem")
    eq(ns.Tracker.active[4], nil)
end)

test("totem time comes from the game out of combat, from the table in combat", function()
    setup()
    cast(2, 8160, 90, 120)
    eq(ns.Tracker.active[2].expires, 210)
    M.combat = true
    cast(3, 5394, 100, 60)
    eq(ns.Tracker.active[3].expires, M.time + 300)
end)

test("instance: hidden position shows the warning and keeps the legend", function()
    setup({ radar = true })
    cast(2, 8160)
    M.instance = true
    M.Advance(0.2)
    M.Update(radar(), 0.1)
    eq(ns.Radar._warning:IsShown(), true)
    eq(ns.Radar._areas[2].outline:IsShown(), false)
    eq(ns.Radar._lines[1]:IsShown(), true)
    eq(#ns.log, 0)
end)

test("map change clears totems from the old map", function()
    setup()
    cast(2, 8160)
    M.positions.player = { 1, 2, 530 }
    M.FireEvent("PLAYER_ENTERING_WORLD")
    eq(next(ns.Tracker.active), nil)
end)

-- 4. Commands --------------------------------------------------------------
test("player build: real Shaman totems still work without the test command or controls", function()
    setup({ playerBuild = true })
    ns.Config.Open("shaman")
    eq(ns.Config._testBtn, nil)
    eq(ns.Config._showDevTools, nil)
    cast(2, 8160)
    local real = ns.Tracker.active[2]
    truthy(real and not real.test)
    SlashCmdList.AOEKING("TeSt")
    eq(ns.Tracker.active[2], real)
    for _, reg in pairs(ns.Tracker.active) do truthy(not reg.test) end
    eq(#ns.log, 0)
end)

test("player build: reload with old developer settings keeps the saved recording and blocks hidden profile edits", function()
    setup()
    ns.db.ground.autoRecord, ns.db.ground.showDevTools, ns.db.ground.navAnchor = true, true, "free"
    local kept = { auto = false, stamp = time(), samples = {} }
    AoEKingDB.diag = kept
    setup({ playerBuild = true, db = AoEKingDB })
    M.FireEvent("PLAYER_ENTERING_WORLD")
    ns.Config.Open("advanced")
    eq(ns.Config._devBox, nil)
    eq(ns.Config._navAnchor, nil)
    eq(ns.Diary, nil)
    eq(ns.Recorder, nil)
    for _, action in ipairs({ "record clear", "record 30", "test", "status", "plates" }) do
        SlashCmdList.AOEKING(action)
        eq(AoEKingDB.diag, kept)
    end
    local export = ns.Profile.Export()
    for _, key in ipairs({ "autoRecord", "showDevTools", "navAnchor" }) do
        truthy(not export:find("ground." .. key, 1, true))
    end
    local ok, count = ns.Profile.Import("AOEK2:ground.navAnchor='off;ground.autoRecord=n;ground.showDevTools=n;ground.enabled=n")
    truthy(ok) eq(count, 1)
    eq(ns.db.ground.enabled, false)
    eq(ns.db.ground.navAnchor, "free")
    eq(ns.db.ground.autoRecord, true)
    eq(ns.db.ground.showDevTools, true)
    eq(#ns.log, 0)
end)

test("player build: welcome points each class to its own tab", function()
    setup({ playerBuild = true })
    for _, class in ipairs(ns.Config.CLASS_OPEN) do
        if class ~= "MISC" then
            UnitClass = function() return class, class end
            ns.Config._firstStepShown, ns.Config._noticeDismissed, ns.Config._notice = nil, nil, nil
            M.FireEvent("PLAYER_ENTERING_WORLD")
            M.printed = {}
            ns.Config._notice.accept:Click()
            truthy(table.concat(M.printed, " "):find(ns.L.FIRST_STEP:format(ns.L.CLASS[class]), 1, true), class)
        end
    end
    eq(#ns.log, 0)
end)

test("/aoe test toggles 4 test totems", function()
    setup({ radar = true })
    SlashCmdList.AOEKING("test")
    local n = 0
    for _, r in pairs(ns.Tracker.active) do if r.test then n = n + 1 end end
    eq(n, 4)
    eq(radar():IsShown(), true)
    SlashCmdList.AOEKING("test")
    eq(next(ns.Tracker.active), nil)
    M.instance = true
    M.printed = {}
    SlashCmdList.AOEKING("test")
    eq(next(ns.Tracker.active), nil)
    truthy(M.printed[1]:find("hidden"), M.printed[1])
end)

test("/aoe radius sets and resets a totem's area size", function()
    setup()
    cast(2, 8160)
    SlashCmdList.AOEKING("radius strength 25")
    eq(ns.db.radii.strength, 25)
    eq(ns.Tracker.active[2].radius, 25)
    SlashCmdList.AOEKING("radius strength")
    eq(ns.db.radii.strength, nil)
    eq(ns.Tracker.active[2].radius, 20)
    M.printed = {}
    SlashCmdList.AOEKING("radius nothing 5")
    truthy(M.printed[1]:find("no totem"), M.printed[1])
end)

test("every command runs without errors; unknown words show the help", function()
    setup()
    for _, c in ipairs({ "status", "plates", "unlock", "lock", "ground", "ground", "radar", "radar",
        "clear", "config", "export", "import", "reset", "", "xyz", "help", "mark", "unmark", "calibrate", "self" }) do
        SlashCmdList.AOEKING(c)
    end
    eq(ns.db.locked, true)
    eq(#ns.log, 0, table.concat(ns.log, " | "))
    M.printed = {}
    SlashCmdList.AOEKING("blabla")
    local hasGround = false
    for _, l in ipairs(M.printed) do if l:find("/aoe ground") then hasGround = true end end
    truthy(hasGround, "help lists /aoe ground")
end)

test("unlocked radar shows even without totems (to move it)", function()
    setup({ radar = true })
    SlashCmdList.AOEKING("unlock")
    eq(radar():IsShown(), true)
    SlashCmdList.AOEKING("lock")
    eq(radar():IsShown(), false)
end)

test("/aoe plates lists what each nameplate is", function()
    setup()
    cast(2, 8160)
    M.NewPlate("nameplate3", "Strength of Earth Totem II", 500, 500, true)
    M.FireEvent("NAME_PLATE_UNIT_ADDED", "nameplate3")
    M.printed = {}
    SlashCmdList.AOEKING("plates")
    truthy(M.printed[1]:find("1 nameplates"), M.printed[1])
    truthy(M.printed[2]:find("mine #2"), M.printed[2])
end)

-- 5. Group -----------------------------------------------------------------
test("group: a member shows as a dot in their class color", function()
    setup({ radar = true })
    M.group = { { unit = "party1", classToken = "WARRIOR" } }
    M.positions.party1 = { 8, 0, 1 }
    SlashCmdList.AOEKING("test")
    M.Update(radar(), 0.1)
    local p = ns.Radar._points[1]
    truthy(p and p:IsShown(), "dot shown")
    near(p._color[1], 0.78)
end)

-- 6. Settings --------------------------------------------------------------
test("settings: keep existing radar dimensions without manual size or range controls", function()
    setup({ radar = true })
    ns.db.size, ns.db.range = 300, 48
    ns.Radar.ApplyConfig()
    SlashCmdList.AOEKING("config")
    truthy(AoEKingConfig and AoEKingConfig:IsShown(), "window open")
    for _, f in ipairs(M.frames) do
        if f._type == "Slider" then truthy(f._min ~= 120 and f._min ~= 15, "manual size or range control") end
    end
    eq(ns.db.size, 300)
    eq(ns.db.range, 48)
    eq(radar()._w, 300)
end)

local function themeOf(key) return ns.Config.THEMES[key] end
local function windowColor()
    for _, f in ipairs(AoEKingConfig._children) do
        if f._type == "Texture" and f._color and f._points[1] and f._points[1][1] == "ALL" then return f._color end
    end
end

test("beta2 welcome, appearance controls and language picker use separate containers", function()
    setup()
    ns.Config.Open()
    local C = ns.Config
    eq(AoEKingConfig:GetWidth(), 1048)
    eq(AoEKingConfig:GetHeight(), 736)
    eq(C._pages.welcome.art._texture, "Interface\\AddOns\\AoEKing\\Media\\campfire.jpg")
    near(C._pages.welcome.art:GetWidth()/C._pages.welcome.art:GetHeight(), 16/9, 0.001)
    eq(C._edge._parent, C._pages.shaman.scroll.child)
    eq(C._testBtn:IsShown(), false)
    truthy(C._cinema:IsShown() and C._feedback:IsShown())
    eq(C._languageMenu:IsShown(), false)
    eq(C._languageButton._parent, C._themeButtons.forever._parent)
    truthy(C._languageButton._points[1][3]+C._languageButton:GetHeight() < C._themeButtons.forever._points[1][3])
    C._languageButton:Click()
    C._languageRows.ptBR:Click()
    eq(C._pages.welcome.greeting._text, "Bem vindos viajantes, junte-se a minha fogueira")
    eq(C._nav.welcome.caption, "Bem vindos")
    C._nav.shaman:Click()
    eq(C.currentTab, "shaman")
    truthy(C._testBtn:IsShown())
    C.Open("general")
    eq(C.currentTab, "welcome")
    C.Open("ground")
    eq(C.currentTab, "shaman")
end)

test("beta2 copyright and open-world notice waits for OK and survives reset and login", function()
    setup()
    M.FireEvent("PLAYER_ENTERING_WORLD")
    local first = ns.Config._notice
    truthy(first and first:IsShown())
    truthy(not AoEKingDB.noticeAccepted)
    eq(first.menu:IsShown(), false)
    for _, locale in ipairs(ns.languages) do
        first.language:Click()
        first.rows[locale.code]:Click()
        local lang = ns.LOCALES[locale.code]
        eq(first.rights._text, lang.NOTICE_RIGHTS)
        eq(first.limits._text, lang.NOTICE_LIMITS)
        truthy(first.limits._text:find("Blizzard"))
        truthy(first.rights._points[1][3] > first.limits._points[1][3])
    end
    M.FireEvent("ZONE_CHANGED_NEW_AREA")
    eq(ns.Config._notice, first)
    local db = AoEKingDB
    setup({db = db})
    M.FireEvent("PLAYER_ENTERING_WORLD")
    truthy(ns.Config._notice:IsShown())
    -- clicking OK without "Don't show again" closes it for this session but shows again on next login
    truthy(ns.Config._notice.dontShow and not ns.Config._notice.dontShow.checked)
    ns.Config._notice.accept:Click()
    truthy(not ns.Config._notice:IsShown() and not db.noticeAccepted)
    setup({db = db})
    M.FireEvent("PLAYER_ENTERING_WORLD")
    truthy(ns.Config._notice:IsShown())
    -- checking "Don't show again" persists across reset and login
    ns.Config._notice.dontShow:Click()
    ns.Config._notice.accept:Click()
    truthy(not ns.Config._notice:IsShown() and db.noticeAccepted)
    ns.Restore()
    setup({db = db, realm = "NewRealm"})
    M.FireEvent("PLAYER_ENTERING_WORLD")
    eq(ns.Config._notice, nil)
end)

test("beta2 first login during combat defers the notice", function()
    setup()
    M.combat = true
    M.FireEvent("PLAYER_ENTERING_WORLD")
    eq(ns.Config._notice, nil)
    M.combat = false
    M.FireEvent("PLAYER_REGEN_ENABLED")
    truthy(ns.Config._notice and ns.Config._notice:IsShown())
end)

test("settings: Welcome + class tabs, every option in the Shaman tab, ESC closes it", function()
    setup()
    SlashCmdList.AOEKING("config")
    truthy(AoEKingConfig:IsShown(), "window open")
    eq(ns.Config.currentTab, "welcome")
    truthy(ns.Config._pages.welcome:IsShown() and not ns.Config._pages.shaman:IsShown(), "only Welcome shown")
    ns.Config._nav.shaman:Click()
    eq(ns.Config.currentTab, "shaman")
    -- beta14: no gear and no Advanced page; the Shaman tab scrolls and holds everything
    eq(ns.Config._nav.advanced, nil)
    eq(ns.Config._pages.advanced, nil)
    local tab = ns.Config._pages.shaman
    truthy(tab.scroll and tab.scroll.child:GetHeight() > 1200, "long page")
    truthy(tab.marks.extras < tab.marks.radar and tab.marks.radar < tab.marks.profile, "section order")
    for _, w in ipairs({ ns.Config._master, ns.Config._advisorMove, ns.Config._navAnchor, ns.Config._exportBtn }) do
        local top = w
        while top and top ~= tab do top = top._parent end
        eq(top, tab)
    end
    -- old names still open the right place
    ns.Config.Open("totems")
    eq(ns.Config.currentTab, "shaman")
    local esc = false
    for _, n in ipairs(UISpecialFrames) do if n == "AoEKingConfig" then esc = true end end
    truthy(esc, "ESC closes it")
    eq(#ns.log, 0, table.concat(ns.log, " | "))
end)

test("settings: every class and Misc open from the sidebar and chat", function()
    setup()
    SlashCmdList.AOEKING("config")
    local C = ns.Config
    C._nav.shaman:Click()
    eq(C.currentTab, "shaman")
    truthy(C._pages.shaman:IsShown() and not C._nav.shaman.soon, "Shaman page shown")
    for _, f in ipairs({ "PALADIN", "MAGE", "HUNTER", "WARRIOR", "ROGUE", "PRIEST", "WARLOCK", "DRUID", "MISC" }) do
        local b = C._nav[f:lower()]
        truthy(b and not b.soon, f .. " available")
        b:Click()
        eq(C.currentTab, f:lower(), f .. " opens from the sidebar")
        C._nav.shaman:Click()
        SlashCmdList.AOEKING("config " .. f:lower())
        eq(C.currentTab, f:lower(), f .. " opens from the chat")
        truthy(C._pages[f:lower()]:IsShown(), "page for " .. f)
    end
    eq(C._nav.warlock.caption, "Warlock", "class names from the game, or ours")
    -- every language has the texts
    for loc, t in pairs(ns.LOCALES) do
        for _, f in ipairs(C.CLASS_OPEN) do truthy(t.CLASS[f], loc .. " " .. f) end
        truthy(t.HELP_READY.MAGE and t.HELP_READY.HUNTER and t.THROWN_ITEMS and t.AIM_HINT and t.TRAP_HINT, loc .. " complete")
    end
    -- the buttons fit the side menu above the theme picker
    local last = C._nav.misc
    truthy(-last._points[1][3] + 38 < AoEKingConfig:GetHeight() - 158, "class list clears the theme block (" .. tostring(last._points[1][3]) .. ")")
    eq(#ns.log, 0, table.concat(ns.log, " | "))
end)

test("settings beta20: definitive non-Christmas pictures and icons on every date", function()
    for _, day in ipairs({ "20261223", "20261225", "20261231", "20270101", "20271225" }) do
        M.today = day
        setup()
        SlashCmdList.AOEKING("config")
        local C, media = ns.Config, "Interface\\AddOns\\AoEKing\\Media\\"
        eq(C.Festive(), false, day)
        eq(C._pages.welcome.art._texture, media .. "campfire.jpg", day)
        C._cinema:Click()
        eq(C._pages.welcome.art._texture, media .. "campfire-lit.jpg", day)
        C._cinema:Click()
        for _, key in ipairs({ "welcome", "shaman", "mage", "hunter", "warrior", "paladin", "rogue", "priest", "warlock", "druid" }) do
            eq(C._nav[key].icon._texture, media .. "icon-" .. key, day)
        end
        eq(C._nav.mage.icon._calls.SetDesaturated, nil, day)
        eq(#ns.log, 0, table.concat(ns.log, " | "))
    end
    M.today = nil
end)

test("settings: the 3 themes repaint the window and the choice is saved in the profile", function()
    setup()
    SlashCmdList.AOEKING("config")
    eq(ns.db.theme, "forever")
    local c = windowColor()
    near(c[1], themeOf("forever").win[1]) near(c[3], themeOf("forever").win[3])
    ns.Config._themeButtons.caverns:Click()
    eq(ns.db.theme, "caverns")
    c = windowColor()
    near(c[1], themeOf("caverns").win[1]) near(c[2], themeOf("caverns").win[2])
    ns.Config._themeButtons.dark:Click()
    eq(ns.db.theme, "dark")
    near(windowColor()[1], themeOf("dark").win[1])
    -- an imported profile brings its theme
    truthy(ns.Profile.Import("AOEK2:theme='caverns"), "import")
    ns.Config.Refresh()
    near(windowColor()[1], themeOf("caverns").win[1])
    -- an unknown theme falls back to Forever
    ns.Config.ApplyTheme("nope")
    eq(ns.db.theme, "forever")
    eq(#ns.log, 0, table.concat(ns.log, " | "))
end)

test("settings: border has 4 named levels and no percentages", function()
    setup()
    SlashCmdList.AOEKING("config")
    local b = ns.Config._edge.buttons
    eq(#b, 4)
    local names = {}
    for i, x in ipairs(b) do
        names[i] = x.text._text
        truthy(not x.text._text:find("%%"), "no percent in " .. x.text._text)
    end
    eq(table.concat(names, ","), "Light,Medium,High,Very High")
    for i, v in ipairs({ 0.01, 0.02, 0.025, 0.03 }) do
        b[i]:Click()
        near(ns.db.ground.opacity, v, 1e-9)
    end
end)

test("settings: the master switch and its status line", function()
    setup()
    SlashCmdList.AOEKING("config")
    eq(ns.db.ground.enabled, true)
    ns.Config._updateStatus()
    eq(ns.Config._status._text, "Waiting for your totems")
    cast(2, 8160)
    ns.Ground._mode = "nav"
    ns.Config._updateStatus()
    eq(ns.Config._status._text, "Camera read from the game · 1 totems")
    ns.Ground._mode = "attached+last"
    ns.Config._updateStatus()
    truthy(ns.Config._status._text:find("nameplates"), ns.Config._status._text)
    ns.Config._master:Click()
    eq(ns.db.ground.enabled, false)
    ns.Config._updateStatus()
    eq(ns.Config._status._text, "Off")
end)

test("0.4.30 Shaman tab: circle switch, element names under the colors, no sizes by hand", function()
    setup()
    SlashCmdList.AOEKING("config")
    local C = ns.Config
    C._nav.shaman:Click()
    truthy(C._master and C._master:IsShown(), "circle switch on the Shaman tab")
    local caption
    for _, f in ipairs(M.frames) do
        if f._type == "FontString" and f._text and f._text:find("AoE circle", 1, true) then caption = f._text end
    end
    eq(caption, "AoE circle around the totems")
    C._master:Click()
    eq(ns.db.ground.enabled, false, "the switch turns the circles off")
    for e = 1, 4 do eq(C._elementSwatches[e].name._text, ({ "Fire", "Earth", "Water", "Air" })[e]) end
    eq(C._totemRows, nil, "no per-totem rows")
    eq(C._resetTotems, nil, "no size reset")
    eq(#ns.log, 0, table.concat(ns.log, " | "))
end)

test("0.4.30 totem areas are read from the spell's own text", function()
    setup()
    -- Forever's text says 35 yd for Strength of Earth (a talent, or a change of the game): that wins
    local saved8075 = M.spells[8075].desc
    M.spells[8075].desc = "Summons a Strength of Earth Totem that increases the Strength of party members within 35 yards."
    M.positions.player = { 0, 0, 1 }
    cast(2, 8075)
    local r8075 = ns.Tracker.active[2].radius
    M.spells[8075].desc = saved8075
    eq(r8075, 35)
    -- the text not loaded yet: the table's value, then the right one when the game sends it
    ns.Tracker.spellRadius = {}
    local desc = M.spells[5394].desc
    M.spells[5394].desc = ""
    cast(3, 5394)
    eq(ns.Tracker.active[3].radius, 30, "table value while the text is not there")
    M.spells[5394].desc = "Summons a Healing Stream Totem that heals group members within 26 yards every 2 sec."
    M.FireEvent("SPELL_DATA_LOAD_RESULT", 5394, true)
    eq(ns.Tracker.active[3].radius, 26, "read when the game loaded it")
    M.spells[5394].desc = desc
    -- no area totems stay without one
    eq(ns.Tracker.DefaultRadius(8177), 0, "Grounding")
end)

test("0.4.30 cleansing totems warning: poison, disease, fear; quiet when the totem is down", function()
    setup()
    local A = ns.Advisor
    M.positions.player = { 0, 0, 1 }
    M.auras = { { name = "Deadly Poison", dispelName = "Poison" } }
    local kind, who = A.Evaluate()
    eq(kind, "poison") eq(who, "you")
    M.FireEvent("UNIT_AURA", "player")
    for _, t in ipairs(M.tickers) do t() end
    truthy(AoEKingAdvisor and AoEKingAdvisor:IsShown(), "warning shown")
    eq(AoEKingAdvisor.sub._text, "Poison: you")
    -- the totem goes down: no warning
    cast(3, 8166)
    eq(A.Evaluate(), nil, "Poison Cleansing Totem is up")
    for _, t in ipairs(M.tickers) do t() end
    eq(AoEKingAdvisor:IsShown(), false)
    -- fear beats the others
    M.auras = { { name = "Plague", dispelName = "Disease" } }
    M.loc = { { locType = "FEAR" } }
    eq(A.Evaluate(), "fear")
    M.loc = nil
    eq(A.Evaluate(), "disease")
    -- what the game keeps secret is not used
    M.auras = { { name = M.Secret("x"), dispelName = M.Secret("Poison") } }
    eq(A.Evaluate(), nil, "secret debuff ignored")
    -- a curse: nothing (no Shaman totem removes it)
    M.auras = { { name = "Curse of Tongues", dispelName = "Curse" } }
    eq(A.Evaluate(), nil)
    eq(#ns.log, 0, table.concat(ns.log, " | "))
end)

test("0.4.30 cleansing totems warning learns the enemy that poisons you (when its name can be read)", function()
    setup()
    local A = ns.Advisor
    M.positions.player = { 0, 0, 1 }
    M.enemies.target, M.names.target, M.plates.target = true, "Venomtip Scorpid", true
    for round = 1, 2 do
        M.auras = { { name = "Poison", dispelName = "Poison" } }
        A.Evaluate()
        M.auras = {}
        A.Evaluate()
    end
    eq(AoEKingDB.threats["Venomtip Scorpid"].poison, 2, "counted once per landing")
    -- before the next pull: it is seen on a nameplate, nothing on you yet
    M.enemies.target, M.names.target, M.plates.target = nil, nil, nil
    M.plates.nameplate3, M.enemies.nameplate3, M.names.nameplate3 = true, true, "Venomtip Scorpid"
    local kind, who = A.Evaluate()
    eq(kind, "poison") eq(who, "Venomtip Scorpid")
    -- a secret name is never learned nor matched
    M.names.nameplate3 = M.Secret("Venomtip Scorpid")
    eq(A.Evaluate(), nil)
end)

test("0.4.30 cleansing totems warning: move it from the Shaman tab, it stays where dropped", function()
    setup()
    SlashCmdList.AOEKING("config")
    ns.Config._nav.shaman:Click()
    ns.Config._advisorMove:Click()
    truthy(ns.Advisor.unlocked, "unlocked")
    truthy(AoEKingAdvisor:IsShown(), "sample shown")
    eq(ns.Config._advisorMove.caption._text, "Done moving")
    AoEKingAdvisor:SetPoint("TOP", UIParent, "TOP", 120, -300)
    ns.Config._advisorMove:Click()
    eq(ns.Advisor.unlocked, false)
    truthy(ns.db.advisor.point, "position saved")
    eq(AoEKingDB.profiles["Muumuu - Nightslayer"].advisor.sound, false, "sound off by default")
    eq(#ns.log, 0, table.concat(ns.log, " | "))
end)

test("settings: element color pick changes the element and cancel restores it", function()
    setup()
    SlashCmdList.AOEKING("config")
    ns.Config._nav.shaman:Click()
    local before = { unpack(ns.db.colors[1]) }
    local swatch = ns.Config._elementSwatches[1].swatch
    truthy(swatch, "color swatch")
    swatch:Click()
    truthy(M.colorInfo, "picker open")
    local strength = ns.db.ground.opacity
    eq(M.colorInfo.hasOpacity, false)
    eq(M.colorInfo.opacityFunc, nil)
    M.pickedColor = { 0.1, 0.2, 0.3, 0.4 }
    M.colorInfo.swatchFunc()
    near(ns.db.colors[1][1], 0.1) eq(ns.db.colors[1][4], 1)
    eq(ns.db.ground.opacity, strength)
    M.colorInfo.cancelFunc()
    near(ns.db.colors[1][1], before[1])
end)

test("settings: map pin choice, /aoe export jumps to the profile, restore defaults", function()
    setup()
    SlashCmdList.AOEKING("config")
    ns.Config._navAnchor.buttons[3]:Click()
    eq(ns.db.ground.navAnchor, "off")
    ns.Config._navAnchor.buttons[2]:Click()
    eq(ns.db.ground.navAnchor, "free")
    ns.Config._navAnchor.buttons[1]:Click()
    eq(ns.db.ground.navAnchor, "fixed")
    local moved
    local sf = ns.Config._pages.shaman.scroll
    sf.GetHeight = function() return 602 end
    sf.SetVerticalScroll = function(_, v) moved = v end
    SlashCmdList.AOEKING("export")
    eq(ns.Config.currentTab, "shaman")
    truthy(moved and moved > 600 and moved <= sf.child:GetHeight() - 602, "jumps down to the profile")
    SlashCmdList.AOEKING("config radar")
    eq(moved, ns.Config._pages.shaman.marks.radar)
    ns.Config._exportBtn:Click()
    truthy((ns.Config._exportBox.edit._text or ""):find("^AOEK2:"), "export text")
    ns.Config._restoreBtn:Click() ns.Config._restoreBtn:Click() -- it asks first
    eq(ns.db.ground.navAnchor, "fixed")
    eq(next(ns.db.radii), nil)
    eq(#ns.log, 0, table.concat(ns.log, " | "))
end)

test("settings: shortcut in the game options panel", function()
    setup()
    truthy(ns.Config._options, "options panel registered")
    local open
    for _, f in ipairs(M.frames) do
        if f._type == "Button" and f.caption and f.caption._text == "Open AoE King" then open = f end
    end
    truthy(open, "open button")
    open:Click()
    truthy(AoEKingConfig and AoEKingConfig:IsShown(), "window open")
end)

-- 7. Errors ----------------------------------------------------------------
test("an error in an event shows once in chat and is logged", function()
    setup()
    M.printed = {}
    local original = ns.Tracker.OnCast
    ns.Tracker.OnCast = function() error("test failure") end
    M.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "c", 8160)
    M.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "c", 8160)
    ns.Tracker.OnCast = original
    eq(#ns.log, 2)
    local shown = 0
    for _, l in ipairs(M.printed) do if l:find("test failure") then shown = shown + 1 end end
    eq(shown, 1)
end)

-- 8. Ground mode -----------------------------------------------------------
-- the test's "true" camera: the addon does not know it, it only sees nameplates on screen
local TRUTH = { yaw = 0.45, pitch = math.rad(41) }

local function trueCam(realZoom)
    local c = ns.Ground.BaseCamera()
    c.yaw, c.pitch = TRUTH.yaw, TRUTH.pitch
    c.target = TRUTH.ht or 1.8 -- the real camera's aim height (the addon learns it)
    if not realZoom and TRUTH.dist then c.zoom = TRUTH.dist end -- a roof or a wall pushed the camera in
    if realZoom then c.zoom = realZoom end
    return c
end

-- Strength of Earth totem at (tn, tw) from the player; its nameplate goes where the true camera sees it
local function groundWith(tn, tw, zoom)
    setup()
    M.zoom = zoom or 15
    M.facing = 0.2 -- character facing one way, camera another (yaw 0.45)
    M.positions.player = { tn, tw, 1 }
    cast(2, 8160)
    M.positions.player = { 0, 0, 1 }
    local x, y = ns.Ground.Project(trueCam(), tn, tw, ns.db.ground.plateHeight)
    local plate = M.NewPlate("nameplate3", "Strength of Earth Totem II", x, y, true)
    M.FireEvent("NAME_PLATE_UNIT_ADDED", "nameplate3")
    ns.Ground._cam.yaw, ns.Ground._cam.pitch = nil, nil
    ns.db.ground.smooth = false
    M.Update(AoEKingGround, 0.1)
    return ns.Ground._drawings.e2, plate
end

-- Compare the actual segment endpoints with the independently known camera.
local function maxError(d, tn, tw, radius, camera, ox, oy)
    local worst, checked = 0, 0
    camera, radius = camera or trueCam(), radius or 20
    for i, line in ipairs(d.lines) do
        if line:IsShown() then
            for j, point in ipairs({ line._start, line._end }) do
                local angle = 2 * math.pi * (j == 1 and line._k.lo or line._k.hi) / ns.Ground.SECTORS
                local x, y = ns.Ground.Project(camera, tn + radius * math.cos(angle), tw + radius * math.sin(angle), 0)
                if x then
                    local dx, dy = x - point[1] - (ox or 0), y - point[2] - (oy or 0)
                    worst = math.max(worst, math.sqrt(dx * dx + dy * dy))
                    checked = checked + 1
                end
            end
        end
    end
    truthy(checked > 0, "no edge to measure")
    return worst
end

test("ground: login turns on Forever's totem nameplate CVars and keeps the originals", function()
    setup()
    eq(M.cvars.nameplateShowFriendlyPlayerTotems, "1")
    eq(M.cvars.nameplateShowFriends, "1")
    eq(M.cvars.nameplateShowAll, "1")
    eq(M.cvars.nameplateShowEnemyTotems, "1")
    eq(M.cvars.nameplateShowFriendlyTotems, nil, "the retail CVar is not created on Forever")
    eq(AoEKingDB.savedCVars.nameplateShowFriends, "0")
end)

test("ground: basic projection (screen center = camera aim point)", function()
    setup()
    local c = ns.Ground.BaseCamera()
    c.yaw, c.pitch = 0, math.rad(30)
    local x, y = ns.Ground.Project(c, 0, 0, c.target)
    near(x, 960, 1e-9) near(y, 540, 1e-9)
    local xf, yf = ns.Ground.Project(c, 10, 0, 0) -- 10 yd ahead, on the ground
    near(xf, 960, 1e-9) truthy(yf > 0, "on screen")
    local xd = ns.Ground.Project(c, 0, -5, 0) -- 5 yd east = right (facing north)
    truthy(xd > 960, "east is to the right")
end)

test("ground: unprojection is the inverse of projection", function()
    setup()
    local c = ns.Ground.BaseCamera()
    c.yaw, c.pitch = 1.1, math.rad(38)
    for _, p in ipairs({ { 10, 3 }, { 20, -8 }, { 5, 5 } }) do
        local x, y = ns.Ground.Project(c, p[1], p[2], 2.5)
        local n, w = ns.Ground.Unproject(c, x, y, 2.5)
        near(n, p[1], 1e-6, "n") near(w, p[2], 1e-6, "w")
    end
end)

test("ground: calibration recovers the true yaw and tilt from one nameplate", function()
    for _, case in ipairs({ { 12, 4 }, { 6, -9 }, { 25, 10 }, { -4, 15 } }) do
        groundWith(case[1], case[2])
        local c = ns.Ground._cam
        near(c.yaw, TRUTH.yaw, 1e-3, "yaw " .. case[1] .. "," .. case[2])
        near(c.pitch, TRUTH.pitch, 1e-3, "pitch")
    end
end)

test("ground: the drawn area matches the real circle (error < 1 px)", function()
    for _, case in ipairs({ { 12, 4 }, { 25, 10 }, { 8, -6 } }) do
        local d = groundWith(case[1], case[2])
        truthy(visibleCount(d) > 0, "visible pieces")
        local e = maxError(d, case[1], case[2])
        truthy(e < 1, string.format("error %.3f px in case %d,%d", e, case[1], case[2]))
    end
    eq(#ns.log, 0, table.concat(ns.log, " | "))
end)

test("ground: the area stays fixed on the ground while the camera turns", function()
    local d = groundWith(12, 4)
    for _, view in ipairs({ { 1.3, 30 }, { -0.6, 55 }, { 2.8, 20 } }) do
        TRUTH.yaw, TRUTH.pitch = view[1], math.rad(view[2])
        local x, y = ns.Ground.Project(trueCam(), 12, 4, ns.db.ground.plateHeight)
        M.plates.nameplate3._cx, M.plates.nameplate3._cy = x, y
        M.Update(AoEKingGround, 0.1)
        local e = maxError(d, 12, 4)
        truthy(e < 1, string.format("error %.3f px at yaw %.1f tilt %d", e, view[1], view[2]))
    end
    TRUTH.yaw, TRUTH.pitch = 0.45, math.rad(41)
end)

test("ground: several of my totems calibrate together (least squares)", function()
    setup()
    M.zoom, M.facing = 18, 0.2
    ns.db.ground.smooth = false
    local spots = { [1] = { 9, 6, 8227 }, [2] = { 14, -3, 8160 }, [3] = { 5, -8, 5394 } }
    for slot, s in pairs(spots) do
        M.positions.player = { s[1], s[2], 1 }
        cast(slot, s[3])
    end
    M.positions.player = { 0, 0, 1 }
    for slot, s in pairs(spots) do
        local x, y = ns.Ground.Project(trueCam(), s[1], s[2], ns.db.ground.plateHeight)
        M.NewPlate("nameplate" .. slot, SPELLS[s[3]].name, x, y, true)
        M.FireEvent("NAME_PLATE_UNIT_ADDED", "nameplate" .. slot)
    end
    M.Update(AoEKingGround, 0.1)
    near(ns.Ground._cam.yaw, TRUTH.yaw, 1e-3) near(ns.Ground._cam.pitch, TRUTH.pitch, 1e-3)
end)

test("ground: a close totem (2-6 yd) still fixes the yaw", function()
    local d = groundWith(3, 2)
    near(ns.Ground._cam.yaw, TRUTH.yaw, 0.05, "yaw from a close totem")
    truthy(visibleCount(d) > 0, "drawn")
end)

test("ground: the area follows the totem, not the character", function()
    local d = groundWith(12, 4)
    local function center()
        local ic = d.icon._lastPoint
        return ic[4], ic[5] - 6
    end
    local x1, y1 = center()
    local tx, ty = ns.Ground.Project(trueCam(), 12, 4, 0)
    near(x1, tx, 0.5) near(y1, ty, 0.5)
    -- the character walks away; the area stays at the totem's foot
    M.positions.player = { -6, 3, 1 }
    local x, y = ns.Ground.Project(trueCam(), 18, 1, ns.db.ground.plateHeight) -- same totem, new relative spot
    M.plates.nameplate3._cx, M.plates.nameplate3._cy = x, y
    M.Update(AoEKingGround, 0.1)
    local x2, y2 = center()
    local fx, fy = ns.Ground.Project(trueCam(), 18, 1, 0)
    near(x2, fx, 0.5, "x at the totem") near(y2, fy, 0.5, "y at the totem")
end)


-- v0.4.1: the cases from the player's screenshot (area glued to the screen, following the camera)
local function iconCenter(d)
    local ic = d.icon._lastPoint
    return ic[4], ic[5] - 6
end

test("ground: in a group, my totem is mine even when the game says I don't own it (spawn time)", function()
    setup()
    M.group = { { unit = "party1", classToken = "WARRIOR" } }
    M.zoom, M.facing = 15, 0.2
    ns.db.ground.smooth = false
    M.positions.player = { 12, 4, 1 }
    cast(1, 8190) -- Magma Totem
    M.positions.player = { 0, 0, 1 }
    M.Advance(0.4)
    local x, y = ns.Ground.Project(trueCam(), 12, 4, ns.db.ground.plateHeight)
    M.NewPlate("nameplate5", "Magma Totem II", x, y, false) -- owner check answers false
    M.FireEvent("NAME_PLATE_UNIT_ADDED", "nameplate5")
    eq(ns.Ground._plates.nameplate5.kind, "mine")
    eq(ns.Ground._plates.nameplate5.why, "spawn")
    M.Update(AoEKingGround, 0.1)
    local d = ns.Ground._drawings.e1
    local cx, cy = iconCenter(d)
    local tx, ty = ns.Ground.Project(trueCam(), 12, 4, 0)
    near(cx, tx, 0.5) near(cy, ty, 0.5)
    -- the camera orbits: the area stays at the totem's foot, it does not follow the camera
    for _, view in ipairs({ { 1.4, 30 }, { -0.5, 60 }, { 2.9, 22 } }) do
        TRUTH.yaw, TRUTH.pitch = view[1], math.rad(view[2])
        local px, py = ns.Ground.Project(trueCam(), 12, 4, ns.db.ground.plateHeight)
        M.plates.nameplate5._cx, M.plates.nameplate5._cy = px, py
        M.Update(AoEKingGround, 0.1)
        local ax, ay = iconCenter(d)
        local fx, fy = ns.Ground.Project(trueCam(), 12, 4, 0)
        truthy(math.abs(ax - fx) < 0.5 and math.abs(ay - fy) < 0.5,
            string.format("off by %.1f,%.1f px at yaw %.1f", ax - fx, ay - fy, view[1]))
        local e = maxError(d, 12, 4, ns.Tracker.active[1].radius)
        truthy(e < 1, string.format("shape off by %.2f px", e))
    end
    TRUTH.yaw, TRUTH.pitch = 0.45, math.rad(41)
end)

test("ground: in a city, another Shaman's totem with the same name is not mine", function()
    setup()
    M.group = { { unit = "party1", classToken = "SHAMAN" } }
    ns.db.ground.smooth = false
    M.facing = 0.2
    M.positions.player = { 12, 4, 1 }
    cast(1, 8190)
    M.positions.player = { 0, 0, 1 }
    M.Advance(0.3)
    local x, y = ns.Ground.Project(trueCam(), 12, 4, ns.db.ground.plateHeight)
    M.NewPlate("nameplate5", "Magma Totem", x, y, nil) -- owner unknown, but born with my cast
    M.FireEvent("NAME_PLATE_UNIT_ADDED", "nameplate5")
    M.Advance(20)
    local ox, oy = ns.Ground.Project(trueCam(), -6, 10, ns.db.ground.plateHeight)
    M.NewPlate("nameplate7", "Magma Totem", ox, oy, nil) -- someone else's, appears much later
    M.FireEvent("NAME_PLATE_UNIT_ADDED", "nameplate7")
    eq(ns.Ground._plates.nameplate5.kind, "mine")
    truthy(ns.Ground._plates.nameplate7.kind ~= "mine", "the stranger's totem is not mine")
    M.Update(AoEKingGround, 0.1)
    local cx, cy = iconCenter(ns.Ground._drawings.e1)
    local tx, ty = ns.Ground.Project(trueCam(), 12, 4, 0)
    near(cx, tx, 0.5) near(cy, ty, 0.5)
    -- my plate leaves and comes back (walked out of range): the GUID still proves it
    M.FireEvent("NAME_PLATE_UNIT_REMOVED", "nameplate5")
    M.Advance(5)
    M.FireEvent("NAME_PLATE_UNIT_ADDED", "nameplate5")
    eq(ns.Ground._plates.nameplate5.kind, "mine")
    eq(ns.Ground._plates.nameplate5.why, "guid")
end)

test("ground: after a /reload, of two same-name totems the one where mine should be is used", function()
    setup()
    ns.db.ground.smooth = false
    M.facing = 0.2
    M.positions.player = { 10, -3, 1 }
    cast(2, 8160)
    M.positions.player = { 0, 0, 1 }
    -- a calibrated camera from before
    local g = ns.Ground
    g._cam.ok, g._cam.yaw, g._cam.pitch, g._cam.time = true, TRUTH.yaw, TRUTH.pitch, M.time
    g._cam.yawOffset = TRUTH.yaw - M.facing
    M.Advance(60)
    g._cam.time = M.time
    local mx, my = g.Project(trueCam(), 10, -3, ns.db.ground.plateHeight)
    local sx, sy = g.Project(trueCam(), 2, 14, ns.db.ground.plateHeight)
    M.NewPlate("nameplate1", "Strength of Earth Totem", sx, sy, nil)
    M.NewPlate("nameplate2", "Strength of Earth Totem", mx, my, nil)
    M.FireEvent("NAME_PLATE_UNIT_ADDED", "nameplate1")
    M.FireEvent("NAME_PLATE_UNIT_ADDED", "nameplate2")
    eq(g._plates.nameplate1.kind, "candidate") eq(g._plates.nameplate2.kind, "candidate")
    M.Update(AoEKingGround, 0.1)
    local cx, cy = iconCenter(g._drawings.e2)
    local tx, ty = g.Project(trueCam(), 10, -3, 0)
    near(cx, tx, 1) near(cy, ty, 1)
end)

test("ground: with no nameplate, a dragged camera hides the areas instead of gluing them to the screen", function()
    local d = groundWith(12, 4)
    truthy(visibleCount(d) > 0, "drawn with the plate")
    M.plates.nameplate3 = nil
    M.FireEvent("NAME_PLATE_UNIT_REMOVED", "nameplate3")
    -- turning with the keyboard: camera and character turn together -> still right
    M.facing = 0.2 + 0.6
    TRUTH.yaw = 0.45 + 0.6
    giveUp()
    eq(ns.Ground._mode, "hold")
    local e = maxError(d, 12, 4, 20)
    truthy(e < 1, string.format("kept on the ground while turning with the keyboard (%.2f px)", e))
    -- left-drag orbits the camera alone: the old calibration no longer holds -> hidden
    -- (after the 0.35 s bridge for short losses)
    M.mouse.LeftButton = true
    M.Advance(0.5)
    M.Update(AoEKingGround, 0.1)
    M.mouse.LeftButton = false
    M.Advance(0.1)
    M.Update(AoEKingGround, 0.1)
    eq(ns.Ground._mode, "noAnchor")
    eq(visibleCount(d), 0)
    -- not silent: one chat warning after 3 s without an anchor
    M.printed = {}
    for _ = 1, 40 do M.Advance(0.1) M.Update(AoEKingGround, 0.1) end
    local warned = 0
    for _, line in ipairs(M.printed) do if line:find("nameplate is not on screen", 1, true) then warned = warned + 1 end end
    eq(warned, 1)
    TRUTH.yaw = 0.45
end)

test("ground: indoors (camera pushed in by walls) two totems also solve the camera distance", function()
    setup()
    ns.db.ground.smooth = false
    M.zoom, M.facing = 22, 0.2  -- zoom setting 22 yd, but walls keep the camera at 7 yd
    local spots = { [1] = { 9, 6, 8227 }, [3] = { 3, -9, 5394 } }
    for slot, sp in pairs(spots) do
        M.positions.player = { sp[1], sp[2], 1 }
        cast(slot, sp[3])
        local x, y = ns.Ground.Project(trueCam(7), sp[1], sp[2], ns.db.ground.plateHeight)
        M.NewPlate("nameplate" .. slot, SPELLS[sp[3]].name, x, y, true)
        M.FireEvent("NAME_PLATE_UNIT_ADDED", "nameplate" .. slot)
    end
    M.positions.player = { 0, 0, 1 }
    M.Update(AoEKingGround, 0.1)
    near(ns.Ground._cam.zoom, 7, 0.01, "real camera distance")
    near(ns.Ground._cam.pitch, TRUTH.pitch, 1e-3)
    eq(ns.Ground._mode, "full")
end)

test("ground: a nameplate pinned to the screen edge is not used as an anchor", function()
    local d = groundWith(12, 4)
    M.cvars.nameplateOtherBottomInset = "0.1" -- could not be turned off
    M.plates.nameplate3._cx, M.plates.nameplate3._cy = 700, 1080 * 0.1
    M.mouse.LeftButton = true
    M.Advance(0.5)
    M.Update(AoEKingGround, 0.1)
    M.mouse.LeftButton = false
    eq(ns.Ground._mode, "noAnchor")
    eq(visibleCount(d), 0)
end)

test("ground: login turns off nameplate pinning at the screen edges (inset CVars)", function()
    setup()
    for _, k in ipairs({ "nameplateOtherTopInset", "nameplateOtherBottomInset", "nameplateLargeTopInset", "nameplateLargeBottomInset" }) do
        truthy(ns.Ground.CVARS[k] == "-1", k)
    end
    M.cvars.nameplateOtherBottomInset = "0.1"
    ns.Ground.SetPlateCVars(true)
    eq(M.cvars.nameplateOtherBottomInset, "-1")
    ns.Ground.SetPlateCVars(false)
    eq(M.cvars.nameplateOtherBottomInset, "0.1")
end)

test("recorder: /aoe record saves samples and events, secret values as text", function()
    groundWith(12, 4)
    SlashCmdList.AOEKING("record 30")
    truthy(ns.RecorderModule.Active(), "recording")
    for _ = 1, 10 do M.Advance(0.25) M.Update(AoEKingGround, 0.25) end
    ns.RecorderModule.Event("test", M.Secret(), 1.23456)
    SlashCmdList.AOEKING("record stop")
    local diag = AoEKingDB.diag
    truthy(#diag.samples >= 8, "samples: " .. #diag.samples)
    local s = diag.samples[1]
    truthy(s.mine["2"] and s.mine["2"].plate and s.mine["2"].drawn, "plate and drawn centre recorded")
    local last = diag.events[#diag.events - 1]
    eq(last[3], "<secret>") eq(last[4], 1.235)
    eq(diag.cvars.cameraFov, "90")
    -- stops by itself
    SlashCmdList.AOEKING("record 10")
    for _ = 1, 60 do M.Advance(0.25) M.Update(AoEKingGround, 0.25) end
    truthy(not ns.RecorderModule.Active(), "stopped after its time")
end)


test("0.4.31 field checks: open the Shaman tab and compare tooltip, measured and drawn sizes", function()
    setup()
    SlashCmdList.AOEKING("config shaman")
    eq(ns.Config.currentTab, "shaman")
    SlashCmdList.AOEKING("config gear")
    eq(ns.Config.currentTab, "shaman")
    SlashCmdList.AOEKING("config totems")
    eq(ns.Config.currentTab, "shaman")
    ns.db.learnedRadii.strength = 30
    cast(2, 8160)
    SlashCmdList.AOEKING("record 30")
    M.Advance(0.25)
    M.Update(AoEKingGround, 0.25)
    local check = AoEKingDB.diag.radiusChecks[8160]
    eq(check.learned, 30)
    eq(check.tooltip, 20)
    eq(check.classic, 30)
    eq(check.used, 20)
    eq(#ns.log, 0, ns.log[1])
end)

test("0.4.31 recorder: a cast without coordinates survives the return to the open world", function()
    setup()
    M.instance = true
    cast(2, 8075)
    eq(ns.Tracker.active[2].n, nil)
    M.instance = false
    SlashCmdList.AOEKING("record 30")
    M.Advance(0.25)
    M.Update(AoEKingGround, 0.25)
    eq(#ns.log, 0, ns.log[1])
    local samples = AoEKingDB.diag.samples
    eq(samples[1].mine["2"].dist, "nil", "no invented distance")
    eq(M.userPin, nil)
    cast(2, 8075)
    M.positions.player = { 3, 4, 1 }
    M.Advance(0.25)
    M.Update(AoEKingGround, 0.25)
    eq(samples[2].mine["2"].dist, 5)
    eq(#ns.log, 0, ns.log[1])
end)

test("recorder: 'probe' calls SaveView(5) and keeps the camera CVars that change", function()
    groundWith(12, 4)
    M.camPitch = 30
    SlashCmdList.AOEKING("record 30 probe")
    local diag = AoEKingDB.diag
    eq(diag.probe, true)
    M.camPitch = 55
    for _ = 1, 4 do M.Advance(0.25) M.Update(AoEKingGround, 0.25) end
    SlashCmdList.AOEKING("record stop")
    local s = diag.samples[#diag.samples]
    eq(s.saveView, true)
    eq(s.camCVars.cameraSavedPitch, "55")
    eq(s.camCVars.cameraFov, nil) -- unchanged values are not repeated
end)


test("0.4.31 status and ordinary recording leave saved camera views alone", function()
    setup()
    local calls, save = 0, SaveView
    SaveView = function() calls = calls + 1 end
    SlashCmdList.AOEKING("record 30")
    SlashCmdList.AOEKING("status")
    M.Update(AoEKingGround, 0.3)
    SaveView = save
    eq(calls, 0)
    eq(#ns.log, 0, ns.log[1])
end)

test("status: an explicit developer probe shows the live camera read with SaveView(5)", function()
    setup()
    SlashCmdList.AOEKING("record 30 probe")
    M.liveCamera = { pitch = 47.5, dist = 21, yaw = 12 }
    M.printed = {}
    SlashCmdList.AOEKING("status")
    local found = false
    for _, line in ipairs(M.printed) do if line:find("live: 47.5° 21.0 yd yaw 12.0°", 1, true) then found = true end end
    truthy(found, "live camera in /aoe status")
    M.liveCamera = { pitch = 60, dist = 21, yaw = 12 }
    M.Advance(0.2)
    M.printed = {}
    SlashCmdList.AOEKING("status")
    found = false
    for _, line in ipairs(M.printed) do if line:find("live: 60.0° 21.0 yd yaw 12.0° (moving)", 1, true) then found = true end end
    truthy(found, "moving flag")
end)

test("profile: 0.4.5 turns 'nameplates at the feet' off once (friendly totem plates stay above the head)", function()
    setup({ db = { version = 6, profiles = { ["Muumuu - Nightslayer"] = { ground = { platesAtBase = true } } } } })
    eq(ns.db.ground.platesAtBase, false)
end)

test("profile: 0.4.1 turns the facing estimate off once", function()
    setup({ db = { version = 4, profiles = { ["Muumuu - Nightslayer"] = { ground = { estimate = true } } } } })
    eq(ns.db.ground.estimate, false)
    eq(AoEKingDB.version, 13)
end)

test("profile: 0.4.25 drops the totem-icon fill left by the 01:08 test (neutral color only)", function()
    setup({ db = { version = 9, profiles = { ["Muumuu - Nightslayer"] = { ground = { discTexture = "icon", iconOpacity = 0.22 } } } } })
    eq(ns.db.ground.discTexture, nil)
    eq(ns.db.ground.iconOpacity, nil)
    eq(AoEKingDB.version, 13)
end)


-- v0.4.2: Forever refuses GetCenter() on nameplates ("Can't measure restricted regions")
local function refuseMeasuring(plate)
    plate.GetCenter = function()
        error("NamePlate13:GetCenter(): Action[FrameMeasurement] failed because[Can't measure restricted regions]")
    end
end

local function attachedSetup()
    setup()
    ns.db.ground.smooth = false
    ns.db.ground.platesAtBase = false
    M.zoom = 15
    M.facing = TRUTH.yaw                       -- camera behind the character
    ns.db.ground.tilt = math.deg(TRUTH.pitch)  -- tilt setting matches the real camera
    M.positions.player = { 12, 4, 1 }
    cast(1, 8190)
    M.positions.player = { 0, 0, 1 }
    M.Advance(0.3)
    local x, y = ns.Ground.Project(trueCam(), 12, 4, ns.db.ground.plateHeight)
    local plate = M.NewPlate("nameplate13", "Magma Totem", x, y, nil)
    refuseMeasuring(plate)
    M.FireEvent("NAME_PLATE_UNIT_ADDED", "nameplate13")
    M.Update(AoEKingGround, 0.1)
    eq(ns.Ground._mode, "starting", "no guessed circle while the camera is being looked for")
    giveUp()
    return ns.Ground._drawings.e1, plate
end

local function absCenter(d, plate)
    local ic = d.icon._lastPoint
    return plate._cx + ic[4], plate._cy + ic[5] - 6
end

test("forever: plates cannot be measured -> the area is a child of the totem's nameplate", function()
    local d, plate = attachedSetup()
    eq(#ns.log, 0, "no error logged: " .. table.concat(ns.log, " | "))
    eq(ns.Ground._mode, "attached")
    eq(d.box._calls.SetParent[1], plate)
    local bp = d.box._lastPoint
    eq(bp[2], plate) eq(bp[3], "CENTER")
    truthy(visibleCount(d) > 0, "drawn")
    local cx, cy = absCenter(d, plate)
    local tx, ty = ns.Ground.Project(trueCam(), 12, 4, 0)
    near(cx, tx, 0.5, "center x at the totem's foot") near(cy, ty, 0.5, "center y at the totem's foot")
    eq(ns.Ground._refusedCount, 1) -- asked once, not every frame
end)

test("0.4.22 plate style: no marker by default; ONE transparent disc + ring on the totem's nameplate", function()
    local d, plate = attachedSetup()
    ns.db.ground.navAnchor = "off" -- the nameplate-only drawing (no marker at all)
    ns.db.ground.style = "plate" -- the single ellipse of 0.4.22
    local places = 0
    local orig = C_Map.SetUserWaypoint
    C_Map.SetUserWaypoint = function(pt) places = places + 1 return orig(pt) end
    for _ = 1, 30 do M.Advance(1 / 30) M.Update(AoEKingGround, 1 / 30) end
    C_Map.SetUserWaypoint = orig
    eq(places, 0, "no marker placed (no pin on the minimap)")
    eq(d.box._calls.SetParent[1], plate)
    eq(d.disc, nil)
    eq(d.fillTexture, nil)
    truthy(d.ring:IsShown(), "ring shown")
    for _, ln in ipairs(d.lines) do eq(ln:IsShown(), false) end
    eq(d.ring._lastPoint[2], d.box)
    truthy(tostring(d.ring._texture):find("ring"))
    eq(d.ring._color[4], 0.60)
    -- with the model camera equal to the real one, the disc covers the real ground circle
    local r = 8 -- Magma Totem
    local minx, maxx, miny, maxy = 1e9, -1e9, 1e9, -1e9
    for k = 0, 71 do
        local t = 2 * math.pi * k / 72
        local x, y = ns.Ground.Project(trueCam(), 12 + r * math.cos(t), 4 + r * math.sin(t), 0)
        minx, maxx, miny, maxy = math.min(minx, x), math.max(maxx, x), math.min(miny, y), math.max(maxy, y)
    end
    local px, py = ns.Ground.Project(trueCam(), 12, 4, ns.db.ground.plateHeight) -- the plate's center
    local w, h = d.ring._w, d.ring._h
    local cx, cy = px + d.ring._lastPoint[4], py + d.ring._lastPoint[5]
    near(w / (maxx - minx), 1, 0.06, "width vs the real circle")
    near(h / (maxy - miny), 1, 0.06, "height vs the real circle")
    near(cx, (minx + maxx) / 2, 3, "center x") near(cy, (miny + maxy) / 2, 3, "center y")
    -- a still camera sends nothing; zooming out makes it smaller
    local c0 = ns.Ground.calls
    for _ = 1, 30 do M.Advance(1 / 30) M.Update(AoEKingGround, 1 / 30) end
    truthy(ns.Ground.calls - c0 <= 2, "only the timer text changes with a still camera: " .. (ns.Ground.calls - c0))
    M.zoom = 30
    M.Update(AoEKingGround, 1 / 30)
    truthy(d.ring._w < w * 0.75, string.format("zoom 15 -> 30: %.0f -> %.0f px", w, d.ring._w))
end)

test("0.4.22 performance: a totem on its nameplate, camera turning every frame", function()
    local d, plate = attachedSetup()
    ns.db.ground.style = "plate"
    local t0 = os.clock()
    local c0 = ns.Ground.calls
    for i = 1, 600 do
        M.facing = TRUTH.yaw + i * 0.01
        M.Advance(1 / 60)
        M.Update(AoEKingGround, 1 / 60)
    end
    local per = (ns.Ground.calls - c0) / 600
    out(string.format("        %.3f ms per frame, %.1f pieces sent per frame per area", (os.clock() - t0) * 1000 / 600, per))
    truthy(per <= 8, "pieces per frame: " .. per)
end)

test("forever: the camera orbits alone -> the area still sits at the totem (the game moves it)", function()
    local d, plate = attachedSetup()
    -- up to ~70 degrees of orbit; beyond that only "nameplates at the feet" stays exact (next test)
    for _, view in ipairs({ { TRUTH.yaw + 1.2, 41 }, { TRUTH.yaw - 1.2, 41 }, { TRUTH.yaw + 0.6, 41 } }) do
        local truthYaw = view[1]
        local saved = TRUTH.yaw
        TRUTH.yaw = truthYaw
        local x, y = ns.Ground.Project(trueCam(), 12, 4, ns.db.ground.plateHeight)
        TRUTH.yaw = saved
        if x then
            plate._cx, plate._cy = x, y -- the game moved the plate; we never measured it
            M.Update(AoEKingGround, 0.1)
            local cx, cy = absCenter(d, plate)
            TRUTH.yaw = truthYaw
            local fx, fy = ns.Ground.Project(trueCam(), 12, 4, 0)
            TRUTH.yaw = saved
            local err = math.sqrt((cx - fx) ^ 2 + (cy - fy) ^ 2)
            -- nameplate above the head: the plate-to-foot gap depends on the unknown camera angle
            -- fallback mode (no navigation marker): the plate-to-foot gap needs the unknown camera angle
            truthy(err < 80, string.format("%.1f px from the totem's foot at yaw %.2f", err, truthYaw))
        end
    end
end)

test("forever: an error inside the update never leaves areas frozen on the screen", function()
    local d = attachedSetup()
    truthy(visibleCount(d) > 0, "drawn first")
    local real = ns.Tracker.PlayerPosition
    ns.Tracker.PlayerPosition = function() error("boom") end
    M.Update(AoEKingGround, 0.1)
    ns.Tracker.PlayerPosition = real
    eq(visibleCount(d), 0)
    eq(d.icon:IsShown(), false)
end)

test("forever: when the plate goes away the box leaves the (reused) plate frame", function()
    local d, plate = attachedSetup()
    M.FireEvent("NAME_PLATE_UNIT_REMOVED", "nameplate13")
    eq(d.attached, nil)
    eq(d.box._calls.SetParent[1], AoEKingGround)
    eq(visibleCount(d), 0)
end)

test("forever: with nameplates at the feet the area sits exactly at the totem for any camera", function()
    setup()
    ns.db.ground.smooth = false
    ns.db.ground.platesAtBase = true
    ns.Ground.Apply()
    M.zoom, M.facing = 15, 0.2 -- camera NOT behind the character (yaw 0.45 vs facing 0.2)
    M.positions.player = { 12, 4, 1 }
    cast(1, 8190)
    M.positions.player = { 0, 0, 1 }
    M.Advance(0.3)
    local plate = M.NewPlate("nameplate13", "Magma Totem", 0, 0, nil)
    refuseMeasuring(plate)
    M.FireEvent("NAME_PLATE_UNIT_ADDED", "nameplate13")
    giveUp()
    local d
    for _, yaw in ipairs({ 0.45, 1.6, -1.0, 2.7 }) do
        local saved = TRUTH.yaw
        TRUTH.yaw = yaw
        local x, y = ns.Ground.Project(trueCam(), 12, 4, 0) -- the game puts the plate at the foot
        if x then
            plate._cx, plate._cy = x, y
            M.Update(AoEKingGround, 0.1)
            d = ns.Ground._drawings.e1
            local cx, cy = absCenter(d, plate)
            local err = math.sqrt((cx - x) ^ 2 + (cy - y) ^ 2)
            truthy(err < 0.5, string.format("%.2f px off at yaw %.2f", err, yaw))
        end
        TRUTH.yaw = saved
    end
    eq(M.cvars.nameplateOtherAtBase, nil) -- not a CVar in the simulator: left alone
end)

test("forever: 'at the feet' sets nameplateOtherAtBase and gives the player's value back", function()
    setup()
    M.cvars.nameplateOtherAtBase = "0"
    ns.db.ground.platesAtBase = true
    ns.Ground.SetPlateCVars(true)
    eq(M.cvars.nameplateOtherAtBase, "1")
    ns.db.ground.platesAtBase = false
    ns.Ground.SetPlateCVars(true)
    eq(M.cvars.nameplateOtherAtBase, "0")
end)


test("forever: the real camera from SaveView(5) (cameraPitchE/DistanceE) shapes the attached area", function()
    setup()
    SlashCmdList.AOEKING("record 30 probe")
    ns.db.ground.smooth = false
    ns.db.ground.platesAtBase = true
    ns.db.ground.tilt = 35 -- wrong on purpose: the live value must win
    M.facing = TRUTH.yaw
    M.positions.player = { 12, 4, 1 }
    cast(1, 8190)
    M.positions.player = { 0, 0, 1 }
    M.Advance(0.3)
    local plate = M.NewPlate("nameplate13", "Magma Totem", 0, 0, nil)
    refuseMeasuring(plate)
    M.FireEvent("NAME_PLATE_UNIT_ADDED", "nameplate13")
    -- the player moves the camera once: from then on the saved-view values are trusted
    M.liveCamera = { pitch = 30, dist = 20 }
    giveUp()
    M.Advance(0.2)
    local d
    for _, cfg in ipairs({ { 41, 15 }, { 62, 15 }, { 25, 30 }, { 70, 8 } }) do
        local pitchDeg, zoom = cfg[1], cfg[2]
        M.zoom = 39 -- GetCameraZoom may differ (zoom target): the saved view distance wins
        M.liveCamera = { pitch = pitchDeg, dist = zoom }
        M.Advance(0.2)
        local savedP = TRUTH.pitch
        TRUTH.pitch = math.rad(pitchDeg)
        local x, y = ns.Ground.Project(trueCam(zoom), 12, 4, 0)
        plate._cx, plate._cy = x, y
        M.Update(AoEKingGround, 0.1)
        d = ns.Ground._drawings.e1
        local worst = maxError(d, 12, 4, ns.Tracker.active[1].radius, trueCam(zoom), x, y)
        TRUTH.pitch = savedP
        truthy(worst < 0.5, string.format("tilt %d zoom %d: %.2f px off", pitchDeg, zoom, worst))
        truthy(ns.Ground._mode:find("attached%+") ~= nil, "live mode: " .. tostring(ns.Ground._mode))
    end
end)


test("forever: a saved-view camera that never changes is ignored (stale values made far circles tiny)", function()
    setup()
    SlashCmdList.AOEKING("record 30 probe")
    ns.db.ground.smooth = false
    ns.db.ground.tilt = 41
    M.zoom, M.facing = 15, TRUTH.yaw
    M.positions.player = { 12, 4, 1 }
    cast(1, 8190)
    M.positions.player = { 0, 0, 1 }
    M.Advance(0.3)
    local plate = M.NewPlate("nameplate13", "Magma Totem", 0, 0, nil)
    refuseMeasuring(plate)
    M.FireEvent("NAME_PLATE_UNIT_ADDED", "nameplate13")
    M.liveCamera = { pitch = -1.58, dist = 39 } -- left over from an old session, never moves
    for _ = 1, 10 do M.Advance(0.1) M.Update(AoEKingGround, 0.1) end
    eq(ns.Ground._mode, "attached")
    local d = ns.Ground._drawings.e1
    local x, y = ns.Ground.Project(trueCam(), 12, 4, ns.db.ground.plateHeight)
    plate._cx, plate._cy = x, y
    M.Update(AoEKingGround, 0.1)
    local e = maxError(d, 12, 4, ns.Tracker.active[1].radius, trueCam(), x, y)
    truthy(e < 1, string.format("uses zoom and tilt, not the stale values (%.1f px)", e))
end)

test("recorder: records by itself after login, quietly, with buff and raw camera values", function()
    setup()
    ns.db.ground.enabled = true
    ns.db.ground.autoRecord = true -- the option in the Shaman tab
    M.printed = {}
    M.FireEvent("PLAYER_ENTERING_WORLD")
    truthy(ns.RecorderModule.Active(), "auto recording")
    eq(AoEKingDB.diag.auto, true)
    M.positions.player = { 12, 4, 1 }
    cast(2, 8075)
    M.positions.player = { 0, 0, 1 }
    for _ = 1, 6 do M.Advance(0.25) M.Update(AoEKingGround, 0.25) end
    local s = AoEKingDB.diag.samples[#AoEKingDB.diag.samples]
    truthy(s.raw and s.raw.cameraFov ~= nil, "raw camera cvars")
    truthy(s.mine["2"] and s.mine["2"].dist and s.mine["2"].dist > 10, "distance to the totem")
    for _, line in ipairs(M.printed) do truthy(not line:find("Recording", 1, true), "quiet") end
end)


-- 0.5.0: the game's navigation marker gives the real camera
local function navSync(pn, pw)
    -- what the game does: draw the pin's spot (at the player's height) on screen, or say it can't
    local n, w = M.PinWorld()
    if not n then M.navValid = false return end
    local x, y = ns.Ground.Project(trueCam(), n - pn, w - pw, 0)
    if x and x > 0 and x < 1920 and y > 0 and y < 1080 then
        M.navValid, M.navClamped = true, false
        M.navFrame._cx, M.navFrame._cy = x, y
    else
        M.navValid, M.navClamped = true, true
        M.navFrame._cx, M.navFrame._cy = 0, 0
    end
end

-- frame by frame like the game (30 fps): the tracker needs a few readings of different points
local function runNav(steps)
    local good = 0
    for _ = 1, (steps or 12) * 4 do
        navSync(0, 0)
        M.Update(AoEKingGround, 1 / 30)
        M.Advance(1 / 30)
        good = ns.Ground._mode == "nav" and good + 1 or 0
        if good >= 8 then break end
    end
    navSync(0, 0)
    M.Update(AoEKingGround, 1 / 30)
    return ns.Ground._mode == "nav"
end

test("nav: the marker gives the real camera; the area lies on the ground for any orbit, tilt and zoom", function()
    setup()
    M.navOn = true
    ns.db.ground.navAnchor = "always" -- legacy Track.lua solver test
    ns.db.ground.oldTracker = true
    ns.db.ground.smooth = false
    M.zoom, M.facing = 15, 0.2
    M.positions.player = { 12, 4, 1 }
    cast(1, 8190) -- Magma Totem, no nameplate at all
    M.positions.player = { 0, 0, 1 }
    local radius = ns.Tracker.active[1].radius
    local saved = { TRUTH.yaw, TRUTH.pitch }
    local function restore() TRUTH.yaw, TRUTH.pitch = saved[1], saved[2] end
    local ok, err = pcall(function()
    local prev = { 0.2, 41, 15 }
    TRUTH.yaw, TRUTH.pitch, M.zoom = prev[1], math.rad(prev[2]), prev[3]
    truthy(runNav(20), "first solve")
    for _, v in ipairs({ { 0.2, 41, 15 }, { 0.9, 41, 15 }, { -0.7, 60, 22 }, { 1.6, 25, 9 }, { 3.1, 50, 30 }, { -2.4, 35, 12 } }) do
        -- the player moves the camera smoothly (as in the game, ~30 frames a second)
        local steps = 24
        for k = 1, steps do
            local t = k / steps
            TRUTH.yaw = prev[1] + (v[1] - prev[1]) * t
            TRUTH.pitch = math.rad(prev[2] + (v[2] - prev[2]) * t)
            M.zoom = prev[3] + (v[3] - prev[3]) * t
            navSync(0, 0)
            M.Update(AoEKingGround, 0.033)
            M.Advance(0.033)
        end
        prev = v
        truthy(runNav(20), string.format("camera solved at yaw %.1f tilt %d zoom %d (nav: %s)", v[1], v[2], v[3], ns.Nav.Reason()))
        if os.getenv("NAVDBG") then
            local n, w = M.PinWorld()
            io.stderr:write(string.format("DBG yaw %.2f->%.3f pitch %.1f->%.2f rms %s pin %.1f,%.1f screen %.0f,%.0f valid %s clamp %s", v[1], ns.Ground._cam.yaw, v[2], math.deg(ns.Ground._cam.pitch), tostring(ns.Ground._cam.rms), n, w, M.navFrame._cx, M.navFrame._cy, tostring(M.navValid), tostring(M.navClamped)) .. "\n")
        end
        near(ns.Ground._cam.yaw % (2 * math.pi), v[1] % (2 * math.pi), 1e-3, "yaw")
        near(ns.Ground._cam.pitch, math.rad(v[2]), 1e-3, "pitch")
        local d = ns.Ground._drawings.e1
        if visibleCount(d) > 0 then
            local e = maxError(d, 12, 4, radius)
            truthy(e < 1, string.format("yaw %.1f tilt %d zoom %d: %.2f px from the real ground circle", v[1], v[2], v[3], e))
        end
    end
    end)
    restore()
    if not ok then error(err, 0) end
end)

-- largest distance (px) between the drawn outline and the true circle, same angles
local function outlineError(d, tn, tw, r)
    local worst, n = 0, 0
    local c = trueCam()
    for k, ln in ipairs(d.lines) do
        if ln:IsShown() and ln._end then
            local t = 2 * math.pi * ln._k.hi / ns.Ground.SECTORS
            local x, y = ns.Ground.Project(c, tn + r * math.cos(t), tw + r * math.sin(t), 0)
            -- only what the player sees: points on the screen (far behind/at the camera plane they fly off)
            if x and x > 0 and x < 1920 and y > 0 and y < 1080 then
                worst = math.max(worst, math.sqrt((x - ln._end[1]) ^ 2 + (y - ln._end[2]) ^ 2))
                n = n + 1
            end
        end
    end
    return worst, n
end

local function trackerSetup(truth)
    setup()
    M.navOn = true
    ns.db.ground.navAnchor = "always" -- legacy Track.lua solver tests
    ns.db.ground.oldTracker = true
    ns.db.ground.smooth = false
    M.zoom, M.facing = truth.zoom or 18, 0.2
    M.positions.player = { 6, 2, 1 }
    cast(2, 8075) -- Strength of Earth, 20 yd, no nameplate (only the marker)
    M.positions.player = { 0, 0, 1 }
    TRUTH.yaw, TRUTH.pitch, TRUTH.ht, TRUTH.dist = truth.yaw or 0.3, math.rad(truth.pitch or 35), truth.ht, truth.dist
end
local function trackerRestore(saved) TRUTH.yaw, TRUTH.pitch, TRUTH.ht, TRUTH.dist = saved[1], saved[2], nil, nil end
local function frames(n, fps, each)
    for i = 1, n do
        if each then each(i) end
        navSync(0, 0)
        M.Update(AoEKingGround, 1 / fps)
        M.Advance(1 / fps)
    end
end

test("tracker: under a roof (camera pushed to 60% of the zoom) the real distance is found; area on the ground", function()
    local saved = { TRUTH.yaw, TRUTH.pitch }
    local ok, err = pcall(function()
        trackerSetup({ zoom = 25, dist = 15, pitch = 30 })
        frames(40, 60)
        eq(ns.Ground._mode, "nav")
        near(ns.Track.state.dist, 15, 0.05, "real distance")
        local d = ns.Ground._drawings.e2
        local e, n = outlineError(d, 6, 2, 20)
        out(string.format("        roof (real distance 15 yd, zoom 25): %.2f px, distance found %.3f yd", e, ns.Track.state.dist))
        truthy(n > 12 and e < 1.5, string.format("outline %.2f px from the real circle (%d points)", e, n))
        truthy(maxError(d, 6, 2, 20) < 1.5, "edge on the ground")
    end)
    trackerRestore(saved)
    if not ok then error(err, 0) end
end)

test("tracker: learns the camera aim height (Tauren 2.25 yd measured on Forever) and saves it", function()
    local saved = { TRUTH.yaw, TRUTH.pitch }
    local ok, err = pcall(function()
        trackerSetup({ zoom = 20, pitch = 32, ht = 2.25 })
        ns.db.ground.aimHeight = nil
        near(ns.Track.AimHeight(), 1.8, 1e-9, "unknown race starts at 1.8")
        frames(360, 60) -- 6 s with a still camera
        out(string.format("        aim height learned in 6 s: %.3f yd (true 2.25)", ns.db.ground.aimHeight))
        near(ns.db.ground.aimHeight, 2.25, 0.05, "learned aim height")
        local e = outlineError(ns.Ground._drawings.e2, 6, 2, 20)
        truthy(e < 2, string.format("outline %.2f px", e))
        -- a Tauren starts from the measured value
        ns.db.ground.aimHeight = nil
        M.race = "Tauren"
        near(ns.Track.AimHeight(), 2.25, 1e-9, "Tauren default")
        M.race = nil
    end)
    trackerRestore(saved)
    if not ok then error(err, 0) end
end)

test("tracker: turning at 45 deg/s, 100 frames a second, the outline stays on the ground (few px)", function()
    local saved = { TRUTH.yaw, TRUTH.pitch }
    local ok, err = pcall(function()
        trackerSetup({ zoom = 22, pitch = 30 })
        if os.getenv("TRKDBG2") then dofile("/tmp/dbg_track2.lua")(ns) end
        frames(30, 100)
        local errs = {}
        frames(300, 100, function(i)
            TRUTH.yaw = 0.3 + math.rad(45) * i / 100
            TRUTH.pitch = math.rad(30 + 8 * math.sin(i / 60))
            if os.getenv("TRKDBG") and i % 10 == 0 then
                local st = ns.Track.state
                io.stderr:write(string.format("i=%d true yaw %.3f pitch %.1f | trk ok=%s yaw %.3f rate %.2f pitch %.1f dist %.2f rms %s buf %d reason %s mode %s idx %d clamp %s\n",
                    i, TRUTH.yaw, math.deg(TRUTH.pitch), tostring(st.ok), st.yaw or -9, st.yawRate or 0, math.deg(st.pitch or 0), st.dist or 0,
                    tostring(st.rms and string.format("%.2f", st.rms)), #ns.Track.buf, tostring(st.reason), tostring(ns.Ground._mode), st.idx, tostring(M.navClamped)))
            end
        end)
        -- measure after each frame of a further second
        for i = 1, 100 do
            TRUTH.yaw = TRUTH.yaw + math.rad(45) / 100
            navSync(0, 0)
            M.Update(AoEKingGround, 0.01)
            M.Advance(0.01)
            local e, n = outlineError(ns.Ground._drawings.e2, 6, 2, 20)
            if n > 10 then errs[#errs + 1] = e end
            if os.getenv("TRKDBG3") and i % 20 == 0 then
                local b = ns.Ground._lastBase
                io.stderr:write(string.format("true yaw %.4f pitch %.3f | drawn yaw %.4f pitch %.3f zoom %.2f target %.2f | track yaw %.4f | err %.1f mode %s\n",
                    TRUTH.yaw, TRUTH.pitch, b.yaw or -9, b.pitch or -9, b.zoom, b.target, ns.Track.state.yaw or -9, e, tostring(ns.Ground._mode)))
            end
        end
        table.sort(errs)
        truthy(#errs > 80, "frames measured: " .. #errs)
        local med, worst = errs[math.floor(#errs / 2)], errs[#errs]
        out(string.format("        45 deg/s at 100 fps: median %.2f px, worst %.2f px (on screen)", med, worst))
        truthy(med < 2 and worst < 6, string.format("median %.2f px, worst %.2f px", med, worst))
    end)
    trackerRestore(saved)
    if not ok then error(err, 0) end
end)

test("tracker: totems dropped IN combat get the real camera at once (the marker moves in combat)", function()
    local saved = { TRUTH.yaw, TRUTH.pitch }
    local ok, err = pcall(function()
        setup()
        M.navOn = true
    ns.db.ground.navAnchor = "always" -- legacy Track.lua solver test
    ns.db.ground.oldTracker = true
        ns.db.ground.smooth = false
        M.zoom, M.facing = 20, 0.2
        M.combat = true -- combat first, then the totems (12/12, 0.4.14 recording)
        M.positions.player = { 6, 2, 1 }
        cast(2, 8075)
        M.positions.player = { 0, 0, 1 }
        TRUTH.yaw, TRUTH.pitch = 0.3, math.rad(35)
        frames(30, 60, function(i) TRUTH.yaw = 0.3 + math.rad(30) * i / 60 end)
        eq(ns.Ground._mode, "nav")
        truthy(M.navSetCount > 20, "the marker moved in combat: " .. M.navSetCount)
        local e = outlineError(ns.Ground._drawings.e2, 6, 2, 20)
        out(string.format("        totems dropped in combat, turning: %.2f px", e))
        truthy(e < 2, string.format("outline %.2f px in combat", e))
    end)
    M.combat = false
    trackerRestore(saved)
    if not ok then error(err, 0) end
end)

test("tracker: with the world map open the marker stays; one point keeps the angles (distance trusted)", function()
    local saved = { TRUTH.yaw, TRUTH.pitch }
    local ok, err = pcall(function()
        trackerSetup({ zoom = 20, dist = 18, pitch = 35 }) -- a wall: real distance 18, zoom 20
        frames(40, 60)
        M.worldMapShown = true
        local count = M.navSetCount
        frames(60, 60, function(i) TRUTH.yaw = 0.3 + math.rad(20) * i / 60 end)
        eq(M.navSetCount, count, "no pin change with the map open")
        eq(ns.Ground._mode, "nav")
        local e = outlineError(ns.Ground._drawings.e2, 6, 2, 20)
        out(string.format("        world map open, one fixed point, 20 deg turn: %.2f px", e))
        truthy(e < 3, string.format("outline %.2f px", e))
    end)
    M.worldMapShown = false
    trackerRestore(saved)
    if not ok then error(err, 0) end
end)

test("tracker: gaps without readings never switch the drawing to another method (no flicker)", function()
    local saved = { TRUTH.yaw, TRUTH.pitch }
    local ok, err = pcall(function()
        trackerSetup({ zoom = 20, pitch = 35 })
        frames(40, 60)
        local modes = {}
        for i = 1, 120 do
            TRUTH.yaw = 0.3 + math.rad(30) * i / 60
            navSync(0, 0)
            if i % 3 == 0 then M.navValid = false end -- every third frame the game gives nothing usable
            M.Update(AoEKingGround, 1 / 60)
            M.Advance(1 / 60)
            modes[ns.Ground._mode] = (modes[ns.Ground._mode] or 0) + 1
        end
        eq(modes.nav, 120, "always the tracker: " .. (function() local t = {} for k, v in pairs(modes) do t[#t + 1] = k .. "=" .. v end return table.concat(t, " ") end)())
        local e = outlineError(ns.Ground._drawings.e2, 6, 2, 20)
        truthy(e < 3, string.format("outline %.2f px", e))
    end)
    trackerRestore(saved)
    if not ok then error(err, 0) end
end)

test("0.4.16 nav: my totem is drawn on its ground even with its nameplate on screen (plate height unknown)", function()
    local saved = { TRUTH.yaw, TRUTH.pitch }
    local ok, err = pcall(function()
        trackerSetup({ zoom = 20, pitch = 33 })
        frames(30, 60)
        eq(ns.Ground._mode, "nav")
        -- the game shows the totem's nameplate 1 yd higher than the addon's guess, and refuses measuring it
        local x, y = ns.Ground.Project(trueCam(), 6, 2, ns.db.ground.plateHeight + 1)
        local plate = M.NewPlate("nameplate7", "Strength of Earth Totem", x, y, nil)
        refuseMeasuring(plate)
        M.FireEvent("NAME_PLATE_UNIT_ADDED", "nameplate7")
        frames(10, 60, function(i) TRUTH.pitch = math.rad(33 + i) end)
        eq(ns.Ground._mode, "nav")
        local d = ns.Ground._drawings.e2
        eq(d.attached, nil, "not hung on the nameplate")
        local e, n = outlineError(d, 6, 2, 20)
        truthy(n > 20 and e < 1.5, string.format("outline %.2f px from the real circle (%d points)", e, n))
    end)
    trackerRestore(saved)
    if not ok then error(err, 0) end
end)

test("0.4.16 drawing: outline lines do not snap to whole pixels (no shimmer)", function()
    local saved = { TRUTH.yaw, TRUTH.pitch }
    local ok, err = pcall(function()
        trackerSetup({ zoom = 20, pitch = 33 })
        frames(20, 60)
        local d = ns.Ground._drawings.e2
        truthy(d and #d.lines > 0, "drawing exists")
        for _, ln in ipairs(d.lines) do eq(ln._snap, false) eq(ln._texelBias, 0) end
        eq(d.fillTexture, nil)
    end)
    trackerRestore(saved)
    if not ok then error(err, 0) end
end)

test("0.4.18 performance: still camera + parked marker = nothing sent to the game; turning = only what moved", function()
    local saved = { TRUTH.yaw, TRUTH.pitch }
    local ok, err = pcall(function()
        trackerSetup({ zoom = 20, pitch = 33 })
        frames(90, 60)
        truthy(ns.Track.state.parked, "parked")
        local c0 = ns.Ground.calls
        frames(60, 60)
        local still = (ns.Ground.calls - c0) / 60
        -- only the timer text changes once a second
        truthy(still < 0.1, "pieces per frame with a still camera: " .. still)
        c0 = ns.Ground.calls
        frames(60, 60, function(i) TRUTH.yaw = 0.3 + math.rad(30) * i / 60 end)
        local moving = (ns.Ground.calls - c0) / 60
        truthy(moving > 0 and moving < 200, "pieces per frame turning: " .. moving)
        out(string.format("        pieces sent per frame: still %.1f, turning %.1f (0.4.17: ~480 per area, always)", still, moving))
    end)
    trackerRestore(saved)
    if not ok then error(err, 0) end
end)

test("0.4.21 tracker: a camera that jumps (mouse drag steps) is right on the next frame", function()
    local saved = { TRUTH.yaw, TRUTH.pitch }
    local ok, err = pcall(function()
        trackerSetup({ zoom = 30, pitch = 35 })
        frames(40, 60)
        local worst, sum, n = 0, 0, 0
        for k = 1, 12 do
            -- 4 degrees in one frame, then 4 frames still (as the dragging tool does)
            TRUTH.yaw = TRUTH.yaw + math.rad(4)
            for j = 1, 5 do
                navSync(0, 0)
                M.Update(AoEKingGround, 1 / 60)
                M.Advance(1 / 60)
                if j >= 2 then
                    local e, cnt = outlineError(ns.Ground._drawings.e2, 6, 2, 20)
                    if cnt > 10 then worst = math.max(worst, e) sum = sum + e n = n + 1 end
                end
            end
        end
        out(string.format("        4-degree jumps: frames after a jump %.2f px avg, worst %.2f px", sum / math.max(1, n), worst))
        truthy(worst < 3, "worst " .. worst)
    end)
    trackerRestore(saved)
    if not ok then error(err, 0) end
end)

test("0.4.18 developer panel: opens, refreshes and toggles without errors", function()
    setup()
    _G.GetFramerate = _G.GetFramerate or function() return 77 end
    ns.Dev.TogglePanel()
    local p = _G.AoEKingDevPanel
    truthy(p, "panel exists")
    M.Advance(0.6)
    M.Update(p, 0.6)
    ns.db.ground.navAnchor = "always"
    ns.Dev.ToggleMarker()
    eq(ns.db.ground.navAnchor, "off")
    ns.Dev.ToggleMarker()
    truthy(ns.db.ground.navAnchor ~= "off", "marker back on")
    ns.Dev.PinNear("30")
    eq(ns.Track.candidateScale, 0.3)
    ns.Dev.PinNear("1")
    ns.Dev.PinScan()
    ns.Dev.TogglePanel()
end)

test("0.4.16 tracker: a still camera parks the marker (calm minimap); moving it resumes at once", function()
    local saved = { TRUTH.yaw, TRUTH.pitch }
    local ok, err = pcall(function()
        trackerSetup({ zoom = 20, pitch = 33, ht = 1.8 })
        local places = 0
        local orig = C_Map.SetUserWaypoint
        C_Map.SetUserWaypoint = function(pt) places = places + 1 return orig(pt) end
        frames(90, 60) -- 1.5 s still
        truthy(ns.Track.state.parked, "parked after half a second of a still camera")
        local before = places
        frames(120, 60) -- 2 s more, still
        eq(places, before, "the marker did not move while parked")
        eq(ns.Ground._mode, "nav")
        truthy(outlineError(ns.Ground._drawings.e2, 6, 2, 20) < 1, "on the ground while parked")
        -- the player turns the camera: the marker moves again and the outline follows
        local function step(fps, change)
            change()
            navSync(0, 0)
            M.Update(AoEKingGround, 1 / fps)
            M.Advance(1 / fps)
            local e, n = outlineError(ns.Ground._drawings.e2, 6, 2, 20)
            return n > 10 and e or 0
        end
        local worst = 0
        for i = 1, 60 do
            local e = step(60, function() TRUTH.yaw = 0.3 + math.rad(40) * i / 60 end)
            if os.getenv("PARKDBG") and i <= 8 then io.stderr:write(string.format("i=%d err %.2f how %s\n", i, e, tostring(ns.Track.state.how))) end
            worst = math.max(worst, e)
        end
        truthy(places > before + 30, "visiting points again: " .. (places - before))
        truthy(worst < 4, string.format("worst %.2f px while turning after parking", worst))
        out(string.format("        parked 2 s without moving the marker; turning after it: worst %.2f px", worst))
        -- a tiny drift (0.05 deg per frame) cannot pile up: the parked point notices within 0.75 px
        frames(60, 60)
        truthy(ns.Track.state.parked, "parked again")
        local drift = 0
        for _ = 1, 120 do drift = math.max(drift, step(60, function() TRUTH.yaw = TRUTH.yaw + math.rad(0.05) end)) end
        truthy(drift < 3, string.format("slow drift: worst %.2f px", drift))
        out(string.format("        slow drift 3 deg/s while parked: worst %.2f px", drift))
        C_Map.SetUserWaypoint = orig
    end)
    trackerRestore(saved)
    if not ok then error(err, 0) end
end)

test("0.4.16 tracker: a wrong saved aim height (0.4.14 left 1.7 for a 2.25 camera) is fixed in about a second", function()
    local saved = { TRUTH.yaw, TRUTH.pitch }
    local ok, err = pcall(function()
        trackerSetup({ zoom = 20, pitch = 38, ht = 2.25 })
        ns.db.ground.aimHeight = 1.699
        local t0 = M.time
        local fixedAt
        frames(240, 60, function(i)
            if not fixedAt and math.abs((ns.db.ground.aimHeight or 0) - 2.25) < 0.05 then fixedAt = M.time - t0 end
            if os.getenv("AIMDBG") and i % 10 == 0 then
                local st = ns.Track.state
                io.stderr:write(string.format("t=%.2f aim %.3f rms %s how %s parked %s suspect %s cal %s\n", M.time - t0, ns.db.ground.aimHeight or -1,
                    tostring(st.rms and string.format("%.2f", st.rms)), tostring(st.how), tostring(st.parked), tostring(st.suspect),
                    st.lastCal and string.format("%.3f/%.2f", st.lastCal.ht, st.lastCal.rms) or "-"))
            end
        end)
        truthy(fixedAt and fixedAt < 2.5, "fixed after " .. tostring(fixedAt) .. " s")
        out(string.format("        aim height 1.70 -> %.3f in %.1f s", ns.db.ground.aimHeight, fixedAt or -1))
        eq(ns.Ground._mode, "nav")
    end)
    trackerRestore(saved)
    if not ok then error(err, 0) end
end)

test("tracker: the aim height is not learned while the zoom changes; mounted is kept apart", function()
    local saved = { TRUTH.yaw, TRUTH.pitch }
    local ok, err = pcall(function()
        trackerSetup({ zoom = 20, pitch = 32, ht = 1.8 })
        ns.db.ground.aimHeight = 1.8
        -- the player scrolls: the asked zoom jumps, the real camera glides (truth follows slowly)
        local real = 20
        frames(180, 60, function(i)
            if i % 30 == 0 then M.zoom = (M.zoom == 20) and 26 or 20 end
            real = real + (M.zoom - real) * 0.08
            TRUTH.dist = real
        end)
        near(ns.db.ground.aimHeight, 1.8, 0.05, "not moved by the zoom glide")
        -- mounted: its own value, learned apart
        M.mounted = true
        near(ns.Track.AimHeight(), 2.8, 1e-9, "mounted starts 1 yd higher")
        M.mounted = false
        near(ns.Track.AimHeight(), 1.8, 1e-9)
    end)
    M.mounted = false
    trackerRestore(saved)
    if not ok then error(err, 0) end
end)

test("nav: gives back the player's tracked quest and marker setting; never changes the pin with the map open", function()
    setup()
    M.navOn = true
    ns.db.ground.navAnchor = "always" -- legacy Track.lua solver test
    ns.db.ground.oldTracker = true
    M.superQuest = 4242
    M.zoom, M.facing = 15, TRUTH.yaw
    M.positions.player = { 12, 4, 1 }
    cast(1, 8190)
    M.positions.player = { 0, 0, 1 }
    runNav(10)
    eq(M.superPin, true) eq(M.cvars.showInGameNavigation, "0")
    -- world map open: walking away would need a new pin, but nothing may change
    M.worldMapShown = true
    local count = M.navSetCount
    M.positions.player = { 80, 80, 1 }
    for _ = 1, 8 do M.Update(AoEKingGround, 0.1) M.Advance(0.3) end
    eq(M.navSetCount, count, "no pin change with the world map open")
    M.worldMapShown = false
    M.positions.player = { 0, 0, 1 }
    -- totems gone: everything given back
    ns.Tracker.Clear()
    M.Update(AoEKingGround, 0.1)
    eq(M.superQuest, 4242) eq(M.userPin, nil) eq(M.cvars.showInGameNavigation, "1")
end)

test("nav: in 'free' mode the player's own waypoint is never replaced", function()
    setup()
    M.navOn = true
    ns.db.ground.navAnchor = "always" -- the marker tests (0.4.22: off by default)
    ns.db.ground.navAnchor = "free"
    M.userPin = { uiMapID = 1415, position = { x = 0.3, y = 0.3 } }
    M.superPin = true
    M.positions.player = { 12, 4, 1 }
    cast(1, 8190)
    M.positions.player = { 0, 0, 1 }
    for _ = 1, 6 do M.Update(AoEKingGround, 0.1) M.Advance(0.3) end
    eq(M.userPin.position.x, 0.3)
    eq(ns.Nav.Reason(), "userWaypoint")
end)


test("nav: a short loss of the marker while orbiting does not make the circle jump", function()
    setup()
    M.navOn = true
    ns.db.ground.navAnchor = "always" -- legacy Track.lua solver test
    ns.db.ground.oldTracker = true
    ns.db.ground.smooth = false
    ns.db.ground.tilt = 34
    M.zoom, M.facing = 15, 0.2
    M.positions.player = { 12, 4, 1 }
    cast(1, 8190)
    M.positions.player = { 0, 0, 1 }
    local saved = { TRUTH.yaw, TRUTH.pitch }
    local ok, err = pcall(function()
        TRUTH.yaw, TRUTH.pitch = 0.2, math.rad(55)
        truthy(runNav(20), "solved")
        local d = ns.Ground._drawings.e1
        local before = maxError(d, 12, 4, ns.Tracker.active[1].radius)
        truthy(before < 1, "on the ground before")
        -- 3 frames without the marker while the mouse drags the camera a little
        M.mouse.LeftButton = true
        for k = 1, 3 do
            M.navValid = false
            TRUTH.yaw = 0.2 + 0.01 * k
            M.Update(AoEKingGround, 0.033)
            M.Advance(0.033)
            local e = maxError(d, 12, 4, ns.Tracker.active[1].radius)
            truthy(e < 30, string.format("frame %d without marker: %.1f px (mode %s)", k, e, ns.Ground._mode))
            truthy(ns.Ground._mode ~= "attached" and ns.Ground._mode ~= "noAnchor", "no fallback to the tilt setting")
        end
        M.mouse.LeftButton = false
    end)
    TRUTH.yaw, TRUTH.pitch = saved[1], saved[2]
    if not ok then error(err, 0) end
end)


-- 0.5: radius self-test from the player's buff
-- The player walks straight out from the totem and back, `laps` times. The "game" renews the buff
-- every `pulse` seconds while inside trueR (end time = now + 10) and removes it `linger` seconds
-- after the player leaves.
local function walkCrossing(reg, trueR, pulse, linger, laps)
    local buffEnd, lastPulse, outSince
    local function step(d)
        M.positions.player = { reg.n + d, reg.w, 1 }
        local inside = d < trueR
        if inside then
            outSince = nil
            if not lastPulse or M.time - lastPulse >= pulse then
                lastPulse = M.time
                buffEnd = M.time + 10
            end
        else
            outSince = outSince or M.time
            if buffEnd and M.time - outSince >= linger then buffEnd, lastPulse = nil, nil end
        end
        M.auras = { { name = "Lightning Shield", expirationTime = 0 } }
        if buffEnd then table.insert(M.auras, 1, { name = "Strength of Earth", expirationTime = buffEnd }) end
        M.Update(AoEKingGround, 0.2)
        M.Advance(0.2)
    end
    for _ = 1, laps do
        for d = 2, trueR + 8, 0.4 do step(d) end
        for _ = 1, 15 do step(trueR + 8) end
        for d = trueR + 8, 2, -0.4 do step(d) end
        for _ = 1, 15 do step(2) end
    end
end

local function earthTotem()
    M.positions.player = { 0, 0, 1 }
    M.spells[8075] = { name = "Strength of Earth Totem", icon = 136023 } -- no tooltip: tests table fallback (30 yd)
    ns.Tracker.spellRadius[8075] = nil
    cast(2, 8075)
    M.Advance(4)
    return ns.Tracker.active[2]
end

-- 0.4.23: the marker held still on my totems
local function pinSetup(truth)
    setup()
    M.navOn = true
    ns.db.ground.smooth = false
    M.zoom, M.facing = truth.zoom or 20, truth.facing or 0.2
    M.positions.player = { 6, 2, 1 }
    cast(2, 8075) -- Strength of Earth, 20 yd, at (6, 2)
    M.positions.player = { 0, 0, 1 }
    TRUTH.yaw, TRUTH.pitch, TRUTH.ht, TRUTH.dist = truth.yaw or 0.2, math.rad(truth.pitch or 35), truth.ht, truth.dist
    eq(ns.db.ground.navAnchor, "fixed")
    -- these tests check the camera read from the marker: the area is drawn at the marker (no plate here).
    -- In the game the area hangs on the totem's plate (0.4.27); see the cliff test.
    ns.db.ground.pinFallback = true
    ns.db.ground.microPin = false -- the 0.4.23-0.4.27 single still pin (0.4.28 default: micro points)
end
local function pinFrames(n, each)
    for i = 1, n do
        if each then each(i) end
        local p = M.positions.player
        navSync(p[1], p[2])
        M.Advance(1 / 30)
        M.Update(AoEKingGround, 1 / 30)
    end
end
-- the real ground circle's box on screen (true camera; player at pn, pw)
local function realBox(tn, tw, r)
    local minx, maxx, miny, maxy = 1e9, -1e9, 1e9, -1e9
    for k = 0, 71 do
        local t = 2 * math.pi * k / 72
        local x, y = ns.Ground.Project(trueCam(), tn + r * math.cos(t), tw + r * math.sin(t), 0)
        if x then minx, maxx, miny, maxy = math.min(minx, x), math.max(maxx, x), math.min(miny, y), math.max(maxy, y) end
    end
    return (minx + maxx) / 2, (miny + maxy) / 2, maxx - minx, maxy - miny
end

test("0.4.23 fixed pin: placed once on my totems, never moved while the camera orbits and I walk", function()
    local saved = { TRUTH.yaw, TRUTH.pitch }
    local ok, err = pcall(function()
        pinSetup({ zoom = 20, pitch = 35 })
        pinFrames(10)
        eq(M.navSetCount, 1, "placed once")
        local pn, pw = M.PinWorld()
        near(pn, 6, 0.05, "on the totem (north)") near(pw, 2, 0.05, "on the totem (west)")
        eq(ns.Ground._mode, "pin")
        -- orbit, tilt, zoom and a walk: the pin stays where it is
        pinFrames(120, function(i)
            TRUTH.yaw = 0.2 + math.sin(i / 20) * 1.2
            TRUTH.pitch = math.rad(35 + 15 * math.sin(i / 33))
            M.zoom = 20 + 8 * math.sin(i / 27)
            M.positions.player = { -0.05 * i, 0.03 * i, 1 }
        end)
        eq(M.navSetCount, 1, "never moved")
        eq(ns.Track.stats.place or 0, 0, "the tracker never visits other points")
    end)
    TRUTH.yaw, TRUTH.pitch = saved[1], saved[2]
    if not ok then error(err, 0) end
end)

test("0.4.23 fixed pin: the area sits where the game draws the spot, for any orbit and tilt", function()
    local saved = { TRUTH.yaw, TRUTH.pitch }
    local ok, err = pcall(function()
        pinSetup({ zoom = 20, pitch = 35 })
        pinFrames(10)
        -- the model camera is wrong on purpose (tilt setting 35, real 55; real yaw far from facing)
        local worst = 0
        for _, v in ipairs({ { 0.9, 55 }, { -0.7, 25 }, { 0.2, 60 }, { 1.4, 40 } }) do
            TRUTH.yaw, TRUTH.pitch = v[1], math.rad(v[2])
            pinFrames(3)
            local d = ns.Ground._drawings.e2
            local sx, sy = ns.Ground.Project(trueCam(), 6, 2, 0)
            local ix, iy = d.icon._lastPoint[4], d.icon._lastPoint[5] - 6
            local e = math.sqrt((ix - sx) ^ 2 + (iy - sy) ^ 2)
            if e > worst then worst = e end
        end
        truthy(worst < 1, string.format("center %.2f px from the totem's real spot", worst))
    end)
    TRUTH.yaw, TRUTH.pitch = saved[1], saved[2]
    if not ok then error(err, 0) end
end)

test("0.4.23 fixed pin: 8+ yd from the totem the shape is solved too (disc covers the real circle)", function()
    local saved = { TRUTH.yaw, TRUTH.pitch }
    local ok, err = pcall(function()
        pinSetup({ zoom = 20, pitch = 50, yaw = 0.5 })
        M.positions.player = { -6, -2, 1 } -- 12.6 yd from the totem
        pinFrames(20)
        eq(ns.Ground._pinHow, "yawPitch")
        local d = ns.Ground._drawings.e2
        local e, n = outlineError(d, 6 + 6, 2 + 2, 20)
        truthy(n >= 12 and e < 3, string.format("outline %.2f px from the real circle (%d points)", e, n))
    end)
    TRUTH.yaw, TRUTH.pitch = saved[1], saved[2]
    if not ok then error(err, 0) end
end)

test("0.4.23 fixed pin + plate: the totem's plate becomes the circle (name and bar hidden, given back)", function()
    local saved = { TRUTH.yaw, TRUTH.pitch }
    local ok, err = pcall(function()
        pinSetup({ zoom = 20, pitch = 45, yaw = 0.5 })
        M.positions.player = { -6, -2, 1 }
        pinFrames(10)
        local x, y = ns.Ground.Project(trueCam(), 12, 4, ns.db.ground.plateHeight)
        ns.db.ground.style = "perspective" -- the 0.4.23 drawing on the plate (lines)
        local plate = M.NewPlate("nameplate9", "Strength of Earth Totem", x, y, nil)
        refuseMeasuring(plate)
        M.FireEvent("NAME_PLATE_UNIT_ADDED", "nameplate9")
        pinFrames(5)
        local d = ns.Ground._drawings.e2
        eq(d.attached, plate, "drawn on the plate")
        eq(plate.UnitFrame._alpha, 0, "name and bar hidden")
        -- the outline (relative to the plate) lies on the real circle; the camera came from the pin
        local worst, n = 0, 0
        for k, ln in ipairs(d.lines) do
            if ln:IsShown() and ln._end then
                local t = 2 * math.pi * ln._k.hi / ns.Ground.SECTORS
                local rx, ry = ns.Ground.Project(trueCam(), 12 + 20 * math.cos(t), 4 + 20 * math.sin(t), 0)
                if rx and rx > 0 and rx < 1920 and ry > 0 and ry < 1080 then
                    local ex, ey = plate._cx + ln._end[1], plate._cy + ln._end[2]
                    worst = math.max(worst, math.sqrt((rx - ex) ^ 2 + (ry - ey) ^ 2))
                    n = n + 1
                end
            end
        end
        truthy(n >= 12 and worst < 4, string.format("outline %.2f px from the real circle (%d points)", worst, n))
        -- the plate goes away (or is reused for another unit): its look comes back
        M.FireEvent("NAME_PLATE_UNIT_REMOVED", "nameplate9")
        pinFrames(2)
        eq(plate.UnitFrame._alpha, 1, "look given back")
    end)
    TRUTH.yaw, TRUTH.pitch = saved[1], saved[2]
    if not ok then error(err, 0) end
end)

test("0.4.24/0.4.27 nameplate technique: the plate stretched to the area, at the totem's feet", function()
    local saved = { TRUTH.yaw, TRUTH.pitch }
    local ok, err = pcall(function()
        pinSetup({ zoom = 20, pitch = 45, yaw = 0.5 })
        eq(ns.db.ground.style, "nameplate")
        M.positions.player = { -6, -2, 1 }
        pinFrames(10)
        local H = ns.db.ground.plateHeight
        local x, y = ns.Ground.Project(trueCam(), 12, 4, H)
        local plate = M.NewPlate("nameplate9", "Strength of Earth Totem", x, y, nil)
        refuseMeasuring(plate)
        M.FireEvent("NAME_PLATE_UNIT_ADDED", "nameplate9")
        pinFrames(5)
        local d = ns.Ground._drawings.e2
        eq(d.attached, plate, "on the plate")
        eq(plate.UnitFrame._alpha, 0, "the plate's own look hidden")
        truthy(d.ring and d.ring:IsShown(), "ellipse shown")
        for _, ln in ipairs(d.lines) do eq(ln:IsShown(), false) end
        eq(d.fillTexture, nil)
        -- 0.4.27: the ellipse is the circle on the GROUND at the totem's feet (altitude zero), hung on the plate
        local minx, maxx, miny, maxy = 1e9, -1e9, 1e9, -1e9
        for k = 0, 71 do
            local t = 2 * math.pi * k / 72
            local rx, ry = ns.Ground.Project(trueCam(), 12 + 20 * math.cos(t), 4 + 20 * math.sin(t), 0)
            minx, maxx, miny, maxy = math.min(minx, rx), math.max(maxx, rx), math.min(miny, ry), math.max(maxy, ry)
        end
        local dy = ns.db.ground.plateOffsetPx or 0
        local ex, ey = plate._cx + d.ring._lastPoint[4], plate._cy + d.ring._lastPoint[5] + dy
        local b = ns.Ground._lastBase
        out(string.format("        model yaw %.4f pitch %.4f zoom %.3f target %.3f | true yaw %.4f pitch %.4f; ellipse %.1f,%.1f vs %.1f,%.1f",
            b.yaw, b.pitch, b.zoom, b.target or -1, TRUTH.yaw, TRUTH.pitch, ex, ey, (minx + maxx) / 2, (miny + maxy) / 2))
        near(ex, (minx + maxx) / 2, 2, "center x") near(ey, (miny + maxy) / 2, 2, "center y")
        near(d.ring._w / (maxx - minx), 1, 0.05, "width") near(d.ring._h / (maxy - miny), 1, 0.05, "height")
        -- icon and time at the totem's feet, with the element's frame
        local fx, fy = ns.Ground.Project(trueCam(), 12, 4, 0)
        near(plate._cx + d.icon._lastPoint[4], fx, 1) near(plate._cy + d.icon._lastPoint[5] + dy, fy + 6, 1)
        truthy(d.iconFrame and d.iconFrame:IsShown(), "icon frame")
        local col = ns.db.colors[2]
        near(d.iconFrame._color[1], col[1], 1e-6) near(d.iconFrame._color[2], col[2], 1e-6) near(d.iconFrame._color[3], col[3], 1e-6)
    end)
    TRUTH.yaw, TRUTH.pitch = saved[1], saved[2]
    if not ok then error(err, 0) end
end)

test("0.4.23 performance: a hollow area, camera turning every frame", function()
    local saved = { TRUTH.yaw, TRUTH.pitch }
    local ok, err = pcall(function()
        pinSetup({ zoom = 20, pitch = 45, yaw = 0.5 })
        ns.db.ground.opacity = 0.02
        M.positions.player = { -6, -2, 1 }
        pinFrames(10)
        -- The old test counted endpoint writes of the 36-sided outline.
        -- Both opacity settings now use the same subpixel error bound. Keep
        -- an explicit CPU, visible line and endpoint budget at this size.
        for k, level in ipairs({0.02,0.01}) do
            ns.db.ground.opacity = level
            local c0, t0, pieces = ns.Ground.calls, os.clock(), 0
            pinFrames(300, function(i)
                TRUTH.yaw = 0.5 + (k-1)*3 + i*0.01
                M.facing = TRUTH.yaw
                for _,ln in ipairs(ns.Ground._drawings.e2.lines) do
                    if ln:IsShown() then pieces = pieces + 1 end
                end
            end)
            local per = (ns.Ground.calls - c0)/300
            local ms = (os.clock()-t0)*1000/300
            out(string.format("        %.3f ms/frame, %.1f visible lines, %.1f geometry/text calls/frame (level %.2f)",
                ms, pieces/300, per, level))
            truthy(pieces/300 > 36 and pieces/300 <= 67, "average visible lines: "..pieces/300)
            truthy(per <= 136, "geometry/text calls per frame: "..per)
            truthy(ms < 0.9, "too slow: "..ms)
        end
        local d = ns.Ground._drawings.e2
        eq(d.fillTexture, nil)
    end)
    TRUTH.yaw, TRUTH.pitch = saved[1], saved[2]
    if not ok then error(err, 0) end
end)

test("0.4.23 fixed pin: standing on the totems, the camera lowered -> the circle stays on the ground", function()
    local saved = { TRUTH.yaw, TRUTH.pitch }
    local ok, err = pcall(function()
        pinSetup({ zoom = 17, pitch = 50, yaw = 0.2, facing = 0.2 })
        for _, d in ipairs({ 0.6, 2.5 }) do -- 0.6 yd and 2.5 yd from the totem
            M.positions.player = { 6 - d, 2, 1 }
            TRUTH.pitch = math.rad(50)
            pinFrames(10)
            -- 01:46: the camera goes low while he stands there (0.4.22 kept the old tilt: sky arcs).
            -- He drags it down with the mouse: the game runs CameraOrSelectOrMoveStart/Stop in Lua (0.4.26)
            CameraOrSelectOrMoveStart()
            TRUTH.pitch = math.rad(12)
            pinFrames(5)
            CameraOrSelectOrMoveStop()
            pinFrames(2)
            local dd = ns.Ground._drawings.e2
            local e, n = outlineError(dd, d, 0, 20)
            out(string.format("        %.1f yd from the totem, camera 50 -> 12 deg: outline %.2f px (%d points, %s)", d, e, n, tostring(ns.Ground._pinHow)))
            truthy(n >= 6 and e < 4, string.format("outline %.2f px from the real circle (%d points)", e, n))
        end
    end)
    TRUTH.yaw, TRUTH.pitch = saved[1], saved[2]
    if not ok then error(err, 0) end
end)

test("0.4.23 fixed pin: camera on the ground looking up (slid in, nearer than the zoom) -> still on the ground", function()
    local saved = { TRUTH.yaw, TRUTH.pitch }
    local ok, err = pcall(function()
        pinSetup({ zoom = 18, pitch = 30, yaw = 0.2, facing = 0.2 })
        M.positions.player = { 5.4, 2, 1 } -- 0.6 yd from the totem: only the tilt is read
        pinFrames(10)
        -- the game slid the camera in along the ground: 18 yd zoom, real distance aim / sin(20 deg)
        TurnOrActionStart() -- he holds the right button and pulls the camera down
        TRUTH.pitch = math.rad(-20)
        TRUTH.dist = (1.8 - 0.3) / math.sin(math.rad(20))
        pinFrames(5)
        TurnOrActionStop()
        pinFrames(2)
        local dd = ns.Ground._drawings.e2
        local e, n = outlineError(dd, 0.6, 0, 20)
        out(string.format("        camera on the ground, tilt -20, distance %.1f (zoom 18): outline %.2f px (%d points), tilt found %.1f",
            TRUTH.dist, e, n, math.deg(ns.Ground._lastBase.pitch)))
        truthy(n >= 4 and e < 6, string.format("outline %.2f px from the real circle (%d points)", e, n))
    end)
    TRUTH.yaw, TRUTH.pitch, TRUTH.dist = saved[1], saved[2], nil
    if not ok then error(err, 0) end
end)

test("0.4.26 camera input: the game's camera keys and buttons are heard (post-hooks, nothing blocked)", function()
    setup()
    local I = ns.Ground.CamInput
    eq(I.hooked, true)
    eq(ns.Ground.CameraInputActive(), false)
    CameraOrSelectOrMoveStart()
    eq(ns.Ground.CameraInputActive(), true, "left button held")
    CameraOrSelectOrMoveStop()
    eq(ns.Ground.CameraInputActive(), true, "just let go")
    M.Advance(0.5)
    eq(ns.Ground.CameraInputActive(), false, "0.5 s later")
    TurnOrActionStart()
    eq(ns.Ground.CameraInputActive(), true, "right button held")
    TurnOrActionStop()
    M.Advance(0.5)
    CameraZoomOut(1)
    eq(ns.Ground.CameraInputActive(), true, "wheel")
    M.Advance(0.5)
    M.mouselook = true
    eq(ns.Ground.CameraInputActive(), true, "mouselook")
end)

test("0.4.26 on top of the pin, no camera input: the reading's jitter does not move the circle", function()
    local saved = { TRUTH.yaw, TRUTH.pitch }
    local ok, err = pcall(function()
        pinSetup({ zoom = 17, pitch = 40, yaw = 0.2, facing = 0.2 })
        M.positions.player = { -4, 2, 1 } -- 10 yd away: the camera is measured well
        pinFrames(10)
        M.positions.player = { 5.4, 2, 1 } -- then he walks onto the totem
        pinFrames(10)
        -- the game's reading of the spot jitters by up to 0.8 px (rounding, sub-pixel): 0.4.23 re-solved the
        -- tilt from it every frame (on top of the pin 1 px is several degrees) and the circle trembled
        math.randomseed(7)
        local worst, hows = 0, {}
        for i = 1, 90 do
            local p = M.positions.player
            navSync(p[1], p[2])
            M.navFrame._cx = M.navFrame._cx + (math.random() - 0.5) * 1.6
            M.navFrame._cy = M.navFrame._cy + (math.random() - 0.5) * 1.6
            M.Advance(1 / 30)
            M.Update(AoEKingGround, 1 / 30)
            worst = math.max(worst, math.abs(math.deg(ns.Ground._lastBase.pitch) - 40))
            hows[ns.Ground._pinHow] = (hows[ns.Ground._pinHow] or 0) + 1
        end
        local list = {}
        for k, v in pairs(hows) do list[#list + 1] = k .. "=" .. v end
        out(string.format("        tilt off by at most %.2f deg in 90 jittery frames (%s)", worst, table.concat(list, " ")))
        truthy(worst < 0.2, "tilt held: " .. worst)
    end)
    TRUTH.yaw, TRUTH.pitch = saved[1], saved[2]
    if not ok then error(err, 0) end
end)

test("0.4.26 no camera input, the character turns with the keys: only the yaw follows", function()
    local saved = { TRUTH.yaw, TRUTH.pitch }
    local ok, err = pcall(function()
        pinSetup({ zoom = 20, pitch = 45, yaw = 0.2, facing = 0.2 })
        M.positions.player = { -4, 2, 1 }
        pinFrames(10)
        -- Q held: the character turns and the camera turns with it (same offset)
        local e = 0
        pinFrames(30, function(i)
            M.facing = 0.2 + i * 0.03
            TRUTH.yaw = M.facing
        end)
        local dd = ns.Ground._drawings.e2
        local err2, n = outlineError(dd, 10, 0, 20)
        truthy(n >= 6 and err2 < 2, string.format("outline %.2f px (%d points)", err2, n))
        near(math.deg(ns.Ground._lastBase.pitch), 45, 0.2, "tilt unchanged")
    end)
    TRUTH.yaw, TRUTH.pitch = saved[1], saved[2]
    if not ok then error(err, 0) end
end)

test("0.4.26 a drag turns the camera 130 deg and straight down (live test 09:20): measured again", function()
    local saved = { TRUTH.yaw, TRUTH.pitch }
    local ok, err = pcall(function()
        pinSetup({ zoom = 39, pitch = 37, yaw = 0.2, facing = 0.2 })
        M.positions.player = { 3, 2, 1 } -- 3 yd from the pin, like in the game
        pinFrames(10)
        CameraOrSelectOrMoveStart()
        TRUTH.yaw, TRUTH.pitch = 0.2 + math.rad(130), math.rad(88.8)
        pinFrames(3)
        CameraOrSelectOrMoveStop()
        pinFrames(3)
        near(ns.Ground._pinErr, 0, 0.5, "the spot is explained")
        near(math.deg(ns.Ground._lastBase.pitch), 88.8, 0.3, "tilt")
        local dd = ns.Ground._drawings.e2
        local e, n = outlineError(dd, 3, 0, 20)
        truthy(n >= 6 and e < 2, string.format("outline %.2f px (%d points)", e, n))
    end)
    TRUTH.yaw, TRUTH.pitch = saved[1], saved[2]
    if not ok then error(err, 0) end
end)

test("0.4.27 you on a cliff 20 yd above your totems: the circle stays at the totems, on their ground", function()
    local saved = { TRUTH.yaw, TRUTH.pitch }
    local ok, err = pcall(function()
        pinSetup({ zoom = 20, pitch = 40, yaw = 0.3, facing = 0.3 })
        ns.db.ground.pinFallback = false -- the game's default
        M.positions.player = { -8, 2, 1 } -- 14 yd from the totem (6, 2)...
        local DZ = -20                      -- ...and 20 yd above it
        pinFrames(10)
        -- the plate is where the game puts it: at the totem's head, 20 yd under the player's ground
        local H = ns.db.ground.plateHeight
        local x, y = ns.Ground.Project(trueCam(), 14, 0, DZ + H)
        local plate = M.NewPlate("nameplate9", "Strength of Earth Totem", x, y, nil)
        refuseMeasuring(plate)
        M.FireEvent("NAME_PLATE_UNIT_ADDED", "nameplate9")
        pinFrames(5)
        local d = ns.Ground._drawings.e2
        eq(d.attached, plate, "hung on the totem's plate")
        -- the icon (the circle's middle) is at the totem's feet on screen: under the plate, not at the
        -- player's height (0.4.26 drew it there: the player's print, 09:26)
        local fx, fy = ns.Ground.Project(trueCam(), 14, 0, DZ)
        local dy = ns.db.ground.plateOffsetPx or 0
        local ix, iy = plate._cx + d.icon._lastPoint[4], plate._cy + d.icon._lastPoint[5] + dy - 6
        local wrongX, wrongY = ns.Ground.Project(trueCam(), 14, 0, 0)
        out(string.format("        icon %.1f px from the totem's feet (at the player's height it would be %.0f px off)",
            math.sqrt((ix - fx) ^ 2 + (iy - fy) ^ 2), math.sqrt((wrongX - fx) ^ 2 + (wrongY - fy) ^ 2)))
        -- the game gives no heights on Forever: the drop from the plate to the feet is worked out as if the
        -- totem stood at your height, so 20 yd below you it is some tens of px off (not 440 px, as at the marker)
        truthy(math.abs(ix - fx) < 6 and math.abs(iy - fy) < 60, string.format("at the feet: %.1f, %.1f", ix - fx, iy - fy))
        -- the plate goes off screen: no circle at a guessed height
        M.FireEvent("NAME_PLATE_UNIT_REMOVED", "nameplate9")
        pinFrames(2)
        eq(d.icon:IsShown(), false, "nothing drawn without the plate")
        eq(d.ring and d.ring:IsShown() or false, false)
    end)
    TRUTH.yaw, TRUTH.pitch = saved[1], saved[2]
    if not ok then error(err, 0) end
end)

-- 0.4.28 exploration: the old precise tracker, but the marker only visits points within 1 yd of a totem.
-- Since beta9 that tracker is a developer switch (tests/tracker_regressions.lua has the new one's tests).
local function microRun(o)
    local saved = { TRUTH.yaw, TRUTH.pitch, TRUTH.dist, TRUTH.ht }
    local ok, err = pcall(function()
        setup()
        M.navOn = true
        eq(ns.db.ground.navAnchor, "fixed") -- the game's default since 0.4.23, micro points since 0.4.28
        ns.db.ground.oldTracker = true
        ns.db.ground.smooth = false
        M.zoom, M.facing = o.zoom, o.facing or 0.2
        M.positions.player = { 6, 2, 1 }
        cast(2, 8075) -- Strength of Earth at (6, 2), 20 yd
        M.positions.player = o.player or { 5.5, 2, 1 }
        TRUTH.yaw, TRUTH.pitch, TRUTH.dist, TRUTH.ht = o.yaw or 0.2, math.rad(o.pitch), o.dist, o.ht
        if o.r then ns.Track.MICRO_R = o.r end
        for k, v in pairs(o.opts or {}) do ns.Track.opts[k] = v end
        if o.far then ns.Track.FAR = o.far end
        local minN, maxN, minW, maxW = 1e9, -1e9, 1e9, -1e9
        local worst, sum, cnt = 0, 0, 0
        for i = 1, o.frames or 90 do
            if o.each then o.each(i) end
            local p = M.positions.player
            navSync(p[1], p[2])
            if o.noise then
                M.navFrame._cx = M.navFrame._cx + (math.random() - 0.5) * 2 * o.noise
                M.navFrame._cy = M.navFrame._cy + (math.random() - 0.5) * 2 * o.noise
            end
            M.Advance(1 / (o.fps or 60))
            M.Update(AoEKingGround, 1 / (o.fps or 60))
            local pn, pw = M.PinWorld()
            if o.after then o.after(i, pn, pw) end
            if pn then minN, maxN, minW, maxW = math.min(minN, pn), math.max(maxN, pn), math.min(minW, pw), math.max(maxW, pw) end
            if i > (o.settle or 30) then
                local d = ns.Ground._drawings.e2
                if d then
                    local e, n = outlineError(d, 6 - p[1], 2 - p[2], 20)
                    if n >= 4 then worst = math.max(worst, e) sum = sum + e cnt = cnt + 1 end
                    if o.trace and n >= 4 then
                        local st = ns.Track.state
                        out(string.format("          f%3d %-8s rms %5.2f err %6.2f yaw %7.3f (true %7.3f) rate %6.3f pitch %6.2f (true %6.2f) dist %5.2f buf %s",
                            i, tostring(st.how), st.rms or -1, e, st.yaw or -1, TRUTH.yaw, st.yawRate or 0, math.deg(st.pitch or 0), math.deg(TRUTH.pitch), st.dist or -1, tostring(ns.Track.stats and ns.Track.stats.jump)))
                    end
                end
            end
        end
        local st = ns.Track.state
        local spread = math.max(maxN - minN, maxW - minW)
        out(string.format("        %-44s mode %-4s outline avg %5.2f / worst %6.2f px | dist %.1f (true %.1f) | pin spread including startup %.2f yd",
            o.name, tostring(ns.Ground._mode), cnt > 0 and sum / cnt or -1, worst, st.dist or -1, TRUTH.dist or M.zoom, spread))
        if o.check then o.check(worst, cnt > 0 and sum / cnt or 99, spread, cnt) end
        eq(ns.Track.micro and ns.Track.micro.n, 6, "the marker stays around the totem")
        if not o.far then truthy(spread <= 2 * ns.Track.MICRO_R + 0.01, "the pin stays within R of the totem: " .. spread) end
        if not o.free then truthy(worst < 1.5, string.format("outline worst %.2f px", worst)) end
    end)
    ns.Track.micro = nil
    TRUTH.yaw, TRUTH.pitch, TRUTH.dist, TRUTH.ht = saved[1], saved[2], saved[3], saved[4]
    if not ok then error(err, 0) end
end

dofile("tests/curve_regressions.lua")(test, setup, eq, truthy, near, out)
dofile("tests/instance_regressions.lua")(test, setup, M, cast, frames, eq, truthy, near, out, TRUTH)
dofile("tests/nav_regressions.lua")(test, setup, M, function() return ns end, eq, truthy, near)
dofile("tests/restore_regressions.lua")(test, setup, M, TRUTH, function() return ns end, cast, frames, eq, truthy, near)
dofile("tests/cast_regressions.lua")(test, setup, M, function() return ns end, eq, truthy, near)
dofile("tests/key_regressions.lua")(test, setup, M, function() return ns end, eq, truthy, near)
dofile("tests/area_regressions.lua")(test, setup, M, TRUTH, function() return ns end, cast, frames, eq, truthy, near)
dofile("tests/class_regressions.lua")(test, setup, M, TRUTH, cast, frames, eq, truthy, near)
dofile("tests/reach_beta4.lua")(test, setup, M, TRUTH, cast, frames, eq, truthy, near)
dofile("tests/aim_beta4.lua")(test, setup, M, TRUTH, cast, frames, eq, truthy, near)
dofile("tests/aim_matrix.lua")(test, setup, M, TRUTH, cast, frames, eq, truthy, near)
dofile("tests/aim_motion.lua")(test, setup, M, TRUTH, eq, truthy, navSync)
dofile("tests/audit_beta4.lua")(test, setup, M, TRUTH, cast, frames, eq, truthy, near)
dofile("tests/beta17_regressions.lua")(test, setup, M, function() return ns end, cast, eq, truthy, near)
dofile("tests/release_regressions.lua")(test, setup, M, function() return ns end, cast, eq, truthy, near)
dofile("tests/cinema_regressions.lua")(test, setup, M, function() return ns end, eq, truthy, near)

test("beta3 keeps the existing reference through a lower slot cast and releases it after recall", function()
    setup()
    local T, G = ns.Tracker, ns.Ground
    local old = T.Register(3, 5394, 14, 2, 1)
    eq(G.PinSpot(1, 0, 0), old)
    local fresh = T.Register(1, 8190, 2, 1, 1)
    eq(G.PinSpot(1, 0, 0), old)
    eq(G.PinSpot(1, 12, 2), old)
    eq(G.PinSpot(1, 14, 2), fresh)
    eq(G.PinSpot(1, 8, 2), fresh)
    T.active[1] = nil
    eq(G.PinSpot(1, 8, 2), old)
    local closer = T.Register(1, 8190, 44, 2, 1)
    eq(G.PinSpot(1, 54, 2), closer, "do not stay on a distant offscreen reference")
    T.active[1] = nil
    eq(G.PinSpot(2, 8, 2), nil)
    T.active[3] = nil
    eq(G.PinSpot(1, 8, 2), nil)
end)

dofile("tests/camera_regressions.lua")(test, microRun, M, TRUTH, function() return ns end, eq, truthy, out, cast)
dofile("tests/tracker_regressions.lua")(test, setup, M, function() return ns end, cast, visibleCount, eq, near, truthy, out)

-- High angular acceleration with simultaneous tilt, then an optional hard
-- stop. Count every visible frame so hiding the overlay cannot pass the test.
local function rapidTurns(stop)
    for _, fps in ipairs({ 30, 60, 120 }) do
        for _, dist in ipairs(stop and { 3, 14, 0.5, 8 } or { 3, 14 }) do
            math.randomseed(413)
            local writes, maxOffset = 0, 0
            microRun({ name = string.format("%s %d fps %g yd", stop and "stop" or "reversal", fps, dist),
                zoom = 39, pitch = 35, player = { 6-dist, 2, 1 }, frames = fps*4, settle = fps,
                fps = fps, noise = 0.02, free = true, trace = os.getenv("SHOWMOTION"),
                each = function(i)
                    if i == fps then
                        M.mouse.LeftButton = true
                        CameraOrSelectOrMoveStart()
                        local set = C_Map.SetUserWaypoint
                        C_Map.SetUserWaypoint = function(pt) writes = writes + 1 return set(pt) end
                    elseif stop and i == fps*3 then
                        M.mouse.LeftButton = nil
                        CameraOrSelectOrMoveStop()
                    end
                    local t = math.max(0, (i - fps) / fps)
                    if stop then t = math.min(2, t) end
                    TRUTH.yaw = 0.2 + math.rad(95) * math.sin(3.8 * t)
                    TRUTH.pitch = math.rad(35 + 24 * math.sin(5.2 * t))
                end,
                after = function(i, n, w)
                    if i > fps then
                        eq(ns.Ground._mode, "nav", "missing ground frame " .. i)
                        maxOffset = math.max(maxOffset, math.sqrt((n-6)^2 + (w-2)^2))
                    end
                end,
                check = function(worst, avg, _, cnt)
                    eq(cnt, 3 * fps, "frames with a measured outline")
                    out(string.format("          calibrated offset %.3f yd, %d waypoint writes over %d frames", maxOffset, writes, cnt))
                    truthy(maxOffset <= 0.181, "stays close to the totem after calibration")
                    truthy(writes < cnt / 2, "does not move the pin every frame")
                    truthy(worst < 12 and avg < 2.5, "rapid turn projection")
                end,
            })
        end
    end
end

test("beta2 rapid camera reversals and pitch changes", function() rapidTurns(false) end)
test("beta2 sudden stops during a turn", function() rapidTurns(true) end)

for _, old in ipairs({ false, true }) do
    test("beta2 idle camera keeps the waypoint still and yields to a player pin" .. (old and " (old tracker)" or ""), function()
        local saved = { TRUTH.yaw, TRUTH.pitch }
        trackerSetup({ zoom = 39, pitch = 35 })
        ns.db.ground.navAnchor = "fixed"
        ns.db.ground.oldTracker = old or nil
        frames(80, 60)
        eq(ns.Ground._mode, "nav")
        if old then truthy(ns.Track.state.parked) end
        local count, set = 0, C_Map.SetUserWaypoint
        C_Map.SetUserWaypoint = function(pt) count = count + 1 return set(pt) end
        frames(120, 60)
        eq(count, 0, "no waypoint writes with a still camera")
        local replacement = UiMapPoint.CreateFromCoordinates(1, 0.4, 0.6)
        set(replacement)
        frames(5, 60)
        truthy(ns.Nav.state.yielded and not ns.Nav.state.ours)
        eq(count, 0, "player keeps the waypoint")
        eq(M.userPin, replacement)
        frames(120, 60) -- and later on
        eq(count, 0, "player keeps the waypoint")
        eq(M.userPin, replacement)
        trackerRestore(saved)
    end)
end

test("beta2 stale waypoint during a turn and open-world restriction", function()
    local saved = { TRUTH.yaw, TRUTH.pitch }
    trackerSetup({ zoom = 39, pitch = 35 })
    ns.db.ground.navAnchor = "fixed"
    ns.db.ground.oldTracker = false
    frames(65, 60)
    eq(ns.Ground._mode, "nav")
    ns.RecorderModule.Start("30", true)
    M.mouse.LeftButton = true
    CameraOrSelectOrMoveStart()
    M.navClamped = true
    for i = 1, 7 do
        TRUTH.yaw = TRUTH.yaw + 0.12
        M.Advance(1 / 60)
        M.Update(AoEKingGround, 1 / 60)
    end
    eq(ns.Ground._mode, "starting", "do not keep a stale circle for seven frames")
    eq(visibleCount(ns.Ground._drawings.e2), 0)
    for i = 1, 20 do
        TRUTH.yaw = TRUTH.yaw + 0.12
        M.Advance(1 / 60)
        M.Update(AoEKingGround, 1 / 60)
        eq(visibleCount(ns.Ground._drawings.e2), 0, "nor for longer")
    end
    eq(ns.Ground._mode, "noAnchor")
    local samples = AoEKingDB.diag.samples
    local gap = samples[#samples]
    eq(gap.mode, "noAnchor")
    eq(gap.track.missing, "clamped")
    truthy(gap.track.gap > 0 and gap.track.placements > 0)
    frames(24, 60)
    eq(ns.Ground._mode, "nav", "reacquire after the gap")
    M.instance = true
    UnitPosition = function() return 1, 2, 0, 1 end
    M.Update(AoEKingGround, 1 / 60)
    eq(ns.Ground._mode, "noPosition")
    truthy(not M.userPin and not AoEKingDB.ownPin and not ns.Track.state.placed)
    trackerRestore(saved)
end)

test("0.4.28 micro marker: still camera on the totems, high and low, real distance", function()
    microRun({ name = "on the totems, tilt 40, zoom 20", zoom = 20, pitch = 40 })
    microRun({ name = "on the totems, tilt 12 (low)", zoom = 20, pitch = 12 })
    microRun({ name = "wall behind: zoom 30, real distance 12", zoom = 30, pitch = 35, dist = 12 })
    microRun({ name = "aim 2.25 (addon starts at 1.8), 1.5 s", zoom = 25, pitch = 55, ht = 2.25, free = true })
    microRun({ name = "aim 2.25 (addon starts at 1.8), 5 s", zoom = 25, pitch = 55, ht = 2.25, frames = 300, settle = 240 })
    microRun({ name = "8 yd from the totem, tilt 30", zoom = 20, pitch = 30, player = { -2, 2, 1 } })
end)

test("0.4.28 /reload: totems already standing keep their areas (where they were cast)", function()
    setup()
    M.positions.player = { 10, 20, 1 }
    cast(2, 8075)
    cast(3, 5394)
    local before = ns.Tracker.active[2]
    truthy(before and before.n, "registered")
    M.Advance(30)
    M.FireEvent("PLAYER_LOGOUT")
    local db, totems, t = AoEKingDB, M.totems, M.time
    truthy(db.profiles and next(db.profiles), "saved")
    -- the interface comes back; the character walked a bit meanwhile
    setup({ db = db, totems = totems, time = t })
    M.positions.player = { 14, 20, 1 }
    local a = ns.Tracker.active[2]
    truthy(a, "earth totem back after the reload")
    near(a.n, before.n) near(a.w, before.w)
    truthy(ns.Tracker.active[3], "water totem back")
    eq(ns.db.keptTotems, nil, "used once")
    -- a totem that went away during the reload (or another one in its slot) is not brought back
    M.FireEvent("PLAYER_LOGOUT")
    db, totems = AoEKingDB, M.totems
    totems[3] = nil
    totems[2] = { name = totems[2].name, start = M.time + 5, duration = 120, icon = totems[2].icon, id = totems[2].id }
    setup({ db = db, totems = totems, time = M.time + 6 })
    eq(ns.Tracker.active[3], nil, "gone totem not restored")
    eq(ns.Tracker.active[2], nil, "a new totem in the slot is not the old one")
end)

test("0.4.31 map pin: goes away with the totems, and one left from before a /reload is removed at login", function()
    local saved = { TRUTH.yaw, TRUTH.pitch, TRUTH.dist, TRUTH.ht }
    local ok, err = pcall(function()
        setup()
        M.navOn = true
        M.zoom = 20
        M.positions.player = { 6, 2, 1 }
        cast(2, 8075)
        M.positions.player = { 5.5, 2, 1 }
        TRUTH.yaw, TRUTH.pitch = 0.2, math.rad(40)
        for _ = 1, 20 do
            local p = M.positions.player
            navSync(p[1], p[2])
            M.Advance(1 / 60)
            M.Update(AoEKingGround, 1 / 60)
        end
        truthy(M.userPin, "our pin is on the map while the totem stands")
        truthy(AoEKingDB.ownPin, "and remembered as ours")
        -- the interface reloads while the pin is up and the logout cannot clear it (world map open, a
        -- disconnect or a crash): the game keeps the pin, the addon starts over
        M.worldMapShown = true
        M.FireEvent("PLAYER_LOGOUT")
        local db, pin = AoEKingDB, M.userPin
        truthy(pin and db.ownPin, "pin left on the map, remembered as ours")
        setup({ db = db, userPin = pin })
        eq(M.userPin, nil, "our old pin removed at login")
        eq(AoEKingDB.ownPin, nil)
        -- the player's own pin is never touched
        local mine = { uiMapID = 1415, position = { x = 0.31, y = 0.42 } }
        AoEKingDB.ownPin = { map = 1415, x = 0.5, y = 0.5 }
        setup({ db = AoEKingDB, userPin = mine })
        eq(M.userPin, mine, "the player's pin stays")
        -- totems gone: our pin goes, the player's comes back
        M.navOn = true
        M.zoom = 20
        M.positions.player = { 6, 2, 1 }
        cast(2, 8075)
        M.positions.player = { 5.5, 2, 1 }
        for _ = 1, 20 do
            local p = M.positions.player
            navSync(p[1], p[2])
            M.Advance(1 / 60)
            M.Update(AoEKingGround, 1 / 60)
        end
        truthy(M.userPin ~= mine, "ours while the totem stands")
        M.totems[2] = nil
        M.Advance(2)
        M.FireEvent("PLAYER_TOTEM_UPDATE", 2)
        M.Update(AoEKingGround, 1 / 60)
        eq(ns.Tracker.active[2], nil, "totem gone")
        eq(M.userPin, mine, "the player's own pin is back, ours is gone")
        eq(AoEKingDB.ownPin, nil)
        -- with no player's pin before, the map is left empty
        cast(2, 8075)
        for _ = 1, 10 do
            local p = M.positions.player
            navSync(p[1], p[2])
            M.Advance(1 / 60)
            M.Update(AoEKingGround, 1 / 60)
        end
        M.totems[2] = nil
        M.Advance(2)
        M.FireEvent("PLAYER_TOTEM_UPDATE", 2)
        M.Update(AoEKingGround, 1 / 60)
        eq(M.userPin, mine, "back to the player's pin again")
    end)
    TRUTH.yaw, TRUTH.pitch, TRUTH.dist, TRUTH.ht = saved[1], saved[2], saved[3], saved[4]
    if not ok then error(err, 0) end
end)

test("0.4.31 cleanup: no coordinates and no prior waypoint leave an empty map", function()
    setup()
    truthy(ns.Nav.PlaceAt(0, 0, 3, 1, 1))
    M.instance = true
    M.Update(AoEKingGround, 0.1)
    eq(ns.Ground._mode, "noPosition")
    eq(M.userPin, nil)
    eq(AoEKingDB.ownPin, nil)
    eq(M.cvars.showInGameNavigation, "1")
end)

test("0.4.31 cleanup: disabling ground with the world map open defers release", function()
    setup()
    truthy(ns.Nav.PlaceAt(0, 0, 3, 1, 1))
    M.worldMapShown = true
    ns.ToggleGround()
    truthy(M.userPin)
    M.worldMapShown = false
    for _, tick in ipairs(M.tickers) do tick() end
    eq(M.userPin, nil)
    eq(AoEKingDB.ownPin, nil)
    eq(M.cvars.showInGameNavigation, "1")
end)

test("0.4.31 cleanup: preserve a newer player waypoint and tracking choice", function()
    setup()
    M.superQuest = 4242
    truthy(ns.Nav.PlaceAt(0, 0, 3, 1, 1))
    local replacement = UiMapPoint.CreateFromCoordinates(1415, 0.27, 0.44)
    C_Map.SetUserWaypoint(replacement)
    ns.Nav.Release("notNeeded")
    eq(M.userPin, replacement)
    eq(M.superQuest, 0)
    eq(AoEKingDB.ownPin, nil)
    eq(M.cvars.showInGameNavigation, "1")
end)

test("0.4.31 cleanup: retry refused removal and restore navigation after combat", function()
    setup()
    truthy(ns.Nav.PlaceAt(0, 0, 3, 1, 1))
    local clear = C_Map.ClearUserWaypoint
    C_Map.ClearUserWaypoint = function() error("temporary map failure") end
    ns.Nav.Release("notNeeded")
    C_Map.ClearUserWaypoint = clear
    truthy(ns.Nav.IsOwnPin(M.userPin), "keep the recovery record")
    M.combat = true
    for _, tick in ipairs(M.tickers) do tick() end
    eq(M.userPin, nil)
    eq(M.cvars.showInGameNavigation, "0")
    M.combat = false
    M.FireEvent("PLAYER_REGEN_ENABLED")
    eq(M.cvars.showInGameNavigation, "1")
    eq(AoEKingDB.ownPin, nil)
end)

test("0.4.31 cleanup: new casts work while navigation text is waiting for combat to end", function()
    setup()
    truthy(ns.Nav.PlaceAt(0, 0, 3, 1, 1))
    M.combat = true
    ns.Nav.Release("notNeeded")
    eq(M.userPin, nil)
    eq(AoEKingDB.ownPin, nil)
    truthy(ns.Nav.PlaceAt(0, 0, 4, 2, 1))
    M.combat = false
    M.FireEvent("PLAYER_REGEN_ENABLED")
    eq(M.cvars.showInGameNavigation, "0")
    ns.Nav.Release("notNeeded")
    eq(M.cvars.showInGameNavigation, "1")
end)

test("0.4.31 cleanup: repeated placements yield to a new pin until release", function()
    setup()
    truthy(ns.Nav.PlaceAt(0, 0, 3, 1, 1))
    local replacement = UiMapPoint.CreateFromCoordinates(1415, 0.29, 0.41)
    C_Map.SetUserWaypoint(replacement)
    eq(ns.Nav.PlaceAt(0, 0, 4, 2, 1), false)
    eq(ns.Nav.PlaceAt(0, 0, 5, 2, 1), false)
    ns.Nav.Release("notNeeded")
    eq(M.userPin, replacement)
    truthy(ns.Nav.PlaceAt(0, 0, 4, 2, 1))
    ns.Nav.Release("notNeeded")
    eq(M.userPin, replacement)
end)

test("0.4.31 cleanup: a blocked logout preserves the original tracked waypoint", function()
    setup()
    M.userPin = UiMapPoint.CreateFromCoordinates(1415, 0.27, 0.41)
    M.superPin = true
    truthy(ns.Nav.PlaceAt(0, 0, 3, 1, 1))
    M.worldMapShown = true
    M.FireEvent("PLAYER_LOGOUT")
    setup({ db = AoEKingDB, userPin = M.userPin })
    truthy(M.userPin, "original pin restored")
    near(M.userPin.position.x, 0.27)
    near(M.userPin.position.y, 0.41)
    truthy(M.superPin)
    eq(AoEKingDB.ownPin, nil)
end)

test("0.4.28 nav mode: the totem's plate look stays hidden while drawn, and comes back after", function()
    local saved = { TRUTH.yaw, TRUTH.pitch, TRUTH.dist, TRUTH.ht }
    local ok, err = pcall(function()
        setup()
        M.navOn = true
        ns.db.ground.smooth = false
        M.zoom, M.facing = 20, 0.2
        M.positions.player = { 6, 2, 1 }
        cast(2, 8075)
        M.positions.player = { 5.5, 2, 1 }
        TRUTH.yaw, TRUTH.pitch = 0.2, math.rad(40)
        local x, y = ns.Ground.Project(trueCam(), 0.5, 0, ns.db.ground.plateHeight)
        local plate = M.NewPlate("nameplate9", "Strength of Earth Totem", x, y, nil)
        refuseMeasuring(plate)
        M.FireEvent("NAME_PLATE_UNIT_ADDED", "nameplate9")
        for _ = 1, 60 do
            local p = M.positions.player
            navSync(p[1], p[2])
            M.Advance(1 / 60)
            M.Update(AoEKingGround, 1 / 60)
        end
        eq(ns.Ground._mode, "nav")
        eq(plate.UnitFrame._alpha, 0, "name and bar hidden in nav mode")
        local sets = 0
        local orig = plate.UnitFrame.SetAlpha
        plate.UnitFrame.SetAlpha = function(self, v) sets = sets + 1 return orig(self, v) end
        for _ = 1, 10 do
            local p = M.positions.player
            navSync(p[1], p[2])
            M.Advance(1 / 60)
            M.Update(AoEKingGround, 1 / 60)
        end
        eq(sets, 0, "not set again every frame")
        plate.UnitFrame.SetAlpha = orig
        M.FireEvent("NAME_PLATE_UNIT_REMOVED", "nameplate9")
        M.Update(AoEKingGround, 1 / 60)
        eq(plate.UnitFrame._alpha, 1, "look given back when the plate goes")
    end)
    ns.Track.micro = nil
    TRUTH.yaw, TRUTH.pitch, TRUTH.dist, TRUTH.ht = saved[1], saved[2], saved[3], saved[4]
    if not ok then error(err, 0) end
end)

test("0.4.28 edge check (/aoe pin edge): the game's own reading at the area's edge, never fitted", function()
    local drag = function(fn) return function(i) if i == 1 then M.mouse.LeftButton = true CameraOrSelectOrMoveStart() end fn(i) end end
    for _, c in ipairs({
        { "still", nil },
        { "orbit 60 deg/s", drag(function(i) TRUTH.yaw = 0.2 + i / 60 * math.rad(60) end) },
        { "wall (real 12 of 30)", nil, 30, 12 },
    }) do
        microRun({ name = "edge check, " .. c[1], zoom = c[3] or 20, pitch = 40, dist = c[4], frames = 240, free = true, far = 20, each = c[2],
            check = function()
                local f = ns.Track.far
                out(string.format("          edge: %d checks, avg %.2f px, max %.2f px", f.n, f.n > 0 and f.sum / f.n or -1, f.max))
                truthy(f.n >= 10, "edge readings taken: " .. f.n)
                truthy(f.sum / math.max(1, f.n) < 1, "edge error avg under 1 px")
            end })
        ns.Track.FAR = nil
    end
end)

test("beta2 camera easing out after a tree without player input", function()
    for _, noise in ipairs({0, 0.02}) do
        math.randomseed(267)
        microRun({ name = string.format("zoom-back 30 -> 39 yd, %.2f noise", noise), zoom = 39, dist = 30, pitch = 40,
            frames = 330, settle = 150, free = true, noise = noise, trace = os.getenv("TRACE"),
            each = function(i)
                if i > 150 then TRUTH.dist = math.min(39, 30 + (i - 150) / 60 * 6) end
            end,
            check = function(worst, avg, _, cnt)
                eq(cnt, 180)
                truthy(avg < 1 and worst < 6, "camera recovery after obstruction")
            end })
    end
end)

test("0.4.28 camera input: a hold whose Stop never comes (mouse wheel) does not count forever", function()
    setup()
    MoveViewOutStart()
    truthy(ns.Ground.CameraInputActive(), "counts at first")
    M.Advance(1.5)
    eq(ns.Ground.CameraInputActive(), false, "not after 1 s")
    -- a mouse button counts while the game says it is down
    M.mouse.LeftButton = true
    CameraOrSelectOrMoveStart()
    M.Advance(5)
    truthy(ns.Ground.CameraInputActive(), "button still held")
    M.mouse.LeftButton = nil
    eq(ns.Ground.CameraInputActive(), false, "button let go (Stop missed)")
end)

test("0.4.28 slow drift with no input (the player's video: the circle stood still, then jumped: stair steps)", function()
    -- the camera drifts slowly by itself (0.5 deg/s, like a camera settling): the drawing must follow it
    -- smoothly, not hold still and jump when the parked point leaves its tolerance
    for _, c in ipairs({ { "yaw 0.5 deg/s", function(i) TRUTH.yaw = 0.2 + i / 60 * math.rad(0.5) end },
                         { "tilt 0.3 deg/s", function(i) TRUTH.pitch = math.rad(40 + i / 60 * 0.3) end } }) do
        microRun({ name = "slow drift, " .. c[1], zoom = 20, pitch = 40, frames = 480, settle = 120, free = true, each = c[2], trace = os.getenv("TRACE2"),
            check = function(worst, avg)
                out(string.format("          drift %s: worst %.2f px", c[1], worst))
                truthy(worst < 0.6, string.format("follows the drift: worst %.2f px", worst))
            end })
    end
end)

test("0.4.28 micro marker: the game's reading is not exact (noise), still and moving", function()
    -- 1.5 yd points; a still camera averages its readings (up to 1.2 s) and parks; a moving one keeps the
    -- distance learned while still. Measured with +-0.3 px (the 0.4.26 live check: 0.2 px) and +-1 px.
    local drag = function(fn) return function(i) if i == 1 then M.mouse.LeftButton = true CameraOrSelectOrMoveStart() end fn(i) end end
    local cases = {
        { "still", nil, 3, 5, 8 },
        { "orbit 60 deg/s", drag(function(i) TRUTH.yaw = 0.2 + i / 60 * math.rad(60) end), 7, 8, 24 },
        { "drag wave 30 deg, 2 s", drag(function(i) TRUTH.yaw = 0.2 + math.rad(30) * math.sin(i / 60 * math.pi) end), 11, 8, 24 },
        { "flick 180 deg/s", drag(function(i) TRUTH.yaw = 0.2 + i / 60 * math.rad(180) end), 9, 12, 24 },
    }
    for _, nz in ipairs({ 0.3, 1 }) do
        for _, c in ipairs(cases) do
            math.randomseed(11)
            microRun({ name = string.format("%s, noise +-%.1f px", c[1], nz), zoom = 20, pitch = 40, noise = nz, frames = 240, free = true,
                each = c[2], check = function(worst, avg)
                    local lim = nz < 0.5 and c[3] or c[5]
                    truthy(worst < lim, string.format("%s noise %.1f: worst %.2f < %d px", c[1], nz, worst, lim))
                    if nz < 0.5 then truthy(avg < (c[1] == "still" and 1.5 or 5), string.format("%s: avg %.2f px", c[1], avg)) end
                end })
        end
    end
end)

test("0.4.28 micro marker: moving camera", function()
    -- the camera only turns when you drag it: the game runs CameraOrSelectOrMoveStart in Lua (0.4.26)
    local function drag(fn) return function(i) if i == 1 then M.mouse.LeftButton = true CameraOrSelectOrMoveStart() end fn(i) end end
    microRun({ name = "orbit 60 deg/s", zoom = 20, pitch = 40, frames = 180, each = drag(function(i) TRUTH.yaw = 0.2 + i / 60 * math.rad(60) end) })
    microRun({ name = "orbit 60 deg/s + tilt 20 deg/s", zoom = 20, pitch = 40, frames = 180,
        each = drag(function(i) TRUTH.yaw = 0.2 + i / 60 * math.rad(60) TRUTH.pitch = math.rad(40 + 20 * math.sin(i / 60)) end) })
    microRun({ name = "fast flick 180 deg/s", zoom = 20, pitch = 40, frames = 180, each = drag(function(i) TRUTH.yaw = 0.2 + i / 60 * math.rad(180) end) })
end)

test("0.4.23 fixed pin: given back when the totems are gone; the player's own pin returns", function()
    local saved = { TRUTH.yaw, TRUTH.pitch }
    local ok, err = pcall(function()
        pinSetup({ zoom = 20, pitch = 35 })
        pinFrames(5)
        truthy(ns.Nav.state.ours, "ours while the totem is down")
        M.totems[2] = nil
        M.Advance(2)
        M.FireEvent("PLAYER_TOTEM_UPDATE", 2)
        pinFrames(5)
        eq(ns.Nav.state.ours, false, "released")
    end)
    TRUTH.yaw, TRUTH.pitch = saved[1], saved[2]
    if not ok then error(err, 0) end
end)

test("radius self-test: the buff shows the real area (40 yd, table 30) and the size is corrected", function()
    setup()
    local reg = earthTotem()
    eq(reg.radius, 30)
    M.printed = {}
    walkCrossing(reg, 40, 1, 0, 3)
    eq(ns.db.learnedRadii.strength, 40)
    eq(ns.Tracker.active[2].radius, 40)
    local said = 0
    for _, line in ipairs(M.printed) do if line:find("measured in game", 1, true) then said = said + 1 end end
    eq(said, 1, "told once")
    cast(2, 8075) -- a new cast uses the measured size
    eq(ns.Tracker.active[2].radius, 40)
end)

test("radius self-test: slow pulses (2 s) still measure right", function()
    setup()
    walkCrossing(earthTotem(), 40, 2, 0, 4)
    local v = ns.db.learnedRadii.strength
    truthy(v and math.abs(v - 40) <= 2, "measured " .. tostring(v))
end)

test("radius self-test: a buff that lingers 10 s never gives a wrong size", function()
    setup()
    walkCrossing(earthTotem(), 40, 1, 10, 4)
    local v = ns.db.learnedRadii.strength
    truthy(v == nil or math.abs(v - 40) <= 2.5, "measured " .. tostring(v))
    truthy(ns.db.confirmedRadii.strength == nil, "the wrong table value is never confirmed")
end)

test("radius self-test: a size set by hand is kept; a matching table value is only confirmed", function()
    setup()
    ns.db.radii.strength = 25
    walkCrossing(earthTotem(), 40, 1, 0, 3)
    eq(ns.db.learnedRadii.strength, 40)
    eq(ns.Tracker.active[2].radius, 25, "own size kept")
    setup()
    walkCrossing(earthTotem(), 30, 1, 0, 3)
    eq(ns.db.learnedRadii.strength, nil)
    eq(ns.db.confirmedRadii.strength, 30)
end)

test("radius self-test: nothing is measured in combat", function()
    setup()
    local reg = earthTotem()
    M.combat = true
    walkCrossing(reg, 30, 1, 0, 3)
    M.combat = false
    eq(ns.db.learnedRadii.strength, nil)
end)

test("radius self-test: buff names in other languages", function()
    local f = ns.RadiusCheck._totemBuff
    truthy(f("Totem der Erdstärke", { { name = "Erdstärke" } }), "de")
    truthy(f("Tótem de Fuerza de la Tierra", { { name = "Fuerza de la Tierra" } }), "es")
    truthy(not f("Windfury Totem", { { name = "Windfury Totem" } }), "same name is not an area buff")
    truthy(not f("Searing Totem", { { name = "Lightning Shield" } }), "unrelated")
end)

test("profiles: preserve the named border and ignore obsolete fills on every character", function()
    local profiles = {}
    for i = 1, 4 do
        profiles[i] = { fill = 1, background = 1, ground = { opacity = (i+1)/100, plateFill = 1, outline = false } }
    end
    setup({ db = { version = 12, profiles = profiles } })
    for i, value in ipairs({ 0.01, 0.02, 0.025, 0.03 }) do
        local p = profiles[i]
        eq(p.ground.opacity, value) eq(p.fill, nil) eq(p.background, nil)
        eq(p.ground.plateFill, nil) eq(p.ground.outline, nil)
        truthy(ns.Profile.Import("AOEK2:ground.opacity=" .. (i + 1)/100 .. ";ground.outline=n;fill=1"))
        eq(ns.db.ground.opacity, value)
        eq(ns.db.ground.outline, nil) eq(ns.db.fill, nil)
    end
end)

test("profiles: a marker changed in 1.0.0 is back on automatic, because its setting left the window", function()
    for _, row in ipairs({ { 12, "off", "fixed" }, { 12, "free", "fixed" }, { 12, "fixed", "fixed" }, { 11, "always", "fixed" }, { 13, "off", "off" } }) do
        local profiles = { { ground = { navAnchor = row[2] } }, { ground = { navAnchor = row[2] } } }
        setup({ db = { version = row[1], profiles = profiles } })
        for i = 1, 2 do eq(profiles[i].ground.navAnchor, row[3], row[1] .. " " .. row[2]) end
    end
end)

test("outline: beta4 profile levels restore the four beta2 stroke intensities", function()
    setup()
    local expected = { 0.30, 0.45, 0.60, 0.75 }
    for i, v in ipairs({ 0.01, 0.02, 0.025, 0.03 }) do
        eq(ns.Ground.LineAlpha(v), expected[i])
    end
    eq(ns.Ground.LineAlpha(nil), 0.60)
    eq(ns.Ground.LineAlpha(0/0), 0.60)
    eq(ns.Ground.LineAlpha(0.99), 0.75)
end)

test("outline: a bright edge preserves hue and leaves the icon frame and profile alone", function()
    groundWith(12, 1)
    ns.db.colors[2] = { 0.20, 0.40, 0.10, 0.03 }
    ns.db.ground.centerIcon = true
    M.Update(AoEKingGround, 0.1)
    local d = ns.Ground._drawings.e2
    local line = firstVisible(d)
    for i, v in ipairs({ 0.60, 1, 0.40, 0.60 }) do near(line._color[i], v) end
    for i, v in ipairs({ 0.20, 0.40, 0.10, 0.03 }) do
        near(ns.db.colors[2][i], v)
        if i < 4 then near(d.iconFrame._color[i], v) end
    end
    eq(ns.Ground.OUTLINE_PX, 1.5)
    eq(d.fillTexture, nil)
    eq(d.disc, nil)
end)

test("outline: black and white choices always have a visible stroke", function()
    setup()
    for _, v in ipairs({ 0, 1 }) do
        local r, g, b, alpha = ns.Ground.EdgeColor(v, v, v, 0.45)
        near(r, 1) near(g, 1) near(b, 1) near(alpha, 0.45)
    end
end)

test("outline: thin lines of fixed pixel thickness along the projected circle", function()
    groundWith(12, 1)
    M.Update(AoEKingGround, 0.1)
    local d = ns.Ground._drawings.e2
    truthy(d and #d.lines > 0, "lines exist")
    local shown, maxThick = 0, 0
    for _, ln in ipairs(d.lines) do
        if ln:IsShown() then
            shown = shown + 1
            maxThick = math.max(maxThick, ln._thick or 0)
            truthy(ln._start and ln._end, "line placed")
        end
    end
    -- 0.4.19: segments wholly beyond a screen edge are hidden (this circle runs off the screen)
    truthy(shown >= 19, "segments drawn on screen: " .. shown) -- 36 segments since 0.4.23
    near(maxThick, ns.Ground.OUTLINE_PX / 1, 1e-9) -- effective scale 1 in the simulator
    -- every end point lies on the projected circle: unproject it back to the ground
    local c = ns.Ground._lastBase
    truthy(c, "drawing camera exposed")
    local checked = 0
    do
        local reg = ns.Tracker.active[2]
        local pn, pw = M.positions.player[1], M.positions.player[2]
        for _, ln in ipairs(d.lines) do
            if ln:IsShown() then
                local gn, gw = ns.Ground.Unproject(c, ln._end[1], ln._end[2], 0)
                if gn then
                    local r = math.sqrt((gn - (reg.n - pn)) ^ 2 + (gw - (reg.w - pw)) ^ 2)
                    near(r, reg.radius, 0.05, "edge on the circle")
                    checked = checked + 1
                end
            end
        end
    end
    truthy(checked >= 19, "edge points checked: " .. checked) -- 36 segments since 0.4.23
    -- A saved legacy checkbox cannot hide the only rendering left.
    ns.db.ground.outline = false
    M.Update(AoEKingGround, 0.1)
    eq(visibleCount(d), shown)
end)

test("ground: pieces behind the camera are hidden", function()
    local d = groundWith(4, 0, 6)
    local vis, hid = 0, 0
    for _, ln in ipairs(d.lines) do if ln:IsShown() then vis = vis + 1 else hid = hid + 1 end end
    truthy(vis > 0 and hid > 0, string.format("visible %d, hidden %d", vis, hid))
end)

test("ground: right on top of the totem the camera is not recalibrated", function()
    groundWith(12, 4)
    local before = ns.Ground._cam.pitch
    M.positions.player = { 11.5, 3.6, 1 }
    M.Update(AoEKingGround, 0.1)
    near(ns.Ground._cam.pitch, before, 1e-12)
    eq(ns.Ground._lastCalibrated, false)
end)

test("ground: in a group, another Shaman's totem is 'other' and drawn in its color", function()
    groundWith(12, 4)
    eq(ns.db.ground.others, false, "experimental: off by default")
    ns.db.ground.others = true
    M.group = { { unit = "party1", classToken = "SHAMAN" } }
    local x, y = ns.Ground.Project(trueCam(), 8, -10, ns.db.ground.plateHeight)
    M.NewPlate("nameplate9", "Windfury Totem", x, y, false)
    M.FireEvent("NAME_PLATE_UNIT_ADDED", "nameplate9")
    eq(ns.Ground._plates.nameplate9.kind, "other")
    M.Update(AoEKingGround, 0.1)
    local d = ns.Ground._drawings.unameplate9
    truthy(d and visibleCount(d) > 0, "other's area drawn")
    near(firstVisible(d)._color[1], 0.776, 1e-6)
    local cx, cy = ns.Ground.Project(trueCam(), 8, -10, 0)
    local ic = d.icon._lastPoint
    near(ic[4], cx, 0.5, "center x") near(ic[5], cy + 6, 0.5, "center y")
end)

test("ground: solo, a friendly totem with my totem's name is mine even if the owner check says no", function()
    setup()
    cast(2, 8160)
    M.NewPlate("nameplate4", "Strength of Earth Totem", 500, 500, false)
    M.FireEvent("NAME_PLATE_UNIT_ADDED", "nameplate4")
    eq(ns.Ground._plates.nameplate4.kind, "mine")
end)

test("ground: an enemy totem is drawn in red", function()
    groundWith(12, 4)
    eq(ns.db.ground.enemies, false, "experimental: off by default")
    ns.db.ground.enemies = true
    local x, y = ns.Ground.Project(trueCam(), 15, 6, ns.db.ground.plateHeight)
    M.enemies.nameplate10 = true
    M.NewPlate("nameplate10", "Magma Totem", x, y, false)
    M.FireEvent("NAME_PLATE_UNIT_ADDED", "nameplate10")
    eq(ns.Ground._plates.nameplate10.kind, "enemy")
    M.Update(AoEKingGround, 0.1)
    local d = ns.Ground._drawings.unameplate10
    truthy(d and visibleCount(d) > 0, "enemy drawn")
    local t = firstVisible(d)
    near(t._color[1], 1, 1e-6) near(t._color[2], 0.32, 1e-6)
end)

test("ground: a secret name does not break and is not drawn", function()
    setup()
    cast(2, 8160)
    M.NewPlate("nameplate5", M.Secret(), 500, 500, nil)
    M.FireEvent("NAME_PLATE_UNIT_ADDED", "nameplate5")
    M.Update(AoEKingGround, 0.1)
    eq(ns.Ground._plates.nameplate5, nil)
    eq(#ns.log, 0, table.concat(ns.log, " | "))
end)

test("ground: a nameplate seen before the cast is linked afterwards", function()
    setup()
    M.group = { { unit = "party1", classToken = "WARRIOR" } }
    M.NewPlate("nameplate6", "Magma Totem", 700, 400, true)
    M.FireEvent("NAME_PLATE_UNIT_ADDED", "nameplate6")
    truthy((ns.Ground._plates.nameplate6 or {}).kind ~= "mine", "not mine yet")
    cast(1, 8190)
    eq(ns.Ground._plates.nameplate6.kind, "mine")
    eq(ns.Ground._plates.nameplate6.e, 1)
end)

test("ground: off-screen nameplate keeps drawing with the last calibration", function()
    local d = groundWith(12, 4)
    M.FireEvent("NAME_PLATE_UNIT_REMOVED", "nameplate3")
    giveUp()
    truthy(visibleCount(d) > 0, "still drawn")
    ns.db.ground.keepWithoutPlate = false
    ns.db.ground.estimate = false
    M.Update(AoEKingGround, 0.1)
    eq(visibleCount(d), 0)
end)

test("ground: a destroyed totem leaves the ground; in instances nothing is drawn", function()
    local d = groundWith(12, 4)
    M.instance = true
    M.Update(AoEKingGround, 0.1)
    eq(visibleCount(d), 0, "instance")
    M.instance = false
    M.totems[2] = nil
    M.Advance(2)
    M.FireEvent("PLAYER_TOTEM_UPDATE", 2)
    M.Update(AoEKingGround, 0.1)
    eq(visibleCount(d), 0, "destroyed")
end)

test("ground: each totem's own size changes its area", function()
    local d = groundWith(25, 10)
    local function width()
        local minx, maxx = 1e9, -1e9
        for _, line in ipairs(d.lines) do
            if line:IsShown() then
                minx = math.min(minx, line._start[1], line._end[1])
                maxx = math.max(maxx, line._start[1], line._end[1])
            end
        end
        return maxx - minx
    end
    local w1 = width()
    SlashCmdList.AOEKING("radius strength 30")
    M.Update(AoEKingGround, 0.1)
    truthy(width() > w1 * 1.2, "bigger")
    eq(maxError(d, 25, 10, 30) < 1, true, "still matches the real 30 yd circle")
end)

test("ground: center shows the time left and how many of the group are inside", function()
    groundWith(12, 4)
    M.group = { { unit = "party1", classToken = "WARRIOR" } }
    M.positions.party1 = { 12, 5, 1 }
    ns.Tracker.active[2].expires = M.time + 95
    M.Update(AoEKingGround, 0.1)
    local txt = ns.Ground._drawings.e2.text._text
    truthy(txt and txt:find("1:35") and txt:find("2/2"), "text: " .. tostring(txt))
    M.positions.party1 = { 60, 60, 1 }
    M.Update(AoEKingGround, 0.1)
    truthy(ns.Ground._drawings.e2.text._text:find("1/2"), ns.Ground._drawings.e2.text._text)
    eq(ns.Ground._drawings.e2.icon:IsShown(), true)
end)

test("ground: the circle around you is gone, also from old profiles", function()
    setup({ db = { version = 8, profiles = { ["Muumuu - Nightslayer"] = {
        ground = { selfCircle = true, selfRadius = 30, selfColor = { 1, 1, 1, 0.8 } } } } } })
    eq(ns.db.ground.selfCircle, nil)
    eq(ns.db.ground.selfRadius, nil)
    groundWith(12, 4)
    M.Update(AoEKingGround, 0.1)
    eq(ns.Ground._drawings.self, nil)
end)

test("ground: with no nameplate at all, test totems use the estimated camera", function()
    setup()
    SlashCmdList.AOEKING("test")
    M.Update(AoEKingGround, 0.1)
    local n = 0
    for e = 1, 4 do local d = ns.Ground._drawings["e" .. e] if d and visibleCount(d) > 0 then n = n + 1 end end
    truthy(n >= 3, "test areas on the ground: " .. n .. " mode " .. tostring(ns.Ground._mode) .. " " .. table.concat(ns.log, " | "))
end)

test("ground: turning it off restores the CVars; in combat CVars are left alone", function()
    setup()
    ns.db.ground.enabled = false
    ns.Ground.SetPlateCVars(false)
    eq(M.cvars.nameplateShowFriends, "0")
    eq(M.cvars.nameplateShowFriendlyPlayerTotems, "0")
    eq(M.cvars.nameplateShowAll, "0")
    ns.db.ground.enabled = true
    M.combat = true
    ns.Ground.Apply()
    eq(M.cvars.nameplateShowFriends, "0")
    M.combat = false
    M.FireEvent("PLAYER_REGEN_ENABLED")
    eq(M.cvars.nameplateShowFriends, "1")
    eq(#ns.log, 0, table.concat(ns.log, " | "))
end)

-- 9. Profile, minimap button, bindings, languages ---------------------------
test("0.4.31 profile: copy a blank realm once without sharing settings across realms", function()
    local original = { theme = "caverns", ground = { enabled = false, aimHeight = 2.25 } }
    local db = { version = 11, profiles = { ["Muumuu - "] = original } }
    setup({ db = db, realm = "", normalized = "Bonebreaker" })
    eq(ns.profileKey, "Muumuu - Bonebreaker")
    eq(ns.db.theme, "caverns")
    eq(ns.db.ground.enabled, false)
    ns.db.ground.aimHeight = 2.4
    eq(original.ground.aimHeight, 2.25)
    setup({ db = db, realm = "", normalized = "AnotherRealm" })
    eq(ns.db.theme, "forever")
    setup({ db = db, realm = "", normalized = "Bonebreaker" })
    eq(ns.db.ground.aimHeight, 2.4)
    eq(db.profiles["Muumuu - "], original)
end)

test("0.4.31 profile: keep an existing character and handle missing realm APIs", function()
    local old = { theme = "dark" }
    local current = { theme = "caverns" }
    local db = { version = 11, profiles = { ["Muumuu - "] = old, ["Muumuu - Bonebreaker"] = current } }
    setup({ db = db, realm = "", normalized = "Bonebreaker" })
    eq(ns.db, current)
    setup({ db = db, realm = "" })
    eq(ns.db, old)
    setup({ db = db, realm = "Bone Breaker", normalized = "BoneBreaker" })
    eq(ns.profileKey, "Muumuu - Bone Breaker")
end)

test("0.4.31 profile: import preserves disabled switches", function()
    setup()
    ns.db.ground.enabled, ns.db.advisor.enabled = false, false
    local txt = ns.Profile.Export()
    ns.Restore()
    truthy(ns.Profile.Import(txt))
    eq(ns.db.ground.enabled, false)
    eq(ns.db.advisor.enabled, false)
end)

test("profile: export and import (only valid keys, nothing executable)", function()
    setup()
    ns.db.ground.tilt = 47
    ns.db.colors[1] = { 0.1, 0.2, 0.3, 1 }
    ns.db.radii.magma = 9
    local txt = ns.Profile.Export()
    truthy(txt:find("^AOEK2:"), txt:sub(1, 20))
    ns.Restore()
    eq(ns.db.ground.tilt, 35)
    local ok, n = ns.Profile.Import(txt)
    truthy(ok and n > 10, "imported " .. tostring(n))
    eq(ns.db.ground.tilt, 47)
    near(ns.db.colors[1][2], 0.2, 1e-9)
    eq(ns.db.radii.magma, 9)
    eq(ns.Profile.Import("AOEK2:ground.enabled=os.exit();doesnotexist=1;size=abc"), false)
    eq(ns.Profile.Import("anything"), false)
end)

test("minimap: own button without LibDBIcon; left opens settings, right toggles ground", function()
    setup()
    eq(ns.MinimapButton.mode, "ownButton")
    truthy(AoEKingMinimapButton, "button created")
    AoEKingMinimapButton._scripts.OnClick(AoEKingMinimapButton, "LeftButton")
    truthy(AoEKingConfig and AoEKingConfig:IsShown(), "left opens settings")
    local before = ns.db.ground.enabled
    AoEKingMinimapButton._scripts.OnClick(AoEKingMinimapButton, "RightButton")
    eq(ns.db.ground.enabled, not before, "right toggles the ground")
    AoEKing_OnCompartmentClick("AoEKing", "RightButton")
    eq(ns.db.ground.enabled, before)
end)

test("minimap: with LibDataBroker + LibDBIcon loaded, registers there", function()
    local registered
    M.libstub = function(name)
        if name == "LibDataBroker-1.1" then return { NewDataObject = function(_, n, o) return o end } end
        if name == "LibDBIcon-1.0" then
            return { IsRegistered = function() return false end, Register = function(_, n, o) registered = { n, o } end }
        end
    end
    setup({ keepLib = true })
    eq(ns.MinimapButton.mode, "LibDBIcon")
    eq(registered[1], "AoE King")
    M.libstub = nil
end)

test("bindings: key binding names and actions exist", function()
    setup()
    truthy(BINDING_NAME_AOEKING_GROUND and BINDING_HEADER_AOEKING, "binding names")
    local before = ns.db.ground.enabled
    AoEKing_Binding("ground")
    eq(ns.db.ground.enabled, not before)
    -- every <Binding> body is run as the game would run it: the function it calls must exist
    local xml = io.open("Bindings.xml"):read("*a")
    local n, tags = 0, 0
    for _ in xml:gmatch("<Binding ") do tags = tags + 1 end
    for name, body in xml:gmatch('<Binding name="([%w_]+)"[^>]*>(.-)</Binding>') do
        n = n + 1
        truthy(_G["BINDING_NAME_" .. name], "binding text for " .. name)
        local fn = assert(loadstring(body, name))
        local ok, err = pcall(fn)
        truthy(ok, name .. ": " .. tostring(err))
    end
    eq(n, tags, "every binding parsed")
    truthy(n > 0, "bindings found")
end)

test("warning when the old Area Radar addon is also loaded", function()
    M.loadedAddons = { AreaRadar = true }
    AoEKingDB = nil
    M.printed = {}
    M.Install()
    M.Load(".", files)
    M.FireEvent("PLAYER_LOGIN")
    local found = false
    for _, l in ipairs(M.printed) do if l:find("AreaRadar") then found = true end end
    truthy(found, "old addon warning")
    M.loadedAddons = {}
end)

test("a partly copied folder: the chat names the missing files", function()
    local function start(without, language)
        M.loadedAddons = {}
        AoEKingDB = language and { language = language } or nil
        M.printed, M.frames, M.tickers = {}, {}, {}
        M.Install()
        local list = {}
        for _, f in ipairs(files) do if f ~= without then list[#list + 1] = f end end
        M.Load(".", list)
        M.FireEvent("PLAYER_LOGIN")
        return table.concat(M.printed, "\n")
    end
    local said = start("Camera.lua")
    truthy(said:find("incomplete. Missing: Camera.lua.", 1, true), "names the file: " .. said)
    truthy(start("Camera.lua", "ptBR"):find("Falta: Camera.lua.", 1, true), "in the language of the account")
    truthy(start("Cinema.lua"):find("Missing: Cinema.lua.", 1, true), "said before the login code can fail on it")
    said = start(nil)
    truthy(not said:find("Missing", 1, true), "a complete folder says nothing: " .. said)
    AoEKingDB = nil
end)

test("languages: every key used exists in each supported language", function()
    setup()
    local used = {}
    for _, f in ipairs(files) do
        local src = io.open(f):read("*a")
        for k in src:gmatch("[^%w_]L%.([A-Z][A-Z0-9_]*)") do used[k] = true end
        for k in src:gmatch("ns%.L%.([A-Z][A-Z0-9_]*)") do used[k] = true end
        for k in src:gmatch('textFor%("([A-Z][A-Z0-9_]*)"%)') do used[k] = true end
    end
    for _, o in ipairs(ns.OPACITY_LEVELS) do used[o.key] = true end
    local T = ns.LOCALES
    for id in pairs(T) do
        for k in pairs(used) do truthy(rawget(T[id], k) ~= nil, id .. " is missing " .. k) end
        eq(#T[id].HELP, #T.enUS.HELP, id .. " help")
    end
end)

test("languages: English starts on every client and the account choice survives login", function()
    M.locale = "ptBR"
    setup()
    eq(ns.L.GROUND_ON, "ground areas on.")
    eq(GetLocale(), "ptBR")
    truthy(ns.SelectLanguage("deDE"))
    eq(ns.L.ELEMENT[1], "Feuer")
    eq(AoEKingDB.language, "deDE")
    local saved = AoEKingDB
    M.locale = "esMX"
    setup({ db = saved })
    eq(ns.language, "deDE")
    eq(BINDING_NAME_AOEKING_CONFIG, ns.L.BIND_CONFIG)
    eq(ns.SelectLanguage("xxXX"), false)
    eq(ns.language, "deDE")
    eq(saved.language, "deDE")
    ns.Restore()
    eq(ns.language, "deDE")
    setup({ db = { language = "xxXX" } })
    eq(ns.language, "enUS")
    eq(ns.L.UNKNOWN_KEY, nil)
    M.locale = nil
end)

test("languages: every translation matches the English fields and format arguments", function()
    setup()
    local function formats(text)
        local result = {}
        for token in text:gmatch("%%[%d%.]*[a-zA-Z]") do result[#result + 1] = token end
        return table.concat(result, ",")
    end
    local function check(source, value, path)
        eq(type(value), type(source), path)
        if type(source) == "table" then
            for key, text in pairs(source) do check(text, rawget(value, key), path .. "." .. key) end
            for key in pairs(value) do truthy(source[key], path .. " has unexpected " .. key) end
        else
            truthy(value:find("%S"), path)
            eq(formats(value), formats(source), path)
        end
    end
    for _, code in ipairs({ "enUS", "deDE", "frFR", "ruRU", "ptBR", "esES", "esMX" }) do
        check(ns.LOCALES.enUS, ns.LOCALES[code], code)
    end
end)

test("languages: flag menu updates the same window, radar, bindings and warning", function()
    setup()
    local C = ns.Config
    C.Open("shaman")
    C._advisorMove:Click()
    C._importBox.edit:SetText("unfinished input")
    local count, profile = #M.frames, ns.Profile.Export()
    local original = LOCALIZED_CLASS_NAMES_MALE
    LOCALIZED_CLASS_NAMES_MALE = { SHAMAN = "Client name" }
    for _, code in ipairs({ "frFR", "ruRU", "deDE", "ptBR", "esES", "enUS" }) do
        C._languageButton:Click()
        truthy(C._languageMenu:IsShown())
        C._languageRows[code]:Click()
        local lang = ns.LOCALES[code]
        eq(ns.language, code)
        eq(C.currentTab, "shaman")
        eq(C._languageButton.caption._text, lang.LANGUAGE)
        eq(C._languageButton.flags, nil)
        eq(C._languageRows[code]._parent, C._languageMenu)
        eq(C._languageMenu:IsShown(), false)
        eq(C._nav.shaman.caption, lang.CLASS.SHAMAN)
        eq(C._nav.shaman.text._text, lang.CLASS.SHAMAN)
        eq(AoEKingConfig.title._text, lang.CLASS.SHAMAN)
        eq(C._nav.mage.caption, lang.CLASS.MAGE)
        eq(C._areaPages.MISC.switches.thrown.text._text, lang.THROWN_ITEMS)
        eq(C._elementSwatches[2].name._text, lang.ELEMENT[2])
        eq(C._edge.buttons[1].text._text, lang.OPACITY_LIGHT)
        eq(C._testBtn.caption._text, lang.SHOW_TEST)
        eq(C._advisorMove.caption._text, lang.ADVISOR_LOCK)
        eq(ns.Advisor._frame().sub._text, string.format(lang.ADVISOR_WHY.fear, lang.ADVISOR_SAMPLE))
        eq(ns.Advisor._frame().text._text, lang.TOTEM_NAMES.tremor)
        eq(ns.Radar._warning._text, lang.NO_POSITION)
        eq(BINDING_NAME_AOEKING_GROUND, lang.BIND_GROUND)
        eq(C._importBox.edit:GetText(), "unfinished input")
        eq(ns.Profile.Export(), profile)
        eq(#M.frames, count)
        eq(#ns.log, 0, ns.log[1])
    end
    LOCALIZED_CLASS_NAMES_MALE = original
    eq(#C._languageRows.enUS.flags, 2)
    eq(#ns.languages, 6)
    C._languageButton:Click()
    C._nav.shaman:Click()
    eq(C._languageMenu:IsShown(), false)
end)

test("languages: totem labels follow the menu and spell matching follows the client", function()
    setup({ radar = true })
    for key in pairs(ns.TOTEMS_BY_KEY) do truthy(ns.L.TOTEM_NAMES[key], key) end
    cast(2, 8160)
    local reg = ns.Tracker.active[2]
    eq(ns.Tracker.DisplayName(reg), "Strength of Earth Totem")
    ns.SelectLanguage("frFR")
    ns.Radar.Update()
    truthy(ns.Radar._lines[1].text._text:find("Totem de Force de la Terre", 1, true))
    eq(reg.name, "Strength of Earth Totem")
    truthy(ns.RadiusCheck._totemBuff(reg.name, { { name = "Strength of Earth" } }))
    eq(ns.Tracker.DisplayName({ key = "unknown", name = "Custom" }), "Custom")
end)

test("languages: French and Russian spell descriptions use client units", function()
    setup()
    local parse = ns.Geo.RadiusFromText
    eq(parse("dans un rayon de 20 mètres"), 20)
    eq(parse("dans un rayon de 30 m"), 30)
    eq(parse("на расстоянии 10 м."), 10)
    eq(parse("в радиусе 25 метров"), 25)
    eq(parse("в радиусе 20 м"), 20)
    eq(parse("30 мин."), nil)
    eq(parse("15 minutes"), nil)
    eq(parse("150 м."), nil)
end)

test("probe: /aoe probe records every frame, owns the marker, gives everything back; data recovers the camera", function()
    setup()
    M.navOn = true
    ns.db.ground.navAnchor = "always" -- legacy Track.lua solver test
    ns.db.ground.oldTracker = true
    M.zoom, M.facing = 18, 0.2
    M.positions.player = { 30, 10, 1 }
    local saved = { yaw = TRUTH.yaw, pitch = TRUTH.pitch }
    TRUTH.yaw, TRUTH.pitch = 0.9, math.rad(32)
    SlashCmdList.AOEKING("probe")
    truthy(ns.Probe.active, "running")
    eq(ns.Nav.probe, true)
    local f = ns.Probe._frame()
    local frames = 0
    -- the game draws the pin placed the frame before (1 frame lag), 30 frames a second
    while ns.Probe.active and frames < 2000 do
        navSync(30, 10)
        M.Update(f, 1 / 30)
        M.Update(AoEKingGround, 1 / 30) -- the ground drawing keeps running and must not touch the marker
        M.Advance(1 / 30)
        frames = frames + 1
    end
    truthy(not ns.Probe.active, "stopped by itself")
    local run = AoEKingDB.probes[#AoEKingDB.probes]
    eq(run.stopped, "done")
    truthy(#run.rows > 900 and #run.rows < 1200, "rows: " .. #run.rows)
    eq(ns.Nav.probe, false)
    eq(ns.Nav.Reason() ~= "probe", true)
    -- every point was used and the measured spot matches the TRUE projection of the point placed
    -- one frame earlier (what the analysis will assume first)
    local used, good, checked = {}, 0, 0
    local prev
    for _, row in ipairs(run.rows) do
        local cols = {}
        for v in (row .. "|"):gmatch("([^|]*)|") do cols[#cols + 1] = v end
        local idx, mx, my = tonumber(cols[2]), tonumber(cols[3]), tonumber(cols[4])
        if idx and idx > 0 then used[idx] = true end
        if prev and prev > 0 and mx and cols[6] == "0" then
            local pt = ns.Probe.points[prev]
            local x, y = ns.Ground.Project(trueCam(), pt[1], pt[2], 0)
            checked = checked + 1
            if x and math.abs(x - mx) < 0.05 and math.abs(y - my) < 0.05 then good = good + 1 end
        end
        prev = idx
    end
    local nUsed = 0
    for _ in pairs(used) do nUsed = nUsed + 1 end
    eq(nUsed, #ns.Probe.points, "all 36 points used")
    truthy(checked > 300 and good == checked, string.format("%d/%d rows match the true camera", good, checked))
    -- for the offline analysis test (tools/probe_analyze.py)
    local out = io.open(os.getenv("AOEKING_PROBE_SIM") or "/tmp/aoek_probe_sim.lua", "w")
    if out then
        out:write("AoEKingDB = { probes = { { ui = { 1920, 1080 }, cvars = { cameraFov = \"90\" }, columns = \"" .. run.columns .. "\", rows = {\n")
        for _, row in ipairs(run.rows) do out:write(string.format("%q,\n", row)) end
        out:write("}, points = {\n")
        for _, pt in ipairs(ns.Probe.points) do out:write(string.format("{ %.6f, %.6f, %d },\n", pt[1], pt[2], pt[3])) end
        out:write(string.format("}, truth = { yaw = %.6f, pitch = %.6f, zoom = %.4f } } } }\n", TRUTH.yaw, TRUTH.pitch, M.zoom))
        out:close()
    end
    TRUTH.yaw, TRUTH.pitch = saved.yaw, saved.pitch
    eq(#ns.log, 0, table.concat(ns.log, " | "))
end)

-- 10. Performance -----------------------------------------------------------
test("performance: ground mode with 4 totems (adaptive curves)", function()
    groundWith(12, 4)
    for e, id in pairs({ [1] = 8190, [3] = 5394, [4] = 999001 }) do
        ns.Tracker.Register(e, id, e * 3, -e * 2, 1)
    end
    local t0 = os.clock()
    for _ = 1, 2000 do M.Update(AoEKingGround, 0.1) end
    local ms = (os.clock() - t0) * 1000 / 2000
    out(string.format("        %.3f ms per ground frame (runs 30 times a second)", ms))
    truthy(ms < 2, "too slow")
end)

test("performance: every frame with the camera tracker and 4 totems (100 fps budget)", function()
    local saved = { TRUTH.yaw, TRUTH.pitch }
    setup()
    M.navOn = true
    ns.db.ground.navAnchor = "always" -- legacy Track.lua solver test
    ns.db.ground.oldTracker = true
    M.zoom, M.facing = 20, 0.2
    M.positions.player = { 0, 0, 1 }
    for e, id in pairs({ [1] = 8190, [2] = 8075, [3] = 5394, [4] = 999001 }) do
        ns.Tracker.Register(e, id, e * 3, -e * 2, 1)
    end
    TRUTH.yaw, TRUTH.pitch = 0.3, math.rad(35)
    for i = 1, 60 do navSync(0, 0) M.Update(AoEKingGround, 0.01) M.Advance(0.01) end
    local fits0 = ns.Track.fitIterations or 0
    local t0 = os.clock()
    local N = 1500
    for i = 1, N do
        TRUTH.yaw = 0.3 + math.rad(45) * i / 100
        navSync(0, 0)
        M.Update(AoEKingGround, 0.01)
        M.Advance(0.01)
    end
    local ms = (os.clock() - t0) * 1000 / N
    local it = ((ns.Track.fitIterations or 0) - fits0) / N
    out(string.format("        %.3f ms per frame turning (tracker + 4 adaptive areas), %.1f fit iterations/frame", ms, it))
    TRUTH.yaw, TRUTH.pitch = saved[1], saved[2]
    truthy(ms < 2.5, "too slow")
end)

test("performance: 10,000 radar updates with 4 totems and 4 members", function()
    setup({ radar = true })
    M.group = {}
    for i = 1, 4 do
        M.group[i] = { unit = "party" .. i, classToken = "SHAMAN" }
        M.positions["party" .. i] = { i * 3, -i * 2, 1 }
    end
    SlashCmdList.AOEKING("test")
    local t0 = os.clock()
    for i = 1, 10000 do
        M.facing = (i % 628) / 100
        M.Update(radar(), 0.1)
    end
    local ms = (os.clock() - t0) * 1000
    out(string.format("        %.3f ms per radar update (runs 20 times a second)", ms / 10000))
    truthy(ms / 10000 < 1, "too slow")
end)

out(string.format("\n%d tests, %d failure(s)", total, #failures))
os.exit(#failures == 0 and 0 or 1)

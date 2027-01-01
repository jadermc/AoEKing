-- Run from the packaged addon directory, against the files in its actual manifest.
local testRoot, flavor = ...
local M = dofile(testRoot .. "/wow_mock.lua")
local files, version, iface, savedVars = {}
for line in io.lines("AoEKing.toc") do
    version = version or line:match("^## Version:%s*(%S+)")
    iface = iface or line:match("^## Interface:%s*(%S+)")
    savedVars = savedVars or line:match("^## SavedVariables:%s*(%S+)")
    if not line:match("^##") and line:match("%S") then files[#files + 1] = line:match("^%s*(.-)%s*$") end
end
assert(version, "missing ## Version in AoEKing.toc")
do
    local authors = 0
    for line in io.lines("AoEKing.toc") do
        if line:match("^## Author:") then
            authors = authors + 1
            assert(line:gsub("\r$", "") == "## Author: GiantCrab", "unexpected author")
        end
    end
    assert(authors == 1, "expected exactly one author")
end
assert(iface == "16001", "unexpected ## Interface in AoEKing.toc: " .. tostring(iface))
assert(savedVars and savedVars:find("AoEKingDB", 1, true), "missing ## SavedVariables: AoEKingDB in AoEKing.toc")
do
    local bf = assert(io.open("Bindings.xml", "rb"), "missing Bindings.xml")
    local xml = bf:read("*a")
    bf:close()
    assert(xml:find("AOEKING_ALIGN", 1, true) and xml:find("align", 1, true), "missing instance binding")
    assert(xml:find("AOEKING_ANCHOR", 1, true) and xml:find("anchor", 1, true), "missing totem binding")
    assert(xml:find("ground", 1, true) and xml:find("radar", 1, true) and xml:find("config", 1, true), "Bindings.xml missing expected bindings")
end
do -- what the addon says it is when the game cannot read the manifest
    local cf = assert(io.open("Core.lua", "rb"), "missing Core.lua")
    local spare = cf:read("*a"):match('GetAddOnMetadata%(ADDON, "Version"%)%) or "([^"]+)"')
    cf:close()
    assert(spare == version, "Core.lua falls back to version " .. tostring(spare))
end
do -- a text that went through the wrong encoding has "?" where its letters were: a translation asks as often as the English
    local texts = {}
    for _, name in ipairs({ "Locales", "Locale-deDE", "Locale-esES", "Locale-frFR", "Locale-ptBR", "Locale-ruRU" }) do
        assert(loadfile(name .. ".lua"))("AoEKing", texts)
    end
    local function asks(text) return select(2, text:gsub("%?", "")) end
    local languages = 0
    for language, list in pairs(texts.LOCALES) do
        languages = languages + 1
        for key, english in pairs(texts.LOCALES.enUS) do
            local text = list[key]
            assert(type(text) ~= "string" or asks(text) == asks(english),
                language .. "." .. key .. " lost letters: " .. tostring(text))
        end
    end
    assert(languages == 7, "languages checked: " .. languages) -- six files, and esMX reads the one of esES
end
local dev = flavor == "dev"
local records = flavor ~= "public" -- a test build has "/aoe record", the published one has not
local expectedFlags = {
    enUS = "US GB", deDE = "DE", frFR = "FR", ruRU = "RU", ptBR = "BR", esES = "ES",
}

local function login(locale, character)
    M.locale, M.frames, M.tickers, M.printed = locale, {}, {}, {}
    M.spells, M.totems, M.group = {}, {}, {}
    M.positions.player = { 0, 0, 1 }
    M.spells[8160] = { name = "Strength of Earth Totem", desc = "Party within 20 yards.", icon = 1 }
    M.Install()
    local unitName = UnitName
    if character then
        UnitName = function(unit)
            if unit == "player" then return character end
            return unitName(unit)
        end
    end
    C_AddOns.GetAddOnMetadata = function() return version end
    local saved = 0
    SaveView = function() saved = saved + 1 end
    local ns = M.Load(".", files)
    M.FireEvent("PLAYER_LOGIN")
    M.FireEvent("PLAYER_ENTERING_WORLD")
    return ns, function() return saved end
end

for _, locale in ipairs({ "enUS", "ptBR", "esES", "esMX", "deDE", "frFR", "ruRU" }) do
    AoEKingDB = { language = locale }
    local ns, savedViews = login(locale)
    assert(ns.version == version and ns.language == locale, locale)
    local notice = assert(ns.Config._notice)
    assert(notice:IsShown() and notice.limits._text == ns.LOCALES[locale].NOTICE_LIMITS)
    assert(notice.dontShow and not notice.dontShow.checked)
    M.printed = {}
    notice.accept:Click()
    local firstStep = table.concat(M.printed, " ")
    assert(firstStep:find(ns.L.CLASS.SHAMAN, 1, true), "first step names the player's tab")
    assert(not firstStep:find(ns.L.SHOW_TEST, 1, true) and not firstStep:find(ns.L.SHOW_TEST_AREA, 1, true))
    assert(not AoEKingDB.noticeAccepted and not notice:IsShown())
    ns.Config._noticeDismissed, ns.Config._notice = nil, nil
    M.FireEvent("PLAYER_ENTERING_WORLD")
    notice = assert(ns.Config._notice)
    assert(notice:IsShown())
    notice.dontShow:Click()
    notice.accept:Click()
    assert(AoEKingDB.noticeAccepted and not notice:IsShown())
    assert(ns.db.ground.autoRecord == false, "autoRecord must be off by default")
    assert(ns.L.CINEMA_HINT:find("DLSS 5", 1, true) and not ns.L.CINEMA_HINT:find("DLLS 5", 1, true), locale .. ": DLSS 5")
    for _, name in ipairs({"campfire-xmas", "campfire-lit-xmas"}) do
        assert(not io.open("Media/" .. name .. ".jpg", "rb"), name .. ": Christmas jpg is back")
        assert(not io.open("Media/" .. name .. ".tga", "rb"), name .. ": Christmas tga is back")
    end
    for _, name in ipairs({"campfire", "campfire-lit"}) do
        assert(not io.open("Media/" .. name .. ".tga", "rb"), name .. ": the big TGA is back")
        local art = assert(io.open("Media/" .. name .. ".jpg", "rb"), name)
        local data = art:read("*a")
        art:close()
        assert(data:sub(1, 2) == "\255\216" and data:sub(-2) == "\255\217" and #data < 300000, name)
        -- walk the JPEG segments to the frame header: 8 bits, 1024x512, 3 colors
        local at, found = 3, false
        while not found do
            local mark, kind, hi, lo = data:byte(at, at + 3)
            assert(mark == 255 and lo, name)
            if kind == 192 or kind == 194 then
                local bits, h1, h2, w1, w2, colors = data:byte(at + 4, at + 9)
                assert(bits == 8 and h1*256 + h2 == 512 and w1*256 + w2 == 1024 and colors == 3, name)
                found = true
            end
            at = at + 2 + hi*256 + lo
        end
    end
    for _, name in ipairs({"cinema-rim", "cinema-light", "cinema-prism"}) do
        local art = assert(io.open("Media/" .. name .. ".tga", "rb"))
        local w, h, bpp = 256, 128, 32
        local header = art:read(18)
        assert(header:byte(3) == 2 and header:byte(17) == bpp)
        assert(header:byte(13) + 256*header:byte(14) == w)
        assert(header:byte(15) + 256*header:byte(16) == h)
        assert(art:seek("end") == 18 + w*h*bpp/8)
        art:close()
    end
    for _, name in ipairs({"welcome", "shaman", "mage", "hunter", "warrior", "paladin", "rogue", "priest", "warlock", "druid"}) do
        assert(not io.open("Media/icon-" .. name .. "-xmas.tga", "rb"), name .. ": Christmas icon is back")
        local art = assert(io.open("Media/icon-" .. name .. ".tga", "rb"), name)
        local header = art:read(18)
        assert(header:byte(3) == 2 and header:byte(17) == 32, name)
        assert(header:byte(13) + 256*header:byte(14) == 64, name)
        assert(header:byte(15) + 256*header:byte(16) == 64, name)
        local sz = art:seek("end")
        assert(sz == 18 + 64*64*4 or sz == 18 + 64*64*4 + 26, name)
        art:close()
    end
    assert(not io.open("Media/disc.tga", "rb"), "obsolete area fill in archive")
    for _, spec in ipairs({
        { "arrow", 64, 64 }, { "border", 256, 256 }, { "ring-wait", 512, 512 },
        { "dot", 32, 32 }, { "gear", 32, 32 }, { "mask", 256, 256 }, { "ring", 512, 512 },
    }) do
        local name, w, h = spec[1], spec[2], spec[3]
        local art = assert(io.open("Media/" .. name .. ".tga", "rb"), name)
        local header = art:read(18)
        assert(header and #header == 18 and header:byte(3) == 2 and header:byte(17) == 32, name)
        assert(header:byte(13) + 256*header:byte(14) == w, name)
        assert(header:byte(15) + 256*header:byte(16) == h, name)
        local sz = art:seek("end")
        assert(sz == 18 + w*h*4 or sz == 18 + w*h*4 + 26, name .. " size=" .. tostring(sz))
        if name == "ring" or name == "ring-wait" then
            for y = 96, 415 do
                art:seek("set", 18 + (y*w + 96)*4)
                local row = art:read(320*4)
                for i = 4, #row, 4 do assert(row:byte(i) == 0, name .. " center is not clear") end
            end
        end
        art:close()
    end
    do
        local art = assert(io.open("Media/logo.tga", "rb"), "logo")
        local header = art:read(18)
        assert(header:byte(3) == 2 and header:byte(17) == 32 and header:byte(13) == 128 and header:byte(15) == 128)
        assert(art:seek("end") == 18 + 128*128*4)
        art:close()
    end
    if not dev then
        -- Even a legacy profile that opted in must not create these controls or start recording.
        ns.db.ground.showDevTools, ns.db.ground.autoRecord = true, true
        M.FireEvent("PLAYER_ENTERING_WORLD")
        assert(not ns.Recorder and not ns.Diary and not AoEKingDB.diag)
    end
    ns.Config.Open("welcome")
    assert(AoEKingConfig:GetWidth() == 1048 and AoEKingConfig:GetHeight() == 736, "full-size window")
    local button = assert(ns.Config._cinema)
    assert(button.caption._text == ns.L.CINEMA_BUTTON)
    button:Click()
    assert(ns.Cinema.active and ns.Config._pages.welcome.art._texture:match("campfire%-lit%.jpg$"))
    button:Click()
    assert(not ns.Cinema.active and ns.Config._pages.welcome.art._texture:match("campfire%.jpg$"))
    assert((ns.Dev ~= nil) == dev and (ns.Probe ~= nil) == dev)
    for _, key in ipairs({ "pin", "probe", "save", "perf", "hud", "radius" }) do
        assert((ns.Commands[key] ~= nil) == dev, key)
    end
    local help = table.concat(ns.L.HELP, "\n")
    for _, key in ipairs({ "test", "status", "plates", "record" }) do
        local has = dev or key == "record" and records
        assert((ns.Commands[key] ~= nil) == has, key)
        assert((help:find("/aoe " .. key, 1, true) ~= nil) == has, "help for " .. key)
        if not has then SlashCmdList.AOEKING(key) end
    end
    for _, key in ipairs({ "config", "ground", "clear", "radar", "export", "diag", "reset", "align", "anchor" }) do
        assert(ns.Commands[key] and help:find("/aoe " .. key, 1, true), key)
    end
    -- Keep the complete command vocabulary independent of the selected language.
    local allowed = {}
    local names = "config diag align anchor ground radar lock unlock clear export import reset"
    if records then names = names .. " record" end
    if dev then names = names .. " test status plates radius save perf pin hud probe" end
    for key in names:gmatch("%w+") do
        allowed[key] = true
        assert(ns.Commands[key], "missing command: " .. key)
    end
    for key in pairs(ns.Commands) do assert(allowed[key], "unexpected command: " .. key) end
    local function checkCommands(text)
        for key in text:gmatch("/aoe%s+([%w_]+)") do
            assert(allowed[key], locale .. ": unknown command in " .. text)
        end
    end
    -- The heading joins the two slash prefixes with a translated conjunction.
    for i = 2, #ns.L.HELP do checkCommands(ns.L.HELP[i]) end
    -- Catalogs also contain developer messages in the player archive.
    local function references(text)
        local commands = {}
        for cmd in text:gmatch("/aoe%s+([%w_]+)") do commands[#commands+1] = cmd end
        table.sort(commands)
        return table.concat(commands, " ")
    end
    for key, text in pairs(ns.LOCALES[locale]) do
        if type(text) == "string" then
            assert(references(text) == references(ns.LOCALES.enUS[key]), locale .. "." .. key)
        end
    end
    assert(BINDING_NAME_AOEKING_ANCHOR == ns.L.BIND_ANCHOR and ns.L.BIND_ANCHOR)
    local C = ns.Config
    if dev then
        assert(C._devBox and not C._devBox:IsShown(), "internal tools initially hidden")
    else
        assert(not ns.Tracker.test and not next(ns.Tracker.active) and not ns.Recorder and not AoEKingDB.diag)
        assert(C._feedback:IsShown() and not C._restoreBtn:IsShown())
        for _, name in ipairs(C.CLASS_OPEN) do
            C._nav[name:lower()]:Click()
            assert(C.currentTab == name:lower() and not C._feedback:IsShown() and C._restoreBtn:IsShown())
            assert(not C._testBtn and not C._showDevTools and not C._devBox and not C._navAnchor, name)
        end
        C._nav.welcome:Click()
        assert(C._feedback:IsShown() and not C._restoreBtn:IsShown())
    end
    SlashCmdList.AOEKING("config shaman")
    assert(ns.Config.currentTab == "shaman")
    assert((C._testBtn ~= nil) == dev)
    assert(ns.Config._copyDiagBtn and ns.Config._copyDiagBtn:IsShown(), "copy diagnostic button visible")
    ns.Config._copyDiagBtn:Click()
    local diag = assert(ns.Config._diagPopup)
    assert(diag:IsShown())
    local diagText = diag.box.edit:GetText()
    assert(diagText:find("addon=" .. version, 1, true), "diagnostic has version")
    assert(not diagText:find("Muumuu", 1, true) and not diagText:find("Nightslayer", 1, true), "diagnostic has no PII")
    diag.close:Click()
    assert(not diag:IsShown())
    assert(#ns.languages == 6)
    local seen = {}
    for _, entry in ipairs(ns.languages) do
        assert(not seen[entry.code] and table.concat(entry.flags, " ") == expectedFlags[entry.code])
        seen[entry.code] = true
        ns.Config._languageButton:Click()
        ns.Config._languageRows[entry.code]:Click()
        assert(ns.language == entry.code and AoEKingDB.language == entry.code)
        if not dev then
            assert(not C._testBtn and not C._devBox and not C._showDevTools and not C._navAnchor)
            assert(not table.concat(ns.L.HELP, " "):find("/aoe test", 1, true))
        end
        assert(ns.Config._nav.shaman.caption == ns.LOCALES[entry.code].CLASS.SHAMAN)
        local toggle = ns.Config._languageButton
        assert(not toggle.flags and not ns.Config._languageMenu:IsShown())
        for i, flag in ipairs(entry.flags) do
            local path = "Interface\\AddOns\\AoEKing\\Media\\flag-" .. flag
            assert(ns.Config._languageRows[entry.code].flags[i]._texture == path)
            local file = assert(io.open("Media/flag-" .. flag .. ".tga", "rb"))
            assert(file:seek("end") == 18 + 64 * 32 * 4)
            file:close()
        end
    end
    assert(ns.SelectLanguage(locale))
    if dev then SlashCmdList.AOEKING("status") end
    SlashCmdList.AOEKING(dev and "record 30" or "record 30 probe")
    if records then
        assert(ns.Recorder and not AoEKingDB.diag.probe and not AoEKingDB.diag.auto)
        assert(AoEKingDB.diag.language == locale and AoEKingDB.diag.locale == GetLocale())
    else
        assert(not ns.Recorder and not AoEKingDB.diag)
    end
    if not dev then
        ns.db.radii.strength = 42
        assert(not ns.Profile.Import("AOEK2:radii.strength=50"))
        assert(ns.Tracker.Info(8160).radius == 20)
        assert(ns.db.radii.strength == 42)
    end
    M.Advance(0.25)
    M.Update(AoEKingGround, 0.25)
    assert(savedViews() == 0)
    if records then
        assert(#AoEKingDB.diag.samples > 0)
        SlashCmdList.AOEKING("record")
        assert(not ns.Recorder and AoEKingDB.diag.stopped == "command" and not ns.Camera.edge)
        SlashCmdList.AOEKING("record clear")
    end
    assert(not ns.Recorder and not AoEKingDB.diag)
    assert(ns.Nav.PlaceAt(0, 0, 2, 2, 1))
    M.FireEvent("PLAYER_LOGOUT")
    assert(not M.userPin and not AoEKingDB.ownPin)
    assert(#ns.log == 0, ns.log[1])
    io.write(flavor, " ", version, " ", locale, " passed\n")
end

-- A new account starts in English. Only the language should follow a second character.
AoEKingDB = {}
local first = login("frFR", "First")
assert(first.language == "enUS")
SlashCmdList.AOEKING("config shaman")
first.Config._languageButton:Click()
first.Config._languageRows.ruRU:Click()
assert(first.language == "ruRU")
local profile = first.Profile.Export()
M.FireEvent("PLAYER_LOGOUT")
local second, savedViews = login("deDE", "Second")
assert(first.profileKey ~= second.profileKey and first.db ~= second.db)
assert(second.language == "ruRU" and GetLocale() == "deDE")
SlashCmdList.AOEKING("config shaman")
assert(second.Config._languageButton.caption._text == second.LOCALES.ruRU.LANGUAGE)
assert(second.Profile.Import(profile))
assert(second.language == "ruRU" and AoEKingDB.language == "ruRU")
assert(not second.Profile.Import("AOEK2:language='ptBR'"))
second.Config._languageButton:Click()
second.Config._languageRows.enUS:Click()
assert(AoEKingDB.language == "enUS" and not second.Config._languageMenu:IsShown())
M.FireEvent("PLAYER_LOGOUT")
assert(savedViews() == 0 and #first.log == 0 and #second.log == 0)
io.write(flavor, " ", version, " account language passed\n")

-- Exercise the same manifest, bindings and Lua chunks a player will actually
-- install. Use neither editor instrumentation nor injected world coordinates.
for _,kind in ipairs({"party","raid"}) do
    AoEKingDB = { language = "ptBR" }
    M.instance,M.instanceType,M.zoom = true,kind,19
    local ns, savedViews = login("ptBR", "Inside")
    local G = ns.Ground
    UnitPosition = function() return nil end
    GetPlayerFacing = function() return nil end
    C_Map.GetPlayerMapPosition = function() return nil end
    IsPlayerMoving = function() return false end
    local cam = G.BaseCamera()
    cam.pitch,cam.yaw,cam.target = math.rad(58),0,ns.Camera.AimHeight()
    GetCursorPosition = function() return G.Project(cam,0,0,0) end
    SlashCmdList.AOEKING("align")
    M.totems[2] = { name=M.spells[8160].name, start=M.time, duration=120, icon=1, id=8160 }
    M.FireEvent("UNIT_SPELLCAST_SUCCEEDED","player","ours",8160)
    M.Advance(0.02)
    M.Update(AoEKingGround,0.02)
    assert(ns.Instance.state.source == "local" and G._mode == "instance",G._mode)
    local edge = assert(G._drawings.e2)
    assert(not edge.hidden and not edge.fillTexture and savedViews() == 0)
    M.FireEvent("PLAYER_STARTED_LOOKING")
    M.Advance(0.02)
    M.Update(AoEKingGround,0.02)
    assert(edge.hidden and not M.userPin)
    M.FireEvent("PLAYER_STOPPED_LOOKING")
    M.Advance(0.02)
    M.Update(AoEKingGround,0.02)
    AoEKing_Binding("align")
    local old = ns.Tracker.active[2]
    local expires = old.expires
    GetCursorPosition = function() return G.Project(cam,6,-2,0) end
    if kind=="party" then SlashCmdList.AOEKING("anchor 2") else AoEKing_Binding("anchor") end
    M.Advance(0.02)
    M.Update(AoEKingGround,0.02)
    assert(not edge.hidden and not M.userPin and old==ns.Tracker.active[2] and old.expires==expires)
    assert(math.abs(old.n-6)<0.0001 and math.abs(old.w+2)<0.0001 and savedViews()==0)
    M.FireEvent("PLAYER_LOGOUT")
    assert(not ns.db.keptTotems and #ns.log == 0, ns.log[1])
    io.write(flavor, " ", version, " ", kind, " edge passed\n")
end

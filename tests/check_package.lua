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
assert(iface == "16001", "unexpected ## Interface in AoEKing.toc: " .. tostring(iface))
assert(savedVars and savedVars:find("AoEKingDB", 1, true), "missing ## SavedVariables: AoEKingDB in AoEKing.toc")
do
    local bf = assert(io.open("Bindings.xml", "rb"), "missing Bindings.xml")
    local xml = bf:read("*a")
    bf:close()
    assert(xml:find("ground", 1, true) and xml:find("radar", 1, true) and xml:find("config", 1, true), "Bindings.xml missing expected bindings")
end
local dev = flavor == "dev"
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
    notice.accept:Click()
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
    for _, spec in ipairs({
        { "arrow", 64, 64 }, { "border", 256, 256 }, { "disc", 256, 256 },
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
        art:close()
    end
    do
        local art = assert(io.open("Media/logo.tga", "rb"), "logo")
        local header = art:read(18)
        assert(header:byte(3) == 2 and header:byte(17) == 32 and header:byte(13) == 128 and header:byte(15) == 128)
        assert(art:seek("end") == 18 + 128*128*4)
        art:close()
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
    assert(ns.Commands.status and ns.Commands.record)
    SlashCmdList.AOEKING("config shaman")
    assert(ns.Config.currentTab == "shaman")
    assert(ns.Config._devBox and not ns.Config._devBox:IsShown(), "dev tools hidden by default")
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
    SlashCmdList.AOEKING("status")
    SlashCmdList.AOEKING(dev and "record 30" or "record 30 probe")
    assert(not AoEKingDB.diag.probe)
    assert(AoEKingDB.diag.language == locale and AoEKingDB.diag.locale == GetLocale())
    if not dev then
        ns.db.radii.strength = 42
        assert(not ns.Profile.Import("AOEK2:radii.strength=50"))
        assert(ns.Tracker.Info(8160).radius == 20)
        assert(ns.db.radii.strength == 42)
    end
    M.Advance(0.25)
    M.Update(AoEKingGround, 0.25)
    assert(savedViews() == 0 and #AoEKingDB.diag.samples > 0)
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

-- AoE King: startup, events, slash commands and error handling.
local ADDON, ns = ...
local L = ns.L

ns.version = (C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(ADDON, "Version"))
    or (GetAddOnMetadata and GetAddOnMetadata(ADDON, "Version")) or "1.1.2.0"

function ns.Notify(msg)
    print("|cff66ccffAoE King|r: " .. msg)
end

-- Nothing fails silently: show it once in chat, keep it in the log with version/stack,
-- and throttle repeated bursts so a recurring error never lags the client.
local notified = {}
local whereBurst, errBurst = {}, {}
local BURST_WINDOW, BURST_LIMIT = 10, 3
ns.lastStacks = {}
local function withStack(e) return tostring(e) .. (debugstack and ("\n" .. debugstack(2, 6, 0)) or "") end
function ns.Safe(where, fn, ...)
    local now = GetTime and GetTime() or 0
    local wb = whereBurst[where]
    local handler = (wb and now - wb.t <= BURST_WINDOW and wb.count >= BURST_LIMIT) and tostring or withStack
    local ok, err
    local n = select("#", ...)
    if n == 0 then
        ok, err = xpcall(fn, handler) -- the calls of every frame: nothing is created
    else
        -- Lua 5.1 xpcall does not forward arguments: wrap them in a closure
        local args = { ... }
        ok, err = xpcall(function() return fn(unpack(args, 1, n)) end, handler)
    end
    if not ok then
        local short = tostring(err):match("^[^\n]*") or "?"
        if not wb or now - wb.t > BURST_WINDOW then
            wb = { t = now, count = 1 }
            whereBurst[where] = wb
        else
            wb.count = wb.count + 1
        end
        local key = tostring(where) .. "\0" .. short
        local eb = errBurst[key]
        if not eb or now - eb.t > BURST_WINDOW then
            eb = { t = now, count = 1 }
            errBurst[key] = eb
        else
            eb.count = eb.count + 1
        end
        if ns.log and eb.count <= BURST_LIMIT + 1 then
            local log = ns.log
            local suffix = eb.count > BURST_LIMIT and " (throttled)" or ""
            log[#log + 1] = (date and date("%d/%m %H:%M:%S") or "")
                .. " [v" .. tostring(ns.version or "?") .. " " .. where .. "] " .. short .. suffix
            while #log > 20 do table.remove(log, 1) end
        end
        if eb.count <= BURST_LIMIT then
            ns.lastStacks[#ns.lastStacks + 1] = {
                time = date and date("%d/%m %H:%M:%S") or "",
                version = ns.version or "?",
                where = where,
                err = tostring(err),
            }
            while #ns.lastStacks > 10 do table.remove(ns.lastStacks, 1) end
        end
        if not notified[short] then
            notified[short] = true
            ns.Notify(string.format(L.ERROR, where, short))
            local eh = geterrorhandler and geterrorhandler()
            if type(eh) == "function" then
                pcall(eh, "[AoE King v" .. tostring(ns.version or "?") .. " " .. tostring(where) .. "] " .. tostring(err))
            end
        end
    end
    return ok
end

function ns.ApplyAll()
    ns.Tracker.RefreshRadii()
    ns.Radar.ApplyConfig()
    ns.Ground.Apply()
end

function ns.Restore()
    ns.Cinema.Stop()
    ns.Profile.Restore()
    ns.ApplyAll()
    ns.Notify(L.RESET_DONE)
end

-- Restoring erases every setting of the character: it takes two requests within RESTORE_WAIT seconds.
-- True when this one was the second.
ns.RESTORE_WAIT = 8
local restoreAsked
function ns.AskRestore()
    local t = GetTime()
    if restoreAsked and t - restoreAsked <= ns.RESTORE_WAIT then
        restoreAsked = nil
        ns.Restore()
        return true
    end
    restoreAsked = t
    return false
end

function ns.ToggleGround()
    ns.db.ground.enabled = not ns.db.ground.enabled
    ns.Ground.Apply()
    ns.Notify(ns.db.ground.enabled and L.GROUND_ON or L.GROUND_OFF)
end

function ns.ToggleRadar()
    ns.db.enabled = not ns.db.enabled
    ns.Radar.ApplyConfig()
    ns.Notify(ns.db.enabled and L.RADAR_ON or L.RADAR_OFF)
end

local function updateBindings()
    BINDING_NAME_AOEKING_GROUND = L.BIND_GROUND
    BINDING_NAME_AOEKING_RADAR = L.BIND_RADAR
    BINDING_NAME_AOEKING_ALIGN = L.BIND_ALIGN
    BINDING_NAME_AOEKING_ANCHOR = L.BIND_ANCHOR
    BINDING_NAME_AOEKING_CONFIG = L.BIND_CONFIG
end

-- Language belongs to the account. Importing or resetting a character must not change it.
function ns.SelectLanguage(code)
    if not ns.LOCALES[code] or not ns.db then return false end
    ns.language = code
    AoEKingDB.language = code
    updateBindings()
    ns.Config.RefreshLanguage()
    ns.Radar.RefreshLanguage()
    if ns.Advisor.unlocked then ns.Advisor.Show("fear", L.ADVISOR_SAMPLE) end
    return true
end

-- Events
local events = {}
local f = CreateFrame("Frame")
ns.EventFrame = f

local function safeRegister(event, unit)
    local ok, err
    if unit then
        ok, err = pcall(f.RegisterUnitEvent, f, event, unit)
    else
        ok, err = pcall(f.RegisterEvent, f, event)
    end
    if not ok and ns.log then
        local short = tostring(err):match("^[^\n]*") or "?"
        ns.log[#ns.log + 1] = (date and date("%d/%m %H:%M:%S") or "")
            .. " [v" .. tostring(ns.version or "?") .. " event:" .. tostring(event) .. "] " .. short
        while #ns.log > 20 do table.remove(ns.log, 1) end
    end
    if not ok or ns.Tracker.IsSecret(err) then return false end
    if err == nil and f.IsEventRegistered then
        local checked, registered = pcall(f.IsEventRegistered, f, event)
        return checked and not ns.Tracker.IsSecret(registered) and registered == true
    end
    return err == true
end
ns.SafeRegisterEvent = safeRegister

-- The game skips a missing file without a word. Copying a new version over an old folder can leave files behind.
local MODULES = { "Geo", "Tracker", "Instance", "InstanceView", "InstanceGuide", "Keys", "Aim", "Profile", "Nav", "Track", "Camera", "RadiusCheck", "Radar", "Ground",
    "MinimapButton", "Advisor", "Notice", "Reach", "Ready", "Cinema", "Config" }
local function checkFiles()
    local missing = {}
    for _, name in ipairs(MODULES) do
        if not ns[name] then missing[#missing + 1] = name .. ".lua" end
    end
    if #missing == 0 then return end
    local code = AoEKingDB and AoEKingDB.language
    ns.language = code and ns.LOCALES[code] and code or "enUS"
    ns.Notify(string.format(L.FILES_MISSING, table.concat(missing, ", ")))
end

function events.PLAYER_LOGIN()
    checkFiles()
    ns.Safe("profile", ns.Profile.Init)
    if not ns.db then
        ns.db = ns.Profile and ns.Profile.Copy and ns.Profile.Copy(ns.DEFAULTS) or {}
    end
    if type(AoEKingDB) ~= "table" then AoEKingDB = {} end
    ns.Safe("cinema", ns.Cinema.Recover)
    if ns.RecorderModule and ns.RecorderModule.Cleanup then ns.Safe("recorder", ns.RecorderModule.Cleanup) end
    if ns.Dev and ns.RecorderModule and ns.RecorderModule.StartDiary then ns.Safe("diary", ns.RecorderModule.StartDiary) end
    local code = AoEKingDB.language
    ns.language = ns.LOCALES[code] and code or "enUS"
    -- one step that fails (a game patch, another addon) must not leave the player without the others
    ns.Safe("bindings", updateBindings)
    ns.Safe("movement", ns.Instance.HookMovement)
    ns.Safe("spells", ns.Tracker.BuildSpellMap)
    ns.Safe("radar", ns.Radar.Create)
    ns.Safe("ground", ns.Ground.Create)
    -- a map pin of ours left from before (reload, disconnect) goes away (0.4.31)
    if ns.Nav then ns.Safe("nav", ns.Nav.CleanupOld) end
    -- totems still standing from before a /reload come back where they were cast (0.4.28)
    if ns.Safe("restore", ns.Tracker.RestoreAfterReload) then ns.Ground.RescanAll() end
    ns.Safe("config", ns.Config.RegisterInGame)
    ns.Safe("minimap", ns.MinimapButton.Init)
    safeRegister("UNIT_SPELLCAST_SENT", "player")
    safeRegister("UNIT_SPELLCAST_SUCCEEDED", "player")
    safeRegister("UNIT_SPELLCAST_START", "player")
    safeRegister("UNIT_SPELLCAST_CHANNEL_START", "player")
    safeRegister("UNIT_SPELLCAST_CHANNEL_STOP", "player")
    safeRegister("UNIT_SPELLCAST_FAILED", "player")
    safeRegister("UNIT_SPELLCAST_INTERRUPTED", "player")
    safeRegister("GLOBAL_MOUSE_DOWN")
    safeRegister("GLOBAL_MOUSE_UP")
    safeRegister("SPELL_UPDATE_COOLDOWN")
    safeRegister("PLAYER_TOTEM_UPDATE")
    safeRegister("SPELLS_CHANGED")
    safeRegister("PLAYER_REGEN_DISABLED")
    safeRegister("PLAYER_REGEN_ENABLED")
    safeRegister("PLAYER_LEAVING_WORLD")
    safeRegister("PLAYER_ENTERING_WORLD")
    ns.Instance.hasMoveEvents, ns.Instance.hasTurnEvents = true, true
    for _, event in ipairs({"PLAYER_STARTED_MOVING", "PLAYER_STOPPED_MOVING", "PLAYER_STARTED_LOOKING",
            "PLAYER_STOPPED_LOOKING", "PLAYER_STARTED_TURNING", "PLAYER_STOPPED_TURNING",
            "PLAYER_CONTROL_GAINED", "PLAYER_CONTROL_LOST"}) do
        local name = event
        events[name] = function() ns.Instance.Event(name) end
        local registered = safeRegister(name)
        if not registered and (name == "PLAYER_STARTED_MOVING" or name == "PLAYER_STOPPED_MOVING") then
            ns.Instance.hasMoveEvents = false
        elseif not registered then
            ns.Instance.hasTurnEvents = false
        end
    end
    safeRegister("ZONE_CHANGED_NEW_AREA")
    safeRegister("NAME_PLATE_UNIT_ADDED")
    safeRegister("NAME_PLATE_UNIT_REMOVED")
    safeRegister("GROUP_ROSTER_UPDATE")
    safeRegister("SPELL_DATA_LOAD_RESULT")
    ns.Safe("advisor", ns.Advisor.Init)
    ns.Safe("reach", ns.Reach.Init)
    ns.Safe("ready", ns.Ready.Init)
    if C_Timer and C_Timer.NewTicker then
        C_Timer.NewTicker(1, function()
            ns.Safe("sweep", function()
                if ns.Recorder then ns.Recorder.CheckTime() end
                if ns.Nav then ns.Nav.Retry() end
                ns.Tracker.Sweep()
                ns.Radar.UpdateVisibility()
            end)
        end)
    end
    -- the old version (Area Radar) loaded together would duplicate commands and drawings
    local loaded = (C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded("AreaRadar"))
        or (IsAddOnLoaded and IsAddOnLoaded("AreaRadar"))
    if loaded then ns.Notify(L.OLD_ADDON) end
end

function events.UNIT_SPELLCAST_SENT(unit, target, cast, spell)
    ns.Tracker.OnSent(unit, target, cast, spell)
    ns.Reach.OnSent(unit, target, cast, spell)
end

function events.UNIT_SPELLCAST_SUCCEEDED(unit, cast, spell)
    if ns.Tracker.IsSecret(unit) or unit ~= "player" or ns.Tracker.IsSecret(spell) or type(spell) ~= "number" then return end
    ns.Instance.Spell(spell)
    ns.Tracker.OnCast(unit, cast, spell)
    ns.Keys.Answered()
    ns.Reach.OnCast(spell, "done", cast)
    ns.Ground.RescanAll()
    ns.Radar.UpdateVisibility()
end

-- a spell with a cast bar, or that goes on while you hold it: aimed with the mouse (Aim.lua) or a group heal (Reach.lua)
local function answered(what)
    return function(unit, cast, spell)
        if ns.Tracker.IsSecret(unit) or unit ~= "player" or ns.Tracker.IsSecret(spell) or type(spell) ~= "number" then return end
        ns.Aim.Answered(spell, what, cast)
        ns.Reach.OnCast(spell, what, cast)
    end
end
events.UNIT_SPELLCAST_START = answered("start")
events.UNIT_SPELLCAST_CHANNEL_START = answered("channel")
local function stopped(unit, cast, spell)
    ns.Aim.Stopped(unit, cast, spell)
    ns.Reach.Stop(unit, cast, spell)
end
events.UNIT_SPELLCAST_CHANNEL_STOP = stopped
events.UNIT_SPELLCAST_FAILED = stopped
events.UNIT_SPELLCAST_INTERRUPTED = stopped
function events.GLOBAL_MOUSE_DOWN(button)
    if ns.Recorder and button == "LeftButton" then ns.Keys.Note("mouseDown") end
    ns.Aim.OnMouse(button)
end
function events.GLOBAL_MOUSE_UP(button)
    if ns.Recorder and button == "LeftButton" then ns.Keys.Note("mouseUp") end
    ns.Aim.OnMouse(button, true)
end

function events.SPELL_UPDATE_COOLDOWN(spell)
    ns.Tracker.TrapCooldown(spell)
end

function events.PLAYER_TOTEM_UPDATE(slot)
    ns.Tracker.OnSlotChanged(slot)
    ns.Ground.RescanAll()
    ns.Radar.UpdateVisibility()
end

function events.NAME_PLATE_UNIT_ADDED(unit) ns.Ground.OnPlateAdded(unit) end
function events.NAME_PLATE_UNIT_REMOVED(unit) ns.Ground.OnPlateRemoved(unit) end
function events.GROUP_ROSTER_UPDATE() ns.Ground.RescanAll() end

-- a spell's text arrived: totem areas are read from it (0.4.30)
function events.SPELL_DATA_LOAD_RESULT(id, ok)
    if ok and type(id) == "number" and ns.Tracker.spellRadius[id] == nil and (ns.AREAS[id] or ns.Tracker.IsTotem(id)) then
        ns.Tracker.RefreshRadii()
    end
end

local rebuildLater = false
function events.SPELLS_CHANGED()
    if InCombatLockdown() then rebuildLater = true return end
    ns.Tracker.BuildSpellMap()
    ns.Tracker.ResetNames()
    ns.Tracker.ForgetTextRadii() -- a new rank or talent can change the text
end

function events.PLAYER_REGEN_DISABLED()
    ns.InstanceView.Reset()
    ns.InstanceGuide.Cancel()
end

function events.PLAYER_REGEN_ENABLED()
    ns.Safe("cinema", ns.Cinema.Recover)
    if ns.Config._noticePending then ns.Safe("notice", ns.Config.FirstRun) end
    if ns.Nav then ns.Nav.Retry() end
    if rebuildLater then
        rebuildLater = false
        ns.Tracker.BuildSpellMap()
        ns.Tracker.ResetNames()
    end
    for _, reg in pairs(ns.Tracker.active) do ns.Tracker.ReadTimer(reg) end
    ns.Ground.Apply() -- nameplate CVars can only change out of combat
    ns.Tracker.Sweep()
    ns.Radar.UpdateVisibility()
end

function events.PLAYER_LEAVING_WORLD()
    ns.InstanceView.Reset()
    ns.InstanceGuide.Cancel()
    if ns.Nav then ns.Nav.LeaveWorld() end
end

function events.PLAYER_ENTERING_WORLD()
    ns.InstanceGuide.Reset()
    ns.Nav.EnterWorld()
    ns.Aim.Reset()
    ns.Keys.Reset()
    ns.Reach.Reset()
    if not ns.Cinema.ZoneAllowed() then ns.Safe("cinema", ns.Cinema.Stop) end
    ns.Safe("notice", ns.Config.FirstRun)
    if ns.Nav then ns.Nav.Retry() end
    ns.Instance.Zone()
    ns.Tracker.OnMapChanged()
    ns.Radar.UpdateVisibility()
    if ns.Dev and ns.RecorderModule then ns.Safe("recorder", ns.RecorderModule.AutoStart) end
end
events.ZONE_CHANGED_NEW_AREA = events.PLAYER_ENTERING_WORLD

-- give the player's pin / tracked quest / marker setting back
function events.PLAYER_LOGOUT()
    ns.Safe("cinema", ns.Cinema.Stop)
    if ns.Nav then pcall(ns.Nav.Release, "logout") end
    ns.Safe("plates", ns.Ground.SetPlateCVars, false, true) -- account-wide: other characters, or no addon next time
    ns.Safe("keep", ns.Tracker.SaveForReload)
end

-- The game blocked something and blamed this addon (taint): logged and shown once, never silent.
local blockedShown = {}
local function onBlocked(event, a1, a2)
    local who = (a1 == ADDON or a2 == ADDON) and true or (type(a1) == "string" and a1:find(ADDON, 1, true))
    if not who then return end
    local what = tostring(a2 or a1)
    if ns.Recorder then ns.Recorder.Event("blocked", event, what) end
    if ns.log then
        ns.log[#ns.log + 1] = (date and date("%d/%m %H:%M:%S") or "")
            .. " [v" .. tostring(ns.version or "?") .. " " .. event .. "] " .. what
        while #ns.log > 20 do table.remove(ns.log, 1) end
    end
    if not blockedShown[what] then
        blockedShown[what] = true
        ns.Notify(string.format(L.BLOCKED, what))
    end
end
function events.ADDON_ACTION_BLOCKED(a1, a2) onBlocked("ADDON_ACTION_BLOCKED", a1, a2) end
function events.ADDON_ACTION_FORBIDDEN(a1, a2) onBlocked("ADDON_ACTION_FORBIDDEN", a1, a2) end

safeRegister("PLAYER_LOGIN")
safeRegister("PLAYER_LOGOUT")
safeRegister("ADDON_ACTION_BLOCKED")
safeRegister("ADDON_ACTION_FORBIDDEN")
f:SetScript("OnEvent", function(_, event, ...)
    local h = events[event]
    if h then ns.Safe(event, h, ...) end
end)

local function sanitizeDiag(s)
    s = tostring(s or "")
    s = s:gsub("Player%-%d+%-%x+", "<player-guid>")
    return s
end

-- Safe plain-text diagnostic report for bug reports: version, client, class, language,
-- addon settings, CVars and recent errors/stacks. Never includes names, realms or coordinates.
function ns.DiagnosticReport()
    local lines = {}
    local v, build, _, toc = "?", "?", nil, "?"
    if GetBuildInfo then v, build, _, toc = GetBuildInfo() end
    local classToken = ns.Tracker.Class() or "?"
    local instType = ns.Instance.Kind()
    local inInst = instType ~= nil
    local uiW = UIParent and UIParent.GetWidth and math.floor((UIParent:GetWidth() or 0) + 0.5) or 0
    local uiH = UIParent and UIParent.GetHeight and math.floor((UIParent:GetHeight() or 0) + 0.5) or 0
    local uiScale = UIParent and UIParent.GetEffectiveScale and UIParent:GetEffectiveScale() or 1
    local winScale = AoEKingDB and tonumber(AoEKingDB.windowScale) or 1

    lines[#lines + 1] = "=== AoE King Diagnostic ==="
    lines[#lines + 1] = string.format("addon=%s | client=%s (%s) iface=%s",
        tostring(ns.version or "?"), tostring(v or "?"), tostring(build or "?"), tostring(toc or "?"))
    lines[#lines + 1] = string.format("locale=%s | language=%s | class=%s | instance=%s (%s)",
        tostring(GetLocale and GetLocale() or "?"), tostring(ns.language or "?"), tostring(classToken or "?"),
        inInst and "yes" or "no", tostring(instType or "none"))
    lines[#lines + 1] = string.format("ui=%dx%d scale=%.3f | windowScale=%.2f | combat=%s",
        uiW, uiH, uiScale, winScale, (InCombatLockdown and InCombatLockdown()) and "yes" or "no")
    -- Put the live instance readings on the first screen of the copy dialog.
    ns.Instance.Report(lines)

    local db = ns.db or {}
    local g = db.ground or {}
    local adv = db.advisor or {}
    local intensity, edgeName = ns.Profile.SnapOpacity(g.opacity), "?"
    for _, level in ipairs(ns.OPACITY_LEVELS) do
        if level.value == intensity then edgeName = ns.L[level.key] break end
    end
    lines[#lines + 1] = string.format(
        "ground: on=%s icon=%s timer=%s counter=%s edge=%s plates=%s anchor=%s others=%s enemies=%s autoRec=%s radCheck=%s",
        tostring(g.enabled), tostring(g.centerIcon), tostring(g.timer),
        tostring(g.counter), edgeName, tostring(g.autoPlates), tostring(g.navAnchor),
        tostring(g.others), tostring(g.enemies), tostring(ns.Dev and g.autoRecord or false), tostring(g.radiusCheck))
    lines[#lines + 1] = string.format(
        "radar: on=%s onlyTotem=%s lock=%s rotate=%s group=%s legend=%s | advisor: on=%s sound=%s | filter: on=%s lvl=%s",
        tostring(db.enabled), tostring(db.onlyWithTotem), tostring(db.locked), tostring(db.rotate),
        tostring(db.group), tostring(db.legend), tostring(adv.enabled), tostring(adv.sound),
        tostring(ns.Cinema and ns.Cinema.active or false),
        tostring(ns.Cinema and ns.Cinema.Level and ns.Cinema.Level() or "-"))

    local activeCount = 0
    for _ in pairs(ns.Tracker and ns.Tracker.active or {}) do activeCount = activeCount + 1 end
    local G = ns.Ground or {}
    lines[#lines + 1] = string.format("state: mode=%s solver=%s paused=%s nav=%s totems=%d minimap=%s",
        tostring(G._mode or "-"), tostring(G._solver or "-"), tostring(G._paused or false),
        tostring(ns.Nav and ns.Nav.Reason and ns.Nav.Reason() or "-"),
        activeCount, tostring(ns.MinimapButton and ns.MinimapButton.mode or "-"))
    if ns.Camera and ns.Camera.WordReport then
        lines[#lines + 1] = "picture: " .. sanitizeDiag(ns.Camera.WordReport()) .. (G._lateOff and " off=error" or "")
    end

    if GetCVar and G.CVARS then
        local function cvar(k)
            local ok, v = pcall(GetCVar, k)
            return ok and not ns.Tracker.IsSecret(v) and tostring(v) or "?"
        end
        local cv = {}
        for k in pairs(G.CVARS) do cv[#cv + 1] = k .. "=" .. cvar(k) end
        cv[#cv + 1] = "cameraFov=" .. cvar("cameraFov")
        cv[#cv + 1] = "showInGameNavigation=" .. cvar("showInGameNavigation")
        table.sort(cv)
        lines[#lines + 1] = "cvars: " .. table.concat(cv, ", ")
    end

    local log = ns.log or {}
    lines[#lines + 1] = string.format("errors (%d):", #log)
    if #log == 0 then
        lines[#lines + 1] = "  (none)"
    else
        for i = math.max(1, #log - 9), #log do
            lines[#lines + 1] = "  " .. sanitizeDiag(log[i])
        end
    end

    local stacks = ns.lastStacks or {}
    if #stacks > 0 then
        lines[#lines + 1] = string.format("recent stacks (%d):", #stacks)
        for i = math.max(1, #stacks - 2), #stacks do
            local s = stacks[i]
            lines[#lines + 1] = string.format("  [%s v%s %s] %s",
                tostring(s.time or ""), tostring(s.version or ns.version or "?"),
                tostring(s.where or "?"), sanitizeDiag(s.err):gsub("\r?\n", " | "))
        end
    end
    return table.concat(lines, "\n")
end

-- Slash commands: /aoe <command>
local COMMANDS = {
    config = function(tab)
        if tab and tab ~= "" then ns.Config.Open(tab:lower()) else ns.Config.Toggle() end
    end,
    diag = function() ns.Config.OpenDiagnostic() end,
    align = function(arg) ns.InstanceGuide.Align(arg == "2") end,
    anchor = ns.InstanceGuide.Anchor,
    ground = function() ns.ToggleGround() end,
    radar = function() ns.ToggleRadar() end,
    lock = function()
        ns.db.locked = true
        ns.Radar.ApplyConfig()
        ns.Notify(L.LOCKED)
    end,
    unlock = function()
        ns.db.locked = false
        ns.Radar.ApplyConfig()
        ns.Notify(L.UNLOCKED)
    end,
    clear = function()
        ns.InstanceGuide.Cancel()
        ns.Tracker.Clear()
        ns.Radar.UpdateVisibility()
        ns.Notify(L.CLEARED)
    end,
    export = function() ns.Config.Open("profile") end,
    import = function() ns.Config.Open("profile") end,
    reset = function()
        if not ns.AskRestore() then ns.Notify(string.format(L.RESET_CONFIRM, ns.RESTORE_WAIT)) end
    end,
}

-- what only a test build or the developer's own copy has (tools/package.py)
for _, extra in ipairs({ ns.TestBuild or {}, ns.Dev or {} }) do
    for key, fn in pairs(extra.commands or {}) do COMMANDS[key] = fn end
end
ns.InitHelp(COMMANDS)

local function command(msg)
    msg = (msg or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local cmd, rest = msg:match("^(%S*)%s*(.-)$")
    cmd = (cmd or ""):lower()
    local fn = COMMANDS[cmd]
    if fn then
        fn(rest or "")
    else
        for _, line in ipairs(L.HELP) do print(line) end
    end
end
ns.Commands = COMMANDS

SLASH_AOEKING1 = "/aoe"
SLASH_AOEKING2 = "/aoeking"
SlashCmdList.AOEKING = function(msg) ns.Safe("command", command, msg) end

-- Key bindings (Bindings.xml)
BINDING_HEADER_AOEKING = "AoE King"
updateBindings()

function AoEKing_Binding(action)
    ns.Safe("binding", function()
        local fn = COMMANDS[action]
        if fn then fn("") end
    end)
end

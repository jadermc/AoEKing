-- AoE King: tracks where each totem was placed.
--
-- How it works on Forever (Midnight API, with secret values):
--  * The player's own UNIT_SPELLCAST_SUCCEEDED stays readable in combat:
--    when a totem is cast we store the player's position and facing; the totem spawns
--    ~3 yd away at a fixed angle per element. PLAYER_TOTEM_UPDATE tells when a slot changes. In combat GetTotemInfo is secret,
--    but GetTotemDuration(slot) returns nil (not secret) when the slot is empty:
--    that is what removes the totem.
--  * UnitPosition works in the open world (in combat too) and returns nil
--    in dungeons, raids, battlegrounds and arenas.
local _, ns = ...
local T = {}
ns.Tracker = T

T.active = {}      -- [element] = record
T.test = false
T.spellMap = {}  -- [spellID] = element (totems the player knows)

local pending     -- last totem cast whose element is unknown
local WINDOW = 1.5 -- seconds to match a cast with its slot event
-- Totemic Call (new in Forever, level 22) brings the totems that are up to the player. Known by its number, so it
-- works in every language. It is not a totem, although the English name looks like one.
T.CALLS = { [437009] = true }
local replaced = {} -- [element] = { reg, t }: what a slot event took off the list with no totem cast of ours

local function isSecret(v)
    return issecretvalue ~= nil and issecretvalue(v) == true
end
T.IsSecret = isSecret

local function now() return GetTime() end

-- UnitPosition is rounded to 0.1 yd on Forever. While you walk, that alone shook a circle by 5 to 10 px.
-- Your position on the map is not rounded, so it is turned into the same world axes and used while it
-- agrees with UnitPosition. Where it does not (or the map has none), the rounded one is used as before.
local fine = { maps = {}, off = false }
T.fine = fine
local FINE_TOL = 0.12 -- yd: the rounding and a little more
local FINE_MISSES = 10

local function number(v) return v ~= nil and not isSecret(v) and type(v) == "number" and v == v end

-- World position (north, west) of a map's top left corner, when the game tells it.
local function mapCorner(ui, mw, mh)
    if not (C_Map.GetWorldPosFromMapPos and CreateVector2D) then return nil end
    local ok, n, w = pcall(function()
        local _, a = C_Map.GetWorldPosFromMapPos(ui, CreateVector2D(0, 0))
        local _, b = C_Map.GetWorldPosFromMapPos(ui, CreateVector2D(0.5, 0.5))
        -- half a map apart, or this map is not a plain rectangle
        if math.abs((a.x - b.x) * 2 - mh) > 0.001 * mh or math.abs((a.y - b.y) * 2 - mw) > 0.001 * mw then return nil end
        return a.x, a.y
    end)
    if ok and number(n) and number(w) then return n, w end
    return nil
end

local function finePosition(un, uw, instance)
    if fine.off or not (C_Map and C_Map.GetBestMapForUnit and C_Map.GetPlayerMapPosition and C_Map.GetMapWorldSize) then return nil end
    local ui = C_Map.GetBestMapForUnit("player")
    if not number(ui) then return nil end
    local m = fine.maps[ui]
    if m and m.bad then return nil end
    local pos = C_Map.GetPlayerMapPosition(ui, "player")
    local x, y = pos and pos.x, pos and pos.y
    if not number(x) or not number(y) or (x == 0 and y == 0) then return nil end
    if not m or m.instance ~= instance then
        local mw, mh = C_Map.GetMapWorldSize(ui)
        if not number(mw) or not number(mh) or mw <= 0 or mh <= 0 then return nil end
        m = { width = mw, height = mh, instance = instance, miss = 0 }
        m.n, m.w = mapCorner(ui, mw, mh)
        m.given = m.n ~= nil
        fine.maps[ui] = m
    end
    -- no corner from the game: this first position sets it. It can be 0.05 yd off, always by the same amount,
    -- and totems, marker and player all share it.
    if not m.n then m.n, m.w = un + y * m.height, uw + x * m.width end
    local n, w = m.n - y * m.height, m.w - x * m.width
    -- walking, one of the two may be a frame older than the other
    local step = fine.un and math.abs(un - fine.un) + math.abs(uw - fine.uw) or 0
    if math.abs(n - un) > FINE_TOL + 1.5 * step or math.abs(w - uw) > FINE_TOL + 1.5 * step then
        m.miss = m.miss + 1
        if m.given and step == 0 then
            m.given, m.n, m.w = false, nil, nil -- the game's corner does not fit here: measure it instead
        elseif m.miss > FINE_MISSES then
            m.bad = true
        end
        return nil
    end
    m.miss = math.max(0, m.miss - 0.02)
    return n, w
end

-- North, west and the world map id. Everything (totems, marker, player) must use this one position.
function T.PlayerPosition()
    if not UnitPosition or (IsInInstance and IsInInstance()) then return nil end
    local un, uw, _, map = UnitPosition("player")
    if un == nil or uw == nil or isSecret(un) or isSecret(uw) or isSecret(map) then return nil end
    local t = GetTime()
    if fine.t ~= t or fine.un ~= un or fine.uw ~= uw or fine.map ~= map then
        local n, w = finePosition(un, uw, map)
        fine.used = n ~= nil
        fine.n, fine.w = n or un, w or uw
        fine.t, fine.un, fine.uw, fine.map = t, un, uw, map
    end
    return fine.n, fine.w, map
end

function T.Facing()
    if not GetPlayerFacing then return nil end
    local d = GetPlayerFacing()
    if d == nil or isSecret(d) then return nil end
    return d
end

local function spellName(id)
    if C_Spell and C_Spell.GetSpellName then
        local n = C_Spell.GetSpellName(id)
        if n and not isSecret(n) then return n end
    end
    return nil
end

local function spellIcon(id)
    if C_Spell and C_Spell.GetSpellTexture then
        local i = C_Spell.GetSpellTexture(id)
        if i and not isSecret(i) then return i end
    end
    return 134400 -- question mark icon
end

-- Builds the list of totems the player knows (more reliable out of combat).
function T.BuildSpellMap()
    local map = {}
    for id, d in pairs(ns.TOTEMS) do map[id] = d.element end
    if GetMultiCastTotemSpells then
        for slot = 1, 4 do
            local ok, a, b, c, d, e, f, g, h = pcall(GetMultiCastTotemSpells, slot)
            if ok then
                local list = type(a) == "table" and a or { a, b, c, d, e, f, g, h }
                for _, id in pairs(list) do
                    if type(id) == "number" and not isSecret(id) then map[id] = slot end
                end
            end
        end
    end
    T.spellMap = map
end

-- List for the Totems tab: totems from the spellbook (via GetMultiCastTotemSpells).
function T.KnownTotems()
    local seen, list = {}, {}
    if GetMultiCastTotemSpells then
        for slot = 1, 4 do
            local ok, a, b, c, d, e, f, g, h = pcall(GetMultiCastTotemSpells, slot)
            if ok then
                local ids = type(a) == "table" and a or { a, b, c, d, e, f, g, h }
                for _, id in pairs(ids) do
                    if type(id) == "number" and not isSecret(id) then
                        local info = T.Info(id)
                        if info and not seen[info.key] then
                            seen[info.key] = true
                            list[#list + 1] = info
                        end
                    end
                end
            end
        end
    end
    table.sort(list, function(x, y)
        if x.element ~= y.element then return (x.element or 9) < (y.element or 9) end
        return (x.name or "") < (y.name or "")
    end)
    return list
end

-- 0.4.30 (2026-12-14): the addon reads each totem's area from the spell's own text, the one the game
-- shows in the tooltip ("...within 30 yards..."): no size set by hand any more. Forever changed totems, and a
-- talent that widens them shows in that text. Cached per spell; cleared when your spells change.
T.spellRadius = {}
function T.TextRadius(id)
    local c = T.spellRadius[id]
    if c ~= nil then return c or nil end
    if not (C_Spell and C_Spell.GetSpellDescription) then return nil end
    local ok, txt = pcall(C_Spell.GetSpellDescription, id)
    if not ok or type(txt) ~= "string" or isSecret(txt) or txt == "" then
        -- not loaded yet: the game sends SPELL_DATA_LOAD_RESULT when it is (Core.lua)
        if C_Spell.RequestLoadSpellData then pcall(C_Spell.RequestLoadSpellData, id) end
        return nil
    end
    local r = ns.Geo.RadiusFromText(txt, id)
    T.spellRadius[id] = r or false
    return r
end
-- Generic Spell-ID dynamic radius resolver for all classes and skills.
T.SpellRadius = T.TextRadius
function T.ForgetTextRadii()
    T.spellRadius = {}
    T.RefreshRadii()
end

-- Default radius: the spell's text, then what RadiusCheck measured, then the Classic table.
function T.DefaultRadius(id)
    local d = ns.TOTEMS[id]
    if d and d.radius == 0 then return 0 end -- Grounding, Sentry: no area
    local r = T.TextRadius(id)
    if r then return r end
    local learned = d and ns.db and ns.db.learnedRadii and ns.db.learnedRadii[d.key]
    if learned then return learned end
    if d then return d.radius end
    return ns.DEFAULT_RADIUS
end

-- Totem information from its spell ID.
function T.Info(id, forcedElement)
    if type(id) ~= "number" then return nil end
    local d = ns.TOTEMS[id]
    local name = spellName(id) or ("Totem " .. id)
    local key = d and d.key or name
    local radius = ns.Dev and ns.db and ns.db.radii[key]
    if radius == nil then radius = T.DefaultRadius(id) end
    return {
        id = id,
        key = key,
        name = name,
        icon = spellIcon(id),
        element = forcedElement or (d and d.element) or T.spellMap[id],
        radius = radius,
        defaultRadius = T.DefaultRadius(id),
    }
end

-- Keep reg.name in the client language for aura and nameplate matching.
function T.DisplayName(reg)
    return ns.L.TOTEM_NAMES[reg.key] or reg.name or ns.L.ELEMENT[reg.element] or "?"
end

-- Color of a totem: its own (Totems tab) or its element's.
function T.ColorOf(key, element)
    local db = ns.db
    local own = ns.Dev and db and db.totemColors and key and db.totemColors[key]
    if own then return own end
    return (db and db.colors[element]) or { 1, 1, 1, 1 }
end

function T.IsTotem(id)
    if type(id) ~= "number" or isSecret(id) or T.CALLS[id] then return false end
    if T.spellMap[id] or ns.TOTEMS[id] then return true end
    local name = spellName(id)
    return name ~= nil and (name:find("[Tt]otem") ~= nil or name:find("[Tt]\195\179tem") ~= nil
        or name:find("\208\162\208\190\209\130\208\181\208\188", 1, true) ~= nil
        or name:find("\209\130\208\190\209\130\208\181\208\188", 1, true) ~= nil)
end

-- Stores the element's totem at the given world position.
function T.Register(element, id, n, w, map)
    if not element then return nil end
    local info = id and T.Info(id, element) or nil
    local reg = {
        id = element,
        element = element,
        spell = id,
        key = info and info.key or ("element" .. element),
        name = info and info.name or (ns.L.ELEMENT[element] or "?"),
        icon = info and info.icon or 136232,
        radius = info and info.radius or ns.DEFAULT_RADIUS,
        n = n, w = w, map = map,
        created = now(),
    }
    local d = id and ns.TOTEMS[id]
    if d and d.dur then reg.expires = reg.created + d.dur end
    local old = T.active[element]
    if old and old.guid and ns.Ground and ns.Ground._bound then ns.Ground._bound[old.guid] = nil end
    T.active[element] = reg
    T.ReadTimer(reg)
    if ns.Ground and ns.Ground.OnTotemRegistered then ns.Ground.OnTotemRegistered(element) end
    if ns.Nav then ns.Nav.NewTotem() end
    if ns.Recorder then ns.Recorder.Event("cast", element, id, n, w, T.Facing()) end
    return reg
end

-- Out of combat the game gives the totem's start and duration: exact timer.
function T.ReadTimer(reg)
    if InCombatLockdown() or not GetTotemInfo or reg.test then return end
    local _, name, start, duration = GetTotemInfo(reg.element)
    if isSecret(start) or isSecret(duration) or isSecret(name) then return end
    if type(start) == "number" and type(duration) == "number" and duration > 0 then
        reg.expires = start + duration
    end
end

-- Totem names in the game's language -> data (for other players' totem nameplates).
local byName
function T.TotemByName(name)
    if type(name) ~= "string" or isSecret(name) then return nil end
    if not byName then
        byName = {}
        for key, d in pairs(ns.TOTEMS_BY_KEY) do
            for _, id in ipairs(d.ids) do
                local n = spellName(id)
                if n then
                    byName[n:lower()] = { key = key, element = d.element, radius = d.radius, id = id, icon = spellIcon(id) }
                end
            end
        end
    end
    local base = name:gsub("%s+[IVX]+$", ""):lower()
    local info = byName[base]
    if info then
        local r = ns.Dev and ns.db and ns.db.radii[info.key]
        return { key = info.key, element = info.element, id = info.id, icon = info.icon, radius = r or T.DefaultRadius(info.id) }
    end
    return nil
end
function T.ResetNames() byName = nil end

-- Event: the player cast a spell.
-- Where a totem of this element spawns: about 3 yd from the caster, at a fixed angle from the
-- caster's facing (Fire front-left, Earth front-right, Water back-right, Air back-left).
function T.SpawnPoint(element, n, w, facing)
    local g = ns.db and ns.db.ground
    if not (n and facing and element and ns.SPAWN_ANGLE[element]) or (g and not g.spawnOffset) then
        return n, w
    end
    local d = g and g.spawnDistance or 3
    local a = facing + ns.SPAWN_ANGLE[element]
    return n + d * math.cos(a), w + d * math.sin(a)
end

-- Totemic Call: the same totems (size, timer, identity) stand around the player now, each at its element's angle.
-- The slot events may come before or after the cast. When they came first they registered "new" totems, in combat
-- with neither name nor size: the ones they replaced are taken back.
local function onCall()
    local n, w, map = T.PlayerPosition()
    local facing, t = T.Facing(), now()
    local ground = ns.Ground
    for element = 1, 4 do
        local reg, was = T.active[element], replaced[element]
        replaced[element] = nil
        if was and t - was.t <= WINDOW and not (was.reg.expires and was.reg.expires <= t)
            and (not reg or (reg.guess and (not reg.spell or reg.spell == was.reg.spell))) then
            was.reg.guid = reg and reg.guid or was.reg.guid
            reg = was.reg
            T.active[element] = reg
            if reg.guid and ground and ground._bound then ground._bound[reg.guid] = element end
        end
        if reg and not reg.test then
            local from = reg.n and n and math.sqrt((reg.n - n) ^ 2 + (reg.w - w) ^ 2) or nil
            reg.n, reg.w = T.SpawnPoint(element, n, w, facing)
            reg.map, reg.moved = map, t
            T.ReadTimer(reg)
            if ns.Recorder then ns.Recorder.Event("call", element, reg.name, reg.n, reg.w, from) end
        end
    end
    pending = nil
    if next(T.active) and ns.Nav then ns.Nav.NewTotem() end
end

-- Seconds since this totem was placed, by its cast or by Totemic Call.
local function age(reg) return now() - math.max(reg.created, reg.moved or reg.created) end

function T.OnCast(unit, _, id)
    if unit ~= "player" or isSecret(id) then return end
    if T.CALLS[id] then return onCall() end
    if not T.IsTotem(id) then return end
    local n, w, map = T.PlayerPosition()
    local facing = T.Facing()
    local element = T.spellMap[id] or (ns.TOTEMS[id] and ns.TOTEMS[id].element)
    if element then
        local sn, sw = T.SpawnPoint(element, n, w, facing)
        T.Register(element, id, sn, sw, map)
        pending = nil
    else
        pending = { id = id, n = n, w = w, map = map, facing = facing, t = now() }
    end
end

-- Is the slot empty? true / false / nil (cannot tell right now)
function T.IsSlotEmpty(slot)
    if not InCombatLockdown() and GetTotemInfo then
        local _, name, _, duration = GetTotemInfo(slot)
        if not isSecret(duration) and not isSecret(name) then
            return (duration or 0) == 0 or name == nil or name == ""
        end
    end
    if GetTotemDuration then
        local ok, obj = pcall(GetTotemDuration, slot)
        if ok then return obj == nil end
    end
    return nil
end

-- Event: a totem slot changed.
function T.OnSlotChanged(slot)
    if type(slot) == "number" and not isSecret(slot) and slot >= 1 and slot <= 4 then
        local empty = T.IsSlotEmpty(slot)
        if empty == false then
            local reg = T.active[slot]
            local recent = reg and not reg.test and age(reg) <= WINDOW
            if recent then T.ReadTimer(reg) end
            if not recent then
                -- new totem with no matching cast (e.g. Call of the Elements)
                local id
                if pending and (now() - pending.t) <= WINDOW then
                    id = pending.id
                    local sn, sw = T.SpawnPoint(slot, pending.n, pending.w, pending.facing)
                    T.Register(slot, id, sn, sw, pending.map)
                    pending = nil
                else
                    if not InCombatLockdown() and GetTotemInfo then
                        local _, _, _, _, _, _, spell = GetTotemInfo(slot)
                        if type(spell) == "number" and not isSecret(spell) then id = spell end
                    end
                    local n, w, map = T.PlayerPosition()
                    local sn, sw = T.SpawnPoint(slot, n, w, T.Facing())
                    if reg and not reg.test then replaced[slot] = { reg = reg, t = now() } end
                    T.Register(slot, id, sn, sw, map).guess = true
                end
            end
        end
    end
    T.Sweep()
end

-- 0.4.28: a /reload (or a disconnect) wiped T.active, so totems already standing had no area until they
-- were cast again (the live client: nothing drawn after every reload). Where a totem stands is known only from
-- the cast, so it is kept in the saved variables when the interface unloads and taken back on login, if the
-- same totem is still up (same slot, same start time).
function T.SaveForReload()
    if not ns.db then return end
    local kept = {}
    for element, reg in pairs(T.active) do
        if not reg.test and reg.n and reg.w then
            local start
            if not InCombatLockdown() and GetTotemInfo then
                local _, _, st = GetTotemInfo(element)
                if type(st) == "number" and not isSecret(st) then start = st end
            end
            kept[element] = { spell = reg.spell, n = reg.n, w = reg.w, map = reg.map, created = reg.created, moved = reg.moved,
                expires = reg.expires, start = start }
        end
    end
    ns.db.keptTotems = next(kept) and kept or nil
end

function T.RestoreAfterReload()
    local kept = ns.db and ns.db.keptTotems
    if not kept then return 0 end
    ns.db.keptTotems = nil
    local n = 0
    for element, k in pairs(kept) do
        element = tonumber(element)
        local alive = k.expires == nil or k.expires > now()
        local same = true
        if alive and element and not InCombatLockdown() and GetTotemInfo then
            local _, name, st, dur = GetTotemInfo(element)
            if not (isSecret(name) or isSecret(st) or isSecret(dur)) then
                same = (dur or 0) > 0 and name ~= nil and name ~= ""
                    and (k.start == nil or (type(st) == "number" and math.abs(st - k.start) < 0.05))
            end
        end
        if alive and same and element and not T.active[element] then
            local reg = T.Register(element, k.spell, k.n, k.w, k.map)
            if reg then
                reg.created = k.created or reg.created
                reg.moved = k.moved
                if k.expires and not reg.expires then reg.expires = k.expires end
                n = n + 1
            end
        end
    end
    return n
end

-- Removes the slots that became empty.
function T.Sweep()
    for element, reg in pairs(T.active) do
        if not reg.test then
            local empty = T.IsSlotEmpty(element)
            -- 1 s tolerance: the cast may arrive before the slot is filled
            if empty == true and age(reg) > 1.0 then
                replaced[element] = { reg = reg, t = now() }
                T.active[element] = nil
            end
        end
    end
end

-- Recomputes the radius of active totems after the player changes a size.
function T.RefreshRadii()
    for _, reg in pairs(T.active) do
        if reg.spell then
            local info = T.Info(reg.spell, reg.element)
            if info then reg.radius = info.radius end
        elseif ns.Dev and ns.db.radii[reg.key] then
            reg.radius = ns.db.radii[reg.key]
        end
    end
end

-- After a map change the old positions are no longer valid.
function T.OnMapChanged()
    local _, _, map = T.PlayerPosition()
    for element, reg in pairs(T.active) do
        if reg.test or (reg.map and map and reg.map ~= map) then
            if reg.test then T.test = false end
            T.active[element] = nil
        end
    end
end

function T.Clear()
    for k in pairs(T.active) do T.active[k] = nil end
    for k in pairs(replaced) do replaced[k] = nil end
    T.test = false
    pending = nil
end

-- Test mode: one totem of each element around the player.
local TEST_TOTEMS = {
    { element = 1, id = 8190,  dist = 9,  ang = 0.6 },   -- Magma
    { element = 2, id = 8075,  dist = 14, ang = -1.2 },  -- Strength of Earth
    { element = 3, id = 5394,  dist = 6,  ang = 2.4 },   -- Healing Stream
    { element = 4, id = 8512,  dist = 18, ang = 3.6 },   -- Windfury
}

function T.ToggleTest()
    if T.test then
        for e, reg in pairs(T.active) do if reg.test then T.active[e] = nil end end
        T.test = false
        return true, false
    end
    local n, w, map = T.PlayerPosition()
    if not n then return false end
    local dir = T.Facing() or 0
    for _, t in ipairs(TEST_TOTEMS) do
        local tn, tw = ns.Geo.Ahead(n, w, dir, t.dist, t.ang)
        local reg = T.Register(t.element, t.id, tn, tw, map)
        reg.test = true
        reg.expires = now() + 90
    end
    T.test = true
    return true, true
end

-- Ordered list for drawing.
function T.List()
    local list = {}
    for e = 1, 4 do
        if T.active[e] then list[#list + 1] = T.active[e] end
    end
    return list
end

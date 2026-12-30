-- AoE King: tracks where each totem was placed.
--
-- How it works on Forever (Midnight API, with secret values):
--  * The player's own UNIT_SPELLCAST_SUCCEEDED stays readable in combat:
--    when a totem is cast we store where the player stood when the server took the cast (T.CastPosition), and the
--    facing; the totem spawns ~3 yd away at a fixed angle per element. PLAYER_TOTEM_UPDATE tells when a slot changes. In combat GetTotemInfo is secret,
--    but GetTotemDuration(slot) returns nil (not secret) when the slot is empty:
--    that is what removes the totem.
--  * In instances we normally have no position. A manual beta recording can check the player's own
--    position in a dungeon. Never infer hidden coordinates or carry a world position into a dungeon.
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

local function number(v) return not isSecret(v) and type(v) == "number" and v == v and math.abs(v) < math.huge end
T.IsNumber = number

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

local function dungeonPosition(probe)
    local t = GetTime()
    if fine.probe == probe and fine.at == t then return fine.dn, fine.dw, fine.dm end
    fine.probe, fine.at, fine.dn, fine.dw, fine.dm = probe, t, nil, nil, nil
    probe.checks = probe.checks + 1
    local ok, n, w, _, map = pcall(UnitPosition, "player")
    local facing = T.Facing()
    local why
    if not ok then why = "unavailable"
    elseif isSecret(n) or isSecret(w) or isSecret(map) then why = "hidden"
    elseif not (number(n) and number(w) and number(map)) or (n == 0 and w == 0) then why = "noPosition"
    elseif not facing then why = "noFacing"
    else why = "readable" end
    probe[why] = (probe[why] or 0) + 1
    if why ~= probe.last then
        probe.last = why
        ns.Recorder.Event("dungeon", why)
    end
    if why ~= "readable" then T.ForgetTrail() return nil end
    fine.dn, fine.dw, fine.dm, fine.used = n, w, map, false
    T.Remember(t, n, w, map)
    return n, w, map
end

-- North, west and the world map id. Everything (totems, marker, player) must use this one position.
function T.PlayerPosition()
    if IsInInstance then
        local inside, kind = IsInInstance()
        if inside then
            local probe = kind == "party" and ns.Recorder and ns.Recorder.Dungeon()
            if probe then return dungeonPosition(probe) end
            return nil
        end
    end
    if not UnitPosition then return nil end
    local ok, un, uw, _, map = pcall(UnitPosition, "player")
    if not ok or not number(un) or not number(uw) or not number(map) then return nil end
    local t = GetTime()
    if fine.t ~= t or fine.un ~= un or fine.uw ~= uw or fine.map ~= map then
        local n, w = finePosition(un, uw, map)
        fine.used = n ~= nil
        fine.n, fine.w = n or un, w or uw
        fine.t, fine.un, fine.uw, fine.map = t, un, uw, map
        T.Remember(t, fine.n, fine.w, map)
    end
    return fine.n, fine.w, map
end

function T.Facing()
    if not GetPlayerFacing then return nil end
    local ok, d = pcall(GetPlayerFacing)
    if not ok or not number(d) then return nil end
    return d
end

-- ===== Where the player was a moment ago =====
-- The game says "cast" (UNIT_SPELLCAST_SUCCEEDED) only after the server answered. The totem stands where the server
-- had the player when it took the cast, and that is older still: it only knows the positions the game sends it (see
-- "What the server was told"). Cast on the run, a circle put at the position of that event was 3 to 4 yd ahead of
-- the totem (measured on 24 and 28 December by where the Strength bonus came and went). Standing: no difference.
T.STALE = 0.2       -- s: how old the server's position is, more or less, when what it was told is unknown
T.WAIT_OVER = 0.15  -- s the answer to a cast may take beyond the game's own latency (0.07 on 25 casts on video)
T.WAIT_MAX = 0.5    -- s the answer may take when the latency is unknown (0.30 to 0.47 on those casts)
T.CAST_BACK = 0.6   -- s before the "cast" event, when the moment it left is unknown
local STILL = 0.03     -- s without moving: the player stands
local TRAIL = 90       -- positions kept, one every 0.02 s or a little more: 1.8 s at least
local TRAIL_STEP = 0.02
local TRAIL_GAP = 0.35 -- s with no position: what came before says nothing about now
local TRAIL_JUMP = 80  -- yd/s: a portal, not a run
local trail, head, count = {}, 0, 0

-- ===== What the server was told =====
-- The game sends the player's position when a movement key changes, at a jump and at a landing, when the facing has
-- turned enough, at a stop and, while moving, every half second counted from the last of those. Between two of them
-- the server keeps the last one: a totem cast there stands where you were then. The same moments are seen here from
-- the positions of every frame. (Rules measured by others on the packets of the 1.14 game; the half second fits the
-- casts recorded here on 24 and 28 December.)
T.BEAT = 0.5            -- s between two positions sent while nothing changes
T.TRUST = 0.75          -- how much of the place is taken from these rules; the rest from the middle of a beat, right
                        -- on average whatever the rules are. Three casts on video and two recorded fit, but do not
                        -- prove them. If they hold this costs 0.4 yd at most at a run (0.9 on a fast mount).
local TURN = 0.1        -- rad turned since the last one: another is sent...
local TURN_GAP = 0.125  -- s ...but not sooner than this
local KEY = 0.35        -- rad between the course and the facing: another movement key (they are 45 degrees apart)
local told = {}         -- t, n, w, facing: the last one sent (t nil: not known yet); why, for the test recording
                        -- lt, ln, lw: the same if each beat waits half a second from the picture that sent the last one
local seen = {}         -- the frame before: t, n, w, facing, falling; moving, moved (when), due, late (the next beats);
                        -- rt, rn, rw, rf: where the course is measured from; course;
                        -- same: pictures in a row at one place; first, firstT: the first facing seen after a portal

local function angle(a) return (a + math.pi) % (2 * math.pi) - math.pi end

local function tell(why, t, n, w, facing)
    told.why, told.t, told.n, told.w, told.facing = why, t, n, w, facing
    told.lt, told.ln, told.lw = t, n, w
    seen.due, seen.late = t + T.BEAT, t + T.BEAT
end

-- The beats keep time, or slip by a part of a picture each: not known, and after a long straight run the two are far
-- apart. The middle is never more than half of that off. Also since when the server had it.
local function toldNow()
    return (told.n + told.ln) / 2, (told.w + told.lw) / 2, (told.t + told.lt) / 2, told.why, math.max(told.t, told.lt)
end

local function listen(t, n, w)
    local s, facing = seen, T.Facing()
    local falling = IsFalling and IsFalling()
    falling = not isSecret(falling) and falling and true or false
    if not s.t then -- the first position, or the first after a portal: running already, the beat is not known
        s.moving, s.moved, s.course, s.due, s.late, s.rt = nil, t, nil, nil, nil, nil
        s.same, s.first, s.firstT = 0, facing, t
        told.t = nil
    elseif t > s.t then
        s.same = (n ~= s.n or w ~= s.w) and 0 or s.same + 1
        if n ~= s.n or w ~= s.w then
            if s.moving == false then tell("start", s.t, s.n, s.w, s.facing) end
            if not s.moving then s.rt, s.rn, s.rw, s.rf, s.course = s.t, s.n, s.w, s.facing, nil end
            s.moving, s.moved = true, t
        elseif s.moving ~= false and s.same >= 2 and t - s.moved >= STILL then -- one slow picture is not a stop
            s.moving = false
            tell("stop", s.moved, n, w, facing)
        end
        if s.moving and t - s.rt >= TRAIL_STEP then
            if facing and s.rf and (n ~= s.rn or w ~= s.rw) then
                local course = angle(math.atan2(w - s.rw, n - s.rn) - s.rf)
                if not s.course then
                    s.course = course
                elseif math.abs(angle(course - s.course)) > KEY then
                    s.course = course
                    tell("key", s.rt, s.rn, s.rw, s.rf)
                end
            end
            s.rt, s.rn, s.rw, s.rf = t, n, w, facing
        end
        if falling ~= s.falling then
            tell("jump", t, n, w, facing)
        elseif facing and (told.t and told.facing or s.first)
            and t - (told.t and math.max(told.t, told.lt) or s.firstT) >= TURN_GAP
            and math.abs(angle(facing - (told.t and told.facing or s.first))) >= TURN then
            tell("turn", t, n, w, facing)
        elseif s.moving and s.due and t - s.due >= T.BEAT then -- no picture for that long
            tell("beat", t, n, w, facing)
        elseif s.moving and s.due then
            if t >= s.due then
                told.why, told.t, told.n, told.w, told.facing = "beat", t, n, w, facing
                s.due = s.due + T.BEAT
            end
            if t >= s.late then
                told.why, told.lt, told.ln, told.lw, told.facing = "beat", t, n, w, facing
                s.late = t + T.BEAT
            end
        end
    end
    if t == s.t and s.moving and (n ~= s.n or w ~= s.w) then s.same, s.moved = 0, t end
    s.t, s.n, s.w, s.facing, s.falling = t, n, w, facing, falling
end

-- The last position the server had been told at the time t, when that was, and why. nil: not known.
local function toldAt(t)
    if not told.t then return nil end
    if math.max(told.t, told.lt) <= t then return toldNow() end
    for i = 0, count - 1 do
        local p = trail[(head - 1 - i) % TRAIL + 1]
        if not p.told then return nil end
        if p.since <= t then return p.toldN, p.toldW, p.told, p.why end
    end
end

function T.ForgetTrail() count, seen.t, told.t = 0, nil, nil end

function T.Remember(t, n, w, map)
    local p = count > 0 and trail[head]
    if p then
        local dt = t - p.t
        if dt < 0 or dt > TRAIL_GAP or p.map ~= map
            or (n - p.n) ^ 2 + (w - p.w) ^ 2 > (TRAIL_JUMP * math.max(dt, TRAIL_STEP)) ^ 2 then
            T.ForgetTrail()
        end
    end
    listen(t, n, w)
    if count > 0 and t - p.t < TRAIL_STEP then return end
    head = head % TRAIL + 1
    count = math.min(count + 1, TRAIL)
    p = trail[head]
    if not p then p = {} trail[head] = p end -- used again and again: nothing is created while you play
    p.t, p.n, p.w, p.map, p.facing = t, n, w, map, seen.facing
    p.told = nil
    if told.t then p.toldN, p.toldW, p.told, p.why, p.since = toldNow() end
end

-- The i-th position kept, 1 the newest (for the recording).
function T.Kept(i) return i <= count and trail[(head - i) % TRAIL + 1] or nil end

-- Position and facing at the time t, and the time they are from (later than t when nothing that old is known).
function T.PositionAt(t)
    local n, w, map = T.PlayerPosition()
    if not n then return nil end
    local present = now()
    local bt, bn, bw, bf = present, n, w, T.Facing()
    for i = t < present and 0 or count, count - 1 do
        local p = trail[(head - 1 - i) % TRAIL + 1]
        if p.t <= t then
            local k = bt > p.t and (t - p.t) / (bt - p.t) or 1
            -- facings do not mix well across north: the nearer one
            return p.n + (bn - p.n) * k, p.w + (bw - p.w) * k, map, k < 0.5 and p.facing or bf, t
        end
        if p.t < present then bt, bn, bw, bf = p.t, p.n, p.w, p.facing end
    end
    return bn, bw, map, bf, bt
end

-- The cast left this computer (UNIT_SPELLCAST_SENT). The last ones: a key pressed again sends another.
local SENT = 4
local sentList, sentHead = {}, 0
local UNSURE = 0.08     -- s, either way: when a cast was taken, if not at the key
local usual             -- s the server's answers have been taking (the casts it took at once)
-- Where you are now and what the server was told of it: kept in m, for a cast that leaves now.
function T.Mark(m, id)
    m.id, m.t = id, now()
    m.n, m.w, m.map = T.PlayerPosition()
    m.facing = T.Facing()
    m.toldN, m.toldW, m.told, m.why = toldAt(m.t)
    m.still = seen.moving == false
end

function T.OnSent(unit, _, cast, id)
    if isSecret(unit) or unit ~= "player" or isSecret(id) or type(id) ~= "number" then return end
    if not (T.CALLS[id] or T.IsTotem(id) or ns.AREAS[id]) then return end
    sentHead = sentHead % SENT + 1
    local sent = sentList[sentHead] or {}
    sentList[sentHead] = sent
    sent.cast = not isSecret(cast) and cast or nil
    T.Mark(sent, id)
end

local function sentOf(cast, id, t)
    if isSecret(cast) then cast = nil end
    local other
    for i = 0, SENT - 1 do
        local s = sentList[(sentHead - 1 - i) % SENT + 1]
        if s and s.id == id and t >= s.t and t - s.t <= WINDOW then
            if s.cast == nil or cast == nil or s.cast == cast then return s end
            other = other or s
        end
    end
    return other -- the game named the two events differently: the last press of this spell
end

-- s the server's answer may take. More than that, and the key was pressed before the last cast's cooldown ended:
-- the server took the new cast only then.
local function longestWait()
    local home, world
    if GetNetStats then _, _, home, world = GetNetStats() end
    if isSecret(home) or isSecret(world) or type(home) ~= "number" or type(world) ~= "number" then return T.WAIT_MAX end
    local ms = math.max(home, world)
    return ms > 0 and ms / 1000 + T.WAIT_OVER or T.WAIT_MAX
end

-- Where the server had the player when it took this cast. Then how long before now that was, how long the server took
-- to answer (nil: unknown), what had told it that position and what told the moment (for the test recording).
function T.CastPosition(cast, id)
    local t = now()
    local sent = sentOf(cast, id, t)
    local wait = sent and t - sent.t
    local queued, back
    local how = sent and "sent" or "none"
    -- Forever says "sent" only with the answer: then the key itself, or the time an answer takes (Keys.lua)
    local key, ago, held = ns.Keys.Heard(id, t, wait, cast == nil)
    if ago then
        sent, wait, queued, back = key, key and t - key.t, held, ago
        how = held and "held" or key and "key" or "latency"
    else
        local longest = longestWait()
        queued = wait and wait > longest
        if wait and not queued then usual = usual and usual + (wait - usual) * 0.3 or wait end
        back = not wait and T.CAST_BACK - T.STALE or queued and math.min(usual or longest, longest) or wait
    end
    local at = t - back -- when the cast was taken
    local hereN, hereW, map, facing, hereFrom = T.PositionAt(at)
    if not hereN then return nil end
    local n, w, from, why
    if sent and not queued then
        facing = sent.facing
        if sent.map == map then n, w, from, why = sent.toldN, sent.toldW, sent.told, sent.why end
    else -- taken more or less then: between what the server knew a little before and a little after
        n, w, from, why = toldAt(at - UNSURE)
        local n2, w2, from2 = toldAt(at + UNSURE)
        if from and from2 then n, w, from = (n + n2) / 2, (w + w2) / 2, (from + from2) / 2 end
    end
    if from and sent and not queued and sent.still then -- standing at the key: no doubt about it
    elseif from then -- see T.TRUST
        local midN, midW, _, _, mid = T.PositionAt(at - T.BEAT / 2)
        n, w, from = midN + (n - midN) * T.TRUST, midW + (w - midW) * T.TRUST, mid + (from - mid) * T.TRUST
    else
        n, w, _, _, from = T.PositionAt(at - T.STALE)
        why = "guess"
    end
    if sent and sent.n and sent.map == map and (not queued or hereFrom > at) then
        hereN, hereW, hereFrom = sent.n, sent.w, sent.t
    end
    local nextN, nextW = T.PositionAt(math.min(t, at + STILL))
    if (hereN == nextN and hereW == nextW and at < t) -- a stop is told at once too: no older position
        or (hereFrom < from) then -- the older positions were not kept (nothing was being drawn)
        n, w, from, why = hereN, hereW, hereFrom, "stand"
    end
    return n, w, map, facing, t - from, wait, why, how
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
    local area = ns.AREAS[id]
    if area then
        -- the text may tell some other distance: only a size near the known one is taken from it
        local r = area.text and area.radius > 0 and T.TextRadius(id)
        return r and r >= area.radius / 2 and r <= area.radius * 2 and r or area.radius
    end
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
    local d = ns.TOTEMS[id] or ns.AREAS[id]
    local name = spellName(id) or ((ns.AREAS[id] and "Area " or "Totem ") .. id)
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
    if db and key and db.areaColors and db.areaColors[key] then return db.areaColors[key] end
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

-- The player's class ("HUNTER"), nil while the game does not tell it.
function T.Class()
    local ok, _, class = pcall(UnitClass, "player")
    if not ok or class == nil or isSecret(class) then return nil end
    return class
end

-- The last of these spells the player knows, or nil.
function T.Knows(ids)
    local asks = { IsPlayerSpell, C_SpellBook and C_SpellBook.IsSpellKnown, IsSpellKnown }
    for i = #ids, 1, -1 do
        for _, ask in pairs(asks) do
            local ok, v = pcall(ask, ids[i])
            if ok and not isSecret(v) and v then return ids[i] end
        end
    end
    return nil
end

-- The areas of the player's class that are not totems (Data.lua): empty when it leaves nothing on the ground, nil for a
-- Shaman.
local NO_AREAS = {}
function T.AreasFor(class)
    local areas = ns.AREAS_OF[class]
    -- Lightwell is absent from Forever's normal spellbook. Keep its legacy
    -- marker available only if the client explicitly reports a known rank.
    if class == "PRIEST" and areas and not T.Knows(areas[1].ids) then return nil end
    return areas
end

function T.OwnAreas()
    local class = T.Class()
    if not class or class == "SHAMAN" then return nil end
    return T.AreasFor(class) or NO_AREAS
end

-- Is this area switched on (on the page of its class)?
function T.Shown(d)
    if d.key == "lightwell" and not T.Knows(d.ids) then return false end
    local on = ns.db and ns.db.areas and ns.db.areas[d.key]
    if on == nil then return not d.off end
    return on
end

-- Stores the element's totem at the given world position. back, wait, why, how: see T.CastPosition (for the recording).
function T.Register(element, id, n, w, map, back, wait, why, how)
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
    local area = id and ns.AREAS[id]
    local d = area or id and ns.TOTEMS[id]
    if area then reg.area = true end
    if d and d.dur then reg.expires = reg.created + d.dur end
    local old = T.active[element]
    if old and old.guid and ns.Ground and ns.Ground._bound then ns.Ground._bound[old.guid] = nil end
    T.active[element] = reg
    T.ReadTimer(reg)
    if ns.Ground and ns.Ground.OnTotemRegistered then ns.Ground.OnTotemRegistered(element) end
    if ns.Nav then ns.Nav.NewTotem() end
    if ns.Recorder then
        local pn, pw = T.PlayerPosition()
        local _, world
        if GetNetStats then _, _, _, world = GetNetStats() end
        ns.Recorder.Event("cast", element, id, n, w, T.Facing(), back or false, wait or false, pn, pw, world, why,
            how, ns.Keys.Signals(reg.created, id))
    end
    if ns.Diary then ns.Safe("diary", ns.Diary, reg, back, wait, why, how) end
    return reg
end

-- Out of combat the game gives the totem's start and duration: exact timer.
function T.ReadTimer(reg)
    if reg.area or InCombatLockdown() or not GetTotemInfo or reg.test then return end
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
local function onCall(cast, id)
    local n, w, map, facing, back, wait = T.CastPosition(cast, id)
    local t = now()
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
            if ns.Recorder then ns.Recorder.Event("call", element, reg.name, reg.n, reg.w, from, back, wait) end
        end
    end
    pending = nil
    if next(T.active) and ns.Nav then ns.Nav.NewTotem() end
end

-- Seconds since this totem was placed, by its cast or by Totemic Call.
local function age(reg) return now() - math.max(reg.created, reg.moved or reg.created) end

function T.OnCast(unit, cast, id)
    if isSecret(unit) or unit ~= "player" or isSecret(id) or type(id) ~= "number" then return end
    if T.CALLS[id] then return onCall(cast, id) end
    if ns.AREA_EFFECTS[id] then return T.WentOff(id, "cast") end
    local area = ns.AREAS[id]
    if area then
        if area.aimed then return ns.Aim.Answered(id, "done", cast) end -- it is where the mouse pointed (Aim.lua)
        if not T.Shown(area) then
            -- not wanted; but the one it took the place of is gone
            local old = T.active[area.slot]
            if old and not old.test then T.active[area.slot] = nil end
            return
        end
        -- Ordinary traps use the same cast-time position as Consecration. A confirmed
        -- targeting cursor takes precedence, even if the click could not be projected.
        if area.trap and ns.Aim.Answered(id, "done", cast) then return end
        local n, w, map, _, back, wait, why, how = T.CastPosition(cast, id)
        T.Register(area.slot, id, n, w, map, back, wait, why, how)
        return
    end
    if not T.IsTotem(id) then return end
    local n, w, map, facing, back, wait, why, how = T.CastPosition(cast, id)
    local element = T.spellMap[id] or (ns.TOTEMS[id] and ns.TOTEMS[id].element)
    if element then
        local sn, sw = T.SpawnPoint(element, n, w, facing)
        T.Register(element, id, sn, sw, map, back, wait, why, how)
        pending = nil
    else
        pending = { id = id, n = n, w = w, map = map, facing = facing, t = now(), back = back, wait = wait,
            why = why, how = how }
    end
end

-- Only the effect of the rank we placed can turn the projected area into an active one.
function T.WentOff(id, by)
    local d = ns.AREA_EFFECTS[id]
    local reg = d and T.active[d.slot]
    if not reg or reg.test or ns.AREAS[reg.spell] ~= d then return false end
    if ns.TRAP_SOURCE[id] ~= reg.spell or reg.wentOff then return false end
    local t = now()
    if not reg.expires or reg.expires <= t then return false end
    reg.wentOff = t
    if d.burns then reg.expires = t + d.burns else T.active[d.slot] = nil end
    if ns.Recorder then ns.Recorder.Event("trap", d.slot, id, by) end
    return true
end

function T.TrapCooldown(id)
    if isSecret(id) or type(id) ~= "number" then return false end
    local d = ns.AREA_EFFECTS[id] or ns.AREAS[id]
    if not d or not d.trap then return false end
    local reg, t = T.active[d.slot], now()
    if ns.Recorder then
        ns.Recorder.Event("trapCD", d.slot, id, reg and reg.spell, reg and t - reg.created)
    end
    -- A placement cooldown can refresh without anything hitting the trap.
    -- Keep it for the recording, never shorten the wait or erase a single-target marker.
    return ns.AREA_EFFECTS[id] ~= nil and T.WentOff(id, "cooldown")
end

function T.WaitingTrap(reg)
    local d = reg.area and ns.AREAS[reg.spell]
    return d and d.trap and not reg.wentOff
end

function T.TrapPhase(reg)
    local d = reg.area and ns.AREAS[reg.spell]
    if d and d.trap then
        if reg.wentOff then return ns.L.TRAP_ACTIVE end
        return ns.L.TRAP_WAIT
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
    -- the game may report another class's area in a totem slot: it is already known from its cast
    if T.OwnAreas() then return T.Sweep() end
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
                    T.Register(slot, id, sn, sw, pending.map, pending.back, pending.wait, pending.why,
                        pending.how)
                    pending = nil
                else
                    if not InCombatLockdown() and GetTotemInfo then
                        local _, _, _, _, _, _, spell = GetTotemInfo(slot)
                        if type(spell) == "number" and not isSecret(spell) then id = spell end
                    end
                    local n, w, map, facing, back, wait = T.CastPosition(nil, id)
                    local sn, sw = T.SpawnPoint(slot, n, w, facing)
                    if reg and not reg.test then replaced[slot] = { reg = reg, t = now() } end
                    T.Register(slot, id, sn, sw, map, back, wait).guess = true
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
        local area = reg.area and ns.AREAS[reg.spell]
        -- what ends with your cast, or a moment after it, is not worth keeping
        if not reg.test and reg.n and reg.w and not (area and (area.channel or area.class == "MISC" or area.key == "distract")) then
            local start
            if not reg.area and not InCombatLockdown() and GetTotemInfo then
                local _, _, st = GetTotemInfo(element)
                if type(st) == "number" and not isSecret(st) then start = st end
            end
            kept[element] = { spell = reg.spell, n = reg.n, w = reg.w, map = reg.map, created = reg.created, moved = reg.moved,
                expires = reg.expires, start = start, wentOff = reg.wentOff }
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
        local same, area = true, ns.AREAS[k.spell]
        if area then
            element, same = area.slot, T.Shown(area)
        elseif alive and element and not InCombatLockdown() and GetTotemInfo then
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
                reg.wentOff = k.wentOff
                if k.expires and (area or not reg.expires) then reg.expires = k.expires end
                n = n + 1
            end
        end
    end
    return n
end

-- Areas that are not totems leave when their time is up. Called by the ground at every frame.
function T.Expire()
    local t
    for slot, reg in pairs(T.active) do
        if reg.area and reg.expires then
            t = t or now()
            local area = ns.AREAS[reg.spell]
            if t >= reg.expires or (not reg.test and area and not T.Shown(area)) then
                T.active[slot] = nil
                if reg.test then T.test = false end
                if ns.Recorder then ns.Recorder.Event("areaEnd", slot, reg.spell) end
            end
        end
    end
end

-- Removes the slots that became empty.
function T.Sweep()
    T.Expire()
    for element, reg in pairs(T.active) do
        if not reg.test and not reg.area then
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
    T.ForgetTrail()
    fine.t, fine.at, fine.probe = nil, nil, nil
    sentList, sentHead, pending = {}, 0, nil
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

-- What the test shows of a class: the areas switched on, one for each place (none is on: the first of the list).
local function toTest(areas)
    local list, taken = {}, {}
    for _, d in ipairs(areas) do
        if T.Shown(d) and not taken[d.slot] then
            taken[d.slot] = true
            list[#list + 1] = d
        end
    end
    if #list == 0 then list[1] = areas[1] end
    return list
end

-- class: whose areas are shown (a page of the window); by default the ones of the player's class.
function T.ToggleTest(class)
    if T.test then
        for e, reg in pairs(T.active) do if reg.test then T.active[e] = nil end end
        T.test = false
        return true, false
    end
    local n, w, map = T.PlayerPosition()
    if not n then return false end
    local dir = T.Facing() or 0
    local areas
    if class then areas = T.AreasFor(class) else areas = T.OwnAreas() end
    if (class and class ~= "SHAMAN" and not areas) or (areas and not areas[1]) then return false end
    if areas and areas[1] then
        local ahead, before = 6, nil
        for _, d in ipairs(toTest(areas)) do
            local r = math.max(d.radius, 3)
            if before then ahead = ahead + before + r + 2 end -- one after the other, side by side
            before = r
            local tn, tw = ns.Geo.Ahead(n, w, dir, ahead, 0)
            local reg = T.Register(d.slot, d.ids[1], tn, tw, map)
            reg.test = true
            reg.expires = now() + 90
        end
        T.test = true
        return true, true
    end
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
    for e = 1, ns.AREA_SLOTS[1] do
        if T.active[e] then list[#list + 1] = T.active[e] end
    end
    return list
end

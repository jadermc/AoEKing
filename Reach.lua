-- Who in your group is out of reach of what you give: the aura of a Paladin, the shout of a Warrior, the group heal of
-- a Priest... One short line (Notice.lua) with the people measured and the names outside.
-- Also two edges on the ground, with nothing inside and off by default: your aura around you, and Fire Nova around the
-- fire totem of a Shaman.
local _, ns = ...
local R = {}
ns.Reach = R

R.EVERY = 0.2      -- s between two looks at the group
R.FAR = 100        -- yd: farther than this somebody is somewhere else
R.AFTER = 3        -- s an instant spell is still talked about
R.BEFORE_END = 15  -- s before a shout ends: time to bring everybody near
local SHOUT = 180  -- s a shout lasts

local on = {}      -- [key] = the spell of it that is on you, or false
local cast, sent   -- group heal in progress and the last target reported by the game
local shout = {}   -- [key] = when you shouted last

local function secret(v) return ns.Tracker.IsSecret(v) end
local function ask(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b = pcall(fn, ...)
    if not ok or secret(a) then return nil end
    return a, not secret(b) and b or nil
end

-- Which of these spells is on you: its id, or false. nil: the game does not tell (it may hide auras in a fight).
function R.On(ids)
    local form = ask(GetShapeshiftForm) -- the auras of a Paladin are on the stance bar, which is never hidden
    if form and form > 0 and GetShapeshiftFormInfo then
        local ok, _, _, _, id = pcall(GetShapeshiftFormInfo, form)
        if ok and not secret(id) then
            for _, one in ipairs(ids) do if one == id then return id end end
        end
    end
    local get = C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID
    if not get then return nil end
    for _, id in ipairs(ids) do
        local ok, a = pcall(get, id)
        if ok and secret(a) then return nil end
        if ok and a ~= nil then return id end
    end
    if InCombatLockdown() then return nil end
    return false
end

-- Yards of a reach: the spell's own text when it speaks of about that size, else the table.
local function size(id, table)
    local r = id and ns.Tracker.TextRadius(id)
    return r and r >= table / 2 and r <= table * 2 and r or table
end

-- Targeted heals can belong to another party in an outdoor raid. Pets inherit their owner's
-- subgroup but never increase the number of players measured. A shout covers the whole raid.
local function roster(targeted, whole)
    if not ask(IsInGroup) then return end
    local raid = (targeted or whole) and ask(IsInRaid)
    if (targeted or whole) and IsInRaid and raid == nil then return end
    local list = {}
    local function add(u, group, pet)
        if not ask(UnitExists, u) then return end
        local me = not pet and (u == "player" or ask(UnitIsUnit, u, "player"))
        if me and list.me then return end
        local member = { u = u, group = group, pet = pet, me = me }
        list[#list + 1] = member
        if me then list.me = member end
    end
    if raid then
        local count = ask(GetNumGroupMembers)
        if type(count) ~= "number" then count = 40 end
        for i = 1, math.min(count, 40) do
            local group
            if targeted then
                local ok, _, _, g = pcall(GetRaidRosterInfo, i)
                if ok and not secret(g) and type(g) == "number" and g >= 1 and g <= 8 then group = g end
            end
            add("raid" .. i, group)
            if targeted then add("raidpet" .. i, group, true) end
        end
    else
        add("player", 1)
        if targeted then add("pet", 1, true) end
        for i = 1, 4 do
            add("party" .. i, 1)
            if targeted then add("partypet" .. i, 1, true) end
        end
    end
    return list
end

-- SENT identifies the actual heal target, even when casting over a portrait. Never guess
-- from the current selection. Resolve again by GUID after a roster shuffle.
local function resolve(list, target)
    if not (list and target) then return end
    local match
    for _, member in ipairs(list) do
        local matches
        if target.guid then
            matches = ask(UnitGUID, member.u) == target.guid
        else
            local full = target.name:find("-", 1, true)
            local name, realm = ask(full and UnitFullName or UnitName, member.u)
            if name and full then
                if not realm or realm == "" then realm = ask(GetNormalizedRealmName) end
                name = realm and (name .. "-" .. realm)
            end
            matches = name == target.name
        end
        if matches then
            if match then return end -- ambiguous name
            match = member
        end
    end
    if match and match.group then return match end
end

local function valid(v)
    return not secret(v) and type(v) == "number" and math.abs(v) < math.huge
end

local function position(m)
    local ok, n, w, map
    if m.me then
        ok, n, w, map = pcall(ns.Tracker.PlayerPosition)
    else
        local z
        ok, n, w, z, map = pcall(UnitPosition, m.u)
    end
    if ok and valid(n) and valid(w) and valid(map) then return n, w, map end
end

local function summary(t)
    local line = string.format("%d/%d", t.inside, t.total)
    if #t.names > 0 then
        local names = table.concat(t.names, ", ")
        local rest = t.total - t.inside - #t.names
        if rest > 0 then names = names .. " +" .. rest end
        line = line .. " · " .. string.format(ns.L.WHO_OUT, names)
    end
    if t.unknown > 0 then line = line .. " · " .. string.format(ns.L.REACH_UNKNOWN, t.unknown) end
    return line
end

local function measure(t, m, center, n, w, map, r)
    local name = ask(ns.Ground.FriendName, m.u)
    if not name then return end
    local near
    if m == center then
        near = true
    elseif n then
        local un, uw, um = position(m)
        if un then
            local d2 = (un - n) ^ 2 + (uw - w) ^ 2
            if um ~= map or d2 > R.FAR ^ 2 then return end
            near = d2 <= r * r
        end
    elseif center.me and r == 40 then
        -- Never use a 40 yd check to decide a 20 yd shout or a player-to-target distance.
        local close, checked = ask(UnitInRange, m.u)
        if checked and close ~= nil then near = close end
    end
    if near == nil then t.unknown = t.unknown + 1 return end
    t.total = t.total + 1
    if near then t.inside = t.inside + 1
    elseif #t.names < 5 then t.names[#t.names + 1] = name end
end

-- In Forever the three resistance auras reach the raid. Devotion and the
-- other party auras keep using the Paladin's own party.
local resistance = {
    [19876] = true, [19895] = true, [19896] = true, -- Shadow
    [19888] = true, [19897] = true, [19898] = true, -- Frost
    [19891] = true, [19899] = true, [19900] = true, -- Fire
}

local function coverage(r, id, target)
    local heal = r.when == "cast"
    local targeted = heal and not r.me
    local list = roster(targeted, r.when == "shout" or resistance[id])
    if not list then return end
    local center = list.me
    if targeted then center = resolve(list, target) end
    local centerName = center and ask(ns.Ground.FriendName, center.u)
    if not centerName then return end
    local n, w, map
    if not IsInInstance or ask(IsInInstance) == false then n, w, map = position(center) end
    if not n and not center.me then return end
    -- Wild Growth's 40 yd targeting range is distinct from the provisional 43.5 yd heal.
    local radius = r.key == "wildgrowth" and r.radius or size(id, r.radius)
    local players = { inside = 0, total = 0, unknown = 0, names = {} }
    local pets = { inside = 0, total = 0, unknown = 0, names = {} }
    for _, m in ipairs(list) do
        if not targeted or m.group == center.group then
            measure(m.pet and pets or players, m, center, n, w, map, radius)
        end
    end
    if not heal and #players.names == 0 then return end
    if players.total + pets.total < 2 and not n then return end
    local line = summary(players)
    if pets.total + pets.unknown > 0 then line = line .. " · " .. ns.L.REACH_PETS .. " " .. summary(pets) end
    if targeted then line = centerName .. " · " .. line end
    return line
end

local function class() return ns.Tracker.Class() end
local function enabled(c) return ns.db and ns.db.helps and ns.db.helps["reach" .. (c or "")] end

local function spellIcon(id)
    return ask(C_Spell and C_Spell.GetSpellTexture, id) or 134400
end

local function has(ids, id)
    for _, one in ipairs(ids) do if one == id then return true end end
    return false
end

local function matches(c, id, token)
    return c and c.id == id and token == c.token
end

function R.OnSent(unit, target, token, id)
    if secret(unit) or unit ~= "player" or secret(id) or type(id) ~= "number" then return end
    local c = class()
    if not enabled(c) then return end
    for _, r in ipairs(ns.REACHES[c] or {}) do
        if r.when == "cast" and not r.me and has(r.ids, id) then
            sent = nil
            -- Without the cast token there is no way to bind this name to a
            -- particular START or SUCCEEDED among consecutive heals.
            if secret(token) or not token or token == "" then return end
            if secret(target) or type(target) ~= "string" or target == "" then return end
            local t = { name = target }
            local m = resolve(roster(true), t)
            if not m then return end
            t.guid = ask(UnitGUID, m.u)
            if matches(cast, id, token) and not cast.target and not cast.done then
                cast.target = t -- some clients deliver SENT with the server reply, after START
            else
                sent = { id = id, token = token, target = t, t = GetTime() }
            end
            return
        end
    end
end

function R.Stop(unit, token, id)
    if secret(unit) or unit ~= "player" or secret(id) or secret(token) then return end
    if matches(sent, id, token) then sent = nil end
    if matches(cast, id, token) then ns.Notice.Clear("reach" .. cast.r.key) cast = nil end
end

local function beginHeal(r, id, token, what, now)
    if what == "done" and r.me then return end -- Tranquility only lives during its channel
    local target
    if not r.me then
        if matches(sent, id, token) and now - sent.t <= 5 then
            target, sent = sent.target, nil
        elseif what == "done" and matches(cast, id, token) then
            target = cast.target
        end
    end
    if what == "done" and not target then return end -- late completion must not erase the next cast
    cast = { id = id, r = r, target = target, token = token, started = now }
    if what == "done" then
        -- Instant heals, or a cast that just landed: keep the distance at application.
        cast.ends, cast.done = now + R.AFTER, true
        cast.line = coverage(r, id, target)
    else
        if what == "start" then cast.info = UnitCastingInfo else cast.info = UnitChannelInfo end
        local ok, _, _, _, _, ends = pcall(cast.info, "player")
        cast.ends = ok and valid(ends) and ends / 1000 or now + 10
    end
end

-- A cast of yours began ("start", "channel") or happened ("done").
function R.OnCast(id, what, token)
    if secret(id) or type(id) ~= "number" then return end
    if secret(token) then token = nil end
    if what ~= "done" and cast and not matches(cast, id, token) then cast = nil end
    local c = class()
    for _, r in ipairs(ns.REACHES[c or ""] or {}) do
        if has(r.ids, id) then
            local now = GetTime()
            if r.when == "aura" and what == "done" then
                for _, other in ipairs(ns.REACHES[c]) do
                    if other.group and other.group == r.group then on[other.key] = false end
                end
                on[r.key] = id
            elseif r.when == "shout" and what == "done" then
                shout[r.key] = { id = id, t = now, line = enabled(c) and coverage(r, id) or nil }
            elseif r.when == "cast" and enabled(c) then
                beginHeal(r, id, token, what, now)
            end
            return
        elseif r.group == "aspect" and what == "done" and ns.ASPECTS[id] then
            on[r.key] = false -- another aspect took its place
        end
    end
end

-- What there is to say about one reach now: its line and the spell it is about.
local function say(r, now)
    if r.when == "aura" then
        local id = R.On(r.ids)
        if id == nil then id = on[r.key] else on[r.key] = id end
        if not id then return nil end
        return coverage(r, id), id
    elseif r.when == "shout" then
        local s = shout[r.key]
        if not s then return nil end
        local left = s.t + SHOUT - now
        -- A snapshot of distance at application, never a claim about who has the buff.
        if now - s.t <= R.AFTER then return s.line and ns.L.REACH_CAST .. " · " .. s.line, s.id end
        if left > R.BEFORE_END then return nil end
        if left < -10 and not InCombatLockdown() then return nil end
        local line = coverage(r, s.id)
        return line and ns.L.REACH_NOW .. " · " .. line, s.id
    elseif cast and cast.r == r then
        if now > cast.ends then cast = nil return end
        if cast.done then return cast.line and ns.L.REACH_CAST .. " · " .. cast.line, cast.id end
        if not r.me and not cast.target then return end
        if cast.info and now - cast.started > R.EVERY then
            -- A replacement spell can start even if the previous STOP never arrived.
            local ok, name, _, _, _, _, _, _, channelID, spellID = pcall(cast.info, "player")
            if cast.info == UnitChannelInfo then spellID = channelID end
            if not ok or secret(name) or not name or (valid(spellID) and spellID ~= cast.id) then
                cast = nil
                return
            end
        end
        return coverage(r, cast.id, cast.target), cast.id
    end
end

function R.Tick()
    local c = class()
    local list = c and ns.REACHES[c]
    if not list then return end
    local now = GetTime()
    for i, r in ipairs(list) do
        local text, id
        if enabled(c) then text, id = say(r, now) end
        ns.Notice.Set("reach" .. r.key, 10 + i, text and spellIcon(id), text)
    end
end

-- ===== Edges on the ground =====
local ring, nova = { id = "aura", you = true }, { id = "nova" }
local rings = {}
local auraAsked, auraOn = -1, nil
local novaAsked, novaId = -1, nil
-- For Ground.lua: the edges of now, or nil.
function R.Rings(_, _, map)
    local h = ns.db and ns.db.helps
    if not h or not (h.auraRing or h.fireNova) then return nil end
    local c, now = class(), GetTime()
    for i = #rings, 1, -1 do rings[i] = nil end
    if h.auraRing and c == "PALADIN" then
        if now - auraAsked >= R.EVERY then
            auraAsked = now
            local r = ns.REACHES.PALADIN[1]
            local id = R.On(r.ids)
            if id == nil then id = on[r.key] else on[r.key] = id end
            auraOn = id
            ring.radius = id and size(id, r.radius)
        end
        if auraOn then
            ring.color = ns.Tracker.ColorOf("aura")
            rings[1] = ring
        end
    end
    if h.fireNova and c == "SHAMAN" then
        local reg = ns.Tracker.active[1]
        if reg and reg.n and reg.map == map then
            if now - novaAsked >= 5 then
                novaAsked, novaId = now, ns.Tracker.Knows(ns.FIRE_NOVA.ids)
                nova.radius = novaId and size(novaId, ns.FIRE_NOVA.radius)
            end
            if novaId or reg.test then
                nova.n, nova.w, nova.radius = reg.n, reg.w, nova.radius or ns.FIRE_NOVA.radius
                nova.color = ns.Tracker.ColorOf(nil, 1)
                rings[#rings + 1] = nova
            end
        end
    end
    return rings[1] and rings or nil
end

function R.Reset()
    on, cast, sent, shout = {}, nil, nil, {}
    auraAsked, novaAsked = -1, -1
end

function R.Init()
    if not (C_Timer and C_Timer.NewTicker) or R.ticker then return end
    local c = class()
    if c and not ns.REACHES[c] then return end
    R.ticker = C_Timer.NewTicker(R.EVERY, function() ns.Safe("reach", R.Tick) end)
end

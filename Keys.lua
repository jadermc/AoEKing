-- When did you press the key of a cast?
-- A totem stands where the server had you when your key reached it (Tracker.lua). Forever 1.60.1 says
-- UNIT_SPELLCAST_SENT only together with the server's answer: in the recording of 2026-12-29 all five casts had both
-- in the same picture, 0.33 to 0.43 s after the mouse button (latency 313 ms). Taken for the key, it put a totem cast
-- on the run 2.4 to 5 yd too far on. So the keys themselves are listened to. These are post-hooks: the game has
-- already done what you asked for, and nothing you press is changed.
local _, ns = ...
local K = {}
ns.Keys = K

K.WINDOW = 1.5      -- s: a press older than this did not cast it
K.LAG = 0.06        -- s an answer needs on top of the game's own latency (0.02 to 0.11 in that recording)
K.TRIP = 0.3        -- s an answer needs, while the game tells no latency
K.NEAR = 0.15       -- s around that: a press of a macro that does not name its spell still counts
K.HELD = 0.05       -- s: a press this much too old waited for the cooldown of your last cast
K.COOLDOWN = 1.5    -- s: the longest shared cooldown
K.SOON = 0.4        -- UNIT_SPELLCAST_SENT younger than this part of an answer's time was no key
local PRESSES = 8
local list, head = {}, 0
local lag, lastCast = K.LAG, nil

local function isSecret(v) return ns.Tracker.IsSecret(v) end

-- s from a key to the server's answer. nil: the game does not tell its latency.
function K.Trip()
    if not GetNetStats then return nil end
    local _, _, home, world = GetNetStats()
    if isSecret(home) or isSecret(world) then return nil end
    local ms = type(world) == "number" and world > 0 and world or type(home) == "number" and home or 0
    return ms > 0 and ms / 1000 + lag or nil
end

-- A key or button that casts something. id: the spell, nil when its macro does not say.
function K.Press(id)
    local p = list[head]
    if p and p.t == GetTime() and (p.id == nil or id == nil or p.id == id) then -- one press, heard twice
        p.id = p.id or id
        return
    end
    head = head % PRESSES + 1
    p = list[head] or {}
    list[head] = p
    p.used = nil
    ns.Tracker.Mark(p, id)
end

-- For a cast the server has just answered (id, now, s since UNIT_SPELLCAST_SENT or nil): the press that asked for it
-- (nil: none was heard), how many s ago the server's knowledge of you ends, and whether the cast waited after the
-- press. Nothing at all: UNIT_SPELLCAST_SENT was the key, or there is nothing better than it.
-- guess: the totem was only seen in its slot, and its cast may still come: the press stays there for it.
function K.Heard(id, t, wait, guess)
    local trip = K.Trip()
    local need = trip or K.TRIP
    if wait and wait >= need * K.SOON then return nil end
    local best, off, heard = nil, nil, 0
    for i = 1, PRESSES do
        local p = list[i]
        local age = p and not p.used and t - p.t
        if age and age >= 0 and age <= K.WINDOW and (p.id == nil or p.id == id) then
            local d = age - need
            if d < 0 then d = -2 * d end -- an answer may come late, hardly early: pressed again, the first one counts
            if p.id == nil then d = d <= K.NEAR and d + K.NEAR or nil end
            if d then
                heard = heard + 1
                if not off or d < off then best, off = p, d end
            end
        end
    end
    if not best then return nil, trip, false end
    best.used = not guess
    local age = t - best.t
    local busy = lastCast ~= nil and best.t < lastCast + K.COOLDOWN - need
    if trip and busy and age - trip > K.HELD then return best, trip, true end
    if trip and not busy and heard == 1 and best.id and math.abs(age - trip) <= K.NEAR then
        lag = math.max(0, math.min(0.2, lag + (age - trip) * 0.3))
    end
    return best, age, false
end

-- The server answered a cast of yours, whatever it was: the shared cooldown runs.
function K.Answered() lastCast = GetTime() end

function K.Reset()
    head, lag, lastCast = 0, K.LAG, nil
    for i = 1, PRESSES do list[i] = nil end
end

-- The times of everything that may tell the key, s before t, newest first (for the recording of a test version).
local marks, markHead = {}, 0
local MARKS = 24
function K.Note(what)
    markHead = markHead % MARKS + 1
    local m = marks[markHead] or {}
    marks[markHead] = m
    m.what, m.t = what, GetTime()
end
function K.Signals(t, id)
    local out = {}
    for i = 1, PRESSES do
        local p = list[i]
        if p and t - p.t <= K.WINDOW then
            out[#out + 1] = { p.t, p.id == id and "key" or p.id and "otherKey" or "macro" }
        end
    end
    for i = 1, MARKS do
        local m = marks[i]
        if m and t - m.t <= K.WINDOW then out[#out + 1] = { m.t, m.what } end
    end
    table.sort(out, function(a, b) if a[1] ~= b[1] then return a[1] > b[1] end return a[2] < b[2] end)
    for i, m in ipairs(out) do out[i] = string.format("%s %.3f", m[2], t - m[1]) end
    return table.concat(out, "; ")
end

-- ===== Listening =====
-- A direct ground macro has no mouse click. Only trust a single unambiguous target.
-- Nothing in the macro (text, names, conditions) goes to the recorder.
local function macroTarget(index, slot)
    if not GetMacroBody then return end
    if not index and slot and GetActionText then
        local ok, name = pcall(GetActionText, slot)
        if ok and not isSecret(name) and type(name) == "string" and name ~= "" then index = name end
    end
    if not index then return end
    if type(index) == "string" and GetMacroIndexByName then
        local ok, n = pcall(GetMacroIndexByName, index)
        if not ok or isSecret(n) or type(n) ~= "number" or n <= 0 then return end
        index = n
    end
    local ok, body = pcall(GetMacroBody, index)
    if not ok or isSecret(body) or type(body) ~= "string" then return end
    local target
    for line in body:lower():gmatch("[^\r\n]+") do
        local cmd, rest = line:match("^%s*/(%S+)%s+(.+)")
        if cmd == "cast" or cmd == "use" or cmd == "spell" then
            if target or rest:find("[", 2, true) or rest:find(";", 1, true) then return end
            local opt = rest:match("^%[([^%]]+)%]")
            if not opt then return end
            opt = opt:gsub("%s", ""):gsub("^target=", "@")
            if opt == "@cursor" or opt == "@player" then target = opt:sub(2) else return end
        end
    end
    return target
end

local function spell(id, macro)
    if isSecret(id) or type(id) ~= "number" then
        ns.Aim.Pressed(nil, nil, macro)
        return K.Press(nil)
    end
    ns.Aim.Pressed(id, nil, macro)
    local T = ns.Tracker
    if T.CALLS[id] or T.IsTotem(id) or ns.AREAS[id] then K.Press(id) end
end

local function item(id)
    if not isSecret(id) and type(id) == "number" then ns.Aim.Pressed(nil, id) end
end

local function spellNamed(name)
    if isSecret(name) or name == nil then return spell(nil) end
    local id = tonumber(name)
    if not id and C_Spell and C_Spell.GetSpellInfo then
        local info = C_Spell.GetSpellInfo(name)
        id = type(info) == "table" and info.spellID or nil
    end
    spell(id)
end

local function action(slot)
    if isSecret(slot) or type(slot) ~= "number" or not GetActionInfo then return end
    local kind, id, sub = GetActionInfo(slot)
    if isSecret(kind) or isSecret(id) or isSecret(sub) then return spell(nil) end
    if kind == "spell" then return spell(id) end
    if kind == "item" then return item(id) end
    if kind ~= "macro" then return end
    local shown = sub == "spell" and id or nil
    if not shown and sub ~= "item" and GetMacroSpell and id then
        local ok, found = pcall(GetMacroSpell, id)
        shown = ok and not isSecret(found) and found or nil
    end
    local index = sub ~= "spell" and sub ~= "item" and id or nil
    local mode = macroTarget(index, slot)
    if sub == "item" and type(id) == "number" then return ns.Aim.Pressed(nil, id, mode) end
    spell(shown, mode)
end

local function bookItem(slot, bank)
    local info = C_SpellBook.GetSpellBookItemInfo and C_SpellBook.GetSpellBookItemInfo(slot, bank)
    spell(type(info) == "table" and info.spellID or nil)
end

local function hook(where, name, fn)
    local from = where or _G
    if type(from) ~= "table" or type(from[name]) ~= "function" then return end
    local function heard(...) ns.Safe("key", fn, ...) end
    if where then pcall(hooksecurefunc, where, name, heard) else pcall(hooksecurefunc, name, heard) end
end

function K.Listen()
    if K.listening or type(hooksecurefunc) ~= "function" then return end
    K.listening = true
    hook(nil, "UseAction", action)
    hook(nil, "CastSpellByName", spellNamed)
    hook(nil, "CastSpellByID", function(id) spell(id) end)
    hook(nil, "CastSpell", function() spell(nil) end)
    hook(C_SpellBook, "CastSpellBookItem", bookItem)
    -- something thrown from the bags
    hook(C_Container, "UseContainerItem", function(bag, slot)
        if C_Container.GetContainerItemID then item(C_Container.GetContainerItemID(bag, slot)) end
    end)
end
K.Listen()

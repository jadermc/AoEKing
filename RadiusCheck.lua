-- AoE King: RADIUS SELF-TEST. Out of combat, the addon watches your own buffs while you walk near
-- your totems. Only moments that are always true are used:
--   * the totem's buff APPEARS or is RENEWED (its end time moves forward): you were inside the area,
--     so the distance to the totem is a LOWER bound of the real radius;
--   * the buff DISAPPEARS while the totem is still up: you were outside, so the distance is an
--     UPPER bound.
-- Slow pulses only make the lower bound smaller, and a buff that lingers after you leave only makes
-- the upper bound bigger; neither gives a wrong answer, they just keep the test from finishing.
-- With 2+ of each and bounds closer than 5 yd, the measured radius (rounded) replaces the table
-- value when they differ by 3 yd or more. A size the player set by hand is never overwritten.
local ADDON, ns = ...
local C = {}
ns.RadiusCheck = C

local STEP = 0.2           -- s between checks
local MIN_AGE = 3          -- s after the totem appears before anything counts
local END_GUARD = 2        -- s before the totem ends: a lost buff there says nothing
local MIN_EACH = 2         -- lower and upper observations needed
local MAX_SPREAD = 5       -- yd between lower and upper bound
local MIN_DIFF = 3         -- yd difference from the table to correct it

local state = {}           -- [key] = { reg, had, expires, lower, upper, nLower, nUpper, done }
C._state = state
local last = 0

local function isSecret(v) return ns.Tracker.IsSecret(v) end

-- The player's helpful auras: list of { name, expires } (nil when they cannot be read).
local function playerBuffs()
    if not (C_UnitAuras and C_UnitAuras.GetAuraDataByIndex) then return nil end
    local list = {}
    for i = 1, 40 do
        local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex, "player", i, "HELPFUL")
        if not ok then return nil end
        if not aura then break end
        local n = aura.name
        if n ~= nil and not isSecret(n) and type(n) == "string" then
            local e = aura.expirationTime
            if e ~= nil and (isSecret(e) or type(e) ~= "number" or e <= 0) then e = nil end
            list[#list + 1] = { name = n, expires = e }
        else
            list.hidden = true -- a buff whose name the game hides now: an absent one cannot be told
        end
    end
    return list
end

-- The buff of this totem, if present. It is named like the totem without the word "Totem" in every
-- language ("Strength of Earth Totem" -> "Strength of Earth", "Totem der Erdstärke" -> "Erdstärke").
local function totemBuff(totemName, buffs)
    if not totemName then return nil end
    for _, b in ipairs(buffs) do
        if #b.name >= 4 and b.name ~= totemName and totemName:find(b.name, 1, true) then return b end
    end
    return nil
end
C._totemBuff = totemBuff

-- For the recording: does the player have this totem's buff now? true / false / nil (cannot be read), and the
-- seconds left of it.
function C.HasBuff(totemName)
    local buffs = totemName and playerBuffs()
    if not buffs then return nil end
    local b = totemBuff(totemName, buffs)
    if not b and buffs.hidden then return nil end
    return b ~= nil, b and b.expires and b.expires - GetTime() or nil
end

function C.Reset() for k in pairs(state) do state[k] = nil end end

local function note(kind, key, d)
    if ns.Recorder then ns.Recorder.Event(kind, key, math.floor(d * 10 + 0.5) / 10) end
end

-- Called from the ground update loop. pn/pw: player position (yards), map: current map.
function C.Update(pn, pw, map)
    local db = ns.db
    if not (db and db.ground and db.ground.radiusCheck) then return end
    local now = GetTime()
    if now - last < STEP then return end
    last = now
    if InCombatLockdown and InCombatLockdown() then return end
    if UnitIsDeadOrGhost and UnitIsDeadOrGhost("player") then return end
    local buffs
    for _, reg in pairs(ns.Tracker.active) do
        -- after Totemic Call the place is our estimate, not a cast we saw: nothing is measured from it
        if not reg.test and not reg.area and not reg.moved and reg.n and reg.map == map and reg.key and reg.name
            and now - (reg.created or now) >= MIN_AGE
            and (not reg.expires or reg.expires - now > END_GUARD)
            and not (state[reg.key] and state[reg.key].done) then
            -- read only when a totem still needs them: with no totem on the ground nothing is read
            if not buffs then
                buffs = playerBuffs()
                if not buffs then return end
            end
            local s = state[reg.key]
            if not s then
                s = { nLower = 0, nUpper = 0 }
                state[reg.key] = s
            end
            if s.reg ~= reg then
                -- a new totem (recast or replaced): its buff history starts fresh
                s.reg, s.had, s.expires = reg, nil, nil
            end
            if not s.done then
                local d = math.sqrt((reg.n - pn) ^ 2 + (reg.w - pw) ^ 2)
                local b = totemBuff(reg.name, buffs)
                if b then
                    local renewed = b.expires and s.expires and b.expires > s.expires + 0.05
                    if s.had == false or renewed then
                        s.lower = math.max(s.lower or 0, d)
                        s.nLower = s.nLower + 1
                        note("radiusIn", reg.key, d)
                    end
                    s.expires = b.expires
                elseif s.had then
                    if not s.upper or d < s.upper then s.upper = d end
                    s.nUpper = s.nUpper + 1
                    s.expires = nil
                    note("radiusOut", reg.key, d)
                end
                s.had = b ~= nil
                C.Conclude(reg, s)
            end
        end
    end
end

-- Enough evidence? Then measure, maybe correct, and say so once.
function C.Conclude(reg, s)
    if s.nLower < MIN_EACH or s.nUpper < MIN_EACH or not s.lower or not s.upper then return end
    if s.lower > s.upper + 0.5 then
        -- contradictory (another Shaman's totem, or the totem position estimate is off): start over
        note("radiusReset", reg.key, s.lower - s.upper)
        s.lower, s.upper, s.nLower, s.nUpper = nil, nil, 0, 0
        return
    end
    if s.upper - s.lower > MAX_SPREAD then return end
    local measured = math.floor((s.lower + s.upper) / 2 + 0.5)
    s.done = true
    local db = ns.db
    db.learnedRadii = db.learnedRadii or {}
    local tbl = ns.TOTEMS_BY_KEY and ns.TOTEMS_BY_KEY[reg.key] and ns.TOTEMS_BY_KEY[reg.key].radius
    local base = tbl or reg.radius or 0
    local L = ns.L
    if math.abs(measured - base) >= MIN_DIFF then
        db.learnedRadii[reg.key] = measured
        if ns.Dev and db.radii[reg.key] then
            ns.Notify(string.format(L.RADIUS_MEASURED_CUSTOM, ns.Tracker.DisplayName(reg), measured, db.radii[reg.key]))
        else
            ns.Notify(string.format(L.RADIUS_MEASURED_FIXED, ns.Tracker.DisplayName(reg), measured, base))
            ns.Tracker.RefreshRadii()
        end
    else
        db.learnedRadii[reg.key] = nil
        db.confirmedRadii = db.confirmedRadii or {}
        db.confirmedRadii[reg.key] = base
    end
    if ns.Recorder then
        ns.Recorder.Event("radiusMeasured", reg.key, math.floor(s.lower * 10) / 10,
            math.floor(s.upper * 10) / 10, measured, base)
    end
end

-- "Before the pull" and the pet that went too far. One short line each (Notice.lua), only about what is missing, and
-- only out of a fight for the first one: with all in order there is nothing on the screen. Off by default.
local _, ns = ...
local P = {}
ns.Ready = P

P.EVERY = 0.5      -- s between two looks
P.AMMO = 200       -- below this the ammo is about to end
P.PET_FAR = 40     -- yd
P.PET_HURT = 0.7   -- of its health: below this being out of reach of your heal matters
P.PET_WAIT = 1.5   -- s: pets run there and back all the time

local function secret(v) return ns.Tracker.IsSecret(v) end
local function ask(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b = pcall(fn, ...)
    if not ok or secret(a) then return nil end
    return a, not secret(b) and b or nil
end
local function knows(ids) return ns.Tracker.Knows(ids) end
local function icon(id) return ask(C_Spell and C_Spell.GetSpellTexture, id) or 134400 end

-- Is one of these spells on you? By name too, so that every rank counts. nil: the game does not tell.
local function wearing(ids)
    local get = C_UnitAuras and C_UnitAuras.GetAuraDataByIndex
    if not get then return nil end
    local want = {}
    for _, id in ipairs(ids) do
        want[id] = true
        local name = ask(C_Spell and C_Spell.GetSpellName, id)
        if name then want[name] = true end
    end
    for i = 1, 60 do
        local ok, a = pcall(get, "player", i, "HELPFUL")
        if not ok or secret(a) then return nil end
        if a == nil then return false end
        if secret(a.spellId) or secret(a.name) then return nil end
        if want[a.spellId] or want[a.name] then return true end
    end
    return false
end

local function carries(items)
    local count = C_Item and C_Item.GetItemCount or GetItemCount
    if not count then return nil end
    for _, id in ipairs(items) do
        local n = ask(count, id)
        if n == nil then return nil end
        if n > 0 then return true end
    end
    return false
end

local function slot(name)
    return ask(C_PaperDollInfo and C_PaperDollInfo.GetInventorySlotInfo or GetInventorySlotInfo, name)
end

-- Arrows or bullets of the bow, crossbow or gun in the hand: how many, or nil (another weapon, or not known).
local function ammo()
    local ranged, at = slot("RangedSlot"), slot("AmmoSlot")
    local weapon = ranged and ask(GetInventoryItemID, "player", ranged)
    if not (weapon and at and C_Item and C_Item.GetItemInfoInstant) then return nil end
    local ok, _, _, _, _, _, kind, sub = pcall(C_Item.GetItemInfoInstant, weapon)
    if not ok or kind ~= 2 or not (sub == 2 or sub == 3 or sub == 18) then return nil end
    if not ask(GetInventoryItemID, "player", at) then return 0 end
    return ask(GetInventoryItemCount, "player", at)
end

local function petMood()
    if not ask(UnitExists, "pet") then return nil end
    local _, hunters = ask(HasPetUI)
    if not hunters then return nil end
    if ask(UnitIsDead, "pet") then return "dead" end
    return ask(C_PetInfo and C_PetInfo.GetPetHappiness or GetPetHappiness)
end

-- What is missing before the pull: a list of { icon, text }.
function P.Missing()
    local L, B, out = ns.L, ns.BEFORE_PULL, {}
    local function add(id, text) out[#out + 1] = { icon = icon(id), text = text } end
    local class = ns.Tracker.Class()
    if class == "HUNTER" then
        if knows(B.aspects) and wearing(B.aspects) == false then add(13165, L.PULL_ASPECT) end
        local left = ammo()
        if left == 0 then add(75, L.PULL_NO_AMMO)
        elseif left and left < P.AMMO then add(75, string.format(L.PULL_AMMO, left)) end
        local mood = petMood()
        if mood == "dead" then add(982, L.PULL_PET_DEAD)
        elseif mood == 1 then add(6991, L.PULL_PET_ANGRY)
        elseif mood == 2 then add(6991, L.PULL_PET_FINE) end
    elseif class == "MAGE" then
        if knows(B.armors) and wearing(B.armors) == false then add(168, L.PULL_ARMOR) end
        if knows(B.gems.spells) and carries(B.gems.items) == false then add(759, L.PULL_GEM) end
        if knows(B.water.spells) and carries(B.water.items) == false then add(5504, L.PULL_WATER) end
        if knows(B.food.spells) and carries(B.food.items) == false then add(587, L.PULL_FOOD) end
    end
    return out
end

-- Not in a town, on a mount, on a flight or as a ghost: no pull there.
local function resting()
    return ask(IsResting) or ask(IsMounted) or ask(UnitOnTaxi, "player") or ask(UnitIsDeadOrGhost, "player")
end

local function before()
    if InCombatLockdown() or resting() then return nil end
    local list = P.Missing()
    if not list[1] then return nil end
    local text = {}
    for i, one in ipairs(list) do text[i] = one.text end
    return string.format(ns.L.PULL_LINE, table.concat(text, ", ")), list[1].icon
end

-- ===== The pet =====
local farSince = nil
local function hurt()
    local now, max = ask(UnitHealth, "pet"), ask(UnitHealthMax, "pet")
    if not now or not max or max <= 0 then return InCombatLockdown() end -- hidden by the game: a fight is enough
    return now / max < P.PET_HURT
end

local function coordinate(v)
    return not secret(v) and type(v) == "number" and math.abs(v) < math.huge
end

local function petFar()
    local heals = ns.PET_HEALS[ns.Tracker.Class() or ""]
    if not heals or not ask(UnitExists, "pet") or ask(UnitIsDead, "pet") or resting() then return nil end
    local heal = knows(heals)
    local n, w, map = ns.Tracker.PlayerPosition()
    if n and not ns.Instance.Kind() then
        local ok, pn, pw, _, pmap = pcall(UnitPosition, "pet")
        if ok and coordinate(pn) and coordinate(pw) and not secret(pmap) and pmap == map then
            local far = math.sqrt((pn - n) ^ 2 + (pw - w) ^ 2)
            if far > P.PET_FAR then return string.format(ns.L.PET_FAR, math.floor(far + 0.5)), heal or heals[1] end
        end
    end
    if heal and hurt() and ask(C_Spell and C_Spell.IsSpellInRange, heal, "pet") == false then return ns.L.PET_NO_HEAL, heal end
    return nil
end

function P.Tick()
    local h = ns.db and ns.db.helps or {}
    local text, picture
    if h.ready then text, picture = before() end
    ns.Notice.Set("ready", 1, picture, text)
    local far, id
    if h.petFar then far, id = petFar() end
    if far then farSince = farSince or GetTime() else farSince = nil end
    if farSince and GetTime() - farSince < P.PET_WAIT then far = nil end
    ns.Notice.Set("pet", 2, far and icon(id), far)
end

function P.Init()
    if not (C_Timer and C_Timer.NewTicker) or P.ticker then return end
    local class = ns.Tracker.Class()
    if class and class ~= "MAGE" and not ns.PET_HEALS[class] then return end
    P.ticker = C_Timer.NewTicker(P.EVERY, function() ns.Safe("ready", P.Tick) end)
end

-- AoE King: cleansing totems warning (0.4.30, 2026-12-14).
-- Shows the right totem's icon and a short line at the top of the screen when it would help:
--   Tremor Totem            fear, charm, sleep
--   Poison Cleansing Totem  poison
--   Disease Cleansing Totem disease
-- (No Shaman totem removes curses: those are left alone.)
--
-- What it can know on Forever: the game hides much of the combat state from addons ("secret values"; inside
-- dungeons even the names of the mobs). Every read here is guarded and anything that comes back secret is
-- simply not used. Three sources, in this order:
--   1. you or your party carry a poison or disease the game lets us read (dispel type of the debuff);
--   2. you are feared, charmed or asleep (the game's loss-of-control data, when readable);
--   3. an enemy near you (target, mouseover, enemy nameplates) whose name is known to fear, poison or
--      sicken: the built-in list (A.KNOWN) or what this addon learned on your account (AoEKingDB.threats).
-- Learning: when 1 or 2 happens and your target is an enemy whose name can be read, that name is counted;
-- from the second time on it warns before the pull.
local _, ns = ...
local A = {}
ns.Advisor = A
local L = ns.L

A.NEEDS = {
    fear = { key = "tremor", spell = 8143, order = 1 },
    poison = { key = "poisonclean", spell = 8166, order = 2 },
    disease = { key = "diseaseclean", spell = 8170, order = 3 },
}
-- loss-of-control types the Tremor Totem removes
local LOC_FEAR = { FEAR = true, FEAR_MECHANIC = true, CHARM = true, POSSESS = true, SLEEP = true }
local DISPEL = { Poison = "poison", Disease = "disease" }
local LEARN_AFTER = 2 -- times a name is seen with the effect before it warns on its own

-- Built-in list: [enemy name] = { fear = true, poison = true, disease = true }. Kept empty until the in-game
-- tests show what Forever lets an addon read (names are hidden in dungeons); learned names fill the gap.
A.KNOWN = {}

local function secret(v) return issecretvalue ~= nil and issecretvalue(v) end
local function readable(v) return v ~= nil and not secret(v) end
local function cfg() return ns.db and ns.db.advisor or {} end

-- ===== What the game lets us read ==========================================
local PARTY = { "player", "party1", "party2", "party3", "party4" }
local function debuffs(unit, found)
    if not (C_UnitAuras and C_UnitAuras.GetAuraDataByIndex) then return end
    if unit ~= "player" and not (UnitExists and UnitExists(unit)) then return end
    for i = 1, 40 do
        local ok, a = pcall(C_UnitAuras.GetAuraDataByIndex, unit, i, "HARMFUL")
        if not ok or a == nil or secret(a) then return end
        local kind = readable(a.dispelName) and DISPEL[a.dispelName]
        if kind and not found[kind] then
            local who = unit == "player" and L.ADVISOR_ON_YOU or (readable(UnitName(unit)) and UnitName(unit)) or "?"
            found[kind] = { who = who, aura = readable(a.name) and a.name or nil, from = "aura" }
        end
    end
end

local function lossOfControl(found)
    local C = C_LossOfControl
    if not (C and C.GetActiveLossOfControlDataCount and C.GetActiveLossOfControlData) then return end
    local ok, n = pcall(C.GetActiveLossOfControlDataCount)
    if not ok or not readable(n) then return end
    for i = 1, n do
        local ok2, d = pcall(C.GetActiveLossOfControlData, i)
        if ok2 and readable(d) and readable(d.locType) and LOC_FEAR[d.locType] then
            found.fear = found.fear or { who = L.ADVISOR_ON_YOU, from = "loc" }
            return
        end
    end
end

-- what is known about an enemy's name
function A.Lookup(name)
    if not readable(name) or name == "" then return nil end
    local k = A.KNOWN[name]
    local learned = AoEKingDB and AoEKingDB.threats and AoEKingDB.threats[name]
    local out
    for kind in pairs(A.NEEDS) do
        if (k and k[kind]) or (learned and (learned[kind] or 0) >= LEARN_AFTER) then
            out = out or {}
            out[kind] = true
        end
    end
    return out
end

local function enemyUnits()
    local list = { "target", "mouseover", "focus" }
    for i = 1, 40 do list[#list + 1] = "nameplate" .. i end
    return list
end
local ENEMY_UNITS = enemyUnits()

local function nearbyEnemies(found)
    for _, u in ipairs(ENEMY_UNITS) do
        if UnitExists and UnitExists(u) then
            local okA, hostile = pcall(UnitCanAttack, "player", u)
            if okA and readable(hostile) and hostile then
                local name = UnitName(u)
                local known = A.Lookup(name)
                if known then
                    for kind in pairs(known) do
                        if not found[kind] then found[kind] = { who = name, from = "name" } end
                    end
                end
            end
        end
    end
end

-- The list lives in the saved file: when it is full, the enemy seen the fewest times makes room.
A.MAX_THREATS = 200
local function makeRoom(threats)
    local n, least, lowest = 0, nil, nil
    for name, kinds in pairs(threats) do
        local sum = 0
        for _, c in pairs(kinds) do sum = sum + (tonumber(c) or 0) end
        n = n + 1
        if not lowest or sum < lowest then least, lowest = name, sum end
    end
    if n >= A.MAX_THREATS and least then threats[least] = nil end
end

-- the enemy you are fighting gets the credit (only when its name can be read; never another player)
local function learn(found)
    if not (UnitExists and UnitExists("target")) then return end
    local okA, hostile = pcall(UnitCanAttack, "player", "target")
    if not (okA and readable(hostile) and hostile) then return end
    if UnitIsPlayer then
        local okP, player = pcall(UnitIsPlayer, "target")
        if not (okP and readable(player)) or player then return end
    end
    local name = UnitName("target")
    if not readable(name) or name == "" then return end
    AoEKingDB.threats = AoEKingDB.threats or {}
    A.seen = A.seen or {}
    for kind, f in pairs(found) do
        if f.from ~= "name" then
            -- one count per effect landing, not per check
            local tag = name .. "|" .. kind
            if not A.seen[tag] then
                A.seen[tag] = true
                if not AoEKingDB.threats[name] then makeRoom(AoEKingDB.threats) end
                local t = AoEKingDB.threats[name] or {}
                t[kind] = (t[kind] or 0) + 1
                AoEKingDB.threats[name] = t
            end
        end
    end
end

local function knows(spell)
    if IsPlayerSpell then
        local ok, v = pcall(IsPlayerSpell, spell)
        if ok and readable(v) then return v end
    end
    if IsSpellKnown then
        local ok, v = pcall(IsSpellKnown, spell)
        if ok and readable(v) then return v end
    end
    return true
end

local function totemUp(key)
    for _, reg in pairs(ns.Tracker.active) do
        if reg.key == key and not reg.test then return true end
    end
    return false
end

-- The warning to show now: kind ("fear" | "poison" | "disease") and who, or nil.
function A.Evaluate()
    local found = {}
    for _, u in ipairs(PARTY) do debuffs(u, found) end
    lossOfControl(found)
    if next(found) then learn(found) else A.seen = nil end
    nearbyEnemies(found)
    local best, bestWho
    for kind, f in pairs(found) do
        local need = A.NEEDS[kind]
        if knows(need.spell) and not totemUp(need.key) then
            if not best or need.order < A.NEEDS[best].order then best, bestWho = kind, f.who end
        end
    end
    return best, bestWho
end

-- ===== The warning on screen ===============================================
local frame
local function spellIcon(id)
    if C_Spell and C_Spell.GetSpellTexture then
        local ok, t = pcall(C_Spell.GetSpellTexture, id)
        if ok and readable(t) then return t end
    end
    return "Interface\\Icons\\Spell_Nature_TremorTotem"
end
local function savePoint()
    local p, _, rp, x, y = frame:GetPoint()
    ns.db.advisor.point = { p or "TOP", rp or "TOP", x or 0, y or -150 }
end

local function create()
    frame = CreateFrame("Frame", "AoEKingAdvisor", UIParent)
    frame:SetSize(400, 46)
    frame:SetFrameStrata("HIGH")
    local pt = cfg().point
    frame:SetPoint(pt and pt[1] or "TOP", UIParent, pt and pt[2] or "TOP", pt and pt[3] or 0, pt and pt[4] or -150)
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() savePoint() end)
    frame.bg = frame:CreateTexture(nil, "BACKGROUND")
    frame.bg:SetAllPoints(frame)
    frame.bg:SetColorTexture(0, 0, 0, 0.45)
    frame.icon = frame:CreateTexture(nil, "ARTWORK")
    frame.icon:SetSize(38, 38)
    frame.icon:SetPoint("LEFT", 4, 0)
    frame.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    frame.text = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    frame.text:SetPoint("TOPLEFT", frame.icon, "TOPRIGHT", 8, -2)
    frame.text:SetJustifyH("LEFT")
    frame.sub = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    frame.sub:SetPoint("TOPLEFT", frame.text, "BOTTOMLEFT", 0, -3)
    frame.sub:SetJustifyH("LEFT")
    frame:EnableMouse(false)
    frame:Hide()
end

local shown -- kind on screen
function A.Show(kind, who)
    if not frame then create() end
    local need = A.NEEDS[kind]
    frame.icon:SetTexture(spellIcon(need.spell))
    frame.text:SetText(L.TOTEM_NAMES[need.key] or ("#" .. need.spell))
    frame.sub:SetText(string.format(L.ADVISOR_WHY[kind], who or "?"))
    if kind ~= shown and cfg().sound and PlaySound then
        pcall(PlaySound, (SOUNDKIT and SOUNDKIT.RAID_WARNING) or 8959)
    end
    shown = kind
    frame:Show()
end

function A.Hide()
    shown = nil
    if frame and not A.unlocked then frame:Hide() end
end

-- Move it: a sample stays on screen and can be dragged until locked again
function A.SetUnlocked(on)
    if not frame then create() end
    A.unlocked = on and true or false
    frame:EnableMouse(A.unlocked)
    if A.unlocked then
        A.Show("fear", L.ADVISOR_SAMPLE)
    else
        savePoint()
        A.Hide()
        A.Update()
    end
end

local isShaman
function A.Update()
    if A.unlocked then return end
    if not cfg().enabled or not isShaman then A.Hide() return end
    local kind, who = A.Evaluate()
    if kind then A.Show(kind, who) else A.Hide() end
end

function A.Init()
    local _, class = UnitClass("player")
    isShaman = class == "SHAMAN"
    if not isShaman then return end
    if C_Timer and C_Timer.NewTicker then
        C_Timer.NewTicker(0.5, function() ns.Safe("advisor", A.Update) end)
    end
end

A._frame = function() return frame end

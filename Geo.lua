-- AoE King: pure geometry (no game calls, testable outside WoW).
--
-- World coordinates (UnitPosition): 1st value grows to the NORTH,
-- 2nd value grows to the WEST (same convention as HereBeDragons).
-- GetPlayerFacing: 0 = north, grows counter-clockwise (pi/2 = west).
-- Radar screen: positive x = right, positive y = up.
local _, ns = ...
local Geo = {}
ns.Geo = Geo

local cos, sin, sqrt = math.cos, math.sin, math.sqrt

-- Distance in yards between two world points.
function Geo.Distance(n1, w1, n2, w2)
    local dn, dw = n2 - n1, w2 - w1
    return sqrt(dn * dn + dw * dw)
end

-- Converts a world offset (north, west) to radar screen space.
-- rotate=true: the character's front points up.
-- rotate=false (or no facing): north points up.
function Geo.ToScreen(dn, dw, facing, rotate)
    if rotate and facing then
        local c, s = cos(facing), sin(facing)
        local forward = dn * c + dw * s
        local left = -dn * s + dw * c
        return -left, forward
    end
    return -dw, dn
end

-- Point d yards ahead of the character (used by test mode).
function Geo.Ahead(n, w, facing, d, angle)
    local a = (facing or 0) + (angle or 0)
    return n + d * cos(a), w + d * sin(a)
end

-- Computes how each area is drawn on the radar.
-- records: list of { id, n, w, map, radius }
-- returns a list of { id, x, y, diameter, inside, dist, visible }
function Geo.Layout(records, pn, pw, map, facing, rotate, size, range)
    local out = {}
    local ppy = (size / 2) / range -- pixels per yard
    for i = 1, #records do
        local r = records[i]
        local item = { id = r.id, visible = false }
        if r.n and pn and r.map == map then
            local dn, dw = r.n - pn, r.w - pw
            local sx, sy = Geo.ToScreen(dn, dw, facing, rotate)
            local dist = sqrt(dn * dn + dw * dw)
            item.x, item.y = sx * ppy, sy * ppy
            item.dist = dist
            item.diameter = math.max((r.radius or 0) * 2 * ppy, 0)
            item.inside = (r.radius or 0) > 0 and dist <= r.radius
            item.visible = true
        end
        out[i] = item
    end
    return out, ppy
end

-- Some spell descriptions swap the stat bonus and radius placeholders.
-- Match the base bonus by rank to handle either order, including boosted stats.
local statPatterns = ns.StatRadiusPatterns or {}
local SWAPPED_STAT = {
    [8075] = 7,  [8160] = 14, [8161] = 25, [10442] = 42, [25361] = 53,
    [8835] = 49, [10627] = 77, [25359] = 89,
}
local SWAPPED_VALUES = {}
for _, v in pairs(SWAPPED_STAT) do SWAPPED_VALUES[v] = true end

local function inStatRange(v, stat)
    return v and stat and v >= stat and v <= math.ceil(stat * 1.16)
end

-- Radius read from the spell text.
function Geo.RadiusFromText(text, spellID)
    if type(text) ~= "string" then return nil end
    -- Spell text stays in the client language. Normalize nonbreaking spaces before matching units.
    local t = text:lower():gsub("\194\160", " "):gsub("\226\128\175", " ") .. " "
    local a, b
    for _, pattern in ipairs(statPatterns) do
        a, b = t:match(pattern)
        if a then break end
    end
    if a and b then
        local na = tonumber((a:gsub(",", ".")))
        local nb = tonumber((b:gsub(",", ".")))
        local stat = spellID and SWAPPED_STAT[spellID]
        if stat then
            if nb == stat and na ~= stat and na and na > 0 and na <= 100 then return na end
            if na == stat and nb ~= stat and nb and nb > 0 and nb <= 100 then return nb end
            if inStatRange(nb, stat) and not inStatRange(na, stat) and na and na > 0 and na <= 100 then return na end
            if inStatRange(na, stat) and not inStatRange(nb, stat) and nb and nb > 0 and nb <= 100 then return nb end
        elseif not spellID and SWAPPED_VALUES[nb] and not SWAPPED_VALUES[na] and na and na > 0 and na <= 100 then
            return na
        end
    end
    local v = t:match("within (%d+) yards?")
        or t:match("(%d+) yards?")
        or (ns.LocalYardPattern and t:match(ns.LocalYardPattern))
        or t:match("(%d+) metros?")
        or t:match("(%d+) metern?")
        or t:match("(%d+) mètres?[%s%.,;:!%)]")
        or t:match("(%d+) метров[%s%.,;:!%)]")
        or t:match("(%d+) метр[%s%.,;:!%)]")
        or t:match("(%d+) метра[%s%.,;:!%)]")
        or t:match("(%d+) ?м[%s%.,;:!%)]")
        or t:match("(%d+) ?m[%s%.,;:!%)]")
    v = tonumber(v)
    if v and v > 0 and v <= 100 then return v end
    return nil
end

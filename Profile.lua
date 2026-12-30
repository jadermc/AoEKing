-- AoE King: per-character profiles and settings export/import as text.
--
-- AoEKingDB = { version, profiles = { ["Name - Realm"] = {settings} }, log = {} }
-- The exported text is "AOEK2:" + key=value pairs separated by ";" (no executable code).
local _, ns = ...
local P = {}
ns.Profile = P

local function copy(v)
    if type(v) ~= "table" then return v end
    local t = {}
    for k, x in pairs(v) do t[k] = copy(x) end
    return t
end
P.Copy = copy

-- Fills in what is missing without erasing what the player changed.
local function merge(dest, defaults)
    for k, v in pairs(defaults) do
        if dest[k] == nil then
            dest[k] = copy(v)
        elseif type(v) == "table" and type(dest[k]) == "table" and k ~= "radii" and k ~= "learnedRadii"
            and k ~= "confirmedRadii" and k ~= "totemColors" then
            merge(dest[k], v)
        end
    end
end
P.Merge = merge

local function readable(value)
    if ns.Tracker and ns.Tracker.IsSecret(value) then return nil end
    if type(value) == "string" and value:find("%S") then return value end
end

function P.Key()
    local name = readable(UnitName and UnitName("player")) or "?"
    local prefix = name .. " - "
    -- Keep established display-name keys. Forever sometimes returns an empty realm.
    local realm = readable(GetRealmName and GetRealmName())
        or readable(GetNormalizedRealmName and GetNormalizedRealmName())
    return prefix .. (realm or ""), prefix
end

local function adoptLegacyProfile(profiles, key, prefix)
    if profiles[key] or key == prefix or type(profiles[prefix]) ~= "table" then return end
    -- If any realm already has a profile for this name, the old entry is ambiguous.
    -- Keep the original untouched and never seed a second realm with the same settings.
    for existing in pairs(profiles) do
        if type(existing) == "string" and existing ~= prefix and existing:sub(1, #prefix) == prefix then return end
    end
    profiles[key] = copy(profiles[prefix])
end

-- v0.3 saved its settings with Portuguese keys; rename them once.
local OLD_KEYS = {
    ["perfis"] = "profiles", ["ativo"] = "enabled", ["soComTotem"] = "onlyWithTotem", ["travado"] = "locked", ["girar"] = "rotate",
    ["grupo"] = "group", ["legenda"] = "legend", ["tamanho"] = "size", ["alcance"] = "range", ["fundo"] = "background",
    ["preenchimento"] = "fill", ["escalaLegenda"] = "legendScale", ["ponto"] = "point", ["relPonto"] = "relPoint",
    ["cores"] = "colors", ["raios"] = "radii", ["chao"] = "ground", ["autoPlacas"] = "autoPlates",
    ["autoCalibrar"] = "autoCalibrate", ["suavizar"] = "smooth", ["semPlaca"] = "keepWithoutPlate", ["estimar"] = "estimate",
    ["inclinacao"] = "tilt", ["alturaPlaca"] = "plateHeight", ["alturaCamera"] = "cameraHeight", ["opacidade"] = "opacity",
    ["anel"] = "outline", ["iconeCentro"] = "centerIcon", ["tempo"] = "timer", ["contador"] = "counter", ["outros"] = "others",
    ["corOutros"] = "othersColor", ["inimigos"] = "enemies", ["corInimigos"] = "enemiesColor", ["circuloProprio"] = "selfCircle",
    ["raioProprio"] = "selfRadius", ["corProprio"] = "selfColor", ["duracaoMarca"] = "markDuration", ["raioMarca"] = "markRadius",
    ["corMarca"] = "markColor", ["cvarsOriginais"] = "savedCVars", ["minimapa"] = "minimap",
}
local DROPPED = { ["ajuste"] = true, ["estilo"] = true, ["marcador"] = true, ["spriteCentral"] = true, ["radiusScale"] = true }

local function renameKeys(t, insideRadii)
    if type(t) ~= "table" then return t end
    local out = {}
    for k, v in pairs(t) do
        if not DROPPED[k] then
            local nk = (not insideRadii and OLD_KEYS[k]) or k
            out[nk] = renameKeys(v, nk == "radii" or insideRadii)
        end
    end
    return out
end
P.RenameKeys = renameKeys

-- Snaps a free opacity value to the nearest named level.
function P.SnapOpacity(v, old)
    if type(v) ~= "number" or v ~= v then return ns.DEFAULTS.ground.opacity end
    local best, bestD = ns.OPACITY_LEVELS[#ns.OPACITY_LEVELS].value, math.huge
    for i, o in ipairs(ns.OPACITY_LEVELS) do
        -- A saved Light/Medium/High/Very high choice used to mean 2/3/4/5.
        local d = math.abs(v - (old and (i + 1) / 100 or o.value))
        if d < bestD then best, bestD = o.value, d end
    end
    return best
end

function P.Init()
    if type(AoEKingDB) ~= "table" then AoEKingDB = {} end
    if AoEKingDB["perfis"] then AoEKingDB = renameKeys(AoEKingDB) end
    local db = AoEKingDB
    local from = db.version or 0
    db.version = math.max(13, from)
    db.profiles = db.profiles or {}
    db.log = db.log or {}
    if ns.version and db.lastVersion ~= ns.version then
        db.log = {}
        db.lastVersion = ns.version
    end
    if from < 5 then
        -- 0.4.1: the facing estimate glued areas to the screen; off for everyone once
        for _, prof in pairs(db.profiles) do
            if type(prof) == "table" and type(prof.ground) == "table" then prof.ground.estimate = false end
        end
    end
    if from < 8 then
        -- 0.5.0: the camera comes from the game's navigation marker; the manual camera knobs are gone
        for _, prof in pairs(db.profiles) do
            if type(prof) == "table" and type(prof.ground) == "table" then
                prof.ground.fovHorizontal = nil
                prof.ground.cameraHeight = nil -- back to the default
            end
        end
    end
    if from < 9 then
        -- 0.5.0: the circle around the player and the manual marks were removed
        for _, prof in pairs(db.profiles) do
            if type(prof) == "table" and type(prof.ground) == "table" then
                prof.ground.selfCircle, prof.ground.selfRadius, prof.ground.selfColor = nil, nil, nil
                -- manual marks and the calibration assistant were removed too
                prof.ground.markDuration, prof.ground.markRadius, prof.ground.markColor = nil, nil, nil
            end
        end
    end
    if from < 10 then
        -- 0.4.25: the totem's icon as the area's fill was a test (01:08); 08:59: neutral color only,
        -- never the icon. The option is gone, and so is what the test left in the saved settings.
        for _, prof in pairs(db.profiles) do
            if type(prof) == "table" and type(prof.ground) == "table" then
                prof.ground.discTexture, prof.ground.iconOpacity = nil, nil
            end
        end
    end
    if from < 11 then
        -- 0.4.30: totem sizes and per-totem colors are no longer set by hand (2026-12-14): the addon
        -- reads each area from the spell, and the circles take the element colors. What was set goes.
        for _, prof in pairs(db.profiles) do
            if type(prof) == "table" then prof.radii, prof.totemColors = {}, {} end
        end
    end
    if from < 12 then
        -- Release prep: turn off automatic diagnostic recording for existing profiles, remove old
        -- automatic captures, and migrate legacy "always" pin anchor to the accurate "fixed" mode.
        for _, prof in pairs(db.profiles) do
            if type(prof) == "table" and type(prof.ground) == "table" then
                prof.ground.autoRecord = false
                if prof.ground.navAnchor == "always" then prof.ground.navAnchor = "fixed" end
            end
        end
        if type(db.diag) == "table" and db.diag.auto == true then db.diag = nil end
    end
    if from < 7 then
        -- 0.4.5: nameplateOtherAtBase does not move friendly totem plates (the player's screenshot):
        -- the area was centred on a plate above the totem's head. Off once for everyone.
        for _, prof in pairs(db.profiles) do
            if type(prof) == "table" and type(prof.ground) == "table" then prof.ground.platesAtBase = false end
        end
    end
    if from < 6 then
        -- 0.5.0 beta: other Shamans' and enemy totems are experimental, off until turned on
        for _, prof in pairs(db.profiles) do
            if type(prof) == "table" and type(prof.ground) == "table" then
                prof.ground.others, prof.ground.enemies = false, false
            end
        end
    end
    if from < 13 then
        for _, prof in pairs(db.profiles) do
            if type(prof) == "table" then
                prof.fill, prof.background = nil, nil
                local g = prof.ground
                if type(g) == "table" then
                    g.opacity = P.SnapOpacity(g.opacity, true)
                    g.outline, g.plateFill, g.fill = nil, nil, nil
                    -- its setting left the window, and an aimed circle needs the marker
                    g.navAnchor = "fixed"
                end
            end
        end
    end
    local key, prefix = P.Key()
    adoptLegacyProfile(db.profiles, key, prefix)
    db.profiles[key] = db.profiles[key] or {}
    merge(db.profiles[key], ns.DEFAULTS)
    ns.db = db.profiles[key]
    ns.db.ground.opacity = P.SnapOpacity(ns.db.ground.opacity)
    ns.log = db.log
    ns.profileKey = key
end

function P.Restore()
    local key = ns.profileKey or P.Key()
    local old = AoEKingDB.profiles[key] or {}
    local cv = old.ground and old.ground.savedCVars
    local fresh = {}
    merge(fresh, ns.DEFAULTS)
    fresh.ground.savedCVars = cv -- so the nameplates can still be restored as they were
    AoEKingDB.profiles[key] = fresh
    ns.db = fresh
end

-- ---- export / import ----
local NOT_EXPORTED = { savedCVars = true, pos = true, minimap = true, learnedRadii = true, confirmedRadii = true }

-- Older local settings stay intact, but a shared player profile must not
-- enable options that can only be adjusted in the development build.
local DEV_GROUND = { showDevTools = true, autoRecord = true, navAnchor = true }
local function flatten(t, prefix, out)
    local keys = {}
    for k in pairs(t) do keys[#keys + 1] = k end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    for _, k in ipairs(keys) do
        local v = t[k]
        local private = k == "radii" or k == "totemColors" or (prefix == "ground." and DEV_GROUND[k])
        if not NOT_EXPORTED[k] and (ns.Dev or not private) then
            local name = prefix .. tostring(k)
            if type(v) == "table" then
                local list = #v > 0
                for _, x in ipairs(v) do if type(x) ~= "number" then list = false end end
                if list then
                    local parts = {}
                    for _, x in ipairs(v) do parts[#parts + 1] = string.format("%.3f", x):gsub("0+$", ""):gsub("%.$", "") end
                    out[#out + 1] = name .. "=" .. table.concat(parts, ",")
                else
                    flatten(v, name .. ".", out)
                end
            elseif type(v) == "number" then
                out[#out + 1] = name .. "=" .. (string.format("%.3f", v):gsub("0+$", ""):gsub("%.$", ""))
            elseif type(v) == "boolean" then
                out[#out + 1] = name .. "=" .. (v and "s" or "n")
            elseif type(v) == "string" and not v:find("[;=]") then
                out[#out + 1] = name .. "='" .. v
            end
        end
    end
end

function P.Export()
    local out = {}
    flatten(ns.db, "", out)
    return "AOEK2:edgeLevels=s;" .. table.concat(out, ";")
end

-- Only accepts keys that exist in the defaults (or totem radii) with the same type.
local function expectedType(path)
    if not ns.Dev and (path[1] == "radii" or path[1] == "totemColors"
        or (path[1] == "ground" and DEV_GROUND[path[2]])) then return nil end
    local t = ns.DEFAULTS
    for i, k in ipairs(path) do
        if type(t) ~= "table" then return nil end
        local nextBtn = t[k]
        if nextBtn == nil then nextBtn = t[tonumber(k) or k] end
        if nextBtn == nil then
            if path[1] == "radii" and i == 2 and #path == 2 then return "number" end
            if path[1] == "totemColors" and i == 2 and #path == 2 then return "list" end
            return nil
        end
        t = nextBtn
    end
    if type(t) == "table" then return "list" end
    return type(t)
end

function P.Import(text)
    if type(text) ~= "string" then return false, 0 end
    text = text:gsub("%s", "")
    local body = text:match("^AOEK2:(.*)$")
    if not body then return false, 0 end
    local old = not (";" .. body .. ";"):find(";edgeLevels=s;", 1, true)
    local applied = 0
    for pair in body:gmatch("[^;]+") do
        local key, value = pair:match("^([%w%._]+)=(.*)$")
        if key then
            local path = {}
            for part in key:gmatch("[^%.]+") do path[#path + 1] = part end
            local kind = expectedType(path)
            local v
            if kind == "number" then v = tonumber(value)
            elseif kind == "boolean" then
                if value == "s" or value == "n" then v = value == "s" end
            elseif kind == "string" then v = value:match("^'(.*)$")
            elseif kind == "list" then
                v = {}
                for x in value:gmatch("[^,]+") do v[#v + 1] = tonumber(x) end
                if #v == 0 then v = nil end
            end
            if v ~= nil then
                local t = ns.db
                for i = 1, #path - 1 do
                    local k = path[i]
                    local kk = t[k] ~= nil and k or (tonumber(k) or k)
                    t[kk] = t[kk] or {}
                    t = t[kk]
                end
                local last = path[#path]
                if t[last] == nil and tonumber(last) and t[tonumber(last)] ~= nil then last = tonumber(last) end
                if t == ns.db.ground and last == "opacity" then v = P.SnapOpacity(v, old) end
                t[last] = v
                applied = applied + 1
            end
        end
    end
    return applied > 0, applied
end

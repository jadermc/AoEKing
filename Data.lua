-- AoE King: static data (totems, elements, default profile settings).
local _, ns = ...

-- Elements = the game's totem slots (confirmed on Forever 1.60.1: 1 Fire, 2 Earth, 3 Water, 4 Air).
ns.ELEMENTS = { 1, 2, 3, 4 }

-- Forever 1.60.1 fallback data (reuses Classic IDs + new ranks). radius 0 = totem with no area.
-- dur = fallback duration in seconds (used in combat when the game hides the timer; number or per-ID table).
-- Runtime radii always come dynamically from the spell description by Spell ID when available.
ns.TOTEMS = {}
ns.TOTEMS_BY_KEY = {}

local function add(key, element, radius, dur, ids)
    local keyDur = type(dur) == "table" and dur[ids[#ids]] or dur
    ns.TOTEMS_BY_KEY[key] = { key = key, element = element, radius = radius, dur = keyDur, ids = ids }
    for _, id in ipairs(ids) do
        ns.TOTEMS[id] = { key = key, element = element, radius = radius, dur = type(dur) == "table" and dur[id] or dur }
    end
end

-- Fire
add("searing",      1, 20, { [3599] = 30, [6363] = 35, [6364] = 40, [6365] = 45, [10437] = 50, [10438] = 55 }, { 3599, 6363, 6364, 6365, 10437, 10438 })
add("firenova",     1, 10, 5,   { 1535, 8498, 8499, 11314, 11315 })
add("magma",        1, 8,  20,  { 8190, 10585, 10586, 10587 })
add("frostres",     1, 30, 300, { 8181, 10478, 10479 })
add("flametongue",  1, 30, 300, { 8227, 8249, 10526, 16387 })
-- Earth
add("stoneskin",    2, 30, 300, { 8071, 8154, 8155, 10406, 10407, 10408 })
add("earthbind",    2, 10, 45,  { 2484 })
add("stoneclaw",    2, 8,  15,  { 5730, 6390, 6391, 6392, 10427, 10428 })
add("strength",     2, 30, 300, { 8075, 8160, 8161, 10442, 25361 })
add("tremor",       2, 30, 300, { 8143 })
-- Water
add("healstream",   3, 30, 300, { 5394, 6375, 6377, 10462, 10463 })
add("manaspring",   3, 30, 300, { 5675, 10495, 10496, 10497 })
add("poisonclean",  3, 30, 300, { 8166 })
add("diseaseclean", 3, 30, 300, { 8170 })
add("fireres",      3, 30, 300, { 8184, 10537, 10538 })
add("manatide",     3, 30, 12,  { 16190, 17354, 17359, 1325256 })
-- Air
add("grounding",    4, 0,  45,  { 8177 })
add("natureres",    4, 30, 300, { 10595, 10600, 10601 })
add("windfury",     4, 30, 300, { 8512, 10613, 10614 })
add("sentry",       4, 0,  300, { 6495 })
add("windwall",     4, 30, 300, { 15107, 15111, 15112 })
add("graceofair",   4, 30, 300, { 8835, 10627, 25359 })
add("tranquilair",  4, 30, 300, { 25908 })

ns.DEFAULT_RADIUS = 20

-- Spawn angle of each element relative to the caster's facing (radians, counter-clockwise = left).
ns.SPAWN_ANGLE = {
    [1] = math.rad(45),    -- Fire: front-left
    [2] = math.rad(-45),   -- Earth: front-right
    [3] = math.rad(-135),  -- Water: back-right
    [4] = math.rad(135),   -- Air: back-left
}

-- Fill opacity levels (shown by name only)
ns.OPACITY_LEVELS = {
    { key = "OPACITY_LIGHT", value = 0.02 },
    { key = "OPACITY_MEDIUM", value = 0.03 },
    { key = "OPACITY_HIGH", value = 0.04 },
    { key = "OPACITY_EXTRA", value = 0.05 },
}

-- Default settings of a profile (one per character).
ns.DEFAULTS = {
    enabled = false,        -- top-down radar (optional)
    onlyWithTotem = true,
    locked = true,
    rotate = true,
    group = true,
    legend = true,
    size = 220,
    range = 40,
    background = 0.45,
    fill = 0.22,
    legendScale = 1.0,
    pos = { point = "CENTER", relPoint = "CENTER", x = 260, y = -120 },
    colors = {
        [1] = { 1.00, 0.38, 0.12, 1 },   -- Fire
        [2] = { 0.72, 0.52, 0.25, 1 },   -- Earth
        [3] = { 0.22, 0.62, 1.00, 1 },   -- Water
        [4] = { 0.80, 0.95, 1.00, 1 },   -- Air
    },
    radii = {},
    totemColors = {},      -- per totem (key -> color); missing = the element color
    theme = "forever",     -- settings window: "forever" | "dark" | "caverns"
    learnedRadii = {},     -- measured in game by RadiusCheck (buff in/out); used when no size was set by hand
    confirmedRadii = {},   -- table values the self-test confirmed
    ground = {
        enabled = true,
        autoPlates = true,
        autoCalibrate = true,
        smooth = true,
        keepWithoutPlate = true,  -- no nameplate of mine on screen: keep the last calibration (relative to
                                  -- your facing) until the camera is dragged with the mouse
        holdSeconds = 10,         -- ...for at most this long
        estimate = false,         -- no anchor at all: estimate from your facing (follows the camera!)
        tilt = 35,
        radiusCheck = true,       -- self-test of each totem's real radius from your buff (RadiusCheck.lua)
        autoRecord = false,       -- quiet 120 s recording after each login//reload (Recorder.AutoStart): off by default
        showDevTools = false,     -- hide diagnostic/developer controls in the Shaman tab until enabled
        livePitch = true,         -- read the real camera with SaveView(liveView) (see Ground.LiveCamera)
        liveView = 5,             -- camera view slot used for that (1-5); it holds the current camera
        liveYaw = false,          -- also use the camera yaw (sign not confirmed in game yet)
        liveYawSign = 1,
        spawnOffset = true,   -- totems spawn ~3 yd from the caster at a fixed angle per element
        spawnDistance = 3,
        plateHeight = 2.5,
        platesAtBase = false,     -- nameplates at the units' feet (nameplateOtherAtBase). In game (0.4.4)
                                  -- it did NOT move friendly totem plates: off by default
        plateOffsetPx = 0,        -- fine vertical correction between nameplate center and totem foot
        cameraHeight = 1.8,       -- internal: camera aim point above the feet (not in the menu)
        navAnchor = "fixed",      -- "fixed" (since 0.5.0-beta9 ahead of the player while totems are up, see Camera.lua) | "always" | "free" | "off".
                                  -- The marker's pin shows on the minimap and cannot be hidden. "always"
                                  -- moved it around to measure the camera: the pin trembled (22:57).
                                  -- "fixed" holds it on my totems: the pin stands still (01:19).
        style = "nameplate",      -- "nameplate" (0.4.24, 02:06): the totem's plate stretched and flattened to
                                  -- the area, centered where the game puts the plate (no offset to the ground);
                                  -- "perspective": the circle drawn point by point in perspective (right at
                                  -- every camera angle); "plate": one ellipse texture (0.4.22, wrong when you
                                  -- stand in a big area with the camera low: it went up into the sky)
        hideTotemPlates = true,   -- my totems' nameplates show only the circle (name and bar hidden)
        pinFallback = false,      -- draw at the marker when the totem's plate is not there (floats when you are
                                  -- higher or lower than the totem: off, 09:26)
        plateFill = 0.08,         -- fill of the stretched plate (its ellipse needs some body to be seen)
        navDistance = 15,         -- yards from you for the hidden navigation waypoint (camera direction)
        opacity = 0.04,
        outline = true,
        centerIcon = true,   -- totem icon in the center
        timer = true,         -- time left in the center
        counter = true,      -- how many of the group are inside
        others = false,        -- other Shamans' totems in the party (not in raids)
        othersColor = { 0.72, 0.52, 1.00, 1 },
        enemies = false,      -- enemy totems
        enemiesColor = { 1.00, 0.15, 0.15, 1 },
    },
    minimap = { hide = false, minimapPos = 220 },
    -- 0.4.30: Tremor / Poison Cleansing / Disease Cleansing warning (Advisor.lua)
    advisor = { enabled = true, sound = false },
}

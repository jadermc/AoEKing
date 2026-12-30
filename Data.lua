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

-- Areas that are not totems: they end by time (the game has no slot for them).
-- slot: their place in Tracker.active, after the four of the totems. A new one in the same place takes the old one away.
-- o.family = shares its place with others: one Fire trap and one Frost trap at a time, says the game's text.
-- o.aimed  = lands where the mouse points, not where you are (Aim.lua).
-- o.effect = the ids of what a trap does when it goes off; o.burns = seconds it stays on the ground after that (none: it
--            is gone).
-- o.text   = its size is in the spell's own text, which is read first (T.DefaultRadius).
-- o.off    = comes switched off: each class starts with its main circle only.
-- radius 0 = nothing on the ground has an edge to draw: the icon and the time mark the place.
ns.AREAS = {}          -- [spell] = data
ns.AREAS_OF = {}       -- [class] = list of data, in the order of the window
ns.AREA_SLOTS = { 4 }  -- [1] = the last slot in use
ns.AREA_EFFECTS = {}   -- [spell of a trap going off] = data of the trap
ns.TRAP_SOURCE = {}   -- [effect] = placement spell of that rank
local families = {}
local function area(class, key, radius, dur, ids, o)
    o = o or {}
    local slot = o.family and families[o.family]
    if not slot then
        slot = ns.AREA_SLOTS[1] + 1
        ns.AREA_SLOTS[1] = slot
        if o.family then families[o.family] = slot end
    end
    local d = { class = class, key = key, slot = slot, radius = radius, dur = dur, ids = ids, aimed = o.aimed,
        trap = o.effect and true, burns = o.burns, text = o.text, off = o.off, channel = o.channel }
    ns.AREAS_OF[class] = ns.AREAS_OF[class] or {}
    table.insert(ns.AREAS_OF[class], d)
    for _, id in ipairs(ids) do ns.AREAS[id] = d end
    for i, id in ipairs(o.effect or {}) do
        ns.AREA_EFFECTS[id], ns.TRAP_SOURCE[id] = d, ids[i]
        local ground = o.ground and o.ground[i]
        if ground then ns.AREA_EFFECTS[ground], ns.TRAP_SOURCE[ground] = d, ids[i] end
    end
    return d
end
-- Consecration, ranks 1 to 5: 8 yd for 8 s in the client's own tables (the spell's text has no size).
area("PALADIN", "consecration", 8, 8, { 26573, 20116, 20922, 20923, 20924 })

-- Hunter: a trap waits 60 s for an enemy. Then the fire burns for 20 s and the ice stays for 30 s.
area("HUNTER", "explosivetrap", 10, 60, { 13813, 14316, 14317 },
    { family = "firetrap", effect = { 13812, 14314, 14315 }, ground = { 1334727, 1334724, 1334709 }, burns = 20, text = true })
area("HUNTER", "frosttrap", 10, 60, { 13809 }, { family = "frosttrap", effect = { 13810 }, burns = 30, text = true, off = true })
area("HUNTER", "freezingtrap", 0, 60, { 1499, 14310, 14311 },
    { family = "frosttrap", effect = { 3355, 14308, 14309 }, off = true })
area("HUNTER", "immolationtrap", 0, 60, { 13795, 14302, 14303, 14304, 14305 },
    { family = "firetrap", effect = { 13797, 14298, 14299, 14300, 14301 }, off = true })
area("HUNTER", "volley", 8, 6, { 1510, 14294, 14295 }, { aimed = true, channel = true, text = true, off = true })
area("HUNTER", "flare", 10, 30, { 1543 }, { aimed = true, text = true, off = true })

area("MAGE", "blizzard", 8, 8, { 10, 6141, 8427, 10185, 10186, 10187 }, { aimed = true, channel = true })
area("MAGE", "flamestrike", 5, 8, { 2120, 2121, 8422, 8423, 10215, 10216 }, { aimed = true, off = true })

area("WARLOCK", "rainoffire", 8, 8, { 5740, 6219, 11677, 11678 }, { aimed = true, channel = true })
area("WARLOCK", "inferno", 10, 3, { 1122 }, { aimed = true, off = true })

area("DRUID", "hurricane", 8, 10, { 16914, 17401, 17402 }, { aimed = true, channel = true })

area("PRIEST", "lightwell", 0, 180, { 724, 27870, 27871 }, { off = true })

area("ROGUE", "distract", 10, 10, { 1725 }, { aimed = true })

-- Thrown items of every class (dynamite, bombs, grenades): [item] = { the spell it casts, yards, yd/s in the air (none:
-- ns.THROWN_SPEED), its text is wrong }, all from the client's own tables of 1.60.1. The circle comes when it leaves your
-- hand and stays a moment after it blows up, so you can see what it reached.
ns.THROWN_SPEED = 14
ns.THROWN = {
    [4358] = { 4054, 5 }, [4365] = { 4061, 5 }, [4378] = { 4062, 5 }, [10507] = { 12419, 5 }, [18641] = { 23063, 5 },
    [6714] = { 8331, 5 }, [18588] = { 23000, 5 }, [4360] = { 4064, 3 }, [4370] = { 4065, 5 }, [4374] = { 4066, 3 },
    [4380] = { 4067, 5 }, [4390] = { 4068, 3, 25 }, [4394] = { 4069, 5 }, [10514] = { 12421, 8 }, [10562] = { 12543, 3 },
    [10586] = { 12562, 10 }, [15993] = { 19769, 3, 25 }, [16005] = { 19784, 5 }, [16040] = { 19821, 5 }, [4852] = { 5134, 5 },
    [13180] = { 17291, 5, 0, true }, -- Stratholme Holy Water: its text says 10 yards, its effect has 5
    -- new in Forever
    [260792] = { 1269155, 5 }, [260793] = { 1269161, 3 }, [260795] = { 1269192, 5 }, [260797] = { 1269216, 3 },
    [260798] = { 1269264, 5 }, [260802] = { 1269268, 5 }, [260803] = { 1269270, 5 }, [260805] = { 1269272, 5 },
    [260809] = { 1269278, 8 }, [260814] = { 1269282, 5 }, [260816] = { 1269330, 3, 25 }, [260817] = { 1269334, 5 },
    [260818] = { 1269337, 5 }, [284868] = { 1317268, 3, 25 },
}
ns.THROWN_STAYS = 3 -- seconds after it blows up
local thrown = area("MISC", "thrown", 5, ns.THROWN_STAYS, { 4054 }, { aimed = true, text = true, off = true })
-- One more spell that is thrown on the ground, with its own size and the place, the color and the switch of the others.
function ns.AddThrown(id, radius, speed)
    local d = {}
    for k, v in pairs(thrown) do d[k] = v end
    d.radius, d.ids, d.flies = radius, { id }, speed
    ns.AREAS[id] = d
    return d
end
for _, item in pairs(ns.THROWN) do
    local d = ns.AddThrown(item[1], item[2], item[3] or ns.THROWN_SPEED)
    if item[4] then d.text = nil end
end

-- What you give to the group around you (Reach.lua). when = "aura": while it is on you; "shout": when it is missing or
-- about to end; "cast": while you cast it, around the friend you aim it at.
ns.REACHES = {
    PALADIN = {
        { key = "aura", when = "aura", radius = 30, group = "aura", ids = { 465, 10290, 643, 10291, 1032, 10292, 10293,
            7294, 10298, 10299, 10300, 10301, 19746, 19876, 19895, 19896, 19888, 19897, 19898, 19891, 19899, 19900 } },
    },
    HUNTER = {
        { key = "pack", when = "aura", radius = 30, group = "aspect", ids = { 13159 } },
        { key = "trueshot", when = "aura", radius = 45, ids = { 1299346, 1299348, 19506, 20905, 20906 } },
    },
    WARRIOR = {
        { key = "battleshout", when = "shout", radius = 20, ids = { 6673, 5242, 6192, 11549, 11550, 11551, 25289 } },
    },
    PRIEST = {
        { key = "prayer", when = "cast", radius = 40, ids = { 596, 996, 10960, 10961, 25316 } },
    },
    DRUID = {
        { key = "moonkin", when = "aura", radius = 45, ids = { 24907, 24858 } },
        { key = "tranquility", when = "cast", radius = 20, me = true, ids = { 740, 8918, 9862, 9863 } },
        { key = "wildgrowth", when = "cast", radius = 43.5, ids = { 408120, 1238214, 1238215 } },
    },
}
-- What a Hunter and a Mage put on themselves before a pull (Ready.lua). One at a time: a new aspect ends the other.
ns.ASPECTS = {}
for _, id in ipairs({ 13163, 13165, 14318, 14319, 14320, 14321, 14322, 25296, 5118, 13159, 13161, 20043, 20190, 1299445,
    1299446, 1299447, 415423, 469145 }) do ns.ASPECTS[id] = true end
ns.BEFORE_PULL = {
    aspects = { 13165, 13163, 13161, 5118, 13159, 20043, 415423, 469145 },
    armors = { 168, 7300, 7301, 7302, 7320, 10219, 10220, 6117, 22782, 22783, 428741 },
    gems = { spells = { 759, 3552, 10053, 10054 }, items = { 5514, 5513, 8007, 8008 } },
    water = { spells = { 5504, 5505, 5506, 6127, 10138, 10139, 10140 }, items = { 5350, 2288, 2136, 3772, 8077, 8078, 8079 } },
    food = { spells = { 587, 597, 990, 6129, 10144, 10145, 28612 }, items = { 5349, 1113, 1114, 1487, 8075, 8076, 22895 } },
}
-- The heal of your own pet: out of its range the pet is on its own.
ns.PET_HEALS = {
    HUNTER = { 136, 3111, 3661, 3662, 13542, 13543, 13544 },
    WARLOCK = { 755, 3698, 3699, 3700, 11693, 11694, 11695 },
}
-- The new Fire Nova of the Shaman hits around the fire totem that is up.
ns.FIRE_NOVA = { radius = 10, ids = { 408341, 408342, 408343, 408344, 408345 } }

-- Totems that hit or slow enemies: who of the group is outside means nothing for them.
ns.NOT_FOR_GROUP = { searing = true, firenova = true, magma = true, earthbind = true, stoneclaw = true }

-- Spawn angle of each element relative to the caster's facing (radians, counter-clockwise = left).
ns.SPAWN_ANGLE = {
    [1] = math.rad(45),    -- Fire: front-left
    [2] = math.rad(-45),   -- Earth: front-right
    [3] = math.rad(-135),  -- Water: back-right
    [4] = math.rad(135),   -- Air: back-left
}

-- The same four edge strengths apply to ground, nameplate and radar outlines.
ns.OPACITY_LEVELS = {
    { key = "OPACITY_LIGHT", value = 0.01 },
    { key = "OPACITY_MEDIUM", value = 0.02 },
    { key = "OPACITY_HIGH", value = 0.025 },
    { key = "OPACITY_EXTRA", value = 0.03 },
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
    legendScale = 1.0,
    pos = { point = "CENTER", relPoint = "CENTER", x = 260, y = -120 },
    colors = {
        [1] = { 1.00, 0.38, 0.12, 1 },   -- Fire
        [2] = { 0.72, 0.52, 0.25, 1 },   -- Earth
        [3] = { 0.22, 0.62, 1.00, 1 },   -- Water
        [4] = { 0.80, 0.95, 1.00, 1 },   -- Air
    },
    areaColors = {         -- areas that are not totems, by key
        consecration = { 1.00, 0.84, 0.30, 1 },
        aura = { 1.00, 0.84, 0.30, 1 },
        explosivetrap = { 1.00, 0.45, 0.10, 1 },
        immolationtrap = { 1.00, 0.62, 0.25, 1 },
        frosttrap = { 0.40, 0.78, 1.00, 1 },
        freezingtrap = { 0.70, 0.92, 1.00, 1 },
        volley = { 0.85, 0.60, 1.00, 1 },
        flare = { 1.00, 0.95, 0.55, 1 },
        blizzard = { 0.40, 0.75, 1.00, 1 },
        flamestrike = { 1.00, 0.42, 0.12, 1 },
        rainoffire = { 1.00, 0.38, 0.10, 1 },
        inferno = { 0.55, 1.00, 0.25, 1 },
        hurricane = { 0.55, 0.88, 1.00, 1 },
        lightwell = { 1.00, 0.92, 0.60, 1 },
        distract = { 1.00, 0.90, 0.40, 1 },
        thrown = { 1.00, 0.55, 0.15, 1 },
    },
    areas = {},            -- [key] = shown or not; filled below from each area's o.off
    helps = {              -- what is not a circle left on the ground: off, except the main help of its class
        groupNames = true,     -- the names of who is outside your totems
        reachWARRIOR = true, reachPRIEST = true, reachPALADIN = false, reachHUNTER = false, reachDRUID = false,
        auraRing = false,      -- Paladin: the edge of the aura around you (no fill)
        fireNova = false,      -- Shaman: the edge of Fire Nova around the fire totem
        petFar = false,        -- Hunter, Warlock
        ready = false,         -- Hunter, Mage: before the pull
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
        navDistance = 15,         -- yards from you for the hidden navigation waypoint (camera direction)
        opacity = 0.025,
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
for _, list in pairs(ns.AREAS_OF) do
    for _, d in ipairs(list) do ns.DEFAULTS.areas[d.key] = not d.off end
end

-- Run from the addon source folder with your own saved variables.
-- lua5.1 tools/aim_review.lua AoEKing.lua VIDEO_WIDTH VIDEO_HEIGHT [ROW LEFT TOP RIGHT BOTTOM]
-- Video must show the entire viewport. Pixel origin is top left. Use the last frame of
-- the native green reticle before the click. This estimates the edge, it does not see it.
local input, width, height, index, left, top, right, bottom = ...
local function positive(v)
    local n = tonumber(v)
    assert(n and n > 0 and n < math.huge, "expected a positive number")
    return n
end
width, height = positive(width), positive(height)
local diag, G
if type(input) == "table" then
    diag = input
else
    local env = {}
    local saved = assert(loadfile(input))
    setfenv(saved, env)()
    diag = assert(env.AoEKingDB and env.AoEKingDB.diag, "no /aoe record data")
end
local ns = {}
-- Import the same projection without installing game hooks.
local ground = assert(loadfile("Ground.lua"))
setfenv(ground, setmetatable({hooksecurefunc = false}, {__index = _G}))("AoEKing", ns)
G = ns.Ground

local function measure(p, r)
    local cam = {yaw=p[13], pitch=p[14], zoom=p[15], target=p[16], f=p[17], cx=p[18], cy=p[19]}
    local sx, sy = width / positive(p[21]), height / positive(p[22])
    -- Recover the relative center directly from the click, avoiding subtraction of rounded map coordinates.
    local n, w = G.Unproject(cam, p[5], p[6], 0)
    if not n then return end
    local row = { t=p[4], id=r[3], radius=r[12], how=r[5], x=p[5]*sx, y=height-p[6]*sy,
        left=math.huge, top=math.huge, right=-math.huge, bottom=-math.huge }
    for angle = 0, 359 do
        local a = math.rad(angle)
        local x, y = G.Project(cam, n + row.radius*math.cos(a), w + row.radius*math.sin(a), 0)
        if not x then return end
        x, y = x*sx, height-y*sy
        row.left, row.top = math.min(row.left, x), math.min(row.top, y)
        row.right, row.bottom = math.max(row.right, x), math.max(row.bottom, y)
    end
    return row
end

local pending, rows = {}, {}
for _, e in ipairs(diag.events or {}) do
    if e[2] == "aimProjection" and e[21] and e[22] then
        pending[e[4]] = e
    elseif e[2] == "aimResult" and e[10] == "click" and e[4] ~= "start" and e[12] and e[12] > 0 then
        local p = pending[e[14]]
        if p and (not p[3] or p[3] == e[3]) and p[20] == e[5] and p[5] == e[6] and p[6] == e[7] then
            rows[#rows+1] = measure(p, e)
            pending[e[14]] = nil
        end
    end
end
if type(input) == "table" then return rows end
assert(#rows > 0, "no confirmed, projected area clicks in this recording")
print("row,click_time,spell,radius_yd,camera,click_x,click_y,left,top,right,bottom")
for i, row in ipairs(rows) do
    print(string.format("%d,%.3f,%d,%g,%s,%.2f,%.2f,%.2f,%.2f,%.2f,%.2f",
        i,row.t,row.id,row.radius,row.how,row.x,row.y,row.left,row.top,row.right,row.bottom))
end
if index then
    local row = assert(rows[positive(index)], "unknown click row")
    left, top, right, bottom = tonumber(left), tonumber(top), tonumber(right), tonumber(bottom)
    assert(left and top and right and bottom and left >= 0 and top >= 0 and right > left and bottom > top
        and right <= width and bottom <= height, "expected visible bounds LEFT TOP RIGHT BOTTOM in pixels")
    assert(row.left >= 0 and row.top >= 0 and row.right <= width and row.bottom <= height, "projected edge cropped")
    io.stderr:write(string.format("Projected minus observed (px): left %+.2f, top %+.2f, right %+.2f, bottom %+.2f\n",
        row.left-left, row.top-top, row.right-right, row.bottom-bottom))
end

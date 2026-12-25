-- Run from the addon directory with Lua 5.1. These small UI icons do not need an emoji font.
local flags = {}
local white, red, blue = 0xffffff, 0xcf142b, 0x012169
local abs, floor = math.abs, math.floor

function flags.US(x, y)
    if x < 0.41 and y < 7/13 then
        local row = floor(y * 13)
        if ((x * 13 + row % 2 / 2) % 1 - 0.5)^2 + ((y * 13) % 1 - 0.5)^2 < 0.07 then
            return white
        end
        return 0x3c3b6e
    end
    return floor(y * 13) % 2 == 0 and 0xb22234 or white
end

function flags.GB(x, y)
    x, y = x - 0.5, y - 0.5
    if abs(x) < 0.05 or abs(y) < 0.1 then return red end
    if abs(x) < 1/12 or abs(y) < 1/6 then return white end
    local d = abs(y) - abs(x)
    if abs(d) < 0.11 then
        if abs(d) < 0.074 and d * x * y < 0 then return red end
        return white
    end
    return blue
end

function flags.FR(x) return x < 1/3 and 0x002654 or x < 2/3 and white or 0xed2939 end
function flags.DE(_, y) return y < 1/3 and 0x050505 or y < 2/3 and 0xdd0000 or 0xffce00 end
function flags.RU(_, y) return y < 1/3 and white or y < 2/3 and 0x0039a6 or 0xd52b1e end
function flags.ES(_, y) return abs(y - 0.5) < 0.25 and 0xffc400 or 0xaa151b end

function flags.BR(x, y)
    x, y = (x - 0.5) * 1.6, y - 0.5
    if x*x + y*y < 0.245^2 then
        if abs(y - 0.32*x - x*x) < 0.027 then return white end
        return 0x002776
    end
    return abs(x) / 0.68 + abs(y) / 0.41 < 1 and 0xffdf00 or 0x009739
end

local width, height, samples = 64, 32, 4
local header = string.char(0, 0, 2) .. string.rep("\0", 9) .. string.char(width, 0, height, 0, 32, 8)
local function mean(value) return floor(value / (samples * samples) + 0.5) end
for name, shade in pairs(flags) do
    local file = assert(io.open("Media/flag-" .. name .. ".tga", "wb"))
    file:write(header)
    for y = height - 1, 0, -1 do
        for x = 0, width - 1 do
            local r, g, b = 0, 0, 0
            for i = 1, samples do
                for j = 1, samples do
                    local c = shade((x + (i - 0.5) / samples) / width, (y + (j - 0.5) / samples) / height)
                    r, g, b = r + floor(c / 65536), g + floor(c / 256) % 256, b + c % 256
                end
            end
            file:write(string.char(mean(b), mean(g), mean(r), 255))
        end
    end
    assert(file:close())
end

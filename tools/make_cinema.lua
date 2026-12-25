-- White alpha masks for the background layer. Run from the addon directory.
-- TGA stores the bottom row first. The light band is broad and has no hard edge.
-- beta8: image() writes colour too (TGA keeps the bytes as blue, green, red, alpha).
local function image(name, fn)
    local out = assert(io.open("Media/cinema-" .. name .. ".tga", "wb"))
    out:write(string.char(0,0,2,0,0,0,0,0,0,0,0,0,0,1,128,0,32,8))
    local function byte(v) return math.floor(255 * math.max(0, math.min(1, v)) + 0.5) end
    for row = 0, 127 do
        for col = 0, 255 do
            local r, g, b, a = fn((col + 0.5) / 128 - 1, 1 - (row + 0.5) / 64)
            out:write(string.char(byte(b), byte(g), byte(r), byte(a)))
        end
    end
    out:close()
end
local function mask(name, fn)
    image(name, function(x, y) return 1, 1, 1, fn(x, y) end)
end
local function smooth(t)
    t = math.max(0, math.min(1, t))
    return t*t*(3 - 2*t)
end
mask("rim", function(x, y)
    local d = math.max(0, math.min(1, (math.sqrt(0.87*x*x + y*y) - 0.38) / 1.02))
    return d*d*(3 - 2*d)
end)
-- beta5: sky haze for daylight (ex1 reference). y is negative at the top of the screen.
-- Fades out above the middle so dark ground and shadows keep their blacks.
mask("light", function(x, y)
    local v = math.max(0, math.min(1, (0.1 - y) / 1.1))
    return v*v*(3 - 2*v) * (1 - 0.25*x*x)
end)
-- beta8: prism fringe for 10x. A UI layer cannot shift the scene's colour channels, so this
-- fixed ring only tints the outer screen like lateral chromatic aberration: cyan on the
-- inner side, red outside. r is the distance from the centre in half screen heights (16:9):
-- top centre 1, side middle 1.78, corner 2.04. Dark colours (video review) keep black corners
-- from turning visibly red; the fade starts at 1.05 and is full in the corners.
image("prism", function(x, y)
    local r = math.sqrt((x * 16 / 9)^2 + y*y)
    local u = smooth((r - 1.3) / 0.5)
    return 0.04 + 0.32*u, 0.24 - 0.21*u, 0.32 - 0.18*u, smooth((r - 1.05) / 0.95)
end)

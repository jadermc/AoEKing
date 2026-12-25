-- Reads a SavedVariables AoEKing.lua and prints AoEKingDB.probes as JSON (for tools/probe_analyze.py).
-- Usage: lua5.1 tools/probe_dump.lua <AoEKing.lua> > probes.json
local path = assert(arg[1], "usage: lua5.1 tools/probe_dump.lua <AoEKing.lua>")
dofile(path)

local function esc(s)
    return (s:gsub('[%c"\\]', function(c)
        if c == '"' then return '\\"' elseif c == "\\" then return "\\\\" end
        return string.format("\\u%04x", c:byte())
    end))
end

local function isArray(t)
    local n = 0
    for k in pairs(t) do
        if type(k) ~= "number" then return false end
        n = n + 1
    end
    return n == #t
end

local function enc(v, out)
    local t = type(v)
    if t == "table" then
        if isArray(v) then
            out[#out + 1] = "["
            for i, x in ipairs(v) do
                if i > 1 then out[#out + 1] = "," end
                enc(x, out)
            end
            out[#out + 1] = "]"
        else
            out[#out + 1] = "{"
            local first = true
            for k, x in pairs(v) do
                if not first then out[#out + 1] = "," end
                first = false
                out[#out + 1] = '"' .. esc(tostring(k)) .. '":'
                enc(x, out)
            end
            out[#out + 1] = "}"
        end
    elseif t == "string" then
        out[#out + 1] = '"' .. esc(v) .. '"'
    elseif t == "number" then
        out[#out + 1] = (v ~= v or v == math.huge or v == -math.huge) and "null" or string.format("%.10g", v)
    elseif t == "boolean" then
        out[#out + 1] = tostring(v)
    else
        out[#out + 1] = "null"
    end
end

local out = {}
enc((AoEKingDB and AoEKingDB.probes) or {}, out)
io.write(table.concat(out))

-- Where did a spell aimed with the mouse land (Blizzard, Flare, dynamite...)?
-- The game never tells the place. But your click is a point of the screen, and the pin of the map gives the camera
-- (Camera.lua): the line from the camera through that point meets the ground in one spot.
-- While you aim, the pin is out and the camera is measured. The click keeps the point and the camera, and the server's
-- answer puts the circle there. The ground is taken as flat, at the height of your feet.
-- The game takes the place when you let the button go, not when you press it (recorded on 2026-12-30: the green circle
-- went away with the release in both throws). Until then you may still move the mouse, or run.
local _, ns = ...
local A = {}
ns.Aim = A

A.WAIT = 2       -- s after the click: later than this the server's answer is about something else
A.LATE = 1.5     -- s after the click: the camera may be found only then, if nothing has moved it since
A.FRESH = 0.25   -- s: a camera older than this is not the one you clicked with
A.PRESS = 0.5    -- s between the key and the spell on your cursor
A.FAR = 60       -- yd: farther than any of these spells reaches
A.CONFIRM = 1.5  -- s: Distract affects the patrol only at the instant of use

local press = { t = -1e9 }   -- the last key or button that casts something
local cam = { t = -1e9 }     -- the camera of the last frame while you aim
local distract
local lastStop = {} -- most recently stopped cast per tracked spell, never saved

local function isSecret(v) return ns.Tracker.IsSecret(v) end
local function here(v) return isSecret(v) or v ~= nil end

local function ask(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, v = pcall(fn, ...)
    if not ok or isSecret(v) then return nil end
    return v
end

local function valid(v)
    return not isSecret(v) and type(v) == "number" and math.abs(v) < math.huge
end
-- The mouse, in the units of the screen the circles are drawn on.
local function cursor()
    if not GetCursorPosition then return nil end
    local ok, x, y = pcall(GetCursorPosition)
    if not ok or not valid(x) or not valid(y) then return nil end
    local s = UIParent:GetEffectiveScale()
    if not valid(s) or s <= 0 then return nil end
    return x / s, y / s
end

local function inputs() return ns.Ground and ns.Ground.CamInput.count or 0 end
-- The same without the left button: the click itself is one of them.
local function otherInputs() return inputs() - (ns.Ground and ns.Ground.CamInput.left or 0) end
local function buttonDown()
    return ask(IsMouseButtonDown, "LeftButton") or ask(IsMouseButtonDown, "RightButton") or false
end

local function wanted(id)
    local d = id and ns.AREAS[id]
    return d ~= nil and (d.aimed or d.trap) and ns.Tracker.Shown(d) or false
end

-- Unknown actions are useful only if this character actually uses an aimed effect.
local function hasAimedEffect()
    if ns.Tracker.Shown(ns.AREAS_OF.MISC[1]) then return true end
    for _, d in ipairs(ns.Tracker.OwnAreas() or {}) do
        if d.aimed and ns.Tracker.Shown(d) then return true end
    end
    return false
end

-- A spell that waits for a friend, an enemy or an item, not for a place on the ground.
local function notForGround()
    return ask(SpellCanTargetItem) or ask(SpellCanTargetUnit, "player") or ask(SpellCanTargetUnit, "target") or false
end

-- What is on the cursor, when the key did not say it.
local function onCursor()
    local current = C_Spell and C_Spell.IsCurrentSpell
    for _, d in ipairs(ns.Tracker.OwnAreas() or {}) do
        if d.aimed or d.trap then
            for _, id in ipairs(d.ids) do if ask(current, id) then return id end end
        end
    end
    current = C_Item and C_Item.IsCurrentItem or IsCurrentItem
    for item, d in pairs(ns.THROWN) do if ask(current, item) then return d[1], item end end
end

local function newClick(id, x, y, t)
    local T = ns.Tracker
    local c = { id = id, x = x, y = y, t = t, zoom = ask(GetCameraZoom),
        scale = UIParent:GetEffectiveScale() }
    c.pn, c.pw, c.map = T.PlayerPosition()
    c.facing = T.Facing()
    return c
end

-- A key or button that casts (Keys.lua). A direct macro uses either the cursor at key down or the player's feet.
function A.Pressed(id, item, macro)
    if A.click and A.click.lost == "noClick" then A.click = nil end
    if item and not id then
        id = ns.THROWN[item] and ns.THROWN[item][1]
        if not id then
            local ok, _, spell = pcall((C_Item and C_Item.GetItemSpell) or GetItemSpell or function() end, item)
            id = ok and not isSecret(spell) and type(spell) == "number" and spell or nil
        end
    end
    press.id, press.item, press.t, press.new = id, item, GetTime(), true
    if not (macro == "player" or macro == "cursor") or not ns.db or not ns.db.ground or not ns.db.ground.enabled
        or (ns.Instance.Kind() == "blocked") or not (wanted(id) or (not id and hasAimedEffect())) then return end
    local x, y = cursor()
    local c = newClick(id, x, y, press.t)
    c.count, c.input, c.item = inputs(), macro, item
    if macro == "player" then
        if c.pn and c.pw and c.map then c.n, c.w, c.far, c.how = c.pn, c.pw, 0, "player"
        else c.lost = "noPosition" end
    elseif not x then c.lost = "noCursor" end
    A.click = c
end

-- The place on the ground under a click, seen with this camera from (n, w).
local function place(c, camera, n, w, how)
    if not valid(n) or not valid(w) or not c.map then c.lost = "noPosition" return false end
    local dn, dw = ns.Ground.Unproject(camera, c.x, c.y, 0)
    if not valid(dn) or not valid(dw) then c.lost = "sky" return false end
    local far = math.sqrt(dn * dn + dw * dw)
    if far > A.FAR then c.lost = "far" return false end
    c.n, c.w, c.far, c.how = n + dn, w + dw, far, how
    if ns.Recorder then
        -- Enough to reproject the exact click offline, independently of cursor motion after release.
        ns.Recorder.Event("aimProjection", c.id or false, c.t, c.x, c.y, c.map, n, w, c.n, c.w, far,
            camera.yaw, camera.pitch, camera.zoom, camera.target, camera.f, camera.cx, camera.cy, how,
            UIParent:GetWidth(), UIParent:GetHeight(), c.scale)
    end
    return true
end

-- Sample while Blizzard owns the green targeting circle. No substitute cursor, synthetic clicks or duplicate ring.
-- up: the button was let go. That is the point the game uses; the one of the press is only kept for when the release
-- could not be measured.
function A.OnMouse(button, up)
    if isSecret(button) then return end
    -- A fast click can arrive before the first update with the green targeting cursor.
    if button == "LeftButton" and not up and not A.hand and press.new and wanted(press.id) and ns.db and ns.db.ground.enabled
        and not (ns.Instance.Kind() == "blocked") and ask(SpellIsTargeting) then A.Poll() end
    local h = A.hand
    if not h or not h.on then return end
    if button == "RightButton" and not up then h.click = nil return end
    if button ~= "LeftButton" then return end
    local x, y = cursor()
    local now = GetTime()
    local c, pressed = newClick(h.id, x, y, now), up and h.click or nil
    c.input, c.item = "click", h.item
    if ns.Recorder then
        ns.Recorder.Event(up and "aimUp" or "aimClick", h.id or false, h.item or false, now - h.t, h.x or false, h.y or false,
            x or false, y or false, c.pn or false, c.pw or false, cam.t >= h.t and now - cam.t or false,
            UIParent:GetEffectiveScale(), h.sample and now - h.sample or false, pressed and now - pressed.t or false)
    end
    if not x then c.lost = "noCursor"
    elseif cam.t >= h.t and now - cam.t <= A.FRESH then
        local still
        if up then still = otherInputs() == cam.others else still = inputs() == cam.inputs end
        if not c.map or cam.map ~= c.map then
            c.lost = "map"
        elseif still and cam.scale == UIParent:GetEffectiveScale()
            and valid(c.facing) and valid(cam.facing) and math.abs(c.facing - cam.facing) <= 0.02
            and ((valid(c.zoom) and valid(cam.viewZoom) and math.abs(c.zoom - cam.viewZoom) <= 0.05)
                or (cam.fixedDistance and not valid(c.zoom) and not valid(cam.viewZoom))) then
            -- The camera defines a direction and a distance, relative to the player AT the click.
            place(c, cam, c.pn, c.pw, "seen")
        end
    end
    if not c.n and pressed and pressed.n and pressed.map == c.map and now - pressed.t <= A.FRESH then return end
    h.click = c
end

-- When the cast or the channel of now ends (nil: the game does not tell), and whether there is one at all.
local function ending(info)
    if type(info) ~= "function" then return nil, false end
    local ok, name, _, _, _, ends, _, _, eighth, ninth = pcall(info, "player")
    if not ok then return nil, false end
    local id
    if info == UnitChannelInfo then id = eighth else id = ninth end
    return valid(ends) and ends / 1000 or nil, here(name), valid(id) and id or nil
end

local function castTime(id)
    local info = ask(C_Spell and C_Spell.GetSpellInfo, id)
    local ms = type(info) == "table" and info.castTime
    return not isSecret(ms) and type(ms) == "number" and ms / 1000 or 0
end

-- Record the result once, including failures that produce no "cast" event.
local function result(c, why)
    if c.reported or not c.answer or not ns.Recorder then return end
    c.reported = true
    ns.Recorder.Event("aimResult", c.answer.id, c.answer.what, why, c.x or false, c.y or false, c.n or false, c.w or false,
        c.input, c.item or false, ns.Tracker.DefaultRadius(c.answer.id), c.answer.t - c.t, c.t)
end

-- One short visual confirmation and a separate clock. Neither presumes any enemy was actually hit.
local function clock(now)
    if not distract then return end
    local seconds = math.ceil(distract.ends - now)
    if seconds <= 0 or not wanted(distract.id) then
        distract = nil
        ns.Notice.Clear("distract")
    elseif seconds ~= distract.seconds then
        distract.seconds = seconds
        ns.Notice.Set("distract", 3, distract.icon, distract.name .. "  " .. seconds .. "s")
    end
end

local function sameCast(a, b) return not a or not b or a == b end

-- START acknowledges a cast bar, not an impact. Keep its point through long casts,
-- without replacing an earlier area until SUCCEEDED actually arrives.
local function waiting(c, now)
    local a = c.answer
    return now - (a and a.what == "start" and a.ends or c.t) <= A.WAIT
end

local function retire(id, cast, now)
    if cast then lastStop[id] = { cast = cast, time = now } end
end

local function retired(id, cast, now)
    local stop = lastStop[id]
    return cast and stop and stop.cast == cast and now - stop.time <= A.WAIT
end

-- The click has a place and the server took the spell: the circle.
local function draw(c)
    local answer = c.answer
    if answer.what == "start" then return end
    local d = ns.AREAS[answer.id]
    A.click = nil
    if not wanted(answer.id) then return end
    if c.map and c.map < 0 and c.map ~= select(3, ns.Tracker.PlayerPosition()) then
        result(c, "map")
        return
    end
    local duration = d.key == "distract" and A.CONFIRM or d.dur
    if d.flies and d.flies > 0 then duration = duration + (c.far or 0) / d.flies end -- it blows up only when it lands
    local expires = answer.what == "channel" and answer.ends or answer.t + duration
    if expires <= GetTime() then result(c, "expired") return end
    local reg = ns.Tracker.Register(d.slot, answer.id, c.n, c.w, c.map, nil, answer.t - c.t, c.how, "aim")
    reg.aim, reg.aimCast, reg.seenCast = answer.what, answer.cast, GetTime()
    reg.expires = expires
    A.last = c
    result(c, c.how)
end

-- A new channel, even an untracked one, ends the old one. Compare the cast GUID too for back-to-back casts.
local function changed(reg, id, cast)
    return reg.spell ~= id or not sameCast(reg.aimCast, cast)
end

local function release(h, now)
    A.hand = nil
    local c = h.click
    if not h.on then return end
    -- A slow frame after release does not age the camera already saved at that click.
    -- Discard the point if the green cursor was still visible well after the click.
    if c and now - c.t <= A.WAIT and (not h.sample or h.sample - c.t <= A.FRESH) then
        A.click = c
        if ns.Recorder then
            ns.Recorder.Event("click", h.id or false, c.x or false, c.y or false,
                c.n or false, c.w or false, c.lost or c.how or false)
        end
    else
        -- A known targeting cursor rules out ordinary placement at the player's feet.
        local d = ns.AREAS[h.id]
        if d and d.trap then
            A.click = { id = h.id, t = now, input = "click", lost = "noClick" }
        end
        if ns.Recorder then ns.Recorder.Event("aimRelease", h.id or false, "noClick") end
    end
end

function A.Stopped(unit, cast, id)
    if isSecret(unit) or unit ~= "player" or not valid(id) then return end
    if isSecret(cast) then cast = nil end
    local d = ns.AREAS[id]
    if not d or not (d.aimed or d.trap) then return end
    local reg, c = ns.Tracker.active[d.slot], A.click
    local live = reg and reg.aim == "channel" and not reg.test and not changed(reg, id, cast)
    local pending = c and c.id == id and c.answer and sameCast(c.answer.cast, cast)
    -- Duplicate STOP events must not consume a fresh, unconfirmed click.
    if not live and not pending and retired(id, cast, GetTime()) then return end
    retire(id, cast, GetTime())
    if live then
        ns.Tracker.active[d.slot] = nil
        return -- a new click on this same spell may already be waiting
    end
    if A.hand and A.hand.id == id and (not A.hand.pending or sameCast(A.hand.pending.cast, cast)) then
        A.hand.click, A.hand.pending = nil, nil
    end
    if c and c.id == id and (not c.answer or sameCast(c.answer.cast, cast)) then
        A.click = nil
        if ns.Recorder then ns.Recorder.Event("aimStop", id, c.input) end
    end
end

-- The server's answer to an aimed spell. Return true for a trap only with evidence of its own targeting step.
function A.Answered(id, what, cast)
    local T, now = ns.Tracker, GetTime()
    local d = ns.AREAS[id]
    if not ns.db.ground.enabled or (ns.Instance.Kind() == "blocked") then return end
    if isSecret(cast) then cast = nil end
    if retired(id, cast, now) then return true end
    if d and d.channel and what == "done" then what = "channel" end
    if what == "channel" then
        for slot, reg in pairs(T.active) do
            if reg.aim == "channel" and not reg.test and changed(reg, id, cast) then
                retire(reg.spell, reg.aimCast, now)
                T.active[slot] = nil
            end
        end
        local old = A.click and A.click.answer
        if old and old.what == "channel" and (old.id ~= id or not sameCast(old.cast, cast)) then
            retire(old.id, old.cast, now)
            A.click = nil
        end
    end
    if not d or not (d.aimed or d.trap) or not T.Shown(d) then return end
    local reg = T.active[d.slot]
    -- A repeated confirmation can arrive while the next targeting cursor is already up.
    if cast and reg and reg.spell == id and reg.aimCast == cast and reg.aim == "done" then return true end
    if what == "channel" and reg and reg.aim == "channel"
        and not changed(reg, id, cast) and (cast or not (A.click or A.hand)) then
        reg.seenCast = now
        reg.expires = ending(UnitChannelInfo) or reg.expires
        return true
    end
    -- An instant spell can answer before the first frame without the targeting cursor, even before GLOBAL_MOUSE_DOWN.
    local h = A.hand
    if h and h.on and (h.id == id or (not h.id and not d.trap)) then
        if h.click then release(h, now)
        elseif h.id == id then
            h.pending = { id = id, what = what, cast = cast, t = now }
            return true
        end
    end
    if d.key == "distract" and what == "done" then
        distract = T.Info(id)
        distract.ends = now + d.dur
        clock(now)
    end
    local c = A.click
    if c and (not waiting(c, now) or (c.id and c.id ~= id)) then c = nil end
    if d.trap and (not c or c.id ~= id) then return end
    if c and c.answer then
        if c.answer.id ~= id or not sameCast(c.answer.cast, cast) then return end
        if c.answer.what == "channel" then return true end
    end
    if not c then
        if ns.Recorder and not (reg and reg.spell == id and now - reg.created < A.PRESS) then
            ns.Recorder.Event("aimResult", id, what, "noClick")
        end
        return
    end
    local ends
    -- A newly confirmed trap replaces its family even when we cannot project this click.
    if d.trap and what == "done" and reg and not reg.test then T.active[d.slot] = nil end
    if what == "start" then ends = ending(UnitCastingInfo) or now + castTime(id)
    elseif what == "channel" then ends = ending(UnitChannelInfo) or now + d.dur end
    c.id = id
    c.answer = { id = id, what = what, t = now, ends = ends, cast = cast }
    if c.n then draw(c) elseif c.lost then result(c, c.lost) end
    return true
end

-- Has something moved the camera since the click? Then the camera of now is not the one of the click.
local function stayed(c, now)
    local T = ns.Tracker
    if c.scale ~= UIParent:GetEffectiveScale() then return false end
    local down = buttonDown()
    if not c.count then
        if not down then c.count = inputs() elseif now - c.t > A.FRESH then return false end -- held: the camera turns
    elseif down or inputs() ~= c.count then
        return false
    end
    local facing, zoom = T.Facing(), ask(GetCameraZoom)
    if facing and c.facing and math.abs(facing - c.facing) > 0.02 then return false end
    if valid(zoom) and valid(c.zoom) and math.abs(zoom - c.zoom) > 0.05 then return false end
    local n, w, map = T.PlayerPosition()
    return map and map == c.map and n ~= nil and c.pn ~= nil and (n - c.pn) ^ 2 + (w - c.pw) ^ 2 < 0.04
end

-- Every frame, before the ground is drawn.
function A.Poll()
    local now = GetTime()
    clock(now)
    local pending = A.hand and A.hand.pending
    if pending and (A.hand.click or now > pending.t or not ask(SpellIsTargeting)) then
        release(A.hand, now)
        A.Answered(pending.id, pending.what, pending.cast)
    elseif ask(SpellIsTargeting) then
        local h = A.hand
        if not h or press.new then
            local id = now - press.t <= A.PRESS and press.id or nil
            local known = id ~= nil
            local item = now - press.t <= A.PRESS and press.item or nil
            if not id then id, item = onCursor() end
            if id and not ns.AREAS[id] and item and not notForGround() then
                -- something thrown that Data.lua does not know: its text may tell the size
                local r = ns.Tracker.TextRadius(id)
                if r and r <= 15 then ns.AddThrown(id, r) end
            end
            h = { id = id, item = item, t = now }
            h.on = wanted(id) or (not known and not id and hasAimedEffect() and not notForGround())
            if h.on and A.click and not A.click.answer then A.click = nil end
            A.hand, cam.t = h, -1e9
            if ns.Recorder then ns.Recorder.Event("aim", id or false, h.on or false, item or false) end
        end
        if h.on and not (wanted(h.id) or (not h.id and hasAimedEffect())) then h.on = false end
        press.new = nil
        if h.on then
            h.x, h.y = cursor()
            h.sample = now
        end
    elseif A.hand then
        release(A.hand, now)
    end
    local c = A.click
    if c then
        if c.answer and c.answer.what == "start" then
            local ends, on, id = ending(UnitCastingInfo)
            if on and id == c.id and ends then c.answer.ends = ends end
        end
        if not waiting(c, now) or (c.id and not wanted(c.id)) or (not c.id and not hasAimedEffect()) then
            A.click = nil
        elseif not c.n and not c.lost and now - c.t > A.LATE then
            c.lost = "noCamera"
            result(c, c.lost)
        elseif not c.n and not c.lost and not stayed(c, now) then
            c.lost = "moved"
            result(c, c.lost)
        end
    end
    -- A different channel has no grace period. Missing events and momentary API gaps still have a fallback.
    for _, reg in pairs(ns.Tracker.active) do
        if reg.aim == "channel" and not reg.test then
            local ends, on, id = ending(UnitChannelInfo)
            if (on and id and id ~= reg.spell) or (not on and now - reg.seenCast > 0.3) then
                retire(reg.spell, reg.aimCast, now)
                ns.Tracker.active[reg.id] = nil
            elseif on then
                reg.seenCast = now
                if ends and ends > now then reg.expires = ends end
            end
        end
    end
end

-- The camera of this frame, as soon as Ground.lua has it.
function A.Camera(base, map)
    local now = GetTime()
    if A.hand and A.hand.on then
        cam.fixedDistance = nil
        for k, v in pairs(base) do cam[k] = v end
        if not map then map = select(3, ns.Tracker.PlayerPosition()) end
        cam.map, cam.viewZoom, cam.facing = map, ask(GetCameraZoom), ns.Tracker.Facing()
        cam.inputs, cam.others, cam.scale, cam.t = inputs(), otherInputs(), UIParent:GetEffectiveScale(), now
    end
    local c = A.click
    if c and not c.n and not c.lost and now - c.t <= A.LATE then
        if map and c.map ~= map then c.lost = "map"
        elseif not stayed(c, now) then c.lost = "moved"
        else place(c, base, c.pn, c.pw, "late") end
        if c.n and c.answer then draw(c) elseif c.lost then result(c, c.lost) end
    end
end

-- Does the camera have to be measured, with no circle on the ground yet?
function A.Wants()
    if A.hand then return A.hand.on end
    local c = A.click
    return c ~= nil and not c.lost and waiting(c, GetTime())
end

function A.ForgetCamera()
    cam.t = -1e9
    if A.hand then A.hand.click = nil end
    if A.click and not A.click.n then A.click.lost = "moved" end
end

function A.Reset()
    A.hand, A.click, A.last = nil, nil, nil
    press, cam = { t = -1e9 }, { t = -1e9 }
    distract, lastStop = nil, {}
    ns.Notice.Clear("distract")
end

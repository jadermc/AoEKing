-- AoE King: REAL CAMERA FROM THE GAME'S NAVIGATION MARKER.
-- On Forever addons cannot read the camera, and cannot measure nameplates. But the game projects one
-- world point for us: the in-world navigation marker of the super-tracked user waypoint.
-- C_Navigation.GetFrame() sits at that point's spot on screen and can be read. Other Forever addons
-- measured this (NodeRadar issue #61; a route addon solves the camera from it, with the vertical field
-- of view fitted as 0.6 x cameraFov).
-- So: we put a waypoint on the ground in front of the player, read where the game draws it, and solve
-- the camera's yaw and pitch from it (Ground.Update). With the real camera, the areas are drawn where
-- the ground really is, for any camera angle and zoom.
-- Leave the map alone while it is open. Defer restricted CVar changes in combat. The player's own pin and
-- tracked quest are saved and given back when the ground areas are no longer needed.
local ADDON, ns = ...
local N = {}
ns.Nav = N

local state = {
    ours = false,        -- our waypoint is placed
    n = nil, w = nil,    -- its world position (UnitPosition axes: north, west)
    map = nil,           -- instance id when placed
    placedAt = -1e9,
    tries = -1e9,
    lost = nil,          -- since when it is off screen / invalid
    saved = nil,         -- the player's own pin / tracking, given back later
    reason = "off",
}
N.state = state

local function isSecret(v) return ns.Tracker.IsSecret(v) end
local function finite(v)
    return not isSecret(v) and type(v) == "number" and v > -math.huge and v < math.huge
end

function N.Available()
    return C_Navigation and C_Navigation.GetFrame and C_Map and C_Map.SetUserWaypoint and C_Map.ClearUserWaypoint
        and C_Map.HasUserWaypoint and C_Map.GetUserWaypoint and C_Map.GetBestMapForUnit
        and C_Map.GetPlayerMapPosition and C_Map.GetMapWorldSize and UiMapPoint
        and UiMapPoint.CreateFromCoordinates and C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint and true or false
end

-- C_Map.SetUserWaypoint / SetSuperTrackedUserWaypoint are not protected on Forever (wowless API data), so the
-- marker may move in combat: Shamans drop totems in combat, and without it the areas had no camera at all
-- (the player's 0.4.14 recording: 122 samples in the old attached mode). Only an open world map stops it (the map
-- reads the pin while drawing). A blocked action naming AoE King would be logged and shown (Core.lua).
local function blocked()
    if WorldMapFrame and WorldMapFrame.IsShown and WorldMapFrame:IsShown() then return "worldMap" end
    return nil
end

-- 0.4.31 (2026-12-14, minimap print): our pin stayed on the map after the totems were gone. After a
-- /reload, a disconnect or a crash the game keeps the last pin we set, the addon no longer knew it was ours,
-- took it for the player's own pin and even put it back when releasing. Map addons that copy the player's
-- pins kept it too. The last pin we set is remembered in the saved variables (AoEKingDB.ownPin) and never
-- taken for the player's.
local function samePin(p, own)
    if type(p) ~= "table" or type(own) ~= "table" then return false end
    local pos = p.position
    if not pos or p.uiMapID ~= own.map or not finite(own.x) or not finite(own.y)
        or not finite(pos.x) or not finite(pos.y) then return false end
    -- Older saved records only knew the requested coordinates. A new record
    -- can distinguish nearby player pins using the coordinates read back.
    local tolerance = own.confirmed and 1e-6 or 1e-4
    return math.abs(pos.x - own.x) < tolerance and math.abs(pos.y - own.y) < tolerance
end
local function currentPin()
    if C_Map.HasUserWaypoint and C_Map.HasUserWaypoint() and C_Map.GetUserWaypoint then return C_Map.GetUserWaypoint() end
    return nil
end
function N.IsOwnPin(p) return samePin(p, AoEKingDB and AoEKingDB.ownPin) end

-- What the player had before we took the marker over.
local function saveUserState()
    if state.saved then return end
    local s = { showNav = GetCVar and GetCVar("showInGameNavigation") or nil }
    if s.showNav == "0" and AoEKingDB.pendingShowNav then s.showNav = AoEKingDB.pendingShowNav end
    local p = currentPin()
    if p and not N.IsOwnPin(p) then s.pin = p end
    if C_SuperTrack.GetSuperTrackedQuestID then s.quest = C_SuperTrack.GetSuperTrackedQuestID() end
    if s.pin and C_SuperTrack.IsSuperTrackingUserWaypoint then s.trackingPin = C_SuperTrack.IsSuperTrackingUserWaypoint() end
    -- Only plain numbers and flags can be carried through a reload. Keep the original
    -- UiMapPoint in memory for a normal release. Never serialize a game object.
    s.record = { showNav = s.showNav, quest = s.quest, trackingPin = s.trackingPin }
    if s.pin and s.pin.position then
        s.record.previous = { map = s.pin.uiMapID, x = s.pin.position.x, y = s.pin.position.y }
    end
    state.saved = s
end

-- A quest chosen while our waypoint is out is the one to give back.
local function keepQuest(s)
    local q = C_SuperTrack.GetSuperTrackedQuestID and C_SuperTrack.GetSuperTrackedQuestID()
    if not q or q == 0 then return end
    s.quest = q
    if s.record then s.record.quest = q end
end

-- Our pin is no longer the one on the map. Another pin in its place is the player's choice and stays. When it
-- is just gone (a click on it in the map, another addon), it may come back with the next totem.
local function lostPin(pin)
    state.ours = false
    if pin then state.yielded = true else state.removed = true end
end
function N.NewTotem()
    if not state.removed then return end
    state.removed = "retry"
    ns.Track.Reset() ns.Camera.Reset() -- they gave up on the pin that is gone: start again
end

-- The player is using the marker for something else (and the setting says to respect that).
local function userBusy()
    if state.ours then return false end
    if C_Map.HasUserWaypoint and C_Map.HasUserWaypoint() then return true end
    local q = C_SuperTrack.GetSuperTrackedQuestID and C_SuperTrack.GetSuperTrackedQuestID()
    return q ~= nil and q ~= 0
end

-- Puts our waypoint `distance` yards from the player in direction `dir` (radians, 0 = north).
function N.Place(pn, pw, dir, map)
    local g = ns.db.ground
    if g.navAnchor == "free" and userBusy() then return false, "userWaypoint" end
    local d = g.navDistance or 15
    local ok, err = N.PlaceAt(pn, pw, d * math.cos(dir), d * math.sin(dir), map)
    if ok and ns.Recorder then ns.Recorder.Event("navPlace", dir, d) end
    return ok, err
end

-- Puts our waypoint at (pn + dn, pw + dw): north/west yards from the player's position (pn, pw).
function N.PlaceAt(pn, pw, dn, dw, map)
    if blocked() then return false, blocked() end
    if state.pending then return false, "releasing" end
    if not state.ours and ns.db and ns.db.ground and ns.db.ground.navAnchor == "free" and userBusy() then
        state.reason = "userWaypoint"
        return false, "userWaypoint"
    end
    -- A new pin chosen during this set of totems takes precedence over the tracker.
    local pin = currentPin()
    if state.ours and not N.IsOwnPin(pin) then lostPin(pin) end
    if state.removed and pin then state.removed, state.yielded = nil, true end
    if state.yielded or state.removed == true then return false, "userWaypoint" end
    local uiMap = C_Map.GetBestMapForUnit("player")
    if not uiMap then return false, "noMap" end
    local pos = C_Map.GetPlayerMapPosition(uiMap, "player")
    if not pos or not finite(pos.x) or not finite(pos.y) then return false, "noMapPos" end
    local mw, mh = C_Map.GetMapWorldSize(uiMap)
    if not finite(mw) or mw <= 0 or not finite(mh) or mh <= 0 then return false, "noMapSize" end
    -- the player's map position is now; (pn, pw) may be a few frames old: correct by the difference
    local cn, cw = ns.Tracker.PlayerPosition()
    if cn then dn, dw = dn + (pn - cn), dw + (pw - cw) end
    -- map x grows to the east (= minus west), map y grows to the south (= minus north)
    local mx, my = pos.x - dw / mw, pos.y - dn / mh
    if mx < 0.001 or mx > 0.999 or my < 0.001 or my > 0.999 then return false, "edgeOfMap" end
    saveUserState()
    local ok, placed = pcall(function()
        -- Forever returns false when a placement fails. Some clients and
        -- wrappers have no return value. Never advance the camera on false.
        if C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(uiMap, mx, my)) == false then return false end
        local record = state.saved.record
        record.map, record.x, record.y, record.confirmed = uiMap, mx, my, true
        AoEKingDB.ownPin, AoEKingDB.pendingShowNav = record, nil
        -- The game stores normalized coordinates at finite precision. Even
        -- a fraction of a milliyard affects the fit of a very small pattern.
        local actual = currentPin()
        if samePin(actual, record) then
            local a = actual.position
            dn, dw = dn + (my - a.y) * mh, dw + (mx - a.x) * mw
            record.x, record.y = a.x, a.y
        else
            record.confirmed = nil
        end
        if not (C_SuperTrack.IsSuperTrackingUserWaypoint and C_SuperTrack.IsSuperTrackingUserWaypoint()) then
            keepQuest(state.saved)
            C_SuperTrack.SetSuperTrackedUserWaypoint(true)
        end
        return true
    end)
    if not ok or not placed then
        if not state.ours and not AoEKingDB.ownPin then state.saved = nil end
        return false, "refused"
    end
    -- the game's own marker text ("30 yds") is not wanted: the frame keeps its position anyway. Some CVars
    -- cannot change in combat: then it waits (the marker still works)
    if SetCVar and GetCVar and GetCVar("showInGameNavigation") and GetCVar("showInGameNavigation") ~= "0" then
        pcall(SetCVar, "showInGameNavigation", "0")
    end
    local bn, bw = cn or pn, cw or pw
    state.changed = state.ours and (state.n ~= bn + dn or state.w ~= bw + dw)
    state.ours, state.n, state.w, state.map = true, bn + dn, bw + dw, map or state.map
    state.placedAt, state.lost, state.removed = GetTime(), nil, nil
    return true
end

local function trackingAnything()
    if C_SuperTrack.IsSuperTrackingAnything then return C_SuperTrack.IsSuperTrackingAnything() end
    if C_SuperTrack.IsSuperTrackingUserWaypoint and C_SuperTrack.IsSuperTrackingUserWaypoint() then return true end
    local q = C_SuperTrack.GetSuperTrackedQuestID and C_SuperTrack.GetSuperTrackedQuestID()
    return q ~= nil and q ~= 0
end

-- Keep the recovery record until every step succeeds. The one-second sweep runs even
-- when the ground layer has just been hidden. Never retry a map write every frame.
local function restore()
    local s = state.saved
    local own = AoEKingDB and AoEKingDB.ownPin
    if own and not s.mapDone then
        if not (C_Map and C_Map.HasUserWaypoint and C_Map.GetUserWaypoint) then return end
        local pin = currentPin()
        if not state.yielded and (not pin or N.IsOwnPin(pin)) then
            keepQuest(s)
            if not s.pin and own.previous then
                local p = own.previous
                s.pin = UiMapPoint.CreateFromCoordinates(p.map, p.x, p.y)
            end
            if s.pin then C_Map.SetUserWaypoint(s.pin) else C_Map.ClearUserWaypoint() end
            if N.IsOwnPin(currentPin()) and not N.IsOwnPin(s.pin) then
                error("The game has not released the AoE King waypoint yet.")
            end
            s.restoreTracking = true
        elseif s.quest and s.quest ~= 0 and not trackingAnything() then
            -- the player's new pin stays, and is not followed: the quest is followed again
            s.pin, s.restoreTracking = nil, true
        end
        s.mapDone = true
        state.ours = false
    end
    if s.restoreTracking then
        if s.quest and s.quest ~= 0 and C_SuperTrack.SetSuperTrackedQuestID then
            C_SuperTrack.SetSuperTrackedQuestID(s.quest)
        elseif s.pin and s.trackingPin ~= nil then
            C_SuperTrack.SetSuperTrackedUserWaypoint(s.trackingPin and true or false)
        end
        s.restoreTracking = nil
    end
    if s.showNav and s.showNav ~= "0" and SetCVar and GetCVar and GetCVar("showInGameNavigation") == "0" then
        AoEKingDB.pendingShowNav = s.showNav
    end
    state.reason = state.pending
    state.ours, state.saved, state.n, state.w = false, nil, nil, nil
    state.changed, state.lastX, state.lastY = nil, nil, nil
    state.pending, state.yielded, state.removed = nil, nil, nil
    if AoEKingDB then AoEKingDB.ownPin = nil end
    if ns.Recorder then ns.Recorder.Event("navRelease", state.reason) end
end

-- Combat may defer only the text setting. A new totem must still be able to use the map.
local function restoreText()
    local value = AoEKingDB.pendingShowNav
    if GetCVar("showInGameNavigation") == "0" then SetCVar("showInGameNavigation", value) end
    AoEKingDB.pendingShowNav = nil
end

function N.Retry()
    if state.pending and not blocked() then ns.Safe("navRestore", restore) end
    if AoEKingDB and AoEKingDB.pendingShowNav and not state.saved and not InCombatLockdown()
        and not blocked() and GetCVar and SetCVar then ns.Safe("navText", restoreText) end
end

function N.Release(why)
    if not state.saved or state.pending then return end
    state.pending = why or "released"
    N.Retry()
end

-- A logout with the map open can leave our last waypoint in the game.
function N.CleanupOld()
    local own = AoEKingDB and AoEKingDB.ownPin
    if state.saved or type(own) ~= "table" then return end
    state.saved = { showNav = own.showNav, quest = own.quest, trackingPin = own.trackingPin }
    N.Release("login")
end

-- Screen position (UIParent units) of our waypoint, or nil and why not.
function N.Measure(uiScale)
    if not state.ours then return nil, "notPlaced" end
    local pin = currentPin()
    if not N.IsOwnPin(pin) then
        lostPin(pin)
        return nil, "userWaypoint"
    end
    if C_SuperTrack.IsSuperTrackingUserWaypoint and not C_SuperTrack.IsSuperTrackingUserWaypoint() then
        return nil, "untracked"
    end
    local f = C_Navigation.GetFrame()
    if not f then return nil, "noFrame" end
    if C_Navigation.HasValidScreenPosition and not C_Navigation.HasValidScreenPosition() then return nil, "invalid" end
    if C_Navigation.WasClampedToScreen and C_Navigation.WasClampedToScreen() then return nil, "clamped" end
    local ok, x, y = pcall(f.GetCenter, f)
    if not ok then return nil, "refused" end
    if not finite(x) or not finite(y) then return nil, "invalid" end
    local ok2, sc = pcall(f.GetEffectiveScale, f)
    if not ok2 or not finite(sc) or sc <= 0 or not finite(uiScale) or uiScale <= 0 then return nil, "scale" end
    local k = sc / uiScale
    x, y = x * k, y * k
    -- After a move the navigation frame can still describe the previous
    -- point. Allow one extra frame only. Repeats on a fixed pin are valid.
    local stale = state.changed and x == state.lastX and y == state.lastY
    state.changed, state.lastX, state.lastY = nil, x, y
    if stale then return nil, "stale" end
    return x, y
end

-- Every frame from Ground.Update: keeps our waypoint usable and returns the measured point
-- { n, w, mx, my } (n/w relative to the player) or nil.
-- camYaw: where the camera looked last time it was solved (nil if never); facing: the character's.
-- Directions tried when the waypoint is off screen: camera forward first, then around the player.
local TURNS = { 0, 0.6, -0.6, 1.4, -1.4, math.pi }
function N.Update(pn, pw, map, camYaw, facing, uiScale, wanted)
    local g = ns.db.ground
    if N.probe then state.reason = "probe" return nil end -- /aoe probe owns the marker meanwhile
    if not wanted or g.navAnchor == "off" or not N.Available() then
        if state.ours or state.saved then N.Release(wanted and "off" or "notNeeded") end
        state.reason = not N.Available() and "unavailable" or "off"
        return nil
    end
    local now = GetTime()
    local need = not state.ours or state.map ~= map
    if state.ours and not need then
        local dn, dw = state.n - pn, state.w - pw
        local d = math.sqrt(dn * dn + dw * dw)
        if d < 8 or d > 40 then need = true end -- walked onto it or away from it
    end
    local x, y, why
    if not need then
        x, y, why = N.Measure(uiScale)
        if not x then
            state.lost = state.lost or now
            if now - state.lost > 0.4 then need = true end -- off screen: put it where we look
        else
            state.lost, state.attempt = nil, 0
            -- near the top or the sides of the screen one point fits two cameras: move it back to
            -- the middle of the view (the current reading is still used this frame)
            local W, H = UIParent:GetWidth(), UIParent:GetHeight()
            if (y > H * 0.8 or x < W * 0.12 or x > W * 0.88) and now - state.placedAt > 1.5 then
                state.recentre = true
            end
        end
    end
    if state.recentre and not need and now - state.tries > 0.5 and not blocked() then
        state.recentre = false
        state.tries = now
        local ok = N.Place(pn, pw, camYaw or facing or 0, map)
        if ok then
            local x2, y2 = N.Measure(uiScale)
            if x2 then x, y = x2, y2 end
        end
    end
    if need and now - state.tries > 0.5 then
        state.tries = now
        state.attempt = (state.attempt or 0) + 1
        local base = camYaw or facing or 0
        local dir = base + TURNS[((state.attempt - 1) % #TURNS) + 1]
        local ok, err = N.Place(pn, pw, dir, map)
        state.reason = ok and "placed" or err
        if ok then x, y, why = N.Measure(uiScale) end
    end
    if x then
        state.reason = "ok"
        return { n = state.n - pn, w = state.w - pw, mx = x, my = y }
    end
    if why then state.reason = why end
    return nil
end

-- 0.4.23 "fixed" mode: our waypoint stays on ONE world spot,
-- the middle of my totems, and is placed again only when that spot changes (another totem). The minimap
-- pin stands still where the totems are; the game projects that ground spot for us every frame.
-- tn, tw: the spot in world yards (UnitPosition axes). Returns { n, w, mx, my, dist } (n/w relative
-- to the player) or nil.
function N.Hold(pn, pw, map, tn, tw, uiScale)
    if N.probe then state.reason = "probe" return nil end
    local now = GetTime()
    local need = not state.ours or state.map ~= map or not state.n
        or math.abs(state.n - tn) > 0.3 or math.abs(state.w - tw) > 0.3
    if need and now - state.tries > 0.5 then
        state.tries = now
        local ok, err = N.PlaceAt(pn, pw, tn - pn, tw - pw, map)
        state.reason = ok and "held" or err
        if ok then
            state.held = true
            if ns.Recorder then ns.Recorder.Event("navHold", tn, tw) end
        end
    end
    if not state.ours then return nil end
    local x, y, why = N.Measure(uiScale)
    if not x then state.reason = why return nil end
    state.reason = "ok"
    local dn, dw = state.n - pn, state.w - pw
    return { n = dn, w = dw, mx = x, my = y, dist = math.sqrt(dn * dn + dw * dw) }
end

function N.Reason() return state.reason end
N.UserBusy = userBusy

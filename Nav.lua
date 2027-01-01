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

local drop -- lets go of the marker (see N.Watch)
local function isSecret(v) return ns.Tracker.IsSecret(v) end
local function finite(v)
    return not isSecret(v) and type(v) == "number" and v > -math.huge and v < math.huge
end

function N.Available()
    return not state.leaving and C_Navigation and C_Navigation.GetFrame and C_Map and C_Map.SetUserWaypoint and C_Map.ClearUserWaypoint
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
local function samePin(p, own, strict)
    if isSecret(p) or type(p) ~= "table" or type(own) ~= "table" then return false end
    local pos = p.position
    if isSecret(pos) or not pos or not finite(p.uiMapID) or p.uiMapID ~= own.map or not finite(own.x) or not finite(own.y)
        or not finite(pos.x) or not finite(pos.y) then return false end
    -- Older saved records only knew the requested coordinates. A new record
    -- can distinguish nearby player pins using the coordinates read back.
    local tolerance = (strict or own.confirmed ~= nil) and 1e-6 or 1e-4
    return math.abs(pos.x - own.x) < tolerance and math.abs(pos.y - own.y) < tolerance
end
-- A rejected read is not an empty slot. While status is unknown, leave
-- the map alone, including during deferred restoration of an earlier pin.
local function readPin()
    local has = C_Map.HasUserWaypoint()
    if isSecret(has) or type(has) ~= "boolean" then return nil, true end
    if not has then return nil end
    local p = C_Map.GetUserWaypoint()
    if isSecret(p) or type(p) ~= "table" or not finite(p.uiMapID) or isSecret(p.position)
        or not p.position or not finite(p.position.x) or not finite(p.position.y) then return nil, true end
    return p
end
local function currentPin()
    local ok, pin, unknown = pcall(readPin)
    if not ok or unknown then return nil, true end
    return pin
end
function N.IsOwnPin(p) return samePin(p, AoEKingDB and AoEKingDB.ownPin) end

-- What the player had before we took the marker over.
local function saveUserState()
    if state.saved then return true end
    local s = { showNav = GetCVar and GetCVar("showInGameNavigation") or nil }
    if isSecret(s.showNav) then return false end
    if s.showNav == "0" and AoEKingDB.pendingShowNav then s.showNav = AoEKingDB.pendingShowNav end
    local p, unknown = currentPin()
    if unknown then return false end
    if p and not N.IsOwnPin(p) then s.pin = p end
    if C_SuperTrack.GetSuperTrackedQuestID then s.quest = C_SuperTrack.GetSuperTrackedQuestID() end
    if s.pin and C_SuperTrack.IsSuperTrackingUserWaypoint then s.trackingPin = C_SuperTrack.IsSuperTrackingUserWaypoint() end
    if isSecret(s.quest) or isSecret(s.trackingPin) then return false end
    -- Only plain numbers and flags can be carried through a reload. Keep the original
    -- UiMapPoint in memory for a normal release. Never serialize a game object.
    s.record = { showNav = s.showNav, quest = s.quest, trackingPin = s.trackingPin }
    if s.pin and s.pin.position then
        s.record.previous = { map = s.pin.uiMapID, x = s.pin.position.x, y = s.pin.position.y }
    end
    state.saved = s
    return true
end

-- A quest chosen while our waypoint is out is the one to give back.
local function keepQuest(s)
    local q = C_SuperTrack.GetSuperTrackedQuestID and C_SuperTrack.GetSuperTrackedQuestID()
    if isSecret(q) then return false end
    if q and q ~= 0 then
        s.quest = q
        if s.record then s.record.quest = q end
    end
    return true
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

function N.QuestBusy()
    if C_SuperTrack.GetSuperTrackedQuestID then
        local ok, q = pcall(C_SuperTrack.GetSuperTrackedQuestID)
        if not ok or isSecret(q) or (q ~= nil and q ~= 0) then return true end
    end
    return false
end

-- The player is using the marker for something else (and the setting says to respect that).
local function userBusy()
    if state.ours then return false end
    local pin, unknown = currentPin()
    if unknown or pin then return true end
    return N.QuestBusy()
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
local function placeAt(pn, pw, dn, dw, map)
    if state.leaving then return false, "leaving" end
    if blocked() then return false, blocked() end
    if state.pending then return false, "releasing" end
    if not state.ours and ns.db and ns.db.ground and ns.db.ground.navAnchor == "free" and userBusy() then
        state.reason = "userWaypoint"
        return false, "userWaypoint"
    end
    -- A new pin chosen during this set of totems takes precedence over the tracker.
    local pin, unknown = currentPin()
    if unknown then return false, "refused" end
    if (state.ours or state.unconfirmed) and not N.IsOwnPin(pin) then
        state.unconfirmed = nil
        lostPin(pin)
    end
    if state.removed and pin then state.removed, state.yielded = nil, true end
    if state.yielded or state.removed == true then return false, "userWaypoint" end
    local uiMap, pos, mw, mh
    if map and map < 0 then
        local i = ns.Instance.state
        if i.map ~= map or not ns.Instance.CanNavigate() then return false, "refused" end
        pos = i.coords
        uiMap, mw, mh = pos.ui, pos.width, pos.height
    else
        uiMap = C_Map.GetBestMapForUnit("player")
        if not finite(uiMap) then return false, "noMap" end
        pos = C_Map.GetPlayerMapPosition(uiMap, "player")
        if isSecret(pos) or not pos or not finite(pos.x) or not finite(pos.y) then return false, "noMapPos" end
        mw, mh = C_Map.GetMapWorldSize(uiMap)
        if not finite(mw) or mw <= 0 or not finite(mh) or mh <= 0 then return false, "noMapSize" end
    end
    -- the player's map position is now; (pn, pw) may be a few frames old: correct by the difference
    local cn, cw = ns.Tracker.PlayerPosition()
    if cn then dn, dw = dn + (pn - cn), dw + (pw - cw) end
    -- map x grows to the east (= minus west), map y grows to the south (= minus north)
    local mx, my = pos.x - dw / mw, pos.y - dn / mh
    if mx < 0.001 or mx > 0.999 or my < 0.001 or my > 0.999 then return false, "edgeOfMap" end
    if not saveUserState() then return false, "refused" end
    local ok, placed = pcall(function()
        -- Forever returns false when a placement fails. Some clients and
        -- wrappers have no return value. Never advance the camera on false.
        local set = C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(uiMap, mx, my))
        if not isSecret(set) and set == false then return false end
        local record = state.saved.record
        -- Only legacy records without this flag use the old wide tolerance.
        -- An unreadable write must never match a nearby replacement pin.
        record.map, record.x, record.y, record.confirmed = uiMap, mx, my, false
        AoEKingDB.ownPin, AoEKingDB.pendingShowNav = record, nil
        state.unconfirmed = true
        local actual = currentPin()
        if not samePin(actual, record) then return false end
        local a = actual.position
        dn, dw = dn + (my - a.y) * mh, dw + (mx - a.x) * mw
        record.x, record.y, record.confirmed = a.x, a.y, true
        local tracking = C_SuperTrack.IsSuperTrackingUserWaypoint and C_SuperTrack.IsSuperTrackingUserWaypoint()
        if isSecret(set) or isSecret(tracking) then return false end
        if not tracking then
            if map and map < 0 and (tracking ~= false or N.QuestBusy()) then return false end
            if not keepQuest(state.saved) then return false end
            local followed = C_SuperTrack.SetSuperTrackedUserWaypoint(true)
            if isSecret(followed) or followed == false then return false end
        end
        return true
    end)
    if not ok or not placed then
        if state.unconfirmed then state.ours = false end
        if not state.ours and not AoEKingDB.ownPin then state.saved = nil end
        return false, "refused"
    end
    state.unconfirmed = nil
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

function N.PlaceAt(...)
    local ok, placed, why = pcall(placeAt, ...)
    if not ok then return false, "refused" end
    return placed, why
end

local function trackingAnything()
    if C_SuperTrack.IsSuperTrackingAnything then
        local v = C_SuperTrack.IsSuperTrackingAnything()
        return isSecret(v) or v ~= false
    end
    if C_SuperTrack.IsSuperTrackingUserWaypoint then
        local v = C_SuperTrack.IsSuperTrackingUserWaypoint()
        if isSecret(v) or v ~= false then return true end
    end
    return N.QuestBusy()
end

-- The map write and the first readable confirmation may straddle a loading
-- screen or reload. Only the original pin may inherit its old tracking state.
local function returned(pin, own)
    if not own.restoring then return false end
    if not own.previous then return pin == nil end
    return samePin(pin, own.previous, true)
end

-- Keep the recovery record until every step succeeds. The one-second sweep runs even
-- when the ground layer has just been hidden. Never retry a map write every frame.
local function restore()
    local s = state.saved
    local own = AoEKingDB and AoEKingDB.ownPin
    if own then
        local pin, unknown = currentPin()
        if unknown or not keepQuest(s) then return end
        if not state.yielded and not returned(pin, own) and (not pin or N.IsOwnPin(pin)) then
            if not s.pin and own.previous then
                local p = own.previous
                s.pin = UiMapPoint.CreateFromCoordinates(p.map, p.x, p.y)
                if not s.pin then return end
            end
            own.restoring = true
            if s.pin then C_Map.SetUserWaypoint(s.pin)
            elseif pin then C_Map.ClearUserWaypoint() end
            pin, unknown = currentPin()
            if unknown then return end
            -- A declined write can also leave an empty slot. Keep the
            -- original coordinates and retry without replacing another pin.
            if not returned(pin, own) and (not pin or N.IsOwnPin(pin)) then return end
        end
        state.ours = false
        local matches = not state.yielded and returned(pin, own)
        local result
        if s.quest and s.quest ~= 0 and C_SuperTrack.SetSuperTrackedQuestID then
            if matches or not trackingAnything() then
                result = C_SuperTrack.SetSuperTrackedQuestID(s.quest)
            end
        elseif matches and own.previous and s.trackingPin ~= nil then
            result = C_SuperTrack.SetSuperTrackedUserWaypoint(s.trackingPin and true or false)
        end
        if isSecret(result) or result == false then return end
    end
    if s.showNav and s.showNav ~= "0" and SetCVar and GetCVar and GetCVar("showInGameNavigation") == "0" then
        AoEKingDB.pendingShowNav = s.showNav
    end
    state.reason = state.pending
    state.ours, state.saved, state.n, state.w = false, nil, nil, nil
    state.changed, state.lastX, state.lastY = nil, nil, nil
    state.pending, state.yielded, state.removed, state.unconfirmed = nil, nil, nil, nil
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
    drop()
    N.Retry()
end

-- Release before the map APIs disappear. A late drawing pass during the
-- loading screen must not recreate our pin. Retry the normal restore on entry.
function N.LeaveWorld()
    state.leaving = true
    N.Release("leaving")
end

function N.EnterWorld()
    state.leaving, state.tries = nil, -1e9
end

-- A logout with the map open can leave our last waypoint in the game.
function N.CleanupOld()
    local own = AoEKingDB and AoEKingDB.ownPin
    if state.saved or type(own) ~= "table" then return end
    state.saved = { showNav = own.showNav, quest = own.quest, trackingPin = own.trackingPin, record = own }
    N.Release("login")
end

-- Forever can rebuild the visible diamond on a zone transition even when
-- showInGameNavigation is unavailable. The projected point is a DIFFERENT
-- frame. Only ask the game's own artwork to fade for a short interval.
-- Never change target-state alpha tables or hide/replace a navigation frame.
local function fadePin(f)
    local visual = SuperTrackedFrame
    if not visual or visual == f or visual.navFrame ~= f or type(visual.ForceTransparentUntil) ~= "function"
        or visual.IsForbidden and visual:IsForbidden() or visual.IsProtected and visual:IsProtected()
        or state.pending or state.leaving or not C_SuperTrack.IsSuperTrackingUserWaypoint
        or not AoEKingDB.ownPin or not AoEKingDB.ownPin.confirmed then return end
    if C_SuperTrack.GetHighestPrioritySuperTrackingType then
        local kind = C_SuperTrack.GetHighestPrioritySuperTrackingType()
        if isSecret(kind) or not Enum or not Enum.SuperTrackingType or kind == nil
            or kind ~= Enum.SuperTrackingType.UserWaypoint then return end
    elseif N.QuestBusy() then return end
    local now, untilTime = GetTime(), visual.transparentUntil
    if isSecret(untilTime) or untilTime ~= nil and (not finite(untilTime) or untilTime > now+0.08) then return end
    visual:ForceTransparentUntil(now+0.15)
    state.fade = true
end

-- ---------------------------------------------------------------------------------------------------
-- The marker of the picture that is being made
-- ---------------------------------------------------------------------------------------------------
-- Addons run first; then the game turns the camera, moves its marker and draws. What N.Measure reads is the
-- picture before, and while the camera turned the rest had to be guessed. But the game's own diamond is an
-- ordinary frame anchored to the marker, and in every picture it is exactly on its spot (1.1.2, measured in a
-- video: 1 px off, where the reading before was 7 to 11 px behind). So a frame that reaches from the corner of
-- the screen to the marker changes its size after the addons and before the picture, and the game says so.
-- That is one public function seen at another moment: the marker may be read anyway. Nameplates stay untouched.
-- * The corner steps one unit to and fro: the word also comes when the marker stands still. The picture in which
--   the camera stops needs it most.
-- * Nobody is told before the word agreed PROVEN times with what the next frame read of a moving marker. One
--   disagreement starts the count again.
local PROVEN, SAME, RIM, WORDS, STALE = 3, 0.05, 24, 4, 0.05
local watch = { good = 0, need = PROVEN, heard = 0, agreed = 0, wrong = 0, missed = 0, twice = 0, step = 0 }
N.watch = watch

-- Where the marker is, or nil when the word says nothing about it.
local function spot(x, y)
    if not finite(x) or not finite(y) then return nil end
    if C_Navigation.HasValidScreenPosition then
        local valid = C_Navigation.HasValidScreenPosition()
        if isSecret(valid) or not valid then return nil end
    end
    if C_Navigation.WasClampedToScreen then
        local clamped = C_Navigation.WasClampedToScreen()
        if isSecret(clamped) or clamped then return nil end
    end
    x, y = x + watch.left - watch.step, y + watch.bottom
    if x < RIM or y < RIM or x > UIParent:GetWidth() - RIM or y > UIParent:GetHeight() - RIM then return nil end
    return x, y
end

local function listen(x, y)
    x, y = spot(x, y)
    if not (x or watch.x) then return end
    watch.x, watch.y = x, y -- (a second word without a place takes the first one back)
    if watch.good >= PROVEN then watch.call(x, y) end
end

local function fault(err)
    watch.error = isSecret(err) and "secret" or tostring(err)
    watch.good, watch.armed = 0, false
end

drop = function()
    watch.on, watch.armed = nil, false
    if watch.frame then pcall(watch.frame.ClearAllPoints, watch.frame) end
end

local function hang(f)
    local s = watch.frame
    watch.on = nil
    s:ClearAllPoints()
    s:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", -watch.step, 0)
    s:SetPoint("TOPRIGHT", f, "CENTER", 0, 0)
    watch.on = f
end

local function arm(call)
    local now = GetTime()
    if watch.pause and now < watch.pause then return end
    local s = watch.frame
    if not s then
        s = CreateFrame("Frame", nil, UIParent)
        s:SetFrameStrata("BACKGROUND")
        if s.EnableMouse then s:EnableMouse(false) end
        s:SetScript("OnSizeChanged", function(_, x, y)
            if not watch.armed then return end
            watch.words = watch.words + 1
            -- (too late: that is the word of another picture, in which the addon drew nothing)
            if watch.words > WORDS or GetTime() - watch.t > STALE then watch.armed = false return end
            local ok, err = pcall(listen, x, y)
            if not ok then fault(err) end
        end)
        -- the game can make a new marker: its own diamond lets go and takes hold again in the same way
        s:SetScript("OnEvent", function(_, event)
            if event == "NAVIGATION_FRAME_DESTROYED" then
                watch.on = nil
                pcall(s.ClearAllPoints, s)
            elseif state.ours then
                pcall(function()
                    local f = C_Navigation.GetFrame()
                    if not isSecret(f) and f then hang(f) end
                end)
            end
        end)
        pcall(s.RegisterEvent, s, "NAVIGATION_FRAME_CREATED")
        pcall(s.RegisterEvent, s, "NAVIGATION_FRAME_DESTROYED")
        watch.frame = s
    end
    local f = C_Navigation.GetFrame()
    if isSecret(f) then return end
    watch.step = 1 - watch.step
    if not f then
        watch.on = nil
    elseif f ~= watch.on then
        hang(f)
    else
        s:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", -watch.step, 0)
    end
    local left, bottom = UIParent:GetLeft(), UIParent:GetBottom()
    watch.left, watch.bottom = finite(left) and left or 0, finite(bottom) and bottom or 0
    watch.call, watch.t, watch.words, watch.wait, watch.armed = call, now, 0, true, true
end

-- call(x, y) hears where the marker is in the picture of this frame (UIParent units), before it is drawn.
-- Without call: nobody listens (the start of every frame).
function N.Watch(call)
    watch.armed = false
    if not call then return end
    watch.x, watch.y, watch.wait = nil, nil, nil
    if not state.ours then return end
    local ok, err = pcall(arm, call)
    if not ok then
        -- refused: the circles stay with the guess, and it is not asked for every frame
        drop()
        fault(err)
        watch.pause = GetTime() + 10
    end
end

-- What was heard in the last picture has to be what this frame reads.
local function confirm(x, y)
    local hx, hy, ox, oy = watch.x, watch.y, state.lastX, state.lastY
    watch.x, watch.y, watch.lastX, watch.lastY = nil, nil, hx, hy
    if GetTime() - watch.t > 0.25 then return end
    local moved = ox and (math.abs(x - ox) > 0.5 or math.abs(y - oy) > 0.5)
    if hx then
        watch.heard = watch.heard + 1
        if watch.words > 1 then watch.twice = watch.twice + 1 end
        if math.abs(x - hx) > SAME or math.abs(y - hy) > SAME then
            watch.good, watch.wrong = 0, watch.wrong + 1
        elseif moved then
            watch.good, watch.agreed = math.min(watch.good + 1, PROVEN), watch.agreed + 1
        end
    elseif moved then
        watch.missed = watch.missed + 1
        watch.on = nil -- it takes hold again
    end
end

-- Screen position (UIParent units) of our waypoint, or nil and why not.
local function measure(uiScale)
    local waited = watch.wait
    watch.wait, watch.lastX, watch.lastY = nil, nil, nil
    if not state.ours then return nil, "notPlaced" end
    local pin, unknown = currentPin()
    if unknown then return nil, "refused" end
    if not N.IsOwnPin(pin) then
        lostPin(pin)
        return nil, "userWaypoint"
    end
    local tracking
    if C_SuperTrack.IsSuperTrackingUserWaypoint then
        tracking = C_SuperTrack.IsSuperTrackingUserWaypoint()
        if isSecret(tracking) then return nil, "refused" end
        if not tracking then return nil, "untracked" end
    end
    local f = C_Navigation.GetFrame()
    if isSecret(f) then return nil, "refused" end
    if not f then return nil, "noFrame" end
    if tracking == true and SuperTrackedFrame then pcall(fadePin, f) end
    if C_Navigation.HasValidScreenPosition then
        local valid = C_Navigation.HasValidScreenPosition()
        if isSecret(valid) then return nil, "refused" end
        if not valid then return nil, "invalid" end
    end
    if C_Navigation.WasClampedToScreen then
        local clamped = C_Navigation.WasClampedToScreen()
        if isSecret(clamped) then return nil, "refused" end
        if clamped then return nil, "clamped" end
    end
    local ok, x, y = pcall(f.GetCenter, f)
    if not ok then return nil, "refused" end
    if not finite(x) or not finite(y) then return nil, "invalid" end
    local ok2, sc = pcall(f.GetEffectiveScale, f)
    if not ok2 or not finite(sc) or sc <= 0 or not finite(uiScale) or uiScale <= 0 then return nil, "scale" end
    local k = sc / uiScale
    x, y = x * k, y * k
    if waited then confirm(x, y) end
    -- After a move the navigation frame can still describe the previous
    -- point. Allow one extra frame only. Repeats on a fixed pin are valid.
    local stale = state.changed and x == state.lastX and y == state.lastY
    state.changed, state.lastX, state.lastY = nil, x, y
    if stale then return nil, "stale" end
    return x, y
end

function N.Measure(uiScale)
    local ok, x, y = pcall(measure, uiScale)
    if not ok then return nil, "refused" end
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

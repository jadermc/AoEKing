-- Player layout only. The tests do not give the addon a camera or a map pose
-- unless the case explicitly asks for an API that provides that information.
return function(test, setup, M, cast, frames, eq, check, near, out, truth)
    local function visible(ns, slot)
        local d = ns.Ground._drawings["e"..slot]
        if not d or d.hidden then return false end
        for _, l in ipairs(d.lines) do if l:IsShown() then return true end end
        return false
    end
    local function update(n, dt)
        for j=1,n or 1 do
            M.Advance(dt or 1/60)
            M.Update(AoEKingGround, dt or 1/60)
        end
    end
    local function done(id, guid)
        M.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", guid or "spell", id)
    end
    local function player(name, kind, fn, build)
        test("instances: "..name, function()
            local oldTarget, oldChan, oldSave = SpellIsTargeting, UnitChannelInfo, SaveView
            local oldForm, oldInfo, oldID = GetShapeshiftForm, GetShapeshiftFormInfo, GetShapeshiftFormID
            local oldFall = IsFalling
            local oldKey,oldDown,oldBind,oldKB,oldFocus,oldMod = GetBindingKey, IsKeyDown, GetBindingAction,
                C_KeyBindings, GetCurrentKeyBoardFocus, IsModifierKeyDown
            local ok, err = pcall(function()
                local ns = setup({playerBuild=build or true, spawn=true})
                local sim = {speed=0, moving=false, pitch=math.rad(42), x=960, y=450, others=0, saves=0}
                M.instance, M.instanceType, M.zoom = true, kind, 19
                ns.db.ground.aimHeight = 2.234
                UnitPosition = function(unit)
                    if unit ~= "player" then sim.others = sim.others+1 end
                    return nil,nil,nil,389
                end
                GetPlayerFacing = function() return nil end
                C_Map.GetPlayerMapPosition = function(_, unit)
                    if unit ~= "player" then sim.others = sim.others+1 end
                    return nil
                end
                GetUnitSpeed = function(unit)
                    if unit ~= "player" then sim.others = sim.others+1 end
                    return sim.speed
                end
                IsPlayerMoving = function() return sim.moving end
                GetCursorPosition = function() return sim.x, sim.y end
                SaveView = function() sim.saves=sim.saves+1 end
                SpellIsTargeting = function() return sim.aiming end
                M.FireEvent("PLAYER_ENTERING_WORLD")
                sim.navigation = function()
                    M.navOn,M.facing,M.zoom = true,0.2,18
                    M.positions.player = {0.001,0.001,389}
                    UnitPosition = function(u)
                        if u ~= "player" then sim.others=sim.others+1 end
                        return M.positions.player[1],M.positions.player[2],0,389
                    end
                    GetPlayerFacing = function() return M.facing end
                    C_Map.GetPlayerMapPosition = function(_,u)
                        if u ~= "player" then sim.others=sim.others+1 end
                        return {x=0.5-M.positions.player[2]/M.mapW,y=0.5-M.positions.player[1]/M.mapH}
                    end
                end
                sim.camera = function()
                    local c = ns.Ground.BaseCamera()
                    c.yaw, c.pitch = 0, sim.pitch
                    return c
                end
                sim.aimAt = function(n,w)
                    local x,y = ns.Ground.Project(sim.camera(),n,w,0)
                    local scale = UIParent:GetEffectiveScale()
                    sim.x, sim.y = x*scale, y*scale
                end
                sim.align = function()
                    sim.aimAt(0,0)
                    SlashCmdList.AOEKING("align")
                end
                fn(ns, ns.Tracker, ns.Ground, sim)
                eq(sim.others,0,"positions of other units")
                eq(sim.saves,0,"overwrites a camera view")
                eq(ns.Dev,nil)
                eq(ns.Recorder,nil)
                eq(#ns.log,0,table.concat(ns.log," | "))
                check(not ns.Ground._paused, "ground circuit breaker hit")
            end)
            SpellIsTargeting, UnitChannelInfo, SaveView = oldTarget, oldChan, oldSave
            GetShapeshiftForm, GetShapeshiftFormInfo, GetShapeshiftFormID = oldForm, oldInfo, oldID
            IsFalling = oldFall
            GetBindingKey, IsKeyDown, GetBindingAction, C_KeyBindings, GetCurrentKeyBoardFocus, IsModifierKeyDown =
                oldKey,oldDown,oldBind,oldKB,oldFocus,oldMod
            M.instance, M.instanceType, M.mouselook = false, nil, false
            if not ok then error(err,0) end
        end)
    end

    for _, issue in ipairs({"empty response","hidden","error"}) do
        player("temporary totem API failure: "..issue,"party",function(ns,T,G,sim)
            sim.align()
            local read = GetTotemInfo
            GetTotemInfo = function()
                if issue=="error" then error("unavailable") end
                if issue=="hidden" then return M.Secret() end
            end
            cast(4,8512) update(3)
            local air = T.active[4]
            M.Advance(1.2)
            M.FireEvent("PLAYER_TOTEM_UPDATE",4)
            eq(T.IsSlotEmpty(4),false,"a readable duration still proves occupancy")
            eq(T.active[4],air,"discarded a confirmed cast")
            ns.Instance.Rotate() update(2)
            check(air.map~=ns.Instance.state.map)
            check(not ns.Instance.LostTotem(4),"unknown identity must not allow a new anchor")
            GetTotemInfo=read
            M.FireEvent("PLAYER_REGEN_ENABLED")
            eq(ns.Instance.LostTotem(4),air)
            eq(air.expires,M.totems[4].start+M.totems[4].duration)
            M.totems[4]=nil
            M.FireEvent("PLAYER_TOTEM_UPDATE",4)
            eq(T.active[4],nil)
        end)
    end

    player("live guide and API state appear before settings without a recorder","party",function(ns,T,G,sim)
        UnitPosition=function() return M.Secret(),M.Secret(),nil,389 end
        cast(4,8512) update(2)
        local D=ns.InstanceGuide
        D.offer:Click()
        SlashCmdList.AOEKING("diag")
        local report=ns.Config._diagPopup.box.edit:GetText()
        check(report:find("party: position=local",1,true)<report:find("ground:",1,true))
        check(report:find("unitRead=hidden guide=feet",1,true))
        D.Cancel()
        check(ns.DiagnosticReport():find("unitRead=hidden guide=-",1,true))
        eq(ns.Recorder,nil)
    end)

    player("a recording in a dungeon keeps every state of the alignment, without places or names","party",function(ns,T,G,sim)
        ns.RecorderModule.Command("60")
        update(40)
        sim.align()
        cast(4,8512) update(60)
        ns.RecorderModule.Command("stop")
        local said, states = {}, 0
        for _, e in ipairs(AoEKingDB.diag.events) do
            if e[2]=="instance" then
                states = states+1
                said[#said+1] = e[4]
                check(e[4]:find("party: position=",1,true), e[4])
            end
        end
        local text = table.concat(said,"\n")
        check(states>=2 and states<=6, "states "..states.."\n"..text)
        check(text:find("position=local",1,true), text)
        check(not text:find(UnitName("player"),1,true), "a name")
        check(ns.DiagnosticReport():find("\npicture: proven=",1,true))
        ns.RecorderModule.Command("clear")
        eq(AoEKingDB.diag,nil)
    end)

    -- An orbit invalidates pitch. It need not move the local origin if the
    -- game reports rest and still gives an absolute heading on every frame.
    for _, signal in ipairs({"look","drag","turn","lost heading","step","gap","lost motion","control"}) do
        player("stationary origin during camera motion: "..signal,"party",function(ns,T,G,sim)
            local heading = 0
            GetPlayerFacing = function() return heading end
            sim.align()
            cast(1,8227) cast(4,8512) update(3)
            local fire, air = T.active[1], T.active[4]
            local original, n, w, expiry = fire.map, air.n, air.w, air.expires
            check(visible(ns,1) and visible(ns,4))
            if signal=="drag" then M.mouselook=true
            elseif signal=="turn" then M.FireEvent("PLAYER_STARTED_TURNING")
            else M.FireEvent("PLAYER_STARTED_LOOKING") end
            update(2)
            check(not visible(ns,1) and not visible(ns,4))
            heading = 1.1
            if signal=="lost heading" then heading=nil
            elseif signal=="step" then M.FireEvent("PLAYER_STARTED_MOVING") sim.moving,sim.speed=true,7
            elseif signal=="gap" then update(1,0.4)
            elseif signal=="lost motion" then sim.moving,sim.speed=nil,nil
            elseif signal=="control" then M.FireEvent("PLAYER_CONTROL_LOST") end
            update(5)
            if signal=="step" then M.FireEvent("PLAYER_STOPPED_MOVING") end
            if signal=="control" then M.FireEvent("PLAYER_CONTROL_GAINED") end
            heading,sim.moving,sim.speed,M.mouselook=1.1,false,0,false
            M.FireEvent(signal=="turn" and "PLAYER_STOPPED_TURNING" or "PLAYER_STOPPED_LOOKING")
            update(3)
            if signal~="turn" then check(not visible(ns,4),"unmeasured pitch reused") end
            sim.align() update(3)
            if signal=="look" or signal=="drag" or signal=="turn" then
                eq(ns.Instance.state.map,original,"lost local origin while stationary")
                check(visible(ns,1) and visible(ns,4))
                eq(T.active[4],air) eq(air.n,n) eq(air.w,w) eq(air.expires,expiry)
                near(G._lastBase.yaw,heading)
                local x,y=G.Project(G._lastBase,n,w,0)
                near(G._drawings.e4.cx,x,1e-6) near(G._drawings.e4.cy,y,1e-6)
            else
                check(ns.Instance.state.map~=original)
                check(not visible(ns,1) and not visible(ns,4),"unreliable origin reused")
            end
            eq(M.navSetCount,0)
        end)
    end

    for _, kind in ipairs({"party","raid"}) do
        player(kind.." without coordinates: align from feet, own totem respects the element offset",kind,function(ns,T,G,sim)
            M.combat = true
            UIParent:SetScale(0.73)
            UIParent:SetSize(2560/0.73,1440/0.73)
            sim.align()
            cast(1,8190)
            update(3)
            local reg = T.active[1]
            check(reg and reg.map < 0)
            near(reg.n,3*math.cos(ns.SPAWN_ANGLE[1]))
            near(reg.w,3*math.sin(ns.SPAWN_ANGLE[1]))
            eq(G._mode,"instance")
            near(G._lastBase.pitch,sim.pitch,1e-8)
            check(visible(ns,1))
            local x,y = G.Project(sim.camera(),reg.n,reg.w,0)
            near(G._drawings.e1.cx,x,1e-7) near(G._drawings.e1.cy,y,1e-7)
            eq(M.navSetCount,0)
            M.zoom = 24
            update()
            near(G._lastBase.zoom,24)
            near(G._lastBase.pitch,sim.pitch,1e-8)
            M.FireEvent("PLAYER_LOGOUT")
            eq(ns.db.keptTotems,nil)
        end)

        player(kind.." direct player position and live camera work with no developer modules",kind,function(ns,T,G,sim)
            sim.navigation()
            update()
            done(26573)
            frames(100,60)
            eq(G._mode,"nav")
            check(visible(ns,ns.AREAS[26573].slot))
            check(M.navSetCount > 0)
            M.instance, M.instanceType = false, nil
            M.FireEvent("PLAYER_ENTERING_WORLD")
            eq(next(T.active),nil)
            eq(M.userPin,nil)
            check(not ns.Nav.state.ours)
        end)
    end

    for _,case in ipairs({"unknown pin","quest","personal pin","protected frame","secret frame","refused map","no frame","access lost"}) do
        player("marker safety: "..case,"party",function(ns,T,G,sim)
            sim.navigation()
            update()
            sim.align()
            local before
            if case == "unknown pin" then C_Map.HasUserWaypoint = function() return M.Secret() end
            elseif case == "quest" then M.superQuest = 438
            elseif case == "personal pin" then
                before = UiMapPoint.CreateFromCoordinates(1415,0.45,0.557)
                M.userPin = before
            elseif case == "protected frame" then C_Navigation.GetFrame=function() error("protected") end
            elseif case == "secret frame" then C_Navigation.GetFrame=function() return M.Secret() end
            elseif case == "refused map" then C_Map.CanSetUserWaypointOnMap=function() error("refused") end
            elseif case == "no frame" then C_Navigation.GetFrame=function() end end
            done(26573)
            if case == "access lost" then
                frames(100,60)
                eq(G._mode,"nav")
                check(ns.Nav.state.ours)
                C_Navigation.GetFrame=function() error("closed in combat") end
            end
            M.combat=true
            update(90)
            local none = case ~= "no frame" and case ~= "access lost"
            if none then eq(M.navSetCount,0) end
            eq(M.userPin,before)
            if case == "quest" then eq(M.superQuest,438) end
            if case ~= "access lost" then check(visible(ns,ns.AREAS[26573].slot)) end
            check(not ns.Nav.state.ours and not ns.Nav.state.pending)
            local count = M.navSetCount
            update(70)
            eq(M.navSetCount,count)
        end)
    end

    player("player changes the waypoint in a raid, never reclaim it","raid",function(ns,T,G,sim)
        sim.navigation()
        update()
        done(26573)
        frames(90,60)
        check(ns.Nav.state.ours)
        local personal = UiMapPoint.CreateFromCoordinates(1415,0.711,0.613)
        M.userPin=personal
        update(50)
        eq(M.userPin,personal)
        check(not ns.Nav.state.ours)
    end)

    for _,choice in ipairs({"new quest","disabled","hidden"}) do
        player("camera yields immediately when tracking changes: "..choice,"raid",function(ns,T,G,sim)
            sim.navigation()
            update()
            done(26573)
            frames(90,60)
            check(ns.Nav.state.ours)
            local before = M.navSetCount
            local track = C_SuperTrack.SetSuperTrackedUserWaypoint
            local claimed = 0
            C_SuperTrack.SetSuperTrackedUserWaypoint = function(v)
                if v then claimed = claimed+1 end
                return track(v)
            end
            if choice=="new quest" then C_SuperTrack.SetSuperTrackedQuestID(456)
            elseif choice=="disabled" then track(false)
            else C_SuperTrack.IsSuperTrackingUserWaypoint=function() return M.Secret() end end
            update(65)
            eq(claimed,0,"reclaimed tracking")
            eq(M.navSetCount,before,"moved marker again")
            if choice=="new quest" then eq(M.superQuest,456) end
            eq(M.userPin,nil)
            check(not ns.Nav.state.ours)
        end)
    end

    for _,case in ipairs({"different","nothing","hidden return","hidden flag"}) do
        player("a marker without confirmation cannot take over tracking: "..case,"party",function(ns,T,G,sim)
            sim.navigation()
            update()
            sim.align()
            local original = C_Map.SetUserWaypoint
            local other = UiMapPoint.CreateFromCoordinates(1415,0.51,0.6)
            local claimed = 0
            C_SuperTrack.SetSuperTrackedUserWaypoint = function(v)
                if v then claimed = claimed+1 end
                M.superPin=v
            end
            C_Map.SetUserWaypoint = function(p)
                if case=="nothing" then return end
                original(case=="different" and other or p)
                if case=="hidden return" then return M.Secret() end
                return true
            end
            if case=="hidden flag" then C_SuperTrack.IsSuperTrackingUserWaypoint=function() return M.Secret() end end
            done(26573)
            update(80)
            eq(claimed,0)
            eq(M.userPin,case=="different" and other or nil)
            check(not ns.Nav.state.ours and not ns.Nav.state.pending)
            check(visible(ns,ns.AREAS[26573].slot))
        end)
    end

    player("outdoor measurement carries only camera geometry through a portal","party",function(ns,T,G,sim)
        local unit,face,point = UnitPosition,GetPlayerFacing,C_Map.GetPlayerMapPosition
        M.instance,M.instanceType = false,nil
        sim.navigation()
        M.facing = truth.yaw
        ns.db.ground.aimHeight = 1.8
        M.FireEvent("PLAYER_ENTERING_WORLD")
        cast(1,8190)
        frames(110,60)
        eq(G._mode,"nav")
        local pitch = G._lastBase.pitch
        M.instance,M.instanceType = true,"party"
        UnitPosition,GetPlayerFacing,C_Map.GetPlayerMapPosition = unit,face,point
        M.FireEvent("PLAYER_ENTERING_WORLD")
        eq(next(T.active),nil)
        eq(M.userPin,nil)
        cast(1,8190) update(3)
        eq(G._mode,"instance")
        check(visible(ns,1))
        near(G._lastBase.pitch,pitch,1e-6)
        near(G._lastBase.pitch,truth.pitch,0.015)
        local text = ns.DiagnosticReport()
        check(text:find("party: position=local",1,true))
        check(text:find("camera=held",1,true))
        M.instanceType = "raid"
        M.FireEvent("PLAYER_ENTERING_WORLD")
        update()
        sim.align() cast(1,8190) update()
        text=ns.DiagnosticReport()
        check(text:find("camera=held",1,true))
        check(text:find("raid: position=local",1,true))
        check(text:find("camera=feet",1,true))
        check(not text:find("Muumuu",1,true))
        check(not text:find("0.001",1,true))
    end)

    player("aura follows the player when movement is unavailable, fixed spells do not","raid",function(ns,T,G,sim)
        M.group={{unit="player",classToken="PALADIN"}}
        GetShapeshiftForm = function() return 1 end
        GetShapeshiftFormInfo = function() return 0,true,true,465 end
        ns.db.helps.auraRing = true
        M.zoom = 36
        sim.align() update()
        done(26573) update()
        local id=ns.AREAS[26573].slot
        check(visible(ns,id))
        sim.moving, sim.speed = M.Secret(), M.Secret()
        update(3)
        eq(T.PlayerPosition(),nil)
        check(not visible(ns,id))
        local d = G._drawings.aura
        check(d and not d.hidden)
        local shown = 0
        for _,l in ipairs(d.lines) do if l:IsShown() then shown=shown+1 end end
        check(shown>0)
        ns.db.helps.auraRing = false
        update()
        check(d.hidden)
    end)

    player("optional radar works without ground camera, no group dots","raid",function(ns,T,G,sim)
        ns.db.enabled, ns.db.group = true,true
        M.group={{unit="raid1",classToken="MAGE"}}
        cast(1,8190) update(3)
        check(not visible(ns,1))
        ns.Radar.ApplyConfig()
        ns.Radar.Update()
        local ring=ns.Radar._areas[1]
        check(ring and ring.outline:IsShown())
        eq(next(ns.Radar._points),nil)
        sim.moving, sim.speed = true, M.Secret()
        update() ns.Radar.Update()
        check(not ring.outline:IsShown())
    end)

    player("diagonal and reverse short steps, jumping and mouse look","raid",function(ns,T,G,sim)
        sim.align() update()
        cast(1,8190) update()
        MoveBackwardStart() StrafeLeftStart()
        sim.speed,sim.moving = 4,true
        M.FireEvent("PLAYER_STARTED_MOVING")
        update(12,1/30)
        sim.moving,sim.speed = false,0
        StrafeLeftStop() MoveBackwardStop()
        M.FireEvent("PLAYER_STOPPED_MOVING")
        update()
        local n,w = T.PlayerPosition()
        near(n,-1.6/math.sqrt(2),1e-6)
        near(w,1.6/math.sqrt(2),1e-6)
        check(visible(ns,1))
        IsFalling=function() return true end
        update()
        check(not visible(ns,1))
        IsFalling=function() return false end
        update()
        check(not visible(ns,1))
        cast(1,8190) update()
        check(visible(ns,1))
        M.mouselook=true update()
        M.mouselook=false update()
        check(not visible(ns,1))
        cast(1,8190) update()
        check(not visible(ns,1))
    end)

    for _,what in ipairs({"look","button"}) do
        player("protected mouse query cannot interrupt the camera: "..what,"party",function(ns,T,G,sim)
            sim.navigation()
            update()
            done(26573)
            frames(60,60)
            local function blocked() error("restricted") end
            if what=="look" then IsMouselooking=blocked else IsMouseButtonDown=blocked end
            update(5)
            check(not ns.Ground._paused)
        end)
    end

    player("a secret flag or unreadable map object cannot escape through diagnostics","party",function(ns,T,G,sim)
        sim.align()
        local secret = M.Secret()
        GetShapeshiftFormID = function() return secret end
        IsMounted = function() error("protected") end
        IsFalling = function() return secret end
        C_Map.GetPlayerMapPosition=function()
            return setmetatable({}, {__index=function() error("protected") end})
        end
        update(2)
        eq(T.PlayerPosition(),nil)
        check(ns.DiagnosticReport():find("party: position=none",1,true))
        IsInInstance=function() return secret,secret end
        update(2)
        eq(T.PlayerPosition(),nil)
        check(ns.DiagnosticReport():find("instance=yes (blocked)",1,true))
    end)

    test("instances: a failed event registration disables event-only positioning", function()
        M.refusedEvent = "PLAYER_STARTED_MOVING"
        local ns = setup({playerBuild=true})
        M.refusedEvent = nil
        eq(ns.Instance.hasMoveEvents,false)
        M.instance,M.instanceType=true,"party"
        M.positions.player=nil
        M.FireEvent("PLAYER_ENTERING_WORLD")
        M.FireEvent("PLAYER_STOPPED_MOVING")
        check(not ns.Tracker.PlayerPosition())
        M.instance,M.instanceType=false,nil
    end)

    player("same map but a different floor discards the old area, including on an elevator","raid",function(ns,T,G,sim)
        local z=21
        UnitPosition=function() return 500,250,z,409 end
        GetPlayerFacing=function() return 0 end
        sim.align()
        cast(1,8190) update()
        check(visible(ns,1))
        local map=ns.Instance.state.map
        z=M.Secret()
        update()
        eq(map,ns.Instance.state.map)
        z=21.2
        update()
        eq(map,ns.Instance.state.map)
        z=21.6
        update()
        check(map~=ns.Instance.state.map and not visible(ns,1))
        z=21
        update()
        check(not visible(ns,1))
        cast(1,8190) update()
        check(visible(ns,1))
        IsInInstance=nil
        update()
        check(not visible(ns,1))
    end)

    player("UI map alone supplies yard distances, floor change never reuses a point","raid",function(ns,T,G,sim)
        local ui, x, y = 2021,0.51,0.45
        GetPlayerFacing = function() return 0 end
        C_Map.GetBestMapForUnit = function() return ui end
        C_Map.GetPlayerMapPosition = function() return {x=x,y=y} end
        C_Map.GetMapWorldSize = function() return 800,600 end
        C_Map.CanSetUserWaypointOnMap = function() return false end
        update()
        sim.align()
        done(26573)
        local slot = ns.AREAS[26573].slot
        local reg = T.active[slot]
        check(reg and reg.n and reg.w)
        eq(ns.Instance.state.source,"map")
        for j=1,30 do y=y+0.0002 x=x-0.000125 update() end
        local n,w = T.PlayerPosition()
        near(reg.n-n,3.6,1e-6)
        near(reg.w-w,-3,1e-6)
        check(visible(ns,slot))
        eq(M.navSetCount,0)
        ui = ui+1
        update()
        check(not visible(ns,slot))
        check(reg.map ~= ns.Instance.state.map)
        ui=ui-1
        update()
        check(not visible(ns,slot))
    end)

    player("local straight and strafe steps move the player, never the area","party",function(ns,T,G,sim)
        sim.align()
        done(26573)
        local slot = ns.AREAS[26573].slot
        local reg = T.active[slot]
        local function step(start,stop)
            start()
            sim.speed,sim.moving = 7,true
            M.FireEvent("PLAYER_STARTED_MOVING")
            update(24)
            sim.speed,sim.moving = 0,false
            stop()
            M.FireEvent("PLAYER_STOPPED_MOVING")
            update()
        end
        step(MoveForwardStart,MoveForwardStop)
        step(StrafeRightStart,StrafeRightStop)
        local n,w,map = T.PlayerPosition()
        eq(reg.map,map)
        near(reg.n,0) near(reg.w,0)
        near(n,2.8,1e-6) near(w,-2.8,1e-6)
        check(visible(ns,slot))
        local x,y=G.Project(sim.camera(),-2.8,2.8,0)
        local d=G._drawings["e"..slot]
        near(d.cx,x,1e-5) near(d.cy,y,1e-5)
        MoveForwardStart()
        sim.speed,sim.moving = 7,true
        update(50)
        check(not visible(ns,slot),"travel budget exhausted")
    end)

    -- Fight near a 30 yd boundary. The totem stays in its original frame,
    -- even if its center is behind the camera and only the rim is visible.
    for _,metric in ipairs({"unit","map","speed"}) do
        player("30 yard rim using "..metric.." on one straight run without heading","party",function(ns,T,G,sim)
            local n,w = 610.2,985.3
            if metric=="unit" then
                UnitPosition = function() return n,w,0,389 end
            elseif metric=="map" then
                C_Map.GetPlayerMapPosition = function() return {x=w/2000,y=n/1500} end
            end
            if metric~="speed" then sim.speed = M.Secret() end
            sim.align()
            cast(3,5394) update(3)
            local reg = T.active[3]
            eq(reg.radius,30)
            local origN,origW = reg.n,reg.w
            MoveForwardStart()
            sim.moving = true
            if metric=="speed" then sim.speed=7 end
            M.FireEvent("PLAYER_STARTED_MOVING")
            for i=1,240 do
                -- A diagonal in the map's axes, independent of the local view.
                local length = 7*i/60
                n = 610.2+math.floor(10*length*math.cos(0.528)+0.5)/10
                w = 985.3+math.floor(10*length*math.sin(0.528)+0.5)/10
                update()
                eq(ns.Instance.state.map,reg.map,"lost reference at frame "..i)
            end
            MoveForwardStop()
            sim.moving=false
            if metric=="speed" then sim.speed=0 end
            M.FireEvent("PLAYER_STOPPED_MOVING")
            update(10)
            local pn,pw,map=T.PlayerPosition()
            eq(map,reg.map) near(pn,28,metric=="speed" and 1e-6 or 0.08) near(pw,0)
            near(reg.n,origN) near(reg.w,origW)
            check(visible(ns,3),"missing rim with the center behind the camera")
            local distance=math.sqrt((reg.n-pn)^2+(reg.w-pw)^2)
            check(math.abs(distance-reg.radius)<0.35)
            M.FireEvent("PLAYER_STARTED_TURNING")
            M.FireEvent("PLAYER_STOPPED_TURNING")
            update()
            check(not visible(ns,3))
        end)
    end

    player("rounded displacement across heading wrap and different frame rates","raid",function(ns,T,G,sim)
        local n,w,peak,total=0,0,0,0
        local function sample(x) return math.floor(10*x+0.5)/10 end
        UnitPosition=function() return sample(n),sample(w),10,389 end
        for _,fps in ipairs({20,30,60,120,144,240}) do
            for _,angle in ipairs({math.pi-0.002,-math.pi+0.003,-1.57,-0.775,0.089,2.67}) do
                local x,y = 391.047,670.459
                n,w=x,y
                M.FireEvent("PLAYER_ENTERING_WORLD")
                sim.speed,sim.moving=0,false
                update(2,1/fps)
                local _,_,origin=T.PlayerPosition()
                check(origin and origin<0)
                MoveForwardStart()
                sim.speed,sim.moving=7,true
                M.FireEvent("PLAYER_STARTED_MOVING")
                for i=1,4*fps do
                    local length=i*7/fps
                    n,w=x+length*math.cos(angle),y+length*math.sin(angle)
                    M.Advance(1/fps)
                    local pn,pw,map=T.PlayerPosition()
                    eq(map,origin,string.format("%d fps %.3f rad frame %d",fps,angle,i))
                    peak=math.max(peak,math.abs(pn-length))
                    near(pw,0,1e-6)
                    total=total+1
                end
                MoveForwardStop()
                sim.moving,sim.speed=false,0
                M.FireEvent("PLAYER_STOPPED_MOVING")
                update(1,1/fps)
                eq(ns.Instance.state.map,origin)
                check(ns.Instance.state.extended)
            end
        end
        check(peak<0.142)
        out(string.format("        36 straight runs, %d positions at 20-240 fps, peak %.4f yd",total,peak))
    end)

    for _,loss in ipairs({"no start","no turn events","lag","hidden","drift","stop missed","limit"}) do
        player("unverified run stops on "..loss,"raid",function(ns,T,G,sim)
            sim.align()
            cast(3,5394) update()
            local map=T.active[3].map
            MoveForwardStart()
            if loss=="no turn events" then ns.Instance.hasTurnEvents=false end
            if loss~="no start" then M.FireEvent("PLAYER_STARTED_MOVING") end
            sim.moving,sim.speed=true,7
            update(120)
            if loss=="no start" or loss=="no turn events" then
                check(map~=ns.Instance.state.map)
            else
                eq(map,ns.Instance.state.map)
                if loss=="lag" then update(1,0.08)
                elseif loss=="hidden" then sim.speed=M.Secret() update()
                elseif loss=="drift" then sim.speed=6.8 update()
                elseif loss=="stop missed" then sim.moving,sim.speed=false,0 update()
                else update(250) end
                check(map~=ns.Instance.state.map)
            end
            sim.speed,sim.moving=0,false
            MoveForwardStop()
            M.FireEvent("PLAYER_STOPPED_MOVING")
            update()
            check(not visible(ns,3))
            cast(1,8190) update()
            check(visible(ns,1))
        end)
    end

    local function turnAway()
        M.FireEvent("PLAYER_STARTED_TURNING")
        M.FireEvent("PLAYER_STOPPED_TURNING")
        update(2)
    end

    -- Exercise through live addon callbacks. Only the mock game chooses
    -- navigation targets, and no library supplies a camera or player pose.
    local function survey(name,fn)
        player("read-only survey: "..name,"party",function(ns,T,G,sim)
            local oldTaxi,oldEnum=C_TaxiMap,Enum
            local testOk,err=pcall(function()
                local q={id=1,axis=0.37,angle=math.rad(51),chart=1414}

                local data={{1800,-540,140},{2500,-1800,-110},{940,410,150},{1580,970,-25},
                    {3120,180,-78},{2010,1400,280},{870,-960,-130},{4810,620,320},{3800,-2700,85}}
                local nodes={}
                Enum={SuperTrackingMapPinType={TaxiNode=2}}
                C_TaxiMap={GetTaxiNodesForMap=function(id)
                    if q.bad=="secret node" then return M.Secret() end
                    return id==q.chart and nodes or {}
                end}
                M.mapW,M.mapH=24000,18000
                local a,b=math.cos(q.axis),math.sin(q.axis)
                for i,pos in ipairs(data) do
                    local n,w=pos[1]*a+pos[2]*b,pos[1]*b-pos[2]*a
                    nodes[i]={nodeID=i,position={x=0.5-w/M.mapW,y=0.5-n/M.mapH}}
                end
                C_SuperTrack.GetSuperTrackedMapPin=function()
                    if q.bad=="unreadable" then error("not available") end
                    if q.bad=="secret" then return 2,M.Secret() end
                    if q.bad=="quest" then return 1,q.id end
                    return 2,q.id
                end
                C_Navigation.GetFrame=function() return M.navFrame end
                C_Navigation.WasClampedToScreen=function() return q.bad=="clipped" end
                C_Navigation.HasValidScreenPosition=function() return q.bad~="invalid" end
                local before=0
                C_SuperTrack.SetSuperTrackedMapPin=function() before=before+1 end
                C_SuperTrack.ClearSuperTrackedMapPin=C_SuperTrack.SetSuperTrackedMapPin
                C_SuperTrack.SetSuperTrackedUserWaypoint=C_SuperTrack.SetSuperTrackedMapPin
                C_Map.ClearUserWaypoint=C_SuperTrack.SetSuperTrackedMapPin
                GetPlayerFacing=function()
                    if not q.noFacing then return q.bad=="angle" and 2 or q.axis end
                end
                q.play=function(n)
                    for j=1,n do
                        local prev=q.id
                        q.id=q.id%(q.count or #data)+1
                        local pos=data[q.lag and prev or q.id]
                        local f,r,z=pos[1],pos[2],q.bad=="flat" and 0 or pos[3]
                        local pitch=q.angle
                        if q.bad=="turn" then pitch=pitch+0.1*(j%2) end
                        local c,h=math.cos(pitch),math.sin(pitch)
                        local base=G.BaseCamera()
                        local factor=base.f/(f*c-z*h)
                        M.navFrame._cx=base.cx+factor*r
                        M.navFrame._cy=base.cy+(f*h+z*c)*factor
                        M.navFrame._scale=UIParent:GetEffectiveScale()
                        if q.bad=="secret screen" then M.navFrame._cx=M.Secret() end
                        if q.bad=="forbidden" then M.navFrame.IsForbidden=function() return true end end
                        update()
                    end
                end
                fn(ns,T,G,sim,q)
                eq(before,0,"navigation write") eq(M.navSetCount,0,"map pin")
            end)
            C_TaxiMap,Enum=oldTaxi,oldEnum
            if not testOk then error(err,0) end
        end)
    end

    for _,delay in ipairs({false,true}) do
        survey("requires two independent readings, delayed frame "..tostring(delay),function(ns,T,G,sim,q)
            q.lag=delay
            UIParent:SetScale(0.83) UIParent:SetSize(2560/0.83,1440/0.83)
            update(2) cast(1,8190) q.play(8)
            check(not visible(ns,1))
            q.play(40)
            check(visible(ns,1))
            near(G._lastBase.pitch,q.angle,0.00002)
            near(G._lastBase.yaw,q.axis,0.00002)
            check(ns.DiagnosticReport():find("viewScan=used",1,true))
            M.FireEvent("PLAYER_STARTED_LOOKING")
            M.FireEvent("PLAYER_STOPPED_LOOKING")
            check(not ns.Instance.Camera(G.BaseCamera()))
        end)
    end
    survey("a hidden heading needs an explicit camera-behind confirmation",function(ns,T,G,sim,q)
        q.noFacing=true
        cast(3,5394) q.play(50)
        check(not visible(ns,3))
        local D=ns.InstanceGuide
        eq(D.mode,"offer") eq(D.offer.text:GetText(),ns.L.GUIDE_MEASURED)
        D.offer:Click() update(2)
        check(visible(ns,3))
        near(G._lastBase.pitch,q.angle,0.00002)
        near(G._lastBase.yaw,0,0.00002)
    end)
    for _,case in ipairs({"clipped","invalid","secret","secret node","secret screen","forbidden","unreadable","quest",
            "flat","angle","turn","too few","combat","off","one"}) do
        survey("no assumed camera with "..case,function(ns,T,G,sim,q)
            q.bad=case
            if case=="too few" then q.count=6 end
            if case=="one" then q.count=1 end
            if case=="combat" then M.combat=true end
            if case=="off" then ns.db.ground.navAnchor="off" end
            update(2) cast(3,5394) q.play(75)
            check(not visible(ns,3))
            check(not ns.Instance.Camera(G.BaseCamera()))
            sim.align() update()
            check(visible(ns,3))
        end)
    end

    local function clickPick(D, key)
        check(D.pick and D.pick:IsShown(),"missing active pick")
        D.pick:GetScript("OnMouseDown")(D.pick, key or "LeftButton")
    end

    -- Reproduce the 1920 x 1080 Ragefire Chasm click at 39.4 s. The
    -- recording shows the feet at y=600, the pointer at y=652 and a
    -- Windfury base at (927,581). It does not expose the zoom setting.
    local function fieldGuide(ns,sim,k,zoom)
        local scale = k*0.90
        UIParent:SetScale(scale) UIParent:SetSize(1920*k/scale,1080*k/scale)
        ns.db.ground.aimHeight = 2.252
        M.zoom = zoom
        for _,row in ipairs({{1,10526,8227},{4,10614,8512}}) do
            local slot,id,rank = unpack(row)
            local spell = M.spells[rank]
            M.spells[id] = spell
            M.totems[slot] = {name=spell.name, icon=spell.icon, id=id, start=M.time, duration=120}
            done(id,"cast"..slot)
        end
        update(2)
        ns.Instance.Rotate() update(15)
        local D = ns.InstanceGuide
        SlashCmdList.AOEKING("anchor")
        eq(D.mode,"choose") check(D.slots[1]:IsShown() and D.slots[4]:IsShown())
        D.slots[4]:Click()
        eq(D.mode,"feet") eq(D.slot,4)
        sim.x,sim.y=966*k,(1080-652)*k
        clickPick(D)
        eq(D.mode,"feet") eq(D.text:GetText(),ns.L.GUIDE_CONFIRM)
        check(D.pick._calls.EnableMouseWheel[1])
        check(D.rails:GetHeight()*0.90<67 and D.pick:GetHeight()*0.90>=112)
        if k<1 then near(D.rails:GetWidth()*0.90,90) end
        check(not ns.Instance.Camera(ns.Ground.BaseCamera()))
        return D
    end
    local function scroll(D,delta)
        D.pick:GetScript("OnMouseWheel")(D.pick,delta)
    end
    for _,k in ipairs({1,768/1080}) do
        for _,case in ipairs({"direct","wheel","max zoom","one above","one below"}) do
            player("Ragefire Chasm guide, "..case..", "..(k*1080).." cursor rows",
                k==1 and "raid" or "party",function(ns,T,G,sim)
                local zoom = (case=="direct" or case=="wheel") and 36 or 39
                local D = fieldGuide(ns,sim,k,zoom)
                local reg,old = T.active[4],T.active[4].map
                clickPick(D) -- repeating a miss does not commit the end of the band
                eq(D.mode,"feet") check(not ns.Instance.Camera(G.BaseCamera()))
                local foot = case=="one above" and 599 or 600
                if case=="wheel" then
                    scroll(D,math.floor((D.rails:GetHeight()*0.9-60)*2*k+0.5))
                    -- Moving the cursor back inside after using the wheel
                    -- must not displace the explicitly adjusted line.
                    sim.y = (1080-550)*k
                else
                    if case=="one below" then
                        sim.y=(1080-601)*k clickPick(D)
                        eq(D.mode,"feet") check(not ns.Instance.Camera(G.BaseCamera()))
                    end
                    sim.x,sim.y=960*k,(1080-foot)*k
                end
                update()
                local _,_,_,_,y=D.line:GetPoint()
                check(D.line:IsShown())
                near(540-y*0.9,foot,0.25/k+1e-6)
                clickPick(D)
                eq(D.mode,"base") eq(D.slot,4)
                check(not D.line:IsShown() and not D.pick._calls.EnableMouseWheel[1])
                local camera=G.BaseCamera()
                eq(ns.Instance.Camera(camera),"feet")
                local _,fy=G.Project(camera,0,0,0)
                near(fy,camera.cy+y,1e-7)
                sim.x,sim.y=927*k,(1080-581)*k
                clickPick(D) update(3)
                eq(D.mode,"choose") eq(G._mode,"instance")
                eq(T.active[4],reg) check(reg.map~=old and visible(ns,4) and not visible(ns,1))
                eq(reg.spell,10614) eq(reg.radius,30)
                near(G._drawings.e4.cx*0.90,927,1e-6)
                near(1080-G._drawings.e4.cy*0.90,581,1e-6)
                eq(M.navSetCount,0)
            end)
        end
    end
    for _,case in ipairs({"changed zoom","field of view","height","combat","turn","slot","time","cancel"}) do
        player("pending feet adjustment cannot outlive "..case,"party",function(ns,T,G,sim)
            local D = fieldGuide(ns,sim,1,36)
            local reg,old = T.active[4],T.active[4].map
            scroll(D,2)
            if case=="changed zoom" then M.zoom=35
            elseif case=="field of view" then M.cvars.cameraFov="88"
            elseif case=="height" then ns.db.ground.aimHeight=1.9
            elseif case=="combat" then M.combat=true
            elseif case=="turn" then M.FireEvent("PLAYER_STARTED_TURNING")
            elseif case=="slot" then M.totems[4].start=M.time+0.1
            elseif case=="time" then M.Advance(26)
            elseif case=="cancel" then clickPick(D,"RightButton") end
            D.Pick()
            eq(D.mode,nil) check(not D.pick:IsShown() and not D.pick._calls.EnableMouseWheel[1])
            eq(reg.map,old) check(not ns.Instance.Camera(G.BaseCamera()))
        end)
    end
    player("pending feet adjustment still rejects a UI region","party",function(ns,T,G,sim)
        local D = fieldGuide(ns,sim,1,36)
        scroll(D,7)
        local old=GetMouseFoci
        GetMouseFoci=function() return {CreateFrame("Button",nil,UIParent),D.pick} end
        clickPick(D)
        GetMouseFoci=old
        eq(D.mode,"feet") check(not ns.Instance.Camera(G.BaseCamera()))
    end)
    player("a shallow ray cannot recover a distant totem","party",function(ns,T,G,sim)
        local D = fieldGuide(ns,sim,1,39)
        sim.x,sim.y=960,480 clickPick(D)
        eq(D.mode,"base")
        local ref=G.BaseCamera()
        check(ns.Instance.Camera(ref))
        local x,y=G.Project(ref,12,1,0)
        sim.x,sim.y=x*0.9,y*0.9
        clickPick(D)
        eq(D.mode,"base") eq(D.text:GetText(),ns.L.GUIDE_NEAR)
        check(not ns.Instance.state.marked)
    end)
    player("nearby totem with an ambiguous cursor pixel is rejected","party",function(ns,T,G,sim)
        local k = 768/1080
        local D = fieldGuide(ns,sim,k,39)
        sim.x,sim.y=960*k,(540-60.62)*k clickPick(D)
        eq(D.mode,"base")
        local ref = G.BaseCamera()
        check(ns.Instance.Camera(ref))
        sim.x,sim.y=927*k,(1080-591)*k
        local scale=UIParent:GetEffectiveScale()
        local n,w=G.Unproject(ref,sim.x/scale,sim.y/scale,0)
        check(n*n+w*w<9)
        clickPick(D)
        eq(D.mode,"base") eq(D.text:GetText(),ns.L.GUIDE_NEAR)
        check(not ns.Instance.state.marked)
    end)
    for _,case in ipairs({"zoom","too close","field of view"}) do
        player("slot button explains unavailable view: "..case,"party",function(ns,T,G,sim)
            cast(4,8512) cast(1,8227) update()
            ns.Instance.Rotate() update(15)
            SlashCmdList.AOEKING("anchor")
            local D=ns.InstanceGuide
            eq(D.mode,"choose")
            local hint
            if case=="zoom" then M.zoom=nil hint=ns.L.ALIGN_RETRY
            elseif case=="too close" then M.zoom=0.25 hint=ns.L.GUIDE_ZOOM
            else M.cvars.cameraFov=nil hint=ns.L.GUIDE_FOV end
            D.slots[4]:Click()
            eq(D.mode,nil) check(not D.pick:IsShown() and not D.pick._calls.EnableMouseWheel[1])
            check(M.printed[#M.printed]:find(hint,1,true))
        end)
    end
    player("paired guide keeps the full range for a closer wall and releases the wheel","raid",function(ns,T,G,sim)
        local D = fieldGuide(ns,sim,1,36)
        sim.x,sim.y=12,456
        SlashCmdList.AOEKING("align 2")
        eq(D.mode,"feet") check(D.two and not D.pick._calls.EnableMouseWheel[1])
        local ref = sim.camera()
        ref.zoom = 12
        local x,y=G.Project(ref,0,0,0)
        sim.x,sim.y=x*0.9,y*0.9
        check(540-sim.y>100)
        clickPick(D)
        eq(D.mode,nil) check(ns.Instance.state.pair)
        check(not D.pick._calls.EnableMouseWheel[1] and not ns.Instance.Camera(G.BaseCamera()))
    end)
    for _,kind in ipairs({"party","raid"}) do
        player("guide replays the three personal totems and both cursor mistakes in "..kind,kind,function(ns,T,G,sim)
            local D = ns.InstanceGuide
            local scale = kind == "party" and 1 or 0.72
            UIParent:SetScale(scale) UIParent:SetSize(1920/scale,1080/scale)
            cast(1,8227) cast(3,5394) cast(4,8512) update()
            ns.Instance.Rotate() update(16)
            sim.x,sim.y=1042,1080-386
            SlashCmdList.AOEKING("align")
            eq(D.mode,"feet") check(D.rails:IsShown())
            check(not ns.Instance.Camera(G.BaseCamera()))
            near(D.pick:GetWidth()*scale,64,1e-9)
            SlashCmdList.AOEKING("anchor")
            eq(D.mode,"choose") check(not D.pick:IsShown())
            for i=1,4 do eq(D.slots[i]:IsShown(),i~=2) end
            sim.x,sim.y=613,1080-740
            SlashCmdList.AOEKING("anchor 1")
            eq(D.mode,"feet") eq(D.slot,1)
            local ref=T.active[1]
            local created,expires,radius=ref.created,ref.expires,ref.radius
            sim.aimAt(0,0) clickPick(D)
            eq(D.mode,"base") eq(D.slot,1)
            sim.aimAt(-2,1) clickPick(D) update(3)
            eq(D.mode,"choose")
            eq(T.active[1],ref) eq(ref.created,created) eq(ref.expires,expires) eq(ref.radius,radius)
            near(ref.n,-2,1e-6) near(ref.w,1,1e-6)
            check(visible(ns,1) and not visible(ns,3) and not visible(ns,4))
            check(not D.slots[1]:IsShown() and not D.slots[2]:IsShown())
            D.slots[4]:Click() eq(D.mode,"base")
            sim.aimAt(2,2) clickPick(D) update()
            eq(T.active[4].radius,30) check(visible(ns,4))
            D.slots[3]:Click() eq(D.mode,"base")
            sim.aimAt(0,-3) clickPick(D) update()
            eq(D.mode,nil) check(not D.pick:IsShown() and not D.panel:IsShown())
            check(visible(ns,3)) near(T.active[3].w,-3,1e-6)
            eq(M.navSetCount,0)
        end)
    end

    player("guide starts with a button only and accepts a deliberate alignment click","party",function(ns,T,G,sim)
        cast(1,8190) update(2)
        local D = ns.InstanceGuide
        eq(D.mode,"offer") check(not D.pick:IsShown())
        D.offer:Click() eq(D.mode,"feet")
        sim.x,sim.y=960,100
        clickPick(D)
        eq(D.mode,"feet") eq(D.text:GetText(),ns.L.GUIDE_RETRY)
        sim.aimAt(0,0)
        clickPick(D) update(2)
        eq(D.mode,nil) check(visible(ns,1))
        near(G._lastBase.pitch,sim.pitch,1e-7)
    end)
    player("guide does not use an action bar as a world point","party",function(ns,T,G,sim)
        local D = ns.InstanceGuide
        sim.align() cast(1,8190) update()
        turnAway() sim.aimAt(5,1)
        local saved=GetMouseFoci
        GetMouseFoci=function() return {CreateFrame("Button",nil,UIParent)} end
        SlashCmdList.AOEKING("anchor 1")
        eq(D.mode,"base")
        clickPick(D) check(not ns.Instance.state.marked)
        GetMouseFoci=function() return {M.Secret()} end
        clickPick(D) check(not ns.Instance.state.marked)
        GetMouseFoci=function() error("inaccessible") end
        clickPick(D) check(not ns.Instance.state.marked)
        GetMouseFoci=function() return {D.pick} end
        clickPick(D)
        GetMouseFoci=saved
        near(T.active[1].n,5,1e-7)
        eq(D.mode,nil)
    end)
    for _,case in ipairs({"combat","zone","move","turn","look","control","scale","zoom","target","expired","slot",
        "same spell","timeout","clear","ground","right button","leaving","invalid position"}) do
        player("guide releases input and abandons a pending pick on "..case,"party",function(ns,T,G,sim)
            local D = ns.InstanceGuide
            cast(1,8190) update()
            ns.Instance.Rotate() update(3)
            SlashCmdList.AOEKING("anchor 1")
            eq(D.mode,"feet")
            sim.aimAt(0,0) clickPick(D)
            eq(D.mode,"base")
            local reg = T.active[1]
            local ref = reg.map
            if case=="combat" then M.combat=true M.FireEvent("PLAYER_REGEN_DISABLED")
            elseif case=="zone" then M.FireEvent("ZONE_CHANGED_NEW_AREA")
            elseif case=="move" then M.FireEvent("PLAYER_STARTED_MOVING")
            elseif case=="turn" then M.FireEvent("PLAYER_STARTED_TURNING")
            elseif case=="look" then M.FireEvent("PLAYER_STARTED_LOOKING")
            elseif case=="control" then M.FireEvent("PLAYER_CONTROL_LOST")
            elseif case=="scale" then UIParent:SetScale(0.8) update()
            elseif case=="zoom" then ns.Instance.ZoomChanged()
            elseif case=="target" then sim.aiming=true update()
            elseif case=="expired" then reg.expires=M.time
            elseif case=="slot" then cast(1,8227)
            elseif case=="same spell" then M.totems[1].start=M.time+0.10
            elseif case=="timeout" then M.Advance(26)
            elseif case=="clear" then SlashCmdList.AOEKING("clear")
            elseif case=="ground" then ns.db.ground.enabled=false G.Apply()
            elseif case=="right button" then clickPick(D,"RightButton")
            elseif case=="leaving" then M.FireEvent("PLAYER_LEAVING_WORLD")
            elseif case=="invalid position" then sim.moving,sim.speed=M.Secret(),M.Secret() end
            sim.aimAt(1,1)
            D.Pick()
            eq(D.mode,nil) check(not D.pick:IsShown()) eq(reg.map,ref)
        end)
    end

    for _,kind in ipairs({"party","raid"}) do
        player("recover an existing totem by its base in "..kind,kind,function(ns,T,G,sim)
            UIParent:SetScale(0.75)
            UIParent:SetSize(2560,1440)
            sim.align()
            cast(3,5394)
            update(3)
            local reg = T.active[3]
            local before,expires,created=reg.map,reg.expires,reg.created
            check(visible(ns,3))
            turnAway()
            check(not visible(ns,3))
            eq(ns.Config.StatusLine(),ns.L.STATUS_ANCHOR)
            M.combat = kind=="raid"
            sim.aimAt(9,-2.5)
            if M.combat then AoEKing_Binding("anchor") else SlashCmdList.AOEKING("anchor") end
            update(3)
            eq(T.active[3],reg)
            eq(reg.expires,expires)
            eq(reg.created,created)
            eq(reg.radius,30)
            check(reg.map~=before)
            near(reg.n,9,1e-6) near(reg.w,-2.5,1e-6)
            check(visible(ns,3))
            near(G._drawings.e3.cx,sim.x/0.75,1e-6)
            near(G._drawings.e3.cy,sim.y/0.75,1e-6)
            check(ns.DiagnosticReport():find("marked=yes",1,true))
            sim.aimAt(6,3)
            SlashCmdList.AOEKING("anchor 3")
            near(reg.n,9,1e-6) near(reg.w,-2.5,1e-6)
            M.totems[3]=nil
            update(70)
            T.Sweep() update()
            eq(T.active[3],nil)
            SlashCmdList.AOEKING("anchor")
            eq(T.active[3],nil)
            eq(M.navSetCount,0)
        end)
    end

    player("two missing totems require an explicit choice and keep separate centers","raid",function(ns,T,G,sim)
        sim.align()
        cast(1,8190) cast(3,5394)
        update()
        turnAway()
        sim.aimAt(2,3)
        SlashCmdList.AOEKING("anchor")
        update()
        check(not visible(ns,1) and not visible(ns,3))
        SlashCmdList.AOEKING("anchor 1")
        update()
        check(visible(ns,1) and not visible(ns,3))
        sim.aimAt(7,4)
        AoEKing_Binding("anchor")
        update()
        check(visible(ns,1) and visible(ns,3))
        near(T.active[1].n,2,1e-6) near(T.active[1].w,3,1e-6)
        near(T.active[3].n,7,1e-6) near(T.active[3].w,4,1e-6)
    end)

    for _,case in ipairs({"expired","empty","replaced","hidden slot","unknown duration","guess","test","wrong floor",
            "invalid choice","turning","moving","targeting","camera","offscreen","cursor","PvP","unconfirmed"}) do
        player("manual totem recovery refused: "..case,"party",function(ns,T,G,sim)
            local height=0
            if case=="wrong floor" then UnitPosition=function() return 100,200,height,389 end end
            sim.align()
            cast(1,8190)
            update()
            local reg = T.active[1]
            local old,n,w=reg.map,reg.n,reg.w
            turnAway()
            sim.aimAt(4,1)
            local arg="1"
            if case=="expired" then reg.expires=M.time
            elseif case=="empty" then M.totems[1]=nil
            elseif case=="replaced" then M.totems[1].id=3599
            elseif case=="hidden slot" then GetTotemInfo=function() return M.Secret() end
            elseif case=="unknown duration" then
                M.combat=true GetTotemDuration=function() return M.Secret() end
            elseif case=="guess" then reg.guess=true
            elseif case=="test" then reg.test=true
            elseif case=="wrong floor" then height=4
            elseif case=="invalid choice" then arg="5"
            elseif case=="turning" then M.FireEvent("PLAYER_STARTED_TURNING")
            elseif case=="moving" then sim.speed,sim.moving=7,true
            elseif case=="targeting" then sim.aiming=true
            elseif case=="camera" then ns.Instance.Rotate()
            elseif case=="offscreen" then sim.x=-1
            elseif case=="cursor" then sim.x=M.Secret()
            elseif case=="PvP" then M.instanceType="pvp"
            elseif case=="unconfirmed" then reg.spell=nil end
            SlashCmdList.AOEKING("anchor "..arg)
            eq(reg.map,old) eq(reg.n,n) eq(reg.w,w)
            check(not ns.Instance.state.marked)
        end)
    end

    player("a walk before the first cast does not use its tracking budget","raid",function(ns,T,G,sim)
        sim.align()
        local function walkBriefly()
            MoveForwardStart()
            sim.speed,sim.moving=7,true
            M.FireEvent("PLAYER_STARTED_MOVING")
            update(54)
            MoveForwardStop()
            sim.speed,sim.moving=0,false
            M.FireEvent("PLAYER_STOPPED_MOVING")
            update()
        end
        walkBriefly()
        -- An acknowledged cast from rest. A SUCCEEDED alone deliberately
        -- samples the earlier walk on clients that report a late cast.
        update(18)
        M.FireEvent("UNIT_SPELLCAST_SENT","player",nil,"cast",8190)
        update(18)
        cast(1,8190) update()
        walkBriefly()
        local n,w,map=T.PlayerPosition()
        eq(T.active[1].map,map)
        near(n-T.active[1].n,6.3-3/math.sqrt(2),1e-6)
        check(visible(ns,1))
    end)

    player("remapped movement actions work without global hooks and never intercept typing","raid",function(ns,T,G,sim)
        local bindings = {MOVEFORWARD="UP",MOVEBACKWARD="DOWN",STRAFELEFT="LEFT",STRAFERIGHT="RIGHT"}
        local action = {UP="MOVEFORWARD",DOWN="MOVEBACKWARD",LEFT="STRAFELEFT",RIGHT="STRAFERIGHT",J="STRAFERIGHT"}
        local queries = 0
        GetBindingKey=function(a)
            queries = queries+1
            return bindings[a], a=="STRAFERIGHT" and "J" or nil
        end
        IsKeyDown=function(k) return k=="UP" or k=="J" end
        C_KeyBindings = { GetBindingByKey=function(k) return action[k] end }
        sim.align() done(26573) update()
        local slot = ns.AREAS[26573].slot
        check(visible(ns,slot)) eq(queries,0)
        sim.speed,sim.moving=7,true
        M.FireEvent("PLAYER_STARTED_MOVING")
        update(24)
        local n,w=T.PlayerPosition()
        near(n,2.8/math.sqrt(2),1e-6) near(w,-n)
        check(visible(ns,slot)) eq(ns.Instance.state.input,"bindings")
        local prior=queries
        GetCurrentKeyBoardFocus=function() return {} end
        update()
        eq(queries,prior) check(not visible(ns,slot))
    end)

    player("ambiguous or unavailable movement bindings never become a guessed step","party",function(ns,T,G,sim)
        GetBindingKey = function(action) return action end
        local conflict,override = false,false
        IsKeyDown = function(k) return k=="MOVEFORWARD" or (k=="MOVEBACKWARD" and conflict) end
        GetBindingAction = function(key) return override and "JUMP" or key end
        sim.align()
        local function move()
            sim.speed,sim.moving=7,true
            update()
            eq(ns.Instance.state.source,"none")
            sim.speed,sim.moving=0,false
            update()
        end
        conflict=true move()
        conflict,override=false,true move()
        override=false
        IsModifierKeyDown = function() return true end
        move()
        IsModifierKeyDown = nil
        IsKeyDown = function() return M.Secret() end
        move()
        GetBindingKey = function() error("unavailable") end
        move()
    end)

    player("speed hidden during movement, no reappearance after stopping, new cast recovers","raid",function(ns,T,G,sim)
        sim.align()
        cast(1,8190) update()
        check(visible(ns,1))
        sim.speed, sim.moving = M.Secret(),true
        MoveForwardStart()
        update()
        check(not visible(ns,1))
        local prior = T.active[1].map
        MoveForwardStop()
        sim.moving = false
        update()
        check(not visible(ns,1))
        cast(1,8190) update()
        check(visible(ns,1))
        check(T.active[1].map ~= prior)
        sim.moving=M.Secret()
        update()
        check(not visible(ns,1))
    end)

    player("even when speed and motion are both hidden, a stop event supports a stationary cast","party",function(ns,T,G,sim)
        sim.speed,sim.moving=M.Secret(),M.Secret()
        update()
        eq(T.PlayerPosition(),nil)
        M.FireEvent("PLAYER_STARTED_MOVING")
        update(4)
        M.FireEvent("PLAYER_STOPPED_MOVING")
        update()
        sim.align() cast(1,8190) update()
        check(visible(ns,1))
        check(ns.DiagnosticReport():find("motion=stop",1,true))
        M.FireEvent("PLAYER_STARTED_MOVING")
        update()
        check(not visible(ns,1))
        M.FireEvent("PLAYER_STOPPED_MOVING")
        update()
        check(not visible(ns,1))
        cast(1,8190) update()
        check(visible(ns,1))
        M.FireEvent("PLAYER_CONTROL_LOST")
        update()
        M.FireEvent("PLAYER_CONTROL_GAINED")
        update()
        check(not visible(ns,1))
        eq(T.PlayerPosition(),nil)
        ns.Instance.hasMoveEvents = false
        M.FireEvent("PLAYER_STOPPED_MOVING")
        update()
        eq(T.PlayerPosition(),nil)
    end)

    player("unknown movement, a missed frame, or a turn do not glue a totem to the player","party",function(ns,T,G,sim)
        sim.align()
        cast(1,8190) update()
        check(visible(ns,1))
        sim.speed,sim.moving=7,true
        update()
        check(not visible(ns,1))
        sim.speed,sim.moving=0,false
        update()
        cast(1,8190) update()
        check(visible(ns,1))
        update(1,0.5)
        check(not visible(ns,1))
        cast(1,8190) update()
        M.FireEvent("PLAYER_STARTED_TURNING")
        M.FireEvent("PLAYER_STOPPED_TURNING")
        update()
        check(not visible(ns,1))
        cast(1,8190) update()
        M.FireEvent("PLAYER_STARTED_LOOKING")
        M.FireEvent("PLAYER_STOPPED_LOOKING")
        update()
        cast(1,8190) update()
        check(not visible(ns,1),"old pitch after look")
        sim.align() update()
        check(visible(ns,1))
    end)

    player("stale casts, teleport, drags, no resurrection from slot updates","raid",function(ns,T,G,sim)
        sim.align() update()
        M.FireEvent("UNIT_SPELLCAST_SENT","player",nil,"pressed",8190)
        M.FireEvent("PLAYER_STARTED_MOVING")
        M.FireEvent("PLAYER_STOPPED_MOVING")
        update()
        done(8190,"pressed") update()
        check(not visible(ns,1))
        cast(1,8190) update()
        check(visible(ns,1))
        done(1953) update()
        check(not visible(ns,1))
        cast(1,8190) update()
        M.mouse.RightButton=true
        TurnOrActionStart()
        update(10)
        TurnOrActionStop()
        M.mouse.RightButton=false
        update()
        check(not visible(ns,1))
        cast(1,8190) update()
        check(not visible(ns,1))
        sim.align() update()
        check(visible(ns,1))
        T.Clear() M.FireEvent("PLAYER_TOTEM_UPDATE",1) update()
        eq(T.active[1],nil)
    end)

    for _,metric in ipairs({"unit","map"}) do
        player("distance from "..metric.." with speed and facing hidden and motion events only","party",function(ns,T,G,sim)
            local x,y=1000,1500
            if metric=="unit" then
                UnitPosition=function() return x,y,0,50 end
            else
                C_Map.GetBestMapForUnit=function() return 88 end
                C_Map.GetMapWorldSize=function() return 4000,3000 end
                C_Map.GetPlayerMapPosition=function() return {x=y/4000,y=x/3000} end
            end
            sim.speed,sim.moving=M.Secret(),M.Secret()
            M.FireEvent("PLAYER_STOPPED_MOVING")
            sim.align()
            done(26573)
            local slot=ns.AREAS[26573].slot
            update()
            check(visible(ns,slot))
            StrafeRightStart()
            M.FireEvent("PLAYER_STARTED_MOVING")
            for i=1,24 do
                x,y=1000+0.6*7*i/60,1500-0.8*7*i/60
                update()
            end
            StrafeRightStop()
            M.FireEvent("PLAYER_STOPPED_MOVING")
            update()
            near(ns.Instance.state.n,0)
            near(ns.Instance.state.w,-2.8,1e-6)
            check(visible(ns,slot))
            eq(ns.Instance.state.metric,"chord")
            MoveForwardStart()
            M.FireEvent("PLAYER_STARTED_MOVING")
            for i=1,12 do x=x+0.1 update() end
            check(visible(ns,slot))
            for i=1,4 do y=y+0.1 update() end
            check(not visible(ns,slot))
        end)
    end

    for _,source in ipairs({"unit","map"}) do
        player("a frozen "..source.." with readable heading cannot follow the player","raid",function(ns,T,G,sim)
            GetPlayerFacing = function() return 0 end
            local p=1000
            if source=="unit" then UnitPosition = function() return p,1500,0,30 end
            else C_Map.GetPlayerMapPosition = function() return {x=0.5,y=p/3000} end end
            sim.align() update()
            cast(1,8190) update()
            check(visible(ns,1))
            local original=T.active[1].map
            MoveForwardStart()
            sim.moving,sim.speed=true,7
            M.FireEvent("PLAYER_STARTED_MOVING")
            update(20)
            check(not visible(ns,1),"frozen position")
            eq(T.PlayerPosition(),nil)
            check(ns.DiagnosticReport():find("lastLoss=frozen",1,true))
            p=p+2.3
            update()
            check(T.PlayerPosition()~=nil)
            MoveForwardStop()
            M.FireEvent("PLAYER_STOPPED_MOVING")
            sim.moving,sim.speed=false,0
            update(3)
            check(not visible(ns,1))
            check(ns.Instance.state.map~=original)
            cast(1,8190) update()
            check(visible(ns,1))
        end)
    end

    player("a small turn each frame cannot add up to a curved speed-only run","party",function(ns,T,G,sim)
        local facing=0
        GetPlayerFacing = function() return facing end
        sim.align()
        cast(3,5394) update()
        local map=T.active[3].map
        MoveForwardStart()
        sim.moving,sim.speed=true,7
        M.FireEvent("PLAYER_STARTED_MOVING")
        for i=1,90 do facing=facing+0.004 update() end
        check(map~=ns.Instance.state.map)
        check(not visible(ns,3))
    end)

    player("an unreadable direction cannot mask a real displacement","party",function(ns,T,G,sim)
        local x = 1000
        UnitPosition = function() return x,1500,0,30 end
        sim.align() update()
        cast(1,8190) update()
        check(visible(ns,1))
        for i=1,6 do x=x+0.04 update() end
        check(not visible(ns,1),"cumulative displacement")
        cast(1,8190) update()
        check(visible(ns,1))
        x = 1012
        update()
        check(not visible(ns,1))
    end)

    player("diagnostic prompts distinguish a hidden movement state and a missing camera","party",function(ns,T,G,sim)
        sim.moving,sim.speed=M.Secret(),M.Secret()
        update()
        SlashCmdList.AOEKING("align")
        check(M.printed[#M.printed]:find(ns.L.STOP_HINT,1,true))
        M.FireEvent("PLAYER_STOPPED_MOVING")
        cast(1,8190) update()
        eq(ns.Config.StatusLine(),ns.L.STATUS_ALIGN)
        check(M.printed[#M.printed]:find(ns.L.ALIGN_HINT,1,true))
        sim.align() update()
        check(visible(ns,1))
        local function rotate()
            M.FireEvent("PLAYER_STARTED_LOOKING")
            M.FireEvent("PLAYER_STOPPED_LOOKING")
            cast(1,8190)
            update(3)
        end
        local function notices()
            local count=0
            for _,line in ipairs(M.printed) do if line:find(ns.L.ALIGN_HINT,1,true) then count=count+1 end end
            return count
        end
        rotate() rotate()
        eq(notices(),1)
        M.Advance(21)
        rotate()
        eq(notices(),2)
    end)

    player("no stale world data, no saved pitch, no marker or friendly plate in a restricted raid","raid",function(ns,T,G,sim)
        local accesses = 0
        M.cvars.cameraSavedPitch = "61"
        M.cvars.cameraSavedDistance = "19"
        C_NamePlate.GetNamePlates = function() accesses=accesses+1 error("protected") end
        C_NamePlate.GetNamePlateForUnit = C_NamePlate.GetNamePlates
        M.FireEvent("NAME_PLATE_UNIT_ADDED","nameplate1")
        cast(1,8190) update(4)
        eq(G._mode, "noAnchor")
        check(not visible(ns,1))
        eq(accesses,0) eq(M.navSetCount,0)
        local hits=0
        for _,msg in ipairs(M.printed) do if msg:find(ns.L.ALIGN_HINT,1,true) then hits=hits+1 end end
        eq(hits,1)
        sim.x,sim.y=100,100
        check(not ns.Instance.Align())
        update() check(not visible(ns,1))
        sim.align() update()
        check(visible(ns,1))
        M.FireEvent("ZONE_CHANGED_NEW_AREA")
        check(not visible(ns,1)) eq(next(T.active),nil)
    end)

    for _,id in ipairs({10,5740,4054}) do
        player("aimed effect "..id.." uses the confirmed release with hidden positions","raid",function(ns,T,G,sim)
            local d = ns.AREAS[id]
            ns.db.areas[d.key]=true
            M.combat = true
            sim.align()
            sim.aiming = true
            M.actions[1] = id == 4054 and {"item",4358} or {"spell",id}
            UseAction(1) update(2)
            check(ns.Aim.Wants())
            sim.aimAt(9,1)
            M.FireEvent("GLOBAL_MOUSE_DOWN","LeftButton")
            sim.aimAt(14,-3)
            M.FireEvent("GLOBAL_MOUSE_UP","LeftButton")
            sim.aiming = false
            update()
            eq(next(T.active),nil)
            if d.channel then M.FireEvent("UNIT_SPELLCAST_CHANNEL_START","player","chan",id) else done(id) end
            update()
            local reg=T.active[d.slot]
            check(reg and reg.map < 0,"no area")
            near(reg.n,14,1e-5) near(reg.w,-3,1e-5)
            check(visible(ns,d.slot))
            if d.channel then
                M.FireEvent("UNIT_SPELLCAST_CHANNEL_STOP","player","chan",id)
                update()
                check(not visible(ns,d.slot))
            end
        end)
    end

    player("secret, invalid and throwing APIs fail closed and do not pause ground","party",function(ns,T,G,sim)
        local hidden = M.Secret()
        UnitPosition=function() return hidden,hidden,0,hidden end
        GetPlayerFacing=function() return hidden end
        C_Map.GetPlayerMapPosition=function() return hidden end
        GetUnitSpeed=function() return hidden end
        IsPlayerMoving=function() error("restricted") end
        cast(1,8190) update(6)
        eq(T.PlayerPosition(),nil)
        check(not visible(ns,1))
        UnitPosition=function() error("restricted") end
        GetPlayerFacing=function() return 0 end
        C_Map.GetPlayerMapPosition=function() return {x=0.4,y=0.6} end
        C_Map.GetMapWorldSize=function() return math.huge,0/0 end
        update()
        eq(T.PlayerPosition(),nil)
        IsPlayerMoving=function() return false end
        GetCameraZoom=function() return hidden end
        update()
        check(not ns.Instance.Align())
        check(not visible(ns,1))
        GetCameraZoom=function() error("restricted") end
        update(7)
        check(not ns.Instance.Align())
    end)

    player("alignment sensitivity in physical pixels, flat ground","party",function(ns,T,G,sim)
        UIParent:SetScale(0.8)
        UIParent:SetSize(1920/0.8,1080/0.8)
        update()
        ns.db.areas.blizzard = true
        M.actions[1] = {"spell",10}
        for _,params in ipairs({{42,19},{42,10},{24,19},{65,28}}) do
            sim.pitch, M.zoom = math.rad(params[1]),params[2]
            local ref = sim.camera()
            local foot
            for _,mode in ipairs({"feet","edge"}) do
              sim.aiming = mode == "edge"
              if sim.aiming then UseAction(1) end
              ns.Aim.Poll()
              local result = {}
              for _,d in ipairs({0,1,2,4}) do
                local worst = 0
                for _,sign in ipairs({-1,1}) do
                    sim.aimAt(sim.aiming and 8 or 0,0)
                    sim.y = sim.y + d*sign
                    check(ns.Instance.Align(),"feet alignment")
                    local c = G.BaseCamera()
                    eq(ns.Instance.Camera(c),mode)
                    for _,dist in ipairs({5,15,25}) do
                        local x,y = G.Project(ref,dist,0,0)
                        if y > 0 and y < ref.cy*2 then
                            local n = G.Unproject(c,x,y,0)
                            worst = math.max(worst,math.abs(dist-n))
                        end
                    end
                end
                if d == 0 then near(worst,0,1e-6) end
                if d == 1 then
                    if mode=="feet" then foot=worst
                    else check(worst < foot*0.55,"green circle leverage") end
                end
                result[#result+1]=("%.3f"):format(worst)
              end
              out(("        %s %d deg, zoom %d, offsets 0/1/2/4 px, worst visible hit yd: %s"):format(
                mode,params[1],params[2],table.concat(result," / ")))
            end
        end
    end)

    player("paired feet and reticle recover wall distance, pitch and the real subsequent hit","party",function(ns,T,G,sim)
        ns.db.areas.rainoffire = true
        M.actions[1]={"spell",5740}
        UIParent:SetScale(0.9)
        UIParent:SetSize(1920/0.9,1080/0.9)
        local ref = sim.camera()
        ref.zoom = 12 -- player requested 19, but a wall pushes the camera in
        local function aim(n,w)
            local x,y=G.Project(ref,n,w,0)
            sim.x,sim.y=x*0.9,y*0.9
        end
        aim(0,0)
        SlashCmdList.AOEKING("align 2")
        check(ns.Instance.state.pair)
        sim.aiming = true
        UseAction(1)
        update()
        eq(G._mode,"noAnchor")
        aim(math.sqrt(64-0.04),0.2)
        AoEKing_Binding("align")
        update()
        check(ns.Aim.Wants())
        eq(next(T.active),nil)
        eq(G._mode,"instance")
        near(G._lastBase.pitch,ref.pitch,1e-7)
        near(G._lastBase.zoom,ref.zoom,1e-7)
        near(M.zoom,19)
        aim(14,-1.5)
        M.FireEvent("GLOBAL_MOUSE_DOWN","LeftButton")
        M.FireEvent("GLOBAL_MOUSE_UP","LeftButton")
        sim.aiming = false
        update()
        M.FireEvent("UNIT_SPELLCAST_CHANNEL_START","player","new",5740)
        update()
        local slot = ns.AREAS[5740].slot
        local reg=T.active[slot]
        near(reg.n,14,1e-5) near(reg.w,-1.5,1e-5)
        check(visible(ns,slot))
        M.zoom=18
        update()
        check(not visible(ns,slot))
        M.zoom=19
        update()
        check(not visible(ns,slot),"stale collision distance recovered")
    end)

    for _,zoom in ipairs({"CameraZoomOut","MoveViewInStart"}) do
        player("two references can measure hidden zoom until "..zoom,"raid",function(ns,T,G,sim)
            ns.db.areas.blizzard=true
            M.actions[1]={"spell",10}
            local ref=sim.camera()
            ref.zoom=11.5
            local hidden=M.Secret()
            GetCameraZoom=function() return hidden end
            sim.x,sim.y=G.Project(ref,0,0,0)
            check(not ns.Instance.Align(),"one point cannot determine hidden zoom")
            check(G.CamInput.watchZoom)
            G.CamInput.watchZoom=false
            check(not ns.Instance.Align(true),"require input hooks")
            G.CamInput.watchZoom=true
            check(ns.Instance.Align(true))
            sim.aiming=true
            UseAction(1)
            sim.x,sim.y=G.Project(ref,8,0,0)
            check(ns.Instance.Align())
            update()
            near(G._lastBase.zoom,ref.zoom,1e-5)
            near(G._lastBase.pitch,ref.pitch,1e-5)
            sim.x,sim.y=G.Project(ref,11,1,0)
            M.FireEvent("GLOBAL_MOUSE_DOWN","LeftButton")
            M.FireEvent("GLOBAL_MOUSE_UP","LeftButton")
            sim.aiming=false
            update()
            M.FireEvent("UNIT_SPELLCAST_CHANNEL_START","player","cast",10)
            update()
            local slot=ns.AREAS[10].slot
            check(visible(ns,slot))
            near(T.active[slot].n,11,1e-5) near(T.active[slot].w,1,1e-5)
            _G[zoom]()
            update()
            check(not visible(ns,slot))
        end)
    end

    player("paired calibration has bounded sensitivity across wall distances and angles","raid",function(ns,T,G,sim)
        ns.db.areas.blizzard = true
        M.actions[1]={"spell",10}
        local peakDist,peakHit,total = 0,0,0
        local worstSingle=0
        M.zoom = 24
        for _,degrees in ipairs({24,42,58,68}) do
          for _,real in ipairs({9,12,17}) do
            local reference = sim.camera()
            reference.zoom,reference.pitch=real,math.rad(degrees)
            local x,y = G.Project(reference,0,0,0)
            local ex,ey = G.Project(reference,8,0,0)
            local hx,hy = G.Project(reference,15,0,0)
            if ey < 1080 and hy < 1080 then
              for _,p in ipairs({{0,0},{1,-1},{-1,1},{1,1},{-1,-1}}) do
                sim.aiming = false
                ns.Aim.Poll()
                sim.x, sim.y = x, y+p[1]
                SlashCmdList.AOEKING("align 2")
                check(ns.Instance.state.pair)
                sim.aiming=true
                UseAction(1)
                sim.x,sim.y = ex,ey+p[2]
                check(ns.Instance.Align())
                local c = G.BaseCamera()
                eq(ns.Instance.Camera(c),"pair")
                local n=G.Unproject(c,hx,hy,0)
                if p[1]==0 then
                    near(c.zoom,real,1e-5)
                    near(n,15,1e-5)
                    if ns.Instance.Align() then
                        local single=G.BaseCamera()
                        eq(ns.Instance.Camera(single),"edge")
                        local nn=G.Unproject(single,hx,hy,0)
                        if nn then worstSingle=math.max(worstSingle,math.abs(nn-15)) end
                    end
                end
                peakDist = math.max(peakDist, math.abs(c.zoom-real))
                peakHit = math.max(peakHit, math.abs(n-15))
                total=total+1
              end
            end
          end
        end
        out(("        paired: %d trials, max distance error %.3f yd, max at 15 yd %.3f yd, single edge %.3f yd"):format(total,peakDist,peakHit,worstSingle))
        check(total>=30 and peakDist<0.3 and peakHit<0.25 and worstSingle>1)
    end)

    for _,how in ipairs({"step","turn","zoom","expired","impossible","after"}) do
        player("paired view loses coherence on "..how,"raid",function(ns,T,G,sim)
            sim.aimAt(0,0)
            SlashCmdList.AOEKING("align 2")
            check(ns.Instance.state.pair)
            ns.db.areas.blizzard = true
            M.actions[1]={"spell",10}
            if how=="step" then
                M.FireEvent("PLAYER_STARTED_MOVING")
                M.FireEvent("PLAYER_STOPPED_MOVING")
            elseif how=="turn" then
                M.FireEvent("PLAYER_STARTED_LOOKING")
                M.FireEvent("PLAYER_STOPPED_LOOKING")
            elseif how=="zoom" then M.zoom=18
            elseif how=="expired" then M.Advance(31) end
            sim.aiming=true
            UseAction(1)
            sim.aimAt(how=="impossible" and 0 or 8,0)
            if how=="after" then
                check(ns.Instance.Align())
                eq(ns.Instance.Camera(G.BaseCamera()),"pair")
                MoveForwardStart()
                sim.speed,sim.moving=7,true
                update(3)
            else
                check(not ns.Instance.Align())
                eq(ns.Instance.state.pair,nil)
            end
            eq(ns.Instance.Camera(G.BaseCamera()),nil)
        end)
    end

    player("reticle alignment keeps targeting and uses the subsequent release, including lateral offset","raid",function(ns,T,G,sim)
        update()
        ns.db.areas.rainoffire = true
        M.actions[1]={"spell",5740}
        sim.aiming=true
        UseAction(1) update()
        sim.aimAt(0,0)
        sim.x=100
        check(not ns.Instance.Align())
        sim.aimAt(math.sqrt(64-0.25),0.5)
        AoEKing_Binding("align")
        update()
        check(ns.Aim.Wants())
        check(G._lastBase)
        near(G._lastBase.pitch,sim.pitch,1e-7)
        eq(next(T.active),nil)
        sim.aimAt(17,3)
        M.FireEvent("GLOBAL_MOUSE_DOWN","LeftButton")
        M.FireEvent("GLOBAL_MOUSE_UP","LeftButton")
        sim.aiming = false
        update()
        M.FireEvent("UNIT_SPELLCAST_CHANNEL_START","player","new",5740)
        update()
        local reg=T.active[ns.AREAS[5740].slot]
        near(reg.n,17,1e-5) near(reg.w,3,1e-5)
    end)

    for _,kind in ipairs({"arena","pvp","scenario","absent"}) do
        player(kind.." remains closed even with an apparently valid position",kind,function(ns,T,G,sim)
            local reads=0
            UnitPosition=function() reads=reads+1 return 100,200,0,50 end
            check(not ns.Instance.Align())
            cast(1,8190)
            update(3)
            eq(T.PlayerPosition(),nil)
            check(not visible(ns,1))
            eq(reads,0) eq(M.navSetCount,0)
        end)
    end
end

-- Read-only, optional camera observations. Never request a tracking change.
-- A map addon may already be displaying a sequence of flight points. A single
-- marker, a clipped point or a single numerical fit cannot authorize a view.
local _, ns = ...
local V = {}
ns.InstanceView = V
local I, T = ns.Instance, ns.Tracker
local s, number, secret = I.state, T.IsNumber, T.IsSecret
-- Test whether multiple already-displayed navigation points agree on a pitch.
-- u = cos(p) + b sin(p) is the forward component of a ray with screen
-- coordinates (a,b) in focal-length units. Its right component is a. Height
-- cancels. A point lies on the horizontal ray iff a*forward - u*right = 0.
-- For fixed pitch the unknowns are two translations plus cos(yaw), sin(yaw).
-- Eliminate both translations, then minimize the remaining 2x2 quadratic
-- on the unit circle. Only the angle is retained by the addon.
local abs, sin, cos, sqrt, atan2, rad = math.abs, math.sin, math.cos, math.sqrt, math.atan2, math.rad
local function fit(points, pitch, verify)
    local c,h = cos(pitch),sin(pitch)
    local xx,xy,yy, xn,yn,xw,yw, nn,nw,ww = 0,0,0, 0,0,0,0, 0,0,0
    for j=1,#points do
        local r = points[j]
        local x,y = r.a, c+r.b*h
        local k = x*x+y*y
        if k < 1e-5 then return math.huge end
        local p,q = x*r.n+y*r.w, x*r.w-y*r.n
        local ix,iy = x/k,y/k
        xx,xy,yy = xx+x*ix, xy+y*ix, yy+y*iy
        xn,yn,xw,yw = xn+p*ix, yn+p*iy, xw+q*ix, yw+q*iy
        nn,nw,ww = nn+p*p/k, nw+p*q/k, ww+q*q/k
    end
    local det = xx*yy-xy*xy
    if det < 0.025*#points*#points then return math.huge end
    local fn,rn,fw,rw = (xn*yy-yn*xy)/det, (yn*xx-xn*xy)/det, (xw*yy-yw*xy)/det, (yw*xx-xw*xy)/det
    nn,ww,nw = nn-xn*fn-yn*rn, ww-xw*fw-yw*rw, nw-xn*fw-yn*rw
    local diff = ww-nn
    local err = (nn+ww-sqrt(diff*diff+4*nw*nw))/(2*#points)
    if not verify then return math.max(0,err) end
    local yaw = 0.5*atan2(-2*nw,diff)
    local a,b = cos(yaw), sin(yaw)
    local f0, r0 = fn*a+fw*b, rn*a+rw*b
    local sign
    for j=1,#points do
        local r = points[j]
        local f, right = r.n*a+r.w*b-f0, r.n*b-r.w*a+r0
        local x,y = r.a, c+r.b*h
        local depth = (x*right + y*f)/(x*x+y*y)
        if not sign then sign = depth > 0 and 1 or -1 end
        if depth*sign < 10 or abs(x*f-y*right) > 0.7*sqrt(x*x+y*y)
            or abs(r.b*c-h) > 0.75*sqrt(x*x+y*y) then return math.huge end
    end
    if sign < 0 then yaw = yaw + math.pi end
    return math.max(0,err), yaw
end

local function solve(points)
    if #points < 7 then return end
    local low,high,step = rad(5),rad(88),rad(1)
    local best,value,runner = nil,math.huge,math.huge
    local a,b = math.huge, fit(points,low)
    for i=0,83 do
        local p=low+i*step
        local v=i==83 and math.huge or fit(points,p+step)
        if b <= a and b < v then
            local l,r=math.max(low,p-step),math.min(high,p+step)
            for j=1,18 do
                local u,w=(2*l+r)/3,(l+2*r)/3
                if fit(points,u) < fit(points,w) then r=w else l=u end
            end
            local mid=(l+r)/2
            local err=fit(points,mid)
            if err < value then runner,best,value=value,mid,err
            elseif err < runner then runner=err end
        end
        a,b=b,v
    end
    if not best or value>0.25^2 or runner < value+0.4^2 then return nil,"residual",best,value,runner end
    local margin=rad(0.55)
    if math.min(fit(points,best-margin),fit(points,best+margin)) < value+0.15^2 then return nil,"weak",best,value end
    local e,y=fit(points,best,true)
    if not y then return nil,"invalid",best,value end
    return best,y,e
end
V.Solve = solve

-- The common origin is arbitrary. Never mix different continent charts.
-- GetMapWorldSize gives the chart dimensions in yards. All positions below
-- are landmarks. No unit location is queried, transmitted or saved.
local function chart(map, index)
    local width,height = C_Map.GetMapWorldSize(map)
    if not number(width) or not number(height) or width<100 or height<100
        or width>100000 or height>100000 then return end
    local list = C_TaxiMap.GetTaxiNodesForMap(map)
    if secret(list) or type(list)~="table" then return end
    for _,node in ipairs(list) do
        if not secret(node) and type(node)=="table" and number(node.nodeID) then
            local pos=node.position
            if not secret(pos) and pos and number(pos.x) and number(pos.y)
                and pos.x>=0 and pos.x<=1 and pos.y>=0 and pos.y<=1 then
                local id=node.nodeID
                if index[id]~=nil then index[id]=false
                else index[id]={map=map,n=(0.5-pos.y)*height,w=(0.5-pos.x)*width} end
            end
        end
    end
end

local function reset(q)
    q.prev,q.prevX,q.prevY,q.region,q.started = nil,nil,nil,nil,nil
    q.now,q.late,q.seen,q.waiting = {},{},{},{}
end

local function collect(list,seen,id,x,y)
    if not id or seen[id] then return end
    seen[id]=true
    list[#list+1]={n=id.n,w=id.w,a=x,b=y}
end

-- A frame can show the previous target for a tick. Keep these two possible
-- orderings separate. Each accepted result needs a second disjoint sample
-- window, with the same direction, pitch, scale and stationary origin.
local function sample(q,base,scale,t)
    local pin, id = C_SuperTrack.GetSuperTrackedMapPin()
    local taxi = Enum.SuperTrackingMapPinType.TaxiNode
    if secret(pin) or not number(id) or not number(taxi) or pin~=taxi then return "idle" end
    if not s.nodes then
        s.nodes={}
        chart(1414,s.nodes)
        chart(1415,s.nodes)
    end
    local point=s.nodes[id]
    if not point then return "map" end
    local f=C_Navigation.GetFrame()
    if secret(f) or not f or f.IsForbidden and f:IsForbidden() then return "frame" end
    local ok=C_Navigation.HasValidScreenPosition()
    local clamped=C_Navigation.WasClampedToScreen()
    if secret(ok) or secret(clamped) or ok~=true or clamped~=false then return "clipped" end
    local x,y=f:GetCenter()
    local sc=f:GetEffectiveScale()
    if not number(x) or not number(y) or not number(sc) or sc<=0 then return "frame" end
    x,y=(x*sc/scale-base.cx)/base.f, (y*sc/scale-base.cy)/base.f
    if not number(x) or not number(y) or abs(x)>100 or abs(y)>100 then return "frame" end
    if q.region and q.region~=point.map then q.first=nil reset(q) end
    q.region=point.map
    if q.first and q.first.region~=q.region then q.first=nil end
    if q.started and t-q.started>1 then reset(q) q.region=point.map end
    q.started=q.started or t
    if q.prevX==x and q.prevY==y then q.prev=point return "waiting" end
    collect(q.now,q.seen,point,x,y)
    collect(q.late,q.waiting,q.prev,x,y)
    q.prev,q.prevX,q.prevY=point,x,y
    if math.max(#q.now,#q.late)<7 then return "waiting" end
    local p,yaw=solve(q.now)
    if not p and #q.late<7 and #q.now==7 then return "waiting" end
    if not p then p,yaw=solve(q.late) end
    local region=q.region
    reset(q)
    q.next=t+0.12
    if not p then q.first=nil return "ambiguous" end
    local first=q.first
    q.first={t=t,p=p,yaw=yaw,region=region}
    if not first or t-first.t>1.5 or abs(first.p-p)>rad(0.18)
        or abs((first.yaw-yaw+math.pi)%(2*math.pi)-math.pi)>rad(0.15) then return "confirming" end
    q.pitch,q.yaw,q.first=(p+first.p)*0.5,yaw,nil
    return "measured"
end

function V.Reset()
    s.survey=nil
end

local function compatible(q,base,scale)
    return q and q.map==s.map and q.angle==s.angle and q.f==base.f and q.zoom==base.zoom
        and q.scale==scale and q.cx==base.cx and q.cy==base.cy and s.moving==false
        and (s.n-q.north)^2+(s.w-q.west)^2<0.001
end

function V.Reading(base,scale)
    local q=s.survey
    if q and q.pitch and compatible(q,base,scale) and not InCombatLockdown()
        and not s.pair and not s.turning and not s.looking and not s.dragging and not s.controlLost
        and ns.db.ground.navAnchor~="off" then return q.pitch,q.yaw end
end

function V.Poll(base,scale)
    if not (C_SuperTrack and C_SuperTrack.GetSuperTrackedMapPin and C_Navigation and C_Navigation.GetFrame
        and C_Navigation.WasClampedToScreen and C_Navigation.HasValidScreenPosition and Enum and Enum.SuperTrackingMapPinType
        and C_TaxiMap and C_TaxiMap.GetTaxiNodesForMap and C_Map and C_Map.GetMapWorldSize) then return end
    if InCombatLockdown() or s.pair or s.moving~=false or s.turning or s.looking or s.dragging or s.controlLost
        or not base.fovRead or not base.zoomRead or base.zoom<2 or ns.db.ground.navAnchor=="off"
        or not number(scale) or scale<=0 or not number(base.f) or base.f<=0
        or ns.Nav.state.ours or ns.Nav.state.pending or ns.Nav.state.leaving then V.Reset() return end
    local t,q=GetTime(),s.survey
    if not compatible(q,base,scale) or t-q.t>0.25 then
        q={map=s.map,angle=s.angle,north=s.n,west=s.w,f=base.f,cx=base.cx,cy=base.cy,zoom=base.zoom,scale=scale}
        reset(q)
        s.survey=q
    end
    q.t=t
    if q.pitch or q.next and t<q.next then return end
    local ok,reason=pcall(sample,q,base,scale,t)
    if not ok then reason="unavailable" end
    s.rays=reason
    if reason=="idle" or reason=="frame" or reason=="clipped" or reason=="map" or reason=="unavailable" then
        if q.prev or q.started then reset(q) end
        q.first,q.next=nil,t+0.15
    end
end

-- Geometry only. This compares strokes with a known camera, independently of
-- how the game supplies that camera or where the spell actually lands.
return function(test, setup, eq, check, near, out)
    local sin, cos, pi, sqrt = math.sin, math.cos, math.pi, math.sqrt
    local function distance(x, y, ax, ay, bx, by)
        local u, v = bx - ax, by - ay
        local len = u*u + v*v
        local t = len > 0 and ((x-ax)*u + (y-ay)*v)/len or 0
        t = math.min(1, math.max(0, t))
        return sqrt((x-ax-t*u)^2 + (y-ay-t*v)^2)
    end

    local function drawing(G, scale)
        local box = CreateFrame("Frame", nil, UIParent)
        box:SetScale(scale)
        local d = {box=box, lines={}}
        for k = 1, G.SECTORS do d.lines[k] = box:CreateLine(nil, "BORDER") end
        return d
    end

    local function scene(width, height, scale, zoom, pitch, yaw, n, w, r, fov)
        UIParent:SetSize(width/scale, height/scale)
        local c = {cx=width/scale/2, cy=height/scale/2, target=2.234, pitch=math.rad(pitch),
            zoom=zoom, yaw=yaw, f=height/scale/2/math.tan(math.rad((fov or 90)*0.3))}
        return {c=c, n=n, w=w, r=r, scale=scale}
    end

    local function paint(G, d, a, dashed, ox, oy)
        G.DrawOutline(d, a.c, a.n, a.w, a.r, ox or 0, oy or 0, {0.2,0.7,1}, 0.6, dashed)
    end

    -- Compare a dense reference *including points between consecutive vertices*
    -- with the actual Line endpoints. A missing piece in the viewport fails too.
    local function checkArc(G, d, a, ox, oy, density)
        local byAngle = {}
        for _, l in ipairs(d.lines) do
            if l:IsShown() then
                byAngle[#byAngle+1] = l
                near(l._thick * a.scale, 1.5, 1e-7)
                near(l._color[4], 0.6)
            end
        end
        table.sort(byAngle, function(l,r) return l._k.lo < r._k.lo end)
        local worst, count, j, old = 0, 0, 1, 0
        -- Independent ray basis, using an explicit camera position.
        local c = a.c
        local cp,sp,cn,sn = cos(c.pitch),sin(c.pitch),cos(c.yaw),sin(c.yaw)
        local camN,camW,camZ = -c.zoom*cp*cn,-c.zoom*cp*sn,c.target+c.zoom*sp
        local function point(k)
            local t = k * pi/18
            local n,w = a.n+a.r*cos(t)-camN,a.w+a.r*sin(t)-camW
            local forward = n*cn+w*sn
            local depth = forward*cp+camZ*sp
            if depth<0.3 then return end
            return c.cx+c.f*(n*sn-w*cn)/depth,c.cy+c.f*(forward*sp-camZ*cp)/depth,depth
        end
        density = density or 1000
        for sample=0, 36*density-1 do
            local k = (sample + 0.5)/density
            local x,y,z = point(k)
            if x and z >= G.NEAR + 0.001 and x+ox > 0 and y+oy > 0 and x+ox < a.c.cx*2 and y+oy < a.c.cy*2 then
                while byAngle[j] and byAngle[j]._k.hi < k do j=j+1 end
                local l = byAngle[j]
                check(l and l._k.lo <= k, "missing visible arc at angle "..k*10)
                count = count + 1
                local err = distance(x+ox,y+oy,l._start[1],l._start[2],l._end[1],l._end[2])
                worst = math.max(worst, err * a.scale)
                local px,py,pz = point(math.floor(k))
                local qx,qy,qz = point(math.ceil(k))
                if px and qx and math.min(pz,qz) >= G.NEAR then
                    old = math.max(old, distance(x,y,px,py,qx,qy)*a.scale)
                end
            end
        end
        check(worst < G.CURVE_PX + 0.025, "physical error: "..worst)
        check(#d.lines <= G.MAX_LINES, "pool size "..#d.lines)
        return worst, old, count, #byAngle
    end

    test("curves: dense coverage near the rim, across the near plane, on ultrawide and 4K", function()
        local G = setup({playerBuild=true}).Ground
        local cases = {
            {1920,1080,1,8,58,0,19.7,0,20},
            {3840,2160,0.65,9,59,0.1,19.7,0,20},
            {3440,1440,0.8,6,20,-0.3,4,0,8},
            {1920,1080,1.2,30,82,1.75,1,0,6},
            {2560,1440,0.71,3,12,2.3,-6,3,8,75},
            {3840,2160,1,20,40,0.9,2.8,3.1,5,105},
            {1920,1080,1,1.1,3,0,7.5,0,8},
            {1280,720,0.7,27,10,2.5,4,0,30},
            {3840,2160,1,35,78,0.18,2,-1,17,80},
        }
        local worst, old, total, peak = 0, 0, 0, 0
        for i, params in ipairs(cases) do
            local a = scene(unpack(params))
            local d = drawing(G, a.scale)
            local ox, oy = i == 5 and -40 or 0, i == 6 and 80 or 0
            paint(G,d,a,false,ox,oy)
            local err, before, n, lines = checkArc(G,d,a,ox,oy)
            worst, old, total, peak = math.max(worst,err), math.max(old,before), total+n, math.max(peak,lines)
            if i <= 2 then
                out(string.format("        rim @%dpx: %.3f -> %.3f physical px, %d samples, %d lines", params[1],before,err,n,lines))
                check(n > 1000 and err*4 < before)
            end
        end
        out(string.format("        %d samples, peak %.3f -> %.3f physical px, up to %d visible lines",total,old,worst,peak))
        check(total > 50000 and peak > 36)
    end)

    test("curves: deterministic projection sweep across zoom, pitch, scale and viewport", function()
        local G = setup({playerBuild=true}).Ground
        local wide = os.getenv("AOEKING_CURVE_SWEEP") == "1"
        local seed, worst, peak, total = wide and 88171 or 4581, 0, 0, 0
        local views, density = wide and 3600 or 240, wide and 72 or 40
        local function value(a,b)
            seed = (seed * 16807) % 2147483647
            return a + (b-a)*seed/2147483647
        end
        local screens = {{1280,720},{1920,1080},{2560,1440},{3440,1440},{3840,2160},{7680,4320}}
        for i = 1, views do
            local size = screens[1+(i-1)%#screens]
            local r, yaw, distance = wide and value(1,55) or value(2,45), value(-pi,pi), value(-4,22)
            if i%3 == 0 then distance = r + value(-1,1) end
            local off = value(-0.45,0.45)
            local a = scene(size[1],size[2],value(0.45,1.5),wide and value(0.5,40) or value(1,39),
                wide and value(1,90) or value(3,89),yaw,distance*cos(yaw+off),distance*sin(yaw+off),
                r,wide and value(55,125) or value(65,110))
            local d = drawing(G, a.scale)
            local ox,oy = value(-90,90),value(-70,70)
            paint(G,d,a,false,ox,oy)
            local err, _, n, lines = checkArc(G,d,a,ox,oy,density)
            check(not d.edge.overflow)
            worst, total, peak = math.max(worst,err), total+n, math.max(peak,lines)
        end
        out(string.format("        %d views, %d samples, peak %.3f physical px, up to %d lines",views,total,worst,peak))
        check(total > (wide and 4000000 or 60000))
    end)

    test("curves: walk through a 30 yard boundary with the same pooled lines and changing UI scale", function()
        local G = setup({playerBuild=true}).Ground
        local d = drawing(G, 1)
        local worst, peak, total = 0,0,0
        for i=0,239 do
            -- Approach the far rim, cross it, then move back by subpixels.
            local scale = i<70 and 1 or i<160 and 0.64 or 0.88
            d.box:SetScale(scale)
            local distance = i<180 and (19+i*7/60) or (40-(i-180)*0.00004)
            local yaw = math.sin(i*0.02)*0.1
            local a = scene(3840,2160,scale,19,46,yaw,-distance,2,30)
            paint(G,d,a,false)
            local err, _, n, lines = checkArc(G,d,a,0,0,60)
            check(not d.edge.overflow)
            worst, peak, total = math.max(worst,err),math.max(peak,lines),total+n
        end
        out(string.format("        crossing: 240 frames, %d points, peak %.4f px, %d lines",total,worst,peak))
        check(total>15000)
    end)

    test("curves: subdivision preserves 18 gaps and releases unused pieces without reallocating", function()
        local G = setup().Ground
        local d = drawing(G, 1)
        local a = scene(3840,2160,1,33,75,0.32,0,0,12)
        paint(G,d,a,false)
        local count, calls = #d.lines, G.calls
        check(count > 72)
        G.DrawOutline(d,a.c,a.n,a.w,a.r,0,0,{0.9,0.1,0.1},0.27,false)
        for _,l in ipairs(d.lines) do
            if l:IsShown() then near(l._color[4],0.27) end
        end
        paint(G,d,a,false)
        eq(G.calls,calls)
        for _,l in ipairs(d.lines) do
            if l:IsShown() then near(l._color[4],0.6) end
        end
        paint(G,d,a,true)
        local seen = {}
        for _, l in ipairs(d.lines) do
            if l:IsShown() then
                local k = math.ceil(l._k.hi)
                eq(k%2,1)
                seen[k] = true
            end
        end
        for k=1,36,2 do check(seen[k], "dash "..k) end
        a.w = 700
        paint(G,d,a,false)
        for _, l in ipairs(d.lines) do check(not l:IsShown()) end
        a.w = 0
        paint(G,d,a,false)
        eq(#d.lines, count)
        eq(d.ring,nil) eq(d.fillTexture,nil)
    end)
end

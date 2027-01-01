-- AoE King: settings for the nine classes and thrown items. Three themes:
-- Forever (colors of the WoW: Forever logo), Dark and Caverns of Time. No external libraries.
local ADDON, ns = ...
local C = {}
ns.Config = C

local L = ns.L
local MEDIA = "Interface\\AddOns\\AoEKing\\Media\\"
local W, H, SIDE = 1048, 736, 216
local CONTENT_W = W - SIDE - 32

-- ===== Themes ==============================================================
local function hex(h)
    return { tonumber(h:sub(2, 3), 16) / 255, tonumber(h:sub(4, 5), 16) / 255, tonumber(h:sub(6, 7), 16) / 255 }
end

local THEMES = {
    forever = { -- WoW: Forever logo: ocean blue, cyan glow, bronze frame, cream letters
        win = hex("#0a2233"), nav = hex("#071a28"), line = hex("#173a52"), edge = hex("#6e4e30"),
        card = hex("#0e3047"), cardEdge = hex("#1d4a66"), text = hex("#faead3"), muted = hex("#ceb28f"),
        dim = hex("#8f7051"), accent = hex("#2aafcf"), accentText = hex("#062234"), active = hex("#10405e"),
        activeText = hex("#fdfaf5"), ok = hex("#7fd6c2"), icon = hex("#f0d4b0"),
        stripe = { hex("#8f7051"), hex("#2aafcf"), hex("#8f7051") },
    },
    dark = {
        win = hex("#151619"), nav = hex("#111214"), line = hex("#2a2c30"), edge = hex("#34373c"),
        card = hex("#1c1e21"), cardEdge = hex("#34373c"), text = hex("#e8e8e8"), muted = hex("#b4b8be"),
        dim = hex("#7c8087"), accent = hex("#8fb4d8"), accentText = hex("#111214"), active = hex("#23272d"),
        activeText = hex("#ffffff"), ok = hex("#9fd6a8"), icon = hex("#cfd3d8"),
    },
    caverns = { -- Caverns of Time: sand, bronze dragonflight, violet time rifts
        win = hex("#1e150c"), nav = hex("#170f08"), line = hex("#3d2b17"), edge = hex("#8a6230"),
        card = hex("#2a1d10"), cardEdge = hex("#5a3f20"), text = hex("#f2deb3"), muted = hex("#c9a877"),
        dim = hex("#8f7350"), accent = hex("#e0a83c"), accentText = hex("#1e150c"), active = hex("#3a2814"),
        activeText = hex("#fff0cc"), ok = hex("#b4a3f0"), icon = hex("#e0a83c"),
        stripe = { hex("#8a6230"), hex("#e0a83c"), hex("#9b86e0") },
    },
}
C.THEMES = THEMES
C.THEME_ORDER = { "forever", "dark", "caverns" }
local THEME_NAMES = { forever = "THEME_FOREVER", dark = "THEME_DARK", caverns = "THEME_CAVERNS" }

local T = THEMES.forever
local painters = {}   -- run on every theme change
local refreshers = {} -- run when settings change outside the window (import, reset)

local function paint(fn)
    painters[#painters + 1] = fn
    fn(T)
    return fn
end

local function color(role) local c = T[role] return c[1], c[2], c[3] end

local function apply()
    ns.Tracker.RefreshRadii()
    ns.Radar.ApplyConfig()
    ns.Ground.Apply()
end

-- dotted fields ("ground.opacity") point into sub-tables of the profile
local function getField(field)
    local t, k = ns.db, field
    local a, b = field:match("^([^%.]+)%.(.+)$")
    if a then t, k = ns.db[a], b end
    return t[k]
end
local function setField(field, v)
    local t, k = ns.db, field
    local a, b = field:match("^([^%.]+)%.(.+)$")
    if a then t, k = ns.db[a], b end
    t[k] = v
end
local function binding(field)
    if type(field) == "table" then return field.get, field.set end
    return function() return getField(field) end, function(v) setField(field, v) end
end

-- ===== Building blocks =====================================================
local function rect(parent, role, layer, alpha)
    local t = parent:CreateTexture(nil, layer or "BACKGROUND")
    t:SetAllPoints(parent)
    t.role = role
    paint(function() local r, g, b = color(t.role) t:SetColorTexture(r, g, b, alpha or 1) end)
    return t
end

local function border(f, role, thickness)
    local th = thickness or 1
    local lines = {}
    local function line(p1, p2, horizontal)
        local t = f:CreateTexture(nil, "BORDER")
        t:SetPoint(p1)
        t:SetPoint(p2)
        if horizontal then t:SetHeight(th) else t:SetWidth(th) end
        lines[#lines + 1] = t
    end
    line("TOPLEFT", "TOPRIGHT", true)
    line("BOTTOMLEFT", "BOTTOMRIGHT", true)
    line("TOPLEFT", "BOTTOMLEFT", false)
    line("TOPRIGHT", "BOTTOMRIGHT", false)
    local b = { lines = lines, role = role }
    function b:Set(newRole) self.role = newRole or self.role
        local r, g, bl = color(self.role)
        for _, t in ipairs(self.lines) do t:SetColorTexture(r, g, bl, 1) end
    end
    paint(function() b:Set() end)
    return b
end

local function hline(parent, role)
    local t = parent:CreateTexture(nil, "BORDER")
    t:SetHeight(1)
    t.role = role or "line"
    paint(function() local r, g, b = color(t.role) t:SetColorTexture(r, g, b, 1) end)
    return t
end

-- Only text changes during a language switch. Keep frames, focus, scroll offsets and edits.
local languageUpdates = {}
local function onLanguageChange(fn)
    languageUpdates[#languageUpdates + 1] = fn
    fn()
end

local function textFor(key)
    return function() return L[key] end
end

local function label(parent, font, role, msg)
    local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlight")
    fs:SetJustifyH("LEFT")
    fs.role = role or "text"
    if type(msg) == "function" then
        onLanguageChange(function() fs:SetText(msg()) end)
    elseif msg then
        fs:SetText(msg)
    end
    paint(function() fs:SetTextColor(color(fs.role)) end)
    return fs
end

local function tooltip(f, textFn)
    f:HookScript("OnEnter", function(self)
        if not GameTooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(type(textFn) == "function" and textFn() or textFn)
        GameTooltip:Show()
    end)
    f:HookScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
end

-- primary = filled with the accent frame; otherwise a quiet card button
local function button(parent, caption, width, onClick, primary)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(width or 140, 28)
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetAllPoints(b)
    b.frame = border(b, primary and "accent" or "cardEdge")
    b.caption = label(b, "GameFontHighlightSmall", primary and "activeText" or "muted", caption)
    b.caption:SetPoint("CENTER")
    b.caption:SetWidth((width or 140) - 8)
    b.caption:SetJustifyH("CENTER")
    local function update()
        local r, g, bl = color(primary and "active" or "card")
        local k = b.hover and 1.25 or 1
        b.bg:SetColorTexture(math.min(1, r * k + (b.hover and 0.02 or 0)), math.min(1, g * k + (b.hover and 0.02 or 0)),
            math.min(1, bl * k + (b.hover and 0.02 or 0)), 1)
    end
    paint(update)
    b:SetScript("OnEnter", function() b.hover = true update() end)
    b:SetScript("OnLeave", function() b.hover = false update() end)
    b:SetScript("OnClick", function() ns.Safe("config", onClick) end)
    return b
end

local function checkbox(parent, caption, field, width)
    local get, set = binding(field)
    local f = CreateFrame("Button", nil, parent)
    f:SetSize(width or 210, 28)
    local boxF = CreateFrame("Frame", nil, f)
    boxF:SetSize(16, 16)
    boxF:SetPoint("LEFT")
    rect(boxF, "card")
    local edge = border(boxF, "cardEdge")
    local tick = boxF:CreateTexture(nil, "ARTWORK")
    tick:SetPoint("TOPLEFT", 3, -3)
    tick:SetPoint("BOTTOMRIGHT", -3, 3)
    f.text = label(f, "GameFontHighlight", "text", caption)
    f.text:SetPoint("LEFT", boxF, "RIGHT", 10, 0)
    f.text:SetWidth((width or 210) - 26)
    local function update()
        local on = get() and true or false
        local r, g, b = color("accent")
        tick:SetColorTexture(r, g, b, 1)
        tick:SetShown(on)
        edge:Set(on and "accent" or "cardEdge")
    end
    paint(update)
    refreshers[#refreshers + 1] = update
    f:SetScript("OnClick", function()
        ns.Safe("config", function()
            set(not get())
            update()
            apply()
        end)
    end)
    f.update = update
    return f
end

-- on/off switch (the master "paint areas" toggle)
local function switch(parent, field)
    local get, set = binding(field)
    local s = CreateFrame("Button", nil, parent)
    s:SetSize(46, 24)
    local track = s:CreateTexture(nil, "BACKGROUND")
    track:SetAllPoints(s)
    local knob = s:CreateTexture(nil, "ARTWORK")
    knob:SetSize(18, 18)
    local function update()
        local on = get() and true or false
        local r, g, b = color(on and "accent" or "cardEdge")
        track:SetColorTexture(r, g, b, 1)
        r, g, b = color(on and "accentText" or "muted")
        knob:SetColorTexture(r, g, b, 1)
        knob:ClearAllPoints()
        knob:SetPoint(on and "RIGHT" or "LEFT", on and -3 or 3, 0)
    end
    paint(update)
    refreshers[#refreshers + 1] = update
    s:SetScript("OnClick", function()
        ns.Safe("config", function()
            set(not get())
            update()
            apply()
        end)
    end)
    s.update = update
    return s
end

-- mutually exclusive choices in one framed row: options = { { label, value } }
local function segmented(parent, options, field, width)
    local get, set = binding(field)
    local f = CreateFrame("Frame", nil, parent)
    local n = #options
    f:SetSize(width or 300, 32)
    border(f, "cardEdge")
    local each = (width or 300) / n
    f.buttons = {}
    local function same(a, b)
        if type(a) == "number" and type(b) == "number" then return math.abs(a - b) < 1e-6 end
        return a == b
    end
    local function update()
        local current = get()
        for _, b in ipairs(f.buttons) do
            local on = same(current, b.value)
            local r, g, bl = color("active")
            b.bg:SetColorTexture(r, g, bl, on and 1 or (b.hover and 0.45 or 0))
            b.text.role = on and "activeText" or "muted"
            b.text:SetTextColor(color(b.text.role))
        end
    end
    for i, o in ipairs(options) do
        local b = CreateFrame("Button", nil, f)
        b:SetSize(each, 32)
        b:SetPoint("TOPLEFT", (i - 1) * each, 0)
        b.bg = b:CreateTexture(nil, "BACKGROUND")
        b.bg:SetAllPoints(b)
        b.text = label(b, "GameFontHighlightSmall", "muted", o.label)
        b.text:SetPoint("CENTER")
        b.text:SetWidth(each - 6)
        b.text:SetJustifyH("CENTER")
        b.value = o.value
        if i > 1 then
            local sep = b:CreateTexture(nil, "BORDER")
            sep:SetWidth(1)
            sep:SetPoint("TOPLEFT")
            sep:SetPoint("BOTTOMLEFT")
            paint(function() local r, g, bl = color("cardEdge") sep:SetColorTexture(r, g, bl, 1) end)
        end
        b:SetScript("OnEnter", function() b.hover = true update() end)
        b:SetScript("OnLeave", function() b.hover = false update() end)
        b:SetScript("OnClick", function()
            ns.Safe("config", function()
                set(o.value)
                update()
                apply()
            end)
        end)
        f.buttons[i] = b
    end
    paint(update)
    refreshers[#refreshers + 1] = update
    return f
end

local function slider(parent, caption, min, max, step, field, format, width)
    local get, set = binding(field)
    width = width or 300
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(width, 40)
    f.caption = label(f, "GameFontHighlightSmall", "muted", caption)
    f.caption:SetPoint("TOPLEFT")
    f.value = label(f, "GameFontHighlightSmall", "text")
    f.value:SetPoint("TOPRIGHT")
    f.value:SetJustifyH("RIGHT")
    local s = CreateFrame("Slider", nil, f)
    s:SetOrientation("HORIZONTAL")
    s:SetSize(width, 14)
    s:SetPoint("TOPLEFT", 0, -20)
    s:SetMinMaxValues(min, max)
    s:SetValueStep(step)
    if s.SetObeyStepOnDrag then s:SetObeyStepOnDrag(true) end
    s:EnableMouseWheel(true)
    local track = s:CreateTexture(nil, "BACKGROUND")
    track:SetPoint("LEFT")
    track:SetPoint("RIGHT")
    track:SetHeight(4)
    local thumb = s:CreateTexture(nil, "OVERLAY")
    thumb:SetSize(8, 14)
    s:SetThumbTexture(thumb)
    paint(function()
        local r, g, b = color("cardEdge")
        track:SetColorTexture(r, g, b, 1)
        r, g, b = color("accent")
        thumb:SetColorTexture(r, g, b, 1)
    end)
    local byCode = false
    s:SetScript("OnValueChanged", function(_, v)
        v = math.floor(v / step + 0.5) * step
        f.value:SetText(format(v))
        if byCode then return end
        ns.Safe("config", function()
            set(v)
            apply()
        end)
    end)
    s:SetScript("OnMouseWheel", function(self, delta) self:SetValue(self:GetValue() + delta * step) end)
    local function update()
        byCode = true
        s:SetValue(get())
        f.value:SetText(format(get()))
        byCode = false
    end
    refreshers[#refreshers + 1] = update
    f.slider, f.update = s, update
    update()
    return f
end

-- Game color picker (modern API, with fallback). Works on any { r, g, b, a } table reached by get/set.
local function pickColor(get, set, onChange)
    local before = get()
    before = { before[1], before[2], before[3], before[4] or 1 }
    local function readPicker()
        local r, g, b = ColorPickerFrame:GetColorRGB()
        set({ r, g, b, 1 })
        onChange()
        apply()
    end
    local info = {
        r = before[1], g = before[2], b = before[3], hasOpacity = false,
        swatchFunc = readPicker,
        cancelFunc = function() set(before) onChange() apply() end,
    }
    if ColorPickerFrame.SetupColorPickerAndShow then
        ColorPickerFrame:SetupColorPickerAndShow(info)
    else
        ColorPickerFrame.func, ColorPickerFrame.opacityFunc = info.swatchFunc, info.opacityFunc
        ColorPickerFrame.cancelFunc, ColorPickerFrame.hasOpacity = info.cancelFunc, false
        ColorPickerFrame:SetColorRGB(before[1], before[2], before[3])
        ColorPickerFrame:Show()
    end
end

-- color swatch button; onReset (right click) is optional
local function swatch(parent, get, set, tip, onReset, w, h)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(w or 56, h or 32)
    if b.RegisterForClicks then b:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
    rect(b, "card")
    local edge = border(b, "cardEdge")
    b.color = b:CreateTexture(nil, "ARTWORK")
    b.color:SetPoint("TOPLEFT", 10, -8)
    b.color:SetPoint("BOTTOMRIGHT", -10, 8)
    local function update()
        local c = get()
        b.color:SetColorTexture(c[1], c[2], c[3], 1)
    end
    b:SetScript("OnEnter", function() edge:Set("accent") end)
    b:SetScript("OnLeave", function() edge:Set("cardEdge") end)
    b:SetScript("OnClick", function(_, mouse)
        ns.Safe("config", function()
            if mouse == "RightButton" then
                if onReset then onReset() update() apply() end
            else
                pickColor(get, set, update)
            end
        end)
    end)
    if tip then tooltip(b, tip) end
    refreshers[#refreshers + 1] = update
    b.update = update
    update()
    return b
end

-- Multi-line text box (export/import)
local function textBox(parent, width, height)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(width, height)
    rect(f, "card")
    border(f, "cardEdge")
    local e = CreateFrame("EditBox", nil, f)
    e:SetMultiLine(true)
    e:SetAutoFocus(false)
    e:SetFontObject(ChatFontNormal)
    e:SetPoint("TOPLEFT", 8, -8)
    e:SetPoint("BOTTOMRIGHT", -8, 8)
    e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    paint(function() if e.SetTextColor then e:SetTextColor(color("text")) end end)
    f.edit = e
    return f
end

-- a page that scrolls with the mouse wheel; returns scroll frame and its child
local function scrollPage(parent)
    local sf = CreateFrame("ScrollFrame", nil, parent)
    sf:SetAllPoints(parent)
    local child = CreateFrame("Frame", nil, sf)
    child:SetSize(CONTENT_W, 10)
    sf:SetScrollChild(child)
    sf:EnableMouseWheel(true)
    local bar = sf:CreateTexture(nil, "OVERLAY")
    bar:SetWidth(3)
    paint(function() local r, g, b = color("accent") bar:SetColorTexture(r, g, b, 0.55) end)
    local function place()
        local range = sf.GetVerticalScrollRange and sf:GetVerticalScrollRange() or 0
        local view = sf.GetHeight and sf:GetHeight() or 0
        if not range or range <= 0 or not view or view <= 0 then bar:Hide() return end
        local cur = sf.GetVerticalScroll and sf:GetVerticalScroll() or 0
        local size = math.max(24, view * view / (view + range))
        bar:ClearAllPoints()
        bar:SetHeight(size)
        bar:SetPoint("TOPRIGHT", sf, "TOPRIGHT", 6, -((view - size) * (cur or 0) / range))
        bar:Show()
    end
    sf:SetScript("OnMouseWheel", function(self, delta)
        local range = self.GetVerticalScrollRange and self:GetVerticalScrollRange() or 0
        local cur = self.GetVerticalScroll and self:GetVerticalScroll() or 0
        local v = math.max(0, math.min(range or 0, (cur or 0) - delta * 40))
        self:SetVerticalScroll(v)
        place()
    end)
    sf:SetScript("OnShow", place)
    sf:SetScript("OnScrollRangeChanged", place) -- the client knows the range one picture after the page opens
    sf.place, sf.child = place, child
    bar:Hide()
    return sf, child
end

-- vertical stacker: put(widget, height, x)
local function stack(page)
    local s = { y = 0 }
    function s.put(w, height, x)
        w:SetPoint("TOPLEFT", page, "TOPLEFT", x or 0, s.y)
        s.y = s.y - (height or 28)
        return w
    end
    function s.gap(n) s.y = s.y - n end
    return s
end

local function section(page, st, caption)
    st.gap(6)
    local t = label(page, "GameFontNormalSmall", "dim", caption)
    st.put(t, 16)
    local l = hline(page, "line")
    l:SetPoint("TOPLEFT", page, "TOPLEFT", 0, st.y)
    l:SetPoint("TOPRIGHT", page, "TOPLEFT", CONTENT_W - 8, st.y)
    st.gap(10)
end

local function times(v) return string.format("%.1fx", v) end

-- ===== Window ==============================================================
local window, pages, nav = nil, {}, {}
C._pages, C._nav = pages, nav

local function statusLine()
    local g = ns.db.ground
    if not g.enabled then return L.STATUS_OFF, "dim" end
    local n = 0
    for _ in pairs(ns.Tracker.active) do n = n + 1 end
    local own = ns.Tracker.OwnAreas()
    if n == 0 then return own and L.STATUS_WAITING_AREA or L.STATUS_WAITING, "muted" end
    local mode = tostring(ns.Ground._mode or "")
    if mode == "noPosition" then return L.STATUS_NO_POSITION, "muted" end
    if ns.Instance.state.kind then
        local visible = 0
        for _, reg in pairs(ns.Tracker.active) do
            if reg.n and reg.map == ns.Instance.state.map and not reg.test then visible = visible + 1 end
        end
        if visible == 0 then return ns.Instance.RecoveryHint() or L.STATUS_NO_POSITION, "muted" end
        n = visible
        if mode == "instance" then return string.format(L.STATUS_LOCAL, n), "muted" end
        if mode == "noAnchor" then return L.STATUS_ALIGN, "muted" end
    end
    if mode == "noAnchor" or mode == "" then return own and L.STATUS_HIDDEN_AREA or L.STATUS_HIDDEN, "muted" end
    if own then return string.format(L.STATUS_AREA, n), "ok" end
    if mode:find("^attached") or mode == "estimate" then return string.format(L.STATUS_ATTACHED, n), "ok" end
    return string.format(L.STATUS_CAMERA, n), "ok"
end
C.StatusLine = statusLine

local function showTab(name)
    if C._languageMenu then C._languageMenu:Hide() end
    for n, p in pairs(pages) do p:SetShown(n == name) end
    for n, b in pairs(nav) do b.selected = (n == name) b.update() end
    if window then window.title:SetText(nav[name] and nav[name].caption or "") end
    if pages[name] and pages[name].scroll then pages[name].scroll.place() end
    if C._testBtn then
        C._testBtn:SetShown(name == "shaman" or ns.Tracker.AreasFor(name:upper()) ~= nil)
        C._testBtn.caption:SetText(L[ns.Tracker.AreasFor((name or ""):upper()) and "SHOW_TEST_AREA" or "SHOW_TEST"])
    end
    if C._restoreBtn then
        C._restoreBtn:SetShown(name ~= "welcome")
        C._feedback:SetShown(name == "welcome")
    end
    C.currentTab = name
end
C.ShowTab = showTab

-- beta6: the tab icons are the addon's own drawings (Media/icon-*.tga, tools/make_icons.py),
-- in their own colors in every theme: lightning for the shaman, frost for the mage and so on.
local function className(file)
    return (L.CLASS and L.CLASS[file]) or file
end
C.ClassName = className

-- beta20: definitive non-Christmas Welcome art and tab icons (seasonal Christmas art removed).
function C.Festive()
    return false
end

local NAV_H, NAV_STEP = 38, 45
local function navButton(parent, key, caption, icon, y)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(SIDE - 20, NAV_H)
    b:SetPoint("TOPLEFT", 10, y)
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetAllPoints(b)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetSize(32, 32)
    b.icon:SetPoint("LEFT", 4, 0)
    b.text = label(b, "GameFontHighlight", "muted", caption)
    onLanguageChange(function() b.caption = caption() end)
    b.text:SetPoint("LEFT", b.icon, "RIGHT", 8, 0)
    function b.update()
        local r, g, bl = color("active")
        b.icon:SetTexture(icon == "misc" and "Interface\\Icons\\INV_Misc_Bomb_06" or MEDIA .. "icon-" .. icon)
        b.bg:SetColorTexture(r, g, bl, b.selected and 1 or (b.hover and 0.5 or 0))
        b.text.role = b.selected and "activeText" or "muted"
        b.text:SetTextColor(color(b.text.role))
        local v = (b.selected or b.hover) and 1 or 0.86
        b.icon:SetVertexColor(v, v, v)
    end
    paint(b.update)
    b:SetScript("OnEnter", function() b.hover = true b.update() end)
    b:SetScript("OnLeave", function() b.hover = false b.update() end)
    b:SetScript("OnClick", function() showTab(key) end)
    nav[key] = b
    return b
end

C.CLASS_OPEN = { "SHAMAN", "PALADIN", "HUNTER", "MAGE", "WARRIOR", "ROGUE", "PRIEST", "WARLOCK", "DRUID", "MISC" }

local function themeButton(parent, key, x)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(56, 28)
    b:SetPoint("BOTTOMLEFT", x, 106)
    local th = THEMES[key]
    local left = b:CreateTexture(nil, "ARTWORK")
    left:SetPoint("TOPLEFT", 3, -3)
    left:SetPoint("BOTTOMRIGHT", -15, 3)
    left:SetColorTexture(th.win[1], th.win[2], th.win[3], 1)
    local right = b:CreateTexture(nil, "ARTWORK")
    right:SetPoint("TOPLEFT", left, "TOPRIGHT", 0, 0)
    right:SetPoint("BOTTOMRIGHT", -3, 3)
    right:SetColorTexture(th.accent[1], th.accent[2], th.accent[3], 1)
    local edge = border(b, "line", 1)
    paint(function() edge:Set((ns.db and ns.db.theme or "forever") == key and "accent" or "line") end)
    tooltip(b, function() return L[THEME_NAMES[key]] end)
    b:SetScript("OnClick", function() C.ApplyTheme(key) end)
    b.key = key
    return b
end

local function buildSidebar()
    local side = CreateFrame("Frame", nil, window)
    side:SetPoint("TOPLEFT", 0, 0)
    side:SetPoint("BOTTOMLEFT", 0, 0)
    side:SetWidth(SIDE)
    rect(side, "nav")
    local edge = side:CreateTexture(nil, "BORDER")
    edge:SetWidth(1)
    edge:SetPoint("TOPRIGHT")
    edge:SetPoint("BOTTOMRIGHT")
    paint(function() local r, g, b = color("line") edge:SetColorTexture(r, g, b, 1) end)

    local logo = side:CreateTexture(nil, "ARTWORK")
    logo:SetSize(28, 28)
    logo:SetPoint("TOPLEFT", 13, -15)
    logo:SetTexture("Interface\\AddOns\\AoEKing\\Media\\logo")
    local name = label(side, "GameFontNormalLarge", "text", textFor("NAME"))
    name:SetPoint("LEFT", logo, "RIGHT", 8, 0)

    local y = -56
    navButton(side, "welcome", textFor("TAB_WELCOME"), "welcome", y)
    for _, file in ipairs(C.CLASS_OPEN) do
        y = y - NAV_STEP
        navButton(side, file:lower(), function() return className(file) end, file:lower(), y)
    end

    local tl = label(side, "GameFontDisableSmall", "dim", textFor("THEME"))
    tl:SetPoint("BOTTOMLEFT", 16, 142)
    C._themeButtons = {}
    for i, key in ipairs(C.THEME_ORDER) do
        C._themeButtons[key] = themeButton(side, key, 16 + (i - 1) * 64)
    end
    local current = label(side, "GameFontHighlightSmall", "muted")
    current:SetPoint("BOTTOMLEFT", 16, 86)
    paint(function() current:SetText(L[THEME_NAMES[ns.db and ns.db.theme or "forever"]] or "") end)
    -- beta6: the author's nick sits under the language button, small and blue in every theme
    local nick = side:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    nick:SetPoint("BOTTOMLEFT", 16, 26)
    nick:SetJustifyH("LEFT")
    nick:SetText("by GiantCrab")
    nick:SetTextColor(0.31, 0.64, 1.0)
    C._nick = nick
    local ver = label(side, "GameFontDisableSmall", "dim", function() return string.format(L.VERSION_N, ns.version or "?") end)
    ver:SetPoint("BOTTOMLEFT", 16, 10)
    return side
end

local function buildWelcome(page)
    -- The full 16:9 artwork is stored in a power-of-two texture.
    -- beta5: slightly smaller art leaves room for the strength row under the toggle.
    local art = page:CreateTexture(nil, "ARTWORK")
    art:SetSize(CONTENT_W - 64, (CONTENT_W - 64) * 9 / 16)
    art:SetPoint("TOP", page, "TOP")
    local greeting = label(page, "GameFontNormalLarge", "text", textFor("WELCOME_TEXT"))
    greeting:SetPoint("CENTER", page, "BOTTOM", 0, 164)
    greeting:SetWidth(CONTENT_W - 32)
    greeting:SetJustifyH("CENTER")
    local b = CreateFrame("Button", nil, page)
    b:SetSize(576, 88)
    b:SetPoint("BOTTOM", page, "BOTTOM", 0, 52)
    local bg = b:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(b)
    local edge = border(b, "accent", 2)
    b.caption = label(b, "GameFontNormalHuge", "activeText", textFor("CINEMA_BUTTON"))
    b.caption:SetPoint("CENTER", b, "CENTER", 0, 20)
    b.caption:SetWidth(550)
    b.caption:SetJustifyH("CENTER")
    b.status = label(b, "GameFontHighlight", "accent")
    b.status:SetPoint("CENTER", b, "CENTER", 0, -5)
    b.status:SetJustifyH("CENTER")
    b.warning = label(b, "GameFontHighlightSmall", "activeText", textFor("CINEMA_HINT"))
    b.warning:SetPoint("TOP", b.status, "BOTTOM", 0, -4)
    -- Strength row (2x, 5x, 8x and, since beta8, 10x). Shown only while the filter is on.
    local update
    local row = CreateFrame("Frame", nil, page)
    row:SetSize(#ns.Cinema.LEVELS * 116 - 12, 30)
    row:SetPoint("TOP", b, "BOTTOM", 0, -10)
    b.levelRow, b.levels = row, {}
    for i, n in ipairs(ns.Cinema.LEVELS) do
        local lb = CreateFrame("Button", nil, row)
        lb:SetSize(104, 30)
        lb:SetPoint("LEFT", row, "LEFT", (i - 1) * 116, 0)
        lb.bg = lb:CreateTexture(nil, "BACKGROUND")
        lb.bg:SetAllPoints(lb)
        lb.edge = border(lb, "cardEdge")
        lb.text = label(lb, "GameFontNormalLarge", "muted", n .. "x")
        lb.text:SetPoint("CENTER")
        lb.text:SetJustifyH("CENTER")
        lb.level = n
        lb:SetScript("OnEnter", function() lb.hover = true update() end)
        lb:SetScript("OnLeave", function() lb.hover = false update() end)
        lb:SetScript("OnClick", function() ns.Safe("cinema", function() ns.Cinema.SetLevel(n) end) end)
        b.levels[n] = lb
    end
    update = function()
        local enabled = ns.Cinema.active
        b.warning:SetShown(enabled)
        row:SetShown(enabled)
        local chosen = ns.Cinema.Level()
        for n, lb in pairs(b.levels) do
            local on = n == chosen
            local lr, lg, lbl = color("card")
            if on then lr, lg, lbl = 0.25, 0.08, 0.34 end
            local up = lb.hover and 0.055 or 0
            lb.bg:SetColorTexture(lr + up, lg + up, lbl + up, 1)
            lb.edge:Set(on and "ok" or "cardEdge")
            lb.text.role = on and "activeText" or "muted"
            lb.text:SetTextColor(color(lb.text.role))
        end
        local waiting = not enabled and AoEKingDB and AoEKingDB.cinemaRestore
        -- beta16/beta20: definitive Welcome campfire art (1024x512 JPG; game needs the extension in the path)
        art:SetTexture(MEDIA .. (enabled and "campfire-lit" or "campfire") .. ".jpg")
        local r, g, blue = color("active")
        if enabled then r, g, blue = 0.25, 0.08, 0.34 end
        local lift = b.hover and 0.055 or 0
        bg:SetColorTexture(r + lift, g + lift, blue + lift, 1)
        edge:Set(enabled and "ok" or "accent")
        b.status.role = enabled and "ok" or "activeText"
        b.status:SetTextColor(color(b.status.role))
        b.status:SetText(waiting and L.CINEMA_PENDING or (enabled and L.CINEMA_ON or L.CINEMA_OFF))
    end
    b:SetScript("OnEnter", function() b.hover = true update() end)
    b:SetScript("OnLeave", function() b.hover = false update() end)
    b:SetScript("OnClick", function() ns.Safe("cinema", ns.Cinema.Toggle) end)
    onLanguageChange(update)
    paint(update)
    C.RefreshCinema, C._cinema = update, b
    page.art, page.greeting = art, greeting
end

local function buildAppearance(page, st, noCounter)
    st.gap(14)
    local fl = label(page, "GameFontHighlight", "muted", textFor("EDGE"))
    fl:SetPoint("TOPLEFT", page, "TOPLEFT", 0, st.y - 9)
    local levels = {}
    for i, o in ipairs(ns.OPACITY_LEVELS) do levels[i] = { label = textFor(o.key), value = o.value } end
    local edge = st.put(segmented(page, levels, "ground.opacity", CONTENT_W - 110), 50, 110)
    C._edge = C._edge or edge

    local checks = {
        { textFor(noCounter and "ICON_AREA" or "ICON_SHORT"), "ground.centerIcon" },
        { textFor("TIME_SHORT"), "ground.timer" }, not noCounter and { textFor("PARTY_SHORT"), "ground.counter" } or nil,
    }
    local y0 = st.y
    for i, c in ipairs(checks) do
        local cb = checkbox(page, c[1], c[2], CONTENT_W / 2 - 8)
        cb:SetPoint("TOPLEFT", page, "TOPLEFT", ((i - 1) % 2) * (CONTENT_W / 2), y0 - math.floor((i - 1) / 2) * 30)
    end
    st.gap(noCounter and 46 or 76)
end

-- The first card of a class page: the switch of the circles and what they are doing now.
local statusUpdates = {}
function C._updateStatus() for _, fn in ipairs(statusUpdates) do fn() end end
local function circleCard(page, st, caption)
    local card = CreateFrame("Frame", nil, page)
    card:SetSize(CONTENT_W, 72)
    rect(card, "card")
    border(card, "cardEdge")
    local t = label(card, "GameFontNormal", "text", textFor(caption))
    t:SetPoint("TOPLEFT", 14, -12)
    t:SetWidth(CONTENT_W - 90)
    t:SetJustifyH("LEFT")
    local status = label(card, "GameFontHighlightSmall", "ok", "")
    status:SetPoint("TOPLEFT", 14, -46)
    status:SetWidth(CONTENT_W - 90)
    local sw = switch(card, "ground.enabled")
    sw:SetPoint("RIGHT", -14, 0)
    local function updateStatus()
        local txt, role = statusLine()
        status:SetText(txt)
        status.role = role
        status:SetTextColor(color(role))
    end
    paint(updateStatus)
    refreshers[#refreshers + 1] = updateStatus
    statusUpdates[#statusUpdates + 1] = updateStatus
    st.put(card, 86)
    return sw, status
end

-- The switches and swatches share the same keys as the tracker. Long lists scroll within their tab.
C._areaPages = {}
local function buildHelps(page, st, file, ui)
    local reaches = ns.REACHES[file]
    local pet, ready = ns.PET_HEALS[file], ns.L.HELP_READY[file]
    if not (reaches or pet or ready or file == "SHAMAN") then return end
    section(page, st, textFor("HELPS_TITLE"))
    local function help(key, caption)
        ui[key] = st.put(checkbox(page, caption, "helps." .. key, CONTENT_W - 12), 34)
    end
    if file == "SHAMAN" then
        help("groupNames", textFor("HELP_GROUP_NAMES"))
        help("fireNova", textFor("HELP_FIRE_NOVA"))
        return
    end
    if file == "PALADIN" then help("auraRing", textFor("HELP_AURA_RING")) end
    if reaches then
        help("reach" .. file, function()
            if file == "PALADIN" then return L.HELP_REACH_AURA end
            local names = {}
            for _, r in ipairs(reaches) do
                local id = ns.Tracker.Knows(r.ids) or r.ids[1]
                names[#names + 1] = ns.Tracker.Info(id).name
            end
            return string.format(L.HELP_REACH, table.concat(names, ", "))
        end)
    end
    if pet then help("petFar", textFor("HELP_PET_FAR")) end
    if ready then help("ready", function() return L.HELP_READY[file] end) end
    local hint = label(page, "GameFontHighlightSmall", "muted", textFor("NOTICE_HINT"))
    hint:SetWidth(CONTENT_W - 12)
    st.put(hint, 32)
    local function caption() return ns.Notice.unlocked and L.ADVISOR_LOCK or L.NOTICE_MOVE end
    ui.move = st.put(button(page, caption, 200, function()
        ns.Notice.SetUnlocked(not ns.Notice.unlocked)
        for _, other in pairs(C._areaPages) do
            if other.move then other.move.caption:SetText(caption()) end
        end
    end), 38)
end

local function buildAreas(tab, file)
    local sf, page = scrollPage(tab)
    tab.scroll = sf
    local st, areas = stack(page), ns.Tracker.AreasFor(file)
    local ui = { swatches = {}, switches = {} }
    C._areaPages[file] = ui
    if areas then
        ui.master, ui.status = circleCard(page, st, "AREA_CIRCLE")
        local aimed = false
        for _, d in ipairs(areas) do if d.aimed then aimed = true end end
        local key = file == "HUNTER" and "TRAP_HINT" or aimed and "AIM_HINT" or "AREA_HINT"
        local hint = label(page, "GameFontHighlightSmall", "muted", textFor(key))
        hint:SetWidth(CONTENT_W - 12)
        st.put(hint, 42)
        for _, d in ipairs(areas) do
            local function spell()
                if file == "MISC" then return L.THROWN_ITEMS end
                local name = ns.Tracker.Info(d.ids[1]).name
                if d.radius == 0 then return name .. "  (" .. L.AREA_MARK .. ")" end
                return d.aimed and name .. "  (" .. L.AREA_AIMED .. ")" or name
            end
            local cb = checkbox(page, spell, "areas." .. d.key, CONTENT_W - 90)
            ui.switches[d.key] = st.put(cb, 0)
            local sw = swatch(page, function() return ns.db.areaColors[d.key] end,
                function(v) ns.db.areaColors[d.key] = v end,
                function() return string.format(L.ELEMENT_COLOR_OF, spell()) end, nil, 56, 26)
            ui.swatches[d.key] = { swatch = st.put(sw, 36, CONTENT_W - 70), name = cb.text }
        end
        buildAppearance(page, st, true)
    end
    buildHelps(page, st, file, ui)
    page:SetHeight(-st.y + 12)
end

-- Shaman (0.4.30): the circle switch, the circle colors with each element's name under it, and the
-- cleansing totems warning. Totem sizes are read from the spells (no sizes by hand any more).
-- beta14 (owner): the options that were behind the gear follow below, so the tab scrolls.
local buildShamanOptions
local function buildShaman(tab)
    local sf, page = scrollPage(tab)
    tab.scroll = sf
    local st = stack(page)
    C._master, C._status = circleCard(page, st, "SHAMAN_CIRCLE")

    st.put(label(page, "GameFontHighlight", "muted", textFor("CIRCLE_COLORS")), 24)
    C._elementSwatches = {}
    for i, e in ipairs(ns.ELEMENTS) do
        local x = (i - 1) * (CONTENT_W / 4)
        local sws = swatch(page,
            function() return ns.db.colors[e] end,
            function(v) ns.db.colors[e] = v end,
            function() return string.format(L.ELEMENT_COLOR_OF, L.ELEMENT[e]) end, nil, CONTENT_W / 4 - 12, 38)
        sws:SetPoint("TOPLEFT", page, "TOPLEFT", x, st.y)
        local name = label(page, "GameFontHighlightSmall", "text", function() return L.ELEMENT[e] end)
        name:SetPoint("TOP", sws, "BOTTOM", 0, -4)
        C._elementSwatches[e] = { swatch = sws, name = name }
    end
    st.gap(70)
    buildAppearance(page, st)
    C._areaPages.SHAMAN = {}
    buildHelps(page, st, "SHAMAN", C._areaPages.SHAMAN)

    section(page, st, textFor("ADVISOR_TITLE"))
    local hint = label(page, "GameFontHighlightSmall", "muted", textFor("ADVISOR_HINT"))
    hint:SetWidth(CONTENT_W - 8)
    hint:SetJustifyH("LEFT")
    st.put(hint, 66)
    C._advisorOn = st.put(checkbox(page, textFor("ADVISOR_ON"), "advisor.enabled", CONTENT_W / 2 - 8), 0)
    C._advisorSound = st.put(checkbox(page, textFor("ADVISOR_SOUND"), "advisor.sound", CONTENT_W / 2 - 8), 0, CONTENT_W / 2)
    st.gap(36)
    local move
    move = button(page, function()
        return ns.Advisor.unlocked and L.ADVISOR_LOCK or L.ADVISOR_MOVE
    end, 190, function()
        local on = not ns.Advisor.unlocked
        ns.Advisor.SetUnlocked(on)
        move.caption:SetText(on and L.ADVISOR_LOCK or L.ADVISOR_MOVE)
    end)
    st.put(move, 36)
    C._advisorMove = move
    buildShamanOptions(tab, page, st)
end

-- Lower part of the Shaman tab: experimental, drawing, radar, profile, recording.
-- tab.marks keeps where a section starts, for /aoe export and /aoe config radar.
buildShamanOptions = function(tab, child, st)
    local half = CONTENT_W / 2
    tab.marks = { extras = -st.y }
    section(child, st, textFor("SECTION_EXPERIMENTAL"))
    st.put(checkbox(child, textFor("OTHERS_TOTEMS"), "ground.others", CONTENT_W - 60), 0)
    st.put(swatch(child, function() return ns.db.ground.othersColor end,
        function(v) ns.db.ground.othersColor = v end, textFor("COLOR_OTHERS"), nil, 40, 26), 34, CONTENT_W - 52)
    st.put(checkbox(child, textFor("ENEMY_TOTEMS"), "ground.enemies", CONTENT_W - 60), 0)
    st.put(swatch(child, function() return ns.db.ground.enemiesColor end,
        function(v) ns.db.ground.enemiesColor = v end, textFor("COLOR_ENEMIES"), nil, 40, 26), 34, CONTENT_W - 52)

    section(child, st, textFor("SECTION_DRAWING"))
    st.put(checkbox(child, textFor("AUTO_PLATES"), "ground.autoPlates", CONTENT_W - 8), 30)
    st.put(label(child, "GameFontHighlightSmall", "muted", textFor("WINDOW_SCALE")), 20)
    C._windowScale = st.put(segmented(child, {
        { label = "75%", value = 0.75 }, { label = "85%", value = 0.85 },
        { label = "100%", value = 1.0 }, { label = "110%", value = 1.1 },
    }, {
        get = function() return (AoEKingDB and tonumber(AoEKingDB.windowScale)) or 1.0 end,
        set = function(v)
            if AoEKingDB then AoEKingDB.windowScale = v end
            if C._fitWindow then C._fitWindow() end
        end,
    }, CONTENT_W - 8), 42)

    tab.marks.radar = -st.y
    section(child, st, textFor("SECTION_RADAR"))
    local radarChecks = {
        { textFor("RADAR_ENABLED"), "enabled" }, { textFor("ONLY_WITH_TOTEM"), "onlyWithTotem" }, { textFor("LOCK_RADAR"), "locked" },
        { textFor("ROTATE"), "rotate" }, { textFor("SHOW_GROUP"), "group" }, { textFor("SHOW_LEGEND"), "legend" },
    }
    for i, c in ipairs(radarChecks) do
        local cb = checkbox(child, c[1], c[2], half - 8)
        cb:SetPoint("TOPLEFT", child, "TOPLEFT", ((i - 1) % 2) * half, st.y - math.floor((i - 1) / 2) * 30)
    end
    st.gap(96)
    local sliders = {
        { textFor("LEGEND_SIZE"), 0.6, 1.6, 0.1, "legendScale", times },
    }
    for i, s in ipairs(sliders) do
        local w = slider(child, s[1], s[2], s[3], s[4], s[5], s[6], half - 20)
        w:SetPoint("TOPLEFT", child, "TOPLEFT", ((i - 1) % 2) * half, st.y - math.floor((i - 1) / 2) * 48)
    end
    st.gap(48 * math.ceil(#sliders / 2) + 6)

    tab.marks.profile = -st.y
    section(child, st, textFor("SECTION_PROFILE"))
    local who = st.put(label(child, "GameFontHighlightSmall", "text", ""), 20)
    refreshers[#refreshers + 1] = function() who:SetText(string.format(L.PROFILE_OF, ns.profileKey or "?")) end
    st.put(label(child, "GameFontDisableSmall", "dim", textFor("EXPORT_HINT")), 20)
    local exp = st.put(textBox(child, CONTENT_W - 8, 76), 84)
    local bExp = st.put(button(child, textFor("EXPORT_GENERATE"), 160, function()
        exp.edit:SetText(ns.Profile.Export())
        exp.edit:HighlightText()
        exp.edit:SetFocus()
    end), 40)
    st.put(label(child, "GameFontDisableSmall", "dim", textFor("IMPORT_HINT")), 20)
    local imp = st.put(textBox(child, CONTENT_W - 8, 60), 68)
    local bImp = st.put(button(child, textFor("IMPORT"), 160, function()
        local ok, n = ns.Profile.Import(imp.edit:GetText())
        if ok then
            ns.ApplyAll()
            C.Refresh()
            ns.Notify(string.format(L.IMPORTED, n))
        else
            ns.Notify(L.IMPORT_INVALID)
        end
    end), 44)
    C._exportBtn, C._importBtn, C._exportBox, C._importBox = bExp, bImp, exp, imp

    section(child, st, textFor("SECTION_DIAGNOSTICS"))
    st.put(label(child, "GameFontDisableSmall", "dim", textFor("DIAG_HINT")), 20)
    C._copyDiagBtn = st.put(button(child, textFor("COPY_DIAG"), 200, function()
        C.OpenDiagnostic()
    end), 38)
    -- A saved preference from an older profile must never expose developer controls.
    if not ns.Dev then
        child:SetHeight(-st.y + 12)
        return
    end

    local devBox, devTop, devH
    local function updateDevTools()
        local on = ns.db and ns.db.ground and ns.db.ground.showDevTools and true or false
        if devBox then devBox:SetShown(on) end
        child:SetHeight(devTop + (on and devH or 0) + 12)
        if tab.scroll and tab.scroll.place then tab.scroll.place() end
    end
    C._showDevTools = st.put(checkbox(child, textFor("SHOW_DEV_TOOLS"), {
        get = function() return ns.db and ns.db.ground and ns.db.ground.showDevTools or false end,
        set = function(v)
            if ns.db and ns.db.ground then ns.db.ground.showDevTools = v end
            updateDevTools()
        end,
    }, CONTENT_W - 8), 32)
    devTop = -st.y
    devBox = CreateFrame("Frame", nil, child)
    devBox:SetPoint("TOPLEFT", child, "TOPLEFT", 0, st.y)
    devBox:SetWidth(CONTENT_W)
    local dst = stack(devBox)
    dst.put(label(devBox, "GameFontHighlightSmall", "muted", textFor("NAV_ANCHOR")), 20)
    C._navAnchor = dst.put(segmented(devBox, {
        { label = textFor("NAV_FIXED"), value = "fixed" },
        { label = textFor("NAV_FREE"), value = "free" },
        { label = textFor("NAV_OFF"), value = "off" },
    }, "ground.navAnchor", CONTENT_W - 8), 42)
    dst.put(checkbox(devBox, textFor("AUTO_RECORD"), "ground.autoRecord", CONTENT_W - 8), 34)
    dst.put(button(devBox, textFor("RECORD_NOW"), 160, function() ns.Commands.record("60") end), 40)
    devH = -dst.y
    devBox:SetHeight(devH)
    C._devBox = devBox
    refreshers[#refreshers + 1] = updateDevTools
    updateDevTools()
end

local function buildLanguageMenu(parent, x, y)
    local menu = CreateFrame("Frame", nil, parent)
    local toggle = button(parent, textFor("LANGUAGE"), SIDE - 32, function()
        menu:SetShown(not menu:IsShown())
    end)
    toggle:SetPoint("BOTTOMLEFT", x, y)
    toggle.caption:ClearAllPoints()
    toggle.caption:SetPoint("LEFT", 12, 0)
    toggle.caption:SetWidth(SIDE - 68)
    toggle.caption:SetJustifyH("LEFT")
    local arrow = toggle:CreateTexture(nil, "ARTWORK")
    arrow:SetSize(10, 10)
    arrow:SetPoint("RIGHT", -10, 0)
    arrow:SetTexture(MEDIA .. "arrow")
    paint(function() arrow:SetVertexColor(color("muted")) end)
    tooltip(toggle, textFor("LANGUAGE"))

    local function flagIcon(parent, index)
        local icon = parent:CreateTexture(nil, "ARTWORK")
        icon:SetSize(22, 14)
        icon:SetPoint("LEFT", 8 + (index - 1) * 25, 0)
        return icon
    end
    menu:SetSize(208, 10 + 30 * #ns.languages)
    menu:SetPoint("BOTTOMLEFT", toggle, "TOPLEFT", 0, 4)
    menu:SetFrameStrata("FULLSCREEN_DIALOG")
    menu:EnableMouse(true)
    rect(menu, "nav")
    border(menu, "edge")
    menu:Hide()
    local rows = {}

    for i, entry in ipairs(ns.languages) do
        local row = button(menu, entry.name, 198, function()
            menu:Hide()
            ns.SelectLanguage(entry.code)
        end)
        row:SetPoint("TOPLEFT", 5, -5 - (i - 1) * 30)
        row.caption:ClearAllPoints()
        row.caption:SetPoint("LEFT", 65, 0)
        row.caption:SetJustifyH("LEFT")
        row.caption:SetWidth(128)
        row.flags = {}
        for j, flag in ipairs(entry.flags) do
            local icon = flagIcon(row, j)
            icon:SetTexture(MEDIA .. "flag-" .. flag)
            row.flags[j] = icon
        end
        rows[entry.code] = row
        onLanguageChange(function()
            local selected = ns.LOCALES[ns.language] == ns.LOCALES[entry.code]
            row.frame:Set(selected and "accent" or "cardEdge")
        end)
    end
    return toggle, menu, rows
end

-- Account-wide, independent of character profiles and their reset/import.
-- The notice has its own language picker so the first login is readable.
-- Stops appearing on startup only when the player checks "Don't show again".
function C.FirstRun()
    if AoEKingDB.noticeAccepted or C._noticeDismissed or C._notice then return end
    if InCombatLockdown and InCombatLockdown() then
        C._noticePending = true
        return
    end
    C._noticePending = nil
    T = THEMES[ns.db.theme] or THEMES.forever
    local panel = CreateFrame("Frame", "AoEKingNotice", UIParent)
    panel:SetSize(564, 432)
    panel:SetScale(math.min(1, (UIParent:GetWidth() - 24) / 564, (UIParent:GetHeight() - 24) / 432))
    panel:SetPoint("CENTER")
    panel:SetFrameStrata("DIALOG")
    panel:EnableMouse(true)
    rect(panel, "win")
    border(panel, "accent")
    local function paragraph(font, role, caption, y)
        local line = label(panel, font, role, caption)
        line:SetWidth(508)
        line:SetPoint("TOPLEFT", 28, -y)
        line:SetJustifyH("LEFT")
        return line
    end
    paragraph("GameFontNormalLarge", "text", textFor("NAME"), 24)
    paragraph("GameFontHighlight", "accent", "© 2026 AoE King  ·  GiantCrab", 54)
    panel.rights = paragraph("GameFontHighlight", "text", textFor("NOTICE_RIGHTS"), 82)
    paragraph("GameFontHighlightSmall", "muted", textFor("NOTICE_TRADEMARK"), 146)
    local rule = hline(panel, "line")
    rule:SetPoint("TOPLEFT", 28, -203)
    rule:SetPoint("TOPRIGHT", -28, -203)
    paragraph("GameFontNormalLarge", "accent", textFor("NOTICE_WORLD"), 224)
    panel.limits = paragraph("GameFontHighlight", "text", textFor("NOTICE_LIMITS"), 256)

    local dontShow = CreateFrame("Button", nil, panel)
    dontShow:SetSize(508, 28)
    dontShow:SetPoint("BOTTOMLEFT", 28, 64)
    local boxF = CreateFrame("Frame", nil, dontShow)
    boxF:SetSize(16, 16)
    boxF:SetPoint("LEFT")
    rect(boxF, "card")
    local boxEdge = border(boxF, "cardEdge")
    local boxTick = boxF:CreateTexture(nil, "ARTWORK")
    boxTick:SetPoint("TOPLEFT", 3, -3)
    boxTick:SetPoint("BOTTOMRIGHT", -3, 3)
    dontShow.text = label(dontShow, "GameFontHighlight", "text", textFor("NOTICE_DONT_SHOW"))
    dontShow.text:SetPoint("LEFT", boxF, "RIGHT", 10, 0)
    dontShow.text:SetWidth(482)
    dontShow.checked = false
    local function updateDontShow()
        local on = dontShow.checked and true or false
        local r, g, b = color("accent")
        boxTick:SetColorTexture(r, g, b, 1)
        boxTick:SetShown(on)
        boxEdge:Set(on and "accent" or "cardEdge")
    end
    paint(updateDontShow)
    dontShow:SetScript("OnClick", function()
        dontShow.checked = not dontShow.checked
        updateDontShow()
    end)
    panel.dontShow = dontShow

    panel.language, panel.menu, panel.rows = buildLanguageMenu(panel, 28, 22)
    panel.accept = button(panel, "OK", 140, function()
        if panel.dontShow.checked then AoEKingDB.noticeAccepted = true end
        C._noticeDismissed = true
        panel.menu:Hide()
        panel:Hide()
        if not C._firstStepShown then
            C._firstStepShown = true
            local class = ns.Tracker.Class() or "SHAMAN"
            ns.Notify(string.format(L.FIRST_STEP, className(class)))
        end
    end, true)
    panel.accept:SetPoint("BOTTOMRIGHT", -28, 22)
    C._notice = panel
    panel:Show()
end

-- ===== Suggestions (beta6) =================================================
-- The game cannot send anything to the internet. The Welcome footer turns the player's idea
-- into one ready line (version, class, language) to paste in the comments of the addon page.
C.FEEDBACK_URL = "https://www.curseforge.com/wow/addons/aoe-king"
C.FEEDBACK_MAX = 300

local function lineBox(parent, width)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(width, 28)
    rect(f, "card")
    f.frame = border(f, "cardEdge")
    local e = CreateFrame("EditBox", nil, f)
    e:SetAutoFocus(false)
    e:SetFontObject(ChatFontNormal)
    e:SetPoint("TOPLEFT", 10, -2)
    e:SetPoint("BOTTOMRIGHT", -10, 2)
    e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    paint(function() if e.SetTextColor then e:SetTextColor(color("text")) end end)
    f.edit = e
    return f
end

-- a box that only shows text to copy: typing in it puts the text back, selected
local function copyOnly(e)
    e:SetScript("OnTextChanged", function(self, user)
        if user and self.fixed and self:GetText() ~= self.fixed then
            self:SetText(self.fixed)
            self:HighlightText()
        end
    end)
    e:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
    e:SetScript("OnMouseUp", function(self) self:HighlightText() end)
end

function C.FeedbackMessage(text)
    text = tostring(text or ""):gsub("[\r\n]+", " "):gsub("^%s+", ""):gsub("%s+$", "")
    if text == "" then return nil end
    local class
    if UnitClass then class = select(2, UnitClass("player")) end
    return string.format("[AoE King %s · %s · %s] %s", ns.version or "?", class or "?", ns.language or "enUS", text)
end

local function feedbackPopup()
    if C._feedbackPopup then return C._feedbackPopup end
    local p = CreateFrame("Frame", "AoEKingFeedback", window)
    p:SetSize(580, 318)
    p:SetPoint("CENTER", window, "CENTER", SIDE / 2, 0)
    p:SetFrameStrata("FULLSCREEN_DIALOG")
    p:EnableMouse(true)
    rect(p, "win")
    border(p, "accent")
    local title = label(p, "GameFontNormalLarge", "text", textFor("FEEDBACK_THANKS"))
    title:SetPoint("TOPLEFT", 24, -22)
    title:SetWidth(532)
    local how = label(p, "GameFontHighlight", "muted", textFor("FEEDBACK_HOW"))
    how:SetPoint("TOPLEFT", 24, -54)
    how:SetWidth(532)
    p.message = textBox(p, 532, 92)
    p.message:SetPoint("TOPLEFT", 24, -112)
    copyOnly(p.message.edit)
    local page = label(p, "GameFontDisableSmall", "dim", textFor("FEEDBACK_PAGE"))
    page:SetPoint("TOPLEFT", 24, -216)
    p.url = lineBox(p, 532)
    p.url:SetPoint("TOPLEFT", 24, -232)
    copyOnly(p.url.edit)
    p.close = button(p, textFor("CLOSE"), 140, function() p:Hide() end, true)
    p.close:SetPoint("BOTTOMRIGHT", -24, 18)
    if UISpecialFrames then tinsert(UISpecialFrames, "AoEKingFeedback") end
    C._feedbackPopup = p
    return p
end

function C.SendFeedback()
    local fb = C._feedback
    local msg = fb and C.FeedbackMessage(fb.edit:GetText())
    if not msg then
        if fb then fb.edit:SetFocus() end
        return
    end
    local p = feedbackPopup()
    p.message.edit.fixed = msg
    p.message.edit:SetText(msg)
    p.url.edit.fixed = C.FEEDBACK_URL
    p.url.edit:SetText(C.FEEDBACK_URL)
    p:Show()
    p.message.edit:SetFocus()
    p.message.edit:HighlightText()
    fb.edit:SetText("")
    AoEKingDB.feedbackDraft = nil
    fb.place()
    return msg
end

local function diagnosticPopup()
    if C._diagPopup then return C._diagPopup end
    T = THEMES[ns.db and ns.db.theme] or THEMES.forever
    local p = CreateFrame("Frame", "AoEKingDiagnostic", UIParent)
    p:SetSize(580, 366)
    p:SetFrameStrata("FULLSCREEN_DIALOG")
    p:EnableMouse(true)
    rect(p, "win")
    border(p, "accent")
    local title = label(p, "GameFontNormalLarge", "text", textFor("DIAG_TITLE"))
    title:SetPoint("TOPLEFT", 24, -22)
    title:SetWidth(532)
    local how = label(p, "GameFontHighlight", "muted", textFor("DIAG_HOW"))
    how:SetPoint("TOPLEFT", 24, -52)
    how:SetWidth(532)
    p.box = textBox(p, 532, 224)
    p.box:SetPoint("TOPLEFT", 24, -92)
    p.box.edit:SetFontObject(GameFontHighlightSmall)
    copyOnly(p.box.edit)
    p.close = button(p, textFor("CLOSE"), 140, function() p:Hide() end, true)
    p.close:SetPoint("BOTTOMRIGHT", -24, 18)
    if UISpecialFrames then tinsert(UISpecialFrames, "AoEKingDiagnostic") end
    C._diagPopup = p
    return p
end

function C.OpenDiagnostic()
    local p = diagnosticPopup()
    p:ClearAllPoints()
    if window and window:IsShown() then
        p:SetPoint("CENTER", window, "CENTER", SIDE / 2, 0)
    else
        p:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    end
    local report = ns.DiagnosticReport and ns.DiagnosticReport() or ""
    p.box.edit.fixed = report
    p.box.edit:SetText(report)
    p:Show()
    p.box.edit:SetFocus()
    p.box.edit:HighlightText()
    return report
end

local function buildFeedback()
    local f = CreateFrame("Frame", nil, window)
    f:SetPoint("BOTTOMLEFT", SIDE + 16, 12)
    f:SetPoint("BOTTOMRIGHT", -16, 12)
    f:SetHeight(28)
    local box = lineBox(f, CONTENT_W - 172)
    box:SetPoint("LEFT")
    local e = box.edit
    e:SetMaxLetters(C.FEEDBACK_MAX)
    local hint = label(box, "GameFontHighlightSmall", "dim", textFor("FEEDBACK_HINT"))
    hint:SetPoint("LEFT", 12, 0)
    hint:SetWidth(CONTENT_W - 196)
    function f.place() hint:SetShown((e:GetText() or "") == "") end
    e:SetScript("OnTextChanged", function(self)
        local text = self:GetText() or ""
        AoEKingDB.feedbackDraft = text ~= "" and text or nil
        f.place()
    end)
    e:SetScript("OnEnterPressed", function() C.SendFeedback() end)
    e:SetScript("OnEditFocusGained", function() box.frame:Set("accent") end)
    e:SetScript("OnEditFocusLost", function() box.frame:Set("cardEdge") end)
    -- a half-written idea survives closing the window and /reload
    if type(AoEKingDB.feedbackDraft) == "string" then e:SetText(AoEKingDB.feedbackDraft) end
    f.place()
    f.send = button(f, textFor("FEEDBACK_SEND"), 160, function() C.SendFeedback() end, true)
    f.send:SetPoint("RIGHT")
    tooltip(f.send, textFor("FEEDBACK_TIP"))
    f.box, f.edit, f.hint = box, e, hint
    return f
end

local function build()
    window = CreateFrame("Frame", "AoEKingConfig", UIParent)
    window:SetSize(W, H)
    local function fitWindow()
        local user = AoEKingDB and tonumber(AoEKingDB.windowScale) or 1
        if user < 0.75 then user = 0.75 elseif user > 1.1 then user = 1.1 end
        local maxScale = math.min(1.1, (UIParent:GetWidth() - 24) / W, (UIParent:GetHeight() - 24) / H)
        window:SetScale(math.min(user, maxScale))
    end
    C._fitWindow = fitWindow
    fitWindow()
    window:SetScript("OnShow", fitWindow)
    local wp = AoEKingDB and AoEKingDB.windowPos
    if type(wp) == "table" and type(wp.point) == "string" and type(wp.x) == "number" and type(wp.y) == "number" then
        window:SetPoint(wp.point, UIParent, type(wp.relPoint) == "string" and wp.relPoint or wp.point, wp.x, wp.y)
    else
        window:SetPoint("CENTER")
    end
    window:SetFrameStrata("DIALOG")
    window:SetMovable(true)
    window:EnableMouse(true)
    window:RegisterForDrag("LeftButton")
    window:SetScript("OnDragStart", window.StartMoving)
    window:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        if AoEKingDB and self.GetPoint then
            local point, _, relPoint, x, y = self:GetPoint(1)
            if type(point) == "string" then
                AoEKingDB.windowPos = {
                    point = point,
                    relPoint = type(relPoint) == "string" and relPoint or point,
                    x = type(x) == "number" and x or 0,
                    y = type(y) == "number" and y or 0,
                }
            end
        end
    end)
    window:SetClampedToScreen(true)
    tinsert(UISpecialFrames, "AoEKingConfig") -- ESC closes it
    -- closing the window ends "move the warning"
    window:HookScript("OnHide", function()
        C._languageMenu:Hide()
        if ns.Notice.unlocked then
            ns.Notice.SetUnlocked(false)
            for _, ui in pairs(C._areaPages) do if ui.move then ui.move.caption:SetText(L.NOTICE_MOVE) end end
        end
        if ns.Advisor and ns.Advisor.unlocked then
            ns.Advisor.SetUnlocked(false)
            if C._advisorMove then C._advisorMove.caption:SetText(L.ADVISOR_MOVE) end
        end
    end)
    rect(window, "win")
    border(window, "edge")

    -- thin stripe in the theme's metals (Forever and Caverns of Time only)
    local s1 = window:CreateTexture(nil, "ARTWORK")
    local s2 = window:CreateTexture(nil, "ARTWORK")
    s1:SetPoint("TOPLEFT", 1, -1)
    s1:SetPoint("TOPRIGHT", window, "TOP", 0, -1)
    s2:SetPoint("TOPLEFT", window, "TOP", 0, -1)
    s2:SetPoint("TOPRIGHT", -1, -1)
    s1:SetHeight(3)
    s2:SetHeight(3)
    paint(function(t)
        local st = t.stripe
        for _, tex in ipairs({ s1, s2 }) do tex:SetShown(st ~= nil) end
        if not st then return end
        local function grad(tex, a, b)
            tex:SetColorTexture(1, 1, 1, 1)
            if tex.SetGradient and CreateColor then
                tex:SetGradient("HORIZONTAL", CreateColor(a[1], a[2], a[3], 1), CreateColor(b[1], b[2], b[3], 1))
            else
                tex:SetColorTexture(b[1], b[2], b[3], 1)
            end
        end
        grad(s1, st[1], st[2])
        grad(s2, st[2], st[3])
    end)

    local side = buildSidebar()

    -- header
    window.title = label(window, "GameFontNormalLarge", "text", "")
    window.title:SetPoint("TOPLEFT", SIDE + 16, -20)
    local close = button(window, "X", 28, function() window:Hide() end)
    close:SetPoint("TOPRIGHT", -14, -14)
    C._languageButton, C._languageMenu, C._languageRows = buildLanguageMenu(side, 16, 42)
    local hl = hline(window, "line")
    hl:SetPoint("TOPLEFT", SIDE + 1, -54)
    hl:SetPoint("TOPRIGHT", -1, -54)

    local keys = { "welcome" }
    for _, file in ipairs(C.CLASS_OPEN) do keys[#keys + 1] = file:lower() end
    for _, key in ipairs(keys) do
        local p = CreateFrame("Frame", nil, window)
        p:SetPoint("TOPLEFT", SIDE + 16, -70)
        p:SetPoint("BOTTOMRIGHT", -16, 64)
        pages[key] = p
    end
    buildWelcome(pages.welcome)
    buildShaman(pages.shaman)
    for _, file in ipairs(C.CLASS_OPEN) do
        if file ~= "SHAMAN" then buildAreas(pages[file:lower()], file) end
    end

    -- footer
    local fl = hline(window, "line")
    fl:SetPoint("BOTTOMLEFT", SIDE + 1, 52)
    fl:SetPoint("BOTTOMRIGHT", -1, 52)
    if ns.Dev then
        local test = button(window, textFor("SHOW_TEST"), 198, function()
            local class = (C.currentTab or ""):upper()
            local ok = ns.Tracker.ToggleTest(L.CLASS[class] and class or nil)
            if not ok then ns.Notify(L.TEST_NO_POSITION) end
            ns.Radar.UpdateVisibility()
            if C._updateStatus then C._updateStatus() end
        end, true)
        test:SetPoint("BOTTOMLEFT", SIDE + 16, 12)
        C._testBtn = test
    end
    local restore, restoreUntil
    local function askAgain(on)
        restoreUntil = on and GetTime() + ns.RESTORE_WAIT or nil
        restore.caption:SetText(L[on and "RESTORE_CONFIRM" or "RESTORE_DEFAULTS"])
    end
    restore = button(window, textFor("RESTORE_DEFAULTS"), 198, function()
        local done = ns.AskRestore()
        askAgain(not done)
        if done then C.Refresh() end
    end)
    restore:SetPoint("BOTTOMRIGHT", -16, 12)
    C._restoreBtn, C._feedback = restore, buildFeedback()

    -- the status line follows the game while the window is open
    local acc = 0
    window:SetScript("OnUpdate", function(_, dt)
        acc = acc + dt
        if acc < 0.5 then return end
        acc = 0
        if restoreUntil and GetTime() > restoreUntil then askAgain(false) end
        if C._updateStatus then ns.Safe("config", C._updateStatus) end
    end)

    showTab("welcome")
end

-- ===== Public ==============================================================
function C.ApplyTheme(key)
    if not THEMES[key] then key = "forever" end
    if ns.db then ns.db.theme = key end
    T = THEMES[key]
    for _, fn in ipairs(painters) do fn(T) end
end

function C.Refresh()
    T = THEMES[ns.db and ns.db.theme] or THEMES.forever
    for _, fn in ipairs(painters) do fn(T) end
    for _, fn in ipairs(refreshers) do fn() end
    if C._fitWindow then C._fitWindow() end
end

-- older names of the tabs still open the right place
local TAB_ALIAS = { general = "welcome", ground = "shaman", colors = "shaman", extras = "shaman", radar = "shaman",
    profile = "shaman", totems = "shaman", settings = "shaman", gear = "shaman", advanced = "shaman" }
-- names that jump to a section further down the tab
local TAB_MARK = { extras = "extras", settings = "extras", gear = "extras", advanced = "extras", radar = "radar", profile = "profile" }

function C.Open(asked)
    if not window then build() end
    C.Refresh()
    window:Show()
    local tab = TAB_ALIAS[asked] or asked
    if tab and pages[tab] then showTab(tab) end
    local mark = TAB_MARK[asked] and pages[tab] and pages[tab].marks and pages[tab].marks[TAB_MARK[asked]]
    if mark then
        -- from the heights: the scroll range is still 0 right after the window is built
        local sf = pages[tab].scroll
        local range = math.max(0, (sf.child:GetHeight() or 0) - (sf:GetHeight() or 0))
        sf:SetVerticalScroll(math.min(range, mark))
        sf.place()
    end
end

function C.RefreshLanguage()
    for _, fn in ipairs(languageUpdates) do fn() end
    C.Refresh()
    if window then showTab(C.currentTab) end
end

function C.Toggle()
    if window and window:IsShown() then window:Hide() else C.Open() end
end

-- Game options menu (Esc > Options > AddOns): main switches and a shortcut to the window.
function C.RegisterInGame()
    if not (Settings and Settings.RegisterCanvasLayoutCategory) then return end
    local p = CreateFrame("Frame")
    p.name = L.NAME
    local t = label(p, "GameFontNormalLarge", "text", textFor("NAME"))
    t:SetPoint("TOPLEFT", 16, -16)
    local m1 = checkbox(p, textFor("GROUND_ENABLED"), "ground.enabled", 320)
    m1:SetPoint("TOPLEFT", 16, -50)
    local m2 = checkbox(p, textFor("RADAR_ENABLED"), "enabled", 320)
    m2:SetPoint("TOPLEFT", 16, -80)
    local hint = label(p, "GameFontHighlightSmall", "muted", textFor("OPTIONS_HINT"))
    hint:SetPoint("TOPLEFT", 16, -120)
    local b = button(p, textFor("OPEN_SETTINGS"), 200, function()
        if SettingsPanel and SettingsPanel.Close then pcall(SettingsPanel.Close, SettingsPanel) end
        C.Open()
    end, true)
    b:SetPoint("TOPLEFT", 16, -146)
    p:SetScript("OnShow", function() C.Refresh() end)
    local ok, category = pcall(Settings.RegisterCanvasLayoutCategory, p, L.NAME)
    if ok and category then
        pcall(Settings.RegisterAddOnCategory, category)
        C.category = category
    end
    C._options = p
end

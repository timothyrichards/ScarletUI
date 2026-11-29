-- Run from the addon root: lua tests/transmog-outfits.lua
-- The Transmog side tab on the character panel (Forever's mode tabs). A mouse
-- click on an outfit row's secure overlay must reach Blizzard's "outfit" secure
-- action once (the overlay takes "AnyUp" clicks, so with ActionButtonUseKeyDown
-- on, its default, the template ignored every click unless the button sets
-- useOnKeyDown false). Overlays come off when combat starts, the pane closes when
-- a Blizzard tab is selected, and nothing is written into Blizzard's frames.
-- The stubs refuse to anchor a protected frame to a chain that reaches a
-- texture or font string, as Forever does (v1.12.3's BugSack).
local function noop() end
local frames = {}
local Frame = {}
local outfitCalls = {}
local combat = false

-- SecureActionButton_OnClick and SECURE_ACTIONS.outfit, as far as the overlay uses them.
local function SecureClick(self, down)
    local useOnKeyDown = self.attributes.useOnKeyDown
    if useOnKeyDown == nil then useOnKeyDown = true end -- ActionButtonUseKeyDown's default
    if down ~= useOnKeyDown then return end
    if self.attributes.type == "outfit" then
        local action = self.attributes.action or "toggle"
        C_TransmogOutfitInfo.ChangeToOutfit(tonumber(self.attributes["outfit-index"]), action == "toggle")
    end
end

-- What a region's position hangs on: each anchor's target (the parent when a
-- point names none) and, for a scroll child, its ScrollFrame (SetScrollChild
-- and SetVerticalScroll are protected for that reason).
local function Anchors(f)
    local list = {}
    for _, point in ipairs(f.points or {}) do
        list[#list + 1] = type(point[2]) == "table" and point[2] or f.parent
    end
    list[#list + 1] = f.allPoints
    list[#list + 1] = f.scrollFrame
    return list
end

-- The client's rule, from the owner's BugSack on Forever (v1.12.3): "Action
-- [SetPoint] failed because[Cannot anchor protected frames to regions]:
-- attempted from: Button:SetAllPoints". The overlay's target was a Button, but
-- its anchors led, through the list's ScrollFrame, to a texture. Protection
-- spreads to everything a protected frame is anchored to, and a texture or
-- font string can't be protected, so no protected frame may hang on one.
local function CheckProtectedAnchor(target, seen)
    seen = seen or {}
    if not target or seen[target] then return end
    seen[target] = true
    if target.isRegion then error("Action[SetPoint] failed because[Cannot anchor protected frames to regions]", 0) end
    for _, anchor in ipairs(Anchors(target)) do CheckProtectedAnchor(anchor, seen) end
end

local function NewFrame(_, name, parent, template)
    local f = setmetatable({ scripts = {}, events = {}, shown = true, parent = parent }, Frame)
    frames[#frames + 1] = f
    if name then _G[name] = f end
    if template == "SecureActionButtonTemplate" then
        f.secure, f.attributes, f.clicks = true, {}, {}
        function f:SetAttribute(key, value) self.attributes[key] = value end
        function f:RegisterForClicks(...) self.clicks = { ... } end
    elseif template == "LargeSideTabButtonTemplate" then
        f.Icon, f.SelectedTexture = NewFrame(), NewFrame()
        function f:SetCustomOnMouseUpHandler(handler) self.customMouseUpHandler = handler end
    elseif template == "ScrollFrameTemplate" then
        f.ScrollBar = NewFrame()
        function f.ScrollBar:SetHideIfUnscrollable(hide) self.hideIfUnscrollable = hide end
    end
    return f
end

-- A mouse click: the client sends the press and the release the button registered for.
local function MouseClick(f)
    for _, down in ipairs({ true, false }) do
        for _, kind in ipairs(f.clicks) do
            if kind:match(down and "Down$" or "Up$") then
                SecureClick(f, down)
                if f.scripts.PostClick then f.scripts.PostClick(f) end
                break
            end
        end
    end
end

local function Visible(f)
    while f do
        if not f.shown then return false end
        f = f.parent
    end
    return true
end

Frame.__index = function(_, key)
    if key:match("^%l") or key == "Icon" or key == "SelectedTexture" then return nil end
    if key == "SetScript" then return function(self, script, handler) self.scripts[script] = handler end end
    if key == "HookScript" then return function(self, script, handler) self.scripts[script] = handler end end
    if key == "RegisterEvent" then return function(self, event) self.events[event] = true end end
    if key == "SetParent" then return function(self, p) self.parent = p end end
    if key == "Show" then return function(self)
        local was = self.shown
        self.shown = true
        if not was and self.scripts.OnShow then self.scripts.OnShow(self) end
    end end
    if key == "Hide" then return function(self) self.shown = false end end
    if key == "SetShown" then return function(self, shown) if shown then self:Show() else self:Hide() end end end
    if key == "IsShown" then return function(self) return self.shown end end
    if key == "SetPoint" then return function(self, ...)
        local target = select(2, ...)
        if self.secure then CheckProtectedAnchor(type(target) == "table" and target or self.parent) end
        self.points = self.points or {}
        self.points[#self.points + 1] = { ... }
    end end
    if key == "ClearAllPoints" then return function(self) self.points, self.allPoints = nil, nil end end
    if key == "SetScrollChild" then return function(self, child) child.scrollFrame = self end end
    if key == "SetAtlas" then return function(self, atlas, useSize)
        self.atlas = atlas
        if useSize then
            local info = C_Texture.GetAtlasInfo(atlas)
            self.width, self.height = info.width, info.height
        end
    end end
    if key == "GetHeight" then return function(self) return self.height end end
    if key == "SetSize" then return function(self, w, h) self.width, self.height = w, h end end
    if key == "SetText" then return function(self, text) self.text = text end end
    if key == "SetFontObject" then return function(self, font) self.font = font end end
    if key == "SetHeight" then return function(self, h) self.height = h end end
    if key == "SetWidth" then return function(self, w) self.width = w end end
    if key == "SetAllPoints" then return function(self, target)
        target = target or self.parent
        if self.secure then CheckProtectedAnchor(target) end
        self.points, self.allPoints = nil, target
    end end
    if key == "SetFrameStrata" then return function(self, strata) self.strata = strata end end
    if key == "SetFrameLevel" then return function(self, level) self.level = level end end
    if key == "GetFrameLevel" then return function(self) return self.level or 10 end end
    if key == "CreateFontString" or key == "CreateTexture" then return function(self, _, layer)
        local region = NewFrame(nil, nil, self)
        region.layer, region.isRegion = layer, true
        return region
    end end
    return noop
end
CreateFrame, SOUNDKIT, GameTooltip = NewFrame, {}, { SetOwner = noop, SetText = noop, AddLine = noop, Show = noop, Hide = noop }
PlaySound = noop
InCombatLockdown = function() return combat end

-- hooksecurefunc, as the client: a post-hook, written past any guard.
local hooks = {}
hooksecurefunc = function(target, method, hook)
    if type(target) == "string" then target, method, hook = _G, target, method end
    local original = target[method]
    rawset(target, method, function(...) original(...); hook(...) end)
    hooks[method] = true
end

-- Forever's CharacterFrame: six mode tabs and a right-hand pane. Any field
-- the addon writes into it, or into its tab list, would taint Blizzard's code.
local function Guard(t)
    return setmetatable(t, { __index = getmetatable(t) and Frame.__index,
        __newindex = function(_, k) error("wrote CharacterFrame field " .. tostring(k), 2) end })
end
local tabs = {}
for i = 1, 6 do tabs[i] = NewFrame(); tabs[i].SelectedTexture = NewFrame() end
tabs[1].SelectedTexture.shown = true
local characterFrame = NewFrame(nil, "CharacterFrame")
characterFrame.RightPaneHost, characterFrame.LeftPaneHost = NewFrame(), NewFrame()
-- The frame trim and Forever's pane divider, which Blizzard's panes sit under.
local function Art(atlas)
    local region = NewFrame()
    region.isRegion = true
    region.GetAtlas = function() return atlas end
    region.IsVisible = function() return true end
    return region
end
characterFrame.NineSlice = { BottomEdge = Art("_UI-Frame-Metal-EdgeBottom"), RightEdge = Art("!UI-Frame-Metal-EdgeRight") }
local divider, dividerFrame = Art("common-framedivider"), NewFrame()
dividerFrame.GetRegions = function() return divider end
characterFrame.RightPaneHost.GetChildren = function() return dividerFrame end
characterFrame.ModeTabs = Guard({ Tabs = Guard(tabs) })
characterFrame.SetSelectedModeTabByFrame = noop
characterFrame.UpdateTabLayout = noop
Guard(characterFrame)
-- Forever's ToggleCharacter(tab, true) from another page: shows the subframe,
-- then RefreshDisplay selects its mode tab.
local toggles = {}
PaperDollFrame = NewFrame()
ToggleCharacter = function(frameName, onlyShow)
    toggles[#toggles + 1] = { frameName, onlyShow }
    _G[frameName]:Show()
    characterFrame:SetSelectedModeTabByFrame(frameName)
end

local outfits = {
    { outfitID = 9, name = "Outfit 2", icon = 134400, situationCategories = {}, playerFacingOutfitIndex = 2 },
    { outfitID = 7, name = "Outfit 1", icon = 134400, situationCategories = {}, playerFacingOutfitIndex = 1 },
}
C_Texture = { GetAtlasInfo = function() return { width = 64, height = 40 } end } -- Forever's atlases
C_TransmogOutfitInfo = {
    GetOutfitsInfo = function() return outfits end,
    GetActiveOutfitID = function() return 7 end,
    ChangeToOutfit = function(index, allowRemove) outfitCalls[#outfitCalls + 1] = { index, allowRemove } end,
}

-- The stubbed rule itself: through a frame, and through a scroll child.
do
    local host = NewFrame()
    local art = host:CreateTexture()
    local scroll, child = NewFrame(nil, nil, host), NewFrame()
    scroll:SetPoint("TOPLEFT", art, "BOTTOMLEFT")
    scroll:SetScrollChild(child)
    local button = NewFrame(nil, nil, child, "SecureActionButtonTemplate")
    for _, anchor in ipairs({ function() button:SetAllPoints() end, function() button:SetPoint("TOP", scroll) end }) do
        local ok, err = pcall(anchor)
        assert(not ok and err:match("Cannot anchor protected frames to regions"), "stub let a protected frame hang on a texture")
    end
    scroll:ClearAllPoints()
    scroll:SetPoint("TOPLEFT", host, "TOPLEFT")
    button:SetAllPoints()
    assert(button.allPoints == child)
    button:Hide() -- out of the overlay counts below
end

-- No tab on clients without the outfit API.
ScarletUI = { retail = true }
local api = C_TransmogOutfitInfo
C_TransmogOutfitInfo = nil
dofile("Modules/Transmog.lua")
ScarletUI:SetupTransmogTab()
assert(ScarletUITransmogTab == nil)

C_TransmogOutfitInfo = api
dofile("Modules/Transmog.lua")
ScarletUI:SetupTransmogTab()
ScarletUI:SetupTransmogTab() -- Setup reruns after a reset
local tab, pane = ScarletUITransmogTab, ScarletUITransmogPane
assert(tab and tab.parent == characterFrame.ModeTabs and not pane.shown)
assert(hooks.ToggleCharacter and hooks.SetSelectedModeTabByFrame and hooks.UpdateTabLayout)

-- Showing the pane attaches the overlays; the client refuses any whose
-- anchors reach a texture (v1.12.2 and v1.12.3 anchored the list's ScrollFrame
-- to the inner frame's border and the inner frame to the stone header).
local ok, err = pcall(tab.customMouseUpHandler, tab, "LeftButton", true)
assert(ok, err)
assert(pane.shown and tab.SelectedTexture.shown and not tabs[1].SelectedTexture.shown)

local function Overlays()
    local list = {}
    for _, f in ipairs(frames) do if f.secure and Visible(f) then list[#list + 1] = f end end
    return list
end
assert(#Overlays() == 2, #Overlays() .. " secure overlays")
local overlay
for _, f in ipairs(Overlays()) do if f.attributes["outfit-index"] == 2 then overlay = f end end
assert(overlay and overlay.attributes.type == "outfit")

MouseClick(overlay)
assert(#outfitCalls == 1, #outfitCalls .. " outfit switches from one click")
assert(outfitCalls[1][1] == 2 and outfitCalls[1][2] == true)

-- Layout, as Forever's Equipment Manager pane. The pane takes the right pane's
-- area, inside the character frame, and redraws the frame's trim and the pane
-- divider over itself so it ends where Blizzard's panes do. Rows don't
-- overlap, the icon fits its row, the name sits just right of the icon, the
-- worn outfit has the green tick (no highlight), and both names share one font.
assert(pane.allPoints == characterFrame.RightPaneHost and pane.strata == "HIGH")
for _, source in ipairs({ characterFrame.NineSlice.BottomEdge, characterFrame.NineSlice.RightEdge, divider }) do
    local copy
    for _, f in ipairs(frames) do if f.allPoints == source then copy = f end end
    assert(copy and copy.layer == "OVERLAY" and copy.shown, "frame art not redrawn over the pane")
    assert(copy.parent.parent == pane and copy.parent:GetFrameLevel() > pane:GetFrameLevel())
end
local rows = {}
for _, f in ipairs(frames) do if f.outfit then rows[#rows + 1] = f end end
assert(#rows == 2)
local list = rows[1].parent
local step = rows[1].points[1][3] - rows[2].points[1][3]
assert(step >= rows[1].height, "outfit rows overlap")
for _, row in ipairs(rows) do
    local iconX = row.icon.points[1][2]
    assert(row.icon.height <= row.height, "icon taller than its row")
    local labelX = row.label.points[1][2]
    assert(labelX > iconX + row.icon.width and labelX - (iconX + row.icon.width) <= 16, "name not next to its icon")
    assert(row.check.shown == row.worn and row.selected == nil)
    -- Rows span the list, as Blizzard's ScrollBox stretches them, and the card
    -- runs to the row's right end, so the secure overlay covers the whole card.
    assert(row.points[2][1] == "RIGHT" and row.points[2][2] == nil, "row narrower than the list")
    local card
    for _, f in ipairs(frames) do if f.parent == row and f.points and f.points[1][2] == 42 then card = f end end
    assert(card and card.points[2][1] == "TOPRIGHT" and card.points[2][2] == nil, "card past the row's right end")
    if row.overlay then assert(row.overlay.allPoints == row, "overlay not covering the row") end
    -- The tick sits at the card's right end (x 185 of Blizzard's 194 card), and
    -- the name stops left of it.
    assert(row.check.points[1][1] == "RIGHT" and 42 + 152 + row.check.points[1][2] == 185)
    local labelRight = row.label.points[2]
    assert(labelRight[1] == "RIGHT" and labelRight[2] == row.check and labelRight[3] == "LEFT" and labelRight[4] < 0,
        "name runs under the tick")
end
assert(rows[1].worn ~= rows[2].worn and rows[1].label.font == rows[2].label.font)

-- The list and its scroll bar (always shown, as the Equipment Manager's) are
-- centred in the inner frame: equal margins from its sides to the rows' left
-- edge and to the bar's arrows (MinimalScrollBar: 8 wide, 17-wide arrows).
local scroll
for _, f in ipairs(frames) do if rawget(f, "ScrollBar") then scroll = f end end
local function Atlased(atlas, parent)
    for _, f in ipairs(frames) do if f.atlas == atlas and f.parent == parent then return f end end
end
-- The list and the inner frame sit on frames, by the offsets of the border and
-- header textures they line up with (the overlays hang on them).
local inset = scroll.points[1][2]
assert(not inset.isRegion and inset.parent == pane and scroll.parent == inset)
assert(scroll.points[1][1] == "TOPLEFT" and scroll.points[1][3] == "TOPLEFT")
assert(scroll.points[2][1] == "BOTTOMRIGHT" and scroll.points[2][2] == inset and scroll.points[2][3] == "BOTTOMRIGHT")
local header = Atlased("UI-Character-Info-Stat-StoneBG3", pane)
local top = inset.points[1]
assert(top[1] == "TOPLEFT" and top[2] == pane and top[3] == "TOPLEFT" and top[4] == 0 and top[5] == -header.height,
    "inner frame not under the stone header")
local border = Atlased("common-insideframe", inset)
assert(border.points[1][1] == "TOPLEFT" and border.points[2][1] == "BOTTOMRIGHT")
local borderLeft, borderTop = border.points[1][2], border.points[1][3]
local borderRight, borderBottom = border.points[2][2], border.points[2][3]
assert(borderTop - scroll.points[1][5] == 8, "list not 8 below the inner frame's top")
local bar = scroll.ScrollBar
assert(bar.hideIfUnscrollable == false, "scroll bar hidden, unlike the Equipment Manager's")
assert(bar.points[1][2] == scroll and bar.points[1][3] == "TOPRIGHT" and bar.points[1][4] > 0, "scroll bar over the rows")
local leftMargin = scroll.points[1][4] - borderLeft
local rightMargin = borderRight - scroll.points[2][4] - (bar.points[1][4] + 8 / 2 + 17 / 2)
assert(leftMargin > 0 and math.abs(leftMargin - rightMargin) < 0.01,
    "outfit list not centred: " .. leftMargin .. " left, " .. rightMargin .. " right")
-- Forever's inner frame (228 wide in its 233 pane) leaves the rows the card's
-- full 194; a narrower pane (Retail's inset) narrows the list and its rows.
assert(233 - borderLeft + borderRight == 228)
assert(math.abs(233 - scroll.points[1][4] + scroll.points[2][4] - (42 + 152)) < 0.01, "rows not the card's width on Forever")
scroll.scripts.OnSizeChanged(scroll, 160)
assert(list.width == 160, "list doesn't follow the pane's width")
-- The inner frame runs to the pane's bottom, as the Equipment Manager's does,
-- with the list ending above a footer strip.
assert(inset.points[2][1] == "BOTTOMRIGHT" and inset.points[2][2] == nil)
assert(scroll.points[2][5] - borderBottom > 0, "list runs into the footer")

-- The tab sits under the last Blizzard tab with their 2 gap, in their strata.
local anchor = tab.points[#tab.points]
assert(anchor[1] == "TOPLEFT" and anchor[2] == tabs[6] and anchor[3] == "BOTTOMLEFT" and anchor[4] == 0 and anchor[5] == -2)
assert(tab.strata == nil)

-- Combat: the overlays come off in PLAYER_REGEN_DISABLED, which the client
-- sends once, before the lockdown, and stay off until combat ends.
pane.scripts.OnEvent(pane, "PLAYER_REGEN_DISABLED")
assert(#Overlays() == 0 and overlay.parent == nil)
combat = true
pane:Hide(); pane:Show() -- reopened in combat
assert(#Overlays() == 0)
combat = false
pane.scripts.OnEvent(pane, "PLAYER_REGEN_ENABLED")
assert(#Overlays() == 2)

-- Selecting a Blizzard tab hands the area back.
characterFrame:SetSelectedModeTabByFrame("ReputationFrame")
assert(not pane.shown and not tab.SelectedTexture.shown)
-- From another page (Reputation), the tab brings the character page up with
-- the pane, through the call Blizzard's Character tab makes, in combat too.
for _, inCombat in ipairs({ false, true }) do
    combat = inCombat
    PaperDollFrame.shown = false
    local before = #toggles
    tab.customMouseUpHandler(tab, "LeftButton", true)
    assert(#toggles == before + 1 and toggles[#toggles][1] == "PaperDollFrame" and toggles[#toggles][2] == true)
    assert(PaperDollFrame.shown and pane.shown and tab.SelectedTexture.shown, "character page not opened with the pane")
    characterFrame:SetSelectedModeTabByFrame("ReputationFrame")
end
combat = false
-- Already on the character page: no second switch.
PaperDollFrame.shown = true
local before = #toggles
tab.customMouseUpHandler(tab, "LeftButton", true)
assert(#toggles == before and pane.shown)
characterFrame:SetSelectedModeTabByFrame("ReputationFrame")

-- The owner's v1.12.2 pane: two outfits, Outfit 1 worn, and only Outfit 1
-- listed under "No outfits yet", because Refresh stopped after row 1 (there,
-- in the secure overlay). Every outfit is listed and the empty text, hidden
-- until a refresh finds no outfits, stays hidden even when an overlay fails.
local first = #frames + 1
dofile("Modules/Transmog.lua")
ScarletUI:SetupTransmogTab()
local empty
for i = first, #frames do
    if frames[i].text and frames[i].text:match("^No outfits yet") then empty = frames[i] end
end
assert(empty and not empty.shown, "empty-state text shown before any refresh")
local create = CreateFrame
CreateFrame = function(kind, name, parent, template)
    if template == "SecureActionButtonTemplate" then error("overlay failed") end
    return create(kind, name, parent, template)
end
local ok = pcall(ScarletUITransmogTab.customMouseUpHandler, ScarletUITransmogTab, "LeftButton", true)
CreateFrame = create
assert(not ok, "the overlay error was swallowed")
local listed = {}
for i = first, #frames do
    if frames[i].outfit and frames[i].shown then listed[frames[i].label.text] = frames[i].worn end
end
assert(listed["Outfit 1"] == true and listed["Outfit 2"] == false, "an outfit is missing from the list")
assert(not empty.shown, "empty-state text shown over listed outfits")
-- With no outfits the rows go and the empty text shows.
local saved = outfits
outfits = {}
ScarletUITransmogPane.scripts.OnEvent(ScarletUITransmogPane, "TRANSMOG_OUTFITS_CHANGED")
assert(empty.shown)
for i = first, #frames do assert(not (frames[i].outfit and frames[i].shown)) end
outfits = saved

print("PASS: the Transmog character tab switches outfits through the secure action, drops its overlays in combat, opens the character page, lists every outfit, and writes nothing into CharacterFrame")

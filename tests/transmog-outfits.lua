-- Run from the addon root: lua tests/transmog-outfits.lua
-- The Transmog side tab on the character panel (Forever's mode tabs). A mouse
-- click on an outfit row's secure overlay must reach Blizzard's "outfit" secure
-- action once (the overlay takes "AnyUp" clicks, so with ActionButtonUseKeyDown
-- on, its default, the template ignored every click unless the button sets
-- useOnKeyDown false). Overlays come off when combat starts, the pane closes when
-- a Blizzard tab is selected, and nothing is written into Blizzard's frames.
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
        self.points = self.points or {}
        self.points[#self.points + 1] = { ... }
    end end
    if key == "SetSize" then return function(self, w, h) self.width, self.height = w, h end end
    if key == "SetFontObject" then return function(self, font) self.font = font end end
    if key == "SetHeight" then return function(self, h) self.height = h end end
    if key == "GetFrameLevel" then return function() return 10 end end
    if key == "CreateFontString" or key == "CreateTexture" then return function(self) return NewFrame(nil, nil, self) end end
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
characterFrame.ModeTabs = Guard({ Tabs = Guard(tabs) })
characterFrame.SetSelectedModeTabByFrame = noop
characterFrame.UpdateTabLayout = noop
Guard(characterFrame)
ToggleCharacter = noop

local outfits = {
    { outfitID = 9, name = "Outfit 2", icon = 134400, situationCategories = {}, playerFacingOutfitIndex = 2 },
    { outfitID = 7, name = "Outfit 1", icon = 134400, situationCategories = {}, playerFacingOutfitIndex = 1 },
}
C_TransmogOutfitInfo = {
    GetOutfitsInfo = function() return outfits end,
    GetActiveOutfitID = function() return 7 end,
    ChangeToOutfit = function(index, allowRemove) outfitCalls[#outfitCalls + 1] = { index, allowRemove } end,
}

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

tab.customMouseUpHandler(tab, "LeftButton", true)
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

-- Layout, as Forever's Equipment Manager rows: rows don't overlap, the icon
-- fits its row, the name sits just right of the icon, the worn outfit is the
-- selected row, both names share one font, and the scroll bar hides until needed.
local rows = {}
for _, f in ipairs(frames) do if f.outfit then rows[#rows + 1] = f end end
assert(#rows == 2)
local step = rows[1].points[1][3] - rows[2].points[1][3]
assert(step >= rows[1].height, "outfit rows overlap")
for _, row in ipairs(rows) do
    local iconX = row.icon.points[1][2]
    assert(row.icon.height <= row.height, "icon taller than its row")
    local labelX = row.label.points[1][2]
    assert(labelX > iconX + row.icon.width and labelX - (iconX + row.icon.width) <= 16, "name not next to its icon")
    assert(row.selected.shown == row.worn and row.check == nil)
end
assert(rows[1].worn ~= rows[2].worn and rows[1].label.font == rows[2].label.font)
for _, f in ipairs(frames) do
    if rawget(f, "ScrollBar") then assert(f.ScrollBar.hideIfUnscrollable, "scroll bar shown with nothing to scroll") end
end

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
print("PASS: the Transmog character tab switches outfits through the secure action, drops its overlays in combat, and writes nothing into CharacterFrame")

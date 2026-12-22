-- Run from the addon root: lua tests/settings-slider.lua
-- The /sui Items to Highlight slider, through the real settings window and
-- cheapest-item code, over a Forever-style combined backpack. WoW sliders report
-- values off their step (2.9999998); stored raw, the count highlighted one too few.
local function noop() end
local frames = {}
local Frame = {}
local function NewFrame(_, name, parent, template)
    local f = setmetatable({ scripts = {}, shown = true, parent = parent }, Frame)
    frames[#frames + 1] = f
    if name then _G[name] = f end
    if template == "MinimalSliderWithSteppersTemplate" then
        -- Blizzard's MinimalSliderWithSteppersMixin, as far as the window uses it.
        local callbacks, s = {}, NewFrame("Slider", nil, f)
        s.value, s.min, s.max = 0, 0, 1
        function s:GetValue() return self.value end
        function s:SetValue(v)
            v = math.max(self.min, math.min(self.max, v))
            if v ~= self.value then
                self.value = v
                if self.scripts.OnValueChanged then self.scripts.OnValueChanged(self, v) end
            end
        end
        function s:SetMinMaxValues(lo, hi) self.min, self.max = lo, hi; self:SetValue(self.value) end
        f.Slider, f.isSlider = s, true
        function f:RegisterCallback(_, callback, owner) callbacks[#callbacks + 1] = { callback, owner } end
        function f:Init(value, lo, hi)
            s:SetMinMaxValues(lo, hi)
            s:SetValue(value)
            s:SetScript("OnValueChanged", function(_, v)
                for _, c in ipairs(callbacks) do c[1](c[2], v) end
            end)
        end
    end
    return f
end
local FIELDS = { CloseButton = true, TitleText = true, Slider = true }
Frame.__index = function(self, key)
    if FIELDS[key] or key:match("^%l") then return nil end
    -- InsetFrameTemplate's fill.
    if key == "Bg" then
        rawset(self, "Bg", NewFrame("Region", nil, self))
        return self.Bg
    end
    if key == "SetScript" then return function(self, script, handler) self.scripts[script] = handler end end
    if key == "Show" then return function(self) self.shown = true end end
    if key == "Hide" then return function(self) self.shown = false; self.hides = (self.hides or 0) + 1 end end
    if key == "SetShown" then return function(self, shown) self.shown = shown end end
    if key == "IsShown" then return function(self) return self.shown end end
    if key == "GetStringHeight" or key == "GetFrameLevel" or key == "GetWidth" or key == "GetHeight"
        or key == "GetStringWidth" or key == "GetVerticalScroll" or key == "GetVerticalScrollRange" then
        return function() return 10 end
    end
    if key == "GetText" then return function() return "" end end
    if key == "CreateFontString" or key == "CreateTexture" then return function(self) return NewFrame("Region", nil, self) end end
    return noop
end
CreateFrame, UIParent, UISpecialFrames, SOUNDKIT = NewFrame, NewFrame(), {}, {}
PlaySound, hooksecurefunc, tinsert = noop, noop, table.insert
InCombatLockdown = function() return false end
MinimalSliderWithSteppersMixin = { Label = { Right = 2 }, Event = { OnValueChanged = "OnValueChanged" } }
LibStub = function() return { RegisterCallback = noop, NotifyChange = noop } end
local timers = {}
C_Timer = { After = function(_, callback) timers[#timers + 1] = callback end }
local function NextFrame()
    local due = timers
    timers = {}
    for _, callback in ipairs(due) do callback() end
end

-- Six sellable junk stacks in the backpack, worth 6, 5, 4, 3, 2, 1 copper.
local stacks = {}
for slot = 1, 6 do stacks[slot] = { itemID = slot, stackCount = 1 } end
C_Container = {
    GetContainerNumSlots = function(bag) return bag == 0 and #stacks or 0 end,
    GetContainerItemInfo = function(bag, slot) return bag == 0 and stacks[slot] or nil end,
    GetContainerItemQuestInfo = function() return { isQuestItem = false } end,
    GetContainerNumFreeSlots = function() return 0, 0 end,
}
C_Item = {
    GetItemInfo = function(id) return "Junk", nil, 0, 1, nil, "Junk", nil, nil, nil, nil, 7 - id, 15, 0 end,
    GetItemInfoInstant = noop,
}
BACKPACK_CONTAINER, NUM_BAG_SLOTS, NUM_CONTAINER_FRAMES = 0, 4, 0
GameTooltip = { HookScript = noop }
-- Forever's combined backpack holds every bag's buttons, last slot first.
local buttons = {}
for i = 1, #stacks do
    buttons[i] = { slot = #stacks - i + 1, HookScript = noop, GetWidth = function() return 37 end,
        GetHeight = function() return 37 end, CreateTexture = function(self) return NewFrame("Texture", nil, self) end,
        GetBagID = function() return 0 end, GetID = function(self) return self.slot end }
end
ContainerFrameCombinedBags = { IsShown = function() return true end, EnumerateValidItems = function() return ipairs(buttons) end }
local function Highlighted()
    local n = 0
    for _, button in ipairs(buttons) do
        if button.cheapestGlow and button.cheapestGlow.shown then n = n + 1 end
    end
    return n
end

ScarletUI = { db = { global = { highlightCheapestItem = true, cheapestItemCount = 1, cheapestItemExclusions = {},
    bagSortModule = {} }, defaults = { global = {} } } }
dofile("Modules/Helpers.lua") -- ScarletUI.Pause, ScarletUI:Spread
ScarletUI.InCombat = function() return false end
ScarletUI.IsBagSortSupported = function() return true end
ScarletUI.GetBagSort = function() return false end
SetItemButtonDesaturated = noop
ScarletUI.GearSets = noop -- ItemLevel.lua: the character has no gear sets
dofile("Modules/CheapestItem.lua")
dofile("Modules/Options.lua")
ScarletUI.Options = function(self) return { args = { bagModuleSettings = self:GetBagSettingsPage(self.db.global, {}, 4) } } end
dofile("Modules/SettingsFrame.lua")
ScarletUI:ToggleSettingsFrame(true)
ScarletUISettings.scripts.OnShow()
-- The slider is on the page's Highlights tab; a link to its group opens that tab.
ScarletUI:OpenSettingsPage("bagModuleSettings.highlightSettings")
ScarletUI:UpdateCheapestItem()
assert(Highlighted() == 1)

local widget
for _, f in ipairs(frames) do if f.isSlider then widget = f end end
local slider, row = widget.Slider, widget.parent
local hides = row.hides or 0
-- One drag: the client reports 3 as 2.9999998; each step's refresh runs a frame later.
for _, reported in ipairs({ 1.9999999, 2.9999998 }) do
    slider:SetValue(reported)
    NextFrame()
end
local count = ScarletUI.db.global.cheapestItemCount
assert(count == 3, "Slider stored " .. count)
assert(Highlighted() == 3, Highlighted() .. " items highlighted with 3 set")
assert(row.shown and (row.hides or 0) == hides, "A refresh hid the slider mid-drag")
-- The drag carries on to the far end.
slider:SetValue(10)
NextFrame()
assert(ScarletUI.db.global.cheapestItemCount == 10 and Highlighted() == 6)
-- A group inside a card (Excluded Items under Highlights) draws as a section
-- row, and the slider row above it is still reused.
ScarletUI.db.global.cheapestItemExclusions[99] = true
local before = #frames
ScarletUI:RefreshSettings()
NextFrame()
assert(#frames > before and row.shown and (row.hides or 0) == hides)
print("PASS: settings slider snaps to its step, keeps dragging, and sets the cheapest item count")

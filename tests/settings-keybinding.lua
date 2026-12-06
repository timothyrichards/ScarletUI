-- Run from the addon root: lua tests/settings-keybinding.lua
-- The /sui Fishing Key button, through the real settings window. The client
-- turns keyboard input on for any frame given an OnKeyDown script, so the
-- button took the first key pressed while the Fishing page was open (D to
-- turn, O for the social window) and saved it as the fishing key, unclicked.
local noop = function() end
local frames = {}
local Frame = {}
local function NewFrame(_, name, parent, template)
    local f = setmetatable({ scripts = {}, shown = true, parent = parent, children = {}, template = template }, Frame)
    frames[#frames + 1] = f
    if parent then parent.children[#parent.children + 1] = f end
    if name then _G[name] = f end
    return f
end
local function Visible(f)
    while f do
        if not f.shown then return false end
        f = f.parent
    end
    return true
end
-- OnHide reaches every descendant that was visible, as in the client.
local function FireHide(f)
    if f.scripts.OnHide then f.scripts.OnHide(f) end
    for _, child in ipairs(f.children) do
        if child.shown then FireHide(child) end
    end
end
local methods = {
    SetScript = function(self, script, handler)
        self.scripts[script] = handler
        -- The client's side effect: a key handler enables the keyboard.
        if script == "OnKeyDown" and handler then self.keyboard = true end
    end,
    EnableKeyboard = function(self, on) self.keyboard = on and true or false end,
    Show = function(self) self.shown = true end,
    Hide = function(self)
        local was = Visible(self)
        self.shown = false
        if was then FireHide(self) end
    end,
    SetShown = function(self, shown) if shown then self:Show() else self:Hide() end end,
    IsShown = function(self) return self.shown end,
    IsVisible = function(self) return Visible(self) end,
    SetText = function(self, text) self.text = text end,
    GetText = function(self) return self.text or "" end,
    GetStringHeight = function() return 10 end,
    GetStringWidth = function() return 10 end,
    GetVerticalScroll = function() return 0 end,
    GetVerticalScrollRange = function() return 0 end,
    GetHeight = function() return 10 end,
    GetFrameLevel = function() return 1 end,
    CreateFontString = function(self) return NewFrame("Region", nil, self) end,
    CreateTexture = function(self) return NewFrame("Region", nil, self) end,
}
local FIELDS = { CloseButton = true, TitleText = true }
Frame.__index = function(_, key)
    if FIELDS[key] or key:match("^%l") then return nil end
    return methods[key] or noop
end
CreateFrame, UIParent, UISpecialFrames, SOUNDKIT = NewFrame, NewFrame(), {}, {}
PlaySound, hooksecurefunc, tinsert = noop, noop, table.insert
InCombatLockdown = function() return false end
IsShiftKeyDown, IsControlKeyDown, IsAltKeyDown = noop, noop, noop
LibStub = function() return { RegisterCallback = noop, NotifyChange = noop } end
local timers = {}
C_Timer = { After = function(_, callback) timers[#timers + 1] = callback end }
local function NextFrame()
    local due = timers
    timers = {}
    for _, callback in ipairs(due) do callback() end
end
-- A key press goes to every visible frame with keyboard input on.
local function Press(key)
    for _, f in ipairs(frames) do
        if f.keyboard and Visible(f) and f.scripts.OnKeyDown then f.scripts.OnKeyDown(f, key) end
    end
    NextFrame()
end

ScarletUI = { db = { global = { fishingModule = { enabled = true, key = "SPACE", autoLure = true } } } }
ScarletUI.fishingFrame = {}
ScarletUI.InCombat = function() return false end
ScarletUI.UpdateFishing = noop
dofile("Modules/Options.lua")
ScarletUI.Options = function(self)
    return { args = { fishingSettings = self:GetFishingSettingsPage(self.db.global, 6) } }
end
dofile("Modules/SettingsFrame.lua")
local module = ScarletUI.db.global.fishingModule
local function Key() return module.key end

ScarletUI:ToggleSettingsFrame(true)
ScarletUISettings.scripts.OnShow()
local button
for _, f in ipairs(frames) do
    if f.template == "UIPanelButtonTemplate" and f.scripts.OnKeyDown then button = f end
end
assert(button and Visible(button), "No Fishing Key button on the Fishing page")
assert(button.text == "SPACE", "Button shows " .. tostring(button.text))

-- Playing with the page open: keys go to the game, not the setting.
Press("D")
Press("O")
assert(Key() == "SPACE", "An unclicked Fishing Key button saved " .. Key())
-- A refresh while idle leaves it idle.
ScarletUI:RefreshSettings()
NextFrame()
Press("W")
assert(Key() == "SPACE", "A refresh left the button taking keys: saved " .. Key())

-- Clicking it takes the next key, and only that one.
button.scripts.OnClick(button)
assert(button.text == "Press a key...")
Press("F")
assert(Key() == "F", "The clicked button saved " .. Key())
Press("O")
assert(Key() == "F", "The button kept taking keys after one: saved " .. Key())

-- Escape cancels.
button.scripts.OnClick(button)
Press("ESCAPE")
Press("D")
assert(Key() == "F", "Escape left the button listening: saved " .. Key())

-- Closing the window while it listens cancels, and stays cancelled on reopening.
button.scripts.OnClick(button)
ScarletUISettings:Hide()
Press("D")
ScarletUI:ToggleSettingsFrame(true)
ScarletUISettings.scripts.OnShow()
Press("O")
assert(Key() == "F", "Closing the window left the button listening: saved " .. Key())
assert(button.text == "F", "Button shows " .. tostring(button.text))
print("PASS: settings keybinding button only takes a key after a click")

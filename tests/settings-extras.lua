-- Run from the addon root: lua tests/settings-extras.lua
-- The /sui window's helpers around the settings: search results that say
-- where each setting lives and open it there, match counts in the page list,
-- one Reload Now bar in place of the reload popup (also mid-drag on a
-- slider), a dot on each setting changed from its default, a "Per character"
-- tag, and a Defaults button per page that asks first and resets only that
-- page. Defaults come from each setting's own getter run against a database of
-- AceDB defaults (faked here: the real one is covered by option-toggles.lua).
local mock = dofile("tests/mock.lua")
local function noop() end

UISpecialFrames, SOUNDKIT = {}, {}
PlaySound = noop
GameTooltip = mock.Frame("GameTooltip")
MinimalSliderWithSteppersMixin = { Label = { Right = 2 }, Event = { OnValueChanged = "OnValueChanged" } }
-- Blizzard's slider, as far as the window uses it: Init and a callback on change.
mock.templates.MinimalSliderWithSteppersTemplate = function(f)
    f.Slider = mock.Frame("Slider", nil, f)
    f.Slider.value = 0
    function f.Slider:GetValue() return self.value end
    function f:RegisterCallback(_, callback, owner) f.callback, f.owner = callback, owner end
    function f:Init(value) f.Slider.value = value end
    function f:Drag(value)
        f.Slider.value = value
        f.callback(f.owner, value)
    end
end
-- Buttons remember whether they are enabled.
mock.templates.UIPanelButtonTemplate = function(f)
    f.enabled = true
    function f:SetEnabled(on) self.enabled = on and true or false end
    function f:SetMotionScriptsWhileDisabled(on) self.motionWhileDisabled = on end
end
local scrollers = {}
mock.templates.ScrollFrameTemplate = function(f)
    f.offset = 0
    function f:SetVerticalScroll(offset) self.offset = offset end
    function f:GetVerticalScroll() return self.offset end
    function f:GetVerticalScrollRange() return 1000 end
    scrollers[#scrollers + 1] = f
end

local function Copy(t)
    local c = {}
    for k, v in pairs(t) do c[k] = type(v) == "table" and Copy(v) or v end
    return c
end
local AceDB = { New = function(_, _, defaults) return { global = Copy(defaults.global), char = Copy(defaults.char) } end }
LibStub = function(name)
    if name == "AceDB-3.0" then return AceDB end
    return { RegisterCallback = noop }
end
local popups = {}
StaticPopupDialogs = {}
StaticPopup_Show = function(which, text, _, data) popups[#popups + 1] = { which = which, text = text, data = data } end
ReloadUI = noop

ScarletUI = { defaults = {
    global = { bars = { share = true }, bags = { enabled = true, shareSorting = true, slotsPerRow = 10 }, chat = { fontSize = 14 },
        stats = { enabled = true } },
    char = { roles = {} },
} }
ScarletUI.db = { global = Copy(ScarletUI.defaults.global), char = Copy(ScarletUI.defaults.char), defaults = ScarletUI.defaults }
function ScarletUI:InCombat() return false end
function ScarletUI:IsSettingsPageEnabled() return true end
dofile("Modules/Helpers.lua")

local function Toggle(tbl, key, name, extra)
    local option = { type = "toggle", name = name, desc = name .. ".", get = function() return tbl[key] end,
        set = function(_, value) tbl[key] = value end }
    for k, v in pairs(extra or {}) do option[k] = v end
    return option
end
local function Group(name, order, args) return { type = "group", inline = true, name = name, order = order, args = args } end
-- Shaped as in Options.lua: each builder closes over the database it is given.
function ScarletUI:Options()
    local db = self.db.global
    return { args = {
        actionBarTogglesSettings = Group("Action Bars", 1, { share = Toggle(db.bars, "share", "Share Bars Across Characters") }),
        bagModuleSettings = { type = "group", name = "Bags", order = 2, args = {
            enabled = Toggle(db.bags, "enabled", "Custom Bag Frames", { order = 0 }),
            sortSettings = Group("Sorting", 1, { shareSorting = Toggle(db.bags, "shareSorting", "Share Sorting Across Characters") }),
            generalSettings = Group("Layout", 2, { slotsPerRow = { type = "range", name = "Slots Per Row", desc = "Reloads the UI.",
                min = 1, max = 20, step = 1, get = function() return db.bags.slotsPerRow end,
                set = function(_, value)
                    db.bags.slotsPerRow = value
                    ScarletUI:ShowReloadDialog()
                end } }),
        } },
        bankCacheSettings = Group("Characters", 3, { enabled = Toggle(db.bars, "viewer", "Character Viewer") }),
        chatModuleSettings = Group("Chat", 4, { fontSize = { type = "range", name = "Font Size", desc = "Default 14.",
            min = 8, max = 24, step = 1, get = function() return db.chat.fontSize end, set = function(_, v) db.chat.fontSize = v end } }),
        -- A per-character setting that looks the database up when it runs.
        statDisplaySettings = Group("Stat Display", 5, {
            enabled = Toggle(db.stats, "enabled", "Stat Display", { order = 0 }),
            tank = { type = "toggle", name = "Tank", desc = "Show tank stats, per character.", order = 1,
                arg = { perCharacter = true },
                get = function() return ScarletUI.db.char.roles.tank or false end,
                set = function(_, value) ScarletUI.db.char.roles.tank = value end },
        }),
    } }
end
dofile("Modules/SettingsFrame.lua")
ScarletUI:ToggleSettingsFrame(true)
local db = ScarletUI.db.global

local function Visible(text)
    for _, f in ipairs(mock.frames) do
        if f.kind == "FontString" and f.text == text and f:IsVisible() then return f end
    end
end
local function RowOf(name)
    local label = Visible(name)
    return label and label.parent
end
local function NavButton(id)
    for _, f in ipairs(mock.frames) do if f.id == id and f:IsVisible() then return f end end
end
local search
for _, f in ipairs(mock.frames) do if f.template == "SearchBoxTemplate" then search = f end end
local function Search(text)
    search.text = text
    search.scripts.OnTextChanged(search)
end
local function Title()
    for _, f in ipairs(mock.frames) do if f.defaults and f:IsVisible() then return f end end
end
local bar
for _, f in ipairs(mock.frames) do if f.button and f.text and f.height == 34 then bar = f end end
assert(bar, "The window has a reload bar")

-- 1. A search result says where it lives and opens it there.
Search("share")
local result = Visible("Bags & Bank > Sorting")
assert(result, "The block names the page and the tab")
local section = result.parent
assert(Visible("Items & Professions") and Visible("Action Bars") and Visible("On Screen"), "Page list headers in grey")
assert(section.open:IsVisible() and section.paths[1] == "bagModuleSettings.sortSettings.shareSorting")
-- Open is the window's small button, at the right end of each block header
-- only, and says where it goes; matching rows have none.
local function TipOf(control)
    GameTooltip.text = nil
    control.scripts.OnEnter(control)
    return GameTooltip.text
end
assert(section.open.template == "UIPanelButtonTemplate" and section.open.text == "Open", "A button, not a text link")
assert(TipOf(section.open) == "Open Bags & Bank > Sorting")
local at = section.open.points[#section.open.points]
assert(at[1] == "BOTTOMRIGHT" and at[2] < 0, "At the header's right end")
for _, f in ipairs(mock.frames) do
    assert(not (f.open and f.Base), "No Open on rows")
end
-- 2. The page list counts matches per page while searching.
assert(NavButton("bags").count.text == 1 and NavButton("bags").count.shown)
assert(NavButton("actionBarTogglesSettings").count.text == 1)
assert(not NavButton("chatModuleSettings").count.shown, "No count without matches")
section.open.scripts.OnClick(section.open)
assert(search.text == "", "Opening clears the search")
local row = RowOf("Share Sorting Across Characters")
assert(row and row.flash.shown, "The setting is lit on its page")
local tabs
for _, f in ipairs(mock.frames) do if f.tab == "Sorting" and f:IsVisible() then tabs = f end end
assert(tabs and tabs.active[1].shown, "On the tab that holds it")
mock.wait(0)
assert(scrollers[2].offset >= 0)
mock.wait(2)
assert(not RowOf("Share Sorting Across Characters").flash.shown, "The light goes")
assert(not NavButton("bags").count.shown, "No counts once the search clears")
-- A click on a matching row goes to that setting, not to its control.
Search("share")
local match = RowOf("Share Bars Across Characters")
local activated, Activate = 0, match.Activate
match.Activate = function() activated = activated + 1 end
assert(match.path == "actionBarTogglesSettings.share")
local said = false
for _, mark in ipairs(match.marks) do said = said or mark == "Click the name to open Action Bars at this setting." end
assert(said, "Its tooltip says a click opens it")
match.scripts.OnClick(match)
assert(activated == 0, "The click opens, it does not toggle")
assert(NavButton("actionBarTogglesSettings").selected.shown, "Its own page")
match = RowOf("Share Bars Across Characters")
assert(match.flash.shown, "Lit on its page")
for _, mark in ipairs(match.marks) do assert(not mark:find("^Click"), "No open hint on its page") end
match.Activate = function() activated = activated + 1 end
match.scripts.OnClick(match)
assert(activated == 1, "On its page a click on the row is the control's again")
match.Activate = Activate
mock.wait(2)
print("PASS: search results say where they live, open there, and the page list counts matches")

-- 3. A setting that needs a reload raises the bar, never the popup, even mid-drag.
assert(ScarletUI:OpenSettingsPage("bagModuleSettings.generalSettings"))
local slider
for _, f in ipairs(mock.frames) do if f.Drag and f:IsVisible() then slider = f end end
local sliderRow, hides = slider.parent, 0
sliderRow.scripts.OnHide = function() hides = hides + 1 end
slider:Drag(11)
slider:Drag(12)
mock.wait(0)
assert(db.bags.slotsPerRow == 12)
assert(#popups == 0, "No popup while the window is open")
assert(bar.shown and bar.text.text == "Slots Per Row applies after a reload.", tostring(bar.text.text))
assert(sliderRow.shown and hides == 0, "The drag goes on")
-- With the window closed, the popup still reminds.
ScarletUI:ToggleSettingsFrame(false)
ScarletUI:ShowReloadDialog()
assert(#popups == 1 and popups[1].which == "SCARLET_UI_RELOAD_DIALOG")
popups = {}
ScarletUI:ToggleSettingsFrame(true)
assert(bar.shown, "The bar is back with the window")
print("PASS: a change that needs a reload shows the Reload Now bar, not a popup")

-- 4. A dot on a setting changed from its default, gone when it is set back.
-- (Slots Per Row is 12 now, against 10.)
assert(RowOf("Slots Per Row").dot.shown)
assert(ScarletUI:OpenSettingsPage("chatModuleSettings"))
local font = RowOf("Font Size")
assert(not font.dot.shown, "At its default: no dot")
for _, f in ipairs(mock.frames) do if f.Drag and f:IsVisible() then slider = f end end
slider:Drag(16)
mock.wait(0)
assert(RowOf("Font Size").dot.shown, "Changed: a dot")
assert(RowOf("Font Size").dot.file == "Interface\\COMMON\\Indicator-Yellow", tostring(RowOf("Font Size").dot.file))
slider:Drag(14)
mock.wait(0)
assert(not RowOf("Font Size").dot.shown, "Back at its default: no dot")
print("PASS: a dot marks settings changed from their default")

-- 5. Per character settings say so; the rest don't. The dot also reads a
-- getter that looks the database up when it runs.
assert(ScarletUI:OpenSettingsPage("statDisplaySettings"))
assert(RowOf("Tank").tag.shown and not RowOf("Stat Display").tag.shown)
assert(not RowOf("Tank").dot.shown)
ScarletUI.db.char.roles.tank = true
ScarletUI:RefreshSettings()
mock.wait(0)
assert(RowOf("Tank").dot.shown)
ScarletUI.db.char.roles.tank = nil
print("PASS: per-character settings carry a tag")

-- 6. Defaults asks first and resets only its own page.
db.bars.share = false
slider:Drag(14) -- (no change)
assert(ScarletUI:OpenSettingsPage("chatModuleSettings"))
assert(not Title().defaults.enabled, "Nothing changed on Chat: Defaults is off")
assert(Title().defaults.motionWhileDisabled, "Its tooltip still shows while it is off")
db.chat.fontSize = 18
ScarletUI:RefreshSettings()
mock.wait(0)
local defaults = Title().defaults
assert(defaults.shown and defaults.enabled)
defaults.scripts.OnClick(defaults)
assert(#popups == 1 and popups[1].which == "SCARLET_SETTINGS_PAGE_DEFAULTS" and popups[1].text == "Chat")
assert(db.chat.fontSize == 18, "Nothing resets before the answer")
StaticPopupDialogs.SCARLET_SETTINGS_PAGE_DEFAULTS.OnAccept(nil, popups[1].data)
assert(db.chat.fontSize == 14, "Chat is back at its default")
assert(db.bars.share == false and db.bags.slotsPerRow == 12, "Other pages are left alone")
-- A page with tabs resets every tab, and says so.
popups = {}
db.bags.shareSorting = false
assert(ScarletUI:OpenSettingsPage("bagModuleSettings.generalSettings"))
Title().defaults.scripts.OnClick(Title().defaults)
assert(popups[1].text == "Bags & Bank (all its tabs)")
StaticPopupDialogs.SCARLET_SETTINGS_PAGE_DEFAULTS.OnAccept(nil, popups[1].data)
assert(db.bags.slotsPerRow == 10 and db.bags.shareSorting == true and db.bars.share == false)
mock.wait(0)
assert(not Title().defaults.enabled)
print("PASS: each page's Defaults asks, then resets only that page")

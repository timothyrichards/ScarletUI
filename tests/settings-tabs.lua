-- Run from the addon root: lua tests/settings-tabs.lua
-- The /sui window's section tabs: a page's titled cards become a tab row under
-- its title, the rows ahead of them (the page's switch) show on every tab, a
-- search still reaches every tab, and each page remembers its tab. Pages merged
-- in NAV (Interface with Stat Display, Items, Gameplay) show a tab per former
-- page, each with its own switch. Also the page list, which scrolls inside its
-- panel once it outgrows the window.
local mock = dofile("tests/mock.lua")

-- A scroll frame 300 px tall: its range follows its child's height, as the
-- client's. Its bar is shown on load, as the template's. Settle(f) fires
-- OnScrollRangeChanged as the client does: only when the range has changed.
local scrollers = {}
mock.templates.ScrollFrameTemplate = function(f)
    f.height, f.offset, f.range = 300, 0, 0
    f.ScrollBar = mock.Frame("Slider", nil, f)
    function f:GetVerticalScroll() return self.offset end
    function f:SetVerticalScroll(offset) self.offset = offset end
    function f:GetVerticalScrollRange() return math.max(0, (self.scrollChild.height or 0) - self.height) end
    function f:EnableMouseWheel(on) self.wheel = on end
    scrollers[#scrollers + 1] = f
end
-- The x offset of a frame's latest BOTTOMRIGHT anchor.
local function Right(f)
    local x
    for _, point in ipairs(f.points) do
        if point[1] == "BOTTOMRIGHT" then x = point[2] end
    end
    return x
end
local function Settle(f)
    local range = f:GetVerticalScrollRange()
    if range ~= f.range then
        f.range = range
        f.scripts.OnScrollRangeChanged(f, 0, range)
    end
end
UISpecialFrames, SOUNDKIT = {}, {}
PlaySound = function() end
GameTooltip = mock.Frame("GameTooltip")
LibStub = function() return { RegisterCallback = function() end } end
MinimalSliderWithSteppersMixin = { Label = {}, Event = {} }

local db = {}
local function Toggle(key, name)
    return { type = "toggle", name = name, desc = name .. ".", order = #key,
        get = function() return db[key] end, set = function(_, value) db[key] = value end }
end
local function Group(name, order, args) return { type = "group", inline = true, name = name, order = order, args = args } end
-- Interface as in Options.lua: a card per part of the screen, one with a section of its own.
local options = { args = {
    generalSettings = { type = "group", name = "General", args = {
        interface = Group("Interface", 1, {
            experience = Group("Experience Bar", 0, { xp = Toggle("xp", "XP per Hour") }),
            mapAndTooltips = Group("Map and Tooltips", 1, { zone = Toggle("zone", "Zone Levels on World Map") }),
            combat = Group("Mana Bar and Swing Timer", 2, {
                five = Toggle("five", "Five Second Rule"),
                swingHeader = { type = "header", name = "Swing Timer", order = 3 },
                swing = Toggle("swing", "Main Hand Only While Swinging"),
            }),
        }),
        itemLevel = Group("Item Level", 2, { character = Toggle("character", "Character Window") }),
    } },
    statDisplaySettings = { type = "group", name = "Stat Display", desc = "Panels listing your combat stats.", args = {
        enabled = Toggle("statDisplay", "Stat Display"),
        layout = Toggle("layout", "Layout"),
    } },
    -- Bags keeps its two cards as title bars inside its tab on Items.
    bagModuleSettings = { type = "group", name = "Bags", desc = "Bag sorting and highlights.", args = {
        sortSettings = Group("Sorting", 1, { sort = Toggle("sort", "Sort Bags") }),
        highlightSettings = Group("Highlights", 2, { cheapest = Toggle("cheapest", "Highlight Cheapest Item") }),
    } },
    bankCacheSettings = Group("Characters", 4, { enabled = Toggle("bank", "Remember Characters") }),
    -- The only Gameplay page this client has.
    fishingSettings = Group("Fishing", 6, { enabled = Toggle("fishing", "Enable Fishing") }),
    -- One titled card: no tabs.
    chatModuleSettings = Group("Chat", 2, {
        enabled = Toggle("enabled", "Enable Chat"),
        tabs = Group("Chat Tabs", 9, { sticky = Toggle("sticky", "Sticky Channels") }),
    }),
} }
-- Sections with long names, too many for one row.
local wide = {}
for i = 1, 8 do wide["s" .. i] = Group(("Section %d With Quite A Long Name"):format(i), i, { ["w" .. i] = Toggle("w" .. i, "Wide " .. i) }) end
options.args.wideSettings = Group("Wide", 50, wide)
-- Enough pages to outgrow the page list, hidden until test 9: until then the
-- list fits.
local extras = {}
for i = 1, 20 do
    extras[i] = Group(("Extra %02d"):format(i), 100 + i, { ["e" .. i] = Toggle("e" .. i, "Extra") })
    extras[i].hidden = true
    options.args[("extra%02dSettings"):format(i)] = extras[i]
end

ScarletUI = { db = { global = {} } }
function ScarletUI:Options() return options end
function ScarletUI:InCombat() return false end
dofile("Modules/SettingsFrame.lua")
ScarletUI:ToggleSettingsFrame(true)
local navScroll, pageScroll = scrollers[1], scrollers[2]

-- 0. A page list that fits from the start never changes its scroll range, so
-- the client never fires OnScrollRangeChanged: no bar, no wheel all the same.
Settle(navScroll)
assert(navScroll.scrollChild.height <= navScroll.height, "The list fits")
assert(not navScroll.ScrollBar.shown, "No page list bar while the list fits")
assert(not navScroll.wheel, "No wheel on the page list while it fits")
local right = Right(navScroll)
assert(right == 0, "The list keeps its full width")
print("PASS: no page list scroll bar while the list fits")

local function Shown(text)
    local n = 0
    for _, f in ipairs(mock.frames) do
        if f.kind == "FontString" and f.text == text and f:IsVisible() then n = n + 1 end
    end
    return n
end
-- The visible tabs, in order, and the selected one.
local function Tabs()
    local names, selected = {}, nil
    for _, f in ipairs(mock.frames) do
        if f.tab and f:IsVisible() then
            names[#names + 1] = f.tab
            if f.selected.shown then selected = f.tab end
        end
    end
    return table.concat(names, ", "), selected, names
end
local function TabButton(name)
    for _, f in ipairs(mock.frames) do if f.tab == name and f:IsVisible() then return f end end
end
local function NavButton(id)
    for _, f in ipairs(mock.frames) do if f.id == id and f:IsVisible() then return f end end
end
local search
for _, f in ipairs(mock.frames) do if f.template == "SearchBoxTemplate" then search = f end end
search.text = "" -- an EditBox's text is never nil
local function Search(text)
    search:SetText(text)
    search.scripts.OnTextChanged(search)
end

-- 1. Interface: a tab per card, the first selected, its rows and the switch
-- shown; Stat Display, merged in, is the last tab.
local names, selected = Tabs()
assert(names == "Experience Bar, Map and Tooltips, Mana Bar and Swing Timer, Stat Display", names)
assert(not NavButton("statDisplaySettings"), "Stat Display left the page list")
assert(selected == "Experience Bar")
assert(Shown("Interface") == 2 and Shown("Enable Interface") == 1, "Title (and nav row), switch")
assert(Shown("XP per Hour") == 1 and Shown("Zone Levels on World Map") == 0 and Shown("Five Second Rule") == 0)
assert(Shown("Experience Bar") == 1, "The tab names the card; its title bar goes")
print("PASS: a page's cards become tabs under its title; the switch shows above them")

-- 2. Another tab: its rows, its own section, the switch again; scrolled to the top.
pageScroll.offset = 120
TabButton("Mana Bar and Swing Timer").scripts.OnClick(TabButton("Mana Bar and Swing Timer"))
names, selected = Tabs()
assert(selected == "Mana Bar and Swing Timer")
assert(Shown("Five Second Rule") == 1 and Shown("Main Hand Only While Swinging") == 1 and Shown("Swing Timer") == 1)
assert(Shown("XP per Hour") == 0 and Shown("Enable Interface") == 1)
assert(pageScroll.offset == 0, "A new tab starts at the top")
print("PASS: clicking a tab shows only its settings, with the page's switch, from the top")

-- 3. One titled card: drawn as before, with its title bar and no tab row.
local chat = NavButton("chatModuleSettings")
chat.scripts.OnClick(chat)
assert(Tabs() == "")
assert(Shown("Chat Tabs") == 1 and Shown("Enable Chat") == 1 and Shown("Sticky Channels") == 1)
print("PASS: a page with one section is unchanged")

-- 4. Each page keeps its tab for the session.
local interface = NavButton("generalSettings.interface")
interface.scripts.OnClick(interface)
names, selected = Tabs()
assert(selected == "Mana Bar and Swing Timer", tostring(selected))
assert(ScarletUI.db.global.settingsTabs == nil, "Nothing saved")
print("PASS: a page reopens on the tab last chosen")

-- 5. A search reaches settings on other tabs, listed untabbed; clearing it
-- returns to the tab.
Search("zone")
assert(Tabs() == "", "Search results are untabbed")
assert(Shown("Zone Levels on World Map") == 1 and Shown("Map and Tooltips") == 1)
Search("")
names, selected = Tabs()
assert(selected == "Mana Bar and Swing Timer" and Shown("Zone Levels on World Map") == 0)
print("PASS: a search finds settings on every tab")

-- 6. A link to a group shown as a tab opens that tab; a link to the page, its first.
assert(ScarletUI:OpenSettingsPage("generalSettings.interface.mapAndTooltips"))
names, selected = Tabs()
assert(selected == "Map and Tooltips" and Shown("Zone Levels on World Map") == 1)
assert(ScarletUI:OpenSettingsPage("generalSettings.interface"))
names, selected = Tabs()
assert(selected == "Experience Bar")
print("PASS: links land on the tab that shows them")

-- 7. Tabs too wide for one row wrap to the next, never past the row's end
-- nor over each other.
assert(ScarletUI:OpenSettingsPage("wideSettings"))
local _, _, list = Tabs()
assert(#list == 8)
local rows, right = {}, {}
for _, name in ipairs(list) do
    local button = TabButton(name)
    local _, x, y = unpack(button.points[1])
    assert(x + button.width <= 580, name .. " runs past the row")
    assert(x >= (right[y] or 0), name .. " overlaps the tab before it")
    right[y] = x + button.width
    rows[y] = true
end
local count = 0
for _ in pairs(rows) do count = count + 1 end
assert(count > 1, "The tabs wrap")
print("PASS: tabs that don't fit wrap to another row")

-- 8. Merged pages: Stat Display's tab has its description and its own switch,
-- not Interface's; only tabs with a switch of their own get a dot.
assert(ScarletUI:OpenSettingsPage("statDisplaySettings"))
names, selected = Tabs()
assert(selected == "Stat Display" and Shown("Enable Interface") == 0)
assert(Shown("Panels listing your combat stats.") == 1 and Shown("Layout") == 1)
-- Full paths: a single backslash ("\C") is dropped by Lua, leaving a missing texture.
local GREEN, GRAY = "Interface\\COMMON\\Indicator-Green", "Interface\\COMMON\\Indicator-Gray"
local statTab = TabButton("Stat Display")
assert(statTab.status.shown and statTab.status.file == GRAY, "Its dot: off")
assert(not TabButton("Experience Bar").status.shown, "Interface's sections share the page's switch: no dot")
assert(ScarletUI:SettingsLinkName("statDisplaySettings") == "Stat Display")
-- Items: one page in the list, a tab per former page in NAV's order (no
-- Auction Prices on this client), each with its switch and its own cards.
assert(NavButton("items") and not NavButton("bagModuleSettings") and not NavButton("bankCacheSettings"))
assert(ScarletUI:OpenSettingsPage("bagModuleSettings.highlightSettings"))
names, selected = Tabs()
assert(names == "Item Level, Bags, Characters" and selected == "Bags", names)
assert(Shown("Enable Bags") == 1 and Shown("Sorting") == 1 and Shown("Highlights") == 1 and Shown("Enable Item Level") == 0)
assert(ScarletUI:SettingsLinkName("bagModuleSettings") == "Bags", "A link names the tab it opens")
TabButton("Characters").scripts.OnClick(TabButton("Characters"))
assert(Shown("Remember Characters") == 1 and Shown("Enable Bags") == 0)
-- The list's dot is lit while any tab's feature is on.
local function Dot(id) return NavButton(id).status.file end
assert(Dot("items") == GREEN, "Item Level and Bags are on")
ScarletUI.db.global.settingsMasters = { ["generalSettings.itemLevel"] = {}, bagModuleSettings = {} }
TabButton("Characters").scripts.OnClick(TabButton("Characters"))
assert(Dot("items") == GRAY, "All three off")
db.bank = true
TabButton("Characters").scripts.OnClick(TabButton("Characters"))
assert(Dot("items") == GREEN and TabButton("Characters").status.file == GREEN)
ScarletUI.db.global.settingsMasters = nil
-- A search reaches merged tabs too.
Search("cheapest")
assert(Tabs() == "" and Shown("Highlight Cheapest Item") == 1)
Search("")
-- Gameplay with one page left is that page, untabbed; with none, it's gone.
assert(NavButton("gameplay") and NavButton("gameplay").label.text == "Fishing")
assert(ScarletUI:OpenSettingsPage("fishingSettings"))
assert(Tabs() == "" and Shown("Enable Fishing") == 1)
options.args.fishingSettings.hidden = true
assert(ScarletUI:OpenSettingsPage("bagModuleSettings"))
assert(not NavButton("gameplay") and Shown("GAMEPLAY") == 0)
print("PASS: merged pages show a tab per former page, each with its own switch")

-- 9. The page list scrolls inside its panel: its bar shows once it outgrows
-- it, beside the rows rather than on them, and a page opened from elsewhere
-- scrolls into view. The settings pane's bar hides while a page fits.
for _, extra in ipairs(extras) do extra.hidden = nil end
ScarletUI:RefreshSettings()
mock.wait(0)
Settle(navScroll)
assert(navScroll.scrollChild.height > navScroll.height and navScroll.ScrollBar.shown and navScroll.wheel)
right = Right(navScroll)
assert(right == -24 and navScroll.scrollChild.width == 180 - 24, "The bar takes room beside the rows")
for _, f in ipairs(mock.frames) do
    if f.id and f.id:find("^extra") then assert(f.parent == navScroll.scrollChild, "Rows live in the scrolled list") end
end
assert(ScarletUI:OpenSettingsPage("extra20Settings"))
mock.wait(0)
local _, _, y = unpack(NavButton("extra20Settings").points[1])
assert(-y >= navScroll.offset and -y + 24 <= navScroll.offset + navScroll.height,
    ("The row at %d is out of view at %d"):format(-y, navScroll.offset))
assert(ScarletUI:OpenSettingsPage("generalSettings.interface"))
mock.wait(0)
assert(navScroll.offset == 0, "Back to the top for the first page")
Settle(pageScroll)
assert(pageScroll.scrollChild.height <= pageScroll.height, "The page fits")
assert(not pageScroll.ScrollBar.shown and not pageScroll.wheel, "No bar while the page fits")
print("PASS: the page list scrolls, keeping the selected page in view")

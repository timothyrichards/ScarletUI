-- Run from the addon root: lua tests/settings-tabs.lua
-- The /sui window's pages and tabs. A page marked `split` in NAV (Nameplates)
-- shows its titled cards as a tab row under its title, the rows ahead of them
-- (its switch) once above the tab row and never inside a tab; other pages
-- stack their cards. Pages merged in NAV (Combat, Bags & Bank) show a tab per
-- part, each with its own switch inside its tab. A search still reaches every
-- tab, and each page remembers its tab. The tabs are Blizzard's top tabs
-- standing on a panel framed with the inset border of the window's own panes,
-- the selected tab's settings inside it; no flat rule. Settings that depend on
-- a switch sit indented under it on a guide line. Page names grey out while
-- every feature on them is off. Also the page list, which scrolls inside its
-- panel once it outgrows the window.
local mock = dofile("tests/mock.lua")

-- A scroll frame 460 px tall, as the window's page list: its range follows its child's height, as the
-- client's. Its bar is shown on load, as the template's. Settle(f) fires
-- OnScrollRangeChanged as the client does: only when the range has changed.
local scrollers = {}
mock.templates.ScrollFrameTemplate = function(f)
    f.height, f.offset, f.range = 460, 0, 0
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
-- The tab atlases, at their sizes on every client, and the inset border's, at
-- Forever's; the window's other atlases are missing, as on a client without them.
local ATLASES = { ["uiframe-tab-left"] = { 35, 36 }, ["_uiframe-tab-center"] = { 1, 36 }, ["uiframe-tab-right"] = { 37, 36 },
    ["uiframe-activetab-left"] = { 35, 42 }, ["_uiframe-activetab-center"] = { 1, 42 }, ["uiframe-activetab-right"] = { 37, 42 },
    ["UI-Frame-InnerTopLeft"] = { 6, 6 }, ["UI-Frame-InnerTopRight"] = { 6, 6 }, ["UI-Frame-InnerBotLeftCorner"] = { 6, 6 },
    ["UI-Frame-InnerBotRight"] = { 6, 6 }, ["_UI-Frame-InnerTopTile"] = { 256, 3 }, ["_UI-Frame-InnerBotTile"] = { 256, 3 },
    ["!UI-Frame-InnerLeftTile"] = { 3, 256 }, ["!UI-Frame-InnerRightTile"] = { 3, 256 } }
C_Texture = { GetAtlasInfo = function(name)
    local size = ATLASES[name]
    return size and { width = size[1], height = size[2] }
end }

local db = {}
local function Toggle(key, name, indent)
    return { type = "toggle", name = name, desc = name .. ".", order = #key, arg = indent and { indent = indent } or nil,
        get = function() return db[key] end, set = function(_, value) db[key] = value end }
end
local function Group(name, order, args) return { type = "group", inline = true, name = name, order = order, args = args } end
-- The groups NAV places, shaped as in Options.lua.
local options = { args = {
    generalSettings = { type = "group", name = "General", args = {
        interface = Group("Interface", 1, {
            leveling = Group("Leveling", 0, { xp = Toggle("xp", "XP per Hour") }),
            tooltips = Group("Tooltips", 1, { mana = Toggle("mana", "Mana Cost in Tooltips") }),
            combat = Group("Mana Bar and Swing Timer", 2, {
                five = Toggle("five", "Five Second Rule"),
                swingHeader = { type = "header", name = "Swing Timer", order = 3 },
                swing = Toggle("swing", "Main Hand Only While Swinging"),
            }),
            talents = Group("Talents", 4, { talent = Toggle("talent", "Talent Build Guide") }),
        }),
        itemLevel = Group("Item Level", 2, {
            character = Toggle("character", "Character Window"),
            single = Toggle("single", "Single Color"),
            singleColor = Toggle("singleColor", "Color", 1),
        }),
    } },
    statDisplaySettings = { type = "group", name = "Stat Display", desc = "Panels listing your combat stats.", args = {
        enabled = Toggle("statDisplay", "Stat Display"),
        layout = Toggle("layout", "Layout", 1),
    } },
    -- A switch above three cards, the last with a section of its own.
    nameplatesModuleSettings = { type = "group", name = "Nameplates", desc = "Nameplate colors and text.", args = {
        enabled = Toggle("e", "Enable Nameplates"),
        threat = Group("Threat Colors", 1, { threat = Toggle("threat", "Color by Threat") }),
        auras = Group("Auras", 2, { buffs = Toggle("buffs", "Show Purgeable Buffs") }),
        text = Group("Text", 3, {
            health = Toggle("health", "Show Health Text"),
            sizeHeader = { type = "header", name = "Font Sizes", order = 6 },
            healthSize = Toggle("healthSize", "Health Text Size"),
            threatSize = Toggle("threatSize", "Threat Text Size"),
        }),
    } },
    -- Bags: every setting in a card, each card a tab of Bags & Bank.
    bagModuleSettings = { type = "group", name = "Bags", desc = "Bag sorting and the cheapest item.", args = {
        sortSettings = Group("Sorting", 1, { share = Toggle("share", "Share Sorting"), sort = Toggle("sort", "Sort Bags") }),
        highlightSettings = Group("Cheapest Item", 2, {
            cheapest = Toggle("cheapest", "Highlight Cheapest Item"),
            count = Toggle("count", "Items to Highlight", 1),
        }),
    } },
    bankCacheSettings = Group("Characters", 4, { enabled = Toggle("bank", "Character Viewer") }),
    raidFramesSettings = Group("Raid Frames", 7, { enabled = Toggle("raid", "Raid Frames") }),
    betterLFGSettings = Group("Group Finder", 8, { enabled = Toggle("lfg", "Better LFG") }),
    gimmicksSettings = Group("Gimmicks", 9, { enabled = Toggle("slots", "Seal Slots"), sound = Toggle("sound", "Seal Slots Sounds", 1) }),
    remindersSettings = Group("Reminders", 10, { food = Toggle("food", "Food Buff") }),
    -- The only Professions card this client has.
    fishingSettings = Group("Fishing", 6, { enabled = Toggle("fishing", "Fishing Mode") }),
    -- One titled card: no tabs.
    chatModuleSettings = Group("Chat", 2, {
        enabled = Toggle("enabled", "Enable Chat"),
        tabs = Group("Chat Tabs", 9, { sticky = Toggle("sticky", "Sticky Channels") }),
    }),
} }
local nameplates = options.args.nameplatesModuleSettings
-- Sections with long names, too many for one row (as Nameplates' cards, in test 7).
local wide = {}
for i = 1, 8 do wide["s" .. i] = Group(("Section %d With Quite A Long Name"):format(i), i, { ["w" .. i] = Toggle("w" .. i, "Wide " .. i) }) end
wide = Group("Nameplates", 7, wide)
-- Five tabs a little too wide for one row at Blizzard's padding (6 px a
-- character in the mock: 5 x (96 + 20) = 580), not at a tighter one.
local snug = {}
for i = 1, 5 do snug["s" .. i] = Group(("Sixteen Chars %d."):format(i), i, { ["n" .. i] = Toggle("n" .. i, "Snug " .. i) }) end
snug = Group("Nameplates", 7, snug)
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
function ScarletUI:IsSettingsPageEnabled(id)
    local masters = self.db.global.settingsMasters
    return not (masters and masters[id])
end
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
            if f.active[1].shown then selected = f.tab end
        end
    end
    return table.concat(names, ", "), selected, names
end
local function TabButton(name)
    for _, f in ipairs(mock.frames) do if f.tab == name and f:IsVisible() then return f end end
end
-- Each visible tab's row, by its top: the rows' tops, front (lowest) last.
local function Rows(list)
    local of, tops = {}, {}
    for _, name in ipairs(list) do
        local button = TabButton(name)
        local _, _, y = unpack(button.points[1])
        -- The selected tab stands 3 px lower than its row.
        local top = button.active[1].shown and y + 3 or y
        if not of[top] then tops[#tops + 1] = top end
        of[top] = of[top] or {}
        table.insert(of[top], name)
    end
    table.sort(tops, function(a, b) return a > b end)
    return of, tops
end
-- The tab's panel, the visible InsetFrameTemplate on the page; nil while hidden.
local function Panel()
    for _, f in ipairs(mock.frames) do
        if f.template == "InsetFrameTemplate" and f.parent == pageScroll.scrollChild and f:IsVisible() then return f end
    end
end
-- Every texture the panel draws, whoever made it, is its fill or a border
-- piece, and none can cover a row: all sit on BACKGROUND or BORDER, at a frame
-- level under every row's. The fill is the one texture spanning the panel.
-- A corner has one anchor and its own size; an edge has its two anchors on one
-- side and its own thickness across it. Both measure at most 8 px across
-- their short side. A piece with no anchors fills its frame, one anchored at
-- opposite corners spans the panel, and one with no size of its own stretches
-- or vanishes: each fails here.
local SIDE = { TOP = "height", BOTTOM = "height", LEFT = "width", RIGHT = "width" }
local function CheckBorder(panel)
    local rowLevel = math.huge
    for _, f in ipairs(mock.frames) do
        if f.parent == pageScroll.scrollChild and not f.isRegion and f ~= panel and f:IsVisible() then
            rowLevel = math.min(rowLevel, f:GetFrameLevel())
        end
    end
    local function InPanel(f)
        while f do
            if f == panel then return true end
            f = f.parent
        end
    end
    local pieces, fills = 0, 0
    for _, t in ipairs(mock.frames) do
        if t.isRegion and t.shown and InPanel(t.parent) then
            local name = tostring(t.atlas or t.template or t.file or "a texture")
            assert(t.layer == "BACKGROUND" or t.layer == "BORDER", name .. " draws on " .. tostring(t.layer) .. ", over the rows' text")
            assert(t:GetFrameLevel() < rowLevel, name .. " sits on a frame level no lower than a row's")
            local points = t.points or {}
            if t.allPoints == panel or t.allPoints == nil and #points == 0 then
                assert(t.layer == "BACKGROUND" and t.allPoints == panel, name .. " fills the panel")
                fills = fills + 1
            elseif #points == 1 then
                assert(t.width and t.height and t.width > 0 and t.height > 0 and t.width <= 8 and t.height <= 8,
                    name .. ": a corner at its own small size")
                pieces = pieces + 1
            else
                assert(#points == 2 and not t.allPoints, name .. ": an edge anchored at its two ends")
                local thickness
                for side, axis in pairs(SIDE) do
                    if points[1][1]:find(side) and points[2][1]:find(side) then thickness = t[axis] end
                end
                assert(thickness and thickness > 0 and thickness <= 8, name .. ": an edge along one side, at its own thickness")
                pieces = pieces + 1
            end
        end
    end
    assert(pieces == 8 and fills == 1, ("8 border pieces and a fill, not %d and %d"):format(pieces, fills))
end
-- Flat 1 px rules on the page itself (a section header's rule is on its row).
local function FlatRules()
    local n = 0
    for _, f in ipairs(mock.frames) do
        if f.kind == "Texture" and f.color and f.height == 1 and f.parent == pageScroll.scrollChild and f.shown then n = n + 1 end
    end
    return n
end
-- The lowest visible row's bottom on the page, the panel left out.
local function LastRow(panel)
    local bottom = 0
    for _, f in ipairs(mock.frames) do
        if f.parent == pageScroll.scrollChild and not f.isRegion and f ~= panel and f:IsVisible() then
            bottom = math.max(bottom, -f.points[1][5] + f.height)
        end
    end
    return bottom
end
-- The panel's top and bottom on the page.
local function Span(panel)
    local top = -panel.points[1][5]
    return top, top + panel.height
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

-- The page list's rows, headers and pages, in order.
local function List()
    local rows = {}
    for _, f in ipairs(mock.frames) do
        if f:IsVisible() and f.parent == navScroll.scrollChild and (f.id or f.kind == "FontString") then
            rows[#rows + 1] = { y = -f.points[1][3], text = f.id and f.label.text or f.text }
        end
    end
    table.sort(rows, function(a, b) return a.y < b.y end)
    local names = {}
    for i, row in ipairs(rows) do names[i] = row.text end
    return table.concat(names, ", ")
end
-- The visible row (or section header) showing `text`.
local function RowOf(text)
    for _, f in ipairs(mock.frames) do
        if f.kind == "FontString" and f.text == text and f:IsVisible() and f.parent.parent == pageScroll.scrollChild then return f.parent end
    end
end

-- 1. The page list: three headers, A to Z under each, the pages this client
-- has; no Setup header without a Setup page. The first page opens.
assert(List() == "ON SCREEN, Chat, Combat, Gimmicks, Leveling, Nameplates, Party & Raid, Reminders, Tooltips, "
    .. "ITEMS & PROFESSIONS, Bags & Bank, Character & Gear, Professions", List())
assert(Shown("Chat") == 2, "Chat, first, is open")
print("PASS: the page list has three headers and its pages A to Z")

-- 1a. A split page: a tab per card, the first selected, its rows and the
-- switch shown above the tab row.
assert(ScarletUI:OpenSettingsPage("nameplatesModuleSettings"))
local names, selected = Tabs()
assert(names == "Threat Colors, Auras, Text", names)
assert(selected == "Threat Colors")
assert(Shown("Nameplates") == 2 and Shown("Enable Nameplates") == 1, "Title (and nav row), switch")
assert(Shown("Color by Threat") == 1 and Shown("Show Purgeable Buffs") == 0 and Shown("Show Health Text") == 0)
assert(Shown("Threat Colors") == 1, "The tab names the card; its title bar goes")
print("PASS: a split page's cards become tabs under its title; the switch shows above them")

-- 1b. They are Blizzard's top tabs: the selected one's gold art, standing 1 px
-- lower, white small text; the others' plain art, gold text, a hover glow; all
-- on one row, sized by their text, on a rule over the switch and settings.
local _, _, list = Tabs()
local _, tops = Rows(list)
assert(#tops == 1, "One row")
local first, second = TabButton("Threat Colors"), TabButton("Auras")
assert(first.active[1].atlas == "uiframe-activetab-left" and first.active[1].shown and not first.inactive[1].shown)
assert(first.active[2].atlas == "_uiframe-activetab-center" and first.active[3].atlas == "uiframe-activetab-right")
assert(first.active[1].height == 42 * 0.75 and second.inactive[1].height == 36 * 0.75, "Cut to 3/4, as Blizzard's top tabs")
assert(second.inactive[1].atlas == "uiframe-tab-left" and second.inactive[1].shown and not second.active[1].shown)
assert(second.glow[1].layer == "HIGHLIGHT" and second.glow[1].shown and not first.glow[1].shown, "Only unselected tabs glow")
assert(first.label.font == "GameFontHighlightSmall" and second.label.font == "GameFontNormalSmall")
assert(first.height == 32 and first.width == #"Threat Colors" * 6 + 20, "Blizzard's height and padding")
assert(select(3, unpack(first.points[1])) == select(3, unpack(second.points[1])) - 3, "The selected tab stands 3 px lower")
local tabRow = first.parent
-- The tab's settings sit in a panel framed as the window's panes are, not on a rule.
assert(FlatRules() == 0, "No flat rule under the tabs")
local panel = Panel()
assert(panel, "A panel under the tabs")
CheckBorder(panel)
assert(panel.Bg.color and panel.Bg.color[4] == 0.3, "A card's dark fill")
local panelTop, panelBottom = Span(panel)
local rowTop = -select(5, unpack(tabRow.points[1]))
assert(panel.points[1][2] == pageScroll.scrollChild and panel.points[1][4] == 0 and panel.width == 580,
    "The panel spans the content, which stops short of the scroll bar")
local function Bottom(button) return rowTop - button.points[1][3] + button.height end
assert(Bottom(second) == panelTop, "The unselected tabs sit on the panel's top edge")
assert(Bottom(first) == panelTop + 3, "The selected tab's foot covers the 3 px top edge")
assert(first:GetFrameLevel() > panel:GetFrameLevel() and second:GetFrameLevel() > panel:GetFrameLevel()
    and panel:GetFrameLevel() < tabRow:GetFrameLevel(), "The tabs over the panel's edge, the panel under the rows")
assert(panelBottom == LastRow(panel) + 8, "The panel ends under its tab's last row")
assert(pageScroll.scrollChild.height >= panelBottom, "The page scrolls to the panel's end")
local shortPanel = panel.height
local inside = RowOf("Enable Nameplates")
local _, _, _, x, y = unpack(inside.points[1])
assert(x == 0 and inside.width == 580, "The switch lines up with the title, no inset")
assert(-y + inside.height + 14 + 10 <= rowTop, "The switch stands above the tab row, a clear gap between")
assert(inside.label.font == "GameFontNormal", "A feature's switch is gold")
-- The tab's first row sits inside the panel, on the page's left edge.
inside = RowOf("Color by Threat")
assert(-select(5, unpack(inside.points[1])) >= panelTop + 3 + 8, "A gap between the panel's top edge and the first row")
assert(inside.points[1][4] == 0, "Rows keep the page's left edge, their text 12 px in")
assert(inside.label.font == "GameFontHighlight", "A setting is white")
print("PASS: tabs are Blizzard's top tabs, on one row, over an inset-framed panel, under the page's switch")

-- 2. Another tab: its rows, its own section, the switch still above; scrolled to the top.
pageScroll.offset = 120
TabButton("Text").scripts.OnClick(TabButton("Text"))
names, selected = Tabs()
assert(selected == "Text")
assert(Shown("Show Health Text") == 1 and Shown("Health Text Size") == 1 and Shown("Font Sizes") == 1)
assert(Shown("Color by Threat") == 0 and Shown("Enable Nameplates") == 1)
assert(pageScroll.offset == 0, "A new tab starts at the top")
local switchRow = RowOf("Enable Nameplates")
local rowAt = -select(5, unpack(TabButton("Threat Colors").parent.points[1]))
assert(-select(5, unpack(switchRow.points[1])) < rowAt, "The switch stays above the tab row")
-- The section header keeps its rule; the panel grows to hold the longer tab.
local rule
for _, f in ipairs(mock.frames) do
    if f.kind == "Texture" and f.shown and f.layer == "ARTWORK" and f.height == 1 and f.color
        and f.parent.parent == pageScroll.scrollChild then rule = f end
end
assert(rule and FlatRules() == 0, "A section header's rule, no flat rule under the tabs")
panel = Panel()
CheckBorder(panel)
assert(panel.height > shortPanel, "A longer tab, a taller panel")
assert(select(2, Span(panel)) == LastRow(panel) + 8 and pageScroll.scrollChild.height >= select(2, Span(panel)))
print("PASS: clicking a tab shows only its settings, with the page's switch, from the top")

-- 3. Pages not split keep their cards stacked, with title bars, no tab row:
-- one titled card (Chat), or several (Character & Gear).
local chat = NavButton("chatModuleSettings")
chat.scripts.OnClick(chat)
assert(Tabs() == "" and not Panel(), "No tabs, no tab panel")
assert(Shown("Chat Tabs") == 1 and Shown("Enable Chat") == 1 and Shown("Sticky Channels") == 1)
assert(ScarletUI:OpenSettingsPage("generalSettings.interface.talents"))
assert(Tabs() == "" and not Panel(), "Two cards, no tabs")
assert(Shown("Character & Gear") == 2 and Shown("Item Level") == 1 and Shown("Talents") == 1)
assert(Shown("Character Window") == 1 and Shown("Talent Build Guide") == 1)
assert(ScarletUI:SettingsLinkName("generalSettings.interface.talents") == "Talents", "A card of several is named itself")
assert(ScarletUI:SettingsLinkName("generalSettings.itemLevel") == "Item Level")
-- A setting depending on a switch sits one step (22 px) in, its text narrower
-- by as much, a guide line in the step; the switch and its peers don't.
local color, single = RowOf("Color"), RowOf("Single Color")
assert(color.points[1][4] == 22 and color.width == 580 - 22 and color.label.width == 330 - 22, "Indented one step")
assert(single.points[1][4] == 0 and single.width == 580 and single.label.width == 330)
local guide
for _, f in ipairs(mock.frames) do
    if f.kind == "Texture" and f.shown and f.parent == pageScroll.scrollChild and f.width == 1 then guide = f end
end
assert(guide and guide.points[1][2] == 14 and guide.points[1][3] == color.points[1][5] and guide.height == color.height,
    "A guide line down the indented row")
print("PASS: pages not split stack their cards; indented settings sit on a guide line")

-- 4. Each page keeps its tab for the session.
assert(ScarletUI:OpenSettingsPage("chatModuleSettings"))
local plates = NavButton("nameplatesModuleSettings")
plates.scripts.OnClick(plates)
names, selected = Tabs()
assert(selected == "Text", tostring(selected))
assert(ScarletUI.db.global.settingsTabs == nil, "Nothing saved")
print("PASS: a page reopens on the tab last chosen")

-- 5. A search reaches settings on other tabs, listed untabbed; clearing it
-- returns to the tab.
Search("purgeable")
assert(Tabs() == "" and not Panel(), "Search results are untabbed")
-- Each block says where it lives: page, then the tab.
assert(Shown("Show Purgeable Buffs") == 1 and Shown("Nameplates > Auras") == 1)
Search("")
names, selected = Tabs()
assert(selected == "Text" and Shown("Show Purgeable Buffs") == 0)
print("PASS: a search finds settings on every tab")

-- 6. A link to a group shown as a tab opens that tab; a link to the page, its first.
assert(ScarletUI:OpenSettingsPage("nameplatesModuleSettings.auras"))
names, selected = Tabs()
assert(selected == "Auras" and Shown("Show Purgeable Buffs") == 1)
assert(ScarletUI:SettingsLinkName("nameplatesModuleSettings.auras") == "Auras")
assert(ScarletUI:OpenSettingsPage("nameplatesModuleSettings"))
names, selected = Tabs()
assert(selected == "Threat Colors")
assert(ScarletUI:SettingsLinkName("nameplatesModuleSettings") == "Nameplates")
print("PASS: links land on the tab that shows them")

-- 7. Tabs a little too wide for one row narrow to fit it; tabs much too wide
-- wrap, never past the row's end nor over each other, the selected tab's row
-- in front, on the edge, which runs under the front row only.
options.args.nameplatesModuleSettings = snug
assert(ScarletUI:OpenSettingsPage("nameplatesModuleSettings"))
_, _, list = Tabs()
_, tops = Rows(list)
assert(#list == 5 and #tops == 1, "Tighter padding keeps one row")
assert(TabButton("Sixteen Chars 2.").width == 96 + 20 - 6)
options.args.nameplatesModuleSettings = wide
assert(ScarletUI:OpenSettingsPage("nameplatesModuleSettings"))
local function CheckRows()
    local _, selected, names = Tabs()
    assert(#names == 8)
    local of, tops = Rows(names)
    assert(#tops > 1, "The tabs wrap")
    for _, top in ipairs(tops) do
        local right = 0
        for _, name in ipairs(of[top]) do
            local button = TabButton(name)
            local x = button.points[1][2]
            assert(x + button.width <= 580, name .. " runs past the row")
            assert(x >= right, name .. " overlaps the tab before it")
            right = x + button.width
        end
    end
    local front = of[tops[#tops]]
    local found
    for _, name in ipairs(front) do found = found or name == selected end
    assert(found, "The selected tab's row is in front")
    local button = TabButton(front[1])
    local bottom = -select(5, unpack(button.parent.points[1])) - button.points[1][3]
        + (button.active[1].shown and -3 or 0) + button.height
    assert(Span(Panel()) == bottom, "The panel is under the front row")
    return of, tops
end
local of, tops = CheckRows()
local back = of[tops[1]][1]
TabButton(back).scripts.OnClick(TabButton(back))
of, tops = CheckRows()
assert(select(2, Tabs()) == back)
options.args.nameplatesModuleSettings = nameplates
print("PASS: tabs narrow to fit one row, else wrap with the selected row in front")

-- 8. Merged pages: Combat's Stat Display tab has its description and its own
-- switch. A tab's name shows its own switch, as Blizzard's lists do: gold or
-- white while on, grey while off; no dot textures anywhere.
assert(ScarletUI:OpenSettingsPage("statDisplaySettings"))
names, selected = Tabs()
assert(names == "Timers, Stat Display" and selected == "Stat Display", names)
assert(not NavButton("statDisplaySettings") and NavButton("combat"), "One Combat page in the list")
assert(Shown("Panels listing your combat stats.") == 1 and Shown("Layout") == 1)
-- Stat Display's own switch is inside its tab, under the row, gold; Layout indented under it.
switchRow = RowOf("Stat Display")
assert(-select(5, unpack(switchRow.points[1])) > -select(5, unpack(TabButton("Stat Display").parent.points[1])),
    "Stat Display's switch is in its tab")
assert(switchRow.label.font == "GameFontNormal" and RowOf("Layout").points[1][4] == 22)
local GOLD, WHITE, GREY, PALE = "1,0.82,0", "1,1,1", "0.5,0.5,0.5", "0.78,0.78,0.78"
local function Color(button) return table.concat(button.label.textColor, ",") end
-- The tooltip a hover shows: its one line, or nil when it shows none.
local function Hover(button)
    GameTooltip.text = nil
    button.scripts.OnEnter(button)
    return GameTooltip.text
end
local function NoDots()
    for _, f in ipairs(mock.frames) do
        -- (A setting's changed-from-default dot is one too, hidden here: nothing has changed.)
        assert(not (f.file and f.file:find("Indicator") and f:IsVisible()), "A status dot is left")
    end
end
local statTab = TabButton("Stat Display")
assert(Color(statTab) == PALE, "Selected and off: a light grey, under the selected art")
assert(statTab.active[1].shown and statTab.label.font == "GameFontHighlightSmall")
assert(Hover(statTab) == "Stat Display is disabled")
assert(Color(TabButton("Timers")) == GOLD and Hover(TabButton("Timers")) == nil, "No switch: gold, no tooltip")
assert(Color(NavButton("combat")) == WHITE, "Timers have no switch, so Combat reads as on")
assert(statTab.width == #"Stat Display" * 6 + 20, "No room kept for a dot")
NoDots()
assert(ScarletUI:SettingsLinkName("statDisplaySettings") == "Stat Display")
assert(ScarletUI:SettingsLinkName("generalSettings.interface.combat") == "Timers")
TabButton("Timers").scripts.OnClick(TabButton("Timers"))
assert(Shown("Five Second Rule") == 1 and Shown("Swing Timer") == 1 and Shown("Stat Display") == 1, "Its title is the tab's")
-- Bags & Bank: the bag cards as tabs, then Other Characters, each with its
-- own switch; no switch made by the window.
assert(ScarletUI:OpenSettingsPage("bagModuleSettings.highlightSettings"))
names, selected = Tabs()
assert(names == "Sorting, Cheapest Item, Other Characters" and selected == "Cheapest Item", names)
assert(Shown("Highlight Cheapest Item") == 1 and RowOf("Items to Highlight").points[1][4] == 22)
assert(Shown("Enable Bags") == 0 and Shown("Enable Bags & Bank") == 0, "No switch made by the window")
assert(ScarletUI:SettingsLinkName("bagModuleSettings.highlightSettings") == "Cheapest Item")
assert(ScarletUI:SettingsLinkName("bagModuleSettings") == "Bags & Bank", "The bag cards share the page's name")
assert(ScarletUI:SettingsLinkName("bankCacheSettings") == "Other Characters")
TabButton("Other Characters").scripts.OnClick(TabButton("Other Characters"))
assert(Shown("Character Viewer") == 1 and Shown("Highlight Cheapest Item") == 0)
assert(Color(TabButton("Other Characters")) == PALE and Hover(TabButton("Other Characters")) == "Other Characters is disabled")
assert(Color(NavButton("bags")) == WHITE, "The bag cards have no switch: the page reads as on")
db.bank = true
ScarletUI:RefreshSettings()
mock.wait(0)
assert(Color(TabButton("Other Characters")) == WHITE)
-- Party & Raid: two cards, each with its switch; grey only while both are off.
assert(ScarletUI:OpenSettingsPage("betterLFGSettings"))
assert(Tabs() == "" and Shown("Raid Frames") == 2 and Shown("Group Finder") == 1, "Card titles over their switches")
assert(ScarletUI:SettingsLinkName("betterLFGSettings") == "Group Finder")
assert(Color(NavButton("raidFramesSettings")) == PALE and Hover(NavButton("raidFramesSettings")) == "Party & Raid is disabled")
db.lfg = true
ScarletUI:RefreshSettings()
mock.wait(0)
assert(Color(NavButton("raidFramesSettings")) == WHITE, "One back on: no longer grey")
-- Gimmicks follows Seal Slots, its sounds indented under it.
assert(Color(NavButton("gimmicksSettings")) == GREY and Hover(NavButton("gimmicksSettings")) == "Gimmicks is disabled")
db.slots = true
assert(ScarletUI:OpenSettingsPage("gimmicksSettings"))
assert(Color(NavButton("gimmicksSettings")) == WHITE and RowOf("Seal Slots Sounds").points[1][4] == 22)
-- Reminders keeps the window's switch, the one page with no switch of its own.
assert(ScarletUI:OpenSettingsPage("remindersSettings"))
assert(Shown("Enable Reminders") == 1 and Shown("Food Buff") == 1)
ScarletUI.db.global.settingsMasters = { remindersSettings = {} }
ScarletUI:RefreshSettings()
mock.wait(0)
assert(Color(NavButton("remindersSettings")) == PALE and Hover(NavButton("remindersSettings")) == "Reminders is disabled")
ScarletUI.db.global.settingsMasters = nil
NoDots()
-- A search reaches merged tabs too.
Search("cheapest")
assert(Tabs() == "" and Shown("Highlight Cheapest Item") == 1)
Search("")
-- Professions with only Fishing keeps its name, untabbed; a page whose groups
-- show no setting is gone, and so is a header left with no page.
assert(NavButton("auctionSettings") and NavButton("auctionSettings").label.text == "Professions")
assert(ScarletUI:OpenSettingsPage("fishingSettings"))
assert(Tabs() == "" and Shown("Fishing Mode") == 1 and Shown("Professions") == 2)
assert(ScarletUI:SettingsLinkName("fishingSettings") == "Professions")
options.args.fishingSettings.hidden = true
options.args.generalSettings.args.interface.args.tooltips.args.mana.hidden = true
assert(ScarletUI:OpenSettingsPage("bagModuleSettings"))
assert(not NavButton("auctionSettings") and not NavButton("generalSettings.interface.tooltips"))
assert(ScarletUI:SettingsLinkName("generalSettings.interface.tooltips") == nil, "No link to an empty page")
assert(List() == "ON SCREEN, Chat, Combat, Gimmicks, Leveling, Nameplates, Party & Raid, Reminders, "
    .. "ITEMS & PROFESSIONS, Bags & Bank, Character & Gear", List())
for _, key in ipairs({ "bagModuleSettings", "bankCacheSettings" }) do options.args[key].hidden = true end
options.args.generalSettings.args.itemLevel.hidden, options.args.generalSettings.args.interface.args.talents.hidden = true, true
assert(ScarletUI:OpenSettingsPage("chatModuleSettings"))
assert(Shown("ITEMS & PROFESSIONS") == 0, "No header without a page")
for _, key in ipairs({ "bagModuleSettings", "bankCacheSettings" }) do options.args[key].hidden = nil end
options.args.generalSettings.args.itemLevel.hidden, options.args.generalSettings.args.interface.args.talents.hidden = nil, nil
print("PASS: merged pages show a tab per part, page names follow the features' own switches, and empty pages go")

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
local _, _, y20 = unpack(NavButton("extra20Settings").points[1])
assert(-y20 >= navScroll.offset and -y20 + 24 <= navScroll.offset + navScroll.height,
    ("The row at %d is out of view at %d"):format(-y20, navScroll.offset))
assert(ScarletUI:OpenSettingsPage("chatModuleSettings"))
mock.wait(0)
assert(navScroll.offset == 0, "Back to the top for the first page")
Settle(pageScroll)
assert(pageScroll.scrollChild.height <= pageScroll.height, "The page fits")
assert(not pageScroll.ScrollBar.shown and not pageScroll.wheel, "No bar while the page fits")
print("PASS: the page list scrolls, keeping the selected page in view")

-- The settings window (/sui). The settings themselves still come from
-- ScarletUI:Options(), so each is defined once, but the window has its own
-- navigation and layout: pages grouped by NAV, tabs on a page that holds
-- several features or sections, a card per option group, and one setting per
-- row with its control at the right, indented under the switch it depends on.
-- It is built from
-- Blizzard's frame templates, which carry each client's skin.

local ICON = "Interface\\Icons\\INV_Misc_Gear_01"
local WIDTH = 580      -- scrolling content width
local TEXT_WIDTH = 330 -- a row's name and description; the control takes the rest
local NAV_WIDTH = 180
-- Tabs, after Blizzard's PanelTopTabButtonTemplate and PanelTemplates_TabResize.
local TAB_HEIGHT = 32 -- a tab button
local TAB_SIDES = 20  -- a tab's width beyond its text (TAB_SIDES_PADDING)
local TAB_MIN = 72    -- the narrowest tab: its two side pieces
local TAB_PITCH = 28  -- from one row of tabs to the next when they wrap
local TAB_X = 4       -- the first tab's indent
local TAB_GAP = 8     -- from the tab row to the first row under it
local TAB_LEAD = 10   -- beyond a card's gap, from the page's switch above the tab row to the row
-- The panel a tab's settings sit in (see Panel): its top edge is the 3 px
-- `_UI-Frame-InnerTopTile`, which the selected tab reaches down over.
local TAB_DROP = 3
local PANEL_PAD = 8   -- from a tab's last row to the panel's bottom edge
-- The thin gold-brown rule of a section header.
local RULE = { 0.6, 0.48, 0.28, 0.4 }
local RULE_END = 12   -- a rule stops this far short of the content's right edge
local INDENT = 22     -- a row's step in from the switch it hangs under
local GUIDE_X = 14    -- an indent's guide line, from the left of the row it hangs under
local OPEN_WIDTH = 50 -- a search result's Open button
-- Where every Open button starts in the content, rows' and block headers'
-- alike: the right end of a row's text, clear of its control.
local OPEN_X = 12 + TEXT_WIDTH - OPEN_WIDTH

-- Left-hand navigation: three headers, pages A to Z under each, every name a
-- place on screen or a thing you do. An entry lists the option groups (paths
-- into ScarletUI:Options().args) shown on that page; with several, each
-- becomes a card. `name` and `desc` default to the first group's, and `desc`
-- falls back to the first group's while only some of the groups show. A group
-- with no setting this client shows is left out, and a page or header left
-- with nothing is gone. Top-level pages missing from here are appended, so a
-- new page is never lost. `master` marks a page whose groups have no switch of
-- their own; it gets one made of its settings (see SetSettingsPageEnabled).
-- `split` makes an entry's cards tabs of their own. AceConfig rejects
-- unknown option keys, so layout hints like these belong here, not in the
-- options table (an option's `arg.indent` is the one hint there).
--
-- An entry with `tabs` merges such entries into one page, a tab each (`id`,
-- `name` and `desc` are the merged page's), keeping each one's switch,
-- description and cards. A page left with one entry on a client shows just
-- that entry, under the page's name.
local NAV = {
    { header = "On Screen" },
    { "actionBarTogglesSettings" },
    { "chatModuleSettings" },
    { id = "combat", name = "Combat", tabs = {
        { "generalSettings.interface.combat", name = "Timers" },
        { "statDisplaySettings" },
    }, desc = "Timers on your bars, and your stats on screen." },
    { "gimmicksSettings" },
    { "generalSettings.interface.leveling" },
    { "generalSettings.minimap", "generalSettings.tracking", name = "Minimap",
        desc = "Scarlet UI's minimap button, and gathering tracking that stays on." },
    { "nameplatesModuleSettings", split = true },
    { "raidFramesSettings", "betterLFGSettings", name = "Party & Raid",
        desc = "Party and raid frames, and the Looking for Group list." },
    { "remindersSettings", master = true },
    { "generalSettings.interface.tooltips" },
    { header = "Items & Professions" },
    { id = "bags", name = "Bags & Bank", tabs = {
        { "bagModuleSettings", split = true },
        { "bankCacheSettings", name = "Other Characters" },
    }, desc = "Your bags and bank, sorting, the cheapest item to sell, and your other characters' bags." },
    { "generalSettings.itemLevel", "generalSettings.interface.talents", name = "Character & Gear",
        desc = "Item levels and enchants on your gear, and your talent build." },
    { "auctionSettings", "fishingSettings", name = "Professions",
        desc = "Profitable recipes, and one key for fishing." },
    { header = "Setup" },
    { "CVarModuleSettings", name = "Game Settings", split = true },
    { "editModeSettings", "generalSettings.moveFrames", "generalSettings.addonList", name = "Layout",
        desc = "Scarlet UI's Edit Mode layout, frames you can move, and the AddOn List's CPU panel." },
    { "generalSettings.shortcuts", "generalSettings.reset", name = "Scarlet UI",
        desc = "Ways to open Scarlet UI, what's new, and starting over." },
}

local frame, navScroll, navList, scroll, content, search
local selected, query
local tabOf = {} -- page id -> its selected tab's name, for the session
local revealed   -- the page whose nav row was last scrolled into view
local Render

local function Value(option, key)
    local value = option[key]
    if type(value) == "function" then return value() end
    return value
end

-- By `order`, negatives last (as AceConfig), then by name.
local function Sorted(args)
    local list = {}
    for key, option in pairs(args) do
        if type(option) == "table" then
            option.key = key
            list[#list + 1] = option
        end
    end
    table.sort(list, function(a, b)
        local ao, bo = a.order or 100, b.order or 100
        if ao ~= bo then
            if (ao < 0) ~= (bo < 0) then return bo < 0 end
            return ao < bo
        end
        return tostring(Value(a, "name")) < tostring(Value(b, "name"))
    end)
    return list
end

local function Matches(option, text)
    if option.type == "description" then return false end
    local haystack = tostring(Value(option, "name") or "") .. " " .. tostring(Value(option, "desc") or "")
    return haystack:lower():find(text, 1, true) ~= nil
end

-- `state.queue` holds the card and section titles waiting for the next
-- visible setting, so an empty card or section never shows.
local function Add(state, row)
    for _, queued in ipairs(state.queue) do state.items[#state.items + 1] = queued end
    state.queue = {}
    state.items[#state.items + 1] = row
end

local function Section(state, name, indent)
    local last = state.queue[#state.queue]
    if last and last.header then state.queue[#state.queue] = nil end
    state.queue[#state.queue + 1] = { header = name, indent = indent }
end

-- How many steps an option sits in from the switch it depends on, beyond its
-- group's.
local function Indent(option)
    return type(option.arg) == "table" and option.arg.indent or 0
end

-- `path` is the group's path in Options().args (nil where unknown); every row
-- gets its own, which ties it to its default (see Default) and to a link.
local function Collect(state, group, disabled, card, depth, path)
    local args = group.args
    local function Path(key) return path and path .. "." .. key end

    -- The CVar list is label/input/Default/Remove options per CVar, numbered;
    -- each set is drawn as one row. Its filter field is left out: the
    -- window's own search covers these rows.
    if args.label1 then
        state.queue = { { card = "Overrides" } }
        local n = 1
        while args["label" .. n] do
            local label = args["label" .. n]
            if not Value(label, "hidden") and (not state.text or Value(label, "name"):lower():find(state.text, 1, true)) then
                Add(state, {
                    cvar = { label = label, input = args["input" .. n], clear = args["clear" .. n], remove = args["remove" .. n] },
                    disabled = disabled, path = Path("label" .. n),
                })
            end
            n = n + 1
        end
        return
    end

    for _, option in ipairs(Sorted(args)) do
        if not Value(option, "hidden") then
            local off = disabled or Value(option, "disabled") or false
            local indent = depth + Indent(option)
            if option.type == "group" then
                local name = Value(option, "name") or ""
                if card == "" and indent == depth then
                    -- A child of an untitled card is a card of its own...
                    state.queue = { { card = name } }
                    Collect(state, option, off, name, 0, Path(option.key))
                    state.queue = { { card = "" } }
                else
                    -- ...and below that, or indented under a switch, a section
                    -- of its parent's card.
                    local before, count = { unpack(state.queue) }, #state.items
                    if name ~= "" then Section(state, name, indent) end
                    Collect(state, option, off, card, indent, Path(option.key))
                    -- Settings after it are set apart from the section by a rule.
                    if #state.items > count then state.queue = { { header = "", indent = depth } } else state.queue = before end
                end
            elseif option.type == "header" then
                Section(state, Value(option, "name") or "", indent)
            elseif not state.text or Matches(option, state.text) then
                Add(state, { option = option, disabled = off, indent = indent, path = Path(option.key) })
            end
        end
    end
end

-- Flattens a group into the rows to draw. { card = title } opens a card ("" for
-- an untitled one), { header = title } a section within it ("" for a plain
-- rule), and { option, disabled } is a setting; cards and sections are only
-- added ahead of a visible setting. The group's own settings form the card
-- named `card`. With an untitled card, each child group gets a card of its
-- own; inside a titled card, child groups and `header` options are sections,
-- as is a child group indented under a switch (`arg.indent`). Rows and
-- sections carry `indent`, their steps in from the left.
-- `text` (lowercase) keeps only settings whose name or description contain it.
-- `path`, the group's own, gives each row its `path`.
function ScarletUI:CollectSettings(group, text, items, disabled, card, path)
    local state = { items = items or {}, text = text, queue = { { card = card or "" } } }
    Collect(state, group, disabled or Value(group, "disabled") or false, card or "", 0, path)
    return state.items
end

-- A page's rows: one card per group when it shows several.
local function PageItems(page, text, disabled, items)
    items = items or {}
    for i, group in ipairs(page.groups) do
        ScarletUI:CollectSettings(group, text, items, disabled, #page.groups > 1 and Value(group, "name") or "", page.paths and page.paths[i])
    end
    return items
end

-- Defaults. Each setting's default comes from its own getter, run against a
-- second database that holds nothing but AceDB's defaults (ScarletUI.defaults):
-- Options() is built once more with that database in self.db, so getters that
-- closed over a table of it read the default, and while one runs self.db is
-- that database again for getters that look it up when called. A getter that
-- reads the game (a CVar, Edit Mode) reads the same thing both times, so its
-- setting never reads as changed. False when there are no defaults to read.
local shadow
local function Shadow()
    if shadow ~= nil then return shadow end
    shadow = false
    local AceDB = LibStub and LibStub("AceDB-3.0", true)
    local real = ScarletUI.db
    if not (AceDB and AceDB.New and ScarletUI.defaults and real) then return shadow end
    local ok, db = pcall(AceDB.New, AceDB, {}, ScarletUI.defaults, true)
    if not ok then return shadow end
    if db.SetProfile then pcall(db.SetProfile, db, "Default") end
    ScarletUI.db = db
    local built, options = pcall(ScarletUI.Options, ScarletUI)
    ScarletUI.db = real
    if built and type(options) == "table" then shadow = { db = db, options = options } end
    return shadow
end

-- The values `path`'s getter returns at its default, packed (with `n`); nil
-- when it isn't known.
local function Default(path)
    local defaults = path and Shadow()
    if not defaults then return nil end
    local node = defaults.options
    for key in path:gmatch("[^.]+") do node = node and node.args and node.args[key] end
    if type(node) ~= "table" or type(node.get) ~= "function" then return nil end
    local real = ScarletUI.db
    ScarletUI.db = defaults.db
    local values = { pcall(node.get) }
    ScarletUI.db = real
    if not table.remove(values, 1) then return nil end
    values.n = #values
    return values
end

local KEEPS = { toggle = true, range = true, select = true, color = true, input = true, keybinding = true }
local function Same(a, b)
    if type(a) == "number" and type(b) == "number" then return math.abs(a - b) < 1e-4 end
    -- An unset switch is off.
    if (a == nil or a == false) and (b == nil or b == false) then return true end
    return a == b
end

-- A row's setting differs from its default: the values to put back, else nil.
local function Changed(item)
    local option = item.option
    if not (option and item.path and KEEPS[option.type] and option.get and option.set) then return nil end
    local default = Default(item.path)
    if not default then return nil end
    local live = { option.get() }
    for i = 1, math.max(#live, default.n) do
        if not Same(live[i], default[i]) then return default end
    end
    return nil
end

-- The setting being changed through the window, by name, for the reload bar.
local changing

-- Every setting on `page`, all its tabs, back to its default through its own
-- setter (so each feature applies it as if clicked), and a `master` part's
-- switch back on. Others pages are left alone.
function ScarletUI:ResetSettingsPage(page)
    if self:InCombat() then return end
    local masters = self.db.global.settingsMasters
    local rows = {}
    for _, part in ipairs(page.parts) do
        if part.master and masters then masters[part.id] = nil end
        PageItems(part, nil, nil, rows)
    end
    for _, item in ipairs(rows) do
        local default = Changed(item)
        if default then
            changing = Value(item.option, "name")
            item.option.set(nil, unpack(default, 1, default.n))
            changing = nil
        end
    end
    if self.UpdateConjureReminders then self:UpdateConjureReminders() end
    self:RefreshSettings()
end

function ScarletUI:IsSettingsPageEnabled(id)
    local masters = self.db.global.settingsMasters
    return not (masters and masters[id])
end

-- The switch of a `master` page. Off turns off every toggle on the page (and
-- every select that has an OFF value) through its own setter, remembering
-- what was on in db.global.settingsMasters[page.id], by option key (so keys
-- on one page must differ, hidden ones too, as another client may show them;
-- tests/module-loading.lua checks); on puts those back.
-- ponytail: the modules know nothing of this, so a setting turned on elsewhere
-- (the AddOns settings panel) while a page is off stays on. Give modules a real per-category
-- flag if that ever matters.
function ScarletUI:SetSettingsPageEnabled(page, on)
    local masters = self.db.global.settingsMasters or {}
    self.db.global.settingsMasters = masters

    local options = {}
    for _, item in ipairs(PageItems(page)) do
        local option = item.option
        if option and (option.type == "toggle" or option.type == "select" and Value(option, "values").OFF) then
            options[option.key] = option
        end
    end

    if on then
        for id, value in pairs(masters[page.id] or {}) do
            -- Before 1.13 the key followed the card title: "Shared Bars/bar1".
            local option = options[id:match("[^/]*$")]
            if option then option.set(nil, value) end
        end
        masters[page.id] = nil
    else
        local restore = {}
        for id, option in pairs(options) do
            local value = option.get()
            local off = option.type == "select" and "OFF" or false
            if value and value ~= off then
                restore[id] = value
                option.set(nil, off)
            end
        end
        masters[page.id] = restore
    end
    -- The conjure reminders are numbers, not toggles: they ask the switch themselves.
    if self.UpdateConjureReminders then self:UpdateConjureReminders() end
    self:RefreshSettings()
end

local pending
function ScarletUI:RefreshSettings()
    if pending or not (frame and frame:IsShown()) then return end
    pending = true
    -- Next frame: a widget is never rebuilt inside its own click handler.
    C_Timer.After(0, function()
        pending = false
        if frame:IsShown() then Render() end
    end)
end

local function Set(option, ...)
    if option.set then
        changing = Value(option, "name")
        option.set(nil, ...)
        changing = nil
    end
    ScarletUI:RefreshSettings()
end

-- Changes waiting for a reload, by name, in order, until the UI reloads. The
-- bar at the foot of the window lists them, in place of a popup.
local reloads, reloadBar = {}, nil
local function UpdateReloadBar()
    if not reloadBar then return end
    local shown = #reloads > 0
    reloadBar:SetShown(shown)
    -- The settings stop above the bar.
    scroll:SetPoint("BOTTOMRIGHT", -28, shown and reloadBar.height + 8 or 8)
    if not shown then return end
    local list = table.concat(reloads, ", ", 1, math.min(#reloads, 3))
    if #reloads > 3 then list = list .. (" and %d more"):format(#reloads - 3) end
    reloadBar.text:SetText(list .. (#reloads == 1 and " applies" or " apply") .. " after a reload.")
end

-- Called by ShowReloadDialog: true when the open window took the request on its
-- bar, false to leave it to the popup (the window is closed). `what` names the
-- change; by default, the setting being changed in the window.
function ScarletUI:ShowReloadBar(what)
    what = what or changing or "A change"
    for _, listed in ipairs(reloads) do if listed == what then what = nil break end end
    if what then reloads[#reloads + 1] = what end
    if not (frame and frame:IsShown()) then return false end
    UpdateReloadBar()
    return true
end

local function Atlas(texture, name, useAtlasSize)
    if C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(name) then
        texture:SetAtlas(name, useAtlasSize)
        return true
    end
end

-- `control` shows the full description held by `tip` (a row, or any table
-- with name and desc). Rows clear `desc` when all of it is already on screen.
-- A `note` (a page list row's or tab's state) shows alone, on one line.
-- `marks` (a row's changed and per-character states) follow the description, grey.
local function Tooltip(control, tip)
    control:SetScript("OnEnter", function(self)
        local marks = tip.marks and #tip.marks > 0
        if not tip.note and not marks and (not tip.desc or tip.desc == "") then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if tip.note then
            GameTooltip:SetText(tip.note, 1, 1, 1)
        else
            GameTooltip:SetText(tip.name, 1, 0.82, 0)
            if tip.desc and tip.desc ~= "" then GameTooltip:AddLine(tip.desc, 1, 1, 1, true) end
            for _, mark in ipairs(marks and tip.marks or {}) do GameTooltip:AddLine(mark, 0.6, 0.6, 0.6, true) end
        end
        GameTooltip:Show()
    end)
    control:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local function Hover(row)
    local hover = row:CreateTexture(nil, "HIGHLIGHT")
    hover:SetAllPoints()
    hover:SetColorTexture(1, 1, 1, 0.05)
end

-- A row's `selected` texture and hover: the recipe list's row art, quest log
-- highlight where that is missing.
local function RowArt(button)
    button.selected = button:CreateTexture(nil, "BACKGROUND")
    button.selected:SetAllPoints()
    local highlight = button:CreateTexture(nil, "HIGHLIGHT")
    highlight:SetAllPoints()
    if not Atlas(button.selected, "Professions_Recipe_Active") then
        button.selected:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
        button.selected:SetBlendMode("ADD")
    end
    if not Atlas(highlight, "Professions_Recipe_Hover") then
        highlight:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
        highlight:SetBlendMode("ADD")
        highlight:SetAlpha(0.5)
    end
end

-- A page list row's or tab's name shows its feature's state, as Blizzard's
-- lists do: gold, white when selected; while the feature is off (`lit`
-- false), the disabled font's grey, as the AddOns list shows a disabled
-- add-on, and a lighter grey when selected. Where there is no switch (`lit`
-- nil) it reads as on. Hovering a grey name says why.
local NAME_COLORS = {
    on = { 1, 0.82, 0 }, onSelected = { 1, 1, 1 },
    off = { 0.5, 0.5, 0.5 }, offSelected = { 0.78, 0.78, 0.78 },
}
local function NameState(button, name, selected, lit)
    local c = NAME_COLORS[(lit == false and "off" or "on") .. (selected and "Selected" or "")]
    button.label:SetTextColor(c[1], c[2], c[3])
    button.note = lit == false and name .. " is disabled" or nil
end

-- A search result's Open button: the window's small red button, as Default
-- and Remove on the Game Settings rows. `tip.name` says where it goes.
local function OpenButton(parent, onClick)
    local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    button:SetSize(OPEN_WIDTH, 18) -- ends above a row's description line
    button:SetText("Open")
    button:SetScript("OnClick", function()
        PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
        onClick()
    end)
    button.tip = { name = "Open" }
    Tooltip(button, button.tip)
    return button
end

-- Each constructor returns a frame with Apply(item) and a `height` the layout
-- reads after Apply.
local Widgets = {}

-- The shared row: name and the first sentence of the description at the left
-- (the tooltip has the rest), the control at the right.
local function Row(parent)
    local w = CreateFrame("Button", nil, parent)
    Hover(w)
    w.label = w:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    w.label:SetPoint("TOPLEFT", 12, -9)
    w.label:SetWidth(TEXT_WIDTH)
    w.label:SetJustifyH("LEFT")
    w.label:SetWordWrap(false)
    w.sub = w:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    w.sub:SetPoint("TOPLEFT", w.label, "BOTTOMLEFT", 0, -3)
    w.sub:SetWidth(TEXT_WIDTH)
    w.sub:SetJustifyH("LEFT")
    w.sub:SetTextColor(0.65, 0.65, 0.65)
    -- A dot ahead of the name while the setting differs from its default.
    w.dot = w:CreateTexture(nil, "OVERLAY")
    w.dot:SetTexture("Interface\\COMMON\\Indicator-Yellow")
    w.dot:SetSize(12, 12)
    w.dot:SetPoint("RIGHT", w.label, "LEFT", 0, 0)
    -- "Per character" after the name of a setting saved per character
    -- (`arg.perCharacter`); every other setting is the account's.
    w.tag = w:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    w.tag:SetPoint("LEFT", w.label, "RIGHT", 6, 0)
    w.tag:SetText("Per character")
    w.marks = {}
    -- Opened from a search result: a short gold wash.
    w.flash = w:CreateTexture(nil, "BACKGROUND")
    w.flash:SetAllPoints()
    w.flash:SetColorTexture(1, 0.82, 0, 0.12)
    -- In search results, Open at the end of the name line goes to this
    -- setting on its page (`item.open`, where it lives: "Page > Tab").
    w.open = OpenButton(w, function() ScarletUI:OpenSettingsPage(w.path, { w.path }) end)
    w.open.tip.desc = "Go to this setting on its page."
    Tooltip(w, w)
    function w:Base(item)
        local option = item.option
        local name, desc = Value(option, "name") or "", Value(option, "desc")
        if name == "" then name, desc = desc or "", nil end
        local short = desc and (desc:match("^(.-[%.!])%s+[%u%(]") or desc)
        self.option, self.disabled = option, item.disabled
        self.name, self.desc = name, desc ~= short and desc or nil
        -- An indented row gives up its indent from the text, not the control.
        local width = TEXT_WIDTH - INDENT * (item.indent or 0)
        self.sub:SetWidth(width)
        self.path = item.path
        self.open:SetShown(item.open and item.path and true or false)
        self.open:ClearAllPoints()
        -- At OPEN_X in the content whatever the indent: the row starts
        -- INDENT * indent in, and its text is that much narrower.
        self.open:SetPoint("TOPLEFT", 12 + width - OPEN_WIDTH, -4)
        if item.open then
            self.open.tip.name = "Open " .. tostring(item.open)
            width = width - OPEN_WIDTH - 6
        end
        -- A feature's on/off switch stands out from its settings.
        self.label:SetFontObject(item.disabled and "GameFontDisable" or item.master and "GameFontNormal" or "GameFontHighlight")
        local perCharacter = type(option.arg) == "table" and option.arg.perCharacter or false
        self.label:SetWidth(0)
        self.label:SetText(name)
        if perCharacter then
            -- The name keeps what room the tag leaves it.
            local text = self.label.GetUnboundedStringWidth and self.label:GetUnboundedStringWidth() or self.label:GetStringWidth()
            self.label:SetWidth(math.max(1, math.min(math.ceil(text), width - (self.tag:GetStringWidth() or 0) - 6)))
        else
            self.label:SetWidth(width)
        end
        self.tag:SetShown(perCharacter)
        self.dot:SetShown(item.changed and true or false)
        self.flash:SetShown(item.flash and true or false)
        for i = #self.marks, 1, -1 do self.marks[i] = nil end
        if item.changed then self.marks[#self.marks + 1] = "Changed from its default." end
        if perCharacter then self.marks[#self.marks + 1] = "Saved per character." end
        self.sub:SetText(short or "")
        self.sub:SetAlpha(item.disabled and 0.5 or 1)
        self.height = short and self.sub:GetStringHeight() + 34 or 30
    end
    return w
end

-- The page's title and description, and its Defaults button (`item.page`;
-- greyed out while `item.resettable` is false: nothing on it has changed).
local function ConfirmDefaults(page)
    StaticPopupDialogs.SCARLET_SETTINGS_PAGE_DEFAULTS = StaticPopupDialogs.SCARLET_SETTINGS_PAGE_DEFAULTS or {
        text = "<Scarlet UI>\n\nReset every setting on %s to its default?",
        button1 = "Reset",
        button2 = CANCEL or "Cancel",
        OnAccept = function(_, data) ScarletUI:ResetSettingsPage(data) end,
        timeout = 0,
        whileDead = true,
        hideOnEscape = true,
        preferredIndex = 3,
    }
    local name = #page.parts > 1 and page.name .. " (all its tabs)" or page.name
    StaticPopup_Show("SCARLET_SETTINGS_PAGE_DEFAULTS", name, nil, page)
end

function Widgets.title(parent)
    local w = CreateFrame("Frame", nil, parent)
    local name = w:CreateFontString(nil, "ARTWORK", "GameFontNormalHuge")
    name:SetPoint("TOPLEFT", 2, -6)
    local desc = w:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    desc:SetPoint("TOPLEFT", name, "BOTTOMLEFT", 0, -4)
    desc:SetPoint("RIGHT", -8, 0)
    desc:SetJustifyH("LEFT")
    local defaults = CreateFrame("Button", nil, w, "UIPanelButtonTemplate")
    defaults:SetSize(96, 22)
    defaults:SetPoint("TOPRIGHT", -4, -4)
    defaults:SetText("Defaults")
    defaults:SetScript("OnClick", function()
        PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
        ConfirmDefaults(w.page)
    end)
    w.defaults = defaults
    -- Its tooltip says why while it is greyed out.
    if defaults.SetMotionScriptsWhileDisabled then defaults:SetMotionScriptsWhileDisabled(true) end
    local tip = { name = "Defaults" }
    Tooltip(defaults, tip)
    function w:Apply(item)
        name:SetText(item.title)
        desc:SetText(item.desc or "")
        self.page = item.page
        defaults:SetShown(item.page ~= nil)
        defaults:SetEnabled(item.resettable and not ScarletUI:InCombat() or false)
        -- The window re-renders on entering and leaving combat (Build's OnEvent).
        tip.desc = ScarletUI:InCombat() and "Not in combat."
            or item.resettable and "Put every setting on this page, on all its tabs, back to its default. Asks first."
            or "Every setting on this page is at its default."
        self.height = 38 + (item.desc and desc:GetStringHeight() + 4 or 0)
    end
    return w
end

-- A search result block's header: where its settings live ("Page > Tab" in
-- gold, the page list's header in grey) and Open, which goes there.
function Widgets.result(parent)
    local w = CreateFrame("Frame", nil, parent)
    w.height = 30
    local label = w:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    label:SetPoint("BOTTOMLEFT", 4, 7)
    label:SetJustifyH("LEFT")
    label:SetWordWrap(false)
    local where = w:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    where:SetPoint("LEFT", label, "RIGHT", 6, 0)
    local rule = w:CreateTexture(nil, "ARTWORK")
    rule:SetColorTexture(unpack(RULE))
    rule:SetHeight(1)
    rule:SetPoint("BOTTOMLEFT", 0, 0)
    rule:SetPoint("BOTTOMRIGHT", -RULE_END, 0)
    -- In the rows' Open column, so the block's buttons line up.
    local open = OpenButton(w, function() ScarletUI:OpenSettingsPage(w.paths[1], w.paths) end)
    open:SetPoint("BOTTOMLEFT", OPEN_X, 3)
    open.tip.desc = "Go to these settings on their page."
    w.open = open
    function w:Apply(item)
        self.paths = item.paths
        where:SetText(item.section or "")
        label:SetWidth(0)
        label:SetText(item.result)
        open.tip.name = "Open " .. item.result
        -- The name and the page list's header stop short of Open.
        local room = OPEN_X - 4 - 8 - (item.section and (where:GetStringWidth() or 0) + 6 or 0)
        local text = label.GetUnboundedStringWidth and label:GetUnboundedStringWidth() or label:GetStringWidth()
        label:SetWidth(math.max(1, math.min(math.ceil(text), room)))
        open:SetShown(item.paths and #item.paths > 0 or false)
    end
    return w
end

-- A card's title: the bronze bar Blizzard draws for list categories, or plain
-- gold text over a rule on clients without that art.
function Widgets.card(parent)
    local w = CreateFrame("Frame", nil, parent)
    w.height = 32
    local left, right, middle = w:CreateTexture(nil, "BACKGROUND"), w:CreateTexture(nil, "BACKGROUND"), w:CreateTexture(nil, "BACKGROUND")
    if Atlas(left, "Professions-recipe-header-left", true) and Atlas(right, "Professions-recipe-header-right", true)
        and Atlas(middle, "Professions-recipe-header-middle") then
        left:SetPoint("BOTTOMLEFT", 0, 0)
        right:SetPoint("BOTTOMRIGHT", 0, 0)
        middle:SetPoint("TOPLEFT", left, "TOPRIGHT")
        middle:SetPoint("BOTTOMRIGHT", right, "BOTTOMLEFT")
    else
        left:Hide()
        right:Hide()
        middle:SetColorTexture(0.6, 0.48, 0.28, 0.6)
        middle:SetPoint("BOTTOMLEFT", 0, 0)
        middle:SetPoint("BOTTOMRIGHT", 0, 0)
        middle:SetHeight(1)
    end
    local label = w:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    label:SetPoint("BOTTOMLEFT", 12, 9)
    function w:Apply(item) label:SetText(item.card) end
    return w
end

-- A section within a card: gold text and a rule to its right, or the rule
-- alone where settings follow a section without one of their own.
function Widgets.header(parent)
    local w = CreateFrame("Frame", nil, parent)
    local label = w:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
    label:SetPoint("BOTTOMLEFT", 12, 5)
    local rule = w:CreateTexture(nil, "ARTWORK")
    rule:SetColorTexture(unpack(RULE))
    rule:SetHeight(1)
    function w:Apply(item)
        label:SetText(item.header)
        rule:ClearAllPoints()
        rule:SetPoint("RIGHT", -RULE_END, 0)
        if item.header ~= "" then
            rule:SetPoint("LEFT", label, "RIGHT", 8, 0)
            self.height = 26
        else
            rule:SetPoint("LEFT", 12, 0)
            self.height = 12
        end
    end
    return w
end

-- One state of a tab's art, as PanelTopTabButtonTemplate draws it: Blizzard's
-- bottom-tab atlases (`prefix` .. left, center, right) turned upside down and
-- cut to three quarters of their height, standing on the tab's bottom edge,
-- the sides overhanging it by `left` and `right` px. Every client Scarlet UI
-- loads on has these atlases (each one's PanelTabButtonTemplate uses them).
local function TabArt(button, layer, prefix, left, right)
    local pieces = {}
    for i, part in ipairs({ "left", "center", "right" }) do
        local name = (part == "center" and "_" or "") .. prefix .. part
        local info = C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(name)
        local texture = button:CreateTexture(nil, layer)
        if info then
            texture:SetAtlas(name)
            texture:SetTexCoord(0, 1, 1, 0.25)
            texture:SetHeight(info.height * 0.75)
            if part ~= "center" then texture:SetWidth(info.width) end
        end
        pieces[i] = texture
    end
    local l, m, r = unpack(pieces)
    l:SetPoint("BOTTOMLEFT", left, 0)
    r:SetPoint("BOTTOMRIGHT", right, 0)
    m:SetPoint("TOPLEFT", l, "TOPRIGHT")
    m:SetPoint("TOPRIGHT", r, "TOPLEFT")
    return pieces
end

-- The tab row under a page's title: { tabs = { { name, lit }... }, selected =
-- name, select = fn }. Blizzard's top tabs (PanelTopTabButtonTemplate): gold
-- text, the selected tab taller, gold-edged and white, its foot over the top
-- edge of the panel Layout draws under the row; a name grey while `lit` is false (see
-- NameState). Widths are Blizzard's, a little narrower if that keeps every
-- tab on one row. Otherwise they wrap, and the selected tab's row
-- stands in front, on the edge, the others stacked behind it. A name
-- wider than the whole row is cut short.
function Widgets.tabs(parent)
    local w = CreateFrame("Frame", nil, parent)
    local buttons = {}
    local function Click(self)
        PlaySound(SOUNDKIT.IG_CHARACTER_INFO_TAB)
        w.select(self.tab)
    end
    local function Button(i)
        if buttons[i] then return buttons[i] end
        local button = CreateFrame("Button", nil, w)
        button:SetHeight(TAB_HEIGHT)
        button.inactive = TabArt(button, "BACKGROUND", "uiframe-tab-", -3, 7)
        button.active = TabArt(button, "BACKGROUND", "uiframe-activetab-", -1, 8)
        button.glow = TabArt(button, "HIGHLIGHT", "uiframe-tab-", -3, 7)
        for _, glow in ipairs(button.glow) do
            glow:SetBlendMode("ADD")
            glow:SetAlpha(0.4)
        end
        button.label = button:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
        button.label:SetWordWrap(false)
        button:SetScript("OnClick", Click)
        Tooltip(button, button)
        buttons[i] = button
        return button
    end
    local room = WIDTH - TAB_X
    function w:Apply(item)
        self.select = item.select
        local list = {}
        for i, tab in ipairs(item.tabs) do
            local button = Button(i)
            local label = button.label
            button.tab, button.isActive = tab.name, tab.name == item.selected
            label:SetFontObject(button.isActive and "GameFontHighlightSmall" or "GameFontNormalSmall")
            NameState(button, tab.name, button.isActive, tab.lit)
            label:SetWidth(0)
            label:SetText(tab.name)
            button.text = math.ceil(label.GetUnboundedStringWidth and label:GetUnboundedStringWidth() or label:GetStringWidth())
            list[i] = button
        end
        local function Width(button, padding)
            return math.min(math.max(button.text + TAB_SIDES + padding, TAB_MIN), room)
        end
        local padding = 0
        for _, p in ipairs({ 0, -6, -12 }) do
            local total = 0
            for _, button in ipairs(list) do total = total + Width(button, p) end
            if total <= room then
                padding = p
                break
            end
        end

        local rows, x, front = { {} }, 0, 1
        for _, button in ipairs(list) do
            button.width = Width(button, padding)
            if x > 0 and x + button.width > room then rows[#rows + 1], x = {}, 0 end
            table.insert(rows[#rows], button)
            x = x + button.width
            if button.isActive then front = #rows end
        end
        table.insert(rows, table.remove(rows, front))

        for r, row in ipairs(rows) do
            x = TAB_X
            for _, button in ipairs(row) do
                local active = button.isActive
                for i = 1, 3 do
                    button.active[i]:SetShown(active)
                    button.inactive[i]:SetShown(not active)
                    button.glow[i]:SetShown(not active)
                end
                button:SetEnabled(not active)
                button:SetWidth(button.width)
                button:ClearAllPoints()
                -- The selected tab reaches lower, over the panel's top edge;
                -- the others sit on it. All stand above the panel (which
                -- takes the page's level), the front row in front.
                button:SetPoint("TOPLEFT", x, -((r - 1) * TAB_PITCH + (active and TAB_DROP or 0)))
                button:SetFrameLevel(self:GetFrameLevel() + r)
                button.label:SetWidth(math.min(button.text, button.width - TAB_SIDES - padding))
                button.label:ClearAllPoints()
                button.label:SetPoint("CENTER", 0, active and -4 or -8)
                button:Show()
                x = x + button.width
            end
        end
        for i = #item.tabs + 1, #buttons do buttons[i]:Hide() end
        self.height = (#rows - 1) * TAB_PITCH + TAB_HEIGHT + TAB_DROP
    end
    return w
end

function Widgets.description(parent)
    local w = CreateFrame("Frame", nil, parent)
    local text = w:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    text:SetPoint("TOPLEFT", 12, -7)
    text:SetJustifyH("LEFT")
    function w:Apply(item)
        local name = strtrim(Value(item.option, "name") or "")
        text:SetWidth(self:GetWidth() - 24)
        text:SetFontObject(item.option.fontSize == "medium" and "GameFontHighlight" or "GameFontHighlightSmall")
        text:SetText(name)
        -- An empty description is only AceConfig's line break.
        self.height = name == "" and 0 or text:GetStringHeight() + 14
    end
    return w
end

function Widgets.toggle(parent)
    local w = Row(parent)
    local check = CreateFrame("CheckButton", nil, w, "UICheckButtonTemplate")
    check:SetSize(26, 26)
    check:SetPoint("RIGHT", -10, 0)
    check:SetScript("OnClick", function(self)
        local checked = self:GetChecked() and true or false
        PlaySound(checked and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON or SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_OFF)
        Set(w.option, checked)
    end)
    -- The whole row is the click target.
    w:SetScript("OnClick", function() if not w.disabled then check:Click() end end)
    Tooltip(check, w)
    function w:Apply(item)
        self:Base(item)
        check:SetChecked(item.option.get() and true or false)
        check:SetEnabled(not item.disabled)
    end
    return w
end

function Widgets.execute(parent)
    local w = Row(parent)
    local button = CreateFrame("Button", nil, w, "UIPanelButtonTemplate")
    button:SetSize(170, 22)
    button:SetPoint("RIGHT", -10, 0)
    button:SetScript("OnClick", function()
        PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
        changing = w.name
        w.option.func()
        changing = nil
        ScarletUI:RefreshSettings()
    end)
    Tooltip(button, w)
    function w:Apply(item)
        self:Base(item)
        -- `arg.button` labels the button when the row's name is something else (an excluded item).
        local arg = item.option.arg
        button:SetText(type(arg) == "table" and arg.button or self.name)
        button:SetEnabled(not item.disabled)
    end
    return w
end

local function EditBox(parent, width)
    local edit = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
    edit:SetAutoFocus(false)
    edit:SetSize(width, 20)
    edit:SetScript("OnEscapePressed", function(self)
        self:ClearFocus()
        ScarletUI:RefreshSettings()
    end)
    edit:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
    edit:SetScript("OnEditFocusLost", function(self) self:HighlightText(0, 0) end)
    function edit:Update(value, disabled)
        if not self:HasFocus() then
            self:SetText(tostring(value or ""))
            self:SetCursorPosition(0)
        end
        self:SetEnabled(not disabled)
        local shade = disabled and 0.5 or 1
        self:SetTextColor(shade, shade, shade)
    end
    return edit
end

-- Inputs whose option has `arg.items` take an item link: an item dropped on
-- them, or Shift-clicked while they have focus. Shift-click is caught by
-- post-hooks on every link path, set up once with the first input:
-- HandleModifiedItemClick (bags, character, loot, and other item buttons),
-- ChatFrameUtil.InsertLink, and the deprecated ChatEdit_InsertLink, which is a
-- copy taken before any hook, so add-ons calling it never reach the other one.
-- One click can pass through two of them; the first takes it and clears focus.
local itemInputs = {}
local function AddItem(edit, link)
    edit:ClearFocus()
    Set(edit.option, link)
end

local function InsertItemLink(link)
    if type(link) ~= "string" or not link:find("|Hitem:") then return end
    for _, edit in ipairs(itemInputs) do
        if edit.items and edit:IsVisible() and edit:HasFocus() then
            AddItem(edit, link)
            -- A post-hook can't report the link as taken, so the bag click goes
            -- on to open the stack split for a stack; close it once it has.
            C_Timer.After(0, function()
                if StackSplitFrame and StackSplitFrame:IsShown() then StackSplitFrame:Hide() end
            end)
            return
        end
    end
end

function Widgets.input(parent)
    local w = Row(parent)
    local edit = EditBox(w, 190)
    edit:SetPoint("RIGHT", -14, 0)
    edit:SetScript("OnEnterPressed", function(self)
        local text = self:GetText()
        self:ClearFocus()
        Set(w.option, text)
    end)
    local function Drop(self)
        local kind, _, link = GetCursorInfo()
        if not (self.items and self:IsEnabled() and kind == "item") then return end
        ClearCursor()
        AddItem(self, link)
    end
    edit:SetScript("OnReceiveDrag", Drop)
    edit:SetScript("OnMouseDown", Drop)
    if #itemInputs == 0 then
        if HandleModifiedItemClick then
            hooksecurefunc("HandleModifiedItemClick", function(link)
                if IsModifiedClick("CHATLINK") then InsertItemLink(link) end
            end)
        end
        if ChatFrameUtil and ChatFrameUtil.InsertLink then
            hooksecurefunc(ChatFrameUtil, "InsertLink", InsertItemLink)
        end
        if ChatEdit_InsertLink then
            hooksecurefunc("ChatEdit_InsertLink", InsertItemLink)
        end
    end
    itemInputs[#itemInputs + 1] = edit
    Tooltip(edit, w)
    function w:Apply(item)
        self:Base(item)
        local arg = item.option.arg
        edit.option, edit.items = item.option, type(arg) == "table" and arg.items
        edit:Update(item.option.get(), item.disabled)
    end
    return w
end

function Widgets.range(parent)
    local w = Row(parent)
    local slider = CreateFrame("Frame", nil, w, "MinimalSliderWithSteppersTemplate")
    slider:SetWidth(160)
    slider:SetPoint("RIGHT", -50, 0) -- room for the value at its right
    local formatters = {
        [MinimalSliderWithSteppersMixin.Label.Right] = function(value)
            return tostring(math.floor(value * 100 + 0.5) / 100)
        end,
    }
    -- A slider reports values off its step (2.9999998, or anywhere along the
    -- bar on a click); round to the step as AceGUI's slider does.
    local function Snap(value)
        return w.min + math.floor((value - w.min) / w.step + 0.5) * w.step
    end
    slider:RegisterCallback(MinimalSliderWithSteppersMixin.Event.OnValueChanged, function(_, value)
        if w.applying then return end
        value = Snap(value)
        if value ~= w.option.get() then Set(w.option, value) end
    end, w)
    Tooltip(slider.Slider, w)
    function w:Apply(item)
        self:Base(item)
        local option = item.option
        local value, min, max, step = option.get(), option.min, option.max, option.step or 1
        -- Left alone while unchanged, so a refresh never interrupts a drag.
        if self.min ~= min or self.max ~= max or self.step ~= step or Snap(slider.Slider:GetValue()) ~= value then
            self.applying = true
            slider:Init(value, min, max, (max - min) / step, formatters)
            self.applying = false
            self.min, self.max, self.step = min, max, step
        end
        slider:SetEnabled(not item.disabled)
    end
    return w
end

function Widgets.select(parent)
    local w = Row(parent)
    local dropdown = CreateFrame("DropdownButton", nil, w, "WowStyle1DropdownTemplate")
    dropdown:SetWidth(200)
    dropdown:SetPoint("RIGHT", -10, 0)
    Tooltip(dropdown, w)
    function w:Apply(item)
        self:Base(item)
        local option = item.option
        local values = Value(option, "values")
        local keys = option.sorting
        if not keys then
            keys = {}
            for key in pairs(values) do keys[#keys + 1] = key end
            table.sort(keys, function(a, b) return tostring(values[a]) < tostring(values[b]) end)
        end
        dropdown:SetupMenu(function(_, root)
            for _, key in ipairs(keys) do
                root:CreateRadio(values[key],
                    function() return option.get() == key end,
                    function() Set(option, key) end)
            end
        end)
        dropdown:SetEnabled(not item.disabled)
    end
    return w
end

function Widgets.color(parent)
    local w = Row(parent)
    local swatch = CreateFrame("Button", nil, w)
    swatch:SetSize(20, 20)
    swatch:SetPoint("RIGHT", -13, 0)
    local border = swatch:CreateTexture(nil, "BACKGROUND")
    border:SetColorTexture(1, 1, 1)
    border:SetPoint("CENTER")
    border:SetSize(16, 16)
    local color = swatch:CreateTexture(nil, "ARTWORK")
    color:SetTexture("Interface\\ChatFrame\\ChatFrameColorSwatch")
    color:SetAllPoints()
    swatch:SetScript("OnClick", function()
        local option = w.option
        local r, g, b, a = option.get()
        local function Apply()
            local nr, ng, nb = ColorPickerFrame:GetColorRGB()
            Set(option, nr, ng, nb, option.hasAlpha and ColorPickerFrame:GetColorAlpha() or nil)
        end
        ColorPickerFrame:SetupColorPickerAndShow({
            r = r, g = g, b = b, opacity = a or 1, hasOpacity = option.hasAlpha,
            swatchFunc = Apply, opacityFunc = Apply,
            cancelFunc = function() Set(option, r, g, b, a) end,
        })
    end)
    w:SetScript("OnClick", function() if not w.disabled then swatch:Click() end end)
    Tooltip(swatch, w)
    function w:Apply(item)
        self:Base(item)
        color:SetVertexColor(item.option.get())
        swatch:SetEnabled(not item.disabled)
        swatch:SetAlpha(item.disabled and 0.4 or 1)
    end
    return w
end

function Widgets.keybinding(parent)
    local w = Row(parent)
    local button = CreateFrame("Button", nil, w, "UIPanelButtonTemplate")
    button:SetSize(170, 22)
    button:SetPoint("RIGHT", -10, 0)
    local function Listen(listening)
        w.listening = listening
        button:EnableKeyboard(listening)
        if listening then button:SetText("Press a key...") end
    end
    button:SetScript("OnClick", function()
        Listen(not w.listening)
        if not w.listening then ScarletUI:RefreshSettings() end
    end)
    button:SetScript("OnKeyDown", function(_, key)
        if not w.listening then return Listen(false) end
        -- A modifier on its own waits for the key it modifies.
        if key == "UNKNOWN" or key:find("SHIFT") or key:find("CTRL") or key:find("ALT") or key:find("META") then return end
        Listen(false)
        if key == "ESCAPE" then
            ScarletUI:RefreshSettings()
            return
        end
        if IsShiftKeyDown() then key = "SHIFT-" .. key end
        if IsControlKeyDown() then key = "CTRL-" .. key end
        if IsAltKeyDown() then key = "ALT-" .. key end
        Set(w.option, key)
    end)
    button:SetScript("OnHide", function() Listen(false) end)
    -- Setting OnKeyDown turns the keyboard on; until then every key pressed
    -- while the row showed (D, O...) became the binding without a click.
    Listen(false)
    Tooltip(button, w)
    function w:Apply(item)
        self:Base(item)
        button:SetEnabled(not item.disabled)
        if item.disabled then Listen(false) end
        if not self.listening then
            local key = item.option.get()
            button:SetText(key and key ~= "" and (GetBindingText and GetBindingText(key) or key) or NOT_BOUND or "Not Bound")
        end
    end
    return w
end

-- One CVar: its name, override value, and the Default and Remove buttons.
function Widgets.cvar(parent)
    local w = CreateFrame("Frame", nil, parent)
    w.height = 28
    w:EnableMouse(true)
    Hover(w)
    local label = w:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    label:SetPoint("LEFT", 12, 0)
    label:SetWidth(270)
    label:SetJustifyH("LEFT")
    label:SetWordWrap(false)
    local remove = CreateFrame("Button", nil, w, "UIPanelButtonTemplate")
    remove:SetSize(70, 20)
    remove:SetPoint("RIGHT", -10, 0)
    local default = CreateFrame("Button", nil, w, "UIPanelButtonTemplate")
    default:SetSize(70, 20)
    default:SetPoint("RIGHT", remove, "LEFT", -4, 0)
    local edit = EditBox(w, 110)
    edit:SetPoint("RIGHT", default, "LEFT", -10, 0)
    edit:SetScript("OnEnterPressed", function(self)
        local text = self:GetText()
        self:ClearFocus()
        Set(w.cvar.input, text)
    end)
    default:SetScript("OnClick", function()
        w.cvar.clear.func()
        ScarletUI:RefreshSettings()
    end)
    remove:SetScript("OnClick", function()
        w.cvar.remove.func()
        ScarletUI:RefreshSettings()
    end)
    local tips = { [w] = {}, [edit] = {}, [default] = {}, [remove] = {} }
    for control, tip in pairs(tips) do Tooltip(control, tip) end
    function w:Apply(item)
        local cvar, off = item.cvar, item.disabled
        self.cvar = cvar
        local options = { [w] = cvar.label, [edit] = cvar.input, [default] = cvar.clear, [remove] = cvar.remove }
        for control, tip in pairs(tips) do
            tip.name, tip.desc = Value(cvar.label, "name"), Value(options[control], "desc")
        end
        label:SetText(tips[w].name)
        label:SetAlpha(off and 0.5 or 1)
        edit:Update(cvar.input.get(), off or Value(cvar.input, "disabled"))
        default:SetText(Value(cvar.clear, "name"))
        default:SetEnabled(not (off or Value(cvar.clear, "disabled")))
        remove:SetText(Value(cvar.remove, "name"))
        remove:SetEnabled(not off)
    end
    return w
end

-- Frames cannot be destroyed, so each render reuses the last one's widgets.
local pools, used = {}, {}
local function Acquire(kind)
    local pool = pools[kind] or {}
    pools[kind] = pool
    local n = (used[kind] or 0) + 1
    used[kind] = n
    pool[n] = pool[n] or Widgets[kind](content)
    pool[n]:Show()
    return pool[n]
end

local backgrounds, guides = {}, {}
-- Where each setting's row starts in the content (by path), after a Layout,
-- and the settings a search result's Open went to: `paths` (a set, flashed for
-- a moment) and `first`, scrolled to.
local rowTops, focus = {}, nil

-- The panel a tab's settings sit in, from the tab row down past its last row:
-- an InsetFrameTemplate, the page list's and this pane's frame. Blizzard's
-- NineSlice lays its border out (each piece at its atlas size, the edges
-- tiling between the corners) on every client. The template takes its
-- parent's frame level, so the panel and its border draw under the rows,
-- which sit a level above it. Its fill is a card's dark background.
local panel
local function Panel()
    if not panel then
        panel = CreateFrame("Frame", nil, content, "InsetFrameTemplate")
        panel.Bg:SetColorTexture(0, 0, 0, 0.3)
    end
    return panel
end

-- Widgets still in use stay shown: hiding one mid-drag ends the drag, so a
-- slider moved one step per drag.
local function Layout(items)
    for kind in pairs(pools) do used[kind] = 0 end
    for path in pairs(rowTops) do rowTops[path] = nil end
    for _, background in ipairs(backgrounds) do background:Hide() end
    for _, guide in ipairs(guides) do guide:Hide() end
    if panel then panel:Hide() end
    -- An indented row's guide lines, one per step, in the section header's
    -- rule colour; a run of indented rows joins them into one line each.
    local lines = 0
    local function Guides(indent, top, height)
        for step = 1, indent do
            lines = lines + 1
            local guide = guides[lines] or content:CreateTexture(nil, "ARTWORK")
            guides[lines] = guide
            guide:SetColorTexture(unpack(RULE))
            guide:ClearAllPoints()
            guide:SetPoint("TOPLEFT", INDENT * (step - 1) + GUIDE_X, -top)
            guide:SetSize(1, height)
            guide:Show()
        end
    end

    -- A darker panel behind each card's rows sets it apart from the next;
    -- under the tab row, the tab's panel is that.
    local y, cardTop, cards, panelTop = 0, nil, 0, nil
    local function CloseCard()
        if not cardTop then return end
        if panelTop then
            y, cardTop = y + 14, nil
            return
        end
        cards = cards + 1
        local background = backgrounds[cards] or content:CreateTexture(nil, "BACKGROUND")
        backgrounds[cards] = background
        background:SetColorTexture(0, 0, 0, 0.3)
        background:ClearAllPoints()
        background:SetPoint("TOPLEFT", 0, -cardTop)
        background:SetSize(WIDTH, y - cardTop + 4)
        background:Show()
        y, cardTop = y + 14, nil
    end

    for _, item in ipairs(items) do
        local kind = item.title and "title" or item.result and "result" or item.tabs and "tabs" or item.card and "card"
            or item.header and "header" or item.cvar and "cvar" or item.option.type
        -- The page's switch above the tab row stands apart from it, so the
        -- tabs read as the top of the settings under them.
        if item.tabs and cardTop then
            CloseCard()
            y = y + TAB_LEAD
        end
        if item.title or item.result or item.card then CloseCard() end
        if item.path then
            if item.option then item.changed = Changed(item) ~= nil end
            item.flash = focus and focus.paths[item.path]
        end
        if item.card == "" then
            cardTop, y = y, y + 4
        elseif Widgets[kind] then
            local widget = Acquire(kind)
            local indent = item.indent or 0
            widget:SetWidth(WIDTH - INDENT * indent)
            widget:Apply(item)
            if widget.height > 0 then
                widget:SetHeight(widget.height)
                widget:ClearAllPoints()
                widget:SetPoint("TOPLEFT", content, "TOPLEFT", INDENT * indent, -y)
                if item.path then rowTops[item.path] = rowTops[item.path] or y end
                Guides(indent, y, widget.height)
                y = y + widget.height
            else
                widget:Hide()
            end
            if item.card then cardTop = y end
            -- The tab's panel starts where the front row's unselected tabs
            -- stand; the selected tab's foot covers its top edge.
            if item.tabs then
                panelTop = y - TAB_DROP
                y = y + TAB_GAP
            end
        end
    end
    for kind, pool in pairs(pools) do
        for i = used[kind] + 1, #pool do pool[i]:Hide() end
    end
    local last = y
    CloseCard()
    if panelTop then
        local bottom = last + PANEL_PAD
        Panel():ClearAllPoints()
        panel:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -panelTop)
        panel:SetSize(WIDTH, bottom - panelTop)
        panel:Show()
        y = math.max(y, bottom + 6)
    end
    content:SetHeight(math.max(y, 1))
end

local function Resolve(options, path)
    local node = options
    for key in path:gmatch("[^.]+") do
        node = node and node.args and node.args[key]
    end
    return type(node) == "table" and node or nil
end

-- A page's tabs, each a name and the rows it shows, from the page's rows:
-- every titled card is a tab, whose name stands in for the card's title bar.
-- Rows ahead of the first (the page's switch) come back as `head`, shown once
-- above the tab row. A tab's own sections and rules stay inside it, so a tab could as
-- well be a whole page, with its own switch and cards.
local function SplitTabs(items)
    local head, tabs = {}, {}
    for _, item in ipairs(items) do
        if item.card and item.card ~= "" then
            tabs[#tabs + 1] = { name = item.card, items = { { card = "" } } }
        elseif #tabs > 0 then
            local rows = tabs[#tabs].items
            rows[#rows + 1] = item
        else
            head[#head + 1] = item
        end
    end
    return head, tabs
end

-- A part's feature state (true or false) by its switch, or with several
-- cards, theirs: on while any is on. Nil when a card has no switch: it then
-- reads as on.
local function Lit(part)
    if part.master then return ScarletUI:IsSettingsPageEnabled(part.id) end
    local lit = false
    for _, group in ipairs(part.groups) do
        local switch = group.args.enabled
        if not switch then return nil end
        lit = lit or switch.get() and true or false
    end
    return lit
end

-- A part's rows: its switch (made for a `master` part), then its settings,
-- `text` keeping those that match.
local function PartItems(part, text, items)
    local off = part.master and not ScarletUI:IsSettingsPageEnabled(part.id)
    if part.master and not text then
        items[#items + 1] = { card = "" }
        items[#items + 1] = {
            master = true,
            -- A page whose group is disabled (Auction Prices without a price source) has no switch to flip.
            disabled = ScarletUI:InCombat() or Value(part.groups[1], "disabled") or false,
            option = {
                type = "toggle",
                name = "Enable " .. part.name,
                desc = "Turning it back on restores your settings.",
                get = function() return not off end,
                set = function(_, value) ScarletUI:SetSettingsPageEnabled(part, value) end,
            },
        }
    end
    local first = #items + 1
    PageItems(part, text, off, items)
    -- Other features have their own switch among their settings, `enabled`.
    for i = first, #items do
        local option = items[i].option
        if option and option.key == "enabled" and option.type == "toggle" then items[i].master = true end
    end
    return items
end

-- A page's tabs: { name, items, lit }, and the rows shown once above them. A
-- merged page has a tab per part, led by its description, its name showing
-- its switch; a part marked `split` has a tab per card, its switch above the
-- tab row. Any other page is one tab, its cards stacked.
local function Tabs(page)
    local tabs, top, merged = {}, {}, #page.parts > 1
    for _, part in ipairs(page.parts) do
        local rows = PartItems(part, nil, {})
        local head, sections = SplitTabs(rows)
        if part.split and #sections > 1 then
            for _, row in ipairs(head) do top[#top + 1] = row end
            for _, section in ipairs(sections) do
                tabs[#tabs + 1] = { name = section.name, items = section.items }
            end
        elseif merged then
            if part.desc then table.insert(rows, 1, { option = { type = "description", name = part.desc } }) end
            tabs[#tabs + 1] = { name = part.name, items = rows, lit = Lit(part) }
        else
            tabs[#tabs + 1] = { name = part.name, items = rows }
        end
    end
    return tabs, top
end

local function SelectTab(name)
    tabOf[selected] = name
    scroll:SetVerticalScroll(0)
    Render()
end

-- Scrolls the page list to show what lies `top` to `bottom` px down it.
local function Reveal(top, bottom)
    local view, offset = navScroll:GetHeight(), navScroll:GetVerticalScroll()
    if top < offset then offset = top elseif bottom > offset + view then offset = bottom - view end
    navScroll:SetVerticalScroll(math.max(0, math.min(offset, navScroll:GetVerticalScrollRange())))
end

-- NAV against the live options: section headers and the pages that have at
-- least one group this client and character can see.
local function Entries()
    local options = ScarletUI:Options()
    local entries, listed, header, section = {}, {}, nil, nil
    -- A page's `parts`: one per NAV entry it shows (see NAV), each with the
    -- groups and paths this client has.
    local function Part(spec)
        local part = { id = spec[1], master = spec.master, split = spec.split, groups = {}, paths = {} }
        for _, path in ipairs(spec) do
            listed[path:match("^[^.]+")] = true
            local group = Resolve(options, path)
            if group and not Value(group, "hidden") and #ScarletUI:CollectSettings(group) > 0 then
                part.groups[#part.groups + 1] = group
                part.paths[#part.paths + 1] = path
            end
        end
        local first = part.groups[1]
        if not first then return end
        part.name = spec.name or Value(first, "name")
        -- With only some of its cards, the page is about the one it shows
        -- first: its own description, or none.
        if #part.groups < #spec then
            part.desc = Value(first, "desc")
        else
            part.desc = spec.desc or Value(first, "desc")
        end
        return part
    end
    local function Add(spec)
        local parts = {}
        for _, tab in ipairs(spec.tabs or { spec }) do parts[#parts + 1] = Part(tab) end
        if #parts == 0 then return end
        local merged = #parts > 1
        local page = { id = spec.id or parts[1].id, parts = parts, section = section,
            name = spec.name or parts[1].name, desc = merged and spec.desc or parts[1].desc }
        if header then
            entries[#entries + 1] = { header = header }
            header = nil
        end
        entries[#entries + 1] = page
    end
    for _, spec in ipairs(NAV) do
        if spec.header then header, section = spec.header, spec.header else Add(spec) end
    end
    for _, page in ipairs(Sorted(options.args)) do
        if not listed[page.key] then Add({ page.key }) end
    end
    return entries
end

local navButtons, navHeaders = {}, {}
local function NavButton(i)
    if navButtons[i] then return navButtons[i] end
    local button = CreateFrame("Button", nil, navList)
    button:SetHeight(24)
    RowArt(button)
    button.label = button:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    button.label:SetPoint("LEFT", 12, 0)
    button.label:SetPoint("RIGHT", -8, 0)
    button.label:SetJustifyH("LEFT")
    button.label:SetWordWrap(false)
    -- While searching, how many of the page's settings match.
    button.count = button:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
    button.count:SetPoint("RIGHT", -8, 0)
    Tooltip(button, button)
    button:SetScript("OnClick", function(self)
        PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
        selected = self.id
        scroll:SetVerticalScroll(0)
        if search:GetText() ~= "" then
            search:SetText("") -- its OnTextChanged renders
        else
            Render()
        end
    end)
    navButtons[i] = button
    return button
end

function Render()
    local entries = Entries()
    local pages, current = {}, nil
    for _, entry in ipairs(entries) do
        if not entry.header then
            pages[#pages + 1] = entry
            if entry.id == selected or not current then current = entry end
        end
    end
    selected = current.id

    -- While searching, the matches: a block per card of each page, headed by
    -- where it lives, and how many each page has (`counts`, by page id).
    local items, counts = {}, {}
    if query then
        for _, page in ipairs(pages) do
            local n = 0
            for _, part in ipairs(page.parts) do
                local block
                for _, row in ipairs(PartItems(part, query, {})) do
                    if row.card then
                        local crumbs = { page.name }
                        -- A split part's tabs are its cards, named next.
                        if #page.parts > 1 and not part.split and part.name ~= page.name then crumbs[#crumbs + 1] = part.name end
                        if row.card ~= "" and row.card ~= crumbs[#crumbs] then crumbs[#crumbs + 1] = row.card end
                        block = { result = table.concat(crumbs, " > "), section = page.section, paths = {} }
                        items[#items + 1] = block
                        items[#items + 1] = { card = "" }
                    else
                        items[#items + 1] = row
                        if row.option or row.cvar then
                            n = n + 1
                            if row.path then
                                block.paths[#block.paths + 1] = row.path
                                row.open = row.option ~= nil and block.result
                            end
                        end
                    end
                end
            end
            counts[page.id] = n
        end
    end

    -- `top` is where the selected row starts, or the header above it when it
    -- is the first of its section; `under` is that header's top.
    local y, buttons, headers, top, bottom, under = 0, 0, 0, 0, 0, nil
    for _, entry in ipairs(entries) do
        if entry.header then
            under = y
            headers = headers + 1
            local header = navHeaders[headers] or navList:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
            navHeaders[headers] = header
            y = y + (headers > 1 and 8 or 2)
            header:ClearAllPoints()
            header:SetPoint("TOPLEFT", 12, -y)
            header:SetText(entry.header:upper())
            header:Show()
            y = y + 16
        else
            buttons = buttons + 1
            local button = NavButton(buttons)
            local active = not query and entry == current
            if entry == current then top, bottom = under or y, y + 24 end
            under = nil
            button.id = entry.id
            button:ClearAllPoints()
            button:SetPoint("TOPLEFT", 4, -y)
            button:SetPoint("TOPRIGHT", -4, -y)
            button.label:SetText(entry.name)
            button.label:SetFontObject(active and "GameFontHighlight" or "GameFontNormal")
            local count = counts[entry.id] or 0
            button.count:SetText(count > 0 and count or "")
            button.count:SetShown(count > 0)
            button.label:SetPoint("RIGHT", count > 0 and -28 or -8, 0)
            button.selected:SetShown(active)
            -- Grey only while every one of the page's features is off; a part
            -- with no switch reads as on.
            local lit = false
            for _, part in ipairs(entry.parts) do
                local on = Lit(part)
                if on == nil then lit = nil break end
                lit = lit or on
            end
            NameState(button, entry.name, active, lit)
            button:Show()
            y = y + 24
        end
    end
    for i = buttons + 1, #navButtons do navButtons[i]:Hide() end
    for i = headers + 1, #navHeaders do navHeaders[i]:Hide() end
    navList:SetHeight(y + 4)
    -- The list scrolls once it outgrows the window; a page opened from
    -- elsewhere scrolls into view, next frame, once the list's range is known.
    if revealed ~= current.id then
        revealed = current.id
        C_Timer.After(0, function() Reveal(top, bottom) end)
    end

    if not query then
        -- The selected page: its title, its own switch, the tab row when it
        -- has two or more tabs, and the selected tab.
        local tabs, top = Tabs(current)
        local tab = tabs[1]
        for _, t in ipairs(tabs) do
            if t.name == tabOf[current.id] then tab = t end
        end
        -- Defaults lights up while any setting on any of its tabs has changed.
        local resettable = false
        for _, t in ipairs(tabs) do
            for _, row in ipairs(t.items) do resettable = resettable or Changed(row) ~= nil end
        end
        for _, row in ipairs(top) do resettable = resettable or Changed(row) ~= nil end
        items[1] = { title = current.name, desc = current.desc, page = current, resettable = resettable }
        for _, row in ipairs(top) do items[#items + 1] = row end
        if #tabs > 1 then items[#items + 1] = { tabs = tabs, selected = tab.name, select = SelectTab } end
        for _, row in ipairs(tab.items) do items[#items + 1] = row end
    end
    if #items == 0 then
        items[1] = { option = { type = "description", fontSize = "medium", name = "No settings match \"" .. query .. "\"." } }
    end
    Layout(items)
    -- Opened from a search result: scroll its first setting into view once
    -- the range is known.
    if focus and focus.first and rowTops[focus.first] then
        local y = rowTops[focus.first]
        focus.first = nil
        C_Timer.After(0, function()
            scroll:SetVerticalScroll(math.max(0, math.min(y - 40, scroll:GetVerticalScrollRange() or 0)))
        end)
    end
end

-- The TOC version. Clients have C_AddOns.GetAddOnMetadata, the older global,
-- or both; try each with this addon's folder name, then the usual one.
local ADDON_NAME = ...
function ScarletUI.AddOnVersion()
    local lookups = { C_AddOns and C_AddOns.GetAddOnMetadata, GetAddOnMetadata }
    for _, name in ipairs({ ADDON_NAME, "ScarletUI" }) do
        for i = 1, 2 do
            local get = lookups[i]
            if type(name) == "string" and get then
                local ok, v = pcall(get, name, "Version")
                if ok and type(v) == "string" and v ~= "" then return v end
            end
        end
    end
end

-- A scroll frame in `parent` and its scroll child. Its bar, and the mouse
-- wheel, work only while the child overflows; `onBar(shown, scroller, child)`
-- hears each time that is settled. ScrollFrameTemplate has the thin modern
-- bar; older clients lack it.
local function Scroller(parent, onBar)
    local ok, scroller = pcall(CreateFrame, "ScrollFrame", nil, parent, "ScrollFrameTemplate")
    if not ok then scroller = CreateFrame("ScrollFrame", nil, parent, "UIPanelScrollFrameTemplate") end
    local child = CreateFrame("Frame", nil, scroller)
    scroller:SetScrollChild(child)
    local function Settle(range)
        local bar = range >= 1
        if type(scroller.ScrollBar) == "table" then scroller.ScrollBar:SetShown(bar) end
        scroller:EnableMouseWheel(bar)
        if onBar then onBar(bar, scroller, child) end
    end
    scroller:HookScript("OnScrollRangeChanged", function(self, _, range)
        Settle(range or self:GetVerticalScrollRange())
    end)
    -- The template shows its bar on load, and OnScrollRangeChanged fires only
    -- when the range changes: a child that fits from the start never fires it.
    -- So start hidden, as for a range of 0; growing past the view fires it.
    Settle(0)
    return scroller, child
end
ScarletUI.CreateScroller = Scroller -- the What's new window's too

local function Build()
    frame = CreateFrame("Frame", "ScarletUISettings", UIParent, "PortraitFrameTemplate")
    frame:SetSize(820, 540)
    frame:SetPoint("CENTER")
    frame:SetFrameStrata("HIGH")
    frame:SetToplevel(true)
    frame:SetClampedToScreen(true)
    frame:EnableMouse(true)
    frame:SetMovable(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
    frame:Hide()
    tinsert(UISpecialFrames, "ScarletUISettings") -- Escape closes it
    -- The template's X calls HideUIPanel, which refuses addon code in combat.
    if frame.CloseButton then frame.CloseButton:SetScript("OnClick", function() frame:Hide() end) end

    if frame.SetTitle then frame:SetTitle("Scarlet UI") else frame.TitleText:SetText("Scarlet UI") end
    -- The version sits at the right of the search row, level with the search
    -- box and right-aligned with the content panel. It is on its own child
    -- frame, raised above the template's border and title bar.
    local version = ScarletUI.AddOnVersion()
    if version then
        local holder = CreateFrame("Frame", nil, frame)
        holder:SetAllPoints()
        holder:SetFrameLevel(frame:GetFrameLevel() + 20)
        local text = holder:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        text:SetPoint("RIGHT", frame, "TOPRIGHT", -12, -43)
        text:SetJustifyH("RIGHT")
        text:SetTextColor(0.6, 0.6, 0.6)
        text:SetText("v" .. version)
    end
    if frame.SetPortraitToAsset then frame:SetPortraitToAsset(ICON) else SetPortraitToTexture(frame.portrait, ICON) end

    search = CreateFrame("EditBox", nil, frame, "SearchBoxTemplate")
    search:SetSize(200, 20)
    search:SetPoint("TOPLEFT", 72, -33)
    search:HookScript("OnTextChanged", function(self)
        local text = self:GetText():lower()
        query = text ~= "" and text or nil
        scroll:SetVerticalScroll(0)
        Render()
    end)

    local nav = CreateFrame("Frame", nil, frame, "InsetFrameTemplate")
    nav:SetPoint("TOPLEFT", 8, -62)
    nav:SetPoint("BOTTOMLEFT", 8, 8)
    nav:SetWidth(NAV_WIDTH)
    -- The page list scrolls inside its panel; its bar takes room at the right
    -- only while it shows.
    navScroll, navList = Scroller(nav, function(bar, scroller, child)
        scroller:SetPoint("BOTTOMRIGHT", bar and -24 or 0, 4)
        child:SetWidth(NAV_WIDTH - (bar and 24 or 0))
    end)
    navScroll:SetPoint("TOPLEFT", 0, -6)
    navList:SetHeight(1)

    local pane = CreateFrame("Frame", nil, frame, "InsetFrameTemplate")
    pane:SetPoint("TOPLEFT", nav, "TOPRIGHT", 4, 0)
    pane:SetPoint("BOTTOMRIGHT", -8, 8)

    scroll, content = Scroller(pane)
    scroll:SetPoint("TOPLEFT", 12, -8)
    scroll:SetPoint("BOTTOMRIGHT", -28, 8)
    content:SetSize(WIDTH, 1)

    -- The Reload Now bar at the foot of the settings (see ShowReloadBar).
    reloadBar = CreateFrame("Frame", nil, pane)
    reloadBar.height = 34
    reloadBar:SetHeight(reloadBar.height)
    reloadBar:SetPoint("BOTTOMLEFT", 3, 3)
    reloadBar:SetPoint("BOTTOMRIGHT", -3, 3)
    reloadBar:SetFrameLevel(pane:GetFrameLevel() + 10)
    local wash = reloadBar:CreateTexture(nil, "BACKGROUND")
    wash:SetAllPoints()
    wash:SetColorTexture(0.35, 0.06, 0.03, 0.9)
    local edge = reloadBar:CreateTexture(nil, "ARTWORK")
    edge:SetColorTexture(0.75, 0.2, 0.15, 0.8)
    edge:SetHeight(1)
    edge:SetPoint("TOPLEFT")
    edge:SetPoint("TOPRIGHT")
    local reload = CreateFrame("Button", nil, reloadBar, "UIPanelButtonTemplate")
    reload:SetSize(120, 22)
    reload:SetPoint("RIGHT", -8, 0)
    reload:SetText("Reload Now")
    reload:SetScript("OnClick", function() ReloadUI() end)
    reloadBar.button = reload
    reloadBar.text = reloadBar:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    reloadBar.text:SetPoint("LEFT", 12, 0)
    reloadBar.text:SetPoint("RIGHT", reload, "LEFT", -8, 0)
    reloadBar.text:SetJustifyH("LEFT")
    reloadBar.text:SetWordWrap(false)
    reloadBar:Hide()

    frame:SetScript("OnShow", function()
        PlaySound(SOUNDKIT.IG_CHARACTER_INFO_OPEN)
        revealed = nil
        UpdateReloadBar()
        Render()
    end)
    frame:SetScript("OnHide", function() PlaySound(SOUNDKIT.IG_CHARACTER_INFO_CLOSE) end)
    -- Combat changes which settings are disabled.
    frame:RegisterEvent("PLAYER_REGEN_DISABLED")
    frame:RegisterEvent("PLAYER_REGEN_ENABLED")
    frame:SetScript("OnEvent", function() ScarletUI:RefreshSettings() end)
    -- Modules already announce changes to AceConfig; listen to the same call.
    LibStub("AceConfigRegistry-3.0").RegisterCallback(frame, "ConfigTableChange", function(_, app)
        if app == "ScarletUI" then ScarletUI:RefreshSettings() end
    end)
end

-- `show` forces it open or closed; nil toggles.
function ScarletUI:ToggleSettingsFrame(show)
    if not frame then Build() end
    if show == nil then show = not frame:IsShown() end
    frame:SetShown(show)
end

-- Links from elsewhere (the welcome window) name an option group by its path
-- in Options().args, never a NAV position, so they survive pages being
-- regrouped: the page is whichever one shows that group, a group inside it,
-- or the group holding it. Nil (and false) when no page shows it on this client.
-- Also returns the part (tab) of the page showing it, the group when the
-- part shows exactly that one, and the path the part shows it under.
local function FindPage(path)
    for _, entry in ipairs(Entries()) do
        for _, part in ipairs(entry.parts or {}) do
            for i, shown in ipairs(part.paths) do
                if shown == path or shown:sub(1, #path + 1) == path .. "." or path:sub(1, #shown + 1) == shown .. "." then
                    return entry, part, shown == path and part.groups[i] or nil, shown
                end
            end
        end
    end
end

-- Where a link lands: its page, the tab it opens there, and the link's label.
-- A split part opens on the card holding the path, else its first; a merged
-- page on the part's tab. The label is the group's own name where it is one
-- card of several ("Edit Mode Profile" on Layout), the tab it opens on a page
-- with tabs ("Cheapest Item" on Bags & Bank), else the page's name.
local function Target(path)
    local page, part, group, shown = FindPage(path)
    if not page then return page end
    local key = #path > #shown and path:sub(#shown + 2):match("^[^.]+")
    local card = part.split and key and Resolve(ScarletUI:Options(), shown .. "." .. key)
    if card and card.type ~= "group" then card = nil end
    local tab = card and Value(card, "name") or part.name
    local name = group and #part.groups > 1 and Value(group, "name")
    if not name or name == "" then
        name = (card or #page.parts > 1 and not part.split) and tab or page.name
    end
    return page, tab, name
end

function ScarletUI:SettingsLinkName(path)
    local page, _, name = Target(path)
    return page and name
end

-- `flash`, a list of option paths (a search result's), lights those rows for a
-- moment; the page scrolls to `path`'s row.
function ScarletUI:OpenSettingsPage(path, flash)
    local page, tab = Target(path)
    if not page then return false end
    if not frame then Build() end
    focus = nil
    if flash then
        local paths = {}
        for _, p in ipairs(flash) do paths[p] = true end
        local mine = { paths = paths, first = path }
        focus = mine
        C_Timer.After(1.5, function()
            if focus == mine then
                focus = nil
                ScarletUI:RefreshSettings()
            end
        end)
    end
    selected = page.id
    tabOf[page.id] = tab
    if search:GetText() ~= "" then search:SetText("") end
    query = nil -- (SetText reports the change; clear it here all the same)
    scroll:SetVerticalScroll(0)
    if frame:IsShown() then Render() else frame:Show() end
    frame:Raise()
    return true
end

-- The settings window (/sui). The settings themselves still come from
-- ScarletUI:Options(), so each is defined once, but the window has its own
-- navigation and layout: pages grouped by NAV, tabs on a page that holds
-- several features or sections, a card per option group, and one setting per
-- row with its control at the right. It is built from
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

-- Left-hand navigation. An entry lists the option groups (paths into
-- ScarletUI:Options().args) shown on that page; with several, each becomes a
-- card. `name` and `desc` default to the first group's. Top-level pages
-- missing from here are appended, so a new page is never lost. `master` marks
-- a page whose groups have no switch of their own; it gets one made of its
-- settings (see SetSettingsPageEnabled). AceConfig rejects unknown option
-- keys, so layout hints like these belong here, not in the options table.
--
-- An entry with `tabs` merges such entries into one page, a tab each (`id`,
-- `name` and `desc` are the merged page's), keeping each one's switch,
-- description and cards; `split` makes an entry's cards tabs of their own
-- instead. A page left with one entry on a client is just that entry; one
-- left with none is gone. A page of one entry has its cards as tabs.
local NAV = {
    { header = "Display" },
    { name = "Interface", tabs = {
        { "generalSettings.interface", master = true, split = true,
            desc = "Additions to the experience bar, mana bar, swing timer, map, tooltips, and loot frames." },
        { "statDisplaySettings" },
    }, desc = "Additions to the experience bar, mana bar, swing timer, map, tooltips, and loot frames, and your stats on screen." },
    { "actionBarTogglesSettings", master = true },
    { "chatModuleSettings" },
    { "nameplatesModuleSettings" },
    { "raidFramesSettings" },
    { header = "Items" },
    { id = "items", name = "Items", tabs = {
        { "generalSettings.itemLevel", master = true, desc = "Show item levels and enchants on equipment and in bags." },
        { "bagModuleSettings", master = true },
        { "bankCacheSettings" },
        { "auctionSettings", master = true },
    }, desc = "Item levels, bags, your characters' items, and auction prices." },
    { header = "Gameplay" },
    { id = "gameplay", name = "Gameplay", tabs = {
        { "generalSettings.tracking", master = true, desc = "Keep gathering tracking on and share minimap tracking across characters." },
        { "fishingSettings" },
        { "remindersSettings", master = true },
        { "gimmicksSettings", master = true },
    }, desc = "Minimap tracking, fishing, reminders, and a few things just for fun." },
    { "betterLFGSettings" },
    { header = "Setup" },
    { "editModeSettings", "generalSettings.shortcuts", "generalSettings.reset", name = "General",
        desc = "Scarlet UI's Edit Mode layout, ways to open these settings, and restoring defaults." },
    { "CVarModuleSettings" },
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

local function Section(state, name)
    local last = state.queue[#state.queue]
    if last and last.header then state.queue[#state.queue] = nil end
    state.queue[#state.queue + 1] = { header = name }
end

local function Collect(state, group, disabled, card)
    local args = group.args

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
                    disabled = disabled,
                })
            end
            n = n + 1
        end
        return
    end

    for _, option in ipairs(Sorted(args)) do
        if not Value(option, "hidden") then
            local off = disabled or Value(option, "disabled") or false
            if option.type == "group" then
                local name = Value(option, "name") or ""
                if card == "" then
                    -- A child of an untitled card is a card of its own...
                    state.queue = { { card = name } }
                    Collect(state, option, off, name)
                    state.queue = { { card = "" } }
                else
                    -- ...and below that, a section of its parent's card.
                    local before, count = { unpack(state.queue) }, #state.items
                    if name ~= "" then Section(state, name) end
                    Collect(state, option, off, card)
                    -- Settings after it are set apart from the section by a rule.
                    if #state.items > count then state.queue = { { header = "" } } else state.queue = before end
                end
            elseif option.type == "header" then
                Section(state, Value(option, "name") or "")
            elseif not state.text or Matches(option, state.text) then
                Add(state, { option = option, disabled = off })
            end
        end
    end
end

-- Flattens a group into the rows to draw. { card = title } opens a card ("" for
-- an untitled one), { header = title } a section within it ("" for a plain
-- rule), and { option, disabled } is a setting; cards and sections are only
-- added ahead of a visible setting. The group's own settings form the card
-- named `card`. With an untitled card, each child group gets a card of its
-- own; inside a titled card, child groups and `header` options are sections.
-- `text` (lowercase) keeps only settings whose name or description contain it.
function ScarletUI:CollectSettings(group, text, items, disabled, card)
    local state = { items = items or {}, text = text, queue = { { card = card or "" } } }
    Collect(state, group, disabled or Value(group, "disabled") or false, card or "")
    return state.items
end

-- A page's rows: one card per group when it shows several.
local function PageItems(page, text, disabled, items)
    items = items or {}
    for _, group in ipairs(page.groups) do
        ScarletUI:CollectSettings(group, text, items, disabled, #page.groups > 1 and Value(group, "name") or "")
    end
    return items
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
    if option.set then option.set(nil, ...) end
    ScarletUI:RefreshSettings()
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
local function Tooltip(control, tip)
    control:SetScript("OnEnter", function(self)
        if not tip.note and (not tip.desc or tip.desc == "") then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if tip.note then
            GameTooltip:SetText(tip.note, 1, 1, 1)
        else
            GameTooltip:SetText(tip.name, 1, 0.82, 0)
            GameTooltip:AddLine(tip.desc, 1, 1, 1, true)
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
    Tooltip(w, w)
    function w:Base(item)
        local option = item.option
        local name, desc = Value(option, "name") or "", Value(option, "desc")
        if name == "" then name, desc = desc or "", nil end
        local short = desc and (desc:match("^(.-[%.!])%s+[%u%(]") or desc)
        self.option, self.disabled = option, item.disabled
        self.name, self.desc = name, desc ~= short and desc or nil
        -- A page's on/off switch stands out from its settings.
        self.label:SetFontObject(item.disabled and "GameFontDisable" or item.master and "GameFontNormal" or "GameFontHighlight")
        self.label:SetText(name)
        self.sub:SetText(short or "")
        self.sub:SetAlpha(item.disabled and 0.5 or 1)
        self.height = short and self.sub:GetStringHeight() + 34 or 30
    end
    return w
end

function Widgets.title(parent)
    local w = CreateFrame("Frame", nil, parent)
    local name = w:CreateFontString(nil, "ARTWORK", "GameFontNormalHuge")
    name:SetPoint("TOPLEFT", 2, -6)
    local desc = w:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    desc:SetPoint("TOPLEFT", name, "BOTTOMLEFT", 0, -4)
    desc:SetPoint("RIGHT", -8, 0)
    desc:SetJustifyH("LEFT")
    function w:Apply(item)
        name:SetText(item.title)
        desc:SetText(item.desc or "")
        self.height = 38 + (item.desc and desc:GetStringHeight() + 4 or 0)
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
                -- the others sit on it. All stand above the panel (one level
                -- over the row), the front row in front.
                button:SetPoint("TOPLEFT", x, -((r - 1) * TAB_PITCH + (active and TAB_DROP or 0)))
                button:SetFrameLevel(self:GetFrameLevel() + r + 1)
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
        w.option.func()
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

local backgrounds = {}

-- The panel a tab's settings sit in, from the tab row down past its last row,
-- framed as the page list and this pane are (InsetFrameTemplate): its
-- NineSlice layout's eight pieces, taken from the texture templates of the
-- same names that every client's SharedUIPanelTemplates.xml defines (atlases
-- on Retail and Forever, UI-Frame files on Classic). They hold no scripts.
-- The pieces sit on a frame one level over the rows, so a card's title bar
-- runs under the sides; the fill, a card's, sits under the rows. A client
-- missing a piece shows the fill alone.
local panel, panelFill
local function Panel()
    if panel then return panel end
    panel = CreateFrame("Frame", nil, content)
    local function Piece(template)
        local ok, texture = pcall(panel.CreateTexture, panel, nil, "BORDER", template)
        return ok and texture or panel:CreateTexture(nil, "BORDER")
    end
    local tl, tr = Piece("UI-Frame-InnerTopLeft"), Piece("UI-Frame-InnerTopRight")
    local bl, br = Piece("UI-Frame-InnerBotLeftCorner"), Piece("UI-Frame-InnerBotRight")
    tl:SetPoint("TOPLEFT")
    tr:SetPoint("TOPRIGHT")
    bl:SetPoint("BOTTOMLEFT", 0, -1)  -- the layout's own offsets
    br:SetPoint("BOTTOMRIGHT", 0, -1)
    local top, bottom = Piece("_UI-Frame-InnerTopTile"), Piece("_UI-Frame-InnerBotTile")
    top:SetPoint("TOPLEFT", tl, "TOPRIGHT")
    top:SetPoint("TOPRIGHT", tr, "TOPLEFT")
    bottom:SetPoint("BOTTOMLEFT", bl, "BOTTOMRIGHT")
    bottom:SetPoint("BOTTOMRIGHT", br, "BOTTOMLEFT")
    local left, right = Piece("!UI-Frame-InnerLeftTile"), Piece("!UI-Frame-InnerRightTile")
    left:SetPoint("TOPLEFT", tl, "BOTTOMLEFT")
    left:SetPoint("BOTTOMLEFT", bl, "TOPLEFT")
    right:SetPoint("TOPRIGHT", tr, "BOTTOMRIGHT")
    right:SetPoint("BOTTOMRIGHT", br, "TOPRIGHT")
    panelFill = content:CreateTexture(nil, "BACKGROUND")
    panelFill:SetColorTexture(0, 0, 0, 0.3)
    panelFill:SetAllPoints(panel)
    return panel
end

-- Widgets still in use stay shown: hiding one mid-drag ends the drag, so a
-- slider moved one step per drag.
local function Layout(items)
    for kind in pairs(pools) do used[kind] = 0 end
    for _, background in ipairs(backgrounds) do background:Hide() end
    if panel then
        panel:Hide()
        panelFill:Hide()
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
        local kind = item.title and "title" or item.tabs and "tabs" or item.card and "card" or item.header and "header"
            or item.cvar and "cvar" or item.option.type
        -- The page's switch above the tab row stands apart from it, so the
        -- tabs read as the top of the settings under them.
        if item.tabs and cardTop then
            CloseCard()
            y = y + TAB_LEAD
        end
        if item.title or item.card then CloseCard() end
        if item.card == "" then
            cardTop, y = y, y + 4
        elseif Widgets[kind] then
            local widget = Acquire(kind)
            widget:SetWidth(WIDTH)
            widget:Apply(item)
            if widget.height > 0 then
                widget:SetHeight(widget.height)
                widget:ClearAllPoints()
                widget:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
                y = y + widget.height
            else
                widget:Hide()
            end
            if item.card then cardTop = y end
            -- The tab's panel starts where the front row's unselected tabs
            -- stand; the selected tab's foot covers its top edge.
            if item.tabs then
                panelTop = y - TAB_DROP
                Panel():SetFrameLevel(widget:GetFrameLevel() + 1)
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
        panel:ClearAllPoints()
        panel:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -panelTop)
        panel:SetSize(WIDTH, bottom - panelTop)
        panel:Show()
        panelFill:Show()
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

-- A part's feature state by its switch (true or false), nil without one.
local function Lit(part)
    if part.master then return ScarletUI:IsSettingsPageEnabled(part.id) end
    local switch = part.groups[1].args.enabled
    if switch then return switch.get() and true or false end
end

-- A part's rows: its switch (made for a `master` part), then its settings,
-- `text` keeping those that match.
local function PartItems(part, text, items)
    local off = part.master and not ScarletUI:IsSettingsPageEnabled(part.id)
    if part.master and not text then
        items[#items + 1] = { card = "" }
        items[#items + 1] = {
            master = true,
            -- A page whose group is disabled (Auction Prices without Auctionator) has no switch to flip.
            disabled = ScarletUI:InCombat() or Value(part.groups[1], "disabled") or false,
            option = {
                type = "toggle",
                name = "Enable " .. part.name,
                desc = "Turn this off to switch off everything in " .. part.name .. ". Turning it back on restores the settings you had.",
                get = function() return not off end,
                set = function(_, value) ScarletUI:SetSettingsPageEnabled(part, value) end,
            },
        }
    end
    local first = #items + 1
    PageItems(part, text, off, items)
    -- Other parts have their own switch among their settings.
    local switch = not part.master and part.groups[1].args.enabled
    for i = first, #items do
        if switch and items[i].option == switch then items[i].master = true end
    end
    return items
end

-- A page's tabs: { name, items, lit }, and the rows shown once above them. A
-- merged page has a tab per part, led by its description, its name showing
-- its switch; a part of its own, or one marked `split`, has a tab per card,
-- its switch above the tab row. On a merged page that switch's description
-- names the other parts, which it doesn't govern.
local function Tabs(page)
    local tabs, top, merged = {}, {}, #page.parts > 1
    for _, part in ipairs(page.parts) do
        local rows = PartItems(part, nil, {})
        local head, sections = SplitTabs(rows)
        if (part.split or not merged) and #sections > 1 then
            for _, row in ipairs(head) do
                if merged and part.master and row.master then
                    local others = {}
                    for _, other in ipairs(page.parts) do
                        if other ~= part then others[#others + 1] = other.name end
                    end
                    local last = table.remove(others)
                    others = #others > 0 and table.concat(others, ", ") .. " and " .. last or last
                    row.option.desc = "Turn this off to switch off everything in " .. part.name .. " except " .. others
                        .. ". Turning it back on restores the settings you had."
                end
                top[#top + 1] = row
            end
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
    local entries, listed, header = {}, {}, nil
    -- A page's `parts`: one per NAV entry it shows (see NAV), each with the
    -- groups and paths this client has.
    local function Part(spec)
        local part = { id = spec[1], master = spec.master, split = spec.split, groups = {}, paths = {} }
        for _, path in ipairs(spec) do
            listed[path:match("^[^.]+")] = true
            local group = Resolve(options, path)
            if group and not Value(group, "hidden") then
                part.groups[#part.groups + 1] = group
                part.paths[#part.paths + 1] = path
            end
        end
        local first = part.groups[1]
        if not first then return end
        part.name = spec.name or Value(first, "name")
        part.desc = spec.desc or Value(first, "desc")
        return part
    end
    local function Add(spec)
        local parts = {}
        for _, tab in ipairs(spec.tabs or { spec }) do parts[#parts + 1] = Part(tab) end
        if #parts == 0 then return end
        local merged = #parts > 1
        local page = { id = spec.id or parts[1].id, parts = parts,
            name = merged and spec.name or parts[1].name, desc = merged and spec.desc or parts[1].desc }
        if header then
            entries[#entries + 1] = { header = header }
            header = nil
        end
        entries[#entries + 1] = page
    end
    for _, spec in ipairs(NAV) do
        if spec.header then header = spec.header else Add(spec) end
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
            button.selected:SetShown(active)
            -- Grey only while every one of the page's features is off.
            local lit
            for _, part in ipairs(entry.parts) do
                local on = Lit(part)
                if on ~= nil then lit = lit or on end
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

    local items = {}
    if query then
        -- A search lists every match on every page, untabbed: a block per
        -- page, or per tab of a merged page.
        for _, page in ipairs(pages) do
            for _, part in ipairs(page.parts) do
                local title = #items + 1
                items[title] = { title = part.name, desc = part.desc }
                PartItems(part, query, items)
                if #items == title then items[title] = nil end
            end
        end
    else
        -- The selected page: its title, its own switch, the tab row when it
        -- has two or more tabs, and the selected tab.
        local tabs, top = Tabs(current)
        local tab = tabs[1]
        for _, t in ipairs(tabs) do
            if t.name == tabOf[current.id] then tab = t end
        end
        items[1] = { title = current.name, desc = current.desc }
        for _, row in ipairs(top) do items[#items + 1] = row end
        if #tabs > 1 then items[#items + 1] = { tabs = tabs, selected = tab.name, select = SelectTab } end
        for _, row in ipairs(tab.items) do items[#items + 1] = row end
    end
    if #items == 0 then
        items[1] = { option = { type = "description", fontSize = "medium", name = "No settings match \"" .. query .. "\"." } }
    end
    Layout(items)
end

-- The TOC version. Clients have C_AddOns.GetAddOnMetadata, the older global,
-- or both; try each with this addon's folder name, then the usual one.
local ADDON_NAME = ...
local function AddOnVersion()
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
    local version = AddOnVersion()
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

    frame:SetScript("OnShow", function()
        PlaySound(SOUNDKIT.IG_CHARACTER_INFO_OPEN)
        revealed = nil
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

-- A link's label: the group's own name where it is one card of several
-- ("Edit Mode Profile" on General), the tab's on a merged page ("Bags" on
-- Items), else the page's name.
function ScarletUI:SettingsLinkName(path)
    local page, part, group = FindPage(path)
    if not page then return page end
    return group and #part.groups > 1 and Value(group, "name") or #page.parts > 1 and part.name or page.name
end

function ScarletUI:OpenSettingsPage(path)
    local page, part, _, shown = FindPage(path)
    if not page then return false end
    if not frame then Build() end
    selected = page.id
    -- It opens on the tab showing the path: on a merged page, its part's; where
    -- cards are tabs, the card holding it (one of the part's groups, or a group
    -- in its only one), or else the first.
    local options, key = ScarletUI:Options(), #path > #shown and path:sub(#shown + 2):match("^[^.]+")
    local card = #part.groups > 1 and #path >= #shown and Resolve(options, shown) or key and Resolve(options, shown .. "." .. key)
    tabOf[page.id] = (part.split or #page.parts == 1) and card and Value(card, "name") or part.name
    if search:GetText() ~= "" then search:SetText("") end
    scroll:SetVerticalScroll(0)
    if frame:IsShown() then Render() else frame:Show() end
    frame:Raise()
    return true
end

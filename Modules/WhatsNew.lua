-- What's new (/sui whatsnew). After an update, the first login or /reload shows
-- what changed since the version this account last saw (db.global.whatsNewSeen,
-- no AceDB default), newest first, once per account: a moment after the
-- loading screen, and out of combat. Only versions in NOTES count, so a
-- release without an entry shows nothing. A fresh install gets the welcome
-- window instead and only records the version; an older install still
-- answering the CVar popup waits for a later login. db.global.whatsNew turns
-- the automatic window off; /sui whatsnew and the button in /sui open it
-- anyway, with every entry. Plain frames only, built like the welcome window.

-- One entry per release a player would notice, newest first: a few short
-- lines written for players. tools/release.py warns when the version it
-- releases has none. An entry about a setting names its settings page
-- (`page`, an option group path, as in SURPRISES) and gets a button that opens
-- it, beside its first line; a line about another setting can be
-- `{ "text", page = path }` instead. Where this client lacks the page the line
-- shows without a button, so the text names the setting, not /sui.
local NOTES = {
    { version = "1.66.0", page = "generalSettings.interface.talents", lines = {
        "Talent Build: points in the same talent share one row, which counts down as you spend them.",
        "Talent Build: one gold + marks the talent that takes your next point, in place of the numbers.",
    } },
    { version = "1.65.0", lines = {
        "Craft Profit: a bar over the Level route says your next step, with a button that does it.",
        "Craft Profit: Level route and Profits are tabs, and Cheap and Fast show their costs side by side.",
        "Craft Profit now lives only in the profession window, as its tab; /cp is gone.",
    } },
    { version = "1.64.0", page = "generalSettings.moveFrames", lines = {
        "Edit Mode now moves Scarlet UI's loot rolls, reminders, fishing panel and stat display: drag their red boxes, right-click one to put it back.",
    } },
    { version = "1.63.1", page = "generalSettings.itemLevel", lines = {
        "No enchant now waits until you're high enough level to enchant that slot.",
        { "The cheapest item is outlined only when 4 or fewer bag slots are free.", page = "bagModuleSettings.highlightSettings" },
        { "Only While Swinging is now one switch for all three swing timer bars.", page = "generalSettings.interface.combat" },
        "Minimap button menu: the entry under the mouse keeps its text.",
    } },
    { version = "1.63.0", lines = { "Right-click the minimap button for a menu of Scarlet UI's windows: characters, settings, Edit Mode and more." } },
    { version = "1.62.0", page = "remindersSettings", lines = { "Hide in Towns and Inns: reminder icons stay hidden in cities and inns, except around a ready check." } },
    { version = "1.61.0", page = "generalSettings.interface.leveling", lines = { "Moonwells for Mooncloth now show as pins on the world map." } },
    { version = "1.60.5", lines = { "Craft Profit: the Level route no longer tells you to learn a recipe you already know." } },
    { version = "1.60.4", lines = { "Smoother frames on bag changes, bank opening and buff reminders with full bags." } },
    { version = "1.60.3", lines = { "Craft Profit: the Level route's shopping list no longer overbuys; what you bought gets used." } },
    { version = "1.60.2", lines = { "Shorter What's new notes and welcome window, quicker to read." } },
    { version = "1.60.1", lines = { "The reminder bar now shows Flask first, then Weapon, Food and Elixir." } },
    { version = "1.60.0", page = "generalSettings.interface.talents", lines = { "Talent Build: the list beside the talent window shows every step left and scrolls." } },
    { version = "1.59.0", lines = { "Craft Profit: the Level route can be Cheap (lowest cost) or Fast (fewest crafts)." } },
    { version = "1.58.0", lines = { "Craft Profit: click a Level route step, or Next action, to open that recipe." } },
    { version = "1.57.1", lines = { "Craft Profit: the Level route skips recipes whose materials nobody sells." } },
    { version = "1.57.0", lines = { "Craft Profit: send the Level route's shopping list to Auctionator in one click." } },
    { version = "1.56.0", lines = { "Craft Profit: the Level route uses the materials already in your bags and bank." } },
    { version = "1.55.2", lines = { "Craft Profit: Next action now crafts your next step when you have the materials." } },
    { version = "1.55.1", lines = { "Booty Bay Broker support removed; prices come from Auctionator. New professions join Craft Profit instantly." } },
    { version = "1.55.0", page = "generalSettings.interface.combat", lines = { "Hunter Dead Zone now shows your target's range: Melee, Dead zone or Ranged." } },
    { version = "1.54.2", lines = { "Talents: the Respec cost label is gone, since the game rarely shares that price." } },
    { version = "1.54.1", lines = { "Craft Profit: at a rank cap, the Level route starts with training the next rank." } },
    { version = "1.54.0", lines = { "Craft Profit: the Level route now plans past your rank's skill cap." } },
    { version = "1.53.1", lines = { "Craft Profit: a profession you unlearn leaves the list right away." } },
    { version = "1.53.0", lines = { "Craft Profit: a Next action button learns, buys or crafts your next Level route step." } },
    { version = "1.52.0", page = "generalSettings.shortcuts", lines = { "New option Y/N for Yes/No Dialogs: answer game popups with the Y and N keys." } },
    { version = "1.51.0", lines = { "Craft Profit (Forever): the Level route includes trainer recipes you haven't learned yet." } },
    { version = "1.50.5", page = "remindersSettings", lines = { "Low Buff Minutes: short buffs now count as low at a quarter left, not half." } },
    { version = "1.50.4", lines = { "Raid frames no longer stutter when people join or leave the group." } },
    { version = "1.50.3", lines = { "Craftsman's Writ tooltips show the new reputation values: 175, 225 or 300." } },
    { version = "1.50.2", lines = { "Swapping gear or equipping a gear set no longer stutters the game." } },
    { version = "1.50.1", lines = { "Supply crate and writ tooltips no longer flicker while prices load." } },
    { version = "1.50.0", lines = { "Craft Profit (Forever): the Level route knows exactly when recipes turn yellow and grey." } },
    { version = "1.49.4", lines = { "Hovering supply crates and Craftsman's Writs no longer stutters the game." } },
    { version = "1.49.3", lines = { "Settings search: one Open button per group; click a setting's name to jump there." } },
    { version = "1.49.2", page = "generalSettings.itemLevel", lines = { "Forever: character and inspect windows now show necklace enchants, or No enchant in red." } },
    { version = "1.49.1", lines = { "Craft Profit reads a profession's recipes without stuttering." } },
    { version = "1.49.0", lines = { "Settings: search shows each setting's page; new change dots, Defaults buttons and Reload Now bar." } },
    { version = "1.48.0", page = "remindersSettings", lines = { "Low Buff Minutes: food, flask, elixir and weapon icons return when a buff runs low." } },
    { version = "1.47.4", lines = { "Raid frames no longer hitch when you leave combat." } },
    { version = "1.47.3", lines = { "Craft Profit opens without a hitch and stops redrawing while items load." } },
    { version = "1.47.1", lines = { "Craft Profit's Level route and scans no longer cause brief hitches." } },
    { version = "1.46.2", lines = { "Craft Profit: the Count auction sales box is gone; crafts count as vendor sales." } },
    { version = "1.46.1", lines = { "Craft Profit: Level route notes are short lines; hover one for detail." } },
    { version = "1.46.0", page = "generalSettings.addonList", lines = { "CPU by AddOn: a panel beside the AddOn List ranks your add-ons by CPU use." } },
    { version = "1.45.0", lines = { "Craft Profit: a new Level route plans the cheapest way to level a profession." } },
    { version = "1.44.1", lines = { "Craft Profit: Value uses your usual price and marks price spikes in orange." } },
    { version = "1.44.0", lines = { "Craft Profit: a new Return column, and click a column name to sort." } },
    { version = "1.43.3", lines = { "Craft Profit: the profession you pick in its dropdown now stays picked." } },
    { version = "1.43.2", lines = { "Craft Profit: a roomier, centred header." } },
    { version = "1.43.0", lines = { "Settings regrouped under three headers, each feature's options under its own switch. Nothing was reset." } },
    { version = "1.42.3", lines = { "Shorter tooltips and option descriptions." } },
    { version = "1.42.2", lines = { "Gear sets: at the bank, each set gets To Bags and To Bank buttons." } },
    { version = "1.41.0", page = "remindersSettings", lines = { "Flasks get their own reminder icon beside Elixirs, each with its own switch." } },
    { version = "1.40.1", page = "remindersSettings", lines = { "Bar Anchor: pick which end of the reminder bar stays put as icons change." } },
    { version = "1.40.0", page = "generalSettings.interface.talents", lines = { "Talent Build now also takes builds pasted as text from Wowhead's Forever calculator." } },
    { version = "1.39.3", lines = { "Talent Build: Save now closes the popup once your build is saved." } },
    { version = "1.39.2", lines = { "Raid frames (Forever): party frames no longer go missing after joining a party in combat." } },
    { version = "1.39.1", lines = { "Talent Build: the dark background no longer pokes out past the gold border." } },
    { version = "1.39.0", page = "remindersSettings", lines = { "Warlocks: reminder icons create a Healthstone or Soulstone when you have none." } },
    { version = "1.38.2", page = "generalSettings.interface.talents", lines = { "Talent Build: a quieter talent window, with your next talent glowing gold." } },
    { version = "1.38.1", lines = { "Talent Build: Warlock links from Wowhead's Forever calculator now work." } },
    { version = "1.38.0", page = "generalSettings.interface.talents", lines = { "Talent Build Guide: paste a Wowhead Forever build and the talent window highlights it." } },
    { version = "1.37.2", page = "generalSettings.interface.leveling", lines = { "Rested XP Reminder: at login, a small window lists every character with rested XP." } },
    { version = "1.36.0", page = "remindersSettings", lines = { "Mages: reminder icons conjure food and water when you run low." } },
    { version = "1.35.8", page = "bankCacheSettings", lines = { "Offline characters' rested XP now counts the Well Rested legacy talent." } },
    { version = "1.35.7", lines = { "Fixed an error when inspecting some players." } },
    { version = "1.35.6", page = "chatModuleSettings", lines = { "Fixed missing channel messages in dungeons and raids; new chat tabs ask for a reload." } },
    { version = "1.35.5", page = "bagModuleSettings.highlightSettings", lines = { "Highlight Cheapest Item skips reusable items such as sleeping bags." } },
    { version = "1.35.4", lines = { "Better LFG: an All option ticks or clears every excluded class." } },
    { version = "1.35.2", page = "bagModuleSettings.highlightSettings", lines = { "Highlight Cheapest Item skips reagents such as runes, candles and Soul Shards." } },
    { version = "1.35.0", page = "remindersSettings", lines = { "New elixir reminder: drink the elixirs and flasks in your bags with one click." } },
    { version = "1.34.1", lines = { "Notes here about a setting now have a button that opens it." } },
    { version = "1.33.0", page = "remindersSettings", lines = { "New SUI Bandage macro: uses your best bandage on yourself." } },
    { version = "1.32.0", page = "generalSettings.shortcuts", lines = { "This window: see what changed after each update." } },
}

-- Shown above the notes the first time an account sees the window (every
-- install from before it) and whenever it is opened by hand: things Scarlet UI
-- does unasked that a player might blame on another add-on. Each row shows
-- only while its feature is on, and only where this client has its settings
-- page (`page`, an option group path); its button opens that page.
local SURPRISES = {
    {
        page = "generalSettings.interface.combat",
        on = function(self, db)
            return self.UpdateSwingOnlyBars and db.swingOnlyWhileSwinging
        end,
        text = "Swing timer bars are hidden between swings. Untick Only While Swinging.",
    },
    {
        page = "generalSettings.interface.combat",
        on = function(self, db) return self.hunterDeadZoneOverlay and db.hunterDeadZone end,
        text = "The ranged swing timer shows your target's range: Melee, Dead zone or Ranged. Untick Hunter Dead Zone.",
    },
    {
        page = "CVarModuleSettings",
        on = function(_, db) return db.CVarModule.enabled end,
        text = "Game settings like raid frames and mouseover casting are copied to your other characters. Turn off Enable CVar Overrides.",
    },
    {
        page = "generalSettings.tracking",
        on = function(_, db) return db.trackingModule.alwaysOn[2580] or db.trackingModule.alwaysOn[2383] end,
        text = "Find Minerals and Find Herbs turn on at login, swapping every few seconds if you have both. Untick Always Find Minerals or Always Find Herbs.",
    },
    {
        page = "fishingSettings",
        on = function(_, db) return db.fishingModule.enabled and (db.fishingModule.key or "") ~= "" end,
        text = function(_, db)
            return "With a fishing pole in your main hand, " .. (GetBindingText and GetBindingText(db.fishingModule.key) or db.fishingModule.key)
                .. " casts Fishing and hooks the bobber" .. (db.fishingModule.autoLure and ", applying a lure first" or "")
                .. ". Turn off Fishing Mode, or pick another key."
        end,
    },
    {
        page = "betterLFGSettings",
        on = function(_, db) return db.betterLFG and db.betterLFG.enabled end,
        text = "The Looking for Group list puts groups that fit your missing roles first. Turn off Better LFG.",
    },
    {
        page = "actionBarTogglesSettings",
        on = function(_, db) return db.actionBarToggles.enabled end,
        text = "Extra action bars shown on one character show on all. Turn off Share Across Characters.",
    },
    {
        page = "chatModuleSettings",
        on = function(_, db) return db.chatModule.enabled end,
        text = function(_, db)
            return "Chat gets Loot and Trade tabs, font size " .. db.chatModule.fontSize
                .. ", and names are colored by class. Turn off Manage Chat."
        end,
    },
    {
        page = "nameplatesModuleSettings",
        on = function(_, db) return db.nameplatesModule and db.nameplatesModule.enabled end,
        text = function(self)
            return "Enemy nameplates show aggro by color and your threat as a number"
                .. (self.retail and "" or ", with class colors and buff and debuff icons") .. ". Turn off Nameplates."
        end,
    },
    {
        page = "bagModuleSettings.highlightSettings",
        on = function(_, db) return db.highlightCheapestItem end,
        text = "When your bags are nearly full, their least valuable item is outlined, to sell first. Untick Highlight Cheapest Item.",
    },
}

local ICON = "Interface\\Icons\\INV_Misc_Note_01"
local WIDTH, MAX_BODY = 520, 400
local BUTTON_HEIGHT, TEXT_TOP = 22, 4 -- a link row's button, and its text's offset
local frame, intro, scroll, body, optOut
local pools = { header = {}, line = {}, link = {} }
local waitForCombat

-- "1.2.10" -> 1, 2, 10; nil when it isn't one.
local function Parts(version)
    local a, b, c = tostring(version):match("^(%d+)%.(%d+)%.(%d+)")
    if a then return tonumber(a), tonumber(b), tonumber(c) end
end

-- Whether version `a` is newer than `b`; nothing is older than any version.
local function Newer(a, b)
    if b == nil then return true end
    local a1, a2, a3 = Parts(a)
    local b1, b2, b3 = Parts(b)
    if not (a1 and b1) then return false end
    if a1 ~= b1 then return a1 > b1 end
    if a2 ~= b2 then return a2 > b2 end
    return a3 > b3
end

local function Value(v, db)
    if type(v) == "function" then return v(ScarletUI, db) end
    return v
end

-- What to show: the surprises (all, or none) and the NOTES entries newer than
-- `seen` up to `current` (every entry when `all`).
local function Content(seen, current, all)
    local db, surprises, notes = ScarletUI.db.global, {}, {}
    if all or seen == nil then
        for _, row in ipairs(SURPRISES) do
            local name = row.on(ScarletUI, db) and ScarletUI:SettingsLinkName(row.page)
            if name then surprises[#surprises + 1] = { text = Value(row.text, db), page = row.page, button = name } end
        end
    end
    for _, entry in ipairs(NOTES) do
        if all or (Newer(entry.version, seen) and not Newer(entry.version, current)) then notes[#notes + 1] = entry end
    end
    return surprises, notes
end

local function Text(parent, font, width)
    local text = parent:CreateFontString(nil, "ARTWORK", font)
    text:SetJustifyH("LEFT")
    text:SetWidth(width)
    return text
end

local MAKE = {
    header = function() return Text(body, "GameFontNormal", WIDTH - 72) end,
    line = function() return Text(body, "GameFontHighlight", WIDTH - 86) end,
    link = function()
        local row = CreateFrame("Frame", nil, body)
        row.label = Text(row, "GameFontHighlight", WIDTH - 224)
        row.label:SetPoint("TOPLEFT", 0, -TEXT_TOP)
        row.rest = Text(row, "GameFontHighlight", WIDTH - 72) -- what doesn't fit beside the button
        row.button = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
        row.button:SetSize(140, BUTTON_HEIGHT)
        row.button:SetPoint("TOPRIGHT", 0, 0)
        row.button:SetScript("OnClick", function()
            PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
            ScarletUI:OpenSettingsPage(row.page)
        end)
        return row
    end,
}

-- The next unused region of a kind, placed at `y` in the scroll child.
local used
local function Next(kind, y, x)
    used[kind] = used[kind] + 1
    local pool = pools[kind]
    local region = pool[used[kind]] or MAKE[kind]()
    pool[used[kind]] = region
    region:ClearAllPoints()
    region:SetPoint("TOPLEFT", x or 0, -y)
    region:Show()
    return region
end

-- Shows `text` as one paragraph in `narrow` (the label beside the button) and
-- `wide` (under it, the row's full width): `narrow` takes as many whole words
-- as fit on the lines beside the button, `wide` the rest, a line's spacing
-- below. Text that fits beside the button stays in `narrow`. Measured with the
-- font string itself, so it follows the client's font. Returns the height.
local function Wrap(narrow, wide, text)
    local spacing = narrow:GetSpacing() or 0
    narrow:SetText("X")
    local step = narrow:GetStringHeight() + spacing
    -- A line starting above the button's bottom edge is beside it.
    local beside = math.max(1, math.ceil((BUTTON_HEIGHT - TEXT_TOP) / step))
    narrow:SetText(text)
    local words = {} -- where each word starts and ends
    for first, last in text:gmatch("()%S+()") do words[#words + 1] = { first, last } end
    if narrow:GetNumLines() <= beside or #words < 2 then
        wide:Hide()
        return narrow:GetStringHeight()
    end
    -- The most words that fit: the first always counts, all of them don't.
    local fit, over = 1, #words
    while over - fit > 1 do
        local mid = math.floor((fit + over) / 2)
        narrow:SetText(text:sub(1, words[mid][2] - 1))
        if narrow:GetNumLines() <= beside then fit = mid else over = mid end
    end
    narrow:SetText(text:sub(1, words[fit][2] - 1))
    local top = narrow:GetStringHeight() + spacing
    wide:SetText(text:sub(words[fit + 1][1]))
    wide:ClearAllPoints()
    wide:SetPoint("TOPLEFT", narrow, "TOPLEFT", 0, -top)
    wide:Show()
    return top + wide:GetStringHeight()
end

-- A text with a button opening `page`, at `y`; returns its height.
local function Link(y, x, text, page, button)
    local row = Next("link", y, x)
    row.page = page
    row.label:SetWidth(WIDTH - 224 - (x or 0)) -- a 12px gap to the button, indented or not
    row.rest:SetWidth(WIDTH - 72 - (x or 0))
    row.button:SetText(button)
    local height = math.max(26, TEXT_TOP + Wrap(row.label, row.rest, text)) + 10
    row:SetSize(WIDTH - 72 - (x or 0), height)
    return height
end

local function Render(surprises, notes, auto)
    used = { header = 0, line = 0, link = 0 }
    intro:SetText(auto and "Scarlet UI was updated. Here's what's new."
        or "What's new in Scarlet UI, and what it does that you may not know about.")
    local y = 0
    if #surprises > 0 then
        Next("header", y):SetText("Things Scarlet UI does that you may not know about")
        y = y + 22
        for _, s in ipairs(surprises) do
            y = y + Link(y, nil, s.text, s.page, s.button)
        end
        y = y + 8
    end
    for _, entry in ipairs(notes) do
        Next("header", y):SetText("Version " .. entry.version)
        y = y + 22
        for i, text in ipairs(entry.lines) do
            local page = type(text) == "table" and text.page or i == 1 and entry.page
            text = "- " .. (type(text) == "table" and text[1] or text)
            local name = page and ScarletUI:SettingsLinkName(page)
            if name then
                y = y + Link(y, 12, text, page, name) - 4
            else
                local line = Next("line", y, 12)
                line:SetText(text)
                y = y + line:GetStringHeight() + 6
            end
        end
        y = y + 8
    end
    for kind, pool in pairs(pools) do
        for i = used[kind] + 1, #pool do pool[i]:Hide() end
    end
    body:SetHeight(math.max(y, 1))
    local view = math.min(math.max(y, 40), MAX_BODY)
    frame:SetHeight(70 + view + 50)
    scroll:SetVerticalScroll(0)
    optOut:SetChecked(not ScarletUI.db.global.whatsNew)
end

local function Build()
    frame = CreateFrame("Frame", "ScarletUIWhatsNew", UIParent, "PortraitFrameTemplate")
    frame:SetWidth(WIDTH)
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
    tinsert(UISpecialFrames, "ScarletUIWhatsNew") -- Escape closes it
    -- The template's X calls HideUIPanel, which refuses addon code in combat.
    if frame.CloseButton then frame.CloseButton:SetScript("OnClick", function() frame:Hide() end) end
    local title = "What's New in Scarlet UI"
    if frame.SetTitle then frame:SetTitle(title) else frame.TitleText:SetText(title) end
    if frame.SetPortraitToAsset then frame:SetPortraitToAsset(ICON) else SetPortraitToTexture(frame.portrait, ICON) end

    intro = Text(frame, "GameFontHighlight", WIDTH - 92)
    intro:SetPoint("TOPLEFT", 72, -34)

    scroll, body = ScarletUI.CreateScroller(frame)
    scroll:SetPoint("TOPLEFT", 20, -70)
    scroll:SetPoint("BOTTOMRIGHT", -40, 50) -- room for the scroll bar
    body:SetWidth(WIDTH - 60)

    optOut = CreateFrame("CheckButton", nil, frame, "UICheckButtonTemplate")
    optOut:SetSize(26, 26)
    optOut:SetPoint("BOTTOMLEFT", 16, 12)
    optOut:SetScript("OnClick", function(self)
        local off = self:GetChecked() and true or false
        PlaySound(off and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON or SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_OFF)
        ScarletUI.db.global.whatsNew = not off
        LibStub("AceConfigRegistry-3.0"):NotifyChange("ScarletUI")
    end)
    local label = frame:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    label:SetPoint("LEFT", optOut, "RIGHT", 2, 0)
    label:SetText("Don't show What's new after updates")

    local close = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    close:SetSize(110, 22)
    close:SetPoint("BOTTOMRIGHT", -16, 14)
    close:SetText("Close")
    close:SetScript("OnClick", function() frame:Hide() end)

    frame:SetScript("OnShow", function() PlaySound(SOUNDKIT.IG_CHARACTER_INFO_OPEN) end)
    frame:SetScript("OnHide", function() PlaySound(SOUNDKIT.IG_CHARACTER_INFO_CLOSE) end)
end

local function Open(surprises, notes, auto)
    if not frame then Build() end
    Render(surprises, notes, auto)
    frame:Show()
    frame:Raise()
end

-- On demand (/sui whatsnew, the /sui button): everything, opt-out or not.
function ScarletUI:ShowWhatsNew()
    Open(Content(nil, nil, true))
end

-- After the loading screen: show what is new once, record the version as seen.
function ScarletUI:CheckWhatsNew()
    local db = self.db.global
    local current = self.AddOnVersion()
    if not Parts(current) then return end
    -- A fresh install has the welcome window; it starts counting from here.
    if db.welcome == "pending" then
        db.whatsNewSeen = current
        return
    end
    if not db.whatsNew or db.CVarModule.onboarding ~= "done" then return end
    local seen = db.whatsNewSeen
    if seen ~= nil and not Newer(current, seen) then return end
    if self:InCombat() then
        waitForCombat = true
        return
    end
    db.whatsNewSeen = current
    local surprises, notes = Content(seen, current)
    if #notes > 0 then Open(surprises, notes, true) end
end

function ScarletUI:SetupWhatsNew()
    if self.whatsNewEventsRegistered then return end
    self.whatsNewEventsRegistered = true
    self:RegisterEventHandler("PLAYER_ENTERING_WORLD", function()
        C_Timer.After(2, function() ScarletUI:CheckWhatsNew() end)
    end)
    self:RegisterEventHandler("PLAYER_REGEN_ENABLED", function()
        if waitForCombat then
            waitForCombat = nil
            ScarletUI:CheckWhatsNew()
        end
    end)
end

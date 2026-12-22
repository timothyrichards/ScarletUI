-- What's new (/sui whatsnew). After an update, the first login or /reload shows
-- what a player can use now that they couldn't at the version this account last
-- saw (db.global.whatsNewSeen, no AceDB default): a card per feature, and one
-- line that opens to list the fixes and small changes. Once per account: a
-- moment after the loading screen, and out of combat. An update with only fixes
-- (or no note) opens nothing. A fresh install gets the welcome window instead
-- and only records the version; an older install still answering the CVar popup
-- waits for a later login. db.global.whatsNew turns the automatic window off;
-- /sui whatsnew and the button in /sui open it anyway, with every note. Plain
-- frames only, built like the welcome window.

-- A class's feature is gated on the client, not on what its setup made: the
-- window shows once per account, whichever class logs in first.
local function BeforeCataclysm(self) return select(2, self:GetWoWVersion()) < 40000 end

-- One note per change a player would notice, newest first: a short line written
-- for players. tools/release.py warns when the version it releases has none.
-- Each note is marked one of two ways (tests/whats-new.lua fails on any other):
--   fix = "text"       a fix or a small change; goes in the folded list
--   news = "feature"   something players can do now; the feature is the card's
--                      title, and `text` says in one line what it does. An
--                      update to a feature that has a card reuses its exact
--                      name and replaces its older note: only the newest shows,
--                      so that line describes the whole feature as it is now,
--                      not just the change.
-- A version with both has a note for each. `page` (an option group path, as in
-- SURPRISES) adds a button that opens that settings page. Where this client
-- lacks the page a fix shows without a button, so its text names the setting,
-- and a card doesn't show. News may also have `shown(self, db)`, for a feature
-- only some clients have, and `button(self, db)`, the label of a button that
-- runs `click(self, db)` in place of the page's (nil or false: the page's).
-- `top` puts a big feature's card above newer ones.
local NOTES = {
    { version = "1.66.0", fix = "Talent Build: points in the same talent share one row, which counts down as you spend them.", page = "generalSettings.interface.talents" },
    { version = "1.66.0", fix = "Talent Build: one gold + marks the talent that takes your next point, in place of the numbers.", page = "generalSettings.interface.talents" },
    { version = "1.65.0", news = "Level a profession", text = "A tab on your profession window plans each step.", page = "auctionSettings", top = true, shown = function(self) return self.craftProfitSupported end },
    { version = "1.65.0", fix = "Craft Profit: a bar over the Level route says your next step, with a button that does it." },
    { version = "1.65.0", fix = "Craft Profit: Level route and Profits are tabs, and Cheap and Fast show their costs side by side." },
    { version = "1.65.0", fix = "Craft Profit now lives only in the profession window, as its tab; /cp is gone." },
    { version = "1.64.0", news = "Move frames in Edit Mode", text = "Drag the red boxes to place Scarlet UI's own frames.", page = "generalSettings.moveFrames", shown = function(self) return self.editModeCallbacks end },
    { version = "1.63.1", fix = "No enchant now waits until you're high enough level to enchant that slot.", page = "generalSettings.itemLevel" },
    { version = "1.63.1", fix = "The cheapest item is outlined only when 4 or fewer bag slots are free.", page = "bagModuleSettings.highlightSettings" },
    { version = "1.63.1", fix = "Only While Swinging is now one switch for all three swing timer bars.", page = "generalSettings.interface.combat" },
    { version = "1.63.1", fix = "Minimap button menu: the entry under the mouse keeps its text." },
    { version = "1.63.0", news = "Minimap button menu", text = "Right-click it to open any of Scarlet UI's windows.", page = "generalSettings.minimap" },
    { version = "1.62.0", news = "No reminders in town", text = "Icons hide in cities and inns, except at ready checks.", page = "remindersSettings" },
    { version = "1.61.0", news = "Moonwells on the map", text = "Pins for Tailoring's Mooncloth.", page = "generalSettings.interface.leveling", shown = function(self) return self.moonwellProvider end },
    { version = "1.60.5", fix = "Craft Profit: the Level route no longer tells you to learn a recipe you already know." },
    { version = "1.60.4", fix = "Smoother frames on bag changes, bank opening and buff reminders with full bags." },
    { version = "1.60.3", fix = "Craft Profit: the Level route's shopping list no longer overbuys; what you bought gets used." },
    { version = "1.60.2", fix = "Shorter What's new notes and welcome window, quicker to read." },
    { version = "1.60.1", fix = "The reminder bar now shows Flask first, then Weapon, Food and Elixir." },
    { version = "1.60.0", fix = "Talent Build: the list beside the talent window shows every step left and scrolls.", page = "generalSettings.interface.talents" },
    { version = "1.59.0", fix = "Craft Profit: the Level route can be Cheap (lowest cost) or Fast (fewest crafts)." },
    { version = "1.58.0", fix = "Craft Profit: click a Level route step to open that recipe." },
    { version = "1.57.1", fix = "Craft Profit: the Level route skips recipes whose materials nobody sells." },
    { version = "1.57.0", fix = "Craft Profit: send the Level route's shopping list to Auctionator in one click." },
    { version = "1.56.0", fix = "Craft Profit: the Level route uses the materials already in your bags and bank." },
    { version = "1.55.1", fix = "Booty Bay Broker support removed; prices come from Auctionator. New professions join Craft Profit instantly." },
    { version = "1.55.0", news = "Hunters: target range", text = "Melee, Dead zone or Ranged, on your ranged swing timer.", page = "generalSettings.interface.combat", shown = function() return SwingTimerRangedFrame end },
    { version = "1.54.2", fix = "Talents: the Respec cost label is gone, since the game rarely shares that price." },
    { version = "1.54.1", fix = "Craft Profit: at a rank cap, the Level route starts with training the next rank." },
    { version = "1.54.0", fix = "Craft Profit: the Level route now plans past your rank's skill cap." },
    { version = "1.53.1", fix = "Craft Profit: a profession you unlearn leaves the list right away." },
    {
        version = "1.52.0", news = "Answer pop-ups with Y and N", page = "generalSettings.shortcuts",
        text = function(_, db) return db.dialogKeys and "Y presses the first button, N the second." or "Off until you turn it on." end,
        shown = function(self) return self.dialogKeysWatcher end,
        button = function(_, db) return not db.dialogKeys and "Turn on" end,
        click = function(self, db)
            db.dialogKeys = true
            self:ApplyDialogKeys()
            LibStub("AceConfigRegistry-3.0"):NotifyChange("ScarletUI")
        end,
    },
    { version = "1.51.0", fix = "Craft Profit (Forever): the Level route includes trainer recipes you haven't learned yet." },
    { version = "1.50.5", fix = "Low Buff Minutes: short buffs now count as low at a quarter left, not half.", page = "remindersSettings" },
    { version = "1.50.4", fix = "Raid frames no longer stutter when people join or leave the group." },
    { version = "1.50.3", fix = "Craftsman's Writ tooltips show the new reputation values: 175, 225 or 300." },
    { version = "1.50.2", fix = "Swapping gear or equipping a gear set no longer stutters the game." },
    { version = "1.50.1", fix = "Supply crate and writ tooltips no longer flicker while prices load." },
    { version = "1.50.0", fix = "Craft Profit (Forever): the Level route knows exactly when recipes turn yellow and grey." },
    { version = "1.49.4", fix = "Hovering supply crates and Craftsman's Writs no longer stutters the game." },
    { version = "1.49.3", fix = "Settings search: one Open button per group; click a setting's name to jump there." },
    { version = "1.49.2", fix = "Forever: character and inspect windows now show necklace enchants, or No enchant in red.", page = "generalSettings.itemLevel" },
    { version = "1.49.1", fix = "Craft Profit reads a profession's recipes without stuttering." },
    { version = "1.49.0", fix = "Settings: search shows each setting's page; new change dots, Defaults buttons and Reload Now bar." },
    {
        version = "1.48.0", news = "Buffs running low", page = "remindersSettings",
        text = function(self) return "Food, flask and " .. (self.weaponReminderFrame and "weapon" or "elixir") .. " icons return before they end." end,
    },
    { version = "1.47.4", fix = "Raid frames no longer hitch when you leave combat." },
    { version = "1.47.3", fix = "Craft Profit opens without a hitch and stops redrawing while items load." },
    { version = "1.47.1", fix = "Craft Profit's Level route and scans no longer cause brief hitches." },
    { version = "1.46.2", fix = "Craft Profit: the Count auction sales box is gone; crafts count as vendor sales." },
    { version = "1.46.1", fix = "Craft Profit: Level route notes are short lines; hover one for detail." },
    { version = "1.46.0", news = "CPU use by add-on", text = "Beside the AddOn List.", page = "generalSettings.addonList" },
    { version = "1.44.1", fix = "Craft Profit: Value uses your usual price and marks price spikes in orange." },
    { version = "1.44.0", fix = "Craft Profit: a new Return column, and click a column name to sort." },
    { version = "1.43.3", fix = "Craft Profit: the profession you pick in its dropdown now stays picked." },
    { version = "1.43.2", fix = "Craft Profit: a roomier, centred header." },
    { version = "1.43.0", fix = "Settings regrouped under three headers, each feature's options under its own switch. Nothing was reset." },
    { version = "1.42.3", fix = "Shorter tooltips and option descriptions." },
    { version = "1.42.2", news = "Gear sets at the bank", text = "Move a whole set with To Bags and To Bank.", shown = function(self) return self.gearSetBankEvents end },
    { version = "1.41.0", news = "Elixirs and flasks", text = "Click an icon to drink the ones in your bags.", page = "remindersSettings" },
    { version = "1.40.1", fix = "Bar Anchor: pick which end of the reminder bar stays put as icons change.", page = "remindersSettings" },
    { version = "1.40.0", news = "Follow a talent build", text = "Paste a Wowhead Forever build; the talent window shows it.", page = "generalSettings.interface.talents" },
    { version = "1.39.3", fix = "Talent Build: Save now closes the popup once your build is saved." },
    { version = "1.39.2", fix = "Raid frames (Forever): party frames no longer go missing after joining a party in combat." },
    { version = "1.39.1", fix = "Talent Build: the dark background no longer pokes out past the gold border." },
    { version = "1.39.0", news = "Warlocks: missing stones", text = "Icons create a Healthstone or Soulstone when you have none.", page = "remindersSettings", shown = BeforeCataclysm },
    { version = "1.38.2", fix = "Talent Build: a quieter talent window, with your next talent glowing gold.", page = "generalSettings.interface.talents" },
    { version = "1.38.1", fix = "Talent Build: Warlock links from Wowhead's Forever calculator now work." },
    { version = "1.37.2", news = "Rested XP at login", text = "A small window lists every character with rested XP.", page = "generalSettings.interface.leveling" },
    { version = "1.36.0", news = "Mages: food and water", text = "Icons conjure more when you run low.", page = "remindersSettings", shown = BeforeCataclysm },
    { version = "1.35.8", fix = "Offline characters' rested XP now counts the Well Rested legacy talent.", page = "bankCacheSettings" },
    { version = "1.35.7", fix = "Fixed an error when inspecting some players." },
    { version = "1.35.6", fix = "Fixed missing channel messages in dungeons and raids; new chat tabs ask for a reload.", page = "chatModuleSettings" },
    { version = "1.35.5", fix = "Highlight Cheapest Item skips reusable items such as sleeping bags.", page = "bagModuleSettings.highlightSettings" },
    { version = "1.35.4", fix = "Better LFG: an All option ticks or clears every excluded class." },
    { version = "1.35.2", fix = "Highlight Cheapest Item skips reagents such as runes, candles and Soul Shards.", page = "bagModuleSettings.highlightSettings" },
    { version = "1.34.1", fix = "Notes here about a setting now have a button that opens it." },
    { version = "1.33.0", news = "SUI Bandage macro", text = "Uses your best bandage on yourself.", page = "remindersSettings" },
    { version = "1.32.0", fix = "This window: see what changed after each update.", page = "generalSettings.shortcuts" },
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

ScarletUI.whatsNewNotes = NOTES -- for tests/whats-new.lua

local ICON = "Interface\\Icons\\INV_Misc_Note_01"
local WIDTH, MAX_BODY = 520, 412
local WIDE, NARROW = WIDTH - 40, WIDTH - 60 -- the body, without and with the scroll bar beside it
local CARD_HEIGHT, CARD_GAP, CARD_BUTTON = 58, 6, 118
local BUTTON_HEIGHT, TEXT_TOP = 22, 4 -- a link row's button, and its text's offset
local frame, intro, scroll, body, optOut
local pools = { header = {}, line = {}, link = {}, card = {}, fold = {} }
local shown, unfolded -- what the window shows, and whether its fixes are listed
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

-- What to show: the surprises (all, or none), and of the notes newer than
-- `seen` up to `current` (every note when `all`) a card per feature, its newest
-- note, and the fixes.
local function Content(seen, current, all)
    local db, surprises, cards, fixes, carded = ScarletUI.db.global, {}, {}, {}, {}
    if all or seen == nil then
        for _, row in ipairs(SURPRISES) do
            local name = row.on(ScarletUI, db) and ScarletUI:SettingsLinkName(row.page)
            if name then surprises[#surprises + 1] = { text = Value(row.text, db), page = row.page, button = name } end
        end
    end
    for _, note in ipairs(NOTES) do
        if all or (Newer(note.version, seen) and not Newer(note.version, current)) then
            if note.fix then
                fixes[#fixes + 1] = note
            elseif note.news and not carded[note.news] and (not note.shown or note.shown(ScarletUI, db))
                and (not note.page or ScarletUI:SettingsLinkName(note.page)) then
                carded[note.news] = true
                table.insert(cards, note.top and 1 or #cards + 1, note)
            end
        end
    end
    return { surprises = surprises, cards = cards, fixes = fixes }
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
    card = function()
        local card = CreateFrame("Frame", nil, body, "BackdropTemplate")
        card:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 },
        })
        card:SetBackdropColor(0, 0, 0, 0.27)
        card:SetBackdropBorderColor(0.6, 0.5, 0.3)
        card.title = Text(card, "GameFontNormalLarge", 1)
        card.title:SetPoint("TOPLEFT", 11, -9)
        card.desc = Text(card, "GameFontHighlight", 1)
        card.desc:SetPoint("TOPLEFT", card.title, "BOTTOMLEFT", 0, -6)
        card.button = CreateFrame("Button", nil, card, "UIPanelButtonTemplate")
        card.button:SetSize(CARD_BUTTON, BUTTON_HEIGHT)
        card.button:SetPoint("RIGHT", -9, 0)
        return card
    end,
    fold = function()
        local fold = CreateFrame("Button", nil, body)
        fold:SetSize(NARROW, 20)
        fold.arrow = fold:CreateTexture(nil, "ARTWORK")
        fold.arrow:SetTexture("Interface\\ChatFrame\\ChatFrameExpandArrow")
        fold.arrow:SetSize(14, 14)
        fold.arrow:SetPoint("LEFT", 8, 0)
        fold.label = Text(fold, "GameFontHighlight", NARROW - 26)
        fold.label:SetPoint("LEFT", 26, 0)
        local function Shade(value)
            fold.arrow:SetVertexColor(value, value, value)
            fold.label:SetTextColor(value, value, value)
        end
        fold.arrow:SetDesaturated(true)
        Shade(0.6)
        fold:SetScript("OnEnter", function() Shade(1) end)
        fold:SetScript("OnLeave", function() Shade(0.6) end)
        return fold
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

-- A feature's card at `y`, `width` wide; returns its height.
local Render
local function Card(y, width, note)
    local db, card = ScarletUI.db.global, Next("card", y)
    local label = note.button and note.button(ScarletUI, db)
    local page = not label and note.page
    local button = label or page and ScarletUI:SettingsLinkName(page)
    local textWidth = width - 22 - (button and CARD_BUTTON + 8 or 0)
    card.title:SetWidth(textWidth)
    card.title:SetText(note.news)
    card.desc:SetWidth(textWidth)
    card.desc:SetText(Value(note.text, db))
    card.button:SetShown(button and true or false)
    card.button:SetText(button or "")
    card.button:SetScript("OnClick", function()
        PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
        if page then
            ScarletUI:OpenSettingsPage(page)
        else
            note.click(ScarletUI, db)
            Render() -- the card may say something else now
        end
    end)
    local height = math.max(CARD_HEIGHT, 24 + card.title:GetStringHeight() + card.desc:GetStringHeight())
    card:SetSize(width, height)
    return height
end

-- Lays everything out with cards `width` wide; returns the height.
local function Layout(width)
    used = { header = 0, line = 0, link = 0, card = 0, fold = 0 }
    local y = 0
    if #shown.surprises > 0 then
        Next("header", y):SetText("Things Scarlet UI does that you may not know about")
        y = y + 22
        for _, s in ipairs(shown.surprises) do
            y = y + Link(y, nil, s.text, s.page, s.button)
        end
        y = y + 8
        if #shown.cards > 0 then
            Next("header", y):SetText("What you can use now")
            y = y + 22
        end
    end
    for _, note in ipairs(shown.cards) do y = y + Card(y, width, note) + CARD_GAP end
    local count = #shown.fixes
    if count > 0 then
        local fold, foldTop = Next("fold", y), y
        fold.label:SetText(count == 1 and "1 smaller change or fix" or count .. " smaller changes and fixes")
        fold.arrow:SetRotation(unfolded and -math.pi / 2 or 0) -- right, or down
        fold:SetScript("OnClick", function()
            PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
            unfolded = not unfolded
            Render()
            -- The list opens below the view: bring its line to the top, once the
            -- range is known. Closing it only keeps the view inside the range.
            local top = unfolded and foldTop or scroll:GetVerticalScroll() or 0
            C_Timer.After(0, function()
                scroll:SetVerticalScroll(math.max(0, math.min(top, scroll:GetVerticalScrollRange() or 0)))
            end)
        end)
        y = y + 22
        for _, note in ipairs(unfolded and shown.fixes or {}) do
            local text, name = "- " .. note.fix, note.page and ScarletUI:SettingsLinkName(note.page)
            if name then
                y = y + Link(y, 12, text, note.page, name) - 4
            else
                local line = Next("line", y, 12)
                line:SetText(text)
                y = y + line:GetStringHeight() + 6
            end
        end
    end
    return y
end

local COUNTS = { "One thing", "Two things", "Three things", "Four things", "Five things", "Six things",
    "Seven things", "Eight things", "Nine things", "Ten things" }

function Render()
    local count = #shown.cards
    intro:SetText(#shown.surprises == 0 and count > 0 and (COUNTS[count] or count .. " things") .. " you can use now."
        or "What's new in Scarlet UI, and what it does that you may not know about.")
    local width = WIDE
    local y = Layout(width)
    if y > MAX_BODY then
        width = NARROW
        y = Layout(width)
    end
    for kind, pool in pairs(pools) do
        for i = used[kind] + 1, #pool do pool[i]:Hide() end
    end
    scroll:SetPoint("BOTTOMRIGHT", width - WIDTH + 20, 50)
    body:SetSize(width, math.max(y, 1))
    frame:SetHeight(70 + math.min(math.max(y, 40), MAX_BODY) + 50)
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

local function Open(content)
    if not frame then Build() end
    shown, unfolded = content, false
    Render()
    scroll:SetVerticalScroll(0)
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
    local content = Content(seen, current)
    if #content.cards > 0 then Open(content) end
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

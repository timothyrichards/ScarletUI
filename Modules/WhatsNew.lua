-- What's new (/sui whatsnew). After an update, the first login or /reload lists
-- the features added since the version this account last saw
-- (db.global.whatsNewSeen, no AceDB default), and under them one line that opens
-- to list the fixes and small changes. Once per account: a moment after the
-- loading screen, and out of combat. An update with only fixes (or no note)
-- opens nothing. A fresh install gets the welcome window instead and only
-- records the version; an older install still answering the CVar popup waits
-- for a later login. db.global.whatsNew turns the automatic window off;
-- /sui whatsnew and the button in /sui open it anyway, with every note. Plain
-- frames only, built like the welcome window.

-- A class's feature is gated on the client, not on what its setup made: the
-- window shows once per account, whichever class logs in first.
local function BeforeCataclysm(self) return select(2, self:GetWoWVersion()) < 40000 end
local function CraftProfit(self) return self.craftProfitSupported end

-- One note per change a player would notice, newest first: a short line written
-- for players. tools/release.py warns when the version it releases has none.
-- Each note is marked one of two ways (tests/whats-new.lua fails on any other):
--   feature = "text"   something players couldn't do before this version. The
--                      text names it, then says what they can now do and where
--                      to find it. It never changes afterwards: later work on
--                      the feature gets fix notes of its own.
--   fix = "text"       a fix, or a change to a feature that was already there;
--                      goes in the folded list
-- `page` is an option group path. A fix gets a button that opens that settings
-- page; where this client lacks the page the fix shows without a button, so its
-- text names the setting. A feature gets no button, and where this client lacks
-- the page it doesn't show. A feature may also have `shown(self)`, for one only
-- some clients have.
local NOTES = {
    { version = "1.70.4", fix = "Reminders no longer cause a Lua error while the game hides your buffs. They check again once your buffs can be read.", page = "remindersSettings" },
    { version = "1.70.4", fix = "Craft Profit: the tooltip of a Level route step is much shorter." },
    { version = "1.70.3", fix = "Talent Build: a build copied from Wowhead as plain text keeps its talent order, also with the Talented legacy perk.", page = "generalSettings.interface.talents" },
    { version = "1.70.2", fix = "Fishing: the key and its lure list use only lures your Fishing skill allows, so \"You can't use that item\" no longer appears.", page = "fishingSettings" },
    { version = "1.70.1", fix = "Craft Profit: the Level route no longer sends you to a trainer who doesn't teach the recipe." },
    { version = "1.70.1", fix = "Craft Profit: a recipe's materials join the Level route's shopping list only once a trainer has shown you that recipe." },
    { version = "1.70.0", fix = "Stat Drinks: rums, Gordok Green Grog and Kreeg's Stout Beatdown now have their own reminder icon and switch.", page = "remindersSettings" },
    { version = "1.70.0", fix = "Craft Profit: the Level route's choices are now Save gold and Save time, and say what each one earns or costs." },
    { version = "1.70.0", fix = "Craft Profit: the Level route's shopping list adds spare materials for crafts that give no skill point." },
    { version = "1.70.0", fix = "Craft Profit: when you're short of materials, the next step says how many you can craft and what to get for the rest." },
    { version = "1.70.0", fix = "Craft Profit: once you buy materials for a Level route, it stays on that route." },
    { version = "1.69.0", feature = "Other consumables: one reminder icon for the jujus, Zanza potions, rums and scrolls in your bags. Its switch is in the Reminders settings.", page = "remindersSettings" },
    { version = "1.69.0", feature = "Dragonbreath Chili: a reminder icon appears when you carry it and lack its buff; right-click it to eat. Its switch is in the Reminders settings.", page = "remindersSettings" },
    { version = "1.69.0", fix = "Reminder icon lists show the time left on each buff you already have.", page = "remindersSettings" },
    { version = "1.69.0", fix = "Consumable Macros: a mage's SUI Mana macro uses mana gems and potions in turn, one per press.", page = "remindersSettings" },
    { version = "1.69.0", fix = "Craft Profit: Make list, by the Level route's next step, makes an Auctionator shopping list instead of buying for you." },
    { version = "1.69.0", fix = "Craft Profit: the Level route plans only recipes your character can get." },
    { version = "1.69.0", fix = "Craft Profit: the Level route no longer stops short because a trainer visit missed some recipes." },
    { version = "1.69.0", fix = "Craft Profit: the Level route lists the tools you need, and covers Mining levels that smelting can't." },
    { version = "1.69.0", fix = "Craft Profit: Fast no longer overspends to save a few crafts, and the Level route reuses what you made in earlier steps." },
    { version = "1.69.0", fix = "Moonwells on World Map: only characters with Tailoring see the pins.", page = "generalSettings.interface.leveling" },
    { version = "1.69.0", fix = "The Rested XP window's border no longer covers its round icon.", page = "generalSettings.interface.leveling" },
    { version = "1.68.0", feature = "Hunter aspects: when no aspect is up, a reminder icon appears; click it to cast one. Its switch, Hunter Aspect, is in the Reminders settings.", page = "remindersSettings", shown = function(self) return self:GetWoWVersion() ~= "RETAIL" end },
    { version = "1.68.0", fix = "Elixir and flask reminders leave out the ones a stronger buff blocks, until that buff ends.", page = "remindersSettings" },
    { version = "1.68.0", fix = "Hunter Dead Zone (Forever): a target at bow range no longer shows as Melee.", page = "generalSettings.interface.combat" },
    { version = "1.68.0", fix = "Hunter Dead Zone (Forever): the zone is now a colored outline around the ranged swing timer, with its label on the bar.", page = "generalSettings.interface.combat" },
    { version = "1.68.0", fix = "Talent Build: some Wowhead links no longer lose their talent order.", page = "generalSettings.interface.talents" },
    { version = "1.68.0", fix = "What's new lists only new features, with fixes folded below, and stays closed after updates with only fixes.", page = "generalSettings.shortcuts" },
    { version = "1.67.0", feature = "Edit Mode: drag Scarlet UI's own frames, such as loot rolls and reminder icons. Press Escape, open Edit Mode and move their red boxes.", shown = function(self) return self.editModeCallbacks end },
    { version = "1.67.0", feature = "Minimap menu: right-click Scarlet UI's minimap button to open its windows, such as Settings and What's new." },
    { version = "1.67.0", feature = "Feature list: turn Scarlet UI's features on or off with tick boxes in one window. Right-click its minimap button, then What Scarlet UI does." },
    { version = "1.67.0", fix = "Reminder icons hide in towns and inns, except around ready checks. Untick Hide in Towns and Inns to keep them.", page = "remindersSettings" },
    { version = "1.67.0", fix = "Craft Profit: a bar over the Level route says your next step, with one button that does it." },
    { version = "1.67.0", fix = "Talent Build: points in the same talent share one row, and a gold + marks your next point.", page = "generalSettings.interface.talents" },
    { version = "1.67.0", fix = "Craft Profit now lives only in the profession window, as its tab; /cp is gone." },
    { version = "1.67.0", fix = "Craft Profit no longer stutters, and its Level route stays still while you craft." },
    { version = "1.67.0", fix = "Item levels on your gear and bags no longer stutter the game." },
    { version = "1.67.0", fix = "No enchant now waits until you're high enough level to enchant that slot.", page = "generalSettings.itemLevel" },
    { version = "1.67.0", fix = "The cheapest item is outlined only when 4 or fewer bag slots are free.", page = "bagModuleSettings.highlightSettings" },
    { version = "1.67.0", fix = "Only While Swinging is now one switch for all three swing timer bars.", page = "generalSettings.interface.combat" },
    { version = "1.67.0", fix = "What's new folds the fixes into one line.", page = "generalSettings.shortcuts" },
    { version = "1.61.0", feature = "Moonwells: the world map shows pins for the moonwells that work for Tailoring's Mooncloth.", page = "generalSettings.interface.leveling", shown = function(self) return self.moonwellProvider end },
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
    { version = "1.55.0", feature = "Hunters: the ranged swing timer's color shows whether your target is in melee, the dead zone or shooting range.", page = "generalSettings.interface.combat", shown = function() return SwingTimerRangedFrame end },
    { version = "1.54.2", fix = "Talents: the Respec cost label is gone, since the game rarely shares that price." },
    { version = "1.54.1", fix = "Craft Profit: at a rank cap, the Level route starts with training the next rank." },
    { version = "1.54.0", fix = "Craft Profit: the Level route now plans past your rank's skill cap." },
    { version = "1.53.1", fix = "Craft Profit: a profession you unlearn leaves the list right away." },
    { version = "1.53.0", feature = "Craft Profit (needs Auctionator): one button learns, buys or crafts your next Level route step. Open a profession, then its Craft Profit tab.", shown = CraftProfit },
    { version = "1.52.0", feature = "Y and N keys: answer the game's pop-ups from the keyboard. Turn on Y/N for Yes/No Dialogs in the Shortcuts settings.", page = "generalSettings.shortcuts", shown = function(self) return self.dialogKeysWatcher end },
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
    { version = "1.48.0", feature = "Low buffs: reminder icons come back before a buff ends, not only after. Set Low Buff Minutes in the Reminders settings.", page = "remindersSettings" },
    { version = "1.47.4", fix = "Raid frames no longer hitch when you leave combat." },
    { version = "1.47.3", fix = "Craft Profit opens without a hitch and stops redrawing while items load." },
    { version = "1.47.1", fix = "Craft Profit's Level route and scans no longer cause brief hitches." },
    { version = "1.46.2", fix = "Craft Profit: the Count auction sales box is gone; crafts count as vendor sales." },
    { version = "1.46.1", fix = "Craft Profit: Level route notes are short lines; hover one for detail." },
    { version = "1.46.0", feature = "CPU by AddOn: see which add-ons use the most CPU, in a panel beside the game menu's AddOn List.", page = "generalSettings.addonList" },
    { version = "1.45.0", feature = "Craft Profit (needs Auctionator): plan the cheapest way to level a profession. Open the profession, then its Craft Profit tab and Level route.", shown = CraftProfit },
    { version = "1.44.1", fix = "Craft Profit: Value uses your usual price and marks price spikes in orange." },
    { version = "1.44.0", fix = "Craft Profit: a new Return column, and click a column name to sort." },
    { version = "1.43.3", fix = "Craft Profit: the profession you pick in its dropdown now stays picked." },
    { version = "1.43.2", fix = "Craft Profit: a roomier, centred header." },
    { version = "1.43.0", fix = "Settings regrouped under three headers, each feature's options under its own switch. Nothing was reset." },
    { version = "1.42.3", fix = "Shorter tooltips and option descriptions." },
    { version = "1.42.2", feature = "Gear sets: move a whole set to or from the bank. With the bank open, click To Bags or To Bank on its row in the character window.", shown = function(self) return self.gearSetBankEvents end },
    { version = "1.41.0", fix = "Flasks get their own reminder icon beside Elixirs, each with its own switch.", page = "remindersSettings" },
    { version = "1.40.1", fix = "Bar Anchor: pick which end of the reminder bar stays put as icons change.", page = "remindersSettings" },
    { version = "1.40.0", fix = "Talent Build now also takes builds pasted as text from Wowhead's Forever calculator.", page = "generalSettings.interface.talents" },
    { version = "1.39.3", fix = "Talent Build: Save now closes the popup once your build is saved." },
    { version = "1.39.2", fix = "Raid frames (Forever): party frames no longer go missing after joining a party in combat." },
    { version = "1.39.1", fix = "Talent Build: the dark background no longer pokes out past the gold border." },
    { version = "1.39.0", feature = "Warlocks: when you have no Healthstone or Soulstone, a reminder icon appears; click it to create one.", page = "remindersSettings", shown = BeforeCataclysm },
    { version = "1.38.2", fix = "Talent Build: a quieter talent window, with your next talent glowing gold.", page = "generalSettings.interface.talents" },
    { version = "1.38.1", fix = "Talent Build: Warlock links from Wowhead's Forever calculator now work." },
    { version = "1.38.0", feature = "Talent Build: paste a Wowhead Forever build and the talent window highlights it. Use its Talent Build button.", page = "generalSettings.interface.talents" },
    { version = "1.37.2", feature = "Rested XP: when you log in, a small window lists your other characters with plenty of rested XP.", page = "generalSettings.interface.leveling" },
    { version = "1.36.0", feature = "Mages: when you run low on food or water, a reminder icon appears; click it to conjure more.", page = "remindersSettings", shown = BeforeCataclysm },
    { version = "1.35.8", fix = "Offline characters' rested XP now counts the Well Rested legacy talent.", page = "bankCacheSettings" },
    { version = "1.35.7", fix = "Fixed an error when inspecting some players." },
    { version = "1.35.6", fix = "Fixed missing channel messages in dungeons and raids; new chat tabs ask for a reload.", page = "chatModuleSettings" },
    { version = "1.35.5", fix = "Highlight Cheapest Item skips reusable items such as sleeping bags.", page = "bagModuleSettings.highlightSettings" },
    { version = "1.35.4", fix = "Better LFG: an All option ticks or clears every excluded class." },
    { version = "1.35.2", fix = "Highlight Cheapest Item skips reagents such as runes, candles and Soul Shards.", page = "bagModuleSettings.highlightSettings" },
    { version = "1.35.0", feature = "Elixirs: a reminder icon drinks the elixirs in your bags with one click. Its switch is in the Reminders settings.", page = "remindersSettings" },
    { version = "1.34.1", fix = "Notes here about a setting now have a button that opens it." },
    { version = "1.33.0", feature = "SUI Bandage: a macro that uses your best bandage on yourself. Turn on Bandage Macro in the Reminders settings.", page = "remindersSettings" },
    { version = "1.32.0", fix = "This window: see what changed after each update.", page = "generalSettings.shortcuts" },
}

ScarletUI.whatsNewNotes = NOTES -- for tests/whats-new.lua

local ICON = "Interface\\Icons\\INV_Misc_Note_01"
local WIDTH, MAX_BODY = 520, 412
local WIDE, NARROW = WIDTH - 40, WIDTH - 60 -- the body, without and with the scroll bar beside it
local BUTTON_HEIGHT, TEXT_TOP = 22, 4 -- a link row's button, and its text's offset
local INDENT = 12 -- the listed fixes, under their line
local frame, heading, scroll, body, optOut
local pools = { line = {}, link = {}, fold = {} }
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

-- What to show, of the notes newer than `seen` up to `current` (every note when
-- `all`): the features this client has, and the fixes.
local function Content(seen, current, all)
    local features, fixes = {}, {}
    for _, note in ipairs(NOTES) do
        if all or (Newer(note.version, seen) and not Newer(note.version, current)) then
            if note.fix then
                fixes[#fixes + 1] = note
            elseif (not note.shown or note.shown(ScarletUI)) and (not note.page or ScarletUI:SettingsLinkName(note.page)) then
                features[#features + 1] = note
            end
        end
    end
    return { features = features, fixes = fixes }
end

local function Text(parent, font, width)
    local text = parent:CreateFontString(nil, "ARTWORK", font)
    text:SetJustifyH("LEFT")
    text:SetWidth(width)
    return text
end

local MAKE = {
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

-- A fix with a button opening `page`, at `y`; returns its height.
local function Link(y, text, page, button)
    local row = Next("link", y, INDENT)
    row.page = page
    row.label:SetWidth(WIDTH - 224 - INDENT) -- a 12px gap to the button
    row.rest:SetWidth(WIDTH - 72 - INDENT)
    row.button:SetText(button)
    local height = math.max(26, TEXT_TOP + Wrap(row.label, row.rest, text)) + 10
    row:SetSize(WIDTH - 72 - INDENT, height)
    return height
end

-- A line of plain text at `y`; returns its height.
local function Line(y, text, x)
    local line = Next("line", y, x)
    line:SetText(text)
    return line:GetStringHeight()
end

local Render
-- Lays everything out; returns the height.
local function Layout()
    used = { line = 0, link = 0, fold = 0 }
    local y = 0
    for _, note in ipairs(shown.features) do y = y + Line(y, "- " .. note.feature) + 10 end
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
                y = y + Link(y, text, note.page, name) - 4
            else
                y = y + Line(y, text, INDENT) + 6
            end
        end
    end
    return y
end

function Render()
    heading:SetText(#shown.features > 0 and "New features"
        or #shown.fixes > 0 and "Smaller changes and fixes only."
        or "Nothing new to show.")
    local y = Layout()
    local width = y > MAX_BODY and NARROW or WIDE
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

    heading = Text(frame, "GameFontNormal", WIDTH - 92)
    heading:SetPoint("TOPLEFT", 72, -34)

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
    if #content.features > 0 then Open(content) end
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

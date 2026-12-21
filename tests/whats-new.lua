-- Run from the addon root: python tools/run-tests.py
-- The What's new window (Modules/WhatsNew.lua): shown once per account after an
-- update with news, a card per feature and the fixes folded into one line;
-- never on a fresh install (which records the version); not for an update with
-- only fixes or no note; waits out combat; the opt-out stops it and /sui
-- whatsnew still opens it. Cards and notes about a setting get a button to it.
-- Every note is marked news or fix: tools/release.py runs this before a release,
-- so no check here may depend on which notes are the newest.
local mock = dofile("tests/mock.lua")
local function noop() end

local version = "1.33.0"
-- Stands in for the real notes; nil for those.
local notes = {
    { version = "1.35.1", fix = "Swapping gear no longer stutters." },
    { version = "1.35.0", fix = "Tooltips no longer flicker." },
    { version = "1.33.0", news = "SUI Bandage macro", text = "Uses your best bandage on yourself.", page = "remindersSettings" },
    { version = "1.32.0", fix = "Bar Anchor: pick which end of the reminder bar stays put as icons change.", page = "remindersSettings" },
}

-- A group shows only with a setting in it; each gets one unless given others.
local function Group(name, args)
    return { type = "group", name = name, args = args or { setting = { type = "toggle", name = name .. " setting", get = function() end } } }
end
local function Options()
    return { args = {
        generalSettings = Group("General", {
            interface = Group("Interface", { combat = Group("Mana Bar and Swing Timer"), leveling = Group("Leveling"), talents = Group("Talents") }),
            addonList = Group("AddOn List"),
            moveFrames = Group("Move Frames"),
            minimap = Group(""),
            tracking = Group("Gathering Tracking"),
            shortcuts = Group("Shortcuts"),
        }),
        fishingSettings = Group("Fishing"),
        CVarModuleSettings = Group("CVars"),
        chatModuleSettings = Group("Chat"),
        bagModuleSettings = Group("Bags"),
        actionBarTogglesSettings = Group("Action Bars"),
        remindersSettings = Group("Reminders"),
        auctionSettings = Group("Craft Profit"),
        statDisplaySettings = Group("Stat Display"),
    } }
end

-- mock.reset() clears every fake, so each login defines them again.
local function Fakes()
    -- Check buttons remember their state.
    mock.templates.UICheckButtonTemplate = function(f)
        f.SetChecked = function(self, on) self.checked = on and true or false end
        f.GetChecked = function(self) return self.checked end
    end

    C_AddOns = { IsAddOnLoaded = function() return false end, GetAddOnMetadata = function() return version end }
    LibStub = function()
        return { NewAddon = function() return {} end, NotifyChange = noop, RegisterCallback = noop }
    end
    UISpecialFrames, SOUNDKIT, StaticPopupDialogs = {}, {}, {}
    PlaySound, StaticPopup_Show, StaticPopup_Hide, StaticPopup_Visible = noop, noop, noop, noop
    UnitClass = function() return "Hunter", "HUNTER" end
    GetBindingText = function(key) return key == "SPACE" and "Space" or key end
end

-- A login or /reload with saved settings `saved` (nil: a fresh install), filled
-- with the defaults as AceDB would.
local function Fill(target, defaults)
    for key, value in pairs(defaults) do
        if type(value) == "table" then
            target[key] = type(target[key]) == "table" and target[key] or {}
            Fill(target[key], value)
        elseif target[key] == nil then
            target[key] = value
        end
    end
    return target
end
local printed
local function Login(saved)
    mock.reset()
    Fakes()
    ScarletUIWhatsNew, ScarletUIWelcome, SUI_CombatPropertyText = nil, nil, CreateFrame("Frame")
    dofile("ScarletUI.lua")
    for _, name in ipairs({ "Database", "Helpers", "SettingsFrame", "Welcome", "WhatsNew" }) do
        assert(loadfile("Modules/" .. name .. ".lua"))("ScarletUI", {}) -- the client passes the folder name
    end
    if notes then
        local list = ScarletUI.whatsNewNotes
        for i = #list, 1, -1 do list[i] = nil end
        for i, note in ipairs(notes) do list[i] = note end
    end
    -- What the modules not loaded here set up on Forever.
    ScarletUI.moonwellProvider, ScarletUI.dialogKeysWatcher, ScarletUI.craftProfitSupported = {}, {}, true
    ScarletUI.ApplyDialogKeys, ScarletUI.CanOpenCraftRoute = noop, function() return true end
    SwingTimerRangedFrame, ScarletUI.weaponReminderFrame = {}, {}
    printed = {}
    ScarletUI.Print = function(_, msg) printed[#printed + 1] = msg end
    ScarletUI.Options = Options
    ScarletUI.InitializeEditMode = noop
    ScarletUI.Setup = function(self)
        self:SetupWelcome()
        self:SetupWhatsNew()
    end
    -- Forever's swing timers and a hunter's dead zone are set up.
    ScarletUI.UpdateSwingOnlyBars, ScarletUI.hunterDeadZoneOverlay = noop, {}
    ScarletUIDB = saved
    ScarletUI:PrepareCVarSettings()
    ScarletUI.db = { sv = ScarletUIDB, global = Fill(ScarletUIDB.global, ScarletUI.defaults.global),
        char = Fill({}, ScarletUI.defaults.char), RegisterCallback = noop }
    ScarletUI:OnEnable()
    mock.fire("PLAYER_ENTERING_WORLD")
    mock.wait(2)
end

local function Window() return ScarletUIWhatsNew end
local function Shown() return Window() ~= nil and Window().shown end
-- Every text shown in the window, in one string (a row wrapped around its
-- button reads as one paragraph).
local function Texts()
    local list = {}
    for _, f in ipairs(mock.frames) do
        local visible, node = true, f
        while node do
            if not node.shown then visible = false end
            if node == Window() then break end
            node = node.parent
        end
        if node == Window() and visible and f.text then list[#list + 1] = f.text end
    end
    return table.concat(list, " ")
end
-- The cards shown, top first, as { title, text, button }.
local function Cards()
    local list = {}
    for _, f in ipairs(mock.frames) do
        if f.title and f.desc and f.button and f.template == "BackdropTemplate" and f.shown then list[#list + 1] = f end
    end
    table.sort(list, function(a, b) return a.points[1][3] > b.points[1][3] end)
    for i, f in ipairs(list) do list[i] = { title = f.title.text, text = f.desc.text, button = f.button, y = -f.points[1][3], frame = f } end
    return list
end
-- The line folding the fixes, or nil.
local function Fold()
    for _, f in ipairs(mock.frames) do
        if f.arrow and f.label and f.shown and f:IsVisible() and f.label.text:find("smaller change", 1, true) then return f end
    end
end
local function Unfold() Fold().scripts.OnClick(Fold()) end
local function OptOut()
    for _, f in ipairs(mock.frames) do
        if f.template == "UICheckButtonTemplate" and f.parent == Window() then return f end
    end
end

-- 1. A fresh install: the welcome window, no What's new, the version recorded.
Login(nil)
assert(ScarletUI.db.global.welcome == "pending" and ScarletUIWelcome and ScarletUIWelcome.shown)
assert(not Shown(), "A fresh install sees the welcome window only")
assert(ScarletUI.db.global.whatsNewSeen == "1.33.0", "and starts counting from this version")
ScarletUI.db.global.welcome = "done"
Login(ScarletUIDB)
assert(not Shown(), "Nothing new on the next login")
print("PASS: a fresh install gets no What's new and records the version")

-- 2. An install from before the window: on the release adding it, the window
-- leads with what Scarlet UI does unasked, then the cards. Once.
Login({ global = { CVarModule = { onboarding = "done", enabled = true } } })
assert(Shown(), "Existing installs see it on the update")
local text = Texts()
assert(text:find("Things Scarlet UI does that you may not know about", 1, true))
assert(text:find("SUI Bandage macro", 1, true))
assert(text:find("Swing timer bars are hidden", 1, true) and text:find("Dead zone", 1, true))
assert(text:find("Space casts Fishing and hooks the bobber, applying a lure first", 1, true) and text:find("copied to your other characters", 1, true))
assert(not text:find("Looking for Group", 1, true), "No row without its settings page on this client")
-- Each row's button opens the settings page that turns it off.
local button
for _, f in ipairs(mock.frames) do
    if f.template == "UIPanelButtonTemplate" and f.text == "Gathering Tracking" then button = f end
end
assert(button, "The button names the page it opens")
button.scripts.OnClick(button)
assert(ScarletUISettings and ScarletUISettings.shown)
assert(text:find("Swing timer bars", 1, true) < text:find("SUI Bandage macro", 1, true), "Those come first")
assert(ScarletUI.db.global.whatsNewSeen == "1.33.0")
Login(ScarletUIDB)
assert(not Shown(), "Not again for the same version")
-- The lure clause follows Auto Apply Lures.
ScarletUI.db.global.fishingModule.autoLure = false
ScarletUI:ShowWhatsNew()
assert(Texts():find("Space casts Fishing and hooks the bobber. Turn off", 1, true))
ScarletUI.db.global.fishingModule.autoLure = true
Window():Hide()
-- Restore Defaults is not an update: the version seen survives it.
ScarletUI.db.ResetDB = function(db) db.global = Fill({}, ScarletUI.defaults.global) end
ScarletUI.Setup = noop
ScarletUI:ResetDefaults()
assert(ScarletUI.db.global.whatsNewSeen == "1.33.0", "Kept across a reset")
mock.fire("PLAYER_ENTERING_WORLD")
mock.wait(2)
assert(not Shown(), "No window after a reset")
print("PASS: shown once after a version change, leading with what Scarlet UI does unasked")

-- 3. A release with no note shows nothing, but still counts as seen.
version = "1.33.1"
Login(ScarletUIDB)
assert(not Shown() and ScarletUI.db.global.whatsNewSeen == "1.33.1")
print("PASS: a version with no note shows nothing")

-- 4. A later update from a seen version: only the newer entries, no surprises.
version = "1.33.0"
ScarletUI.db.global.whatsNewSeen = "1.32.0"
Login(ScarletUIDB)
assert(Shown())
text = Texts()
assert(text:find("SUI Bandage macro", 1, true) and not text:find("may not know about", 1, true))
print("PASS: later updates list only what is new")

-- 5. Combat: it waits for combat to end.
ScarletUI.db.global.whatsNewSeen = "1.32.0"
Login(ScarletUIDB)
Window():Hide()
ScarletUI.db.global.whatsNewSeen = "1.32.0"
mock.combat(true)
mock.fire("PLAYER_ENTERING_WORLD")
mock.wait(2)
assert(not Shown(), "Not in combat")
assert(ScarletUI.db.global.whatsNewSeen == "1.32.0", "Not counted as seen yet")
mock.combat(false)
mock.fire("PLAYER_REGEN_ENABLED")
assert(Shown() and ScarletUI.db.global.whatsNewSeen == "1.33.0", "Shown once combat ends")
print("PASS: waits out combat")

-- 6. The opt-out: the window's box turns it off (the /sui toggle is the same
-- setting); /sui whatsnew still opens it, with everything.
local box = OptOut()
assert(box and not box.checked)
box.checked = true
box.scripts.OnClick(box)
assert(ScarletUI.db.global.whatsNew == false)
ScarletUI.db.global.whatsNewSeen = "1.32.0"
Login(ScarletUIDB)
assert(not Shown(), "Off: no window after an update")
assert(ScarletUI.db.global.whatsNewSeen == "1.32.0")
ScarletUI:SlashCommand("whatsnew")
assert(Shown() and OptOut().checked, "/sui whatsnew opens it anyway, the box ticked")
text = Texts()
assert(text:find("may not know about", 1, true) and text:find("SUI Bandage macro", 1, true))
-- Turned back on, the missed update shows at the next login.
ScarletUI.db.global.whatsNew = true
Login(ScarletUIDB)
assert(Shown())
print("PASS: the opt-out stops it, and /sui whatsnew still opens it")

-- 7. A button on a card or a fix opens its settings page. Without the page on this client, a fix shows alone and
-- the card, for something this client can't do, not at all.
local function ShownButton(text)
    for _, f in ipairs(mock.frames) do
        if f.template == "UIPanelButtonTemplate" and f.text == text and f:IsVisible() then return f end
    end
end
ScarletUI:ShowWhatsNew()
Unfold()
local anchor = "Bar Anchor: pick which end"
assert(Texts():find(anchor, 1, true))
local bandage
for _, card in ipairs(Cards()) do if card.title == "SUI Bandage macro" then bandage = card end end
assert(bandage and bandage.button.text == "Reminders" and bandage.button.shown, "The bandage card has a Reminders button")
if ScarletUISettings then ScarletUISettings:Hide() end
bandage.button.scripts.OnClick(bandage.button)
assert(ScarletUISettings and ScarletUISettings.shown, "It opens the settings")
Window():Hide()
ScarletUISettings:Hide()
ScarletUI.Options = function()
    local options = Options()
    options.args.remindersSettings = nil
    return options
end
ScarletUI:ShowWhatsNew()
Unfold()
assert(Texts():find(anchor, 1, true), "A fix is still listed without the page")
assert(not Texts():find("SUI Bandage macro", 1, true), "The card isn't")
assert(not ShownButton("Reminders"), "and nothing links there")
print("PASS: notes about a setting have a button that opens it")

-- 8. A row's text wraps around its button: the lines beside the button stay
-- narrow, the rest runs the row's full width a line's spacing below, as one
-- paragraph. Text that fits beside the button stays one string. Rows sit one
-- under the other with no overlap or gap, and the body holds them all.
Window():Hide()
ScarletUI.Options = Options
-- The visible link rows, top first, each with its offset in the body.
local function Rows()
    local rows = {}
    for _, f in ipairs(mock.frames) do
        if f.label and f.rest and f.shown then
            local _, _, offset = f:GetPoint()
            rows[#rows + 1] = { row = f, y = -offset }
        end
    end
    table.sort(rows, function(a, b) return a.y < b.y end)
    return rows
end
local function Words(text)
    local list = {}
    for word in text:gmatch("%S+") do list[#list + 1] = word end
    return list
end
-- At 1 per character every row fits beside its button: the whole texts.
mock.charWidth = 1
ScarletUI:ShowWhatsNew()
Unfold()
local whole = {}
for i, r in ipairs(Rows()) do
    assert(not r.row.rest.shown, "Everything fits beside the button")
    whole[i] = r.row.label.text
end
assert(#whole >= 5, "Rows for the surprises and the notes with a page")
local function Check(width, spacing)
    mock.charWidth = width
    for _, f in ipairs(mock.frames) do
        if f.label and f.rest then f.label.spacing, f.rest.spacing = spacing, spacing end
    end
    ScarletUI:ShowWhatsNew()
    Unfold()
    local rows, single, split = Rows(), 0, 0
    assert(#rows == #whole)
    for i, r in ipairs(rows) do
        local row, label, rest = r.row, r.row.label, r.row.rest
        assert(label:GetNumLines() <= 2, "The text beside the 22px button takes its two lines at most")
        local textHeight
        if rest.shown then
            split = split + 1
            assert(label:GetNumLines() == 2)
            assert(label.width == row.width - 152 and rest.width == row.width, "Narrow beside the button, full width under it")
            local _, anchor, to, x, y = rest:GetPoint()
            assert(anchor == label and to == "TOPLEFT" and x == 0 and y == -(label:GetStringHeight() + spacing),
                "Right under the narrow part, a line's spacing below")
            local a, b, c = Words(label.text), Words(rest.text), Words(whole[i])
            assert(#a + #b == #c, "No word lost or repeated")
            for j, word in ipairs(c) do assert(word == (a[j] or b[j - #a]), "Every word in order") end
            -- No more words fit beside the button.
            local narrow = label.text
            label.text = narrow .. " " .. b[1]
            assert(label:GetNumLines() > 2, "As many words as fit beside the button")
            label.text = narrow
            textHeight = label:GetStringHeight() + spacing + rest:GetStringHeight()
        else
            single = single + 1
            assert(label.text == whole[i], "A text that fits beside the button stays whole")
            textHeight = label:GetStringHeight()
        end
        assert(row.height == math.max(26, 4 + textHeight) + 10, "The row is as tall as its text")
        local nextRow = rows[i + 1]
        if nextRow then assert(nextRow.y >= r.y + row.height - 4, "Rows don't overlap") end
    end
    -- The last note is a row: the body ends under it.
    local last = rows[#rows]
    assert(last.row.parent.height == last.y + last.row.height - 4, "The body ends under the last row")
    return single, split
end
local single, split = Check(6, 0)
assert(single > 0 and split > 0, "Short texts stay whole, long ones wrap")
single, split = Check(6, 3)
assert(single > 0 and split > 0)
Check(8, 0)
local tracking
for _, r in ipairs(Rows()) do
    if r.row.label.text:find("^Find Minerals") then tracking = r.row end
end
assert(tracking and tracking.rest.shown and tracking.rest.text:find("Always Find Herbs%.$"), "The tracking row wraps under its button")
mock.charWidth = 6
print("PASS: a row's text wraps around its button")

-- 9. A card's own button: Turn on switches the option on and the card then
-- links to its settings; Open opens the Level route, or the settings page
-- while Craft Profit can't open.
Window():Hide()
local function Update(seen)
    ScarletUI.db.global.whatsNewSeen = seen
    Login(ScarletUIDB)
end
local function CardOf(title)
    for _, card in ipairs(Cards()) do if card.title == title then return card end end
end
local ROUTE, YES_NO = "Level a profession", "Answer pop-ups with Y and N"
notes = nil
Update("1.33.0")
ScarletUI:ShowWhatsNew()
local applied, opened = 0, 0
ScarletUI.ApplyDialogKeys = function() applied = applied + 1 end
ScarletUI.OpenCraftRoute = function() opened = opened + 1 end
local on = CardOf(YES_NO)
assert(on and on.button.text == "Turn on", "The Y and N card turns the option on")
on.button.scripts.OnClick(on.button)
assert(ScarletUI.db.global.dialogKeys == true and applied == 1)
on = CardOf(YES_NO)
assert(on.button.text == "Scarlet UI" and on.text == "Y presses the first button, N the second.", "The card follows the switch")
local route = CardOf(ROUTE)
assert(route and route.button.text == "Open" and Cards()[1].title == ROUTE, "The Level route's card is first and opens it")
route.button.scripts.OnClick(route.button)
assert(opened == 1)
ScarletUI.CanOpenCraftRoute = function() return false end
ScarletUI:ShowWhatsNew()
assert(CardOf(ROUTE).button.text == "Craft Profit")
-- A feature this client lacks has no card.
ScarletUI.craftProfitSupported = nil
ScarletUI:ShowWhatsNew()
assert(not CardOf(ROUTE))
print("PASS: a card's button turns on or opens the feature")

-- 10. An update with only fixes opens nothing at login and counts as seen; by
-- hand the window shows them.
notes = {
    { version = "2.0.2", fix = "Second fix." },
    { version = "2.0.1", fix = "First fix." },
    { version = "2.0.0", news = "Maps", text = "Pins." },
}
version = "2.0.2"
Update("2.0.0")
assert(not Shown() and ScarletUI.db.global.whatsNewSeen == "2.0.2", "Only fixes: no window")
ScarletUI:SlashCommand("whatsnew")
assert(Shown() and Fold().label.text == "2 smaller changes and fixes", "By hand it opens")
Unfold()
assert(Texts():find("First fix.", 1, true) and Texts():find("Second fix.", 1, true), "with the fixes")
print("PASS: an update with only fixes opens nothing by itself")

-- 11. Several versions on one feature are one card, saying what the newest
-- says; a lone fix reads as one; news alone has no fold.
version = "2.3.0"
notes = {
    { version = "2.3.0", news = "Maps", text = "Newest." },
    { version = "2.2.0", news = "Maps", text = "Older." },
    { version = "2.1.1", fix = "A fix." },
    { version = "2.1.0", news = "Bags", text = "Sorts." },
}
Update("2.0.0")
local cards = Cards()
assert(#cards == 2 and cards[1].title == "Maps" and cards[1].text == "Newest." and cards[2].title == "Bags")
assert(not cards[1].button.shown, "No page, no button")
for index, card in ipairs(cards) do
    assert(card.y == (index - 1) * 64 and card.frame.width == 480 and card.frame.height == 58, "Cards of one height, one under the other")
end
assert(not Texts():find("Version", 1, true), "No version headings")
assert(Texts():find("Two things you can use now.", 1, true) and Fold().label.text == "1 smaller change or fix")
Update("2.1.1")
assert(#Cards() == 1 and Texts():find("One thing you can use now.", 1, true) and not Fold())
print("PASS: versions on one feature share its card")

-- 12. Every real note is marked news or fix, newest first, on one short line.
-- Problem(notes) says what is wrong with a list, or nil.
local KEYS = { version = true, news = true, fix = true, text = true, page = true, shown = true, button = true, click = true, top = true }
local function Order(v)
    local a, b, c = tostring(v):match("^(%d+)%.(%d+)%.(%d+)$")
    return a and a * 1e6 + b * 1e3 + c
end
local function Problem(list)
    local last, features = math.huge, {}
    for _, note in ipairs(list) do
        local at = "note " .. tostring(note.version) .. ": "
        local order = Order(note.version)
        if not order then return at .. "version must be MAJOR.MINOR.PATCH" end
        if order > last then return at .. "notes go newest first" end
        last = order
        for key in pairs(note) do if not KEYS[key] then return at .. "unknown field " .. tostring(key) end end
        if (note.news == nil) == (note.fix == nil) then return at .. "mark it news = \"feature\" or fix = \"text\"" end
        local mark = note.news or note.fix
        if type(mark) ~= "string" or mark == "" then return at .. "the mark holds its text" end
        if note.news and features[note.news] then return at .. "a newer note on " .. note.news .. " replaces this one: delete it" end
        features[note.news or 0] = note.news
        if note.news and not note.text then return at .. "news needs a text saying what players can do" end
        if note.fix and note.text then return at .. "a fix's text is the mark itself" end
        if (mark .. (type(note.text) == "string" and note.text or "")):find("/sui", 1, true) then return at .. "don't send players to /sui: give it a page" end
        if note.button and not note.click then return at .. "a button needs a click" end
        if type(note.text) == "string" and #note.text > 60 or note.news and #note.news > 30 then return at .. "too long for its card's line" end
    end
end
notes = nil
Login(ScarletUIDB)
local real = ScarletUI.whatsNewNotes
assert(#real > 50, "The real notes")
assert(not Problem(real), Problem(real))
-- The check catches a new note put on top without a mark, or half marked.
local function With(note)
    local list = { note }
    for _, old in ipairs(real) do list[#list + 1] = old end
    return Problem(list)
end
assert(not With({ version = "9.0.0", fix = "Fine." }) and not With({ version = "9.0.0", news = "Fine", text = "Fine." }))
assert(With({ version = "9.0.0", text = "No mark." }):find("mark it news", 1, true))
assert(With({ version = "9.0.0", lines = { "The old shape." } }))
assert(With({ version = "9.0.0", news = "Both", text = "Both.", fix = "Both." }) and With({ version = "9.0.0", news = "No text" }))
assert(With({ version = "1.0.0", fix = "Out of order." }))
assert(With({ version = "9.0.0", fix = "Type /sui." }))
local feature
for _, note in ipairs(real) do feature = feature or note.news end
assert(With({ version = "9.0.0", news = feature, text = "Again." }):find("delete it", 1, true), "A superseded note is dropped")
print("PASS: every note is marked news or fix, and an unmarked one fails")

-- 13. The real notes in the whole addon, last seen on 2026-12-18 (v1.42.3 to
-- v1.49.0 came out that day): a card for each feature this client has, none
-- twice; the fixes in one line, closed, that opens to list each and closes
-- again. The same with new notes on top, marked as CLAUDE.md says: adding one
-- must never fail this file, or release.py refuses the release.
local addon = dofile("tests/fixtures/addon.lua")(mock)
-- Whether this client should show a note's card.
local function Has(note)
    return (not note.shown or note.shown(ScarletUI, ScarletUI.db.global)) and (not note.page or ScarletUI:SettingsLinkName(note.page))
end
local function CheckReal(...)
    addon.Load("FOREVER")
    local db, list = ScarletUI.db.global, ScarletUI.whatsNewNotes
    db.welcome, db.CVarModule.onboarding = "done", "done"
    for i, note in ipairs({ ... }) do
        for j = #list, 1, -1 do if note.news and list[j].news == note.news then table.remove(list, j) end end
        table.insert(list, i, note)
    end
    assert(not Problem(list), Problem(list))
    local newest = list[1].version
    ScarletUI.AddOnVersion = function() return newest end
    for _, seen in ipairs({ "1.42.2", "1.42.3", "1.43.0", "1.44.1", "1.45.0", "1.46.2", "1.47.4", "1.48.0", "1.49.0" }) do
        if Shown() then Window():Hide() end
        db.whatsNewSeen = seen
        ScarletUI:CheckWhatsNew()
        assert(Shown() and db.whatsNewSeen == newest, "News since " .. seen)
        local due, fixes, features = {}, 0, 0
        for _, note in ipairs(list) do
            if Order(note.version) > Order(seen) then
                if note.fix then fixes = fixes + 1
                elseif Has(note) then due[note.news], features = true, features + 1 end
            end
        end
        local once = {}
        for _, card in ipairs(Cards()) do
            assert(not once[card.title], card.title .. " shows twice since " .. seen)
            assert(due[card.title] and card.text ~= "", card.title .. " is news since " .. seen .. " and says what it does")
            once[card.title] = true
        end
        assert(#Cards() == features and features >= 3, "A card for every feature since " .. seen)
        assert(Fold().label.text == fixes .. " smaller changes and fixes", "One line for the others since " .. seen)
        local function Listed()
            local text, count = Texts(), 0
            for _, note in ipairs(list) do
                if note.fix and text:find(note.fix, 1, true) then
                    count = count + 1
                    assert(Order(note.version) > Order(seen), "Listed only if since the last login: " .. note.version)
                end
            end
            return count
        end
        assert(Listed() == 0, "Closed at first")
        Unfold()
        assert(Listed() == fixes, "Every fix the line counts is listed")
        assert(Cards()[1].frame.width == 460, "The cards make room for the scroll bar")
        Unfold()
        assert(Listed() == 0, "It closes again")
        Unfold()
    end
    ScarletUI:ShowWhatsNew()
    assert(not Texts():find("- ", 1, true), "Closed each time the window opens")
end
CheckReal()
CheckReal({ version = "9.0.1", fix = "A new marked fix." })
CheckReal({ version = "9.0.0", news = "New thing", text = "Does a thing." }, { version = "9.0.0", fix = "And a fix." })
CheckReal({ version = "9.0.0", news = "Rested XP at login", text = "Now does more.", page = "generalSettings.interface.leveling" })
print("PASS: a card per feature after an update, none twice, and the fixes fold; new notes keep passing")

-- 14. On every client, as a hunter: the cards are only what that client has,
-- whatever the class, under the buttons' real labels.
local OLD = { VANILLA = true, TBC = true, FOREVER = true }
local FOREVER = { FOREVER = true }
local ONLY = { ["Level a profession"] = FOREVER, ["Hunters: target range"] = FOREVER, ["Follow a talent build"] = FOREVER,
    ["Warlocks: missing stones"] = OLD, ["Mages: food and water"] = OLD }
local LABELS = { ["Hunters: target range"] = "Timers", ["CPU use by add-on"] = "AddOn List", ["Buffs running low"] = "Reminders" }
for _, client in ipairs(mock.CLIENTS) do
    addon.Load(client)
    ScarletUI:ShowWhatsNew()
    for _, note in ipairs(ScarletUI.whatsNewNotes) do
        if note.news then
            local card, only = CardOf(note.news), ONLY[note.news]
            assert((card ~= nil) == (Has(note) and true or false), client .. ": " .. note.news)
            if only then assert((card ~= nil) == (only[client] or false), client .. " has no " .. note.news) end
            if card and LABELS[note.news] then assert(card.button.text == LABELS[note.news], client .. ": " .. card.button.text) end
        end
    end
    -- Weapon buffs are reminded of only before Wrath.
    local buffs = CardOf("Buffs running low")
    assert((buffs.text:find("weapon", 1, true) ~= nil) == (OLD[client] or false), client .. ": " .. buffs.text)
end
print("PASS: each client's cards are only what it has")

-- Run from the addon root: python tools/run-tests.py
-- The What's new window (Modules/WhatsNew.lua): shown once per account after an
-- update with a new feature, listing the features added since the version last
-- seen, and the fixes only in the folded list under them; never on a fresh
-- install (which records the version); not for an update with only fixes or no
-- note; waits out combat; the opt-out stops it and /sui whatsnew still opens it.
-- Every note is marked feature or fix: tools/release.py runs this before a
-- release, so no check here may depend on which notes are the newest.
local mock = dofile("tests/mock.lua")
local function noop() end

local version = "1.33.0"
-- Stands in for the real notes; nil for those.
local notes = {
    { version = "1.35.1", fix = "Swapping gear no longer stutters." },
    { version = "1.35.0", fix = "Tooltips no longer flicker." },
    { version = "1.33.0", feature = "SUI Bandage: a macro that uses your best bandage on yourself.", page = "remindersSettings" },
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
    ScarletUI.ApplyDialogKeys = noop
    SwingTimerRangedFrame, ScarletUI.weaponReminderFrame = {}, {}
    printed = {}
    ScarletUI.Print = function(_, msg) printed[#printed + 1] = msg end
    ScarletUI.Options = Options
    ScarletUI.InitializeEditMode = noop
    ScarletUI.Setup = function(self)
        self:SetupWelcome()
        self:SetupWhatsNew()
    end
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
-- The new features listed, top first, as { text, y }: the lines at the left
-- edge (the fixes are stepped in under their line).
local function Features()
    local list = {}
    for _, f in ipairs(mock.frames) do
        if f.kind == "FontString" and f.parent.scrollFrame and f:IsVisible() and f.points[1][2] == 0 then
            list[#list + 1] = { text = f.text, y = -f.points[1][3], frame = f }
        end
    end
    table.sort(list, function(a, b) return a.y < b.y end)
    return list
end
-- Whether a feature note is listed, and every visible button's label.
local function Listed(note)
    for _, line in ipairs(Features()) do if line.text == "- " .. note.feature then return true end end
    return false
end
local function Buttons()
    local list = {}
    for _, f in ipairs(mock.frames) do
        local node = f
        while node and node ~= Window() do node = node.parent end
        if node and f.template == "UIPanelButtonTemplate" and f:IsVisible() then list[#list + 1] = f.text end
    end
    return table.concat(list, ", ")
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

-- 2. An install from before the window: on the release adding it, the
-- features. Once.
Login({ global = { CVarModule = { onboarding = "done", enabled = true } } })
assert(Shown(), "Existing installs see it on the update")
local text = Texts()
-- Only the features and the fold: no intro, no cards, no buttons but Close.
assert(#Features() == 1 and Features()[1].text == "- SUI Bandage: a macro that uses your best bandage on yourself." and Features()[1].y == 0,
    "The features come first")
assert(text:find("New features", 1, true) and Fold(), "Under a heading, the fixes folded below")
assert(Fold().points[1][3] < -Features()[1].y, "The fold is under the features")
assert(not text:find("you can use now", 1, true), "No intro line")
assert(not text:find("Bar Anchor", 1, true), "The fix isn't in the open section")
assert(Buttons() == "Close", "No button on a feature: " .. Buttons())
for _, f in ipairs(mock.frames) do assert(f.template ~= "BackdropTemplate" or not f.parent.scrollFrame, "No cards") end
assert(ScarletUI.db.global.whatsNewSeen == "1.33.0")
Login(ScarletUIDB)
assert(not Shown(), "Not again for the same version")
-- Restore Defaults is not an update: the version seen survives it.
ScarletUI.db.ResetDB = function(db) db.global = Fill({}, ScarletUI.defaults.global) end
ScarletUI.Setup = noop
ScarletUI:ResetDefaults()
assert(ScarletUI.db.global.whatsNewSeen == "1.33.0", "Kept across a reset")
mock.fire("PLAYER_ENTERING_WORLD")
mock.wait(2)
assert(not Shown(), "No window after a reset")
print("PASS: shown once after a version change, with only the features and the fixes")

-- 3. A release with no note shows nothing, but still counts as seen.
version = "1.33.1"
Login(ScarletUIDB)
assert(not Shown() and ScarletUI.db.global.whatsNewSeen == "1.33.1")
print("PASS: a version with no note shows nothing")

-- 4. A later update from a seen version: only the newer entries.
version = "1.33.0"
ScarletUI.db.global.whatsNewSeen = "1.32.0"
Login(ScarletUIDB)
assert(Shown())
text = Texts()
assert(text:find("SUI Bandage", 1, true) and not Fold(), "Not the older fix")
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
assert(text:find("SUI Bandage", 1, true) and Fold(), "with every note")
-- Turned back on, the missed update shows at the next login.
ScarletUI.db.global.whatsNew = true
Login(ScarletUIDB)
assert(Shown())
print("PASS: the opt-out stops it, and /sui whatsnew still opens it")

-- 7. A fix's button opens its settings page. Without the page on this client, the
-- fix shows alone and a feature, something this client can't do, not at all.
local function ShownButton(text)
    for _, f in ipairs(mock.frames) do
        if f.template == "UIPanelButtonTemplate" and f.text == text and f:IsVisible() then return f end
    end
end
ScarletUI:ShowWhatsNew()
Unfold()
local anchor = "Bar Anchor: pick which end"
assert(Texts():find(anchor, 1, true))
local link = ShownButton("Reminders")
assert(link and Buttons() == "Close, Reminders", "Only the fix has a button")
if ScarletUISettings then ScarletUISettings:Hide() end
link.scripts.OnClick(link)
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
assert(#Features() == 0, "The feature isn't")
assert(not ShownButton("Reminders"), "and nothing links there")
print("PASS: a fix about a setting has a button that opens it")

-- 8. A row's text wraps around its button: the lines beside the button stay
-- narrow, the rest runs the row's full width a line's spacing below, as one
-- paragraph. Text that fits beside the button stays one string. Rows sit one
-- under the other with no overlap or gap, and the body holds them all.
Window():Hide()
ScarletUI.Options = Options
-- Fixes with a page, short and long; the last one listed is a row too.
do
    local list = ScarletUI.whatsNewNotes
    for i = #list, 1, -1 do list[i] = nil end
    for i, fix in ipairs({
        "Short one.",
        "Find Minerals and Find Herbs turn on at login, swapping every few seconds if you have both. Untick Always Find Minerals or Always Find Herbs.",
        "Game settings like raid frames and mouseover casting are copied to your other characters.",
        "Highlight Cheapest Item skips reusable items such as sleeping bags.",
        "Extra action bars shown on one character show on all. Turn off Share Across Characters.",
        "Bar Anchor: pick which end of the reminder bar stays put as icons change.",
    }) do list[i] = { version = "1.32.0", fix = fix, page = "remindersSettings" } end
end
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
assert(#whole == 6, "A row for each fix with a page")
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
    if r.row.label.text:find("^%- Find Minerals") then tracking = r.row end
end
assert(tracking and tracking.rest.shown and tracking.rest.text:find("Always Find Herbs%.$"), "The tracking row wraps under its button")
mock.charWidth = 6
print("PASS: a row's text wraps around its button")

-- 9. A line of text that wraps pushes the next one down; none overlap.
Window():Hide()
local function Update(seen)
    ScarletUI.db.global.whatsNewSeen = seen
    Login(ScarletUIDB)
end
version = "1.50.0"
notes = {
    { version = "1.50.0", feature = ("Long words "):rep(20) .. "end." },
    { version = "1.50.0", feature = "Short." },
}
Update("1.49.0")
local lines = Features()
assert(#lines == 2 and lines[1].frame:GetNumLines() > 1, "The first wraps")
assert(lines[2].y >= lines[1].y + lines[1].frame:GetStringHeight(), "The next sits under it")
print("PASS: features sit one under the other")

-- 10. An update with only fixes opens nothing at login and counts as seen; by
-- hand the window shows them.
notes = {
    { version = "2.0.2", fix = "Second fix." },
    { version = "2.0.1", fix = "First fix." },
    { version = "2.0.0", feature = "Maps." },
}
version = "2.0.2"
Update("2.0.0")
assert(not Shown() and ScarletUI.db.global.whatsNewSeen == "2.0.2", "Only fixes: no window")
ScarletUI:SlashCommand("whatsnew")
assert(Shown() and Fold().label.text == "2 smaller changes and fixes", "By hand it opens")
Unfold()
assert(Texts():find("First fix.", 1, true) and Texts():find("Second fix.", 1, true), "with the fixes")
assert(#Features() == 1 and Features()[1].text == "- Maps.", "The fixes stay out of the features")
-- With no feature to show, or nothing at all, it still opens and says so.
local list = ScarletUI.whatsNewNotes
list[3] = nil
ScarletUI:ShowWhatsNew()
assert(Shown() and #Features() == 0 and Fold() and Texts():find("Smaller changes and fixes only.", 1, true), "Only fixes: it opens")
list[1], list[2] = nil, nil
Window():Hide()
ScarletUI:SlashCommand("whatsnew")
assert(Shown() and not Fold() and Texts():find("Nothing new to show.", 1, true), "Nothing: it opens")
print("PASS: an update with only fixes opens nothing by itself, and by hand it opens with little or nothing to show")

-- 11. Across several versions: every feature since the one last seen, newest
-- first, never one from it or before, and never twice; a lone fix reads as one;
-- features alone have no fold.
version = "2.3.0"
notes = {
    { version = "2.4.0", feature = "Not out yet." },
    { version = "2.3.0", feature = "Mail." },
    { version = "2.2.0", feature = "Maps." },
    { version = "2.1.1", fix = "A fix." },
    { version = "2.1.0", feature = "Bags." },
    { version = "2.0.0", feature = "Seen already." },
}
local function All()
    local list = {}
    for i, line in ipairs(Features()) do list[i] = line.text end
    return table.concat(list, " ")
end
Update("2.0.0")
assert(All() == "- Mail. - Maps. - Bags.", All())
assert(Fold().label.text == "1 smaller change or fix" and not Texts():find("A fix.", 1, true))
Update("2.1.1")
assert(All() == "- Mail. - Maps." and not Fold(), "Only what came after 2.1.1")
Login(ScarletUIDB)
assert(not Shown(), "Once")
print("PASS: every feature since the version last seen, and no other")

-- 12. Every real note is marked feature or fix, newest first, on a short line.
-- Problem(notes) says what is wrong with a list, or nil.
local KEYS = { version = true, feature = true, fix = true, page = true, shown = true }
local function Order(v)
    local a, b, c = tostring(v):match("^(%d+)%.(%d+)%.(%d+)$")
    return a and a * 1e6 + b * 1e3 + c
end
local function Problem(list)
    local last = math.huge
    for _, note in ipairs(list) do
        local at = "note " .. tostring(note.version) .. ": "
        local order = Order(note.version)
        if not order then return at .. "version must be MAJOR.MINOR.PATCH" end
        if order > last then return at .. "notes go newest first" end
        last = order
        for key in pairs(note) do if not KEYS[key] then return at .. "unknown field " .. tostring(key) end end
        if (note.feature == nil) == (note.fix == nil) then return at .. "mark it feature = \"text\" or fix = \"text\"" end
        local text = note.feature or note.fix
        if type(text) ~= "string" or text == "" then return at .. "the mark holds its text" end
        if text:find("/sui", 1, true) then return at .. "don't send players to /sui: name the setting" end
        if note.fix and note.shown then return at .. "only a feature has shown" end
        if #text > 150 then return at .. "too long: 150 characters at most" end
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
assert(not With({ version = "9.0.0", fix = "Fine." }) and not With({ version = "9.0.0", feature = "Fine." }))
assert(With({ version = "9.0.0" }):find("mark it feature", 1, true))
assert(With({ version = "9.0.0", lines = { "The old shape." } }) and With({ version = "9.0.0", news = "The card shape", text = "Old." }))
assert(With({ version = "9.0.0", feature = "Both.", fix = "Both." }) and With({ version = "9.0.0", feature = "" }))
assert(With({ version = "1.0.0", fix = "Out of order." }))
assert(With({ version = "9.0.0", fix = "Type /sui." }) and With({ version = "9.0.0", feature = ("x"):rep(151) }))
print("PASS: every note is marked feature or fix, and an unmarked one fails")

-- 13. The real notes in the whole addon, last seen on several versions: each
-- feature since then that this client has, and nothing else; the fixes in one
-- line, closed, that opens to list each and closes again. The same with new
-- notes on top, marked as AGENTS.md says: adding one must never fail this file,
-- or release.py refuses the release.
local addon = dofile("tests/fixtures/addon.lua")(mock)
-- Whether this client should list a feature.
local function Has(note)
    return (not note.shown or note.shown(ScarletUI)) and (not note.page or ScarletUI:SettingsLinkName(note.page))
end
local function CheckReal(...)
    addon.Load("FOREVER")
    local db, list = ScarletUI.db.global, ScarletUI.whatsNewNotes
    db.welcome, db.CVarModule.onboarding = "done", "done"
    for i, note in ipairs({ ... }) do
        table.insert(list, i, note)
    end
    assert(not Problem(list), Problem(list))
    local newest = list[1].version
    ScarletUI.AddOnVersion = function() return newest end
    for _, seen in ipairs({ "1.32.0", "1.42.2", "1.44.1", "1.49.0", "1.55.0", "1.61.0" }) do
        if Shown() then Window():Hide() end
        db.whatsNewSeen = seen
        ScarletUI:CheckWhatsNew()
        assert(Shown() and db.whatsNewSeen == newest, "News since " .. seen)
        local due, fixes = 0, 0
        for _, note in ipairs(list) do
            local new = Order(note.version) > Order(seen)
            if note.fix then
                fixes = fixes + (new and 1 or 0)
            else
                new = new and Has(note) and true or false
                assert(Listed(note) == new, "Listed only if new since " .. seen .. ": " .. note.feature)
                due = due + (new and 1 or 0)
            end
        end
        assert(due > 0 and #Features() == due, "Each feature since " .. seen .. " once, and nothing else")
        assert(Fold().label.text == fixes .. " smaller changes and fixes", "One line for the others since " .. seen)
        local function Fixes()
            local text, count = Texts(), 0
            for _, note in ipairs(list) do
                if note.fix and text:find(note.fix, 1, true) then
                    count = count + 1
                    assert(Order(note.version) > Order(seen), "Listed only if since the last login: " .. note.version)
                end
            end
            return count
        end
        assert(Fixes() == 0, "Closed at first")
        Unfold()
        assert(Fixes() == fixes, "Every fix the line counts is listed")
        assert(#Features() == due, "and none joins the features")
        Unfold()
        assert(Fixes() == 0, "It closes again")
        Unfold()
    end
    ScarletUI:ShowWhatsNew()
    for _, note in ipairs(list) do assert(not note.fix or not Texts():find("- " .. note.fix, 1, true), "Closed each time the window opens") end
end
CheckReal()
CheckReal({ version = "9.0.1", fix = "A new marked fix." })
CheckReal({ version = "9.0.0", feature = "New thing: does a thing." }, { version = "9.0.0", fix = "And a fix." })
print("PASS: the real features after an update, and the fixes fold; new notes keep passing")

-- 13b. v1.67.0's own notes: its new features are open, the rest folded.
addon.Load("FOREVER")
ScarletUI.db.global.welcome, ScarletUI.db.global.CVarModule.onboarding = "done", "done"
ScarletUI.db.global.whatsNewSeen = "1.61.0"
ScarletUI.AddOnVersion = function() return "1.67.0" end
ScarletUI:CheckWhatsNew()
assert(#Features() == 3 and Fold().label.text == "10 smaller changes and fixes")
for i, name in ipairs({ "Edit Mode", "Minimap menu", "Feature list" }) do assert(Features()[i].text:find("- " .. name .. ":", 1, true), name) end
for _, old in ipairs({ "you can use now", "Level a profession", "Pick your features", "No reminders in town" }) do
    assert(not Texts():find(old, 1, true), "Gone: " .. old)
end
assert(Buttons() == "Close", "No feature has a button")
print("PASS: v1.67.0 lists its three new features, without cards or buttons")

-- 14. On every client, as a hunter: only the features that client has, whatever
-- the class. A feature sending players to a settings page or tab names it right.
local OLD = { VANILLA = true, TBC = true, FOREVER = true }
local FOREVER = { FOREVER = true }
local ONLY = { ["Craft Profit (needs Auctionator)"] = FOREVER, Hunters = FOREVER, ["Talent Build"] = FOREVER, Warlocks = OLD, Mages = OLD,
    ["Hunter aspects"] = { VANILLA = true, TBC = true, MOP = true, FOREVER = true } }
for name in pairs(ONLY) do
    local found
    for _, note in ipairs(real) do found = found or note.feature and note.feature:match("^[^:]+") == name end
    assert(found, "No feature is named " .. name)
end
for _, client in ipairs(mock.CLIENTS) do
    addon.Load(client)
    ScarletUI:ShowWhatsNew()
    for _, note in ipairs(ScarletUI.whatsNewNotes) do
        if note.feature then
            local listed, only = Listed(note), ONLY[note.feature:match("^[^:]+")]
            assert(listed == (Has(note) and true or false), client .. ": " .. note.feature)
            if only then assert(listed == (only[client] or false), client .. " and " .. note.feature) end
            local settings = note.feature:match("in the (.+) settings")
            if listed and settings then assert(ScarletUI:SettingsLinkName(note.page) == settings, client .. ": no " .. settings) end
        end
    end
end
print("PASS: each client's features are only what it has")

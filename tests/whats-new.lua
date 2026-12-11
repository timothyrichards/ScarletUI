-- Run from the addon root: python tools/run-tests.py
-- The What's new window (Modules/WhatsNew.lua): shown once per account after an
-- update, newest first; never on a fresh install (which records the version);
-- not for a release without an entry; waits out combat; the opt-out stops it
-- and /sui whatsnew still opens it. Notes about a setting get a button to it.
local mock = dofile("tests/mock.lua")
local function noop() end

local version = "1.32.0"

local function Group(name, args) return { type = "group", name = name, args = args or {} } end
local function Options()
    return { args = {
        generalSettings = Group("General", {
            interface = Group("Interface", { combat = Group("Mana Bar and Swing Timer") }),
            tracking = Group("Minimap Tracking"),
            shortcuts = Group("Shortcuts"),
        }),
        fishingSettings = Group("Fishing"),
        CVarModuleSettings = Group("CVars"),
        chatModuleSettings = Group("Chat"),
        bagModuleSettings = Group("Bags"),
        actionBarTogglesSettings = Group("Action Bars"),
        remindersSettings = Group("Reminders"),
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
-- Every text shown in the window, in one string.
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
    return table.concat(list, "\n")
end
local function OptOut()
    for _, f in ipairs(mock.frames) do
        if f.template == "UICheckButtonTemplate" and f.parent == Window() then return f end
    end
end

-- 1. A fresh install: the welcome window, no What's new, the version recorded.
Login(nil)
assert(ScarletUI.db.global.welcome == "pending" and ScarletUIWelcome and ScarletUIWelcome.shown)
assert(not Shown(), "A fresh install sees the welcome window only")
assert(ScarletUI.db.global.whatsNewSeen == "1.32.0", "and starts counting from this version")
ScarletUI.db.global.welcome = "done"
Login(ScarletUIDB)
assert(not Shown(), "Nothing new on the next login")
print("PASS: a fresh install gets no What's new and records the version")

-- 2. An install from before the window: on the release adding it, the window
-- leads with what Scarlet UI does unasked, then this version's entry. Once.
Login({ global = { CVarModule = { onboarding = "done", enabled = true } } })
assert(Shown(), "Existing installs see it on the update")
local text = Texts()
assert(text:find("Things Scarlet UI does that you may not know about", 1, true))
assert(text:find("Version 1.32.0", 1, true))
assert(text:find("Swing timer bars are hidden", 1, true) and text:find("Dead zone", 1, true))
assert(text:find("Space casts Fishing and hooks the bobber, applying a lure first", 1, true) and text:find("copied to your other characters", 1, true))
assert(not text:find("Looking for Group", 1, true), "No row without its settings page on this client")
-- Each row's button opens the settings page that turns it off.
local button
for _, f in ipairs(mock.frames) do
    if f.template == "UIPanelButtonTemplate" and f.text == "Minimap Tracking" then button = f end
end
assert(button, "The button names the page it opens")
button.scripts.OnClick(button)
assert(ScarletUISettings and ScarletUISettings.shown)
assert(text:find("Swing timer bars", 1, true) < text:find("Version 1.32.0", 1, true), "Those come first")
assert(ScarletUI.db.global.whatsNewSeen == "1.32.0")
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
assert(ScarletUI.db.global.whatsNewSeen == "1.32.0", "Kept across a reset")
mock.fire("PLAYER_ENTERING_WORLD")
mock.wait(2)
assert(not Shown(), "No window after a reset")
print("PASS: shown once after a version change, leading with what Scarlet UI does unasked")

-- 3. A release with no entry shows nothing, but still counts as seen.
version = "1.32.1"
Login(ScarletUIDB)
assert(not Shown() and ScarletUI.db.global.whatsNewSeen == "1.32.1")
print("PASS: a version with no entry shows nothing")

-- 4. A later update from a seen version: only the newer entries, no surprises.
version = "1.32.0"
ScarletUI.db.global.whatsNewSeen = "1.31.0"
Login(ScarletUIDB)
assert(Shown())
text = Texts()
assert(text:find("Version 1.32.0", 1, true) and not text:find("may not know about", 1, true))
print("PASS: later updates list only what is new")

-- 5. Combat: it waits for combat to end.
ScarletUI.db.global.whatsNewSeen = "1.31.0"
Login(ScarletUIDB)
Window():Hide()
ScarletUI.db.global.whatsNewSeen = "1.31.0"
mock.combat(true)
mock.fire("PLAYER_ENTERING_WORLD")
mock.wait(2)
assert(not Shown(), "Not in combat")
assert(ScarletUI.db.global.whatsNewSeen == "1.31.0", "Not counted as seen yet")
mock.combat(false)
mock.fire("PLAYER_REGEN_ENABLED")
assert(Shown() and ScarletUI.db.global.whatsNewSeen == "1.32.0", "Shown once combat ends")
print("PASS: waits out combat")

-- 6. The opt-out: the window's box turns it off (the /sui toggle is the same
-- setting); /sui whatsnew still opens it, with everything.
local box = OptOut()
assert(box and not box.checked)
box.checked = true
box.scripts.OnClick(box)
assert(ScarletUI.db.global.whatsNew == false)
ScarletUI.db.global.whatsNewSeen = "1.31.0"
Login(ScarletUIDB)
assert(not Shown(), "Off: no window after an update")
assert(ScarletUI.db.global.whatsNewSeen == "1.31.0")
ScarletUI:SlashCommand("whatsnew")
assert(Shown() and OptOut().checked, "/sui whatsnew opens it anyway, the box ticked")
text = Texts()
assert(text:find("may not know about", 1, true) and text:find("Version 1.32.0", 1, true))
-- Turned back on, the missed update shows at the next login.
ScarletUI.db.global.whatsNew = true
Login(ScarletUIDB)
assert(Shown())
print("PASS: the opt-out stops it, and /sui whatsnew still opens it")

-- 7. Notes about a setting: a button beside the line opens its page, and no
-- note sends players to type /sui. Without the page on this client, the line
-- shows alone.
ScarletUI:ShowWhatsNew()
local reminders, bandage
for _, f in ipairs(mock.frames) do
    if f.template == "UIPanelButtonTemplate" and f.text == "Reminders" and f.shown then reminders = f end
    if f.text and f.text:find("SUI Bandage macro", 1, true) then bandage = f end
end
assert(bandage and reminders and reminders.parent == bandage.parent, "The bandage note has a Reminders button beside it")
if ScarletUISettings then ScarletUISettings:Hide() end
reminders.scripts.OnClick(reminders)
assert(ScarletUISettings and ScarletUISettings.shown, "It opens the settings")
assert(not Texts():find("/sui", 1, true), "No note says to type /sui")
Window():Hide()
ScarletUI.Options = function()
    local options = Options()
    options.args.remindersSettings = nil
    return options
end
ScarletUI:ShowWhatsNew()
assert(Texts():find("SUI Bandage macro", 1, true), "Still listed without the page")
for _, f in ipairs(mock.frames) do
    assert(not (f.template == "UIPanelButtonTemplate" and f.text == "Reminders" and f.shown and f.parent.shown), "but with no button")
end
print("PASS: notes about a setting have a button that opens it")

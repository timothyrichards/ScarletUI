-- Run from the addon root: lua tests/edit-mode-prompts.lua
local function noop() end
CreateFrame = function()
    return { RegisterEvent = noop, SetScript = function(self, _, fn) self.onEvent = fn end }
end
GetRealmName = function() return "Test Realm" end
UnitName = function() return "Test Character" end
UnitNameUnmodified = function() return "Test Character", "Surname" end
strmatch = string.match
UnitClass = function() return "Warrior", "WARRIOR" end
UnitRace = function() return "Human", "Human" end
UnitFactionGroup = function() return "Alliance" end
GetLocale = function() return "enUS" end
GetCurrentRegion = function() return 1 end
GetCurrentRegionName = function() return "US" end
strlenutf8 = string.len -- The profile names in this test are ASCII.
Enum = Enum or {}
Enum.GameRule = { HardcoreRuleset = 1, RPRuleset = 2, PvPRuleset = 3 }
securecallfunction = function(fn, ...) return fn(...) end
-- Load the bundled AceDB for each client/ruleset. Forever has regional unique
-- names: its realm key is the ruleset and its character key is name and surname.
for _, case in ipairs({
    { 120100, 0, "Test Realm" }, { 11509, 0, "Test Realm" },
    { 16001, 1, "Hardcore" }, { 16001, 2, "RP" },
    { 16001, 3, "PvP" }, { 16001, 0, "PvE" },
}) do
    local forever = case[1] == 16001
    GetBuildInfo = function() return nil, nil, nil, case[1] end
    RegionalUniqueNamesEnabled = function() return forever end
    C_GameRules = { IsGameRuleActive = function(rule) return rule == case[2] end }
    LibStub = nil
    dofile("Libs/LibStub/LibStub.lua")
    dofile("Libs/CallbackHandler-1.0/CallbackHandler-1.0.lua")
    dofile("Libs/AceDB-3.0/AceDB-3.0.lua")
    local db = LibStub("AceDB-3.0"):New({}, nil, true)
    assert(db.keys.realm == case[3], "Incorrect AceDB realm key")
    assert(db.keys.char == (forever and "Test Character Surname" or "Test Character - " .. case[3]),
        "Incorrect AceDB character key")
end
RegionalUniqueNamesEnabled = nil -- AceDB read it at load; keep it out of later tests.
print("PASS: bundled AceDB realm and character keys for Retail, Era, and all Forever rulesets")
LibStub:NewLibrary("AceConfigRegistry-3.0", 1).NotifyChange = noop
ScarletUI, StaticPopupDialogs = {}, {}
dofile("Modules/Database.lua")
dofile("Modules/EditModeLayouts.lua")
dofile("Modules/EditMode.lua")
local AceDB = LibStub("AceDB-3.0")
local saved = {}
ScarletUI.db = AceDB:New(saved, ScarletUI.defaults, true)
ScarletUI.editModeReady = true
local variant, exists, prompts, popupData = "STANDARD", true, 0
ScarletUI.GetWoWVersion = function() return "FOREVER" end
ScarletUI.GetEditModeVariant = function() return variant end
ScarletUI.DoesEditModeProfileExist = function() return exists end
ScarletUI.GetActiveEditModeProfile = function() return "My Custom Profile" end
StaticPopup_Show = function(name, _, _, data)
    assert(name == "SCARLET_EDIT_MODE_SWITCH")
    prompts, popupData = prompts + 1, data
end
C_Timer = { After = function(_, fn) fn() end }
ScarletUI:EvaluateEditModeProfilePrompt()
assert(prompts == 1)
local cancel = StaticPopupDialogs.SCARLET_EDIT_MODE_SWITCH.OnCancel
cancel(nil, popupData, "override")
assert(not ScarletUI.db.global.editMode.suppressPrompts, "Popup replacement is not a user opt-out")
cancel(nil, popupData, "clicked")
assert(ScarletUI.db.global.editMode.suppressPrompts, "Keep Current must save the account opt-out")

-- Exercise AceDB's actual logout cleanup and reload, including another character.
AceDB.frame.onEvent(AceDB.frame, "PLAYER_LOGOUT")
assert(saved.global.editMode.suppressPrompts)
ScarletUI.db = AceDB:New(saved, ScarletUI.defaults, true)
ScarletUI.db.char = { editMode = { activationPromptedVersions = {}, declinedVersions = {} } }
ScarletUI.editModeLayoutSchemaVersion = ScarletUI.editModeLayoutSchemaVersion + 1
for _, display in ipairs({ "STANDARD", "COMPACT", "ULTRAWIDE" }) do
    variant = display
    for _, installed in ipairs({ true, false }) do
        exists = installed
        ScarletUI:EvaluateEditModeProfilePrompt()
        ScarletUI:HandleEditModeDisplayChanged()
    end
end
assert(prompts == 1, "No automatic Edit Mode popup is allowed after Keep Current")

-- Opting out must not disable manual switching from the settings page.
local library = LibStub:NewLibrary("LibEditModeOverride-1.0", 1)
local activated
library.SetActiveLayout = function(_, name) activated = name end
library.ApplyChanges = noop
ScarletUI.InCombat = function() return false end
ScarletUI.LoadEditModeLayouts = function() return true end
ScarletUI.Print = noop
exists, variant = true, "STANDARD"
ScarletUI:SwitchEditModeProfile()
assert(activated == "ScarletUI - Standard")
assert(ScarletUI.db.global.editMode.suppressPrompts)
-- Exercise the actual addon initializer with a restored SavedVariables table.
LibStub:NewLibrary("AceAddon-3.0", 1).NewAddon = function()
    return { RegisterChatCommand = noop }
end
LibStub:NewLibrary("AceConfig-3.0", 1).RegisterOptionsTable = noop
local dialog = LibStub:NewLibrary("AceConfigDialog-3.0", 1)
dialog.AddToBlizOptions = noop
C_AddOns = { IsAddOnLoaded = function() return false end }
saved.global.swingMainHandOnlyWhileSwinging, saved.global.swingRangedOnlyWhileSwinging = false, false -- now one switch
saved.global.autoShotDeadzone = false -- the clipping band's first saved name
-- The raid frames' Grow Direction and Sort Players By, before Edit Mode
-- decided them, and the owner's v1.29.0 options that Anchor Corner replaced.
saved.global.raidFrames = { enabled = true, growDirection = "LEFT", sort = "GROUP_ROLE", keepBlizzard = false,
    reverse = false, stackFromBottom = true, smallRaidVertical = true, smallRaidCorner = "BOTTOMRIGHT", x = 1, y = 2 }
-- The Interface page was switched off when Bigger Icons was still on it.
saved.global.tidyIconsEnabled = false
saved.global.settingsMasters = { ["generalSettings.interface"] = { ["/tidyIcons"] = true, ["/zoneLevels"] = true } }
ScarletUIDB = saved
dofile("ScarletUI.lua")
dofile("Modules/Database.lua")
ScarletUI:OnInitialize()
assert(ScarletUI.db.sv == saved)
assert(ScarletUI.db.global.editMode.suppressPrompts, "Startup must retain the restored opt-out")
assert(ScarletUI.db.global.autoShotClip == false and saved.global.autoShotDeadzone == nil)
assert(ScarletUI.db.global.swingOnlyWhileSwinging == false and saved.global.swingMainHandOnlyWhileSwinging == nil
    and saved.global.swingRangedOnlyWhileSwinging == nil, "swing switches not joined at startup")
local raidFrames = saved.global.raidFrames
assert(raidFrames.groupRoles and raidFrames.growDirection == nil and raidFrames.sort == nil)
-- Small Raid Corner's corner, else Bottom Left for Stack Groups From the
-- Bottom, else the default (Bottom Right, not saved); the old keys go.
local function Migrated(old)
    saved.global.raidFrames = old
    ScarletUI:OnInitialize()
    for _, key in ipairs({ "reverse", "stackFromBottom", "smallRaidCorner", "keepBlizzard", "x", "y" }) do
        assert(old[key] == nil, key)
    end
    return old.anchorCorner
end
assert(raidFrames.anchorCorner == "BOTTOMRIGHT" and raidFrames.smallRaidVertical and raidFrames.enabled)
assert(Migrated(raidFrames) == "BOTTOMRIGHT", "once only")
assert(Migrated({ smallRaidCorner = "POINT", stackFromBottom = true, reverse = true }) == "BOTTOMLEFT")
assert(Migrated({ smallRaidCorner = "TOPRIGHT" }) == "TOPRIGHT")
assert(Migrated({ keepBlizzard = true, reverse = true, x = 5 }) == nil)
-- Its new Action Bars page is on, so Bigger Icons comes back on; the rest of
-- the Interface page's list goes with its switch (1.43, below).
assert(ScarletUI.db.global.tidyIconsEnabled and saved.global.settingsMasters["generalSettings.interface"] == nil)
print("PASS: Keep Current persists through AceDB logout/reload, suppresses all automatic prompts, and allows manual switching; autoShotDeadzone moves to autoShotClip; the raid frames' direction and sort move, and their old options become Anchor Corner; Bigger Icons leaves the Interface page's switch")

-- 1.43's regroup: settings are saved by their own keys, so the old layout
-- loads unchanged; only the dropped page switches' lists go. Made-up saved
-- variables as v1.42.3 left them: every page switch off, account-wide and
-- per-character settings, and an old profile.
local function Copy(value)
    if type(value) ~= "table" then return value end
    local copy = {}
    for k, v in pairs(value) do copy[k] = Copy(v) end
    return copy
end
local function Same(a, b, path)
    path = path or "saved"
    assert(type(a) == type(b), path .. " changed type")
    if type(a) ~= "table" then return assert(a == b, path .. " changed") end
    for k, v in pairs(a) do Same(v, b[k], path .. "." .. tostring(k)) end
    for k in pairs(b) do assert(a[k] ~= nil, path .. "." .. tostring(k) .. " appeared") end
end
local old = {
    global = {
        -- Each switch remembered what it turned off; those settings are off.
        settingsMasters = {
            ["generalSettings.interface"] = { xpPerHour = true, zoneLevels = true, spellCostPercent = true, collapseInactiveBuffs = "END" },
            actionBarTogglesSettings = { hideMicroMenuArt = true, enabled = true },
            ["generalSettings.itemLevel"] = { itemLevelBag = true },
            bagModuleSettings = { shareSorting = true, highlightCheapestItem = true, bagLocked = true },
            auctionSettings = { crateFillCosts = true, writInfo = true },
            ["generalSettings.tracking"] = { findHerbs = true },
            gimmicksSettings = { sealSlots = true },
            remindersSettings = { xpFood = true, bandageMacro = true },
            someFuturePage = { anything = true },
        },
        xpPerHour = false, zoneLevels = false, spellCostPercent = false, collapseInactiveBuffs = "OFF",
        hideMicroMenuArt = false, itemLevelBag = false, highlightCheapestItem = false, crateFillCosts = false, writInfo = false,
        minimapIcon = { hide = true },
        actionBarToggles = { enabled = false, ignored = { [3] = true } },
        bankCacheModule = { enabled = true, tooltip = false, restedReminder = false },
        bagSortModule = { enabled = false },
        trackingModule = { enabled = true, alwaysOn = { [2580] = true }, switchInterval = 7 },
        gimmicks = { sealSlots = { enabled = false }, sound = false },
        xpFoodModule = { enabled = false },
        craftProfit = { enabled = false },
        CVarModule = { enabled = true, overrides = { autoLootDefault = "1" }, hiddenCVars = {}, onboarding = "done" },
        welcome = "done",
    },
    char = {
        ["Test Character - Test Realm"] = { statDisplay = { roles = { MELEE = false, CASTER = true } }, priorityDebuffs = "Sunder Armor" },
        ["Alt - Test Realm"] = { statDisplay = { roles = { RANGED = true } } },
    },
    profiles = { Default = { legacy = true }, ["Old Profile"] = { settingsMasters = { bagModuleSettings = { x = true } } } },
    profileKeys = { ["Test Character - Test Realm"] = "Default" },
}
-- What 1.43 leaves: the same, less the dropped switches' lists.
local expected = Copy(old)
for _, page in ipairs({ "generalSettings.interface", "actionBarTogglesSettings", "generalSettings.itemLevel",
    "bagModuleSettings", "auctionSettings", "generalSettings.tracking", "gimmicksSettings" }) do
    expected.global.settingsMasters[page] = nil
end
local global = Copy(old.global)
ScarletUI:MigrateSettingsPages(global)
Same(expected.global, global)
ScarletUI:MigrateSettingsPages(global)
Same(expected.global, global, "run twice")
-- Partial data: a list with only Reminders', an empty one, none at all, or not a table.
for _, case in ipairs({ { remindersSettings = { flask = true } }, {}, nil, "corrupt" }) do
    local partial = { settingsMasters = Copy(case), other = 1 }
    ScarletUI:MigrateSettingsPages(partial)
    Same({ settingsMasters = Copy(case), other = 1 }, partial, "partial")
end
-- Through the real initializer and AceDB, as a login, a logout and the next
-- login: every saved value reads back the same (AceDB adds its defaults
-- beside them), profiles and every character's settings too.
local function Kept(want, got, path)
    if type(want) ~= "table" then return assert(want == got, path .. " changed") end
    assert(type(got) == "table", path .. " changed type")
    for k, v in pairs(want) do Kept(v, got[k], path .. "." .. tostring(k)) end
end
GetCVar = function() end
ScarletUIDB = Copy(old)
dofile("ScarletUI.lua")
dofile("Modules/Database.lua")
for run = 1, 2 do
    ScarletUI:OnInitialize()
    local sv = ScarletUI.db.sv
    assert(sv == ScarletUIDB)
    Kept(expected, sv, "run " .. run)
    Same(expected.global.settingsMasters, sv.global.settingsMasters, "settingsMasters, run " .. run)
    Same(expected.profiles, sv.profiles, "profiles, run " .. run)
    AceDB.frame.onEvent(AceDB.frame, "PLAYER_LOGOUT")
    ScarletUI.db = nil
end
print("PASS: 1.43's regroup keeps every saved setting; only the dropped page switches' lists go, once, whatever else is saved")

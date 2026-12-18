-- Run from the addon root: lua tests/cvars.lua
local function noop() end
local timers, shown, events = {}, nil, {}
C_Timer = { After = function(_, fn) table.insert(timers, fn) end }
StaticPopupDialogs = {}
StaticPopup_Visible = function(name) return shown == name end
StaticPopup_Show = function(name) shown = name end
StaticPopup_Hide = function(name) if shown == name then shown = nil end end
local function flush()
    while #timers > 0 do table.remove(timers, 1)() end
end
local function click(accept)
    local dialog = assert(StaticPopupDialogs[shown], "No dialog shown")
    shown = nil
    if accept then dialog.OnAccept() else dialog.OnCancel(nil, nil, "clicked") end
end
ScarletUI = { RegisterEventHandler = function(_, name, fn) events[name] = fn end }
LibStub = function() return { NotifyChange = noop } end
C_AddOns = { IsAddOnLoaded = function() return false end }
dofile("Modules/Database.lua")
dofile("Modules/Helpers.lua")
dofile("Modules/CVars.lua")
ScarletUI.InCombat = function() return false end
ScarletUI.ShowReloadDialog = function() error("Raid CVars should not request a reload") end
ScarletUI.db = { global = ScarletUI.defaults.global, char = ScarletUI.defaults.char, RegisterCallback = noop }
assert(not ScarletUI.defaults.global.CVarModule.enabled)
assert(not ScarletUI.originalUIDefaults.global.CVarModule.enabled)
ScarletUI.db.global.CVarModule.enabled = true
local expected = {
    damageMeterEnabled = "1",
    enableMouseoverCast = "1",
    raidFramesDisplayClassColor = "1",
    raidFramesDisplayPowerBars = "1",
    raidFramesDisplayDebuffs = "1",
    raidFramesDisplayOnlyDispellableDebuffs = "1",
    raidFramesHealthText = "perc",
    raidOptionDisplayMainTankAndAssist = "0",
    threatShowNumeric = "1",
}
local values, writes = {}, {}
for name, value in pairs(expected) do
    assert(ScarletUI:ArrayHasValue(ScarletUI.knownCVars, name), name)
    assert(ScarletUI.defaults.global.CVarModule.overrides[name] == value, name)
    values[name] = value == "0" and "1" or "0"
end
-- Reset to Blizzard UI uses a copy of the CVar defaults, sharing no tables.
do
    local original, default = ScarletUI.originalUIDefaults.global.CVarModule, ScarletUI.defaults.global.CVarModule
    assert(original ~= default and original.overrides ~= default.overrides)
    for name, value in pairs(default.overrides) do assert(original.overrides[name] == value, name) end
    for name in pairs(original.overrides) do assert(default.overrides[name], name) end
end
-- Preserve the native pet setting instead of choosing between old raid profiles.
assert(ScarletUI.defaults.global.CVarModule.overrides.raidOptionDisplayPets == nil)
values.raidOptionDisplayPets = "1"
GetCVar = function(name) return values[name] end
GetCVarDefault = function() return "0" end
SetCVar = function(name, value)
    assert(values[name] ~= nil, "Unsupported CVar: " .. name)
    values[name], writes[name] = tostring(value), value
end
ScarletUI:SetupCVars()
for name, value in pairs(expected) do assert(values[name] == value, name) end
assert(ScarletUI.db.global.CVarModule.overrides.raidOptionDisplayPets == "1")

-- Explicit overrides still win; clients without these CVars are skipped.
ScarletUI.db.global.CVarModule.overrides.raidFramesDisplayPowerBars = "0"
ScarletUI:SetupCVars()
assert(values.raidFramesDisplayPowerBars == "0")
values, writes = {}, {}
ScarletUI:SetupCVars()
assert(next(writes) == nil)
ScarletUI.db.global.CVarModule.enabled = false
GetCVar = function() return nil end
ScarletUI:SetupCVars()
print("PASS: raid display CVars, new CVar defaults, native pet setting, explicit overrides, and unsupported clients")

-- Exercise real AceDB persistence and the settings callbacks.
CreateFrame = function()
    return { RegisterEvent = noop, SetScript = function(self, _, fn) self.onEvent = fn end }
end
GetRealmName = function() return "Test Realm" end
local character = "First"
UnitName = function() return character end
UnitNameUnmodified, strmatch = UnitName, string.match
UnitClass = function() return "Warrior", "WARRIOR" end
UnitRace = function() return "Human", "Human" end
UnitFactionGroup = function() return "Alliance" end
GetLocale = function() return "enUS" end
GetCurrentRegion = function() return 1 end
GetCurrentRegionName = function() return "US" end
GetBuildInfo = function() return nil, nil, nil, 120100 end
strlenutf8 = string.len -- The profile names in this test are ASCII.
securecallfunction = function(fn, ...) return fn(...) end
local saved, AceDB = { global = { CVarModule = { enabled = true, onboarding = "done" } } }, nil
local function login()
    LibStub = nil
    dofile("Libs/LibStub/LibStub.lua")
    dofile("Libs/CallbackHandler-1.0/CallbackHandler-1.0.lua")
    dofile("Libs/AceDB-3.0/AceDB-3.0.lua")
    LibStub:NewLibrary("AceConfigRegistry-3.0", 1).NotifyChange = noop
    dofile("Modules/Database.lua")
    dofile("Modules/Options.lua")
    dofile("Modules/CVars.lua") -- A login starts with nothing applied yet.
    AceDB = LibStub("AceDB-3.0")
    ScarletUIDB, ScarletUI.db = saved, nil
    ScarletUI:PrepareCVarSettings()
    saved = ScarletUIDB
    ScarletUI.db = AceDB:New(saved, ScarletUI.defaults, true)
    ScarletUI.cvarEventsRegistered, ScarletUI.cvarDialogScheduled, ScarletUI.cvarReloadRequired = nil, nil, nil
    timers, shown, events = {}, nil, {}
end
local function clone(source)
    local result = {}
    for k, v in pairs(source) do result[k] = type(v) == "table" and clone(v) or v end
    return result
end
local function logout()
    AceDB.frame.onEvent(AceDB.frame, "PLAYER_LOGOUT")
    saved = clone(saved) -- SavedVariables contain values, not AceDB metatables.
end
local combat, omniCC, failWrite, reloads = false, false, false, 0
ScarletUI.Print = noop
ScarletUI.InCombat = function() return combat end
ScarletUI.ShowReloadDialog = function() reloads = reloads + 1 end
C_AddOns.IsAddOnLoaded = function() return omniCC end
-- The module's cached addon check uses this table function from its load time.
dofile("Modules/CVars.lua")
values = { damageMeterEnabled = "0", custom = "7", customDefault = "0", countdownForCooldowns = "1", XpBarText = "0", shared = "4" }
GetCVar = function(name) return values[name] end
C_CVar = { GetCVarInfo = function(name) return values[name], "0", name == "shared", name ~= "shared" end }
GetCVarDefault = function(name) if values[name] ~= nil then return "0" end end
SetCVar = function(name, value)
    if failWrite then error("Test write failure") end
    assert(ScarletUI.db.char.cvarOriginalValues[name] ~= nil or ScarletUI.db.global.CVarModule.originalValues[name] ~= nil, "Write without backup: " .. name)
    values[name] = tostring(value)
end
login()
ScarletUI:SetupCVars()
assert(values.damageMeterEnabled == "1")
assert(ScarletUI.db.char.cvarOriginalValues.damageMeterEnabled == "0")

local function page() return ScarletUI:GetCVarModuleSettingsPage(ScarletUI.db.global, 1) end
local function controls(name)
    local args = page().args.search.args
    for key, option in pairs(args) do
        if key:match("^label") and (option.name == name or option.name == "|cff00ff00" .. name .. "|r") then
            local index = key:match("%d+")
            return args["input" .. index], args["clear" .. index], args["remove" .. index]
        end
    end
    error("Missing CVar control: " .. name)
end
local function toggle(enabled)
    page().args.enabled.set(nil, enabled)
    flush()
    if shown == "SCARLET_CVAR_ENABLE" then click(true); flush() end
    if shown == "SCARLET_CVAR_REVIEW" then click(true); flush() end
end
page().args.addCustom.args.addField.set(nil, "custom")
page().args.addCustom.args.addField.set(nil, "customDefault")
assert(ScarletUI.db.char.cvarOriginalValues.custom == "7")
assert(ScarletUI.db.char.cvarOriginalValues.customDefault == "0")
controls("custom").set(nil, "9")
controls("custom").set(nil, "11")
logout()
login()
ScarletUI:SetupCVars()
assert(values.custom == "11" and ScarletUI.db.char.cvarOriginalValues.custom == "7")
assert(ScarletUI.db.char.cvarOriginalValues.customDefault == "0")
assert(controls("customDefault"))
local input, default, remove = controls("custom")
default.func()
assert(values.custom == "0" and ScarletUI.db.char.cvarOriginalValues.custom == "7")
input.set(nil, "")
assert(values.custom == "7" and ScarletUI.db.global.CVarModule.overrides.custom == false)
controls("damageMeterEnabled").set(nil, "")
logout()
login()
ScarletUI:SetupCVars()
assert(values.damageMeterEnabled == "0" and ScarletUI.db.global.CVarModule.overrides.damageMeterEnabled == false)
assert(values.custom == "7" and ScarletUI.db.global.CVarModule.overrides.custom == false)

input, default, remove = controls("custom")
input.set(nil, "12")
remove.func()
assert(values.custom == "7" and ScarletUI.db.global.CVarModule.hiddenCVars.custom)
page().args.addCustom.args.addField.set(nil, "custom")
controls("custom").set(nil, "13")
combat = true
toggle(false)
controls("custom").set(nil, "")
assert(ScarletUI.db.global.CVarModule.enabled and values.custom == "13")
combat = false
failWrite = true
toggle(false)
assert(ScarletUI.db.char.cvarOriginalValues.custom == "7")
failWrite = false
ScarletUI:SetupCVars()
assert(values.custom == "7" and ScarletUI.db.char.cvarOriginalValues.custom == nil)
assert(ScarletUI.db.global.CVarModule.overrides.custom == "13")
values.custom = "8"
ScarletUI:SetupCVars()
assert(values.custom == "8", "Disabled module must not keep restoring")
toggle(true)
assert(values.custom == "13" and ScarletUI.db.char.cvarOriginalValues.custom == "8")

-- Overrides are synced, not enforced: a change by the player or another addon
-- becomes the shared override, right away where CVAR_UPDATE fires.
values.custom = "14"
events.CVAR_UPDATE()
assert(ScarletUI.db.global.CVarModule.overrides.custom == "14")
ScarletUI:SetupCVars()
assert(values.custom == "14")
-- Without the event it is picked up at logout, and the next login keeps it.
values.custom = "15"
logout()
login()
ScarletUI:SetupCVars()
assert(values.custom == "15" and ScarletUI.db.global.CVarModule.overrides.custom == "15")
-- A value typed in settings wins over an outside change not yet picked up.
values.custom = "16"
controls("custom").set(nil, "13")
assert(values.custom == "13" and ScarletUI.db.global.CVarModule.overrides.custom == "13")
-- A character that never received the overrides cannot replace them.
logout()
character, values.custom, combat = "Late", "40", true
login()
ScarletUI:SetupCVars()
logout()
assert(saved.global.CVarModule.overrides.custom == "13")
character, values.custom, combat = "First", "13", false
login()
ScarletUI:SetupCVars()

omniCC = true
ScarletUI.db.global.CVarModule.overrides.countdownForCooldowns = "1"
ScarletUI:SetupCVars()
assert(values.countdownForCooldowns == "0")
events.CVAR_UPDATE()
assert(ScarletUI.db.global.CVarModule.overrides.countdownForCooldowns == "1", "OmniCC's 0 is not a change")
assert(ScarletUI.db.char.cvarOriginalValues.countdownForCooldowns == "1")
controls("XpBarText").set(nil, "1")
assert(reloads == 1)
toggle(false)
assert(values.countdownForCooldowns == "1" and values.XpBarText == "0" and reloads == 2)
omniCC = false

toggle(true)
page().args.addCustom.args.addField.set(nil, "shared")
controls("shared").set(nil, "6")
assert(ScarletUI.db.global.CVarModule.originalValues.shared == "4")

-- A global disable restores each character's backup when that character logs in.
toggle(true)
logout()
character, values.custom = "Second", "20"
login()
ScarletUI:SetupCVars()
assert(ScarletUI.db.char.cvarOriginalValues.custom == "20")
assert(ScarletUI.db.global.CVarModule.originalValues.shared == "4")
assert(ScarletUI.db.char.cvarOriginalValues.shared == nil)
toggle(false)
assert(values.custom == "20" and values.shared == "4")
logout()
character, values.custom = "First", "13"
login()
ScarletUI:SetupCVars()
assert(values.custom == "8")

-- Resetting preferences must retain every character's existing backup.
toggle(true)
saved.char["Offline - Test Realm"] = { cvarOriginalValues = { custom = "30" } }
ScarletUI.Setup = ScarletUI.SetupCVars
ScarletUI:ResetDefaults()
assert(values.custom == "8", "Reset must restore custom CVars removed from preferences")
assert(saved.char["Offline - Test Realm"].cvarOriginalValues.custom == "30")
assert(not ScarletUI.db.global.CVarModule.enabled and values.damageMeterEnabled == "0")
toggle(false)
assert(values.damageMeterEnabled == "0")
print("PASS: CVar snapshots, settings actions, real AceDB reloads, disable/re-enable, failures, combat, OmniCC, character backups, and reset")

-- Fresh installs stay disabled and are asked in the welcome window, not by
-- this popup (tests/welcome.lua). Installs from before the welcome window that
-- never answered the offer still get it.
local function Offered() return { global = { CVarModule = { onboarding = "offer", enabled = false } } } end
saved, values.damageMeterEnabled = {}, "6"
login()
ScarletUI:SetupCVars()
flush()
assert(shown == nil and ScarletUI.db.global.welcome == "pending")
assert(not ScarletUI.db.global.CVarModule.enabled and values.damageMeterEnabled == "6")
-- Declining is remembered through AceDB reloads.
saved = Offered()
login()
ScarletUI:SetupCVars()
assert(not ScarletUI.db.global.CVarModule.enabled and values.damageMeterEnabled == "6")
assert(shown == nil, "Offer should wait until setup finishes")
flush()
assert(shown == "SCARLET_CVAR_ENABLE")
click(false)
logout()
login()
ScarletUI:SetupCVars()
flush()
assert(shown == nil and not ScarletUI.db.global.CVarModule.enabled)

-- Enabling later shows restoration instructions; disabling restores the snapshot.
page().args.enabled.set(nil, true)
flush()
assert(shown == "SCARLET_CVAR_ENABLE" and values.damageMeterEnabled == "6")
click(true)
assert(values.damageMeterEnabled == "1" and shown == nil)
assert(ScarletUI.db.char.cvarOriginalValues.damageMeterEnabled == "6")
flush()
assert(shown == "SCARLET_CVAR_REVIEW")
assert(StaticPopupDialogs[shown].button1 == "Got It" and StaticPopupDialogs[shown].button2 == nil)
assert(StaticPopupDialogs[shown].OnCancel == nil, "Information dialog must not offer a revert action")
assert(StaticPopupDialogs[shown].text:find("go to Game Settings, and turn off Enable CVar Overrides", 1, true))
logout()
login()
ScarletUI:SetupCVars()
flush()
assert(shown == "SCARLET_CVAR_REVIEW", "Unacknowledged instructions must survive reload")
click(true)
assert(ScarletUI.db.global.CVarModule.enabled and values.damageMeterEnabled == "1")
-- Acknowledging and repeated sessions must never replace the saved original.
for _ = 1, 3 do
    logout()
    login()
    ScarletUI:SetupCVars()
    flush()
    assert(shown == nil and ScarletUI.db.char.cvarOriginalValues.damageMeterEnabled == "6")
end
toggle(false)
assert(values.damageMeterEnabled == "6" and not ScarletUI.db.global.CVarModule.enabled)
logout()
login()
ScarletUI:SetupCVars()
flush()
assert(shown == nil)

-- Enabling and acknowledging from the offer persists and does not repeat.
saved = Offered()
login()
ScarletUI:SetupCVars()
flush()
click(true)
flush()
click(true)
logout()
login()
ScarletUI:SetupCVars()
flush()
assert(shown == nil and ScarletUI.db.global.CVarModule.enabled and values.damageMeterEnabled == "1")

-- Combat delays enabling, but an informational acknowledgement is always safe.
saved, values.damageMeterEnabled, combat = Offered(), "6", true
login()
ScarletUI:SetupCVars()
flush()
assert(shown == nil and values.damageMeterEnabled == "6")
combat = false
events.PLAYER_REGEN_ENABLED()
flush()
assert(shown == "SCARLET_CVAR_ENABLE")
combat = true
click(true)
assert(not ScarletUI.db.global.CVarModule.enabled and values.damageMeterEnabled == "6")
combat = false
events.PLAYER_REGEN_ENABLED()
flush()
click(true)
flush()
combat = true
click(true)
assert(ScarletUI.db.global.CVarModule.onboarding == "done" and values.damageMeterEnabled == "1")
combat = false
events.PLAYER_REGEN_ENABLED()
flush()
assert(shown == nil)
toggle(false)
assert(values.damageMeterEnabled == "6")

-- Reload instructions wait until the restoration instructions are acknowledged.
saved = { global = { CVarModule = { onboarding = "offer", enabled = false, overrides = { XpBarText = "1" } } } }
values.XpBarText, reloads = "0", 0
login()
ScarletUI:SetupCVars()
flush()
click(true)
assert(values.XpBarText == "1" and reloads == 0)
flush()
assert(shown == "SCARLET_CVAR_REVIEW")
click(true)
assert(reloads == 1 and values.XpBarText == "1")
toggle(false)
assert(reloads == 2 and values.XpBarText == "0")

-- Old AceDB saves omitted enabled=true; preserve both old enabled and disabled installs.
for _, enabled in ipairs({ true, false }) do
    saved = { global = { CVarModule = {} } }
    if not enabled then saved.global.CVarModule.enabled = false end
    login()
    assert(ScarletUI.db.global.CVarModule.enabled == enabled)
    ScarletUI:SetupCVars()
    flush()
    assert(shown == nil)
end
print("PASS: fresh CVar opt-in, restoration instructions, long-term snapshots, exact restoration, combat guards, manual enable, and legacy migration")

-- nameplateThreatDisplay is a bitfield whose raw string is an opaque encoding:
-- the module keeps it as words and writes it with C_CVar.SetCVarBitfield.
local THREAT = "nameplateThreatDisplay"
local threatBits, bitWrites, rawWrites, overridesSeen = {}, {}, {}, {}
local function threatRaw() -- Stands in for the client's encoding.
    return "v" .. (threatBits[1] and 1 or 0) .. (threatBits[2] and 1 or 0) .. (threatBits[3] and 1 or 0)
end
local function setThreat(p, f, h) threatBits = { p, f, h } end
local baseGetCVar, baseSetCVar, baseDefault = GetCVar, SetCVar, GetCVarDefault
GetCVar = function(name) if name == THREAT then return threatRaw() end return baseGetCVar(name) end
GetCVarDefault = function(name) if name == THREAT then return "v000" end return baseDefault(name) end
SetCVar = function(name, value)
    if name ~= THREAT then return baseSetCVar(name, value) end
    table.insert(rawWrites, value)
    local p, f, h = assert(tostring(value):match("^v([01])([01])([01])$"), "Hand-written bitfield: " .. tostring(value))
    setThreat(p == "1", f == "1", h == "1")
    events.CVAR_UPDATE()
end
C_CVar.GetCVarBitfield = function(name, index) assert(name == THREAT); return threatBits[index] == true end
C_CVar.SetCVarBitfield = function(name, index, value)
    assert(name == THREAT and type(value) == "boolean")
    table.insert(bitWrites, index .. "=" .. tostring(value))
    threatBits[index] = value
    events.CVAR_UPDATE() -- Fires per bit; a halfway value must not be adopted.
    table.insert(overridesSeen, tostring(ScarletUI.db.global.CVarModule.overrides[THREAT]))
end
Enum = { NamePlateThreatDisplay = { None = 0, Progressive = 1, Flash = 2, HealthBarColor = 3 } }
local function reset() bitWrites, rawWrites, overridesSeen = {}, {}, {} end
local function same(list, expected) return table.concat(list, " ") == expected end

-- The default: Health Bar Color only, set bit by bit, with the old value backed up.
assert(ScarletUI:ArrayHasValue(ScarletUI.knownCVars, THREAT))
assert(ScarletUI.defaults.global.CVarModule.overrides[THREAT] == "Health Bar Color")
saved, character = { global = { CVarModule = { enabled = true, onboarding = "done" } } }, "Threat"
setThreat(true, true, false)
reset()
login()
ScarletUI:SetupCVars()
assert(same(bitWrites, "1=false 2=false 3=true"), table.concat(bitWrites, " "))
assert(#rawWrites == 0, "The default must not be written as a raw string")
assert(same(overridesSeen, "Health Bar Color Health Bar Color Health Bar Color"))
assert(ScarletUI.db.global.CVarModule.overrides[THREAT] == "Health Bar Color")
assert(ScarletUI.db.char.cvarOriginalValues[THREAT] == "Progressive, Flash")
local threatInput, threatDefault = controls(THREAT)
assert(threatInput.get() == "Health Bar Color" and threatInput.desc == "Current: Health Bar Color")
-- Applying again writes nothing.
reset()
ScarletUI:SetupCVars()
assert(#bitWrites == 0 and #rawWrites == 0)

-- A choice made in Blizzard's settings is kept, like any other CVar, and survives a login.
setThreat(true, false, true)
events.CVAR_UPDATE()
assert(ScarletUI.db.global.CVarModule.overrides[THREAT] == "Progressive, Health Bar Color")
logout()
login()
reset()
ScarletUI:SetupCVars()
assert(#bitWrites == 0 and #rawWrites == 0 and threatBits[1] and threatBits[3])

-- Typed words are checked, written bit by bit, then stored in their usual form.
threatInput, threatDefault = controls(THREAT)
assert(type(threatInput.validate(nil, "v101")) == "string")
assert(threatInput.validate(nil, " flash,HEALTH bar color ") == true and threatInput.validate(nil, "None") == true)
reset()
threatInput.set(nil, "flash, health bar color")
assert(not threatBits[1] and threatBits[2] and threatBits[3] and #rawWrites == 0)
events.CVAR_UPDATE()
assert(ScarletUI.db.global.CVarModule.overrides[THREAT] == "Flash, Health Bar Color")
reset()
threatInput.set(nil, "None")
assert(same(bitWrites, "1=false 2=false 3=false") and #rawWrites == 0)
-- The Default button writes back the client's own default string, then stores words.
threatInput.set(nil, "Flash")
reset()
threatDefault.func()
assert(same(rawWrites, "v000") and ScarletUI.db.global.CVarModule.overrides[THREAT] == "None")
-- Clearing restores the backup bit by bit.
threatInput.set(nil, "Flash")
reset()
threatInput.set(nil, "")
assert(threatBits[1] and threatBits[2] and not threatBits[3] and #rawWrites == 0)
assert(ScarletUI.db.global.CVarModule.overrides[THREAT] == false)

-- A raw value saved before this CVar was kept as words is the player's choice:
-- written back as the client gave it, then stored as words.
logout()
saved.global.CVarModule.overrides[THREAT] = "v100"
setThreat(false, false, true)
login()
reset()
ScarletUI:SetupCVars()
assert(same(rawWrites, "v100") and ScarletUI.db.global.CVarModule.overrides[THREAT] == "Progressive")

-- Clients without the enum or the bitfield API skip it without error.
for _, missing in ipairs({ "enum", "api" }) do
    local enum, setBits = Enum, C_CVar.SetCVarBitfield
    if missing == "enum" then Enum = nil else C_CVar.SetCVarBitfield = nil end
    logout()
    saved.global.CVarModule.overrides[THREAT] = nil
    login()
    reset()
    ScarletUI:SetupCVars()
    toggle(false)
    toggle(true)
    assert(#bitWrites == 0 and #rawWrites == 0, missing)
    assert(not ScarletUI:CVarExists(THREAT))
    Enum, C_CVar.SetCVarBitfield = enum, setBits
end
print("PASS: nameplateThreatDisplay bitfield default, kept choices, typed words, Default, clear, legacy raw value, and unsupported clients")

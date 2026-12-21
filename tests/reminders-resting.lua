-- Run from the addon root: lua tests/reminders-resting.lua
-- Hide in Towns and Inns: no reminder icon while resting, except from a ready
-- check until a minute after it; leaving shows a missing or low buff at once.
local mock = dofile("tests/mock.lua")
GameTooltip = CreateFrame("GameTooltip", "GameTooltip")

local ELIXIR = 13452
local resting, aura, water = false, nil, 0
IsResting = function() return resting end
UnitClass = function() return "Mage", "MAGE" end
UnitLevel = function() return 60 end
UnitIsDeadOrGhost = function() return false end
UnitAffectingCombat = function() return InCombatLockdown() end
IsControlKeyDown = function() return false end
C_Spell = {
    GetSpellName = function(id) return id == 5504 and "Conjure Water" or nil end,
    GetSpellTexture = function(id) return "spell" .. id end,
}
IsPlayerSpell = function(id) return id == 5504 end
C_Item = {
    GetItemInfo = function() return "Elixir of the Mongoose", nil, nil, 51, 46, nil, nil, 20 end,
    GetItemInfoInstant = function(id) return id, nil, nil, nil, "icon" .. id, 0, 2 end,
    GetItemSpell = function(id) return "Mongoose", id end,
    GetItemCount = function(id) return id == 5350 and water or 1 end,
}
BACKPACK_CONTAINER, NUM_BAG_SLOTS = 0, 0
C_Container = { GetContainerNumSlots = function() return 1 end, GetContainerItemID = function() return ELIXIR end }
C_UnitAuras = {
    GetPlayerAuraBySpellID = function(id) return id == ELIXIR and aura or nil end,
    GetAuraDataBySpellName = function() return nil end,
}

LibStub = function() return { New = function(_, _, defaults) return defaults end } end
ScarletUI = {}
dofile("Modules/Helpers.lua")
dofile("Modules/Database.lua")
assert(ScarletUI.defaults.global.remindersHideResting == true, "On by default")
local global = {
    conjureReminders = { food = 0, water = 1 }, xpFoodModule = {}, elixirReminderModule = { enabled = true },
    flaskReminderModule = {}, campReminderModule = { enabled = true, items = {} },
    remindersAnchor = "CENTER", reminderLowMinutes = 10, remindersHideResting = true,
}
ScarletUI.db = { global = global }
function ScarletUI:GetWoWVersion() return "FOREVER", 16001 end
function ScarletUI:IsSettingsPageEnabled() return true end
dofile("Modules/Reminders.lua")
dofile("Modules/Options.lua")

ScarletUI:SetupElixirReminder()
ScarletUI:SetupCampReminders()
ScarletUI:SetupConjureReminders()
local elixir, conjure, switch = ScarletUIElixirReminder, ScarletUIConjureWater, ScarletUIRemindersPage
local option = ScarletUI:GetRemindersSettingsPage(global, 1).args.remindersHideResting
local function Shown(want, why)
    assert(elixir.shown == want and conjure.shown == want and switch.shown == want, why)
end
local function Rest(on)
    resting = on
    mock.fire("PLAYER_UPDATE_RESTING")
end

-- Resting.
Shown(true, "Shown out in the world")
Rest(true)
Shown(false, "Resting hides every icon and the page switch")
mock.fire("BAG_UPDATE_DELAYED")
mock.fire("PLAYER_ENTERING_WORLD")
Shown(false, "Updates while resting keep them hidden")

-- Leaving.
Rest(false)
Shown(true, "Leaving shows missing buffs at once")
aura = { expirationTime = GetTime() + 3600, duration = 3600 }
mock.fire("UNIT_AURA", "player")
assert(not elixir.shown and conjure.shown, "A healthy buff shows nothing")
Rest(true)
mock.wait(3300) -- it turns low in town, with no event
Shown(false, "A buff turning low while resting stays hidden")
Rest(false)
Shown(true, "Leaving shows a low buff at once")
aura = nil
mock.fire("UNIT_AURA", "player")

-- The ready check.
Rest(true)
mock.fire("READY_CHECK", "Someone", 30)
Shown(true, "A ready check while resting shows them")
mock.wait(20)
mock.fire("READY_CHECK_FINISHED", false)
mock.wait(59)
Shown(true, "They stay for a minute after the check")
mock.wait(2)
Shown(false, "They hide a minute after the check")
mock.fire("READY_CHECK", "Someone", 30)
mock.wait(89)
Shown(true, "A check whose end is never heard: its length and a minute")
mock.wait(2)
Shown(false, "then hidden all the same")
-- A second check starts the wait again.
mock.fire("READY_CHECK", "Someone", 30)
mock.fire("READY_CHECK_FINISHED", false)
mock.wait(50)
mock.fire("READY_CHECK", "Someone", 30)
mock.fire("READY_CHECK_FINISHED", false)
mock.wait(50)
Shown(true, "A second check starts the minute again")
mock.wait(11)
Shown(false, "and it ends once")

-- Combat: the mock errors on a protected change. All of it lands afterwards.
Rest(false)
mock.fire("PLAYER_REGEN_DISABLED")
mock.combat(true)
Rest(true)
mock.fire("READY_CHECK", "Someone", 30)
mock.fire("READY_CHECK_FINISHED", false)
mock.wait(61)
option.set(nil, false)
option.set(nil, true)
Rest(false)
Shown(false, "Nothing shows in combat")
mock.combat(false)
mock.fire("PLAYER_REGEN_ENABLED")
Shown(true, "Shown after combat")
mock.fire("PLAYER_REGEN_DISABLED")
mock.combat(true)
Rest(true)
mock.combat(false)
mock.fire("PLAYER_REGEN_ENABLED")
Shown(false, "Combat ending in a resting area keeps them hidden")

-- Being moved.
Rest(false)
elixir.scripts.OnDragStart()
Rest(true)
Shown(true, "Not hidden while dragged")
elixir.scripts.OnDragStop()
Shown(false, "Hidden once dropped")

-- The switch.
assert(option.type == "toggle" and option.name == "Hide in Towns and Inns" and option.get() == true)
assert(option.order > 0 and option.order < 2.999, "Among the icons' settings")
option.set(nil, false)
assert(global.remindersHideResting == false)
Shown(true, "Off shows them while resting")
Rest(false)
Rest(true)
mock.fire("READY_CHECK", "Someone", 30)
mock.fire("READY_CHECK_FINISHED", false)
mock.wait(61)
Shown(true, "Off: resting and ready checks change nothing")
option.set(nil, true)
Shown(false, "On hides them again")

-- Eating in town: a ready check mid-meal finds the countdown running.
local FOOD = 787
C_Container.GetContainerItemID = function() return FOOD end
global.xpFoodModule.enabled = true
ScarletUI:SetupXPFood()
local food, timer = ScarletUIXPFood, nil
for _, frame in ipairs(mock.frames) do
    if frame.parent == food and type(frame.text) == "table" then timer = frame end
end
assert(food.active and not food.shown and not timer.shown)
mock.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", FOOD)
mock.wait(4)
mock.fire("READY_CHECK", "Someone", 30)
timer.scripts.OnUpdate(timer)
assert(food.shown and timer.shown and timer.text.text == 6, "The countdown started while hidden")

print("PASS: reminders hide while resting, come back for a ready check and on leaving, wait for combat to end, and stay as they were with the switch off")

-- Run from the addon root: lua tests/conjure-reminders.lua
-- Mage conjure reminders: an icon that casts the highest known rank of Conjure
-- Food or Conjure Water while the bags hold fewer stacks of what it makes than
-- the setting asks for.
local mock = dofile("tests/mock.lua")
GameTooltip = CreateFrame("GameTooltip", "GameTooltip")

local SECRET = mock.SECRET
local class = "MAGE"
UnitClass = function() return "Mage", class end
UnitIsDeadOrGhost = function() return false end
IsControlKeyDown = function() return false end

local NAMES = { [587] = "Conjure Food", [597] = "Conjure Food", [5504] = "Conjure Water",
    [5505] = "Conjure Water", [5506] = "Conjure Water", [37420] = "Conjure Water", [27090] = "Conjure Water" }
local known = { [587] = true, [597] = true, [5504] = true, [5505] = true }
C_Spell = {
    GetSpellName = function(id) return NAMES[id] end,
    GetSpellTexture = function(id) return "spell" .. id end,
}
IsPlayerSpell = function(id) return known[id] == true end

-- Bag counts by item ID; stack sizes by item ID (nil while loading).
local counts, stacks = {}, { [1113] = 20, [2288] = 20, [2136] = 20, [5349] = 20, [5350] = 20, [30703] = 20,
    [22018] = 20 }
-- Read once, on load: `secretCounts` makes every count secret.
local secretCounts = false
GetItemCount = function(id) return secretCounts and SECRET or counts[id] or 0 end
GetItemInfo = function(id) return "item", nil, nil, nil, nil, nil, nil, stacks[id] end
GetItemInfoInstant = function(id) return id end

local pageOn = true
ScarletUI = { db = { global = { conjureReminders = { food = 1, water = 3 }, xpFoodModule = {} } } }
dofile("Modules/Helpers.lua")
function ScarletUI:IsSettingsPageEnabled(id)
    assert(id == "remindersSettings")
    return pageOn
end
dofile("Modules/Reminders.lua")
LibStub = function() return {} end
dofile("Modules/Options.lua")

ScarletUI:SetupConjureReminders()
local food, water = ScarletUIConjureFood, ScarletUIConjureWater
assert(#ScarletUI.conjureFrames == 2 and food and water)
assert(food.template == "SecureActionButtonTemplate" and food.attributes.type2 == "spell")
assert(water.events.BAG_UPDATE_DELAYED and water.events.SPELLS_CHANGED)

-- Empty bags: the highest known rank of each, cast on the player.
assert(food.shown and food.attributes.spell == 597 and food.attributes.unit == "player")
assert(water.shown and water.attributes.spell == 5505 and water.texture.file == "spell5505")
assert(water.hint == "Right-click to cast Conjure Water. 0 / 3 stacks.", water.hint)

-- Hidden at the wanted stacks, shown below them; lower-rank water doesn't count.
counts[2288], counts[5350] = 60, 200
mock.fire("BAG_UPDATE_DELAYED")
assert(not water.shown)
counts[2288] = 59
mock.fire("BAG_UPDATE_DELAYED")
assert(water.shown and water.hint:find("2.9 / 3 stacks", 1, true), water.hint)
-- A partial stack counts as its share: 2 full and 10 of 20 is 2.5, under 3.
counts[2288] = 50
mock.fire("BAG_UPDATE_DELAYED")
assert(water.shown and water.hint:find("2.5 / 3 stacks", 1, true))
counts[1113] = 20
mock.fire("BAG_UPDATE_DELAYED")
assert(not food.shown)

-- A new rank learned: its item is what counts now.
known[5506] = true
mock.fire("SPELLS_CHANGED")
assert(water.shown and water.attributes.spell == 5506 and water.hint:find("0 / 3", 1, true))
counts[2136] = 60
mock.fire("BAG_UPDATE_DELAYED")
assert(not water.shown)

-- A stack size still loading: hidden until that item's info arrives.
counts[2136], stacks[2136] = 0, nil
mock.fire("BAG_UPDATE_DELAYED")
assert(not water.shown)
stacks[2136] = 20
mock.fire("GET_ITEM_INFO_RECEIVED", 999)
assert(not water.shown)
mock.fire("GET_ITEM_INFO_RECEIVED", 2136)
assert(water.shown)
-- Secret counts are quiet.
secretCounts = true
mock.fire("BAG_UPDATE_DELAYED")
assert(not water.shown)
secretCounts = false
mock.fire("BAG_UPDATE_DELAYED")
assert(water.shown)

-- Combat hides it and nothing changes until it ends; then it catches up.
mock.fire("PLAYER_REGEN_DISABLED")
mock.combat(true)
assert(not water.shown and not food.shown)
counts[1113] = 0
mock.fire("BAG_UPDATE_DELAYED")
ScarletUI:UpdateConjureReminders()
assert(not water.shown and not food.shown)
mock.combat(false)
mock.fire("PLAYER_REGEN_ENABLED")
assert(water.shown and food.shown)

-- The settings: two numbers on the Reminders page; 0 turns the icon off.
local page = ScarletUI:GetRemindersSettingsPage(ScarletUI.db.global, 1)
local waterOption, foodOption = page.args.conjureWater, page.args.conjureFood
assert(not page.hidden() and waterOption.type == "range" and waterOption.min == 0 and waterOption.max == 10)
assert(waterOption.get() == 3 and foodOption.get() == 1 and not waterOption.hidden())
assert(waterOption.desc:find("0 turns it off"))
waterOption.set(nil, 0)
assert(not water.shown and ScarletUI.db.global.conjureReminders.water == 0)
waterOption.set(nil, 3)
assert(water.shown)
-- The page's switch turns both off.
pageOn = false
ScarletUI:UpdateConjureReminders()
assert(not water.shown and not food.shown)
pageOn = true
ScarletUI:UpdateConjureReminders()
assert(water.shown)
-- TBC's top ranks, learned out of ID order: 27090 (Glacier Water, level 70)
-- is above 37420 (Mountain Spring Water, level 65), and only its water counts.
known[37420] = true
mock.fire("SPELLS_CHANGED")
assert(water.shown and water.attributes.spell == 37420)
known[27090], counts[30703] = true, 60
mock.fire("SPELLS_CHANGED")
assert(water.shown and water.attributes.spell == 27090 and water.hint:find("0 / 3", 1, true))
counts[22018] = 60
mock.fire("BAG_UPDATE_DELAYED")
assert(not water.shown)
known[37420], known[27090] = nil, nil
-- No rank known: no icon, no setting.
known[5504], known[5505], known[5506] = nil, nil, nil
mock.fire("SPELLS_CHANGED")
assert(not water.shown and waterOption.hidden() and food.shown)

-- Not a mage: no icons and no settings.
ScarletUI.conjureFrames = nil
class = "PRIEST"
ScarletUI:SetupConjureReminders()
assert(ScarletUI.conjureFrames == nil)
for key in pairs(ScarletUI:GetRemindersSettingsPage(ScarletUI.db.global, 1).args) do
    assert(not key:find("^conjure"), key)
end

print("PASS: conjure reminders cast the highest known rank, count only its item in stacks (a partial stack as its share), hide at the wanted stacks, turn off at 0 and with the page switch, wait for combat to end, and stay away from other classes")

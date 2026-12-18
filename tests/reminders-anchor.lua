-- Run from the addon root: lua tests/reminders-anchor.lua
-- The reminders bar's Bar Anchor: Center keeps the row's middle still, Left its
-- first icon at the left edge, Right its first icon at the right edge. Changing
-- it or dropping the bar re-saves the position from where the bar stands, so it
-- never jumps; in combat the change waits until combat ends.
local mock = dofile("tests/mock.lua")
GameTooltip = CreateFrame("GameTooltip", "GameTooltip")
UIParent:SetSize(1000, 800)

UnitClass = function() return "Mage", "MAGE" end
UnitIsDeadOrGhost = function() return false end
IsControlKeyDown = function() return false end
local NAMES = { [587] = "Conjure Food", [5504] = "Conjure Water" }
C_Spell = {
    GetSpellName = function(id) return NAMES[id] end,
    GetSpellTexture = function(id) return "spell" .. id end,
}
IsPlayerSpell = function(id) return NAMES[id] ~= nil end
local counts = {}
GetItemCount = function(id) return counts[id] or 0 end
GetItemInfo = function(id) return "item", nil, nil, nil, nil, nil, nil, 20 end
GetItemInfoInstant = function(id) return id end
-- Empty bags: no camp item, so only the switch and the two conjure icons show.
BACKPACK_CONTAINER, NUM_BAG_SLOTS = 0, 0
C_Container = { GetContainerNumSlots = function() return 0 end }

local global = {
    conjureReminders = { food = 1, water = 1 }, xpFoodModule = {},
    campReminderModule = { enabled = true, items = {} }, remindersAnchor = "CENTER",
}
ScarletUI = { db = { global = global } }
dofile("Modules/Helpers.lua")
function ScarletUI:GetWoWVersion() return "FOREVER" end
function ScarletUI:IsSettingsPageEnabled() return true end
dofile("Modules/Reminders.lua")
LibStub = function() return {} end
dofile("Modules/Options.lua")

ScarletUI:SetupConjureReminders()
ScarletUI:SetupCampReminders()
local bar, switch = ScarletUIReminders, ScarletUIRemindersPage
local food, water = ScarletUIConjureFood, ScarletUIConjureWater
local option = ScarletUI:GetRemindersSettingsPage(global, 1).args.remindersAnchor

-- The bar's edges on a 1000 by 800 screen, from its one point on UIParent.
local function Offset(point, width, height)
    return point:find("LEFT") and 0 or point:find("RIGHT") and width or width / 2,
        point:find("BOTTOM") and 0 or point:find("TOP") and height or height / 2
end
function bar:GetLeft()
    local point, relativeTo, relativePoint, x = self:GetPoint(1)
    assert(relativeTo == UIParent)
    return Offset(relativePoint, 1000, 800) + x - Offset(point, self.width, self.height)
end
function bar:GetBottom()
    local point, _, relativePoint, _, y = self:GetPoint(1)
    return select(2, Offset(relativePoint, 1000, 800)) + y - select(2, Offset(point, self.width, self.height))
end
function bar:GetRight() return self:GetLeft() + self.width end
function bar:GetTop() return self:GetBottom() + self.height end
local function Middle() return (bar:GetLeft() + bar:GetRight()) / 2 end
-- Where an icon sits on the bar: the side it hangs from and its offset.
local function At(icon)
    local point, relativeTo, relativePoint, x = unpack(icon.points[1])
    assert(relativeTo == bar and point == relativePoint)
    return point, x
end
local function Saved() return table.concat(global.remindersPosition or {}, " ") end
local function Drop(point, x, y)
    bar.points = { { point, UIParent, point, x, y } } -- as the client re-anchors a dropped frame
    food.scripts.OnDragStop()
end

-- The option, first among the reminder icons' settings, before the macros.
assert(option.type == "select" and option.get() == "CENTER" and option.name == "Bar Anchor")
assert(table.concat(option.sorting, ",") == "CENTER,LEFT,RIGHT")
assert(option.order > 0 and option.order < 0.5)

-- Center, never moved: today's spot, laid out from the left as before.
assert(switch.shown and food.shown and water.shown and bar.width == 132)
assert(table.concat(bar.points[1], " ", 3) == "CENTER -18 150")
assert(bar.points[1][1] == "LEFT" and select(2, At(switch)) == 0 and select(2, At(food)) == 48 and select(2, At(water)) == 96)
-- Dropped in the middle: the client's CENTER point is saved as it was.
Drop("CENTER", 100, 50)
assert(Saved() == "CENTER CENTER 100 50" and Middle() == 600)
-- Dropped near a corner: the middle of the row is still the anchor.
Drop("TOPLEFT", 40, -50)
assert(Saved() == "TOP TOP -394 -50" and bar:GetLeft() == 40 and bar:GetTop() == 750)
Drop("CENTER", 100, 50)
-- An icon going away shrinks the row toward its middle.
counts[5350] = 20
mock.fire("BAG_UPDATE_DELAYED")
assert(not water.shown and bar.width == 84 and Middle() == 600)
counts[5350] = nil
mock.fire("BAG_UPDATE_DELAYED")
assert(water.shown and bar.width == 132 and Middle() == 600)

-- Left, with icons showing: the bar doesn't move; the row grows to the right.
local left, right = bar:GetLeft(), bar:GetRight()
option.set(nil, "LEFT")
assert(global.remindersAnchor == "LEFT" and Saved() == "LEFT LEFT 534 50")
assert(bar:GetLeft() == left and bar:GetRight() == right)
assert(At(switch) == "LEFT" and select(2, At(food)) == 48 and select(2, At(water)) == 96)
counts[5350] = 20
mock.fire("BAG_UPDATE_DELAYED")
assert(not water.shown and bar:GetLeft() == left and bar:GetRight() == left + 84)
counts[5350] = nil
mock.fire("BAG_UPDATE_DELAYED")

-- Right: still no jump; the switch takes the right edge, the row grows left.
option.set(nil, "RIGHT")
assert(Saved() == "RIGHT RIGHT -334 50" and bar:GetLeft() == left and bar:GetRight() == right)
local side, x = At(switch)
assert(side == "RIGHT" and x == 0 and select(2, At(food)) == -48 and select(2, At(water)) == -96)
counts[5350] = 20
mock.fire("BAG_UPDATE_DELAYED")
assert(not water.shown and bar:GetRight() == right and bar:GetLeft() == right - 84)
counts[5350] = nil
mock.fire("BAG_UPDATE_DELAYED")
-- A drop keeps the client's TOP or BOTTOM and anchors the right edge.
Drop("BOTTOMLEFT", 10, 20)
assert(Saved() == "BOTTOMRIGHT BOTTOMRIGHT -858 20" and bar:GetLeft() == 10 and bar:GetBottom() == 20)
option.set(nil, "LEFT")
assert(Saved() == "BOTTOMLEFT BOTTOMLEFT 10 20")
option.set(nil, "RIGHT")
-- Ctrl-click: the default spot, the first icon still at the screen's middle.
IsControlKeyDown = function() return true end
switch.scripts.OnClick()
IsControlKeyDown = function() return false end
assert(global.remindersPosition == nil and table.concat(bar.points[1], " ", 3) == "CENTER 18 150")
assert(bar.points[1][1] == "RIGHT" and bar:GetRight() == 518)

-- In combat the bar and its secure icons stay put; the change lands after it.
Drop("CENTER", 100, 50)
local before = Saved()
mock.fire("PLAYER_REGEN_DISABLED")
mock.combat(true)
option.set(nil, "CENTER")
assert(global.remindersAnchor == "CENTER" and Saved() == before and bar.points[1][1] == "RIGHT")
mock.combat(false)
mock.fire("PLAYER_REGEN_ENABLED")
assert(Saved() == "CENTER CENTER 100 50" and Middle() == 600 and At(switch) == "LEFT")
assert(switch.shown and food.shown and water.shown)

-- Reset Defaults with Right: the bar goes back to the Center default spot and
-- no position is saved again, whether a setup places the bar before its first
-- layout (the food reminder's does) or only lays it out (these two).
local function Defaulted()
    return global.remindersPosition == nil and bar.points[1][1] == "LEFT"
        and table.concat(bar.points[1], " ", 3) == "CENTER -18 150" and At(switch) == "LEFT"
end
for _, placeFirst in ipairs({ true, false }) do
    option.set(nil, "RIGHT")
    Drop("CENTER", 100, 50)
    assert(global.remindersPosition[1] == "RIGHT")
    global.remindersAnchor, global.remindersPosition = "CENTER", nil -- as db:ResetDB leaves them
    if placeFirst then food.Place() end
    ScarletUI:SetupCampReminders()
    ScarletUI:SetupConjureReminders()
    assert(Defaulted() and option.get() == "CENTER")
    -- A later layout leaves it there.
    mock.fire("BAG_UPDATE_DELAYED")
    assert(Defaulted())
end

print("PASS: the reminders bar anchors by its middle, left or right edge, keeps its place when the anchor changes or it is dropped, and waits for combat to end, and Reset Defaults puts it back")

-- Run from the addon root: python tools/run-tests.py
-- Craft Profit's next step (Modules/CraftProfit.lua) with the trainer and the
-- profession window open together, as the owner had it at Alchemy 15: the
-- route's first step (Elixir of Minor Strength, learned, materials in the bags)
-- is crafted, and the reason line is never about a later step (Elixir of Minor
-- Fortitude, which the trainer can't teach until skill 50).
local mock = dofile("tests/mock.lua")

Enum = {}
local book = mock.professionsBook()
SecondsToTime = function(s) return s .. " sec" end
GameTooltip_Hide = function() end
GameTooltip = mock.Frame("GameTooltip")
local tip = {}
GameTooltip.SetOwner = function(self, owner) self.owner, tip = owner, {} end
GameTooltip.IsOwned = function(self, f) return self.owner == f end
GameTooltip.ClearLines = function() tip = {} end
GameTooltip.AddLine = function(_, text) tip[#tip + 1] = text end
time = os.time
mock.templates.WowStyle1DropdownTemplate = function(f)
    f.SetupMenu = function() end
    f.GenerateMenu = function() end
end

local calls = {}
local function Call(name, ...) calls[#calls + 1] = { name, ... } end

-- 765 Silverleaf, 3371 Empty Vial; 2454 Strength, 3383 Fortitude.
local NAMES = { [2447] = "Peacebloom", [765] = "Silverleaf", [3371] = "Empty Vial", [2454] = "Elixir of Minor Strength",
    [3383] = "Elixir of Minor Fortitude" }
local BAGS = { [765] = 85, [3371] = 255 }
C_Item = {
    GetItemInfo = function(id)
        if not NAMES[id] then return nil end
        return NAMES[id], nil, nil, nil, nil, nil, nil, nil, nil, nil, 10, nil, nil, 0
    end,
    GetItemInfoInstant = function(id) return id, nil, nil, nil, 134400 end,
    GetItemCount = function(id) return BAGS[id] or 0 end,
}
C_TooltipInfo = { GetItemByID = function() end }
local AH = { [2447] = 5, [765] = 10, [3371] = 4, [2454] = 20, [3383] = 40 }
local OUTPUT = { [1] = 2454, [2] = 3383 }
C_TradeSkillUI = {
    GetBaseProfessionInfo = function() return { professionName = "Alchemy", skillLevel = 15, maxSkillLevel = 150 } end,
    GetChildProfessionInfo = function() end,
    GetAllRecipeIDs = function() return { 1, 2 } end,
    GetRecipeInfo = function(id)
        if id == 1 then
            return { name = "Elixir of Minor Strength", learned = true, relativeDifficulty = 0, maxTrivialLevel = 70, numSkillUps = 1 }
        end
        return { name = "Elixir of Minor Fortitude", learned = false, maxTrivialLevel = 130, numSkillUps = 1 }
    end,
    GetRecipeSchematic = function(id)
        return { outputItemID = OUTPUT[id], reagentSlotSchematics = {
            { reagents = { { itemID = 765 } }, quantityRequired = id },
            { reagents = { { itemID = 3371 } }, quantityRequired = 1 },
            id == 2 and { reagents = { { itemID = 2447 } }, quantityRequired = 1 } or nil } }
    end,
    -- Blizzard's recipe list count ("[85]"); TradeSkillRecipeInfo has no numAvailable.
    GetCraftableCount = function(id) return id == 1 and 85 or 0 end,
    CraftRecipe = function(...) Call("CraftRecipe", ...) end,
}
GetMoney = function() return 100000 end
-- An Alchemy trainer listing Fortitude as unavailable (skill 50).
IsTradeskillTrainer = function() return true end
GetNumTrainerServices = function() return 2 end
GetTrainerServiceInfo = function(i)
    if i == 1 then return "Elixir of Minor Strength", "used" end
    return "Elixir of Minor Fortitude", "unavailable"
end
GetTrainerServiceSkillReq = function(i) return "Alchemy", i == 1 and 1 or 50, i == 1 end
GetTrainerServiceCost = function() return 100 end
BuyTrainerService = function(i) Call("BuyTrainerService", i) end

local db = { global = { craftProfit = { enabled = true, route = true } },
    char = { craftProfit = { professions = {}, targets = { Alchemy = 120 } } }, factionrealm = {} }
ScarletUI = {
    Timed = function(_, _, fn) return fn end,
    db = db,
    GetWoWVersion = function() return "FOREVER" end,
    HasPriceSource = function() return true end,
    CanMakeShoppingList = function() return false end,
    BuyPrice = function(_, id) return AH[id] end,
    VendorPrice = function() end,
    AuctionPrice = function(_, id) return AH[id], 0 end,
    PriceItemID = function(_, name) for id, n in pairs(NAMES) do if n == name then return id end end end,
    IndexPriceItemNames = function() end,
    Print = function() end,
}
mock.helpers()
dofile("Modules/CraftProfit.lua")
ScarletUI:SetupCraftProfit()
book.Open()
mock.fire("TRAINER_SHOW")
mock.fire("TRADE_SKILL_SHOW")
book.Open()
mock.wait(1)

local list = book.List()
local button = list.next
local function Hover()
    button.scripts.OnEnter(button)
    return table.concat(tip, "\n")
end
local function Has(text, find) return text:find(find, 1, true) ~= nil end

-- The route as the owner had it: Strength first, Fortitude learned at 50 later.
local steps = list.route.steps
assert(#steps >= 2 and steps[1].recipe.recipe.name == "Elixir of Minor Strength"
    and steps[#steps].recipe.recipe.name == "Elixir of Minor Fortitude", "route: " .. #steps .. " steps")

-- Both windows open: the first step is crafted (as many as the bags allow), not blocked
-- by the later step's trainer reason.
local text = Hover()
local n = math.min(steps[1].crafts, 85)
assert(button.action.run and Has(text, ("Click: Craft %d Elixir of Minor Strength"):format(n)), text)
assert(not Has(text, "Fortitude"), text)
button.scripts.OnClick(button)
assert(calls[#calls][1] == "CraftRecipe" and calls[#calls][2] == 1 and calls[#calls][3] == n)

-- Nothing to craft (no herbs): the reason is about the first step, still not Fortitude. The herbs
-- are the auction house's, which without Auctionator's lists has no button, so it is in the bar.
BAGS[765] = 0
C_TradeSkillUI.GetCraftableCount = function() return 0 end
Hover()
text = list.hint.text
assert(not button.action.run and Has(text, "Elixir of Minor Strength needs 1 Silverleaf in your bags"), text)
assert(not Has(text, "Fortitude needs skill"), text)

-- At the trainer alone: no reason about a later step either.
mock.fire("TRADE_SKILL_CLOSE")
text = list.hint.text
assert(not button.action.run and not Has(text, "Fortitude needs skill")
    and Has(text, "Nothing to learn here for the current step"), text)
IsTradeskillTrainer = function() return false end
mock.fire("TRAINER_CLOSED")

-- Herbs and vials for the whole route: the only item left to buy is Peacebloom, Fortitude's
-- alone. At the auction house the bar says so, as the player would have to come back for it;
-- anywhere else it stays on the first step.
BAGS[765], BAGS[3371] = 1000, 1000
mock.fire("BAG_UPDATE_DELAYED")
mock.wait(1)
mock.fire("AUCTION_HOUSE_SHOW")
text = Hover()
assert(Has(list.say.text, "Peacebloom at the auction house") and list.hint.text == "Buy it in the auction house window", list.say.text)
mock.fire("AUCTION_HOUSE_CLOSED")
mock.wait(1)
text = Hover()
assert(list.say.text == ("Craft %d Elixir of Minor Strength"):format(steps[1].crafts) and button.shown and not Has(text, "Peacebloom"), list.say.text)
mock.fire("AUCTION_HOUSE_SHOW")

-- Silverleaf now crafted from Peacebloom (as bolts are from cloth), none held: the item to buy is no
-- direct reagent of the first step, yet the bar says to buy it, with the window open; there is no
-- button without Auctionator's lists.
OUTPUT[3], AH[2447], AH[765] = 765, 1, 100
BAGS[765], BAGS[2447], BAGS[3371] = 0, 0, 1000
C_TradeSkillUI.GetAllRecipeIDs = function() return { 1, 2, 3 } end
local info, schematic = C_TradeSkillUI.GetRecipeInfo, C_TradeSkillUI.GetRecipeSchematic
C_TradeSkillUI.GetRecipeInfo = function(id)
    if id < 3 then return info(id) end
    return { name = "Silverleaf", learned = true, relativeDifficulty = 3, maxTrivialLevel = 10, numSkillUps = 1 }
end
C_TradeSkillUI.GetRecipeSchematic = function(id)
    if id < 3 then return schematic(id) end
    return { outputItemID = 765, reagentSlotSchematics = { { reagents = { { itemID = 2447 } }, quantityRequired = 2 } } }
end
mock.fire("TRADE_SKILL_SHOW")
book.Open()
mock.fire("BAG_UPDATE_DELAYED")
mock.wait(1)
Hover()
assert(Has(list.say.text, "Peacebloom at the auction house"), list.say.text)
assert(not button.action.run and not button.shown and list.hint.text == "Buy it in the auction house window", list.hint.text)
assert(#mock.errors == 0, mock.errors[1])

-- Run from the addon root: python tools/run-tests.py
-- Craft Profit's Cheap and Fast level routes (Modules/CraftProfit.lua). Cheap
-- (the default) takes the lowest expected spend per point, a craft's time counted as
-- CRAFT_COST; Fast counts it as FAST_CAP, so it takes the most points per craft as long
-- as a craft saved costs no more than that, learning fees included. Then the module in a fake Forever client: the Cheap and Fast choices
-- side by side: the pick is saved per character, each shows its route's cost and
-- crafts, and the steps, shopping list, Next step bar and the
-- Auctionator export follow the chosen route.
local mock = dofile("tests/mock.lua")
ScarletUI = {}
mock.helpers()
dofile("Modules/CraftProfit.lua")
local CP = ScarletUI.CraftProfit

local function R(t)
    t.reagents = t.reagents or {}
    t.skillUps = t.skillUps or 1
    t.value = t.value or 0
    return t
end
local function Crafts(route)
    local n = 0
    for _, step in ipairs(route.steps) do n = n + step.crafts end
    assert(n == route.skillCrafts, "skillCrafts sums the steps' crafts")
    return n
end

-- The owner's case at Alchemy 87: a green recipe that sells for what it costs
-- (free, so Cheap takes it for many crafts) against an orange one at 4s a craft.
local strength = R({ yellow = 60, grey = 100, cost = 30, value = 30, learned = true })
local potion = R({ yellow = 110, grey = 130, cost = 400, learned = true })
assert(CP.CRAFT_COST == 50 and CP.FAST_CAP == 10000)
local cheap = CP.Route(87, 95, { strength, potion })
local fast = CP.Route(87, 95, { strength, potion }, nil, nil, true)
local slow = 0
for k = 6, 13 do slow = slow + 40 / k end -- 1 / chance at 94 down to 87
assert(#cheap.steps == 1 and cheap.steps[1].recipe == strength and cheap.total == 0)
assert(#fast.steps == 1 and fast.steps[1].recipe == potion and Crafts(fast) == 8 and fast.total == 3200)
assert(Crafts(cheap) == math.ceil(slow) and Crafts(cheap) == 36)
-- Leaving fast out (or false) plans as Cheap did.
assert(CP.Route(87, 95, { strength, potion }, nil, nil, false).steps[1].recipe == strength)

-- No orange: the yellow recipe with the higher chance wins over a free green one.
local yellow = R({ yellow = 80, grey = 120, cost = 500, learned = true }) -- 0.75 at 90
local green = R({ yellow = 40, grey = 100, cost = 0, learned = true }) -- 1/6 at 90
fast = CP.Route(90, 91, { green, yellow }, nil, nil, true)
assert(fast.steps[1].recipe == yellow and fast.steps[1].crafts == 2)
assert(CP.Route(90, 91, { green, yellow }).steps[1].recipe == green)

-- Two orange recipes: the cheaper wins the tie; two points a craft beat one.
local dearOrange = R({ yellow = 110, grey = 130, cost = 300, learned = true })
local cheapOrange = R({ yellow = 110, grey = 130, cost = 100, learned = true })
fast = CP.Route(90, 92, { dearOrange, cheapOrange }, nil, nil, true)
assert(fast.steps[1].recipe == cheapOrange)
local double = R({ yellow = 110, grey = 130, cost = 900, learned = true, skillUps = 2 })
fast = CP.Route(90, 94, { cheapOrange, double }, nil, nil, true)
assert(fast.steps[1].recipe == double and Crafts(fast) == 2)

-- Green only where nothing better is left: the orange-then-yellow recipe until it
-- turns grey at 98, then the green one.
local short = R({ yellow = 95, grey = 98, cost = 100, learned = true })
local wide = R({ yellow = 40, grey = 120, cost = 0, learned = true })
fast = CP.Route(90, 100, { wide, short }, nil, nil, true)
assert(#fast.steps == 2 and fast.steps[1].recipe == short and fast.steps[1].to == 98)
assert(fast.steps[2].recipe == wide and fast.steps[2].from == 98 and fast.steps[2].to == 100)

-- Learning: Fast learns an orange recipe when the crafts it saves are worth its fee;
-- Cheap doesn't, since the free green one costs only the time.
local plans = R({ yellow = 120, grey = 140, cost = 50, learnAt = 50, learnCost = 10000 })
fast = CP.Route(90, 100, { green, plans }, nil, nil, true)
cheap = CP.Route(90, 100, { green, plans })
assert(#fast.learn == 1 and fast.learn[1] == plans and fast.steps[1].recipe == plans and Crafts(fast) == 10)
assert(fast.total == 10 * 50 + 10000)
assert(#cheap.learn == 0 and cheap.steps[1].recipe == green)
-- Past FAST_CAP a craft it doesn't: a fee or materials that ask more for what they save.
local saves = 0
for s = 90, 99 do saves = saves + 1 / CP.SkillUpChance(s, 80, 120) - 1 end
local pay = R({ yellow = 80, grey = 120, cost = 50, learned = true })
plans.learnCost = saves * CP.FAST_CAP * 0.99
assert(CP.Route(90, 100, { pay, plans }, nil, nil, true).learn[1] == plans)
plans.learnCost = saves * CP.FAST_CAP * 1.01
assert(#CP.Route(90, 100, { pay, plans }, nil, nil, true).learn == 0, "the fee is past the cap")
plans.learnCost = 5000
local lavish = R({ yellow = 120, grey = 140, cost = 50 + CP.FAST_CAP, learned = true }) -- 1 craft at 90 where pay takes 4/3
assert(CP.Route(90, 91, { pay, lavish }, nil, nil, true).steps[1].recipe == pay, "a third of a craft isn't worth a whole cap")
lavish.cost = 50 + CP.FAST_CAP / 4
assert(CP.Route(90, 91, { pay, lavish }, nil, nil, true).steps[1].recipe == lavish)
-- A small saving counts too: orange to 98, then 0.8 at 99 (1.25 crafts), so learning an
-- orange one saves a quarter craft, which is enough.
local almost = R({ yellow = 98, grey = 103, cost = 10, learned = true })
local spare = R({ yellow = 200, grey = 220, cost = 10, learnAt = 1, learnCost = 1 })
fast = CP.Route(95, 100, { almost, spare }, nil, nil, true)
assert(#fast.learn == 1 and fast.learn[1] == spare and fast.steps[1].recipe == almost and Crafts(fast) == 5)
assert(fast.steps[2].recipe == spare and fast.steps[2].from == 99)
-- What Cheap learns to go faster, Fast learns too: a 10c green recipe at 2/3 against an
-- orange one with a 1c fee, so Fast never plans more crafts than Cheap here.
local twoThirds = R({ yellow = 89, grey = 92, cost = 10, learned = true })
local quick = R({ yellow = 200, grey = 220, cost = 10, learnAt = 1, learnCost = 1 })
cheap = CP.Route(90, 91, { twoThirds, quick })
fast = CP.Route(90, 91, { twoThirds, quick }, nil, nil, true)
assert(cheap.learn[1] == quick and Crafts(cheap) == 1)
assert(fast.learn[1] == quick and Crafts(fast) == 1 and fast.skillCrafts <= cheap.skillCrafts and fast.total == 11)
-- Of two that save the same crafts, the lower fee.
local spare2 = R({ yellow = 200, grey = 220, cost = 10, learnAt = 1, learnCost = 900 })
local spare1 = R({ yellow = 200, grey = 220, cost = 10, learnAt = 1, learnCost = 400 })
fast = CP.Route(90, 100, { wide, spare2, spare1 }, nil, nil, true)
assert(#fast.learn == 1 and fast.learn[1] == spare1)
-- Stuck: nothing learned reaches past 98, so Fast learns what does.
fast = CP.Route(90, 100, { short, plans }, nil, nil, true)
assert(not fast.stuckAt and fast.learn[1] == plans)

-- Held materials stay free up to the units held in both routes: Cheap uses the
-- held green recipe, Fast the bought orange one; with only held material the
-- orange held recipe runs until the stock is gone, then the yellow paid one.
local heldGreen = R({ yellow = 40, grey = 120, cost = 0, learned = true, limits = { [7] = 1 } })
local paidOrange = R({ yellow = 200, grey = 220, cost = 400, learned = true })
cheap = CP.Route(90, 95, { heldGreen, paidOrange }, { [7] = 100 })
fast = CP.Route(90, 95, { heldGreen, paidOrange }, { [7] = 100 }, nil, true)
assert(cheap.steps[1].recipe == heldGreen and cheap.total == 0)
assert(fast.steps[1].recipe == paidOrange and Crafts(fast) == 5 and fast.total == 2000)
local heldOrange = R({ yellow = 200, grey = 220, cost = 0, learned = true, limits = { [8] = 2 } })
local paidYellow = R({ yellow = 80, grey = 120, cost = 100, learned = true })
fast = CP.Route(90, 100, { paidYellow, heldOrange }, { [8] = 6 }, nil, true)
assert(fast.steps[1].recipe == heldOrange and fast.steps[1].crafts == 3 and fast.steps[1].cost == 0)
assert(fast.steps[2].recipe == paidYellow and fast.steps[2].from == 93)

-- The module in a fake Forever client -------------------------------------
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
GameTooltip.AddDoubleLine = function(_, left, right) tip[#tip + 1] = left .. ": " .. right end
time = os.time
mock.templates.WowStyle1DropdownTemplate = function(f)
    f.SetupMenu = function() end
    f.GenerateMenu = function() end
end

-- Alchemy 87/150. Elixir of Minor Strength (grey 100, yellow judged 50: green) from a
-- 10c Peacebloom; Healing Potion (grey 130, yellow judged 65: yellow) from a 5s Briarthorn.
local NAMES = { [100] = "Peacebloom", [101] = "Briarthorn", [201] = "Elixir of Minor Strength", [202] = "Healing Potion" }
local AH = { [100] = 10, [101] = 500 }
C_Item = {
    GetItemInfo = function(id)
        local name = NAMES[id]
        if not name then return nil end
        return name, nil, nil, nil, nil, nil, nil, nil, nil, nil, 0, nil, nil, 0
    end,
    GetItemInfoInstant = function(id) return id, nil, nil, nil, 134400 end,
    GetItemCount = function() return 0 end,
}
C_TooltipInfo = { GetItemByID = function() end }
C_TradeSkillUI = {
    GetBaseProfessionInfo = function() return { professionName = "Alchemy", skillLevel = 87, maxSkillLevel = 150 } end,
    GetChildProfessionInfo = function() end,
    GetAllRecipeIDs = function() return { 1, 2 } end,
    GetRecipeInfo = function(id)
        return { name = NAMES[200 + id], learned = true, maxTrivialLevel = id == 1 and 100 or 130, numSkillUps = 1 }
    end,
    GetRecipeSchematic = function(id)
        return { outputItemID = 200 + id, reagentSlotSchematics = {
            { reagents = { { itemID = 99 + id } }, quantityRequired = 1 } } }
    end,
    OpenRecipe = function() end,
}

local db = { global = { craftProfit = { enabled = true, route = true } },
    char = { craftProfit = { professions = {}, targets = { Alchemy = 95 } } }, factionrealm = {} }
ScarletUI = {
    Timed = function(_, _, fn) return fn end,
    db = db,
    GetWoWVersion = function() return "FOREVER" end,
    HasPriceSource = function() return true end,
    BuyPrice = function(_, id) return AH[id] end,
    VendorPrice = function() end,
    AuctionPrice = function(_, id) return AH[id], 0 end,
    PriceItemID = function(_, name) for id, n in pairs(NAMES) do if n == name then return id end end end,
    IndexPriceItemNames = function() end,
    -- Auctionator's shopping list: the export button shows, and what it was handed is kept.
    CanMakeShoppingList = function() return true end,
    MakeShoppingList = function(_, name, items) exported = { name = name, items = items } end,
    Print = function() end,
}
mock.helpers()
dofile("Modules/CraftProfit.lua")
CP = ScarletUI.CraftProfit
-- Builds finish in the frame they start, however busy the machine: this test reads rows
-- right after a redraw. (craft-profit-build.lua tests the spread over frames.)
CP.BUDGET = math.huge
ScarletUI:SetupCraftProfit()
book.Open()
mock.fire("TRADE_SKILL_SHOW")
book.Open()
mock.fire("TRADE_SKILL_CLOSED")
mock.wait(1)

local list = book.List()
-- Clicks the tab that isn't selected: Level route or Profits.
local function OtherTab()
    local tab = list.tabs[db.global.craftProfit.route and 2 or 1]
    tab.scripts.OnClick(tab)
end
local function Rows(kind)
    local rows = {}
    for _, row in ipairs(list.rows) do
        if row.shown and row.entry.kind == kind then rows[#rows + 1] = row end
    end
    return rows
end
local function Redraw() OtherTab(); OtherTab(); mock.wait(1) end

-- Default Cheap: both choices show, side by side, and the route takes the green elixir.
local cheap, quick = list.choices[1], list.choices[2]
local function Pick(choice) choice.scripts.OnClick(choice) end
assert(cheap.shown and quick.shown and db.char.craftProfit.routeFast == nil)
assert(select(2, quick:GetPoint()) == cheap and list.targetLabel.text == "up to skill")
local steps = Rows("step")
assert(steps[1].name.text == "Elixir of Minor Strength", steps[1].name.text)
assert(Rows("buy")[1].name.text == "Peacebloom")
local route = list.route
assert(not route.fast and route == route.cheapRoute and route.fastRoute.steps[1].recipe.recipe.name == "Healing Potion")
local cheapCrafts, fastCrafts = route.cheapRoute.skillCrafts, route.fastRoute.skillCrafts
assert(fastCrafts < cheapCrafts)
-- Each choice shows its route's cost and crafts.
assert(cheap.text.text:find(("Save gold:|r %s, %d crafts"):format(CP.Paid(route.cheapRoute.total), cheapCrafts), 1, true), cheap.text.text)
assert(quick.text.text:find(("Save time:|r %s, %d crafts"):format(CP.Paid(route.fastRoute.total), fastCrafts), 1, true), quick.text.text)
assert(cheap.text.text:find("|cffffd100Save gold", 1, true), "the chosen route's name is gold")
assert(quick.text.text:find("|cff999999Save time", 1, true))
assert(route.sales == 0 and not list.total.text:find("Vendors", 1, true), "vendors pay nothing: left out")
-- The tooltip has the difference.
quick.scripts.OnEnter(quick)
local text = table.concat(tip, "\n")
assert(text:find(("Next to Save gold: %d fewer crafts, but you pay %s more."):format(cheapCrafts - fastCrafts,
    CP.Gold(route.fastRoute.total - route.cheapRoute.total)), 1, true), text)
-- The Next step bar and the Auctionator export follow the Cheap route.
list.next.scripts.OnEnter(list.next)
assert(list.say.text:find("Peacebloom", 1, true), list.say.text)
assert(list.export.shown)
list.export.scripts.OnClick(list.export)
assert(exported and #exported.items == 1 and exported.items[1].name == "Peacebloom")

-- Fast: saved per character; the steps, shopping list and Next step bar follow it.
Pick(quick)
mock.wait(1)
assert(db.char.craftProfit.routeFast == true and db.global.craftProfit.routeFast == nil)
assert(list.route.fast and list.route == list.route.fastRoute)
steps = Rows("step")
assert(#steps == 1 and steps[1].name.text == "Healing Potion" and steps[1].cols[3].text == "about " .. fastCrafts)
local buys = Rows("buy")
assert(#buys == 1 and buys[1].name.text == "Briarthorn" and buys[1].entry.buy.buySpare == buys[1].entry.buy.spare
    and buys[1].cols[3].text == ("buy %d (%d spare)"):format(fastCrafts + buys[1].entry.buy.spare, buys[1].entry.buy.spare))
assert(quick.text.text:find("|cffffd100Save time", 1, true) and cheap.text.text:find("|cff999999Save gold", 1, true))
list.next.scripts.OnEnter(list.next)
assert(list.say.text:find("Briarthorn", 1, true), list.say.text)
exported = nil
list.export.scripts.OnClick(list.export)
assert(exported and #exported.items == 1 and exported.items[1].name == "Briarthorn"
    and exported.items[1].quantity == fastCrafts + buys[1].entry.buy.spare)
-- It stays across redraws and another click on it, and Cheap comes back with a click on Cheap.
Redraw()
Pick(quick)
mock.wait(1)
assert(db.char.craftProfit.routeFast == true and Rows("step")[1].name.text == "Healing Potion")
Pick(cheap)
mock.wait(1)
assert(db.char.craftProfit.routeFast == nil and Rows("step")[1].name.text == "Elixir of Minor Strength")
-- The Profits tab hides the choices.
OtherTab()
mock.wait(1)
assert(not cheap.shown and not quick.shown)

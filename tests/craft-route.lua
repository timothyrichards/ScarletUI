-- Run from the addon root: lua tests/craft-route.lua
-- Craft Profit's level route (Modules/CraftProfit.lua): skill-up odds from the
-- colours, yellow levels judged from colours seen, the cheapest route with
-- recipes to learn counted in its cost, the shopping list, and products valued
-- at what a vendor pays unless auction sales are counted. Then the module in a
-- fake Forever client: the profit list leaves unlearned recipes out, and the
-- route view prices a recipe item from its auction price with its age.
local mock = dofile("tests/mock.lua")
ScarletUI = {}
mock.helpers()
dofile("Modules/CraftProfit.lua")
local CP = ScarletUI.CraftProfit

local function near(a, b) return math.abs(a - b) < 1e-9 end

-- Skill-up chance: orange always, yellow from 1 falling to none at grey.
assert(CP.SkillUpChance(240, 250, 290) == 1)
assert(CP.SkillUpChance(250, 250, 290) == 1)
assert(CP.SkillUpChance(270, 250, 290) == 0.5) -- green starts halfway
assert(CP.SkillUpChance(290, 250, 290) == 0)
assert(CP.SkillUpChance(300, 250, 290) == 0)
assert(CP.SkillUpChance(249, 250, 250) == 1 and CP.SkillUpChance(250, 250, 250) == 0) -- no division by zero

-- Yellow from the colours seen.
local b = {}
CP.Observe(b, 250, "optimal", 285)
assert(b.lo == 251 and b.hi == nil)
b = {}
CP.Observe(b, 255, "medium", 285)
assert(b.hi == 255 and b.lo == 226)
b = {}
CP.Observe(b, 262, "easy", 285)
assert(b.hi == 239)
CP.Observe(b, 262, "optimal", 285) -- contradicts the bounds: ignored
assert(b.lo == nil and b.hi == 239)
assert(CP.Yellow({ lo = 251, hi = 261 }, 285) == 256)
assert(CP.Yellow({}, 290, 250) == 270) -- nothing seen: midway from the learn level to grey
assert(CP.Yellow({ hi = 239 }, 285, 230) == 234)
-- Seen only green (at 255, grey 275): yellow is judged 195..235, not 1..235.
b = {}
CP.Observe(b, 255, "easy", 275)
assert(b.hi == 235 and b.lo == nil)
assert(CP.Yellow(b, 275) == 215)
assert(math.abs(CP.SkillUpChance(255, CP.Yellow(b, 275), 275) - 1 / 3) < 1e-9)

-- Products count at what a vendor pays unless auction sales are counted.
assert(CP.SaleValue(10000, 100, nil) == 100)
assert(CP.SaleValue(10000, 100, true) == 9500)
assert(CP.SaleValue(nil, nil) == 0)

local function R(t)
    t.reagents = t.reagents or {}
    t.skillUps = t.skillUps or 1
    t.value = t.value or 0
    return t
end

-- One learned recipe: crafts follow the falling odds, cost is crafts x net.
local mace = R({ yellow = 250, grey = 290, cost = 300, value = 100, learned = true })
local route = CP.Route(260, 270, { mace })
local expected = 0
for s = 260, 269 do expected = expected + 1 / ((290 - s) / 40) end
assert(#route.steps == 1 and route.steps[1].from == 260 and route.steps[1].to == 270)
assert(route.steps[1].crafts == math.ceil(expected), route.steps[1].crafts)
assert(route.steps[1].cost == route.steps[1].crafts * 200)
assert(route.total == route.materials - route.sales and route.recipesCost == 0 and not route.stuckAt)

-- An orange recipe that gives two points per craft needs half the crafts.
route = CP.Route(200, 210, { R({ yellow = 250, grey = 290, cost = 10, learned = true, skillUps = 2 }) })
assert(route.steps[1].crafts == 5)

-- A recipe purchase counts in the total.
local plans = R({ yellow = 300, grey = 320, cost = 100, learnAt = 200, learnCost = 5000 })
route = CP.Route(250, 260, { plans })
assert(#route.learn == 1 and route.learn[1] == plans and route.recipesCost == 5000)
assert(route.steps[1].crafts == 10)
assert(route.total == route.materials - route.sales + 5000 and route.total == 6000)

-- An unlearned recipe wins when learning it costs less than it saves.
local green = R({ yellow = 100, grey = 300, cost = 100, learned = true })
local orange = R({ yellow = 400, grey = 450, cost = 100, learnAt = 200, learnCost = 500 })
local slow = 0
for s = 250, 269 do slow = slow + (100 + CP.CRAFT_COST) / ((300 - s) / 200) end -- a craft's time counts too
route = CP.Route(250, 270, { green, orange })
assert(#route.steps == 1 and route.steps[1].recipe == orange and route.total == 20 * 100 + 500)
orange.learnCost = slow -- now learning it costs more than the slow route
route = CP.Route(250, 270, { green, orange })
assert(#route.steps == 1 and route.steps[1].recipe == green and #route.learn == 0 and route.recipesCost == 0)

-- A recipe can't be used below its learn level.
orange.learnCost, orange.learnAt = 500, 260
route = CP.Route(250, 270, { green, orange })
assert(route.steps[1].recipe == green and route.steps[1].to == 260 and route.steps[2].recipe == orange)

-- A profitable recipe counts as free, so the faster of two free ones wins.
local fast = R({ yellow = 400, grey = 450, cost = 100, value = 120, learned = true })
local rich = R({ yellow = 100, grey = 300, cost = 100, value = 900, learned = true })
route = CP.Route(250, 255, { rich, fast })
assert(route.steps[1].recipe == fast)

-- Stuck: nothing learned gives skill past 254, so an expensive recipe to learn is taken.
local low = R({ yellow = 240, grey = 255, cost = 10, learned = true })
local dear = R({ yellow = 300, grey = 320, cost = 1000, learnAt = 250, learnCost = 100000 })
route = CP.Route(250, 260, { low, dear })
assert(not route.stuckAt and #route.learn == 1 and route.steps[#route.steps].recipe == dear)
route = CP.Route(250, 260, { low })
assert(route.stuckAt == 255 and route.steps[#route.steps].to == 255)

-- Already there: nothing to do.
route = CP.Route(260, 260, { low })
assert(#route.steps == 0 and route.total == 0)

-- A held, unpriced material is free but only as far as it goes: 6 held, 2 per
-- craft, shared by two orange recipes, so 3 crafts in all, then the dear one.
local free1 = R({ yellow = 300, grey = 320, cost = 0, learned = true, limits = { [7] = 2 } })
local free2 = R({ yellow = 300, grey = 320, cost = 0, learned = true, limits = { [7] = 2 } })
local paid = R({ yellow = 300, grey = 320, cost = 500, learned = true })
route = CP.Route(250, 260, { free1, free2, paid }, { [7] = 6 })
local freeCrafts = 0
for _, step in ipairs(route.steps) do
    if step.recipe ~= paid then freeCrafts = freeCrafts + step.crafts end
end
assert(freeCrafts == 3 and route.steps[#route.steps].recipe == paid and route.steps[#route.steps].crafts == 7)
assert(route.materials == 7 * 500 and not route.stuckAt)
-- Nothing held: the limited recipes are never picked.
route = CP.Route(250, 260, { free1, paid }, {})
assert(#route.steps == 1 and route.steps[1].recipe == paid)

-- Held material with a price is free too, up to the units held; past that each unit
-- costs its price. 6 held at 100c, 2 per craft: 3 free crafts, then 200c a craft,
-- dearer than the 150c recipe, which takes over.
local held = R({ yellow = 300, grey = 320, cost = 0, learned = true, limits = { [8] = 2 }, prices = { [8] = 100 } })
local bought = R({ yellow = 300, grey = 320, cost = 150, learned = true })
route = CP.Route(250, 260, { held, bought }, { [8] = 6 })
assert(route.steps[1].recipe == held and route.steps[1].crafts == 3 and route.steps[1].cost == 0)
assert(route.steps[2].recipe == bought and route.steps[2].crafts == 7 and route.materials == 7 * 150)
-- Cheaper than the other recipe even when bought (100c a craft): it keeps going, the
-- units past the stock costed. 5 held, 2 per craft: 2.5 crafts free, 7.5 bought.
held.prices[8], held.limits[8] = 50, 2
route = CP.Route(250, 260, { held, bought }, { [8] = 5 })
assert(#route.steps == 1 and route.steps[1].recipe == held and route.steps[1].crafts == 10)
assert(near(route.steps[1].cost, (20 - 5) * 50) and near(route.materials, 15 * 50), route.materials)

-- The owner's case: Elixir of Minor Fortitude (2 Earthroot, 1 Peacebloom, both held
-- and priced) against cheaper-to-buy recipes. Held, it costs nothing and wins while
-- it still gives skill-ups; with nothing held its materials cost more and it loses.
local fort = R({ yellow = 90, grey = 130, cost = 0, learned = true,
    reagents = { { id = 2449, count = 2 }, { id = 2447, count = 1 } },
    limits = { [2449] = 2, [2447] = 1 }, prices = { [2449] = 60, [2447] = 40 } })
local mana = R({ yellow = 90, grey = 130, cost = 120, learned = true })
route = CP.Route(80, 100, { mana, fort }, { [2449] = 425, [2447] = 167 })
assert(#route.steps == 1 and route.steps[1].recipe == fort and route.total == 0)
local buys = CP.Shopping(route.steps, function(id) return fort.prices[id] end, function() end,
    function(id) return ({ [2449] = 425, [2447] = 167 })[id] end)
assert(#buys == 2)
for _, entry in ipairs(buys) do assert(entry.buy == 0 and entry.held > 0) end
route = CP.Route(80, 100, { mana, fort }, {})
assert(route.steps[1].recipe == mana)
-- Held but short (Earthroot at 30c, so buying more still beats the other recipe): the
-- shopping list buys only the shortfall.
fort.prices[2449] = 30
route = CP.Route(80, 100, { mana, fort }, { [2449] = 10, [2447] = 167 })
buys = CP.Shopping(route.steps, function(id) return fort.prices[id] end, function() end,
    function(id) return ({ [2449] = 10, [2447] = 167 })[id] end)
local earth
for _, entry in ipairs(buys) do if entry.id == 2449 then earth = entry end end
assert(route.steps[1].recipe == fort and earth.held == 10 and earth.buy == 2 * route.steps[1].crafts - 10)

-- Intermediates: 1 stone (10c, or crafted from a 100c rough stone 2), 3 bar (40c),
-- 4 bolt (30c, or two crafted from one bar: 20c each).
local prices = { [1] = 10, [2] = 100, [3] = 40, [4] = 30 }
local stone = { name = "Stone", reagents = { { id = 2, count = 1 } }, yield = 1 }
local bolt = { name = "Bolt", reagents = { { id = 3, count = 1 } }, yield = 2 }
local cost, via = CP.UnitCoster(function(id) return prices[id] end, { [1] = { stone }, [4] = { bolt } })
assert(cost(1) == 10 and via(1) == nil) -- buying the stone is cheaper
assert(cost(4) == 20 and via(4) == bolt)
assert(cost(99) == nil) -- no price, no recipe
local helm = R({ reagents = { { id = 4, count = 3 }, { id = 3, count = 2 } }, cost = 0, learned = true })
local crafts, spend
buys, crafts, spend = CP.Shopping({ { recipe = helm, crafts = 5 } }, function(id) return prices[id] end, via,
    function(id) return id == 3 and 4 or 0 end)
-- 15 bolts: 8 crafts (16 bolts) from 8 bars; 10 bars for the helms; 4 bars held.
assert(#crafts == 1 and crafts[1].recipe == bolt and crafts[1].count == 8)
local byID = {}
for _, entry in ipairs(buys) do byID[entry.id] = entry end
assert(byID[4] == nil) -- crafted, nothing to buy or held
assert(byID[3].held == 4 and byID[3].buy == 14 and byID[3].cost == 560 and spend == 560)
-- Held bolts go first.
buys, crafts = CP.Shopping({ { recipe = helm, crafts = 5 } }, function(id) return prices[id] end, via,
    function(id) return id == 4 and 15 or 0 end)
assert(#crafts == 0)

-- The module in a fake Forever client -------------------------------------
Enum = {}
local book = mock.professionsBook()
SecondsToTime = function(s) return s .. " sec" end
GameTooltip_Hide = function() end
GameTooltip = mock.Frame("GameTooltip")
time = os.time
mock.templates.WowStyle1DropdownTemplate = function(f)
    f.SetupMenu = function() end
    f.GenerateMenu = function() end
end

-- 100 Copper Bar (50c), 201 Copper Mace and 202 Iron Mace (a vendor pays 10c, the AH 1g),
-- 900 Plans: Iron Mace (AH 50s, a day old).
local NAMES = { [100] = "Copper Bar", [201] = "Copper Mace", [202] = "Iron Mace", [900] = "Plans: Iron Mace" }
C_Item = {
    GetItemInfo = function(id)
        local name = NAMES[id]
        if not name then return nil end
        return name, nil, nil, nil, nil, nil, nil, nil, nil, nil, (id == 201 or id == 202) and 10 or 1, nil, nil,
            id == 302 and 1 or 0 -- 302 binds on pickup
    end,
    GetItemInfoInstant = function(id) return id, nil, nil, nil, 134400 end,
    GetItemCount = function(id) return id == 100 and 3 or 0 end,
}
C_TooltipInfo = {
    GetItemByID = function(id)
        return id == 900 and { lines = { { leftText = "Plans: Iron Mace" }, { leftText = "Requires Blacksmithing (250)" } } }
    end,
}
local AH = { [100] = 50, [201] = 10000, [202] = 10000, [900] = 5000 }

C_TradeSkillUI = {
    GetBaseProfessionInfo = function() return { professionName = "Blacksmithing", skillLevel = 255, maxSkillLevel = 300 } end,
    GetChildProfessionInfo = function() end,
    GetAllRecipeIDs = function() return { 1, 2 } end,
    GetRecipeInfo = function(id)
        if id == 1 then
            return { name = "Copper Mace", learned = true, relativeDifficulty = 2, maxTrivialLevel = 300, numSkillUps = 1 }
        end
        return { name = "Iron Mace", learned = false, maxTrivialLevel = 300, numSkillUps = 1 }
    end,
    GetRecipeSchematic = function(id)
        return { outputItemID = 200 + id, reagentSlotSchematics = {
            { reagents = { { itemID = 100 } }, quantityRequired = id == 1 and 4 or 2 } } }
    end,
    OpenRecipe = function(id) C_TradeSkillUI.opened = id end,
}

-- routeAuction: the removed Count auction sales box, saved ticked; dropped at setup.
local db = { global = { craftProfit = { enabled = true, showAll = true, routeAuction = true } },
    char = { craftProfit = { professions = {} } }, factionrealm = {} }
ScarletUI = {
    Timed = function(_, _, fn) return fn end,
    db = db,
    GetWoWVersion = function() return "FOREVER" end,
    HasPriceSource = function() return true end,
    CanMakeShoppingList = function() return false end,
    BuyPrice = function(_, id) return AH[id] end,
    VendorPrice = function() end,
    AuctionPrice = function(_, id) return AH[id], id == 900 and 1 or 0 end,
    PriceItemID = function(_, name) for id, n in pairs(NAMES) do if n == name then return id end end end,
    IndexPriceItemNames = function() end,
}
mock.helpers()
dofile("Modules/CraftProfit.lua")
CP = ScarletUI.CraftProfit
-- Builds finish in the frame they start, however busy the machine: this test reads rows
-- right after a redraw. (craft-profit-build.lua tests the spread over frames.)
CP.BUDGET = math.huge
ScarletUI:SetupCraftProfit()
assert(db.global.craftProfit.routeAuction == nil)
book.Open()
mock.fire("TRADE_SKILL_SHOW")
book.Open()
mock.wait(1)

local list = book.List()
-- Clicks the tab that isn't selected: Level route or Profits.
local function OtherTab()
    local tab = list.tabs[db.global.craftProfit.route and 2 or 1]
    tab.scripts.OnClick(tab)
end
local function Rows()
    local rows = {}
    for _, row in ipairs(list.rows) do
        if row.shown then rows[#rows + 1] = row end
    end
    return rows
end

-- The profit list is unchanged: Show all lists the learned recipe only, valued at the AH price.
local prof = db.char.craftProfit.professions.Blacksmithing
assert(#prof.recipes == 2 and prof.recipes[2].learned == false and prof.recipes[1].learned == nil)
local rows = Rows()
assert(#rows == 1 and rows[1].name.text == "Copper Mace", #rows)
assert(rows[1].cols[2].text == CP.Money(9500))
assert(not list.footer.shown and not list.bar.shown and not list.target.shown and list.showAll.shown)

-- Switch to the level route, target 270.
db.char.craftProfit.targets = { Blacksmithing = 270 }
OtherTab()
assert(db.global.craftProfit.route and list.footer.shown and list.bar.shown and list.target.shown and not list.showAll.shown)
assert(list.headers[1].text == "Step" and list.headers[5].text == "Gold")
for _, header in ipairs(list.headers) do -- no sorting in the route
    assert(not header.arrow.shown and not header.button.shown)
end
rows = Rows()
-- Copper Mace is green (yellow judged 120..210, so 165): 3 to 4 crafts per point at 190c each.
-- Iron Mace is orange (learned at 250, yellow judged 275): 15 crafts at 90c, plus 50s to learn.
assert(rows[1].entry.kind == "learn" and rows[1].name.text == "Learn Iron Mace", rows[1].name.text)
assert(rows[1].cols[2].text == "AH 1d" and rows[1].cols[2].textColor[1] == 1 and rows[1].cols[2].textColor[2] == 0.5,
    "an old AH recipe price shows its age in days, flagged")
assert(rows[1].cols[3].text == "at 250" and rows[1].cols[4].text == CP.Paid(5000))
assert(rows[2].entry.kind == "step" and rows[2].name.text == "Iron Mace" and rows[2].cols[2].text == "255-270")
assert(rows[2].cols[3].text == "15")
-- No auction sale assumed: each mace counts at the 10c a vendor pays, not 95s. The 3
-- bars held are free: only the 27 bought cost.
assert(rows[2].cols[4].text == CP.Paid(15 * (100 - 10) - 3 * 50), rows[2].cols[4].text)
assert(rows[3].entry.kind == "heading")
-- 30 bars needed, 3 held: buy 27.
assert(rows[4].entry.kind == "buy" and rows[4].cols[2].text == "have 3" and rows[4].cols[3].text == "buy 27")
assert(rows[4].cols[4].text == CP.Paid(1350))
assert(list.choices[1].text.text:find(CP.Paid(1350 - 150 + 5000), 1, true), list.choices[1].text.text)
-- The footer's one line: shopping list + recipe, then what vendors pay for the 15 maces.
local function Plain(text) return (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
assert(Plain(list.total.text) == "You pay 63s 50c first. Vendors then pay you 1s 50c.",
    list.total.text)
local function Notes()
    local notes = {}
    for _, row in ipairs(Rows()) do
        if row.entry.kind == "note" then notes[#notes + 1] = row end
    end
    return notes
end
-- Notes are ordinary one-line rows after the list, never one wrapping block.
assert(list.notes == nil)
local notes = Notes()
-- No trainer visit is on record yet, so one hint to open it.
local TRAINER_HINT = "See your trainer, with Unavailable ticked, to add its recipes"
assert(#notes == 2 and notes[1].name.text == TRAINER_HINT, notes[1].name.text)
assert(notes[2].name.text == "Some craft counts are rough guesses" and rows[#rows] == notes[2])
-- What is made always counts at what a vendor pays; no auction sales box.
assert(list.auction == nil)
for _, f in ipairs(mock.frames) do assert(f.text ~= "Count auction sales") end

-- A trainer's fee replaces the auction price, with its skill.
IsTradeskillTrainer = function() return true end
GetNumTrainerServices = function() return 2 end
GetTrainerServiceInfo = function(i) return i == 1 and "Iron Mace" or "Copper Mace", i == 1 and "unavailable" or "used" end
GetTrainerServiceSkillReq = function() return "Blacksmithing", 250, false end
GetTrainerServiceCost = function() return 2000 end
mock.fire("TRAINER_SHOW")
mock.wait(1)
assert(db.global.craftProfit.learn["Iron Mace"].cost == 2000 and not db.global.craftProfit.learn["Copper Mace"])
rows = Rows()
assert(rows[1].cols[2].text == "trainer" and rows[1].cols[4].text == CP.Paid(2000))
-- It listed an unavailable recipe, so Unavailable was ticked: the hint is gone for good.
assert(db.global.craftProfit.trainerUnavailable.Blacksmithing)
for _, row in ipairs(Notes()) do assert(row.name.text ~= TRAINER_HINT) end

-- Right-click leaves Iron Mace out; the route falls back to Copper Mace; a row brings it back.
rows[1].scripts.OnClick(rows[1], "RightButton")
rows = Rows()
assert(rows[1].entry.kind == "step" and rows[1].name.text == "Copper Mace")
local reset
for _, row in ipairs(rows) do reset = row.entry.kind == "reset" and row or reset end
assert(reset)
reset.scripts.OnClick(reset, "LeftButton")
assert(Rows()[1].name.text == "Learn Iron Mace")
-- Left-click on a route row opens a learned recipe step only: Learn, the
-- shopping list heading and its rows don't react.
local loaded, page = 0, ProfessionsFrame
ProfessionsFrame = nil -- not loaded yet, as far as this click sees
ProfessionsFrame_LoadUI = function() loaded = loaded + 1 end
local lines
GameTooltip.SetOwner = function() lines = {} end
GameTooltip.AddLine = function(_, text) lines[#lines + 1] = text end
GameTooltip.AddDoubleLine = function(_, left, right) lines[#lines + 1] = left .. ": " .. right end
GameTooltip.Show = function() end
local function Says(row, text)
    row.scripts.OnEnter(row)
    for _, line in ipairs(lines) do if line == text then return true end end
end
local function RowOf(kind)
    for _, row in ipairs(Rows()) do if row.entry.kind == kind then return row end end
end
for _, kind in ipairs({ "learn", "heading", "buy" }) do
    RowOf(kind).scripts.OnClick(RowOf(kind), "LeftButton")
    assert(C_TradeSkillUI.opened == nil and loaded == 0, kind)
    assert(not Says(RowOf(kind), "Click to open this recipe"), kind)
end
-- Iron Mace's step isn't learned yet: the click does nothing and the tooltip says so.
local step = RowOf("step")
assert(step.name.text == "Iron Mace" and step.highlightTexture.file, "step rows highlight on hover")
step.scripts.OnClick(step, "LeftButton")
assert(C_TradeSkillUI.opened == nil and loaded == 0)
assert(Says(step, "Not learned yet, so it can't open") and not Says(step, "Click to open this recipe"))
-- Leave Iron Mace out: Copper Mace, learned, is the step. Its click opens it, loading
-- Blizzard's professions UI first when it isn't yet.
RowOf("learn").scripts.OnClick(RowOf("learn"), "RightButton")
step = RowOf("step")
assert(step.name.text == "Copper Mace" and step.highlightTexture.file)
assert(Says(step, "Click to open this recipe") and Says(step, "Right-click to leave this recipe out"))
step.scripts.OnClick(step, "LeftButton")
assert(C_TradeSkillUI.opened == 1 and loaded == 1, tostring(C_TradeSkillUI.opened))
C_TradeSkillUI.opened = nil
ProfessionsFrame = {} -- loaded: not loaded again
step.scripts.OnClick(step, "LeftButton")
assert(C_TradeSkillUI.opened == 1 and loaded == 1)
C_TradeSkillUI.opened = nil
-- A shopping list Craft first row (none in this route, so one stands in) still opens its recipe.
local stepEntry = step.entry
step.entry = { kind = "craft", recipe = stepEntry.recipe, craft = { recipe = stepEntry.recipe, count = 2 } }
assert(Says(step, "Click to open this recipe"))
step.scripts.OnClick(step, "LeftButton")
assert(C_TradeSkillUI.opened == 1)
step.entry, C_TradeSkillUI.opened = stepEntry, nil
-- In combat it doesn't open, and the tooltip says why.
mock.combat(true)
step.scripts.OnClick(step, "LeftButton")
assert(C_TradeSkillUI.opened == nil)
assert(Says(step, "Can't open recipes in combat") and not Says(step, "Click to open this recipe"))
mock.combat(false)
assert(Says(step, "Click to open this recipe"))
step.scripts.OnLeave(step)
ProfessionsFrame, ProfessionsFrame_LoadUI = page, nil
for _, row in ipairs(Rows()) do
    if row.entry.kind == "reset" then row.scripts.OnClick(row, "LeftButton") end
end
assert(Rows()[1].name.text == "Learn Iron Mace")

-- Back to profits: the list is as it was.
OtherTab()
rows = Rows()
assert(#rows == 1 and rows[1].name.text == "Copper Mace" and list.headers[1].text == "Recipe")
assert(list.headers[5].text == "Return" and list.headers[4].arrow.shown and list.headers[4].button.shown,
    "the profit list's sort (Profit, the default) comes back")

-- Notes: counts, never lists ------------------------------------------------
local tip
GameTooltip.SetOwner = function() tip = {} end
GameTooltip.AddLine = function(_, text) tip[#tip + 1] = text end
GameTooltip.AddDoubleLine = function(_, left, right) tip[#tip + 1] = left .. ": " .. right end
GameTooltip.Show = function() end
local function TipHas(text)
    for _, line in ipairs(tip) do if line == text then return true end end
end

-- None of 300 Lava Core, 301 Fiery Core, 302 Bound Core, 303 Ghost Ore, 304
-- Dreamscale, 401..420 Ore 1..20 or 305 Frozen Rune has a price; 10 Frozen Runes
-- are held. Even ones that had a price before leave their recipes out silently.
CP.CRAFT_COST = 0 -- the prices alone decide: these bars cost less than a craft's time
NAMES[300], NAMES[301], NAMES[302] = "Lava Core", "Fiery Core", "Bound Core"
NAMES[304], NAMES[305] = "Dreamscale", "Frozen Rune"
for i = 2, 20 do NAMES[400 + i] = "Ore " .. i end
C_Item.GetItemCount = function(id) return id == 100 and 3 or id == 305 and 10 or 0 end
NAMES[901] = "Plans: Far Helm"
C_TooltipInfo.GetItemByID = function(id)
    if id == 901 then return { lines = { { leftText = "Requires Blacksmithing (280)" } } } end
    return id == 900 and { lines = { { leftText = "Plans: Iron Mace" }, { leftText = "Requires Blacksmithing (250)" } } }
end
local EXTRA = {
    [3] = { "Lava Helm", { 300 } }, [4] = { "Lava Boots", { 300 } }, [5] = { "Lava Belt", { 300, 301 } },
    [6] = { "Fire Belt", { 301 } },
    [7] = { "Bound Helm", { 302 } },                    -- binds on pickup, none held: left out
    [8] = { "Ghost Helm", { 303 } },
    [9] = { "Old Helm", { 300 }, grey = 250 },          -- grey at 250, below skill: no skill-up
    [30] = { "Mystery Helm", { 100 }, learned = false }, -- no learn price or level: not a candidate
    [31] = { "Far Helm", { 300 }, learned = false },     -- learned at 280, past the target: left out
    [32] = { "Dream Helm", { 304 } },                   -- no one sells Dreamscale: left out
    [33] = { "Rune Helm", { 305 } },                    -- Frozen Runes held: free, up to 10 crafts
    [34] = { "Rune Plate", { 305 }, count = 20 },       -- needs 20, 10 held: left out
}
for i = 1, 20 do EXTRA[9 + i] = { "Ore Helm " .. i, { 400 + i } } end
local ids = { 1, 2 }
for id in pairs(EXTRA) do ids[#ids + 1] = id end
local oldInfo, oldSchematic = C_TradeSkillUI.GetRecipeInfo, C_TradeSkillUI.GetRecipeSchematic
C_TradeSkillUI.GetAllRecipeIDs = function() return ids end
C_TradeSkillUI.GetRecipeInfo = function(id)
    local r = EXTRA[id]
    if not r then return oldInfo(id) end
    return { name = r[1], learned = r.learned ~= false, maxTrivialLevel = r.grey or 300, numSkillUps = 1,
        relativeDifficulty = r.learned ~= false and ((r.grey or 300) > 255 and 2 or 3) or nil }
end
C_TradeSkillUI.GetRecipeSchematic = function(id)
    local r = EXTRA[id]
    if not r then return oldSchematic(id) end
    local slots = {}
    for _, item in ipairs(r[2]) do slots[#slots + 1] = { reagents = { { itemID = item } }, quantityRequired = r.count or 1 } end
    return { outputItemID = 500 + id, reagentSlotSchematics = slots }
end
OtherTab() -- back to the route
mock.fire("TRADE_SKILL_LIST_UPDATE")
mock.wait(1)

-- No note about the unpriced materials or their recipes, and no trainer hint (visited).
notes = Notes()
assert(#notes == 1 and notes[1].name.text == "Some craft counts are rough guesses", notes[1].name.text)
for _, row in ipairs(Rows()) do
    for _, word in ipairs({ "Lava", "Fire Belt", "Bound", "Ghost", "Dream", "Mystery", "Far Helm", "Ore Helm", "Rune Plate" }) do
        assert(not row.name.text:find(word, 1, true), row.name.text)
    end
end

-- Rune Helm costs nothing to make from held Frozen Runes, so the route takes it, but only
-- for as many crafts as 10 runes allow; nothing to buy for them.
local runeCrafts, runeRow = 0, nil
for _, row in ipairs(Rows()) do
    if row.entry.kind == "step" and row.name.text == "Rune Helm" then runeCrafts = runeCrafts + row.entry.step.crafts end
    if row.entry.kind == "buy" and row.name.text == "Frozen Rune" then runeRow = row end
end
assert(runeCrafts > 0 and runeCrafts <= 10, runeCrafts)
assert(runeRow and runeRow.entry.buy.held - runeRow.entry.buy.spare == runeCrafts and runeRow.entry.buy.buy == 0)
-- Their tooltips say the runes are held, with no word about their price (the
-- product's sale price still shows).
local function NoPriceWords()
    for _, line in ipairs(tip) do
        assert(not line:find("no price", 1, true) and not line:find("price is old", 1, true), line)
        assert(not (line:find("Frozen Rune", 1, true) and line:lower():find("price")), line)
    end
end
for _, row in ipairs(Rows()) do
    if row.entry.kind == "step" and row.name.text == "Rune Helm" then
        row.scripts.OnEnter(row)
        assert(TipHas("1 Frozen Rune  |cff999999you have it|r: "), table.concat(tip, " / "))
        NoPriceWords()
    end
end
runeRow.scripts.OnEnter(runeRow)
assert(tip[1] == "Frozen Rune", tip[1])
NoPriceWords()

-- Every kind of note fits one row: a capped profession with no unlearned recipes, a recipe
-- not read, grey levels off and trainer recipes the game doesn't list; then one stuck at 100,
-- which says where it stops.
local profs = db.char.craftProfit.professions
profs.Mining = { skill = 300, max = 300, time = os.time(), greyOff = 1200,
    recipes = { { id = 99, name = "Smelt Ghost", reagents = {}, yield = 1 } } }
profs.Herbalism = { skill = 100, max = 150, time = os.time(), recipes = {} }
db.global.craftProfit.learn["Ghost Pick"] = { prof = "Mining", cost = 1, skill = 1, time = 0 }
local seen = {}
for _, name in ipairs({ "Blacksmithing", "Mining", "Herbalism" }) do
    db.char.craftProfit.selected = name
    OtherTab(); OtherTab()
    for _, row in ipairs(Notes()) do
        seen[#seen + 1] = row.name.text
        assert(#row.name.text <= 60 and not row.name.text:find("\n"), row.name.text)
    end
end
-- Mining and Herbalism have no recipe the route can use, so no estimated yellow and no estimates note.
assert(#seen == 1 + 5 + 2, table.concat(seen, " | "))
-- Mining: the rank-cap note and the open-the-window note (Smelt Ghost wasn't read) still show.
assert(seen[2] == "Your rank ends at this skill: train the next rank to go on", seen[2])
assert(seen[3] == "Open this profession's window so the route can read it", seen[3])
-- Herbalism, stuck at 100 with nothing to name.
assert(seen[7] == "Stops at 100: a trainer may teach what comes next", seen[7])
assert(seen[8] == "Only recipes you know: the game lists no others here", seen[8])

-- A rescan reads each recipe's schematic once a session: the next list update
-- (SPELLS_CHANGED: a recipe may have changed, so it does read them) gives the
-- same recipes in the same order without asking for it again.
local schematicCalls, Schematic = 0, C_TradeSkillUI.GetRecipeSchematic
C_TradeSkillUI.GetRecipeSchematic = function(...)
    schematicCalls = schematicCalls + 1
    return Schematic(...)
end
mock.fire("TRADE_SKILL_LIST_UPDATE")
mock.wait(1)
local before = profs.Blacksmithing.recipes
mock.fire("TRADE_SKILL_LIST_UPDATE")
mock.wait(1)
assert(profs.Blacksmithing.recipes == before, "a list update with nothing changed read the recipes again")
mock.fire("SPELLS_CHANGED")
mock.fire("TRADE_SKILL_LIST_UPDATE")
mock.wait(1)
local after = profs.Blacksmithing.recipes
assert(after ~= before and schematicCalls == 0, schematicCalls)
local function SameTable(a, b)
    if type(a) ~= "table" then return a == b end
    for k, v in pairs(a) do if not SameTable(v, b[k]) then return false end end
    for k in pairs(b) do if a[k] == nil then return false end end
    return true
end
assert(SameTable(before, after))
-- As read from the schematic: reagents, product and yield.
assert(after[1].output == 201 and after[1].yield == 1 and #after[1].reagents == 1)
assert(after[1].reagents[1].id == 100 and after[1].reagents[1].count == 4 and after[2].reagents[1].count == 2)
assert(after[1].reagents ~= before[1].reagents, "each scan has its own reagent tables")

-- Blizzard's thresholds in the route --------------------------------------
-- The shipped table (Forever only) lists Copper Mace as yellow at 280, grey at
-- 300, so from 255 it is orange: 15 crafts at 190c each beat learning Iron Mace.
-- Iron Mace isn't in the table: its yellow is still judged from the colours,
-- so the estimates note stays.
C_TradeSkillUI.GetAllRecipeIDs = function() return { 1, 2 } end
mock.fire("TRADE_SKILL_LIST_UPDATE")
mock.wait(1)
db.char.craftProfit.selected = "Blacksmithing"
CP.THRESHOLDS = { [1] = 280300 }
OtherTab(); OtherTab()
assert(db.global.craftProfit.route)
local function Steps()
    local steps = {}
    for _, row in ipairs(Rows()) do if row.entry.kind == "step" then steps[#steps + 1] = row end end
    return steps
end
local function NoteTexts()
    local t = {}
    for _, row in ipairs(Notes()) do t[row.name.text] = true end
    return t
end
local steps = Steps()
assert(#steps == 1 and steps[1].name.text == "Copper Mace" and steps[1].cols[2].text == "255-270", #steps)
assert(steps[1].cols[3].text == "15" and steps[1].entry.step.recipe.exact == true)
assert(steps[1].entry.step.recipe.yellow == 280 and steps[1].entry.step.recipe.grey == 300)
steps[1].scripts.OnEnter(steps[1])
assert(TipHas("100% chance of a point at skill 255. Turns yellow at 280, grey at 300."))
-- The footer's tooltip keeps the other sums.
list.footer.scripts.OnEnter(list.footer)
for _, sum in ipairs({ { "You pay for materials", list.route.materials }, { "You pay for recipes and ranks", list.route.recipesCost },
    { "Vendors pay you", list.route.sales }, { "In all you pay", list.route.total } }) do
    assert(TipHas(sum[1] .. ": " .. CP.Gold(sum[2])), table.concat(tip, " / "))
end
assert(NoteTexts()["Some craft counts are rough guesses"])
-- Both in the table: no estimates note.
CP.THRESHOLDS = { [1] = 280300, [2] = 285300 }
OtherTab(); OtherTab()
assert(not NoteTexts()["Some craft counts are rough guesses"])
-- No table (any client but Forever, or a recipe new since it was built): the colour estimate as before.
CP.THRESHOLDS = nil
OtherTab(); OtherTab()
steps = Steps()
assert(steps[1].name.text == "Iron Mace" and steps[1].entry.step.recipe.exact == false)
assert(steps[1].entry.step.recipe.yellow == 275 and NoteTexts()["Some craft counts are rough guesses"])
steps[1].scripts.OnEnter(steps[1])
assert(TipHas("100% chance of a point at skill 255. Turns yellow at about 275, grey at 300."))

-- Trainer recipes no trainer has shown ------------------------------------
-- 40 Steel Mace is unlearned, taught by no item the add-on knows, and in the shipped
-- table (yellow 258, grey 300). With the table the route plans it without a trainer
-- visit: skill 258 (its yellow) and fee 2000 (Iron Mace's, the trainer recipe seen
-- nearest in skill), both marked about.
EXTRA[40] = { "Steel Mace", { 100 }, learned = false }
C_TradeSkillUI.GetAllRecipeIDs = function() return { 1, 2, 40 } end
mock.fire("TRADE_SKILL_LIST_UPDATE")
mock.wait(1)
db.char.craftProfit.targets.Blacksmithing = 300
db.char.craftProfit.skip = { [2] = true } -- leave Iron Mace out
db.global.craftProfit.trainerUnavailable, db.char.craftProfit.trainerLists = {}, nil
local HINT = "See your trainer, with Unavailable ticked, to add its recipes"
local ESTIMATES = '"About" skills and prices are guesses: see your trainer before you buy'
local function Redraw() OtherTab(); OtherTab() end
local function LearnRow(name)
    for _, row in ipairs(Rows()) do
        if row.entry.kind == "learn" and row.name.text == "Learn " .. name then return row end
    end
end

-- No table (any client but Forever): as before, Steel Mace is left out and the hint shows.
CP.THRESHOLDS = nil
Redraw()
assert(not LearnRow("Steel Mace") and NoteTexts()[HINT] and not NoteTexts()[ESTIMATES])

CP.THRESHOLDS = { [1] = 280300, [2] = 285300, [40] = 258300 }
Redraw()
local steel = LearnRow("Steel Mace")
assert(steel, "planned without a trainer visit")
-- It turns yellow at 258: safe to say it can be learned by then. No trainer has shown it.
assert(steel.cols[2].text == "not seen" and steel.cols[3].text == "at about 258" and steel.cols[4].text == CP.Paid(2000, true),
    steel.cols[3].text .. " " .. steel.cols[4].text)
assert(NoteTexts()[ESTIMATES] and not NoteTexts()[HINT], "the route plans without the visit: no hint")
steel.scripts.OnEnter(steel)
assert(TipHas("Trainer fee: " .. CP.Paid(2000, true)) and TipHas("Needs skill about 258"))
assert(TipHas("Skill and price are guesses until you see your trainer."))

-- No trainer fee recorded for the profession: the fee shows as unknown and counts 0.
local ironRecord = db.global.craftProfit.learn["Iron Mace"]
db.global.craftProfit.learn["Iron Mace"] = nil
Redraw()
steel = LearnRow("Steel Mace")
assert(steel and steel.cols[4].text == "price unknown" and steel.entry.input.learnCost == 0)
db.global.craftProfit.learn["Iron Mace"] = ironRecord

-- A readable source text that names no trainer leaves it out, as before (no hint: the
-- table plans trainer recipes without the visit); one naming a trainer, or one that
-- can't be read, keeps it in.
C_TradeSkillUI.GetRecipeSourceText = function() return "|cFFFFD200Drop:|r Defias Smith" end
Redraw()
assert(not LearnRow("Steel Mace") and not NoteTexts()[HINT])
C_TradeSkillUI.GetRecipeSourceText = function() return "|cFFFFD200Trainer|r" end
Redraw()
assert(LearnRow("Steel Mace"))
C_TradeSkillUI.GetRecipeSourceText = function() return "" end
Redraw()
assert(LearnRow("Steel Mace"))
-- A recipe item the add-on knows teaches it: the item's price, not a trainer estimate.
NAMES[903] = "Plans: Steel Mace"
Redraw()
assert(not (LearnRow("Steel Mace") and LearnRow("Steel Mace").cols[2].text == "trainer"))
NAMES[903] = nil
C_TradeSkillUI.GetRecipeSourceText = nil

assert(CP.SourceIsTrainer(nil) == nil and CP.SourceIsTrainer("  ") == nil)
assert(CP.SourceIsTrainer("|cFFFFD200Vendor:|r Bob\n|cFFFFD200Trainer|r") == true)
assert(CP.SourceIsTrainer("Drop: Trainer Dummy") == false)
assert(CP.NearestFee({ a = { prof = "X", skill = 100, cost = 5 }, b = { prof = "X", skill = 140, cost = 9 },
    c = { prof = "Y", skill = 120, cost = 1 } }, "X", 120) == 9, "a tie takes the dearer")

-- A visit with Unavailable ticked that doesn't list Steel Mace: one of the two recipes it
-- should have shown is missing, so the list rules nothing out and the estimate stays. With
-- LISTED of them shown, Steel Mace would be in doubt and left out.
IsTradeskillTrainer = function() return true end
GetNumTrainerServices = function() return 1 end
GetTrainerServiceInfo = function() return "Gold Mace", "unavailable" end
GetTrainerServiceSkillReq = function() return "Blacksmithing", 290, false end
GetTrainerServiceCost = function() return 9000 end
mock.fire("TRAINER_SHOW")
mock.wait(1)
assert(db.global.craftProfit.trainerUnavailable.Blacksmithing and LearnRow("Steel Mace"))
CP.LISTED = 0.5
Redraw()
assert(not LearnRow("Steel Mace"))
CP.LISTED = 0.75
db.global.craftProfit.trainerUnavailable, db.global.craftProfit.learn["Gold Mace"] = {}, nil

-- A trainer visit records the real skill and fee: they replace the estimate.
GetNumTrainerServices = function() return 1 end
GetTrainerServiceInfo = function() return "Steel Mace", "available" end
GetTrainerServiceSkillReq = function() return "Blacksmithing", 255, true end
GetTrainerServiceCost = function() return 3000 end
mock.fire("TRAINER_SHOW")
mock.wait(1)
steel = LearnRow("Steel Mace")
assert(steel and steel.cols[3].text == "at 255" and steel.cols[4].text == CP.Paid(3000), steel and steel.cols[3].text)
assert(not NoteTexts()[ESTIMATES])
-- Steel Mace now starts at 255, not ~258: the plan changed, and a note says why.
local VISIT = "Route changed: your trainer showed the real skills and prices"
assert(NoteTexts()[VISIT], "the visit's exact skills changed the plan")
-- Another visit records nothing new: the note stays while the plan does.
mock.fire("TRAINER_SHOW")
mock.wait(1)
assert(NoteTexts()[VISIT])
-- A visit that leaves the plan as it was (it shows a recipe the game doesn't list):
-- no note. Then buying bars changes the plan: still no note, the trainer didn't.
GetTrainerServiceInfo = function() return "Gold Mace", "available" end
GetTrainerServiceSkillReq = function() return "Blacksmithing", 290, false end
mock.fire("TRAINER_SHOW")
mock.wait(1)
assert(not NoteTexts()[VISIT], "the plan stayed as it was")
local planBefore = db.char.craftProfit.routePlan.Blacksmithing
local OldCount = C_Item.GetItemCount
C_Item.GetItemCount = function(id) return id == 100 and 500 or OldCount(id) end
mock.fire("BAG_UPDATE_DELAYED")
Redraw()
assert(db.char.craftProfit.routePlan.Blacksmithing ~= planBefore, "held bars change the plan")
assert(not NoteTexts()[VISIT], "a later change in held stock isn't the trainer's")
C_Item.GetItemCount = OldCount
mock.fire("BAG_UPDATE_DELAYED")
mock.wait(1) -- the scan it asks for, before the edits below
db.global.craftProfit.learn["Gold Mace"] = nil
Redraw()

-- Past the rank's cap -----------------------------------------------------
-- RouteOrder: at 150 of 150 to 225 (the owner's Engineering case), the rank first, then
-- each Learn just before its recipe's first craft, in skill order; a rank at every cap.
do
    local bomb, gyro, slugs = { name = "bomb" }, { name = "gyro" }, { name = "slugs" }
    local function S(r, from, to) return { recipe = r, from = from, to = to } end
    local function Kinds(order)
        local t = {}
        for _, o in ipairs(order) do
            t[#t + 1] = o.kind == "rank" and "rank" .. o.rank.at
                or o.kind == "learn" and "learn " .. o.input.name or o.step.recipe.name .. o.step.from
        end
        return table.concat(t, ",")
    end
    local r = { steps = { S(bomb, 150, 170), S(gyro, 170, 210), S(slugs, 210, 225) },
        learn = { gyro, slugs }, ranks = { { at = 150 } } }
    local got = Kinds(CP.RouteOrder(r))
    assert(got == "rank150,bomb150,learn gyro,gyro170,learn slugs,slugs210", got)
    -- Two caps: the second rank right before the first step at 225.
    r.steps[#r.steps + 1] = S(slugs, 225, 260)
    r.ranks[2] = { at = 225 }
    got = Kinds(CP.RouteOrder(r))
    assert(got == "rank150,bomb150,learn gyro,gyro170,learn slugs,slugs210,rank225,slugs225", got)
    -- A recipe used again later is learned once; below the cap no rank, steps in order.
    r = { steps = { S(bomb, 100, 120), S(gyro, 120, 130), S(bomb, 130, 140) }, learn = { gyro }, ranks = {} }
    got = Kinds(CP.RouteOrder(r))
    assert(got == "bomb100,learn gyro,gyro120,bomb130", got)
    assert(CP.RANKS[225].name == "Expert" and CP.RANKS[300].name == "Artisan")
end
assert(#CP.RankCaps(150, 250) == 2 and CP.RankCaps(150, 250)[2] == 225 and #CP.RankCaps(150, 150) == 0)
assert(#CP.RankCaps(0, 300) == 0, "no cap read yet: no ranks")
local function RankRows()
    local t = {}
    for _, row in ipairs(Rows()) do if row.entry.kind == "rank" then t[#t + 1] = row end end
    return t
end
-- Below the cap with the target under it: no rank row (skill 255 of 300, target 300).
assert(#RankRows() == 0)
-- At the cap (225 of 225), target 300: a row to train the next rank first, then
-- the route carries on to 300 with recipes, crafts and their cost.
local bs = profs.Blacksmithing
bs.skill, bs.max = 225, 225
Redraw()
local rank = RankRows()[1]
assert(#RankRows() == 1 and rank.name.text == "Train Artisan Blacksmithing", rank and rank.name.text)
-- No trainer showed a rank fee yet: Classic's Artisan fee, marked about.
assert(rank.cols[2].text == "trainer" and rank.cols[3].text == "at 225" and rank.cols[4].text == CP.Paid(50000, true))
assert(Rows()[1] == rank, "at the cap the rank comes first")
assert(not NoteTexts()["Your rank ends at this skill: train the next rank to go on"])
steps = Steps()
local first
for i, row in ipairs(Rows()) do if row.entry.kind == "step" then first = first or i end end
assert(Rows()[first - 1] == rank and steps[1].cols[2].text == "225-" .. steps[1].entry.step.to)
assert(steps[#steps].entry.step.to == 300 and tonumber((steps[1].cols[3].text:gsub("^about ", ""))))
rank.scripts.OnEnter(rank)
assert(TipHas("Trainer fee: " .. CP.Paid(50000, true)))
-- Next step: train the rank, not craft past the cap.
GetMoney = function() return 1e6 end
local trained
BuyTrainerService = function(i) trained = i end
mock.fire("TRAINER_CLOSED") -- away from the trainer: where to go
list.next.scripts.OnEnter(list.next)
assert(list.next.action.text == "Train the next Blacksmithing rank at your trainer", list.next.action.text)
assert(list.next.action.hint == "Go to your Blacksmithing trainer first", list.next.action.hint)
assert(list.say.text == "Train the next Blacksmithing rank at your trainer" and list.hint.text == list.next.action.hint)
assert(list.next.text == "Train" and RankRows()[1].next.shown, "the rank's row is lit")
-- A target saved at the old cap (the box saved it on any focus loss) counts as unset: on to the next cap.
db.char.craftProfit.targets.Blacksmithing = 225
Redraw()
steps = Steps()
assert(#RankRows() == 1 and steps[#steps].entry.step.to == 300, steps[#steps].entry.step.to)
-- Another profession's rank at this cap guesses the fee, marked about, and counted.
local total = list.choices[1].text.text
db.global.craftProfit.ranks = { Engineering = { [200] = 40000 } }
Redraw()
assert(list.choices[1].text.text ~= total)
rank = RankRows()[1]
assert(rank.cols[4].text == CP.Paid(40000, true) and rank.cols[4].textColor[2] == 0.5, rank.cols[4].text)
rank.scripts.OnEnter(rank)
assert(TipHas("Trainer fee: " .. CP.Paid(40000, true)))
-- At the trainer the rank isn't available yet: the note says why.
GetNumTrainerServices = function() return 1 end
GetTrainerServiceInfo = function() return "Blacksmithing", "unavailable" end
GetTrainerServiceSkillReq = function() return "Blacksmithing", 200, false end
GetTrainerServiceLevelReq = function() return 35 end
GetTrainerServiceCost = function() return 50000 end
mock.fire("TRAINER_SHOW")
mock.wait(1)
list.next.scripts.OnEnter(list.next)
assert(list.next.action.note == "The next Blacksmithing rank needs level 35", list.next.action.note)
-- A trainer shows the rank (named as the profession): its fee is counted, and the button trains it.
GetTrainerServiceInfo = function() return "Blacksmithing", "available" end
GetTrainerServiceSkillReq = function() return "Blacksmithing", 200, true end
GetTrainerServiceCost = function() return 50000 end
mock.fire("TRAINER_SHOW")
mock.wait(1)
assert(db.global.craftProfit.ranks.Blacksmithing[200] == 50000 and not db.global.craftProfit.learn.Blacksmithing)
rank = RankRows()[1]
assert(rank.cols[4].text == CP.Paid(50000) and rank.cols[4].textColor[2] == 1, "the profession's own fee: exact")
list.next.scripts.OnEnter(list.next)
assert(list.next.action.text == "Train the next Blacksmithing rank for " .. CP.Gold(50000), list.next.action.text)
assert(list.say.text == list.next.action.text and list.hint.text == "" and list.next.text == "Train" and rank.next.shown)
list.next.scripts.OnClick(list.next)
assert(trained == 1)
-- Two ranks below the target: a row at each cap.
bs.skill, bs.max, db.char.craftProfit.targets.Blacksmithing = 150, 150, 300
Redraw()
assert(#RankRows() == 2 and RankRows()[2].cols[3].text == "at 225")
assert(RankRows()[1].name.text == "Train Expert Blacksmithing" and RankRows()[2].name.text == "Train Artisan Blacksmithing")
-- Rows in the order they're done: rank 1 first, rank 2 before any step past 225,
-- each Learn row right before its recipe's first step.
assert(Rows()[1] == RankRows()[1])
local at, firstUse = 0, {}
for _, row in ipairs(Rows()) do
    local e = row.entry
    if e.kind == "rank" then
        assert(e.rank.at >= at); at = e.rank.at
    elseif e.kind == "step" then
        assert(e.step.from >= at and e.step.from < at + CP.RANK_STEP, "a step past a rank not yet trained")
        firstUse[e.step.recipe] = firstUse[e.step.recipe] or row
    end
end
for i, row in ipairs(Rows()) do
    if row.entry.kind == "learn" then assert(firstUse[row.entry.input] == Rows()[i + 1], row.name.text) end
end

print("PASS: level route skill-up odds, cheapest route, shopping list, module route view, trainer estimates, ranks past the cap")

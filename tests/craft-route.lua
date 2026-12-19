-- Run from the addon root: lua tests/craft-route.lua
-- Craft Profit's level route (Modules/CraftProfit.lua): skill-up odds from the
-- colours, yellow levels judged from colours seen, the cheapest route with
-- recipes to learn counted in its cost, the shopping list, and products valued
-- at what a vendor pays unless auction sales are counted. Then the module in a
-- fake Forever client: the profit list leaves unlearned recipes out, and the
-- route view prices a recipe item from its auction price with its age.
local mock = dofile("tests/mock.lua")
ScarletUI = {}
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
for s = 250, 269 do slow = slow + 100 / ((300 - s) / 200) end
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
local buys, crafts, spend = CP.Shopping({ { recipe = helm, crafts = 5 } }, function(id) return prices[id] end, via,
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

-- A note's tooltip ranks what holds recipes back, most first, ties by key, capped.
local top, more = CP.Ranked({ [7] = 3, [5] = 1, [9] = 2, [6] = 1 }, 3)
assert(#top == 3 and top[1].key == 7 and top[1].n == 3 and top[2].key == 9 and top[3].key == 5 and more == 1)
top, more = CP.Ranked({ a = 1 }, 15)
assert(#top == 1 and more == 0)

-- The module in a fake Forever client -------------------------------------
UISpecialFrames, SlashCmdList = {}, {}
Enum = {}
EventUtil = { ContinueOnAddOnLoaded = function() end }
SecondsToTime = function(s) return s .. " sec" end
GameTooltip_Hide = function() end
GameTooltip = mock.Frame("GameTooltip")
time = os.time
mock.templates.WowStyle1DropdownTemplate = function(f)
    f.SetupMenu = function() end
    f.GenerateMenu = function() end
end

-- 100 Copper Bar (50c), 201 Copper Mace and 202 Iron Mace (a vendor pays 10c, the AH 1g),
-- 900 Plans: Iron Mace (AH 50s, 13 hours old).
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

local db = { global = { craftProfit = { enabled = true, showAll = true } }, char = { craftProfit = { professions = {} } },
    factionrealm = {} }
ScarletUI = {
    Timed = function(_, _, fn) return fn end,
    db = db,
    GetWoWVersion = function() return "FOREVER" end,
    HasPriceSource = function() return true end,
    BuyPrice = function(_, id) return AH[id] end,
    VendorPrice = function() end,
    AuctionPrice = function(_, id) return AH[id], 0, id == 900 and 13 * 3600 or nil end,
    PriceItemID = function(_, name) for id, n in pairs(NAMES) do if n == name then return id end end end,
    IndexPriceItemNames = function() end,
}
dofile("Modules/CraftProfit.lua")
CP = ScarletUI.CraftProfit
ScarletUI:SetupCraftProfit()
ScarletUICraftProfit:Show()
mock.fire("TRADE_SKILL_SHOW")
mock.wait(1)

local list = mock.frames[1] -- the window is frames[1]
for _, f in ipairs(mock.frames) do
    if f.kind == "Frame" and f.parent == ScarletUICraftProfit and f.rows then list = f end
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
assert(not list.footer.shown and not list.target.shown and list.showAll.shown)

-- Switch to the level route, target 270.
db.char.craftProfit.targets = { Blacksmithing = 270 }
list.mode.scripts.OnClick(list.mode)
assert(db.global.craftProfit.route and list.footer.shown and list.target.shown and not list.showAll.shown)
assert(list.headers[1].text == "Step" and list.headers[5].text == "Cost")
for _, header in ipairs(list.headers) do -- no sorting in the route
    assert(not header.arrow.shown and not header.button.shown)
end
rows = Rows()
-- Copper Mace is green (yellow judged 120..210, so 165): 3 to 4 crafts per point at 190c each.
-- Iron Mace is orange (learned at 250, yellow judged 275): 15 crafts at 90c, plus 50s to learn.
assert(rows[1].entry.kind == "learn" and rows[1].name.text == "Learn Iron Mace", rows[1].name.text)
assert(rows[1].cols[2].text == "AH 13h" and rows[1].cols[2].textColor[1] == 1 and rows[1].cols[2].textColor[2] == 0.5,
    "an old AH recipe price shows its age in hours, flagged")
assert(rows[1].cols[3].text == "at 250" and rows[1].cols[4].text == CP.Money(5000))
assert(rows[2].entry.kind == "step" and rows[2].name.text == "Iron Mace" and rows[2].cols[2].text == "255-270")
assert(rows[2].cols[3].text == "~15")
-- No auction sale assumed: each mace counts at the 10c a vendor pays, not 95s.
assert(rows[2].cols[4].text == CP.Money(15 * (100 - 10)), rows[2].cols[4].text)
assert(rows[3].entry.kind == "heading")
-- 30 bars needed, 3 held: buy 27.
assert(rows[4].entry.kind == "buy" and rows[4].cols[2].text == "have 3" and rows[4].cols[3].text == "buy 27")
assert(rows[4].cols[4].text == CP.Money(1350))
assert(list.total.text:find(CP.Money(1500 - 150 + 5000), 1, true), list.total.text)
assert(list.total.text:find(CP.Money(1350 + 5000), 1, true), "spend now = shopping + recipe")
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
assert(#notes == 1 and notes[1].name.text == "Craft counts (~) are estimates" and rows[#rows] == notes[1])

-- Counting auction sales makes Copper Mace pay for itself, so learning Iron Mace no longer saves anything.
db.global.craftProfit.routeAuction = true
list.mode.scripts.OnClick(list.mode); list.mode.scripts.OnClick(list.mode) -- refresh via two toggles
rows = Rows()
assert(rows[1].entry.kind == "step" and rows[1].name.text == "Copper Mace" and rows[1].entry.step.cost < 0)
db.global.craftProfit.routeAuction = nil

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
assert(rows[1].cols[2].text == "trainer" and rows[1].cols[4].text == CP.Money(2000))

-- Right-click leaves Iron Mace out; the route falls back to Copper Mace; a row brings it back.
rows[1].scripts.OnClick(rows[1], "RightButton")
rows = Rows()
assert(rows[1].entry.kind == "step" and rows[1].name.text == "Copper Mace")
local reset
for _, row in ipairs(rows) do reset = row.entry.kind == "reset" and row or reset end
assert(reset)
reset.scripts.OnClick(reset, "LeftButton")
assert(Rows()[1].name.text == "Learn Iron Mace")
-- Left-click opens a learned recipe only.
Rows()[1].scripts.OnClick(Rows()[1], "LeftButton")
assert(C_TradeSkillUI.opened == nil)

-- Back to profits: the list is as it was.
list.mode.scripts.OnClick(list.mode)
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

-- 300 Lava Core and 301 Fiery Core have no price; 302 Bound Core binds on pickup;
-- 303 Ghost Ore and 401 Ore 1 haven't loaded; 402..420 Ore 2..20 have no price.
NAMES[300], NAMES[301], NAMES[302] = "Lava Core", "Fiery Core", "Bound Core"
for i = 2, 20 do NAMES[400 + i] = "Ore " .. i end
NAMES[901] = "Plans: Far Helm"
C_TooltipInfo.GetItemByID = function(id)
    if id == 901 then return { lines = { { leftText = "Requires Blacksmithing (280)" } } } end
    return id == 900 and { lines = { { leftText = "Plans: Iron Mace" }, { leftText = "Requires Blacksmithing (250)" } } }
end
local EXTRA = {
    [3] = { "Lava Helm", { 300 } }, [4] = { "Lava Boots", { 300 } }, [5] = { "Lava Belt", { 300, 301 } },
    [6] = { "Fire Belt", { 301 } },
    [7] = { "Bound Helm", { 302 } },                    -- binds on pickup, none held: not counted
    [8] = { "Ghost Helm", { 303 } },
    [9] = { "Old Helm", { 300 }, grey = 250 },          -- grey at 250, below skill: not counted
    [30] = { "Mystery Helm", { 100 }, learned = false }, -- no learn price or level
    [31] = { "Far Helm", { 300 }, learned = false },     -- learned at 280, past the target: not counted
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
    for _, item in ipairs(r[2]) do slots[#slots + 1] = { reagents = { { itemID = item } }, quantityRequired = 1 } end
    return { outputItemID = 500 + id, reagentSlotSchematics = slots }
end
list.mode.scripts.OnClick(list.mode) -- back to the route
mock.fire("TRADE_SKILL_LIST_UPDATE")
mock.wait(1)

notes = Notes()
local texts = {}
for _, row in ipairs(notes) do texts[#texts + 1] = row.name.text end
assert(texts[1] == "1 unlearned recipe has no known price or learn level", texts[1])
assert(texts[2] == "Visit your trainer (Unavailable ticked) and recipe vendors")
-- Lava Helm, Lava Boots, Lava Belt, Fire Belt, Ghost Helm and the 20 Ore Helms.
assert(texts[3] == "25 recipes left out: a material has no price", texts[3])
assert(texts[4] == "Craft counts (~) are estimates" and #texts == 4)

-- The tooltip names the materials, most first, 15 at most; one not loaded yet shows no raw id.
local leftOut = notes[3]
leftOut.scripts.OnEnter(leftOut)
assert(tip[1] == texts[3] and tip[3] == "Lava Core: 3 recipes" and tip[4] == "Fiery Core: 2 recipes", tip[3])
local lines = 0
for _, line in ipairs(tip) do
    if line:find(": 1 recipe$") then lines = lines + 1 end
    assert(not line:find("item %d"), line)
end
assert(lines == 13 and TipHas("+8 more"), lines) -- 23 materials: 2 above, 13 of the singles, 8 cut
assert(TipHas("Loading...: 1 recipe"))
-- The name arrives: the open tooltip redraws with it.
NAMES[401] = "Ore 1"
mock.fire("GET_ITEM_INFO_RECEIVED", 401, true)
mock.wait(1)
assert(TipHas("Ore 1: 1 recipe"))
-- The server doesn't know Ghost Ore: Ghost Helm can't matter and leaves the count.
mock.fire("GET_ITEM_INFO_RECEIVED", 303, false)
mock.wait(1)
assert(Notes()[3].name.text == "24 recipes left out: a material has no price" and TipHas("+7 more"))
leftOut.scripts.OnLeave(leftOut)

-- The unlearned note's tooltip names the recipe and the hint.
notes = Notes()
notes[1].scripts.OnEnter(notes[1])
assert(TipHas("Mystery Helm"))
notes[1].scripts.OnLeave(notes[1])

-- Every kind of note fits one row: a capped profession with no unlearned recipes, a recipe
-- not read, grey levels off and trainer recipes the game doesn't list; then one stuck at 100.
local profs = db.char.craftProfit.professions
profs.Mining = { skill = 300, max = 300, time = os.time(), greyOff = 1200,
    recipes = { { id = 99, name = "Smelt Ghost", reagents = {}, yield = 1 } } }
profs.Herbalism = { skill = 100, max = 150, time = os.time(), recipes = {} }
db.global.craftProfit.learn["Ghost Pick"] = { prof = "Mining", cost = 1, skill = 1, time = 0 }
local seen = {}
for _, name in ipairs({ "Blacksmithing", "Mining", "Herbalism" }) do
    db.char.craftProfit.selected = name
    list.mode.scripts.OnClick(list.mode); list.mode.scripts.OnClick(list.mode)
    for _, row in ipairs(Notes()) do
        seen[#seen + 1] = row.name.text
        assert(#row.name.text <= 60 and not row.name.text:find("\n"), row.name.text)
    end
end
assert(#seen == 4 + 6 + 3, #seen)

-- A rescan reads each recipe's schematic once a session: the next list update
-- gives the same recipes in the same order without asking for it again.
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

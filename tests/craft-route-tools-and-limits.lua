-- Run from the addon root: python tools/run-tests.py craft-route-tools-and-limits
-- Craft Profit's Level route (Modules/CraftProfit.lua) over the route audit's own recipes, prices
-- and trainers (tests/fixtures/craft-audit.lua), from 1 to 300: mining where nothing smelts,
-- the tools and stations it needs, what a craft's time costs (CRAFT_COST), what Fast pays for
-- a craft it saves (FAST_CAP), when a trainer's recipe joins before a visit, and what earlier
-- steps made for later ones.
local mock = dofile("tests/mock.lua")
local RECIPES, ITEMS = dofile("tests/fixtures/craft-audit.lua")
local PROFESSIONS = { [129] = "First Aid", [185] = "Cooking", [186] = "Mining", [197] = "Tailoring", [333] = "Enchanting" }
local idByName = {}
for id, item in pairs(ITEMS) do idByName[item[1]] = id end

local CP, list, db, book, HELD, BANK, SKILL
-- o: line (the skill line), skill, visit (a trainer listed all it teaches), known (extra spell
-- IDs), needs (id -> GetRecipeRequirements' answer; false: the client lacks it), held and bank
-- (item = count), price (item = copper, false for none), module (fields of CraftProfit to
-- set), fast (that route is picked), craftable.
local function Load(o)
    mock.reset()
    Enum = {}
    book = mock.professionsBook()
    HELD, BANK, SKILL = o.held or {}, o.bank or {}, o.skill or 1
    SecondsToTime = function(s) return s .. " sec" end
    GameTooltip_Hide = function() end
    GameTooltip = mock.Frame("GameTooltip")
    GameTooltip.SetOwner = function(self) self.lines = {} end
    GameTooltip.AddLine = function(self, text) self.lines[#self.lines + 1] = text end
    GameTooltip.AddDoubleLine = function(self, a, b) self.lines[#self.lines + 1] = a .. ": " .. b end
    time = os.time
    mock.templates.WowStyle1DropdownTemplate = function(f)
        f.SetupMenu = function() end
        f.GenerateMenu = function() end
    end
    IsPlayerSpell = function() return false end
    local prof = PROFESSIONS[o.line]
    local function Price(id)
        if o.price and o.price[id] ~= nil then return o.price[id] or nil end
        return ITEMS[id] and ITEMS[id][3] > 0 and ITEMS[id][3] or nil
    end
    local function Sold(id) return ITEMS[id] and ITEMS[id][4] and Price(id) or nil end
    C_Item = {
        GetItemInfo = function(id)
            local item = ITEMS[id]
            if not item then return nil end
            return item[1], nil, 1, nil, nil, nil, nil, nil, nil, nil, item[2], nil, nil, 0
        end,
        GetItemInfoInstant = function(id) return id, nil, nil, nil, 134400 end,
        -- The client takes a name too.
        GetItemCount = function(id, bank)
            id = idByName[id] or id
            return (HELD[id] or 0) + (bank and BANK[id] or 0)
        end,
    }
    C_TooltipInfo = { GetItemByID = function(id)
        return { lines = { { leftText = ("Requires %s (%d)"):format(prof, ITEMS[id][5]) } } }
    end }
    local byID, learned = {}, {}
    for _, r in ipairs(RECIPES[o.line]) do
        byID[r[1]] = r
        learned[r[1]] = r[5] == true or r[5][2] and r[5][1] <= SKILL or nil
    end
    for _, id in ipairs(o.known or {}) do learned[id] = true end
    C_TradeSkillUI = {
        GetBaseProfessionInfo = function()
            return { professionID = o.line, professionName = prof, skillLevel = SKILL, maxSkillLevel = o.max or math.max(75, SKILL) }
        end,
        GetChildProfessionInfo = function() end,
        GetAllRecipeIDs = function()
            local ids = {}
            for id in pairs(byID) do ids[#ids + 1] = id end
            table.sort(ids)
            return ids
        end,
        GetRecipeInfo = function(id)
            return { name = byID[id][2], learned = learned[id] == true, relativeDifficulty = learned[id] and 1 or nil,
                maxTrivialLevel = 0, numSkillUps = 1 }
        end,
        GetRecipeSchematic = function(id)
            local r, slots = byID[id], {}
            for i = 8, #r, 2 do slots[#slots + 1] = { reagents = { { itemID = r[i] } }, quantityRequired = r[i + 1] } end
            return { outputItemID = r[3] > 0 and r[3] or nil, quantityMin = r[4], quantityMax = r[4], reagentSlotSchematics = slots }
        end,
        GetCraftableCount = function() return o.craftable or 0 end,
        CraftRecipe = function() end,
        OpenRecipe = function() end,
    }
    if o.needs ~= false then
        -- As documented for Forever: type 0 a station, 1 a tool, met while one is on the player.
        C_TradeSkillUI.GetRecipeRequirements = o.needs or function(id)
            local r, needs = byID[id], {}
            if r[6] then needs[1] = { name = r[6], type = 0, met = false } end
            for _, name in ipairs(r[7]) do needs[#needs + 1] = { name = name, type = 1, met = (HELD[idByName[name]] or 0) > 0 } end
            return needs
        end
    end
    GetMoney = function() return 1e9 end
    db = { global = { craftProfit = { enabled = true, route = true } },
        char = { craftProfit = { professions = {}, targets = { [prof] = o.target or 300 }, routeFast = o.fast } }, factionrealm = {} }
    ScarletUI = {
        Timed = function(_, _, fn) return fn end,
        db = db,
        GetWoWVersion = function() return "FOREVER" end,
        HasPriceSource = function() return true end,
        CanMakeShoppingList = function() return false end,
        BuyPrice = function(_, id) return Price(id) end,
        VendorPrice = function(_, id) return Sold(id) end,
        AuctionPrice = function(_, id) if Price(id) and not Sold(id) then return Price(id), 0 end end,
        PriceItemID = function(_, name) return idByName[name] end,
        IndexPriceItemNames = function() end,
        Print = function() end,
    }
    mock.helpers()
    dofile("Modules/CraftProfit.lua")
    dofile("Modules/CraftProfitThresholds.lua")
    dofile("Modules/CraftProfitRecipes.lua")
    CP = ScarletUI.CraftProfit
    CP.BUDGET = math.huge
    for k, v in pairs(o.module or {}) do CP[k] = v end
    ScarletUI:SetupCraftProfit()
    if o.visit then
        local services = {}
        for _, r in ipairs(RECIPES[o.line]) do
            if r[5] ~= true and r[5][2] then services[#services + 1] = { r[2], r[5][1], r[5][2], learned[r[1]] } end
        end
        IsTradeskillTrainer = function() return true end
        GetNumTrainerServices = function() return #services end
        GetTrainerServiceInfo = function(i) return services[i][1], services[i][4] and "used" or "unavailable" end
        GetTrainerServiceSkillReq = function(i) return prof, services[i][2], false end
        GetTrainerServiceCost = function(i) return services[i][3] end
        mock.fire("TRAINER_SHOW")
        mock.wait(1)
        mock.fire("TRAINER_CLOSED")
        mock.wait(1)
    end
    book.Open()
    mock.fire("TRADE_SKILL_SHOW")
    book.Open()
    mock.wait(1)
    list = book.List()
    assert(#mock.errors == 0, mock.errors[1])
end

local function Rows()
    local rows = {}
    for _, row in ipairs(list.rows) do if row:IsShown() and row.entry then rows[#rows + 1] = row end end
    return rows
end
local function Row(text)
    for i, row in ipairs(Rows()) do if row.name.text == text then return row, i end end
end
local function RowsOf(kind)
    local rows = {}
    for _, row in ipairs(Rows()) do if row.entry.kind == kind then rows[#rows + 1] = row end end
    return rows
end
local function Names(kind)
    local names = {}
    for i, row in ipairs(RowsOf(kind)) do names[i] = row.name.text end
    return table.concat(names, ", ")
end
local function Tip(row)
    row.scripts.OnEnter(row)
    return table.concat(GameTooltip.lines, " / ")
end
local function Buy(name)
    for _, buy in ipairs(list.route.buys) do if ITEMS[buy.id][1] == name then return buy end end
end
local function Sums(route) return route.materials - route.sales + route.recipesCost end

-- 1. Mining -------------------------------------------------------------------
-- Nothing smeltable gives points from 140 to 155: the route says to mine ore, then goes on.
Load({ line = 186, visit = true })
for _, route in ipairs({ list.route.cheapRoute, list.route.fastRoute }) do
    assert(not route.stuckAt and route.steps[#route.steps].to == 300, "Mining reaches the target")
    local at = route.steps[1].from
    for _, step in ipairs(route.steps) do
        assert(step.from == at, "no gap between the steps")
        at = step.to
        assert(not step.recipe.mine or step.crafts == 0 and step.cost == 0, "mining costs nothing")
    end
end
local mine, at = Row("Mine ore to 155")
assert(mine and mine.cols[2].text == "150-155" and mine.cols[3].text == "mining", Names("mine"))
assert(Row("Mine ore to 150"), "split at the rank's cap") -- 140 to 150
local gold, goldAt = Row("Learn Smelt Gold")
assert(gold and goldAt == at + 1 and Rows()[at + 2].name.text == "Smelt Gold", "goes on with Smelt Gold")
assert(Tip(mine):find("Nothing the route can smelt gives a skill-up from 150 to 155, but mining ore does", 1, true), Tip(mine))
assert(not Names("note"):find("Stops at", 1, true), Names("note"))
-- Before a visit too, from skills it had no step for, and with nothing left to smelt.
Load({ line = 186 })
assert(not list.route.stuckAt and list.route.steps[#list.route.steps].to == 300)
for _, visit in ipairs({ true, false }) do
    Load({ line = 186, skill = 150, max = 225, visit = visit })
    local first = Rows()[1]
    assert(first.name.text == (visit and "Mine ore to 155" or "Mine ore to about 170"), first.name.text)
    assert(list.say.text == "Mine ore until your skill is " .. (visit and 155 or 170), list.say.text)
    assert(list.hint.text == "Nothing you can smelt gives a skill-up until then", list.hint.text)
    assert(not list.next.action.run)
end
Load({ line = 186, skill = 225, max = 300, visit = true })
assert(Names("step") == "" and Names("mine") == "Mine ore to 300", Names("mine"))
-- A smelt without a price, or left out, is still named.
Load({ line = 186, skill = 125, max = 150, visit = true, price = { [idByName["Iron Ore"]] = false, [idByName["Silver Ore"]] = false } })
assert(Row("Mining ore from 125: Smelt Iron needs a price"), Names("note"))
-- Other professions still say where they stop.
Load({ line = 129, skill = 100, known = {}, price = { [2592] = false, [2453] = false, [4306] = false } })
assert(#RowsOf("mine") == 0)

-- 2. Tools and stations ---------------------------------------------------------
local SILVER, GOLDEN, TRUESILVER = idByName["Runed Silver Rod"], idByName["Runed Golden Rod"], idByName["Runed Truesilver Rod"]
for _, visit in ipairs({ true, false }) do
    for _, fast in ipairs({ false, true }) do
        Load({ line = 333, visit = visit, fast = fast })
        local rods = Names("tool")
        assert(rods:find("Make Runed Silver Rod, Make Runed Golden Rod, Make Runed Truesilver Rod", 1, true), rods)
        local crafted = list.route.steps[1].recipe.recipe.name == "Runed Copper Rod"
        assert(crafted == not rods:find("Runed Copper Rod", 1, true), "made by the first step, else listed: " .. rods)
        for _, row in ipairs(RowsOf("tool")) do
            local tool = row.entry.tool
            local _, i = Row(row.name.text)
            -- Learned first, then made, then the step that needs it (after its own Learn row).
            assert(tool.input.learned or Rows()[i - 1].name.text == "Learn " .. tool.name, row.name.text)
            local after = Rows()[i + 1].entry.kind == "learn" and Rows()[i + 2] or Rows()[i + 1]
            assert(after.entry.step == tool.step, after.name.text)
            local cost, needs = 0, false
            for _, reagent in ipairs(tool.input.reagents) do cost = cost + ITEMS[reagent.id][3] * reagent.count end
            for _, need in ipairs(C_TradeSkillUI.GetRecipeRequirements(after.entry.recipe.id)) do needs = needs or need.name == tool.name end
            assert(needs, after.name.text .. " needs " .. tool.name)
            assert(math.abs(tool.cost - cost) < 1 and row.cols[4].text == CP.Paid(tool.cost), row.cols[4].text)
            assert(tool.input.learned or tool.input.learnAt <= tool.step.from, "it can be learned by then")
        end
        -- Its materials are on the shopping list once a trainer has shown its recipe.
        if visit then
            assert(Buy("Silver Rod").buy == 1 and Buy("Iridescent Pearl").buy >= 1)
        else
            assert(not Buy("Silver Rod") and not Buy("Iridescent Pearl"))
        end
        assert(math.abs(list.route.total - Sums(list.route)) < 1e-3)
    end
end
Load({ line = 333, visit = true })
local rod = Row("Make Runed Silver Rod")
assert(Tip(rod):find("needs this tool, and you have none in your bags or bank", 1, true), Tip(rod))
assert(Tip(rod):find("1 Silver Rod", 1, true), Tip(rod))
-- One held, in the bags or the bank, isn't listed; a better one stands in for it.
Load({ line = 333, visit = true, held = { [SILVER] = 1 } })
assert(not Names("tool"):find("Silver Rod, ", 1, true) and Row("Make Runed Golden Rod"), Names("tool"))
Load({ line = 333, visit = true, bank = { [SILVER] = 1, [GOLDEN] = 1 } })
assert(Names("tool") == "Make Runed Truesilver Rod", Names("tool"))
Load({ line = 333, visit = true, bank = { [TRUESILVER] = 1 } })
assert(Names("tool") == "", Names("tool"))
-- It joins the bags while the route is on screen: its row goes.
Load({ line = 333, visit = true })
BANK = { [SILVER] = 1, [GOLDEN] = 1, [TRUESILVER] = 1 }
mock.fire("BAG_UPDATE_DELAYED")
mock.wait(2)
assert(Names("tool") == "", Names("tool"))
-- The bar: make it first, then the step; one in the bank is fetched.
local materials = {}
for _, r in ipairs(RECIPES[333]) do
    if r[2] == "Runed Silver Rod" then for i = 8, #r, 2 do materials[r[i]] = r[i + 1] end end
end
local SILVER_RECIPE = 7795
local function FromHere(o)
    o.line, o.skill, o.max, o.visit, o.target = 333, 175, 225, true, 200
    o.needs = o.needs or function(id) return id ~= SILVER_RECIPE and { { name = "Runed Silver Rod", type = 1, met = false } } or {} end
    Load(o)
    return list.route.steps[1].recipe.recipe.name
end
FromHere({})
assert(Rows()[1].name.text == "Make Runed Silver Rod" and list.say.text:find("^Buy 1 "), list.say.text)
FromHere({ held = materials, craftable = 9 })
assert(list.say.text == "Craft 1 Runed Silver Rod" and list.next.action.run, list.say.text .. tostring(list.hint.text) .. tostring(list.next.enabled))
local name = FromHere({ bank = { [SILVER] = 1 }, craftable = 9 })
assert(not Row("Make Runed Silver Rod") and list.say.text == "Take Runed Silver Rod out of your bank" and not list.next.action.run, list.say.text)
assert(list.hint.text:find(name .. " needs Runed Silver Rod in your bags", 1, true), list.hint.text)
-- A better one stands in for it, so that is the one to fetch.
FromHere({ bank = { [GOLDEN] = 1 }, craftable = 9 })
assert(list.say.text == "Take Runed Golden Rod out of your bank", list.say.text)
-- One bought and still in the mailbox isn't listed: the bar says to collect it.
for _, rod in ipairs({ SILVER, GOLDEN }) do
    local first = FromHere({ craftable = 9 })
    db.char.craftProfit.bought = { [rod] = { n = 1, held = 0, time = time() } }
    mock.fire("BAG_UPDATE_DELAYED")
    mock.wait(2)
    assert(Names("tool") == "", Names("tool"))
    assert(list.say.text == "Collect your auction house purchases from the mailbox" and not list.next.action.run, list.say.text)
    assert(list.hint.text:find(first .. " needs " .. ITEMS[rod][1] .. " in your bags", 1, true), list.hint.text)
    HELD, db.char.craftProfit.bought = { [rod] = 1 }, {}
    mock.fire("BAG_UPDATE_DELAYED")
    mock.wait(2)
    assert(list.say.text:find("^Craft ") and list.next.action.run, "collected: " .. list.say.text)
end

-- A tool made here has needs of its own: they come before it, and two that need each other end.
local COPPER, COPPER_ROD = idByName["Runed Copper Rod"], idByName["Copper Rod"]
local function Nested(id)
    if id ~= SILVER_RECIPE then return { { name = "Runed Silver Rod", type = 1, met = false } } end
    return { { name = "Anvil", type = 0, met = false }, { name = "Runed Copper Rod", type = 1, met = (HELD[COPPER] or 0) > 0 } }
end
local first = FromHere({ needs = Nested })
local rows, order = Rows(), {}
for i = 1, 4 do order[i] = rows[i].name.text end
assert(table.concat(order, ", ") == "Work at: Anvil, Make Runed Copper Rod, Make Runed Silver Rod, " .. first, table.concat(order, ", "))
assert(#RowsOf("tool") == 2 and Buy("Copper Rod").buy == 1 and Buy("Silver Rod").buy == 1, "materials for both")
assert(rows[2].entry.tool.recipe.name == "Runed Silver Rod" and Tip(rows[2]):find("Runed Silver Rod needs this tool", 1, true), Tip(rows[2]))
local both = { [COPPER_ROD] = 1 }
for _, r in ipairs(RECIPES[333]) do
    if r[2] == "Runed Copper Rod" or r[1] == SILVER_RECIPE then for i = 8, #r, 2 do both[r[i]] = (both[r[i]] or 0) + r[i + 1] end end
end
FromHere({ needs = Nested, held = both, craftable = 9 })
assert(list.say.text == "Craft 1 Runed Copper Rod" and list.next.action.run, list.say.text)
both[COPPER] = 1
FromHere({ needs = Nested, held = both, craftable = 9 })
assert(Names("tool") == "Make Runed Silver Rod" and Rows()[1].name.text == "Work at: Anvil", Names("tool"))
assert(list.say.text == "Craft 1 Runed Silver Rod" and list.hint.text == "Work at: Anvil", list.say.text .. tostring(list.hint.text))
FromHere({ needs = Nested, held = both }) -- the game says none can be made
assert(not list.next.action.run and list.hint.text:find("You can't craft Runed Silver Rod right now. Work at: Anvil", 1, true), list.hint.text)

-- A tool whose recipe needs more skill than the step has, and that nobody sells: said plainly,
-- before what that tool needs itself.
local TRUE_RECIPE
for _, r in ipairs(RECIPES[333]) do if r[2] == "Runed Truesilver Rod" then TRUE_RECIPE = r end end
for _, nested in ipairs({ false, true }) do
    first = FromHere({ price = { [TRUESILVER] = false }, craftable = 9, needs = function(id)
        if id ~= TRUE_RECIPE[1] then return { { name = "Runed Truesilver Rod", type = 1, met = false } } end
        return nested and { { name = "Runed Golden Rod", type = 1, met = false } } or {}
    end })
    local late = "needs skill " .. TRUE_RECIPE[5][1]
    local row = Row(("Make Runed Truesilver Rod (skill %s)"):format(TRUE_RECIPE[5][1]))
    assert(TRUE_RECIPE[5][1] > 175 and row and row.entry.tool.late, Names("tool"))
    assert(Tip(row):find("Right-click " .. first .. " to plan without it", 1, true), Tip(row))
    assert(list.say.text == "Runed Truesilver Rod " .. late .. " first" and not list.next.action.run, list.say.text)
    assert(list.hint.text == "Right-click " .. first .. " to plan without it", list.hint.text)
end
local stepRow = Row(first)
stepRow.scripts.OnClick(stepRow, "RightButton")
mock.wait(1)
assert(not Row(first), "right-clicked away")

-- A material crafted first, whose own tool is in the bank or the mailbox.
local BOLT, KIT = idByName["Bolt of Runecloth"], idByName["Flint and Tinder"]
local function BoltNeeds(id)
    for _, r in ipairs(RECIPES[197]) do
        if r[1] == id and r[3] == BOLT then return { { name = "Flint and Tinder", type = 1, met = false } } end
    end
    return {}
end
Load({ line = 197, skill = 217, max = 300, visit = true, target = 227, needs = BoltNeeds, bank = { [KIT] = 1 } })
local step, craft = list.route.steps[1], list.route.crafts[1]
assert(craft and craft.recipe.output == BOLT and Names("tool") == "", "bolts are crafted first")
for _, from in ipairs({ step, craft }) do
    for _, reagent in ipairs(from.recipe.reagents) do
        if reagent.id ~= BOLT then HELD[reagent.id] = 1000 end
    end
end
C_TradeSkillUI.GetCraftableCount = function(id) return #BoltNeeds(id) > 0 and 5 or 0 end
for _, mailed in ipairs({ false, true }) do
    if mailed then BANK, db.char.craftProfit.bought = {}, { [KIT] = { n = 1, held = 0, time = time() } } end
    mock.fire("BAG_UPDATE_DELAYED")
    mock.wait(2)
    assert(list.route.crafts[1].recipe.output == BOLT and not list.next.action.run, list.say.text)
    assert(list.say.text == (mailed and "Collect your auction house purchases from the mailbox" or "Take Flint and Tinder out of your bank"), list.say.text)
end
HELD[KIT] = 1
mock.fire("BAG_UPDATE_DELAYED")
mock.wait(2)
assert(list.say.text:find("^Craft 5 of %d+ Bolt of Runecloth$") and list.next.action.run, list.say.text)

-- One no recipe here makes is bought, or named without a price.
local TINDER = "Flint and Tinder"
local function Needs() return { { name = "Cooking Fire", type = 0, met = false }, { name = TINDER, type = 1, met = false } } end
Load({ line = 185, needs = Needs })
local tinder, i = Row("Buy " .. TINDER)
assert(tinder and tinder.cols[4].text == CP.Paid(263) and select(2, Row(list.route.steps[1].recipe.recipe.name)) > i, Names("tool"))
assert(#RowsOf("tool") == 1 and Buy(TINDER).buy == 1, "listed once, before the first step")
assert(list.say.text == "Buy " .. TINDER .. " at the auction house", list.say.text)
Load({ line = 185, needs = Needs, price = { [idByName[TINDER]] = false } })
tinder = Row("Get " .. TINDER)
assert(tinder and tinder.cols[4].text == "price unknown" and Tip(tinder):find("Nothing seen so far sells it", 1, true))
assert(list.say.text == "Get " .. TINDER, list.say.text)
Load({ line = 185, needs = Needs, bank = { [idByName[TINDER]] = 1 } })
assert(#RowsOf("tool") == 0, "one in the bank")
-- A station is named before its first step, and in each step's tooltip.
local station = RowsOf("station")
assert(#station == 1 and station[1].name.text == "Work at: Cooking Fire" and Rows()[1] == station[1])
assert(Tip(RowsOf("step")[1]):find("Needs: Cooking Fire, Flint and Tinder", 1, true), Tip(RowsOf("step")[1]))
local all = {}
for i, r in ipairs(RECIPES[185]) do all[i] = r[1] end
Load({ line = 185, needs = Needs, craftable = 5, held = { [idByName[TINDER]] = 1 }, known = all })
assert(list.next.text == "Craft" and list.hint.text:find("^Work at: Cooking Fire%. For the other %d+: buy "), list.hint.text)
-- The game says it's met, whatever the bags hold (a Gnomish Army Knife).
Load({ line = 185, needs = function() return { { name = TINDER, type = 1, met = true } } end })
assert(#RowsOf("tool") == 0)
-- A client without the call, or that answers nothing or a secret: the route as it was.
local secret = {}
for _, needs in ipairs({ false, function() end, function() return {} end, function() return { {} } end,
    function() return { { name = secret, type = secret, met = secret } } end, function() return secret end }) do
    issecretvalue = nil
    Load({ line = 185, needs = needs })
    issecretvalue = function(v) return v == secret end
    list.tabs[2].scripts.OnClick(list.tabs[2])
    list.tabs[1].scripts.OnClick(list.tabs[1])
    mock.wait(1)
    assert(#mock.errors == 0, mock.errors[1])
    assert(#RowsOf("tool") == 0 and #RowsOf("station") == 0 and not list.route.stuckAt)
    Tip(RowsOf("step")[1])
end

-- 3. A craft's time ------------------------------------------------------------
-- The audit, 50c a craft: First Aid from 593 to 413 crafts for 0.2g, Cooking from 515 to 357 for 0.3g.
for line, want in pairs({ [129] = { 593, 413 }, [185] = { 515, 357 } }) do
    Load({ line = line, visit = true, module = { CRAFT_COST = 0 } })
    local before = list.route.cheapRoute
    Load({ line = line, visit = true })
    local now = list.route.cheapRoute
    local what = ("%s: %d crafts, was %d"):format(PROFESSIONS[line], now.skillCrafts, before.skillCrafts)
    assert(CP.CRAFT_COST == 50 and not now.stuckAt)
    assert(math.abs(before.skillCrafts - want[1]) <= want[1] * 0.05, what)
    assert(math.abs(now.skillCrafts - want[2]) <= want[2] * 0.05, what)
    assert(now.total - before.total < 5000, what .. " for " .. now.total - before.total)
end

-- 4. Fast's limit --------------------------------------------------------------
Load({ line = 197, visit = true, module = { FAST_CAP = 1e9 } })
assert(list.route.fastRoute.total > 1000e4, "without a limit it costs thousands: " .. list.route.fastRoute.total)
local function Capped(what)
    local cheap, fast = list.route.cheapRoute, list.route.fastRoute
    local paid, saved = fast.total - cheap.total, cheap.skillCrafts - fast.skillCrafts
    assert(paid <= CP.FAST_CAP * saved + 1e-3, ("%s: Fast pays %d for %d crafts"):format(what, paid, saved))
    return paid, saved
end
for line, name in pairs(PROFESSIONS) do
    for _, skill in ipairs({ 1, 150, 290 }) do
        for _, visit in ipairs({ true, false }) do
            Load({ line = line, skill = skill, visit = visit })
            assert(CP.FAST_CAP == 10000)
            Capped(("%s from %d%s"):format(name, skill, visit and ", visited" or ""))
        end
    end
end
Load({ line = 197, visit = true })
local paid, saved = Capped("Tailoring")
assert(list.route.fastRoute.total < 400e4 and paid < 50e4 and saved > 50, ("Tailoring's Fast: %d more for %d crafts"):format(paid, saved))
-- What only the whole route shows, such as a dear tool, counts too: Fast is Cheap then.
do
    local dear = { [idByName["Golden Rod"]] = 5000e4, [idByName["Truesilver Rod"]] = 5000e4, [idByName["Silver Rod"]] = 5000e4 }
    Load({ line = 333, skill = 120, visit = true, price = dear, target = 140 })
    Capped("dear rods")
end

-- 5. When a trainer's recipe joins -----------------------------------------------
-- What the route takes for each trainer recipe's skill, by spell.
local function JoinsAt()
    local at, Route = {}, CP.Route
    CP.Route = function(skill, target, recipes, ...)
        for _, input in ipairs(recipes) do
            if not input.learned and input.learnInfo.source == "trainer" then at[input.recipe.id] = input.learnAt end
        end
        return Route(skill, target, recipes, ...)
    end
    list.tabs[2].scripts.OnClick(list.tabs[2])
    list.tabs[1].scripts.OnClick(list.tabs[1])
    mock.wait(1)
    CP.Route = Route
    return at
end
for line, name in pairs(PROFESSIONS) do
    Load({ line = line })
    local at, early, off, yellowOff, n = JoinsAt(), 0, 0, 0, 0
    for _, r in ipairs(RECIPES[line]) do
        local real = r[5] ~= true and r[5][2] and r[5][1]
        if real and at[r[1]] then
            n, off = n + 1, off + math.abs(at[r[1]] - real)
            yellowOff = yellowOff + math.abs(CP.YellowGrey(r[1]) - real)
            if at[r[1]] < real then early = early + 1 end
        end
    end
    -- Seldom too early (see craft-route-unseen-recipes.lua), and no later than that takes.
    assert(n > 5 and early <= n / 10 and off / n <= 15, ("%s: %d too early, %.1f off on average, %d recipes"):format(name, early, off / n, n))
    if CP.TAUGHT_BEFORE_YELLOW[name] then
        assert(off < yellowOff, ("%s: %d off, at the yellow skill %d"):format(name, off, yellowOff))
    end
    Load({ line = line, visit = true })
    at, n = JoinsAt(), 0
    for _, r in ipairs(RECIPES[line]) do
        if at[r[1]] and r[5][2] then
            n = n + 1
            assert(at[r[1]] == r[5][1], r[2] .. ": the trainer's own skill counts")
        end
    end
    assert(n > 5)
end
assert(CP.TrainerSkill("Cooking", 90) == 50 and CP.TrainerSkill("Cooking", 10) == 1 and CP.TrainerSkill("Poisons", 90) == 90)

-- 6. What earlier steps made ------------------------------------------------------
-- 40 bolts from the first step, 60 needed by the next: 10 held, 40 made, 10 to buy.
do
    local bolt = { recipe = { id = 1, output = 7 }, output = 7, yield = 2, reagents = { { id = 5, count = 1 } } }
    local shirt = { recipe = { id = 2 }, reagents = { { id = 7, count = 3 } } }
    local steps = { { recipe = bolt, crafts = 20 }, { recipe = shirt, crafts = 20 } }
    local buys, crafts, spend, reused = CP.Shopping(steps, function() return 10 end, function() end, function(id) return id == 7 and 10 or 0 end)
    assert(#buys == 2 and buys[2].id == 7 and buys[2].held == 10 and buys[2].made == 40 and buys[2].buy == 10)
    assert(#crafts == 0 and spend == 20 * 10 + 10 * 10 and #reused == 1 and reused[1].count == 40 and reused[1].by == steps[2])
    -- Only what comes before: the other way round nothing is made yet.
    buys = CP.Shopping({ steps[2], steps[1] }, function() return 10 end, function() end, function() return 0 end)
    assert(buys[1].id == 7 and buys[1].buy == 60 and buys[1].made == 0)
end
Load({ line = 197, visit = true })
local route, made, need, reusedSome = list.route, {}, {}, false
for _, s in ipairs(route.steps) do
    for _, reagent in ipairs(s.recipe.reagents) do
        local n = reagent.count * s.crafts
        local take = math.min(made[reagent.id] or 0, n)
        if take > 0 then made[reagent.id], reusedSome = made[reagent.id] - take, true end
        need[reagent.id] = (need[reagent.id] or 0) + n - take
    end
    if s.recipe.output then made[s.recipe.output] = (made[s.recipe.output] or 0) + s.crafts * s.recipe.yield end
end
assert(reusedSome, "Tailoring makes bolts for later steps")
for _, buy in ipairs(route.buys) do
    if #route.crafts == 0 and need[buy.id] then assert(buy.buy - buy.buySpare <= need[buy.id], ITEMS[buy.id][1] .. " bought again: " .. buy.buy) end
end
assert(math.abs(route.total - Sums(route)) < 1e-3)
local keep = Row("Keep what you make: later steps use some of it")
assert(keep and Tip(keep):find("Keep %d+ Bolt of "), "says what not to sell")
local sum = route.recipesCost
for _, s in ipairs(route.steps) do sum = sum + s.cost end
assert(math.abs(sum - route.total) < 1, "the rows add up to the total")

print("PASS: mining gaps, tools and stations, a craft's time, Fast's limit, when trainer recipes join, products reused")

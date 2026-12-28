-- Run from the addon root: python tools/run-tests.py craft-route-unseen-recipes
-- Craft Profit's Level route (Modules/CraftProfit.lua) and what trainers have and haven't shown,
-- over the route audit's own recipes, prices and trainer skills (tests/fixtures/craft-audit.lua).
-- The case, 2026-12-28: Tailoring, Black Mageweave Leggings known, was sent to learn Black
-- Mageweave Shoulders at 185 and Bolt of Runecloth at 190. They need 190 and 205, and only the
-- highest trainers teach them. So: guesses on the safe side, what a trainer's whole list lacks, a
-- route that leans on what no trainer has shown only where that pays, and nothing bought for it yet.
local mock = dofile("tests/mock.lua")
local RECIPES, ITEMS = dofile("tests/fixtures/craft-audit.lua")
-- The routes before that change, where trainers had shown every recipe: ["line skill known"] =
-- { cheap, fast }, each its steps as "spell:from-to x crafts" and its total in copper.
local BEFORE = dofile("tests/fixtures/craft-seen-routes.lua")
local PROFESSIONS = { [129] = "First Aid", [185] = "Cooking", [186] = "Mining", [197] = "Tailoring", [333] = "Enchanting" }
local LEGGINGS, SHOULDERS, BOLT = 12049, 12074, 18401
local BOLT_OF_MAGEWEAVE = 3865
local byName = {}
for id, item in pairs(ITEMS) do byName[item[1]] = id end

local CP, list, db, book, HELD, SKILL, LEARNED, line
local function Real(r) return type(r[5]) == "table" and r[5][2] and r[5][1] or nil end -- a trainer's skill for it

-- A visit: shows(r) picks what this trainer teaches of the profession, by their name. boxes: which
-- filter boxes are ticked (false: a client that doesn't tell). extra: { rank = a rank service besides, title = the trainer's }.
local ALL = { available = true, unavailable = true, used = false }
local function Visit(who, shows, boxes, extra)
    boxes = boxes == nil and ALL or boxes
    local services = {}
    for _, r in ipairs(RECIPES[line]) do
        local skill = Real(r)
        local kind = skill and (LEARNED[r[1]] and "used" or skill <= SKILL and "available" or "unavailable")
        if skill and shows(r) and (boxes or ALL)[kind] then services[#services + 1] = { r[2], kind, skill, r[5][2] } end
    end
    if extra and extra.rank then services[#services + 1] = { extra.rank, "unavailable", 200, 50000 } end
    C_TooltipInfo.GetUnit = extra and extra.title and function() return { lines = { { leftText = who }, { leftText = extra.title } } } end or nil
    IsTradeskillTrainer = function() return true end
    GetTrainerServiceTypeFilter = boxes and function(kind) return boxes[kind] end or nil
    UnitName = function(unit) return unit == "npc" and who or "Me" end
    GetRealZoneText = function() return "Felwood" end
    GetNumTrainerServices = function() return #services end
    GetTrainerServiceInfo = function(i) return services[i][1], services[i][2] end
    GetTrainerServiceSkillReq = function(i) return PROFESSIONS[line], services[i][3], false end
    GetTrainerServiceCost = function(i) return services[i][4] end
    mock.fire("TRAINER_SHOW")
    mock.wait(1)
    mock.fire("TRAINER_CLOSED")
    mock.wait(1)
    assert(#mock.errors == 0, mock.errors[1])
end
local function Everything() return true end
-- An ordinary trainer: nothing that needs more than 185.
local function Ordinary(r) return Real(r) <= 185 end

-- o: line, skill, max, target, known (spell -> true, besides what a character starts with; "all":
-- all a trainer teaches up to the skill), craftable, held (item = count), fast, visits (a function), char (saved fields).
local function Load(o)
    mock.reset()
    Enum = {}
    book = mock.professionsBook()
    line, HELD, SKILL, LEARNED = o.line, o.held or {}, o.skill or 1, {}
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
    IsTradeskillTrainer, GetTrainerServiceTypeFilter, UnitName, GetRealZoneText = nil, nil, nil, nil
    local prof = PROFESSIONS[line]
    local function Price(id) return ITEMS[id] and ITEMS[id][3] > 0 and ITEMS[id][3] or nil end
    local function Sold(id) return ITEMS[id] and ITEMS[id][4] and Price(id) or nil end
    C_Item = {
        GetItemInfo = function(id)
            local item = ITEMS[id]
            if not item then return nil end
            return item[1], nil, 1, nil, nil, nil, nil, nil, nil, nil, item[2], nil, nil, 0
        end,
        GetItemInfoInstant = function(id) return id, nil, nil, nil, 134400 end,
        GetItemCount = function(id) return HELD[byName[id] or id] or 0 end,
    }
    C_TooltipInfo = { GetItemByID = function(id)
        return { lines = { { leftText = ("Requires %s (%d)"):format(prof, ITEMS[id][5]) } } }
    end }
    local byID = {}
    for _, r in ipairs(RECIPES[line]) do
        byID[r[1]] = r
        LEARNED[r[1]] = r[5] == true or o.known == "all" and Real(r) and Real(r) <= SKILL or type(o.known) == "table" and o.known[r[1]] or nil
    end
    C_TradeSkillUI = {
        GetBaseProfessionInfo = function()
            return { professionID = line, professionName = prof, skillLevel = SKILL, maxSkillLevel = o.max or math.max(75, SKILL) }
        end,
        GetChildProfessionInfo = function() end,
        GetAllRecipeIDs = function()
            local ids = {}
            for id in pairs(byID) do ids[#ids + 1] = id end
            table.sort(ids)
            return ids
        end,
        GetRecipeInfo = function(id)
            return { name = byID[id][2], learned = LEARNED[id] == true, relativeDifficulty = LEARNED[id] and 1 or nil,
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
    GetMoney = function() return 1e9 end
    db = { global = { craftProfit = { enabled = true, route = true } },
        char = { craftProfit = { professions = {}, targets = { [prof] = o.target or 300 }, routeFast = o.fast } }, factionrealm = {} }
    for k, v in pairs(o.char or {}) do db.char.craftProfit[k] = v end
    ScarletUI = {
        Timed = function(_, _, fn) return fn end,
        db = db,
        GetWoWVersion = function() return "FOREVER" end,
        HasPriceSource = function() return true end,
        CanMakeShoppingList = function() return true end,
        MakeShoppingList = function(_, _, items) list.made = items end,
        BuyPrice = function(_, id) return Price(id) end,
        VendorPrice = function(_, id) return Sold(id) end,
        AuctionPrice = function(_, id) if Price(id) and not Sold(id) then return Price(id), 0 end end,
        PriceItemID = function(_, name) return byName[name] end,
        IndexPriceItemNames = function() end,
        Print = function() end,
    }
    mock.helpers()
    dofile(CRAFT_PROFIT or "Modules/CraftProfit.lua")
    dofile("Modules/CraftProfitThresholds.lua")
    dofile("Modules/CraftProfitRecipes.lua")
    CP = ScarletUI.CraftProfit
    CP.BUDGET = math.huge
    ScarletUI:SetupCraftProfit()
    if o.visits then o.visits() end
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
    for i, row in ipairs(Rows()) do if row.name.text:find(text, 1, true) then return row, i end end
end
local function Tip(row)
    row.scripts.OnEnter(row)
    return table.concat(GameTooltip.lines, " / ")
end
local function Learned(route, id)
    for _, input in ipairs(route.learn) do if input.recipe.id == id then return input end end
end
local function Plan(route)
    local plan = {}
    for _, s in ipairs(route.steps) do plan[#plan + 1] = ("%d:%d-%dx%d"):format(s.recipe.recipe.id, s.from, s.to, s.crafts) end
    return table.concat(plan, " ")
end
local function Said(route)
    local plan = {}
    for _, s in ipairs(route.steps) do plan[#plan + 1] = ("%s %d-%d"):format(s.recipe.recipe.name, s.from, s.to) end
    return table.concat(plan, ", ")
end
local function Both() return { cheap = list.route.cheapRoute, fast = list.route.fastRoute } end

-- 1. The player's case -------------------------------------------------------
-- Tailoring 188, Black Mageweave Leggings known (points until 215), an ordinary trainer visited
-- whose list has neither recipe. Without the visit too.
local function Player(o)
    o.line, o.skill, o.max, o.target = 197, o.skill or 188, 225, 225
    o.known = { [LEGGINGS] = true, [BOLT_OF_MAGEWEAVE] = true }
    Load(o)
end
for _, visits in ipairs({ false, function() Visit("Georgio Bolero", Ordinary) end }) do
    for _, fast in ipairs({ false, true }) do
        Player({ fast = fast, visits = visits or nil })
        for mode, route in pairs(Both()) do
            local what = mode .. ": " .. Said(route)
            local early = { [SHOULDERS] = 190, [BOLT] = 205 }
            for _, step in ipairs(route.steps) do assert(step.from >= (early[step.recipe.recipe.id] or 0), what) end
            for _, input in ipairs(route.learn) do assert(input.learnAt >= (early[input.recipe.id] or 0), what) end
            assert(not route.stuckAt and route.steps[#route.steps].to == 225, what)
            -- What works now: a recipe the player knows.
            assert(route.steps[1].recipe.recipe.id == LEGGINGS and route.steps[1].from == 188, what)
        end
        assert(list.say.text:find("^Buy %d+ Mageweave Cloth at the auction house$"), list.say.text)
        assert(Rows()[1].name.text == "Black Mageweave Leggings", Rows()[1].name.text)
    end
end
-- With its materials in the bags the bar says to craft it.
Player({ craftable = 2, held = { [4339] = 20, [byName["Silken Thread"]] = 6, [byName["Bolt of Mageweave"]] = 4 }, visits = function() Visit("Georgio Bolero", Ordinary) end })
assert(list.say.text:find("^Craft 2 of about %d+ Black Mageweave Leggings$"), list.say.text)

-- 2. Guesses on the safe side --------------------------------------------------
-- Of the trainer recipes a route may guess, the share guessed too early: with the middle gaps that
-- were there before, and now.
local MIDDLE = { Tailoring = 20, Enchanting = 20, Cooking = 40 }
-- { too early before, of how many, too early now, of how many }: Cooking's one gives its first points
-- at skill 1 and is taught at 20 (Basic Campfire), so it isn't guessed any more.
local SHARES = { [129] = { 0, 14, 0, 14 }, [185] = { 1, 9, 0, 8 }, [186] = { 1, 12, 1, 12 }, [197] = { 35, 79, 2, 79 }, [333] = { 3, 60, 3, 60 } }
for id, name in pairs(PROFESSIONS) do
    Load({ line = id })
    local before, had, now, all = 0, 0, 0, 0
    for _, r in ipairs(RECIPES[id]) do
        local yellow = CP.YellowGrey(r[1])
        if Real(r) and yellow and not CP.NotTrainers(r[1]) then
            local guess = CP.TrainerSkill(name, yellow)
            had, all = had + 1, all + (guess and 1 or 0)
            if guess and guess < Real(r) then now = now + 1 end
            if math.max(1, yellow - (MIDDLE[name] or 0)) < Real(r) then before = before + 1 end
        end
    end
    local what = ("%s: %d of %d guessed too early, %d of %d before"):format(name, now, all, before, had)
    assert(now * 10 <= all, what)
    assert(table.concat({ before, had, now, all }, " ") == table.concat(SHARES[id], " "), what)
    -- And that is what the route plans with: no visit, every guess in it.
    for _, route in pairs(Both()) do
        for _, input in ipairs(route.learn) do
            if input.unseen then assert(input.learnAt == CP.TrainerSkill(name, input.yellow), input.recipe.name) end
        end
    end
end
Load({ line = 197 })
assert(CP.TrainerSkill("Tailoring", 205) == 200 and CP.TrainerSkill("Tailoring", 210) == 205)
assert(CP.TrainerSkill("Cooking", 1) == nil, "yellow from the start: nothing to guess from")

-- 3. What a trainer's whole list lacks ------------------------------------------
local NOT_HERE = "Your trainer doesn't teach this. A higher trainer does, usually from skill 205"
local function BoltRow() return Row("Learn Bolt of Runecloth") end
-- No visit: not seen, and nothing is said about the trainer.
Player({})
assert(BoltRow().cols[2].text == "not seen" and not Row("doesn't teach this"))
assert(Tip(BoltRow()):find("No trainer has shown you this recipe yet. Don't buy materials for it yet", 1, true), Tip(BoltRow()))
-- The ordinary trainer's whole list lacks it: said right under its row, in its tooltip and by the bar.
Player({ visits = function() Visit("Georgio Bolero", Ordinary) end })
local row, at = BoltRow()
assert(row.cols[2].text == "not seen" and row.cols[3].text == "at about 205", row.cols[2].text)
assert(Rows()[at + 1].name.text == NOT_HERE, Rows()[at + 1].name.text)
assert(Tip(row):find(NOT_HERE, 1, true), Tip(row))
assert(not Row("see your trainer before you buy"), "the player has read that trainer's list")
assert(CP.NotTaught({ unseen = "higher", visited = 1, learnAt = 200 })
    == "Your trainer doesn't teach this. A higher trainer does, usually from skill 200")
-- At its skill, with nothing else that goes on: the bar says to find a higher trainer, not to learn it at this one.
local function OnlyBolt() -- everything but the bolts and what the player knows left out
    local skip = {}
    for _, r in ipairs(RECIPES[197]) do if r[1] ~= BOLT and r[1] ~= LEGGINGS then skip[r[1]] = true end end
    return { skip = skip }
end
Player({ skill = 214, char = OnlyBolt(), visits = function() Visit("Georgio Bolero", Ordinary) end })
assert(BoltRow() and list.say.text == "Find a higher Tailoring trainer for Bolt of Runecloth", list.say.text)
assert(list.hint.text:find(NOT_HERE, 1, true) and not list.next.action.run, list.hint.text)
Player({ skill = 214, char = OnlyBolt() })
assert(list.say.text == "See if your trainer teaches Bolt of Runecloth", list.say.text)
-- A second trainer without it, then one who shows it: settled, with the real skill and fee, and who it was.
Player({ skill = 214, char = OnlyBolt(), visits = function()
    Visit("Georgio Bolero", Ordinary)
    Visit("Sellandus", Ordinary)
end })
assert(Row("The 2 trainers you visited don't teach this. A higher trainer does, usually from skill 205"))
Visit("Meilosh", Everything)
row = BoltRow()
assert(row.cols[2].text == "trainer" and row.cols[3].text == "at 205" and row.cols[4].text == CP.Paid(10000), row.cols[3].text)
assert(not Row("teach this") and Tip(row):find("Seen at Meilosh in Felwood", 1, true), Tip(row))
assert(list.say.text == "Learn Bolt of Runecloth at your trainer")
assert(list.hint.text:find("Go to a trainer who teaches it first, such as Meilosh in Felwood", 1, true), list.hint.text)
-- The ordinary trainer again: it stays settled.
Visit("Georgio Bolero", Ordinary)
assert(BoltRow().cols[2].text == "trainer" and not Row("teach this"))
-- A recipe that needs no more than the list goes up to isn't a higher trainer's.
Load({ line = 129, skill = 100, max = 150, target = 150, known = { [3276] = true }, char = { skip = { [7934] = true, [1244433] = true, [1259342] = true } },
    visits = function() Visit("Nissa", function(r) return r[1] ~= 3277 and r[1] ~= 1244432 end) end })
row = Row("Learn Wool Bandage")
assert(row and row.cols[2].text == "not seen", Said(list.route))
assert(Row("Your trainer doesn't teach this. Another trainer may, or none does"))
-- A list that isn't whole says nothing about what it lacks: a box not ticked, or a client that doesn't
-- tell and nothing listed the player can't learn yet.
for _, boxes in ipairs({ { available = true, unavailable = false, used = true }, { available = false, unavailable = true, used = true } }) do
    Player({ visits = function() Visit("Georgio Bolero", Ordinary, boxes) end })
    assert(BoltRow().cols[2].text == "not seen" and not Row("teach this"))
end
Player({ visits = function() Visit("Georgio Bolero", Ordinary, false) end })
assert(BoltRow().cols[2].text == "not seen" and not Row("teach this"), "all it listed can be learned now")
Player({ skill = 172, visits = function() Visit("Georgio Bolero", Ordinary, false) end })
assert(Row(NOT_HERE), "it listed what can't be learned yet")
-- Kept for this character: another one's trainers aren't theirs, but what they showed counts for all.
assert(db.char.craftProfit.trainerLists.Tailoring["Georgio Bolero in Felwood"] == 180)
local other = db.global
Player({ skill = 172 })
db.global = other
Visit("Nobody", function() return false end)
assert(BoltRow().cols[2].text == "not seen" and not Row("teach this"))

-- A player who knows all that trainer teaches: with Already Known not ticked the list is empty, or has
-- only the next rank. It is a whole list all the same.
local function KnowsAll(skill, visits)
    local known = { [LEGGINGS] = true }
    for _, r in ipairs(RECIPES[197]) do known[r[1]] = Real(r) and Ordinary(r) or nil end
    Load({ line = 197, skill = skill, max = 225, target = 225, known = known, char = OnlyBolt() })
    visits()
end
local function Told(what)
    assert(Row("Learn Bolt of Runecloth") and Row(NOT_HERE), what)
    assert(not Row("see your trainer before you buy"), what .. ": the player has read that list")
end
KnowsAll(188, function() Visit("Georgio Bolero", Ordinary, nil, { rank = "Artisan Tailor" }) end)
Told("only the next rank listed")
KnowsAll(188, function() Visit("Georgio Bolero", Ordinary, nil, { title = "Expert Tailor" }) end)
Told("nothing listed, the first visit")
assert(db.char.craftProfit.trainerLists.Tailoring["Georgio Bolero in Felwood"] >= 180, "it goes up to what the player learned")
KnowsAll(214, function() Visit("Georgio Bolero", Ordinary, nil, { title = "Expert Tailor" }) end)
assert(list.say.text == "Find a higher Tailoring trainer for Bolt of Runecloth", list.say.text)
-- Nothing listed and nothing that tells the profession, or a box not ticked: nothing is said.
KnowsAll(188, function() Visit("Georgio Bolero", Ordinary) end)
assert(BoltRow() and not Row("teach this") and Row("see your trainer before you buy"))
KnowsAll(188, function() Visit("Georgio Bolero", Ordinary, { available = true }, { title = "Expert Tailor" }) end)
assert(not Row("teach this"))
-- Known by what they showed before, without a title; and the list never gets shorter as its recipes are learned.
Player({ skill = 172, visits = function() Visit("Georgio Bolero", Ordinary) end })
local lists = db.char.craftProfit.trainerLists.Tailoring
assert(lists["Georgio Bolero in Felwood"] == 180)
for _, upTo in ipairs({ 150, 185 }) do -- most of them learned, then all
    for _, r in ipairs(RECIPES[197]) do if Real(r) and Real(r) <= upTo then LEARNED[r[1]] = true end end
    SKILL = 188
    Visit("Georgio Bolero", function(r) return Ordinary(r) and Real(r) <= 160 end)
    assert(lists["Georgio Bolero in Felwood"] == 180, lists["Georgio Bolero in Felwood"])
end
db.char.craftProfit.trainerLists = nil -- what an alt saw: its records still name the trainer and how far they go
Visit("Georgio Bolero", Ordinary)
assert(db.char.craftProfit.trainerLists.Tailoring["Georgio Bolero in Felwood"] == 180)

-- 4. The route leans on what no trainer has shown only where that pays ------------
-- A recipe the player knows wins while it costs up to a quarter more; the same recipe seen wins at once.
do
    local function R(id, cost, more)
        local r = { recipe = { id = id, name = "R" .. id }, yellow = 300, grey = 310, cost = cost, value = 0, reagents = {}, learned = true }
        for k, v in pairs(more or {}) do r[k] = v end
        return r
    end
    local function Picks(cost, unseen)
        local route = CP.Route(100, 150, { R(1, 1000), R(2, cost, { learned = false, learnAt = 100, learnCost = 0, unseen = unseen }) }, {}, {}, false)
        return route.steps[1].recipe.recipe.id, route.total
    end
    assert(Picks(900, nil) == 2 and Picks(900, "new") == 1, "a tenth cheaper: only once a trainer has shown it")
    local id, total = Picks(600, "new")
    assert(id == 2 and total == 50 * 600, "much cheaper: used, at what it really costs")
    -- Without another way it is used however dear.
    local route = CP.Route(100, 150, { R(2, 9000, { learned = false, learnAt = 100, learnCost = 0, unseen = "new" }) }, {}, {}, false)
    assert(not route.stuckAt and #route.learn == 1)
end

-- 5. Nothing to buy yet for what no trainer has shown ------------------------------
local RUNECLOTH = 14047
local function Buys(id) for _, buy in ipairs(list.route.buys) do if buy.id == id then return buy end end end
local function Later(id) for _, item in ipairs(list.route.later) do if item.id == id then return item end end end
for _, fast in ipairs({ false, true }) do
    Player({ fast = fast, visits = function() Visit("Georgio Bolero", Ordinary) end })
    assert(Learned(list.route, BOLT), Said(list.route))
    assert(not Buys(RUNECLOTH) and Later(RUNECLOTH).count >= 30, "Runecloth waits")
    local wait = Row("Buy nothing for Bolt of Runecloth yet: no trainer has shown it to you")
    assert(wait and Tip(wait):find(Later(RUNECLOTH).count .. " Runecloth", 1, true), Tip(wait))
    assert(list.total.text:find("first, later ", 1, true), list.total.text)
    -- Not on the Auctionator list either.
    list.export.scripts.OnClick(list.export)
    for _, item in ipairs(list.made) do assert(item.name ~= "Runecloth", "listed") end
    assert(#list.made > 0)
    -- The gold still counts it.
    local route = list.route
    assert(math.abs(route.materials - (route.spend - route.spareSpend + route.laterSpend)) < 1e-3)
    local sum = route.recipesCost
    for _, s in ipairs(route.steps) do sum = sum + s.cost end
    assert(math.abs(sum - route.total) < 2, "the rows add up")
    Visit("Meilosh", Everything)
    if Learned(list.route, BOLT) then assert(Buys(RUNECLOTH) and not Later(RUNECLOTH), "shown: now it is asked for") end
    assert(#list.route.later == 0 and not Row("Buy nothing"))
end
-- From skill 1, in every profession: whatever is on the list is for a recipe known, shown or bought.
for id in pairs(PROFESSIONS) do
    for _, fast in ipairs({ false, true }) do
        Load({ line = id, fast = fast })
        local needed = {} -- materials of the steps and tools that don't wait
        local function Need(recipe, depth)
            for _, reagent in ipairs(recipe.reagents) do
                needed[reagent.id] = true
                local via = depth < 3 and list.route.via(reagent.id)
                if via then Need(via, depth + 1) end
            end
        end
        for _, step in ipairs(list.route.steps) do
            if not step.recipe.unseen then
                Need(step.recipe, 0)
            end
            for _, before in ipairs(list.route.before[step] or {}) do
                local tool = before.tool
                if tool and not step.recipe.unseen then
                    if tool.item then needed[tool.item] = true elseif not tool.input.unseen then Need(tool.input, 0) end
                end
            end
        end
        for _, buy in ipairs(list.route.buys) do
            assert(buy.buy == 0 or needed[buy.id], ("%s: %s is only for a recipe no trainer has shown"):format(PROFESSIONS[id], ITEMS[buy.id][1]))
        end
    end
end
-- What is held goes to the steps that don't wait first.
do
    local function Step(id, unseen) return { crafts = 10, recipe = { recipe = { id = id }, unseen = unseen, reagents = { { id = 5, count = 1 } } } } end
    local buys, _, spend, _, short, _, _, later, laterSpend = CP.Shopping({ Step(1, "new"), Step(2) }, function() return 10 end, function() end,
        function() return 12 end)
    assert(#buys == 1 and buys[1].held == 10 and buys[1].buy == 0 and spend == 0 and not short)
    assert(#later == 1 and later[1].count == 8 and laterSpend == 80)
end
-- A material the player crafts too: 10 bolts held go to the known step, wherever it stands, and no cloth
-- is bought because of the other one. The same for what an earlier step made.
do
    local BOLTS, CLOTH = 7, 5
    local craft = { id = 9, output = BOLTS, yield = 1, reagents = { { id = CLOTH, count = 2 } } }
    local function Step(id, unseen, crafts) return { crafts = crafts or 10, recipe = { recipe = { id = id }, unseen = unseen, reagents = { { id = BOLTS, count = 1 } } } } end
    local function Shop(steps, held)
        local buys, crafts, _, reused, _, _, _, later = CP.Shopping(steps, function() return 10 end, function(id) return id == BOLTS and craft or nil end,
            function(id) return id == BOLTS and held or 0 end)
        local now = 0
        for _, buy in ipairs(buys) do now = now + buy.buy end
        return now, later[1] and later[1].count or 0, #crafts, reused
    end
    for _, steps in ipairs({ { Step(1, "new"), Step(2) }, { Step(2), Step(1, "new") } }) do
        local now, later, crafts = Shop(steps, 10)
        assert(now == 0 and later == 20 and crafts == 0, ("buy %d now, %d later"):format(now, later))
        now, later = Shop(steps, 14) -- the 4 left over go to the one that waits
        assert(now == 0 and later == 12, ("buy %d now, %d later"):format(now, later))
        now, later = Shop(steps, 4) -- the known step's own shortfall
        assert(now == 12 and later == 20, ("buy %d now, %d later"):format(now, later))
    end
    local maker = { crafts = 10, recipe = { recipe = { id = 3 }, output = BOLTS, yield = 1, reagents = {} } }
    local now, later, _, reused = Shop({ maker, Step(1, "new"), Step(2) }, 0)
    assert(now == 0 and later == 20 and #reused == 1 and reused[1].by.recipe.recipe.id == 2, "what a step made too")
    -- Nor spare cloth for the other one's luck.
    local function Risky(id, unseen) return { from = 100, to = 110, crafts = 20, recipe = { recipe = { id = id }, unseen = unseen, yellow = 90, grey = 130, reagents = { { id = CLOTH, count = 2 } } } } end
    local function Held() return 45 end
    local alone, both = CP.Reserve({ Risky(2) }, function() end, Held), CP.Reserve({ Risky(1, "new"), Risky(2) }, function() end, Held)
    assert(alone[CLOTH] == both[CLOTH], ("spares: %s alone, %s with the other"):format(tostring(alone[CLOTH]), tostring(both[CLOTH])))
end

-- 6. The route somebody bought for ---------------------------------------------------
-- All it asks for bought, Bolt of Runecloth still not shown; then a trainer shows it. The steps bought for
-- stay, its materials join the list, and that isn't taken for having run out.
do
    Player({ skill = 172, visits = function() Visit("Georgio Bolero", Ordinary) end })
    local plan = Said(list.route)
    list.export.scripts.OnClick(list.export)
    db.char.craftProfit.kept.Tailoring.got = true
    for _ = 1, 3 do
        for _, buy in ipairs(list.route.buys) do HELD[buy.id] = (HELD[buy.id] or 0) + buy.buy end
        mock.fire("BAG_UPDATE_DELAYED")
        mock.wait(2)
    end
    local kept = db.char.craftProfit.kept.Tailoring
    assert(kept.stocked and Said(list.route) == plan, "bought: the same route. " .. Said(list.route))
    for _, buy in ipairs(list.route.buys) do assert(buy.buy == 0, ITEMS[buy.id][1]) end
    Visit("Meilosh", Everything)
    assert(Said(list.route) == plan, "shown: the same route. " .. Said(list.route))
    assert(Buys(RUNECLOTH).buy > 0 and not kept.again, "its materials are asked for, and nothing ran out")
    for _, buy in ipairs(list.route.buys) do assert(buy.id == RUNECLOTH or buy.buy == 0, ITEMS[buy.id][1] .. " again") end
end
-- Bought for before that change, with the recipes at their early guesses: it goes on with what works.
Player({ char = { kept = { Tailoring = { plan = "12049:172-187,12074:187-190,18401:190-205,12074:205-206,18401:206-211,12074:211-225", got = true,
    time = os.time(), fast = false } } }, visits = function() Visit("Georgio Bolero", Ordinary) end })
assert(list.route.steps[1].recipe.recipe.id == LEGGINGS and list.route.steps[1].to >= 200 and not list.route.stuckAt, Said(list.route))

-- 7. Every recipe seen at a trainer: the routes of before ------------------------------
local cases = 0
for key, was in pairs(BEFORE) do
    local id, skill, known = key:match("^(%d+) (%d+) (%a+)$")
    Load({ line = tonumber(id), skill = tonumber(skill), known = known, visits = function() Visit("Meilosh", Everything) end })
    for i, route in ipairs({ list.route.cheapRoute, list.route.fastRoute }) do
        assert(Plan(route) == was[i][1], ("%s, route %d: %s\nbefore: %s"):format(key, i, Plan(route), was[i][1]))
        assert(math.abs(route.total - was[i][2]) < 1, key .. ": the same gold")
        assert(#route.later == 0 and not Row("teach this") and not Row("Buy nothing"), key)
    end
    cases = cases + 1
end
assert(cases == 40)

print("PASS: safe guesses, what a trainer's whole list lacks, nothing bought for what no trainer has shown, seen recipes as before")

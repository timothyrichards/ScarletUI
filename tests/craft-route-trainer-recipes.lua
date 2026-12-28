-- Run from the addon root: python tools/run-tests.py craft-route-trainer-recipes
-- Craft Profit's Level route (Modules/CraftProfit.lua) and trainer recipes nothing has
-- shown yet. The owner's case, 2026-12-22: First Aid 78/150, target 150, only Heavy Linen
-- Bandage known. The route was that bandage from 78 to 100, about 185 crafts, and it
-- ended at 100, on Cheap and Fast: Wool Bandage was left out.
-- Each way a trainer recipe can drop out is reproduced here on the shipped data.
-- The fake client answers as measured on Forever: every recipe of the profession is
-- listed, learned or not, and GetRecipeSourceText returns nothing at all.
local mock = dofile("tests/mock.lua")

local LINEN, HEAVY_LINEN, WOOL, HEAVY_WOOL, SILK = 3275, 3276, 3277, 3278, 7928
local LINEN_CLOTH, WOOL_CLOTH, SILK_CLOTH = 2589, 2592, 4306
local RECIPES = {
    [LINEN] = { "Linen Bandage", LINEN_CLOTH, 1, 1251 },
    [HEAVY_LINEN] = { "Heavy Linen Bandage", LINEN_CLOTH, 2, 2581 },
    [WOOL] = { "Wool Bandage", WOOL_CLOTH, 1, 3530 },
    [HEAVY_WOOL] = { "Heavy Wool Bandage", WOOL_CLOTH, 2, 3531 },
    [SILK] = { "Silk Bandage", SILK_CLOTH, 1, 6450 },
}
local ITEMS = { [LINEN_CLOTH] = "Linen Cloth", [WOOL_CLOTH] = "Wool Cloth", [SILK_CLOTH] = "Silk Cloth" }
for _, r in pairs(RECIPES) do ITEMS[r[4]] = r[1] end

-- What an earlier visit that listed Silk Bandage alone saved.
local function Mark()
    return { trainerUnavailable = { ["First Aid"] = true },
        learn = { ["Silk Bandage"] = { prof = "First Aid", skill = 150, cost = 5000, time = 1 } } }
end

local book, AH, list, CP
-- o: skill, target, unlisted (the game lists learned recipes only), source (id -> source
-- text), items (extra item names by ID), bound (item ID = true), ah (prices), saved
-- (Settings().craftProfit fields), char (db.char.craftProfit fields), recipes.
local db
local function Load(o)
    mock.reset()
    Enum = {}
    book = mock.professionsBook()
    AH = o.ah or { [LINEN_CLOTH] = 100, [WOOL_CLOTH] = 200, [SILK_CLOTH] = 300 }
    SecondsToTime = function(s) return s .. " sec" end
    GameTooltip_Hide = function() end
    GameTooltip = mock.Frame("GameTooltip")
    GameTooltip.SetOwner = function(self) self.lines = {} end
    GameTooltip.ClearLines = function() end
    GameTooltip.AddLine = function(self, text) self.lines[#self.lines + 1] = text end
    GameTooltip.AddDoubleLine = function(self, a, b) self.lines[#self.lines + 1] = a .. ": " .. b end
    time = os.time
    mock.templates.WowStyle1DropdownTemplate = function(f)
        f.SetupMenu = function() end
        f.GenerateMenu = function() end
    end
    IsPlayerSpell = function() return false end
    local function Name(id) return ITEMS[id] or o.items and o.items[id] end
    C_Item = {
        GetItemInfo = function(id)
            if not Name(id) then return nil end
            return Name(id), nil, nil, nil, nil, nil, nil, nil, nil, nil, 1, nil, nil, o.bound and o.bound[id] and 1 or 0
        end,
        GetItemInfoInstant = function(id) return id, nil, nil, nil, 134400 end,
        GetItemCount = function() return 0 end,
    }
    C_TooltipInfo = { GetItemByID = function() return { lines = { { leftText = "Requires First Aid (80)" } } } end }
    local recipes, learned = o.recipes or RECIPES, o.learned or { [LINEN] = true, [HEAVY_LINEN] = true }
    C_TradeSkillUI = {
        GetBaseProfessionInfo = function()
            return { professionID = 129, professionName = "First Aid", skillLevel = o.skill or 78, maxSkillLevel = 150 }
        end,
        GetChildProfessionInfo = function() return { professionID = 2942, skillLevel = 0 } end,
        GetAllRecipeIDs = function()
            local ids = {}
            for id in pairs(recipes) do if learned[id] or not o.unlisted then ids[#ids + 1] = id end end
            table.sort(ids)
            return ids
        end,
        -- The client answers for any spell: another profession's shipped recipes too.
        GetTradeSkillLineForRecipe = function(id)
            if recipes[id] then return 2942, "Classic First Aid", 129 end
            return 2938, "Classic Blacksmithing", 164
        end,
        GetRecipeInfo = function(id)
            local r = recipes[id]
            return r and { name = r[1], learned = learned[id] == true, relativeDifficulty = learned[id] and 1 or nil,
                maxTrivialLevel = 0, numSkillUps = 1 }
        end,
        GetRecipeSchematic = function(id)
            local r = recipes[id]
            return { outputItemID = r[4], reagentSlotSchematics = {
                { reagents = { { itemID = r[2] } }, quantityRequired = r[3] } } }
        end,
        GetCraftableCount = function() return 0 end,
        GetRecipeSourceText = function(id) if o.source then return o.source(id) end end,
    }
    GetMoney = function() return 1000000 end
    db = { global = { craftProfit = { enabled = true, route = true } },
        char = { craftProfit = { professions = {}, targets = { ["First Aid"] = o.target or 150 } } }, factionrealm = {} }
    for k, v in pairs(o.saved or {}) do db.global.craftProfit[k] = v end
    for k, v in pairs(o.char or {}) do db.char.craftProfit[k] = v end
    ScarletUI = {
        Timed = function(_, _, fn) return fn end,
        db = db,
        GetWoWVersion = function() return "FOREVER" end,
        HasPriceSource = function() return true end,
        CanMakeShoppingList = function() return false end,
        BuyPrice = function(_, id) return AH[id] end,
        VendorPrice = function() end,
        AuctionPrice = function(_, id) return AH[id], 0 end,
        PriceItemID = function(_, name) for id, n in pairs(o.items or {}) do if n == name then return id end end end,
        IndexPriceItemNames = function() end,
        Print = function() end,
    }
    mock.helpers()
    dofile("Modules/CraftProfit.lua")
    dofile("Modules/CraftProfitThresholds.lua")
    dofile("Modules/CraftProfitRecipes.lua")
    CP = ScarletUI.CraftProfit
    -- Any list puts what it lacks in doubt: these few recipes are far from all a trainer
    -- teaches. o.listed keeps the module's own share.
    if not o.listed then CP.LISTED = 0 end
    CP.BUDGET = math.huge
    ScarletUI:SetupCraftProfit()
    book.Open()
    mock.fire("TRADE_SKILL_SHOW")
    book.Open()
    mock.wait(1)
    list = book.List()
    assert(#mock.errors == 0, mock.errors[1])
end

-- services: { name, kind, skill or nil, cost }.
local function Visit(services)
    IsTradeskillTrainer = function() return true end
    GetNumTrainerServices = function() return #services end
    GetTrainerServiceInfo = function(i) return services[i][1], services[i][2] end
    GetTrainerServiceSkillReq = function(i) return "First Aid", services[i][3], false end
    GetTrainerServiceCost = function(i) return services[i][4] end
    GetTrainerServiceStepIndex = function()
        for i, s in ipairs(services) do if s[1]:find("First Aid") then return i end end
    end
    mock.fire("TRAINER_SHOW")
    mock.wait(1)
    mock.fire("TRAINER_CLOSED")
    mock.wait(1)
    assert(#mock.errors == 0, mock.errors[1])
end

local function Rows()
    local rows = {}
    for _, row in ipairs(list.rows) do if row:IsShown() and row.entry then rows[#rows + 1] = row end end
    return rows
end
local function Row(text)
    for _, row in ipairs(Rows()) do if row.name.text == text then return row end end
end
local function Notice()
    local found
    for _, row in ipairs(Rows()) do
        if row.name.text:find("^Stops at") or row.name.text:find("would be faster, if a trainer teaches it$")
            or row.name.text:find("^Past %d+ you need") or row.name.text:find("so it was left out$") then
            assert(not found, "one notice only")
            found = row
        end
    end
    return found
end
local function Tip(row)
    row.scripts.OnEnter(row)
    return table.concat(GameTooltip.lines, " / ")
end
local function Plan(route)
    local plan = {}
    for _, s in ipairs(route.steps) do plan[#plan + 1] = ("%s %d-%d"):format(s.recipe.recipe.name, s.from, s.to) end
    return table.concat(plan, ", ")
end
local function Learned(route, name)
    for _, input in ipairs(route.learn) do if input.recipe.name == name then return input end end
end
-- What criteria 1 and 3 ask of both routes.
-- unsure: the recipe no visit showed that the route says it depends on, nil when it's sure of all.
local function Reaches(what, unsure)
    for _, route in ipairs({ list.route.cheapRoute, list.route.fastRoute }) do
        local which, plan = what .. (route == list.route.fastRoute and ", Fast: " or ", Cheap: "), Plan(route)
        assert(not route.stuckAt and route.steps[#route.steps].to == 150, which .. plan)
        local wool, heavy = Learned(route, "Wool Bandage"), Learned(route, "Heavy Wool Bandage")
        assert(wool and heavy, which .. plan)
        assert(route.steps[1].recipe.recipe.id == HEAVY_LINEN and route.steps[1].to == 80, which .. plan)
        assert(route.steps[2].recipe == wool and route.steps[#route.steps].recipe == heavy, which .. plan)
        assert(route.recipesCost == wool.learnCost + heavy.learnCost, which .. "fees")
        assert(route.skillCrafts < 110, which .. route.skillCrafts .. " crafts")
    end
    local linen, wool = 0, 0
    for _, buy in ipairs(list.route.buys) do
        if buy.id == LINEN_CLOTH then linen = buy.buy - buy.buySpare elseif buy.id == WOOL_CLOTH then wool = buy.buy - buy.buySpare end
    end
    -- What a recipe no trainer has shown needs isn't on the list to buy: it waits, and still counts.
    local waits, listed = 0, wool
    for _, item in ipairs(list.route.later) do if item.id == WOOL_CLOTH then waits = item.count end end
    assert(linen > 0 and linen < 12 and listed + waits > 70, what .. ": linen " .. linen .. ", wool " .. listed .. " and later " .. waits)
    local unseen = {}
    for _, input in ipairs(list.route.learn) do unseen[input.unseen and 1 or 2] = true end
    assert((waits > 0) == (unseen[1] or false) and (listed > 0) == (unseen[2] or false), what .. ": only what a trainer has shown is bought")
    assert(list.route.total == list.route.materials - list.route.sales + list.route.recipesCost)
    local notice = Notice()
    if unsure then
        assert(notice and notice.name.text == ("Past 100 you need %s: check that a trainer teaches it"):format(unsure), what)
        assert(Tip(notice):find("Nothing you know or a trainer has shown goes past 100", 1, true), Tip(notice))
    else
        assert(not notice, what .. ": no notice on a complete route")
    end
end

-- 1. Nothing seen: planned from the shipped data, on Cheap and Fast.
Load({})
Reaches("nothing seen")
-- At the owner's prices that day (linen 20c, wool 2s) Fast moves at 80 too. Cheap stays on
-- linen while a point from it costs less than a quarter more, each craft's time counted, to 88 (no trainer
-- has shown the bandage), and then goes the same way to 150.
Load({ ah = { [LINEN_CLOTH] = 20, [WOOL_CLOTH] = 200, [SILK_CLOTH] = 300 },
    saved = Mark() })
assert(Plan(list.route.fastRoute) == "Heavy Linen Bandage 78-80, Wool Bandage 80-115, Heavy Wool Bandage 115-150", Plan(list.route.fastRoute))
assert(Plan(list.route.cheapRoute) == "Heavy Linen Bandage 78-88, Wool Bandage 88-115, Heavy Wool Bandage 115-150", Plan(list.route.cheapRoute))

-- 2. The owner's case. A visit listed something above the skill but not Wool Bandage: that
-- hid every recipe of the profession no trainer had recorded, for good and for every character.
Load({ saved = Mark() })
Reaches("an earlier visit's mark", "Wool Bandage")
assert(Row("Learn Wool Bandage").cols[2].text == "not seen", "says it isn't certain")
assert(Tip(Row("Learn Wool Bandage")):find("No trainer visit has shown this recipe", 1, true))
assert(Tip(Row("Learn Wool Bandage")):find("Without it the route would stop at 100", 1, true))
do -- Heavy Wool Bandage only saves crafts, and its row says how many
    local with, tip = list.route.skillCrafts, Tip(Row("Learn Heavy Wool Bandage"))
    local without, now = tip:match("would take about (%d+) crafts instead of (%d+)")
    assert(tonumber(now) == with and tonumber(without) >= 2 * with, tip)
end
-- As a trainer writes it now: some recipes only (the Available box off).
Load({})
Visit({ { "Silk Bandage", "unavailable", 150, 5000 } })
assert(db.global.craftProfit.trainerUnavailable["First Aid"])
Reaches("a visit that listed some recipes", "Wool Bandage")
-- Heavy Wool Bandage listed, Wool Bandage not: its fee and skill are the trainer's.
Load({})
Visit({ { "Heavy Wool Bandage", "unavailable", 115, 1000 } })
Reaches("a visit that listed Heavy Wool only", "Wool Bandage")
assert(Learned(list.route, "Heavy Wool Bandage").learnCost == 1000)
-- A trainer that teaches only the high recipes, every box ticked: no proof about the rest.
Load({})
GetTrainerServiceTypeFilter = function() return true end
Visit({ { "Silk Bandage", "unavailable", 150, 5000 } })
Reaches("a trainer of high recipes", "Wool Bandage")
assert(Tip(Notice()):find("if yours doesn't have it, another trainer, a merchant, a quest or a drop may", 1, true))
assert(not Tip(Notice()):find("Open your", 1, true), "the player has read that list already")
-- The module's own share: a list that lacks many of them, or stops below one, puts none in
-- doubt, so the owner's case is planned as before the visit.
Load({ saved = Mark(), listed = true })
Reaches("a list that lacked many")
assert(Row("Learn Wool Bandage").cols[2].text == "not seen" and Row("Learn Heavy Wool Bandage").cols[2].text == "not seen")
Load({})
Visit({ { "Elixir Bandage", "unavailable", 79, 100 } })
Reaches("a trainer that stops below Wool Bandage")
-- The next rank alone (listed as "Journeyman First Aid") marks nothing.
Load({})
Visit({ { "Journeyman First Aid", "unavailable", 50, 500 } })
assert(not (db.global.craftProfit.trainerUnavailable or {})["First Aid"])
Reaches("a visit that listed a rank")

-- 3. Another character's visit: it knew Wool Bandage, so the list had it as "used". That
-- proves a trainer teaches it, whatever the filters showed.
Load({})
Visit({ { "Wool Bandage", "used", 80, 0 }, { "Heavy Wool Bandage", "used", 115, 0 }, { "Silk Bandage", "unavailable", 150, 5000 } })
Reaches("a visit by a character who knew them")
assert(Row("Learn Wool Bandage").cols[2].text == "trainer")
assert(not db.global.craftProfit.learn["Wool Bandage"], "no fee is recorded from a known recipe")

-- 4. The trainer's list gave no skill for the recipe: its fee stands, the skill is estimated.
Load({})
Visit({ { "Wool Bandage", "unavailable", nil, 250 }, { "Heavy Wool Bandage", "unavailable", 115, 1000 } })
Reaches("a record without a skill")
assert(Learned(list.route, "Wool Bandage").learnCost == 250 and Learned(list.route, "Wool Bandage").learnAt == 80)
assert(list.route.recipesCost == 1250)

-- 5. The game lists no unlearned recipes: the shipped data's stand in, this profession's only.
for _, saved in ipairs({ {}, Mark() }) do
    Load({ unlisted = true, saved = saved })
    Reaches("no unlearned recipes listed", "Wool Bandage")
    assert(#db.char.craftProfit.professions["First Aid"].recipes == 5)
end

-- 6. A recipe item of that name with no price: only a source text that says trainer brings it back.
local MANUAL = { [90001] = "Manual: Wool Bandage" }
Load({ items = MANUAL, source = function() return "|cFFFFD200Trainer|r" end })
Reaches("an unpriced item, taught by a trainer")
Load({ items = MANUAL })
assert(list.route.stuckAt == 100 and not Row("Learn Wool Bandage"))
assert(Notice().name.text == "Stops at 100: Wool Bandage isn't learned", Notice().name.text)
assert(Tip(Notice()):find("Manual: Wool Bandage teaches it", 1, true), Tip(Notice()))

-- 7. No price for the cloth: the route stops, and says at what and why, right under its steps.
Load({ ah = { [LINEN_CLOTH] = 20 } })
assert(list.route.stuckAt == 100 and Plan(list.route) == "Heavy Linen Bandage 78-100", Plan(list.route))
assert(Notice().name.text == "Stops at 100: Wool Bandage needs a price", Notice().name.text)
assert(Tip(Notice()):find("Wool Cloth has no price yet", 1, true))
assert(Rows()[2] == Notice() and Rows()[3].entry.kind == "heading", "between the steps and the shopping list")

-- 8. The player's own skip stays, and is named when the route stops for it.
Load({ char = { skip = { [WOOL] = true } } })
for _, route in ipairs({ list.route.cheapRoute, list.route.fastRoute }) do
    assert(route.stuckAt == 100 and not Learned(route, "Wool Bandage"))
end
assert(Notice().name.text == "Stops at 100: you left out Wool Bandage", Notice().name.text)
Load({ unlisted = true, char = { skip = { [WOOL] = true } }, saved = Mark() })
assert(not Row("Learn Wool Bandage") and Notice().name.text == "Stops at 100: you left out Wool Bandage")

-- 9. A recipe whose source text names something else never shows as a trainer recipe, and
-- the notice passes on what the game says.
for _, unlisted in ipairs({ false, true }) do
    for _, mark in ipairs({ {}, Mark() }) do
        Load({ unlisted = unlisted, saved = mark,
            source = function(id) return id == WOOL and "Drop: Defias Medic" or nil end })
        assert(not Row("Learn Wool Bandage") and list.route.stuckAt == 100)
        assert(Notice().name.text == "Stops at 100: Wool Bandage isn't learned", Notice().name.text)
        assert(Tip(Notice()):find("comes from: Drop: Defias Medic", 1, true), Tip(Notice()))
    end
end
-- One the game says nothing about, with no known item (Forever: every drop recipe), can't be
-- told from a trainer's. The route never passes it off as one: "not seen", and a line says that
-- all past 100 hangs on it.
local DROP = { [LINEN] = RECIPES[LINEN], [HEAVY_LINEN] = RECIPES[HEAVY_LINEN], [WOOL] = RECIPES[WOOL] }
Load({ recipes = DROP, target = 120 })
Visit({ { "Journeyman First Aid", "unavailable", 50, 500 }, { "Heavy Wool Bandage", "unavailable", 115, 1000 } })
assert(Row("Learn Wool Bandage").cols[2].text == "not seen" and not list.route.stuckAt)
assert(Notice().name.text == "Past 100 you need Wool Bandage: check that a trainer teaches it", Notice().name.text)
-- When it stops short even so, both lines show.
Load({ recipes = DROP, target = 151, saved = Mark() })
assert(list.route.stuckAt == 150 and Row("Past 100 you need Wool Bandage: check that a trainer teaches it")
    and Row("Stops at 150: no recipe seen so far goes further"))

-- The route takes no more of them than it needs. Strong Anti-Venom (a manual teaches it; the game
-- names neither) would be orange from 130 where Heavy Wool Bandage is yellow, and cheaper, but
-- Wool and Heavy Wool Bandage reach 150 without it. Same when the game lists none of them.
local VENOM, SAC = 7935, 1475
ITEMS[SAC], ITEMS[6453] = "Small Venom Sac", "Strong Anti-Venom"
local FULL = { [VENOM] = { "Strong Anti-Venom", SAC, 1, 6453 } }
for id, r in pairs(RECIPES) do FULL[id] = r end
for _, sac in ipairs({ 1, 150, 5000 }) do
    for _, unlisted in ipairs({ false, true }) do
        for _, fast in ipairs({ false, true }) do
            Load({ recipes = FULL, unlisted = unlisted, char = { routeFast = fast },
                saved = Mark(),
                ah = { [LINEN_CLOTH] = 100, [WOOL_CLOTH] = 200, [SILK_CLOTH] = 300, [SAC] = sac } })
            Reaches("with Strong Anti-Venom at " .. sac, "Wool Bandage")
            assert(not Row("Learn Strong Anti-Venom") and #list.route.learn == 2, Plan(list.route))
            for _, row in ipairs(Rows()) do assert(not row.name.text:find("Venom"), row.name.text) end
        end
    end
end
-- Nor when nothing else goes on (no other recipe past 130): a manual teaches it, so no trainer is
-- asked for it. A recipe no item teaches joins then, but never as a trainer's.
Load({ recipes = { [LINEN] = RECIPES[LINEN], [HEAVY_LINEN] = RECIPES[HEAVY_LINEN], [VENOM] = { "Strong Anti-Venom", SAC, 1, 6453 } },
    learned = { [LINEN] = true, [HEAVY_LINEN] = true }, skill = 90, ah = { [LINEN_CLOTH] = 100, [SAC] = 10 },
    saved = Mark() })
assert(list.route.stuckAt == 100 and not Row("Learn Strong Anti-Venom"), "learned at 130: no help at 100")
Load({ recipes = FULL, learned = { [HEAVY_LINEN] = true }, skill = 135, target = 150, ah = { [SAC] = 10 },
    saved = Mark() })
assert(list.route.stuckAt == 135 and not Row("Learn Strong Anti-Venom"), Plan(list.route))
Load({ recipes = FULL, learned = { [HEAVY_LINEN] = true }, skill = 135, target = 150, ah = { [WOOL_CLOTH] = 10 }, saved = Mark() })
local heavy = Row("Learn Heavy Wool Bandage")
assert(heavy and heavy.cols[2].text == "not seen" and Notice().name.text == "Past 135 you need Heavy Wool Bandage: check that a trainer teaches it")
assert(not Tip(heavy):find("Trainer fee", 1, true) and Tip(heavy):find("Price, if a trainer teaches it", 1, true), Tip(heavy))

-- 10. A route that reaches its target stays as it was; when a recipe a trainer may teach would
-- save most of its crafts and the chosen route would really use it, one line says so.
for _, fast in ipairs({ false, true }) do
    Load({ target = 100, saved = Mark(), char = { routeFast = fast } })
    assert(Plan(list.route) == "Heavy Linen Bandage 78-100" and not list.route.stuckAt and #list.route.learn == 0)
    assert(Notice().name.text == "Wool Bandage would be faster, if a trainer teaches it", Notice().name.text)
    local before, after = Tip(Notice()):match("about (%d+) crafts instead of (%d+)")
    assert(tonumber(after) == list.route.skillCrafts, Tip(Notice()))
    Visit({ { "Wool Bandage", "available", 80, 0 } })
    assert(Learned(list.route, "Wool Bandage") and list.route.skillCrafts == tonumber(before), "as the line said")
end
-- Wool at 5g: Cheap wouldn't use it, so says nothing; Fast would.
local DEAR = { [LINEN_CLOTH] = 20, [WOOL_CLOTH] = 50000 }
Load({ target = 100, saved = Mark(), ah = DEAR })
assert(not Notice())
Load({ target = 100, saved = Mark(), ah = DEAR, char = { routeFast = true } })
assert(Notice().name.text == "Wool Bandage would be faster, if a trainer teaches it")
-- In the route already (it would stop at 100 without it): that line alone.
Load({ saved = Mark(), ah = DEAR })
assert(Learned(list.route, "Wool Bandage") and Notice().name.text == "Past 100 you need Wool Bandage: check that a trainer teaches it")
Load({ target = 100, ah = { [LINEN_CLOTH] = 20 } })
assert(Notice().name.text == "Wool Bandage has no price yet, so it was left out", Notice().name.text)
-- Not for a material that is never sold, nor when little would be saved.
Load({ target = 100, ah = { [LINEN_CLOTH] = 20 }, bound = { [WOOL_CLOTH] = true } })
assert(not Notice())
Load({ target = 82, saved = Mark() })
assert(not Notice())

-- 11. Nothing to name: the route still says where it stops and what may help.
Load({ recipes = { [LINEN] = RECIPES[LINEN], [HEAVY_LINEN] = RECIPES[HEAVY_LINEN] } })
assert(Notice().name.text == "Stops at 100: a trainer may teach what comes next", Notice().name.text)

-- 12. A trainer names services by what they make (Forever's Mining: "Gold Bar" for Smelt
-- Gold): the fee and skill count for the recipe, and the bar's button learns it.
local BANDAGE = { [LINEN] = RECIPES[LINEN], [HEAVY_LINEN] = RECIPES[HEAVY_LINEN], [HEAVY_WOOL] = RECIPES[HEAVY_WOOL],
    [WOOL] = { "Roll Wool", WOOL_CLOTH, 1, 3530 } } -- makes item 3530, Wool Bandage
Load({ recipes = BANDAGE, skill = 80 })
Visit({ { "Wool Bandage", "available", 80, 250 }, { "Heavy Wool Bandage", "unavailable", 115, 1000 } })
local roll = Learned(list.route, "Roll Wool")
assert(roll and roll.learnCost == 250 and roll.learnAt == 80 and not roll.learnInfo.estimated and not Notice())
local bought
BuyTrainerService = function(i) bought = i end
mock.fire("TRAINER_SHOW")
mock.wait(1)
assert(list.say.text:find("^Learn Roll Wool for"), list.say.text)
list.next.scripts.OnClick(list.next)
assert(bought == 1)
-- Known to the visiting character: it proves the recipe is taught.
Load({ recipes = BANDAGE })
Visit({ { "Wool Bandage", "used", 80, 0 }, { "Heavy Wool Bandage", "unavailable", 115, 1000 } })
assert(Row("Learn Roll Wool").cols[2].text == "trainer" and not Notice())
-- Not when another recipe of the profession has that name: the record is that one's.
BANDAGE[SILK] = { "Wool Bandage", SILK_CLOTH, 1, 6450 }
Load({ recipes = BANDAGE })
Visit({ { "Wool Bandage", "unavailable", 80, 250 } })
assert(not Learned(list.route, "Roll Wool") or Learned(list.route, "Roll Wool").learnInfo.unsure)

print("PASS: trainer recipes nothing has shown join a route that would stop short; it says why it stops")

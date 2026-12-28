-- Run from the addon root: python tools/run-tests.py craft-route-real-recipes
-- Craft Profit's Level route (Modules/CraftProfit.lua) over the client's own recipes
-- (tests/fixtures/craft-recipes.lua), from 1 to 300 in eight professions: it plans only
-- recipes the player can have. No drop, quest or removed recipe passes for a trainer's;
-- cooldowns, dead copies and specializations; what a low-rank trainer's list does to it.
-- The fake client answers as measured on Forever (see craft-route-trainer-recipes.lua). What
-- its trainers teach is made up: the recipes no item teaches, 20 below their yellow skill.
local mock = dofile("tests/mock.lua")
local RECIPES, ITEMS = dofile("tests/fixtures/craft-recipes.lua")
local PROFESSIONS = { [129] = "First Aid", [164] = "Blacksmithing", [165] = "Leatherworking", [171] = "Alchemy",
    [185] = "Cooking", [197] = "Tailoring", [202] = "Engineering", [333] = "Enchanting" }
local SPECS = { [9787] = "Weaponsmith", [9788] = "Armorsmith", [17039] = "Master Swordsmith", [17040] = "Master Hammersmith",
    [17041] = "Master Axesmith", [10656] = "Dragonscale Leatherworking", [10658] = "Elemental Leatherworking",
    [10660] = "Tribal Leatherworking", [20219] = "Gnomish Engineer", [20222] = "Goblin Engineer" }
local MOONCLOTH, IRON_TO_GOLD = 18560, 11479
-- The recipes without an item that only a specialization's trainer teaches (the route audit of
-- 2026-12-23): recipe = specialization. The addon ships no such list, it tells them by what they make.
local SPECIALISTS = {
    [9954] = 9788, [9974] = 9788, -- Truesilver Gauntlets, Truesilver Breastplate
    [10003] = 9787, [10007] = 9787, [10011] = 9787, [10015] = 9787, -- The Shatterer, Phantom Blade, Blight, Truesilver Champion
    [10619] = 10656, [10650] = 10656, [24655] = 10656, -- Dragonscale Gauntlets, Dragonscale Breastplate, Green Dragonscale Gauntlets
    [10630] = 10658, [10632] = 10658, -- Gauntlets of the Sea, Helm of Fire
    [10621] = 10660, -- Wolfshead Helm
    [12715] = 20222, -- Goblin Rocket Fuel Recipe
}
local FEATHERED_BREASTPLATE = 10647 -- looks like one of them, but other trainers teach it too

local itemByName = {}
for id, item in pairs(ITEMS) do itemByName[item[1]] = id end

local CP, list, db, book
-- o: line (the skill line), skill, known (extra spell IDs), spec, cooling (spell = seconds left).
local function Load(o)
    mock.reset()
    Enum = {}
    book = mock.professionsBook()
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
    local prof, skill = PROFESSIONS[o.line], o.skill or 1
    IsPlayerSpell = function(id) return id == o.spec end
    C_Spell = { GetSpellName = function(id) return SPECS[id] end }
    C_Item = {
        GetItemInfo = function(id)
            local item = ITEMS[id]
            if not item then return nil end
            return item[1], nil, item[6], nil, nil, nil, nil, nil, nil, nil, item[2], nil, nil, item[3]
        end,
        GetItemInfoInstant = function(id)
            local item = ITEMS[id] or {}
            return id, nil, nil, nil, 134400, item[7], item[8]
        end,
        GetItemCount = function() return 0 end,
    }
    C_TooltipInfo = { GetItemByID = function(id)
        local item = ITEMS[id]
        local lines = { { leftText = item[1] }, { leftText = ("Requires %s (%d)"):format(prof, item[4]) } }
        if item[5] > 0 then lines[3] = { leftText = "Requires " .. SPECS[item[5]] } end
        return { lines = lines }
    end }
    local byID, learned = {}, {}
    for _, r in ipairs(RECIPES[o.line]) do byID[r[1]], learned[r[1]] = r, r[6] == 1 or nil end
    for _, id in ipairs(o.known or {}) do learned[id] = true end
    C_TradeSkillUI = {
        GetBaseProfessionInfo = function()
            return { professionID = o.line, professionName = prof, skillLevel = skill, maxSkillLevel = math.max(75, skill) }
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
            for i = 7, #r, 2 do slots[#slots + 1] = { reagents = { { itemID = r[i] } }, quantityRequired = r[i + 1] } end
            return { outputItemID = r[3] > 0 and r[3] or nil, quantityMin = r[4], quantityMax = r[4], reagentSlotSchematics = slots }
        end,
        GetCraftableCount = function() return 0 end,
        GetRecipeCooldown = function(id) return o.cooling and o.cooling[id] end,
    }
    GetMoney = function() return 1e9 end
    db = { global = { craftProfit = { enabled = true, route = true } },
        char = { craftProfit = { professions = {}, targets = { [prof] = 300 } } }, factionrealm = {} }
    local function Price(id) local item = ITEMS[id] return item and item[3] == 0 and item[2] > 0 and item[2] * 4 or nil end
    ScarletUI = {
        Timed = function(_, _, fn) return fn end,
        db = db,
        GetWoWVersion = function() return "FOREVER" end,
        HasPriceSource = function() return true end,
        CanMakeShoppingList = function() return false end,
        BuyPrice = function(_, id) return Price(id) end,
        VendorPrice = function() end,
        AuctionPrice = function(_, id) if Price(id) then return Price(id), 0 end end,
        PriceItemID = function(_, name) local id = itemByName[name] return id and Price(id) and id end,
        IndexPriceItemNames = function() end,
        Print = function() end,
    }
    mock.helpers()
    dofile("Modules/CraftProfit.lua")
    dofile("Modules/CraftProfitThresholds.lua")
    dofile("Modules/CraftProfitRecipes.lua")
    CP = ScarletUI.CraftProfit
    CP.BUDGET = math.huge
    ScarletUI:SetupCraftProfit()
    if o.trainer then o.trainer(prof) end
    book.Open()
    mock.fire("TRADE_SKILL_SHOW")
    book.Open()
    mock.wait(1)
    list = book.List()
    assert(#mock.errors == 0, mock.errors[1])
end

-- What a trainer teaches, and its real skill and fee (made up).
local function Taught(id)
    local yellow = not CP.NotTrainers(id) and CP.YellowGrey(id)
    if not yellow then return nil end
    local skill = math.max(1, yellow - 20)
    return skill, math.floor(skill * skill / 4)
end
-- A visit to a trainer that stops at a skill, at the player's skill 1.
local function Trainer(line, upTo)
    return function(prof)
        local services = {}
        for _, r in ipairs(RECIPES[line]) do
            local skill, fee = Taught(r[1])
            if skill and skill <= upTo and r[6] == 0 and not SPECIALISTS[r[1]] then services[#services + 1] = { r[2], skill, fee } end
        end
        IsTradeskillTrainer = function() return true end
        GetNumTrainerServices = function() return #services end
        GetTrainerServiceInfo = function(i) return services[i][1], services[i][2] <= 1 and "available" or "unavailable" end
        GetTrainerServiceSkillReq = function(i) return prof, services[i][2], false end
        GetTrainerServiceCost = function(i) return services[i][3] end
        mock.fire("TRAINER_SHOW")
        mock.wait(1)
        mock.fire("TRAINER_CLOSED")
        mock.wait(1)
    end
end

local function Routes() return { Cheap = list.route.cheapRoute, Fast = list.route.fastRoute } end
local function Plan(route)
    local plan = {}
    for _, s in ipairs(route.steps) do plan[#plan + 1] = ("%s %d-%d x%d"):format(s.recipe.recipe.name, s.from, s.to, s.crafts) end
    return table.concat(plan, ", ")
end
-- A route's cost with the fees the trainers really ask, not the ones the route guessed. A
-- recipe that sells for more than it costs counts as free, as the planner takes it: with these
-- made-up prices Crafted Solid Shot alone would pay for half of Engineering.
local function RealCost(route)
    local cost = 0
    for _, step in ipairs(route.steps) do cost = cost + step.crafts * math.max(0, step.recipe.cost - step.recipe.value) end
    for _, input in ipairs(route.learn) do
        cost = cost + (input.learnInfo.source == "trainer" and select(2, Taught(input.recipe.id)) or input.learnCost)
    end
    return cost
end
-- What the route shows it costs, with the trainers' real fees.
local function InAll(route)
    local cost = route.total
    for _, input in ipairs(route.learn) do
        if input.learnInfo.source == "trainer" then cost = cost + select(2, Taught(input.recipe.id)) - input.learnCost end
    end
    return cost
end

local function Rows()
    local rows = {}
    for _, row in ipairs(list.rows) do if row:IsShown() and row.entry then rows[#rows + 1] = row end end
    return rows
end
local function Row(text)
    for _, row in ipairs(Rows()) do if row.name.text == text then return row end end
end
local function Tip(row)
    row.scripts.OnEnter(row)
    return table.concat(GameTooltip.lines, " / ")
end
local function Uses(route, name)
    for _, s in ipairs(route.steps) do if s.recipe.recipe.name == name then return s end end
end

-- 1. The audit's routes ---------------------------------------------------
-- What the audit of 2026-12-23 found planned as "trainer" (a guess) with no visit.
local NEVER = {}
for name in ([[Wild Leather Vest|Wild Leather Boots|Wild Leather Leggings|Blackfathom Sharpening Stone|Rough Bronze Bracers
|Iron Morningstar|Shining Mithril Pauldrons|Shining Mithril Boots|Thorium Greatsword|Elemental Sharpening Stone|Black Mageweave Vest
|Scarlet Augur's Cuffs|Inferno Gloves|Blue Rocket Cluster|Tinkerbox|Large Blue Rocket Cluster|Conductive Shield Coating]])
    :gsub("\n", ""):gmatch("[^|]+") do NEVER[name] = true end

local none = {} -- [line] = { Cheap = { cost, crafts }, Fast = ... } without a visit
local function Check(line, what)
    local real = {} -- name = the lowest grey of its copies
    for _, r in ipairs(RECIPES[line]) do
        local _, grey = CP.YellowGrey(r[1])
        real[r[2]] = math.min(real[r[2]] or 999, grey or 999)
    end
    for mode, route in pairs(Routes()) do
        local where, crafts = ("%s, %s, %s: %s"):format(PROFESSIONS[line], what, mode, Plan(route)), {}
        assert(not route.stuckAt, where)
        for _, step in ipairs(route.steps) do
            local input = step.recipe
            local id, name, learn = input.recipe.id, input.recipe.name, input.learnInfo
            crafts[id] = (crafts[id] or 0) + step.crafts
            if not input.learned then
                if learn.source == "trainer" then
                    assert(not NEVER[name] and not CP.ITEM_TAUGHT[id], name .. " isn't a trainer's: " .. where)
                end
                assert(input.grey == real[name], "a dead copy of " .. name .. ": " .. where)
                assert(not SPECIALISTS[id] and (not learn.itemID or ITEMS[learn.itemID][5] == 0), name .. " needs a specialization: " .. where)
                assert(not CP.COOLDOWNS[id], "not learned for a craft a day: " .. where)
            end
        end
        for id, hours in pairs(CP.COOLDOWNS) do assert((crafts[id] or 0) <= (hours <= 2 and 2 or 1), where) end
    end
end
for line in pairs(PROFESSIONS) do
    Load({ line = line })
    Check(line, "no visit")
    none[line] = {}
    for mode, route in pairs(Routes()) do none[line][mode] = { RealCost(route), route.skillCrafts } end
    -- A trainer that stops at a low skill: Cheap costs no more than before the visit, and Fast
    -- no more with each craft at what it pays to save one (FAST_CAP). 2%: the fees and skills above that trainer are still guesses.
    for _, upTo in ipairs({ 75, 125, 190 }) do
        Load({ line = line, trainer = Trainer(line, upTo) })
        Check(line, "a trainer up to " .. upTo)
        local cost, was = RealCost(list.route.cheapRoute), none[line].Cheap[1]
        -- Fast stands in for a Cheap that costs more in all: what its steps make for later ones counts there.
        if list.route.cheapRoute == list.route.fastRoute then cost = InAll(list.route.cheapRoute) end
        assert(cost <= was + math.abs(was) * 0.02, ("%s, a trainer up to %d: Cheap costs %d, not %d without the visit")
            :format(PROFESSIONS[line], upTo, cost, was))
        local fast = RealCost(list.route.fastRoute) + CP.FAST_CAP * list.route.fastRoute.skillCrafts
        was = none[line].Fast[1] + CP.FAST_CAP * none[line].Fast[2]
        assert(fast <= was * 1.02, ("%s Fast, a trainer up to %d: %d, not %d"):format(PROFESSIONS[line], upTo, fast, was))
    end
end

-- 2. A trainer's list and the recipes it lacks ------------------------------
-- A list that showed all but one of what it should puts that one in doubt: the route does without.
do
    Load({ line = 164, trainer = Trainer(164, 125) })
    local missing
    for _, input in ipairs(list.route.cheapRoute.learn) do
        if input.learnInfo.source == "trainer" and input.yellow <= 125 then missing = missing or input.recipe.name end
    end
    assert(missing, Plan(list.route))
    Load({ line = 164, trainer = function(prof)
        Trainer(164, 125)(prof)
        db.global.craftProfit.learn[missing] = nil
    end })
    assert(not Uses(list.route.cheapRoute, missing) and not list.route.stuckAt, missing)
end

-- 3. Cooldowns --------------------------------------------------------------
-- Known: used, for what fits without waiting days, and the route says so.
Load({ line = 197, skill = 250, known = { MOONCLOTH } })
for mode, route in pairs(Routes()) do
    local crafts = 0
    for _, s in ipairs(route.steps) do if s.recipe.recipe.id == MOONCLOTH then crafts = crafts + s.crafts end end
    assert(crafts <= 1 and not route.stuckAt, mode .. ": " .. Plan(route))
end
assert(CP.CooldownCrafts(MOONCLOTH) == 1 and CP.CooldownCrafts(MOONCLOTH, true) == 0 and CP.CooldownCrafts(IRON_TO_GOLD) == 2)
assert(CP.CooldownCrafts(3275) == nil, "no cooldown: any number")
Load({ line = 171, skill = 225, known = { IRON_TO_GOLD } })
local iron = Uses(list.route, "Transmute: Iron to Gold")
assert(iron and iron.crafts <= 2, Plan(list.route))
assert(Row("Transmute: Iron to Gold has a 1-hour cooldown"), "a line under the steps says so")
for _, row in ipairs(Rows()) do
    if row.entry.kind == "step" and row.entry.step == iron then assert(Tip(row):find("It has a 1-hour cooldown", 1, true), Tip(row)) end
end
-- Its cooldown runs: one craft less, so the plan doesn't ask for it again after every craft.
Load({ line = 171, skill = 225, known = { IRON_TO_GOLD }, cooling = { [IRON_TO_GOLD] = 1800 } })
iron = Uses(list.route, "Transmute: Iron to Gold")
assert(not iron or iron.crafts <= 1, Plan(list.route))
-- What it makes is bought for the other recipes, never made by the dozen.
Load({ line = 197, skill = 285, known = { MOONCLOTH } })
for _, craft in ipairs(list.route.crafts) do assert(craft.recipe.id ~= MOONCLOTH) end

-- 4. Specializations ----------------------------------------------------------
-- Tribal leatherworkers' patterns join only for one: each route is planned without and with it.
local function Special(spec)
    Load({ line = 165, skill = 265, spec = spec })
    local found = 0
    for _, route in pairs(Routes()) do
        for _, input in ipairs(route.learn) do
            local item = input.learnInfo.itemID
            if item and ITEMS[item][5] > 0 then
                assert(ITEMS[item][5] == spec, input.recipe.name)
                found = found + 1
            end
        end
    end
    return found
end
assert(Special(nil) == 0 and Special(10660) > 0, "a Tribal leatherworker keeps the Tribal patterns")
-- Learned while the game runs: the pattern's item is read again.
Load({ line = 165, skill = 265 })
IsPlayerSpell = function(id) return id == 10660 end
mock.fire("SPELLS_CHANGED")
mock.wait(2)
local tribal = false
for _, route in pairs(Routes()) do
    for _, input in ipairs(route.learn) do tribal = tribal or input.learnInfo.itemID and ITEMS[input.learnInfo.itemID][5] == 10660 end
end
assert(tribal, "the new specialization counts at once")
-- The recipes the route may use, by spell.
local function Candidates()
    local planned
    local Route = CP.Route
    CP.Route = function(skill, target, recipes, ...)
        planned = recipes
        return Route(skill, target, recipes, ...)
    end
    list.tabs[2].scripts.OnClick(list.tabs[2])
    list.tabs[1].scripts.OnClick(list.tabs[1])
    mock.wait(1)
    CP.Route = Route
    local has = {}
    for _, input in ipairs(planned) do has[input.recipe.id] = true end
    return has
end
-- A specialist's recipe without an item, with no trainer's list: left out without the
-- specialization, whatever it costs, and kept with it.
for _, line in ipairs({ 164, 165, 202 }) do
    for _, spec in ipairs({ 0, 9787, 9788, 10656, 10658, 10660, 20219, 20222 }) do
        Load({ line = line, spec = spec })
        local has, kept = Candidates(), 0
        for _, r in ipairs(RECIPES[line]) do
            local needs = SPECIALISTS[r[1]] or r[1] == FEATHERED_BREASTPLATE and 10660
            if needs then
                local priced = true
                for i = 7, #r, 2 do priced = priced and ScarletUI:BuyPrice(r[i]) ~= nil end
                assert(not has[r[1]] or needs == spec, r[2] .. " needs a specialization")
                assert(has[r[1]] or needs ~= spec or not priced, r[2] .. " stays for one who has its specialization")
                if has[r[1]] then kept = kept + 1 end
            end
        end
        local own = spec == 20222 and 202 or spec >= 10656 and spec <= 10660 and 165 or (spec == 9787 or spec == 9788) and 164
        assert((kept > 0) == (own == line), PROFESSIONS[line] .. " " .. spec .. ": " .. kept)
    end
end
-- After another trainer's full list: a specialist's recipe missing from it isn't in doubt, and
-- one that only looks like a specialist's is shown to be everybody's.
Load({ line = 164, spec = 9788, trainer = Trainer(164, 300) })
assert(Candidates()[9954] and not Candidates()[10011], "the armorsmith's own, not the weaponsmith's")
Load({ line = 165, trainer = Trainer(165, 300) })
assert(Candidates()[FEATHERED_BREASTPLATE] and not Candidates()[10650], "a trainer's list shows Feathered Breastplate")
-- A specialist's recipe without an item, on a trainer's list that asks for an ability. The
-- list keeps which specialization it is, and each build asks whether the player has it.
local TRUESILVER_GAUNTLETS = 9954
local function Visit(kind, ability, spec)
    Load({ line = 164, skill = 225, spec = spec, trainer = function()
        IsTradeskillTrainer = function() return true end
        GetNumTrainerServices = function() return 1 end
        GetTrainerServiceInfo = function() return "Truesilver Gauntlets", kind end
        GetTrainerServiceSkillReq = function() return "Blacksmithing", 225, true end
        GetTrainerServiceNumAbilityReq = function() return 1 end
        GetTrainerServiceAbilityReq = function() return ability, spec ~= nil end
        GetTrainerServiceCost = function() return 1 end
        mock.fire("TRAINER_SHOW")
        mock.wait(1)
        mock.fire("TRAINER_CLOSED")
        mock.wait(1)
    end })
end
local function Learn(id)
    IsPlayerSpell = function(spell) return spell == id end
    mock.fire("SPELLS_CHANGED")
    mock.wait(2)
end
Visit("unavailable", "Armorsmith")
assert(db.global.craftProfit.learn["Truesilver Gauntlets"].needs == 9788)
assert(not Candidates()[TRUESILVER_GAUNTLETS], "left out without the specialization")
Learn(9787)
assert(not Candidates()[TRUESILVER_GAUNTLETS], "another specialization doesn't bring it in")
Learn(9788)
assert(Candidates()[TRUESILVER_GAUNTLETS], "learned after the visit: it counts without another one")
Learn(nil)
assert(not Candidates()[TRUESILVER_GAUNTLETS], "given up again: left out")
Visit("unavailable", "Armorsmith", 9788)
assert(Candidates()[TRUESILVER_GAUNTLETS], "one who has it keeps it")
-- One character knows it; the account's other one, without the specialization, can't learn it.
Visit("used", "Armorsmith", 9788)
assert(db.global.craftProfit.trainerKnown["Truesilver Gauntlets"].needs == 9788)
Learn(nil)
assert(not Candidates()[TRUESILVER_GAUNTLETS], "known to another character only: left out")
-- Their trainer may not say that it teaches nobody else: what a specialist saw there still
-- isn't the other character's.
for _, kind in ipairs({ "used", "available" }) do
    Visit(kind, "Journeyman Riding", 9788)
    assert(Candidates()[TRUESILVER_GAUNTLETS], "kept for the specialist")
    Learn(nil)
    assert(not Candidates()[TRUESILVER_GAUNTLETS], "a specialist's trainer showed it (" .. kind .. "): left out")
end
-- An unmet ability that isn't a specialization hides nothing.
Visit("unavailable", "Journeyman Riding")
assert(db.global.craftProfit.learn["Truesilver Gauntlets"].needs == nil)
assert(Candidates()[TRUESILVER_GAUNTLETS], "another ability hides nothing")

-- 5. Known recipes stay, whatever the lists say --------------------------------
-- Every recipe of a profession known: all of them are candidates, item-taught, specialized and old ones too.
do
    local known = {}
    for _, r in ipairs(RECIPES[165]) do known[#known + 1] = r[1] end
    Load({ line = 165, skill = 200, known = known })
    local has = Candidates()
    for _, r in ipairs(RECIPES[165]) do
        local _, grey = CP.YellowGrey(r[1])
        local priced = true
        for i = 7, #r, 2 do priced = priced and ITEMS[r[i]] and ITEMS[r[i]][3] == 0 and ITEMS[r[i]][2] > 0 end
        if grey and grey > 200 and priced then assert(has[r[1]], r[2] .. " is known, so it stays") end
    end
end

-- 6. Ranks -----------------------------------------------------------------------
local function Ranks()
    local ranks = {}
    for _, row in ipairs(Rows()) do if row.entry.kind == "rank" then ranks[#ranks + 1] = row end end
    return ranks
end
Load({ line = 129, skill = 150 })
local ranks = Ranks()
assert(#ranks == 2 and ranks[1].name.text == "Read Expert First Aid - Under Wraps" and ranks[1].cols[2].text == "book", ranks[1].name.text)
assert(ranks[1].cols[4].text == CP.Paid(10000, true), ranks[1].cols[4].text)
assert(Tip(ranks[1]):find("Sold by Deneb Walker", 1, true) and Tip(ranks[1]):find("Needs skill 125", 1, true), Tip(ranks[1]))
assert(ranks[2].name.text == "Quest: Triage (level 35)" and ranks[2].cols[2].text == "quest", ranks[2].name.text)
assert(Tip(ranks[2]):find("Needs skill 225", 1, true) and Tip(ranks[2]):find("Needs character level 35", 1, true), Tip(ranks[2]))
assert(list.say.text == "Buy Expert First Aid - Under Wraps for the next First Aid rank" and list.next.text == "Buy", list.say.text)
assert(list.hint.text:find("^Sold by Deneb Walker"), list.hint.text)
Load({ line = 129, skill = 225 })
assert(list.say.text == "Do the quest Triage for the next First Aid rank", list.say.text)
assert(list.hint.text:find("It needs level 35. See Doctor Gustaf VanHowzen", 1, true), list.hint.text)
Load({ line = 185, skill = 150 })
ranks = Ranks()
assert(ranks[1].name.text == "Read Expert Cookbook" and ranks[2].name.text == "Quest: Clamlette Surprise (level 35)")
-- In the bags: read it.
C_Item.GetItemCount = function(id) return id == 16072 and 1 or 0 end
mock.fire("BAG_UPDATE_DELAYED")
mock.wait(2)
assert(list.say.text == "Read Expert Cookbook for the next Cooking rank" and list.hint.text == "Right-click it in your bags", list.say.text)

-- A trainer names the rank "Journeyman Blacksmith": the button trains it, and its fee is a
-- rank's, not a recipe's. The lists' later rank isn't taken for the next one.
local services, bought = {
    { "Heavy Sharpening Stone", "unavailable", 125, 900 },
    { "Expert Blacksmith", "unavailable", 125, 5000, 20 },
    { "Journeyman Blacksmith", "available", 50, 500, 10 },
}, nil
local function OpenTrainer(step)
    IsTradeskillTrainer = function() return true end
    GetNumTrainerServices = function() return #services end
    GetTrainerServiceInfo = function(i) return services[i][1], services[i][2] end
    GetTrainerServiceSkillReq = function(i) return "Blacksmithing", services[i][3], false end
    GetTrainerServiceLevelReq = function(i) return services[i][5] or 0 end
    GetTrainerServiceCost = function(i) return services[i][4] end
    GetTrainerServiceStepIndex = function() return step end
    BuyTrainerService = function(i) bought = i end
    mock.fire("TRAINER_SHOW")
    mock.wait(2)
end
for _, step in ipairs({ 3, false }) do -- found by its name where the client doesn't say which it is
    bought = nil
    Load({ line = 164, skill = 75 })
    assert(Ranks()[1].name.text == "Train Journeyman Blacksmithing")
    OpenTrainer(step or nil)
    assert(list.say.text == "Train the next Blacksmithing rank for " .. CP.Gold(500), list.say.text)
    list.next.scripts.OnClick(list.next)
    assert(bought == 3)
    local saved = db.global.craftProfit
    assert(saved.ranks.Blacksmithing[50] == 500 and saved.ranks.Blacksmithing[125] == 5000)
    assert(not saved.learn["Journeyman Blacksmith"] and not saved.learn["Expert Blacksmith"] and saved.learn["Heavy Sharpening Stone"])
    assert(Ranks()[1].cols[4].text == CP.Paid(500) and Ranks()[2].cols[4].text == CP.Paid(5000), "the trainer's own fees")
    assert(Tip(Ranks()[2]):find("Needs character level 20", 1, true), Tip(Ranks()[2]))
end
-- Below the level: the row and the bar say which.
UnitLevel = function() return 8 end
services[3][2] = "unavailable"
OpenTrainer(3)
list.next.scripts.OnEnter(list.next)
assert(list.next.action.note == "The next Blacksmithing rank needs level 10", list.next.action.note)
assert(Ranks()[1].name.text == "Train Journeyman Blacksmithing (level 10)", Ranks()[1].name.text)
-- Ranks an older version saved as recipes move over.
Load({ line = 164 })
db.global.craftProfit.learn = { ["Expert Miner"] = { prof = "Mining", skill = 125, cost = 5000 }, ["Expert Goggles"] = { prof = "Engineering", skill = 9, cost = 1 } }
db.global.craftProfit.ranks = nil
local saved = db
assert(CP.IsRankService("Expert Miner", "Mining") and not CP.IsRankService("Expert Goggles", "Engineering"))
assert(CP.IsRankService("Journeyman First Aid", "First Aid") and not CP.IsRankService("Journeyman Campfire", "Cooking"))
assert(CP.IsRankService("Artisan Tailor", "Tailoring", CP.RANKS[300]) and not CP.IsRankService("Artisan Tailor", "Tailoring", CP.RANKS[225]))
CraftProfit_Toggle = nil
dofile("Modules/CraftProfit.lua") -- as after a reload
ScarletUI.db = saved
ScarletUI:SetupCraftProfit()
assert(saved.global.craftProfit.ranks.Mining[125] == 5000 and not saved.global.craftProfit.learn["Expert Miner"])
assert(saved.global.craftProfit.learn["Expert Goggles"], "a recipe stays")

print("PASS: only recipes the player can have: item-taught ones, cooldowns, dead copies, specializations, a low-rank trainer's list, ranks")

-- Run from the addon root: python tools/run-tests.py
-- Craft Profit's level route followed to the end (Modules/CraftProfit.lua): the
-- owner's Alchemy from empty bags to 150, buying what the shopping list says,
-- crafting the first step, rolling skill-ups at the game's odds, planning again
-- from the new skill and bags. What was bought ends up used: the overbuy the
-- owner hit (about 360 Earthroot, 133 Peacebloom, 109 Silverleaf, 28 Firefin left)
-- came from bought material making other recipes look free, so the plan changed
-- after every purchase and left what it had bought over, and from held material
-- never counting toward learning a recipe that would use it.
-- Also: the list shrinks as skill rises; bought stock keeps the plan; after a
-- route change, held material goes first; held Earthroot gets a recipe learned.
ScarletUI = {}
dofile("Modules/Helpers.lua")
dofile("Modules/CraftProfit.lua")
local CP = ScarletUI.CraftProfit

-- Item ids: 765 Silverleaf, 2447 Peacebloom, 2449 Earthroot, 785 Mageroyal,
-- 2450 Briarthorn, 2452 Swiftthistle, 2453 Bruiseweed, 3355 Wild Steelbloom,
-- 3356 Kingsblood, 3357 Liferoot, 3369 Grave Moss, 6358 Oily Blackmouth,
-- 6359 Firefin Snapper, 730 Murloc Eye, 5635 Sharp Claw, 3371 / 3372 vials.
-- Copper each: the owner's Auctionator prices, read 2026-12-20 (vials at a merchant's).
local PRICE = { [765] = 17, [2447] = 62, [2449] = 68, [785] = 50, [2450] = 110, [2452] = 910, [2453] = 83,
    [3355] = 128, [3356] = 217, [3357] = 390, [3369] = 350, [6358] = 100, [6359] = 22, [730] = 39, [5635] = 54,
    [3371] = 4, [3372] = 40 }
local HERBS = { 765, 2447, 2449, 785, 2450, 2452, 2453, 3355, 3356, 3357, 3369, 6358, 6359, 730, 5635 }

-- The owner's Alchemy recipes that turn grey by 170 and use only the items above:
-- names and reagents from their saved scan, yellow and grey from Forever's
-- SkillLineAbility (Modules/CraftProfitThresholds.lua, build 1.60.1.71542), learn
-- skill and fee from their trainer visits where recorded. Not checked in game.
local RECIPES = {}
local function R(name, yellow, grey, reagents, learn)
    local r = { name = name, yellow = yellow, grey = grey, reagents = {}, learned = learn and learn.learned,
        learnAt = learn and learn.learnAt, fee = learn and learn.fee }
    for i, g in ipairs(reagents) do r.reagents[i] = { id = g[1], count = g[2] } end
    RECIPES[#RECIPES + 1] = r
    return r
end
R("Elixir of Minor Force", 10, 15, { { 765, 1 }, { 3371, 1 } }, { learned = true })
R("Minor Arcane Elixir", 10, 15, { { 2447, 1 }, { 3371, 1 } }, { learned = true })
R("Mana Well", 20, 20, { { 2447, 1 }, { 3371, 1 } }, { learnAt = 20, fee = 100 })
R("Elixir of Minor Spirit", 20, 25, { { 2449, 2 }, { 2447, 1 }, { 3371, 1 } })
R("Minor Mageblood Elixir", 30, 35, { { 785, 2 }, { 3371, 1 } })
R("Minor Mender's Potion", 35, 40, { { 785, 2 }, { 2453, 1 }, { 3371, 1 } })
R("Minor Spellblasting Potion", 40, 45, { { 765, 1 }, { 2447, 1 }, { 3371, 1 } })
R("Minor Frenzy Potion", 45, 50, { { 2449, 1 }, { 765, 1 }, { 3371, 1 } })
R("Minor Cleric's Elixir", 50, 55, { { 785, 2 }, { 2453, 1 }, { 3371, 1 } })
R("Elixir of Minor Defense", 55, 95, { { 765, 1 }, { 2447, 1 }, { 3371, 1 } })
R("Elixir of Minor Strength", 55, 95, { { 2449, 1 }, { 765, 1 }, { 3371, 1 } }, { learnAt = 15, fee = 50 })
R("Minor Discolored Healing Potion", 55, 95, { { 3371, 1 }, { 2447, 1 }, { 730, 1 } })
R("Minor Troll's Blood Elixir", 60, 100, { { 2447, 1 }, { 2449, 2 }, { 3371, 1 } }, { learnAt = 15, fee = 50 })
R("Minor Mana Potion", 65, 105, { { 785, 1 }, { 2447, 1 }, { 3371, 1 } }, { learnAt = 25, fee = 100 })
R("Elixir of Lesser Spirit", 70, 75, { { 3355, 2 }, { 785, 1 }, { 3371, 1 } })
R("Minor Rejuvenation Potion", 70, 110, { { 785, 2 }, { 2447, 1 }, { 3371, 1 } }, { learnAt = 40, fee = 150 })
R("Lesser Mageblood Elixir", 80, 85, { { 3356, 3 }, { 3371, 1 } })
R("Blackmouth Oil", 80, 100, { { 6358, 2 }, { 3371, 1 } }, { learnAt = 80, fee = 250 })
R("Elixir of Minor Agility", 80, 120, { { 2452, 1 }, { 765, 1 }, { 3371, 1 } })
local fortitude = R("Elixir of Minor Fortitude", 80, 120, { { 2449, 2 }, { 2447, 1 }, { 3371, 1 } }, { learnAt = 50, fee = 250 })
R("Lesser Mender's Potion", 85, 90, { { 3356, 2 }, { 3357, 2 }, { 3372, 1 } })
R("Lesser Discolored Healing Potion", 85, 125, { { 3371, 1 }, { 2450, 1 }, { 730, 1 } })
R("Lesser Spellblasting Potion", 90, 95, { { 785, 1 }, { 765, 2 }, { 3371, 1 } })
R("Rage Potion", 90, 130, { { 5635, 1 }, { 2450, 1 }, { 3371, 1 } })
R("Swiftness Potion", 90, 130, { { 2452, 1 }, { 2450, 1 }, { 3371, 1 } })
R("Lesser Frenzy Potion", 95, 100, { { 2450, 1 }, { 2449, 2 }, { 3371, 1 } })
R("Elixir of Lesser Intellect", 100, 105, { { 3356, 3 }, { 3372, 1 } })
R("Lesser Cleric's Elixir", 100, 105, { { 3356, 2 }, { 3357, 2 }, { 3372, 1 } })
R("Draught of Tongues", 100, 140, { { 2449, 2 }, { 785, 2 }, { 3371, 1 } })
R("Elixir of Wisdom", 120, 160, { { 785, 1 }, { 2450, 2 }, { 3371, 1 } }, { learnAt = 90, fee = 500 })
R("Lesser Arcane Elixir", 125, 130, { { 3356, 4 }, { 3372, 1 } })
R("Holy Protection Potion", 130, 170, { { 2453, 1 }, { 2452, 1 }, { 3371, 1 } })
R("Fermenter", 140, 140, { { 3372, 1 }, { 3356, 1 }, { 2452, 1 } })
R("Spellblasting Potion", 140, 145, { { 3355, 1 }, { 3369, 1 }, { 3371, 1 } })
R("Fire Oil", 150, 170, { { 6359, 2 }, { 3371, 1 } }, { learnAt = 130, fee = 1000 })

local TARGET = 150

-- The route's inputs as BuildRoute makes them: held material free up to the units
-- held (limits, stock, prices), the rest at its price; products count at nothing.
-- A recipe the trainer hasn't shown (not visited, or never recorded) is planned at
-- its yellow skill for 1s, as Forever's estimates do.
local function Inputs(skill, bags, learned, visited)
    local inputs, stock = {}, {}
    for _, r in ipairs(RECIPES) do
        local learnAt, fee
        if not learned[r] then
            if visited and r.learnAt then learnAt, fee = r.learnAt, r.fee else learnAt, fee = r.yellow, 100 end
        end
        if r.grey > skill and (learnAt or 0) < TARGET then
            local cost, limits, prices = 0, nil, nil
            for _, g in ipairs(r.reagents) do
                local held = bags[g.id] or 0
                if held > 0 then
                    limits, prices = limits or {}, prices or {}
                    limits[g.id], stock[g.id], prices[g.id] = (limits[g.id] or 0) + g.count, held, PRICE[g.id]
                else
                    cost = cost + PRICE[g.id] * g.count
                end
            end
            inputs[#inputs + 1] = { recipe = r, reagents = r.reagents, learned = learned[r] or false,
                yellow = r.yellow, grey = r.grey, cost = cost, value = 0, skillUps = 1, limits = limits,
                prices = prices, learnAt = learnAt, learnCost = fee }
        end
    end
    return inputs, stock
end

local function Plan(skill, max, bags, learned, visited)
    local inputs, stock = Inputs(skill, bags, learned, visited)
    local breaks = {}
    for _, c in ipairs(CP.RankCaps(max, TARGET)) do breaks[c] = true end
    local route = CP.Route(skill, TARGET, inputs, stock, breaks)
    local buys = CP.Shopping(route.steps, function(id) return PRICE[id] end, function() end,
        function(id) return bags[id] or 0 end)
    return route, buys
end

local function Learned()
    local learned = {}
    for _, r in ipairs(RECIPES) do learned[r] = r.learned or nil end
    return learned
end

local function Value(counts)
    local total = 0
    for _, id in ipairs(HERBS) do total = total + math.max(counts[id] or 0, 0) * PRICE[id] end
    return total
end

-- Bought stock keeps the plan: buying the list at 1 and planning again plans the
-- same steps and buys nothing more. (It used to plan Minor Troll's Blood and Minor
-- Mana Potion with the Earthroot and Mageroyal bought for later steps.)
do
    local bags, learned = {}, Learned()
    local route, buys = Plan(1, 75, bags, learned, true)
    assert(#route.steps > 4 and not route.stuckAt, #route.steps)
    for _, e in ipairs(buys) do bags[e.id] = (bags[e.id] or 0) + e.buy end
    local again, more = Plan(1, 75, bags, learned, true)
    assert(#again.steps == #route.steps)
    for i, step in ipairs(route.steps) do
        local s = again.steps[i]
        assert(s.recipe.recipe == step.recipe.recipe and s.from == step.from and s.to == step.to
            and s.crafts == step.crafts, ("step %d: %s %d-%d, was %s %d-%d"):format(i, s.recipe.recipe.name,
            s.from, s.to, step.recipe.recipe.name, step.from, step.to))
    end
    for _, e in ipairs(more) do assert(e.buy == 0, e.id .. ": buy " .. e.buy) end
end

-- Follows the route from start with these bags until TARGET. Each visit buys the
-- whole list, learns what the route learns where the trainer allows it (that
-- visit shows the real skills and fees), and crafts the first step's crafts
-- (as Next action does) at the game's odds. Returns the leftovers, what was
-- bought, and each visit's list: its whole need (had + buy) and its buys.
local function Replay(seed, start, visited, bags)
    local function Roll()
        seed = (seed * 1103515245 + 12345) % 2147483648
        return seed / 2147483648
    end
    local skill, max, learned, bought, lists = start, start < 75 and 75 or 150, Learned(), {}, {}
    bags = bags or {}
    local start = {}
    for id, n in pairs(bags) do start[id] = n end
    for _ = 1, 100 do
        if skill >= TARGET then break end
        if skill >= max then max = max + CP.RANK_STEP end -- trains the next rank
        local route, buys = Plan(skill, max, bags, learned, visited)
        local need, buy = 0, 0
        for _, e in ipairs(buys) do
            need, buy = need + e.held + e.buy, buy + e.buy
            bags[e.id], bought[e.id] = (bags[e.id] or 0) + e.buy, (bought[e.id] or 0) + e.buy
        end
        lists[#lists + 1] = { skill = skill, need = need, buy = buy, stuck = route.stuckAt }
        for _, input in ipairs(route.learn) do
            local r = input.recipe
            if (r.learnAt or r.yellow) <= skill then learned[r], visited = true, true end
        end
        local step = assert(route.steps[1], "stuck at " .. skill)
        local r = step.recipe.recipe
        assert(learned[r], r.name .. " can't be learned at " .. skill)
        for _ = 1, step.crafts do
            local can = skill < max
            for _, g in ipairs(r.reagents) do can = can and (bags[g.id] or 0) >= g.count end
            if not can then break end
            for _, g in ipairs(r.reagents) do bags[g.id] = bags[g.id] - g.count end
            if Roll() < CP.SkillUpChance(skill, r.yellow, r.grey) then skill = skill + 1 end
        end
    end
    assert(skill >= TARGET, "never reached the target: " .. skill)
    return bags, bought, lists, start
end

-- From empty bags at 1 (the trainer's skills known) and at 20 (not yet: the
-- route changes at the first visit), 20 rolls each: what is left is the rounding
-- of each step's crafts up and the luck of the rolls, a few units an herb.
-- Before the fix, from 1: about 16% of what was bought was left (58 Silverleaf,
-- 32 Earthroot); its lists asked for 92 Peacebloom where 30 do.
for _, case in ipairs({ { start = 1, visited = true }, { start = 20, visited = false } }) do
    local leftValue, boughtValue = 0, 0
    for seed = 1, 20 do
        local bags, bought, lists = Replay(seed, case.start, case.visited)
        for _, id in ipairs(HERBS) do
            assert((bags[id] or 0) <= 12, ("from %d, roll %d: %d of item %d left of %d bought"):format(case.start,
                seed, bags[id] or 0, id, bought[id] or 0))
        end
        leftValue, boughtValue = leftValue + Value(bags), boughtValue + Value(bought)
        -- The list shrinks as skill rises: no visit needs more than the one before
        -- (but for a step's crafts rounding up differently, a few units), the last
        -- needs a fraction of the first, and after the first visit it only tops up
        -- what luck took.
        -- (A visit that plans only to where the estimates leave a gap, before the
        -- first trainer visit, isn't compared.)
        local topUp, first = 0, 1
        while lists[first].stuck do first = first + 1 end
        for i = first + 1, #lists do
            assert(lists[i].need <= lists[i - 1].need + 8, ("visit %d at %d needs %d, before %d"):format(i,
                lists[i].skill, lists[i].need, lists[i - 1].need))
            topUp = topUp + lists[i].buy
        end
        assert(lists[#lists].need < lists[first].need / 5, lists[#lists].need .. " of " .. lists[first].need)
        assert(topUp <= lists[first].buy * 0.15 + 30, ("from %d, roll %d: %d topped up after %d"):format(case.start,
            seed, topUp, lists[first].buy))
    end
    assert(leftValue <= boughtValue * 0.05, ("from %d: %.1f%% left"):format(case.start, 100 * leftValue / boughtValue))
end

-- Held material goes first after a route change: bought for Minor Mana Potion (50
-- crafts of Mageroyal and Peacebloom), then a trainer shows a cheaper recipe for the
-- same levels (Minor Rejuvenation at half the price). The held material is used up
-- first; only what the new recipe needs past it is bought, none of the old.
do
    local mana = { name = "Mana", yellow = 120, grey = 160, reagents = { { id = 1, count = 1 }, { id = 2, count = 1 } } }
    local cheap = { name = "Cheap", yellow = 120, grey = 160, reagents = { { id = 3, count = 1 } } }
    local price = { 50, 50, 50 }
    local function Input(r, learned, stock)
        local cost, limits, prices = 0, nil, nil
        for _, g in ipairs(r.reagents) do
            if (stock[g.id] or 0) > 0 then
                limits, prices = limits or {}, prices or {}
                limits[g.id], prices[g.id] = g.count, price[g.id]
            else
                cost = cost + price[g.id] * g.count
            end
        end
        return { recipe = r, reagents = r.reagents, yellow = r.yellow, grey = r.grey, cost = cost, value = 0,
            skillUps = 1, limits = limits, prices = prices, learned = learned, learnAt = 100, learnCost = 0 }
    end
    local stock = { [1] = 50, [2] = 50 }
    local route = CP.Route(100, 160, { Input(mana, true, stock), Input(cheap, true, stock) }, stock)
    local buys = CP.Shopping(route.steps, function(id) return price[id] end, function() end,
        function(id) return stock[id] or 0 end)
    assert(route.steps[1].recipe.recipe == mana and route.steps[1].from == 100 and route.steps[1].crafts == 50)
    for _, e in ipairs(buys) do
        if e.id == 1 or e.id == 2 then assert(e.held == 50 and e.buy == 0, e.id) end
        if e.id == 3 then assert(e.buy > 0) end
    end
end

-- The owner's held Earthroot (425) and Peacebloom (167) at 80: Elixir of Minor
-- Fortitude (2 Earthroot, 1 Peacebloom), not learned, now gets learned for them, and
-- the route buys no more of either. Before, its 250c fee was weighed against the
-- materials' full price, so it was never learned and all 425 stayed in the bags.
do
    local bags = { [2449] = 425, [2447] = 167 }
    local route, buys = Plan(80, 150, bags, Learned(), true)
    local learnsIt = false
    for _, input in ipairs(route.learn) do learnsIt = learnsIt or input.recipe == fortitude end
    assert(learnsIt and route.steps[1].recipe.recipe == fortitude, route.steps[1].recipe.recipe.name)
    for _, e in ipairs(buys) do
        if e.id == 2449 then assert(e.held >= 180 and e.buy == 0, e.held) end
        if e.id == 2447 then assert(e.buy == 0) end
    end
    -- Followed to 150, about half the Earthroot is used: the rest would take dozens of nearly grey crafts.
    local left = Replay(1, 80, true, { [2449] = 425, [2447] = 167 })
    assert(left[2449] <= 250 and left[2447] <= 125, left[2449] .. " Earthroot, " .. left[2447] .. " Peacebloom left")
end

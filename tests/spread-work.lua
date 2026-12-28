-- Run from the addon root: lua tests/spread-work.lua
-- Work made cheaper per frame gives the same results, in the same order, as
-- before: Craft Profit's route (learning a recipe now updates the plan instead
-- of planning again) against the old planner kept below, and the price-name
-- index run a few ms per frame against the old one-pass index. Only recipe sets
-- without held stock: since the overbuy fix, held stock is planned differently
-- from v1.46.2 on purpose (tests/craft-route-replay.lua covers it).
local mock = dofile("tests/mock.lua")
ScarletUI = {}
mock.helpers()
dofile("Modules/CraftProfit.lua")
local CP = ScarletUI.CraftProfit

-- The planner as of v1.46.2, verbatim.
local Old = {}
do
    local CraftProfit = { SkillUpChance = CP.SkillUpChance }
    local BIG = 1e12

    local function PerLevel(r, s)
        if not r.learned and s < r.learnAt then return nil end
        local chance = CraftProfit.SkillUpChance(s, r.yellow, r.grey)
        if chance <= 0 then return nil end
        local ups = s < r.yellow and math.max(r.skillUps or 1, 1) or 1
        return math.max(0, r.cost - r.value) / (chance * ups), chance, ups
    end

    function CraftProfit.Route(skill, target, recipes, stock)
        local function Fits(r, used, crafts)
            for id, n in pairs(r.limits or {}) do
                if (used[id] or 0) + n * crafts > ((stock or {})[id] or 0) + 1e-9 then return false end
            end
            return true
        end
        local function Plan(known)
            local pick, per, stuckAt, used = {}, {}, nil, {}
            for s = skill, target - 1 do
                local best, bestCost, bestChance, bestUps
                for _, r in ipairs(recipes) do
                    if r.learned or known[r] then
                        local spend, chance, ups = PerLevel(r, s)
                        if spend and Fits(r, used, 1 / (chance * ups))
                            and (not best or spend < bestCost or (spend == bestCost and chance > bestChance)) then
                            best, bestCost, bestChance, bestUps = r, spend, chance, ups
                        end
                    end
                end
                for id, n in pairs(best and best.limits or {}) do
                    used[id] = (used[id] or 0) + n / (bestChance * bestUps)
                end
                pick[s], per[s] = best, bestCost or BIG
                if not best then stuckAt = stuckAt or s end
            end
            return pick, per, stuckAt
        end

        local known = {}
        local pick, per, stuckAt = Plan(known)
        while true do -- each pass learns one more recipe, so it ends
            local best, bestSaving
            for _, r in ipairs(recipes) do
                if not r.learned and not known[r] then
                    local saving = -r.learnCost
                    for s = math.max(skill, r.learnAt), target - 1 do
                        local spend = PerLevel(r, s)
                        if spend then saving = saving + math.max(0, per[s] - spend) end
                    end
                    if saving > 0 and (not best or saving > bestSaving) then best, bestSaving = r, saving end
                end
            end
            if not best then break end
            known[best] = true
            pick, per, stuckAt = Plan(known)
        end

        local route = { steps = {}, learn = {}, materials = 0, sales = 0, recipesCost = 0, stuckAt = stuckAt }
        local step, used = nil, {}
        for s = skill, (stuckAt or target) - 1 do
            local r = pick[s]
            local _, chance, ups = PerLevel(r, s)
            if not step or step.recipe ~= r then
                step = { recipe = r, from = s, expected = 0 }
                route.steps[#route.steps + 1] = step
                if not r.learned and not used[r] then
                    used[r] = true
                    route.learn[#route.learn + 1] = r
                    route.recipesCost = route.recipesCost + r.learnCost
                end
            end
            step.to, step.expected = s + 1, step.expected + 1 / (chance * ups)
        end
        for _, s in ipairs(route.steps) do
            s.crafts = math.ceil(s.expected - 1e-9)
            s.cost = s.crafts * (s.recipe.cost - s.recipe.value)
            route.materials = route.materials + s.crafts * s.recipe.cost
            route.sales = route.sales + s.crafts * s.recipe.value
        end
        route.total = route.materials - route.sales + route.recipesCost
        return route
    end
    Old.Route = CraftProfit.Route
end

-- Random recipe sets, with deliberate ties (few costs, shared colour levels).
math.randomseed(7)
local function Recipes(n)
    local list = {}
    for i = 1, n do
        local yellow = 100 + 10 * math.random(0, 12)
        local learned = math.random() < 0.4
        list[i] = {
            name = "r" .. i, yellow = yellow, grey = yellow + 10 * math.random(1, 5),
            cost = 50 * math.random(0, 4), value = 50 * math.random(0, 2), skillUps = math.random(1, 2),
            learned = learned,
            learnAt = not learned and 100 + 10 * math.random(0, 14) or nil,
            learnCost = not learned and 100 * math.random(0, 30) or nil,
        }
    end
    return list
end

local function Same(a, b, where)
    assert(type(a) == type(b), where)
    if type(a) ~= "table" then
        assert(a == b, where .. ": " .. tostring(a) .. " vs " .. tostring(b))
        return
    end
    for k, v in pairs(a) do
        if k == "recipe" then assert(v == b[k], where .. ".recipe") else Same(v, b[k], where .. "." .. tostring(k)) end
    end
    for k in pairs(b) do assert(a[k] ~= nil, where .. "." .. tostring(k) .. " is new") end
end

-- What steps hold on purpose that the old planner's didn't, by name: what each must be, worked
-- out from the old step. Anything else new, or a wrong value here, fails in Same.
local ADDED = {
    -- 28bbfec (the Level route in plain words): whether every craft of the step gives a point.
    sure = function(step)
        for s = step.from, step.to - 1 do
            if CP.SkillUpChance(s, step.recipe.yellow, step.recipe.grey) < 1 then return false end
        end
        return true
    end,
}

local learnedSome = 0
CP.CRAFT_COST = 0 -- the old planner gave a craft's time no cost
for case = 1, 300 do
    local recipes = Recipes(math.random(1, 40))
    local skill = 100 + math.random(0, 150)
    local target = skill + math.random(1, 120)
    local old, new = Old.Route(skill, target, recipes), CP.Route(skill, target, recipes)
    for _, step in ipairs(old.steps) do
        for key, Expected in pairs(ADDED) do step[key] = Expected(step) end
    end
    Same(old.steps, new.steps, "case " .. case .. " steps")
    assert(#old.learn == #new.learn, "case " .. case)
    for i, r in ipairs(old.learn) do assert(new.learn[i] == r, "case " .. case .. " learn order") end
    for _, key in ipairs({ "total", "materials", "sales", "recipesCost", "stuckAt" }) do
        assert(old[key] == new[key], "case " .. case .. " " .. key)
    end
    if #new.learn > 0 then learnedSome = learnedSome + 1 end
end
assert(learnedSome > 30, "the cases should learn recipes: " .. learnedSome)

-- Price-name index ---------------------------------------------------------

-- The index as of v1.46.1, verbatim apart from its state being passed in.
local function OldIndex(state, GetName, database)
    if not state.unnamed and type(database) == "table" then
        state.unnamed = {}
        for key in pairs(database) do
            state.unnamed[#state.unnamed + 1] = tonumber(key)
        end
    end
    local unnamed = state.unnamed
    for i = unnamed and #unnamed or 0, 1, -1 do
        local found = GetName(unnamed[i])
        if found then
            state.byName[found] = unnamed[i]
            unnamed[i] = unnamed[#unnamed]
            unnamed[#unnamed] = nil
        end
    end
end

-- 5000 price IDs plus keys that are not plain IDs; some names shared, some
-- not loaded until the second pass.
local database, names, loadedLater = { ["p:7"] = {}, ["g:1:2"] = {} }, {}, {}
for id = 1, 5000 do
    database[tostring(id)] = {}
    if id % 7 ~= 0 then names[id] = "item " .. (id % 3 == 0 and id or id % 400) end -- many share a name
    if id % 11 == 0 then loadedLater[id] = true end
end
local cacheFilled = false
local function GetName(id)
    if loadedLater[id] and not cacheFilled then return nil end
    return names[id]
end

-- Timers run when the test says (mock.wait); the clock moves 1 ms on each
-- read, so a 2 ms budget stops a step at its second check.
local clock = 0
debugprofilestop = function() clock = clock + 1 return clock end
C_Item = { GetItemNameByID = GetName, GetItemInfo = function() end }
Auctionator = { Database = { db = database } }
ScarletUI = {}
dofile("Modules/Helpers.lua")

local function RunTimers() mock.wait(0) end
local function Done() mock.count("onDone") end

local reference = { byName = {} }
for pass = 1, 2 do
    OldIndex(reference, GetName, database)
    local cost = mock.measure(function()
        assert(ScarletUI:IndexPriceItemNames(Done) == false, "a long pass goes on in later frames")
        assert(ScarletUI:IndexPriceItemNames(Done) == false, "a call during a pass joins it")
        RunTimers()
    end)
    assert(cost.fired.onDone == 2, "each onDone runs once when the pass ends")
    -- The calls' own frame, then more than five more.
    if pass == 1 then assert(#cost.frames > 6, "the first pass is spread over frames: " .. #cost.frames) end
    for name, id in pairs(reference.byName) do
        assert(ScarletUI:PriceItemID(name) == id, ("pass %d: %s is %s, was %s"):format(pass, name,
            tostring(ScarletUI:PriceItemID(name)), id))
    end
    cacheFilled = true
end
-- A tooltip asks for the pass now: a pass under way runs to its end in that
-- call, with every onDone, and its next-frame step then does nothing.
for id = 5001, 9000 do database[tostring(id)], names[id] = {}, "late " .. id end
reference.unnamed = nil -- the old index read the database once; both start over
ScarletUI = {}
dofile("Modules/Helpers.lua")
OldIndex(reference, GetName, database)
local cost = mock.measure(function()
    assert(ScarletUI:IndexPriceItemNames(Done) == false and mock.pending() == 1)
    assert(ScarletUI:IndexPriceItemNames(Done, true) == true)
end)
assert(cost.fired.onDone == 2 and #cost.frames == 1, "the tooltip's call ran the pass to its end")
for name, id in pairs(reference.byName) do assert(ScarletUI:PriceItemID(name) == id, name) end
cost = mock.measure(RunTimers)
assert(cost.fired.onDone == 0 and mock.pending() == 0)

-- A failing onDone reports its error and the next one still runs (a tooltip's
-- redraw waits on it).
assert(ScarletUI:IndexPriceItemNames(function() error("boom") end) == false)
ScarletUI:IndexPriceItemNames(Done)
cost = mock.measure(RunTimers)
assert(cost.fired.onDone == 1 and #mock.errors == 1 and tostring(mock.errors[1]):find("boom"), #mock.errors)

-- Once every ID is named, a pass has nothing to go over: it ends at once and says so.
for id = 1, 5000 do names[id] = names[id] or "item " .. id end
ScarletUI:IndexPriceItemNames()
RunTimers()
assert(ScarletUI:IndexPriceItemNames(function() error("not called") end) == true and mock.pending() == 0)

-- ScarletUI.Pause(ms): a slice stops before a step that would run past it,
-- unless nothing has run yet this slice (a step longer than a slice gets
-- one of its own). On a simulated clock, 3 ms a slice: each step records the
-- slice it ran in.
do
    local slice = 0
    ScarletUI = { Timed = function(_, _, fn) return function(...) slice = slice + 1 return fn(...) end end }
    dofile("Modules/Helpers.lua")
    local sim, realClock = 0, debugprofilestop
    debugprofilestop = function() return sim end
    local ranIn, done = {}, false
    ScarletUI:Spread("test", function()
        for _, ms in ipairs({ 1, 1, 2, 5, 0.5 }) do
            ScarletUI.Pause(ms)
            ranIn[#ranIn + 1] = slice
            sim = sim + ms
        end
    end, function() done = true end)
    mock.wait(0)
    -- Slice 1: 1 + 1, then the 2 would end at 4. Slice 2: the 2, then the 5
    -- would overrun. Slice 3: the 5 alone. Slice 4: the 0.5.
    assert(done and table.concat(ranIn, ",") == "1,1,2,3,4", table.concat(ranIn, ","))
    debugprofilestop = realClock
end

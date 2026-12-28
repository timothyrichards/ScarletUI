-- Craft Profit: lists the recipes that make a profit, or break even while
-- still giving a skill-up, from Auctionator prices. Forever only. It shows as
-- a side tab on the profession window, and nowhere else. Recipe data only
-- exists while a profession window is open, so each scan is cached per
-- character in db.char.craftProfit.
-- Its Level route mode plans the cheapest way to a target skill: which recipes
-- to craft over which skill ranges, including recipes not learned yet (their
-- price from a trainer or merchant seen, else the recipe item's auction price;
-- on Forever, trainer recipes not seen yet count with a guessed skill and fee, a safe one, and
-- only where they pay well, with nothing bought for them yet: CraftProfit.Unseen; what
-- an item teaches never passes for one: Modules/CraftProfitRecipes.lua),
-- the tools and stations the crafts need, mining where nothing smelts (Mining), and a
-- shopping list less what the character holds and what earlier steps make, with spare
-- materials for bad luck (Reserve). What is made counts at what a vendor pays. Once the
-- player bought for a route it stays that route (KeepRoute). A bar over it says the next step,
-- with a button that does it. Money there is always said in words: Paid, never a minus sign.

local CraftProfit = {}
ScarletUI.CraftProfit = CraftProfit

-- A list's rows and a profession scan are each built in a coroutine that runs
-- BUDGET ms a frame and carries on in the next (see RefreshList and StartScan),
-- so a big profession never takes a whole frame. Pause(label) in a loop, and
-- before each client call that may be slow, yields there once the frame's time
-- is up, and returns true after it did; outside a job it does nothing. The label
-- says what runs next, for the slow handler timer (/sui perf).
CraftProfit.BUDGET = 3 -- milliseconds per frame
local function Pause(label) return ScarletUI.Pause(nil, label) end
-- One client call with a Pause before it, so no two slow ones share a slice.
local function Ask(label, fn, ...)
    Pause(label)
    return fn(...)
end

-- Pricing rules with no WoW API calls, so the tests can run them.
CraftProfit.AH_CUT = 0.95
-- ponytail: flat tolerance. A skill-up recipe counts as break-even when it
-- loses less than this share of its reagent cost.
CraftProfit.BREAK_EVEN = 0.10

-- buy(itemID) and sell(itemID) return copper per unit; buy returns nil when unknown.
-- Returns cost, value, profit; cost and profit are nil when a reagent has no price.
function CraftProfit.Evaluate(recipe, buy, sell)
    local cost, missing = 0, nil
    for _, reagent in ipairs(recipe.reagents) do
        local price = buy(reagent.id)
        if price then
            cost = cost + price * reagent.count
        else
            missing = missing or reagent.id
        end
    end
    local value = math.floor((recipe.output and sell(recipe.output) or 0) * recipe.yield)
    if missing then
        return nil, value, nil, missing
    end
    return cost, value, value - cost
end

-- A profit, or break-even while still giving a skill-up.
function CraftProfit.Keep(profit, cost, skillUp)
    if not profit then
        return false
    end
    return profit > 0 or (skillUp and profit >= -cost * CraftProfit.BREAK_EVEN) or false
end

-- Profit for each copper spent, as a percentage; nil without a known, nonzero cost.
function CraftProfit.Return(profit, cost)
    if profit and cost and cost > 0 then
        return profit / cost * 100
    end
end

-- A product is valued from its own price history, not one scan's lowest
-- listing: a reseller's relist or a thin market can put that far above what the
-- item sells for. history maps a scan day to the lowest price seen that day.
CraftProfit.HISTORY_DAYS = 7
CraftProfit.SPIKE = 3 -- today's price this many times the usual one is marked

-- Records a price under its scan day, keeping the day's lowest and the latest HISTORY_DAYS days.
function CraftProfit.Record(history, day, price)
    if not history[day] or price < history[day] then history[day] = price end
    local days = {}
    for d in pairs(history) do days[#days + 1] = d end
    table.sort(days)
    for i = 1, #days - CraftProfit.HISTORY_DAYS do history[days[i]] = nil end
end

-- The local calendar day a price was read on, counted as Auctionator counts its
-- scan days (so its age in days lines up), from its age in days. nil without
-- an age: then the day is unknown.
local zero -- the scan days' day 0 in this clock's time zone, read once
function CraftProfit.ScanDay(now, days)
    zero = zero or time({ year = 2020, month = 1, day = 1, hour = 0 })
    return days and math.floor((now - zero) / 86400) - days
end

-- What to value an item at given today's price: the history's median capped by
-- today's price, so a drop counts at once and a spike doesn't. Also returns the
-- usual (median) price (nil with no history), the number of days, and whether
-- today's price is a spike.
function CraftProfit.Steady(history, today)
    local prices = {}
    for _, price in pairs(history) do prices[#prices + 1] = price end
    table.sort(prices)
    local usual = prices[math.ceil(#prices / 2)] -- the lower middle of an even count
    if not usual then return today, nil, 0, false end
    return math.min(today, usual), usual, #prices, today >= usual * CraftProfit.SPIKE
end

-- The list's sort keys (entry fields) and whether a column's first click sorts lowest first.
CraftProfit.ASCENDING_FIRST = { name = true, cost = true, value = false, profit = false, ret = false }

-- Sorts entries by entry[key]; entries without one go last either way, ties by
-- name, then recipe ID. A merge sort of our own: table.sort can't pause.
function CraftProfit.Sort(entries, key, ascending)
    local function Before(a, b)
        local x, y = a[key], b[key]
        if x ~= y then
            if x == nil or y == nil then return y == nil end
            if ascending then return x < y end
            return x > y
        end
        if a.name ~= b.name then return a.name < b.name end
        return (a.recipe.id or 0) < (b.recipe.id or 0)
    end
    local n, from, to, width = #entries, entries, {}, 1
    while width < n do
        for low = 1, n, 2 * width do
            local middle, high = math.min(low + width, n + 1), math.min(low + 2 * width, n + 1)
            local i, j = low, middle
            for k = low, high - 1 do
                if k % 32 == 0 then Pause("sorting") end
                if i < middle and (j >= high or not Before(from[j], from[i])) then
                    to[k], i = from[i], i + 1
                else
                    to[k], j = from[j], j + 1
                end
            end
        end
        from, to, width = to, from, 2 * width
    end
    if from ~= entries then
        for i = 1, n do entries[i] = from[i] end
    end
end

function CraftProfit.Money(copper)
    if not copper then
        return "?"
    end
    local sign = copper < 0 and "-" or ""
    copper = math.floor(math.abs(copper) + 0.5)
    local gold, silver, rest = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
    if gold > 0 then
        return string.format("%s%d|cffffd700g|r %d|cffc7c7cfs|r", sign, gold, silver)
    elseif silver > 0 then
        return string.format("%s%d|cffc7c7cfs|r %d|cffeda55fc|r", sign, silver, rest)
    end
    return string.format("%s%d|cffeda55fc|r", sign, rest)
end

-- The route's money, in words. Gold: an amount without its sign, in the two largest units
-- that say something ("7g 49s", "45s", "123g"). Paid: "costs 3g 71s" or "earns 20g 46s".
function CraftProfit.Gold(copper)
    copper = math.floor(math.abs(copper) + 0.5)
    if copper >= 1000000 then copper = math.floor(copper / 10000 + 0.5) * 10000 end
    local gold, silver, rest = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
    local parts = {}
    if gold > 0 then parts[1] = gold .. "|cffffd700g|r" end
    if silver > 0 then parts[#parts + 1] = silver .. "|cffc7c7cfs|r" end
    if gold == 0 and (rest > 0 or silver == 0) then parts[#parts + 1] = rest .. "|cffeda55fc|r" end
    return table.concat(parts, " ")
end
function CraftProfit.Paid(copper, about)
    if math.floor(math.abs(copper) + 0.5) == 0 then return "costs nothing" end
    return (copper < 0 and "earns " or "costs ") .. (about and "about " or "") .. CraftProfit.Gold(copper)
end

-- One route against the other in a plain sentence, each { total (below zero: it earns), skillCrafts }:
-- "53 fewer crafts, but you earn 13g 66s less."
function CraftProfit.Compare(this, other)
    local crafts, gold = this.skillCrafts - other.skillCrafts, this.total - other.total
    local count = math.abs(crafts)
    local a = crafts == 0 and "The same number of crafts"
        or ("%d %s %s"):format(count, crafts < 0 and "fewer" or "more", count == 1 and "craft" or "crafts")
    if math.floor(math.abs(gold) + 0.5) == 0 then
        return crafts == 0 and "Both routes are the same." or a .. ", for the same gold."
    end
    local b
    if this.total <= 0 and other.total <= 0 then
        b = ("you earn %s %s"):format(CraftProfit.Gold(gold), gold < 0 and "more" or "less")
    elseif this.total >= 0 and other.total >= 0 then
        b = ("you pay %s %s"):format(CraftProfit.Gold(gold), gold < 0 and "less" or "more")
    else
        b = ("you %s %s instead of %s %s"):format(this.total < 0 and "earn" or "pay", CraftProfit.Gold(this.total),
            other.total < 0 and "earning" or "paying", CraftProfit.Gold(other.total))
    end
    return ("%s, %s %s."):format(a, crafts ~= 0 and (crafts < 0) ~= (gold < 0) and "but" or "and", b)
end

-- What a crafted item is worth: the vendor sell price, or with countAuction the
-- better of that and the auction price after the cut.
function CraftProfit.SaleValue(auction, vendor, countAuction)
    if countAuction then
        return math.max((auction or 0) * CraftProfit.AH_CUT, vendor or 0)
    end
    return vendor or 0
end

-- Level route ------------------------------------------------------------
-- Skill-up odds follow the colours: orange (below yellow) always, then falling
-- in a line to none at grey; green starts halfway from yellow to grey.
function CraftProfit.SkillUpChance(skill, yellow, grey)
    if skill >= grey then return 0 end
    if skill < yellow or grey <= yellow then return 1 end
    return (grey - skill) / (grey - yellow)
end

-- The client tells a recipe's grey level and its colour at the current skill,
-- never its yellow level. Each colour seen narrows b.lo..b.hi, the bounds on yellow.
-- A colour that contradicts the bounds so far is ignored.
function CraftProfit.Observe(b, skill, difficulty, grey)
    local lo, hi = b.lo, b.hi
    if difficulty == "optimal" then
        lo = math.max(lo or 0, skill + 1)
    elseif difficulty == "medium" then
        hi = math.min(hi or skill, skill)
        lo = math.max(lo or 0, 2 * skill - grey + 1)
    elseif difficulty == "easy" then
        hi = math.min(hi or math.huge, 2 * skill - grey)
    end
    if not (lo and hi and lo > hi) then b.lo, b.hi = lo, hi end
end

-- Fallback for a recipe the shipped table lacks (see YellowGrey): the midpoint
-- of what the colours seen allow.
function CraftProfit.Yellow(b, grey, learnAt)
    local hi = math.min(b.hi or grey, grey)
    -- Seen only green: no floor, so take the yellow band as no wider than the green one
    -- rather than reaching down to skill 1 (which would put yellow near hi / 2).
    local floor = b.lo or learnAt or (b.hi and math.max(1, 2 * hi - grey)) or 1
    local lo = math.max(floor, learnAt or 1)
    if lo > hi then return hi end
    return math.floor((lo + hi) / 2)
end

-- A recipe's yellow and grey skill, and whether they are Blizzard's own: from
-- CraftProfit.THRESHOLDS (spell id = yellow * 1000 + grey, generated from the
-- client's SkillLineAbility table by tools/craft-thresholds.py and loaded on
-- Forever only) when it has the recipe; else the scanned grey and Yellow()'s
-- estimate from the colours seen (b), as for a recipe new since the table was built.
-- Returns nil grey when neither knows it.
function CraftProfit.YellowGrey(id, b, scannedGrey, learnAt)
    local packed = CraftProfit.THRESHOLDS and CraftProfit.THRESHOLDS[id]
    if packed then return math.floor(packed / 1000), packed % 1000, true end
    if not scannedGrey then return nil end
    return CraftProfit.Yellow(b or {}, scannedGrey, learnAt), scannedGrey, false
end

-- Two lists from Blizzard's client tables, generated by tools/craft-recipes.py and loaded
-- on Forever only (Modules/CraftProfitRecipes.lua). They only narrow what a recipe the
-- player doesn't know may be: a known one stays usable, and what a trainer listed wins.
--   ITEM_TAUGHT (spell id = true): a recipe item teaches it, so it isn't guessed to be a trainer's.
--   COOLDOWNS (spell id = hours): recipes that can't be crafted again for that long.
-- Whether no trainer can be guessed to teach a recipe: an item does, or it is one of the
-- recipes Forever's client still lists from Season of Discovery, whose spells Blizzard
-- numbered from 400000 on (Forever's own start at 1200000). nil when nothing says so.
function CraftProfit.NotTrainers(id)
    return CraftProfit.ITEM_TAUGHT and CraftProfit.ITEM_TAUGHT[id] or id >= 400000 and id < 600000 or nil
end

-- How many crafts of a recipe a route may plan, given whether its cooldown runs now: nil
-- for any number, else what fits in about two hours, so a route never waits days.
function CraftProfit.CooldownCrafts(id, running)
    local hours = CraftProfit.COOLDOWNS and CraftProfit.COOLDOWNS[id]
    if not hours then return nil end
    return (hours <= 2 and 2 or 1) - (running and 1 or 0), hours
end

-- Hand-kept: how far below its yellow skill nearly every trainer recipe of a profession can
-- be learned, so that a guess is seldom too early: at most one in ten of the trainer recipes of
-- the route audit of 2026-12-23 (real skills against Blizzard's yellow ones) is taught later.
-- Professions not named: 0. Only a guess until a trainer shows the recipe's real skill; nil for a
-- recipe already yellow at skill 1, which tells nothing. Not checked in game.
CraftProfit.TAUGHT_BEFORE_YELLOW = { Tailoring = 5, Enchanting = 20, Cooking = 40 }
function CraftProfit.TrainerSkill(profName, yellow)
    if yellow <= 1 then return nil end
    return math.max(1, yellow - (CraftProfit.TAUGHT_BEFORE_YELLOW[profName] or 0))
end

-- A recipe no trainer has shown may be taught by none the player can find, so a point from it counts
-- as this much dearer when the route picks: one the player knows, was shown or can buy wins while it
-- costs up to a quarter more. No cost or total returned holds it.
CraftProfit.UNSEEN = 1.25

-- What the full lists this character read say about a recipe none of them had, learned at about
-- learnAt: "new" when it read none, "higher" when it needs more than they teach, else "other". Also how many.
-- lists: CharStore("trainerLists")[profession] = { [trainer] = the highest skill on their list }.
function CraftProfit.Unseen(lists, learnAt)
    local count, highest = 0, 0
    for _, skill in pairs(lists or {}) do count, highest = count + 1, math.max(highest, skill) end
    return count == 0 and "new" or learnAt > highest and "higher" or "other", count
end

-- Whether a visit to the player's trainer may still replace a guess: not once their whole list lacks the recipe.
function CraftProfit.TrainerTells(learn)
    return learn.estimated and (learn.unseen or "new") == "new" or false
end

-- What Unseen says in the player's words (learn: LearnInfo's result).
function CraftProfit.NotTaught(learn)
    if learn.unseen == "new" then return "No trainer has shown you this recipe yet" end
    return (learn.visited == 1 and "Your trainer doesn't teach this. " or ("The %d trainers you visited don't teach this. "):format(learn.visited))
        .. (learn.unseen == "higher" and ("A higher trainer does, usually from skill %d"):format(learn.learnAt)
            or "Another trainer may, or none does")
end

-- Whether a recipe source text (C_TradeSkillUI.GetRecipeSourceText) names a
-- trainer: true, false, or nil when it can't be read (none, empty or secret).
-- ponytail: matches the English word "Trainer" at a line's start; other locales read
-- as "not a trainer", so the route leaves those recipes out, as before.
function CraftProfit.SourceIsTrainer(text)
    if type(text) ~= "string" or (issecretvalue and issecretvalue(text)) then return nil end
    text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    if not text:find("%S") then return nil end
    for line in text:gmatch("[^\n]+") do
        if line:match("^%s*Trainer") then return true end
    end
    return false
end

-- The fee of the recorded trainer recipe (records: Store("learn")) of this
-- profession whose skill is nearest learnAt, the dearer on a tie; nil when none
-- is recorded.
function CraftProfit.NearestFee(records, profName, learnAt)
    Pause("trainer fees") -- not in the loop: a visit may add records meanwhile
    local fee, gap
    for _, record in pairs(records) do
        if record.prof == profName and record.skill and record.cost then
            local d = math.abs(record.skill - learnAt)
            if not gap or d < gap or (d == gap and record.cost > fee) then fee, gap = record.cost, d end
        end
    end
    return fee
end

-- Profession ranks: each one a trainer teaches raises the skill cap by RANK_STEP,
-- up to MAX_SKILL (Classic's Apprentice 75 to Artisan 300).
-- ponytail: fixed steps, not read from the game; a client with other caps needs them read.
CraftProfit.RANK_STEP, CraftProfit.MAX_SKILL = 75, 300
-- Each rank by the cap it raises the skill to: its name, and Classic's trainer fee and
-- character level, the last estimates when no trainer visit showed them.
CraftProfit.RANKS = {
    [75] = { name = "Apprentice", fee = 10 }, [150] = { name = "Journeyman", fee = 500, level = 10 },
    [225] = { name = "Expert", fee = 5000, level = 20 }, [300] = { name = "Artisan", fee = 50000, level = 35 },
}
-- Classic's trainers ask no character level for these.
CraftProfit.NO_RANK_LEVEL = { ["First Aid"] = true, Cooking = true, Mining = true }
-- Hand-kept: the ranks no trainer teaches, by profession and cap. skill is what the book or
-- quest asks for, level the character level (none for the books), where an Alliance and a
-- Horde source (Gadgetzan's serves both). The books' names, skill and price are the client's
-- (ItemSparse, build 1.60.1.71542); quest names, the quests' level and skill, and the people
-- are Classic's, as Forever's guides also give them. None of it checked in game.
CraftProfit.RANK_SOURCES = {
    ["First Aid"] = {
        [225] = { book = 16084, name = "Expert First Aid - Under Wraps", skill = 125, fee = 10000,
            where = "Deneb Walker in Stromgarde Keep or Balai Lok'Wein in Brackenwall Village" },
        [300] = { quest = true, name = "Triage", skill = 225, level = 35,
            where = "Doctor Gustaf VanHowzen in Theramore or Doctor Gregory Victor in Hammerfall" },
    },
    Cooking = {
        [225] = { book = 16072, name = "Expert Cookbook", skill = 125, fee = 10000,
            where = "Shandrina in Ashenvale or Wulan in Desolace" },
        [300] = { quest = true, name = "Clamlette Surprise", skill = 225, level = 35,
            where = "Dirge Quikcleave in Gadgetzan" },
    },
}

-- Whether a trainer's service is a rank of the profession: Forever lists "Journeyman
-- Blacksmith" for Blacksmithing, "Expert Miner" for Mining. rank: this one only.
-- ponytail: English rank names; elsewhere only the next rank is known, by
-- GetTrainerServiceStepIndex, or one named as the profession.
function CraftProfit.IsRankService(name, profName, rank)
    if not (name and profName) then return false end
    if name == profName then return true end
    local first, rest = name:match("^(%a+) (.+)$")
    if not first or rest:sub(1, 3) ~= profName:sub(1, 3) then return false end
    for _, r in pairs(CraftProfit.RANKS) do
        if r.name == first then return not rank or r == rank end
    end
    return false
end

-- The route's rows in the order the player does them: each rank at its cap
-- before anything past it, each recipe learned just before its first craft, each tool
-- and station (see FindTools) just before the first step that needs it.
-- route: Route's result plus ranks ({ at = cap }, ascending) and before ({ [step] = { rows } }).
-- Returns { kind = "rank", rank } / { kind = "learn", input } / { kind = "step", step } /
-- { kind = "tool", tool } / { kind = "station", station }.
function CraftProfit.RouteOrder(route)
    local order, ranks, nextRank, pending = {}, route.ranks or {}, 1, {}
    for _, input in ipairs(route.learn) do pending[input] = true end
    local function Ranks(upTo)
        while ranks[nextRank] and ranks[nextRank].at <= upTo do
            order[#order + 1] = { kind = "rank", rank = ranks[nextRank] }
            nextRank = nextRank + 1
        end
    end
    local function Learn(input)
        pending[input] = nil
        order[#order + 1] = { kind = "learn", input = input }
    end
    for _, step in ipairs(route.steps) do
        Ranks(step.from)
        for _, row in ipairs(route.before and route.before[step] or {}) do
            if row.tool and row.tool.input and pending[row.tool.input] then Learn(row.tool.input) end
            order[#order + 1] = row
        end
        if pending[step.recipe] then Learn(step.recipe) end
        order[#order + 1] = { kind = "step", step = step }
    end
    for _, input in ipairs(route.learn) do if pending[input] then Learn(input) end end
    Ranks(math.huge)
    return order
end

-- The rank caps a route from below cap to stop passes: cap, cap + RANK_STEP, ... below stop.
function CraftProfit.RankCaps(cap, stop)
    local caps = {}
    if cap <= 0 then return caps end
    for c = cap, stop - 1, CraftProfit.RANK_STEP do caps[#caps + 1] = c end
    return caps
end

-- Copper per unit of an item: buying it, or crafting it from a learned recipe in
-- byOutput (itemID = { recipes }) when that is cheaper. Returns cost(id) and
-- via(id), the recipe to craft it with (nil: buy it).
-- ponytail: three levels deep; a cycle (A from B from A) prices the inner step by buying.
function CraftProfit.UnitCoster(buy, byOutput)
    local memo, how, busy = {}, {}, {}
    local function cost(id, depth)
        depth = depth or 0
        if memo[id] ~= nil then return memo[id] or nil end
        local best, via = buy(id), nil
        if depth < 3 and not busy[id] then
            busy[id] = true
            for _, recipe in ipairs(byOutput[id] or {}) do
                local total = 0
                for _, reagent in ipairs(recipe.reagents) do
                    local price = cost(reagent.id, depth + 1)
                    if not price then total = nil break end
                    total = total + price * reagent.count
                end
                if total and (recipe.yield or 1) > 0 then
                    total = total / (recipe.yield or 1)
                    if not best or total < best then best, via = total, recipe end
                end
            end
            busy[id] = nil
        end
        memo[id], how[id] = best or false, via
        return best
    end
    return cost, function(id)
        cost(id)
        return how[id]
    end
end

-- The cheapest way from skill to target. Each recipe is
-- { yellow, grey, cost, value, skillUps, learned, learnAt, learnCost }: cost and
-- value per craft in copper; learnAt and learnCost are needed when not learned.
-- Every level takes the recipe with the lowest expected spend for one point,
-- (max(0, cost - value) + a craft's time) / (chance x points): a profitable recipe
-- counts as free, so a slow one never beats a fast one for being profitable. Unlearned
-- recipes are added one at a time while one saves more than it costs to learn.
-- A craft's time is CRAFT_COST, so a few copper never buy dozens of nearly grey crafts.
-- fast counts it as FAST_CAP instead: it takes the fewer crafts as long as each one saved
-- costs no more gold than that, learning fees included. The time is only weighed: no
-- cost or total returned holds it.
-- ponytail: greedy add, not an exact optimum over every set of recipes to learn.
-- Returns { steps = { recipe, from, to, crafts, sure, cost }, learn = { recipes },
-- total, materials, recipesCost, sales, stuckAt }. crafts is the average number the points
-- take, sure whether it is exact (every craft gives a point).
-- A recipe with limits = { [itemID] = per craft } uses held material (stock:
-- itemID = units held), its cost counting none of it, as far as the stock goes,
-- counting every recipe that shares the material. Past that a unit costs
-- prices[itemID] (r.prices) per unit, or, without a price, levels stop picking
-- the recipe. When levels pick, held material is free only as far as a plan with
-- none of it free (each unit at its price) would leave it over (free: itemID =
-- units, worked out when not given): bought for the plan, it keeps the plan as
-- it was, so all of it is used; left over from an earlier plan, it goes first.
-- The steps' costs count all of the stock as free.
-- The learning pass counts a recipe's free material as used up level by level
-- (what the plan's picks leave of it), so a few held units don't make it look
-- free throughout.
-- ponytail: per-step rounding up can ask for a craft or so more than is held.
-- A skill in breaks (skill = true) starts a new step, as at a rank cap.
-- keep: { [skill] = recipe }, what those levels were bought for (see BuildRoute): they stay on
-- it, its learning fee never weighed again, wherever it can still be crafted.
-- mine: ore gives points too (Mining), so levels no recipe covers become a step of MINE,
-- without crafts or cost, and the route goes on after it; mineAt is where the first starts.
-- Both in copper, from the route audit of 2026-12-23 (its 7,371 auction prices of that day):
-- at 50c First Aid drops from 593 to 413 crafts for 0.2g and Cooking from 515 to 357 for 0.3g.
CraftProfit.CRAFT_COST = 50
CraftProfit.FAST_CAP = 10000
local BIG = 1e12
local NONE = {} -- for a recipe without limits: never written
-- The recipe of a step that is mining ore, not a craft.
local MINE = { mine = true, learned = true, cost = 0, value = 0, reagents = NONE, recipe = { id = 0, name = "Mine ore", reagents = NONE } }

-- What a point from a recipe costs at a skill, a craft's time (copper) counted; nil when
-- it gives none there. cost: what a craft costs, when not the recipe's own. unseen (no trainer has
-- shown the recipe): it counts as dearer (UNSEEN).
local function PerLevel(r, s, time, cost)
    if not r.learned and s < r.learnAt then return nil end
    local chance = CraftProfit.SkillUpChance(s, r.yellow, r.grey)
    if chance <= 0 then return nil end
    local ups = s < r.yellow and math.max(r.skillUps or 1, 1) or 1
    return (math.max(0, (cost or r.cost) - r.value) + time) * (r.unseen and CraftProfit.UNSEEN or 1) / (chance * ups), chance, ups
end

local function CraftTime(fast) return fast and CraftProfit.FAST_CAP or CraftProfit.CRAFT_COST end

-- Whether a pick beats another: true, false, or nil for a tie. Lower spend, then higher chance.
local function Better(spend, chance, bSpend, bChance)
    if spend ~= bSpend then return spend < bSpend end
    if chance ~= bChance then return chance > bChance end
    return nil
end

function CraftProfit.Route(skill, target, recipes, stock, breaks, fast, mine, free, keep)
    local time = CraftTime(fast)
    keep = keep or NONE
    local locked = {} -- the kept recipes still to learn
    for s = skill, target - 1 do
        local r = keep[s]
        if r and not r.learned and PerLevel(r, s, time) then locked[r] = true end
    end
    -- Whether a level is kept for another recipe than this one.
    local function Taken(s, r)
        return keep[s] and keep[s] ~= r and PerLevel(keep[s], s, time) ~= nil
    end
    if not free then
        free = {}
        if stock and next(stock) then
            local need = {}
            for _, step in ipairs(CraftProfit.Route(skill, target, recipes, stock, breaks, fast, mine, {}, keep).steps) do
                for id, n in pairs(step.recipe.limits or NONE) do need[id] = (need[id] or 0) + n * step.crafts end
            end
            for id, held in pairs(stock) do free[id] = math.max(0, held - (need[id] or 0)) end
        end
    end
    -- What these crafts pay for limited material past what is left of have, or nil
    -- when some of it is past that and has no price.
    local function Overflow(r, used, crafts, have)
        local extra = 0
        for id, n in pairs(r.limits or NONE) do
            local over = (used[id] or 0) + n * crafts - (have[id] or 0)
            if over > 1e-9 then
                local price = r.prices and r.prices[id]
                if not price then return nil end
                extra = extra + math.min(over, n * crafts) * price
            end
        end
        return extra
    end
    -- PerLevel for a craft that pays for some limited material (Overflow's sum for one point).
    local function Paying(r, s, extra, chance, ups)
        return (PerLevel(r, s, time, r.cost + extra * chance * ups))
    end
    local function Plan(known)
        local pick, per, stuckAt, used = {}, {}, nil, {}
        for s = skill, target - 1 do
            Pause("route planning")
            local best, bestCost, bestChance, bestUps
            local function Consider(r)
                if r.learned or known[r] then
                    local spend, chance, ups = PerLevel(r, s, time)
                    local extra = spend and Overflow(r, used, 1 / (chance * ups), free)
                    if extra and extra > 0 then spend = Paying(r, s, extra, chance, ups) end
                    if extra and (not best or Better(spend, chance, bestCost, bestChance)) then
                        best, bestCost, bestChance, bestUps = r, spend, chance, ups
                    end
                end
            end
            if keep[s] then Consider(keep[s]) end
            for i, r in ipairs(best and NONE or recipes) do
                if i % 64 == 0 then Pause("route planning") end
                Consider(r)
            end
            for id, n in pairs(best and best.limits or NONE) do
                used[id] = (used[id] or 0) + n / (bestChance * bestUps)
            end
            pick[s], per[s] = best, bestCost or BIG
            if not best then stuckAt = stuckAt or s end
        end
        return pick, per, stuckAt, used
    end

    -- Without limits each level's pick stands alone (Plan's: the lowest spend,
    -- then the highest chance, then the first in `recipes`), so learning a
    -- recipe only offers it to each level instead of planning again. With
    -- limits a level's pick depends on what earlier levels used: plan again.
    local limited = false
    for _, r in ipairs(recipes) do limited = limited or (r.limits and next(r.limits) ~= nil) end
    local order, pick, per, chanceAt, stuckAt = {}, {}, {}, {}, nil
    local function Offer(r)
        Pause("route planning")
        for s = skill, target - 1 do
            local spend, chance = PerLevel(r, s, time)
            local cur = pick[s]
            local better = spend and cur and Better(spend, chance, per[s], chanceAt[s])
            if spend and (not cur or better or (better == nil and order[r] < order[cur])) and not Taken(s, r) then
                pick[s], per[s], chanceAt[s] = r, spend, chance
            end
        end
    end

    local known, used
    local function Total()
        local total = 0
        for s = skill, target - 1 do total = total + per[s] end
        return total
    end
    -- Picks what to learn, leaving one recipe out (without), and plans with it.
    local function Solve(without)
        known, used, stuckAt = {}, {}, nil
        for r in pairs(locked) do known[r] = true end
        pick, per, chanceAt = {}, {}, {}
        if limited then
            pick, per, stuckAt, used = Plan(known)
        else
            for i, r in ipairs(recipes) do order[r] = i end
            for s = skill, target - 1 do per[s] = BIG end
            for _, r in ipairs(recipes) do
                if r.learned or known[r] then Offer(r) end
            end
        end
        local mine, left = {}, {}
        while true do -- each pass learns one more recipe, so it ends
            local best, bestSaving
            for _, r in ipairs(recipes) do
                if not r.learned and not known[r] and r ~= without then
                    Pause("route planning")
                    local saving = -r.learnCost
                    for id in pairs(mine) do mine[id] = nil end
                    for id, n in pairs(free) do left[id] = n - (used[id] or 0) end
                    for s = math.max(skill, r.learnAt), target - 1 do
                        local spend, chance, ups = PerLevel(r, s, time)
                        if spend and not Taken(s, r) then
                            local extra = Overflow(r, mine, 1 / (chance * ups), left)
                            spend = extra and Paying(r, s, extra, chance, ups)
                            if spend and spend < per[s] then
                                saving = saving + per[s] - spend
                                for id, n in pairs(r.limits or NONE) do mine[id] = (mine[id] or 0) + n / (chance * ups) end
                            end
                        end
                    end
                    if saving > 0 and (not best or saving > bestSaving) then best, bestSaving = r, saving end
                end
            end
            if not best then break end
            known[best] = true
            if limited then pick, per, stuckAt, used = Plan(known) else Offer(best) end
        end
        -- A recipe added early can save less than its fee once later ones are
        -- known (they cover its levels nearly as cheaply), so drop it again. Else the
        -- plan learns it now and drops it once a later recipe is learned, leaving
        -- what was bought for it over.
        local dropping = true
        while dropping do -- each pass drops one recipe or stops
            dropping = false
            local before, kept = Total(), { pick, per, chanceAt, stuckAt, used }
            for _, r in ipairs(recipes) do
                if known[r] and not locked[r] then
                    Pause("route planning")
                    known[r] = nil
                    if limited then
                        pick, per, stuckAt, used = Plan(known)
                    else
                        pick, per, chanceAt = {}, {}, {}
                        for s = skill, target - 1 do per[s] = BIG end
                        for _, o in ipairs(recipes) do
                            if o.learned or known[o] then Offer(o) end
                        end
                    end
                    if Total() - before < r.learnCost then dropping = true break end
                    known[r] = true
                    pick, per, chanceAt, stuckAt, used = unpack(kept, 1, 5)
                end
            end
        end
    end
    Solve()
    -- A dear recipe learned early can keep cheaper ones from being worth learning,
    -- so the dearest one is tried without, as long as that makes the whole plan cheaper.
    -- ponytail: only a fee that is a tenth of the plan or more, and only the dearest.
    while true do
        local total, dearest = Total(), nil
        for _, r in ipairs(recipes) do
            if known[r] then
                total = total + r.learnCost
                if not locked[r] and (not dearest or r.learnCost > dearest.learnCost) then dearest = r end
            end
        end
        if not dearest or total >= BIG or dearest.learnCost < total / 10 then break end
        local kept = { pick, per, chanceAt, stuckAt, used, known }
        Solve(dearest)
        local now = Total()
        for r in pairs(known) do now = now + r.learnCost end
        if now >= total - 1e-6 then
            pick, per, chanceAt, stuckAt, used, known = unpack(kept, 1, 6)
            break
        end
    end
    if not limited then
        for s = skill, target - 1 do
            if not pick[s] then stuckAt = s break end
        end
    end

    local route = { steps = {}, learn = {}, materials = 0, sales = 0, recipesCost = 0, skillCrafts = 0,
        stuckAt = not mine and stuckAt or nil, mineAt = mine and stuckAt or nil }
    local step, used, spent = nil, {}, {}
    for s = skill, (route.stuckAt or target) - 1 do
        Pause("route planning")
        local r = pick[s] or MINE
        local _, chance, ups = nil, math.huge, 1
        if r ~= MINE then _, chance, ups = PerLevel(r, s, time) end
        if not step or step.recipe ~= r or (breaks and breaks[s]) then
            step = { recipe = r, from = s, expected = 0, extra = 0, sure = true }
            route.steps[#route.steps + 1] = step
            if not r.learned and not used[r] then
                used[r] = true
                route.learn[#route.learn + 1] = r
                route.recipesCost = route.recipesCost + r.learnCost
            end
        end
        step.to, step.expected = s + 1, step.expected + 1 / (chance * ups)
        if chance < 1 then step.sure = false end
        -- The steps' costs pay only for material past the whole stock.
        step.extra = step.extra + (Overflow(r, spent, 1 / (chance * ups), stock or NONE) or 0)
        for id, n in pairs(r.limits or NONE) do spent[id] = (spent[id] or 0) + n / (chance * ups) end
    end
    for _, s in ipairs(route.steps) do
        s.crafts = math.ceil(s.expected - 1e-9)
        -- Material bought past the stock, scaled up with the rounded-up crafts.
        local extra = s.extra > 0 and s.extra * s.crafts / s.expected or 0
        s.extra = nil
        s.cost = s.crafts * (s.recipe.cost - s.recipe.value) + extra
        route.skillCrafts = route.skillCrafts + s.crafts
        route.materials = route.materials + s.crafts * s.recipe.cost + extra
        route.sales = route.sales + s.crafts * s.recipe.value
    end
    route.total = route.materials - route.sales + route.recipesCost
    return route
end

-- How many spare materials the steps need so that they are enough ENOUGH of the time: { [item] =
-- count over what the average crafts take }. Played out: each of RUNS runs rolls every craft at
-- its skill-up chance, and an item counts what it took over all steps, so those that share it
-- share its spares. All items go up to the same rank among the runs, the lowest at which enough
-- runs had everything. Steps where every craft gives a point need none. held and via: as in
-- Shopping; a bolt a step taught the player to make counts as its cloth.
-- The rolls hang on the run and the skill alone, so the answer hardly moves from craft to craft.
-- ENOUGH is over nine in ten: RUNS runs only tell it to a few in a hundred. again: these ran
-- out once already, so the second trip buys ENOUGH_AGAIN: by then few levels are left to buy for.
CraftProfit.RUNS, CraftProfit.ENOUGH, CraftProfit.ENOUGH_AGAIN = 200, 0.96, 0.99
function CraftProfit.Reserve(steps, via, held, again)
    local wanted = CraftProfit.RUNS * (again and CraftProfit.ENOUGH_AGAIN or CraftProfit.ENOUGH)
    local runs, sure, risky, used = CraftProfit.RUNS, {}, {}, {}
    for i, step in ipairs(steps) do
        local r, count, rolls = step.recipe, 0, {}
        for _, reagent in ipairs(r.reagents) do used[reagent.id] = true end
        for s = step.from, step.to - 1 do
            local chance = r.mine and 1 or CraftProfit.SkillUpChance(s, r.yellow, r.grey)
            if r.mine then -- no crafts
            elseif chance < 1 and chance > 0 then
                rolls[#rolls + 1] = { s = s, miss = math.log(1 - chance) }
            else
                count = count + 1 / (s < r.yellow and math.max(r.skillUps or 1, 1) or 1)
            end
        end
        sure[i], risky[i], risky.any = count, rolls, risky.any or rolls[1] ~= nil
    end
    local reserve = {}
    if not risky.any then return reserve end

    local stock, need, made = {}, {}, {}
    local function Take(id, n, depth)
        local recipe = depth < 3 and (via(id) or made[id])
        local have = stock[id] or recipe and held(id) or 0
        local take = math.min(have, n)
        stock[id], n = have - take, n - take
        if n <= 0 then return end
        if not recipe then
            need[id] = (need[id] or 0) + n
            return
        end
        local yield = recipe.yield or 1
        local times = math.ceil(n / yield - 1e-9)
        stock[id] = stock[id] + times * yield - n
        for _, reagent in ipairs(recipe.reagents) do Take(reagent.id, reagent.count * times, depth + 1) end
    end
    local function Play(Crafts)
        for id in pairs(stock) do stock[id] = nil end
        for id in pairs(made) do made[id] = nil end
        for id in pairs(need) do need[id] = 0 end
        for i, step in ipairs(steps) do
            local r, crafts = step.recipe, Crafts(i, step)
            -- A recipe no trainer has shown waits: nothing is bought for it, and it gets what the others leave (see Shopping).
            for _, reagent in ipairs(r.unseen and NONE or r.reagents) do Take(reagent.id, reagent.count * crafts, 0) end
            if r.output and used[r.output] then
                stock[r.output] = (stock[r.output] or held(r.output) or 0) + math.floor(crafts * (r.yield or 1))
                made[r.output] = not r.unseen and r or nil
            end
        end
    end
    Play(function(_, step) return step.crafts end)
    local usual, took = {}, {}
    for id, n in pairs(need) do usual[id] = n end
    for run = 1, runs do
        Pause("spare materials")
        Play(function(i)
            local crafts = sure[i]
            for _, roll in ipairs(risky[i]) do
                local x = (run * 1009 + roll.s) * 48271 % 2147483647
                x = x * 48271 % 2147483647 * 48271 % 2147483647
                crafts = crafts + math.max(1, math.ceil(math.log(x / 2147483647) / roll.miss))
            end
            return math.ceil(crafts - 1e-9)
        end)
        for id, n in pairs(need) do
            took[id] = took[id] or {}
            took[id][run] = n
        end
    end
    local ranked = {}
    for id, list in pairs(took) do
        ranked[id] = {}
        for run = 1, runs do
            if run % 50 == 1 then Pause("spare materials") end
            list[run] = list[run] or 0 -- an item only a later run needed
            ranked[id][run] = list[run]
        end
        Pause("spare materials")
        table.sort(ranked[id])
    end
    local low, high = 1, runs
    while low < high do
        local rank, enough = math.floor((low + high) / 2), 0
        for run = 1, runs do
            if run % 50 == 1 then Pause("spare materials") end
            local all = true
            for id, list in pairs(took) do all = all and list[run] <= ranked[id][rank] end
            if all then enough = enough + 1 end
        end
        if enough >= wanted then high = rank else low = rank + 1 end
    end
    for id, list in pairs(ranked) do
        local n = math.ceil(list[low] - (usual[id] or 0) - 1e-9)
        if n > 0 then reserve[id] = n end
    end
    return reserve
end

-- What to buy for the steps: each step needs crafts x reagents. Held items go
-- first (held(id) is the count in bags and bank), then what earlier steps made, then an
-- intermediate is crafted when via(id) names a recipe (UnitCoster found it cheaper), else bought.
-- tools(recipe, step, Left, by), when given, names what a craft needs first (see FindTools), each
-- { reagents, output (made from them), item (else bought) }; Left(id) is what is left of an item by
-- then, and by is the step or tool the craft is for.
-- reserve: the spare materials to have besides (see Reserve), held ones first. With stocked, the
-- player bought them once: then used ones are only bought again when the steps' own need is short. had
-- ([item] = true), when given, is all they were bought of: other items are new, and each counts by itself.
-- A step or tool whose recipe no trainer has shown (unseen) waits: what it still needs isn't to be
-- bought yet, and what the player holds goes to the other steps first.
-- Returns buys = { { id, held, made, buy, spare, buySpare, price, cost } } in first-needed order
-- (made: by earlier steps; held and buy count the spare ones, buySpare of them still to buy; price
-- per unit and cost nil when unpriced), crafts = { { recipe, count } },
-- spend, the priced buys' total, and reused = { { id, count, by } }: products an earlier step
-- made, and the step or tool that uses them. Then whether the steps' own need is short, what of
-- spend is for spares, and what is bought for each step or tool: { [step or tool] = copper }. Last
-- what waits, as { { id, count, cost } }, and the priced ones' total, less what only the spares' holding on
-- to held material adds: spares are in no sum but spend.
function CraftProfit.Shopping(steps, buy, via, held, tools, reserve, stocked, had)
    local left, made, buys, byID, crafts, craftsByRecipe, reused, paid = {}, {}, {}, {}, {}, {}, {}, {}
    local function Left(id)
        if left[id] == nil then left[id] = held(id) or 0 end
        return left[id] + (made[id] or 0)
    end
    local function Entry(id)
        Left(id)
        local entry = byID[id]
        if not entry then
            entry = { id = id, held = 0, made = 0, buy = 0, spare = 0, buySpare = 0, later = 0, heldLater = 0, displaced = 0 }
            byID[id] = entry
            buys[#buys + 1] = entry
        end
        return entry
    end
    -- What the steps that don't wait take of what is held and of what earlier steps made, by item: played
    -- out on its own first, so a step that waits leaves it alone, crafted materials too.
    -- ponytail: without their tools' materials (what those lack is handed back below), and a step that waits also leaves
    -- alone what a later step will make in time, so what waits can be a little too much, never what is to be bought.
    local own, waiting = {}, false
    for _, step in ipairs(steps) do waiting = waiting or step.recipe.unseen end
    if waiting then
        local has = {}
        local function Has(id)
            if not has[id] then has[id], own[id] = { held = held(id) or 0, made = 0 }, { held = 0, made = 0 } end
            return has[id]
        end
        local function Take(id, n, depth)
            local stock = Has(id)
            for _, pile in ipairs({ "held", "made" }) do
                local take = math.min(stock[pile], n)
                stock[pile], own[id][pile], n = stock[pile] - take, own[id][pile] + take, n - take
            end
            local recipe = n > 0 and depth < 3 and via(id)
            if not recipe then return end
            local times = math.ceil(n / (recipe.yield or 1) - 1e-9)
            stock.held = stock.held + times * (recipe.yield or 1) - n
            for _, reagent in ipairs(recipe.reagents) do Take(reagent.id, reagent.count * times, depth + 1) end
        end
        for _, step in ipairs(steps) do
            Pause("shopping list")
            local r = step.recipe
            for _, reagent in ipairs(r.unseen and NONE or r.reagents) do Take(reagent.id, reagent.count * step.crafts, 0) end
            if r.output then
                local stock = Has(r.output)
                stock.made = stock.made + math.floor(step.crafts * (r.yield or 1))
            end
        end
    end
    -- How much of n a step may take from a pile that holds have.
    local function Share(id, pile, have, n, waits)
        local mine = own[id]
        if waits then return math.min(math.max(have - (mine and mine[pile] or 0), 0), n) end
        local take = math.min(have, n)
        if mine then mine[pile] = math.max(mine[pile] - take, 0) end
        return take
    end
    local Craft
    local function Need(id, n, depth, step, by)
        local entry, waits = Entry(id), step.recipe.unseen or by.input and by.input.unseen
        local take = Share(id, "held", left[id], n, waits)
        local pile = waits and "heldLater" or "held"
        left[id], entry[pile], n = left[id] - take, entry[pile] + take, n - take
        take = Share(id, "made", made[id] or 0, n, waits)
        if take > 0 then
            made[id], entry.made, n = made[id] - take, entry.made + (waits and 0 or take), n - take
            reused[#reused + 1] = { id = id, count = take, by = by }
        end
        if n <= 0 then return end
        local recipe = depth < 3 and via(id)
        if recipe then
            local times = math.ceil(n / (recipe.yield or 1) - 1e-9)
            left[id] = left[id] + times * (recipe.yield or 1) - n -- spare output serves later needs
            local craft = craftsByRecipe[recipe]
            if not craft and not waits then
                craft = { recipe = recipe, count = 0 }
                craftsByRecipe[recipe] = craft
                crafts[#crafts + 1] = craft
            end
            if not waits then craft.count = craft.count + times end
            Craft(recipe, times, depth + 1, step, by)
        else
            pile = waits and "later" or "buy"
            entry[pile] = entry[pile] + n
            paid[by] = (paid[by] or 0) + n * (buy(id) or 0)
        end
    end
    function Craft(recipe, times, depth, step, by)
        for _, tool in ipairs(tools and tools(recipe, step, Left, by) or NONE) do
            for _, reagent in ipairs(tool.reagents) do Need(reagent.id, reagent.count, depth + 1, step, tool) end
            if tool.output then
                made[tool.output] = (made[tool.output] or 0) + 1
            elseif tool.item then
                Need(tool.item, 1, 3, step, tool)
            end
        end
        for _, reagent in ipairs(recipe.reagents) do Need(reagent.id, reagent.count * times, depth, step, by) end
    end
    for _, step in ipairs(steps) do
        Pause("shopping list")
        local recipe = step.recipe
        Craft(recipe, step.crafts, 0, step, step)
        if recipe.output then
            made[recipe.output] = (made[recipe.output] or 0) + math.floor(step.crafts * (recipe.yield or 1))
        end
    end
    local short, spares = false, {}
    for _, entry in ipairs(buys) do
        local first = math.min(entry.buy, entry.heldLater)
        entry.buy, entry.later, entry.held, entry.heldLater = entry.buy - first, entry.later + first, entry.held + first, entry.heldLater - first
        short = short or entry.buy > 0
    end
    for id in pairs(reserve or NONE) do spares[#spares + 1] = id end
    table.sort(spares)
    for _, id in ipairs(spares) do
        local entry, n = Entry(id), reserve[id]
        local take = math.min(left[id], n)
        left[id], entry.held = left[id] - take, entry.held + take
        local first = math.min(entry.heldLater, n - take) -- before what waits, like the steps' own need
        entry.heldLater, entry.later, entry.held, take = entry.heldLater - first, entry.later + first, entry.held + first, take + first
        entry.displaced = first
        local bought = stocked and not short
        if stocked and had then bought = had[id] and entry.buy == 0 end
        if bought or not buy(id) then n = take end -- without a price nobody sells it
        entry.spare, entry.buySpare, entry.buy = n, n - take, entry.buy + n - take
    end
    local spend, spareSpend, list, later, laterSpend = 0, 0, {}, {}, 0
    for _, entry in ipairs(buys) do
        Pause("shopping list")
        if entry.buy > 0 then
            local price = buy(entry.id)
            entry.price, entry.cost = price, price and math.floor(price * entry.buy + 0.5)
            spend, spareSpend = spend + (entry.cost or 0), spareSpend + (price or 0) * entry.buySpare
        end
        if entry.buy > 0 or entry.held > 0 then list[#list + 1] = entry end
        if entry.later > 0 then
            local price = buy(entry.id)
            later[#later + 1] = { id = entry.id, count = entry.later, cost = price and price * entry.later }
            laterSpend = laterSpend + (price or 0) * (entry.later - entry.displaced)
        end
    end
    return list, crafts, spend, reused, short, spareSpend, paid, later, laterSpend
end

local ICON = "Interface\\Icons\\INV_Misc_Coin_01"
local ROW_H = 18
local COLUMNS = { -200, -130, -60, -4 } -- right edges of Cost, Value, Profit, Return, from the row's right edge
-- The same for the route's Skill, Crafts and Gold (the first column stays empty): room for "have 1234",
-- "buy 1234 (123 spare)" and "costs about 12g 45s".
CraftProfit.ROUTE_COLUMNS = { -306, -246, -122, -4 }
local SORT_KEYS = { "name", "cost", "value", "profit", "ret" } -- by header: Recipe, then COLUMNS
local COLORS = {
    optimal = { 1, 0.5, 0.25 },
    medium = { 1, 1, 0 },
    easy = { 0.25, 0.75, 0.25 },
    trivial = { 0.5, 0.5, 0.5 },
}
local T, DIFFICULTY -- set in SetupCraftProfit
local watcher -- hears the events, from SetupCraftProfit on
local requestSync, Refresh, Changed
local auctionHouseOpen -- between AUCTION_HOUSE_SHOW and AUCTION_HOUSE_CLOSED
local merchantOpen -- between MERCHANT_SHOW and MERCHANT_CLOSED
local trainerOpen, tradeOpen -- between TRAINER_SHOW and TRAINER_CLOSED, TRADE_SKILL_SHOW and TRADE_SKILL_CLOSE
local fighting -- between PLAYER_REGEN_DISABLED, which comes before the lockdown, and PLAYER_REGEN_ENABLED
local UpdateNext, ShowNext, LightRow, NextAction -- the Next step bar (see Next step below)
local InMail -- auction house purchases still in the mailbox (see Next step below)
local nextRun = 0 -- bumped each time the bar's next step may have changed
local hovered -- the list row under the mouse
local scanned -- the open profession the last scan read; nil after TRADE_SKILL_SHOW
local pageList -- the profession window page's list, once Blizzard_Professions has loaded

-- Read through ScarletUI.db each time: a settings reset replaces the tables.
local function Settings() return ScarletUI.db.global.craftProfit end
local function Cache() return ScarletUI.db.char.craftProfit end

-- Lazily made tables: account-wide facts in Settings (alts share what a trainer
-- or merchant showed), per-character ones in Cache. No AceDB defaults needed.
local function Store(key)
    local settings = Settings()
    settings[key] = settings[key] or {}
    return settings[key]
end
local function CharStore(key)
    local cache = Cache()
    cache[key] = cache[key] or {}
    return cache[key]
end

-- The reads below Pause before each client or price source call (the prices in
-- Helpers.lua), so no two slow ones share a slice: inside a build or scan only,
-- never in tooltips or events.
local function VendorPrice(id)
    return ScarletUI:VendorPrice(id)
end
local function AuctionPrice(id)
    return ScarletUI:AuctionPrice(id)
end

local function Buy(id)
    return ScarletUI:BuyPrice(id)
end

local missingItems = {} -- items the server said it doesn't know (GET_ITEM_INFO_RECEIVED)
-- Items a build read before the client had them: only their arrival (GET_ITEM_INFO_RECEIVED)
-- refreshes the list, not every item any add-on or the price-name index loads.
local awaited = {}

local function Loaded(id, name, ...)
    if not name and not missingItems[id] then awaited[id] = true end
    return name, ...
end

-- C_Item.GetItemInfo, noting an item not loaded yet.
local function ItemInfo(id)
    Pause("item info")
    return Loaded(id, C_Item.GetItemInfo(id))
end

local function VendorSell(id)
    return select(11, ItemInfo(id))
end

-- A product's auction price for valuing it, recorded in its history (per realm
-- and faction, like the auction house): CraftProfit.Steady's results, then
-- today's price and its age in days. nil without an auction price. Materials
-- keep today's price (Buy): that is what buying them costs now.
-- Each build reads an item's once (productMemo is emptied as a build starts):
-- a row and its spike mark ask for the same item.
local productMemo = {}
local function ReadProductPrice(id)
    local price, age = AuctionPrice(id)
    if not price then return nil end
    local saved = ScarletUI.db.factionrealm
    saved.craftProfitPrices = saved.craftProfitPrices or {}
    local history = saved.craftProfitPrices[id] or {}
    saved.craftProfitPrices[id] = history
    local day = CraftProfit.ScanDay(time(), age)
    if day then CraftProfit.Record(history, day, price) end
    local value, usual, days, spike = CraftProfit.Steady(history, price)
    return value, usual, days, spike, price, age
end

local function ProductPrice(id)
    if not productMemo[id] then productMemo[id] = { ReadProductPrice(id) } end
    return unpack(productMemo[id], 1, 6)
end

-- The better of the auction price after the cut and the vendor sell price.
local function Sell(id)
    return CraftProfit.SaleValue((ProductPrice(id)), VendorSell(id), true)
end

-- An item's name; until it loads, asks the client for it (GET_ITEM_INFO_RECEIVED refreshes).
local function ItemName(id)
    local name = ItemInfo(id)
    if name then return name end
    if C_Item.RequestLoadItemDataByID then Ask("item info", C_Item.RequestLoadItemDataByID, id) end
    return missingItems[id] and "Unknown item" or RETRIEVING_ITEM_INFO or "Loading..."
end

-- The route also knows merchant prices it recorded itself (without Auctionator).
local function RouteBuy(id)
    return VendorPrice(id) or Store("vendor")[id] or (AuctionPrice(id))
end

local function AgeText(days)
    if days == 0 then return "today" end
    return days and ("%dd"):format(days) or "age ?"
end

-- Not from today.
local function IsOld(days)
    return days ~= 0
end

local function Held(id)
    Pause("item count")
    return (C_Item.GetItemCount or GetItemCount)(id, true) or 0
end

-- What the route counts as had: bags, bank, and its auction house purchases still
-- in the mailbox, so the shopping list (and its Auctionator export) never asks again
-- for what is on its way.
local function Owned(id)
    return Held(id) + InMail(id)
end

-- Where an item's buy price comes from, and whether it is old. The route only
-- plans an unpriced material as far as the units held, so that one is "held".
local function PriceSource(id)
    if VendorPrice(id) or Store("vendor")[id] then return "vendor", false end
    local price, days = AuctionPrice(id)
    if price then return "AH " .. AgeText(days), IsOld(days) end
    return "held", false
end

-- GetProfessions skill lines that never open a recipe window (Herbalism, Skinning,
-- Fishing, Archaeology): no list entry until a scan.
local NO_RECIPES = { [182] = true, [393] = true, [356] = true, [794] = true }
-- The Classic skill list has no IDs: its rows count when they carry the name of a
-- crafting profession's spell (Alchemy, Blacksmithing, Enchanting, Engineering,
-- Leatherworking, Tailoring, Cooking, First Aid, Mining, Jewelcrafting,
-- Inscription, Poisons), in the client's language. Spells a client lacks give no name.
local CRAFT_SPELLS = { 2259, 2018, 7411, 4036, 2108, 3908, 2550, 3273, 2575, 25229, 45357, 2842 }
local craftNames -- once read in full
local function CraftNames()
    if craftNames then return craftNames end
    local names = {}
    for _, id in ipairs(CRAFT_SPELLS) do
        Pause("profession list")
        local name = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(id)
        if name then names[name] = true end
    end
    if next(names) then craftNames = names end
    return names
end

-- Secret values (Forever) count as unknown: never compared.
local function Readable(value)
    if value ~= nil and not (issecretvalue and issecretvalue(value)) then return value end
end

-- The profession of the trainer whose window is open, for a list that shows none of its services: the one
-- whose recipes they (who) showed before, else the character's own one their title names ("Expert Tailor").
-- ponytail: English titles, told as in IsRankService; elsewhere such a first visit says nothing.
function CraftProfit.TrainerOf(who)
    for prof, lists in pairs(who and CharStore("trainerLists") or NONE) do if lists[who] then return prof end end
    for _, key in ipairs(who and { "learn", "trainerKnown" } or NONE) do
        for _, record in pairs(Store(key)) do if record.who == who and record.prof then return record.prof end end
    end
    local unit = C_TooltipInfo and C_TooltipInfo.GetUnit and C_TooltipInfo.GetUnit("npc")
    local title = unit and unit.lines and unit.lines[2] and Readable(unit.lines[2].leftText)
    for word in (type(title) == "string" and title or ""):gmatch("%a+") do
        for prof in pairs(Cache().professions) do if word:sub(1, 3) == prof:sub(1, 3) then return prof end end
    end
end

-- The highest skill on a trainer's list, never lower than on an earlier visit: known recipes drop off it (its
-- Already Known box). listed: the highest shown now. Else what they showed before, else, with nothing to
-- go by, what a trainer asks for the recipes this character knows, as it is those the list hides.
function CraftProfit.ListTop(prof, who, listed)
    local lists = CharStore("trainerLists")[prof]
    local top = math.max(listed, lists and lists[who or "?"] or 0)
    for _, key in ipairs(who and { "learn", "trainerKnown" } or NONE) do
        for _, record in pairs(Store(key)) do
            if record.who == who and record.prof == prof then top = math.max(top, record.skill or 0) end
        end
    end
    local saved = top == 0 and Cache().professions[prof]
    for _, r in ipairs(saved and saved.recipes or NONE) do
        local yellow = r.learned ~= false and not CraftProfit.NotTrainers(r.id) and CraftProfit.YellowGrey(r.id)
        if yellow then top = math.max(top, CraftProfit.TrainerSkill(prof, yellow) or 0) end
    end
    return top
end

-- A skill rank to keep, or nil when it isn't a plain number (secret on Forever).
local function Rank(value)
    if type(value) == "number" and not (issecretvalue and issecretvalue(value)) then return value end
end

-- What the game lists now: known (name = true), under (a skill-list name = its
-- header), collapsed (header = true) and crafts (a profession with recipes =
-- { skill, max }). GetProfessions and the Classic skill list are read where the
-- client has them. nil while the lists show no skill
-- at all: every character has weapon skills and languages, so an empty list
-- hasn't loaded yet (at login, on a loading screen).
local function LiveProfessions()
    local live, rows = { known = {}, under = {}, collapsed = {}, crafts = {} }, 0
    if GetProfessions and GetProfessionInfo then
        for _, index in pairs({ Ask("profession list", GetProfessions) }) do
            local name, _, skill, max, _, _, line = Ask("profession list", GetProfessionInfo, index)
            if name then
                live.known[name], rows = true, rows + 1
                if not NO_RECIPES[line] then
                    live.crafts[name] = { skill = Rank(skill), max = Rank(max) }
                end
            end
        end
    end
    if GetNumSkillLines and GetSkillLineInfo then
        local header, crafts = nil, CraftNames()
        for i = 1, Ask("profession list", GetNumSkillLines) do
            local name, isHeader, expanded, skill, _, _, max = Ask("profession list", GetSkillLineInfo, i)
            if isHeader then
                header = name
                if name and not expanded then live.collapsed[name], live.anyCollapsed = true, true end
            elseif name then
                live.known[name], live.under[name], rows = true, header, rows + 1
                if crafts[name] then
                    live.crafts[name] = { skill = Rank(skill), max = Rank(max) }
                end
            end
        end
    end
    return rows > 0 and live or nil
end

-- Whether a saved profession the lists don't show may sit under a collapsed
-- header: its own header (noted when it was last seen), or any when unknown.
local function MaybeHidden(prof, live)
    if not live.anyCollapsed then return false end
    if prof.header then return live.collapsed[prof.header] == true end
    return true
end

-- Whether a list name at this rank is a saved window that spells it another way
-- (unlisted, such as Smelting for Mining): that window's entry is the one listed.
-- ponytail: matched by rank; a new profession at the same rank waits for its scan.
local function SpelledOtherwise(cache, rank)
    if not rank.skill then return false end
    for _, prof in pairs(cache.professions) do
        if prof.unlisted and Rank(prof.skill) == rank.skill and Rank(prof.max) == rank.max then return true end
    end
    return false
end

-- Brings the saved professions in line with the lists. Drops the ones the
-- character has unlearned; their recipe data goes with them, the others' stays.
-- Kept: a profession hidden under a collapsed header, and one whose last scan
-- saw its name missing from the lists (unlisted: the window spells it another
-- way). Adds a newly learned one, unscanned (no time, no recipes) until its
-- window opens; the pick stays. Returns whether anything changed.
local synced -- false once the lists or the saved professions may have changed since
local function SyncProfessions()
    local live = LiveProfessions()
    if not live or synced then return false end -- synced: an event did while this one paused, from newer lists
    synced = true
    local cache, changed = Cache(), false
    for name, prof in pairs(cache.professions) do
        if live.known[name] then
            prof.header = live.under[name] or prof.header
        elseif not prof.unlisted and not MaybeHidden(prof, live) then
            cache.professions[name], CharStore("trainerLists")[name] = nil, nil
            if scanned == name then scanned = nil end
            changed = true
        end
    end
    for name, rank in pairs(live.crafts) do
        local prof = cache.professions[name]
        if prof and prof.time then -- scanned: nothing to add
        elseif SpelledOtherwise(cache, rank) then
            if prof then cache.professions[name], changed = nil, true end
        elseif not prof then
            cache.professions[name] = { skill = rank.skill, max = rank.max, recipes = {}, header = live.under[name] }
            changed = true
        end
    end
    if changed then
        if not cache.professions[cache.selected] then cache.selected = nil end
        Changed()
    end
    return changed
end

local function ProfessionNames()
    local names = {}
    for name in pairs(Cache().professions) do names[#names + 1] = name end
    table.sort(names)
    return names
end

-- List panel -------------------------------------------------------------

local OLD = { 1, 0.5, 0.25 }
local GREY = { 0.6, 0.6, 0.6 }

local function Plural(n, word) return n .. " " .. word .. (n == 1 and "" or "s") end

-- PriceSource in the player's words.
local function SourceText(source)
    return source == "vendor" and "merchant" or source == "held" and "you have it" or source
end

local function AddReagents(reagents, times)
    for _, reagent in ipairs(reagents) do
        local price, source, old = RouteBuy(reagent.id), PriceSource(reagent.id)
        GameTooltip:AddDoubleLine(("%d %s  |cff999999%s|r"):format(reagent.count * times, ItemName(reagent.id), SourceText(source)),
            price and CraftProfit.Paid(price * reagent.count * times) or "", 1, 1, 1, 1, 1, 1)
        if old then GameTooltip:AddLine("  This price is old", unpack(OLD)) end
    end
end

-- Learned: at the last scan, or since (a recipe learned from an item or trainer).
local function Known(recipe)
    if recipe.learned ~= false then return true end
    Pause("known recipes")
    return (IsPlayerSpell and IsPlayerSpell(recipe.id)) or false
end

-- Whether a route step row's click (or the Next step button) can open a recipe now: nil
-- when it can, else why not, for the tooltip. Blizzard's tracker opens recipes the same way.
local function StepOpenBlock(recipe)
    if not Known(recipe) then return "Not learned yet, so it can't open" end
    if InCombatLockdown() then return "Can't open recipes in combat" end
    if not T.OpenRecipe then return "This client can't open recipes" end
end

local function OpenStepRecipe(recipe)
    if StepOpenBlock(recipe) then return end
    -- Blizzard_Professions loads on demand; it must be loaded to hear the open response.
    if not ProfessionsFrame and ProfessionsFrame_LoadUI then ProfessionsFrame_LoadUI() end
    T.OpenRecipe(recipe.id)
end

local function CooldownText(hours)
    if hours >= 47 then return ("%d-day"):format(math.floor(hours / 24 + 0.5)) end
    return ("%d-hour"):format(hours)
end

-- Whether the player is below the level a rank asks for (rank.level).
local function BelowRank(rank)
    local level = rank.level and UnitLevel and UnitLevel("player")
    return level and level < rank.level or false
end

local function ShowRankTooltip(entry)
    local rank, source = entry.rank, entry.rank.source
    GameTooltip:AddLine(entry.name)
    if source then
        GameTooltip:AddLine(("Your skill stops at %d until you %s: no trainer teaches this rank. "
            .. "The steps after it, up to %d, need it."):format(rank.at, source.quest and "do this quest" or "read this book", rank.to),
            1, 1, 1, true)
        GameTooltip:AddLine((source.quest and "From " or "Sold by ") .. source.where, 1, 1, 1, true)
        GameTooltip:AddLine(("Needs skill %d"):format(source.skill), 1, 1, 1)
    else
        GameTooltip:AddLine(("Your skill stops at %d until a trainer teaches the next rank. "
            .. "The steps after it, up to %d, need that rank."):format(rank.at, rank.to), 1, 1, 1, true)
    end
    if rank.level then
        GameTooltip:AddLine(("Needs character level %s%d"):format(rank.levelEstimated and "about " or "", rank.level),
            unpack(BelowRank(rank) and OLD or { 1, 1, 1 }))
    end
    if source and source.quest then return end
    local fee = source and "Merchant price" or "Trainer fee"
    if rank.estimated then
        GameTooltip:AddDoubleLine(fee, CraftProfit.Paid(rank.cost, true), 1, 1, 1, 1, 1, 1)
        GameTooltip:AddLine(source and "The game's list price, until you open the merchant."
            or "A guess from what other professions or Classic ask, until you see your trainer.",
            OLD[1], OLD[2], OLD[3], true)
    elseif rank.cost then
        GameTooltip:AddDoubleLine(fee, CraftProfit.Paid(rank.cost), 1, 1, 1, 1, 1, 1)
    else
        GameTooltip:AddLine("Its price isn't known until you see your trainer, so the route's gold leaves it out.", OLD[1], OLD[2], OLD[3], true)
    end
end

-- What a craft needs besides its materials, as the game tells it: its tools, each { name,
-- met (on the player) }, and the names of the stations or places to stand at. Both empty on a
-- client that doesn't tell.
local function Requirements(id)
    local tools, stations = {}, {}
    local list = T.GetRecipeRequirements and Readable(Ask("recipe tools", T.GetRecipeRequirements, id))
    local TOOL = Enum.RecipeRequirementType and Enum.RecipeRequirementType.Totem or 1
    for _, need in ipairs(type(list) == "table" and list or NONE) do
        local name = Readable(need.name)
        if type(name) == "string" and name ~= "" then
            if Readable(need.type) == TOOL then
                tools[#tools + 1] = { name = name, met = Readable(need.met) == true }
            else
                stations[#stations + 1] = name
            end
        end
    end
    return tools, stations
end

-- The skill a recipe is learned at, as text: "about 200" while that is a guess.
local function LearnSkill(input)
    return (input.learnInfo.estimated and "about " or "") .. input.learnAt
end

local function ShowToolTooltip(tool)
    GameTooltip:AddLine(tool.name)
    GameTooltip:AddLine(("%s needs this tool, and you have none in your bags or bank. It isn't used up."):format(tool.recipe.name),
        1, 1, 1, true)
    if tool.input then
        GameTooltip:AddLine("Make one from:", 1, 0.82, 0)
        AddReagents(tool.input.reagents, 1)
        if tool.late then
            GameTooltip:AddLine(("Its recipe needs skill %s, more than you have by then. Right-click %s to plan without it.")
                :format(LearnSkill(tool.input), tool.step.recipe.recipe.name), OLD[1], OLD[2], OLD[3], true)
        end
    elseif tool.source then
        GameTooltip:AddDoubleLine("Price, " .. SourceText((PriceSource(tool.item))), tool.cost and CraftProfit.Paid(tool.cost) or "unknown", 1, 1, 1, 1, 1, 1)
    else
        GameTooltip:AddLine("Nothing seen so far sells it or its recipe, so the route's gold leaves it out. See it at a merchant, "
            .. "or let your auction add-on scan the auction house.", OLD[1], OLD[2], OLD[3], true)
    end
end

local function ShowRouteTooltip(row)
    local entry = row.entry
    if entry.kind == "step" then
        local step, input = entry.step, entry.step.recipe
        local recipe = input.recipe
        GameTooltip:AddLine(recipe.name)
        GameTooltip:AddLine(("Skill %d to %d: %s%s"):format(step.from, step.to, step.sure and "" or "about ",
            Plural(step.crafts, "craft")), 1, 1, 1)
        if not step.sure then
            GameTooltip:AddLine("Not every craft gives a skill point here, so it can take a few more or fewer.", 1, 1, 1, true)
        end
        GameTooltip:AddLine(("%d%% chance of a point at skill %d. Turns yellow at %s%d, grey at %d."):format(
            CraftProfit.SkillUpChance(step.from, input.yellow, input.grey) * 100, step.from,
            input.exact and "" or "about ", input.yellow, input.grey),
            unpack(GREY))
        local _, hours = CraftProfit.CooldownCrafts(recipe.id)
        if hours then GameTooltip:AddLine(("It has a %s cooldown."):format(CooldownText(hours)), unpack(OLD)) end
        local tools, stations = Requirements(recipe.id)
        for _, tool in ipairs(tools) do stations[#stations + 1] = tool.name end
        if stations[1] then GameTooltip:AddLine("Needs: " .. table.concat(stations, ", "), 1, 1, 1, true) end
        GameTooltip:AddLine("Each craft:", 1, 0.82, 0)
        AddReagents(recipe.reagents, 1)
        if recipe.output then
            local vendor = VendorSell(recipe.output)
            GameTooltip:AddDoubleLine(("Makes %g %s: a vendor pays you"):format(recipe.yield, ItemName(recipe.output)),
                vendor and CraftProfit.Gold(vendor * recipe.yield) or "?", 0.6, 1, 0.6, 1, 1, 1)
            local price, days = ScarletUI:AuctionPrice(recipe.output)
            if price then
                GameTooltip:AddDoubleLine(("The auction house pays you, after its cut (%s)"):format(AgeText(days)),
                    CraftProfit.Gold(price * CraftProfit.AH_CUT * recipe.yield), 0.6, 0.6, 0.6, 1, 1, 1)
            end
            GameTooltip:AddLine("The route counts on the vendor.", unpack(GREY))
        end
        local blocked = StepOpenBlock(recipe)
        if blocked then GameTooltip:AddLine(blocked, unpack(OLD)) else GameTooltip:AddLine("Click to open this recipe", unpack(GREY)) end
        GameTooltip:AddLine("Right-click to leave this recipe out", unpack(GREY))
    elseif entry.kind == "learn" then
        local input, learn = entry.input, entry.input.learnInfo
        GameTooltip:AddLine("Learn " .. input.recipe.name)
        if learn.estimated then
            GameTooltip:AddDoubleLine(learn.unsure and "Price, if a trainer teaches it" or "Trainer fee", learn.feeUnknown and "not known yet" or CraftProfit.Paid(learn.cost, true),
                1, 1, 1, 1, 1, 1)
            GameTooltip:AddLine("Skill and price are guesses until you see your trainer.", unpack(OLD))
            if learn.unseen then
                GameTooltip:AddLine(CraftProfit.NotTaught(learn) .. ". Don't buy materials for it yet.", OLD[1], OLD[2], OLD[3], true)
            end
            local without = learn.unsure and entry.route.without and entry.route.without[input]
            if without then
                GameTooltip:AddLine("No trainer visit has shown this recipe, so it may not be taught. "
                    .. (without.stuckAt and without.stuckAt < (entry.route.stuckAt or math.huge)
                        and ("Without it the route would stop at %d."):format(without.stuckAt)
                        or ("Without it the route would take about %d crafts instead of %d.")
                            :format(without.skillCrafts, entry.route.skillCrafts)), OLD[1], OLD[2], OLD[3], true)
            end
        elseif learn.source == "trainer" then
            GameTooltip:AddDoubleLine("Trainer fee", CraftProfit.Paid(learn.cost), 1, 1, 1, 1, 1, 1)
            GameTooltip:AddLine(("Seen at %s %s ago"):format(learn.who or "a trainer", SecondsToTime(math.max(time() - learn.time, 1))),
                unpack(GREY))
        else
            GameTooltip:AddDoubleLine((learn.source == "vendor" and "Merchant price of " or "Auction price of ")
                .. ItemName(learn.itemID), CraftProfit.Paid(learn.cost), 1, 1, 1, 1, 1, 1)
            if learn.source == "AH" then
                GameTooltip:AddLine("Price from " .. (learn.days == 0 and "today" or learn.days and Plural(learn.days, "day") .. " ago" or "an unknown day"),
                    unpack(learn.old and OLD or GREY))
                if learn.old then
                    GameTooltip:AddLine("This price is old: check the auction house before you buy. Right-click to leave it out.",
                        OLD[1], OLD[2], OLD[3], true)
                end
            end
        end
        GameTooltip:AddLine(("Needs skill %s%d"):format(learn.estimated and "about " or "", input.learnAt), 1, 1, 1)
        local source = T.GetRecipeSourceText and T.GetRecipeSourceText(input.recipe.id)
        if type(source) == "string" and source ~= "" then GameTooltip:AddLine(source, 1, 1, 1, true) end
        if not input.forTool then GameTooltip:AddLine("Right-click to leave this recipe out", unpack(GREY)) end
    elseif entry.kind == "rank" then
        ShowRankTooltip(entry)
    elseif entry.kind == "mine" then
        GameTooltip:AddLine(entry.name)
        GameTooltip:AddLine(("Nothing the route can smelt gives a skill-up from %d to %d, but mining ore does. "
            .. "Mine deposits that aren't grey to you."):format(entry.step.from, entry.step.to), 1, 1, 1, true)
    elseif entry.kind == "station" then
        GameTooltip:AddLine(entry.station.name)
        GameTooltip:AddLine(("%s can only be made next to one, and later steps may need it too."):format(entry.station.recipe.name),
            1, 1, 1, true)
    elseif entry.kind == "tool" then
        ShowToolTooltip(entry.tool)
    elseif entry.kind == "buy" then
        local buy = entry.buy
        local source, old = PriceSource(buy.id)
        GameTooltip:AddLine(ItemName(buy.id))
        GameTooltip:AddLine(("The steps usually take %d."):format(buy.held + buy.made + buy.buy - buy.spare), 1, 1, 1)
        if buy.spare > 0 then
            GameTooltip:AddLine(("%d more %s for crafts that give no skill point. With the spares on this list "
                .. "you have enough nine times out of ten."):format(buy.spare, buy.spare == 1 and "is a spare," or "are spares,"), 1, 1, 1, true)
        end
        GameTooltip:AddLine(("You have %d, %s%s."):format(buy.held,
            buy.made > 0 and ("earlier steps make %d, "):format(buy.made) or "", buy.buy > 0 and "so buy " .. buy.buy or "so buy none"), 1, 1, 1)
        if buy.cost then GameTooltip:AddDoubleLine(("Buying %d"):format(buy.buy), CraftProfit.Paid(buy.cost), 1, 1, 1, 1, 1, 1) end
        if source ~= "held" then GameTooltip:AddLine("Price: " .. SourceText(source), unpack(old and OLD or GREY)) end
    elseif entry.kind == "heading" then
        local route = entry.route
        GameTooltip:AddLine(entry.name)
        GameTooltip:AddLine("Everything the steps above still need.", 1, 1, 1, true)
        if route.spareSpend > 0 then
            GameTooltip:AddDoubleLine("Of its gold, spare materials", CraftProfit.Paid(route.spareSpend), 1, 1, 1, 1, 1, 1)
            GameTooltip:AddLine("Not every craft gives a skill point. With the spares the list is enough nine times out of ten.",
                1, 1, 1, true)
        end
    elseif entry.kind == "note" and entry.tip then
        GameTooltip:AddLine(entry.name)
        if type(entry.tip) == "function" then entry.tip() else GameTooltip:AddLine(entry.tip, 1, 1, 1, true) end
    elseif entry.kind == "craft" then
        GameTooltip:AddLine(entry.craft.recipe.name)
        GameTooltip:AddLine("Making it costs less than buying it. Its materials are on the shopping list.", 1, 1, 1, true)
        AddReagents(entry.craft.recipe.reagents, entry.craft.count)
        local blocked = StepOpenBlock(entry.craft.recipe)
        if blocked then GameTooltip:AddLine(blocked, unpack(OLD)) else GameTooltip:AddLine("Click to open this recipe", unpack(GREY)) end
    else
        GameTooltip:Hide()
        return
    end
    GameTooltip:Show()
end

local function ShowTooltip(row)
    local entry, recipe = row.entry, row.entry.recipe
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    if entry.kind then return ShowRouteTooltip(row) end
    GameTooltip:AddLine(recipe.name)
    for _, reagent in ipairs(recipe.reagents) do
        local price = Buy(reagent.id)
        GameTooltip:AddDoubleLine(("%dx %s"):format(reagent.count, ItemName(reagent.id)),
            price and CraftProfit.Money(price * reagent.count) or "no price", 1, 1, 1, 1, 1, 1)
    end
    if recipe.output then
        GameTooltip:AddDoubleLine(("Makes %gx %s"):format(recipe.yield, ItemName(recipe.output)),
            CraftProfit.Money(entry.value), 0.6, 1, 0.6, 1, 1, 1)
        local _, usual, days, spike, price, age = ProductPrice(recipe.output)
        if price then
            GameTooltip:AddDoubleLine((age or 0) > 0 and ("AH price from %d day(s) ago"):format(age) or "AH price today",
                CraftProfit.Money(price), 0.6, 0.6, 0.6, 1, 1, 1)
            if usual and (days > 1 or usual < price) then
                GameTooltip:AddDoubleLine(("Usual price (%d scan day%s)"):format(days, days > 1 and "s" or ""),
                    CraftProfit.Money(usual), 0.6, 0.6, 0.6, 1, 1, 1)
            else
                GameTooltip:AddLine("No price history yet, so valued at today's price", 0.6, 0.6, 0.6)
            end
            if spike then
                GameTooltip:AddLine(("Today's price is over %d times the usual: valued at the usual price")
                    :format(CraftProfit.SPIKE), 1, 0.5, 0, true)
            end
        else
            GameTooltip:AddLine("No AH price, using vendor sell price", 0.6, 0.6, 0.6)
        end
    end
    GameTooltip:AddLine("Click to open the recipe", 0.6, 0.6, 0.6)
    GameTooltip:Show()
end

local function SortKey()
    return Settings().sortKey or "profit", Settings().sortAscending
end

-- Remembered with Show all; the first click on a column uses its ASCENDING_FIRST direction.
local function SortBy(key)
    local settings = Settings()
    if SortKey() == key then
        settings.sortAscending = not settings.sortAscending
    else
        settings.sortKey, settings.sortAscending = key, CraftProfit.ASCENDING_FIRST[key]
    end
end

-- The selected profession's recipes that pass the filter, in the chosen order.
local function Entries()
    local prof = Cache().professions[Cache().selected]
    local entries = {}
    if not prof then return nil, entries end
    -- Many recipes share a reagent: each one's price is read once a build.
    local prices = {}
    local function Price(id)
        if prices[id] == nil then prices[id] = Buy(id) or false end
        return prices[id] or nil
    end
    for _, recipe in ipairs(prof.recipes) do
        Pause("recipe profits")
        if recipe.learned ~= false then -- unlearned recipes are only for the level route
            local cost, value, profit = CraftProfit.Evaluate(recipe, Price, Sell)
            local skillUp = recipe.difficulty ~= nil and recipe.difficulty ~= "trivial"
            if Settings().showAll or CraftProfit.Keep(profit, cost, skillUp) then
                entries[#entries + 1] = { recipe = recipe, name = recipe.name, cost = cost, value = value,
                    profit = profit, ret = CraftProfit.Return(profit, cost),
                    spike = recipe.output and select(4, ProductPrice(recipe.output)) }
            end
        end
    end
    CraftProfit.Sort(entries, SortKey())
    return prof, entries
end

-- Level route: learning costs ------------------------------------------------

-- Hand-kept: the in-game name prefixes of recipe items, not checked per profession.
local RECIPE_PREFIXES = { "Plans", "Pattern", "Recipe", "Formula", "Schematic", "Manual", "Design" }
local learnAtByItem = {} -- recipe item = { at (false when none is shown), needs (a specialization) }
local scanVersion = 0 -- bumped by a scan that reads something new
local indexedAt -- the scanVersion the price item names were last indexed for
local unnamed = {} -- recipes whose recipe item the last route build couldn't find by name
-- The client is asked for a name again only after an item loaded or the bags
-- changed; the price-name index (a table of ours) every time.
local itemLoads, bagVersion = 0, 0
local asked = {} -- recipe name = the itemLoads and bagVersion its item wasn't found at

local function RecipeItem(name, indexOnly)
    local id = Store("recipeItems")[name]
    if id then return id end
    local now = itemLoads .. " " .. bagVersion
    indexOnly = indexOnly or asked[name] == now
    for _, prefix in ipairs(RECIPE_PREFIXES) do
        if not indexOnly then Pause("item lookup by name") end
        id = ScarletUI:PriceItemID(prefix .. ": " .. name, indexOnly)
        if id then return id end
    end
    if not indexOnly then asked[name] = now end
    unnamed[name] = true
end

-- The professions' specializations (Weaponsmith, Armorsmith, Master Swordsmith, Hammersmith and
-- Axesmith, Dragonscale, Elemental and Tribal Leatherworking, Gnomish and Goblin Engineer):
-- the spell a specialist knows, read for its name as the recipe items show it.
local SPECIALIZATIONS = { 9787, 9788, 17039, 17040, 17041, 10656, 10658, 10660, 20219, 20222 }

-- The specialization (its spell) a text names, as in "Requires Armorsmith"; nil for none.
local function Specialization(text)
    for _, id in ipairs(SPECIALIZATIONS) do
        local name = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(id)
        if name and text:find(name, 1, true) then return id end
    end
end

-- Whether the player hasn't the specialization a recipe needs (nil: it needs none). Asked
-- anew by each build, so one learned later counts.
local function Lacks(needs)
    if not needs then return false end
    return not (IsPlayerSpell and IsPlayerSpell(needs)
        or C_SpellBook and C_SpellBook.IsSpellKnown and C_SpellBook.IsSpellKnown(needs))
end

-- The skill a recipe item asks for, its "Requires <profession> (225)" line, and whether it
-- also asks for a specialization the player lacks.
local function ItemLearnAt(itemID, profName)
    if learnAtByItem[itemID] == nil then
        Pause("recipe item tooltip")
        local data = C_TooltipInfo and C_TooltipInfo.GetItemByID and C_TooltipInfo.GetItemByID(itemID)
        if not (data and data.lines) then -- not loaded yet: its arrival rebuilds
            if not missingItems[itemID] then awaited[itemID] = true end
            return nil
        end
        local found, needs = false, nil
        for _, line in ipairs(data.lines) do
            local text = line.leftText
            if type(text) == "string" and not (issecretvalue and issecretvalue(text)) then
                if text:find(profName, 1, true) then found = tonumber(text:match("%((%d+)%)")) or found end
                needs = needs or Specialization(text)
            end
        end
        learnAtByItem[itemID] = { at = found, needs = needs }
    end
    return learnAtByItem[itemID].at or nil, Lacks(learnAtByItem[itemID].needs)
end

-- The player's specializations, as text: "" for none.
local function Specialized()
    local now = {}
    for _, id in ipairs(SPECIALIZATIONS) do if not Lacks(id) then now[#now + 1] = id end end
    return table.concat(now, " ")
end

-- Whether they are others than when last asked, which changes what the route can use.
local specialized = ""
local function SpecializationsChanged()
    local now = Specialized()
    if now == specialized then return false end
    specialized = now
    return true
end

-- The specialization (its spell) whose own trainer teaches a recipe, going by what it makes;
-- nil for none. For recipes no item teaches: the client doesn't mark these. They turn yellow
-- past 200 and make a rare weapon or rare leather, mail or plate armor, where other trainers
-- stop at uncommon; Engineering's carry the Goblins' or Gnomes' name. Compared with the
-- client tables of build 71542, not in game: this finds all 14, and one that other trainers
-- teach as well (Feathered Breastplate), which joins once a trainer's list shows it.
local function TaughtToSpecialists(recipe, yellow)
    local WEAPON, ARMOR, TRADE_GOODS, RARE = 2, 4, 7, 3 -- item classes, a quality
    local LEATHER, MAIL, PLATE, ELEMENTAL = 2, 3, 4, 10 -- subclasses of armor and of trade goods
    if yellow <= 200 then return nil end
    for _, id in ipairs({ 20219, 20222 }) do
        local name = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(id)
        local people = name and name:match("^(%S+) ") -- "Goblin Engineer"
        if people and recipe.name:find(people, 1, true) then return id end
    end
    if not recipe.output or (select(3, ItemInfo(recipe.output)) or 0) < RARE then return nil end
    local class, kind = select(6, C_Item.GetItemInfoInstant(recipe.output))
    if class == WEAPON then return 9787 end
    if class ~= ARMOR then return nil end
    if kind == PLATE then return 9788 end
    if kind == MAIL then return 10656 end
    if kind ~= LEATHER then return nil end
    for _, reagent in ipairs(recipe.reagents) do
        local goods, sort = select(6, C_Item.GetItemInfoInstant(reagent.id))
        if goods == TRADE_GOODS and sort == ELEMENTAL then return 10658 end
    end
    return 10660
end

-- How to learn a recipe: { cost, source = "trainer" | "vendor" | "AH", learnAt,
-- itemID, time and who (trainer), days, old (AH), estimated, feeUnknown, unseen, visited, unsure, service,
-- lacks, itemOnly };
-- cost nil when nothing is known.
-- A recipe in the shipped table (Forever) counts as a trainer recipe with an
-- estimated skill (TrainerSkill, unless a trainer showed it) and fee (the
-- recorded trainer recipe's nearest in skill, or 0 with feeUnknown) when
--   a trainer listed it to a character who knew it (trainerKnown), or
--   no item teaches it (NotTrainers, or one known by name), its source text doesn't say
--   otherwise (on Forever that text is always nil), and it isn't in doubt.
-- Until a trainer has shown it, it is unseen (see CraftProfit.Unseen; visited: how many full lists lack
-- it): the route leans on it only where that saves a good deal, and its materials aren't bought yet.
-- In doubt (unsure) is one the trainers' lists should have shown and didn't: it turns
-- yellow at or below doubtUpTo (see DoubtUpTo). The route takes as few unsure ones as it can, only when it would stop short
-- (JoinUnsure), shows them as "not seen" and says so. A trainer visit's record replaces
-- all of it. itemOnly: an item teaches it, and none is known by name.
-- lacks: it needs a specialization the player hasn't, by its item, by the trainer's list, or
-- by what it makes (TaughtToSpecialists) when no list showed it, or only one a specialist
-- saw: their own trainer may not say that it teaches nobody else.
-- A trainer may name a service by what the recipe makes ("Gold Bar" for Smelt Gold):
-- service is that name, unless the profession has a recipe called so (names).
local function TaughtByTrainer(id)
    Pause("recipe source")
    return CraftProfit.SourceIsTrainer(T.GetRecipeSourceText and T.GetRecipeSourceText(id))
end

-- What a trainer's list says about the recipes it lacks: the skill up to which they are in
-- doubt, 0 when it says nothing. A trainer stops at its own rank, so nothing above the
-- highest skill listed is in doubt. Below it a list may lack a recipe because of its
-- filters, or because another trainer teaches it: only lists that showed at least LISTED of
-- all a trainer may teach up to there make the few others doubtful.
-- knows: the recipes the player knows.
CraftProfit.LISTED = 0.75
local function DoubtUpTo(profName, recipes, knows)
    if not Store("trainerUnavailable")[profName] then return 0 end
    Pause("trainer fees")
    local learn, taught, highest = Store("learn"), Store("trainerKnown"), 0
    for _, records in ipairs({ learn, taught }) do
        for _, record in pairs(records) do
            if record.prof == profName then highest = math.max(highest, record.skill or 0) end
        end
    end
    local seen, all = 0, 0
    for _, r in ipairs(recipes) do
        local yellow = CraftProfit.YellowGrey(r.id)
        if yellow and yellow <= highest and not CraftProfit.NotTrainers(r.id) then
            all = all + 1
            if knows[r] or learn[r.name] or taught[r.name] then seen = seen + 1 end
        end
    end
    return seen >= all * CraftProfit.LISTED and highest or 0
end

-- fees: this build's NearestFee answers by skill, filled here.
local function LearnInfo(profName, recipe, fees, names, doubtUpTo)
    local info = { itemID = RecipeItem(recipe.name) }
    local product = recipe.output and ItemInfo(recipe.output)
    if product and not names[product] then info.service = product end
    local function Listed(key)
        local store = Store(key)
        local byProduct = info.service and store[info.service]
        return store[recipe.name] or byProduct and byProduct.prof == profName and byProduct or nil
    end
    local record = Listed("learn")
    local packed = CraftProfit.THRESHOLDS and CraftProfit.THRESHOLDS[recipe.id]
    local yellow = packed and math.floor(packed / 1000)
    local guess = yellow and CraftProfit.TrainerSkill(profName, yellow) or nil -- the skill a trainer asks for
    local function Estimate(at)
        if fees[at] == nil then fees[at] = CraftProfit.NearestFee(Store("learn"), profName, at) or false end
        local fee = fees[at] or nil
        info.source, info.learnAt, info.estimated = "trainer", at, true
        info.cost, info.feeUnknown = fee or 0, not fee
        info.days, info.old = nil, nil
        return info
    end
    local function EstimateUnseen()
        info.unseen, info.visited = CraftProfit.Unseen(CharStore("trainerLists")[profName], guess)
        return Estimate(guess)
    end
    local byItem = CraftProfit.NotTrainers(recipe.id)
    local function Specialists()
        return yellow and not byItem and not info.itemID and TaughtToSpecialists(recipe, yellow) or nil
    end
    local source
    if record then
        info.lacks = Lacks(record.needs or record.specialist and Specialists())
        info.cost, info.source, info.time, info.who = record.cost, "trainer", record.time, record.who
        info.learnAt = (record.skill or 0) > 0 and record.skill or nil
    elseif packed then
        local taught = Listed("trainerKnown")
        if taught and taught.prof == profName then
            info.lacks = Lacks(taught.needs or taught.specialist and Specialists())
            info.who = taught.who
            if taught.skill or guess then return Estimate(taught.skill or guess) end
        end
        source = TaughtByTrainer(recipe.id)
        if source == nil and byItem and not info.itemID then
            info.itemOnly = true
            return info
        end
        -- A specialist's recipe is on no other trainer's list, so a list without it says nothing.
        local needs = Specialists()
        info.lacks = Lacks(needs)
        if guess and not info.itemID and not recipe.extra and (needs or yellow > doubtUpTo) and source ~= false then
            return EstimateUnseen()
        end
    end
    if info.itemID then
        if not info.learnAt then
            local at, lacks = ItemLearnAt(info.itemID, profName)
            info.learnAt, info.lacks = at, info.lacks or lacks
        end
        if not record then
            local vendor = Store("vendor")[info.itemID] or VendorPrice(info.itemID)
            if vendor then
                info.cost, info.source = vendor, "vendor"
            else
                info.cost, info.days = AuctionPrice(info.itemID)
                info.source = "AH"
                info.old = IsOld(info.days)
            end
        end
    end
    if record then
        -- The trainer gave no skill: the estimate stands in for it.
        if guess and not info.learnAt then info.learnAt, info.estimated = guess, true end
    elseif guess and not (info.cost and info.learnAt) and (source or source == nil and not info.itemID) then
        info.unsure = not source -- the source text says trainer: sure
        return EstimateUnseen()
    end
    return info
end

-- Whether a trainer visit for this profession listed recipes above the skill
-- (its Unavailable filter ticked): recorded by RecordTrainer, or inferred from a
-- recorded trainer recipe that needs more than the current skill.
local function TrainerSeen(profName, skill)
    if Store("trainerUnavailable")[profName] then return true end
    Pause("trainer fees")
    for _, record in pairs(Store("learn")) do
        if record.prof == profName and (record.skill or 0) > skill then return true end
    end
    return false
end

-- What the rank past this cap costs, and whether that is an estimate. From a trainer: the
-- fee a visit recorded (its skill requirement is above the previous cap), else another
-- profession's rank at the same cap (rank fees are alike across professions), else
-- Classic's fee for that rank. A book: its merchant price. A quest: nothing.
local function RankFee(profName, cap, source)
    if source and source.quest then return 0, false end
    if source then
        local price = Store("vendor")[source.book] or VendorPrice(source.book)
        return price or source.fee, not price
    end
    local estimate
    for prof, ranks in pairs(Store("ranks")) do
        for req, cost in pairs(ranks) do
            if req <= cap and req > cap - CraftProfit.RANK_STEP then
                if prof == profName then return cost, false end
                estimate = math.max(estimate or 0, cost)
            end
        end
    end
    local classic = CraftProfit.RANKS[cap + CraftProfit.RANK_STEP]
    estimate = estimate or classic and classic.fee
    return estimate, estimate ~= nil
end

-- A rank row's rank: { at, to, cost, estimated, source (RANK_SOURCES), level, levelEstimated }.
local function RankAt(profName, cap)
    local to = cap + CraftProfit.RANK_STEP
    local source = CraftProfit.RANK_SOURCES[profName] and CraftProfit.RANK_SOURCES[profName][to]
    local rank = { at = cap, to = to, source = source }
    rank.cost, rank.estimated = RankFee(profName, cap, source)
    if source then
        rank.level = source.level
        return rank
    end
    for req, level in pairs(Store("rankLevels")[profName] or {}) do
        if req <= cap and req > cap - CraftProfit.RANK_STEP then rank.level = level end
    end
    local classic = CraftProfit.RANKS[to]
    if not rank.level and classic and not CraftProfit.NO_RANK_LEVEL[profName] then
        rank.level, rank.levelEstimated = classic.level, true
    end
    if rank.level == 0 then rank.level = nil end
    return rank
end

-- What the last route build counted as had, by item (see Unchanged), and the
-- plan it made: { name, target, fast, changes, crafts, plan, note } (see Rerouted).
local counted, lastPlan = {}, nil
local otherChanges = 0 -- Changed() calls so far that weren't a craft's skill-up
local crafts = 0 -- crafts seen in the open profession window (UNIT_SPELLCAST_SUCCEEDED, a skill-up)

-- The recipes of a plan (see BuildRoute) still to craft from skill on, in order.
local function PlanFrom(plan, skill)
    local rest = {}
    for id, to in plan:gmatch("(%-?%d+):%d+%-(%d+)") do
        if tonumber(to) > skill and rest[#rest] ~= id then rest[#rest + 1] = id end
    end
    return table.concat(rest, ",")
end

-- Whether crafting changed the route itself: its recipes are no longer what was
-- left of the last plan's, and nothing but skill and materials moved since, with a
-- craft among it (materials also come from loot, mail, the bank and trades). Stays
-- true while that plan stands, as the trainer visit's note does. seen: `crafts` as
-- the build started; one that came since is the next build's.
local function Rerouted(name, skill, target, fast, plan, seen, make)
    local last = lastPlan
    local same = last and last.name == name and last.target == target and last.fast == fast
        and last.changes == otherChanges
    local note = same and tradeOpen and (last.plan == plan and last.note
        or last.crafts ~= seen and PlanFrom(last.plan, skill) ~= PlanFrom(plan, skill)) or false
    lastPlan = { name = name, target = target, fast = fast, changes = otherChanges, crafts = seen, plan = plan, note = note, make = make }
    return note
end

-- The route a character bought for, by profession: CharStore("kept")[name] = { plan (as BuildRoute
-- writes it), fast (its choice), make (by material: the recipe ID it was to be made with, or false when
-- it was to be bought), waits (what Unseen said of each recipe no trainer had shown), time, got (something was
-- bought, not only listed), stocked (all of it, spares included), had (while some recipe waits for a trainer,
-- what that was: { items, recipes }, by ID), again (that ran out: see Reserve) }. BuildRoute stays on it for the skills it covers and
-- makes or buys each material as then, whatever prices and bags do since, so neither bad luck nor a
-- price sends the player back to buy other things. A plan only put on an Auctionator list holds for a day. A click on its line in the list lets go of it (Row).
-- KeepRoute saves the last plan built as that route.
CraftProfit.LISTED_FOR = 86400
function CraftProfit.KeepRoute(got)
    local last, kept = lastPlan, CharStore("kept")
    if not last then return end
    local was = kept[last.name]
    if was and was.fast ~= last.fast then was = nil end
    kept[last.name] = { plan = last.plan, fast = last.fast, make = last.make, waits = last.waits, time = time(), got = got or was and was.got or nil,
        stocked = was and was.stocked or nil, had = was and was.had or nil, again = was and was.again or nil }
end

-- The kept route of a profession as { [skill] = recipe ID } from this skill on, and its record; nil for none.
function CraftProfit.KeptRoute(name, skill)
    local kept = CharStore("kept")[name]
    if not kept then return nil end
    local byLevel = {}
    if kept.got or time() - kept.time < CraftProfit.LISTED_FOR then
        for id, from, to in kept.plan:gmatch("(%-?%d+):(%d+)%-(%d+)") do
            for s = math.max(tonumber(from), skill), tonumber(to) - 1 do byLevel[s] = tonumber(id) end
        end
    end
    if next(byLevel) then return byLevel, kept end
    CharStore("kept")[name] = nil
end

CraftProfit.MUCH_BETTER = 0.5 -- the share of the route's crafts a recipe must save to count as much better
local function MuchBetter(crafts) return math.max(crafts * CraftProfit.MUCH_BETTER, 10) end

-- The crafts a recipe could save over the route's steps, on the levels where the
-- route (fast or not) would rather have it. Its learning fee isn't counted.
local function CraftsSaved(recipe, route, fast)
    Pause("route planning")
    local saved, time = 0, CraftTime(fast)
    for _, step in ipairs(route.steps) do
        for s = step.from, (step.recipe.mine and step.from or step.to) - 1 do
            local spend, chance, ups = PerLevel(recipe, s, time)
            local nowSpend, now, nowUps = PerLevel(step.recipe, s, time)
            if spend and Better(spend, chance, nowSpend, now) then
                saved = saved + 1 / (now * nowUps) - 1 / (chance * ups)
            end
        end
    end
    return saved
end

-- A route that stops short, planned on with as few of the unsure recipes (maybe) as
-- it takes: Plan(recipes) plans it with those. Nothing tells which of them a trainer
-- really teaches, so each one it keeps must be one it stops sooner without, or one that
-- saves much of its crafts. Returns the route; its without[input] is the plan without that recipe.
local function JoinUnsure(route, target, maybe, Plan, fast)
    local joined, has, time = {}, {}, CraftTime(fast)
    local function Join(input) joined[#joined + 1], has[input] = input, true end
    -- Past each stop with the recipe that goes furthest, then the one the route's mode prefers.
    while route.stuckAt do
        local at, best, far, spent, crafts = route.stuckAt, nil, nil, nil, nil
        for _, input in ipairs(maybe) do
            if not has[input] and input.learnAt <= at and input.grey > at then
                Pause("route planning")
                local to, spend, n = math.min(input.grey, target), 0, 0
                for s = at, to - 1 do
                    local one, chance, ups = PerLevel(input, s, time)
                    spend, n = spend + one, n + 1 / (chance * ups)
                end
                local d = best and to - far or 1
                if d == 0 then d = spent - spend end
                if d == 0 then d = crafts - n end
                if d == 0 then d = best.recipe.id - input.recipe.id end
                if d > 0 then best, far, spent, crafts = input, to, spend, n end
            end
        end
        if not best then break end
        Join(best)
        route = Plan(joined)
    end
    -- Then those that save much of what is left, the ones learned first first.
    local rest = {}
    for _, input in ipairs(maybe) do if not has[input] then rest[#rest + 1] = input end end
    local function Sooner(a, b)
        if a.learnAt ~= b.learnAt then return a.learnAt < b.learnAt end
        return a.recipe.id < b.recipe.id
    end
    table.sort(rest, Sooner)
    for _, input in ipairs(rest) do
        if CraftsSaved(input, route, fast) >= MuchBetter(route.skillCrafts) then
            Join(input)
            route = Plan(joined)
        end
    end
    -- What the later ones made needless goes again, until every one left is needed.
    table.sort(joined, Sooner)
    local without, dropped
    repeat
        without, dropped = {}, false
        for i = #joined, 1, -1 do
            local input = table.remove(joined, i)
            local plan = Plan(joined)
            local sooner = plan.stuckAt and plan.stuckAt < (route.stuckAt or target)
            if sooner or plan.skillCrafts - route.skillCrafts >= MuchBetter(plan.skillCrafts) then
                tinsert(joined, i, input)
                without[input] = plan
            else
                route, dropped = plan, true
            end
        end
    until not dropped
    route.without = without
    return route
end

-- What the player should know where the route ends, as { text, tip } each: why it stops
-- short of its target, that it needs a recipe no trainer visit showed (unsure), or that a
-- recipe it had to leave out would save most of its crafts.
-- blocked: the recipes left out, each { recipe, learned, learnAt, yellow, grey, skillUps,
-- cost, value, why = one of WHY, item (the one without a price), candidate (in the route
-- all the same, as far as held material goes) }.
-- maybe: the unsure recipes the route could still take (none when it stopped short: see
-- JoinUnsure); Plan(recipes) plans it again with those. stoppedAt: where it stopped without any.
local WHY = { skip = 1, price = 2, item = 3, unknown = 4 } -- the surest to help first
local function RouteNotices(profName, route, blocked, maybe, Plan, stoppedAt, fast)
    local notices, at = {}, route.stuckAt or route.mineAt
    local function Notice(text, tip) notices[#notices + 1] = { text = text, tip = tip } end
    local priced = "%s has no price yet. See it at a merchant, or let your auction add-on scan the auction house."
    local visited = Store("trainerUnavailable")[profName]
    -- Never sends the player back for a list they have read already.
    local unseen = visited and "Your trainer visits didn't show it. A trainer with every filter box ticked lists all it "
        .. "teaches: if yours doesn't have it, another trainer, a merchant, a quest or a drop may."
        or ("Open your %s trainer with Available and Unavailable ticked: what it teaches joins the route."):format(profName)
    if at then
        local best
        for _, b in ipairs(blocked) do
            if b.learnAt <= at and b.grey > at then
                local d = best and (WHY[best.why] - WHY[b.why])
                if d == 0 then d = b.grey - best.grey end
                if d == 0 then d = best.recipe.id - b.recipe.id end
                if not best or d > 0 then best = b end
            end
        end
        local stops = (route.stuckAt and "Stops at %d: " or "Mining ore from %d: "):format(at)
        local name = best and best.recipe.name
        local on = best and name .. " would take the route further. "
        if route.mineAt and not (best and (best.why == "skip" or best.why == "price")) then
            best = nil -- the mining step says it all
        elseif not best then
            local none = ("No recipe the route can use gives a point at %d. "):format(at)
            if visited then
                Notice(stops .. "no recipe seen so far goes further", none .. "Another trainer, such as one of a higher rank, "
                    .. "a merchant, a quest or a drop may teach one.")
            else
                Notice(stops .. "a trainer may teach what comes next", none .. unseen)
            end
        elseif best.why == "skip" then
            Notice(stops .. "you left out " .. name, on .. "Click the line at the end of the list to bring it back.")
        elseif best.why == "price" then
            Notice(stops .. name .. " needs a price", on .. priced:format(ItemName(best.item)))
        elseif best.why == "item" then
            Notice(stops .. name .. " isn't learned",
                on .. ("%s teaches it. "):format(ItemName(best.item)) .. priced:format("It"))
        else
            local source = T.GetRecipeSourceText and T.GetRecipeSourceText(best.recipe.id)
            local told = CraftProfit.SourceIsTrainer(source) == false
            Notice(stops .. name .. " isn't learned", on .. (told and "The game says where it comes from: " .. source or unseen))
        end
    end
    if stoppedAt then
        local needs -- the unsure recipe that takes the route past where it stopped, else the first
        for _, step in ipairs(route.steps) do
            local learn = step.recipe.learnInfo
            if learn and learn.unsure and (not needs or step.from <= stoppedAt and step.to > stoppedAt) then
                needs = step.recipe.recipe.name
            end
        end
        if needs then
            Notice(("Past %d you need %s: check that a trainer teaches it"):format(stoppedAt, needs),
                ("Nothing you know or a trainer has shown goes past %d. "):format(stoppedAt) .. unseen)
        end
    end
    if notices[1] then return notices end

    local least = MuchBetter(route.skillCrafts)
    local close = {}
    for _, input in ipairs(maybe) do
        if CraftsSaved(input, route, fast) >= least then close[#close + 1] = input end
    end
    if close[1] then -- only what the route would really use, costs counted
        for _, input in ipairs(Plan(close).learn) do
            if input.learnInfo.unsure then
                local with = Plan({ input })
                local saved = route.skillCrafts - with.skillCrafts
                if with.learn[1] and saved >= least then
                    local name = input.recipe.name
                    Notice(("%s would be faster, if a trainer teaches it"):format(name),
                        ("With %s the route takes about %d crafts instead of %d. "):format(name, with.skillCrafts, route.skillCrafts)
                        .. unseen)
                    return notices
                end
            end
        end
    end
    local best, most = nil, least
    for _, b in ipairs(blocked) do
        if b.why == "price" and not b.candidate then
            local saved = CraftsSaved(b, route, fast)
            if saved >= most then best, most = b, saved end
        end
    end
    if best then
        local name = best.recipe.name
        Notice(name .. " has no price yet, so it was left out", ("%s could save up to %d of the route's %d crafts, if it is cheap enough. ")
            :format(name, most, route.skillCrafts) .. priced:format(ItemName(best.item)))
    end
    return notices
end

-- Whether a recipe's cooldown runs now. The game only answers with its profession open.
local function CoolingDown(id)
    if not (T.GetRecipeCooldown and CraftProfit.CooldownCrafts(id)) then return false end
    local left = Rank(Ask("recipe details", T.GetRecipeCooldown, id))
    return left ~= nil and left > 0
end

-- The tools and stations of a route's crafts, for CraftProfit.Shopping, which asks before each
-- craft (its last argument) and so knows what earlier steps made. Fills route.before (see
-- RouteOrder) with { kind = "station", station = { name, step, recipe } }, one for each station,
-- and { kind = "tool", tool } for each tool the player lacks, the cheapest way to get it:
--   tool = { name, step, recipe (what needs it), cost (nil when unknown), reagents,
--   input, output, late (its recipe needs more skill than the step has) when it is made
--   here, or item, source ("vendor" or "AH") when it is bought }.
-- What a tool made here needs itself, or a craft for its materials, comes before the tool.
-- A tool counts as had when the game says so (met: the bags, whatever stands in for it), when
-- the bags or bank hold one, or when an earlier step made one. route.had[name] = { item, name }
-- is the one looked for: the tool itself, or the better rod found instead (see AwayTool).
-- RecipeFor(name): the recipe that makes a tool, as a route input, and all of its profession.
local function FindTools(route, recipes, RecipeFor, Had, unitCost)
    local seen, need = {}, {}
    route.before, route.had = {}, {}
    for _, step in ipairs(route.steps) do
        for _, reagent in ipairs(step.recipe.reagents) do
            need[reagent.id] = (need[reagent.id] or 0) + reagent.count * step.crafts
        end
    end
    -- by: the step the row is for, or the tool, whose own row it goes before.
    local function Row(step, row, by)
        local rows = route.before[step] or {}
        route.before[step] = rows
        local at = #rows + 1
        for i, other in ipairs(rows) do if other.tool and other.tool == by then at = i end end
        tinsert(rows, at, row)
    end
    -- An enchanting rod stands in for every lower one: "Runed Golden Rod" for "Runed Silver Rod".
    -- ponytail: told by the English names; elsewhere only one in the bags counts (met).
    local function BetterRod(name, made, Left)
        local first, last = name:match("^(%S+) %S+ (%S+)$")
        if not (first and made) then return nil end
        local yellow = CraftProfit.YellowGrey(made.id, nil, made.grey) or 0
        for _, r in ipairs(recipes) do
            local a, b = r.name:match("^(%S+) %S+ (%S+)$")
            if a == first and b == last and r.output and (CraftProfit.YellowGrey(r.id, nil, r.grey) or 0) > yellow
                and Left(r.output) > 0 then
                return r
            end
        end
    end
    local function Find(name, recipe, step, Left)
        local input, made = RecipeFor(name)
        if not made then Pause("item lookup by name") end
        local item = made and made.output or ScarletUI:PriceItemID(name)
        local better = Left(item or name) == 0 and BetterRod(name, made, Left)
        route.had[name] = better and { item = better.output, name = better.name } or { item = item or name, name = name }
        if better or Left(item or name) > 0 then return nil end
        local tool = { name = name, step = step, recipe = recipe, reagents = NONE }
        local price, cost = item and RouteBuy(item), input and 0
        for _, reagent in ipairs(input and input.reagents or NONE) do
            local short = math.max(reagent.count - math.max(Had(reagent.id) - (need[reagent.id] or 0), 0), 0)
            local each = short > 0 and unitCost(reagent.id) or 0
            cost = cost and (short == 0 or each > 0) and cost + short * each or nil
        end
        local late = input and not input.learned and input.learnAt > step.from
        if input and (not price or not late and cost and cost + (input.learned and 0 or input.learnCost) <= price) then
            tool.input, tool.output, tool.reagents, tool.cost, tool.late = input, item, input.reagents, cost, late
            local listed = input.learned
            for _, other in ipairs(route.learn) do
                if other.recipe == input.recipe then listed, tool.input = true, other end
            end
            if not listed then
                input.forTool = true
                route.learn[#route.learn + 1] = input
                route.recipesCost = route.recipesCost + input.learnCost
            end
        elseif price then
            tool.item, tool.cost, tool.source = item, price, PriceSource(item) == "vendor" and "vendor" or "AH"
        end
        return tool
    end
    local function Needs(recipe, step, Left, by)
        recipe = recipe.recipe or recipe
        local found = {}
        if recipe.id == MINE.recipe.id then return found end
        local tools, stations = Requirements(recipe.id)
        for _, name in ipairs(stations) do
            if not seen[name] then
                seen[name] = true
                Row(step, { kind = "station", station = { name = name, step = step, recipe = recipe } }, by)
            end
        end
        for _, need in ipairs(tools) do
            if not need.met and not seen[need.name] then
                local tool = Find(need.name, recipe, step, Left)
                if tool then
                    seen[need.name] = true -- first: two tools may need each other
                    Row(step, { kind = "tool", tool = tool }, by)
                    for _, first in ipairs(tool.input and Needs(tool.input, step, Left, tool) or NONE) do
                        found[#found + 1] = first
                    end
                    found[#found + 1] = tool
                end
            end
        end
        return found
    end
    return Needs
end

-- The route and the notes on what it left out, in plain words.
local function BuildRoute(name, prof, target)
    local skill, skip, bounds, seen = prof.skill or 0, CharStore("skip"), CharStore("bounds"), crafts
    unnamed, counted = {}, {}
    local held, fees = counted, {}
    local function Had(id) -- read once a build
        if not held[id] then held[id] = Owned(id) end
        return held[id]
    end
    if indexedAt ~= scanVersion then
        indexedAt = scanVersion
        -- A pass that runs past this frame looks again when it ends, and redraws
        -- the route if it named a recipe item the route looked for (see Unchanged).
        ScarletUI.Pause(2, "price name index") -- its own budget a frame
        ScarletUI:IndexPriceItemNames(function()
            local found = false
            for recipeName in pairs(unnamed) do found = found or RecipeItem(recipeName, true) end
            if found then
                Changed()
            elseif not (pageList and pageList.job) then -- a build under way asks the client itself
                bagVersion = bagVersion + 1
            end
            Refresh()
        end)
    end
    -- Known by name: a recipe the player knows under any of its IDs (the game can
    -- list an unlearned twin beside it, saved with the scan, so a reload keeps it),
    -- or learned since the last scan. A known recipe is never learned again: its
    -- unlearned twins are left out, so no Learn row or fee comes from them, whatever
    -- the trainer records say. Those records stay: they are account-wide, and an
    -- alt that hasn't learned the recipe still needs its fee and skill.
    -- Among recipes of one name the player doesn't know, the one that turns grey first is
    -- the game's own; the others are dead copies (the trainer and item records, kept by
    -- name, would fit them all), so they are left out too: real[name] is its ID.
    local byOutput, names, known, knows, real, realGrey = {}, {}, {}, {}, {}, {}
    for _, r in ipairs(prof.recipes) do
        Pause("known recipes")
        knows[r] = Known(r)
        if knows[r] then known[r.name] = true end
        local _, grey = CraftProfit.YellowGrey(r.id, nil, r.grey)
        local best = realGrey[r.name]
        if grey and (not best or grey < best or grey == best and r.id < real[r.name]) then
            real[r.name], realGrey[r.name] = r.id, grey
        end
    end
    -- Mining: ore gives points where no recipe does. Told by every miner's first recipe, in any language.
    local SMELT_COPPER, mine = 2657, false
    for _, r in ipairs(prof.recipes) do
        Pause("known recipes")
        names[r.name] = true
        mine = mine or r.id == SMELT_COPPER
        -- Not from a recipe with a cooldown: the shopping list may need many.
        if knows[r] and r.output and not CraftProfit.CooldownCrafts(r.id) then
            byOutput[r.output] = byOutput[r.output] or {}
            tinsert(byOutput[r.output], r)
        end
    end
    local unitCost, via = CraftProfit.UnitCoster(RouteBuy, byOutput)
    local function Value(id) return CraftProfit.SaleValue(nil, VendorSell(id)) end

    -- Only recipes the route could use are candidates. Silently left out: ones
    -- learned only at or past the target, unlearned ones with no known way to learn
    -- them, that need a specialization the player lacks or that have a cooldown
    -- (never worth learning for the craft or two the route allows), and ones needing a material with no price now (not on the auction
    -- house, at no merchant seen, not craftable from priced materials) that
    -- isn't held. Every held material counts as free, up to the units
    -- held (shared by all recipes); past that a unit costs its price, so the
    -- route prefers recipes that use up what is held. Unpriced held material
    -- needs a craft's worth held.
    -- Recipes a trainer may teach though none showed them (unsure) wait in maybe.
    local inputs, unlearned, skipped, rescan, stock, estimated = {}, 0, 0, false, {}, 0
    local doubtUpTo = DoubtUpTo(name, prof.recipes, knows)
    local maybe, blocked = {}, {} -- blocked: see RouteNotices
    local function Block(r, learned, learnAt, why, item)
        local yellow, grey = CraftProfit.YellowGrey(r.id, bounds[r.id], r.grey, learnAt)
        local entry = { recipe = r, learned = learned, learnAt = learned and 0 or learnAt or yellow, yellow = yellow,
            grey = grey, skillUps = r.skillUps, cost = 0, value = 0, why = why, item = item }
        blocked[#blocked + 1] = entry
        return entry
    end
    for _, r in ipairs(prof.recipes) do
        Pause("route recipes")
        local learned = knows[r]
        if not learned then unlearned = unlearned + 1 end
        local _, grey = CraftProfit.YellowGrey(r.id, nil, r.grey)
        local allowed = CraftProfit.CooldownCrafts(r.id, learned and CoolingDown(r.id))
        if not learned and (known[r.name] or grey and real[r.name] ~= r.id) then
            -- an unlearned twin of a known recipe, or of the real one: that one stands for it
        elseif not learned and allowed then -- a cooldown
        elseif not grey then
            rescan = true
        elseif grey > skill and skip[r.id] then
            skipped = skipped + 1
            Block(r, learned, nil, "skip")
        elseif grey > skill then
            -- Learned since the scan: no fee, but where it was learned still bounds its yellow estimate.
            local seen = r.learned == false and LearnInfo(name, r, fees, names, doubtUpTo) or {}
            local learn = learned and {} or seen
            local unsold, limits, prices, unpriced = false, nil, nil, nil
            if allowed then -- its crafts count as a held material nobody sells: one each
                local key = "crafts of " .. r.id
                limits, stock[key] = { [key] = 1 }, allowed
            end
            for _, reagent in ipairs(r.reagents) do
                local id = reagent.id
                local price, held = unitCost(id), Had(id)
                unpriced = unpriced or not price and id
                if held > 0 and (price or held >= reagent.count) then
                    limits, prices = limits or {}, prices or {}
                    limits[id], stock[id], prices[id] = (limits[id] or 0) + reagent.count, held, price
                elseif not price then
                    unsold = true
                end
            end
            local late = (learn.learnAt or 0) >= target or learn.lacks
            local unknown = not learned and not (learn.cost and learn.learnAt)
            local block
            if late then
                block = nil -- nothing the player does would bring it in below the target
            elseif unknown and learn.itemOnly then
                block = nil -- a merchant, a quest or a drop, or gone from the game: nothing tells which
            elseif unknown then
                block = Block(r, false, learn.learnAt, learn.itemID and "item" or "unknown", learn.itemID)
            -- A material that binds when picked up is never sold: no price to wait for.
            elseif unpriced and not allowed and select(14, ItemInfo(unpriced)) ~= 1 then
                block = Block(r, learned, learn.learnAt, "price", unpriced)
                block.candidate = not unsold
            end
            if not (late or unsold or unknown) then
                local function Cost(id) return limits and limits[id] and 0 or unitCost(id) end
                local cost, value = CraftProfit.Evaluate(r, Cost, Value)
                local yellow, _, exact = CraftProfit.YellowGrey(r.id, bounds[r.id], r.grey, seen.learnAt)
                if not exact then estimated = estimated + 1 end
                local into = not learned and learn.unsure and maybe or inputs
                into[#into + 1] = {
                    recipe = r, reagents = r.reagents, output = r.output, yield = r.yield, learned = learned, grey = grey, yellow = yellow, exact = exact,
                    cost = cost, value = value, skillUps = r.skillUps, limits = limits, prices = prices,
                    learnAt = learn.learnAt, learnCost = learn.cost, learnInfo = learn, unseen = learn.unseen,
                }
            end
        end
    end

    -- Past the rank's cap the route plans on as if each next rank were trained
    -- there: a rank row at each cap it passes, its fee counted when a trainer showed it.
    local caps, breaks = CraftProfit.RankCaps(prof.max or 0, target), {}
    for _, c in ipairs(caps) do breaks[c] = true end
    -- Both routes are planned, so each choice can show what it costs and saves.
    local fast = Cache().routeFast and true or false
    local routes, stopped = {}, {}
    -- What was bought for one of them keeps that one as it was (see KeepRoute).
    local keptIDs, kept = CraftProfit.KeptRoute(name, skill)
    -- A recipe no trainer has shown keeps its levels only while no visit has said more about it: nothing
    -- was bought for it (see Shopping).
    local keep = {}
    if kept then
        local byID = {}
        for _, input in ipairs(inputs) do byID[input.recipe.id] = input end
        for s, id in pairs(keptIDs) do
            local input = byID[id]
            if input and (not input.unseen or kept.waits and kept.waits[id] == input.unseen) then keep[s] = input end
        end
        if not next(keep) then kept = nil end
    end
    local function PlanWith(more, f)
        local all = {}
        for _, input in ipairs(inputs) do all[#all + 1] = input end
        for _, input in ipairs(more) do all[#all + 1] = input end
        return CraftProfit.Route(skill, target, all, stock, breaks, f, mine, nil, kept and kept.fast == f and keep or nil)
    end
    for _, f in ipairs({ false, true }) do
        routes[f] = PlanWith(NONE, f)
        -- Only a route that stops short takes the recipes a trainer may teach: one that
        -- reaches its target stays as it is.
        if maybe[1] and routes[f].stuckAt then
            stopped[f] = routes[f].stuckAt
            routes[f] = JoinUnsure(routes[f], target, maybe, function(more) return PlanWith(more, f) end, f)
        end
    end
    -- The recipe that makes a tool, as a route input when the player has it or can learn it, and as scanned.
    local function RecipeFor(toolName)
        for _, r in ipairs(prof.recipes) do
            if r.name == toolName and r.output and (knows[r] or not known[r.name] and (real[r.name] or r.id) == r.id) then
                local learn = knows[r] and NONE or LearnInfo(name, r, fees, names, doubtUpTo)
                if not knows[r] and (not (learn.cost and learn.learnAt) or learn.lacks or learn.unsure) then return nil, r end
                return { recipe = r, reagents = r.reagents, learned = knows[r], learnAt = learn.learnAt, learnCost = learn.cost,
                    learnInfo = learn, unseen = learn.unseen }, r
            end
        end
    end
    for f, r in pairs(routes) do
        r.ranks = {}
        for _, c in ipairs(caps) do
            if c >= skill and c < (r.stuckAt or target) then
                local rank = RankAt(name, c)
                r.ranks[#r.ranks + 1] = rank
                r.recipesCost = r.recipesCost + (rank.cost or 0)
            end
        end
        local stays, reused, short = kept and kept.fast == f, nil, nil
        -- Whether each material is made or bought, as it was when a kept route was bought for.
        r.make = {}
        for id, how in pairs(stays and kept.make or NONE) do r.make[id] = how end
        function r.via(id)
            local how = r.make[id]
            if how == nil or how == false and not RouteBuy(id) then
                local recipe = via(id)
                if how == nil then r.make[id] = recipe and recipe.id or false end
                return recipe
            end
            for _, recipe in ipairs(how and byOutput[id] or NONE) do
                if recipe.id == how then return recipe end
            end
        end
        -- A recipe that joined since everything was bought, such as one a trainer has shown by now, still
        -- needs its materials: nothing ran out.
        local had, joined = stays and kept.had or nil, false
        for _, step in ipairs(had and r.steps or NONE) do
            joined = joined or not step.recipe.unseen and not had.recipes[step.recipe.recipe.id]
        end
        local paid
        local function Shop()
            r.buys, r.crafts, r.spend, reused, short, r.spareSpend, paid, r.later, r.laterSpend = CraftProfit.Shopping(r.steps, RouteBuy, r.via, Had,
                FindTools(r, prof.recipes, RecipeFor, Had, unitCost),
                CraftProfit.Reserve(r.steps, r.via, Had, stays and kept.again), stays and kept.stocked, had and had.items)
        end
        Shop()
        if stays and kept.stocked and short and not kept.again and not joined then
            kept.again = true
            Shop()
        end
        if stays and kept.got then
            local all = not short
            for _, buy in ipairs(r.buys) do all = all and buy.buy == 0 end
            if all then
                kept.had = r.later[1] and { items = {}, recipes = {} } or nil
                for _, buy in ipairs(kept.had and r.buys or NONE) do kept.had.items[buy.id] = true end
                for _, step in ipairs(kept.had and r.steps or NONE) do kept.had.recipes[step.recipe.recipe.id] = not step.recipe.unseen or nil end
            end
            kept.stocked = all or (joined or not short) and kept.stocked or nil
        end
        -- A row's gold is what the list buys for it, less what vendors pay for what it makes: the
        -- rows and fees add up to the total.
        for _, step in ipairs(r.steps) do step.cost = (paid[step] or 0) - step.crafts * step.recipe.value end
        for _, rows in pairs(r.before) do
            for _, row in ipairs(rows) do
                if row.tool then row.tool.cost = row.tool.cost and (paid[row.tool] or 0) end
            end
        end
        -- What an earlier step made and this one uses isn't sold.
        r.keep = {}
        for _, use in ipairs(reused) do
            local value = Value(use.id)
            r.sales = r.sales - use.count * value
            if use.by.cost then use.by.cost = use.by.cost + use.count * value end
            if not r.keep[use.id] then tinsert(r.keep, use.id) end
            r.keep[use.id] = (r.keep[use.id] or 0) + use.count
        end
        -- In all, from here on: what the usual crafts still need bought, as on the shopping list,
        -- and what waits for a trainer, so that it is the sum of what the footer names.
        r.materials = r.spend - r.spareSpend + r.laterSpend
        r.unknown, r.todo = CraftProfit.Unknown(r)
        r.total = r.materials - r.sales + r.recipesCost
    end
    -- Each level's pick keeps to FAST_CAP; fees, tools and rounding are only known now. Past it for
    -- the crafts the whole route saves, Fast is the Cheap route.
    local slow, quick = routes[false], routes[true]
    if not (kept and kept.fast) and slow.stuckAt == quick.stuckAt
        and quick.total - slow.total > CraftProfit.FAST_CAP * (slow.skillCrafts - quick.skillCrafts) then
        routes[true] = slow
    end
    -- Once bought for, the fast route can cost less than a cheap one that still has to buy: then it is the cheap one too.
    if routes[true].total < slow.total and not (kept and not kept.fast) and slow.stuckAt == quick.stuckAt then
        routes[false] = routes[true]
    end
    local route = routes[fast]
    route.fast, route.cheapRoute, route.fastRoute = fast, routes[false], routes[true]
    route.kept = kept and kept.fast == fast and kept or nil
    route.notices = RouteNotices(name, route, blocked, stopped[fast] and {} or maybe,
        function(more) return PlanWith(more, fast) end, stopped[fast], fast)
    local cooling = {}
    for _, step in ipairs(route.steps) do
        local recipe = step.recipe.recipe
        local allowed, hours = CraftProfit.CooldownCrafts(recipe.id)
        if allowed and not cooling[recipe.id] then
            cooling[recipe.id] = true
            tinsert(route.notices, { text = ("%s has a %s cooldown"):format(recipe.name, CooldownText(hours)),
                tip = ("After a craft you wait before the next one, so the route plans %s of it at most.")
                    :format(Plural(allowed, "craft")) })
        end
    end
    route.atCap = route.ranks[1] ~= nil and route.ranks[1].at == skill

    -- The plan's recipes and ranges, kept so a trainer visit can tell whether its exact
    -- skills changed them (RecordTrainer keeps the plan from before the visit).
    local plan = {}
    for _, step in ipairs(route.steps) do plan[#plan + 1] = ("%d:%d-%d"):format(step.recipe.recipe.id, step.from, step.to) end
    plan = table.concat(plan, ",")
    CharStore("routePlan")[name] = plan
    local rerouted = Rerouted(name, skill, target, fast, plan, seen, route.make)
    -- What the list asks for, and how much of it the player had: more of it later was bought.
    local wants = {}
    for _, buy in ipairs(route.buys) do if buy.buy > 0 then wants[buy.id] = Had(buy.id) end end
    for _, input in ipairs(route.learn) do
        local id = input.learnInfo.itemID
        if id then wants[id] = Owned(id) end
    end
    lastPlan.wants = wants
    for _, input in ipairs(route.learn) do
        lastPlan.waits = lastPlan.waits or {}
        lastPlan.waits[input.recipe.id] = input.unseen
    end
    -- Whether the visit changed the plan is decided once, at the first build
    -- after it; the note lasts while the plan stays as the visit left it, so a
    -- later change (materials bought, a scan, the target) never blames the trainer.
    local visit = CharStore("trainerVisit")[name]
    if visit and visit.after == nil then
        visit.changed, visit.after = visit.before ~= plan, plan
    end
    if visit and not (visit.changed and visit.after == plan) then
        CharStore("trainerVisit")[name], visit = nil, nil
    end

    -- Each note is one short line; its tooltip (tip: a string or a function adding lines) has the detail.
    local notes = {}
    local function Note(text, tip) notes[#notes + 1] = { text = text, tip = tip } end
    if skill >= (prof.max or 0) and not route.atCap then Note("Your rank ends at this skill: train the next rank to go on") end
    if visit then
        Note("Route changed: your trainer showed the real skills and prices",
            "Some skills and prices were guesses until this visit. With the real ones other recipes suit the route better.")
    elseif rerouted then
        Note("Route changed to fit your skill and materials now",
            "With the skill and materials you have after your last crafts, other recipes suit the rest of the route better.")
    end
    if route.keep[1] then
        Note("Keep what you make: later steps use some of it", function()
            for _, id in ipairs(route.keep) do
                GameTooltip:AddLine(("Keep %d %s"):format(route.keep[id], ItemName(id)), 1, 1, 1)
            end
        end)
    end
    if rescan then Note("Open this profession's window so the route can read it") end
    if prof.greyOff then
        Note(("The skill where %s turn grey is a rough guess"):format(Plural(prof.greyOff, "recipe")),
            "The game's grey levels don't match the colours of these recipes, so their chances of a skill point are rough guesses.")
    end
    if unlearned == 0 then
        Note("Only recipes you know: the game lists no others here",
            "The game lists no recipes you haven't learned here, so the route only uses the ones you know.")
        local seen = 0
        Pause("trainer fees")
        for recipeName, record in pairs(Store("learn")) do
            if record.prof == name and not names[recipeName] then seen = seen + 1 end
        end
        if seen > 0 then
            Note(("Your trainer showed %s the game doesn't list"):format(Plural(seen, "recipe")),
                "The route can't use them.")
        end
    end
    -- With the shipped table the route plans trainer recipes without the visit.
    if unlearned > 0 and not CraftProfit.THRESHOLDS and not TrainerSeen(name, skill) then
        Note("See your trainer, with Unavailable ticked, to add its recipes",
            "Recipes the trainer teaches above your skill join the route once the trainer has shown "
            .. "them, with their price and skill. It lists them only while Unavailable is ticked. One visit is enough.")
    end
    for _, input in ipairs(route.learn) do
        if CraftProfit.TrainerTells(input.learnInfo) then
            Note("\"About\" skills and prices are guesses: see your trainer before you buy",
                "You haven't seen these recipes at a trainer yet, so the route guesses the skill they need and what they cost. "
                .. "Visit your trainer once to see the real ones: the route and its shopping list may change then.")
            break
        end
    end
    if estimated > 0 then
        Note("Some craft counts are rough guesses", "The game doesn't tell at which skill a recipe turns yellow, so it is "
            .. "judged from the colours seen as you level.")
    end
    return route, notes, skipped
end

-- At the cap the default target is the next rank's cap; a target past the cap
-- plans the ranks between (see BuildRoute). A saved target already reached
-- (such as the old cap, which the box used to save on any focus loss) counts as unset.
local function Target(name, prof)
    local skill, cap = prof.skill or 0, prof.max or 0
    local target = CharStore("targets")[name]
    if not target or target <= skill then target = skill < cap and cap or cap + CraftProfit.RANK_STEP end
    return math.min(math.max(target, skill + 1), math.max(cap, CraftProfit.MAX_SKILL))
end

-- A route's name, gold and skill-up crafts for its choice box: the chosen one's name gold, the other's grey.
-- (Gold's own colour codes end in |r, so a colour can't wrap the whole text.)
function CraftProfit.ChoiceText(label, route, chosen)
    return ("%s%s:|r %s, %s"):format(chosen and "|cffffd100" or "|cff999999", label,
        CraftProfit.Paid(route.total), Plural(route.skillCrafts, "craft"))
end

-- What of a route has no known price yet, as { recipes, ranks, tools, materials = true }, nil for
-- nothing; and whether anything is left to buy or learn.
function CraftProfit.Unknown(route)
    local unknown, todo = {}, false
    local function See(kind, known) unknown[kind], todo = unknown[kind] or not known or nil, true end
    for _, input in ipairs(route.learn) do See("recipes", not input.learnInfo.feeUnknown) end
    for _, rank in ipairs(route.ranks) do See("ranks", rank.cost) end
    local isTool = {}
    for _, rows in pairs(route.before) do
        for _, row in ipairs(rows) do
            if row.tool then
                See("tools", row.tool.cost)
                if row.tool.item then isTool[row.tool.item] = true end
            end
        end
    end
    for _, buy in ipairs(route.buys) do
        if buy.buy > 0 and not isTool[buy.id] then See("materials", buy.cost) end
    end
    return next(unknown) and unknown or nil, todo
end

-- What the route takes now and gives back later. line: for the line under the list, which has no room
-- for the spares beside what has no known price or what waits for a trainer.
function CraftProfit.FooterText(route, line)
    local first, spare, later = route.spend + route.recipesCost, route.spareSpend or 0, route.laterSpend or 0
    local kind = route.unknown and next(route.unknown)
    if kind then kind = (next(route.unknown, kind) and "things" or kind) .. " with no known price" end
    local text
    if first >= 0.5 then
        text = ("You pay %s first%s%s."):format(CraftProfit.Gold(first),
            spare >= 0.5 and not (line and kind) and (", %s of it for spare materials"):format(CraftProfit.Gold(spare)) or "",
            kind and ", plus " .. kind or "")
    else
        text = kind and ("You still pay for %s."):format(kind) or route.todo and "You pay nothing first." or "You have all it needs."
    end
    -- The line's words are fewer with a third amount in it.
    local short = line and later >= 0.5
    if short and first >= 0.5 then
        text = ("You pay %s first, later %s%s."):format(CraftProfit.Gold(first), CraftProfit.Gold(later), kind and " and " .. kind or "")
    elseif later >= 0.5 then
        text = text .. (short and " Later %s more." or " Later about %s more, for recipes no trainer has shown you yet."):format(CraftProfit.Gold(later))
    end
    return text .. (route.sales >= 0.5 and (short and " Vendors pay you %s." or " Vendors then pay you %s."):format(CraftProfit.Gold(route.sales)) or "")
end

local function StepColor(input, s)
    if s < input.yellow then return COLORS.optimal end
    if s < (input.yellow + input.grey) / 2 then return COLORS.medium end
    return COLORS.easy
end

-- The selected profession's route as list rows.
local function RouteEntries()
    local name = Cache().selected
    local prof = Cache().professions[name]
    if not prof then return nil, {} end
    local route, notes, skipped = BuildRoute(name, prof, Target(name, prof))
    local entries = {}
    local function Add(entry) entries[#entries + 1] = entry end
    for _, item in ipairs(CraftProfit.RouteOrder(route)) do
        if item.kind == "learn" then
            local input = item.input
            local learn = input.learnInfo
            local source = learn.source == "AH" and "AH " .. AgeText(learn.days) or learn.unseen and "not seen"
                or SourceText(learn.source)
            Add({ kind = "learn", input = input, route = route, recipe = input.recipe, icon = input.recipe.icon,
                name = "Learn " .. input.recipe.name, color = { 1, 0.82, 0 },
                cols = { source, "at " .. LearnSkill(input),
                    learn.feeUnknown and "price unknown" or CraftProfit.Paid(learn.cost, learn.estimated) },
                colors = { (learn.old or learn.unseen) and OLD or GREY, learn.estimated and OLD or nil, learn.estimated and OLD or nil } })
            if learn.unseen and learn.unseen ~= "new" then
                Add({ kind = "note", name = CraftProfit.NotTaught(learn), color = OLD, tip = "You read the whole list of what "
                    .. "your trainer teaches, and this recipe isn't on it. Once another trainer shows it, the route takes the real skill and price. "
                    .. "Right-click the line above to plan without it." })
            end
        elseif item.kind == "rank" then
            local rank = item.rank
            local named, source = CraftProfit.RANKS[rank.to], rank.source
            local text = source and (source.quest and "Quest: " or "Read ") .. source.name
                or named and ("Train %s %s"):format(named.name, name) or ("Train %s to %d"):format(name, rank.to)
            if rank.level and (source or BelowRank(rank)) then text = ("%s (level %d)"):format(text, rank.level) end
            Add({ kind = "rank", rank = rank, color = { 1, 0.82, 0 }, name = text,
                cols = { source and (source.quest and "quest" or "book") or "trainer", "at " .. rank.at,
                    rank.cost and CraftProfit.Paid(rank.cost, rank.estimated) or "price unknown" },
                colors = { GREY, nil, (rank.estimated or not rank.cost) and OLD or nil } })
        elseif item.kind == "station" then
            local station = item.station
            Add({ kind = "station", station = station, name = "Work at: " .. station.name, color = { 1, 0.82, 0 },
                cols = { "station", "at " .. station.step.from }, colors = { GREY } })
        elseif item.kind == "tool" then
            local tool = item.tool
            local icon = tool.item or tool.output
            Pause("item icon")
            Add({ kind = "tool", tool = tool, recipe = tool.input and tool.input.recipe,
                icon = icon and select(5, C_Item.GetItemInfoInstant(icon)), color = { 1, 0.82, 0 },
                name = (tool.input and "Make " or tool.source and "Buy " or "Get ") .. tool.name
                    .. (tool.late and (" (skill %s)"):format(LearnSkill(tool.input)) or ""),
                cols = { "tool", "at " .. tool.step.from, tool.cost and CraftProfit.Paid(tool.cost) or "price unknown" },
                colors = { GREY, tool.late and OLD or nil, not tool.cost and OLD or nil } })
        elseif item.step.recipe.mine then
            local step, after = item.step, nil
            for i, s in ipairs(route.steps) do if s == step then after = route.steps[i + 1] end end
            local learn = after and after.recipe.learnInfo
            Add({ kind = "mine", step = step, color = { 1, 0.82, 0 }, name = ("Mine ore to %s%d"):format(
                learn and learn.estimated and after.recipe.learnAt == step.to and "about " or "", step.to),
                cols = { ("%d-%d"):format(step.from, step.to), "mining" }, colors = { nil, GREY } })
        else
            local step = item.step
            local recipe = step.recipe.recipe
            Add({ kind = "step", step = step, recipe = recipe, icon = recipe.icon, name = recipe.name,
                color = StepColor(step.recipe, step.from),
                cols = { ("%d-%d"):format(step.from, step.to), (step.sure and "" or "about ") .. step.crafts, CraftProfit.Paid(step.cost) },
                colors = { nil, nil, step.cost <= 0 and { 0.3, 1, 0.3 } or nil } })
        end
    end
    -- Right under the steps, where the route ends, not with the notes below the shopping list.
    for _, notice in ipairs(route.notices) do Add({ kind = "note", name = notice.text, tip = notice.tip, color = OLD }) end
    if #route.buys > 0 then
        Add({ kind = "heading", name = "Shopping list", route = route, color = { 1, 0.82, 0 },
            cols = { nil, nil, CraftProfit.Paid(route.spend) } })
    end
    for _, buy in ipairs(route.buys) do
        local _, old = PriceSource(buy.id)
        Pause("item icon")
        Add({ kind = "buy", buy = buy, icon = select(5, C_Item.GetItemInfoInstant(buy.id)), name = ItemName(buy.id),
            cols = { buy.held > 0 and "have " .. buy.held or nil,
                (buy.buy > 0 and "buy " .. buy.buy or "enough") .. (buy.spare > 0 and (" (%d spare)"):format(buy.spare) or ""),
                buy.buy > 0 and (buy.cost and CraftProfit.Paid(buy.cost) or "price unknown") or nil },
            colors = { GREY, nil, old and OLD or nil } })
    end
    if route.later[1] then
        local waits, seen = {}, {}
        for _, step in ipairs(route.steps) do
            local id = step.recipe.recipe.id
            if step.recipe.unseen and not seen[id] then seen[id], waits[#waits + 1] = true, step.recipe.recipe.name end
        end
        Add({ kind = "note", color = OLD, name = #waits == 1 and ("Buy nothing for %s yet: no trainer has shown it to you"):format(waits[1])
            or "Buy nothing yet for the recipes no trainer has shown you", tip = function()
                GameTooltip:AddLine("Once a trainer shows them, the shopping list asks for what they need, now about:", 1, 1, 1, true)
                for _, item in ipairs(route.later) do
                    GameTooltip:AddDoubleLine(("%d %s"):format(item.count, ItemName(item.id)), item.cost and CraftProfit.Paid(item.cost) or "price unknown",
                        1, 1, 1, 1, 1, 1)
                end
            end })
    end
    for _, craft in ipairs(route.crafts) do
        Add({ kind = "craft", craft = craft, recipe = craft.recipe, icon = craft.recipe.icon,
            name = ("Make %d %s first"):format(craft.count * (craft.recipe.yield or 1), ItemName(craft.recipe.output)), color = GREY })
    end
    if skipped > 0 then
        Add({ kind = "reset", name = ("Click to bring back the %s you left out"):format(Plural(skipped, "recipe")), color = GREY })
    end
    if route.kept then
        Add({ kind = "replan", color = GREY, name = route.kept.got and "This stays the route you bought for. Click to plan it anew"
            or "This stays the route of your Auctionator list. Click to plan it anew" })
    end
    for _, note in ipairs(notes) do Add({ kind = "note", name = note.text, tip = note.tip, color = GREY }) end
    return prof, entries, route
end

-- The list's row i, made hidden. Its parts are made with a Pause between them; a
-- build dropped halfway leaves the row in list.half, which the next one finishes.
local function Row(list, i)
    if list.rows[i] then return list.rows[i] end
    local row = list.half
    if not row then
        Pause("row frames")
        row = CreateFrame("Button", nil, list.content)
        row:Hide()
        row.cols = {}
        list.half = row
    end
    local function Part(owner, key, method, layer, font)
        if not owner[key] then
            Pause("row frames")
            owner[key] = row[method](row, nil, layer, font)
        end
        return owner[key]
    end
    row:SetHeight(ROW_H)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
    row:SetPoint("RIGHT")
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    Part(row, "next", "CreateTexture", "BACKGROUND") -- lit on the Next step bar's row (ShowNext)
    row.next:SetAllPoints()
    row.next:SetColorTexture(0.54, 0.43, 0.1, 0.6)
    row.next:Hide()
    Part(row, "icon", "CreateTexture", "ARTWORK")
    row.icon:SetSize(16, 16)
    row.icon:SetPoint("LEFT", 2, 0)
    Part(row, "name", "CreateFontString", "OVERLAY", "GameFontHighlightSmall")
    row.name:SetPoint("LEFT", 22, 0)
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)
    for c in ipairs(COLUMNS) do Part(row.cols, c, "CreateFontString", "OVERLAY", "GameFontHighlightSmall") end
    row:SetScript("OnEnter", function(self)
        hovered = self
        ShowTooltip(self)
    end)
    row:SetScript("OnLeave", function()
        hovered = nil
        GameTooltip_Hide()
    end)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row:SetScript("OnClick", function(self, button)
        local entry = self.entry
        if entry.kind == "reset" or entry.kind == "replan" then
            if entry.kind == "reset" then wipe(CharStore("skip")) else CharStore("kept")[Cache().selected] = nil end
            Changed()
            Refresh()
        elseif button == "RightButton" and (entry.kind == "step" or entry.kind == "learn" and not entry.input.forTool) then
            -- Leave a recipe out of the route, such as one whose price looks wrong.
            CharStore("skip")[entry.recipe.id] = true
            GameTooltip:Hide()
            Changed()
            Refresh()
        elseif button ~= "LeftButton" then
            return
        elseif entry.kind == "step" or entry.kind == "craft" or entry.kind == "tool" and entry.recipe then
            -- Route rows: recipe steps and the shopping list's Craft first rows open, not Learn,
            -- Train or bought materials.
            OpenStepRecipe(entry.recipe)
        elseif not entry.kind and entry.recipe.learned ~= false then
            T.OpenRecipe(entry.recipe.id)
        end
    end)
    list.rows[i], list.half = row, nil
    return row
end

local WHITE = { 1, 1, 1 }
-- How far down the page the route's Next step bar starts, under the header strip's crease,
-- and the profit list's first row (its column headers sit 7 under the crease and 7 above the row's icon).
local BAR_TOP, PROFIT_TOP = 54, 68

-- Each writes to a widget of ours only when it shows something else already, so a
-- redraw touches just what changed.
local function Text(fs, text)
    if fs.was ~= text then
        fs.was = text
        fs:SetText(text)
    end
end
local function Color(fs, r, g, b)
    if fs.r ~= r or fs.g ~= g or fs.b ~= b then
        fs.r, fs.g, fs.b = r, g, b
        fs:SetTextColor(r, g, b)
    end
end
local function Icon(row, icon)
    if row.iconWas ~= (icon or false) then
        row.iconWas = icon or false
        row.icon:SetTexture(icon)
    end
end
local function NameRight(row, x)
    if row.nameRight ~= x then
        row.nameRight = x
        row.name:SetPoint("RIGHT", row, "RIGHT", x, 0)
    end
end

-- Puts a row's or the headers' columns where this list has them.
local function Columns(row, columns)
    if row.columns == columns then return end
    row.columns = columns
    for c, right in ipairs(columns) do row.cols[c]:SetPoint("RIGHT", row, "RIGHT", right, 0) end
end

local function DrawProfitRow(row, entry)
    local recipe = entry.recipe
    row.next:Hide()
    Columns(row, COLUMNS)
    NameRight(row, COLUMNS[1] - 70)
    Icon(row, recipe.icon)
    Text(row.name, recipe.name .. ((recipe.skillUps or 0) > 1 and (" (+%d)"):format(recipe.skillUps) or ""))
    Color(row.name, unpack(COLORS[recipe.difficulty] or WHITE))
    Text(row.cols[1], CraftProfit.Money(entry.cost))
    -- Marked when today's price is a spike; the tooltip says why.
    local spike = entry.spike
    Text(row.cols[2], (spike and "! " or "") .. CraftProfit.Money(entry.value))
    Color(row.cols[2], 1, spike and 0.5 or 1, spike and 0 or 1)
    Text(row.cols[3], CraftProfit.Money(entry.profit))
    Text(row.cols[4], entry.ret and ("%d%%"):format(math.floor(entry.ret + 0.5)) or "-")
    Color(row.cols[1], 1, 1, 1)
    local r, g, b = 1, 0.3, 0.3
    if not entry.profit then
        r, g, b = 0.6, 0.6, 0.6
    elseif entry.profit >= 0 then
        r, g, b = 0.3, 1, 0.3
    end
    Color(row.cols[3], r, g, b)
    if entry.ret then Color(row.cols[4], r, g, b) else Color(row.cols[4], 0.6, 0.6, 0.6) end
end

local function DrawRouteRow(row, entry)
    -- Notes run the full width; other rows stop short of the Skill column (cols[2]).
    Columns(row, CraftProfit.ROUTE_COLUMNS)
    NameRight(row, entry.cols and CraftProfit.ROUTE_COLUMNS[1] or -6)
    Icon(row, entry.icon)
    Text(row.name, entry.name)
    Color(row.name, unpack(entry.color or WHITE))
    -- The route's three columns take the right three; the first stays empty.
    Text(row.cols[1], "")
    for c = 1, 3 do
        Text(row.cols[c + 1], entry.cols and entry.cols[c] or "")
        Color(row.cols[c + 1], unpack(entry.colors and entry.colors[c] or WHITE))
    end
end

-- What a list's rows are built from, besides the prices and data that bump
-- `version` when they change (Changed): a list already drawn from the same key
-- is left as it is. It includes the time in 5-minute steps, for price ages.
-- Also returns the key without the bags' part, and what of it a build under way
-- can't outlive: the player's picks and changes that aren't a craft's (see RefreshList).
local version = 0
function Changed(byCraft)
    version = version + 1
    if not byCraft then otherChanges = otherChanges + 1 end
end

local function Key()
    local cache, settings = Cache(), Settings()
    if not cache.professions[cache.selected] then cache.selected = ProfessionNames()[1] end
    local name = cache.selected
    local prof = cache.professions[name]
    local parts = { tostring(name), version, math.floor(time() / 300) }
    local view
    if settings.route then
        view = ("route %s %s"):format(prof and Target(name, prof) or "-", cache.routeFast and "fast" or "cheap")
    else
        local key, ascending = SortKey()
        view = ("profit %s %s %s"):format(tostring(settings.showAll), key, tostring(ascending))
    end
    parts[#parts + 1] = view
    local rest = table.concat(parts, " ")
    -- The route counts what bags and bank hold.
    return settings.route and rest .. " " .. bagVersion or rest, rest, ("%s %d %s"):format(tostring(name), otherChanges, view)
end

-- A rounded box with a thin border: the tabs, the Next step bar and the route choices.
local BACKDROP = { bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 } }
local function Box(kind, parent)
    local box = CreateFrame(kind, nil, parent, "BackdropTemplate")
    box:SetBackdrop(BACKDROP)
    return box
end

-- Gold while selected, dark otherwise.
local function Light(box, on)
    if on then
        box:SetBackdropColor(0.23, 0.18, 0.07)
        box:SetBackdropBorderColor(0.79, 0.64, 0.29)
    else
        box:SetBackdropColor(0.08, 0.07, 0.05)
        box:SetBackdropBorderColor(0.36, 0.31, 0.22)
    end
end

-- The controls that say what the player picked: lit at once, before the rows follow.
local function LightChoices(list)
    local routeMode = Settings().route or false
    for i, tab in ipairs(list.tabs) do
        local on = (i == 1) == routeMode
        if tab.on ~= on then
            tab.on = on
            Light(tab.box, on)
            tab.label:SetFontObject(on and "GameFontHighlight" or "GameFontNormal")
        end
    end
    for _, choice in ipairs(list.choices) do
        local on = choice.fast == (Cache().routeFast or false)
        if choice.on ~= on then
            choice.on = on
            Light(choice, on)
            choice.dot:SetTexCoord(on and 0.25 or 0, on and 0.5 or 0.25, 0, 1)
        end
    end
end

-- The controls around the rows for this mode, headers included; nothing when they already are.
local function DrawFrame(list, routeMode)
    local key, ascending = SortKey()
    local export = routeMode and ScarletUI:CanMakeShoppingList() or false
    local frame = ("%s %s %s %s %s"):format(tostring(routeMode), tostring(Settings().showAll), key, tostring(ascending),
        tostring(export))
    if list.frameWas == frame then return end
    list.frameWas = frame
    list.showAll:SetShown(not routeMode)
    list.showAll:SetChecked(Settings().showAll)
    list.showAllLabel:SetShown(not routeMode)
    list.target:SetShown(routeMode)
    list.targetLabel:SetShown(routeMode)
    for _, choice in ipairs(list.choices) do choice:SetShown(routeMode) end
    list.bar:SetShown(routeMode)
    list.footer:SetShown(routeMode)
    list.export:SetShown(export)
    list.scroll:SetPoint("TOPLEFT", 10, -(routeMode and BAR_TOP + 116 or PROFIT_TOP))
    -- The route has no sorting; the profit list's sort stays saved for switching back.
    local headers = routeMode and { "Step", "", "Skill", "Crafts", "Gold" } or { "Recipe", "Cost", "Value", "Profit", "Return" }
    for i, header in ipairs(list.headers) do
        header:SetText(headers[i])
        if i > 1 then
            header:SetPoint("BOTTOMRIGHT", list.scroll, "TOPRIGHT", (routeMode and CraftProfit.ROUTE_COLUMNS or COLUMNS)[i - 1], 6)
        end
        header.button:SetShown(not routeMode)
        header.arrow:SetShown(not routeMode and SORT_KEYS[i] == key)
        -- The texture points down: highest first.
        header.arrow:SetTexCoord(0, 0.5625, ascending and 1 or 0, ascending and 0 or 1)
    end
end

-- The status line and what an empty list says. The scan's age moves on by itself.
local function DrawStatus(list)
    local prof = Cache().professions[Cache().selected]
    if prof and not prof.time then -- learned, not scanned yet
        list.status:SetText(("%d/%d   |cff999999not scanned|r"):format(prof.skill or 0, prof.max or 0))
        list.empty:SetText("Open this profession's window to scan its recipes.")
    elseif prof then
        list.status:SetText(("%d/%d   |cff999999scanned %s ago|r"):format(prof.skill or 0, prof.max or 0,
            SecondsToTime(math.max(time() - prof.time, 1))))
        list.empty:SetText("Nothing profitable or break-even with a skill-up right now.\n"
            .. "Tick Show all to see every recipe by profit.")
    else
        list.status:SetText("")
        list.empty:SetText("Open a profession window to scan its recipes.")
    end
end

-- The rows the scroll shows, first and last; a generous guess before it has a size.
local function InView(list)
    local top, height = list.scroll:GetVerticalScroll() or 0, list.scroll:GetHeight() or 0
    local first = math.floor(top / ROW_H) + 1
    return first, first + math.ceil((height > 0 and height or 600) / ROW_H)
end

-- Puts a finished build on screen. All that shows changes in this one frame: the
-- controls, the totals, every row in view and the Next step bar; rows scrolled out
-- of view follow in later frames if there are many. Each widget is written only
-- when it changed, so what is the same stays as it is.
local function Swap(list, prof, entries, route, action)
    DrawFrame(list, Settings().route or false)
    DrawStatus(list)
    list.route = route
    if route then
        local target = tostring(Target(Cache().selected, prof))
        if not list.target:HasFocus() and list.target:GetText() ~= target then list.target:SetText(target) end
        Text(list.total, CraftProfit.FooterText(route, true))
    else
        Text(list.total, "")
    end
    for _, choice in ipairs(list.choices) do
        Text(choice.text, route and CraftProfit.ChoiceText(choice.name, choice.fast and route.fastRoute or route.cheapRoute,
            choice.fast == route.fast) or choice.name)
    end

    local count, was = #entries, list.count or 0
    local first, last = InView(list)
    local function Place(i)
        local row, entry = list.rows[i], entries[i]
        if not entry then
            row:Hide()
            return
        end
        row.entry = entry
        if entry.kind then DrawRouteRow(row, entry) else DrawProfitRow(row, entry) end
        if not row:IsShown() then row:Show() end
    end
    list.count = math.max(count, was) -- until the rest is placed too
    for i = first, math.min(last, list.count) do Place(i) end
    if list.height ~= count then
        list.height = count
        list.content:SetHeight(math.max(count * ROW_H, 1))
    end
    list.empty:SetShown(count == 0 and not (route and prof))
    if action then ShowNext(list, action) end
    for i = 1, list.count do
        if i < first or i > last then
            Pause("rows out of view")
            Place(i)
        end
    end
    list.count = count
    if action then LightRow(list) end -- it may have been out of view
end

-- Whether a route drawn for other bags still stands: they hold as many of
-- everything it counted, and nothing new teaches a recipe it had no item for.
local function Unchanged(list)
    for id, n in pairs(list.counted) do
        if Owned(id) ~= n then return false end
    end
    for name in pairs(list.unnamed) do
        if RecipeItem(name) then return false end
    end
    return true
end

-- The whole build: runs in a coroutine (Pause in its loops), so a slow one spreads
-- over frames. The list on screen stays as it is until Swap.
local function Draw(list)
    -- Only the bags changed since the list was drawn, and not in what it counts.
    local same = list.drawnRest == list.jobRest and Settings().route and Unchanged(list)
    local prof, entries, route
    if not same then
        productMemo = {}
        Pause("profession menu")
        list.dropdown:GenerateMenu()
        if Settings().route then prof, entries, route = RouteEntries() else prof, entries = Entries() end
        for i = #list.rows + 1, #entries do Row(list, i) end
    end
    -- The bar's next step, read again if something changed it while this waited for a frame of its own.
    local action
    repeat
        local run = nextRun
        if Settings().route then action = NextAction(list, route or same and list.route or nil) end
        ScarletUI.Pause(CraftProfit.BUDGET, "drawing")
    until run == nextRun
    if same then return ShowNext(list, action) end
    list.drawnRest = nil -- until every row is placed
    Swap(list, prof, entries, route, action)
    list.drawnRest, list.counted, list.unnamed = list.jobRest, counted, unnamed
end

local scanJob, scanAgain -- see StartScan
local queued = false -- events are waiting in SetupCraftProfit's queue; it refreshes when it runs

-- Runs a list's build for this frame's BUDGET; it carries on next frame
-- through Continue (Step, timed as "Craft Profit list" in SetupCraftProfit).
-- list.busy holds while it does and for the frame it ends in: a scan waits for it (RunScan).
local Continue
local function Step(list, job, ...)
    if list.job ~= job then return end -- a newer build replaced it
    if not list:IsVisible() then
        list.job, list.busy = nil, nil -- not finished: drawnKey is nil, so showing it builds again
        return
    end
    list.busy = true
    local ok, more = ScarletUI:RunSlice(job, CraftProfit.BUDGET, ...)
    if not ok then
        list.job, list.busy = nil, nil
        error(more, 0)
    end
    if more then
        C_Timer.After(0, function() Continue(list, job) end)
        return
    end
    list.job, list.drawnKey = nil, list.jobKey
    local again = list.again
    list.again = nil
    C_Timer.After(0, function()
        if not list.job then list.busy = nil end
        -- Crafts went on while it ran: one more build for what is true now. A scan under
        -- way or events still coming in bring their own, once the skill and bags agree.
        if again and not scanJob and not queued then Refresh() end
    end)
    -- A row's tooltip follows the redraw, such as an item name that just loaded; in a frame of its own.
    if hovered then
        C_Timer.After(0, function()
            if hovered and hovered:IsVisible() then ShowTooltip(hovered) end
        end)
    end
end
Continue = Step

local syncing -- the profession lists are being read, over more than this frame
-- Brings a list up to date: nothing when it is drawn (or being built) from the
-- same key, else a build that starts now and runs on in later frames if needed.
-- A build under way is replaced when the player picked something else. When only
-- crafting or the bags moved on it finishes and shows first, and one more follows:
-- crafts coming faster than a build takes would never let one end.
local function RefreshList(list, tried)
    -- Also when the tab opens: SKILL_LINES_CHANGED may have come before this list existed.
    if not synced and not tried then
        if syncing then return end
        syncing = true
        ScarletUI:Spread("Craft Profit list", SyncProfessions, function()
            syncing = nil
            if list:IsVisible() then RefreshList(list, true) end
        end)
        return
    end
    local key, rest, picks = Key()
    LightChoices(list)
    if key == (list.job and list.jobKey or list.drawnKey) then
        if list.job then
            nextRun = nextRun + 1 -- where the player is may have changed: the build looks again
        else
            DrawStatus(list)
            UpdateNext(list)
        end
        return
    end
    if list.job and list.jobPicks == picks then
        list.again = true
        return
    end
    if not list.drawnRest then DrawStatus(list) end -- nothing on screen to keep in step with
    local job = coroutine.create(Draw)
    list.job, list.jobKey, list.jobRest, list.jobPicks, list.drawnKey, list.again = job, key, rest, picks, nil, nil
    Step(list, job, list) -- the first resume hands Draw its list
end

function Refresh()
    if pageList and pageList:IsVisible() then RefreshList(pageList) end
end

local function ShoppingListName(name) return "Scarlet UI: " .. name end

-- The route's shopping list as Auctionator shopping list "Scarlet UI: <profession>",
-- for buying on any character (the lists are account-wide). Exporting again replaces
-- it: the name holds no skill range, as Auctionator's API can't delete the old list.
-- Only what the route buys, each at most at the route's price: first the recipe
-- items it learns from that the auction house sells, then the materials.
local function ExportShoppingList(list)
    local name, route = Cache().selected, list.route
    if not (name and route) then return end
    local items, loading, unknown = {}, false, 0
    local function Add(id, quantity, price)
        local itemName = ItemInfo(id)
        if not itemName then ItemName(id) end -- asks the client for it
        if itemName then
            -- Auctionator keeps the max in gold (copper / 10000) and multiplies it back, which
            -- can land a hair under the copper (29 comes back 28.99...) and drop an auction
            -- at exactly the route's price; half a copper more survives the round trip.
            items[#items + 1] = { name = itemName, quantity = quantity, maxPrice = price and math.ceil(price) + 0.5 }
        elseif missingItems[id] then
            unknown = unknown + 1 -- the server doesn't know it: left out, not waited for
        else
            loading = true
        end
    end
    for _, input in ipairs(route.learn) do
        local learn = input.learnInfo
        if learn.source == "AH" and learn.itemID and not Known(input.recipe) and Owned(learn.itemID) == 0 then
            Add(learn.itemID, 1, learn.cost)
        end
    end
    for _, buy in ipairs(route.buys) do
        if buy.buy > 0 then Add(buy.id, buy.buy, buy.price) end
    end
    if loading then
        ScarletUI:Print("Craft Profit: item names are still loading. Try again in a moment.")
    elseif #items == 0 then
        ScarletUI:Print("Craft Profit: the route has nothing to buy.")
    else
        local listName = ShoppingListName(name)
        ScarletUI:MakeShoppingList(listName, items)
        if not route.kept then
            CraftProfit.KeepRoute() -- the prices the auction house shows next must not change what was listed
            Changed()
            Refresh()
        end
        ScarletUI:Print(("Craft Profit: made the Auctionator shopping list \"%s\" (%s%s)."):format(listName,
            Plural(#items, "item"), unknown > 0 and ", " .. unknown .. " unknown left out" or ""))
    end
end

local function CreateList(parent)
    local list = CreateFrame("Frame", nil, parent)
    list:SetFrameStrata("HIGH")
    list.rows = {}

    local dropdown = CreateFrame("DropdownButton", nil, list, "WowStyle1DropdownTemplate")
    dropdown:SetPoint("TOPLEFT", 48, -7) -- clears the portrait (62px at book -5..57 x)
    dropdown:SetWidth(160)
    dropdown:SetDefaultText("No professions scanned")
    dropdown:SetupMenu(function(_, root)
        for _, name in ipairs(ProfessionNames()) do
            root:CreateRadio(name, function() return name == Cache().selected end, function()
                Cache().selected = name
                -- A pick before the opened profession's first scan holds too.
                local open = T.GetBaseProfessionInfo and T.GetBaseProfessionInfo()
                scanned = open and open.professionName or scanned
                Refresh()
            end)
        end
    end)
    list.dropdown = dropdown

    list.status = list:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    list.status:SetPoint("LEFT", dropdown, "RIGHT", 10, 0)

    -- The Level route and Profits tabs, right to left. Each stands on the line its bottom is
    -- at: the box reaches past it and the tab clips it, so it has no bottom edge.
    list.tabs = {}
    for i = 2, 1, -1 do
        local tab = CreateFrame("Button", nil, list)
        tab:SetSize(i == 1 and 94 or 78, 30)
        tab:SetClipsChildren(true)
        tab.box = Box("Frame", tab)
        tab.box:SetPoint("TOPLEFT")
        tab.box:SetPoint("BOTTOMRIGHT", 0, -10)
        tab.label = tab.box:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        tab.label:SetPoint("CENTER", tab)
        tab.label:SetText(i == 1 and "Level route" or "Profits")
        tab:SetScript("OnClick", function()
            Settings().route = i == 1 or nil
            Refresh()
        end)
        list.tabs[i] = tab
    end
    list.tabs[2]:SetPoint("TOPRIGHT", -10, -13)
    list.tabs[1]:SetPoint("RIGHT", list.tabs[2], "LEFT", -2, 0)
    list.status:SetWidth(220) -- up to the tabs, level with the dropdown
    list.status:SetJustifyH("LEFT")
    list.status:SetWordWrap(false)

    list.showAll = CreateFrame("CheckButton", nil, list, "UICheckButtonTemplate")
    list.showAll:SetSize(24, 24)
    list.showAll:SetPoint("BOTTOMLEFT", 10, 5)
    list.showAll:SetScript("OnClick", function(self)
        Settings().showAll = self:GetChecked()
        Refresh()
    end)
    list.showAllLabel = list:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    list.showAllLabel:SetPoint("LEFT", list.showAll, "RIGHT", 2, 0)
    list.showAllLabel:SetText("Show all")

    -- The route's next step in words, and the button that does it (see Next step). Only the
    -- button's click acts: events and builds just update the words, the button and its tooltip.
    list.bar = Box("Frame", list)
    list.bar:SetHeight(50)
    Light(list.bar, true)
    list.next = CreateFrame("Button", nil, list.bar, "UIPanelButtonTemplate")
    list.next:SetSize(92, 24)
    list.next:SetPoint("RIGHT", -10, 0)
    if list.next.SetMotionScriptsWhileDisabled then list.next:SetMotionScriptsWhileDisabled(true) end
    list.next:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        UpdateNext(list)
    end)
    list.next:SetScript("OnLeave", GameTooltip_Hide)
    list.next:SetScript("OnClick", function(self)
        if InCombatLockdown() then return end
        local action = NextAction(list, list.route)
        -- Only what the bar named: if things changed since, show the new action instead.
        if action.run and self.action and action.text == self.action.text then action.run() end
        UpdateNext(list)
    end)
    local nextLabel = list.bar:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    nextLabel:SetPoint("TOPLEFT", 12, -8)
    nextLabel:SetText("NEXT")
    -- Beside it: what to do first, or what the click does when the step takes several.
    list.hint = list.bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    list.hint:SetPoint("TOPLEFT", nextLabel, "TOPRIGHT", 8, 0)
    list.hint:SetPoint("TOPRIGHT", -112, -8) -- clear of the button
    list.hint:SetJustifyH("LEFT")
    list.hint:SetWordWrap(false)
    list.say = list.bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
    list.say:SetPoint("BOTTOMLEFT", 12, 9)
    list.say:SetPoint("BOTTOMRIGHT", -112, 9)
    list.say:SetJustifyH("LEFT")
    list.say:SetWordWrap(false)

    -- The route's target skill, from one above the current skill; past the rank's cap it plans the next ranks.
    list.target = CreateFrame("EditBox", nil, list, "InputBoxTemplate")
    list.target:SetSize(32, 20)
    list.target:SetAutoFocus(false)
    list.target:SetNumeric(true)
    list.target:SetMaxLetters(3)
    list.target:SetJustifyH("CENTER")
    local function SetTarget(self)
        local name = Cache().selected
        local prof = Cache().professions[name]
        if prof and tonumber(self:GetText()) then
            CharStore("targets")[name] = tonumber(self:GetText())
            CharStore("targets")[name] = Target(name, prof)
        end
        Refresh()
    end
    list.target:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    list.target:SetScript("OnEscapePressed", function(self) self:SetText(""); self:ClearFocus() end)
    list.target:SetScript("OnEditFocusLost", SetTarget)
    list.targetLabel = list:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    list.targetLabel:SetPoint("RIGHT", list.target, "LEFT", -8, 0)
    list.targetLabel:SetText("up to skill")

    -- Save gold (lowest spend per point) or Save time (fewest crafts within FAST_CAP), saved per character;
    -- the code calls them cheap and fast.
    list.choices = {}
    local function ChoiceTooltip(self)
        local route = list.route
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine(self.name)
        GameTooltip:AddLine(self.fast and ("Gets you there in the fewest crafts. It takes a dearer recipe only when that costs "
            .. "less than %s for each craft it saves."):format(CraftProfit.Gold(CraftProfit.FAST_CAP))
            or "Leaves you with the most gold, without adding dozens of crafts to save a few copper.", 1, 1, 1, true)
        if route then
            local this = self.fast and route.fastRoute or route.cheapRoute
            local other = self.fast and route.cheapRoute or route.fastRoute
            GameTooltip:AddLine(("In all it %s. %s%s"):format(CraftProfit.Paid(this.total), this.sales < 0.5 and "" or this.total < 0
                and "That comes from selling what you make to a vendor. " or "That counts what a vendor pays you for what you make. ",
                CraftProfit.FooterText(this)), 1, 1, 1, true)
            GameTooltip:AddLine("Materials you already have count as free.", 0.6, 0.6, 0.6, true)
            GameTooltip:AddLine(("Next to %s: %s"):format(self.fast and list.choices[1].name or list.choices[2].name,
                CraftProfit.Compare(this, other)), 1, 0.82, 0, true)
        end
        GameTooltip:Show()
    end
    for i, name in ipairs({ "Save gold", "Save time" }) do
        local choice = Box("Button", list)
        choice.name, choice.fast = name, i == 2
        choice:SetSize(255, 26)
        choice.dot = choice:CreateTexture(nil, "ARTWORK")
        choice.dot:SetTexture("Interface\\Buttons\\UI-RadioButton")
        choice.dot:SetSize(14, 14)
        choice.dot:SetPoint("LEFT", 7, 0)
        choice.text = choice:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        choice.text:SetPoint("LEFT", choice.dot, "RIGHT", 4, 0)
        choice.text:SetPoint("RIGHT", -6, 0)
        choice.text:SetJustifyH("LEFT")
        choice.text:SetWordWrap(false)
        choice:SetScript("OnEnter", ChoiceTooltip)
        choice:SetScript("OnLeave", GameTooltip_Hide)
        choice:SetScript("OnClick", function(self)
            Cache().routeFast = self.fast or nil
            Refresh()
        end)
        list.choices[i] = choice
    end
    list.choices[2]:SetPoint("LEFT", list.choices[1], "RIGHT", 6, 0)

    local scroll = CreateFrame("ScrollFrame", nil, list, "UIPanelScrollFrameTemplate")
    list.scroll = scroll
    scroll:SetPoint("BOTTOMRIGHT", -30, 34) -- its top: Draw
    list.content = CreateFrame("Frame", nil, scroll)
    list.content:SetSize(1, 1)
    scroll:SetScrollChild(list.content)
    scroll:HookScript("OnSizeChanged", function(_, width) list.content:SetWidth(width) end)

    list.empty = scroll:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    list.empty:SetPoint("TOPLEFT", 10, -20)
    list.empty:SetPoint("TOPRIGHT", -10, -20)

    -- What the route takes first and gives back, under the scroll in route mode; its tooltip has the other sums.
    list.footer = CreateFrame("Frame", nil, list)
    list.footer:SetPoint("BOTTOMLEFT", 14, 8)
    list.footer:SetPoint("BOTTOMRIGHT", -42, 8)
    list.footer:SetHeight(20)
    list.footer:SetScript("OnEnter", function(self)
        local route = list.route
        if not route then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOPLEFT")
        GameTooltip:AddLine("This route's gold")
        local unknown = route.unknown or NONE
        for _, sum in ipairs({ { "You pay for materials", math.max(route.materials, 0), unknown.materials or unknown.tools },
            { "You pay for recipes and ranks", route.recipesCost, unknown.recipes or unknown.ranks },
            { "Vendors pay you", route.sales }, { route.total < 0 and "In all you earn" or "In all you pay", route.total } }) do
            local gold = CraftProfit.Gold(sum[2])
            if sum[3] then gold = sum[2] >= 0.5 and gold .. " and more" or "not known yet" end
            GameTooltip:AddDoubleLine(sum[1], gold, 1, 0.82, 0, 1, 1, 1)
        end
        GameTooltip:AddLine(("%s Materials you already have count as free. Spare materials you don't use stay yours, so they aren't in these sums.")
            :format(CraftProfit.FooterText(route)), 0.6, 0.6, 0.6, true)
        GameTooltip:Show()
    end)
    list.footer:SetScript("OnLeave", GameTooltip_Hide)

    -- Shown in route mode while Auctionator is loaded (Draw).
    list.export = CreateFrame("Button", nil, list)
    list.export:SetSize(22, 22)
    list.export:SetPoint("BOTTOMRIGHT", -12, 7)
    list.export:SetNormalTexture("Interface\\Icons\\INV_Misc_Note_01")
    list.export:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    list.export:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Auctionator shopping list")
        GameTooltip:AddLine("Save this route's shopping list to Auctionator, spare materials included, for any of your characters.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    list.export:SetScript("OnLeave", GameTooltip_Hide)
    list.export:SetScript("OnClick", function() ExportShoppingList(list) end)
    list.total = list.footer:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    list.total:SetPoint("LEFT")
    list.total:SetPoint("RIGHT")
    list.total:SetJustifyH("LEFT")
    list.total:SetWordWrap(false)

    -- Header labels are font strings; a button over each sorts by it, with the client's sort arrow beside it, away from the column's edge.
    list.headers = {}
    for i, text in ipairs({ "Recipe", "Cost", "Value", "Profit", "Return" }) do
        local header = list:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        header:SetText(text)
        header.arrow = list:CreateTexture(nil, "OVERLAY")
        header.arrow:SetTexture("Interface\\Buttons\\UI-SortArrow")
        header.arrow:SetSize(9, 8)
        if i == 1 then
            header:SetPoint("BOTTOMLEFT", scroll, "TOPLEFT", 22, 6)
            header.arrow:SetPoint("LEFT", header, "RIGHT", 3, 0)
        else
            header:SetPoint("BOTTOMRIGHT", scroll, "TOPRIGHT", COLUMNS[i - 1], 6)
            header.arrow:SetPoint("RIGHT", header, "LEFT", -3, 0)
        end
        local button = CreateFrame("Button", nil, list)
        button:SetPoint("TOPLEFT", header, "TOPLEFT", -2, 3)
        button:SetPoint("BOTTOMRIGHT", header, "BOTTOMRIGHT", 2, -3)
        button:SetScript("OnClick", function()
            SortBy(SORT_KEYS[i])
            Refresh()
        end)
        if SORT_KEYS[i] == "ret" then
            button:SetScript("OnEnter", function(self)
                GameTooltip:SetOwner(self, "ANCHOR_TOP")
                GameTooltip:SetText("Profit for each copper spent")
                GameTooltip:Show()
            end)
            button:SetScript("OnLeave", GameTooltip_Hide)
        end
        header.button = button
        list.headers[i] = header
    end

    -- The route's own rows of controls, from the top down: the bar, the choices with the target, the steps.
    list.bar:SetPoint("TOPLEFT", 10, -BAR_TOP)
    list.bar:SetPoint("TOPRIGHT", -10, -BAR_TOP)
    list.choices[1]:SetPoint("TOPLEFT", 10, -(BAR_TOP + 62))
    list.target:SetPoint("TOPRIGHT", -12, -(BAR_TOP + 65))

    list:SetScript("OnShow", ScarletUI:Timed("Craft Profit list", function(self)
        -- The price sources scan at the auction house, with no event to say so.
        if auctionHouseOpen then Changed() end
        synced = false -- the lists may have changed while it was hidden
        RefreshList(self)
    end))
    pageList = list
    return list
end

-- Scanning ---------------------------------------------------------------

-- A recipe's reagents, product and yield never change in a session, so each
-- recipe's schematic is read once: reading every recipe's on each list update
-- (each craft and bag change while the window is open) is most of a scan's cost.
local schematics = {} -- recipe ID = { reagents, output, yield }

local function Schematic(id)
    if schematics[id] then return schematics[id] end
    local schematic = T.GetRecipeSchematic(id, false)
    if not schematic then return nil end
    local reagents = {}
    for _, slot in ipairs(schematic.reagentSlotSchematics or {}) do
        local basic = not Enum.CraftingReagentType or slot.reagentType == Enum.CraftingReagentType.Basic
        local first = slot.reagents and slot.reagents[1]
        if basic and first and first.itemID then
            reagents[#reagents + 1] = { id = first.itemID, count = slot.quantityRequired }
        end
    end
    local min = schematic.quantityMin or 1
    schematics[id] = { reagents = reagents, output = schematic.outputItemID,
        yield = (min + (schematic.quantityMax or min)) / 2 }
    return schematics[id]
end

-- Whether two scans read the same (plain tables of numbers, strings and booleans).
local function Same(a, b)
    if a == b then return true end
    if type(a) ~= "table" or type(b) ~= "table" then return false end
    Pause("comparing recipes")
    for k, v in pairs(a) do if not Same(v, b[k]) then return false end end
    for k in pairs(b) do if a[k] == nil then return false end end
    return true
end

-- Whether the open window shows the player's own profession: not a linked, guild or NPC one.
local function OwnWindow()
    return Settings().enabled and not ((T.IsTradeSkillLinked and T.IsTradeSkillLinked())
        or (T.IsTradeSkillGuild and T.IsTradeSkillGuild()) or (T.IsNPCCrafting and T.IsNPCCrafting()))
end

-- The open window's profession: its name, skill and rank cap, and all of it as
-- one string that changes when a scan would read something else. nil with none open.
local recipeChanges = 0 -- bumped by events that can change a recipe while the skill stays
local function OpenProfession()
    local prof = T.GetBaseProfessionInfo and T.GetBaseProfessionInfo()
    if not prof or not prof.professionName or prof.professionName == "" then return end
    local child = T.GetChildProfessionInfo and T.GetChildProfessionInfo()
    local skill = (child and (child.skillLevel or 0) > 0) and child or prof
    return prof.professionName, skill.skillLevel, skill.maxSkillLevel, ("%s %s %s %s"):format(prof.professionName,
        tostring(skill.skillLevel), tostring(skill.maxSkillLevel), tostring(skill.skillModifier))
end

-- What each profession's last scan read: { from (OpenProfession's string and
-- recipeChanges), ids, saved (the table it saved), missing }. A list update that
-- finds the same reads no recipe: TRADE_SKILL_LIST_UPDATE also fires on every
-- craft and bag change. missing counts recipes the client had no data for: then
-- it reads again, until two scans in a row miss as many (it never has them).
local lastScans = {}

-- Follow the window only when it opens or switches profession: TRADE_SKILL_LIST_UPDATE
-- also fires on crafts, skill-ups and bag changes, which must keep the player's pick.
local function Follow(name)
    if name ~= scanned then Cache().selected = name end
    scanned = name
end

-- The shipped table's recipes of the open profession that ids (the game's list) lacks,
-- in order of ID, by the skill line the client gives each: Forever files recipes under a
-- child line (2942) of the profession (129). nil when stale(label) says to stop.
local function ShippedRecipes(ids, stale)
    local found, listed, lines = {}, {}, {}
    if not (CraftProfit.THRESHOLDS and T.GetTradeSkillLineForRecipe) then return found end
    for _, id in pairs(ids) do listed[id] = true end
    for _, info in pairs({ base = T.GetBaseProfessionInfo(), child = T.GetChildProfessionInfo and T.GetChildProfessionInfo() }) do
        if info.professionID then lines[info.professionID] = true end
    end
    for id in pairs(CraftProfit.THRESHOLDS) do
        if stale("recipe professions") then return nil end
        local line, _, parent = T.GetTradeSkillLineForRecipe(id)
        if not listed[id] and (lines[line or 0] or lines[parent or 0]) then found[#found + 1] = id end
    end
    table.sort(found)
    return found
end

local function Scan()
    if not OwnWindow() then return end
    local name, skill, max, window = OpenProfession()
    if not name then return end
    local level = skill or 0
    -- Pauses. After it did, the window may show another profession or someone else's:
    -- true then, as this scan is stale (their own events start another). A new skill
    -- (a craft meanwhile) doesn't end it, or steady crafting would never let one
    -- finish: it reads on at that skill, and the next scan reads every recipe again.
    -- The check has no Pause of its own: it only holds for the frame it is made in.
    local moved
    local function Stale(label)
        if not Pause(label) then return false end
        local open, newSkill, newMax, newWindow = OpenProfession()
        if open ~= name or not OwnWindow() then return true end
        if newWindow ~= window then
            skill, max, window, level, moved = newSkill, newMax, newWindow, newSkill or 0, true
        end
        return false
    end
    if Stale("recipe list") then return end
    moved = nil -- nothing read yet
    local ids, from, last = T.GetAllRecipeIDs(), window .. " " .. recipeChanges, lastScans[name]
    if last and last.from == from and last.saved == Cache().professions[name] and Same(last.ids, ids) then
        last.saved.time = time()
        Follow(name)
        return
    end

    local recipes, learned, greyOff, missing, bounds = {}, 0, 0, 0, CharStore("bounds")
    -- Reads one recipe into recipes; false when stale. extra: one the game's list lacks.
    local function Read(id, extra)
        if Stale("recipe details") then return false end
        local info = T.GetRecipeInfo(id)
        if Stale("recipe materials") then return false end
        local schematic = info and not info.isDummyRecipe and not info.isRecraft and Schematic(id)
        if not info or not info.name or schematic == nil then missing = missing + 1 end
        if schematic then
            local reagents = {}
            for i, reagent in ipairs(schematic.reagents) do reagents[i] = { id = reagent.id, count = reagent.count } end
            local difficulty = DIFFICULTY[info.relativeDifficulty]
            -- maxTrivialLevel is taken as the grey level; where the colour says otherwise, follow the colour.
            local grey = info.maxTrivialLevel
            -- Recipes in the shipped table take their grey from it (YellowGrey), so they need no fix-up.
            if info.learned ~= false and difficulty and grey and not (CraftProfit.THRESHOLDS and CraftProfit.THRESHOLDS[id]) then
                if difficulty ~= "trivial" and grey <= level then
                    grey, greyOff = level + 1, greyOff + 1
                elseif difficulty == "trivial" and grey > level then
                    grey, greyOff = level, greyOff + 1
                end
                bounds[id] = bounds[id] or {}
                CraftProfit.Observe(bounds[id], level, difficulty, grey)
            end
            recipes[#recipes + 1] = {
                id = id,
                name = info.name,
                icon = info.icon,
                difficulty = difficulty,
                skillUps = info.numSkillUps,
                output = schematic.output,
                yield = schematic.yield,
                reagents = reagents,
                grey = grey,
            }
            -- Only unlearned recipes carry learned = false; older caches have no field.
            if extra or info.learned == false then recipes[#recipes].learned = false else learned = learned + 1 end
            recipes[#recipes].extra = extra
        end
        return true
    end
    for _, id in pairs(ids) do -- pairs: Guidelime saw nil gaps on Forever
        if not Read(id) then return end
    end
    if learned == 0 then return end -- list not loaded yet
    -- The game listed no unlearned recipe: the shipped table's stand in for them.
    if learned == #recipes then
        local shipped = ShippedRecipes(ids, Stale)
        if not shipped then return end
        for _, id in ipairs(shipped) do
            if not Read(id, true) then return end
        end
    end

    -- The lists' name for the open profession: missing (with nothing collapsed) means the
    -- window spells it another way, so SyncProfessions keeps it; worked out anew each scan.
    local live = LiveProfessions()
    local cache = Cache()
    local old = cache.professions[name]
    local new = { skill = skill, max = max, recipes = recipes,
        greyOff = greyOff > 0 and greyOff or nil }
    new.time, new.header = old and old.time, live and live.under[name] or old and old.header
    if live and not live.known[name] and not live.anyCollapsed then new.unlisted = true end
    if not Same(new, old) then -- new first: Same pauses while it walks that one, and only this scan has it
        scanVersion = scanVersion + 1
        -- A craft's skill-up alone: the same window, a higher skill (see Rerouted). At
        -- the same skill, recipes the last scan read around a skill-up settle: a craft's too.
        local before, after = old and old.skill or 0, new.skill or 0
        local up = old and name == scanned and before < after and old.max == new.max
        if up then crafts = crafts + 1 end
        Changed(up or last and last.moved and old and name == scanned and before == after and old.max == new.max)
    end
    new.time = time()
    cache.professions[name] = new
    synced = false -- the lists may name this one another way
    lastScans[name] = { ids = ids, saved = new, missing = missing, moved = moved,
        from = not moved and (missing == 0 or last and last.missing == missing) and from or nil }
    Follow(name)
end

-- The scan under way, if any (scanJob). TRADE_SKILL_CLOSE drops it. One asked for
-- meanwhile runs after it (scanAgain) rather than starting over: it is short unless
-- something changed.
local ScanStep -- RunScan, timed as "Craft Profit scan" in SetupCraftProfit

local function StartScan()
    if scanJob then
        scanAgain = true
        return
    end
    -- A newly opened profession's scan picks it: no use finishing the other one's list first.
    local open = OpenProfession()
    if pageList and pageList.job and open and open ~= scanned and open ~= Cache().selected then
        pageList.job, pageList.busy, pageList.again = nil, nil, nil
    end
    scanJob = coroutine.create(Scan)
    ScanStep(scanJob)
end

-- Runs the scan for this frame's BUDGET; it carries on next frame. When it ends the
-- list refreshes in the frame after, so its build doesn't share the scan's frame. For
-- the same reason a scan waits while a build runs, which always ends.
local function RunScan(job)
    if scanJob ~= job then return end
    if pageList and pageList.busy then
        C_Timer.After(0, function() ScanStep(job) end)
        return
    end
    local ok, more = ScarletUI:RunSlice(job, CraftProfit.BUDGET)
    if ok and more then
        C_Timer.After(0, function() ScanStep(job) end)
        return
    end
    local again = scanAgain
    scanJob, scanAgain = nil, nil
    C_Timer.After(0, function()
        -- Refreshes also with another scan to run, which waits for that build: scans
        -- asked for back to back would never let the list follow.
        if not scanJob then Refresh() end
        if again then StartScan() end
    end)
    if not ok then error(more, 0) end
end
ScanStep = RunScan

local function RecordRank(prof, skill, cost, level)
    for key, value in pairs({ ranks = cost, rankLevels = level }) do
        local store = Store(key)
        store[prof] = store[prof] or {}
        store[prof][skill] = value
    end
end

-- Ranks an older version saved as recipes ("Journeyman Blacksmith"): their fees go where
-- the ranks' are, and no longer skew the fees guessed for recipes near them.
local function MoveRanks()
    local learn, known = Store("learn"), Store("trainerKnown")
    for name, record in pairs(learn) do
        if CraftProfit.IsRankService(name, record.prof) then
            if record.skill then RecordRank(record.prof, record.skill, record.cost) end
            learn[name] = nil
        end
    end
    for name, record in pairs(known) do
        if CraftProfit.IsRankService(name, record.prof) then known[name] = nil end
    end
end

-- What trainers and merchants show: learning costs and the skill each recipe
-- needs, merchant prices, and which item teaches which recipe. Read only: the
-- trainer's filters are left as the player set them, so recipes above the
-- current skill are seen only while its Unavailable filter is ticked. Which trainers' whole
-- lists this character read is kept apart, with the highest skill on each: see CraftProfit.Unseen.
local function RecordTrainer()
    if not (IsTradeskillTrainer and IsTradeskillTrainer()) then return end
    local learn, replaced, known = Store("learn"), {}, Store("trainerKnown")
    local nextRank = GetTrainerServiceStepIndex and GetTrainerServiceStepIndex() -- the service that is a rank, not a recipe
    local specialist = Specialized() ~= "" or nil -- the list may be a specialists' trainer's
    -- With both boxes ticked the list is all this trainer teaches, but for what this character knows. A client
    -- that doesn't tell: when it lists something this character can't learn yet.
    local Ticked, highest, more = GetTrainerServiceTypeFilter, {}, {}
    local all = Ticked and Ticked("available") and Ticked("unavailable") or false
    local who, zone = UnitName and Readable(UnitName("npc")), GetRealZoneText and Readable(GetRealZoneText())
    who = who and zone and zone ~= "" and who .. " in " .. zone or who
    for i = 1, GetNumTrainerServices() do
        local name, kind = GetTrainerServiceInfo(i)
        local prof, rank
        if name then
            prof, rank = GetTrainerServiceSkillReq(i)
            prof = prof or (GetTrainerServiceSkillLine and GetTrainerServiceSkillLine(i))
        end
        local isRank = i == nextRank or CraftProfit.IsRankService(name, prof)
        -- A specialization it asks for besides the skill, whether or not this character has it.
        local needs
        for n = 1, name and GetTrainerServiceNumAbilityReq and GetTrainerServiceNumAbilityReq(i) or 0 do
            local ability = GetTrainerServiceAbilityReq(i, n)
            needs = needs or ability and Specialization(ability)
        end
        if name and kind == "used" then
            -- Known to this character, so without a fee: another one can still learn it here.
            if prof and not isRank then known[name] = { prof = prof, skill = (rank or 0) > 0 and rank or nil, needs = needs, specialist = specialist, who = who } end
        elseif name then
            if isRank then
                -- A rank of the profession itself, kept by its skill requirement.
                if prof and rank then RecordRank(prof, rank, GetTrainerServiceCost(i) or 0,
                    GetTrainerServiceLevelReq and Rank(GetTrainerServiceLevelReq(i))) end
            else
                if prof and not learn[name] then replaced[prof] = true end -- was estimated (~), if at all
                learn[name] = { cost = GetTrainerServiceCost(i) or 0, skill = rank, time = time(), prof = prof, needs = needs, specialist = specialist, who = who }
            end
            -- Unavailable services are listed only while that filter is ticked.
            if kind == "unavailable" and prof and not isRank then Store("trainerUnavailable")[prof], more[prof] = true, true end
        end
        if name and prof then highest[prof] = math.max(highest[prof] or 0, not isRank and rank or 0) end
    end
    -- A character who knows all this trainer teaches sees an empty list, or only the next rank.
    local taught = all and not next(highest) and CraftProfit.TrainerOf(who)
    if taught then highest[taught] = 0 end
    for prof, skill in pairs(highest) do
        if all or not Ticked and more[prof] then
            local lists = CharStore("trainerLists")
            lists[prof] = lists[prof] or {}
            lists[prof][who or "?"] = CraftProfit.ListTop(prof, who, skill)
        end
    end
    -- The route's note on a plan changed by this visit compares with the plan before it.
    if CraftProfit.THRESHOLDS then
        for prof in pairs(replaced) do
            local before = CharStore("routePlan")[prof]
            if before then CharStore("trainerVisit")[prof] = { before = before } end
        end
    end
    Changed()
end

local RECIPE_CLASS = Enum and Enum.ItemClass and Enum.ItemClass.Recipe or 9

local function RecordMerchant()
    if not (C_MerchantFrame and C_MerchantFrame.GetItemInfo) then return end
    local vendor, recipeItems, sells = Store("vendor"), Store("recipeItems"), {}
    for i = 1, GetMerchantNumItems() do
        local info, id = C_MerchantFrame.GetItemInfo(i), GetMerchantItemID(i)
        if info and id and not info.hasExtendedCost and (info.price or 0) > 0 then
            sells[id] = true
            vendor[id] = info.price / math.max(info.stackCount or 1, 1)
            local recipeName = info.name and info.name:match(": (.+)$")
            if recipeName and select(6, C_Item.GetItemInfoInstant(id)) == RECIPE_CLASS then
                recipeItems[recipeName] = id
            end
        end
    end
    CraftProfit.merchant = merchantOpen and sells or nil
    Changed()
end

-- Next step --------------------------------------------------------------
-- The bar over the route: the next step in words, what to do first when it can't
-- be done from here, and a button named for what its click does. One click does
-- one thing for wherever the player is. At a trainer it learns the next recipe the
-- route needs; at the profession window it crafts the next route step; when the next
-- step is to buy at the auction house it makes the route's Auctionator shopping list,
-- from anywhere (ExportShoppingList), and never searches or buys itself. While the player is at
-- the auction house or a merchant, what the list still wants from there comes first. Otherwise
-- it is disabled and the bar says where to go. NextAction only reads; the action runs
-- from the button's OnClick alone, never in combat. Each API is checked before
-- use: a client without one gets that action disabled with a reason.

-- Auction house purchases wait in the mailbox, so the bags don't show them yet:
-- each is kept per character with the count held when it was bought, until
-- that many more are held (or 30 days pass, when unclaimed mail returns).
-- Copies used meanwhile lower the count it waits from, so mail still counts as
-- arriving after the player crafts with what was held; CheckMail runs on every
-- bag change, list shown or not.
function InMail(id)
    local record = CharStore("bought")[id]
    if not record then return 0 end
    record.held = math.min(record.held, Held(id))
    local arrived = math.max(Held(id) - record.held, 0)
    if arrived >= record.n or time() - record.time > 30 * 86400 then
        CharStore("bought")[id] = nil
        return 0
    end
    return record.n - arrived
end

local function CheckMail()
    for id in pairs(CharStore("bought")) do InMail(id) end
end

local function Bought(id, n)
    CharStore("bought")[id] = { n = InMail(id) + n, held = Held(id), time = time() }
    if lastPlan and lastPlan.wants and lastPlan.wants[id] then CraftProfit.KeepRoute(true) end
    bagVersion = bagVersion + 1 -- the route counts mail as had: its shopping list shrinks now
    Refresh()
end

-- Purchases are made in Auctionator or the auction house window. Both buy through the
-- two calls watched here, and the event that says one went through doesn't name the
-- item (or, for a commodity, anything): it is what the call before it asked for.
local confirmed -- the commodity purchase last confirmed: { id, n }
local bids = {} -- item listings bid on: auctionID = item
local PURCHASE_EVENTS = {
    COMMODITY_PURCHASE_SUCCEEDED = function()
        if confirmed then Bought(confirmed.id, confirmed.n) end
        confirmed = nil
    end,
    AUCTION_HOUSE_PURCHASE_COMPLETED = function(auctionID)
        auctionID = Readable(auctionID)
        local id = auctionID and bids[auctionID]
        if not id then return end
        bids[auctionID] = nil
        -- ponytail: one a listing; what stacks (every material) sells as a commodity.
        Bought(id, 1)
    end,
}

local function WatchPurchases()
    local A = C_AuctionHouse
    if not A then return end
    if A.ConfirmCommoditiesPurchase then
        hooksecurefunc(A, "ConfirmCommoditiesPurchase", function(id, n)
            id, n = Readable(id), Readable(n)
            confirmed = id and n and { id = id, n = n } or nil
        end)
    end
    if A.PlaceBid and A.GetAuctionInfoByID then
        hooksecurefunc(A, "PlaceBid", function(auctionID)
            auctionID = Readable(auctionID)
            local info = auctionID and Readable(A.GetAuctionInfoByID(auctionID))
            local key = info and Readable(info.itemKey)
            if key then bids[auctionID] = Readable(key.itemID) end
        end)
    end
    -- The events come with the API; one this client lacks is left out.
    local valid = C_EventUtils and C_EventUtils.IsEventValid
    for event in pairs(PURCHASE_EVENTS) do
        if not valid or valid(event) then pcall(watcher.RegisterEvent, watcher, event) end
    end
end

-- The items of the merchant whose window is open (item = true), else nil: set by RecordMerchant.
CraftProfit.merchant = nil
-- More of something the list wants while its merchant is open was bought for the route.
function CraftProfit.CheckMerchant()
    for id, had in pairs(CraftProfit.merchant and lastPlan and lastPlan.wants or NONE) do
        if CraftProfit.merchant[id] and Owned(id) > had then return CraftProfit.KeepRoute(true) end
    end
end

-- What the route still has to get of a shopping-list item: its whole need less
-- what bags, bank and mailbox hold now.
local function StillNeeded(buy)
    return math.max(buy.held + buy.buy - Owned(buy.id), 0)
end

local function InBags(id)
    Pause("item count")
    return (C_Item.GetItemCount or GetItemCount)(id) or 0
end

-- The recipe the first step starts with: that of a tool it needs first, else its own. Also
-- that tool, which may have to be bought (no recipe then). A late tool comes before the
-- others: it can't be had yet, so what it needs is no use either. nil without a step.
local function NextRecipe(route)
    local step, first = route.steps[1], nil
    for _, row in ipairs(step and route.before[step] or NONE) do
        if row.tool and (not first or row.tool.late and not first.late) then first = row.tool end
    end
    if first then return first.input, first end
    return step and step.recipe
end

-- A tool of a recipe that the player has, but not on them: its name, and whether it is an
-- auction house purchase still in the mailbox (else it is in the bank). nil for none.
local function AwayTool(route, recipe)
    for _, tool in ipairs((Requirements(recipe.id))) do
        local had = route.had[tool.name] or { item = tool.name, name = tool.name }
        if not tool.met and InBags(had.item) == 0 then
            if Held(had.item) > 0 then return had.name, false end
            if InMail(had.item) > 0 then return had.name, true end
        end
    end
end

-- An action is { text, run, verb, say, subject }: text names exactly what run
-- does, verb is the button's label, say the step in the bar's words where text
-- isn't (one click of several), and subject what its list row shows (see Subject).
-- Without run, text says why nothing can be done here; with noButton the bar shows
-- no button at all.
local function TrainerAction(route, profName)
    if not (IsTradeskillTrainer and Ask("trainer services", IsTradeskillTrainer)) then return nil end
    if not (BuyTrainerService and GetNumTrainerServices and GetTrainerServiceInfo and GetTrainerServiceCost and GetMoney) then
        return { text = "This client doesn't let add-ons learn from a trainer" }
    end
    -- At the cap the next rank comes first, unless a book or a quest teaches it.
    local services, rank = {}, nil
    local wanted = route.atCap and not route.ranks[1].source and route.ranks[1]
    local nextRank = wanted and GetTrainerServiceStepIndex and Ask("trainer services", GetTrainerServiceStepIndex)
    for i = 1, Ask("trainer services", GetNumTrainerServices) do
        local name, kind = Ask("trainer services", GetTrainerServiceInfo, i)
        local prof = GetTrainerServiceSkillReq and Ask("trainer services", GetTrainerServiceSkillReq, i)
        if name and (not prof or prof == profName) then
            services[name] = { index = i, kind = kind }
            if wanted and (i == nextRank and prof or CraftProfit.IsRankService(name, profName, CraftProfit.RANKS[wanted.to])) then
                rank = services[name]
            end
        end
    end
    local reason
    if rank and rank.kind == "available" then
        local cost = Readable(Ask("trainer fees", GetTrainerServiceCost, rank.index))
        local money = Readable(Ask("trainer fees", GetMoney))
        if cost and money and cost <= money then
            return { text = ("Train the next %s rank for %s"):format(profName, CraftProfit.Gold(cost)),
                verb = "Train", subject = route.ranks[1], run = function() BuyTrainerService(rank.index) end }
        end
        reason = ("You need %s to train the next %s rank"):format(cost and CraftProfit.Gold(cost) or "more gold", profName)
    elseif rank and rank.kind == "unavailable" then
        local level = GetTrainerServiceLevelReq and Readable(Ask("trainer services", GetTrainerServiceLevelReq, rank.index))
        reason = level and ("The next %s rank needs level %d"):format(profName, level)
            or ("You can't train the next %s rank yet"):format(profName)
    end
    -- Learning ahead for a later step is fine, but a reason is only ever about the route's first step.
    local first, listed = NextRecipe(route), false
    for _, input in ipairs(route.learn) do
        local recipe, service = input.recipe, services[input.recipe.name] or services[input.learnInfo.service or ""]
        local why
        if service and service.kind == "available" and not Known(recipe) then
            local cost = Readable(Ask("trainer fees", GetTrainerServiceCost, service.index))
            local money = Readable(Ask("trainer fees", GetMoney))
            if cost and money and cost <= money then
                return { text = ("Learn %s for %s"):format(recipe.name, CraftProfit.Gold(cost)),
                    verb = "Learn", subject = input, run = function() BuyTrainerService(service.index) end }
            end
            why = ("You need %s to learn %s"):format(cost and CraftProfit.Gold(cost) or "more gold", recipe.name)
        elseif service and service.kind == "unavailable" then
            why = ("%s needs skill %d"):format(recipe.name, input.learnAt)
        end
        if input == first then reason = reason or why end
        listed = listed or service ~= nil
    end
    -- elsewhere: not the trainer the route means, so the bar still says to go to that one.
    return { text = reason or (listed and "Nothing to learn here for the current step")
        or "This trainer teaches nothing the route needs", elsewhere = not (reason or listed) }
end

-- What to do about materials the bags are short of for this many crafts of a recipe, after `first`
-- others of it: short texts such as "make 10 Bolt of Mageweave" and "buy 15 Silken Thread", the
-- ones of a kind together. A material the route crafts itself is made when its own materials
-- are there, else those are what is missing.
function CraftProfit.Missing(route, recipe, first, times)
    local taken, parts, byVerb = {}, {}, {}
    local function Add(verb, n, id, where)
        local part = byVerb[verb]
        if not part then
            part = { verb = verb, where = where or "" }
            byVerb[verb], parts[#parts + 1] = part, part
        end
        part[#part + 1] = n .. " " .. ItemName(id)
    end
    local function Get(id, n, depth)
        -- Each place's share of an item, less what an earlier material of this list took there.
        local function From(place, count)
            local key = place .. id
            local take = math.min(math.max(count - (taken[key] or 0), 0), n)
            taken[key], n = (taken[key] or 0) + take, n - take
            return take
        end
        local bags = InBags(id)
        From("bags", bags)
        local bank, mail = From("bank", Held(id) - bags), From("mail", InMail(id))
        if bank > 0 then Add("take", bank, id, " from your bank") end
        if mail > 0 then Add("collect", mail, id, " from the mailbox") end
        if n <= 0 then return bank + mail == 0 end
        local craft = depth < 3 and route.via and route.via(id)
        if not craft then
            Add(PriceSource(id) == "held" and "get" or "buy", n, id)
            return false
        end
        local count, all = math.ceil(n / (craft.yield or 1) - 1e-9), true
        for _, reagent in ipairs(craft.reagents) do all = Get(reagent.id, reagent.count * count, depth + 1) and all end
        if all then Add("make", n, id) end
        return all
    end
    for _, reagent in ipairs(recipe.reagents) do taken["bags" .. reagent.id] = reagent.count * first end
    for _, reagent in ipairs(recipe.reagents) do Get(reagent.id, reagent.count * times, 0) end
    for i, part in ipairs(parts) do parts[i] = part.verb .. " " .. table.concat(part, ", ") .. part.where end
    return parts
end

-- A craft in the bar's words: how many the materials in the bags make, of how many the step takes
-- (step: nil for a fixed number). Also, when that is only a part, what to do for the rest: a
-- function from how many of its materials to name to the text (see ShowNext).
function CraftProfit.CraftText(route, recipe, can, want, step)
    if can >= want then return ("Craft %d %s"):format(want, recipe.name) end
    local rest = want - can
    local parts = CraftProfit.Missing(route, recipe, can, rest)
    return ("Craft %d of %s%d %s"):format(can, step and not step.sure and "about " or "", want, recipe.name), function(shown)
        shown = math.min(shown or #parts, #parts)
        if #parts == 0 then return nil end
        local others = rest == 1 and "For the last one" or ("For the other %d"):format(rest)
        if shown == 0 then return others .. ", see the shopping list" end
        return ("%s: %s%s"):format(others, table.concat(parts, ", ", 1, shown),
            shown < #parts and (" and %d more"):format(#parts - shown) or "")
    end
end

local function CraftAction(route, profName)
    if not Ask("profession window", OwnWindow) then return nil end
    local open = T.GetBaseProfessionInfo and Ask("profession window", T.GetBaseProfessionInfo)
    if not (open and open.professionName == profName) then return nil end
    if not (T.CraftRecipe and T.GetRecipeInfo) then return { text = "This client doesn't let add-ons craft" } end
    local step = route.steps[1]
    if not step or step.recipe.mine then return nil end
    local input, tool = NextRecipe(route)
    if not input then return { text = ("%s needs %s"):format(tool.recipe.name, tool.name) } end
    if tool and tool.late then return nil end -- the bar says what it needs first
    local recipe = input.recipe
    local function Away(recipe)
        local name = AwayTool(route, recipe)
        return name and { text = ("%s needs %s in your bags"):format(recipe.name, name) }
    end
    local away = Away(recipe)
    if away then return away end
    -- GetRecipeInfo has no numAvailable field (TradeSkillRecipeInfo in the API docs):
    -- the count is GetCraftableCount's, as Blizzard's recipe list shows it ("[113]").
    -- A client without it falls back to the bags.
    local function Craftable(recipe)
        if T.GetCraftableCount then return Readable(Ask("craftable count", T.GetCraftableCount, recipe.id)) or 0 end
        local n
        for _, reagent in ipairs(recipe.reagents) do
            n = math.min(n or math.huge, math.floor(InBags(reagent.id) / reagent.count))
        end
        return n or 0
    end
    local function Try(recipe, want, subject, uses)
        local info = Ask("recipe details", T.GetRecipeInfo, recipe.id)
        local can = info and info.learned and Craftable(recipe) or 0
        local n = math.min(want, can)
        if n > 0 then
            local _, stations = Requirements(recipe.id)
            local text, rest = CraftProfit.CraftText(route, recipe, n, want, uses)
            return { text = text, verb = "Craft", subject = subject, rest = rest,
                hint = stations[1] and "Work at: " .. table.concat(stations, ", ") or nil,
                run = function() T.CraftRecipe(recipe.id, n) end }
        end
    end
    local action = Try(recipe, tool and 1 or step.crafts, tool or step, not tool and step or nil)
    -- The step's materials may need crafting first (the shopping list's "Craft ... first").
    for _, craft in ipairs(route.crafts) do
        if action then break end
        away = Away(craft.recipe)
        if not away then action = Try(craft.recipe, craft.count, craft) end
    end
    if action then return action end
    local info = Ask("recipe details", T.GetRecipeInfo, recipe.id)
    if not (info and info.learned) then return { text = recipe.name .. " isn't learned yet" } end
    for _, reagent in ipairs(recipe.reagents) do
        if InBags(reagent.id) < reagent.count then
            return { text = ("%s needs %d %s in your bags"):format(recipe.name, reagent.count, ItemName(reagent.id)) }
        end
    end
    local _, stations = Requirements(recipe.id)
    return { text = ("You can't craft %s right now"):format(recipe.name)
        .. (stations[1] and ". Work at: " .. table.concat(stations, ", ") or "") }
end

-- The route's next step when nothing can be done here, as an action without run,
-- plus: first, what to do before it can be done; place, where that is ("trainer",
-- "auction", or "craft" with this profession's window open); recipe, the one to craft when the way there is opening
-- the profession window.
local function Guidance(route, profName, crafting)
    local step = route.steps[1]
    local function At(text, verb, first, subject, place)
        return { text = text, verb = verb, first = first, subject = subject, place = place }
    end
    -- What Auctionator can't list has no button: the bar just says to buy it.
    local function AtAuction(what, subject)
        local go = At(("Buy %s at the auction house"):format(what), "Make list", "Go to the auction house first", subject, "auction")
        go.noButton = not ScarletUI:CanMakeShoppingList()
        return go
    end
    local trainer = "Go to your " .. profName .. " trainer first"
    local merchant, mail = "Go to a merchant who sells it", "Go to a mailbox first"
    local source = route.atCap and route.ranks[1].source
    if source and source.quest then
        local go = At(("Do the quest %s for the next %s rank"):format(source.name, profName), "Quest",
            ("It needs level %d. See %s"):format(source.level, source.where), route.ranks[1])
        go.short = source.where
        return go
    elseif source then
        local held = Held(source.book) > 0
        local go = At((held and "Read %s for the next %s rank" or "Buy %s for the next %s rank"):format(source.name, profName),
            held and "Read" or "Buy", not held and "Sold by " .. source.where
                or InBags(source.book) > 0 and "Right-click it in your bags" or "Take it out of your bank first", route.ranks[1])
        go.short = not held and source.where or nil
        return go
    elseif route.atCap then
        return At(("Train the next %s rank at your trainer"):format(profName), "Train", trainer, route.ranks[1], "trainer")
    end
    if not step then
        return At(route.stuckAt and "Nothing left to do on this route"
            or "Nothing to do: you are at the route's target", "Done")
    end
    if step.recipe.mine then
        return At(("Mine ore until your skill is %d"):format(step.to), "Mine", "Nothing you can smelt gives a skill-up until then", step)
    end
    local input, tool = NextRecipe(route)
    if not input then
        if tool.source == "vendor" then return At("Buy " .. tool.name .. " from a merchant", "Buy", merchant, tool) end
        if tool.source then return AtAuction(tool.name, tool) end
        return At("Get " .. tool.name, "Get", tool.recipe.name .. " needs it", tool)
    end
    if tool and tool.late then
        return At(("%s needs skill %s first"):format(tool.name, LearnSkill(input)), "Learn",
            ("Right-click %s to plan without it"):format(step.recipe.recipe.name), tool)
    end
    local recipe = input.recipe
    if not Known(recipe) then
        local learn = input.learnInfo
        if learn.source == "trainer" then
            if learn.unseen and learn.unseen ~= "new" then
                return At(("Find %s %s trainer for %s"):format(learn.unseen == "higher" and "a higher" or "another", profName, recipe.name), "Learn",
                    CraftProfit.NotTaught(learn), input, "trainer")
            end
            local go = At((learn.unseen and "See if your trainer teaches %s" or "Learn %s at your trainer"):format(recipe.name), "Learn", trainer, input, "trainer")
            -- Not every trainer has it: the one who showed it does.
            if learn.who then go.first = "Go to a trainer who teaches it first, such as " .. learn.who end
            return go
        end
        local item = learn.itemID and ItemName(learn.itemID) or recipe.name
        if learn.itemID and Held(learn.itemID) > 0 then
            return At(("Use %s to learn %s"):format(item, recipe.name), "Learn",
                InBags(learn.itemID) > 0 and "Right-click it in your bags" or "Take it out of your bank first", input)
        end
        if learn.itemID and InMail(learn.itemID) > 0 then
            return At("Collect your auction house purchases from the mailbox", "Collect", mail, input)
        end
        if learn.source == "vendor" then return At("Buy " .. item .. " from a merchant", "Buy", merchant, input) end
        return AtAuction(item, input)
    end
    -- A tool the recipe needs that is in the bank or the mailbox.
    local function Fetch(recipe, subject)
        local name, mailed = AwayTool(route, recipe)
        if mailed then return At("Collect your auction house purchases from the mailbox", "Collect", mail, subject) end
        return name and At(("Take %s out of your bank"):format(name), "Take", "Go to your bank first", subject)
    end
    local fetch = Fetch(recipe, tool or step)
    if fetch then return fetch end
    local short
    for _, reagent in ipairs(recipe.reagents) do
        if InBags(reagent.id) < reagent.count then short = reagent break end
    end
    local open = ("Open %s first"):format(profName)
    if not short then
        -- At this profession's window the button crafts, so the step is blocked by something else (a tool, a forge).
        if crafting then return At(("Craft %s from the %s window"):format(recipe.name, profName), "Craft", nil, tool or step) end
        local want, can = tool and 1 or step.crafts, math.huge
        for _, reagent in ipairs(recipe.reagents) do can = math.min(can, math.floor(InBags(reagent.id) / reagent.count)) end
        local text, rest = CraftProfit.CraftText(route, recipe, math.min(can, want), want, not tool and step or nil)
        local go = At(text, "Craft", open, tool or step)
        go.recipe, go.rest = recipe, rest
        return go
    end
    local shortBuy -- its shopping-list row
    for _, buy in ipairs(route.buys) do if buy.id == short.id then shortBuy = buy end end
    if InMail(short.id) > 0 then
        return At("Collect your auction house purchases from the mailbox", "Collect", mail, shortBuy)
    end
    if Held(short.id) >= short.count then
        return At(("Take %s out of your bank"):format(ItemName(short.id)), "Take", "Go to your bank first", shortBuy)
    end
    for _, buy in ipairs(route.buys) do
        local need = StillNeeded(buy)
        if need > 0 then
            if PriceSource(buy.id) == "vendor" then
                return At(("Buy %d %s from a merchant"):format(need, ItemName(buy.id)), "Buy", merchant, buy)
            end
            return AtAuction(need .. " " .. ItemName(buy.id), buy)
        end
    end
    local craft = route.crafts[1]
    if craft then
        fetch = Fetch(craft.recipe, craft)
        if fetch then return fetch end
        local go = At(("Craft %d %s"):format(craft.count, craft.recipe.name), "Craft", open, craft, crafting and "craft")
        go.recipe = craft.recipe
        return go
    end
    return At(("Get %d %s"):format(short.count, ItemName(short.id)), "Get", nil, shortBuy)
end

-- The action the button's next click does, or (no run) what to do instead;
-- note is why nothing can be done where the player is, and hint the bar's small
-- line: that and what to do first (short: what to show of it when it doesn't fit). route: the list's, or the one a build is about to show.
function NextAction(list, route)
    local name = Cache().selected
    local prof = Cache().professions[name]
    if not (route and prof) then return { text = "Open a profession window so the route can read it", verb = "Open" } end
    if not prof.time then -- learned, not scanned yet
        return { text = ("Open %s so the route can read its recipes"):format(name), verb = "Open" }
    end
    if fighting or InCombatLockdown() then
        local go = Guidance(route, name, tradeOpen)
        return { text = "Leave combat first", say = go.text, verb = go.verb, subject = go.subject,
            noButton = go.noButton }
    end
    -- At the auction house or a merchant, what the list still wants from there: later the player would
    -- have to come back for it.
    local here
    local function Wanted(id, item, sold, subject)
        if CraftProfit.merchant and CraftProfit.merchant[id] then
            return { text = ("Buy %s from this merchant"):format(item), verb = "Buy", subject = subject, noButton = true,
                hint = "You need it for the steps below" }
        elseif auctionHouseOpen and sold then
            here = here or { text = ("Buy %s at the auction house"):format(item), subject = subject }
        end
    end
    if auctionHouseOpen or CraftProfit.merchant then
        for _, buy in ipairs(route.buys) do -- tools among them
            local need, source = StillNeeded(buy), PriceSource(buy.id)
            local action = need > 0 and Wanted(buy.id, need .. " " .. ItemName(buy.id), source ~= "vendor" and source ~= "held", buy)
            if action then return action end
        end
        for _, input in ipairs(route.learn) do
            local id = input.learnInfo.itemID
            local action = id and not Known(input.recipe) and Owned(id) == 0
                and Wanted(id, ItemName(id), input.learnInfo.source == "AH", input)
            if action then return action end
        end
        for _, rank in ipairs(route.ranks) do
            local book = rank.source and rank.source.book
            local action = book and Owned(book) == 0 and Wanted(book, rank.source.name, false, rank)
            if action then return action end
        end
    end
    -- In route order: crafting serves the first step, so it comes before learning for later
    -- ones; the first action that can run wins, else the first reason (about the first step).
    local craft = not here and tradeOpen and not route.atCap and CraftAction(route, name) or nil
    local actions = {}
    actions[#actions + 1] = craft
    local trainer = trainerOpen and TrainerAction(route, name) or nil
    actions[#actions + 1] = trainer
    for _, action in ipairs(actions) do
        if action.run then return action end
    end
    local go = Guidance(route, name, craft ~= nil)
    if here and go.place ~= "auction" then
        go = { text = here.text, verb = "Make list", subject = here.subject, place = "auction",
            noButton = not ScarletUI:CanMakeShoppingList() }
    end
    -- Guessed skills may change the route at the first trainer visit, and with it what to buy.
    local guess = false
    if go.place == "auction" and not (route.kept and route.kept.got) and not Store("trainerUnavailable")[name] then
        for _, input in ipairs(route.learn) do guess = guess or CraftProfit.TrainerTells(input.learnInfo) end
    end
    if go.place == "auction" and not go.noButton then
        return { text = ("Make the Auctionator shopping list \"%s\""):format(ShoppingListName(name)), say = go.text,
            hint = guess and "See your trainer first: some skills are guesses, so what to buy may change" or nil,
            verb = go.verb, subject = go.subject, run = function() ExportShoppingList(list) end }
    end
    -- In the step's own place that place's reason says it all; elsewhere the first one, then where to go.
    local there = true
    if go.place == "auction" and auctionHouseOpen then
        go.note = "Buy it in the auction house window"
    elseif go.place == "trainer" and trainer and not trainer.elsewhere then
        go.note = trainer.text
    else
        there = go.place == "craft"
        go.note = actions[1] and actions[1].text
    end
    -- The profession window isn't open on it: the click opens it at the recipe, and the next one crafts.
    if go.recipe then
        local recipe, blocked = go.recipe, StepOpenBlock(go.recipe)
        if not blocked then
            return { text = ("Open %s at %s"):format(name, recipe.name), say = go.text, verb = "Open", subject = go.subject, rest = go.rest,
                run = function() OpenStepRecipe(recipe) end }
        end
        go.note = go.note or blocked
    end
    local first = not there and go.first or nil
    go.hint = go.note and first and go.note .. ". " .. first or go.note or first
    go.short = go.short or first
    return go
end

-- What a route row shows, as an action's subject names it.
local function Subject(entry)
    return entry.step or entry.input or entry.rank or entry.buy or entry.craft or entry.tool
end

-- Lights the row of the step the bar shows, and only that one.
function LightRow(list)
    local lit
    for i = 1, list.subject and list.count or 0 do
        local entry = list.rows[i].entry
        if entry and Subject(entry) == list.subject then lit = list.rows[i] break end
    end
    if list.lit and list.lit ~= lit then list.lit.next:Hide() end
    if lit then lit.next:Show() end
    list.lit = lit
end

-- Sets the bar's words, its button and the lit row to an action, and the
-- button's tooltip while it has one.
function ShowNext(list, action)
    local button = list.next
    button.action = action
    button:SetShown(not action.noButton)
    button:SetEnabled(action.run ~= nil)
    button:SetText(action.verb)
    local say = action.say or action.text
    if list.sayWas ~= say then
        list.sayWas = say
        for _, font in ipairs({ "GameFontHighlightLarge", "GameFontHighlight", "GameFontHighlightSmall" }) do -- smaller for a long name
            list.say:SetFontObject(font)
            list.say:SetText(say)
            if not list.say:IsTruncated() then break end
        end
    end
    -- What the rest of a step needs goes on the small line, as much of it as fits; the button's tooltip has it all.
    local hint = action.hint or action.say and action.text or ""
    local rest = action.rest and action.rest()
    list.hint:SetText(rest and (hint ~= "" and hint .. ". " or "") .. rest or hint)
    if rest and list.hint:IsTruncated() then
        for shown = 5, 0, -1 do
            list.hint:SetText(action.rest(shown))
            if not list.hint:IsTruncated() then break end
        end
    elseif action.short and list.hint:IsTruncated() then
        list.hint:SetText(action.short)
    end
    list.hint:SetTextColor(unpack(action.run and GREY or OLD))
    list.subject = action.subject
    LightRow(list)
    if action.noButton or not GameTooltip:IsOwned(button) then return end
    GameTooltip:ClearLines()
    GameTooltip:AddLine("Next step")
    GameTooltip:AddLine("Does the next thing in the list for where you are: learns at your trainer, "
        .. "crafts at the profession window, or makes an Auctionator shopping list of what to buy at the auction house. "
        .. "One click does one thing.", 1, 1, 1, true)
    if action.run then
        GameTooltip:AddLine("Click: " .. action.text, 0.3, 1, 0.3, true)
        if rest then GameTooltip:AddLine(rest, OLD[1], OLD[2], OLD[3], true) end
    else
        if action.hint then GameTooltip:AddLine(action.hint, OLD[1], OLD[2], OLD[3], true) end
        GameTooltip:AddLine("Next: " .. action.text, 1, 0.82, 0, true)
    end
    GameTooltip:Show()
end

-- Works out the next step for the route on screen and shows it.
function UpdateNext(list)
    nextRun = nextRun + 1
    if list.bar:IsVisible() then ShowNext(list, NextAction(list, list.route)) end
end

local function UpdateNextButtons()
    if pageList then UpdateNext(pageList) end
end

-- Profession window page -------------------------------------------------
-- Same approach as WhatsTraining's crafting page on Forever: a side tab that covers the
-- native page, plus a copy of the selected native tab drawn over it to switch back.
-- ponytail: no Gamepad UI handling and the native title/portrait stay as they are.

local function AttachProfessionPage()
    local book = ProfessionsFrame
    if not book.rightProfessionTabs then return end

    local active, selectedTab, queued
    local nativeTabs = { book.ProfessionsOverviewTab }
    for _, tab in ipairs(book.rightProfessionTabs) do tinsert(nativeTabs, tab) end

    local page = CreateFrame("Frame", "ScarletUICraftProfitPage", book)
    page:Hide()
    page:SetPoint("TOPLEFT", 3, -24)
    page:SetPoint("BOTTOMRIGHT", -3, 3)
    page:EnableMouse(true)
    page:EnableMouseWheel(true)
    page:SetScript("OnMouseWheel", function() end)
    -- The page stays below the portrait's level, so addon overlays on the native page
    -- (Auctionator's To Craft box sits at level 520) would draw through; fade that page instead.
    page:SetScript("OnShow", function() book.CraftingPage:SetAlpha(0) end)
    page:SetScript("OnHide", function() book.CraftingPage:SetAlpha(1) end)

    local function Paint(container)
        local canvas = CreateFrame("Frame", nil, container)
        canvas:SetAllPoints(page)
        local backing = canvas:CreateTexture(nil, "BACKGROUND")
        backing:SetAllPoints()
        backing:SetColorTexture(0.06, 0.05, 0.04, 1)
        -- the native atlas's first 54px hold the full header and crease
        local header = CreateFrame("Frame", nil, canvas)
        header:SetPoint("TOPLEFT", book, "TOPLEFT", 3, -21)
        header:SetPoint("TOPRIGHT", book, "TOPRIGHT", -3, -21)
        header:SetHeight(54)
        header:SetClipsChildren(true)
        local headerArt = header:CreateTexture(nil, "ARTWORK")
        headerArt:SetAtlas("Profession-Background-Template2", true)
        headerArt:SetPoint("TOPLEFT")
        headerArt:SetPoint("TOPRIGHT")
        local art = canvas:CreateTexture(nil, "ARTWORK")
        art:SetAtlas("Profession-Background-Overview")
        art:SetAllPoints()
    end
    Paint(page)

    -- Rank bars sit in HIGH strata, so cover just their rectangles with the same art.
    local bars = { book.CraftingPage.RankBar }
    local content = book.BookPage and book.BookPage.ProfessionsContentFrame
    for _, key in ipairs({ "PrimaryProfession1", "PrimaryProfession2", "SecondaryProfession1",
        "SecondaryProfession2", "SecondaryProfession3" }) do
        if content and content[key] then tinsert(bars, content[key].StatusBar) end
    end
    for _, bar in ipairs(bars) do
        local cover = CreateFrame("Frame", nil, page)
        cover:SetPoint("TOPLEFT", bar.Border, "TOPLEFT", -2, 2)
        cover:SetPoint("BOTTOMRIGHT", bar.Border, "BOTTOMRIGHT", 2, -2)
        cover:SetFrameStrata("HIGH")
        cover:SetFrameLevel(bar:GetFrameLevel() + 10)
        cover:SetClipsChildren(true)
        cover:EnableMouse(true)
        Paint(cover)
    end

    local list = CreateList(page)
    -- Header strip: the title bar's shadow ends at book y -25, the crease's ridge starts at -68
    -- and its shadow ends at -75. The dropdown sits centred at -47, the tabs stand on the crease.
    list:SetPoint("TOPLEFT", 8, -4)
    list:SetPoint("BOTTOMRIGHT", -8, 4)

    local function MakeTab()
        local tab = CreateFrame("Frame", nil, book, "LargeSideTabButtonTemplate")
        tab:Hide()
        tab:EnableMouse(true)
        tab:SetFillToInterior(true)
        tab:SetChecked(false)
        tab:HookScript("OnHide", function(self)
            local tooltip = GetAppropriateTooltip()
            if tooltip:IsOwned(self) then tooltip:Hide() end
        end)
        return tab
    end
    local launcher = MakeTab()
    launcher.Icon:SetTexture(ICON)
    launcher.tooltipText = "Craft Profit"
    local returnTab = MakeTab()

    local function SelectedNativeTab()
        local selected
        for _, tab in ipairs(nativeTabs) do
            if tab:IsShown() and tab.SelectedTexture:IsShown() then selected = tab end
        end
        return selected
    end

    -- Below the lowest profession tab; the tab count changes with learned professions.
    local function PlaceLauncher()
        local lowest
        for _, tab in ipairs(book.rightProfessionTabs) do
            if tab:IsShown() and tab:GetBottom() and (not lowest or tab:GetBottom() < lowest:GetBottom()) then
                lowest = tab
            end
        end
        launcher:ClearAllPoints()
        launcher:SetPoint("TOPLEFT", lowest or book.ProfessionsOverviewTab, "BOTTOMLEFT", 0, -4)
    end

    local function Sync()
        queued = false
        if not book:IsVisible() or not Settings().enabled then
            active = false
            page:Hide()
            launcher:Hide()
            returnTab:Hide()
            return
        end
        local selected = SelectedNativeTab()
        if selected ~= selectedTab then active = false end

        local level = book.PortraitContainer:GetFrameLevel() - 10
        page:SetFrameLevel(level)
        list:SetFrameLevel(level + 1000)
        launcher:SetFrameLevel(level + 1)
        returnTab:SetFrameLevel(level + 1)
        PlaceLauncher()
        launcher:SetChecked(active)
        launcher:Show()
        page:SetShown(active)

        returnTab:SetShown(active and selected ~= nil)
        if active and selected then
            returnTab:ClearAllPoints()
            returnTab:SetPoint("CENTER", selected)
            returnTab.Icon:SetTexture(selected.Icon:GetTexture())
            returnTab.tooltipText = selected.tooltipText
        end
    end

    local function Request()
        if queued then return end
        queued = true
        RunNextFrame(Sync)
    end
    local function Deactivate()
        active = false
        Request()
    end
    requestSync = Request

    launcher:SetCustomOnMouseUpHandler(function(_, button, upInside)
        if button ~= "LeftButton" or not upInside then return end
        selectedTab = SelectedNativeTab()
        active = not active
        Sync()
    end)
    local function ReturnToNative(_, button, upInside)
        if button ~= "LeftButton" or not upInside then return end
        active = false
        Sync()
    end
    returnTab:SetCustomOnMouseUpHandler(ReturnToNative)
    for _, tab in ipairs(nativeTabs) do tab:HookScript("OnMouseUp", ReturnToNative) end

    EventRegistry:RegisterCallback("ProfessionsFrame.Show", Request, page)
    EventRegistry:RegisterCallback("ProfessionsFrame.Hide", Deactivate, page)
    EventRegistry:RegisterCallback("Professions.ProfessionSelected", Deactivate, page)
    EventRegistry:RegisterCallback("Professions.ShowSelectedCraftingPage", Deactivate, page)
    book:HookScript("OnSizeChanged", Request)
    page:RegisterEvent("TRADE_SKILL_SHOW")
    page:RegisterEvent("UI_SCALE_CHANGED")
    page:SetScript("OnEvent", function(_, event)
        if event == "TRADE_SKILL_SHOW" then Deactivate() else Request() end
    end)
    Request()
end

-- Setup ------------------------------------------------------------------

-- Applies the Craft Profit switch: off removes the tab.
function ScarletUI:UpdateCraftProfit()
    if requestSync then requestSync() end
end

function ScarletUI:SetupCraftProfit()
    -- The standalone Craft Profit addon defines CraftProfit_Toggle; leave it to it.
    if self:GetWoWVersion() ~= "FOREVER" or CraftProfit_Toggle then
        return
    end
    self.craftProfitSupported = true -- shows the setting, grayed out without a price source
    -- An old save's list of items once priced, no longer used.
    if self.db.factionrealm then self.db.factionrealm.craftProfitPriced = nil end
    -- Runs again when a price source loads later (Modules/Tooltips.lua).
    if watcher or not (self:HasPriceSource() and C_TradeSkillUI) then
        return
    end
    T = C_TradeSkillUI
    Settings().routeAuction = nil -- the route's old Count auction sales box, removed
    MoveRanks()
    local E = Enum.TradeskillRelativeDifficulty or { Optimal = 0, Medium = 1, Easy = 2, Trivial = 3 }
    DIFFICULTY = { [E.Optimal] = "optimal", [E.Medium] = "medium", [E.Easy] = "easy", [E.Trivial] = "trivial" }

    watcher = CreateFrame("Frame")
    EventUtil.ContinueOnAddOnLoaded("Blizzard_Professions", AttachProfessionPage)

    Refresh = self:Timed("Craft Profit refresh", Refresh)
    Continue = self:Timed("Craft Profit list", Step)
    -- Every event joins one queue, which runs once they have been quiet for
    -- QUIET seconds (or MAX_WAIT after the first): the events of one change (a craft
    -- fires several TRADE_SKILL_LIST_UPDATEs, a BAG_UPDATE_DELAYED and
    -- SKILL_LINES_CHANGED) give one refresh, after the reads they asked for. A
    -- refresh with nothing changed redraws nothing.
    local QUIET, MAX_WAIT = 0.3, 1
    local tasks, due, latest = {}, 0, 0
    local function RunQueue()
        local wait = due - GetTime()
        if wait > 0.001 then
            C_Timer.After(wait, RunQueue)
            return
        end
        queued = false
        local run = tasks
        tasks = {}
        for fn in pairs(run) do fn() end
        if not run[StartScan] and not scanJob then Refresh() end -- else the scan refreshes when it ends
    end
    local function Queue(task)
        if task then tasks[task] = true end
        local now = GetTime()
        if not queued then
            queued, latest = true, now + MAX_WAIT
            C_Timer.After(QUIET, RunQueue)
        end
        due = math.min(now + QUIET, latest)
    end
    ScanStep = self:Timed("Craft Profit scan", RunScan)
    local QueuedTrainer = self:Timed("Craft Profit trainer", RecordTrainer)
    local QueuedMerchant = self:Timed("Craft Profit merchant", RecordMerchant)
    for _, event in ipairs({ "TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE", "GET_ITEM_INFO_RECEIVED",
        "TRAINER_SHOW", "TRAINER_UPDATE", "MERCHANT_SHOW", "MERCHANT_UPDATE", "MERCHANT_CLOSED", "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED",
        "BAG_UPDATE_DELAYED", "TRADE_SKILL_CLOSE", "TRAINER_CLOSED", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED",
        "PLAYER_MONEY", "SKILL_LINES_CHANGED", "SPELLS_CHANGED" }) do
        watcher:RegisterEvent(event)
    end
    local valid = C_EventUtils and C_EventUtils.IsEventValid
    if not valid or valid("NEW_RECIPE_LEARNED") then pcall(watcher.RegisterEvent, watcher, "NEW_RECIPE_LEARNED") end
    WatchPurchases()
    watcher:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
    watcher:SetScript("OnEvent", function(_, event, itemID, success, ...)
        if event == "UNIT_SPELLCAST_SUCCEEDED" then
            -- A craft is the cast of its recipe's spell, whose ID is the recipe's.
            local spell = tradeOpen and Readable(...)
            if spell and schematics[spell] then crafts = crafts + 1 end
        elseif PURCHASE_EVENTS[event] then
            PURCHASE_EVENTS[event](itemID)
        elseif event == "TRAINER_CLOSED" then
            trainerOpen = nil
            UpdateNextButtons()
        elseif event == "PLAYER_MONEY" then
            -- What can be learned at a trainer; elsewhere with the change's other events.
            if trainerOpen then UpdateNextButtons() else Queue() end
        elseif event == "SPELLS_CHANGED" or event == "NEW_RECIPE_LEARNED" then
            recipeChanges = recipeChanges + 1
            if SpecializationsChanged() then Changed() end
            if tradeOpen then Queue(StartScan) end
        elseif event == "PLAYER_REGEN_DISABLED" or event == "PLAYER_REGEN_ENABLED" then
            fighting = event == "PLAYER_REGEN_DISABLED"
            UpdateNextButtons()
            -- A step row's tooltip says whether a click opens its recipe, which combat changes.
            if hovered and hovered:IsVisible() then ShowTooltip(hovered) end
        elseif event == "GET_ITEM_INFO_RECEIVED" then
            -- Any item anyone loads fires this; only the ones a build waits for count.
            itemLoads = itemLoads + 1
            if not itemID or (issecretvalue and issecretvalue(itemID)) then return end
            if not success then missingItems[itemID] = true end
            if awaited[itemID] then
                awaited[itemID] = nil
                Changed()
                Queue()
            end
        elseif event == "TRAINER_SHOW" or event == "TRAINER_UPDATE" then
            trainerOpen, recipeChanges = true, recipeChanges + 1
            Queue(QueuedTrainer)
        elseif event == "MERCHANT_SHOW" or event == "MERCHANT_UPDATE" then
            merchantOpen = true
            Queue(QueuedMerchant)
        elseif event == "MERCHANT_CLOSED" then
            merchantOpen, CraftProfit.merchant = nil, nil
            UpdateNextButtons()
        elseif event == "AUCTION_HOUSE_SHOW" then
            auctionHouseOpen = true
            UpdateNextButtons()
        elseif event == "AUCTION_HOUSE_CLOSED" then
            auctionHouseOpen = nil
            Changed() -- the price sources scan at the auction house
            Queue()
        elseif event == "TRADE_SKILL_CLOSE" then
            tradeOpen = nil
            if lastPlan then lastPlan.crafts = crafts end -- what changes the route while it is closed isn't a craft
            UpdateNextButtons()
            -- The recipes are gone with the window: a scan still under way stops unsaved.
            if scanJob then
                scanJob, scanAgain = nil, nil
                Queue() -- the refresh it would have run
            end
        elseif event == "SKILL_LINES_CHANGED" then
            -- Fires on skill-ups too; only a learned or unlearned profession changes the lists.
            synced, recipeChanges = false, recipeChanges + 1
            if SyncProfessions() then Queue() end
        elseif event == "BAG_UPDATE_DELAYED" then
            bagVersion = bagVersion + 1 -- only the route reads bags
            CheckMail()
            CraftProfit.CheckMerchant()
            -- With the window open the route takes the bags and the skill from one moment: a
            -- craft's materials counted at the skill before it would plan something else for a while.
            Queue(tradeOpen and Settings().route and StartScan or nil)
        else
            if event == "TRADE_SKILL_SHOW" then scanned, tradeOpen = nil, true end -- opening picks the opened profession
            Queue(StartScan)
        end
    end)
end

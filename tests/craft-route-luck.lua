-- Run from the addon root: python tools/run-tests.py craft-route-luck
-- Craft Profit's Level route (Modules/CraftProfit.lua) as a player who never read an explanation
-- follows it: what the money says, what to buy, and what luck does to it. The owner's case of
-- 2026-12-28 (Tailoring 172 to 225, Black Mageweave Leggings first, 11 of them in the bags) with the
-- route audit's recipes and prices (tests/fixtures/craft-audit.lua):
-- 1. every amount of money says in words whether it is earned or paid, never with a minus sign;
-- 2. the two routes compared in one sentence;
-- 3. the shopping list is enough in at least 90 of 100 runs, its spares shown, none for sure steps;
-- 4. a step the bags hold only a part for says how many of how many, and what to get for the rest;
-- 5. the route played from the first shopping trip to 225 with good, usual and bad luck: how often
--    the player has to go back to the auction house, against what the code before did;
-- 6. every text fits its place, at each width the profession window has.
local mock = dofile("tests/mock.lua")
local RECIPES, ITEMS = dofile("tests/fixtures/craft-audit.lua")
local PROFESSIONS = { [129] = "First Aid", [185] = "Cooking", [186] = "Mining", [197] = "Tailoring", [333] = "Enchanting" }
local idByName = {}
for id, item in pairs(ITEMS) do idByName[item[1]] = id end
local MODULES = {} -- read once: they are loaded a few hundred times
for i, name in ipairs({ "CraftProfit", "CraftProfitThresholds", "CraftProfitRecipes" }) do
    MODULES[i] = assert(loadfile("Modules/" .. name .. ".lua"))
end

local CP, list, db, book, HELD, SKILL, KNOWN, made, crafted, byID, recipes, profName
local PRICE -- item = copper, over the fixture's

local function Settle()
    mock.fire("BAG_UPDATE_DELAYED")
    mock.wait(1)
    assert(#mock.errors == 0, mock.errors[1])
end

-- o: line (the skill line, else Tailoring), skill, max, target, fast (that route is picked), held (item =
-- count), price (item = copper, false for none), without (recipe IDs the game doesn't have),
-- tool (what the recipes learned from an item need besides).
local function Load(o)
    mock.reset()
    recipes, profName = {}, PROFESSIONS[o.line or 197]
    for _, r in ipairs(RECIPES[o.line or 197]) do
        if not (o.without and o.without[r[1]]) then recipes[#recipes + 1] = r end
    end
    Enum = {}
    book = mock.professionsBook()
    HELD, SKILL, PRICE = {}, o.skill, o.price or {}
    for id, n in pairs(o.held or {}) do HELD[id] = n end
    SecondsToTime = function(s) return s .. " sec" end
    GameTooltip_Hide = function() end
    GameTooltip = mock.Frame("GameTooltip")
    GameTooltip.SetOwner = function(self, owner) self.lines, self.owner = {}, owner end
    GameTooltip.IsOwned = function(self, owner) return self.owner == owner end
    GameTooltip.ClearLines = function(self) self.lines = {} end
    GameTooltip.AddLine = function(self, text) self.lines[#self.lines + 1] = text end
    GameTooltip.AddDoubleLine = function(self, a, b) self.lines[#self.lines + 1] = a .. ": " .. b end
    time = os.time
    mock.templates.WowStyle1DropdownTemplate = function(f)
        f.SetupMenu = function() end
        f.GenerateMenu = function() end
    end
    byID, KNOWN = {}, {}
    for _, r in ipairs(recipes) do
        byID[r[1]] = r
        KNOWN[r[1]] = r[5] == true or r[5][2] and r[5][1] <= SKILL or nil
    end
    IsPlayerSpell = function(id) return KNOWN[id] == true end
    local function Price(id)
        if PRICE[id] ~= nil then return PRICE[id] or nil end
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
        GetItemCount = function(id) return HELD[idByName[id] or id] or 0 end,
    }
    C_TooltipInfo = { GetItemByID = function(id)
        return { lines = { { leftText = ("Requires %s (%d)"):format(profName, ITEMS[id][5]) } } }
    end }
    C_TradeSkillUI = {
        GetBaseProfessionInfo = function()
            return { professionID = o.line or 197, professionName = profName, skillLevel = SKILL, maxSkillLevel = o.max or 225 }
        end,
        GetChildProfessionInfo = function() end,
        GetAllRecipeIDs = function()
            local ids = {}
            for id in pairs(byID) do ids[#ids + 1] = id end
            table.sort(ids)
            return ids
        end,
        GetRecipeInfo = function(id)
            return { name = byID[id][2], learned = KNOWN[id] == true, relativeDifficulty = KNOWN[id] and 1 or nil,
                maxTrivialLevel = 0, numSkillUps = 1 }
        end,
        GetRecipeSchematic = function(id)
            local r, slots = byID[id], {}
            for i = 8, #r, 2 do slots[#slots + 1] = { reagents = { { itemID = r[i] } }, quantityRequired = r[i + 1] } end
            return { outputItemID = r[3] > 0 and r[3] or nil, quantityMin = r[4], quantityMax = r[4], reagentSlotSchematics = slots }
        end,
        GetCraftableCount = function(id)
            local r, n = byID[id], math.huge
            for i = 8, #r, 2 do n = math.min(n, math.floor((HELD[r[i]] or 0) / r[i + 1])) end
            return n
        end,
        CraftRecipe = function(id, n) crafted = { id = id, n = n } end,
        OpenRecipe = function() end,
        GetRecipeRequirements = function(id)
            local r, needs = byID[id], {}
            if r[6] then needs[1] = { name = r[6], type = 0, met = false } end
            if o.tool and type(r[5]) == "table" and not r[5][2] then needs[#needs + 1] = { name = o.tool, type = 1, met = false } end
            for _, name in ipairs(r[7]) do needs[#needs + 1] = { name = name, type = 1, met = (HELD[idByName[name]] or 0) > 0 } end
            return needs
        end,
    }
    GetMoney = function() return 1e9 end
    db = { global = { craftProfit = { enabled = true, route = true } },
        char = { craftProfit = { professions = {}, targets = { [profName] = o.target or 225 }, routeFast = o.fast } }, factionrealm = {} }
    ScarletUI = {
        Timed = function(_, _, fn) return fn end,
        db = db,
        GetWoWVersion = function() return "FOREVER" end,
        HasPriceSource = function() return true end,
        CanMakeShoppingList = function() return true end,
        MakeShoppingList = function(_, _, items) made = items end,
        BuyPrice = function(_, id) return Price(id) end,
        VendorPrice = function(_, id) return Sold(id) end,
        AuctionPrice = function(_, id) if Price(id) and not Sold(id) then return Price(id), 0 end end,
        PriceItemID = function(_, name) return idByName[name] end,
        IndexPriceItemNames = function() end,
        Print = function() end,
    }
    C_AuctionHouse = { ConfirmCommoditiesPurchase = function() end }
    mock.helpers()
    for _, module in ipairs(MODULES) do module() end
    CP = ScarletUI.CraftProfit
    CP.BUDGET = math.huge
    ScarletUI:SetupCraftProfit()
    book.Open()
    mock.fire("TRADE_SKILL_SHOW")
    book.Open()
    mock.wait(1)
    list = book.List()
    assert(#mock.errors == 0, mock.errors[1])
end

local function Plain(text) return (tostring(text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
local function Has(text, find) return Plain(text):find(find, 1, true) ~= nil end

-- One visit to the auction house and a merchant: buys what the list asks for until it asks for
-- nothing more. The purchases go through the mailbox, collected on the way out.
local function Shop(bought)
    mock.fire("AUCTION_HOUSE_SHOW")
    for _ = 1, 10 do
        local any = false
        for _, buy in ipairs(list.route.buys) do
            if buy.buy > 0 then
                any = true
                if ITEMS[buy.id][4] then
                    HELD[buy.id] = (HELD[buy.id] or 0) + buy.buy
                else
                    C_AuctionHouse.ConfirmCommoditiesPurchase(buy.id, buy.buy)
                    mock.fire("COMMODITY_PURCHASE_SUCCEEDED")
                    HELD[buy.id] = (HELD[buy.id] or 0) + buy.buy
                end
                bought[buy.id] = (bought[buy.id] or 0) + buy.buy
            end
        end
        if not any then break end
        Settle()
    end
    mock.fire("AUCTION_HOUSE_CLOSED")
    mock.wait(1)
end

-- A trainer visit that learns all the route wants and the skill allows. upTo: what the trainer's recipes
-- need at most (any).
local function Train(upTo)
    local services = {}
    for _, r in ipairs(recipes) do
        if r[5] ~= true and r[5][2] and r[5][1] <= (upTo or 300) then services[#services + 1] = r end
    end
    IsTradeskillTrainer = function() return true end
    GetNumTrainerServices = function() return #services end
    GetTrainerServiceInfo = function(i)
        local r = services[i]
        return r[2], KNOWN[r[1]] and "used" or r[5][1] <= SKILL and "available" or "unavailable"
    end
    GetTrainerServiceSkillReq = function(i) return profName, services[i][5][1], false end
    GetTrainerServiceCost = function(i) return services[i][5][2] end
    BuyTrainerService = function(i) KNOWN[services[i][1]] = true end
    mock.fire("TRAINER_SHOW")
    mock.wait(1)
    for _ = 1, 10 do
        local action = list.next.action
        if not (action.run and action.verb == "Learn") then break end
        action.run()
        mock.fire("NEW_RECIPE_LEARNED")
        Settle()
    end
    mock.fire("TRAINER_CLOSED")
    IsTradeskillTrainer = function() return false end
    mock.wait(1)
end

-- The route's recipes still to craft, in order: "12049,18401".
local function Order()
    local ids = {}
    for _, step in ipairs(list.route.steps) do
        if ids[#ids] ~= step.recipe.recipe.id then ids[#ids + 1] = step.recipe.recipe.id end
    end
    return table.concat(ids, ",")
end

-- Follows the bar from a first shopping trip to the target. luck(chance) says whether a craft gives
-- a point. seenTrainer: the first trip starts at the trainer; else only when the bar says so. Returns the
-- trips to the auction house, what was bought (item = count), and how often the route's recipes
-- changed after the first trip (other than the finished ones going).
local function Follow(luck, seenTrainer)
    local trips, bought, changes = 1, {}, 0
    mock.fire("AUCTION_HOUSE_SHOW")
    if seenTrainer or Has(list.hint.text, "See your trainer first") then Train() end
    Shop(bought)
    local order = Order()
    for _ = 1, 400 do
        if SKILL >= 225 then return trips, bought, changes end
        local action, now = list.next.action, Order()
        if order:sub(-#now) ~= now then changes = changes + 1 end
        order = now
        if action.run and action.verb == "Craft" then
            crafted = nil
            action.run()
            local r = byID[crafted.id]
            local yellow, grey = CP.YellowGrey(crafted.id)
            for _ = 1, crafted.n do
                for i = 8, #r, 2 do HELD[r[i]] = HELD[r[i]] - r[i + 1] end
                if ITEMS[r[3]] and r[2]:find("^Bolt") then HELD[r[3]] = (HELD[r[3]] or 0) + r[4] end
                if SKILL < 225 and luck(CP.SkillUpChance(SKILL, yellow, grey)) then SKILL = SKILL + 1 end
            end
            mock.fire("TRADE_SKILL_LIST_UPDATE")
            Settle()
        elseif action.verb == "Make list" or action.verb == "Buy" then
            trips = trips + 1
            Shop(bought)
        elseif action.verb == "Learn" then
            Train()
        else
            error(("stuck: %s / %s / %s"):format(tostring(action.verb), list.say.text, tostring(list.hint.text)))
        end
    end
    error("never reached 225, at " .. SKILL)
end

local function Rows(kind)
    local rows = {}
    for _, row in ipairs(list.rows) do
        if row:IsShown() and row.entry and (not kind or row.entry.kind == kind) then rows[#rows + 1] = row end
    end
    return rows
end
local function Tip(frame)
    frame.scripts.OnEnter(frame)
    return Plain(table.concat(GameTooltip.lines, " / "))
end

-- The owner's case. The pictures don't show their prices or the rest of their bags; these give the
-- same first step (about 16 Black Mageweave Leggings), the same 11 the bags allow, and routes that
-- earn. The patterns are left out, as none was in their route, and the vest, which they hadn't learned.
local function Owner(o)
    local price = { [idByName["Mageweave Cloth"]] = 240, [idByName["Bolt of Mageweave"]] = 1400, [idByName["Runecloth"]] = 380 }
    for name, id in pairs(idByName) do if name:find("^Pattern: ") then price[id] = false end end
    local held = { [idByName["Bolt of Mageweave"]] = 22, [idByName["Silken Thread"]] = 33, [idByName["Runecloth"]] = 100 }
    Load({ skill = 172, fast = o.fast, price = price, held = o.held or held, without = { [12048] = true } })
end

-- Seeded rolls between 0 and 1, the same on every run.
local function Rolls(seed)
    local x = seed * 7919 + 13
    local function Roll()
        x = x * 48271 % 2147483647
        return x / 2147483647
    end
    for _ = 1, 5 do Roll() end
    return Roll
end

-- 1. Money in words ----------------------------------------------------------
-- An amount says what it is right before it; none has a sign, and no number a "~".
local function InWords(text, where)
    text = Plain(text)
    where = where .. ": " .. text
    assert(not text:find("~", 1, true) and not text:find("%f[^%s%(]%-%d") and not text:find("^%-%d") and not text:find("\226\136\146", 1, true), where)
    assert(not text:find("%d[gsc] 0[sc]"), where) -- "45s 0c"
    return text
end
local MONEY = "^%d+[gsc]"
local function Column(text, where) -- a row's Gold column
    text = InWords(text, where)
    assert(text == "" or text == "price unknown" or text == "unsure" or text == "costs nothing" or text == "costs about ?"
        or text:gsub("^earns ", ""):gsub("^costs ", ""):gsub("^about ", ""):find(MONEY) and text:find("^%l+ "), where .. ": " .. text)
end
do
    Owner({ fast = true })
    -- The two pictures' numbers.
    for _, case in ipairs({
        { -204600, 111, "earns 20g 46s, 111 crafts" }, { -68200, 58, "earns 6g 82s, 58 crafts" },
        { -156200, 101, "earns 15g 62s, 101 crafts" }, { -19600, 48, "earns 1g 96s, 48 crafts" },
        { 37100, 1, "costs 3g 71s, 1 craft" }, { 4500, 2, "costs 45s, 2 crafts" }, { 0, 3, "costs nothing, 3 crafts" },
    }) do
        assert(Plain(CP.ChoiceText("Save gold", { total = case[1], skillCrafts = case[2] })) == "Save gold: " .. case[3], case[3])
    end
    assert(Plain(CP.Paid(-74900)) == "earns 7g 49s" and Plain(CP.Paid(37100)) == "costs 3g 71s") -- the pictures' step rows
    assert(Plain(CP.Paid(4500, true)) == "costs about 45s", "a guessed fee")
    assert(Plain(CP.FooterText({ spend = 100000, spareSpend = 20000, recipesCost = 5000, sales = 300000 }))
        == "You pay 10g 50s first, 2g of it for spare materials. Vendors then pay you 30g.")
    -- What has no known price is named, on the line under the list instead of the spares.
    local route = { spend = 154600, spareSpend = 7600, recipesCost = 0, sales = 167100, unknown = { recipes = true }, todo = true }
    assert(Plain(CP.FooterText(route)) == "You pay 15g 46s first, 76s of it for spare materials, plus recipes with no known price. "
        .. "Vendors then pay you 16g 71s.")
    assert(Plain(CP.FooterText(route, true)) == "You pay 15g 46s first, plus recipes with no known price. Vendors then pay you 16g 71s.")
    route.unknown.materials = true
    assert(Plain(CP.FooterText(route, true)):find("plus things with no known price.", 1, true))
    route = { spend = 0, spareSpend = 0, recipesCost = 0, sales = 0, unknown = { recipes = true }, todo = true }
    -- What waits for a trainer: an amount of its own, never in what is paid first.
    local waits = { spend = 100000, spareSpend = 0, recipesCost = 0, sales = 300000, laterSpend = 50000, unknown = { recipes = true } }
    assert(Plain(CP.FooterText(waits)) == "You pay 10g first, plus recipes with no known price. Later about 5g more, "
        .. "for recipes no trainer has shown you yet. Vendors then pay you 30g.")
    assert(Plain(CP.FooterText(waits, true)) == "You pay 10g first, later 5g and recipes with no known price. Vendors pay you 30g.")
    assert(CP.FooterText(route) == "You still pay for recipes with no known price.")
    assert(CP.FooterText({ spend = 0, spareSpend = 0, recipesCost = 0, sales = 0, todo = true }) == "You pay nothing first.")
    assert(Plain(CP.FooterText({ spend = 0, spareSpend = 0, recipesCost = 0, sales = 0 })) == "You have all it needs.")
end
-- Everything on the screen and in its tooltips, before and after shopping.
local function Screen(where)
    InWords(list.say.text, where .. " bar")
    InWords(list.hint.text, where .. " bar")
    InWords(Tip(list.next), where .. " button")
    for _, choice in ipairs(list.choices) do
        assert(InWords(choice.text.text, where):find("^Save %l+: %l+ "), choice.text.text)
        local tip = InWords(Tip(choice), where)
        assert(tip:find("Next to Save %l+: "), tip)
    end
    assert(InWords(list.total.text, where):find("^You "), list.total.text)
    InWords(Tip(list.footer), where)
    for _, row in ipairs(Rows()) do
        InWords(row.name.text, where)
        for c = 1, 3 do InWords(row.cols[c].text, where) end
        Column(row.cols[4].text, where .. ", " .. row.name.text)
        if row.scripts.OnEnter then InWords(Tip(row), where) end
    end
    -- The rows add up to what the choice says: steps, tools and fees (a copper each for rounding).
    local route, sum = list.route, 0
    for _, row in ipairs(Rows()) do
        local e = row.entry
        sum = sum + (e.step and e.kind == "step" and e.step.cost or e.kind == "tool" and e.tool.cost
            or e.kind == "learn" and e.input.learnCost or e.kind == "rank" and e.rank.cost or 0)
    end
    assert(math.abs(sum - route.total) <= #route.buys + 1, ("%s: the rows add up to %d, the total is %d"):format(where, sum, route.total))
    -- The footer never leaves out what has no known price.
    local unknown = false
    for _, row in ipairs(Rows()) do unknown = unknown or Plain(row.cols[4].text) == "price unknown" end
    assert(Has(list.total.text, "no known price") == unknown and Has(Tip(list.footer), "no known price") == unknown, where .. ": " .. list.total.text)
end
for _, fast in ipairs({ true, false }) do
    Owner({ fast = fast })
    Screen("first look")
    -- The sums on the screen add up: what it earns is what vendors pay less what is paid for the usual crafts.
    for _, route in ipairs({ list.route.cheapRoute, list.route.fastRoute }) do
        assert(math.abs(route.spend - route.spareSpend + route.laterSpend + route.recipesCost - route.sales - route.total) < 1)
    end
    local tip = Tip(list.choices[1])
    assert(tip:find("In all it earns [%dgs ]+%. That comes from selling what you make to a vendor%. You pay [%dgs ]+ first"), tip)
    Shop({})
    Screen("after shopping")
    -- Bought, the trainer never seen: the fees are still to pay.
    assert(Plain(list.total.text):find("^You still pay for recipes with no known price%. Later [%dgs ]+ more%. Vendors pay you"), list.total.text)
    Train()
    Screen("after shopping and the trainer")
    assert(Has(list.total.text, "You pay ") and list.route.recipesCost > 0, list.total.text)
end

-- 2. The two routes compared -------------------------------------------------
do
    local function Compare(a, aCrafts, b, bCrafts)
        return Plain(CP.Compare({ total = a, skillCrafts = aCrafts }, { total = b, skillCrafts = bCrafts }))
    end
    -- Both earn: the pictures' two pairs, from either side.
    local text = Compare(-19600, 48, -156200, 101)
    assert(text == "53 fewer crafts, but you earn 13g 66s less.", text)
    text = Compare(-156200, 101, -19600, 48)
    assert(text == "53 more crafts, but you earn 13g 66s more.", text)
    text = Compare(-68200, 58, -204600, 111)
    assert(text == "53 fewer crafts, but you earn 13g 64s less.", text)
    -- Both cost.
    text = Compare(120000, 58, 50000, 111)
    assert(text == "53 fewer crafts, but you pay 7g more.", text)
    text = Compare(50000, 111, 120000, 58)
    assert(text == "53 more crafts, but you pay 7g less.", text)
    -- One of each.
    text = Compare(30000, 58, -50000, 111)
    assert(text == "53 fewer crafts, but you pay 3g instead of earning 5g.", text)
    text = Compare(-50000, 111, 30000, 58)
    assert(text == "53 more crafts, but you earn 5g instead of paying 3g.", text)
    -- Better in both, and the same.
    text = Compare(-50000, 40, -30000, 41)
    assert(text == "1 fewer craft, and you earn 2g more.", text)
    assert(Compare(100, 5, 100, 5) == "Both routes are the same." and Compare(100, 5, 100, 7) == "2 fewer crafts, for the same gold.")
end

-- 3. The list's spares, and the same on the Auctionator list -----------------
for _, fast in ipairs({ true, false }) do
    Owner({ fast = fast })
    mock.fire("AUCTION_HOUSE_SHOW")
    Train()
    local uses, risky, spares = {}, {}, 0
    for _, step in ipairs(list.route.steps) do
        for _, reagent in ipairs(step.recipe.reagents) do
            uses[reagent.id] = true
            if not step.sure then
                risky[reagent.id] = true
                local craft = list.route.via(reagent.id)
                for _, part in ipairs(craft and craft.reagents or {}) do risky[part.id] = true end
            end
        end
    end
    for _, buy in ipairs(list.route.buys) do
        -- Only a material that some step not sure of its points takes has spares.
        assert(buy.spare == 0 or risky[buy.id], ITEMS[buy.id][1] .. " has spares for sure steps")
        if buy.spare > 0 then spares = spares + 1 end
    end
    assert(spares > 0, "no spares at all")
    for _, row in ipairs(Rows("buy")) do
        local buy = row.entry.buy
        local spare = buy.spare > 0 and (" (%d spare)"):format(buy.spare) or ""
        assert(Plain(row.cols[3].text) == (buy.buy > 0 and "buy " .. buy.buy or "enough") .. spare, row.cols[3].text)
        local tip = Tip(row)
        assert(tip:find(("The steps usually take %d."):format(buy.held + buy.made + buy.buy - buy.spare), 1, true), tip)
        assert((tip:find("for crafts that give no skill point", 1, true) ~= nil) == (buy.spare > 0), tip)
    end
    made = nil
    list.export.scripts.OnClick(list.export)
    local wanted, listed = {}, 0
    for _, buy in ipairs(list.route.buys) do
        if buy.buy > 0 then wanted[ITEMS[buy.id][1]] = buy.buy end
    end
    for _, item in ipairs(made) do
        assert(wanted[item.name] == item.quantity, ("Auctionator: %s of %s, not %s"):format(tostring(item.quantity), item.name, tostring(wanted[item.name])))
        listed = listed + 1
    end
    for _ in pairs(wanted) do listed = listed - 1 end
    assert(listed == 0, "everything to buy is on the Auctionator list")
end
-- A route whose crafts all give a point asks for exactly what they take.
Load({ line = 129, skill = 1, max = 75, target = 30, held = {} })
for _, step in ipairs(list.route.steps) do assert(step.sure) end
for _, buy in ipairs(list.route.buys) do assert(buy.spare == 0 and buy.buySpare == 0) end
assert(#list.route.buys > 0 and list.route.spareSpend == 0)

-- 4. A step the bags hold only a part for ------------------------------------
do
    Owner({ fast = false })
    local usual = list.route.steps[1].crafts
    local rest = usual - 11
    assert(Has(list.say.text, ("Craft 11 of about %d Black Mageweave Leggings"):format(usual)), list.say.text)
    local hint = ("For the other %d: buy %d Mageweave Cloth, %d Silken Thread"):format(rest, rest * 10, rest * 3)
    assert(Has(list.hint.text, hint), list.hint.text)
    assert(Has(Tip(list.next), hint), "the button's tooltip has it all")
    -- At the auction house the buying comes first, while the player still stands there.
    mock.fire("AUCTION_HOUSE_SHOW")
    mock.wait(1)
    assert(Has(list.say.text, "auction house") or Has(list.say.text, "Auctionator") or Has(list.hint.text, "See your trainer first"),
        list.say.text .. " / " .. list.hint.text)
    Shop({})
    -- Bought, but not made into bolts yet.
    assert(Has(list.say.text, ("Craft 11 of about %d "):format(usual))
        and Has(list.hint.text, ("For the other %d: make %d Bolt of Mageweave"):format(rest, rest * 2)), list.hint.text)
    -- All there: no "of".
    HELD[idByName["Bolt of Mageweave"]] = 400
    Settle()
    assert(Has(list.say.text, ("Craft %d Black Mageweave Leggings"):format(usual)) and list.hint.text == "", list.say.text .. " / " .. list.hint.text)
    -- One short of a step that is sure: no "about", and the last one in words.
    local cp = { route = list.route, step = { sure = true } }
    local leggings = list.route.steps[1].recipe.recipe
    HELD[idByName["Bolt of Mageweave"]], HELD[idByName["Mageweave Cloth"]], HELD[idByName["Silken Thread"]] = 4, 0, 100
    local text, more = CP.CraftText(cp.route, leggings, 2, 3, cp.step)
    assert(text == "Craft 2 of 3 Black Mageweave Leggings" and more() == "For the last one: buy 10 Mageweave Cloth", text .. " / " .. more())
end

-- What a later step needs besides materials is named too, while the player is where it is sold.
do
    Load({ line = 129, skill = 150, max = 225, target = 225 })
    local input
    for _, learn in ipairs(list.route.learn) do if learn.learnInfo.source == "AH" then input = input or learn end end
    assert(input and list.route.steps[1].recipe ~= input, "a later step's manual is sold at the auction house")
    local manual = input.learnInfo.itemID
    mock.fire("AUCTION_HOUSE_SHOW")
    mock.wait(1)
    for _ = 1, 5 do
        for _, buy in ipairs(list.route.buys) do HELD[buy.id] = (HELD[buy.id] or 0) + buy.buy end
        Settle()
    end
    assert(Has(list.say.text, ("Buy %s at the auction house"):format(ITEMS[manual][1])), list.say.text)
    assert(list.subject == input or list.subject.recipe.id == input.recipe.id)
    -- The same at a merchant who sells it.
    mock.fire("AUCTION_HOUSE_CLOSED")
    MerchantFrame = mock.Frame("Frame")
    GetMerchantNumItems, GetMerchantItemID = function() return 1 end, function() return manual end
    C_MerchantFrame = { GetItemInfo = function() return { name = ITEMS[manual][1], price = 100, stackCount = 1 } end }
    mock.fire("MERCHANT_SHOW")
    mock.wait(1)
    assert(Has(list.say.text, ("Buy %s from this merchant"):format(ITEMS[manual][1])), list.say.text)
    for _, learn in ipairs(list.route.learn) do
        if learn.learnInfo.itemID then HELD[learn.learnInfo.itemID] = 1 end
    end
    Settle()
    assert(not Has(list.say.text, "Buy "), list.say.text)
    mock.fire("MERCHANT_CLOSED")
    -- A tool for a later step.
    Load({ line = 185, skill = 1, max = 75, target = 300, tool = "Flint and Tinder" })
    local tool
    for _, buy in ipairs(list.route.buys) do if ITEMS[buy.id][1] == "Flint and Tinder" then tool = buy end end
    assert(tool and tool.buy == 1, "a tool to buy is on the shopping list")
    mock.fire("AUCTION_HOUSE_SHOW")
    mock.wait(1)
    for _ = 1, 5 do
        for _, buy in ipairs(list.route.buys) do
            if ITEMS[buy.id][1] ~= "Flint and Tinder" then HELD[buy.id] = (HELD[buy.id] or 0) + buy.buy end
        end
        Settle()
    end
    assert(Has(list.say.text, "Flint and Tinder at the auction house"), list.say.text)
end

-- 5. From the first shopping trip to 225 with good, usual and bad luck -------
-- Every chance a quarter better, as it is, or a fifth worse; a sure craft stays sure.
-- before: the trips to the auction house the module needed at commit ab15079 ("Merge branch
-- 'stat-drink-reminder-icon'"), counted with this same replay over seeds 1 to 20. Its bar
-- never said to see the trainer first. The usual luck here goes on to seed 100.
local LUCK = { { "good", 1.25 }, { "usual", 1 }, { "bad", 0.8 } }
for _, choice in ipairs({
    { name = "Save time", fast = true, before = { good = 43, usual = 44, bad = 49 }, share = 0.12 }, -- the pictures' choice
    { name = "Save gold", before = { good = 49, usual = 55, bad = 109 }, share = 0.35 },
}) do
    for _, luck in ipairs(LUCK) do
        local trips, enough, spent, left = 0, 0, 0, 0
        for seed = 1, luck[1] == "usual" and 100 or 20 do
            Owner({ fast = choice.fast })
            local Roll = Rolls(seed)
            local n, bought, changes = Follow(function(chance) return chance >= 1 or Roll() < chance * luck[2] end)
            if seed <= 20 then trips = trips + n end
            if n == 1 then enough = enough + 1 end
            assert(changes == 0, ("%s, seed %d: the route changed after it was bought for"):format(choice.name, seed))
            for id, count in pairs(bought) do
                spent = spent + count * ITEMS[id][3]
                left = left + math.min(count, HELD[id]) * ITEMS[id][3]
            end
        end
        local where = ("%s, %s luck: %d trips in 20 runs, %d before"):format(choice.name, luck[1], trips, choice.before[luck[1]])
        assert(trips < choice.before[luck[1]], where)
        if luck[1] == "usual" then
            assert(enough >= 90, ("%s: one trip was enough in %d of 100"):format(choice.name, enough))
            assert(left <= spent * choice.share, ("%s: %d%% of what was bought is left"):format(choice.name, 100 * left / spent))
        end
    end
end
-- Prices moving don't move it either, nor whether a bolt is made or bought; a click on its line lets
-- go, and only then.
local function PricesTo(prices)
    for name, price in pairs(prices) do PRICE[idByName[name]] = price end
    mock.fire("AUCTION_HOUSE_SHOW") -- reads the prices again
    Settle()
    mock.fire("AUCTION_HOUSE_CLOSED")
    Settle()
end
local function NothingToBuy(where)
    for _, buy in ipairs(list.route.buys) do
        assert(buy.buy == 0, ("%s: buy %d %s"):format(where, buy.buy, ITEMS[buy.id][1]))
    end
    assert(not Has(list.hint.text, "buy ") and not Has(list.say.text, "Buy "), where .. ": " .. list.say.text .. " / " .. list.hint.text)
end
for _, fast in ipairs({ true, false }) do
    Owner({ fast = fast })
    mock.fire("AUCTION_HOUSE_SHOW")
    Train()
    Shop({})
    local was = Order()
    for _, prices in ipairs({
        { ["Mageweave Cloth"] = 260 }, { ["Mageweave Cloth"] = 300 }, { ["Mageweave Cloth"] = 9000, ["Runecloth"] = 5000 },
        { ["Mageweave Cloth"] = 240, ["Bolt of Mageweave"] = 100, ["Bolt of Runecloth"] = 100 },
    }) do
        PricesTo(prices)
        assert(Order() == was, Order() .. " / " .. was)
        NothingToBuy("cloth at " .. (prices["Mageweave Cloth"]))
        assert(Has(list.hint.text, "make "), list.hint.text)
    end
    -- And further along the route.
    HELD[idByName["Bolt of Mageweave"]] = HELD[idByName["Bolt of Mageweave"]] + 10
    HELD[idByName["Mageweave Cloth"]] = HELD[idByName["Mageweave Cloth"]] - 50
    PricesTo({ ["Mageweave Cloth"] = 300, ["Bolt of Mageweave"] = 1400 })
    NothingToBuy("some bolts made")
end
do
    -- The other way round: bolts were the cheaper buy, and stay it when cloth gets cheap.
    Owner({ fast = true })
    PricesTo({ ["Bolt of Mageweave"] = 1000 })
    mock.fire("AUCTION_HOUSE_SHOW")
    Train()
    Shop({})
    assert(HELD[idByName["Bolt of Mageweave"]] > 22 and not HELD[idByName["Mageweave Cloth"]])
    PricesTo({ ["Mageweave Cloth"] = 50 })
    NothingToBuy("bolts bought")
end
do
    Owner({ fast = true })
    Shop({})
    local row = Rows("replan")[1]
    assert(row and Has(row.name.text, "This stays the route you bought for"))
    row.scripts.OnClick(row, "LeftButton")
    Settle()
    assert(not Rows("replan")[1] and not list.route.kept)
end
-- Bought for, Save time never earns more than Save gold says it does.
do
    Owner({ fast = true })
    Shop({})
    for skill = 172, 224, 4 do
        SKILL = skill
        mock.fire("TRADE_SKILL_LIST_UPDATE")
        Settle()
        assert(list.route.cheapRoute.total <= list.route.fastRoute.total + 1, "Save gold costs more at " .. skill)
    end
end

-- 6. Every text fits ---------------------------------------------------------
-- Widths of the profession window: Blizzard's 673 (as on the owner's screen) and 782, and the mock's 668.
-- Letters as measured on the owner's screen, rounded up: 6 px small, 7 normal, 9 large.
local LETTER = { GameFontHighlightLarge = 9, GameFontHighlight = 7, GameFontHighlightSmall = 6 }
local function Look(where, page)
    local width = page - 22 -- the list: 6 from the window's left, 16 from its right
    local row = width - 40
    local say = width - 20 - 124 -- the bar, less its button's room
    local hint = say - (4 * 6 + 8) -- after "NEXT"
    local function Fits(text, room, letter, what)
        assert(#Plain(text) * letter <= room, ("%s, %s: %d px at %d for: %s"):format(where, what, room, page, Plain(text)))
    end
    -- The game's cut-off test, by those widths.
    list.say.IsTruncated = function(self) return #Plain(self.text) * LETTER[self.font] > say end
    list.hint.IsTruncated = function(self) return #Plain(self.text) * 6 > hint end
    list.sayWas = nil
    Settle()
    Fits(list.say.text, say, LETTER[list.say.font], "bar")
    Fits(list.hint.text, hint, 6, "bar's small line")
    local right = 10 - 6
    for _, choice in ipairs(list.choices) do
        Fits(choice.text.text, choice.width - 7 - 14 - 4 - 6, 6, "choice")
        right = right + 6 + choice.width
    end
    assert(right <= width - 12 - list.target.width - 8 - #"up to skill" * 6, "the choices run into the skill box at " .. page)
    Fits(list.total.text, width - 14 - 42, 6, "footer")
    for _, r in ipairs(Rows()) do
        Fits(r.name.text, row + r.nameRight - 22, 6, r.entry.kind .. " row")
        for c = 1, r.entry.cols and 3 or 0 do
            Fits(r.cols[c + 1].text, CP.ROUTE_COLUMNS[c + 1] - CP.ROUTE_COLUMNS[c] - 2, 6, Plain(r.name.text) .. ", column " .. c)
        end
    end
end
local function LookAll(where)
    Screen(where)
    for _, page in ipairs({ 668, 673, 782 }) do Look(where, page) end
end
for _, fast in ipairs({ true, false }) do
    Owner({ fast = fast })
    LookAll("Tailoring 172")
    Shop({})
    LookAll("Tailoring 172, bought for")
    for line, name in pairs(PROFESSIONS) do
        for _, skill in ipairs({ 1, 150 }) do
            Load({ line = line, skill = skill, max = skill < 75 and 75 or 150, target = 300, fast = fast })
            LookAll(name .. " " .. skill)
            mock.fire("AUCTION_HOUSE_SHOW")
            mock.wait(1)
            LookAll(name .. " at the auction house")
            Train(skill + 20) -- the rest needs a higher trainer
            LookAll(name .. " after a low trainer")
        end
    end
end

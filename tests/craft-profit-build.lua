-- Run from the addon root: python tools/run-tests.py
-- Craft Profit's list build (Modules/CraftProfit.lua) is spread over frames and
-- skipped when nothing changed. This loads the current module into a fake
-- Forever client with a big profession, and checks:
-- * the profit list (every sort, Show all on and off) and the Level route show
--   the same rows, texts, colours and order as v1.47.1 drew in this client
--   (recorded in tests/fixtures/craft-profit-build-v1.47.1.lua), also when the
--   build runs over many frames; the route's words have changed since, its numbers not
--   (see Plain);
-- * a refresh with nothing changed reads no prices and touches no row;
-- * one change (a craft: several TRADE_SKILL_LIST_UPDATEs and a bag update,
--   plus items other add-ons load) gives one build.
-- Refreshes, builds and index passes are counted with mock.measure.
local mock = dofile("tests/mock.lua")

local NEW = assert(io.open("Modules/CraftProfit.lua")):read("*a")

-- A seeded generator, so every load sees the profession v1.47.1 was recorded with.
local seed
local function Random(n)
    seed = (seed * 1103515245 + 12345) % 2147483648
    return seed % n + 1
end

-- Loads `source` into a fresh fake client. Returns the tab's list and a table of probes.
local book -- Load's profession window
local function Load(source, budget)
    mock.reset()
    seed = 42
    local probe = { prices = 0, texts = 0, indexed = {} }
    local NAMES, AH, VENDOR, HELD = {}, {}, {}, {}
    for id = 1000, 1039 do
        NAMES[id] = "Mat " .. id
        if Random(6) > 1 then AH[id] = Random(500) * 10 end -- a few have no price
        if Random(8) == 1 then VENDOR[id] = Random(100) end
        if Random(3) == 1 then HELD[id] = Random(40) end
    end
    local RECIPES, TIPS = {}, {}
    for id = 1, 120 do
        local reagents = {}
        for _ = 1, Random(3) do reagents[#reagents + 1] = { itemID = 999 + Random(40), count = Random(4) } end
        local output = id <= 8 and 999 + id or 2000 + id -- the first eight make materials
        NAMES[output] = NAMES[output] or ("Item " .. id)
        if Random(4) > 1 then AH[output] = Random(3000) * 10 end
        local learned = id % 5 ~= 0
        RECIPES[id] = { name = "Recipe " .. id, learned = learned, maxTrivialLevel = 150 + Random(150),
            relativeDifficulty = learned and Random(4) - 1 or nil, numSkillUps = Random(3) == 1 and 2 or 1,
            output = output, reagents = reagents, icon = 100 + id }
        if not learned then
            NAMES[5000 + id] = "Plans: Recipe " .. id
            AH[5000 + id] = Random(200) * 100
            TIPS[5000 + id] = "Requires Blacksmithing (" .. (180 + Random(60)) .. ")"
        end
    end
    NAMES[2011] = nil -- one product hasn't loaded
    NAMES[5005] = nil -- nor one recipe item, so the route can't find it by name
    probe.NAMES = NAMES

    Enum = {}
    book = mock.professionsBook()
    SecondsToTime = function(s) return s .. " sec" end
    GameTooltip_Hide = function() end
    GameTooltip = mock.Frame("GameTooltip")
    time = function() return 1800000000 end
    local ms = 0
    debugprofilestop = function() ms = ms + 0.05 return ms end -- each call a little later
    mock.templates.WowStyle1DropdownTemplate = function(f)
        f.SetupMenu = function() end
        f.GenerateMenu = function() mock.count("build") end -- once per build
    end
    C_Item = {
        GetItemInfo = function(id)
            if not NAMES[id] then return nil end
            return NAMES[id], nil, nil, nil, nil, nil, nil, nil, nil, nil, (id % 7) * 3, nil, nil, id % 11 == 0 and 1 or 0
        end,
        GetItemInfoInstant = function(id) return id, nil, nil, nil, 134400 end,
        GetItemCount = function(id) return HELD[id] or 0 end,
    }
    C_TooltipInfo = { GetItemByID = function(id) return TIPS[id] and { lines = { { leftText = TIPS[id] } } } end }
    C_TradeSkillUI = {
        GetBaseProfessionInfo = function() return { professionName = "Blacksmithing", skillLevel = 200, maxSkillLevel = 300 } end,
        GetChildProfessionInfo = function() end,
        GetAllRecipeIDs = function()
            local ids = {}
            for id = 1, #RECIPES do ids[id] = id end
            return ids
        end,
        GetRecipeInfo = function(id) return RECIPES[id] end,
        GetRecipeSchematic = function(id)
            local r = RECIPES[id]
            local slots = {}
            for i, reagent in ipairs(r.reagents) do
                slots[i] = { reagents = { { itemID = reagent.itemID } }, quantityRequired = reagent.count }
            end
            return { outputItemID = r.output, reagentSlotSchematics = slots, quantityMin = 1, quantityMax = id % 3 + 1 }
        end,
    }
    local db = { global = { craftProfit = { enabled = true } }, char = { craftProfit = { professions = {} } },
        factionrealm = { craftProfitPrices = { [2010] = { [-3] = 50, [-2] = 60 } } } }
    ScarletUI = {
        Timed = mock.Timed,
        db = db,
        GetWoWVersion = function() return "FOREVER" end,
        HasPriceSource = function() return true end,
        CanMakeShoppingList = function() return false end,
        BuyPrice = function(_, id)
            probe.prices = probe.prices + 1
            return VENDOR[id] or AH[id]
        end,
        VendorPrice = function(_, id) return VENDOR[id] end,
        AuctionPrice = function(_, id)
            probe.prices = probe.prices + 1
            return AH[id], AH[id] and id % 3, AH[id] and id % 2 == 0 and id * 100 or nil
        end,
        PriceItemID = function(_, name) for id, n in pairs(NAMES) do if n == name then return id end end end,
        -- A pass that is still running: it ends when the test calls its onDone.
        IndexPriceItemNames = function(_, onDone)
            mock.count("index pass")
            probe.indexed[#probe.indexed + 1] = onDone
            return false
        end,
    }
    mock.helpers()
    assert(loadstring(source, "CraftProfit.lua"))()
    if budget then ScarletUI.CraftProfit.BUDGET = budget end
    ScarletUI.CraftProfit.CRAFT_COST = 0 -- v1.47.1 gave a craft's time no cost
    ScarletUI.CraftProfit.ENOUGH = 0 -- and bought no spare materials
    ScarletUI:SetupCraftProfit()
    book.Open()
    mock.fire("TRADE_SKILL_SHOW")
    book.Open()
    mock.wait(1)
    local list = book.List()
    probe.db = db
    return list, probe
end

-- Clicks the tab that isn't selected: Level route or Profits.
local function OtherTab(list, probe)
    local tab = list.tabs[probe.db.global.craftProfit.route and 2 or 1]
    tab.scripts.OnClick(tab)
end

-- The route's sums as the fixture's footer had them (the page now shows them in the choices,
-- the footer and its tooltip).
local function Totals(route)
    if not route then return " / " end
    local Money = ScarletUI.CraftProfit.Money
    return ("|cffffd100Cheap|r %s, %d crafts   |cff999999Fast|r %s, %d crafts   |cff999999Spend now|r %s"
        .. " / |cff999999Materials|r %s   |cff999999Recipes|r %s   |cff999999Sold to vendor|r %s"):format(
        Money(route.cheapRoute.total), route.cheapRoute.skillCrafts, Money(route.fastRoute.total), route.fastRoute.skillCrafts,
        Money(route.spend + route.recipesCost), Money(route.materials), Money(route.recipesCost), Money(-route.sales))
end

-- The route's rows in v1.47.1's words: "earns 1s" was "-1s", "about 18" and "18" were "~18".
local NOTES = {
    ["The skill where 26 recipes turn grey is a rough guess"] = "Grey levels of 26 recipes are rough guesses",
    ["See your trainer, with Unavailable ticked, to add its recipes"] = "Open your trainer with Unavailable ticked for its recipes",
    ["Some craft counts are rough guesses"] = "Craft counts (~) are estimates",
}
local function Plain(text, column)
    text = tostring(text)
    if column == 3 and text:find("^%a*%s?%d+$") and not text:find("^buy") then return "~" .. text:gsub("^about ", "") end
    if text == "enough" then return "" end
    return (text:gsub("^earns ", "-"):gsub("^costs nothing$", "0|cffeda55fc|r"):gsub("^costs ", ""))
end
-- Units that say zero, which the route now leaves out.
local function NoZeros(line) return (line:gsub(" 0|cff%x+[sc]|r", "")) end

-- Every shown row's texts and colours, in order, and the route's totals.
local function Snapshot(list)
    local out = {}
    local function Color(c) return c and table.concat(c, ",") or "-" end
    for _, row in ipairs(list.rows) do
        -- v1.47.1 ended a route that stops short without a word; that row is checked below.
        if row.shown and not row.name.text:find("^Stops at") then
            local line = { tostring(row.icon.file), NOTES[row.name.text] or row.name.text, Color(row.name.textColor) }
            for c = 1, 4 do
                line[#line + 1] = (list.route and Plain(row.cols[c].text, c) or tostring(row.cols[c].text)) .. "|" .. Color(row.cols[c].textColor)
            end
            out[#out + 1] = table.concat(line, " / ")
        end
    end
    out[#out + 1] = Totals(list.route)
    out[#out + 1] = table.concat({ list.headers[1].text, list.headers[2].text, (list.headers[5].text:gsub("Gold", "Cost")) }, ",")
    return out
end

-- The views compared: each sort both ways with Show all on, one with it off, then the route.
local VIEWS = {}
for _, key in ipairs({ "profit", "name", "cost", "value", "ret" }) do
    VIEWS[#VIEWS + 1] = { sortKey = key, sortAscending = false, showAll = true }
    VIEWS[#VIEWS + 1] = { sortKey = key, sortAscending = true, showAll = true }
end
VIEWS[#VIEWS + 1] = { sortKey = "profit", showAll = false }
VIEWS[#VIEWS + 1] = { route = true, target = 260 }
VIEWS[#VIEWS + 1] = { route = true, target = 300 }

-- Shows each view (switching mode there and back redraws) and returns the snapshots.
local function Views(list, probe)
    local shots = {}
    for _, view in ipairs(VIEWS) do
        local settings = probe.db.global.craftProfit
        settings.sortKey, settings.sortAscending, settings.showAll = view.sortKey, view.sortAscending, view.showAll
        settings.route = not view.route or nil
        probe.db.char.craftProfit.targets = { Blacksmithing = view.target }
        OtherTab(list, probe)
        mock.wait(1) -- a build spread over frames finishes
        shots[#shots + 1] = Snapshot(list)
    end
    return shots
end

-- A build frame at a 1 ms budget: the budget, one recipe's overshoot, and the 0.05 ms reads.
local BUILD_FRAME_MS = 1.5

local function Same(a, b, label)
    for i = 1, math.max(#a, #b) do
        assert(NoZeros(tostring(a[i])) == NoZeros(tostring(b[i])), ("%s, line %d:\n  v1.47.1: %s\n  now:     %s"):format(label, i, tostring(a[i]), tostring(b[i])))
    end
end

local before = dofile("tests/fixtures/craft-profit-build-v1.47.1.lua")
assert(#before == #VIEWS and #before[1] > 90 and #before[#before] > 10, "the profession is big and the route has rows")

-- Built in one go (the default budget is never reached here: each call is 0.05 ms).
local list, probe = Load(NEW, 1000)
local now = Views(list, probe)
for i = 1, #VIEWS do Same(before[i], now[i], "view " .. i) end

-- Spread over frames: 1 ms a frame is about 20 recipes, so a build takes several.
list, probe = Load(NEW, 1)
local cost = mock.measure(function() now = Views(list, probe) end)
assert(cost.fired["Craft Profit list"] > 5 * #VIEWS, cost.fired["Craft Profit list"])
assert(cost.longest < BUILD_FRAME_MS, ("a build frame took %.2f ms"):format(cost.longest))
for i = 1, #VIEWS do Same(before[i], now[i], "view " .. i .. " over frames") end

-- Nothing changed: reopening and refreshing read no prices and draw nothing.
for _, routeMode in ipairs({ false, true }) do
    probe.db.global.craftProfit.route = routeMode or nil
    OtherTab(list, probe); OtherTab(list, probe)
    mock.wait(1)
    local shot = Snapshot(list)
    probe.prices, probe.texts = 0, 0
    for _, row in ipairs(list.rows) do
        row.name.SetText = function(self, text) probe.texts = probe.texts + 1; self.text = text end
    end
    local frameCount = #mock.frames
    cost = mock.measure(function()
        book.Close()
        book.Open()
        mock.fire("GET_ITEM_INFO_RECEIVED", 1000, true) -- loaded by someone else
        mock.fire("GET_ITEM_INFO_RECEIVED", 99999, false)
        mock.fire("TRADE_SKILL_LIST_UPDATE") -- a rescan that finds the same recipes
        mock.wait(1)
    end)
    Same(shot, Snapshot(list), "after a rescan")
    assert(cost.fired.build == 0 and probe.prices == 0 and probe.texts == 0 and #mock.frames == frameCount,
        ("nothing changed, yet %d builds, %d price reads, %d texts"):format(cost.fired.build, probe.prices, probe.texts))
end

-- A rescan that reads nothing new starts no price-name index pass.
cost = mock.measure(function()
    mock.fire("TRADE_SKILL_LIST_UPDATE")
    mock.wait(1)
end)
assert(cost.fired["index pass"] == 0, "an unchanged rescan indexed names again")

-- One craft (a skill-up): three list updates and a bag update in a burst give one refresh and one build.
local Base = C_TradeSkillUI.GetBaseProfessionInfo
C_TradeSkillUI.GetBaseProfessionInfo = function()
    local info = Base()
    info.skillLevel = 201
    return info
end
cost = mock.measure(function()
    mock.fire("TRADE_SKILL_LIST_UPDATE")
    mock.fire("BAG_UPDATE_DELAYED")
    mock.fire("TRADE_SKILL_LIST_UPDATE")
    mock.fire("GET_ITEM_INFO_RECEIVED", 1002, true)
    mock.fire("TRADE_SKILL_LIST_UPDATE")
    mock.wait(1)
end)
assert(cost.fired["Craft Profit refresh"] == 1 and cost.fired.build == 1,
    ("%d refreshes, %d builds"):format(cost.fired["Craft Profit refresh"], cost.fired.build))

-- The skill-up was a real change: the route indexes names again, and the pass is
-- still running when the build ends. A pass that names nothing the route looked
-- for redraws nothing; one that names Plans: Recipe 5 redraws once.
assert(cost.fired["index pass"] == 1, cost.fired["index pass"])
local function Builds(fn) return mock.measure(fn).fired.build end
assert(Builds(function() probe.indexed[#probe.indexed](); mock.wait(1) end) == 0,
    "a pass that found nothing new rebuilt")
probe.NAMES[5005] = "Plans: Recipe 5"
local builds = Builds(function() probe.indexed[#probe.indexed](); mock.wait(1) end)
assert(builds == 1, builds)

-- At the auction house, opening the list reads prices again (the sources scan there
-- without an event); closing it does too. Elsewhere reopening reads nothing.
local function Reopen() book.Close(); book.Open() end
assert(Builds(Reopen) == 0)
mock.fire("AUCTION_HOUSE_SHOW")
builds = Builds(function() Reopen(); mock.wait(1) end)
assert(builds == 1, builds)
builds = Builds(function() mock.fire("AUCTION_HOUSE_CLOSED"); mock.wait(1) end)
assert(builds == 1, builds)
assert(Builds(Reopen) == 0)

-- An item the list waits for (Recipe 11's product hadn't loaded) rebuilds once when it arrives;
-- an item the server doesn't know isn't asked for again, so it can't loop.
builds = Builds(function() mock.fire("GET_ITEM_INFO_RECEIVED", 2011, false); mock.wait(1) end)
assert(builds == 1, builds)
assert(Builds(function() mock.fire("GET_ITEM_INFO_RECEIVED", 2011, false); mock.wait(1) end) == 0,
    "an unknown item rebuilt again")
assert(#mock.errors == 0)

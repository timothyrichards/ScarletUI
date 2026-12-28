-- Run from the addon root: python tools/run-tests.py
-- The Level route stays still while the player crafts (Modules/CraftProfit.lua).
-- Each craft's events are replayed the way the client sends them: the bags, the
-- skill, the recipe list (several times), the money and an item's name arrive
-- apart from each other, in either order. The page is read after every event and
-- after every timer, that is at the end of every frame, with a build that takes
-- many frames, and may only ever show two things: what it showed before the craft
-- and what it shows after it. So no row moves, empties or changes twice, the
-- scroll stays, and one craft gives one build. A finished step drops off in that
-- one change, and so does a route that has to change, with its note; materials that
-- came some other way give no such note. Crafts that come faster than a build takes
-- don't hold the page up: it follows them, a build at a time.
local mock = dofile("tests/mock.lua")

local SKILL, HELD, NAMES -- what the player has now, as the client would answer
local PRICE = {}
local book, list, builds, Snap
local FRAME = 0 -- seconds a frame takes: 0 lets a whole build run between two events

local function Load(held, recipes)
    mock.reset()
    FRAME = 0
    SKILL, HELD, NAMES, PRICE, builds = 200, held or { [1001] = 12 }, {}, {}, 0
    Snap = function() end
    -- Recipes 1 to 6 are the route: each a little dearer than the last and grey 15
    -- later. The others (60, or as many as recipes says) cost far more: they only make the build long.
    local RECIPES = {}
    for id = 1, recipes or 66 do
        local item = 1000 + id
        RECIPES[id] = { name = "Sword " .. id, learned = true, numSkillUps = 1, icon = id, item = item,
            relativeDifficulty = 0, maxTrivialLevel = id <= 6 and 200 + id * 15 or 300 }
        PRICE[item], NAMES[item], NAMES[2000 + id] = id <= 6 and id * 100 or 90000 + id, "Bar " .. id, "Sword " .. id
    end
    Enum = {}
    book = mock.professionsBook()
    SecondsToTime = function(s) return s .. " sec" end
    GameTooltip_Hide = function() end
    GameTooltip = mock.Frame("GameTooltip")
    time = function() return 1800000000 end
    local ms = 0
    debugprofilestop = function() ms = ms + 0.05 return ms end -- each look at the clock is a little later
    mock.templates.WowStyle1DropdownTemplate = function(f)
        f.SetupMenu = function() end
        f.GenerateMenu = function() builds = builds + 1 end -- once per build
    end
    -- Every frame ends in a reading of the page.
    local After = C_Timer.After
    C_Timer.After = function(delay, fn) After(math.max(delay, FRAME), function() fn() Snap() end) end
    C_Item = {
        GetItemInfo = function(id)
            if type(id) ~= "number" or not NAMES[id] then return nil end
            return NAMES[id], nil, nil, nil, nil, nil, nil, nil, nil, nil, 0, nil, nil, 0
        end,
        GetItemInfoInstant = function(id) return id, nil, nil, nil, 134400 end,
        GetItemCount = function(id) return HELD[id] or 0 end,
    }
    C_TradeSkillUI = {
        GetBaseProfessionInfo = function() return { professionName = "Blacksmithing", skillLevel = SKILL, maxSkillLevel = 300 } end,
        GetChildProfessionInfo = function() end,
        GetAllRecipeIDs = function()
            local ids = {}
            for id = 1, #RECIPES do ids[id] = id end
            return ids
        end,
        GetRecipeInfo = function(id)
            local r = RECIPES[id]
            r.relativeDifficulty = SKILL >= r.maxTrivialLevel and 3 or 0
            return r
        end,
        GetRecipeSchematic = function(id)
            return { outputItemID = 2000 + id, quantityMin = 1, quantityMax = 1,
                reagentSlotSchematics = { { reagents = { { itemID = RECIPES[id].item } }, quantityRequired = 1 } } }
        end,
        GetCraftableCount = function(id) return HELD[RECIPES[id].item] or 0 end,
        CraftRecipe = function() end,
        OpenRecipe = function() end,
    }
    ScarletUI = {
        Timed = mock.Timed,
        db = { global = { craftProfit = { enabled = true, route = true } }, factionrealm = {},
            char = { craftProfit = { professions = {}, targets = { Blacksmithing = 280 } } } },
        GetWoWVersion = function() return "FOREVER" end,
        HasPriceSource = function() return true end,
        CanMakeShoppingList = function() return false end,
        BuyPrice = function(_, id) return PRICE[id] end,
        VendorPrice = function() end,
        AuctionPrice = function(_, id) return PRICE[id], PRICE[id] and 0 end,
        PriceItemID = function() end,
        IndexPriceItemNames = function() return true end,
    }
    mock.helpers()
    dofile("Modules/CraftProfit.lua")
    ScarletUI.CraftProfit.BUDGET = 1
    ScarletUI.CraftProfit.CRAFT_COST = 0 -- by the prices alone each sword lasts until it is grey
    ScarletUI:SetupCraftProfit()
    book.Open()
    mock.fire("TRADE_SKILL_SHOW")
    book.Open()
    mock.wait(5)
    list = book.List()
end

-- What the player sees: each shown row's place, icon, texts and colours, the
-- Next step bar, the choices, the totals and the scroll. Rows outside a scrolled view don't count.
local function Page()
    local out = {}
    local top, height = list.scroll:GetVerticalScroll() or 0, list.scroll:GetHeight() or 0
    for i, row in ipairs(list.rows) do
        local y = -row.points[1][3]
        if row.shown and (height == 0 or y + row.height > top and y < top + height) then
            local line = { y, tostring(row.icon.file), row.name.text, tostring(row.next.shown) }
            for c = 1, 4 do line[#line + 1] = tostring(row.cols[c].text) end
            for _, fs in ipairs({ row.name, row.cols[2], row.cols[3], row.cols[4] }) do
                line[#line + 1] = table.concat(fs.textColor or {}, ",")
            end
            out[#out + 1] = table.concat(line, " / ")
        end
    end
    out[#out + 1] = table.concat({ tostring(list.say.text), tostring(list.hint.text), tostring(list.next.text),
        tostring(list.next.enabled) }, " / ")
    out[#out + 1] = tostring(list.total.text) .. list.choices[1].text.text .. list.choices[2].text.text
    out[#out + 1] = "scroll " .. top
    return out
end

-- Runs fn, reading the page at the end of every frame. Returns each different page seen, in order.
local function Watch(fn)
    local pages = { table.concat(Page(), "\n") }
    Snap = function()
        local page = table.concat(Page(), "\n")
        if page ~= pages[#pages] then pages[#pages + 1] = page end
    end
    fn()
    Snap = function() end
    return pages
end
local function Fire(...)
    mock.fire(...)
    Snap()
end

-- One craft of recipe 1's or another item, as the client tells of it. `order` puts the bags or the skill first.
local function Craft(item, up, order)
    Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-1", item - 1000)
    local function Bags()
        HELD[item], HELD[item + 1000] = HELD[item] - 1, (HELD[item + 1000] or 0) + 1
        Fire("BAG_UPDATE_DELAYED")
        Fire("TRADE_SKILL_LIST_UPDATE")
    end
    local function Skill()
        SKILL = SKILL + (up and 1 or 0)
        Fire("SKILL_LINES_CHANGED")
        Fire("TRADE_SKILL_LIST_UPDATE")
    end
    if order == "skill first" then Skill() mock.wait(0.1) Bags() else Bags() mock.wait(0.1) Skill() end
    mock.wait(0.15)
    Fire("PLAYER_MONEY")
    Fire("GET_ITEM_INFO_RECEIVED", item + 1000, true)
    mock.wait(0.1) -- past 0.3 seconds since the first event
    Fire("TRADE_SKILL_LIST_UPDATE")
end

local failures, shown = {}, nil -- shown: the first failure's pages
local function Check(ok, what, detail)
    if ok then return end
    failures[#failures + 1] = what
    shown = shown or detail and what .. ":\n" .. detail
end
-- One craft shows one change (or none if it changes nothing), from one build at most.
local function Still(what, fn)
    local before = builds
    local pages = Watch(fn)
    Check(#pages <= 2, ("%s: the page changed %d times"):format(what, #pages - 1),
        #pages > 2 and table.concat(pages, "\n--- then\n") or nil)
    Check(builds - before <= 1, ("%s: %d builds"):format(what, builds - before))
    Check(#mock.errors == 0, what .. ": error", table.concat(mock.errors, "\n"))
    return pages
end
local function Names(page)
    local names = {}
    for line in page:gmatch("[^\n]+") do names[#names + 1] = line:match("^%d+ / %d+ / (Sword %d+) /") end
    return names
end
local NOTE = "Route changed to fit your skill and materials now"

-- One craft, with and without a skill-up, whichever comes first.
for _, order in ipairs({ "bags first", "skill first" }) do
    for _, up in ipairs({ true, false }) do
        Load()
        local what = ("a craft %s a skill-up, %s"):format(up and "with" or "without", order)
        local pages = Still(what, function() Craft(1001, up, order) mock.wait(5) end)
        Check(#pages == 2, what .. ": the page never updated")
        local was, now = Names(pages[1]), Names(pages[#pages])
        assert(#was == 6, #was .. " steps on screen")
        Check(table.concat(was, ",") == table.concat(now, ","), what .. ": the steps' rows changed places")
        Check(pages[#pages]:find(up and "201-212" or "200-212", 1, true) and pages[#pages]:find("Craft 11 of about 1", 1, true),
            what .. ": the first step and the bar are up to date")
        Check(not pages[#pages]:find(NOTE, 1, true), what .. ": no note, the route stands")
    end
end

-- "Craft 10x": every craft changes the page once, and nothing moves between them.
do
    Load()
    local before = builds
    local pages = Watch(function()
        for _ = 1, 10 do
            Craft(1001, true, "bags first")
            mock.wait(1.2)
        end
        mock.wait(5)
    end)
    Check(#pages == 11, ("ten crafts: the page changed %d times"):format(#pages - 1))
    Check(builds - before == 10, ("ten crafts: %d builds"):format(builds - before))
    for i, page in ipairs(pages) do
        Check(table.concat(Names(page), ",") == "Sword 1,Sword 2,Sword 3,Sword 4,Sword 5,Sword 6",
            "ten crafts, change " .. i - 1 .. ": the steps' rows changed places", page)
    end
end

-- Scrolled down, the scroll and the rows in view stay too.
do
    Load()
    local scroll = 40
    list.scroll.GetHeight, list.scroll.GetVerticalScroll = function() return 100 end, function() return scroll end
    list.scroll.SetVerticalScroll = function(_, to) scroll = to end
    Still("a craft with the list scrolled", function() Craft(1001, true, "bags first") mock.wait(5) end)
    Check(scroll == 40, "a craft with the list scrolled: the scroll moved to " .. scroll)
end

-- The craft that finishes a step: its row goes, in the same single change.
do
    Load()
    SKILL = 214
    mock.fire("SKILL_LINES_CHANGED") mock.fire("TRADE_SKILL_LIST_UPDATE")
    mock.wait(5)
    local pages = Still("a finished step", function() Craft(1001, true, "bags first") mock.wait(5) end)
    Check(table.concat(Names(pages[1]), ",") == "Sword 1,Sword 2,Sword 3,Sword 4,Sword 5,Sword 6", "a finished step: before", pages[1])
    Check(table.concat(Names(pages[#pages]), ",") == "Sword 2,Sword 3,Sword 4,Sword 5,Sword 6", "a finished step: after", pages[#pages])
    Check(not pages[#pages]:find(NOTE, 1, true), "a finished step: no note, the route stands")
end

-- An unlucky craft uses up the last bar that made a dear recipe worth it: the route changes once and says so.
do
    Load({ [1007] = 1 }) -- free while held, 90007 to buy
    local pages = Still("a changed route", function() Craft(1007, false, "bags first") mock.wait(5) end)
    Check(Names(pages[1])[1] == "Sword 7" and not pages[1]:find(NOTE, 1, true), "a changed route: before", pages[1])
    Check(Names(pages[#pages])[1] == "Sword 1" and pages[#pages]:find(NOTE, 1, true), "a changed route: after, with its note", pages[#pages])
end

-- Materials that come with the profession window closed, or open but from no craft, change
-- the route without that note: nothing was crafted.
for _, closed in ipairs({ true, false }) do
    Load({ [1007] = 1 })
    if closed then
        Craft(1007, false, "bags first") -- the last craft before it closes, its events still coming in
        HELD[1007] = 1
        book.Close()
        mock.fire("TRADE_SKILL_CLOSE")
        mock.wait(2)
    end
    HELD[1008] = 5
    mock.fire("BAG_UPDATE_DELAYED")
    mock.wait(2)
    if closed then
        book.Open()
        mock.fire("TRADE_SKILL_SHOW")
        book.Open()
        mock.wait(5)
    end
    local what = "looted materials, the window " .. (closed and "closed" or "open")
    local page = table.concat(Page(), "\n")
    Check(table.concat(Names(page), ","):find("Sword 8", 1, true), what .. ": the route uses them", page)
    Check(not page:find(NOTE, 1, true), what .. ": no note, nothing was crafted", page)
    -- A craft from there on still gets it.
    HELD[1007], HELD[1008] = 1, 0
    Craft(1007, false, "bags first")
    mock.wait(5)
    Check(table.concat(Page(), "\n"):find(NOTE, 1, true), what .. ": then a craft changes the route, with its note")
end

-- A build that takes longer than the time between crafts: the page follows the run all
-- the same, one finished build after another, and ends up where a fresh one would.
for _, run in ipairs({ { 150, 4, true }, { 150, 4, false }, { 400, 2, true } }) do
    local recipes, least, up = unpack(run)
    local GAP, CRAFTS = 1.5, 8
    Load({ [1001] = 12 }, recipes)
    FRAME = 1 / 60
    local what = ("a build slower than crafting, %d recipes, %s skill-ups"):format(recipes, up and "with" or "without")
    local clock = GetTime()
    HELD[1002] = 1
    mock.fire("BAG_UPDATE_DELAYED")
    local pages = Watch(function() mock.wait(0.35) while list.job do mock.wait(FRAME) end end)
    clock = GetTime() - clock
    Check(clock > GAP + 0.35, ("%s: this build takes only %.1f s"):format(what, clock))
    local before, during = builds, nil
    pages = Watch(function()
        for _ = 1, CRAFTS do
            Craft(1001, up, "bags first")
            mock.wait(GAP - 0.35)
        end
        during = builds
        Snap()
    end)
    Check(#pages - 1 >= least, ("%s: %d updates in %d crafts"):format(what, #pages - 1, CRAFTS))
    Check(during - before <= CRAFTS, ("%s: %d builds for %d crafts"):format(what, during - before, CRAFTS))
    local last = -1
    for i, page in ipairs(pages) do
        local at = tonumber(page:match("^0 / 1 / Sword 1 / true /  / (%d+)%-"))
        Check(at and at >= last, what .. ": update " .. i - 1 .. " goes back, or its first row is another", page)
        last = at or last
    end
    mock.wait(20)
    Check(not list.job, what .. ": it settles")
    local settled = table.concat(Page(), "\n")
    Check(settled:find("Craft 4 of about ", 1, true) and settled:find(up and "208-" or "200-", 1, true),
        what .. ": it ends on what the player has", settled)
    -- What the player picks doesn't wait for a build under way.
    HELD[1001] = 3
    mock.fire("BAG_UPDATE_DELAYED")
    while not list.job do mock.wait(FRAME) end
    local job, seen = list.job, builds
    list.choices[2].scripts.OnClick(list.choices[2])
    Check(list.job and list.job ~= job and builds == seen + 1, what .. ": picking Fast starts over at once")
    pages = Watch(function() mock.wait(20) end)
    Check(#pages == 2 and #mock.errors == 0, ("%s: picking Fast changed the page %d times"):format(what, #pages - 1))
end

-- A build under way when more events come: the old page stays until the newest is complete.
do
    Load()
    local pages = Still("events during a build", function()
        Craft(1001, true, "bags first")
        PRICE[1002] = 210
        for _ = 1, 30 do mock.wait(0.02) end
    end)
    Check(#pages[1] > 0, "events during a build")
end

assert(#failures == 0, #failures .. " failed:\n" .. table.concat(failures, "\n") .. "\n\n" .. (shown or ""))
print("PASS: through every event and frame of a craft the route shows what it did before it, then what it does after it")

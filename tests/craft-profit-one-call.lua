-- Run from the addon root: python tools/run-tests.py
-- Craft Profit's scan and list builds (Modules/CraftProfit.lua) never put two client
-- calls in one slice. Every call here takes longer than a slice's budget, so each
-- has to be the only one of its slice, or a loop or a step runs on without a Pause.
-- Covered: the scan, the route and its Next step bar (materials to craft first, the
-- trainer's services, the auction house's commodity and item listings), the profit
-- list, the profession lists and items not loaded yet. The route, the bar and the
-- profit list must also read the same as when every call is free.
-- One group counts as no call: the window check (WINDOW), which reads what the open
-- window is in the same frame as the recipe after it, or that could be another window's.
local mock = dofile("tests/mock.lua")

local WINDOW = { GetBaseProfessionInfo = true, GetChildProfessionInfo = true, IsTradeSkillLinked = true,
    IsTradeSkillGuild = true, IsNPCCrafting = true }
local BARS, SWORD, LEARNT = 6, 100, 200 -- recipes 1 to 6 make the sword's materials; 200 is the trainer's

local ms, cost = 0, 0 -- the clock, and what one call takes
local slice -- the calls the slice under way has made, or nil
local crowded, slices, calls = {}, 0, {} -- slices with two calls ("A then B"), and how often each call was made in one

local function Watched(space, prefix, names)
    for _, name in ipairs(names) do
        local real = space[name]
        assert(real, "no fake for " .. prefix .. name)
        space[name] = function(...)
            if slice and not WINDOW[name] then
                calls[name] = (calls[name] or 0) + 1
                slice[#slice + 1] = name
                if #slice == 2 then
                    local where = debug.traceback("", 2):match("CraftProfit%.lua:%d+") or "?"
                    crowded[#crowded + 1] = ("%s then %s (%s)"):format(slice[1], name, where)
                end
                ms = ms + cost
            end
            return real(...)
        end
    end
end
local function Names(space)
    local names = {}
    for name, fn in pairs(space) do if type(fn) == "function" then names[#names + 1] = name end end
    return names
end

-- Loads Craft Profit with calls that take `each` ms and returns what the page showed at each stop.
local function Play(each)
    mock.reset()
    ms, cost, slice, crowded, slices, calls = 0, each, nil, {}, 0, {}
    local held, searched = {}, nil
    Enum = {}
    local book = mock.professionsBook()
    SecondsToTime = function(s) return s .. " sec" end
    GameTooltip_Hide = function() end
    GameTooltip = mock.Frame("GameTooltip")
    time = function() return 1800000000 end
    debugprofilestop = function() return ms end
    mock.templates.WowStyle1DropdownTemplate = function(f)
        f.SetupMenu, f.GenerateMenu = function() end, function() end
    end
    GetProfessions = function() return 1, 2 end
    GetProfessionInfo = function(i)
        if i == 1 then return "Blacksmithing", nil, 200, 300, nil, nil, 164 end
        return "Mining", nil, 150, 300, nil, nil, 186
    end
    GetNumSkillLines = function() return 4 end
    GetSkillLineInfo = function(i)
        return ({ "Professions", "Blacksmithing", "Mining", "Swords" })[i], i == 1, i == 1, 200, 0, 0, 300
    end
    C_Spell = { GetSpellName = function(id) return id == 2018 and "Blacksmithing" or id == 2575 and "Mining" or "Spell " .. id end }
    IsPlayerSpell = function() return false end
    -- Item 1000 + n is made by recipe n from ore 2000 + n; only the ore is sold.
    C_Item = {
        GetItemInfo = function(id)
            if type(id) ~= "number" or id == 2001 then return nil end -- 2001: never loads
            return "Item " .. id, nil, nil, nil, nil, nil, nil, nil, nil, nil, 1, nil, nil, 0
        end,
        GetItemInfoInstant = function(id) return id, nil, nil, nil, 134400 end,
        GetItemCount = function(id) return held[id] or 0 end,
        RequestLoadItemDataByID = function() end,
    }
    C_TooltipInfo = { GetItemByID = function() return { lines = { { leftText = "Requires Blacksmithing (205)" } } } end }
    local function Recipe(id)
        return { name = "Recipe " .. id, learned = id ~= LEARNT, numSkillUps = 1, icon = id,
            relativeDifficulty = id <= BARS and 3 or id ~= LEARNT and 0 or nil, maxTrivialLevel = id <= BARS and 100 or 300 }
    end
    C_TradeSkillUI = {
        GetBaseProfessionInfo = function() return { professionName = "Blacksmithing", skillLevel = 200, maxSkillLevel = 300 } end,
        GetChildProfessionInfo = function() end,
        IsTradeSkillLinked = function() return false end,
        IsTradeSkillGuild = function() return false end,
        IsNPCCrafting = function() return false end,
        GetAllRecipeIDs = function()
            local ids = { SWORD, LEARNT }
            for id = 1, BARS do ids[#ids + 1] = id end
            return ids
        end,
        GetRecipeInfo = Recipe,
        GetRecipeSchematic = function(id)
            local slots = {}
            for n = id <= BARS and id or 1, id <= BARS and id or id == SWORD and BARS or 1 do
                slots[#slots + 1] = { reagents = { { itemID = (id <= BARS and 2000 or 1000) + n } }, quantityRequired = 1 }
            end
            return { outputItemID = 1000 + id, reagentSlotSchematics = slots, quantityMin = 1, quantityMax = 1 }
        end,
        GetRecipeSourceText = function() return "|cFFFFD200Trainer|r" end,
        GetCraftableCount = function() return 0 end,
        CraftRecipe = function() end,
        OpenRecipe = function() end,
    }
    Auctionator = { API = { v1 = {
        GetAuctionPriceByItemID = function(_, id) return id > 2000 and 100 or id == 1000 + SWORD and 5000 or nil end,
        GetAuctionAgeByItemID = function() return 0 end,
        GetVendorPriceByItemID = function() end,
    } } }
    -- The trainer teaches one recipe the player can't pay for, and the auction house
    -- lists the ore as a commodity or an item, each dearer than the route's price.
    IsTradeskillTrainer = function() return true end
    GetNumTrainerServices = function() return 3 end
    GetTrainerServiceInfo = function(i)
        return ({ "Recipe " .. LEARNT, "Blacksmithing", "Recipe 9" })[i], i == 2 and "unavailable" or "available"
    end
    GetTrainerServiceSkillReq = function() return "Blacksmithing", 205 end
    GetTrainerServiceCost = function() return 300 end
    GetTrainerServiceLevelReq = function() return 20 end
    GetMoney = function() return 100 end
    BuyTrainerService = function() end
    C_AuctionHouse = {
        MakeItemKey = function(id) searched = id return { itemID = id } end,
        SendSearchQuery = function() end,
        IsThrottledMessageSystemReady = function() return true end,
        GetNumCommoditySearchResults = function() return 3 end,
        GetCommoditySearchResultInfo = function(_, i) return { quantity = 5, numOwnerItems = i < 3 and 5 or 0, unitPrice = 900 } end,
        StartCommoditiesPurchase = function() end,
        ConfirmCommoditiesPurchase = function() end,
        GetNumItemSearchResults = function() return 3 end,
        GetItemSearchResultInfo = function(_, i) return { quantity = 1, buyoutAmount = 900 + i, auctionID = i } end,
        PlaceBid = function() end,
    }
    for _, space in ipairs({ C_Item, C_TooltipInfo, C_TradeSkillUI, C_Spell, C_AuctionHouse, Auctionator.API.v1 }) do
        Watched(space, "", Names(space))
    end
    Watched(_G, "", { "GetProfessions", "GetProfessionInfo", "GetNumSkillLines", "GetSkillLineInfo", "IsPlayerSpell",
        "IsTradeskillTrainer", "GetNumTrainerServices", "GetTrainerServiceInfo", "GetTrainerServiceSkillReq",
        "GetTrainerServiceCost", "GetTrainerServiceLevelReq", "GetMoney" })

    ScarletUI = {
        Timed = mock.Timed,
        db = { global = { craftProfit = { enabled = true, route = true } }, factionrealm = {},
            char = { craftProfit = { professions = {}, targets = { Blacksmithing = 260 } } } },
        GetWoWVersion = function() return "FOREVER" end,
        IndexPriceItemNames = function() return true end,
    }
    mock.helpers()
    local Run = ScarletUI.RunSlice
    ScarletUI.RunSlice = function(...)
        local outer = slice
        slice, slices = {}, slices + 1
        local ok, more = Run(...)
        slice = outer
        return ok, more
    end
    dofile("Modules/CraftProfit.lua")
    ScarletUI:SetupCraftProfit()

    local pages, list = {}, nil
    local function Stop(what)
        mock.wait(60)
        list = book.List()
        assert(not list.job, what .. ": the build ended")
        assert(#mock.errors == 0, what .. ": " .. table.concat(mock.errors, "\n"))
        local lines = { what }
        for _, row in ipairs(list.rows) do
            if row.shown then
                local line = { row.name.text }
                for c = 1, 4 do line[#line + 1] = tostring(row.cols[c].text) end
                lines[#lines + 1] = table.concat(line, " / ")
            end
        end
        lines[#lines + 1] = ("%s / %s / %s"):format(tostring(list.say.text), tostring(list.hint.text), tostring(list.next.text))
        pages[#pages + 1] = table.concat(lines, "\n")
    end
    -- A bag change the route counts, so it is built again, its bar with it.
    local function Again(what)
        held[1000 + BARS] = held[1000 + BARS] == 1 and 2 or 1
        mock.fire("BAG_UPDATE_DELAYED")
        Stop(what)
    end

    book.Open()
    mock.fire("TRADE_SKILL_SHOW")
    book.Open()
    Stop("window")
    assert(#list.route.crafts >= BARS - 1, "the route crafts materials first")
    mock.fire("TRAINER_SHOW")
    Again("trainer")
    for _, kind in ipairs({ "COMMODITY_SEARCH_RESULTS_UPDATED", "ITEM_SEARCH_RESULTS_UPDATED" }) do
        mock.fire("AUCTION_HOUSE_SHOW")
        Again("auction house")
        list.next.scripts.OnClick(list.next)
        assert(searched, "the button searched the auction house")
        mock.fire(kind, kind:find("^ITEM") and { itemID = searched } or searched)
        searched = nil
        Again(kind)
        mock.fire("AUCTION_HOUSE_CLOSED")
        Stop("closed")
    end
    ScarletUI.db.global.craftProfit.route, ScarletUI.db.global.craftProfit.showAll = false, true
    mock.fire("AUCTION_HOUSE_CLOSED") -- new prices
    Stop("profit list")
    return pages
end

local free = Play(0)
local slow = Play(10)
local seen, list = {}, {}
for _, pair in ipairs(crowded) do
    if not seen[pair] then seen[pair], list[#list + 1] = true, pair end
end
assert(#crowded == 0, ("two client calls in one slice, %d of %d slices:\n%s"):format(#crowded, slices, table.concat(list, "\n")))
for name in pairs({ GetRecipeInfo = 1, GetRecipeSchematic = 1, GetCraftableCount = 1, GetTrainerServiceCost = 1, GetMoney = 1,
    GetTrainerServiceInfo = 1, IsThrottledMessageSystemReady = 1, GetCommoditySearchResultInfo = 1, GetItemSearchResultInfo = 1,
    GetSkillLineInfo = 1, GetProfessionInfo = 1, RequestLoadItemDataByID = 1, GetAuctionAgeByItemID = 1 }) do
    assert(calls[name], name .. " was never called in a slice: this test no longer covers it")
end
for i = 1, #free do assert(free[i] == slow[i], "slow calls changed the page:\n" .. free[i] .. "\n--- slow\n" .. slow[i]) end
print(("PASS: %d slices of Craft Profit's scan and lists, never two client calls in one"):format(slices))

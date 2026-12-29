-- Run from the addon root: python tools/run-tests.py
-- Every event handler stays inside one frame's budget. The whole addon loads
-- from its TOC (tests/fixtures/addon.lua) on Forever and on Vanilla (Bag.lua
-- loads there), every switch in the settings on, in a 40-player raid with full
-- bags and bank. Then every event any of its frames registered fires, with
-- what the client passes (unit events for the player, the target and all 40
-- raid members in one frame, as a raid-wide buff does), and the timers it
-- starts run. Time is mock.simulate's clock: what the calls in mock.COST cost
-- (SetPoint, GetItemInfo, C_Container.GetContainerItemInfo, tooltip scans, ...)
-- and the addon's own Lua. No frame may go over BUDGET ms; first a handler
-- slowed on purpose shows that one would be caught. A handler that errors
-- fails too: it skipped its work.
-- Craft Profit's scan and lists get a harder run of their own (CraftProfit
-- below): a large profession whose every first read is slow, as in the owner's
-- report of 2026-12-21 (slices of up to 442 ms, which the flat costs missed).
-- The experimental raid frames are left out: they need Blizzard's compact unit
-- frames and secure headers modelled, which tests/raid-frames.lua does, and
-- its 40-player roster burst holds them to 5 ms on the same clock.
-- The item level refresh gets a harder run of its own (ItemLevels below): the
-- character window, bags and bank open, and every item new, so its first reads
-- are slow (SLOW), as in the owner's report of 2026-12-21 (slices of up to
-- 181 ms, which the flat costs above missed). It also checks what the labels,
-- gear set outlines and cheapest-item glow show.
local mock = dofile("tests/mock.lua")
local addon = dofile("tests/fixtures/addon.lua")(mock)
local function noop() end
local SLOTS = { "Head", "Neck", "Shoulder", "Back", "Chest", "Wrist", "Hands", "Waist", "Legs", "Feet",
    "Finger0", "Finger1", "Trinket0", "Trinket1", "MainHand", "SecondaryHand", "Ranged" }

local BUDGET = 4 -- ms in one frame
local RAID = {}
for i = 1, 40 do RAID[i] = "raid" .. i end

-- A 40-player raid: the player is raid1.
local function Raid()
    local CLASSES = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID" }
    local function Member(unit) return tonumber(tostring(unit):match("^raid(%d+)$")) end
    IsInRaid = function() return true end
    IsInGroup = function() return true end
    GetNumGroupMembers = function() return 40 end
    GetNumSubgroupMembers = function() return 4 end
    UnitInRaid = function(unit) return Member(unit) or (unit == "player" and 1) or nil end
    UnitInParty = function(unit) return Member(unit) ~= nil or unit == "player" end
    UnitExists = function(unit) return unit == "player" or unit == "target" or Member(unit) ~= nil end
    UnitIsUnit = function(a, b) return a == b or (a == "player" and b == "raid1") or (a == "raid1" and b == "player") end
    UnitName = function(unit) return unit == "player" and "Tester" or tostring(unit), nil end
    UnitClass = function(unit)
        local class = CLASSES[((Member(unit) or 3) - 1) % #CLASSES + 1]
        return class:sub(1, 1) .. class:sub(2):lower(), class, 1
    end
    UnitGroupRolesAssigned = function(unit) return (Member(unit) or 0) % 8 == 1 and "HEALER" or "DAMAGER" end
    GetRaidRosterInfo = function(i)
        local unit = "raid" .. i
        return UnitName(unit), i == 1 and 2 or 0, math.ceil(i / 5), 60, UnitClass(unit), select(2, UnitClass(unit)),
            "Molten Core", true, false, nil, false, UnitGroupRolesAssigned(unit)
    end
    UnitIsGroupLeader = function(unit) return unit == "player" end
    UnitIsGroupAssistant = function() return false end
    UnitLevel = function() return 60 end
    UnitGUID = function(unit) return "Player-1-" .. tostring(unit) end
    UnitIsVisible, UnitInRange = function() return true end, function() return true, true end
end

-- The first read of an item's data costs this much, while `cold` is on.
-- ponytail: a guess, no session can profile the game: 181 ms over the
-- character step's 60-odd item reads is 3 ms each, and this stays under a
-- slice's spare 1 ms, so only slow calls in a row go over the budget.
local SLOW = 0.8
local cold, read, reads = false, {}, 0
local function Read(kind, key)
    if kind == "level" or kind == "tooltip" then reads = reads + 1 end
    key = kind .. tostring(key)
    if cold and not read[key] then mock.charge(SLOW) end
    read[key] = true
end

-- Item IDs move up by this for a character whose every item is new.
local shift = 0
local function Level(id) return 20 + id % 41 end
local function Price(id) return 100 + id * 37 % 1009 end

-- Full bags and bank, as big as Classic's get: a 16-slot backpack, 20-slot
-- bags, the 24-slot bank and six bank bags. Every slot holds a stack of a
-- different item, with everything the client tells about it.
local function Bags()
    -- The backpack holds Craft Profit's reagents (items 1000 to 1015), so its route plans around them.
    local function Item(bag, slot) return shift + (bag == 0 and 999 + slot or 1000 + (bag + 10) * 100 + slot) end
    local function Worn(slot) return shift + 900 + slot end
    local function Link(id) return ("|cff1eff00|Hitem:%d::::::::60:::::|h[Item %d]|h|r"):format(id, id) end
    local function Info(id)
        local itemID = type(id) == "number" and id or tonumber(tostring(id):match("item:(%d+)") or tostring(id):match("(%d+)"))
        if not itemID then return nil end
        Read("info", itemID)
        return "Item " .. itemID, Link(itemID), 2, 60, 55, "Armor", "Cloth", 20, "INVTYPE_CHEST", 134400, Price(itemID), 4, 1, 0
    end
    local function Slots(bag)
        if bag == 0 then return 16 elseif bag == -1 then return 24 end
        return (bag >= 1 and bag <= 10) and 20 or 0 -- 4 bags, 6 bank bags; no keyring (-2)
    end
    C_Container.GetContainerNumSlots = Slots
    C_Container.GetContainerNumFreeSlots = function() return 0, 0 end
    C_Container.GetContainerItemID = function(bag, slot) return slot <= Slots(bag) and Item(bag, slot) or nil end
    C_Container.GetContainerItemLink = function(bag, slot) return slot <= Slots(bag) and Link(Item(bag, slot)) or nil end
    C_Container.GetContainerItemInfo = function(bag, slot)
        if slot > Slots(bag) then return nil end
        local id = Item(bag, slot)
        return { itemID = id, hyperlink = Link(id), iconFileID = 134400, stackCount = 5, quality = 2,
            isLocked = false, isBound = false, hasNoValue = false, isReadable = false, isLootable = false, isFiltered = false }
    end
    C_Container.ContainerIDToInventoryID = function(bag) return 19 + bag end
    C_Container.GetContainerItemCooldown = function() return 0, 0, 1 end
    C_Container.GetBagName = function(bag) return "Bag " .. bag end
    C_Item.GetItemInfo, GetItemInfo = Info, Info
    local function Instant(id)
        local name, link, _, _, _, kind, sub, _, equip, icon = Info(id)
        if not name then return nil end
        return tonumber(link:match("item:(%d+)")), kind, sub, equip, icon, 4, 1
    end
    C_Item.GetItemInfoInstant, GetItemInfoInstant = Instant, Instant
    C_Item.GetItemCount, GetItemCount = function() return 5 end, function() return 5 end
    C_Item.GetItemLink = function(location) return location.link() end
    C_Item.GetCurrentItemLevel = function(location)
        Read("level", location.link())
        return Level(tonumber(location.link():match("item:(%d+)")))
    end
    local function Detailed(link)
        Read("level", link)
        return Level(tonumber(link:match("item:(%d+)")))
    end
    C_Item.GetDetailedItemLevelInfo, GetDetailedItemLevelInfo = Detailed, Detailed
    C_Item.GetItemNameByID = function(id) return "Item " .. id end
    C_Item.GetItemQualityByID = function() return 2 end
    C_Item.IsItemDataCachedByID = function() return true end
    C_Item.RequestLoadItemDataByID = noop
    C_Item.DoesItemExistByID = function() return true end
    -- Every equipment slot holds an item too, each with an enchant of its own.
    for slot, name in ipairs(SLOTS) do SLOTS[name .. "Slot"] = slot end
    GetInventorySlotInfo = function(name) return SLOTS[name] or 1 end
    GetInventoryItemID = function(unit, slot) return unit == "player" and Worn(slot) or nil end
    GetInventoryItemLink = function(unit, slot)
        return unit == "player" and (Link(Worn(slot)):gsub("(item:%d+:)", "%1" .. Worn(slot))) or nil
    end
    local function Location(link) return { link = link, IsValid = function() return link() ~= nil end } end
    ItemLocation = {
        CreateFromBagAndSlot = function(_, bag, slot) return Location(function() return C_Container.GetContainerItemLink(bag, slot) end) end,
        CreateFromEquipmentSlot = function(_, slot)
            local location = Location(function() return GetInventoryItemLink("player", slot) end)
            location.IsEquipmentSlot, location.GetEquipmentSlot = function() return true end, function() return slot end
            return location
        end,
    }
    -- Ten gear sets: the worn items, and two items from the bags each.
    C_EquipmentSet.GetEquipmentSetIDs = function() return { 1, 2, 3, 4, 5, 6, 7, 8, 9, 10 } end
    C_EquipmentSet.GetEquipmentSetInfo = function(set) return "Set " .. set, 134400, set, false end
    C_EquipmentSet.GetItemIDs = function(set)
        if cold then mock.charge(0.35) end -- the character snapshot reads all ten in one frame too
        local ids = {}
        for slot = 1, 17 do ids[slot] = Worn(slot) end
        ids[13], ids[14] = Item(set % 4 + 1, set), Item(set % 4 + 1, set + 10)
        return ids
    end
    GetInventoryItemTexture = function() return 134400 end
    local lines = { { leftText = "Item" }, { leftText = "Binds when equipped" }, { leftText = "Chest" },
        { leftText = "+10 Stamina" }, { leftText = "Requires Level 55" } }
    local function Tooltip() return { lines = lines } end
    C_TooltipInfo.GetBagItem, C_TooltipInfo.GetInventoryItem = Tooltip, Tooltip
    -- An enchanted item's tooltip has a line the plain item's lacks, so an enchant takes two.
    C_TooltipInfo.GetHyperlink = function(link)
        Read("tooltip", link)
        local enchant = link:match("item:%d+:(%d+)")
        return enchant and { lines = { lines[1], lines[2], lines[3], lines[4], lines[5], { leftText = "Enchant " .. enchant, leftColor = { r = 0, g = 1, b = 0 } } } } or Tooltip()
    end
    local Hyperlink = C_TooltipInfo.GetHyperlink
    mock.scanTooltip(function(link) return Hyperlink(link).lines end)
    GetNumBankSlots = function() return 7, true end
    -- Blizzard's item button helpers, which Bag.lua draws its slots with: a texture, a count and a border each.
    SetItemButtonTexture = function() mock.charge(mock.COST.SetTexture) end
    SetItemButtonCount = function() mock.charge(mock.COST.SetText) end
    SetItemButtonQuality = function() mock.charge(mock.COST.SetTexture) end
    BankButtonIDToInvSlotID = function(i) return 67 + i end
    C_Bank.CanViewBank = function() return true end
    CloseBankFrame = noop
end

-- The windows the item level refresh draws on, open: the character window's
-- slots and, on Forever, the combined bags' buttons and a bank panel of 100
-- item buttons among 100 frames that are none.
local buttons
local function Windows(client)
    buttons = { worn = {}, bags = {}, bank = {} }
    local function Button(parent, name)
        local button = CreateFrame("Button", name, parent)
        button.IconBorder = button:CreateTexture()
        button.GetWidth, button.GetHeight = function() return 37 end, function() return 37 end
        return button
    end
    for slot, name in ipairs(SLOTS) do buttons.worn[slot] = Button(PaperDollFrame, "Character" .. name .. "Slot") end
    if client ~= "FOREVER" then return end
    ContainerFrameCombinedBags = CreateFrame("Frame", "ContainerFrameCombinedBags", UIParent)
    for bag = 0, 4 do
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
            local button = Button(ContainerFrameCombinedBags)
            button.GetBagID, button.GetID = function() return bag end, function() return slot end
            buttons.bags[#buttons.bags + 1] = button
        end
    end
    ContainerFrameCombinedBags.EnumerateValidItems = function() return ipairs(buttons.bags) end
    local panel = CreateFrame("Frame", nil, BankFrame)
    panel.GetItemLocation = false
    for bag = 5, 9 do
        for slot = 1, 20 do
            CreateFrame("Frame", nil, panel).GetItemLocation = false
            local button = Button(panel)
            button.GetItemLocation = function() return ItemLocation:CreateFromBagAndSlot(bag, slot) end
            buttons.bank[#buttons.bank + 1] = button
        end
    end
end

-- A 400-recipe profession with Auctionator's prices, for Craft Profit's scan
-- and its level route (the window opens in route mode once loaded).
local RECIPES = 400
local function Professions()
    GetProfessions = function() return 1 end
    GetProfessionInfo = function() return "Blacksmithing", 136241, 200, 300, 0, 0, 164 end
    C_TradeSkillUI = {
        GetBaseProfessionInfo = function() return { professionName = "Blacksmithing", skillLevel = 200, maxSkillLevel = 300 } end,
        GetChildProfessionInfo = noop,
        GetAllRecipeIDs = function()
            local ids = {}
            for id = 1, RECIPES do ids[id] = id end
            return ids
        end,
        GetRecipeInfo = function(id)
            local learned = id % 5 ~= 0
            return { recipeID = id, name = "Recipe " .. id, icon = id, learned = learned, numSkillUps = id % 3 == 0 and 2 or 1,
                relativeDifficulty = learned and id % 4 or nil, maxTrivialLevel = 150 + id % 150 }
        end,
        GetRecipeSchematic = function(id)
            local slots = {}
            for i = 1, id % 3 + 1 do
                slots[i] = { reagents = { { itemID = 1000 + (id * i) % 40 } }, quantityRequired = i,
                    reagentType = Enum.CraftingReagentType.Basic }
            end
            return { outputItemID = 2000 + id, reagentSlotSchematics = slots, quantityMin = 1, quantityMax = id % 2 + 1 }
        end,
        OpenRecipe = noop, GetCraftableCount = function() return 0 end,
    }
    Auctionator = { API = { v1 = {
        GetAuctionPriceByItemID = function(_, id) return 100 + id % 97 end,
        GetAuctionAgeByItemID = function() return 0 end,
        GetVendorPriceByItemID = noop,
    } } }
    mock.templates.WowStyle1DropdownTemplate = function(f) f.SetupMenu, f.GenerateMenu = noop, noop end
    SecondsToTime = function(seconds) return seconds .. " sec" end
    ProfessionsFrame = CreateFrame("Frame", "ProfessionsFrame", UIParent) -- without the side tabs, so no page on it
end

-- What the client passes with an event (else the unit events' unit).
local ARGS = {
    ADDON_LOADED = { "ScarletUI" },
    TIME_PLAYED_MSG = { 360000, 3600 },
    PLAYER_ENTERING_WORLD = { false, true },
    BAG_UPDATE = { 0 },
    PLAYERBANKSLOTS_CHANGED = { 1 },
    GET_ITEM_INFO_RECEIVED = { 1101, true },
    CVAR_UPDATE = { "raidFramesDisplayPowerBars", "1" },
    CHAT_MSG_SYSTEM = { "You are now Away: AFK" },
    PLAYER_EQUIPMENT_CHANGED = { 5, false },
    ACTIVE_TALENT_GROUP_CHANGED = { 2, 1 },
    PLAYER_SPECIALIZATION_CHANGED = { "player" },
    ADDON_ACTION_BLOCKED = { "ScarletUI", "SetPoint()" },
    ADDON_ACTION_FORBIDDEN = { "ScarletUI", "SetPoint()" },
    GLOBAL_MOUSE_DOWN = { "LeftButton" },
    INSPECT_READY = { "Player-1-raid2" },
}
-- Events that end the session or the test's world: AceDB strips the saved
-- defaults at logout, so nothing after it would read its settings.
local SKIP = { PLAYER_LOGOUT = true, PLAYER_LEAVING_WORLD = true }

local function Load(client)
    mock.reset()
    shift, cold, read = 0, false, {}
    addon.Fakes()
    Raid()
    Bags()
    Professions()
    Windows(client)
    local book = mock.professionsBook()
    mock.simulate()
    local profile = mock.client(client)
    for _, path in ipairs(addon.Files(profile.toc)) do dofile(path) end
    -- Every switch on, so every module sets up and registers its events.
    local function On(t)
        for key, value in pairs(t) do
            if value == false then t[key] = true elseif type(value) == "table" then On(value) end
        end
    end
    On(ScarletUI.defaults.global)
    if ScarletUI.defaults.global.raidFrames then ScarletUI.defaults.global.raidFrames.enabled = false end -- see the top
    mock.fire("ADDON_LOADED", "ScarletUI")
    IsLoggedIn = function() return true end
    mock.fire("PLAYER_LOGIN")
    mock.fire("PLAYER_ENTERING_WORLD", true, false)
    mock.wait(10) -- what login put on a timer
    assert((ScarletUICraftProfitPage ~= nil) == (client == "FOREVER"), "Craft Profit's tab is Forever's alone")
    if ScarletUICraftProfitPage then
        ScarletUI.db.global.craftProfit.route = true
        book.Open()
        assert(book.List():IsVisible())
        mock.wait(1)
    end
    assert(#mock.errors == 0, client .. ": error while loading:\n" .. table.concat(mock.errors, "\n"))
    return ScarletUICraftProfitPage and book
end

-- Craft Profit's scan, level route and profit list on another profession: BIG
-- recipes the client has never been asked about, so the first read of each
-- recipe, item, price and tooltip costs SLOW ms, and an Auctionator price
-- database to look recipe items up in by name. No frame may go over the
-- budget: one slow call fits a slice's last pause, two in a row don't. A list
-- update with nothing changed must read no recipe and rebuild nothing. Leaves
-- the profession and prices as Load made them; returns what is wrong, as lines.
-- ponytail: SLOW is a guess, no session can measure the game. It is as slow as
-- one call may be here: a slice is 3 ms of the 4.
local BIG, SLOW = 800, 0.8
local function CraftProfit(book)
    local bad, reads, seen = {}, 0, {}
    local function Slow(kind, id)
        local key = kind .. " " .. tostring(id)
        -- Read before: the usual cost (mock.COST replaces only the fakes this one took over).
        mock.charge(not seen[key] and SLOW or kind == "recipe" and mock.COST["C_TradeSkillUI.GetRecipeInfo"] or 0.006)
        seen[key] = true
    end
    local T, realT = C_TradeSkillUI, {}
    for key, value in pairs(T) do realT[key] = value end
    local realInfo, realCount, realGetName, realTip, realAuctionator = C_Item.GetItemInfo, C_Item.GetItemCount,
        C_Item.GetItemNameByID, C_TooltipInfo.GetItemByID, Auctionator

    local skill, held, FIRST = 200, 5, 10000 -- recipe IDs run from FIRST + 1
    local realTime, realProfession, now = time, GetProfessionInfo, time()
    time = function() return now end -- the lists refresh their price ages every five minutes
    GetProfessionInfo = function() return "Engineering", 136243, skill, 300, 0, 0, 202 end
    T.GetBaseProfessionInfo = function()
        return { professionName = "Engineering", skillLevel = skill, maxSkillLevel = 300 }
    end
    T.GetAllRecipeIDs = function()
        local ids = {}
        for i = 1, BIG do ids[i] = FIRST + i end
        return ids
    end
    T.GetRecipeInfo = function(id)
        reads = reads + 1
        Slow("recipe", id)
        local learned = id % 3 ~= 0
        return { recipeID = id, name = "Gadget " .. id, icon = id, learned = learned, numSkillUps = 1,
            relativeDifficulty = learned and id % 4 or nil, maxTrivialLevel = 200 + id % 100 }
    end
    T.GetRecipeSchematic = function(id)
        Slow("schematic", id)
        local slots = {}
        for i = 1, id % 4 + 1 do
            slots[i] = { reagents = { { itemID = 20000 + (id * i) % 300 } }, quantityRequired = i,
                reagentType = Enum.CraftingReagentType.Basic }
        end
        return { outputItemID = 30000 + id, reagentSlotSchematics = slots, quantityMin = 1, quantityMax = 1 }
    end
    T.GetRecipeSourceText = function(id)
        Slow("source", id)
        return id % 2 == 0 and "|cFFFFD200Trainer|r" or "|cFFFFD200Drop|r"
    end
    -- Half of the unlearned recipes have an item to learn them from (its ID 40000 up);
    -- a name the client doesn't know costs a lookup too.
    local function Schematic(id) return "Schematic: Gadget " .. id - 30000 end
    C_Item.GetItemInfo = function(id)
        Slow("info", id)
        if type(id) == "string" and not tonumber(id:match("item:(%d+)")) then return nil end
        return realInfo(id)
    end
    C_Item.GetItemCount = function(id) Slow("count", id) return held end
    C_Item.GetItemNameByID = function(id)
        Slow("name", id)
        return id >= 40000 and id % 2 == 0 and Schematic(id) or "Item " .. id
    end
    C_TooltipInfo.GetItemByID = function(id)
        Slow("tooltip", id)
        return { lines = { { leftText = Schematic(id) }, { leftText = "Requires Engineering (210)" } } }
    end
    local prices = {}
    for id = 20000, 20299 do prices[tostring(id)] = {} end
    for id = 40001, 40000 + BIG do prices[tostring(id)] = {} end
    Auctionator = { Database = { db = prices }, API = { v1 = {
        GetAuctionPriceByItemID = function(_, id) Slow("price", id) return 100 + id % 97 end,
        GetAuctionAgeByItemID = function(_, id) Slow("age", id) return 0 end,
        GetVendorPriceByItemID = function(_, id) Slow("vendor", id) end,
    } } }

    local list, saved = book.List(), ScarletUI.db.global.craftProfit
    local function Run(what, seconds, fn)
        local cost = mock.measure(function() fn() mock.wait(seconds) end)
        if cost.longest > BUDGET then
            local over = 0
            for _, ms in ipairs(cost.frames) do if ms > BUDGET then over = over + 1 end end
            bad[#bad + 1] = ("Craft Profit %s: %d of %d frames over, the longest %.2f ms (budget %g ms): %s"):format(what,
                over, #cost.frames, cost.longest, BUDGET, table.concat({ unpack(cost.blame, 1, 5) }, ", "))
        end
        for i = #mock.errors, 1, -1 do
            bad[#bad + 1] = ("Craft Profit %s: %s"):format(what, tostring(table.remove(mock.errors, i)))
        end
        return #cost.frames
    end
    local function Shown()
        local entries = {}
        for _, row in ipairs(list.rows) do if row.shown then entries[#entries + 1] = row.entry end end
        return entries
    end
    -- Every event of a list update that changed nothing: the rows keep their very entries.
    local function Unchanged(what)
        local before = Shown()
        reads = 0
        Run(what, 5, function()
            mock.fire("TRADE_SKILL_LIST_UPDATE")
            mock.fire("BAG_UPDATE_DELAYED")
            mock.fire("TRADE_SKILL_LIST_UPDATE")
        end)
        local after = Shown()
        if reads > 0 then bad[#bad + 1] = ("Craft Profit %s: %d recipes read again"):format(what, reads) end
        for i = 1, math.max(#before, #after) do
            if before[i] ~= after[i] then
                bad[#bad + 1] = ("Craft Profit %s: the list was built again"):format(what)
                break
            end
        end
    end

    local frames = Run("new profession", 30, function() mock.fire("TRADE_SKILL_SHOW") book.Open() end)
    assert(frames > 100 and #ScarletUI.db.char.craftProfit.professions.Engineering.recipes == BIG, "the scan ran")
    assert(list.route and #list.route.steps > 0, "the route is on screen")
    Unchanged("unchanged route")
    Run("craft", 30, function()
        skill, held = 201, 4
        mock.fire("BAG_UPDATE_DELAYED")
        mock.fire("TRADE_SKILL_LIST_UPDATE")
        mock.fire("SKILL_LINES_CHANGED")
    end)
    -- A run of crafts, each while the last one's build is still under way, at 64 frames
    -- a second (timers fire on whole frames; 1/64 adds up exactly): the scan each asks
    -- for doesn't share a frame with that build.
    local After, crossed = C_Timer.After, 0
    C_Timer.After = function(delay, fn)
        local clock = GetTime()
        After(math.max(math.ceil((clock + delay) * 64), math.floor(clock * 64) + 1) / 64 - clock, fn)
    end
    Run("run of crafts", 30, function()
        for i = 1, 6 do
            if list.job then crossed = crossed + 1 end
            skill, held = 201 + i, i % 2 + 4
            mock.fire("BAG_UPDATE_DELAYED")
            mock.fire("TRADE_SKILL_LIST_UPDATE")
            mock.fire("SKILL_LINES_CHANGED")
            mock.wait(0.8)
        end
    end)
    C_Timer.After = After
    assert(crossed >= 3, "only " .. crossed .. " crafts came during a build")
    saved.route, saved.showAll = false, true
    Run("profit list", 30, function() mock.fire("AUCTION_HOUSE_CLOSED") end)
    assert(#Shown() > BIG / 2, "the profit list is on screen")
    Unchanged("unchanged profit list")
    seen = {}
    Run("new prices", 30, function() mock.fire("AUCTION_HOUSE_CLOSED") end)

    saved.route, time, GetProfessionInfo = true, realTime, realProfession
    for key in pairs(T) do T[key] = realT[key] end
    C_Item.GetItemInfo, C_Item.GetItemCount, C_Item.GetItemNameByID, C_TooltipInfo.GetItemByID, Auctionator = realInfo,
        realCount, realGetName, realTip, realAuctionator
    mock.fire("TRADE_SKILL_SHOW")
    book.Open()
    mock.wait(5)
    return bad
end

-- Every event a frame is registered for, sorted, and whether it is a unit event.
local function Events()
    local seen, list = {}, {}
    for _, f in ipairs(mock.frames) do
        for event in pairs(f.events) do seen[event] = seen[event] or false end
        for event in pairs(f.unitEvents) do seen[event] = true end
    end
    for event, unit in pairs(seen) do
        if not SKIP[event] then list[#list + 1] = { event, unit or event:find("^UNIT_") ~= nil } end
    end
    table.sort(list, function(a, b) return a[1] < b[1] end)
    return list
end

-- Fires one event and runs what it put on timers (a second's worth). Returns
-- mock.measure's report, or nil and the error.
local function Fire(event, unitEvent)
    return pcall(mock.measure, function()
        if unitEvent then
            mock.fire(event, "player")
            mock.fire(event, "target")
            for _, unit in ipairs(RAID) do mock.fire(event, unit) end
        else
            mock.fire(event, unpack(ARGS[event] or {}))
        end
        mock.wait(1)
        if #mock.errors > 0 then error(table.concat(mock.errors, "\n"), 0) end
    end)
end

-- What is wrong with one event, or nil: its error, or its longest frame and
-- the five addon lines that cost most in it.
local function Check(client, event, unitEvent)
    local ok, cost = Fire(event, unitEvent)
    if not ok then
        for index = #mock.errors, 1, -1 do mock.errors[index] = nil end
        return ("%s %s: %s"):format(client, event, tostring(cost))
    elseif cost.longest > BUDGET then
        local top = { unpack(cost.blame, 1, math.min(5, #cost.blame)) }
        return ("%s %s: a frame took %.2f ms (budget %g ms): %s"):format(client, event,
            cost.longest, BUDGET, table.concat(top, ", "))
    end
end

-- The item level refresh, step by step, with every item new and its first read
-- slow: each frame in budget, each slice named after its step, nothing worked
-- out twice, nothing done for a closed window, and the same labels, outlines
-- and glow whatever the spread. Appends what is wrong to `failures`.
local function ItemLevels(client, failures)
    local function Fail(text, ...) failures[#failures + 1] = client .. " item levels: " .. text:format(...) end
    local names = {} -- what the slow handler timer (/sui perf) printed, by name
    local realPrint = ScarletUI.Print
    ScarletUI.Print = function(_, text)
        local name = text:match("^slow: (item levels.-) took")
        if name then names[name] = (names[name] or 0) + 1 end
    end
    ScarletUI.slowLimit = 0
    local function Run(what, fn, ...)
        local args = { ... }
        names, reads = {}, 0
        local cost = mock.measure(function() fn(unpack(args)) mock.wait(1) end)
        if cost.longest > BUDGET then
            Fail("%s: a frame took %.2f ms (budget %g ms): %s", what, cost.longest, BUDGET,
                table.concat({ unpack(cost.blame, 1, 3) }, ", "))
        end
        for i = #mock.errors, 1, -1 do Fail("%s: %s", what, tostring(table.remove(mock.errors, i))) end
    end
    local function Names(what, ...)
        for _, step in ipairs({ ... }) do
            if not names["item levels: " .. step] then Fail("%s: the timer names no '%s' step", what, step) end
        end
    end
    local function Character() mock.fire("PLAYER_EQUIPMENT_CHANGED", 5, false) end
    local function Bags() ScarletUI:BagItemLevel() end

    -- What must show, worked out here from the fakes alone.
    local custom = ScarletUI.bagSlots or {}
    local function Look(what)
        local cheapest = {}
        for bag = 0, 4 do
            for slot = 1, C_Container.GetContainerNumSlots(bag) do
                local id = C_Container.GetContainerItemID(bag, slot)
                local saved = false
                for set = 1, C_EquipmentSet and 10 or 0 do
                    for _, item in pairs(C_EquipmentSet.GetItemIDs(set)) do saved = saved or item == id end
                end
                if not saved then cheapest[#cheapest + 1] = { value = Price(id) * 5, key = bag * 100 + slot } end
            end
        end
        table.sort(cheapest, function(a, b) return a.value < b.value or a.value == b.value and a.key < b.key end)
        local glow = {}
        for i = 1, ScarletUI.db.global.cheapestItemCount do glow[cheapest[i].key] = true end
        local bad, outlines = 0, 0
        local function One(button, id, key)
            local saved = false
            for set = 1, C_EquipmentSet and 10 or 0 do
                for _, item in pairs(C_EquipmentSet.GetItemIDs(set)) do saved = saved or item == id end
            end
            if saved then outlines = outlines + 1 end
            local label = button.itemLevel
            -- Our own bags' buttons have no IconBorder; they are only on clients without gear sets.
            if not (label and label.shown and label.text == Level(id))
                or button.IconBorder and (button.IconBorder.alpha == 0) ~= saved
                or key and (button.cheapestGlow and button.cheapestGlow.shown or false) ~= (glow[key] or false) then
                bad = bad + 1
            end
        end
        for slot, button in ipairs(buttons.worn) do One(button, GetInventoryItemID("player", slot)) end
        for _, button in ipairs(buttons.bags) do
            local bag, slot = button:GetBagID(), button:GetID()
            One(button, C_Container.GetContainerItemID(bag, slot), bag * 100 + slot)
        end
        for i, button in ipairs(buttons.bank) do
            One(button, C_Container.GetContainerItemID(5 + math.floor((i - 1) / 20), (i - 1) % 20 + 1))
        end
        for bag = 0, 4 do
            for slot = 1, C_Container.GetContainerNumSlots(bag) do
                local button = custom[bag * 100 + slot]
                if button then One(button, C_Container.GetContainerItemID(bag, slot), bag * 100 + slot) end
            end
        end
        -- Our own bank window (Vanilla).
        for bag = -1, ScarletUI_BankFrame and ScarletUI_BankFrame:IsShown() and 10 or -2 do
            for slot = 1, (bag == -1 or bag > 4) and C_Container.GetContainerNumSlots(bag) or 0 do
                local button = ScarletUI.bankSlots[bag * 100 + slot]
                if button then One(button, C_Container.GetContainerItemID(bag, slot)) end
            end
        end
        if bad > 0 then Fail("%s: %d buttons show the wrong level, outline or glow", what, bad) end
        if C_EquipmentSet and outlines < 15 + 20 then Fail("%s: only %d items in gear sets", what, outlines) end
    end

    for _, button in ipairs(buttons.worn) do
        button.IconBorder.SetAlpha = function(self, alpha) self.alpha = alpha end
    end
    for _, list in ipairs({ buttons.bags, buttons.bank }) do
        for _, button in ipairs(list) do button.IconBorder.SetAlpha = function(self, alpha) self.alpha = alpha end end
    end

    -- New items everywhere (another character's worth), their first reads slow.
    shift, cold = 100000, true
    if C_EquipmentSet then mock.fire("EQUIPMENT_SETS_CHANGED") mock.wait(1) end
    shift = 200000
    Run("new gear", Character)
    Names("new gear", "character")
    Run("new bags", Bags)
    Names("new bags", "bags", "cheapest")
    if C_EquipmentSet then
        Run("changed gear sets", mock.fire, "EQUIPMENT_SETS_CHANGED")
        Names("changed gear sets", "character", "bags", "cheapest")
    end
    Look("new items")

    -- Nothing changed: no level is worked out and no tooltip read again.
    Run("same gear", Character)
    if reads > 0 then Fail("same gear: %d item levels and tooltips read again", reads) end
    Run("same bags", Bags)
    if reads > 0 then Fail("same bags: %d item levels and tooltips read again", reads) end
    Look("same items")

    -- Closed windows are left alone, and get theirs when they open.
    local bags = ContainerFrameCombinedBags or ScarletUI_BagFrame
    CharacterFrame:Hide() bags:Hide() BankFrame:Hide()
    if ScarletUI_BankFrame then ScarletUI_BankFrame:Hide() end
    mock.wait(1)
    shift = 300000
    Run("closed windows", function() Character() Bags() end)
    if reads > 0 then Fail("closed windows: %d item levels and tooltips read", reads) end
    if C_EquipmentSet then mock.fire("EQUIPMENT_SETS_CHANGED") mock.wait(1) end
    Run("opened character window", CharacterFrame.Show, CharacterFrame)
    BankFrame:Show()
    -- Blizzard's bags tell of opening through EventRegistry, faked without callbacks.
    Run("opened bags", function() bags:Show() if bags == ContainerFrameCombinedBags then Bags() end end)
    Look("opened windows")

    -- A burst of requests while one waits is one refresh.
    local runs, real = 0, ScarletUI.UpdateCheapestItem
    ScarletUI.UpdateCheapestItem = function(...) runs = runs + 1 return real(...) end
    Run("burst", function() for _ = 1, 20 do Bags() end end)
    ScarletUI.UpdateCheapestItem = real
    if runs ~= 1 then Fail("burst: 20 requests ran %d refreshes", runs) end

    ScarletUI.slowLimit, ScarletUI.Print, cold = nil, realPrint, false
end

local failures = {}
for _, client in ipairs({ "FOREVER", "VANILLA" }) do
    local book = Load(client)
    mock.blame = true
    -- The check catches a slow handler: the addon's own entering-world
    -- handler, slowed by a budget's worth, goes over.
    local handlers = ScarletUI.eventHandlers.PLAYER_ENTERING_WORLD
    local real = handlers[1]
    handlers[1] = function(...) mock.charge(BUDGET); return real(...) end
    local slowed = Check(client, "PLAYER_ENTERING_WORLD", false)
    handlers[1] = real
    assert(slowed and slowed:find("a frame took"), client .. ": a handler slowed by " .. BUDGET .. " ms passed")
    print("caught, as it should: " .. slowed)
    for _, line in ipairs(book and CraftProfit(book) or {}) do failures[#failures + 1] = client .. " " .. line end
    local events = Events()
    assert(#events > 40, client .. ": only " .. #events .. " events registered")
    for _, entry in ipairs(events) do
        failures[#failures + 1] = Check(client, entry[1], entry[2])
    end
    ItemLevels(client, failures)
    mock.blame = nil
end
assert(#failures == 0, #failures .. " over budget or failing:\n" .. table.concat(failures, "\n"))

print("PASS: every event handler, on Forever and Vanilla, in a full raid with full bags, stays within " .. BUDGET .. " ms a frame")

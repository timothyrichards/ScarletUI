-- Run from the addon root: python tools/run-tests.py
-- Craft Profit's Auctionator shopping list button (Modules/CraftProfit.lua, through
-- Modules/Helpers.lua) against a fake Auctionator.API.v1: in Level route mode, while
-- Auctionator is loaded, it makes the list "Scarlet UI: <profession>" from the route's
-- shopping list, each item to buy an exact search with its quantity and the route's
-- price as the max price; held items with nothing to buy are left out; exporting
-- again replaces the list.
local mock = dofile("tests/mock.lua")

UISpecialFrames, SlashCmdList = {}, {}
Enum = {}
EventUtil = { ContinueOnAddOnLoaded = function() end }
SecondsToTime = function(s) return s .. " sec" end
GameTooltip_Hide = function() end
GameTooltip = mock.Frame("GameTooltip")
local tip = {}
GameTooltip.SetOwner = function(self, owner) self.owner, tip = owner, {} end
GameTooltip.SetText = function(_, text) tip[#tip + 1] = text end
GameTooltip.AddLine = function(_, text) tip[#tip + 1] = text end
time = os.time
mock.templates.WowStyle1DropdownTemplate = function(f)
    f.SetupMenu = function() end
    f.GenerateMenu = function() end
end

-- Iron Mace takes 2 Copper Bar (AH 29c, 3 held), 1 Coal (AH 7c, 100 held: nothing to buy)
-- and 1 Flux (AH 5c, none held), an item the server doesn't know.
local NAMES = { [100] = "Copper Bar", [101] = "Coal", [201] = "Copper Mace", [202] = "Iron Mace" }
local HELD = { [100] = 3, [101] = 100, [102] = 100 }
C_Item = {
    GetItemInfo = function(id)
        if not NAMES[id] then return nil end
        return NAMES[id], nil, nil, nil, nil, nil, nil, nil, nil, nil, 10, nil, nil, 0
    end,
    GetItemInfoInstant = function(id) return id, nil, nil, nil, 134400 end,
    GetItemCount = function(id) return HELD[id] or 0 end,
}
C_TradeSkillUI = {
    GetBaseProfessionInfo = function() return { professionName = "Blacksmithing", skillLevel = 255, maxSkillLevel = 300 } end,
    GetChildProfessionInfo = function() end,
    GetAllRecipeIDs = function() return { 2 } end,
    GetRecipeInfo = function()
        return { name = "Iron Mace", learned = true, relativeDifficulty = 0, maxTrivialLevel = 300, numSkillUps = 1 }
    end,
    GetRecipeSchematic = function(id)
        return { outputItemID = 200 + id, reagentSlotSchematics = {
            { reagents = { { itemID = 100 } }, quantityRequired = 2 },
            { reagents = { { itemID = 101 } }, quantityRequired = 1 },
            { reagents = { { itemID = 102 } }, quantityRequired = 1 } } }
    end,
}
GetMoney = function() return 5000 end
C_AuctionHouse = {}

-- A fake Auctionator: prices, and shopping lists by name as CreateShoppingList replaces them.
local AH = { [100] = 29, [101] = 7, [102] = 5, [201] = 10000, [202] = 10000 }
local shoppingLists, created, callers = {}, 0, {}
local function SearchString(callerID, term)
    callers[#callers + 1] = callerID
    assert(type(term.searchString) == "string")
    return table.concat({ term.isExact and ('"' .. term.searchString .. '"') or term.searchString,
        tostring(term.quantity or ""), tostring(term.maxPrice and term.maxPrice / 10000 or "") }, ";")
end
-- A search string's max price in copper, read back as Auctionator does (tonumber(gold) * 10000).
local function MaxPrice(search) return tonumber(search:match(";([^;]*)$")) * 10000 end
-- At first an Auctionator without shopping lists in its API (Craft Profit needs its prices).
local auctionatorAPI = {
    GetAuctionPriceByItemID = function(_, id) return AH[id] end,
    GetAuctionAgeByItemID = function() return 0 end,
    GetVendorPriceByItemID = function() end,
}
Auctionator = { API = { v1 = auctionatorAPI } }

local printed = {}
local db = { global = { craftProfit = { enabled = true, route = true } },
    char = { craftProfit = { professions = {}, targets = { Blacksmithing = 270 } } }, factionrealm = {} }
ScarletUI = {
    Timed = function(_, _, fn) return fn end,
    db = db,
    GetWoWVersion = function() return "FOREVER" end,
    PriceItemID = function(_, name) for id, n in pairs(NAMES) do if n == name then return id end end end,
    IndexPriceItemNames = function() end,
    Print = function(_, text) printed[#printed + 1] = text end,
}
dofile("Modules/Helpers.lua")
ScarletUI.GetWoWVersion = function() return "FOREVER" end -- Helpers reads the real client
dofile("Modules/CraftProfit.lua")
ScarletUI:SetupCraftProfit()
ScarletUICraftProfit:Show()
mock.fire("TRADE_SKILL_SHOW")
mock.wait(1)

local list
for _, f in ipairs(mock.frames) do
    if f.kind == "Frame" and f.parent == ScarletUICraftProfit and f.rows then list = f end
end
-- Clicks the tab that isn't selected: Level route or Profits.
local function OtherTab()
    local tab = list.tabs[db.global.craftProfit.route and 2 or 1]
    tab.scripts.OnClick(tab)
end
local button = list.export
local function Redraw()
    OtherTab()
    mock.wait(1)
    OtherTab()
    mock.wait(1)
end

-- Hidden while Auctionator's shopping list API isn't loaded (Auctionator itself, then an old one).
local loaded = Auctionator
Auctionator = nil
Redraw()
assert(not button.shown, "hidden without Auctionator")
Auctionator = loaded
Redraw()
assert(not button.shown, "hidden without CreateShoppingList")
auctionatorAPI.ConvertToSearchString = SearchString
auctionatorAPI.CreateShoppingList = function(callerID, name, searchStrings)
    callers[#callers + 1] = callerID
    created = created + 1
    shoppingLists[name] = searchStrings
end
Redraw()
assert(button.shown, "shown in route mode with Auctionator")
-- A tooltip saying what it does.
button.scripts.OnEnter(button)
local text = table.concat(tip, "\n")
assert(text:find("Auctionator shopping list", 1, true) and text:find("for any of your characters", 1, true), text)

-- One click: one list, only Copper Bar (15 crafts need 30, 3 held: buy 27 at most 29c each).
button.scripts.OnClick(button)
local list1 = shoppingLists["Scarlet UI: Blacksmithing"]
assert(created == 1 and list1, "list made")
assert(#list1 == 1 and list1[1]:find('^"Copper Bar";27;'), list1[1])
-- 29c read back from gold still lets a 29c auction through (29 / 10000 * 10000 is under 29), never 30c.
local max = MaxPrice(list1[1])
assert(max >= 29 and max < 30, max)
for _, caller in ipairs(callers) do assert(caller == "ScarletUI") end
assert(printed[#printed]:find('"Scarlet UI: Blacksmithing" (1 item)', 1, true), printed[#printed])

-- Exporting again replaces that list, under the same name, with the new counts.
HELD[100] = 10
Redraw()
button.scripts.OnClick(button)
local count = 0
for _ in pairs(shoppingLists) do count = count + 1 end
assert(created == 2 and count == 1, "replaced, not added")
assert(shoppingLists["Scarlet UI: Blacksmithing"][1]:find('^"Copper Bar";20;'), shoppingLists["Scarlet UI: Blacksmithing"][1])

-- Flux to buy but its name not loaded: nothing made until it loads, then the server says
-- it doesn't know Flux: the list is made without it, and the chat line says so.
HELD[102] = 0
Redraw()
button.scripts.OnClick(button)
assert(created == 2 and printed[#printed]:find("still loading", 1, true), printed[#printed])
mock.fire("GET_ITEM_INFO_RECEIVED", 102, false)
mock.wait(1)
button.scripts.OnClick(button)
assert(created == 3 and #shoppingLists["Scarlet UI: Blacksmithing"] == 1, "unknown Flux left out")
assert(printed[#printed]:find("(1 item, 1 unknown left out)", 1, true), printed[#printed])
HELD[102] = 100

-- Nothing to buy: no list made, and a chat line says so.
HELD[100] = 100
Redraw()
button.scripts.OnClick(button)
assert(created == 3 and printed[#printed]:find("nothing to buy", 1, true), printed[#printed])

-- Hidden in profit mode.
OtherTab()
mock.wait(1)
assert(not button.shown)
assert(#mock.errors == 0, mock.errors[1])

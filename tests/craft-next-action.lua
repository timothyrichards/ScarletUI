-- Run from the addon root: python tools/run-tests.py
-- Craft Profit's Next step bar and its button (Modules/CraftProfit.lua) in a fake
-- Forever client: it sits over the list in Level route mode; at a trainer one
-- click learns the next recipe the route needs; at the auction house one click
-- searches for the next shopping-list item still needed, and buying stays within
-- the quantity needed and the route's price; at the profession window one click
-- crafts the next step; elsewhere it is disabled and says where to go. Events
-- never act, and nothing acts in combat.
local mock = dofile("tests/mock.lua")

Enum = {}
local book = mock.professionsBook()
SecondsToTime = function(s) return s .. " sec" end
GameTooltip_Hide = function() end
GameTooltip = mock.Frame("GameTooltip")
local tip = {}
GameTooltip.SetOwner = function(self, owner) self.owner, tip = owner, {} end
GameTooltip.IsOwned = function(self, f) return self.owner == f end
GameTooltip.ClearLines = function() tip = {} end
GameTooltip.AddLine = function(_, text) tip[#tip + 1] = text end
time = os.time
mock.templates.WowStyle1DropdownTemplate = function(f)
    f.SetupMenu = function() end
    f.GenerateMenu = function() end
end

-- Calls of the APIs that act, by name: only clicks may add to these.
local calls = {}
local function Call(name, ...) calls[#calls + 1] = { name, ... } end
local function Calls() return #calls end

-- 100 Copper Bar (AH 50c, 3 held), 202 Iron Mace, 900 Plans: Iron Mace (AH 50s).
local NAMES = { [100] = "Copper Bar", [201] = "Copper Mace", [202] = "Iron Mace", [900] = "Plans: Iron Mace" }
local HELD, BAGS = { [100] = 3 }, { [100] = 3 }
C_Item = {
    GetItemInfo = function(id)
        if not NAMES[id] then return nil end
        return NAMES[id], nil, nil, nil, nil, nil, nil, nil, nil, nil, 10, nil, nil, 0
    end,
    GetItemInfoInstant = function(id) return id, nil, nil, nil, 134400 end,
    GetItemCount = function(id, bank) return (bank and HELD or BAGS)[id] or 0 end,
}
C_TooltipInfo = {
    GetItemByID = function(id)
        return id == 900 and { lines = { { leftText = "Requires Blacksmithing (250)" } } }
    end,
}
local AH = { [100] = 50, [201] = 10000, [202] = 10000, [900] = 5000 }
local ironLearned, available = false, 0
C_TradeSkillUI = {
    GetBaseProfessionInfo = function() return { professionName = "Blacksmithing", skillLevel = 255, maxSkillLevel = 300 } end,
    GetChildProfessionInfo = function() end,
    GetAllRecipeIDs = function() return { 1, 2 } end,
    GetRecipeInfo = function(id)
        if id == 1 then
            return { name = "Copper Mace", learned = true, relativeDifficulty = 3, maxTrivialLevel = 200, numSkillUps = 1 }
        end
        return { name = "Iron Mace", learned = ironLearned, relativeDifficulty = ironLearned and 0 or nil,
            maxTrivialLevel = 300, numSkillUps = 1 }
    end,
    GetRecipeSchematic = function(id)
        return { outputItemID = 200 + id, reagentSlotSchematics = {
            { reagents = { { itemID = 100 } }, quantityRequired = 2 } } }
    end,
    -- As on Forever: the craftable count comes from GetCraftableCount; TradeSkillRecipeInfo has no numAvailable.
    GetCraftableCount = function(id) return id == 2 and available or 0 end,
    CraftRecipe = function(...) Call("CraftRecipe", ...) end,
}
GetMoney = function() return 5000 end
-- The auction house API (its events register at setup, so it exists before).
local results, itemResults = {}, {}
C_AuctionHouse = {
    MakeItemKey = function(id) return { itemID = id } end,
    SendSearchQuery = function(key) Call("SendSearchQuery", key.itemID) end,
    GetNumCommoditySearchResults = function() return #results end,
    GetCommoditySearchResultInfo = function(_, i) return results[i] end,
    StartCommoditiesPurchase = function(id, n) Call("StartCommoditiesPurchase", id, n) end,
    ConfirmCommoditiesPurchase = function(id, n) Call("ConfirmCommoditiesPurchase", id, n) end,
    GetNumItemSearchResults = function() return #itemResults end,
    GetItemSearchResultInfo = function(_, i) return itemResults[i] end,
    PlaceBid = function(id, amount) Call("PlaceBid", id, amount) end,
}

local printed = {}
local db = { global = { craftProfit = { enabled = true, route = true } },
    char = { craftProfit = { professions = {}, targets = { Blacksmithing = 270 } } }, factionrealm = {} }
ScarletUI = {
    Timed = function(_, _, fn) return fn end,
    db = db,
    GetWoWVersion = function() return "FOREVER" end,
    HasPriceSource = function() return true end,
    CanMakeShoppingList = function() return false end,
    BuyPrice = function(_, id) return AH[id] end,
    VendorPrice = function() end,
    AuctionPrice = function(_, id) return AH[id], 0 end,
    PriceItemID = function(_, name) for id, n in pairs(NAMES) do if n == name then return id end end end,
    IndexPriceItemNames = function() end,
    Print = function(_, text) printed[#printed + 1] = text end,
}
db.factionrealm.craftProfitPriced = { [100] = true } -- an old save's list, cleared at setup
mock.helpers()
dofile("Modules/CraftProfit.lua")
local Money = ScarletUI.CraftProfit.Money
ScarletUI:SetupCraftProfit()
assert(db.factionrealm.craftProfitPriced == nil)
book.Open()
mock.fire("TRADE_SKILL_SHOW")
book.Open()
mock.wait(1)

local list = book.List()
-- Clicks the tab that isn't selected: Level route or Profits.
local function OtherTab()
    local tab = list.tabs[db.global.craftProfit.route and 2 or 1]
    tab.scripts.OnClick(tab)
end
local button = list.next

-- Hovers the button: its tooltip's lines as one string. The button acts only when its tooltip names an action.
local function Hover()
    button.scripts.OnEnter(button)
    return table.concat(tip, "\n")
end
local function Click() button.scripts.OnClick(button) end
local function Enabled() return button.action.run ~= nil end
local function Has(text, find) return text:find(find, 1, true) ~= nil end
-- What the Next step bar shows, with no hover: the step in words, the small line, the
-- button's label, whether it can act, and the lit row's name (nil: no row lit).
button.SetEnabled = function(self, on) self.enabled = on end
local function Bar(say, hint, verb, enabled, row)
    local lit
    for _, r in ipairs(list.rows) do
        if r.shown and r.next.shown then
            assert(not lit, "one row lit")
            lit = r.name.text
        end
    end
    local got = ("%s | %s | %s | %s | %s"):format(list.say.text, list.hint.text, button.text, tostring(button.enabled), tostring(lit))
    local want = ("%s | %s | %s | %s | %s"):format(say, hint, verb, tostring(enabled), tostring(row))
    assert(got == want, "the bar shows\n  " .. got .. "\nnot\n  " .. want)
end

-- 1. In the bar at the top, in route mode only, with a tooltip saying what it does.
assert(button.parent == list.bar and list.bar.shown and button.shown)
local point, _, y = list.bar:GetPoint()
assert(point == "TOPLEFT" and y == -54, "right under the header strip")
for _, f in ipairs(mock.frames) do assert(f.text ~= "Next action", "the old button is gone") end
-- Both ends of each line anchor to the same height, or the two lines overlap.
assert(list.hint.points[1][1] == "TOPLEFT" and list.hint.points[2][1] == "TOPRIGHT", "the hint on the top line")
assert(list.say.points[1][1] == "BOTTOMLEFT" and list.say.points[2][1] == "BOTTOMRIGHT", "the step on the bottom line")
local text = Hover()
assert(Has(text, "Next step") and Has(text, "Does the next thing in the list for wherever you are"), text)

-- 5. Nothing to do here (the profession window shows, but Iron Mace isn't learned):
-- disabled, saying why and where to go.
assert(not Enabled())
assert(Has(text, "Iron Mace isn't learned yet") and Has(text, "Next: Buy Plans: Iron Mace at the auction house"), text)
Click()
assert(Calls() == 0)
Bar("Buy Plans: Iron Mace at the auction house", "Iron Mace isn't learned yet. Go to the auction house first", "Buy", false,
    "Learn Iron Mace")
mock.fire("TRADE_SKILL_CLOSE")
Bar("Buy Plans: Iron Mace at the auction house", "Go to the auction house first", "Buy", false, "Learn Iron Mace")
-- At the auction house that recipe item is what it searches for.
mock.fire("AUCTION_HOUSE_SHOW")
Bar("Buy Plans: Iron Mace at the auction house", "Search the auction house for Plans: Iron Mace (you need 1)", "Search", true,
    "Learn Iron Mace")
text = Hover()
assert(Enabled() and Has(text, "Click: Search the auction house for Plans: Iron Mace (you need 1)"), text)
mock.fire("AUCTION_HOUSE_CLOSED")
mock.wait(1)

-- 2. A trainer that teaches Iron Mace: one click learns it, once.
IsTradeskillTrainer = function() return true end
GetNumTrainerServices = function() return 2 end
local ironKind = "available"
GetTrainerServiceInfo = function(i) return i == 1 and "Copper Mace" or "Iron Mace", i == 1 and "used" or ironKind end
GetTrainerServiceSkillReq = function() return "Blacksmithing", 250, true end
GetTrainerServiceCost = function() return 2000 end
BuyTrainerService = function(i) Call("BuyTrainerService", i) end
mock.fire("TRAINER_SHOW")
mock.wait(1)
assert(Calls() == 0, "opening the trainer learns nothing")
Bar("Learn Iron Mace for " .. Money(2000), "", "Learn", true, "Learn Iron Mace")
text = Hover()
assert(Enabled() and Has(text, "Click: Learn Iron Mace for " .. Money(2000)), text)
Click()
assert(Calls() == 1 and calls[1][1] == "BuyTrainerService" and calls[1][2] == 2)
-- Too poor, or below its skill: disabled, saying so.
GetMoney = function() return 1000 end
mock.fire("PLAYER_MONEY")
Bar("Learn Iron Mace at your trainer", "You need " .. Money(2000) .. " to learn Iron Mace", "Learn", false, "Learn Iron Mace")
text = Hover()
assert(not Enabled() and Has(text, "You need " .. Money(2000) .. " to learn Iron Mace"), text)
-- The same with the profession window open too, as it is whenever the bar shows: the trainer's
-- reason, not the window's "isn't learned yet".
mock.fire("TRADE_SKILL_SHOW")
book.Open()
mock.wait(1)
Bar("Learn Iron Mace at your trainer", "You need " .. Money(2000) .. " to learn Iron Mace", "Learn", false, "Learn Iron Mace")
assert(Has(Hover(), "You need " .. Money(2000) .. " to learn Iron Mace"))
-- A trainer of something else is not the place: it still says where to go.
local service = GetTrainerServiceInfo
GetTrainerServiceInfo = function() return "Rough Stone Statue", "available" end
mock.fire("PLAYER_MONEY")
Bar("Learn Iron Mace at your trainer", "Iron Mace isn't learned yet. Go to your Blacksmithing trainer first", "Learn", false,
    "Learn Iron Mace")
GetTrainerServiceInfo = service
mock.fire("TRADE_SKILL_CLOSE")
GetMoney = function() return 5000 end
ironKind = "unavailable"
text = Hover()
assert(not Enabled() and Has(text, "Iron Mace needs skill 250"), text)
ironKind = "available"
-- 6. In combat it is disabled and a click does nothing.
mock.fire("PLAYER_REGEN_DISABLED") -- comes before the lockdown
Bar("Learn Iron Mace at your trainer", "Leave combat first", "Learn", false, "Learn Iron Mace")
mock.combat(true)
text = Hover()
assert(not Enabled() and Has(text, "Leave combat first"), text)
button.action = { text = "Learn Iron Mace for " .. Money(2000) } -- even with a stale tooltip
Click()
assert(Calls() == 1)
mock.combat(false)
mock.fire("PLAYER_REGEN_ENABLED")
-- A click acts only on the action its tooltip named.
button.action = { text = "something else" }
Click()
assert(Calls() == 1 and Enabled(), "a changed action is shown, not run")
IsTradeskillTrainer = function() return false end
mock.fire("TRAINER_CLOSED")
IsPlayerSpell = function(id) return id == 2 end -- learned there, before the profession window reads it again
mock.fire("BAG_UPDATE_DELAYED")
mock.wait(1)
Bar("Craft Iron Mace", "This client can't open recipes. Open Blacksmithing first", "Craft", false, "Iron Mace") -- 3 bars make one
BAGS[100], HELD[100] = 0, 0
mock.fire("BAG_UPDATE_DELAYED")
mock.wait(1)
Bar("Buy 30 Copper Bar at the auction house", "Go to the auction house first", "Buy", false, "Copper Bar")
BAGS[100], HELD[100] = 3, 3
mock.fire("BAG_UPDATE_DELAYED")
mock.wait(1)

-- 3. The auction house, commodities: search, then the price, then confirm, never past 27 bars or 50c each.
mock.fire("AUCTION_HOUSE_SHOW")
Bar("Buy 27 Copper Bar at the auction house", "Search the auction house for Copper Bar (you need 27)", "Search", true, "Copper Bar")
text = Hover()
assert(Enabled() and Has(text, "Click: Search the auction house for Copper Bar (you need 27)"), text)
Click()
assert(Calls() == 2 and calls[2][1] == "SendSearchQuery" and calls[2][2] == 100)
text = Hover()
assert(not Enabled() and Has(text, "Searching for Copper Bar..."), text)
Bar("Buy 27 Copper Bar at the auction house", "Searching for Copper Bar...", "Buy", false, "Copper Bar")
-- Dearer than the route's 50c: not bought.
results = { { unitPrice = 60, quantity = 100 } }
mock.fire("COMMODITY_SEARCH_RESULTS_UPDATED", 100)
text = Hover()
assert(not Enabled() and Has(text, "above the route's " .. Money(50) .. ": not buying"), text)
-- The cheapest listing (the player's own left out), up to what is needed.
results = { { unitPrice = 40, quantity = 12, numOwnerItems = 2 }, { unitPrice = 45, quantity = 500 } }
text = Hover()
assert(Enabled() and Has(text, "Click: Get the price of 10 Copper Bar"), text)
Bar("Buy 27 Copper Bar at the auction house", "Get the price of 10 Copper Bar (cheapest " .. Money(40) .. " each)", "Get price", true,
    "Copper Bar")
Click()
assert(Calls() == 3 and calls[3][1] == "StartCommoditiesPurchase" and calls[3][2] == 100 and calls[3][3] == 10)
text = Hover()
assert(not Enabled() and Has(text, "Getting the price"), text)
-- No price for it: it offers to ask again, and a price it didn't ask for is ignored.
mock.fire("COMMODITY_PRICE_UNAVAILABLE")
mock.fire("COMMODITY_PRICE_UPDATED", 40, 400)
text = Hover()
assert(Enabled() and Has(text, "Click: Get the price of 10 Copper Bar"), text)
-- Results for another item (Blizzard's window) end our search too.
mock.fire("COMMODITY_SEARCH_RESULTS_UPDATED", 555)
text = Hover()
assert(Has(text, "Click: Search the auction house for Copper Bar"), text)
Click()
mock.fire("COMMODITY_SEARCH_RESULTS_UPDATED", 100)
text = Hover()
assert(Enabled() and Has(text, "Click: Get the price of 10 Copper Bar"), text)
Click()
assert(calls[#calls][1] == "StartCommoditiesPurchase" and calls[#calls][3] == 10)
mock.fire("COMMODITY_PRICE_UPDATED", 60, 600) -- the price rose past the route's
text = Hover()
assert(not Enabled() and Has(text, "not buying"), text)
mock.fire("COMMODITY_PRICE_UPDATED", 40, 400)
text = Hover()
assert(Enabled() and Has(text, "Click: Confirm: buy 10 Copper Bar for " .. Money(400)), text)
Bar("Confirm: buy 10 Copper Bar for " .. Money(400), "", "Buy", true, "Copper Bar")
assert(Calls() == 5, "events never buy")
Click()
assert(Calls() == 6 and calls[6][1] == "ConfirmCommoditiesPurchase" and calls[6][3] == 10)
mock.fire("COMMODITY_PURCHASE_SUCCEEDED")
assert(Has(printed[#printed], "bought 10 Copper Bar for " .. Money(400)), printed[#printed])
-- The 10 bought wait in the mailbox: 17 still needed.
text = Hover()
assert(Enabled() and Has(text, "for Copper Bar (you need 17)"), text)
-- The shopping list (and so its Auctionator export) counts them as had too, at once
-- (3 in the bank, 10 in the mail): it used to ask for the 10 again until the mail was collected.
mock.wait(1)
local barRow
for _, row in ipairs(list.rows) do
    if row.shown and row.entry and row.entry.kind == "buy" and row.entry.buy.id == 100 then barRow = row end
end
assert(barRow and barRow.entry.buy.buy == 17 and barRow.cols[2].text == "have 13" and barRow.cols[3].text == "buy 17",
    barRow and (tostring(barRow.cols[2].text) .. " " .. barRow.entry.buy.buy))
-- A search whose results come as item listings: the cheapest one that holds no more than needed.
Click()
itemResults = {
    { auctionID = 7, quantity = 20, buyoutAmount = 600 }, -- 30c each, but more than needed
    { auctionID = 8, quantity = 5, buyoutAmount = 250 },
    { auctionID = 9, quantity = 5, buyoutAmount = 200 },
}
mock.fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 100 })
text = Hover()
assert(Enabled() and Has(text, "Click: Buy 5 Copper Bar for " .. Money(200)), text)
Bar("Buy 5 Copper Bar for " .. Money(200), "", "Buy", true, "Copper Bar")
Click()
assert(calls[#calls][1] == "PlaceBid" and calls[#calls][2] == 9 and calls[#calls][3] == 200)
mock.fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 9)
text = Hover()
assert(Has(text, "(you need 12)"), text)
BAGS[100] = 1 -- one bar in the bags, two in the bank
mock.fire("AUCTION_HOUSE_CLOSED")
mock.wait(1)
-- Elsewhere: the mailbox first, as the bars wait there.
text = Hover()
assert(not Enabled() and Has(text, "Next: Collect your auction house purchases from the mailbox"), text)
Bar("Collect your auction house purchases from the mailbox", "Go to a mailbox first", "Collect", false, "Copper Bar")

-- 4. Learned, with bars for 3 crafts in the bags: one click crafts 3 (the step wants about 15).
ironLearned, available, BAGS[100] = true, 3, 6
mock.fire("TRADE_SKILL_SHOW")
book.Open()
mock.wait(1)
local before = Calls()
Bar("Craft 3x Iron Mace", "", "Craft", true, "Iron Mace")
text = Hover()
assert(Enabled() and Has(text, "Click: Craft 3x Iron Mace"), text)
assert(Calls() == before)
Click()
assert(calls[#calls][1] == "CraftRecipe" and calls[#calls][2] == 2 and calls[#calls][3] == 3)
-- The client says none can be made though the bars are in the bags (a missing tool, say):
-- disabled, and the Next line doesn't send the player to the window already open.
available = 0
text = Hover()
assert(not Enabled() and Has(text, "You can't craft Iron Mace right now")
    and Has(text, "Next: Craft Iron Mace from the Blacksmithing window"), text)
-- A client without GetCraftableCount counts crafts from the bags: 6 bars make 3.
local count = C_TradeSkillUI.GetCraftableCount
C_TradeSkillUI.GetCraftableCount = nil
text = Hover()
assert(Enabled() and Has(text, "Click: Craft 3x Iron Mace"), text)
C_TradeSkillUI.GetCraftableCount = count
-- Window closed, on a client that can't open recipes: disabled, Next says to open it, and why.
mock.fire("TRADE_SKILL_CLOSE")
text = Hover()
assert(not Enabled() and Has(text, "Next: Craft Iron Mace") and Has(text, "Open Blacksmithing first")
    and Has(text, "This client can't open recipes"), text)
Bar("Craft Iron Mace", "This client can't open recipes. Open Blacksmithing first", "Craft", false, "Iron Mace")
-- Where the client can (Forever's C_TradeSkillUI.OpenRecipe): one click opens the window at
-- the step's recipe, loading Blizzard's professions UI first; the next click crafts.
local loads, page = 0, ProfessionsFrame
ProfessionsFrame = nil -- not loaded yet, as far as this click sees
ProfessionsFrame_LoadUI = function() loads = loads + 1 end
C_TradeSkillUI.OpenRecipe = function(id) Call("OpenRecipe", id) end
before = Calls()
text = Hover()
assert(Enabled() and Has(text, "Click: Open Blacksmithing at Iron Mace"), text)
Bar("Craft Iron Mace", "Open Blacksmithing at Iron Mace", "Open", true, "Iron Mace")
assert(Calls() == before, "hovering never acts")
-- In combat it doesn't open and says why.
mock.combat(true)
text = Hover()
assert(not Enabled() and Has(text, "Leave combat first"), text)
Click()
assert(Calls() == before)
mock.combat(false)
text = Hover()
Click()
assert(Calls() == before + 1 and calls[#calls][1] == "OpenRecipe" and calls[#calls][2] == 2 and loads == 1)
available = 3
mock.fire("TRADE_SKILL_SHOW")
book.Open()
mock.wait(1)
text = Hover()
assert(Enabled() and Has(text, "Click: Craft 3x Iron Mace"), text)
C_TradeSkillUI.OpenRecipe, ProfessionsFrame_LoadUI, ProfessionsFrame = nil, nil, page
-- No materials: disabled, the bars still in the mailbox.
available = 0
BAGS[100] = 1
text = Hover()
assert(not Enabled() and Has(text, "Iron Mace needs 2 Copper Bar in your bags"), text)
-- Bars a merchant sells: buy them there. Bars in the bank: take them out.
db.char.craftProfit.bought = nil
db.global.craftProfit.vendor = { [100] = 20 }
mock.fire("TRADE_SKILL_CLOSE")
HELD[100] = 1
mock.fire("BAG_UPDATE_DELAYED")
mock.wait(1)
Bar("Buy 29 Copper Bar from a merchant", "Go to a merchant who sells it and buy it there", "Buy", false, "Copper Bar")
HELD[100] = 6
mock.fire("BAG_UPDATE_DELAYED")
mock.wait(1)
Bar("Take Copper Bar out of your bank", "Go to your bank first", "Take", false, "Copper Bar")
db.global.craftProfit.vendor = nil
-- At the auction house with the profession window open: its reason for not buying, not the
-- window's "needs 2 Copper Bar in your bags", nor to go where the player is.
BAGS[100], HELD[100] = 0, 0
mock.fire("TRADE_SKILL_SHOW")
book.Open()
mock.fire("AUCTION_HOUSE_SHOW")
mock.fire("BAG_UPDATE_DELAYED")
mock.wait(1)
local buyBars = "Buy 30 Copper Bar at the auction house"
Bar(buyBars, "Search the auction house for Copper Bar (you need 30)", "Search", true, "Copper Bar")
Click()
results = { { unitPrice = 60, quantity = 100 } }
mock.fire("COMMODITY_SEARCH_RESULTS_UPDATED", 100)
Bar(buyBars, "The cheapest Copper Bar is " .. Money(60) .. " each, above the route's " .. Money(50) .. ": not buying", "Buy", false,
    "Copper Bar")
assert(Has(Hover(), "above the route's"))
results = {}
mock.fire("COMMODITY_SEARCH_RESULTS_UPDATED", 100)
Bar(buyBars, "No Copper Bar for sale right now", "Buy", false, "Copper Bar")
mock.fire("AUCTION_HOUSE_CLOSED")
mock.wait(1)
Bar(buyBars, "Iron Mace needs 2 Copper Bar in your bags. Go to the auction house first", "Buy", false, "Copper Bar")
mock.fire("TRADE_SKILL_CLOSE")
BAGS[100], HELD[100] = 1, 1
db.char.craftProfit.bought = { [100] = { n = 15, held = 1, time = time() } }
-- On the Profits tab the bar is hidden.
OtherTab()
mock.wait(1)
assert(not list.bar.shown and not button:IsVisible())
for _, row in ipairs(list.rows) do assert(not (row.shown and row.next.shown), "no row lit in the profit list") end
-- Bars used before the mail is collected still let the 15 bought count as arrived (list hidden or not).
book.Close()
HELD[100] = 1
mock.fire("BAG_UPDATE_DELAYED")
assert(db.char.craftProfit.bought[100])
HELD[100] = 16
mock.fire("BAG_UPDATE_DELAYED")
assert(db.char.craftProfit.bought[100] == nil)

-- 7. Copper Bar has no price and none is held: Iron Mace is left out, so the route
-- ends where it is, and Next says nothing is left, with no word about prices.
AH[100], HELD[100], BAGS[100] = nil, 0, 0
book.Open()
OtherTab() -- back to the route
mock.fire("BAG_UPDATE_DELAYED")
mock.wait(1)
assert(button:IsVisible())
text = Hover()
assert(not Enabled() and Has(text, "Next: Nothing left to do on this route"), text)
Bar("Nothing left to do on this route", "", "Done", false)
assert(not text:lower():find("price") and not text:lower():find("scan"), text)
for _, row in ipairs(list.rows) do
    local name = row.name and row.name.text or ""
    assert(not name:lower():find("price") and not name:lower():find("scan"), name)
end
assert(#mock.errors == 0, mock.errors[1])

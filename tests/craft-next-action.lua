-- Run from the addon root: python tools/run-tests.py
-- Craft Profit's Next step bar and its button (Modules/CraftProfit.lua) in a fake
-- Forever client: it sits over the list in Level route mode; at a trainer one
-- click learns the next recipe the route needs; at the profession window one click
-- crafts the next step; when the next step is buying at the auction house one click
-- makes the route's Auctionator shopping list, with it open or closed, and nothing is
-- ever searched or bought there; elsewhere it is disabled and says where to go. What
-- the player buys in Auctionator or the auction house window counts as in the mail.
-- Events never act, and nothing acts in combat.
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
-- The auction house API, for the player's own buying: Craft Profit may only watch it, so
-- any call of it that a player's purchase (Buying) didn't make is an error. Auction 8 is
-- the plans' listing.
local buying = false
local AUCTIONS = { [8] = { itemKey = { itemID = 900 } } }
C_AuctionHouse = setmetatable({
    ConfirmCommoditiesPurchase = function() assert(buying, "bought a commodity") end,
    PlaceBid = function() assert(buying, "placed a bid") end,
    GetAuctionInfoByID = function(id) return AUCTIONS[id] end,
}, { __index = function(_, name) error("Craft Profit asked the auction house: " .. name) end })
local function Buying(name, ...)
    buying = true
    C_AuctionHouse[name](...)
    buying = false
end

local printed = {}
local lists = true -- Auctionator's shopping lists can be written to
local db = { global = { craftProfit = { enabled = true, route = true } },
    char = { craftProfit = { professions = {}, targets = { Blacksmithing = 270 } } }, factionrealm = {} }
ScarletUI = {
    Timed = function(_, _, fn) return fn end,
    db = db,
    GetWoWVersion = function() return "FOREVER" end,
    HasPriceSource = function() return true end,
    CanMakeShoppingList = function() return lists end,
    MakeShoppingList = function(_, name, items) Call("MakeShoppingList", name, items) end,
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
local Money = ScarletUI.CraftProfit.Gold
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
local MAKE = "Make the Auctionator shopping list \"Scarlet UI: Blacksmithing\""
-- The list the last call made, as "item xcount" in order.
local function Made()
    local call = calls[#calls]
    assert(call[1] == "MakeShoppingList" and call[2] == "Scarlet UI: Blacksmithing", call[1])
    local items = {}
    for i, item in ipairs(call[3]) do items[i] = item.name .. " x" .. item.quantity end
    return table.concat(items, ", ")
end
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
assert(Has(text, "Next step") and Has(text, "Does the next thing in the list for where you are")
    and Has(text, "makes an Auctionator shopping list of what to buy at the auction house"), text)

-- 3. The next step is buying the plans at the auction house: the button makes the
-- shopping list, plans included, with the auction house closed or open.
assert(Enabled() and button.shown and Has(text, "Click: " .. MAKE), text)
Bar("Buy Plans: Iron Mace at the auction house", MAKE, "Make list", true, "Learn Iron Mace")
assert(Calls() == 0, "hovering makes nothing")
Click()
assert(Calls() == 1 and Made() == "Plans: Iron Mace x1, Copper Bar x27", Made())
local plans = calls[1][3][1]
assert(plans.maxPrice >= 5000 and plans.maxPrice < 5001, "at most the route's price")
assert(Has(printed[#printed], "made the Auctionator shopping list \"Scarlet UI: Blacksmithing\" (2 items)"), printed[#printed])
mock.fire("TRADE_SKILL_CLOSE")
Bar("Buy Plans: Iron Mace at the auction house", MAKE, "Make list", true, "Learn Iron Mace")
mock.fire("AUCTION_HOUSE_SHOW")
Bar("Buy Plans: Iron Mace at the auction house", MAKE, "Make list", true, "Learn Iron Mace")
assert(Calls() == 1, "opening the auction house makes nothing")
Click()
assert(Calls() == 2 and Made() == "Plans: Iron Mace x1, Copper Bar x27", Made())
-- The bottom right button makes the same list.
list.export.scripts.OnClick(list.export)
assert(Calls() == 3 and Made() == "Plans: Iron Mace x1, Copper Bar x27", Made())
-- The plans bought from their listing wait in the mail, off the list. While the player is at the
-- auction house the bars come first; away from it the mailbox does.
Buying("PlaceBid", 8, 5000)
mock.fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 7) -- another listing
assert(db.char.craftProfit.bought[900] == nil)
mock.fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 8)
mock.wait(1)
Bar("Buy 27 Copper Bar at the auction house", MAKE, "Make list", true, "Copper Bar")
mock.fire("AUCTION_HOUSE_CLOSED")
mock.wait(1)
Bar("Collect your auction house purchases from the mailbox", "Go to a mailbox first", "Collect", false, "Learn Iron Mace")
list.export.scripts.OnClick(list.export)
assert(Made() == "Copper Bar x27", Made())
db.char.craftProfit.bought = nil
mock.fire("AUCTION_HOUSE_CLOSED")
mock.wait(1)
calls = {}

-- Without Auctionator's lists: the bar says to buy it, with no button.
lists = false
mock.fire("PLAYER_REGEN_ENABLED") -- any event that looks at the bar again
assert(not button.shown, "no dead button")
Bar("Buy Plans: Iron Mace at the auction house", "Go to the auction house first", "Make list", false, "Learn Iron Mace")
Click()
assert(Calls() == 0)
mock.fire("AUCTION_HOUSE_SHOW")
Bar("Buy Plans: Iron Mace at the auction house", "Buy it in the auction house window", "Make list", false, "Learn Iron Mace")
assert(not button.shown)
mock.fire("PLAYER_REGEN_DISABLED")
assert(not button.shown and list.hint.text == "Leave combat first", "nor in combat")
mock.fire("PLAYER_REGEN_ENABLED")
lists = true
mock.fire("AUCTION_HOUSE_CLOSED")
mock.wait(1)
assert(button.shown and Enabled(), "back with Auctionator")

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
local PART = "Craft 1 of 15 Iron Mace" -- 3 bars make one
Bar(PART, "This client can't open recipes. Open Blacksmithing first. For the other 14: buy 27 Copper Bar", "Craft", false, "Iron Mace")
BAGS[100], HELD[100] = 0, 0
mock.fire("BAG_UPDATE_DELAYED")
mock.wait(1)
Bar("Buy 30 Copper Bar at the auction house", MAKE, "Make list", true, "Copper Bar")
local before = Calls()
Click()
assert(Calls() == before + 1 and Made() == "Copper Bar x30", Made()) -- the learned recipe's plans are off it
-- In combat: disabled.
mock.fire("PLAYER_REGEN_DISABLED")
Bar("Buy 30 Copper Bar at the auction house", "Leave combat first", "Make list", false, "Copper Bar")
mock.fire("PLAYER_REGEN_ENABLED")

-- The player buys 10 bars in Auctionator or the auction house window, which both confirm
-- a commodity purchase; only one that went through counts, and only once.
BAGS[100], HELD[100] = 1, 3 -- one bar in the bags, two in the bank
mock.fire("BAG_UPDATE_DELAYED")
mock.wait(1)
Buying("ConfirmCommoditiesPurchase", 100, 500)
mock.fire("COMMODITY_PURCHASE_FAILED")
Buying("ConfirmCommoditiesPurchase", 100, 10)
assert(not (db.char.craftProfit.bought or {})[100], "asked for, not bought yet")
mock.fire("COMMODITY_PURCHASE_SUCCEEDED")
mock.fire("COMMODITY_PURCHASE_SUCCEEDED")
-- The shopping list counts them as had at once (3 in bags and bank, 10 in the mail).
mock.wait(1)
local barRow
for _, row in ipairs(list.rows) do
    if row.shown and row.entry and row.entry.kind == "buy" and row.entry.buy.id == 100 then barRow = row end
end
assert(barRow and barRow.entry.buy.buy == 17 and barRow.cols[2].text == "have 13" and barRow.cols[3].text == "buy 17",
    barRow and (tostring(barRow.cols[2].text) .. " " .. barRow.entry.buy.buy))
-- The mailbox first, as the bars wait there; the bottom right button lists the rest.
text = Hover()
assert(not Enabled() and Has(text, "Next: Collect your auction house purchases from the mailbox"), text)
Bar("Collect your auction house purchases from the mailbox", "Go to a mailbox first", "Collect", false, "Copper Bar")
list.export.scripts.OnClick(list.export)
assert(Made() == "Copper Bar x17", Made())

-- 4. Learned, with bars for 3 crafts in the bags: one click crafts 3 (the step wants about 15).
ironLearned, available, BAGS[100] = true, 3, 6
mock.fire("TRADE_SKILL_SHOW")
book.Open()
mock.wait(1)
before = Calls()
Bar("Craft 3 of 15 Iron Mace", "For the other 12: collect 10 Copper Bar from the mailbox, buy 14 Copper Bar", "Craft", true, "Iron Mace")
text = Hover()
assert(Enabled() and Has(text, "Click: Craft 3 of 15 Iron Mace"), text)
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
assert(Enabled() and Has(text, "Click: Craft 3 of 15 Iron Mace"), text)
C_TradeSkillUI.GetCraftableCount = count
-- Window closed, on a client that can't open recipes: disabled, Next says to open it, and why.
mock.fire("TRADE_SKILL_CLOSE")
text = Hover()
assert(not Enabled() and Has(text, "Next: Craft 3 of 15 Iron Mace") and Has(text, "Open Blacksmithing first")
    and Has(text, "This client can't open recipes"), text)
local OTHERS = ". For the other 12: collect 10 Copper Bar from the mailbox, buy 14 Copper Bar"
Bar("Craft 3 of 15 Iron Mace", "This client can't open recipes. Open Blacksmithing first" .. OTHERS, "Craft", false, "Iron Mace")
-- Where the client can (Forever's C_TradeSkillUI.OpenRecipe): one click opens the window at
-- the step's recipe, loading Blizzard's professions UI first; the next click crafts.
local loads, page = 0, ProfessionsFrame
ProfessionsFrame = nil -- not loaded yet, as far as this click sees
ProfessionsFrame_LoadUI = function() loads = loads + 1 end
C_TradeSkillUI.OpenRecipe = function(id) Call("OpenRecipe", id) end
before = Calls()
text = Hover()
assert(Enabled() and Has(text, "Click: Open Blacksmithing at Iron Mace"), text)
Bar("Craft 3 of 15 Iron Mace", "Open Blacksmithing at Iron Mace" .. OTHERS, "Open", true, "Iron Mace")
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
assert(Enabled() and Has(text, "Click: Craft 3 of 15 Iron Mace"), text)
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
Bar("Buy 29 Copper Bar from a merchant", "Go to a merchant who sells it", "Buy", false, "Copper Bar")
HELD[100] = 6
mock.fire("BAG_UPDATE_DELAYED")
mock.wait(1)
Bar("Take Copper Bar out of your bank", "Go to your bank first", "Take", false, "Copper Bar")
db.global.craftProfit.vendor = nil
-- At the auction house with the profession window open, and after it closes: the list.
BAGS[100], HELD[100] = 0, 0
mock.fire("TRADE_SKILL_SHOW")
book.Open()
mock.fire("AUCTION_HOUSE_SHOW")
mock.fire("BAG_UPDATE_DELAYED")
mock.wait(1)
local buyBars = "Buy 30 Copper Bar at the auction house"
Bar(buyBars, MAKE, "Make list", true, "Copper Bar")
mock.fire("AUCTION_HOUSE_CLOSED")
mock.wait(1)
Bar(buyBars, MAKE, "Make list", true, "Copper Bar")
lists = false
mock.fire("PLAYER_REGEN_ENABLED")
Bar(buyBars, "Iron Mace needs 2 Copper Bar in your bags. Go to the auction house first", "Make list", false, "Copper Bar")
assert(not button.shown)
lists = true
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
-- ends where it is. Next says nothing is left; one row of the route says what would
-- let it go on, and nothing else mentions prices.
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
local notices = 0
for _, row in ipairs(list.rows) do
    local name = row:IsShown() and row.name and row.name.text or ""
    if name == "Stops at 255: Iron Mace needs a price" then notices, name = notices + 1, "" end
    assert(not name:lower():find("price") and not name:lower():find("scan"), name)
end
assert(notices == 1, notices)
assert(#mock.errors == 0, mock.errors[1])

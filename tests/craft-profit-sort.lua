-- Run from the addon root: python tools/run-tests.py
-- Craft Profit's list (Modules/CraftProfit.lua): the Return column (profit for
-- each copper spent) and the sortable headers. A header's first click sorts
-- Recipe A to Z, Cost lowest first and Value, Profit and Return highest first;
-- the second click reverses. Rows without a value go last either way, the
-- order holds through a refresh or rescan, and sorting never changes which
-- recipes are listed.
local mock = dofile("tests/mock.lua")
local function noop() end

ScarletUI = {
    Timed = function(_, _, fn) return fn end,
    db = { global = { craftProfit = { enabled = true, showAll = true } }, char = { craftProfit = { professions = {} } },
        factionrealm = {} },
}
dofile("Modules/CraftProfit.lua")
local CP = ScarletUI.CraftProfit

-- The ratio: the brief's 80s cost and 77s profit is 96%; a loss is negative;
-- no ratio for a zero or unknown cost or an unknown profit.
assert(CP.Return(7700, 8000) == 96.25)
assert(CP.Return(-120, 500) == -24)
assert(CP.Return(95, 0) == nil and CP.Return(nil, nil) == nil and CP.Return(nil, 100) == nil)

-- The list, through the /cp window. Each recipe takes one reagent (or none).
local buy = { [1] = 100, [2] = 1000, [3] = 500 }
local auction = { [11] = 200, [12] = 3000, [13] = 400, [14] = 1000, [15] = 100 }
local function Recipe(id, name, reagent)
    return { id = id, name = name, output = 10 + id, yield = 1, reagents = reagent and { { id = reagent, count = 1 } } or {} }
end
-- cost / value (auction * 0.95) / profit / return:
local recipes = {
    Recipe(1, "Anvil", 1),  -- 100 / 190 / 90 / 90%
    Recipe(2, "Bolt", 2),   -- 1000 / 2850 / 1850 / 185%
    Recipe(3, "Chain", 3),  -- 500 / 380 / -120 / -24%
    Recipe(4, "Dagger", 9), -- no price / 950 / no price / -
    Recipe(5, "Edge"),      -- 0 / 95 / 95 / -
}
ScarletUI.db.char.craftProfit.professions.Blacksmithing = { skill = 100, max = 150, time = 0, recipes = recipes }
ScarletUI.db.char.craftProfit.selected = "Blacksmithing"

function ScarletUI:GetWoWVersion() return "FOREVER" end
function ScarletUI:HasPriceSource() return true end
function ScarletUI:BuyPrice(id) return buy[id] end
function ScarletUI:AuctionPrice(id) return auction[id], auction[id] and 0 end -- read today
C_TradeSkillUI, Enum, UISpecialFrames, SlashCmdList = {}, {}, {}, {}
C_Item = { GetItemInfo = noop }
EventUtil = { ContinueOnAddOnLoaded = noop }
SecondsToTime = tostring
time = function() return 60 end
GameTooltip = mock.Frame("GameTooltip", "GameTooltip")
GameTooltip.SetOwner = function(self, owner) self.owner = owner end
GameTooltip_Hide = noop
mock.templates.WowStyle1DropdownTemplate = function(f) f.GenerateMenu, f.SetupMenu = noop, noop end
-- Builds finish in the frame they start, however busy the machine: this test reads rows
-- right after a redraw. (craft-profit-build.lua tests the spread over frames.)
CP.BUDGET = math.huge
ScarletUI:SetupCraftProfit()
local window, list, buttons = ScarletUICraftProfit, nil, nil
for _, f in ipairs(mock.frames) do
    if f.headers then list = f end
end
-- The client runs a shown frame's children's OnShow too; the mock doesn't.
local function Open()
    window:Show()
    list.scripts.OnShow(list)
end
for _, header in ipairs(list.headers) do
    header.arrow.SetTexCoord = function(self, ...) self.coords = { ... } end
end
SlashCmdList.SCARLETUICRAFTPROFIT()
list.scripts.OnShow(list)
assert(window.width == 600 and window:IsShown())

buttons = {}
for _, f in ipairs(mock.frames) do
    for i, header in ipairs(list.headers) do
        if f.kind == "Button" and f.points and f.points[1][2] == header then buttons[i] = f end
    end
end
assert(#buttons == 5)
local headerText = {}
for i, header in ipairs(list.headers) do
    headerText[i] = header.text
end
assert(table.concat(headerText, " ") == "Recipe Cost Value Profit Return")
-- Every column's text and header share a right edge.
for c = 1, 4 do
    assert(list.rows[1].cols[c].points[1][4] == list.headers[c + 1].points[1][4])
end

local function Order()
    local names = {}
    for _, row in ipairs(list.rows) do
        if row:IsShown() then names[#names + 1] = row.entry.name end
    end
    return table.concat(names, " ")
end
local function Click(i)
    buttons[i].scripts.OnClick(buttons[i])
    return Order()
end
-- The arrow shows only by the sorted header; up for lowest first.
local function Arrow(i, up)
    for j, header in ipairs(list.headers) do
        assert(header.arrow:IsShown() == (j == i), "arrow by header " .. j)
    end
    local coords = list.headers[i].arrow.coords
    assert((coords[3] == 1) == up and (coords[4] == 1) == not up)
end

-- Default: Profit, highest first.
assert(Order() == "Bolt Edge Anvil Chain Dagger")
Arrow(4, false)
local function Row(name)
    for _, row in ipairs(list.rows) do
        if row.entry.name == name then return row end
    end
end
-- Return text, coloured as Profit; a dash for no ratio.
local anvil, chain, edge, dagger = Row("Anvil"), Row("Chain"), Row("Edge"), Row("Dagger")
assert(anvil.cols[4].text == "90%" and anvil.cols[4].textColor[2] == 1 and anvil.cols[3].textColor[2] == 1)
assert(chain.cols[4].text == "-24%" and chain.cols[4].textColor[1] == 1 and chain.cols[4].textColor[2] == 0.3)
assert(edge.cols[4].text == "-" and edge.cols[4].textColor[1] == 0.6)
assert(dagger.cols[4].text == "-" and dagger.cols[3].text == "?")

-- Return: best ratio first, then reversed; no ratio last both ways.
assert(Click(5) == "Bolt Anvil Chain Dagger Edge")
Arrow(5, false)
assert(Click(5) == "Chain Anvil Bolt Dagger Edge")
Arrow(5, true)
-- The choice holds through a refresh, reopening and a rescan in another order.
mock.fire("GET_ITEM_INFO_RECEIVED")
mock.wait(1)
assert(Order() == "Chain Anvil Bolt Dagger Edge")
window:Hide()
Open()
assert(Order() == "Chain Anvil Bolt Dagger Edge")
local reversed = {}
for i = #recipes, 1, -1 do reversed[#reversed + 1] = recipes[i] end
ScarletUI.db.char.craftProfit.professions.Blacksmithing.recipes = reversed
mock.fire("AUCTION_HOUSE_CLOSED")
mock.wait(1)
assert(Order() == "Chain Anvil Bolt Dagger Edge")
-- Remembered in the saved settings, with Show all.
assert(ScarletUI.db.global.craftProfit.sortKey == "ret" and ScarletUI.db.global.craftProfit.sortAscending == true)

-- Cost: lowest first (zero counts), unknown last.
assert(Click(2) == "Edge Anvil Chain Bolt Dagger")
Arrow(2, true)
assert(Click(2) == "Bolt Chain Anvil Edge Dagger")
Arrow(2, false)
-- Value: highest first.
assert(Click(3) == "Bolt Dagger Chain Anvil Edge")
Arrow(3, false)
assert(Click(3) == "Edge Anvil Chain Dagger Bolt")
-- Recipe: A to Z.
assert(Click(1) == "Anvil Bolt Chain Dagger Edge")
Arrow(1, true)
assert(Click(1) == "Edge Dagger Chain Bolt Anvil")
Arrow(1, false)
-- Profit: highest first again, unknown last.
assert(Click(4) == "Bolt Edge Anvil Chain Dagger")
assert(Click(4) == "Chain Anvil Edge Bolt Dagger")

-- Sorting keeps Show all's filter: only the profitable three without it.
ScarletUI.db.global.craftProfit.showAll = false
mock.fire("AUCTION_HOUSE_CLOSED")
mock.wait(1)
assert(Order() == "Anvil Edge Bolt")
assert(Click(5) == "Bolt Anvil Edge")

-- The Return header explains itself.
buttons[5].scripts.OnEnter(buttons[5])
assert(GameTooltip.owner == buttons[5] and GameTooltip.text == "Profit for each copper spent")
assert(buttons[2].scripts.OnEnter == nil)
assert(#mock.errors == 0)

-- Price history (tests/craft-profit-history.lua has the rules). Bolt's product (12)
-- usually sells for about 300 and lists at 3000 today: valued at the usual price, marked,
-- and the tooltip says why. Materials keep today's price.
ScarletUI.db.factionrealm.craftProfitPrices[12] = { [-2] = 300, [-1] = 320 }
ScarletUI.db.global.craftProfit.showAll = true
mock.fire("AUCTION_HOUSE_CLOSED")
mock.wait(1)
local bolt = Row("Bolt")
assert(bolt.entry.value == 304 and bolt.entry.cost == 1000, bolt.entry.value) -- median 320 * 0.95
assert(bolt.cols[2].text:sub(1, 2) == "! " and bolt.cols[2].textColor[3] == 0)
local anvilRow = Row("Anvil")
assert(anvilRow.cols[2].text:sub(1, 1) ~= "!" and anvilRow.cols[2].textColor[3] == 1)
-- The tooltip: today's price, the usual one with its days, the reason; or no history yet.
local lines = {}
GameTooltip.AddLine = function(_, text) lines[#lines + 1] = text end
GameTooltip.AddDoubleLine = function(_, left, right) lines[#lines + 1] = left .. " = " .. right end
GameTooltip.Show = noop
bolt.scripts.OnEnter(bolt)
local text = table.concat(lines, "\n")
assert(text:find("AH price today = " .. CP.Money(3000), 1, true), text)
assert(text:find("Usual price (3 scan days) = " .. CP.Money(320), 1, true), text)
assert(text:find("over 3 times the usual", 1, true), text)
lines = {}
anvilRow.scripts.OnEnter(anvilRow)
assert(table.concat(lines, "\n"):find("No price history yet", 1, true))
-- Today's price was recorded under today's scan day (time() is 60 here: day 0).
assert(ScarletUI.db.factionrealm.craftProfitPrices[12][0] == 3000)
assert(#mock.errors == 0)

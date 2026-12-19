-- Run from the addon root: python tools/run-tests.py
-- Every caller of an incremental pass handles "not finished". The one pass
-- that tells its caller so is the price-name index, ScarletUI:IndexPriceItemNames
-- (Modules/Helpers.lua): false means it runs on in later frames and calls
-- onDone when it ends. Here the pass is still running when each caller asks,
-- and the caller must not act on a partial index: draw nothing it can't price
-- yet, then redraw once when the pass ends.
-- * Tooltips.lua IndexMissing, from the crate rows and the writ lines: below.
-- * CraftProfit.lua BuildRoute: tests/craft-profit-build.lua, whose stub pass
--   never ends by itself; the route redraws once when it ends with a name found.
-- * Tooltips.lua's login pass: nothing reads its result.
-- * Tooltips.lua IndexMissing's `now` call: runs the pass to its end, so it is finished.
-- A new call site fails the count below until it is handled and added here.
local mock = dofile("tests/mock.lua")

local function Count(path, pattern)
    local text = assert(io.open(path)):read("*a")
    local n = 0
    for line in text:gmatch("[^\n]+") do
        if line:find(pattern) and not line:find("^%s*%-%-") and not line:find("^%s*local function")
            and not line:find("^function") then
            n = n + 1
        end
    end
    return n
end
local SITES = { -- file = calls of IndexPriceItemNames
    ["Modules/Tooltips.lua"] = 3, -- login, IndexMissing's `now`, IndexMissing
    ["Modules/CraftProfit.lua"] = 1, -- BuildRoute
}
-- Every .lua file any client's TOC loads.
local TOC_FILES, seen = {}, {}
for _, id in ipairs(mock.CLIENTS) do
    for line in assert(io.open(mock.PROFILES[id].toc)):lines() do
        local file = line:match("^([%w\\/_%.]+%.lua)%s*$")
        file = file and file:gsub("\\", "/")
        if file and not seen[file] then
            seen[file] = true
            TOC_FILES[#TOC_FILES + 1] = file
        end
    end
end
assert(seen["Modules/Bag.lua"] and seen["Modules/CraftProfit.lua"], "read every TOC")
for _, file in ipairs(TOC_FILES) do
    local n = Count(file, ":IndexPriceItemNames%(")
    assert(n == (SITES[file] or 0), ("%s calls IndexPriceItemNames %d times, this test covers %d"):format(
        file, n, SITES[file] or 0))
end
assert(Count("Modules/Tooltips.lua", "IndexMissing%(") == 2, "a new IndexMissing caller: add it below")

-- Tooltips ------------------------------------------------------------------

GetMoneyString = function(copper) return copper .. "c" end
UnitRace, UnitFactionGroup = function() return "", "", 2 end, function() return "Horde" end
ITEM_QUALITY_COLORS = {}
Enum = Enum or {}
Enum.TooltipDataType = { Spell = 1, Macro = 2, Item = 3 }
local postCalls = {}
TooltipDataProcessor = { AddTooltipPostCall = function(kind, fn) postCalls[kind] = fn end }
GetServerTime = function() return 86400 * 20000 end
C_Item = { GetItemNameByID = function() end, GetItemInfo = function() end }
local prices = { [1] = 100, [3] = 50, [4] = 10 }
Auctionator = { Database = { db = {} }, API = { v1 = {
    GetVendorPriceByItemID = function() end,
    GetAuctionPriceByItemID = function(_, id) return prices[id] end,
    GetAuctionAgeByItemID = function(_, id) return prices[id] and 1 end,
    RegisterForDBUpdate = function() end,
} } }
ScarletUI = {
    db = { global = { crateFillCosts = true, writInfo = true } },
    Timed = mock.Timed,
    RegisterEventHandler = function() end,
}
dofile("Modules/Helpers.lua")
dofile("Modules/Writs.lua")
dofile("Modules/Tooltips.lua")

-- The pass: still running until Finish(), which names what it found and calls every onDone.
local named = { ["Vision Dust"] = 1 }
local waiting = {}
function ScarletUI:PriceItemID(name) return named[name] end
function ScarletUI:IndexPriceItemNames(onDone, now)
    assert(not now, "this tooltip can redraw: the pass must not be forced to its end")
    mock.count("index pass")
    waiting[#waiting + 1] = onDone
    return false
end
local function Finish(found)
    for name, id in pairs(found) do named[name] = id end
    local done = waiting
    waiting = {}
    for _, fn in ipairs(done) do if fn then fn() end end
end

local function Line(text)
    return { GetText = function() return text end, SetText = function(_, t) text = t end }
end
local shownID, lines, added = nil, 2, {}
GameTooltip = {
    NumLines = function() return lines end,
    IsForbidden = function() return false end,
    IsShown = function() return true end,
    GetItem = function() return "", "", shownID end,
    RefreshData = function() mock.count("redraw") end,
    AddDoubleLine = function(_, left, right) added[#added + 1] = left .. " = " .. right end,
}
ScarletUI:SetupItemPriceTooltips()
local Hover = postCalls[3]

-- A crate: one row's name is known, the other waits for the pass. Priced now,
-- the known row would be marked cheapest though the other is cheaper.
local CRATE, ROWS = 5000, "- 2 Vision Dust\n- 2 Small Radiant Shard"
local function ShowCrate()
    shownID, lines = CRATE, 2
    GameTooltipTextLeft1, GameTooltipTextLeft2 = Line("Waylaid Supplies"), Line(ROWS)
    Hover(GameTooltip, { id = CRATE })
    return GameTooltipTextLeft2:GetText()
end
-- Blizzard redraws a tooltip several times a hover: each redraw while the pass
-- runs draws nothing too, and the pass's end still redraws once (it redrew once
-- per earlier redraw before v1.50.1).
local cost = mock.measure(function()
    assert(ShowCrate() == ROWS, "a crate priced from an unfinished pass")
    assert(ShowCrate() == ROWS, "a crate cached from an unfinished pass")
    assert(ShowCrate() == ROWS, "a crate cached from an unfinished pass")
end)
assert(cost.fired["index pass"] >= 1 and cost.fired.redraw == 0)
cost = mock.measure(function() Finish({ ["Small Radiant Shard"] = 3 }) end)
assert(cost.fired.redraw == 1, "the pass ended: redrawn " .. cost.fired.redraw)
local priced = ShowCrate()
assert(priced == "- 2 Vision Dust\n    |cffffffff200c|r\n|cff20ff20- 2 Small Radiant Shard|r\n    |cffffffff100c|r", priced)

-- A writ whose requested item waits for the pass: shown now, it would say "No price".
local function ShowWrit()
    added, shownID, lines = {}, 264160, 2
    GameTooltipTextLeft1, GameTooltipTextLeft2 = Line("Craftsman's Writ"), Line("Journeyman")
    Hover(GameTooltip, { id = 264160 })
    return table.concat(added, "; ")
end
cost = mock.measure(function()
    assert(ShowWrit() == "", "a writ drawn from an unfinished pass")
    assert(ShowWrit() == "", "a writ drawn from an unfinished pass")
end)
assert(cost.fired["index pass"] >= 1 and cost.fired.redraw == 0)
cost = mock.measure(function() Finish({ ["Soul Pouch"] = 4 }) end)
assert(cost.fired.redraw == 1, "the pass ended: redrawn " .. cost.fired.redraw)
local writ = ShowWrit()
assert(writ:find("Soul Pouch = %d+c$"), writ)

-- A crate's rows on a tooltip without an item ID: waits the same way, without erroring.
local NO_ID_ROWS = "- 2 Vision Dust\n- 2 Thorium Bar"
local function ShowNoID()
    shownID, lines = nil, 2
    GameTooltipTextLeft1, GameTooltipTextLeft2 = Line("Supplies"), Line(NO_ID_ROWS)
    Hover(GameTooltip, {})
    return GameTooltipTextLeft2:GetText()
end
cost = mock.measure(function()
    assert(ShowNoID() == NO_ID_ROWS, "rows without an item ID priced from an unfinished pass")
    assert(ShowNoID() == NO_ID_ROWS, "rows without an item ID priced from an unfinished pass")
end)
assert(cost.fired["index pass"] >= 1 and cost.fired.redraw == 0)
cost = mock.measure(function() Finish({ ["Thorium Bar"] = 3 }) end)
assert(cost.fired.redraw == 1, "the pass ended: redrawn " .. cost.fired.redraw)
assert(#mock.errors == 0, mock.errors[1])

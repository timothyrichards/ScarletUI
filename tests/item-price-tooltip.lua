-- Run from the addon root: lua tests/item-price-tooltip.lua
-- The item price tooltip (Modules/Tooltips.lua, timed as "item price\n-- tooltip"): with a large Auctionator database, a first hover stays within a
-- few ms even when a crate row's name is unknown (the name index runs a
-- budgeted step, not a whole pass), the same item again costs under 1 ms, the
-- lines are the ones the tooltip always showed, and the cached results go
-- when prices can have changed (auction house closed, merchant, Auctionator's
-- database update, the day turning) or a setting is switched. Hover times and
-- redraws are read with mock.measure, on the real clock.
local mock = dofile("tests/mock.lua")

debugprofilestop = function() return os.clock() * 1000 end
GetMoneyString = function(copper) return copper .. "c" end
UnitRace, UnitFactionGroup = function() return "", "", 2 end, function() return "Horde" end
ITEM_QUALITY_COLORS = {}
Enum = Enum or {}
Enum.TooltipDataType = { Spell = 1, Macro = 2, Item = 3 }
local postCalls = {}
TooltipDataProcessor = { AddTooltipPostCall = function(kind, fn) postCalls[kind] = fn end }
local serverTime = 86400 * 20000
GetServerTime = function() return serverTime end

-- 60,000 IDs in the price database, of which the client has named 1 to 4.
-- The client's GetItemNameByID costs a few hundred ns; the format stands in
-- for that, so a whole index pass in a hover shows as the ~10 ms seen in game.
local itemNames = { "Vision Dust", "Greater Mystic Essence", "Small Radiant Shard", "Crafted Solid Shot" }
C_Item = { GetItemNameByID = function(id)
    local _ = ("item:%d:%d"):format(id, id) .. ("%d"):format(id)
    return itemNames[id]
end, GetItemInfo = function() end }
local database = {}
for id = 1, 60000 do database[tostring(id)] = {} end
local auctionPrices = { 100, 400, 9999, 10 }
local dbUpdate
Auctionator = { Database = { db = database }, API = { v1 = {
    GetVendorPriceByItemID = function(_, id) return id == 3 and 500 or nil end,
    GetAuctionPriceByItemID = function(_, id) return auctionPrices[id] end,
    GetAuctionAgeByItemID = function(_, id) return auctionPrices[id] and 2 end,
    RegisterForDBUpdate = function(_, fn) dbUpdate = fn end,
} } }

local handlers = {}
ScarletUI = {
    db = { global = { crateFillCosts = true, writInfo = true, spellCostPercent = true } },
    Timed = mock.Timed,
    RegisterEventHandler = function(_, event, fn)
        handlers[event] = handlers[event] or {}
        table.insert(handlers[event], fn)
    end,
}
local function Fire(event)
    for _, fn in ipairs(handlers[event] or {}) do fn(event) end
end
dofile("Modules/Helpers.lua")
dofile("Modules/Writs.lua")
dofile("Modules/Tooltips.lua")

local function Line(text)
    return { GetText = function() return text end, SetText = function(_, t) text = t end,
        IsShown = function() return true end }
end
local shownID, lines = nil, 3
local added = {}
GameTooltip = {
    NumLines = function() return lines end,
    IsForbidden = function() return false end,
    IsShown = function() return true end,
    GetItem = function() return "", "", shownID end,
    RefreshData = function() mock.count("redraw") end,
    AddDoubleLine = function(_, left, right) added[#added + 1] = left .. " = " .. right end,
}
GameTooltipTextLeft1 = Line("Waylaid Supplies")
ScarletUI:SetupItemPriceTooltips()
assert(dbUpdate, "registers for Auctionator's database updates")
local Hover = postCalls[3]

local CRATE = 5000
local function CrateTooltip(rows)
    shownID, lines = CRATE, 3
    GameTooltipTextLeft2 = Line("Use: Fill the crate:\n- 20 Vision Dust\n- 4 Greater Mystic Essence")
    GameTooltipTextLeft3 = Line(rows or "|cffffffff- 6 Small Radiant Shard|r")
end
-- A hover's time: the longest frame of the change.
local function Timed(fn) return mock.measure(fn).longest end
-- A hover, then the frames that follow it (where an index pass under way
-- carries on). Returns the hover's ms and the redraws.
local function HoverAndFrames(id)
    local cost = mock.measure(function()
        Hover(GameTooltip, { id = id })
        for _ = 1, 500 do mock.wait(0) end
    end)
    return cost.frames[1], cost.fired.redraw
end
local crateText = "Use: Fill the crate:\n- 20 Vision Dust\n    |cffffffff2000c|r\n"
    .. "|cff20ff20- 4 Greater Mystic Essence|r\n    |cffffffff1600c|r"
local shardText = "|cffffffff- 6 Small Radiant Shard|r\n    |cffffffff3000c|r"

-- 1. The login index (10 s after setup) has run; the shard's name only
-- loads afterwards. The first hover pays a budgeted index step, not a pass
-- over the ~60,000 unnamed IDs, and no row is priced from a partial index
-- (a cheapest mark without the shard could be wrong): the crate waits.
itemNames[3] = nil
mock.wait(10)
for _ = 1, 500 do mock.wait(0) end
itemNames[3] = "Small Radiant Shard"
CrateTooltip()
-- The pass finishes in later frames and redraws the tooltip once.
local Text2, Text3 = GameTooltipTextLeft2, GameTooltipTextLeft3
local ms, redraws = HoverAndFrames(CRATE)
assert(ms < 5, ("first hover took %.2f ms"):format(ms))
assert(redraws == 1, "redrawn " .. redraws)
assert(Text3:GetText() == "|cffffffff- 6 Small Radiant Shard|r")
assert(Text2:GetText() == "Use: Fill the crate:\n- 20 Vision Dust\n- 4 Greater Mystic Essence")
-- The redraw now prices.
CrateTooltip()
ms = Timed(function() Hover(GameTooltip, { id = CRATE }) end)
assert(ms < 5, ("first priced hover took %.2f ms"):format(ms))
assert(GameTooltipTextLeft2:GetText() == crateText, GameTooltipTextLeft2:GetText())
assert(GameTooltipTextLeft3:GetText() == shardText, GameTooltipTextLeft3:GetText())

-- 2. The same item again (Blizzard redraws it several times a hover): under 1 ms,
-- same lines; a post call on lines already decorated changes nothing.
-- os.clock is coarse, so this averages 200 hovers.
local REPEATS = 200
ms = Timed(function()
    for _ = 1, REPEATS do
        CrateTooltip()
        Hover(GameTooltip, { id = CRATE })
    end
end) / REPEATS
assert(ms < 1, ("repeat hover took %.3f ms"):format(ms))
assert(GameTooltipTextLeft2:GetText() == crateText and GameTooltipTextLeft3:GetText() == shardText)
Hover(GameTooltip, { id = CRATE })
assert(GameTooltipTextLeft2:GetText() == crateText and GameTooltipTextLeft3:GetText() == shardText)
-- An item with no crate rows: nothing added, also cheap the second time.
shownID, lines = 6000, 2
GameTooltipTextLeft2 = Line("Binds when picked up")
Hover(GameTooltip, { id = 6000 })
ms = Timed(function() Hover(GameTooltip, { id = 6000 }) end)
assert(ms < 1 and GameTooltipTextLeft2:GetText() == "Binds when picked up")

-- 3. Writs: reputation and the requested items' price; cached the same way.
local function Writ(id, thenFrames)
    added, shownID, lines = {}, id, 3
    GameTooltipTextLeft2, GameTooltipTextLeft3 = Line("Journeyman"), Line("A pending crafting order.")
    if thenFrames then
        local took, redrawn = HoverAndFrames(id)
        return table.concat(added, "; "), took, redrawn
    end
    local took = Timed(function() Hover(GameTooltip, { id = id }) end)
    return table.concat(added, "; "), took
end
local text, took = Writ(264037)
assert(text == "Durotar Supply and Logistics = +175; 200 Crafted Solid Shot = 2000c", text)
assert(took < 5)
text, took = Writ(264037)
assert(text == "Durotar Supply and Logistics = +175; 200 Crafted Solid Shot = 2000c" and took < 1, took)
-- A writ whose item is unknown costs a budgeted step, not a whole pass, and
-- adds nothing until the pass ends; then it is redrawn with "No price".
text, took, redraws = Writ(264160, true)
assert(text == "" and took < 5, text .. " " .. took)
assert(redraws == 1, "redrawn " .. redraws)
-- Missed by a finished pass: drawn at once; the next pass redraws only if it finds it.
text, took, redraws = Writ(264160, true)
assert(text == "Durotar Supply and Logistics = +300; Soul Pouch = No price" and took < 5, text .. " " .. took)
assert(redraws == 0, "redrawn " .. redraws)

-- A crate row whose item a finished pass cannot name: the other rows are
-- priced once that pass ends, as the whole pass in the hover did.
local MISSING_CRATE = 5001
local function MissingCrate()
    shownID, lines = MISSING_CRATE, 2
    GameTooltipTextLeft2 = Line("- 20 Vision Dust\n- 3 Unknown Ore")
end
MissingCrate()
Text2 = GameTooltipTextLeft2
_, redraws = HoverAndFrames(MISSING_CRATE)
assert(Text2:GetText() == "- 20 Vision Dust\n- 3 Unknown Ore")
assert(redraws == 1, "redrawn " .. redraws)
MissingCrate()
Text2 = GameTooltipTextLeft2
_, redraws = HoverAndFrames(MISSING_CRATE)
assert(Text2:GetText() == "|cff20ff20- 20 Vision Dust|r\n    |cffffffff2000c|r\n- 3 Unknown Ore", Text2:GetText())
assert(redraws == 0, "no redraw loop")

-- A tooltip that cannot redraw (OnTooltipSetItem clients, no RefreshData)
-- runs the whole pass in the hover, as before, and prices at once.
local refreshData = GameTooltip.RefreshData
GameTooltip.RefreshData = nil
itemNames[60000] = "Late Ore"
shownID, lines = 5002, 2
GameTooltipTextLeft2 = Line("- 20 Vision Dust\n- 2 Late Ore")
auctionPrices[60000] = 1
Hover(GameTooltip, { id = 5002 })
assert(GameTooltipTextLeft2:GetText() == "- 20 Vision Dust\n    |cffffffff2000c|r\n|cff20ff20- 2 Late Ore|r\n    |cffffffff2c|r",
    GameTooltipTextLeft2:GetText())
GameTooltip.RefreshData = refreshData

-- 4. New prices show only once they can have changed.
auctionPrices[1], auctionPrices[4] = 50, 20
CrateTooltip()
Hover(GameTooltip, { id = CRATE })
assert(GameTooltipTextLeft2:GetText() == crateText, "cached until prices change")
Fire("AUCTION_HOUSE_CLOSED")
CrateTooltip()
Hover(GameTooltip, { id = CRATE })
assert(GameTooltipTextLeft2:GetText() == "Use: Fill the crate:\n|cff20ff20- 20 Vision Dust|r\n    |cffffffff1000c|r\n"
    .. "- 4 Greater Mystic Essence\n    |cffffffff1600c|r", GameTooltipTextLeft2:GetText())
assert(Writ(264037) == "Durotar Supply and Logistics = +175; 200 Crafted Solid Shot = 4000c")
auctionPrices[4] = 30
assert(Writ(264037):find("= 4000c$"))
dbUpdate() -- Auctionator's scan while the auction house is still open
assert(Writ(264037):find("= 6000c$"))
auctionPrices[4] = 40
Fire("MERCHANT_CLOSED")
assert(Writ(264037):find("= 8000c$"))
auctionPrices[4] = 50
serverTime = serverTime + 86400 -- a new day
assert(Writ(264037):find("= 10000c$"))

-- 5. Settings are read on every hover.
ScarletUI.db.global.crateFillCosts = false
CrateTooltip()
Hover(GameTooltip, { id = CRATE })
assert(GameTooltipTextLeft2:GetText() == "Use: Fill the crate:\n- 20 Vision Dust\n- 4 Greater Mystic Essence")
ScarletUI.db.global.crateFillCosts = true
CrateTooltip()
Hover(GameTooltip, { id = CRATE })
assert(GameTooltipTextLeft2:GetText():find("1000c"))
ScarletUI.db.global.writInfo = false
assert(Writ(264037) == "")
ScarletUI.db.global.writInfo = true
assert(Writ(264037) ~= "")

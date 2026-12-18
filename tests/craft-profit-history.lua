-- Run from the addon root: python tools/run-tests.py
-- Craft Profit values a product from its own price history (Modules/CraftProfit.lua):
-- one scan's lowest listing can sit far above what the item sells for.
ScarletUI = { db = {} }
time = os.time
dofile("Modules/CraftProfit.lua")
local CP = ScarletUI.CraftProfit

-- No history: today's price, no marker.
local value, usual, days, spike = CP.Steady({}, 18)
assert(value == 18 and usual == nil and days == 0 and spike == false)
local history = {}
CP.Record(history, 100, 18)
value, usual, days, spike = CP.Steady(history, 18)
assert(value == 18 and usual == 18 and days == 1 and spike == false)
-- One day whose earlier scan saw less: that day's low caps today's read.
value, usual, days, spike = CP.Steady({ [100] = 5 }, 1800)
assert(value == 5 and usual == 5 and days == 1 and spike == true)

-- Rough Sharpening Stone: 4c and 10c, then a relist at 18s. Value stays at the median, marked.
history = {}
CP.Record(history, 1, 4)
CP.Record(history, 2, 10)
CP.Record(history, 3, 1800)
value, usual, days, spike = CP.Steady(history, 1800)
assert(value == 10 and usual == 10 and days == 3 and spike == true, value)
-- Two days: the lower middle, so a spike on the second day can't lift it.
value, usual = CP.Steady({ [1] = 4, [2] = 60 }, 60)
assert(value == 4 and usual == 4)

-- A drop counts at once.
history = { [1] = 500, [2] = 520, [3] = 480 }
CP.Record(history, 4, 200)
value, usual, days, spike = CP.Steady(history, 200)
assert(value == 200 and usual == 480 and days == 4 and spike == false)
-- A rise under three times the usual isn't marked (and the usual still caps it).
value, _, _, spike = CP.Steady({ [1] = 100, [2] = 110, [3] = 290 }, 290)
assert(value == 110 and spike == false)

-- One scan read at 6pm, at 9pm and after midnight files under one day, from an
-- age in days (Auctionator) or in seconds (BootyBayBroker); the next scan day is the next key.
local function At(day, hour) return os.time({ year = 2026, month = 12, day = day, hour = hour }) end
local scan = At(18, 14)
local key = CP.ScanDay(At(18, 18), 0)
assert(CP.ScanDay(At(18, 21), 0) == key and CP.ScanDay(At(19, 1), 1) == key)
for _, now in ipairs({ At(18, 18), At(18, 21), At(19, 1) }) do
    assert(CP.ScanDay(now, nil, now - scan) == key)
end
assert(CP.ScanDay(At(19, 1), 0) == key + 1 and CP.ScanDay(At(18, 18), nil) == nil)
history = { [key - 2] = 4, [key - 1] = 5 }
for _, read in ipairs({ { At(18, 18), 0 }, { At(18, 21), 0 }, { At(19, 1), 1 } }) do
    CP.Record(history, CP.ScanDay(read[1], read[2]), 1800)
end
value, usual, days, spike = CP.Steady(history, 1800)
assert(days == 3 and value == 5 and spike == true, value)

-- A day keeps its lowest price.
history = {}
CP.Record(history, 5, 30)
CP.Record(history, 5, 50)
CP.Record(history, 5, 20)
assert(history[5] == 20)

-- Only the latest HISTORY_DAYS scan days stay, whatever order they come in.
history = {}
for day = 20, 1, -1 do CP.Record(history, day, day) end
local kept = 0
for day in pairs(history) do
    kept = kept + 1
    assert(day > 20 - CP.HISTORY_DAYS, day)
end
assert(kept == CP.HISTORY_DAYS)

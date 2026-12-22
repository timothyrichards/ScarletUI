-- Run from the addon root: python tools/run-tests.py
-- Craft Profit's profession scan (Modules/CraftProfit.lua) runs a few ms a frame.
-- A fake clock charges each recipe read what it costs in game (about 0.035 ms:
-- 400 recipes took 11 to 14 ms in one go), and this checks, against v1.49.0:
-- * no frame of a scan runs over 5 ms, where v1.49.0's scan step took over 10;
-- * the scan saves the same recipes, costs and bounds as v1.49.0, recorded in
--   tests/fixtures/craft-profit-scan-v1.49.0.lua;
-- * the list refreshes once, when the scan ends (mock.measure counts both);
-- * closing the profession window or switching profession mid-scan stops it unsaved.
local mock = dofile("tests/mock.lua")

local NEW = assert(io.open("Modules/CraftProfit.lua")):read("*a")

local COUNT = 400
local clock, open
local probe

local book -- Load's profession window
local function Load(source)
    mock.reset()
    clock, open = 0, "Blacksmithing"
    probe = {}
    Enum = {}
    book = mock.professionsBook()
    SecondsToTime = function(s) return s .. " sec" end
    GameTooltip_Hide = function() end
    GameTooltip = mock.Frame("GameTooltip")
    time = function() return 1800000000 end
    debugprofilestop = function() clock = clock + 0.001 return clock end
    mock.templates.WowStyle1DropdownTemplate = function(f)
        f.SetupMenu = function() end
        f.GenerateMenu = function() clock = clock + 3 end -- a list build's first frame costs its budget
    end
    C_Item = { GetItemInfo = function(id) return "Item " .. id end, GetItemInfoInstant = function(id) return id end,
        GetItemCount = function() return 0 end }
    C_TradeSkillUI = {
        GetBaseProfessionInfo = function() return { professionName = open, skillLevel = 200, maxSkillLevel = 300 } end,
        GetChildProfessionInfo = function() end,
        GetAllRecipeIDs = function()
            local ids = {}
            for id = 1, COUNT do ids[id] = id end
            return ids
        end,
        GetRecipeInfo = function(id)
            clock = clock + 0.035
            local learned = id % 5 ~= 0
            return { name = open .. " " .. id, icon = id, learned = learned, numSkillUps = id % 3 == 0 and 2 or 1,
                relativeDifficulty = learned and id % 4 or nil, maxTrivialLevel = 150 + id % 150 }
        end,
        GetRecipeSchematic = function(id)
            clock = clock + 0.05
            local slots = {}
            for i = 1, id % 3 + 1 do
                slots[i] = { reagents = { { itemID = 1000 + (id * i) % 40 } }, quantityRequired = i }
            end
            return { outputItemID = 2000 + id, reagentSlotSchematics = slots, quantityMin = 1, quantityMax = id % 2 + 1 }
        end,
    }
    local db = { global = { craftProfit = { enabled = true } }, char = { craftProfit = { professions = {} } },
        factionrealm = {} }
    ScarletUI = {
        Timed = mock.Timed,
        db = db,
        GetWoWVersion = function() return "FOREVER" end,
        HasPriceSource = function() return true end,
        BuyPrice = function() return 10 end,
        VendorPrice = function() end,
        AuctionPrice = function() return 20 end,
        PriceItemID = function() end,
        IndexPriceItemNames = function() end,
    }
    mock.helpers()
    assert(loadstring(source, "CraftProfit.lua"))()
    ScarletUI:SetupCraftProfit()
    probe.db = db
end

local function Same(a, b, path)
    if type(a) ~= "table" or type(b) ~= "table" then
        assert(a == b, ("%s: %s ~= %s"):format(path, tostring(a), tostring(b)))
        return
    end
    for k, v in pairs(a) do Same(v, b[k], path .. "." .. tostring(k)) end
    for k in pairs(b) do assert(a[k] ~= nil, path .. "." .. tostring(k) .. " is new") end
end

local function Scan(event)
    return mock.measure(function()
        mock.fire(event)
        mock.wait(1)
    end)
end

local function Sum(list)
    local total = 0
    for _, v in ipairs(list) do total = total + v end
    return total
end

-- v1.49.0 read every recipe in one step: 34 ms for the first scan here, 14 ms for the
-- rescan with the schematics cached. What it saved after both:
local before = dofile("tests/fixtures/craft-profit-scan-v1.49.0.lua")

-- Now: every frame fits the budget, and the results are the same.
Load(NEW)
local cost = Scan("TRADE_SKILL_SHOW")
assert(cost.fired["Craft Profit scan"] > 3, cost.fired["Craft Profit scan"])
assert(cost.longest < 5, "a first-scan frame took " .. cost.longest .. " ms")
-- Nothing changed: no recipe is read again, though the list updates.
local realInfo, reads = C_TradeSkillUI.GetRecipeInfo, 0
C_TradeSkillUI.GetRecipeInfo = function(id) reads = reads + 1 return realInfo(id) end
Scan("TRADE_SKILL_LIST_UPDATE")
assert(reads == 0, reads .. " recipes read again though nothing changed")
-- A recipe may have changed: all of them are, over several frames.
mock.fire("SPELLS_CHANGED")
cost = Scan("TRADE_SKILL_LIST_UPDATE")
assert(reads == COUNT, reads)
assert(cost.fired["Craft Profit scan"] > 3, cost.fired["Craft Profit scan"])
assert(cost.longest < 5, "a rescan frame took " .. cost.longest .. " ms")
assert(Sum(cost.frames) > 10, "the harness should cost a rescan over 10 ms, got " .. Sum(cost.frames))
Same(before, probe.db.char.craftProfit, "craftProfit")

-- A real change (a skill-up) refreshes once, when the scan ends, not before.
book.Open()
mock.wait(1)
local Base = C_TradeSkillUI.GetBaseProfessionInfo
C_TradeSkillUI.GetBaseProfessionInfo = function()
    local info = Base()
    info.skillLevel = 201
    return info
end
cost = mock.measure(function()
    mock.fire("TRADE_SKILL_LIST_UPDATE")
    mock.fire("BAG_UPDATE_DELAYED")
    mock.wait(1)
end)
assert(cost.fired["Craft Profit refresh"] == 1, cost.fired["Craft Profit refresh"] .. " refreshes")
-- The list build that follows runs in its own frame, not in the scan's last one.
assert(cost.fired["Craft Profit scan"] > 3 and cost.longest < 5,
    "a frame with the list shown took " .. cost.longest .. " ms")
assert(probe.db.char.craftProfit.professions.Blacksmithing.skill == 201)

-- Runs the queued scan's first step only: the 0.3 s queue, not the frames after it.
-- A scan waits for a list build under way, so the opened page's ends first.
local function FirstStep()
    mock.wait(0.1)
    local After = C_Timer.After
    local later = {}
    C_Timer.After = function(delay, fn)
        if delay == 0 then later[#later + 1] = fn else After(delay, fn) end
    end
    mock.wait(0.31)
    C_Timer.After = After
    assert(#later > 0, "the scan ended in one step")
    return later
end

-- Closing the profession window mid-scan stops the scan: nothing saved, no error.
local saved = probe.db.char.craftProfit.professions.Blacksmithing
C_TradeSkillUI.GetBaseProfessionInfo = Base
mock.fire("TRADE_SKILL_LIST_UPDATE")
local later = FirstStep()
mock.fire("TRADE_SKILL_CLOSE")
C_TradeSkillUI.GetRecipeInfo = function() error("read recipes after the window closed") end
for _, fn in ipairs(later) do fn() end
mock.wait(1)
assert(probe.db.char.craftProfit.professions.Blacksmithing == saved, "a stopped scan saved")
assert(#mock.errors == 0, mock.errors[1])

-- Opening someone else's window of the same profession mid-scan stops the scan too.
C_TradeSkillUI.GetRecipeInfo = nil
Load(NEW)
mock.fire("TRADE_SKILL_SHOW")
book.Open()
local later3 = FirstStep()
C_TradeSkillUI.IsTradeSkillLinked = function() return true end
for _, fn in ipairs(later3) do fn() end
mock.wait(1)
assert(next(probe.db.char.craftProfit.professions) == nil, "a scan of a linked window saved")
assert(#mock.errors == 0, mock.errors[1])

-- A skill-up mid-scan (steady crafting) doesn't stop it: it saves the new skill, and as
-- the recipes before it were read at the old one, the next list update reads them all again.
C_TradeSkillUI.GetRecipeInfo = nil
Load(NEW)
mock.fire("TRADE_SKILL_SHOW")
book.Open()
local later4 = FirstStep()
local Info, OldBase, reads = C_TradeSkillUI.GetRecipeInfo, C_TradeSkillUI.GetBaseProfessionInfo, 0
C_TradeSkillUI.GetRecipeInfo = function(id) reads = reads + 1 return Info(id) end
C_TradeSkillUI.GetBaseProfessionInfo = function()
    local info = OldBase()
    info.skillLevel = 201
    return info
end
for _, fn in ipairs(later4) do fn() end
mock.wait(1)
assert(probe.db.char.craftProfit.professions.Blacksmithing.skill == 201, "a scan with a skill-up in it saved nothing")
assert(reads > 0 and reads < COUNT, reads .. " recipes read after the skill-up: not the same scan")
for _, expected in ipairs({ COUNT, 0 }) do
    reads = 0
    mock.fire("TRADE_SKILL_LIST_UPDATE")
    mock.wait(1)
    assert(reads == expected, reads .. " recipes read, not " .. expected)
end
assert(#mock.errors == 0, mock.errors[1])

-- Switching profession mid-scan stops the old scan without saving it under either name.
C_TradeSkillUI.GetRecipeInfo = nil
Load(NEW)
mock.fire("TRADE_SKILL_SHOW")
book.Open()
local later2 = FirstStep()
open = "Mining"
for _, fn in ipairs(later2) do fn() end
mock.wait(1)
assert(next(probe.db.char.craftProfit.professions) == nil, "the stale scan saved")
assert(#mock.errors == 0, mock.errors[1])

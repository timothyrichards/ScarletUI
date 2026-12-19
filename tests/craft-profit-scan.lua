-- Run from the addon root: python tools/run-tests.py
-- Craft Profit's profession scan (Modules/CraftProfit.lua) runs a few ms a frame.
-- A fake clock charges each recipe read what it costs in game (about 0.035 ms:
-- 400 recipes took 11 to 14 ms in one go), and this checks, against v1.49.0:
-- * no "Craft Profit scan" step runs over 5 ms, where v1.49.0's took over 10;
-- * the scan saves the same recipes, costs and bounds;
-- * the list refreshes once, when the scan ends;
-- * closing the profession window or switching profession mid-scan stops it unsaved.
local mock = dofile("tests/mock.lua")

local function GitShow(path)
    local pipe = assert(io.popen('git show v1.49.0:' .. path .. ' 2>&1'))
    local text = pipe:read("*a")
    pipe:close()
    assert(text:find("local CraftProfit = {}", 1, true), "git show v1.49.0 failed: " .. text:sub(1, 200))
    return text
end
local OLD = GitShow("Modules/CraftProfit.lua")
local NEW = assert(io.open("Modules/CraftProfit.lua")):read("*a")

local COUNT = 400
local clock, open
local probe

local function Load(source)
    mock.reset()
    clock, open = 0, "Blacksmithing"
    probe = { steps = {}, refreshes = 0 }
    UISpecialFrames, SlashCmdList, Enum = {}, {}, {}
    EventUtil = { ContinueOnAddOnLoaded = function() end }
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
        Timed = function(_, name, fn)
            return function(...)
                local start = clock
                local results = { fn(...) }
                if name == "Craft Profit scan" then probe.steps[#probe.steps + 1] = clock - start end
                if name == "Craft Profit refresh" then probe.refreshes = probe.refreshes + 1 end
                return unpack(results)
            end
        end,
        db = db,
        GetWoWVersion = function() return "FOREVER" end,
        HasPriceSource = function() return true end,
        BuyPrice = function() return 10 end,
        VendorPrice = function() end,
        AuctionPrice = function() return 20 end,
        PriceItemID = function() end,
        IndexPriceItemNames = function() end,
    }
    assert(loadstring(source, "CraftProfit.lua"))()
    ScarletUI:SetupCraftProfit()
    probe.db = db
end

local function Max(list)
    local most = 0
    for _, v in ipairs(list) do most = math.max(most, v) end
    return most
end

local function Same(a, b, path)
    if type(a) ~= "table" or type(b) ~= "table" then
        assert(a == b, ("%s: %s ~= %s"):format(path, tostring(a), tostring(b)))
        return
    end
    for k, v in pairs(a) do Same(v, b[k], path .. "." .. tostring(k)) end
    for k in pairs(b) do assert(a[k] ~= nil, path .. "." .. tostring(k) .. " is new") end
end

-- v1.49.0: one step reads every recipe. A first scan, then a rescan with the schematics cached.
Load(OLD)
mock.fire("TRADE_SKILL_SHOW")
mock.wait(1)
mock.fire("TRADE_SKILL_LIST_UPDATE")
mock.wait(1)
assert(#probe.steps == 2 and probe.steps[2] > 10, "the harness should cost a rescan over 10 ms, got " .. Max(probe.steps))
local before = probe.db.char.craftProfit

-- Now: every step fits the budget, and the results are the same.
Load(NEW)
mock.fire("TRADE_SKILL_SHOW")
mock.wait(1)
assert(#probe.steps > 3, #probe.steps)
assert(Max(probe.steps) < 5, "a first-scan step took " .. Max(probe.steps) .. " ms")
probe.steps = {}
mock.fire("TRADE_SKILL_LIST_UPDATE")
mock.wait(1)
assert(#probe.steps > 3, #probe.steps)
assert(Max(probe.steps) < 5, "a rescan step took " .. Max(probe.steps) .. " ms")
Same(before, probe.db.char.craftProfit, "craftProfit")

-- A real change (a skill-up) refreshes once, when the scan ends, not before.
ScarletUICraftProfit:Show()
mock.wait(1)
local Base = C_TradeSkillUI.GetBaseProfessionInfo
C_TradeSkillUI.GetBaseProfessionInfo = function()
    local info = Base()
    info.skillLevel = 201
    return info
end
local refreshes = probe.refreshes
probe.steps = {}
mock.fire("TRADE_SKILL_LIST_UPDATE")
mock.fire("BAG_UPDATE_DELAYED")
mock.wait(1)
assert(probe.refreshes == refreshes + 1, probe.refreshes - refreshes .. " refreshes")
-- The list build that follows runs in its own frame, not in the scan's last step.
assert(#probe.steps > 3 and Max(probe.steps) < 5, "a scan step with the list shown took " .. Max(probe.steps) .. " ms")
assert(probe.db.char.craftProfit.professions.Blacksmithing.skill == 201)

-- Runs the queued scan's first step only: the 0.3 s queue, not the frames after it.
local function FirstStep()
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
local later3 = FirstStep()
C_TradeSkillUI.IsTradeSkillLinked = function() return true end
for _, fn in ipairs(later3) do fn() end
mock.wait(1)
assert(next(probe.db.char.craftProfit.professions) == nil, "a scan of a linked window saved")
assert(#mock.errors == 0, mock.errors[1])

-- Switching profession mid-scan stops the old scan without saving it under either name.
C_TradeSkillUI.GetRecipeInfo = nil
Load(NEW)
mock.fire("TRADE_SKILL_SHOW")
local later2 = FirstStep()
open = "Mining"
for _, fn in ipairs(later2) do fn() end
mock.wait(1)
assert(next(probe.db.char.craftProfit.professions) == nil, "the stale scan saved")
assert(#mock.errors == 0, mock.errors[1])

-- Run from the addon root: python tools/run-tests.py
-- The slow handler timer (/sui perf, ScarletUI.lua and ScarletUI:RunSlice in
-- Modules/Helpers.lua) says where the time went: for a job spread over frames
-- (ScarletUI:Spread, and Craft Profit's scan and list) the longest stretch
-- between two pauses with what ran in it, and the memory it took; for every
-- slow handler whether the PC itself looks busy. One line per slow handler.
-- Off, it does no measuring at all.
local mock = dofile("tests/mock.lua")
local addon = dofile("tests/fixtures/addon.lua")(mock)
local function noop() end

-- The client's clock, moved on by `tick` at each look (so the timer's fixed test
-- loop takes that long) and by Work.
local clock, tick, looks = 0, 0.01, 0
local function Work(ms) clock = clock + ms end

mock.reset()
addon.Load("FOREVER", function()
    C_TradeSkillUI = {
        GetBaseProfessionInfo = function() return { professionName = "Tailoring", skillLevel = 10, maxSkillLevel = 75 } end,
        GetChildProfessionInfo = noop,
        GetAllRecipeIDs = function() return { 1, 2, 3 } end,
        GetRecipeInfo = function(id)
            if id == 2 then Work(40) end
            return { recipeID = id, name = "Robe " .. id, learned = true, relativeDifficulty = 0, maxTrivialLevel = 60 }
        end,
        GetRecipeSchematic = function(id) return { outputItemID = 10 + id, reagentSlotSchematics = {} } end,
    }
    Auctionator = { API = { v1 = { GetAuctionPriceByItemID = noop, GetAuctionAgeByItemID = noop, GetVendorPriceByItemID = noop } } }
    mock.professionsBook()
    mock.templates.WowStyle1DropdownTemplate = function(f) f.SetupMenu, f.GenerateMenu = noop, noop end
end)
debugprofilestop = function() looks = looks + 1 clock = clock + tick return clock end
local collected, stacks = 0, 0
local realCollect = collectgarbage
local memory = 5000
collectgarbage = function(what)
    if what == "count" then collected = collected + 1 return memory end
    return realCollect(what)
end
-- The client's stack text; Pause's own file comes first.
debugstack = function()
    stacks = stacks + 1
    return '[Interface/AddOns/ScarletUI/Modules/Helpers.lua]:401: in function <x>\n'
        .. '[Interface/AddOns/ScarletUI/Modules/BankCache.lua]:77: in function <y>\n'
end
local lines = {}
ScarletUI.Print = function(_, text) lines[#lines + 1] = text end
local function Only(what)
    assert(#lines == 1, what .. ": " .. #lines .. " lines, not one:\n" .. table.concat(lines, "\n"))
    return table.remove(lines)
end
local function Has(line, text) assert(line:find(text, 1, true), ("no '%s' in: %s"):format(text, line)) end

-- A job of ten steps, the sixth slow; `label` names it, else its source line does.
local function Job(slow, label)
    ScarletUI:Spread("test job", function()
        for i = 1, 10 do
            ScarletUI.Pause(nil, i == 6 and label or nil)
            Work(i == 6 and slow or 0.1)
            if i == 6 then memory = memory + 300 end
        end
    end)
    mock.wait(1)
end

-- Off: no line, no memory or stack read, and no more looks at the clock than the
-- budget itself needs: one as a slice starts and one a pause.
ScarletUI.slowLimit = nil
ScarletUI.lastSlice = nil
looks, collected, stacks = 0, 0, 0
local slices = 0
local realRun = ScarletUI.RunSlice
ScarletUI.RunSlice = function(...) slices = slices + 1 return realRun(...) end
Job(50, "slow step")
ScarletUI.RunSlice = realRun
assert(#lines == 0 and collected == 0 and stacks == 0 and ScarletUI.lastSlice == nil, "off: it measured")
assert(looks == slices + 10, ("off: %d looks at the clock for %d slices and 10 pauses"):format(looks, slices))

-- On, over the limit: one line with the labelled stretch, the memory, and a calm PC.
ScarletUI:TogglePerf("5")
Has(Only("switched on"), "Slow handler timer on")
Job(50, "slow step")
local line = Only("a labelled step")
Has(line, "slow: test job took 5")
Has(line, "Longest stretch without a pause: 50.0 ms, slow step. Memory +300 KB")
Has(line, "The PC doesn't look busy")
print(line)
-- Unlabelled: the source line of the pause that ended it. Memory that went down says why.
memory = 9000
ScarletUI:Spread("test job", function()
    Work(20)
    memory = 4000
    ScarletUI.Pause()
end)
line = Only("an unlabelled step")
Has(line, "20.0 ms, before BankCache.lua:77. Memory -5000 KB (Lua cleaned up)")
-- Under the limit: nothing.
Job(1, "slow step")
assert(#lines == 0, "a job in budget: " .. tostring(lines[1]))

-- The same with everything on the PC three times as slow: it says so.
tick = 0.03
Job(50, "slow step")
line = Only("a busy PC")
Has(line, "slow step")
Has(line, "The PC looks busy: a fixed test loop took 3.0x its usual time")
print(line)
-- A handler that runs no sliced job gets the PC's part only, not an older job's.
ScarletUI:Timed("plain handler", function() Work(9) end)()
line = Only("a plain handler")
Has(line, "slow: plain handler took 9")
Has(line, "The PC looks busy")
assert(not line:find("stretch"), line)
tick = 0.01

-- Craft Profit's own jobs name their step too.
mock.fire("TRADE_SKILL_SHOW")
mock.wait(5)
line = Only("Craft Profit's scan")
Has(line, "slow: Craft Profit scan took 4")
Has(line, "Longest stretch without a pause: 40.0 ms, recipe details")
print(line)

-- Off again: silent.
ScarletUI:TogglePerf()
Has(Only("switched off"), "Slow handler timer off")
Job(50, "slow step")
assert(#lines == 0)
print("PASS: the slow handler timer names the longest stretch, the memory and a busy PC, and measures nothing when off")

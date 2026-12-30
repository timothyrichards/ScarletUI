-- Run from the addon root: python tools/run-tests.py craft-route-step-tooltip
-- The tooltip of a crafting step in Craft Profit's Level route (Modules/CraftProfit.lua):
-- every line it shows, in order, for the owner's own example (Elixir of Wisdom, 144 to 150),
-- and what joins them only when it applies. The other tooltips that list materials share nothing
-- with it: "Craft first" and a tool to make read as they always did.
local mock = dofile("tests/mock.lua")
local WISDOM = 3171 -- yellow at 120, grey at 160, as in Blizzard's table
local ITEMS = { [785] = "Mageroyal", [2450] = "Briarthorn", [3371] = "Empty Vial", [3383] = "Elixir of Wisdom" }

local tip, list, book
-- o: auction (item = { copper each, days old }), sells (copper a vendor pays for the elixir),
-- yield, needs (GetRecipeRequirements' answer), held (item = count).
local function Load(o)
    mock.reset()
    Enum = {}
    book = mock.professionsBook()
    SecondsToTime = function(s) return s .. " sec" end
    GameTooltip_Hide = function() end
    GameTooltip = mock.Frame("GameTooltip")
    GameTooltip.SetOwner = function() tip = {} end
    GameTooltip.AddLine = function(_, text, r, g, b) tip[#tip + 1] = { text, r = r, g = g, b = b } end
    GameTooltip.AddDoubleLine = function(_, left, right) tip[#tip + 1] = { left .. " = " .. right } end
    time = function() return 1800000000 end
    mock.templates.WowStyle1DropdownTemplate = function(f)
        f.SetupMenu = function() end
        f.GenerateMenu = function() end
    end
    IsPlayerSpell = function() return false end
    local auction = { [785] = { 20, 0 }, [2450] = { 42, 0 }, [3383] = { 100, 0 } }
    for id, price in pairs(o.auction or {}) do auction[id] = price or nil end
    C_Item = {
        GetItemInfo = function(id)
            if not ITEMS[id] then return nil end
            return ITEMS[id], nil, 1, nil, nil, nil, nil, nil, nil, nil, id == 3383 and (o.sells or 100) or 1, nil, nil, 0
        end,
        GetItemInfoInstant = function(id) return id, nil, nil, nil, 134400 end,
        GetItemCount = function(id) return o.held and o.held[id] or 0 end,
    }
    C_TradeSkillUI = {
        GetBaseProfessionInfo = function() return { professionID = 171, professionName = "Alchemy", skillLevel = 144, maxSkillLevel = 150 } end,
        GetChildProfessionInfo = function() end,
        GetAllRecipeIDs = function() return { WISDOM } end,
        GetRecipeInfo = function()
            return { name = "Elixir of Wisdom", learned = true, relativeDifficulty = 1, maxTrivialLevel = 160, numSkillUps = 1 }
        end,
        GetRecipeSchematic = function()
            local slots = {}
            for i, need in ipairs({ { 785, 1 }, { 2450, 2 }, { 3371, 1 } }) do
                slots[i] = { reagents = { { itemID = need[1] } }, quantityRequired = need[2] }
            end
            return { outputItemID = 3383, quantityMin = o.yield or 1, quantityMax = o.yield or 1, reagentSlotSchematics = slots }
        end,
        GetRecipeRequirements = function() return o.needs or {} end,
        GetCraftableCount = function() return 0 end,
        CraftRecipe = function() end,
        OpenRecipe = function() end,
    }
    local function Vendor(id) return id == 3371 and 4 or nil end
    local function Auction(id) if auction[id] then return auction[id][1], auction[id][2] end end
    ScarletUI = {
        Timed = mock.Timed,
        db = { global = { craftProfit = { enabled = true, route = true } }, factionrealm = {},
            char = { craftProfit = { professions = {}, targets = { Alchemy = 150 } } } },
        GetWoWVersion = function() return "FOREVER" end,
        HasPriceSource = function() return true end,
        CanMakeShoppingList = function() return false end,
        BuyPrice = function(_, id) return Vendor(id) or (Auction(id)) end,
        VendorPrice = function(_, id) return Vendor(id) end,
        AuctionPrice = function(_, id) return Auction(id) end,
        PriceItemID = function() end,
        IndexPriceItemNames = function() return true end,
    }
    mock.helpers()
    dofile("Modules/CraftProfit.lua")
    local CP = ScarletUI.CraftProfit
    CP.BUDGET = math.huge
    CP.THRESHOLDS = { [WISDOM] = 120160 }
    ScarletUI:SetupCraftProfit()
    book.Open()
    mock.fire("TRADE_SKILL_SHOW")
    book.Open()
    mock.wait(1)
    list = book.List()
    assert(#mock.errors == 0, mock.errors[1])
end

-- The tooltip's lines without the coins' colours; an orange mark reads as [text].
local function Lines(row)
    row.scripts.OnEnter(row)
    local out = {}
    for i, line in ipairs(tip) do
        out[i] = line[1]:gsub("|cffff8040(.-)|r", "[%1]"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    end
    return out
end
local function Step()
    for _, row in ipairs(list.rows) do
        if row:IsShown() and row.entry and row.entry.kind == "step" then return row end
    end
    error("no step in the route")
end
local function Reads(what, row, expected)
    local got = Lines(row)
    assert(table.concat(got, "\n") == table.concat(expected, "\n"), what .. ", got:\n" .. table.concat(got, "\n"))
end
local function Has(text)
    for i, line in ipairs(Lines(Step())) do if line == text then return i end end
end
local function Says(text) assert(Has(text), text .. " missing in:\n" .. table.concat(Lines(Step()), "\n")) end

-- The owner's example: these seven lines (the name above them) and nothing else.
local PLAIN = {
    "Elixir of Wisdom",
    "Skill 144 to 150: about 19 crafts",
    "1 Mageroyal = 20c",
    "2 Briarthorn = 84c",
    "1 Empty Vial = 4c",
    "Sells to a vendor = 1s",
    "Click to open, right-click to leave out",
}
Load({})
Reads("the owner's example", Step(), PLAIN)
assert(tip[#tip].r == 0.6 and tip[#tip].g == 0.6 and tip[#tip].b == 0.6, "the click line is grey")

-- The other tooltips that list materials still say where each price comes from.
local step = Step()
local entry, recipe = step.entry, step.entry.step.recipe.recipe
step.entry = { kind = "craft", craft = { recipe = recipe, count = 2 } }
Reads("Craft first", step, {
    "Elixir of Wisdom",
    "Making it costs less than buying it. Its materials are on the shopping list.",
    "2 Mageroyal  AH today = costs 40c",
    "4 Briarthorn  AH today = costs 1s 68c",
    "2 Empty Vial  merchant = costs 8c",
    "Click to open this recipe",
})
step.entry = { kind = "tool", tool = { name = "Rod", recipe = recipe, input = { reagents = recipe.reagents } } }
Reads("a tool to make", step, {
    "Rod",
    "Elixir of Wisdom needs this tool, and you have none in your bags or bank. It isn't used up.",
    "Make one from:",
    "1 Mageroyal  AH today = costs 20c",
    "2 Briarthorn  AH today = costs 84c",
    "1 Empty Vial  merchant = costs 4c",
})
step.entry = entry

-- Auction: only when it pays more than the vendor's 1s after its 5% cut.
for _, case in ipairs({ { 105, false }, { 106, true } }) do -- 99.75c and 100.7c
    Load({ auction = { [3383] = { case[1], 0 } } })
    assert((Has("Sells at auction = 1s 1c") ~= nil) == case[2], "auction at " .. case[1])
    assert(#Lines(Step()) == (case[2] and 8 or 7), "nothing else at " .. case[1])
end
Load({ auction = { [3383] = false } })
Reads("no auction price", Step(), PLAIN)
Load({ auction = { [3383] = { 1000, 3 } } })
Says("Sells at auction  [old price] = 9s 50c")

-- More than one made: how many, and what they bring together.
Load({ yield = 2, auction = { [3383] = { 200, 0 } } })
Says("Makes 2, sold to a vendor = 2s")
Says("Makes 2, sold at auction = 3s 80c")

-- An old price, one whose day isn't known, and a material held that has none.
Load({ auction = { [785] = { 20, 3 }, [2450] = { 42 } } })
Says("1 Mageroyal  [old price] = 20c")
Says("2 Briarthorn  [price age unknown] = 84c")
Says("1 Empty Vial = 4c")
Load({ auction = { [785] = false }, held = { [785] = 100 } })
Says("1 Mageroyal = [price unknown]")

-- A cooldown, a tool and a station.
Load({ needs = { { name = "Alchemy Lab", type = 0, met = false }, { name = "Philosopher's Stone", type = 1, met = true } } })
ScarletUI.CraftProfit.COOLDOWNS = { [WISDOM] = 48 } -- once planned: the route would drop the recipe
Says("It has a 2-day cooldown.")
Says("Needs: Alchemy Lab, Philosopher's Stone")

-- Why it can't be opened, in place of the click that would.
Load({})
mock.combat(true)
Says("Can't open recipes in combat")
Says("Right-click to leave out")
assert(not Has(PLAIN[7]))
mock.combat(false)
Reads("the click again", Step(), PLAIN)
Step().entry.step.recipe.recipe.learned = false
Says("Not learned yet, so it can't open")
Says("Right-click to leave out")

-- Run from the addon root: python tools/run-tests.py
-- Craft Profit's level route (Modules/CraftProfit.lua) never learns a recipe the
-- player knows. The owner's case: Tailoring 198/225, target 230, Cheap route,
-- Black Mageweave Leggings known. The route read "Black Mageweave Leggings
-- 198-213", then "Learn Black Mageweave Leggings, trainer, at 170, 36s" (a trainer
-- record from 37 minutes before), then the leggings again 213-225, its fee in the
-- Recipes total. The game lists an unlearned twin of the recipe (another recipe
-- ID, same name) beside the known one; the scan saves it as unlearned, so it
-- survived a /reload, and the trainer record, matched by name, gave it a fee.
-- Also: a recipe learned since the last scan (saved as unlearned, IsPlayerSpell
-- knows it) gets no Learn row, and an unlearned recipe still gets its Learn row
-- just before its first craft.
local mock = dofile("tests/mock.lua")

local LEGGINGS, TWIN, PANTS, VEST = 12049, 912049, 12052, 12048
-- Yellow * 1000 + grey, as Forever's shipped table packs them. The twin's are
-- orange to 225, so a route that thinks it learnable picks it from 213; the pants
-- (learned at 225) are orange past that.
local THRESHOLDS = { [LEGGINGS] = 213230, [TWIN] = 225235, [PANTS] = 235250, [VEST] = 195205 }
local NAMES = { [4339] = "Bolt of Mageweave", [9999] = "Black Mageweave Leggings", [9998] = "Shadoweave Pants" }
local AH = { [4339] = 10000 }
local OUTPUT = { [LEGGINGS] = 9999, [TWIN] = 9999, [PANTS] = 9998, [VEST] = 9997 }

-- recipes: id -> learned, as the profession window lists them; spells: what IsPlayerSpell knows.
local function Load(db, recipes, spells)
    mock.reset()
    UISpecialFrames, SlashCmdList = {}, {}
    Enum = {}
    EventUtil = { ContinueOnAddOnLoaded = function() end }
    SecondsToTime = function(s) return s .. " sec" end
    GameTooltip_Hide = function() end
    GameTooltip = mock.Frame("GameTooltip")
    GameTooltip.SetOwner = function(self, owner) self.owner = owner end
    GameTooltip.IsOwned = function(self, f) return self.owner == f end
    GameTooltip.ClearLines = function() end
    GameTooltip.AddLine = function() end
    time = os.time
    mock.templates.WowStyle1DropdownTemplate = function(f)
        f.SetupMenu = function() end
        f.GenerateMenu = function() end
    end
    IsPlayerSpell = function(id) return spells[id] == true end
    C_Item = {
        GetItemInfo = function(id)
            if not NAMES[id] then return nil end
            return NAMES[id], nil, nil, nil, nil, nil, nil, nil, nil, nil, 10, nil, nil, 0
        end,
        GetItemInfoInstant = function(id) return id, nil, nil, nil, 134400 end,
        GetItemCount = function() return 0 end,
    }
    C_TooltipInfo = { GetItemByID = function() end }
    local ids = {}
    for id in pairs(recipes) do ids[#ids + 1] = id end
    table.sort(ids)
    C_TradeSkillUI = {
        GetBaseProfessionInfo = function() return { professionName = "Tailoring", skillLevel = 198, maxSkillLevel = 225 } end,
        GetChildProfessionInfo = function() end,
        GetAllRecipeIDs = function() return ids end,
        GetRecipeInfo = function(id)
            local name = id == PANTS and "Shadoweave Pants" or id == VEST and "Black Mageweave Vest" or "Black Mageweave Leggings"
            return { name = name, learned = recipes[id], relativeDifficulty = recipes[id] and 0 or nil,
                maxTrivialLevel = THRESHOLDS[id] % 1000, numSkillUps = 1 }
        end,
        GetRecipeSchematic = function(id)
            return { outputItemID = OUTPUT[id], reagentSlotSchematics = {
                { reagents = { { itemID = 4339 } }, quantityRequired = 1 } } }
        end,
        GetCraftableCount = function() return 0 end,
        GetRecipeSourceText = function() return "Trainer" end,
    }
    GetMoney = function() return 1000000 end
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
        Print = function() end,
    }
    dofile("Modules/CraftProfit.lua")
    local CP = ScarletUI.CraftProfit
    CP.BUDGET, CP.THRESHOLDS = math.huge, THRESHOLDS
    ScarletUI:SetupCraftProfit()
    ScarletUICraftProfit:Show()
    for _, f in ipairs(mock.frames) do
        if f.kind == "Frame" and f.parent == ScarletUICraftProfit and f.rows then return f, CP end
    end
end

-- The route's rows as the player sees them, top to bottom: "Learn X" / "X" / rank names.
local function Rows(list)
    local rows = {}
    for _, row in ipairs(list.rows) do
        if row:IsShown() and row.entry and row.entry.kind then rows[#rows + 1] = row.entry end
    end
    return rows
end

local function Check(list, what, wantPants)
    assert(#mock.errors == 0, mock.errors[1])
    local route = assert(list.route, what .. ": no route")
    local rows, learned, leggings, pantsLearnAt, pantsFirstStep = Rows(list), {}, 0, nil, nil
    for i, entry in ipairs(rows) do
        assert(entry.name ~= "Learn Black Mageweave Leggings", what .. ": row " .. i .. " learns the known leggings")
        if entry.kind == "learn" then learned[#learned + 1] = entry.input end
        if entry.kind == "step" and entry.recipe.name == "Black Mageweave Leggings" then leggings = leggings + 1 end
        if entry.name == "Learn Shadoweave Pants" then pantsLearnAt = i end
        if entry.kind == "step" and entry.recipe.name == "Shadoweave Pants" and not pantsFirstStep then pantsFirstStep = i end
    end
    assert(leggings > 0, what .. ": the route doesn't craft the known leggings")
    for _, input in ipairs(route.learn) do
        assert(input.recipe.name ~= "Black Mageweave Leggings", what .. ": route.learn has the leggings")
    end
    -- The Recipes total: the fees of the Learn rows and of the ranks, the leggings' 36s not among them.
    local fees = 0
    for _, input in ipairs(learned) do fees = fees + input.learnCost end
    for _, rank in ipairs(route.ranks or {}) do fees = fees + (rank.cost or 0) end
    assert(route.recipesCost == fees, ("%s: Recipes %d, fees %d"):format(what, route.recipesCost, fees))
    if wantPants then
        -- An unlearned recipe keeps its Learn row, just before its first craft.
        assert(pantsLearnAt and pantsFirstStep == pantsLearnAt + 1,
            ("%s: Learn Shadoweave Pants at row %s, first craft at %s"):format(what, tostring(pantsLearnAt), tostring(pantsFirstStep)))
    end
end

local function Db(learn)
    return { global = { craftProfit = { enabled = true, route = true, learn = learn } },
        char = { craftProfit = { professions = {}, targets = { Tailoring = 230 } } }, factionrealm = {} }
end
local seen = os.time() - 2252 -- 37 min 32 s ago
local function Trainer()
    return {
        ["Black Mageweave Leggings"] = { cost = 3600, skill = 170, time = seen, prof = "Tailoring" },
        ["Shadoweave Pants"] = { cost = 2000, skill = 225, time = seen, prof = "Tailoring" },
    }
end

-- 1. The owner's case at the profession window: the known leggings and their unlearned twin.
local db = Db(Trainer())
local recipes = { [LEGGINGS] = true, [TWIN] = false, [PANTS] = false }
local list = Load(db, recipes, { [LEGGINGS] = true })
mock.fire("TRADE_SKILL_SHOW")
mock.wait(1)
Check(list, "at the window", true)

-- 2. After a /reload: the saved scan (twin saved as unlearned) and the trainer record come back;
-- the route is drawn from them before the profession window opens again.
local saved = db.char.craftProfit.professions.Tailoring
assert(saved and #saved.recipes == 3, "the scan wasn't saved")
list = Load(db, recipes, { [LEGGINGS] = true })
mock.fire("BAG_UPDATE_DELAYED") -- any refresh draws the saved scan
mock.wait(1)
Check(list, "after reload", true)
-- The trainer's account-wide record stays for alts that haven't learned the recipe.
assert(db.global.craftProfit.learn["Black Mageweave Leggings"].cost == 3600)

-- 3. Learned at the trainer since the last scan, then a /reload: the save still says
-- unlearned, IsPlayerSpell knows it. No twin here; the vest (known) makes the scan count.
db = Db(Trainer())
list = Load(db, { [LEGGINGS] = false, [PANTS] = false, [VEST] = true }, {})
mock.fire("TRADE_SKILL_SHOW")
mock.wait(1)
for _, r in ipairs(db.char.craftProfit.professions.Tailoring.recipes) do
    if r.id == LEGGINGS then assert(r.learned == false) end
end
list = Load(db, { [LEGGINGS] = false, [PANTS] = false, [VEST] = true }, { [LEGGINGS] = true })
mock.fire("BAG_UPDATE_DELAYED")
mock.wait(1)
Check(list, "learned since the scan", false)

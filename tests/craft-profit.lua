-- Run from the addon root: lua tests/craft-profit.lua
-- Craft Profit's profession dropdown (Modules/CraftProfit.lua): the list
-- follows the profession window when it opens or switches profession, but a
-- rescan of the open profession (TRADE_SKILL_LIST_UPDATE fires on crafts,
-- skill-ups and bag changes) or a price refresh keeps the player's pick.
local mock = dofile("tests/mock.lua")
UISpecialFrames, SlashCmdList = {}, {}
Enum = {}
EventUtil = { ContinueOnAddOnLoaded = function() end } -- no profession window page here
C_Item = { GetItemInfo = function() end }
SecondsToTime = function(s) return s .. " sec" end
GameTooltip_Hide = function() end
time = os.time

-- The dropdown keeps its menu; Menu() returns { name = select function }.
mock.templates.WowStyle1DropdownTemplate = function(f)
    f.SetupMenu = function(self, generator) self.generator = generator end
    f.GenerateMenu = function() end
end
local dropdowns = {}
local function Menu()
    local options = {}
    dropdowns[1].generator(nil, { CreateRadio = function(_, name, _, select) options[name] = select end })
    return options
end

local open = "Mining" -- the profession the trade skill window has open
C_TradeSkillUI = {
    GetBaseProfessionInfo = function() return { professionName = open, skillLevel = 100, maxSkillLevel = 150 } end,
    GetChildProfessionInfo = function() end,
    GetAllRecipeIDs = function() return { 1 } end,
    GetRecipeInfo = function() return { name = open .. " recipe", learned = true } end,
    GetRecipeSchematic = function() return { reagentSlotSchematics = {}, outputItemID = 9 } end,
}

local db = { global = { craftProfit = { enabled = true } }, char = { craftProfit = { professions = {} } }, factionrealm = {} }
ScarletUI = {
    Timed = function(_, _, fn) return fn end,
    db = db,
    GetWoWVersion = function() return "FOREVER" end,
    HasPriceSource = function() return true end,
    BuyPrice = function() return 1 end,
    AuctionPrice = function() return 10 end,
}
dofile("Modules/CraftProfit.lua")
ScarletUI:SetupCraftProfit()
for _, f in ipairs(mock.frames) do
    if f.template == "WowStyle1DropdownTemplate" then dropdowns[#dropdowns + 1] = f end
end
ScarletUICraftProfit:Show()
local function Selected() return db.char.craftProfit.selected end
local function Event(event)
    mock.fire(event)
    mock.wait(1)
end

-- Opening a profession picks it.
Event("TRADE_SKILL_SHOW")
assert(Selected() == "Mining", Selected())
-- Switching the window to another profession picks that one, with or without TRADE_SKILL_SHOW.
open = "Blacksmithing"
Event("TRADE_SKILL_LIST_UPDATE")
assert(Selected() == "Blacksmithing", Selected())
open = "Mining"
Event("TRADE_SKILL_SHOW")
assert(Selected() == "Mining", Selected())

-- The player picks Blacksmithing while Mining stays open.
Menu().Blacksmithing()
assert(Selected() == "Blacksmithing")
-- Mining's list updates (a craft, a skill-up, a bag change) and prices arrive: the pick stays.
Event("TRADE_SKILL_LIST_UPDATE")
assert(Selected() == "Blacksmithing", "a rescan of the open profession re-picked " .. tostring(Selected()))
Event("GET_ITEM_INFO_RECEIVED")
Event("TRADE_SKILL_LIST_UPDATE")
assert(Selected() == "Blacksmithing", Selected())
assert(dropdowns[1].parent:IsVisible())
-- The rescan still refreshed Mining's data.
assert(db.char.craftProfit.professions.Mining.recipes[1].name == "Mining recipe")

-- Opening the window again picks the profession it opens.
Event("TRADE_SKILL_SHOW")
assert(Selected() == "Mining", Selected())

-- A pick made while the opened profession's recipes are still loading holds.
local GetAllRecipeIDs = C_TradeSkillUI.GetAllRecipeIDs
C_TradeSkillUI.GetAllRecipeIDs = function() return {} end
Event("TRADE_SKILL_SHOW")
Menu().Blacksmithing()
C_TradeSkillUI.GetAllRecipeIDs = GetAllRecipeIDs
Event("TRADE_SKILL_LIST_UPDATE")
assert(Selected() == "Blacksmithing", Selected())

-- Unlearning a profession drops it from the list, read from the live skill list
-- (Classic rows: name, isHeader, isExpanded).
local skills = { { "Professions", true, true }, { "Mining" }, { "Blacksmithing" }, { "Swords" } }
GetNumSkillLines = function() return #skills end
GetSkillLineInfo = function(i) return unpack(skills[i]) end
local function Options()
    local names = {}
    for name in pairs(Menu()) do names[#names + 1] = name end
    table.sort(names)
    return table.concat(names, ",")
end
Event("SKILL_LINES_CHANGED")
assert(Options() == "Blacksmithing,Mining", Options())
assert(Selected() == "Blacksmithing")
-- Blacksmithing, the pick, is unlearned: the list falls back to Mining, whose data stays.
local mining = db.char.craftProfit.professions.Mining
table.remove(skills, 3)
Event("SKILL_LINES_CHANGED")
assert(Options() == "Mining", Options())
assert(Selected() == "Mining", Selected())
assert(db.char.craftProfit.professions.Blacksmithing == nil)
assert(db.char.craftProfit.professions.Mining == mining, "a known profession's data went")
-- A collapsed header hides its skills: nothing is dropped then.
skills[1][3] = false
table.remove(skills, 2)
Event("SKILL_LINES_CHANGED")
assert(Options() == "Mining", Options())
-- A scan name the skill list never showed is kept (another spelling, not an unlearn).
skills = { { "Professions", true, true }, { "Swords" } }
db.char.craftProfit.professions.Smelting = { skill = 1, time = 0, recipes = {} }
Event("SKILL_LINES_CHANGED")
assert(Options() == "Smelting", Options())
assert(Selected() == "Smelting", Selected())
db.char.craftProfit.professions.Smelting = nil
ScarletUICraftProfit:Hide()
-- Relearning Blacksmithing: it's back once its window is opened.
skills[#skills + 1] = { "Blacksmithing" }
open = "Blacksmithing"
Event("TRADE_SKILL_SHOW")
ScarletUICraftProfit:Show()
mock.wait(1)
assert(Options() == "Blacksmithing", Options())
assert(Selected() == "Blacksmithing", Selected())
-- And unlearning it with the tab closed: opening the tab finds it gone (the
-- mock fires OnShow on the shown frame only, so the list is hidden and shown).
local list = dropdowns[1].parent
list:Hide()
skills[#skills] = nil
list:Show()
mock.wait(1)
assert(Options() == "", Options())
assert(Selected() == nil, Selected())
print("craft-profit ok")

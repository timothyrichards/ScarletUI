-- Run from the addon root: lua tests/craft-profit.lua
-- Craft Profit's profession dropdown (Modules/CraftProfit.lua): the list
-- follows the profession window when it opens or switches profession, but a
-- rescan of the open profession (TRADE_SKILL_LIST_UPDATE fires on crafts,
-- skill-ups and bag changes) or a price refresh keeps the player's pick.
local mock = dofile("tests/mock.lua")
Enum = {}
local book = mock.professionsBook()
C_Item = { GetItemInfo = function() end }
SecondsToTime = function(s) return s .. " sec" end
GameTooltip_Hide = function() end
time = os.time
-- Crafting profession spells by ID (the Classic skill list matches their names).
local spellNames = { [2259] = "Alchemy", [2018] = "Blacksmithing", [7411] = "Enchanting", [3908] = "Tailoring",
    [2550] = "Cooking", [2575] = "Mining" }
C_Spell = { GetSpellName = function(id) return spellNames[id] end }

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
mock.helpers()
dofile("Modules/CraftProfit.lua")
ScarletUI:SetupCraftProfit()
for _, f in ipairs(mock.frames) do
    if f.template == "WowStyle1DropdownTemplate" then dropdowns[#dropdowns + 1] = f end
end
book.Open()
local function Selected() return db.char.craftProfit.selected end
local function Event(event)
    mock.fire(event)
    if event == "TRADE_SKILL_SHOW" then book.Open() end -- the window opens on its own page: back to the tab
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
local profs = db.char.craftProfit.professions
local skills
local function Skills()
    skills = { { "Professions", true, true }, { "Mining" }, { "Blacksmithing" },
        { "Weapon Skills", true, true }, { "Swords" } }
end
Skills()
GetNumSkillLines = function() return #skills end
GetSkillLineInfo = function(i) return unpack(skills[i]) end
local function Options()
    local names = {}
    for name in pairs(Menu()) do names[#names + 1] = name end
    table.sort(names)
    return table.concat(names, ",")
end
local function Saved() return { skill = 1, time = 0, recipes = {} } end
-- Saved before this check existed and since unlearned (no flags): it goes on the first look.
profs.Tailoring = Saved()
Event("SKILL_LINES_CHANGED")
assert(Options() == "Blacksmithing,Mining", Options())
assert(Selected() == "Blacksmithing")
assert(profs.Mining.header == "Professions")
-- Blacksmithing, the pick, is unlearned with an unrelated header collapsed: the list
-- falls back to Mining, whose data stays.
local mining = profs.Mining
skills[4][3] = false
table.remove(skills, 3)
Event("SKILL_LINES_CHANGED")
assert(Options() == "Mining", Options())
assert(Selected() == "Mining", Selected())
assert(profs.Blacksmithing == nil)
assert(profs.Mining == mining, "a known profession's data went")
-- The Professions header collapsed hides Mining: it stays.
skills = { { "Professions", true, false }, { "Weapon Skills", true, true }, { "Swords" } }
Event("SKILL_LINES_CHANGED")
assert(Options() == "Mining", Options())
-- A list not loaded yet (no skills at all) drops nothing.
skills = {}
Event("SKILL_LINES_CHANGED")
assert(Options() == "Mining", Options())
-- A window name the lists never show (another spelling, not an unlearn) is kept.
-- (Blacksmithing, back in the lists, comes back unscanned.)
Skills()
open = "Smelting"
Event("TRADE_SKILL_SHOW")
assert(profs.Smelting.unlisted)
Event("SKILL_LINES_CHANGED")
assert(Options() == "Blacksmithing,Mining,Smelting", Options())
profs.Smelting = nil
-- GetProfessions clients (no skill list): its names count, an empty answer drops nothing.
local getNum, getInfo = GetNumSkillLines, GetSkillLineInfo
GetNumSkillLines, GetSkillLineInfo = nil, nil
local names = { "Mining", "Blacksmithing" }
GetProfessions = function() return unpack({ 1, 2 }, 1, #names) end
GetProfessionInfo = function(i) return names[i] end
profs.Blacksmithing = Saved()
Event("SKILL_LINES_CHANGED")
assert(Options() == "Blacksmithing,Mining", Options())
names = {}
Event("SKILL_LINES_CHANGED")
assert(Options() == "Blacksmithing,Mining", Options())
names = { "Mining" }
Event("SKILL_LINES_CHANGED")
assert(Options() == "Mining", Options())
GetProfessions, GetProfessionInfo = nil, nil
GetNumSkillLines, GetSkillLineInfo = getNum, getInfo
-- Relearning Blacksmithing with the tab closed: it's back once its window is opened.
book.Close()
open = "Blacksmithing"
mock.fire("TRADE_SKILL_SHOW")
mock.wait(1)
book.Open()
mock.wait(1)
assert(Options() == "Blacksmithing,Mining", Options())
assert(Selected() == "Blacksmithing", Selected())
-- Unlearning both with the tab closed: opening the tab finds them gone (the mock
-- fires OnShow on the shown frame only, so the list is hidden and shown).
local list = dropdowns[1].parent
list:Hide()
skills = { { "Weapon Skills", true, true }, { "Swords" } }
list:Show()
mock.wait(1)
assert(Options() == "", Options())
assert(Selected() == nil, Selected())

-- Learning a profession adds it at once, unscanned, with the tab open or closed;
-- skills that open no recipe window stay out. The pick stays unless there was none.
-- Classic rows: name, isHeader, isExpanded, rank, temp points, modifier, max rank.
-- Only a crafting spell's name counts, in any language: Herbalism (English or German) stays out.
skills = { { "Professions", true, true }, { "Tailoring", false, false, 1, 0, 0, 75 },
    { "Herbalism", false, false, 1, 0, 0, 75 }, { "Kraeuterkunde", false, false, 1, 0, 0, 75 },
    { "Weapon Skills", true, true }, { "Swords", false, false, 1, 0, 0, 5 } }
Event("SKILL_LINES_CHANGED")
assert(Options() == "Tailoring", Options())
assert(Selected() == "Tailoring", Selected()) -- none was picked before
assert(profs.Tailoring.skill == 1 and profs.Tailoring.max == 75 and not profs.Tailoring.time)
assert(list.status:GetText():find("not scanned"), list.status:GetText())
-- Tab open with a pick: Cooking (Secondary Skills) joins, Tailoring stays picked.
table.insert(skills, 4, { "Secondary Skills", true, true })
table.insert(skills, 5, { "Cooking", false, false, 1, 0, 0, 75 })
Event("SKILL_LINES_CHANGED")
assert(Options() == "Cooking,Tailoring", Options())
assert(Selected() == "Tailoring", Selected())
-- Tab closed: Alchemy is learned and is there when the tab opens.
list:Hide()
table.insert(skills, 2, { "Alchemy", false, false, 1, 0, 0, 75 })
Event("SKILL_LINES_CHANGED")
list:Show()
mock.wait(1)
assert(Options() == "Alchemy,Cooking,Tailoring", Options())
assert(Selected() == "Tailoring", Selected())
-- A skill-up changes nothing in the list.
skills[2][4] = 2
Event("SKILL_LINES_CHANGED")
assert(Options() == "Alchemy,Cooking,Tailoring", Options())
-- Opening Alchemy's window scans it in place of the unscanned entry.
open = "Alchemy"
Event("TRADE_SKILL_SHOW")
assert(profs.Alchemy.time and profs.Alchemy.recipes[1].name == "Alchemy recipe")
assert(Options() == "Alchemy,Cooking,Tailoring", Options())
-- Mining learned, its window spelled Smelting (the window's rank, 100/150): one entry, Smelting.
table.insert(skills, 2, { "Mining", false, false, 100, 0, 0, 150 })
Event("SKILL_LINES_CHANGED")
assert(Options() == "Alchemy,Cooking,Mining,Tailoring", Options())
open = "Smelting"
Event("TRADE_SKILL_SHOW")
assert(Options() == "Alchemy,Cooking,Smelting,Tailoring", Options())
Event("SKILL_LINES_CHANGED")
assert(Options() == "Alchemy,Cooking,Smelting,Tailoring", Options())
profs.Smelting = nil
table.remove(skills, 2)
-- GetProfessions clients: gathering skill lines stay out by skill line ID, whatever their name.
Menu().Tailoring()
GetNumSkillLines, GetSkillLineInfo = nil, nil
local learned = { { "Alchemy", 171 }, { "Tailoring", 197 }, { "Cooking", 185 }, { "Kraeuterkunde", 182 } }
GetProfessions = function() local t = {} for i in ipairs(learned) do t[i] = i end return unpack(t) end
GetProfessionInfo = function(i) return learned[i][1], nil, 1, 75, 0, 0, learned[i][2] end
Event("SKILL_LINES_CHANGED")
assert(Options() == "Alchemy,Cooking,Tailoring", Options())
table.insert(learned, { "Enchanting", 333 })
Event("SKILL_LINES_CHANGED")
assert(Options() == "Alchemy,Cooking,Enchanting,Tailoring", Options())
assert(Selected() == "Tailoring", Selected())
-- Dropping still works alongside: Cooking unlearned leaves the list.
table.remove(learned, 3)
Event("SKILL_LINES_CHANGED")
assert(Options() == "Alchemy,Enchanting,Tailoring", Options())
assert(Selected() == "Tailoring", Selected())
GetProfessions, GetProfessionInfo = nil, nil
print("craft-profit ok")

-- Run from the addon root: lua tests/consumable-macros.lua
-- SUI Food, Water, Health, Mana, Bandage and Elixir macros point at the best item in the bags.
local printed = {}
ScarletUI = { db = { global = { consumableMacros = true } } }
function ScarletUI:Print(text) printed[#printed + 1] = text end

-- Items: { name, subclass, required level, use text, conjured, First Aid }. Class 0 (Consumable).
local ITEMS = {
    [8079] = { "Conjured Crystal Water", 5, 55, "Use: Restores 4200 mana over 30 sec.", true },
    [18300] = { "Hyjal Nectar", 5, 55, "Use: Restores 4200 mana over 30 sec." },
    [8766] = { "Morning Glory Dew", 5, 45, "Use: Restores 2934 mana over 27 sec." },
    [1645] = { "Moonberry Juice", 5, 35, "Use: Restores 1992 mana over 27 sec." },
    [8932] = { "Alterac Swiss", 5, 45, "Use: Restores 2148 health over 27 sec. Must remain seated while eating." },
    [8950] = { "Homemade Cherry Pie", 5, 45, "Use: Restores 2148 health over 27 sec. Must remain seated while eating." },
    [4599] = { "Cured Ham Steak", 5, 35, "Use: Restores 1392 health over 27 sec. Must remain seated while eating." },
    [13546] = { "Bloodbelly Fish", 5, 25, "Use: Restores 1392 health over 27 sec. Must remain seated while eating." },
    [12218] = { "Monster Omelet", 5, 35, "Use: Restores 1392 health over 27 sec. If you spend at least 10 seconds eating you will become well fed and gain 12 Stamina and Spirit for 15 min." },
    [250066] = { "Forever Buff Food", 5, 45, "Use: Restores 2148 health over 30 sec." },
    -- More than a restore, without Well Fed: a Spirit drink, and an extra with no number.
    [18284] = { "Kreeg's Stout Beatdown", 5, 45, "Use: Restores 4410 mana over 30 sec. Also increases your Spirit by 25 for 15 min." },
    [90001] = { "Festive Pudding", 5, 45, "Use: Restores 2500 health over 30 sec. You will become festive." },
    [13446] = { "Major Healing Potion", 1, 45, "Use: Restores 1050 to 1750 health." },
    [3928] = { "Superior Healing Potion", 1, 35, "Use: Restores 700 to 900 health." },
    -- Healthstones say "life", not "health". 19012 stands in for another client
    -- language, whose text names neither word: its item ID still counts it.
    [9421] = { "Major Healthstone", 0, 48, "Use: Instantly restores 1200 life.", true },
    [19013] = { "Major Healthstone", 0, 48, "Use: Instantly restores 1,440 life.", true },
    [19012] = { "Major Healthstone", 0, 48, "Use: Stellt sofort 1.320 Lebenspunkte wieder her.", true },
    [13444] = { "Major Mana Potion", 1, 49, "Use: Restores 1350 to 2250 mana." },
    [8008] = { "Mana Ruby", 0, 48, "Use: Restores 1000 to 1200 mana.", true },
    [3825] = { "Elixir of Fortitude", 2, 25, "Use: Increases the player's maximum health by 120 for 1 hour." },
    -- Bandages (subclass 7), with the First Aid skill they ask for.
    [14530] = { "Heavy Runecloth Bandage", 7, 0, "Use: Heals 2000 damage over 8 sec.", nil, 225 },
    [14529] = { "Runecloth Bandage", 7, 0, "Use: Heals 1360 damage over 8 sec.", nil, 200 },
    [6450] = { "Silk Bandage", 7, 0, "Use: Heals 400 damage over 8 sec.", nil, 80 },
    [19066] = { "Warsong Gulch Runecloth Bandage", 7, 20, "Use: Heals 2008 damage over 8 sec.", nil, 225 },
    [63391] = { "Baradin's Wardens Bandage", 7, 0, "Use: Heals 35,000 damage over 8 sec.", nil, 500 },
    [6452] = { "Anti-Venom", 7, 0, "Use: Target is cured of poisons up to level 25.", nil, 80 },
    [6948] = { "Hearthstone", 0, 0, nil },
    -- Not heals: mana that costs health, and a heal that puts you to sleep.
    [12662] = { "Demonic Rune", 0, 40, "Use: Restores 900 to 1500 mana at the cost of 600 to 1000 health." },
    [20002] = { "Greater Dreamless Sleep Potion", 1, 47, "Use: Puts the imbiber in a dreamless sleep for 12 sec. During that time the imbiber heals 2100 health and 2100 mana." },
    -- Conjured, with a health and mana amount it only gives on resurrection.
    [16896] = { "Major Soulstone", 0, 48, "Use: Stores the friendly target's soul.  If the target dies while their soul is stored, they will be able to resurrect with 2200 health and 2800 mana.", true },
    -- Buffs, not heals.
    [20004] = { "Major Troll's Blood Potion", 1, 50, "Use: Regenerate 20 health every 5 sec for 1 hour." },
    [22837] = { "Heroic Potion", 1, 50, "Use: Increases Strength by 70 and temporarily increases health by 700 for 15 sec." },
}
local loading = {} -- item IDs whose data hasn't arrived
local bare = {} -- item IDs whose use line is only "Use:" (spell text loading)
C_Item = {
    GetItemInfoInstant = function(id) return id, nil, nil, nil, nil, ITEMS[id] and 0 or 15, ITEMS[id] and ITEMS[id][2] or 0 end,
    GetItemInfo = function(id)
        if loading[id] or not ITEMS[id] then return nil end
        return ITEMS[id][1], nil, nil, nil, ITEMS[id][3]
    end,
    -- An item's use spell: its own ID, named after the item unless ITEMS gives a name.
    GetItemSpell = function(id) if ITEMS[id] and ITEMS[id][4] then return ITEMS[id][7] or ITEMS[id][1], id end end,
}
C_TooltipInfo = { GetItemByID = function(id)
    local item = ITEMS[id]
    local lines = { { leftText = item[1] } }
    if item[5] then lines[#lines + 1] = { leftText = "Conjured Item" } end
    lines[#lines + 1] = { leftText = "Requires Level " .. item[3] }
    if item[6] then lines[#lines + 1] = { leftText = ("Requires First Aid (%d)"):format(item[6]) } end
    if item[4] then lines[#lines + 1] = { leftText = bare[id] and "Use: " or item[4] } end
    return { lines = lines }
end }
C_Spell = { GetSpellName = function(id) return id == 19705 and "Well Fed" or nil end }
ITEM_SPELL_TRIGGER_ONUSE, ITEM_CONJURED, HEALTH, MANA = "Use:", "Conjured Item", "Health", "Mana"
-- Reminders.lua's hand-kept Forever buff foods, whose text never says Well Fed.
ScarletUI.BuffFoodLevel = function(id) return id == 250066 and 45 or nil end

local bags = {} -- { [bag] = { { itemID, stackCount }, ... } }
NUM_BAG_SLOTS = 4
C_Container = {
    GetContainerNumSlots = function(bag) return bags[bag] and #bags[bag] or 0 end,
    GetContainerItemInfo = function(bag, slot)
        local s = bags[bag] and bags[bag][slot]
        return s and s[1] and { itemID = s[1], stackCount = s[2] } or nil
    end,
}
local level, combat = 50, false
UnitLevel = function() return level end
-- The Classic skill list: { name, header, expanded, rank }.
local skills = { { "Secondary Skills", true, true }, { "First Aid", false, nil, 210 } }
GetNumSkillLines = function() return #skills end
GetSkillLineInfo = function(i) return unpack(skills[i]) end
local mapID = 0
GetInstanceInfo = function() return "Somewhere", "none", 0, "", 5, 0, false, mapID end
InCombatLockdown = function() return combat end
-- In combat but not yet locked down: Forever may answer aura lookups with nil.
local affecting = false
UnitAffectingCombat = function() return combat or affecting end

-- Character macros.
-- General macros are indices 1-120, character macros 121 on; MAX_ACCOUNT_MACROS
-- stays unset like before the macro window loads.
local macros, mine, writes, slotsFree = {}, {}, 0, true -- general, character
local function Slot(i) if i > 120 then return mine, i - 120 end return macros, i end
GetMacroInfo = function(i)
    local list, at = Slot(i)
    return list[at] and list[at].name
end
local function Index(name)
    for i, m in ipairs(macros) do if m.name == name then return i end end
    return 0
end
GetMacroBody = function(i)
    local list, at = Slot(i)
    return list[at].body
end
EditMacro = function(i, name, icon, body)
    assert(not combat, "EditMacro in combat")
    writes = writes + 1
    local list, at = Slot(i)
    list[at] = { name = name, body = body }
end
DeleteMacro = function(i)
    assert(not combat, "DeleteMacro in combat")
    local list, at = Slot(i)
    assert(list[at], "DeleteMacro on an empty slot")
    table.remove(list, at)
end
GetNumMacros = function() return #macros, #mine end
CreateMacro = function(name, icon, body, perCharacter)
    assert(not combat, "CreateMacro in combat")
    assert(not perCharacter and icon, "not a general macro")
    if not slotsFree then error("CreateMacro(): Too many macros") end
    writes = writes + 1
    macros[#macros + 1] = { name = name, body = body }
    return #macros
end
local function Body(name) return macros[Index(name)].body end

local timers = {}
C_Timer = { After = function(_, f) timers[#timers + 1] = f end }
local function RunTimers()
    local due = timers
    timers = {}
    for _, f in ipairs(due) do f() end
end
local frame
CreateFrame = function()
    frame = { events = {} }
    function frame:RegisterEvent(e) self.events[e] = true end
    function frame:RegisterUnitEvent(e, unit) assert(unit == "player"); self.events[e] = true end
    function frame:SetScript(_, f) self.OnEvent = f end
    return frame
end
local function Fire(event, ...)
    assert(frame.events[event], event .. " not registered")
    frame.OnEvent(frame, event, ...)
end

-- Forever's secret values: SECRET stands for an aura the client won't show.
local SECRET = {}
issecretvalue = function(v) return v == SECRET end

dofile("Modules/ConsumableMacros.lua")
local M = ScarletUI.ConsumableMacros

-- The restore is the last number before the word: ranges give their top.
assert(M.Amount("Use: Restores 2148 health over 30 sec.", "Health") == 2148)
assert(M.Amount("Use: Restores 2148 health over 30 sec.", "Mana") == nil)
assert(M.Amount("Use: Restores 1050 to 1750 health.", "health") == 1750)
assert(M.Amount("Use: Restores 150,000 health and 87,500 mana over 20 sec.", "health") == 150000)
assert(M.Amount("Use: Restores 150,000 health and 87,500 mana over 20 sec.", "mana") == 87500)
assert(M.Amount("Use: Restores 1440 to 1760 mana and health.", "health") == 1760)
-- Healthstones restore "life"; a healthstone ID counts in any language.
assert(M.Health(ITEMS[19013][4], 19013) == 1440)
assert(M.Health("Use: Instantly restores 1440 life.", 1) == 1440)
assert(M.Health(ITEMS[19012][4], 19012) == 1320)
assert(M.Health(ITEMS[19012][4], 1) == 0)
assert(M.Health("Use: Instantly restores 25% of your health.", 5512) == 25)
assert(M.Health("Use: Schwups.", 5512) == 1)
assert(M.Health(ITEMS[13444][4], 13444) == 0)
-- A health price is no heal; the mana before it still counts.
assert(M.Amount(ITEMS[12662][4], "health") == nil and M.Amount(ITEMS[12662][4], "mana") == 1500)

-- Food and drink doing more than restore, in any client language: any number
-- besides the restores and one duration is an extra effect.
assert(not M.Extra("Restores 2148 health over 27 sec. Must remain seated while eating.", 2148, 0))
assert(not M.Extra("Restores 2148 health and 4410 mana over 30 sec.", 2148, 4410)) -- Conjured Manna Biscuit
assert(not M.Extra("Restores 1440 health and 1440 mana over 30 sec.", 1440, 1440))
assert(not M.Extra("Restores 4200 mana.", 0, 4200))
assert(M.Extra(" " .. ITEMS[12218][4]:sub(5), 1392, 0)) -- Well Fed
assert(M.Extra(" " .. ITEMS[18284][4]:sub(5), 0, 4410))
assert(M.Extra(" " .. ITEMS[90001][4]:sub(5), 2500, 0)) -- English words, no number
assert(not M.Extra(" Stellt im Verlauf von 27 Sek. 1.392 Gesundheit wieder her.", 1392, 0))
assert(M.Extra(" Stellt im Verlauf von 27 Sek. 1.392 Gesundheit wieder her. Wenn Ihr mindestens 10 Sek. mit Essen verbringt, werdet Ihr satt und erhaltet 12 Ausdauer und Willenskraft für 15 Min.", 1392, 0))
assert(M.Extra("在30秒内恢复1392点生命值。在进食10秒后获得12点耐力和精神，持续15分钟。", 1392, 0))

ScarletUI:SetupConsumableMacros()
ScarletUI:SetupConsumableMacros() -- a second setup builds nothing more
bags[0] = {
    { 8766, 20 }, { 1645, 5 }, { 8079, 20 }, { 18300, 10 }, -- drinks
    { 8932, 20 }, { 13546, 3 }, { 4599, 20 }, { 12218, 5 }, { 250066, 5 }, -- food
    { 13446, 5 }, { 3928, 5 }, { 9421, 1 }, { 13444, 5 }, { 8008, 1 }, -- combat
    { 3825, 1 }, { 14530, 20 }, { 6948, 1 }, { 12662, 5 }, { 20002, 5 }, {}, -- never used
    { 18284, 5 }, { 90001, 5 }, -- buff drink and food, never used
}

-- v1.15.0 left character macros; the character's own macros stay.
mine = {
    { name = "SUI Food", body = "old" }, { name = "Mine", body = "/dance" },
    { name = "SUI Mana", body = "old" }, { name = "SUI Water", body = "old" },
}

-- Nothing is written until macros have loaded after the first world entry.
Fire("BAG_UPDATE_DELAYED")
assert(#macros == 0)
Fire("PLAYER_ENTERING_WORLD")
assert(#macros == 0)
RunTimers()
-- Four general macros; the old character copies are gone.
assert(#macros == 4 and writes == 4)
assert(#mine == 1 and mine[1].name == "Mine", #mine)

-- Level 50: the level 55 drinks wait, so Morning Glory Dew beats Moonberry Juice.
assert(Body("SUI Water") == "#showtooltip\n/use item:8766", Body("SUI Water"))
-- Most health first. Buff food and drink (by its text or the Forever list) is never used,
-- though Kreeg's 4410 mana and the pudding's 2500 health beat the rest.
assert(Body("SUI Food") == "#showtooltip\n/use item:8932", Body("SUI Food"))
-- Health and Mana are stones and potions only; the conjured healthstone and mana gem come first.
assert(Body("SUI Health") == "#showtooltip\n/use item:9421", Body("SUI Health"))
assert(Body("SUI Mana") == "#showtooltip\n/use item:8008", Body("SUI Mana"))

-- Unchanged bags write nothing.
Fire("BAG_UPDATE_DELAYED")
assert(writes == 4)

-- Conjured first: at 55 Conjured Crystal Water beats Hyjal Nectar's same 4200.
-- PLAYER_LEVEL_UP brings the new level before UnitLevel has it.
Fire("PLAYER_LEVEL_UP", 55)
assert(Body("SUI Water") == "#showtooltip\n/use item:8079" and writes == 5) -- Water only

-- Changes in combat wait for it to end.
combat = true
bags[0][5] = {} -- Alterac Swiss eaten up
bags[0][12] = {} -- healthstone used
Fire("BAG_UPDATE_DELAYED")
assert(writes == 5)
combat = false
Fire("PLAYER_REGEN_ENABLED")
-- Level 25 Bloodbelly Fish ties level 35 Cured Ham Steak's 1392; the higher level wins.
assert(Body("SUI Food") == "#showtooltip\n/use item:4599", Body("SUI Food"))
assert(Body("SUI Health") == "#showtooltip\n/use item:13446", Body("SUI Health"))
-- Leaving combat with nothing pending writes nothing.
local before = writes
Fire("PLAYER_REGEN_ENABLED")
assert(writes == before)

-- Drink never stands in for a mana potion, nor a potion for food.
bags[0] = { { 13446, 1 }, { 1645, 1 } }
Fire("BAG_UPDATE_DELAYED")
assert(Body("SUI Health") == "#showtooltip\n/use item:13446")
assert(Body("SUI Water") == "#showtooltip\n/use item:1645")
assert(Body("SUI Mana") == '#showtooltip\n/run print("Scarlet UI: no mana potion or mana gem in your bags.")', Body("SUI Mana"))
assert(Body("SUI Food") == '#showtooltip\n/run print("Scarlet UI: no food in your bags.")')

-- An item still loading is looked at again shortly.
bags[0] = { { 8950, 1 } }
loading[8950] = true
Fire("BAG_UPDATE_DELAYED")
assert(Body("SUI Food"):find("no food") and #timers == 1)
Fire("BAG_UPDATE_DELAYED") -- no second timer while one waits
assert(#timers == 1)
loading[8950] = nil
RunTimers()
assert(Body("SUI Food") == "#showtooltip\n/use item:8950" and #timers == 0)

-- A conjured healthstone beats a potion restoring more, in any client language.
bags[0] = { { 13446, 5 }, { 19013, 1 } }
Fire("BAG_UPDATE_DELAYED")
assert(Body("SUI Health") == "#showtooltip\n/use item:19013", Body("SUI Health"))
bags[0] = { { 13446, 5 }, { 19012, 1 } }
Fire("BAG_UPDATE_DELAYED")
assert(Body("SUI Health") == "#showtooltip\n/use item:19012", Body("SUI Health"))

-- Runes and Dreamless Sleep are never used, even where they would restore the most.
bags[0] = { { 3928, 1 }, { 12662, 5 }, { 20002, 5 } }
Fire("BAG_UPDATE_DELAYED")
assert(Body("SUI Health") == "#showtooltip\n/use item:3928", Body("SUI Health"))
assert(Body("SUI Mana"):find("no mana potion or mana gem"), Body("SUI Mana"))

-- A Soulstone is no potion, though it is conjured and names health and mana;
-- nor are health buffs.
bags[0] = { { 3928, 1 }, { 13444, 1 }, { 16896, 1 }, { 20004, 5 }, { 22837, 5 } }
Fire("BAG_UPDATE_DELAYED")
assert(Body("SUI Health") == "#showtooltip\n/use item:3928", Body("SUI Health"))
assert(Body("SUI Mana") == "#showtooltip\n/use item:13444", Body("SUI Mana"))
bags[0] = { { 16896, 1 }, { 20004, 5 }, { 22837, 5 } }
Fire("BAG_UPDATE_DELAYED")
assert(Body("SUI Health"):find("no healthstone or healing potion"), Body("SUI Health"))
assert(Body("SUI Mana"):find("no mana potion or mana gem"), Body("SUI Mana"))

-- A use line still waiting for its spell's text is loading, not a non-heal.
bags[0] = { { 8952, 1 } }
ITEMS[8952] = { "Roasted Quail", 5, 45, "Use: Restores 2148 health over 27 sec. Must remain seated while eating." }
bare[8952] = true
Fire("BAG_UPDATE_DELAYED")
assert(Body("SUI Food"):find("no food") and #timers == 1)
bare[8952] = nil
RunTimers()
assert(Body("SUI Food") == "#showtooltip\n/use item:8952", Body("SUI Food"))
bags[0] = { { 8950, 1 } }
Fire("BAG_UPDATE_DELAYED")

-- A deleted macro comes back; with no free slot a chat line says so once, no error.
-- An old character copy is kept until the general one exists.
table.remove(macros, Index("SUI Water"))
mine[#mine + 1] = { name = "SUI Water", body = "old" }
slotsFree = false
Fire("BAG_UPDATE_DELAYED")
Fire("BAG_UPDATE_DELAYED")
assert(#printed == 1 and printed[1]:find("No free general macro slot for SUI Water", 1, true), printed[1])
assert(Index("SUI Water") == 0 and #mine == 2)
slotsFree = true
Fire("BAG_UPDATE_DELAYED")
assert(Body("SUI Water"):find("no drink") and #mine == 1)

-- The skill line a bandage asks for, in any client's word order.
assert(select(2, M.RequiredSkill("Requires First Aid (225)")) == 225)
assert(M.RequiredSkill("Requires Level 45") == nil)
ITEM_MIN_SKILL = "%2$d %1$s benötigt"
assert(M.RequiredSkill("225 Erste Hilfe benötigt") == "Erste Hilfe")
assert(select(2, M.RequiredSkill("225 Erste Hilfe benötigt")) == 225)
ITEM_MIN_SKILL = nil

-- SUI Bandage has its own switch: the bandage that heals the most that First
-- Aid allows, on yourself. A potion, a soulstone or an anti-venom is no bandage.
bags[0] = { { 14530, 5 }, { 14529, 5 }, { 6450, 5 }, { 6452, 5 }, { 13446, 5 }, { 16896, 1 }, { 63391, 5 } }
before = writes
Fire("BAG_UPDATE_DELAYED")
assert(Index("SUI Bandage") == 0) -- off by default
ScarletUI.db.global.bandageMacro = true
Fire("BAG_UPDATE_DELAYED")
assert(Body("SUI Bandage") == "#showtooltip\n/use [@player] item:14529", Body("SUI Bandage"))
assert(Body("SUI Health") == "#showtooltip\n/use item:13446", Body("SUI Health")) -- no bandage
-- A skill-up in combat waits for it to end.
before = writes
skills[2][4] = 225
combat = true
Fire("SKILL_LINES_CHANGED")
assert(writes == before)
combat = false
Fire("PLAYER_REGEN_ENABLED")
assert(Body("SUI Bandage") == "#showtooltip\n/use [@player] item:14530", Body("SUI Bandage"))
-- A Warsong Gulch bandage counts only inside Warsong Gulch.
bags[0][#bags[0] + 1] = { 19066, 5 }
Fire("BAG_UPDATE_DELAYED")
assert(Body("SUI Bandage") == "#showtooltip\n/use [@player] item:14530", Body("SUI Bandage"))
mapID = 489
Fire("PLAYER_ENTERING_WORLD")
assert(Body("SUI Bandage") == "#showtooltip\n/use [@player] item:19066", Body("SUI Bandage"))
mapID = 0
Fire("PLAYER_ENTERING_WORLD")
assert(Body("SUI Bandage") == "#showtooltip\n/use [@player] item:14530", Body("SUI Bandage"))
-- First Aid hidden under a collapsed header: the skill can't be told, so it
-- doesn't hold a bandage back.
skills = { { "Secondary Skills", true, false } }
skills[1][4] = nil
bags[0] = { { 6450, 5 }, { 14530, 1 } }
Fire("BAG_UPDATE_DELAYED")
assert(Body("SUI Bandage") == "#showtooltip\n/use [@player] item:14530", Body("SUI Bandage"))
-- No First Aid at all: no bandage works.
skills = { { "Secondary Skills", true, true }, { "Cooking", false, nil, 300 } }
Fire("BAG_UPDATE_DELAYED")
assert(Body("SUI Bandage") == '#showtooltip\n/run print("Scarlet UI: no bandage you can use in your bags.")', Body("SUI Bandage"))
-- Clients with GetProfessions (Mists) read First Aid there.
GetProfessions = function() return nil, nil, nil, nil, nil, 7 end
GetProfessionInfo = function(i) if i == 7 then return "First Aid", nil, 100 end end
Fire("BAG_UPDATE_DELAYED")
assert(Body("SUI Bandage") == "#showtooltip\n/use [@player] item:6450", Body("SUI Bandage"))
GetProfessions, GetProfessionInfo = nil, nil
-- Bandage on, the rest off: only SUI Bandage is kept up to date.
skills = { { "First Aid", false, nil, 300 } }
ScarletUI.db.global.consumableMacros = false
local food = Body("SUI Food")
Fire("BAG_UPDATE_DELAYED")
assert(Body("SUI Bandage") == "#showtooltip\n/use [@player] item:14530" and Body("SUI Food") == food)
ScarletUI.db.global.bandageMacro = false
ScarletUI.db.global.consumableMacros = true
bags[0] = { { 8950, 1 } }
Fire("BAG_UPDATE_DELAYED")

-- Off: macros are left as they are.
ScarletUI.db.global.consumableMacros = false
bags[0] = {}
before = writes
Fire("BAG_UPDATE_DELAYED")
assert(writes == before and Body("SUI Food") == "#showtooltip\n/use item:8950")

-- SUI Elixir: each press drinks the next elixir or flask whose buff is not up.
-- Elixirs (subclass 2) and flasks (3); a use spell has the item's ID, and its
-- name (7th field) the item's unless given.
ITEMS[13510] = { "Flask of the Titans", 3, 50, "Use: Increases the player's maximum health by 400 for 2 hours." }
ITEMS[13452] = { "Elixir of the Mongoose", 2, 46, "Use: Increases Agility by 25 and chance to get a critical hit by 2% for 1 hour." }
ITEMS[13447] = { "Elixir of the Sages", 2, 44, "Use: Increases Intellect and Spirit by 18 for 1 hour." }
-- Weaker, with the same buff (its spell shares the name).
ITEMS[250101] = { "Lesser Elixir of the Sages", 2, 30, "Use: Increases Intellect and Spirit by 10 for 1 hour.", nil, nil, "Elixir of the Sages" }
-- Forever's new ones, known by subclass alone; Holy Power is above level 55.
ITEMS[250102] = { "Elixir of the Grizzly", 2, 40, "Use: Increases Stamina by 20 for 1 hour." }
ITEMS[250103] = { "Elixir of Holy Power", 2, 60, "Use: Increases healing by 60 for 1 hour." }
-- No elixirs: a scroll (subclass 4) and a potion.
ITEMS[10307] = { "Scroll of Stamina IV", 4, 40, "Use: Increases the target's Stamina by 15 for 30 min." }
local auras = {} -- [spell ID] = spell name, the player's buffs
local secretAuras = false
C_UnitAuras = {
    GetPlayerAuraBySpellID = function(id)
        assert(not combat, "aura read in combat")
        if secretAuras then return SECRET end
        return auras[id] and { spellId = id, name = auras[id] } or nil
    end,
    GetAuraDataBySpellName = function(unit, name)
        assert(unit == "player" and not combat, "aura read in combat")
        if secretAuras then return SECRET end
        for id, n in pairs(auras) do if n == name then return { spellId = id, name = n } end end
    end,
}
local function Buff(id) auras[id] = ITEMS[id][7] or ITEMS[id][1]; Fire("UNIT_AURA", "player") end
bags[0] = {
    { 13452, 2 }, { 250101, 5 }, { 13447, 1 }, { 250102, 1 }, { 250103, 1 }, { 13510, 1 },
    { 10307, 5 }, { 13446, 5 }, { 16896, 1 }, { 6948, 1 },
}
Fire("BAG_UPDATE_DELAYED")
assert(Index("SUI Elixir") == 0) -- off by default
ScarletUI.db.global.elixirMacro = true
Fire("BAG_UPDATE_DELAYED")
assert(Body("SUI Food") == "#showtooltip\n/use item:8950") -- the others stay off
-- The flask first, then the strongest elixirs; the weaker Sages never.
assert(Body("SUI Elixir") == "#showtooltip\n/use item:13510", Body("SUI Elixir"))
Buff(13510)
assert(Body("SUI Elixir") == "#showtooltip\n/use item:13452", Body("SUI Elixir"))
Buff(13452)
assert(Body("SUI Elixir") == "#showtooltip\n/use item:13447", Body("SUI Elixir"))
-- The game refused the Sages: the Grizzly next, the Sages back at the end.
Fire("UNIT_SPELLCAST_FAILED", "player", "Cast-1", 13447)
assert(Body("SUI Elixir") == "#showtooltip\n/use item:250102", Body("SUI Elixir"))
-- Buffs change in combat: nothing read or written until it ends.
before = writes
combat = true
Buff(250102)
assert(writes == before)
combat = false
Fire("PLAYER_REGEN_ENABLED")
assert(Body("SUI Elixir") == "#showtooltip\n/use item:13447", Body("SUI Elixir"))
-- The weaker Sages' buff counts for the stronger: every elixir is up.
Buff(250101)
local allUp = '#showtooltip\n/run print("Scarlet UI: every elixir and flask in your bags is already active.")'
assert(Body("SUI Elixir") == allUp, Body("SUI Elixir"))
-- A buff runs out; a secret answer out of combat leaves the macro alone.
auras[13510] = nil
secretAuras = true
before = writes
Fire("UNIT_AURA", "player")
assert(writes == before and Body("SUI Elixir") == allUp)
secretAuras = false
Fire("PLAYER_REGEN_ENABLED")
assert(Body("SUI Elixir") == "#showtooltip\n/use item:13510", Body("SUI Elixir"))
-- Combat started but no lockdown yet: the buffs wait for combat to end.
Buff(13510)
before = writes
affecting = true
auras[250101] = nil -- the Sages buff runs out
Fire("UNIT_AURA", "player")
assert(writes == before and Body("SUI Elixir") == allUp)
affecting = false
Fire("PLAYER_REGEN_ENABLED")
assert(Body("SUI Elixir") == "#showtooltip\n/use item:13447", Body("SUI Elixir"))
-- One flask at a time: with Titans up a second flask would replace it, so the
-- elixir comes first, even once the last Titans is drunk.
ITEMS[13511] = { "Flask of Distilled Wisdom", 3, 50, "Use: Increases the player's maximum mana by 2000 for 2 hours." }
bags[0][#bags[0] + 1] = { 13511, 1 }
Fire("BAG_UPDATE_DELAYED")
assert(Body("SUI Elixir") == "#showtooltip\n/use item:13447", Body("SUI Elixir"))
Buff(13447)
assert(Body("SUI Elixir") == allUp, Body("SUI Elixir"))
table.remove(bags[0], 6) -- the Titans
Fire("BAG_UPDATE_DELAYED")
assert(Body("SUI Elixir") == allUp, Body("SUI Elixir"))
auras[13510] = nil
Fire("UNIT_AURA", "player")
assert(Body("SUI Elixir") == "#showtooltip\n/use item:13511", Body("SUI Elixir"))
-- No elixir or flask at all.
bags[0] = { { 10307, 5 }, { 13446, 5 } }
Fire("BAG_UPDATE_DELAYED")
assert(Body("SUI Elixir") == '#showtooltip\n/run print("Scarlet UI: no elixir or flask in your bags.")', Body("SUI Elixir"))
-- Off: buff changes write nothing.
ScarletUI.db.global.elixirMacro = false
bags[0] = { { 13452, 1 } }
auras = {}
before = writes
Fire("UNIT_AURA", "player")
Fire("BAG_UPDATE_DELAYED")
assert(writes == before)

-- The setting defaults off.
LibStub = function() return {} end
dofile("Modules/Database.lua")
assert(ScarletUI.defaults.global.consumableMacros == false)
assert(ScarletUI.defaults.global.bandageMacro == false)
assert(ScarletUI.defaults.global.elixirMacro == false)

C_Item, C_TooltipInfo, C_Spell, C_Container, C_Timer, LibStub, C_UnitAuras, issecretvalue = nil, nil, nil, nil, nil, nil, nil, nil
GetMacroInfo, GetMacroBody, EditMacro, DeleteMacro, GetNumMacros, CreateMacro, CreateFrame = nil, nil, nil, nil, nil, nil, nil
GetNumSkillLines, GetSkillLineInfo, GetInstanceInfo, UnitAffectingCombat = nil, nil, nil, nil
print("PASS: consumable macros pick conjured then the best restore the level allows, skip buff food, pick bandages First Aid and the battleground allow, drink the next elixir whose buff is not up, wait out combat, never rewrite unchanged text, and report a full macro list")

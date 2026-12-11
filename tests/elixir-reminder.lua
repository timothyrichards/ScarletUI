-- Run from the addon root: lua tests/elixir-reminder.lua
-- Elixir reminder: an icon for the next elixir or flask in the bags whose buff
-- is missing; right-click drinks it.
local mock = dofile("tests/mock.lua")
GameTooltip = CreateFrame("GameTooltip", "GameTooltip")
local SECRET = mock.SECRET

-- Items: { name, subclass, required level, use spell name (the item's unless
-- given) }. Class 0 (Consumable); elixirs are subclass 2, flasks 3. A use spell
-- has the item's ID.
local ITEMS = {
    [13510] = { "Flask of the Titans", 3, 50 },
    [13452] = { "Elixir of the Mongoose", 2, 46 },
    [13447] = { "Elixir of the Sages", 2, 44 },
    -- Weaker, with the same buff (its spell shares the name).
    [250101] = { "Lesser Elixir of the Sages", 2, 30, "Elixir of the Sages" },
    -- Forever's new ones, known by subclass alone; Holy Power is above level 55.
    [250102] = { "Elixir of the Grizzly", 2, 40 },
    [250103] = { "Elixir of Holy Power", 2, 60 },
    [13511] = { "Flask of Distilled Wisdom", 3, 50 },
    [9155] = { "Arcane Elixir", 2, 37 },
    -- An elixir by subclass with no buff worth a reminder.
    [8529] = { "Noggenfogger Elixir", 2, 35 },
    -- No elixirs: a scroll (subclass 4) and a potion.
    [10307] = { "Scroll of Stamina IV", 4, 40 },
    [13446] = { "Major Healing Potion", 1, 45 },
}
local loading = {} -- item IDs whose data hasn't arrived
C_Item = {
    GetItemInfoInstant = function(id) return id, nil, nil, nil, "icon" .. id, 0, ITEMS[id][2] end,
    GetItemInfo = function(id)
        if loading[id] then return nil end
        return ITEMS[id][1], nil, nil, ITEMS[id][3] + 5, ITEMS[id][3]
    end,
    GetItemSpell = function(id) return ITEMS[id][4] or ITEMS[id][1], id end,
    GetItemCount = function() return 1 end,
}
local bags, scans = {}, 0
BACKPACK_CONTAINER, NUM_BAG_SLOTS = 0, 4
C_Container = {
    GetContainerNumSlots = function(bag)
        if bag == 0 then scans = scans + 1 end
        return bag == 0 and #bags or 0
    end,
    GetContainerItemID = function(_, slot) return bags[slot] end,
}
C_Spell = { GetSpellName = function() return nil end, GetSpellTexture = function() return nil end }

-- The player's buffs: [spell ID] = spell name. Reading them in combat breaks the test.
local auras, secretAuras, reads = {}, false, 0
C_UnitAuras = {
    GetPlayerAuraBySpellID = function(id)
        assert(not InCombatLockdown() and not UnitAffectingCombat("player"), "aura read in combat")
        reads = reads + 1
        if secretAuras then return SECRET end
        return auras[id] and { spellId = id, name = auras[id] } or nil
    end,
    GetAuraDataBySpellName = function(unit, name)
        assert(unit == "player" and not InCombatLockdown(), "aura read in combat")
        if secretAuras then return SECRET end
        for id, n in pairs(auras) do if n == name then return { spellId = id, name = n } end end
    end,
}
local dead, affecting = false, false
UnitLevel = function() return 55 end
UnitIsDeadOrGhost = function() return dead end
-- In combat but not yet locked down: Forever may answer aura lookups with nil.
UnitAffectingCombat = function() return InCombatLockdown() or affecting end
IsControlKeyDown = function() return false end

ScarletUI = { db = { global = { xpFoodModule = {}, elixirReminderModule = { enabled = true } } } }
dofile("Modules/Helpers.lua")
dofile("Modules/Reminders.lua")
LibStub = function() return {} end
dofile("Modules/Options.lua")

bags = { 13452, 250101, 13447, 250102, 250103, 13510, 10307, 13446 }
ScarletUI:SetupElixirReminder()
local icon = ScarletUIElixirReminder
local settings = ScarletUI.db.global.elixirReminderModule
local function Drinks() return icon.attributes.macrotext2 end
local function Buff(id)
    auras[id] = ITEMS[id][4] or ITEMS[id][1]
    mock.fire("UNIT_AURA", "player")
end
-- Item IDs of the list's shown entries, from the icon upward.
local function List()
    local ids = {}
    for _, frame in ipairs(mock.frames) do
        if frame.applied and frame.shown and frame.parent and frame.parent.parent == icon then ids[#ids + 1] = frame.itemID end
    end
    return table.concat(ids, ",")
end
local function Pick(itemID)
    for _, frame in ipairs(mock.frames) do
        if frame.applied and frame.shown and frame.itemID == itemID then return frame.scripts.OnClick(frame) end
    end
    error("no list entry for " .. itemID)
end

-- A secure button like the other reminders: right-click runs the macro.
assert(icon.template == "SecureActionButtonTemplate" and icon.attributes.type2 == "macro")
assert(icon.attributes.type == nil and icon.scripts.OnClick == nil)
-- The flask first, then the strongest elixirs; the weaker Sages, the level 60
-- elixir, the scroll and the potion never.
assert(icon.shown and icon.itemID == 13510 and icon.texture.file == "icon13510" and Drinks() == "/use item:13510")
assert(List() == "13510,13452,13447,250102", List())
Buff(13510)
assert(icon.itemID == 13452 and Drinks() == "/use item:13452")
Buff(13452)
assert(icon.itemID == 13447)
-- The game refused the Sages: the Grizzly next, the Sages back at the end.
mock.fire("UNIT_SPELLCAST_FAILED", "player", "Cast-1", 13447)
assert(icon.itemID == 250102 and List() == "250102,13447", List())
-- Some other spell failing changes nothing.
local before = scans
mock.fire("UNIT_SPELLCAST_FAILED", "player", "Cast-2", 133)
assert(scans == before)
-- Hidden in combat, where nothing is read; buffs that changed are read after.
mock.fire("PLAYER_REGEN_DISABLED")
mock.combat(true)
assert(not icon.shown)
Buff(250102)
assert(not icon.shown)
mock.combat(false)
mock.fire("PLAYER_REGEN_ENABLED")
assert(icon.shown and icon.itemID == 13447)
-- The weaker Sages' buff counts for the stronger: every elixir is up, so it hides.
Buff(250101)
assert(not icon.shown)
-- A buff runs out; a secret answer out of combat keeps it quiet.
auras[13510] = nil
secretAuras = true
mock.fire("UNIT_AURA", "player")
assert(not icon.shown)
secretAuras = false
mock.fire("UNIT_AURA", "player")
assert(icon.shown and icon.itemID == 13510)
-- Combat started but no lockdown yet (Forever): no buff is read until it ends.
Buff(13510)
affecting = true
auras[250101] = nil -- the Sages buff runs out
reads = 0
mock.fire("UNIT_AURA", "player")
assert(reads == 0 and not icon.shown)
affecting = false
mock.fire("PLAYER_REGEN_ENABLED")
assert(icon.shown and icon.itemID == 13447)

-- One flask at a time: with Titans up a second flask would replace it, so the
-- elixir comes first, even once the last Titans is drunk.
bags[#bags + 1] = 13511
mock.fire("BAG_UPDATE_DELAYED")
assert(icon.itemID == 13447 and List() == "13447", List())
Buff(13447)
assert(not icon.shown)
table.remove(bags, 6) -- the Titans
mock.fire("BAG_UPDATE_DELAYED")
assert(not icon.shown)
auras[13510] = nil
mock.fire("UNIT_AURA", "player")
assert(icon.shown and icon.itemID == 13511)

-- Left-click lists the missing ones to pick which shows; picking it again goes
-- back to the next in line.
auras[13452] = nil
mock.fire("UNIT_AURA", "player")
assert(icon.itemID == 13511 and List() == "13511,13452", List())
icon.scripts.PostClick(icon, "LeftButton")
Pick(13452)
assert(settings.item == 13452 and icon.itemID == 13452 and Drinks() == "/use item:13452")
-- Once its buff is up the next one shows, and the pick waits for it to run out.
Buff(13452)
assert(icon.itemID == 13511 and settings.item == 13452)
auras[13452] = nil
mock.fire("UNIT_AURA", "player")
assert(icon.itemID == 13452)
icon.scripts.PostClick(icon, "LeftButton")
Pick(13452)
assert(settings.item == nil and icon.itemID == 13511)

-- An item still loading counts once its data arrives; other items' data does not update it.
bags = { 13447, 9155 }
auras = { [13447] = "Elixir of the Sages" }
loading[9155] = true
mock.fire("BAG_UPDATE_DELAYED")
assert(not icon.shown)
before = scans
mock.fire("GET_ITEM_INFO_RECEIVED", 6948, true)
assert(scans == before)
loading[9155] = nil
mock.fire("GET_ITEM_INFO_RECEIVED", 9155, true)
assert(icon.shown and icon.itemID == 9155)

-- Noggenfogger is never offered: alone it shows nothing, beside a real elixir
-- only that one, and with that one's buff up the icon hides.
auras = {}
bags = { 8529 }
mock.fire("BAG_UPDATE_DELAYED")
assert(not icon.shown)
bags = { 8529, 9155 }
mock.fire("BAG_UPDATE_DELAYED")
assert(icon.shown and icon.itemID == 9155 and List() == "9155", List())
Buff(9155)
assert(not icon.shown)
auras = { [13447] = "Elixir of the Sages" }
bags = { 13447, 9155 }
mock.fire("BAG_UPDATE_DELAYED")
assert(icon.shown and icon.itemID == 9155)

-- Hidden while dead, with no elixir in the bags, and when switched off.
dead = true; mock.fire("PLAYER_DEAD"); assert(not icon.shown)
dead = false; mock.fire("PLAYER_UNGHOST"); assert(icon.shown)
bags = { 10307, 13446 }; mock.fire("BAG_UPDATE_DELAYED"); assert(not icon.shown)
bags = { 250102 }; mock.fire("BAG_UPDATE_DELAYED"); assert(icon.shown)
local page = ScarletUI:GetRemindersSettingsPage(ScarletUI.db.global, 1)
local option = page.args.elixir
assert(not page.hidden() and not option.hidden() and option.order > page.args.weapon.order)
option.set(nil, false); assert(not icon.shown)
option.set(nil, true); assert(icon.shown)
-- No SUI Elixir macro switch any more.
assert(page.args.elixirMacro == nil)

print("PASS: the elixir reminder shows the next elixir or flask whose buff is missing, a flask first and never a second while one is up, skips weaker copies of a buff, refused elixirs and utility ones like Noggenfogger, waits out combat before reading buffs, and has its own switch")

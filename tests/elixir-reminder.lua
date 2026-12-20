-- Run from the addon root: lua tests/elixir-reminder.lua
-- Flask and elixir reminders: an icon each for the next flask or elixir in the
-- bags whose buff is missing; right-click drinks it. They stack on Era and
-- Forever; on TBC and later a flask replaces elixirs, so the bar asks for one.
local mock = dofile("tests/mock.lua")
-- Forever: flasks and elixirs stack. The TBC rule is checked at the end.
GetBuildInfo = function() return "mock", "0", "Dec 1 2026", 16001 end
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
-- [spell ID] = { expirationTime, duration } for a buff with a known end.
local auras, secretAuras, reads, ends = {}, false, 0, {}
local function Aura(id)
    local e = ends[id] or {}
    return { spellId = id, name = auras[id], expirationTime = e[1], duration = e[2] }
end
C_UnitAuras = {
    GetPlayerAuraBySpellID = function(id)
        assert(not InCombatLockdown() and not UnitAffectingCombat("player"), "aura read in combat")
        reads = reads + 1
        if secretAuras then return SECRET end
        return auras[id] and Aura(id) or nil
    end,
    GetAuraDataBySpellName = function(unit, name)
        assert(unit == "player" and not InCombatLockdown(), "aura read in combat")
        if secretAuras then return SECRET end
        for id, n in pairs(auras) do if n == name then return Aura(id) end end
    end,
}
local dead, affecting = false, false
UnitLevel = function() return 55 end
UnitIsDeadOrGhost = function() return dead end
-- In combat but not yet locked down: Forever may answer aura lookups with nil.
UnitAffectingCombat = function() return InCombatLockdown() or affecting end
IsControlKeyDown = function() return false end

ScarletUI = { db = { global = { xpFoodModule = {}, flaskReminderModule = {}, elixirReminderModule = { enabled = false } } } }
dofile("Modules/Helpers.lua")
dofile("Modules/Reminders.lua")
LibStub = function() return {} end
dofile("Modules/Options.lua")

bags = { 13452, 250101, 13447, 250102, 250103, 13510, 10307, 13446 }
ScarletUI:SetupFlaskReminder()
ScarletUI:SetupElixirReminder()
local flask, icon = ScarletUIFlaskReminder, ScarletUIElixirReminder
local settings, flaskSettings = ScarletUI.db.global.elixirReminderModule, ScarletUI.db.global.flaskReminderModule
-- Flasks were on the elixir icon: its switch (off here) carried over once.
assert(flaskSettings.enabled == false and flaskSettings.split and not flask.shown and not icon.shown)
local page = ScarletUI:GetRemindersSettingsPage(ScarletUI.db.global, 1)
page.args.elixir.set(nil, true)
page.args.flask.set(nil, true)
ScarletUI:SetupFlaskReminder() -- a rerun keeps the switch
assert(flaskSettings.enabled)

local function Drinks(button) return (button or icon).attributes.macrotext2 end
local function Buff(id)
    auras[id] = ITEMS[id][4] or ITEMS[id][1]
    mock.fire("UNIT_AURA", "player")
end
-- Item IDs of an icon's list's shown entries, from the icon upward.
local function List(button)
    local ids = {}
    for _, frame in ipairs(mock.frames) do
        if frame.applied and frame.shown and frame.parent and frame.parent.parent == (button or icon) then ids[#ids + 1] = frame.itemID end
    end
    return table.concat(ids, ",")
end
local function Pick(itemID)
    for _, frame in ipairs(mock.frames) do
        if frame.applied and frame.shown and frame.itemID == itemID then return frame.scripts.OnClick(frame) end
    end
    error("no list entry for " .. itemID)
end

-- Secure buttons like the other reminders: right-click runs the macro.
for _, button in ipairs({ flask, icon }) do
    assert(button.template == "SecureActionButtonTemplate" and button.attributes.type2 == "macro")
    assert(button.attributes.type == nil and button.scripts.OnClick == nil)
end
-- The flask on its own icon, the elixirs on theirs, strongest first; the weaker
-- Sages, the level 60 elixir, the scroll and the potion never.
assert(flask.shown and flask.itemID == 13510 and flask.texture.file == "icon13510" and Drinks(flask) == "/use item:13510")
assert(List(flask) == "13510", List(flask))
assert(icon.shown and icon.itemID == 13452 and Drinks() == "/use item:13452")
assert(List() == "13452,13447,250102", List())
-- Side by side on the bar, the flask first.
assert(flask.points[#flask.points][4] < icon.points[#icon.points][4])
-- They stack here: with the flask up the elixirs still show.
Buff(13510)
assert(not flask.shown and icon.shown and icon.itemID == 13452)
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
auras[13510] = nil
mock.fire("UNIT_AURA", "player")
assert(flask.shown)
mock.fire("PLAYER_REGEN_DISABLED")
mock.combat(true)
assert(not icon.shown and not flask.shown)
Buff(250102)
Buff(13510)
assert(not icon.shown and not flask.shown)
mock.combat(false)
mock.fire("PLAYER_REGEN_ENABLED")
assert(icon.shown and icon.itemID == 13447 and not flask.shown)
-- The weaker Sages' buff counts for the stronger: every elixir is up, so it hides.
Buff(250101)
assert(not icon.shown)
-- A buff runs out; a secret answer out of combat keeps both quiet.
auras[13510] = nil
secretAuras = true
mock.fire("UNIT_AURA", "player")
assert(not flask.shown and not icon.shown)
secretAuras = false
mock.fire("UNIT_AURA", "player")
assert(flask.shown and flask.itemID == 13510 and not icon.shown)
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

-- One flask at a time: with Titans up a second flask would replace it, so it
-- waits, even once the last Titans is drunk.
bags[#bags + 1] = 13511
mock.fire("BAG_UPDATE_DELAYED")
assert(not flask.shown and icon.itemID == 13447 and List() == "13447", List())
table.remove(bags, 6) -- the Titans
mock.fire("BAG_UPDATE_DELAYED")
assert(not flask.shown)
auras[13510] = nil
mock.fire("UNIT_AURA", "player")
assert(flask.shown and flask.itemID == 13511)

-- Left-click lists the missing ones to pick which shows; picking it again goes
-- back to the next in line. Each icon keeps its own pick.
auras[13452] = nil
mock.fire("UNIT_AURA", "player")
assert(icon.itemID == 13452 and List() == "13452,13447", List())
icon.scripts.PostClick(icon, "LeftButton")
Pick(13447)
assert(settings.item == 13447 and icon.itemID == 13447 and Drinks() == "/use item:13447")
assert(flaskSettings.item == nil and flask.itemID == 13511)
-- Once its buff is up the next one shows, and the pick waits for it to run out.
Buff(13447)
assert(icon.itemID == 13452 and settings.item == 13447)
auras[13447] = nil
mock.fire("UNIT_AURA", "player")
assert(icon.itemID == 13447)
icon.scripts.PostClick(icon, "LeftButton")
Pick(13447)
assert(settings.item == nil and icon.itemID == 13452)
bags[#bags + 1] = 13510
mock.fire("BAG_UPDATE_DELAYED")
assert(flask.itemID == 13510 and List(flask) == "13510,13511", List(flask))
flask.scripts.PostClick(flask, "LeftButton")
Pick(13511)
assert(flaskSettings.item == 13511 and flask.itemID == 13511 and Drinks(flask) == "/use item:13511")
assert(settings.item == nil and icon.itemID == 13452)

-- An item still loading counts once its data arrives; other items' data does not update it.
bags = { 13447, 9155 }
auras = { [13447] = "Elixir of the Sages" }
loading[9155] = true
mock.fire("BAG_UPDATE_DELAYED")
assert(not icon.shown and not flask.shown)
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

-- Hidden while dead, with nothing in the bags, and each by its own switch.
bags = { 250102, 13510 }; mock.fire("BAG_UPDATE_DELAYED"); assert(icon.shown and flask.shown)
dead = true; mock.fire("PLAYER_DEAD"); assert(not icon.shown and not flask.shown)
dead = false; mock.fire("PLAYER_UNGHOST"); assert(icon.shown and flask.shown)
bags = { 10307, 13446 }; mock.fire("BAG_UPDATE_DELAYED"); assert(not icon.shown and not flask.shown)
bags = { 250102, 13510 }; mock.fire("BAG_UPDATE_DELAYED"); assert(icon.shown and flask.shown)
local option, flaskOption = page.args.elixir, page.args.flask
assert(not page.hidden() and not option.hidden() and not flaskOption.hidden())
assert(option.order > page.args.weapon.order and flaskOption.order > page.args.weapon.order and flaskOption.order < option.order)
option.set(nil, false); assert(not icon.shown and flask.shown)
option.set(nil, true); assert(icon.shown)
flaskOption.set(nil, false); assert(not flask.shown and icon.shown)
flaskOption.set(nil, true); assert(flask.shown)
-- No SUI Elixir macro switch any more.
assert(page.args.elixirMacro == nil)

-- TBC and later: a flask counts as both kinds of elixir, so the bar never asks
-- for both. The flask comes first; no elixir while it is to drink or up.
ScarletUI.GetWoWVersion = function() return "TBC" end
auras = {}
bags = { 13452, 13447, 13510 }
mock.fire("BAG_UPDATE_DELAYED")
assert(flask.shown and flask.itemID == 13510 and not icon.shown)
Buff(13510)
assert(not flask.shown and not icon.shown)
-- With an elixir up no flask is asked for, and the other elixirs show.
auras = {}
Buff(13452)
assert(not flask.shown and icon.shown and icon.itemID == 13447 and List() == "13447", List())
-- Out of flasks, the elixirs show as before.
auras = {}
bags = { 13452, 13447 }
mock.fire("BAG_UPDATE_DELAYED")
assert(not flask.shown and icon.shown and icon.itemID == 13452)
-- A flask up with none left in the bags still keeps the elixirs back.
auras = { [13510] = "Flask of the Titans" }
mock.fire("UNIT_AURA", "player")
assert(not flask.shown and not icon.shown)
-- With the Flasks switch off a flask in the bags doesn't hold the elixirs back;
-- an active one still does.
auras = {}
bags = { 13452, 13510 }
mock.fire("BAG_UPDATE_DELAYED")
assert(flask.shown and not icon.shown)
flaskOption.set(nil, false)
assert(not flask.shown and icon.shown and icon.itemID == 13452)
Buff(13510)
assert(not flask.shown and not icon.shown)
flaskOption.set(nil, true)

-- Low buffs, out of combat: one with under 10 minutes left shows again with
-- its time left; refreshing it hides it. On TBC a low flask asks for that
-- flask again, and the elixirs stay back.
local now = GetTime()
ScarletUI.db.global.reminderLowMinutes = 10
auras, ends = {}, {}
bags = { 13452, 13447, 13510, 13511 }
auras[13510] = "Flask of the Titans"; ends[13510] = { now + 1800, 7200 }
mock.fire("BAG_UPDATE_DELAYED")
assert(not flask.shown and not icon.shown)
-- Time passes with nothing firing: the icon looks again when it turns low.
mock.wait(1201)
assert(flask.shown and flask.itemID == 13510 and List(flask) == "13510", List(flask))
assert(flask.hint:find("Running low") and not icon.shown)
ends[13510] = { GetTime() + 7200, 7200 }; mock.fire("UNIT_AURA", "player")
assert(not flask.shown and not icon.shown)
-- Forever: elixirs stack with the flask; a low elixir comes after the missing ones.
ScarletUI.GetWoWVersion = function() return "FOREVER" end
auras[13452] = "Elixir of the Mongoose"; ends[13452] = { GetTime() + 300, 3600 }
mock.fire("UNIT_AURA", "player")
assert(icon.shown and icon.itemID == 13447 and List() == "13447,13452", List())
assert(not icon.hint:find("Running low"))
Buff(13447)
assert(icon.shown and icon.itemID == 13452 and icon.hint:find("Running low"))
-- In combat nothing changes; after it, still low.
mock.fire("PLAYER_REGEN_DISABLED"); mock.combat(true)
assert(not icon.shown)
mock.fire("UNIT_AURA", "player"); mock.wait(10); assert(not icon.shown)
mock.combat(false); mock.fire("PLAYER_REGEN_ENABLED")
assert(icon.shown and icon.itemID == 13452)
-- Secret times are never low; 0 turns it off.
ends[13452] = { mock.SECRET, 3600 }; mock.fire("UNIT_AURA", "player"); assert(not icon.shown)
ends[13452] = { GetTime() + 300, 3600 }; mock.fire("UNIT_AURA", "player"); assert(icon.shown)
page.args.reminderLowMinutes.set(nil, 0); assert(not icon.shown)
assert(page.args.reminderLowMinutes.get() == 0 and not page.args.reminderLowMinutes.hidden())
page.args.reminderLowMinutes.set(nil, 10); assert(icon.shown)
ScarletUI.db.global.reminderLowMinutes = nil

-- Reset Defaults: both switches are back on, and the elixir one is not copied
-- onto the flask one again at the next setup.
ScarletUI.db.global.flaskReminderModule, ScarletUI.db.global.elixirReminderModule = { enabled = true }, { enabled = true }
ScarletUI:SetupFlaskReminder()
ScarletUI.db.global.elixirReminderModule.enabled = false
ScarletUI.db.global.flaskReminderFrame, ScarletUI.flaskReminderFrame = nil, nil -- as at the next login
ScarletUI:SetupFlaskReminder()
assert(ScarletUI.db.global.flaskReminderModule.enabled == true)

print("PASS: flasks and elixirs have an icon each showing the next one whose buff is missing or low, never a second flask while one is up, skip weaker copies of a buff, refused elixirs and utility ones like Noggenfogger, wait out combat before reading buffs, have their own switches, and on TBC and later never ask for a flask and an elixir together")

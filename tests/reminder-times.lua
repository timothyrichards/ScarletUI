-- Run from the addon root: lua tests/reminder-times.lua
-- The open list of a reminder shows the time left on each choice whose buff is
-- up, counting down, beside its count: food, weapon enhancements, flasks,
-- elixirs, camp items and Shaman imbues. Missing or unreadable: no time.
local mock = dofile("tests/mock.lua")
local SECRET = mock.SECRET
GetBuildInfo = function() return "mock", "0", "Dec 1 2026", 16001 end -- Forever
GameTooltip = CreateFrame("GameTooltip", "GameTooltip")

local MONGOOSE, SAGES, GRIZZLY, TITANS, WISDOM = 13452, 13447, 250102, 13510, 13511
local STONE, OIL, FOOD, FOOD2, KIT = 12404, 20749, 4593, 2680, 279981
-- [item ID] = { class, subclass }; a use spell has the item's ID.
local ITEMS = {
    [MONGOOSE] = { 0, 2 }, [SAGES] = { 0, 2 }, [GRIZZLY] = { 0, 2 }, [TITANS] = { 0, 3 }, [WISDOM] = { 0, 3 },
    [STONE] = { 0, 6 }, [OIL] = { 0, 6 }, [FOOD] = { 0, 5 }, [FOOD2] = { 0, 5 }, [KIT] = { 0, 8 }, [50] = { 2, 7 },
}
C_Item = {
    GetItemInfoInstant = function(id) return id, nil, nil, nil, "icon" .. id, ITEMS[id][1], ITEMS[id][2] end,
    GetItemInfo = function(id) return "item" .. id, nil, nil, 10, 1 end,
    GetItemSpell = function(id) return "use" .. id, id end,
    GetItemCount = function() return 19 end,
}
local bags = {}
BACKPACK_CONTAINER, NUM_BAG_SLOTS = 0, 0
C_Container = { GetContainerNumSlots = function() return #bags end, GetContainerItemID = function(_, slot) return bags[slot] end }
local IMBUES = { [8017] = "Rockbiter Weapon", [8024] = "Flametongue Weapon", [8232] = "Windfury Weapon" }
C_Spell = {
    GetSpellName = function(id) return IMBUES[id] or id == 19705 and "Well Fed" or nil end,
    GetSpellTexture = function(id) return "spell" .. id end,
    IsSpellUsable = function() return true, false end,
}
IsPlayerSpell = function(id) return IMBUES[id] ~= nil end
-- [spell ID] = the aura, or SECRET.
local auras, affecting = {}, false
C_UnitAuras = {
    GetPlayerAuraBySpellID = function(id)
        assert(not InCombatLockdown() and not affecting, "aura read in combat")
        return auras[id]
    end,
    GetAuraDataBySpellName = function(_, name)
        assert(not InCombatLockdown() and not affecting, "aura read in combat")
        for id, aura in pairs(auras) do if name == "use" .. id then return aura end end
    end,
}
UnitClass = function() return "Shaman", "SHAMAN" end
UnitLevel = function() return 60 end
UnitIsDeadOrGhost = function() return false end
UnitAffectingCombat = function() return InCombatLockdown() or affecting end
IsControlKeyDown = function() return false end
IsResting = function() return false end
local enchants, weapons = { false, false }, {} -- { ms left, enchant ID } by hand
GetInventoryItemID = function(_, slot) return weapons[slot] end
GetWeaponEnchantInfo = function()
    local main, off = enchants[1], enchants[2]
    return main and true, main and main[1], 0, main and main[2], off and true, off and off[1], 0, off and off[2]
end

ScarletUI = { db = { char = { weaponImbues = {} }, global = {
    xpFoodModule = { enabled = true }, weaponReminderModule = { enabled = true, items = {} },
    flaskReminderModule = { enabled = true, split = true }, elixirReminderModule = { enabled = true },
    campReminderModule = { enabled = true, items = {} },
    classBuffReminders = setmetatable({}, { __index = function() return { enabled = true } end }),
    reminderLowMinutes = 10,
} } }
dofile("Modules/Helpers.lua")
dofile("Modules/Reminders.lua")
for _, name in ipairs({ "SetupFlaskReminder", "SetupWeaponReminder", "SetupXPFood", "SetupElixirReminder", "SetupCampReminders", "SetupClassBuffs" }) do
    ScarletUI[name](ScarletUI)
end

local function Up(id, left, duration) auras[id] = { spellId = id, expirationTime = GetTime() + left, duration = duration or 3600 } end
local function ListOf(icon)
    for _, frame in ipairs(mock.frames) do
        if frame.applied and frame.parent.parent == icon then return frame.parent end
    end
end
local function Tick()
    for _, frame in ipairs(mock.frames) do
        if frame.shown and frame.Set and frame.scripts.OnUpdate then frame.scripts.OnUpdate(frame, 0) end
    end
end
-- "item=time" of each choice from the icon upward, "-" without a time. Every choice keeps its count.
local function Times(icon, count)
    local out = {}
    for _, button in ipairs(mock.frames) do
        if button.applied and button.shown and button.parent.parent == icon then
            assert(button.count.text == (count or 19) and button.count.shown, "count lost")
            local text
            for _, region in ipairs(mock.frames) do
                if region.isRegion and region.parent == button.time and region.text then text = region end
            end
            if button.time.shown then
                assert(text.points[1][1] == "TOP" and text.textColor[1] == 1 and text.textColor[2] == 0.82, "not in the bar icon's style")
            end
            out[#out + 1] = button.itemID .. "=" .. (button.time.shown and text.text or "-")
        end
    end
    return table.concat(out, " ")
end
local function Is(icon, want, why, count)
    local got = Times(icon, count)
    assert(got == want, why .. ": " .. got)
end
local function Open(icon) icon.scripts.PostClick(icon, "LeftButton"); assert(ListOf(icon).shown, "list didn't open") end
local function Close(icon) icon.scripts.PostClick(icon, "LeftButton"); assert(not ListOf(icon).shown) end
local elixir, flask, food, weapon = ScarletUIElixirReminder, ScarletUIFlaskReminder, ScarletUIXPFood, ScarletUIWeaponReminder

-- Elixirs: two up and low, one missing.
bags = { MONGOOSE, SAGES, GRIZZLY }
Up(MONGOOSE, 420); Up(SAGES, 95)
mock.fire("BAG_UPDATE_DELAYED")
Open(elixir)
Is(elixir, "250102=- 13447=2m 13452=7m", "elixirs")
-- It counts down while open, with nothing firing; at the end the time goes.
mock.wait(50); Tick(); Is(elixir, "250102=- 13447=45s 13452=7m", "elixirs count down")
mock.wait(45); Tick(); Is(elixir, "250102=- 13447=- 13452=6m", "a time that ran out")
-- A buff that ends or starts while it is open.
auras[MONGOOSE], auras[SAGES] = nil, nil; Up(GRIZZLY, 300)
mock.fire("UNIT_AURA", "player")
Is(elixir, "13447=- 13452=- 250102=5m", "elixirs after a change") -- same level: by item ID
-- Unreadable times and buffs show none; the list and counts stay.
auras[GRIZZLY] = { spellId = GRIZZLY, expirationTime = 0, duration = 0 }
mock.fire("UNIT_AURA", "player"); Is(elixir, "13447=- 13452=-", "a buff with no end")
Up(GRIZZLY, 300); mock.fire("UNIT_AURA", "player"); assert(elixir.shown)
-- In combat but not yet locked down (Forever) nothing is read: no times.
Close(elixir); affecting = true; Open(elixir)
Is(elixir, "13447=- 13452=- 250102=-", "combat starting")
affecting = false; Close(elixir); Open(elixir); Is(elixir, "13447=- 13452=- 250102=5m", "after it")
-- Combat closes the list; after it the times are right again.
mock.fire("PLAYER_REGEN_DISABLED"); mock.combat(true)
assert(not elixir.shown and not ListOf(elixir).shown)
mock.wait(60); mock.fire("UNIT_AURA", "player")
mock.combat(false); mock.fire("PLAYER_REGEN_ENABLED")
Open(elixir); Is(elixir, "13447=- 13452=- 250102=4m", "after combat"); Close(elixir)
-- A closed list reads nothing for its times.
local reads, byID = 0, C_UnitAuras.GetPlayerAuraBySpellID
C_UnitAuras.GetPlayerAuraBySpellID = function(id) reads = reads + 1; return byID(id) end
elixir.Update(); local closed = reads
Open(elixir); reads = 0; elixir.Update(); assert(reads > closed, "the open list reads its times"); Close(elixir)

-- Flasks: only the low one is offered, with its time.
auras, bags = {}, { TITANS, WISDOM }
mock.fire("BAG_UPDATE_DELAYED"); Open(flask); Is(flask, "13510=- 13511=-", "flasks missing")
Up(TITANS, 200, 7200); mock.fire("UNIT_AURA", "player"); Is(flask, "13510=4m", "a low flask"); Close(flask)

-- Food: every food gives Well Fed, so each shows its time.
auras, bags = {}, { FOOD, FOOD2 }
mock.fire("BAG_UPDATE_DELAYED"); Open(food); Is(food, "4593=- 2680=-", "not Well Fed")
Up(1248406, 120, 900); mock.fire("UNIT_AURA", "player"); Is(food, "4593=2m 2680=2m", "Well Fed")
mock.wait(75); Tick(); Is(food, "4593=45s 2680=45s", "Well Fed counts down")
-- Turning unreadable, the reminder hides as before.
auras[1248406] = SECRET; mock.fire("UNIT_AURA", "player"); assert(not food.shown)

-- Weapon: only the enhancement that is on a weapon, whichever hand has it.
auras, bags, weapons = {}, { STONE, OIL }, { [16] = 50 }
enchants[1] = { 1800000, 1643 }; mock.fire("UNIT_INVENTORY_CHANGED", "player"); assert(not weapon.shown)
enchants[1] = { 300000, 1643 }; mock.fire("UNIT_INVENTORY_CHANGED", "player"); Open(weapon)
Is(weapon, "12404=5m 20749=-", "a low stone")
mock.wait(61); Tick(); Is(weapon, "12404=4m 20749=-", "the stone counts down")
weapons[17] = 50; enchants[1] = { 1500000, 2628 }; mock.fire("UNIT_INVENTORY_CHANGED", "player")
Is(weapon, "12404=- 20749=25m", "a bare off hand with oil on the main hand")
-- The hand the icon is for comes first.
enchants = { { 1500000, 2628 }, { 240000, 2628 } }; mock.fire("UNIT_INVENTORY_CHANGED", "player")
enchants[2] = { 1800000, 2628 }; mock.fire("UNIT_INVENTORY_CHANGED", "player")
enchants[2] = { 240000, 2628 }; mock.fire("UNIT_INVENTORY_CHANGED", "player"); assert(weapon.hint:find("off hand"))
Open(weapon); Is(weapon, "12404=- 20749=4m", "both hands")
enchants = { false, false }; mock.fire("UNIT_INVENTORY_CHANGED", "player"); Is(weapon, "12404=- 20749=-", "no enchant")
-- An enchant whose ID or time is secret gives no time.
enchants[1] = { SECRET, 2628 }; Close(weapon); Open(weapon); Is(weapon, "12404=- 20749=-", "a secret time")
enchants[1] = { 1500000, SECRET }; Close(weapon); Open(weapon); Is(weapon, "12404=- 20749=-", "a secret enchant")

-- Shaman imbues, spells instead of items: any rank on either hand.
local imbue = ScarletUIClassBuffWeaponImbue
enchants = { { 1200000, 284 }, false }; mock.fire("UNIT_INVENTORY_CHANGED", "player")
assert(imbue.shown and imbue.hint:find("off hand")); Open(imbue)
Is(imbue, "8017=- 8024=- 8232=20m", "imbues", "")
mock.wait(61); Tick(); Is(imbue, "8017=- 8024=- 8232=19m", "imbues count down", "")

-- Camp items: a time if using one ever leaves its buff on the player.
bags = { KIT }; ScarletUI.db.global.remindersPage = "camp"; mock.fire("BAG_UPDATE_DELAYED")
local camp = ScarletUICampCooking
Open(camp); Is(camp, KIT .. "=-", "camp"); Close(camp)
Up(KIT, 600); Open(camp); Is(camp, KIT .. "=10m", "camp buff")
auras[KIT] = SECRET; Close(camp); Open(camp); Is(camp, KIT .. "=-", "a secret buff")
auras[KIT] = { expirationTime = SECRET, duration = SECRET }; Close(camp); Open(camp); Is(camp, KIT .. "=-", "a secret time")

print("PASS: every choice in a reminder's open list whose buff is up shows its time left and counts down, keeping its count; missing or unreadable buffs show none")

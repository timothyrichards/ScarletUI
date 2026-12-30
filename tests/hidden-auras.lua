-- Run from the addon root: lua tests/hidden-auras.lua
-- Forever and Retail hide auras from addons out of combat too (encounters, keystone
-- dungeons, PvP matches, a reload in a fight). A lookup by index then raises "Auras
-- cannot be accessed when secret", one by name or spell ID answers with nothing, as if
-- the buff were missing. The reminders stay quiet, raise nothing, and look again when
-- the game says a restriction ended. Seal Slots keeps its count.
local mock = dofile("tests/mock.lua")

local ELIXIR, FLASK, CHILI, GROG, JUJU, FOOD = 9187, 13510, 12217, 18269, 12451, 5000
-- [item] = { subclass, use spell }
local ITEMS = { [ELIXIR] = { 2, 11334 }, [FLASK] = { 3, 17626 }, [CHILI] = { 5, 15852 }, [GROG] = { 5, 22789 },
    [JUJU] = { 5, 16323 }, [FOOD] = { 5, 5001 } }
local WELL_FED, WILD, THORNS, BLOCKER = 19705, 1126, 467, 99
local NAMES = { [WELL_FED] = "Well Fed", [WILD] = "Mark of the Wild", [THORNS] = "Thorns" }
local INACTIVE, ACTIVATING = 0, 1
-- "asked": C_Secrets says auras are hidden. "refused": it doesn't, and every lookup errors.
-- "nothing to ask": the same on a client without C_Secrets.
local MODES = { "asked", "refused", "nothing to ask" }

local function Run(client, mode)
    mock.reset()
    local hidden, auras, reads = false, {}, 0
    local function What(why) return ("%s, %s: %s"):format(client, mode, why) end
    local function Name(id) return NAMES[id] or "Spell " .. id end
    local function Refuse()
        reads = reads + 1
        if hidden then error("Auras cannot be accessed when secret while tainted by 'ScarletUI'", 0) end
    end
    -- By name or spell ID: nothing while hidden, or refused as by index.
    local function Hidden()
        if mode ~= "asked" then Refuse() end
        return hidden
    end
    C_UnitAuras = {
        GetPlayerAuraBySpellID = function(id) if not Hidden() then return auras[id] end end,
        GetAuraDataBySpellName = function(_, name)
            if Hidden() then return end
            for id, aura in pairs(auras) do if Name(id) == name then return aura end end
        end,
        GetAuraDataByIndex = function(_, index)
            Refuse()
            local ids = {}
            for id in pairs(auras) do ids[#ids + 1] = id end
            table.sort(ids)
            return auras[ids[index]]
        end,
    }
    C_Secrets = mode ~= "nothing to ask" and { ShouldAurasBeSecret = function() return mode == "asked" and hidden end } or nil
    C_RestrictedActions = {}
    Enum = { AddOnRestrictionState = { Inactive = INACTIVE, Activating = ACTIVATING, Active = 2 } }
    SPELL_FAILED_AURA_BOUNCED = "A more powerful spell is already active"
    local bags = { ELIXIR, FLASK, CHILI, GROG, JUJU, FOOD }
    C_Item = {
        GetItemInfo = function(id) return "item" .. id, nil, nil, 1, 1 end,
        GetItemInfoInstant = function(id) return id, nil, nil, nil, "icon" .. id, 0, ITEMS[id] and ITEMS[id][1] or 5 end,
        GetItemSpell = function(id) return Name(ITEMS[id][2]), ITEMS[id][2] end,
        GetItemCount = function() return 1 end,
    }
    BACKPACK_CONTAINER, NUM_BAG_SLOTS = 0, 0
    C_Container = { GetContainerNumSlots = function() return #bags end, GetContainerItemID = function(_, slot) return bags[slot] end }
    C_Spell = {
        GetSpellName = Name, GetSpellTexture = function(id) return "spell" .. id end,
        GetSpellDescription = function(id) return id == ITEMS[FOOD][2] and "you will become well fed" or "text" end,
        IsSpellUsable = function() return true, false end, IsSpellInRange = function() return true end,
        IsSpellPassive = function() return false end,
    }
    IsPlayerSpell = function(id) return id == WILD or id == THORNS end
    UnitClass = function() return "Druid", "DRUID" end
    UnitLevel = function() return 60 end
    UnitIsDeadOrGhost = function() return false end
    UnitAffectingCombat = function() return InCombatLockdown() end
    UnitIsConnected = function() return true end
    UnitIsUnit = function() return false end
    UnitName = function() return "Me" end
    IsInRaid = function() return false end
    IsInGroup = function() return false end
    IsControlKeyDown = function() return false end
    IsResting = function() return false end
    GameTooltip = CreateFrame("GameTooltip", "GameTooltip")
    LibStub = function() return { New = function(_, _, defaults) return defaults end } end
    mock.client(client)
    ScarletUI = {}
    dofile("Modules/Helpers.lua")
    dofile("Modules/Database.lua")
    ScarletUI.db = { global = ScarletUI.defaults.global, char = {} }
    ScarletUI.db.global.classBuffReminders = { markOfTheWild = { enabled = true }, thorns = { enabled = true }, omenOfClarity = {} }
    dofile("Modules/Reminders.lua")
    -- A flask and an elixir replace each other on Retail: only one of them asks there.
    local exclusive = client == "RETAIL"

    local icons
    local function Shown()
        local names = {}
        for _, icon in ipairs(icons) do
            if icon.shown then names[#names + 1] = icon.name:gsub("ScarletUI", "") end
        end
        return table.concat(names, " ")
    end
    local function Is(expected, why)
        assert(Shown() == expected, What(("%s: shows [%s], not [%s]"):format(why, Shown(), expected)))
    end
    local function Up(spells, left)
        auras = {}
        for _, id in ipairs(spells) do auras[id] = { spellId = id, name = Name(id), expirationTime = GetTime() + left, duration = 900 } end
        mock.fire("UNIT_AURA", "player")
        mock.wait(1) -- the class buffs wait for a burst to end
    end
    local function Hide(on) hidden = on end
    -- The game's word that a restriction changed; nothing else fires.
    local function Restriction(state) mock.fire("ADDON_RESTRICTION_STATE_CHANGED", 1, state) end
    -- Everything the icons listen to.
    local function EveryEvent()
        for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "BAG_UPDATE_DELAYED", "PLAYER_ALIVE", "PLAYER_LEVEL_UP", "SPELLS_CHANGED" }) do
            mock.fire(event)
        end
        mock.fire("UNIT_AURA", "player")
        mock.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", ITEMS[FOOD][2])
        mock.wait(1)
    end

    -- A reload while auras are hidden: the icons are made and look, and stay quiet.
    Hide(true)
    ScarletUI:SetupXPFood()
    ScarletUI:SetupFlaskReminder()
    ScarletUI:SetupElixirReminder()
    ScarletUI:SetupChiliReminder()
    ScarletUI:SetupDrinkReminder()
    ScarletUI:SetupOtherConsumables()
    ScarletUI:SetupClassBuffs()
    icons = { ScarletUIXPFood, ScarletUIFlaskReminder, ScarletUIElixirReminder, ScarletUIChiliReminder,
        ScarletUIDrinkReminder, ScarletUIOtherConsumables, ScarletUIClassBuffMarkOfTheWild, ScarletUIClassBuffThorns }
    assert(#icons == 8, What("an icon is missing"))
    Is("", "after a reload with auras hidden")
    EveryEvent()
    Is("", "events with auras hidden")
    -- About to be restricted is no reason to look; the end of it is.
    reads = 0
    Restriction(ACTIVATING)
    assert(reads == 0, What("looked as a restriction started"))
    Restriction(INACTIVE)
    Is("", "one of two restrictions ended")

    local ALL = exclusive and "XPFood FlaskReminder ChiliReminder DrinkReminder ClassBuffMarkOfTheWild ClassBuffThorns"
        or "XPFood FlaskReminder ElixirReminder ChiliReminder DrinkReminder OtherConsumables ClassBuffMarkOfTheWild ClassBuffThorns"
    Hide(false)
    Restriction(INACTIVE)
    Is(ALL, "missing buffs once readable")
    -- Icons that could read everything don't look again.
    reads = 0
    Restriction(INACTIVE)
    assert(reads == 0, What("looked again with nothing unread"))

    -- Buffs up and buffs running out: neither is claimed missing or low while hidden.
    local BUFFS = { WELL_FED, ITEMS[ELIXIR][2], ITEMS[FLASK][2], ITEMS[CHILI][2], ITEMS[GROG][2], ITEMS[JUJU][2], WILD, THORNS }
    Up(BUFFS, 900)
    Is("", "all up")
    Hide(true); EveryEvent(); Is("", "all up, hidden")
    -- The timers that watch for a buff turning low run out while hidden.
    mock.wait(800); Is("", "turning low, hidden")
    Hide(false); Restriction(INACTIVE)
    local low = Shown()
    assert(low:find("XPFood") and low:find("ChiliReminder") and low:find("DrinkReminder"), What("low once readable: " .. low))
    assert(ScarletUIDrinkReminder.hint:find("Running low"), What("the low hint"))
    -- An open list's times: none while they can't be read.
    ScarletUIDrinkReminder.scripts.PostClick(ScarletUIDrinkReminder, "LeftButton")
    ScarletUIDrinkReminder.scripts.PostClick(ScarletUIDrinkReminder, "LeftButton")
    Hide(true)
    ScarletUIDrinkReminder.scripts.PostClick(ScarletUIDrinkReminder, "LeftButton")
    ScarletUIXPFood.scripts.PostClick(ScarletUIXPFood, "LeftButton")
    ScarletUIFlaskReminder.scripts.PostClick(ScarletUIFlaskReminder, "LeftButton")
    EveryEvent(); Is("", "low, hidden")

    -- A refusal while hidden teaches no blocker; one learned before keeps.
    Hide(false); bags = { ELIXIR }; Up({ BLOCKER }, 900); mock.fire("BAG_UPDATE_DELAYED")
    local function Bounce()
        mock.wait(5)
        mock.fire("UNIT_SPELLCAST_FAILED", "player", "cast", ITEMS[ELIXIR][2])
        mock.fire("UI_ERROR_MESSAGE", 1, SPELL_FAILED_AURA_BOUNCED)
    end
    Hide(true); Bounce(); Hide(false); Restriction(INACTIVE)
    assert(ScarletUIElixirReminder.shown, What("a refusal while hidden taught something"))
    Bounce(); assert(not ScarletUIElixirReminder.shown, What("blocked"))
    Hide(true); EveryEvent(); Hide(false); Restriction(INACTIVE)
    assert(not ScarletUIElixirReminder.shown, What("the blocker was forgotten while hidden"))

    -- Hidden on through the end of a fight: quiet, then back.
    bags = { GROG }; Up({}, 0); mock.fire("BAG_UPDATE_DELAYED")
    assert(ScarletUIDrinkReminder.shown, What("before the fight"))
    mock.fire("PLAYER_REGEN_DISABLED"); mock.combat(true); Hide(true)
    mock.fire("UNIT_AURA", "player"); Restriction(INACTIVE)
    mock.combat(false); mock.fire("PLAYER_REGEN_ENABLED"); Is("", "after a fight, still hidden")
    Hide(false); Restriction(INACTIVE)
    assert(ScarletUIDrinkReminder.shown, What("after the fight, readable"))
    assert(#mock.errors == 0, mock.errors[1])
end

for _, client in ipairs({ "FOREVER", "RETAIL" }) do
    for _, mode in ipairs(MODES) do Run(client, mode) end
end

-- Seal Slots: hidden auras leave its count of the seal's stacks alone.
do
    mock.reset()
    local ECHO, hidden, stacks = 1311701, true, 2
    local function Refuse() if hidden then error("Auras cannot be accessed when secret", 0) end end
    C_Secrets = { ShouldAurasBeSecret = function() return hidden end }
    C_UnitAuras = {
        GetPlayerAuraBySpellID = function(id)
            if not hidden and id == ECHO then return { applications = stacks, expirationTime = 100, auraInstanceID = 7 } end
        end,
        GetBuffDataByIndex = function(_, index)
            Refuse()
            return index == 1 and { name = "Seal of Fury" } or nil
        end,
        GetAuraDataByAuraInstanceID = Refuse,
    }
    C_Spell = { GetSpellName = function(id) return "Seal " .. id end, GetSpellTexture = function() end }
    C_SpellBook = { IsSpellKnown = function() return true end }
    UnitClass = function() return "Paladin", "PALADIN" end
    LibStub = function() return { New = function(_, _, defaults) return defaults end } end
    SlashCmdList = {}
    mock.client("FOREVER")
    ScarletUI = {}
    dofile("Modules/Helpers.lua")
    dofile("Modules/Database.lua")
    ScarletUI.db = { global = ScarletUI.defaults.global, char = {} }
    dofile("Modules/Gimmicks.lua")
    local slots = ScarletUI.db.global.gimmicks.sealSlots
    slots.enabled = true
    ScarletUI:SetupSealSlots()
    local function Counts()
        local lines = {}
        for _, line in ipairs(slots.log) do lines[#lines + 1] = line:match("echoes (.*)") end
        return lines
    end
    mock.fire("UNIT_AURA", "player", {})
    assert(#Counts() == 0, "Seal Slots counted hidden auras")
    hidden = false; mock.fire("UNIT_AURA", "player", {})
    assert(#Counts() == 1 and Counts()[1]:find("1311701x2", 1, true), "Seal Slots didn't count once readable")
    hidden = true; mock.fire("UNIT_AURA", "player", {}); mock.fire("PLAYER_REGEN_ENABLED")
    mock.combat(true); mock.fire("UNIT_AURA", "player", {}); mock.combat(false)
    assert(#Counts() == 1, "hidden auras changed Seal Slots' count")
    hidden, stacks = false, 3; mock.fire("UNIT_AURA", "player", {})
    assert(#Counts() == 2 and Counts()[2]:find("counted Seal 1311656 2", 1, true), "Seal Slots lost its count: " .. tostring(Counts()[2]))
end

-- Every aura lookup in the add-on goes through ScarletUI.ReadAura. Allowed besides:
-- Seal Slots' probe (its own pcall) and the nameplate icons of the clients that never
-- hide auras (tests/nameplates.lua checks that Forever doesn't reach them).
local ALLOWED = {
    ["Modules/Gimmicks.lua"] = { ["C_UnitAuras.GetAuraDataByAuraInstanceID"] = 1 },
    ["Modules/Nameplates.lua"] = { UnitDebuff = 2, UnitBuff = 2 },
}
local files = { ["ScarletUI.lua"] = true }
for _, profile in pairs(mock.PROFILES) do
    for line in io.lines(profile.toc) do
        local path = line:match("^(Modules\\[%w_]+%.lua)")
        if path then files[(path:gsub("\\", "/"))] = true end
    end
end
for path in pairs(files) do
    local file = assert(io.open(path, "rb"))
    local text = file:read("*a"):gsub("%-%-[^\n]*", "")
    file:close()
    local found = {}
    local function Count(call) found[call] = (found[call] or 0) + 1 end
    -- Called, or handed to pcall; `C_UnitAuras.GetX and` only asks whether it exists.
    for call in text:gmatch("(C_UnitAuras%.Get%w+)%s*[%(,]") do Count(call) end
    for call in text:gmatch("%f[%w_%.:](Unit%w+)%s*%(") do
        if call == "UnitAura" or call == "UnitBuff" or call == "UnitDebuff" then Count(call) end
    end
    for call in text:gmatch("AuraUtil%.%w+") do Count(call) end
    for call, count in pairs(found) do
        assert(count == (ALLOWED[path] or {})[call], path .. " looks auras up with " .. call .. ": use ScarletUI.ReadAura")
    end
end

print("PASS: while the game hides auras the reminders raise nothing, claim nothing, and look again once it stops")

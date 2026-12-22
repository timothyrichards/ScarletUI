-- Run from the addon root: lua tests/elixir-blocked.lua
-- Elixirs and flasks the game refuses because a stronger buff is up ("A more
-- powerful spell is already active"): left out until that buff ends. Which buff
-- it was is learned from the refusal, on every client.
local mock = dofile("tests/mock.lua")

local NOT_READY = "Item is not ready yet."
local AGILITY, SAGES, LESSER_SAGES, TITANS, WISDOM = 9187, 13447, 250101, 13510, 13511
local MIGHT, GREATER_MIGHT, DEVOTION, FORT, MOUNT = 25291, 25916, 10293, 10938, 23214 -- other buffs
-- { name, subclass, required level, use spell name (the item's unless given) };
-- a use spell has the item's ID.
local ITEMS = {
    [AGILITY] = { "Elixir of Greater Agility", 2, 38 },
    [SAGES] = { "Elixir of the Sages", 2, 44 },
    [LESSER_SAGES] = { "Lesser Elixir of the Sages", 2, 30, "Elixir of the Sages" },
    [TITANS] = { "Flask of the Titans", 3, 50 },
    [WISDOM] = { "Flask of Distilled Wisdom", 3, 50 },
}

local function Run(client, messageFirst)
    mock.reset()
    mock.client(client)
    SPELL_FAILED_AURA_BOUNCED = "A more powerful spell is already active"
    GameTooltip = CreateFrame("GameTooltip", "GameTooltip")
    BACKPACK_CONTAINER, NUM_BAG_SLOTS = 0, 4
    local bags, auras, secret = {}, {}, false
    C_Item = {
        GetItemInfoInstant = function(id) return id, nil, nil, nil, "icon" .. id, 0, ITEMS[id][2] end,
        GetItemInfo = function(id) return ITEMS[id][1], nil, nil, ITEMS[id][3] + 5, ITEMS[id][3] end,
        GetItemSpell = function(id) return ITEMS[id][4] or ITEMS[id][1], id end,
        GetItemCount = function() return 1 end,
    }
    C_Container = {
        GetContainerNumSlots = function(bag) return bag == 0 and #bags or 0 end,
        GetContainerItemID = function(_, slot) return bags[slot] end,
    }
    C_Spell = { GetSpellName = function() end, GetSpellTexture = function() end }
    local function Name(id) return ITEMS[id] and (ITEMS[id][4] or ITEMS[id][1]) or "Buff " .. id end
    local function Aura(id) return { spellId = id, name = Name(id), expirationTime = 0, duration = 0 } end
    local function Readable() assert(not InCombatLockdown(), "aura read in combat") end
    C_UnitAuras = {
        GetPlayerAuraBySpellID = function(id)
            Readable()
            return tContains(auras, id) and Aura(id) or nil
        end,
        GetAuraDataBySpellName = function(_, name)
            Readable()
            for _, id in ipairs(auras) do if Name(id) == name then return Aura(id) end end
        end,
        GetAuraDataByIndex = function(unit, index, filter)
            Readable()
            assert(unit == "player" and filter == "HELPFUL")
            if secret and auras[index] then return { spellId = mock.SECRET, name = mock.SECRET } end
            return auras[index] and Aura(auras[index])
        end,
    }
    UnitLevel = function() return 60 end
    UnitIsDeadOrGhost = function() return false end
    UnitAffectingCombat = function() return InCombatLockdown() end
    IsControlKeyDown = function() return false end

    ScarletUI = { db = { global = {
        xpFoodModule = {}, flaskReminderModule = { enabled = true, split = true }, elixirReminderModule = { enabled = true },
    } } }
    dofile("Modules/Helpers.lua")
    dofile("Modules/Reminders.lua")
    ScarletUI:SetupFlaskReminder()
    ScarletUI:SetupElixirReminder()
    local flask, icon = ScarletUIFlaskReminder, ScarletUIElixirReminder

    local function Check(button, itemID, why)
        why = client .. ": " .. why
        if not itemID then return assert(not button.shown, why) end
        assert(button.shown and button.itemID == itemID, why)
        assert(button.attributes.macrotext2 == "/use item:" .. itemID, why)
    end
    local function List(button) return table.concat(button.items, ",") end
    local function Bags(...) bags = { ... }; mock.fire("BAG_UPDATE_DELAYED") end
    local function Auras(...) auras = { ... }; mock.fire("UNIT_AURA", "player") end
    -- A use the game turned down with `message`.
    local function Fail(itemID, message)
        local function Failed() mock.fire("UNIT_SPELLCAST_FAILED", "player", "Cast", itemID) end
        local function Message() mock.fire("UI_ERROR_MESSAGE", 51, message) end
        if messageFirst then Message(); Failed() else Failed(); Message() end
    end
    local function Refuse(itemID) Fail(itemID, SPELL_FAILED_AURA_BOUNCED) end

    -- Usable: reminded about, whatever other buffs are up.
    Auras(MIGHT)
    Bags(AGILITY)
    Check(icon, AGILITY, "a usable elixir is reminded about")
    -- Blocked: gone, and still gone after unrelated updates and a fight.
    Refuse(AGILITY)
    Check(icon, nil, "a blocked elixir is not shown")
    assert(List(icon) == "", "a blocked elixir is not in the list")
    Auras(MIGHT, FORT)
    Bags(AGILITY)
    mock.fire("PLAYER_REGEN_DISABLED"); mock.combat(true)
    mock.combat(false); mock.fire("PLAYER_REGEN_ENABLED")
    Check(icon, nil, "a blocked elixir stays away while the buff is up")
    -- The buff ends: back; it is cast again: blocked without another try.
    Auras(FORT)
    Check(icon, AGILITY, "the reminder is back once the blocking buff ends")
    Auras(FORT, MIGHT)
    Check(icon, nil, "a known blocker blocks again at once")

    -- A usable elixir in the bags is offered instead, even with the blocked one
    -- picked; the blocked one is back at its place in line afterwards.
    ScarletUI.db.global.elixirReminderModule.item = AGILITY
    Bags(AGILITY, SAGES)
    Check(icon, SAGES, "the usable elixir is offered")
    assert(List(icon) == tostring(SAGES), "only the usable elixir is listed")
    Auras(FORT)
    Check(icon, AGILITY, "the pick is back once the buff ends")
    ScarletUI.db.global.elixirReminderModule.item = nil

    -- A stronger buff that blocks an elixir blocks its weaker copies too.
    mock.wait(5)
    Bags(SAGES, LESSER_SAGES)
    Refuse(SAGES)
    Check(icon, nil, "a weaker copy of a blocked elixir is not offered")
    Auras()
    Check(icon, SAGES, "back after its blocker ended")

    -- Several buffs up: which one blocks isn't known, so any that ends brings it
    -- back, and the next refusal leaves that one out.
    mock.wait(5)
    Auras(MOUNT, DEVOTION)
    Bags(SAGES)
    Refuse(SAGES)
    Check(icon, nil, "blocked with several buffs up")
    Auras(DEVOTION)
    Check(icon, SAGES, "back when any of them ends")
    mock.wait(5)
    Refuse(SAGES)
    Check(icon, nil, "blocked by the one left")
    Auras(DEVOTION, MIGHT)
    Check(icon, nil, "blocked by it beside any other buff")
    Auras(MIGHT, MOUNT)
    Check(icon, SAGES, "back once the one left ends")

    -- Two different blockers at different times, an unrelated buff up at both:
    -- that buff alone never blocks, and each blocker still does.
    mock.wait(5)
    Bags(WISDOM)
    Auras(MIGHT, DEVOTION)
    Refuse(WISDOM)
    Check(flask, nil, "blocked by the first blocker")
    Auras(DEVOTION)
    Check(flask, WISDOM, "back once the first blocker ends")
    Auras(GREATER_MIGHT, DEVOTION)
    mock.wait(5)
    Refuse(WISDOM)
    Check(flask, nil, "blocked by the second blocker")
    Auras(DEVOTION)
    Check(flask, WISDOM, "back once the second blocker ends, the unrelated buff still up")
    Auras(MIGHT, DEVOTION)
    Check(flask, nil, "the first blocker is still known")
    -- Drunk beside the unrelated buff: ruled out of both, so each blocks alone.
    Auras(WISDOM, DEVOTION)
    Auras(GREATER_MIGHT)
    Check(flask, nil, "the second blocker blocks without the unrelated buff")
    Auras(MIGHT)
    Check(flask, nil, "so does the first")
    Auras(DEVOTION)
    Check(flask, WISDOM, "the unrelated buff does not")

    -- Drinking it beside a buff rules that buff out.
    mock.wait(5)
    Bags(SAGES)
    Auras(MIGHT)
    Refuse(SAGES)
    Check(icon, nil, "blocked by Might")
    Auras()
    Auras(SAGES, MIGHT)
    Auras(MIGHT)
    Check(icon, SAGES, "a buff its own was up beside does not block it")

    -- Any other failure, or the message about another spell, hides nothing.
    mock.wait(5)
    Auras(MIGHT)
    Bags(SAGES)
    Fail(SAGES, NOT_READY)
    Check(icon, SAGES, "another failure does not hide it")
    mock.wait(5)
    Refuse(133)
    Check(icon, SAGES, "a refusal of another spell does not hide it")
    mock.wait(5)
    mock.fire("UNIT_SPELLCAST_FAILED", "player", "Cast", SAGES)
    mock.wait(5)
    mock.fire("UI_ERROR_MESSAGE", 51, SPELL_FAILED_AURA_BOUNCED)
    Check(icon, SAGES, "a message long after the failure does not hide it")
    -- Clicked again at once: the message was the first elixir's, not the next one's.
    if not messageFirst then
        mock.wait(5)
        Auras(FORT)
        Bags(AGILITY, SAGES)
        Refuse(SAGES)
        Check(icon, AGILITY, "the next one after a refusal")
        mock.fire("UNIT_SPELLCAST_FAILED", "player", "Cast", AGILITY)
        Check(icon, AGILITY, "a refusal counts for one elixir only")
        Auras()
    end

    -- Flasks have the same fault and the same fix.
    mock.wait(5)
    Auras(FORT)
    Bags(TITANS, WISDOM)
    Refuse(WISDOM)
    Check(flask, TITANS, "the usable flask is offered")
    mock.wait(5)
    Refuse(TITANS)
    Check(flask, nil, "blocked flasks are not shown")
    -- Where flasks and elixirs exclude each other, a blocked flask holds none back.
    Bags(TITANS, WISDOM, AGILITY)
    Check(icon, AGILITY, "a blocked flask does not hold the elixirs back")
    Auras()
    assert(flask.shown, client .. ": flasks are back once the buff ends")

    -- Refused in combat, where buffs aren't read: nothing learned, nothing breaks.
    mock.wait(5)
    Bags(LESSER_SAGES)
    Auras(MIGHT)
    mock.fire("PLAYER_REGEN_DISABLED"); mock.combat(true)
    Refuse(LESSER_SAGES)
    mock.combat(false); mock.fire("PLAYER_REGEN_ENABLED")
    Check(icon, LESSER_SAGES, "a refusal in combat teaches nothing")

    -- Forever's secret values: unreadable buffs and messages teach nothing.
    if issecretvalue then
        mock.wait(5)
        secret = true
        Refuse(LESSER_SAGES)
        secret = false
        mock.fire("UI_ERROR_MESSAGE", 51, mock.SECRET)
        mock.fire("UNIT_SPELLCAST_FAILED", "player", "Cast", mock.SECRET)
        Check(icon, LESSER_SAGES, "secret buffs teach nothing")
    end
end

for _, client in ipairs(mock.CLIENTS) do
    Run(client, false)
    Run(client, true)
end

print("PASS: an elixir or flask a stronger buff blocks is left out until that buff ends, a usable one is offered instead, and other failures hide nothing")

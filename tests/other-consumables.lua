-- Run from the addon root: lua tests/other-consumables.lua
-- The other lasting consumables' one icon on every client: what it lists, what a
-- click uses, which buffs hold which others back (the drink icons' included), and
-- its switch.
local mock = dofile("tests/mock.lua")

local JUJU_POWER, JUJU_MIGHT, JUJU_GUILE, FIREWATER, DISTILLED = 12451, 12460, 12458, 12820, 246948
local ROIDS, SCORPOK, CORTEX, SPIRIT_ZANZA, SHEEN = 8410, 8412, 8423, 20079, 20080
local ARTHAS, BLACK_LABEL, GROG, STR_IV, STR_III = 9088, 21151, 18269, 10310, 4426
local GIANTS, MONGOOSE, TITANS, CHILI, FOOD = 9206, 13452, 13510, 12217, 5000
local FRUITCAKE, STONESHIELD, FLURRY, ROOT = 21215, 13455, 12450, 5206 -- holiday food, short potion, 20 seconds, Bogling Root
-- { use spell, subclass, required level, class, buff's length }
local ITEMS = {
    [5001] = { 5001, 5, 1, 0, 900 }, [5002] = { 5002, 5, 1, 0, 900 }, -- more food
    [JUJU_POWER] = { 16323, 0, 0, 12, 1800 }, [JUJU_MIGHT] = { 16329, 0, 0, 12, 600 }, [JUJU_GUILE] = { 16327, 0, 0, 12, 1800 },
    [FIREWATER] = { 17038, 2, 45, 0, 1800 }, [DISTILLED] = { 17038, 2, 45, 0, 1800 }, [ARTHAS] = { 11371, 2, 38, 0, 1800 },
    [ROIDS] = { 10667, 8, 0, 0, 3600 }, [SCORPOK] = { 10669, 8, 0, 0, 3600 }, [CORTEX] = { 10692, 8, 0, 0, 3600 },
    [SPIRIT_ZANZA] = { 24382, 8, 55, 0, 7200 }, [SHEEN] = { 24417, 8, 55, 0, 7200 },
    [BLACK_LABEL] = { 25804, 5, 0, 0, 900 }, [GROG] = { 22789, 8, 0, 0, 900 },
    [STR_IV] = { 12179, 4, 55, 0, 1800 }, [STR_III] = { 8120, 4, 40, 0, 1800 },
    [GIANTS] = { 11405, 2, 38, 0, 3600 }, [MONGOOSE] = { 17538, 2, 46, 0, 3600 }, [TITANS] = { 17626, 3, 50, 0, 7200 },
    [CHILI] = { 15852, 5, 25, 0, 600 }, [FOOD] = { 5000, 5, 1, 0, 900 },
    [FRUITCAKE] = { 25990, 5, 1, 0, 900 }, [STONESHIELD] = { 17540, 1, 46, 0, 120 }, [FLURRY] = { 16322, 0, 0, 12, 20 }, [ROOT] = { 5665, 0, 0, 0, 600 },
}

for _, client in ipairs(mock.CLIENTS) do
    mock.reset()
    SPELL_FAILED_AURA_BOUNCED = "A more powerful spell is already active"
    local bags, auras, affecting, loadingItem, level, secret = {}, {}, false, nil, 60, false
    -- Every item listed in the bags is known; elixirs are plain consumables on Era.
    local function Info(id)
        if id == loadingItem then return end
        return "item" .. id, nil, nil, 50, ITEMS[id] and ITEMS[id][3] or 1
    end
    local function Instant(id)
        local item = ITEMS[id] or { 1, 0, 0, 0 }
        return id, nil, nil, nil, "icon" .. id, item[4], item[2]
    end
    local function ItemSpell(id) return "Spell " .. (ITEMS[id] and ITEMS[id][1] or id), ITEMS[id] and ITEMS[id][1] or id end
    C_Item = { GetItemInfo = Info, GetItemInfoInstant = Instant, GetItemSpell = ItemSpell, GetItemCount = function() return 3 end }
    BACKPACK_CONTAINER, NUM_BAG_SLOTS = 0, 0
    C_Container = { GetContainerNumSlots = function() return #bags end, GetContainerItemID = function(_, slot) return bags[slot] end }
    C_Spell = { GetSpellName = function(id) return id == 19705 and "Well Fed" or "Spell " .. id end,
        GetSpellTexture = function(id) return "spell" .. id end,
        GetSpellDescription = function(id) return id >= FOOD and id <= 5002 and "you will become well fed" or "text" end }
    local function Readable() assert(not InCombatLockdown() and not affecting, client .. ": aura read in combat") end
    C_UnitAuras = {
        GetPlayerAuraBySpellID = function(id) Readable(); return auras[id] end,
        GetAuraDataBySpellName = function(_, name) Readable(); for id, aura in pairs(auras) do if "Spell " .. id == name then return aura end end end,
        GetAuraDataByIndex = function(_, index)
            Readable()
            if secret then return mock.SECRET end
            local ids = {}
            for id in pairs(auras) do ids[#ids + 1] = id end
            table.sort(ids)
            return auras[ids[index]]
        end,
    }
    UnitLevel = function() return level end
    UnitIsDeadOrGhost = function() return false end
    UnitAffectingCombat = function() return InCombatLockdown() or affecting end
    IsControlKeyDown = function() return false end
    IsResting = function() return false end
    GameTooltip = CreateFrame("GameTooltip", "GameTooltip")
    LibStub = function() return { New = function(_, _, defaults) return defaults end } end
    mock.client(client)
    ScarletUI = {}
    dofile("Modules/Helpers.lua")
    dofile("Modules/Database.lua")
    ScarletUI.db = { global = ScarletUI.defaults.global, char = {} }
    local global = ScarletUI.db.global
    dofile("Modules/Reminders.lua")
    dofile("Modules/Options.lua")
    assert(global.otherConsumablesModule.enabled == true, client .. ": on by default")
    for _, name in ipairs({ "Flask", "Elixir", "Chili" }) do ScarletUI["Setup" .. name .. "Reminder"](ScarletUI) end
    ScarletUI:SetupXPFood()
    ScarletUI:SetupOtherConsumables()
    local flask, elixir, chili, food = ScarletUIFlaskReminder, ScarletUIElixirReminder, ScarletUIChiliReminder, ScarletUIXPFood
    local other = ScarletUIOtherConsumables
    local later = client == "TBC" or client == "MOP" or client == "RETAIL" -- battle and guardian elixirs

    local function Bags(...) bags = { ... }; mock.fire("BAG_UPDATE_DELAYED") end
    -- Item ID = seconds left on its buff.
    local function Up(left)
        auras = {}
        for id, seconds in pairs(left or {}) do
            auras[ITEMS[id][1]] = { spellId = ITEMS[id][1], expirationTime = GetTime() + seconds, duration = ITEMS[id][5] }
        end
        mock.fire("UNIT_AURA", "player")
    end
    local function Asks(itemID, why)
        why = ("%s: %s (asks for %s)"):format(client, why, tostring(other.shown and other.itemID))
        assert(other.shown == (itemID ~= nil), why)
        if itemID then assert(other.itemID == itemID and other.attributes.macrotext2 == "/use [@player] item:" .. itemID, why) end
    end
    local function Buttons()
        local found = {}
        for _, frame in ipairs(mock.frames) do
            if frame.parent and frame.parent.parent == other and frame.itemID and frame.shown and frame ~= other then found[#found + 1] = frame end
        end
        return found
    end
    local function Lists(...)
        local wanted, got = { ... }, {}
        for _, id in ipairs(other.items) do got[id] = true end
        assert(#other.items == #wanted, client .. ": lists " .. #other.items .. ", not " .. #wanted)
        for _, id in ipairs(wanted) do assert(got[id], client .. ": list lacks " .. id) end
    end

    -- Only what is in the bags, and never holiday food, potions, chili or food.
    Asks(nil, "empty bags")
    Bags(FRUITCAKE, STONESHIELD, FLURRY, CHILI, FOOD, MONGOOSE)
    Asks(nil, "nothing of its own")
    assert(chili.shown and food.shown and elixir.shown, client .. ": the other icons are as before")
    Bags(JUJU_POWER, CORTEX, FRUITCAKE, STONESHIELD, FLURRY, CHILI)
    Asks(JUJU_POWER, "the first missing"); Lists(JUJU_POWER, CORTEX)

    -- One of each group at a time.
    local function Exclusive(a, b, why)
        Bags(a, b); Up()
        Asks(a, why)
        Up({ [a] = ITEMS[a][5] }); Asks(nil, why .. ", first up")
        Up({ [b] = ITEMS[b][5] }); Asks(nil, why .. ", second up")
        Lists(a, b)
    end
    Exclusive(ROIDS, SCORPOK, "Blasted Lands")
    Exclusive(SPIRIT_ZANZA, SHEEN, "Zanza")
    Exclusive(JUJU_POWER, STR_IV, "juju and scroll")
    Exclusive(STR_IV, STR_III, "ranks of a scroll")
    Bags(BLACK_LABEL, GROG); Up(); Asks(nil, "drinks have their own icon")
    Bags(BLACK_LABEL, GROG, SHEEN); Asks(SHEEN, "beside drinks"); Lists(SHEEN)
    -- Different groups are asked for one after the other.
    Bags(JUJU_POWER, ROIDS); Up({ [JUJU_POWER] = 1800 })
    Asks(not later and ROIDS or nil, "R.O.I.D.S. beside Juju Power")
    Bags(ROIDS, CORTEX); Up({ [ROIDS] = 3600 }); Asks(nil, "still one Blasted Lands buff")
    Bags(JUJU_POWER, JUJU_GUILE); Up({ [JUJU_POWER] = 1800 }); Asks(JUJU_GUILE, "battle beside guardian")

    -- Against the elixir and flask icons: what they ask for or is up holds it back.
    Bags(JUJU_POWER, GIANTS); Up()
    assert(elixir.shown and elixir.itemID == GIANTS); Asks(nil, "the elixir icon asks for Strength")
    Up({ [GIANTS] = 3600 }); Asks(nil, "Elixir of Giants up")
    Bags(JUJU_POWER); Asks(nil, "Elixir of Giants up, none left")
    Up({ [JUJU_POWER] = 100 }); Asks(JUJU_POWER, "low")
    Bags(JUJU_POWER, GIANTS); Asks(nil, "low, but the elixir icon asks")
    Bags(JUJU_POWER, MONGOOSE); Up(); Asks(not later and JUJU_POWER or nil, "Mongoose asked for")
    Up({ [MONGOOSE] = 3600 }); Asks(not later and JUJU_POWER or nil, "Mongoose up")
    Bags(JUJU_POWER, TITANS); Up(); assert(flask.shown); Asks(not later and JUJU_POWER or nil, "a flask asked for")
    Up({ [TITANS] = 7200 }); Asks(not later and JUJU_POWER or nil, "a flask up")
    -- With the elixir icon off nothing waits for it.
    local page = ScarletUI:GetRemindersSettingsPage(global, 1)
    Bags(JUJU_POWER, GIANTS); Up()
    page.args.elixir.set(nil, false); Asks(JUJU_POWER, "the elixir icon off")
    page.args.elixir.set(nil, true); Asks(nil, "the elixir icon back on")
    page.args.elixir.set(nil, false)
    Bags(JUJU_MIGHT, FIREWATER); Up(); Asks(JUJU_MIGHT, "Juju Might first"); Up({ [FIREWATER] = 1800 }); Asks(nil, "Firewater up")
    Bags(DISTILLED); Up(); Asks(DISTILLED, "Distilled Firewater"); Up({ [FIREWATER] = 1800 }); Asks(nil, "the same buff")
    page.args.elixir.set(nil, true)
    -- What the client counts as an elixir is the elixir icon's: asked for once.
    Bags(ARTHAS); Up(); assert(elixir.shown); Asks(nil, "Gift of Arthas on the elixir icon")

    -- Low: the time on the icon; turning low needs no event.
    Bags(ROIDS); Up({ [ROIDS] = 1000 }); Asks(nil, "not low yet")
    mock.wait(402); Asks(ROIDS, "low by itself"); assert(other.hint:find("Running low"), client .. ": low hint")

    -- The list: a secure button each, whose click uses it on the player and picks it.
    Bags(ROIDS, CORTEX, JUJU_GUILE); Up({ [JUJU_GUILE] = 1700 })
    Asks(ROIDS, "R.O.I.D.S. first")
    other.scripts.PostClick(other, "LeftButton")
    local buttons = Buttons()
    assert(#buttons == 3, client .. ": three choices")
    for _, button in ipairs(buttons) do
        assert(button.template == "SecureActionButtonTemplate" and button.attributes.type == "macro" and not button.scripts.OnClick
            and button.attributes.macrotext == "/use [@player] item:" .. button.itemID, client .. ": a choice's click uses it")
        local time
        for _, frame in ipairs(mock.frames) do
            if frame.parent == button.time and frame.isRegion then time = button.time.shown and frame.text or nil end
        end
        assert(time == (button.itemID == JUJU_GUILE and "29m" or nil), client .. ": time left on " .. button.itemID)
    end
    for _, button in ipairs(buttons) do
        if button.itemID == CORTEX then button.scripts.PostClick(button, "LeftButton") end
    end
    Up(); Asks(CORTEX, "the picked one first in its group")
    Up({ [CORTEX] = 3600 }); Asks(not later and JUJU_GUILE or nil, "then the next group")
    global.otherConsumablesModule.items = {}

    -- Where the choices sit: one column above the icon, the new list's wrapping after 10.
    local function Placed(icon, count, columns)
        assert(#icon.items == count, client .. ": " .. #icon.items .. " choices, not " .. count)
        for index, itemID in ipairs(icon.items) do
            local point
            for _, frame in ipairs(mock.frames) do
                if frame.parent and frame.parent.parent == icon and frame.itemID == itemID and frame.shown then point = frame.points[#frame.points] end
            end
            local x, y = 0, 4 + (index - 1) * 40
            if columns and index > 10 then x, y = 40, 4 + (index - 11) * 40 end
            assert(point[1] == "BOTTOM" and point[2] == icon and point[3] == "TOP" and point[4] == x and point[5] == y,
                ("%s: choice %d at %s, %s"):format(client, index, tostring(point[4]), tostring(point[5])))
        end
    end
    Up()
    if client ~= "VANILLA" then Bags(GIANTS, MONGOOSE, ARTHAS); Placed(elixir, 3) end
    Bags(FOOD, 5001, 5002); Placed(food, 3)
    Bags(JUJU_POWER, JUJU_MIGHT, JUJU_GUILE, FIREWATER, DISTILLED, ROIDS, SCORPOK, CORTEX, SPIRIT_ZANZA, SHEEN, ARTHAS, ROOT)
    Placed(other, 12, true)

    -- Refused for a stronger buff: left out until that ends.
    Bags(ROIDS); Up()
    auras[99] = { spellId = 99, expirationTime = 0, duration = 0 }
    mock.fire("UNIT_SPELLCAST_FAILED", "player", "cast", 10667)
    mock.fire("UI_ERROR_MESSAGE", 1, SPELL_FAILED_AURA_BOUNCED); Asks(nil, "refused")
    Up(); Asks(ROIDS, "the blocker gone")

    -- Level, loading data, combat, unreadable buffs.
    Bags(SHEEN); level = 54; mock.fire("PLAYER_LEVEL_UP", 54); Asks(nil, "level 54")
    level = 60; loadingItem = SHEEN; mock.fire("PLAYER_LEVEL_UP", 60); Asks(nil, "loading")
    loadingItem = nil; mock.fire("GET_ITEM_INFO_RECEIVED", SHEEN); Asks(SHEEN, "loaded")
    other.scripts.PostClick(other, "LeftButton")
    mock.fire("PLAYER_REGEN_DISABLED"); mock.combat(true); mock.fire("UNIT_AURA", "player"); Asks(nil, "in combat")
    mock.combat(false); mock.fire("PLAYER_REGEN_ENABLED"); Asks(SHEEN, "after combat")
    if issecretvalue then
        secret = true; mock.fire("UNIT_AURA", "player"); Asks(nil, "secret buffs"); secret = false
        affecting = true; other.Update(); Asks(nil, "combat starting"); affecting = false
    end
    other.Update(); Asks(SHEEN, "readable again")

    -- Its switch, which leaves the others alone.
    Bags(SHEEN, CHILI, FOOD)
    page.args.otherConsumables.set(nil, false); Asks(nil, "switched off"); assert(chili.shown and food.shown)
    page.args.otherConsumables.set(nil, true); Asks(SHEEN, "switched on")
    page.args.chili.set(nil, false); assert(not chili.shown); Asks(SHEEN, "the chili's switch is its own")

    -- The page off before the icon existed: off, and back on with the page.
    local function Login()
        ScarletUI.otherConsumablesFrame = nil
        ScarletUI:SetupOtherConsumables()
        other = ScarletUIOtherConsumables
    end
    global.otherConsumablesModule = { enabled = true, items = {} }
    global.settingsMasters = { remindersSettings = { xpFood = true } }
    Login(); Asks(nil, "off with the page")
    assert(global.settingsMasters.remindersSettings.otherConsumables == true, client .. ": back on with the page")
    global.settingsMasters.remindersSettings, global.otherConsumablesModule.enabled = nil, true
    Login(); Asks(SHEEN, "carried once")
end

print("PASS: one icon asks for the other consumables in the bags, one per kind of buff, and its list uses them on the player")

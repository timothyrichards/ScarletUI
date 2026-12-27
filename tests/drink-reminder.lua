-- Run from the addon root: lua tests/drink-reminder.lua
-- The stat drinks' own icon on every client: beside the other consumables' icon,
-- one drink at a time, its list, its switch, and what it takes over from the
-- shared icon the drinks were on.
local mock = dofile("tests/mock.lua")

local BLACK_LABEL, GROG, DARK, DARK_FOREVER, LIGHT = 21151, 18269, 21114, 287972, 20709
local JUJU, SHEEN = 12451, 20080
local SPELLS = { [BLACK_LABEL] = 25804, [GROG] = 22789, [DARK] = 25722, [DARK_FOREVER] = 25722, [LIGHT] = 25037,
    [JUJU] = 16323, [SHEEN] = 24417 }

for _, client in ipairs(mock.CLIENTS) do
    mock.reset()
    SPELL_FAILED_AURA_BOUNCED = "A more powerful spell is already active"
    local bags, auras, loadingItem, affecting, secret = {}, {}, nil, false, false
    C_Item = {
        GetItemInfo = function(id) if id ~= loadingItem then return "item" .. id, nil, nil, 1, 1 end end,
        GetItemInfoInstant = function(id) return id, nil, nil, nil, "icon" .. id, 0, 5 end,
        GetItemSpell = function(id) return "Spell " .. SPELLS[id], SPELLS[id] end,
        GetItemCount = function() return 3 end,
    }
    BACKPACK_CONTAINER, NUM_BAG_SLOTS = 0, 0
    C_Container = { GetContainerNumSlots = function() return #bags end, GetContainerItemID = function(_, slot) return bags[slot] end }
    C_Spell = { GetSpellName = function(id) return "Spell " .. id end, GetSpellTexture = function(id) return "spell" .. id end,
        GetSpellDescription = function() return "text" end }
    local function Readable() assert(not InCombatLockdown() and not affecting, client .. ": aura read in combat") end
    C_UnitAuras = {
        GetPlayerAuraBySpellID = function(id) Readable(); return auras[id] end,
        GetAuraDataBySpellName = function() Readable() end,
        GetAuraDataByIndex = function(_, index)
            Readable()
            if secret then return mock.SECRET end
            local ids = {}
            for id in pairs(auras) do ids[#ids + 1] = id end
            table.sort(ids)
            return auras[ids[index]]
        end,
    }
    UnitLevel = function() return 60 end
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

    local drink, other
    -- A login with these saved settings; no `saved` is a fresh install.
    local function Login(shared, saved, masters)
        global.otherConsumablesModule = shared or { enabled = true, items = {} }
        global.drinkReminderModule = saved or { enabled = true }
        global.settingsMasters = masters
        ScarletUI.drinkReminderFrame, ScarletUI.otherConsumablesFrame = nil, nil
        ScarletUI:SetupDrinkReminder()
        ScarletUI:SetupOtherConsumables()
        drink, other = ScarletUIDrinkReminder, ScarletUIOtherConsumables
    end
    local function Bags(...) bags = { ... }; mock.fire("BAG_UPDATE_DELAYED") end
    -- Item ID = seconds left on its buff.
    local function Up(left)
        auras = {}
        for id, seconds in pairs(left or {}) do
            auras[SPELLS[id]] = { spellId = SPELLS[id], expirationTime = GetTime() + seconds, duration = 900 }
        end
        mock.fire("UNIT_AURA", "player")
    end
    local function Asks(itemID, why)
        why = ("%s: %s (asks for %s)"):format(client, why, tostring(drink.shown and drink.itemID))
        assert(drink.shown == (itemID ~= nil), why)
        if itemID then assert(drink.itemID == itemID and drink.attributes.macrotext2 == "/use [@player] item:" .. itemID, why) end
    end
    assert(global.drinkReminderModule.enabled == true, client .. ": on by default")
    Login()
    local page = ScarletUI:GetRemindersSettingsPage(global, 1)
    -- Black Label is plain alcohol on Mists and Retail, as Dark and Light are on Retail.
    local classic = client ~= "MOP" and client ~= "RETAIL"

    -- Its own icon, beside the shared one, which never lists a drink.
    Asks(nil, "empty bags")
    Bags(GROG, JUJU, SHEEN); Asks(GROG, "the grog beside a juju and Zanza")
    assert(other.shown and other.itemID == JUJU and #other.items == 2, client .. ": the shared icon has the juju and Zanza only")
    assert(drink.points[#drink.points][4] < other.points[#other.points][4], client .. ": side by side")
    Bags(GROG); assert(not other.shown, client .. ": the shared icon asks for no drink")
    Bags(BLACK_LABEL, JUJU); Asks(classic and BLACK_LABEL or nil, "Black Label")
    Bags(DARK_FOREVER); Asks(DARK_FOREVER, "Rumsey Rum Dark's second item")
    Up({ [DARK] = 900 }); Asks(nil, "the same buff from either Dark")

    if classic then
        Bags(LIGHT, GROG, BLACK_LABEL); Up(); Asks(BLACK_LABEL, "the strongest carried")
        assert(#drink.items == 3, client .. ": lists all three")
        -- One up is enough, in the bags or not, until it is low.
        for _, id in ipairs({ LIGHT, GROG, BLACK_LABEL, DARK }) do Up({ [id] = 900 }); Asks(nil, "one up: " .. id) end
        Up({ [GROG] = 300 }); Asks(nil, "not low yet")
        mock.wait(80); Asks(BLACK_LABEL, "low by itself"); assert(drink.hint:find("Running low"), client .. ": low hint")
        Up({ [DARK] = 100 }); Asks(BLACK_LABEL, "low, none of it left")
        page.args.reminderLowMinutes.set(nil, 0); Asks(nil, "low reminders off")
        page.args.reminderLowMinutes.set(nil, 10); Asks(BLACK_LABEL, "low reminders on")

        -- The list: a click drinks it and picks it.
        Up(); drink.scripts.PostClick(drink, "LeftButton")
        local buttons = 0
        for _, frame in ipairs(mock.frames) do
            if frame.applied and frame.shown and frame.parent.parent == drink then
                buttons = buttons + 1
                assert(frame.template == "SecureActionButtonTemplate" and frame.attributes.macrotext == "/use [@player] item:" .. frame.itemID)
                if frame.itemID == GROG then frame.scripts.PostClick(frame, "LeftButton") end
            end
        end
        assert(buttons == 3 and global.drinkReminderModule.item == GROG, client .. ": picked from the list")
        Asks(GROG, "the picked one first")
        Up({ [BLACK_LABEL] = 100 }); Asks(GROG, "the picked one when another is low")
        Bags(LIGHT, BLACK_LABEL); Up(); Asks(BLACK_LABEL, "none of the picked one left")

        -- Refused for a stronger buff: left out until that ends. Otherwise: last in line.
        Bags(GROG, LIGHT); auras[99] = { spellId = 99, expirationTime = 0, duration = 0 }
        mock.fire("UNIT_SPELLCAST_FAILED", "player", "cast", SPELLS[GROG])
        Asks(LIGHT, "failed: the next one")
        mock.fire("UI_ERROR_MESSAGE", 1, SPELL_FAILED_AURA_BOUNCED); Asks(LIGHT, "refused: the next one")
        Bags(GROG); Asks(nil, "refused, nothing else")
        Up(); Asks(GROG, "the blocker gone")
    end

    -- Loading data, combat, unreadable buffs.
    Up(); Bags(); loadingItem = GROG; Bags(GROG); Asks(nil, "loading")
    loadingItem = nil; mock.fire("GET_ITEM_INFO_RECEIVED", GROG); Asks(GROG, "loaded")
    mock.fire("PLAYER_REGEN_DISABLED"); mock.combat(true); mock.fire("UNIT_AURA", "player"); Asks(nil, "in combat")
    mock.combat(false); mock.fire("PLAYER_REGEN_ENABLED"); Asks(GROG, "after combat")
    if issecretvalue then
        secret = true; mock.fire("UNIT_AURA", "player"); Asks(nil, "secret buffs"); secret = false
        affecting = true; drink.Update(); Asks(nil, "combat starting"); affecting = false
        drink.Update(); Asks(GROG, "readable again")
    end

    -- Its switch hides only it, and the shared icon's leaves it alone.
    Bags(GROG, JUJU)
    assert(page.args.drinks.name == "Stat Drinks" and not page.args.drinks.hidden() and page.args.drinks.get())
    page.args.drinks.set(nil, false); Asks(nil, "switched off"); assert(other.shown, client .. ": only the drink icon hides")
    page.args.drinks.set(nil, true); Asks(GROG, "switched on")
    page.args.otherConsumables.set(nil, false); Asks(GROG, "the shared icon off"); assert(not other.shown)

    -- The update: the pick saved on the shared icon is still the one asked for.
    Bags(DARK_FOREVER, GROG, JUJU)
    Login(); Asks(DARK_FOREVER, "no pick saved: the strongest")
    Login({ enabled = true, carried = true, items = { drink = GROG, str = JUJU } })
    Asks(GROG, "the pick from before the update")
    assert(global.otherConsumablesModule.items.drink == nil and global.otherConsumablesModule.items.str == JUJU, client .. ": only the drink's pick moves")
    Login(global.otherConsumablesModule, global.drinkReminderModule); Asks(GROG, "the pick at the next login")
    -- The shared icon switched off: no drinks were asked for, and none are now, until switched on.
    Login({ enabled = false, carried = true, items = {} }); Asks(nil, "off with the shared icon")
    global.drinkReminderModule.enabled = true
    Login(global.otherConsumablesModule, global.drinkReminderModule); Asks(DARK_FOREVER, "carried once")
    -- The page off: back on with it, unless the shared icon was off before that.
    Login({ enabled = false, carried = true, items = {} }, nil, { remindersSettings = { otherConsumables = true } })
    Asks(nil, "off with the page"); assert(global.settingsMasters.remindersSettings.drinks == true, client .. ": back on with the page")
    Login({ enabled = false, carried = true, items = {} }, nil, { remindersSettings = { otherConsumables = false } })
    assert(global.settingsMasters.remindersSettings.drinks == false, client .. ": stays off with the page back on")
    Login(nil, nil, { remindersSettings = { xpFood = true } })
    Asks(nil, "page off before either icon"); assert(global.settingsMasters.remindersSettings.drinks == true)
end

print("PASS: stat drinks have their own icon and switch, one drink at a time, and keep the pick saved on the shared icon")

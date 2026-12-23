-- Run from the addon root: lua tests/chili-reminder.lua
-- Dragonbreath Chili's reminder on every client: its own icon while the bags
-- hold it and its buff is missing or low, apart from Well Fed, with its own
-- switch, under the same rules as the other consumables.
local mock = dofile("tests/mock.lua")
local CHILI, BUFF, FOOD, WELL_FED = 12217, 15852, 5000, 19705

for _, client in ipairs(mock.CLIENTS) do
    mock.reset()
    local bags, auras, affecting, dead, resting, level = {}, {}, false, false, false, 60
    local function Readable() assert(not InCombatLockdown() and not affecting, client .. ": aura read in combat") end
    local NAMES = { [BUFF] = "Dragonbreath Chili", [WELL_FED] = "Well Fed" }
    local TEXTS = {
        [BUFF] = "Occasionally belch flame at enemies struck in melee for the next 10 min.",
        [FOOD] = "If you spend at least 10 seconds eating you will become well fed.",
    }
    local function ItemInfo(id) return "item" .. id, nil, nil, 35, id == CHILI and 25 or 1 end
    local function Instant(id) return id, nil, nil, nil, "icon" .. id, 0, 5 end
    local function ItemSpell(id) return "use", id == CHILI and BUFF or id end
    C_Item = { GetItemInfo = ItemInfo, GetItemInfoInstant = Instant, GetItemSpell = ItemSpell, GetItemCount = function() return 18 end }
    GetItemInfo, GetItemInfoInstant, GetItemSpell, GetItemCount = ItemInfo, Instant, ItemSpell, C_Item.GetItemCount
    BACKPACK_CONTAINER, NUM_BAG_SLOTS = 0, 0
    C_Container = { GetContainerNumSlots = function() return #bags end, GetContainerItemID = function(_, slot) return bags[slot] end }
    C_Spell = { GetSpellName = function(id) return NAMES[id] end, GetSpellTexture = function(id) return "spell" .. id end,
        GetSpellDescription = function(id) return TEXTS[id] end }
    GetSpellInfo, GetSpellTexture, GetSpellDescription = C_Spell.GetSpellName, C_Spell.GetSpellTexture, C_Spell.GetSpellDescription
    C_UnitAuras = {
        GetPlayerAuraBySpellID = function(id) Readable(); return auras[id] end,
        GetAuraDataBySpellName = function(_, name) Readable(); for id, aura in pairs(auras) do if NAMES[id] == name then return aura end end end,
    }
    UnitLevel = function() return level end
    UnitIsDeadOrGhost = function() return dead end
    UnitAffectingCombat = function() return InCombatLockdown() or affecting end
    IsControlKeyDown = function() return false end
    IsResting = function() return resting end
    GameTooltip = CreateFrame("GameTooltip", "GameTooltip")
    LibStub = function() return { New = function(_, _, defaults) return defaults end } end
    mock.client(client)
    ScarletUI = {}
    dofile("Modules/Helpers.lua")
    dofile("Modules/Database.lua")
    ScarletUI.db = { global = ScarletUI.defaults.global, char = {} }
    dofile("Modules/Reminders.lua")
    dofile("Modules/Options.lua")
    assert(ScarletUI.db.global.chiliReminderModule.enabled == true, client .. ": on by default")
    bags = { CHILI, FOOD }
    ScarletUI:SetupXPFood()
    ScarletUI:SetupChiliReminder()
    local food, chili = ScarletUIXPFood, ScarletUIChiliReminder
    local function Is(chiliShown, foodShown, why)
        assert(chili.shown == chiliShown and food.shown == foodShown, client .. ": " .. why)
    end
    local function Buffs(chiliLeft, foodLeft)
        auras = { [BUFF] = chiliLeft and { spellId = BUFF, expirationTime = GetTime() + chiliLeft, duration = 600 } or nil,
            [WELL_FED] = foodLeft and { spellId = WELL_FED, expirationTime = GetTime() + foodLeft, duration = 900 } or nil }
        mock.fire("UNIT_AURA", "player")
    end

    -- Both missing: both show, side by side, and the chili is no food.
    Is(true, true, "both missing")
    assert(chili.itemID == CHILI and chili.texture.file == "icon12217" and chili.count.text == 18)
    assert(chili.template == "SecureActionButtonTemplate" and chili.attributes.type2 == "macro"
        and chili.attributes.macrotext2 == "/use item:12217", client .. ": a click eats it")
    assert(#food.items == 1 and food.items[1] == FOOD and not ScarletUI.BuffFoodLevel(CHILI), client .. ": the chili is no food")
    assert(food.points[#food.points][4] < chili.points[#chili.points][4])
    -- Neither hides the other.
    Buffs(600, nil); Is(false, true, "the chili's buff leaves the food")
    Buffs(nil, 900); Is(true, false, "Well Fed leaves the chili")
    Buffs(600, 900); Is(false, false, "both up")
    -- It turns low by itself: under a quarter of its 10 minutes.
    mock.wait(440); Is(false, false, "not low yet")
    mock.wait(12); assert(chili.shown and chili.hint:find("Running low"), client .. ": low")
    -- Unreadable counts as buffed; a secret end is never low.
    if issecretvalue then
        auras = { [BUFF] = mock.SECRET }; mock.fire("UNIT_AURA", "player"); assert(not chili.shown, "secret buff")
        auras = { [BUFF] = { expirationTime = mock.SECRET, duration = mock.SECRET } }
        mock.fire("UNIT_AURA", "player"); assert(not chili.shown, "secret time")
        -- Combat started, not locked down yet: nothing is read (Readable).
        affecting = true; chili.Update(); assert(not chili.shown); affecting = false
    end
    -- The rules of the other consumables: combat, death, resting, level, bags.
    Buffs(); Is(true, true, "missing again")
    mock.fire("PLAYER_REGEN_DISABLED"); mock.combat(true)
    mock.fire("UNIT_AURA", "player"); Is(false, false, "in combat")
    mock.combat(false); mock.fire("PLAYER_REGEN_ENABLED"); Is(true, true, "after combat")
    dead = true; mock.fire("PLAYER_DEAD"); Is(false, false, "dead")
    dead = false; mock.fire("PLAYER_UNGHOST"); Is(true, true, "alive")
    resting = true; mock.fire("PLAYER_UPDATE_RESTING"); Is(false, false, "resting")
    resting = false; mock.fire("PLAYER_UPDATE_RESTING"); Is(true, true, "out of the inn")
    level = 24; mock.fire("PLAYER_LEVEL_UP", 24); Is(false, true, "level 24")
    level = 25; mock.fire("PLAYER_LEVEL_UP", 25); Is(true, true, "level 25")
    bags = { CHILI }; mock.fire("BAG_UPDATE_DELAYED"); Is(true, false, "only the chili")
    bags = { FOOD }; mock.fire("BAG_UPDATE_DELAYED"); Is(false, true, "no chili")
    bags = { CHILI, FOOD }; mock.fire("BAG_UPDATE_DELAYED"); Is(true, true, "both in the bags")
    -- Its switch, and the food's, are their own.
    local page = ScarletUI:GetRemindersSettingsPage(ScarletUI.db.global, 1)
    assert(not page.hidden() and page.args.chili.name == "Dragonbreath Chili" and not page.args.chili.hidden() and page.args.chili.get())
    page.args.chili.set(nil, false); Is(false, true, "its switch off")
    page.args.chili.set(nil, true); Is(true, true, "its switch on")
    page.args.xpFood.set(nil, false); Is(true, false, "the food's switch off")
    -- Low Buff Minutes reaches it.
    Buffs(100); assert(chili.shown)
    page.args.reminderLowMinutes.set(nil, 0); assert(not chili.shown)
    page.args.reminderLowMinutes.set(nil, 10)

    -- The Reminders page switched off before the chili had an icon: it stays off,
    -- and is put back with the page, as SetSettingsPageEnabled does from the saved keys.
    local global = ScarletUI.db.global
    local function Login()
        ScarletUI.chiliReminderFrame = nil
        ScarletUI:SetupChiliReminder()
        chili = ScarletUIChiliReminder
        page = ScarletUI:GetRemindersSettingsPage(global, 1)
    end
    Buffs()
    global.chiliReminderModule, global.settingsMasters = { enabled = true }, { remindersSettings = { xpFood = true } }
    Login()
    assert(not chili.shown and not page.args.chili.get(), client .. ": off with the page")
    assert(global.settingsMasters.remindersSettings.chili == true, client .. ": back on with the page")
    page.args.chili.set(nil, global.settingsMasters.remindersSettings.chili)
    global.settingsMasters.remindersSettings = nil
    assert(chili.shown, client .. ": the page back on")
    -- Only once: turned on elsewhere while the page is off, it stays on.
    global.settingsMasters.remindersSettings = {}
    Login(); assert(chili.shown and page.args.chili.get(), client .. ": carried twice")
    -- With the page on nothing is carried.
    global.chiliReminderModule, global.settingsMasters = { enabled = true }, nil
    Login(); assert(chili.shown and global.settingsMasters == nil, client .. ": page on")
end

print("PASS: Dragonbreath Chili has its own reminder on every client, shown while its buff is missing or low, eaten with a click, independent of Well Fed, with its own switch")

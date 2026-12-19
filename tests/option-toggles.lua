-- Run from the addon root: lua tests/option-toggles.lua
-- Every on/off switch in the settings, on every client: the whole addon is
-- loaded from its TOC (with the Ace libraries) on tests/mock.lua, set up as at
-- login, and each toggle in Options() is set on and off. Each must save the
-- value it was given and run its on-change code without an error. Each must
-- also show in the settings window when its group is opened by path (as
-- links do): on the right page, and the right tab of a page with tabs. So
-- must every other setting (sliders, dropdowns, buttons). Each client's page
-- list is the one expected, with no page or header that shows nothing, and
-- every page a link pointed at before the 1.43 regroup still opens where the
-- client has its settings.
local mock = dofile("tests/mock.lua")
local function noop() end

-- The files a TOC or XML file loads, in order.
local function Files(path, list)
    list = list or {}
    local dir = path:match("^(.*/)") or ""
    local file = assert(io.open(path, "r"))
    local text = file:read("*a")
    file:close()
    if path:match("%.toc$") then
        for line in text:gmatch("[^\r\n]+") do
            if line:match("^[%w]") then
                local name = line:gsub("\\", "/")
                if name:match("%.xml$") then Files(name, list) else list[#list + 1] = name end
            end
        end
    else
        text = text:gsub("<!%-%-.-%-%->", "")
        for kind, name in text:gmatch("<(%a+) file=\"([^\"]+)\"") do
            name = dir .. name:gsub("\\", "/")
            if kind == "Script" then list[#list + 1] = name elseif kind == "Include" then Files(name, list) end
        end
    end
    return list
end

-- The WoW API the addon reads while loading and setting up.
local function Fakes()
    local function Frame(name, kind) return CreateFrame(kind or "Frame", name, UIParent) end
    local function Const(value) return function() return value end end
    -- Unit and player.
    UnitFactionGroup = Const("Horde")
    UnitName = Const("Tester")
    -- A hunter: the Auto Shot band and dead zone are theirs, and Trueshot Aura
    -- gives the Reminders page a class buff switch.
    UnitClass = function() return "Hunter", "HUNTER", 3 end
    UnitRace = Const("Tauren")
    UnitLevel = Const(20)
    UnitExists = function(unit) return unit == "player" end
    UnitIsUnit = function(a, b) return a == b end
    UnitIsPlayer, UnitIsConnected = Const(true), Const(true)
    UnitIsDeadOrGhost, UnitIsDead, UnitAffectingCombat, UnitOnTaxi, UnitIsAFK = Const(false), Const(false), Const(false), Const(false), Const(false)
    UnitHealth, UnitHealthMax, UnitPower, UnitPowerMax = Const(100), Const(100), Const(100), Const(100)
    UnitPowerType = function() return 0, "MANA" end
    UnitXP, UnitXPMax = Const(100), Const(1000)
    GetXPExhaustion = Const(nil)
    IsXPUserDisabled, IsPlayerAtEffectiveMaxLevel = Const(false), Const(false)
    GetMaxPlayerLevel = Const(60)
    IsInRaid, IsInGroup, IsInInstance, IsResting = Const(false), Const(false), Const(false), Const(false)
    GetNumGroupMembers, GetNumSubgroupMembers = Const(0), Const(0)
    IsShiftKeyDown, IsControlKeyDown, IsAltKeyDown, IsModifiedClick = Const(false), Const(false), Const(false), Const(false)
    IsPlayerMoving, SpellIsTargeting, CursorHasItem = Const(false), Const(false), Const(false)
    GetCursorInfo, GetNumLootItems = noop, Const(0)
    GetMoney = Const(12345)
    GetLocale = Const("enUS")
    GetRealZoneText = Const("Mulgore")
    time = os.time
    RequestTimePlayed = noop
    GetScreenWidth, GetScreenHeight = Const(1920), Const(1080)
    -- Spells and items.
    local known = { [19506] = "Trueshot Aura" }
    local spells = {
        GetSpellName = function(id) return known[id] end, GetSpellTexture = Const(nil), IsSpellUsable = Const(true),
        IsSpellInRange = Const(nil), IsSpellPassive = Const(false), GetSpellDescription = Const(""),
        GetSpellCooldown = function() return { startTime = 0, duration = 0, isEnabled = true, isActive = false } end,
        GetSpellPowerCost = Const(nil),
    }
    C_Spell = spells
    GetSpellInfo, GetSpellTexture, GetSpellDescription = spells.GetSpellName, noop, Const("")
    GetSpellCooldown = function() return 0, 0, 1 end
    local function Known(id) return known[id] ~= nil end
    IsPlayerSpell, IsSpellKnown, IsPassiveSpell, IsUsableSpell, IsSpellInRange = Known, Known, Const(nil), Const(true), Const(nil)
    C_SpellBook = { IsSpellKnown = Known }
    C_UnitAuras = { GetAuraDataBySpellName = noop, GetPlayerAuraBySpellID = noop,
        GetAuraDataByAuraInstanceID = noop, GetBuffDataByIndex = noop, GetAuraDataByIndex = noop }
    UnitBuff, UnitDebuff = noop, noop
    local items = { GetItemInfo = noop, GetItemInfoInstant = noop, GetItemCount = Const(0), GetItemSpell = noop,
        GetDetailedItemLevelInfo = noop, GetItemQualityColor = function() return 1, 1, 1, "ffffffff" end }
    C_Item = items
    GetItemInfo, GetItemInfoInstant, GetItemCount, GetItemSpell, GetDetailedItemLevelInfo = noop, noop, Const(0), noop, noop
    GetInventoryItemID, GetInventoryItemLink, GetInventoryItemTexture = noop, noop, noop
    GetInventorySlotInfo = Const(1)
    GetWeaponEnchantInfo = Const(false)
    GetAverageItemLevel = function() return 0, 0, 0 end
    ItemLocation = { CreateFromBagAndSlot = function() return { IsValid = Const(false) } end,
        CreateFromEquipmentSlot = function() return { IsValid = Const(false) } end }
    C_Container = {
        GetContainerNumSlots = Const(0), GetContainerItemID = noop, GetContainerItemInfo = noop,
        GetContainerItemLink = noop, GetContainerNumFreeSlots = Const(0), GetContainerItemQuestInfo = noop,
        GetSortBagsRightToLeft = Const(false), SetSortBagsRightToLeft = noop,
        GetInsertItemsLeftToRight = Const(false), SetInsertItemsLeftToRight = noop,
        ContainerIDToInventoryID = Const(20), SortBags = noop, GetContainerItemCooldown = noop,
    }
    C_Bank = { FetchPurchasedBankTabIDs = Const({}), CanViewBank = Const(false) }
    GetNumBankSlots = Const(0)
    C_EquipmentSet = { GetEquipmentSetIDs = Const({}), GetEquipmentSetInfo = noop, GetItemIDs = Const({}),
        GetItemLocations = Const({}), AssignSpecToEquipmentSet = noop, GetEquipmentSetAssignedSpec = noop }
    C_TransmogOutfitInfo = { GetOutfitsInfo = Const({}), GetActiveOutfitID = noop }
    BACKPACK_CONTAINER, NUM_BAG_SLOTS, BANK_CONTAINER, NUM_BANKBAGSLOTS, KEYRING_CONTAINER = 0, 4, -1, 6, -2
    -- Professions.
    GetProfessions = noop
    GetProfessionInfo = noop
    GetNumSkillLines = Const(0)
    GetSkillLineInfo = noop
    C_SkillInfo = { GetSkillLineInfoByID = noop }
    C_TradeSkillUI = { GetAllRecipeIDs = Const({}), GetRecipeSchematic = noop, GetRecipeInfo = noop }
    -- Character, combat and UI.
    C_EditMode = { GetLayouts = function() return { layouts = {}, activeLayout = 1 } end, SaveLayouts = noop }
    Enum = setmetatable({}, { __index = function(t, key)
        t[key] = setmetatable({}, { __index = function(e, k) e[k] = 0; return 0 end })
        return t[key]
    end })
    GroupLootContainer = Frame("GroupLootContainer")
    GroupLootContainer_Update = noop
    GetActionBarToggles = function() return false, false, false, false, false, false, false end
    SetActionBarToggles, MultiActionBar_Update = noop, noop
    C_NamePlate = { GetNamePlates = Const({}), GetNamePlateForUnit = noop }
    C_SpecializationInfo = { GetActiveSpecGroup = Const(1), GetCombatConfigIDForSpecGroup = noop }
    -- Enough for the talent build guide to set up (its card shows on Forever).
    C_Traits = { GetTreeNodes = Const({}), GetGroupDisplayInfoByTreeID = Const({}), GetTreeCurrencyInfo = Const({}) }
    C_TooltipInfo = { GetBagItem = noop, GetInventoryItem = noop, GetHyperlink = noop }
    TooltipDataProcessor = { AddTooltipPostCall = noop }
    EventRegistry = { RegisterCallback = noop, TriggerEvent = noop }
    Menu = { ModifyMenu = noop }
    C_AddOns = { IsAddOnLoaded = Const(false), GetAddOnMetadata = noop, LoadAddOn = noop, DisableAddOn = noop,
        GetNumAddOns = Const(0), GetAddOnInfo = noop }
    -- The AddOn List, open, so the CPU panel's switch shows and hides it.
    C_AddOnProfiler = { IsEnabled = Const(true), GetAddOnMetric = Const(0), GetApplicationMetric = Const(0),
        GetOverallMetric = Const(0) }
    AddonList = Frame("AddonList")
    C_CVar = { GetCVarInfo = noop, GetCVar = noop, SetCVar = noop, GetCVarDefault = noop }
    GetCVar, SetCVar, GetCVarDefault, GetCVarInfo = noop, noop, noop, noop
    GetMouseFoci = Const({})
    C_Minimap = { GetNumTrackingTypes = Const(0), GetTrackingInfo = noop, SetTracking = noop }
    C_Map = { GetBestMapForUnit = noop, GetMapInfo = noop, GetMapLevels = noop }
    C_QuestLog = { GetNumQuestLogEntries = Const(0), GetInfo = noop, ReadyForTurnIn = Const(false) }
    GetQuestLogRewardXP = Const(0)
    C_PaperDollInfo = { GetInspectItemLevel = Const(0) }
    C_Texture = { GetAtlasInfo = noop }
    PlaySound, PlaySoundFile, StopSound, MuteSoundFile, UnmuteSoundFile = noop, noop, noop, noop, noop
    SOUNDKIT = setmetatable({}, { __index = Const(1) })
    StaticPopupDialogs, StaticPopup_Show, StaticPopup_Hide, StaticPopup_Visible = {}, noop, noop, noop
    SlashCmdList, UISpecialFrames = {}, {}
    ReloadUI, ShowUIPanel, HideUIPanel, ToggleCharacter = noop, noop, noop, noop
    hooksecurefunc(_G, "ToggleCharacter", noop)
    CopyTable = function(t)
        local copy = {}
        for k, v in pairs(t) do copy[k] = type(v) == "table" and CopyTable(v) or v end
        return copy
    end
    RAID_CLASS_COLORS = setmetatable({}, { __index = Const({ r = 1, g = 1, b = 1, colorStr = "ffffffff" }) })
    ITEM_QUALITY_COLORS = setmetatable({}, { __index = Const({ r = 1, g = 1, b = 1, hex = "|cffffffff" }) })
    for _, name in ipairs({ "GameTooltip", "ItemRefTooltip" }) do Frame(name, "GameTooltip") end
    for _, name in ipairs({ "Minimap", "WorldFrame", "CharacterFrame", "PaperDollFrame", "GameMenuFrame",
        "BankFrame", "MerchantFrame", "PlayerFrame", "ChatFrame1", "WorldMapFrame", "InspectFrame",
        "StatusTrackingBarManager", "CharacterLevelText" }) do
        Frame(name)
    end
    CHAT_FRAMES, NUM_CHAT_WINDOWS = { "ChatFrame1" }, 1
    GetChatWindowInfo = Const("General")
    FCF_SetChatWindowFontSize, FCF_OpenNewWindow, FCFDock_SelectWindow = noop, noop, noop
    ChatFrame_AddMessageGroup, ChatFrame_RemoveMessageGroup, ChatFrame_RemoveAllMessageGroups = noop, noop, noop
    ChatFrame_AddChannel, ChatFrame_RemoveChannel = noop, noop
    -- Ace's needs: the character key, login, the AddOns settings panel, chat output.
    GetRealmName, GetCurrentRegion = Const("Realm"), Const(1)
    UnitNameUnmodified = UnitName
    GetCurrentRegionName = Const("US")
    GetAddOnMetadata = noop
    IsLoggedIn = Const(false)
    Settings = { RegisterCanvasLayoutCategory = function(_, name) return { ID = name, GetID = function(c) return c.ID end } end,
        RegisterCanvasLayoutSubcategory = function(_, _, name) return { ID = name } end, RegisterAddOnCategory = noop,
        GetCategory = function(id) return { ID = id } end, OpenToCategory = noop }
    DEFAULT_CHAT_FRAME = ChatFrame1
    -- Bags, action bars, the world map, bindings and macros.
    GetCurrencyListSize, GetCurrencyListInfo = Const(0), noop
    GetCoinTextureString, GetMoneyString = Const(""), Const("")
    -- Blizzard constants and strings.
    NUM_CONTAINER_FRAMES, MAX_CONTAINER_ITEMS, NUM_ACTIONBAR_BUTTONS, MAX_ACCOUNT_MACROS = 13, 36, 12, 120
    COPPER_PER_SILVER, SILVER_PER_GOLD, INVSLOT_RANGED, CR_HIT_MELEE, CR_HIT_RANGED, CR_HIT_SPELL = 100, 100, 18, 6, 7, 8
    STANDARD_TEXT_FONT = "Fonts/FRIZQT__.TTF"
    for _, name in ipairs({ "HEALTH", "MANA", "REMOVE", "NOT_BOUND", "ITEM_CONJURED", "ITEM_SPELL_TRIGGER_ONUSE", "ENCHANTED_TOOLTIP_LINE",
        "BACKPACK_TOOLTIP", "MARKED_AFK", "MARKED_AFK_MESSAGE", "CLEARED_AFK" }) do _G[name] = name end
    local function Color() return { r = 1, g = 1, b = 1, GetRGB = function() return 1, 1, 1 end, GenerateHexColor = Const("ffffffff"),
        WrapTextInColorCode = function(_, text) return text end } end
    GREEN_FONT_COLOR, RED_FONT_COLOR = Color(), Color()
    BAG_ITEM_QUALITY_COLORS = ITEM_QUALITY_COLORS
    MAP_AREA_LABEL_TYPE = { AREA_NAME = 0 }
    for _, bar in ipairs({ "ActionButton", "MultiBarBottomLeftButton", "MultiBarBottomRightButton", "MultiBarRightButton", "MultiBarLeftButton" }) do
        for i = 1, NUM_ACTIONBAR_BUTTONS do Frame(bar .. i, "CheckButton"):CreateTexture(bar .. i .. "Icon") end
    end
    WorldMapFrame.dataProviders = { [{ Label = { labelInfoByType = {}, SetLabel = noop } }] = true }
    ClearOverrideBindings, SetOverrideBinding, SetOverrideBindingClick = noop, noop, noop
    GetBindingKey, GetBindingText = noop, function(key) return key end
    GetNumMacros, GetMacroInfo, GetMacroBody, CreateMacro, EditMacro, DeleteMacro = function() return 0, 0 end, noop, noop, Const(1), Const(1), noop
    EventUtil = { ContinueOnAddOnLoaded = function(_, fn) fn() end, RegisterOnceFrameEventAndCallback = noop }
    mock.templates.LargeSideTabButtonTemplate = function(f) f.Icon, f.SelectedTexture = f:CreateTexture(), f:CreateTexture() end
    -- Blizzard functions the addon post-hooks.
    for _, name in ipairs({ "SetCurrencyBackpack", "OpenAllBags", "CloseAllBags", "ToggleAllBags", "OpenBackpack", "CloseBackpack",
        "ToggleBackpack", "OpenBag", "CloseBag", "ToggleBag", "ToggleKeyRing", "SetItemButtonDesaturated", "CompactUnitFrame_UpdateHealthColor",
        "HandleModifiedItemClick", "ChatEdit_InsertLink" }) do _G[name] = noop end
    ChatFrameUtil = { InsertLink = noop }
    mock.templates.ScrollFrameTemplate = function(f) f.ScrollBar = CreateFrame("EventFrame", nil, f) end
    Auctionator = nil
    EditModeManagerFrame = Frame("EditModeManagerFrame")
    -- Forever's swing timers, micro menu art and mana bar, and the Cooldown
    -- Manager; mock.client removes them where mock.API says they are missing.
    for _, name in ipairs({ "SwingTimerMainHandFrame", "SwingTimerOffHandFrame", "SwingTimerRangedFrame" }) do
        local timer = Frame(name, "StatusBar")
        timer.StatusBar, timer.Border, timer.Background = CreateFrame("StatusBar", nil, timer), timer:CreateTexture(), timer:CreateTexture()
        timer.ApplyRangePresentation = noop
    end
    MicroMenu = Frame("MicroMenu")
    MicroMenu.BackgroundArt, MicroMenu.BorderArt = MicroMenu:CreateTexture(), MicroMenu:CreateTexture()
    PlayerFrameManaBar = Frame("PlayerFrameManaBar", "StatusBar")
    PlayerFrame_GetManaBar = Const(PlayerFrameManaBar)
    CooldownViewerSettings = Frame("CooldownViewerSettings")
    GetRangedHaste = Const(0)
    UnitAttackSpeed, UnitRangedDamage = Const(2), Const(2.8)
    UnitCanAttack, UnitIsEnemy, CheckInteractDistance = Const(false), Const(false), Const(false)
end

local function Load(client)
    mock.reset()
    Fakes()
    local profile = mock.client(client)
    for _, path in ipairs(Files(profile.toc)) do dofile(path) end
    mock.fire("ADDON_LOADED", "ScarletUI")
    IsLoggedIn = function() return true end
    mock.fire("PLAYER_LOGIN")
    mock.fire("PLAYER_ENTERING_WORLD", true, false)
    mock.wait(10) -- what login put on a timer
    assert(#mock.errors == 0, client .. ": error while loading:\n" .. table.concat(mock.errors, "\n"))
end

-- Whether AceConfig would hide the option (a function, a method name on the
-- handler, or a value).
local function Hidden(option, handler)
    local hidden = option.hidden
    if type(hidden) == "function" then return hidden({}) end
    if type(hidden) == "string" then return handler[hidden](handler, {}) end
    return hidden
end

-- Every toggle in an options group the settings would show, with its path;
-- `hidden` counts the ones they hide on this client.
local function Toggles(group, path, handler, list)
    list = list or { hidden = 0 }
    handler = group.handler or handler
    for key, option in pairs(group.args or {}) do
        local here = path .. "." .. key
        if option.type == "toggle" or option.type == "group" then
            if Hidden(option, handler) then
                list.hidden = list.hidden + 1
            elseif option.type == "toggle" then
                list[#list + 1] = { path = here, option = option }
            else
                Toggles(option, here, handler, list)
            end
        end
    end
    return list
end

-- Every other setting the settings would show, with its path.
local SETTINGS = { range = true, select = true, multiselect = true, input = true, color = true, execute = true }
local function Settings(group, path, handler, list)
    list = list or {}
    handler = group.handler or handler
    for key, option in pairs(group.args or {}) do
        if (SETTINGS[option.type] or option.type == "group") and not Hidden(option, handler) then
            if option.type == "group" then Settings(option, path .. "." .. key, handler, list)
            else list[#list + 1] = { path = path .. "." .. key, option = option } end
        end
    end
    return list
end

-- The option group at `path` in Options().args, or nil where it is missing or hidden.
local function Group(path)
    local group, handler = ScarletUI:Options(), nil
    for key in path:gmatch("[^.]+") do
        handler = group.handler or handler
        group = group.args and group.args[key]
        if not group or Hidden(group, handler) then return nil end
    end
    return group
end

-- The page list, top to bottom: headers in capitals, then page names.
local function PageList()
    local list
    for _, f in ipairs(mock.frames) do
        if f.id and f.label and f.selected then list = f.parent break end
    end
    local rows = {}
    for _, f in ipairs(mock.frames) do
        if f.parent == list and f:IsVisible() and (f.id or f.kind == "FontString") then
            rows[#rows + 1] = { y = -f.points[1][3], text = f.id and f.label.text or f.text, button = f.id and f }
        end
    end
    table.sort(rows, function(a, b) return a.y < b.y end)
    return rows
end

-- Each client's pages, under their headers.
local CLASSIC = "@ON SCREEN, Action Bars, Chat, Combat, Leveling, Minimap, Nameplates, Reminders, Tooltips, "
    .. "@ITEMS & PROFESSIONS, Bags & Bank, Character & Gear, Professions, @SETUP, Game Settings, Layout, Scarlet UI"
local EXPECTED = {
    VANILLA = CLASSIC, TBC = CLASSIC, MOP = CLASSIC,
    FOREVER = "@ON SCREEN, Action Bars, Chat, Combat, Gimmicks, Leveling, Minimap, Nameplates, Party & Raid, Reminders, Tooltips, "
        .. "@ITEMS & PROFESSIONS, Bags & Bank, Character & Gear, Professions, @SETUP, Game Settings, Layout, Scarlet UI",
    RETAIL = "@ON SCREEN, Action Bars, Chat, Leveling, Minimap, Reminders, Tooltips, "
        .. "@ITEMS & PROFESSIONS, Bags & Bank, Character & Gear, @SETUP, Game Settings, Layout, Scarlet UI",
}
-- The pages links opened before 1.43 (What's new, the welcome window, other windows).
local OLD_LINKS = { "remindersSettings", "generalSettings.interface.talents", "bankCacheSettings", "chatModuleSettings",
    "bagModuleSettings", "generalSettings.shortcuts", "generalSettings.interface.combat", "CVarModuleSettings",
    "generalSettings.tracking", "fishingSettings", "betterLFGSettings", "actionBarTogglesSettings",
    "nameplatesModuleSettings", "gimmicksSettings" }

local failures, counts, pageLists = {}, {}, {}
for _, client in ipairs(mock.CLIENTS) do
    Load(client)
    Auctionator = { API = { v1 = {} } } -- a price source for the Auction Prices page; after setup, so Craft Profit builds nothing
    -- The player has answered the welcome window (until then the CVar switch
    -- leaves its question to that window), and confirms every dialog a switch opens.
    ScarletUI.db.global.welcome = "done"
    StaticPopup_Show = function(which, _, _, data)
        local dialog = StaticPopupDialogs[which]
        if dialog and dialog.OnAccept then dialog.OnAccept(CreateFrame("Frame"), data) end
    end
    local toggles = Toggles(ScarletUI:Options(), client)
    table.sort(toggles, function(a, b) return a.path < b.path end)
    counts[#counts + 1] = client .. " " .. #toggles .. " (" .. toggles.hidden .. " hidden)"
    for _, toggle in ipairs(toggles) do
        local option = toggle.option
        local info = {}
        local before = option.get(info)
        for _, value in ipairs({ true, false, before == true }) do
            local ok, err = xpcall(function() option.set(info, value) end, debug.traceback)
            if ok then ok, err = xpcall(function() mock.wait(1) end, debug.traceback) end -- what the change put on a timer
            if ok and #mock.errors > 0 then
                ok, err = false, table.concat(mock.errors, "\n")
                for index = #mock.errors, 1, -1 do mock.errors[index] = nil end
            end
            if not ok then
                failures[#failures + 1] = toggle.path .. " set(" .. tostring(value) .. "): " .. tostring(err)
                break
            end
            if option.get(info) ~= value then
                failures[#failures + 1] = toggle.path .. " set(" .. tostring(value) .. ") read back " .. tostring(option.get(info))
                break
            end
        end
    end
    -- Opened by its group's path, the window shows the toggle.
    MinimalSliderWithSteppersMixin = { Label = { Right = 2 }, Event = { OnValueChanged = "OnValueChanged" } }
    mock.templates.MinimalSliderWithSteppersTemplate = function(f)
        f.Slider = CreateFrame("Slider", nil, f)
        f.Slider.GetValue = function() return 0 end
        f.Init = noop
    end
    mock.templates.WowStyle1DropdownTemplate = function(f) f.SetupMenu = noop end
    ScarletUI:ToggleSettingsFrame(true)
    for _, toggle in ipairs(toggles) do
        local group = toggle.path:match("^[^.]+%.(.+)%.[^.]+$")
        local name = toggle.option.name
        if type(name) == "function" then name = name({}) end
        if name == "" then name = toggle.option.desc end
        local ok, opened = xpcall(function() return ScarletUI:OpenSettingsPage(group) end, debug.traceback)
        if not (ok and opened) then
            failures[#failures + 1] = toggle.path .. ": no page opens " .. group .. " " .. tostring(opened)
        else
            local shown
            for _, f in ipairs(mock.frames) do
                if f.kind == "FontString" and f.text == name and f:IsVisible() then shown = true end
            end
            if not shown then failures[#failures + 1] = toggle.path .. ": not shown when " .. group .. " opens" end
        end
    end
    -- Every other setting shows too, by its name, when its group opens.
    local names = {}
    for _, toggle in ipairs(toggles) do names[#names + 1] = toggle.option end
    for _, setting in ipairs(Settings(ScarletUI:Options(), client)) do
        local group = setting.path:match("^[^.]+%.(.+)%.[^.]+$")
        local name = setting.option.name
        if type(name) == "function" then name = name({}) end
        -- A CVar row's clear and remove buttons are icons on its input's row.
        local icon = setting.path:match("%.clear%d+$") or setting.path:match("%.remove%d+$")
        if name and name ~= "" and not icon then
            names[#names + 1] = setting.option
            local shown
            if ScarletUI:OpenSettingsPage(group) then
                for _, f in ipairs(mock.frames) do
                    if f.kind == "FontString" and f.text == name and f:IsVisible() then shown = true end
                end
            end
            if not shown then failures[#failures + 1] = setting.path .. ": not shown when " .. group .. " opens" end
        end
    end
    -- The page list: no header without a page under it, no page that shows
    -- no setting, and the pages this client is expected to have.
    local rows, texts, descs = PageList(), {}, {}
    for i, row in ipairs(rows) do
        texts[i] = row.button and row.text or "@" .. row.text
        if not row.button and not (rows[i + 1] and rows[i + 1].button) then
            failures[#failures + 1] = client .. ": header " .. row.text .. " has no page"
        end
    end
    local wanted = {}
    for _, option in ipairs(names) do
        local name = option.name
        if type(name) == "function" then name = name({}) end
        if name == "" then name = option.desc end
        if name then wanted[name] = true end
    end
    for _, row in ipairs(rows) do
        if row.button then
            row.button.scripts.OnClick(row.button)
            local any
            for _, f in ipairs(mock.frames) do
                if f.kind == "FontString" and wanted[f.text] and f:IsVisible() and f.parent.parent ~= row.button.parent then any = true end
            end
            if not any then failures[#failures + 1] = client .. ": page " .. row.text .. " shows no setting" end
            -- The description under the page's title (anchored to it).
            for _, f in ipairs(mock.frames) do
                if f.kind == "FontString" and f.text == row.text and f:IsVisible() and f.parent.parent ~= row.button.parent then
                    for _, g in ipairs(mock.frames) do
                        if g.parent == f.parent and g.points and g.points[1][2] == f then descs[row.text] = g.text end
                    end
                end
            end
            if (descs[row.text] or "") == "" then failures[#failures + 1] = client .. ": page " .. row.text .. " has no description" end
        end
    end
    -- A page showing only some of its cards describes what it shows: no
    -- talent build where the client has no Talents card.
    local gear = descs["Character & Gear"]
    if Group("generalSettings.interface.talents") then
        if gear ~= "Item levels and enchants on your gear, and your talent build." then
            failures[#failures + 1] = client .. ": Character & Gear says " .. tostring(gear)
        end
    elseif gear ~= "Item levels and enchants on your gear." then
        failures[#failures + 1] = client .. ": Character & Gear without Talents says " .. tostring(gear)
    end
    local list = table.concat(texts, ", ")
    pageLists[#pageLists + 1] = client .. ": " .. list
    if list ~= EXPECTED[client] then
        failures[#failures + 1] = client .. " pages: " .. list
    end
    -- The window's extras against the real AceDB defaults: a dot on a setting
    -- changed from its default, the page's Defaults (its confirmation is
    -- accepted here) putting it back, the per-character tag, and the reload
    -- bar in place of the popup while the window is open.
    local function RowNamed(name)
        for _, f in ipairs(mock.frames) do
            if f.kind == "FontString" and f.text == name and f:IsVisible() and f.parent.dot then return f.parent end
        end
    end
    local mana = Group("generalSettings.interface.tooltips").args.spellCostPercent
    mana.set({}, false)
    ScarletUI:OpenSettingsPage("generalSettings.interface.tooltips")
    local row = RowNamed("Mana Cost in Tooltips")
    if not (row and row.dot:IsShown()) then failures[#failures + 1] = client .. ": no dot on a changed setting" end
    local title
    for _, f in ipairs(mock.frames) do if f.defaults and f:IsVisible() then title = f end end
    title.defaults.scripts.OnClick(title.defaults)
    ScarletUI:OpenSettingsPage("generalSettings.interface.tooltips")
    if mana.get({}) ~= true then failures[#failures + 1] = client .. ": Defaults left Mana Cost in Tooltips off" end
    row = RowNamed("Mana Cost in Tooltips")
    if not row or row.dot:IsShown() then failures[#failures + 1] = client .. ": a dot at the default" end
    if #mock.errors > 0 then failures[#failures + 1] = client .. ": " .. table.concat(mock.errors, "\n") end
    if ScarletUI:OpenSettingsPage("statDisplaySettings") then
        local melee, switch = RowNamed("Melee"), RowNamed("Stat Display")
        if not (melee and melee.tag:IsShown() and switch and not switch.tag:IsShown()) then
            failures[#failures + 1] = client .. ": Melee has no Per character tag"
        end
    end
    local show, popups = StaticPopup_Show, 0
    StaticPopup_Show = function(which) if which == "SCARLET_UI_RELOAD_DIALOG" then popups = popups + 1 end end
    ScarletUI:ShowReloadDialog()
    StaticPopup_Show = show
    if popups > 0 then failures[#failures + 1] = client .. ": a reload popup over the open window" end
    -- An old link opens a page wherever its group has settings on this
    -- client, and offers no button where it has none.
    for _, path in ipairs(OLD_LINKS) do
        local group = Group(path)
        local has = group and (#Toggles(group, path) > 0 or #Settings(group, path) > 0)
        local name = ScarletUI:SettingsLinkName(path)
        if has and not (name and ScarletUI:OpenSettingsPage(path)) then
            failures[#failures + 1] = client .. ": old link " .. path .. " opens no page"
        elseif not has and name then
            failures[#failures + 1] = client .. ": old link " .. path .. " names " .. name .. " but has no settings"
        end
    end
    -- The AddOn List's CPU switch sits on Layout, by Move Frames (the owner's pick).
    local cpuPage
    if ScarletUI:OpenSettingsPage("generalSettings.addonList") then
        for _, row in ipairs(PageList()) do
            if row.button and row.button.selected:IsShown() then cpuPage = row.text end
        end
    end
    if cpuPage ~= "Layout" then failures[#failures + 1] = client .. ": CPU switch on " .. tostring(cpuPage) end
end
for _, list in ipairs(pageLists) do print(list) end
assert(#failures == 0, #failures .. " checks failed:\n" .. table.concat(failures, "\n"))
print("PASS: every setting saves, shows on its page, and every client's page list has no empty page (" .. table.concat(counts, ", ") .. ")")

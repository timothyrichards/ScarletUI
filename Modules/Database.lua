local AceConfigRegistry = LibStub("AceConfigRegistry-3.0")

ScarletUI.defaults = {
    global = {
        tidyIconsEnabled = true,
        spellCostPercent = true,
        crateFillCosts = true,
        writInfo = true,
        zoneLevels = true,
        moonwellPins = true,
        fiveSecondRule = true,
        autoShotClip = true,
        hunterDeadZone = true,
        swingOnlyWhileSwinging = true,
        questXPBar = true,
        xpPerHour = true,
        itemLevelCharacter = true,
        itemLevelInspect = true,
        itemLevelBag = true,
        enchantText = true,
        itemSetOutline = true,
        itemLevelColorOverride = false,
        itemLevelColor = { r = 1, g = 1, b = 1 },
        highlightCheapestItem = true,
        cheapestItemCount = 1,
        -- Item IDs the cheapest-item highlight never picks.
        cheapestItemExclusions = {},
        hideMicroMenuArt = true,
        -- The talent window's Talent Build button and highlights (TalentBuild.lua).
        talentBuild = true,
        -- The What's new window after an update (WhatsNew.lua); the version
        -- last shown is whatsNewSeen, which has no default.
        whatsNew = true,
        collapseInactiveBuffs = "OFF",
        -- Y and N answer the game's yes/no popups (DialogKeys.lua).
        dialogKeys = false,
        minimapIcon = {
            hide = false,
        },
        editMode = {
            installed = {},
            suppressPrompts = false,
        },
        actionBarToggles = {
            enabled = true,
            ignored = {},
        },
        bagSortModule = {
            enabled = true,
            sortBagsRightToLeft = true,
        },
        -- Saved banks live in bankCache and bags, gold and rested XP in characterCache, keyed by character; these are the switches.
        bankCacheModule = {
            enabled = true,
            tooltip = true,
            restedReminder = true,
        },
        -- Off by default: /sui and the minimap icon are the usual ways in.
        gameMenuButtons = {
            sui = false,
            cooldownManager = false,
        },
        trackingModule = {
            enabled = true,
            -- Spell IDs: Find Minerals, Find Herbs.
            alwaysOn = { [2580] = true, [2383] = true },
            -- Seconds between swaps when a character knows both.
            switchInterval = 3,
        },
        fishingModule = {
            enabled = true,
            key = "SPACE",
            autoLure = true,
        },
        xpFoodModule = {
            enabled = true,
        },
        -- SUI Food, Water, Health and Mana macros (ConsumableMacros.lua).
        consumableMacros = false,
        -- The SUI Bandage macro, beside them.
        bandageMacro = false,
        weaponReminderModule = {
            enabled = true,
            -- The enhancement picked for each hand, keyed by inventory slot.
            items = {},
        },
        -- Flasks, and elixirs, whose buff is missing; `item` is the one picked
        -- to show. `split` once the flask switch took the elixir one's value.
        flaskReminderModule = {
            enabled = true,
        },
        elixirReminderModule = {
            enabled = true,
        },
        -- Dragonbreath Chili. `carried` once it followed a Reminders page that was
        -- off before the icon existed.
        chiliReminderModule = {
            enabled = true,
        },
        -- The stat drinks; `item` is the one last picked, `carried` once it took the
        -- pick and switch it had on the other consumables' icon.
        drinkReminderModule = {
            enabled = true,
        },
        -- The other consumables' one icon; `carried` as for the chili.
        otherConsumablesModule = {
            enabled = true,
            -- The item last picked among those that replace each other, keyed by
            -- what they share (OTHERS in Reminders.lua).
            items = {},
        },
        -- Class buff reminders, keyed by the buff's key in Reminders.lua.
        classBuffReminders = {
            ["*"] = { enabled = true },
        },
        -- Stacks of a mage's conjured food and water wanted in the bags; 0 is off.
        conjureReminders = {
            food = 1,
            water = 3,
        },
        -- A warlock's Healthstone and Soulstone reminders.
        warlockStoneReminders = {
            healthstone = true,
            soulstone = true,
        },
        -- Minutes left under which a food, weapon, flask, elixir, chili, drink or other consumable buff shows its
        -- reminder again (Reminders.lua LowLeft); 0 is off.
        reminderLowMinutes = 10,
        -- The edge of the reminders bar that stays still: CENTER, LEFT or RIGHT.
        remindersAnchor = "CENTER",
        -- No reminder icons while resting, except around a ready check.
        remindersHideResting = true,
        -- Forever's camp items, the second page of the reminders bar.
        campReminderModule = {
            enabled = true,
            -- The camp item picked for each profession, keyed by its label.
            items = {},
        },
        statDisplay = {
            enabled = false,
            layout = "COMBINED",
            orientation = "HORIZONTAL",
            -- Saved positions of the separate panels, keyed by role.
            positions = {},
        },
        craftProfit = {
            enabled = true,
            showAll = false,
        },
        -- Just-for-fun shows, each off by default; their sounds share a toggle.
        gimmicks = {
            sound = true,
            sealSlots = {
                enabled = false,
            },
        },
        chatModule = {
            enabled = true,
            fontSize = 14,
            tabs = {
                loot = true,
                trade = true,
                lfg = true
            },
        },
        CVarModule = {
            enabled = false,
            -- The raid frame values are the ones the old Party and Raid presets
            -- shared. raidOptionDisplayPets is left to the client: those presets
            -- disagreed on it.
            overrides = {
                raidOptionDisplayMainTankAndAssist = '0',
                raidFramesHealthText = 'perc',
                raidFramesDisplayOnlyDispellableDebuffs = '1',
                raidFramesDisplayDebuffs = '1',
                raidFramesDisplayPowerBars = '1',
                damageMeterEnabled = '1',
                enableMouseoverCast = '1',
                raidFramesDisplayClassColor = '1',
                threatShowNumeric = '1',
                -- Words, not the raw bitfield string: see bitfieldCVars in CVars.lua.
                nameplateThreatDisplay = 'Health Bar Color',
            },
            hiddenCVars = {},
            originalValues = {},
        }
    },
    char = {
        cvarOriginalValues = {},
        -- Shaman weapon imbues: the one picked per hand (by inventory slot) and
        -- the `last` cast, each by its place in the imbue list in Reminders.lua.
        weaponImbues = {},
        -- Recipes scanned from each profession window, keyed by profession name.
        craftProfit = {
            professions = {},
        },
        -- The stat display roles this character has switched on or off.
        statDisplay = {
            roles = {},
        },
        -- Equipment set name per talent spec group (1 primary, 2 secondary).
        specGearSets = {},
        -- Wowhead Forever talent-calc link per spec group (1 primary, 2 secondary), as pasted.
        talentBuilds = {},
        editMode = {
            promptedVersions = {},
            declinedVersions = {},
            activationPromptedVersions = {},
            lastDisplayVariant = nil,
        },
    }
}

ScarletUI.originalUIDefaults = {
    global = {
        tidyIconsEnabled = false,
        spellCostPercent = false,
        crateFillCosts = false,
        writInfo = false,
        craftProfit = {
            enabled = false,
            showAll = false,
        },
        zoneLevels = false,
        moonwellPins = false,
        fiveSecondRule = false,
        autoShotClip = false,
        hunterDeadZone = false,
        swingOnlyWhileSwinging = false,
        questXPBar = false,
        xpPerHour = false,
        itemLevelCharacter = true,
        itemLevelInspect = true,
        itemLevelBag = true,
        enchantText = true,
        itemSetOutline = true,
        itemLevelColorOverride = false,
        itemLevelColor = { r = 1, g = 1, b = 1 },
        highlightCheapestItem = false,
        chatModule = {
            enabled = true,
            fontSize = 14,
            tabs = {
                loot = true,
                trade = true,
                lfg = true
            },
        },
    },
    char = {
        cvarOriginalValues = {},
        -- Shaman weapon imbues: the one picked per hand (by inventory slot) and
        -- the `last` cast, each by its place in the imbue list in Reminders.lua.
        weaponImbues = {},
        craftProfit = {
            professions = {},
        },
    }
}

-- Reset to Blizzard UI keeps the default CVar settings. A copy, not the same
-- table: MergeTables can put it into the saved settings, which must not share
-- tables with AceDB's defaults.
local function Copy(source)
    local result = {}
    for k, v in pairs(source) do result[k] = type(v) == "table" and Copy(v) or v end
    return result
end
ScarletUI.originalUIDefaults.global.CVarModule = Copy(ScarletUI.defaults.global.CVarModule)

-- Run before AceDB fills defaults: older versions omitted enabled=true on logout.
-- Also the only place a fresh install is told apart from an existing one: a
-- fresh one gets the welcome window (welcome "pending" until it is answered;
-- no AceDB default, so the value always survives logout), an existing one never
-- sees it unasked.
function ScarletUI:PrepareCVarSettings()
    local saved = self.db and self.db.sv or ScarletUIDB
    local existing = type(saved) == "table" and next(saved) ~= nil
    if type(saved) ~= "table" then
        saved = {}
        ScarletUIDB = saved
    end
    saved.global = saved.global or {}
    if saved.global.welcome == nil then saved.global.welcome = existing and "done" or "pending" end
    saved.global.CVarModule = saved.global.CVarModule or {}
    local module = saved.global.CVarModule
    if module.onboarding == nil then
        module.onboarding = existing and "done" or "offer"
        if module.enabled == nil then module.enabled = existing end
    end
end

-- Only While Swinging was three switches up to 1.63.0: main hand, off hand and ranged,
-- each on by default, so only a switched-off one was saved. A mixed set takes the
-- setting two of the three bars had, so only one bar changes.
function ScarletUI:MigrateSwingSwitches(global)
    local off = 0
    for _, key in ipairs({ "swingMainHandOnlyWhileSwinging", "swingOffHandOnlyWhileSwinging", "swingRangedOnlyWhileSwinging" }) do
        if global[key] == false then off = off + 1 end
        global[key] = nil
    end
    if off > 0 then global.swingOnlyWhileSwinging = off == 1 end
end

function ScarletUI:ResetDefaults()
    if self:InCombat() then return end
    -- Reset preferences without losing backups for this or other characters.
    local sharedOriginals = self.db.global.CVarModule.originalValues
    -- A reset is no update: keep the What's new version (WhatsNew.lua).
    local whatsNewSeen = self.db.global.whatsNewSeen
    local originals = {}
    for key, character in pairs(self.db.sv and self.db.sv.char or {}) do
        originals[key] = character.cvarOriginalValues
    end
    self.db:ResetDB()
    self.db.global.CVarModule.onboarding = "done"
    self.db.global.CVarModule.originalValues = sharedOriginals
    self.db.global.whatsNewSeen = whatsNewSeen
    for key, values in pairs(originals) do
        self.db.sv.char = self.db.sv.char or {}
        self.db.sv.char[key] = self.db.sv.char[key] or {}
        self.db.sv.char[key].cvarOriginalValues = values
    end
    self:Setup()
    self:Print("Settings have been reset to default.")
    AceConfigRegistry:NotifyChange("ScarletUI")
end

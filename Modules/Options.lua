local AceConfigRegistry = LibStub("AceConfigRegistry-3.0")

-- A checkbox saved as tbl[key]: adds type, get and set to option. update, if
-- given, runs after each change with the new value.
local function Toggle(tbl, key, option, update)
    option.type = "toggle"
    option.get = function(_) return tbl[key] end
    option.set = function(_, val)
        tbl[key] = val
        if update then update(val) end
    end
    return option
end

-- A description that says what's missing while there is no price source
-- (ScarletUI:AuctionPrice).
local function PriceDesc(self, text)
    return function()
        if not self:HasPriceSource() then
            return "Needs the Auctionator addon."
        end
        return text
    end
end

-- Each feature's on/off switch lives on the page for that feature; there is no
-- central list of modules. Settings that only work with a switch on are
-- disabled (never hidden) while it is off. An option's own `disabled` replaces
-- its group's in AceConfig, so it must check the group's condition too.
-- AceConfig sorts negative `order` values last.
function ScarletUI:Options()
    local database = self.db.global;
    local defaults = self.db.defaults.global;

    return {
        name = "Scarlet UI",
        handler = self,
        type = "group",
        childGroups = "tree",
        args = {
            generalSettings = self:GetGeneralSettingsPage(database, 1),
            editModeSettings = self:GetEditModeSettingsPage(2),
            actionBarTogglesSettings = self:GetActionBarTogglesSettingsPage(database, 3),
            bagModuleSettings = self:GetBagSettingsPage(database, defaults, 4),
            bankCacheSettings = self:GetBankCacheSettingsPage(database, 4.5),
            chatModuleSettings = self:GetChatModuleSettingsPage(database, defaults.chatModule, 5),
            fishingSettings = self:GetFishingSettingsPage(database, 6),
            remindersSettings = self:GetRemindersSettingsPage(database, 6.1),
            statDisplaySettings = self:GetStatDisplaySettingsPage(database, 6.2),
            gimmicksSettings = self:GetGimmicksSettingsPage(database, 6.3),
            -- Better LFG loads on Forever only.
            betterLFGSettings = self.SetupBetterLFG and self:GetBetterLFGSettingsPage(database, 6.4),
            auctionSettings = self:GetAuctionSettingsPage(database, 6.5),
            -- Nameplates load on Era, TBC, Mists, and Forever (threat numbers and colors only).
            nameplatesModuleSettings = self.GetNameplatesModuleSettingsPage and self:GetNameplatesModuleSettingsPage(database, defaults.nameplatesModule, 7),
            -- Raid frames load on Forever only (experimental).
            raidFramesSettings = self.SetupRaidFrames and self:GetRaidFramesSettingsPage(database, 7.5),
            CVarModuleSettings = self:GetCVarModuleSettingsPage(database, 8),
        }
    }
end

function ScarletUI:GetGeneralSettingsPage(database, order)
    return {
        name = "General",
        desc = "Interface tweaks, item levels, the minimap, and shortcuts.",
        type = "group",
        order = order,
        args = {
            -- Small additions to Blizzard's frames, a card per part of the
            -- screen; the settings window shows each on its own page or tab.
            interface = {
                name = "Interface",
                type = "group",
                inline = true,
                order = 1,
                args = {
                    -- The Leveling page (SettingsFrame.lua's NAV).
                    leveling = {
                        name = "Leveling",
                        desc = "Your experience bar, zone levels, and rested XP.",
                        type = "group",
                        inline = true,
                        order = 0,
                        args = {
                            xpPerHour = Toggle(database, "xpPerHour", {
                                name = "XP per Hour",
                                desc = "Show XP per hour and time to level above the experience bar (/sui xp).",
                                hidden = function() return not self.xpPerHourFrame end,
                                width = 1.5,
                                order = 0,
                            }, function() self.UpdateXPPerHour() end),
                            questXPBar = Toggle(database, "questXPBar", {
                                name = "Quest XP Preview",
                                desc = "Shade the part of the experience bar your completed quests would fill.",
                                hidden = function() return not self.questXPBarFrame end,
                                width = 1.5,
                                order = 1,
                            }, function() self:UpdateQuestXPBar() end),
                            zoneLevels = Toggle(database, "zoneLevels", {
                                name = "Zone Levels on World Map",
                                desc = "Show a zone's level range when you hover it on the world map.",
                                hidden = function() return not self.zoneLevelsHooked end,
                                width = 1.5,
                                order = 2,
                            }),
                            moonwellPins = Toggle(database, "moonwellPins", {
                                name = "Moonwells on World Map",
                                desc = "Pin the moonwells that work for Tailoring's Mooncloth on the world map. Your character needs Tailoring to see them.",
                                hidden = function() return not self.moonwellProvider end,
                                width = 1.5,
                                order = 2.5,
                            }, function() self:UpdateMoonwellPins() end),
                            restedReminder = Toggle(database.bankCacheModule, "restedReminder", {
                                name = "Rested XP Reminder",
                                desc = "At login, list your other characters with at least half a level of rested XP. Needs Character Viewer.",
                                width = 1.5,
                                order = 3,
                                disabled = function() return not database.bankCacheModule.enabled end,
                            }),
                        },
                    },
                    -- The Tooltips page.
                    tooltips = {
                        name = "Tooltips",
                        desc = "Extra lines in item and spell tooltips.",
                        type = "group",
                        inline = true,
                        order = 1,
                        args = {
                            spellCostPercent = Toggle(database, "spellCostPercent", {
                                name = "Mana Cost in Tooltips",
                                desc = "Show mana costs as a percent of your mana, and healing per mana on English clients.",
                                width = 1.5,
                                order = 0,
                            }),
                            tooltip = Toggle(database.bankCacheModule, "tooltip", {
                                name = "Bank Counts in Tooltips",
                                desc = "Includes your other characters on this realm. Needs Character Viewer.",
                                width = 1.5,
                                order = 1,
                                disabled = function() return not database.bankCacheModule.enabled end,
                            }),
                            crateFillCosts = {
                                name = "Crate Fill Costs in Tooltips",
                                desc = PriceDesc(self, "Show each supply crate bundle's cost and mark the cheapest."),
                                type = "toggle",
                                width = 1.5,
                                order = 2,
                                disabled = function() return not self:HasPriceSource() end,
                                get = function(_) return self:HasPriceSource() and database.crateFillCosts end,
                                set = function(_, val) database.crateFillCosts = val end,
                            },
                            writInfo = {
                                name = "Craftsman's Writ Info in Tooltips",
                                desc = PriceDesc(self, "Show a writ's reputation and what its items cost."),
                                type = "toggle",
                                width = 1.5,
                                order = 3,
                                disabled = function() return not self:HasPriceSource() end,
                                get = function(_) return self:HasPriceSource() and database.writInfo end,
                                set = function(_, val) database.writInfo = val end,
                            },
                        },
                    },
                    combat = {
                        name = "Mana Bar and Swing Timer",
                        type = "group",
                        inline = true,
                        order = 2,
                        args = {
                            fiveSecondRule = Toggle(database, "fiveSecondRule", {
                                name = "Five Second Rule",
                                desc = "Show the 5 seconds after you spend mana until spirit regeneration resumes.",
                                hidden = function() return not self.fiveSecondRuleFrame end,
                                width = 1.5,
                                order = 0,
                            }),
                            swingTimerHeader = {
                                name = "Swing Timer",
                                type = "header",
                                order = 1,
                            },
                            swingOnlyWhileSwinging = Toggle(database, "swingOnlyWhileSwinging", {
                                name = "Only While Swinging",
                                desc = "Hide the main hand, off hand and ranged swing bars between swings.",
                                hidden = function() return not self.UpdateSwingOnlyBars end,
                                width = 1.5,
                                order = 2,
                            }, function() self.UpdateSwingOnlyBars() end),
                            autoShotClip = Toggle(database, "autoShotClip", {
                                name = "Auto Shot and Wand Clipping Window",
                                desc = "Shade the end of the ranged swing timer, where moving cancels an Auto Shot or wand shot.",
                                hidden = function() return not self.autoShotClipBand end,
                                width = 1.5,
                                order = 5,
                            }, function() self.UpdateAutoShotClip() end),
                            hunterDeadZone = Toggle(database, "hunterDeadZone", {
                                name = "Hunter Dead Zone",
                                desc = "Show where your enemy target stands with a colored outline around the ranged swing timer and a label on it: blue for Melee, red for Dead zone (too close for Auto Shot, too far for melee), green for Ranged.",
                                hidden = function() return not self.hunterDeadZoneOverlay end,
                                width = 1.5,
                                order = 6,
                            }, function() self.UpdateHunterDeadZone() end),
                        },
                    },
                    talents = {
                        name = "Talents",
                        type = "group",
                        inline = true,
                        order = 4,
                        hidden = function() return not self.talentBuildSupported end, -- Forever only
                        args = {
                            talentBuild = Toggle(database, "talentBuild", {
                                name = "Talent Build Guide",
                                desc = "Add a Talent Build button that highlights a build pasted from Wowhead's Forever talent calculator.",
                                hidden = function() return not self.talentBuildSupported end,
                                width = 1.5,
                                order = 0,
                            }, function() self:UpdateTalentBuild() end),
                        },
                    },
                }
            },
            itemLevel = {
                name = "Item Level",
                desc = "Item levels and enchants on your gear.",
                type = "group",
                inline = true,
                order = 2,
                args = {
                    itemLevelCharacter = Toggle(database, "itemLevelCharacter", {
                        name = "Character Window",
                        width = 1,
                        order = 0,
                    }, function() self:CharacterFrameItemLevel() end),
                    itemLevelInspect = Toggle(database, "itemLevelInspect", {
                        name = "Inspect Window",
                        width = 1,
                        order = 1,
                    }, function() self:InspectFrameItemLevel() end),
                    enchantText = Toggle(database, "enchantText", {
                        name = "Enchants",
                        desc = "Show each item's enchant beside its slot, and No enchant in red where one is missing and the level is high enough for one.",
                        width = 1,
                        order = 3,
                    }, function()
                        self:CharacterFrameItemLevel()
                        self:InspectFrameItemLevel()
                    end),
                    itemLevelBag = Toggle(database, "itemLevelBag", {
                        name = "Bags and Bank",
                        width = 1,
                        order = 2,
                    }, function() self:BagItemLevel() end),
                    itemSetOutline = Toggle(database, "itemSetOutline", {
                        name = "Gear Set Glow",
                        desc = "Items in your Equipment Manager sets glow teal instead of their quality border.",
                        width = 1,
                        order = 3.5,
                    }, function()
                        self:CharacterFrameItemLevel()
                        self:InspectFrameItemLevel()
                        self:BagItemLevel()
                    end),
                    colorHeader = {
                        name = "Text Color",
                        type = "header",
                        order = 4,
                    },
                    itemLevelColorOverride = Toggle(database, "itemLevelColorOverride", {
                        name = "Single Color",
                        desc = "Color every item level the same instead of by quality.",
                        width = 1,
                        order = 5,
                    }, function()
                        self:CharacterFrameItemLevel()
                        self:BagItemLevel()
                    end),
                    itemLevelColor = {
                        name = "Color",
                        type = "color",
                        width = 1,
                        order = 6,
                        arg = { indent = 1 },
                        disabled = function() return not database.itemLevelColorOverride end,
                        get = function(_)
                            local c = database.itemLevelColor
                            return c.r, c.g, c.b
                        end,
                        set = function(_, r, g, b)
                            database.itemLevelColor = { r = r, g = g, b = b }
                            self:CharacterFrameItemLevel()
                            self:BagItemLevel()
                        end,
                    },
                },
            },
            -- The Minimap page: the icon, untitled, over Gathering Tracking.
            minimap = {
                name = "",
                desc = "Scarlet UI's minimap button.",
                type = "group",
                inline = true,
                order = 0,
                args = {
                    minimapIcon = {
                        name = "Minimap Icon",
                        type = "toggle",
                        width = 1,
                        order = 0,
                        get = function(_) return not database.minimapIcon.hide end,
                        set = function(_, val)
                            database.minimapIcon.hide = not val
                            self:SetupMinimapIcon()
                        end,
                    },
                },
            },
            tracking = {
                name = "Gathering Tracking",
                type = "group",
                inline = true,
                order = 0.5,
                args = {
                    share = Toggle(database.trackingModule, "enabled", {
                        name = "Share Across Characters",
                        desc = "Share the minimap tracking menu's choices across characters.",
                        disabled = function() return self:InCombat() end,
                        width = 1,
                        order = 3,
                    }, function() self:SetupTracking() end),
                    findMinerals = Toggle(database.trackingModule.alwaysOn, 2580, {
                        name = "Always Find Minerals",
                        desc = "Turn on Find Minerals at login and after you resurrect.",
                        width = 1,
                        order = 0,
                    }, function() self:ApplyAlwaysOnTracking() end),
                    findHerbs = Toggle(database.trackingModule.alwaysOn, 2383, {
                        name = "Always Find Herbs",
                        desc = "Turn on Find Herbs at login and after you resurrect.",
                        width = 1,
                        order = 1,
                    }, function() self:ApplyAlwaysOnTracking() end),
                    switchInterval = {
                        name = "Switch Interval",
                        desc = "Seconds between switching Find Minerals and Find Herbs, where only one can be tracked at a time.",
                        type = "range",
                        min = 2,
                        max = 20,
                        step = 1,
                        width = 1,
                        order = 2,
                        arg = { indent = 1 },
                        -- Only both always-on switches together switch.
                        disabled = function()
                            local on = database.trackingModule.alwaysOn
                            return not (on[2580] and on[2383])
                        end,
                        get = function(_) return database.trackingModule.switchInterval end,
                        set = function(_, val) database.trackingModule.switchInterval = val end,
                    },
                },
            },
            shortcuts = {
                name = "Shortcuts",
                type = "group",
                inline = true,
                order = 3,
                args = {
                    sui = Toggle(database.gameMenuButtons, "sui", {
                        name = "Esc Menu: Scarlet UI",
                        width = 1,
                        order = 1,
                    }),
                    cooldownManager = Toggle(database.gameMenuButtons, "cooldownManager", {
                        name = "Esc Menu: Cooldown Manager",
                        desc = "Opens Blizzard's Advanced Cooldown Settings.",
                        width = 1,
                        order = 2,
                        hidden = function() return not CooldownViewerSettings end,
                    }),
                    dialogKeys = Toggle(database, "dialogKeys", {
                        name = "Y/N for Yes/No Dialogs",
                        desc = "Press Y for a game popup's first button and N for its second, except while typing or in combat.",
                        hidden = function() return not self.dialogKeysWatcher end,
                        width = 1,
                        order = 2.5,
                    }, function() self:ApplyDialogKeys() end),
                    whatsNew = Toggle(database, "whatsNew", {
                        name = "What's New After Updates",
                        width = 1,
                        order = 3,
                    }),
                    showWhatsNew = {
                        name = "What's New",
                        desc = "Recent changes (/sui whatsnew).",
                        type = "execute",
                        width = 1,
                        order = 4,
                        arg = { button = "Show" },
                        func = function() self:ShowWhatsNew() end,
                    },
                },
            },
            reset = {
                name = "Reset",
                type = "group",
                disabled = function() return self:InCombat() end,
                inline = true,
                order = 4,
                args = {
                    defaultSettings = {
                        name = "Restore Defaults",
                        type = "execute",
                        width = 1,
                        order = 0,
                        func = function()
                            StaticPopup_Show('SCARLET_RESTORE_DEFAULTS_DIALOG')
                        end,
                    },
                    resetToBlizzard = {
                        name = "Reset to Blizzard UI",
                        desc = "Match every setting to the default Blizzard UI; reloads the UI.",
                        type = "execute",
                        hidden = function() return self.editMode or self.lightWeightMode or select(2, self:GetWoWVersion()) > 40000 end,
                        width = 1,
                        order = 1,
                        func = function()
                            self:MergeTables(self.db, self.originalUIDefaults)
                            ReloadUI()
                        end,
                    },
                }
            },
            moveFrames = {
                name = "Move Frames",
                desc = "Frames you can move.",
                type = "group",
                inline = true,
                order = 5,
                args = {
                    moveLootRolls = {
                        name = function() return self.editModeCallbacks and "Scarlet UI Frames" or "Loot Roll Position" end,
                        desc = function()
                            if not self.editModeCallbacks then
                                return "Drag the Need/Greed roll frames where you want them (/sui loot)."
                            end
                            -- Retail has neither the fishing panel nor the stat display.
                            return ("Drag the red boxes in Edit Mode: %s. Right-click a box to put it back."):format(
                                self.fishingBoxes and "loot rolls, reminders, fishing panel and stat display" or "loot rolls and reminders")
                        end,
                        type = "execute",
                        hidden = function() return not GroupLootContainer end,
                        width = 1.5,
                        order = 0,
                        arg = { button = "Move" },
                        disabled = function() return self:InCombat() end,
                        func = function() self:ToggleLootRollMover() end,
                    },
                },
            },
            -- Modules/AddonCPU.lua: on every client whose AddOn List has the profiler.
            addonList = {
                name = "AddOn List",
                desc = "A CPU breakdown beside the game's AddOn List.",
                type = "group",
                inline = true,
                order = 6,
                hidden = function() return not self.addonCPUSupported end,
                args = {
                    enabled = Toggle(database.addonCPU, "enabled", {
                        name = "CPU by AddOn",
                        desc = "While the AddOn List is open, list every loaded add-on's CPU use beside it, heaviest first.",
                        width = 1.5,
                        order = 0,
                    }, function() self:UpdateAddonCPU() end),
                },
            },
        }
    }
end

function ScarletUI:GetFishingSettingsPage(database, order)
    local function Off() return self:InCombat() or not database.fishingModule.enabled end
    return {
        name = "Fishing",
        desc = "One key to cast, hook, and apply lures while a fishing pole is equipped.",
        type = "group",
        hidden = function() return not self.fishingFrame end,
        disabled = function() return self:InCombat() end,
        order = order,
        args = {
            enabled = Toggle(database.fishingModule, "enabled", {
                name = "Fishing Mode",
                desc = "With a fishing pole equipped, the fishing key casts and hooks, except in combat or while moving.",
                width = 1,
                order = 0,
            }, function() self:UpdateFishing() end),
            key = {
                name = "Fishing Key",
                desc = "Keeps its normal action when no fishing pole is equipped.",
                type = "keybinding",
                width = 1,
                order = 1,
                arg = { indent = 1 },
                disabled = Off,
                get = function(_) return database.fishingModule.key end,
                set = function(_, val)
                    database.fishingModule.key = val
                    self:UpdateFishing()
                end,
            },
            autoLure = Toggle(database.fishingModule, "autoLure", {
                name = "Auto Apply Lures",
                desc = "Apply a lure from your bags first when the pole has none.",
                width = 1,
                order = 2,
                arg = { indent = 1 },
                disabled = Off,
            }, function() self:UpdateFishing() end),
        },
    }
end

-- Each reminder is its own icon; the page has no switch of its own.
function ScarletUI:GetRemindersSettingsPage(database, order)
    local page = {
        name = "Reminders",
        desc = "Icons for missing buffs, and macros for your best food, drink, and potions.",
        type = "group",
        hidden = function()
            return not (self.xpFoodFrame or self.weaponReminderFrame or self.flaskReminderFrame or self.elixirReminderFrame or self.chiliReminderFrame or self.drinkReminderFrame or self.otherConsumablesFrame or self.campReminderFrames
                or self.classBuffFrames or self.conjureFrames or self.warlockStoneFrames)
        end,
        order = order,
        args = {
            iconsHeader = {
                name = "Icons",
                type = "header",
                order = 0,
            },
            xpFood = Toggle(database.xpFoodModule, "enabled", {
                name = "Food Buff",
                desc = "Show an icon while you're not Well Fed and carry food that gives it.",
                hidden = function() return not self.xpFoodFrame end,
                width = 1.5,
                order = 0.5,
            }, function() self:UpdateXPFood() end),
            weapon = Toggle(database.weaponReminderModule, "enabled", {
                name = "Weapon Enhancements",
                desc = "Show an icon while a weapon has no stone, oil, or poison on it and you carry one.",
                hidden = function() return not self.weaponReminderFrame end,
                width = 1.5,
                order = 1,
            }, function() self:UpdateWeaponReminder() end),
            flask = Toggle(database.flaskReminderModule, "enabled", {
                name = "Flasks",
                desc = "Show an icon while no flask is active and you carry one.",
                hidden = function() return not self.flaskReminderFrame end,
                width = 1.5,
                order = 1.4,
            }, function()
                self:UpdateFlaskReminder()
                -- Elixirs wait for a flask only while its icon is on.
                self:UpdateElixirReminder()
                if self.UpdateOtherConsumables then self:UpdateOtherConsumables() end
            end),
            elixir = Toggle(database.elixirReminderModule, "enabled", {
                name = "Elixirs",
                desc = "Show an icon while you carry an elixir whose buff you lack.",
                hidden = function() return not self.elixirReminderFrame end,
                width = 1.5,
                order = 1.5,
            }, function()
                self:UpdateElixirReminder()
                -- The other consumables wait for an elixir only while its icon is on.
                if self.UpdateOtherConsumables then self:UpdateOtherConsumables() end
            end),
            chili = Toggle(database.chiliReminderModule, "enabled", {
                name = "Dragonbreath Chili",
                desc = "Show an icon while you carry Dragonbreath Chili and lack its buff.",
                hidden = function() return not self.chiliReminderFrame end,
                width = 1.5,
                order = 1.6,
            }, function() self:UpdateChiliReminder() end),
            drinks = Toggle(database.drinkReminderModule, "enabled", {
                name = "Stat Drinks",
                desc = "Show an icon while you carry a rum, Gordok Green Grog or Kreeg's Stout Beatdown and no such drink is active.",
                hidden = function() return not self.drinkReminderFrame end,
                width = 1.5,
                order = 1.65,
            }, function() self:UpdateDrinkReminder() end),
            otherConsumables = Toggle(database.otherConsumablesModule, "enabled", {
                name = "Other Consumables",
                desc = "Show one icon for the jujus, Zanza potions, Blasted Lands buffs and scrolls you carry whose buff you lack.",
                hidden = function() return not self.otherConsumablesFrame end,
                width = 1.5,
                order = 1.7,
            }, function() self:UpdateOtherConsumables() end),
            camp = Toggle(database.campReminderModule, "enabled", {
                name = "Camp Items",
                desc = "Add a switch to the reminders that shows the camp items in your bags.",
                hidden = function() return not self.campReminderFrames end,
                width = 1.5,
                order = 2,
            }, function() self:UpdateCampReminders() end),
            remindersAnchor = {
                name = "Bar Anchor",
                desc = "Which end of the reminders bar stays put; drag any icon to move the bar.",
                type = "select",
                width = 1.5,
                order = 0.1,
                values = { CENTER = "Center", LEFT = "Left", RIGHT = "Right" },
                sorting = { "CENTER", "LEFT", "RIGHT" },
                get = function(_) return database.remindersAnchor end,
                set = function(_, val)
                    database.remindersAnchor = val
                    self:UpdateRemindersBar()
                end,
            },
            reminderLowMinutes = {
                name = "Low Buff Minutes",
                desc = "Remind you again when a buff has less than this many minutes left (0 is off).",
                type = "range",
                min = 0,
                max = 30,
                step = 1,
                width = 1.5,
                order = 0.2,
                hidden = function()
                    return not (self.xpFoodFrame or self.weaponReminderFrame or self.flaskReminderFrame or self.elixirReminderFrame or self.chiliReminderFrame or self.drinkReminderFrame or self.otherConsumablesFrame)
                end,
                get = function(_) return database.reminderLowMinutes end,
                set = function(_, val)
                    database.reminderLowMinutes = val
                    -- pairs: the icons this client lacks are holes.
                    for _, icon in pairs({ self.xpFoodFrame, self.weaponReminderFrame, self.flaskReminderFrame, self.elixirReminderFrame, self.chiliReminderFrame, self.drinkReminderFrame, self.otherConsumablesFrame }) do
                        icon.Update()
                    end
                end,
            },
            remindersHideResting = Toggle(database, "remindersHideResting", {
                name = "Hide in Towns and Inns",
                desc = "Hide the icons while you're resting in a city or an inn; a ready check brings them back until a minute after it.",
                width = 1.5,
                order = 0.3,
            }, function() self:UpdateRemindersBar() end),
            macrosHeader = {
                name = "Macros",
                type = "header",
                order = 2.999,
            },
            consumableMacros = Toggle(database, "consumableMacros", {
                name = "Consumable Macros",
                desc = "Keep account-wide macros SUI Food, SUI Water, SUI Health and SUI Mana on your best items. A mage's SUI Mana uses mana gems and potions in turn.",
                width = 1.5,
                order = 3,
            }, function() self:UpdateConsumableMacros() end),
            bandageMacro = Toggle(database, "bandageMacro", {
                name = "Bandage Macro",
                desc = "Keep an account-wide SUI Bandage macro on your best bandage.",
                width = 1.5,
                order = 3.5,
            }, function() self:UpdateConsumableMacros() end),
        },
    }
    -- A switch per class buff of the player's class, shown once a rank is known.
    for index, icon in ipairs(self.classBuffFrames or {}) do
        local buff = icon.buff
        local who = buff.scope == "group" and "you or a party or raid member in range lacks it" or "you lack it"
        local what = buff.imbue
            and "Show an icon while a weapon has no imbue; left-click it to choose which one."
            or "Show an icon while " .. who .. "."
        page.args["classBuff_" .. buff.key] = Toggle(database.classBuffReminders[buff.key], "enabled", {
            name = buff.name,
            desc = what,
            hidden = function() return not icon.Known() end,
            width = 1.5,
            order = 2 + index / 10,
        }, function() icon.Update() end)
    end
    -- A mage's stacks of conjured food and water, shown once a rank is known.
    for index, icon in ipairs(self.conjureFrames or {}) do
        local key, what = icon.conjure.key, icon.conjure.label:lower()
        page.args["conjure" .. icon.conjure.label] = {
            name = "Conjured " .. icon.conjure.label .. " Stacks",
            desc = "Show an icon while you carry fewer stacks of conjured " .. what .. " than this; 0 turns it off.",
            type = "range",
            min = 0,
            max = 10,
            step = 1,
            width = 1.5,
            order = 2.9 + index / 100,
            hidden = function() return not icon.Known() end,
            get = function(_) return database.conjureReminders[key] end,
            set = function(_, val)
                database.conjureReminders[key] = val
                icon.Update()
            end,
        }
    end
    -- A warlock's Healthstone and Soulstone, shown once a rank is known.
    for index, icon in ipairs(self.warlockStoneFrames or {}) do
        local label = icon.stone.label
        page.args["warlockStone" .. label] = Toggle(database.warlockStoneReminders, icon.stone.key, {
            name = label,
            desc = "Show an icon while you have no " .. label .. " and at least one Soul Shard.",
            hidden = function() return not icon.Known() end,
            width = 1.5,
            order = 2.95 + index / 100,
        }, function() icon.Update() end)
    end
    return page
end

-- The roles are switched per character (db.char), the rest for the account.
function ScarletUI:GetStatDisplaySettingsPage(database, order)
    local function Off() return not database.statDisplay.enabled end
    local function Role(key, name, stats, roleOrder)
        return {
            name = name,
            desc = "Show " .. stats .. ", per character.",
            type = "toggle",
            width = 1,
            order = roleOrder,
            arg = { perCharacter = true }, -- the settings window tags it
            get = function(_) return self:IsStatRoleShown(key) end,
            set = function(_, val)
                self.db.char.statDisplay.roles[key] = val
                self:PlaceStatDisplay()
            end,
        }
    end
    return {
        name = "Stat Display",
        desc = "Panels listing your combat stats, and a data feed for broker displays.",
        type = "group",
        hidden = function() return not self.statDisplayFrame end,
        order = order,
        args = {
            enabled = Toggle(database.statDisplay, "enabled", {
                name = "Stat Display",
                desc = "Show your combat stats on screen and as a \"ScarletUI Stats\" feed for Titan Panel.",
                width = 1,
                order = 0,
            }, function() self:PlaceStatDisplay() end),
            layout = {
                name = "Layout",
                type = "select",
                width = 1,
                order = 1,
                arg = { indent = 1 },
                disabled = Off,
                values = { COMBINED = "One Panel", SPLIT = "Separate Panels" },
                sorting = { "COMBINED", "SPLIT" },
                get = function(_) return database.statDisplay.layout end,
                set = function(_, val)
                    database.statDisplay.layout = val
                    self:PlaceStatDisplay()
                end,
            },
            orientation = {
                name = "One Panel Arrangement",
                type = "select",
                width = 1,
                order = 2,
                arg = { indent = 2 },
                values = { HORIZONTAL = "Side by Side", VERTICAL = "Stacked" },
                sorting = { "HORIZONTAL", "VERTICAL" },
                disabled = function() return Off() or database.statDisplay.layout == "SPLIT" end,
                get = function(_) return database.statDisplay.orientation end,
                set = function(_, val)
                    database.statDisplay.orientation = val
                    self:PlaceStatDisplay()
                end,
            },
            roles = {
                name = "Stats Shown",
                type = "group",
                inline = true,
                order = 3,
                arg = { indent = 1 },
                disabled = Off,
                args = {
                    melee = Role("MELEE", "Melee", "attack power, crit chance, hit chance, and attack speed", 0),
                    ranged = Role("RANGED", "Ranged", "ranged attack power, crit chance, hit chance, and attack speed", 1),
                    caster = Role("CASTER", "Caster", "spell power, healing, spell crit and hit chance, and mana per 5 seconds while casting", 2),
                },
            },
        },
    }
end

-- Forever only (Modules/RaidFrames.lua). The switch takes effect after a
-- reload, so the rest waits until the frames exist.
function ScarletUI:GetRaidFramesSettingsPage(database, order)
    local settings = database.raidFrames
    local function Off() return self:InCombat() or not settings.enabled end
    local function Apply() self:ApplyRaidFrameLayout() end
    return {
        name = "Raid Frames",
        desc = "Party and raid frames that follow Edit Mode's settings, with Scarlet UI's features on top.",
        type = "group",
        disabled = function() return self:InCombat() end,
        order = order,
        args = {
            enabled = Toggle(settings, "enabled", {
                name = "Raid Frames (experimental)",
                desc = "Needs a reload; /sui raidframes lists anything that failed.",
                width = 1,
                order = 0,
            }, function() self:ShowReloadDialog() end),
            anchorCorner = {
                name = "Anchor Corner",
                desc = "The corner of Edit Mode's raid frame box the groups grow from.",
                type = "select",
                width = 1,
                order = 1,
                values = { TOPLEFT = "Top Left", TOPRIGHT = "Top Right", BOTTOMLEFT = "Bottom Left", BOTTOMRIGHT = "Bottom Right" },
                sorting = { "TOPLEFT", "TOPRIGHT", "BOTTOMLEFT", "BOTTOMRIGHT" },
                arg = { indent = 1 },
                disabled = Off,
                get = function(_) return settings.anchorCorner end,
                set = function(_, val)
                    settings.anchorCorner = val
                    Apply()
                end,
            },
            smallRaidVertical = Toggle(settings, "smallRaidVertical", {
                name = "Vertical Groups in Small Raids",
                desc = "In raids of 10 or fewer players, show the groups as columns.",
                width = 1,
                order = 2,
                arg = { indent = 1 },
                disabled = Off,
            }, Apply),
            groupRoles = Toggle(settings, "groupRoles", {
                name = "Sort Groups by Role",
                desc = "Only for separate groups; otherwise Edit Mode's Sort Players By decides.",
                width = 1,
                order = 3,
                arg = { indent = 1 },
                disabled = Off,
            }, Apply),
        },
    }
end

-- Each gimmick has its own switch, off by default. Seal Slots is the only one,
-- so its switch is the page's (`enabled`) and the page shows only where it is
-- set up (Forever).
function ScarletUI:GetGimmicksSettingsPage(database, order)
    return {
        name = "Gimmicks",
        desc = "Just for fun: shows for lucky procs.",
        type = "group",
        order = order,
        hidden = function() return not self.sealSlotsSupported end,
        args = {
            enabled = Toggle(database.gimmicks.sealSlots, "enabled", {
                name = "Seal Slots",
                desc = function()
                    return "A slot machine for Retribution's Unsealed Wrath; /sealslots test spins one."
                        .. (self.sealSlotsStandalone and " The SealSlots addon is running: turning this on turns it off after a /reload." or "")
                end,
                width = 1.5,
                order = 0,
            }, function(val) self:UpdateSealSlots(val) end),
            sound = Toggle(database.gimmicks, "sound", {
                name = "Seal Slots Sounds",
                width = 1.5,
                order = 3,
                arg = { indent = 1 },
                disabled = function() return not database.gimmicks.sealSlots.enabled end,
            }),
        },
    }
end

-- Craft Profit reads auction prices (ScarletUI:AuctionPrice). Without
-- Auctionator it is grayed out, reads off without touching
-- the saved setting, and its description says what is needed instead. The
-- tooltip lines that read prices are on the Tooltips page.
function ScarletUI:GetAuctionSettingsPage(database, order)
    return {
        name = "Craft Profit",
        desc = PriceDesc(self, "Features that use Auctionator prices."),
        type = "group",
        disabled = function() return not self:HasPriceSource() end,
        order = order,
        args = {
            craftProfit = {
                name = "Craft Profit",
                desc = PriceDesc(self, "Add a tab to the profession window listing profitable recipes."),
                type = "toggle",
                hidden = function() return not self.craftProfitSupported end,
                width = 1.5,
                order = 0,
                get = function(_) return self:HasPriceSource() and database.craftProfit.enabled end,
                set = function(_, val)
                    database.craftProfit.enabled = val
                    self:UpdateCraftProfit()
                end,
            },
        }
    }
end

function ScarletUI:GetActionBarTogglesSettingsPage(database, order)
    local module = database.actionBarToggles
    local bars = {
        description = {
            name = "Unchecked bars keep each character's own setting.\n",
            type = "description",
            width = "full",
            order = 0,
        },
    }
    -- Retail and Forever report bars 2-8; Era, TBC, and Mists report bars 2-5.
    for i = 1, GetActionBarToggles and select("#", GetActionBarToggles()) or 0 do
        bars["bar" .. i] = {
            name = "Action Bar " .. (i + 1),
            type = "toggle",
            width = 1,
            order = i,
            get = function(_) return not module.ignored[i] end,
            set = function(_, val) module.ignored[i] = not val or nil end,
        }
    end

    return {
        name = "Action Bars",
        desc = "Action bar icons, the micro menu, shared bars, and the Cooldown Manager.",
        type = "group",
        order = order,
        args = {
            tidyIcons = Toggle(database, "tidyIconsEnabled", {
                name = "Bigger Icons",
                desc = "Zoom action bar icons to fill their slots.",
                hidden = function() return self.lightWeightMode end,
                width = 1.5,
                order = 0, -- Era, TBC, and Mists; the micro menu art is Forever's
            }, function() self:SetupTidyIcons() end),
            hideMicroMenuArt = Toggle(database, "hideMicroMenuArt", {
                name = "Hide Micro Menu Background",
                hidden = function() return not (MicroMenu and MicroMenu.BackgroundArt) end,
                width = 1.5,
                order = 0,
            }, function() self:SetupMicroMenuArt() end),
            share = Toggle(module, "enabled", {
                name = "Share Across Characters",
                desc = "Share which extra action bars are shown across characters.",
                disabled = function() return self:InCombat() end,
                width = "full",
                order = 1,
            }, function() self:SetupActionBarToggles() end),
            bars = {
                name = "Shared Bars",
                type = "group",
                disabled = function() return ScarletUI:SettingDisabled(module.enabled, true) end,
                inline = true,
                order = 2,
                arg = { indent = 1 },
                args = bars,
            },
            cooldownManager = {
                name = "Cooldown Manager",
                type = "group",
                inline = true,
                order = 3,
                args = {
                    collapseInactiveBuffs = {
                        name = "Collapse Inactive Buffs",
                        desc = "Close the gaps left by inactive tracked buffs; needs Hide When Inactive on Tracked Buffs in Edit Mode.",
                        type = "select",
                        hidden = function() return not self:IsBuffCollapseSupported() end,
                        width = 1.5,
                        order = 0,
                        values = { OFF = "Off", START = "Left or Top", END = "Right or Bottom" },
                        sorting = { "OFF", "START", "END" },
                        get = function(_) return database.collapseInactiveBuffs end,
                        set = function(_, val)
                            database.collapseInactiveBuffs = val
                            self:SetupBuffCollapse()
                        end,
                    },
                },
            },
        },
    }
end

function ScarletUI:GetBagSettingsPage(database, defaults, order)
    -- Bag.lua (Era, TBC, and Mists) adds its Frames card there; Retail and
    -- Forever only sort. Every setting is in a card: each card is a tab.
    local page = self.GetBagModuleSettingsPage and self:GetBagModuleSettingsPage(database, defaults.bagModule, order)
        or { name = "Bags", desc = "Bag sorting and the cheapest item.", type = "group", order = order, args = {} }

    local function SortToggle(key, name, desc, toggleOrder)
        return {
            name = name,
            desc = desc,
            type = "toggle",
            width = 1.5,
            order = toggleOrder,
            hidden = function() return not self:IsBagSortSupported(key) end,
            get = function(_) return self:GetBagSort(key) end,
            set = function(_, val) self:SetBagSort(key, val) end,
        }
    end

    page.args.sortSettings = {
        name = "Sorting",
        type = "group",
        inline = true,
        order = 10,
        args = {
            shareSorting = Toggle(database.bagSortModule, "enabled", {
                name = "Share Sorting Across Characters",
                disabled = function() return self:InCombat() end,
                width = "full",
                order = 0,
            }, function() self:SetupBagSort() end),
            sortBagsRightToLeft = SortToggle("sortBagsRightToLeft", "Sort Bags Right to Left",
                "Clean Up fills your backpack first; unchecked, your leftmost bag.", 1),
            insertItemsLeftToRight = SortToggle("insertItemsLeftToRight", "Insert Items Left to Right",
                "New items go into your leftmost bag first; unchecked, your backpack.", 2),
        },
    }
    page.args.highlightSettings = {
        name = "Cheapest Item",
        type = "group",
        inline = true,
        order = 11,
        args = {
            highlightCheapestItem = Toggle(database, "highlightCheapestItem", {
                name = "Highlight Cheapest Item",
                desc = function()
                    return ("Outline the item in your bags worth least to a vendor when %d or fewer bag slots are free."):format(self.CHEAPEST_MAX_FREE_SLOTS)
                end,
                width = 1.5,
                order = 0,
            }, function() self:UpdateCheapestItem() end),
            cheapestItemCount = {
                name = "Items to Highlight",
                type = "range",
                min = 1,
                max = 10,
                step = 1,
                width = 1.5,
                order = 0.5,
                arg = { indent = 1 },
                disabled = function() return not database.highlightCheapestItem end,
                get = function(_) return database.cheapestItemCount end,
                set = function(_, val)
                    database.cheapestItemCount = val
                    self:UpdateCheapestItem()
                end,
            },
            excludeItem = {
                name = "Exclude Item",
                desc = "Alt+Click an item in your bags, or drop, Shift-click, or type it here.",
                type = "input",
                width = 1.5,
                order = 1,
                arg = { items = true, indent = 1 },
                disabled = function() return not database.highlightCheapestItem end,
                get = function() return "" end,
                set = function(_, val)
                    if not self:ExcludeCheapestItem(val) and strtrim(val or "") ~= "" then
                        self:Print("|cffff4444" .. val .. "|r is not an item in your bags or item cache. Drop or Shift-click it instead.")
                    end
                end,
            },
            excluded = {
                name = "Excluded Items",
                type = "group",
                inline = true,
                order = 2,
                arg = { indent = 1 },
                hidden = function() return next(database.cheapestItemExclusions) == nil end,
                args = self:GetCheapestExclusionOptions(database.cheapestItemExclusions),
            },
        },
    }
    return page
end

-- One Remove button per excluded item, by name.
function ScarletUI:GetCheapestExclusionOptions(exclusions)
    local GetItemInfo = C_Item and C_Item.GetItemInfo or GetItemInfo
    local GetItemInfoInstant = C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant
    local items = {}
    for id in pairs(exclusions) do
        local name, link = GetItemInfo(id)
        local icon = select(5, GetItemInfoInstant(id))
        -- Uncached items show their ID until the client loads them.
        items[#items + 1] = { id = id, sort = name or "", label = (icon and "|T" .. icon .. ":16|t " or "") .. (link or ("Item " .. id)) }
    end
    table.sort(items, function(a, b)
        if a.sort ~= b.sort then return a.sort < b.sort end
        return a.id < b.id
    end)
    local args = {}
    for i, item in ipairs(items) do
        args["item" .. item.id] = {
            name = item.label,
            type = "execute",
            order = i,
            width = "full",
            arg = { button = REMOVE or "Remove" },
            func = function() self:IncludeCheapestItem(item.id) end,
        }
    end
    return args
end

function ScarletUI:GetBankCacheSettingsPage(database, order)
    local settings = database.bankCacheModule
    local function Off() return not settings.enabled end
    return {
        name = "Characters",
        desc = "Look through any character's bags, bank, and gold from any character.",
        type = "group",
        order = order,
        args = {
            enabled = Toggle(settings, "enabled", {
                name = "Character Viewer",
                desc = "Save this character's bags and gold, and its bank when you open it (/sui bank).",
                width = 1.5,
                order = 0,
            }, function()
                self:ScheduleBankSnapshot()
                self:ScheduleCharacterSnapshot()
            end),
            open = {
                name = "Open Character Viewer",
                desc = "Same as /sui bank.",
                type = "execute",
                width = 1,
                order = 3,
                arg = { indent = 1 },
                disabled = Off,
                func = function() self:ToggleBankViewer(true) end,
            },
        },
    }
end

function ScarletUI:GetChatModuleSettingsPage(database, defaults, order)
    local module = database.chatModule;

    local function Tab(key, name, what, tabOrder, hidden)
        return Toggle(module.tabs, key, {
            name = name .. " Tab",
            desc = "For " .. what .. ".",
            hidden = hidden,
            width = 1,
            order = tabOrder,
        }, function() self:SetupChatTabs() end)
    end

    return {
        name = "Chat",
        desc = "Chat font size and tabs.",
        type = "group",
        order = order,
        args = {
            enabled = {
                name = "Manage Chat",
                desc = "Let Scarlet UI set the chat font size and tabs; turning it off reloads the UI.",
                type = "toggle",
                disabled = function() return self:InCombat() end,
                width = "full",
                order = 0,
                get = function(_) return module.enabled end,
                set = function(_, val)
                    module.enabled = val
                    if not val then
                        self:ShowReloadDialog()
                    else
                        self:SetupChat()
                    end
                end,
            },
            fontSize = {
                name = "Font Size",
                desc = "Default " .. defaults.fontSize .. ".",
                type = "range",
                disabled = function() return ScarletUI:SettingDisabled(module.enabled) end,
                min = 6,
                max = 20,
                step = 1,
                width = 1,
                order = 1,
                arg = { indent = 1 },
                get = function(_) return module.fontSize end,
                set = function(_, val)
                    module.fontSize = val
                    self:SetupChat()
                end,
            },
            tabs = {
                name = "Tabs",
                type = "group",
                disabled = function() return ScarletUI:SettingDisabled(module.enabled, true) end,
                inline = true,
                order = 2,
                arg = { indent = 1 },
                args = {
                    loot = Tab("loot", "Loot", "loot messages", 0),
                    trade = Tab("trade", "Trade", "the Trade and Services channels", 1),
                    lfg = Tab("lfg", "LFG", "the Looking For Group channel", 2, function() return self.lightWeightMode end),
                    description = {
                        name = "\nMissing a tab? Right-click a chat tab, choose Settings, then Chat Defaults.",
                        type = "description",
                        width = "full",
                        order = 3,
                    },
                }
            }
        }
    }
end

local searchQuery = ""
function ScarletUI:GetCVarModuleSettingsPage(database, order)
    local module = database.CVarModule

    local options = {
        name = "CVars",
        desc = "Set console variables (CVars) on every character.",
        type = "group",
        order = order,
        args = {
            enabled = {
                name = "Enable CVar Overrides",
                desc = "Turning this off restores your original values.",
                type = "toggle",
                disabled = function() return ScarletUI:InCombat() end,
                width = "full",
                order = 0,
                get = function(_) return module.enabled end,
                set = function(_, val)
                    if ScarletUI:InCombat() then return end
                    if val then
                        ScarletUI:RequestCVarModuleEnable()
                    else
                        ScarletUI:FinishCVarSetup(false)
                    end
                end,
            },
            description = {
                name = "Clear a value to restore a CVar's original.\n",
                type = "description",
                width = "full",
                order = 0.5,
            },
            addCustom = {
                name = "Add a CVar by Name",
                disabled = function() return ScarletUI:SettingDisabled(module.enabled) end,
                type = "group",
                inline = true,
                order = 3, -- after the list of overrides, which the settings window opens on
                args = {
                    link = {
                        name = "CVar Reference",
                        type = "input",
                        order = 1,
                        width = 1.5,
                        get = function() return "https://warcraft.wiki.gg/wiki/Console_variables" end,
                    },
                    addField = {
                        order = 0,
                        name = "",
                        desc = "Type a CVar name and press Enter.",
                        type = "input",
                        width = 1.5,
                        get = function() return "" end,
                        set = function(_, val)
                            if val == "" or not module.enabled or ScarletUI:InCombat() then return end

                            if not ScarletUI:CVarExists(val) then
                                ScarletUI:Print("|cffff4444" .. val .. "|r is not a valid CVar.")
                                return
                            end
                            ScarletUI:SnapshotCVar(val)

                            -- Un-hide if previously hidden
                            if module.hiddenCVars[val] then
                                module.hiddenCVars[val] = nil
                                module.overrides[val] = ScarletUI:ReadCVar(val)
                                if not ScarletUI:ArrayHasValue(ScarletUI.knownCVars, val) then
                                    table.insert(ScarletUI.knownCVars, val)
                                    table.sort(ScarletUI.knownCVars, function(a, b)
                                        return string.lower(a) < string.lower(b)
                                    end)
                                end
                                ScarletUI:Print("Restored CVar: |cff00ff00" .. val .. "|r")
                                AceConfigRegistry:NotifyChange("ScarletUI")
                                return
                            end

                            -- Check if already in the list
                            if ScarletUI:ArrayHasValue(ScarletUI.knownCVars, val) then
                                ScarletUI:Print("|cffff4444" .. val .. "|r is already in the CVar list.")
                                return
                            end

                            table.insert(ScarletUI.knownCVars, val)
                            table.sort(ScarletUI.knownCVars, function(a, b)
                                return string.lower(a) < string.lower(b)
                            end)

                            -- Persist custom names even when their current value is the default.
                            module.overrides[val] = ScarletUI:ReadCVar(val)
                            ScarletUI:Print("Added CVar: |cff00ff00" .. val .. "|r")

                            AceConfigRegistry:NotifyChange("ScarletUI")
                        end,
                    },
                }
            },
            search = {
                name = "Search",
                type = "group",
                disabled = function() return ScarletUI:SettingDisabled(module.enabled) end,
                inline = true,
                order = 2,
                args = {
                    searchField = {
                        order = 0,
                        name = "",
                        desc = "Filter CVars",
                        type = "input",
                        get = function() return searchQuery end,
                        set = function(_, val)
                            searchQuery = val
                            AceConfigRegistry:NotifyChange("ScarletUI")
                        end,
                        width = "full",
                    },
                }
            }
        }
    }

    local function ShouldOptionBeHidden(cvarName)
        if searchQuery == "" then
            return false
        end
        return not string.find(string.lower(cvarName), string.lower(searchQuery), 1, true)
    end

    -- Sort the known CVars, excluding hidden ones
    local sortedCVars = {}
    for _, name in ipairs(ScarletUI.knownCVars) do
        if not module.hiddenCVars[name] then
            table.insert(sortedCVars, name)
        end
    end
    -- Also include any overrides that aren't in the known list (custom CVars from previous sessions)
    for name, _ in pairs(module.overrides) do
        if not module.hiddenCVars[name] and not ScarletUI:ArrayHasValue(sortedCVars, name) then
            table.insert(sortedCVars, name)
        end
    end
    table.sort(sortedCVars, function(a, b)
        return string.lower(a) < string.lower(b)
    end)

    local orderCounter = 0
    for _, cvarName in ipairs(sortedCVars) do
        orderCounter = orderCounter + 1
        local labelKey = "label" .. orderCounter
        local inputKey = "input" .. orderCounter
        local clearKey = "clear" .. orderCounter
        local spacerKey = "spacer" .. orderCounter

        local isValid = ScarletUI:CVarExists(cvarName)
        local hasOverride = module.overrides[cvarName] ~= nil and module.overrides[cvarName] ~= false

        -- CVar name label — red if invalid, green if overridden
        local labelText
        if not isValid then
            labelText = "|cffff4444" .. cvarName .. " (invalid)|r"
        elseif hasOverride then
            labelText = "|cff00ff00" .. cvarName .. "|r"
        else
            labelText = cvarName
        end

        local labelDesc = ""
        local words = ScarletUI:BitfieldCVarWords(cvarName)
        if isValid and words then
            labelDesc = "Parts to turn on, separated by commas: " .. words .. "."
        elseif isValid then
            labelDesc = "Default: " .. tostring(GetCVarDefault(cvarName))
        end

        options.args.search.args[labelKey] = {
            name = labelText,
            desc = labelDesc,
            type = "description",
            width = 1.2,
            order = orderCounter * 5 - 4,
            hidden = function() return ShouldOptionBeHidden(cvarName) end,
        }

        -- Override input field
        options.args.search.args[inputKey] = {
            name = "",
            desc = isValid and ("Current: " .. tostring(ScarletUI:ReadCVar(cvarName))) or "Not on this client.",
            type = "input",
            width = 0.6,
            order = orderCounter * 5 - 3,
            get = function()
                if module.overrides[cvarName] then
                    return module.overrides[cvarName]
                end
                return isValid and ScarletUI:ReadCVar(cvarName) or ""
            end,
            validate = function(_, val)
                return val == "" or ScarletUI:IsValidCVarValue(cvarName, val)
                    or ("Use " .. tostring(words) .. ", separated by commas.")
            end,
            set = function(_, val)
                if not module.enabled or ScarletUI:InCombat() then return end
                if val == "" then
                    ScarletUI:ClearCVarOverride(cvarName)
                else
                    module.overrides[cvarName] = val
                    ScarletUI:SetupCVars()
                end
                AceConfigRegistry:NotifyChange("ScarletUI")
            end,
            disabled = function() return not isValid end,
            hidden = function() return ShouldOptionBeHidden(cvarName) end,
        }

        -- Clear button
        options.args.search.args[clearKey] = {
            name = "Default",
            desc = "Set to WoW's default; your original stays saved.",
            type = "execute",
            width = 0.5,
            order = orderCounter * 5 - 2,
            func = function()
                ScarletUI:SetCVarDefault(cvarName)
                AceConfigRegistry:NotifyChange("ScarletUI")
            end,
            disabled = function() return not isValid end,
            hidden = function() return ShouldOptionBeHidden(cvarName) end,
        }

        -- Remove button
        local removeKey = "remove" .. orderCounter
        options.args.search.args[removeKey] = {
            name = "Remove",
            desc = "Restore your original value and drop this CVar from the list.",
            type = "execute",
            width = 0.5,
            order = orderCounter * 5 - 1,
            func = function()
                if ScarletUI:InCombat() then return end
                ScarletUI:ClearCVarOverride(cvarName)
                module.hiddenCVars[cvarName] = true
                AceConfigRegistry:NotifyChange("ScarletUI")
            end,
            hidden = function() return ShouldOptionBeHidden(cvarName) end,
        }

        -- Spacer
        options.args.search.args[spacerKey] = {
            name = "",
            type = "description",
            width = "full",
            order = orderCounter * 5,
            hidden = function() return ShouldOptionBeHidden(cvarName) end,
        }
    end

    return options
end

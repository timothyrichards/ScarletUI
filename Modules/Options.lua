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
        desc = "Interface tweaks, item levels, tracking, and shortcuts.",
        type = "group",
        order = order,
        args = {
            -- Small additions to Blizzard's frames, a card per part of the screen.
            -- Keys stay unique across the cards: the page's switch saves by key.
            interface = {
                name = "Interface",
                type = "group",
                inline = true,
                order = 1,
                args = {
                    experience = {
                        name = "Experience Bar",
                        type = "group",
                        inline = true,
                        order = 0,
                        args = {
                            xpPerHour = Toggle(database, "xpPerHour", {
                                name = "XP per Hour",
                                desc = "Show your experience per hour and time to level above the experience bar. Hover it for session details; right-click it to reset the session. Also toggled by /sui xp.",
                                hidden = function() return not self.xpPerHourFrame end,
                                width = 1.5,
                                order = 0,
                            }, function() self.UpdateXPPerHour() end),
                            questXPBar = Toggle(database, "questXPBar", {
                                name = "Quest XP Preview",
                                desc = "Shade in gold the part of your experience bar that turning in your completed quests would fill.",
                                hidden = function() return not self.questXPBarFrame end,
                                width = 1.5,
                                order = 1,
                            }, function() self:UpdateQuestXPBar() end),
                        },
                    },
                    mapAndTooltips = {
                        name = "Map and Tooltips",
                        type = "group",
                        inline = true,
                        order = 1,
                        args = {
                            zoneLevels = Toggle(database, "zoneLevels", {
                                name = "Zone Levels on World Map",
                                desc = "Show a zone's level range, colored by difficulty, when you hover over it on the world map.",
                                hidden = function() return not self.zoneLevelsHooked end,
                                width = 1.5,
                                order = 0,
                            }),
                            spellCostPercent = Toggle(database, "spellCostPercent", {
                                name = "Mana Cost in Tooltips",
                                desc = "Show a spell's mana cost as a percent of your maximum mana, such as \"105 Mana (8%)\". Heals and shields also show healing or absorb per mana (English clients only).",
                                width = 1.5,
                                order = 1,
                            }),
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
                                desc = "After you spend mana, a marker crosses your mana bar for the 5 seconds until spirit mana regeneration resumes.",
                                hidden = function() return not self.fiveSecondRuleFrame end,
                                width = 1.5,
                                order = 0,
                            }),
                            swingTimerHeader = {
                                name = "Swing Timer",
                                type = "header",
                                order = 1,
                            },
                            swingMainHandOnlyWhileSwinging = Toggle(database, "swingMainHandOnlyWhileSwinging", {
                                name = "Main Hand Only While Swinging",
                                desc = "Show the main-hand swing timer only while a main-hand swing is running. It keeps its place, so the other bars don't move. Edit Mode still shows it.",
                                hidden = function() return not (self.UpdateSwingOnlyBars and SwingTimerMainHandFrame) end,
                                width = 1.5,
                                order = 2,
                            }, function() self.UpdateSwingOnlyBars() end),
                            swingOffHandOnlyWhileSwinging = Toggle(database, "swingOffHandOnlyWhileSwinging", {
                                name = "Off Hand Only While Swinging",
                                desc = "Show the off-hand swing timer only while an off-hand swing is running. It keeps its place, so the other bars don't move. Edit Mode still shows it.",
                                hidden = function() return not (self.UpdateSwingOnlyBars and SwingTimerOffHandFrame) end,
                                width = 1.5,
                                order = 3,
                            }, function() self.UpdateSwingOnlyBars() end),
                            swingRangedOnlyWhileSwinging = Toggle(database, "swingRangedOnlyWhileSwinging", {
                                name = "Ranged Only While Swinging",
                                desc = "Show the ranged swing timer only while a ranged swing is running, such as after a throw. It keeps its place, so the other bars don't move. Edit Mode still shows it.",
                                hidden = function() return not (self.UpdateSwingOnlyBars and SwingTimerRangedFrame) end,
                                width = 1.5,
                                order = 4,
                            }, function() self.UpdateSwingOnlyBars() end),
                            autoShotClip = Toggle(database, "autoShotClip", {
                                name = "Auto Shot and Wand Clipping Window",
                                desc = "Shade the end of the ranged swing timer: the half-second windup before an Auto Shot or wand shot, when moving cancels the shot. Shorter with ranged haste. Hunters with a bow, gun or crossbow and anyone with a wand.",
                                hidden = function() return not self.autoShotClipBand end,
                                width = 1.5,
                                order = 5,
                            }, function() self.UpdateAutoShotClip() end),
                            hunterDeadZone = Toggle(database, "hunterDeadZone", {
                                name = "Hunter Dead Zone",
                                desc = "Tint the ranged swing timer red and label it while your hostile target is too far for melee but inside Auto Shot's 8 yard minimum range.",
                                hidden = function() return not self.hunterDeadZoneOverlay end,
                                width = 1.5,
                                order = 6,
                            }, function() self.UpdateHunterDeadZone() end),
                        },
                    },
                    frames = {
                        name = "Buff and Loot Frames",
                        type = "group",
                        inline = true,
                        order = 3,
                        args = {
                            collapseInactiveBuffs = {
                                name = "Collapse Inactive Buffs",
                                desc = "Close the gaps the Cooldown Manager leaves for inactive tracked buffs by sliding the active ones toward one end.\n\nOnly has an effect when Hide When Inactive is checked for Tracked Buffs in Edit Mode.",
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
                            moveLootRolls = {
                                name = "Loot Roll Position",
                                desc = "Unlock the Need/Greed/Pass roll frames to drag them where you want, with X/Y sliders and Reset in a small window. Right-click the placeholder, close the window, or click Move again to lock. Also toggled by /sui loot.",
                                type = "execute",
                                hidden = function() return not GroupLootContainer end,
                                width = 1.5,
                                order = 1,
                                arg = { button = "Move" },
                                func = function() self:ToggleLootRollMover() end,
                            },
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
                                desc = "Adds a Talent Build button to the talent window. Paste a build copied as plain text (or its link) from Wowhead's Forever talent calculator and the talents it wants get a dim border, while the next one to learn glows gold (one for each unspent point) and the next three steps are numbered. A list beside the window shows the steps to come.",
                                width = 1.5,
                                order = 0,
                            }, function() self:UpdateTalentBuild() end),
                        },
                    },
                }
            },
            itemLevel = {
                name = "Item Level",
                type = "group",
                inline = true,
                order = 2,
                args = {
                    itemLevelCharacter = Toggle(database, "itemLevelCharacter", {
                        name = "Character Window",
                        desc = "Show item levels on the equipment in your character window.",
                        width = 1,
                        order = 0,
                    }, function() self:CharacterFrameItemLevel() end),
                    itemLevelInspect = Toggle(database, "itemLevelInspect", {
                        name = "Inspect Window",
                        desc = "Show item levels on the equipment of players you inspect.",
                        width = 1,
                        order = 1,
                    }, function() self:InspectFrameItemLevel() end),
                    enchantText = Toggle(database, "enchantText", {
                        name = "Enchants",
                        desc = "Show each item's enchant beside its slot in the character and inspect windows. Slots that could be enchanted but are not say No enchant in red; rings count only where this expansion lets everyone enchant them, or you are an enchanter.",
                        width = 1,
                        order = 3,
                    }, function()
                        self:CharacterFrameItemLevel()
                        self:InspectFrameItemLevel()
                    end),
                    itemLevelBag = Toggle(database, "itemLevelBag", {
                        name = "Bags and Bank",
                        desc = "Show item levels on equipment in your bags and bank.",
                        width = 1,
                        order = 2,
                    }, function() self:BagItemLevel() end),
                    itemSetOutline = Toggle(database, "itemSetOutline", {
                        name = "Gear Set Glow",
                        desc = "Items saved in one of your Equipment Manager gear sets glow teal instead of showing their quality border. Shows in your bags and bank, the character window, and the Characters viewer.",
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
                        desc = "Color every item level the same instead of by item quality.",
                        width = 1,
                        order = 5,
                    }, function()
                        self:CharacterFrameItemLevel()
                        self:BagItemLevel()
                    end),
                    itemLevelColor = {
                        name = "Color",
                        desc = "The color item levels use while Single Color is on.",
                        type = "color",
                        width = 1,
                        order = 6,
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
            tracking = {
                name = "Minimap Tracking",
                type = "group",
                inline = true,
                order = 0,
                args = {
                    enabled = Toggle(database.trackingModule, "enabled", {
                        name = "Share Across Characters",
                        desc = "Share what is checked in the minimap tracking menu across characters. Saved on logout and applied on login; a character only receives the entries it has.",
                        disabled = function() return self:InCombat() end,
                        width = 1,
                        order = 3,
                    }, function() self:SetupTracking() end),
                    findMinerals = Toggle(database.trackingModule.alwaysOn, 2580, {
                        name = "Always Find Minerals",
                        desc = "Turn on Find Minerals at login and after you resurrect, on characters that know it.",
                        width = 1,
                        order = 0,
                    }, function() self:ApplyAlwaysOnTracking() end),
                    findHerbs = Toggle(database.trackingModule.alwaysOn, 2383, {
                        name = "Always Find Herbs",
                        desc = "Turn on Find Herbs at login and after you resurrect, on characters that know it.",
                        width = 1,
                        order = 1,
                    }, function() self:ApplyAlwaysOnTracking() end),
                    switchInterval = {
                        name = "Switch Interval",
                        desc = "Seconds between switching Find Minerals and Find Herbs, on clients that track only one at a time. Switching pauses in combat, in cities, inns, and instances, and while casting, looting, or hovering the minimap. Turn one of the two off to stop switching.",
                        type = "range",
                        min = 2,
                        max = 20,
                        step = 1,
                        width = 1,
                        order = 2,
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
                    minimapIcon = {
                        name = "Minimap Icon",
                        desc = "Show the Scarlet UI button on the minimap. Left-click opens these settings; right-click toggles the character viewer; Shift-right-click opens Edit Mode.",
                        type = "toggle",
                        width = 1,
                        order = 0,
                        get = function(_) return not database.minimapIcon.hide end,
                        set = function(_, val)
                            database.minimapIcon.hide = not val
                            self:SetupMinimapIcon()
                        end,
                    },
                    sui = Toggle(database.gameMenuButtons, "sui", {
                        name = "Esc Menu: Scarlet UI",
                        desc = "Add a Scarlet UI button below the escape menu that opens these settings.",
                        width = 1,
                        order = 1,
                    }),
                    cooldownManager = Toggle(database.gameMenuButtons, "cooldownManager", {
                        name = "Esc Menu: Cooldown Manager",
                        desc = "Add a Cooldown Manager button below the escape menu that opens Blizzard's Advanced Cooldown Settings.",
                        width = 1,
                        order = 2,
                        hidden = function() return not CooldownViewerSettings end,
                    }),
                    whatsNew = Toggle(database, "whatsNew", {
                        name = "What's New After Updates",
                        desc = "After Scarlet UI updates, show what changed once, at your next login.",
                        width = 1,
                        order = 3,
                    }),
                    showWhatsNew = {
                        name = "What's New",
                        desc = "Show what changed in recent versions, and what Scarlet UI does that you may not know about. Also /sui whatsnew.",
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
                        desc = "Restore every Scarlet UI setting to its default.",
                        type = "execute",
                        width = 1,
                        order = 0,
                        func = function()
                            StaticPopup_Show('SCARLET_RESTORE_DEFAULTS_DIALOG')
                        end,
                    },
                    resetToBlizzard = {
                        name = "Reset to Blizzard UI",
                        desc = "Change every setting to match the default Blizzard UI. This reloads the UI.",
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
        }
    }
end

function ScarletUI:GetFishingSettingsPage(database, order)
    local function Off() return self:InCombat() or not database.fishingModule.enabled end
    return {
        name = "Fishing",
        desc = "One key to cast, hook the bobber, and apply lures while a fishing pole is equipped.",
        type = "group",
        hidden = function() return not self.fishingFrame end,
        disabled = function() return self:InCombat() end,
        order = order,
        args = {
            enabled = Toggle(database.fishingModule, "enabled", {
                name = "Fishing Mode",
                desc = "While a fishing pole is equipped, the fishing key casts Fishing, then hooks the bobber during the cast. The key keeps its normal action in combat and while you move.\n\nA small bar shows while the mode is on. Click the lure on it to pick which one is applied; drag the Fishing icon to move it, Ctrl-click it to reset its position.",
                width = 1,
                order = 0,
            }, function() self:UpdateFishing() end),
            key = {
                name = "Fishing Key",
                desc = "The key that fishes while a fishing pole is equipped. It keeps its normal action the rest of the time.",
                type = "keybinding",
                width = 1,
                order = 1,
                disabled = Off,
                get = function(_) return database.fishingModule.key end,
                set = function(_, val)
                    database.fishingModule.key = val
                    self:UpdateFishing()
                end,
            },
            autoLure = Toggle(database.fishingModule, "autoLure", {
                name = "Auto Apply Lures",
                desc = "When the pole has no lure, the fishing key first applies one from your bags: the lure picked on the fishing bar, or the best one.",
                width = 1,
                order = 2,
                disabled = Off,
            }, function() self:UpdateFishing() end),
        },
    }
end

-- Each reminder is its own icon; the page has no switch of its own.
function ScarletUI:GetRemindersSettingsPage(database, order)
    local page = {
        name = "Reminders",
        desc = "Icons that show while a buff is missing and your bags hold the item for it, and macros that use your best food, drink, and potions.",
        type = "group",
        hidden = function()
            return not (self.xpFoodFrame or self.weaponReminderFrame or self.flaskReminderFrame or self.elixirReminderFrame or self.campReminderFrames
                or self.classBuffFrames or self.conjureFrames or self.warlockStoneFrames)
        end,
        order = order,
        args = {
            xpFood = Toggle(database.xpFoodModule, "enabled", {
                name = "Food Buff",
                desc = "Show an icon while you are not Well Fed and your bags hold food that gives the buff. Right-click the icon to eat; left-click it to choose which food it shows. Hidden in combat; drag any reminder icon to move them all, Ctrl-click one to reset their position.",
                hidden = function() return not self.xpFoodFrame end,
                width = 1.5,
                order = 0,
            }, function() self:UpdateXPFood() end),
            weapon = Toggle(database.weaponReminderModule, "enabled", {
                name = "Weapon Enhancements",
                desc = "Show an icon while a weapon has no temporary enchant and your bags hold a sharpening stone, weightstone, oil, or poison that fits it. Right-click the icon to apply it; left-click it to choose which one it shows. Hidden in combat; drag any reminder icon to move them all, Ctrl-click one to reset their position.",
                hidden = function() return not self.weaponReminderFrame end,
                width = 1.5,
                order = 1,
            }, function() self:UpdateWeaponReminder() end),
            flask = Toggle(database.flaskReminderModule, "enabled", {
                name = "Flasks",
                desc = "Show an icon while no flask is active and your bags hold one, strongest first. Where a flask replaces elixirs (Burning Crusade and later), it waits while an elixir is active. Right-click the icon to drink it; left-click it to choose which one it shows. Hidden in combat; drag any reminder icon to move them all, Ctrl-click one to reset their position.",
                hidden = function() return not self.flaskReminderFrame end,
                width = 1.5,
                order = 1.4,
            }, function()
                self:UpdateFlaskReminder()
                -- Elixirs wait for a flask only while its icon is on.
                self:UpdateElixirReminder()
            end),
            elixir = Toggle(database.elixirReminderModule, "enabled", {
                name = "Elixirs",
                desc = "Show an icon while your bags hold an elixir whose buff you don't have, strongest first. Of two that give the same buff only the stronger counts. One the game refuses moves to the back of the line. Where a flask replaces elixirs (Burning Crusade and later), it waits while a flask is active or the flask icon shows. Right-click the icon to drink it; left-click it to choose which one it shows. Hidden in combat; drag any reminder icon to move them all, Ctrl-click one to reset their position.",
                hidden = function() return not self.elixirReminderFrame end,
                width = 1.5,
                order = 1.5,
            }, function() self:UpdateElixirReminder() end),
            camp = Toggle(database.campReminderModule, "enabled", {
                name = "Camp Items",
                desc = "Add a switch to the front of the reminders that flips them to a page of camp items: an icon for each profession whose campfire kits or camp items are in your bags. Right-click an icon to use the item; left-click it to choose which one it shows.",
                hidden = function() return not self.campReminderFrames end,
                width = 1.5,
                order = 2,
            }, function() self:UpdateCampReminders() end),
            remindersAnchor = {
                name = "Bar Anchor",
                desc = "Which end of the reminders bar stays put as icons come and go. Center: the bar keeps the spot it has today, and once you drag it the row shrinks toward its middle. Left: the first icon stays at the left and the row grows to the right. Right: the first icon stays at the right and the row grows to the left. The bar doesn't move when you change this; drag any reminder icon to move it.",
                type = "select",
                width = 1.5,
                order = 2.99,
                values = { CENTER = "Center", LEFT = "Left", RIGHT = "Right" },
                sorting = { "CENTER", "LEFT", "RIGHT" },
                get = function(_) return database.remindersAnchor end,
                set = function(_, val)
                    database.remindersAnchor = val
                    self:UpdateRemindersAnchor()
                end,
            },
            consumableMacros = Toggle(database, "consumableMacros", {
                name = "Consumable Macros",
                desc = "Keep four general (account-wide) macros, SUI Food, SUI Water, SUI Health and SUI Mana, pointed at the best item in your bags: conjured first, then the one that restores the most that your level allows. Food and Water eat and drink; Health and Mana use only a healthstone, healing potion, mana potion or mana gem, never food or drink. Food that makes you Well Fed is left out. Updated when your bags change, after combat; turning this off leaves the macros as they are.",
                width = 1.5,
                order = 3,
            }, function() self:UpdateConsumableMacros() end),
            bandageMacro = Toggle(database, "bandageMacro", {
                name = "Bandage Macro",
                desc = "Keep a general (account-wide) macro, SUI Bandage, pointed at the bandage in your bags that heals the most that your First Aid skill and level allow, used on yourself. Battleground bandages count only inside their battleground. Updated when your bags change, after combat; turning this off leaves the macro as it is.",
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
            and "Show an icon while your main hand, or your off hand when it holds a weapon, has no temporary enchant and you have the mana to cast an imbue. Right-click the icon to cast it; left-click it to choose Rockbiter, Flametongue, Frostbrand or Windfury for that hand, saved for this character. Without a choice it casts the one you cast last."
            or "Show an icon while " .. who .. " and you have the mana or rage to cast it. Right-click the icon to cast it"
                .. (buff.scope == "group" and " on them; its number is how many lack it" or "") .. "."
        page.args["classBuff_" .. buff.key] = Toggle(database.classBuffReminders[buff.key], "enabled", {
            name = buff.name,
            desc = what .. " Hidden in combat; drag any reminder icon to move them all, Ctrl-click one to reset their position.",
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
            desc = "Show an icon while your bags hold fewer stacks of conjured " .. what .. " than this. Right-click it to cast the highest rank of Conjure " .. icon.conjure.label .. " you know; its tooltip shows how many stacks you have. Only the " .. what .. " your current rank makes counts, a part stack as its share; leftovers from lower ranks don't. 0 turns it off. Hidden in combat; drag any reminder icon to move them all, Ctrl-click one to reset their position.",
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
            desc = "Show an icon while your bags hold no " .. label .. " of any rank and at least one Soul Shard. Right-click it to cast the highest rank of Create " .. label .. " you know. Without a Soul Shard it stays hidden. Hidden in combat; drag any reminder icon to move them all, Ctrl-click one to reset their position.",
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
            desc = "Show " .. stats .. ". Saved for this character; one you never switched follows its class.",
            type = "toggle",
            width = 1,
            order = roleOrder,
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
                desc = "Show your combat stats on screen, updated as they change. Drag a panel by its icon to move it; Ctrl-click the icon to reset its position.\n\nThe same stats are published as a \"ScarletUI Stats\" data feed for Titan Panel and other broker displays.",
                width = 1,
                order = 0,
            }, function() self:PlaceStatDisplay() end),
            layout = {
                name = "Layout",
                desc = "One Panel puts the stats you show together in a single panel. Separate Panels gives melee, ranged, and caster each their own panel to drag around.",
                type = "select",
                width = 1,
                order = 1,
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
                desc = "How One Panel arranges the roles: side by side, or stacked one above another. Separate Panels ignore it.",
                type = "select",
                width = 1,
                order = 2,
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
        desc = "Party and raid frames that follow WoW's own settings for Blizzard's, with Scarlet UI's features on top.",
        type = "group",
        disabled = function() return self:InCombat() end,
        order = order,
        args = {
            enabled = Toggle(settings, "enabled", {
                name = "Raid Frames (experimental)",
                desc = "Replaces Blizzard's party and raid frames with Blizzard's own raid frames, where Edit Mode puts Blizzard's and laid out by Edit Mode's Party Frames and Raid Frames settings and the Raid Frames options of the Interface settings, with Scarlet UI's features on top. In Edit Mode, Blizzard's show in their place, to move and set up there; changes apply when Edit Mode closes, and in combat, layout and size changes wait for it to end.\n\nNeeds a reload. Some displays may not work in combat yet: one that fails is turned off until the next reload, and /sui raidframes lists what failed.",
                width = 1,
                order = 0,
            }, function() self:ShowReloadDialog() end),
            anchorCorner = {
                name = "Anchor Corner",
                desc = "The corner of Edit Mode's raid frame box that the raid groups sit in. They stack away from it: from a bottom corner Group 1 is at the bottom, and a group that isn't full sits on the corner's side. The box is as big as Edit Mode shows it for View Raid Size; a bigger raid goes on past it.\n\nWith Edit Mode's combined groups there is no box: the frames start at Edit Mode's position. The party frames stay at Edit Mode's position.",
                type = "select",
                width = 1,
                order = 1,
                values = { TOPLEFT = "Top Left", TOPRIGHT = "Top Right", BOTTOMLEFT = "Bottom Left", BOTTOMRIGHT = "Bottom Right" },
                sorting = { "TOPLEFT", "TOPRIGHT", "BOTTOMLEFT", "BOTTOMRIGHT" },
                disabled = Off,
                get = function(_) return settings.anchorCorner end,
                set = function(_, val)
                    settings.anchorCorner = val
                    Apply()
                end,
            },
            smallRaidVertical = Toggle(settings, "smallRaidVertical", {
                name = "Vertical Groups in Small Raids",
                desc = "In a raid of 10 or fewer players, the raid groups stand side by side as columns, as with Edit Mode's Separate Groups Vertical, whatever Edit Mode's Groups says. With 11 or more, Edit Mode's Groups applies. If the raid passes 10 in combat, the layout changes when combat ends.",
                width = 1,
                order = 2,
                disabled = Off,
            }, Apply),
            groupRoles = Toggle(settings, "groupRoles", {
                name = "Sort Groups by Role",
                desc = "With separate groups, each raid group lists tanks, then healers, then damage, then players with no role. Off, as Blizzard's: the raid window's order.\n\nIn a party and with combined groups, Edit Mode's Sort Players By decides.",
                width = 1,
                order = 3,
                disabled = Off,
            }, Apply),
        },
    }
end

-- Each gimmick has its own switch, off by default; the page has none of its own.
-- Seal Slots is the only one, so the page shows only where it is set up (Forever).
function ScarletUI:GetGimmicksSettingsPage(database, order)
    return {
        name = "Gimmicks",
        desc = "Just for fun: shows for lucky procs.",
        type = "group",
        order = order,
        hidden = function() return not self.sealSlotsSupported end,
        args = {
            sealSlots = Toggle(database.gimmicks.sealSlots, "enabled", {
                name = "Seal Slots",
                desc = function()
                    return "A slot machine for Unsealed Wrath: when a seal twist spends your stored seals, three reels spin and each lands on what its stack did. For a Retribution Paladin with the talent."
                        .. (self.sealSlotsStandalone and "\n\nThe separate SealSlots addon is running. Turning this on turns that addon off; /reload to switch." or "")
                        .. "\n\n/sealslots test spins a made-up result."
                end,
                width = 1.5,
                order = 0,
            }, function(val) self:UpdateSealSlots(val) end),
            sound = Toggle(database.gimmicks, "sound", {
                name = "Seal Slots Sounds",
                desc = "Play Seal Slots' sound effects: the reels turning and paying out.",
                width = 1.5,
                order = 3,
                disabled = function() return not database.gimmicks.sealSlots.enabled end,
            }),
        },
    }
end

-- Features that read auction prices (ScarletUI:AuctionPrice). Without Auctionator
-- or BootyBayBroker the page is grayed out, reads off without touching the saved
-- settings, and each description says what is needed instead.
function ScarletUI:GetAuctionSettingsPage(database, order)
    local function Desc(text)
        return function()
            if not self:HasPriceSource() then
                return "Requires the Auctionator or BootyBayBroker addon for auction prices."
            end
            return text
        end
    end
    return {
        name = "Auction Prices",
        desc = Desc("Features that use auction prices from Auctionator or BootyBayBroker. They are as fresh as that addon's prices."),
        type = "group",
        disabled = function() return not self:HasPriceSource() end,
        order = order,
        args = {
            craftProfit = {
                name = "Craft Profit",
                desc = Desc("Add a Craft Profit tab to the profession window listing the recipes that make a profit, or break even while still giving a skill-up. Open a profession window to scan its recipes; /cp opens the list in its own window."),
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
            crateFillCosts = {
                name = "Crate Fill Costs in Tooltips",
                desc = Desc("Show what each bundle that fills a supply crate costs and highlight the cheapest one. Scan the auction house again to refresh the prices."),
                type = "toggle",
                width = 1.5,
                order = 1,
                get = function(_) return self:HasPriceSource() and database.crateFillCosts end,
                set = function(_, val) database.crateFillCosts = val end,
            },
            writInfo = {
                name = "Craftsman's Writ Info in Tooltips",
                desc = Desc("Show the reputation a Craftsman's Writ gives and what its requested items cost, to compare writs. Humans get the Diplomacy bonus. Scan the auction house again to refresh the prices."),
                type = "toggle",
                width = 1.5,
                order = 2,
                get = function(_) return self:HasPriceSource() and database.writInfo end,
                set = function(_, val) database.writInfo = val end,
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
            desc = "Share whether Action Bar " .. (i + 1) .. " is shown. Unchecked, each character keeps its own setting.",
            type = "toggle",
            width = 1,
            order = i,
            get = function(_) return not module.ignored[i] end,
            set = function(_, val) module.ignored[i] = not val or nil end,
        }
    end

    return {
        name = "Action Bars",
        desc = "Action bar icons, the micro menu, and sharing which bars are shown across characters.",
        type = "group",
        order = order,
        args = {
            tidyIcons = Toggle(database, "tidyIconsEnabled", {
                name = "Bigger Icons",
                desc = "Zoom the icons on the action bars past their borders so they fill their slots.",
                hidden = function() return self.lightWeightMode end,
                width = 1.5,
                order = 0, -- Era, TBC, and Mists; the micro menu art is Forever's
            }, function() self:SetupTidyIcons() end),
            hideMicroMenuArt = Toggle(database, "hideMicroMenuArt", {
                name = "Hide Micro Menu Background",
                desc = "Hide the frame and background art behind the micro menu buttons.",
                hidden = function() return not (MicroMenu and MicroMenu.BackgroundArt) end,
                width = 1.5,
                order = 0,
            }, function() self:SetupMicroMenuArt() end),
            enabled = Toggle(module, "enabled", {
                name = "Share Across Characters",
                desc = "Share which extra action bars are shown (the Action Bar checkboxes in Blizzard's settings) across characters. Saved on logout and applied on login.",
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
                args = bars,
            },
        },
    }
end

function ScarletUI:GetBagSettingsPage(database, defaults, order)
    -- Bag.lua (Era, TBC, and Mists) owns the page there; Retail and Forever only sort.
    local page = self.GetBagModuleSettingsPage and self:GetBagModuleSettingsPage(database, defaults.bagModule, order)
        or { name = "Bags", desc = "Bag sorting and highlights.", type = "group", order = order, args = {} }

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
            sortBagsRightToLeft = SortToggle("sortBagsRightToLeft", "Sort Bags Right to Left",
                "Clean Up packs items into your backpack (the rightmost bag) first. Unchecked, it starts from your leftmost bag.", 0),
            insertItemsLeftToRight = SortToggle("insertItemsLeftToRight", "Insert Items Left to Right",
                "New items go into your leftmost bag first. Unchecked, they go into your backpack (the rightmost bag) first.", 1),
        },
    }
    -- Module switches lead each page; this one follows Bag.lua's Custom Bag Frames.
    page.args.shareSorting = Toggle(database.bagSortModule, "enabled", {
        name = "Share Sorting Across Characters",
        desc = "Share the two Sorting settings below across characters. Saved on logout and applied on login.",
        disabled = function() return self:InCombat() end,
        width = "full",
        order = 0.5,
    }, function() self:SetupBagSort() end)
    page.args.highlightSettings = {
        name = "Highlights",
        type = "group",
        inline = true,
        order = 11,
        args = {
            highlightCheapestItem = Toggle(database, "highlightCheapestItem", {
                name = "Highlight Cheapest Item",
                desc = "Outline the item or stack in your bags with the lowest total vendor value, so you know what to sell or destroy when your bags are full. Unsellable items, consumables, quest items, profession tools, items in equipment sets, and items you exclude below are ignored.",
                width = 1.5,
                order = 0,
            }, function() self:UpdateCheapestItem() end),
            cheapestItemCount = {
                name = "Items to Highlight",
                desc = "How many of the cheapest items in your bags to outline.",
                type = "range",
                min = 1,
                max = 10,
                step = 1,
                width = 1.5,
                order = 0.5,
                disabled = function() return not database.highlightCheapestItem end,
                get = function(_) return database.cheapestItemCount end,
                set = function(_, val)
                    database.cheapestItemCount = val
                    self:UpdateCheapestItem()
                end,
            },
            excludeItem = {
                name = "Exclude Item",
                desc = "Alt+Click an item in your bags to keep it from being highlighted, and again to undo. You can also drop an item here, click in the box and Shift-click an item, or type an item's name or paste its link and press Enter. Excluded items are listed below.",
                type = "input",
                width = 1.5,
                order = 1,
                arg = { items = true },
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
        desc = "Remember each character's bags, bank, gold, level, and rested XP, to look through them from any character.",
        type = "group",
        order = order,
        args = {
            enabled = Toggle(settings, "enabled", {
                name = "Character Viewer",
                desc = "Save this character's bags, gold, level, rested XP, and zone at login and logout and when they change, and its bank each time you open it. /sui bank, or the button below, then shows any saved character on the account.",
                width = 1.5,
                order = 0,
            }, function()
                self:ScheduleBankSnapshot()
                self:ScheduleCharacterSnapshot()
            end),
            tooltip = Toggle(settings, "tooltip", {
                name = "Bank Counts in Tooltips",
                desc = "Add how many of an item your bank holds to its tooltip, with a line for each other character on this realm whose bank holds some.",
                width = 1.5,
                order = 1,
                disabled = Off,
            }),
            restedReminder = Toggle(settings, "restedReminder", {
                name = "Rested XP Reminder",
                desc = "When you log in, show a small window listing your other characters below the level cap with at least half a level of rested XP, most rested first.",
                width = 1.5,
                order = 2,
                disabled = Off,
            }),
            open = {
                name = "Open Character Viewer",
                desc = "Show the saved bags and bank of any character on the account. Same as /sui bank or /sui chars.",
                type = "execute",
                width = 1,
                order = 3,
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
            desc = "Create a chat tab for " .. what .. ".",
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
                desc = "Let Scarlet UI set the chat font size and create chat tabs. Turning this off reloads the UI.",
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
                desc = "Font size for chat windows.\n(Default " .. defaults.fontSize .. ")",
                type = "range",
                disabled = function() return ScarletUI:SettingDisabled(module.enabled) end,
                min = 6,
                max = 20,
                step = 1,
                width = 1,
                order = 1,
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
                args = {
                    loot = Tab("loot", "Loot", "loot messages", 0),
                    trade = Tab("trade", "Trade", "the Trade and Services channels", 1),
                    lfg = Tab("lfg", "LFG", "the Looking For Group channel", 2, function() return self.lightWeightMode end),
                    description = {
                        name = "\nIf a tab does not appear, right-click any chat tab, choose Settings, then click Chat Defaults.",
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
        desc = "Override console variables (CVars) on every character. Turning overrides off restores your original values.",
        type = "group",
        order = order,
        args = {
            enabled = {
                name = "Enable CVar Overrides",
                desc = "Apply the overrides below on every character. Meant for advanced users. Turning this off restores your original values and keeps the overrides for later.",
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
                name = "Clear a value or press Remove to restore a CVar's original value. Default sets it to WoW's default.\n",
                type = "description",
                width = "full",
                order = 0.5,
            },
            addCustom = {
                name = "Add a CVar by Name",
                disabled = function() return ScarletUI:SettingDisabled(module.enabled) end,
                type = "group",
                inline = true,
                order = 1,
                args = {
                    link = {
                        name = "CVar Reference",
                        desc = "Copy this address to look up console variables.",
                        type = "input",
                        order = 1,
                        width = 1.5,
                        get = function() return "https://warcraft.wiki.gg/wiki/Console_variables" end,
                    },
                    addField = {
                        order = 0,
                        name = "",
                        desc = "Type a CVar name and press Enter to add it.",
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
            labelDesc = "Type the parts to turn on, separated by commas: " .. words .. "."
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
            desc = isValid and ("Current: " .. tostring(ScarletUI:ReadCVar(cvarName))) or "This CVar does not exist on this client.",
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
            desc = "Set this CVar to WoW's default. Your original value stays saved so it can be restored.",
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
            desc = "Restore your original value and remove this CVar from the list. Add it again by name to bring it back.",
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

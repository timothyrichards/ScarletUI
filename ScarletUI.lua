ScarletUI = LibStub("AceAddon-3.0"):NewAddon("ScarletUI", "AceConsole-3.0", "AceTimer-3.0")
local AceDB = LibStub("AceDB-3.0")
local AceConfig = LibStub("AceConfig-3.0")
local AceConfigDialog = LibStub("AceConfigDialog-3.0")
local AceConfigRegistry = LibStub("AceConfigRegistry-3.0")

-- Slow handler timer (/sui perf): while on, any of our handlers that runs
-- longer than ScarletUI.slowLimit milliseconds prints its name and time,
-- measured with the client's debugprofilestop. Only our own functions are
-- timed: Run, Timed and the event dispatcher below wrap nothing of Blizzard's
-- or other add-ons'. Off (nil) it costs one check per call.
-- For a job spread over frames the line also says where the slice's time went
-- (ScarletUI:RunSlice in Modules/Helpers.lua notes it), and for every handler
-- whether the PC itself was slow.

-- How slow the PC is right now: a small fixed loop's time as a multiple of its
-- best this session. debugprofilestop is real time, so a busy PC inflates every
-- number the timer prints, and this loop with them.
-- ponytail: timed right after the slow handler, so it misses a hitch that has
-- passed, and on a PC busy all session the best is a busy one too.
local best
local function Slowdown()
    local total = 0
    for _ = 1, 5 do
        local start, x = debugprofilestop(), 0
        for i = 1, 1000 do x = x + i % 7 end
        local ms = debugprofilestop() - start
        total = total + ms
        if ms > 0 and (not best or ms < best) then best = ms end
    end
    return best and total / 5 / best or 1
end
local BUSY = 1.5 -- this many times its best counts as busy

local function Report(name, start, ...)
    local ms = debugprofilestop() - start
    if ScarletUI.slowLimit and ms >= ScarletUI.slowLimit then
        local line, slice = ("slow: %s took %.1f ms"):format(name, ms), ScarletUI.lastSlice
        if slice and slice.start >= start then -- this handler ran it
            line = line .. (". Longest stretch without a pause: %.1f ms, %s. Memory %+.0f KB%s"):format(slice.longest,
                slice.where, slice.memory, slice.memory < 0 and " (Lua cleaned up)" or "")
        end
        local slowdown = Slowdown()
        ScarletUI:Print(line .. (slowdown >= BUSY and (". The PC looks busy: a fixed test loop took %.1fx its usual time"):format(slowdown)
            or ". The PC doesn't look busy"))
    end
    return ...
end

-- fn wrapped so the timer can see it; name is what it prints.
function ScarletUI:Timed(name, fn)
    return function(...)
        if not ScarletUI.slowLimit then return fn(...) end
        return Report(name, debugprofilestop(), fn(...))
    end
end

-- Calls self[method](self), timed.
local function Run(self, method, ...)
    if not ScarletUI.slowLimit then return self[method](self, ...) end
    return Report(method, debugprofilestop(), self[method](self, ...))
end

-- /sui perf [ms]: toggles the timer (default 5 ms), or sets its threshold.
-- Saved, so it also times the load after a /reload.
function ScarletUI:TogglePerf(arg)
    local ms = tonumber(arg)
    if ms and ms > 0 then
        self.slowLimit = ms
    elseif self.slowLimit then
        self.slowLimit = nil
    else
        self.slowLimit = 5
    end
    self.db.global.slowHandlerMs = self.slowLimit
    if self.slowLimit then Slowdown() end -- its usual time, before anything is slow
    self:Print(self.slowLimit and ("Slow handler timer on: prints any Scarlet UI handler over %g ms. /sui perf again turns it off.")
        :format(self.slowLimit) or "Slow handler timer off.")
end

-- Dialog to reload after addon settings are changed
StaticPopupDialogs['SCARLET_UI_RELOAD_DIALOG'] = {
    text = '<Scarlet UI>\n\nThis change applies after a reload.',
    button1 = 'Reload Now',
    button2 = 'Later',
    OnAccept = function()
        ReloadUI()
    end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = false,
    preferredIndex = 3,
}

-- Dialog to confirm restoration of default settings
StaticPopupDialogs['SCARLET_RESTORE_DEFAULTS_DIALOG'] = {
    text = '<Scarlet UI>\n\nAre you sure you want to restore all settings to default settings?',
    button1 = 'Confirm',
    button2 = 'Cancel',
    OnAccept = function()
        ScarletUI:ResetDefaults()
    end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = false,
    preferredIndex = 3,
}

function ScarletUI:OnInitialize()
    -- Startup evidence for settings that appear to reset across reloads.
    local saved = ScarletUIDB
    self.savedVariablesAtInitialize = {
        present = type(saved) == "table",
        suppressPrompts = saved and saved.global and saved.global.editMode and saved.global.editMode.suppressPrompts,
        databaseAlreadyCreated = self.db ~= nil,
    }
    -- Set up the database
    self:PrepareCVarSettings()
    self.db = self.db or AceDB:New("ScarletUIDB", self.defaults, true)
    self.db:SetProfile("Default")
    self.slowLimit = self.db.global.slowHandlerMs
    if self.slowLimit then Slowdown() end

    -- Migrate old CVarModule.CVars to new overrides format
    if self.db.global.CVarModule.CVars then
        if not self.db.global.CVarModule.overrides then
            self.db.global.CVarModule.overrides = {}
        end

        for k, v in pairs(self.db.global.CVarModule.CVars) do
            self.db.global.CVarModule.overrides[k] = v
        end

        self.db.global.CVarModule.CVars = nil
    end

    -- The Auto Shot windup band was first saved as autoShotDeadzone; "dead zone" now
    -- means the range gap between melee and Auto Shot (hunterDeadZone).
    if self.db.global.autoShotDeadzone ~= nil then
        self.db.global.autoShotClip = self.db.global.autoShotDeadzone
        self.db.global.autoShotDeadzone = nil
    end

    -- 1.24 left the raid frames' direction and sort to Edit Mode. "Group, then
    -- role" becomes Sort Groups by Role; "Role" has no equal: Edit Mode's Sort
    -- Players By decides now.
    local raidFrames = self.db.global.raidFrames
    if raidFrames and (raidFrames.growDirection ~= nil or raidFrames.sort ~= nil) then
        if raidFrames.sort == "GROUP_ROLE" then raidFrames.groupRoles = true end
        raidFrames.growDirection, raidFrames.sort = nil, nil
    end
    -- 1.30 replaced Small Raid Corner, Stack Groups From the Bottom and Grow Up
    -- / Left with Anchor Corner, and dropped Keep Blizzard's party and raid
    -- frames with its Move position: ours always replace Blizzard's.
    if raidFrames then
        local corner = raidFrames.smallRaidCorner
        if corner == nil or corner == "POINT" then corner = raidFrames.stackFromBottom and "BOTTOMLEFT" or nil end
        if corner then raidFrames.anchorCorner = corner end
        raidFrames.reverse, raidFrames.stackFromBottom, raidFrames.smallRaidCorner = nil, nil, nil
        raidFrames.keepBlizzard, raidFrames.x, raidFrames.y = nil, nil, nil
    end

    -- 1.13 moved Bigger Icons from the Interface settings page to Action Bars.
    -- What the Interface page's switch turned off goes with it: to the Action
    -- Bars page's list if that page is off too, else back on.
    local masters = self.db.global.settingsMasters
    local interfaceMaster = masters and masters["generalSettings.interface"]
    for id, value in pairs(interfaceMaster or {}) do
        if id:match("[^/]*$") == "tidyIcons" then
            interfaceMaster[id] = nil
            if masters.actionBarTogglesSettings then
                masters.actionBarTogglesSettings.tidyIcons = value
            else
                self.db.global.tidyIconsEnabled = value
            end
        end
    end
    self:MigrateSettingsPages(self.db.global)
    self:MigrateSwingSwitches(self.db.global)

    -- Seed the default mouseover casting override on clients that support it.
    local CVarModule = self.db.global.CVarModule
    if CVarModule.enabled and CVarModule.overrides.enableMouseoverCast == nil
        and not CVarModule.hiddenCVars.enableMouseoverCast
        and GetCVar('enableMouseoverCast') ~= nil then
        CVarModule.overrides.enableMouseoverCast = '1'
    end

    -- Seed the default damage meter override on clients that support it.
    if CVarModule.enabled and CVarModule.overrides.damageMeterEnabled == nil
        and not CVarModule.hiddenCVars.damageMeterEnabled
        and GetCVar('damageMeterEnabled') ~= nil then
        CVarModule.overrides.damageMeterEnabled = '1'
    end

    -- Register the chat commands
    self:RegisterChatCommand("sui", "SlashCommand")

    -- Register the options table
    AceConfig:RegisterOptionsTable("ScarletUI", function() return self:Options() end)
    AceConfigDialog:AddToBlizOptions("ScarletUI")

    -- Initialize state properties
    self.lightWeightMode = false;
    self.retail = false;
    self.editMode = false;
    self.inCombat = false;
end

-- 1.43 regrouped the settings window by what each setting changes and dropped
-- the window's own "Enable <page>" switches, all but Reminders'. Settings are
-- saved under their own keys, never by page, so they carry over as they are;
-- only those switches saved anything by page (db.global.settingsMasters[page],
-- what turning one off had turned off, to turn back on). What a switch turned
-- off stays off, as the player last saw it, and its list goes. Reminders' list
-- and anything else is left alone, so running this again changes nothing.
local DROPPED_PAGE_SWITCHES = { "generalSettings.interface", "actionBarTogglesSettings", "generalSettings.itemLevel",
    "bagModuleSettings", "auctionSettings", "generalSettings.tracking", "gimmicksSettings" }
function ScarletUI:MigrateSettingsPages(global)
    local masters = global.settingsMasters
    if type(masters) ~= "table" then return end
    for _, page in ipairs(DROPPED_PAGE_SWITCHES) do masters[page] = nil end
end

function ScarletUI:OnEnable()
    -- Check if lightWeightMode should be enabled
    local client = self:GetWoWVersion()
    -- Forever uses Mainline frames and bags despite its Classic version number.
    if client == "RETAIL" or client == "FOREVER" then
        self.retail = true;
        self.lightWeightMode = true;
    elseif self:IsAddOnLoaded("ElvUI") then
        self.lightWeightMode = true;
    end

    Run(self, "InitializeEditMode")

    Run(self, "Setup")

    -- Once per account; /sui help and the welcome window say the rest.
    if not self.db.global.loginMessageShown then
        self.db.global.loginMessageShown = true
        self:Print("/sui opens the settings, /sui welcome the welcome window, /sui help every command. This line shows only once.")
    end
end

function ScarletUI:Setup()
    -- Set up debug frame
    Run(self, "SetupDebugFrame")

    -- Setup frames
    Run(self, "SetupActionBarToggles")
    Run(self, "SetupBagSort")
    Run(self, "SetupBankCache")
    Run(self, "SetupTracking")
    Run(self, "SetupChat")
    Run(self, "SetupCVars")
    -- Bag loads on Era, TBC, and Mists; Nameplates also on Forever (threat numbers only).
    if self.SetupBags then
        Run(self, "SetupBags")
        Run(self, "SetupBank")
    end
    Run(self, "SetupItemLevels")
    Run(self, "SetupTidyIcons")
    if self.SetupNameplates then Run(self, "SetupNameplates") end
    if self.SetupRaidFrames then Run(self, "SetupRaidFrames") end -- Forever only, experimental
    if self.SetupBetterLFG then Run(self, "SetupBetterLFG") end -- Forever only
    Run(self, "SetupSpellCostPercent")
    Run(self, "SetupZoneLevels")
    Run(self, "SetupFiveSecondRule")
    Run(self, "SetupQuestXPBar")
    Run(self, "SetupXPPerHour")
    Run(self, "SetupFishing")
    -- The reminder bar shows its icons in setup order: Flask, Weapon, Food, Elixir, Chili, Drink, Other.
    Run(self, "SetupFlaskReminder")
    Run(self, "SetupWeaponReminder")
    Run(self, "SetupXPFood")
    Run(self, "SetupElixirReminder")
    Run(self, "SetupChiliReminder")
    Run(self, "SetupDrinkReminder")
    Run(self, "SetupOtherConsumables")
    Run(self, "SetupCampReminders")
    Run(self, "SetupClassBuffs")
    Run(self, "SetupConjureReminders")
    Run(self, "SetupWarlockStones")
    Run(self, "SetupConsumableMacros")
    Run(self, "SetupSpecGearSets")
    Run(self, "SetupGearSetBank")
    Run(self, "SetupTalentBuild")
    Run(self, "SetupStatDisplay")
    Run(self, "SetupSealSlots")
    Run(self, "SetupCraftProfit")
    Run(self, "SetupTransmogTab")
    Run(self, "SetupGameMenuButtons")
    Run(self, "SetupAddonCPU")
    Run(self, "SetupFrameTweaks")
    Run(self, "SetupDialogKeys")
    Run(self, "SetupMinimapIcon")
    Run(self, "SetupWelcome")
    Run(self, "SetupWhatsNew")
end

-- `owner` is the frame clicked: the minimap button, or a broker bar's own.
function ScarletUI:MinimapClick(button, owner)
    if button == "RightButton" and not IsShiftKeyDown() then
        if self.minimapTooltip then self.minimapTooltip:Hide() end -- it would cover the menu
        self:ToggleMinimapMenu(owner or LibStub("LibDBIcon-1.0"):GetMinimapButton("ScarletUI"))
        return
    end
    self:HideMinimapMenu()
    if button == "RightButton" then
        self:OpenEditMode()
    else
        self:ToggleSettingsFrame()
    end
end

-- Right-click on a bag's portrait (FrameTweaks.lua).
function ScarletUI:ToggleBankFromUI()
    if self.db.global.bankCacheModule.enabled then
        self:ToggleBankViewer()
    else
        self:Print("The character viewer is turned off. Turn on Character Viewer in /sui to use it.")
    end
end

function ScarletUI:SetupMinimapIcon()
    local icon = LibStub("LibDBIcon-1.0")
    -- Setup reruns after a reset, which replaces the saved table.
    if icon:GetMinimapButton("ScarletUI") then
        icon:Refresh("ScarletUI", self.db.global.minimapIcon)
        return
    end
    local launcher = LibStub("LibDataBroker-1.1"):NewDataObject("ScarletUI", {
        type = "launcher",
        icon = "Interface\\Icons\\INV_Misc_Gear_01",
        OnClick = function(owner, button) self:MinimapClick(button, owner) end,
        OnTooltipShow = function(tooltip)
            self.minimapTooltip = tooltip
            if self:IsMinimapMenuShown() then return end -- no lines, so it stays hidden
            tooltip:AddLine("Scarlet UI")
            tooltip:AddLine("|cffffd100Click|r settings, |cffffd100right-click|r menu, |cffffd100Shift-right-click|r Edit Mode", 1, 1, 1, true)
        end,
    })
    icon:Register("ScarletUI", launcher, self.db.global.minimapIcon)
end

function ScarletUI:SetupDebugFrame()
    if SUI_DebugContainer then
        return
    end

    self.debugContainer = CreateFrame("Frame", "SUI_DebugContainer", self.frame)
    self.debugContainer:SetSize(200, 100)
    self.debugContainer:SetPoint("TOP", UIParent, "TOP", 0, -250)

    local title = self.debugContainer:CreateFontString("SUI_FrameTitle", "OVERLAY", "GameFontWhite")
    title:SetPoint("BOTTOM", self.debugContainer, "TOP")
    title:SetFont("Fonts\\FRIZQT__.TTF", 14, "OUTLINE")
    title:SetText("ScarletUI Debug Frame")

    local versionText = self.debugContainer:CreateFontString("SUI_VersionPropertyText", "OVERLAY", "GameFontWhite")
    versionText:SetPoint("TOPLEFT", self.debugContainer, "TOPLEFT")
    versionText:SetFont("Fonts\\FRIZQT__.TTF", 14, "OUTLINE")
    local _, _, _, interfaceVersion = GetBuildInfo()
    versionText:SetText("- version: " .. tostring(interfaceVersion))

    local retailText = self.debugContainer:CreateFontString("SUI_RetailPropertyText", "OVERLAY", "GameFontWhite")
    retailText:SetPoint("TOPLEFT", versionText, "BOTTOMLEFT")
    retailText:SetFont("Fonts\\FRIZQT__.TTF", 14, "OUTLINE")
    retailText:SetText("- retail: " .. tostring(self.retail))

    local editModeText = self.debugContainer:CreateFontString("SUI_EditModePropertyText", "OVERLAY", "GameFontWhite")
    editModeText:SetPoint("TOPLEFT", retailText, "BOTTOMLEFT")
    editModeText:SetFont("Fonts\\FRIZQT__.TTF", 14, "OUTLINE")
    editModeText:SetText("- editMode: " .. tostring(self.editMode))

    local lightWeightText = self.debugContainer:CreateFontString("SUI_LightWeightPropertyText", "OVERLAY", "GameFontWhite")
    lightWeightText:SetPoint("TOPLEFT", editModeText, "BOTTOMLEFT")
    lightWeightText:SetFont("Fonts\\FRIZQT__.TTF", 14, "OUTLINE")
    lightWeightText:SetText("- lightWeightMode: " .. tostring(self.lightWeightMode))

    local combatText = self.debugContainer:CreateFontString("SUI_CombatPropertyText", "OVERLAY", "GameFontWhite")
    combatText:SetPoint("TOPLEFT", lightWeightText, "BOTTOMLEFT")
    combatText:SetFont("Fonts\\FRIZQT__.TTF", 14, "OUTLINE")
    combatText:SetText("- inCombat: false")

    self.debugContainer:Hide()
end

-- /sui help. The third value leaves out a command this client lacks. The ones
-- marked `menu` are reached from the minimap button's menu or the settings, so
-- they show only while that button is hidden. Aliases and the debugging commands
-- (debug, perf, setcheck, threatdebug, raidframes) are in AGENTS.md instead;
-- tests/welcome.lua fails if a command is in neither.
local COMMANDS = {
    { "/sui", "Toggle the settings window." },
    { "/sui welcome", "Show the welcome window.", menu = true },
    { "/sui whatsnew", "Show recent changes.", menu = true },
    { "/sui help", "List these commands.", menu = true },
    { "/sui chars", "Toggle the character viewer." },
    { "/sui xp", "Toggle XP per hour.", menu = true },
    { "/sui move", "Open Blizzard Edit Mode, where Scarlet UI's frames move too.", function(self) return self.editMode end, menu = true },
    { "/sui loot", "Move the loot roll frames.", function() return GroupLootContainer end, menu = true },
    { "/sealslots, /slots", "Seal Slots: test spins one, sound toggles sounds.", function() return SLASH_SCARLETUISEALSLOTS1 end, menu = true },
}

function ScarletUI:PrintHelp()
    local hidden = self.db.global.minimapIcon.hide
    self:Print(hidden and "Available commands:" or "Right-click the minimap button for everything.")
    for _, command in ipairs(COMMANDS) do
        if (hidden or not command.menu) and (not command[3] or command[3](self)) then
            self:Print("- " .. command[1] .. ": " .. command[2])
        end
    end
end

function ScarletUI:SlashCommand(msg)
    if msg == "" then
        self:ToggleSettingsFrame()
    elseif msg == "welcome" then
        self:ShowWelcome()
    elseif msg == "whatsnew" then
        self:ShowWhatsNew()
    elseif msg == "bank" or msg == "chars" then
        self:ToggleBankViewer()
    elseif msg == "xp" then
        self:ToggleXPPerHour()
    elseif msg == "move" then
        self:OpenEditMode()
    elseif msg == "loot" then
        self:ToggleLootRollMover()
    elseif msg == "perf" or msg:match("^perf ") then
        self:TogglePerf(msg:match("^perf%s+(%S+)"))
    elseif msg == "debug" then
        self.debugContainer:SetShown(not self.debugContainer:IsShown())
    elseif msg == "threatdebug" and self.PrintThreatDebug then
        self:PrintThreatDebug()
    elseif msg == "raidframes" and self.PrintRaidFramesReport then
        self:PrintRaidFramesReport()
    elseif msg == "setcheck" then
        self:SetCheck()
    elseif msg == "help" then
        self:PrintHelp()
    else
        self:Print("Invalid chat command, use /sui help for a list of commands.")
    end
end

ScarletUI.frame = CreateFrame("Frame", "SUI_Frame", UIParent)
ScarletUI.eventHandlers = {}

ScarletUI.eventHandlerNames = {} -- handler = "File.lua:line" it was registered from, for /sui perf

function ScarletUI:RegisterEventHandler(event, handler)
    if not self.eventHandlers[event] then
        self.eventHandlers[event] = {}
        self.frame:RegisterEvent(event)
    end
    table.insert(self.eventHandlers[event], handler)
    -- The caller's line: "...\BankCache.lua:666: in ..." or '[string "@...\BankCache.lua"]:666: in ...'.
    local site = debugstack and debugstack(2, 1, 0)
    local file, line = (type(site) == "string" and site or ""):match('([%w_%-]+%.lua)"?%]?:(%d+)')
    self.eventHandlerNames[handler] = file and file .. ":" .. line or "?"
end

ScarletUI.frame:SetScript("OnEvent", function(_, event, ...)
    local handlers = ScarletUI.eventHandlers[event]
    if handlers then
        for _, handler in ipairs(handlers) do
            if ScarletUI.slowLimit then
                Report(event .. " (" .. ScarletUI.eventHandlerNames[handler] .. ")", debugprofilestop(), handler(event, ...))
            else
                handler(event, ...)
            end
        end
    end
end)

-- Core event handlers
ScarletUI:RegisterEventHandler("PLAYER_ENTERING_WORLD", function()
    ScarletUI.pauseEvents = false
end)

ScarletUI:RegisterEventHandler("PLAYER_LEAVING_WORLD", function()
    ScarletUI.pauseEvents = true
end)

local function OnCombatChanged(event)
    ScarletUI.inCombat = event == "PLAYER_REGEN_DISABLED"
    SUI_CombatPropertyText:SetText("- inCombat: " .. tostring(ScarletUI.inCombat))
    AceConfigRegistry:NotifyChange("ScarletUI")
end

ScarletUI:RegisterEventHandler("PLAYER_REGEN_DISABLED", OnCombatChanged)
ScarletUI:RegisterEventHandler("PLAYER_REGEN_ENABLED", OnCombatChanged)

-- Playtime: saves each character's /played total in db.global.playtime so
-- tools/playtime.py can sum every client. Keyed by AceDB's character key:
-- Forever characters share first names, so UnitName alone collides. The request
-- at login prints Blizzard's two /played chat lines. The total is topped up at
-- logout, since the server only reports it on request. The class token goes in
-- db.global.playtimeClasses under the same key, so the totals stay plain numbers.
local playedTotal, playedAt

local function SavePlayed()
    if not playedTotal then return end
    local global = ScarletUI.db.global
    global.playtime = global.playtime or {}
    if global.played then -- first version: "Name-Realm" keys, which collide on Forever
        if not (RegionalUniqueNamesEnabled and RegionalUniqueNamesEnabled()) then
            for key, seconds in pairs(global.played) do
                global.playtime[(key:gsub("-", " - ", 1))] = seconds
            end
        end
        global.played = nil
    end
    global.playtime[ScarletUI.db.keys.char] = playedTotal + time() - playedAt
    global.playtimeClasses = global.playtimeClasses or {}
    global.playtimeClasses[ScarletUI.db.keys.char] = select(2, UnitClass("player"))
end

ScarletUI:RegisterEventHandler("PLAYER_LOGIN", function() RequestTimePlayed() end)
ScarletUI:RegisterEventHandler("TIME_PLAYED_MSG", function(_, total)
    playedTotal, playedAt = total, time()
    SavePlayed()
end)
ScarletUI:RegisterEventHandler("PLAYER_LOGOUT", SavePlayed)

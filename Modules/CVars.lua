local IsAddOnLoaded = C_AddOns.IsAddOnLoaded or IsAddOnLoaded

ScarletUI.reloadCVars = {
    'XpBarText',
}

-- Only CVars that exist on at least one active client. Removed for existing on
-- none: useCompactPartyFrames, nameplateMotion, nameplateGlobalScale,
-- nameplateLargerScale, nameplateSelfScale/Alpha/TopInset, nameplateShowFriends
-- (now nameplateShowFriendlyPlayers), and the unsuffixed floatingCombatText*
-- CVars (now the _v2 ones).
ScarletUI.knownCVars = {
    'advancedCombatLogging',
    'autoLootDefault',
    'bankConfirmTabCleanUp',
    'cameraSmoothStyle',
    'chatClassColorOverride',
    'chatMouseScroll',
    'chatStyle',
    'colorChatNamesByClass',
    'combinedBags',
    'countdownForCooldowns',
    'damageMeterEnabled',
    'deselectOnClick',
    'displayFreeBagSlots',
    'doNotFlashLowHealthWarning',
    'enableCollectionToasts',
    'enableFloatingCombatText',
    'enableLearnedRecipeToasts',
    'enableLootToasts',
    'enableMouseoverCast',
    'floatingCombatTextCombatHealing_v2',
    'floatingCombatTextCombatState_v2',
    'floatingCombatTextDodgeParryMiss_v2',
    'floatingCombatTextEnergyGains_v2',
    'floatingCombatTextFriendlyHealers_v2',
    'floatingCombatTextLowManaHealth_v2',
    'lootUnderMouse',
    'mapFade',
    'nameplateShowAll',
    'nameplateOverlapH',
    'nameplateOverlapV',
    'nameplateMinScale',
    'nameplateMaxScale',
    'nameplateMinAlpha',
    'nameplateMaxAlpha',
    'nameplateOtherAtBase',
    'nameplateShowClassColor',
    'nameplateShowEnemies',
    'nameplateShowFriendlyPlayers',
    'nameplateMaxDistance',
    'nameplateMotionSpeed',
    'nameplateShowEnemyPets',
    'nameplateSelectedScale',
    'nameplateNotSelectedAlpha',
    'nameplateSimplifiedTypes',
    'nameplateSize',
    'nameplateStyle',
    'nameplateThreatDisplay',
    'pvpFramesDisplayClassColor',
    'pvpFramesDisplayPowerBars',
    'questPOI',
    'raidFramesDisplayClassColor',
    'raidFramesDisplayPowerBars',
    'raidFramesDisplayDebuffs',
    'raidFramesDisplayOnlyDispellableDebuffs',
    'raidFramesHealthText',
    'raidOptionDisplayPets',
    'raidOptionDisplayMainTankAndAssist',
    'showDynamicBuffSize',
    'showTargetCastbar',
    'showTargetOfTarget',
    'showToastWindow',
    'showTutorials',
    'Sound_EnableErrorSpeech',
    'speechToText',
    'statusText',
    'statusTextDisplay',
    'textToSpeech',
    'threatShowNumeric',
    'UnitNameFriendlySpecialNPCName',
    'UnitNameHostleNPC',
    'UnitNameInteractiveNPC',
    'UnitNameNPC',
    'UnitNameOwn',
    'UIScale',
    'useUiScale',
    'whisperMode',
    'XpBarText',
}

-- Capture once, before the first override or when a custom CVar is added.
function ScarletUI:SnapshotCVar(name)
    local originals = self.db.char.cvarOriginalValues
    local getInfo = C_CVar and C_CVar.GetCVarInfo or GetCVarInfo
    if getInfo then
        local _, _, _, perCharacter = getInfo(name)
        if perCharacter == false then
            originals = self.db.global.CVarModule.originalValues
        end
    end
    local value = GetCVar(name)
    if value ~= nil and originals[name] == nil then
        originals[name] = tostring(value)
    end
end

local function WriteCVar(self, name, value)
    local current = GetCVar(name)
    if current == nil then return false end
    if tostring(current) == tostring(value) then return true end

    local ok, result = pcall(SetCVar, name, value)
    if not ok or result == false then
        self:Print("Could not set CVar: " .. name)
        return false
    end
    if self:ArrayHasValue(self.reloadCVars, name) then
        if self.db.global.CVarModule.onboarding == "review" then
            self.cvarReloadRequired = true
        else
            self:ShowReloadDialog()
        end
    end
    return true
end

-- Overrides are synced, not enforced. `applied` is what this session wrote to
-- each CVar and `source` the override it came from. A CVar that no longer
-- matches was changed by the player or another addon, and that value becomes
-- the shared override. Both stay empty until this character has received the
-- overrides, so the values it had before are never taken for a change.
local applied, source = {}, {}

function ScarletUI:AdoptCVarChanges()
    local module = self.db.global.CVarModule
    if not module.enabled then return end
    local adopted = false
    for name, written in pairs(applied) do
        local current = GetCVar(name)
        -- An override edited in settings since then is about to be applied; it wins.
        if current ~= nil and tostring(current) ~= written and module.overrides[name] == source[name]
            and not module.hiddenCVars[name] then
            current = tostring(current)
            applied[name], source[name], module.overrides[name] = current, current, current
            adopted = true
        end
    end
    if adopted then LibStub("AceConfigRegistry-3.0"):NotifyChange("ScarletUI") end
end

function ScarletUI:RestoreCVars()
    if self:InCombat() then return end
    local module = self.db.global.CVarModule
    for _, originals in ipairs({ module.originalValues, self.db.char.cvarOriginalValues }) do
        for name, value in pairs(originals) do
            if not module.enabled or not module.overrides[name] or module.hiddenCVars[name] then
                applied[name], source[name] = nil, nil
                if WriteCVar(self, name, value) then
                    originals[name] = nil
                end
            end
        end
    end
end

function ScarletUI:SetupCVars()
    if not self.cvarEventsRegistered then
        self.cvarEventsRegistered = true
        self:RegisterEventHandler("PLAYER_REGEN_ENABLED", function()
            if ScarletUI.db.global.CVarModule.onboarding ~= "done" then
                ScarletUI:SetupCVars()
            end
        end)
        -- CVAR_UPDATE shows a change right away; logout catches clients or
        -- console commands that do not fire it.
        self:RegisterEventHandler("CVAR_UPDATE", function() ScarletUI:AdoptCVarChanges() end)
        self.db.RegisterCallback("ScarletUI-CVars", "OnDatabaseShutdown", function()
            ScarletUI:AdoptCVarChanges()
        end)
    end
    if self:InCombat() then return end
    local module = self.db.global.CVarModule
    -- Before anything is written, so a re-apply cannot undo an outside change.
    self:AdoptCVarChanges()
    -- Also restores this character after the module was disabled on another one.
    self:RestoreCVars()
    if not module.enabled then
        self:ShowCVarSetupDialog()
        return
    end

    -- Import existing non-default values, but respect explicitly cleared overrides.
    for _, name in ipairs(self.knownCVars) do
        local current = GetCVar(name)
        if module.overrides[name] == nil and not module.hiddenCVars[name] and current ~= nil then
            if tostring(current) ~= tostring(GetCVarDefault(name)) then
                module.overrides[name] = tostring(current)
            end
        end
    end

    for name, value in pairs(module.overrides) do
        if value ~= false and not module.hiddenCVars[name] and GetCVar(name) ~= nil then
            self:SnapshotCVar(name)
            source[name] = value
            if name == 'countdownForCooldowns' and IsAddOnLoaded('OmniCC') then
                value = '0'
            end
            -- Set before writing: CVAR_UPDATE fires during the write.
            applied[name] = tostring(value)
            if not WriteCVar(self, name, value) then applied[name] = nil end
        end
    end
    self:ShowCVarSetupDialog()
end

function ScarletUI:ClearCVarOverride(name)
    if self:InCombat() then return end
    -- false survives AceDB default merging and prevents automatic re-import.
    self.db.global.CVarModule.overrides[name] = false
    self:RestoreCVars()
end

function ScarletUI:SetCVarDefault(name)
    if self:InCombat() or not self.db.global.CVarModule.enabled then return end
    local value = GetCVarDefault(name)
    if value == nil or GetCVar(name) == nil then return end
    self:SnapshotCVar(name)
    self.db.global.CVarModule.overrides[name] = tostring(value)
    self:SetupCVars()
end

StaticPopupDialogs.SCARLET_CVAR_ENABLE = {
    text = "<Scarlet UI>\n\nEnable ScarletUI's CVar settings?\n\nCVars are WoW settings for features such as raid frames, mouseover casting, and the damage meter. ScarletUI will apply its presets and keep your overrides synced across characters. Your current values are backed up so you can revert.\n\nYou can also enable this later in /sui.",
    button1 = "Enable",
    button2 = "Leave Disabled",
    OnAccept = function() ScarletUI:BeginCVarTrial() end,
    OnCancel = function(_, _, reason)
        if reason == "clicked" then ScarletUI:FinishCVarSetup(false) end
    end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = false,
    preferredIndex = 3,
}

StaticPopupDialogs.SCARLET_CVAR_REVIEW = {
    text = "<Scarlet UI>\n\nCVar settings are now enabled.\n\nTo restore your original settings, open /sui, go to CVars, and turn off Enable CVar Overrides.",
    button1 = "Got It",
    OnAccept = function() ScarletUI:AcknowledgeCVarSetup() end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = false,
    preferredIndex = 3,
}

function ScarletUI:ShowCVarSetupDialog()
    local state = self.db.global.CVarModule.onboarding
    -- A fresh install is asked in the welcome window instead.
    if (state ~= "offer" and state ~= "review") or self.cvarDialogScheduled or self:InCombat()
        or self.db.global.welcome == "pending" then return end
    self.cvarDialogScheduled = true
    -- Wait until applying CVars and closing the previous dialog have finished.
    C_Timer.After(0, function()
        self.cvarDialogScheduled = nil
        if self:InCombat() then return end
        local current = self.db.global.CVarModule.onboarding
        local dialog = current == "offer" and "SCARLET_CVAR_ENABLE" or current == "review" and "SCARLET_CVAR_REVIEW"
        if dialog and not StaticPopup_Visible(dialog) then StaticPopup_Show(dialog) end
    end)
end

function ScarletUI:RequestCVarModuleEnable()
    if self:InCombat() or self.db.global.CVarModule.enabled then return end
    self.db.global.CVarModule.onboarding = "offer"
    self:ShowCVarSetupDialog()
end

function ScarletUI:BeginCVarTrial()
    if self:InCombat() then return end
    local module = self.db.global.CVarModule
    if module.onboarding ~= "offer" then return end
    module.enabled, module.onboarding = true, "review"
    self:SetupCVars()
    LibStub("AceConfigRegistry-3.0"):NotifyChange("ScarletUI")
end

function ScarletUI:AcknowledgeCVarSetup()
    self.db.global.CVarModule.onboarding = "done"
    if self.cvarReloadRequired then
        self.cvarReloadRequired = nil
        self:ShowReloadDialog()
    end
end

function ScarletUI:FinishCVarSetup(keep)
    if self:InCombat() then return end
    local module = self.db.global.CVarModule
    module.enabled, module.onboarding = keep, "done"
    local reload = self.cvarReloadRequired
    self.cvarReloadRequired = nil
    StaticPopup_Hide("SCARLET_CVAR_ENABLE")
    StaticPopup_Hide("SCARLET_CVAR_REVIEW")
    self:SetupCVars()
    if keep and reload then self:ShowReloadDialog() end
    LibStub("AceConfigRegistry-3.0"):NotifyChange("ScarletUI")
end

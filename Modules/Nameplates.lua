-- Listed in the Vanilla, TBC, Mists, and Forever manifests; Retail never loads it.
-- Forever only gets the threat numbers and threat colors: Blizzard keeps its own nameplate
-- auras and text there, and its own colors outside threat.
ScarletUI.defaults.global.nameplatesModule = {
    enabled = true,
    classColored = true,
    threatColored = true,
    specialUnitsColored = true,
    dropdownMenuButton = true,
    buffTracker = {
        track = true,
        iconSize = 30,
        spacing = 2,
        verticalOffset = 20,
    },
    debuffTracker = {
        track = true,
        iconSize = 30,
        spacing = 2,
        verticalOffset = 20,
    },
    targetIndicator = {
        show = true,
        indicatorSize = 30,
        indicatorDistance = -5,
        indicatorHeight = -7
    },
    healthBarText = {
        show = true,
        fontSize = 10
    },
    threatAmountText = {
        show = true,
        fontSize = 18,
        anchor = 1, -- LEFT
    },
    castBarText = {
        show = true,
        fontSize = 10
    },
    nonTankThreatColors = {
        noThreat = { 0.0824, 1, 0, 1 },
        lowThreat = { 1, 0.9176, 0, 1 },
        threat = { 1, 0.0353, 0, 1 },
        pet = { 0, 0.95, 1, 1 },
        tank = { 0, 0.7020, 1, 1 }
    },
    tankThreatColors = {
        noThreat = { 1, 0.0353, 0, 1 },
        lowThreat = { 1, 0.9176, 0, 1 },
        threat = { 0.0824, 1, 0, 1 },
        pet = { 0, 0.95, 1, 1 },
        tank = { 0, 0.7020, 1, 1 }
    },
    tankNames = "",
    specialUnitColor = { 1, 0, 1, 1 },
    specialUnitNames = ""
}
ScarletUI.originalUIDefaults.global.nameplatesModule = {
    enabled = true,
    classColored = true,
    threatColored = true,
    specialUnitsColored = true,
    buffTracker = {
        track = true,
        iconSize = 30,
        spacing = 2,
        verticalOffset = 20,
    },
    debuffTracker = {
        track = true,
        iconSize = 30,
        spacing = 2,
        verticalOffset = 20,
    },
    targetIndicator = {
        show = true,
        indicatorSize = 30,
        indicatorDistance = -5,
        indicatorHeight = -7
    },
    healthBarText = {
        show = true,
        fontSize = 10
    },
    castBarText = {
        show = true,
        fontSize = 10
    },
    nonTankThreatColors = {
        noThreat = { 0.0824, 1, 0, 1 },
        lowThreat = { 1, 0.9176, 0, 1 },
        threat = { 1, 0.0353, 0, 1 },
        pet = { 0, 0.95, 1, 1 },
        tank = { 0, 0.7020, 1, 1 }
    },
    tankThreatColors = {
        noThreat = { 1, 0.0353, 0, 1 },
        lowThreat = { 1, 0.9176, 0, 1 },
        threat = { 0.0824, 1, 0, 1 },
        pet = { 0, 0.95, 1, 1 },
        tank = { 0, 0.7020, 1, 1 }
    },
    tankNames = "",
    specialUnitColor = { 1, 0, 1, 1 },
    specialUnitNames = ""
}
ScarletUI.defaults.char.priorityDebuffs = ""
ScarletUI.originalUIDefaults.char.priorityDebuffs = ""

local AceConfigRegistry = LibStub("AceConfigRegistry-3.0")
local IsSecret = issecretvalue or function() return false end
local lastNameplate

local function ThreatOnly()
    return ScarletUI:GetWoWVersion() == "FOREVER"
end

-- Forever hands each nameplate a pooled UnitFrame, so follow the current health bar.
local function AnchorThreatText(nameplate)
    local healthBar = nameplate.UnitFrame and nameplate.UnitFrame.healthBar
    local text = nameplate.threatAmountText
    if text and healthBar and text.anchoredTo ~= healthBar then
        text:ClearAllPoints()
        text:SetPoint("RIGHT", healthBar, "LEFT", -30, 0)
        text.anchoredTo = healthBar
    end
end

-- Created on first use, so it doesn't matter whether Blizzard has given the plate its UnitFrame
-- by the time NAME_PLATE_UNIT_ADDED reaches us.
local function EnsureThreatText(nameplate)
    if not nameplate.threatAmountText then
        local text = nameplate:CreateFontString(nil, "OVERLAY", "GameFontWhite")
        text:SetFont("Fonts\\FRIZQT__.TTF", ScarletUI.db.global.nameplatesModule.threatAmountText.fontSize, "OUTLINE")
        nameplate.threatAmountText = text
    end
    AnchorThreatText(nameplate)
    return nameplate.threatAmountText
end

-- GetNamePlateForUnit errors on tokens like "targettarget", so only pass real nameplate tokens.
local function IsNameplateToken(unitId)
    return type(unitId) == "string" and unitId:match("^nameplate%d+$") ~= nil
end

-- Threat throttle: batch UNIT_THREAT_LIST_UPDATE into 0.1s intervals
local dirtyThreatUnits = {}
local refreshAllThreat = false
local threatEventCount, secretThreatEventCount = 0, 0  -- For /sui threatdebug.
local threatThrottleFrame = CreateFrame("Frame")
local threatThrottleTicker = 0
local threatRefreshTicker = 0
local THREAT_REFRESH_INTERVAL = 0.5

local function UpdateAllNameplates()
    for i = 1, 40 do
        local unitId = "nameplate" .. i
        if UnitExists(unitId) then
            ScarletUI:UpdateNameplate(unitId)
        end
    end
end

threatThrottleFrame:SetScript("OnUpdate", function(_, dt)
    threatThrottleTicker = threatThrottleTicker + dt
    if threatThrottleTicker < 0.1 then return end
    threatRefreshTicker = threatRefreshTicker + threatThrottleTicker
    threatThrottleTicker = 0

    -- Forever may send secret unit tokens or skip threat events, so its numbers are also refreshed on a timer.
    if ThreatOnly() and threatRefreshTicker >= THREAT_REFRESH_INTERVAL then
        refreshAllThreat = true
    end
    if refreshAllThreat then
        refreshAllThreat, threatRefreshTicker = false, 0
        wipe(dirtyThreatUnits)
        UpdateAllNameplates()
        return
    end

    local hasDirty = false
    for unitId in pairs(dirtyThreatUnits) do
        hasDirty = true
        ScarletUI:UpdateNameplate(unitId)
    end
    if hasDirty then
        wipe(dirtyThreatUnits)
    end
end)

-- A group member's pet token, in Blizzard's own form: pet, partypetN, raidpetN (never playerpet).
local petTokens = setmetatable({ player = "pet" }, { __index = function(t, member)
    t[member] = member:gsub("^(%a+)(%d+)$", "%1pet%2")
    return t[member]
end })

local function trim(s)
    return s:match("^%s*(.-)%s*$")
end

local function split(input)
    input = input or ""
    local ret = {}

    for element in input:gmatch("[^,]+") do
        element = trim(element)
        if element ~= "" then
            ret[element] = true
        end
    end

    return ret
end

-- Cache for group information to prevent excessive API calls
local groupInfoCache = { max = 1, prefix = "party", lastUpdate = 0 }
local GROUP_INFO_CACHE_DURATION = 1 -- Cache for 1 second

local function UpdateGroupInfoCache()
    local currentTime = GetTime()
    if currentTime - groupInfoCache.lastUpdate > GROUP_INFO_CACHE_DURATION then
        local inRaid = IsInRaid()
        local inGroup = IsInGroup()

        groupInfoCache.max = inRaid and GetNumGroupMembers() or inGroup and GetNumGroupMembers() or 1
        groupInfoCache.prefix = inRaid and "raid" or "party"
        groupInfoCache.lastUpdate = currentTime
    end
end

local function IterateGroupMembers()
    UpdateGroupInfoCache()
    local i = 0
    local max = groupInfoCache.max
    local prefix = groupInfoCache.prefix

    -- Raid units include the player; party units do not.
    if prefix == "raid" then
        return function()
            i = i + 1
            if i <= max then
                return prefix .. i
            end
        end
    end

    return function()
        i = i + 1
        if i == 1 then
            return "player"
        elseif i < max + 1 then
            return prefix .. (i - 1)
        end
    end
end

local function ThreatFunc(unit)
    local firstUnit, secondUnit
    local firstThreat, secondThreat = -1, -1  -- Initialize with values less than zero
    local threat, pet, anySecret

    for member in IterateGroupMembers() do
        threat = select(5, UnitDetailedThreatSituation(member, unit))

        -- Restricted threat is secret on Forever and can't be compared.
        if IsSecret(threat) then
            anySecret = true
        elseif threat then
            if threat > firstThreat then
                secondUnit = firstUnit
                secondThreat = firstThreat
                firstUnit = member
                firstThreat = threat
            elseif threat > secondThreat then
                secondUnit = member
                secondThreat = threat
            end
        end

        pet = petTokens[member]
        if UnitExists(pet) then
            threat = select(5, UnitDetailedThreatSituation(pet, unit))

            if IsSecret(threat) then
                anySecret = true
            elseif threat then
                if threat > firstThreat then
                    secondUnit = firstUnit
                    secondThreat = firstThreat
                    firstUnit = pet
                    firstThreat = threat
                elseif threat > secondThreat then
                    secondUnit = pet
                    secondThreat = threat
                end
            end
        end
    end

    return firstUnit, firstThreat, secondUnit, secondThreat, anySecret
end

-- Cache for party assignments to prevent excessive API calls
local partyAssignmentCache = {}
local lastPartyAssignmentCheck = 0
local PARTY_ASSIGNMENT_CACHE_DURATION = 1 -- Cache for 1 second

-- The player's own set group role overrides spec both ways: TANK is a tank, DAMAGER or HEALER isn't.
-- nil when no role is set (NONE, nil or secret), so the caller falls back to its own checks.
local function PlayerRoleIsTank()
    local role = UnitGroupRolesAssigned and UnitGroupRolesAssigned("player")
    if IsSecret(role) then return nil end
    if role == "TANK" then return true end
    if role == "DAMAGER" or role == "HEALER" then return false end
end

local function IsTank(playerName)
    local currentTime = GetTime()

    -- Only check each player's party assignments once per second to prevent spam
    if currentTime - lastPartyAssignmentCheck > PARTY_ASSIGNMENT_CACHE_DURATION then
        partyAssignmentCache = {}
        lastPartyAssignmentCheck = currentTime
    end

    if partyAssignmentCache[playerName] == nil then
        -- Only make the API calls if we're actually in a group
        if IsInGroup() then
            local mainTank = GetPartyAssignment("MAINTANK", playerName)
            local mainAssist = GetPartyAssignment("MAINASSIST", playerName)
            partyAssignmentCache[playerName] = (mainTank or mainAssist) and true or false
        else
            partyAssignmentCache[playerName] = false
        end
    end

    -- Check cached party assignment first
    if partyAssignmentCache[playerName] then
        return true
    end

    if UnitGroupRolesAssigned then
        local role = UnitGroupRolesAssigned(playerName)
        if role == "TANK" then
            return true
        end
    end

    -- If not in WotLK Classic or no roles assigned, check if the player's name is in the otherTanks list
    return ScarletUI.tanks[playerName]
end

local function HideTargetArrows()
    if lastNameplate and lastNameplate.leftArrow and lastNameplate.rightArrow then
        lastNameplate.leftArrow:Hide()
        lastNameplate.rightArrow:Hide()
    end
end

-- A tank's lead is 0 when nobody is in second place (solo, or before the group engages). Blizzard
-- hides a 0 lead, but add-ons can't compare a secret 0, so check whether any other group member or
-- pet is on the unit's threat list. A secret threat situation might mean they are, so it counts.
-- Units outside the group can't be found this way and are treated as absent.
local function OthersOnThreatList(unitId)
    local status, pet
    for member in IterateGroupMembers() do
        if not UnitIsUnit(member, "player") then
            status = UnitThreatSituation(member, unitId)
            if IsSecret(status) or status ~= nil then return true end
        end
        pet = petTokens[member]
        if UnitExists(pet) then
            status = UnitThreatSituation(pet, unitId)
            if IsSecret(status) or status ~= nil then return true end
        end
    end
    return false
end

-- Fallback for restricted threat, matching Blizzard's numeric target threat: a tank sees how far
-- ahead of second place they are, anyone else sees their threat as a percent of the tank's.
-- Secret values may only be passed to the font string, never compared or added.
local function ShowThreatPercent(nameplate, unitId, isTanking, rawPercent)
    local module = ScarletUI.db.global.nameplatesModule
    local healthBar = nameplate.UnitFrame and nameplate.UnitFrame.healthBar
    if not module.threatAmountText.show or not healthBar then
        if nameplate.threatAmountText then nameplate.threatAmountText:Hide() end
        return
    end
    local text = EnsureThreatText(nameplate)

    local tanking = isTanking
    if IsSecret(tanking) then
        tanking = nil
        local status = UnitThreatSituation and UnitThreatSituation("player", unitId)
        if not IsSecret(status) then
            if status == nil then
                text:Hide()  -- Not on this unit's threat list.
                return
            end
            tanking = status >= 2
        end
    end

    local value = rawPercent
    if tanking and UnitThreatPercentageOfLead then
        if not OthersOnThreatList(unitId) then
            text:Hide()  -- No second place, so no lead to show.
            return
        end
        value = UnitThreatPercentageOfLead("player", unitId)
    end
    if not IsSecret(value) and (not value or value <= 0) then
        text:Hide()
        return
    end

    text:SetTextColor(healthBar:GetStatusBarColor())
    text:SetFormattedText("%.0f%%", value)
    text:Show()
end

-- Forever's CompactUnitFrame_UpdateHealthColor colors an enemy plate by threat when the
-- nameplateThreatDisplay CVar has its HealthBarColor bit (frame.displayThreatHealthBarColor).
-- It reads UnitThreatSituation for DPS and healers and UnitThreatLeadSituation for tanks, and
-- takes the color from a local table holding the global NO/GAINING/HIGH_THREAT_COLOR objects.
-- Writing those objects would taint Blizzard's color code, which then can't compare the secret
-- threat state, so a secure post-hook paints over the bar instead. Never call Blizzard's
-- function from here for the same reason: run tainted, it errors on secret threat.
--
-- Blizzard's threat state (0-3) to the old module's color keys. Blizzard shows 1 and 2 alike.
local FOREVER_THREAT_KEYS = {
    -- UnitThreatSituation: 0 on the list, 1 above the tank, 2 tanking insecurely, 3 tanking.
    nonTankThreatColors = { [0] = "noThreat", "lowThreat", "lowThreat", "threat" },
    -- UnitThreatLeadSituation: 0 a safe lead, 1-2 the lead is shrinking, 3 someone else has aggro.
    tankThreatColors = { [0] = "threat", "lowThreat", "lowThreat", "noThreat" },
}

-- Whether a unit has aggro on the mob (threat situation 2 or 3). A secret situation counts as no.
-- The game decides secrecy per unit and mob, so each unit is checked on its own.
local function HasAggro(unit, mob)
    local situation = UnitThreatSituation(unit, mob)
    return not IsSecret(situation) and situation ~= nil and situation >= 2
end

-- Whether a group member counts as a tank: tank role, Main Tank or Main Assist, or Tank Names.
-- Any of these can be secret on Forever, and a secret answer counts as no.
local function IsGroupTank(unit)
    local role = UnitGroupRolesAssigned and UnitGroupRolesAssigned(unit)
    if not IsSecret(role) and role == "TANK" then return true end
    for _, assignment in ipairs({ "MAINTANK", "MAINASSIST" }) do
        local assigned = GetPartyAssignment and GetPartyAssignment(assignment, unit)
        if not IsSecret(assigned) and assigned then return true end
    end
    local name = UnitName(unit)
    return not IsSecret(name) and name ~= nil and ScarletUI.tanks[name] == true
end

-- "pet" if a group pet has aggro on the mob, "tank" if another tank does, else nil. Each unit's own
-- threat situation says this without comparing anyone's threat. The caller has already checked the
-- player hasn't got aggro, so the player's own raidN entry never matches.
local function OtherAggroKey(mob)
    for member in IterateGroupMembers() do
        if HasAggro(petTokens[member], mob) then return "pet" end
        if member ~= "player" and HasAggro(member, mob) then
            return IsGroupTank(member) and "tank" or nil
        end
    end
end

-- The color for a Forever nameplate UnitFrame, or nil to keep Blizzard's. Mirrors Blizzard's
-- GetAggroHighlightThreatSituation, but also colors state 0, as the old module did, and a group
-- pet or another tank holding aggro.
local function ForeverThreatColor(frame)
    local module = ScarletUI.db.global.nameplatesModule
    if not (module.enabled and module.threatColored and frame and frame.displayThreatHealthBarColor) then
        return
    end

    -- The set role decides; without one, spec or Main Tank / Main Assist / Tank Names. Secret counts as no.
    local isTank = PlayerRoleIsTank()
    if isTank == nil then
        local specTank = PlayerUtil and PlayerUtil.IsPlayerEffectivelyTank and PlayerUtil.IsPlayerEffectivelyTank()
        isTank = (not IsSecret(specTank) and specTank) or IsGroupTank("player")
    end
    local group = isTank and "tankThreatColors" or "nonTankThreatColors"
    local status = frame.explicitThreatSituation  -- Blizzard's nameplate preview in the options.
    if status == nil then
        local unit = frame.displayedUnit
        local inParty = UnitInParty("player")
        if not (frame.optionTable and frame.optionTable.usePlayerForAggroHighlightThreat)
            or IsSecret(unit) or IsSecret(inParty) or not IsNameplateToken(unit) then
            return
        end
        local situation = UnitThreatSituation("player", unit)
        -- The player's own aggro comes first; a secret situation might be aggro, so skip the others.
        if not IsSecret(situation) and (situation == nil or situation < 2) then
            local key = OtherAggroKey(unit)
            if key then return module[group][key] end
        end
        -- Solo, Blizzard shows no threat colors, so only a pet with aggro is painted. Blizzard
        -- repaints its own color on the next threat update, once the pet loses aggro.
        if inParty == false then return end
        if isTank then
            status = UnitThreatLeadSituation("player", unit)
            -- A lead of 0 also means no threat at all, so only call it a safe lead while tanking.
            if not IsSecret(status) and status == 0 and (IsSecret(situation) or situation ~= 3) then
                return
            end
        else
            status = situation
        end
    end
    -- Restricted threat state is secret and can't be looked up, so Blizzard's color stays.
    if IsSecret(status) or status == nil then return end

    local key = FOREVER_THREAT_KEYS[group][status]
    return key and module[group][key]
end

local function ApplyForeverThreatColor(frame)
    local color = ForeverThreatColor(frame)
    if color and frame.healthBar then
        frame.healthBar:SetStatusBarColor(unpack(color))
        -- Blizzard tints the target highlight to match the bar on these plates.
        if frame.selectionHighlight and frame.optionTable and frame.optionTable.colorHealthWithExtendedColors then
            frame.selectionHighlight:SetVertexColor(color[1], color[2], color[3])
        end
    end
end

-- After a settings change; Blizzard's own colors come back at its next health color update.
function ScarletUI:RefreshForeverThreatColors()
    for _, nameplate in ipairs(C_NamePlate.GetNamePlates()) do
        ApplyForeverThreatColor(nameplate.UnitFrame)
    end
end

local function SetupNameplate(nameplate)
    local module = ScarletUI.db.global.nameplatesModule

    local healthBar = nameplate.UnitFrame and nameplate.UnitFrame.healthBar
    if module.threatAmountText.show and healthBar then
        EnsureThreatText(nameplate)
        nameplate.threatAmountText:SetFont("Fonts\\FRIZQT__.TTF", module.threatAmountText.fontSize, "OUTLINE")
    elseif nameplate.threatAmountText then
        nameplate.threatAmountText:Hide()
    end

    if ThreatOnly() then
        return
    end

    if module.healthBarText.show then
        if healthBar then
            if not healthBar.healthBarText then
                healthBar.healthBarText = healthBar:CreateFontString(nil, "OVERLAY", "GameFontWhite")
                healthBar.healthBarText:SetPoint("CENTER")
                healthBar.healthBarText:SetFont("Fonts\\FRIZQT__.TTF", module.healthBarText.fontSize, "OUTLINE")
            else
                healthBar.healthBarText:SetFont("Fonts\\FRIZQT__.TTF", module.healthBarText.fontSize, "OUTLINE")
            end
            ScarletUI:UpdateHealthText(healthBar)

            -- Hook into the OnValueChanged script to update the text during casting
            if not healthBar.healthBarTextHooked then
                healthBar:HookScript("OnValueChanged", function(self)
                    ScarletUI:UpdateHealthText(self)
                end)
                healthBar.healthBarTextHooked = true
            end
        end
    elseif healthBar and healthBar.healthBarText then
        healthBar.healthBarText:Hide()
    end

    local castBar = nameplate.UnitFrame and (nameplate.UnitFrame.CastBar or nameplate.UnitFrame.castBar)
    if module.castBarText.show then
        if castBar then
            -- Create a font string if it doesn't exist
            if not castBar.castBarText then
                castBar.castBarText = castBar:CreateFontString(nil, "OVERLAY", "GameFontWhite")
                castBar.castBarText:SetPoint("CENTER")
                castBar.castBarText:SetFont("Fonts\\FRIZQT__.TTF", module.castBarText.fontSize, "OUTLINE")
            else
                castBar.castBarText:SetFont("Fonts\\FRIZQT__.TTF", module.castBarText.fontSize, "OUTLINE")
            end
            ScarletUI:UpdateCastText(castBar)

            -- Hook into the OnValueChanged script to update the text during casting
            if not castBar.castBarTextHooked then
                castBar:HookScript("OnValueChanged", function(self)
                    ScarletUI:UpdateCastText(self)
                end)
                castBar.castBarTextHooked = true
            end
        end
    elseif castBar and castBar.castBarText then
        castBar.castBarText:Hide()
    end

    -- Clear expired debuff icons
    if nameplate.myDebuffIcons then
        local currentTime = GetTime()
        for debuffName, debuffData in pairs(nameplate.myDebuffIcons) do
            if debuffData.expireTime < currentTime then
                debuffData.icon:Hide()
                nameplate.myDebuffIcons[debuffName] = nil
            end
        end
    end
end

function ScarletUI:UpdateCastText(castBar)
    if castBar then
        local textRegion = castBar.Text or castBar.text
        local abilityName = textRegion and textRegion:GetText()
        if castBar.castBarText then
            castBar.castBarText:SetText(abilityName)
            castBar.castBarText:Show()
        end
    end
end

function ScarletUI:UpdateHealthText(healthBar)
    if not healthBar then return end

    local unitFrame = healthBar:GetParent()
    local nameplate = unitFrame and unitFrame:GetParent()
    local unitID = (unitFrame and unitFrame.unit)
        or (nameplate and (nameplate.namePlateUnitToken or nameplate.unit or nameplate.displayedUnit))

    local maxHealth = unitID and UnitHealthMax(unitID) or 0
    if maxHealth <= 0 then
        if healthBar.healthBarText then healthBar.healthBarText:Hide() end
        return
    end

    local healthPercent = (UnitHealth(unitID) / maxHealth) * 100;
    if healthBar.healthBarText then
        healthBar.healthBarText:SetText(string.format("%.0f%%", healthPercent))
        healthBar.healthBarText:Show()
    end
end

function ScarletUI:ReapplyTextSettingsToNameplates()
    local activeNameplates = C_NamePlate.GetNamePlates()

    for _, nameplate in ipairs(activeNameplates) do
        SetupNameplate(nameplate)
    end
end

function ScarletUI:UpdateNameplate(unitId)
    local nameplatesModule = self.db.global.nameplatesModule
    if not IsNameplateToken(unitId) or not UnitExists(unitId) then
        return
    end

    local nameplate = C_NamePlate.GetNamePlateForUnit(unitId)
    if not nameplate then
        return
    end
    local threatOnly = ThreatOnly()
    if not threatOnly then
        local unitName, _ = UnitName(unitId)

        if nameplatesModule.specialUnitsColored and self.specialUnits[unitName] and nameplate.UnitFrame then
            nameplate.UnitFrame.healthBar:SetStatusBarColor(unpack(nameplatesModule.specialUnitColor))
            return
        end

        if not nameplatesModule.threatColored then
            return
        end
    else
        -- Blizzard doesn't recolor on every threat change (a tank's shrinking lead, for one).
        ApplyForeverThreatColor(nameplate.UnitFrame)
    end

    local isTanking, threatStatus, _, rawPercent, threatValue = UnitDetailedThreatSituation("player", unitId)
    local firstUnit, firstThreat, secondThreat, anySecret
    if not IsSecret(threatValue) and not IsSecret(isTanking) then
        firstUnit, firstThreat, _, secondThreat, anySecret = ThreatFunc(unitId)
    end
    -- Restricted (secret) threat can't be subtracted, so show the game's own percentage instead.
    if anySecret or IsSecret(threatValue) or IsSecret(isTanking) then
        ShowThreatPercent(nameplate, unitId, isTanking, rawPercent)
        return true
    end

    local displayValue

    local threatColorGroup = nameplatesModule.nonTankThreatColors
    local playerTank = PlayerRoleIsTank()
    if playerTank == nil then playerTank = IsTank(UnitName("Player")) end
    if not threatOnly and playerTank then
        threatColorGroup = nameplatesModule.tankThreatColors
    end

    -- A pet has aggro by its own threat situation; the highest raw threat isn't always the one tanking.
    if not threatOnly and (threatStatus == nil or threatStatus < 2) and OtherAggroKey(unitId) == "pet" then
        threatStatus = 4
    elseif not threatOnly and firstUnit and IsTank(UnitName(firstUnit)) and not UnitIsUnit(firstUnit, "Player") then
        threatStatus = 5
    end

    if nameplate.UnitFrame and not threatOnly then
        if UnitIsPlayer(unitId) and nameplatesModule.classColored then
            local _, class = UnitClass(unitId)
            local color = RAID_CLASS_COLORS[class]
            nameplate.UnitFrame.healthBar:SetStatusBarColor(color.r, color.g, color.b)
        elseif UnitIsTapDenied(unitId) then
            nameplate.UnitFrame.healthBar:SetStatusBarColor(0.5, 0.5, 0.5, 1)
        elseif threatStatus == nil then
            local red, green, blue, alpha = UnitSelectionColor(unitId, true)
            nameplate.UnitFrame.healthBar:SetStatusBarColor(red, green, blue, alpha)
        elseif threatStatus == 0 or threatStatus == 1 then
            nameplate.UnitFrame.healthBar:SetStatusBarColor(unpack(threatColorGroup.noThreat))
        elseif threatStatus == 2 then
            nameplate.UnitFrame.healthBar:SetStatusBarColor(unpack(threatColorGroup.lowThreat))
        elseif threatStatus == 3 then
            nameplate.UnitFrame.healthBar:SetStatusBarColor(unpack(threatColorGroup.threat))
        elseif threatStatus == 4 then
            nameplate.UnitFrame.healthBar:SetStatusBarColor(unpack(threatColorGroup.pet))
        elseif threatStatus == 5 then
            nameplate.UnitFrame.healthBar:SetStatusBarColor(unpack(threatColorGroup.tank))
        end
    end

    if not threatValue then
        if nameplate.threatAmountText then
            nameplate.threatAmountText:Hide()
        end

        return
    end

    if isTanking then
        displayValue = threatValue - secondThreat
    else
        displayValue = threatValue - firstThreat

        if not threatOnly and firstUnit and not UnitIsUnit(firstUnit, "Player") and self.tanks[UnitName(firstUnit)] then
            threatStatus = 4
        end
    end

    -- Update the threat amount text
    if nameplatesModule.threatAmountText.show and nameplate.UnitFrame and nameplate.UnitFrame.healthBar then
        EnsureThreatText(nameplate)
    end
    if nameplate.UnitFrame and nameplate.threatAmountText then
        if threatValue and threatValue > 0 and nameplatesModule.threatAmountText.show then
            AnchorThreatText(nameplate)
            local r, g, b = nameplate.UnitFrame.healthBar:GetStatusBarColor()
            nameplate.threatAmountText:SetTextColor(r, g, b)

            local text = AbbreviateNumbers(Round(math.abs(displayValue) / 100))
            nameplate.threatAmountText:SetText(text)
            nameplate.threatAmountText:Show()
        else
            nameplate.threatAmountText:Hide()
        end
    end

    return true
end

-- TEMPORARY: /sui threatdebug, to see what Forever's threat calls return per nameplate.
local function Describe(...)
    local out = {}
    for i = 1, select("#", ...) do
        local v = select(i, ...)
        out[i] = IsSecret(v) and "SECRET" or tostring(v)
    end
    return #out > 0 and table.concat(out, ", ") or "(nothing)"
end

local function DescribeCall(ok, ...)
    if not ok then return "error: " .. Describe((...)) end
    return Describe(...)
end

local function SafeCall(fn, ...)
    if not fn then return "n/a" end
    return DescribeCall(pcall(fn, ...))
end

function ScarletUI:PrintThreatDebug()
    local restricted = C_RestrictedActions and C_RestrictedActions.IsAddOnRestrictionActive
    local types = Enum and Enum.AddOnRestrictionType
    self:Print(("threatdebug: client=%s combat=%s restriction(combat)=%s restriction(encounter)=%s threatEvents=%d secretToken=%d"):format(
        tostring(self:GetWoWVersion()), tostring(InCombatLockdown and InCombatLockdown()),
        types and SafeCall(restricted, types.Combat) or "n/a", types and SafeCall(restricted, types.Encounter) or "n/a",
        threatEventCount, secretThreatEventCount))
    local secrets = C_Secrets or {}
    local found = false
    for i = 1, 40 do
        local unitId = "nameplate" .. i
        if UnitExists(unitId) then
            found = true
            local plate = C_NamePlate.GetNamePlateForUnit(unitId)
            local text = plate and plate.threatAmountText
            self:Print(("%s name=%s | valuesSecret=%s stateSecret=%s"):format(unitId, SafeCall(UnitName, unitId),
                SafeCall(secrets.ShouldUnitThreatValuesBeSecret, "player", unitId),
                SafeCall(secrets.ShouldUnitThreatStateBeSecret, "player", unitId)))
            self:Print("  detailed(tanking, status, scaled%, raw%, raw) = " .. SafeCall(UnitDetailedThreatSituation, "player", unitId))
            self:Print(("  situation=%s lead=%s pctOfLead=%s"):format(SafeCall(UnitThreatSituation, "player", unitId),
                SafeCall(UnitThreatLeadSituation, "player", unitId), SafeCall(UnitThreatPercentageOfLead, "player", unitId)))
            self:Print(("  plate=%s unitFrame=%s healthBar=%s text=%s shown=%s"):format(tostring(plate ~= nil),
                tostring(plate and plate.UnitFrame ~= nil), tostring(plate and plate.UnitFrame and plate.UnitFrame.healthBar ~= nil),
                tostring(text ~= nil), tostring(text and text:IsShown())))
        end
    end
    if not found then
        self:Print("threatdebug: no nameplates are shown.")
    end
end

function ScarletUI:UpdateTargetArrows()
    local module = self.db.global.nameplatesModule
    if not module.targetIndicator.show then
        HideTargetArrows()
        return
    end

    -- Hide arrows on the previous nameplate
    HideTargetArrows()

    local nameplate = C_NamePlate.GetNamePlateForUnit("target")
    if nameplate then
        -- Get the name text region of the nameplate.
        local healthBarRegion = nameplate.UnitFrame
        local size = module.targetIndicator.indicatorSize
        local spacer = module.targetIndicator.indicatorDistance * -1
        local height = module.targetIndicator.indicatorHeight

        if healthBarRegion then
            -- Create a dedicated overlay frame so arrows draw above all nameplate children
            if not nameplate.arrowFrame then
                nameplate.arrowFrame = CreateFrame("Frame", nil, nameplate.UnitFrame)
                nameplate.arrowFrame:SetAllPoints()
                nameplate.arrowFrame:SetFrameLevel(nameplate.UnitFrame:GetFrameLevel() + 10)
            end

            -- Left texture (create once, reuse)
            if not nameplate.leftArrow then
                nameplate.leftArrow = nameplate.arrowFrame:CreateTexture(nil, "OVERLAY")
                nameplate.leftArrow:SetTexture("interface/minimap/minimaparrow.blp")
                nameplate.leftArrow:SetTexCoord(0, 1, 1, 1, 0, 0, 1, 0)
            end
            nameplate.leftArrow:ClearAllPoints()
            nameplate.leftArrow:SetSize(size, size)
            nameplate.leftArrow:SetPoint("RIGHT", healthBarRegion, "LEFT", spacer, height)
            nameplate.leftArrow:Show()

            -- Right texture (create once, reuse)
            if not nameplate.rightArrow then
                nameplate.rightArrow = nameplate.arrowFrame:CreateTexture(nil, "OVERLAY")
                nameplate.rightArrow:SetTexture("interface/minimap/minimaparrow.blp")
                nameplate.rightArrow:SetTexCoord(1, 0, 0, 0, 1, 1, 0, 1)
            end
            nameplate.rightArrow:ClearAllPoints()
            nameplate.rightArrow:SetSize(size, size)
            nameplate.rightArrow:SetPoint("LEFT", healthBarRegion, "RIGHT", spacer * -1, height)
            nameplate.rightArrow:Show()
        end

        lastNameplate = nameplate
    end
end

function ScarletUI:SetupTanks(module)
    self.tanks = split(module.tankNames)
end

function ScarletUI:SetupSpecialUnits(module)
    self.specialUnits = split(module.specialUnitNames)
end

function ScarletUI:SetupPriorityDebuffs()
    local database = self.db.char
    self.priorityDebuffs = split(database.priorityDebuffs)
end

function ScarletUI:SetTankNames(value)
    local module = self.db.global.nameplatesModule
    module.tankNames = value
    self:SetupTanks(module)
    if ThreatOnly() then
        self:RefreshForeverThreatColors()
    else
        refreshAllThreat = true
    end
end

-- Tank Names match UnitName's realmless name, so the menu adds and removes that, keeping the
-- other entries as the player typed them.
function ScarletUI:ToggleTankName(name)
    local kept, found = {}, false
    for entry in self.db.global.nameplatesModule.tankNames:gmatch("[^,]+") do
        entry = trim(entry)
        if entry == name then
            found = true
        elseif entry ~= "" then
            kept[#kept + 1] = entry
        end
    end
    if not found then kept[#kept + 1] = name end
    self:SetTankNames(table.concat(kept, ","))
    AceConfigRegistry:NotifyChange("ScarletUI")
end

-- The friendly player a unit menu is for, as Tank Names spells it, or nil.
local function UnitMenuPlayerName(contextData)
    local unit, name = contextData and contextData.unit, nil
    if unit then
        if not (UnitIsPlayer(unit) and UnitCanCooperate("player", unit)) or UnitIsUnit(unit, "player") then return end
        name = UnitName(unit)
    else
        -- Chat and friends list menus have only a name, which may carry a realm.
        name = contextData and contextData.name
        name = name and not IsSecret(name) and name:match("^[^-]+")
        if name == UnitName("player") then return end
    end
    if name and not IsSecret(name) and name ~= "" then return name end
end

-- Blizzard's Menu API extends its unit menus without tainting them; older clients get no entry.
-- Don't fall back to UIDropDownMenu or UnitPopup_ShowMenu hooks there: those tainted.
local UNIT_MENUS = { "PLAYER", "PARTY", "RAID_PLAYER", "RAID", "FOCUS", "FRIEND" }
function ScarletUI:SetupUnitMenu()
    if self.unitMenuRegistered or not (Menu and Menu.ModifyMenu) then return end
    self.unitMenuRegistered = true
    local function AddTankEntry(_, rootDescription, contextData)
        if not self.db.global.nameplatesModule.dropdownMenuButton then return end
        local name = UnitMenuPlayerName(contextData)
        if not name then return end
        rootDescription:CreateDivider()
        rootDescription:CreateTitle("Scarlet UI")
        rootDescription:CreateButton(self.tanks[name] and "Remove Tank" or "Add Tank", function()
            self:ToggleTankName(name)
        end)
    end
    for _, which in ipairs(UNIT_MENUS) do
        Menu.ModifyMenu("MENU_UNIT_" .. which, AddTankEntry)
    end
end

function ScarletUI:SetupNameplates()
    local nameplatesModule = self.db.global.nameplatesModule
    local threatOnly = ThreatOnly()
    if not nameplatesModule.enabled or (self.lightWeightMode and not threatOnly) then
        return
    end

    self:SetupTanks(nameplatesModule)
    self:SetupSpecialUnits(nameplatesModule)
    self:SetupPriorityDebuffs()
    self:SetupUnitMenu()

    if not self.nameplateEventsRegistered then
        self.nameplateEventsRegistered = true

        -- Hook Blizzard's health color update so our threat colors aren't overwritten
        if CompactUnitFrame_UpdateHealthColor and not threatOnly then
            hooksecurefunc("CompactUnitFrame_UpdateHealthColor", function(frame)
                if frame and frame.unit and strmatch(frame.unit, "^nameplate") then
                    ScarletUI:UpdateNameplate(frame.unit)
                end
            end)
        elseif CompactUnitFrame_UpdateHealthColor and threatOnly then
            -- A post-hook runs after Blizzard's secure code and leaves it untainted.
            hooksecurefunc("CompactUnitFrame_UpdateHealthColor", ApplyForeverThreatColor)
        end

        if not threatOnly then
            self:RegisterEventHandler("PLAYER_TARGET_CHANGED", function()
                if ScarletUI.pauseEvents then return end
                ScarletUI:UpdateTargetArrows()
            end)

            self:RegisterEventHandler("UNIT_AURA", function(_, unitId)
                if ScarletUI.pauseEvents then return end
                ScarletUI:CheckUnitAuras(unitId)
            end)
        end

        self:RegisterEventHandler("NAME_PLATE_UNIT_ADDED", function(_, unitId)
            if ScarletUI.pauseEvents then return end
            if threatOnly then
                local nameplate = C_NamePlate.GetNamePlateForUnit(unitId)
                if nameplate then
                    SetupNameplate(nameplate)
                end
                ScarletUI:UpdateNameplate(unitId)
                return
            end
            ScarletUI:CheckUnitAuras(unitId)
            ScarletUI:UpdateNameplate(unitId)
            ScarletUI:UpdateTargetArrows()

            local nameplate = C_NamePlate.GetNamePlateForUnit(unitId)
            if nameplate then
                SetupNameplate(nameplate)
            end
        end)

        self:RegisterEventHandler("NAME_PLATE_UNIT_REMOVED", function(_, unitId)
            if ScarletUI.pauseEvents then return end
            if threatOnly then
                -- The plate is going away; don't leave a number on it for the next unit.
                local nameplate = IsNameplateToken(unitId) and C_NamePlate.GetNamePlateForUnit(unitId)
                if nameplate and nameplate.threatAmountText then
                    nameplate.threatAmountText:Hide()
                end
                return
            end
            ScarletUI:CheckUnitAuras(unitId)
            ScarletUI:UpdateNameplate(unitId)
        end)

        self:RegisterEventHandler("UNIT_THREAT_LIST_UPDATE", function(_, unitId)
            if ScarletUI.pauseEvents then return end
            threatEventCount = threatEventCount + 1
            if IsSecret(unitId) then
                -- Can't tell which plate it is, so refresh them all.
                secretThreatEventCount = secretThreatEventCount + 1
                refreshAllThreat = true
            elseif IsNameplateToken(unitId) then
                dirtyThreatUnits[unitId] = true
            end
        end)
    end
end

local function HideAuraIcons(nameplate, key)
    for name, data in pairs(nameplate and nameplate[key] or {}) do
        data.icon:Hide()
        nameplate[key][name] = nil
    end
end

function ScarletUI:CheckUnitAuras(unitId)
    self:CheckUnitDebuffs(unitId)
    self:CheckUnitBuffs(unitId)
end

function ScarletUI:CheckUnitDebuffs(unitId)
    local settings = self.db.global.nameplatesModule.debuffTracker
    local nameplate = IsNameplateToken(unitId) and C_NamePlate.GetNamePlateForUnit(unitId)
    if not nameplate then
        return
    elseif not settings.track then
        HideAuraIcons(nameplate, "myDebuffIcons")
        return
    end

    nameplate.myDebuffIcons = nameplate.myDebuffIcons or {}
    nameplate.myDebuffNames = nameplate.myDebuffNames or {}

    local i = 1
    local debuffName, icon, count, _, duration, expireTime, source = UnitDebuff(unitId, i)

    -- store and display debuffs for each unit
    local plateDebuffs = {}
    while debuffName do
        if source == "player" or self.priorityDebuffs[debuffName] then
            plateDebuffs[debuffName] = true
            ScarletUI:DisplayDebuffIcon(settings, nameplate, debuffName, icon, count, duration, expireTime)
        end
        i = i + 1
        debuffName, icon, count, _, duration, expireTime, source = UnitDebuff(unitId, i)
    end

    -- Remove icons for debuffs no longer on the unit
    for name, _icon in pairs(nameplate.myDebuffIcons) do
        if not plateDebuffs[name] then
            _icon.icon:Hide()
            nameplate.myDebuffIcons[name] = nil
        end
    end

    -- Sort and reposition the icons based on remaining duration
    local sortedDebuffs = {}
    for _, debuffData in pairs(nameplate.myDebuffIcons) do
        if debuffData.icon:IsShown() then
            table.insert(sortedDebuffs, debuffData)
        end
    end

    -- Sorting the table in ascending order of expireTime.
    table.sort(sortedDebuffs, function(a, b) return a.expireTime < b.expireTime end)

    -- Reposition and resize icons
    local shownCount = 0
    local totalWidth = #sortedDebuffs * (settings.iconSize + settings.spacing)
    for _, debuffData in ipairs(sortedDebuffs) do
        debuffData.icon:SetSize(settings.iconSize, settings.iconSize)
        debuffData.icon:Hide()

        local xOffset = (shownCount * (settings.iconSize + settings.spacing)) - totalWidth / 2
        debuffData.icon:SetPoint('BOTTOMLEFT', nameplate, 'CENTER' , xOffset, settings.verticalOffset)
        debuffData.icon:Show()
        shownCount = shownCount + 1
    end
end

local function IsPurgeClass()
    local _, class = UnitClass("player")
    return class == "PRIEST" or class == "SHAMAN" or class == "MAGE"
end

function ScarletUI:CheckUnitBuffs(unitId)
    local settings = self.db.global.nameplatesModule.buffTracker
    local nameplate = IsNameplateToken(unitId) and C_NamePlate.GetNamePlateForUnit(unitId)
    if not nameplate then
        return
    elseif not settings.track then
        HideAuraIcons(nameplate, "myBuffIcons")
        return
    end

    nameplate.myBuffIcons = nameplate.myBuffIcons or {}

    local i = 1
    local buffName, icon, count, debuffType, duration, expireTime, _, _, _, spellId = UnitBuff(unitId, i)

    -- store and display buffs for each unit
    local plateBuffs = {}
    while buffName do
        if UnitIsEnemy("player", unitId) and IsPurgeClass() and debuffType == "Magic" then
            plateBuffs[buffName] = true
            ScarletUI:DisplayBuffIcon(settings, nameplate, buffName, icon, count, duration, expireTime)
        end
        i = i + 1
        buffName, icon, count, debuffType, duration, expireTime, _, _, _, spellId = UnitBuff(unitId, i)
    end

    -- Remove icons for buffs no longer on the unit
    for name, _icon in pairs(nameplate.myBuffIcons) do
        if not plateBuffs[name] then
            _icon.icon:Hide()
            nameplate.myBuffIcons[name] = nil
        end
    end

    -- Sort and reposition the icons based on remaining duration
    local sortedBuffs = {}
    for _, buffData in pairs(nameplate.myBuffIcons) do
        if buffData.icon:IsShown() then
            table.insert(sortedBuffs, buffData)
        end
    end

    -- Sorting the table in ascending order of expireTime.
    table.sort(sortedBuffs, function(a, b) return a.expireTime < b.expireTime end)

    -- Reposition and resize icons
    local shownCount = 0
    local totalWidth = #sortedBuffs * (settings.iconSize + settings.spacing)
    for _, buffData in ipairs(sortedBuffs) do
        buffData.icon:SetSize(settings.iconSize, settings.iconSize)
        buffData.icon:Hide()

        local xOffset = (shownCount * (settings.iconSize + settings.spacing)) - totalWidth / 2
        buffData.icon:SetPoint('BOTTOMLEFT', nameplate, 'CENTER' , xOffset, settings.verticalOffset + settings.iconSize + settings.spacing)
        buffData.icon:Show()
        shownCount = shownCount + 1
    end
end

function ScarletUI:ReapplySettingsToAuraIcons()
    local activeNameplates = C_NamePlate.GetNamePlates()

    for _, nameplate in ipairs(activeNameplates) do
        self:CheckUnitAuras(nameplate.UnitFrame and nameplate.UnitFrame.unit)
    end
end

function ScarletUI:DisplayDebuffIcon(settings, plate, debuffName, icon, count, duration, expireTime)
    -- Initialize the debuff frame pool for the nameplate
    plate.debuffFramePool = plate.debuffFramePool or {}

    if not plate.myDebuffIcons then
        plate.myDebuffIcons = {}
    end

    local debuffIcon
    if not plate.myDebuffIcons[debuffName] then
        -- Check if there's an unused frame in the pool
        for _, frame in ipairs(plate.debuffFramePool) do
            if not frame:IsShown() then
                debuffIcon = frame
                break
            end
        end

        -- If there's no unused frame, create a new one
        if not debuffIcon then
            debuffIcon = CreateFrame("Frame", nil, plate)
            debuffIcon:SetSize(settings.iconSize, settings.iconSize)

            debuffIcon.icon = debuffIcon:CreateTexture(nil)
            debuffIcon.icon:SetAllPoints()

            debuffIcon.cooldown = CreateFrame("Cooldown", nil, debuffIcon, "CooldownFrameTemplate")
            debuffIcon.cooldown:SetAllPoints()
            debuffIcon.cooldown:SetReverse(true)

            debuffIcon.stack = debuffIcon:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
            debuffIcon.stack:SetPoint("BOTTOMRIGHT", -2, 2)

            local fontName, _, fontFlags = debuffIcon.stack:GetFont()
            debuffIcon.stack:SetFont(fontName, 11, fontFlags)

            -- Add the new frame to the pool
            table.insert(plate.debuffFramePool, debuffIcon)
        end

        plate.myDebuffIcons[debuffName] = { icon = debuffIcon, expireTime = expireTime }
    else
        debuffIcon = plate.myDebuffIcons[debuffName].icon
        plate.myDebuffIcons[debuffName].expireTime = expireTime
    end

    -- Update the debuff icon information
    debuffIcon.icon:SetTexture(icon)
    if count and tonumber(count) >= 1 then
        debuffIcon.stack:SetText(count)
    else
        debuffIcon.stack:SetText("")
    end
    local startTime = expireTime - duration
    debuffIcon.cooldown:SetCooldown(startTime, duration)
    debuffIcon:Show()
end

function ScarletUI:DisplayBuffIcon(settings, plate, buffName, icon, count, duration, expireTime)
    -- Initialize the buff frame pool for the nameplate
    plate.buffFramePool = plate.buffFramePool or {}

    if not plate.myBuffIcons then
        plate.myBuffIcons = {}
    end

    local buffIcon
    if not plate.myBuffIcons[buffName] then
        -- Check if there's an unused frame in the pool
        for _, frame in ipairs(plate.buffFramePool) do
            if not frame:IsShown() then
                buffIcon = frame
                break
            end
        end

        -- If there's no unused frame, create a new one
        if not buffIcon then
            buffIcon = CreateFrame("Frame", nil, plate)
            buffIcon:SetSize(settings.iconSize, settings.iconSize)

            buffIcon.icon = buffIcon:CreateTexture(nil)
            buffIcon.icon:SetAllPoints()

            buffIcon.cooldown = CreateFrame("Cooldown", nil, buffIcon, "CooldownFrameTemplate")
            buffIcon.cooldown:SetAllPoints()
            buffIcon.cooldown:SetReverse(true)

            buffIcon.stack = buffIcon:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
            buffIcon.stack:SetPoint("BOTTOMRIGHT", -2, 2)

            local fontName, _, fontFlags = buffIcon.stack:GetFont()
            buffIcon.stack:SetFont(fontName, 11, fontFlags)

            -- Add the new frame to the pool
            table.insert(plate.buffFramePool, buffIcon)
        end

        plate.myBuffIcons[buffName] = { icon = buffIcon, expireTime = expireTime }
    else
        buffIcon = plate.myBuffIcons[buffName].icon
        plate.myBuffIcons[buffName].expireTime = expireTime
    end

    -- Update the buff icon information
    buffIcon.icon:SetTexture(icon)
    if count and tonumber(count) >= 1 then
        buffIcon.stack:SetText(count)
    else
        buffIcon.stack:SetText("")
    end
    local startTime = expireTime - duration
    buffIcon.cooldown:SetCooldown(startTime, duration)
    buffIcon:Show()
end

function ScarletUI:GetNameplatesModuleSettingsPage(database, defaults, order)
    local module = database.nameplatesModule;
    local characterDatabase = self.db.char;

    local function ModuleOff() return ScarletUI:SettingDisabled(module.enabled, true) end
    -- Grays out a setting while the switch it depends on is off. AceConfig
    -- lets an option's own `disabled` override its group's, so it checks both.
    local function Needs(settings, key)
        return function()
            local on = settings and module[settings][key] or not settings and module[key]
            return ModuleOff() or not on
        end
    end
    local threatOnly = ThreatOnly()

    local function Toggle(name, desc, toggleOrder, settings, key, apply, width)
        return {
            name = name,
            desc = desc,
            type = "toggle",
            width = width or "full",
            order = toggleOrder,
            get = function(_) return module[settings][key] end,
            set = function(_, val)
                module[settings][key] = val
                apply()
            end,
        }
    end

    local function Slider(name, desc, min, max, sliderOrder, settings, key, apply, needs)
        return {
            disabled = needs and Needs(settings, needs),
            name = name,
            desc = desc .. "\n(Default " .. defaults[settings][key] .. ")",
            type = "range",
            min = min,
            max = max,
            step = 1,
            width = 1,
            order = sliderOrder,
            get = function(_) return module[settings][key] end,
            set = function(_, val)
                module[settings][key] = val
                apply()
            end,
        }
    end

    local function Color(name, colorOrder, settings, key)
        return {
            name = name,
            type = "color",
            width = 0.75,
            hasAlpha = true,
            order = colorOrder,
            get = function(_) return unpack(module[settings][key]) end,
            set = function(_, r, g, b, a)
                module[settings][key] = { r, g, b, a }
                if threatOnly then self:RefreshForeverThreatColors() end
            end,
        }
    end

    local function ReapplyAuras() self:ReapplySettingsToAuraIcons() end
    local function AuraGroup(name, what, groupOrder, settings)
        return {
            name = name,
            type = "group",
            inline = true,
            order = groupOrder,
            args = {
                track = Toggle("Show", "Show " .. what .. " and their durations on the nameplates.", 0, settings, "track", ReapplyAuras),
                iconSize = Slider("Icon Size", "Size of the icons.", 1, 100, 1, settings, "iconSize", ReapplyAuras, "track"),
                spacing = Slider("Icon Spacing", "Space between the icons.", 0, 100, 2, settings, "spacing", ReapplyAuras, "track"),
                verticalOffset = Slider("Vertical Offset", "How far above or below the nameplate the icon row sits.", -100, 100, 3, settings, "verticalOffset", ReapplyAuras, "track"),
            },
        }
    end

    local function ReapplyText() self:ReapplyTextSettingsToNameplates() end
    local function TextGroup(name, what, groupOrder, settings)
        return {
            name = name,
            type = "group",
            inline = true,
            order = groupOrder,
            args = {
                show = Toggle("Show", "Show " .. what .. " on nameplates.", 0, settings, "show", ReapplyText, 0.5),
                fontSize = Slider("Font Size", "Font size for " .. what .. ".", 6, 20, 1, settings, "fontSize", ReapplyText, "show"),
            },
        }
    end

    local function ThreatGroup(name, groupOrder, settings)
        return {
            name = name,
            type = "group",
            inline = true,
            order = groupOrder,
            disabled = Needs(nil, "threatColored"),
            args = {
                noThreat = Color("No Threat", 0, settings, "noThreat"),
                lowThreat = Color("Low Threat", 1, settings, "lowThreat"),
                threat = Color("Have Threat", 2, settings, "threat"),
                pet = Color("Pet Threat", 3, settings, "pet"),
                tank = Color("Tank Threat", 4, settings, "tank"),
            },
        }
    end

    local function UpdateArrows() ScarletUI:UpdateTargetArrows() end

    local auras = {
        buffs = AuraGroup("Purgeable Buffs", "purgeable buffs", 0, "buffTracker"),
        debuffs = AuraGroup("Debuffs", "debuffs", 1, "debuffTracker"),
    }
    auras.debuffs.args.priorityDebuffs = {
        name = "Priority Debuffs",
        type = "input",
        desc = "Debuffs to always show, even when another player applied them. Separate spell names with commas, for example: Sunder Armor,Expose Armor,Hammer of Justice\n\nSaved per character.",
        width = "full",
        order = 4,
        disabled = Needs("debuffTracker", "track"),
        get = function(_) return characterDatabase.priorityDebuffs end,
        set = function(_, value)
            characterDatabase.priorityDebuffs = value
            self:SetupPriorityDebuffs()
        end,
    }

    local page = {
        name = "Nameplates",
        desc = "Nameplate threat colors, auras, and text.",
        type = "group",
        childGroups = "tab",
        order = order,
        hidden = function() return self.lightWeightMode and not threatOnly end,
        args = {
            enabled = {
                name = "Enable Nameplates",
                desc = "Add threat colors, auras, and text to Blizzard's nameplates. Turning this off reloads the UI.",
                type = "toggle",
                disabled = function() return self:InCombat() end,
                width = 1,
                order = 0,
                get = function(_) return module.enabled end,
                set = function(_, val)
                    module.enabled = val
                    if not val then
                        self:ShowReloadDialog()
                    else
                        self:SetupNameplates()
                    end
                end,
            },
            classColored = {
                name = "Class Colors",
                desc = "Color player nameplates by class.",
                type = "toggle",
                disabled = ModuleOff,
                width = 1,
                order = 1,
                get = function(_) return module.classColored end,
                set = function(_, val) module.classColored = val end,
            },
            auras = {
                name = "Auras",
                type = "group",
                disabled = ModuleOff,
                order = 3,
                args = auras,
            },
            targetIndicator = {
                name = "Target Indicator",
                type = "group",
                disabled = ModuleOff,
                order = 4,
                args = {
                    show = Toggle("Show", "Add arrows around your target's nameplate.", 0, "targetIndicator", "show", UpdateArrows),
                    indicatorSize = Slider("Size", "Size of the target arrows.", -100, 100, 1, "targetIndicator", "indicatorSize", UpdateArrows, "show"),
                    indicatorDistance = Slider("Distance", "Space between the target arrows and the nameplate.", -100, 100, 2, "targetIndicator", "indicatorDistance", UpdateArrows, "show"),
                    indicatorHeight = Slider("Height", "Vertical position of the target arrows.", -100, 100, 3, "targetIndicator", "indicatorHeight", UpdateArrows, "show"),
                },
            },
            text = {
                name = "Text",
                type = "group",
                disabled = ModuleOff,
                order = 5,
                args = {
                    healthBarText = TextGroup("Health Bar Text", "health text", 0, "healthBarText"),
                    threatAmountText = TextGroup("Threat Text", "threat text", 1, "threatAmountText"),
                    castBarText = TextGroup("Cast Bar Text", "cast bar text", 2, "castBarText"),
                },
            },
            threatColors = {
                name = "Threat Colors",
                type = "group",
                disabled = ModuleOff,
                order = 2,
                args = {
                    threatColored = {
                        name = "Color by Threat",
                        desc = "Color enemy NPC nameplates by your threat on them.",
                        type = "toggle",
                        width = "full",
                        order = 0,
                        get = function(_) return module.threatColored end,
                        set = function(_, val) module.threatColored = val end,
                    },
                    nonTank = ThreatGroup("As |cffff0900DPS|r or |cff15fb00Healer|r", 3, "nonTankThreatColors"),
                    tank = ThreatGroup("As |cff00b3ffTank|r", 4, "tankThreatColors"),
                    tankNames = {
                        name = "Tank Names",
                        type = "input",
                        desc = "Players to treat as tanks. Separate names with commas, for example: Tank1,Tank2,Tank3\n\nPlayers with the tank role (on clients that have roles) and players marked Main Tank or Main Assist in a raid already count as tanks.",
                        width = "full",
                        order = 1,
                        get = function(_) return module.tankNames end,
                        set = function(_, value) self:SetTankNames(value) end,
                    },
                    dropdownMenuButton = {
                        name = "Add Tank in Player Menus",
                        desc = "Put Add Tank or Remove Tank in the right-click menu of friendly players. It edits Tank Names.",
                        type = "toggle",
                        width = "full",
                        order = 2,
                        hidden = function() return not (Menu and Menu.ModifyMenu) end,
                        get = function(_) return module.dropdownMenuButton end,
                        set = function(_, val) module.dropdownMenuButton = val end,
                    },
                },
            },
            specialUnits = {
                name = "Special Units",
                type = "group",
                disabled = ModuleOff,
                order = 6,
                args = {
                    specialUnitsColored = {
                        name = "Color Special Units",
                        desc = "Color the nameplates of the enemy units named below.",
                        type = "toggle",
                        width = 1,
                        order = 0,
                        get = function(_) return module.specialUnitsColored end,
                        set = function(_, val) module.specialUnitsColored = val end,
                    },
                    specialUnitColor = {
                        name = "Color",
                        type = "color",
                        desc = "Nameplate color for special units.",
                        width = 1,
                        hasAlpha = true,
                        order = 1,
                        disabled = Needs(nil, "specialUnitsColored"),
                        get = function(_) return unpack(module.specialUnitColor) end,
                        set = function(_, r, g, b, a) module.specialUnitColor = { r, g, b, a } end,
                    },
                    specialUnitNames = {
                        name = "Special Unit Names",
                        type = "input",
                        desc = "Enemy units to color as special units. Separate names with commas, for example: Unit1,Unit2,Unit3",
                        width = "full",
                        order = 2,
                        disabled = Needs(nil, "specialUnitsColored"),
                        get = function(_) return module.specialUnitNames end,
                        set = function(_, value)
                            module.specialUnitNames = value
                            self:SetupSpecialUnits(module)
                        end,
                    }
                }
            }
        }
    }

    -- Forever only has the threat numbers.
    if threatOnly then
        local args, text = page.args, page.args.text.args
        page.desc = "Threat numbers and threat colors on Blizzard's nameplates."
        args.enabled.desc = "Add threat numbers and threat colors to Blizzard's nameplates. Turning this off reloads the UI."
        args.classColored, args.auras, args.targetIndicator, args.specialUnits = nil
        text.healthBarText, text.castBarText = nil
        args.text.name, text.threatAmountText.name = "Threat Numbers", ""
        text.threatAmountText.args.show.desc = "Show how far you lead or trail on threat beside each nameplate."

        -- Threat colors repaint Blizzard's own threat health bar colors.
        local colors = args.threatColors
        local Refresh = function() self:RefreshForeverThreatColors() end
        colors.args.threatColored.desc = "Use the colors below when Blizzard colors an enemy nameplate's health bar by threat. "
            .. "Blizzard's nameplate threat display setting must include the health bar color. "
            .. "In combat the game may hide threat from add-ons; Blizzard's colors show until it doesn't."
        colors.args.threatColored.set = function(_, val)
            module.threatColored = val
            Refresh()
        end
        local descs = {
            nonTank = {
                noThreat = "On the threat list, well behind the tank.",
                lowThreat = "About to pull threat, or tanking while someone else has more threat.",
                threat = "You have aggro.",
                pet = "Your pet, or a pet in your group, has aggro.",
                tank = "Another tank in your group has aggro (see Tank Names).",
            },
            tank = {
                noThreat = "Someone else has aggro.",
                lowThreat = "You have aggro, but someone is catching up.",
                threat = "You have aggro with a safe lead.",
                pet = "Your pet, or a pet in your group, has aggro.",
                tank = "Another tank in your group has aggro (see Tank Names).",
            },
        }
        for group, groupDescs in pairs(descs) do
            local groupArgs = colors.args[group].args
            for key, desc in pairs(groupDescs) do groupArgs[key].desc = desc end
        end
        colors.args.tank.desc = "Used when the game counts you as a tank: tank role, tank specialization, or a tanking form or aura."
        colors.args.resetColors = {
            name = "Reset Colors",
            desc = "Put both sets of threat colors back to ScarletUI's defaults.",
            type = "execute",
            order = 5,
            disabled = Needs(nil, "threatColored"),
            func = function()
                for _, settings in ipairs({ "nonTankThreatColors", "tankThreatColors" }) do
                    for key, color in pairs(defaults[settings]) do
                        module[settings][key] = { unpack(color) }
                    end
                end
                Refresh()
            end,
        }
    end
    return page
end

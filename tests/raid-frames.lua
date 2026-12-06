-- Run from the addon root: lua tests/raid-frames.lua
-- The experimental Forever raid frames (Modules/RaidFrames.lua): the header
-- attributes per grow direction, the only writes to Blizzard's frames (none
-- while Blizzard's frames are kept), and how a failing Blizzard update is
-- reported and turned off. On tests/mock.lua; the buttons are protected, as
-- CompactUnitFrameTemplate inherits SecureUnitButtonTemplate.
local mock = dofile("tests/mock.lua")
local function noop() end
-- What ScarletUI.lua and the modules below read while loading.
LibStub = function()
    return { NewAddon = function() return {} end, NotifyChange = noop, AddLayout = noop, ApplyChanges = noop }
end
StaticPopupDialogs = {}
local reloads = 0
StaticPopup_Show = function(name) if name == "SCARLET_UI_RELOAD_DIALOG" then reloads = reloads + 1 end end
GetScreenWidth = function() return 1920 end
GetScreenHeight = function() return 1080 end
Enum = { EditModeLayoutType = { Account = 1 } }
mock.client("FOREVER")
dofile("ScarletUI.lua")
for _, name in ipairs({ "Database", "Helpers", "Options", "EditModeLayouts", "EditMode" }) do
    dofile("Modules/" .. name .. ".lua")
end
ScarletUI.db = { global = ScarletUI.defaults.global, char = ScarletUI.defaults.char, defaults = ScarletUI.defaults }
ScarletUI.knownCVars = {}
GetCVar = function() return nil end

-- Without the module (every client but Forever) there is no page and no command.
assert(ScarletUI:Options().args.raidFramesSettings == nil)
assert(ScarletUI.defaults.global.raidFrames == nil and ScarletUI.PrintRaidFramesReport == nil)

-- Our frames ----------------------------------------------------------------
-- A StatusBar's fill texture, values and color.
local function StatusBar(bar)
    local fill = mock.Frame("Texture", nil, bar)
    function bar:GetStatusBarTexture() return fill end
    function bar:SetMinMaxValues(low, high) self.min, self.max = low, high end
    function bar:GetMinMaxValues() return self.min or 0, self.max or 1 end
    function bar:SetValue(value) self.value = value end
    function bar:GetValue() return self.value or 0 end
    function bar:SetStatusBarColor(r, g, b) self.color, self.colorSets = { r, g, b }, (self.colorSets or 0) + 1 end
    function bar:GetStatusBarColor() return unpack(self.color or { 1, 1, 1 }) end
    return bar
end
-- Forever's secret aspects: a setter given a secret from tainted code marks
-- the widget, and from then on the matching getters return secrets, even
-- after a plain value is set (only SetToDefaults clears them). An ancestor's
-- secret alpha counts too: in game the health bar's color read back secret
-- once range fading had set the button's alpha to one.
local SECRET = mock.SECRET
local ASPECT_SETTERS = {
    SetAlpha = "alpha", SetAlphaFromBoolean = "alpha", SetVertexColor = "color", SetStatusBarColor = "color",
    SetValue = "value", SetMinMaxValues = "value", SetText = "text", SetFormattedText = "text",
}
local ASPECT_GETTERS = {
    GetAlpha = { "alpha" }, GetVertexColor = { "color", "alpha" }, GetStatusBarColor = { "color", "alpha" },
    GetValue = { "value" }, GetMinMaxValues = { "value" }, GetText = { "text" },
}
local function HasAspect(frame, aspect)
    repeat
        if frame.aspects and frame.aspects[aspect] then return true end
        frame = aspect == "alpha" and frame.parent
    until not frame
end
local function Secretive(frame)
    frame.aspects = {}
    for setter, aspect in pairs(ASPECT_SETTERS) do
        local set = frame[setter]
        frame[setter] = function(self, ...)
            for i = 1, select("#", ...) do
                if select(i, ...) == SECRET then self.aspects[aspect] = true end
            end
            return set(self, ...)
        end
    end
    for getter, aspects in pairs(ASPECT_GETTERS) do
        local get = frame[getter]
        frame[getter] = function(self, ...)
            for _, aspect in ipairs(aspects) do
                if HasAspect(self, aspect) then return SECRET, SECRET, SECRET, SECRET end
            end
            return get(self, ...)
        end
    end
    return frame
end
local created = 0
local function NoReparent() error("our frames are never reparented") end
CreateFrame = function(kind, name, parent, template)
    created = created + 1
    local frame = mock.Frame(kind, name, parent, template)
    frame.SetParent = NoReparent
    return Secretive(kind == "StatusBar" and StatusBar(frame) or frame)
end
mock.templates.SecureGroupHeaderTemplate = function(frame) frame.shown = false end
-- Calls that take a secret from tainted code: the result stays secret.
local function AlphaFromBoolean(self, value, ifTrue, ifFalse)
    self.alpha = value == mock.SECRET and mock.SECRET or value and ifTrue or ifFalse
end
local function FormattedText(self, format, ...)
    for i = 1, select("#", ...) do
        if select(i, ...) == mock.SECRET then self.text = mock.SECRET return end
    end
    self.text = format:format(...)
end
local PREDICTION = { "myHealPrediction", "otherHealPrediction", "totalAbsorb", "totalAbsorbOverlay",
    "TotalAbsorbLeftShadow", "myHealAbsorb", "myHealAbsorbOverlay", "myHealAbsorbLeftShadow" }
mock.templates.CompactRaidGroupUnitFrameTemplate = function(frame)
    frame.secure = true
    frame.healthBar = Secretive(StatusBar(mock.Frame("StatusBar", nil, frame)))
    -- Not anchored yet: its rect does not resolve.
    frame.statusText = mock.Frame("FontString", nil, frame)
    frame.statusText.SetFormattedText = FormattedText
    Secretive(frame.statusText)
    for _, key in ipairs(PREDICTION) do frame[key] = Secretive(mock.Frame("Texture", nil, frame)) end
    for _, key in ipairs({ "overAbsorbGlow", "overHealAbsorbGlow" }) do
        frame[key] = mock.Frame("Texture", nil, frame)
        frame[key].SetAlphaFromBoolean = AlphaFromBoolean
        Secretive(frame[key])
    end
    for _, key in ipairs({ "selectionHighlight", "aggroHighlight", "background" }) do
        frame[key] = mock.Frame("Texture", nil, frame)
        frame[key].SetVertexColor = function(self, r, g, b) self.color = { r, g, b } end
        Secretive(frame[key])
    end
    function frame:RegisterForClicks(...) self.clicks = { ... } end
    -- ContainerPrivateAuraBehaviorMixin's: it sets the aura attributes, protected in combat.
    frame.UpdatePrivateAuras = function(self, force)
        if InCombatLockdown() then self.auraAttributesInCombat = true end
        if self.displayedUnit == self.privateAuraUnit and not force then return end
        self.privateAuraUnit = self.displayedUnit
        CompactUnitIndividualPrivateAuraAnchorMixin.RemovePrivateAuraAnchor(self)
        CompactUnitIndividualPrivateAuraAnchorMixin.AddPrivateAuraAnchor(self, self.displayedUnit)
    end
end
-- Only what the module calls: the buttons a header makes on its first update.
SecureGroupHeader_Update = function(header)
    local start = header:GetAttribute("startingIndex") or 1
    -- Blizzard's configureChildren indexes these with nothing to fall back on
    -- (an empty roster counts 1 - start buttons): more than a column needs columnAnchorPoint.
    local shown, perColumn = 1 - start, header:GetAttribute("unitsPerColumn")
    assert(not (perColumn and shown > perColumn) or header:GetAttribute("columnAnchorPoint"),
        "SecureGroupHeaders.lua:79: attempt to index local 'point' (a nil value)")
    for i = 1, 1 - start do
        if not header:GetAttribute("child" .. i) then
            header.attributes["child" .. i] = CreateFrame("Button", header.name .. "UnitButton" .. i, header,
                header:GetAttribute("template"))
        end
    end
    header.updates = (header.updates or 0) + 1
end
-- The header's secure code gives a button its unit, in combat too.
local function Assign(button, unit)
    button.attributes.unit = unit
    button.scripts.OnAttributeChanged(button, "unit", unit)
end
RegisterAttributeDriver = function(frame, attribute, driver) frame.drivers = { [attribute] = driver } end
C_XMLUtil = { GetTemplateInfo = function(name) return { name = name } end }

-- Blizzard's frames record every method call; nothing may write their fields.
local blizzardCalls = {}
local function Blizzard(name)
    return setmetatable({}, {
        __index = function(_, method)
            return function(_, ...) blizzardCalls[#blizzardCalls + 1] = { name .. ":" .. method, ... } end
        end,
        __newindex = function(_, key) error("wrote " .. name .. "." .. key) end,
    })
end
PartyFrame, CompactRaidFrameContainer = Blizzard("PartyFrame"), Blizzard("CompactRaidFrameContainer")

-- Blizzard's compact unit frame code, as far as the module uses it, and
-- Forever's APIs. Forever's secret values make comparing, testing or doing
-- arithmetic on one an error in tainted code: mock.SECRET errors on compares
-- and arithmetic, and Test (a boolean test) on it. secret.values: the APIs
-- that always return secrets (UnitInRange, UnitHealth, the heal calculator);
-- the rest are C_Secrets' restrictions. broken[name] makes one fail for
-- another reason.
local calls, secret, broken = {}, {}, {}
local function Count(name) calls[name] = (calls[name] or 0) + 1 end
local function Test(value, what)
    if value == SECRET then error("attempt to test a secret " .. what .. " value") end
    return value
end
-- Lua 5.1 never calls __eq between a table and a number, so Blizzard's ==
-- and ~= on a possible secret go through this, which raises as Forever's do.
local function Equal(a, b)
    if a == SECRET or b == SECRET then error("attempt to compare local 'oldR' (a secret number value)") end
    return a == b
end
local function Protected(name) if InCombatLockdown() then Count("protected in combat: " .. name) end end
local function Replaced(name) return function() Count(name); error("Blizzard's " .. name .. " ran on our button") end end

C_Secrets = {
    ShouldUnitIdentityBeSecret = function() return secret.identity end,
    ShouldUnitComparisonBeSecret = function() return secret.comparison end,
    CanCompareUnitTokens = function() return not secret.tokens end,
    ShouldUnitThreatStateBeSecret = function() return secret.threat end,
    ShouldUnitHealthMaxBeSecret = function() return secret.healthMax end,
}
local function Value(value) if secret.values then return SECRET end return value end
local health, maxHealth, connected, dead, range = 100, 100, true, false, { true, true }
UnitExists = function(unit) return unit ~= nil end
UnitHealth = function() return Value(health) end
UnitHealthMax = function() return secret.healthMax and SECRET or maxHealth end
UnitHealthMissing = function() return Value(maxHealth - health) end
UnitHealthPercent = function(_, _, curve)
    return Value(curve:Evaluate(health / maxHealth))
end
UnitInRange = function() return Value(range[1]), Value(range[2]) end
UnitIsConnected = function() return connected end
UnitIsDeadOrGhost = function() return dead end
UnitIsDead = function() return dead end
local isPlayer, friend = true, true
UnitIsPlayer = function() return isPlayer end
UnitTreatAsPlayerForDisplay = function() return false end
UnitIsFriend = function() return friend end
local attackable, alternateRule = false, false
UnitCanAttack = function() return attackable end
Enum.GameRule = { PlayerNameplateAlternateHealthColor = 7 }
C_GameRules = { IsGameRuleActive = function(rule) return rule == 7 and alternateRule end }
UnitClass = function() return "Priest", secret.identity and SECRET or "PRIEST" end
UnitName = function() return "Name", secret.identity and SECRET or nil end
UnitInRaid = function() return secret.identity and SECRET or nil end
UnitPhaseReason = function() return secret.identity and SECRET or nil end
UnitIsUnit = function(unit, other)
    if secret.tokens then error("UnitIsUnit: these unit tokens can't be compared") end
    if secret.comparison then return SECRET end
    return unit == other
end
UnitThreatSituation = function() return secret.threat and SECRET or 0 end
local altPower
GetUnitPowerBarInfo = function() return altPower end
PLAYER_OFFLINE, DEAD, LOST_HEALTH = "Offline", "Dead", "-%d"

local function Curve()
    local points = {}
    return {
        AddPoint = function(_, x, y) points[#points + 1] = { x, y } end,
        Evaluate = function(_, x)
            for i = 2, #points do
                local a, b = points[i - 1], points[i]
                if x <= b[1] then return a[2] + (b[2] - a[2]) * (x - a[1]) / (b[1] - a[1]) end
            end
            return points[#points][2]
        end,
    }
end
C_CurveUtil = {
    CreateCurve = Curve,
    EvaluateColorValueFromBoolean = function(value, ifTrue, ifFalse)
        if value == SECRET or ifTrue == SECRET or ifFalse == SECRET then return SECRET end
        if value then return ifTrue end
        return ifFalse
    end,
}
-- The heal calculator: what UnitGetDetailedHealPrediction last put in it.
local prediction = { mine = 0, others = 0, absorb = 0, healAbsorb = 0, overAbsorb = false, overHealAbsorb = false }
local calculatorModes = {}
CreateUnitHealPredictionCalculator = function()
    local calc = setmetatable({}, { __index = function(_, method)
        return function(_, value) calculatorModes[method] = value end
    end })
    function calc:GetIncomingHeals()
        local p = self.result
        return Value(p.mine + p.others), Value(p.mine), Value(p.others), Value(false)
    end
    function calc:GetDamageAbsorbs() return Value(self.result.absorb), Value(self.result.overAbsorb) end
    function calc:GetHealAbsorbs() return Value(self.result.healAbsorb), Value(self.result.overHealAbsorb) end
    return calc
end
UnitGetDetailedHealPrediction = function(_, healer, calc)
    assert(healer == "player")
    calc.result = prediction
end
Enum.UnitIncomingHealClampMode = { MissingHealth = 1 }
Enum.UnitHealAbsorbMode = { ReducedByIncomingHeals = 1 }
Enum.UnitHealAbsorbClampMode = { CurrentHealth = 1 }
Enum.UnitDamageAbsorbClampMode = { MissingHealth = 1 }
TextureKitConstants = { IgnoreAtlasSize = false, AddressModeWrap = "REPEAT" }
SetTextureWithAddressModeOptions = function(texture, atlas) texture.atlas = atlas end
local function Color(r, g, b)
    return { r = r, g = g, b = b, GetRGB = function() return r, g, b end, GetRGBA = function() return r, g, b, 1 end }
end
PLAYER_NAMEPLATE_ALTERNATE_HEALTH_COLOR = Color(0.6, 0.2, 0.8)
RAID_CLASS_COLORS = { PRIEST = Color(1, 1, 1), MAGE = Color(0.25, 0.78, 0.92) }
local FRIENDLY, FRIENDLY_BG = Color(0, 1, 0), Color(0.1, 0.1, 0.1)
CompactUnitFrame_GetOptionUseClassColors = function(frame) return frame.optionTable.useClassColors end
CompactUnitFrame_IsTapDenied = function() return false end
CompactUnitFrame_IsPvpFrame = function() return false end
CompactUnitFrame_GetOptionCustomHealthBarColors = function(frame) return frame.optionTable.healthBarColor or FRIENDLY end
CompactUnitFrame_GetOptionCustomHealthBarColorBG = function() return FRIENDLY_BG end
CUF_MY_HEAL_PREDICTION_COLOR, CUF_OTHER_HEAL_PREDICTION_COLOR = Color(0, 0.83, 0.25), Color(0, 0.63, 0.19)

CompactRaidGroupTypeEnum = { Party = 1, Raid = 2 }
DefaultCompactUnitFrameOptions = {
    displayHealPrediction = true, displayName = true, fadeOutOfRange = true, displayStatusText = true,
    healthText = "perc", displayInOtherPhase = true, displaySelectionHighlight = true, displayAggroHighlight = true,
    useClassColors = true,
}
DefaultCompactUnitFrameSetup = function(frame) Protected("setup"); Count("setup"); assert(frame.groupType); frame:SetSize(102, 40) end
CompactUnitIndividualPrivateAuraAnchorMixin = {
    RemovePrivateAuraAnchor = function(frame) frame.auraUnit = nil end,
    AddPrivateAuraAnchor = function(frame, unit)
        if broken.aura then error("the aura anchor broke") end
        frame.auraUnit = unit
    end,
}
CompactUnitFrame_SetUnit = function() Count("blizzardSetUnit"); error("Blizzard's SetUnit ran on our button") end
CompactUnitFrame_SetUpdateAllEvent = function(frame, event) frame.updateAllEvent = event end
CompactUnitFrame_RegisterEvents = function() Count("registerEvents") end
CompactUnitFrame_UnregisterEvents = function() Count("unregisterEvents") end
CompactUnitFrame_UpdateUnitEvents = noop
-- As Blizzard's: a unit in a vehicle shows the vehicle, by its pet token.
local vehicles = {}
CompactUnitFrame_UpdateInVehicle = function(frame)
    Protected("vehicle")
    local vehicle = vehicles[frame.unit]
    if vehicle and not frame.hasValidVehicleDisplay then
        frame.hasValidVehicleDisplay, frame.displayedUnit = true, vehicle
        frame:SetAttribute("unit", vehicle)
    elseif not vehicle and frame.hasValidVehicleDisplay then
        frame.hasValidVehicleDisplay, frame.displayedUnit = false, frame.unit
        frame:SetAttribute("unit", frame.unit)
    end
end
CompactUnitFrame_UpdateVisible = function(frame) Protected("visible"); frame.shown = frame.unit ~= nil end
CompactUnitFrame_OnEvent = function() Count("onEvent") end
CompactUnitFrame_SetHealthDirty = function(frame) frame.healthDirty = true end
CompactUnitFrame_SetHealPredictionDirty = function(frame) frame.healPredictionDirty = true end
CompactUnitFrame_UpdateMaxHealth = function(frame) frame.healthBar:SetMinMaxValues(0, UnitHealthMax(frame.displayedUnit)) end
CompactUnitFrame_UpdateRoleIcon = function() Count("roleIcon") end
-- Ours replace these: they always meet a secret.
CompactUnitFrame_UpdateHealth = Replaced("health")
CompactUnitFrame_UpdateInRange = Replaced("inRange")
CompactUnitFrame_UpdateStatusText = Replaced("statusText")
CompactUnitFrame_UpdateHealPrediction = Replaced("healPrediction")
-- As Blizzard's: it reads the bar's old color back and compares it, which
-- fails once the bar's color is secret. Ours replaces it.
CompactUnitFrame_UpdateHealthColor = function(frame)
    Count("blizzardHealthColor")
    local r, g, b = 0.5, 0.5, 0.5
    local oldR, oldG, oldB = frame.healthBar:GetStatusBarColor()
    if not Equal(r, oldR) or not Equal(g, oldG) or not Equal(b, oldB) then frame.healthBar:SetStatusBarColor(r, g, b) end
end
-- These meet one only under a restriction.
CompactUnitFrame_UpdateName = function(frame)
    Count("name")
    if broken.name then Equal(SECRET, 1) end
    Test(select(2, UnitName(frame.unit)), "surname")
end
CompactUnitFrame_UpdateSelectionHighlight = function(frame)
    Count("selection")
    Test(UnitIsUnit(frame.displayedUnit, "target"), "unit comparison")
end
CompactUnitFrame_UpdateAggroHighlight = function(frame)
    Count("aggro")
    frame.aggroHighlight:SetShown(UnitThreatSituation(frame.displayedUnit) > 0)
end
local function Power(name)
    return function(frame)
        Count(name)
        local info = GetUnitPowerBarInfo(frame.displayedUnit)
        if info and info.showOnRaid then Test(UnitInRaid(frame.unit), "raid") end
    end
end
CompactUnitFrame_UpdateMaxPower, CompactUnitFrame_UpdatePower = Power("maxPower"), Power("power")
-- As Blizzard's: the phase reason is tested only with its option, and the alpha
-- comes from Blizzard's range check with fadeOutOfRange. broken.centerIcons
-- fails before any option check.
local phaseOption
CompactUnitFrame_UpdateCenterStatusIcon = function(frame)
    Count("centerIcons")
    if broken.centerIcons then error("the center icons broke") end
    phaseOption = frame.optionTable.displayInOtherPhase
    if phaseOption then Test(UnitPhaseReason(frame.unit), "phase reason") end
    if frame.optionTable.fadeOutOfRange then Test(select(2, UnitInRange(frame.displayedUnit)), "range") end
    frame:SetAlpha(1)
end
-- As Blizzard's: a distance change redraws the center icons.
CompactUnitFrame_UpdateDistance = function(frame) Count("distance"); CompactUnitFrame_UpdateCenterStatusIcon(frame) end
CompactUnitFrame_OnUpdate = function(frame)
    Count("blizzardOnUpdate")
    frame.aurasDirty = false
end
debugstack = function() return debug.traceback() end -- the mock's is empty; Fail reads the stack

local printed = {}
ScarletUI.Print = function(_, text) printed[#printed + 1] = text end
-- Only the module's handlers: ScarletUI.lua's own need the whole UI.
local existing = {}
for event, list in pairs(ScarletUI.eventHandlers) do existing[event] = #list end
local function Fire(event, ...)
    local list = ScarletUI.eventHandlers[event] or {}
    for i = (existing[event] or 0) + 1, #list do list[i](event, ...) end
end

dofile("Modules/RaidFrames.lua")
local settings = ScarletUI.db.global.raidFrames
assert(settings.enabled == false and settings.growDirection == "DOWN")
assert(settings.keepBlizzard == true, "Blizzard's frames are kept by default while the feature is experimental")
assert(ScarletUI.originalUIDefaults.global.raidFrames.enabled == false)

-- The header attributes per grow direction. The header uses the offset's sign
-- for the side, so Up and Left need the negative and positive the other way.
local EXPECTED = {
    DOWN = { "TOP", 0, -2, "LEFT", "TOPLEFT" },
    UP = { "BOTTOM", 0, 2, "LEFT", "BOTTOMLEFT" },
    RIGHT = { "LEFT", 2, 0, "TOP", "TOPLEFT" },
    LEFT = { "RIGHT", -2, 0, "TOP", "TOPRIGHT" },
}
for direction, e in pairs(EXPECTED) do
    local layout = ScarletUI.RaidFrameLayout(direction, 2)
    assert(layout.point == e[1] and layout.xOffset == e[2] and layout.yOffset == e[3], direction .. " offsets")
    assert(layout.columnAnchorPoint == e[4] and layout.columnSpacing == 2 and layout.corner == e[5], direction .. " columns")
end
assert(ScarletUI.RaidFrameLayout("SIDEWAYS", 2).point == "TOP", "an unknown direction falls back to Down")

-- Switch off: nothing is made and Blizzard's frames are untouched.
ScarletUI:SetupRaidFrames()
assert(created == 0 and #blizzardCalls == 0 and not ScarletUI:RaidFramesReady())
assert(not ScarletUI.eventHandlers.ADDON_ACTION_BLOCKED)
ScarletUI:ApplyRaidFrameLayout() -- no headers: nothing to do

-- A name the live build lacks: one line, and still nothing touched.
settings.enabled = true
local updateVisible = CompactUnitFrame_UpdateVisible
CompactUnitFrame_UpdateVisible = nil
C_XMLUtil.GetTemplateInfo = function(name) if name == "SecureGroupHeaderTemplate" then return {} end end
ScarletUI:SetupRaidFrames()
assert(#printed == 1 and printed[1]:find("CompactUnitFrame_UpdateVisible, CompactRaidGroupUnitFrameTemplate", 1, true))
assert(printed[1]:find("unchanged"))
assert(created == 0 and #blizzardCalls == 0 and not ScarletUI:RaidFramesReady())
ScarletUI:PrintRaidFramesReport()
assert(printed[2]:find("lacks CompactUnitFrame_UpdateVisible"))
CompactUnitFrame_UpdateVisible = updateVisible
C_XMLUtil.GetTemplateInfo = function(name) return { name = name } end

-- Switch on, Blizzard's frames hidden: two headers and every button made out
-- of combat, then only the two reparents to a hidden frame. (Kept, the
-- default, is checked at the end: the setup runs once per session.)
printed, settings.keepBlizzard = {}, false
ScarletUI:SetupRaidFrames()
assert(ScarletUI:RaidFramesReady() and #printed == 0)
local party, raid = ScarletUIPartyHeader, ScarletUIRaidHeader
assert(party.template == "SecureGroupHeaderTemplate" and party:GetAttribute("template") == "CompactRaidGroupUnitFrameTemplate")
assert(party:GetAttribute("showParty") and party:GetAttribute("showPlayer") and not party:GetAttribute("showRaid"))
assert(raid:GetAttribute("showRaid") and raid:GetAttribute("groupBy") == "GROUP" and raid:GetAttribute("maxColumns") == 8)
assert(party:GetAttribute("child5") and not party:GetAttribute("child6") and raid:GetAttribute("child40"))
assert(party:GetAttribute("startingIndex") == 1 and raid:GetAttribute("startingIndex") == 1)
assert(party.drivers["state-visibility"] == "[group:raid] hide; [group:party] show; hide")
assert(raid.drivers["state-visibility"] == "[group:raid] show; hide")
local button = party:GetAttribute("child2")
assert(button.groupType == CompactRaidGroupTypeEnum.Party and raid:GetAttribute("child1").groupType == CompactRaidGroupTypeEnum.Raid)
assert(button.clicks[1] == "AnyUp" and button:GetAttribute("*type1") == "target" and button:GetAttribute("*type2") == "togglemenu")
assert(button.updateAllEvent == "GROUP_ROSTER_UPDATE" and calls.setup == 45)
assert(button.optionTable ~= DefaultCompactUnitFrameOptions and button.optionTable.displayHealPrediction == true)
assert(#blizzardCalls == 2, "only the two reparents touch Blizzard's frames")
for i, name in ipairs({ "PartyFrame:SetParent", "CompactRaidFrameContainer:SetParent" }) do
    local hidden = blizzardCalls[i][2]
    assert(blizzardCalls[i][1] == name and hidden.shown == false and hidden.parent == UIParent, name)
end
ScarletUI:SetupRaidFrames() -- once per session
assert(#blizzardCalls == 2 and calls.setup == 45)

-- The settings apply to both headers, and the anchor keeps the header's first corner.
for direction, e in pairs(EXPECTED) do
    settings.growDirection = direction
    button.points = { { "TOP" } }
    ScarletUI:ApplyRaidFrameLayout()
    for _, header in ipairs({ party, raid }) do
        assert(header:GetAttribute("point") == e[1] and header:GetAttribute("xOffset") == e[2], direction)
        assert(header:GetAttribute("yOffset") == e[3] and header:GetAttribute("columnAnchorPoint") == e[4], direction)
        assert(header:GetAttribute("columnSpacing") == 2 and header:GetAttribute("_ignore") == nil)
        local point = header.points[1]
        assert(#header.points == 1 and point[1] == e[5] and point[2] == ScarletUIRaidFramesAnchor and point[3] == e[5])
    end
    assert(not button.points, "the old direction's points are cleared")
end

-- In combat the change waits for combat to end.
settings.growDirection = "DOWN"
ScarletUI:ApplyRaidFrameLayout()
party.shown, party.updates = true, 0
mock.combat(true)
settings.growDirection = "UP"
ScarletUI:ApplyRaidFrameLayout()
assert(party:GetAttribute("point") == "TOP")
mock.combat(false)
Fire("PLAYER_REGEN_ENABLED")
assert(party:GetAttribute("point") == "BOTTOM" and party.updates == 1 and (raid.updates or 0) == 1)

-- Our heal prediction bars, made with the button: mine, others, absorb, heal absorb.
local function BarsOf(frame)
    local list = {}
    for _, f in ipairs(mock.frames) do
        if f.parent == frame and f.kind == "StatusBar" and f ~= frame.healthBar then list[#list + 1] = f end
    end
    return list
end
local bars = BarsOf(button)
assert(#bars == 4 and bars[1].width == 100 and bars[1].shown, "as wide as the health bar")
assert(bars[3]:GetStatusBarTexture().atlas == "raidframe-shield-fill")
for _, key in ipairs(PREDICTION) do assert(not button[key].shown, key .. " is Blizzard's, hidden") end
assert(button.overAbsorbGlow.shown and button.overHealAbsorbGlow.shown)
assert(calculatorModes.SetIncomingHealOverflowPercent == 1.05)
assert(button.optionTable.fadeOutOfRange == false, "Blizzard's range check is off in the copy")

-- The bug: on a reload in a group every value can be secret. The header gives
-- a button its unit; our SetUnit runs Blizzard's steps one at a time, ours in
-- place of the ones that meet a secret, and the guarded ones skip. Nothing fails.
local errors = #mock.errors
printed = {}
for _, key in ipairs({ "values", "identity", "comparison", "threat", "healthMax" }) do secret[key] = true end
button.selectionHighlight:Show()
button.aggroHighlight:Show()
Assign(button, "party1")
assert(#printed == 0 and #mock.errors == errors, printed[1])
assert(button.unit == "party1" and button.shown and button:GetAttribute("*type2") == "togglemenu")
assert(button.auraUnit == "party1" and button.privateAuraUnit == "party1", "the button got its aura anchor")
assert(calls.roleIcon == 1 and calls.centerIcons == 2, "the center icons ran, and the distance check")
assert(phaseOption == false, "no phase icon while the identity is secret")
assert(not button.healthBar.color and not calls.name and not calls.selection and not calls.aggro, "guarded")
assert(not button.selectionHighlight.shown and not button.aggroHighlight.shown)
assert(button.alpha == SECRET and button.statusText.text == SECRET and button.healthBar.value == SECRET)
for _, bar in ipairs(bars) do assert(bar.value == SECRET) end
assert(button.overAbsorbGlow.alpha == SECRET and button.overHealAbsorbGlow.alpha == SECRET)
for _, name in ipairs({ "health", "inRange", "statusText", "healPrediction" }) do assert(not calls[name], name) end

-- The health color is redrawn when combat ends; the button is not done again.
for key in pairs(secret) do secret[key] = false end
local registered = calls.registerEvents
Fire("PLAYER_REGEN_ENABLED")
assert(button.healthBar.colorSets == 1 and calls.registerEvents == registered and #printed == 0)
Fire("PLAYER_REGEN_ENABLED")
assert(button.healthBar.colorSets == 1, "once")

-- The bug in v1.21.2: range fading gave the button a secret alpha, so the
-- health bar's color reads back secret, and Blizzard's compare of it fails.
-- Ours works the color out as Blizzard's and sets it without reading it.
local function HealthColor()
    button.OnEvent(button, "UNIT_CONNECTION", "party1")
    return table.concat(button.healthBar.color, ",")
end
assert(button.healthBar:GetStatusBarColor() == SECRET, "the bar's color is secret now")
assert(not pcall(CompactUnitFrame_UpdateHealthColor, button), "Blizzard's fails on it")
calls.blizzardHealthColor = nil
assert(HealthColor() == "1,1,1" and #printed == 0, "the class color")
assert(button.background.color[1] == 0.1 and button.selectionHighlight.color[1] == 1)
connected = false
assert(HealthColor() == "0.5,0.5,0.5", "offline is gray")
connected, dead = true, true
assert(HealthColor() == "1,1,1", "a dead player keeps the class color")
isPlayer = false
assert(HealthColor() == "0.5,0.5,0.5", "a dead NPC is gray")
dead = false
assert(HealthColor() == "0,1,0", "an NPC without allowClassColorsForNPCs: the friendly color")
friend = false
assert(HealthColor() == "1,0,0", "and red when not friendly")
isPlayer, friend = true, true
attackable = true
assert(HealthColor() == "1,1,1", "attackable, without the game rule: the class color")
alternateRule = true
assert(HealthColor() == "0.6,0.2,0.8", "attackable under the alternate color rule")
attackable, alternateRule = false, false
DefaultCompactUnitFrameOptions.useClassColors = false
button.OnEvent(button, "GROUP_ROSTER_UPDATE") -- copies the options again
assert(HealthColor() == "0,1,0", "class colors off: the friendly color")
DefaultCompactUnitFrameOptions.healthBarColorOverride = { r = 0.2, g = 0.3, b = 0.4 }
button.OnEvent(button, "GROUP_ROSTER_UPDATE")
assert(HealthColor() == "0.2,0.3,0.4", "the override")
DefaultCompactUnitFrameOptions.useClassColors, DefaultCompactUnitFrameOptions.healthBarColorOverride = true, nil
button.OnEvent(button, "GROUP_ROSTER_UPDATE")
assert(HealthColor() == "1,1,1" and #printed == 0 and #mock.errors == errors)

-- Range fading, as Blizzard's: half alpha only when checked and out.
local function Range(inRange, checked)
    range = { inRange, checked }
    button.OnEvent(button, "UNIT_IN_RANGE_UPDATE", "party1")
    return button.alpha
end
assert(Range(false, true) == 0.5 and Range(true, true) == 1 and Range(false, false) == 1)
range = { false, true }
button.OnEvent(button, "UNIT_DISTANCE_CHECK_UPDATE", "party1")
assert(button.alpha == 0.5, "ours again after the center icons set it")
button.OnEvent(button, "UNIT_IN_RANGE_UPDATE", "party2") -- another unit's event
assert(button.alpha == 0.5)
range = { true, true }

-- Status text, as Blizzard's: the percent rounded up, lost health hidden at full.
local function Status(hp)
    health = hp
    button.OnEvent(button, "UNIT_HEALTH", "party1")
    return button.statusText.text
end
assert(Status(38) == "38%" and Status(37.2) == "38%" and Status(0) == "0%" and Status(100) == "100%")
assert(button.statusText.shown and button.statusText.alpha == 1)
maxHealth = 0
assert(not (Status(0) and button.statusText.shown), "no percent of nothing")
maxHealth = 100
dead = true
assert(Status(0) == "Dead" and button.statusText.shown)
dead, connected = false, false
assert(Status(50) == "Offline")
connected = true
DefaultCompactUnitFrameOptions.healthText = "losthealth"
button.OnEvent(button, "GROUP_ROSTER_UPDATE") -- copies the options again
assert(Status(38) == "-62" and button.statusText.alpha == 1)
assert(Status(100) == "-0" and button.statusText.alpha == 0, "hidden at full health")
DefaultCompactUnitFrameOptions.healthText = "health"
button.OnEvent(button, "GROUP_ROSTER_UPDATE")
assert(Status(38) == 38 and button.statusText.alpha == 1)
DefaultCompactUnitFrameOptions.displayStatusText = false
button.OnEvent(button, "GROUP_ROSTER_UPDATE")
assert(not (Status(38) and button.statusText.shown))
DefaultCompactUnitFrameOptions.displayStatusText, DefaultCompactUnitFrameOptions.healthText = true, "perc"
button.OnEvent(button, "GROUP_ROSTER_UPDATE")

-- Health and heal prediction wait for the next frame, as Blizzard's.
prediction.mine, prediction.others, prediction.absorb, prediction.healAbsorb = 10, 5, 20, 3
prediction.overAbsorb = true
health = 60
button.OnEvent(button, "UNIT_HEALTH", "party1")
button.OnUpdate(button, 0.1)
assert(button.healthBar.value == 60 and not button.healthDirty and not button.healPredictionDirty)
for i, value in ipairs({ 10, 5, 20, 3 }) do assert(bars[i].value == value and bars[i].max == 100, i) end
assert(button.overAbsorbGlow.alpha == 1 and button.overHealAbsorbGlow.alpha == 0)
assert(not calls.blizzardOnUpdate, "nothing for Blizzard's OnUpdate")
button.aurasDirty = true
button.OnUpdate(button, 0.1)
assert(calls.blizzardOnUpdate == 1 and button.aurasDirty == false)

-- Guards on events: the update skips while its restriction holds.
local selection, name, aggro = calls.selection, calls.name, calls.aggro
secret.tokens = true
button.selectionHighlight:Show()
button.OnEvent(button, "PLAYER_TARGET_CHANGED")
assert(calls.selection == selection and not button.selectionHighlight.shown and calls.name == name + 1)
secret.tokens, secret.threat = false, true
button.aggroHighlight:Show()
button.OnEvent(button, "UNIT_THREAT_SITUATION_UPDATE", "party1")
assert(calls.aggro == aggro and not button.aggroHighlight.shown)
secret.threat = false
local power = calls.power
altPower, secret.identity = { showOnRaid = true }, true
button.OnEvent(button, "UNIT_POWER_UPDATE", "party1")
assert(calls.power == power, "an alternate power bar tests UnitInRaid")
secret.identity = false
button.OnEvent(button, "UNIT_POWER_UPDATE", "party1")
assert(calls.power == power + 1)
altPower = nil
button.OnEvent(button, "UNIT_MAX_HEALTH_MODIFIERS_CHANGED", "party1") -- dropped
assert(#printed == 0 and #mock.errors == errors and not calls.onEvent, "every event above went through our steps")

-- A Blizzard update that fails anyway is named from the stack, not the one our
-- code called: distance calls the center icons. One that is off and still fails
-- passes the blame to its caller, and the repeated error is not sent to the
-- handler again.
broken.centerIcons = true
button.OnEvent(button, "UNIT_DISTANCE_CHECK_UPDATE", "party1")
assert(#printed == 1 and printed[1]:find("center icons (phase, summon, resurrect, other group) failed", 1, true))
assert(printed[1]:find("the center icons broke", 1, true) and #mock.errors == errors + 1)
assert(button.optionTable.displayInOtherPhase == false)
button.OnEvent(button, "UNIT_DISTANCE_CHECK_UPDATE", "party1")
assert(#printed == 2 and printed[2]:find("distance check failed", 1, true) and #mock.errors == errors + 1)
local distance, centerIcons = calls.distance, calls.centerIcons
button.OnEvent(button, "UNIT_DISTANCE_CHECK_UPDATE", "party1")
button.OnEvent(button, "UNIT_PHASE", "party1")
button.scripts.OnShow(button)
assert(calls.distance == distance and calls.centerIcons == centerIcons, "off updates are skipped")
assert(Range(false, true) == 0.5 and #printed == 2, "range fading still works")
range = { true, true }
broken.centerIcons = false

-- In combat our SetUnit skips the protected steps and moves the aura anchor
-- without the aura attributes. If that move fails, the button is not marked as
-- anchored, and after combat a forced update anchors it, even when the unit
-- went back to the one Blizzard last anchored.
registered = calls.registerEvents
local setups = calls.setup
Fire("PLAYER_REGEN_DISABLED")
mock.combat(true)
broken.aura = true
Assign(button, "party2")
assert(button.unit == "party2" and button.displayedUnit == "party2" and calls.registerEvents == registered + 1)
assert(button.privateAuraUnit == "party1" and button.auraUnit == nil, "off party1, and failed on party2")
assert(#printed == 3 and printed[3]:find("moving auras to a new unit in combat failed", 1, true))
assert(#mock.errors == errors + 1, "an expected failure skips the error handler")
Assign(button, "party1") -- back again; the move is off now and skipped
button.OnEvent(button, "GROUP_ROSTER_UPDATE") -- in combat: displays only
assert(calls.setup == setups and button.auraUnit == nil and #printed == 3)
mock.combat(false)
broken.aura = false
Fire("PLAYER_REGEN_ENABLED")
assert(button.privateAuraUnit == "party1" and button.auraUnit == "party1", "the forced update anchors a unit Blizzard thinks is done")
assert(calls.setup == setups + 1)
assert(button:GetAttribute("*type2") == "togglemenu" and not calls.healPrediction)
for name in pairs(calls) do assert(not name:find("protected in combat"), name) end
assert(not button.auraAttributesInCombat)

-- Blocked calls: printed once each, counted, and only ours.
Fire("ADDON_ACTION_BLOCKED", "ScarletUI", "Show()")
Fire("ADDON_ACTION_BLOCKED", "ScarletUI", "Show()")
Fire("ADDON_ACTION_FORBIDDEN", "OtherAddon", "Hide()")
assert(#printed == 4 and printed[4]:find("Blizzard blocked Show()", 1, true))

-- An error no display owns is printed and listed, not turned off.
button.OnEvent(button, "UNIT_AURA", "party2")
CompactUnitFrame_OnEvent = function() error("something else") end
button.OnEvent(button, "UNIT_AURA", "party2")
button.OnEvent(button, "UNIT_AURA", "party2")
assert(#printed == 5 and printed[5]:find("something else") and #mock.errors == errors + 2)

printed = {}
ScarletUI:PrintRaidFramesReport()
local text = table.concat(printed, "\n")
assert(printed[1] == "Raid frames: on.")
assert(printed[2] == "- Mode: Blizzard's party and raid frames are hidden.")
for _, display in ipairs({ "center icons", "distance check", "moving auras to a new unit in combat (failed 1x)" }) do
    assert(text:find("Off: " .. display, 1, true), display)
end
for _, display in ipairs({ "range fading", "status text", "heal prediction", "health bar color", "name" }) do
    assert(not text:find("Off: " .. display, 1, true), display)
end
assert(text:find("Blocked: Show() (2x)", 1, true) and not text:find("Hide()", 1, true))
assert(text:find("Other error (2x):", 1, true) and text:find("something else", 1, true))
assert(text:find("Group changes in combat: 2, redone after combat: 1.", 1, true))
assert(calls.onEvent == 1, "only the event no step list covers reached Blizzard's OnEvent")

-- Blizzard's OnEvent answers the nameplate cast bar CVar with its full SetUnit
-- (its check compares hideCastbar, which ours never sets). Ours drops the
-- event: raid frames have no cast bar.
CompactUnitFrame_OnEvent = function(frame, event, arg1)
    if event == "CVAR_UPDATE" and arg1 == "nameplateShowCastBars" then CompactUnitFrame_SetUnit(frame, frame.unit) end
end
button.OnEvent(button, "CVAR_UPDATE", "nameplateShowCastBars")
assert(not calls.blizzardSetUnit, "Blizzard's SetUnit never runs on our button")

-- A secret value met anyway is handled (printed, the display off) and never
-- reaches the error handler.
printed, broken.name = {}, true
errors = #mock.errors
button.OnEvent(button, "PLAYER_TARGET_CHANGED")
assert(#printed == 1 and printed[1]:find("name failed", 1, true) and printed[1]:find("secret number value", 1, true))
assert(#mock.errors == errors and button.optionTable.displayName == false)
broken.name = false
assert(not calls.blizzardHealthColor, "Blizzard's health color never ran on our button")
-- One no display owns is not handled: it still reaches the handler once.
CompactUnitFrame_OnEvent = function() error("attempt to compare local 'unit' (a secret string value)") end
button.OnEvent(button, "UNIT_AURA", "party3")
button.OnEvent(button, "UNIT_AURA", "party3")
assert(#printed == 2 and #mock.errors == errors + 1)

-- Once moving auras is off, a unit change in a later combat still takes the
-- old unit's anchor off: no private auras rather than another player's. The
-- new unit's are anchored when combat ends.
assert(button.auraUnit == "party1")
Fire("PLAYER_REGEN_DISABLED")
mock.combat(true)
Assign(button, "party3")
assert(button.unit == "party3" and button.auraUnit == nil, "no private auras from the last unit")
mock.combat(false)
Fire("PLAYER_REGEN_ENABLED")
assert(button.auraUnit == "party3" and button.privateAuraUnit == "party3")

-- A unit in a vehicle shows the vehicle. A full-update event in combat marks
-- the button for a redo when combat ends, and the redo keeps the vehicle.
vehicles.party3 = "partypet3"
button.OnEvent(button, "UNIT_ENTERED_VEHICLE", "party3")
assert(button.unit == "party3" and button.displayedUnit == "partypet3" and button:GetAttribute("unit") == "partypet3")
Fire("PLAYER_REGEN_DISABLED")
mock.combat(true)
button.OnEvent(button, "GROUP_ROSTER_UPDATE")
mock.combat(false)
Fire("PLAYER_REGEN_ENABLED")
assert(button.displayedUnit == "partypet3", "the redo after combat keeps the vehicle")
for name in pairs(calls) do assert(not name:find("protected in combat"), name) end

-- The options page: the switch first, labelled experimental, the rest locked until it is on.
local page = ScarletUI:Options().args.raidFramesSettings
assert(page and page.name == "Raid Frames" and page.type == "group")
local switch = page.args.enabled
assert(switch.type == "toggle" and switch.order == 0 and switch.name == "Raid Frames (experimental)")
assert(switch.desc:find("Replaces Blizzard's party and raid frames") and switch.desc:find("Needs a reload"))
assert(switch.desc:find("may not work in combat yet") and switch.desc:find("/sui raidframes", 1, true))
local grow = page.args.growDirection
assert(grow.type == "select" and grow.values.DOWN and grow.values.UP and grow.values.LEFT and grow.values.RIGHT)
assert(#grow.sorting == 4)
grow.set(nil, "RIGHT")
assert(settings.growDirection == "RIGHT" and party:GetAttribute("point") == "LEFT")
assert(not grow.disabled())
settings.enabled = false
assert(grow.disabled())
settings.enabled = true

-- The second switch, right under the first: it needs a reload, and is locked while the first is off.
local keep = page.args.keepBlizzard
assert(keep.type == "toggle" and keep.name == "Keep Blizzard's party and raid frames")
assert(keep.order > switch.order and keep.order < grow.order and keep.desc:find("Needs a reload"))
reloads = 0
keep.set(nil, true)
assert(settings.keepBlizzard == true and keep.get() == true and reloads == 1)
assert(not keep.disabled())
settings.enabled = false
assert(keep.disabled())
settings.enabled = true

-- Move shows the anchor; combat locks it.
assert(page.args.move.name() == "Move" and not page.args.move.disabled())
page.args.move.func()
assert(ScarletUIRaidFramesAnchor.mouse == true and page.args.move.name() == "Lock")
Fire("PLAYER_REGEN_DISABLED") -- fires just before lockdown starts
assert(ScarletUIRaidFramesAnchor.mouse == false and not ScarletUI:RaidFramesUnlocked())
settings.x, settings.y = 10, 20
page.args.resetPosition.func()
assert(settings.x == nil and ScarletUIRaidFramesAnchor.points[1][1] == "TOPLEFT")
-- The starting spot holds a party beside Blizzard's frames, not a full raid: the description says to Move it.
assert(page.args.resetPosition.desc:find("A full raid is too wide for that spot", 1, true))
assert(page.args.resetPosition.desc:find("use Move", 1, true))

-- Blizzard's frames kept, the default, in a new session: the module never
-- calls a Blizzard frame, SetParent included, and ours start right of where
-- Blizzard's party and raid frames sit (left of x = 720 by default and in
-- ScarletUI's Edit Mode layouts).
local calledBefore = #blizzardCalls
dofile("Modules/RaidFrames.lua")
settings = ScarletUI.db.global.raidFrames
assert(settings.keepBlizzard == true)
settings.enabled = true
printed = {}
ScarletUI:SetupRaidFrames()
assert(ScarletUI:RaidFramesReady() and #printed == 0)
assert(#blizzardCalls == calledBefore, "with Blizzard's frames kept, nothing calls them")
local start = ScarletUIRaidFramesAnchor.points[1]
assert(start[1] == "TOPLEFT" and start[2] == UIParent and start[3] == "TOPLEFT" and start[4] >= 720, "ours start right of Blizzard's")
ScarletUI:PrintRaidFramesReport()
assert(printed[1] == "Raid frames: on.")
assert(printed[2] == "- Mode: side by side, Blizzard's party and raid frames are kept.")
-- A client without the curve and heal calculator APIs: one line, those
-- displays stay off, and a unit with every value secret still raises nothing.
dofile("Modules/RaidFrames.lua")
ScarletUI.db.global.raidFrames.enabled = true
C_CurveUtil, CreateUnitHealPredictionCalculator = nil, nil
printed, errors = {}, #mock.errors
ScarletUI:SetupRaidFrames()
assert(ScarletUI:RaidFramesReady() and #printed == 1, printed[2])
assert(printed[1] == "Raid frames: this client lacks what range fading, status text, heal prediction and absorbs need; off.")
local plain = ScarletUIPartyHeader:GetAttribute("child1")
assert(#BarsOf(plain) == 0 and not plain.overAbsorbGlow.shown and not plain.myHealPrediction.shown)
assert(plain.optionTable.displayStatusText == false and plain.optionTable.displayHealPrediction == false)
for _, key in ipairs({ "values", "identity", "comparison", "threat", "healthMax" }) do secret[key] = true end
Assign(plain, "party1")
plain.OnEvent(plain, "UNIT_HEALTH", "party1")
plain.OnEvent(plain, "UNIT_IN_RANGE_UPDATE", "party1")
plain.OnUpdate(plain, 0.1)
assert(#printed == 1 and #mock.errors == errors and plain.alpha ~= SECRET)
printed = {}
ScarletUI:PrintRaidFramesReport()
assert(table.concat(printed, "\n"):find("Off: status text (not supported). This client lacks the API.", 1, true))
print("PASS: raid frames")

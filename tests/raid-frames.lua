-- Run from the addon root: lua tests/raid-frames.lua
-- The experimental Forever raid frames (Modules/RaidFrames.lua): the header
-- attributes per grow direction, Anchor Corner, the only writes to
-- Blizzard's frames, and how a failing Blizzard update is reported and
-- turned off. On tests/mock.lua; the buttons are protected, as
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
ScarletUI.CVarExists, ScarletUI.BitfieldCVarWords = function() return false end, function() end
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
-- The header's own scripts, as the template's: an attribute change (not
-- _ignore) or showing updates it. Its OnAttributeChanged runs securely
-- whoever set the attribute; OnShow takes the caller's taint.
mock.templates.SecureGroupHeaderTemplate = function(frame)
    frame.shown = false
    -- OnShow runs only when the header becomes visible: not under a hidden UIParent (Alt-Z).
    frame.scripts.OnShow = function(self) if self:IsVisible() then SecureGroupHeader_Update(self) end end
    frame.scripts.OnAttributeChanged = function(self, name)
        if name ~= "_ignore" and not self:GetAttribute("_ignore") and self:IsVisible() then SecureGroupHeader_Update(self) end
    end
    frame.secureScripts = { OnShow = frame.scripts.OnShow, OnAttributeChanged = frame.scripts.OnAttributeChanged }
end
-- The pet header's scripts are the same (SecureGroupHeaders.xml:29); its
-- update lists the members' pets (HeaderUnits).
mock.templates.SecureGroupPetHeaderTemplate = function(frame)
    mock.templates.SecureGroupHeaderTemplate(frame)
    frame.pets = true
end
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
    frame.centerStatusIcon = mock.Frame("Button", nil, frame)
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
    -- ContainerPrivateAuraBehaviorMixin's, as Blizzard's: the button itself is the container.
    for key, value in pairs(ContainerPrivateAuraBehaviorMixin) do frame[key] = value end
end
-- The group: which header lists whom ("raid", "party" or nil). roles: each
-- unit's group role (nil: none). A raid unit's group is its number's, 5 a group.
local groupKind, roster, roles = nil, { raid = {}, party = {} }, {}
-- A unit's group role: Blizzard's setup reads it (the power bar), so ours lays a button out again when it changes.
UnitGroupRolesAssigned = function(unit) return roles[unit] or "NONE" end
-- GetNumGroupMembers, as WoW's: the raid's or the party's members (0 alone).
-- The roster can have gaps. memberCounts: how often it was called.
local memberCounts = 0
GetNumGroupMembers = function()
    memberCounts = memberCounts + 1
    local n = 0
    for _ in pairs(groupKind == "raid" and roster.raid or groupKind and roster.party or {}) do n = n + 1 end
    return n
end
IsInRaid = function() return groupKind == "raid" end
-- instanceGroup: the group is an instance one (LE_PARTY_CATEGORY_INSTANCE).
local instanceGroup
LE_PARTY_CATEGORY_INSTANCE = 2
IsInGroup = function(category)
    if category == LE_PARTY_CATEGORY_INSTANCE then return groupKind ~= nil and instanceGroup or false end
    return groupKind ~= nil
end
local function Number(unit) return tonumber(unit:match("%d+")) or -1 end
-- As Blizzard's: groupFilter keeps a raid group's members; groupBy
-- ASSIGNEDROLE orders them by groupingOrder, unknown roles last, then by unit
-- number, the player (no number) first (sortOnGroupWithIDs), or by name with
-- sortMethod NAME (sortOnGroupWithNames, sortOnNames). GROUP keeps the
-- roster's order, so a test can swap two units. names: each unit's name.
local names = setmetatable({}, { __index = function(_, unit) return unit end })
-- Who has a pet (owner unit -> true): a pet header lists their pets
-- (SecureGroupPetHeader_Update, SecureGroupHeaders.lua:537), the player's as "pet".
local hasPet = {}
local function PetOf(unit) return unit == "player" and "pet" or (unit:gsub("(%a+)(%d+)", "%1pet%2")) end
local function HeaderUnits(header)
    local units
    if groupKind == "raid" and header:GetAttribute("showRaid") then
        units = roster.raid
    elseif groupKind and groupKind ~= "raid" and header:GetAttribute("showParty") then
        units = roster.party
    else
        return {}
    end
    if header.pets then
        local list = {}
        for _, unit in ipairs(units) do if hasPet[unit] then list[#list + 1] = PetOf(unit) end end
        units = list
    end
    local filter, list = header:GetAttribute("groupFilter"), {}
    for _, unit in ipairs(units) do
        if not filter or groupKind ~= "raid" or tostring(math.ceil(Number(unit) / 5)) == filter then list[#list + 1] = unit end
    end
    local byName = header:GetAttribute("sortMethod") == "NAME"
    local function Tie(a, b)
        if byName then return names[a] < names[b] end
        return Number(a) < Number(b)
    end
    if header:GetAttribute("groupBy") == "ASSIGNEDROLE" then
        local rank, n = {}, 0
        for role in header:GetAttribute("groupingOrder"):gmatch("[^,]+") do n = n + 1; rank[role] = n end
        table.sort(list, function(a, b)
            local ra, rb = rank[roles[a]] or n + 1, rank[roles[b]] or n + 1
            if ra ~= rb then return ra < rb end
            return Tie(a, b)
        end)
    elseif byName then
        table.sort(list, Tie)
    end
    return list
end
-- As Blizzard's configureChildren: makes the buttons it needs, then anchors,
-- gives a unit to and shows each listed one, and hides the rest. The likely
-- cause of v1.21.3's block (ADDON_ACTION_BLOCKED ScarletUIRaidHeaderUnitButton1:SetPoint()
-- from the state driver's tick, in combat), modelled: a button made in a
-- tainted run is stored tainted (as the child attribute), and a later run
-- reads it just before its first protected call, which taints that run.
SecureGroupHeader_Update = function(header)
    header.updates = (header.updates or 0) + 1
    local units, start = HeaderUnits(header), header:GetAttribute("startingIndex") or 1
    -- An empty roster counts 1 - start buttons: more than a column needs columnAnchorPoint.
    local shown, perColumn = #units - (start - 1), header:GetAttribute("unitsPerColumn")
    assert(not (perColumn and shown > perColumn) or header:GetAttribute("columnAnchorPoint"),
        "SecureGroupHeaders.lua:79: attempt to index local 'point' (a nil value)")
    shown = math.min(shown, (perColumn or shown) * (header:GetAttribute("maxColumns") or 1))
    for i = 1, math.max(1, shown) do
        if not header:GetAttribute("child" .. i) then
            local child = CreateFrame("Button", header.name .. "UnitButton" .. i, header, header:GetAttribute("template"))
            child.storedTainted = not mock.isSecure()
            header.attributes["child" .. i] = child
        end
    end
    local previous = header
    for i = 1, shown do
        local child = header:GetAttribute("child" .. i)
        if child.storedTainted then mock.taint() end
        child:SetPoint(header:GetAttribute("point") or "TOP", previous)
        child:SetAttribute("unit", units[start - 1 + i])
        child:Show()
        previous = child
    end
    local i = math.max(shown, 0) + 1
    while header:GetAttribute("child" .. i) do
        local child = header:GetAttribute("child" .. i)
        child:Hide()
        child:ClearAllPoints()
        child:SetAttribute("unit", nil)
        i = i + 1
    end
    -- It fits its buttons: a line of unitsPerColumn along point, more lines
    -- along columnAnchorPoint; 0.1 (minWidth, minHeight) showing none.
    local width, height = 0.1, 0.1
    if shown > 0 then
        local child, line = header:GetAttribute("child1"), math.min(shown, perColumn or shown)
        local lines = math.ceil(shown / line)
        if (header:GetAttribute("point") or "TOP"):find("LEFT") or (header:GetAttribute("point") or ""):find("RIGHT") then
            width, height = line * child:GetWidth(), lines * child:GetHeight()
        else
            width, height = lines * child:GetWidth(), line * child:GetHeight()
        end
    end
    local changed = width ~= header:GetWidth() or height ~= header:GetHeight()
    header:SetSize(width, height)
    if changed and header.scripts.OnSizeChanged then header.scripts.OnSizeChanged(header, width, height) end
end
-- The header's secure code gives a button its unit, in combat too. Showing
-- it is the header's too: ours never shows or hides a button (FullUpdate).
local function Assign(button, unit)
    button.attributes.unit = unit
    button.scripts.OnAttributeChanged(button, "unit", unit)
    mock.wait(0) -- its update comes in the next frames (SetUnit queues it)
end
-- The state driver: it resolves a driver at once, and again on each tick,
-- securely (its OnAttributeChanged and OnUpdate), showing or hiding the frame
-- and setting statehidden, which updates a shown header.
-- partyConditionFails: the client's [group:party] false in a party, as in
-- the reports of 2026-12-16 and 2026-12-17 (why is unknown).
local drivers, partyConditionFails = {}, false
local function Resolve(frame, values)
    for clause in values:gmatch("[^;]+") do
        local group, action = clause:match("^%s*%[group:(%a+)%]%s*(%a+)")
        if not group then action = clause:match("^%s*(%a+)") end
        if not group or group == "raid" and groupKind == "raid" or group == "party" and groupKind and not partyConditionFails then
            if action == "show" then frame:Show() else frame:Hide() end
            frame:SetAttribute("statehidden", action ~= "show" or nil)
            return
        end
    end
end
RegisterAttributeDriver = function(frame, attribute, values)
    frame.drivers = { [attribute] = values }
    drivers[frame] = values
    mock.secure(Resolve, frame, values)
end
local function Tick()
    for frame, values in pairs(drivers) do mock.secure(Resolve, frame, values) end
end
-- A header shows a player: shown, its first button shown with a unit. An
-- empty header may be shown: it lists nobody outside its group kind.
local function Lists(header)
    local button = header:GetAttribute("child1")
    return header:IsVisible() and button ~= nil and button:IsShown() and button:GetAttribute("unit") ~= nil
end
C_XMLUtil = { GetTemplateInfo = function(name) return { name = name } end }

-- Blizzard's frames record every method call but reads (Get*), which return
-- what Edit Mode set on them (looks); nothing may write their fields.
-- CompactRaidFrameManager, the relative frame of Edit Mode's default points,
-- is 20 by 200 with its bottom left at 0, 400.
local blizzardCalls = {}
local manager = { GetRect = function() return 0, 400, 20, 200 end, GetEffectiveScale = function() return 1 end }
local looks = {
    PartyFrame = { GetScale = 1, GetAlpha = 1, GetPoint = { "TOPLEFT", manager, "TOPRIGHT", 30, -170 }, GetFrameStrata = "LOW" },
    CompactRaidFrameContainer = { GetScale = 1, GetAlpha = 1, GetPoint = { "TOPLEFT", manager, "TOPRIGHT", 30, -150 },
        GetFrameStrata = "HIGH" },
}
local function Blizzard(name)
    return setmetatable({}, {
        __index = function(_, method)
            if method == "GetEffectiveScale" then return function() return looks[name].GetScale end end
            if method:find("^Get") then
                return function()
                    local value = looks[name][method]
                    if type(value) == "table" then return unpack(value) end
                    return value
                end
            end
            return function(_, ...) blizzardCalls[#blizzardCalls + 1] = { name .. ":" .. method, ... } end
        end,
        __newindex = function(_, key) error("wrote " .. name .. "." .. key) end,
    })
end
PartyFrame, CompactRaidFrameContainer = Blizzard("PartyFrame"), Blizzard("CompactRaidFrameContainer")
-- Edit Mode's settings, by Forever's enum values. A setting not in editMode
-- reads 0, as every one does before Edit Mode has loaded its layouts.
Enum.EditModeSystem = { UnitFrame = 3 }
Enum.EditModeUnitFrameSystemIndices = { Party = 4, Raid = 5 }
Enum.EditModeUnitFrameSetting = { UseHorizontalGroups = 6, ViewRaidSize = 9, DisplayBorder = 12, RaidGroupDisplayType = 13,
    SortPlayersBy = 14, RowSize = 15 }
Enum.ViewRaidSize = { Ten = 0, TwentyFive = 1, Forty = 2 }
Enum.RaidGroupDisplayType = { SeparateGroupsVertical = 0, SeparateGroupsHorizontal = 1, CombineGroupsVertical = 2,
    CombineGroupsHorizontal = 3 }
Enum.SortPlayersBy = { Role = 0, Group = 1, Alphabetical = 2 }
local editMode = { [4] = {}, [5] = {} }
local function SetEditMode(system, setting, value)
    editMode[Enum.EditModeUnitFrameSystemIndices[system]][Enum.EditModeUnitFrameSetting[setting]] = value
end
-- Edit Mode's window: shown exactly while Edit Mode is open (ShowUIPanel and
-- HideUIPanel from Blizzard's code), hidden at login.
EditModeManagerFrame = mock.Frame("Frame", "EditModeManagerFrame", UIParent)
EditModeManagerFrame.shown = false
EditModeManagerFrame.Border = mock.Frame("Frame", nil, EditModeManagerFrame) -- out of the window's layout
EditModeManagerFrame.GetSettingValue = function(_, system, index, setting)
    assert(system == Enum.EditModeSystem.UnitFrame)
    return editMode[index][setting] or 0
end
EditModeManagerFrame.IsEditModeActive = function(self) return self.editModeActive end
-- Edit Mode's EditMode.Enter and EditMode.Exit callbacks, through EventRegistry.
local editModeCallbacks = {}
EventRegistry = { RegisterCallback = function(_, event, fn, owner) editModeCallbacks[#editModeCallbacks + 1] = { event, fn, owner } end }
local function EditModeCallbacks(event)
    for _, entry in ipairs(editModeCallbacks) do if entry[1] == event then entry[2](entry[3]) end end
end
-- As Blizzard's: the window's OnShow enters Edit Mode and fires the callback last; its OnHide exits.
local function EnterEditMode()
    EditModeManagerFrame:Show()
    EditModeManagerFrame.editModeActive = true
    EditModeCallbacks("EditMode.Enter")
end
local function ExitEditMode()
    EditModeManagerFrame:Hide()
    EditModeManagerFrame.editModeActive = false -- as Blizzard's ExitEditMode, before the callback
    EditModeCallbacks("EditMode.Exit")
end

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
-- gone: units that are missing for a moment (a loading screen, a roster change).
local gone = {}
UnitExists = function(unit) return unit ~= nil and not gone[unit] end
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
-- Blizzard's pets' (CompactUnitFrame.lua:1997, Mainline CompactUnitFrameOptions.lua:44): no status text.
DefaultCompactMiniFrameOptions = {
    displayHealPrediction = true, displayName = true, fadeOutOfRange = true, displaySelectionHighlight = true,
    displayAggroHighlight = true,
}
DefaultCompactMiniFrameSetup = function(frame)
    Protected("miniSetup"); Count("miniSetup"); assert(frame.groupType); frame:SetSize(102, 20)
    frame.optionTable = DefaultCompactMiniFrameOptions
end
PARTY, GROUP_NUMBER = "Party", "Group %d"
local clock = 0
debugprofilestop = function() clock = clock + 7 return clock end
-- As Blizzard's, it ends by re-anchoring the private auras (CompactUnitFrame.lua:1984).
DefaultCompactUnitFrameSetup = function(frame)
    Protected("setup"); Count("setup"); assert(frame.groupType); frame:SetSize(102, 40)
    frame.debuffAuraSize, frame.debuffBorderScale = 11, 1
    frame:UpdatePrivateAuras(true)
end
-- Private auras, as Blizzard's: CompactUnitFrame.lua's container mixin uses
-- the button as the container, and Blizzard_PrivateAurasUI puts its own
-- OnAttributeChanged script on the container, refusing (assertsafe: reported,
-- the rest goes on) one that already has a script, and clears it when the
-- anchor is removed.
local anchors, anchorIDs = {}, 0 -- id -> { unit, container }
C_UnitAuras = {
    AddPrivateAuraAnchor = function(args)
        if broken.aura then error("the aura anchor broke") end
        local container = args.parent
        assert(args.isContainer and container:GetAttribute("max-debuffs"), "the container has its settings")
        anchorIDs = anchorIDs + 1
        anchors[anchorIDs] = { args.unitToken, container }
        if container:GetScript("OnAttributeChanged") ~= nil then
            geterrorhandler()("Container frame already has an OnAttributeChanged script")
        else
            container:SetScript("OnAttributeChanged", function() end)
        end
        return anchorIDs
    end,
    RemovePrivateAuraAnchor = function(id)
        local container = anchors[id][2]
        anchors[id] = nil
        if container:GetScript("OnAttributeChanged") == nil then
            geterrorhandler()("Container frame does not have an OnAttributeChanged script")
        else
            container:SetScript("OnAttributeChanged", nil)
        end
    end,
}
-- The unit a button's private auras show, and their container.
local function AuraUnit(button)
    for _, anchor in pairs(anchors) do
        if anchor[2] == button or anchor[2].parent == button then return anchor[1], anchor[2] end
    end
end
ContainerPrivateAuraBehaviorMixin = {
    GetDebuffAuraSize = function(self) return self.debuffAuraSize or 11 end,
    GetDebuffBorderScale = function(self) return self.debuffBorderScale or 1 end,
    SetPrivateAuraAnchorSettings = function(self)
        self:SetAttribute("max-debuffs", 5)
        self:SetAttribute("debuff-size", self:GetDebuffAuraSize())
        self:SetAttribute("group-type", self.groupType)
    end,
    UpdatePrivateAuras = function(self, force)
        local unit = self.displayedUnit
        if unit == self.privateAuraUnit and not force then return end
        self.privateAuraUnit = unit
        if self.anchorID then C_UnitAuras.RemovePrivateAuraAnchor(self.anchorID); self.anchorID = nil end
        if unit then
            self:SetPrivateAuraAnchorSettings()
            self.anchorID = C_UnitAuras.AddPrivateAuraAnchor({ unitToken = unit, parent = self, isContainer = true })
        end
    end,
}
CompactUnitFrame_SetUnit = function() Count("blizzardSetUnit"); error("Blizzard's SetUnit ran on our button") end
CompactUnitFrame_SetUpdateAllEvent = function(frame, event) frame.updateAllEvent = event end
-- As Blizzard's (CompactUnitFrame.lua:323, :332): its OnEvent, and UNIT_PET
-- for the button's own unit among its unit events.
CompactUnitFrame_UpdateUnitEvents = function(frame) frame:RegisterUnitEvent("UNIT_PET", frame.unit) end
CompactUnitFrame_RegisterEvents = function(frame)
    Count("registerEvents")
    frame:SetScript("OnEvent", frame.OnEvent)
    CompactUnitFrame_UpdateUnitEvents(frame)
end
CompactUnitFrame_UnregisterEvents = function() Count("unregisterEvents") end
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
-- As Blizzard's: Show or Hide by UnitExists. Ours never runs it (FullUpdate).
CompactUnitFrame_UpdateVisible = function(frame) frame:SetShown(UnitExists(frame.unit)) end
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
    -- Edit Mode's sample icon, on any frame, whatever the unit's real state.
    if EditModeManagerFrame.editModeActive then frame.editModeStatus = "InOtherPhase" return frame.centerStatusIcon:Show() end
    frame.centerStatusIcon:Hide()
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
    -- The redo after combat runs a few ms per frame: let those frames pass.
    if event == "PLAYER_REGEN_ENABLED" then mock.wait(0) end
end

-- Our timed functions (ScarletUI:Timed, ScarletUI:Spread's slices), counted
-- by name for mock.measure and still timed by /sui perf.
local realTimed = ScarletUI.Timed
ScarletUI.Timed = function(self, name, fn)
    local timed = realTimed(self, name, fn)
    return function(...)
        mock.count(name)
        return timed(...)
    end
end
dofile("Modules/RaidFrames.lua")
local settings = ScarletUI.db.global.raidFrames
local ORIGINAL = ScarletUI.originalUIDefaults.global.raidFrames
assert(settings.enabled == false and settings.groupRoles == false and settings.smallRaidVertical == false)
assert(settings.anchorCorner == "BOTTOMRIGHT" and ORIGINAL.anchorCorner == "BOTTOMRIGHT")
assert(ORIGINAL.enabled == false and ORIGINAL.smallRaidVertical == false and ORIGINAL.groupRoles == false)
for _, key in ipairs({ "reverse", "stackFromBottom", "smallRaidCorner", "keepBlizzard" }) do
    assert(settings[key] == nil and ORIGINAL[key] == nil, key)
end

-- The header attributes per fill direction, flush as Blizzard's: the side a
-- button joins the last one on, the side columns (or rows) go, where the
-- layout starts (the first group's corner in the groups' box, with Anchor
-- Corner's default), and a raid group's corner on the one before. Blizzard's
-- flow container starts a new line for each group: vertical groups stand
-- side by side, horizontal ones stack down.
local TITLE = 14 -- Blizzard's group title, above each group (CompactRaidGroup.lua:95)
local EXPECTED = {
    DOWN = { "TOP", "LEFT", "TOPLEFT", "TOPRIGHT" },
    RIGHT = { "LEFT", "TOP", "TOPLEFT", "BOTTOMLEFT" },
}

-- Switch off: nothing is made and Blizzard's frames are untouched.
ScarletUI:SetupRaidFrames()
assert(created == 0 and #blizzardCalls == 0 and not ScarletUI:RaidFramesReady())
assert(not ScarletUI.eventHandlers.ADDON_ACTION_BLOCKED)
ScarletUI:ApplyRaidFrameLayout() -- no headers: nothing to do

-- A name the live build lacks: one line, and still nothing touched.
settings.enabled = true
local updateInVehicle = CompactUnitFrame_UpdateInVehicle
CompactUnitFrame_UpdateInVehicle = nil
C_XMLUtil.GetTemplateInfo = function(name) if name == "SecureGroupHeaderTemplate" then return {} end end
ScarletUI:SetupRaidFrames()
assert(#printed == 1 and printed[1]:find("CompactUnitFrame_UpdateInVehicle, CompactRaidGroupUnitFrameTemplate", 1, true))
assert(printed[1]:find("unchanged"))
assert(created == 0 and #blizzardCalls == 0 and not ScarletUI:RaidFramesReady())
ScarletUI:PrintRaidFramesReport()
assert(printed[2]:find("lacks CompactUnitFrame_UpdateInVehicle"))
CompactUnitFrame_UpdateInVehicle = updateInVehicle
C_XMLUtil.GetTemplateInfo = function(name) return { name = name } end

-- Edit Mode as loaded: combined groups, vertical, five a column, by group;
-- the party vertical, by group.
local DISPLAY, SORT = Enum.RaidGroupDisplayType, Enum.SortPlayersBy
SetEditMode("Raid", "RaidGroupDisplayType", DISPLAY.CombineGroupsVertical)
SetEditMode("Raid", "SortPlayersBy", SORT.Group)
SetEditMode("Raid", "RowSize", 5)
SetEditMode("Party", "SortPlayersBy", SORT.Group)

-- Switch on: two headers and every button made out of combat, then only the
-- two reparents, each to a frame of ours on Edit Mode's window.
printed = {}
ScarletUI:SetupRaidFrames()
assert(ScarletUI:RaidFramesReady() and #printed == 0)
local party, raid = ScarletUIPartyHeader, ScarletUIRaidHeader
assert(party.template == "SecureGroupHeaderTemplate" and party:GetAttribute("template") == "CompactRaidGroupUnitFrameTemplate")
assert(party:GetAttribute("showParty") and party:GetAttribute("showPlayer") and not party:GetAttribute("showRaid"))
assert(raid:GetAttribute("showRaid") and raid:GetAttribute("groupBy") == "GROUP" and raid:GetAttribute("maxColumns") == 8)
assert(raid:GetAttribute("unitsPerColumn") == 5 and raid:GetAttribute("sortMethod") == nil)
assert(party:GetAttribute("child5") and not party:GetAttribute("child6") and raid:GetAttribute("child40"))
assert(party:GetAttribute("startingIndex") == 1 and raid:GetAttribute("startingIndex") == 1)
assert(party.drivers["state-visibility"] == "[group:raid] hide; show")
assert(raid.drivers["state-visibility"] == "show")
local button = party:GetAttribute("child2")
assert(button.groupType == CompactRaidGroupTypeEnum.Party and raid:GetAttribute("child1").groupType == CompactRaidGroupTypeEnum.Raid)
assert(button.clicks[1] == "AnyUp" and button:GetAttribute("*type1") == "target" and button:GetAttribute("*type2") == "togglemenu")
assert(button.updateAllEvent == "GROUP_ROSTER_UPDATE" and calls.setup == 85, "5 party, 40 raid, 5 for each raid group")
assert(calls.miniSetup == 45, "5 party pets, 40 raid pets: Blizzard's mini frame setup")
-- The raid groups for separate groups: five buttons each, listing nobody with combined groups.
assert(raid:GetAttribute("groupingOrder") == "1,2,3,4,5,6,7,8" and party:GetAttribute("groupBy") == nil)
local groups = {}
for k = 1, 8 do
    local group = _G["ScarletUIRaidGroup" .. k]
    groups[k] = group
    assert(group:GetAttribute("groupFilter") == tostring(k) and group:GetAttribute("groupBy") == nil, k)
    assert(group:GetAttribute("sortMethod") == nil and group:GetAttribute("maxColumns") == 1)
    assert(group:GetAttribute("child5") and not group:GetAttribute("child6") and group:GetAttribute("startingIndex") == 1)
    assert(group:GetAttribute("child1").groupType == CompactRaidGroupTypeEnum.Raid and not group:GetAttribute("showRaid"))
    assert(group.drivers["state-visibility"] == "show")
end
assert(button.optionTable ~= DefaultCompactUnitFrameOptions and button.optionTable.displayHealPrediction == true)
assert(#blizzardCalls == 2, "only the two reparents touch Blizzard's frames")
-- The holders stay shown, on Edit Mode's window's Border (out of the window's
-- layout, which reads every child's fields), each in its frame's own strata
-- and with no field set: Blizzard's frames show only while Edit Mode is open,
-- shown and hidden by Blizzard's code.
local holders = {}
for i, name in ipairs({ "PartyFrame:SetParent", "CompactRaidFrameContainer:SetParent" }) do
    local holder = blizzardCalls[i][2]
    holders[i] = holder
    assert(blizzardCalls[i][1] == name and holder.shown and holder.parent == EditModeManagerFrame.Border, name)
    assert(holder.ignoreInLayout == nil and not holder:IsVisible(), name)
end
assert(holders[1] ~= holders[2] and holders[1].strata == "LOW" and holders[2].strata == "HIGH")
ScarletUI:SetupRaidFrames() -- once per session
assert(#blizzardCalls == 2 and calls.setup == 85)

-- Ours sit where Edit Mode puts Blizzard's, from
-- each frame's point, worked out on UIParent (Edit Mode's default: 30 right
-- of CompactRaidFrameManager's top right, which is at 20, 600), never
-- anchored to a Blizzard frame. A header that sizes itself (the party, the
-- raid with combined groups) takes Blizzard's point on the holder, which
-- takes it on UIParent. Edit Mode's Frame Size and Opacity are the scale and
-- alpha of Blizzard's frames: ours copy them.
local function HolderAt(header, x, y, point)
    point = point or "TOPLEFT"
    local on = header.points[1]
    local holder = on[2]
    assert(#header.points == 1 and holder.parent == UIParent and ScarletUIRaidFramesAnchor == nil)
    assert(on[1] == point and on[3] == point, header.name .. " on " .. on[1])
    local at = holder.points[1]
    assert(at[1] == point and at[2] == UIParent and at[3] == "BOTTOMLEFT", header.name)
    assert(math.abs(at[4] - x) < 1e-9 and math.abs(at[5] - y) < 1e-9, header.name .. " at " .. at[4] .. ", " .. at[5])
    return holder
end
-- A frame's rect (left, bottom, right, top) on UIParent, or on `root`, from
-- its one point, in its scale, as the client lays it out.
local function Rect(frame, root)
    local s = frame.scale or 1
    local width, height = frame:GetWidth() * s, frame:GetHeight() * s
    if frame == (root or UIParent) then return 0, 0, width, height end
    local function Fraction(point)
        return point:find("LEFT") and 0 or point:find("RIGHT") and 1 or 0.5,
            point:find("BOTTOM") and 0 or point:find("TOP") and 1 or 0.5
    end
    local on = frame.points[1]
    assert(#frame.points == 1, frame.name)
    local l, b, r, t = Rect(on[2], root)
    local fx, fy = Fraction(on[3])
    local x, y = l + fx * (r - l) + (on[4] or 0) * s, b + fy * (t - b) + (on[5] or 0) * s
    fx, fy = Fraction(on[1])
    return x - fx * width, y - fy * height, x - fx * width + width, y - fy * height + height
end
HolderAt(party, 50, 430)
HolderAt(raid, 50, 450)
-- The party below its title and right of PartyFrame's padding (PartyFrame.lua:124);
-- Blizzard's combined raid has no title.
assert(party.points[1][4] == 2 and party.points[1][5] == -TITLE and raid.points[1][4] == nil)
assert(party.scale == 1 and party.alpha == 1)
looks.CompactRaidFrameContainer.GetScale, looks.CompactRaidFrameContainer.GetAlpha = 1.2, 0.6
ScarletUI:ApplyRaidFrameLayout()
HolderAt(raid, 20 + 30 * 1.2, 600 - 150 * 1.2) -- the offsets are in the frame's scale, as Edit Mode sets them
assert(raid.scale == 1.2 and raid.alpha == 0.6 and groups[3].scale == 1.2 and party.scale == 1)
looks.CompactRaidFrameContainer.GetScale, looks.CompactRaidFrameContainer.GetAlpha = 1, 1
-- A relative frame we can't measure (none here) counts as UIParent.
looks.PartyFrame.GetPoint = { "TOPLEFT", nil, "TOPLEFT", 10, -20 }
UIParent.width, UIParent.height = 1000, 700
ScarletUI:ApplyRaidFrameLayout()
HolderAt(party, 10, 680)
UIParent.width, UIParent.height = nil, nil
looks.PartyFrame.GetPoint = { "TOPLEFT", manager, "TOPRIGHT", 30, -170 }

-- Edit Mode open: Blizzard's party and raid frames show as in the base UI,
-- their Edit Mode selection (a child of each) with them, so they can be
-- selected, dragged and set up there; ours hide by their drivers. Closed:
-- Blizzard's hide with Edit Mode's window, ours show again, placed from the
-- point Edit Mode saved. Nothing calls Blizzard's frames but reads.
local PARTY_SHOWN, RAID_SHOWN = "[group:raid] hide; show", "show"
local function Ours(drivers)
    for _, header in ipairs({ party, raid, unpack(groups) }) do
        local expected = drivers == "hide" and "hide" or header == party and PARTY_SHOWN or RAID_SHOWN
        if header.drivers["state-visibility"] ~= expected then return false end
    end
    return true
end
local editCalls = {} -- this party's updates don't count in the checks below
for name, count in pairs(calls) do editCalls[name] = count end
-- One unit only: the checks below use the party's second button.
groupKind, roster.party = "party", { "player" }
Tick()
local calledBefore, errors = #blizzardCalls, #mock.errors
assert(party.shown and not holders[1]:IsVisible() and not holders[2]:IsVisible())
EnterEditMode()
assert(holders[1]:IsVisible() and holders[2]:IsVisible(), "Blizzard's party and raid systems can be selected")
assert(Ours("hide") and not party.shown and not raid.shown and not groups[1].shown, "ours out of the way")
Tick()
assert(not party.shown, "the drivers keep ours hidden")
-- A drag of Blizzard's party frame, saved: Edit Mode stays open.
looks.PartyFrame.GetPoint = { "TOPLEFT", manager, "TOPRIGHT", 130, -70 }
Fire("EDIT_MODE_LAYOUTS_UPDATED")
mock.wait(0)
assert(not party.shown and holders[1]:IsVisible())
ExitEditMode()
assert(not holders[1]:IsVisible() and not holders[2]:IsVisible(), "Blizzard's hidden again")
assert(Ours("group") and party.shown and not Lists(raid))
mock.wait(0)
HolderAt(party, 150, 530)
-- Combat starting with Edit Mode open: ours show before the lockdown and stay
-- through it; when Edit Mode closes in combat Blizzard's hide (Blizzard's
-- code), and the layout waits for combat to end.
EnterEditMode()
looks.PartyFrame.GetPoint = { "TOPLEFT", manager, "TOPRIGHT", 30, -170 }
Fire("PLAYER_REGEN_DISABLED")
assert(Ours("group") and party.shown, "ours back before the lockdown")
mock.combat(true)
Tick()
assert(party.shown and holders[1]:IsVisible())
ExitEditMode()
mock.wait(0)
assert(party.shown and not holders[1]:IsVisible())
HolderAt(party, 150, 530) -- not in combat
mock.combat(false)
Fire("PLAYER_REGEN_ENABLED")
assert(Ours("group") and party.shown)
HolderAt(party, 50, 430)
-- Combat that ends with Edit Mode still open: ours hide again.
EnterEditMode()
Fire("PLAYER_REGEN_DISABLED")
mock.combat(true)
mock.combat(false)
Fire("PLAYER_REGEN_ENABLED")
assert(Ours("hide") and not party.shown)
ExitEditMode()
mock.wait(0)
assert(Ours("group") and party.shown)
assert(#blizzardCalls == calledBefore, "nothing calls Blizzard's frames but reads")
assert(#mock.errors == errors, tostring(mock.errors[#mock.errors]))
groupKind, roster.party = nil, {}
Tick()
for name in pairs(calls) do calls[name] = editCalls[name] end
local page = ScarletUI:Options().args.raidFramesSettings
settings.anchorCorner = "TOPLEFT" -- these checks expect Top Left; the default is Bottom Right

-- Edit Mode picks vertical or horizontal. Combined groups: the raid header;
-- the party: Horizontal Groups.
local function Check(header, e, corner, at, what)
    assert(header:GetAttribute("point") == e[1] and header:GetAttribute("columnAnchorPoint") == e[2], what)
    assert(header:GetAttribute("xOffset") == nil and header:GetAttribute("columnSpacing") == nil, "flush, as Blizzard's")
    local point = header.points[1]
    assert(#header.points == 1 and point[1] == corner and point[3] == at and header:GetAttribute("_ignore") == nil, what)
    return point
end
for _, case in ipairs({ { false, "DOWN" }, { true, "RIGHT" } }) do
    local horizontal, direction = case[1], case[2]
    SetEditMode("Raid", "RaidGroupDisplayType", horizontal and DISPLAY.CombineGroupsHorizontal or DISPLAY.CombineGroupsVertical)
    SetEditMode("Party", "UseHorizontalGroups", horizontal and 1 or 0)
    button.points = { { "TOP" } }
    ScarletUI:ApplyRaidFrameLayout()
    -- On Blizzard's point: the header grows from the spot Blizzard's would.
    Check(party, EXPECTED[direction], "TOPLEFT", "TOPLEFT", "party " .. direction)
    Check(raid, EXPECTED[direction], "TOPLEFT", "TOPLEFT", "raid " .. direction)
    assert(raid:GetAttribute("showRaid") and not groups[1]:GetAttribute("showRaid"))
    assert(not button.points, "the old direction's points are cleared")
    -- Separate groups: one header each, each on a line of its own, the
    -- first in the corner of the groups' box (the raid holder).
    SetEditMode("Raid", "RaidGroupDisplayType", horizontal and DISPLAY.SeparateGroupsHorizontal or DISPLAY.SeparateGroupsVertical)
    ScarletUI:ApplyRaidFrameLayout()
    local e = EXPECTED[direction]
    assert(not raid:GetAttribute("showRaid"))
    for k, group in ipairs(groups) do
        assert(group:GetAttribute("showRaid") == true, k)
        local point = Check(group, e, e[3], k == 1 and e[3] or e[4], direction .. k)
        if k == 1 then
            assert(point[2] == raid.points[1][2], "on the raid holder")
        else
            -- No room for a title or border, and an empty group overlaps the
            -- one before by its 0.1 width in a line of columns: none is used.
            assert(point[2] == groups[k - 1] and point[4] == (horizontal and 0 or -0.1) and point[5] == 0, direction .. k)
        end
    end
end
SetEditMode("Raid", "RaidGroupDisplayType", DISPLAY.CombineGroupsVertical)
SetEditMode("Party", "UseHorizontalGroups", 0)
-- Row Size: frames a line with combined groups, as many lines as 40 need.
SetEditMode("Raid", "RowSize", 8)
ScarletUI:ApplyRaidFrameLayout()
assert(raid:GetAttribute("unitsPerColumn") == 8 and raid:GetAttribute("maxColumns") == 5)
SetEditMode("Raid", "RowSize", 5)
ScarletUI:ApplyRaidFrameLayout()

-- In combat the change waits for combat to end.
local raidShown = raid.shown
party.shown, party.updates, raid.shown = true, 0, false
mock.combat(true)
SetEditMode("Party", "UseHorizontalGroups", 1)
ScarletUI:ApplyRaidFrameLayout()
assert(party:GetAttribute("point") == "TOP")
local raidUpdates = raid.updates
mock.combat(false)
Fire("PLAYER_REGEN_ENABLED")
assert(party:GetAttribute("point") == "LEFT" and party.updates == 1, "one update by the header, as it is shown")
assert(raid.updates == raidUpdates, "a hidden header updates when it shows")
party.shown, raid.shown = false, raidShown
SetEditMode("Party", "UseHorizontalGroups", 0)
ScarletUI:ApplyRaidFrameLayout()

-- Edit Mode saves whatever point a drag gave Blizzard's frame (the nearest
-- screen region's, or a snap target's); ours keep it. A party on BOTTOMLEFT
-- grows up from there, as Blizzard's. Separate groups: the raid holder is
-- Edit Mode's raid box, on Blizzard's point (here CENTER on the manager's
-- center, 10, 500); the groups start in its Anchor Corner, Top Left here.
local callsBefore = {} -- the checks below count from here; this raid's updates don't count
for name, count in pairs(calls) do callsBefore[name] = count end
looks.PartyFrame.GetPoint = { "BOTTOMLEFT", manager, "BOTTOMRIGHT", 30, 0 }
looks.CompactRaidFrameContainer.GetPoint = { "CENTER", manager, "CENTER", 0, 0 }
SetEditMode("Raid", "RaidGroupDisplayType", DISPLAY.SeparateGroupsVertical)
groupKind = "raid"
for i = 1, 10 do roster.raid[i] = "raid" .. i end
Tick()
ScarletUI:ApplyRaidFrameLayout()
HolderAt(party, 50, 400, "BOTTOMLEFT")
assert(party.points[1][4] == 2 and party.points[1][5] == 0, "growing up from a bottom point: the title is above")
local box = HolderAt(raid, 10, 500, "CENTER")
assert(groups[1].points[1][1] == "TOPLEFT" and groups[1].points[1][2] == box and groups[1].points[1][3] == "TOPLEFT")
local function BoxIs(width, height)
    assert(math.abs(box.width - width) < 1e-9 and math.abs(box.height - height) < 1e-9, box.width .. " by " .. box.height)
end
-- View Raid Size's columns (an unset setting reads 0, Ten: two), under their titles.
BoxIs(2 * 102, TITLE + 5 * 40)
-- In Edit Mode's Frame Size.
looks.CompactRaidFrameContainer.GetScale = 1.2
ScarletUI:ApplyRaidFrameLayout()
BoxIs(2 * 102 * 1.2, (TITLE + 5 * 40) * 1.2)
looks.CompactRaidFrameContainer.GetScale = 1
ScarletUI:ApplyRaidFrameLayout()
-- An empty group takes no room: it overlaps the one before by its 0.1 width.
local function Room(k) return groups[k].points[1][4] end
assert(Room(2) == 0 and Room(3) == -0.1 and Room(8) == -0.1)
-- A roster change: our headers update themselves, the groups follow a frame
-- after they change size, once for the burst.
roster.raid[11] = "raid11"
for i = 21, 25 do roster.raid[#roster.raid + 1] = "raid" .. i end
Tick()
-- Two timers: the fit, and the new units' updates (spread over frames).
assert(Room(3) == -0.1 and mock.pending() == 2, "one fit for two groups that changed size")
mock.wait(0)
assert(Room(3) == 0 and Room(4) == -0.1 and Room(5) == 0)
BoxIs(2 * 102, TITLE + 5 * 40) -- Edit Mode's box, whatever the raid
for i = 12, 16 do roster.raid[i] = nil end
Tick()
mock.wait(0)
assert(Room(3) == 0 and Room(5) == -0.1)
-- A party becomes a raid: the state driver shows the raid groups a frame
-- after the roster event, and only then do they update and change size.
groupKind = "party"
Tick()
ScarletUI:ApplyRaidFrameLayout()
mock.wait(0)
for i = 1, 16 do roster.raid[i] = "raid" .. i end
groupKind = "raid"
Fire("GROUP_ROSTER_UPDATE")
mock.wait(0)
Tick()
mock.wait(0)
assert(Room(4) == 0 and Room(5) == -0.1)
for i = 12, 16 do roster.raid[i] = nil end
Tick()
mock.wait(0)
assert(Room(4) == -0.1)
-- In combat the groups wait for combat to end (our headers are anchored to each other).
for i = 12, 16 do roster.raid[i] = "raid" .. i end
Tick() -- the headers' own update; the fit it schedules runs in combat
Fire("PLAYER_REGEN_DISABLED")
mock.combat(true)
mock.wait(0)
assert(Room(4) == -0.1)
mock.combat(false)
Fire("PLAYER_REGEN_ENABLED")
assert(Room(4) == 0)
-- Each used group's title (Group N) over it, and with Edit Mode's Display
-- Border its border, on a frame of ours on the group's first button (shown
-- exactly while the group has anyone), under the buttons.
local function ArtOf(header)
    local first = header:GetAttribute("child1")
    for _, f in ipairs(mock.frames) do if f.parent == first and f.title then return f end end
end
local art = ArtOf(groups[2])
assert(art.title.text == "Group 2" and art.border.atlas == "options_frame_child" and not art.border.shown)
assert(art.strata == "BACKGROUND" and ArtOf(party).title.text == "Party")
local at = art.title.points[1]
assert(at[1] == "BOTTOM" and at[2] == groups[2] and at[3] == "TOP")
at = art.points
assert(at[1][1] == "TOPLEFT" and at[1][2] == groups[2] and at[1][4] == -2 and at[1][5] == 2, "CompactRaidGroup.lua:89")
assert(at[2][1] == "BOTTOMRIGHT" and at[2][4] == 2 and at[2][5] == -3)
-- Display Border: 4 inside it each side of a used group (CompactRaidGroup.lua:152), 2 more below.
SetEditMode("Raid", "DisplayBorder", 1)
ScarletUI:ApplyRaidFrameLayout()
assert(art.border.shown and not ArtOf(party).border.shown, "the party has its own Display Border")
assert(Room(1) == 4 and Room(2) == 8 and Room(5) == -0.1)
BoxIs(2 * (102 + 8), TITLE + 5 * 40 + 2)
SetEditMode("Party", "DisplayBorder", 1)
ScarletUI:ApplyRaidFrameLayout()
assert(ArtOf(party).border.shown and party.points[1][4] == 6, "PartyFrame's padding inside its border")
SetEditMode("Raid", "DisplayBorder", 0)
SetEditMode("Party", "DisplayBorder", 0)
-- Pets (WoW's Display Pets): a line of their own after the groups, five a
-- line, at the groups' titles' top; Edit Mode's box doesn't grow.
hasPet.raid1, hasPet.raid12 = true, true
GetCVar = function(name) if name == "raidOptionDisplayPets" then return "1" end end
ScarletUI:ApplyRaidFrameLayout()
local raidPets = ScarletUIRaidPetHeader
assert(raidPets:GetAttribute("showRaid") and raidPets:GetAttribute("unitsPerColumn") == 5)
at = raidPets.points[1]
assert(at[1] == "TOPLEFT" and at[2] == groups[8] and at[3] == "TOPRIGHT" and at[4] == 0 and at[5] == TITLE)
BoxIs(2 * 102, TITLE + 5 * 40)
GetCVar = function() return nil end
hasPet.raid1, hasPet.raid12 = nil, nil
ScarletUI:ApplyRaidFrameLayout()
assert(not raidPets:GetAttribute("showRaid"))
-- Horizontal groups stack down from Top Left: each used group below its
-- title, the title on its left (CompactRaidGroup.lua:136); the box is five
-- frames wide, a title and a row a group.
SetEditMode("Raid", "RaidGroupDisplayType", DISPLAY.SeparateGroupsHorizontal)
ScarletUI:ApplyRaidFrameLayout()
assert(groups[2].points[1][3] == "BOTTOMLEFT" and groups[2].points[1][5] == -TITLE and groups[5].points[1][5] == 0)
assert(art.title.points[1][1] == "BOTTOMLEFT" and art.title.points[1][3] == "TOPLEFT")
BoxIs(5 * 102, 2 * (TITLE + 40))
-- Top Right: the rows hang from the box's right edge, a group that isn't
-- full on the right; players still fill it from the left.
settings.anchorCorner = "TOPRIGHT"
ScarletUI:ApplyRaidFrameLayout()
assert(groups[1].points[1][1] == "TOPRIGHT" and groups[1].points[1][2] == box and groups[1].points[1][3] == "TOPRIGHT")
assert(groups[2].points[1][1] == "TOPRIGHT" and groups[2].points[1][3] == "BOTTOMRIGHT")
assert(groups[1]:GetAttribute("point") == "LEFT", "the fill order stays Blizzard's")
HolderAt(party, 50, 400, "BOTTOMLEFT")
-- Bottom Left: Group 1 on the box's bottom corner, each later group on the
-- top corner of the one before, past that one's title (an empty group has
-- none). The box is View Raid Size's groups tall, each a title and a row
-- (Forty 8, TwentyFive 5, Ten 2). Groups 1 to 4 have players here.
settings.anchorCorner = "BOTTOMLEFT"
SetEditMode("Raid", "ViewRaidSize", Enum.ViewRaidSize.Forty)
ScarletUI:ApplyRaidFrameLayout()
local function StackedFromBottom(corner, nextCorner)
    local on, used = groups[1].points[1], 0
    assert(#groups[1].points == 1 and on[1] == corner and on[2] == box and on[3] == corner and on[4] == 0 and on[5] == 0)
    for k = 2, 8 do
        on = groups[k].points[1]
        local below = groups[k - 1]:GetAttribute("child1"):IsShown()
        if below then used = used + 1 end
        assert(#groups[k].points == 1 and on[1] == corner and on[2] == groups[k - 1] and on[3] == nextCorner
            and on[4] == 0 and on[5] == (below and TITLE or 0), "group " .. k)
    end
    return used
end
assert(StackedFromBottom("BOTTOMLEFT", "TOPLEFT") == 4)
BoxIs(5 * 102, 8 * (TITLE + 40))
HolderAt(raid, 10, 500, "CENTER")
SetEditMode("Raid", "ViewRaidSize", Enum.ViewRaidSize.Ten)
ScarletUI:ApplyRaidFrameLayout()
BoxIs(5 * 102, 2 * (TITLE + 40))
SetEditMode("Raid", "ViewRaidSize", Enum.ViewRaidSize.TwentyFive)
ScarletUI:ApplyRaidFrameLayout()
BoxIs(5 * 102, 5 * (TITLE + 40))
SetEditMode("Raid", "ViewRaidSize", Enum.ViewRaidSize.Forty)
-- Edit Mode's Frame Size scales the box, on the same point.
looks.CompactRaidFrameContainer.GetScale = 1.2
ScarletUI:ApplyRaidFrameLayout()
BoxIs(5 * 102 * 1.2, 8 * (TITLE + 40) * 1.2)
HolderAt(raid, 10, 500, "CENTER")
looks.CompactRaidFrameContainer.GetScale = 1
-- Display Border: the same stack; the border's 4 on the right only.
SetEditMode("Raid", "DisplayBorder", 1)
ScarletUI:ApplyRaidFrameLayout()
StackedFromBottom("BOTTOMLEFT", "TOPLEFT")
BoxIs(5 * 102 + 4, 8 * (TITLE + 40))
-- Bottom Right: the same stack on the right edge; with the border the frames
-- sit 4 in from it, so a full group is where Bottom Left puts it.
settings.anchorCorner = "BOTTOMRIGHT"
ScarletUI:ApplyRaidFrameLayout()
assert(groups[1].points[1][4] == -4 and groups[2].points[1][4] == 0)
SetEditMode("Raid", "DisplayBorder", 0)
ScarletUI:ApplyRaidFrameLayout()
StackedFromBottom("BOTTOMRIGHT", "TOPRIGHT")
settings.anchorCorner = "BOTTOMLEFT"
-- Pets above Group 8, past its title when it has one; the box stays Edit Mode's.
hasPet.raid1, hasPet.raid12 = true, true
GetCVar = function(name) if name == "raidOptionDisplayPets" then return "1" end end
ScarletUI:ApplyRaidFrameLayout()
at = raidPets.points[1]
assert(at[1] == "BOTTOMLEFT" and at[2] == groups[8] and at[3] == "TOPLEFT" and at[4] == 0 and at[5] == 0)
BoxIs(5 * 102, 8 * (TITLE + 40))
for i = 36, 40 do roster.raid[#roster.raid + 1] = "raid" .. i end
Tick()
mock.wait(0)
at = raidPets.points[1]
assert(at[3] == "TOPLEFT" and at[5] == TITLE, "past Group 8's title")
for _ = 36, 40 do roster.raid[#roster.raid] = nil end
GetCVar = function() return nil end
hasPet.raid1, hasPet.raid12 = nil, nil
Tick()
ScarletUI:ApplyRaidFrameLayout()
mock.wait(0)
-- In combat no code runs: a group that fills (Group 6 here) grows up from
-- its bottom, away from the corner, and the one above gets its title's room
-- when combat ends.
Fire("PLAYER_REGEN_DISABLED")
mock.combat(true)
roster.raid[#roster.raid + 1] = "raid26"
Tick()
mock.wait(0)
assert(groups[7].points[1][5] == 0 and groups[7].points[1][3] == "TOPLEFT")
mock.combat(false)
Fire("PLAYER_REGEN_ENABLED")
assert(StackedFromBottom("BOTTOMLEFT", "TOPLEFT") == 5 and groups[7].points[1][5] == TITLE)
roster.raid[#roster.raid] = nil
Tick()
mock.wait(0)
assert(StackedFromBottom("BOTTOMLEFT", "TOPLEFT") == 4)
-- Combined groups have no box: every corner starts at Edit Mode's point.
local function LayoutShot()
    local shot = { box.width, box.height }
    for _, header in ipairs({ party, raid, raidPets, unpack(groups) }) do
        for _, point in ipairs(header.points) do
            for i = 1, 5 do shot[#shot + 1] = tostring(point[i]) end
        end
    end
    return table.concat(shot, " ")
end
for _, display in ipairs({ "CombineGroupsVertical", "CombineGroupsHorizontal" }) do
    SetEditMode("Raid", "RaidGroupDisplayType", DISPLAY[display])
    settings.anchorCorner = "TOPLEFT"
    ScarletUI:ApplyRaidFrameLayout()
    mock.wait(0)
    local topLeft = LayoutShot()
    settings.anchorCorner = "BOTTOMRIGHT"
    ScarletUI:ApplyRaidFrameLayout()
    mock.wait(0)
    assert(LayoutShot() == topLeft, display)
end
settings.anchorCorner = "TOPLEFT"
SetEditMode("Raid", "ViewRaidSize", nil)
-- Combined groups: the raid header sizes itself, on Blizzard's point; the box isn't fitted.
SetEditMode("Raid", "RaidGroupDisplayType", DISPLAY.CombineGroupsVertical)
ScarletUI:ApplyRaidFrameLayout()
HolderAt(raid, 10, 500, "CENTER")
mock.wait(0) -- the fit the layout's own size changes scheduled, which finds nothing to fit
local width = box.width
roster.raid[17] = "raid17"
Tick()
Fire("GROUP_ROSTER_UPDATE")
mock.wait(0) -- the roster pass and the buttons' updates
assert(mock.pending() == 0 and box.width == width)
local extraRedone -- the redos below, in the report's count
local function Redone()
    printed = {}
    ScarletUI:PrintRaidFramesReport()
    for _, text in ipairs(printed) do
        local n = text:match("redone after combat: (%d+)")
        if n then return tonumber(n) end
    end
end
-- Leaving combat in a 25-player raid (2026-12-18: 40.4 ms in one call). Each
-- button's redo is charged 1.5 ms, about the owner's 40 ms over a raid's
-- buttons: every call stays under a frame at 60 fps (16 ms), each button is
-- redone once for three roster changes, the layout asked three times runs
-- once, after the buttons, and nothing protected runs in combat.
do
    roster.raid = {}
    for i = 1, 25 do roster.raid[i] = "raid" .. i end
    Tick()
    mock.wait(0)
    local setups, layouts, slowest = {}, 0, 0
    local realSetup, realApply = DefaultCompactUnitFrameSetup, ScarletUI.ApplyRaidFrameLayout
    -- The addon's own work costs on the simulated clock too, not just the setup.
    mock.simulate()
    DefaultCompactUnitFrameSetup = function(frame)
        mock.charge(1.5)
        setups[frame] = (setups[frame] or 0) + 1
        realSetup(frame)
    end
    ScarletUI.ApplyRaidFrameLayout = function(...)
        if not InCombatLockdown() then
            layouts = layouts + 1
            for _ in pairs(setups) do return realApply(...) end
            error("the layout ran before the buttons' redo")
        end
        return realApply(...)
    end
    local buttons = {}
    for _, header in ipairs({ raid, unpack(groups) }) do
        local i, b = 1, header:GetAttribute("child1")
        while b do
            if b.unit then buttons[#buttons + 1] = b end
            i = i + 1
            b = header:GetAttribute("child" .. i)
        end
    end
    assert(#buttons >= 25, #buttons)
    local redoneBefore = Redone()
    printed, errors = {}, #mock.errors
    ScarletUI.slowLimit = 16
    Fire("PLAYER_REGEN_DISABLED")
    mock.combat(true)
    for _ = 1, 3 do
        for _, b in ipairs(buttons) do b.OnEvent(b, "GROUP_ROSTER_UPDATE") end
        ScarletUI:ApplyRaidFrameLayout()
    end
    mock.wait(0) -- the buttons' displays, drawn in combat over a few frames
    assert(next(setups) == nil, "no setup in combat")
    mock.combat(false)
    local list = ScarletUI.eventHandlers.PLAYER_REGEN_ENABLED
    for i = (existing.PLAYER_REGEN_ENABLED or 0) + 1, #list do
        local start = debugprofilestop()
        list[i]("PLAYER_REGEN_ENABLED")
        slowest = math.max(slowest, debugprofilestop() - start)
    end
    assert(slowest < 16, "combat end took " .. slowest .. " ms")
    mock.wait(0) -- the rest, a frame at a time, each timed by /sui perf
    for _, text in ipairs(printed) do assert(not text:find("^slow:"), text) end
    for _, b in ipairs(buttons) do assert(setups[b] == 1, "one redo per button") end
    assert(layouts == 1, layouts)
    extraRedone = Redone() - redoneBefore
    assert(extraRedone == #buttons, extraRedone)
    for name in pairs(calls) do assert(not name:find("protected in combat"), name) end
    assert(#mock.errors == errors, tostring(mock.errors[#mock.errors]))
    ScarletUI.slowLimit = nil
    mock.simulate(false)
    DefaultCompactUnitFrameSetup, ScarletUI.ApplyRaidFrameLayout = realSetup, realApply
end
looks.PartyFrame.GetPoint = { "TOPLEFT", manager, "TOPRIGHT", 30, -170 }
looks.CompactRaidFrameContainer.GetPoint = { "TOPLEFT", manager, "TOPRIGHT", 30, -150 }
groupKind, roster.raid = nil, {}
Tick()
ScarletUI:ApplyRaidFrameLayout()
for name in pairs(calls) do calls[name] = callsBefore[name] end

-- Our Vertical Groups in Small Raids: a raid of 10 or fewer players gets
-- separate vertical groups whatever Edit Mode's Groups, 11 or more Edit
-- Mode's. Both in Edit Mode's raid box, from its Groups (here Separate Groups
-- Horizontal, View Raid Size 40: five frames wide, eight titles and rows
-- tall), on Edit Mode's point: here BOTTOMRIGHT, 300 right of the manager's
-- bottom right (20, 400).
do
    local before = {}
    for name, count in pairs(calls) do before[name] = count end
    local function Vertical()
        for k = 1, 8 do
            if groups[k]:GetAttribute("point") ~= "TOP" or groups[k]:GetAttribute("columnAnchorPoint") ~= "LEFT" then return false end
        end
        local on = groups[2].points[1]
        return on[2] == groups[1] and on[3] == "TOPRIGHT"
    end
    local function Horizontal()
        local on = groups[2].points[1]
        return groups[1]:GetAttribute("point") == "LEFT" and on[2] == groups[1] and on[3] == "BOTTOMLEFT"
    end
    local function Raid(n)
        roster.raid = {}
        for i = 1, n do roster.raid[i] = "raid" .. i end
        Tick()
        Fire("GROUP_ROSTER_UPDATE")
        mock.wait(0)
    end
    local BIG_WIDTH, BIG_HEIGHT = 5 * 102, 8 * (TITLE + 40)
    looks.CompactRaidFrameContainer.GetPoint = { "BOTTOMRIGHT", manager, "BOTTOMRIGHT", 300, 0 }
    SetEditMode("Raid", "RaidGroupDisplayType", DISPLAY.SeparateGroupsHorizontal)
    SetEditMode("Raid", "ViewRaidSize", Enum.ViewRaidSize.Forty)
    groupKind = "raid"
    -- Off: Edit Mode's horizontal groups, and the members are never counted.
    local counted = memberCounts
    Raid(10)
    ScarletUI:ApplyRaidFrameLayout()
    mock.wait(0)
    assert(Horizontal() and memberCounts == counted, "off: nothing changes")
    HolderAt(raid, 320, 400, "BOTTOMRIGHT")
    BoxIs(BIG_WIDTH, BIG_HEIGHT)
    -- On, 10 players: two columns under their titles, in the box's top left (the default corner).
    settings.smallRaidVertical = true
    ScarletUI:ApplyRaidFrameLayout()
    mock.wait(0)
    assert(Vertical() and not raid:GetAttribute("showRaid") and groups[3]:GetAttribute("showRaid"))
    HolderAt(raid, 320, 400, "BOTTOMRIGHT")
    BoxIs(BIG_WIDTH, BIG_HEIGHT)
    local on = groups[1].points[1]
    assert(on[1] == "TOPLEFT" and on[2] == box and on[3] == "TOPLEFT" and on[5] == -TITLE)
    -- The 11th player and more out of combat: Edit Mode's layout at once, in the same box.
    Raid(25)
    assert(Horizontal(), "25: Edit Mode's horizontal groups")
    HolderAt(raid, 320, 400, "BOTTOMRIGHT")
    BoxIs(BIG_WIDTH, BIG_HEIGHT)
    -- A roster change that doesn't cross the line doesn't lay out again.
    local runs = groups[1]:GetAttribute("scarletUILayout")
    Raid(24)
    assert(groups[1]:GetAttribute("scarletUILayout") == runs, "no relayout without a crossing")
    Raid(10)
    assert(Vertical() and groups[1]:GetAttribute("scarletUILayout") == runs + 1, "back to 10: vertical")
    -- Any saved point: the box keeps it, the same size.
    for _, case in ipairs({ { "TOPLEFT", 300, 600 }, { "CENTER", 310, 500 }, { "BOTTOMRIGHT", 320, 400 } }) do
        looks.CompactRaidFrameContainer.GetPoint = { case[1], manager, case[1], 300, 0 }
        ScarletUI:ApplyRaidFrameLayout()
        mock.wait(0)
        HolderAt(raid, case[2], case[3], case[1])
        BoxIs(BIG_WIDTH, BIG_HEIGHT)
        on = groups[1].points[1]
        assert(on[1] == "TOPLEFT" and on[2] == box and Vertical(), case[1])
    end
    -- Combined groups in Edit Mode: still separate vertical at 10, combined at
    -- 11 or more. No box: the columns' own, on Edit Mode's point.
    SetEditMode("Raid", "RaidGroupDisplayType", DISPLAY.CombineGroupsVertical)
    settings.anchorCorner = "BOTTOMRIGHT"
    ScarletUI:ApplyRaidFrameLayout()
    mock.wait(0)
    assert(Vertical() and not raid:GetAttribute("showRaid") and groups[1]:GetAttribute("showRaid"))
    HolderAt(raid, 320, 400, "BOTTOMRIGHT")
    BoxIs(2 * 102, TITLE + 5 * 40)
    settings.anchorCorner = "TOPLEFT"
    Raid(11)
    assert(raid:GetAttribute("showRaid") and not groups[1]:GetAttribute("showRaid"), "11: combined")
    HolderAt(raid, 320, 400, "BOTTOMRIGHT")
    Raid(10)
    assert(Vertical() and not raid:GetAttribute("showRaid"))
    SetEditMode("Raid", "RaidGroupDisplayType", DISPLAY.SeparateGroupsHorizontal)
    -- Sort Groups by Role: each group by role.
    settings.groupRoles = true
    ScarletUI:ApplyRaidFrameLayout()
    assert(groups[1]:GetAttribute("groupBy") == "ASSIGNEDROLE")
    settings.groupRoles = false
    -- Display Border: Edit Mode's saved value, 4 inside it, 8 between used groups.
    SetEditMode("Raid", "DisplayBorder", 1)
    ScarletUI:ApplyRaidFrameLayout()
    mock.wait(0)
    assert(Room(1) == 4 and Room(2) == 8 and Room(3) == -0.1)
    BoxIs(BIG_WIDTH + 4, BIG_HEIGHT)
    SetEditMode("Raid", "DisplayBorder", 0)
    -- Pets: a column of their own after the groups, at the titles' top.
    hasPet.raid1 = true
    GetCVar = function(name) if name == "raidOptionDisplayPets" then return "1" end end
    ScarletUI:ApplyRaidFrameLayout()
    mock.wait(0)
    on = raidPets.points[1]
    assert(on[1] == "TOPLEFT" and on[2] == groups[8] and on[3] == "TOPRIGHT" and on[5] == TITLE)
    BoxIs(BIG_WIDTH, BIG_HEIGHT)
    GetCVar = function() return nil end
    hasPet.raid1 = nil
    -- Edit Mode's Frame Size scales the box, on the same point.
    looks.CompactRaidFrameContainer.GetScale = 1.2
    ScarletUI:ApplyRaidFrameLayout()
    mock.wait(0)
    BoxIs(BIG_WIDTH * 1.2, BIG_HEIGHT * 1.2)
    HolderAt(raid, 20 + 300 * 1.2, 400, "BOTTOMRIGHT")
    looks.CompactRaidFrameContainer.GetScale = 1
    -- Each Anchor Corner, in the owner's setup: Edit Mode's point TOPLEFT
    -- (here at 320, 600), Separate Groups Horizontal, View Raid Size 40.
    looks.CompactRaidFrameContainer.GetPoint = { "TOPLEFT", manager, "BOTTOMRIGHT", 300, 200 }
    local REF = { 320, 600 - BIG_HEIGHT, 320 + BIG_WIDTH, 600 } -- left, bottom, right, top
    local function Near(a, b, what) assert(math.abs(a - b) < 1e-6, what .. ": " .. a .. " is not " .. b) end
    local function Used(k) return groups[k]:GetAttribute("child1"):IsShown() end
    -- The columns' rect on UIParent, titles included, empty groups left out.
    local function Columns()
        local l, b, r, t = math.huge, math.huge, -math.huge, -math.huge
        for k = 1, 8 do
            if Used(k) then
                local gl, gb, gr, gt = Rect(groups[k])
                l, b, r, t = math.min(l, gl), math.min(b, gb), math.max(r, gr), math.max(t, gt + TITLE * groups[k].scale)
            end
        end
        return l, b, r, t
    end
    -- Group 1 on the left, each used group right against the one before.
    local function InOrder()
        local right
        for k = 1, 8 do
            if Used(k) then
                local l, _, r = Rect(groups[k])
                if right then Near(l, right, "group " .. k .. " against the one before") end
                right = r
            end
        end
    end
    local function InCorner(corner, ref, what)
        local l, b, r, t = Columns()
        if corner:find("LEFT") then Near(l, ref[1], what .. " left") else Near(r, ref[3], what .. " right") end
        if corner:find("TOP") then Near(t, ref[4], what .. " top") else Near(b, ref[2], what .. " bottom") end
        InOrder()
    end
    local CORNERS = { "TOPLEFT", "TOPRIGHT", "BOTTOMLEFT", "BOTTOMRIGHT" }
    for _, corner in ipairs(CORNERS) do
        settings.anchorCorner = corner
        ScarletUI:ApplyRaidFrameLayout()
        mock.wait(0)
        assert(groups[1]:GetAttribute("point") == "TOP", corner .. ": vertical")
        HolderAt(raid, 320, 600, "TOPLEFT")
        BoxIs(BIG_WIDTH, BIG_HEIGHT)
        InCorner(corner, REF, corner)
    end
    -- From a right-hand corner the chain runs back from Group 8, on the box's
    -- corner; each column hangs from the corner's edge.
    on = groups[8].points[1]
    assert(on[1] == "BOTTOMRIGHT" and on[2] == box and on[3] == "BOTTOMRIGHT" and on[4] == 0.1 and on[5] == 0)
    on = groups[1].points[1]
    assert(on[1] == "BOTTOMRIGHT" and on[2] == groups[2] and on[3] == "BOTTOMLEFT" and on[4] == 0)
    -- Three used groups (2, 2 and 1 players): bottoms level, Group 3 in the corner.
    roster.raid = { "raid1", "raid2", "raid6", "raid7", "raid11" }
    Tick()
    Fire("GROUP_ROSTER_UPDATE")
    mock.wait(0)
    InCorner("BOTTOMRIGHT", REF, "3 groups")
    for k = 1, 3 do Near(select(2, Rect(groups[k])), REF[2], "group " .. k .. "'s bottom") end
    Near(select(3, Rect(groups[3])), REF[3], "Group 3's right")
    assert(Used(3) and not Used(4))
    settings.anchorCorner = "TOPRIGHT"
    ScarletUI:ApplyRaidFrameLayout()
    mock.wait(0)
    InCorner("TOPRIGHT", REF, "3 groups")
    for k = 1, 3 do Near(select(4, Rect(groups[k])), REF[4] - TITLE, "group " .. k .. "'s top") end
    -- The owner's v1.29.0 setup (Stack Groups From the Bottom, Small Raid
    -- Corner Bottom Right), migrated to Bottom Right: the small layout's
    -- anchors as Small Raid Corner's, and at 25 full groups stack up from the
    -- box's bottom where Stack Groups From the Bottom put them (left edge on
    -- the box's). A group that isn't full now sits on the right.
    settings.anchorCorner = "BOTTOMRIGHT"
    Raid(10)
    ScarletUI:ApplyRaidFrameLayout()
    mock.wait(0)
    InCorner("BOTTOMRIGHT", REF, "10, Bottom Right")
    Raid(25)
    assert(StackedFromBottom("BOTTOMRIGHT", "TOPRIGHT") == 5)
    BoxIs(BIG_WIDTH, BIG_HEIGHT)
    for k = 1, 5 do
        local l, b, r = Rect(groups[k])
        Near(l, REF[1], "group " .. k .. "'s left, as v1.29.0's")
        Near(r, REF[3], "group " .. k .. "'s right")
        Near(b, REF[2] + (k - 1) * (TITLE + 40), "group " .. k .. "'s bottom, as v1.29.0's")
    end
    local _, bigBottom, bigRight = Rect(groups[1])
    Raid(23)
    Near(select(3, Rect(groups[5])), REF[3], "a group of three on the right")
    Raid(10)
    local _, smallBottom, smallRight = Rect(groups[2])
    Near(smallRight, bigRight, "the small layout's right is the big one's")
    Near(smallBottom, bigBottom, "the small layout's bottom is the big one's")
    -- In combat: in the session at the end (this module's report counts combat changes).
    -- Display Border: 4 inside the box's edge, 8 between used groups, the box 4 wider.
    SetEditMode("Raid", "DisplayBorder", 1)
    ScarletUI:ApplyRaidFrameLayout()
    mock.wait(0)
    BoxIs(BIG_WIDTH + 4, BIG_HEIGHT)
    assert(Room(2) == -4 and Room(1) == -8)
    Near(select(3, Rect(groups[2])), REF[3], "4 in from the box's right")
    SetEditMode("Raid", "DisplayBorder", 0)
    -- Frame Size scales the box and the columns, on the same point.
    looks.CompactRaidFrameContainer.GetScale = 1.2
    ScarletUI:ApplyRaidFrameLayout()
    mock.wait(0)
    BoxIs(BIG_WIDTH * 1.2, BIG_HEIGHT * 1.2)
    -- Edit Mode's offsets are in Frame Size too: the point is at 20 + 300 * 1.2, 400 + 200 * 1.2.
    local scaled = { 380, 640 - BIG_HEIGHT * 1.2, 380 + BIG_WIDTH * 1.2, 640 }
    HolderAt(raid, scaled[1], scaled[4], "TOPLEFT")
    InCorner("BOTTOMRIGHT", scaled, "Frame Size")
    looks.CompactRaidFrameContainer.GetScale = 1
    -- Pets: after the last group in the chain, left of Group 1.
    hasPet.raid1 = true
    GetCVar = function(name) if name == "raidOptionDisplayPets" then return "1" end end
    ScarletUI:ApplyRaidFrameLayout()
    mock.wait(0)
    on = raidPets.points[1]
    assert(on[1] == "BOTTOMRIGHT" and on[2] == groups[1] and on[3] == "BOTTOMLEFT" and on[4] == 0 and on[5] == 0)
    InCorner("BOTTOMRIGHT", REF, "with pets")
    GetCVar = function() return nil end
    hasPet.raid1 = nil
    -- Separate Groups Vertical: View Raid Size's columns (25: five), a title and five frames high.
    SetEditMode("Raid", "RaidGroupDisplayType", DISPLAY.SeparateGroupsVertical)
    SetEditMode("Raid", "ViewRaidSize", Enum.ViewRaidSize.TwentyFive)
    ScarletUI:ApplyRaidFrameLayout()
    mock.wait(0)
    BoxIs(5 * 102, TITLE + 5 * 40)
    InCorner("BOTTOMRIGHT", { 320, 600 - TITLE - 5 * 40, 320 + 5 * 102, 600 }, "separate vertical")
    SetEditMode("Raid", "DisplayBorder", 1)
    ScarletUI:ApplyRaidFrameLayout()
    mock.wait(0)
    BoxIs(5 * (102 + 8), TITLE + 5 * 40 + 2)
    SetEditMode("Raid", "DisplayBorder", 0)
    SetEditMode("Raid", "ViewRaidSize", Enum.ViewRaidSize.Forty)
    -- Combined groups: no box worked out, so every corner starts the columns top left on Edit Mode's point.
    SetEditMode("Raid", "RaidGroupDisplayType", DISPLAY.CombineGroupsHorizontal)
    settings.anchorCorner = "TOPLEFT"
    ScarletUI:ApplyRaidFrameLayout()
    mock.wait(0)
    local atPoint = LayoutShot()
    for _, corner in ipairs(CORNERS) do
        settings.anchorCorner = corner
        ScarletUI:ApplyRaidFrameLayout()
        mock.wait(0)
        assert(LayoutShot() == atPoint, "combined: " .. corner)
    end
    SetEditMode("Raid", "RaidGroupDisplayType", DISPLAY.SeparateGroupsHorizontal)
    -- The settings page: Anchor Corner after the switch, applied at once, locked while the switch is off.
    local cornerOption = page.args.anchorCorner
    assert(cornerOption.type == "select" and cornerOption.name == "Anchor Corner")
    assert(cornerOption.order > page.args.enabled.order and cornerOption.order < page.args.smallRaidVertical.order)
    assert(cornerOption.values.TOPLEFT == "Top Left" and cornerOption.values.BOTTOMRIGHT == "Bottom Right")
    assert(cornerOption.values.POINT == nil and #cornerOption.sorting == 4 and cornerOption.sorting[1] == "TOPLEFT")
    assert(cornerOption.desc:find("raid frame box", 1, true))
    cornerOption.set(nil, "TOPRIGHT")
    assert(settings.anchorCorner == "TOPRIGHT" and cornerOption.get() == "TOPRIGHT")
    InCorner("TOPRIGHT", REF, "applied at once")
    assert(not cornerOption.disabled())
    settings.smallRaidVertical = false
    assert(not cornerOption.disabled(), "not tied to the small layout")
    settings.enabled = false
    assert(cornerOption.disabled())
    settings.enabled, settings.smallRaidVertical = true, true
    -- The party is affected by neither.
    looks.CompactRaidFrameContainer.GetPoint = { "BOTTOMRIGHT", manager, "BOTTOMRIGHT", 300, 0 }
    local function PartyShot()
        local shot = {}
        for _, name in ipairs({ "point", "columnAnchorPoint", "groupBy", "sortMethod", "unitsPerColumn" }) do
            shot[#shot + 1] = tostring(party:GetAttribute(name))
        end
        for _, point in ipairs(party.points) do
            for i = 1, 5 do shot[#shot + 1] = tostring(point[i]) end
        end
        return table.concat(shot, " ")
    end
    ScarletUI:ApplyRaidFrameLayout()
    local partyOn = PartyShot()
    settings.smallRaidVertical, settings.anchorCorner = false, "TOPLEFT"
    ScarletUI:ApplyRaidFrameLayout()
    assert(PartyShot() == partyOn)
    -- The settings page: after Anchor Corner, applied at once, locked while the switch is off.
    local option = page.args.smallRaidVertical
    assert(option.type == "toggle" and option.name == "Vertical Groups in Small Raids")
    assert(option.order > cornerOption.order and option.order < page.args.groupRoles.order)
    assert(option.desc:find("10 or fewer", 1, true))
    assert(Horizontal())
    option.set(nil, true)
    assert(settings.smallRaidVertical == true and Vertical(), "applied at once")
    assert(not option.disabled())
    settings.enabled = false
    assert(option.disabled())
    settings.enabled = true
    settings.smallRaidVertical = false
    looks.CompactRaidFrameContainer.GetPoint = { "TOPLEFT", manager, "TOPRIGHT", 30, -150 }
    SetEditMode("Raid", "RaidGroupDisplayType", DISPLAY.CombineGroupsVertical)
    SetEditMode("Raid", "ViewRaidSize", nil)
    groupKind, roster.raid = nil, {}
    Tick()
    ScarletUI:ApplyRaidFrameLayout()
    mock.wait(0)
    for name in pairs(calls) do calls[name] = before[name] end
end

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
assert(button.unit == "party1" and button:GetAttribute("*type2") == "togglemenu")
local auraUnit, container = AuraUnit(button)
assert(auraUnit == "party1" and button.privateAuraUnit == "party1", "the button got its aura anchor")
-- v1.21.3's error 1 ("Container frame already has an OnAttributeChanged
-- script"): Blizzard's private aura UI claims the container's script, so ours
-- is a child of the button and the button keeps our script.
assert(container ~= button and container.parent == button and container.allPoints == button)
assert(container:GetAttribute("group-type") == CompactRaidGroupTypeEnum.Party and container:GetScript("OnAttributeChanged"))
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
button.OnEvent(button, "GROUP_ROSTER_UPDATE"); mock.wait(0) -- copies the options again
assert(HealthColor() == "0,1,0", "class colors off: the friendly color")
DefaultCompactUnitFrameOptions.healthBarColorOverride = { r = 0.2, g = 0.3, b = 0.4 }
button.OnEvent(button, "GROUP_ROSTER_UPDATE"); mock.wait(0)
assert(HealthColor() == "0.2,0.3,0.4", "the override")
DefaultCompactUnitFrameOptions.useClassColors, DefaultCompactUnitFrameOptions.healthBarColorOverride = true, nil
button.OnEvent(button, "GROUP_ROSTER_UPDATE"); mock.wait(0)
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
button.OnEvent(button, "GROUP_ROSTER_UPDATE"); mock.wait(0) -- copies the options again
assert(Status(38) == "-62" and button.statusText.alpha == 1)
assert(Status(100) == "-0" and button.statusText.alpha == 0, "hidden at full health")
DefaultCompactUnitFrameOptions.healthText = "health"
button.OnEvent(button, "GROUP_ROSTER_UPDATE"); mock.wait(0)
assert(Status(38) == 38 and button.statusText.alpha == 1)
DefaultCompactUnitFrameOptions.displayStatusText = false
button.OnEvent(button, "GROUP_ROSTER_UPDATE"); mock.wait(0)
assert(not (Status(38) and button.statusText.shown))
DefaultCompactUnitFrameOptions.displayStatusText, DefaultCompactUnitFrameOptions.healthText = true, "perc"
button.OnEvent(button, "GROUP_ROSTER_UPDATE"); mock.wait(0)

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
assert(printed[1]:find("(in OnEvent UNIT_DISTANCE_CHECK_UPDATE, CompactUnitFrame_UpdateDistance)", 1, true),
    "the line names our entry point and what it ran")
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
assert(button.privateAuraUnit == nil and AuraUnit(button) == nil, "off party1, and failed on party2")
assert(#printed == 3 and printed[3]:find("moving auras to a new unit in combat failed", 1, true))
assert(#mock.errors == errors + 1, "an expected failure skips the error handler")
Assign(button, "party1") -- back again; the move is off now and skipped
button.OnEvent(button, "GROUP_ROSTER_UPDATE"); mock.wait(0) -- in combat: displays only
assert(calls.setup == setups and AuraUnit(button) == nil and #printed == 3)
mock.combat(false)
broken.aura = false
Fire("PLAYER_REGEN_ENABLED")
assert(button.privateAuraUnit == "party1" and AuraUnit(button) == "party1", "the forced update anchors again")
assert(calls.setup == setups + 1)
assert(button:GetAttribute("*type2") == "togglemenu" and not calls.healPrediction)
for name in pairs(calls) do assert(not name:find("protected in combat"), name) end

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
assert(printed[5]:find("(in OnEvent UNIT_AURA, CompactUnitFrame_OnEvent)", 1, true))

printed = {}
ScarletUI:PrintRaidFramesReport()
local text = table.concat(printed, "\n")
assert(printed[1] == "Raid frames: on.")
assert(not text:find("Mode:", 1, true), "one mode: ours replace Blizzard's")
for _, display in ipairs({ "center icons", "distance check", "moving auras to a new unit in combat (failed 1x)" }) do
    assert(text:find("Off: " .. display, 1, true), display)
end
for _, display in ipairs({ "range fading", "status text", "heal prediction", "health bar color", "name" }) do
    assert(not text:find("Off: " .. display, 1, true), display)
end
assert(text:find("Blocked: Show() (2x)", 1, true) and not text:find("Hide()", 1, true))
assert(text:find("Other error (2x):", 1, true) and text:find("something else (in OnEvent UNIT_AURA, CompactUnitFrame_OnEvent)", 1, true))
assert(text:find("the center icons broke (in OnEvent UNIT_DISTANCE_CHECK_UPDATE, CompactUnitFrame_UpdateDistance)", 1, true))
-- Redone: the one above, Group 6 filling with Anchor Corner Bottom Left,
-- and the player's button after Edit Mode closed in combat (FollowWoW), and
-- the five units Group 4 got just before combat, drawn in it ("In combat the
-- groups wait").
assert(text:find("Group changes in combat: 3, redone after combat: " .. 8 + extraRedone .. ".", 1, true))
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
assert(AuraUnit(button) == "party1")
Fire("PLAYER_REGEN_DISABLED")
mock.combat(true)
Assign(button, "party3")
assert(button.unit == "party3" and AuraUnit(button) == nil, "no private auras from the last unit")
mock.combat(false)
Fire("PLAYER_REGEN_ENABLED")
assert(AuraUnit(button) == "party3" and button.privateAuraUnit == "party3")

-- A unit in a vehicle shows the vehicle. A full-update event in combat marks
-- the button for a redo when combat ends, and the redo keeps the vehicle.
vehicles.party3 = "partypet3"
button.OnEvent(button, "UNIT_ENTERED_VEHICLE", "party3")
mock.wait(0)
assert(button.unit == "party3" and button.displayedUnit == "partypet3" and button:GetAttribute("unit") == "partypet3")
Fire("PLAYER_REGEN_DISABLED")
mock.combat(true)
button.OnEvent(button, "GROUP_ROSTER_UPDATE"); mock.wait(0)
mock.combat(false)
Fire("PLAYER_REGEN_ENABLED")
assert(button.displayedUnit == "partypet3", "the redo after combat keeps the vehicle")
for name in pairs(calls) do assert(not name:find("protected in combat"), name) end

-- A party becomes a 40-player raid (2026-12-19: one GROUP_ROSTER_UPDATE took
-- 274 ms in our handler: the relayout gave every button its new unit, and
-- each one's full update ran then). Charged on a simulated clock: Blizzard's
-- setup 2 ms, a button's displays 0.3 ms, what SetUnit still does at once
-- (events, auras off) 0.1 ms, and our relayout 0.1 ms a header. The
-- client's burst, three times in one frame: the headers' own update (the
-- driver's tick), every button's full-update event, our handler. One roster
-- pass for the burst, every frame under 5 ms, each button drawn once, and
-- Blizzard's setup only where the setup can differ: the healers (the power
-- bar). Then each group shows its five, with their displays and private
-- auras. In combat: displays only, nothing protected, the setups and the
-- layout once combat ends. A re-sort in a full raid draws the two buttons
-- with new units before refreshing the rest.
do
    local callsAt = {}
    for name, count in pairs(calls) do callsAt[name] = count end
    SetEditMode("Raid", "RaidGroupDisplayType", DISPLAY.SeparateGroupsVertical)
    local function Party()
        groupKind, roster.party, roster.raid = "party", { "player", "party1", "party2", "party3", "party4" }, {}
        Tick()
        ScarletUI:ApplyRaidFrameLayout()
        mock.wait(0)
    end
    Party()
    for i = 1, 40, 5 do roles["raid" .. i] = "HEALER" end
    local setups, drawn, order, layouts = {}, {}, {}, 0
    local real = { setup = DefaultCompactUnitFrameSetup, role = CompactUnitFrame_UpdateRoleIcon,
        apply = ScarletUI.ApplyRaidFrameLayout, register = CompactUnitFrame_RegisterEvents,
        unregister = CompactUnitFrame_UnregisterEvents }
    -- Every widget call and line of the addon's own work advances the clock
    -- (mock.simulate), with Blizzard's calls below charged by hand on top.
    mock.simulate()
    DefaultCompactUnitFrameSetup = function(frame)
        mock.charge(2)
        setups[frame] = (setups[frame] or 0) + 1
        real.setup(frame)
    end
    CompactUnitFrame_UpdateRoleIcon = function(frame) -- once in each button's displays
        mock.charge(0.3)
        order[#order + 1] = { frame, drawn[frame] ~= frame.unit }
        drawn[frame] = frame.unit
        real.role(frame)
    end
    CompactUnitFrame_RegisterEvents = function(frame) mock.charge(0.1); return real.register(frame) end
    CompactUnitFrame_UnregisterEvents = function(frame) mock.charge(0.1); return real.unregister(frame) end
    ScarletUI.ApplyRaidFrameLayout = function(...)
        if not InCombatLockdown() then
            layouts = layouts + 1
            mock.charge(0.1 * 12)
        end
        return real.apply(...)
    end
    local buttons = {}
    for _, header in ipairs({ party, raid, unpack(groups) }) do
        local i, b = 1, header:GetAttribute("child1")
        while b do
            buttons[#buttons + 1] = b
            i = i + 1
            b = header:GetAttribute("child" .. i)
        end
    end
    local function Burst()
        return mock.measure(function()
            for _ = 1, 3 do
                Tick()
                for _, b in ipairs(buttons) do if b.unit then b.OnEvent(b, "GROUP_ROSTER_UPDATE") end end
                Fire("GROUP_ROSTER_UPDATE")
            end
            mock.wait(0)
        end)
    end
    local function Raid()
        groupKind, roster.raid = "raid", {}
        for i = 1, 40 do roster.raid[i] = "raid" .. i end
        return Burst()
    end
    local function ShowsRaid(inCombat)
        for k = 1, 8 do
            for i = 1, 5 do
                local b, unit = groups[k]:GetAttribute("child" .. i), "raid" .. (k - 1) * 5 + i
                assert(b.shown and b.unit == unit and b:GetAttribute("unit") == unit, unit)
                assert(drawn[b] == unit, "drawn for " .. unit)
                if not inCombat then
                    assert(AuraUnit(b) == unit, unit .. "'s private auras")
                    assert(setups[b] == (i == 1 and 1 or nil), "Blizzard's setup only for a healer: " .. unit)
                end
            end
        end
        assert(not Lists(party) and not Lists(raid), "the party header hides; the combined one lists nobody")
    end
    local errors = #mock.errors
    local cost = Raid()
    assert(cost.fired["raid frames roster change"] == 1, "one roster pass for the burst")
    assert(cost.longest < 5, "a frame took " .. cost.longest .. " ms")
    assert(#cost.frames > 3, "spread over frames: " .. #cost.frames)
    assert(layouts == 1, layouts)
    ShowsRaid()
    -- A re-sort: raid1 and raid2 swap buttons. Those two first, then the refreshes.
    order = {}
    roster.raid[1], roster.raid[2] = "raid2", "raid1"
    cost = Burst()
    assert(cost.longest < 5, "a frame took " .. cost.longest .. " ms")
    assert(order[1][2] and order[2][2] and order[1][1].unit and order[2][1].unit, "the new units first")
    assert(#order >= 40, #order)
    for i = 3, #order do assert(not order[i][2], "then refreshes only") end
    assert(groups[1]:GetAttribute("child1").unit == "raid2" and drawn[groups[1]:GetAttribute("child1")] == "raid2")
    assert(drawn[groups[1]:GetAttribute("child2")] == "raid1")
    roster.raid[1], roster.raid[2] = "raid1", "raid2"
    Burst()
    -- In combat.
    Party()
    setups, drawn, layouts = {}, {}, 0
    Fire("PLAYER_REGEN_DISABLED")
    mock.combat(true)
    cost = Raid()
    assert(cost.fired["raid frames roster change"] == 1 and cost.longest < 5, cost.longest)
    assert(next(setups) == nil and layouts == 0, "no setup or layout in combat")
    ShowsRaid(true)
    for name in pairs(calls) do assert(not name:find("protected in combat"), name) end
    mock.combat(false)
    Fire("PLAYER_REGEN_ENABLED")
    for _, b in ipairs(buttons) do assert((setups[b] or 0) <= 1, "one setup at most after combat") end
    for k = 1, 8 do
        for i = 1, 5 do
            local b, unit = groups[k]:GetAttribute("child" .. i), "raid" .. (k - 1) * 5 + i
            assert(AuraUnit(b) == unit and setups[b] == 1, unit .. " redone in full after combat")
        end
    end
    assert(layouts == 1, "the layout once combat ends: " .. layouts)
    assert(#mock.errors == errors, tostring(mock.errors[#mock.errors]))
    mock.simulate(false)
    DefaultCompactUnitFrameSetup, CompactUnitFrame_UpdateRoleIcon = real.setup, real.role
    CompactUnitFrame_RegisterEvents, CompactUnitFrame_UnregisterEvents = real.register, real.unregister
    ScarletUI.ApplyRaidFrameLayout = real.apply
    for i = 1, 40, 5 do roles["raid" .. i] = nil end
    SetEditMode("Raid", "RaidGroupDisplayType", DISPLAY.CombineGroupsVertical)
    groupKind, roster.party = nil, {}
    Tick()
    ScarletUI:ApplyRaidFrameLayout()
    mock.wait(0)
    for name in pairs(calls) do calls[name] = callsAt[name] end
end

-- The options page: the switch first, labelled experimental, the rest locked until it is on.
local page = ScarletUI:Options().args.raidFramesSettings
assert(page and page.name == "Raid Frames" and page.type == "group")
local switch = page.args.enabled
assert(switch.type == "toggle" and switch.order == 0 and switch.name == "Raid Frames (experimental)")
assert(switch.desc:find("Needs a reload", 1, true) and switch.desc:find("/sui raidframes", 1, true))
-- Four controls, in this order.
local controls = {}
for key, option in pairs(page.args) do controls[#controls + 1] = { key, option.order } end
table.sort(controls, function(a, b) return a[2] < b[2] end)
for i, key in ipairs({ "enabled", "anchorCorner", "smallRaidVertical", "groupRoles" }) do
    assert(controls[i] and controls[i][1] == key, key)
end
assert(#controls == 4)

-- Sort Groups by Role, last: each raid group by role with separate groups.
local sort = page.args.groupRoles
assert(sort.type == "toggle" and sort.name == "Sort Groups by Role")
sort.set(nil, true)
assert(sort.get() == true and groups[1]:GetAttribute("groupBy") == "ASSIGNEDROLE" and party:GetAttribute("groupBy") == nil)
sort.set(nil, false)
assert(settings.groupRoles == false and groups[1]:GetAttribute("groupBy") == nil and raid:GetAttribute("groupBy") == "GROUP")
assert(not sort.disabled())
settings.enabled = false
assert(sort.disabled())
settings.enabled = true

-- A new session in the owner's setup, migrated to Anchor Corner Bottom Right
-- with Vertical Groups in Small Raids: Edit Mode's point TOPLEFT (here at
-- 320, 600), Separate Groups Horizontal, View Raid Size 40. A stale
-- keepBlizzard (ScarletUI.lua clears it) changes nothing: ours replace
-- Blizzard's, the two reparents the only calls on Blizzard's frames.
local calledBefore = #blizzardCalls
dofile("Modules/RaidFrames.lua")
settings = ScarletUI.db.global.raidFrames
settings.enabled, settings.keepBlizzard = true, true
settings.anchorCorner, settings.smallRaidVertical = "BOTTOMRIGHT", true
looks.CompactRaidFrameContainer.GetPoint = { "TOPLEFT", manager, "BOTTOMRIGHT", 300, 200 }
SetEditMode("Raid", "RaidGroupDisplayType", DISPLAY.SeparateGroupsHorizontal)
SetEditMode("Raid", "ViewRaidSize", Enum.ViewRaidSize.Forty)
-- A reload before Edit Mode has anchored PartyFrame (no point yet): no error,
-- the party stays on screen at its holder's starting spot, on the holder's
-- point, and takes Edit Mode's point when its layout pass follows.
looks.PartyFrame.GetPoint = {}
printed, mock.errors = {}, {}
ScarletUI:SetupRaidFrames()
assert(ScarletUI:RaidFramesReady() and ScarletUIRaidFramesAnchor == nil)
assert(#printed == 0 and #mock.errors == 0, #printed .. " " .. tostring(printed[1]))
local partyHolderFrame = ScarletUIPartyHeader.points[1][2]
local start = partyHolderFrame.points[1]
assert(start[1] == "TOPLEFT" and start[2] == UIParent and start[3] == "TOPLEFT" and start[4] == 40 and start[5] == -200)
assert(ScarletUIPartyHeader.points[1][1] == "TOPLEFT" and ScarletUIPartyHeader.points[1][3] == "TOPLEFT")
looks.PartyFrame.GetPoint = { "TOPLEFT", manager, "TOPRIGHT", 30, -170 }
ScarletUI:ApplyRaidFrameLayout()
assert(partyHolderFrame.points[1][3] == "BOTTOMLEFT", "the party follows Edit Mode's point once it has one")
assert(#blizzardCalls == calledBefore + 2 and blizzardCalls[calledBefore + 1][1] == "PartyFrame:SetParent")
assert(blizzardCalls[calledBefore + 2][1] == "CompactRaidFrameContainer:SetParent")
calledBefore = #blizzardCalls
local function Close(a, b, what) assert(math.abs(a - b) < 1e-6, what .. ": " .. a .. " is not " .. b) end
local RIGHT, BOTTOM = 320 + 5 * 102, 600 - 8 * (TITLE + 40)
local function SessionRaid(n)
    roster.raid = {}
    for i = 1, n do roster.raid[i] = "raid" .. i end
    Tick()
    Fire("GROUP_ROSTER_UPDATE")
    mock.wait(0)
end
groupKind = "raid"
SessionRaid(10)
local _, b2, r2 = Rect(ScarletUIRaidGroup2)
Close(r2, RIGHT, "Group 2 in the corner")
Close(b2, BOTTOM, "Group 2's bottom")
-- In combat no code runs: a group that fills (Group 3, the 15th player) grows
-- up and left from the corner, pushing Groups 1 and 2 left; the switch to
-- Edit Mode's layout waits for combat to end, and back the same way.
Fire("PLAYER_REGEN_DISABLED")
mock.combat(true)
SessionRaid(15)
assert(ScarletUIRaidGroup1:GetAttribute("point") == "TOP" and ScarletUIRaidGroup3:GetAttribute("child1"):IsShown())
local l3, b3, r3 = Rect(ScarletUIRaidGroup3)
assert(math.abs(r3 - RIGHT) <= 0.1 + 1e-9, "Group 3 in the corner, 0.1 past it")
Close(b3, BOTTOM, "Group 3's bottom")
Close(select(3, Rect(ScarletUIRaidGroup2)), l3, "Group 2 against Group 3")
Close(select(3, Rect(ScarletUIRaidGroup1)), select(1, Rect(ScarletUIRaidGroup2)), "Group 1 against Group 2")
mock.combat(false)
Fire("PLAYER_REGEN_ENABLED")
mock.wait(0)
assert(ScarletUIRaidGroup1:GetAttribute("point") == "LEFT", "11 or more: Edit Mode's rows when combat ends")
Fire("PLAYER_REGEN_DISABLED")
mock.combat(true)
SessionRaid(10)
assert(ScarletUIRaidGroup1:GetAttribute("point") == "LEFT")
mock.combat(false)
Fire("PLAYER_REGEN_ENABLED")
mock.wait(0)
assert(ScarletUIRaidGroup1:GetAttribute("point") == "TOP")
Close(select(3, Rect(ScarletUIRaidGroup2)), RIGHT, "back at 10")
-- Rows: a group that fills in combat grows left from the right edge.
SessionRaid(23)
local l5, b5, r5 = Rect(ScarletUIRaidGroup5)
Close(r5, RIGHT, "Group 5's right")
Fire("PLAYER_REGEN_DISABLED")
mock.combat(true)
SessionRaid(24)
local l5b, b5b, r5b = Rect(ScarletUIRaidGroup5)
Close(r5b, RIGHT, "still on the right")
Close(l5b, l5 - 102, "a frame more on the left")
Close(b5b, b5, "the same row")
mock.combat(false)
Fire("PLAYER_REGEN_ENABLED")
mock.wait(0)
-- Edit Mode open: ours hide, Blizzard's show (their holders are on Edit Mode's window).
EnterEditMode()
assert(ScarletUIRaidGroup1.drivers["state-visibility"] == "hide")
ExitEditMode()
mock.wait(0)
assert(ScarletUIRaidGroup1.drivers["state-visibility"] == RAID_SHOWN)
assert(#blizzardCalls == calledBefore, "nothing calls Blizzard's frames but reads")
settings.anchorCorner, settings.smallRaidVertical, settings.keepBlizzard = "TOPLEFT", false, nil
looks.CompactRaidFrameContainer.GetPoint = { "TOPLEFT", manager, "TOPRIGHT", 30, -150 }
SetEditMode("Raid", "RaidGroupDisplayType", DISPLAY.CombineGroupsVertical)
SetEditMode("Raid", "ViewRaidSize", nil)
roster.raid = {} -- emptied while still a raid: a hidden header keeps its units
Tick()
groupKind = nil
Tick()
ScarletUI:ApplyRaidFrameLayout()
mock.wait(0)

-- WoW's settings changed: ours follow a frame after Blizzard's, with no
-- reload. Edit Mode's events, its EditMode.Exit callback, and a raid CVar
-- (here class colors off, which Blizzard_CUFProfiles puts in the option table).
local function Follows(trigger)
    SetEditMode("Raid", "RaidGroupDisplayType", DISPLAY.SeparateGroupsHorizontal)
    trigger()
    assert(ScarletUIRaidHeader:GetAttribute("showRaid"), "not before the next frame")
    mock.wait(0)
    assert(not ScarletUIRaidHeader:GetAttribute("showRaid") and ScarletUIRaidGroup1:GetAttribute("point") == "LEFT")
    SetEditMode("Raid", "RaidGroupDisplayType", DISPLAY.CombineGroupsVertical)
    trigger()
    local pending = mock.pending()
    trigger() -- one follow for both
    assert(mock.pending() == pending, "one follow")
    mock.wait(0)
    assert(ScarletUIRaidHeader:GetAttribute("showRaid") and ScarletUIRaidHeader:GetAttribute("point") == "TOP")
end
Follows(function() Fire("EDIT_MODE_LAYOUTS_UPDATED") end)
Follows(function() Fire("PLAYER_SPECIALIZATION_CHANGED", "player") end)
Follows(ExitEditMode)
Follows(function() Fire("CVAR_UPDATE", "raidFramesDisplayClassColor", "0") end)
mock.wait(1) -- the combat group check left by a roster change in combat above
Fire("PLAYER_SPECIALIZATION_CHANGED", "party1")
Fire("CVAR_UPDATE", "nameplateShowAll", "1")
assert(mock.pending() == 0, "another player's spec and other CVars: nothing")
local follower = ScarletUIPartyHeader:GetAttribute("child1")
DefaultCompactUnitFrameOptions.useClassColors = false
Fire("CVAR_UPDATE", "raidFramesDisplayClassColor", "0")
mock.wait(0)
assert(follower.optionTable.useClassColors == false, "the copy follows Blizzard's options")
DefaultCompactUnitFrameOptions.useClassColors = true
-- In combat the CVars' options apply at once, the layout when combat ends.
local setups = calls.setup
Fire("PLAYER_REGEN_DISABLED")
mock.combat(true)
DefaultCompactUnitFrameOptions.useClassColors = false
SetEditMode("Raid", "RaidGroupDisplayType", DISPLAY.SeparateGroupsHorizontal)
ExitEditMode()
mock.wait(0)
assert(follower.optionTable.useClassColors == false and calls.setup == setups, "no protected setup in combat")
assert(ScarletUIRaidHeader:GetAttribute("showRaid"))
mock.combat(false)
Fire("PLAYER_REGEN_ENABLED")
assert(not ScarletUIRaidHeader:GetAttribute("showRaid") and ScarletUIRaidGroup1:GetAttribute("showRaid"))
DefaultCompactUnitFrameOptions.useClassColors = true
SetEditMode("Raid", "RaidGroupDisplayType", DISPLAY.CombineGroupsVertical)
ExitEditMode()
mock.wait(0)
assert(follower.optionTable.useClassColors == true and calls.setup > setups)
-- Edit Mode's sample center icons (CompactUnitFrame_GetCenterStatusIconState
-- gives every frame a random one while Edit Mode is open) stay off ours, and
-- on exit, in or out of combat, every button's center icons show real state.
local function UnitButtons()
    local list = {}
    for _, name in ipairs({ "ScarletUIPartyHeader", "ScarletUIRaidHeader" }) do
        local i, child = 1, _G[name]:GetAttribute("child1")
        while child do
            if child.unit then list[#list + 1] = child end
            i = i + 1
            child = _G[name]:GetAttribute("child" .. i)
        end
    end
    for k = 1, 8 do
        for i = 1, 5 do
            local b = _G["ScarletUIRaidGroup" .. k .. "UnitButton" .. i]
            if b and b.unit then list[#list + 1] = b end
        end
    end
    return list
end
groupKind, roster.party = "party", { "player", "party1", "party2" }
Tick()
local shownUnits = UnitButtons()
assert(#shownUnits == 3)
errors = #mock.errors
for _, inCombat in ipairs({ false, true }) do
    if inCombat then Fire("PLAYER_REGEN_DISABLED") mock.combat(true) end
    EditModeManagerFrame.editModeActive = true
    for _, b in ipairs(shownUnits) do
        b.centerStatusIcon:Show() -- one shown before Edit Mode opened, as the released build left them
        b.OnEvent(b, "UNIT_PHASE", b.unit)
        assert(not b.centerStatusIcon.shown, "no sample icon on " .. b.unit)
    end
    SetEditMode("Raid", "SortPlayersBy", SORT.Alphabetical) -- a change, saved while Edit Mode is open
    Fire("EDIT_MODE_LAYOUTS_UPDATED")
    mock.wait(0)
    for _, b in ipairs(shownUnits) do assert(not b.centerStatusIcon.shown, "still none on " .. b.unit) end
    for _, b in ipairs(shownUnits) do b.centerStatusIcon:Show() end
    local before = calls.centerIcons or 0
    ExitEditMode()
    mock.wait(0)
    assert(calls.centerIcons >= before + #shownUnits, "every button's center icons, again")
    for _, b in ipairs(shownUnits) do assert(not b.centerStatusIcon.shown, "real state on " .. b.unit) end
    SetEditMode("Raid", "SortPlayersBy", SORT.Group)
    Fire("EDIT_MODE_LAYOUTS_UPDATED")
    mock.wait(0)
    if inCombat then mock.combat(false) Fire("PLAYER_REGEN_ENABLED") end
end
assert(#mock.errors == errors, tostring(mock.errors[#mock.errors]))
groupKind, roster.party = nil, {}
Tick()
-- A reload in combat in a 10-player raid: nothing is made until combat ends
-- (every step is protected), and Blizzard's frames, untouched, show the group
-- meanwhile. The header makes and lays out its buttons in its own update
-- only, run securely by its attribute changes and its state driver.
dofile("Modules/RaidFrames.lua")
ScarletUI.db.global.raidFrames.enabled = true
groupKind = "raid"
for i = 1, 10 do roster.raid[i] = "raid" .. i end
local made = created
errors = #mock.errors
Fire("PLAYER_REGEN_DISABLED")
mock.combat(true)
local touched = #blizzardCalls
ScarletUI:SetupRaidFrames()
assert(not ScarletUI:RaidFramesReady() and created == made, "nothing made in combat")
assert(#blizzardCalls == touched and #mock.errors == errors, "Blizzard's frames stay in use")
printed = {}
ScarletUI:PrintRaidFramesReport()
assert(printed[1] == "Raid frames: waiting for combat to end.")
mock.combat(false)
Fire("PLAYER_REGEN_ENABLED")
local function RaidButton(i) return _G["ScarletUIRaidHeaderUnitButton" .. i] end
assert(ScarletUI:RaidFramesReady() and ScarletUIRaidHeader.shown and not ScarletUIPartyHeader.shown)
assert(RaidButton(1).unit == "raid1" and RaidButton(10).unit == "raid10" and not RaidButton(11).shown)
assert(AuraUnit(RaidButton(1)) == "raid1" and #mock.errors == errors, "no container error, no other error")

-- v1.21.3's error 2: in combat a roster change reached the header's update
-- from the state driver's tick, and the client blocked its SetPoint on the
-- first button: the run was tainted. Now the header gives the new member a
-- button in combat, and our code on it makes no protected call.
Fire("PLAYER_REGEN_DISABLED")
mock.combat(true)
roster.raid[11] = "raid11"
Tick()
mock.wait(0) -- its update, in the next frames
assert(RaidButton(11).shown and RaidButton(11).unit == "raid11" and RaidButton(11).points[1][2] == RaidButton(10))
assert(AuraUnit(RaidButton(11)) == "raid11", "its private auras moved with it")
roster.raid[11] = nil
Tick()
assert(not RaidButton(11).shown and RaidButton(11).unit == nil and AuraUnit(RaidButton(11)) == nil)
mock.combat(false)
Fire("PLAYER_REGEN_ENABLED")
assert(#mock.errors == errors)
-- Out of combat the buttons swap units through the header too: our script on
-- each button outlives every anchor move (Blizzard's clears the container's).
roster.raid[1], roster.raid[2] = "raid2", "raid1"
Tick()
mock.wait(0)
assert(RaidButton(1).unit == "raid2" and RaidButton(2).unit == "raid1" and AuraUnit(RaidButton(1)) == "raid2")
roster.raid[1], roster.raid[2] = "raid1", "raid2"
Tick()
mock.wait(0)
assert(RaidButton(1).unit == "raid1" and AuraUnit(RaidButton(1)) == "raid1" and #mock.errors == errors)
-- A layout change lays the raid out again, by the header's own update.
local updates = ScarletUIRaidHeader.updates
SetEditMode("Raid", "RaidGroupDisplayType", DISPLAY.CombineGroupsHorizontal)
ScarletUI:ApplyRaidFrameLayout()
assert(ScarletUIRaidHeader.updates == updates + 1 and RaidButton(1).points[1][1] == "LEFT")
SetEditMode("Raid", "RaidGroupDisplayType", DISPLAY.CombineGroupsVertical)
ScarletUI:ApplyRaidFrameLayout()

-- Sort Players By, from Edit Mode. The header sorts, by its own attributes.
-- Shows: the units a header's buttons show in order; each one's private
-- auras follow it, and a button without a unit has none.
local function Shows(name, count)
    mock.wait(0) -- the buttons' updates come in the frames after a unit change
    local list = {}
    for i = 1, count do
        local b = _G[name .. "UnitButton" .. i]
        if b.unit then
            assert(b.shown and b:GetAttribute("unit") == b.unit and AuraUnit(b) == b.unit, name .. i)
            list[#list + 1] = b.unit
        else
            assert(AuraUnit(b) == nil, name .. i)
        end
    end
    return table.concat(list, ",")
end
local function GroupsShow(from, expected)
    for k = from, 8 do assert(Shows("ScarletUIRaidGroup" .. k, 5) == (expected[k] or ""), "group " .. k) end
end
-- An Edit Mode change, saved: ours follow a frame later.
local function EditModeChange(system, setting, value)
    SetEditMode(system, setting, value)
    Fire("EDIT_MODE_LAYOUTS_UPDATED")
    mock.wait(0)
end
local groupRoles = ScarletUI:Options().args.raidFramesSettings.args.groupRoles
settings = ScarletUI.db.global.raidFrames
for unit, role in pairs({ raid1 = "DAMAGER", raid2 = "HEALER", raid3 = "TANK", raid4 = "NONE", raid5 = "DAMAGER",
    raid6 = "HEALER", raid7 = "DAMAGER", raid8 = "TANK", raid9 = "DAMAGER", raid10 = "HEALER" }) do
    roles[unit] = role
end
for unit, name in pairs({ raid1 = "Kara", raid2 = "Bo", raid3 = "Ty", raid4 = "Al", raid5 = "Mo", raid6 = "Cy",
    raid7 = "Di", raid8 = "Ed", raid9 = "Fi", raid10 = "Gus", player = "Me", party1 = "Zo", party2 = "Ann" }) do
    names[unit] = name
end
errors = #mock.errors
-- Combined groups, by group: the raid header in raid group, then raid index order; the groups list nobody.
assert(Shows("ScarletUIRaidHeader", 40) == "raid1,raid2,raid3,raid4,raid5,raid6,raid7,raid8,raid9,raid10")
GroupsShow(1, {})
-- By role: tanks, healers, damage, no role, each by name, as Blizzard's CRFSort_Role.
EditModeChange("Raid", "SortPlayersBy", SORT.Role)
assert(ScarletUIRaidHeader:GetAttribute("groupBy") == "ASSIGNEDROLE" and ScarletUIRaidHeader:GetAttribute("sortMethod") == "NAME")
assert(ScarletUIRaidHeader:GetAttribute("groupingOrder") == "TANK,HEALER,DAMAGER,NONE")
assert(Shows("ScarletUIRaidHeader", 40) == "raid8,raid3,raid2,raid6,raid10,raid7,raid9,raid1,raid5,raid4")
-- Alphabetical: by name.
EditModeChange("Raid", "SortPlayersBy", SORT.Alphabetical)
assert(ScarletUIRaidHeader:GetAttribute("groupBy") == nil)
assert(Shows("ScarletUIRaidHeader", 40) == "raid4,raid2,raid6,raid7,raid8,raid9,raid10,raid1,raid5,raid3")
EditModeChange("Raid", "SortPlayersBy", SORT.Group)
-- Separate groups: each group in raid index order, as Blizzard's group frames
-- (Sort Players By is Edit Mode's for combined groups only); the raid header lists nobody.
EditModeChange("Raid", "RaidGroupDisplayType", DISPLAY.SeparateGroupsVertical)
assert(Shows("ScarletUIRaidHeader", 40) == "")
GroupsShow(1, { "raid1,raid2,raid3,raid4,raid5", "raid6,raid7,raid8,raid9,raid10" })
-- Ours on top: Sort Groups by Role.
groupRoles.set(nil, true)
GroupsShow(1, { "raid3,raid2,raid1,raid5,raid4", "raid8,raid6,raid10,raid7,raid9" })
-- A party: Edit Mode's Party Frames Sort Players By; the player, who has no unit number, first by group.
groupKind, roster.party = "party", { "player", "party1", "party2" }
roles.player, roles.party1, roles.party2 = "DAMAGER", "HEALER", "TANK"
Tick()
assert(ScarletUIPartyHeader.shown and not Lists(ScarletUIRaidHeader))
assert(ScarletUIPartyHeader:GetAttribute("groupBy") == nil and Shows("ScarletUIPartyHeader", 5) == "player,party1,party2")
EditModeChange("Party", "SortPlayersBy", SORT.Role)
assert(ScarletUIPartyHeader:GetAttribute("groupBy") == "ASSIGNEDROLE" and Shows("ScarletUIPartyHeader", 5) == "party2,party1,player")
EditModeChange("Party", "SortPlayersBy", SORT.Alphabetical)
assert(Shows("ScarletUIPartyHeader", 5) == "party2,player,party1")
EditModeChange("Party", "SortPlayersBy", SORT.Group)
assert(ScarletUIPartyHeader:GetAttribute("groupingOrder") == nil and Shows("ScarletUIPartyHeader", 5) == "player,party1,party2")
-- A role change in combat: the group's header sorts again in its own update,
-- and our code on the buttons makes no protected call.
groupKind = "raid"
Tick()
GroupsShow(1, { "raid3,raid2,raid1,raid5,raid4", "raid8,raid6,raid10,raid7,raid9" })
Fire("PLAYER_REGEN_DISABLED")
mock.combat(true)
roles.raid1 = "TANK"
Tick()
GroupsShow(1, { "raid1,raid3,raid2,raid5,raid4", "raid8,raid6,raid10,raid7,raid9" })
-- An Edit Mode change in combat waits for combat to end, then one update for each shown header.
EditModeChange("Raid", "RaidGroupDisplayType", DISPLAY.CombineGroupsVertical)
EditModeChange("Raid", "SortPlayersBy", SORT.Role)
assert(not ScarletUIRaidHeader:GetAttribute("showRaid") and ScarletUIRaidGroup1:GetAttribute("showRaid"))
local before = {}
for _, name in ipairs({ "ScarletUIPartyHeader", "ScarletUIRaidHeader" }) do before[name] = _G[name].updates or 0 end
for k = 1, 8 do before["ScarletUIRaidGroup" .. k] = _G["ScarletUIRaidGroup" .. k].updates end
mock.combat(false)
Fire("PLAYER_REGEN_ENABLED")
assert(ScarletUIRaidHeader:GetAttribute("groupBy") == "ASSIGNEDROLE" and not ScarletUIRaidGroup1:GetAttribute("showRaid"))
for name, count in pairs(before) do
    assert(_G[name].updates == count + (name == "ScarletUIPartyHeader" and 0 or 1), name)
end
assert(Shows("ScarletUIRaidHeader", 40) == "raid8,raid1,raid3,raid2,raid6,raid10,raid7,raid9,raid5,raid4")
GroupsShow(1, {})
for name in pairs(calls) do assert(not name:find("protected in combat"), name) end
assert(#mock.errors == errors)
EditModeChange("Raid", "SortPlayersBy", SORT.Group)
groupRoles.set(nil, false)
assert(Shows("ScarletUIRaidHeader", 40) == "raid1,raid2,raid3,raid4,raid5,raid6,raid7,raid8,raid9,raid10")
roles = {}

-- The client names the add-on whose code tainted a blocked call (Attune, whose
-- AceAddon ran our setup at login): a call on our frame counts as ours.
printed = {}
Fire("ADDON_ACTION_BLOCKED", "Attune", "ScarletUIRaidHeaderUnitButton1:SetPoint()")
local function Printed(pattern)
    for _, line in ipairs(printed) do if line:find(pattern, 1, true) then return true end end
end
assert(Printed("Blizzard blocked ScarletUIRaidHeaderUnitButton1:SetPoint() in combat"))
printed = {}
ScarletUI:PrintRaidFramesReport()
assert(Printed("- Blocked: ScarletUIRaidHeaderUnitButton1:SetPoint() (1x)"))

-- An error that escapes one of our entry points (here OnAttributeChanged, on a
-- button without its health bar) is reported, and later blocked calls are not
-- named as in it.
local button, errors = RaidButton(1), #mock.errors
local healthBar, unit = button.healthBar, button:GetAttribute("unit")
button.healthBar = nil
button:SetAttribute("unit", "raid9")
button.healthBar = healthBar
button:SetAttribute("unit", unit)
assert(#mock.errors == errors + 1 and mock.errors[#mock.errors]:find("RaidFrames.lua:%d+: attempt to index field .healthBar."))
printed = {}
Fire("ADDON_ACTION_BLOCKED", "ScarletUI", "ScarletUIRaidHeaderUnitButton2:SetPoint()")
assert(Printed("Blizzard blocked ScarletUIRaidHeaderUnitButton2:SetPoint() in combat"))
mock.errors = {}
groupKind, roster.raid = nil, {}

-- Pets, with WoW's Display Pets (raidOptionDisplayPets, off by default:
-- Blizzard_CompactRaidFrameManager.lua:947): a pet header each for the party
-- and the raid, every button made at setup with Blizzard's mini frame setup
-- and a copy of its options; ours follow the option a frame later.
local cvars = {}
GetCVar = function(name) return cvars[name] end
local partyPets, raidPets = ScarletUIPartyPetHeader, ScarletUIRaidPetHeader
assert(partyPets.template == "SecureGroupPetHeaderTemplate" and raidPets.template == "SecureGroupPetHeaderTemplate")
assert(partyPets:GetAttribute("child5") and not partyPets:GetAttribute("child6") and raidPets:GetAttribute("child40"))
assert(partyPets.drivers["state-visibility"] == PARTY_SHOWN and raidPets.drivers["state-visibility"] == RAID_SHOWN)
local pet = partyPets:GetAttribute("child1")
assert(pet.height == 20 and pet.optionTable ~= DefaultCompactMiniFrameOptions and pet.optionTable.displayName == true)
assert(pet.optionTable.displayStatusText == nil, "Blizzard's pets have no status text")
assert(pet.groupType == CompactRaidGroupTypeEnum.Party and raidPets:GetAttribute("child1").groupType == CompactRaidGroupTypeEnum.Raid)
assert(not partyPets:GetAttribute("showParty") and not raidPets:GetAttribute("showRaid"))
errors = #mock.errors
hasPet.player, hasPet.party2 = true, true
groupKind, roster.party = "party", { "player", "party1", "party2" }
Tick()
assert(Shows("ScarletUIPartyPetHeader", 5) == "", "off: none")
cvars.raidOptionDisplayPets = "1"
Fire("CVAR_UPDATE", "raidOptionDisplayPets", "1")
mock.wait(0)
assert(partyPets:GetAttribute("showParty") and partyPets:GetAttribute("showPlayer") and raidPets:GetAttribute("showRaid"))
assert(Shows("ScarletUIPartyPetHeader", 5) == "pet,partypet2" and Shows("ScarletUIPartyHeader", 5) == "player,party1,party2")
-- Below the party (CompactPartyFrame.lua:66).
local at = partyPets.points[1]
assert(at[1] == "TOPLEFT" and at[2] == ScarletUIPartyHeader and at[3] == "BOTTOMLEFT" and at[4] == 0 and at[5] == 0)
-- By role or name Blizzard sorts the pets by name too (CompactPartyFrame.lua:184).
names.pet, names.partypet2 = "Zed", "Ace"
EditModeChange("Party", "SortPlayersBy", SORT.Alphabetical)
assert(partyPets:GetAttribute("sortMethod") == "NAME" and partyPets:GetAttribute("filterOnPet"))
assert(Shows("ScarletUIPartyPetHeader", 5) == "partypet2,pet")
EditModeChange("Party", "SortPlayersBy", SORT.Group)
-- A pet button updates on its owner's UNIT_PET (a new pet under the same
-- token), registered for the owner, as the event names the owner.
pet = partyPets:GetAttribute("child2")
assert(pet.unit == "partypet2" and pet.unitEvents.UNIT_PET == "party2")
pet:Hide()
pet:Show()
assert(pet.unitEvents.UNIT_PET == "party2", "kept after Blizzard's OnShow and OnHide registration")
-- Its displays redrawn, without Blizzard's setup: that depends on the role only.
local setups, drawn, roleIcon = calls.miniSetup, 0, CompactUnitFrame_UpdateRoleIcon
CompactUnitFrame_UpdateRoleIcon = function(frame) if frame == pet then drawn = drawn + 1 end end
mock.fire("UNIT_PET", "party1")
mock.wait(0)
assert(drawn == 0, "another's pet")
mock.fire("UNIT_PET", "party2")
mock.wait(0)
assert(drawn == 1 and calls.miniSetup == setups)
CompactUnitFrame_UpdateRoleIcon = roleIcon
-- In combat the option waits for combat to end (the header's attributes are protected).
Fire("PLAYER_REGEN_DISABLED")
mock.combat(true)
cvars.raidOptionDisplayPets = "0"
Fire("CVAR_UPDATE", "raidOptionDisplayPets", "0")
mock.wait(0)
assert(partyPets:GetAttribute("showParty"))
mock.combat(false)
Fire("PLAYER_REGEN_ENABLED")
assert(not partyPets:GetAttribute("showParty") and Shows("ScarletUIPartyPetHeader", 5) == "")
-- A raid: the raid's pets in raid index order after the players, a line of their own.
cvars.raidOptionDisplayPets = "1"
hasPet.raid2, hasPet.raid7 = true, true
groupKind = "raid"
for i = 1, 10 do roster.raid[i] = "raid" .. i end
Fire("CVAR_UPDATE", "raidOptionDisplayPets", "1")
mock.wait(0)
Tick()
assert(not partyPets.shown and raidPets.shown and Shows("ScarletUIRaidPetHeader", 40) == "raidpet2,raidpet7")
at = raidPets.points[1]
assert(at[1] == "TOPLEFT" and at[2] == ScarletUIRaidHeader and at[3] == "TOPRIGHT")

-- The raid manager's hide switch (raidOptionIsShown, RaidFrameHiddenModeToggleMixin:OnClick
-- at Blizzard_CompactRaidFrameManager.lua:1389): ours hide as Blizzard's raid
-- frames do, the party's staying (:1027); out of combat.
cvars.raidOptionIsShown = "0"
Fire("CVAR_UPDATE", "raidOptionIsShown", "0")
mock.wait(0)
for _, header in ipairs({ ScarletUIRaidHeader, ScarletUIRaidGroup1, ScarletUIRaidGroup8, raidPets }) do
    assert(header.drivers["state-visibility"] == "hide" and not header.shown, header.name)
end
assert(ScarletUIPartyHeader.drivers["state-visibility"] == PARTY_SHOWN and partyPets.drivers["state-visibility"] == PARTY_SHOWN)
Fire("PLAYER_REGEN_DISABLED")
mock.combat(true)
cvars.raidOptionIsShown = "1"
Fire("CVAR_UPDATE", "raidOptionIsShown", "1")
mock.wait(0)
assert(ScarletUIRaidHeader.drivers["state-visibility"] == "hide", "waits for combat to end")
mock.combat(false)
Fire("PLAYER_REGEN_ENABLED")
assert(ScarletUIRaidHeader.drivers["state-visibility"] == RAID_SHOWN and ScarletUIRaidHeader.shown)
assert(raidPets.drivers["state-visibility"] == RAID_SHOWN)
for name in pairs(calls) do assert(not name:find("protected in combat"), name) end
assert(#mock.errors == errors, tostring(mock.errors[#mock.errors]))
-- The setup's time, for a login hitch.
printed = {}
ScarletUI:PrintRaidFramesReport()
assert(Printed("- Setup took 7 ms.") and not Printed("- Pets:"))
GetCVar = function() return nil end
for unit in pairs(hasPet) do hasPet[unit] = nil end
groupKind, roster.party, roster.raid = nil, {}, {}
Tick()

-- A group that forms in combat: the frames were made and placed alone,
-- before combat, and the headers' own update shows and fills them from the
-- roster, with no protected call of ours. Members join and leave, the party
-- becomes a raid, and leaving hides them, all in combat. A second after each
-- change in combat we check that a player shows on screen; the relayout for
-- the new group waits for combat to end and changes nothing shown.
do
    -- Only this load's handlers: the earlier loads' would check their own frames.
    for event, list in pairs(ScarletUI.eventHandlers) do
        for i = #list, (existing[event] or 0) + 1, -1 do list[i] = nil end
    end
    dofile("Modules/RaidFrames.lua")
    ScarletUI.db.global.raidFrames.enabled = true
    groupKind, roster.party, roster.raid = nil, {}, {}
    -- The reports' fault: the client's [group:party] false in a real party.
    -- Up to v1.39.1 the party's driver hid the header then: the first join of
    -- the session, in combat, below showed no party frame.
    partyConditionFails = true
    printed, errors = {}, #mock.errors
    for name in pairs(calls) do if name:find("protected in combat") then calls[name] = nil end end
    -- Alone, Blizzard's party frame sits on the hidden raid manager, which has
    -- no rect yet: measured from its own point (Blizzard's collapsed manager,
    -- on UIParent's top left; UIParent here is 0 high) and size, ours are
    -- placed where the group will show it.
    local hidden = { GetRect = function() end, GetEffectiveScale = function() return 1 end,
        GetPoint = function() return "TOPLEFT", UIParent, "TOPLEFT", 0, 600 end,
        GetSize = function() return 20, 200 end }
    looks.PartyFrame.GetPoint = { "TOPLEFT", hidden, "TOPRIGHT", 30, -170 }
    ScarletUI:SetupRaidFrames()
    local party, raid = ScarletUIPartyHeader, ScarletUIRaidHeader
    HolderAt(party, 50, 430)
    assert(not Lists(party) and not Lists(raid))
    local function Button(header, i) return header:GetAttribute("child" .. i) end
    local function Change()
        Fire("GROUP_ROSTER_UPDATE")
        Tick()
        mock.wait(0) -- the roster pass and the buttons' updates, in the next frames
    end
    Fire("PLAYER_REGEN_DISABLED")
    mock.combat(true)
    -- Join a party: the manager shows (Blizzard's code), ours show at once.
    looks.PartyFrame.GetPoint = { "TOPLEFT", manager, "TOPRIGHT", 30, -170 }
    groupKind, roster.party = "party", { "player", "party1" }
    Change()
    assert(party.shown and Button(party, 1).shown and Button(party, 1).unit == "player")
    assert(Button(party, 2).shown and Button(party, 2).unit == "party1" and not Button(party, 3).shown)
    mock.wait(1)
    assert(#printed == 0, printed[1])
    HolderAt(party, 50, 430) -- placed before combat
    -- A member joins, another leaves.
    roster.party = { "player", "party1", "party2" }
    Change()
    assert(Button(party, 3).shown and Button(party, 3).unit == "party2")
    roster.party = { "player", "party2" }
    Change()
    assert(Button(party, 2).unit == "party2" and not Button(party, 3).shown and Button(party, 3).unit == nil)
    -- The party becomes a raid.
    groupKind, roster.raid = "raid", { "raid1", "raid2", "raid3" }
    Change()
    assert(not party.shown and raid.shown and Button(raid, 3).shown and Button(raid, 3).unit == "raid3")
    mock.wait(1)
    assert(#printed == 0, printed[1])
    -- Leaving hides them.
    groupKind, roster.party, roster.raid = nil, {}, {}
    Change()
    assert(not Lists(party) and not Lists(raid) and not Lists(ScarletUIRaidGroup1))
    -- Back in a party, the driver slow to tick: an early read is tried again,
    -- and once it shows the party, no warning.
    groupKind, roster.party = "party", { "player", "party1" }
    Fire("GROUP_ROSTER_UPDATE") -- no driver tick yet
    mock.wait(1)
    assert(#printed == 0 and not Lists(party), printed[1])
    Tick()
    mock.wait(5)
    assert(#printed == 0, printed[1])
    -- A group of one (forming while an invite is pending, the others left, an
    -- instance or follower group of one): the driver's [group:party] wants
    -- another member, so the party header hides by design, in a raid of one too.
    groupKind, roster.party = nil, {}
    Change()
    for _, kind in ipairs({ "party", "raid" }) do
        groupKind, roster.party, roster.raid = kind, { "player" }, { "raid1" }
        Fire("GROUP_ROSTER_UPDATE") -- the header stays hidden
        mock.wait(5)
        assert(#printed == 0, printed[1])
        groupKind, roster.party, roster.raid = nil, {}, {}
        Change()
    end
    -- The group changes before the check, with its event still to come: that
    -- event's check reads the new group.
    groupKind, roster.party = "party", { "player", "party1" }
    Fire("GROUP_ROSTER_UPDATE")
    groupKind, roster.raid = "raid", { "raid1", "raid2" }
    mock.wait(5)
    assert(#printed == 0, printed[1])
    Change()
    mock.wait(5)
    assert(#printed == 0 and Lists(raid), printed[1])
    -- A later group change starts the reads over: a party, at once a raid
    -- that the driver shows.
    groupKind, roster.party = nil, {}
    Change()
    groupKind, roster.party = "party", { "player", "party1" }
    Fire("GROUP_ROSTER_UPDATE")
    mock.wait(0.5)
    groupKind, roster.raid = "raid", { "raid1", "raid2" }
    Change()
    mock.wait(5)
    assert(#printed == 0, printed[1])
    groupKind, roster.raid = nil, {}
    Change()
    -- Had the header really stayed hidden, the check says so once, after its
    -- reads, with the group and the header it needs.
    groupKind, roster.party = "party", { "player", "party1" }
    Fire("GROUP_ROSTER_UPDATE") -- no driver tick
    mock.wait(2)
    assert(#printed == 0, "tried again first")
    mock.wait(1)
    assert(#printed == 1 and printed[1] == "Raid frames: after a group change in combat, no party frame shows a player"
        .. " (home group of 2; expected ScarletUIPartyHeader: shown true, visible true; first button shown false, unit nil)."
        .. " /sui raidframes has the details.", printed[1])
    Tick()
    -- An instance group says so.
    instanceGroup = true
    groupKind, roster.party = nil, {}
    Change()
    groupKind, roster.party = "party", { "player", "party1", "party2" }
    Fire("GROUP_ROSTER_UPDATE")
    mock.wait(3)
    assert(#printed == 2 and printed[2]:find("(instance group of 3; expected ScarletUIPartyHeader: shown true", 1, true), printed[2])
    instanceGroup = nil
    roster.party = { "player", "party1" }
    Change()
    mock.wait(3)
    -- Off screen is named too.
    local first = Button(party, 1)
    first.GetRect = function() return 5000, 300, 72, 36 end
    Fire("GROUP_ROSTER_UPDATE")
    mock.wait(3)
    assert(#printed == 3 and printed[3]:find("ScarletUIPartyHeader's first button is off screen, at 5000, 300.", 1, true), printed[3])
    first.GetRect = nil
    -- The UI hidden (Alt-Z): nothing visible, no warning.
    UIParent.shown = false
    Fire("GROUP_ROSTER_UPDATE")
    mock.wait(3)
    UIParent.shown = true
    assert(#printed == 3, printed[4])
    for name in pairs(calls) do assert(not name:find("protected in combat"), name) end
    -- Combat ends: ours stay where they were placed.
    mock.combat(false)
    Fire("PLAYER_REGEN_ENABLED")
    HolderAt(party, 50, 430)
    assert(party.shown and Button(party, 2).unit == "party1" and #mock.errors == errors, tostring(mock.errors[#mock.errors]))
    printed = {}
    ScarletUI:PrintRaidFramesReport()
    assert(Printed("- Frames checked a second after a group change in combat: 9x, not showing:"))
    -- Out of combat, joining places them in the next frame.
    groupKind, roster.party = nil, {}
    looks.PartyFrame.GetPoint = { "TOPLEFT", hidden, "TOPRIGHT", 30, -170 }
    Change()
    HolderAt(party, 50, 430) -- placed alone too
    looks.PartyFrame.GetPoint = { "TOPLEFT", manager, "TOPRIGHT", 130, -70 }
    groupKind, roster.party = "party", { "player" }
    Change()
    HolderAt(party, 150, 530)
    looks.PartyFrame.GetPoint = { "TOPLEFT", manager, "TOPRIGHT", 30, -170 }
    groupKind, roster.party = nil, {}
    Change()
    mock.wait(1)
    -- In a raid with separate groups the check names a group header, not
    -- the raid header, which lists nobody by design.
    SetEditMode("Raid", "RaidGroupDisplayType", DISPLAY.SeparateGroupsVertical)
    ScarletUI:ApplyRaidFrameLayout()
    Fire("PLAYER_REGEN_DISABLED")
    mock.combat(true)
    printed = {}
    groupKind, roster.raid = "raid", { "raid1", "raid2" }
    Fire("GROUP_ROSTER_UPDATE") -- no driver tick
    mock.wait(3)
    assert(#printed == 1 and printed[1]:find("no raid frame shows a player (home group of 2; expected ScarletUIRaidGroup1:", 1, true),
        printed[1])
    groupKind, roster.raid = nil, {}
    Tick()
    mock.combat(false)
    Fire("PLAYER_REGEN_ENABLED")
    -- In a raid, the raid manager's hide switch hides ours on purpose: no
    -- warning, though nothing shows. (Edit Mode hides them only out of
    -- combat: combat starting shows them, SetVisibility.)
    printed = {}
    GetCVar = function(name) if name == "raidOptionIsShown" then return "0" end end
    Fire("CVAR_UPDATE", "raidOptionIsShown", "0")
    mock.wait(0)
    Fire("PLAYER_REGEN_DISABLED")
    mock.combat(true)
    groupKind, roster.raid = "raid", { "raid1", "raid2" }
    Change()
    assert(not raid.shown and not party.shown and not ScarletUIRaidGroup1.shown)
    mock.wait(3)
    assert(#printed == 0, printed[1])
    groupKind, roster.raid = nil, {}
    Change()
    mock.combat(false)
    Fire("PLAYER_REGEN_ENABLED")
    GetCVar = function() return nil end
    Fire("CVAR_UPDATE", "raidOptionIsShown", "1")
    mock.wait(0)
    SetEditMode("Raid", "RaidGroupDisplayType", DISPLAY.CombineGroupsVertical)
    ScarletUI:ApplyRaidFrameLayout()
    partyConditionFails = false
end

-- A fault found in combat is read again when combat ends, and reads still due
-- when it ends go on after it: a fault that went away is noted; one that
-- stays gets the safe recovery, out of combat (the drivers registered again,
-- the layout applied again), and the result is printed.
do
    local party = ScarletUIPartyHeader
    printed = {}
    groupKind, roster.party, roster.raid = nil, {}, {}
    Tick()
    -- Gone by itself: the header listed nobody in combat (no update), then did.
    Fire("PLAYER_REGEN_DISABLED")
    mock.combat(true)
    groupKind, roster.party = "party", { "player", "party1", "party3" }
    Fire("GROUP_ROSTER_UPDATE")
    mock.wait(3)
    assert(#printed == 1 and printed[1]:find("no party frame shows a player (home group of 3;", 1, true), printed[1])
    mock.combat(false)
    Fire("PLAYER_REGEN_ENABLED")
    Tick()
    mock.wait(3)
    assert(#printed == 2 and printed[2] == "Raid frames: after combat, the frames that showed no player in combat show"
        .. " players. /sui raidframes has the details.", printed[2])
    -- Hidden behind our back (a driver that hides it): still hidden after combat, so recovered.
    groupKind, roster.party = nil, {}
    Tick()
    Fire("PLAYER_REGEN_DISABLED")
    mock.combat(true)
    RegisterAttributeDriver(party, "state-visibility", "hide")
    groupKind, roster.party = "party", { "player", "party2" }
    Fire("GROUP_ROSTER_UPDATE")
    Tick()
    mock.wait(3)
    assert(#printed == 3 and printed[3]:find("(home group of 2; expected ScarletUIPartyHeader: shown false", 1, true), printed[3])
    mock.combat(false)
    Fire("PLAYER_REGEN_ENABLED")
    assert(not Lists(party), "SetVisibility alone changes nothing: our drivers are as they were")
    mock.wait(3)
    assert(#printed == 4 and printed[4]:find("Raid frames: after combat, no party frame shows a player (home group of 2;", 1, true)
        and printed[4]:find("; their visibility and layout were applied again: they show now. /sui", 1, true), printed[4])
    assert(Lists(party) and party.drivers["state-visibility"] == PARTY_SHOWN)
    -- A group change in combat's last second, the header hidden behind our
    -- back: combat ends before its reads are done; they go on after it and
    -- end in the same recovery.
    groupKind, roster.party = nil, {}
    Tick()
    Fire("PLAYER_REGEN_DISABLED")
    mock.combat(true)
    RegisterAttributeDriver(party, "state-visibility", "hide")
    groupKind, roster.party = "party", { "player", "party1", "party2", "party3" }
    Fire("GROUP_ROSTER_UPDATE")
    Tick()
    mock.wait(1.5)
    assert(#printed == 4, printed[5])
    mock.combat(false)
    Fire("PLAYER_REGEN_ENABLED")
    mock.wait(3)
    assert(#printed == 5 and printed[5]:find("Raid frames: after combat, no party frame shows a player (home group of 4;", 1, true)
        and printed[5]:find("applied again: they show now.", 1, true), printed[5])
    assert(Lists(party))
    -- A fault that clears in combat (a later group change shows the party):
    -- nothing to say after combat.
    groupKind, roster.party = nil, {}
    Tick()
    Fire("PLAYER_REGEN_DISABLED")
    mock.combat(true)
    groupKind, roster.party = "party", { "player", "party4", "party5", "party6" }
    Fire("GROUP_ROSTER_UPDATE") -- no update: no player shows
    mock.wait(3)
    assert(#printed == 6 and printed[6]:find("(home group of 4; expected ScarletUIPartyHeader: shown true", 1, true), printed[6])
    roster.party = { "player", "party4", "party5", "party6", "party7" }
    Fire("GROUP_ROSTER_UPDATE")
    Tick()
    mock.wait(3)
    mock.combat(false)
    Fire("PLAYER_REGEN_ENABLED")
    assert(mock.pending() == 0, "no read after combat")
    assert(#printed == 6, printed[7])
    -- /sui raidframes lists the faults in combat apart from what happened after it.
    printed = {}
    ScarletUI:PrintRaidFramesReport()
    local text = table.concat(printed, "\n")
    local faults, after = text:find("not showing:", 1, true), text:find("\n- After combat, no party frame shows a player (home group of 2;", 1, true)
    assert(faults and after and faults < after, text)
    assert(text:find("\n- After combat, the frames that showed no player in combat show players.", 1, true), text)
    assert(not text:find("  - after combat", 1, true), text)
    printed = { "", "", "", "", "", "" }
    for name in pairs(calls) do assert(not name:find("protected in combat"), name) end
    -- No fault in combat: nothing is read after it.
    Fire("PLAYER_REGEN_DISABLED")
    mock.combat(true)
    mock.combat(false)
    Fire("PLAYER_REGEN_ENABLED")
    assert(mock.pending() == 0 and #printed == 6, printed[7])
    groupKind, roster.party = nil, {}
    Tick()
end

-- Already in a party when combat starts: the header alone shows its buttons.
-- Up to v1.32.0 our full update ran Blizzard's UpdateVisible out of combat,
-- which hid a button whose unit was missing for a moment (here a loading
-- screen's PLAYER_ENTERING_WORLD); nothing of the header's showed it again,
-- and in combat only our redo at its end did. Leaving combat changes nothing
-- shown, and a member who joins in combat shows at once.
do
    groupKind, roster.party = "party", { "player", "party1" }
    Tick()
    local party = ScarletUIPartyHeader
    local function Button(i) return party:GetAttribute("child" .. i) end
    local function Deliver(event, ...) -- the client's event to every button with a unit
        for i = 1, 5 do
            local b = Button(i)
            if b.unit and b.scripts.OnEvent then b.scripts.OnEvent(b, event, ...) end
        end
    end
    local function Shown()
        local list = { tostring(party:IsVisible()), tostring(ArtOf(party):IsVisible()) }
        for i = 1, 5 do list[#list + 1] = ("%s=%s"):format(tostring(Button(i).unit), tostring(Button(i):IsVisible())) end
        local at = party.points[1][2].points[1]
        list[#list + 1] = at[4] .. "," .. at[5]
        return table.concat(list, " ")
    end
    printed, errors = {}, #mock.errors
    for name in pairs(calls) do if name:find("protected in combat") then calls[name] = nil end end
    assert(Button(2).unit == "party1" and Button(2):IsVisible())
    gone.party1 = true
    Deliver("PLAYER_ENTERING_WORLD")
    gone.party1 = nil
    assert(Button(2):IsVisible(), "still shown: the header lists party1")
    Fire("PLAYER_REGEN_DISABLED")
    mock.combat(true)
    local before = Shown()
    assert(before:find("party1=true", 1, true), before)
    Deliver("UNIT_PET", "party1") -- a full update in combat: redone when combat ends
    Deliver("PLAYER_ENTERING_WORLD")
    -- A member joins in combat.
    roster.party = { "player", "party1", "party2" }
    Fire("GROUP_ROSTER_UPDATE")
    Tick()
    assert(Button(3).unit == "party2" and Button(3):IsVisible() and Button(3).points[1][2] == Button(2))
    before = Shown()
    for name in pairs(calls) do assert(not name:find("protected in combat"), name) end
    mock.combat(false)
    Fire("PLAYER_REGEN_ENABLED")
    assert(Shown() == before, Shown() .. " / " .. before)
    assert(#printed == 0 and #mock.errors == errors, tostring(printed[1] or mock.errors[#mock.errors]))
    groupKind, roster.party = nil, {}
    Tick()
end

-- The UI hidden (Alt-Z) at setup: the pet headers can't make their buttons in
-- their own update, so pets are off for the session, and the report says so.
dofile("Modules/RaidFrames.lua")
ScarletUI.db.global.raidFrames.enabled = true
UIParent.shown = false
ScarletUI:SetupRaidFrames()
UIParent.shown = true
assert(ScarletUI:RaidFramesReady() and ScarletUIRaidGroup8:GetAttribute("child5"))
assert(not ScarletUIPartyPetHeader:GetAttribute("child1") and ScarletUIPartyPetHeader.drivers["state-visibility"] == "hide")
GetCVar = function(name) if name == "raidOptionDisplayPets" then return "1" end end
ScarletUI:ApplyRaidFrameLayout() -- nothing to list them
assert(not ScarletUIPartyPetHeader:GetAttribute("showParty"))
GetCVar = function() return nil end
printed = {}
ScarletUI:PrintRaidFramesReport()
assert(Printed("- Pets: off this session, the UI was hidden (Alt-Z) when the raid frames were set up. /reload shows them."))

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

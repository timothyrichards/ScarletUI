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
local created = 0
local function NoReparent() error("our frames are never reparented") end
CreateFrame = function(kind, name, parent, template)
    created = created + 1
    local frame = mock.Frame(kind, name, parent, template)
    frame.SetParent = NoReparent
    return frame
end
mock.templates.SecureGroupHeaderTemplate = function(frame) frame.shown = false end
mock.templates.CompactRaidGroupUnitFrameTemplate = function(frame)
    frame.secure = true
    frame.healthBar = { SetValue = function(self, value) self.value = value end }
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

-- Blizzard's compact unit frame code, as far as the module uses it. Forever's
-- secret values make a comparison in tainted code an error; secret[name] turns
-- that on for one update. Like the real ones, some mocks compare before their
-- option check or have no option.
local calls, secret = {}, {}
local function Count(name) calls[name] = (calls[name] or 0) + 1 end
local function Secret(name)
    if secret[name] then error("attempt to compare a secret " .. name .. " value") end
end
local function Protected(name) if InCombatLockdown() then Count("protected in combat: " .. name) end end
CompactRaidGroupTypeEnum = { Party = 1, Raid = 2 }
DefaultCompactUnitFrameOptions = { displayHealPrediction = true, displayName = true, fadeOutOfRange = true }
DefaultCompactUnitFrameSetup = function(frame) Protected("setup"); Count("setup"); assert(frame.groupType) end
CompactUnitIndividualPrivateAuraAnchorMixin = {
    RemovePrivateAuraAnchor = function(frame) frame.auraUnit = nil end,
    AddPrivateAuraAnchor = function(frame, unit) Secret("aura"); frame.auraUnit = unit end,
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
CompactUnitFrame_UpdateHealth = function() Count("health") end
CompactUnitFrame_UpdateRoleIcon = function() Count("roleIcon") end
CompactUnitFrame_UpdateInRange = function(frame)
    if not frame.optionTable.fadeOutOfRange then return end
    Count("inRange")
    Secret("range") -- UnitInRange
end
-- As Blizzard's: a distance change redraws the center icons. Neither has an
-- option that stops the failing part.
CompactUnitFrame_UpdateDistance = function(frame) Count("distance"); CompactUnitFrame_UpdateCenterStatusIcon(frame) end
CompactUnitFrame_UpdateCenterStatusIcon = function() Count("centerIcons"); Secret("phase") end
-- Blizzard's compares maxHealth before it checks displayHealPrediction.
CompactUnitFrame_UpdateHealPrediction = function(frame)
    Count("healPrediction")
    Secret("health")
    if not frame.optionTable.displayHealPrediction then return end
end
CompactUnitFrame_OnUpdate = function(frame)
    if frame.healPredictionDirty then
        CompactUnitFrame_UpdateHealPrediction(frame)
        frame.healPredictionDirty = false
    end
end
UnitExists = function(unit) return unit ~= nil end
UnitHealth = function() return 100 end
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

-- The header gives a button its unit. Our SetUnit runs Blizzard's steps one at
-- a time: the first to fail (range: UnitInRange is secret on Forever) is
-- turned off, and the rest still run, private auras and clicks included.
printed, secret.range = {}, true
Assign(button, "party1")
assert(button.unit == "party1" and button.shown and button:GetAttribute("*type2") == "togglemenu")
assert(calls.inRange == 1 and calls.roleIcon == 1 and calls.healPrediction == 1, "the updates after range ran")
assert(button.auraUnit == "party1" and button.privateAuraUnit == "party1", "the button got its aura anchor")
assert(#printed == 1 and printed[1]:find("range fading failed and is off until you reload", 1, true))
assert(printed[1]:find("secret range value", 1, true) and #mock.errors == 1)
assert(button.optionTable.fadeOutOfRange == false)

-- The stack names the failing update, not the one our code called: distance
-- calls the center icons. One that is off and still fails passes the blame to
-- its caller, and the repeated error is not sent to the handler again.
secret.phase = true
button.OnEvent(button, "UNIT_DISTANCE_CHECK_UPDATE", "party1")
assert(#printed == 2 and printed[2]:find("center icons (phase, summon, resurrect, other group) failed", 1, true))
assert(#mock.errors == 2 and button.optionTable.displayInOtherPhase == false)
button.OnEvent(button, "UNIT_DISTANCE_CHECK_UPDATE", "party1")
assert(#printed == 3 and printed[3]:find("distance check failed", 1, true) and #mock.errors == 2)
local distance, centerIcons = calls.distance, calls.centerIcons
button.OnEvent(button, "UNIT_DISTANCE_CHECK_UPDATE", "party1")
button.OnEvent(button, "UNIT_DISTANCE_CHECK_UPDATE", "party2") -- another unit's event
button.scripts.OnShow(button)
button.OnEvent(button, "UNIT_IN_RANGE_UPDATE", "party1")
assert(calls.distance == distance and calls.centerIcons == centerIcons and calls.inRange == 1, "off updates are skipped")

-- Heal prediction fails before its option check, so turning the option off is
-- not enough: our updates skip it by name.
secret.health = true
button.healPredictionDirty = true
button.OnUpdate(button, 0.1) -- Blizzard's OnUpdate calls it: named from the stack
assert(#printed == 4 and printed[4]:find("heal prediction and absorbs failed", 1, true) and #mock.errors == 3)
assert(button.healPredictionDirty == false and button.optionTable.displayHealPrediction == false)
local healed = calls.healPrediction
for _ = 1, 3 do
    button.healPredictionDirty = true
    button.OnUpdate(button, 0.1)
end
button.OnEvent(button, "GROUP_ROSTER_UPDATE")
assert(calls.healPrediction == healed and #printed == 4, "the failing display is not retried")

-- In combat our SetUnit skips the protected steps and moves the aura anchor
-- without the aura attributes. If that move fails, the button is not marked as
-- anchored, and after combat a forced update anchors it, even when the unit
-- went back to the one Blizzard last anchored.
local registered, setups = calls.registerEvents, calls.setup
Fire("PLAYER_REGEN_DISABLED")
mock.combat(true)
secret.aura = true
Assign(button, "party2")
assert(button.unit == "party2" and button.displayedUnit == "party2" and calls.registerEvents == registered + 1)
assert(button.privateAuraUnit == "party1" and button.auraUnit == nil, "off party1, and failed on party2")
assert(#printed == 5 and printed[5]:find("moving auras to a new unit in combat failed", 1, true))
Assign(button, "party1") -- back again; the move is off now and skipped
button.OnEvent(button, "GROUP_ROSTER_UPDATE") -- in combat: displays only
assert(calls.setup == setups and button.auraUnit == nil and #printed == 5)
mock.combat(false)
secret.aura = false
Fire("PLAYER_REGEN_ENABLED")
assert(button.privateAuraUnit == "party1" and button.auraUnit == "party1", "the forced update anchors a unit Blizzard thinks is done")
assert(calls.setup == setups + 1)
assert(button:GetAttribute("*type2") == "togglemenu" and calls.healPrediction == healed)
for name in pairs(calls) do assert(not name:find("protected in combat"), name) end
assert(not button.auraAttributesInCombat)

-- Blocked calls: printed once each, counted, and only ours.
Fire("ADDON_ACTION_BLOCKED", "ScarletUI", "Show()")
Fire("ADDON_ACTION_BLOCKED", "ScarletUI", "Show()")
Fire("ADDON_ACTION_FORBIDDEN", "OtherAddon", "Hide()")
assert(#printed == 6 and printed[6]:find("Blizzard blocked Show()", 1, true))

-- An error no display owns is printed and listed, not turned off.
button.OnEvent(button, "UNIT_AURA", "party2")
CompactUnitFrame_OnEvent = function() error("something else") end
button.OnEvent(button, "UNIT_AURA", "party2")
button.OnEvent(button, "UNIT_AURA", "party2")
assert(#printed == 7 and printed[7]:find("something else") and #mock.errors == 5)

printed = {}
ScarletUI:PrintRaidFramesReport()
local text = table.concat(printed, "\n")
assert(printed[1] == "Raid frames: on.")
assert(printed[2] == "- Mode: Blizzard's party and raid frames are hidden.")
for _, display in ipairs({ "range fading", "center icons", "distance check", "heal prediction and absorbs",
    "moving auras to a new unit in combat" }) do
    assert(text:find("Off: " .. display, 1, true), display)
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
print("PASS: raid frames")

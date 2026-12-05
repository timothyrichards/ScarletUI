-- Run from the addon root: lua tests/raid-frames.lua
-- The experimental Forever raid frames (Modules/RaidFrames.lua): the header
-- attributes per grow direction, the only writes to Blizzard's frames, and how
-- a failing Blizzard update is reported and turned off.
dofile("tests/client-compatibility.lua")
dofile("ScarletUI.lua")
local function noop() end
LibStub = function()
    return { NotifyChange = noop, AddLayout = noop, ApplyChanges = noop }
end
GetScreenWidth = function() return 1920 end
GetScreenHeight = function() return 1080 end
GetBuildInfo = function() return nil, nil, nil, 16001 end
Enum = { EditModeLayoutType = { Account = 1 } }
for _, name in ipairs({ "Database", "Helpers", "Options", "EditModeLayouts", "EditMode" }) do
    dofile("Modules/" .. name .. ".lua")
end
ScarletUI.db = { global = ScarletUI.defaults.global, char = ScarletUI.defaults.char, defaults = ScarletUI.defaults }
ScarletUI.knownCVars = {}
GetCVar = function() return nil end
local combat = false
InCombatLockdown = function() return combat end

-- Without the module (every client but Forever) there is no page and no command.
assert(ScarletUI:Options().args.raidFramesSettings == nil)
assert(ScarletUI.defaults.global.raidFrames == nil and ScarletUI.PrintRaidFramesReport == nil)

-- Our frames ----------------------------------------------------------------
local frames, created = {}, 0
local Frame = {}
Frame.__index = Frame
function Frame:SetAttribute(key, value)
    self.attributes[key] = value
    if self.scripts.OnAttributeChanged then self.scripts.OnAttributeChanged(self, key, value) end
end
function Frame:GetAttribute(key) return self.attributes[key] end
function Frame:SetScript(script, fn) self.scripts[script] = fn end
function Frame:HookScript(script, fn) assert(not self.scripts[script]); self.scripts[script] = fn end
function Frame:RegisterForClicks(...) self.clicks = { ... } end
function Frame:ClearAllPoints() self.points = {} end
function Frame:SetPoint(...) self.points[#self.points + 1] = { ... } end
function Frame:SetAllPoints() end
function Frame:Show() self.shown = true end
function Frame:Hide() self.shown = false end
function Frame:SetShown(shown) self.shown = shown end
function Frame:IsVisible() return self.shown end
function Frame:EnableMouse(on) self.mouse = on end
function Frame:SetSize() end
function Frame:SetFrameStrata() end
function Frame:SetMovable() end
function Frame:SetClampedToScreen() end
function Frame:RegisterForDrag() end
function Frame:SetColorTexture() end
function Frame:SetText() end
function Frame:StartMoving() end
function Frame:StopMovingOrSizing() end
function Frame:GetCenter() return 400, 500 end
function Frame:SetParent() error("our frames are never reparented") end
local function NewFrame(name, parent, template)
    local frame = setmetatable({ name = name, parent = parent, template = template, attributes = {}, scripts = {},
        points = {}, shown = true }, Frame)
    if name then _G[name] = frame end
    frames[#frames + 1] = frame
    return frame
end
function Frame:CreateTexture() return NewFrame() end
function Frame:CreateFontString() return NewFrame() end
CreateFrame = function(_, name, parent, template)
    created = created + 1
    local frame = NewFrame(name, parent, template)
    if template == "SecureGroupHeaderTemplate" then frame.shown = false end
    if template == "CompactRaidGroupUnitFrameTemplate" then
        frame.healthBar = { SetValue = function(self, value) self.value = value end }
    end
    return frame
end
UIParent = NewFrame("UIParent")
-- Only what the module calls: the buttons a header makes on its first update.
SecureGroupHeader_Update = function(header)
    local start = header:GetAttribute("startingIndex") or 1
    for i = 1, 1 - start do
        if not header:GetAttribute("child" .. i) then
            header.attributes["child" .. i] = CreateFrame("Button", header.name .. "UnitButton" .. i, header,
                header:GetAttribute("template"))
        end
    end
    header.updates = (header.updates or 0) + 1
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

-- Blizzard's compact unit frame code, as far as the module uses it.
local calls = {}
local function Count(name) calls[name] = (calls[name] or 0) + 1 end
CompactRaidGroupTypeEnum = { Party = 1, Raid = 2 }
DefaultCompactUnitFrameOptions = { displayHealPrediction = true, displayName = true, fadeOutOfRange = true }
DefaultCompactUnitFrameSetup = function(frame) Count("setup"); assert(frame.groupType) end
CompactUnitIndividualPrivateAuraAnchorMixin = {
    RemovePrivateAuraAnchor = function() Count("removeAuras") end,
    AddPrivateAuraAnchor = function(frame, unit) Count("addAuras"); frame.auraUnit = unit end,
}
CompactUnitFrame_SetUnit = function(frame, unit)
    if frame.unit == unit then return end -- Blizzard's also acts only on a change
    Count("setUnit")
    frame.unit, frame.displayedUnit = unit, unit
    frame:SetAttribute("unit", unit)
    frame:SetAttribute("*type2", "menu")
end
CompactUnitFrame_SetUpdateAllEvent = function(frame, event) frame.updateAllEvent = event end
CompactUnitFrame_RegisterEvents = function() Count("registerEvents") end
CompactUnitFrame_UnregisterEvents = function() Count("unregisterEvents") end
CompactUnitFrame_OnEvent = function() Count("onEvent") end
CompactUnitFrame_OnShow, CompactUnitFrame_OnHide = noop, noop
CompactUnitFrame_UpdateHealth = function() Count("health") end
CompactUnitFrame_UpdateName = function() Count("name") end
-- Forever's secret values: comparing one from tainted code is an error.
local secret = false
CompactUnitFrame_UpdateHealPrediction = function(frame)
    if not frame.optionTable.displayHealPrediction then return end
    Count("healPrediction")
    if secret then error("attempt to compare a secret number value") end
end
CompactUnitFrame_OnUpdate = function(frame)
    if frame.healPredictionDirty then
        CompactUnitFrame_UpdateHealPrediction(frame)
        frame.healPredictionDirty = false
    end
end
UnitExists = function(unit) return unit ~= nil end
UnitHealth = function() return 100 end
unpack = unpack or table.unpack
debugstack = function() return debug.traceback() end
local handled = 0
geterrorhandler = function() return function() handled = handled + 1 end end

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
local setUnit = CompactUnitFrame_SetUnit
CompactUnitFrame_SetUnit = nil
C_XMLUtil.GetTemplateInfo = function(name) if name == "SecureGroupHeaderTemplate" then return {} end end
ScarletUI:SetupRaidFrames()
assert(#printed == 1 and printed[1]:find("CompactUnitFrame_SetUnit, CompactRaidGroupUnitFrameTemplate", 1, true))
assert(printed[1]:find("unchanged"))
assert(created == 0 and #blizzardCalls == 0 and not ScarletUI:RaidFramesReady())
ScarletUI:PrintRaidFramesReport()
assert(printed[2]:find("lacks CompactUnitFrame_SetUnit"))
CompactUnitFrame_SetUnit = setUnit
C_XMLUtil.GetTemplateInfo = function(name) return { name = name } end

-- Switch on: two headers and every button made out of combat, then only the
-- two reparents to a hidden frame.
printed = {}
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
    assert(#button.points == 0, "the old direction's points are cleared")
end

-- In combat the change waits for combat to end.
settings.growDirection = "DOWN"
ScarletUI:ApplyRaidFrameLayout()
party.shown, party.updates = true, 0
combat = true
settings.growDirection = "UP"
ScarletUI:ApplyRaidFrameLayout()
assert(party:GetAttribute("point") == "TOP")
combat = false
Fire("PLAYER_REGEN_ENABLED")
assert(party:GetAttribute("point") == "BOTTOM" and party.updates == 1 and (raid.updates or 0) == 1)

-- The header gives a button its unit; out of combat Blizzard's SetUnit runs,
-- and the secure togglemenu replaces its tainted menu action.
button:SetAttribute("unit", "party1")
assert(button.unit == "party1" and calls.setUnit == 1 and button:GetAttribute("*type2") == "togglemenu")

-- In combat SetUnit's protected calls are skipped and it runs in full after combat.
combat = true
local registered = calls.registerEvents or 0
button:SetAttribute("unit", "party2")
assert(button.unit == "party2" and button.displayedUnit == "party2" and calls.setUnit == 1)
assert(calls.registerEvents == registered + 1 and button.auraUnit == "party2")
combat = false
Fire("PLAYER_REGEN_ENABLED")
assert(calls.setUnit == 2 and button.unit == "party2" and button:GetAttribute("*type2") == "togglemenu")

-- A failing display is printed once, sent to the error handler once, and
-- turned off for the session: no retry every frame.
printed, secret = {}, true
local healed = calls.healPrediction
assert(healed > 0, "the in-combat update ran it")
button.healPredictionDirty = true
button.OnUpdate(button, 0.1) -- the stack names the failing update
assert(calls.healPrediction == healed + 1 and handled == 1 and #printed == 1, "reported once")
assert(printed[1]:find("heal prediction and absorbs failed and is off until you reload", 1, true))
assert(printed[1]:find("secret number value", 1, true))
assert(button.healPredictionDirty == false and button.optionTable.displayHealPrediction == false)
for _ = 1, 3 do
    button.healPredictionDirty = true
    button.OnUpdate(button, 0.1)
end
combat = true
button:SetAttribute("unit", "party3") -- SafeUpdateAll skips it by name now
combat = false
Fire("PLAYER_REGEN_ENABLED")
assert(calls.healPrediction == healed + 1 and handled == 1 and #printed == 1, "the failing display is not retried")

-- Blocked calls: printed once each, counted, and only ours.
Fire("ADDON_ACTION_BLOCKED", "ScarletUI", "Show()")
Fire("ADDON_ACTION_BLOCKED", "ScarletUI", "Show()")
Fire("ADDON_ACTION_FORBIDDEN", "OtherAddon", "Hide()")
assert(#printed == 2 and printed[2]:find("Blizzard blocked Show()", 1, true))

-- An error no display owns is printed and listed, not turned off.
button.OnEvent(button, "UNIT_AURA", "party3")
CompactUnitFrame_OnEvent = function() error("something else") end
button.OnEvent(button, "UNIT_AURA", "party3")
button.OnEvent(button, "UNIT_AURA", "party3")
assert(#printed == 3 and printed[3]:find("something else") and handled == 2)

printed = {}
ScarletUI:PrintRaidFramesReport()
local text = table.concat(printed, "\n")
assert(printed[1] == "Raid frames: on.")
assert(text:find("Off: heal prediction and absorbs (failed 1x)", 1, true))
assert(text:find("Blocked: Show() (2x)", 1, true) and not text:find("Hide()", 1, true))
assert(text:find("Other error (2x):", 1, true) and text:find("something else", 1, true))
assert(text:find("Group changes in combat: 2, redone after combat: 2.", 1, true))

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

-- Move shows the anchor; combat locks it.
assert(page.args.move.name() == "Move" and not page.args.move.disabled())
page.args.move.func()
assert(ScarletUIRaidFramesAnchor.mouse == true and page.args.move.name() == "Lock")
Fire("PLAYER_REGEN_DISABLED") -- fires just before lockdown starts
assert(ScarletUIRaidFramesAnchor.mouse == false and not ScarletUI:RaidFramesUnlocked())
settings.x, settings.y = 10, 20
page.args.resetPosition.func()
assert(settings.x == nil and ScarletUIRaidFramesAnchor.points[1][1] == "TOPLEFT")
print("PASS: raid frames")

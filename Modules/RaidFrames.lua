-- Listed only in the Forever manifest (ScarletUI-Camelot.toc). Experimental.
-- Party and raid frames that grow up, down, left, or right; Edit Mode's always
-- fill from the top left. Two secure group headers (SecureGroupHeaderTemplate)
-- lay the buttons out, so the layout follows group changes in combat. Each
-- button is Blizzard's own raid unit frame (CompactRaidGroupUnitFrameTemplate,
-- the one with the private aura container), set up by DefaultCompactUnitFrameSetup
-- and updated by Blizzard's CompactUnitFrame_* functions, so health, auras,
-- dispel highlights, range, heal prediction, role and ready check icons are
-- Blizzard's code. Sizes come from Edit Mode's Party Frames and Raid Frames
-- settings. Blizzard's SetUnit and UpdateAll never run on our buttons: our
-- SetUnit and FullUpdate call their steps one at a time.
--
-- Off by default, and the switch needs a reload: with it off nothing here runs.
-- A second switch, keepBlizzard (on by default while this is experimental),
-- leaves Blizzard's party and raid frames as they are, managed by Edit Mode,
-- and ours show beside them at our own anchor: nothing here writes to a
-- Blizzard frame then. With it off, PartyFrame (which holds CompactPartyFrame)
-- and CompactRaidFrameContainer are reparented once, out of combat, to a
-- hidden frame. That is the only write to Blizzard frames (allowed by name in
-- tests/taint-rules.lua): Blizzard's manager re-shows its containers on every
-- group change, so a Hide() would not last. Changing either switch reloads
-- rather than reparenting back, which would run Blizzard's party frame setup
-- from our code.
--
-- Nothing we do to our buttons reaches Blizzard's (checked against Forever
-- 1.60.1's source): the buttons read our own copy of the option table, and
-- Blizzard's updates write only the button's own fields and children, apart
-- from GetIconAnchor's file-local anchor table, whose relativeTo every caller
-- sets just before reading it. Each private aura anchor has its own ID, and
-- Blizzard's private aura UI keeps one watcher per unit with any number of
-- anchors, so ours and Blizzard's for the same unit live side by side.
--
-- Our code writes the buttons' fields, so Blizzard's updates on them run
-- tainted, and Forever hides some values from tainted code (secret values).
-- Every Blizzard update on our buttons runs through Call: an update that fails
-- is named from the stack, printed and turned off until reload (`off`, which
-- our code skips by name, plus a false in our copy of Blizzard's option table)
-- so it stops failing, and each distinct error reaches the error handler once. Blocked protected calls are printed too, and
-- /sui raidframes lists everything that happened this session.

ScarletUI.defaults.global.raidFrames = { enabled = false, keepBlizzard = true, growDirection = "DOWN" }
ScarletUI.originalUIDefaults.global.raidFrames = { enabled = false, keepBlizzard = true, growDirection = "DOWN" }

local AceConfigRegistry = LibStub("AceConfigRegistry-3.0")
local TEMPLATE = "CompactRaidGroupUnitFrameTemplate"
local SPACING = 2

-- The header's attributes per direction. It takes the absolute value of the
-- point's direction, so the offset's sign alone picks the side. Up and Down
-- add raid columns to the right; Left and Right add rows below. `corner` is
-- the header corner that stays on the anchor.
local LAYOUTS = {
    DOWN = { point = "TOP", x = 0, y = -1, column = "LEFT", corner = "TOPLEFT" },
    UP = { point = "BOTTOM", x = 0, y = 1, column = "LEFT", corner = "BOTTOMLEFT" },
    RIGHT = { point = "LEFT", x = 1, y = 0, column = "TOP", corner = "TOPLEFT" },
    LEFT = { point = "RIGHT", x = -1, y = 0, column = "TOP", corner = "TOPRIGHT" },
}
local LAYOUT_ATTRIBUTES = { "point", "xOffset", "yOffset", "columnAnchorPoint", "columnSpacing" }

function ScarletUI.RaidFrameLayout(direction, spacing)
    local layout = LAYOUTS[direction] or LAYOUTS.DOWN
    return {
        point = layout.point,
        xOffset = layout.x * spacing,
        yOffset = layout.y * spacing,
        columnAnchorPoint = layout.column,
        columnSpacing = spacing,
        corner = layout.corner,
    }
end

-- Blizzard's updates that may fail on our buttons, by function name: the name
-- shown in chat, then the option keys that turn the display off. Our code also
-- skips each one by name once it is off: heal prediction fails before its
-- option check, and distance and the health color have no option.
local DISPLAYS = {
    CompactUnitFrame_UpdateHealPrediction = { "heal prediction and absorbs", "displayHealPrediction" },
    CompactUnitFrame_UpdateInRange = { "range fading", "fadeOutOfRange" },
    CompactUnitFrame_UpdateDistance = { "distance check" },
    CompactUnitFrame_UpdateSelectionHighlight = { "target highlight", "displaySelectionHighlight" },
    CompactUnitFrame_UpdateAggroHighlight = { "aggro highlight", "displayAggroHighlight" },
    CompactUnitFrame_UpdateStatusText = { "status text", "displayStatusText" },
    CompactUnitFrame_UpdateCenterStatusIcon = { "center icons (phase, summon, resurrect, other group)",
        "displayInOtherPhase", "displayIncomingSummon", "displayIncomingResurrect", "displayInOtherGroup" },
    CompactUnitFrame_UpdateName = { "name", "displayName" },
    CompactUnitFrame_UpdateHealthColor = { "health bar color" },
    auras = { "moving auras to a new unit in combat" },
}
-- Events Blizzard answers with CompactUnitFrame_UpdateAll; ours (FullUpdate)
-- answers them instead. true: every button; "unit": the button showing arg1;
-- "vehicle": that one, or every one when arg1 is the player.
local FULL_UPDATE = {
    GROUP_ROSTER_UPDATE = true, PLAYER_ENTERING_WORLD = true, VARIABLES_LOADED = true, UNIT_PET = "unit",
    UNIT_ENTERED_VEHICLE = "vehicle", UNIT_EXITED_VEHICLE = "vehicle",
    PLAYER_GAINS_VEHICLE_DATA = "vehicle", PLAYER_LOSES_VEHICLE_DATA = "vehicle",
}
-- CompactUnitFrame_OnEvent's branches that call distance or the health color,
-- run one update at a time so one that is off does not stop the rest.
local EVENT_STEPS = {
    UNIT_IN_RANGE_UPDATE = { "CompactUnitFrame_UpdateInRange" },
    UNIT_DISTANCE_CHECK_UPDATE = { "CompactUnitFrame_UpdateDistance" },
    UNIT_CONNECTION = { "CompactUnitFrame_UpdateHealthColor", "CompactUnitFrame_UpdatePowerColor",
        "CompactUnitFrame_UpdateStatusText" },
    UNIT_NAME_UPDATE = { "CompactUnitFrame_SetHealthDirty", "CompactUnitFrame_UpdateHealthColor" },
    UNIT_THREAT_SITUATION_UPDATE = { "CompactUnitFrame_UpdateAggroHighlight", "CompactUnitFrame_UpdateAggroFlash",
        "CompactUnitFrame_UpdateHealthBorder", "CompactUnitFrame_UpdateHealthColor" },
    -- Not unit events: every button.
    GROUP_JOINED = { "CompactUnitFrame_UpdateAggroHighlight", "CompactUnitFrame_UpdateHealthBorder",
        "CompactUnitFrame_UpdateHealthColor" },
}
EVENT_STEPS.GROUP_LEFT = EVENT_STEPS.GROUP_JOINED
-- CompactUnitFrame_UpdateAll's updates for a unit that exists, without the
-- setup function (SetSize), UpdateInVehicle (SetAttribute), and UpdateVisible
-- (Show and Hide), which FullUpdate runs out of combat only.
local UPDATE_ALL = {
    "CompactUnitFrame_UpdateMaxHealth", "CompactUnitFrame_UpdateHealth", "CompactUnitFrame_UpdateMaxPower",
    "CompactUnitFrame_UpdatePower", "CompactUnitFrame_UpdatePowerColor", "CompactUnitFrame_UpdateSelectionHighlight",
    "CompactUnitFrame_UpdateAggroHighlight", "CompactUnitFrame_UpdateAggroFlash", "CompactUnitFrame_UpdateHealthBorder",
    "CompactUnitFrame_UpdateInRange", "CompactUnitFrame_UpdateDistance", "CompactUnitFrame_UpdateStatusText",
    "CompactUnitFrame_UpdateHealPrediction", "CompactUnitFrame_UpdateRoleIcon", "CompactUnitFrame_UpdateReadyCheck",
    "CompactUnitFrame_UpdateCenterStatusIcon", "CompactUnitFrame_UpdatePlayerLevelDiff", "CompactUnitFrame_UpdateWidgetSet",
    "CompactUnitFrame_UpdateLevel",
}
-- Checked by name against Forever 1.60.1.71309's source; the live build may differ.
local NEEDED = {
    "PartyFrame", "CompactRaidFrameContainer", "CompactRaidGroupTypeEnum", "DefaultCompactUnitFrameSetup",
    "DefaultCompactUnitFrameOptions", "CompactUnitIndividualPrivateAuraAnchorMixin", "CompactUnitFrame_OnEvent",
    "CompactUnitFrame_OnUpdate", "CompactUnitFrame_UpdateUnitEvents", "CompactUnitFrame_RegisterEvents",
    "CompactUnitFrame_UnregisterEvents", "CompactUnitFrame_SetUpdateAllEvent", "CompactUnitFrame_UpdateInVehicle",
    "CompactUnitFrame_UpdateVisible", "CompactUnitFrame_UpdateHealth", "SecureGroupHeader_Update",
    "RegisterAttributeDriver", "C_XMLUtil",
}

local off = {}     -- DISPLAYS key -> true once its update failed
local options = {} -- our buttons' copy of DefaultCompactUnitFrameOptions
local pending = {} -- buttons changed in combat: SetUnit again when it ends
local seen = {}    -- error text -> times seen
local report = { off = {}, other = {}, blocked = {}, blockedOrder = {}, combatChanges = 0, redone = 0 }
local headers, anchor, unlocked, layoutPending, waiting, status, handlersRegistered, keptBlizzard

-- The innermost update in the stack that DISPLAYS knows and that is still on.
-- One that is off yet still fails (its option did not stop it) passes the
-- blame to the update that called it.
local function Culprit(stack)
    for name in stack:gmatch("[`']([%w_]+)'") do
        if DISPLAYS[name] and not off[name] then return name end
    end
end

-- The stack names the failing update; the caller's key is only the fallback,
-- since a display's update calls others (range calls the center icons). Each
-- display that goes off is printed; each distinct error reaches the error
-- handler, or chat if no display owns it, once.
local function Fail(key, err)
    local text = tostring(err)
    local count = seen[text]
    seen[text] = (count or 0) + 1
    local name = Culprit(debugstack and debugstack(1, 40, 0) or "") or key and not off[key] and key
    if name then
        local display = DISPLAYS[name]
        off[name] = true
        for i = 2, #display do options[display[i]] = false end
        report.off[#report.off + 1] = { display[1], text }
        ScarletUI:Print("Raid frames: " .. display[1] .. " failed and is off until you reload. " .. text)
    elseif not count then
        report.other[#report.other + 1] = text
        ScarletUI:Print("Raid frames: " .. text)
    end
    if count then return end
    local handler = geterrorhandler and geterrorhandler()
    if handler then handler(err) end
end

-- Runs fn(...) and reports a failure. key names the DISPLAYS entry the caller
-- runs, skipped once it is off.
local function Call(key, fn, ...)
    if key and off[key] then return true end
    local args, n = { ... }, select("#", ...)
    return xpcall(function() return fn(unpack(args, 1, n)) end, function(err) Fail(key, err) end)
end

local function CopyOptions()
    for key in pairs(options) do options[key] = nil end
    for key, value in pairs(DefaultCompactUnitFrameOptions) do options[key] = value end
    for name in pairs(off) do
        for i = 2, #DISPLAYS[name] do options[DISPLAYS[name][i]] = false end
    end
end

-- Blizzard's setup (size from Edit Mode, bars, icon and aura sizes), out of
-- combat only: its SetSize and aura attributes are protected.
local function Layout(button)
    if InCombatLockdown() then return end
    Call(nil, DefaultCompactUnitFrameSetup, button)
    button.updateAllSetupFunc = Layout -- for any Blizzard UpdateAll that still reaches it
    CopyOptions()
    button.optionTable = options
end

local UpdateHealth

-- One of Blizzard's updates on our button, skipped once its display is off.
local function Step(button, name)
    local update = name == "CompactUnitFrame_UpdateHealth" and UpdateHealth or _G[name]
    if update then Call(DISPLAYS[name] and name, update, button) end
end

-- Blizzard's health update also redraws the name and the bar color; once the
-- color is off, move the bar and redraw the name only.
UpdateHealth = function(button)
    if not off.CompactUnitFrame_UpdateHealthColor then return CompactUnitFrame_UpdateHealth(button) end
    button.healthBar:SetValue(UnitHealth(button.displayedUnit))
    Step(button, "CompactUnitFrame_UpdateName")
end

local function SafeUpdateAll(button)
    local unit = button.displayedUnit
    if not unit or not UnitExists(unit) then return end
    for _, name in ipairs(UPDATE_ALL) do Step(button, name) end
end

-- Our CompactUnitFrame_UpdateAll: Blizzard's stops at the first update that
-- fails. Its protected steps wait for the end of combat.
local function FullUpdate(button)
    if InCombatLockdown() then
        pending[button] = true
    else
        Layout(button)
        Call(nil, CompactUnitFrame_UpdateInVehicle, button)
        Call(nil, CompactUnitFrame_UpdateVisible, button)
    end
    SafeUpdateAll(button)
end

-- In combat: the private aura anchor without the container's aura settings
-- attributes, which are protected; they hold sizes and filters, not the unit.
-- The old unit's anchor comes off even once the move is off: no private auras
-- rather than another player's. The button is pending, so it is anchored
-- again when combat ends.
local function MoveAuras(button, unit)
    local mixin = CompactUnitIndividualPrivateAuraAnchorMixin
    Call(nil, mixin.RemovePrivateAuraAnchor, button)
    Call("auras", function()
        mixin.AddPrivateAuraAnchor(button, unit)
        button.privateAuraUnit = unit -- only once anchored: Blizzard skips a unit it thinks is done
    end)
end

-- CompactUnitFrame_SetUnit one step at a time: in Blizzard's, the first update
-- that fails stops the rest, private auras included. The header has set the
-- unit attribute and SetupButton the clicks. A button changed in combat is
-- done again in full when combat ends. Only a new unit resets the vehicle
-- display: the redo after combat keeps it, and UpdateInVehicle corrects it.
local function SetUnit(button, unit)
    if unit ~= button.unit then
        button.unit, button.displayedUnit, button.inVehicle, button.hasValidVehicleDisplay = unit, unit, false, false
    end
    button.readyCheckStatus, button.readyCheckDecay, button.isTanking = nil, nil, nil
    button.healthBar.healthBackground = nil
    button.aurasDirty, button.healthDirty, button.healPredictionDirty, button.needsUpdate = nil, nil, nil, nil
    Call(nil, unit and CompactUnitFrame_RegisterEvents or CompactUnitFrame_UnregisterEvents, button)
    FullUpdate(button)
    if InCombatLockdown() then
        report.combatChanges = report.combatChanges + 1
        MoveAuras(button, unit)
    else
        -- Forced, so it also anchors after a move that failed in combat.
        Call(nil, function() button:UpdatePrivateAuras(true) end)
    end
end

local function OnAttributeChanged(self, name, value)
    -- Blizzard's vehicle swap sets a unit we already show.
    if name == "unit" and value ~= self.unit and value ~= self.displayedUnit then SetUnit(self, value) end
end

local function OnEvent(self, event, ...)
    -- Blizzard's answers the nameplate cast bar CVar with its full SetUnit; raid frames have no cast bar.
    if event == "CVAR_UPDATE" then return end
    local unit = ...
    local full = FULL_UPDATE[event]
    if full then
        if self.unit and (full == true or unit == self.unit or unit == self.displayedUnit
            or full == "vehicle" and unit == "player") then
            FullUpdate(self)
        end
        return
    end
    local steps = EVENT_STEPS[event]
    if steps then
        if event == "GROUP_JOINED" or event == "GROUP_LEFT" or unit == self.unit or unit == self.displayedUnit then
            for _, name in ipairs(steps) do Step(self, name) end
        end
        return
    end
    Call(nil, CompactUnitFrame_OnEvent, self, event, ...)
end

-- Blizzard keeps OnUpdate set while a frame has its own (button.OnUpdate).
local function OnUpdate(self, elapsed)
    if not (self.healthDirty or self.healPredictionDirty or self.aurasDirty or self.readyCheckDecay) then return end
    if off.CompactUnitFrame_UpdateHealPrediction then self.healPredictionDirty = false end
    if self.healthDirty and off.CompactUnitFrame_UpdateHealthColor then
        self.healthDirty = false
        Call(nil, UpdateHealth, self)
    end
    if not Call(nil, CompactUnitFrame_OnUpdate, self, elapsed) then
        -- Blizzard clears each flag after its update succeeds; a failing one would rerun every frame.
        self.healthDirty, self.healPredictionDirty, self.aurasDirty = false, false, false
    end
end

-- CompactUnitFrame_OnShow and OnHide, with range and distance skipped once off.
local function OnShow(self)
    Call(nil, CompactUnitFrame_UpdateUnitEvents, self)
    if self.displayedUnit then
        Step(self, "CompactUnitFrame_UpdateInRange")
        Step(self, "CompactUnitFrame_UpdateDistance")
    end
end
local function OnHide(self) Call(nil, CompactUnitFrame_UpdateUnitEvents, self) end

local function SetupButton(button, groupType)
    button.groupType = groupType -- picks Edit Mode's Party or Raid Frames sizes
    button.OnEvent, button.OnUpdate = OnEvent, OnUpdate
    button:SetScript("OnShow", OnShow)
    button:SetScript("OnHide", OnHide)
    button:HookScript("OnAttributeChanged", OnAttributeChanged)
    -- SecureUnitButton_OnLoad's clicks, once (Blizzard's SetUnit, which sets
    -- them, never runs on our buttons). Its "menu" would run Blizzard's menu
    -- code tainted; the secure "togglemenu" opens the same unit menu.
    button:RegisterForClicks("AnyUp")
    button:SetAttribute("*type1", "target")
    button:SetAttribute("*type2", "togglemenu")
    CompactUnitFrame_SetUpdateAllEvent(button, "GROUP_ROSTER_UPDATE") -- as Blizzard's raid frames
    Layout(button)
end

local function CreateHeader(name, groupType, count, attributes)
    local header = CreateFrame("Frame", name, UIParent, "SecureGroupHeaderTemplate")
    header:SetAttribute("template", TEMPLATE)
    for key, value in pairs(attributes) do header:SetAttribute(key, value) end
    -- The layout first: with 40 buttons the update needs columnAnchorPoint (and point).
    local layout = ScarletUI.RaidFrameLayout(ScarletUI.db.global.raidFrames.growDirection, SPACING)
    for _, key in ipairs(LAYOUT_ATTRIBUTES) do header:SetAttribute(key, layout[key]) end
    -- Every button now, out of combat: one made in combat could not be set up.
    -- The header is still hidden, so none of them shows.
    header:SetAttribute("startingIndex", 1 - count)
    SecureGroupHeader_Update(header)
    for i = 1, count do SetupButton(header:GetAttribute("child" .. i), groupType) end
    header:SetAttribute("startingIndex", 1)
    return header
end

local function PlaceAnchor()
    local settings = ScarletUI.db.global.raidFrames
    anchor:ClearAllPoints()
    if settings.x and settings.y then
        anchor:SetPoint("CENTER", UIParent, "BOTTOMLEFT", settings.x, settings.y)
    else
        -- Right of where Blizzard's party and raid frames sit by default and in
        -- ScarletUI's Edit Mode layouts (all left of x = 720), so both show.
        -- ponytail: a full raid (8 columns of 90 grown Up or Down, 734 wide)
        -- runs past the right edge of a 16:9 screen (about 1365) from here, and
        -- no spot beside Blizzard's Standard raid frames holds it, so it needs
        -- Move; the Reset Position description says so.
        anchor:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 740, -120)
    end
end

-- The headers are anchored to it, which protects it in combat: it only
-- changes out of combat, and locks when combat starts.
local function SetLocked(locked)
    if InCombatLockdown() then return end
    unlocked = not locked
    anchor:EnableMouse(unlocked)
    anchor.background:SetShown(unlocked)
    anchor.label:SetShown(unlocked)
    AceConfigRegistry:NotifyChange("ScarletUI")
end

local function CreateAnchor()
    local frame = CreateFrame("Frame", "ScarletUIRaidFramesAnchor", UIParent)
    frame:SetSize(170, 18)
    frame:SetFrameStrata("DIALOG")
    frame:SetMovable(true)
    frame:SetClampedToScreen(true)
    frame:RegisterForDrag("LeftButton")
    frame.background = frame:CreateTexture(nil, "BACKGROUND")
    frame.background:SetAllPoints()
    frame.background:SetColorTexture(0.1, 0.45, 0.9, 0.7)
    frame.label = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    frame.label:SetPoint("CENTER")
    frame.label:SetText("Raid frames: drag, right-click to lock")
    frame:SetScript("OnDragStart", function(self)
        if not InCombatLockdown() then self:StartMoving() end
    end)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local settings = ScarletUI.db.global.raidFrames
        settings.x, settings.y = self:GetCenter()
        PlaceAnchor()
    end)
    frame:SetScript("OnMouseUp", function(_, button)
        if button == "RightButton" then SetLocked(true) end
    end)
    return frame
end

local function OnCombatEnd()
    if waiting then
        waiting = nil
        ScarletUI:SetupRaidFrames()
    end
    for button in pairs(pending) do
        pending[button] = nil
        report.redone = report.redone + 1
        SetUnit(button, button.unit)
    end
    if layoutPending then ScarletUI:ApplyRaidFrameLayout() end
end

local function OnBlocked(_, addon, call)
    if addon ~= "ScarletUI" then return end
    call = tostring(call)
    if not report.blocked[call] then
        report.blockedOrder[#report.blockedOrder + 1] = call
        ScarletUI:Print("Raid frames: Blizzard blocked " .. call .. " in combat. /sui raidframes lists every blocked call.")
    end
    report.blocked[call] = (report.blocked[call] or 0) + 1
end

local function Missing()
    local missing = {}
    for _, name in ipairs(NEEDED) do
        if _G[name] == nil then missing[#missing + 1] = name end
    end
    for _, template in ipairs({ "SecureGroupHeaderTemplate", TEMPLATE }) do
        if C_XMLUtil and not C_XMLUtil.GetTemplateInfo(template) then missing[#missing + 1] = template end
    end
    return missing[1] and missing
end

function ScarletUI:SetupRaidFrames()
    if headers or not self.db.global.raidFrames.enabled then return end
    local missing = Missing()
    if missing then
        status = "not set up, this client lacks " .. table.concat(missing, ", ")
        self:Print("Raid frames: " .. status .. ". Blizzard's party and raid frames are unchanged.")
        return
    end
    if not handlersRegistered then
        handlersRegistered = true
        self:RegisterEventHandler("PLAYER_REGEN_DISABLED", function() if unlocked then SetLocked(true) end end)
        self:RegisterEventHandler("PLAYER_REGEN_ENABLED", OnCombatEnd)
        self:RegisterEventHandler("ADDON_ACTION_BLOCKED", OnBlocked)
        self:RegisterEventHandler("ADDON_ACTION_FORBIDDEN", OnBlocked)
    end
    if InCombatLockdown() then -- a reload in combat
        waiting, status = true, "waiting for combat to end"
        return
    end
    anchor = CreateAnchor()
    PlaceAnchor()
    SetLocked(true)
    headers = {
        CreateHeader("ScarletUIPartyHeader", CompactRaidGroupTypeEnum.Party, 5,
            { showParty = true, showPlayer = true, unitsPerColumn = 5, maxColumns = 1 }),
        CreateHeader("ScarletUIRaidHeader", CompactRaidGroupTypeEnum.Raid, 40,
            { showRaid = true, groupBy = "GROUP", groupingOrder = "1,2,3,4,5,6,7,8", unitsPerColumn = 5, maxColumns = 8 }),
    }
    self:ApplyRaidFrameLayout()
    -- The party header would also show your subgroup in a raid.
    RegisterAttributeDriver(headers[1], "state-visibility", "[group:raid] hide; [group:party] show; hide")
    RegisterAttributeDriver(headers[2], "state-visibility", "[group:raid] show; hide")
    -- Last, so a failure above leaves Blizzard's frames alone.
    keptBlizzard = self.db.global.raidFrames.keepBlizzard
    if not keptBlizzard then
        local hidden = CreateFrame("Frame", nil, UIParent)
        hidden:Hide()
        PartyFrame:SetParent(hidden)
        CompactRaidFrameContainer:SetParent(hidden)
    end
    status = nil
end

function ScarletUI:ApplyRaidFrameLayout()
    if not headers then return end
    if InCombatLockdown() then
        layoutPending = true
        return
    end
    layoutPending = nil
    local layout = ScarletUI.RaidFrameLayout(self.db.global.raidFrames.growDirection, SPACING)
    for _, header in ipairs(headers) do
        -- One relayout with every attribute, not one per attribute.
        header:SetAttribute("_ignore", "attributeChanges")
        for _, key in ipairs(LAYOUT_ATTRIBUTES) do header:SetAttribute(key, layout[key]) end
        header:SetAttribute("_ignore", nil)
        -- The header never clears a shown button's points, so the old direction's would stay.
        local i, child = 1, header:GetAttribute("child1")
        while child do
            child:ClearAllPoints()
            i = i + 1
            child = header:GetAttribute("child" .. i)
        end
        header:ClearAllPoints()
        header:SetPoint(layout.corner, anchor, layout.corner)
        if header:IsVisible() then SecureGroupHeader_Update(header) end
    end
end

function ScarletUI:RaidFramesReady() return headers ~= nil end
function ScarletUI:RaidFramesUnlocked() return unlocked end

function ScarletUI:ToggleRaidFrameMover()
    if anchor then SetLocked(unlocked) end -- locks when unlocked, and the reverse
end

function ScarletUI:ResetRaidFramePosition()
    local settings = self.db.global.raidFrames
    settings.x, settings.y = nil, nil
    if anchor and not InCombatLockdown() then PlaceAnchor() end
end

-- /sui raidframes: the session's result in one place, for a report from a dungeon.
function ScarletUI:PrintRaidFramesReport()
    local state = headers and "on"
        or not self.db.global.raidFrames.enabled and "off, Blizzard's party and raid frames are in use"
        or status or "switched on, reload to use them"
    self:Print("Raid frames: " .. state .. ".")
    if headers then
        self:Print(keptBlizzard and "- Mode: side by side, Blizzard's party and raid frames are kept."
            or "- Mode: Blizzard's party and raid frames are hidden.")
    end
    if not report.off[1] then self:Print("- No display has been turned off this session.") end
    for _, entry in ipairs(report.off) do
        self:Print("- Off: " .. entry[1] .. " (failed " .. seen[entry[2]] .. "x). " .. entry[2])
    end
    for _, call in ipairs(report.blockedOrder) do
        self:Print("- Blocked: " .. call .. " (" .. report.blocked[call] .. "x)")
    end
    for _, text in ipairs(report.other) do
        self:Print("- Other error (" .. seen[text] .. "x): " .. text)
    end
    self:Print("- Group changes in combat: " .. report.combatChanges .. ", redone after combat: " .. report.redone .. ".")
end

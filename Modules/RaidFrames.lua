-- Listed only in the Forever manifest (ScarletUI-Camelot.toc). Experimental.
-- Party and raid frames that follow WoW's own settings for Blizzard's, so they
-- behave as Blizzard's would, with Scarlet UI's features on top: Edit Mode's
-- Party Frames and Raid Frames settings and the Raid Frames CVars of the
-- Interface options (see FollowWoW for what each one becomes and when a change
-- arrives). Secure group headers (SecureGroupHeaderTemplate) lay the buttons
-- out and sort them, so the layout follows group and role changes in combat:
-- one for the party, one for the raid with combined groups, and one per raid
-- group with separate groups (see SetAttributes). Each
-- button is Blizzard's own raid unit frame (CompactRaidGroupUnitFrameTemplate,
-- the one with the private aura container), set up by DefaultCompactUnitFrameSetup
-- and updated by Blizzard's CompactUnitFrame_* functions, so auras, dispel
-- highlights, names, power bar color, role and ready check icons are
-- Blizzard's code; range fading, heal prediction, status text and the health
-- bar color are ours (see secret values below). Blizzard's SetUnit and
-- UpdateAll never run on our buttons: our SetUnit and FullUpdate call their
-- steps one at a time.
--
-- Off by default, and the switch needs a reload: with it off nothing here runs.
-- A second switch, keepBlizzard (on by default while this is experimental),
-- leaves Blizzard's party and raid frames as they are, managed by Edit Mode,
-- and ours show beside them at our own anchor (Move): nothing here writes to a
-- Blizzard frame then. With it off, ours sit where Edit Mode puts Blizzard's,
-- and PartyFrame (which holds CompactPartyFrame)
-- and CompactRaidFrameContainer are reparented once, out of combat, each to a
-- frame of ours on Edit Mode's window (HideBlizzard). That is the only write
-- to Blizzard frames (allowed by name in tests/taint-rules.lua): Blizzard's
-- manager re-shows its containers on every group change, so a Hide() would
-- not last. The holders stay shown, so Blizzard's frames are visible exactly
-- while Edit Mode's window is, shown and hidden by Blizzard's own code, never
-- ours: in Edit Mode they show as in the base UI, with their selection (a
-- child of each frame, so hidden with it up to v1.25.0), previews and
-- settings, and ours hide by their state drivers (SetVisibility). A gap: a
-- button in Edit Mode that hides its window but keeps Edit Mode active (Raid
-- Frame Settings, Quick Keybind: CheckHideAndLockEditMode) fires no callback,
-- so until it comes back neither Blizzard's frames nor ours show. Changing
-- either switch reloads rather than reparenting back, which would run
-- Blizzard's party frame setup from our code.
--
-- Pets (WoW's Display Pets) have headers of their own, after the players as
-- Blizzard's are (Blizzard's combined groups go on in the players' last
-- line, ours start a line of their own). The party and each separate raid
-- group have Blizzard's title and, with Display Border, its border (Art).
-- Combined groups get no border, as Blizzard's on Forever: nothing calls the
-- container's SetBorderShown (Blizzard_CompactRaidFrameContainer.lua:147, :279)
-- and Edit Mode hides Display Border for them (EditModeSystemTemplates.lua:1412).
-- The raid manager's hide switch hides ours as Blizzard's (SetVisibility).
-- Our Stack Groups From the Bottom (separate horizontal groups only) stacks
-- them up from the bottom of Edit Mode's raid box, Group 1 lowest: the box is
-- View Raid Size's groups tall at Blizzard's point, or hangs from our anchor
-- with Blizzard's kept (PlaceGroups).
-- Our Vertical Groups in Small Raids lays a raid of 10 or fewer players out
-- as separate vertical groups, whatever Edit Mode's Groups says, on the same
-- point; crossing 10 in combat waits for combat to end (GROUP_ROSTER_UPDATE).
--
-- WoW's settings that ours can't follow, checked against Forever's source
-- (Gethe/wow-ui-source, forever branch):
-- * The raid manager's role and group filter buttons: readable now
--   (CRF_GetFilterRole, CRF_GetFilterGroup, Blizzard_CompactRaidFrameManager.lua:1067),
--   but a click changes them with no event (:810, :845): following needs a hook.
-- * Display Main Tank and Assist (raidOptionDisplayMainTankAndAssist): with
--   combined groups Blizzard leaves those players out of the flow (:1102),
--   which a header can't; the section's target and target-of-target frames
--   are refreshed every frame (Blizzard_CompactRaidFrameContainer.lua:404).
-- * Role sort's main tanks and assists first: a header sorts by one key.
-- * Edit Mode's previews (View Raid Size, Show Party/Raid Frames) and its
--   live preview: Blizzard's frames show those (with Blizzard's kept, beside
--   ours); ours change when Edit Mode closes.
-- * A protected change in combat (sizes, layout, position, pets, the hide
--   switch, a group's title room) waits for it to end.
-- * Use Raid-Style Party Frames: ours are raid-style in a party too.
--
-- Nothing we do to our buttons reaches Blizzard's (checked against Forever
-- 1.60.1's source): the buttons read our own copy of the option table, and
-- Blizzard's updates write only the button's own fields and children. Each
-- private aura anchor has its own ID, and Blizzard's private aura UI keeps one
-- watcher per unit with any number of anchors, so ours and Blizzard's for the
-- same unit live side by side. Ours use a child of the button as their
-- container (see AddAuras), not the button.
--
-- The header makes, lays out and gives units to its buttons in its own secure
-- update, which runs from its attribute changes and its state driver. Up to
-- v1.21.3 our code called SecureGroupHeader_Update, which runs it tainted and
-- made the buttons in that tainted run; the header's later updates in combat
-- then ran tainted too (the client blocked SetPoint on the first button, from
-- the state driver's tick). That the buttons made tainted are what taints the
-- later run is the likely cause, not a proven one: the Lua source can't show
-- how the client carries taint through a stored frame.
--
-- Our code writes the buttons' fields, so Blizzard's updates on them run
-- tainted, and Forever hides some values from tainted code (secret values):
-- comparing, testing or doing arithmetic on one is an error. Checked against
-- Forever's CompactUnitFrame.lua and generated API docs:
-- * Range fading, heal prediction and status text always meet one (UnitInRange,
--   UnitHealth, the health bar's own values), so ours replace them (OURS). They
--   only hand secrets to calls that take them from tainted code: SetAlpha,
--   SetValue, SetText, SetFormattedText, SetAlphaFromBoolean, curves and the
--   heal prediction calculator. A client without those leaves the display off.
-- * A widget given a secret keeps a secret aspect, and its getters return
--   secrets from then on (GetStatusBarColor for Alpha or VertexColor, GetValue
--   and GetMinMaxValues for BarValue, and so on). The button's alpha from range
--   fading reaches the health bar's color: Blizzard's health color reads it
--   back to compare, so ours (OURS) sets it without reading. Every other
--   read-back in Blizzard's updates is in one we replace (status text, heal
--   prediction and its fill bars) or drop (max health loss), or reads Shown,
--   which nothing sets secret.
-- * Some meet one only under a restriction C_Secrets reports (GUARDS); the
--   update is skipped while it holds.
-- * Every event that reaches one of those goes through our steps (EVENT_STEPS),
--   never Blizzard's OnEvent, which would call Blizzard's.
-- Every update on our buttons still runs through Call: an update that fails
-- is named from the stack, printed and turned off until reload (`off`, which
-- our code skips by name, plus a false in our copy of Blizzard's option table)
-- so it stops failing, and each distinct error reaches the error handler once,
-- unless it is an expected one: a secret value in a display, or a DISPLAYS
-- entry marked expected. The chat line and the report say which of our entry
-- points was running and what it called. Blocked protected calls on our frames
-- are printed too, and /sui raidframes lists everything that happened this
-- session.

-- reverse: our "Grow Up / Left". groupRoles: our "Sort Groups by Role".
-- stackFromBottom: our "Stack Groups From the Bottom" (PlaceGroups).
-- smallRaidVertical: our "Vertical Groups in Small Raids" (ApplyRaidFrameLayout).
-- smallRaidCorner: our "Small Raid Corner", "POINT" (Edit Mode's) or a corner (PlaceGroups).
ScarletUI.defaults.global.raidFrames = { enabled = false, keepBlizzard = true, reverse = false, groupRoles = false,
    stackFromBottom = false, smallRaidVertical = false, smallRaidCorner = "POINT" }
ScarletUI.originalUIDefaults.global.raidFrames = { enabled = false, keepBlizzard = true, reverse = false,
    groupRoles = false, stackFromBottom = false, smallRaidVertical = false, smallRaidCorner = "POINT" }

local AceConfigRegistry = LibStub("AceConfigRegistry-3.0")
local TEMPLATE = "CompactRaidGroupUnitFrameTemplate"

-- The header's attributes per fill direction, flush as Blizzard's flow
-- container (no spacing): `point` picks the side each button joins the last
-- one on. Up and Down add columns to the right, Left and Right rows below, as
-- Blizzard's. `corner` is where the layout starts: the header's corner on our
-- anchor, or the first group's in the groups' box. Blizzard's group frames
-- are flow groups (isFlowGroup, CompactRaidGroup.xml), and its flow container
-- starts a new line for each (FlowContainer_DoLayout), whatever the line's
-- length: vertical groups stand side by side, horizontal ones stack down.
-- Each group sits on the previous one's `next` corner. `title`: the side of
-- the header its group title sits over (centered for vertical groups, as
-- Blizzard's), its layout's starting side for horizontal ones.
local LAYOUTS = {
    DOWN = { point = "TOP", columnAnchorPoint = "LEFT", corner = "TOPLEFT", next = "TOPRIGHT", title = "" },
    UP = { point = "BOTTOM", columnAnchorPoint = "LEFT", corner = "BOTTOMLEFT", next = "BOTTOMRIGHT", title = "" },
    RIGHT = { point = "LEFT", columnAnchorPoint = "TOP", corner = "TOPLEFT", next = "BOTTOMLEFT", title = "LEFT" },
    LEFT = { point = "RIGHT", columnAnchorPoint = "TOP", corner = "TOPRIGHT", next = "BOTTOMRIGHT", title = "RIGHT" },
}
ScarletUI.RAID_FRAME_LAYOUTS = LAYOUTS -- for the tests

-- Blizzard's group title ("Group N" over a raid group, "Party" over the
-- party: CompactRaidGroup.lua:50, CompactPartyFrame.lua:31) is a 14 high
-- line above the first frame (CompactRaidGroup.xml:51,
-- CompactRaidGroup_UpdateLayout at CompactRaidGroup.lua:95). Ours is above
-- the header (Art), which sits that much lower (ApplyRaidFrameLayout, PlaceGroups).
local TITLE = 14

-- Edit Mode picks vertical or horizontal; ours reverses it.
local function Direction(vertical, reverse)
    if vertical then return reverse and "UP" or "DOWN" end
    return reverse and "LEFT" or "RIGHT"
end

-- Sort Players By, as the header's attributes. A header sorts by one key
-- (groupBy), then by name (sortMethod NAME) or raid index. Blizzard's sorts
-- (Blizzard_CompactRaidFrameContainer.lua): Group (CRFSort_Group) by raid
-- group, then raid index, the player first in a party; Role (CRFSort_Role) by
-- role, then name; Alphabetical (CRFSort_Alphabetical) by name. Roles are the
-- group roles (ASSIGNEDROLE: UnitGroupRolesAssigned in a party,
-- GetRaidRosterInfo's assigned role in a raid); none sorts last. Unlike
-- Blizzard's role sort, main tank and main assist don't come first: the
-- header can't do it.
local ROLE_ORDER = "TANK,HEALER,DAMAGER,NONE"
local GROUP_ORDER = "1,2,3,4,5,6,7,8"

-- Headers 1 party, 2 raid with combined groups, 3 to 10 raid groups 1 to 8
-- with separate groups (in raid index order, as Blizzard's group frames, or
-- by role with our Sort Groups by Role), 11 the party's pets and 12 the
-- raid's (SecureGroupPetHeaderTemplate; none when skipped, see CreateHeader).
-- A raid header without showRaid (a party one without showParty) lists
-- nobody: its buttons lose their units, events and aura anchors. Returns the
-- header's LAYOUTS entry.
local PARTY_PETS, RAID_PETS = 11, 12
local function SetAttributes(header, index, wow, settings)
    local party = index == 1 or index == PARTY_PETS
    local vertical, sort = wow.raidVertical, wow.raidSort
    if party then vertical, sort = wow.partyVertical, wow.partySort end
    local layout = LAYOUTS[Direction(vertical, settings.reverse)]
    header:SetAttribute("point", layout.point)
    header:SetAttribute("columnAnchorPoint", layout.columnAnchorPoint)
    local groupBy, order, method
    if index == PARTY_PETS then
        -- WoW's Display Pets (raidOptionDisplayPets). Blizzard sorts the
        -- party's pets with the players' sort (CompactPartyFrame.lua:184):
        -- pets have no role, so Role and Alphabetical both go by the pet's
        -- name; by Group ours list your pet first, Blizzard's last (its
        -- token compare puts "partypet1" before "pet").
        header:SetAttribute("showParty", wow.pets or nil)
        if sort ~= "GROUP" then method = "NAME" end
        header:SetAttribute("filterOnPet", method and true or nil)
    elseif index == RAID_PETS then
        -- In raid index order, Row Size a line with combined groups and five
        -- with separate ones (Blizzard_CompactRaidFrameContainer.lua:365,
        -- EditModeManager.lua:477).
        header:SetAttribute("showRaid", wow.pets or nil)
        local perLine = wow.separate and 5 or wow.rowSize
        header:SetAttribute("unitsPerColumn", perLine)
        header:SetAttribute("maxColumns", math.ceil(40 / perLine))
    elseif index > 2 then
        header:SetAttribute("showRaid", wow.separate or nil)
        if settings.groupRoles then groupBy, order = "ASSIGNEDROLE", ROLE_ORDER end
    else
        if index == 2 then
            -- Combined groups: Row Size frames a line, as many lines as 40 need.
            header:SetAttribute("showRaid", not wow.separate or nil)
            header:SetAttribute("unitsPerColumn", wow.rowSize)
            header:SetAttribute("maxColumns", math.ceil(40 / wow.rowSize))
        end
        if sort == "ROLE" then
            groupBy, order, method = "ASSIGNEDROLE", ROLE_ORDER, "NAME"
        elseif sort == "NAME" then
            method = "NAME"
        elseif index == 2 then
            groupBy, order = "GROUP", GROUP_ORDER
        end
    end
    header:SetAttribute("groupBy", groupBy)
    header:SetAttribute("groupingOrder", order)
    header:SetAttribute("sortMethod", method)
    return layout
end

-- The updates that may fail on our buttons, by function name: the name shown
-- in chat, then the option keys that turn the display off. Our code also skips
-- each one by name once it is off: distance and the health color have no
-- option. `expected`: a known failure, printed and listed but not sent to the
-- error handler.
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
    -- Known to fail on some unit changes in combat; MoveAuras handles it.
    auras ={ "moving auras to a new unit in combat", expected = true },
}
-- Events Blizzard answers with CompactUnitFrame_UpdateAll; ours (FullUpdate)
-- answers them instead. true: every button; "unit": the button showing arg1;
-- "vehicle": that one, or every one when arg1 is the player.
-- A pet button also answers its owner's UNIT_PET (Owner).
local FULL_UPDATE = {
    GROUP_ROSTER_UPDATE = true, PLAYER_ENTERING_WORLD = true, VARIABLES_LOADED = true, UNIT_PET = "unit",
    UNIT_ENTERED_VEHICLE = "vehicle", UNIT_EXITED_VEHICLE = "vehicle",
    PLAYER_GAINS_VEHICLE_DATA = "vehicle", PLAYER_LOSES_VEHICLE_DATA = "vehicle",
}
-- CompactUnitFrame_OnEvent's branches that call one of OURS or GUARDS (or
-- distance, which calls the center icons), run one update at a time through
-- our steps so one that is off does not stop the rest. `all`: not a unit
-- event, every button with a unit.
local CENTER_ICONS = { "CompactUnitFrame_UpdateCenterStatusIcon" }
local POWER = { "CompactUnitFrame_UpdateMaxPower", "CompactUnitFrame_UpdatePower", "CompactUnitFrame_UpdatePowerColor" }
local TARGET = { "CompactUnitFrame_UpdateSelectionHighlight", "CompactUnitFrame_UpdateName",
    "CompactUnitFrame_UpdateHealthBorder", "CompactUnitFrame_UpdateWidgetSet", all = true }
local GROUP = { "CompactUnitFrame_UpdateAggroHighlight", "CompactUnitFrame_UpdateHealthBorder",
    "CompactUnitFrame_UpdateHealthColor", all = true }
local EVENT_STEPS = {
    UNIT_IN_RANGE_UPDATE = { "CompactUnitFrame_UpdateInRange" },
    UNIT_DISTANCE_CHECK_UPDATE = { "CompactUnitFrame_UpdateDistance" },
    UNIT_HEALTH = { "CompactUnitFrame_SetHealthDirty", "CompactUnitFrame_UpdateStatusText",
        "CompactUnitFrame_SetHealPredictionDirty" },
    PLAYER_FLAGS_CHANGED = { "CompactUnitFrame_UpdateStatusText" },
    UNIT_CONNECTION = { "CompactUnitFrame_UpdateHealthColor", "CompactUnitFrame_UpdatePowerColor",
        "CompactUnitFrame_UpdateStatusText" },
    UNIT_NAME_UPDATE = { "CompactUnitFrame_SetHealthDirty", "CompactUnitFrame_UpdateHealthColor" },
    UNIT_THREAT_SITUATION_UPDATE = { "CompactUnitFrame_UpdateAggroHighlight", "CompactUnitFrame_UpdateAggroFlash",
        "CompactUnitFrame_UpdateHealthBorder", "CompactUnitFrame_UpdateHealthColor" },
    -- Blizzard's also redraws the name and color here only for nameplates (considerSelectionInCombatAsHostile).
    UNIT_THREAT_LIST_UPDATE = { "CompactUnitFrame_UpdateAggroHighlight", "CompactUnitFrame_UpdateAggroFlash",
        "CompactUnitFrame_UpdateHealthBorder" },
    UNIT_MAXPOWER = { "CompactUnitFrame_UpdateMaxPower", "CompactUnitFrame_UpdatePower" },
    UNIT_POWER_UPDATE = { "CompactUnitFrame_UpdatePower" },
    UNIT_DISPLAYPOWER = POWER, UNIT_POWER_BAR_SHOW = POWER, UNIT_POWER_BAR_HIDE = POWER,
    PARTY_MEMBER_DISABLE = { POWER[1], POWER[2], POWER[3], all = true },
    INCOMING_RESURRECT_CHANGED = CENTER_ICONS, INCOMING_SUMMON_CHANGED = CENTER_ICONS,
    UNIT_OTHER_PARTY_CHANGED = CENTER_ICONS, UNIT_PHASE = CENTER_ICONS, UNIT_FLAGS = CENTER_ICONS,
    UNIT_CTR_OPTIONS = CENTER_ICONS,
    PLAYER_TARGET_CHANGED = TARGET, PLAYER_SOFT_ENEMY_CHANGED = TARGET, PLAYER_SOFT_FRIEND_CHANGED = TARGET,
    UPDATE_MOUSEOVER_UNIT = { TARGET[1], TARGET[2], all = true },
    GROUP_JOINED = GROUP, GROUP_LEFT = GROUP,
}
EVENT_STEPS.PARTY_MEMBER_ENABLE = EVENT_STEPS.PARTY_MEMBER_DISABLE
-- Events ours drop. Blizzard's answers the nameplate cast bar CVar with its
-- full SetUnit (raid frames have no cast bar), and max health modifiers with
-- the temporary max health loss bar, which moves the health bar (protected in
-- combat) by a value that can be secret: it stays off.
local DROPPED = { CVAR_UPDATE = true, UNIT_MAX_HEALTH_MODIFIERS_CHANGED = true }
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
    "DefaultCompactUnitFrameOptions", "DefaultCompactMiniFrameSetup", "DefaultCompactMiniFrameOptions",
    "CompactUnitFrame_OnEvent",
    "CompactUnitFrame_OnUpdate", "CompactUnitFrame_UpdateUnitEvents", "CompactUnitFrame_RegisterEvents",
    "CompactUnitFrame_UnregisterEvents", "CompactUnitFrame_SetUpdateAllEvent", "CompactUnitFrame_UpdateInVehicle",
    "CompactUnitFrame_UpdateVisible", "SecureGroupHeader_Update", "ContainerPrivateAuraBehaviorMixin", "C_UnitAuras",
    "RegisterAttributeDriver", "C_XMLUtil", "EditModeManagerFrame", "PARTY", "GROUP_NUMBER",
}

local off = {}     -- DISPLAYS key -> true once its update failed, or the client can't run ours
local options = {} -- our buttons' copy of DefaultCompactUnitFrameOptions
local miniOptions = {} -- our pets' copy of DefaultCompactMiniFrameOptions
local fadeRange, wantPhase = {}, {} -- each copy's range fading and phase icon options (CopyOptions)
local mini = {}    -- our pet buttons: Blizzard's mini frame setup and options (Layout)
local pending = {} -- buttons changed in combat: SetUnit again when it ends
local recolor = {} -- buttons whose health color waited for a secret: redrawn when combat ends
local seen = {}    -- error text -> times seen
local report = { off = {}, other = {}, blocked = {}, blockedOrder = {}, combatChanges = 0, redone = 0 }
local headers, anchor, unlocked, layoutPending, waiting, status, handlersRegistered, keptBlizzard
local partyHolder, raidHolder, followPending -- see Place and FollowWoW
local where        -- our entry point that is running: named in failure reports
local names = {}   -- function -> name for failure reports (NameOf)
local Run          -- Step's runner (below): Call names the update it runs instead

-- A function's name for a failure report: ours from `names`, Blizzard's found in _G once.
local function NameOf(fn)
    local name = names[fn]
    if name == nil then
        name = false
        for key, value in pairs(_G) do
            if type(value) == "function" and value == fn then name = key break end
        end
        names[fn] = name
    end
    return name or "an unnamed function"
end

-- Our scripts, event handlers and commands, named while they run. The
-- client's blocked-action reports carry no stack, so ours say this instead.
-- An error that escapes is reported with its stack, as the client would, and
-- `where` is restored before, so later blocked calls aren't blamed on it.
local function Entry(name, fn)
    return function(...)
        local outer, detail = where, select(2, ...)
        where = type(detail) == "string" and name .. " " .. detail or name
        xpcall(fn, function(err) where = outer; geterrorhandler()(err) end, ...)
        where = outer
    end
end

-- The innermost update in the stack that DISPLAYS knows and that is still on.
-- One that is off yet still fails (its option did not stop it) passes the
-- blame to the update that called it.
local function Culprit(stack)
    for name in stack:gmatch("[`']([%w_]+)'") do
        if DISPLAYS[name] and not off[name] then return name end
    end
end

-- The stack names the failing update; the caller's key is only the fallback,
-- since a display's update calls others (distance calls the center icons).
-- Each display that goes off is printed; each distinct error reaches the
-- error handler, or chat if no display owns it, once.
-- what: the function Call ran, named after our entry point that was running.
local function Fail(key, err, what)
    local text = tostring(err)
    local count = seen[text]
    seen[text] = (count or 0) + 1
    local context = "(in " .. (where and where .. ", " or "") .. what .. ")"
    local name = Culprit(debugstack and debugstack(1, 40, 0) or "") or key and not off[key] and key
    if name then
        local display = DISPLAYS[name]
        off[name] = true
        for i = 2, #display do options[display[i]], miniOptions[display[i]] = false, false end
        report.off[#report.off + 1] = { display[1], text, context = context }
        ScarletUI:Print("Raid frames: " .. display[1] .. " failed and is off until you reload. " .. text .. " " .. context)
    elseif not count then
        report.other[#report.other + 1] = { text, context = context }
        ScarletUI:Print("Raid frames: " .. text .. " " .. context)
    end
    -- Forever's "a secret number value" and the like in a display, now off:
    -- handled above, not a bug report. One no display owns still goes on.
    if count or name and (DISPLAYS[name].expected or text:find("secret [%w ]-value")) then return end
    local handler = geterrorhandler and geterrorhandler()
    if handler then handler(err) end
end

-- Runs fn(...) and reports a failure. key names the DISPLAYS entry the caller
-- runs, skipped once it is off.
local function Call(key, fn, ...)
    if key and off[key] then return true end
    local args, n = { ... }, select("#", ...)
    return xpcall(function() return fn(unpack(args, 1, n)) end, function(err)
        Fail(key, err, fn == Run and args[2] or NameOf(fn))
    end)
end

-- Blizzard's range check meets a secret (UnitInRange) and the center icons
-- call it through CompactUnitFrame_GetRangeAlpha, so it is off in the copy
-- and ours (UpdateRange) reads fadeRange. Our updates read the button's own
-- copy (optionTable): the players' or the pets'.
local function Copy(copy, source)
    for key in pairs(copy) do copy[key] = nil end
    for key, value in pairs(source) do copy[key] = value end
    for name in pairs(off) do
        for i = 2, #DISPLAYS[name] do copy[DISPLAYS[name][i]] = false end
    end
    fadeRange[copy], wantPhase[copy] = copy.fadeOutOfRange, copy.displayInOtherPhase
    copy.fadeOutOfRange = false
end
local function CopyOptions()
    Copy(options, DefaultCompactUnitFrameOptions)
    Copy(miniOptions, DefaultCompactMiniFrameOptions)
end

-- Forever's restrictions, from C_Secrets (false where the client has none).
local Secrets = C_Secrets or {}
local function Restricted(predicate, ...) return predicate ~= nil and predicate(...) end
local function IdentitySecret(unit) return Restricted(Secrets.ShouldUnitIdentityBeSecret, unit) end
-- UnitIsUnit errors on tokens that can't be compared and is secret while the comparison is.
local function ComparisonSecret(unit, other)
    return Restricted(Secrets.ShouldUnitComparisonBeSecret, unit, other)
        or Secrets.CanCompareUnitTokens ~= nil and not Secrets.CanCompareUnitTokens(unit, other)
end
-- GetDisplayedPowerID tests UnitInRaid (secret with the unit's identity) for
-- an alternate power bar shown on raid frames.
local function AltPowerSecret(button)
    local info = GetUnitPowerBarInfo(button.displayedUnit)
    return info and info.showOnRaid and IdentitySecret(button.unit)
end

-- Blizzard's updates that test a value only secret under a restriction:
-- true skips the update this time.
local GUARDS = {
    -- Ours (UpdateHealthColor) tests UnitClass and UnitIsPlayer, UnitIsUnit with
    -- the player under the alternate color rule, and UnitIsFriend with the
    -- player when class colors don't apply. The color
    -- stays until it is redrawn after combat.
    CompactUnitFrame_UpdateHealthColor = function(button)
        if IdentitySecret(button.unit) or ComparisonSecret(button.unit, "player")
            or ComparisonSecret(button.displayedUnit, "player") then
            recolor[button] = true
            return true
        end
    end,
    -- GetUnitName tests the surname UnitName returns. The name stays.
    CompactUnitFrame_UpdateName = function(button) return IdentitySecret(button.unit) end,
    -- UnitIsUnit with the target and mouseover, tested: the highlight hides.
    CompactUnitFrame_UpdateSelectionHighlight = function(button)
        if ComparisonSecret(button.displayedUnit, "target") or button.optionTable.displaySelectionHighlightOnMouseover
            and ComparisonSecret(button.displayedUnit, "mouseover") then
            button.selectionHighlight:Hide()
            return true
        end
    end,
    -- UnitThreatSituation, tested and compared: the highlight hides.
    CompactUnitFrame_UpdateAggroHighlight = function(button)
        if Restricted(Secrets.ShouldUnitThreatStateBeSecret, button.displayedUnit) then
            button.aggroHighlight:Hide()
            return true
        end
    end,
    CompactUnitFrame_UpdateMaxPower = AltPowerSecret,
    CompactUnitFrame_UpdatePower = AltPowerSecret,
}

local Step, Choose, ceilPercent, lostAlpha, calculator
local bars = {} -- button -> our heal prediction bars

-- Range fading: half alpha when the range was checked and is out, as Blizzard's.
local function UpdateRange(button)
    if not fadeRange[button.optionTable] then return end -- the center icons keep it at 1
    local inRange, checked = UnitInRange(button.displayedUnit)
    button:SetAlpha(Choose(checked, Choose(inRange, 1, 0.5), 1))
end

-- Blizzard's center icons test UnitPhaseReason, secret with the unit's
-- identity: the phase icon waits while it is. They also set the alpha from
-- Blizzard's range option (off in the copy), so ours goes back on after. For
-- the center icons, and distance, which redraws them.
-- While Edit Mode is open, Blizzard's center icons show every compact unit
-- frame a random sample (CompactUnitFrame_GetCenterStatusIconState's
-- editModeStatus: phasing, other group, resurrect or summon art), ours too.
-- Ours show real units, so theirs stays hidden then; FollowWoW redraws it on exit.
local function CenterIcons(name)
    return function(button)
        if EditModeManagerFrame:IsEditModeActive() then
            if button.centerStatusIcon then button.centerStatusIcon:Hide() end
        else
            local copy = button.optionTable
            copy.displayInOtherPhase = wantPhase[copy] and not off.CompactUnitFrame_UpdateCenterStatusIcon
                and not IdentitySecret(button.unit)
            _G[name](button)
        end
        Step(button, "CompactUnitFrame_UpdateInRange")
    end
end

-- Blizzard's status text, without arithmetic on UnitHealth: the percent and
-- lost health come from the game, and the lost health hides by alpha.
local function UpdateStatusText(button)
    local text, unit, options = button.statusText, button.displayedUnit, button.optionTable
    if not text then return end
    if not options.displayStatusText then return text:Hide() end
    local option = options.healthText -- raid frames are never PvP frames, which have their own
    text:SetAlpha(1)
    if not UnitIsConnected(button.unit) then
        text:SetText(PLAYER_OFFLINE)
    elseif UnitIsDeadOrGhost(unit) then
        text:SetText(DEAD)
    elseif option == "health" then
        text:SetText(UnitHealth(unit))
    elseif option == "losthealth" then
        text:SetFormattedText(LOST_HEALTH, UnitHealthMissing(unit))
        text:SetAlpha(UnitHealthPercent(unit, true, lostAlpha))
    elseif option == "perc" then
        if not Restricted(Secrets.ShouldUnitHealthMaxBeSecret, unit) and UnitHealthMax(unit) <= 0 then
            return text:Hide()
        end
        text:SetFormattedText("%.0f%%", UnitHealthPercent(unit, true, ceilPercent))
    else
        return text:Hide()
    end
    text:Show()
end

-- Blizzard's health color for raid frames, set every time: Blizzard's reads
-- the old color back to skip an unchanged one, and that read is secret once
-- range fading gave the button a secret alpha. Left out, as their options
-- are set only for nameplates: threat colors and selection colors.
local function UpdateHealthColor(button)
    local unit, shown, options = button.unit, button.displayedUnit, button.optionTable
    local isPlayer = UnitIsPlayer(unit) or UnitIsPlayer(shown)
    local r, g, b
    if not UnitIsConnected(unit) or UnitIsDead(unit) and not isPlayer then
        r, g, b = 0.5, 0.5, 0.5
    elseif C_GameRules and Enum.GameRule and Enum.GameRule.PlayerNameplateAlternateHealthColor
        and C_GameRules.IsGameRuleActive(Enum.GameRule.PlayerNameplateAlternateHealthColor) and isPlayer
        and not (UnitIsUnit(unit, "player") or UnitIsUnit(shown, "player")) and UnitCanAttack("player", unit) then
        -- An attackable group member (mind controlled); the guard covers UnitIsUnit.
        r, g, b = PLAYER_NAMEPLATE_ALTERNATE_HEALTH_COLOR:GetRGBA()
    elseif options.healthBarColorOverride then
        local color = options.healthBarColorOverride
        r, g, b = color.r, color.g, color.b
    else
        local class = RAID_CLASS_COLORS[select(2, UnitClass(unit))]
        if class and CompactUnitFrame_GetOptionUseClassColors(button)
            and (options.allowClassColorsForNPCs or UnitIsPlayer(unit) or UnitTreatAsPlayerForDisplay(unit)) then
            r, g, b = class.r, class.g, class.b
        elseif CompactUnitFrame_IsTapDenied(button) then
            r, g, b = 0.9, 0.9, 0.9
        elseif UnitIsFriend("player", unit) and not CompactUnitFrame_IsPvpFrame(button) then
            r, g, b = CompactUnitFrame_GetOptionCustomHealthBarColors(button):GetRGB()
        else
            r, g, b = 1, 0, 0
        end
    end
    button.healthBar:SetStatusBarColor(r, g, b)
    if options.colorHealthWithExtendedColors then
        button.selectionHighlight:SetVertexColor(r, g, b)
    else
        button.selectionHighlight:SetVertexColor(1, 1, 1)
    end
    if button.background then
        button.background:SetVertexColor(CompactUnitFrame_GetOptionCustomHealthBarColorBG(button):GetRGB())
    end
end

-- Heal prediction: Blizzard's sizes textures by arithmetic on the health
-- bar's values. Ours fill StatusBars from the game's calculator, set up as
-- Blizzard's numbers: heals up to 5% past full, absorbs up to the health left
-- after heals, heal absorbs up to current health, each side cancelling the
-- other. Heals start at the health edge, so where Blizzard's would overlap a
-- heal absorb they start after it.
local function CreateCalculator()
    local calc = CreateUnitHealPredictionCalculator()
    calc:SetIncomingHealClampMode(Enum.UnitIncomingHealClampMode.MissingHealth)
    calc:SetIncomingHealOverflowPercent(1.05) -- Blizzard's MAX_INCOMING_HEAL_OVERFLOW
    calc:SetHealAbsorbMode(Enum.UnitHealAbsorbMode.ReducedByIncomingHeals)
    calc:SetHealAbsorbClampMode(Enum.UnitHealAbsorbClampMode.CurrentHealth)
    calc:SetDamageAbsorbClampMode(Enum.UnitDamageAbsorbClampMode.MissingHealth)
    return calc
end

-- The template's prediction textures, drawn only by Blizzard's update.
local BLIZZARD_PREDICTION = { "myHealPrediction", "otherHealPrediction", "totalAbsorb", "totalAbsorbOverlay",
    "TotalAbsorbLeftShadow", "myHealAbsorb", "myHealAbsorbOverlay", "myHealAbsorbLeftShadow" }

local function Tile(texture, atlas)
    SetTextureWithAddressModeOptions(texture, atlas, TextureKitConstants.IgnoreAtlasSize,
        TextureKitConstants.AddressModeWrap, TextureKitConstants.AddressModeWrap)
end

-- A bar drawn in the layer of Blizzard's texture, with an optional tiled overlay on its fill.
local function Bar(button, layer, sublevel, atlas, overlay, overlayAlpha)
    local bar = CreateFrame("StatusBar", nil, button)
    bar:SetUsingParentLevel(true)
    bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
    local fill = bar:GetStatusBarTexture()
    fill:SetDrawLayer(layer, sublevel)
    if atlas then Tile(fill, atlas) end
    if overlay then
        local texture = bar:CreateTexture(nil, layer, nil, sublevel + 1)
        texture:SetAllPoints(fill)
        texture:SetAlpha(overlayAlpha)
        Tile(texture, overlay)
    end
    return bar
end

local function After(bar, texture)
    bar:SetPoint("TOPLEFT", texture, "TOPRIGHT")
    bar:SetPoint("BOTTOMLEFT", texture, "BOTTOMRIGHT")
end

local function CreateBars(button)
    local health = button.healthBar:GetStatusBarTexture()
    local set = {
        mine = Bar(button, "BORDER", 5),
        others = Bar(button, "BORDER", 5),
        absorb = Bar(button, "BORDER", 5, "raidframe-shield-fill", "RaidFrame-Shield-Overlay", 1),
        healAbsorb = Bar(button, "ARTWORK", 1, "raidframe-absorb-fill", "RaidFrame-Absorb-Overlay", 0.2),
    }
    set.mine:SetStatusBarColor(CUF_MY_HEAL_PREDICTION_COLOR:GetRGBA())
    set.others:SetStatusBarColor(CUF_OTHER_HEAL_PREDICTION_COLOR:GetRGBA())
    After(set.mine, health)
    After(set.others, set.mine:GetStatusBarTexture())
    After(set.absorb, set.others:GetStatusBarTexture())
    -- Heal absorbs eat into health from its edge.
    set.healAbsorb:SetPoint("TOPRIGHT", health, "TOPRIGHT")
    set.healAbsorb:SetPoint("BOTTOMRIGHT", health, "BOTTOMRIGHT")
    set.healAbsorb:SetReverseFill(true)
    bars[button] = set
end

-- Out of combat: the bars are anchored to the button's health bar, which
-- makes their size and visibility protected in combat. A bar is as wide as
-- the health bar, so its values map to the same scale: the button's width
-- from DefaultCompactUnitFrameSetup's SetSize, less the health bar's 1px
-- insets (the button may not be anchored yet, so its rect may not resolve).
local function LayoutPrediction(button)
    for _, key in ipairs(BLIZZARD_PREDICTION) do button[key]:Hide() end
    local shown = button.optionTable.displayHealPrediction and calculator ~= nil
    button.overAbsorbGlow:SetShown(shown)
    button.overHealAbsorbGlow:SetShown(shown)
    if not calculator then return end
    if not bars[button] then CreateBars(button) end
    local width = button:GetWidth() - 2
    for _, bar in pairs(bars[button]) do
        bar:SetWidth(width)
        bar:SetShown(shown)
    end
end

local function Fill(bar, maxHealth, value)
    bar:SetMinMaxValues(0, maxHealth)
    bar:SetValue(value)
end

local function UpdateHealPrediction(button)
    local set = bars[button]
    if not set or not button.optionTable.displayHealPrediction then return end
    local unit = button.displayedUnit
    UnitGetDetailedHealPrediction(unit, "player", calculator)
    local maxHealth = UnitHealthMax(unit) -- as the health bar's
    local _, mine, others = calculator:GetIncomingHeals()
    local absorb, overAbsorb = calculator:GetDamageAbsorbs()
    local healAbsorb, overHealAbsorb = calculator:GetHealAbsorbs()
    Fill(set.mine, maxHealth, mine)
    Fill(set.others, maxHealth, others)
    Fill(set.absorb, maxHealth, absorb)
    Fill(set.healAbsorb, maxHealth, healAbsorb)
    -- Clamped: more absorb than health left, or more heal absorb than health.
    button.overAbsorbGlow:SetAlphaFromBoolean(overAbsorb, 1, 0)
    button.overHealAbsorbGlow:SetAlphaFromBoolean(overHealAbsorb, 1, 0)
end

-- What each of OURS needs from Forever, set up once. A client without it
-- leaves that display off, with one chat line for all of them.
local SUPPORT = {
    { "CompactUnitFrame_UpdateInRange", function()
        Choose = C_CurveUtil.EvaluateColorValueFromBoolean
        return Choose
    end },
    { "CompactUnitFrame_UpdateStatusText", function()
        -- 100 times the health fraction, plus just under a half, so "%.0f"
        -- rounds up as Blizzard's math.ceil (off only within 0.0001%).
        ceilPercent = C_CurveUtil.CreateCurve()
        ceilPercent:AddPoint(0, 0.4999)
        ceilPercent:AddPoint(1, 100.4999)
        -- No alpha at full health, where Blizzard's hides the lost health.
        lostAlpha = C_CurveUtil.CreateCurve()
        lostAlpha:AddPoint(0, 1)
        lostAlpha:AddPoint(0.999999, 1)
        lostAlpha:AddPoint(1, 0)
        return UnitHealthPercent and UnitHealthMissing
    end },
    { "CompactUnitFrame_UpdateHealPrediction", function()
        calculator = CreateCalculator()
        return UnitGetDetailedHealPrediction and UIParent.SetAlphaFromBoolean and SetTextureWithAddressModeOptions
            and TextureKitConstants
    end },
}

local function CheckSupport()
    local lacking = {}
    for _, entry in ipairs(SUPPORT) do
        local supported, has = pcall(entry[2])
        if not (supported and has) then
            local name = entry[1]
            off[name] = true
            if name == "CompactUnitFrame_UpdateHealPrediction" then calculator = nil end
            report.off[#report.off + 1] = { DISPLAYS[name][1], "This client lacks the API.", unsupported = true }
            lacking[#lacking + 1] = DISPLAYS[name][1]
        end
    end
    if lacking[1] then
        ScarletUI:Print("Raid frames: this client lacks what " .. table.concat(lacking, ", ") .. " need; off.")
    end
end

local UpdateHealth
-- Ours in place of Blizzard's, by Blizzard's name.
local OURS = {
    CompactUnitFrame_UpdateHealth = function(button) UpdateHealth(button) end,
    CompactUnitFrame_UpdateInRange = UpdateRange,
    CompactUnitFrame_UpdateStatusText = UpdateStatusText,
    CompactUnitFrame_UpdateHealPrediction = UpdateHealPrediction,
    CompactUnitFrame_UpdateHealthColor = UpdateHealthColor,
    CompactUnitFrame_UpdateCenterStatusIcon = CenterIcons("CompactUnitFrame_UpdateCenterStatusIcon"),
    CompactUnitFrame_UpdateDistance = CenterIcons("CompactUnitFrame_UpdateDistance"),
}

Run = function(button, name, update)
    local guard = GUARDS[name]
    if not (guard and guard(button)) then update(button) end
end

-- One update on our button: ours or Blizzard's, skipped once its display is
-- off or while its guard says so.
Step = function(button, name)
    local update = OURS[name] or _G[name]
    if update then Call(DISPLAYS[name] and name, Run, button, name, update) end
end

-- Blizzard's health update without its smoothing (off for raid frames); it
-- also redraws the name and the bar color.
UpdateHealth = function(button)
    button.healthBar:SetValue(UnitHealth(button.displayedUnit))
    Step(button, "CompactUnitFrame_UpdateName")
    Step(button, "CompactUnitFrame_UpdateHealthColor")
end

-- Blizzard's setup (size from Edit Mode, bars, icon and aura sizes), out of
-- combat only: its SetSize and aura attributes are protected. Pets get
-- Blizzard's mini frame setup and options, as its raid container gives its
-- pet frames (Blizzard_CompactRaidFrameContainer.lua:6): half the height,
-- no status text or auras.
local function Layout(button)
    if InCombatLockdown() then return end
    Call(nil, mini[button] and DefaultCompactMiniFrameSetup or DefaultCompactUnitFrameSetup, button)
    button.updateAllSetupFunc = Layout -- for any Blizzard UpdateAll that still reaches it
    CopyOptions()
    button.optionTable = mini[button] and miniOptions or options
    Call(nil, LayoutPrediction, button)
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

-- Private auras. Blizzard's anchor for this template (CompactUnitFrame.lua's
-- ContainerPrivateAuraBehaviorMixin) makes the button itself the aura
-- container, and Blizzard_PrivateAurasUI puts its own OnAttributeChanged
-- script on the container: it refuses one that already has a script ("Container
-- frame already has an OnAttributeChanged script", ours, which follows the
-- unit) and clears the script when the anchor goes, ours with it. Our anchor's
-- container is a plain child covering the button, with Blizzard's settings
-- attributes written to it through a stand-in for the button.
local auraHolders = {} -- button -> { frame = the container, settings = the stand-in }

local function RemoveAuras(button)
    local id = button.anchorID
    button.anchorID, button.privateAuraUnit = nil, nil
    if id then C_UnitAuras.RemovePrivateAuraAnchor(id) end
end

-- Blizzard's anchor arguments, with our container.
local function AddAuras(button, unit)
    local container = auraHolders[button].frame
    local size = button:GetDebuffAuraSize()
    button.anchorID = C_UnitAuras.AddPrivateAuraAnchor({
        unitToken = unit, auraIndex = 1, parent = container, isContainer = true, showCooldownFrame = true,
        showCooldownEdge = false, showCountdownNumbers = false, showDispelIcon = false,
        -- Unused for a container, but required.
        iconInfo = {
            iconAnchor = { point = "BOTTOMLEFT", relativeTo = container, relativePoint = "BOTTOMLEFT", offsetX = 0, offsetY = 0 },
            iconWidth = size, iconHeight = size, borderScale = button:GetDebuffBorderScale(),
        },
    })
    button.privateAuraUnit = unit -- only once anchored: a unit thought done is skipped
end

-- Our button's UpdatePrivateAuras, in place of the mixin's: Blizzard's setup,
-- its aura refresh in OnUpdate and its aura count changes all call it. The
-- settings change only out of combat (the container may be protected through
-- its anchor to the button).
local function UpdatePrivateAuras(button, force)
    local holder, unit = auraHolders[button], button.displayedUnit
    if not InCombatLockdown() then ContainerPrivateAuraBehaviorMixin.SetPrivateAuraAnchorSettings(holder.settings) end
    if button.avoidPrivateAuraAnchorChange and button.anchorID then
        if not InCombatLockdown() then holder.frame:SetAttribute("update-settings", true) end
    elseif force or unit ~= button.privateAuraUnit then
        RemoveAuras(button)
        if unit then AddAuras(button, unit) end
    end
end

-- In combat: the anchor moves with the settings it had. The old unit's anchor
-- comes off even once the move is off: no private auras rather than another
-- player's. The button is pending, so it is anchored again when combat ends.
local function MoveAuras(button, unit)
    Call(nil, RemoveAuras, button)
    if unit then Call("auras", AddAuras, button, unit) end
end

-- A pet token's owner: "raidpet3" is raid3's, "pet" the player's.
local function Owner(unit) return unit == "pet" and "player" or (unit:gsub("pet", "")) end
-- Blizzard's CompactUnitFrame_UpdateUnitEvents registers UNIT_PET for the
-- button's own unit (CompactUnitFrame.lua:347), but its arg1 is the owner:
-- a pet button takes its owner's instead, so a new pet under the same token
-- (another demon) updates it. After every call to Blizzard's.
local function PetEvents(button)
    if mini[button] and button.unit then button:RegisterUnitEvent("UNIT_PET", Owner(button.unit)) end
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
    PetEvents(button)
    FullUpdate(button)
    if InCombatLockdown() then
        report.combatChanges = report.combatChanges + 1
        MoveAuras(button, unit)
    else
        -- Forced, so it also anchors after a move that failed in combat.
        Call(nil, UpdatePrivateAuras, button, true)
    end
end

local OnAttributeChanged = Entry("OnAttributeChanged", function(self, name, value)
    -- Blizzard's vehicle swap sets a unit we already show.
    if name == "unit" and value ~= self.unit and value ~= self.displayedUnit then SetUnit(self, value) end
end)

local OnEvent = Entry("OnEvent", function(self, event, ...)
    if DROPPED[event] then return end
    local unit = ...
    local full = FULL_UPDATE[event]
    if full then
        if self.unit and (full == true or unit == self.unit or unit == self.displayedUnit
            or full == "vehicle" and unit == "player" or event == "UNIT_PET" and mini[self] and unit == Owner(self.unit)) then
            FullUpdate(self)
        end
        return
    end
    local steps = EVENT_STEPS[event]
    if steps then
        if self.displayedUnit and (steps.all or unit == self.unit or unit == self.displayedUnit) then
            for _, name in ipairs(steps) do Step(self, name) end
        end
        return
    end
    Call(nil, CompactUnitFrame_OnEvent, self, event, ...)
end)

-- Blizzard keeps OnUpdate set while a frame has its own (button.OnUpdate).
-- Health and heal prediction are ours; Blizzard's does the auras and the
-- ready check decay.
local OnUpdate = Entry("OnUpdate", function(self, elapsed)
    if self.healthDirty then
        self.healthDirty = false
        Call(nil, UpdateHealth, self)
    end
    if self.healPredictionDirty then
        self.healPredictionDirty = false
        Step(self, "CompactUnitFrame_UpdateHealPrediction")
    end
    if (self.aurasDirty or self.readyCheckDecay) and not Call(nil, CompactUnitFrame_OnUpdate, self, elapsed) then
        self.aurasDirty = false -- Blizzard clears it after its update succeeds; a failing one would rerun every frame.
    end
end)

-- CompactUnitFrame_OnShow and OnHide, with our range and distance steps.
local OnShow = Entry("OnShow", function(self)
    Call(nil, CompactUnitFrame_UpdateUnitEvents, self)
    PetEvents(self)
    if self.displayedUnit then
        Step(self, "CompactUnitFrame_UpdateInRange")
        Step(self, "CompactUnitFrame_UpdateDistance")
    end
end)
local OnHide = Entry("OnHide", function(self)
    Call(nil, CompactUnitFrame_UpdateUnitEvents, self)
    PetEvents(self)
end)

for fn, name in pairs({ [LayoutPrediction] = "LayoutPrediction", [UpdateHealth] = "UpdateHealth",
    [RemoveAuras] = "RemoveAuras", [AddAuras] = "AddAuras", [UpdatePrivateAuras] = "UpdatePrivateAuras" }) do
    names[fn] = name
end

local function SetupButton(button, groupType, pet)
    button.groupType = groupType -- picks Edit Mode's Party or Raid Frames sizes
    mini[button] = pet
    button.OnEvent, button.OnUpdate = OnEvent, OnUpdate
    button:SetScript("OnShow", OnShow)
    button:SetScript("OnHide", OnHide)
    button:HookScript("OnAttributeChanged", OnAttributeChanged)
    local container = CreateFrame("Frame", nil, button)
    container:SetAllPoints(button)
    auraHolders[button] = {
        frame = container,
        settings = setmetatable({ SetAttribute = function(_, key, value) container:SetAttribute(key, value) end },
            { __index = button }),
    }
    button.UpdatePrivateAuras = UpdatePrivateAuras
    -- SecureUnitButton_OnLoad's clicks, once (Blizzard's SetUnit, which sets
    -- them, never runs on our buttons). Its "menu" would run Blizzard's menu
    -- code tainted; the secure "togglemenu" opens the same unit menu.
    button:RegisterForClicks("AnyUp")
    button:SetAttribute("*type1", "target")
    button:SetAttribute("*type2", "togglemenu")
    CompactUnitFrame_SetUpdateAllEvent(button, "GROUP_ROSTER_UPDATE") -- as Blizzard's raid frames
    Layout(button)
end

-- pets: a pet header (SecureGroupPetHeaderTemplate, SecureGroupHeaders.lua:537),
-- whose buttons get Blizzard's mini frame setup; nil if it made no buttons.
local function CreateHeader(name, groupType, count, attributes, pets)
    local header = CreateFrame("Frame", name, UIParent, pets and "SecureGroupPetHeaderTemplate" or "SecureGroupHeaderTemplate")
    header:SetAttribute("template", TEMPLATE)
    for key, value in pairs(attributes) do header:SetAttribute(key, value) end
    -- The layout first: with 40 buttons the update needs columnAnchorPoint (and point).
    header:SetAttribute("point", LAYOUTS.DOWN.point)
    header:SetAttribute("columnAnchorPoint", LAYOUTS.DOWN.columnAnchorPoint)
    -- Every button now, out of combat: one made in combat could not be set up.
    -- The header makes them in its own update, run securely by a state driver
    -- (our direct call would run it tainted); the real driver replaces this
    -- one in the same execution, so nothing is drawn in between.
    header:SetAttribute("startingIndex", 1 - count)
    RegisterAttributeDriver(header, "state-visibility", "show")
    -- ponytail: with the UI hidden (Alt-Z) at setup the header is not visible and
    -- makes nothing, so our call makes them, tainted as before v1.21.4. Pets
    -- are left out for the session instead (no new tainted update; /sui
    -- raidframes says so); a reload with the UI shown brings them.
    if not header:GetAttribute("child" .. count) then
        if pets then
            RegisterAttributeDriver(header, "state-visibility", "hide")
            return nil
        end
        SecureGroupHeader_Update(header)
    end
    for i = 1, count do SetupButton(header:GetAttribute("child" .. i), groupType, pets) end
    header:SetAttribute("startingIndex", 1) -- the header's update lays the group out
    return header
end

-- Blizzard's group title and, with Edit Mode's Display Border, its group
-- border: the atlas options_frame_child from 2 above and left of the shown
-- frames to 2 right and 3 below them (CompactRaidGroup.xml:67,
-- SetupBorderFrameAnchor at CompactRaidGroup.lua:89). Ours are on a plain
-- frame of ours, a child of the header's first button, which the header
-- shows exactly while the group has anyone: an empty group shows neither, as
-- Blizzard leaves an empty group out, and a roster change in combat needs no
-- code of ours. The frame ignores the button's alpha (range fading) and
-- takes Edit Mode's Opacity (ApplyRaidFrameLayout); it sits in the
-- BACKGROUND strata, under the buttons (LOW), as Blizzard's border is under
-- its frames.
local arts = {} -- header -> its title and border frame
local function Art(header, text)
    local art = CreateFrame("Frame", nil, header:GetAttribute("child1"))
    art:SetFrameStrata("BACKGROUND")
    art:SetIgnoreParentAlpha(true)
    art:SetPoint("TOPLEFT", header, "TOPLEFT", -2, 2)
    art:SetPoint("BOTTOMRIGHT", header, "BOTTOMRIGHT", 2, -3)
    art.border = art:CreateTexture(nil, "ARTWORK")
    art.border:SetAllPoints()
    art.border:SetAtlas("options_frame_child")
    art.title = art:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
    art.title:SetSize(50, TITLE) -- Blizzard's title button's
    art.title:SetText(text)
    arts[header] = art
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

-- WoW's settings for Blizzard's party and raid frames, as ours follow them.
-- Edit Mode's (Blizzard_EditMode/Shared/EditModeSystemTemplates.lua and
-- EditModeManager.lua), read through EditModeManagerFrame's getters, which
-- only look the value up (GetRegisteredSystemFrame, then the system frame's
-- settingMap), as DefaultCompactUnitFrameSetup already does from our code:
-- * Raid Frames, Groups (RaidGroupDisplayType): separate groups get one header
--   each, combined ones the raid header; vertical or horizontal picks Down or
--   Right (Up or Left with our Grow Up / Left). Separate groups each take a
--   line of their own (see LAYOUTS).
-- * Raid Frames, Row Size (combined groups) and Sort Players By (combined
--   groups; separate ones list by raid index): SetAttributes.
-- * Party Frames, Horizontal Groups and Sort Players By: the party header.
-- * Frame Width and Height, aura organization and icon sizes:
--   DefaultCompactUnitFrameSetup (pets: DefaultCompactMiniFrameSetup) reads
--   them for each button (Layout).
-- * Display Border: the group border (Art) and its spacing (PlaceGroups),
--   for the party and separate raid groups.
-- * Frame Size and Opacity: Edit Mode sets them as the scale and alpha of
--   PartyFrame and CompactRaidFrameContainer; ours copy them (GetScale, GetAlpha).
-- * Position: Place.
-- The Raid Frames CVars (Blizzard_CUFProfiles: incoming heals, power bars,
-- healer power bars only, aggro highlight, class colors, health bar colors,
-- buffs, debuffs, dispellable and larger role debuffs, dispel indicators,
-- health text, big defensives) reach DefaultCompactUnitFrameOptions and
-- DefaultCompactUnitFrameSetupOptions, which our copy and the setup read.
-- * Display Pets (raidOptionDisplayPets, a CVar Blizzard_CUFProfiles hands to
--   the raid manager, Blizzard_CompactUnitFrameProfiles.lua:118, then to
--   CompactRaidFrameContainer:SetDisplayPets): the pet headers list pets.
-- * The raid manager's hide switch (raidOptionIsShown): SetVisibility.
-- Before Edit Mode has loaded its layouts every setting reads 0;
-- EDIT_MODE_LAYOUTS_UPDATED then follows (FollowWoW).
local DEFAULT_WOW = { separate = true, raidVertical = true, rowSize = 5, raidSort = "GROUP", partyVertical = true,
    partySort = "GROUP", partyScale = 1, partyAlpha = 1, raidScale = 1, raidAlpha = 1, pets = false,
    partyBorder = false, raidBorder = false, viewGroups = 8 }
local function ReadWoW()
    local E, I, S = Enum.EditModeUnitFrameSetting, Enum.EditModeUnitFrameSystemIndices, Enum.EditModeSystem.UnitFrame
    local function Get(index, setting) return EditModeManagerFrame:GetSettingValue(S, index, setting) end
    local function Sort(value)
        local by = Enum.SortPlayersBy
        return value == by.Role and "ROLE" or value == by.Alphabetical and "NAME" or "GROUP"
    end
    local display, types = Get(I.Raid, E.RaidGroupDisplayType), Enum.RaidGroupDisplayType
    local rowSize = Get(I.Raid, E.RowSize)
    local sizes, view = Enum.ViewRaidSize, E.ViewRaidSize and Get(I.Raid, E.ViewRaidSize)
    return {
        separate = display == types.SeparateGroupsVertical or display == types.SeparateGroupsHorizontal,
        raidVertical = display == types.SeparateGroupsVertical or display == types.CombineGroupsVertical,
        rowSize = (rowSize or 0) >= 1 and rowSize or 5,
        raidSort = Sort(Get(I.Raid, E.SortPlayersBy)),
        partyVertical = Get(I.Party, E.UseHorizontalGroups) ~= 1,
        partySort = Sort(Get(I.Party, E.SortPlayersBy)),
        partyScale = PartyFrame:GetScale(), partyAlpha = PartyFrame:GetAlpha(),
        raidScale = CompactRaidFrameContainer:GetScale(), raidAlpha = CompactRaidFrameContainer:GetAlpha(),
        partyBorder = Get(I.Party, E.DisplayBorder) == 1, raidBorder = Get(I.Raid, E.DisplayBorder) == 1,
        -- As Blizzard's: on unless missing or "0" (CompactRaidFrameManager_SetDisplayPets).
        pets = (GetCVar("raidOptionDisplayPets") or "0") ~= "0",
        -- View Raid Size: the groups Edit Mode's raid box shows (GetNumRaidGroupsForcedShown,
        -- EditModeManager.lua:508); 8 if the setting is missing.
        viewGroups = sizes and view ~= nil and (view == sizes.Ten and 2 or view == sizes.TwentyFive and 5) or 8,
    }
end

-- Where Edit Mode puts Blizzard's frame (PartyFrame or CompactRaidFrameContainer):
-- its first point, worked out in screen coordinates from the relative frame's
-- rect (read-only calls), for our holder, a plain frame on UIParent, which
-- takes the same point there. Returns the holder and that point. Our secure
-- headers never anchor to a Blizzard frame: the anchor would protect it in
-- combat, and a hidden container's size is nonsense (its RefreshSize
-- measures visible frames only). Edit Mode keeps setting the points of
-- Blizzard's frames while we hide them. A drag in Edit Mode saves whichever
-- point the frame got (the nearest screen region's, or a snap target's), so
-- ours keep Blizzard's point: they grow from the spot Blizzard's would, Up
-- and Left too. With Blizzard's frames kept, our anchor (Move).
-- ponytail: ours don't follow a relative frame that moves until the next FollowWoW.
local function Place(holder, frame)
    if keptBlizzard then return anchor end
    local point, relativeTo, relativePoint, x, y = frame:GetPoint(1)
    local left, bottom, width, height
    if relativeTo then left, bottom, width, height = relativeTo:GetRect() end
    if not left then return anchor end
    local rx = relativePoint:find("LEFT") and 0 or relativePoint:find("RIGHT") and 1 or 0.5
    local ry = relativePoint:find("BOTTOM") and 0 or relativePoint:find("TOP") and 1 or 0.5
    local scale, own, ui = relativeTo:GetEffectiveScale(), frame:GetEffectiveScale(), UIParent:GetEffectiveScale()
    holder:ClearAllPoints()
    holder:SetPoint(point, UIParent, "BOTTOMLEFT", ((left + rx * width) * scale + x * own) / ui,
        ((bottom + ry * height) * scale + y * own) / ui)
    return holder, point
end

-- The raid groups, each on the previous one's `next` corner, the first in
-- the corner of `groups.at` (the groups' box, or our anchor). With separate
-- groups each used group gets room for its title above and, with Display
-- Border and vertical groups, Blizzard's 4 on each side
-- (CompactRaidGroup.lua:152). Blizzard leaves an empty group out
-- (RaidUtil_GetUsedGroups, Blizzard_CompactRaidFrameContainer.lua:466): an
-- empty header here is 0.1 across and gets no room. The pets start a line of
-- their own after the last group, as Blizzard's flow container starts one
-- after a group (FlowContainer.lua:163), five a line (EditModeManager.lua:484).
-- With Blizzard's frames hidden the box is sized to it all, as Blizzard's
-- container is to its groups (a ResizeLayoutFrame), on Blizzard's point.
-- Which groups are used changes with the roster, so this runs again a frame
-- after a group or pet header changes size (OnSizeChanged: a roster change,
-- or the state driver showing them when a party becomes a raid), out of
-- combat only (the headers are anchored to each other and to the box): in
-- combat a group that fills grows in place without its room, its title over
-- the group before, until combat ends.
-- With our Stack Groups From the Bottom (`bottom`, separate horizontal groups
-- only) the corners flip: Group 1 sits on the box's bottom corner and each
-- group on the top corner of the one before, past that one's title. The box
-- is then Edit Mode's raid box: View Raid Size's groups (2, 5 or 8), each a
-- title and a row (CompactRaidGroup_UpdateLayout, CompactRaidGroup.lua:95;
-- the border adds width only), on Blizzard's point, so a full raid fills it
-- as without the option. Edit Mode's own box also counts used groups past
-- those, and with ShowRaidFrames off shows only used groups; ours always
-- follows View Raid Size. A bigger raid, and the pets, go on above it. Each
-- header grows from its bottom (its buttons hang from its top, SecureGroupHeaders.lua:202),
-- so in combat a group that fills pushes the ones above it up; one that
-- empties leaves its title's room until combat ends.
-- With our Small Raid Corner (`corner`, the small layout only) the columns
-- sit in that corner of Edit Mode's raid box for its Groups (`box`, below),
-- Group 1 still on the left: from a right-hand corner the chain runs from
-- Group 8 to Group 1, each on the left of the one after it, and an empty
-- group overlaps its neighbour by its own width, so it takes no room, as
-- after the content. Each column hangs from the corner's edge, so in combat
-- a group that fills grows away from the corner and pushes the earlier ones
-- left (a right-hand corner) or up (a bottom one); columns line up on that
-- edge. The pets follow the last group in the chain: left of Group 1 from a
-- right-hand corner.
-- The box (`box`, Edit Mode's separate groups, with View Raid Size's groups):
-- horizontal, five frames and the border's 4 wide, a title and a row a
-- group; vertical, a column a group, each its border's 8 wider, a title and
-- five frames high (and the border's 2). Combined groups have none
-- (ApplyRaidFrameLayout): their box isn't worked out, so the corner isn't used.
local ACROSS = { TOPLEFT = "TOPRIGHT", TOPRIGHT = "TOPLEFT", BOTTOMLEFT = "BOTTOMRIGHT", BOTTOMRIGHT = "BOTTOMLEFT" }
local groups, fitPending -- groups: { layout, vertical, border, at, separate, boxed, bottom, box, boxGroups, corner, small }, set by ApplyRaidFrameLayout
local function PlaceGroups()
    fitPending = nil
    if not groups then return end
    if InCombatLockdown() then
        layoutPending = true
        return
    end
    local layout, vertical, border, separate = groups.layout, groups.vertical, groups.border, groups.separate
    local bottom, corner, nextCorner = groups.bottom, layout.corner, layout.next
    if bottom then corner, nextCorner = (corner:gsub("TOP", "BOTTOM")), (nextCorner:gsub("BOTTOM", "TOP")) end
    if groups.corner then corner, nextCorner = groups.corner, ACROSS[groups.corner] end
    local flip, atTop = corner:find("RIGHT") and -1 or 1, corner:find("TOP") ~= nil
    local first, last, step = 3, 10, 1
    if groups.corner and flip < 0 then first, last, step = 10, 3, -1 end
    local along, across, before, previous = 0, 0, false, false
    for k = first, last, step do
        local header = headers[k]
        local used = separate and header:GetAttribute("child1"):IsShown()
        local dx, dy = 0, 0
        if vertical then
            if used and border then dx = before and 8 or 4 end
            if groups.corner and not used then dx = -header:GetWidth() end
            if separate and k == first and atTop then dy = -TITLE end
        elseif bottom then
            if previous then dy = TITLE end -- the title of the group below
        elseif used then
            dy = -TITLE
        end
        header:ClearAllPoints()
        if k == first then
            header:SetPoint(corner, groups.at, corner, dx * flip, dy)
        else
            header:SetPoint(corner, headers[k - step], nextCorner, dx * flip, dy)
        end
        before, previous = before or used, used
        local width, height = header:GetSize()
        if vertical then
            along, across = along + dx + width, math.max(across, height)
        else
            along, across = along + (used and TITLE or 0) + height, math.max(across, width)
        end
    end
    if not separate then return end
    -- The border's room past the content, as Blizzard's group frame has it:
    -- vertical, the last group's right inset; horizontal, the 4 its width
    -- gains on the right only, its frames not inset (CompactRaidGroup.lua:104, :122).
    local margin = border and before and 4 or 0
    local width, height
    if vertical then
        width, height = along + margin, TITLE + across + (border and before and 2 or 0)
    else
        width, height = math.max(across + margin, 0.1), along
    end
    local pets = headers[RAID_PETS]
    if pets then
        local dx, dy = vertical and margin or 0, vertical and atTop and TITLE or 0
        if bottom then dy = previous and TITLE or 0 end
        pets:ClearAllPoints()
        pets:SetPoint(corner, headers[last], nextCorner, dx * flip, dy)
        if pets:GetAttribute("child1"):IsShown() then
            if vertical then
                width, height = width + pets:GetWidth(), math.max(height, pets:GetHeight())
            else
                width, height = math.max(width, pets:GetWidth()), height + pets:GetHeight()
            end
        end
    end
    if groups.boxed then
        if groups.box then -- Edit Mode's box: its height for the bottom stack, all of it for a corner
            local frameWidth, frameHeight = headers[3]:GetAttribute("child1"):GetSize()
            local n, boxWidth = groups.boxGroups, nil
            if groups.box == "vertical" then
                boxWidth, height = n * (frameWidth + (border and 8 or 0)), TITLE + 5 * frameHeight + (border and 2 or 0)
            else
                boxWidth, height = 5 * frameWidth + (border and 4 or 0), n * (TITLE + frameHeight)
            end
            if groups.corner then width = boxWidth end
        end
        local scale = headers[3]:GetScale()
        raidHolder:SetSize(width * scale, height * scale)
    end
end
local FitNextFrame = Entry("PlaceGroups", PlaceGroups)
local function ScheduleFit() -- one fit for a burst of size changes
    if groups and groups.separate and not fitPending then
        fitPending = true
        C_Timer.After(0, FitNextFrame)
    end
end

-- Ours show by group, by their state drivers. With Blizzard's frames hidden,
-- Edit Mode shows Blizzard's in their place (HideBlizzard), so ours hide while
-- it is open: Edit Mode's EditMode.Enter and EditMode.Exit callbacks. Drivers
-- change only out of combat: combat starting with Edit Mode open shows ours
-- (PLAYER_REGEN_DISABLED fires before the lockdown), and its end hides them
-- again if Edit Mode is still open.
-- The party header would also show your subgroup in a raid.
-- The raid manager's hide switch (RaidFrameHiddenModeToggleMixin:OnClick,
-- Blizzard_CompactRaidFrameManager.lua:1389) flips raidOptionIsShown, which
-- Blizzard_CUFProfiles hands to the manager (:995): it hides the raid
-- container, not the party frames (:1027). Ours: the raid headers, groups
-- and pets hide by their drivers, out of combat (FollowWoW, on CVAR_UPDATE).
local VISIBILITY = { "[group:raid] hide; [group:party] show; hide", "[group:raid] show; hide" }
local driven -- "group", "party" (the raid hidden) or "hide": what our drivers do now
local function SetVisibility(combatStarting)
    if not headers or InCombatLockdown() then return end
    local want = not keptBlizzard and not combatStarting and EditModeManagerFrame:IsEditModeActive() and "hide"
        or GetCVar("raidOptionIsShown") == "0" and "party" or "group"
    if want == driven then return end
    driven = want
    for i, header in ipairs(headers) do
        local party = i == 1 or i == PARTY_PETS
        local hide = want == "hide" or want == "party" and not party
        RegisterAttributeDriver(header, "state-visibility", hide and "hide" or VISIBILITY[party and 1 or 2])
    end
end
local OnEditMode = Entry("Edit Mode", function() SetVisibility() end)

local OnCombatEnd = Entry("combat end", function()
    if waiting then
        waiting = nil
        ScarletUI:SetupRaidFrames()
    end
    SetVisibility()
    for button in pairs(pending) do
        pending[button] = nil
        report.redone = report.redone + 1
        SetUnit(button, button.unit)
    end
    local redraw = {} -- the guard may mark its button again
    for button in pairs(recolor) do redraw[button], recolor[button] = true, nil end
    for button in pairs(redraw) do Step(button, "CompactUnitFrame_UpdateHealthColor") end
    if layoutPending then ScarletUI:ApplyRaidFrameLayout() end
end)

-- The client names the add-on whose code tainted the call, which for ours can
-- be another's (Attune's AceAddon ran our setup at login): our frame names say
-- it is ours.
local function OnBlocked(_, addon, call)
    call = tostring(call)
    if addon ~= "ScarletUI" and not call:find("^ScarletUI") then return end
    if where then call = call .. " in " .. where end
    if not report.blocked[call] then
        report.blockedOrder[#report.blockedOrder + 1] = call
        ScarletUI:Print("Raid frames: Blizzard blocked " .. call .. " in combat. /sui raidframes lists every blocked call.")
    end
    report.blocked[call] = (report.blocked[call] or 0) + 1
end

-- A change to WoW's settings reaches Blizzard's frames first (Edit Mode's
-- manager on its events, Blizzard_CUFProfiles on CVAR_UPDATE through
-- CVarCallbackRegistry); ours follow a frame later, so they read the new
-- values, as Blizzard's apply them with no reload. The triggers: Edit Mode's
-- EDIT_MODE_LAYOUTS_UPDATED and PLAYER_SPECIALIZATION_CHANGED (a spec can
-- switch layouts), its EditMode.Exit callback, and CVAR_UPDATE for raid*.
-- In combat the display options (CVars) apply at once; the sizes, layout,
-- scale, opacity, position, pets and the hide switch, which are protected,
-- wait for combat to end.
local function FollowWoW()
    followPending = nil
    if not headers then return end
    CopyOptions()
    for _, header in ipairs(headers) do
        local i, child = 1, header:GetAttribute("child1")
        while child do
            if child.unit then FullUpdate(child) else Layout(child) end
            i = i + 1
            child = header:GetAttribute("child" .. i)
        end
    end
    ScarletUI:ApplyRaidFrameLayout()
    SetVisibility()
end
local FollowNextFrame = Entry("FollowWoW", FollowWoW)
local function ScheduleFollow()
    if headers and not followPending then
        followPending = true
        C_Timer.After(0, FollowNextFrame)
    end
end

-- The holder that hides Blizzard's frame outside Edit Mode: shown, on Edit
-- Mode's window (EditModeManagerFrame), which Blizzard's code shows exactly
-- while it is open (EditModeManager.lua's OnShow and OnHide enter and exit
-- Edit Mode), so Blizzard's OnShow and OnHide for the frame run from
-- Blizzard's code. On the window's Border, not the window: the window is a
-- ResizeLayoutFrame whose Layout (on every show) reads fields on each child,
-- and one our code set would taint it. The Border (a NineSlice panel, never
-- hidden) is out of that layout by Blizzard's own ignoreInLayout and lays out
-- nothing itself, so nothing of Blizzard's reads the holder. The frame keeps
-- its own strata (LOW for the party, HIGH for the raid), not the window's
-- DIALOG. Its effective scale stays UIParent's: the window and its Border
-- have scale 1 and its panel entry no checkFit.
local function HideBlizzard(frame)
    local holder = CreateFrame("Frame", nil, EditModeManagerFrame.Border)
    holder:SetFrameStrata(frame:GetFrameStrata())
    return holder
end

local function Missing()
    local missing = {}
    for _, name in ipairs(NEEDED) do
        if _G[name] == nil then missing[#missing + 1] = name end
    end
    if EditModeManagerFrame and not EditModeManagerFrame.Border then missing[#missing + 1] = "EditModeManagerFrame.Border" end
    for _, template in ipairs({ "SecureGroupHeaderTemplate", TEMPLATE, "SecureGroupPetHeaderTemplate" }) do
        if C_XMLUtil and not C_XMLUtil.GetTemplateInfo(template) then missing[#missing + 1] = template end
    end
    return missing[1] and missing
end

ScarletUI.SetupRaidFrames = Entry("SetupRaidFrames", function(self)
    if headers or not self.db.global.raidFrames.enabled then return end
    local missing = Missing()
    if missing then
        status = "not set up, this client lacks " .. table.concat(missing, ", ")
        self:Print("Raid frames: " .. status .. ". Blizzard's party and raid frames are unchanged.")
        return
    end
    if not handlersRegistered then
        handlersRegistered = true
        self:RegisterEventHandler("PLAYER_REGEN_DISABLED", function()
            if unlocked then SetLocked(true) end
            SetVisibility(true)
        end)
        self:RegisterEventHandler("PLAYER_REGEN_ENABLED", OnCombatEnd)
        self:RegisterEventHandler("ADDON_ACTION_BLOCKED", OnBlocked)
        self:RegisterEventHandler("ADDON_ACTION_FORBIDDEN", OnBlocked)
        self:RegisterEventHandler("EDIT_MODE_LAYOUTS_UPDATED", ScheduleFollow)
        -- Vertical Groups in Small Raids: relayout only when the raid crosses 10
        -- (in combat ApplyRaidFrameLayout waits for it to end, then recounts).
        self:RegisterEventHandler("GROUP_ROSTER_UPDATE", Entry("roster change", function()
            if groups and self.db.global.raidFrames.smallRaidVertical
                and (GetNumGroupMembers() <= 10) ~= groups.small then
                self:ApplyRaidFrameLayout()
            end
        end))
        self:RegisterEventHandler("PLAYER_SPECIALIZATION_CHANGED", function(_, unit)
            if unit == nil or unit == "player" then ScheduleFollow() end
        end)
        self:RegisterEventHandler("CVAR_UPDATE", function(_, name)
            if type(name) == "string" and name:find("^raid") then ScheduleFollow() end
        end)
        -- A public callback registry, not a hook: its TriggerEvent runs each
        -- callback through securecallfunction or secureexecuterange
        -- (Blizzard_SharedXMLBase/CallbackRegistry.lua), so ours can't taint
        -- Edit Mode's enter and exit, which fire it last (EditModeManager.lua).
        if EventRegistry then
            EventRegistry:RegisterCallback("EditMode.Enter", OnEditMode, {})
            EventRegistry:RegisterCallback("EditMode.Exit", function()
                OnEditMode()
                ScheduleFollow()
            end, {})
        end
    end
    if InCombatLockdown() then -- a reload in combat
        waiting, status = true, "waiting for combat to end"
        return
    end
    local started = debugprofilestop()
    CheckSupport()
    keptBlizzard = self.db.global.raidFrames.keepBlizzard
    anchor = CreateAnchor()
    PlaceAnchor()
    SetLocked(true)
    partyHolder, raidHolder = CreateFrame("Frame", nil, UIParent), CreateFrame("Frame", nil, UIParent)
    partyHolder:SetSize(1, 1)
    raidHolder:SetSize(1, 1)
    headers = {
        CreateHeader("ScarletUIPartyHeader", CompactRaidGroupTypeEnum.Party, 5,
            { showParty = true, showPlayer = true, unitsPerColumn = 5, maxColumns = 1 }),
        CreateHeader("ScarletUIRaidHeader", CompactRaidGroupTypeEnum.Raid, 40,
            { showRaid = true, groupBy = "GROUP", groupingOrder = GROUP_ORDER, unitsPerColumn = 5, maxColumns = 8 }),
    }
    -- Raid groups for separate groups: shown only when SetAttributes gives
    -- them showRaid. An empty one shrinks to nothing, as Blizzard leaves out
    -- an empty group.
    for k = 1, 8 do
        headers[2 + k] = CreateHeader("ScarletUIRaidGroup" .. k, CompactRaidGroupTypeEnum.Raid, 5,
            { groupFilter = tostring(k), unitsPerColumn = 5, maxColumns = 1, minWidth = 0.1, minHeight = 0.1 })
        headers[2 + k]:HookScript("OnSizeChanged", ScheduleFit) -- our own frame; see PlaceGroups
    end
    -- The pets, listed only with WoW's Display Pets on (SetAttributes).
    local partyPets = CreateHeader("ScarletUIPartyPetHeader", CompactRaidGroupTypeEnum.Party, 5,
        { showPlayer = true, unitsPerColumn = 5, maxColumns = 1, minWidth = 0.1, minHeight = 0.1 }, true)
    local raidPets = partyPets and CreateHeader("ScarletUIRaidPetHeader", CompactRaidGroupTypeEnum.Raid, 40,
        { unitsPerColumn = 5, maxColumns = 8, minWidth = 0.1, minHeight = 0.1 }, true)
    if raidPets then
        headers[PARTY_PETS], headers[RAID_PETS] = partyPets, raidPets
        raidPets:HookScript("OnSizeChanged", ScheduleFit)
    else
        report.petsSkipped = true
    end
    Art(headers[1], PARTY)
    for k = 1, 8 do Art(headers[2 + k], GROUP_NUMBER:format(k)) end
    self:ApplyRaidFrameLayout()
    driven = nil
    SetVisibility()
    -- Last, so a failure above leaves Blizzard's frames alone.
    if not keptBlizzard then
        PartyFrame:SetParent(HideBlizzard(PartyFrame))
        CompactRaidFrameContainer:SetParent(HideBlizzard(CompactRaidFrameContainer))
    end
    status, report.setupTime = nil, debugprofilestop() - started
end)

function ScarletUI:ApplyRaidFrameLayout()
    if not headers then return end
    if InCombatLockdown() then
        layoutPending = true
        return
    end
    layoutPending = nil
    local settings = self.db.global.raidFrames
    local read, wow = Call(nil, ReadWoW)
    if not read then wow = DEFAULT_WOW end
    -- Edit Mode's raid box (PlaceGroups) and its starting corner, for the
    -- bottom stack and Small Raid Corner, before the small layout's override.
    local box = wow.separate and (wow.raidVertical and "vertical" or "horizontal") or nil
    local boxCorner = LAYOUTS[Direction(wow.raidVertical, settings.reverse)].corner
    -- Our Vertical Groups in Small Raids: 10 or fewer players, separate
    -- vertical groups whatever Edit Mode's Groups (DEFAULT_WOW already is).
    local small = settings.smallRaidVertical and GetNumGroupMembers() <= 10 or false
    if small and read then wow.separate, wow.raidVertical = true, true end
    local placed, raidAt, raidPoint = Call(nil, Place, raidHolder, CompactRaidFrameContainer)
    if not placed then raidAt = anchor end
    local partyAt, partyPoint
    placed, partyAt, partyPoint = Call(nil, Place, partyHolder, PartyFrame)
    if not placed then partyAt = anchor end
    local groupLayout
    for index, header in ipairs(headers) do
        -- The header never clears a shown button's points, so the old direction's would stay.
        local i, child = 1, header:GetAttribute("child1")
        while child do
            child:ClearAllPoints()
            i = i + 1
            child = header:GetAttribute("child" .. i)
        end
        local party = index == 1 or index == PARTY_PETS
        header:SetScale(party and wow.partyScale or wow.raidScale)
        header:SetAlpha(party and wow.partyAlpha or wow.raidAlpha)
        -- One relayout with every attribute, by the header's own update (when
        -- shown): the last change, after _ignore is cleared, starts it. The
        -- sort's groupBy needs its groupingOrder in the same run.
        header:SetAttribute("_ignore", "attributeChanges")
        local layout = SetAttributes(header, index, wow, settings)
        if index == 3 then groupLayout = layout end
        header:ClearAllPoints()
        if index == 1 then
            -- A header that sizes itself, on Blizzard's point (or our anchor's
            -- corner), below the title and right of PartyFrame's 2 padding,
            -- 4 more inside the border (PartyFrame.lua:124, CompactRaidGroup.lua:152).
            local at, pad = partyPoint or layout.corner, wow.partyBorder and 6 or 2
            header:SetPoint(at, partyAt, at, at:find("RIGHT") and -pad or at:find("LEFT") and pad or 0,
                at:find("TOP") and -TITLE or 0)
        elseif index == 2 then -- Blizzard's flow starts in the container's corner, with no title
            local at = raidPoint or layout.corner
            header:SetPoint(at, raidAt, at)
        elseif index == PARTY_PETS then
            -- Below the party, past its border (CompactPartyFrame.lua:66).
            local side = layout.corner:find("RIGHT") and "RIGHT" or "LEFT"
            local dx = wow.partyBorder and not wow.partyVertical and (side == "LEFT" and -2 or 2) or 0
            header:SetPoint("TOP" .. side, headers[1], "BOTTOM" .. side, dx, wow.partyBorder and -3 or 0)
        elseif index == RAID_PETS and not wow.separate then
            -- A line of their own after the players: Blizzard's go on in
            -- the players' last line, which a second header can't.
            header:SetPoint(layout.corner, headers[2], layout.next)
        end -- the groups, and the pets after them: PlaceGroups
        header:SetAttribute("_ignore", nil)
        header:SetAttribute("scarletUILayout", (header:GetAttribute("scarletUILayout") or 0) + 1)
        local art = arts[header]
        if art then
            art.title:ClearAllPoints()
            art.title:SetPoint("BOTTOM" .. layout.title, header, "TOP" .. layout.title)
            art.border:SetShown(index == 1 and wow.partyBorder or index > 2 and wow.raidBorder)
            art:SetAlpha(party and wow.partyAlpha or wow.raidAlpha)
        end
    end
    -- The headers have laid out (each in its own update, run by the last attribute).
    local bottom = settings.stackFromBottom and wow.separate and not wow.raidVertical or nil
    local corner = small and box and settings.smallRaidCorner ~= "POINT" and settings.smallRaidCorner or nil
    if (bottom or corner) and not raidPoint then -- Blizzard's kept: our box hangs from the anchor's corner
        raidHolder:ClearAllPoints()
        raidHolder:SetPoint(boxCorner, anchor, boxCorner)
        raidAt = raidHolder
    end
    groups = { layout = groupLayout, vertical = wow.raidVertical, border = wow.raidBorder, at = raidAt,
        separate = wow.separate, boxed = raidPoint ~= nil or bottom or corner ~= nil, bottom = bottom,
        box = (bottom or corner) and box, boxGroups = wow.viewGroups, corner = corner, small = small }
    PlaceGroups()
end

function ScarletUI:RaidFramesReady() return headers ~= nil end
function ScarletUI:RaidFramesUnlocked() return unlocked end
-- Move and Reset Position: only beside Blizzard's frames; hidden, ours sit where Edit Mode puts Blizzard's.
function ScarletUI:RaidFramesMovable() return headers ~= nil and keptBlizzard end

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
            or "- Mode: Blizzard's party and raid frames are hidden; ours sit where Edit Mode puts them.")
    end
    if report.setupTime then self:Print(("- Setup took %.0f ms."):format(report.setupTime)) end
    if report.petsSkipped then
        self:Print("- Pets: off this session, the UI was hidden (Alt-Z) when the raid frames were set up. /reload shows them.")
    end
    if not report.off[1] then self:Print("- No display has been turned off this session.") end
    for _, entry in ipairs(report.off) do
        local why = entry.unsupported and "not supported" or "failed " .. seen[entry[2]] .. "x"
        self:Print("- Off: " .. entry[1] .. " (" .. why .. "). " .. entry[2] .. (entry.context and " " .. entry.context or ""))
    end
    for _, call in ipairs(report.blockedOrder) do
        self:Print("- Blocked: " .. call .. " (" .. report.blocked[call] .. "x)")
    end
    for _, entry in ipairs(report.other) do
        self:Print("- Other error (" .. seen[entry[1]] .. "x): " .. entry[1] .. " " .. entry.context)
    end
    self:Print("- Group changes in combat: " .. report.combatChanges .. ", redone after combat: " .. report.redone .. ".")
end

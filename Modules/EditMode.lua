local AceConfigRegistry = LibStub("AceConfigRegistry-3.0")

local EDIT_MODE_ADDON = "Blizzard_EditMode"
local PROFILE_PREFIX = "ScarletUI - "

local function GetEditModeLibrary()
    return LibStub("LibEditModeOverride-1.0", true)
end

local function ResolveEnum(value)
    if type(value) ~= "table" or not value.enumTable then
        return value
    end

    local enumTable = Enum and Enum[value.enumTable]
    return enumTable and enumTable[value.key]
end

local function NotifyOptions()
    AceConfigRegistry:NotifyChange("ScarletUI")
end

StaticPopupDialogs.SCARLET_EDIT_MODE_INSTALL = {
    text = "<Scarlet UI - Edit Mode>\n\nSet up ScarletUI's %s preset in Blizzard Edit Mode?\n\nThis arranges your frame positions and layout for your display.",
    button1 = "Set Up Preset",
    button2 = "Not Now",
    OnAccept = function(_, data)
        if data then ScarletUI:InstallEditModeProfile(data.variant) end
    end,
    OnCancel = function(_, data)
        if data then ScarletUI:DismissEditModePrompt(data.variant) end
    end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
}

StaticPopupDialogs.SCARLET_EDIT_MODE_SWITCH = {
    text = "<Scarlet UI - Edit Mode>\n\nSwitch your Blizzard Edit Mode layout to ScarletUI's %s preset?\n\nThis changes your frame positions and layout.",
    button1 = "Use Preset",
    button2 = "Keep Current",
    OnAccept = function(_, data)
        if data then
            ScarletUI:MarkEditModeActivationPrompted(data.variant)
            ScarletUI:SwitchEditModeProfile(data.variant)
        end
    end,
    OnCancel = function(_, data, reason)
        if reason == "clicked" then
            ScarletUI.db.global.editMode.suppressPrompts = true
        end
        if data then ScarletUI:MarkEditModeActivationPrompted(data.variant) end
    end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
}

StaticPopupDialogs.SCARLET_EDIT_MODE_RESTORE = {
    text = '<Scarlet UI>\n\nRestore "%s" to the ScarletUI defaults? Changes made to that Edit Mode profile will be replaced.',
    button1 = "Restore",
    button2 = "Cancel",
    OnAccept = function(_, data)
        if data then ScarletUI:InstallEditModeProfile(data.variant, true) end
    end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
}

function ScarletUI:IsEditModeSupported()
    return C_EditMode ~= nil
        and Enum ~= nil
        and Enum.EditModeLayoutType ~= nil
        and (Enum.EditModeLayoutType.Account ~= nil or Enum.EditModeLayoutType.Character ~= nil)
end

function ScarletUI:GetEditModeVariant()
    local width = UIParent and UIParent:GetWidth() or GetScreenWidth()
    local height = UIParent and UIParent:GetHeight() or GetScreenHeight()

    if not width or not height or height == 0 then
        return "STANDARD"
    end

    local aspect = width / height
    if aspect >= 2.1 then
        return "ULTRAWIDE"
    elseif width <= 1500 then
        return "COMPACT"
    end

    return "STANDARD"
end

function ScarletUI:GetEditModeVariantLabel(variant)
    local layout = self.editModeLayouts and self.editModeLayouts[variant]
    return layout and layout.label or "Standard"
end

function ScarletUI:GetEditModeProfileName(variant)
    return PROFILE_PREFIX .. self:GetEditModeVariantLabel(variant or self:GetEditModeVariant())
end

function ScarletUI:GetEditModePromptKey(variant)
    local client = self:GetWoWVersion()
    return string.format("%s:%s", client, variant)
end

function ScarletUI:DismissEditModePrompt(variant)
    local key = self:GetEditModePromptKey(variant)
    self.db.char.editMode.declinedVersions[key] = self.editModeLayoutSchemaVersion
end

function ScarletUI:MarkEditModeActivationPrompted(variant)
    local key = self:GetEditModePromptKey(variant)
    self.db.char.editMode.activationPromptedVersions[key] = self.editModeLayoutSchemaVersion
end

function ScarletUI:FindEditModeFrame(settingsKey)
    local candidates = self.editModeFrameCandidates[settingsKey] or {}
    local library = GetEditModeLibrary()

    for _, frameName in ipairs(candidates) do
        -- Dotted names reach child frames, which have no global name.
        local frame = _G
        for key in frameName:gmatch("[^.]+") do
            frame = type(frame) == "table" and frame[key] or nil
        end
        if frame then
            local managed = false
            if library then
                local ok, result = pcall(library.HasEditModeSettings, library, frame)
                managed = ok and result
            end
            if managed then
                return frame
            end
        end
    end

    return nil
end

function ScarletUI:ApplyEditModeLayout(variant)
    local library = GetEditModeLibrary()
    if not library then
        return false, "LibEditModeOverride-1.0 is unavailable"
    end

    local frames = self:GetEditModeLayoutDefinition(variant)
    self.editModeSkippedSystems = {}

    for settingsKey, definition in pairs(frames) do
        local frame = self:FindEditModeFrame(settingsKey)
        if frame then
            -- relativeTo names another layout key so snapped frames follow it;
            -- nil or "UIParent" anchors to the screen.
            local relativeTo = UIParent
            local snapped = definition.relativeTo and definition.relativeTo ~= "UIParent"
            if snapped then
                relativeTo = self:FindEditModeFrame(definition.relativeTo)
            end

            local anchor = definition
            if snapped and not relativeTo and definition.fallback then
                anchor, relativeTo, snapped = definition.fallback, UIParent, false
            end

            if anchor.point and snapped and not relativeTo then
                table.insert(self.editModeSkippedSystems, settingsKey .. " anchor: " .. definition.relativeTo .. " is unavailable")
            elseif anchor.point then
                local ok, reason = pcall(
                    library.ReanchorFrame,
                    library,
                    frame,
                    anchor.point,
                    relativeTo,
                    anchor.relativePoint or anchor.point,
                    anchor.x or 0,
                    anchor.y or 0
                )
                if not ok then
                    table.insert(self.editModeSkippedSystems, settingsKey .. " anchor: " .. tostring(reason))
                end
            end

            for _, settingInfo in ipairs(definition.settings or {}) do
                local setting = ResolveEnum(settingInfo.setting)
                local value = ResolveEnum(settingInfo.value)
                if setting ~= nil and value ~= nil then
                    local ok, reason = pcall(library.SetFrameSetting, library, frame, setting, value)
                    if not ok then
                        table.insert(self.editModeSkippedSystems, settingsKey .. " setting: " .. tostring(reason))
                    end
                end
            end
        else
            table.insert(self.editModeSkippedSystems, settingsKey .. ": unsupported by this client")
        end
    end

    return true
end

function ScarletUI:LoadEditModeLayouts()
    local library = GetEditModeLibrary()
    if not library or not library:IsReady() then
        return false
    end

    local ok, reason = pcall(library.LoadLayouts, library)
    if not ok then
        self.editModeLastError = tostring(reason)
        return false
    end

    self.editModeReady = true
    self.editModeLastError = nil
    return true
end

function ScarletUI:DoesEditModeProfileExist(variant)
    local library = GetEditModeLibrary()
    if not self.editModeReady or not library then
        return false
    end

    local ok, result = pcall(library.DoesLayoutExist, library, self:GetEditModeProfileName(variant))
    return ok and result
end

function ScarletUI:GetActiveEditModeProfile()
    local library = GetEditModeLibrary()
    if not self.editModeReady or not library then
        return nil
    end

    local ok, result = pcall(library.GetActiveLayout, library)
    return ok and result or nil
end

function ScarletUI:InstallEditModeProfile(variant, replace)
    variant = variant or self:GetEditModeVariant()

    if self:InCombat() then
        self.pendingEditModeAction = { action = "install", variant = variant, replace = replace }
        self:Print("The Edit Mode profile will be installed or updated when combat ends.")
        return
    end

    if not self:LoadEditModeLayouts() then
        self:Print("Edit Mode is not ready yet. Please try again in a moment.")
        return
    end

    local library = GetEditModeLibrary()
    local profileName = self:GetEditModeProfileName(variant)
    local exists = self:DoesEditModeProfileExist(variant)
    local operation = exists and "update" or "install"

    local ok, reason = pcall(function()
        if not exists then
            local layoutType = Enum.EditModeLayoutType.Account or Enum.EditModeLayoutType.Character
            library:AddLayout(layoutType, profileName)
        else
            -- Update the existing layout in place. Deleting an active layout
            -- makes Blizzard immediately select a preset, which can redirect
            -- the following edits into that preset instead of ScarletUI's.
            library:SetActiveLayout(profileName)
        end

        local applied, applyReason = self:ApplyEditModeLayout(variant)
        if not applied then
            error(applyReason)
        end

        library:ApplyChanges()
    end)

    if not ok then
        self.editModeLastError = tostring(reason)
        self:Print("Unable to " .. operation .. " the Edit Mode profile: " .. tostring(reason))
        NotifyOptions()
        return
    end

    local key = self:GetEditModePromptKey(variant)
    self.db.global.editMode.installed[key] = {
        name = profileName,
        version = self.editModeLayoutSchemaVersion,
    }
    self.db.char.editMode.promptedVersions[key] = self.editModeLayoutSchemaVersion
    self.db.char.editMode.declinedVersions[key] = nil
    self.db.char.editMode.activationPromptedVersions[key] = self.editModeLayoutSchemaVersion
    self.db.char.editMode.lastDisplayVariant = variant
    self.editModeLastError = nil

    self:Print(profileName .. (exists and " updated and activated." or " installed and activated."))
    NotifyOptions()
end

function ScarletUI:SwitchEditModeProfile(variant)
    variant = variant or self:GetEditModeVariant()
    if self:InCombat() then
        self.pendingEditModeAction = { action = "switch", variant = variant }
        self:Print("The Edit Mode profile will be switched when combat ends.")
        return
    end

    if not self:LoadEditModeLayouts() or not self:DoesEditModeProfileExist(variant) then
        self:InstallEditModeProfile(variant)
        return
    end

    local library = GetEditModeLibrary()
    local ok, reason = pcall(function()
        library:SetActiveLayout(self:GetEditModeProfileName(variant))
        library:ApplyChanges()
    end)

    if not ok then
        self.editModeLastError = tostring(reason)
        self:Print("Unable to switch Edit Mode profiles: " .. tostring(reason))
        return
    end

    self.db.char.editMode.lastDisplayVariant = variant
    self:MarkEditModeActivationPrompted(variant)
    self:Print(self:GetEditModeProfileName(variant) .. " activated.")
    NotifyOptions()
end

function ScarletUI:RestoreEditModeProfile()
    local variant = self:GetEditModeVariant()
    StaticPopup_Show(
        "SCARLET_EDIT_MODE_RESTORE",
        self:GetEditModeProfileName(variant),
        nil,
        { variant = variant }
    )
end

function ScarletUI:OpenEditMode()
    if self:InCombat() then
        self:Print("Cannot open Edit Mode while in combat.")
        return
    end

    if C_AddOns and C_AddOns.LoadAddOn then
        pcall(C_AddOns.LoadAddOn, EDIT_MODE_ADDON)
    elseif LoadAddOn then
        pcall(LoadAddOn, EDIT_MODE_ADDON)
    end

    if EditModeManagerFrame then
        ShowUIPanel(EditModeManagerFrame)
    else
        self:Print("Blizzard Edit Mode is unavailable on this client.")
    end
end

function ScarletUI:EvaluateEditModeProfilePrompt()
    -- A fresh install is asked in the welcome window instead.
    if self.db.global.editMode.suppressPrompts or not self.editModeReady
        or self.db.global.welcome == "pending" then
        return
    end

    local variant = self:GetEditModeVariant()
    local profileName = self:GetEditModeProfileName(variant)
    local key = self:GetEditModePromptKey(variant)
    local exists = self:DoesEditModeProfileExist(variant)
    local active = self:GetActiveEditModeProfile()

    if not exists then
        if self.db.char.editMode.declinedVersions[key] ~= self.editModeLayoutSchemaVersion then
            StaticPopup_Show(
                "SCARLET_EDIT_MODE_INSTALL",
                self:GetEditModeVariantLabel(variant),
                nil,
                { variant = variant }
            )
        end
    elseif active ~= profileName
        and self.db.char.editMode.activationPromptedVersions[key] == nil then
        StaticPopup_Show(
            "SCARLET_EDIT_MODE_SWITCH",
            self:GetEditModeVariantLabel(variant),
            nil,
            { variant = variant }
        )
    end

    self.db.char.editMode.lastDisplayVariant = variant
    NotifyOptions()
end

function ScarletUI:HandleEditModeDisplayChanged()
    C_Timer.After(1, function()
        if not ScarletUI.editModeReady then
            return
        end

        ScarletUI:EvaluateEditModeProfilePrompt()
    end)
end

function ScarletUI:TryInitializeEditModeProfile()
    if not self.editMode or not self:LoadEditModeLayouts() then
        return
    end

    self:EvaluateEditModeProfilePrompt()
end

function ScarletUI:InitializeEditMode()
    if C_AddOns and C_AddOns.LoadAddOn then
        pcall(C_AddOns.LoadAddOn, EDIT_MODE_ADDON)
    elseif LoadAddOn then
        pcall(LoadAddOn, EDIT_MODE_ADDON)
    end

    self.editMode = self:IsEditModeSupported()
    self:InitializeEditModeBoxes()
    if not self.editMode or self.editModeEventsRegistered then
        return
    end

    self.editModeEventsRegistered = true
    self:RegisterEventHandler("EDIT_MODE_LAYOUTS_UPDATED", function()
        ScarletUI:TryInitializeEditModeProfile()
    end)
    self:RegisterEventHandler("DISPLAY_SIZE_CHANGED", function()
        ScarletUI:HandleEditModeDisplayChanged()
    end)
    self:RegisterEventHandler("UI_SCALE_CHANGED", function()
        ScarletUI:HandleEditModeDisplayChanged()
    end)
    self:RegisterEventHandler("PLAYER_REGEN_ENABLED", function()
        local pending = ScarletUI.pendingEditModeAction
        ScarletUI.pendingEditModeAction = nil
        if pending then
            if pending.action == "switch" then
                ScarletUI:SwitchEditModeProfile(pending.variant)
            else
                ScarletUI:InstallEditModeProfile(pending.variant, pending.replace)
            end
        end
    end)

    C_Timer.After(0, function()
        ScarletUI:TryInitializeEditModeProfile()
    end)
end

-- Scarlet UI's own movable frames in Edit Mode: a labelled red box for each,
-- shown or not, while Edit Mode is open. Dragging one (or the arrow keys over it)
-- saves the frame's position where its own drag handle does; right-click puts
-- it back. The boxes are plain frames of ours on UIParent and nothing hangs on
-- them, so none is protected; combat puts them away before its lockdown (the
-- reminders' bar can't move after) and its end brings them back.
-- Each module lists its boxes in one of these fields. A box has a `label`,
-- Spot() (point, relativePoint, x, y on UIParent), Save(from, exact) (saves
-- where the frame `from` stands and moves the real one there; `exact` after a
-- snap or an arrow key, whose spot isn't to be rounded), Reset(), Showing()
-- (whether the real frame shows), and maybe Shown().
-- Size() gives the real frame's size while it shows. While it doesn't, the box
-- holds a sample: Draw(sample) draws what the real one would show, with the
-- player's settings, on a plain frame of ours at the box's middle, sets that
-- frame's size, and returns the box's. Size() may add a third number, the width
-- of what shows, for a frame that is wider than its spot (a loot roll).
local BOX_LISTS = { "lootRollBoxes", "remindersBoxes", "fishingBoxes", "statDisplayBoxes" }
local NUDGES = { LEFT = { -1, 0 }, RIGHT = { 1, 0 }, UP = { 0, 1 }, DOWN = { 0, -1 } }
local OUTLINE = 2 -- the red outline, drawn around the box; Blizzard's highlight reaches as far
local SNAP_RANGE = 8
local fighting = false
local alone -- the box shown by itself (ToggleBox), on a client without Edit Mode
local settingsWasOpen = false
local IsSecret = issecretvalue or function() return false end

local function PlaceBox(box)
    local frame = box.frame
    local sampled = box ~= alone and not box.Showing()
    if sampled and not box.sample then
        box.sample = CreateFrame("Frame", nil, frame)
        box.sample:SetPoint("CENTER")
    end
    if box.sample then box.sample:SetShown(sampled) end
    local width, height, content
    if sampled then
        width, height = box.Draw(box.sample)
        content = box.sample:GetWidth()
    else
        width, height, content = box.Size()
    end
    if box == alone then content = nil end -- no sample and no snapping there
    box.content = math.max(width, content or 0)
    local point, relativePoint, x, y = box.Spot()
    frame:SetSize(width, height)
    frame:ClearAllPoints()
    frame:SetPoint(point, UIParent, relativePoint, x, y)
    -- Only the drawn part and the mouse area grow to fit the label: the frame keeps the
    -- real one's size, so both meet the screen's edge at the same spot.
    local drawn = math.max(box.content, box.text:GetStringWidth() + 16)
    local spare = (drawn - width) / 2
    local outline = box == alone and 0 or OUTLINE * 2
    box.art:SetSize(drawn + outline, height + outline)
    frame:SetHitRectInsets(-spare, -spare, 0, 0)
end

-- Snapping, as Blizzard's Edit Mode does it for its own frames
-- (EditModeMagnetismManager and SnapToFrame in Blizzard_EditMode, the same on
-- every client in December 2026). Theirs only takes frames registered in its
-- tables, so its rules are kept here and its settings, grid and frame positions
-- only read, never written or called:
--   * on a drop, with Snap on, each axis goes to the nearest of the screen's edges,
--     its center and, while the grid shows, the grid's lines, within SNAP_RANGE;
--   * a frame beside or above it, or a corner of one, within range goes first;
--   * edges stop OUTLINE short of the line, where the outline touches it.
-- The other boxes count as frames too.

-- A frame's sides in UIParent's units, `width` wide around its middle if given;
-- nil while it has none, or they can't be read.
local function Sides(frame, scale, width)
    local left, right, bottom, top = frame:GetLeft(), frame:GetRight(), frame:GetBottom(), frame:GetTop()
    if IsSecret(left) or IsSecret(bottom) or not (left and right and bottom and top) then return nil end
    if width then left, right = (left + right - width) / 2, (left + right + width) / 2 end
    return left * scale, right * scale, bottom * scale, top * scale
end

local function SnapTargets(box)
    local targets = {}
    local function Add(scale, left, right, bottom, top)
        if left then
            targets[#targets + 1] = { left = left, right = right, bottom = bottom, top = top, outline = OUTLINE * scale }
        end
    end
    -- What Blizzard's own frames snap to: every Edit Mode frame showing its highlight.
    for frame in pairs(EditModeMagnetismManager and EditModeMagnetismManager.magneticFrames or {}) do
        local scale = frame.Selection and frame:GetScale()
        if scale then Add(scale, Sides(frame.Selection, scale)) end
    end
    for _, list in ipairs(BOX_LISTS) do
        for _, other in ipairs(ScarletUI[list] or {}) do
            if other ~= box and other.frame and other.frame:IsShown() then Add(1, Sides(other.frame, 1, other.content)) end
        end
    end
    return targets
end

-- The nearer of `best` and a snap `distance` away, unless that is out of range.
local function Nearer(best, range, distance, move, at, target)
    if distance > range or best and best.distance <= distance then return best end
    return { distance = distance, move = move, at = at, target = target }
end

-- One axis: the screen's edges and center and the grid's lines, counted from the center.
local function NearestLine(range, low, high, screenLow, screenHigh, spacing)
    local center = (screenLow + screenHigh) / 2
    local best = Nearer(nil, range, math.abs(screenLow - low), screenLow + OUTLINE - low, screenLow)
    best = Nearer(best, range, math.abs(screenHigh - high), screenHigh - OUTLINE - high, screenHigh)
    local lines = spacing and math.floor((screenHigh - screenLow) / spacing / 2) or 0
    for index = -lines, lines do
        local at = center + index * (spacing or 0)
        best = Nearer(best, range, math.abs(at - (low + high) / 2), at - (low + high) / 2, at)
        best = Nearer(best, range, math.abs(at - low), at + OUTLINE - low, at)
        best = Nearer(best, range, math.abs(at - high), at - OUTLINE - high, at)
    end
    return best
end

-- The nearest pair of corners of the box and `target`, never diagonal ones; both axes move.
local function NearestCorner(target, left, right, bottom, top)
    local best
    for i, x in ipairs({ left, right }) do for j, targetX in ipairs({ target.left, target.right }) do
        for k, y in ipairs({ bottom, top }) do for l, targetY in ipairs({ target.bottom, target.top }) do
            local distance = math.sqrt((x - targetX) ^ 2 + (y - targetY) ^ 2)
            if (i == j or k == l) and distance <= SNAP_RANGE * math.sqrt(2) and (not best or distance < best.distance) then
                local function Move(from, side, to, targetSide)
                    return to + (targetSide * 2 - 3) * target.outline - from - (side * 2 - 3) * OUTLINE -- side 1 is -1, 2 is 1
                end
                best = { distance = distance, x = Move(x, i, targetX, j), y = Move(y, k, targetY, l), atX = targetX, atY = targetY }
            end
        end end
    end end
    return best
end

-- How far a drop here would snap the box, x and y, and the lines it would snap to;
-- nil for an axis that stays.
local function FindSnap(box)
    local manager = EditModeManagerFrame
    if box == alone or not manager or not manager.snapEnabled then return end
    local left, right, bottom, top = Sides(box.frame, 1, box.content)
    if not left then return end
    local grid, spacing = manager.Grid, nil
    if grid and grid:IsVisible() and (tonumber(grid.gridSpacing) or 0) > 0 then spacing = grid.gridSpacing end
    -- Blizzard's range is in screen pixels, the corners' in UI units.
    local range = SNAP_RANGE / UIParent:GetEffectiveScale()
    local beside, above
    for _, target in ipairs(SnapTargets(box)) do
        local outline = target.outline + OUTLINE
        if top >= target.bottom and bottom <= target.top then
            if right < target.left then
                beside = Nearer(beside, range, target.left - right, target.left - outline - right, target.left, target)
            elseif left > target.right then
                beside = Nearer(beside, range, left - target.right, target.right + outline - left, target.right, target)
            end
        end
        if right >= target.left and left <= target.right then
            if top < target.bottom then
                above = Nearer(above, range, target.bottom - top, target.bottom - outline - top, target.bottom, target)
            elseif bottom > target.top then
                above = Nearer(above, range, bottom - target.top, target.top + outline - bottom, target.top, target)
            end
        end
    end
    local corner = beside and NearestCorner(beside.target, left, right, bottom, top)
    local other = above and NearestCorner(above.target, left, right, bottom, top)
    if other and not (corner and corner.distance < other.distance) then corner = other end
    if corner then return corner.x, corner.y, corner.atX, corner.atY end

    local x = NearestLine(range, left, right, UIParent:GetLeft(), UIParent:GetRight(), spacing)
    local y = NearestLine(range, bottom, top, UIParent:GetBottom(), UIParent:GetTop(), spacing)
    if beside and not (x and x.distance <= beside.distance) then x = beside end
    if above and not (y and y.distance <= above.distance) then y = above end
    -- Two lines snap together; next to a frame only the nearer axis does.
    if x and y and (x.target or y.target) then
        if x.distance < y.distance then y = nil else x = nil end
    end
    return x and x.move, y and y.move, x and x.at, y and y.at
end

-- Red lines across the screen where a drop would snap, as Blizzard's preview draws them.
local guides
local function ShowGuides(x, y)
    if not guides then
        if not (x or y) then return end
        guides = CreateFrame("Frame", nil, UIParent)
        guides:SetAllPoints(UIParent)
        guides:SetFrameStrata("HIGH")
        guides:SetFrameLevel(100) -- over the boxes
        guides.x, guides.y = guides:CreateTexture(nil, "OVERLAY"), guides:CreateTexture(nil, "OVERLAY")
        guides.x:SetColorTexture(1, 0, 0)
        guides.y:SetColorTexture(1, 0, 0)
    end
    local thickness = PixelUtil and PixelUtil.GetNearestPixelSize(1.5, UIParent:GetEffectiveScale(), 1.5) or 1.5
    guides.x:SetShown(x ~= nil)
    if x then
        x = x - UIParent:GetLeft()
        guides.x:ClearAllPoints()
        guides.x:SetPoint("TOP", UIParent, "TOPLEFT", x, 0)
        guides.x:SetPoint("BOTTOM", UIParent, "BOTTOMLEFT", x, 0)
        guides.x:SetWidth(thickness)
    end
    guides.y:SetShown(y ~= nil)
    if y then
        y = y - UIParent:GetBottom()
        guides.y:ClearAllPoints()
        guides.y:SetPoint("LEFT", UIParent, "BOTTOMLEFT", 0, y)
        guides.y:SetPoint("RIGHT", UIParent, "BOTTOMRIGHT", 0, y)
        guides.y:SetHeight(thickness)
    end
end

local function ShiftBox(box, x, y)
    local frame = box.frame
    local point, _, relativePoint, oldX, oldY = frame:GetPoint(1)
    frame:ClearAllPoints()
    frame:SetPoint(point, UIParent, relativePoint, oldX + x, oldY + y)
end

-- `released`: the player let go of it, so it may snap; one cut short stays where it is.
local function DropBox(box, released)
    if not box.dragging then return end
    box.dragging = false
    box.frame:SetScript("OnUpdate", nil)
    ShowGuides()
    box.frame:StopMovingOrSizing()
    local x, y
    if released then x, y = FindSnap(box) end
    if x or y then ShiftBox(box, x or 0, y or 0) end
    box.Save(box.frame, (x or y) ~= nil)
    PlaceBox(box)
end

local function NudgeBox(box, x, y)
    local frame = box.frame
    -- Up to the screen's edge, where the client's clamp would hide the rest.
    x = math.max(-frame:GetLeft(), math.min(x, UIParent:GetWidth() - frame:GetRight()))
    y = math.max(-frame:GetBottom(), math.min(y, UIParent:GetHeight() - frame:GetTop()))
    ShiftBox(box, x, y)
    box.Save(frame, true)
    PlaceBox(box)
end

local function CreateBox(box)
    local frame = CreateFrame("Frame", nil, UIParent)
    box.frame = frame
    frame:Hide()
    frame:SetFrameStrata("HIGH") -- over the frames, under Edit Mode's window
    frame:SetMovable(true)
    frame:SetClampedToScreen(true)
    local art = CreateFrame("Frame", nil, frame, "BackdropTemplate")
    box.art = art
    art:SetPoint("CENTER")
    art:SetFrameLevel(frame:GetFrameLevel() + 20) -- over the sample
    art:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = OUTLINE })
    art:SetBackdropColor(0.69, 0.13, 0.09, box == alone and 0.5 or 0.35)
    art:SetBackdropBorderColor(1, 0.35, 0.29)
    box.text = art:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    box.text:SetPoint("CENTER")
    box.text:SetText(box.label)
    -- A dark plate keeps the label readable over the sample or the frame itself.
    if box ~= alone then
        local plate = art:CreateTexture(nil, "ARTWORK")
        plate:SetColorTexture(0, 0, 0, 0.7)
        plate:SetPoint("TOPLEFT", box.text, "TOPLEFT", -4, 2)
        plate:SetPoint("BOTTOMRIGHT", box.text, "BOTTOMRIGHT", 4, -2)
    end

    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", function()
        box.dragging = true
        GameTooltip:Hide()
        frame:StartMoving()
        frame:SetScript("OnUpdate", function()
            local _, _, x, y = FindSnap(box)
            ShowGuides(x, y)
        end)
    end)
    frame:SetScript("OnDragStop", function() DropBox(box, true) end)
    frame:SetScript("OnMouseUp", function(_, button)
        if box == alone and button == "RightButton" then
            ScarletUI:ToggleBox(box)
        elseif button == "RightButton" or box == alone and IsControlKeyDown() then
            DropBox(box)
            box.Reset()
            PlaceBox(box)
        end
    end)
    -- The arrow keys only count while the cursor is over the box, and never in
    -- combat (SetPropagateKeyboardInput is protected there).
    frame:SetScript("OnEnter", function()
        if not InCombatLockdown() then frame:EnableKeyboard(true) end
        GameTooltip:SetOwner(frame, "ANCHOR_TOP")
        GameTooltip:SetText(box.label)
        GameTooltip:AddLine("Drag or use arrow keys (Shift: 10 px).", 1, 1, 1)
        GameTooltip:AddLine(box == alone and "Ctrl-click to reset; right-click to lock." or "Right-click to reset.", 1, 1, 1)
        GameTooltip:Show()
    end)
    frame:SetScript("OnLeave", function()
        frame:EnableKeyboard(false)
        GameTooltip:Hide()
    end)
    frame:SetScript("OnKeyDown", function(_, key)
        if InCombatLockdown() then frame:EnableKeyboard(false) return end
        local nudge = NUDGES[key]
        frame:SetPropagateKeyboardInput(not nudge)
        if not nudge or box.dragging then return end
        local step = IsShiftKeyDown() and 10 or 1
        NudgeBox(box, nudge[1] * step, nudge[2] * step)
    end)
    -- Put away mid-drag: it stays where it was let go.
    frame:SetScript("OnHide", function()
        DropBox(box)
        frame:EnableKeyboard(false)
        if GameTooltip:IsOwned(frame) then GameTooltip:Hide() end
    end)
end

-- `only`: the one of BOX_LISTS that changed, all of them without it.
function ScarletUI:UpdateEditModeBoxes(only)
    for _, list in ipairs(only and { only } or BOX_LISTS) do
        for _, box in ipairs(self[list] or {}) do
            if not fighting and (box == alone or self.editModeOpen and (not box.Shown or box.Shown())) then
                if not box.frame then CreateBox(box) end
                if not box.dragging then PlaceBox(box) end
                box.frame:Show()
            elseif box.frame then
                box.frame:Hide()
            end
        end
    end
end

-- The settings window steps aside for a box asked for there, and comes back after.
local function SettingsStepAside()
    settingsWasOpen = ScarletUISettings and ScarletUISettings:IsShown() or false
    if settingsWasOpen then ScarletUI:ToggleSettingsFrame(false) end
end

local function SettingsReturn()
    if settingsWasOpen and not InCombatLockdown() then ScarletUI:ToggleSettingsFrame(true) end
    settingsWasOpen = false
end

-- Opens Edit Mode, where every box shows. Without Edit Mode, shows this box by
-- itself until the next call, a right-click on it or combat.
function ScarletUI:ToggleBox(box)
    if self.editModeCallbacks then
        local wasOpen = self.editModeOpen
        self:OpenEditMode()
        if self.editModeOpen and not wasOpen then SettingsStepAside() end
        return
    end
    if alone then
        alone = nil
        self:UpdateEditModeBoxes()
        SettingsReturn()
    elseif self:InCombat() then
        self:Print("Frames can't be moved in combat.")
    else
        alone = box
        SettingsStepAside()
        self:UpdateEditModeBoxes()
    end
end

function ScarletUI:InitializeEditModeBoxes()
    if self.editModeBoxesReady then return end
    self.editModeBoxesReady = true
    fighting = InCombatLockdown()
    self:RegisterEventHandler("PLAYER_REGEN_DISABLED", function()
        fighting = true
        if alone then ScarletUI:ToggleBox(alone) else ScarletUI:UpdateEditModeBoxes() end
    end)
    self:RegisterEventHandler("PLAYER_REGEN_ENABLED", function()
        fighting = false
        ScarletUI:UpdateEditModeBoxes()
    end)
    -- Blizzard's public callbacks, not hooks: see SetupRaidFrames (RaidFrames.lua)
    -- for why they can't taint Edit Mode.
    if not self.editMode or not EventRegistry then return end
    self.editModeCallbacks = true
    EventRegistry:RegisterCallback("EditMode.Enter", function()
        ScarletUI.editModeOpen = true
        ScarletUI:UpdateEditModeBoxes()
    end, {})
    EventRegistry:RegisterCallback("EditMode.Exit", function()
        ScarletUI.editModeOpen = false
        ScarletUI:UpdateEditModeBoxes()
        SettingsReturn()
    end, {})
end

function ScarletUI:GetEditModeSettingsPage(order)
    return {
        name = "Edit Mode Profile",
        desc = "Scarlet UI's layout profile for Blizzard Edit Mode.",
        type = "group",
        hidden = function() return not self.editMode end,
        order = order,
        args = {
            install = {
                name = function()
                    return self:DoesEditModeProfileExist(self:GetEditModeVariant())
                        and "Update Profile"
                        or "Install Profile"
                end,
                desc = function()
                    if self:DoesEditModeProfileExist(self:GetEditModeVariant()) then
                        return "Reset the Scarlet UI profile to its defaults; your changes to it are lost."
                    end
                    return "Install and switch to the Scarlet UI profile for this display."
                end,
                type = "execute",
                disabled = function()
                    return self:InCombat() or not self.editModeReady
                end,
                func = function()
                    -- Updating replaces the player's changes, so it asks first.
                    if self:DoesEditModeProfileExist(self:GetEditModeVariant()) then
                        self:RestoreEditModeProfile()
                    else
                        self:InstallEditModeProfile(self:GetEditModeVariant())
                    end
                end,
                order = 2,
            },
            switch = {
                name = "Switch Profile",
                type = "execute",
                disabled = function()
                    local variant = self:GetEditModeVariant()
                    return self:InCombat()
                        or not self.editModeReady
                        or not self:DoesEditModeProfileExist(variant)
                        or self:GetActiveEditModeProfile() == self:GetEditModeProfileName(variant)
                end,
                func = function() self:SwitchEditModeProfile(self:GetEditModeVariant()) end,
                order = 3,
            },
            open = {
                name = "Open Edit Mode",
                type = "execute",
                disabled = function() return self:InCombat() end,
                func = function() self:OpenEditMode() end,
                order = 4,
            },
        },
    }
end

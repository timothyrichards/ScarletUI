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
-- Spot() (point, relativePoint, x, y on UIParent), Size(), Save(from) (saves
-- where the frame `from` stands and moves the real one there), Reset(), and
-- maybe Shown().
local BOX_LISTS = { "lootRollBoxes", "remindersBoxes", "fishingBoxes", "statDisplayBoxes" }
local NUDGES = { LEFT = { -1, 0 }, RIGHT = { 1, 0 }, UP = { 0, 1 }, DOWN = { 0, -1 } }
local fighting = false
local alone -- the box shown by itself (ToggleBox), on a client without Edit Mode
local settingsWasOpen = false

local function PlaceBox(box)
    local frame = box.frame
    local point, relativePoint, x, y = box.Spot()
    frame:SetSize(box.Size())
    frame:ClearAllPoints()
    frame:SetPoint(point, UIParent, relativePoint, x, y)
    -- Only the drawn part and the mouse area grow to fit the label: the frame keeps the
    -- real one's size, so both meet the screen's edge at the same spot.
    local spare = math.max(0, box.text:GetStringWidth() + 16 - frame:GetWidth()) / 2
    box.art:SetSize(frame:GetWidth() + spare * 2, frame:GetHeight())
    frame:SetHitRectInsets(-spare, -spare, 0, 0)
end

local function DropBox(box)
    if not box.dragging then return end
    box.dragging = false
    box.frame:StopMovingOrSizing()
    box.Save(box.frame)
    PlaceBox(box)
end

local function NudgeBox(box, x, y)
    local frame = box.frame
    local point, _, relativePoint, oldX, oldY = frame:GetPoint(1)
    -- Up to the screen's edge, where the client's clamp would hide the rest.
    x = math.max(-frame:GetLeft(), math.min(x, UIParent:GetWidth() - frame:GetRight()))
    y = math.max(-frame:GetBottom(), math.min(y, UIParent:GetHeight() - frame:GetTop()))
    frame:ClearAllPoints()
    frame:SetPoint(point, UIParent, relativePoint, oldX + x, oldY + y)
    box.Save(frame)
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
    art:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 2 })
    art:SetBackdropColor(0.69, 0.13, 0.09, 0.5)
    art:SetBackdropBorderColor(1, 0.35, 0.29)
    box.text = art:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    box.text:SetPoint("CENTER")
    box.text:SetText(box.label)

    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", function()
        box.dragging = true
        GameTooltip:Hide()
        frame:StartMoving()
    end)
    frame:SetScript("OnDragStop", function() DropBox(box) end)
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

function ScarletUI:UpdateEditModeBoxes()
    for _, list in ipairs(BOX_LISTS) do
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

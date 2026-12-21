-- The minimap button's right-click menu: Scarlet UI's windows, so nobody has to
-- type a command. Picking an entry opens it and closes the menu; so does Escape
-- or a click elsewhere. Our own plain frame, never Blizzard's shared menu (which
-- can taint its windows), with nothing secure on it, so it works in combat.
-- An entry whose feature is off, or missing on this client, is left out.

local WIDTH, ROW, STEP, EDGE, GAP = 212, 24, 25, 8, 8
local menu, owner
local rows = {}

local function Global() return ScarletUI.db.global end

local ENTRIES = {
    {
        text = "Characters",
        shown = function() return Global().bankCacheModule.enabled end,
        open = function() ScarletUI:ToggleBankViewer(true) end,
    },
    {
        text = "Settings",
        note = function() return "click" end,
        open = function() ScarletUI:ToggleSettingsFrame(true) end,
    },
    {
        text = "Move frames",
        shown = function() return ScarletUI.editMode end,
        blocked = true, -- Edit Mode is a protected panel: not in combat
        open = function() ScarletUI:OpenEditMode() end,
    },
    {
        -- A switch, not a window: it stays listed while off, to turn it back on.
        text = "XP per hour",
        note = function() return Global().xpPerHour and "on" or "off" end,
        shown = function() return ScarletUI.xpPerHourFrame and not ScarletUI.XPDisabled() end,
        open = function() ScarletUI:ToggleXPPerHour() end,
    },
    { text = "What's new", open = function() ScarletUI:ShowWhatsNew() end },
    { text = "What Scarlet UI does", open = function() ScarletUI:ShowWelcome() end },
}

local function Row(entry)
    local row = CreateFrame("Button", nil, menu)
    row:SetSize(WIDTH - 2 * EDGE, ROW)
    -- Not on HIGHLIGHT: that layer draws over the texts, and this bar is opaque.
    row.hover = row:CreateTexture(nil, "BACKGROUND")
    row.hover:Hide()
    row.hover:SetAllPoints()
    row.hover:SetColorTexture(1, 1, 1)
    row.hover:SetGradient("HORIZONTAL", CreateColor(0.54, 0.39, 0.13, 1), CreateColor(0.23, 0.16, 0.05, 1))
    row.label = row:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    row.label:SetPoint("LEFT", 8, 0)
    row.label:SetText(entry.text)
    row.note = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    row.note:SetPoint("RIGHT", -8, 0)
    row.note:SetTextColor(0.7, 0.7, 0.7) -- readable on the hover bar too
    row:SetScript("OnEnter", function() row.hover:Show() end)
    row:SetScript("OnLeave", function() row.hover:Hide() end)
    row:SetScript("OnClick", function()
        menu:Hide()
        entry.open()
    end)
    return row
end

local function Render(combat)
    local y = EDGE + 2
    for i, entry in ipairs(ENTRIES) do
        local row = rows[i]
        local shown = not entry.shown or entry.shown()
        row:SetShown(shown and true or false)
        if shown then
            local blocked = entry.blocked and combat
            row:SetEnabled(not blocked)
            if blocked then row.hover:Hide() end -- a disabled row may get no OnLeave
            local shade = blocked and 0.5 or 1
            row.label:SetTextColor(shade, shade, shade)
            row.note:SetText(blocked and "in combat" or entry.note and entry.note() or "")
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", EDGE, -y)
            y = y + STEP
        end
    end
    menu:SetHeight(y - STEP + ROW + EDGE)
end

local function Build()
    menu = CreateFrame("Frame", "ScarletUIMinimapMenu", UIParent, "BackdropTemplate")
    menu:Hide()
    menu:SetWidth(WIDTH)
    menu:SetFrameStrata("FULLSCREEN_DIALOG")
    menu:SetClampedToScreen(true)
    menu:EnableMouse(true)
    menu:SetBackdrop({
        bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        edgeSize = 12,
        insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    menu:SetBackdropColor(0.05, 0.04, 0.035, 0.96)
    menu:SetBackdropBorderColor(0.54, 0.38, 0.22)
    tinsert(UISpecialFrames, "ScarletUIMinimapMenu") -- Escape closes it
    for i, entry in ipairs(ENTRIES) do rows[i] = Row(entry) end

    local EVENTS = { "GLOBAL_MOUSE_DOWN", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED" }
    menu:SetScript("OnShow", function(self)
        for _, event in ipairs(EVENTS) do self:RegisterEvent(event) end
    end)
    menu:SetScript("OnHide", function(self)
        for _, event in ipairs(EVENTS) do self:UnregisterEvent(event) end
        for _, row in ipairs(rows) do row.hover:Hide() end
    end)
    menu:SetScript("OnEvent", function(self, event, button)
        if event ~= "GLOBAL_MOUSE_DOWN" then
            Render(event == "PLAYER_REGEN_DISABLED")
        -- A right-click on the button closes it when the click lands (ToggleMinimapMenu);
        -- hidden here, that click would open it again.
        elseif not self:IsMouseOver() and not (button == "RightButton" and owner:IsMouseOver()) then
            self:Hide()
        end
    end)
end

-- Beside the button: on its left, or on its right where the left has no room.
-- SetClampedToScreen keeps the top and bottom on screen.
local function Place()
    local left = owner:GetLeft()
    menu:ClearAllPoints()
    if left and left * owner:GetEffectiveScale() < (WIDTH + GAP) * menu:GetEffectiveScale() then
        menu:SetPoint("LEFT", owner, "RIGHT", GAP, 0)
    else
        menu:SetPoint("RIGHT", owner, "LEFT", -GAP, 0)
    end
end

function ScarletUI:IsMinimapMenuShown() return menu and menu:IsShown() or false end

function ScarletUI:HideMinimapMenu()
    if menu then menu:Hide() end
end

-- `button` is what was clicked: the minimap button, or a broker bar's own.
function ScarletUI:ToggleMinimapMenu(button)
    if self:IsMinimapMenuShown() then return menu:Hide() end
    if not menu then Build() end
    owner = button
    Render(self:InCombat())
    Place()
    PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
    menu:Show()
end

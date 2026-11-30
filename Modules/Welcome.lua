-- The welcome window (/sui welcome). A fresh install shows it once, after the
-- loading screen and out of combat, in place of the CVar and Edit Mode popups:
-- while db.global.welcome is "pending" (set in PrepareCVarSettings) those
-- popups and the chat tabs wait for its answer. It offers the few choices that
-- change the game's own settings, then points at the settings pages. Links
-- name an option group by path (OpenSettingsPage), so they survive pages being
-- regrouped, and a link whose page this client doesn't show is left out. Plain
-- frames only, nothing secure and nothing written into Blizzard's frames;
-- Apply waits for combat to end.

local ICON = "Interface\\Icons\\INV_Misc_Gear_01"
local WIDTH = 520
local frame, intro, setupHeader, linksHeader, footer, apply, skip, note
local rows, linkRows = {}, {}
local wanted = {} -- each choice's checkbox while the window is open
local autoShown, waitForCombat

local function Pending() return ScarletUI.db.global.welcome == "pending" end

local function Value(v)
    if type(v) == "function" then return v(ScarletUI) end
    return v
end

local function Shown(entry) return not entry.shown or entry.shown(ScarletUI) end

-- The choices. Each is pre-checked; `done` rows are shown ticked and greyed.
-- On the first run an unticked row is declined, so its popup never comes;
-- from /sui welcome later an unticked row is left alone.
local CHOICES = {
    {
        name = "Recommended game settings",
        desc = "Raid frames with class colors, power bars, dispellable debuffs and health in percent, plus mouseover casting and threat numbers where the game has them, the same on every character. Your own values are saved first: turning off CVar Overrides in /sui puts them back.",
        done = function(self) return self.db.global.CVarModule.enabled end,
        accept = function(self) self:FinishCVarSetup(true) end,
        decline = function(self) self:FinishCVarSetup(false) end,
    },
    {
        shown = function(self) return self.editMode end,
        name = function(self)
            local variant = self:GetEditModeVariant()
            return (self:DoesEditModeProfileExist(variant) and "Switch to" or "Install")
                .. " Scarlet UI's Edit Mode layout (" .. self:GetEditModeVariantLabel(variant) .. ")"
        end,
        desc = function(self)
            return 'An Edit Mode layout named "' .. self:GetEditModeProfileName()
                .. '", arranged for your screen size. Your own layouts are kept: pick one again in Edit Mode any time.'
        end,
        done = function(self)
            local variant = self:GetEditModeVariant()
            return self:DoesEditModeProfileExist(variant)
                and self:GetActiveEditModeProfile() == self:GetEditModeProfileName(variant)
        end,
        accept = function(self)
            -- Asking for the layout turns the display-change prompts back on.
            self.db.global.editMode.suppressPrompts = false
            self:SwitchEditModeProfile(self:GetEditModeVariant()) -- installs it when missing
        end,
        decline = function(self) self.db.global.editMode.suppressPrompts = true end,
    },
    {
        name = function(self) return self.lightWeightMode and "Loot and Trade chat tabs" or "Loot, Trade and LFG chat tabs" end,
        desc = function(self)
            return "Moves loot messages and the Trade and Services channels" .. (self.lightWeightMode and "" or ", and Looking For Group,")
                .. " out of General into tabs of their own, and sets the chat font to " .. self.db.global.chatModule.fontSize .. "."
        end,
        -- Chat is on by default, but nothing is applied until this is answered.
        done = function(self) return self.db.global.chatModule.enabled and not Pending() end,
        accept = function(self)
            self.db.global.chatModule.enabled = true
            self:SetupChat()
        end,
        decline = function(self) self.db.global.chatModule.enabled = false end,
    },
}

-- Pointers to the settings. `pages` are option group paths, tried in order;
-- the button opens the first one this client shows, labelled by SettingsLinkName.
local LINKS = {
    {
        name = "Moving things",
        pages = { "editModeSettings", "generalSettings.interface" },
        desc = function(self)
            local parts = {}
            if self.editMode then parts[#parts + 1] = "/sui move opens Edit Mode for Blizzard's frames." end
            if GroupLootContainer then parts[#parts + 1] = "/sui loot moves the loot roll frames." end
            parts[#parts + 1] = "Scarlet UI's own bars move by dragging their icon (Ctrl-click puts one back), and /windfury unlocks WINDFURY! to drag."
            return table.concat(parts, " ")
        end,
    },
    {
        name = "Threat colors",
        pages = { "nameplatesModuleSettings" },
        desc = "Enemy nameplates take a color for who holds aggro, and show your threat as a number.",
    },
    {
        name = "Bag tweaks",
        pages = { "bagModuleSettings" },
        desc = function(self)
            return (self.SetupBags and "One frame for all your bags and the bank, item levels" or "Item levels")
                .. " on gear, the least valuable item outlined to sell when the bags fill up (Alt-click keeps an item off it), and the sort direction shared across characters."
        end,
    },
    {
        name = "Gimmicks",
        pages = { "gimmicksSettings" },
        desc = function(self)
            return "Just-for-fun shows, like " .. (self.sealSlotsSupported and "a slot machine for Unsealed Wrath, or " or "")
                .. "WINDFURY! slamming onto the screen on a proc. Each is off until you turn it on."
        end,
    },
}

local function Text(parent, font, width)
    local text = parent:CreateFontString(nil, "ARTWORK", font)
    text:SetJustifyH("LEFT")
    text:SetWidth(width)
    return text
end

local Render

-- Apply (skip: Skip) on the first run settles every choice; later runs only
-- take the ticked ones. Choices are read before the welcome is marked done,
-- which changes what the chat row counts as done.
function ScarletUI:ApplyWelcome(skipAll)
    if self:InCombat() then return end
    local first, todo = Pending(), {}
    for _, choice in ipairs(CHOICES) do
        if Shown(choice) and not choice.done(self) then
            if not skipAll and wanted[choice] then
                todo[#todo + 1] = choice.accept
            elseif first then
                todo[#todo + 1] = choice.decline
            end
        end
    end
    self.db.global.welcome = "done" -- before the actions: the chat tabs wait on it
    for _, action in ipairs(todo) do action(self) end
    if frame then frame:Hide() end
    if first and skipAll then self:Print("Nothing was changed. /sui welcome brings this window back.") end
    LibStub("AceConfigRegistry-3.0"):NotifyChange("ScarletUI")
end

local function UpdateButtons()
    local combat, any = ScarletUI:InCombat(), false
    for i, choice in ipairs(CHOICES) do
        if rows[i]:IsShown() and not rows[i].done and wanted[choice] then any = true end
    end
    apply:SetEnabled(not combat and (any or Pending()))
    skip:SetText(Pending() and "Skip" or "Close")
    skip:SetEnabled(not (combat and Pending()))
    note:SetShown(combat)
end

local function ChoiceRow(i)
    local row = CreateFrame("Frame", nil, frame)
    row.check = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
    row.check:SetSize(26, 26)
    row.check:SetPoint("TOPLEFT", -4, 2)
    row.check:SetScript("OnClick", function(self)
        local checked = self:GetChecked() and true or false
        PlaySound(checked and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON or SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_OFF)
        wanted[CHOICES[i]] = checked
        UpdateButtons()
    end)
    row.label = Text(row, "GameFontHighlight", WIDTH - 72)
    row.label:SetPoint("TOPLEFT", 28, -4)
    row.sub = Text(row, "GameFontHighlightSmall", WIDTH - 72)
    row.sub:SetPoint("TOPLEFT", row.label, "BOTTOMLEFT", 0, -3)
    row.sub:SetTextColor(0.65, 0.65, 0.65)
    return row
end

local function LinkRow()
    local row = CreateFrame("Frame", nil, frame)
    row.label = Text(row, "GameFontHighlight", WIDTH - 200)
    row.label:SetPoint("TOPLEFT", 0, -4)
    row.sub = Text(row, "GameFontHighlightSmall", WIDTH - 200)
    row.sub:SetPoint("TOPLEFT", row.label, "BOTTOMLEFT", 0, -3)
    row.sub:SetTextColor(0.65, 0.65, 0.65)
    row.button = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
    row.button:SetSize(140, 22)
    row.button:SetPoint("TOPRIGHT", 0, 0)
    row.button:SetScript("OnClick", function()
        PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
        ScarletUI:OpenSettingsPage(row.path)
    end)
    return row
end

local function Place(region, y, height)
    region:ClearAllPoints()
    region:SetPoint("TOPLEFT", 20, -y)
    if height then region:SetSize(WIDTH - 40, height) end
end

function Render()
    local y = math.max(70, 34 + intro:GetStringHeight() + 16)
    Place(setupHeader, y)
    y = y + 22
    for i, choice in ipairs(CHOICES) do
        local row, shown = rows[i], Shown(choice)
        row:SetShown(shown)
        if shown then
            row.done = choice.done(ScarletUI) and true or false
            row.label:SetText(Value(choice.name))
            row.label:SetFontObject(row.done and "GameFontDisable" or "GameFontHighlight")
            row.sub:SetText(row.done and "Already set up. Change it any time in /sui." or Value(choice.desc))
            row.check:SetChecked(row.done or wanted[choice])
            row.check:SetEnabled(not row.done)
            local height = 4 + row.label:GetStringHeight() + 3 + row.sub:GetStringHeight() + 12
            Place(row, y, height)
            y = y + height
        end
    end
    y = y + 6
    Place(linksHeader, y)
    y = y + 22
    for i, link in ipairs(LINKS) do
        local row, path, name = linkRows[i], nil, nil
        for _, page in ipairs(link.pages) do
            name = ScarletUI:SettingsLinkName(page)
            if name then path = page break end
        end
        row:SetShown(path ~= nil)
        if path then
            row.path = path
            row.label:SetText(link.name)
            row.sub:SetText(Value(link.desc))
            row.button:SetText(name)
            local height = math.max(26, 4 + row.label:GetStringHeight() + 3 + row.sub:GetStringHeight()) + 12
            Place(row, y, height)
            y = y + height
        end
    end
    Place(footer, y + 2)
    y = y + footer:GetStringHeight() + 16 + 22 + 14
    frame:SetHeight(y)
    UpdateButtons()
end

local function Build()
    frame = CreateFrame("Frame", "ScarletUIWelcome", UIParent, "PortraitFrameTemplate")
    frame:SetWidth(WIDTH)
    frame:SetPoint("CENTER")
    frame:SetFrameStrata("HIGH")
    frame:SetToplevel(true)
    frame:SetClampedToScreen(true)
    frame:EnableMouse(true)
    frame:SetMovable(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
    frame:Hide()
    -- Escape or the X closes it for now; on a first run it comes back next login.
    tinsert(UISpecialFrames, "ScarletUIWelcome")
    -- The template's X calls HideUIPanel, which refuses addon code in combat.
    if frame.CloseButton then frame.CloseButton:SetScript("OnClick", function() frame:Hide() end) end
    if frame.SetTitle then frame:SetTitle("Welcome to Scarlet UI") else frame.TitleText:SetText("Welcome to Scarlet UI") end
    if frame.SetPortraitToAsset then frame:SetPortraitToAsset(ICON) else SetPortraitToTexture(frame.portrait, ICON) end

    intro = Text(frame, "GameFontHighlight", WIDTH - 92)
    intro:SetPoint("TOPLEFT", 72, -34)
    intro:SetText("Scarlet UI adds small touches to Blizzard's interface: item levels and enchants, tidier bags and chat, threat colors, reminders, and a few gimmicks for fun. Pick what to set up; all of it can be changed later in /sui.")
    setupHeader = Text(frame, "GameFontNormal", WIDTH - 40)
    setupHeader:SetText("Set up")
    linksHeader = Text(frame, "GameFontNormal", WIDTH - 40)
    linksHeader:SetText("Find your way")
    footer = Text(frame, "GameFontHighlightSmall", WIDTH - 40)
    footer:SetText("/sui opens the settings, /sui help lists every command, and /sui welcome brings this window back.")
    for i in ipairs(CHOICES) do rows[i] = ChoiceRow(i) end
    for i in ipairs(LINKS) do linkRows[i] = LinkRow() end

    apply = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    apply:SetSize(110, 22)
    apply:SetPoint("BOTTOMRIGHT", -16, 14)
    apply:SetText("Apply")
    apply:SetScript("OnClick", function() ScarletUI:ApplyWelcome(false) end)
    skip = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    skip:SetSize(110, 22)
    skip:SetPoint("RIGHT", apply, "LEFT", -6, 0)
    skip:SetScript("OnClick", function()
        if Pending() then ScarletUI:ApplyWelcome(true) else frame:Hide() end
    end)
    note = frame:CreateFontString(nil, "ARTWORK", "GameFontRedSmall")
    note:SetPoint("BOTTOMLEFT", 20, 19)
    note:SetText("Apply waits for combat to end.")

    frame:SetScript("OnShow", function()
        PlaySound(SOUNDKIT.IG_CHARACTER_INFO_OPEN)
        Render()
    end)
    frame:SetScript("OnHide", function() PlaySound(SOUNDKIT.IG_CHARACTER_INFO_CLOSE) end)
    frame:RegisterEvent("PLAYER_REGEN_DISABLED")
    frame:RegisterEvent("PLAYER_REGEN_ENABLED")
    frame:SetScript("OnEvent", function() if frame:IsShown() then UpdateButtons() end end)
end

function ScarletUI:ShowWelcome()
    if not frame then Build() end
    for _, choice in ipairs(CHOICES) do wanted[choice] = true end
    if frame:IsShown() then Render() else frame:Show() end
    frame:Raise()
end

local function AutoShow()
    if autoShown or not Pending() then return end
    if ScarletUI:InCombat() then
        waitForCombat = true
        return
    end
    autoShown = true
    ScarletUI:ShowWelcome()
end

-- Only a fresh install opens it by itself, once a session, a moment after the
-- loading screen (PLAYER_ENTERING_WORLD), or when the combat it met ends.
function ScarletUI:SetupWelcome()
    if self.welcomeEventsRegistered or not Pending() then return end
    self.welcomeEventsRegistered = true
    self:RegisterEventHandler("PLAYER_ENTERING_WORLD", function() C_Timer.After(2, AutoShow) end)
    self:RegisterEventHandler("PLAYER_REGEN_ENABLED", function()
        if waitForCombat then
            waitForCombat = nil
            AutoShow()
        end
    end)
end

-- The welcome window (/sui welcome): what Scarlet UI does, one tick box per
-- feature. A fresh install shows it once, after the loading screen and out of
-- combat, in place of the CVar and Edit Mode popups: while db.global.welcome
-- is "pending" (set in PrepareCVarSettings) those popups and the chat tabs wait
-- for its answer. A box reads and saves its feature's own settings through
-- Options(), by option path, so it always agrees with the settings pages, and
-- a feature this client or character has no setting for is left out. Nothing
-- is saved until Apply, which only touches boxes the player changed. Plain
-- frames only, nothing secure and nothing written into Blizzard's frames;
-- Apply waits for combat to end.

local ICON = "Interface\\Icons\\INV_Misc_Gear_01"
local WIDTH = 520
local COLUMNS = { 20, 274 } -- each column's left edge
local ROW_WIDTH = 226
local ROW = 24
local frame, intro, hint, apply, skip, note
local headers, rows = {}, {}
local clicked = {} -- feature = its box, once the player has clicked it away from the real state
local autoShown, waitForCombat

local function Pending() return ScarletUI.db.global.welcome == "pending" end

local function Value(v)
    if type(v) == "function" then return v(ScarletUI) end
    return v
end

local LEVELING = "generalSettings.interface.leveling."
local COMBAT = "generalSettings.interface.combat."
local GEAR = "generalSettings.itemLevel."
local THREAT = "nameplatesModuleSettings.threatColors.threatColored"
local REMINDERS = "remindersSettings"

-- A chat tab the player switched off in the settings isn't part of the feature.
local function ChatTabs(self)
    local tabs = self.db.global.chatModule.tabs
    return tabs.loot or tabs.trade or tabs.lfg and not self.lightWeightMode
end

-- The groups, left then right. A feature is ticked while any of the settings
-- in `paths` is on; `needs` is a switch they do nothing without. `blocked`
-- says why it can't be switched here. The last group's first three change the
-- game itself, so they have actions (`on`, `accept`, `decline`) in place of
-- settings: on the first run they start ticked, as offers, and one left
-- unticked is declined, so its popup never comes. After that they read their
-- real state like the rest.
local GROUPS = {
    { name = "While leveling", features = {
        {
            name = "XP per hour",
            desc = "XP per hour and time to level, above your experience bar.",
            paths = { LEVELING .. "xpPerHour" },
        },
        {
            name = "Quest XP on your bar",
            desc = "Shades the part of your experience bar your completed quests would fill.",
            paths = { LEVELING .. "questXPBar" },
        },
        {
            name = "Zone levels on the map",
            desc = "Shows a zone's level range when you hover over it on the world map.",
            paths = { LEVELING .. "zoneLevels" },
        },
        {
            name = "Ore and herbs on the minimap",
            desc = "Turns on Find Minerals and Find Herbs at login; swaps every few seconds if only one can be on.",
            paths = { "generalSettings.tracking.findMinerals", "generalSettings.tracking.findHerbs" },
        },
        {
            name = function(self)
                local key = self.db.global.fishingModule.key or ""
                if key == "" then return "One key fishes, with a pole on" end
                return (GetBindingText and GetBindingText(key) or key) .. " fishes, with a pole on"
            end,
            desc = "With a fishing pole equipped, one key casts, hooks, and applies lures.",
            paths = { "fishingSettings.enabled" },
        },
    } },
    { name = "In dungeons and raids", features = {
        {
            name = "Threat colors on nameplates",
            -- Its box leaves the rest of the Nameplates page on, so say where that goes off.
            desc = function(self)
                return "Colors enemies by aggro. Click the name to turn off "
                    .. (self.retail and "the threat numbers." or "threat numbers, class colors or aura icons.")
            end,
            paths = { THREAT },
            needs = "nameplatesModuleSettings.enabled",
        },
        {
            name = "Buff reminders",
            desc = "Shows an icon for each food, weapon, flask, elixir or class buff you're missing.",
            reminders = true, -- the Reminders page's own switch, see Reminders
        },
        {
            -- The bars are the game's own: off, they show all the time.
            name = "Swing timers hide when idle",
            desc = "Hides the game's swing timers between swings. Unticked, they always show.",
            paths = { COMBAT .. "swingOnlyWhileSwinging" },
        },
        {
            name = "Shot range and clipping",
            desc = "Marks when moving cancels a shot on the ranged swing timer, and a hunter's target range.",
            paths = { COMBAT .. "autoShotClip", COMBAT .. "hunterDeadZone" },
        },
        {
            name = "Group list sorted by role",
            desc = "Looking for Group lists groups that need your role, or players you're missing, first.",
            paths = { "betterLFGSettings.enabled" },
            blocked = function(self)
                return self.betterLFGStandalone and "The Better LFG addon is running; disable it to use this."
            end,
        },
        {
            name = "Scarlet UI raid frames",
            desc = "Party and raid frames that follow Edit Mode. Experimental; needs a reload.",
            paths = { "raidFramesSettings.enabled" },
        },
    } },
    { name = "Gear and gold", features = {
        {
            name = "Item levels and enchants",
            desc = "Shows item levels on your gear and bags, and enchants beside your gear.",
            paths = { GEAR .. "itemLevelCharacter", GEAR .. "itemLevelInspect", GEAR .. "itemLevelBag", GEAR .. "enchantText" },
        },
        {
            name = "Cheapest item outlined",
            desc = "Outlines the item worth least to a vendor when your bags are nearly full.",
            paths = { "bagModuleSettings.highlightSettings.highlightCheapestItem" },
        },
        {
            name = "Every character's bags",
            desc = "Look through any character's bags, bank, and gold (/sui chars).",
            paths = { "bankCacheSettings.enabled" },
        },
        {
            name = "Craft Profit",
            desc = "Adds a tab to the profession window listing profitable recipes.",
            paths = { "auctionSettings.craftProfit" },
            blocked = function(self) return not self:HasPriceSource() and "Needs the Auctionator addon." end,
        },
        {
            name = "Seal Slots",
            desc = "A slot machine for Retribution's Unsealed Wrath.",
            paths = { "gimmicksSettings.enabled" },
        },
    } },
    { name = "Changes the game itself", features = {
        {
            name = "Recommended game settings",
            desc = "Class-colored raid frames, mouseover casts, threat numbers; your changes reach every character.",
            paths = { "CVarModuleSettings.enabled" },
            on = function(self) return self.db.global.CVarModule.enabled end,
            accept = function(self) self:FinishCVarSetup(true) end,
            decline = function(self) self:FinishCVarSetup(false) end,
        },
        {
            name = "Scarlet UI's screen layout",
            desc = function(self)
                return 'An Edit Mode layout named "' .. self:GetEditModeProfileName() .. '" for your screen. Your layouts stay.'
            end,
            paths = { "editModeSettings" },
            on = function(self)
                local variant = self:GetEditModeVariant()
                return self:DoesEditModeProfileExist(variant)
                    and self:GetActiveEditModeProfile() == self:GetEditModeProfileName(variant)
            end,
            -- Off would need another layout to switch to: that is Edit Mode's to pick.
            blocked = function(self, on) return on and "This is your layout now. Pick another in Edit Mode." end,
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
                return (self.lightWeightMode and "Loot and Trade" or "Loot, Trade and LFG")
                    .. " move out of General; font size " .. self.db.global.chatModule.fontSize
                    .. ", names colored by class."
            end,
            paths = { "chatModuleSettings.enabled" },
            -- Chat is on by default, but nothing is applied until this is answered.
            on = function(self) return self.db.global.chatModule.enabled and not Pending() and ChatTabs(self) end,
            accept = function(self)
                local module = self.db.global.chatModule
                if not ChatTabs(self) then module.tabs.loot, module.tabs.trade = true, true end
                module.enabled = true
                self:SetupChat()
            end,
            decline = function(self, first)
                self.db.global.chatModule.enabled = false
                if not first then self:ShowReloadDialog() end -- as on the Chat page; on a first run nothing was applied
            end,
        },
        {
            name = "Same action bars everywhere",
            desc = "Shows the same extra action bars on every character.",
            paths = { "actionBarTogglesSettings.share" },
        },
    } },
}

-- The option at `path`, or nil where it or a group holding it is missing or hidden.
local function Option(options, path)
    local node = options
    for key in path:gmatch("[^.]+") do
        node = node.args and node.args[key]
        if not node or Value(node.hidden) then return nil end
    end
    return node
end

-- The Reminders page's icon switches by option key, or how the per-class ones'
-- keys start. Named, not told apart by type: the page has other switches too.
local ICONS = { xpFood = true, weapon = true, flask = true, elixir = true, chili = true, drinks = true, otherConsumables = true, camp = true }
local function IsIcon(key)
    return ICONS[key] or key:match("^classBuff_") or key:match("^warlockStone")
end

-- The Reminders page with only its icons, so switching them off leaves its
-- macros and Hide in Towns and Inns alone. Conjured stacks are numbers that
-- only count while the page is on.
local function Icons(page)
    local icons, settings = {}, {}
    for key, option in pairs(page.args) do
        local icon = IsIcon(key) or key:match("^conjure") and ScarletUI:IsSettingsPageEnabled(REMINDERS)
        if icon and not Value(option.hidden) then
            icons[key] = option
            settings[#settings + 1] = option
        end
    end
    return { type = "group", name = page.name, args = icons }, settings
end

local function AnyOn(settings)
    for _, option in ipairs(settings) do
        local value = option.get()
        if value and value ~= 0 then return true end
    end
    return false
end

-- A feature as this client and character have it: { on, settings, paths,
-- blocked }, or nil without any of its settings.
local function Read(feature, options)
    local state = { settings = {}, paths = {} }
    if feature.reminders then
        local page = Option(options, REMINDERS)
        if not page then return nil end
        state.icons, state.settings = Icons(page)
        state.page = page
        state.paths[1] = REMINDERS
    else
        for _, path in ipairs(feature.paths) do
            local option = Option(options, path)
            if option then
                state.settings[#state.settings + 1] = option
                state.paths[#state.paths + 1] = path
            end
        end
    end
    if #state.settings == 0 then return nil end
    if feature.on then
        state.on = feature.on(ScarletUI) and true or false
    else
        state.needs = feature.needs and Option(options, feature.needs)
        state.on = AnyOn(state.settings) and not (state.needs and not state.needs.get())
    end
    state.blocked = feature.blocked and feature.blocked(ScarletUI, state.on) or nil
    return state
end

-- What the feature's box shows: what the player clicked, a first run's offer, or the real state.
local function Ticked(feature, state)
    if state.blocked then return state.on end
    if clicked[feature] ~= nil then return clicked[feature] end
    return state.on or feature.accept ~= nil and Pending()
end

-- Saves a changed box through the settings' own setters, so each feature
-- applies it as if switched on its page.
local function Switch(state, on)
    -- The Reminders page's switch remembers what was on. Back on takes the whole
    -- page: switched off there, it remembers the page's other switches too.
    if state.page and on ~= ScarletUI:IsSettingsPageEnabled(REMINDERS) then
        ScarletUI:SetSettingsPageEnabled({ id = REMINDERS, groups = { on and state.page or state.icons } }, on)
    end
    if on then
        if state.needs and not state.needs.get() then state.needs.set(nil, true) end
        if AnyOn(state.settings) then return end -- that brought back the player's own pick
    end
    for _, option in ipairs(state.settings) do
        if option.type == "toggle" and (option.get() or false) ~= on then option.set(nil, on) end
    end
end

-- Apply (skip: Skip). On the first run it also settles the three offers, which
-- Skip declines. Everything is read before the welcome is marked done, which
-- changes what the chat box counts as on.
function ScarletUI:ApplyWelcome(skipAll)
    if self:InCombat() then return end
    local first, todo, options = Pending(), {}, self:Options()
    for _, group in ipairs(GROUPS) do
        for _, feature in ipairs(group.features) do
            local state = Read(feature, options)
            if state then
                local on = not skipAll and Ticked(feature, state)
                if feature.accept then
                    if on and not state.on then
                        todo[#todo + 1] = feature.accept
                    elseif not on and (first and not state.on or not skipAll and state.on) then
                        todo[#todo + 1] = function() feature.decline(self, first) end
                    end
                elseif not skipAll and on ~= state.on then
                    todo[#todo + 1] = function() Switch(state, on) end
                end
            end
        end
    end
    clicked = {}
    self.db.global.welcome = "done" -- before the actions: the chat tabs wait on it
    if frame then frame:Hide() end
    for _, action in ipairs(todo) do action(self) end
    if first and skipAll then self:Print("Nothing was changed. /sui welcome brings this window back.") end
    LibStub("AceConfigRegistry-3.0"):NotifyChange("ScarletUI")
end

local function UpdateButtons()
    local combat = ScarletUI:InCombat()
    apply:SetEnabled(not combat)
    skip:SetEnabled(not (combat and Pending()))
    note:SetShown(combat)
end

local function ShowRow(row)
    local ticked = Ticked(row.feature, row.state)
    row.check:SetChecked(ticked)
    row.check:SetEnabled(not row.state.blocked)
    row.label:SetFontObject(ticked and "GameFontHighlight" or "GameFontDisable")
end

-- A feature: its box, and its name as a button that opens its settings.
local function FeatureRow(feature)
    local row = CreateFrame("Button", nil, frame)
    row.feature = feature
    row:SetSize(ROW_WIDTH, ROW)
    row.check = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
    row.check:SetSize(26, 26)
    row.check:SetPoint("LEFT", -4, 0)
    row.check:SetScript("OnClick", function(self)
        local checked = self:GetChecked() and true or false
        PlaySound(checked and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON or SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_OFF)
        clicked[feature] = nil
        if Ticked(feature, row.state) ~= checked then clicked[feature] = checked end
        ShowRow(row)
    end)
    row.label = row:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    row.label:SetJustifyH("LEFT")
    row.label:SetPoint("LEFT", 28, 0)
    row.label:SetWidth(ROW_WIDTH - 28)
    row.label:SetWordWrap(false)
    local highlight = row:CreateTexture(nil, "HIGHLIGHT")
    highlight:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
    highlight:SetBlendMode("ADD")
    highlight:SetAlpha(0.4)
    highlight:SetPoint("TOPLEFT", 24, -2)
    highlight:SetPoint("BOTTOMRIGHT", 0, 2)
    row:SetScript("OnClick", function()
        PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
        -- The settings it switches light up; Reminders is a whole page.
        ScarletUI:OpenSettingsPage(row.state.paths[1], not feature.reminders and row.state.paths or nil)
    end)
    local function Describe(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(Value(feature.desc), 1, 1, 1)
        if row.state.blocked then GameTooltip:AddLine(row.state.blocked, 0.6, 0.6, 0.6) end -- why its box is greyed
        GameTooltip:Show()
    end
    for _, part in ipairs({ row, row.check }) do
        part:SetScript("OnEnter", Describe)
        part:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end
    if row.check.SetMotionScriptsWhileDisabled then row.check:SetMotionScriptsWhileDisabled(true) end
    return row
end

-- Two columns of groups; a group with no feature here is left out, and the
-- next takes its place.
local function Render()
    local options, y, bottom, column = ScarletUI:Options(), 70, 70, 0
    for i, group in ipairs(GROUPS) do
        local shown = 0
        local x = COLUMNS[column + 1]
        for j, feature in ipairs(group.features) do
            local row = rows[i][j]
            row.state = Read(feature, options)
            row:SetShown(row.state ~= nil)
            if row.state then
                row.label:SetText(Value(feature.name))
                ShowRow(row)
                row:ClearAllPoints()
                row:SetPoint("TOPLEFT", x, -(y + 20 + shown * ROW))
                shown = shown + 1
            end
        end
        headers[i]:SetShown(shown > 0)
        if shown > 0 then
            headers[i]:ClearAllPoints()
            headers[i]:SetPoint("TOPLEFT", x, -y)
            bottom = math.max(bottom, y + 20 + shown * ROW + 16)
            column = 1 - column
            if column == 0 then y = bottom end
        end
    end
    hint:ClearAllPoints()
    hint:SetPoint("TOPLEFT", 20, -bottom)
    frame:SetHeight(bottom + 12 + 18 + 22 + 14)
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

    intro = frame:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    intro:SetPoint("TOPLEFT", 72, -34)
    intro:SetText("This is what Scarlet UI does. Untick what you don't want.")
    for i, group in ipairs(GROUPS) do
        headers[i] = frame:CreateFontString(nil, "ARTWORK", "GameFontNormal")
        headers[i]:SetText(group.name)
        rows[i] = {}
        for j, feature in ipairs(group.features) do rows[i][j] = FeatureRow(feature) end
    end
    hint = frame:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    hint:SetTextColor(0.65, 0.65, 0.65)
    hint:SetText("Hover over a feature to see what it does. Click its name to open its settings.")

    apply = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    apply:SetSize(110, 22)
    apply:SetPoint("BOTTOMRIGHT", -16, 14)
    apply:SetText("Apply")
    apply:SetScript("OnClick", function() ScarletUI:ApplyWelcome(false) end)
    skip = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    skip:SetSize(110, 22)
    skip:SetPoint("RIGHT", apply, "LEFT", -6, 0)
    skip:SetText("Skip")
    skip:SetScript("OnClick", function()
        if Pending() then ScarletUI:ApplyWelcome(true) else frame:Hide() end
    end)
    note = frame:CreateFontString(nil, "ARTWORK", "GameFontRedSmall")
    note:SetPoint("BOTTOMLEFT", 20, 19)
    note:SetText("Apply waits for combat to end.")

    frame:SetScript("OnShow", function() PlaySound(SOUNDKIT.IG_CHARACTER_INFO_OPEN) end)
    frame:SetScript("OnHide", function() PlaySound(SOUNDKIT.IG_CHARACTER_INFO_CLOSE) end)
    frame:RegisterEvent("PLAYER_REGEN_DISABLED")
    frame:RegisterEvent("PLAYER_REGEN_ENABLED")
    frame:SetScript("OnEvent", function() if frame:IsShown() then UpdateButtons() end end)
    -- A setting changed on its page while this is open shows here too.
    hooksecurefunc(ScarletUI, "RefreshSettings", function() if frame:IsShown() then Render() end end)
end

function ScarletUI:ShowWelcome()
    if not frame then Build() end
    clicked = {}
    Render()
    frame:Show()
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

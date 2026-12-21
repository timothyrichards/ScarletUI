-- Run from the addon root: lua tests/welcome.lua
-- The first-run welcome window: fresh installs get it in place of the CVar and
-- Edit Mode popups and the silent chat tabs; existing installs don't. Here its
-- three set-up actions (tests/welcome-features.lua has the feature boxes);
-- also settings links (pages found by option path) and /sui help listing every
-- command.
local function noop() end

-- Frames: enough of the API for the welcome and settings windows, recording
-- text, checks, enabled state, and scripts.
local frames, Frame = {}, {}
local function NewFrame(_, name, parent, template)
    local f = setmetatable({ scripts = {}, shown = true, parent = parent, template = template, enabled = true }, Frame)
    frames[#frames + 1] = f
    if name then _G[name] = f end
    return f
end
local FIELDS = { CloseButton = true, TitleText = true }
local METHODS = {
    SetScript = function(self, script, handler) self.scripts[script] = handler end,
    Show = function(self)
        local was = self.shown
        self.shown = true
        if not was and self.scripts.OnShow then self.scripts.OnShow(self) end
    end,
    Hide = function(self) self.shown = false end,
    SetShown = function(self, shown) if shown then self:Show() else self:Hide() end end,
    IsShown = function(self) return self.shown end,
    SetText = function(self, text) self.text = text end,
    GetText = function(self) return self.text or "" end,
    SetChecked = function(self, checked) self.checked = checked and true or false end,
    GetChecked = function(self) return self.checked end,
    SetEnabled = function(self, enabled) self.enabled = enabled and true or false end,
    GetStringHeight = function() return 10 end,
    GetStringWidth = function() return 10 end,
    GetVerticalScroll = function() return 0 end,
    GetVerticalScrollRange = function() return 0 end,
    GetFrameLevel = function() return 1 end,
    GetWidth = function() return 10 end,
    GetHeight = function() return 10 end,
    CreateFontString = function(self) return NewFrame("FontString", nil, self) end,
    CreateTexture = function(self) return NewFrame("Texture", nil, self) end,
}
Frame.__index = function(_, key)
    if FIELDS[key] or key:match("^%l") then return nil end
    return METHODS[key] or noop
end
CreateFrame, UIParent, UISpecialFrames, SOUNDKIT = NewFrame, NewFrame(), {}, {}
PlaySound, hooksecurefunc, tinsert, strtrim = noop, noop, table.insert, function(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
local combat = false
InCombatLockdown = function() return combat end
local timers = {}
C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end, NewTimer = function(_, fn) timers[#timers + 1] = fn end }
local function NextFrame()
    local due = timers
    timers = {}
    for _, fn in ipairs(due) do fn() end
end
LibStub = function()
    return { NewAddon = function() return {} end, NotifyChange = noop, RegisterCallback = noop }
end
C_AddOns = { IsAddOnLoaded = function() return false end }
StaticPopupDialogs = {}
local popups = {}
StaticPopup_Show = function(name) popups[#popups + 1] = name end
StaticPopup_Visible, StaticPopup_Hide = noop, noop
-- Chat: no windows yet, so every tab the module wants is opened.
CHAT_FRAMES, NUM_CHAT_WINDOWS = {}, 0
local opened = {}
FCF_OpenNewWindow = function(name) opened[#opened + 1] = name end
FCFDock_SelectWindow, GetChatWindowInfo = noop, noop
-- CVars: every recommended one exists and is off.
local cvars, writes = {}, 0
GetCVar = function(name) return cvars[name] or "0" end
GetCVarDefault = function() return "0" end
SetCVar = function(name, value) cvars[name], writes = tostring(value), writes + 1 end

GetBuildInfo = function() return nil, nil, nil, 120100 end
local printed, editMode = {}, true
local layoutExists, activeLayout, switched = false, nil, 0
local nameplates = true
-- A group shows only with a setting in it; each gets one unless given others.
local function Group(name, args, hidden)
    return { type = "group", name = name, hidden = hidden,
        args = args or { setting = { type = "toggle", name = name .. " setting", get = function() end } } }
end
-- A new session: every file loaded afresh, as after a login or /reload.
local function Session()
    ScarletUIWelcome, ScarletUISettings = nil, nil
    SUI_CombatPropertyText = NewFrame() -- the debug frame's line
    dofile("ScarletUI.lua")
    for _, name in ipairs({ "Database", "Helpers", "CVars", "Chat", "EditMode", "SettingsFrame", "Welcome" }) do
        dofile("Modules/" .. name .. ".lua")
    end
    ScarletUI.Print = function(_, msg) printed[#printed + 1] = msg end
    ScarletUI.editModeLayoutSchemaVersion = 22 -- EditModeLayouts.lua's
    ScarletUI.InitializeEditMode = function(self) self.editMode, self.editModeReady = editMode, editMode end
    ScarletUI.DoesEditModeProfileExist = function() return layoutExists end
    ScarletUI.GetActiveEditModeProfile = function() return activeLayout end
    ScarletUI.GetEditModeVariant = function() return "STANDARD" end
    ScarletUI.SwitchEditModeProfile = function(self)
        switched, layoutExists, activeLayout = switched + 1, true, self:GetEditModeProfileName()
    end
    ScarletUI.Setup = function(self)
        self:SetupChat()
        self:SetupCVars()
        self:SetupWelcome()
    end
    ScarletUI.Options = Options
end
-- Settings pages as Options() has them; Threat Colors only where Nameplates.lua loads.
function Options()
    return { args = {
        generalSettings = Group("General", {
            interface = Group("Interface", { leveling = Group("Leveling"), combat = Group("Mana Bar and Swing Timer") }),
            shortcuts = Group("Shortcuts"), reset = Group("Reset"), moveFrames = Group("Move Frames"),
        }),
        editModeSettings = Group("Edit Mode Profile", nil, function() return not ScarletUI.editMode end),
        bagModuleSettings = Group("Bags"),
        gimmicksSettings = Group("Gimmicks", { sealSlots = Group("Seal Slots") }, function() return not ScarletUI.sealSlotsSupported end),
        CVarModuleSettings = Group("CVars", { enabled = { type = "toggle", name = "Enable CVar Overrides", get = function() end } }),
        chatModuleSettings = Group("Chat", { enabled = { type = "toggle", name = "Manage Chat", get = function() end } }),
        nameplatesModuleSettings = nameplates and Group("Nameplates") or nil,
        -- A page NAV doesn't list is appended, and still found.
        extraSettings = Group("Extra"),
    } }
end

-- A login with saved settings `saved` (nil: a fresh install), as AceDB would
-- fill them: saved values over the defaults.
local function Fill(target, defaults)
    for key, value in pairs(defaults) do
        if type(value) == "table" then
            target[key] = type(target[key]) == "table" and target[key] or {}
            Fill(target[key], value)
        elseif target[key] == nil then
            target[key] = value
        end
    end
    return target
end
local function Login(saved)
    Session()
    ScarletUIDB, ScarletUI.db = saved, nil
    ScarletUI:PrepareCVarSettings()
    ScarletUI.db = {
        sv = ScarletUIDB,
        global = Fill(ScarletUIDB.global, ScarletUI.defaults.global),
        char = Fill({}, ScarletUI.defaults.char),
        RegisterCallback = noop,
    }
    popups, opened, printed, timers = {}, {}, {}, {}
end
local function Fire(event)
    for _, handler in ipairs(ScarletUI.eventHandlers[event] or {}) do handler(event) end
end
-- The way a login reaches the popups and tabs: setup, then Edit Mode's check.
local function Start()
    ScarletUI:OnEnable()
    ScarletUI:EvaluateEditModeProfilePrompt()
    NextFrame()
end
local function Welcome() return ScarletUIWelcome end
local function WelcomeShown() return Welcome() ~= nil and Welcome().shown end
local function Find(template, text)
    for _, f in ipairs(frames) do
        if f.template == template and f.parent and (f.parent == Welcome() or f.parent.parent == Welcome())
            and (not text or f.text == text) then return f end
    end
end
-- The welcome's shown rows, top to bottom: { row, check, label }. Here the
-- options hold only the three set-up actions: game settings, layout, chat tabs.
local function Choices()
    local list = {}
    for _, f in ipairs(frames) do
        if f.template == "UICheckButtonTemplate" and f.parent.parent == Welcome() and f.parent.shown then
            local label
            for _, g in ipairs(frames) do
                if g.parent == f.parent and g.text and not label then label = g end
            end
            list[#list + 1] = { row = f.parent, check = f, label = label and label.text }
        end
    end
    return list
end
local function Click(f)
    if f.template == "UICheckButtonTemplate" then f.checked = not f.checked end
    f.scripts.OnClick(f)
end

-- 1. A fresh install: the welcome waits for the loading screen, then for
-- combat to end; no popup and no chat tab comes first.
Login(nil)
assert(ScarletUI.db.global.welcome == "pending")
Start()
assert(#popups == 0, "A fresh install shows no popup: " .. table.concat(popups, ", "))
assert(#opened == 0, "Chat tabs wait for the welcome window")
assert(writes == 0 and not ScarletUI.db.global.CVarModule.enabled)
assert(#printed == 1 and printed[1]:find("/sui welcome", 1, true), "The login line names /sui welcome")
assert(not WelcomeShown(), "Nothing shows before the loading screen ends")
combat = true
Fire("PLAYER_ENTERING_WORLD")
NextFrame()
assert(not WelcomeShown(), "Not in combat")
combat = false
Fire("PLAYER_REGEN_ENABLED")
assert(WelcomeShown(), "Shown once combat ends")
-- Every row on: CVars, the Edit Mode layout, chat tabs; all offered ticked.
local rows = Choices()
assert(#rows == 3 and rows[1].label == "Recommended game settings" and rows[2].label == "Scarlet UI's screen layout")
assert(rows[3].label == "Loot and Trade chat tabs", "Forever and Retail have no LFG tab")
for _, r in ipairs(rows) do assert(r.check.checked and r.check.enabled) end
local apply, skip = Find("UIPanelButtonTemplate", "Apply"), Find("UIPanelButtonTemplate", "Skip")
assert(apply and skip and apply.enabled)
-- Combat disables Apply; the window can stay open.
combat = true
Welcome().scripts.OnEvent(Welcome(), "PLAYER_REGEN_DISABLED")
assert(not apply.enabled and not skip.enabled)
ScarletUI:ApplyWelcome(false)
assert(ScarletUI.db.global.welcome == "pending", "Nothing applies in combat")
combat = false
Welcome().scripts.OnEvent(Welcome(), "PLAYER_REGEN_ENABLED")
assert(apply.enabled)
-- Closed with the X or Escape it stays pending, and is not reopened this session.
Welcome():Hide()
Fire("PLAYER_ENTERING_WORLD")
NextFrame()
assert(not Welcome().shown and ScarletUI.db.global.welcome == "pending")
-- Opened again it applies every ticked row, without a popup.
ScarletUI:SlashCommand("welcome")
assert(Welcome().shown)
Click(apply)
assert(ScarletUI.db.global.welcome == "done" and not Welcome().shown)
assert(ScarletUI.db.global.CVarModule.enabled and ScarletUI.db.global.CVarModule.onboarding == "done")
assert(cvars.raidFramesDisplayClassColor == "1", "Recommended CVars applied")
assert(switched == 1 and not ScarletUI.db.global.editMode.suppressPrompts)
assert(#opened == 2 and opened[1] == "Loot" and opened[2] == "Trade", "Chat tabs made")
assert(#popups == 0, "Still no popup: " .. table.concat(popups, ", "))
-- The next login is an ordinary one: no welcome, no login line.
Login(ScarletUIDB)
Start()
Fire("PLAYER_ENTERING_WORLD")
NextFrame()
assert(#popups == 0 and #printed == 0 and ScarletUI.db.global.welcome == "done")
print("PASS: a fresh install gets the welcome window after the loading screen and combat, instead of popups and silent chat tabs; Apply sets up every ticked row")

-- 2. /sui welcome later: each box is the real state, so Apply with nothing
-- changed redoes and undoes nothing, whatever the player changed since.
local function State()
    local list = {}
    local function Walk(t, path)
        for k, v in pairs(t) do
            if type(v) == "table" then Walk(v, path .. "." .. tostring(k)) else list[#list + 1] = path .. "." .. tostring(k) .. "=" .. tostring(v) end
        end
    end
    Walk(ScarletUI.db.global, "")
    table.sort(list)
    return table.concat(list, "\n")
end
local reloads = 0
ScarletUI.ShowReloadDialog = function() reloads = reloads + 1 end
ScarletUI:ShowWelcome()
apply, rows = Find("UIPanelButtonTemplate", "Apply"), Choices()
assert(rows[1].check.checked and rows[1].check.enabled, "CVars on, and can be switched off")
assert(rows[2].check.checked and not rows[2].check.enabled, "The active layout has no off")
assert(rows[3].check.checked and rows[3].check.enabled, "Chat tabs on")
-- The player's own changes: another layout, one chat tab off, CVars off.
activeLayout = "Mine"
ScarletUI.db.global.chatModule.tabs.loot = false
ScarletUI:FinishCVarSetup(false)
ScarletUI:ShowWelcome()
rows = Choices()
assert(not rows[1].check.checked and not rows[2].check.checked and rows[2].check.enabled and rows[3].check.checked)
local before, wrote = State(), writes
opened = {}
Click(apply)
assert(not Welcome().shown and State() == before and writes == wrote and switched == 1 and activeLayout == "Mine" and #opened == 0
    and reloads == 0, "Apply with nothing changed leaves the player's own changes alone")
-- A box clicked and clicked back is no change; Skip drops the changed ones.
ScarletUI:ShowWelcome()
Click(rows[1].check) Click(rows[1].check)
Click(apply)
assert(State() == before)
ScarletUI:ShowWelcome()
for _, r in ipairs(rows) do Click(r.check) end
Click(Find("UIPanelButtonTemplate", "Skip"))
assert(not Welcome().shown and State() == before and switched == 1 and #opened == 0, "Skip changes nothing")
ScarletUI:ShowWelcome()
assert(not rows[1].check.checked and not rows[2].check.checked and rows[3].check.checked, "and the next opening shows the real state")
-- Ticked, each is set up; the chat tabs unticked turn chat off and ask for a reload.
for _, r in ipairs(rows) do Click(r.check) end
Click(apply)
assert(ScarletUI.db.global.CVarModule.enabled and switched == 2 and activeLayout == ScarletUI:GetEditModeProfileName())
assert(not ScarletUI.db.global.chatModule.enabled and reloads == 1)
-- Back on, the tab the player switched off stays off; with both off, both return.
opened = {}
ScarletUI:ShowWelcome()
assert(not rows[3].check.checked)
Click(rows[3].check)
Click(apply)
assert(ScarletUI.db.global.chatModule.enabled and #opened == 1 and opened[1] == "Trade", "The player's own tab choice is kept")
ScarletUI.db.global.chatModule.tabs.trade = false
opened = {}
ScarletUI:ShowWelcome()
assert(not rows[3].check.checked, "No tab wanted reads as off")
Click(rows[3].check)
Click(apply)
assert(#opened == 2 and ScarletUI.db.global.chatModule.tabs.loot and ScarletUI.db.global.chatModule.tabs.trade)
print("PASS: /sui welcome later shows the real state, and only boxes the player changed are applied")

-- 3. Skip on a first run declines every row, so no popup comes later.
layoutExists, activeLayout, switched, writes, cvars = false, nil, 0, 0, {}
Login(nil)
Start()
Fire("PLAYER_ENTERING_WORLD")
NextFrame()
assert(WelcomeShown())
Click(Find("UIPanelButtonTemplate", "Skip"))
assert(ScarletUI.db.global.welcome == "done" and not Welcome().shown)
assert(not ScarletUI.db.global.CVarModule.enabled and ScarletUI.db.global.CVarModule.onboarding == "done" and writes == 0)
assert(ScarletUI.db.global.editMode.suppressPrompts and switched == 0)
assert(not ScarletUI.db.global.chatModule.enabled and #opened == 0)
assert(printed[#printed]:find("Nothing was changed", 1, true))
Login(ScarletUIDB)
Start()
assert(#popups == 0 and #opened == 0)
-- One row unticked on a first run: only that one is declined.
Login(nil)
Start()
ScarletUI:ShowWelcome()
Click(Choices()[2].check)
ScarletUI:ApplyWelcome(false)
assert(ScarletUI.db.global.CVarModule.enabled and #opened == 2)
assert(switched == 0 and ScarletUI.db.global.editMode.suppressPrompts)
print("PASS: Skip, or an unticked row, on a first run declines it for the whole account")

-- 4. An existing install sees no welcome and keeps its popups.
Login({ global = { CVarModule = { onboarding = "offer", enabled = false } } })
assert(ScarletUI.db.global.welcome == "done")
Start()
Fire("PLAYER_ENTERING_WORLD")
NextFrame()
assert(not WelcomeShown(), "Existing installs never get it unasked")
assert(#popups == 2 and popups[1] == "SCARLET_EDIT_MODE_INSTALL" and popups[2] == "SCARLET_CVAR_ENABLE",
    "The Edit Mode install and CVar offer popups still come: " .. table.concat(popups, ", "))
assert(#printed == 1, "The login line shows once more, then never")
Login(ScarletUIDB)
Start()
assert(#printed == 0)
print("PASS: existing installs see no welcome window and keep their popups")

-- 5. Without Edit Mode there is no layout row. Settings pages are found by
-- option path, and a name's click opens one.
ScarletUI.editMode, nameplates = false, false
ScarletUI:ShowWelcome()
assert(WelcomeShown())
rows = Choices()
assert(#rows == 2 and rows[2].label == "Loot and Trade chat tabs", "No layout row without Edit Mode")
assert(ScarletUI:SettingsLinkName("gimmicksSettings") == nil)
ScarletUI.editMode, nameplates, ScarletUI.sealSlotsSupported = true, true, true
ScarletUI:ShowWelcome()
rows = Choices()
assert(#rows == 3)
rows[1].row.scripts.OnClick(rows[1].row)
assert(ScarletUISettings.shown)
local title
for _, f in ipairs(frames) do if f.text == "Game Settings" then title = f end end
assert(title, "The Game Settings page is drawn")
-- Found by any path into the page, or a page holding the path, or one NAV doesn't list.
assert(ScarletUI:SettingsLinkName("generalSettings.interface.leveling") == "Leveling")
assert(ScarletUI:SettingsLinkName("generalSettings.interface") == "Combat", "A page inside the group")
assert(ScarletUI:SettingsLinkName("generalSettings") == "Combat", "A page inside the group's group")
assert(ScarletUI:SettingsLinkName("gimmicksSettings.sealSlots") == "Gimmicks", "A group inside the page's group")
assert(ScarletUI:SettingsLinkName("extraSettings") == "Extra")
assert(ScarletUI:SettingsLinkName("gimmicks") == nil and ScarletUI:SettingsLinkName("missingSettings") == nil)
-- A group sharing its page with others is named itself: Edit Mode Profile is a
-- card on the Layout page, and its link opens that page.
assert(ScarletUI:SettingsLinkName("editModeSettings") == "Edit Mode Profile")
assert(ScarletUI:SettingsLinkName("generalSettings.shortcuts") == "Shortcuts")
assert(ScarletUI:OpenSettingsPage("missingSettings") == false)
print("PASS: welcome rows follow the client; settings pages are found by option path")

-- 6. /sui help: every /sui subcommand and slash command the add-on registers is in it (in full
-- while the minimap button is hidden) or, for aliases and debugging, in AGENTS.md's list.
local commands, files = {}, { "ScarletUI.lua" }
-- Vanilla's manifest loads every module (Bag.lua and Nameplates.lua included).
for line in io.lines("ScarletUI-Vanilla.toc") do
    if line:match("^Modules") then files[#files + 1] = (line:gsub("\\", "/"):gsub("%s+$", "")) end
end
for _, path in ipairs(files) do
    local file = assert(io.open(path))
    local source = file:read("*a")
    file:close()
    for sub in source:gmatch('msg == "(%w+)"') do
        if path == "ScarletUI.lua" then commands[#commands + 1] = "/sui " .. sub end
    end
    for line in source:gmatch("[^\n]*SLASH_[%w_]+%d[^\n]*") do
        for slash in line:gmatch('"(/%w+)"') do commands[#commands + 1] = slash end
    end
end
assert(#commands >= 14, "Found " .. #commands .. " commands")
ScarletUI.PrintThreatDebug, ScarletUI.PrintRaidFramesReport, GroupLootContainer = noop, noop, {}
SLASH_SCARLETUISEALSLOTS1, SLASH_SCARLETUICRAFTPROFIT1 = "/sealslots", "/craftprofit"
local function Help(hidden)
    ScarletUI.db.global.minimapIcon = { hide = hidden }
    printed = {}
    ScarletUI:SlashCommand("help")
    return table.concat(printed, "\n")
end
local docs = assert(io.open("AGENTS.md"))
local guide = docs:read("*a")
docs:close()
guide = guide:sub(guide:find("Commands: `/sui help`", 1, true), guide:find("fails if a command is in neither list", 1, true))
local DEBUG = { "debug", "perf", "setcheck", "threatdebug", "raidframes" }
local help = Help(true)
for _, command in ipairs(commands) do
    assert(help:find(command .. "[,:]") or guide:find("`" .. command .. "`", 1, true), "/sui help and AGENTS.md leave out " .. command)
end
for _, sub in ipairs(DEBUG) do
    assert(not help:find("/sui " .. sub, 1, true) and guide:find("- `/sui " .. sub .. "`", 1, true), sub)
end
-- With the button on the minimap, the short list the owner approved (Craft Profit's line aside).
local short = Help(false):gsub("\n%- /cp[^\n]*", "")
assert(short == "Right-click the minimap button for everything.\n- /sui: Toggle the settings window.\n"
    .. "- /sui chars: Toggle the character viewer.", short)
-- The debugging commands still run.
do
    local ran = {}
    local function Ran(name) return function(_, arg) ran[#ran + 1] = name .. tostring(arg or "") end end
    local saved = { ScarletUI.TogglePerf, ScarletUI.SetCheck, ScarletUI.debugContainer }
    ScarletUI.TogglePerf, ScarletUI.SetCheck = Ran("perf"), Ran("setcheck")
    ScarletUI.PrintThreatDebug, ScarletUI.PrintRaidFramesReport = Ran("threatdebug"), Ran("raidframes")
    ScarletUI.debugContainer = { IsShown = function() return false end, SetShown = Ran("debug") }
    for _, sub in ipairs(DEBUG) do ScarletUI:SlashCommand(sub) end
    ScarletUI:SlashCommand("perf 2")
    assert(table.concat(ran, " ") == "debugtrue perf setcheck threatdebug raidframes perf2", table.concat(ran, " "))
    ScarletUI.TogglePerf, ScarletUI.SetCheck, ScarletUI.debugContainer = unpack(saved, 1, 3)
end
-- Commands this client lacks are left out.
ScarletUI.PrintThreatDebug, ScarletUI.PrintRaidFramesReport, SLASH_SCARLETUISEALSLOTS1, ScarletUI.editMode = nil, nil, nil, false
help = Help(true)
assert(not help:find("/sealslots") and not help:find("/sui move"))
assert(help:find("/sui welcome") and help:find("/cp"))
print("PASS: /sui help lists the players' commands this client has; the debugging ones run unlisted")

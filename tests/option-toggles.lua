-- Run from the addon root: lua tests/option-toggles.lua
-- Every on/off switch in the settings, on every client: the whole addon is
-- loaded from its TOC (with the Ace libraries) on tests/mock.lua, set up as at
-- login, and each toggle in Options() is set on and off. Each must save the
-- value it was given and run its on-change code without an error. Each must
-- also show in the settings window when its group is opened by path (as
-- links do): on the right page, and the right tab of a page with tabs. So
-- must every other setting (sliders, dropdowns, buttons). Each client's page
-- list is the one expected, with no page or header that shows nothing, and
-- every page a link pointed at before the 1.43 regroup still opens where the
-- client has its settings.
local mock = dofile("tests/mock.lua")
local addon = dofile("tests/fixtures/addon.lua")(mock)
local Load = addon.Load
local function noop() end

-- Whether AceConfig would hide the option (a function, a method name on the
-- handler, or a value).
local function Hidden(option, handler)
    local hidden = option.hidden
    if type(hidden) == "function" then return hidden({}) end
    if type(hidden) == "string" then return handler[hidden](handler, {}) end
    return hidden
end

-- Every toggle in an options group the settings would show, with its path;
-- `hidden` counts the ones they hide on this client.
local function Toggles(group, path, handler, list)
    list = list or { hidden = 0 }
    handler = group.handler or handler
    for key, option in pairs(group.args or {}) do
        local here = path .. "." .. key
        if option.type == "toggle" or option.type == "group" then
            if Hidden(option, handler) then
                list.hidden = list.hidden + 1
            elseif option.type == "toggle" then
                list[#list + 1] = { path = here, option = option }
            else
                Toggles(option, here, handler, list)
            end
        end
    end
    return list
end

-- Every other setting the settings would show, with its path.
local SETTINGS = { range = true, select = true, multiselect = true, input = true, color = true, execute = true }
local function Settings(group, path, handler, list)
    list = list or {}
    handler = group.handler or handler
    for key, option in pairs(group.args or {}) do
        if (SETTINGS[option.type] or option.type == "group") and not Hidden(option, handler) then
            if option.type == "group" then Settings(option, path .. "." .. key, handler, list)
            else list[#list + 1] = { path = path .. "." .. key, option = option } end
        end
    end
    return list
end

-- The option group at `path` in Options().args, or nil where it is missing or hidden.
local function Group(path)
    local group, handler = ScarletUI:Options(), nil
    for key in path:gmatch("[^.]+") do
        handler = group.handler or handler
        group = group.args and group.args[key]
        if not group or Hidden(group, handler) then return nil end
    end
    return group
end

-- The page list, top to bottom: headers in capitals, then page names.
local function PageList()
    local list
    for _, f in ipairs(mock.frames) do
        if f.id and f.label and f.selected then list = f.parent break end
    end
    local rows = {}
    for _, f in ipairs(mock.frames) do
        if f.parent == list and f:IsVisible() and (f.id or f.kind == "FontString") then
            rows[#rows + 1] = { y = -f.points[1][3], text = f.id and f.label.text or f.text, button = f.id and f }
        end
    end
    table.sort(rows, function(a, b) return a.y < b.y end)
    return rows
end

-- Each client's pages, under their headers.
local CLASSIC = "@ON SCREEN, Action Bars, Chat, Combat, Leveling, Minimap, Nameplates, Reminders, Tooltips, "
    .. "@ITEMS & PROFESSIONS, Bags & Bank, Character & Gear, Professions, @SETUP, Game Settings, Layout, Scarlet UI"
local EXPECTED = {
    VANILLA = CLASSIC, TBC = CLASSIC, MOP = CLASSIC,
    FOREVER = "@ON SCREEN, Action Bars, Chat, Combat, Gimmicks, Leveling, Minimap, Nameplates, Party & Raid, Reminders, Tooltips, "
        .. "@ITEMS & PROFESSIONS, Bags & Bank, Character & Gear, Professions, @SETUP, Game Settings, Layout, Scarlet UI",
    RETAIL = "@ON SCREEN, Action Bars, Chat, Leveling, Minimap, Reminders, Tooltips, "
        .. "@ITEMS & PROFESSIONS, Bags & Bank, Character & Gear, @SETUP, Game Settings, Layout, Scarlet UI",
}
-- The pages links opened before 1.43 (What's new, the welcome window, other windows).
local OLD_LINKS = { "remindersSettings", "generalSettings.interface.talents", "bankCacheSettings", "chatModuleSettings",
    "bagModuleSettings", "generalSettings.shortcuts", "generalSettings.interface.combat", "CVarModuleSettings",
    "generalSettings.tracking", "fishingSettings", "betterLFGSettings", "actionBarTogglesSettings",
    "nameplatesModuleSettings", "gimmicksSettings" }

local failures, counts, pageLists = {}, {}, {}
for _, client in ipairs(mock.CLIENTS) do
    Load(client)
    Auctionator = { API = { v1 = {} } } -- a price source for the Auction Prices page; after setup, so Craft Profit builds nothing
    -- The player has answered the welcome window (until then the CVar switch
    -- leaves its question to that window), and confirms every dialog a switch opens.
    ScarletUI.db.global.welcome = "done"
    StaticPopup_Show = function(which, _, _, data)
        local dialog = StaticPopupDialogs[which]
        if dialog and dialog.OnAccept then dialog.OnAccept(CreateFrame("Frame"), data) end
    end
    local toggles = Toggles(ScarletUI:Options(), client)
    table.sort(toggles, function(a, b) return a.path < b.path end)
    counts[#counts + 1] = client .. " " .. #toggles .. " (" .. toggles.hidden .. " hidden)"
    for _, toggle in ipairs(toggles) do
        local option = toggle.option
        assert(not toggle.path:find("moonwellPins", 1, true) or option.desc:find("needs Tailoring", 1, true),
            client .. ": the moonwell setting says it needs Tailoring")
        local info = {}
        local before = option.get(info)
        for _, value in ipairs({ true, false, before == true }) do
            local ok, err = xpcall(function() option.set(info, value) end, debug.traceback)
            if ok then ok, err = xpcall(function() mock.wait(1) end, debug.traceback) end -- what the change put on a timer
            if ok and #mock.errors > 0 then
                ok, err = false, table.concat(mock.errors, "\n")
                for index = #mock.errors, 1, -1 do mock.errors[index] = nil end
            end
            if not ok then
                failures[#failures + 1] = toggle.path .. " set(" .. tostring(value) .. "): " .. tostring(err)
                break
            end
            if option.get(info) ~= value then
                failures[#failures + 1] = toggle.path .. " set(" .. tostring(value) .. ") read back " .. tostring(option.get(info))
                break
            end
        end
    end
    -- Opened by its group's path, the window shows the toggle.
    MinimalSliderWithSteppersMixin = { Label = { Right = 2 }, Event = { OnValueChanged = "OnValueChanged" } }
    mock.templates.MinimalSliderWithSteppersTemplate = function(f)
        f.Slider = CreateFrame("Slider", nil, f)
        f.Slider.GetValue = function() return 0 end
        f.Init = noop
    end
    mock.templates.WowStyle1DropdownTemplate = function(f) f.SetupMenu = noop end
    ScarletUI:ToggleSettingsFrame(true)
    for _, toggle in ipairs(toggles) do
        local group = toggle.path:match("^[^.]+%.(.+)%.[^.]+$")
        local name = toggle.option.name
        if type(name) == "function" then name = name({}) end
        if name == "" then name = toggle.option.desc end
        local ok, opened = xpcall(function() return ScarletUI:OpenSettingsPage(group) end, debug.traceback)
        if not (ok and opened) then
            failures[#failures + 1] = toggle.path .. ": no page opens " .. group .. " " .. tostring(opened)
        else
            local shown
            for _, f in ipairs(mock.frames) do
                if f.kind == "FontString" and f.text == name and f:IsVisible() then shown = true end
            end
            if not shown then failures[#failures + 1] = toggle.path .. ": not shown when " .. group .. " opens" end
        end
    end
    -- Every other setting shows too, by its name, when its group opens.
    local names = {}
    for _, toggle in ipairs(toggles) do names[#names + 1] = toggle.option end
    for _, setting in ipairs(Settings(ScarletUI:Options(), client)) do
        local group = setting.path:match("^[^.]+%.(.+)%.[^.]+$")
        local name = setting.option.name
        if type(name) == "function" then name = name({}) end
        -- A CVar row's clear and remove buttons are icons on its input's row.
        local icon = setting.path:match("%.clear%d+$") or setting.path:match("%.remove%d+$")
        if name and name ~= "" and not icon then
            names[#names + 1] = setting.option
            local shown
            if ScarletUI:OpenSettingsPage(group) then
                for _, f in ipairs(mock.frames) do
                    if f.kind == "FontString" and f.text == name and f:IsVisible() then shown = true end
                end
            end
            if not shown then failures[#failures + 1] = setting.path .. ": not shown when " .. group .. " opens" end
        end
    end
    -- The page list: no header without a page under it, no page that shows
    -- no setting, and the pages this client is expected to have.
    local rows, texts, descs = PageList(), {}, {}
    for i, row in ipairs(rows) do
        texts[i] = row.button and row.text or "@" .. row.text
        if not row.button and not (rows[i + 1] and rows[i + 1].button) then
            failures[#failures + 1] = client .. ": header " .. row.text .. " has no page"
        end
    end
    local wanted = {}
    for _, option in ipairs(names) do
        local name = option.name
        if type(name) == "function" then name = name({}) end
        if name == "" then name = option.desc end
        if name then wanted[name] = true end
    end
    for _, row in ipairs(rows) do
        if row.button then
            row.button.scripts.OnClick(row.button)
            local any
            for _, f in ipairs(mock.frames) do
                if f.kind == "FontString" and wanted[f.text] and f:IsVisible() and f.parent.parent ~= row.button.parent then any = true end
            end
            if not any then failures[#failures + 1] = client .. ": page " .. row.text .. " shows no setting" end
            -- The description under the page's title (anchored to it).
            for _, f in ipairs(mock.frames) do
                if f.kind == "FontString" and f.text == row.text and f:IsVisible() and f.parent.parent ~= row.button.parent then
                    for _, g in ipairs(mock.frames) do
                        if g.parent == f.parent and g.points and g.points[1][2] == f then descs[row.text] = g.text end
                    end
                end
            end
            if (descs[row.text] or "") == "" then failures[#failures + 1] = client .. ": page " .. row.text .. " has no description" end
        end
    end
    -- A page showing only some of its cards describes what it shows: no
    -- talent build where the client has no Talents card.
    local gear = descs["Character & Gear"]
    if Group("generalSettings.interface.talents") then
        if gear ~= "Item levels and enchants on your gear, and your talent build." then
            failures[#failures + 1] = client .. ": Character & Gear says " .. tostring(gear)
        end
    elseif gear ~= "Item levels and enchants on your gear." then
        failures[#failures + 1] = client .. ": Character & Gear without Talents says " .. tostring(gear)
    end
    local list = table.concat(texts, ", ")
    pageLists[#pageLists + 1] = client .. ": " .. list
    if list ~= EXPECTED[client] then
        failures[#failures + 1] = client .. " pages: " .. list
    end
    -- The window's extras against the real AceDB defaults: a dot on a setting
    -- changed from its default, the page's Defaults (its confirmation is
    -- accepted here) putting it back, the per-character tag, and the reload
    -- bar in place of the popup while the window is open.
    local function RowNamed(name)
        for _, f in ipairs(mock.frames) do
            if f.kind == "FontString" and f.text == name and f:IsVisible() and f.parent.dot then return f.parent end
        end
    end
    local mana = Group("generalSettings.interface.tooltips").args.spellCostPercent
    mana.set({}, false)
    ScarletUI:OpenSettingsPage("generalSettings.interface.tooltips")
    local row = RowNamed("Mana Cost in Tooltips")
    if not (row and row.dot:IsShown()) then failures[#failures + 1] = client .. ": no dot on a changed setting" end
    local title
    for _, f in ipairs(mock.frames) do if f.defaults and f:IsVisible() then title = f end end
    title.defaults.scripts.OnClick(title.defaults)
    ScarletUI:OpenSettingsPage("generalSettings.interface.tooltips")
    if mana.get({}) ~= true then failures[#failures + 1] = client .. ": Defaults left Mana Cost in Tooltips off" end
    row = RowNamed("Mana Cost in Tooltips")
    if not row or row.dot:IsShown() then failures[#failures + 1] = client .. ": a dot at the default" end
    if #mock.errors > 0 then failures[#failures + 1] = client .. ": " .. table.concat(mock.errors, "\n") end
    if ScarletUI:OpenSettingsPage("statDisplaySettings") then
        local melee, switch = RowNamed("Melee"), RowNamed("Stat Display")
        if not (melee and melee.tag:IsShown() and switch and not switch.tag:IsShown()) then
            failures[#failures + 1] = client .. ": Melee has no Per character tag"
        end
    end
    local show, popups = StaticPopup_Show, 0
    StaticPopup_Show = function(which) if which == "SCARLET_UI_RELOAD_DIALOG" then popups = popups + 1 end end
    ScarletUI:ShowReloadDialog()
    StaticPopup_Show = show
    if popups > 0 then failures[#failures + 1] = client .. ": a reload popup over the open window" end
    -- An old link opens a page wherever its group has settings on this
    -- client, and offers no button where it has none.
    for _, path in ipairs(OLD_LINKS) do
        local group = Group(path)
        local has = group and (#Toggles(group, path) > 0 or #Settings(group, path) > 0)
        local name = ScarletUI:SettingsLinkName(path)
        if has and not (name and ScarletUI:OpenSettingsPage(path)) then
            failures[#failures + 1] = client .. ": old link " .. path .. " opens no page"
        elseif not has and name then
            failures[#failures + 1] = client .. ": old link " .. path .. " names " .. name .. " but has no settings"
        end
    end
    -- The AddOn List's CPU switch sits on Layout, by Move Frames (the owner's pick).
    local cpuPage
    if ScarletUI:OpenSettingsPage("generalSettings.addonList") then
        for _, row in ipairs(PageList()) do
            if row.button and row.button.selected:IsShown() then cpuPage = row.text end
        end
    end
    if cpuPage ~= "Layout" then failures[#failures + 1] = client .. ": CPU switch on " .. tostring(cpuPage) end
end
for _, list in ipairs(pageLists) do print(list) end
assert(#failures == 0, #failures .. " checks failed:\n" .. table.concat(failures, "\n"))
print("PASS: every setting saves, shows on its page, and every client's page list has no empty page (" .. table.concat(counts, ", ") .. ")")

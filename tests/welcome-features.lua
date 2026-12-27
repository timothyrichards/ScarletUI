-- Run from the addon root: lua tests/welcome-features.lua
-- The welcome window's feature boxes on every client: the whole addon is loaded
-- from its TOC, and each box must read and save the same options the settings
-- pages do. tests/welcome.lua covers the first run and the three set-up actions.
local mock = dofile("tests/mock.lua")
local addon = dofile("tests/fixtures/addon.lua")(mock)

local EXPECTED = { "While leveling", "In dungeons and raids", "Gear and gold", "Changes the game itself" }
-- What each box switches, in the settings' own option paths.
local LEVELING, COMBAT, GEAR = "generalSettings.interface.leveling.", "generalSettings.interface.combat.", "generalSettings.itemLevel."
local FEATURES = {
    ["XP per hour"] = { LEVELING .. "xpPerHour" },
    ["Quest XP on your bar"] = { LEVELING .. "questXPBar" },
    ["Zone levels on the map"] = { LEVELING .. "zoneLevels" },
    ["Ore and herbs on the minimap"] = { "generalSettings.tracking.findMinerals", "generalSettings.tracking.findHerbs" },
    ["Space fishes, with a pole on"] = { "fishingSettings.enabled" },
    ["Threat colors on nameplates"] = { "nameplatesModuleSettings.threatColors.threatColored" },
    ["Buff reminders"] = { "remindersSettings.xpFood", "remindersSettings.weapon", "remindersSettings.flask",
        "remindersSettings.elixir", "remindersSettings.chili", "remindersSettings.drinks", "remindersSettings.otherConsumables", "remindersSettings.camp", "remindersSettings.classBuff_trueshotAura" },
    ["Swing timers hide when idle"] = { COMBAT .. "swingOnlyWhileSwinging" },
    ["Shot range and clipping"] = { COMBAT .. "autoShotClip", COMBAT .. "hunterDeadZone" },
    ["Group list sorted by role"] = { "betterLFGSettings.enabled" },
    ["Scarlet UI raid frames"] = { "raidFramesSettings.enabled" },
    ["Item levels and enchants"] = { GEAR .. "itemLevelCharacter", GEAR .. "itemLevelInspect", GEAR .. "itemLevelBag", GEAR .. "enchantText" },
    ["Cheapest item outlined"] = { "bagModuleSettings.highlightSettings.highlightCheapestItem" },
    ["Every character's bags"] = { "bankCacheSettings.enabled" },
    ["Craft Profit"] = { "auctionSettings.craftProfit" },
    ["Seal Slots"] = { "gimmicksSettings.enabled" },
    ["Same action bars everywhere"] = { "actionBarTogglesSettings.share" },
}
-- The Reminders page's switches that are no icons, which its box leaves alone.
-- A new switch on that page goes here, or in ICONS in Modules/Welcome.lua and below.
local NOT_ICONS = { consumableMacros = true, bandageMacro = true, remindersHideResting = true }
local ICONS = { xpFood = true, weapon = true, flask = true, elixir = true, chili = true, drinks = true, otherConsumables = true, camp = true }
local SETUP = { ["Recommended game settings"] = true, ["Scarlet UI's screen layout"] = true,
    ["Loot and Trade chat tabs"] = true, ["Loot, Trade and LFG chat tabs"] = true }

-- What Scarlet UI does unasked: the box's hover line says it, and unticking the
-- box (or, for the rest of the nameplates, clicking its name) turns it off.
local SAYS = {
    ["Swing timers hide when idle"] = { "swing timers between swings", "Unticked, they always show" },
    ["Shot range and clipping"] = { "ranged swing timer", "target range" },
    ["Ore and herbs on the minimap"] = { "Find Minerals and Find Herbs at login", "swaps every few seconds" },
    ["Space fishes, with a pole on"] = { "fishing pole equipped", "one key casts, hooks, and applies lures" },
    ["Group list sorted by role"] = { "Looking for Group", "need your role", "players you're missing" },
    ["Same action bars everywhere"] = { "same extra action bars on every character" },
    ["Threat colors on nameplates"] = { "by aggro", "Click the name to turn off", "threat numbers" },
    ["Cheapest item outlined"] = { "worth least", "nearly full" },
    ["Recommended game settings"] = { "raid frames", "mouseover casts", "your changes reach every character" },
    ["Loot and Trade chat tabs"] = { "Loot and Trade", "font size 14", "names colored by class" },
    ["Loot, Trade and LFG chat tabs"] = { "Loot, Trade and LFG", "font size 14", "names colored by class" },
}

local function Value(v) if type(v) == "function" then return v() end return v end
local function Option(path)
    local node = ScarletUI:Options()
    for key in path:gmatch("[^.]+") do
        node = node.args and node.args[key]
        if not node or Value(node.hidden) then return nil end
    end
    return node
end
-- Every saved setting, as text.
local function Saved()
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
local function InWelcome(f)
    while f do
        if f == ScarletUIWelcome then return true end
        f = f.parent
    end
end
-- The shown boxes by name: { row, check }; and the window's other texts, set.
local function Window()
    local rows, texts, count = {}, {}, 0
    for _, f in ipairs(mock.frames) do
        if InWelcome(f) and f:IsVisible() then
            if f.kind == "FontString" and f.parent.check then
                rows[f.text], count = { row = f.parent, check = f.parent.check }, count + 1
            elseif f.text then
                texts[f.text] = f
            end
        end
    end
    return rows, texts, count
end
local function Click(check)
    check.checked = not check.checked
    check.scripts.OnClick(check)
end
local function Button(text)
    for _, f in ipairs(mock.frames) do
        if f.template == "UIPanelButtonTemplate" and f.parent == ScarletUIWelcome and f.text == text then return f end
    end
end

local counts, seen = {}, {}
for _, client in ipairs(mock.CLIENTS) do
    addon.Load(client)
    Auctionator = { API = { v1 = {} } } -- a price source, for Craft Profit
    GetBindingText = function(key) return key == "SPACE" and "Space" or key end
    -- Frames that keep their ticks, for a window built afresh.
    local create = CreateFrame
    CreateFrame = function(...)
        local f = create(...)
        f.SetChecked = function(self, on) self.checked = on and true or false end
        f.GetChecked = function(self) return self.checked end
        f.SetEnabled = function(self, on) self.enabled = on and true or false end
        return f
    end
    ScarletUIWelcome = nil
    dofile("Modules/Welcome.lua")
    local reloads, tip, why = 0, nil, nil
    ScarletUI.ShowReloadDialog = function() reloads = reloads + 1 end
    GameTooltip.SetText = function(_, text) tip, why = text, nil end
    GameTooltip.AddLine = function(_, text) why = text end
    GameTooltip.Hide = function() tip = nil end
    MinimalSliderWithSteppersMixin = { Label = { Right = 2 }, Event = { OnValueChanged = "OnValueChanged" } }
    mock.templates.MinimalSliderWithSteppersTemplate = function(f)
        f.Slider = CreateFrame("Slider", nil, f)
        f.Slider.GetValue = function() return 0 end
        f.Init = function() end
    end
    mock.templates.WowStyle1DropdownTemplate = function(f) f.SetupMenu = function() end end
    -- The three set-up actions are answered already, so every box is the real state.
    ScarletUI.db.global.welcome = "done"

    local function Open()
        ScarletUI:SlashCommand("welcome")
        return Window()
    end
    local rows, texts, count = Open()
    counts[#counts + 1] = client .. " " .. count
    -- 1. The four groups, the owner's wording, and each box as its settings are.
    for _, name in ipairs(EXPECTED) do assert(texts[name], client .. ": no group " .. name) end
    assert(texts["This is what Scarlet UI does. Untick what you don't want."], "The intro line")
    assert(texts["Hover over a feature to see what it does. Click its name to open its settings."], "The hint line")
    for name in pairs(rows) do
        assert(FEATURES[name] or SETUP[name], client .. ": an unexpected box: " .. name)
        seen[name] = true
    end
    for name, paths in pairs(FEATURES) do
        local options, on = {}, false
        for _, path in ipairs(paths) do
            local option = Option(path)
            if option then
                options[#options + 1] = option
                on = on or option.get() or false
            end
        end
        assert((rows[name] ~= nil) == (#options > 0), client .. ": " .. name .. " shows only where it has a setting")
        if rows[name] then assert(rows[name].check.checked == on, client .. ": " .. name .. " is ticked as its setting is") end
    end
    if rows["Scarlet UI raid frames"] then
        assert(not rows["Scarlet UI raid frames"].check.checked and not rows["Seal Slots"].check.checked, "Off by default shows unticked")
    end

    for name, parts in pairs(SAYS) do
        if rows[name] then
            rows[name].row.scripts.OnEnter(rows[name].row)
            assert(#tip <= 95, client .. ": " .. name .. " keeps its hover line short: " .. #tip)
            for _, part in ipairs(parts) do assert(tip:find(part, 1, true), client .. ": " .. name .. " doesn't say: " .. part) end
        end
    end
    if rows["Threat colors on nameplates"] then
        rows["Threat colors on nameplates"].row.scripts.OnEnter(rows["Threat colors on nameplates"].row)
        assert((tip:find("class colors or aura icons", 1, true) ~= nil) == (client ~= "FOREVER"), client .. " names only what its nameplates have")
    end

    -- 2. Apply with nothing changed alters nothing.
    local before = Saved()
    Button("Apply").scripts.OnClick(Button("Apply"))
    assert(not ScarletUIWelcome.shown and Saved() == before, client .. ": Apply with nothing changed alters no setting")

    for name, paths in pairs(FEATURES) do
        rows = Open()
        local box = rows[name]
        if box then
            local was = box.check.checked
            -- 3. Hovering describes it in one line; clicking the name opens its
            -- page and leaves the tick; clicking the box opens nothing.
            box.row.scripts.OnEnter(box.row)
            assert(tip and tip ~= "" and not tip:find("\n") and #tip <= 95, client .. ": " .. name .. " has a one-line description")
            box.row.scripts.OnLeave(box.row)
            assert(tip == nil)
            ScarletUI:ToggleSettingsFrame(false)
            box.row.scripts.OnClick(box.row)
            assert(ScarletUISettings.shown, client .. ": " .. name .. " opens its settings")
            local first = Option(paths[1]) or Option(paths[2])
            local setting, drawn = Value(first.name), false
            for _, f in ipairs(mock.frames) do
                if f.kind == "FontString" and f.text == setting and f:IsVisible() and not InWelcome(f) then drawn = true end
            end
            assert(drawn, client .. ": " .. name .. " opens the page showing " .. setting)
            assert(box.check.checked == was and Saved() == before, client .. ": clicking " .. name .. " leaves its tick")
            ScarletUI:ToggleSettingsFrame(false)
            Click(box.check)
            assert(not ScarletUISettings.shown and Saved() == before, client .. ": a click on the box only ticks it")
            -- 4. Skip drops it; Apply saves it to the settings' own options.
            Button("Skip").scripts.OnClick(Button("Skip"))
            assert(Saved() == before, client .. ": Skip changes nothing")
            box = Open()[name]
            assert(box.check.checked == was, client .. ": " .. name .. " is back to its real state")
            Click(box.check)
            Button("Apply").scripts.OnClick(Button("Apply"))
            for _, path in ipairs(paths) do
                local option = Option(path)
                if option then assert((option.get() or false) == not was, client .. ": " .. name .. " saves " .. path) end
            end
            box = Open()[name]
            assert(box.check.checked == not was, client .. ": " .. name .. " reopens as saved")
            Click(box.check)
            Button("Apply").scripts.OnClick(Button("Apply"))
            for _, path in ipairs(paths) do
                local option = Option(path)
                if option then assert((option.get() or false) == was, client .. ": " .. name .. " switches back " .. path) end
            end
            -- The restored settings are the ones it started with.
            for _, key in ipairs({ "settingsMasters" }) do
                if ScarletUI.db.global[key] and next(ScarletUI.db.global[key]) == nil then ScarletUI.db.global[key] = nil end
            end
            before = Saved()
        end
    end

    -- 5. A feature with some of its settings off is ticked, and left as it is.
    local minerals = Option("generalSettings.tracking.findMinerals")
    minerals.set(nil, false)
    rows = Open()
    assert(rows["Ore and herbs on the minimap"].check.checked, "Herbs alone still count")
    Button("Apply").scripts.OnClick(Button("Apply"))
    assert(minerals.get() == false, "The player's own pick stays")
    -- Reminders remember which icons were on, and leave the macros alone.
    if Option("remindersSettings.weapon") then
        local page = Option("remindersSettings")
        for key, option in pairs(page.args) do
            if option.type == "toggle" then
                assert(NOT_ICONS[key] or ICONS[key] or key:match("^classBuff_") or key:match("^warlockStone"),
                    client .. ": is the Reminders page's " .. key .. " an icon? The welcome window must know")
            end
        end
        -- Every icon off reads as off, whatever else on the page is on; ticked, only the icons change.
        local resting = Option("remindersSettings.remindersHideResting")
        assert(resting.get(), "Hide in Towns and Inns is on by default")
        for key, option in pairs(page.args) do
            if option.type == "toggle" and not NOT_ICONS[key] and not Value(option.hidden) then option.set(nil, false) end
        end
        assert(not Open()["Buff reminders"].check.checked, client .. ": every icon off reads as off")
        Click(Open()["Buff reminders"].check)
        Button("Apply").scripts.OnClick(Button("Apply"))
        assert(Option("remindersSettings.weapon").get() and resting.get() and not Option("remindersSettings.bandageMacro").get(),
            client .. ": ticking reminders switches only the icons")
        Option("remindersSettings.weapon").set(nil, false)
        Option("remindersSettings.consumableMacros").set(nil, true)
        Click(Open()["Buff reminders"].check)
        Button("Apply").scripts.OnClick(Button("Apply"))
        assert(not Option("remindersSettings.xpFood").get() and not ScarletUI:IsSettingsPageEnabled("remindersSettings"))
        assert(Option("remindersSettings.consumableMacros").get(), "Unticking reminders keeps the macros")
        assert(resting.get(), client .. ": Unticking reminders keeps Hide in Towns and Inns")
        Click(Open()["Buff reminders"].check)
        Button("Apply").scripts.OnClick(Button("Apply"))
        assert(Option("remindersSettings.xpFood").get() and not Option("remindersSettings.weapon").get(), "The icon the player had off stays off")
        assert(ScarletUI:IsSettingsPageEnabled("remindersSettings"))
        -- Switched off on its own page, which remembers the macros too, ticking the box brings them back.
        local macros = { "remindersSettings.consumableMacros", "remindersSettings.bandageMacro", "remindersSettings.remindersHideResting" }
        for _, path in ipairs(macros) do Option(path).set(nil, true) end
        ScarletUI:SetSettingsPageEnabled({ id = "remindersSettings", groups = { Option("remindersSettings") } }, false)
        for _, path in ipairs(macros) do assert(not Option(path).get(), "The page's switch turns them off too") end
        Click(Open()["Buff reminders"].check)
        Button("Apply").scripts.OnClick(Button("Apply"))
        for _, path in ipairs(macros) do assert(Option(path).get(), client .. ": ticking reminders brings back " .. path) end
        assert(Option("remindersSettings.xpFood").get() and not Option("remindersSettings.weapon").get())
    end
    -- Threat colors do nothing with nameplates off: the box reads off, and ticking it turns both on.
    local threat, plates = Option("nameplatesModuleSettings.threatColors.threatColored"), Option("nameplatesModuleSettings.enabled")
    if threat then
        plates.set(nil, false)
        rows = Open()
        assert(threat.get() and not rows["Threat colors on nameplates"].check.checked, "Nameplates off reads as off")
        Click(rows["Threat colors on nameplates"].check)
        Button("Apply").scripts.OnClick(Button("Apply"))
        assert(plates.get() and threat.get())
    end

    -- 6. A setting changed on its page while the window is open shows in the
    -- box, and Apply doesn't undo it.
    local xp = Option(LEVELING .. "xpPerHour")
    if xp then
        rows = Open()
        assert(rows["XP per hour"].check.checked)
        xp.set(nil, false)
        ScarletUI:RefreshSettings()
        assert(not rows["XP per hour"].check.checked, "The box follows the settings page")
        Button("Apply").scripts.OnClick(Button("Apply"))
        assert(not xp.get())
    end

    -- 7. Craft Profit without Auctionator reads off and can't be ticked, as on its page.
    Auctionator = nil
    rows = Open()
    if rows["Craft Profit"] then
        local box = rows["Craft Profit"]
        assert(not box.check.checked and box.check.enabled == false)
        box.row.scripts.OnEnter(box.row)
        assert(tip:find("profitable recipes", 1, true) and why == "Needs the Auctionator addon.",
            "A greyed box says what the feature does, then why it is greyed")
        Button("Apply").scripts.OnClick(Button("Apply"))
        assert(ScarletUI.db.global.craftProfit.enabled, "and Apply leaves the saved setting")
    end
    -- 8. Combat: nothing applies.
    rows = Open()
    before = Saved()
    Click(rows["Same action bars everywhere"].check)
    mock.fire("PLAYER_REGEN_DISABLED")
    mock.combat(true)
    ScarletUI:ApplyWelcome(false)
    assert(ScarletUIWelcome.shown and Saved() == before and Button("Apply").enabled == false, "Apply waits for combat to end")
    mock.combat(false)
    mock.fire("PLAYER_REGEN_ENABLED")
    assert(Button("Apply").enabled)
    assert(#mock.errors == 0, client .. ": " .. table.concat(mock.errors, "\n"))
end
for name in pairs(SAYS) do assert(seen[name], "No client shows " .. name) end
for name in pairs(FEATURES) do assert(seen[name], "No client shows " .. name) end
print("PASS: the welcome window's boxes read and save the settings pages' own options (" .. table.concat(counts, ", ") .. ")")

-- Run from the addon root: python tools/run-tests.py
-- The minimap button's right-click menu (Modules/MinimapMenu.lua), through the real
-- button on every client: its entries and their order, what each opens, what closes
-- it, entries left out while their feature is off, combat, and its place on screen.
local mock = dofile("tests/mock.lua")
local addon = dofile("tests/fixtures/addon.lua")(mock)

local shift, button, log
local function Menu() return ScarletUIMinimapMenu end
local function Open() return Menu() ~= nil and Menu():IsShown() end
local function Click(which, held)
    shift = held
    mock.fire("GLOBAL_MOUSE_DOWN", which) -- the press reaches an open menu first
    button.scripts.OnClick(button, which)
end
local function Rows()
    local rows = {}
    for _, f in ipairs(mock.frames) do
        if f.parent == Menu() and f.kind == "Button" and f:IsShown() then rows[#rows + 1] = f end
    end
    table.sort(rows, function(a, b) return a.points[1][3] > b.points[1][3] end)
    return rows
end
local function List()
    local names = {}
    for i, row in ipairs(Rows()) do names[i] = row.label.text end
    return table.concat(names, ", ")
end
local function Row(name)
    for _, row in ipairs(Rows()) do if row.label.text == name then return row end end
end
local function Fresh() -- opened anew
    ScarletUI:HideMinimapMenu()
    Click("RightButton")
    assert(Open())
end

for _, client in ipairs(mock.CLIENTS) do
    addon.Load(client)
    mock.templates.WowStyle1DropdownTemplate = function(f) f.SetupMenu = function() end end
    -- What opens is what's tested here, not the windows; Characters is opened for real below.
    log = {}
    IsShiftKeyDown = function() return shift end
    button = LibStub("LibDBIcon-1.0"):GetMinimapButton("ScarletUI")
    local over = true
    button.IsMouseOver = function() return over end
    local left = 1700
    button.GetLeft = function() return left end
    local global = ScarletUI.db.global
    ScarletUI.editMode = true
    local REST = "Settings, Move frames, XP per hour, What's new, What Scarlet UI does"

    -- 1. Right-click opens it, Characters first, then the mockup's windows (Craft Profit
    -- is a tab on the profession window, so it has no entry).
    assert(not Open())
    Click("RightButton")
    assert(Open() and List() == "Characters, " .. REST, client .. ": " .. List())
    assert(Row("Settings").note.text == "click" and Row("XP per hour").note.text == "on")
    assert(Menu():GetHeight() == 17 + 25 * #Rows())
    -- Our own frame: no Blizzard menu template, nothing secure.
    assert(Menu().parent == UIParent and Menu().template == "BackdropTemplate" and not Menu():IsProtected())
    for _, row in ipairs(Rows()) do assert(row.template == nil and not row:IsProtected()) end

    -- The hover bar draws behind the row's texts, only on the row under the mouse, and
    -- goes out when the menu closes. HIGHLIGHT is the top layer: a bar there covers them.
    local LAYERS = { BACKGROUND = 1, BORDER = 2, ARTWORK = 3, OVERLAY = 4, HIGHLIGHT = 5 }
    local function Bar(row)
        for _, region in ipairs({ row:GetRegions() }) do
            if region.kind == "Texture" then return region end
        end
    end
    for _, row in ipairs(Rows()) do
        local bar = Bar(row)
        for _, text in ipairs({ row.label, row.note }) do
            assert(LAYERS[bar.layer] < LAYERS[text.layer], client .. ": the hover bar covers " .. row.label.text)
        end
        assert(not bar:IsShown())
        row.scripts.OnEnter(row)
        assert(bar:IsShown())
        row.scripts.OnLeave(row)
        assert(not bar:IsShown())
        row.scripts.OnEnter(row)
        Fresh()
        assert(not bar:IsShown(), client .. ": still lit when opened again")
    end

    -- 2. Each entry opens its window and closes the menu.
    Row("Characters").scripts.OnClick()
    assert(not Open() and ScarletUIBank:IsShown(), client .. ": Characters")
    Fresh()
    Row("Characters").scripts.OnClick() -- already open: it stays
    assert(ScarletUIBank:IsShown())
    for name, method in pairs({ Settings = "ToggleSettingsFrame", ["Move frames"] = "OpenEditMode",
        ["What's new"] = "ShowWhatsNew", ["What Scarlet UI does"] = "ShowWelcome" }) do
        ScarletUI[method] = function(_, show) log[#log + 1] = name .. tostring(show) end
        log = {}
        Fresh()
        Row(name).scripts.OnClick()
        assert(not Open() and #log == 1 and log[1] == name .. (name == "Settings" and "true" or "nil"), client .. ": " .. name)
    end
    Fresh()
    Row("XP per hour").scripts.OnClick()
    assert(not Open() and global.xpPerHour == false)
    Fresh()
    assert(Row("XP per hour").note.text == "off", "still listed, to turn it back on")
    Row("XP per hour").scripts.OnClick()
    assert(global.xpPerHour == true)

    -- Escape (the client hides every UISpecialFrames frame), a click elsewhere, a second right-click.
    assert(tContains(UISpecialFrames, "ScarletUIMinimapMenu"))
    Fresh()
    Menu().IsMouseOver = function() return true end
    mock.fire("GLOBAL_MOUSE_DOWN", "LeftButton")
    assert(Open(), "a press on the menu itself leaves it")
    Menu().IsMouseOver, over = nil, false
    mock.fire("GLOBAL_MOUSE_DOWN", "RightButton")
    assert(not Open() and not Menu():IsEventRegistered("GLOBAL_MOUSE_DOWN"))
    over = true
    Fresh()
    Click("RightButton")
    assert(not Open(), "a second right-click closes it")

    -- 6. The other clicks do what they did, and close it.
    for _, case in ipairs({ { "LeftButton", nil, "Settingsnil" }, { "MiddleButton", nil, "Settingsnil" }, { "RightButton", true, "Move framesnil" } }) do
        Fresh()
        log = {}
        Click(case[1], case[2])
        assert(not Open() and #log == 1 and log[1] == case[3], client .. ": " .. case[1] .. " " .. tostring(log[1]))
    end

    -- The tooltip says what each click does, and stays away while the menu is open.
    local tip = { Hide = function(self) self.hidden = true end, AddLine = function(self, text) self[#self + 1] = text end }
    button.dataObject.OnTooltipShow(tip)
    assert(tip[2]:gsub("|cffffd100", ""):gsub("|r", "") == "Click settings, right-click menu, Shift-right-click Edit Mode")
    Fresh()
    assert(tip.hidden)
    button.dataObject.OnTooltipShow(tip)
    assert(#tip == 2)

    -- 3. Entries whose feature is off, or can't work here, don't show.
    global.bankCacheModule.enabled = false
    Fresh()
    assert(List() == REST, client .. ": " .. List())
    ScarletUI.editMode = false
    IsPlayerAtEffectiveMaxLevel = function() return true end
    Fresh()
    assert(List() == "Settings, What's new, What Scarlet UI does", client .. ": " .. List())
    ScarletUI.editMode = true

    -- Combat: it opens, and Move frames alone greys out until combat ends.
    Fresh()
    local move = Row("Move frames")
    move.scripts.OnEnter(move)
    mock.fire("PLAYER_REGEN_DISABLED")
    mock.combat(true)
    assert(not Bar(move):IsShown(), "no hover bar on a disabled row")
    assert(Open() and move.note.text == "in combat" and move.label.textColor[1] == 0.5)
    Fresh()
    assert(move.note.text == "in combat")
    mock.combat(false)
    mock.fire("PLAYER_REGEN_ENABLED")
    assert(move.note.text == "" and move.label.textColor[1] == 1)

    -- On the button's left, or its right where the left has no room.
    Fresh()
    local point = Menu().points[1]
    assert(point[1] == "RIGHT" and point[2] == button and point[3] == "LEFT")
    left = 100
    Fresh()
    point = Menu().points[1]
    assert(point[1] == "LEFT" and point[2] == button and point[3] == "RIGHT")
    left = 300 -- 150 on screen, for a button at half size
    button.scale = 0.5
    Fresh()
    assert(Menu().points[1][1] == "LEFT")
    assert(#mock.errors == 0, table.concat(mock.errors, "\n"))
end
print("PASS: the minimap menu lists, opens and closes on every client")

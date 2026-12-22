-- Run from the addon root: python tools/run-tests.py
-- What Scarlet UI's Edit Mode boxes hold and how they snap: a sample of the frame while
-- it is hidden, drawn with the player's settings, and drops that line up with the grid,
-- the screen and other frames as Blizzard's own do. Runs the whole addon; the boxes
-- themselves are tests/edit-mode-boxes.lua's.
local mock = dofile("tests/mock.lua")
local addon = dofile("tests/fixtures/addon.lua")(mock)
local WIDTH, HEIGHT = 1920, 1080

-- A frame's edges from its one point on UIParent, clamped as SetClampedToScreen does.
local function Along(point, low, high, size)
    return point:find(low) and 0 or point:find(high) and size or size / 2
end
local function Edges(frame)
    local point, relativeTo, relativePoint, x, y = frame:GetPoint(1)
    assert(relativeTo == UIParent and #frame.points == 1, "one point, on UIParent")
    local left = Along(relativePoint, "LEFT", "RIGHT", WIDTH) + x - Along(point, "LEFT", "RIGHT", frame.width)
    local bottom = Along(relativePoint, "BOTTOM", "TOP", HEIGHT) + y - Along(point, "BOTTOM", "TOP", frame.height)
    return math.max(0, math.min(left, WIDTH - frame.width)), math.max(0, math.min(bottom, HEIGHT - frame.height))
end
local function Lay(frame)
    if rawget(frame, "laid") then return end
    frame.laid = true
    function frame:GetLeft() return (Edges(self)) end
    function frame:GetBottom() return (select(2, Edges(self))) end
    function frame:GetRight() return self:GetLeft() + self.width end
    function frame:GetTop() return self:GetBottom() + self.height end
    function frame:GetCenter() return self:GetLeft() + self.width / 2, self:GetBottom() + self.height / 2 end
    function frame:StartMoving() self.moving = true end
    function frame:StopMovingOrSizing() self.moving = false end
end
local function Near(a, b) return math.abs(a - b) < 0.001 end
local function At(frame, x, y, what)
    local left, bottom = Edges(frame)
    assert(Near(left, x) and Near(bottom, y), what .. ": at " .. left .. " " .. bottom .. ", wanted " .. x .. " " .. y)
end

local S, G, manager, grid, magnetic
local function Load(client, saved, before)
    addon.Load(client, function()
        UIParent:SetSize(WIDTH, HEIGHT)
        ScarletUIDB = saved
        GroupLootContainer:SetSize(256, 100)
        GroupLootContainer.rollFrames = {}
        -- Blizzard's Edit Mode, as far as it's read: Snap, the grid and the magnetic frames.
        manager, grid, magnetic = EditModeManagerFrame, CreateFrame("Frame"), {}
        manager:Hide()
        manager.snapEnabled, manager.Grid, grid.gridSpacing = true, grid, 100
        EditModeMagnetismManager = { magneticFrames = magnetic }
        ShowUIPanel = function(frame)
            if frame == manager and not frame.shown then
                frame:Show()
                EventRegistry:TriggerEvent("EditMode.Enter")
            end
        end
        for _, name in ipairs({ "RollOnLoot", "ConfirmLootRoll", "CastSpellByName", "CastSpellByID", "UseItemByName", "UseInventoryItem" }) do
            _G[name] = function() error(name .. " called") end
        end
        if before then before() end
    end)
    S, G = ScarletUI, ScarletUI.db.global
    for _, frame in ipairs({ ScarletUIReminders, ScarletUIFishingBar, ScarletUIStatDisplay, ScarletUILootRollMover }) do Lay(frame) end
end
local function Exit()
    manager:Hide()
    EventRegistry:TriggerEvent("EditMode.Exit")
end
local function Open()
    S:SlashCommand("move")
    for _, list in ipairs({ "lootRollBoxes", "remindersBoxes", "fishingBoxes", "statDisplayBoxes" }) do
        for _, box in ipairs(S[list] or {}) do if box.frame then Lay(box.frame) end end
    end
end
local function Shown(frame) -- on screen: it and all it hangs in
    while frame and frame ~= UIParent do
        if not frame.shown then return false end
        frame = frame.parent
    end
    return true
end
local function Inside(frame, root)
    while frame do
        if frame == root then return true end
        frame = frame.parent
    end
end
-- The words a sample shows, in the order they were made.
local function Words(sample)
    local words = {}
    for _, frame in ipairs(mock.frames) do
        if frame.kind == "FontString" and Inside(frame, sample) and Shown(frame) and (frame.text or "") ~= "" then
            words[#words + 1] = tostring(frame.text)
        end
    end
    return table.concat(words, ",")
end
local function Copy(t)
    local copy = {}
    for k, v in pairs(t) do copy[k] = type(v) == "table" and Copy(v) or v end
    return copy
end
local function Same(a, b)
    if type(a) ~= "table" or type(b) ~= "table" then return a == b end
    for k, v in pairs(a) do if not Same(v, b[k]) then return false end end
    for k in pairs(b) do if a[k] == nil then return false end end
    return true
end

-- Samples -------------------------------------------------------------------

for _, client in ipairs(mock.CLIENTS) do
    local retail = client == "RETAIL" -- no fishing panel or stat display there
    Load(client, nil, function() IsResting = function() return true end end) -- no reminder shows in town
    local saved = Copy(ScarletUIDB)
    Open()
    local boxes = { S.lootRollBoxes[1], S.remindersBoxes[1], not retail and S.fishingBoxes[1] or nil, not retail and S.statDisplayBoxes[1] or nil }
    assert(#boxes == (retail and 2 or 4))
    for _, box in ipairs(boxes) do
        assert(box.sample and Shown(box.sample), client .. ": a sample in the box of " .. box.label)
        assert(Words(box.sample) ~= "", client .. ": it shows something: " .. box.label)
        assert(box.art:GetFrameLevel() > box.sample:GetFrameLevel() + 5, "the label is over the sample: " .. box.label)
        for _, frame in ipairs(mock.frames) do
            if Inside(frame, box.sample) then
                assert(not frame.secure, client .. ": nothing protected in " .. box.label)
                assert(frame.kind ~= "Button" or frame.mouse == false, client .. ": nothing to click in " .. box.label)
            end
        end
    end
    local roll = S.lootRollBoxes[1]
    assert(roll.sample.width == 243 and roll.sample.height == 84 and roll.frame.width == 256 and roll.frame.height == 100,
        client .. ": Classic's loot roll at its size, in the spot of the real ones")
    Exit()
    for _, box in ipairs(boxes) do assert(not Shown(box.sample), client .. ": gone when Edit Mode closes: " .. box.label) end
    assert(Same(ScarletUIDB, saved), client .. ": opening and closing Edit Mode saves nothing")
    -- Combat clears them too, and its end brings them back.
    Open()
    mock.fire("PLAYER_REGEN_DISABLED")
    mock.combat(true)
    for _, box in ipairs(boxes) do assert(not Shown(box.sample), client .. ": gone in combat: " .. box.label) end
    mock.combat(false)
    mock.fire("PLAYER_REGEN_ENABLED")
    for _, box in ipairs(boxes) do assert(Shown(box.sample)) end
    Exit()
    assert(#mock.errors == 0, mock.errors[1])
end

-- The newer loot roll where the client has its art.
Load("FOREVER", nil, function()
    C_Texture.GetAtlasInfo = function() return { width = 32, height = 32 } end
    IsResting = function() return true end
end)
Open()
local roll, reminders, fishing, stats = S.lootRollBoxes[1], S.remindersBoxes[1], S.fishingBoxes[1], S.statDisplayBoxes[1]
assert(roll.sample.width == 277 and roll.sample.height == 67 and roll.frame.width == 256 and roll.art.width == 277 + 4, "Retail's loot roll, wider than its spot")

-- A real roll takes the sample's place.
-- In Blizzard's order: GroupLootContainer_AddFrame fills the slot and updates before it
-- shows the frame, _ReplaceFrame too; _RemoveFrame hides it and empties the slot first.
local rolls = GroupLootContainer.rollFrames
local real, second = CreateFrame("Frame"), CreateFrame("Frame")
real:Hide()
second:Hide()
rolls[1] = real
GroupLootContainer_Update(GroupLootContainer)
real:Show()
assert(not Shown(roll.sample) and Shown(roll.frame), "not twice: a real roll shows")
real:Hide()
rolls[1] = second
GroupLootContainer_Update(GroupLootContainer)
second:Show()
assert(not Shown(roll.sample), "nor when another takes its slot")
second:Hide()
rolls[1] = nil
GroupLootContainer_Update(GroupLootContainer)
assert(Shown(roll.sample), "and the sample comes back after it")

-- Reminders: those switched on, from the anchored edge.
assert(Words(reminders.sample):find("^Camp,"), "the page switch leads")
local function Icons()
    local count = 0
    for _, icon in ipairs(reminders.sample.icons) do if icon.shown then count = count + 1 end end
    return count
end
assert(Icons() == 4 and reminders.frame.width == 4 * 36 + 3 * 12, "the switch and three icons, spaced as on the bar")
G.campReminderModule.enabled = false
S:UpdateCampReminders()
S:UpdateEditModeBoxes()
assert(not Words(reminders.sample):find("Camp") and Icons() == 3, "no page switch without camp reminders")
for _, key in ipairs({ "xpFoodModule", "weaponReminderModule", "flaskReminderModule", "elixirReminderModule" }) do G[key].enabled = false end
for _, key in ipairs({ "Food", "Weapon", "Flask", "Elixir" }) do
    local module = G[({ Food = "xpFoodModule" })[key] or key:lower() .. "ReminderModule"]
    S:UpdateEditModeBoxes()
    assert(not Words(reminders.sample):find(key), "switched off, not in the sample: " .. key)
    module.enabled = true
    S:UpdateEditModeBoxes()
    assert(Words(reminders.sample):find(key), "switched on, in it: " .. key)
    module.enabled = false
end
G.xpFoodModule.enabled = true
for _, side in ipairs({ "LEFT", "RIGHT" }) do
    G.remindersAnchor = side
    S:UpdateRemindersBar()
    assert(reminders.sample.icons[1].points[1][1] == side, "laid out from the anchored edge: " .. side)
end

-- Fishing: the player's skill if there is one, and the lure only while lures are applied.
assert(fishing.sample.lure.shown and Words(fishing.sample):find("150") and Words(fishing.sample):find("/225"), "sample numbers without a skill")
local wide = fishing.frame.width
G.fishingModule.autoLure = false
S:UpdateEditModeBoxes()
assert(not fishing.sample.lure.shown and fishing.frame.width == wide - 36, "no lure icon with lures off")
G.fishingModule.autoLure = true

-- Stat display: the roles, the orientation and the layout picked, at the panel's own size.
local roles = S.db.char.statDisplay.roles
local function Match(what)
    local width, height = stats.frame.width, stats.frame.height
    G.statDisplay.enabled = true
    S:PlaceStatDisplay()
    assert(ScarletUIStatDisplay.shown and not Shown(stats.sample) and Shown(stats.frame), what .. ": not twice while the panel shows")
    assert(ScarletUIStatDisplay.width == width and ScarletUIStatDisplay.height == height, what .. ": the sample had the panel's size")
    G.statDisplay.enabled = false
    S:PlaceStatDisplay()
    assert(Shown(stats.sample))
    return width, height
end
roles.MELEE, roles.RANGED, roles.CASTER = false, true, false
S:PlaceStatDisplay()
assert(Words(stats.sample):find("Ranged") and not Words(stats.sample):find("Melee"))
local oneWidth, oneHeight = Match("one role")
roles.MELEE = true
S:PlaceStatDisplay()
assert(Words(stats.sample):find("Ranged") and Words(stats.sample):find("Melee"), "both roles in use")
assert(select(2, Match("side by side")) >= oneHeight and stats.frame.width > oneWidth)
G.statDisplay.orientation = "VERTICAL"
S:PlaceStatDisplay()
assert(select(2, Match("stacked")) > oneHeight, "one above another")
G.statDisplay.layout = "SPLIT"
S:PlaceStatDisplay()
local split = 0
for _, box in ipairs(S.statDisplayBoxes) do
    if box.frame and Shown(box.frame) then
        split = split + 1
        assert(Shown(box.sample) and Words(box.sample):find(box.label:match("%a+")), "each separate panel has its own sample")
    end
end
assert(split == 2 and not Shown(stats.frame))
Exit()

-- Snapping ------------------------------------------------------------------

Load("FOREVER")
Open()
fishing = S.fishingBoxes[1]
local box = fishing.frame
-- The boxes snap to each other too: the others stay out of the way, in a corner each.
local function Spread()
    G.lootRollPosition = { "TOP", "TOP", 0, -40 }
    G.remindersPosition = { "TOPRIGHT", "TOPRIGHT", -60, -60 }
    G.statDisplay.position = { "BOTTOMRIGHT", "BOTTOMRIGHT", -60, 60 }
    S:PlaceStatDisplay()
    S:UpdateRemindersBar()
    S:UpdateEditModeBoxes()
end
Spread()
G.fishingModule.autoLure = false
S:UpdateEditModeBoxes()
local W, H = box.width, box.height
local function Start(x, y)
    box.scripts.OnDragStart(box, "LeftButton")
    box.points = { { "BOTTOMLEFT", UIParent, "BOTTOMLEFT", x, y } }
end
local function Drop(x, y)
    Start(x, y)
    box.scripts.OnDragStop(box)
end
local function Guides() -- the lines across the screen while dragging: x of the upright one, y of the level one
    local x, y
    for _, frame in ipairs(mock.frames) do
        if frame.kind == "Texture" and frame.shown and frame.color and frame.color[1] == 1 and frame.color[2] == 0 and #(frame.points or {}) == 2 then
            if frame.points[1][1] == "TOP" then x = frame.points[1][4] else y = frame.points[1][5] end
        end
    end
    return x, y
end
assert(W == 162 and H == 86, "the panel's sample: the numbers below count on it, " .. W .. " x " .. H)
-- What Blizzard's own tables and frames hold, to see that nothing here writes to them.
local blizzard = { manager, grid, EditModeMagnetismManager, magnetic }
local function Fields()
    local all = {}
    for index, t in ipairs(blizzard) do
        all[index] = {}
        for key, value in pairs(t) do
            if key ~= "shown" and key ~= "snapEnabled" and key ~= "gridSpacing" then all[index][key] = value end
        end
        for key, value in pairs(t.scripts or {}) do all[index]["script " .. key] = value end
    end
    return all
end
local function Unwritten(before, what)
    local after = Fields()
    for index, fields in ipairs(before) do
        for key, value in pairs(fields) do assert(after[index][key] == value, what .. ": changed " .. tostring(key)) end
        for key in pairs(after[index]) do assert(fields[key] ~= nil, what .. ": added " .. tostring(key)) end
    end
end
local before = Fields()

-- The grid's lines go out from the screen's middle: 960 +- 100 i, 540 +- 100 i. An edge
-- stops 2 short of its line, where the outline touches it.
Drop(365, 235)
At(box, 362, 242, "left and bottom on the lines at 360 and 240")
assert(table.concat(G.fishingModule.position, " ") == "BOTTOMLEFT BOTTOMLEFT 362 242", "and saved there")
At(ScarletUIFishingBar, 362, 242, "the panel itself")
Drop(360 - 9, 240 - 20)
At(box, 351, 220, "9 px off: too far")
Drop(660 - W + 5, 340 - H - 5)
At(box, 660 - W - 2, 340 - H - 2, "right and top on the lines at 660 and 340")
Drop(560 - W / 2 + 4, 540 - H / 2 + 6)
At(box, 560 - W / 2, 540 - H / 2, "its middle on a line, and on the screen's")
Drop(5, 3)
At(box, 2, 2, "the screen's left and bottom edges")
Drop(WIDTH - W - 4, 270)
At(box, WIDTH - W - 2, 270, "its right edge; up and down stays")

-- Another spacing, or Snap off, counts from the next drag, with Edit Mode still open.
Drop(425, 185)
At(box, 425, 185, "no line of the 100 grid near")
grid.gridSpacing = 60
Drop(425, 185)
At(box, 422, 182, "the 60 grid's lines at 420 and 180")
manager.snapEnabled = false
Drop(425, 185)
At(box, 425, 185, "Snap off: where it was dropped")
Drop(1, 1)
At(box, 1, 1, "off at the screen's edge too")
manager.snapEnabled, grid.gridSpacing = true, 100
Drop(365, 235)
At(box, 362, 242, "Snap on again")
-- A hidden grid has no lines, as in Blizzard's; the screen's edges and middle stay.
grid:Hide()
Drop(365, 235)
At(box, 365, 235, "grid hidden")
Drop(960 - W / 2 + 5, 4)
At(box, 960 - W / 2, 2, "the screen's middle and edge without the grid")

-- The range is 8 screen pixels, so more UI units at a smaller UI scale.
grid:Show()
Drop(346, 280)
At(box, 346, 280, "14 units off at scale 1")
UIParent.scale = 0.5
Drop(346, 280)
At(box, 362, 280, "14 units, 7 pixels off at scale 0.5")
UIParent.scale = nil

-- Guide lines while dragging, where a drop would snap; gone after it.
local function Update() box.scripts.OnUpdate(box, 0.01) end
Start(365, 235)
Update()
local x, y = Guides()
assert(x == 360 and y == 240, "a guide on each line")
box.points[1][5] = 285
Update()
x, y = Guides()
assert(x == 360 and y == nil, "only where it would snap")
manager.snapEnabled = false
Update()
assert(not Guides() and not select(2, Guides()), "none with Snap off")
manager.snapEnabled = true
Update()
assert(Guides() == 360)
box.scripts.OnDragStop(box)
assert(not Guides() and not box.scripts.OnUpdate, "none after the drop")
-- Cut short by Edit Mode closing or by combat, it stays where it was, without a snap.
Start(365, 235)
Update()
Exit()
At(ScarletUIFishingBar, 365, 235, "closed mid-drag")
assert(not Guides() and not box.moving)
Open()
Start(366, 236)
Update()
mock.fire("PLAYER_REGEN_DISABLED")
At(ScarletUIFishingBar, 366, 236, "combat mid-drag")
assert(not Guides())
mock.fire("PLAYER_REGEN_ENABLED")

-- The arrow keys move by their own steps, on or off a line.
Drop(365, 235)
box.scripts.OnKeyDown(box, "RIGHT")
At(box, 363, 242, "1 px")
IsShiftKeyDown = function() return true end
box.scripts.OnKeyDown(box, "DOWN")
IsShiftKeyDown = function() return false end
At(box, 363, 232, "10 px with Shift")

-- Beside or above another frame's highlight: 4 apart, both outlines touching.
local function Blizzard(scale, left, bottom, width, height)
    local frame, selection = CreateFrame("Frame"), CreateFrame("Frame")
    frame.Selection, frame.scale = selection, scale
    function selection:GetLeft() return left / scale end
    function selection:GetRight() return (left + width) / scale end
    function selection:GetBottom() return bottom / scale end
    function selection:GetTop() return (bottom + height) / scale end
    magnetic[frame] = true
    blizzard[#blizzard + 1], blizzard[#blizzard + 2] = frame, selection
    return frame
end
Unwritten(before, "snapping to lines")
grid:Hide()
local target = Blizzard(1, 1000, 300, 200, 100)
magnetic[CreateFrame("Frame")] = true -- one without a highlight, and one not placed yet
local unplaced = Blizzard(1, 0, 0, 1, 1)
for _, side in ipairs({ "GetLeft", "GetRight", "GetBottom", "GetTop" }) do unplaced.Selection[side] = function() end end
before = Fields()
Drop(1207, 330)
At(box, 1204, 330, "beside a frame, and only sideways")
Drop(1000 - W - 6, 330)
At(box, 1000 - W - 4, 330, "on its other side")
Drop(1015, 300 - H - 6)
At(box, 1015, 300 - H - 4, "under it")
Drop(1015, 407)
At(box, 1015, 404, "over it")
Drop(1209, 330)
At(box, 1209, 330, "9 px off a frame")
Drop(1205, 303)
At(box, 1204, 300, "corner to corner, both ways")
-- Next to a frame only the nearer way snaps; two lines go together.
grid:Show()
Drop(1203, 235)
At(box, 1204, 235, "the frame is nearer than the line")
Drop(1206, 238)
At(box, 1206, 242, "the line is nearer than the frame")
grid:Hide()
manager.snapEnabled = false
Drop(1205, 303)
At(box, 1205, 303, "Snap off next to a frame")
manager.snapEnabled = true
Unwritten(before, "snapping to frames")
magnetic[target] = nil
Drop(1207, 330)
At(box, 1207, 330, "one that is no longer there")
-- A scaled frame's outline is scaled too.
Blizzard(2, 1000, 300, 200, 100)
Drop(1207, 330)
At(box, 1206, 330, "beside a frame at scale 2")
wipe(magnetic)
-- And our own boxes.
local other = S.statDisplayBoxes[1].frame
Drop(other:GetLeft() - W - 5, 90)
At(box, other:GetLeft() - W - 4, 90, "beside another Scarlet box")
Exit()

-- The loot roll's box snaps by the roll as it's drawn, wider than its spot, to the half pixel.
Load("FOREVER", nil, function() C_Texture.GetAtlasInfo = function() return { width = 32, height = 32 } end end)
Open()
box = S.lootRollBoxes[1].frame
Drop(365 + (277 - 256) / 2, 265)
At(box, 362 + 10.5, 265, "the roll's left edge on the line")
At(ScarletUILootRollMover, 362 + 10.5, 265, "and the rolls with it")
Exit()

-- A client whose Edit Mode has no Snap to read moves freely.
Load("VANILLA", nil, function() manager.snapEnabled, manager.Grid, EditModeMagnetismManager = nil, nil, nil end)
Open()
box = S.fishingBoxes[1].frame
Drop(5, 3)
At(box, 5, 3, "no Snap")
Exit()
assert(#mock.errors == 0, mock.errors[1])
print("edit-mode-snap ok")

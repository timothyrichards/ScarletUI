-- Run from the addon root: python tools/run-tests.py
-- Scarlet UI's movable frames in Edit Mode: a labelled box for the loot rolls, the
-- reminders, the fishing panel and the stat display while Edit Mode is open, whether
-- or not the frame shows. Dragging one saves the frame's own position setting. Runs
-- the whole addon, on every client.
local mock = dofile("tests/mock.lua")
local addon = dofile("tests/fixtures/addon.lua")(mock)
local WIDTH, HEIGHT = 1920, 1080
local LABELS = { "Loot rolls", "Reminders", "Fishing panel", "Stat display", "Melee stats", "Ranged stats", "Caster stats" }

-- Geometry: a frame's edges from its one point on UIParent, clamped to the screen as
-- SetClampedToScreen does.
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
    function frame:GetLeft() return (Edges(self)) end
    function frame:GetBottom() return (select(2, Edges(self))) end
    function frame:GetRight() return self:GetLeft() + self.width end
    function frame:GetTop() return self:GetBottom() + self.height end
    function frame:GetCenter() return self:GetLeft() + self.width / 2, self:GetBottom() + self.height / 2 end
end

local S, G, control, shift, protected
local function Load(client, saved, before)
    addon.Load(client, function()
        UIParent:SetSize(WIDTH, HEIGHT)
        ScarletUIDB = saved
        control, shift, protected = false, false, 0
        IsControlKeyDown = function() return control end
        IsShiftKeyDown = function() return shift end
        GroupLootContainer:SetSize(256, 100)
        EditModeManagerFrame:Hide()
        ShowUIPanel = function(frame)
            assert(not InCombatLockdown(), "ShowUIPanel in combat")
            if frame == EditModeManagerFrame and not frame.shown then
                frame:Show()
                EventRegistry:TriggerEvent("EditMode.Enter")
            end
        end
        if before then before() end
    end)
    S = ScarletUI
    G = S.db.global
    for _, frame in ipairs({ ScarletUIReminders, ScarletUIFishingBar, ScarletUIStatDisplay, ScarletUILootRollMover }) do Lay(frame) end
end
local function Exit()
    EditModeManagerFrame:Hide()
    EventRegistry:TriggerEvent("EditMode.Exit")
end

-- The boxes on screen by label, found as a player would: our labelled frames that show.
local function Boxes()
    local shown, count = {}, 0
    for _, region in ipairs(mock.frames) do
        for _, label in ipairs(LABELS) do
            local art = region.parent
            local frame = art and art.parent
            if region.text == label and art.template == "BackdropTemplate" and frame.shown then
                frame.art = art
                assert(not shown[label], "one box each")
                shown[label], count = frame, count + 1
                if not rawget(frame, "laid") then
                    frame.laid = true
                    Lay(frame)
                    function frame:StartMoving() self.moving = true end
                    function frame:StopMovingOrSizing() assert(self.moving); self.moving = false end
                    function frame:EnableKeyboard(on) self.keyboard = on end
                    function frame:SetPropagateKeyboardInput()
                        assert(not InCombatLockdown(), "SetPropagateKeyboardInput in combat")
                    end
                end
            end
        end
    end
    return shown, count
end
-- Drags a box's bottom left corner to x, y; the client then re-anchors it as it likes.
local function Move(box, x, y)
    box.scripts.OnDragStart(box, "LeftButton")
    assert(box.moving)
    box.points = { { "BOTTOMLEFT", UIParent, "BOTTOMLEFT", x, y } }
end
local function Drag(box, x, y)
    Move(box, x, y)
    box.scripts.OnDragStop(box)
    assert(not box.moving)
end
local function Text(position) return position and table.concat(position, " ") or "none" end
local function At(frame) local l, b = Edges(frame) return l .. " " .. b end
local function Copy(t)
    local copy = {}
    for k, v in pairs(t) do copy[k] = type(v) == "table" and Copy(v) or v end
    return copy
end
-- Which protected frame hangs on `target`, through any chain of anchors or parents.
local function Holds(target)
    for _, frame in ipairs(mock.frames) do
        if frame.secure then
            local at, steps = frame, 0
            while at and steps < 50 do
                if at == target then return true end
                local point = at.points and at.points[1]
                at, steps = point and type(point[2]) == "table" and point[2] or at.allPoints or at.parent, steps + 1
            end
        end
    end
    return false
end

for _, client in ipairs(mock.CLIENTS) do
    local retail = client == "RETAIL" -- no fishing panel or stat display there
    Load(client)
    -- Criterion 1: opening Edit Mode shows a box for each frame, showing or not; closing removes them.
    assert(select(2, Boxes()) == 0, client .. ": no box before Edit Mode")
    assert(retail or not ScarletUIFishingBar.shown and not ScarletUIStatDisplay.shown, "the frames themselves are hidden")
    S:SlashCommand("move")
    local boxes, count = Boxes()
    assert(boxes["Loot rolls"] and boxes["Reminders"], client .. ": loot rolls and reminders have a box")
    assert(count == (retail and 2 or 4) and (retail or boxes["Fishing panel"] and boxes["Stat display"]), client .. ": a box each")
    for label, box in pairs(boxes) do
        assert(box.art.width >= #label * mock.charWidth + 16 and box.height >= 30 and box.scripts.OnDragStart, client .. ": room to grab " .. label)
        assert(not box.secure and box.parent == UIParent and not Holds(box), client .. ": nothing protected hangs on " .. label)
    end
    -- Nothing saved: the boxes sit on the default spots, and showing them saves nothing.
    assert(At(boxes["Loot rolls"]) == At(ScarletUILootRollMover) and At(boxes["Loot rolls"]) == "832 825")
    assert(G.lootRollPosition == nil and G.remindersPosition == nil)
    Exit()
    assert(select(2, Boxes()) == 0, client .. ": closing Edit Mode removes the boxes")

    -- Criterion 2: a drag saves the position; the frame is there at once and after a reload.
    S:SlashCommand("move")
    boxes = Boxes()
    Drag(boxes["Loot rolls"], 300.4, 200.6)
    assert(Text(G.lootRollPosition) == "BOTTOM BOTTOM " .. (math.floor(300.4 + boxes["Loot rolls"].width / 2 - 960 + 0.5)) .. " 201",
        "whole pixels, bottom center")
    Drag(boxes["Reminders"], 500, 400)
    assert(Text(G.remindersPosition) == "BOTTOM BOTTOM " .. 500 + boxes["Reminders"].width / 2 - 960 .. " 400", "by the bar's anchor: its middle")
    if not retail then
        Drag(boxes["Fishing panel"], 40, 60)
        assert(Text(G.fishingModule.position) == "BOTTOMLEFT BOTTOMLEFT 40 60" and At(ScarletUIFishingBar) == "40 60")
        Drag(boxes["Stat display"], 700, 90)
        assert(Text(G.statDisplay.position) == "BOTTOMLEFT BOTTOMLEFT 700 90")
    end
    assert(At(ScarletUILootRollMover) == At(boxes["Loot rolls"]), "the rolls' anchor follows")
    Exit()
    -- The saved spots survive the reload and place the real frames.
    Load(client, Copy(ScarletUIDB))
    assert(Edges(ScarletUILootRollMover) == math.floor(300.4 + ScarletUILootRollMover.width / 2 + 0.5) - ScarletUILootRollMover.width / 2)
    assert(At(ScarletUIReminders) == "500 400")
    if not retail then
        assert(At(ScarletUIFishingBar) == "40 60")
        G.statDisplay.enabled = true
        S:PlaceStatDisplay()
        assert(ScarletUIStatDisplay.shown and At(ScarletUIStatDisplay) == "700 90", "shown later, where its box was dropped")
    end

    -- Right-click puts each frame back to its default spot.
    S:SlashCommand("move")
    for _, box in pairs((Boxes())) do box.scripts.OnMouseUp(box, "RightButton") end
    assert(G.lootRollPosition == nil and G.remindersPosition == nil)
    assert(Text({ select(4, ScarletUILootRollMover:GetPoint()) }) == "0 825")
    assert(retail or G.fishingModule.position == nil and G.statDisplay.position == nil
        and Text({ select(4, ScarletUIFishingBar:GetPoint()) }) == "0 -180")
    -- A plain left click does nothing.
    local box = Boxes()["Loot rolls"]
    Drag(box, 10, 20)
    local spot = Text(G.lootRollPosition)
    box.scripts.OnMouseUp(box, "LeftButton")
    assert(Text(G.lootRollPosition) == spot)
    -- Arrow keys over the box: 1 px, 10 with Shift, not past the screen's edge.
    box.scripts.OnEnter(box)
    assert(box.keyboard)
    box.scripts.OnKeyDown(box, "RIGHT")
    shift = true
    box.scripts.OnKeyDown(box, "UP")
    shift = false
    assert(At(box) == "11 30" and At(ScarletUILootRollMover) == "11 30")
    shift = true
    for _ = 1, 3 do box.scripts.OnKeyDown(box, "LEFT") end
    shift = false
    assert(At(box) == "0 30")
    box.scripts.OnLeave(box)
    assert(not box.keyboard)
    -- Edit Mode closed mid-drag: the frame stays where it was let go.
    Move(box, 100, 110)
    Exit()
    assert(not box.moving and At(ScarletUILootRollMover) == "100 110")
end

-- Criterion 3: positions saved before the boxes existed stay as they are, in the saved
-- variables and on screen, through a login and Edit Mode opening and closing.
local OLD = {
    lootRollPosition = { "TOP", "TOP", 10.25, -200.5 }, -- a v1.8.0 one, off-pixel
    remindersPosition = { "TOPLEFT", "TOPLEFT", 40.5, -50 }, remindersAnchor = "LEFT",
    fishingModule = { position = { "RIGHT", "RIGHT", -33.3, 12 } },
    statDisplay = { layout = "SPLIT", position = { "LEFT", "LEFT", 5, 6 }, positions = { MELEE = { "TOP", "TOP", 7, -8 } } },
}
Load("FOREVER", { global = Copy(OLD) })
local function Unchanged(when)
    assert(Text(G.lootRollPosition) == Text(OLD.lootRollPosition) and Text(G.remindersPosition) == Text(OLD.remindersPosition), when)
    assert(Text(G.fishingModule.position) == Text(OLD.fishingModule.position), when)
    assert(Text(G.statDisplay.position) == Text(OLD.statDisplay.position)
        and Text(G.statDisplay.positions.MELEE) == Text(OLD.statDisplay.positions.MELEE), when)
    for _, pair in ipairs({ { ScarletUILootRollMover, OLD.lootRollPosition }, { ScarletUIReminders, OLD.remindersPosition },
        { ScarletUIFishingBar, OLD.fishingModule.position }, { ScarletUIStatDisplay, OLD.statDisplay.position },
        { ScarletUIStatDisplayMelee, OLD.statDisplay.positions.MELEE } }) do
        local point, relativeTo, relativePoint, x, y = pair[1]:GetPoint()
        assert(relativeTo == UIParent and Text({ point, relativePoint, x, y }) == Text(pair[2]), when .. ": on screen as saved")
    end
end
Unchanged("after login")
S:SlashCommand("move")
Unchanged("Edit Mode open")

-- Separate stat panels: a box per role in use (a hunter's is ranged), all three while
-- none is, and a layout change with Edit Mode open swaps the boxes.
local box
local boxes, count = Boxes()
assert(count == 4 and boxes["Ranged stats"] and not boxes["Stat display"], "the role in use has the box")
S.db.char.statDisplay.roles.RANGED = false
S:PlaceStatDisplay()
boxes, count = Boxes()
assert(count == 6 and boxes["Melee stats"] and boxes["Caster stats"])
Drag(boxes["Caster stats"], 50, 70)
assert(Text(G.statDisplay.positions.CASTER) == "BOTTOMLEFT BOTTOMLEFT 50 70" and Text(G.statDisplay.position) == "LEFT LEFT 5 6")
G.statDisplay.layout = "COMBINED"
S:PlaceStatDisplay()
boxes, count = Boxes()
assert(count == 4 and boxes["Stat display"] and At(boxes["Stat display"]) == "5 " .. (546 - boxes["Stat display"].height / 2))
G.statDisplay.layout = "SPLIT"
G.statDisplay.positions.CASTER = nil
Exit()
Unchanged("Edit Mode closed")

-- With one icon the reminders' bar is narrower than its box's label. The bar moves exactly as
-- far as its box, from the default spot too, and doesn't shift sideways at the screen's edges.
G.campReminderModule.enabled = false -- its switch would be a second icon
S:UpdateCampReminders()
for _, side in ipairs({ "CENTER", "LEFT", "RIGHT" }) do
    G.remindersAnchor, G.remindersPosition = side, nil
    S:UpdateRemindersBar()
    S:SlashCommand("move")
    local box, bar = Boxes()["Reminders"], ScarletUIReminders
    assert(bar.width == 36 and box.width == 36 and box.art.width > 36)
    for _ = 1, 2 do
        local barX, barY = Edges(bar)
        local boxX, boxY = Edges(box)
        Drag(box, boxX + 100, boxY - 30)
        assert(At(bar) == barX + 100 .. " " .. barY - 30, side .. ": the bar moves as far as its box")
        assert(At(box) == boxX + 100 .. " " .. boxY - 30, side .. ": the box stays where it was dropped")
    end
    -- Flush to either side: reached by a drag, and kept by a nudge or a drag up and by reopening.
    for _, edge in ipairs({ 0, WIDTH - 36 }) do
        Drag(box, edge, 300)
        assert(At(bar) == edge .. " 300" and At(box) == At(bar), side .. ": flush to the edge")
        box.scripts.OnKeyDown(box, "UP")
        assert(At(bar) == edge .. " 301" and At(box) == At(bar), side .. ": a nudge up only goes up")
        box.scripts.OnKeyDown(box, edge == 0 and "LEFT" or "RIGHT")
        assert(At(bar) == edge .. " 301", side .. ": and stops at the edge")
        Exit()
        S:SlashCommand("move")
        Drag(box, Edges(box), 350)
        assert(At(bar) == edge .. " 350", side .. ": a drag up only goes up")
        -- Placed at the edge from outside Edit Mode, by the bar's own handle.
        G.remindersPosition = { "BOTTOMLEFT", "BOTTOMLEFT", edge, 200 }
        S:UpdateRemindersBar()
        assert(At(box) == edge .. " 200")
        box.scripts.OnKeyDown(box, "UP")
        assert(At(bar) == edge .. " 201", side .. ": nor is a bar already there shifted")
    end
    Exit()
end

-- Resting hides the reminders in towns and inns; their box still shows and moves the bar.
IsResting = function() return true end
S:UpdateRemindersBar()
for _, frame in ipairs(mock.frames) do
    assert(not (frame.secure and frame.shown and frame.points and frame.points[1][2] == ScarletUIReminders), "no icon while resting")
end
S:SlashCommand("move")
box = Boxes()["Reminders"]
Drag(box, 700, 450)
assert(At(ScarletUIReminders) == 700 + box.width - ScarletUIReminders.width .. " 450", "placed while resting, by its anchored edge: the right one")
Exit()
IsResting = function() return false end

-- Criterion 6: combat with Edit Mode open. PLAYER_REGEN_DISABLED comes before the
-- lockdown: the boxes go, a drag is dropped and saved; in the lockdown nothing moves the
-- reminders' bar (it holds secure buttons); after it the boxes come back.
Load("FOREVER")
-- The bar is protected through its secure buttons, which the mock only checks on
-- secure frames themselves.
for _, method in ipairs({ "SetPoint", "ClearAllPoints", "SetSize", "SetWidth", "Show", "Hide", "StartMoving" }) do
    local real = ScarletUIReminders[method]
    ScarletUIReminders[method] = function(...)
        if InCombatLockdown() then protected = protected + 1; error("blocked in combat: reminders bar " .. method) end
        if real then return real(...) end
    end
end
assert(not pcall(function() mock.combat(true); ScarletUIReminders:SetPoint("CENTER") end) and protected == 1, "the guard works")
mock.combat(false)
protected = 0
S:SlashCommand("move")
box = Boxes()["Reminders"]
Move(box, 500, 400)
mock.fire("PLAYER_REGEN_DISABLED")
assert(not box.moving and select(2, Boxes()) == 0, "combat puts the boxes away")
assert(Text(G.remindersPosition) == "BOTTOM BOTTOM -418 400" and select(4, ScarletUIReminders:GetPoint()) == -418,
    "dropped, saved and placed before the lockdown")
mock.combat(true)
box.scripts.OnDragStop(box) -- the mouse button comes up late
box.scripts.OnKeyDown(box, "LEFT")
S:PlaceStatDisplay()
S:UpdateRemindersBar()
mock.fire("BAG_UPDATE_DELAYED")
S:SlashCommand("loot")
S:SlashCommand("move")
Exit() -- closed and opened again in combat
EventRegistry:TriggerEvent("EditMode.Enter")
assert(select(2, Boxes()) == 0 and protected == 0 and #mock.errors == 0, "no box and no protected call in combat")
mock.combat(false)
mock.fire("PLAYER_REGEN_ENABLED")
assert(select(2, Boxes()) == 4 and protected == 0, "back once combat ends, Edit Mode still open")
Exit()
-- Closed during combat: they stay away after it.
S:SlashCommand("move")
mock.fire("PLAYER_REGEN_DISABLED")
mock.combat(true)
Exit()
mock.combat(false)
mock.fire("PLAYER_REGEN_ENABLED")
assert(select(2, Boxes()) == 0)

-- Criterion 4: no pop-up; /sui loot and the settings button open Edit Mode instead, the
-- settings window stepping aside until it closes. The pop-up only ever set the position.
local button = S:Options().args.generalSettings.args.moveFrames.args.moveLootRolls
assert(button.name() == "Scarlet UI Frames" and button.desc():find("fishing panel"))
S:ToggleSettingsFrame(true)
button.func()
assert(EditModeManagerFrame.shown and select(2, Boxes()) == 4 and not ScarletUISettings:IsShown())
S:SlashCommand("loot")
assert(EditModeManagerFrame.shown, "a second /sui loot leaves Edit Mode open")
Exit()
assert(ScarletUISettings:IsShown(), "the settings window comes back")
S:ToggleSettingsFrame(false)
assert(not LibStub("AceConfigRegistry-3.0"):GetOptionsTable("ScarletUI_LootRollMover"), "no pop-up registered")
assert(not next(LibStub("AceConfigDialog-3.0").OpenFrames), "no pop-up opened")

-- Criterion 5: a client without Edit Mode. /sui loot shows the loot rolls' box by itself,
-- dragged, nudged, reset (Ctrl-click) and locked there; the others keep their own handles.
for _, lacks in ipairs({ "C_EditMode", "EventRegistry" }) do
    Load("VANILLA", nil, function() _G[lacks] = nil end)
    assert(not S.editModeCallbacks, lacks)
    button = S:Options().args.generalSettings.args.moveFrames.args.moveLootRolls
    assert(button.name() == "Loot Roll Position" and button.desc():find("/sui loot", 1, true))
    S:ToggleSettingsFrame(true)
    S:SlashCommand("loot")
    boxes, count = Boxes()
    box = boxes["Loot rolls"]
    assert(count == 1 and box and not ScarletUISettings:IsShown(), lacks .. ": the loot rolls' box by itself")
    Drag(box, 300, 200)
    assert(At(ScarletUILootRollMover) == "300 200" and G.lootRollPosition)
    control = true
    box.scripts.OnMouseUp(box, "LeftButton")
    control = false
    assert(G.lootRollPosition == nil and box.shown, "Ctrl-click resets")
    Drag(box, 300, 200)
    box.scripts.OnMouseUp(box, "RightButton")
    assert(select(2, Boxes()) == 0 and At(ScarletUILootRollMover) == "300 200", "right-click locks and keeps the spot")
    assert(ScarletUISettings:IsShown())
    S:ToggleSettingsFrame(false)
    S:SlashCommand("loot")
    S:SlashCommand("loot")
    assert(select(2, Boxes()) == 0, "/sui loot again locks")
    S:SlashCommand("loot")
    mock.fire("PLAYER_REGEN_DISABLED")
    mock.combat(true)
    assert(select(2, Boxes()) == 0, "combat locks")
    S:SlashCommand("loot")
    assert(select(2, Boxes()) == 0, "and it stays locked in combat")
    mock.combat(false)
    mock.fire("PLAYER_REGEN_ENABLED")
    assert(select(2, Boxes()) == 0)
    -- The other frames' own handles, as before.
    local function Handle(frame) -- the frame's child that drags it
        for _, child in ipairs(mock.frames) do
            if child.parent == frame and child.scripts and child.scripts.OnDragStop then return child end
        end
    end
    for frame, saved in pairs({ [ScarletUIFishingBar] = function() return G.fishingModule.position end,
        [ScarletUIStatDisplay] = function() return G.statDisplay.position end }) do
        local handle = assert(Handle(frame) or Handle(ScarletUIStatDisplayMelee), "a handle")
        function frame:StartMoving() self.moving = true end
        handle.scripts.OnDragStart(handle)
        assert(frame.moving)
        frame.points = { { "TOPLEFT", UIParent, "TOPLEFT", 12, -34 } }
        handle.scripts.OnDragStop(handle)
        assert(Text(saved()) == "TOPLEFT TOPLEFT 12 -34" and At(frame) == "12 " .. (HEIGHT - 34 - frame.height))
        control = true
        handle.scripts.OnClick(handle)
        control = false
        assert(saved() == nil)
    end
end
print("edit-mode-boxes ok")

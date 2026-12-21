-- Run from the addon root: lua tests/loot-roll-mover.lua
-- Loot roll frames: a post-hook on GroupLootContainer_Update re-stacks the rolls on our
-- mover, which sits on the saved spot. Moving it is tests/edit-mode-boxes.lua's.
local printed = {}
ScarletUI = { db = { global = {} }, Print = function(_, msg) printed[#printed + 1] = msg end }
local Frame
dofile("Modules/FrameTweaks.lua")

Frame = function()
    local f = { scripts = {}, points = {} }
    function f:ClearAllPoints() self.points = {} end
    function f:SetPoint(...)
        self.points[#self.points + 1] = { ... }
        -- Geometry, for the one anchor the tests read back: bottom center on UIParent's.
        local point, rel, relPoint, x, y = ...
        if point == "BOTTOM" and rel == UIParent and relPoint == "BOTTOM" then self.cx, self.bottom = 960 + x, y end
    end
    function f:GetCenter() return self.cx end
    function f:GetBottom() return self.bottom end
    function f:SetClampedToScreen(on) self.clamped = on end
    function f:SetSize(w, h) self.w, self.h = w, h end
    function f:GetSize() return self.w, self.h end
    function f:GetWidth() return self.w end
    function f:GetHeight() return self.h end
    function f:GetPoint() return unpack(self.points[1], 1, 5) end
    -- Like the client: a mouse handler turns the mouse on (SetScript implies EnableMouse(true)).
    local mouseScripts = { OnEnter = true, OnLeave = true, OnMouseDown = true, OnMouseUp = true }
    function f:SetScript(name, fn)
        self.scripts[name] = fn
        if fn and mouseScripts[name] then self.mouse = true end
    end
    function f:RegisterEvent(event) self.events = rawget(self, "events") or {}; self.events[event] = true end
    function f:EnableMouse(on) self.mouse = on end
    return setmetatable(f, { __index = function() return function() end end })
end
UIParent = Frame()
UIParent.cx, UIParent.bottom, UIParent.w, UIParent.h = 960, 0, 1920, 1080
CreateFrame = function(_, name)
    local f = Frame()
    if name then _G[name] = f end
    return f
end
local hooks = {}
hooksecurefunc = function(name, fn) hooks[name] = fn end

-- A client without the container builds nothing, and the command says so.
ScarletUI:SetupLootRollMover()
ScarletUI:ToggleLootRollMover()
assert(#printed == 1 and not ScarletUILootRollMover and not hooks.GroupLootContainer_Update)

local roll1, roll3 = Frame(), Frame()
roll1.rollID, roll3.rollID = 1, 3
GroupLootContainer = Frame()
GroupLootContainer.reservedSize, GroupLootContainer.maxIndex = 100, 3
GroupLootContainer.rollFrames = { roll1, nil, roll3 }
GroupLootContainer.GetWidth = function() return 256 end
GroupLootContainer.GetBottom = function() return nil end
-- Blizzard's stacking (the same on every client), then the post-hook.
function GroupLootContainer_Update(self)
    for i = 1, self.maxIndex do
        local f = self.rollFrames[i]
        if f then f:ClearAllPoints(); f:SetPoint("CENTER", self, "BOTTOM", 0, self.reservedSize * (i - 0.5)) end
    end
    hooks.GroupLootContainer_Update(self)
end
local function On(frame, anchor, y)
    local p = frame.points
    return #p == 1 and p[1][1] == "CENTER" and p[1][2] == anchor and p[1][3] == "BOTTOM" and p[1][5] == y
end

ScarletUI:SetupLootRollMover()
local mover = ScarletUILootRollMover
assert(mover and hooks.GroupLootContainer_Update)
ScarletUI:SetupLootRollMover() -- reruns don't hook twice
assert(mover == ScarletUILootRollMover)

-- Nothing saved: the mover sits at the default x 0, y 825, and the rolls stack on it
-- without Blizzard's empty slot 2. Nothing is written to the saved variables.
GroupLootContainer_Update(GroupLootContainer)
assert(On(roll1, mover, 50) and On(roll3, mover, 150))
local p = mover.points[1]
assert(p[1] == "BOTTOM" and p[2] == UIParent and p[3] == "BOTTOM" and p[4] == 0 and p[5] == 825)
assert(ScarletUI.db.global.lootRollPosition == nil)
-- Nothing on it takes the mouse: it is always shown, over whatever is under it.
assert(not mover.mouse and not mover.scripts.OnEnter and not mover.scripts.OnMouseUp and mover.clamped)

-- A later roll takes Blizzard's empty slot 2 but goes on top; the others stay put.
local roll2 = Frame()
roll2.rollID = 2
local rolls = GroupLootContainer.rollFrames
rolls[2] = roll2
GroupLootContainer_Update(GroupLootContainer)
assert(On(roll1, mover, 50) and On(roll3, mover, 150) and On(roll2, mover, 250))
-- The middle roll closes (Blizzard empties its slot and updates): the third moves up.
rolls[3] = nil
GroupLootContainer_Update(GroupLootContainer)
assert(On(roll1, mover, 50) and On(roll2, mover, 150))
-- A roll closes and Blizzard reuses its frame for a waiting roll in the same update:
-- that is a new roll, so it goes on top.
roll1.rollID = 4
GroupLootContainer_Update(GroupLootContainer)
assert(On(roll2, mover, 50) and On(roll1, mover, 150))
-- ReplaceFrame swaps a bonus roll for its won frame in the same slot: it keeps the spot.
local won = Frame()
won.rollID = false
rolls[2] = won
GroupLootContainer_Update(GroupLootContainer)
assert(On(won, mover, 50) and On(roll1, mover, 150))
-- A frame that left the stack starts over when it comes back.
rolls[2], rolls[3] = nil, roll3
GroupLootContainer_Update(GroupLootContainer)
assert(On(roll1, mover, 50) and On(roll3, mover, 150))

-- Gamepad UI has its own loot frame; leave everything to Blizzard there.
InputUtil = { IsGamepadUIEnabled = function() return true end }
roll1:ClearAllPoints()
hooks.GroupLootContainer_Update(GroupLootContainer)
assert(#roll1.points == 0)
InputUtil = nil

GroupLootContainer_Update(GroupLootContainer)
assert(On(roll1, mover, 50) and On(roll3, mover, 150))

-- A saved spot is restored at login.
ScarletUI.db.global.lootRollPosition = { "TOP", "TOP", 10, -200 }
ScarletUILootRollMover = nil
dofile("Modules/FrameTweaks.lua")
ScarletUI:SetupLootRollMover()
mover = ScarletUILootRollMover
p = mover.points[1]
assert(p[1] == "TOP" and p[2] == UIParent and p[3] == "TOP" and p[4] == 10 and p[5] == -200)
assert(On(roll1, mover, 50))
assert(#printed == 1)

-- A saved x 0, y 825 stays exactly there: set up while UIParent is still short (before the
-- UI scale settles, or a small window), through new rolls, a screen or UI scale change,
-- loading screens (zoning), combat, and a /reload.
local function At825()
    local p = ScarletUILootRollMover.points
    return #p == 1 and p[1][1] == "BOTTOM" and p[1][2] == UIParent and p[1][3] == "BOTTOM"
        and p[1][4] == 0 and p[1][5] == 825
end
for _ = 1, 2 do -- the second pass is the /reload
    ScarletUI.db.global.lootRollPosition = { "BOTTOM", "BOTTOM", 0, 825 }
    UIParent.h = 700
    ScarletUILootRollMover = nil
    dofile("Modules/FrameTweaks.lua")
    ScarletUI:SetupLootRollMover()
    mover = ScarletUILootRollMover
    assert(At825(), "placed as saved, not clamped to the screen of the moment")
    assert(not mover.mouse, "nothing catches the mouse after a reload")
    UIParent.h = 1080
    for _, event in ipairs({ "DISPLAY_SIZE_CHANGED", "UI_SCALE_CHANGED", "PLAYER_ENTERING_WORLD" }) do
        assert(mover.events[event], event)
        mover.points = { { "TOPLEFT", UIParent, "TOPLEFT", 3, -4 } } -- something else moved it
        mover.scripts.OnEvent(mover, event)
        assert(At825(), event)
    end
    GroupLootContainer_Update(GroupLootContainer)
    assert(At825() and On(roll1, mover, 50))
end
print("loot-roll-mover ok")

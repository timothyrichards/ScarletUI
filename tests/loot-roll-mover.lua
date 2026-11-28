-- Run from the addon root: lua tests/loot-roll-mover.lua
-- Loot roll frames: a post-hook on GroupLootContainer_Update re-stacks the rolls on our mover.
local printed = {}
ScarletUI = { db = { global = {} }, Print = function(_, msg) printed[#printed + 1] = msg end }
dofile("Modules/FrameTweaks.lua")

local function Frame()
    local f = { scripts = {}, points = {} }
    function f:ClearAllPoints() self.points = {} end
    function f:SetPoint(...) self.points[#self.points + 1] = { ... } end
    function f:GetPoint() return unpack(self.points[1], 1, 5) end
    function f:SetScript(name, fn) self.scripts[name] = fn end
    function f:SetShown(on) self.shown = on end
    function f:Hide() self.shown = false end
    function f:EnableMouse(on) self.mouse = on end
    function f:CreateTexture() return Frame() end
    function f:CreateFontString() return Frame() end
    function f:StopMovingOrSizing() self.points = { { "BOTTOMLEFT", UIParent, "BOTTOMLEFT", 500, 600 } } end
    return setmetatable(f, { __index = function() return function() end end })
end
UIParent = Frame()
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

-- Nothing saved: the rolls keep Blizzard's anchor, without its empty slot 2, and the
-- mover waits at a fallback spot.
GroupLootContainer_Update(GroupLootContainer)
assert(On(roll1, GroupLootContainer, 50) and On(roll3, GroupLootContainer, 150))
assert(mover.points[1][2] == UIParent and not mover.box.shown and not mover.mouse)

-- Unlocked, the placeholder shows; a drag saves the spot and the rolls stack upward from it.
ScarletUI:ToggleLootRollMover()
assert(mover.box.shown and mover.mouse)
mover.scripts.OnDragStop(mover)
local pos = ScarletUI.db.global.lootRollPosition
assert(pos[1] == "BOTTOMLEFT" and pos[2] == "BOTTOMLEFT" and pos[3] == 500 and pos[4] == 600)
assert(On(roll1, mover, 50) and On(roll3, mover, 150))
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

-- Right-click locks it.
mover.scripts.OnMouseUp(mover, "RightButton")
assert(not mover.box.shown and not mover.mouse)

-- Gamepad UI has its own loot frame; leave everything to Blizzard there.
InputUtil = { IsGamepadUIEnabled = function() return true end }
roll1:ClearAllPoints()
hooks.GroupLootContainer_Update(GroupLootContainer)
assert(#roll1.points == 0)
InputUtil = nil

-- Reset: the rolls go back to the container and stay there.
GroupLootContainer.GetBottom = function() return 120 end
ScarletUI:ResetLootRollPosition()
assert(ScarletUI.db.global.lootRollPosition == nil)
assert(On(roll1, GroupLootContainer, 50) and On(roll3, GroupLootContainer, 150))
assert(mover.points[1][2] == GroupLootContainer, "the placeholder starts where Blizzard puts the rolls")
rolls[2] = roll2
GroupLootContainer_Update(GroupLootContainer)
assert(On(roll3, GroupLootContainer, 150) and On(roll2, GroupLootContainer, 250))

-- A saved spot is restored at login.
ScarletUI.db.global.lootRollPosition = { "TOP", "TOP", 10, -200 }
ScarletUILootRollMover = nil
dofile("Modules/FrameTweaks.lua")
ScarletUI:SetupLootRollMover()
mover = ScarletUILootRollMover
local p = mover.points[1]
assert(p[1] == "TOP" and p[2] == UIParent and p[3] == "TOP" and p[4] == 10 and p[5] == -200)
assert(On(roll1, mover, 50))
assert(#printed == 1)
print("loot-roll-mover ok")

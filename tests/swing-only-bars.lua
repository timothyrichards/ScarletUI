-- Run from the addon root: lua tests/swing-only-bars.lua
-- Main-hand, off-hand and ranged swing timers show only while their swing runs.
ScarletUI = { db = { global = { swingOnlyWhileSwinging = true } } }
dofile("Modules/FrameTweaks.lua")

local function Region() return { alpha = 1, SetAlpha = function(t, a) t.alpha = a end } end
-- A stand-in for Blizzard's SwingTimerMixin: the parts that set these alphas.
local function Timer()
    local t = { Background = Region(), Border = Region(), StatusBar = Region(), shown = true, point = "kept" }
    function t:ApplyRangePresentation()
        local a = self.isOutOfRange and not self.swingDuration and 0.4 or 1
        self.Background:SetAlpha(a)
        self.Border:SetAlpha(a)
        self.StatusBar:SetAlpha(a)
    end
    function t:ResetSwingTimer(d) self.swingDuration = d; self:ApplyRangePresentation() end
    function t:ClearSwingTimer() self.swingDuration = nil; self:ApplyRangePresentation() end
    function t:SetIsInEditMode(on) self.isInEditMode = on; self:ApplyRangePresentation() end
    return t
end
hooksecurefunc = function(t, name, post)
    local orig = t[name]
    t[name] = function(...) orig(...); post(...) end
end
local function Hidden(t) return t.Background.alpha == 0 and t.Border.alpha == 0 and t.StatusBar.alpha == 0 end
local function Full(t) return t.Background.alpha == 1 and t.Border.alpha == 1 and t.StatusBar.alpha == 1 end

-- No swing timers on this client: nothing hooked, the options stay hidden.
ScarletUI:SetupSwingOnlyBars()
assert(ScarletUI.UpdateSwingOnlyBars == nil)

SwingTimerMainHandFrame, SwingTimerOffHandFrame, SwingTimerRangedFrame = Timer(), Timer(), Timer()
local main, off, ranged = SwingTimerMainHandFrame, SwingTimerOffHandFrame, SwingTimerRangedFrame
ScarletUI:SetupSwingOnlyBars()
assert(Hidden(main) and Hidden(off) and Hidden(ranged)) -- idle at login

-- A main-hand swing shows its bar alone, and the bar goes when the swing ends.
main:ResetSwingTimer(2.6)
assert(Full(main) and Hidden(off) and Hidden(ranged))
main:ClearSwingTimer()
assert(Hidden(main))

-- The off-hand swing shows its bar, and the bar goes when the swing ends.
off:ResetSwingTimer(1.4)
assert(Full(off) and Hidden(ranged) and Hidden(main))
off:ClearSwingTimer()
assert(Hidden(off))
-- A throw shows the ranged bar until its timer runs out.
ranged:ResetSwingTimer(2.1)
assert(Full(ranged) and Hidden(off))
ranged.isOutOfRange = true
ranged:ApplyRangePresentation() -- a range change mid-swing keeps it up
assert(Full(ranged))
ranged:ClearSwingTimer()
assert(Hidden(ranged))
ranged.isOutOfRange = false

-- Only alpha changes: the frames stay shown where they were, so nothing reflows.
for _, t in ipairs({ main, off, ranged }) do assert(t.shown and t.point == "kept") end

-- Edit Mode shows the bars to place them, and they go again on leaving.
for _, t in ipairs({ main, off, ranged }) do t:SetIsInEditMode(true) end
assert(Full(main) and Full(off) and Full(ranged))
for _, t in ipairs({ main, off, ranged }) do t:SetIsInEditMode(false) end
assert(Hidden(main) and Hidden(off) and Hidden(ranged))

-- One switch for all three bars: turning it off brings them straight back.
ScarletUI.db.global.swingOnlyWhileSwinging = false
ScarletUI.UpdateSwingOnlyBars()
assert(Full(main) and Full(off) and Full(ranged), "off shows every bar")
main:ResetSwingTimer(2.6)
main:ClearSwingTimer() -- off, the bars stay up between swings
assert(Full(main))
ScarletUI.db.global.swingOnlyWhileSwinging = true
ScarletUI.UpdateSwingOnlyBars()
assert(Hidden(main) and Hidden(off) and Hidden(ranged), "on hides every idle bar")

-- Setup reruns (after a reset) don't hook twice.
local apply = off.ApplyRangePresentation
ScarletUI:SetupSwingOnlyBars()
assert(off.ApplyRangePresentation == apply)

-- The default is on; the original UI leaves Blizzard's bars alone.
LibStub = function() return {} end
dofile("Modules/Database.lua")
assert(ScarletUI.defaults.global.swingOnlyWhileSwinging == true)
assert(ScarletUI.originalUIDefaults.global.swingOnlyWhileSwinging == false)

-- The three old switches carry over: { main hand, off hand, ranged } -> the one
-- switch. AceDB saved only the ones turned off (nil: on). Mixed goes with two of three.
local KEYS = { "swingMainHandOnlyWhileSwinging", "swingOffHandOnlyWhileSwinging", "swingRangedOnlyWhileSwinging" }
for _, case in ipairs({ { nil, nil, nil, true }, { false, false, false, false }, { false, nil, nil, true },
    { nil, false, nil, true }, { nil, nil, false, true }, { false, false, nil, false }, { false, nil, false, false },
    { nil, false, false, false } }) do
    local global = { swingOnlyWhileSwinging = true }
    for i, key in ipairs(KEYS) do global[key] = case[i] end
    ScarletUI:MigrateSwingSwitches(global)
    assert(global.swingOnlyWhileSwinging == case[4], "old switches carried over wrong")
    for _, key in ipairs(KEYS) do assert(global[key] == nil, key .. " left behind") end
    ScarletUI:MigrateSwingSwitches(global) -- the next login changes nothing
    assert(global.swingOnlyWhileSwinging == case[4], "carried over twice")
end

SwingTimerMainHandFrame, SwingTimerOffHandFrame, SwingTimerRangedFrame, hooksecurefunc, LibStub = nil, nil, nil, nil, nil
print("PASS: main-hand, off-hand and ranged swing timers show only while swinging, stay in place, show in Edit Mode, one switch, old switches carried over")

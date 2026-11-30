-- Run from the addon root: lua tests/swing-only-bars.lua
-- Off-hand and ranged swing timers show only while their swing runs; main hand is untouched.
ScarletUI = { db = { global = { swingOffHandOnlyWhileSwinging = true, swingRangedOnlyWhileSwinging = true } } }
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
assert(Hidden(off) and Hidden(ranged) and Full(main)) -- idle at login; main hand as Blizzard has it
main:ClearSwingTimer()
assert(Full(main))

-- The off-hand swing shows its bar, and the bar goes when the swing ends.
off:ResetSwingTimer(1.4)
assert(Full(off) and Hidden(ranged))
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
assert(off.shown and ranged.shown and off.point == "kept" and ranged.point == "kept")

-- Edit Mode shows both bars to place them, and they go again on leaving.
off:SetIsInEditMode(true)
ranged:SetIsInEditMode(true)
assert(Full(off) and Full(ranged))
off:SetIsInEditMode(false)
ranged:SetIsInEditMode(false)
assert(Hidden(off) and Hidden(ranged))

-- Each bar has its own switch, and turning one off brings its bar straight back.
ScarletUI.db.global.swingOffHandOnlyWhileSwinging = false
ScarletUI.UpdateSwingOnlyBars()
assert(Full(off) and Hidden(ranged))
ScarletUI.db.global.swingOffHandOnlyWhileSwinging = true
ScarletUI.UpdateSwingOnlyBars()
assert(Hidden(off))

-- Setup reruns (after a reset) don't hook twice.
local apply = off.ApplyRangePresentation
ScarletUI:SetupSwingOnlyBars()
assert(off.ApplyRangePresentation == apply)

-- The defaults turn both on; the original UI leaves Blizzard's bars alone.
LibStub = function() return {} end
dofile("Modules/Database.lua")
assert(ScarletUI.defaults.global.swingOffHandOnlyWhileSwinging and ScarletUI.defaults.global.swingRangedOnlyWhileSwinging)
assert(ScarletUI.originalUIDefaults.global.swingOffHandOnlyWhileSwinging == false)
assert(ScarletUI.originalUIDefaults.global.swingRangedOnlyWhileSwinging == false)

SwingTimerMainHandFrame, SwingTimerOffHandFrame, SwingTimerRangedFrame, hooksecurefunc, LibStub = nil, nil, nil, nil, nil
print("PASS: off-hand and ranged swing timers show only while swinging, stay in place, show in Edit Mode, per-bar toggles")

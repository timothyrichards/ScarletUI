-- Run from the addon root: lua tests/hunter-dead-zone.lua
-- Hunter dead zone: the range readings that make it, and the overlay on the ranged swing timer.
ScarletUI = { db = { global = { hunterDeadZone = true } } }
local SECRET = {}
issecretvalue = function(v) return v == SECRET end -- FrameTweaks reads it at load
dofile("Modules/FrameTweaks.lua")

local hostile, dead, swingMelee, raptor, shot, close
local asked = {}
UnitCanAttack = function() return hostile end
UnitIsDeadOrGhost = function() return dead end
C_SwingTimer = { IsTargetWithinSwingRange = function(swingType)
    assert(swingType == 0)
    return swingMelee
end }
C_Spell = {
    GetSpellName = function(id) return id == 2973 and "Raptor Strike" or nil end,
    IsSpellInRange = function(spell, unit)
        assert(unit == "target")
        if spell == 75 then return shot end
        assert(spell == "Raptor Strike")
        return raptor
    end,
}
-- Forever runs Retail's interact table, where index 2 (trade) is 8 yd from the
-- target's centre and misses the dead zone; index 4 (follow, 28 yd) covers it.
CheckInteractDistance = function(unit, index)
    assert(unit == "target" and index == 4, "dead zone needs the 28 yd follow distance")
    asked.close = true
    return close
end
-- Defaults to the dead zone; each case then changes what it tests.
local function Reset()
    hostile, dead, swingMelee, raptor, shot, close = true, false, false, nil, false, true
    asked.close = nil
end
local Zone = ScarletUI.TargetRangeZone

Reset()
assert(Zone() == "DEAD")                                         -- 5-8 yd
Reset() shot = true assert(Zone() == "RANGED")                   -- 8-35 yd
assert(not asked.close)                                          -- no distance check needed
Reset() swingMelee = true assert(Zone() == "MELEE")              -- in melee
assert(not asked.close)
Reset() close = false assert(Zone() == nil)                      -- past 35 yd
Reset() hostile = false assert(Zone() == nil)                    -- friendly or no target
Reset() hostile = nil assert(Zone() == nil)
Reset() dead = true assert(Zone() == nil)
Reset() dead = true shot = true assert(Zone() == nil)
Reset() dead = true swingMelee = true assert(Zone() == nil)
-- Unknown or secret readings never count as in or out of range.
Reset() shot = nil assert(Zone() == nil)                         -- no ranged weapon
Reset() shot = nil swingMelee = true assert(Zone() == "MELEE")
Reset() shot = SECRET assert(Zone() == nil)
Reset() swingMelee = SECRET raptor = SECRET assert(Zone() == nil)
Reset() swingMelee = SECRET raptor = SECRET shot = true assert(Zone() == "RANGED")
Reset() close = SECRET assert(Zone() == nil)
Reset() hostile = SECRET assert(Zone() == nil)
-- Without a melee weapon the swing check is nil; Raptor Strike's range stands in.
Reset() swingMelee = nil raptor = false assert(Zone() == "DEAD")
Reset() swingMelee = nil raptor = true assert(Zone() == "MELEE")
Reset() swingMelee = nil raptor = nil assert(Zone() == nil)
C_SwingTimer = nil
Reset() raptor = false assert(Zone() == "DEAD")
Reset() raptor = true assert(Zone() == "MELEE")
C_SwingTimer = {} -- without the swing range check, too
Reset() raptor = false assert(Zone() == "DEAD")
C_SwingTimer = { IsTargetWithinSwingRange = function() return swingMelee end }

-- The overlay: hunters only, polled only with a hostile target, follows the toggle.
local function Region()
    local r = {}
    function r.SetAllPoints() end
    function r.SetPoint() end
    function r.SetColorTexture(_, red, green, blue, alpha) r.color = { red, green, blue, alpha } end
    function r.SetText(_, text) r.text = text end
    return r
end
local overlay, poll
local frames = {}
CreateFrame = function(_, _, parent)
    local f = Region()
    f.parent, f.scripts, f.shown = parent, {}, true
    function f.Show() f.shown = true end
    function f.Hide() f.shown = false end
    function f.SetShown(_, on) f.shown = on and true or false end
    function f.SetFrameLevel(_, level) f.level = level end
    function f.CreateTexture() f.tint = Region() return f.tint end
    function f.CreateFontString() f.label = Region() return f.label end
    function f.RegisterEvent() end
    function f.RegisterUnitEvent() end
    function f.SetScript(_, name, fn) f.scripts[name] = fn end
    frames[#frames + 1] = f
    return f
end
local bar = { GetFrameLevel = function() return 3 end }
SwingTimerRangedFrame = { StatusBar = bar }
UnitClass = function() return "Mage", "MAGE" end
ScarletUI:SetupHunterDeadZone()
assert(ScarletUI.hunterDeadZoneOverlay == nil and #frames == 0)

UnitClass = function() return "Hunter", "HUNTER" end
Reset() hostile = false
ScarletUI:SetupHunterDeadZone()
overlay, poll = frames[1], frames[2]
assert(overlay == ScarletUI.hunterDeadZoneOverlay and overlay.parent == SwingTimerRangedFrame)
assert(overlay.level > 3)
assert(not overlay.shown and poll.scripts.OnUpdate == nil)       -- no target: no polling
-- Each zone: its label and tint, all at the same strength.
local function Shows(text, red, green, blue)
    local c = overlay.tint.color
    return overlay.shown and overlay.label.text == text
        and c[1] == red and c[2] == green and c[3] == blue and c[4] == 0.55
end

-- A target kept through a /reload or login: entering the world starts polling.
Reset()
poll.scripts.OnEvent(poll, "PLAYER_ENTERING_WORLD")
assert(Shows("Dead zone", 1, 0.1, 0.1) and poll.scripts.OnUpdate)
Reset() hostile = false
poll.scripts.OnEvent(poll, "PLAYER_TARGET_CHANGED")
assert(not overlay.shown and poll.scripts.OnUpdate == nil)

Reset()
poll.scripts.OnEvent(poll, "PLAYER_TARGET_CHANGED")
assert(Shows("Dead zone", 1, 0.1, 0.1) and poll.scripts.OnUpdate) -- checked at once, then polled
Reset() shot = true
poll.scripts.OnUpdate(poll, 0.05)
assert(Shows("Dead zone", 1, 0.1, 0.1))                          -- throttled
poll.scripts.OnUpdate(poll, 0.06)
assert(Shows("Ranged", 0.1, 0.9, 0.1))                           -- stepped out to range
Reset() swingMelee = true
poll.scripts.OnUpdate(poll, 0.1)
assert(Shows("Melee", 0.2, 0.4, 1))                              -- stepped into melee
Reset() close = false
poll.scripts.OnUpdate(poll, 0.1)
assert(not overlay.shown)                                        -- past 35 yd
Reset() dead = true
poll.scripts.OnUpdate(poll, 0.1)
assert(not overlay.shown)                                        -- target died
Reset()
poll.scripts.OnUpdate(poll, 0.1)
assert(Shows("Dead zone", 1, 0.1, 0.1))

ScarletUI.db.global.hunterDeadZone = false
ScarletUI.UpdateHunterDeadZone()
assert(not overlay.shown and poll.scripts.OnUpdate == nil)
ScarletUI.db.global.hunterDeadZone = true
ScarletUI.UpdateHunterDeadZone()
assert(overlay.shown)

Reset() hostile = false
poll.scripts.OnEvent(poll, "UNIT_FACTION", "target")
assert(not overlay.shown and poll.scripts.OnUpdate == nil)

-- If Forever blocks the distance check in combat, it stops asking then, not out of combat.
local fighting = false
InCombatLockdown = function() return fighting end
poll.scripts.OnEvent(poll, "ADDON_ACTION_BLOCKED", "OtherAddon", "CheckInteractDistance()")
poll.scripts.OnEvent(poll, "ADDON_ACTION_BLOCKED", "ScarletUI", "CastSpellByName()")
fighting = true
Reset() assert(Zone() == "DEAD" and asked.close)
assert(poll.scripts.OnUpdate == nil) -- blocked-action events don't start polling
poll.scripts.OnEvent(poll, "ADDON_ACTION_BLOCKED", "ScarletUI", "CheckInteractDistance()")
Reset() assert(Zone() == nil and not asked.close)
Reset() shot = true assert(Zone() == "RANGED")                   -- other zones still show
Reset() swingMelee = true assert(Zone() == "MELEE")
fighting = false
Reset() assert(Zone() == "DEAD" and asked.close)

-- Set up once.
ScarletUI:SetupHunterDeadZone()
assert(#frames == 2)

SwingTimerRangedFrame, C_SwingTimer, C_Spell, CheckInteractDistance, issecretvalue = nil, nil, nil, nil, nil
UnitCanAttack, UnitIsDeadOrGhost, InCombatLockdown = nil, nil, nil
print("PASS: hunter range zones (melee, dead zone, ranged), 28 yd distance, login/reload, secret and unknown values, Raptor Strike fallback, blocked distance checks, overlay polling, toggle, and hunters only")

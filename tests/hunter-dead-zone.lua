-- Run from the addon root: lua tests/hunter-dead-zone.lua
-- Hunter range zones: the readings that make each zone, and the strip and label that
-- show it around the ranged swing timer without covering any swing bar.
local mock = dofile("tests/mock.lua")
local SECRET = mock.SECRET
ScarletUI = { db = { global = { hunterDeadZone = true } } }
dofile("Modules/FrameTweaks.lua")

-- The client, by distance to the target. What each call answers on Forever was measured
-- in game by two other addons (JustAC, November 2026; Tweaks Forever, December 2026):
-- Raptor Strike, a next-swing attack, reads in range at any distance; the main hand's
-- swing range is nil for addons; Wing Clip and 5 yd items read true only in melee.
local yards, hostile, dead, wingClipKnown, itemLoaded, bow
local override, asked = {}, {}
local function Answer(name, value)
    asked[name] = true
    if override[name] ~= nil then
        if override[name] == "nil" then return nil end
        return override[name]
    end
    return value
end
UnitCanAttack = function() return hostile end
UnitIsDeadOrGhost = function() return dead end
C_SwingTimer = { IsTargetWithinSwingRange = function() return Answer("swing", nil) end }
C_Spell = {
    GetSpellName = function(id) return ({ [2973] = "Raptor Strike", [2974] = "Wing Clip" })[id] end,
    IsSpellInRange = function(spell, unit)
        assert(unit == "target")
        if spell == 75 then
            local inRange = nil
            if bow then inRange = yards >= 8 and yards <= 35 end
            return Answer("shot", inRange)
        elseif spell == "Raptor Strike" then return Answer("raptor", true)
        end
        assert(spell == "Wing Clip", "a range check nobody measured: " .. tostring(spell))
        local inRange = nil
        if wingClipKnown then inRange = yards <= 5 end
        return Answer("wingClip", inRange)
    end,
}
local requested
C_Item = {
    RequestLoadItemDataByID = function(id) requested = id end,
    IsItemInRange = function(id, unit)
        assert(id == 8149 and unit == "target")
        local inRange = nil
        if itemLoaded then inRange = yards <= 5 end
        return Answer("item", inRange)
    end,
}
-- Forever runs Retail's interact table, where index 2 (trade) is 8 yd from the
-- target's centre and misses the dead zone; index 4 (follow, 28 yd) covers it.
CheckInteractDistance = function(unit, index)
    assert(unit == "target" and index == 4, "dead zone needs the 28 yd follow distance")
    return Answer("follow", yards <= 28)
end
local function At(distance, overrides)
    yards, hostile, dead, wingClipKnown, itemLoaded, bow = distance, true, false, false, true, true
    override, asked = overrides or {}, {}
end
local Zone = ScarletUI.TargetRangeZone

-- The owner's screenshot (2026-12-21): a level 11 hunter, too low for Wing Clip, with a
-- boar at bow range. Neither false melee reading may beat Auto Shot being in range.
At(25) assert(Zone() == "RANGED", "bow range reads melee (Raptor Strike)")
At(25, { swing = true }) assert(Zone() == "RANGED", "bow range reads melee (swing range)")
At(25, { swing = true, wingClip = true, item = true }) assert(Zone() == "RANGED", "bow range loses to a melee reading")

-- Each zone, before and after Wing Clip, whatever the untrusted checks say.
for _, known in ipairs({ false, true }) do
    for _, swing in ipairs({ "nil", true, false, SECRET }) do
        for distance, zone in pairs({ [0] = "MELEE", [5] = "MELEE", [6] = "DEAD", [7.9] = "DEAD",
            [8] = "RANGED", [20] = "RANGED", [35] = "RANGED", [36] = "none", [60] = "none" }) do
            At(distance, { swing = swing })
            wingClipKnown = known
            local shown = Zone() or "none"
            assert(shown == zone, distance .. " yd: " .. shown .. ", not " .. zone)
        end
    end
end
At(20) Zone() assert(not asked.follow and not asked.item)         -- in shooting range nothing else is asked
At(3) wingClipKnown = true Zone() assert(not asked.item)          -- the item only stands in for Wing Clip

-- No living hostile target, no zone.
for _, distance in ipairs({ 3, 6, 20 }) do
    At(distance) hostile = false assert(Zone() == nil)
    At(distance) hostile = nil assert(Zone() == nil)
    At(distance) hostile = SECRET assert(Zone() == nil)
    At(distance) dead = true assert(Zone() == nil)
end
-- Unknown or secret readings never count as in or out of range.
At(6) bow = false assert(Zone() == nil)                           -- no ranged weapon
At(3) bow = false assert(Zone() == "MELEE")
At(6, { shot = SECRET }) assert(Zone() == nil)
At(6, { item = SECRET }) assert(Zone() == nil)
At(6) itemLoaded = false assert(Zone() == nil)
At(3) itemLoaded = false assert(Zone() == nil)
At(20) itemLoaded = false assert(Zone() == "RANGED")
At(6, { wingClip = SECRET }) wingClipKnown = true assert(Zone() == "DEAD") -- the item still tells
At(6, { follow = SECRET }) assert(Zone() == nil)
C_SwingTimer = nil
At(6) assert(Zone() == "DEAD")
At(3) assert(Zone() == "MELEE")

-- Where things are drawn --------------------------------------------------
-- A small solver: a region's left, bottom, right and top from its anchors, in UIParent's
-- units. Scales multiply down the parents; an anchor's offsets are in the region's own.
local HORIZONTAL, VERTICAL = { LEFT = 0, RIGHT = 1 }, { BOTTOM = 0, TOP = 1 }
local function Fraction(point, sides)
    for side, fraction in pairs(sides) do if point:find(side) then return fraction end end
    return 0.5
end
local function Scale(region)
    return region and (region.isRegion and 1 or region.scale or 1) * Scale(region.parent) or 1
end
local Rect
function Rect(region)
    if region.rect then return unpack(region.rect) end
    if region.allPoints then return Rect(region.allPoints == true and region.parent or region.allPoints) end
    local scale, xs, ys = Scale(region), {}, {}
    for _, anchor in ipairs(region.points) do
        local point, to, toPoint, x, y = unpack(anchor)
        local left, bottom, right, top = Rect(to)
        xs[Fraction(point, HORIZONTAL)] = left + (right - left) * Fraction(toPoint or point, HORIZONTAL) + (x or 0) * scale
        ys[Fraction(point, VERTICAL)] = bottom + (top - bottom) * Fraction(toPoint or point, VERTICAL) + (y or 0) * scale
    end
    local function Span(at, size)
        if at[0] and at[1] then return at[0], at[1] end
        local fraction, value = next(at)
        assert(fraction, "not anchored")
        return value - size * scale * fraction, value + size * scale * (1 - fraction)
    end
    local width = region.text and #region.text * 6 or region.width or 0
    local left, right = Span(xs, width)
    local bottom, top = Span(ys, region.text and 12 or region.height or 0)
    return left, bottom, right, top
end
local function Overlap(a, b)
    local left, bottom, right, top = Rect(a)
    local left2, bottom2, right2, top2 = Rect(b)
    return left < right2 - 0.001 and left2 < right - 0.001 and bottom < top2 - 0.001 and bottom2 < top - 0.001
end

local function Timer(name)
    local timer = CreateFrame("Frame", name, UIParent)
    timer.StatusBar = CreateFrame("StatusBar", nil, timer)
    timer.StatusBar:SetPoint("TOPLEFT", timer, "TOPLEFT", 5, -4)
    timer.StatusBar:SetPoint("BOTTOMRIGHT", timer, "BOTTOMRIGHT", -5, 4)
    return timer
end
local timer = Timer("SwingTimerRangedFrame")
local above = CreateFrame("Frame", nil, UIParent) -- the main hand, off hand or cast bar

-- The overlay: hunters only, polled only with a hostile target, follows the toggle.
UnitClass = function() return "Mage", "MAGE" end
local count = #mock.frames
ScarletUI:SetupHunterDeadZone()
assert(ScarletUI.hunterDeadZoneOverlay == nil and #mock.frames == count)

UnitClass = function() return "Hunter", "HUNTER" end
At(6) hostile = false
ScarletUI:SetupHunterDeadZone()
local overlay = ScarletUI.hunterDeadZoneOverlay
assert(requested == 8149, "the melee item's data was never asked for")
assert(overlay.parent == timer)                                   -- follows its scale, and shows and hides with it
local ours, strip, label, poll = {}, nil, nil, nil
for i = count + 1, #mock.frames do
    local frame = mock.frames[i]
    if frame.events.PLAYER_TARGET_CHANGED then poll = frame else ours[#ours + 1] = frame end
    if frame.kind == "FontString" then label = frame elseif frame.kind == "Texture" then strip = frame end
end
assert(strip and label and poll and #ours == 3, "the overlay, its strip and its label")
assert(not overlay.shown and poll.scripts.OnUpdate == nil)       -- no target: no polling

-- Each zone: its label and colour.
local function Shows(text, red, green, blue)
    local c = strip.color
    return overlay.shown and label.text == text and c[1] == red and c[2] == green and c[3] == blue
end
local function Target() poll.scripts.OnEvent(poll, "PLAYER_TARGET_CHANGED") end

-- Nothing of ours touches the bar's own area, nor the bar stacked right above it, at any
-- size and scale Edit Mode offers. Blizzard's stack: 4 between bars, whatever their scale
-- (Blizzard_SwingTimer.xml's bottomPadding -6 and the container's spacing 10).
-- Our Edit Mode profile: its own gap, in the bar's scale.
function CopyTable(source)
    local copy = {}
    for key, value in pairs(source) do copy[key] = type(value) == "table" and CopyTable(value) or value end
    return copy
end
dofile("Modules/EditModeLayouts.lua")
local function CheckPlacement(width, height, scale, gap, where)
    timer:SetScale(scale)
    timer.rect = { 500, 200, 500 + width * scale, 200 + height * scale }
    above.rect = { 500, timer.rect[4] + gap, timer.rect[3], timer.rect[4] + gap + height * scale }
    for _, distance in ipairs({ 3, 6, 20 }) do
        At(distance)
        Target()
        assert(overlay.shown and #label.text > 0)
        for _, region in ipairs(ours) do
            assert(not Overlap(region, timer), "covers the bar: " .. where)
            assert(not Overlap(region, timer.StatusBar), "covers the bar's fill: " .. where)
            assert(not Overlap(region, above), "covers the bar above: " .. where)
        end
        local left, bottom, right, top = Rect(strip)
        assert(left == timer.rect[1] and right == timer.rect[3] and bottom == timer.rect[4], "not along the top edge: " .. where)
        assert(top - bottom >= 1, "too thin to see: " .. where)
        local labelLeft, labelBottom, _, labelTop = Rect(label)
        assert(labelLeft > timer.rect[3] and labelBottom >= timer.rect[2] and labelTop <= timer.rect[4], "label not beside the bar: " .. where)
    end
end
for _, scale in ipairs({ 0.5, 0.8, 1, 1.5, 2 }) do
    for _, size in ipairs({ { 213, 15 }, { 426, 30 }, { 852, 60 } }) do
        CheckPlacement(size[1], size[2], scale, 4, "Blizzard's stack at scale " .. scale)
        for _, variant in ipairs({ "STANDARD", "COMPACT", "ULTRAWIDE" }) do
            local ranged = ScarletUI:GetEditModeLayoutDefinition(variant).swingTimerRanged
            assert(ranged.relativeTo == "swingTimerMainHand" and ranged.relativePoint == "BOTTOMLEFT")
            CheckPlacement(size[1], size[2], scale, -ranged.y * scale, variant .. " at scale " .. scale)
        end
    end
end

-- A target kept through a /reload or login: entering the world starts polling.
At(6)
poll.scripts.OnEvent(poll, "PLAYER_ENTERING_WORLD")
assert(Shows("Dead zone", 1, 0.1, 0.1) and poll.scripts.OnUpdate)
At(6) hostile = false
Target()
assert(not overlay.shown and poll.scripts.OnUpdate == nil)

At(6)
Target()
assert(Shows("Dead zone", 1, 0.1, 0.1) and poll.scripts.OnUpdate) -- checked at once, then polled
At(20)
poll.scripts.OnUpdate(poll, 0.05)
assert(Shows("Dead zone", 1, 0.1, 0.1))                          -- throttled
poll.scripts.OnUpdate(poll, 0.06)
assert(Shows("Ranged", 0.1, 0.9, 0.1))                           -- stepped out to range
At(3)
poll.scripts.OnUpdate(poll, 0.1)
assert(Shows("Melee", 0.2, 0.4, 1))                              -- stepped into melee
At(40)
poll.scripts.OnUpdate(poll, 0.1)
assert(not overlay.shown)                                        -- past 35 yd
At(3) dead = true
poll.scripts.OnUpdate(poll, 0.1)
assert(not overlay.shown)                                        -- target died
At(6)
poll.scripts.OnUpdate(poll, 0.1)
assert(Shows("Dead zone", 1, 0.1, 0.1))

ScarletUI.db.global.hunterDeadZone = false
ScarletUI.UpdateHunterDeadZone()
assert(not overlay.shown and poll.scripts.OnUpdate == nil)
ScarletUI.db.global.hunterDeadZone = true
ScarletUI.UpdateHunterDeadZone()
assert(overlay.shown)

At(6) hostile = false
poll.scripts.OnEvent(poll, "UNIT_FACTION", "target")
assert(not overlay.shown and poll.scripts.OnUpdate == nil)

-- "Only While Swinging" fades an idle bar's regions, not the frame: the zone still shows.
timer.Background, timer.Border = timer:CreateTexture(), timer:CreateTexture()
timer.ApplyRangePresentation = function() end
ScarletUI.db.global.swingOnlyWhileSwinging = true
local faded = {}
for _, region in ipairs({ timer, timer.Background, timer.Border, timer.StatusBar, overlay, strip, label }) do
    region.SetAlpha = function(self, alpha) faded[self] = alpha end
end
ScarletUI:SetupSwingOnlyBars()
At(20)
Target()
assert(faded[timer.StatusBar] == 0 and faded[timer.Border] == 0 and faded[timer.Background] == 0)
assert(not faded[timer] and not faded[overlay] and not faded[strip] and not faded[label] and Shows("Ranged", 0.1, 0.9, 0.1))
At(20) hostile = false
Target()

-- If Forever blocks a distance check in combat, it stops asking then, not out of combat.
poll.scripts.OnEvent(poll, "ADDON_ACTION_BLOCKED", "OtherAddon", "CheckInteractDistance()")
poll.scripts.OnEvent(poll, "ADDON_ACTION_BLOCKED", "OtherAddon", "IsItemInRange()")
poll.scripts.OnEvent(poll, "ADDON_ACTION_BLOCKED", "ScarletUI", "CastSpellByName()")
mock.combat(true)
At(6) assert(Zone() == "DEAD" and asked.follow and asked.item)
assert(poll.scripts.OnUpdate == nil) -- blocked-action events don't start polling
poll.scripts.OnEvent(poll, "ADDON_ACTION_BLOCKED", "ScarletUI", "CheckInteractDistance()")
At(6) assert(Zone() == nil and not asked.follow and asked.item)
At(20) assert(Zone() == "RANGED")                                 -- other zones still show
At(3) assert(Zone() == "MELEE")
poll.scripts.OnEvent(poll, "ADDON_ACTION_BLOCKED", "ScarletUI", "IsItemInRange()")
At(3) assert(Zone() == nil and not asked.item)
At(3) wingClipKnown = true assert(Zone() == "MELEE")              -- spells are never blocked
At(20) assert(Zone() == "RANGED")
mock.combat(false)
At(6) assert(Zone() == "DEAD" and asked.follow and asked.item)

-- Set up once.
count = #mock.frames
ScarletUI:SetupHunterDeadZone()
assert(#mock.frames == count)

print("PASS: hunter range zones by distance (melee, dead zone, ranged, past 35 yd) with Raptor Strike and the swing check reading true, secret and unknown values, blocked checks in combat, strip and label clear of the bar and the bar above it, idle bar, polling, toggle, and hunters only")

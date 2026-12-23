-- Run from the addon root: lua tests/rested-reminder.lua
-- Login rested XP reminder: which other characters are listed (projected
-- offline rested XP of at least half a level, below the cap), in what order,
-- every one as a row; shown once per login, after combat, in a small window
-- (no chat message) sized to its rows, scrolling past 20; its border's corner
-- pieces never overlap, so the bottom left one stays off the portrait's ring.
local mock = dofile("tests/mock.lua")
RAID_CLASS_COLORS = { MAGE = { r = 0.25, g = 0.78, b = 0.92 } }
UISpecialFrames = {}
local handlers, printed = {}, {}
ScarletUI = {
    Timed = function(_, _, fn) return fn end,
    RegisterEventHandler = function(_, event, fn)
        handlers[event] = handlers[event] or {}
        table.insert(handlers[event], fn)
    end,
    InCombat = function() return InCombatLockdown() end,
    Print = function(_, text) printed[#printed + 1] = text end,
}
dofile("Modules/BankCache.lua")
local BankCache = ScarletUI.BankCache

local H8, NOW = 8 * 3600, 100 * 8 * 3600
-- Saved summaries; xpMax 1000, so rested 500 is 50% of a level.
local function Info(rested, extra)
    local info = { rested = rested, xpMax = 1000, level = 30, class = "WARRIOR", time = NOW, resting = true }
    for k, v in pairs(extra or {}) do info[k] = v end
    return info
end
local cache = {
    ["Me - Realm"] = { realm = "Realm" }, -- the current character
    ["Full - Realm"] = { realm = "Realm" },
    ["Mage - Realm"] = { realm = "Realm" },
    ["Grown - Realm"] = { realm = "Realm" },
    ["Little - Realm"] = { realm = "Realm" },
    ["Capped - Realm"] = { realm = "Realm" },
    ["Away - Other"] = { realm = "Other" },
    ["Old - Realm"] = { realm = "Realm" },
}
local summaries = {
    ["Me - Realm"] = Info(1500),
    ["Full - Realm"] = Info(1800, { wellRested = 5 }), -- 5/5 Well Rested: capped at 180%
    ["Mage - Realm"] = Info(1500, { wellRested = 5, class = "MAGE", level = 12 }), -- 150% of 180%: not full
    ["Grown - Realm"] = Info(400, { time = NOW - 2 * H8 }), -- 40% saved, 50% now (5% per 8 hours resting)
    ["Little - Realm"] = Info(490), -- 49%: below half a level
    ["Capped - Realm"] = Info(1500, { maxLevel = true }),
    ["Away - Other"] = Info(1000),
    ["Old - Realm"] = { rested = 900, time = NOW }, -- saved before xpMax was: no level size
}
for key, info in pairs(summaries) do info.realm = cache[key].realm end
local characters = BankCache.Characters(nil, "Realm", "Me - Realm", summaries, true)

local lines = BankCache.RestedLines(characters, "Me - Realm", "Realm", NOW)
assert(#lines == 4, #lines)
assert(lines[1] == "Full, level 30: 180% of a level (full)", lines[1])
assert(lines[2] == "|cff3fc6eaMage|r, level 12: 150% of a level", lines[2])
assert(lines[3] == "Away (Other), level 30: 100% of a level", lines[3])
assert(lines[4] == "Grown, level 30: 50% of a level", lines[4])

-- Every one listed, no "+N more"; ties by name.
for i = 1, 4 do summaries["Extra" .. i .. " - Realm"] = Info(700, { realm = "Realm" }) end
characters = BankCache.Characters(nil, "Realm", "Me - Realm", summaries, true)
lines = BankCache.RestedLines(characters, "Me - Realm", "Realm", NOW)
assert(#lines == 8 and lines[4] == "Extra1, level 30: 70% of a level" and lines[7] == "Extra4, level 30: 70% of a level" and lines[8] == "Grown, level 30: 50% of a level", lines[8])

-- Nobody qualifies: nothing.
assert(#BankCache.RestedLines({}, "Me - Realm", "Realm", NOW) == 0)

-- Shown once per login, 3 seconds after the loading screen; not on /reload;
-- in combat it waits for combat to end; the setting turns it off.
time = function() return NOW end
local settings = { enabled = true, restedReminder = true }
ScarletUI.db = {
    global = { bankCacheModule = settings, characterCache = summaries },
    keys = { char = "Me - Realm", realm = "Realm" },
    RegisterCallback = function() end,
}
-- SetupBankCache's snapshot and tooltip hooks, faked out.
ScarletUI.ScheduleCharacterSnapshot = function() end
TooltipDataProcessor = { AddTooltipPostCall = function() end }
Enum = { TooltipDataType = { Item = 0 } }
ScarletUI:SetupBankCache()
local function Fire(event, ...)
    for _, fn in ipairs(handlers[event] or {}) do fn(event, ...) end
end
-- The window's shown rows, top to bottom, the window, and its scroll frame;
-- nil when hidden. The rows sit in the scroll frame's child.
local function Window()
    local window
    for _, f in ipairs(mock.frames) do
        if f.name == "ScarletUIRested" then window = f end
    end
    if not (window and window.shown) then return end
    local scroll
    for _, f in ipairs(mock.frames) do
        if f.kind == "ScrollFrame" and f.parent == window then scroll = f end
    end
    local rows = {}
    for _, r in ipairs(mock.frames) do
        if r.isRegion and r.parent == scroll.scrollChild and r.shown then rows[#rows + 1] = r.text end
    end
    return rows, window, scroll
end
Fire("PLAYER_ENTERING_WORLD", false, true) -- /reload
mock.wait(5)
assert(not Window())
Fire("PLAYER_ENTERING_WORLD", true, false)
mock.combat(true)
mock.wait(5)
assert(not Window())
mock.combat(false)
Fire("PLAYER_REGEN_ENABLED")
local rows, window, scroll = Window()
assert(rows and #rows == 8 and rows[1] == "Full, level 30: 180% of a level (full)" and rows[8] == "Grown, level 30: 50% of a level", rows and rows[1])
assert(window.strata == "HIGH" and window.template == "PortraitFrameTemplate" and not window.secure)
assert(UISpecialFrames[1] == "ScarletUIRested") -- Escape closes it
-- Sized to its rows: the widest plus the portrait and margins.
local widest = 0
for _, row in ipairs(rows) do widest = math.max(widest, #row * mock.charWidth) end
assert(window.width == 72 + widest + 20 and window.height == 34 + 8 * 16 + 14, window.width .. "x" .. window.height)
assert(scroll.height == 8 * 16 and scroll.scrollChild.height == 8 * 16) -- no scrolling
window:Hide()
Fire("PLAYER_REGEN_ENABLED") -- only once
assert(not Window())
assert(#printed == 0) -- no chat message
-- Past 20 rows the window stops growing and the rows scroll inside it.
for i = 5, 20 do summaries["Extra" .. i .. " - Realm"] = Info(700, { realm = "Realm" }) end
ScarletUI:ShowRestedReminder()
rows, window, scroll = Window()
assert(rows and #rows == 24, rows and #rows)
assert(window.height == 34 + 20 * 16 + 14, window.height)
assert(scroll.height == 20 * 16 and scroll.scrollChild.height == 24 * 16)
widest = 0
for _, row in ipairs(rows) do widest = math.max(widest, #row * mock.charWidth) end
assert(window.width == 72 + widest + 20 + 24, window.width) -- room for the bar
window:Hide()
settings.restedReminder = false
Fire("PLAYER_ENTERING_WORLD", true, false)
mock.wait(5)
assert(not Window())

-- The border at every list length. PortraitFrameTemplate's corner pieces as
-- each client sizes and places them: heights from the UiTextureAtlasMember
-- table (wago.tools, Forever 1.60.1.71619, Retail 12.1.7.71586; "-2x" art is
-- half size), y offsets from NineSliceLayouts.lua and Forever's
-- NineSliceLayoutOverrides.lua.
local RING_BOTTOM = 56 -- the ring's lower edge in both arts (52) and its shadow, below the window's top
settings.restedReminder = true
for client, art in pairs({
    Forever = { top = 95, bottom = 100, topY = 16, bottomY = -8 },
    Retail = { top = 75, bottom = 32, topY = 16, bottomY = -3 },
}) do
    mock.templates.PortraitFrameTemplate = function(f)
        local nine = mock.Frame("Frame", nil, f)
        f.NineSlice = nine
        for _, name in ipairs({ "TopLeft", "TopRight", "BottomLeft", "BottomRight" }) do
            local piece, isTop = nine:CreateTexture(nil, "OVERLAY"), name:find("Top")
            piece:SetHeight(isTop and art.top or art.bottom)
            piece:SetPoint(name:upper(), nine, name:upper(), 0, isTop and art.topY or art.bottomY)
            piece.coords = { 0, 1, 0, 1 }
            piece.SetTexCoord = function(self, ...) self.coords = { ... } end
            nine[name .. "Corner"] = piece
        end
    end
    dofile("Modules/BankCache.lua") -- a fresh window
    -- Long, then short, then long again: the cut follows the list both ways.
    for _, count in ipairs({ 20, 1, 2, 3, 4, 5, 6, 7, 8, 9, 20 }) do
        local some = {}
        for i = 1, count do some["Extra" .. i .. " - Realm"] = Info(700, { realm = "Realm" }) end
        ScarletUI.db.global.characterCache = some
        ScarletUI:ShowRestedReminder()
        rows, window = Window()
        local what = client .. ", " .. count .. " listed"
        assert(#rows == count, what)
        for _, side in ipairs({ "Left", "Right" }) do
            local top, bottom = window.NineSlice["Top" .. side .. "Corner"], window.NineSlice["Bottom" .. side .. "Corner"]
            local topEnd = top.height - art.topY
            local bottomStart = window.height - art.bottomY - bottom.height
            assert(bottomStart >= topEnd, what .. ": corner pieces overlap")
            assert(topEnd >= RING_BOTTOM, what .. ": ring cut")
            assert(bottom.height >= 24, what .. ": bend cut")
            -- Cut, not squashed: the art shown is as high as the piece.
            local t, b = top.coords, bottom.coords
            assert(t[3] == 0 and math.abs(t[4] * art.top - top.height) < 1e-6, what .. ": top art squashed")
            assert(b[4] == 1 and math.abs((1 - b[3]) * art.bottom - bottom.height) < 1e-6, what .. ": bottom art squashed")
            if window.height >= art.top - art.topY + art.bottom + art.bottomY then
                assert(top.height == art.top and bottom.height == art.bottom, what .. ": cut without need")
            end
        end
    end
end

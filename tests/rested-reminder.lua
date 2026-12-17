-- Run from the addon root: lua tests/rested-reminder.lua
-- Login rested XP reminder: which other characters are listed (projected
-- offline rested XP of at least half a level, below the cap), in what order,
-- capped at five rows; shown once per login, after combat.
local mock = dofile("tests/mock.lua")
RAID_CLASS_COLORS = { MAGE = { r = 0.25, g = 0.78, b = 0.92 } }
local handlers, printed = {}, {}
ScarletUI = {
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

-- Five rows at most, then "+N more"; ties by name.
for i = 1, 4 do summaries["Extra" .. i .. " - Realm"] = Info(700, { realm = "Realm" }) end
characters = BankCache.Characters(nil, "Realm", "Me - Realm", summaries, true)
lines = BankCache.RestedLines(characters, "Me - Realm", "Realm", NOW)
assert(#lines == 6 and lines[4] == "Extra1, level 30: 70% of a level" and lines[5] == "Extra2, level 30: 70% of a level" and lines[6] == "+3 more", lines[6])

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
Fire("PLAYER_ENTERING_WORLD", false, true) -- /reload
mock.wait(5)
assert(#printed == 0)
Fire("PLAYER_ENTERING_WORLD", true, false)
mock.combat(true)
mock.wait(5)
assert(#printed == 0)
mock.combat(false)
Fire("PLAYER_REGEN_ENABLED")
assert(#printed == 1 and printed[1]:find("^Rested XP to use:\n  Full, level 30") and printed[1]:find("\n  %+3 more$"), printed[1])
Fire("PLAYER_REGEN_ENABLED") -- only once
assert(#printed == 1)
settings.restedReminder = false
Fire("PLAYER_ENTERING_WORLD", true, false)
mock.wait(5)
assert(#printed == 1)

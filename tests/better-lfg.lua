-- Run from the addon root: lua tests/better-lfg.lua
-- Better LFG (Modules/BetterLFG.lua): the sort, the sections, the filters and
-- the list it draws over Blizzard's, ported from the standalone Better LFG
-- addon's tests (HealersFirst 0.25, tests/sort.lua), plus the switch in /sui,
-- Restore Defaults, and living alongside the standalone addon.
--
-- Everything Blizzard owns here (LFGBrowseFrame and its children, its results
-- table, the activity filter, the globals) rejects writes, and hooking is an
-- error, so any write the module makes to Blizzard state fails the test. That
-- strictness is why it keeps its own mocks rather than tests/mock.lua.

local secret = {}
local listings = {
    [1] = { numMembers = 1, dps = true, classes = { "PALADIN" } }, -- solo damage
    [2] = { numMembers = 3, healer = true },              -- group led by a healer
    [3] = { numMembers = 1, healer = true, levels = { 58 }, zone = "Duskwood" }, -- solo healer, not max level
    [4] = { numMembers = 1, tank = true, zone = "Elwynn Forest", generalPlaystyle = 3 }, -- solo tank
    [5] = { numMembers = 1, tank = true, healer = true }, -- solo tank or healer
    [6] = { numMembers = 1, hasSelf = true },             -- your own listing
    [7] = { numMembers = 1, dps = true },                 -- another solo damage
    [8] = { numMembers = 0, tank = true },                -- solo tank, as 0 members
    -- Groups, with their member counts. N: members without a role.
    -- classes: each member's class, by index; PRIEST when not given.
    [11] = { numMembers = 3, counts = { TANK = 1, HEALER = 1, DAMAGER = 1 }, classes = { "WARRIOR", "PRIEST", "MAGE" } },
    -- levels: each member's level, by index; 60 when not given.
    [12] = { numMembers = 2, counts = { TANK = 1, DAMAGER = 1 }, classes = { "PALADIN", "ROGUE" }, levels = { 60, 59 } },
    [13] = { numMembers = 2, counts = { HEALER = 1, NOROLE = 1 }, classes = { "HUNTER", "DRUID" } },
    [14] = { numMembers = 3, counts = { DAMAGER = 3 } },
    [15] = { numMembers = 2, counts = { DAMAGER = 2 }, classes = { "MAGE", "WARLOCK" } },
    [16] = { numMembers = 4, counts = { TANK = 1, HEALER = 1, DAMAGER = 2 } },
    [17] = { numMembers = 5, counts = { TANK = 2, DAMAGER = 3 } },             -- full
    [18] = { numMembers = 4, counts = { TANK = 1, DAMAGER = 1, NOROLE = 2 } }, -- damage full
    [19] = { numMembers = 3, hasSelf = true, classes = { "PALADIN", "DRUID" }, levels = { 12 } }, -- your own group's listing
    -- Group status (generalPlaystyle): 1 Learning, 2 Relaxed, 3 Competitive,
    -- 4 Carry Offered; 0 none; 9 one nobody has heard of.
    [21] = { numMembers = 1, generalPlaystyle = 1 },
    [22] = { numMembers = 2, counts = { DAMAGER = 2 }, generalPlaystyle = 2 },
    [23] = { numMembers = 1, generalPlaystyle = 3, classes = { "MAGE" } },
    [24] = { numMembers = 2, counts = { DAMAGER = 2 }, generalPlaystyle = 4 },
    [25] = { numMembers = 1, generalPlaystyle = 4, levels = { 58 } },
    [26] = { numMembers = 1 },                          -- no status at all
    [27] = { numMembers = 1, generalPlaystyle = 0 },    -- None
    [28] = { numMembers = 2, counts = { DAMAGER = 2 }, generalPlaystyle = 9 },
    [29] = { numMembers = 1, hasSelf = true, generalPlaystyle = 4 }, -- your own listing, Carry Offered
}
for id, l in pairs(listings) do
    l.leaderName, l.activityIDs, l.comment = "Leader" .. id, { 1 }, ""
end

-- Blizzard's tables: reads pass, writes fail. Methods on its frames stand in
-- for widget calls, which run no Lua; their state lives outside the frame.
local function Strict(name, fields)
    return setmetatable({}, {
        __index = fields,
        __newindex = function(_, key) error("BetterLFG wrote " .. name .. "." .. tostring(key), 2) end,
    })
end
local function Frozen(t) -- a Blizzard array: no new slots
    return setmetatable(t, { __newindex = function() error("BetterLFG wrote to Blizzard's results", 2) end })
end
local alpha, visible = {}, true
local function BlizzFrame(name, level, fields)
    fields = fields or {}
    fields.GetFrameLevel = function() return level end
    fields.SetAlpha = function(_, a) alpha[name] = a end
    fields.GetAlpha = function() return alpha[name] or 1 end
    return Strict(name, fields)
end

-- Only the player info Forever documents: no LEADER_ROLE_ member counts.
local leader, listed, inGroup = false, false, false
UnitIsGroupLeader = function(unit) return unit == "player" and leader end
UnitIsGroupAssistant = function() return false end
IsInGroup = function() return inGroup end
C_LFGList = {
    HasActiveEntryInfo = function() return listed end,
    GetActiveEntryInfo = function() return listed and { activityIDs = { 1 } } or nil end,
    GetSearchResultMemberCounts = function(id) return listings[id] and listings[id].counts end,
    GetSearchResultInfo = function(id) return listings[id] end,
    GetSearchResultLeaderInfo = function(id) return listings[id] and { classFilename = "PRIEST" } end,
    GetActivityInfoTable = function() return { shortName = "RFC" } end,
    GetSearchResultPlayerInfo = function(id, index)
        local l = listings[id]
        return l and {
            name = index == 1 and l.leaderName or "Member" .. index, isLeader = index == 1,
            classFilename = l.classes and l.classes[index] or "PRIEST", level = l.levels and l.levels[index] or 60, assignedRole = "HEALER", areaName = index == 1 and l.zone or nil,
            lfgRoles = { tank = l.tank or false, healer = l.healer or false, dps = l.dps or false },
        }
    end,
}

-- Your group: roles[1] is you, the rest party1, party2, ... or raid units.
-- "NONE" is a member without an assigned role. ticked: your solo LFG roles.
local roles, raid, ticked = {}, false, {}
UnitGroupRolesAssigned = function(unit)
    local i = unit == "player" and 1 or tonumber(unit:match("%d+")) + (raid and 0 or 1)
    return roles[i] or "NONE"
end
UnitIsUnit = function(a, b) return a == b or (raid and a == "raid1" and b == "player") end
IsInRaid = function() return raid end
GetNumGroupMembers = function() return #roles end
GetNumSubgroupMembers = function() return math.max(#roles - 1, 0) end
C_LFGListRoles = { GetRoles = function() return ticked end }

-- The classes, by class ID, with the gaps a Classic client has. As there,
-- GetNumClasses() counts the 9 classes, not the IDs: Druid is ID 11.
local CLASSES = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", nil, "SHAMAN", "MAGE", "WARLOCK", nil, "DRUID" }
GetNumClasses = function() return 9 end
local maxLevel = 60
GetMaxPlayerLevel = function() return maxLevel end
GetClassInfo = function(i)
    local file = CLASSES[i]
    if file then return file:sub(1, 1) .. file:sub(2):lower(), file, i end
end

-- Forever: listing data turns secret while chat messaging is locked down.
local locked = false
issecretvalue = function(value) return value == secret end
C_ChatInfo = { InChatMessagingLockdown = function() return locked end }

-- Our own frames: anything goes. Unknown fields are child regions, unknown
-- methods do nothing.
local made, Widget = {}, nil
local methods = {}
local function Noop() end
Widget = function(kind, parent, template)
    local w = setmetatable({ _state = { shown = true, scripts = {}, level = 1, kind = kind, parent = parent, template = template } }, {
        __index = function(t, key)
            if methods[key] then return methods[key] end
            local child = Widget()
            rawset(t, key, child)
            return child
        end,
        __call = Noop,
    })
    return w
end
function methods:Show() self._state.shown = true end
function methods:Hide() self._state.shown = false end
function methods:SetShown(shown) self._state.shown = not not shown end
function methods:IsShown() return self._state.shown end
function methods:SetScript(name, fn) self._state.scripts[name] = fn end
function methods:GetScript(name) return self._state.scripts[name] end
function methods:SetText(text) self._state.text = text end
function methods:OverrideText(text) self._state.text = text end
-- Blizzard's shared menu: what our menu set up there, its own dropdowns
-- reuse, tainting the searches they start.
function methods:SetupMenu() error("BetterLFG used Blizzard's shared menu") end
function methods:SetChecked(checked) assert(type(checked) == "boolean"); self._state.checked = checked end
function methods:GetChecked() return self._state.checked or false end
local fonts = {} -- every font string our frames made
function methods:CreateFontString() local f = Widget("FontString", self) fonts[#fonts + 1] = f return f end
function methods:CreateTexture() return Widget("Texture", self) end
function methods:GetStringWidth() return 0 end
function methods:GetText() return self._state.text end
function methods:SetEnabled(enabled) assert(type(enabled) == "boolean"); self._state.enabled = enabled end
function methods:IsEnabled() return self._state.enabled end
function methods:SetFrameLevel(level) self._state.level = level end
function methods:GetFrameLevel() return self._state.level end
function methods:GetWidth() return self._state.width or 0 end
function methods:SetWidth(width) self._state.width = width end
function methods:SetSize(width) self._state.width = width end
function methods:UnregisterAllEvents() self._state.events = nil end
function methods:RegisterEvent(event) self._state.events = self._state.events or {}; self._state.events[event] = true end
function methods:UnregisterEvent(event) if self._state.events then self._state.events[event] = nil end end
function methods:SetOwner() self._state.lines = {} end
function methods:AddLine(text) table.insert(self._state.lines, text) end
function methods:AddDoubleLine(left, right) table.insert(self._state.lines, left .. " | " .. right) end
function methods:SetDataProvider(provider)
    local st = self._state
    st.frames = {}
    for _, e in ipairs(provider.entries) do
        st.view.factory(function(template, init)
            local frame = CreateFrame("Button", nil, self, template)
            init(frame, e)
            st.frames[#st.frames + 1] = frame
        end, e)
    end
end

CreateFrame = function(kind, name, parent, template)
    assert(kind ~= "DropdownButton", "BetterLFG made a Blizzard dropdown: it opens Blizzard's shared menu")
    local w = Widget(kind, parent, template)
    if parent and parent._state then w._state.level = parent._state.level + 1 end
    if template and template:find("SearchEntry") then
        rawset(w, "NameMaxWidth", 200)
        for _, key in ipairs({ "NameSoloOffsetX", "NameSoloOffsetY", "NameGroupOffsetX", "NameGroupOffsetY" }) do rawset(w, key, 0) end
        w:RegisterEvent("LFG_LIST_SEARCH_RESULT_UPDATED") -- as the template's OnLoad
    end
    made[#made + 1] = w
    return w
end
CreateScrollBoxListLinearView = function(...) return { padding = { ... }, SetElementFactory = function(self, f) self.factory = f end } end
ScrollUtil = {
    InitScrollBoxListWithScrollBar = function(box, bar, view) box._state.view = view end,
    AddManagedScrollBarVisibilityBehavior = function(box, bar, withBar, withoutBar) box._state.anchors = { withBar, withoutBar } end,
}
CreateDataProvider = function(entries) return { entries = entries } end
CreateAnchor = function(...) return { ... } end
ScrollBoxConstants = { RetainScrollPosition = true }
UIParent = Widget()

-- Blizzard's helpers the rows use; they only write to the row they are given.
LFGBrowseGroupDataDisplay_Update = function(display) assert(display._state, "a Blizzard frame passed to Blizzard's row display") end
LFGBrowseUtil_GetBestDisplayTypeForActivityIDs = function() return 1, 5 end
LFGUtil_GetActivityInfoName = function(info) return info.shortName end
GetGeneralPlaystyleString = function(playstyle) return ({ [3] = "Competitive" })[playstyle] or "" end
tContains = function(t, v) for _, x in ipairs(t) do if x == v then return true end end return false end
CreateAtlasMarkup = function(atlas) return "|A:" .. atlas .. "|a" end
local white = { r = 1, g = 1, b = 1 }
RAID_CLASS_COLORS = { PRIEST = white }
NORMAL_FONT_COLOR, GRAY_FONT_COLOR, LIGHTGREEN_FONT_COLOR, BRIGHTBLUE_FONT_COLOR = white, white, white, white
LEVEL_ABBR, LFG_SELF_LISTING, SEND_MESSAGE, GROUP_INVITE = "Lvl", "Your listing", "Send Message", "Invite"
LFGBROWSE_ACTIVITY_COUNT, LFGBROWSE_ACTIVITY_MATCHING_COUNT = "%d activities", "%d matching"
LFG_LIST_CATEGORY_SOLO_PLAYERS, LFG_LIST_CATEGORY_GROUPS = "Players", "Groups"
LFG_LIST_NO_RESULTS_FOUND, LFG_LIST_SEARCH_FAILED = "No results found.", "Search failed."
LFG_LIST_COMMENT_FORMAT, LFG_LIST_TOOLTIP_MEMBERS_SIMPLE, LFG_LIST_TOOLTIP_MEMBERS = "%s", "%d", "%d %d %d %d"
SOUNDKIT = { IG_MAINMENU_OPTION_CHECKBOX_ON = 1 }
Enum = { LFGEntryVoiceMode = { Discord = 2 } }
PlaySound = Noop
local told, invited
ChatFrameUtil = { SendTell = function(name) told = name end }
C_PartyInfo = { InviteUnit = function(name) invited = name end }
LFGVanillaBrowseDividerType = { CategorySolo = 1, CategoryGroup = 2 }
LFGVANILLA_SETTING_MODERN_STYLE, LFGVANILLA_SETTING_BROWSE_SHOW_COLLAPSIBLE_CATEGORIES = true, true
hooksecurefunc = function() error("BetterLFG hooked a Blizzard function") end

-- Scarlet UI, as far as the module uses it. Its settings stand in for
-- AceDB's: a key that is nil reads as its default, so a status shown again
-- must be saved as false.
local function Defaults(defaults)
    local copy = {}
    for k, v in pairs(defaults) do copy[k] = type(v) == "table" and Defaults(v) or v end
    return setmetatable(copy, { __index = defaults })
end
local printed, standalone = {}, false
ScarletUI = {
    defaults = { global = {} }, originalUIDefaults = { global = {} }, db = { global = {} },
    IsAddOnLoaded = function(_, name) return name == "HealersFirst" and standalone end,
    Print = function(_, text) printed[#printed + 1] = text end,
}

-- From here on no global may be written: not by the module, not at load.
setmetatable(_G, { __newindex = function(_, key)
    error("BetterLFG wrote the global " .. tostring(key), 2)
end })

local function Load()
    assert(loadfile("Modules/BetterLFG.lua"))()
    return ScarletUI.BetterLFG
end
local ns = Load()
local function S() return ScarletUI.db.global.betterLFG end
ScarletUI.db.global.betterLFG = Defaults(ScarletUI.defaults.global.betterLFG)
-- On by default; Reset to Blizzard UI turns it off.
assert(S().enabled == true and ScarletUI.originalUIDefaults.global.betterLFG.enabled == false)

-------------------------------------------------------------------------------
-- The order. Laid out as Blizzard sorts it while you recruit: your own
-- listing, the players (Forever's Players section), then groups.
local function sorted(group, ids)
    roles, ids = group, Frozen(ids or { 6, 1, 3, 4, 5, 7, 2 })
    local before = table.concat(ids, " ")
    local order = table.concat(ns.Order(ids), " ")
    assert(table.concat(ids, " ") == before, "Blizzard's results were reordered")
    return order
end
local T, H, D, N = "TANK", "HEALER", "DAMAGER", "NONE"

-- Players filling a missing role first, tanks > healers > damage, each in the
-- order it came in, then the rest. A tank-or-healer (5) counts as a tank.
-- Your listing (6) and the group (2) never move.
-- Missing a healer.
assert(sorted({ T, D, D, D }) == "6 3 5 1 4 7 2")
-- Missing a tank.
assert(sorted({ H, D, D, D }) == "6 4 5 1 3 7 2")
-- Missing damage only.
assert(sorted({ T, H, D }) == "6 1 7 3 4 5 2")
-- Full: Blizzard's order stands.
assert(sorted({ T, H, D, D, D }) == "6 1 3 4 5 7 2")
-- Missing a tank and a healer, damage full: tanks, then healers, then the
-- damage nobody needs, even though Blizzard listed the damage first.
assert(sorted({ D, D, D }, { 1, 3, 7, 4 }) == "4 3 1 7")
-- Missing everything (you, solo, ticked nothing: damage).
assert(sorted({}) == "6 4 5 3 1 7 2")

-- Members without an assigned role count as damage: tank + 3 unassigned
-- needs only a healer, not every role.
assert(sorted({ T, N, N, N }) == "6 3 5 1 4 7 2")
-- Unassigned yourself, you count as the one role you ticked: a solo healer
-- forming a group wants tanks, then damage; healers go last.
ticked = { tank = false, healer = true, dps = false }
assert(sorted({}) == "6 4 5 1 7 3 2")
assert(sorted({ N, T, D, D, D }) == "6 1 3 4 5 7 2")
-- Ticked several: the most wanted of them. Tank + healer counts as the tank,
-- so healers come first and tanks go last.
ticked = { tank = true, healer = true, dps = false }
assert(sorted({}) == "6 3 5 1 7 4 2")
-- Healer + damage counts as the healer.
ticked = { tank = false, healer = true, dps = true }
assert(sorted({}) == "6 4 5 1 7 3 2")
ticked = {}
-- In a raid every raid unit counts, you (raid1) once.
raid = true
assert(sorted({ T, T, D, D, D, D }) == "6 3 5 1 4 7 2")
raid = false

-- Each Players section is sorted on its own: Blizzard puts the players
-- listed for your activity in the first, and a healer in the second (3) does
-- not jump above it.
assert(sorted({}, { 6, 1, 4, 2, 7, 3 }) == "6 4 1 2 3 7")
-- A player shown with 0 members is still a player, as Blizzard files them.
assert(sorted({}, { 1, 8 }) == "8 1")
-- A listing that has gone away keeps its place; an empty list is fine.
assert(sorted({}, { 99, 1, 3 }) == "99 3 1")
assert(sorted({}, {}) == "")

-- Not listed, or listed in a group: groups keep Blizzard's order.
local function groupIds() return { 6, 14, 15, 12, 17, 11, 13, 18, 16 } end
assert(sorted({}, groupIds()) == "6 14 15 12 17 11 13 18 16")
listed, inGroup = true, true
assert(sorted({}, groupIds()) == "6 14 15 12 17 11 13 18 16")
-- Listed on your own as damage (or nothing ticked): groups with a tank and a
-- healer, then one of them, then neither, then no spot for damage (full, or
-- damage full counting members without a role) at the bottom.
inGroup = false
assert(sorted({}, groupIds()) == "6 11 16 12 13 15 14 17 18")
-- As a tank: a healer already in first, then the rest needing a tank.
ticked = { tank = true, healer = false, dps = false }
assert(sorted({}, groupIds()) == "6 13 14 15 12 17 11 18 16")
-- As a healer: a tank already in first.
ticked = { tank = false, healer = true, dps = false }
assert(sorted({}, groupIds()) == "6 12 18 14 15 17 11 13 16")
-- Several roles: the most wanted, so tank + damage sorts as a tank.
ticked = { tank = true, healer = false, dps = true }
assert(sorted({}, groupIds()) == "6 13 14 15 12 17 11 18 16")
ticked = {}
-- Each Groups section on its own: a better group past the players stays there.
assert(sorted({}, { 15, 1, 11 }) == "15 1 11")
listed = false

-------------------------------------------------------------------------------
-- Sections and the automatic collapse.
local function auto()
    local c = ns.AutoCollapse()
    return (c[1] and "Players" or "") .. (c[2] and "Groups" or "")
end
assert(auto() == "")                                  -- solo, not listed
leader, inGroup = true, true
assert(auto() == "")                                  -- leading, not listed
leader, listed = false, true
assert(auto() == "")                                  -- listed in a group you do not lead
leader = true
assert(auto() == "Groups")                            -- listed as party leader: recruiting
leader, inGroup = false, false
assert(auto() == "Players")                           -- listed on your own: looking for a group
listed = false

-- Entries as text: [P] / [G] a section header, + when collapsed, * a nested row.
local function shown(entries)
    local out = {}
    for _, e in ipairs(entries) do
        if e.header then out[#out + 1] = (e.header == 1 and "[P" or "[G") .. (e.collapsed and "+]" or "]")
        else out[#out + 1] = e.id .. (e.nested and "*" or "") end
    end
    return table.concat(out, " ")
end
roles = {}
local mixed = { 6, 1, 3, 15, 11, 99 }
-- Your listing in no section, then Players and Groups; vanished listings skipped.
assert(shown(ns.Entries(Frozen(mixed), {})) == "6 [P] 3* 1* [G] 15* 11*")
-- A collapsed section keeps its header only.
assert(shown(ns.Entries(Frozen(mixed), { [1] = true })) == "6 [P+] [G] 15* 11*")
assert(shown(ns.Entries(Frozen(mixed), { [2] = true })) == "6 [P] 3* 1* [G+]")
-- Players and groups switching back and forth: one header each, every
-- listing gathered under it in sorted order, your own listing still first.
local interleaved = { 1, 15, 6, 3, 11, 7, 12 }
assert(shown(ns.Entries(Frozen(interleaved), {})) == "6 [P] 1* 3* 7* [G] 15* 11* 12*")
assert(shown(ns.Entries(Frozen(interleaved), { [1] = true })) == "6 [P+] [G] 15* 11* 12*")
-- Without Blizzard's sections (the Classic look): one flat list.
rawset(_G, "LFGVANILLA_SETTING_BROWSE_SHOW_COLLAPSIBLE_CATEGORIES", false)
assert(shown(ns.Entries(Frozen(mixed), { [1] = true })) == "6 3 1 15 11")
rawset(_G, "LFGVANILLA_SETTING_BROWSE_SHOW_COLLAPSIBLE_CATEGORIES", true)

-- Exclude classes: a group with any member of a ticked class is left out,
-- whichever member it is (13's druid is its second). Solo players go the
-- same way (1 is a paladin); your own group's listing (19) always shows.
local withGroups = { 19, 1, 3, 15, 11, 12, 13 }
assert(shown(ns.Entries(Frozen(withGroups), {})) == "19 [P] 3* 1* [G] 15* 11* 12* 13*")
local function filtered(filter) return shown(ns.Entries(Frozen(withGroups), {}, filter)) end
assert(filtered({}) == "19 [P] 3* 1* [G] 15* 11* 12* 13*")
assert(filtered({ excludedClasses = {} }) == "19 [P] 3* 1* [G] 15* 11* 12* 13*")
assert(filtered({ excludedClasses = { PALADIN = true, DRUID = true } }) == "19 [P] 3* [G] 15* 11*")
assert(filtered({ excludedClasses = { WARRIOR = true } }) == "19 [P] 3* 1* [G] 15* 12* 13*")
-- Every group left out: no Groups header.
assert(filtered({ excludedClasses = { MAGE = true, PALADIN = true, DRUID = true } }) == "19 [P] 3*")
-- Without sections, groups are still left out.
rawset(_G, "LFGVANILLA_SETTING_BROWSE_SHOW_COLLAPSIBLE_CATEGORIES", false)
assert(filtered({ excludedClasses = { PALADIN = true, DRUID = true } }) == "19 3 15 11")
rawset(_G, "LFGVANILLA_SETTING_BROWSE_SHOW_COLLAPSIBLE_CATEGORIES", true)
-- Solo players of a ticked class go with the groups (1 is a paladin, 12 has
-- one); your own group's listing (19) stays.
assert(filtered({ excludedClasses = { PALADIN = true } }) == "19 [P] 3* [G] 15* 11* 13*")
-- A saved hidePlayers from 0.20 is ignored.
assert(filtered({ excludedClasses = { PALADIN = true }, hidePlayers = false }) == "19 [P] 3* [G] 15* 11* 13*")
-- Your own solo listing (6, a priest) always shows; the other priest (3) goes.
local soloOwn = { 6, 1, 3 }
assert(shown(ns.Entries(Frozen(soloOwn), {}, { excludedClasses = { PRIEST = true } })) == "6 [P] 1*")
-- Every player left out: no Players header.
assert(shown(ns.Entries(Frozen(mixed), {}, { excludedClasses = { PALADIN = true, PRIEST = true } })) == "6 [G] 15*")

-- Max level only: any listing with a member below the client's max level is
-- left out, solo players too (3 is 58), whichever member it is (12's second
-- is 59). Your own listing (19, a level 12 in it) always shows.
assert(filtered({ level = "max" }) == "19 [P] 1* [G] 15* 11* 13*")
-- With the class filter: both apply.
assert(filtered({ level = "max", excludedClasses = { DRUID = true } }) == "19 [P] 1* [G] 15* 11*")
-- The client's max level, not 60: at a cap of 59 only 3 is below it.
maxLevel = 59
assert(filtered({ level = "max" }) == "19 [P] 1* [G] 15* 11* 12* 13*")
maxLevel = 60
-- A solo player shown with 0 members is still checked.
listings[8].levels = { 30 }
assert(shown(ns.Entries(Frozen({ 8, 1 }), {}, { level = "max" })) == "[P] 1*")
listings[8].levels = nil

-- Group status: a listing shows only if its status is not in hiddenStatuses
-- (the values it leaves out). The owner's default leaves out Carry Offered (4).
local withStatuses = { 29, 21, 22, 23, 24, 25, 26, 27, 28 }
local function byStatus(filter) return shown(ns.Entries(Frozen(withStatuses), {}, filter)) end
local ALL = "29 [P] 21* 23* 25* 26* 27* [G] 22* 24* 28*"
assert(byStatus({}) == ALL)
assert(byStatus({ hiddenStatuses = {} }) == ALL)
assert(byStatus({ hiddenStatuses = { [4] = true } }) == "29 [P] 21* 23* 26* 27* [G] 22* 28*")
assert(byStatus({ hiddenStatuses = { [1] = true, [2] = true, [3] = true } }) == ALL:gsub(" 21%*", ""):gsub(" 23%*", ""):gsub(" 22%*", ""))
-- Relaxed hidden: only 22 goes (a group); the section header stays for the rest.
assert(byStatus({ hiddenStatuses = { [2] = true } }) == "29 [P] 21* 23* 25* 26* 27* [G] 24* 28*")
-- Every known status hidden: a listing with no status (26), None (27) and an
-- unknown one (28) still shows. Your own listing (29, Carry Offered) always shows.
assert(byStatus({ hiddenStatuses = { [1] = true, [2] = true, [3] = true, [4] = true } }) == "29 [P] 26* 27* [G] 28*")
-- With the class and level filters: all three apply. 23 is a mage, 25 is level 58.
assert(byStatus({ hiddenStatuses = { [4] = true }, excludedClasses = { MAGE = true } }) == "29 [P] 21* 26* 27* [G] 22* 28*")
assert(byStatus({ hiddenStatuses = { [3] = true }, level = "max" }) == "29 [P] 21* 26* 27* [G] 22* 24* 28*")
assert(byStatus({ hiddenStatuses = { [1] = true }, level = "max", excludedClasses = { MAGE = true } }) == "29 [P] 26* 27* [G] 22* 24* 28*")
-- Without sections the same listings are left out.
rawset(_G, "LFGVANILLA_SETTING_BROWSE_SHOW_COLLAPSIBLE_CATEGORIES", false)
assert(byStatus({ hiddenStatuses = { [4] = true } }) == "29 21 22 23 26 27 28")
rawset(_G, "LFGVANILLA_SETTING_BROWSE_SHOW_COLLAPSIBLE_CATEGORIES", true)

-- The statuses: every value Forever's GetGeneralPlaystyleString words (1 to
-- 4, Enum.LFGEntryGeneralPlaystyle's Learning to Expert), and only those
-- ticked by default: all but Carry Offered.
local values, defaults = {}, {}
for _, status in ipairs(ns.STATUSES) do
    values[#values + 1] = status.value .. status.text
    defaults[#defaults + 1] = tostring(not ScarletUI.defaults.global.betterLFG.hiddenStatuses[status.value])
end
assert(table.concat(values, ",") == "1Learning,2Relaxed,3Competitive,4Carry Offered")
assert(table.concat(defaults, ",") == "true,true,true,false")

-- The dropdowns' widths: as wanted when the row has room, else all shrunk to
-- fit it with the gaps between them.
local function sum(t) local n = 0 for _, w in ipairs(t) do n = n + w end return n end
local function equal(a, b) return table.concat(a, ",") == table.concat(b, ",") end
assert(equal(ns.FitWidths({ 160, 120, 130 }, 433, 8), { 160, 120, 130 }))
assert(equal(ns.FitWidths({ 160, 120, 130 }, 0, 8), { 160, 120, 130 })) -- row not laid out yet
local narrow = ns.FitWidths({ 160, 120, 130 }, 312, 8)
assert(sum(narrow) + 16 <= 312 and sum(narrow) + 16 >= 312 - 3 and narrow[1] > narrow[2])

-------------------------------------------------------------------------------
-- The standalone addon's saved filters, copied in each session it is loaded.
local function imported(old)
    ScarletUI.db.global.betterLFG = Defaults(ScarletUI.defaults.global.betterLFG)
    ns.Import(old)
    return S()
end
-- 0.25: every choice comes over.
local s = imported({ excludedClasses = { MAGE = true, ROGUE = false }, level = "max", hiddenStatuses = { [2] = true, [4] = true } })
assert(s.excludedClasses.MAGE and s.excludedClasses.ROGUE == nil and s.level == "max")
assert(s.hiddenStatuses[2] and s.hiddenStatuses[4] and not s.hiddenStatuses[1] and not s.hiddenStatuses[3])
-- Carry Offered ticked there stays ticked here, past our default.
s = imported({ excludedClasses = {}, hiddenStatuses = {} })
assert(s.hiddenStatuses[4] == false and s.level == nil and next(s.excludedClasses) == nil)
-- Saved by 0.24 (no statuses) or 0.16 (Max level only was a checkbox): the
-- status defaults stand, and the checkbox is the level dropdown's Max level only.
s = imported({ excludedClasses = { SHAMAN = true }, maxLevelOnly = true, hidePlayers = true })
assert(s.level == "max" and s.excludedClasses.SHAMAN and s.hiddenStatuses[4] == true and not s.hiddenStatuses[1])
assert(rawget(s, "maxLevelOnly") == nil and rawget(s, "hidePlayers") == nil)
-- A later session's choices there replace the earlier copy.
ns.Import({ excludedClasses = { WARRIOR = true }, hiddenStatuses = { [1] = true } })
s = S()
assert(s.excludedClasses.WARRIOR and not s.excludedClasses.SHAMAN and s.level == nil)
assert(s.hiddenStatuses[1] and s.hiddenStatuses[4] == false)
-- Nothing saved there: ours stay as they are.
ns.Import(nil)
assert(S().excludedClasses.WARRIOR)

-- A session with the standalone addon loaded: its filters come over, it keeps
-- the frame, and chat says so once. Nothing of ours is made.
ScarletUI.db.global.betterLFG = Defaults(ScarletUI.defaults.global.betterLFG)
standalone = true
rawset(_G, "HealersFirstDB", { excludedClasses = { SHAMAN = true }, maxLevelOnly = true })
ScarletUI:SetupBetterLFG()
assert(ScarletUI.betterLFGStandalone and #made == 0)
assert(#printed == 1 and printed[1] == "Better LFG is now part of Scarlet UI: disable the standalone add-on")
assert(S().excludedClasses.SHAMAN and S().level == "max")
ScarletUI:SetupBetterLFG() -- Restore Defaults reruns Setup
ScarletUI:UpdateBetterLFG() -- the switch in /sui
assert(#printed == 1 and #made == 0)
-- Its saved variable alone (an older copy loaded under another folder name) counts too.
standalone, ScarletUI.betterLFGStandalone = false, nil
ns = Load()
ScarletUI:SetupBetterLFG()
assert(ScarletUI.betterLFGStandalone and #made == 0 and #printed == 2)

-- The next session, with the standalone addon disabled: the module runs, on
-- the filters it copied (the class and level checked below).
rawset(_G, "HealersFirstDB", nil)
ScarletUI.betterLFGStandalone = nil
ns = Load()
ScarletUI:SetupBetterLFG()
assert(ScarletUI.betterLFGStandalone == false and #printed == 2)
local loader = made[1]
local function Fire(event) loader:GetScript("OnEvent")(loader, event) end

-------------------------------------------------------------------------------
-- The list, against Blizzard's browse frame. Nothing waits on it until
-- Blizzard's browse addon has loaded.
assert(loader._state.events.ADDON_LOADED)
Fire("ADDON_LOADED")
assert(#made == 1)

local blizzCategory = 2 -- Dungeons
local blizz = { -- Blizzard's own fields, which only Blizzard (this test) writes
    results = Frozen({ 6, 1, 3, 15, 11 }), totalResults = 5, searching = false, searchFailed = false,
    IsVisible = function() return visible end,
    ScrollBox = BlizzFrame("ScrollBox", 3, { AnchorOffsetLeft = 7, AnchorOffsetTop = -112, AnchorOffsetRight = -6, AnchorOffsetBottom = 40, ScrollBarWidth = 16 }),
    BarMiddle = BlizzFrame("BarMiddle", 1), -- the bar between Forever's list and its footer
    ScrollBar = BlizzFrame("ScrollBar", 4),
    SendMessageButton = BlizzFrame("SendMessageButton", 4, {
        GetPoint = function() return "BOTTOMLEFT", nil, "BOTTOMLEFT", 21, 16 end,
        GetHeight = function() return 28 end,
    }),
    GroupInviteButton = BlizzFrame("GroupInviteButton", 6),
    NoResultsFound = BlizzFrame("NoResultsFound", 2), -- Blizzard's empty-list text, where our filter row sits
    ActivityDropdown = Strict("ActivityDropdown", { selectedValues = Frozen({}) }),
    -- The category picked, read as Blizzard's Refresh reads it; 0 for none.
    CategoryDropdown = Strict("CategoryDropdown", { GetValue = function() return blizzCategory end }),
}
rawset(_G, "LFGBrowseFrame", Strict("LFGBrowseFrame", blizz))
-- Switched off in /sui: nothing is built when the tab loads.
S().enabled = false
Fire("ADDON_LOADED")
assert(#made == 1)
-- Switched on: built at once.
S().enabled = true
ScarletUI:UpdateBetterLFG()
assert(#made > 1)
local holder, box, driver, tooltip, whisper, invite, classFilter, levelFilter, statusFilter
for _, w in ipairs(made) do
    local st = w._state
    if rawget(w, "label") then -- a dropdown's option
    elseif st.parent == LFGBrowseFrame and not st.template and st.scripts.OnUpdate then driver = w
    elseif st.parent == LFGBrowseFrame then holder = w
    elseif st.template == "WowScrollBoxList" then box = w
    elseif st.template == "GameTooltipTemplate" then tooltip = w
    elseif st.kind == "Button" and st.text then
        if st.text == SEND_MESSAGE then whisper = w
        elseif st.text == GROUP_INVITE then invite = w
        elseif st.text:find("^Exclude classes") then classFilter = w
        elseif st.text:find("level") then levelFilter = w
        elseif st.text:find("tatuses") then statusFilter = w end
    end
end
assert(holder and box and driver and tooltip and whisper and invite and classFilter and levelFilter and statusFilter)
-- The filter row hides with our list when the addon steps aside.
local filterRow = classFilter._state.parent
assert(filterRow._state.parent == holder and levelFilter._state.parent == filterRow and statusFilter._state.parent == filterRow)
assert(not statusFilter._state.template)
-- The filters are dropdowns this addon draws: a button that opens a popup of
-- options, closed by a click anywhere else. No Blizzard template: Blizzard's
-- dropdown look is copied, not inherited.
assert(not classFilter._state.template and not levelFilter._state.template)
local function options(dropdown)
    local out = {}
    for _, w in ipairs(made) do
        local popup = w._state.parent
        if rawget(w, "label") and popup._state.parent == dropdown then out[#out + 1] = w end
    end
    return out
end
local function option(dropdown, text)
    for _, b in ipairs(options(dropdown)) do if b.label:GetText() == text then return b end end
end
local function click(b) b:GetScript("OnClick")(b) end
local function checked(b) return b.mark:IsShown() end
-- The copied filters: 0.16's ticked checkbox is the level dropdown's Max level only.
assert(S().level == "max")
assert(levelFilter:GetText() == "Max level only")
click(option(levelFilter, "Any level"))
-- Above every Blizzard frame it covers.
assert(holder:GetFrameLevel() == 16)
local function Update() driver:GetScript("OnUpdate")(driver) end
local function list() -- what our list shows
    local out = {}
    for _, f in ipairs(box._state.frames) do
        if f._state.template == "LFGBrowseSearchEntryGroupingTemplate" then
            out[#out + 1] = (f.CategoryLabel:GetText() == "Players" and "[P" or "[G") .. (f.ExpandIcon:IsShown() and "+]" or "]")
        else
            out[#out + 1] = f.Name:GetText():match("%d+")
        end
    end
    return table.concat(out, " ")
end
local function frameFor(label)
    for _, f in ipairs(box._state.frames) do
        local text = f._state.template == "LFGBrowseSearchEntryGroupingTemplate" and f.CategoryLabel:GetText() or f.Name:GetText()
        if text == label then return f end
    end
end
local function hidden() -- Blizzard's list under ours
    return alpha.ScrollBox == 0 and alpha.ScrollBar == 0 and alpha.SendMessageButton == 0 and alpha.GroupInviteButton == 0
        and alpha.NoResultsFound == 0
end

-- Not listed: ours shows over Blizzard's, sorted, nothing collapsed.
Update()
assert(hidden() and holder:IsShown())
assert(list() == "6 [P] 3 1 [G] 15 11")

-- Blizzard's Refresh silently does nothing while its category dropdown has
-- none picked (another addon ran its own search, or Blizzard reset its
-- dropdowns): our filter row says so, the list stays, and nothing of
-- Blizzard's is written (CategoryDropdown rejects writes).
local noCategory
for _, f in ipairs(fonts) do if f:GetText() == "Refresh needs a category" then noCategory = f end end
assert(noCategory and noCategory._state.parent == filterRow)
assert(not noCategory:IsShown())
blizzCategory = 0
Update()
assert(noCategory:IsShown() and list() == "6 [P] 3 1 [G] 15 11")
blizzCategory = 2 -- one picked: Refresh searches it
Update()
assert(not noCategory:IsShown())

local popup = options(classFilter)[1]._state.parent
assert(not popup:IsShown())
classFilter:GetScript("OnClick")(classFilter)
assert(popup:IsShown())
popup:GetScript("OnShow")(popup)
assert(popup._state.events.GLOBAL_MOUSE_DOWN)
popup:GetScript("OnEvent")(popup, "GLOBAL_MOUSE_DOWN") -- elsewhere
assert(not popup:IsShown())
-- Our list ends on the top of Blizzard's BarMiddle, the edge Blizzard draws
-- above its footer buttons, with or without its scroll bar; not at
-- Blizzard's own bottom (40 up), behind the buttons' tops.
for i, right in ipairs({ -6 - 16, -6 }) do
    local a = box._state.anchors[i][2]
    assert(a[1] == "BOTTOMRIGHT" and a[2] == LFGBrowseFrame.BarMiddle and a[3] == "TOPRIGHT" and a[4] == right and a[5] == 0)
end
-- Scrolled to the end, the last row sits as far above that edge (8) as the
-- first row, a header, sits below the top: no padding at the top, 8 under.
local pad = box._state.view.padding
assert(pad[1] == 0 and pad[2] == 8)

-- The class filter: one checkbox per class the client has, by name. The
-- saved selection is back, and the button counts it.
local names = {}
for _, b in ipairs(options(classFilter)) do names[#names + 1] = b.label:GetText() end
assert(table.concat(names, " ") == "All Druid Hunter Mage Paladin Priest Rogue Shaman Warlock Warrior")
assert(not checked(option(classFilter, "All")))
assert(classFilter:GetText() == "Exclude classes (1)" and checked(option(classFilter, "Shaman")))
click(option(classFilter, "Shaman"))
assert(classFilter:GetText() == "Exclude classes" and not checked(option(classFilter, "Shaman")))
assert(next(S().excludedClasses) == nil)
-- Check boxes: the menu stays open for the next one.
classFilter:GetScript("OnClick")(classFilter)
click(option(classFilter, "Druid"))
assert(popup:IsShown() and S().excludedClasses.DRUID)
click(option(classFilter, "Druid"))
popup:Hide()
-- Ticking Mage hides both groups (each has a mage) on the next frame; the
-- players stay. Saved, and counted on the button.
click(option(classFilter, "Mage"))
Update()
assert(list() == "6 [P] 3 1")
assert(classFilter:GetText() == "Exclude classes (1)" and S().excludedClasses.MAGE)
click(option(classFilter, "Mage"))
Update()
assert(list() == "6 [P] 3 1 [G] 15 11")
assert(classFilter:GetText() == "Exclude classes" and next(S().excludedClasses) == nil)
-- Ticking Paladin hides the paladin player (1) too; unticking brings them back.
click(option(classFilter, "Paladin"))
Update()
assert(list() == "6 [P] 3 [G] 15 11")
click(option(classFilter, "Paladin"))
Update()
assert(list() == "6 [P] 3 1 [G] 15 11")
-- All, on top: ticking it ticks every class, saved by class (All is not a
-- key); the button counts the classes, and every other group and player is hidden.
click(option(classFilter, "All"))
Update()
local ticked = 0
for _, b in ipairs(options(classFilter)) do if checked(b) then ticked = ticked + 1 end end
assert(ticked == 10 and checked(option(classFilter, "All")))
assert(classFilter:GetText() == "Exclude classes (9)" and S().excludedClasses.DRUID and S().excludedClasses.WARRIOR)
assert(S().excludedClasses.All == nil and S().excludedClasses.ALL == nil)
assert(list() == "6") -- your own listing stays
-- Unticking one class unticks All and keeps the rest.
click(option(classFilter, "Mage"))
assert(not checked(option(classFilter, "All")) and checked(option(classFilter, "Druid")))
assert(classFilter:GetText() == "Exclude classes (8)" and S().excludedClasses.MAGE == nil)
-- Ticking All with some ticked ticks the rest.
click(option(classFilter, "All"))
assert(checked(option(classFilter, "All")) and checked(option(classFilter, "Mage")))
assert(classFilter:GetText() == "Exclude classes (9)")
-- Unticking All clears them all.
click(option(classFilter, "All"))
Update()
for _, b in ipairs(options(classFilter)) do assert(not checked(b)) end
assert(classFilter:GetText() == "Exclude classes" and next(S().excludedClasses) == nil)
assert(list() == "6 [P] 3 1 [G] 15 11")
-- Ticking the last class one at a time ticks All too.
for _, b in ipairs(options(classFilter)) do
    if b.label:GetText() ~= "All" then click(b) end
end
assert(checked(option(classFilter, "All")) and classFilter:GetText() == "Exclude classes (9)")
click(option(classFilter, "All"))
assert(next(S().excludedClasses) == nil)

-- The level filter, Any level as saved: one option ticked at a time. Max
-- level only hides the level 58 healer (3) on the next frame, and is saved;
-- Any level brings it back, and ticking the ticked one keeps it.
local function ticked() -- the level options ticked
    local out = {}
    for _, b in ipairs(options(levelFilter)) do
        if checked(b) then out[#out + 1] = b.label:GetText() end
    end
    return table.concat(out, ", ")
end
assert(#options(levelFilter) == 2 and ticked() == "Any level")
-- Radio buttons: a pick closes the menu.
local levelPopup = options(levelFilter)[1]._state.parent
levelFilter:GetScript("OnClick")(levelFilter)
assert(levelPopup:IsShown())
click(option(levelFilter, "Max level only"))
assert(not levelPopup:IsShown())
Update()
assert(list() == "6 [P] 1 [G] 15 11" and S().level == "max")
assert(levelFilter:GetText() == "Max level only" and ticked() == "Max level only")
click(option(levelFilter, "Max level only"))
assert(S().level == "max" and ticked() == "Max level only")
click(option(levelFilter, "Any level"))
Update()
assert(list() == "6 [P] 3 1 [G] 15 11" and S().level == nil)
assert(levelFilter:GetText() == "Any level" and ticked() == "Any level")

-- The status filter, as saved by 0.24 (no statuses saved): every status
-- ticked but Carry Offered, as the owner wants. Named as the client words
-- them (the stub gives only Competitive), ours for the rest.
local function statusTicks() -- "name:yes/no" for each option, in order
    local out = {}
    for _, b in ipairs(options(statusFilter)) do out[#out + 1] = b.label:GetText() .. (checked(b) and "+" or "-") end
    return table.concat(out, " ")
end
assert(statusTicks() == "Learning+ Relaxed+ Competitive+ Carry Offered-")
local function hiddenNow() -- the statuses left out, as values
    local out = {}
    for value = 1, 4 do if S().hiddenStatuses[value] then out[#out + 1] = value end end
    return table.concat(out, ",")
end
assert(hiddenNow() == "4")
assert(statusFilter:GetText() == "Statuses (3 of 4)")
-- Check boxes, as the class filter's: the menu stays open.
local statusPopup = options(statusFilter)[1]._state.parent
statusFilter:GetScript("OnClick")(statusFilter)
assert(statusPopup:IsShown())
-- 24 and 25 are Carry Offered: left out by default; 26 has no status.
blizz.results = Frozen({ 21, 22, 23, 24, 25, 26 })
Update()
assert(list() == "[P] 21 23 26 [G] 22")
click(option(statusFilter, "Carry Offered")) -- ticked: they show
Update()
assert(statusPopup:IsShown() and statusFilter:GetText() == "All statuses")
-- Saved as false: AceDB would bring the default's true back for a nil.
assert(list() == "[P] 21 23 25 26 [G] 22 24" and hiddenNow() == "" and S().hiddenStatuses[4] == false)
click(option(statusFilter, "Relaxed")) -- unticked: 22 goes
Update()
assert(statusFilter:GetText() == "Statuses (3 of 4)" and S().hiddenStatuses[2])
assert(list() == "[P] 21 23 25 26 [G] 24")
-- All three filters apply together: 23 is a mage, 25 is level 58.
click(option(classFilter, "Mage"))
click(option(levelFilter, "Max level only"))
Update()
assert(list() == "[P] 21 26 [G] 24")
click(option(classFilter, "Mage"))
click(option(levelFilter, "Any level"))
-- Back to the defaults.
click(option(statusFilter, "Relaxed"))
click(option(statusFilter, "Carry Offered"))
Update()
assert(statusFilter:GetText() == "Statuses (3 of 4)" and list() == "[P] 21 23 26 [G] 22")
-- Nothing ticked: only listings without a status stay.
for _, name in ipairs({ "Learning", "Relaxed", "Competitive" }) do click(option(statusFilter, name)) end
Update()
assert(statusFilter:GetText() == "Statuses (0 of 4)" and list() == "[P] 26")
for _, name in ipairs({ "Learning", "Relaxed", "Competitive" }) do click(option(statusFilter, name)) end
statusPopup:Hide()
blizz.results = Frozen({ 6, 1, 3, 15, 11 })
Update()
assert(list() == "6 [P] 3 1 [G] 15 11")

-- An empty list says so in our own text, in the list under the filter row:
-- Blizzard's sits behind the row and is kept invisible (hidden() checks it).
local empty
for _, f in ipairs(fonts) do if f._state.parent == holder then empty = f end end
assert(empty and not empty:IsShown())
-- Our filters leave every listing out: which ones say so. 24 and 25 are
-- Carry Offered; 23 is a mage.
blizz.results = Frozen({ 24, 25 })
Update()
assert(list() == "" and empty:IsShown() and empty:GetText() == "Your filters hide all 2 results (statuses).")
click(option(classFilter, "Mage"))
blizz.results = Frozen({ 23, 24 })
Update()
assert(empty:GetText() == "Your filters hide all 2 results (classes, statuses).")
click(option(classFilter, "Mage"))
-- The search found nothing, or failed: Blizzard's words. Searching: the spinner alone.
blizz.results, blizz.totalResults = Frozen({}), 0
Update()
assert(empty:IsShown() and empty:GetText() == LFG_LIST_NO_RESULTS_FOUND)
blizz.searchFailed = true
Update()
assert(empty:IsShown() and empty:GetText() == LFG_LIST_SEARCH_FAILED)
blizz.searchFailed, blizz.searching = false, true
Update()
assert(not empty:IsShown())
blizz.searching, blizz.results, blizz.totalResults = false, Frozen({ 6, 1, 3, 15, 11 }), 5
Update()
assert(list() == "6 [P] 3 1 [G] 15 11" and not empty:IsShown() and hidden())

-- The three dropdowns sit left to right in the row and never overlap, at the
-- widest window (458) and the narrowest (384, Classic's): the row is the
-- window less Blizzard's offsets (7 and -6; 22 and -38).
local function widths() return { classFilter._state.width, levelFilter._state.width, statusFilter._state.width } end
for _, row in ipairs({ 458 - 7 - 6, 384 - 22 - 38 }) do
    filterRow._state.width = row
    filterRow:GetScript("OnShow")(filterRow)
    local w = widths()
    -- 4 in from the left, 8 between, and the last one's background (8 past its side) inside.
    assert(4 + sum(w) + 8 * 2 + 8 <= row, row .. ": " .. table.concat(w, ","))
end
assert(equal(widths(), ns.FitWidths({ 160, 120, 130 }, 384 - 22 - 38 - 12, 8)))
filterRow._state.width = 458 - 7 - 6
filterRow:GetScript("OnShow")(filterRow)
assert(equal(widths(), { 160, 120, 130 })) -- room to spare: as wanted

-- Our rows take no Blizzard events or clicks.
local row = frameFor("Leader3")
assert(row._state.events == nil and row:GetScript("OnEvent") == nil and row:GetScript("OnClick"))

-- You list yourself: Blizzard searches (spinner, no list), then the results arrive.
listed = true
blizz.searching = true
Update()
assert(list() == "")
blizz.searching, blizz.results = false, Frozen({ 6, 1, 3, 15, 11 })
Update()
assert(list() == "6 [P+] [G] 11 15") -- looking for a group: Players collapsed, best group first

-- Your clicks on a header hold until the next list.
frameFor("Players"):GetScript("OnClick")(frameFor("Players"))
Update()
assert(list() == "6 [P] 3 1 [G] 11 15")
Fire("LFG_LIST_SEARCH_RESULT_UPDATED") -- a listing changed: redrawn, still open
Update()
assert(list() == "6 [P] 3 1 [G] 11 15")
blizz.results = Frozen({ 6, 1, 3, 15, 11 }) -- refreshed
Update()
assert(list() == "6 [P+] [G] 11 15")

-- Selecting a group: Whisper on, Invite off (groups are not invited).
assert(not whisper:IsEnabled() and not invite:IsEnabled())
frameFor("Leader11"):GetScript("OnClick")(frameFor("Leader11"), "LeftButton")
Update()
assert(frameFor("Leader11").Selected:IsShown())
assert(whisper:IsEnabled() and not invite:IsEnabled())
whisper:GetScript("OnClick")()
assert(told == "Leader11")
-- Your own listing cannot be selected; clicking the group again clears it.
frameFor("Leader6"):GetScript("OnClick")(frameFor("Leader6"), "LeftButton")
frameFor("Leader11"):GetScript("OnClick")(frameFor("Leader11"), "LeftButton")
Update()
assert(not whisper:IsEnabled())

-- Hosting: listed as party leader, Groups collapse and a solo player can be invited.
leader, inGroup, roles = true, true, { H, D, D, D }
blizz.results = Frozen({ 6, 1, 3, 4, 15, 11 })
Update()
assert(list() == "6 [P] 4 1 3 [G+]")
frameFor("Leader4"):GetScript("OnClick")(frameFor("Leader4"), "LeftButton")
Update()
assert(invite:IsEnabled())
invite:GetScript("OnClick")()
assert(invited == "Leader4")

-- The activity line is just the activity; each player's zone follows the
-- playstyle in light blue, or stands alone without one. Neither known, nothing.
assert(frameFor("Leader4").ActivityName:GetText() == "RFC")
assert(frameFor("Leader4").PlaystyleLabel:GetText() == "Competitive|cff82c4ff - Elwynn Forest|r")
assert(frameFor("Leader3").PlaystyleLabel:GetText() == "|cff82c4ffDuskwood|r")
assert(frameFor("Leader1").ActivityName:GetText() == "RFC")
assert(frameFor("Leader1").PlaystyleLabel:GetText() == "")
-- They move: Blizzard updates the listing and the row follows.
listings[4].zone = "Westfall"
Fire("LFG_LIST_SEARCH_RESULT_UPDATED")
Update()
assert(frameFor("Leader4").PlaystyleLabel:GetText() == "Competitive|cff82c4ff - Westfall|r")

-- The tooltip is ours, not Blizzard's shared listing tooltip.
local enter = frameFor("Leader11") or frameFor("Leader4")
enter:GetScript("OnEnter")(enter)
assert(tooltip._state.lines[1] == "RFC" and tooltip._state.lines[2]:find("Leader4"))
assert(tooltip._state.lines[2]:find("Westfall", 1, true))
enter:GetScript("OnLeave")(enter)

-- Locked down: Blizzard's own list shows again, and the listings are read no
-- further than the numMembers that says they are secret.
local function Secret()
    return setmetatable({ numMembers = secret }, { __index = function(_, key) error("read " .. key) end })
end
local open = { listings[1], listings[4] }
locked = true
listings[1], listings[4] = Secret(), Secret()
blizz.results = Frozen({ 1, 4 })
Update()
assert(alpha.ScrollBox == 1 and alpha.GroupInviteButton == 1 and not holder:IsShown())
Fire("GROUP_ROSTER_UPDATE")
Update()
-- Data still secret just after the lockdown lifts: still Blizzard's.
locked = false
Update()
assert(alpha.ScrollBox == 1)
-- Readable again: ours is back, freshly built.
listings[1], listings[4] = open[1], open[2]
Update()
assert(hidden() and holder:IsShown() and list() == "[P] 4 1")


-- Switched off in /sui: Blizzard's own list shows on the next frame, and
-- ours is back when switched on again.
S().enabled = false
ScarletUI:UpdateBetterLFG()
Update()
assert(alpha.ScrollBox == 1 and alpha.SendMessageButton == 1 and alpha.NoResultsFound == 1 and not holder:IsShown())
S().enabled = true
ScarletUI:UpdateBetterLFG()
Update()
assert(hidden() and holder:IsShown() and list() == "[P] 4 1")

-- Restore Defaults replaces the saved table and reruns Setup: the filters
-- read the new one, and the dropdowns say so at once.
click(option(classFilter, "Mage"))
click(option(levelFilter, "Max level only"))
assert(classFilter:GetText() == "Exclude classes (1)" and levelFilter:GetText() == "Max level only")
ScarletUI.db.global.betterLFG = Defaults(ScarletUI.defaults.global.betterLFG)
ScarletUI:SetupBetterLFG()
assert(classFilter:GetText() == "Exclude classes" and levelFilter:GetText() == "Any level")
assert(statusFilter:GetText() == "Statuses (3 of 4)" and not checked(option(classFilter, "Mage")))
click(option(classFilter, "Mage"))
assert(S().excludedClasses.MAGE)
click(option(classFilter, "Mage"))
assert(#printed == 2)

-- The settings page: one switch, saved as given, greyed out while the
-- standalone addon keeps the frame.
local page = ScarletUI:GetBetterLFGSettingsPage(ScarletUI.db.global, 6.4)
local switch = page.args.enabled
switch.set(nil, false)
assert(S().enabled == false and switch.get() == false and not switch.disabled())
switch.set(nil, true)
assert(S().enabled == true)
ScarletUI.betterLFGStandalone = true
assert(switch.disabled() and switch.desc():find("disable that addon"))
ScarletUI.betterLFGStandalone = false

print("ok")

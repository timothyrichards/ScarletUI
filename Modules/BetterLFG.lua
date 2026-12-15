-- Listed only in the Forever manifest (ScarletUI-Camelot.toc): Blizzard's
-- Vanilla-style group finder (Blizzard_GroupFinder_VanillaStyle, load on
-- demand) with LFGVanillaBrowseDividerType and the 9-argument
-- LFGBrowseGroupDataDisplay_Update is Forever's alone; the Classic clients'
-- finder lacks both. Setup checks for them again before building anything.
--
-- Better LFG: orders the Looking For Group browse list by the roles that
-- fit. Players who can fill a role your group is missing come first: tanks,
-- then healers, then damage. Listed on your own, groups with a spot for your
-- role come first, those with the other key roles already filled on top.
-- Blizzard's own order is kept within each tier and your own listing stays
-- put. Listed on your own the Players section is collapsed; listed as a party
-- leader, the Groups section. A filter row of three dropdowns (classes to
-- leave out, level, group statuses) sits above the list, saved in
-- db.global.betterLFG. It was the standalone "Better LFG" addon (HealersFirst
-- 0.25): while that addon is loaded this module stays off for the session and
-- says so, and copies that addon's filters (HealersFirstDB) into ours.
--
-- Taint: whatever an addon writes into Blizzard's list (its results, its
-- sections' collapse, a redraw) taints its scroll box until a reload, and
-- Blizzard's list code then carries that taint on into the search dropdowns,
-- so listing yourself fails with C_LFGList.Search() blocked. No API removes
-- taint. So this module never writes to Blizzard's list, hooks nothing, and
-- writes no Blizzard field or global: it draws its own list over Blizzard's,
-- from a sorted copy of Blizzard's results, with its own rows, sections,
-- selection, tooltip and Whisper and Invite buttons. Blizzard's list keeps
-- running, clean, under it, made invisible with SetAlpha (a widget call that
-- runs no Lua and fires no script) on five of its widgets. Nothing here is
-- secure or anchored to anything secure, and nothing touches the raid frames.
-- The filter dropdowns are ours too: Blizzard's shared menu (MenuUtil,
-- DropdownButton, UIDropDownMenu) would carry our taint into its own
-- category dropdown (see Dropdown below).

local ns = {}
ScarletUI.BetterLFG = ns

ScarletUI.defaults.global.betterLFG = {
    enabled = true,
    -- Class file names leaving a listing out. Unticked ones are removed (nil):
    -- the default has none, so AceDB brings none back.
    excludedClasses = {},
    -- ns.STATUSES values leaving a listing out. A shown status is saved as
    -- false, not nil: AceDB would put the default's Carry Offered back.
    hiddenStatuses = { [4] = true },
    -- level: the ns.LEVELS key picked; nil, Any level, by default.
}
ScarletUI.originalUIDefaults.global.betterLFG = { enabled = false }

-- Read fresh each time: Restore Defaults replaces the saved table.
local function Settings() return ScarletUI.db.global.betterLFG end

local ROLES = { "TANK", "HEALER", "DAMAGER" } -- top of the list first
-- ponytail: a 5-player dungeon party, the same counts Blizzard's sort assumes.
-- Raids want per-activity counts; a raid group just reads as nothing missing.
local EXPECTED = { TANK = 1, HEALER = 1, DAMAGER = 3 }
local PARTY = 5
local LAST = #ROLES + 1
local TICKS = { TANK = "tank", HEALER = "healer", DAMAGER = "dps" } -- LFGRoles keys
local ZONE_COLOR = "|cff82c4ff" -- light blue (r .51 g .77 b 1), reads on the dark list

-- Forever gives listing data to addons as secret values that cannot be tested
-- or compared whenever chat messaging is locked down: in dungeons, raids,
-- battlegrounds and arenas, in boss encounters (open-world ones too) and in
-- challenge modes, but not in ordinary combat. Then this module steps aside and
-- Blizzard's own list, which it never wrote to, shows instead.
local SECRETS = issecretvalue ~= nil -- Forever; older clients have no secrets
local IsSecret = issecretvalue or function() return false end
local function Locked()
    if not SECRETS then return false end
    if C_ChatInfo and C_ChatInfo.InChatMessagingLockdown then
        return C_ChatInfo.InChatMessagingLockdown()
    end
    return IsInInstance()
end
local function Hidden(results)
    if Locked() then return true end
    for _, id in ipairs(results) do
        local info = C_LFGList.GetSearchResultInfo(id)
        if info then return IsSecret(info.numMembers) end
    end
    return false
end

-- The role a member fills: the one assigned in the group (the role the listing
-- shows). Unassigned counts as damage, as in Blizzard's role displays: most
-- groups never assign roles, and reading GetGroupMemberCounts without its
-- NOROLE made a full group look like it was missing everything. Unassigned,
-- you count as the most wanted role you ticked to list (tank > healer > damage).
local function Role(unit)
    local role = UnitGroupRolesAssigned(unit)
    if not IsSecret(role) and EXPECTED[role] then return role end
    if unit ~= "player" then return "DAMAGER" end
    local ticked = C_LFGListRoles and C_LFGListRoles.GetRoles()
    for _, r in ipairs(ROLES) do
        if ticked and ticked[TICKS[r]] then return r end
    end
    return "DAMAGER"
end

-- Roles filled in your group, you included; solo, just you.
local function Filled()
    local counts = { TANK = 0, HEALER = 0, DAMAGER = 0 }
    local units = { "player" }
    if IsInRaid() then
        for i = 1, GetNumGroupMembers() do
            if not UnitIsUnit("raid" .. i, "player") then units[#units + 1] = "raid" .. i end
        end
    else
        for i = 1, GetNumSubgroupMembers() do units[#units + 1] = "party" .. i end
    end
    for _, unit in ipairs(units) do
        local role = Role(unit)
        counts[role] = counts[role] + 1
    end
    return counts
end

-- For a solo player: 1-3 for the missing role they would fill, LAST for none.
-- Nil for groups, your own listing, and listings that have gone away.
local function Rank(id, counts)
    local info = C_LFGList.GetSearchResultInfo(id)
    if not info or info.hasSelf or info.numMembers > 1 then return nil end -- as Blizzard splits them
    -- The roles they ticked, read where the list's role icons read them; the
    -- member counts' LEADER_ROLE_ keys are undocumented on Forever.
    local player = C_LFGList.GetSearchResultPlayerInfo(id, 1)
    local roles = player and player.lfgRoles
    if not roles then return LAST end
    for rank, role in ipairs(ROLES) do
        if roles[TICKS[role]] and counts[role] < EXPECTED[role] then return rank end
    end
    return LAST
end

-- For a group, while you are listed on your own as role: LAST with no spot
-- for that role, else 1 plus one for each other key role (tank, healer) it
-- still lacks. Damage: 1 has tank and healer, 2 one of them, 3 neither; tank
-- or healer: 1 has the other, 2 not. Members without a role count as damage.
-- Nil for players, your own listing, and listings that have gone away.
local function GroupRank(id, role)
    local info = C_LFGList.GetSearchResultInfo(id)
    if not info or info.hasSelf or info.numMembers <= 1 then return nil end -- as Blizzard splits them
    local counts = C_LFGList.GetSearchResultMemberCounts(id)
    if not counts then return LAST end
    local have = {
        TANK = counts.TANK or 0,
        HEALER = counts.HEALER or 0,
        DAMAGER = (counts.DAMAGER or 0) + (counts.NOROLE or 0),
    }
    if info.numMembers >= PARTY or have[role] >= EXPECTED[role] then return LAST end
    local rank = 1
    for _, key in ipairs({ "TANK", "HEALER" }) do
        if key ~= role and have[key] < EXPECTED[key] then rank = rank + 1 end
    end
    return rank
end

-- Each run of listings rank(id, arg) knows is sorted on its own, stably: each
-- Players or Groups section. Blizzard puts the listings for your own activity
-- in the first run, so that stays first. Whatever ends a run does not move: a
-- section starts wherever the kind of listing changes.
local function SortRuns(ids, rank, arg)
    local i, n = 1, #ids
    while i <= n do
        local run = {}
        while i <= n do
            local r = rank(ids[i], arg)
            if not r then break end
            run[#run + 1] = { id = ids[i], rank = r, at = i }
            i = i + 1
        end
        table.sort(run, function(x, y)
            if x.rank ~= y.rank then return x.rank < y.rank end
            return x.at < y.at
        end)
        for k, entry in ipairs(run) do ids[i - #run + k - 1] = entry.id end
        i = i + 1 -- past the listing that ended it
    end
end

-- Listed on your own: looking for a group (or to start one).
local function Seeking()
    return C_LFGList.HasActiveEntryInfo() and not IsInGroup()
end

-- A sorted copy of Blizzard's results; Blizzard's table is only read.
function ns.Order(results)
    local ids = {}
    for i, id in ipairs(results) do ids[i] = id end
    SortRuns(ids, Rank, Filled())
    -- Several roles ticked count as the most wanted of them, as in Role.
    if Seeking() then SortRuns(ids, GroupRank, Role("player")) end
    return ids
end

-- The sections collapsed when a new list comes in: the one you are not
-- shopping in. Listed on your own you want a group, so Players; listed as
-- party leader you want players, so Groups. Not listed, or listed in a group
-- you do not lead: none. Clicking a header changes it until the next list.
function ns.AutoCollapse()
    local collapsed = {}
    if Seeking() then
        collapsed[LFGVanillaBrowseDividerType.CategorySolo] = true
    elseif C_LFGList.HasActiveEntryInfo() and UnitIsGroupLeader("player") then
        collapsed[LFGVanillaBrowseDividerType.CategoryGroup] = true
    end
    return collapsed
end

-- The level filter's options, in its dropdown's order. filter.level saves the
-- key of the one picked; nil is the first, no filtering. minLevel: the lowest
-- level a member may be.
ns.LEVELS = {
    { text = "Any level" },
    { key = "max", text = "Max level only", minLevel = function() return GetMaxPlayerLevel() end },
}

-- The group status filter's options, in its dropdown's order (Blizzard's
-- listing dropdown's). The status is the green text under the dungeon name:
-- info.generalPlaystyle, Enum.LFGEntryGeneralPlaystyle's Learning, FunRelaxed,
-- FunSerious and Expert, which GetGeneralPlaystyleString turns into words
-- (Forever's LFGUtil.lua). None (0) has no text. value is what the listing
-- carries (numbers, as Enum has no global names we can rely on); text is the
-- fallback when the client gives none. Which are ticked by default is in
-- the defaults' hiddenStatuses, at the top.
ns.STATUSES = {
    { value = 1, text = "Learning" },
    { value = 2, text = "Relaxed" },
    { value = 3, text = "Competitive" },
    { value = 4, text = "Carry Offered" },
}

-- The dropdowns' widths for a row of room pixels with gap between them: as
-- wanted, or all shrunk by the same factor when they would not fit.
function ns.FitWidths(wanted, room, gap)
    local sum, fit = 0, {}
    for _, w in ipairs(wanted) do sum = sum + w end
    local avail = room - gap * (#wanted - 1)
    local scale = (avail > 0 and sum > avail) and avail / sum or 1
    for i, w in ipairs(wanted) do fit[i] = math.floor(w * scale) end
    return fit
end

-- Whether the filters leave a listing out. filter is db.global.betterLFG:
-- excludedClasses (class file names as keys) leaves out groups and solo
-- players with a member of one of those classes; level (see ns.LEVELS) leaves
-- out any listing with a member below its level; hiddenStatuses (ns.STATUSES
-- values as keys) leaves out listings with one of those statuses. Your own
-- listing always shows, and members whose class or level is unknown pass, as
-- do listings with no status or one we don't list. Says which filter left it
-- out: "statuses", "classes" or "level" (the first that did).
local function FilteredOut(id, info, filter)
    if not filter or info.hasSelf then return false end
    local classes, statuses = filter.excludedClasses, filter.hiddenStatuses
    if statuses and info.generalPlaystyle and statuses[info.generalPlaystyle] then return "statuses" end
    local maxLevel
    for _, option in ipairs(ns.LEVELS) do
        if option.key and option.key == filter.level then maxLevel = option.minLevel() end
    end
    if not classes and not maxLevel then return false end
    for i = 1, math.max(info.numMembers, 1) do -- a solo player can show 0 members
        local member = C_LFGList.GetSearchResultPlayerInfo(id, i)
        if member then
            if classes and member.classFilename and classes[member.classFilename] then return "classes" end
            if maxLevel and member.level and member.level < maxLevel then return "level" end
        end
    end
    return false
end

-- The rows to draw, in Blizzard's sections: your own listing in no section,
-- then one Players and one Groups section. Ordered results can switch kind
-- more than once (Blizzard puts your own activity first), so each kind is
-- gathered into its one section, keeping its order. Collapsed sections keep
-- their header only. Without sections: the order as is, flat. What the
-- filters leave out is left out, sections or not; the second value names the
-- filters that left any out (FilteredOut's words as keys).
function ns.Entries(results, collapsed, filter)
    local sections = LFGVANILLA_SETTING_BROWSE_SHOW_COLLAPSIBLE_CATEGORIES
    local types = LFGVanillaBrowseDividerType
    local own, byCategory, entries = {}, { [types.CategorySolo] = {}, [types.CategoryGroup] = {} }, {}
    local by = {}
    for _, id in ipairs(ns.Order(results)) do
        local info = C_LFGList.GetSearchResultInfo(id)
        local out = info and FilteredOut(id, info, filter)
        if out then by[out] = true end
        if info and not out then
            if not sections or info.hasSelf then
                own[#own + 1] = id
            else
                local list = byCategory[info.numMembers <= 1 and types.CategorySolo or types.CategoryGroup]
                list[#list + 1] = id
            end
        end
    end
    for _, id in ipairs(own) do entries[#entries + 1] = { id = id, nested = false } end
    for _, category in ipairs({ types.CategorySolo, types.CategoryGroup }) do
        local ids = byCategory[category]
        if #ids > 0 then
            entries[#entries + 1] = { header = category, collapsed = collapsed[category] and true or false }
            if not collapsed[category] then
                for _, id in ipairs(ids) do entries[#entries + 1] = { id = id, nested = true } end
            end
        end
    end
    return entries, by
end

-- What our list says when it has no rows: Blizzard's words when the search
-- failed or found nothing, ours when our filters left every listing out.
-- nil while searching (Blizzard's spinner shows) or with rows to show.
-- b is Blizzard's browse frame, only read.
function ns.EmptyText(b, entries, by)
    if b.searching or #entries > 0 then return nil end
    if b.searchFailed then return LFG_LIST_SEARCH_FAILED end
    if b.totalResults == 0 or not next(by) then return LFG_LIST_NO_RESULTS_FOUND end
    local names = {}
    for _, key in ipairs({ "classes", "level", "statuses" }) do
        if by[key] then names[#names + 1] = key end
    end
    return ("Your filters hide all %d results (%s)."):format(#b.results, table.concat(names, ", "))
end

-------------------------------------------------------------------------------
-- The list. Everything below writes only to frames and tables this module made.

local holder, box, tooltip, whisper, invite, noCategory, empty
local collapsed, selected, seen, dirty, covered = {}, nil, nil, false, nil
local syncFilters -- redraws the dropdowns' labels and ticks from the settings
local rowID, headerType = {}, {} -- our own records of what each of our rows shows

local DELISTED = { r = 0.3, g = 0.3, b = 0.3 }
local ROLE_ICONS = {
    TANK = "groupfinder-icon-role-micro-tank",
    HEALER = "groupfinder-icon-role-micro-heal",
    DAMAGER = "groupfinder-icon-role-micro-dps",
}
local function Color(region, c) region:SetTextColor(c.r, c.g, c.b) end

-- Blizzard's LFGBrowseSearchEntry_Update, on our row. Not called itself: when
-- the row is under the mouse it opens Blizzard's shared listing tooltip, and
-- what we wrote there would taint it for Blizzard's own rows.
local function RenderRow(row, id)
    local info = C_LFGList.GetSearchResultInfo(id)
    if not info then return row:Hide() end
    row:Show()
    local solo, soloRoles = info.numMembers == 1, nil
    row.PartyIcon:SetShown(not solo)
    if solo then
        local member = C_LFGList.GetSearchResultPlayerInfo(id, 1)
        local known = member and member.classFilename and member.level and true or false
        row.ClassIcon:SetShown(known)
        row.Level:SetShown(known)
        if known then
            row.Level:SetText(LEVEL_ABBR .. " " .. member.level)
            row.ClassIcon:SetAtlas("groupfinder-icon-class-" .. member.classFilename:lower(), false)
        end
        row.Name:SetPoint("TOPLEFT", row.PartyIcon, "TOPLEFT", row.NameSoloOffsetX, row.NameSoloOffsetY)
        row.NewPlayerFriendlyIcon:SetPoint("LEFT", row.ClassIcon, "RIGHT", 2, 0)
        soloRoles = member and member.lfgRoles
    else
        row.Level:Hide()
        row.ClassIcon:Hide()
        row.Name:SetPoint("TOPLEFT", row.PartyIcon, "TOPRIGHT", row.NameGroupOffsetX, row.NameGroupOffsetY)
        row.NewPlayerFriendlyIcon:SetPoint("LEFT", row.DiscordIcon or row.Name, "RIGHT", 2, 0)
    end

    local entry, matching = C_LFGList.GetActiveEntryInfo(), {}
    if entry then
        for _, activityID in ipairs(entry.activityIDs) do
            if tContains(info.activityIDs, activityID) then matching[#matching + 1] = activityID end
        end
    end
    local shown = #matching > 0 and matching or info.activityIDs
    local activity
    if info.hasSelf then
        activity = LFG_SELF_LISTING
    elseif #shown == 1 then
        activity = LFGUtil_GetActivityInfoName(C_LFGList.GetActivityInfoTable(shown[1]))
    else
        activity = (#matching > 0 and LFGBROWSE_ACTIVITY_MATCHING_COUNT or LFGBROWSE_ACTIVITY_COUNT):format(#shown)
    end
    -- Greyed out when the activity filter leaves it out, as Blizzard's rows are.
    local pickedActivities, matches = LFGBrowseFrame.ActivityDropdown.selectedValues, true
    if #pickedActivities > 0 then
        matches = false
        for _, activityID in ipairs(info.activityIDs) do
            if tContains(pickedActivities, activityID) then matches = true break end
        end
    end

    local leader = C_LFGList.GetSearchResultLeaderInfo(id)
    local nameColor = leader and leader.classFilename and RAID_CLASS_COLORS[leader.classFilename] or NORMAL_FONT_COLOR
    local levelColor, activityColor = GRAY_FONT_COLOR, GRAY_FONT_COLOR
    if info.isDelisted or not matches then
        nameColor, levelColor, activityColor = DELISTED, DELISTED, DELISTED
    elseif info.hasSelf then
        activityColor = LIGHTGREEN_FONT_COLOR
    elseif #matching > 0 then
        activityColor = BRIGHTBLUE_FONT_COLOR
    end
    local maxWidth = row.NameMaxWidth
    row.Name:SetWidth(0)
    row.Name:SetText(info.leaderName)
    Color(row.Name, nameColor)
    if row.DiscordIcon then
        local discord = info.voiceMode == Enum.LFGEntryVoiceMode.Discord
        row.DiscordIcon:SetShown(discord)
        row.DiscordIcon:SetDesaturated(info.isDelisted)
        if discord then
            maxWidth = maxWidth - row.DiscordIcon:GetWidth() - 4
            row.Level:SetPoint("BOTTOMLEFT", row.DiscordIcon, "BOTTOMRIGHT", 4, 0)
        else
            row.Level:SetPoint("BOTTOMLEFT", row.Name, "BOTTOMRIGHT", 4, 0)
        end
    end
    Color(row.Level, levelColor)
    row.ClassIcon:SetDesaturated(info.isDelisted)
    -- The zone the player (a group's leader) is in, in light blue after the
    -- playstyle, or alone on that line without one. The listings are
    -- strangers, so the zone comes from the listing itself, not the roster; it
    -- changes when Blizzard sends an updated listing. Clients without a
    -- playstyle line put it after the activity. Both lines are capped to the
    -- name's width, cut off with "..." by the client.
    local first = C_LFGList.GetSearchResultPlayerInfo(id, 1)
    local zone = first and first.areaName ~= "" and first.areaName or nil
    local function Fit(label, text)
        label:SetWordWrap(false)
        label:SetWidth(0)
        label:SetText(text)
        if label:GetWidth() > row.NameMaxWidth then label:SetWidth(row.NameMaxWidth) end
    end
    if row.PlaystyleLabel then
        local playstyle = info.generalPlaystyle and GetGeneralPlaystyleString and GetGeneralPlaystyleString(info.generalPlaystyle)
        if playstyle == "" then playstyle = nil end
        local line = playstyle or ""
        if zone then line = playstyle and playstyle .. ZONE_COLOR .. " - " .. zone .. "|r" or ZONE_COLOR .. zone .. "|r" end
        Fit(row.PlaystyleLabel, line)
    elseif zone then
        activity = activity .. " - " .. zone
    end
    Fit(row.ActivityName, activity)
    Color(row.ActivityName, activityColor)
    row.NewPlayerFriendlyIcon:SetShown(info.newPlayerFriendly)
    if info.newPlayerFriendly then
        maxWidth = maxWidth - row.NewPlayerFriendlyIcon:GetWidth() - 1
    end
    row.NewPlayerFriendlyIcon:SetDesaturated(info.isDelisted)
    if row.Name:GetWidth() > maxWidth then row.Name:SetWidth(maxWidth) end

    -- Blizzard's role and count display only writes to the row it is given.
    local displayType, maxPlayers = LFGBrowseUtil_GetBestDisplayTypeForActivityIDs(info.activityIDs)
    LFGBrowseGroupDataDisplay_Update(row.DataDisplay, displayType, maxPlayers, C_LFGList.GetSearchResultMemberCounts(id),
        info.isDelisted, solo, soloRoles, info.comment, info.hasSelf)
    row.DataDisplay.DelistButton:Hide() -- its click runs Blizzard's delist and search; delist from the Listing tab
    row.Selected:SetShown(id == selected)
end

local function ShowTooltip(row, id)
    local info = C_LFGList.GetSearchResultInfo(id)
    if not info then return end
    tooltip:SetOwner(row, "ANCHOR_NONE")
    tooltip:SetPoint("TOPLEFT", row, "TOPRIGHT", 8, 0)
    for _, activityID in ipairs(info.activityIDs) do
        local activityInfo = C_LFGList.GetActivityInfoTable(activityID)
        if activityInfo then tooltip:AddLine(LFGUtil_GetActivityInfoName(activityInfo)) end
    end
    for i = 1, math.min(info.numMembers, 10) do
        local member = C_LFGList.GetSearchResultPlayerInfo(id, i)
        if member and member.name then
            local roles = ""
            for _, role in ipairs(ROLES) do
                local fills
                if info.numMembers > 1 then fills = member.assignedRole == role
                else fills = member.lfgRoles and member.lfgRoles[TICKS[role]] end
                if fills then roles = roles .. CreateAtlasMarkup(ROLE_ICONS[role], 14, 14) end
            end
            local c = RAID_CLASS_COLORS[member.classFilename] or NORMAL_FONT_COLOR
            local name = (member.isLeader and info.numMembers > 1 and CreateAtlasMarkup("groupfinder-icon-leader", 12, 12) or "") .. member.name
            local zone = member.areaName and member.areaName ~= "" and ZONE_COLOR .. member.areaName .. "|r  " or ""
            tooltip:AddDoubleLine(name, zone .. LEVEL_ABBR .. " " .. member.level .. " " .. roles, c.r, c.g, c.b, 1, 1, 1)
        end
    end
    if info.comment and info.comment ~= "" then
        tooltip:AddLine(LFG_LIST_COMMENT_FORMAT:format(info.comment), 1, 1, 1, true)
    end
    local counts = C_LFGList.GetSearchResultMemberCounts(id)
    if info.numMembers == 1 then
        tooltip:AddLine(LFG_LIST_TOOLTIP_MEMBERS_SIMPLE:format(info.numMembers))
    elseif counts then
        tooltip:AddLine(LFG_LIST_TOOLTIP_MEMBERS:format(info.numMembers, counts.TANK, counts.HEALER, counts.DAMAGER))
    end
    tooltip:Show()
end

local function UpdateButtons()
    local info = selected and C_LFGList.GetSearchResultInfo(selected)
    whisper:SetEnabled(info and true or false)
    -- As Blizzard's invite button: solo players, when you may invite.
    invite:SetEnabled(info and info.numMembers == 1
        and (not IsInGroup() or UnitIsGroupLeader("player") or UnitIsGroupAssistant("player")) and true or false)
end

local function Refresh()
    local b = LFGBrowseFrame
    local entries, by = {}, {}
    -- What Blizzard's UpdateResults shows a list for: no search running or failed.
    if not b.searching and not b.searchFailed and b.totalResults ~= 0 then
        entries, by = ns.Entries(b.results, collapsed, Settings())
    end
    local text = ns.EmptyText(b, entries, by)
    empty:SetText(text or "")
    empty:SetShown(text ~= nil)
    local kept
    for _, e in ipairs(entries) do
        if e.id and e.id == selected then kept = true end
    end
    local info = kept and C_LFGList.GetSearchResultInfo(selected)
    if not info or info.isDelisted then selected = nil end
    box:SetDataProvider(CreateDataProvider(entries), ScrollBoxConstants.RetainScrollPosition)
    UpdateButtons()
end

local function HeaderClick(header)
    local category = headerType[header]
    collapsed[category] = not collapsed[category] or nil
    dirty = true
end

local function InitHeader(header, e)
    headerType[header] = e.header
    header.CategoryLabel:SetText(e.header == LFGVanillaBrowseDividerType.CategorySolo
        and LFG_LIST_CATEGORY_SOLO_PLAYERS or LFG_LIST_CATEGORY_GROUPS)
    header.ExpandIcon:SetShown(e.collapsed)
    header.CollapseIcon:SetShown(not e.collapsed)
    header:SetScript("OnClick", HeaderClick)
end

local function RowClick(row, button)
    if button ~= "LeftButton" then return end -- no report menu: Blizzard's writes its menu state
    local id = rowID[row]
    local info = C_LFGList.GetSearchResultInfo(id)
    if not info or info.isDelisted or info.hasSelf then return end
    PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
    selected = selected ~= id and id or nil
    dirty = true
end

local function RowEnter(row)
    if not row.Selected:IsShown() then row.Highlight:Show() end
    ShowTooltip(row, rowID[row])
end

local function RowLeave(row)
    tooltip:Hide()
    row.Highlight:Hide()
end

-- Blizzard's row templates register for listing updates and click into
-- Blizzard's own selection; on our rows those are replaced by ours.
local function InitRow(row, e)
    rowID[row] = e.id
    row:UnregisterAllEvents()
    row:SetScript("OnEvent", nil)
    row:SetScript("OnClick", RowClick)
    row:SetScript("OnEnter", RowEnter)
    row:SetScript("OnLeave", RowLeave)
    RenderRow(row, e.id)
end

-- Ours over Blizzard's, or Blizzard's alone while listing data is secret or
-- the switch in /sui is off. Blizzard's empty-list text (NoResultsFound) sits
-- where our filter row is: ours says it below the row instead.
local function Cover(own)
    if own == covered then return end
    covered = own
    local b = LFGBrowseFrame
    for _, frame in ipairs({ b.ScrollBox, b.ScrollBar, b.SendMessageButton, b.GroupInviteButton, b.NoResultsFound }) do
        frame:SetAlpha(own and 0 or 1)
    end
    holder:SetShown(own)
    if not own then tooltip:Hide() end
end

-- Each frame while the browse tab shows. A new list from Blizzard (a search
-- started, finished or failed, or the tab opened) starts from the automatic
-- collapse; your own header clicks hold until then.
local function Update()
    local b = LFGBrowseFrame
    local own = Settings().enabled and not Hidden(b.results)
    Cover(own)
    if not own then seen = nil return end
    noCategory:SetShown(b.CategoryDropdown:GetValue() == 0)
    if not seen or seen.results ~= b.results or seen.searching ~= b.searching or seen.failed ~= b.searchFailed then
        seen = { results = b.results, searching = b.searching, failed = b.searchFailed }
        collapsed, selected, dirty = ns.AutoCollapse(), nil, true
    end
    if dirty then
        dirty = false
        Refresh()
    end
end

local function Setup()
    local b = LFGBrowseFrame
    local src, srcBar = b.ScrollBox, b.ScrollBar
    holder = CreateFrame("Frame", nil, b)
    holder:SetAllPoints()
    holder:SetFrameLevel(math.max(src:GetFrameLevel(), srcBar:GetFrameLevel(),
        b.SendMessageButton:GetFrameLevel(), b.GroupInviteButton:GetFrameLevel()) + 10)
    -- Keeps the mouse off Blizzard's invisible rows and scroll bar.
    local shield = CreateFrame("Frame", nil, holder)
    shield:SetFrameLevel(holder:GetFrameLevel()) -- under our rows, over Blizzard's
    shield:SetPoint("TOPLEFT", src, "TOPLEFT")
    shield:SetPoint("BOTTOMRIGHT", srcBar, "BOTTOMRIGHT")
    shield:EnableMouse(true)

    -- Laid out as Blizzard lays out its own (Blizzard_LFGVanilla_Browse.xml, OnLoad).
    local modern = LFGVANILLA_SETTING_MODERN_STYLE
    box = CreateFrame("Frame", nil, holder, "WowScrollBoxList")
    local bar = CreateFrame("EventFrame", nil, holder, modern and "MinimalScrollBar" or "WowClassicScrollBar")
    bar:SetPoint("TOPLEFT", box, "TOPRIGHT", modern and 2 or 0, modern and -4 or 4)
    bar:SetPoint("BOTTOMLEFT", box, "BOTTOMRIGHT", 0, modern and 2 or -5)
    -- Bottom padding: a header's background starts 8 below its top
    -- (LFGBrowseSearchEntryGroupingTemplate), so the list's first row sits 8
    -- under the list's top edge; scrolled to the end, the last row sits 8
    -- above its bottom edge. Rows' backgrounds reach their own bottoms.
    local view = CreateScrollBoxListLinearView(0, 8, 0, 0, 0)
    view:SetElementFactory(function(factory, e)
        if e.header then
            factory("LFGBrowseSearchEntryGroupingTemplate", InitHeader)
        else
            factory(e.nested and "LFGBrowseNestedSearchEntryTemplate" or "LFGBrowseSearchEntryTemplate", InitRow)
        end
    end)
    ScrollUtil.InitScrollBoxListWithScrollBar(box, bar, view)

    -- The filter row, where Blizzard's list starts; ours starts below it.
    -- Filters go left to right: AddFilter places each after the last, and Fit
    -- shrinks them all when the window is too narrow for their wanted widths.
    -- The second line is for the notice that Refresh needs a category: the
    -- three dropdowns leave no room beside them. A child of holder, so it
    -- hides with our list when the module steps aside.
    local FILTER_ROW, FILTER_GAP, FILTER_EDGE = 42, 8, 4
    local filterRow = CreateFrame("Frame", nil, holder)
    filterRow:SetPoint("TOPLEFT", src.AnchorOffsetLeft, src.AnchorOffsetTop)
    filterRow:SetPoint("TOPRIGHT", src.AnchorOffsetRight, src.AnchorOffsetTop)
    filterRow:SetHeight(FILTER_ROW)
    local filters, lastFilter = {}, nil
    local function AddFilter(widget, width)
        filters[#filters + 1] = { widget = widget, width = width }
        if lastFilter then widget:SetPoint("TOPLEFT", lastFilter, "TOPRIGHT", FILTER_GAP, 0)
        else widget:SetPoint("TOPLEFT", filterRow, "TOPLEFT", FILTER_EDGE, -1.5) end
        lastFilter = widget
    end
    -- A button's background reaches 8 past its sides, so the last one keeps 8 clear.
    local function Fit()
        local wanted = {}
        for i, f in ipairs(filters) do wanted[i] = f.width end
        for i, w in ipairs(ns.FitWidths(wanted, filterRow:GetWidth() - FILTER_EDGE - 8, FILTER_GAP)) do
            filters[i].widget:SetWidth(w)
        end
    end
    local syncs = {}
    syncFilters = function() for _, Sync in ipairs(syncs) do Sync() end end
    filterRow:SetScript("OnShow", function() Fit() syncFilters() end)

    -- A dropdown this module draws: a button that opens a menu of options.
    -- Not Blizzard's DropdownButton: that opens Blizzard's shared menu, whose
    -- pooled buttons ours would then have set up. Blizzard's category and
    -- activity dropdowns reuse them, so a category picked after our menu ran
    -- was saved tainted, and every search after it (Refresh too) had
    -- C_LFGList.Search() blocked, silently, until a reload.
    -- Drawn to look like Blizzard's category dropdown and its menu: the same
    -- atlases, fonts, offsets and insets as Forever's WowStyle1DropdownTemplate,
    -- MenuStyle1Mixin and MenuVariants (Blizzard_Menu/Mainline), copied as
    -- numbers; nothing of theirs is inherited or called.
    -- options: { text, checked(), toggle() }, or { divider = true } for a
    -- line between them (MenuVariants.CreateDivider's); Label(): the
    -- button's text. radio: one option is picked (radio buttons, a pick
    -- closes the menu); otherwise any number are ticked (check boxes, the
    -- menu stays open).
    local MENU_INSET, MENU_BOTTOM, ITEM, DIVIDER = 8, 15, 20, 13
    local function Dropdown(width, options, Label, radio)
        local button = CreateFrame("Button", nil, filterRow)
        button:SetSize(width, 25)
        local bg = button:CreateTexture(nil, "BACKGROUND")
        bg:SetAtlas("common-dropdown-textholder")
        bg:SetPoint("TOPLEFT", -8, 7)
        bg:SetPoint("BOTTOMRIGHT", 8, -9)
        local arrow = button:CreateTexture(nil, "OVERLAY")
        arrow:SetPoint("RIGHT", 1, -3)
        local text = button:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        text:SetPoint("LEFT", 9, 0)
        text:SetPoint("RIGHT", arrow, "LEFT", -2, 0)
        text:SetJustifyH("LEFT")
        text:SetWordWrap(false)
        button:SetFontString(text)

        local popup = CreateFrame("Frame", nil, button)
        popup:SetFrameStrata("DIALOG") -- before its items, which take it on
        popup:SetPoint("TOPLEFT", button, "BOTTOMLEFT", 0, -2)
        popup:EnableMouse(true)
        popup:Hide()
        local panel = popup:CreateTexture(nil, "BACKGROUND")
        panel:SetAtlas("common-dropdown-bg")
        panel:SetPoint("TOPLEFT", -10, 3)
        panel:SetPoint("BOTTOMRIGHT", 10, -3)
        panel:SetAlpha(0.925)

        -- The arrow's state, in Blizzard's order (GetWowStyle1ArrowButtonState).
        local over, down = false, false
        local function Arrow()
            local state = ""
            if over and down then state = "-pressedhover"
            elseif over then state = "-hover"
            elseif down then state = "-pressed"
            elseif popup:IsShown() then state = "-open" end
            arrow:SetAtlas("common-dropdown-a-button" .. state, true)
        end
        button:SetScript("OnEnter", function() over = true Arrow() end)
        button:SetScript("OnLeave", function() over = false Arrow() end)
        button:SetScript("OnMouseDown", function() down = true Arrow() end)
        button:SetScript("OnMouseUp", function() down = false Arrow() end)

        local items, widest, y = {}, 0, MENU_INSET
        local function Sync()
            for i, item in pairs(items) do item.mark:SetShown(options[i].checked() and true or false) end
            button:SetText(Label())
        end
        for i, option in ipairs(options) do
            if option.divider then
                local line = popup:CreateTexture(nil, "ARTWORK")
                line:SetTexture("Interface\\Common\\UI-TooltipDivider-Transparent")
                line:SetHeight(DIVIDER)
                line:SetPoint("TOPLEFT", MENU_INSET, -y)
                line:SetPoint("TOPRIGHT", -MENU_INSET, -y)
                y = y + DIVIDER
            else
                local item = CreateFrame("Button", nil, popup)
                item:SetHeight(ITEM)
                item:SetPoint("TOPLEFT", MENU_INSET, -y)
                item:SetPoint("TOPRIGHT", -MENU_INSET, -y)
                y = y + ITEM
                local hover = item:CreateTexture(nil, "HIGHLIGHT")
                hover:SetAllPoints()
                hover:SetColorTexture(1, 1, 1, 0.1)
                local box = item:CreateTexture(nil, "ARTWORK")
                item.mark = item:CreateTexture(nil, "OVERLAY")
                item.label = item:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
                if radio then
                    box:SetAtlas("common-dropdown-tickradial", true)
                    box:SetPoint("LEFT", -3, 0)
                    item.mark:SetAtlas("common-dropdown-icon-radialtick-yellow", true)
                    item.mark:SetPoint("TOPLEFT", box, "TOPLEFT")
                    item.label:SetPoint("LEFT", box, "RIGHT", 1, 0)
                else
                    box:SetAtlas("common-dropdown-ticksquare", true)
                    box:SetPoint("LEFT")
                    item.mark:SetAtlas("common-dropdown-icon-checkmark-yellow", true)
                    item.mark:SetPoint("CENTER", box, "CENTER", 2, 1)
                    item.label:SetPoint("LEFT", box, "RIGHT", 7, 1)
                end
                item.label:SetText(option.text)
                widest = math.max(widest, item.label:GetStringWidth())
                item:SetScript("OnClick", function()
                    option.toggle()
                    Sync()
                    dirty = true
                    if radio then popup:Hide() end
                end)
                items[i] = item
            end
        end
        -- As wide as the button, or as its widest item: icon, gap, text and
        -- Blizzard's 20 of padding, inside the insets.
        popup:SetSize(math.max(width, widest + 47 + 2 * MENU_INSET), y + MENU_BOTTOM)
        button:SetScript("OnClick", function()
            PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
            popup:SetShown(not popup:IsShown())
        end)
        -- A click anywhere else closes it.
        popup:SetScript("OnShow", function(self) self:RegisterEvent("GLOBAL_MOUSE_DOWN") Arrow() end)
        popup:SetScript("OnHide", function(self) self:UnregisterEvent("GLOBAL_MOUSE_DOWN") Arrow() end)
        popup:SetScript("OnEvent", function(self)
            if not self:IsMouseOver() and not button:IsMouseOver() then self:Hide() end
        end)
        Arrow()
        Sync()
        syncs[#syncs + 1] = Sync
        return button
    end

    -- Exclude classes: tick classes to hide every group and solo player with one of them.
    -- Every class ID the client knows. GetNumClasses() counts classes, not
    -- IDs: Classic has 9, with gaps at 6 and 10, so Druid is ID 11.
    -- ponytail: 20 covers Blizzard's highest ID today (13, Evoker); raise it if they pass it.
    local classes = {}
    for i = 1, math.max(GetNumClasses(), 20) do
        local name, file = GetClassInfo(i)
        if name and file then
            classes[#classes + 1] = {
                text = name,
                file = file,
                checked = function() return Settings().excludedClasses[file] end,
                toggle = function()
                    local excluded = Settings().excludedClasses
                    excluded[file] = not excluded[file] or nil
                end,
            }
        end
    end
    table.sort(classes, function(x, y) return x.text < y.text end)
    -- All, on top: ticked while every class is; ticking it ticks them all,
    -- unticking clears them. Not a saved key.
    local files = {}
    for _, class in ipairs(classes) do files[#files + 1] = class.file end
    local function allChecked()
        local excluded = Settings().excludedClasses
        for _, file in ipairs(files) do
            if not excluded[file] then return false end
        end
        return true
    end
    table.insert(classes, 1, {
        text = "All",
        checked = allChecked,
        toggle = function()
            local excluded = Settings().excludedClasses
            local on = not allChecked() or nil
            for _, file in ipairs(files) do excluded[file] = on end
        end,
    })
    AddFilter(Dropdown(160, classes, function()
        local n = 0
        for _ in pairs(Settings().excludedClasses) do n = n + 1 end
        return n > 0 and ("Exclude classes (%d)"):format(n) or "Exclude classes"
    end), 160)

    -- Level: one option picked, Any level by default.
    local levels = {}
    for _, option in ipairs(ns.LEVELS) do
        levels[#levels + 1] = {
            text = option.text,
            checked = function() return Settings().level == option.key end,
            toggle = function() Settings().level = option.key end,
        }
    end
    AddFilter(Dropdown(120, levels, function()
        for _, option in ipairs(ns.LEVELS) do
            if Settings().level == option.key then return option.text end
        end
        return ns.LEVELS[1].text -- a key saved by a later version
    end, true), 120)

    -- Group status: tick the statuses to see. Named as the client names them
    -- (the text under the dungeon name), our own words if it gives none.
    local statuses = {}
    for _, status in ipairs(ns.STATUSES) do
        local name = GetGeneralPlaystyleString and GetGeneralPlaystyleString(status.value)
        statuses[#statuses + 1] = {
            text = name ~= nil and name ~= "" and name or status.text,
            checked = function() return not Settings().hiddenStatuses[status.value] end,
            toggle = function() -- false, not nil: see the defaults
                local hidden = Settings().hiddenStatuses
                hidden[status.value] = not hidden[status.value]
            end,
        }
    end
    AddFilter(Dropdown(130, statuses, function()
        local n = 0
        for _, status in ipairs(ns.STATUSES) do
            if not Settings().hiddenStatuses[status.value] then n = n + 1 end
        end
        return n == #ns.STATUSES and "All statuses" or ("Statuses (%d of %d)"):format(n, #ns.STATUSES)
    end), 130)
    Fit()

    -- Blizzard's Refresh searches the category picked in Blizzard's dropdown
    -- and silently does nothing while none is (LFGBrowse_DoSearch): a list
    -- another addon searched for itself, or one left after Blizzard reset its
    -- dropdowns, shows with a dead Refresh. Said here instead. Only read.
    noCategory = filterRow:CreateFontString(nil, "ARTWORK", "GameFontRedSmall")
    noCategory:SetPoint("BOTTOMLEFT", filterRow, "BOTTOMLEFT", FILTER_EDGE, 2)
    noCategory:SetPoint("BOTTOMRIGHT", filterRow, "BOTTOMRIGHT", -FILTER_EDGE, 2)
    noCategory:SetJustifyH("LEFT")
    noCategory:SetText("Refresh needs a category")

    -- Where the list ends. Forever (Mainline Blizzard_LFGVanilla_Browse.xml):
    -- the inset is the whole lower panel, footer buttons included, and
    -- Blizzard's own list runs to 40 up, 4 under the tops of the buttons, with
    -- no edge. The edge Blizzard draws is BarMiddle, a full-width
    -- groupfinder-ScrollLine 61 up, the bar that also sits above the list; ours
    -- ends on its top, scroll bar too (it follows the list). BarMiddle's right
    -- is the frame's right. Classic has no BarMiddle: its list ends 102 up,
    -- just above its buttons (101), framed by its art, and ours ends there too.
    local function Bottom(right)
        if b.BarMiddle then return CreateAnchor("BOTTOMRIGHT", b.BarMiddle, "TOPRIGHT", right, 0) end
        return CreateAnchor("BOTTOMRIGHT", right, src.AnchorOffsetBottom)
    end
    local withBar = {
        CreateAnchor("TOPLEFT", src.AnchorOffsetLeft, src.AnchorOffsetTop - FILTER_ROW),
        Bottom(src.AnchorOffsetRight - src.ScrollBarWidth),
    }
    local withoutBar = { withBar[1], Bottom(src.AnchorOffsetRight) }
    ScrollUtil.AddManagedScrollBarVisibilityBehavior(box, bar, withBar, withoutBar)

    -- In the empty list, under the filter row, as wide as Blizzard's (240).
    empty = holder:CreateFontString(nil, "ARTWORK", "GameFontDisable")
    empty:SetPoint("TOP", box, "TOP", 0, -24)
    empty:SetWidth(240)

    tooltip = CreateFrame("GameTooltip", "ScarletUIBetterLFGTooltip", UIParent, "GameTooltipTemplate")
    local function Button(over, text, onClick)
        local button = CreateFrame("Button", nil, holder, "UIPanelButtonTemplate")
        button:SetAllPoints(over)
        button:SetText(text)
        button:SetScript("OnClick", onClick)
        return button
    end
    whisper = Button(b.SendMessageButton, SEND_MESSAGE, function()
        local info = selected and C_LFGList.GetSearchResultInfo(selected)
        if info then (ChatFrameUtil and ChatFrameUtil.SendTell or ChatFrame_SendTell)(info.leaderName) end
    end)
    invite = Button(b.GroupInviteButton, GROUP_INVITE, function()
        local info = selected and C_LFGList.GetSearchResultInfo(selected)
        if info then C_PartyInfo.InviteUnit(info.leaderName) end
    end)

    local driver = CreateFrame("Frame", nil, b) -- updates only while the tab shows
    driver:SetScript("OnUpdate", Update)
end

-- The standalone addon's filters (HealersFirstDB), copied into ours in each
-- session it is loaded, so the ones it last used carry over. In those
-- sessions this module is off and its switch greyed out, so nothing chosen
-- here is lost. Read as that addon reads them: 0.16's maxLevelOnly is Max level only, and
-- without hiddenStatuses (saved by 0.24, or never) the defaults stand.
-- 0.20's hidePlayers did nothing by 0.25 and is left behind.
function ns.Import(old)
    local settings = Settings()
    if type(old) ~= "table" then return end
    local excluded = {}
    for file, on in pairs(type(old.excludedClasses) == "table" and old.excludedClasses or {}) do
        if on then excluded[file] = true end
    end
    settings.excludedClasses = excluded
    settings.level = old.level or (old.maxLevelOnly and "max" or nil)
    if type(old.hiddenStatuses) == "table" then
        local hidden = settings.hiddenStatuses
        for _, status in ipairs(ns.STATUSES) do hidden[status.value] = false end
        for value, on in pairs(old.hiddenStatuses) do hidden[value] = on and true or false end
    end
end

local function Ready()
    return LFGBrowseFrame and LFGVanillaBrowseDividerType and LFGBrowseGroupDataDisplay_Update and true
end

-- Builds our list once the browse tab has loaded with the switch on, and
-- redraws it after a change in /sui or Restore Defaults; while the switch is
-- off, Update leaves Blizzard's list showing.
function ScarletUI:UpdateBetterLFG()
    if self.betterLFGStandalone ~= false then return end
    dirty = true
    if holder then
        syncFilters()
    elseif Settings().enabled and Ready() then
        Setup()
    end
end

function ScarletUI:SetupBetterLFG()
    if self.betterLFGStandalone ~= nil then -- Setup reruns after Restore Defaults
        self:UpdateBetterLFG()
        return
    end
    -- The standalone addon would restyle the same frame: it keeps it this session.
    self.betterLFGStandalone = self:IsAddOnLoaded("HealersFirst") or HealersFirstDB ~= nil
    if self.betterLFGStandalone then
        ns.Import(HealersFirstDB)
        self:Print("Better LFG is now part of Scarlet UI: disable the standalone add-on")
        return
    end
    -- The browse tab lives in a load-on-demand Blizzard addon. The other events
    -- change who fits where, so the list is redrawn on the next frame.
    local loader = CreateFrame("Frame")
    loader:RegisterEvent("ADDON_LOADED")
    for _, event in ipairs({ "GROUP_ROSTER_UPDATE", "PARTY_LEADER_CHANGED", "LFG_LIST_ACTIVE_ENTRY_UPDATE", "LFG_LIST_SEARCH_RESULT_UPDATED" }) do
        loader:RegisterEvent(event)
    end
    loader:SetScript("OnEvent", function(_, event)
        if event == "ADDON_LOADED" then self:UpdateBetterLFG() else dirty = true end
    end)
    self:UpdateBetterLFG()
end

-- /sui > Gameplay > Better LFG. The filters themselves are in the list's own
-- dropdowns, where they are used.
function ScarletUI:GetBetterLFGSettingsPage(database, order)
    return {
        name = "Better LFG",
        desc = "Looking for Group, sorted by role, with class, level and group status filters.",
        type = "group",
        order = order,
        args = {
            enabled = {
                name = "Better LFG",
                desc = function()
                    return "Sorts the Looking for Group list so players who fill a role your group is missing come first: tanks, then healers, then damage. Listed on your own, groups with a spot for your role come first. Adds three filters above the list: classes to leave out, level, and group statuses (Carry Offered is hidden until you tick it)."
                        .. (self.betterLFGStandalone and "\n\nThe separate Better LFG addon is running, so this is off until you disable that addon and /reload." or "")
                end,
                type = "toggle",
                width = 1.5,
                order = 0,
                disabled = function() return self.betterLFGStandalone end,
                get = function() return database.betterLFG.enabled end,
                set = function(_, value)
                    database.betterLFG.enabled = value
                    self:UpdateBetterLFG()
                end,
            },
        },
    }
end

-- Talent build guide, Forever only. A Talent Build button on the talent window
-- takes a build from Wowhead's Forever talent calculator, copied as plain text
-- or as a link, saved as pasted per character and specialization tab in
-- db.char.talentBuilds[spec group]. The talents the
-- build wants that aren't learned to its rank yet get a thin, dim border of
-- our own over Blizzard's button; the next one to learn (one per unspent
-- point) gets a bright pulsing border with a glow. The list beside the window
-- has a row per run of points in one talent, in the build's order. The first
-- row's talent, where the next point goes, gets a dot with a plus, which stays
-- until the build moves on to another talent; no other text on the buttons.
--
-- The plain text is matched by talent name: each line is checked against the
-- names the game gives this character's talents (in the client's language, so
-- an export in another language matches nothing). No positions are involved.
-- Wowhead documents none of the format. Its calculator's script (getBuildText
-- in TalentCalcClassic.js, read 2026-12-29) writes a "Priest Talents (21/5/0)"
-- line, the level needed, "Talented: 5/5" (the legacy perk, not a talent of
-- the class: skipped, by the name the game gives it), the build's link, then
-- per tree its name and "- <talent> 5/5: <description>" lines, final ranks
-- only. The order is in the link alone: it is taken from there when the link's
-- ranks are exactly the ones read by name. Text from elsewhere is read too, so:
--   A1 a talent's line starts with its name, maybe after a list marker
--      ("1.", "-", "*", a bullet, "Level 10:" in any language).
--   A2 its rank is the first number after the name, with at most one word
--      (and any spaces or punctuation) between ("5/5", "(5)", "Rank 5/5", "- 5/5"), or an "N/M" just before
--      the name. A name with no number and no words after it is one more rank.
--      Rank 0 (a talent not taken) is skipped.
--   A3 descriptions are lines of their own, or come after the rank; a line
--      that starts with a talent name followed by several words is a description.
--   A4 a learning order lists a talent once per rank. When every talent is on
--      one line only, the text has final ranks only: without a link that fits
--      them it shows without an order.
--   A5 an order comes before any summary: a line that doesn't raise a talent
--      past what the lines before gave it adds nothing.
-- Anything else (headers, totals, links, blank lines) is ignored, except a
-- line that looks like a talent ("3/5") but names none of this character's:
-- it is reported, and the rest is still saved.
--
-- The link, as far as it is read here (Wowhead documents none of it):
--   wowhead.com/<version>/talent-calc/<class>/<build>[/<order>]
--   <version>  "forever" or "forever-ptr"; other versions number talents differently.
--   <class>    the class file name in lower case ("warlock").
--   <build>    optional lowercase letters (not identified, ignored), then one
--              digit per talent: the rank picked. Up to three trees, split by
--              "-", left to right as the calculator draws them; within a tree
--              row by row, left to right. Trailing zeros are dropped. Anything
--              after the digits (such as "_t0") is ignored.
--   <order>    the learning order, one point per step: a digit 0-2
--              switches tree; a lowercase letter is one rank of talent N in
--              that tree, an uppercase one the rest of its ranks up to the
--              build's. N counts like the build's digits, by its place in
--              RANK_CHARS (FULL_CHARS for the uppercase ones): z comes before
--              x and y, and past the letters come digits and signs. Both are
--              the calculator script's own (ORDER_HASH_POSITIONS in Wowhead's
--              TalentCalcClassic.js, read 2026-12-21). An order that doesn't
--              add up to the build exactly is dropped and the build shows
--              without it.
-- The digits map to the client's own talent nodes by position: each tree is a
-- node group the window draws a header for, ordered left to right by its
-- nodes' posX, its nodes row by row, then by posX. Blizzard's window places
-- each button at posX/10, posY/10 pixels and has no grid, so a row is nodes
-- within ROW_SLACK of the row's top one: rows are 600 apart, and a node can
-- sit a few units off (a Forever warlock talent is at 3320, its row at 3330).
-- Checked against all 27 Forever trees. A link with more digits than a tree
-- has nodes, or a rank past a node's maximum, is refused.
local RANK_CHARS = "abcdefghjkmnpqrstvwzxyilou468-~!"
local FULL_CHARS = "ABCDEFGHJKMNPQRSTVWZXYILOU579_^."
local ROW_HEIGHT = 28 -- a row in the list beside the window
local ROW_PAD = 4 -- how far a row's highlight runs past its icon and count
-- "1 -> 5" in a row. A texture: the game's font has no arrow character.
local ARROW = " |TInterface\\ChatFrame\\ChatFrameExpandArrow:12:12|t "
local BAR_WIDTH = 22 -- room UIPanelScrollFrameTemplate's bar takes on the right
local ROW_SLACK = 300 -- half the 600 between rows, in node position units

local NOT_A_LINK = "That isn't a link from Wowhead's Forever talent calculator (wowhead.com/forever/talent-calc)."
local NO_POINTS = "That link has no talents picked."
local MISMATCH = "This link doesn't match your talent trees (%s). It may be from an older version of the calculator."
local ORDER_BROKEN = "This link's talent order couldn't be read, so only the build is shown."
local NO_ORDER = "This build has no talent order: talents with a green border can take a point now."
local NOTHING_FOUND = "No talents from this character's trees were found in that text. Copy the build as plain text from Wowhead's Forever talent calculator; its talent names must be in your game's language."
local UNREADABLE = "Your talents can't be read right now. Try again in a moment."

-- The order segment as { {tree, index, rank}, ... }, or nil when it doesn't
-- add up to the build exactly.
local function ParseOrder(text, trees)
    local order, taken, tree = {}, { {}, {}, {} }, 1
    for c in text:gmatch(".") do
        local one = RANK_CHARS:find(c, 1, true)
        local index = one or FULL_CHARS:find(c, 1, true)
        if c:find("[0-2]") then
            tree = tonumber(c) + 1
        elseif index then
            local target = trees[tree][index] or 0
            local have = taken[tree][index] or 0
            local to = one and have + 1 or target
            if have >= target or to > target then return end
            for rank = have + 1, to do order[#order + 1] = { tree, index, rank } end
            taken[tree][index] = to
        else
            return
        end
    end
    for t = 1, 3 do
        for index, rank in pairs(trees[t]) do
            if (taken[t][index] or 0) ~= rank then return end
        end
    end
    return order
end

-- Reads a pasted link. Pure: no game API. Returns { class = "warlock", trees
-- = { {2,5,...}, {...}, {...} }, counts = digits per tree, order = steps or
-- nil, orderBroken = true when the link had an order that couldn't be read },
-- or nil and a message.
function ScarletUI.ParseTalentLink(link)
    if type(link) ~= "string" then return nil, NOT_A_LINK end
    local version, class, build, orderText = link:match(
        "wowhead%.com/([%w%-]+)/talent%-calc/(%a+)/([^/?#%s]+)/?([^/?#%s]*)")
    if not version then
        if link:match("wowhead%.com/forever[%w%-]*/talent%-calc/%a+/?$") then return nil, NO_POINTS end
        return nil, NOT_A_LINK
    end
    if version ~= "forever" and version ~= "forever-ptr" then return nil, NOT_A_LINK end
    local digits = build:match("^%l*([%d%-]+)")
    if not digits then return nil, "That link's talents couldn't be read." end
    local trees, counts, points, parts = { {}, {}, {} }, { 0, 0, 0 }, 0, 0
    for part in (digits .. "-"):gmatch("([^%-]*)%-") do
        parts = parts + 1
        if parts > 3 then return nil, "That link's talents couldn't be read." end
        counts[parts] = #part
        for i = 1, #part do
            local rank = tonumber(part:sub(i, i))
            trees[parts][i] = rank
            points = points + rank
        end
    end
    if points == 0 then return nil, NO_POINTS end
    -- Drop the zeros: trees[t][i] is the rank wanted, nil for none.
    for _, tree in ipairs(trees) do
        for i, rank in pairs(tree) do if rank == 0 then tree[i] = nil end end
    end
    local result = { class = class:lower(), trees = trees, counts = counts }
    if orderText ~= "" then
        result.order = ParseOrder(orderText, trees)
        result.orderBroken = result.order == nil
    end
    return result
end

-- Plain-text helpers. Bullets and dashes a list may start with (• · – —):
-- stripped one by one, since other non-ASCII bytes start letters.
local BULLETS = { "\226\128\162", "\194\183", "\226\128\147", "\226\128\148" }
local function StripMarkers(s)
    repeat
        local before = s
        s = s:gsub("^[%s%p%d]+", "")
        for _, bullet in ipairs(BULLETS) do
            if s:sub(1, #bullet) == bullet then s = s:sub(#bullet + 1) end
        end
    until s == before
    return s
end
-- A line as quoted in a message: trimmed, at most about 40 bytes, no half
-- UTF-8 character at the cut, its pipes escaped so the status shows them as
-- typed instead of reading them as text codes.
local function Short(line)
    line = line:match("^%s*(.-)%s*$")
    if #line > 40 then line = line:sub(1, 40):gsub("[\192-\255][\128-\191]*$", "") .. "..." end
    return (line:gsub("|", "||"))
end
-- The longest name the line starts with, as a whole word.
local function FindTalent(body, candidates)
    local lower, best = body:lower(), nil
    for _, c in ipairs(candidates) do
        local n = #c.name
        if (not best or n > #best.name) and lower:sub(1, n) == c.name
            and not lower:sub(n + 1, n + 1):find("[%w\128-\255]") then
            best = c
        end
    end
    return best
end

-- Reads a pasted plain-text build (see A1 to A5 above). Pure: trees is
-- TreeNodes' result, NameOf(info) a talent's name or nil, perk the Talented
-- perk's name or nil (a line about it is skipped). Returns the same
-- shape as ParseTalentLink, keyed by TreeNodes' slots, plus unmatched (lines
-- that looked like talents but weren't, quoted for a message) and incomplete
-- (some node had no name yet); or nil and a message.
function ScarletUI.ParseTalentText(text, trees, NameOf, perk)
    local candidates, incomplete = {}, nil
    if not (issecretvalue and issecretvalue(perk)) and type(perk) == "string" and perk ~= "" then
        candidates[1] = { name = perk:lower(), isPerk = true }
    end
    for t = 1, 3 do
        for index, info in ipairs(trees[t] or {}) do
            local name = NameOf(info)
            if (issecretvalue and issecretvalue(name)) or type(name) ~= "string" or name == "" or name == "?" then
                incomplete = true
            else
                -- ponytail: first match wins; report ambiguity if a class ever
                -- has duplicate talent names.
                candidates[#candidates + 1] = { name = name:lower(), t = t, index = index, max = info.maxRanks }
            end
        end
    end
    local taken, lines, order, unmatched, hasOrder, first = { {}, {}, {} }, { {}, {}, {} }, {}, {}, false, nil
    for line in tostring(text):gmatch("[^\r\n]+") do
        line = line:gsub("||", "|")
        first = first or (line:find("%S") and Short(line))
        local body = StripMarkers(line)
        local c = FindTalent(body, candidates)
        if not c then
            local level = body:match("^%S+%s+%d+%s*%p*%s*") -- "Level 10:", in any language
            if level then
                body = StripMarkers(body:sub(#level + 1))
                c = FindTalent(body, candidates)
            end
        end
        if c and c.isPerk then
            -- Not one of the class's talents: nothing to read or report.
        elseif c then
            local rest, lead = body:sub(#c.name + 1), line:sub(1, #line - #body)
            local between, number = rest:match("^(%D-)(%d+)")
            local rank -- nil: one more rank; false: not a talent line
            local words = (between or ""):gsub("[%s%p]", "") -- an aligned column's padding doesn't count
            if number and #words <= 15 and select(2, between:gsub("[%a\128-\255]+", "")) <= 1 then
                rank = tonumber(number)
            elseif not rest:find("[%a\128-\255]") then
                rank = tonumber(lead:match("(%d+)%s*/%s*%d+%D*$")) -- "5/5 Improved Corruption"
            else
                rank = false -- a description that starts with a talent's name
            end
            if rank and rank > c.max then
                unmatched[#unmatched + 1] = ('"%s" (its maximum is %d)'):format(Short(line), c.max)
            elseif rank ~= false and rank ~= 0 then
                local have = taken[c.t][c.index] or 0
                local to = rank or have + 1
                lines[c.t][c.index] = (lines[c.t][c.index] or 0) + 1
                hasOrder = hasOrder or lines[c.t][c.index] > 1
                if to > have and to <= c.max then
                    for r = have + 1, to do order[#order + 1] = { c.t, c.index, r } end
                    taken[c.t][c.index] = to
                end
            end
        else
            -- A talent line by its look: an "N/M" with 1 <= N <= M <= 5 (no
            -- talent has more ranks) in its first 60 bytes, where a name
            -- ends; not part of a "41/7/3" split.
            local at, _, n, m = line:find("(%d+)%s*/%s*(%d+)")
            n, m = tonumber(n), tonumber(m)
            if n and at <= 60 and n >= 1 and n <= m and m <= 5 and not line:find("%d%s*/%s*%d+%s*/") then
                unmatched[#unmatched + 1] = '"' .. Short(line) .. '"'
            end
        end
    end
    if #order == 0 then
        return nil, NOTHING_FOUND .. (first and (' The first line was: "%s".'):format(first) or "")
    end
    if not hasOrder then
        local link = ScarletUI.ParseTalentLink(text)
        order = link and link.order
        for t = 1, order and 3 or 0 do
            for index, rank in pairs(link.trees[t]) do if taken[t][index] ~= rank then order = nil end end
            for index, rank in pairs(taken[t]) do if link.trees[t][index] ~= rank then order = nil end end
        end
    end
    return { trees = taken, counts = { 0, 0, 0 }, order = order,
        unmatched = unmatched, incomplete = incomplete }
end

-- The client's talent nodes per tree, left to right ({ {info, ...,
-- name = header}, ... }), or nil, or "secret" when a rank can't be read. Every
-- node the window shows counts, whatever the level or points spent.
local function TreeNodes(configID)
    local config = configID and C_Traits.GetConfigInfo(configID)
    local treeID = config and config.treeIDs and config.treeIDs[1]
    if not treeID then return end
    local trees, byGroup = { treeID = treeID }, {}
    for _, display in ipairs(C_Traits.GetGroupDisplayInfoByTreeID(treeID) or {}) do
        byGroup[display.groupID] = { name = display.displayName }
        trees[#trees + 1] = byGroup[display.groupID]
    end
    for _, nodeID in ipairs(C_Traits.GetTreeNodes(treeID) or {}) do
        local info = C_Traits.GetNodeInfo(configID, nodeID)
        if info and info.ID ~= 0 and info.isVisible then
            if issecretvalue and (issecretvalue(info.currentRank) or issecretvalue(info.canPurchaseRank)) then
                return "secret"
            end
            for _, group in ipairs(info.groupIDs or {}) do
                if byGroup[group] then table.insert(byGroup[group], info) break end
            end
        end
    end
    local function Left(nodes)
        local x = math.huge
        for _, info in ipairs(nodes) do x = math.min(x, info.posX) end
        return x
    end
    for _, nodes in ipairs(trees) do
        table.sort(nodes, function(a, b) return a.posY < b.posY end)
        local row, top = {}, nil
        for _, info in ipairs(nodes) do
            if not top or info.posY - top > ROW_SLACK then top = info.posY end
            row[info] = top
        end
        table.sort(nodes, function(a, b)
            if row[a] ~= row[b] then return row[a] < row[b] end
            return a.posX < b.posX
        end)
        nodes.left = Left(nodes)
    end
    table.sort(trees, function(a, b) return a.left < b.left end)
    return trees
end
ScarletUI.TalentTreeNodes = TreeNodes -- for the tests

local function ClassName(file)
    return LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[file] or file:sub(1, 1) .. file:sub(2):lower()
end

-- Whether a parsed build fits this character: true, or a message. trees (from
-- TreeNodes) is optional; without it only the class is checked.
-- A text build has no class: its names already tie it to this character.
function ScarletUI.CheckTalentBuild(build, classFile, trees)
    if build.class and build.class:upper() ~= classFile then
        return "That build is for a " .. ClassName(build.class:upper()) .. ". This character is a " .. ClassName(classFile) .. "."
    end
    if type(trees) == "table" then
        for t = 1, 3 do
            local nodes = trees[t] or {}
            local name = nodes.name or ("tree " .. t)
            local count = build.counts[t]
            if count > #nodes then
                return MISMATCH:format(("%s: link has %d talents, the game shows %d"):format(name, count, #nodes))
            end
            for index, rank in pairs(build.trees[t]) do
                if rank > nodes[index].maxRanks then
                    return MISMATCH:format(("%s: talent %d is rank %d in the link, its maximum is %d"):format(
                        name, index, rank, nodes[index].maxRanks))
                end
            end
        end
    end
    return true
end

-- Name and icon of a node's talent, from the client.
local spellCache = {}
local function Spell(configID, info)
    local cached = spellCache[info.ID]
    if cached then return cached[1], cached[2] end
    local entry = info.entryIDs and info.entryIDs[1]
    local entryInfo = entry and C_Traits.GetEntryInfo(configID, entry)
    local definition = entryInfo and C_Traits.GetDefinitionInfo(entryInfo.definitionID)
    local spellID = definition and definition.spellID
    local name = definition and definition.overrideName
    if (issecretvalue and issecretvalue(name)) or type(name) ~= "string" or name == "" then
        name = spellID and C_Spell.GetSpellName(spellID)
    end
    if not name or (issecretvalue and issecretvalue(name)) then return "?", nil end
    spellCache[info.ID] = { name, spellID and C_Spell.GetSpellTexture(spellID) }
    return spellCache[info.ID][1], spellCache[info.ID][2]
end

-- A saved build, link or text, read for this character. trees: TreeNodes'
-- result (nil or "secret" fail a text build).
local function IsLink(saved) return not saved:find("[\r\n]") and saved:find("wowhead%.com/") ~= nil end
local TALENTED = 1225474 -- the legacy perk's spell (TraitNode 110298, wago.tools build 1.60.1.71619)
local function ReadBuild(saved, trees, configID)
    if IsLink(saved) then return ScarletUI.ParseTalentLink(saved) end
    if type(trees) ~= "table" then return nil, UNREADABLE end
    return ScarletUI.ParseTalentText(saved, trees, function(info) return (Spell(configID, info)) end,
        C_Spell.GetSpellName(TALENTED))
end

local GOLD, DIM, GREEN, WHITE = { 1, 0.82, 0 }, { 0.8, 0.65, 0.1, 0.3 }, { 0.2, 1, 0.2 }, { 1, 1, 1 }
local GREY = { 0.6, 0.6, 0.6 }
local DARK = { 0.08, 0.06, 0.02 }
local BADGE_SIZE = 17 -- the dot where the next point goes: gold, dark rim and plus
local CIRCLE = "Interface\\CharacterFrame\\TempPortraitAlphaMask"
-- One edge per side, just outside the button, `size` pixels thick: anchor
-- points, the x offset in sizes, and the call that sets the thickness.
local EDGES = {
    { "BOTTOMLEFT", "TOPLEFT", -1, "BOTTOMRIGHT", "TOPRIGHT", 1, "SetHeight" },
    { "TOPLEFT", "BOTTOMLEFT", -1, "TOPRIGHT", "BOTTOMRIGHT", 1, "SetHeight" },
    { "TOPRIGHT", "TOPLEFT", 0, "BOTTOMRIGHT", "BOTTOMLEFT", 0, "SetWidth" },
    { "TOPLEFT", "TOPRIGHT", 0, "BOTTOMLEFT", "BOTTOMRIGHT", 0, "SetWidth" },
}

function ScarletUI:SetupTalentBuild()
    if self.talentBuildSupported or self:GetWoWVersion() ~= "FOREVER" or not (EventUtil and C_Traits
        and C_Traits.GetTreeNodes and C_Traits.GetGroupDisplayInfoByTreeID and C_SpecializationInfo
        and C_Traits.GetTreeCurrencyInfo and C_SpecializationInfo.GetCombatConfigIDForSpecGroup) then
        return
    end
    self.talentBuildSupported = true

    EventUtil.ContinueOnAddOnLoaded("Blizzard_PlayerSpells", function()
        local talents = PlayerSpellsFrame and PlayerSpellsFrame.TalentsFrame
        if not (talents and talents.GetTab and talents.GetTalentButtonByNodeID and talents.SearchBox) then return end

        -- Everything is ours, on a holder parented to PlayerSpellsFrame (as
        -- SpecGearSets). Blizzard's frames are only read and anchored to.
        local holder = CreateFrame("Frame", nil, PlayerSpellsFrame)
        self.talentBuildHolder = holder

        local button = CreateFrame("Button", nil, holder, "UIPanelButtonTemplate")
        button:SetSize(100, 22)
        button:SetText("Talent Build")
        button:SetPoint("RIGHT", talents.SearchBox, "LEFT", -8, 0)
        button:SetFrameLevel(talents.SearchBox:GetFrameLevel())
        button:SetScript("OnEnter", function()
            GameTooltip:SetOwner(button, "ANCHOR_BOTTOM")
            GameTooltip:SetText("Talent Build")
            GameTooltip:AddLine("Paste a build from Wowhead's Forever talent calculator.",
                1, 1, 1, true)
            GameTooltip:Show()
        end)
        button:SetScript("OnLeave", function() GameTooltip:Hide() end)
        self.talentBuildButton = button

        -- The paste popup. The dialog border template brings its own dark fill,
        -- inset to sit inside the border; a full-size fill would bleed past it.
        local popup = CreateFrame("Frame", nil, holder)
        popup:SetSize(420, 250)
        popup:SetPoint("TOPRIGHT", button, "BOTTOMRIGHT", 0, -4)
        popup:SetFrameStrata("DIALOG")
        popup:EnableMouse(true)
        popup:Hide()
        CreateFrame("Frame", nil, popup, "DialogBorderDarkTemplate")
        local title = popup:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        title:SetPoint("TOPLEFT", 14, -12)
        title:SetText("Wowhead Forever talent calculator: plain text or link")
        local close = CreateFrame("Button", nil, popup, "UIPanelCloseButton")
        close:SetPoint("TOPRIGHT", -2, -2)
        close:SetScript("OnClick", function() popup:Hide() end)
        -- A multi-line box in a scroll frame, all ours: the export runs to
        -- many lines. Clicking anywhere in it focuses the text.
        local scroll = CreateFrame("ScrollFrame", nil, popup, "UIPanelScrollFrameTemplate")
        scroll:SetSize(360, 110)
        scroll:SetPoint("TOPLEFT", 18, -36)
        scroll:EnableMouse(true)
        local fill = scroll:CreateTexture(nil, "BACKGROUND")
        fill:SetPoint("TOPLEFT", -4, 4)
        fill:SetPoint("BOTTOMRIGHT", 4, -4)
        fill:SetColorTexture(0, 0, 0, 0.5)
        local edit = CreateFrame("EditBox", nil, scroll)
        edit:SetMultiLine(true)
        edit:SetFontObject(ChatFontNormal)
        edit:SetSize(360, 110)
        edit:SetAutoFocus(false)
        edit:SetMaxLetters(0)
        scroll:SetScrollChild(edit)
        scroll:SetScript("OnMouseDown", function() edit:SetFocus() end)
        local status = popup:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        local save = CreateFrame("Button", nil, popup, "UIPanelButtonTemplate")
        save:SetSize(80, 22)
        save:SetPoint("BOTTOMRIGHT", -14, 10)
        -- Bounded above the buttons: room for five lines; the longest message takes four.
        status:SetPoint("TOPLEFT", 14, -154)
        status:SetPoint("BOTTOMRIGHT", save, "TOPRIGHT", 0, 4)
        status:SetJustifyH("LEFT")
        status:SetJustifyV("TOP")
        save:SetText("Save")
        local clear = CreateFrame("Button", nil, popup, "UIPanelButtonTemplate")
        clear:SetSize(80, 22)
        clear:SetPoint("RIGHT", save, "LEFT", -6, 0)
        clear:SetText("Clear")
        self.talentBuildPopup, self.talentBuildEdit, self.talentBuildStatus = popup, edit, status

        local function SetStatus(text, good)
            status:SetText(text)
            if good then status:SetTextColor(0.2, 1, 0.2) else status:SetTextColor(1, 0.3, 0.3) end
        end
        local function TabName() return talents:GetTab() == 2 and "Secondary" or "Primary" end
        local parsed = {} -- saved text -> ReadBuild's result, or false
        local function Save()
            local saved = strtrim(edit:GetText() or "")
            local configID = C_SpecializationInfo.GetCombatConfigIDForSpecGroup(talents:GetTab())
            local trees = TreeNodes(configID)
            local build, problem = ReadBuild(saved, trees, configID)
            if build then
                local ok = ScarletUI.CheckTalentBuild(build, select(2, UnitClass("player")), trees)
                if ok ~= true then problem = ok end
            end
            if problem then return SetStatus(problem) end
            self.db.char.talentBuilds[talents:GetTab()] = saved
            parsed[saved] = nil
            edit:ClearFocus()
            local missed = build.unmatched or {}
            if #missed > 0 then
                local text = ("Saved for %s. %d %s matched: %s"):format(TabName(), #missed,
                    #missed == 1 and "line wasn't" or "lines weren't", table.concat(missed, ", ", 1, math.min(#missed, 3)))
                SetStatus(text .. (#missed > 3 and (" and %d more."):format(#missed - 3) or "."))
            elseif build.orderBroken then
                SetStatus(ORDER_BROKEN)
            elseif not build.order then
                SetStatus("Saved for " .. TabName() .. ". " .. NO_ORDER, true)
            else
                SetStatus("Saved for " .. TabName() .. ".", true)
            end
            ScarletUI:UpdateTalentBuild()
            -- Saved: close. A broken order or unmatched lines stay open so the
            -- warning is read; the no-order hint shows in the panel anyway.
            if not build.orderBroken and #missed == 0 then popup:Hide() end
        end
        -- Save is the button only: Enter is a new line in this box.
        save:SetScript("OnClick", Save)
        edit:SetScript("OnEscapePressed", function() popup:Hide() end)
        clear:SetScript("OnClick", function()
            self.db.char.talentBuilds[talents:GetTab()] = nil
            edit:SetText("")
            SetStatus("Cleared the build for " .. TabName() .. ".", true)
            ScarletUI:UpdateTalentBuild()
        end)
        -- Filled for the tab shown, and again when the tab changes under it.
        local filledTab
        local function Fill()
            filledTab = talents:GetTab()
            edit:SetText(self.db.char.talentBuilds[filledTab] or "")
            SetStatus("")
        end
        popup:SetScript("OnShow", Fill)
        button:SetScript("OnClick", function() popup:SetShown(not popup:IsShown()) end)

        -- Click-through overlays: plain frames with no mouse, so clicks reach
        -- the talent buttons under them.
        local overlays, used = {}, 0
        local function Overlay()
            used = used + 1
            local o = overlays[used]
            if o then return o end
            o = CreateFrame("Frame", nil, holder)
            o.edges = {}
            for i = 1, #EDGES do o.edges[i] = o:CreateTexture(nil, "OVERLAY") end
            -- The next talent's soft glow: the action button ring, added.
            o.glow = o:CreateTexture(nil, "ARTWORK")
            o.glow:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
            o.glow:SetBlendMode("ADD")
            o.glow:SetVertexColor(1, 0.82, 0, 0.7)
            o.glow:SetPoint("CENTER")
            -- The dot, on the border at the top-right corner: a rim circle, a
            -- fill circle inside it, a plus.
            local badge = CreateFrame("Frame", nil, o)
            badge:SetSize(BADGE_SIZE, BADGE_SIZE)
            badge:SetPoint("CENTER", o, "TOPRIGHT", 2, 2)
            for i, key in ipairs({ "rim", "fill" }) do
                local circle = badge:CreateTexture(nil, "ARTWORK", nil, i)
                local size = BADGE_SIZE - (i - 1) * 3
                circle:SetSize(size, size)
                circle:SetColorTexture(unpack(i == 1 and DARK or GOLD))
                circle:SetPoint("CENTER")
                local mask = badge:CreateMaskTexture()
                mask:SetTexture(CIRCLE, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
                mask:SetAllPoints(circle)
                circle:AddMaskTexture(mask)
                badge[key] = circle
            end
            badge.plus = badge:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
            badge.plus:SetPoint("CENTER", 0.5, 0)
            badge.plus:SetShadowOffset(0, 0)
            badge.plus:SetText("+")
            badge.plus:SetTextColor(unpack(DARK))
            o.badge = badge
            -- The pulse fades the border and glow, not the dot, which stays readable.
            o.pulse = o:CreateAnimationGroup()
            o.pulse:SetLooping("BOUNCE")
            for _, region in ipairs({ o.glow, unpack(o.edges) }) do
                local fade = o.pulse:CreateAnimation("Alpha")
                fade:SetTarget(region)
                fade:SetFromAlpha(1)
                fade:SetToAlpha(0.35)
                fade:SetDuration(0.6)
            end
            overlays[used] = o
            return o
        end
        self.talentBuildOverlays = overlays
        local function Border(o, size, color)
            if o.size ~= size then
                o.size = size
                for i, spec in ipairs(EDGES) do
                    local edge = o.edges[i]
                    edge:ClearAllPoints()
                    edge:SetPoint(spec[1], o, spec[2], spec[3] * size, 0)
                    edge:SetPoint(spec[4], o, spec[5], spec[6] * size, 0)
                    edge[spec[7]](edge, size)
                end
            end
            for _, edge in ipairs(o.edges) do edge:SetColorTexture(unpack(color)) end
        end

        -- The upcoming steps, beside the window.
        -- ponytail: can go off-screen when the window sits at the right edge;
        -- clamp it or move it inside the window if that bothers anyone.
        local panel = CreateFrame("Frame", nil, holder)
        panel:SetSize(230, 40)
        panel:SetPoint("TOPLEFT", PlayerSpellsFrame, "TOPRIGHT", 4, -60)
        panel:Hide()
        CreateFrame("Frame", nil, panel, "DialogBorderDarkTemplate")
        local panelTitle = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        panelTitle:SetPoint("TOPLEFT", 12, -10)
        panelTitle:SetText("Talent Build")
        local note = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        note:SetPoint("TOPLEFT", 12, -28)
        note:SetWidth(206)
        note:SetJustifyH("LEFT")
        -- Everything left to take, in a scroll frame of our own: the panel grows
        -- with the list up to the talent window's height, then the list
        -- scrolls (the template's wheel and bar, the bar only when needed).
        local list = CreateFrame("ScrollFrame", nil, panel, "UIPanelScrollFrameTemplate")
        list:SetPoint("TOPLEFT", 12 - ROW_PAD, -28)
        list.scrollBarHideable = true -- the template hides its bar with nothing to scroll
        local content = CreateFrame("Frame", nil, list)
        list:SetScrollChild(content)
        local rows = {}
        local function Row(i)
            local row = rows[i]
            if row then return row end
            row = CreateFrame("Frame", nil, content)
            row:SetHeight(ROW_HEIGHT - 1)
            row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_HEIGHT)
            row:SetPoint("TOPRIGHT", 0, -(i - 1) * ROW_HEIGHT)
            row.icon = row:CreateTexture(nil, "ARTWORK")
            row.icon:SetSize(16, 16)
            row.icon:SetPoint("LEFT", ROW_PAD, 0)
            row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            row.count = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            row.count:SetPoint("RIGHT", -ROW_PAD, 0)
            row.text:SetPoint("LEFT", row.icon, "RIGHT", 4, 0)
            row.text:SetPoint("RIGHT", row.count, "LEFT", -6, 0)
            row.text:SetJustifyH("LEFT")
            row.text:SetWordWrap(false)
            if i == 1 then -- the next talent to take: a gold bar fading out to the right
                row.bar = row:CreateTexture(nil, "BACKGROUND")
                row.bar:SetAllPoints()
                row.bar:SetColorTexture(1, 1, 1)
                row.bar:SetGradient("HORIZONTAL", CreateColor(1, 0.82, 0, 0.5), CreateColor(1, 0.82, 0, 0))
            end
            rows[i] = row
            return row
        end
        self.talentBuildPanel, self.talentBuildRows, self.talentBuildNote = panel, rows, note
        self.talentBuildList = list

        -- Sizes the panel for `count` rows. It sits 60 below the window's top
        -- until its bottom would pass the window's; then it moves up, and at
        -- the window's full height it scrolls. key: tab, build and points left;
        -- a new one (a talent learned, another tab or build) or a panel shown
        -- again starts at the top, where the next talent is; otherwise the
        -- player's scroll stays.
        local lastKey
        local function ShowRows(count, key)
            local window = math.max(PlayerSpellsFrame:GetHeight() or 0, 120)
            local height = math.min(40 + count * ROW_HEIGHT, window)
            local scrolls = 40 + count * ROW_HEIGHT > window
            local width = 206 + 2 * ROW_PAD - (scrolls and BAR_WIDTH + ROW_PAD or 0)
            list:SetSize(width, height - 40)
            content:SetSize(width, count * ROW_HEIGHT)
            list:EnableMouseWheel(scrolls)
            if type(list.ScrollBar) == "table" then list.ScrollBar:SetShown(scrolls) end
            if key ~= lastKey or not panel:IsShown() then list:SetVerticalScroll(0) end
            lastKey = key
            for i = count + 1, #rows do rows[i]:Hide() end
            note:Hide()
            list:Show()
            panel:ClearAllPoints()
            panel:SetPoint("TOPLEFT", PlayerSpellsFrame, "TOPRIGHT", 4, -math.min(60, window - height))
            panel:SetHeight(height)
            panel:Show()
        end

        local function ShowNote(text, r, g, b)
            list:Hide()
            lastKey = nil
            panel:ClearAllPoints()
            panel:SetPoint("TOPLEFT", PlayerSpellsFrame, "TOPRIGHT", 4, -60)
            note:SetText(text)
            note:SetTextColor(r or 1, g or 1, b or 1)
            note:Show()
            panel:SetHeight(40 + note:GetStringHeight())
            panel:Show()
        end

        -- Hides the overlays past the first `keep`. The ones kept aren't
        -- hidden in between, so the next talent's pulse runs on.
        local function Release(keep)
            for i = keep + 1, #overlays do overlays[i].pulse:Stop(); overlays[i]:Hide() end
        end
        local function HideHighlights()
            Release(0)
            panel:Hide()
        end

        local function Refresh()
            local db = self.db
            used = 0
            if not (db.global.talentBuild and talents:IsVisible() and not talents:IsInspecting()) then
                popup:Hide()
                button:Hide()
                HideHighlights()
                return
            end
            button:Show()
            local tab = talents:GetTab()
            if popup:IsShown() and filledTab ~= tab then Fill() end
            local saved = db.char.talentBuilds[tab]
            if not saved then return HideHighlights() end
            local configID = C_SpecializationInfo.GetCombatConfigIDForSpecGroup(tab)
            local trees = TreeNodes(configID)
            if trees == "secret" then return end -- keep what's shown
            if not trees then return HideHighlights() end
            -- Both tabs are one class, so the text alone keys the cache. A text
            -- read before every talent had its name is read again.
            -- ponytail: a text that never matches (or a node that never gets a
            -- name) is re-read on every poll; cache per session if it shows up.
            local build = parsed[saved]
            if build == nil then
                build = ReadBuild(saved, trees, configID) or false
                if IsLink(saved) or (build and not build.incomplete) then parsed[saved] = build end
            end
            if not build then return HideHighlights() end
            local ok = ScarletUI.CheckTalentBuild(build, select(2, UnitClass("player")), trees)
            if ok ~= true then
                Release(0)
                return ShowNote(ok, 1, 0.3, 0.3)
            end

            -- Unspent points: canPurchaseRank alone ignores them, so Blizzard's
            -- buttons also check the tree currency the node costs
            -- (TalentFrameBaseMixin:CanAfford), staged changes included. The
            -- window's "Unspent Talents" shows the first one; take the one a
            -- build talent costs, else that. nil when the client gives none:
            -- then canPurchaseRank decides alone.
            local function Node(t, index) return trees[t][index] end
            local points
            local currencies = C_Traits.GetTreeCurrencyInfo(configID, trees.treeID, false)
            if currencies and currencies[1] then
                local sample -- any build talent: a tree's talents cost the same currency
                for t = 1, 3 do
                    local index = next(build.trees[t])
                    if index then sample = Node(t, index) break end
                end
                local costs = sample and C_Traits.GetNodeCost and C_Traits.GetNodeCost(configID, sample.ID)
                local costID = costs and costs[1] and costs[1].ID
                local pick = currencies[1]
                if costID and not (issecretvalue and issecretvalue(costID)) then
                    for _, currency in ipairs(currencies) do
                        if currency.traitCurrencyID == costID then pick = currency end
                    end
                end
                points = pick.quantity
                if issecretvalue and issecretvalue(points) then return end -- keep what's shown
            end
            local function CanSpend(info) return info.canPurchaseRank and (points == nil or points > 0) end

            -- soon: the nodes of the next steps not taken, one per unspent
            -- point and at least one; a talent counts once. runs: the steps
            -- not taken, those one after another in the same talent joined,
            -- a row each. current: the first row's node, where the next point goes.
            local soon, current = {}, nil
            if build.order then
                local pending, runs = 0, {} -- pending: steps not taken so far
                for _, step in ipairs(build.order) do
                    local info = Node(step[1], step[2])
                    if info.currentRank < step[3] then
                        pending = pending + 1
                        local run = runs[#runs]
                        if not run or run.info ~= info then
                            run = { info = info, first = pending, from = step[3] - 1, target = build.trees[step[1]][step[2]] }
                            runs[#runs + 1] = run
                        end
                        run.to = step[3]
                    end
                end
                current = runs[1] and runs[1].info
                for i, run in ipairs(runs) do
                    local info = run.info
                    local isNext = run.first <= math.max(points or 0, 1)
                    if isNext then soon[info] = true end
                    local row = Row(i)
                    local name, icon = Spell(configID, info)
                    -- From no rank: the rank it reaches of the build's; else the ranks it goes from and to.
                    local count = run.from == 0 and run.to .. "/" .. run.target or run.from .. ARROW .. run.to
                    if CanSpend(info) and (points == nil or run.first <= points) then count = "now  " .. count end
                    row.icon:SetTexture(icon)
                    row.text:SetText(("%d. %s"):format(i, name))
                    row.text:SetTextColor(unpack(isNext and GOLD or WHITE))
                    row.count:SetText(count)
                    row.count:SetTextColor(unpack(isNext and GOLD or GREY))
                    row:Show()
                end
                if pending == 0 then
                    ShowNote("Build complete.", unpack(GREEN))
                else
                    ShowRows(#runs, tab .. ":" .. saved .. ":" .. pending)
                end
            else
                ShowNote(NO_ORDER)
            end

            for t = 1, 3 do
                for index, target in pairs(build.trees[t]) do
                    local info = Node(t, index)
                    local talentButton = info.currentRank < target and talents:GetTalentButtonByNodeID(info.ID)
                    if talentButton and talentButton:IsVisible() then
                        local o = Overlay()
                        o:ClearAllPoints()
                        o:SetAllPoints(talentButton)
                        o:SetFrameLevel(talentButton:GetFrameLevel() + 5)
                        local isNext = soon[info] == true
                        if isNext then
                            Border(o, 3, GOLD)
                        elseif not build.order and CanSpend(info) then
                            Border(o, 2, GREEN)
                        else
                            Border(o, 1, DIM)
                        end
                        o.glow:SetSize(talentButton:GetWidth() * 1.75, talentButton:GetHeight() * 1.75)
                        o.glow:SetShown(isNext)
                        o.badge:SetFrameLevel(o:GetFrameLevel() + 1)
                        o.badge:SetShown(info == current)
                        if not isNext then
                            o.pulse:Stop()
                        elseif not o.pulse:IsPlaying() then
                            o.pulse:Play()
                        end
                        o:Show()
                    end
                end
            end
            Release(used)
        end
        self.talentBuildRefresh = Refresh

        -- ponytail: polls ~50 GetNodeInfo 5x/s while the window is open; switch
        -- to TRAIT_* events if it shows up in profiling.
        local elapsed = 0
        holder:SetScript("OnUpdate", function(_, delta)
            elapsed = elapsed + delta
            if elapsed < 0.2 then return end
            elapsed = 0
            Refresh()
        end)
        Refresh()
    end)
end

function ScarletUI:UpdateTalentBuild()
    if self.talentBuildRefresh then self.talentBuildRefresh() end
end

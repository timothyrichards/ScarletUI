-- Run from the addon root: lua tests/talent-build.lua
-- The talent build guide (Modules/TalentBuild.lua): reading a Wowhead Forever
-- talent-calc link into a build and its learning order, mapping its digits to
-- the client's talent nodes by position, and the highlights over the talent
-- window: only build talents below their rank, the next steps (one per
-- unspent point) bright and the rest dim, a dot with a plus on the list's
-- first talent only and no other text, the list a row per run
-- of points in one talent, in order, with "now" only for an unspent point, click-through overlays of our
-- own, no hooks or writes on Blizzard's frames. Also the plain-text export,
-- matched by the client's talent names. The example link and texts live only here.
local mock = dofile("tests/mock.lua")
local function noop() end

local EXAMPLE = "https://www.wowhead.com/forever/talent-calc/warlock/vgakgd25500323135201351-00050002-03_t0/0Cbbb1DH0FjGbbKaqRaStMHN2bbb"
local NO_ORDER_LINK = "https://www.wowhead.com/forever/talent-calc/warlock/vgakgd25500323135201351-00050002-03_t0"

-- 0/34/17, a feral druid: the calculator letters the tree's 20th talent z.
local DRUID = "https://www.wowhead.com/forever/talent-calc/druid/vgakgd-50232002123112125011-05533000001_t0/1ACDjHKpQnmrSmmTzw2BEDCm1E"
-- The same link with x for z: the 21st talent of a tree that has 20.
local DRUID_BROKEN = DRUID:gsub("Tzw", "Txw")

local version = "FOREVER"
ScarletUI = {
    GetWoWVersion = function() return version end,
    db = { global = { talentBuild = true }, char = { talentBuilds = {} } },
}
dofile("Modules/TalentBuild.lua")
local Parse, Check = ScarletUI.ParseTalentLink, ScarletUI.CheckTalentBuild

local function Same(a, b, what)
    for i = 1, math.max(#a, #b) do
        assert((a[i] or 0) == (b[i] or 0), what .. ": position " .. i .. " is " .. tostring(a[i]) .. ", wanted " .. tostring(b[i]))
    end
end

-- 1. The example: 41/7/3, 51 steps from level 10.
local build = assert(Parse(EXAMPLE))
assert(build.class == "warlock" and not build.orderBroken)
Same(build.trees[1], { 2, 5, 5, 0, 0, 3, 2, 3, 1, 3, 5, 2, 0, 1, 3, 5, 1 }, "tree 1")
Same(build.trees[2], { 0, 0, 0, 5, 0, 0, 0, 2 }, "tree 2")
Same(build.trees[3], { 0, 3 }, "tree 3")
local order = build.order
assert(order and #order == 51, "51 steps")
local function Step(i, tree, index, rank)
    local s = order[i]
    assert(s[1] == tree and s[2] == index and s[3] == rank,
        ("step %d is %d/%d/%d, wanted %d/%d/%d"):format(i, s[1], s[2], s[3], tree, index, rank))
end
for r = 1, 5 do Step(r, 1, 3, r) end
for r = 1, 3 do Step(5 + r, 1, 2, r) end
for r = 1, 5 do Step(8 + r, 2, 4, r) end
for r = 1, 2 do Step(13 + r, 2, 8, r) end
for r = 1, 3 do Step(15 + r, 1, 6, r) end
for r = 1, 3 do Step(48 + r, 3, 2, r) end
local steps = { {}, {}, {} }
for _, s in ipairs(order) do steps[s[1]][s[2]] = (steps[s[1]][s[2]] or 0) + 1 end
for t = 1, 3 do Same(steps[t], build.trees[t], "steps per talent in tree " .. t) end

-- 2. Other shapes of the same link.
local plain = assert(Parse(NO_ORDER_LINK))
assert(plain.order == nil and not plain.orderBroken)
Same(plain.trees[1], build.trees[1], "no-order tree 1")
assert(Parse(EXAMPLE:gsub("/forever/", "/forever-ptr/")).order)
assert(#Parse(EXAMPLE:gsub("^https://", "")).order == 51)
assert(#Parse("  " .. EXAMPLE .. "  ").order == 51)

-- 3. Another class parses, and is refused for this character.
local mage = assert(Parse(EXAMPLE:gsub("/warlock/", "/mage/")))
local message = Check(mage, "WARLOCK")
assert(type(message) == "string" and message:find("Mage") and message:find("Warlock"), tostring(message))
LOCALIZED_CLASS_NAMES_MALE = { MAGE = "Magier", WARLOCK = "Hexenmeister" }
assert(Check(mage, "WARLOCK"):find("Magier"))
assert(Check(build, "WARLOCK") == true)

-- 4. Garbage gives nil and a message, never an error.
for _, bad in ipairs({
    "", "hello", 42,
    "https://www.wowhead.com/classic/talent-calc/warlock/25500323135201351-00050002-03",
    "https://www.wowhead.com/forever/talent-calc/warlock/abc",
    "https://www.wowhead.com/forever/talent-calc/warlock/1-1-1-1",
    "https://www.wowhead.com/forever/talent-calc/warlock/000-0",
    "https://www.wowhead.com/forever/talent-calc/warlock",
    "https://www.wowhead.com/forever/talent-calc/warlock/",
}) do
    local result, why = Parse(bad)
    assert(result == nil and type(why) == "string" and why ~= "", "accepted " .. tostring(bad))
end
-- A bad order keeps the build and drops the order.
for _, bad in ipairs({ "!!!", "0Z", "0C", "0cccccc", "3C", "0Cbbb1DH0FjGbbKaqRaStMHN2bb" }) do
    local result = assert(Parse(NO_ORDER_LINK .. "/" .. bad))
    assert(result.order == nil and result.orderBroken, "kept order " .. bad)
    Same(result.trees[1], build.trees[1], "tree 1 with bad order " .. bad)
end

-- 4a. The druid link's whole order, as tree.talent.rank from the build's
-- digits. Same steps as the calculator's own readOrderHash gives for it.
do
    local druid = assert(Parse(DRUID))
    Same(druid.trees[1], {}, "druid tree 1")
    Same(druid.trees[2], { 5, 0, 2, 3, 2, 0, 0, 2, 1, 2, 3, 1, 1, 2, 1, 2, 5, 0, 1, 1 }, "druid tree 2")
    Same(druid.trees[3], { 0, 5, 5, 3, 3, 0, 0, 0, 0, 0, 1 }, "druid tree 3")
    assert(druid.order and not druid.orderBroken, "druid order dropped")
    -- Runs of points: tree, talent, ranks from and to.
    local want, steps = {}, {}
    for _, run in ipairs({
        { 2, 1, 1, 5 }, { 2, 3, 1, 2 }, { 2, 4, 1, 3 }, { 2, 9, 1, 1 }, { 2, 8, 1, 2 }, { 2, 10, 1, 2 },
        { 2, 13, 1, 1 }, { 2, 14, 1, 2 }, { 2, 12, 1, 1 }, { 2, 11, 1, 1 }, { 2, 15, 1, 1 }, { 2, 16, 1, 2 },
        { 2, 11, 2, 3 }, { 2, 17, 1, 5 }, { 2, 20, 1, 1 }, { 2, 19, 1, 1 },
        { 3, 2, 1, 5 }, { 3, 5, 1, 3 }, { 3, 4, 1, 3 }, { 3, 3, 1, 5 }, { 3, 11, 1, 1 }, { 2, 5, 1, 2 },
    }) do
        for rank = run[3], run[4] do want[#want + 1] = run[1] .. "." .. run[2] .. "." .. rank end
    end
    local sums = { {}, {}, {} }
    for i, s in ipairs(druid.order) do
        steps[i] = table.concat(s, ".")
        sums[s[1]][s[2]] = (sums[s[1]][s[2]] or 0) + 1
    end
    assert(#steps == 51 and table.concat(steps, " ") == table.concat(want, " "), "druid order: " .. table.concat(steps, " "))
    for t = 1, 3 do Same(sums[t], druid.trees[t], "druid steps per talent in tree " .. t) end
    local broken = assert(Parse(DRUID_BROKEN))
    assert(broken.order == nil and broken.orderBroken, "kept a broken druid order")
    Same(broken.trees[2], druid.trees[2], "broken druid link's tree 2")
    -- Every place in a tree, in the calculator's sequence, one rank and full.
    for places, rank in pairs({ ["abcdefghjkmnpqrstvwzxyilou468-~!"] = 1, ["ABCDEFGHJKMNPQRSTVWZXYILOU579_^."] = 2 }) do
        for i = 1, #places do
            local one = Parse("wowhead.com/forever/talent-calc/druid/" .. ("0"):rep(i - 1) .. rank .. "/0" .. places:sub(i, i))
            assert(one.order and #one.order == rank and one.order[1][2] == i, "place " .. i .. " of " .. places)
        end
    end
end

-- 4b. Plain text, matched by name. Hand-made trees; the names are the game's,
-- plus "Shadow"/"Shadow Mastery" and "Talent10" for the matching rules.
local Text = ScarletUI.ParseTalentText
local function T(name, max) return { name = name, maxRanks = max } end
local named = {
    { T("Improved Corruption", 5), T("Amplify Curse", 1), T("Curse of Exhaustion", 1),
        T("Improved Curse of Agony", 2), T("Curse of Agony", 1) },
    { T("Demonic Embrace", 5), T("Talent10", 5) },
    { T("Shadow", 1), T("Shadow Mastery", 5) },
}
local function NameOf(info) return info.name end
local function Steps(result)
    local out = {}
    for _, s in ipairs(result.order) do out[#out + 1] = table.concat(s, ".") end
    return table.concat(out, " ")
end
-- An order: a talent per rank, level prefixes, descriptions, a summary after.
local ORDER_TEXT = [[
Warlock - Affliction
Affliction (7)
1. Improved Corruption 1/5
Reduces the casting time of your Corruption spell by 0.4 sec.
2. Improved Corruption 2/5
3. Improved Corruption 3/5
4. Improved Corruption 4/5
5. Improved Corruption 5/5
Level 15: Demonic Embrace 1/5
Increases your total Stamina by 3% but reduces your total Spirit by 1%.
Level 20: Amplify Curse 1/1
Increases the effect of your next Curse of Weakness or Curse of Agony by 50%.
Improved Corruption 5/5]]
local fromText = assert(Text(ORDER_TEXT, named, NameOf))
assert(Steps(fromText) == "1.1.1 1.1.2 1.1.3 1.1.4 1.1.5 2.1.1 1.2.1", Steps(fromText))
assert(fromText.trees[1][1] == 5 and fromText.trees[2][1] == 1 and #fromText.unmatched == 0)
assert(Check(fromText, "WARLOCK", named) == true, "a text build has no class to check")
-- Final ranks only: no order. Rank 0 is a talent not taken; a description
-- naming a talent mid-line adds nothing.
fromText = assert(Text([[
Improved Corruption - Rank 5/5
Reduces the casting time of your Corruption spell by 2 sec, and also that of Curse of Exhaustion 1/1.
Curse of Exhaustion (1/1)
Reduces the target's movement speed by 30% for 12 sec.
Improved Curse of Agony: 2/2
Amplify Curse 0/1
Increases the effect of your next curse.]], named, NameOf))
assert(fromText.order == nil and #fromText.unmatched == 0)
Same(fromText.trees[1], { 5, 0, 1, 2 }, "final ranks")
-- Longest name and whole words: Shadow Mastery isn't Shadow, Talent103 isn't Talent10.
fromText = assert(Text("Shadow Mastery 5/5\nShadow 1/1\nTalent103 1/5", named, NameOf))
Same(fromText.trees[3], { 1, 5 }, "longest match")
assert(fromText.trees[2][2] == nil and fromText.unmatched[1] == '"Talent103 1/5"', fromText.unmatched[1])
-- Unmatched lines are reported; the rest is kept.
fromText = assert(Text("Improved Corruption 5/5\nVerbesserte Verderbnis 5/5\nAmplify Curse 3/1\nPoints: 51/51\nSplit 41/7/3", named, NameOf))
assert(fromText.trees[1][1] == 5 and fromText.trees[1][2] == nil and #fromText.unmatched == 2)
assert(fromText.unmatched[1] == '"Verbesserte Verderbnis 5/5"', fromText.unmatched[1])
assert(fromText.unmatched[2] == '"Amplify Curse 3/1" (its maximum is 1)', fromText.unmatched[2])
-- Line breaks, pipes, list markers, a rank before the name, a link line.
fromText = assert(Text("\226\128\162 Improved Corruption 2/5\r\n- Curse of Exhaustion 1/1\r\n12) Demonic Embrace (3)\r\n"
    .. "|| Improved Curse of Agony 1/2\r\n2/2 Improved Curse of Agony\r\n" .. EXAMPLE .. "\r\n", named, NameOf))
assert(fromText.trees[1][1] == 2 and fromText.trees[1][3] == 1 and fromText.trees[2][1] == 3 and #fromText.unmatched == 0)
assert(fromText.trees[1][4] == 2 and fromText.order, "two lines for one talent: an order")
-- An aligned rank column: padding before the rank, however wide.
fromText = assert(Text("Improved Corruption" .. (" "):rep(17) .. "5/5\nAmplify Curse ........................ 1/1", named, NameOf))
assert(fromText.trees[1][1] == 5 and fromText.trees[1][2] == 1, "padded rank column")
-- Quoted lines keep their pipes escaped: no text codes in the status.
fromText = assert(Text("Amplify Curse 1/1\n||cffff0000Fluch||r 1/1", named, NameOf))
assert(fromText.unmatched[1] == '"||cffff0000Fluch||r 1/1"', fromText.unmatched[1])
assert(select(2, Text("a|b 1/9", named, NameOf)):find('"a||b 1/9"', 1, true))
-- A name alone on its line is one more rank.
fromText = assert(Text("Improved Corruption\nImproved Corruption\nAmplify Curse", named, NameOf))
assert(Steps(fromText) == "1.1.1 1.1.2 1.2.1", Steps(fromText))
-- A description that starts with a talent's name is skipped.
fromText = assert(Text("Curse of Exhaustion reduces the target's speed by 30%.\nAmplify Curse 1/1", named, NameOf))
assert(fromText.trees[1][3] == nil and fromText.trees[1][2] == 1)
-- Nothing matched: nil, a message naming the language and the first line.
for _, bad in ipairs({ "Verbesserte Verderbnis 5/5\nFluch der Erschöpfung 1/1", "", "\n\n", "hello\nworld" }) do
    local result, why = Text(bad, named, NameOf)
    assert(result == nil and why:find("game's language"), "accepted " .. bad)
end
assert(select(2, Text("  hello  \nworld", named, NameOf)):find('The first line was: "hello".', 1, true))
assert(select(2, Text(("x"):rep(60), named, NameOf)):find('"' .. ("x"):rep(40) .. '..."', 1, true))
-- Names the client can't give yet are skipped, never compared.
for _, missing in ipairs({ false, "?", mock.SECRET }) do
    fromText = assert(Text("Improved Corruption 5/5\nAmplify Curse 1/1", named, function(info)
        if info.name == "Amplify Curse" then return missing or nil end
        return info.name
    end))
    assert(fromText.incomplete and fromText.trees[1][1] == 5 and fromText.trees[1][2] == nil)
end

-- 5. Forever's real trees (game data, tests/talent-trees-forever.lua), as a
-- level 10 character sees them: nothing learned, nothing purchasable, every
-- node in its tree group and its tier groups. Affliction's Amplify Curse sits
-- at posY 3320, its row at 3330: it must still count third in its row.
local REAL = dofile("tests/talent-trees-forever.lua")
local function RealTrees(class)
    local data = REAL[class]
    local byID, ids = {}, {}
    for _, n in ipairs(data.nodes) do byID[n[1]] = n; ids[#ids + 1] = n[1] end
    C_Traits = {
        GetConfigInfo = function() return { treeIDs = { data.treeID } } end,
        GetGroupDisplayInfoByTreeID = function() return data.groups end,
        GetTreeNodes = function() return ids end,
        GetNodeInfo = function(_, id)
            local n = byID[id]
            return { ID = id, isVisible = true, posX = n[2], posY = n[3], maxRanks = n[4], spellID = n[5],
                groupIDs = n[6], currentRank = 0, canPurchaseRank = false }
        end,
    }
    return assert(ScarletUI.TalentTreeNodes(1))
end
local lock = RealTrees("warlock")
assert(lock[1].name == "Affliction" and lock[2].name == "Demonology" and lock[3].name == "Destruction")
assert(#lock[1] == 17 and #lock[2] == 19 and #lock[3] == 16)
local maxRanks = {}
for i, info in ipairs(lock[1]) do maxRanks[i] = info.maxRanks end
Same(maxRanks, { 2, 5, 5, 2, 2, 3, 2, 3, 1, 3, 5, 2, 1, 1, 3, 5, 1 }, "Affliction's ranks")
assert(lock[1][9].spellID == 18288, "Amplify Curse third in its row")
assert(Check(build, "WARLOCK", lock) == true)
-- The order's first steps land on the right talents.
for i, spell in ipairs({ 17810, 17810, 17810, 17810, 17810, 18174, 18174, 18174, -- Improved Corruption, Suppression
    18769, 18769, 18769, 18769, 18769, 1225214, 1225214, 403511, 403511, 403511 }) do -- Unholy Power, Demonic Energies, Improved Drains
    local s = order[i]
    assert(lock[s[1]][s[2]].spellID == spell, "step " .. i .. " is spell " .. lock[s[1]][s[2]].spellID)
end
-- Two other classes: 10/0/41 frost mage, 11/0/40 retribution paladin; the
-- 41st point is the bottom talent.
for _, case in ipairs({
    { "mage", "MAGE", "wowhead.com/forever/talent-calc/mage/vgakgd050203--253532333121331001", 18 },
    { "paladin", "PALADIN", "wowhead.com/forever/talent-calc/paladin/vgakgd050150--55233321201301351", 17 },
}) do
    local trees, other = RealTrees(case[1]), assert(Parse(case[3]))
    assert(Check(other, case[2], trees) == true, case[1])
    local bottom = 0
    for _, info in ipairs(trees[3]) do bottom = math.max(bottom, info.posY) end
    assert(#trees[3] == case[4] and trees[3][case[4]].posY == bottom, case[1] .. ": last talent not the bottom one")
end
-- A mismatch says which tree and why.
local mage = RealTrees("mage")
message = Check(assert(Parse("wowhead.com/forever/talent-calc/mage/vgakgd050303")), "MAGE", mage)
assert(message:find("Arcane: talent 4 is rank 3 in the link, its maximum is 2", 1, true), message)
message = Check(assert(Parse("wowhead.com/forever/talent-calc/warlock/vgakgd255003231352013510")), "WARLOCK", lock)
assert(message:find("Affliction: link has 18 talents, the game shows 17", 1, true), message)

-- 6. The client's talent trees: three node groups whose headers are listed in
-- another order than they're drawn, nodes listed shuffled, four to a row,
-- some a few units off their row's posY as in the game.
local SIZES = { 17, 20, 16 }
local LEFT = { 0, 4000, 8000 } -- tree t's x offset
local GROUP = { 11, 22, 33 }
local ranks, purchasable, unspent, noCurrency = {}, {}, 0, false
local listed = {}
for t = 1, 3 do
    for n = 1, SIZES[t] do listed[#listed + 1] = t * 100 + n end
end
for i = #listed, 2, -1 do -- a fixed shuffle
    local j = (i * 7) % i + 1
    listed[i], listed[j] = listed[j], listed[i]
end
listed[#listed + 1] = 999 -- a hidden node
C_Traits = {
    GetConfigInfo = function(configID) return configID and { treeIDs = { 500 + configID } } or nil end,
    GetGroupDisplayInfoByTreeID = function() return { { groupID = GROUP[2] }, { groupID = 99 }, { groupID = GROUP[3] }, { groupID = GROUP[1] } } end,
    GetTreeNodes = function() return listed end,
    GetNodeInfo = function(_, id)
        if id == 999 then return { ID = id, isVisible = false, posX = 0, posY = 0, groupIDs = { GROUP[1] } } end
        local t, n = math.floor(id / 100), id % 100
        return {
            ID = id, isVisible = true, maxRanks = 5, currentRank = ranks[id] or 0, canPurchaseRank = purchasable[id] or false,
            posX = LEFT[t] + ((n - 1) % 4) * 600, posY = 2130 + math.floor((n - 1) / 4) * 600 - (n % 3) * 10,
            groupIDs = { GROUP[t] }, entryIDs = { id },
        }
    end,
    GetEntryInfo = function(_, entry) return { definitionID = entry } end,
    -- Talent 117 is named by its definition alone, with no spell.
    GetDefinitionInfo = function(definition)
        if definition == 117 then return { overrideName = "Override117" } end
        return { spellID = definition }
    end,
    GetTreeCurrencyInfo = function(configID, treeID, excludeStaged)
        assert(treeID == 500 + configID and excludeStaged == false)
        if noCurrency then return {} end
        -- Another currency first: the points are the one talents cost.
        return { { traitCurrencyID = 7, quantity = 99 }, { traitCurrencyID = 2, quantity = unspent } }
    end,
    GetNodeCost = function(configID, nodeID)
        assert(configID and nodeID)
        return { { ID = 2, amount = 1 } }
    end,
}
C_Spell = { GetSpellName = function(id) return "Talent" .. id end, GetSpellTexture = function(id) return assert(id, "texture of no spell") end }
C_SpecializationInfo = { GetCombatConfigIDForSpecGroup = function(group) return group end }
UnitClass = function() return "Warlock", "WARLOCK" end

-- 7. Forever's talent window, guarded: any write to it would taint it.
local hooked = {}
local hook = hooksecurefunc
hooksecurefunc = function(target, ...) hooked[#hooked + 1] = target; return hook(target, ...) end
GameTooltip = { SetOwner = noop, SetText = noop, AddLine = noop, Show = noop, Hide = noop }
EventUtil = { ContinueOnAddOnLoaded = function(_, fn) fn() end }
PlayerSpellsFrame = CreateFrame("Frame", "PlayerSpellsFrame", UIParent)
PlayerSpellsFrame:SetSize(660, 500) -- the panel stops at its height
local talents = CreateFrame("Frame", nil, PlayerSpellsFrame)
talents.SearchBox = CreateFrame("EditBox", nil, talents)
local tab, inspecting = 1, false
local buttons = {}
for t = 1, 3 do
    for n = 1, SIZES[t] do buttons[t * 100 + n] = CreateFrame("Button", nil, talents) end
end
function talents:GetTab() return tab end
function talents:IsInspecting() return inspecting end
function talents:GetTalentButtonByNodeID(id) return buttons[id] end
local function Guard(t)
    local meta = getmetatable(t)
    return setmetatable(t, { __index = meta.__index,
        __newindex = function(_, k) error("wrote a Blizzard frame field " .. tostring(k), 2) end })
end
PlayerSpellsFrame.TalentsFrame = talents
Guard(talents); Guard(PlayerSpellsFrame); Guard(talents.SearchBox)
for _, b in pairs(buttons) do Guard(b) end

-- The size check. The position mapping itself (rows, then columns; trees by
-- their x position, not their header order) shows in the highlights below.
local nodeTrees = { {}, {}, {} }
for t = 1, 3 do
    for n = 1, SIZES[t] do nodeTrees[t][n] = { maxRanks = 5 } end
end
assert(Check(build, "WARLOCK", nodeTrees) == true)
local tooMany = assert(Parse("wowhead.com/forever/talent-calc/warlock/0-0-00000000000000001"))
assert(Check(tooMany, "WARLOCK", nodeTrees):find("doesn't match"), "a digit past the tree's nodes")
nodeTrees[1][2].maxRanks = 3
assert(Check(build, "WARLOCK", nodeTrees):find("doesn't match"), "a rank past the node's maximum")

version = "FOREVER"
ScarletUI:SetupTalentBuild()
assert(ScarletUI.talentBuildSupported and ScarletUI.talentBuildButton)
local db = ScarletUI.db
local button, popup, edit, status = ScarletUI.talentBuildButton, ScarletUI.talentBuildPopup, ScarletUI.talentBuildEdit, ScarletUI.talentBuildStatus
local overlays, panel, rows = ScarletUI.talentBuildOverlays, ScarletUI.talentBuildPanel, ScarletUI.talentBuildRows
-- Saving is the Save button: Enter is a new line in the multi-line box.
local saveButton
for _, f in ipairs(mock.frames) do if f.parent == popup and f.text == "Save" then saveButton = f end end
local function Save() saveButton.scripts.OnClick(saveButton) end
assert(edit.parent.kind == "ScrollFrame" and edit.scrollFrame == edit.parent and edit.scripts.OnEnterPressed == nil)

local function Refresh() ScarletUI:UpdateTalentBuild() end
-- Shown overlays by node ID.
local function Shown()
    local byNode = {}
    for _, o in ipairs(overlays) do
        if o.shown then
            local node
            for id, b in pairs(buttons) do if o.allPoints == b then node = id end end
            assert(node, "an overlay not on a talent button")
            byNode[node] = o
        end
    end
    return byNode
end
local function Count(t) local n = 0 for _ in pairs(t) do n = n + 1 end return n end
local function IsGreen(o) return o.edges[1].color[1] == 0.2 and o.edges[1].color[2] == 1 end
-- The next step: a thick gold border with the glow. Everything else: thin, dim, no glow.
local function IsNext(o)
    return o.edges[1].color[1] == 1 and o.edges[1].color[2] == 0.82 and o.size == 3 and o.glow.shown
end
local function IsDim(o) return o.size == 1 and o.edges[1].color[4] <= 0.3 and not o.glow.shown end
local function Next(byNode)
    local list = {}
    for id, o in pairs(byNode) do if IsNext(o) then list[#list + 1] = id end end
    table.sort(list)
    return table.concat(list, " ")
end
-- A row as "1. Name 1 > 5": its name and its count, the arrow texture as ">".
CreateColor = function(...) return { ... } end
local function Row(i)
    return rows[i] and rows[i].shown and rows[i].text.text .. " " .. rows[i].count.text:gsub("|T.-|t", ">")
end
-- The nodes with a dot: a dark plus on gold, on the next talent only.
local function Badges(byNode)
    local list = {}
    for id, o in pairs(byNode) do
        local b = o.badge
        if b.shown then
            assert(b.plus.text == "+" and b.plus.textColor[1] < 0.2 and b.fill.color[1] == 1 and b.fill.color[2] == 0.82)
            assert(not b.mouse and next(b.scripts) == nil and b.parent == o, "badge not click-through")
            list[#list + 1] = id
        end
    end
    return table.concat(list, " ")
end
local function IsGoldRow(i) return rows[i].text.textColor[1] == 1 and rows[i].text.textColor[2] == 0.82 end

-- No saved link: only the button.
Refresh()
assert(button.shown and not panel.shown and Count(Shown()) == 0)

-- Save from the popup: the example, for the Primary tab.
button.scripts.OnClick(button)
assert(popup.shown)
edit:SetText(EXAMPLE)
Save()
assert(db.char.talentBuilds[1] == EXAMPLE and db.char.talentBuilds[2] == nil)
assert(status.text:find("Primary"), status.text)
assert(not popup.shown, "a saved build closes the popup")
local shown = Shown()
-- Every build talent is below its rank: 14 + 2 + 1 talents.
assert(Count(shown) == 17, Count(shown))
assert(Next(shown) == "103" and IsDim(shown[102]) and IsDim(shown[204]))
assert(shown[104] == nil and shown[201] == nil, "talents outside the build stay as they are")
assert(panel.shown and Row(1) == "1. Talent103 5/5", Row(1))
assert(Row(2) == "2. Talent102 3/5" and rows[8].shown and IsGoldRow(1) and not IsGoldRow(2), Row(2))
assert(rows[1].bar and not rows[2].bar, "only the first row is highlighted")
-- Each run of the order is one row, in the order's sequence; a talent the
-- build comes back to has a later row of its own.
local runs = {}
for _, step in ipairs(build.order) do
    local id, last = step[1] * 100 + step[2], runs[#runs]
    if last and last.id == id then last.to = step[3] else runs[#runs + 1] = { id = id, from = step[3] - 1, to = step[3] } end
end
local seen, back = {}, 0
for i, run in ipairs(runs) do
    local name = run.id == 117 and "Override117" or "Talent" .. run.id
    local count = run.from == 0 and run.to .. "/" .. build.trees[math.floor(run.id / 100)][run.id % 100] or run.from .. " > " .. run.to
    assert(Row(i) == i .. ". " .. name .. " " .. count, Row(i))
    if seen[run.id] then back = back + 1 end
    seen[run.id] = true
end
assert(#runs == 19 and back == 2, #runs .. " rows, " .. back .. " returns")
-- Everything left is listed, not just the first few rows. They are taller
-- than the window: the panel takes the window's height, top to bottom, and
-- the list scrolls with the wheel and a bar, starting at the top.
local list = ScarletUI.talentBuildList
local wheel
function list:SetVerticalScroll(offset) self.offset = offset end
function list:EnableMouseWheel(on) wheel = on end
list.ScrollBar = CreateFrame("Slider", nil, list)
list.offset = 300 -- the window closed while scrolled: it opens at the top
talents:Hide(); Refresh()
assert(not panel.shown)
talents:Show(); Refresh()
assert(Row(19) == "19. Talent302 3/3" and rows[20] == nil, tostring(Row(19)))
assert(rows[1].parent == list:GetScrollChild() and list.parent == panel)
assert(panel.height == 500 and select(5, panel:GetPoint()) == 0, panel.height)
assert(list.height == 460 and list:GetScrollChild().height == 19 * 28, list.height .. " " .. tostring(list:GetScrollChild().height))
assert(wheel == true and list.ScrollBar.shown and list.offset == 0)
-- The player's scroll stays across refreshes while the list is the same.
list.offset = 300
Refresh()
assert(list.offset == 300, "a refresh scrolled the list back")
-- Another tab, or another build, with as many points left starts at the top too.
db.char.talentBuilds[2] = EXAMPLE
tab = 2
Refresh()
assert(Row(19) and list.offset == 0, "another tab kept the scroll")
list.offset = 300
db.char.talentBuilds[2] = EXAMPLE:gsub("^https://", "")
Refresh()
assert(Row(19) and list.offset == 0, "another build kept the scroll")
db.char.talentBuilds[2], tab = nil, 1
Refresh()
-- Click-through, ours, over the button, no text on it.
for _, o in pairs(shown) do
    assert(o.parent == ScarletUI.talentBuildHolder and not o.mouse and next(o.scripts) == nil)
    assert(o.level > 10)
end
for _, f in ipairs(mock.frames) do
    for _, o in ipairs(overlays) do
        assert(not (f.parent == o and f.kind == "FontString"), "text on an overlay")
        assert(not (f.parent == o.badge and f.kind == "FontString" and f ~= o.badge.plus), "more text on a badge")
    end
end
-- One dot, on the first row's talent.
assert(Badges(shown) == "103", Badges(shown))
-- The next talent's pulse runs on across refreshes instead of restarting.
local pulse, plays = shown[103].pulse, 0
function pulse:Play() self.playing = true; plays = plays + 1 end
function pulse:Stop() self.playing = false end
function pulse:IsPlaying() return self.playing end
Refresh(); Refresh()
assert(plays == 1 and Shown()[103] == shown[103], "pulse restarted")
-- "now" needs an unspent point, not just canPurchaseRank.
purchasable[103] = true
Refresh()
assert(Row(1) == "1. Talent103 5/5", "now with no unspent point: " .. Row(1))
unspent = 1
Refresh()
assert(Row(1) == "1. Talent103 now  5/5" and Row(2) == "2. Talent102 3/5", Row(1))
assert(Next(Shown()) == "103")
-- Three points: all in the first row's talent; seven: the next talent too, gold
-- in the list, but no "now" where no point can go.
unspent = 3
Refresh()
assert(Row(1) == "1. Talent103 now  5/5" and IsGoldRow(1) and not IsGoldRow(2))
assert(Next(Shown()) == "103", Next(Shown()))
unspent = 7
Refresh()
assert(Next(Shown()) == "102 103" and Row(2) == "2. Talent102 3/5" and IsGoldRow(2) and not IsGoldRow(3), Next(Shown()))
assert(Badges(Shown()) == "103", "one dot, however many points: " .. Badges(Shown()))
assert(plays == 1, "the first talent's pulse restarted")
-- No currency from the client: canPurchaseRank decides alone, one next step.
unspent, noCurrency = 0, true
Refresh()
assert(Row(1) == "1. Talent103 now  5/5" and Row(2) == "2. Talent102 3/5" and Next(Shown()) == "103", Row(1))
noCurrency = false
assert(Badges(Shown()) == "103")
unspent = 0

-- Points spent: the next step is the first one not taken, even out of order.
ranks[103], ranks[102] = 2, 5
Refresh()
shown = Shown()
assert(Next(shown) == "103" and Row(1) == "1. Talent103 2 > 5" and Row(2) == "2. Talent204 5/5", "2 of 5 taken: three left")
assert(Badges(shown) == "103", "the dot stays while the talent wants more points")
assert(shown[102] == nil, "a talent at its rank stays as it is")
ranks[103] = 5
ranks[104] = 2 -- outside the build
Refresh()
shown = Shown()
assert(Next(shown) == "204" and shown[104] == nil and shown[103] == nil)
-- Points past the order don't matter: the order skips what's taken.
assert(Row(1) == "1. Talent204 5/5", Row(1))
-- Rows of one point and of several. The dot has moved on with the list.
ranks[204], ranks[208] = 4, 1
Refresh()
shown = Shown()
assert(Badges(shown) == "204", Badges(shown))
assert(Row(1) == "1. Talent204 4 > 5" and Row(2) == "2. Talent208 1 > 2" and Row(3) == "3. Talent106 3/3", Row(3))
assert(Next(shown) == "204" and IsDim(shown[208]))
ranks[204], ranks[208] = nil, nil

-- Few rows left: the panel is as tall as its rows, 60 below the window's
-- top, with no wheel or bar. Learning a talent updates the list and scrolls
-- back to the top, where the next talent is, though the row count stays.
local kept = {}
for id, rank in pairs(ranks) do kept[id] = rank end
list.offset = 300
for t = 1, 3 do
    for index, target in pairs(build.trees[t]) do ranks[t * 100 + index] = target end
end
ranks[302] = 0
Refresh()
assert(Row(1) == "1. Talent302 3/3" and not Row(2), tostring(Row(2)))
assert(panel.height == 68 and select(5, panel:GetPoint()) == -60, panel.height)
assert(wheel == false and not list.ScrollBar.shown and list.offset == 0 and IsGoldRow(1))
for rank = 1, 2 do
    ranks[302], list.offset = rank, 300
    Refresh()
    assert(Row(1) == "1. Talent302 " .. rank .. " > 3" and not Row(2) and IsGoldRow(1), Row(1))
    assert(panel.height == 68 and list.offset == 0, "a point spent kept the scroll")
end
-- A talent the build comes back to: the dot is on the first row's talent.
ranks[101], ranks[115], ranks[302] = 0, 1, 3
Refresh()
assert(Row(1) == "1. Talent101 1/2" and Row(2) == "2. Talent115 1 > 3" and Row(3) == "3. Talent101 1 > 2", Row(3))
assert(Badges(Shown()) == "101" and panel.height == 124, Badges(Shown()))
-- With what the build puts between them already learned, two runs are one.
ranks[115] = 3
Refresh()
assert(Row(1) == "1. Talent101 2/2" and not Row(2), Row(1))
ranks[101] = 2
ranks[302] = 3
Refresh()
assert(panel.shown and not list.shown and ScarletUI.talentBuildNote.text == "Build complete.")
for id in pairs(ranks) do ranks[id] = kept[id] end
Refresh()
assert(Row(1) == "1. Talent204 5/5" and list.shown, tostring(Row(1)))

-- A tab switch with the popup open refills it for the new tab, so Save and
-- Clear act on the build shown.
button.scripts.OnClick(button)
assert(popup.shown and edit.text == EXAMPLE)
tab = 2
Refresh()
assert(edit.text == "" and status.text == "", "popup kept the other tab's link")
local clear
for _, f in ipairs(mock.frames) do if f.parent == popup and f.text == "Clear" then clear = f end end
clear.scripts.OnClick(clear)
assert(db.char.talentBuilds[1] == EXAMPLE, "Clear on Secondary kept Primary's build")
tab = 1
Refresh()
assert(edit.text == EXAMPLE)

-- Inspecting, another tab, the setting off: nothing; the other tab is separate.
inspecting = true
Refresh()
assert(not button.shown and Count(Shown()) == 0 and not panel.shown)
inspecting = false
tab = 2
Refresh()
assert(button.shown and Count(Shown()) == 0 and not panel.shown, "the Secondary tab has no build")
-- A second tab the character never set up has no config: still the button.
local ConfigFor = C_SpecializationInfo.GetCombatConfigIDForSpecGroup
C_SpecializationInfo.GetCombatConfigIDForSpecGroup = function(group) return group == 1 and 1 or nil end
Refresh()
assert(button.shown and Count(Shown()) == 0 and not panel.shown, "no config")
db.char.talentBuilds[2] = NO_ORDER_LINK
Refresh()
assert(button.shown and Count(Shown()) == 0 and not panel.shown, "no config, a saved build")
db.char.talentBuilds[2] = nil
C_SpecializationInfo.GetCombatConfigIDForSpecGroup = ConfigFor
db.global.talentBuild = false
Refresh()
assert(not button.shown and Count(Shown()) == 0)
db.global.talentBuild = true

-- Secondary tab: the build without an order; green follows canPurchaseRank
-- with an unspent point, and nothing glows.
button.scripts.OnClick(button)
if not popup.shown then button.scripts.OnClick(button) end
edit:SetText(NO_ORDER_LINK)
Save()
assert(db.char.talentBuilds[2] == NO_ORDER_LINK and db.char.talentBuilds[1] == EXAMPLE)
assert(status.text:find("no talent order"), status.text)
assert(not popup.shown, "saved without an order closes too; the panel shows the hint")
ranks[103], ranks[104], ranks[102] = nil, nil, nil
purchasable[103], purchasable[102] = true, false
Refresh()
shown = Shown()
assert(Count(shown) == 17 and IsDim(shown[103]) and Next(shown) == "", "green with no unspent point")
unspent = 1
Refresh()
shown = Shown()
assert(IsGreen(shown[103]) and IsDim(shown[102]) and Next(shown) == "")
assert(Badges(shown) == "", "no order, no dot")
assert(ScarletUI.talentBuildNote.shown and ScarletUI.talentBuildNote.text:find("green border"))

-- Errors in the popup save nothing and keep it open with the message.
button.scripts.OnClick(button)
assert(popup.shown)
for _, case in ipairs({
    { (EXAMPLE:gsub("/warlock/", "/mage/")), "Magier" },
    { "hello", "game's language" },
    { "https://www.wowhead.com/classic/talent-calc/warlock/2550", "isn't a link" },
    { "wowhead.com/forever/talent-calc/warlock/0-0-00000000000000001", "doesn't match" },
}) do
    edit:SetText(case[1])
    Save()
    assert(popup.shown and status.text:find(case[2]), status.text)
    assert(db.char.talentBuilds[2] == NO_ORDER_LINK)
end
-- A link whose order can't be read is saved, and says so.
edit:SetText(NO_ORDER_LINK .. "/0Z")
Save()
assert(db.char.talentBuilds[2] == NO_ORDER_LINK .. "/0Z" and status.text:find("couldn't be read"), status.text)
assert(popup.shown, "a broken order keeps the popup open with its warning")
-- The druid link, on a druid: broken warns, whole saves with its order.
local warlock = UnitClass
UnitClass = function() return "Druid", "DRUID" end
edit:SetText(DRUID_BROKEN)
Save()
assert(popup.shown and status.text:find("couldn't be read"), "broken druid link: " .. status.text)
assert(ScarletUI.talentBuildNote.shown, "a broken order shows the no-order note")
edit:SetText(DRUID)
Save()
assert(status.text == "Saved for Secondary." and not popup.shown, "druid link: " .. status.text)
assert(Row(1) == "1. Talent201 now  5/5" or Row(1) == "1. Talent201 5/5", Row(1))
assert(Row(2) == "2. Talent203 2/2" and not ScarletUI.talentBuildNote.shown, Row(2))
UnitClass = warlock
button.scripts.OnClick(button)

-- Clear removes this tab's build only.
clear = nil
for _, f in ipairs(mock.frames) do if f.parent == popup and f.text == "Clear" then clear = f end end
clear.scripts.OnClick(clear)
assert(db.char.talentBuilds[2] == nil and db.char.talentBuilds[1] == EXAMPLE)
assert(Count(Shown()) == 0)

-- The poll runs the refresh every 0.2 seconds.
tab = 1
local holder = ScarletUI.talentBuildHolder
holder.scripts.OnUpdate(holder, 0.1)
assert(Count(Shown()) == 0, "throttled")
holder.scripts.OnUpdate(holder, 0.1)
assert(Count(Shown()) > 0)

-- A secret rank or point count keeps what's shown, without comparing it.
ranks[103] = mock.SECRET
holder.scripts.OnUpdate(holder, 0.2)
assert(Count(Shown()) > 0)
ranks[103] = nil
unspent = mock.SECRET
holder.scripts.OnUpdate(holder, 0.2)
assert(Count(Shown()) > 0)
unspent = 0

-- Plain text in the popup, matched by the client's names (Talent<id> here).
tab = 1
if not popup.shown then button.scripts.OnClick(button) end
local TEXT = "Warlock\nTalent103 1/5\nIncreases things by 5%.\nTalent103 2/5\nTalent103 3/5\nTalent103 4/5\nTalent103 5/5\n"
    .. "Talent204 1/5\n" .. EXAMPLE
edit:SetText(TEXT)
Save()
assert(db.char.talentBuilds[1] == TEXT and not popup.shown, status.text)
shown = Shown()
assert(Count(shown) == 2 and Next(shown) == "103" and Row(1) == "1. Talent103 5/5" and Row(2) == "2. Talent204 1/1", Row(2))
-- An unmatched line: saved, and the popup stays open to say which.
button.scripts.OnClick(button)
local WITH_FOO = "Talent103 5/5\nFoo 3/5\nTalent102 2/5\nOverride117 2/5"
edit:SetText(WITH_FOO)
Save()
assert(db.char.talentBuilds[1] == WITH_FOO and popup.shown, status.text)
assert(status.text:find("1 line wasn't matched") and status.text:find('"Foo 3/5"', 1, true), status.text)
assert(Count(Shown()) == 3 and Shown()[117] and ScarletUI.talentBuildNote.text:find("no talent order"))
-- Nothing matched: nothing saved.
edit:SetText("Verbesserte Verderbnis 5/5\nFluch 1/1")
Save()
assert(db.char.talentBuilds[1] == WITH_FOO and popup.shown and status.text:find("game's language"), status.text)
assert(status.text:find('"Verbesserte Verderbnis 5/5"', 1, true), status.text)

assert(#hooked == 0, "no hooks")

-- 8. Other clients set up nothing.
for _, client in ipairs(mock.CLIENTS) do
    if client ~= "FOREVER" then
        version = client
        ScarletUI.talentBuildSupported = nil
        ScarletUI:SetupTalentBuild()
        assert(not ScarletUI.talentBuildSupported, client)
    end
end
version = "FOREVER"
ScarletUI.talentBuildSupported = nil
C_Traits.GetGroupDisplayInfoByTreeID = nil
ScarletUI:SetupTalentBuild()
assert(not ScarletUI.talentBuildSupported, "a Forever client without the API")

print("PASS: talent build links, plain text, order, mapping and highlights")

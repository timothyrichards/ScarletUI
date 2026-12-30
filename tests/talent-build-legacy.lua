-- Run from the addon root: lua tests/talent-build-legacy.lua
-- The talent build guide with Forever's legacy perk Talented, which gives
-- talent points from level 5 on instead of 10. The client's side, from
-- Blizzard's Forever interface code (wow-ui-source, 1.60.1.71619) and game data:
--   * The legacy trees are a window and trait configs of their own
--     (Blizzard_LegacyTree.lua: GetConfigIDByTreeID(1188)); the talent window
--     always shows the class's config and tree (Camelot's SetTab).
--   * Talented (node 110298) pays the class talents' own currency, 3820: one
--     point for each of levels 9 to 5, at ranks 1 to 5 (TraitCurrencySource),
--     51 at most. Legacy points are another currency, 4225.
--   * canPurchaseRank ignores the points left; a row opens at 5 points a row.
--   * Opening the window makes its buttons anew (refreshOnShow).
-- A priest, as the player who reported it. The build is saved as a link and as
-- Wowhead's plain text, laid out as its calculator writes it: a "Talented: 5/5"
-- line, the link with the order, then each talent once with its final rank.
local mock = dofile("tests/mock.lua")
local function noop() end
local priest = dofile("tests/talent-trees-forever.lua").priest

local NAMES = { [14524] = "Wand Specialization", [1225132] = "Twin Disciplines", [18551] = "Mental Strength",
    [14751] = "Inner Focus", [15270] = "Spirit Tap", [1225474] = "Talented" }
-- 11/0/5: Spirit Tap 5, Wand Specialization 2, Twin Disciplines 5, Mental Strength 3, Inner Focus 1.
local BUILD = "https://www.wowhead.com/forever/talent-calc/priest/vgakgd025003001--005"
local function Link(talented) return BUILD .. "_t" .. talented .. "/2C0BCfffj" end
local function Text(talented, link)
    return "Priest Talents (11/0/5)\nRequired level: " .. (25 - talented) .. "\nTalented: " .. talented .. "/5\n" .. link .. [[


Discipline (11)
- Wand Specialization 2/2: Increases your damage with Wands by 25%.
- Twin Disciplines 5/5: Increases the damage and healing of your instant spells by 5%.
- Mental Strength 3/5: Increases your maximum Mana by 6%.
- Inner Focus 1/1: When activated, reduces the Mana cost of your next spell by 100%.

Holy (0)

Shadow (5)
- Spirit Tap 5/5: Gives you a 100% chance to gain a Spirit Tap effect when you kill a target.]]
end

-- The character: level, legacy rank, talents taken (by spell).
local level, talented, ranks = 7, 0, {}
local nodes, ids, spellOf, rows = {}, {}, {}, {}
for _, n in ipairs(priest.nodes) do
    nodes[n[1]], ids[#ids + 1], spellOf[n[1]] = n, n[1], n[5]
    rows[n[1]] = math.floor((n[3] - 2100) / 600)
end
local function Spent(group, above)
    local sum = 0
    for id, n in pairs(nodes) do
        if (not group or tContains(n[6], group)) and (not above or rows[id] < above) then sum = sum + (ranks[n[5]] or 0) end
    end
    return sum
end
local function Points() return math.min(51, math.max(0, level - (10 - talented) + 1)) - Spent() end
C_Traits = {
    GetConfigIDByTreeID = function(tree) return tree == 1188 and 2 or nil end,
    GetConfigInfo = function(config) return { ID = config, treeIDs = { config == 1 and priest.treeID or 1188 } } end,
    GetGroupDisplayInfoByTreeID = function(tree) return tree == priest.treeID and priest.groups or {} end,
    GetTreeNodes = function(tree) return tree == priest.treeID and ids or { 110298 } end,
    GetNodeInfo = function(config, id)
        if config == 2 then return { ID = id, isVisible = true, activeRank = talented, currentRank = talented, maxRanks = 5 } end
        local n, rank = nodes[id], ranks[spellOf[id]] or 0
        local open
        for _, group in ipairs(priest.groups) do
            if tContains(n[6], group.groupID) then open = Spent(group.groupID, rows[id]) >= rows[id] * 5 end
        end
        return { ID = id, isVisible = true, posX = n[2], posY = n[3], maxRanks = n[4], groupIDs = n[6], entryIDs = { id },
            currentRank = rank, activeRank = rank, canPurchaseRank = open and rank < n[4] }
    end,
    GetEntryInfo = function(_, entry) return { definitionID = entry } end,
    GetDefinitionInfo = function(definition) return { spellID = spellOf[definition] } end,
    GetNodeCost = function() return { { ID = 3820, amount = 1 } } end,
    GetTreeCurrencyInfo = function(config, tree)
        assert(config == 1 and tree == priest.treeID, "read the legacy tree's points")
        return { { traitCurrencyID = 3820, quantity = Points(), spent = Spent() } }
    end,
}
C_Spell = { GetSpellName = function(id) return NAMES[id] or "Spell" .. id end, GetSpellTexture = function(id) return id end }
C_SpecializationInfo = { GetCombatConfigIDForSpecGroup = function(group) return group == 1 and 1 or nil end }
UnitClass = function() return "Priest", "PRIEST" end
UnitLevel = function() return level end
CreateColor = function(...) return { ... } end
GameTooltip = { SetOwner = noop, SetText = noop, AddLine = noop, Show = noop, Hide = noop }
EventUtil = { ContinueOnAddOnLoaded = function(_, fn) fn() end }

-- The talent window. Opening it makes a new button for each node.
PlayerSpellsFrame = CreateFrame("Frame", "PlayerSpellsFrame", UIParent)
PlayerSpellsFrame:SetSize(660, 500)
local talents = CreateFrame("Frame", nil, PlayerSpellsFrame)
PlayerSpellsFrame.TalentsFrame = talents
talents.SearchBox = CreateFrame("EditBox", nil, talents)
local buttons = {}
function talents:GetTab() return 1 end
function talents:IsInspecting() return false end
function talents:GetTalentButtonByNodeID(id) return buttons[id] end
local function Close() PlayerSpellsFrame:Hide() end
local function Open()
    for _, b in pairs(buttons) do b:Hide() end
    for _, id in ipairs(ids) do buttons[id] = CreateFrame("Button", nil, talents) end
    PlayerSpellsFrame:Show()
end
Open()

ScarletUI = {
    GetWoWVersion = function() return "FOREVER" end,
    db = { global = { talentBuild = true }, char = { talentBuilds = {} } },
}
dofile("Modules/TalentBuild.lua")
ScarletUI:SetupTalentBuild()
local popup, edit = ScarletUI.talentBuildPopup, ScarletUI.talentBuildEdit
local save
for _, f in ipairs(mock.frames) do if f.parent == popup and f.text == "Save" then save = f end end
local function Save(text)
    popup:Show()
    edit:SetText(text)
    save.scripts.OnClick(save)
    return ScarletUI.talentBuildStatus.text, popup.shown
end
-- Only the window's own poll: spending a legacy point tells the addon nothing.
local function Poll()
    local holder = ScarletUI.talentBuildHolder
    if holder:IsVisible() then holder.scripts.OnUpdate(holder, 0.2) end
end

-- What the player sees: "gold: <talents> plus: <talent> green: <talents> first: <the list's first row>".
local function Seen()
    if not PlayerSpellsFrame.shown then return "closed" end
    local by = { gold = {}, plus = {}, green = {} }
    for _, o in ipairs(ScarletUI.talentBuildOverlays) do
        if o.shown then
            local name
            for id, b in pairs(buttons) do if o.allPoints == b then name = NAMES[spellOf[id]] end end
            assert(name, "a border on no talent of this window")
            local color = o.edges[1].color
            if o.size == 3 and color[1] == 1 then table.insert(by.gold, name) end
            if o.size == 2 and color[1] == 0.2 then table.insert(by.green, name) end
            if o.badge.shown then table.insert(by.plus, name) end
        end
    end
    for _, list in pairs(by) do table.sort(list) end
    local row = ScarletUI.talentBuildRows[1]
    local listed = ScarletUI.talentBuildPanel.shown and ScarletUI.talentBuildList.shown and row and row.shown
    return ("gold: %s plus: %s green: %s first: %s"):format(table.concat(by.gold, ", "), table.concat(by.plus, ", "),
        table.concat(by.green, ", "), listed and row.text.text .. " " .. row.count.text:gsub("|T.-|t", ">") or "none")
end
local function Expect(want, what)
    local got = Seen()
    assert(got == want, what .. ":\n  saw    " .. got .. "\n  wanted " .. want)
end

-- 1. Below level 10, a build with an order: the point the perk gives is
-- marked, with the window open while it is spent and opened afterwards.
for _, form in ipairs({ "link", "plain text" }) do
    local function Saved(rank) return form == "link" and Link(rank) or Text(rank, Link(rank)) end
    level, talented, ranks = 7, 2, {}
    Close(); Open()
    local status, open = Save(Saved(5))
    assert(status == "Saved for Primary." and not open, form .. ": saving said: " .. status)
    Expect("gold: Spirit Tap plus: Spirit Tap green:  first: 1. Spirit Tap 5/5", form .. ", level 7, no point yet")
    talented = 3 -- the first point: level 7 with three ranks
    Poll()
    Expect("gold: Spirit Tap plus: Spirit Tap green:  first: 1. Spirit Tap now  5/5", form .. ", window open")
    talented = 2
    Poll()
    Close()
    talented = 3
    Poll()
    Open(); Poll()
    Expect("gold: Spirit Tap plus: Spirit Tap green:  first: 1. Spirit Tap now  5/5", form .. ", window opened after")
    -- Level 9 with four ranks and all four points spent, then the fifth rank:
    -- the place for the next point, partway through a talent.
    level, talented, ranks = 9, 4, { [15270] = 4 }
    Poll()
    Expect("gold: Spirit Tap plus: Spirit Tap green:  first: 1. Spirit Tap 4 > 5", form .. ", level 9, points spent")
    talented = 5
    Poll()
    Expect("gold: Spirit Tap plus: Spirit Tap green:  first: 1. Spirit Tap now  4 > 5", form .. ", level 9, fifth rank")
    ranks = { [15270] = 5 } -- spent: on to the next talent
    Poll()
    Expect("gold: Wand Specialization plus: Wand Specialization green:  first: 1. Wand Specialization 2/2", form .. ", level 9, all spent")
    -- 2. Without legacy points, and at level 10 and above: the same marks.
    level, talented, ranks = 9, 0, {}
    Poll()
    Expect("gold: Spirit Tap plus: Spirit Tap green:  first: 1. Spirit Tap 5/5", form .. ", level 9, no perk")
    level = 10
    Poll()
    Expect("gold: Spirit Tap plus: Spirit Tap green:  first: 1. Spirit Tap now  5/5", form .. ", level 10, no perk")
    level, talented, ranks = 12, 5, { [15270] = 5, [14524] = 2 }
    Poll()
    Expect("gold: Twin Disciplines plus: Twin Disciplines green:  first: 1. Twin Disciplines now  5/5", form .. ", level 12 with the perk")
end

-- 3. Without an order: green on the talents that can take the point.
for name, saved in pairs({ link = BUILD .. "_t5", ["plain text"] = Text(5, BUILD .. "_t5") }) do
    level, talented, ranks = 7, 2, {}
    Close(); Open()
    local status, open = Save(saved)
    assert(status:find("^Saved for Primary%. This build has no talent order") and not open, name .. ": " .. status)
    Expect("gold:  plus:  green:  first: none", name .. " without an order, no point yet")
    talented = 3
    Poll()
    local GREEN = "gold:  plus:  green: Spirit Tap, Twin Disciplines, Wand Specialization first: none"
    Expect(GREEN, name .. " without an order, window open")
    Close(); talented = 2; Poll(); talented = 3; Open(); Poll()
    Expect(GREEN, name .. " without an order, window opened after")
    level, talented = 10, 0
    Poll()
    Expect(GREEN, name .. " without an order, level 10, no perk")
end

-- 4. The order comes from the link only when its ranks are the text's own; a
-- line that names no talent is still reported, the perk's never.
local trees = ScarletUI.TalentTreeNodes(1)
local function Read(text, perk)
    return assert(ScarletUI.ParseTalentText(text, trees, function(info) return C_Spell.GetSpellName(spellOf[info.ID]) end, perk))
end
for rank = 0, 5 do
    local read = Read(Text(rank, Link(rank)), "Talented")
    assert(#read.order == 16 and #read.unmatched == 0, "the export with Talented " .. rank .. "/5")
end
local export = Text(5, Link(5))
assert(not Read(export:gsub("Mental Strength 3/5", "Mental Strength 2/5"), "Talented").order, "an order for other ranks")
assert(not Read(export:gsub("%- Inner Focus[^\n]*\n", ""), "Talented").order, "an order with a talent the text lacks")
assert(not Read(export:gsub("priest/vgakgd025003001%-%-005_t5/2C0BCfffj", "priest/vgakgd025003%%-%%-005/2C0BCfff"), "Talented").order,
    "an order without a talent the text has")
assert(not Read(export:gsub("2C0BCfffj", "2C0Z"), "Talented").order, "a broken order")
assert(Read(export:gsub("Holy %(0%)", "Foo 3/5"), "Talented").unmatched[1] == '"Foo 3/5"', "an unknown talent went unreported")
for _, missing in ipairs({ false, "", mock.SECRET }) do -- no name for the perk yet: read as before
    local read = Read(export, missing or nil)
    assert(#read.order == 16 and read.unmatched[1] == '"Talented: 5/5"', "the perk without a name")
end

print("PASS: talent build with the Talented legacy perk, as a link and as Wowhead's plain text")

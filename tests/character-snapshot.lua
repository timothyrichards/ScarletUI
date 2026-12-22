-- Run from the addon root: python tools/run-tests.py
-- An equipment swap with full bags and ten gear sets, measured with mock.measure:
-- * the swap's events, spread over half a second, give one character snapshot
--   (BankCache.lua) and one run of each item level step (ItemLevel.lua);
-- * no frame of either takes more than FRAME_MS;
-- * a snapshot with nothing changed reads nothing and saves nothing;
-- * what is saved and the labels shown match a full read done at once.
local mock = dofile("tests/mock.lua")
local FRAME_MS = 4

-- A simulated clock, so frame times don't depend on this machine: each faked
-- client call costs what is noted on it. GetNodeInfo's large table is the
-- dearest; at these costs the old snapshot (every bag and both named trees on
-- each run) took 7.2 ms, as the owner's /sui perf showed 7.0 to 7.5.
local sim = 0
local function Cost(ms) sim = sim + ms end
debugprofilestop = function() return sim end

-- Five 36-slot bags of gear, 17 equipped items, ten sets of 17 bag items.
local BAGS, SLOTS = 4, 36
local bags, equipped = {}, {}
for bag = 0, BAGS do
    bags[bag] = {}
    for slot = 1, SLOTS do bags[bag][slot] = 10000 + bag * 100 + slot end
end
local SLOT_NAMES = { "Head", "Neck", "Shoulder", "Back", "Chest", "Wrist", "Hands", "Waist", "Legs", "Feet",
    "Finger0", "Finger1", "Trinket0", "Trinket1", "MainHand", "SecondaryHand", "Ranged" }
local slotIDs = {}
for i, name in ipairs(SLOT_NAMES) do
    slotIDs[name .. "Slot"] = i
    equipped[i] = 50000 + i
end
local function Link(id) return "|cffa335ee|Hitem:" .. id .. "::::::::60:::::|h[Item " .. id .. "]|h|r" end
local function IDOf(link) return tonumber(link:match("item:(%d+)")) end

local reads = 0 -- bag slot reads
C_Container = {
    GetContainerNumSlots = function(bag) return bags[bag] and SLOTS or 0 end,
    GetContainerItemInfo = function(bag, slot)
        reads = reads + 1
        Cost(0.01)
        local id = bags[bag] and bags[bag][slot]
        return id and { hyperlink = Link(id), stackCount = 1, iconFileID = id, itemID = id, quality = 3 }
    end,
    GetContainerItemLink = function(bag, slot)
        Cost(0.005)
        local id = bags[bag] and bags[bag][slot]
        return id and Link(id)
    end,
    ContainerIDToInventoryID = function(bag) return 30 + bag end,
}
local function ItemInfo(link)
    Cost(0.005)
    local id = type(link) == "number" and link or IDOf(link)
    -- name, link, quality, level, min level, type, subtype, stack, equip slot, icon, sell price, class, subclass
    return "Item " .. id, Link(id), 3, id % 300, 1, "Armor", "Plate", 1, "INVTYPE_HEAD", id, id % 977, 4, 4
end
C_Item = {
    GetItemInfo = ItemInfo,
    GetItemInfoInstant = function(link) return IDOf(link) end,
    GetItemSpell = function() end,
    GetDetailedItemLevelInfo = function(link) Cost(0.005) return IDOf(link) % 300 end,
    GetCurrentItemLevel = function(location) Cost(0.005) return location.id % 300 end,
    GetItemLink = function(location) Cost(0.005) return Link(location.id) end,
}
ItemLocation = {
    CreateFromBagAndSlot = function(_, bag, slot)
        local id = bags[bag] and bags[bag][slot]
        return { id = id, IsValid = function() return id ~= nil end }
    end,
    CreateFromEquipmentSlot = function(_, slot) return { id = equipped[slot], IsValid = function() return equipped[slot] ~= nil end } end,
}
GetInventorySlotInfo = function(name) return slotIDs[name] end
GetInventoryItemLink = function(_, slot) Cost(0.005) return equipped[slot] and Link(equipped[slot]) end
GetInventoryItemTexture = function(_, slot) return equipped[slot] end
C_EquipmentSet = {
    GetEquipmentSetIDs = function() return { 1, 2, 3, 4, 5, 6, 7, 8, 9, 10 } end,
    GetEquipmentSetInfo = function(setID) return "Set " .. setID end,
    GetItemIDs = function(setID)
        local ids = {}
        for slot = 1, 17 do ids[slot] = bags[setID % (BAGS + 1)][slot + setID] end
        return ids
    end,
}
-- Forever's legacy trees, 60 talents each, none of them Well Rested; the
-- professions tree has no config yet, so it never counts as read.
local nodeReads = 0
Constants = { LegacyConsts = { LEGACY_TREE_ADVENTURE_ID = 1, LEGACY_TREE_PROGRESSION_ID = 2, LEGACY_TREE_PROFESSIONS_ID = 3 } }
C_Traits = {
    GetConfigIDByTreeID = function(tree) return tree ~= 3 and tree * 10 or nil end,
    GetTreeNodes = function(tree)
        local nodes = {}
        for i = 1, 60 do nodes[i] = tree * 100 + i end
        return nodes
    end,
    GetNodeInfo = function(_, node)
        nodeReads = nodeReads + 1
        Cost(0.03)
        return { entryIDs = { node }, activeRank = 1 }
    end,
    GetEntryInfo = function(_, entry) Cost(0.005) return { definitionID = entry } end,
    GetDefinitionInfo = function(definition) Cost(0.005) return { spellID = definition, overrideName = "" } end,
}
C_Spell = { GetSpellName = function(spellID) Cost(0.005) return "Talent " .. spellID end }
UnitClass = function() return "Paladin", "PALADIN" end
UnitFactionGroup = function() return "Horde" end
UnitLevel, UnitXP, UnitXPMax = function() return 42 end, function() return 300 end, function() return 1000 end
GetXPExhaustion, IsResting = function() return 450 end, function() return true end
GetMoney, GetRealZoneText = function() return 123456 end, function() return "Orgrimmar" end
time = function() return 1000 end
ITEM_QUALITY_COLORS = { [3] = { r = 0, g = 0.4, b = 1 } }
SetItemButtonDesaturated = function() end
GameTooltip = { HookScript = function() end }

-- Item buttons: plain tables, cheap like the client's (mock frames check
-- anchors on every SetPoint, which would be timed too).
local Region = {}
Region.__index = Region
function Region.New(fields) return setmetatable(fields or {}, Region) end
function Region:CreateFontString() return Region.New() end
function Region:CreateTexture() return Region.New() end
function Region:SetText(text) self.text = text end
function Region:Show() self.shown = true end
function Region:Hide() self.shown = false end
function Region:SetShown(shown) self.shown = shown end
function Region:IsShown() return self.shown ~= false end
function Region:GetFont() return "Font", 12 end
function Region:GetWidth() return 37 end
function Region:GetHeight() return 37 end
function Region:GetID() return self.slot end
function Region:GetBagID() return self.bag end
for _, name in ipairs({ "SetFontObject", "SetTextColor", "SetPoint", "SetShadowColor", "SetShadowOffset", "SetFont",
    "SetTexture", "SetBlendMode", "SetVertexColor", "SetSize", "SetAlpha", "HookScript", "SetDesaturated" }) do
    Region[name] = function() end
end
local bagButtons = {}
for bag = 0, BAGS do
    for slot = 1, SLOTS do bagButtons[#bagButtons + 1] = Region.New({ bag = bag, slot = slot }) end
end
ContainerFrameCombinedBags = { IsShown = function() return true end, EnumerateValidItems = function() return ipairs(bagButtons) end }
for _, name in ipairs(SLOT_NAMES) do _G["Character" .. name .. "Slot"] = Region.New() end
NUM_CONTAINER_FRAMES, NUM_BAG_SLOTS, BACKPACK_CONTAINER = 0, BAGS, 0
CharacterFrame, EventRegistry = Region.New(), { RegisterCallback = function() end }

local handlers = {}
ScarletUI = {
    Timed = mock.Timed,
    retail = true,
    db = {
        global = { bankCacheModule = { enabled = true }, itemLevelBag = true, itemLevelCharacter = true,
            itemSetOutline = true, highlightCheapestItem = true, cheapestItemCount = 1, cheapestItemExclusions = {} },
        keys = { char = "Scarlet - Realm", realm = "Realm" },
        RegisterCallback = function() end,
    },
    GetWoWVersion = function() return "RETAIL", 110000 end,
    RegisterEventHandler = function(_, event, fn)
        handlers[event] = handlers[event] or {}
        table.insert(handlers[event], fn)
    end,
}
local function Fire(event, ...)
    mock.count(event)
    for _, fn in ipairs(handlers[event] or {}) do fn(event, ...) end
end

dofile("Modules/Helpers.lua") -- ScarletUI.Pause, ScarletUI:Spread
dofile("Modules/BankCache.lua")
dofile("Modules/XPPerHour.lua") -- its max-level check
dofile("Modules/ItemLevel.lua")
dofile("Modules/CheapestItem.lua")
local BankCache = ScarletUI.BankCache
-- Counted: each whole snapshot (its frames are timed as "character snapshot")
-- and the item level steps.
for method, name in pairs({ CharacterFrameItemLevel = "character", UpdateCheapestItem = "cheapest", SnapshotCharacter = "snapshot" }) do
    local original = ScarletUI[method]
    ScarletUI[method] = function(...)
        mock.count(name)
        return original(...)
    end
end
ScarletUI:SetupItemLevels()
ScarletUI:SetupBankCache()

-- Login: one snapshot, every frame under budget.
local cost = mock.measure(function()
    Fire("PLAYER_ENTERING_WORLD")
    mock.wait(1)
end)
assert(cost.fired.snapshot == 1, cost.fired.snapshot)
assert(cost.fired["character snapshot"] > 1, "the login snapshot was not spread")
assert(cost.longest < FRAME_MS, ("a login frame took %.2f ms"):format(cost.longest))

-- The swap: helm into bag 0 slot 1, its item onto the head, as the client
-- sends it: inventory, bag and set events, then more bag and set events
-- 0.1s and 0.25s later (each burst's gap under the 0.2s wait).
local function Swap()
    bags[0][1], equipped[1] = equipped[1], bags[0][1]
    Fire("PLAYER_EQUIPMENT_CHANGED", 1, false)
    Fire("UNIT_INVENTORY_CHANGED", "player")
    Fire("BAG_UPDATE", 0)
    Fire("EQUIPMENT_SETS_CHANGED")
    mock.wait(0.1)
    Fire("BAG_UPDATE", 0)
    Fire("EQUIPMENT_SETS_CHANGED")
    mock.wait(0.15)
    Fire("BAG_UPDATE", 0)
    mock.wait(1)
end
cost = mock.measure(Swap)
assert(cost.fired.snapshot == 1, ("one swap took %d snapshots"):format(cost.fired.snapshot))
assert(cost.longest < FRAME_MS, ("a swap frame took %.2f ms"):format(cost.longest))
local saved = ScarletUI.db.global.characterCache["Scarlet - Realm"]
assert(saved.bags.items[1].link == Link(50001))

-- The item level refresh: the swap's first burst, in one frame, runs each step once.
cost = mock.measure(function()
    bags[0][1], equipped[1] = equipped[1], bags[0][1]
    Fire("PLAYER_EQUIPMENT_CHANGED", 1, false)
    Fire("UNIT_INVENTORY_CHANGED", "player")
    Fire("BAG_UPDATE", 0)
    Fire("EQUIPMENT_SETS_CHANGED")
    mock.wait(0.1)
end)
assert(cost.fired.character == 1 and cost.fired.cheapest == 1, ("character %d, cheapest %d"):format(cost.fired.character,
    cost.fired.cheapest))
assert(cost.longest < FRAME_MS, ("an item level frame took %.2f ms"):format(cost.longest))
mock.wait(1) -- its snapshot

-- The labels match a full refresh done at once.
local function Labels()
    local list = {}
    for _, name in ipairs(SLOT_NAMES) do
        local label = _G["Character" .. name .. "Slot"].itemLevel
        list[#list + 1] = label and tostring(label.text) or "-"
    end
    for _, button in ipairs(bagButtons) do
        list[#list + 1] = (button.itemLevel and tostring(button.itemLevel.text) or "-")
            .. (button.cheapestGlow and button.cheapestGlow.shown and "c" or "")
    end
    return table.concat(list, ",")
end
local deferred = Labels()
ScarletUI:CharacterFrameItemLevel()
ScarletUI:BagItemLevel()
mock.wait(1) -- the bag labels are spread over the next frames
assert(Labels() == deferred, "the deferred refresh shows other labels than a full one")
assert(_G.CharacterHeadSlot.itemLevel.text == 50001 % 300) -- swapped back

-- What is saved matches a full read of every bag and the summary.
saved = ScarletUI.db.global.characterCache["Scarlet - Realm"]
local function Same(a, b)
    if type(a) ~= "table" or type(b) ~= "table" then return a == b end
    for k, v in pairs(a) do if not Same(v, b[k]) then return false end end
    for k in pairs(b) do if a[k] == nil then return false end end
    return true
end
local full = BankCache.ReadCharacter(saved, false)
full.realm, full.time = "Realm", saved.time
full.bags = BankCache.ReadContainers(BankCache.BagContainers())
full.equipped = BankCache.ReadEquipped(BankCache.BagContainers())
assert(Same(saved, full), "the snapshot saved other data than a full read")
assert(saved.bags.items[1].link == Link(10001) and saved.bags.items[1].sets == nil)
assert(saved.bags.items[11].sets[1] == "Set 10" and saved.bags.items[11].sets[2] == "Set 5") -- bag 0 slot 11

-- Nothing changed: a snapshot reads no bag slot and no talent, and saves nothing.
reads, nodeReads = 0, 0
ScarletUI:SnapshotCharacter()
assert(reads == 0 and nodeReads == 0 and ScarletUI.db.global.characterCache["Scarlet - Realm"] == saved)
-- An event that changes nothing (the same zone) reads the summary only, and saves nothing.
cost = mock.measure(function()
    Fire("ZONE_CHANGED_NEW_AREA")
    mock.wait(1)
end)
assert(cost.fired.snapshot == 1 and reads == 0 and nodeReads == 0)
assert(ScarletUI.db.global.characterCache["Scarlet - Realm"] == saved)
-- A bank bag's or the keyring's update marks nothing: the next snapshot reads nothing.
Fire("BAG_UPDATE", 6)
Fire("BAG_UPDATE", -1)
mock.wait(1)
reads, nodeReads = 0, 0
ScarletUI:SnapshotCharacter()
assert(reads == 0 and nodeReads == 0 and ScarletUI.db.global.characterCache["Scarlet - Realm"] == saved)
local Read = BankCache.ReadCharacter
BankCache.ReadCharacter = function() error("read the summary with nothing changed") end
ScarletUI:SnapshotCharacter()
BankCache.ReadCharacter = Read
-- A bag update reads that bag only (the item level refresh reads every bag
-- for its labels, so only the snapshot's reads are counted).
local Original, snapshotReads = ScarletUI.SnapshotCharacter, 0
ScarletUI.SnapshotCharacter = function(...)
    local before = reads
    Original(...)
    snapshotReads = snapshotReads + reads - before
end
bags[2][5] = nil
Fire("BAG_UPDATE", 2)
mock.wait(1)
assert(snapshotReads == SLOTS, snapshotReads)
assert(ScarletUI.db.global.characterCache["Scarlet - Realm"].bags.counts[10205] == nil)

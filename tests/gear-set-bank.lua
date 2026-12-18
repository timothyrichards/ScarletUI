-- Run from the addon root: lua tests/gear-set-bank.lua
-- Gear set bank transfer (Modules/GearSetBank.lua): which of a set's items
-- move and where, read from the set's packed item locations; worn items stay;
-- a location two set slots share moves once; only empty slots of plain bags
-- are used; when space runs out the rest stays and chat says how many and
-- why; each move waits for the last one's locks; nothing is ever swapped,
-- dropped or moved in combat. The client's bags, bank, cursor and server are
-- faked below: an item placed in a slot stays locked until server() confirms.
local mock = dofile("tests/mock.lua")

-- Packed locations, as the client's ITEM_INVENTORY_LOCATION_* bits (Forever's
-- and Mists' Constants.lua): player 0x100000, bags 0x200000, bank 0x400000,
-- the bag number shifted 8 bits, bank bags counted from BANK_BAG_OFFSET.
local PLAYER, BAGS, BANK, BANK_BAG_OFFSET = 0x100000, 0x200000, 0x400000, 4
local MAIN_BANK = -1 -- Mists' BANK_CONTAINER; its slots are inventory slots 40 and up
local FIRST_BANK_INV = 40

-- Blizzard's EquipmentManager_GetLocationData, as described in its source.
function EquipmentManager_GetLocationData(location)
    local data = {}
    if location < 0 then return data end
    local function Bit(flag) return math.floor(location / flag) % 2 == 1 end
    data.isPlayer, data.isBank, data.isBags = Bit(PLAYER), Bit(BANK), Bit(BAGS)
    local rest = location % PLAYER
    if data.isBags then
        data.bag, data.slot = math.floor(rest / 256), rest % 256
        if data.isBank then data.bag = data.bag + BANK_BAG_OFFSET end
    else
        data.slot = rest
    end
    return data
end

-- The world: containers[bag] = { size, family, [slot] = item }, worn[inv] = item,
-- an item = { id, guid, locked }.
local containers, worn, cursor
local function Reset()
    containers, worn, cursor = {}, {}, nil
end
local function Bag(bag, size, family) containers[bag] = { size = size, family = family or 0 } end
local function Put(bag, slot, id, guid) containers[bag][slot] = { id = id, guid = guid } end
local function Find(guid)
    for inv, item in pairs(worn) do if item.guid == guid then return "worn", inv end end
    for bag, c in pairs(containers) do
        for slot = 1, c.size do if c[slot] and c[slot].guid == guid then return bag, slot end end
    end
end
local function server() -- the server confirms every move in flight
    for _, c in pairs(containers) do for slot = 1, c.size do if c[slot] then c[slot].locked = nil end end end
end

-- Sets: sets[id] = { name, slots = { [inventory slot] = guid } }.
local sets = {}
local function PackLocation(guid)
    local bag, slot = Find(guid)
    if not bag then return -1 end -- EQUIPMENT_SET_ITEM_MISSING
    if bag == "worn" then return PLAYER + slot end
    if bag == MAIN_BANK then return BANK + FIRST_BANK_INV + slot - 1 end
    if bag > BANK_BAG_OFFSET then return BANK + BAGS + (bag - BANK_BAG_OFFSET) * 256 + slot end
    return PLAYER + BAGS + bag * 256 + slot
end
local function ItemOf(guid)
    local bag, slot = Find(guid)
    if bag == "worn" then return worn[slot] elseif bag then return containers[bag][slot] end
end
C_EquipmentSet = {
    GetEquipmentSetInfo = function(id) return sets[id] and sets[id].name end,
    GetItemLocations = function(id)
        local out = {}
        for inv, guid in pairs(sets[id].slots) do out[inv] = guid == "ignored" and 1 or PackLocation(guid) end
        return out
    end,
    GetItemIDs = function(id)
        local out = {}
        for inv, guid in pairs(sets[id].slots) do local item = ItemOf(guid); out[inv] = item and item.id end
        return out
    end,
}

-- Bags, the main bank (as inventory slots) and the cursor.
local function Slot(bag, slot) return containers[bag] and containers[bag][slot] end
local pickups = 0
local function Pick(bag, slot)
    local item = Slot(bag, slot)
    if cursor then
        assert(not item, "placed onto an occupied slot: a swap")
        containers[bag][slot] = cursor.item
        cursor.item.locked = true
        cursor = nil
    elseif item and not item.locked then
        pickups = pickups + 1
        item.locked = true
        containers[bag][slot] = { id = item.id, guid = "held", locked = true, ghost = item }
        cursor = { item = item, bag = bag, slot = slot }
    end
end
-- Picking up leaves a locked ghost in the slot until the item lands elsewhere.
local function Land()
    for _, c in pairs(containers) do
        for slot = 1, c.size do if c[slot] and c[slot].ghost and not cursor then c[slot] = nil end end
    end
end
C_Container = {
    GetContainerNumSlots = function(bag) return containers[bag] and containers[bag].size or 0 end,
    GetContainerNumFreeSlots = function(bag)
        local c, n = containers[bag], 0
        if not c then return 0, 0 end
        for slot = 1, c.size do if not c[slot] then n = n + 1 end end
        return n, c.family
    end,
    GetContainerFreeSlots = function(bag)
        local c, out = containers[bag], {}
        for slot = 1, c and c.size or 0 do if not c[slot] then out[#out + 1] = slot end end
        return out
    end,
    GetContainerItemID = function(bag, slot) local item = Slot(bag, slot); return item and item.id end,
    GetContainerItemInfo = function(bag, slot)
        local item = Slot(bag, slot)
        return item and { itemID = item.id, isLocked = item.locked or false }
    end,
    PickupContainerItem = function(bag, slot) Pick(bag, slot); Land() end,
}
PickupInventoryItem = function(inv) Pick(MAIN_BANK, inv - FIRST_BANK_INV + 1); Land() end
IsInventoryItemLocked = function(inv)
    local item = Slot(MAIN_BANK, inv - FIRST_BANK_INV + 1)
    return item and item.locked or false
end
GetInventoryItemID = function(_, inv)
    if inv >= FIRST_BANK_INV then local item = Slot(MAIN_BANK, inv - FIRST_BANK_INV + 1); return item and item.id end
    return worn[inv] and worn[inv].id
end
CursorHasItem = function() return cursor ~= nil end
ClearCursor = function()
    if cursor then
        local c = cursor
        cursor = nil
        containers[c.bag][c.slot] = c.item
        c.item.locked = nil
    end
end
DeleteCursorItem = function() error("an item was destroyed") end

-- The addon: chat output, and BankCache's lists of the bags and the bank (Mists).
local printed = {}
ScarletUI = {
    Print = function(_, line) printed[#printed + 1] = line end,
    BankCache = {
        BagContainers = function() return { 0, 1, 2 } end,
        Containers = function() return { MAIN_BANK, 5, 6 } end,
    },
}
dofile("Modules/GearSetBank.lua")
local G = ScarletUI.GearSetBank

local function Keys(list)
    local out = {}
    for i, where in ipairs(list) do
        out[i] = where.inv and ("inv" .. where.inv) or (where.bag .. ":" .. where.slot)
    end
    return table.concat(out, " ")
end

-- Locations: worn, missing, empty and ignored slots are not moved.
assert(G.Where(PLAYER + 1) == nil, "a worn item moved")
for _, special in ipairs({ -1, 0, 1 }) do assert(G.Where(special) == nil, "special location " .. special) end
local w = G.Where(PLAYER + BAGS + 2 * 256 + 7)
assert(w.bank == false and w.bag == 2 and w.slot == 7)
w = G.Where(BANK + BAGS + 1 * 256 + 3)
assert(w.bank == true and w.bag == 5 and w.slot == 3, "bank bag numbering")
w = G.Where(BANK + 45)
assert(w.bank == true and w.inv == 45 and not w.bag, "a main bank slot")
assert(G.Where(mock.SECRET) == nil, "a secret location was read")

-- A Mists character: backpack 4 slots, bag 1 a quiver (family 1), bag 2 two
-- slots; main bank 4 slots, bank bag 5 two slots, bank bag 6 a herb bag.
local function World()
    Reset()
    Bag(0, 4); Bag(1, 6, 1); Bag(2, 2)
    Bag(MAIN_BANK, 4); Bag(5, 2); Bag(6, 4, 32)
    worn[1] = { id = 100, guid = "helm" }
    Put(0, 1, 101, "ring1"); Put(0, 2, 999, "junk"); Put(0, 3, 998, "junk2")
    Put(MAIN_BANK, 2, 105, "chest"); Put(5, 1, 107, "legs"); Put(5, 2, 997, "junk3")
    Put(2, 1, 108, "trinket")
    sets[1] = { name = "Ret", slots = { [1] = "helm", [5] = "chest", [7] = "legs", [11] = "ring1",
        [12] = "ring1", [13] = "trinket", [14] = "gone", [4] = "ignored" } }
end

World()
assert(Keys(G.Plan(1, false)) == "inv41 5:1", "To Bags: the bank items, main bank and bank bag: " .. Keys(G.Plan(1, false)))
assert(Keys(G.Plan(1, true)) == "0:1 2:1", "To Bank: the bag items, a shared location once: " .. Keys(G.Plan(1, true)))
assert(G.Plan(1, true)[1].itemID == 101, "the item ID rides along")
-- Free slots: plain bags only (not the quiver or the herb bag).
assert(Keys(G.Free(false)) == "0:4 2:2", "bag space: " .. Keys(G.Free(false)))
assert(Keys(G.Free(true)) == "-1:1 -1:3 -1:4", "bank space: " .. Keys(G.Free(true)))

-- A run waits for each move's locks, then finishes and reports.
local function Run(setID, toBank, maxSteps)
    G.Start(setID, toBank)
    for _ = 1, maxSteps or 20 do
        if not G.Running() then return end
        G.Step()
        server()
    end
end

World()
G.Start(1, false)
assert(G.Running())
G.Step()
assert(pickups == 1 and Slot(0, 4) and Slot(0, 4).guid == "chest", "first move: chest into the first free bag slot")
G.Step(); G.Step()
assert(pickups == 1, "a second move started while the first was locked")
server()
G.Step()
assert(pickups == 2 and Slot(2, 2) and Slot(2, 2).guid == "legs", "second move after the locks cleared")
server()
G.Step()
assert(not G.Running() and printed[#printed] == "Moved 2 items of Ret to your bags.", printed[#printed])
assert(worn[1].guid == "helm", "the worn helm stayed on")

-- Not enough room: what fits moves, the rest stays, chat says how many and why.
World()
Put(2, 2, 996, "junk4") -- bags: one free plain slot
Run(1, false)
assert(Slot(0, 4).guid == "chest" and Slot(5, 1).guid == "legs", "the legs stay in the bank")
assert(printed[#printed] == "Moved 1 item of Ret to your bags. 1 item left in your bank: no free slot in your bags takes gear.",
    printed[#printed])

-- To Bank: both bag items go to the main bank's free slots; the quiver and herb bag are never used.
World()
Run(1, true)
assert(Slot(MAIN_BANK, 1).guid == "ring1" and Slot(MAIN_BANK, 3).guid == "trinket", "deposited into the first free bank slots")
assert(printed[#printed] == "Moved 2 items of Ret to your bank.", printed[#printed])
assert(Keys(G.Plan(1, true)) == "", "nothing left in the bags")

-- A full bank: nothing moves, nothing is swapped.
World()
Put(MAIN_BANK, 1, 1, "a"); Put(MAIN_BANK, 3, 2, "b"); Put(MAIN_BANK, 4, 3, "c")
pickups = 0
Run(1, true)
assert(pickups == 0 and Slot(0, 1).guid == "ring1", "a move into a full bank")
assert(printed[#printed] == "Moved 0 items of Ret to your bank. 2 items left in your bags: no free slot in your bank takes gear.",
    printed[#printed])

-- A lock that never clears stops the run after a while, the item still there.
World()
Slot(5, 1).locked = true
Slot(MAIN_BANK, 2).locked = true
G.Start(1, false)
G.Step()
assert(G.Running() and not cursor, "a locked item was picked up")
mock.wait(6)
G.Step()
assert(not G.Running() and printed[#printed]:match("2 items left in your bank: an item stayed locked%.$"), printed[#printed])

-- The player's own cursor item is never cleared or placed.
World()
cursor = { item = { id = 5, guid = "mine" }, bag = 0, slot = 4 }
G.Start(1, false)
G.Step()
assert(cursor and cursor.item.guid == "mine" and Slot(MAIN_BANK, 2).guid == "chest", "touched the player's cursor")
mock.wait(6)
G.Step()
assert(printed[#printed]:match("the cursor is holding an item%.$"), printed[#printed])

-- Combat: no start, and a running move stops with a message.
World()
mock.combat(true)
G.Start(1, false)
assert(not G.Running(), "started in combat")
mock.combat(false)
G.Start(1, false)
G.Step()
G.Stop("combat started")
assert(not G.Running() and printed[#printed]:match("1 item left in your bank: combat started%.$"), printed[#printed])

-- The row buttons: one pair per set row of Blizzard's list, our own frames
-- parented to the rows and anchored left of the tick, shown only with the
-- bank open; each acts on its row's set as it is now, so they follow a scroll.
-- Nothing is written into the pane or its rows but what CreateFrame does. The
-- rows are pooled GearSetButtonTemplate buttons with setID and Check, the
-- same on Forever, Mists and Retail (Mists and Retail add a "New set" row
-- with no setID).
local Frame = getmetatable(mock.Frame("Frame"))
local index = Frame.__index
local extra = {
    SetEnabled = function(self, on) self.enabled = on end,
    SetDesaturated = function(self, on) self.desaturated = on end,
}
Frame.__index = function(f, key) return extra[key] or index(f, key) end
local tooltip = {}
GameTooltip = {
    SetOwner = function() tooltip = {} end,
    SetText = function(_, text) tooltip[#tooltip + 1] = text end,
    AddLine = function(_, text) tooltip[#tooltip + 1] = text end,
    Show = function() end, Hide = function() end,
}
local pane = mock.Frame("Frame")
pane.ScrollBox = mock.Frame("Frame", nil, pane)
local rows = {}
for i = 1, 3 do
    local row = mock.Frame("Button", nil, pane.ScrollBox, "GearSetButtonTemplate")
    row.Check = mock.Frame("Texture", nil, row)
    row.clicks = 0
    row.scripts.OnClick = function() row.clicks = row.clicks + 1 end
    rows[i] = row
end
rows[1].setID, rows[2].setID = 1, 2 -- rows[3] is the "New set" row
function pane.ScrollBox:ForEachFrame(fn) for _, row in ipairs(rows) do fn(row) end end
PaperDollFrame = { EquipmentManagerPane = pane }
pane.selectedSetID = nil
local function Fields(t) local out = {} for k in pairs(t) do out[k] = true end return out end
local paneFields, rowFields = Fields(pane), Fields(rows[1])

World()
sets[2] = { name = "Prot", slots = { [1] = "helm", [16] = "junk3" } } -- worn helm, a bank item
ScarletUI.gearSetBankEvents = nil
ScarletUI:SetupGearSetBank()
assert(not ScarletUI.gearSetBankRows, "buttons before the bank opened")
-- A Warband-only banker (Retail): the character bank can't be seen, so no buttons.
local containersOf = ScarletUI.BankCache.Containers
ScarletUI.BankCache.Containers = function() end
mock.fire("BANKFRAME_OPENED")
assert(not ScarletUI.gearSetBankRows, "buttons at a Warband-only banker")
mock.fire("BANKFRAME_CLOSED")
ScarletUI.BankCache.Containers = containersOf
mock.fire("BANKFRAME_OPENED")
local pairsOf = ScarletUI.gearSetBankRows
local holder
for _, f in ipairs(mock.frames) do if f.parent == pane and f.scripts.OnUpdate then holder = f end end
assert(holder and holder.shown, "our frame on the pane")
local function Tick(delta) holder.scripts.OnUpdate(holder, delta or 1) end
Tick()

-- One pair per row, on the row, left of the tick, To Bags then To Bank.
for i, row in ipairs(rows) do
    local pair = pairsOf[row]
    assert(pair and #pair == 2, "a pair on row " .. i)
    assert(select("#", row:GetChildren()) == 2, "exactly one pair on row " .. i)
    assert(pair[1].parent == row and pair[2].parent == row, "parented to the row")
    assert(pair[1].toBank == false and pair[2].toBank == true)
    local p = pair[2].points[1]
    assert(p[1] == "RIGHT" and p[2] == row.Check and p[3] == "LEFT" and p[4] == -2 and p[5] == 5, "To Bank left of the tick")
    p = pair[1].points[1]
    assert(p[1] == "RIGHT" and p[2] == pair[2] and p[3] == "LEFT", "To Bags left of To Bank")
    assert(pair[1].width == 16 and pair[1].height == 16)
end
local ret, prot, newSet = pairsOf[rows[1]], pairsOf[rows[2]], pairsOf[rows[3]]
assert(ret[1].shown and ret[2].shown and prot[1].shown and prot[2].shown, "set rows show their buttons")
assert(not newSet[1].shown and not newSet[2].shown, "the New set row has none")
assert(ret[1].icon.file:find("Bag") and ret[2].icon.file:find("Coin"), "the icons")

-- Enabled or dimmed per row's set, with the count in the tooltip.
assert(ret[1].enabled and ret[2].enabled, "Ret has items both ways")
assert(prot[1].enabled and not prot[2].enabled and prot[2].icon.desaturated, "Prot has nothing in the bags: dimmed")
ret[1].scripts.OnEnter(ret[1])
assert(tooltip[1] == "Ret: To Bags", tooltip[1])
assert(tooltip[2] == "Moves the 2 items of Ret in your bank to your bags. Worn items stay on.", tooltip[2])
prot[2].scripts.OnEnter(prot[2])
assert(tooltip[1] == "Prot: To Bank" and tooltip[2] == "Nothing to move: no items of Prot are in your bags.", tooltip[2])
prot[1].scripts.OnEnter(prot[1])
assert(tooltip[2] == "Moves the 1 item of Prot in your bank to your bags. Worn items stay on.", tooltip[2])

-- A scroll: Blizzard's initializer gives the pooled rows other sets. The pairs
-- follow at once (the next frame, without waiting for a recount).
rows[1].setID, rows[2].setID = 2, 1
Tick(0.01)
assert(pairsOf[rows[1]] == ret, "the row keeps its pair")
assert(ret[1].enabled and not ret[2].enabled, "row 1 now shows Prot's state")
assert(prot[2].enabled, "row 2 now shows Ret's state")
ret[1].scripts.OnEnter(ret[1])
assert(tooltip[1] == "Prot: To Bags", tooltip[1])
rows[3].setID, rows[2].setID = 1, nil -- scrolled down: the New set row came last, row 3 shows Ret
Tick(0.01)
assert(newSet[1].shown and newSet[2].enabled and not prot[1].shown, "the pairs follow a scroll")
local children = 0
for _, f in ipairs(mock.frames) do if f.parent == rows[1] or f.parent == rows[2] or f.parent == rows[3] then children = children + 1 end end
assert(children == 3 + 6, "no new buttons on a scroll") -- the three ticks, three pairs

-- A click moves the row's set as it is now, and nothing else: no selection,
-- no equip, Blizzard's row script not run.
rows[1].setID, rows[2].setID, rows[3].setID = 1, 2, nil
Tick(0.01)
prot[1].scripts.OnClick(prot[1])
assert(G.Running(), "the click started a move")
Run(2, false)
assert(printed[#printed] == "Moved 1 item of Prot to your bags.", printed[#printed])
assert(pane.selectedSetID == nil and rows[2].clicks == 0, "the click selected the set")
-- While a move runs, in combat, or with nothing left: dimmed.
ret[2].scripts.OnClick(ret[2])
assert(G.Running())
Tick()
assert(not ret[1].enabled and not ret[2].enabled, "enabled while a move runs")
G.Stop("test")
mock.combat(true)
Tick()
assert(not ret[1].enabled, "enabled in combat")
mock.combat(false)
Tick()
assert(not prot[1].enabled, "Prot's item already moved")

-- A deleted set: its row hides its buttons until Blizzard reuses the row.
sets[2] = nil
Tick(0.01)
assert(not prot[1].shown and not prot[2].shown, "buttons on a deleted set's row")

-- The bank closing hides every button and stops a move.
ret[1].scripts.OnClick(ret[1])
assert(G.Running())
mock.fire("BANKFRAME_CLOSED")
assert(not holder.shown and not G.Running(), "the bank closing stops the move")
for _, pair in pairs(pairsOf) do assert(not pair[1].shown and not pair[2].shown, "buttons with the bank closed") end
assert(printed[#printed]:match("the bank closed%.$"), printed[#printed])
for k in pairs(pane) do assert(paneFields[k] or k == "selectedSetID", "wrote pane field " .. tostring(k)) end
for k in pairs(rows[1]) do assert(rowFields[k] or k == "setID", "wrote row field " .. tostring(k)) end
mock.fire("BANKFRAME_OPENED")
assert(holder.shown, "the bank opening again shows them")

-- A list without ForEachFrame gets no buttons and no error.
PaperDollFrame = { EquipmentManagerPane = { ScrollBox = mock.Frame("Frame") } }
ScarletUI.gearSetBankEvents, ScarletUI.gearSetBankRows = nil, nil
ScarletUI:SetupGearSetBank()
mock.fire("BANKFRAME_OPENED")
assert(not ScarletUI.gearSetBankRows, "buttons without a reachable list")

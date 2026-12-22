-- Run from the addon root: lua tests/bag-item-level.lua
local function noop() end
local contents = { [0] = { 101, 202 }, [-1] = { 303 } }
C_Container = {
    GetContainerNumSlots = function(bag) return bag == 0 and 2 or 1 end,
    GetContainerItemLink = function(bag, slot) return contents[bag][slot] end,
}
C_Item = {
    GetItemInfo = function(link) return "Item", nil, 1, link, nil, "Armor" end,
    -- Both error on an empty location, as the client's may.
    GetItemLink = function(location) return assert(contents[location.bag][location.slot], "GetItemLink of an empty slot") end,
    GetCurrentItemLevel = function(location) return assert(contents[location.bag][location.slot], "GetCurrentItemLevel of an empty slot") end,
}
ItemLocation = { CreateFromBagAndSlot = function(_, bag, slot)
    return { bag = bag, slot = slot, IsValid = function() return contents[bag][slot] ~= nil end }
end }
ITEM_QUALITY_COLORS = { [1] = { r = 1, g = 1, b = 1 } }
NUM_CONTAINER_FRAMES, BANK_CONTAINER, BACKPACK_CONTAINER, NUM_BAG_SLOTS = 1, -1, 0, 0
C_Timer = { After = function(_, callback) callback() end }
local function shown() return true end
CharacterFrame = { HookScript = noop, IsShown = shown }
EventRegistry = { RegisterCallback = noop }
hooksecurefunc = noop
C_Container.GetContainerItemInfo = noop
SetItemButtonDesaturated = noop
local tooltipScripts, tooltipLines = {}, {}
GameTooltip = {
    HookScript = function(_, script, hook) tooltipScripts[script] = hook end,
    GetOwner = function(self) return self.owner end,
    AddLine = function(_, text) tooltipLines[#tooltipLines + 1] = text end,
    Show = noop,
}

local function button(bag, slot)
    return {
        GetBagID = function() return bag end,
        GetID = function() return slot end,
        GetItemLocation = function() return ItemLocation:CreateFromBagAndSlot(bag, slot) end,
        GetChildren = function() end,
        HookScript = function(self, script, hook) self[script] = hook end,
        IsShown = function() return true end,
        GetWidth = function() return 37 end,
        GetHeight = function() return 37 end,
        CreateFontString = function()
            return {
                shown = true,
                SetFontObject = noop, SetTextColor = noop, SetPoint = noop, SetAtlas = noop, SetHeight = noop,
                SetShadowColor = noop, SetShadowOffset = noop, SetFont = noop,
                SetTexture = noop, SetBlendMode = noop, SetVertexColor = noop, SetSize = noop,
                GetFont = function() return "Font", 12 end,
                SetText = function(self, value) self.text = value end,
                Show = function(self) self.shown = true end,
                Hide = function(self) self.shown = false end,
                SetShown = function(self, shown) self.shown = shown end,
                IsShown = function(self) return self.shown end,
            }
        end,
        CreateTexture = function(self) return self:CreateFontString() end,
    }
end

for _, modern in ipairs({ false, true }) do
    local first, second, bank = button(0, 1), button(0, 2), button(-1, 1)
    contents[0][1] = 101
    ContainerFrame1 = {
        GetID = function() return 0 end, IsShown = function() return true end, HookScript = noop,
        GetName = function() return "ContainerFrame1" end,
    }
    -- Legacy Blizzard bag buttons are numbered in reverse slot order.
    ContainerFrame1Item1, ContainerFrame1Item2 = second, first
    ContainerFrameCombinedBags = { IsShown = shown, EnumerateValidItems = function() return ipairs({ first, second }) end }
    BankFrameItem1 = bank
    BankFrame = { IsShown = function() return true end, GetChildren = function() return bank end }
    ScarletUI = { retail = modern, db = { global = { itemLevelBag = true } }, events = {}, Timed = function(_, _, fn) return fn end }
    dofile("Modules/Helpers.lua") -- ScarletUI.Pause, ScarletUI:Spread
    ScarletUI.RegisterEventHandler = function(self, event, callback) self.events[event] = callback end
    dofile("Modules/ItemLevel.lua")
    dofile("Modules/CheapestItem.lua")
    ScarletUI:SetupItemLevels()
    assert(first.itemLevel.text == 101 and second.itemLevel.text == 202)
    assert(bank.itemLevel.text == 303, "Native bank item level missing")
    contents[0][1] = 404
    ScarletUI.events.BAG_UPDATE()
    assert(first.itemLevel.text == 404, "Bag event did not refresh item level")
    ScarletUI.events.BANKFRAME_OPENED()
    ScarletUI.events.PLAYERBANKSLOTS_CHANGED()
    assert(bank.itemLevel.text == 303)
    contents[0][1] = nil
    ScarletUI.events.BAG_UPDATE()
    assert(not first.itemLevel.shown, "Empty slot kept a stale item level")
    ScarletUI.db.global.itemLevelBag = false
    ScarletUI:BagItemLevel()
    assert(not second.itemLevel.shown and not bank.itemLevel.shown, "Item-level toggle failed")
    ScarletUI.db.global.itemLevelBag = true
    ScarletUI:BagItemLevel()
    assert(second.itemLevel.shown and bank.itemLevel.shown)
end
print("PASS: native Classic and modern bag/bank item levels, events, empty slots, and toggle")

-- An item that leaves its slot during any Pause of the spread refresh (sold, moved, unequipped)
-- is never asked about: no error, the other labels still come, and the next refresh clears its own.
do
    local bagButton, other = button(0, 1), button(0, 2)
    ContainerFrameCombinedBags = { IsShown = shown, EnumerateValidItems = function() return ipairs({ bagButton, other }) end }
    CharacterHeadSlot = button()
    GetInventorySlotInfo = function(name) return name == "HeadSlot" and 1 or 2 end
    GetInventoryItemLink = function(_, slot) return contents.worn[slot] end
    ItemLocation.CreateFromEquipmentSlot = function(_, slot)
        return { bag = "worn", slot = slot, IsValid = function() return contents.worn[slot] ~= nil end,
            IsEquipmentSlot = shown, GetEquipmentSlot = function() return slot end }
    end
    ScarletUI.db.global.itemLevelCharacter = true
    ScarletUI.GetWoWVersion = function() return "RETAIL", 110000 end
    ScarletUI.UpdateCheapestItem = noop
    local Pause, link = ScarletUI.Pause, 1000
    geterrorhandler = function() return error end -- what Spread reports fails the test
    for _, case in ipairs({ { bag = 0, event = "BAG_UPDATE", button = bagButton },
        { bag = "worn", event = "PLAYER_EQUIPMENT_CHANGED", button = CharacterHeadSlot } }) do
        local emptied, at = 0, 0
        repeat
            at, link = at + 1, link + 2 -- new items, so nothing about them is known yet
            contents.worn = {}
            contents[case.bag][1], contents[0][2] = link, link + 1
            local pauses = 0
            ScarletUI.Pause = function()
                pauses = pauses + 1
                if pauses == at then contents[case.bag][1] = nil end
            end
            ScarletUI.events[case.event]()
            if pauses >= at then emptied = emptied + 1 end
            if case.bag == 0 then
                assert(other.itemLevel.text == link + 1 and other.itemLevel.shown, "An emptied slot cost the next label")
            end
            contents[case.bag][1] = nil
            ScarletUI.events[case.event]()
            assert(not (case.button.itemLevel and case.button.itemLevel.shown), "An emptied slot kept its label")
        until pauses < at
        assert(emptied > 3, case.event .. ": only " .. emptied .. " pauses tried")
    end
    ScarletUI.Pause = Pause
    geterrorhandler = nil
    CharacterHeadSlot, GetInventorySlotInfo, GetInventoryItemLink, ItemLocation.CreateFromEquipmentSlot = nil, nil, nil, nil
end
print("PASS: a slot emptied during any pause of the refresh is never asked for its item")

-- The cheapest stack by sell price x count is outlined; unsellable items, consumables,
-- spell and crafting reagents, quest items, tools, and equipment set items are ignored.
-- Items are { sell price, class, subclass, is crafting reagent }.
local items = { [1] = { 3, 15 }, [2] = { 10, 15 }, [3] = { 0, 15 }, [4] = { 1, 0 }, [5] = { 1, 12 },
    [6] = { 1, 15 }, [7] = { 1, 2, 20 }, [8] = { 1, 19 }, [9] = { 1, 4 }, [10] = { 1, 7 },
    [11] = { 1, 3, nil, true }, [12] = { 1, 5 }, [17031] = { 1, 15, 1 }, [2901] = { 1, 15 },
    [14] = { 1, 15, 0 }, [15] = { 1, 15, 0 } }
-- Item 14 has a Use effect (a Cozy Sleeping Bag), 15 has none.
C_Item.GetItemSpell = function(id) if id == 14 or id == 4 then return "Unfurl", 1 end end
local stacks = { { itemID = 1, stackCount = 5 }, { itemID = 2, stackCount = 1 } }
C_Container.GetContainerItemInfo = function(bag, slot) return stacks[slot] end
local freeSlots, bagFamily = 0, 0
C_Container.GetContainerNumFreeSlots = function(bag) return bag == 0 and freeSlots or 0, bagFamily end
C_Container.GetContainerItemQuestInfo = function(bag, slot)
    return { isQuestItem = false, questID = stacks[slot].itemID == 6 and 1234 or nil }
end
C_Item.GetItemInfo = function(id)
    local item = items[id]
    if not item then return end -- info not loaded yet
    return "Item", nil, 1, 1, nil, "Junk", nil, nil, nil, nil, item[1], item[2], item[3], nil, nil, nil, item[4]
end
local pricey, cheap, custom = button(0, 1), button(0, 2), button(0, 2)
-- Unopened Blizzard frames enumerate empty entries up to their bag size.
local enumerated = { pricey, nil, cheap }
ContainerFrameCombinedBags = { IsShown = shown, EnumerateValidItems = function()
    return function(_, i) if i < 3 then return i + 1, enumerated[i + 1] end end, nil, 0
end }
ContainerFrame1Item1, ContainerFrame1Item2 = cheap, pricey
ScarletUI = { db = { global = { highlightCheapestItem = true, cheapestItemExclusions = {} } }, bagSlots = { [2] = custom },
    Timed = function(_, _, fn) return fn end }
dofile("Modules/Helpers.lua") -- ScarletUI.Pause, ScarletUI:Spread
local printed = {}
ScarletUI.Print = function(_, text) printed[#printed + 1] = text end
LibStub = function() return { NotifyChange = noop } end
C_Item.GetItemInfoInstant = function(name) if name == "Linen Cloth" then return 2589 end end
dofile("Modules/ItemLevel.lua") -- ScarletUI.GearSets
dofile("Modules/CheapestItem.lua")
-- No C_EquipmentSet yet: Era and TBC have no Equipment Manager.
ScarletUI:UpdateCheapestItem()
assert(cheap.cheapestGlow.shown and custom.cheapestGlow.shown, "Cheapest stack not highlighted")
assert(not pricey.cheapestGlow, "Stack worth more in total was highlighted")
-- An item whose info hasn't loaded holds the highlight back: leaving it out would highlight the
-- 15c stack over the 10c item. Its info arriving runs the update again.
ScarletUI.events, ScarletUI.RegisterEventHandler = {}, function(self, event, callback) self.events[event] = callback end
dofile("Modules/ItemLevel.lua")
ScarletUI:SetupItemLevels()
local loaded = items[2]
items[2] = nil
dofile("Modules/CheapestItem.lua") -- a new session: a loaded item stays loaded, so its facts are kept
ScarletUI:UpdateCheapestItem()
assert(not pricey.cheapestGlow and not cheap.cheapestGlow.shown, "Highlighted while an item's info was loading")
items[2] = loaded
ScarletUI.events.GET_ITEM_INFO_RECEIVED("GET_ITEM_INFO_RECEIVED", 2, true)
assert(cheap.cheapestGlow.shown and not pricey.cheapestGlow, "Loaded item info did not update the highlight")
-- An item that can't load is skipped instead of holding the highlight off.
items[2] = nil
dofile("Modules/CheapestItem.lua")
ScarletUI:UpdateCheapestItem()
ScarletUI.events.GET_ITEM_INFO_RECEIVED("GET_ITEM_INFO_RECEIVED", 2, false)
assert(pricey.cheapestGlow.shown and not cheap.cheapestGlow.shown, "Unloadable item held the highlight off")
items[2] = loaded
ScarletUI:UpdateCheapestItem()
-- An excluded item is skipped, so the next cheapest is highlighted; removing it brings it back.
assert(ScarletUI:ExcludeCheapestItem("|cffffffff|Hitem:2::::::::60:::::|h[Junk]|h|r") == 2)
assert(printed[#printed]:find("Remove it under Excluded Items", 1, true), "Settings exclusion gave the bag undo hint")
assert(pricey.cheapestGlow.shown and not cheap.cheapestGlow.shown, "Excluded item was highlighted")
ScarletUI:IncludeCheapestItem(2)
assert(cheap.cheapestGlow.shown and not pricey.cheapestGlow.shown, "Removed exclusion still skipped")
assert(ScarletUI:ParseItemID(" 1234 ") == 1234 and ScarletUI:ParseItemID("Linen Cloth") == 2589, "Item ID or name not parsed")
assert(ScarletUI:ExcludeCheapestItem("Nonexistent Item") == nil and ScarletUI:ExcludeCheapestItem("") == nil)
assert(next(ScarletUI.db.global.cheapestItemExclusions) == nil, "Unknown item was excluded")
-- Alt+left-click on a bag item excludes it, and again brings it back, saying so in chat each time.
local ctrl, alt, shift = false, true, false
IsControlKeyDown = function() return ctrl end
IsAltKeyDown = function() return alt end
IsShiftKeyDown = function() return shift end
printed = {}
cheap:OnClick("LeftButton")
assert(ScarletUI.db.global.cheapestItemExclusions[2] and pricey.cheapestGlow.shown, "Quick-exclude did not exclude")
assert(#printed == 1 and printed[1]:find("again to undo"), "No exclude confirmation")
cheap:OnClick("LeftButton")
assert(not ScarletUI.db.global.cheapestItemExclusions[2] and cheap.cheapestGlow.shown, "Second click did not undo")
assert(#printed == 2 and printed[2]:find("highlighted as your cheapest item again"), "No undo confirmation")
-- Other clicks and chords leave the list alone: right-click, Ctrl or Shift added (they dress up or
-- link too), Ctrl alone, no modifier, highlight off.
for _, case in ipairs({ { "RightButton", false, true, false }, { "LeftButton", true, true, false },
    { "LeftButton", false, true, true }, { "LeftButton", true, false, false }, { "LeftButton", false, false, false } }) do
    ctrl, alt, shift = case[2], case[3], case[4]
    cheap:OnClick(case[1])
end
ctrl, alt, shift = false, true, false
ScarletUI.db.global.highlightCheapestItem = false
cheap:OnClick("LeftButton")
ScarletUI.db.global.highlightCheapestItem = true
ScarletUI:UpdateCheapestItem()
assert(next(ScarletUI.db.global.cheapestItemExclusions) == nil and #printed == 2, "Wrong click changed exclusions")
local empty = stacks[2]
stacks[2] = nil
assert(ScarletUI:ToggleCheapestItem(0, 2) == nil and #printed == 2, "Empty slot toggled")
stacks[2] = empty
-- The highlighted item's tooltip gets a hint line; other items' do not.
GameTooltip.owner = pricey
tooltipScripts.OnTooltipSetItem(GameTooltip)
GameTooltip.owner = cheap
tooltipScripts.OnTooltipSetItem(GameTooltip)
assert(#tooltipLines == 1 and tooltipLines[1]:find("Alt+Click", 1, true) and not tooltipLines[1]:find("Ctrl"), "Cheapest tooltip hint wrong")
-- Set item lists are keyed by equipment slot and can have holes.
C_EquipmentSet = {
    GetEquipmentSetIDs = function() return { 0 } end,
    GetEquipmentSetInfo = function() return "Set" end,
    GetItemIDs = function(setID) assert(setID == 0); return { [1] = 50, [16] = 9 } end,
}
for id, kind in pairs({ [3] = "Unsellable item", [4] = "Consumable", [5] = "Quest item", [6] = "Quest starter",
    [7] = "Fishing pole", [8] = "Retail profession tool", [9] = "Equipment set item", [10] = "Trade good",
    [11] = "Crafting reagent", [12] = "Spell reagent", [17031] = "Rune of Teleportation (Miscellaneous > Reagent)",
    [2901] = "Mining Pick" }) do
    stacks[2] = { itemID = id, stackCount = 1 }
    ScarletUI:UpdateCheapestItem()
    assert(pricey.cheapestGlow.shown and not cheap.cheapestGlow.shown, kind .. " was highlighted")
end
-- A soulbound item with a Use effect that isn't a consumable is kept; unbound, gray (junk),
-- or without a Use effect it is still highlighted.
for _, case in ipairs({ { 14, true, 3, false, "Soulbound Use item" }, { 14, nil, 3, true, "Unbound Use item" },
    { 14, true, 0, true, "Soulbound gray Use item" }, { 15, true, 3, true, "Soulbound item without Use" },
    { 4, true, 1, false, "Soulbound consumable" } }) do
    stacks[2] = { itemID = case[1], stackCount = 1, isBound = case[2], quality = case[3] }
    ScarletUI:UpdateCheapestItem()
    assert(cheap.cheapestGlow.shown == case[4] and pricey.cheapestGlow.shown ~= case[4],
        case[5] .. (case[4] and " was not highlighted" or " was highlighted"))
end
ScarletUI.db.global.highlightCheapestItem = false
ScarletUI:UpdateCheapestItem()
assert(not pricey.cheapestGlow.shown and not custom.cheapestGlow.shown, "Highlight toggle failed")
C_EquipmentSet = nil

-- N cheapest: values 30, 10, 20, 10, 50, so N=1 is slot 2 (tie with 4 goes to the earlier slot)
-- and N=3 is slots 2, 3, 4. Every highlighted item gets the hint and Alt+Click.
items[13] = { 10, 15 }
stacks = { { itemID = 1, stackCount = 10 }, { itemID = 13, stackCount = 1 }, { itemID = 13, stackCount = 2 },
    { itemID = 2, stackCount = 1 }, { itemID = 13, stackCount = 5 } }
C_Container.GetContainerNumSlots = function() return #stacks end
ContainerFrameCombinedBags, ContainerFrame1 = nil, nil
local slots = {}
for slot = 1, 5 do slots[slot] = button(0, slot) end
ScarletUI.bagSlots = slots
ScarletUI.db.global.highlightCheapestItem = true
local function highlighted()
    local list = {}
    for slot = 1, 5 do local glow = slots[slot].cheapestGlow; if glow and glow.shown then list[#list + 1] = slot end end
    return table.concat(list, ",")
end
ScarletUI:UpdateCheapestItem()
assert(highlighted() == "2", "N=1 highlighted " .. highlighted())
-- Only with few free slots; a special bag's free slots don't count.
local most = ScarletUI.CHEAPEST_MAX_FREE_SLOTS
for _, case in ipairs({ { most + 1, "" }, { most, "2" }, { 30, "" }, { 0, "2" } }) do
    freeSlots = case[1]
    ScarletUI:UpdateCheapestItem()
    assert(highlighted() == case[2], case[1] .. " free slots highlighted " .. highlighted())
end
bagFamily, freeSlots = 1, 30
ScarletUI:UpdateCheapestItem()
assert(highlighted() == "2", "a quiver's free slots counted")
bagFamily, freeSlots = 0, 0
-- v1.6.0 saved the slider's raw value; 2.9999998 is still 3.
ScarletUI.db.global.cheapestItemCount = 2.9999998
ScarletUI:UpdateCheapestItem()
assert(highlighted() == "2,3,4", "Saved 2.9999998 highlighted " .. highlighted())
ScarletUI.db.global.cheapestItemCount = 3
ScarletUI:UpdateCheapestItem()
assert(highlighted() == "2,3,4", "N=3 highlighted " .. highlighted())
tooltipLines = {}
for slot = 1, 5 do
    GameTooltip.owner = slots[slot]
    tooltipScripts.OnTooltipSetItem(GameTooltip)
end
assert(#tooltipLines == 3 and tooltipLines[1]:find("One of your cheapest", 1, true), "N=3 tooltip hints wrong")
slots[4]:OnClick("LeftButton")
assert(ScarletUI.db.global.cheapestItemExclusions[2] and highlighted() == "1,2,3", "N=3 quick-exclude: " .. highlighted())
slots[4]:OnClick("LeftButton")
assert(highlighted() == "2,3,4", "N=3 undo: " .. highlighted())
ScarletUI.db.global.cheapestItemCount = 10
ScarletUI:UpdateCheapestItem()
assert(highlighted() == "1,2,3,4,5", "N above the item count")
print("PASS: cheapest bag item highlight, stack value, ignored item kinds, equipment sets, toggle, and N cheapest")

-- Junk in Blizzard's bags (combined and legacy frames) looks like ScarletUI's bags: a gray
-- icon and a gold coin. It stays gray when Blizzard un-grays icons on update or unlock,
-- and clears once the slot holds something else.
hooksecurefunc = function(name, hook)
    local original = _G[name]
    _G[name] = function(...) original(...) hook(...) end
end
for _, modern in ipairs({ true, false }) do
    SetItemButtonDesaturated = function(button, on) button.gray = on and true or false end
    stacks = { { itemID = 1, stackCount = 3, quality = 0 }, { itemID = 2, stackCount = 1, quality = 2 } }
    C_Container.GetContainerNumSlots = function() return #stacks end
    local junk, gear = button(0, 1), button(0, 2)
    if modern then
        ContainerFrameCombinedBags, ContainerFrame1 = { IsShown = shown, EnumerateValidItems = function() return ipairs({ junk, gear }) end }, nil
    else
        ContainerFrameCombinedBags = nil
        ContainerFrame1 = { IsShown = shown, GetID = function() return 0 end, GetName = function() return "ContainerFrame1" end }
        ContainerFrame1Item1, ContainerFrame1Item2 = gear, junk
    end
    ScarletUI = { db = { global = { highlightCheapestItem = false, cheapestItemExclusions = {} } } }
    dofile("Modules/Helpers.lua") -- ScarletUI.Pause, ScarletUI:Spread
    dofile("Modules/CheapestItem.lua")
    ScarletUI:UpdateCheapestItem()
    assert(junk.junkCoin.shown and junk.gray, "Junk not grayed with a coin")
    assert(not gear.gray and not gear.junkCoin, "Non-junk item styled as junk")
    SetItemButtonDesaturated(junk, false) -- Blizzard's item update
    SetItemButtonDesaturated(gear, false)
    assert(junk.gray and not gear.gray, "Blizzard's update un-grayed junk")
    stacks[1] = { itemID = 2, stackCount = 1, quality = 2 }
    stacks[2] = { itemID = 2, stackCount = 1, quality = 2, isLocked = true }
    ScarletUI:UpdateCheapestItem()
    assert(not junk.junkCoin.shown and not junk.gray, "Stale junk style on a slot that no longer holds junk")
    assert(gear.gray, "Picked-up item lost Blizzard's gray")
    stacks[1] = nil
    ScarletUI:UpdateCheapestItem()
    assert(not junk.junkCoin.shown and not junk.gray, "Empty slot kept the junk style")
end
hooksecurefunc = noop
print("PASS: Blizzard bag junk gray and coin, kept through Blizzard updates, cleared when the slot changes")

-- Inspect must work when only the namespaced item-level API exists.
local itemLink = "|cnIQ2:|Hitem:6214::::::::12:1487:::::::::|h[Heavy Copper Maul]|h|r"
UnitClass = function() return "Warrior", "WARRIOR" end
GetInventorySlotInfo = function(name) return name end
GetInventoryItemLink = function(_, slot) if slot == "MainHandSlot" then return itemLink end end
for _, api in ipairs({ "namespaced", "legacy", "baseOnly", "uncached", "baseFallback" }) do
    local baseLevel = api ~= "uncached" and 24 or nil
    C_Item.GetItemInfo = function()
        return "Heavy Copper Maul", itemLink, 1, baseLevel, nil, "Weapon", nil, nil, "INVTYPE_2HWEAPON"
    end
    C_Item.GetDetailedItemLevelInfo = nil
    GetDetailedItemLevelInfo = nil
    if api == "namespaced" then
        C_Item.GetDetailedItemLevelInfo = function(link) assert(link == itemLink); return 40 end
    elseif api == "legacy" then
        GetDetailedItemLevelInfo = function(link) assert(link == itemLink); return 40 end
    elseif api == "uncached" or api == "baseFallback" then
        C_Item.GetDetailedItemLevelInfo = function() return nil end
    end
    InspectFrame = button()
    InspectFrame.unit = "party3"
    InspectMainHandSlot = button()
    ScarletUI = { db = { global = { itemLevelInspect = true } }, retail = true }
    dofile("Modules/Helpers.lua") -- ScarletUI.Pause, ScarletUI:Spread
    ScarletUI.GetWoWVersion = function() return "FOREVER", 16001 end
    dofile("Modules/ItemLevel.lua")
    ScarletUI:InspectFrameItemLevel()
    local expected = (api == "namespaced" or api == "legacy") and 40 or baseLevel
    assert(ScarletUI.inspectFrameItemLevelText.text == "Item Level: " .. math.floor((expected or 0) * 2 / 16), api)
    if expected then
        assert(InspectMainHandSlot.itemLevel.text == expected, api)
    else
        assert(InspectMainHandSlot.itemLevel == nil, "Uncached item must not create a bogus overlay")
    end
end
print("PASS: inspect item levels with namespaced, legacy, and base APIs, uncached items, and two-handed weapons")

-- The native inspect average wins when it exists; 0 (data not loaded) falls back to the formula.
for native, expected in pairs({ [41.5] = 41, [0] = 3 }) do
    C_PaperDollInfo = { GetInspectItemLevel = function(unit) assert(unit == "party3"); return native end }
    dofile("Modules/ItemLevel.lua")
    ScarletUI:InspectFrameItemLevel()
    assert(ScarletUI.inspectFrameItemLevelText.text == "Item Level: " .. expected, native)
end
C_PaperDollInfo = nil
dofile("Modules/ItemLevel.lua")
print("PASS: native inspect item level with formula fallback")

-- Forever: another unit's class, links or native average can be secrets (in combat, before
-- inspect data loads). Comparing, parsing or adding them errors; the average goes blank.
local SECRET = setmetatable({}, { __add = function() error("arithmetic on a secret") end })
issecretvalue = function(value) return value == SECRET end
dofile("Modules/ItemLevel.lua")
local class, links, levels = UnitClass, GetInventoryItemLink, C_Item.GetDetailedItemLevelInfo
ScarletUI.inspectFrameItemLevelText:SetText("Item Level: 99") -- the last unit's
UnitClass = function() return "Hunter", SECRET end
ScarletUI:InspectFrameItemLevel()
assert(ScarletUI.inspectFrameItemLevelText.text == "", "Average from a secret class")
UnitClass = class
GetInventoryItemLink = function() return SECRET end
C_Item.GetDetailedItemLevelInfo = function() return SECRET end
ScarletUI.db.global.itemSetOutline = true -- would parse the link for its item ID
ScarletUI:InspectFrameItemLevel()
assert(ScarletUI.inspectFrameItemLevelText.text == "", "Average from secret links")
assert(not InspectMainHandSlot.itemLevel.shown, "Secret link labelled")
GetInventoryItemLink, C_Item.GetDetailedItemLevelInfo = links, levels
C_PaperDollInfo = { GetInspectItemLevel = function() return SECRET end }
dofile("Modules/ItemLevel.lua")
ScarletUI:InspectFrameItemLevel()
assert(ScarletUI.inspectFrameItemLevelText.text == "Item Level: 3", "Secret native average not skipped")
C_PaperDollInfo, issecretvalue, ScarletUI.db.global.itemSetOutline = nil, nil, nil
dofile("Modules/ItemLevel.lua")
print("PASS: secret inspect class, links and native average are never compared or parsed")

-- Forever shows the average under the level text without touching Blizzard's stat list.
local levelInfo = button()
CharacterLevelText = { GetParent = function() return levelInfo end }
GetAverageItemLevel = function() return 9, 3.6875, 7 end
ScarletUI.db.global.itemLevelCharacter = true
ScarletUI:CharacterFrameItemLevel()
local average, background = ScarletUI.characterFrameItemLevelText, ScarletUI.characterFrameItemLevelBackground
assert(average.text == "Item Level: 3" and average.shown and background.shown, "Forever average item level missing")
ScarletUI.db.global.itemLevelCharacter = false
ScarletUI:CharacterFrameItemLevel()
assert(not average.shown and not background.shown, "Character window toggle did not hide the average")
print("PASS: Forever character window average item level and toggle")

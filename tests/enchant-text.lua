-- Run from the addon root: lua tests/enchant-text.lua
-- Enchant text beside the character and inspect window slots.
local SLOT_NAMES = { "Head", "Neck", "Shoulder", "Back", "Chest", "Wrist", "Hands", "Waist", "Legs", "Feet",
    "Finger0", "Finger1", "Trinket0", "Trinket1", "MainHand", "SecondaryHand", "Ranged" }
-- Globals this test replaces, put back at the end for the tests that run after it.
local TOUCHED = { "C_Item", "ENCHANTED_TOOLTIP_LINE", "GetInventorySlotInfo", "GetInventoryItemLink",
    "C_TooltipInfo", "C_Timer", "UnitLevel", "IsPlayerSpell", "InspectFrame", "CreateFrame",
    "ScarletUIEnchantScanTooltipTextLeft1", "ScarletUIEnchantScanTooltipTextLeft2" }
for _, name in ipairs(SLOT_NAMES) do
    TOUCHED[#TOUCHED + 1] = "Character" .. name .. "Slot"
    TOUCHED[#TOUCHED + 1] = "Inspect" .. name .. "Slot"
end
local saved = {}
for _, name in ipairs(TOUCHED) do
    saved[name] = _G[name]
end

local version = { "FOREVER", 16001 }
ScarletUI = { db = { global = { enchantText = true } }, Timed = function(_, _, fn) return fn end }
dofile("Modules/Helpers.lua") -- ScarletUI.Pause, ScarletUI:Spread
ScarletUI.GetWoWVersion = function() return version[1], version[2] end

-- Items by ID: equip location, class, subclass.
local ITEMS = {
    [1] = { "INVTYPE_HEAD", 4, 4 },
    [2] = { "INVTYPE_NECK", 4, 0 },
    [3] = { "INVTYPE_FINGER", 4, 0 },
    [4] = { "INVTYPE_WEAPON", 2, 7 },      -- sword
    [5] = { "INVTYPE_SHIELD", 4, 6 },
    [6] = { "INVTYPE_HOLDABLE", 4, 0 },
    [7] = { "INVTYPE_RANGEDRIGHT", 2, 3 }, -- gun
    [8] = { "INVTYPE_RANGEDRIGHT", 2, 19 }, -- wand
    [9] = { "INVTYPE_2HWEAPON", 2, 20 },   -- fishing pole
    [10] = { "INVTYPE_CLOAK", 4, 1 },
    [11] = { "INVTYPE_TRINKET", 4, 0 },
}
C_Item = {
    GetItemInfoInstant = function(link)
        local id = tonumber(link:match("item:(%d+)"))
        local item = ITEMS[id]
        return id, nil, nil, item[1], nil, item[2], item[3]
    end,
}
ENCHANTED_TOOLTIP_LINE = "Enchanted: %s"
dofile("Modules/EnchantText.lua")
local E = ScarletUI.EnchantText

-- Links
assert(E.EnchantID("|cff1eff00|Hitem:4:1900:0:0:0:0:0:0:60|h[Sword]|h|r") == 1900)
assert(E.EnchantID("|Hitem:4::::::::60:::::|h[Sword]|h") == nil)
assert(E.EnchantID("item:4:0:0:0") == nil)
assert(E.EnchantID(nil) == nil)
assert(E.Unenchanted("|Hitem:4:1900:0:0|h[Sword]|h") == "|Hitem:4::0:0|h[Sword]|h")
print("PASS: enchant ID read from the item link")

-- Shortening
assert(E.Shorten("+60 Strength") == "+60 Strength")
assert(E.Shorten("+50 Critical Strike") == "+50 Critical Strike")
assert(E.Shorten("+190 Attack Power") == "+190 Attack Power")
assert(E.Shorten("|cnGREEN_FONT_COLOR:+15 All Stats|r |A:Professions-ChatIcon-Quality-Tier3:20:20|a") == "+15 All Stats")
assert(E.Shorten("|cff00ff00+7 Stamina|r") == "+7 Stamina")
assert(E.Shorten("+12 Critical Strike Rating") == "+12 Critical Strike")
assert(E.Shorten("+30 Spell Damage and Healing") == "+30 Spell Dmg & Heal")
assert(E.Shorten("Mana Regen 4 per 5 sec.") == "Mana Regen 4 per...")
assert(E.Shorten("+4 Mana every 5 sec.") == "+4 Mana every 5 sec.")
assert(E.Shorten("+8 Healing and +4 Mana every 5 sec.") == "+8 Heal & +4 MP5")
local cut = E.Shorten("Lifestealing Weapon of Unusual Length")
assert(cut == "Lifestealing Weap..." and #cut == 20, cut)
print("PASS: enchant text stripped of markup and shortened to fit")

-- Finding the enchant line
local GREEN, WHITE = { r = 0.1, g = 1, b = 0.1 }, { r = 1, g = 1, b = 1 }
local function L(text, color) return { text = text, color = color } end
assert(E.FindLine({ L("Sword", WHITE), L("Enchanted: +60 Strength", GREEN) }) == "+60 Strength")
local classic = { L("Sword", WHITE), L("Equip: +5 Agility", GREEN), L("Crusader", GREEN), L("Durability 90 / 90", WHITE) }
local base = { L("Sword", WHITE), L("Equip: +5 Agility", GREEN), L("Durability 90 / 90", WHITE) }
assert(E.FindLine(classic) == nil, "no Enchanted: line on Classic")
assert(E.FindLine(classic, base) == "Crusader")
assert(E.FindLine({ L("Sword", WHITE), L("Socket", WHITE) }, { L("Sword", WHITE) }) == nil, "only green lines count")
assert(E.FindLine({ L("Sword"), L("+3 Agility") }, { L("Sword") }) == "+3 Agility", "uncolored lines are a fallback")
print("PASS: enchant line found by the Enchanted: prefix or against the unenchanted tooltip")

-- Which slots can be enchanted
local R = E.RULES
local function Can(client, slot, id, enchanter)
    local item = ITEMS[id]
    return E.EnchantLevel(R[client], slot, item[2], item[3], item[1], enchanter)
end
assert(Can("FOREVER", "Head", 1) and Can("VANILLA", "Back", 10))
assert(Can("FOREVER", "Neck", 2) and not Can("FOREVER", "Trinket0", 11), "Forever has necklace enchants")
for _, client in ipairs({ "VANILLA", "TBC", "WOTLK", "CATA", "MOP", "RETAIL" }) do
    assert(not Can(client, "Neck", 2), client .. " has no necklace enchants")
end
assert(not Can("VANILLA", "Finger0", 3, true), "no ring enchants in Vanilla")
assert(Can("TBC", "Finger1", 3, true) and not Can("TBC", "Finger1", 3, false), "TBC rings are enchanter-only")
assert(Can("MOP", "Finger0", 3, true) and not Can("MOP", "Finger0", 3))
assert(Can("RETAIL", "Finger0", 3) and not Can("RETAIL", "Back", 10) and Can("RETAIL", "Head", 1))
assert(not Can("MOP", "Head", 1), "Mists has no head enchants")
assert(Can("VANILLA", "SecondaryHand", 5) and not Can("RETAIL", "SecondaryHand", 5), "shields")
assert(Can("RETAIL", "SecondaryHand", 4))
assert(not Can("TBC", "SecondaryHand", 6) and Can("CATA", "SecondaryHand", 6), "off-hand frills")
assert(Can("TBC", "Ranged", 7) and not Can("TBC", "Ranged", 8), "scopes on guns, not wands")
assert(not Can("FOREVER", "MainHand", 9), "fishing poles")
assert(not E.EnchantLevel(nil, "Head", 4, 4, "INVTYPE_HEAD"), "unknown clients flag nothing")
-- Each slot's earliest level (sources in EnchantText.lua).
for client, slots in pairs({
    VANILLA = { Head = 50, Shoulder = 55, Back = 1, Chest = 1, Wrist = 1, Hands = 1, Legs = 1, Feet = 1 },
    FOREVER = { Head = 50, Neck = 1, Shoulder = 55, Back = 1, Chest = 1, Wrist = 1, Hands = 1, Legs = 1, Feet = 1 },
    TBC = { Head = 50, Shoulder = 55, Back = 1, Chest = 1, Wrist = 1, Hands = 1, Legs = 1, Feet = 1 },
    MOP = { Shoulder = 60, Back = 1, Chest = 1, Wrist = 1, Hands = 1, Legs = 1, Feet = 1 },
    RETAIL = { Head = 90, Shoulder = 1, Chest = 1, Legs = 1, Feet = 1 },
}) do
    for slot, needed in pairs(slots) do assert(R[client].armor[slot] == needed, client .. " " .. slot) end
    for slot in pairs(R[client].armor) do assert(slots[slot], client .. " has no " .. slot .. " enchants") end
end
assert(Can("TBC", "Finger0", 3, true) == 50 and Can("MOP", "Finger0", 3, true) == 50 and Can("RETAIL", "Finger0", 3) == 1)
assert(Can("TBC", "Ranged", 7) == 5 and Can("TBC", "MainHand", 4) == 1 and Can("MOP", "SecondaryHand", 6) == 1)
print("PASS: enchantable slots per expansion, rings for enchanters, shields, frills, scopes")

-- The character window
local function FontString()
    local f = { shown = false }
    function f:SetFont(_, size) self.size = size end
    function f:GetFont() return "Fonts\\FRIZQT__.TTF", 10 end
    function f:SetWordWrap() end
    function f:ClearAllPoints() self.point = nil end
    function f:SetPoint(point, _, relative, x, y)
        assert(not self.point, "placed once")
        self.point, self.y = point .. ">" .. relative, y
    end
    function f:SetWidth(width) self.width = width end
    function f:SetJustifyH(justify) self.justify = justify end
    function f:SetText(text) self.text = text end
    function f:SetTextColor(r, g, b) self.color = { r, g, b } end
    function f:Show() self.shown = true end
    function f:Hide() self.shown = false end
    return f
end
local function Button()
    return { CreateFontString = function() return FontString() end, GetWidth = function() return 37 end }
end
local slotIDs = {}
for index, name in ipairs(SLOT_NAMES) do
    slotIDs[name .. "Slot"] = index
    _G["Character" .. name .. "Slot"] = Button()
    _G["Inspect" .. name .. "Slot"] = Button()
end
GetInventorySlotInfo = function(name) return assert(slotIDs[name], name) end
local equipped = {}
GetInventoryItemLink = function(unit, slotID) return equipped[unit] and equipped[unit][slotID] end
local function Equip(unit, items)
    equipped[unit] = {}
    for slot, link in pairs(items) do
        equipped[unit][slotIDs[slot .. "Slot"]] = link
    end
end
local TIPS = {
    [1900] = "Crusader",
    [2504] = "+30 Spell Damage and Healing",
}
local tooltipCalls, loaded = 0, true
C_TooltipInfo = {
    GetHyperlink = function(link)
        tooltipCalls = tooltipCalls + 1
        if not loaded then return { lines = {} } end
        local lines = { { leftText = "Item", leftColor = WHITE } }
        local text = TIPS[E.EnchantID(link)]
        if text then lines[2] = { leftText = text, leftColor = GREEN } end
        return { lines = lines }
    end,
}
local timers = {}
local levels = { player = 60, target = 60 }
UnitLevel = function(unit) return levels[unit] or 0 end
C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end }
local function Label(prefix, slot) return _G[prefix .. slot .. "Slot"].scarletEnchant end

Equip("player", {
    Head = "item:1:2504:0", Neck = "item:2::0", Back = "item:10::0", Finger0 = "item:3::0",
    Trinket0 = "item:11::0", MainHand = "item:4:1900:0", SecondaryHand = "item:5::0", Ranged = "item:8::0",
})
ScarletUI:UpdateEnchantTexts("Character", "player")
local head = Label("Character", "Head")
assert(head.text == "+30 Spell Dmg & Heal" and head.shown and head.point == "LEFT>RIGHT", head.text)
assert(head.color[2] > 0.9 and head.color[1] < 0.3, "enchants are green")
assert(head.size == 10 and head.width == nil, "side text keeps its size and runs free")
local mainHand = Label("Character", "MainHand")
assert(mainHand.text == "Crusader" and mainHand.point == "TOP>BOTTOM" and mainHand.justify == "CENTER")
assert(mainHand.y < 0, "under the slot, clear of the item level centred on it")
assert(mainHand.size == 8 and mainHand.width == 42, "small, and no wider than the slot and its gap")
local back = Label("Character", "Back")
assert(back.text == "No enchant" and back.color[1] == 1 and back.color[2] < 0.3, "missing enchants are red")
local shield = Label("Character", "SecondaryHand")
assert(shield.text == "No enchant" and shield.point == "TOP>BOTTOM" and shield.width == 42, "every weapon's text goes under it")
local neck = Label("Character", "Neck")
assert(neck.text == "No enchant" and neck.shown and neck.point == "LEFT>RIGHT", "Forever flags a bare necklace")
assert(Label("Character", "Trinket0") == nil and Label("Character", "Finger0") == nil)
assert(Label("Character", "Ranged") == nil, "wands take no scope")
assert(Label("Character", "Hands") == nil, "empty slots stay blank")
print("PASS: character window enchants, No enchant on enchantable slots only, toward the model or under the weapon")

-- Enchant texts are cached by enchant ID; reads of an uncached item retry.
local calls = tooltipCalls
ScarletUI:UpdateEnchantTexts("Character", "player")
assert(tooltipCalls == calls, "known enchants are not read again")
loaded = false
Equip("player", { Head = "item:1:2505:0" })
TIPS[2505] = "+8 Stamina"
ScarletUI:UpdateEnchantTexts("Character", "player")
assert(not head.shown and #timers == 1, "an unloaded tooltip shows nothing and retries")
ScarletUI:UpdateEnchantTexts("Character", "player")
assert(#timers == 1, "one retry at a time")
loaded = true
table.remove(timers)()
assert(head.shown and head.text == "+8 Stamina")
assert(not Label("Character", "Back").shown and not Label("Character", "MainHand").shown, "unequipped slots clear")
assert(not Label("Character", "Neck").shown)
print("PASS: enchant cache, retry for uncached items, cleared slots")

-- Events while an item loads never give up on its enchant; the timed retries stop after three.
loaded = false
TIPS[2506] = "+10 Agility"
Equip("player", { Head = "item:1:2506:0" })
for _ = 1, 6 do
    ScarletUI:UpdateEnchantTexts("Character", "player") -- equip, inventory and inspect events
end
for _ = 1, 3 do
    assert(#timers == 1, "retries while the item is unread")
    table.remove(timers)()
end
assert(#timers == 0 and not head.shown, "timed retries stop after three")
loaded = true
ScarletUI:UpdateEnchantTexts("Character", "player")
assert(head.shown and head.text == "+10 Agility", "a late-loading enchant is read on the next event")
print("PASS: unread enchants are never cached as missing; timed retries are capped")

-- The toggle hides everything.
ScarletUI.db.global.enchantText = false
ScarletUI:UpdateEnchantTexts("Character", "player")
assert(not head.shown)
ScarletUI.db.global.enchantText = true
print("PASS: enchant toggle")

-- TBC: rings for an enchanter, never on inspect; the inspect window gets the same labels.
version = { "TBC", 20505 }
IsPlayerSpell = function(spellID) return spellID == 28029 end
Equip("player", { Finger0 = "item:3::0", Ranged = "item:7::0" })
ScarletUI:UpdateEnchantTexts("Character", "player")
assert(Label("Character", "Finger0").text == "No enchant" and Label("Character", "Ranged").text == "No enchant")
assert(Label("Character", "Ranged").point == "TOP>BOTTOM" and Label("Character", "Ranged").width == 42, "the ranged slot's too")
InspectFrame = { unit = "target" }
Equip("target", { Finger0 = "item:3::0", Back = "item:10:1900:0" })
ScarletUI:UpdateEnchantTexts("Inspect", "target")
assert(Label("Inspect", "Finger0") == nil, "inspect can't tell whether the player enchants")
assert(Label("Inspect", "Back").text == "Crusader")
Equip("player", { Neck = "item:2::0" })
ScarletUI:UpdateEnchantTexts("Character", "player")
assert(not Label("Character", "Neck").shown, "TBC never flags a necklace")
IsPlayerSpell = function() return false end
ScarletUI:UpdateEnchantTexts("Character", "player")
assert(not Label("Character", "Finger0").shown, "rings need Enchanting in TBC")
print("PASS: TBC rings for enchanters, scopes, inspect window")
-- Forever: a necklace on inspect is flagged when bare and shows its enchant when not.
version = { "FOREVER", 16001 }
Equip("target", { Neck = "item:2::0" })
ScarletUI:UpdateEnchantTexts("Inspect", "target")
assert(Label("Inspect", "Neck").text == "No enchant" and Label("Inspect", "Neck").shown)
Equip("target", { Neck = "item:2:1900:0" })
ScarletUI:UpdateEnchantTexts("Inspect", "target")
assert(Label("Inspect", "Neck").text == "Crusader", "an enchanted necklace isn't flagged")
print("PASS: Forever necklace enchants, ignored on other clients")
-- Forever: another unit's links can be secrets in combat; they are never parsed.
local SECRET = {}
issecretvalue = function(value) return value == SECRET end
Equip("target", { Back = SECRET })
ScarletUI:UpdateEnchantTexts("Inspect", "target")
assert(not Label("Inspect", "Back").shown, "secret link labelled")
issecretvalue = nil
print("PASS: secret inspect links skipped")

-- "No enchant" waits for the slot's earliest level, by the wearer's own level.
local function Shown(prefix, slot)
    local label = Label(prefix, slot)
    return label and label.shown and label.text or nil
end
for _, case in ipairs({ { "Character", "player", "target" }, { "Inspect", "target", "player" } }) do
    local prefix, unit, other = case[1], case[2], case[3]
    Equip(unit, { Head = "item:1::0", Shoulder = "item:10::0", Back = "item:10::0", Neck = "item:2::0", Ranged = "item:7::0" })
    for slot, needed in pairs({ Head = 50, Shoulder = 55, Ranged = 5, Back = 1, Neck = 1 }) do
        levels[unit], levels[other] = needed - 1, 60
        ScarletUI:UpdateEnchantTexts(prefix, unit)
        assert(not Shown(prefix, slot), prefix .. " " .. slot .. " flagged below level " .. needed)
        levels[unit], levels[other] = needed, 1
        ScarletUI:UpdateEnchantTexts(prefix, unit)
        assert(Shown(prefix, slot) == "No enchant", prefix .. " " .. slot .. " not flagged at level " .. needed)
    end
end
print("PASS: No enchant only from the slot's earliest level, just below and at it, by the wearer's level")
-- An inspected level that isn't known flags nothing, and an enchant shows at any level.
issecretvalue = function(value) return value == SECRET end
Equip("target", { Head = "item:1:1900:0", Back = "item:10::0" })
for _, unknown in ipairs({ -1, 0, SECRET, 1 }) do
    levels.target = unknown
    ScarletUI:UpdateEnchantTexts("Inspect", "target")
    assert(Shown("Inspect", "Head") == "Crusader", "enchant hidden by level")
    assert(Shown("Inspect", "Back") == (unknown == 1 and "No enchant" or nil), "unknown level flagged")
end
issecretvalue = nil
levels.player, levels.target = 60, 60
print("PASS: unknown inspect level flags nothing; enchants show at any level")

-- Mists and Retail have no ranged slot: both weapons' text still goes under them.
version = { "MOP", 50504 }
CharacterRangedSlot = nil
Equip("player", { MainHand = "item:4::0", SecondaryHand = "item:6::0" })
ScarletUI:UpdateEnchantTexts("Character", "player")
assert(Label("Character", "SecondaryHand").point == "TOP>BOTTOM" and Label("Character", "MainHand").point == "TOP>BOTTOM")
assert(Label("Character", "SecondaryHand").text == "No enchant", "Mists off-hand frills")
print("PASS: two-weapon layout")

-- Classic tooltips: the enchant is the green line the unenchanted item lacks.
C_TooltipInfo = nil
ENCHANTED_TOOLTIP_LINE = nil
local tipLines, tipLink = {}, nil
CreateFrame = function()
    local tip = {}
    function tip:SetOwner() end
    function tip:ClearLines() end
    function tip:Hide() end
    function tip:SetHyperlink(link) tipLink = link end
    function tip:NumLines()
        tipLines = { { "Sword", WHITE } }
        if E.EnchantID(tipLink) then tipLines[2] = { "Fiery Weapon", GREEN } end
        for i, line in ipairs(tipLines) do
            _G["ScarletUIEnchantScanTooltipTextLeft" .. i] = {
                GetText = function() return line[1] end,
                GetTextColor = function() return line[2].r, line[2].g, line[2].b end,
            }
        end
        return #tipLines
    end
    return tip
end
version = { "VANILLA", 11507 }
CharacterRangedSlot = Button()
Equip("player", { MainHand = "item:4:803:0" })
ScarletUI:UpdateEnchantTexts("Character", "player")
assert(Label("Character", "MainHand").text == "Fiery Weapon")
print("PASS: hidden tooltip scan on clients without C_TooltipInfo")

CharacterRangedSlot = nil
for _, name in ipairs(TOUCHED) do
    _G[name] = saved[name]
end

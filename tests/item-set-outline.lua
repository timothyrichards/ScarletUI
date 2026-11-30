-- Run from the addon root: lua tests/item-set-outline.lua
-- Items saved in an Equipment Manager gear set get a teal outline (its own texture, never
-- touching the quality border) on every button ItemLevelText draws on. Membership comes from
-- C_EquipmentSet.GetItemIDs, cached until EQUIPMENT_SETS_CHANGED; the Characters viewer passes
-- saved set names instead, and inspect passes false. The toggle and empty slots hide it.
local function noop() end
local sets = { [1] = { name = "Ret", items = { [1] = 10, [16] = 11, [17] = 0 } },
    [2] = { name = "Prot", items = { [1] = 10, [11] = 12, [12] = 12 } } }
local lookups = 0
C_EquipmentSet = {
    GetEquipmentSetIDs = function() lookups = lookups + 1; local ids = {}; for id in pairs(sets) do ids[#ids + 1] = id end; table.sort(ids); return ids end,
    GetEquipmentSetInfo = function(id) return sets[id].name end,
    GetItemIDs = function(id) return sets[id].items end,
}
C_Item = { GetItemInfo = function() return "Item", nil, 4, 60, nil, "Armor" end }
C_Container = {}
ItemLocation = {}
ITEM_QUALITY_COLORS = { [4] = { r = 1, g = 1, b = 1 } }

local function texture()
    return {
        shown = true,
        SetFontObject = noop, SetTextColor = noop, SetShadowColor = noop, SetShadowOffset = noop, SetFont = noop,
        GetFont = function() return "Font", 12 end, SetText = noop,
        SetTexture = function(self, path) self.path = path end,
        SetVertexColor = function(self, r, g, b) self.color = { r, g, b } end,
        SetPoint = function(self) self.points = (self.points or 0) + 1 end,
        Show = function(self) self.shown = true end,
        Hide = function(self) self.shown = false end,
        SetShown = function(self, shown) self.shown = shown end,
        IsShown = function(self) return self.shown end,
    }
end
local function button()
    local textures = {}
    local b = { textures = textures }
    function b:CreateTexture() local t = texture(); textures[#textures + 1] = t; return t end
    b.CreateFontString = b.CreateTexture
    return b
end
local function outline(b)
    for _, t in ipairs(b.textures) do
        if t.path == "Interface\\Common\\WhiteIconFrame" then return t end
    end
end

ScarletUI = { db = { global = { itemSetOutline = true } }, events = {} }
ScarletUI.RegisterEventHandler = function(self, event, callback) self.events[event] = callback end
dofile("Modules/ItemLevel.lua")
-- Only the event registration is exercised; the rest of setup needs Blizzard frames.
CharacterFrame = { HookScript = noop }
EventRegistry = { RegisterCallback = noop }
ScarletUI.retail = true
local redrawn = 0
ScarletUI.CharacterFrameItemLevel = function() redrawn = redrawn + 1 end
ScarletUI.BagItemLevel = function() redrawn = redrawn + 1 end
ScarletUI:SetupItemLevels()
assert(ScarletUI.events.EQUIPMENT_SETS_CHANGED, "EQUIPMENT_SETS_CHANGED not registered")

local inSet, plain, slotZero = button(), button(), button()
ScarletUI.ItemLevelText("|cffa335ee|Hitem:10::::::::60:::::|h[Helm]|h|r", nil, inSet, true)
ScarletUI.ItemLevelText("|Hitem:2::::|h[Plain]|h", nil, plain, true)
ScarletUI.ItemLevelText("|Hitem:0::::|h[Empty]|h", nil, slotZero, true)
local ring = outline(inSet)
assert(ring and ring.shown, "Gear set item not outlined")
assert(ring.color[1] == 0 and ring.color[2] == 0.8 and ring.color[3] == 0.8, "Outline not teal")
assert(ring.points == 2, "Outline not inset inside the quality border")
assert(not outline(plain), "Item in no gear set outlined")

-- Built once: redrawing does not ask the client again until the sets change.
local before = lookups
ScarletUI.ItemLevelText("|Hitem:10::::|h[Helm]|h", nil, inSet, true)
ScarletUI.ItemLevelText("|Hitem:2::::|h[Plain]|h", nil, plain, true)
assert(lookups == before, "Gear sets not cached")

-- Saving a set: the cache is dropped and the character window and bags redraw.
sets[3] = { name = "Holy", items = { [1] = 2 } }
redrawn = 0
ScarletUI.events.EQUIPMENT_SETS_CHANGED("EQUIPMENT_SETS_CHANGED")
assert(redrawn == 2, "Set change did not redraw the character window and bags")
ScarletUI.ItemLevelText("|Hitem:2::::|h[Plain]|h", nil, plain, true)
assert(outline(plain) and outline(plain).shown, "Item in a newly saved set not outlined")
sets[3] = nil
ScarletUI.events.EQUIPMENT_SETS_CHANGED("EQUIPMENT_SETS_CHANGED")
ScarletUI.ItemLevelText("|Hitem:2::::|h[Plain]|h", nil, plain, true)
assert(not outline(plain).shown, "Item of a deleted set kept the outline")

-- Inspect (false) never outlines; the viewer's saved names do, and an empty list does not.
local inspect, viewer = button(), button()
ScarletUI.ItemLevelText("|Hitem:10::::|h[Helm]|h", nil, inspect, true, false)
assert(not outline(inspect), "Inspected item outlined from our own gear sets")
ScarletUI.ItemLevelText("|Hitem:2::::|h[Plain]|h", nil, viewer, true, { "Alt Tank" })
assert(outline(viewer) and outline(viewer).shown, "Viewer item with saved set names not outlined")
ScarletUI.ItemLevelText("|Hitem:10::::|h[Helm]|h", nil, viewer, true, {})
assert(not outline(viewer).shown, "Viewer item with no saved sets outlined")

-- /sui setcheck prints the hovered item's gear sets, each once, in set order.
local printed
ScarletUI.Print = function(_, text) printed = text end
GameTooltip = { GetItem = function() return "Helm", "|Hitem:10::::|h[Helm]|h" end }
GetMouseFoci = function() return { inSet } end
ScarletUI:SetCheck()
assert(printed:find("gear sets Ret, Prot,", 1, true) and printed:find("outline shown", 1, true), printed)
GameTooltip.GetItem = function() return "Ring", "|Hitem:12::::|h[Ring]|h" end
ScarletUI:SetCheck()
assert(printed:find("gear sets Prot,", 1, true), "Item in two slots of one set listed twice: " .. printed)
GameTooltip.GetItem = function() return "Plain", "|Hitem:2::::|h[Plain]|h" end
ScarletUI:SetCheck()
assert(printed:find("gear sets none", 1, true), printed)

-- Empty slots and the toggle hide it.
ScarletUI.ItemLevelText(nil, nil, inSet, true)
assert(not ring.shown, "Empty slot kept the outline")
ScarletUI.ItemLevelText("|Hitem:10::::|h[Helm]|h", nil, inSet, true)
assert(ring.shown)
ScarletUI.db.global.itemSetOutline = false
ScarletUI.ItemLevelText("|Hitem:10::::|h[Helm]|h", nil, inSet, true)
assert(not ring.shown, "Toggle did not hide the outline")
assert(#inSet.textures == 1, "Outline texture recreated instead of reused")

-- Era and TBC: no Equipment Manager, no outline, no event.
ScarletUI.db.global.itemSetOutline = true
C_EquipmentSet = nil
dofile("Modules/ItemLevel.lua")
ScarletUI.events, ScarletUI.itemLevelEventRegistered = {}, nil
ScarletUI.CharacterFrameItemLevel, ScarletUI.BagItemLevel = noop, noop
ScarletUI:SetupItemLevels()
assert(not ScarletUI.events.EQUIPMENT_SETS_CHANGED, "EQUIPMENT_SETS_CHANGED registered without an Equipment Manager")
local era = button()
ScarletUI.ItemLevelText("|Hitem:10::::|h[Helm]|h", nil, era, true)
assert(not outline(era), "Outlined without an Equipment Manager")

print("PASS: gear set outline, teal inside the quality border, cached sets, EQUIPMENT_SETS_CHANGED, viewer names, inspect, setcheck, toggle")

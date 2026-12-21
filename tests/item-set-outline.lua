-- Run from the addon root: lua tests/item-set-outline.lua
-- Items saved in an Equipment Manager gear set get a teal glow (the cheapest-item glow's art,
-- ScarletUI.SetItemGlow) in place of the quality border, which is faded out and restored when
-- the button stops glowing, on every button ItemLevelText draws on. Membership comes from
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
        SetBlendMode = function(self, mode) self.blend = mode end,
        SetSize = function(self, w, h) self.size = { w, h } end,
        SetAlpha = function(self, a) self.alpha = a end,
        SetPoint = noop,
        Show = function(self) self.shown = true end,
        Hide = function(self) self.shown = false end,
        SetShown = function(self, shown) self.shown = shown end,
        IsShown = function(self) return self.shown end,
    }
end
local function button()
    local textures = {}
    local b = { textures = textures, IconBorder = texture() }
    function b:CreateTexture() local t = texture(); textures[#textures + 1] = t; return t end
    b.CreateFontString = b.CreateTexture
    function b:GetWidth() return 37 end
    b.GetHeight = b.GetWidth
    return b
end
local function outline(b)
    for _, t in ipairs(b.textures) do
        if t.path == "Interface\\Buttons\\UI-ActionButton-Border" then return t end
    end
end

ScarletUI = { db = { global = { itemSetOutline = true } }, events = {}, Timed = function(_, _, fn) return fn end }
dofile("Modules/Helpers.lua") -- ScarletUI.Pause, ScarletUI:Spread
ScarletUI.RegisterEventHandler = function(self, event, callback) self.events[event] = callback end
dofile("Modules/CheapestItem.lua") -- ScarletUI.SetItemGlow
dofile("Modules/ItemLevel.lua")
-- Only the event registration is exercised; the rest of setup needs Blizzard frames.
CharacterFrame = { HookScript = noop, IsShown = function() return true end }
EventRegistry = { RegisterCallback = noop }
ScarletUI.retail = true
local redrawn = 0
ScarletUI.CharacterFrameItemLevel = function() redrawn = redrawn + 1 end
ScarletUI.UpdateCheapestItem = function() redrawn = redrawn + 1 end -- the bag refresh's last step
C_Timer = { After = function(_, fn) fn() end }
ScarletUI:SetupItemLevels()
assert(ScarletUI.events.EQUIPMENT_SETS_CHANGED, "EQUIPMENT_SETS_CHANGED not registered")

local inSet, plain, slotZero = button(), button(), button()
ScarletUI.ItemLevelText("|cffa335ee|Hitem:10::::::::60:::::|h[Helm]|h|r", nil, inSet, true)
ScarletUI.ItemLevelText("|Hitem:2::::|h[Plain]|h", nil, plain, true)
ScarletUI.ItemLevelText("|Hitem:0::::|h[Empty]|h", nil, slotZero, true)
local ring = outline(inSet)
assert(ring and ring.shown, "Gear set item not glowing")
assert(ring.color[1] == 0 and ring.color[2] == 0.8 and ring.color[3] == 0.8, "Glow not teal")
assert(ring.blend == "ADD" and ring.size[1] == 37 * 1.8, "Glow does not look like the cheapest-item glow")
assert(inSet.IconBorder.alpha == 0, "Quality border still shown under the glow")
assert(not outline(plain), "Item in no gear set glowing")
assert(plain.IconBorder.alpha == nil, "Quality border of an item never in a set touched")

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
assert(outline(plain) and outline(plain).shown, "Item in a newly saved set not glowing")
sets[3] = nil
ScarletUI.events.EQUIPMENT_SETS_CHANGED("EQUIPMENT_SETS_CHANGED")
ScarletUI.ItemLevelText("|Hitem:2::::|h[Plain]|h", nil, plain, true)
assert(not outline(plain).shown, "Item of a deleted set kept the glow")
assert(plain.IconBorder.alpha == 1, "Quality border not back after the set was deleted")

-- A reused button (bag sort, swapped items) gets its quality border back.
local reused = button()
ScarletUI.ItemLevelText("|Hitem:11::::|h[Sword]|h", nil, reused, true)
assert(outline(reused).shown and reused.IconBorder.alpha == 0)
ScarletUI.ItemLevelText("|Hitem:2::::|h[Plain]|h", nil, reused, true)
assert(not outline(reused).shown and reused.IconBorder.alpha == 1, "Reused button kept the glow")

-- Inspect (false) never glows; the viewer's saved names do, and an empty list does not.
local inspect, viewer = button(), button()
ScarletUI.ItemLevelText("|Hitem:10::::|h[Helm]|h", nil, inspect, true, false)
assert(not outline(inspect), "Inspected item glowing from our own gear sets")
ScarletUI.ItemLevelText("|Hitem:2::::|h[Plain]|h", nil, viewer, true, { "Alt Tank" })
assert(outline(viewer) and outline(viewer).shown, "Viewer item with saved set names not glowing")
ScarletUI.ItemLevelText("|Hitem:10::::|h[Helm]|h", nil, viewer, true, {})
assert(not outline(viewer).shown and viewer.IconBorder.alpha == 1, "Viewer item with no saved sets glowing")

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

-- Empty slots and the toggle hide it and bring the quality border back.
ScarletUI.ItemLevelText(nil, nil, inSet, true)
assert(not ring.shown and inSet.IconBorder.alpha == 1, "Empty slot kept the glow")
ScarletUI.ItemLevelText("|Hitem:10::::|h[Helm]|h", nil, inSet, true)
assert(ring.shown and inSet.IconBorder.alpha == 0)
ScarletUI.db.global.itemSetOutline = false
ScarletUI.ItemLevelText("|Hitem:10::::|h[Helm]|h", nil, inSet, true)
assert(not ring.shown, "Toggle did not hide the glow")
assert(inSet.IconBorder.alpha == 1, "Toggle did not restore the quality border")
assert(#inSet.textures == 1, "Glow texture recreated instead of reused")

-- A button without a quality border texture still glows.
ScarletUI.db.global.itemSetOutline = true
local bare = button()
bare.IconBorder = nil
ScarletUI.ItemLevelText("|Hitem:10::::|h[Helm]|h", nil, bare, true)
assert(outline(bare).shown, "Button without IconBorder not glowing")

-- Era and TBC: no Equipment Manager, no glow, no event.
C_EquipmentSet = nil
dofile("Modules/ItemLevel.lua")
ScarletUI.events, ScarletUI.itemLevelEventRegistered = {}, nil
ScarletUI.CharacterFrameItemLevel, ScarletUI.BagItemLevel = noop, noop
ScarletUI:SetupItemLevels()
assert(not ScarletUI.events.EQUIPMENT_SETS_CHANGED, "EQUIPMENT_SETS_CHANGED registered without an Equipment Manager")
local era = button()
ScarletUI.ItemLevelText("|Hitem:10::::|h[Helm]|h", nil, era, true)
assert(not outline(era), "Glowing without an Equipment Manager")

print("PASS: gear set glow, teal in place of the quality border, restored on reuse/set delete/toggle, cached sets, EQUIPMENT_SETS_CHANGED, viewer names, inspect, setcheck")

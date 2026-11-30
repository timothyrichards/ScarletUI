-- Run from the addon root: lua tests/item-set-outline.lua
-- Set items get a teal outline (its own texture, never touching the quality border) on every
-- button ItemLevelText draws on; setID is cached per item ID and uncached items retry on
-- GET_ITEM_INFO_RECEIVED. The toggle and empty slots hide it. Forever leaves setID nil on
-- classic tier pieces, so the tooltip's ITEM_SET_NAME line ("Battlegear of Might (2/8)") counts too.
local function noop() end
local loaded = { [1] = true, [2] = true } -- item IDs whose data the client has
local setIDs = { [3] = 845 } -- 1 and 3 are set pieces, 2 is not; 1 only says so in its tooltip
local calls = 0
C_Item = { GetItemInfo = function(item)
    local id = tonumber(item) or tonumber(tostring(item):match("item:(%d+)"))
    calls = calls + 1
    if not loaded[id] then return end
    return "Item", nil, 4, 60, nil, "Armor", nil, nil, nil, nil, 1, 4, 1, 1, 0, setIDs[id], false
end }
ITEM_SET_NAME = "%s (%d/%d)"
C_TooltipInfo = { GetItemByID = function(id)
    local lines = { { leftText = "Item" }, { leftText = "Durability 100 / 100" } }
    if id == 1 then lines[3] = { leftText = "Battlegear of Might (2/8)" } end
    return { lines = lines }
end }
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
        SetPoint = function(self, point, x, y) self.points = (self.points or 0) + 1 end,
        Show = function(self) self.shown = true end,
        Hide = function(self) self.shown = false end,
        SetShown = function(self, shown) self.shown = shown end,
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
ScarletUI.UpdateCheapestItem = noop
ScarletUI:SetupItemLevels()
assert(ScarletUI.events.GET_ITEM_INFO_RECEIVED, "GET_ITEM_INFO_RECEIVED not registered")

local set, plain, uncached = button(), button(), button()
ScarletUI.ItemLevelText("|cffa335ee|Hitem:1::::::::60:::::|h[Set Piece]|h|r", nil, set, true)
ScarletUI.ItemLevelText("|Hitem:2::::|h[Plain]|h", nil, plain, true)
ScarletUI.ItemLevelText("|Hitem:3::::|h[Loading]|h", nil, uncached, true)
local ring = outline(set)
assert(ring and ring.shown, "Set item without a setID not outlined from its tooltip set line")
assert(ring.color[1] == 0 and ring.color[2] == 0.8 and ring.color[3] == 0.8, "Outline not teal")
assert(ring.points == 2, "Outline not inset inside the quality border")
assert(not outline(plain), "Non-set item outlined")
assert(not outline(uncached), "Uncached item outlined before its data loaded")

-- Cached per item ID: redrawing the same item does not ask the client again.
local before = calls
ScarletUI.ItemLevelText("|Hitem:1::::|h[Set Piece]|h", nil, set, true)
ScarletUI.ItemLevelText("|Hitem:2::::|h[Plain]|h", nil, plain, true)
assert(calls == before, "setID lookup not cached")

-- The data arrives: the waiting button is outlined; an unrelated event changes nothing.
ScarletUI.events.GET_ITEM_INFO_RECEIVED("GET_ITEM_INFO_RECEIVED", 99, true)
loaded[3] = true
ScarletUI.events.GET_ITEM_INFO_RECEIVED("GET_ITEM_INFO_RECEIVED", 3, true)
assert(outline(uncached) and outline(uncached).shown, "Uncached set item not outlined once loaded")

-- Empty slots and the toggle hide it.
ScarletUI.ItemLevelText(nil, nil, set, true)
assert(not ring.shown, "Empty slot kept the outline")
ScarletUI.ItemLevelText("|Hitem:1::::|h[Set Piece]|h", nil, set, true)
assert(ring.shown)
ScarletUI.db.global.itemSetOutline = false
ScarletUI.ItemLevelText("|Hitem:1::::|h[Set Piece]|h", nil, set, true)
assert(not ring.shown, "Toggle did not hide the outline")
assert(#set.textures == 1, "Outline texture recreated instead of reused")
-- A button reused for another item before the data arrived is left alone.
loaded[3] = nil
dofile("Modules/ItemLevel.lua") -- fresh cache
ScarletUI.itemLevelEventRegistered = nil
ScarletUI:SetupItemLevels()
local reused = button()
ScarletUI.ItemLevelText("|Hitem:3::::|h[Loading]|h", nil, reused, true)
ScarletUI.ItemLevelText("|Hitem:2::::|h[Plain]|h", nil, reused, true)
loaded[3] = true
ScarletUI.events.GET_ITEM_INFO_RECEIVED("GET_ITEM_INFO_RECEIVED", 3, true)
assert(not outline(reused), "Reused button outlined for the item it no longer shows")

print("PASS: set item outline, teal inside the quality border, cached setID, GET_ITEM_INFO_RECEIVED retry, toggle")

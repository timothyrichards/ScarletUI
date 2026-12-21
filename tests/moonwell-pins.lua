-- Run from the addon root: python tools/run-tests.py
-- Moonwell map pins (Modules/ZoneLevels.lua): the coordinate table has the 15
-- moonwells on known Classic zone maps, coordinates within 0-100; the map data
-- provider shows only the current zone's pins, with tooltips, and the option
-- hides them all.
local function noop() end
ScarletUI = { db = { global = { moonwellPins = true } }, GetWoWVersion = function() return "VANILLA" end }

-- Fake frames: enough of CreateFrame for the pins.
local frames = {}
function CreateFrame()
    local frame = { scripts = {}, shown = true }
    function frame:SetScript(name, fn) self.scripts[name] = fn end
    function frame:Show() self.shown = true end
    function frame:Hide() self.shown = false end
    function frame:SetPoint(_, _, _, x, y) self.x, self.y = x, y end
    function frame:SetScale(scale) self.scale = scale end
    function frame:CreateTexture()
        return { SetAllPoints = noop, SetTexture = function(t, path) frame.texture = path end, SetTexCoord = noop }
    end
    frame.SetSize, frame.ClearAllPoints, frame.SetFrameLevel = noop, noop, noop
    frames[#frames + 1] = frame
    return frame
end
local tooltip = {}
GameTooltip = { SetOwner = noop, Show = noop, Hide = noop,
    AddLine = function(_, text) tooltip[#tooltip + 1] = text end }

MapCanvasDataProviderMixin = { GetMap = function(self) return self.owningMap end }
function CreateFromMixins(mixin) local t = {}; for k, v in pairs(mixin) do t[k] = v end; return t end
local mapID, canvasScale = 1440, 2
local canvas = { GetWidth = function() return 1000 end, GetHeight = function() return 500 end }
WorldMapFrame = { dataProviders = {},
    GetMapID = function() return mapID end, GetCanvas = function() return canvas end,
    GetCanvasScale = function() return canvasScale end }
function WorldMapFrame:AddDataProvider(provider) provider.owningMap = self; self.dataProviders[provider] = true end

dofile("Modules/ZoneLevels.lua")

-- The table: 15 wells, each on a known zone map, coordinates in range, a place name.
local ZONES = { [1450] = "Moonglade", [1451] = "Silithus", [1440] = "Ashenvale", [1448] = "Felwood",
    [1431] = "Duskwood", [1453] = "Stormwind City", [1438] = "Teldrassil", [1444] = "Feralas" }
local wells = ScarletUI.moonwells
assert(#wells == 15, #wells)
for i, well in ipairs(wells) do
    assert(ZONES[well[1]], "unknown zone map on well " .. i)
    assert(well[2] > 0 and well[2] < 100 and well[3] > 0 and well[3] < 100, "coordinates of well " .. i)
    assert(type(well[4]) == "string" and well[4] ~= "", "place of well " .. i)
end

ScarletUI:SetupZoneLevels()
local provider = ScarletUI.moonwellProvider
assert(provider and WorldMapFrame.dataProviders[provider])

-- Ashenvale shows its four wells, placed at their coordinates at any zoom.
provider:RefreshAllData()
local function Shown() local n = 0; for _, f in ipairs(frames) do if f.shown then n = n + 1 end end; return n end
assert(#frames == 4 and Shown() == 4)
local pin = frames[1]
assert(pin.texture == "Interface\\Icons\\Spell_Nature_StarFall" and pin.scale == 0.5)
assert(math.abs(pin.x * pin.scale - 602) < 1e-6 and math.abs(pin.y * pin.scale + 364.5) < 1e-6)
pin.scripts.OnEnter(pin)
assert(tooltip[1] == "East of Mystral Lake" and tooltip[2] == "Moonwell (Mooncloth)")

-- Another zone swaps the pins; a zone without wells shows none.
mapID = 1444
provider:RefreshAllData()
assert(Shown() == 2 and #frames == 6)
mapID = 1429
provider:RefreshAllData()
assert(Shown() == 0)

-- The option hides every pin, and they come back when it is turned on.
mapID = 1450
ScarletUI.db.global.moonwellPins = false
ScarletUI:UpdateMoonwellPins()
assert(Shown() == 0)
ScarletUI.db.global.moonwellPins = true
ScarletUI:UpdateMoonwellPins()
assert(Shown() == 3)

-- Retail and Mists have other map IDs and shapes: no pins there.
ScarletUI.moonwellProvider = nil
ScarletUI.GetWoWVersion = function() return "MOP" end
ScarletUI:SetupZoneLevels()
assert(ScarletUI.moonwellProvider == nil)

-- Appends a zone's level range to the world map hover label, colored by
-- difficulty like Retail. Era, TBC Anniversary, and Forever call
-- C_Map.GetMapLevels for this label but get no data, so levels come from this
-- table of Classic UIMapIDs. A post-hook on the label's SetLabel edits only the
-- stored label text; Blizzard's OnUpdate script is not replaced.
-- The same Classic zone maps get pins at the moonwells that work for Tailoring's
-- Mooncloth, through a map data provider of our own (WorldMapFrame:AddDataProvider);
-- the pins are our frames on the map canvas, nothing of Blizzard's is hooked.
-- Only a character with Tailoring sees them.
local ZONE_LEVELS = {
    -- Eastern Kingdoms
    [1416] = { 30, 40 }, -- Alterac Mountains
    [1417] = { 30, 40 }, -- Arathi Highlands
    [1418] = { 35, 45 }, -- Badlands
    [1419] = { 45, 55 }, -- Blasted Lands
    [1428] = { 50, 58 }, -- Burning Steppes
    [1430] = { 55, 60 }, -- Deadwind Pass
    [1426] = { 1, 10 }, -- Dun Morogh
    [1431] = { 18, 30 }, -- Duskwood
    [1423] = { 53, 60 }, -- Eastern Plaguelands
    [1429] = { 1, 10 }, -- Elwynn Forest
    [1941] = { 1, 10 }, -- Eversong Woods
    [1942] = { 10, 20 }, -- Ghostlands
    [1424] = { 20, 30 }, -- Hillsbrad Foothills
    [1957] = { 70, 70 }, -- Isle of Quel'Danas
    [1432] = { 10, 20 }, -- Loch Modan
    [1433] = { 15, 25 }, -- Redridge Mountains
    [1427] = { 43, 50 }, -- Searing Gorge
    [1421] = { 10, 20 }, -- Silverpine Forest
    [1434] = { 30, 45 }, -- Stranglethorn Vale
    [1435] = { 35, 45 }, -- Swamp of Sorrows
    [1425] = { 40, 50 }, -- The Hinterlands
    [1420] = { 1, 10 }, -- Tirisfal Glades
    [1436] = { 10, 20 }, -- Westfall
    [1422] = { 51, 58 }, -- Western Plaguelands
    [1437] = { 20, 30 }, -- Wetlands
    -- Kalimdor
    [1440] = { 18, 30 }, -- Ashenvale
    [1447] = { 45, 55 }, -- Azshara
    [1943] = { 1, 10 }, -- Azuremyst Isle
    [1950] = { 10, 20 }, -- Bloodmyst Isle
    [1439] = { 10, 20 }, -- Darkshore
    [1443] = { 30, 40 }, -- Desolace
    [1411] = { 1, 10 }, -- Durotar
    [1445] = { 35, 45 }, -- Dustwallow Marsh
    [1448] = { 48, 55 }, -- Felwood
    [1444] = { 40, 50 }, -- Feralas
    [1412] = { 1, 10 }, -- Mulgore
    [1451] = { 55, 60 }, -- Silithus
    [1442] = { 15, 27 }, -- Stonetalon Mountains
    [1446] = { 40, 50 }, -- Tanaris
    [1438] = { 1, 10 }, -- Teldrassil
    [1413] = { 10, 25 }, -- The Barrens
    [1441] = { 25, 35 }, -- Thousand Needles
    [1449] = { 48, 55 }, -- Un'Goro Crater
    [1452] = { 55, 60 }, -- Winterspring
    -- Outland
    [1949] = { 65, 68 }, -- Blade's Edge Mountains
    [1944] = { 58, 63 }, -- Hellfire Peninsula
    [1951] = { 64, 67 }, -- Nagrand
    [1953] = { 67, 70 }, -- Netherstorm
    [1948] = { 67, 70 }, -- Shadowmoon Valley
    [1952] = { 62, 65 }, -- Terokkar Forest
    [1946] = { 60, 64 }, -- Zangarmarsh
}

-- Blizzard's area label thresholds: zones entirely below you are not yellow.
local function DifficultyColor(minLevel, maxLevel)
    local level = UnitLevel("player")
    local color
    if level < minLevel then
        color = GetQuestDifficultyColor(minLevel)
    elseif level > maxLevel then
        color = GetQuestDifficultyColor(maxLevel - 2)
    else
        color = QuestDifficultyColors.difficult
    end
    return string.format("|cff%02x%02x%02x", color.r * 255, color.g * 255, color.b * 255)
end

local function AddZoneLevels(label, labelType, name)
    -- A color code means the client or another addon (Leatrix Maps) already added levels.
    if labelType ~= MAP_AREA_LABEL_TYPE.AREA_NAME or not name or name:find("|c", 1, true)
        or not ScarletUI.db.global.zoneLevels then
        return
    end
    local map = label.dataProvider:GetMap()
    local mapID = map:GetMapID()
    local info = C_Map.GetMapInfoAtPosition(mapID, map:GetNormalizedCursorPosition())
    local levels = info and info.mapID ~= mapID and ZONE_LEVELS[info.mapID]
    if levels then
        local minLevel, maxLevel = levels[1], levels[2]
        local range = minLevel == maxLevel and minLevel or minLevel .. "-" .. maxLevel
        label.labelInfoByType[labelType].name = name .. DifficultyColor(minLevel, maxLevel)
            .. " (" .. range .. ")|r"
    end
end

-- Moonwells usable for Mooncloth: Classic UIMapID, x, y on that map, place name.
-- Thalanaar is on the Feralas map in Classic (its east edge), not Thousand Needles.
local MOONWELLS = {
    { 1450, 46.2, 45.4, "Nighthaven, by the flight masters" },
    { 1450, 52.5, 41.5, "Nighthaven, by the druid trainer" },
    { 1450, 48.6, 33.0, "Nighthaven, north end" },
    { 1451, 49.0, 37.7, "Cenarion Hold" },
    { 1440, 60.2, 72.9, "East of Mystral Lake" },
    { 1440, 53.6, 46.0, "Shael'dryn's well, northeast of Astranaar" },
    { 1440, 62.1, 51.0, "Raynewood Retreat" },
    { 1440, 59.3, 60.0, "Raynewood Tower" },
    { 1448, 32.4, 66.5, "Ruins of Constellas" },
    { 1448, 35.2, 59.8, "Jaedenar" },
    { 1431, 49.2, 33.3, "Twilight Grove" },
    { 1453, 35.5, 65.7, "The Park" },
    { 1438, 56.0, 62.0, "Dolanaar" },
    { 1444, 32.6, 43.9, "Feathermoon Stronghold" },
    { 1444, 89.6, 46.3, "Thalanaar" },
}
ScarletUI.moonwells = MOONWELLS

local PIN_SIZE = 16

-- Tailoring's skill line, and its rank spells up to TBC's Master (26790, which
-- Era and Forever lack). Source: wago.tools SkillLine and SpellName for Era 1.15.8,
-- TBC 2.5.5 and Forever 1.60.1; not checked in game.
local TAILORING = 197
local TAILORING_RANKS = { 3908, 3909, 3910, 12180, 26790 }
local hasTailoring = false -- the last readable answer

local function ShowMoonwellTooltip(pin)
    GameTooltip:SetOwner(pin, "ANCHOR_RIGHT")
    GameTooltip:AddLine(pin.place)
    GameTooltip:AddLine("Moonwell (Mooncloth)", 1, 1, 1)
    GameTooltip:Show()
end

local function CreateMoonwellPin(canvas, place)
    local pin = CreateFrame("Frame", nil, canvas)
    pin:SetSize(PIN_SIZE, PIN_SIZE)
    local icon = pin:CreateTexture(nil, "OVERLAY")
    icon:SetAllPoints()
    icon:SetTexture("Interface\\Icons\\Spell_Nature_StarFall") -- Moonfire's moon beam
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    pin.place = place
    pin:SetScript("OnEnter", ShowMoonwellTooltip)
    pin:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return pin
end

-- Our pins on the map canvas: placed on each refresh and zoom, kept at one size on screen.
local function CreateMoonwellProvider()
    local provider = CreateFromMixins(MapCanvasDataProviderMixin)
    local pins = {}
    function provider:RemoveAllData()
        for _, pin in pairs(pins) do pin:Hide() end
    end
    function provider:RefreshAllData()
        self:RemoveAllData()
        local map = self:GetMap()
        if not map or not hasTailoring or not ScarletUI.db.global.moonwellPins then return end
        local mapID, canvas = map:GetMapID(), map:GetCanvas()
        local scale = 1 / map:GetCanvasScale()
        local levels = map.GetPinFrameLevelsManager and map:GetPinFrameLevelsManager()
        for i, well in ipairs(MOONWELLS) do
            if well[1] == mapID then
                local pin = pins[i] or CreateMoonwellPin(canvas, well[4])
                pins[i] = pin
                if levels then pin:SetFrameLevel(levels:GetValidFrameLevel("PIN_FRAME_LEVEL_AREA_POI")) end
                pin:SetScale(scale)
                pin:ClearAllPoints()
                pin:SetPoint("CENTER", canvas, "TOPLEFT",
                    well[2] / 100 * canvas:GetWidth() / scale, -well[3] / 100 * canvas:GetHeight() / scale)
                pin:Show()
            end
        end
    end
    provider.OnCanvasScaleChanged = provider.RefreshAllData
    return provider
end

-- Redraws the moonwell pins after their option changes.
function ScarletUI:UpdateMoonwellPins()
    if self.moonwellProvider then self.moonwellProvider:RefreshAllData() end
end

-- Looks for Tailoring again, and redraws an open map if it was learned, dropped
-- or has only now loaded. A closed map redraws when it opens.
local function UpdateTailoring()
    local has = ScarletUI:HasProfession(TAILORING, TAILORING_RANKS)
    if has == nil or has == hasTailoring then return end
    hasTailoring = has
    if WorldMapFrame:IsShown() then ScarletUI:UpdateMoonwellPins() end
end

function ScarletUI:SetupZoneLevels()
    -- Retail and Mists show levels natively, and their UIMapIDs differ from this table's.
    local client = self:GetWoWVersion()
    if not WorldMapFrame or (client ~= "VANILLA" and client ~= "TBC" and client ~= "FOREVER") then
        return
    end
    if not self.zoneLevelsHooked then
        for provider in pairs(WorldMapFrame.dataProviders) do
            if provider.Label and provider.Label.labelInfoByType then
                hooksecurefunc(provider.Label, "SetLabel", AddZoneLevels)
                self.zoneLevelsHooked = true
            end
        end
    end
    if not self.moonwellProvider and WorldMapFrame.AddDataProvider and MapCanvasDataProviderMixin then
        self.moonwellProvider = CreateMoonwellProvider()
        WorldMapFrame:AddDataProvider(self.moonwellProvider)
        local watcher = CreateFrame("Frame")
        for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "SKILL_LINES_CHANGED", "SPELLS_CHANGED" }) do
            watcher:RegisterEvent(event)
        end
        watcher:SetScript("OnEvent", self:Timed("Moonwells", UpdateTailoring))
        UpdateTailoring()
    end
end

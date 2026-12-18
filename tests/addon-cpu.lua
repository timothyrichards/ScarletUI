-- Run from the addon root: python tools/run-tests.py
-- The CPU panel beside the AddOn List (Modules/AddonCPU.lua), on a mocked
-- profiler: the figures are Blizzard's (its percent formatting and its
-- add-on share), loaded add-ons only, heaviest Current first, a header click
-- sorts by that column and a second click reverses, add-ons using nothing
-- fold into a count, secret figures keep the last list, the panel follows the
-- AddOn List and its switch, sits left where the right has no room, and says
-- so when the profiler is off.
local mock = dofile("tests/mock.lua")

ScarletUI = { defaults = { global = {} }, originalUIDefaults = { global = {} } }
dofile("Modules/AddonCPU.lua")
local CPU = ScarletUI.AddonCPU
ScarletUI.db = { global = { addonCPU = { enabled = true } } }

-- Blizzard's FormatProfilerPercent, from a share.
assert(CPU.Format(0.5) == "50%" and CPU.Format(0.0123) == "1%" and CPU.Format(0.00456) == "0.5%")
assert(CPU.Format(0.000456) == "0.05%" and CPU.Format(0.00009) == "0%" and CPU.Format(0) == "0%")
-- Blizzard's share: the add-on against the frame without the other add-ons.
assert(CPU.Share(10, 4, 1) == 1 / 7 and CPU.Share(0, 0, 0) == 0)

-- The profiler: application 10 ms and add-ons 4 ms for every metric; per
-- add-on figures by metric (Recent 1, Session 0, Peak 4, as Enum).
Enum = { AddOnProfilerMetric = { SessionAverageTime = 0, RecentAverageTime = 1, PeakTime = 4 } }
local addons = {
    -- name, title, loaded, { [metric] = ms }
    { "Alpha", "|cff00ff00Alpha|r", true, { [1] = 1, [0] = 3, [4] = 1 } },
    { "Bravo", "Bravo", true, { [1] = 3, [0] = 1, [4] = 2 } },
    { "Charlie", "Charlie", true, { [1] = 2, [0] = 2, [4] = 3 } },
    { "Idle1", "Idle One", true, { [1] = 0, [0] = 0, [4] = 0 } },
    { "Idle2", "Idle Two", true, { [1] = 0, [0] = 0, [4] = 0 } },
    { "Off", "Not Loaded", false, { [1] = 5, [0] = 5, [4] = 5 } },
}
local byName, enabled, secret = {}, true, false
for _, a in ipairs(addons) do byName[a[1]] = a end
C_AddOns = {
    GetNumAddOns = function() return #addons end,
    GetAddOnInfo = function(i) return addons[i][1], addons[i][2] end,
    IsAddOnLoaded = function(i) return addons[i][3] end,
}
C_AddOnProfiler = {
    IsEnabled = function() return enabled end,
    GetApplicationMetric = function() return 10 end,
    GetOverallMetric = function() return 4 end,
    GetAddOnMetric = function(name, metric)
        if secret then return mock.SECRET end
        return byName[name][4][metric]
    end,
}
local cvar
GetCVar = function(name) return name == "addonPerformanceMsgWarning" and cvar or nil end

AddonList = CreateFrame("Frame", "AddonList", UIParent)
AddonList:SetWidth(600)
AddonList:Hide()
UIParent:SetWidth(1920)
ScarletUI:SetupAddonCPU()
assert(ScarletUI.addonCPUSupported)
local panel = ScarletUIAddonCPU
assert(panel and not panel:IsShown(), "closed with the AddOn List")
assert(panel.parent == UIParent, "our own frame, not parented into Blizzard's")
local driver
for _, f in ipairs(mock.frames) do if f.parent == AddonList then driver = f end end

-- The client fires a child's OnShow and OnHide with its parent's.
local function Open() AddonList:Show(); driver.scripts.OnShow(driver) end
local function Close() AddonList:Hide(); driver.scripts.OnHide(driver) end

local function Rows()
    local list = {}
    for _, row in ipairs(panel.rows) do
        if row:IsShown() then
            list[#list + 1] = row.name.text .. " " .. row.cols[1].text .. " " .. row.cols[2].text .. " " .. row.cols[3].text
        end
    end
    return table.concat(list, ", ")
end

Open()
assert(panel:IsShown())
-- Shares: Alpha 1/7, 3/9, 1/7; Bravo 3/9, 1/7, 2/8; Charlie 2/8, 2/8, 3/9.
assert(Rows() == "Bravo 33% 14% 25%, Charlie 25% 25% 33%, |cff00ff00Alpha|r 14% 33% 14%", Rows())
assert(panel.idle.text == "2 more add-ons using no CPU", panel.idle.text)
assert(panel.about.text:find("share of frame time", 1, true))
-- Right of the AddOn List.
assert(panel.points[1][1] == "TOPLEFT" and panel.points[1][2] == AddonList and panel.points[1][3] == "TOPRIGHT")

-- A header click sorts by it; a second click reverses. Names go A to Z first.
local function Click(text)
    for _, f in ipairs(mock.frames) do
        if f.kind == "Button" and f.points[1] and f.points[1][2].text == text then return f.scripts.OnClick(f) end
    end
    error("no header " .. text)
end
Click("Peak")
assert(Rows():match("^Charlie.*Bravo.*Alpha"), Rows())
Click("Peak")
assert(Rows():match("^|cff00ff00Alpha.*Bravo.*Charlie"), Rows())
Click("Average")
assert(Rows():match("^|cff00ff00Alpha.*Charlie.*Bravo"), Rows())
Click("AddOn")
assert(Rows():match("^|cff00ff00Alpha.*Bravo.*Charlie"), "names A to Z, colour codes ignored: " .. Rows())
Click("AddOn")
assert(Rows():match("^Charlie.*Bravo.*Alpha"), Rows())
assert(ScarletUI.db.global.addonCPU.sortKey == "title" and ScarletUI.db.global.addonCPU.sortAscending == false)

-- Past Blizzard's warning share, a figure is red.
Click("Current")
cvar = "0.3"
panel.scripts.OnUpdate(panel, 1) -- a second on
assert(panel.rows[1].cols[1].textColor[2] < 0.5 and panel.rows[1].cols[2].textColor[2] == 1)

-- Secret figures keep the last list.
local before = Rows()
secret = true
panel.scripts.OnUpdate(panel, 1) -- a second on
assert(Rows() == before)
secret = false

-- Profiler off: only the note.
enabled = false
CPU.Refresh()
assert(not panel.list:IsShown() and panel.about.text:find("turned off", 1, true))
enabled = true
CPU.Refresh()
assert(panel.list:IsShown())

-- Follows the AddOn List and the switch.
Close()
assert(not panel:IsShown())
ScarletUI.db.global.addonCPU.enabled = false
Open()
assert(not panel:IsShown())
ScarletUI.db.global.addonCPU.enabled = true
ScarletUI:UpdateAddonCPU()
assert(panel:IsShown())

-- No room on the right: left of it.
AddonList.GetRight = function() return 1700 end
CPU.Refresh()
local last = panel.points[#panel.points - 1]
assert(last[1] == "TOPRIGHT" and last[2] == AddonList and last[3] == "TOPLEFT")

-- No profiler: nothing set up, no setting.
mock.reset()
ScarletUI = { defaults = { global = {} }, originalUIDefaults = { global = {} } }
dofile("Modules/AddonCPU.lua")
AddonList = CreateFrame("Frame", "AddonList", UIParent)
ScarletUI:SetupAddonCPU()
assert(not ScarletUI.addonCPUSupported and ScarletUIAddonCPU == nil)

print("addon-cpu ok")

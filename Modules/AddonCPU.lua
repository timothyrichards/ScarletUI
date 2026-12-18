-- AddOn CPU: a panel beside the game's AddOn List, while it is open, listing
-- every loaded add-on's CPU figures from the client's own profiler
-- (C_AddOnProfiler), heaviest first. The AddOn List itself shows only the
-- totals and one add-on at a time in its tooltips.
--
-- The figures are the AddOn List's own (Blizzard_AddOnList/AddonList.lua,
-- GetAddonMetricPercent and FormatProfilerPercent, the same on every client's
-- UI source as of December 2026): the add-on's time against the frame's time
-- with the other add-ons taken out, as a percent, for the metrics its header
-- shows: RecentAverageTime (Current), SessionAverageTime (Average) and
-- PeakTime (Peak). Red past the addonPerformanceMsgWarning CVar, as there.
--
-- Taint: nothing of Blizzard's is hooked or written. The panel is ours, on
-- UIParent, anchored beside the AddOn List. A 1 px frame of ours parented to
-- the AddOn List tells us when it opens and closes (a child's OnShow and
-- OnHide follow its parent's), the pattern Better LFG's driver uses. Nothing
-- here is secure, so it works in combat too.

local ns = {}
ScarletUI.AddonCPU = ns

ScarletUI.defaults.global.addonCPU = { enabled = true }
ScarletUI.originalUIDefaults.global.addonCPU = { enabled = false }

-- Read fresh each time: Restore Defaults replaces the saved table.
local function Settings() return ScarletUI.db.global.addonCPU end

local WIDTH = 400
local ROW_H = 16
local COLUMNS = { -124, -62, 0 } -- each figure's right edge from the list's right
ns.KEYS = { "title", "current", "average", "peak" }
local HEADERS = { "AddOn", "Current", "Average", "Peak" }
local IDLE = 0.0001 -- below this every figure shows as 0%

-- Blizzard's FormatProfilerPercent, from a share (0.5 is 50%).
function ns.Format(share)
    local pct = (share or 0) * 100
    if pct >= 1 then
        return ("%.0f%%"):format(pct)
    elseif pct >= 0.1 then
        return ("%.1f%%"):format(pct)
    elseif pct >= 0.01 then
        return ("%.2f%%"):format(pct)
    end
    return "0%"
end

-- Blizzard's GetAddonMetricPercent: the add-on against the application's time
-- with every other add-on taken out. 0 where Blizzard shows nothing.
function ns.Share(app, overall, addon)
    local total = app - overall + addon
    if total <= 0 then return 0 end
    return addon / total
end

local function SortName(title)
    return (title:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", ""):lower())
end

-- Every loaded add-on's figures, and how many use nothing. Nil while any
-- figure is secret (keep showing the last ones).
function ns.Collect()
    local P, M, isSecret = C_AddOnProfiler, Enum.AddOnProfilerMetric, issecretvalue or function() return false end
    local metrics = { current = M.RecentAverageTime, average = M.SessionAverageTime, peak = M.PeakTime }
    local totals = {}
    for key, metric in pairs(metrics) do
        local app, overall = P.GetApplicationMetric(metric), P.GetOverallMetric(metric)
        if isSecret(app) or isSecret(overall) then return nil end
        totals[key] = { app, overall }
    end
    local entries, idle = {}, 0
    for i = 1, C_AddOns.GetNumAddOns() do
        local name, title = C_AddOns.GetAddOnInfo(i)
        if C_AddOns.IsAddOnLoaded(i) then
            local entry = { name = name, title = title or name }
            entry.sortName = SortName(entry.title)
            local busy = false
            for key, metric in pairs(metrics) do
                local value = P.GetAddOnMetric(name, metric)
                if isSecret(value) then return nil end
                entry[key] = ns.Share(totals[key][1], totals[key][2], value)
                busy = busy or entry[key] >= IDLE
            end
            if busy then entries[#entries + 1] = entry else idle = idle + 1 end
        end
    end
    return entries, idle
end

-- Highest first for the figures, A to Z for names; ties by name.
function ns.Sort(entries, key, ascending)
    table.sort(entries, function(a, b)
        if key ~= "title" and a[key] ~= b[key] then
            if ascending then return a[key] < b[key] end
            return a[key] > b[key]
        end
        if a.sortName ~= b.sortName then
            if key == "title" and not ascending then return a.sortName > b.sortName end
            return a.sortName < b.sortName
        end
        return a.name < b.name
    end)
    return entries
end

local function SortKey()
    return Settings().sortKey or "current", Settings().sortAscending
end

-- A second click flips the order; a new column starts highest first (names A to Z).
function ns.SortBy(key)
    local settings = Settings()
    if SortKey() == key then
        settings.sortAscending = not settings.sortAscending
    else
        settings.sortKey, settings.sortAscending = key, key == "title"
    end
end

-- Panel ------------------------------------------------------------------

local panel

local function Warning()
    local warn = GetCVar and tonumber(GetCVar("addonPerformanceMsgWarning") or "")
    return warn and warn > 0 and warn < 1 and warn or nil
end

local function Row(i)
    if panel.rows[i] then return panel.rows[i] end
    local row = CreateFrame("Frame", nil, panel.content)
    row:SetHeight(ROW_H)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
    row:SetPoint("RIGHT")
    row.name = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    row.name:SetPoint("LEFT", 4, 0)
    row.name:SetPoint("RIGHT", row, "RIGHT", COLUMNS[1] - 66, 0)
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)
    row.cols = {}
    for c, right in ipairs(COLUMNS) do
        row.cols[c] = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.cols[c]:SetPoint("RIGHT", row, "RIGHT", right, 0)
    end
    panel.rows[i] = row
    return row
end

-- Right of the AddOn List, or left where the screen has no room.
local function Place()
    local right = (AddonList:GetRight() or 0) * AddonList:GetEffectiveScale()
    local side = right + WIDTH * panel:GetEffectiveScale() <= UIParent:GetRight() * UIParent:GetEffectiveScale()
        and "RIGHT" or "LEFT"
    if side == panel.side then return end
    panel.side = side
    panel:ClearAllPoints()
    local from, to = side == "RIGHT" and "LEFT" or "RIGHT", side
    panel:SetPoint("TOP" .. from, AddonList, "TOP" .. to)
    panel:SetPoint("BOTTOM" .. from, AddonList, "BOTTOM" .. to)
end

function ns.Refresh()
    Place()
    local on = C_AddOnProfiler.IsEnabled()
    panel.list:SetShown(on)
    if not on then
        panel.about:SetText("The game's add-on profiler is turned off on this client, so there are no CPU figures.")
        panel.idle:SetText("")
        return
    end
    panel.about:SetText("Each add-on's share of frame time, as in the AddOn List's tooltips. "
        .. "Current: the last 60 frames. Average: this session. Peak: its slowest frame.")
    local entries, idle = ns.Collect()
    if not entries then return end
    local key, ascending = SortKey()
    ns.Sort(entries, key, ascending)
    local warn = Warning()
    for i, entry in ipairs(entries) do
        local row = Row(i)
        row.name:SetText(entry.title)
        for c, k in ipairs({ "current", "average", "peak" }) do
            row.cols[c]:SetText(ns.Format(entry[k]))
            if warn and entry[k] > warn then row.cols[c]:SetTextColor(1, 0.13, 0.13)
            else row.cols[c]:SetTextColor(1, 1, 1) end
        end
        row:Show()
    end
    for i = #entries + 1, #panel.rows do panel.rows[i]:Hide() end
    panel.content:SetHeight(math.max(#entries * ROW_H, 1))
    panel.idle:SetText(idle > 0 and ("%d more %s using no CPU"):format(idle, idle == 1 and "add-on" or "add-ons") or "")
    for i, header in ipairs(panel.headers) do
        header.arrow:SetShown(ns.KEYS[i] == key)
        -- The texture points down: highest first.
        header.arrow:SetTexCoord(0, 0.5625, ascending and 1 or 0, ascending and 0 or 1)
    end
end

local function Build()
    panel = CreateFrame("Frame", "ScarletUIAddonCPU", UIParent, "ButtonFrameTemplate")
    panel:Hide()
    panel:SetWidth(WIDTH)
    panel:SetFrameStrata(AddonList:GetFrameStrata() or "HIGH")
    panel:EnableMouse(true)
    if ButtonFrameTemplate_HidePortrait then ButtonFrameTemplate_HidePortrait(panel) end
    if panel.SetTitle then panel:SetTitle("AddOn CPU") end
    -- It closes with the AddOn List; the template's X would call HideUIPanel.
    if panel.CloseButton then panel.CloseButton:Hide() end
    panel.rows = {}
    -- Room above the inset for the line saying what the numbers mean.
    if panel.Inset then
        panel.Inset:ClearAllPoints()
        panel.Inset:SetPoint("TOPLEFT", 4, -74)
        panel.Inset:SetPoint("BOTTOMRIGHT", -6, 26)
    end

    panel.about = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    panel.about:SetPoint("TOPLEFT", 14, -28)
    panel.about:SetPoint("TOPRIGHT", -14, -28)
    panel.about:SetJustifyH("LEFT")

    local list = CreateFrame("Frame", nil, panel)
    panel.list = list
    list:SetPoint("TOPLEFT", 8, -76)
    list:SetPoint("BOTTOMRIGHT", -8, 28)

    local scroll = CreateFrame("ScrollFrame", nil, list, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 0, -20)
    scroll:SetPoint("BOTTOMRIGHT", -24, 4)
    panel.content = CreateFrame("Frame", nil, scroll)
    panel.content:SetSize(WIDTH - 40, 1)
    scroll:SetScrollChild(panel.content)

    -- A button over each header sorts by it, the client's sort arrow beside it.
    panel.headers = {}
    for i, text in ipairs(HEADERS) do
        local header = list:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        header:SetText(text)
        header.arrow = list:CreateTexture(nil, "OVERLAY")
        header.arrow:SetTexture("Interface\\Buttons\\UI-SortArrow")
        header.arrow:SetSize(9, 8)
        if i == 1 then
            header:SetPoint("BOTTOMLEFT", scroll, "TOPLEFT", 4, 4)
            header.arrow:SetPoint("LEFT", header, "RIGHT", 3, 0)
        else
            header:SetPoint("BOTTOMRIGHT", scroll, "TOPRIGHT", COLUMNS[i - 1], 4)
            header.arrow:SetPoint("RIGHT", header, "LEFT", -3, 0)
        end
        local button = CreateFrame("Button", nil, list)
        button:SetPoint("TOPLEFT", header, "TOPLEFT", -2, 3)
        button:SetPoint("BOTTOMRIGHT", header, "BOTTOMRIGHT", 2, -3)
        button:SetScript("OnClick", function()
            ns.SortBy(ns.KEYS[i])
            ns.Refresh()
        end)
        panel.headers[i] = header
    end

    panel.idle = list:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    panel.idle:SetPoint("TOPLEFT", list, "BOTTOMLEFT", 6, -8)

    local wait = 0
    panel:SetScript("OnShow", function() wait = 0; ns.Refresh() end)
    panel:SetScript("OnUpdate", function(_, elapsed)
        wait = wait + elapsed
        if wait >= 1 then
            wait = 0
            ns.Refresh()
        end
    end)

    local driver = CreateFrame("Frame", nil, AddonList)
    driver:SetSize(1, 1)
    driver:SetScript("OnShow", function() ScarletUI:UpdateAddonCPU() end)
    driver:SetScript("OnHide", function() panel:Hide() end)
end

-- Applies the switch: shows the panel while the AddOn List is open.
function ScarletUI:UpdateAddonCPU()
    if not panel then return end
    panel:SetShown(Settings().enabled and AddonList:IsShown() or false)
end

function ScarletUI:SetupAddonCPU()
    if not (C_AddOnProfiler and C_AddOnProfiler.GetAddOnMetric and Enum and Enum.AddOnProfilerMetric and C_AddOns) then
        return
    end
    self.addonCPUSupported = true -- shows the setting
    -- ponytail: Blizzard_AddOnList loads before any add-on on every client's
    -- UI source; one loaded later would need an ADDON_LOADED wait.
    if panel or not AddonList then return end
    Build()
    self:UpdateAddonCPU()
end

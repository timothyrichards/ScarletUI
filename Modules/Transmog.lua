-- A Transmog side tab on the character panel (Retail and Forever): lists the
-- outfits saved at a Transmogrifier and switches between them from anywhere.
--
-- Taint: nothing here writes into a Blizzard frame or table. The tab is our own
-- LargeSideTabButtonTemplate (the template behind Forever's CharacterFrame mode
-- tabs) with our own click handler, kept out of CharacterFrame.ModeTabs.Tabs;
-- Blizzard's tab switching is only watched through hooksecurefunc. The pane is
-- our own frame laid over the right-hand area, so Blizzard's subframes and
-- activeSubframe are never touched.
--
-- Switching is protected (ClearOutfit is ADDON_ACTION_FORBIDDEN), so each row
-- is covered by a SecureActionButtonTemplate button running Blizzard's
-- "outfit" secure action (its default action toggles: clicking the worn outfit
-- shows the equipped gear). Those buttons attach only out of combat and come
-- off in PLAYER_REGEN_DISABLED, before the lockdown, so the character panel
-- never holds a protected frame in combat; the rows are disabled then.

local ICON = "Interface\\Icons\\UI_Transmog_ShowEquippedGear" -- Blizzard's Appearances side tab
local ROW_HEIGHT = 36

local api = C_TransmogOutfitInfo
local tab, pane, list, empty, hint
local rows = {}
-- Set in PLAYER_REGEN_DISABLED, where InCombatLockdown() is still false.
local inCombat = false

local function InCombat() return inCombat or InCombatLockdown() end

local function Atlas(texture, atlas)
    if C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(atlas) then
        texture:SetAtlas(atlas, true)
        return true
    end
end

local function Detach(overlay)
    overlay:Hide()
    overlay:ClearAllPoints()
    overlay:SetParent(nil)
end

local function ShowTooltip(row)
    local outfit = row.outfit
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:SetText(outfit.name, 1, 0.82, 0)
    local situations = table.concat(outfit.situationCategories or {}, ", ")
    if situations ~= "" then GameTooltip:AddLine("Situations: " .. situations .. ".", 1, 1, 1, true) end
    if InCombat() then
        GameTooltip:AddLine("Outfits can't be changed in combat.", 1, 0.2, 0.2, true)
    elseif row.worn then
        GameTooltip:AddLine("Click to take it off and show your equipped gear.", 0.6, 0.6, 0.6, true)
    else
        GameTooltip:AddLine("Click to wear it.", 0.6, 0.6, 0.6, true)
    end
    GameTooltip:Show()
end

local function SecureOverlay(row, index)
    if InCombatLockdown() then return end
    local overlay = row.overlay
    if not index then
        if overlay then Detach(overlay) end
        return
    end
    if not overlay then
        overlay = CreateFrame("Button", nil, nil, "SecureActionButtonTemplate")
        overlay:RegisterForClicks("AnyUp")
        -- Otherwise the ActionButtonUseKeyDown CVar (on by default) makes the
        -- template act only on the press, which "AnyUp" never delivers.
        overlay:SetAttribute("useOnKeyDown", false)
        overlay:SetAttribute("type", "outfit")
        overlay:SetScript("PostClick", function() PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON) end)
        overlay:SetScript("OnEnter", function() row:LockHighlight(); ShowTooltip(row) end)
        overlay:SetScript("OnLeave", function() row:UnlockHighlight(); GameTooltip:Hide() end)
        row.overlay = overlay
    end
    overlay:SetAttribute("outfit-index", index)
    overlay:SetParent(row)
    overlay:SetFrameLevel(row:GetFrameLevel() + 5)
    overlay:SetAllPoints()
    overlay:Show()
end

local function Row(i)
    if rows[i] then return rows[i] end
    local row = CreateFrame("Button", nil, list)
    row:SetHeight(ROW_HEIGHT)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * (ROW_HEIGHT + 2))
    row:SetPoint("RIGHT")
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    row.slot = row:CreateTexture(nil, "BACKGROUND")
    row.slot:SetPoint("LEFT", 2, 0)
    if not Atlas(row.slot, "UI-Character-Info-GearSlot") then row.slot:SetSize(34, 34) end
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(30, 30)
    row.icon:SetPoint("CENTER", row.slot)
    row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    row.check = row:CreateTexture(nil, "OVERLAY")
    row.check:SetSize(22, 22)
    row.check:SetPoint("RIGHT", -2, 0)
    row.check:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
    row.label = row:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    row.label:SetPoint("LEFT", row.slot, "RIGHT", 8, 0)
    row.label:SetPoint("RIGHT", row.check, "LEFT", -4, 0)
    row.label:SetJustifyH("LEFT")
    row:SetScript("OnEnter", ShowTooltip)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    rows[i] = row
    return row
end

local function Refresh()
    if not pane:IsShown() then return end
    local outfits = api.GetOutfitsInfo() or {}
    table.sort(outfits, function(a, b) return a.playerFacingOutfitIndex < b.playerFacingOutfitIndex end)
    local active, combat = api.GetActiveOutfitID(), InCombat()
    for i, outfit in ipairs(outfits) do
        local row = Row(i)
        local disabled = outfit.isDisabled or combat
        row.outfit, row.worn = outfit, outfit.outfitID == active
        row.icon:SetTexture(outfit.icon)
        row.icon:SetDesaturated(disabled)
        row.label:SetText(outfit.name)
        row.label:SetFontObject(disabled and "GameFontDisable" or row.worn and "GameFontHighlight" or "GameFontNormal")
        row.check:SetShown(row.worn)
        row:Show()
        SecureOverlay(row, not disabled and outfit.playerFacingOutfitIndex or nil)
    end
    for i = #outfits + 1, #rows do
        SecureOverlay(rows[i], nil)
        rows[i]:Hide()
    end
    list:SetHeight(math.max(1, #outfits * (ROW_HEIGHT + 2)))
    empty:SetShown(#outfits == 0)
    hint:SetText(combat and "|cffff3333Outfits can't be changed in combat.|r"
        or "Click an outfit to wear it. Click the worn one to show your equipped gear.")
end

-- Forever's mode tabs, or Retail's insets.
local function Area()
    local right = CharacterFrame.RightPaneHost or CharacterFrame.InsetRight
    if right and right:IsShown() then return right end
    return CharacterFrame.LeftPaneHost or CharacterFrame.Inset or CharacterFrame
end

local function Select(selected)
    tab.SelectedTexture:SetShown(selected)
    if not selected then
        pane:Hide()
        return
    end
    -- Only the selection art, not SetChecked: Blizzard's tab state stays its own.
    for _, other in ipairs(CharacterFrame.ModeTabs and CharacterFrame.ModeTabs.Tabs or {}) do
        other.SelectedTexture:SetShown(false)
    end
    pane:ClearAllPoints()
    pane:SetAllPoints(Area())
    pane:Show()
end

-- Directly under the last shown mode tab (Forever); on Retail, the frame's right edge.
local function Anchor()
    tab:ClearAllPoints()
    local last
    for _, other in ipairs(CharacterFrame.ModeTabs and CharacterFrame.ModeTabs.Tabs or {}) do
        if other:IsShown() then last = other end
    end
    if last then
        tab:SetPoint("TOPLEFT", last, "BOTTOMLEFT", 0, -2)
    else
        tab:SetPoint("TOPLEFT", CharacterFrame, "TOPRIGHT", 0, -30)
    end
end

function ScarletUI:SetupTransmogTab()
    if tab or not (self.retail and api and api.GetOutfitsInfo and CharacterFrame) then return end

    tab = CreateFrame("Frame", "ScarletUITransmogTab", CharacterFrame.ModeTabs or CharacterFrame, "LargeSideTabButtonTemplate")
    tab.tooltipText = "Transmog Outfits"
    tab.Icon:SetTexture(ICON)
    if tab.SetFillToInterior then
        tab:SetFillToInterior(true)
    else
        tab.Icon:SetSize(32, 32)
        tab.Icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    end
    tab.SelectedTexture:Hide()
    tab:SetCustomOnMouseUpHandler(function(_, button, upInside)
        if button == "LeftButton" and upInside then Select(true) end
    end)
    Anchor()
    if CharacterFrame.UpdateTabLayout then hooksecurefunc(CharacterFrame, "UpdateTabLayout", Anchor) end

    pane = CreateFrame("Frame", "ScarletUITransmogPane", CharacterFrame)
    -- Forever's own side panes are HIGH; this one covers them.
    pane:SetFrameStrata("HIGH")
    pane:SetFrameLevel(700)
    pane:EnableMouse(true)
    pane:Hide()
    local bg = pane:CreateTexture(nil, "BACKGROUND")
    if not Atlas(bg, "UI-Character-Info-Stat-BG") then bg:SetColorTexture(0.06, 0.06, 0.06, 1) end
    bg:SetAllPoints()

    local title = pane:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOP", 0, -14)
    title:SetText("Outfits")
    local divider = pane:CreateTexture(nil, "BORDER")
    divider:SetPoint("TOP", title, "BOTTOM", 0, -4)
    if not Atlas(divider, "UI-Character-Info-ScrollLine") then divider:SetSize(1, 1) end

    hint = pane:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    hint:SetPoint("BOTTOMLEFT", 14, 12)
    hint:SetPoint("BOTTOMRIGHT", -14, 12)

    -- ScrollFrameTemplate has the thin modern bar; fall back as the settings window does.
    local ok, scroll = pcall(CreateFrame, "ScrollFrame", nil, pane, "ScrollFrameTemplate")
    if not ok then scroll = CreateFrame("ScrollFrame", nil, pane, "UIPanelScrollFrameTemplate") end
    scroll:SetPoint("TOPLEFT", 12, -44)
    scroll:SetPoint("BOTTOMRIGHT", -26, 44)
    list = CreateFrame("Frame", nil, scroll)
    list:SetSize(180, 1)
    scroll:SetScrollChild(list)
    scroll:SetScript("OnSizeChanged", function(_, width) list:SetWidth(width) end)

    empty = pane:CreateFontString(nil, "ARTWORK", "GameFontDisable")
    empty:SetPoint("LEFT", 20, 30)
    empty:SetPoint("RIGHT", -20, 30)
    empty:SetText("No outfits yet. Save one at a Transmogrifier and it shows up here.")

    pane:SetScript("OnShow", Refresh)
    pane:RegisterEvent("PLAYER_REGEN_DISABLED")
    pane:RegisterEvent("PLAYER_REGEN_ENABLED")
    pane:RegisterEvent("TRANSMOG_DISPLAYED_OUTFIT_CHANGED")
    pane:RegisterEvent("TRANSMOG_OUTFITS_CHANGED")
    pane:SetScript("OnEvent", function(_, event)
        if event == "PLAYER_REGEN_DISABLED" then
            inCombat = true
            for _, row in ipairs(rows) do if row.overlay then Detach(row.overlay) end end
        elseif event == "PLAYER_REGEN_ENABLED" then
            inCombat = false
        end
        Refresh()
    end)

    -- Any Blizzard tab selection (and closing the panel) hands the area back.
    local function Deselect() Select(false) end
    hooksecurefunc("ToggleCharacter", Deselect)
    for _, method in ipairs({ "SetSelectedModeTabByFrame", "Collapse", "Expand" }) do
        if CharacterFrame[method] then hooksecurefunc(CharacterFrame, method, Deselect) end
    end
    CharacterFrame:HookScript("OnHide", Deselect)
end

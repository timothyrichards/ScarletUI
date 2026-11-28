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
-- GearSetButtonTemplate's size and its pane's list padding (top 3, spacing 2).
local ROW_HEIGHT, ROW_GAP, LIST_TOP, ICON_SIZE = 44, 2, 3, 36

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
        GameTooltip:AddLine("Worn. Click to take it off and show your equipped gear.", 0.6, 0.6, 0.6, true)
    else
        GameTooltip:AddLine("Click to wear it.", 0.6, 0.6, 0.6, true)
    end
    GameTooltip:Show()
end

local function Enter(row) row.hover:Show(); ShowTooltip(row) end
local function Leave(row) row.hover:Hide(); GameTooltip:Hide() end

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
        overlay:SetScript("OnEnter", function() Enter(row) end)
        overlay:SetScript("OnLeave", function() Leave(row) end)
        row.overlay = overlay
    end
    overlay:SetAttribute("outfit-index", index)
    overlay:SetParent(row)
    overlay:SetFrameLevel(row:GetFrameLevel() + 5)
    overlay:SetAllPoints()
    overlay:Show()
end

-- Forever's outfit card behind the name (GearSetButtonTemplate); elsewhere the
-- Titles pane's highlight bar over the whole row, or nothing.
local function Card(row, sublevel, atlas, file, alpha)
    local card = row:CreateTexture(nil, "BACKGROUND", nil, sublevel)
    if Atlas(card, atlas) then
        card:SetSize(152, 49)
        card:SetPoint("TOPLEFT", 42, 0)
    elseif file then
        card:SetAllPoints()
        card:SetTexture(file)
        card:SetBlendMode("ADD")
        card:SetAlpha(alpha)
    end
    return card
end

-- Laid out as Forever's GearSetButtonTemplate (the Equipment Manager pane).
local function Row(i)
    if rows[i] then return rows[i] end
    local row = CreateFrame("Button", nil, list)
    row:SetHeight(ROW_HEIGHT)
    row:SetPoint("TOPLEFT", 0, -LIST_TOP - (i - 1) * (ROW_HEIGHT + ROW_GAP))
    row:SetPoint("RIGHT")
    Card(row, 0, "UI-Character-Info-OutfitCard")
    row.hover = Card(row, 1, "UI-Character-Info-OutfitCard-Hover", "Interface\\FriendsFrame\\UI-FriendsFrame-HighlightBar-Blue", 1)
    row.hover:Hide()
    row.selected = Card(row, 2, "UI-Character-Info-OutfitCard-Selected", "Interface\\FriendsFrame\\UI-FriendsFrame-HighlightBar", 0.4)
    row.icon = row:CreateTexture(nil, "ARTWORK", nil, -1)
    row.icon:SetSize(ICON_SIZE, ICON_SIZE)
    row.icon:SetPoint("LEFT", 4, 0)
    row.icon:SetTexCoord(0.03125, 0.96875, 0.03125, 0.96875)
    local border = row:CreateTexture(nil, "ARTWORK")
    if Atlas(border, "UI-Character-Info-OutfitIcon-Frame") then border:SetPoint("CENTER", row.icon) end
    row.label = row:CreateFontString(nil, "ARTWORK", "GameFontNormalLeft")
    row.label:SetSize(129, 38)
    row.label:SetPoint("LEFT", 55, 0)
    row:SetScript("OnEnter", Enter)
    row:SetScript("OnLeave", Leave)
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
        row.label:SetFontObject(disabled and "GameFontDisableLeft" or "GameFontNormalLeft")
        row.selected:SetShown(row.worn)
        row:Show()
        SecureOverlay(row, not disabled and outfit.playerFacingOutfitIndex or nil)
    end
    for i = #outfits + 1, #rows do
        SecureOverlay(rows[i], nil)
        rows[i]:Hide()
    end
    list:SetHeight(LIST_TOP + #outfits * (ROW_HEIGHT + ROW_GAP))
    empty:SetShown(#outfits == 0)
    hint:SetShown(combat)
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
    -- The inner frame Forever's Titles and Equipment Manager panes draw.
    local border = pane:CreateTexture(nil, "BORDER")
    if Atlas(border, "common-insideframe") then
        border:SetPoint("TOPLEFT", 1, 1)
        border:SetPoint("BOTTOMRIGHT", -4, 2)
    end

    local title = pane:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOP", 0, -14)
    title:SetText("Outfits")
    local divider = pane:CreateTexture(nil, "BORDER")
    divider:SetPoint("TOP", title, "BOTTOM", 0, -4)
    if not Atlas(divider, "UI-Character-Info-ScrollLine") then divider:SetSize(1, 1) end

    -- How to use a row is in its tooltip; the pane only says why rows are greyed.
    hint = pane:CreateFontString(nil, "ARTWORK", "GameFontRedSmall")
    hint:SetPoint("BOTTOM", 0, 12)
    hint:SetText("Outfits can't be changed in combat.")
    hint:Hide()

    -- The Equipment Manager pane's list area; the thin bar shows only when the list overflows.
    local scroll = CreateFrame("ScrollFrame", nil, pane, "ScrollFrameTemplate")
    scroll.ScrollBar:SetHideIfUnscrollable(true)
    scroll:SetPoint("TOPLEFT", 5, -44)
    scroll:SetPoint("BOTTOMRIGHT", -20, 30)
    list = CreateFrame("Frame", nil, scroll)
    list:SetSize(208, 1)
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

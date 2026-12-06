-- A Transmog side tab on the character panel (Retail and Forever): lists the
-- outfits saved at a Transmogrifier and switches between them from anywhere.
--
-- Taint: nothing here writes into a Blizzard frame or table, beyond the
-- ToggleCharacter("PaperDollFrame", true) call Blizzard's Character tab makes
-- (it sets CharacterFrame.activeSubframe, which only the portrait, title and
-- size read; nothing in the character panel is protected). The tab is our own
-- LargeSideTabButtonTemplate (the template behind Forever's CharacterFrame mode
-- tabs) with our own click handler, a child of CharacterFrame placed by hand
-- under the mode tabs, kept out of CharacterFrame.ModeTabs and its Tabs list;
-- Blizzard's tab switching is only watched through hooksecurefunc. The pane is
-- our own frame laid over the right-hand area, so Blizzard's subframes and
-- activeSubframe are never touched. It is HIGH (to cover Forever's HIGH side
-- panes), which puts it over the frame trim and pane divider that Blizzard's
-- own panes sit under, so it redraws copies of those over itself.
--
-- Switching is protected (ClearOutfit is ADDON_ACTION_FORBIDDEN), so each row
-- is covered by a SecureActionButtonTemplate button running Blizzard's
-- "outfit" secure action (its default action toggles: clicking the worn outfit
-- shows the equipped gear). Those buttons attach only out of combat and come
-- off in PLAYER_REGEN_DISABLED, before the lockdown, so the character panel
-- never holds a protected frame in combat; the rows are disabled then.
-- Protection spreads to everything an overlay's position hangs on (its row,
-- the list, the list's ScrollFrame, and their anchors), and the client refuses
-- the overlay if that chain reaches a texture or font string ("Cannot anchor
-- protected frames to regions"). So from the rows up to the character frame
-- every anchor is frame to frame: the inner frame and the list take the
-- header's and the border's offsets instead of anchoring to those textures.

local ICON = "Interface\\Icons\\UI_Transmog_ShowEquippedGear" -- Blizzard's Appearances side tab
-- Forever's Equipment Manager pane (PaperDollFrame.xml): GearSetButtonTemplate
-- rows are 44 high, the icon card 152x49 from x 42; the list starts 8 below
-- the inner frame's top, with 3 padding and 2 spacing; the MinimalScrollBar
-- (8 wide, 17-wide arrows) starts 9 right of the rows and 12 below their top.
local ROW_HEIGHT, ROW_GAP, ICON_SIZE, CARD_X = 44, 2, 36, 42
local LIST_Y, LIST_TOP, BAR_GAP, BAR_TOP, BAR_WIDTH, ARROW_WIDTH = 8, 3, 9, 12, 8, 17
-- The scroll bar's reach past the rows' right edge, to its arrows' right edge.
local BAR_REACH = BAR_GAP + BAR_WIDTH / 2 + ARROW_WIDTH / 2
-- Equal margins from the inner frame's sides to the rows and to the arrows.
-- Forever's inner frame is 228 wide (233 - 1 - 4), which leaves the rows the
-- card's full 194 (42 + 152); narrower panes (Retail's inset) narrow the rows.
local MARGIN = (228 - BAR_REACH - (CARD_X + 152)) / 2
-- The strip under the list (the Titles pane leaves 30) holds the combat hint.
local FOOTER = 30
-- The character frame's trim the pane can reach (its NineSlice pieces).
local TRIM = { "TopEdge", "TopRightCorner", "RightEdge", "BottomRightCorner", "BottomEdge", "BottomLeftCorner" }

local api = C_TransmogOutfitInfo
local tab, pane, list, empty, hint, trim
local rows, mirrors = {}, {}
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
local function Card(row, sublevel, atlas, file)
    local card = row:CreateTexture(nil, "BACKGROUND", nil, sublevel)
    if Atlas(card, atlas) then
        -- To the row's right end, as Blizzard's stretched rows are 152 past x 42.
        card:SetHeight(49)
        card:SetPoint("TOPLEFT", CARD_X, 0)
        card:SetPoint("TOPRIGHT")
    elseif file then
        card:SetAllPoints()
        card:SetTexture(file)
        card:SetBlendMode("ADD")
    end
    return card
end

-- Laid out as Forever's GearSetButtonTemplate (the Equipment Manager pane).
local function Row(i)
    if rows[i] then return rows[i] end
    local row = CreateFrame("Button", nil, list)
    -- The list's full width, as Blizzard's ScrollBox stretches its rows, so the
    -- row (and its secure overlay) covers the whole card.
    row:SetHeight(ROW_HEIGHT)
    row:SetPoint("TOPLEFT", 0, -LIST_TOP - (i - 1) * (ROW_HEIGHT + ROW_GAP))
    row:SetPoint("RIGHT")
    Card(row, 0, "UI-Character-Info-OutfitCard")
    row.hover = Card(row, 1, "UI-Character-Info-OutfitCard-Hover", "Interface\\FriendsFrame\\UI-FriendsFrame-HighlightBar-Blue")
    row.hover:Hide()
    -- The worn outfit gets the green tick the equipped set gets, at the right
    -- of the card: template RIGHT -23 on Blizzard's 208-wide rows is x 185,
    -- 9 short of the card's end.
    row.check = row:CreateTexture(nil, "BORDER")
    if not Atlas(row.check, "UI-Character-Info-Icon-Tick") then
        row.check:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
        row.check:SetSize(20, 20)
    end
    row.check:SetPoint("RIGHT", -9, 0)
    row.icon = row:CreateTexture(nil, "ARTWORK", nil, -1)
    row.icon:SetSize(ICON_SIZE, ICON_SIZE)
    row.icon:SetPoint("LEFT", 4, 0)
    row.icon:SetTexCoord(0.03125, 0.96875, 0.03125, 0.96875)
    local border = row:CreateTexture(nil, "ARTWORK")
    if Atlas(border, "UI-Character-Info-OutfitIcon-Frame") then border:SetPoint("CENTER", row.icon) end
    row.label = row:CreateFontString(nil, "ARTWORK", "GameFontNormalLeft")
    -- Up to the tick, so names never run under it.
    row.label:SetHeight(38)
    row.label:SetPoint("LEFT", 55, 0)
    row.label:SetPoint("RIGHT", row.check, "LEFT", -4, 0)
    row:SetScript("OnEnter", Enter)
    row:SetScript("OnLeave", Leave)
    rows[i] = row
    return row
end

local function Refresh()
    if not pane:IsShown() then return end
    -- In the API's order, as Blizzard's own outfit list shows them.
    local outfits = api.GetOutfitsInfo() or {}
    local active, combat = api.GetActiveOutfitID(), InCombat()
    local count = 0
    for i, outfit in ipairs(outfits) do
        count = i
        local row = Row(i)
        local disabled = outfit.isDisabled or combat
        row.outfit, row.worn, row.disabled = outfit, outfit.outfitID == active, disabled
        -- A red question mark is the outfit's real icon (134400,
        -- INV_Misc_QuestionMark): Blizzard's new-outfit popup preselects it.
        row.icon:SetTexture(outfit.icon)
        row.icon:SetDesaturated(disabled)
        row.label:SetText(outfit.name)
        row.label:SetFontObject(disabled and "GameFontDisableLeft" or "GameFontNormalLeft")
        row.check:SetShown(row.worn)
        row:Show()
    end
    for i = count + 1, #rows do
        rows[i].outfit = nil
        rows[i]:Hide()
    end
    list:SetHeight(LIST_TOP + count * (ROW_HEIGHT + ROW_GAP))
    empty:SetShown(count == 0)
    hint:SetShown(combat)
    -- The secure overlays last, once every outfit is listed: a failure in one
    -- (a 1.12.2 pane showed Outfit 1 under the empty text) can't cost a row.
    for _, row in ipairs(rows) do
        local outfit = row.outfit
        SecureOverlay(row, outfit and not row.disabled and outfit.playerFacingOutfitIndex or nil)
    end
end

-- A copy of a piece of Blizzard's frame art, drawn over the pane where it
-- overlaps (the pane clips it).
local function Mirror(source)
    if type(source) ~= "table" or not source.GetAtlas then return end
    local copy = trim:CreateTexture(nil, "OVERLAY", nil, select(2, source:GetDrawLayer()))
    local atlas = source:GetAtlas()
    if atlas then
        copy:SetAtlas(atlas)
    else
        copy:SetTexture(source:GetTexture())
        copy:SetTexCoord(source:GetTexCoord())
    end
    copy:SetHorizTile(source:GetHorizTile())
    copy:SetVertTile(source:GetVertTile())
    if source.IsSnappingToPixelGrid then
        copy:SetSnapToPixelGrid(source:IsSnappingToPixelGrid())
        copy:SetTexelSnappingBias(source:GetTexelSnappingBias())
    end
    copy:SetAllPoints(source)
    mirrors[copy] = source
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
    for copy, source in pairs(mirrors) do copy:SetShown(source:IsVisible()) end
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

    -- A child of CharacterFrame, not of Forever's ModeTabs container: Blizzard
    -- only walks ModeTabs.Tabs today, but nothing of ours belongs in its tab
    -- container. ModeTabs is never hidden on its own, so CharacterFrame's
    -- visibility is the same; the level is the one a ModeTabs child gets.
    tab = CreateFrame("Frame", "ScarletUITransmogTab", CharacterFrame, "LargeSideTabButtonTemplate")
    if CharacterFrame.ModeTabs then tab:SetFrameLevel(CharacterFrame.ModeTabs:GetFrameLevel() + 1) end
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
        if button ~= "LeftButton" or not upInside then return end
        -- The character page comes up with the pane, through the call
        -- Blizzard's Character tab makes (CharacterFrame:OnModeTabClicked).
        -- Its hooks deselect this tab, so it's selected after.
        if PaperDollFrame and not PaperDollFrame:IsShown() then ToggleCharacter("PaperDollFrame", true) end
        Select(true)
    end)
    Anchor()
    if CharacterFrame.UpdateTabLayout then hooksecurefunc(CharacterFrame, "UpdateTabLayout", Anchor) end

    pane = CreateFrame("Frame", "ScarletUITransmogPane", CharacterFrame)
    -- Forever's own side panes are HIGH; this one covers them.
    pane:SetFrameStrata("HIGH")
    pane:SetFrameLevel(700)
    pane:EnableMouse(true)
    -- Keeps the redrawn frame art to the pane.
    if pane.SetClipsChildren then pane:SetClipsChildren(true) end
    pane:Hide()
    local bg = pane:CreateTexture(nil, "BACKGROUND")
    if not Atlas(bg, "UI-Character-Info-Stat-BG") then bg:SetColorTexture(0.06, 0.06, 0.06, 1) end
    bg:SetAllPoints()

    -- The stone header Forever's right pane shows behind the Stats, Equipment
    -- Manager and Titles tabs, with the pane's title where those tabs sit.
    local header = pane:CreateTexture(nil, "BORDER")
    if not Atlas(header, "UI-Character-Info-Stat-StoneBG3") then header:SetSize(1, 40) end
    header:SetPoint("TOPLEFT")
    header:SetPoint("TOPRIGHT")
    local title = pane:CreateFontString(nil, "ARTWORK", GameFontNormalMed3 and "GameFontNormalMed3" or "GameFontNormalLarge")
    title:SetPoint("CENTER", header)
    title:SetText("Outfits")

    -- The Equipment Manager pane under the header: its inner frame, the list,
    -- a line, and a footer strip (theirs holds buttons, ours the combat hint).
    -- Placed by offsets, not on the header and border textures: the secure
    -- overlays hang on the inner frame and the list (see the top of the file).
    local inset = CreateFrame("Frame", nil, pane)
    inset:SetPoint("TOPLEFT", pane, "TOPLEFT", 0, -header:GetHeight(true))
    inset:SetPoint("BOTTOMRIGHT")
    -- common-insideframe's edges, from its area's corners.
    local left, top, right, bottom = 1, 1, -4, 2
    local border = inset:CreateTexture(nil, "BORDER")
    if not Atlas(border, "common-insideframe") then left, top, right, bottom = 0, 0, 0, 0 end
    border:SetPoint("TOPLEFT", left, top)
    border:SetPoint("BOTTOMRIGHT", right, bottom)

    local scroll = CreateFrame("ScrollFrame", nil, inset, "ScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", inset, "TOPLEFT", left + MARGIN, top - LIST_Y)
    scroll:SetPoint("BOTTOMRIGHT", inset, "BOTTOMRIGHT", right - (MARGIN + BAR_REACH), bottom + FOOTER)
    -- Always shown, as the Equipment Manager's is.
    local bar = scroll.ScrollBar
    bar:SetHideIfUnscrollable(false)
    bar:ClearAllPoints()
    bar:SetPoint("TOPLEFT", scroll, "TOPRIGHT", BAR_GAP, -BAR_TOP)
    bar:SetPoint("BOTTOMLEFT", scroll, "BOTTOMRIGHT", BAR_GAP, 0)
    list = CreateFrame("Frame", nil, scroll)
    list:SetSize(CARD_X + 152, 1)
    scroll:SetScrollChild(list)
    scroll:SetScript("OnSizeChanged", function(_, width) list:SetWidth(width) end)

    local line = inset:CreateTexture(nil, "BORDER")
    line:SetPoint("TOP", border, "BOTTOM", 0, FOOTER)
    if not Atlas(line, "UI-Character-Info-ScrollLine") then line:SetSize(1, 1) end

    -- How to use a row is in its tooltip; the pane only says why rows are greyed.
    hint = inset:CreateFontString(nil, "ARTWORK", "GameFontRedSmall")
    hint:SetPoint("TOP", line, "BOTTOM", 0, -6)
    hint:SetText("Outfits can't be changed in combat.")
    hint:Hide()

    empty = inset:CreateFontString(nil, "ARTWORK", "GameFontDisable")
    empty:SetPoint("LEFT", border, 20, 0)
    empty:SetPoint("RIGHT", border, -20, 0)
    empty:SetText("No outfits yet. Save one at a Transmogrifier and it shows up here.")
    empty:Hide() -- Refresh shows it, only with no outfits

    -- The frame's trim and Forever's divider between the panes, back on top.
    trim = CreateFrame("Frame", nil, pane)
    trim:SetAllPoints()
    trim:SetFrameLevel(pane:GetFrameLevel() + 50)
    local nineSlice = CharacterFrame.NineSlice
    if type(nineSlice) == "table" then
        for _, key in ipairs(TRIM) do Mirror(nineSlice[key]) end
    end
    local host = CharacterFrame.RightPaneHost
    if type(host) == "table" then
        for _, child in ipairs({ host:GetChildren() }) do
            for _, region in ipairs({ child:GetRegions() }) do
                if region.GetAtlas and region:GetAtlas() == "common-framedivider" then Mirror(region) end
            end
        end
    end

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

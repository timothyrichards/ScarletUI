-- Fishing mode: while a fishing pole is in the main hand, one key (Space by
-- default) casts Fishing, and for the length of the cast the same key is
-- Interact With Target, which hooks the bobber. With no lure on the pole, the
-- key first applies the best lure in the bags that the character can use. The key
-- keeps its normal action in combat and while moving, since neither allows fishing.
-- A small panel marks the mode while the pole is equipped: the addon's name over
-- the Fishing icon, the lure the key applies, which opens a list of the usable
-- lures in the bags, and the Fishing skill with its cap.
-- Everything protected goes through a secure button and override bindings,
-- which can only change out of combat; the bar itself only stores a choice.
local BUTTON = "ScarletUIFishingButton"
local WEAPON, FISHING_POLE, MAIN_HAND = 2, 20, 16
local FISHING = 7620 -- every rank shares this spell's name
local FISHING_SKILL = 356 -- skill line ID
local FISHING_ICON = "Interface\\Icons\\Trade_Fishing"
local ICON_SIZE, ICON_GAP = 32, 4
local PADDING, TITLE_HEIGHT, TEXT_GAP = 16, 22, 8 -- panel edge, title row, icons to skill text
local LIST_CLOSE_DELAY = 1 -- seconds the mouse may be off the open lure list
local SAMPLE_LURE = 6530 -- Nightcrawlers, on the Edit Mode sample while the bags hold no lure
local NONE = 0 -- picked in place of an item ID: apply no lure
local IsSecret = issecretvalue or function() return false end
local GetItemInfoInstant = C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant
local GetItemCount = C_Item and C_Item.GetItemCount or GetItemCount
local GetItemInfo = C_Item and C_Item.GetItemInfo or GetItemInfo

-- Item ID = fishing skill bonus.
-- ponytail: hand-kept list; a lure missing here is never applied. Read the
-- bonus from the item tooltip if new lures keep appearing.
local LURES = {
    [6529] = 25,   -- Shiny Bauble
    [6530] = 50,   -- Nightcrawlers
    [6811] = 50,   -- Aquadynamic Fish Lens
    [6532] = 75,   -- Bright Baubles
    [7307] = 75,   -- Flesh Eating Worm
    [6533] = 100,  -- Aquadynamic Fish Attractor
    [34861] = 100, -- Sharpened Fish Hook
    [46006] = 100, -- Glow Worm
    [62673] = 100, -- Feathered Lure
    [67404] = 15,  -- Glass Fishing Bobber
    [68049] = 150, -- Heat-Treated Spinning Lure
}

-- The bobber is only interactable through soft targeting, widened for the cast.
local INTERACT_CVARS = { SoftTargetInteract = "3", SoftTargetInteractArc = "2", SoftTargetInteractRange = "30" }

local function SpellName(spellID)
    if C_Spell and C_Spell.GetSpellName then return C_Spell.GetSpellName(spellID) end
    return GetSpellInfo and (GetSpellInfo(spellID))
end

local function PoleEquipped()
    local itemID = GetInventoryItemID("player", MAIN_HAND)
    if not itemID then return false end
    local _, _, _, _, _, classID, subclassID = GetItemInfoInstant(itemID)
    return classID == WEAPON and subclassID == FISHING_POLE
end

-- The Fishing skill's rank and cap, or nil while it is unknown.
local function FishingSkill()
    local info = C_SkillInfo and C_SkillInfo.GetSkillLineInfoByID and C_SkillInfo.GetSkillLineInfoByID(FISHING_SKILL)
    if info then return info.rank, info.maxRank end
    if GetProfessions then -- Mists has no skill list
        local _, _, _, fishing = GetProfessions()
        if not fishing then return end
        local _, _, rank, maxRank = GetProfessionInfo(fishing)
        return rank, maxRank
    end
    -- ponytail: Era and TBC only list skills by row, and a collapsed header
    -- hides its rows, so the skill reads as unknown while Secondary Skills is
    -- collapsed. Expand and re-collapse headers here if that comes up.
    for index = 1, GetNumSkillLines and GetNumSkillLines() or 0 do
        local name, _, _, rank, _, _, maxRank = GetSkillLineInfo(index)
        if name == SpellName(FISHING) then return rank, maxRank end
    end
end

-- Whether the character can use a lure now: its tooltip has no red line, the way
-- every client shows a requirement that isn't met ("Requires Fishing (100)"). That
-- needs no skill rank, which Era and TBC hide under a collapsed header. A lure that
-- was never readable counts as unusable: a wrong yes is an error on every press.
local usable = {} -- itemID = the last answer, kept while the tooltip can't be read
local function CanUse(itemID)
    -- Asks for an item that isn't loaded; GET_ITEM_INFO_RECEIVED follows.
    local lines = GetItemInfo(itemID) and (C_TooltipInfo.GetHyperlink("item:" .. itemID) or {}).lines
    if not lines or IsSecret(lines) or not lines[1] then return usable[itemID] end
    local met = true
    for _, line in ipairs(lines) do
        local color = line.leftColor
        if IsSecret(color) or color and IsSecret(color.r) then return usable[itemID] end
        if color and color.r > 0.9 and color.g < 0.2 then met = false end
    end
    usable[itemID] = met
    return met
end

-- Usable lures in the bags as itemID = { bag, slot } of one stack, and the one the
-- key applies: NONE if that was picked, the picked lure while it is among them,
-- otherwise the biggest bonus.
local function FindLures(picked)
    local found, best = {}, nil
    for bag = BACKPACK_CONTAINER, NUM_BAG_SLOTS do
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
            local itemID = C_Container.GetContainerItemID(bag, slot)
            if LURES[itemID] and not found[itemID] and CanUse(itemID) then
                found[itemID] = { bag, slot }
                if not best or LURES[itemID] > LURES[best] then best = itemID end
            end
        end
    end
    return found, (picked == NONE or found[picked]) and picked or best
end

function ScarletUI:SetupFishing()
    if self.fishingFrame then
        -- Setup reruns after a settings reset.
        self:PlaceFishingBar()
        self:UpdateFishing()
        return
    end
    -- Retail fishing needs no pole in the main hand.
    if self:GetWoWVersion() == "RETAIL" then return end

    local frame = CreateFrame("Frame")
    self.fishingFrame = frame
    local combat, moving, fishing = InCombatLockdown(), IsPlayerMoving(), false
    local lastCast, lureTried = 0, false
    local savedCVars = {}

    local button = CreateFrame("Button", BUTTON, nil, "SecureActionButtonTemplate")
    button:RegisterForClicks("AnyUp")
    button:SetAttribute("useOnKeyDown", false)
    button:SetAttribute("type", "macro")
    -- Runs before the secure click; attributes can change here out of combat.
    button:SetScript("PreClick", function()
        if combat then return end
        local macro
        if UnitCastingInfo("player") then
            lureTried = false -- a lure is being applied; this press does nothing
        else
            macro = "/cast " .. SpellName(FISHING)
            local module = self.db.global.fishingModule
            -- The enchant shows up a moment after the lure cast succeeds. A press after
            -- a lure that didn't start its cast fishes, so no failure blocks fishing.
            local wanted = module.autoLure and not lureTried and not GetWeaponEnchantInfo() and GetTime() - lastCast > 1
            lureTried = false
            if wanted then
                local found, itemID = FindLures(module.lure)
                local lure = found[itemID]
                if lure then
                    lureTried = true
                    macro = "/use " .. lure[1] .. " " .. lure[2] .. "\n/use " .. MAIN_HAND
                end
            end
        end
        button:SetAttribute("macrotext", macro)
    end)

    -- Blizzard's own art throughout, so the panel matches each client's dialogs
    -- and item slots: the border template fills its parent and draws below it.
    local bar = CreateFrame("Frame", "ScarletUIFishingBar", UIParent)
    bar:SetMovable(true)
    bar:SetClampedToScreen(true)
    local function Spot()
        local position = self.db.global.fishingModule.position
        if position then return unpack(position, 1, 4) end
        return "CENTER", "CENTER", 0, -180
    end
    function self:PlaceFishingBar()
        local point, relativePoint, x, y = Spot()
        bar:ClearAllPoints()
        bar:SetPoint(point, UIParent, relativePoint, x, y)
    end
    self:PlaceFishingBar()
    -- `from` is what was dragged: the bar, or its Edit Mode box.
    local function SavePosition(from)
        local point, _, relativePoint, x, y = from:GetPoint()
        self.db.global.fishingModule.position = { point, relativePoint, x, y }
        self:PlaceFishingBar()
    end
    local function ResetPosition()
        self.db.global.fishingModule.position = nil
        self:PlaceFishingBar()
    end

    local function IconButton(parent)
        return self:CreateIconButton(parent, ICON_SIZE)
    end

    -- A lure's icon and stack count, with its item tooltip and a hint below it.
    local function LureButton(parent, hint)
        local lure = IconButton(parent)
        lure.count = lure:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
        lure.count:SetPoint("BOTTOMRIGHT", -2, 2)
        lure:SetScript("OnEnter", function()
            GameTooltip:SetOwner(lure, "ANCHOR_RIGHT")
            if lure.itemID == NONE then
                GameTooltip:AddLine("No lure")
            else
                GameTooltip:SetHyperlink("item:" .. lure.itemID)
            end
            GameTooltip:AddLine(hint, 0, 1, 0, true)
            GameTooltip:Show()
        end)
        return lure
    end

    -- NONE shows as an empty bag slot.
    local function ShowLure(lure, itemID)
        lure.itemID = itemID
        if itemID == NONE then
            lure.texture:SetTexture("Interface\\PaperDoll\\UI-Backpack-EmptySlot")
            lure.count:SetText("")
        else
            lure.texture:SetTexture((select(5, GetItemInfoInstant(itemID))))
            lure.count:SetText(GetItemCount(itemID))
        end
        lure:Show()
    end

    -- What the panel shows, on the bar and on its Edit Mode sample: whose panel it is,
    -- above the icons; the Fishing icon and the lure; the skill and its cap beside them.
    local function BuildPanel(panel)
        CreateFrame("Frame", nil, panel, "DialogBorderDarkTemplate")
        panel.handle = IconButton(panel)
        panel.handle:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", PADDING, PADDING)
        panel.handle.texture:SetTexture(FISHING_ICON)
        panel.lure = LureButton(panel, "Click to choose a lure.")
        panel.lure:SetPoint("LEFT", panel.handle, "RIGHT", ICON_GAP, 0)
        panel.title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
        panel.title:SetPoint("TOPLEFT", panel, "TOPLEFT", PADDING, -PADDING)
        panel.title:SetText("Scarlet UI") -- the font's gold, as on Blizzard's own titles
        -- The cap is its own string so the rank's right edge can anchor the drop.
        panel.skill = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
        panel.cap = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
        panel.cap:SetPoint("LEFT", panel.skill, "RIGHT")
    end
    -- Writes the skill and wraps the panel around the title, the icons and the skill text.
    local function FitPanel(panel, rank, maxRank, hasLure)
        local known = rank and maxRank and maxRank > 0
        panel.skill:SetText(known and (SpellName(FISHING) or "Fishing") .. " " .. rank or "")
        panel.cap:SetText(known and "/" .. maxRank or "")
        panel.lure:SetShown(hasLure)
        local icons = hasLure and ICON_SIZE * 2 + ICON_GAP or ICON_SIZE
        local text = panel.skill:GetStringWidth() + panel.cap:GetStringWidth()
        panel.skill:SetPoint("LEFT", panel.handle, "LEFT", icons + TEXT_GAP, 0)
        panel:SetSize(PADDING * 2 + math.max(panel.title:GetStringWidth(), icons + (text > 0 and TEXT_GAP + text or 0)),
            PADDING * 2 + TITLE_HEIGHT + ICON_SIZE)
    end

    self.fishingBoxes = { { label = "Fishing panel", Spot = Spot, Size = function() return bar:GetSize() end,
        Save = SavePosition, Reset = ResetPosition, Showing = function() return bar:IsShown() end,
        -- The player's own skill and lure; made-up ones while there are none to read.
        Draw = function(sample)
            if not sample.handle then
                BuildPanel(sample)
                sample.handle:EnableMouse(false)
                sample.lure:EnableMouse(false)
            end
            local module = self.db.global.fishingModule
            local rank, maxRank = FishingSkill()
            if not (rank and maxRank and maxRank > 0) then rank, maxRank = 150, 225 end
            if module.autoLure then
                local _, applied = FindLures(module.lure)
                ShowLure(sample.lure, applied or SAMPLE_LURE)
                if not applied then sample.lure.count:SetText(5) end
            end
            FitPanel(sample, rank, maxRank, module.autoLure)
            return sample:GetSize()
        end } }

    -- The Fishing icon marks the mode and is the handle for dragging the bar.
    BuildPanel(bar)
    local handle, current, skill = bar.handle, bar.lure, bar.skill
    handle:RegisterForDrag("LeftButton")
    handle:SetScript("OnDragStart", function() bar:StartMoving() end)
    handle:SetScript("OnDragStop", function()
        bar:StopMovingOrSizing()
        SavePosition(bar)
    end)
    handle:SetScript("OnClick", function()
        if IsControlKeyDown() then ResetPosition() end
    end)
    handle:SetScript("OnEnter", function()
        local key = self.db.global.fishingModule.key
        GameTooltip:SetOwner(handle, "ANCHOR_TOP")
        GameTooltip:AddLine("Fishing Mode")
        GameTooltip:AddLine((GetBindingText and GetBindingText(key) or key)
            .. " fishes. Drag to move; Ctrl-click to reset.", 1, 1, 1, true)
        GameTooltip:Show()
    end)

    -- Next to it, the lure the key applies. Clicking it opens a list of the
    -- usable lures in the bags and a no-lure entry, stacked upward from the panel's top.
    local list = CreateFrame("Frame", nil, bar)
    list:SetAllPoints(current)
    list:Hide()
    local listButtons, away = {}, 0
    current:SetScript("OnClick", function()
        away = 0
        list:SetShown(not list:IsShown())
    end)
    -- The open list closes once the mouse has been off the lures for a moment.
    list:SetScript("OnUpdate", function(_, elapsed)
        local over = current:IsMouseOver()
        for _, lure in ipairs(listButtons) do
            over = over or lure:IsShown() and lure:IsMouseOver()
        end
        away = over and 0 or away + elapsed
        if away >= LIST_CLOSE_DELAY then list:Hide() end
    end)

    -- A skill-up drifts up from the rank and fades, like a RuneScape XP drop.
    -- ponytail: one drop, restarted by the next skill-up; pool them if several
    -- ever need to be on screen at once.
    local drop = bar:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
    drop:SetTextColor(1, 1, 1)
    drop:SetPoint("BOTTOMRIGHT", skill, "TOPRIGHT", 0, 2)
    drop:Hide()
    local rise = drop:CreateAnimationGroup()
    local move = rise:CreateAnimation("Translation")
    move:SetOffset(0, 60)
    move:SetDuration(1.8)
    local fade = rise:CreateAnimation("Alpha")
    fade:SetFromAlpha(1)
    fade:SetToAlpha(0)
    fade:SetStartDelay(1.2)
    fade:SetDuration(0.6)
    rise:SetScript("OnFinished", function() drop:Hide() end)
    local lastRank

    local function RefreshBar()
        local module = self.db.global.fishingModule
        local shown = module.enabled and PoleEquipped()
        local found, applied
        if shown and module.autoLure then found, applied = FindLures(module.lure) end
        local hasLure = applied ~= nil
        bar:SetShown(shown)
        local rank, maxRank = FishingSkill()
        if rank and lastRank and rank > lastRank then
            drop:SetText("+" .. rank - lastRank)
            drop:Show()
            rise:Stop()
            rise:Play()
        end
        lastRank = rank or lastRank
        FitPanel(bar, rank, maxRank, hasLure)
        if self.editModeOpen then self:UpdateEditModeBoxes("fishingBoxes") end
        if not hasLure then
            list:Hide()
            return
        end
        ShowLure(current, applied)
        local lures = {}
        for itemID in pairs(found) do lures[#lures + 1] = itemID end
        table.sort(lures, function(a, b)
            if LURES[a] ~= LURES[b] then return LURES[a] > LURES[b] end
            return a < b
        end)
        lures[#lures + 1] = NONE -- top of the list
        for index, itemID in ipairs(lures) do
            local lure = listButtons[index]
            if not lure then
                lure = LureButton(list, "Click to pick; click again for the best lure.")
                listButtons[index] = lure
                lure:SetPoint("BOTTOM", current, "TOP", 0,
                    TITLE_HEIGHT + PADDING + ICON_GAP + (index - 1) * (ICON_SIZE + ICON_GAP))
                lure.applied = lure:CreateTexture(nil, "OVERLAY")
                lure.applied:SetTexture("Interface\\Buttons\\CheckButtonHilight")
                lure.applied:SetBlendMode("ADD")
                lure.applied:SetAllPoints()
                lure:SetScript("OnClick", function()
                    -- Clicking the picked lure again goes back to the best one.
                    local settings = self.db.global.fishingModule
                    settings.lure = settings.lure ~= lure.itemID and lure.itemID or nil
                    list:Hide()
                    RefreshBar()
                end)
            end
            ShowLure(lure, itemID)
            -- The highlight marks the lure the key applies.
            lure.applied:SetShown(itemID == applied)
        end
        for index = #lures + 1, #listButtons do listButtons[index]:Hide() end
    end

    local function RestoreCVars()
        for name, value in pairs(savedCVars) do
            SetCVar(name, value)
            savedCVars[name] = nil
        end
    end

    function self:UpdateFishing()
        RefreshBar() -- not protected, so it also follows changes made in combat
        if combat then return end
        ClearOverrideBindings(frame)
        local module = self.db.global.fishingModule
        local key = module.enabled and module.key ~= "" and module.key
        local active = key and not moving and PoleEquipped()
        if active and fishing then
            for name, value in pairs(INTERACT_CVARS) do
                local current = GetCVar(name)
                if current ~= nil then -- skip a CVar this client lacks
                    savedCVars[name] = savedCVars[name] or current
                    SetCVar(name, value)
                end
            end
            SetOverrideBinding(frame, true, key, "INTERACTTARGET")
            return
        end
        RestoreCVars()
        if active then
            SetOverrideBindingClick(frame, true, key, BUTTON)
        end
    end

    frame:SetScript("OnEvent", function(_, event, itemID, loaded, spellID)
        if event == "PLAYER_REGEN_DISABLED" then
            -- Fires before the combat lockdown, so the key can still be released.
            ClearOverrideBindings(frame)
            combat = true
            return
        elseif event == "PLAYER_LOGOUT" then
            RestoreCVars()
            return
        elseif event == "BAG_UPDATE_DELAYED" or event == "SKILL_LINES_CHANGED" then
            RefreshBar()
            return
        elseif event == "GET_ITEM_INFO_RECEIVED" then
            if loaded and not IsSecret(itemID) and LURES[itemID] then RefreshBar() end
            return
        elseif event == "UNIT_SPELLCAST_START" then
            lureTried = false
            return
        elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
            lastCast = GetTime()
            return
        elseif event == "PLAYER_REGEN_ENABLED" then
            combat = false
        elseif event == "PLAYER_STARTED_MOVING" or event == "PLAYER_STOPPED_MOVING" then
            moving = event == "PLAYER_STARTED_MOVING"
        elseif event == "UNIT_SPELLCAST_CHANNEL_START" then
            fishing = not IsSecret(spellID) and SpellName(spellID) == SpellName(FISHING)
        elseif event == "UNIT_SPELLCAST_CHANNEL_STOP" then
            fishing = false
        end
        self:UpdateFishing()
    end)
    for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_EQUIPMENT_CHANGED", "PLAYER_REGEN_DISABLED",
        "PLAYER_REGEN_ENABLED", "PLAYER_STARTED_MOVING", "PLAYER_STOPPED_MOVING", "PLAYER_LOGOUT",
        "BAG_UPDATE_DELAYED", "SKILL_LINES_CHANGED", "GET_ITEM_INFO_RECEIVED" }) do
        frame:RegisterEvent(event)
    end
    for _, event in ipairs({ "UNIT_SPELLCAST_CHANNEL_START", "UNIT_SPELLCAST_CHANNEL_STOP",
        "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_SUCCEEDED" }) do
        frame:RegisterUnitEvent(event, "player")
    end
    self:UpdateFishing()
end

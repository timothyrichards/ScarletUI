local GetContainerNumSlots = C_Container.GetContainerNumSlots or GetContainerNumSlots
local GetContainerItemLink = C_Container.GetContainerItemLink or GetContainerItemLink
local GetItemInfo = C_Item.GetItemInfo or GetItemInfo
local GetDetailedItemLevelInfo = C_Item.GetDetailedItemLevelInfo or GetDetailedItemLevelInfo
local GetInspectItemLevel = C_PaperDollInfo and C_PaperDollInfo.GetInspectItemLevel
-- Forever can hand back another unit's class, links or average as secrets (some units, in
-- combat, before inspect data loads): never compare or parse those, treat them as unknown.
local IsSecret = issecretvalue or function() return false end

local function GetItemLevel(itemLink)
    return (GetDetailedItemLevelInfo and GetDetailedItemLevelInfo(itemLink)) or select(4, GetItemInfo(itemLink))
end

local slots = {
    "Head",
    "Neck",
    "Shoulder",
    "Back",
    "Chest",
    "Wrist",
    "Hands",
    "Waist",
    "Legs",
    "Feet",
    "Finger0",
    "Finger1",
    "Trinket0",
    "Trinket1",
    "MainHand",
    "SecondaryHand",
    "Ranged"
}

local function CreateTextElement(parent, text, color, xOffset, yOffset)
    local fontString = parent:CreateFontString(nil, "OVERLAY")
    fontString:SetFontObject("GameFontNormal")
    fontString:SetText(text)
    fontString:SetTextColor(color.r, color.g, color.b)
    fontString:SetPoint("CENTER", parent, "CENTER", xOffset, yOffset)
    fontString:SetShadowColor(0, 0, 0, 1)
    fontString:SetShadowOffset(1, -1)
    fontString:SetFont(fontString:GetFont(), 12, "OUTLINE")
    return fontString
end

local function UpdateTextElement(fontString, text, color)
    fontString:SetText(text)
    fontString:SetTextColor(color.r, color.g, color.b)
end

-- Items saved in an Equipment Manager set (the sets the bag search finds by name) get a teal
-- glow (the cheapest-item glow's art, ScarletUI.SetItemGlow) in place of the quality border,
-- which is faded to alpha 0 and back to 1 when the button stops glowing (reused, set deleted,
-- option off). Membership comes from C_EquipmentSet.GetItemIDs, built once into an item ID ->
-- set names map and dropped on EQUIPMENT_SETS_CHANGED. Era and TBC have no Equipment Manager.
-- ponytail: matches by item ID, so a spare copy of a set item glows too;
-- C_EquipmentSet.GetItemLocations gives exact slots if that matters.
-- Only textures are added; state stays in these locals.
local outlines, gearSets = setmetatable({}, { __mode = "k" }), nil
local setChanges = 0 -- EQUIPMENT_SETS_CHANGED so far: a map begun before one is not kept

local function GearSets(itemID)
    if gearSets then return gearSets[itemID] end
    ScarletUI.Pause()
    local ids = C_EquipmentSet and C_EquipmentSet.GetEquipmentSetIDs and C_EquipmentSet.GetEquipmentSetIDs() or {}
    if #ids == 0 then return end -- not cached: sets may not have loaded yet this early in login
    local map, begun = {}, setChanges
    for _, setID in ipairs(ids) do
        ScarletUI.Pause()
        -- No Pause between these: the set may be deleted during one.
        local name = C_EquipmentSet.GetEquipmentSetInfo(setID)
        for _, id in pairs(name and C_EquipmentSet.GetItemIDs(setID) or {}) do
            local names = map[id] or {}
            map[id] = names
            if names[#names] ~= name then names[#names + 1] = name end -- same item in two slots
        end
    end
    if begun == setChanges then gearSets = map end
    return map[itemID]
end

-- /sui setcheck: the gear sets the item under the mouse is saved in.
function ScarletUI:SetCheck()
    local _, link = GameTooltip:GetItem()
    local itemID = link and tonumber(link:match("item:(%d+)"))
    if not itemID then return self:Print("Hover an item, then type /sui setcheck.") end
    local focus = GetMouseFoci and GetMouseFoci()[1] or GetMouseFocus and GetMouseFocus()
    local ring = focus and outlines[focus]
    local names = GearSets(itemID)
    self:Print(("%s item %d: gear sets %s, option %s, outline %s"):format(link, itemID,
        names and table.concat(names, ", ") or "none", tostring(self.db.global.itemSetOutline),
        ring and (ring:IsShown() and "shown" or "hidden") or "none"))
end

-- `sets`: nil looks the item up in this character's sets, false means none, a list is used as is
-- (the Characters viewer passes the names saved with another character's item).
local function SetItemSetOutline(button, link, sets)
    if not button then return end
    local itemID = ScarletUI.db.global.itemSetOutline and type(link) == "string" and tonumber(link:match("item:(%d+)"))
    if sets == nil and itemID then sets = GearSets(itemID) end
    local inSet = itemID and sets and #sets > 0 or false
    if not (inSet or outlines[button]) then return end -- never glowed: leave its border alone
    outlines[button] = ScarletUI.SetItemGlow(button, outlines[button], inSet, 0, 0.8, 0.8)
    -- Alpha, not Hide: Blizzard re-shows IconBorder on every item update.
    if button.IconBorder then button.IconBorder:SetAlpha(inSet and 0 or 1) end
end

-- What a label shows, by item link: { quality, item level, type }. The level is
-- worked out once per link; only answers with everything loaded are kept. An
-- item's own level (from its location) can differ from its link's, so the two
-- are kept apart. Links carry the player's level, and entering a world clears
-- both (timewalking scales gear).
-- ponytail: a Heart of Azeroth that gains a level keeps its old one until then.
local ownLevels, linkLevels = {}, {}

-- The link of the item at a location now.
local function LinkAt(location)
    if location.IsEquipmentSlot and location:IsEquipmentSlot() then
        return GetInventoryItemLink("player", location:GetEquipmentSlot())
    end
    return C_Item.GetItemLink(location)
end

local function ItemFacts(link, location)
    local cache = location and ownLevels or linkLevels
    local facts = cache[link]
    if facts then return facts[1], facts[2], facts[3] end
    ScarletUI.Pause()
    local _, _, quality, _, _, itemType = GetItemInfo(link)
    if itemType ~= "Armor" and itemType ~= "Weapon" then
        if itemType then cache[link] = { quality, nil, itemType } end
        return quality, nil, itemType
    end
    ScarletUI.Pause()
    local level
    if location then
        -- The slot may have been emptied during a Pause, and the call may error on an empty one.
        if location:IsValid() then level = C_Item.GetCurrentItemLevel(location) end
    else
        level = GetItemLevel(link)
    end
    if quality and not IsSecret(level) and level then
        -- The slot may have got another item during a Pause: its level isn't this link's.
        local now = link
        if location then now = LinkAt(location) end
        if not IsSecret(now) and now == link then cache[link] = { quality, level, itemType } end
    end
    return quality, level, itemType
end

-- The link and location of the item at a location; nothing for an empty slot.
local function ItemAt(location)
    ScarletUI.Pause()
    -- No Pause between these: the slot may be emptied during one, and GetItemLink may error on it.
    if not (location and location:IsValid()) then return end
    return C_Item.GetItemLink(location), location
end

local function ItemLevelText(itemLink, itemLocation, itemButton, hide, sets)
    if IsSecret(itemLink) then itemLink = nil end
    SetItemSetOutline(itemButton, itemLink, sets)
    if not hide and itemLink then
        local itemQuality, itemLevel, itemType = ItemFacts(itemLink, itemLocation)

        if itemType == 'Armor' or itemType == 'Weapon' then
            if itemQuality and itemLevel then
                if itemButton then
                    local color
                    if ScarletUI.db.global.itemLevelColorOverride then
                        color = ScarletUI.db.global.itemLevelColor
                    else
                        color = ITEM_QUALITY_COLORS[itemQuality]
                    end

                    if itemButton.itemLevel then
                        itemButton.itemLevel:Show()
                        UpdateTextElement(itemButton.itemLevel, itemLevel, color)
                    else
                        ScarletUI.Pause() -- a first label may load its font
                        itemButton.itemLevel = CreateTextElement(itemButton, itemLevel, color, 0, 0)
                    end
                end
            end
        elseif itemButton and itemButton.itemLevel then
            itemButton.itemLevel:Hide()
        end
    elseif itemButton and itemButton.itemLevel then
        itemButton.itemLevel:Hide()
    end
end
ScarletUI.GearSets = GearSets -- also what the cheapest-item glow skips (CheapestItem.lua)
ScarletUI.ItemLevelText = ItemLevelText -- also labels the cached bank viewer (BankCache.lua)

-- nil when the class or a link is secret.
local function calculateUnitItemLevel(unit)
    local totalItemLevel = 0
    local itemCount = 0
    local _, class = UnitClass(unit)
    local mainHandItemLink = GetInventoryItemLink(unit, GetInventorySlotInfo("MainHandSlot"))
    if IsSecret(class) or IsSecret(mainHandItemLink) then return nil end
    local isHunter = class == "HUNTER"
    local mainHandItemLevel = mainHandItemLink and GetItemLevel(mainHandItemLink) or 0
    local versionText, interfaceVersion = ScarletUI:GetWoWVersion()

    for _, slotName in ipairs(slots) do
        local skipSlot = false

        -- Skip MainHand and SecondaryHand slots if the player is a hunter and has a ranged weapon equipped
        if isHunter and interfaceVersion < 50000 then
            local rangedItemLink = GetInventoryItemLink(unit, GetInventorySlotInfo("RangedSlot"))
            if IsSecret(rangedItemLink) then return nil end

            if rangedItemLink and (slotName == "MainHand" or slotName == "SecondaryHand") then
                skipSlot = true
            end
        else
            if slotName == "Ranged" then
                skipSlot = true
            end

        end

        if not skipSlot then
            local slotID = GetInventorySlotInfo(slotName .. "Slot")
            local itemLink = GetInventoryItemLink(unit, slotID)
            if IsSecret(itemLink) then return nil end
            if itemLink then
                local itemLevel = GetItemLevel(itemLink) or 0
                totalItemLevel = totalItemLevel + itemLevel
            elseif slotName == "SecondaryHand" and mainHandItemLink then
                -- Only 2H weapons count MH ilvl for both weapon slots
                -- 1H with no off-hand: OH is 0 (empty slot penalty)
                local _, _, _, _, _, _, _, _, itemEquipLoc = GetItemInfo(mainHandItemLink)
                if itemEquipLoc == "INVTYPE_2HWEAPON" or itemEquipLoc == "INVTYPE_RANGED" or itemEquipLoc == "INVTYPE_RANGEDRIGHT" then
                    totalItemLevel = totalItemLevel + mainHandItemLevel
                end
            end
            itemCount = itemCount + 1
        end
    end

    return totalItemLevel / itemCount
end

function ScarletUI:CharacterFrameItemLevel()
    local hide = not self.db.global.itemLevelCharacter
    local versionText, interfaceVersion = ScarletUI:GetWoWVersion()

    for _, slotName in ipairs(slots) do
        ScarletUI.Pause() -- in the spread refresh (Queue below)
        if interfaceVersion >= 50000 and slotName == "Ranged" then
            -- nothing
        else
            local slotID = GetInventorySlotInfo(slotName .. "Slot")
            local itemLocation

            if slotID ~= nil then
                local itemLink = GetInventoryItemLink("player", slotID)
                local itemButton = _G["Character" .. slotName .. "Slot"]

                if ItemLocation.CreateFromEquipmentSlot then
                    itemLocation = ItemLocation:CreateFromEquipmentSlot(slotID)
                end

                ItemLevelText(itemLink, itemLocation, itemButton, hide)
            end
        end
    end

    if self.UpdateEnchantTexts then
        self:UpdateEnchantTexts("Character", "player")
    end
    ScarletUI.Pause()

    -- Forever's stats pane has no item level, so show the average under the level text.
    -- Adding a row to PAPERDOLL_STATCATEGORIES taints CharacterFrame:OnShow and breaks secret health values.
    if versionText == "FOREVER" and CharacterLevelText then
        if not self.characterFrameItemLevelText then
            local parent = CharacterLevelText:GetParent()
            -- Same band Blizzard draws behind the level text
            self.characterFrameItemLevelBackground = parent:CreateTexture(nil, "BACKGROUND")
            self.characterFrameItemLevelBackground:SetAtlas("UI-Character-Info-ItemLevel-Bounce", true)
            self.characterFrameItemLevelBackground:SetHeight(18)
            self.characterFrameItemLevelBackground:SetPoint("TOP", CharacterLevelText, "BOTTOM", 0, -2)
            self.characterFrameItemLevelText = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
            self.characterFrameItemLevelText:SetPoint("CENTER", self.characterFrameItemLevelBackground)
        end

        ScarletUI.Pause()
        self.characterFrameItemLevelText:SetText("Item Level: " .. math.floor(select(2, GetAverageItemLevel())))
        self.characterFrameItemLevelText:SetShown(not hide)
        self.characterFrameItemLevelBackground:SetShown(not hide)
    end
end

function ScarletUI:InspectFrameItemLevel()
    local hide = not self.db.global.itemLevelInspect
    if not InspectFrame then
        return
    end

    local unit = InspectFrame.unit
    if not unit then
        return
    end


    -- Prefer the native average; 0 means inspect data has not loaded, so use the formula
    local averageItemLevel = GetInspectItemLevel and GetInspectItemLevel(unit)
    if not averageItemLevel or IsSecret(averageItemLevel) or averageItemLevel == 0 then
        averageItemLevel = calculateUnitItemLevel(unit)
    end

    if not self.inspectFrameItemLevelText then
        self.inspectFrameItemLevelText = InspectFrame:CreateFontString(nil, "OVERLAY", "GameFontNormal")

        local versionText, interfaceVersion = self:GetWoWVersion()
        if self.retail then
            self.inspectFrameItemLevelText:SetPoint("BOTTOMLEFT", InspectFrame, "BOTTOMLEFT", 10, 15)
        elseif interfaceVersion >= 50000 then
            self.inspectFrameItemLevelText:SetPoint("TOP", InspectFrame, "TOP", 0, -40)
        else
            self.inspectFrameItemLevelText:SetPoint("TOP", InspectFrame, "TOP", 0, -60)
        end
    end

    self.inspectFrameItemLevelText:SetText(averageItemLevel and "Item Level: " .. math.floor(averageItemLevel) or "")

    local versionText, interfaceVersion = ScarletUI:GetWoWVersion()
    for _, slotName in ipairs(slots) do
        if interfaceVersion >= 50000 and slotName == "Ranged" then
            -- nothing
        else
            local slotID = GetInventorySlotInfo(slotName .. "Slot")

            if slotID ~= nil then
                local itemLink = GetInventoryItemLink(unit, slotID)
                local itemButton = _G["Inspect" .. slotName .. "Slot"]

                -- Someone else's gear: our gear sets say nothing about it.
                ItemLevelText(itemLink, nil, itemButton, hide, false)
            end
        end
    end

    if self.UpdateEnchantTexts then
        self:UpdateEnchantTexts("Inspect", unit)
    end
end

function ScarletUI:LoopBagButtons(containerFrame)
    local hide = not self.db.global.itemLevelBag

    -- A closed bag gets its labels when it opens (SetupItemLevels).
    if containerFrame and containerFrame:IsShown() then
        for _, button in containerFrame:EnumerateValidItems() do
            ScarletUI.Pause() -- in the spread refresh (Queue below)
            if button then
                local itemLink, itemLocation = ItemAt(ItemLocation:CreateFromBagAndSlot(button:GetBagID(), button:GetID()))
                ItemLevelText(itemLink, itemLocation, button, hide)
            end
        end
    end
end

-- Hide all item level labels in the bank frame tree.
-- Used to clear stale labels before pooled buttons are regenerated.
function ScarletUI:ClearBankItemLevels()
    if not BankFrame then return end
    local function clear(frame, depth)
        if not frame or depth > 4 then return end
        if frame.itemLevel then
            frame.itemLevel:Hide()
        end
        SetItemSetOutline(frame, nil)
        for _, child in ipairs({ frame:GetChildren() }) do
            clear(child, depth + 1)
        end
    end
    clear(BankFrame, 0)
end

function ScarletUI:UpdateBankItemLevels()
    local hide = not self.db.global.itemLevelBag
    if not (BankFrame and BankFrame:IsShown()) then return end

    -- Classic: character bank uses known global button names (BankFrameItem1..N)
    -- Retail: BankSlotsFrame may not exist; the scan below handles all panels
    local bankSlotsFrame = _G["BankSlotsFrame"]
    if bankSlotsFrame and bankSlotsFrame:IsShown() then
        local numSlots = GetContainerNumSlots(BANK_CONTAINER)
        for slot = 1, numSlots do
            ScarletUI.Pause()
            local button = _G["BankFrameItem" .. slot]
            if button then
                local itemLink, itemLocation = ItemAt(ItemLocation:CreateFromBagAndSlot(BANK_CONTAINER, slot))
                ItemLevelText(itemLink, itemLocation, button, hide)
            end
        end
    end

    -- Retail and Forever (whose bank bags are BankPanel tabs): bank panels use pooled
    -- buttons with GetItemLocation (BankPanelItemButtonMixin).
    -- Duck-type to find them — works across expansions regardless of frame naming.
    -- An item button's own children hold no item buttons, so the walk stops there.
    local function scanForItemButtons(frame, depth)
        ScarletUI.Pause()
        if not frame or not frame:IsShown() or depth > 3 then return end
        if frame.GetItemLocation then
            local itemLink, itemLocation = ItemAt(frame:GetItemLocation())
            ItemLevelText(itemLink, itemLocation, frame, hide)
            return
        end
        for _, child in ipairs({ frame:GetChildren() }) do
            scanForItemButtons(child, depth + 1)
        end
    end

    for _, panel in ipairs({ BankFrame:GetChildren() }) do
        ScarletUI.Pause()
        if panel ~= bankSlotsFrame and panel:IsShown() then
            scanForItemButtons(panel, 1)
        end
    end
end

-- The item level labels and gear set outlines on every bag and bank button.
local function BagLabels(self)
    local hide = not self.db.global.itemLevelBag

    if self.retail then
        self:LoopBagButtons(_G["ContainerFrameCombinedBags"])
        -- Separate bag frames, used when the combined backpack is off.
        for frameIndex = 1, NUM_CONTAINER_FRAMES or 0 do
            ScarletUI.Pause()
            local frame = _G["ContainerFrame" .. frameIndex]
            if frame and frame.EnumerateValidItems then
                self:LoopBagButtons(frame)
            end
        end

        self:UpdateBankItemLevels()
    else
        -- Update custom bag frame if it's open (it asks for its labels when it opens)
        if ScarletUI_BagFrame and ScarletUI_BagFrame:IsShown() then
            for container = BACKPACK_CONTAINER, NUM_BAG_SLOTS do
                ScarletUI.Pause()
                local numberOfSlots = GetContainerNumSlots(container)
                for slot = 1, numberOfSlots do
                    ScarletUI.Pause()
                    local itemLink = GetContainerItemLink(container, slot)
                    local index = container * 100 + slot
                    local itemButton = self.bagSlots and self.bagSlots[index]
                    if itemButton then
                        ItemLevelText(itemLink, nil, itemButton, hide)
                    end
                end
            end
        end

        -- Update custom bank frame if it exists
        if self.bankSlots and ScarletUI_BankFrame and ScarletUI_BankFrame:IsShown() then
            -- Main bank container
            for slot = 1, GetContainerNumSlots(BANK_CONTAINER) do
                ScarletUI.Pause()
                local itemLink = GetContainerItemLink(BANK_CONTAINER, slot)
                local index = BANK_CONTAINER * 100 + slot
                local itemButton = self.bankSlots[index]
                if itemButton then
                    ItemLevelText(itemLink, nil, itemButton, hide)
                end
            end

            -- Bank bag containers
            for bag = NUM_BAG_SLOTS + 1, NUM_BAG_SLOTS + NUM_BANKBAGSLOTS do
                ScarletUI.Pause()
                for slot = 1, GetContainerNumSlots(bag) do
                    ScarletUI.Pause()
                    local itemLink = GetContainerItemLink(bag, slot)
                    local index = bag * 100 + slot
                    local itemButton = self.bankSlots[index]
                    if itemButton then
                        ItemLevelText(itemLink, nil, itemButton, hide)
                    end
                end
            end
        end

        -- Update default bag frames
        for frameIndex = 1, NUM_CONTAINER_FRAMES do
            ScarletUI.Pause()
            local frame = _G["ContainerFrame" .. frameIndex]
            if frame and frame:IsShown() then
                local container = frame:GetID()
                local numberOfSlots = GetContainerNumSlots(container)

                for slot = 1, numberOfSlots do
                    ScarletUI.Pause()
                    local itemLink = GetContainerItemLink(container, slot)
                    local adjustedSlot = numberOfSlots - slot + 1
                    local itemButton = _G["ContainerFrame" .. frameIndex .. "Item" .. adjustedSlot]

                    if itemButton then
                        ItemLevelText(itemLink, nil, itemButton, hide)
                    end
                end
            end
        end

        -- Update bank frame if it's open
        if BankFrame and BankFrame:IsShown() then
            local container = BANK_CONTAINER
            local numberOfSlots = GetContainerNumSlots(container)

            for slot = 1, numberOfSlots do
                ScarletUI.Pause()
                local itemLink = GetContainerItemLink(container, slot)
                local itemButton = _G["BankFrameItem" .. slot]

                if itemButton then
                    ItemLevelText(itemLink, nil, itemButton, hide)
                end
            end
        end
    end
end

-- Refreshes asked for by events, run once per burst, one step after another:
-- the character frame, the bag labels, then the cheapest-item glow, each
-- spread over frames (ScarletUI:Spread; every loop in them Pauses, and so does
-- the code between two client calls that may read an item's data). An equipment
-- swap sends inventory, bag and set events together, and each ran all of it
-- at once (a set change alone took 7 ms, 2026-12-19). A window that isn't
-- open is left alone: opening it asks for its refresh. The slow handler timer
-- (/sui perf) names the step.
local STEPS = {
    { "character", function()
        if CharacterFrame:IsShown() then ScarletUI:CharacterFrameItemLevel() end
    end },
    { "bags", function() BagLabels(ScarletUI) end },
    { "cheapest", function() ScarletUI:UpdateCheapestItem() end },
}
local queued, busy = {}, false
local Next
local function StepDone()
    busy = false
    if next(queued) then C_Timer.After(0, Next) end
end
Next = function()
    for _, step in ipairs(STEPS) do
        if queued[step[1]] then
            queued[step[1]], busy = nil, true
            ScarletUI:Spread("item levels: " .. step[1], step[2], StepDone)
            return
        end
    end
end
-- Asks for steps by name; one already waiting isn't added again.
local function Queue(...)
    local idle = not busy and not next(queued)
    for i = 1, select("#", ...) do queued[select(i, ...)] = true end
    if idle then C_Timer.After(0, Next) end
end

-- The bag and bank labels and the cheapest-item glow, from the next frame on,
-- spread: every bag event, bag open and setting change asks for them, and a
-- full bank's labels took 39 ms at once (tests/frame-budget.lua).
function ScarletUI:BagItemLevel() Queue("bags", "cheapest") end

function ScarletUI:SetupItemLevels()
    if not self.itemLevelEventRegistered then
        self.itemLevelEventRegistered = true

        self:RegisterEventHandler("PLAYER_EQUIPMENT_CHANGED", function() Queue("character") end)
        self:RegisterEventHandler("UNIT_INVENTORY_CHANGED", function(_, unit)
            if unit == "player" then Queue("character") end -- also sent for group members
        end)
        self:RegisterEventHandler("PLAYER_ENTERING_WORLD", function() ownLevels, linkLevels = {}, {} end)

        self:RegisterEventHandler("INSPECT_READY", function()
            if not ScarletUI.inspectOpened then
                C_Timer.After(0.1, function() ScarletUI:InspectFrameItemLevel() end)
            else
                ScarletUI.inspectOpened = false
            end
        end)

        self:RegisterEventHandler("BAG_UPDATE", function() Queue("bags", "cheapest") end)

        -- The cheapest-item highlight waits for bag items whose info the client hasn't loaded.
        self:RegisterEventHandler("GET_ITEM_INFO_RECEIVED", function(_, itemID, success)
            if ScarletUI:CheapestItemInfoReceived(itemID, success) then Queue("cheapest") end
        end)

        -- Saving or deleting a set changes the gear set outlines and which items the
        -- cheapest-item highlight skips (BagItemLevel updates that too).
        -- Era and TBC have no Equipment Manager, and unknown events error on register.
        if C_EquipmentSet and C_EquipmentSet.GetEquipmentSetIDs then
            self:RegisterEventHandler("EQUIPMENT_SETS_CHANGED", function()
                gearSets, setChanges = nil, setChanges + 1
                Queue("character", "bags", "cheapest")
            end)
        end

        self:RegisterEventHandler("BANKFRAME_OPENED", function()
            C_Timer.After(0.05, function()
                ScarletUI:BagItemLevel()
            end)

            if ScarletUI.retail and not ScarletUI.bankHooked then
                ScarletUI.bankHooked = true

                -- Hook main bank tab buttons (Bank / Warband Bank switching)
                for i = 1, 5 do
                    local tab = _G["BankFrameTab" .. i]
                    if tab then
                        tab:HookScript("OnClick", function()
                            ScarletUI:ClearBankItemLevels()
                            ScarletUI:BagItemLevel()
                        end)
                    end
                end

                -- Hook all bank panels for sub-tab switches and item refreshes.
                -- Duck-type BankFrame children to find panels with BankPanelMixin methods.
                for _, panel in ipairs({ BankFrame:GetChildren() }) do
                    if panel.SelectTab then
                        hooksecurefunc(panel, "SelectTab", function()
                            ScarletUI:ClearBankItemLevels()
                            ScarletUI:BagItemLevel()
                        end)
                    end

                    if panel.GenerateItemSlotsForSelectedTab then
                        hooksecurefunc(panel, "GenerateItemSlotsForSelectedTab", function()
                            ScarletUI:BagItemLevel()
                        end)
                    end

                    if panel.RefreshAllItemsForSelectedTab then
                        hooksecurefunc(panel, "RefreshAllItemsForSelectedTab", function()
                            ScarletUI:BagItemLevel()
                        end)
                    end
                end
            end
        end)

        self:RegisterEventHandler("PLAYERBANKSLOTS_CHANGED", function()
            ScarletUI:BagItemLevel()
        end)

        CharacterFrame:HookScript("OnShow", function() Queue("character") end)

        if self.retail then
            EventRegistry:RegisterCallback("ContainerFrame.OpenBag", function()
                ScarletUI:BagItemLevel()
            end);
        else
            -- Hook into each container frame's OnShow event for non-retail
            for frameIndex = 1, NUM_CONTAINER_FRAMES do
                local frame = _G["ContainerFrame" .. frameIndex]
                if frame then
                    frame:HookScript("OnShow", function()
                        -- Use a small delay to ensure the frame is fully initialized
                        C_Timer.After(0.01, function()
                            ScarletUI:BagItemLevel()
                        end)
                    end)
                end
            end

            -- Also hook the toggle functions to catch bag opens
            hooksecurefunc("ToggleBag", function()
                C_Timer.After(0.01, function()
                    ScarletUI:BagItemLevel()
                end)
            end)

            hooksecurefunc("OpenBag", function()
                C_Timer.After(0.01, function()
                    ScarletUI:BagItemLevel()
                end)
            end)
        end

        self:BagItemLevel()
    end
end

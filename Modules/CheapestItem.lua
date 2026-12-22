local GetItemInfo = C_Item.GetItemInfo or GetItemInfo
local GetItemInfoInstant = C_Item.GetItemInfoInstant or GetItemInfoInstant
local GetItemSpell = C_Item.GetItemSpell or GetItemSpell

-- Enum.ItemClass values (Profession is Retail only), Enum.ItemWeaponSubclass.Fishingpole,
-- and Enum.ItemMiscellaneousSubclass.Reagent
local CONSUMABLE, WEAPON, REAGENT, TRADESKILL, QUEST, MISCELLANEOUS, PROFESSION = 0, 2, 5, 7, 12, 15, 19
local FISHING_POLE, MISC_REAGENT = 20, 1

-- Classic profession tools kept in bags; nothing in the item API marks them as tools.
-- ponytail: hand-kept list; add IDs here when a tool still gets highlighted.
local tools = {
    [2901] = true,  -- Mining Pick
    [7005] = true,  -- Skinning Knife
    [5956] = true,  -- Blacksmith Hammer
    [6219] = true,  -- Arclight Spanner
    [10498] = true, -- Gyromatic Micro-Adjustor
    [9149] = true,  -- Philosopher's Stone
    [4471] = true,  -- Flint and Tinder
    [5060] = true,  -- Thieves' Tools
    [6218] = true,  -- Runed Copper Rod
    [6339] = true,  -- Runed Silver Rod
    [11130] = true, -- Runed Golden Rod
    [11145] = true, -- Runed Truesilver Rod
    [16207] = true, -- Runed Arcanite Rod
    [22461] = true, -- Runed Fel Iron Rod
    [22462] = true, -- Runed Adamantite Rod
    [22463] = true, -- Runed Eternium Rod
    [44452] = true, -- Runed Titanium Rod
    [52723] = true, -- Runed Elementium Rod
    [12709] = true, -- Finkle's Skinner
    [19901] = true, -- Zulian Slicer
    [20815] = true, -- Jeweler's Kit
    [20824] = true, -- Simple Grinder
    [23821] = true, -- Zapthrottle Mote Extractor
    [39505] = true, -- Virtuoso Inking Set
    [40772] = true, -- Gnomish Army Knife
    [40892] = true, -- Hammer Pick
    [40893] = true, -- Bladed Pickaxe
}

local function IsIgnored(bag, slot, info, classID, subclassID, isCraftingReagent)
    local itemID = info.itemID
    -- Reagents: spell reagents (the Reagent class, or Miscellaneous > Reagent where Classic clients file
    -- Runes, Symbols, candles and Soul Shards), Trade Goods, and crafting reagents of other classes such as gems.
    if classID == CONSUMABLE or classID == QUEST or classID == PROFESSION or classID == TRADESKILL
        or classID == REAGENT or (classID == MISCELLANEOUS and subclassID == MISC_REAGENT) or isCraftingReagent or tools[itemID] or (classID == WEAPON and subclassID == FISHING_POLE) then
        return true
    end
    ScarletUI.Pause()
    -- Soulbound items with a Use effect that isn't used up (consumables are skipped above) are kept
    -- for good, such as a sleeping bag. Gray (poor) items are still junk.
    if info.isBound and info.quality ~= 0 and GetItemSpell(itemID) then
        return true
    end
    ScarletUI.Pause()
    -- Catches quest starters filed under other item classes.
    local quest = C_Container.GetContainerItemQuestInfo and C_Container.GetContainerItemQuestInfo(bag, slot)
    return quest and (quest.isQuestItem or quest.questID)
end

-- The item ID in an item link, an item ID, or the name of an item the client
-- has cached (everything in the bags is); nil if none matches.
function ScarletUI:ParseItemID(text)
    text = tostring(text or ""):match("^%s*(.-)%s*$")
    if text == "" then return end
    local id = tonumber(text:match("item:(%d+)") or text)
    return id or GetItemInfoInstant(text)
end

-- Exclusions are item IDs in db.global.cheapestItemExclusions, never highlighted.
-- Every change refreshes the highlight and the settings list and says so in chat.
local function ExclusionsChanged(self, id, message)
    self:UpdateCheapestItem()
    LibStub("AceConfigRegistry-3.0"):NotifyChange("ScarletUI")
    self:Print((select(2, GetItemInfo(id)) or ("Item " .. id)) .. message)
end

-- `undo` tells the player how to take it back; the settings input's items may not be in the bags.
function ScarletUI:ExcludeCheapestItem(text, undo)
    local id = self:ParseItemID(text)
    if id then
        self.db.global.cheapestItemExclusions[id] = true
        ExclusionsChanged(self, id, " will not be highlighted as your cheapest item. "
            .. (undo or "Remove it under Excluded Items in /sui to undo."))
    end
    return id
end

function ScarletUI:IncludeCheapestItem(id)
    self.db.global.cheapestItemExclusions[id] = nil
    ExclusionsChanged(self, id, " can be highlighted as your cheapest item again.")
end

-- Excludes the item in a bag slot, or brings it back if it already is; true if now excluded.
function ScarletUI:ToggleCheapestItem(bag, slot)
    local info = C_Container.GetContainerItemInfo(bag, slot)
    if not info then return end
    if self.db.global.cheapestItemExclusions[info.itemID] then
        self:IncludeCheapestItem(info.itemID)
        return false
    end
    return self:ExcludeCheapestItem(info.itemID, "Alt+Click it again to undo.") ~= nil
end

-- Alt+left-click on a bag item toggles its exclusion. Blizzard's default modified clicks give
-- Shift (link, split, compare) and Ctrl (dress up) item actions, and a post-hook can't stop them;
-- Alt alone only means self-cast and the equipment flyout, neither a bag-item click, and right-click
-- uses or sells. A modified click also never picks the item up. A post-hook (HookScript), so the
-- button's own click runs untainted first.
local function OnItemClick(button, mouseButton)
    if mouseButton == "LeftButton" and IsAltKeyDown() and not IsControlKeyDown() and not IsShiftKeyDown()
        and ScarletUI.db.global.highlightCheapestItem then
        -- Bag.lua slots, Mainline buttons, Classic buttons (parent frame ID is the bag)
        local bag = button.bag or (button.GetBagID and button:GetBagID()) or button:GetParent():GetID()
        ScarletUI:ToggleCheapestItem(bag, button:GetID())
    end
end

local hooked = setmetatable({}, { __mode = "k" })
local function HookItemClick(button)
    if not hooked[button] then
        hooked[button] = true
        button:HookScript("OnClick", OnItemClick)
    end
end

-- The highlight shows only with this many free slots or fewer, when something has to go.
ScarletUI.CHEAPEST_MAX_FREE_SLOTS = 4

-- Free slots any item fits in: a quiver, soul bag or herb bag (family not 0) has no room for loot.
local function BagsNearlyFull()
    local free = 0
    for bag = BACKPACK_CONTAINER, NUM_BAG_SLOTS do
        ScarletUI.Pause()
        local slots, family = C_Container.GetContainerNumFreeSlots(bag)
        if (family or 0) == 0 then free = free + (slots or 0) end
    end
    return free <= ScarletUI.CHEAPEST_MAX_FREE_SLOTS
end

-- How many items to highlight. v1.6.0 saved the slider's raw value (2.9999998 for 3).
local function Count()
    return math.floor((ScarletUI.db.global.cheapestItemCount or 1) + 0.5)
end

-- A muted hint on the highlighted item's tooltip, whose owner is its bag button.
local function AddHint(tooltip)
    local owner = tooltip == GameTooltip and tooltip:GetOwner()
    if owner and owner.cheapestGlow and owner.cheapestGlow:IsShown() then
        local many = Count() > 1
        tooltip:AddLine((many and "One of your cheapest items" or "Cheapest item")
            .. "; Alt+Click to exclude it", 0.5, 0.5, 0.5)
        return true
    end
end

local function HookTooltip()
    if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, AddHint)
    else
        GameTooltip:HookScript("OnTooltipSetItem", function(tooltip)
            if AddHint(tooltip) then tooltip:Show() end -- resize
        end)
    end
end

-- What the highlight reads about an item, by item ID: { sell price, class, subclass,
-- is crafting reagent }, asked once. Nil while the client hasn't loaded it.
local facts = {}
local function Facts(itemID)
    if not facts[itemID] then
        ScarletUI.Pause()
        local sellPrice, classID, subclassID, _, _, _, isCraftingReagent = select(11, GetItemInfo(itemID))
        facts[itemID] = sellPrice and { sellPrice, classID, subclassID, isCraftingReagent } or nil
    end
    return facts[itemID]
end

-- The `count` stacks with the lowest vendor value (sell price x count), as a set of bag * 100 + slot.
-- Ties go to the earlier bag and slot. Unsellable items, consumables, spell and crafting reagents,
-- quest items, profession tools, soulbound Use items, items saved in any gear set (by item ID,
-- ItemLevel.lua's GearSets, so they only get its teal glow), and the player's exclusions are ignored.
-- Nil if an item's info hasn't loaded yet: leaving it out could highlight a stack worth more,
-- so the highlight waits for GET_ITEM_INFO_RECEIVED (ItemLevel.lua) to run the update again.
-- An item the server says can't load is skipped, so it can't hold the highlight off for good.
local waiting, unloadable = false, {}

-- True if the highlight was waiting, so it needs an update (ItemLevel.lua queues it).
function ScarletUI:CheapestItemInfoReceived(itemID, success)
    if waiting and success == false then unloadable[itemID] = true end
    return waiting
end

function ScarletUI:FindCheapestBagItems(count)
    local best = {} -- the cheapest so far, at most `count`, cheapest first
    local excluded = self.db.global.cheapestItemExclusions
    for bag = BACKPACK_CONTAINER, NUM_BAG_SLOTS do
        ScarletUI.Pause()
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
            ScarletUI.Pause() -- in ItemLevel.lua's spread refresh
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info and not excluded[info.itemID] and not ScarletUI.GearSets(info.itemID) then
                local item = Facts(info.itemID)
                if not item then
                    if not unloadable[info.itemID] then return end
                elseif item[1] > 0 and not IsIgnored(bag, slot, info, item[2], item[3], item[4]) then
                    local value = item[1] * info.stackCount
                    local at = #best + 1
                    while at > 1 and value < best[at - 1].value do at = at - 1 end -- a tie stays after the earlier slot
                    if at <= count then
                        table.insert(best, at, { value = value, key = bag * 100 + slot })
                        best[count + 1] = nil
                    end
                end
            end
        end
    end
    local cheapest = {}
    for _, stack in ipairs(best) do
        cheapest[stack.key] = true
    end
    return cheapest
end

-- A soft glow around an item button: shows or hides `glow`, creating it on first show, and
-- returns it for the caller to keep. Also the teal gear set glow (ItemLevel.lua).
function ScarletUI.SetItemGlow(button, glow, show, r, g, b)
    if show and not glow then
        glow = button:CreateTexture(nil, "OVERLAY", nil, 2)
        glow:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
        glow:SetBlendMode("ADD")
        glow:SetVertexColor(r, g, b)
        glow:SetPoint("CENTER")
    end
    if glow then
        if show then
            -- The border art fills the middle of its texture; custom bag slots can be resized.
            glow:SetSize(button:GetWidth() * 1.8, button:GetHeight() * 1.8)
        end
        glow:SetShown(show)
    end
    return glow
end

local function SetGlow(button, show)
    HookItemClick(button)
    button.cheapestGlow = ScarletUI.SetItemGlow(button, button.cheapestGlow, show, 1, 0.2, 0.2)
end

-- Junk (poor quality) as ScarletUI's bags show it: a gray icon with a gold coin top left.
-- `locked` keeps Blizzard's gray on an item picked up.
function ScarletUI.SetJunkStyle(button, isJunk, locked)
    if isJunk and not button.junkCoin then
        button.junkCoin = button:CreateTexture(nil, "OVERLAY")
        button.junkCoin:SetSize(14, 14)
        button.junkCoin:SetPoint("TOPLEFT", button, "TOPLEFT", 1, -1)
        button.junkCoin:SetTexture("Interface\\MoneyFrame\\UI-GoldIcon")
    end
    if button.junkCoin then button.junkCoin:SetShown(isJunk) end
    SetItemButtonDesaturated(button, isJunk or locked)
end

-- Blizzard's bags un-gray every icon on each update and item unlock; keep junk gray.
local function KeepJunkGray(button, desaturated)
    if not desaturated and button and button.junkCoin and button.junkCoin:IsShown() then
        SetItemButtonDesaturated(button, true)
    end
end

-- Cheapest-item glow and junk style on one Blizzard bag button.
local function MarkBlizzardButton(button, bag, cheapest)
    local slot = button:GetID()
    SetGlow(button, cheapest[bag * 100 + slot] == true)
    local info = C_Container.GetContainerItemInfo(bag, slot)
    ScarletUI.SetJunkStyle(button, info and info.quality == 0 or false, info and info.isLocked)
end

-- Runs from BagItemLevel, which already fires on every bag change and bag open, so bags
-- that aren't open are left alone.
local firstRun = true
function ScarletUI:UpdateCheapestItem()
    if firstRun then
        firstRun = false
        HookTooltip()
        hooksecurefunc("SetItemButtonDesaturated", KeepJunkGray)
    end
    -- Blizzard bags: the combined backpack and individual bag frames. Bag.lua styles its own junk.
    local frames, custom = {}, {}
    for i = 0, NUM_CONTAINER_FRAMES or 0 do
        ScarletUI.Pause()
        local frame = i == 0 and ContainerFrameCombinedBags or _G["ContainerFrame" .. i]
        if frame and frame:IsShown() then frames[#frames + 1] = frame end
    end
    -- Custom bag frame from Bag.lua (Era, TBC, and Mists). Copied: it may rebuild its slots during a Pause.
    if not ScarletUI_BagFrame or ScarletUI_BagFrame:IsShown() then
        for index, button in pairs(self.bagSlots or {}) do custom[#custom + 1] = { index, button } end
    end
    waiting = false
    if #frames == 0 and #custom == 0 then return end

    local cheapest = self.db.global.highlightCheapestItem and BagsNearlyFull() and self:FindCheapestBagItems(Count())
    waiting = cheapest == nil
    cheapest = cheapest or {}

    for _, frame in ipairs(frames) do
        if frame.EnumerateValidItems then
            -- Frames enumerate empty entries up to their bag size until their buttons are made.
            for _, button in frame:EnumerateValidItems() do
                ScarletUI.Pause()
                if button then MarkBlizzardButton(button, button:GetBagID(), cheapest) end
            end
        else
            -- Classic frames reuse named buttons whose IDs are their slots.
            local frameBag = frame:GetID()
            for j = 1, MAX_CONTAINER_ITEMS or 36 do
                ScarletUI.Pause()
                local button = _G[frame:GetName() .. "Item" .. j]
                if button then
                    MarkBlizzardButton(button, frameBag, cheapest)
                end
            end
        end
    end

    for _, entry in ipairs(custom) do
        ScarletUI.Pause()
        SetGlow(entry[2], cheapest[entry[1]] == true)
    end
end

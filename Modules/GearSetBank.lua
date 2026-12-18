-- Gear set bank transfer, on clients with the Equipment Manager (Mists,
-- Forever, Retail). While the bank is open, two buttons on the character
-- window's gear set pane move Blizzard's selected set: To Bags takes every item
-- of the set that sits in the bank (main bank, bank bags or bank tabs) to the
-- bags, To Bank puts every item of the set that sits in the bags into the bank.
-- Worn items stay worn. One pair acting on the selected set rather than a
-- button per row: the rows are pooled scroll box frames we would have to hook
-- or parent into, and the pane's own Equip and Save buttons already act on the
-- selected set the same way.
-- Where an item is comes from C_EquipmentSet.GetItemLocations, unpacked by
-- Blizzard's EquipmentManager_GetLocationData, never a search by name. Items
-- only go into empty slots of plain bags (bag family 0), one move at a time:
-- each move waits for the cursor to be empty and both slots to be unlocked, so
-- a slow server never has two in flight. Nothing is swapped, dropped or
-- deleted; when the other side is full the rest stays put and chat says how
-- many. Moving is off in combat. Nothing of Blizzard's is written or hooked:
-- the buttons sit on a frame of ours parented to the pane, which shows and
-- hides with it, and the selection is read from the pane's selectedSetID.
-- The pane has no free height, so the row lies over the bottom of the set
-- list (the scroll box clips its rows; Blizzard's frames stay as they are):
-- on Forever just above New Set, Equip and Save, in their 99x28 style; on
-- Mists and Retail, whose Equip and Save sit above the list, along the list's
-- bottom edge in their 87x22 style.
local GearSetBank = {}
ScarletUI.GearSetBank = GearSetBank

local LAST_WORN = 19 -- INVSLOT_TABARD; inventory slots above it are bags and the main bank
local TIMEOUT = 5 -- seconds a move may wait on a lock or the cursor before the run stops

local function IsSecret(value) return issecretvalue ~= nil and issecretvalue(value) end

local function Items(n) return n == 1 and "1 item" or n .. " items" end
local function Side(toBank) return toBank and "your bank" or "your bags" end

-- Where a set item is, from its packed location: { bank = bool, bag, slot } in
-- a bag, bank bag or bank tab, or { bank = true, inv } in a main bank slot
-- (Mists reports those as inventory slots). Nil when worn, missing (-1),
-- empty (0), ignored (1) or unreadable.
function GearSetBank.Where(location)
    if type(location) ~= "number" or IsSecret(location) or location <= 1 then return end
    local data = EquipmentManager_GetLocationData(location)
    if data.isBags then
        if data.bag and data.slot then return { bank = data.isBank or false, bag = data.bag, slot = data.slot } end
    elseif data.slot and (data.isBank or data.slot > LAST_WORN) then
        return { bank = true, inv = data.slot }
    end
end

-- Empty slots that take gear on one side (the bank, or the bags): only plain
-- bags (family 0), so quivers, profession bags and the reagent bag are skipped.
function GearSetBank.Free(toBank)
    local BankCache = ScarletUI.BankCache
    local free = {}
    for _, bag in ipairs((toBank and BankCache.Containers() or BankCache.BagContainers()) or {}) do
        local _, family = C_Container.GetContainerNumFreeSlots(bag)
        if family == 0 then
            for _, slot in ipairs(C_Container.GetContainerFreeSlots(bag) or {}) do free[#free + 1] = { bag = bag, slot = slot } end
        end
    end
    return free
end

-- The items moving set `setID` would move: those on the other side (in the
-- bank for To Bags, in the bags for To Bank), in set slot order, each with its
-- item ID. A location two set slots share counts once.
function GearSetBank.Plan(setID, toBank)
    local locations = C_EquipmentSet.GetItemLocations(setID) or {}
    local ids = C_EquipmentSet.GetItemIDs and C_EquipmentSet.GetItemIDs(setID) or {}
    local slots = {}
    for slot in pairs(locations) do slots[#slots + 1] = slot end
    table.sort(slots)
    local items, seen = {}, {}
    for _, slot in ipairs(slots) do
        local where = GearSetBank.Where(locations[slot])
        if where and where.bank ~= toBank then
            local key = where.inv and ("inv:" .. where.inv) or (where.bag .. ":" .. where.slot)
            if not seen[key] then
                seen[key] = true
                where.itemID = ids[slot]
                items[#items + 1] = where
            end
        end
    end
    return items
end

local function Locked(spot)
    if spot.inv then return IsInventoryItemLocked(spot.inv) end
    local info = C_Container.GetContainerItemInfo(spot.bag, spot.slot)
    return info and info.isLocked
end

-- Whether the set's item is still where its location says (nothing else got there).
local function Holds(spot)
    if not spot.itemID then return true end
    if spot.inv then return GetInventoryItemID("player", spot.inv) == spot.itemID end
    return C_Container.GetContainerItemID(spot.bag, spot.slot) == spot.itemID
end

local function Pickup(spot)
    if spot.inv then PickupInventoryItem(spot.inv) else C_Container.PickupContainerItem(spot.bag, spot.slot) end
end

-- The move in progress: { setID, name, toBank, moved, since, waiting = { from, to } }.
local run
local runner = CreateFrame("Frame")

local function Finish(why)
    runner:SetScript("OnUpdate", nil)
    local done = run
    run = nil
    local left = #GearSetBank.Plan(done.setID, done.toBank)
    local line = "Moved " .. Items(done.moved) .. " of " .. done.name .. " to " .. Side(done.toBank) .. "."
    if left > 0 then
        line = line .. " " .. Items(left) .. " left in " .. Side(not done.toBank) .. ": " .. why .. "."
    end
    ScarletUI:Print(line)
end

-- One step of the run, from the runner's OnUpdate: once the cursor is empty
-- and the last move's slots are unlocked, move the next item into the first
-- free slot. The plan is read again each step, so items the player moved
-- meanwhile are followed. A run that makes no progress for TIMEOUT stops.
function GearSetBank.Step()
    if not run then return end
    local waiting = run.waiting
    if not (CursorHasItem() or (waiting and (Locked(waiting[1]) or Locked(waiting[2])))) then
        local item = GearSetBank.Plan(run.setID, run.toBank)[1]
        if not item then return Finish() end
        local to = GearSetBank.Free(run.toBank)[1]
        if not to then return Finish("no free slot in " .. Side(run.toBank) .. " takes gear") end
        -- Locked, or the location not caught up with a move yet: try next step.
        if not Locked(item) and Holds(item) then
            Pickup(item)
            if CursorHasItem() then
                C_Container.PickupContainerItem(to.bag, to.slot)
                if CursorHasItem() then
                    ClearCursor() -- it didn't go in: back to the slot it came from, never dropped
                    return Finish("an item could not be put in " .. Side(run.toBank))
                end
                run.moved = run.moved + 1
                run.waiting = { item, to }
                run.since = GetTime()
                return
            end
        end
    end
    if GetTime() - run.since > TIMEOUT then
        Finish(CursorHasItem() and "the cursor is holding an item" or "an item stayed locked")
    end
end

function GearSetBank.Start(setID, toBank)
    local name = C_EquipmentSet.GetEquipmentSetInfo(setID)
    if run or not name or InCombatLockdown() then return end
    run = { setID = setID, name = name, toBank = toBank, moved = 0, since = GetTime() }
    runner:SetScript("OnUpdate", GearSetBank.Step)
end

function GearSetBank.Stop(why)
    if run then Finish(why) end
end

function GearSetBank.Running() return run ~= nil end

function ScarletUI:SetupGearSetBank()
    if self.gearSetBankEvents or not (C_EquipmentSet and C_EquipmentSet.GetItemLocations
        and EquipmentManager_GetLocationData and C_Container) then
        return
    end
    local holder
    local function SelectedSet()
        local pane = PaperDollFrame.EquipmentManagerPane
        local setID = pane.selectedSetID
        local name = setID and C_EquipmentSet.GetEquipmentSetInfo(setID)
        if name then return setID, name end
    end

    local function ShowTooltip(button)
        GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
        GameTooltip:SetText(button.toBank and "Gear Set to Bank" or "Gear Set to Bags")
        local setID, name = SelectedSet()
        if not setID then
            GameTooltip:AddLine("Select a gear set first.", 1, 1, 1, true)
        else
            local items = GearSetBank.Plan(setID, button.toBank)
            local from, to = Side(not button.toBank), Side(button.toBank)
            if #items == 0 then
                GameTooltip:AddLine("No items of " .. name .. " are in " .. from .. ".", 1, 1, 1, true)
            else
                GameTooltip:AddLine("Moves the " .. Items(#items) .. " of " .. name .. " in " .. from .. " to " .. to
                    .. ". Worn items stay on.", 1, 1, 1, true)
                local free = #GearSetBank.Free(button.toBank)
                if free < #items then
                    GameTooltip:AddLine("Only " .. free .. " fit, the free slots in " .. to .. " that take gear.",
                        1, 0.3, 0.3, true)
                end
            end
        end
        if InCombatLockdown() then GameTooltip:AddLine("Not in combat.", 1, 0.3, 0.3, true) end
        GameTooltip:Show()
    end

    local function MakeButtons()
        local pane = PaperDollFrame and PaperDollFrame.EquipmentManagerPane
        if not pane then return end
        holder = CreateFrame("Frame", nil, pane)
        -- Above the list's rows, which sit a few levels under the pane.
        holder:SetFrameLevel(pane:GetFrameLevel() + 10)
        local template, width, height = "UIPanelButtonTemplate", 87, 22
        if pane.NewSet then
            template, width, height = "SharedButtonSmallTemplate", 99, 28
            holder:SetPoint("BOTTOM", pane.NewSet, "TOP")
        else
            holder:SetPoint("BOTTOMLEFT", pane.ScrollBox, "BOTTOMLEFT", 0, 2)
        end
        holder:SetSize(width * 2 + (pane.NewSet and 1 or 0), height)
        local buttons = {}
        for i, toBank in ipairs({ false, true }) do
            local button = CreateFrame("Button", nil, holder, template)
            button.toBank = toBank
            button:SetSize(width, height)
            button:SetText(toBank and "To Bank" or "To Bags")
            button:SetPoint(i == 1 and "LEFT" or "RIGHT")
            if button.SetMotionScriptsWhileDisabled then button:SetMotionScriptsWhileDisabled(true) end
            button:SetScript("OnClick", function(self)
                local setID = SelectedSet()
                if setID then GearSetBank.Start(setID, self.toBank) end
            end)
            button:SetScript("OnEnter", ShowTooltip)
            button:SetScript("OnLeave", function() GameTooltip:Hide() end)
            buttons[i] = button
        end
        -- Enabled when a set is selected with items to move, out of combat and
        -- with no move running. ponytail: polls 5 times a second while the
        -- pane and bank are open; the pane's selection has no event.
        local elapsed = 1
        holder:SetScript("OnUpdate", function(_, delta)
            elapsed = elapsed + delta
            if elapsed < 0.2 then return end
            elapsed = 0
            local setID = SelectedSet()
            for _, button in ipairs(buttons) do
                button:SetEnabled(setID ~= nil and not run and not InCombatLockdown()
                    and #GearSetBank.Plan(setID, button.toBank) > 0)
            end
        end)
        self.gearSetBankButtons = buttons
        return holder
    end

    local events = CreateFrame("Frame")
    self.gearSetBankEvents = events
    events:SetScript("OnEvent", function(_, event)
        if event == "BANKFRAME_OPENED" then
            -- Not at a Warband-only banker (Retail), where the character bank can't be seen.
            if ScarletUI.BankCache.Containers() and (holder or MakeButtons()) then holder:Show() end
        elseif event == "BANKFRAME_CLOSED" then
            if holder then holder:Hide() end
            GearSetBank.Stop("the bank closed")
        else
            GearSetBank.Stop("combat started")
        end
    end)
    events:RegisterEvent("BANKFRAME_OPENED")
    events:RegisterEvent("BANKFRAME_CLOSED")
    events:RegisterEvent("PLAYER_REGEN_DISABLED")
end

-- Gear set bank transfer, on clients with the Equipment Manager (Mists,
-- Forever, Retail). While the bank is open, each set's row in the character
-- window's gear set pane carries two small buttons: To Bags takes every item of
-- that set that sits in the bank (main bank, bank bags or bank tabs) to the
-- bags, To Bank puts every item of it that sits in the bags into the bank.
-- Worn items stay worn.
-- Where an item is comes from C_EquipmentSet.GetItemLocations, unpacked by
-- Blizzard's EquipmentManager_GetLocationData, never a search by name. Items
-- only go into empty slots of plain bags (bag family 0), one move at a time:
-- each move waits for the cursor to be empty and both slots to be unlocked, so
-- a slow server never has two in flight. Nothing is swapped, dropped or
-- deleted; when the other side is full the rest stays put and chat says how
-- many. Moving is off in combat.
-- The rows: on all three clients the list is a WowScrollBoxList of pooled
-- GearSetButtonTemplate rows, each with its set in row.setID and the equipped
-- tick in row.Check (Forever: Camelot/PaperDollFrame.xml; Mists: Cata's;
-- Retail: Mainline's). Nothing of Blizzard's is hooked or written: our buttons
-- are our own frames parented to the rows (so the scroll box clips them and
-- they hide with a released row) and anchored left of the tick, raised a
-- little so Blizzard's hover-only Edit and Delete buttons under the tick stay
-- clear. A frame of ours on the pane walks the rows with the scroll box's
-- public ForEachFrame every frame while the pane and bank are open, so a row
-- reused for another set, a new, renamed or deleted set, carries the right
-- buttons; a click reads the row's setID at that moment.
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
    -- The destination's icon: a bag (the backpack's portrait), and gold coins for the bank.
    local ICONS = { [false] = "Interface\\Icons\\INV_Misc_Bag_08", [true] = "Interface\\Icons\\INV_Misc_Coin_02" }
    local SIZE = 16
    local holder
    local rowButtons = {} -- Blizzard's row frame -> our pair { toBags, toBank, setID = shown set }

    -- The set of the row a button sits on, read now.
    local function SetOf(button)
        local setID = button:GetParent().setID
        if setID == nil or IsSecret(setID) then return end
        local name = C_EquipmentSet.GetEquipmentSetInfo(setID)
        if name then return setID, name end
    end

    local function Usable(button, setID)
        return not run and not InCombatLockdown() and #GearSetBank.Plan(setID, button.toBank) > 0
    end

    local function Paint(button, on)
        button:SetEnabled(on)
        button.icon:SetDesaturated(not on)
        button.icon:SetAlpha(on and 1 or 0.4)
    end

    local function ShowTooltip(button)
        local setID, name = SetOf(button)
        if not setID then return end
        local from, to = Side(not button.toBank), Side(button.toBank)
        GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
        GameTooltip:SetText(name .. (button.toBank and ": To Bank" or ": To Bags"))
        local items = GearSetBank.Plan(setID, button.toBank)
        if #items == 0 then
            GameTooltip:AddLine("Nothing to move: no items of " .. name .. " are in " .. from .. ".", 1, 1, 1, true)
        else
            GameTooltip:AddLine("Moves the " .. Items(#items) .. " of " .. name .. " in " .. from .. " to " .. to
                .. ". Worn items stay on.", 1, 1, 1, true)
            local free = #GearSetBank.Free(button.toBank)
            if free < #items then
                GameTooltip:AddLine("Only " .. free .. " fit, the free slots in " .. to .. " that take gear.",
                    1, 0.3, 0.3, true)
            end
        end
        if run then GameTooltip:AddLine("Wait for the move in progress to finish.", 1, 0.3, 0.3, true) end
        if InCombatLockdown() then GameTooltip:AddLine("Not in combat.", 1, 0.3, 0.3, true) end
        GameTooltip:Show()
    end

    local function MakePair(row)
        local pair = {}
        for i, toBank in ipairs({ false, true }) do
            local button = CreateFrame("Button", nil, row)
            button.toBank = toBank
            button:SetSize(SIZE, SIZE)
            button.icon = button:CreateTexture(nil, "ARTWORK")
            button.icon:SetAllPoints()
            button.icon:SetTexture(ICONS[toBank])
            button.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            button:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
            if button.SetMotionScriptsWhileDisabled then button:SetMotionScriptsWhileDisabled(true) end
            button:SetScript("OnClick", function(self)
                local setID = SetOf(self)
                if setID then GearSetBank.Start(setID, self.toBank) end
                ShowTooltip(self)
            end)
            button:SetScript("OnEnter", ShowTooltip)
            button:SetScript("OnLeave", function() GameTooltip:Hide() end)
            button:Hide()
            pair[i] = button
        end
        pair[2]:SetPoint("RIGHT", row.Check, "LEFT", -2, 5)
        pair[1]:SetPoint("RIGHT", pair[2], "LEFT", -2, 0)
        rowButtons[row] = pair
        return pair
    end

    -- Binds a row's pair to the row's set; counts (enabled or dimmed) are
    -- read again 5 times a second, or at once when the row's set changed.
    local recount
    local function Bind(row)
        local pair = rowButtons[row] or MakePair(row)
        local setID = SetOf(pair[1])
        local changed = pair.setID ~= setID
        pair.setID = setID
        for _, button in ipairs(pair) do
            button:SetShown(setID ~= nil)
            if setID and (changed or recount) then Paint(button, Usable(button, setID)) end
        end
    end

    local function MakeHolder()
        local pane = PaperDollFrame and PaperDollFrame.EquipmentManagerPane
        local box = pane and pane.ScrollBox
        if not (box and box.ForEachFrame) then return end
        holder = CreateFrame("Frame", nil, pane)
        local elapsed = 1
        holder:SetScript("OnUpdate", function(_, delta)
            elapsed = elapsed + delta
            recount = elapsed >= 0.2
            if recount then elapsed = 0 end
            box:ForEachFrame(Bind)
        end)
        holder:SetScript("OnHide", function()
            for _, pair in pairs(rowButtons) do
                pair.setID = nil
                for _, button in ipairs(pair) do button:Hide() end
            end
        end)
        self.gearSetBankRows = rowButtons
        return holder
    end

    local events = CreateFrame("Frame")
    self.gearSetBankEvents = events
    events:SetScript("OnEvent", function(_, event)
        if event == "BANKFRAME_OPENED" then
            -- Not at a Warband-only banker (Retail), where the character bank can't be seen.
            if ScarletUI.BankCache.Containers() and (holder or MakeHolder()) then holder:Show() end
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

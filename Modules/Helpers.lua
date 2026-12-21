function ScarletUI:IsAddOnLoaded(name)
    if C_AddOns and C_AddOns.IsAddOnLoaded then
        return C_AddOns.IsAddOnLoaded(name)
    elseif IsAddOnLoaded then
        return IsAddOnLoaded(name)
    end
    return false
end

function ScarletUI:InCombat()
    return InCombatLockdown() or self.inCombat
end

-- A change that needs a reload: the settings window's Reload Now bar while
-- the window is open (SettingsFrame.lua), else a popup.
function ScarletUI:ShowReloadDialog()
    if self.ShowReloadBar and self:ShowReloadBar() then return end
    StaticPopup_Show('SCARLET_UI_RELOAD_DIALOG')
end

local cachedVersionText, cachedInterfaceVersion

function ScarletUI:GetWoWVersion()
    if cachedVersionText then
        return cachedVersionText, cachedInterfaceVersion
    end

    local _, _, _, interfaceVersion = GetBuildInfo()
    interfaceVersion = tonumber(interfaceVersion)

    local versionText
    if interfaceVersion >= 110000 then
        versionText = "RETAIL"
    elseif interfaceVersion >= 100000 then
        versionText = "DF"
    elseif interfaceVersion >= 90000 then
        versionText = "SL"
    elseif interfaceVersion >= 80000 then
        versionText = "BFA"
    elseif interfaceVersion >= 70000 then
        versionText = "LEGION"
    elseif interfaceVersion >= 60000 then
        versionText = "WOD"
    elseif interfaceVersion >= 50000 then
        versionText = "MOP"
    elseif interfaceVersion >= 40000 then
        versionText = "CATA"
    elseif interfaceVersion >= 30000 then
        versionText = "WOTLK"
    elseif interfaceVersion >= 20000 then
        versionText = "TBC"
    elseif interfaceVersion >= 16000 then
        versionText = "FOREVER"
    elseif interfaceVersion >= 10000 then
        versionText = "VANILLA"
    else
        versionText = "UNKNOWN"
        self:Print("Unable to determine what version of WoW this is: " .. interfaceVersion)
    end

    cachedVersionText = versionText
    cachedInterfaceVersion = interfaceVersion
    return versionText, interfaceVersion
end

function ScarletUI:SettingDisabled(moduleEnabled, ignoreCombat)
    if self:InCombat() and not ignoreCombat then
        return true
    else
        return not moduleEnabled
    end
end

function ScarletUI:FixChatBug()
    -- Classic FCF code errors on a nil oldAlpha; Mainline code defaults it.
    -- Writing it from addon code taints the chat frame, so only fill a gap.
    if self.retail then return end
    for i = 1, NUM_CHAT_WINDOWS do
        local cf = _G['ChatFrame'..i]
        if not cf.oldAlpha then
            cf.oldAlpha = 0 -- Fix 'max-bug' in FCF.lua
        end
    end
end

function ScarletUI:MergeTables(t1, t2)
    for k, v in pairs(t2) do
        if type(v) == "table" and type(t1[k]) == "table" then
            self:MergeTables(t1[k], v)
        else
            t1[k] = v
        end
    end

    return t1
end

function ScarletUI:DumpTable(table, indent)
    indent = indent or ""
    local isEmpty = true

    for key, value in pairs(table) do
        isEmpty = false
        if type(value) == "table" then
            print(indent .. tostring(key) .. " = {")
            self:DumpTable(value, indent .. "    ")
            print(indent .. "}")
        else
            print(indent .. tostring(key) .. " = " .. tostring(value))
        end
    end

    if isEmpty then
        print(indent .. "{}")
    end
end

function ScarletUI:ArrayHasValue(array, value)
    for _, v in ipairs(array) do
        if tostring(v) == tostring(value) then
            return true
        end
    end

    return false
end

-- A button drawn as a Blizzard item slot; `texture` holds the icon.
function ScarletUI:CreateIconButton(parent, size, name, template)
    local icon = CreateFrame("Button", name, parent, template)
    icon:SetSize(size, size)
    icon.texture = icon:CreateTexture(nil, "ARTWORK")
    icon.texture:SetAllPoints()
    -- The item slot border, sized as ItemButtonTemplate has it (64 on a 37 slot).
    icon:SetNormalTexture("Interface\\Buttons\\UI-Quickslot2")
    local border = icon:GetNormalTexture()
    border:ClearAllPoints()
    border:SetPoint("CENTER", 0, -1)
    border:SetSize(size * 64 / 37, size * 64 / 37)
    icon:SetPushedTexture("Interface\\Buttons\\UI-Quickslot-Depress")
    icon:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    icon:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return icon
end

function ScarletUI:ConvertToPascalCase(string)
    if string == nil then
        return ""
    end

    return string:gsub("(%w)(%w*)", function(first, rest)
        return first:upper()..rest
    end)
end

-- Auction prices: the one place that knows the price source, Auctionator.
-- Without it the Auction Prices features stay off; if it loads later in the
-- session (load on demand), its ADDON_LOADED sets them up (Modules/Tooltips.lua).
local PRICE_CALLER = "ScarletUI"

local function AuctionatorAPI()
    return Auctionator and Auctionator.API and Auctionator.API.v1
end

function ScarletUI:HasPriceSource()
    return AuctionatorAPI() and true or false
end

-- An item's auction price in copper per unit and its age in whole days (nil
-- when unknown), or nil.
function ScarletUI:AuctionPrice(itemID)
    if not itemID then return nil end
    local auctionator = AuctionatorAPI()
    local price = auctionator and auctionator.GetAuctionPriceByItemID(PRICE_CALLER, itemID)
    if price then
        return price, auctionator.GetAuctionAgeByItemID(PRICE_CALLER, itemID)
    end
end

-- A merchant's price for one, which Auctionator caches when you open a merchant, or nil.
function ScarletUI:VendorPrice(itemID)
    local auctionator = AuctionatorAPI()
    return itemID and auctionator and auctionator.GetVendorPriceByItemID(PRICE_CALLER, itemID) or nil
end

-- Whether Auctionator's shopping lists (account-wide) can be written to.
function ScarletUI:CanMakeShoppingList()
    local auctionator = AuctionatorAPI()
    return auctionator and auctionator.CreateShoppingList and auctionator.ConvertToSearchString and true or false
end

-- Makes Auctionator shopping list `name`, replacing one of that name, from
-- items { name, quantity, maxPrice (copper per unit, or nil) }, each an exact search.
function ScarletUI:MakeShoppingList(name, items)
    local auctionator = AuctionatorAPI()
    local searches = {}
    for i, item in ipairs(items) do
        searches[i] = auctionator.ConvertToSearchString(PRICE_CALLER, { searchString = item.name, isExact = true,
            quantity = item.quantity, maxPrice = item.maxPrice })
    end
    auctionator.CreateShoppingList(PRICE_CALLER, name, searches)
end

-- What buying one costs: a merchant's price first, as Auctionator does, else the auction price.
function ScarletUI:BuyPrice(itemID)
    return self:VendorPrice(itemID) or (self:AuctionPrice(itemID))
end

-- Item IDs by name. The client only resolves names of items it has cached, so
-- names are also indexed from the item IDs in Auctionator's price database (an
-- internal table, hence the guards). Names the client has not loaded yet are
-- requested and picked up by a later pass.
-- A pass goes over the whole price database the first time (tens of thousands
-- of IDs), then only over IDs still unnamed. It runs INDEX_BUDGET ms per frame
-- and carries on in the next, so it never takes a whole frame; onDone runs when
-- the pass ends.
local itemIDByName, unnamed = {}, nil
local INDEX_BUDGET = 2 -- milliseconds per frame
local cursor, waiting = nil, {} -- the pass's next index into unnamed, and its onDone callbacks

-- Works through the pass for up to `budget` ms (nil: to the end). Returns true when it ends.
function ScarletUI:IndexPriceItemNamesStep(budget)
    local GetName = C_Item and C_Item.GetItemNameByID or GetItemInfo
    local database = Auctionator and Auctionator.Database and Auctionator.Database.db
    if not unnamed and type(database) == "table" then
        unnamed = {}
        for key in pairs(database) do
            unnamed[#unnamed + 1] = tonumber(key) -- other keys (pets, item levels) are not plain IDs
        end
    end
    cursor = cursor or (unnamed and #unnamed or 0)
    local stop = budget and debugprofilestop() + budget
    -- Downwards, so swapping the last ID into a found one's place only moves an ID already tried.
    while cursor > 0 do
        local found = GetName(unnamed[cursor])
        if found then
            itemIDByName[found] = unnamed[cursor]
            unnamed[cursor] = unnamed[#unnamed]
            unnamed[#unnamed] = nil
        end
        cursor = cursor - 1
        if stop and cursor % 200 == 0 and debugprofilestop() >= stop then return false end
    end
    cursor = nil
    return true
end

local function Finish()
    local done = waiting
    waiting = {}
    -- One failing callback reports its error and the others still run.
    for _, fn in ipairs(done) do xpcall(fn, geterrorhandler()) end
end

local function Continue()
    if not cursor then return end -- a call with `now` finished the pass
    if not ScarletUI:IndexPriceItemNamesStep(INDEX_BUDGET) then
        C_Timer.After(0, Continue)
        return
    end
    Finish()
end

-- Starts a pass, or joins the one under way. True when the pass ended within
-- this call; otherwise onDone (if given) runs when it ends, in a later frame.
-- With `now` the pass runs to its end in this call, as the index always did:
-- for a tooltip that needs a name before it shows.
function ScarletUI:IndexPriceItemNames(onDone, now)
    local running = cursor ~= nil
    if now then
        if onDone then waiting[#waiting + 1] = onDone end
        self:IndexPriceItemNamesStep(nil)
        Finish()
        return true
    end
    if not running and self:IndexPriceItemNamesStep(INDEX_BUDGET) then return true end
    if onDone then waiting[#waiting + 1] = onDone end
    if not running then C_Timer.After(0, Continue) end
    return false
end

-- An item's ID by its name from the index above, else from the client's cache.
function ScarletUI:PriceItemID(name)
    if not itemIDByName[name] then
        local GetInfo = C_Item and C_Item.GetItemInfo or GetItemInfo
        local link = select(2, GetInfo(name))
        itemIDByName[name] = type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
    end
    return itemIDByName[name]
end

-- Work spread over frames: Spread runs fn in a coroutine for SPREAD_MS this
-- frame (the first slice at once) and carries on in the next frames, each
-- slice timed under `name` (/sui perf). ScarletUI.Pause() in fn's loops yields
-- once the frame's time is up; ScarletUI.Pause(ms) also when a step expected
-- to take ms would run past it, unless nothing has run yet this slice (a
-- step longer than a slice gets one of its own). Outside a slice it does
-- nothing. onDone runs
-- when fn ends, after an error too (which goes to the error handler).
-- Used by the character snapshot (BankCache.lua) and the item level refresh
-- (ItemLevel.lua); Craft Profit keeps its own jobs.
ScarletUI.SPREAD_MS = 3
local sliceStart, sliceEnd -- while a slice runs: when it started, and the debugprofilestop() time to pause at
local function Now() return debugprofilestop and debugprofilestop() or 0 end
function ScarletUI.Pause(ms)
    if not sliceEnd then return end
    local now = Now()
    if now >= sliceEnd or ms and now > sliceStart and now + ms > sliceEnd then coroutine.yield() end
end

function ScarletUI:Spread(name, fn, onDone)
    local job, Slice = coroutine.create(fn), nil
    Slice = self:Timed(name, function()
        local outerStart, outerEnd = sliceStart, sliceEnd
        sliceStart = Now()
        sliceEnd = sliceStart + ScarletUI.SPREAD_MS
        local ok, err = coroutine.resume(job)
        sliceStart, sliceEnd = outerStart, outerEnd
        if ok and coroutine.status(job) ~= "dead" then
            C_Timer.After(0, Slice)
            return
        end
        if not ok then geterrorhandler()(debug.traceback(job, err)) end
        if onDone then onDone() end
    end)
    Slice()
end

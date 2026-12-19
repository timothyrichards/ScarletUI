-- Appends the percent of maximum mana to a spell tooltip's cost line, e.g.
-- "105 Mana (8%)", colors the word Mana, and adds healing per mana. Post-hooks
-- only edit GameTooltip text; no Blizzard function or secure frame is replaced,
-- so they add no action taint.
local GetSpellPowerCost = C_Spell and C_Spell.GetSpellPowerCost or GetSpellPowerCost
local IsSecret = issecretvalue or function() return false end
local MANA_TYPE = Enum and Enum.PowerType and Enum.PowerType.Mana or 0
local MANA_COLOR = "|cff40a0ff" -- lighter than PowerBarColor's pure blue, readable on tooltips
local GetSpellDescription = C_Spell and C_Spell.GetSpellDescription or GetSpellDescription

-- Heal or absorb amount parsed from an English description: the average of the
-- first "X to Y" after the word heal (or "X to Y healing", as Holy Shock puts
-- it) plus a "N ... over T" heal over time, else "absorbing N".
-- ponytail: English only and misses fixed single-value heals; no API exposes
-- heal amounts.
local function HealAmount(description)
    local text = description and not IsSecret(description) and description:gsub("(%d),(%d%d%d)", "%1%2")
    if not text then
        return
    end
    local healText = text:match("[Hh]eal.*") or ""
    local low, high = text:match("(%d+) to (%d+) healing")
    if not low then
        low, high = healText:match("(%d+) to (%d+)")
    end
    local overTime = healText:match("(%d+)%D-over %d")
    if low or overTime then
        return (low and (low + high) / 2 or 0) + (overTime or 0), "healing"
    end
    local absorb = text:match("[Aa]bsorb%a* (%d+)") or text:match("[Aa]bsorb%a* up to (%d+)")
    if absorb then
        return tonumber(absorb), "absorb"
    end
end

-- While a spell is on cooldown every line is a secret value that addons
-- cannot read; those tooltips are left untouched.
local function FindCostLine(tooltip, amount)
    for i = 2, tooltip:NumLines() do
        local text = _G["GameTooltipTextLeft" .. i]:GetText()
        if not IsSecret(text) and text and text:find(amount, 1, true) and text:find(MANA, 1, true) then
            if text:find(MANA_COLOR, 1, true) then
                return -- already decorated
            end
            local right = _G["GameTooltipTextRight" .. i]
            local rightText = right:IsShown() and right:GetText()
            if IsSecret(rightText) or rightText == "" then
                rightText = nil
            end
            return i, text, rightText
        end
    end
end

-- Max mana can be a secret value in combat; the last readable one stands in.
-- ponytail: a max mana change mid-combat (level up, buff) shows a stale percent
-- until combat ends.
local lastMaxMana
local function MaxMana()
    local maxMana = UnitPowerMax("player", MANA_TYPE)
    if IsSecret(maxMana) then
        return lastMaxMana
    end
    lastMaxMana = maxMana
    return maxMana
end

local function AddManaPercent(tooltip, spellID)
    if tooltip ~= GameTooltip or IsSecret(spellID) or not spellID or not ScarletUI.db.global.spellCostPercent
        or tooltip:IsForbidden() then
        return
    end
    local costs = GetSpellPowerCost and GetSpellPowerCost(spellID)
    local maxMana = MaxMana()
    if not costs or not maxMana or maxMana <= 0 then
        return
    end

    for _, cost in ipairs(costs) do
        if cost.type == MANA_TYPE and not IsSecret(cost.cost) and cost.cost > 0 then
            local amount = BreakUpLargeNumbers and BreakUpLargeNumbers(cost.cost) or tostring(cost.cost)
            local i, text, rightText = FindCostLine(tooltip, amount)
            if not i then
                return
            end
            local manaStart, manaEnd = text:find(MANA, 1, true)
            text = text:sub(1, manaStart - 1) .. MANA_COLOR .. MANA .. "|r" .. text:sub(manaEnd + 1)
                .. " (" .. math.floor(cost.cost / maxMana * 100 + 0.5) .. "%)"
            -- The description includes spell power scaling, matching the tooltip.
            local heal, kind
            if GetLocale():sub(1, 2) == "en" and GetSpellDescription then
                heal, kind = HealAmount(GetSpellDescription(spellID))
            end
            if heal then
                -- Tooltips only append lines, so add a second row to the cost line.
                text = text .. "\n" .. MANA_COLOR
                    .. string.format("%.2f %s per mana", heal / cost.cost, kind) .. "|r"
                -- Pad the range text to two rows so it stays level with the cost.
                if rightText then
                    _G["GameTooltipTextRight" .. i]:SetText(rightText .. "\n ")
                end
            end
            -- Blizzard shows (and resizes) the tooltip after post-calls run.
            _G["GameTooltipTextLeft" .. i]:SetText(text)
            return
        end
    end
end

-- Supply crates (Waylaid Crate) list the bundles that fill them as "- 20 Vision
-- Dust" rows. Each row gets its total cost (ScarletUI:BuyPrice, vendor price
-- first) and the cheapest row turns green. Names map to item IDs through
-- ScarletUI:PriceItemID; a name not indexed yet starts (or joins) an index
-- pass that runs a few ms in the hover and the rest in later frames, and the
-- rows are drawn when it ends (IndexMissing). A name the client has not loaded
-- yet is picked up on a later hover.
--
-- Hover cost: the price results (crate row costs, a writ's item and price) are
-- cached per item and reused until the prices can have changed: the auction
-- house or a merchant closes (scans and vendor prices), Auctionator reports a
-- database update, a price source loads, or the day turns. Settings and colors
-- are read on every hover, so changing them shows at once.
local GetItemInfo = C_Item and C_Item.GetItemInfo or GetItemInfo -- no global on Mainline
local CHEAPEST_COLOR = "|cff20ff20"
local priceCache, cacheDay = {}, nil

local function ClearPriceCache()
    priceCache = {}
end
ScarletUI.ClearItemPriceCache = ClearPriceCache

-- The cache for this hover, emptied first if the day turned or a price source
-- came or went.
local cacheAuctionator, cacheBooty
local function PriceCache()
    local day = GetServerTime and math.floor(GetServerTime() / 86400)
    local auctionator = Auctionator and Auctionator.API and Auctionator.API.v1
    local booty = BootyBayBrokerAPI
    if day ~= cacheDay or auctionator ~= cacheAuctionator or booty ~= cacheBooty then
        cacheDay, cacheAuctionator, cacheBooty, priceCache = day, auctionator, booty, {}
    end
    return priceCache
end

-- Names a finished index pass did not find; until then a name is pending.
local unfound = {}

-- Looks the names up again after a pass; true if one of them turned up.
local function Settle(missing)
    local found = false
    for _, name in ipairs(missing) do
        local itemID = ScarletUI:PriceItemID(name)
        unfound[name] = not itemID or nil
        found = found or itemID ~= nil
    end
    return found
end

-- Names not indexed yet. True when the lines can be drawn now: the pass ended
-- in this call, or every missing name was already missed by a finished pass
-- (drawn without it, as the whole pass in the hover always did). Otherwise the
-- caller draws nothing yet: one index step runs now, the pass ends in later
-- frames, and the tooltip is then redrawn if it still shows the item, so a
-- row is never priced or highlighted from a partial index. A tooltip that
-- cannot redraw (no RefreshData: OnTooltipSetItem clients) runs the whole
-- pass here instead, as before.
-- Blizzard redraws a tooltip several times a hover; each asks again while the
-- pass runs, and only the first waits for it, so its end redraws once.
local waiting = {} -- item and names -> true while a pass will redraw for them
local function IndexMissing(tooltip, itemID, missing)
    if not tooltip.RefreshData then
        ScarletUI:IndexPriceItemNames(nil, true)
        return true
    end
    local pending = false
    for _, name in ipairs(missing) do
        pending = pending or not unfound[name]
    end
    local key = tostring(itemID) .. "\n" .. table.concat(missing, "\n")
    if waiting[key] then
        return not pending -- the pass is still running
    end
    waiting[key] = true
    local ended = ScarletUI:IndexPriceItemNames(function()
        waiting[key] = nil
        -- A redraw only when it changes something, so redraws cannot loop.
        if not (Settle(missing) or pending) or not tooltip:IsShown() or not tooltip.GetItem then
            return
        end
        if select(3, tooltip:GetItem()) == itemID then
            tooltip:RefreshData()
        end
    end)
    if ended then
        waiting[key] = nil
        Settle(missing)
    end
    return ended or not pending
end

-- The crate's bundle rows and their costs: { rows = { [row] = copper }, cheapest = copper },
-- false for a tooltip with no priced rows, nil when it is already decorated.
-- complete is false while a row's name is still unknown.
local function ReadCrateCosts(tooltip, itemID)
    local bundles, missing = {}, {}
    for i = 2, tooltip:NumLines() do
        local text = _G["GameTooltipTextLeft" .. i]:GetText()
        if text and not IsSecret(text) then
            if text:find(CHEAPEST_COLOR, 1, true) then
                return nil -- already decorated
            end
            for row in text:gmatch("[^\r\n]+") do
                local count, name = row:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):match("^%- (%d+) (.-)%s*$")
                if name then
                    bundles[row] = { count = count, name = name, itemID = ScarletUI:PriceItemID(name) }
                    if not bundles[row].itemID then
                        missing[#missing + 1] = name
                    end
                end
            end
        end
    end
    if #missing > 0 then
        if not IndexMissing(tooltip, itemID, missing) then
            return false, false -- drawn when the pass ends
        end
        for _, bundle in pairs(bundles) do
            bundle.itemID = bundle.itemID or ScarletUI:PriceItemID(bundle.name)
        end
    end
    local rows, cheapest, complete = {}, nil, true
    for row, bundle in pairs(bundles) do
        complete = complete and bundle.itemID ~= nil
        local price = ScarletUI:BuyPrice(bundle.itemID)
        if price then
            rows[row] = price * bundle.count
            cheapest = math.min(cheapest or rows[row], rows[row])
        end
    end
    return cheapest and { rows = rows, cheapest = cheapest } or false, complete
end

local function AddCrateCosts(tooltip, itemID)
    if tooltip ~= GameTooltip or not ScarletUI.db.global.crateFillCosts or tooltip:IsForbidden() then
        return
    end
    -- The line count is in the key so a tooltip drawn before its item loaded
    -- (fewer lines) is not taken for the whole one.
    local lines = tooltip:NumLines()
    local key = itemID and itemID .. ":" .. lines
    local cache = PriceCache()
    local costs = key and cache[key]
    if costs == nil then
        local complete
        costs, complete = ReadCrateCosts(tooltip, itemID)
        if costs == nil then
            return -- already decorated
        end
        if key and complete then
            cache[key] = costs
        end
    end
    if not costs then
        return
    end
    -- Decorated texts are kept per original text, so the same item shown again
    -- (Blizzard redraws a tooltip several times per hover) only swaps them in.
    local texts = {}
    for i = 2, lines do
        local text = _G["GameTooltipTextLeft" .. i]:GetText()
        if text and not IsSecret(text) then
            if text:find(CHEAPEST_COLOR, 1, true) then
                return -- already decorated
            end
            texts[i] = text
        end
    end
    costs.texts = costs.texts or {}
    for i, text in pairs(texts) do
        local decorated = costs.texts[text]
        if not decorated then
            decorated = text:gsub("[^\r\n]+", function(row)
                local cost = costs.rows[row]
                if cost then
                    return (cost == costs.cheapest and CHEAPEST_COLOR .. row .. "|r" or row)
                        .. "\n    |cffffffff" .. GetMoneyString(cost, true) .. "|r"
                end
            end)
            costs.texts[text] = decorated
        end
        _G["GameTooltipTextLeft" .. i]:SetText(decorated)
    end
    return true
end

-- Craftsman's Writs (Forever): the reputation a writ gives, what its requested
-- items cost now, to compare writs. The requested items come from
-- Modules/Writs.lua.
local WRIT_FACTIONS = { Alliance = "Azeroth Commerce Authority", Horde = "Durotar Supply and Logistics" }
local HUMAN_RACE_ID = 1

local function AddWritInfo(tooltip, itemID)
    local writ = itemID and ScarletUI.WRITS[itemID]
    if not writ or tooltip ~= GameTooltip or not ScarletUI.db.global.writInfo or tooltip:IsForbidden() then
        return
    end
    local name, count = writ[2], writ[3] or 1
    -- The requested item's ID and price, cached per writ once the name is known.
    -- While the index pass that may find the name runs, the writ adds nothing
    -- yet (it is redrawn when the pass ends), so "No price" is never shown early.
    local cache = PriceCache()
    local priced = cache[itemID]
    if not priced then
        local wanted = ScarletUI:PriceItemID(name)
        if not wanted then
            if not IndexMissing(tooltip, itemID, { name }) then
                return
            end
            wanted = ScarletUI:PriceItemID(name)
        end
        priced = { itemID = wanted, price = ScarletUI:BuyPrice(wanted) }
        if wanted then
            cache[itemID] = priced
        end
    end
    local reputation = ScarletUI.WRIT_REPUTATION[writ[1]]
    -- ponytail: Human Diplomacy (+10%) assumed to apply to writs and round down,
    -- unchecked in game; Forever's Diplomat legacy talent is not counted.
    if select(3, UnitRace("player")) == HUMAN_RACE_ID then
        reputation = math.floor(reputation * 1.1)
    end
    -- Blizzard's reputation-gain chat color; light blue if the client lacks it.
    local rep = ChatTypeInfo and ChatTypeInfo.COMBAT_FACTION_CHANGE or { r = 0.5, g = 0.5, b = 1 }
    tooltip:AddDoubleLine(WRIT_FACTIONS[UnitFactionGroup("player")] or "Reputation", "+" .. reputation,
        rep.r, rep.g, rep.b, rep.r, rep.g, rep.b)
    local itemID, price = priced.itemID, priced.price
    -- Quality color once the item is cached; white until a later hover finds it, as with names.
    local quality = itemID and select(3, GetItemInfo(itemID))
    local color = quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality] or { r = 1, g = 1, b = 1 }
    tooltip:AddDoubleLine((count > 1 and count .. " " or "") .. name,
        price and GetMoneyString(price * count, true) or "No price", color.r, color.g, color.b, 1, 1, 1)
    return true
end

-- Off without a price source: no lines at all.
local function AddItemPrices(tooltip, itemID)
    if not ScarletUI:HasPriceSource() then
        return
    end
    local crate = AddCrateCosts(tooltip, itemID)
    return AddWritInfo(tooltip, itemID) or crate
end

function ScarletUI:SetupSpellCostPercent()
    if self.spellCostHooked or not GameTooltip then
        return
    end
    self.spellCostHooked = true
    MaxMana() -- seed the cache in case no spell is hovered before combat
    if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall then
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Spell, function(tooltip, data)
            AddManaPercent(tooltip, data.id)
        end)
        -- Macro tooltips (#showtooltip) carry the shown spell on their first line.
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Macro, function(tooltip, data)
            local first = data.lines and data.lines[1]
            AddManaPercent(tooltip, first and first.tooltipID)
        end)
    else
        GameTooltip:HookScript("OnTooltipSetSpell", function(tooltip)
            AddManaPercent(tooltip, select(2, tooltip:GetSpell()))
            tooltip:Show() -- resize; this older path has no Show after hooks
        end)
    end
    self:SetupItemPriceTooltips()
end

-- Item tooltips get the Auction Prices lines only once a price source is
-- loaded: at login, or on a late source's ADDON_LOADED (below).
function ScarletUI:SetupItemPriceTooltips()
    if self.itemPricesHooked or not GameTooltip or not self:HasPriceSource() then
        return
    end
    self.itemPricesHooked = true
    -- Index the price names in the background (a few ms a frame) before the
    -- first crate or writ tooltip needs them.
    C_Timer.After(10, function() self:IndexPriceItemNames() end)
    -- New prices empty the tooltip cache: the sources scan at the auction
    -- house, Auctionator records vendor prices at a merchant.
    for _, event in ipairs({ "AUCTION_HOUSE_CLOSED", "MERCHANT_SHOW", "MERCHANT_UPDATE", "MERCHANT_CLOSED" }) do
        self:RegisterEventHandler(event, ClearPriceCache)
    end
    local api = Auctionator and Auctionator.API and Auctionator.API.v1
    if api and api.RegisterForDBUpdate then
        api.RegisterForDBUpdate("ScarletUI", ClearPriceCache)
    end
    if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall then
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, self:Timed("item price tooltip",
            function(tooltip, data) AddItemPrices(tooltip, data and data.id) end))
    else
        GameTooltip:HookScript("OnTooltipSetItem", function(tooltip)
            local _, link = tooltip:GetItem()
            if AddItemPrices(tooltip, link and tonumber(link:match("item:(%d+)"))) then
                tooltip:Show()
            end
        end)
    end
end

-- A price source loaded on demand after login turns the Auction Prices
-- features on; before login, OnEnable's own setup finds it.
local PRICE_ADDONS = { Auctionator = true, BootyBayBroker = true }
ScarletUI:RegisterEventHandler("ADDON_LOADED", function(_, name)
    if PRICE_ADDONS[name] and IsLoggedIn() then
        ScarletUI:SetupItemPriceTooltips()
        ScarletUI:SetupCraftProfit()
        LibStub("AceConfigRegistry-3.0"):NotifyChange("ScarletUI")
    end
end)

-- Consumable macros: Scarlet UI keeps four general macros pointed at the best
-- item in the bags, so one button eats or drinks the right thing.
--
--   SUI Food    the best food
--   SUI Water   the best drink
--   SUI Health  the best healthstone or healing potion, never food
--   SUI Mana    the best mana potion or mana gem, never drink
--
-- Best means conjured first, then the most health (or mana) restored, then the
-- highest required level, then the smaller stack. Only items the character's
-- level allows count. Food or drink that does more than restore (Well Fed,
-- a stat buff, a holiday drink's extra) is never used: the Food Buff reminder
-- covers buff food, and the macros only eat and drink to restore.
--
-- No item table: what an item restores is read from its "Use:" tooltip line
-- (the number before the client's word for health or mana, or before "life",
-- the word healthstones use) and conjured from the "Conjured Item" line, so it
-- works the same on every client. Healthstones are also known by item ID, for
-- clients whose healthstone text names neither word. Outgrown's
-- food data was generated from Forever's client tables only, so it is not used.
--
-- Macros are rewritten on bag changes, level-ups and leaving combat. EditMacro
-- and CreateMacro are blocked in combat, so a change waits for combat to end,
-- and a macro whose text is unchanged is never written.
local Macros = {}
ScarletUI.ConsumableMacros = Macros

local ICON = "INV_Misc_QuestionMark" -- #showtooltip replaces it
local CONSUMABLE, FOOD_AND_DRINK = 0, 5
-- Consumable subclasses a restore can come from: generic, potion, food and
-- drink, other. Elixirs, flasks, scrolls, enhancements and bandages never.
local SUBCLASSES = { [0] = true, [1] = true, [5] = true, [8] = true }
local RETRIES, RETRY_DELAY = 5, 1 -- while an item's data is still loading
-- Items whose text names a health or mana amount but which are no safe heal,
-- listed by ID so every client language leaves them out:
--   Demonic and Dark Rune: mana at the cost of health.
--   Dreamless Sleep potions, Potion of Nightmares and Potion of Focus: heal
--   while asleep or channeling, defenseless.
--   Soulstones, every rank: "resurrect with 400 health and 700 mana", and
--   conjured, so they would come first in both macros.
--   Heroic Potion (a temporary health buff) and the Troll's Blood potions
--   ("Regenerate 20 health every 5 sec for 1 hour"): buffs, not heals.
local NEVER = {}
for _, id in ipairs({
    12662, 20520, 12190, 20002, 22836, 40081, 76092,
    5232, 16892, 16893, 16895, 16896, 22116, 36895,
    22837, 3382, 3388, 3826, 20004,
}) do NEVER[id] = true end
-- Healthstones, every rank and Improved Healthstone version: Minor, Lesser,
-- plain, Greater, Major, Master, Demonic and Fel, and the later single
-- Healthstone (5512) and Demonic Healthstone.
local HEALTHSTONES = {}
for _, id in ipairs({
    5512, 19004, 19005, 5511, 19006, 19007, 5509, 19008, 19009, 5510, 19010, 19011,
    9421, 19012, 19013, 22103, 22104, 22105, 36889, 36890, 36891, 36892, 36893, 36894,
    224464,
}) do HEALTHSTONES[id] = true end

-- stat: what the item restores; food: food and drink (true) or everything else
-- (false); none: what the macro says when the bags hold nothing for it.
Macros.MACROS = {
    { name = "SUI Food", stat = "health", food = true, none = "food" },
    { name = "SUI Water", stat = "mana", food = true, none = "drink" },
    { name = "SUI Health", stat = "health", food = false, none = "healthstone or healing potion" },
    { name = "SUI Mana", stat = "mana", food = false, none = "mana potion or mana gem" },
}

-- A number as the client writes it, thousands separators dropped: "150,000"
-- and "150.000" give 150000, "4200." gives 4200.
local function Number(text)
    return tonumber((text:gsub("[,.](%d%d%d)", "%1"):match("^%d+")))
end

-- The restore in a use text: the last number before the first `word`, with
-- thousands separators dropped. "Restores 1050 to 1750 health." gives 1750.
-- Nothing when that word is a price: "... at the cost of 600 to 1000 health"
-- (English only; NEVER covers the known items in every language).
function Macros.Amount(text, word)
    if not (text and word) then return end
    local lower = text:lower()
    local at = lower:find(word:lower(), 1, true)
    if not at then return end
    local before = lower:sub(1, at - 1)
    if before:find("cost of", 1, true) then return end
    local last
    for number in before:gmatch("%d[%d,.]*") do last = number end
    return last and Number(last)
end

-- The health a use text restores: the number before the client's word for
-- health, or before "life" ("Use: Instantly restores 1,440 life." on a
-- healthstone). A healthstone whose text names neither word (another client
-- language) still counts, with its largest number, or 1 when it has none: being
-- conjured puts it first anyway.
function Macros.Health(text, itemID)
    local amount = Macros.Amount(text, HEALTH or "health") or Macros.Amount(text, "life")
    if amount or not HEALTHSTONES[itemID] then return amount or 0 end
    local most = 1
    for number in (text or ""):gmatch("%d[%d,.]*") do most = math.max(most, Number(number) or 0) end
    return most
end

-- Whether a food or drink use text does more than restore `health` and `mana`.
-- A plain line names its restores and at most one duration ("Restores 2148
-- health over 27 sec."), so any other number is an extra effect: "If you spend
-- at least 10 seconds eating ... gain 12 Stamina", "Also increases your Spirit
-- by 25". Counting numbers works in every client language; the English words
-- catch an extra without a number.
local EXTRA = { "well fed", "you will become", "also ", "increase", "gain " }
function Macros.Extra(text, health, mana)
    local rest = {}
    for number in text:gmatch("%d[%d,.]*") do rest[#rest + 1] = Number(number) end
    for _, amount in ipairs({ health or 0, mana or 0 }) do
        for i, n in ipairs(rest) do
            if amount > 0 and n == amount then
                table.remove(rest, i)
                break
            end
        end
    end
    if #rest > 1 then return true end
    local lower = text:lower()
    for _, word in ipairs(EXTRA) do
        if lower:find(word, 1, true) then return true end
    end
    return false
end

-- Best first: conjured, then the restore, then the required level, then the
-- smaller stack (frees a bag slot sooner), then the item ID for a stable pick.
local function Better(stat)
    return function(a, b)
        if a.conjured ~= b.conjured then return a.conjured end
        if a[stat] ~= b[stat] then return a[stat] > b[stat] end
        if a.level ~= b.level then return a.level > b.level end
        if a.count ~= b.count then return a.count < b.count end
        return a.id < b.id
    end
end

-- The best item restoring `stat` (health or mana) among `items`, food and
-- drink only (food true) or everything else (food false); nil if none.
function Macros.Best(items, stat, food)
    local list = {}
    for _, item in ipairs(items) do
        if item.food == food and (item[stat] or 0) > 0 then list[#list + 1] = item end
    end
    table.sort(list, Better(stat))
    return list[1]
end

-- The macro text for one spec, given its picked item (nil if none).
function Macros.Body(spec, item)
    if item then return ("#showtooltip\n/use item:%d"):format(item.id) end
    return ('#showtooltip\n/run print("Scarlet UI: no %s in your bags.")'):format(spec.none)
end

-- The bodies of all four macros for a list of bag items.
function Macros.Bodies(items)
    local bodies = {}
    for _, spec in ipairs(Macros.MACROS) do
        bodies[spec.name] = Macros.Body(spec, Macros.Best(items, spec.stat, spec.food))
    end
    return bodies
end

-- Everything below talks to the game.
local GetItemInfo = C_Item and C_Item.GetItemInfo or GetItemInfo
local GetItemInfoInstant = C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant
local GetItemSpell = C_Item and C_Item.GetItemSpell or GetItemSpell

local function Readable(text)
    return type(text) == "string" and not (issecretvalue and issecretvalue(text)) and text ~= ""
end

local scanTooltip
local function TooltipLines(itemID)
    local lines = {}
    if C_TooltipInfo and C_TooltipInfo.GetItemByID then
        local data = C_TooltipInfo.GetItemByID(itemID)
        for _, line in ipairs(data and data.lines or {}) do
            if Readable(line.leftText) then lines[#lines + 1] = line.leftText end
        end
        return lines
    end
    if not scanTooltip then
        scanTooltip = CreateFrame("GameTooltip", "ScarletUIConsumableScanTooltip", nil, "GameTooltipTemplate")
    end
    scanTooltip:SetOwner(WorldFrame, "ANCHOR_NONE")
    scanTooltip:ClearLines()
    scanTooltip:SetHyperlink("item:" .. itemID)
    for i = 1, scanTooltip:NumLines() do
        local text = _G["ScarletUIConsumableScanTooltipTextLeft" .. i]:GetText()
        if Readable(text) then lines[#lines + 1] = text end
    end
    return lines
end

local function WellFedName()
    local name = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(19705)
        or GetSpellInfo and GetSpellInfo(19705)
    return name and name:lower()
end

-- [item ID] = { food, health, mana, conjured, level }, or false for an item no
-- macro uses. Not stored while the item's data is still loading.
local known = {}
local function Info(itemID)
    if known[itemID] ~= nil then return known[itemID] end
    local _, _, _, _, _, classID, subclassID = GetItemInfoInstant(itemID)
    if NEVER[itemID] or classID ~= CONSUMABLE or not SUBCLASSES[subclassID] then
        known[itemID] = false
        return false
    end
    local name, _, _, _, level = GetItemInfo(itemID)
    if not name then return nil end -- loading
    if not GetItemSpell(itemID) then
        known[itemID] = false
        return false
    end
    local use, conjured = nil, false
    local trigger = ITEM_SPELL_TRIGGER_ONUSE or "Use:"
    for _, text in ipairs(TooltipLines(itemID)) do
        if text == (ITEM_CONJURED or "Conjured Item") then conjured = true end
        if not use and text:sub(1, #trigger) == trigger then use = text end
    end
    -- No use line yet, or only its "Use:" while the spell's text loads.
    if not use or not use:sub(#trigger + 1):find("%S") then return nil end
    local food = subclassID == FOOD_AND_DRINK
    local info = {
        food = food,
        health = Macros.Health(use, itemID),
        mana = Macros.Amount(use, MANA or "mana") or 0,
        conjured = conjured,
        level = level or 0,
    }
    -- Buff food or drink: the Forever list, the client's own Well Fed name, or
    -- anything beyond the restore.
    local wellFed = WellFedName()
    if info.health == 0 and info.mana == 0 or food and (
        ScarletUI.BuffFoodLevel and ScarletUI.BuffFoodLevel(itemID)
        or wellFed and use:lower():find(wellFed, 1, true)
        or Macros.Extra(use:sub(#trigger + 1), info.health, info.mana)) then
        info = false
    end
    known[itemID] = info
    return info
end

-- The usable restoring items in the bags, one entry per item ID with its
-- count, and whether any item's data was still loading.
local playerLevel
local function BagItems()
    local counts, order = {}, {}
    for bag = 0, NUM_BAG_SLOTS or 4 do
        for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
            local slotInfo = C_Container.GetContainerItemInfo(bag, slot)
            local itemID = slotInfo and slotInfo.itemID
            if itemID then
                if not counts[itemID] then order[#order + 1] = itemID end
                counts[itemID] = (counts[itemID] or 0) + (slotInfo.stackCount or 1)
            end
        end
    end
    local level = playerLevel or UnitLevel("player")
    local items, loading = {}, false
    for _, itemID in ipairs(order) do
        local info = Info(itemID)
        if info == nil then
            loading = true
        elseif info and info.level <= level then
            items[#items + 1] = {
                id = itemID, count = counts[itemID], food = info.food, health = info.health,
                mana = info.mana, conjured = info.conjured, level = info.level,
            }
        end
    end
    return items, loading
end

local warned = {}
local function Full(name)
    if warned[name] then return end
    warned[name] = true
    ScarletUI:Print(("No free general macro slot for %s. Delete a general macro, or turn off Consumable Macros in /sui (Reminders page)."):format(name))
end

-- The first macro named `name` among indices first..last, or nil.
local function Find(name, first, last)
    for i = first, last do
        if GetMacroInfo(i) == name then return i end
    end
end

-- The macros are general (account-wide); whichever character is logged in
-- rewrites them from its own bags.
local function Write(name, body)
    local general, perCharacter = GetNumMacros()
    local index = Find(name, 1, general)
    if index then
        if GetMacroBody(index) ~= body then EditMacro(index, name, ICON, body) end
    else
        -- MAX_ACCOUNT_MACROS comes with the load-on-demand macro window, so it
        -- may be missing; then the client's own answer to CreateMacro decides.
        if MAX_ACCOUNT_MACROS and general >= MAX_ACCOUNT_MACROS then return Full(name) end
        local ok, created = pcall(CreateMacro, name, ICON, body, nil)
        if not ok or not created or created == 0 then return Full(name) end
        warned[name] = nil
    end
    -- v1.15.0 made character macros of these. With the general one in place,
    -- delete the old copies; character macros sit after the general slots
    -- (120 on every client), and going down keeps the indices valid.
    local first = (MAX_ACCOUNT_MACROS or 120) + 1
    for i = first + perCharacter - 1, first, -1 do
        if GetMacroInfo(i) == name then DeleteMacro(i) end
    end
end

local pending, ready, retries, retrying = false, false, 0, false
function ScarletUI:UpdateConsumableMacros()
    if not (ready and self.db.global.consumableMacros) then return end
    if InCombatLockdown() then
        pending = true
        return
    end
    pending = false
    local items, loading = BagItems()
    local bodies = Macros.Bodies(items)
    for _, spec in ipairs(Macros.MACROS) do Write(spec.name, bodies[spec.name]) end
    -- Some item's tooltip or level was not loaded yet: look again shortly, a
    -- few times; the next bag change starts over.
    if not loading then
        retries = 0
    elseif not retrying and retries < RETRIES then
        retries, retrying = retries + 1, true
        C_Timer.After(RETRY_DELAY, function()
            retrying = false
            self:UpdateConsumableMacros()
        end)
    end
end

function ScarletUI:SetupConsumableMacros()
    if self.consumableMacrosFrame then return end
    local frame = CreateFrame("Frame")
    self.consumableMacrosFrame = frame
    for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "BAG_UPDATE_DELAYED", "PLAYER_REGEN_ENABLED", "PLAYER_LEVEL_UP" }) do
        frame:RegisterEvent(event)
    end
    frame:SetScript("OnEvent", function(_, event, arg)
        if event == "PLAYER_ENTERING_WORLD" then
            if ready then return end
            -- Character macros may still be loading at the first world entry;
            -- writing before they are would create duplicates.
            C_Timer.After(2, function()
                ready = true
                self:UpdateConsumableMacros()
            end)
        elseif event == "PLAYER_REGEN_ENABLED" then
            if pending then self:UpdateConsumableMacros() end
        else
            -- UnitLevel still has the old level during PLAYER_LEVEL_UP.
            if event == "PLAYER_LEVEL_UP" then playerLevel = arg end
            retries = 0
            self:UpdateConsumableMacros()
        end
    end)
end

-- Consumable macros: Scarlet UI keeps four character macros pointed at the
-- best item in the bags, so one button eats or drinks the right thing.
--
--   SUI Food    the best food
--   SUI Water   the best drink
--   SUI Health  in combat a healthstone or healing potion, otherwise food
--   SUI Mana    in combat a mana potion or mana gem, otherwise drink
--
-- Best means conjured first, then the most health (or mana) restored, then the
-- highest required level, then the smaller stack. Only items the character's
-- level allows count. Food that makes the character Well Fed is left to the
-- Food Buff reminder, so the macros never eat it.
--
-- No item table: what an item restores is read from its "Use:" tooltip line
-- (the number before the client's word for health or mana) and conjured from
-- the "Conjured Item" line, so it works the same on every client. Outgrown's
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
-- Items whose text names a health or mana amount but which are no safe heal:
-- Demonic and Dark Rune (mana at the cost of health), and the Dreamless Sleep
-- potions (heal while asleep, a 12 s incapacitate). Listed by ID so every
-- client language leaves them out.
local NEVER = { [12662] = true, [20520] = true, [12190] = true, [20002] = true, [22836] = true }

Macros.MACROS = {
    { name = "SUI Food", food = "health" },
    { name = "SUI Water", food = "mana" },
    { name = "SUI Health", food = "health", combat = "health" },
    { name = "SUI Mana", food = "mana", combat = "mana" },
}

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
    return last and tonumber((last:gsub("[,.](%d%d%d)", "%1"):match("^%d+")))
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

-- The macro text for one spec, given the picked out-of-combat and combat items.
function Macros.Body(spec, outside, inside)
    local lines = { "#showtooltip" }
    if outside and inside then
        lines[2] = ("/use [combat] item:%d; item:%d"):format(inside.id, outside.id)
    elseif inside then
        lines[2] = ("/use [combat] item:%d"):format(inside.id)
    elseif outside then
        lines[2] = (spec.combat and "/use [nocombat] item:%d" or "/use item:%d"):format(outside.id)
    else
        local what = spec.combat and (spec.combat == "health" and "food or healing potion" or "drink or mana potion")
            or (spec.food == "health" and "food" or "drink")
        lines[2] = ('/run print("Scarlet UI: no %s in your bags.")'):format(what)
    end
    return table.concat(lines, "\n")
end

-- The bodies of all four macros for a list of bag items.
function Macros.Bodies(items)
    local bodies = {}
    for _, spec in ipairs(Macros.MACROS) do
        local outside = Macros.Best(items, spec.food, true)
        local inside = spec.combat and Macros.Best(items, spec.combat, false)
        bodies[spec.name] = Macros.Body(spec, outside, inside)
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
    local wellFed = WellFedName()
    if food and (ScarletUI.BuffFoodLevel and ScarletUI.BuffFoodLevel(itemID)
        or wellFed and use:lower():find(wellFed, 1, true)) then
        known[itemID] = false
        return false
    end
    local info = {
        food = food,
        health = Macros.Amount(use, HEALTH or "health") or 0,
        mana = Macros.Amount(use, MANA or "mana") or 0,
        conjured = conjured,
        level = level or 0,
    }
    if info.health == 0 and info.mana == 0 then info = false end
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
    ScarletUI:Print(("No free character macro slot for %s. Delete a character macro, or turn off Consumable Macros in /sui (Reminders page)."):format(name))
end

local function Write(name, body)
    local index = GetMacroIndexByName(name)
    if index and index > 0 then
        if GetMacroBody(index) ~= body then EditMacro(index, name, ICON, body) end
        return
    end
    -- MAX_CHARACTER_MACROS comes with the load-on-demand macro window, so it
    -- may be missing; then the client's own answer to CreateMacro decides.
    local _, perCharacter = GetNumMacros()
    if MAX_CHARACTER_MACROS and perCharacter >= MAX_CHARACTER_MACROS then return Full(name) end
    local ok, created = pcall(CreateMacro, name, ICON, body, true)
    if not ok or not created or created == 0 then return Full(name) end
    warned[name] = nil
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

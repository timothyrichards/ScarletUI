-- Consumable macros: Scarlet UI keeps general macros pointed at the best
-- item in the bags, so one button eats or drinks the right thing.
--
--   SUI Food     the best food
--   SUI Water    the best drink
--   SUI Health   the best healthstone or healing potion, never food
--   SUI Mana     the best mana potion or mana gem, never drink
--   SUI Bandage  the best bandage, on yourself (its own switch)
--   SUI Elixir   the next elixir or flask whose buff is not up (its own switch)
--
-- Best means conjured first, then the most health (or mana) restored, then the
-- highest required level, then the smaller stack. Only items the character's
-- level allows count. A bandage counts only when the character's First Aid
-- reaches the skill its tooltip asks for, and a battleground bandage only
-- inside its battleground. Bandages are told by their item subclass alone, so
-- nothing else can be one; what one heals is the largest number in its use
-- text ("Heals 2000 damage over 8 sec.").
--
-- Food or drink that does more than restore (Well Fed, a stat buff, a holiday
-- drink's extra) is never used: the Food Buff reminder covers buff food, and
-- the macros only eat and drink to restore.
--
-- No item table: what an item restores is read from its "Use:" tooltip line
-- (the number before the client's word for health or mana, or before "life",
-- the word healthstones use) and conjured from the "Conjured Item" line, so it
-- works the same on every client. Healthstones are also known by item ID, for
-- clients whose healthstone text names neither word. Outgrown's
-- food data was generated from Forever's client tables only, so it is not used.
--
-- Elixirs and flasks are told by their item subclass alone, and whether one is
-- up by its use spell (GetItemSpell) among the player's auras: by spell ID, or
-- by that spell's name, which ranks of one buff share. Flasks come first, then
-- elixirs, strongest first; of two giving the same buff only the stronger
-- counts. One the game refused (a stronger buff is up) goes to the back of the
-- line. Auras are read out of combat only: Forever keeps them secret in combat.
--
-- Macros are rewritten on bag changes, level-ups, skill-ups, loading screens,
-- aura changes (SUI Elixir) and leaving combat. EditMacro
-- and CreateMacro are blocked in combat, so a change waits for combat to end,
-- and a macro whose text is unchanged is never written.
local Macros = {}
ScarletUI.ConsumableMacros = Macros

local ICON = "INV_Misc_QuestionMark" -- #showtooltip replaces it
local CONSUMABLE, ELIXIR, FLASK, FOOD_AND_DRINK, BANDAGE = 0, 2, 3, 5, 7
-- Consumable subclasses a restore can come from: generic, potion, food and
-- drink, bandage (SUI Bandage only), other. Elixirs, flasks, scrolls and
-- enhancements never.
local SUBCLASSES = { [0] = true, [1] = true, [5] = true, [7] = true, [8] = true }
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
--   Anti-Venoms and the Battle Pet Bandage: in case a client files them as
--   bandages, a poison cure ("poisons up to level 25") and a pet heal.
local NEVER = {}
for _, id in ipairs({
    12662, 20520, 12190, 20002, 22836, 40081, 76092,
    5232, 16892, 16893, 16895, 16896, 22116, 36895,
    22837, 3382, 3388, 3826, 20004,
    6452, 6453, 19440, 86143,
}) do NEVER[id] = true end
-- Battleground bandages, usable only inside: [item ID] = { instance map ID
-- (GetInstanceInfo's 8th return), ... }. Warsong Gulch is 489 (2106 on later
-- clients), Arathi Basin 529 (2107), Alterac Valley 30. Tol Barad's bandages
-- (Cataclysm and Mists) get no map: whether the peninsula counts as Tol Barad
-- isn't known, so they are never picked.
local WSG, AB, AV = { [489] = true, [2106] = true }, { [529] = true, [2107] = true }, { [30] = true }
local ZONE = {
    [19066] = WSG, [19067] = WSG, [19068] = WSG,
    [20065] = AB, [20066] = AB, [20067] = AB, [20232] = AB, [20234] = AB, [20235] = AB,
    [20237] = AB, [20243] = AB, [20244] = AB,
    [19307] = AV, [63391] = {}, [64995] = {},
}
-- Healthstones, every rank and Improved Healthstone version: Minor, Lesser,
-- plain, Greater, Major, Master, Demonic and Fel, and the later single
-- Healthstone (5512) and Demonic Healthstone.
local HEALTHSTONES = {}
for _, id in ipairs({
    5512, 19004, 19005, 5511, 19006, 19007, 5509, 19008, 19009, 5510, 19010, 19011,
    9421, 19012, 19013, 22103, 22104, 22105, 36889, 36890, 36891, 36892, 36893, 36894,
    224464,
}) do HEALTHSTONES[id] = true end

-- stat: what the item restores (heal: a bandage's); food: food and drink
-- (true) or everything else (false); none: what the macro says when the bags
-- hold nothing for it; option: its switch in db.global and /sui; target: the
-- unit conditional its /use carries. Potions only ever affect the drinker, so
-- they carry none; a bandage would go on a friendly target, so SUI Bandage
-- names the player.
local CONSUMABLE_OPTION = { key = "consumableMacros", label = "Consumable Macros" }
Macros.MACROS = {
    { name = "SUI Food", stat = "health", food = true, none = "food", option = CONSUMABLE_OPTION },
    { name = "SUI Water", stat = "mana", food = true, none = "drink", option = CONSUMABLE_OPTION },
    { name = "SUI Health", stat = "health", food = false, none = "healthstone or healing potion", option = CONSUMABLE_OPTION },
    { name = "SUI Mana", stat = "mana", food = false, none = "mana potion or mana gem", option = CONSUMABLE_OPTION },
    { name = "SUI Bandage", stat = "heal", food = false, none = "bandage you can use", target = "[@player] ",
        option = { key = "bandageMacro", label = "Bandage Macro" } },
    { name = "SUI Elixir", elixir = true, none = "elixir or flask", option = { key = "elixirMacro", label = "Elixir Macro" } },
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

-- The largest number in a text, thousands separators dropped.
-- ponytail: a later bandage healing "10% of your maximum health" ranks as 10;
-- read the word after the number if retail bandages ever matter.
function Macros.Largest(text)
    local most = 0
    for number in text:gmatch("%d[%d,.]*") do most = math.max(most, Number(number) or 0) end
    return most
end

-- The health a use text restores: the number before the client's word for
-- health, or before "life" ("Use: Instantly restores 1,440 life." on a
-- healthstone). A healthstone whose text names neither word (another client
-- language) still counts, with its largest number, or 1 when it has none: being
-- conjured puts it first anyway.
function Macros.Health(text, itemID)
    local amount = Macros.Amount(text, HEALTH or "health") or Macros.Amount(text, "life")
    if amount or not HEALTHSTONES[itemID] then return amount or 0 end
    return math.max(1, Macros.Largest(text or ""))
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

-- Strongest first: the required level, then the item level, then the item ID.
local function Stronger(a, b)
    if a.level ~= b.level then return a.level > b.level end
    if a.ilvl ~= b.ilvl then return a.ilvl > b.ilvl end
    return a.id < b.id
end

-- The elixir or flask to drink next among `elixirs` ({ id, buff, flask, level,
-- ilvl, active, refused }), nil if none: of those giving the same buff only the
-- strongest counts, and none whose buff is up. Only one flask is active at a
-- time (a second replaces it), so none while one is up (elixirs.flaskUp: one not
-- in the list). Not refused first, then flasks, then the strongest.
-- ponytail: elixirs that overwrite each other (battle and guardian on later
-- clients) can take turns being picked; remember what was drunk if that matters.
function Macros.NextElixir(elixirs)
    local strongest, flaskUp = {}, elixirs.flaskUp or false
    for _, item in ipairs(elixirs) do
        local other = strongest[item.buff]
        if not other or Stronger(item, other) then strongest[item.buff] = item end
        flaskUp = flaskUp or item.flask and item.active
    end
    local list = {}
    for _, item in pairs(strongest) do
        if not (item.active or item.flask and flaskUp) then list[#list + 1] = item end
    end
    table.sort(list, function(a, b)
        if a.refused ~= b.refused then return not a.refused end
        if a.flask ~= b.flask then return a.flask end
        return Stronger(a, b)
    end)
    return list[1]
end

-- The macro text for one spec, given its picked item (nil if none).
function Macros.Body(spec, item)
    if item then return ("#showtooltip\n/use %sitem:%d"):format(spec.target or "", item.id) end
    return ('#showtooltip\n/run print("Scarlet UI: no %s in your bags.")'):format(spec.none)
end

local ALL_UP = '#showtooltip\n/run print("Scarlet UI: every elixir and flask in your bags is already active.")'

-- The bodies of all the macros for a list of bag items and of elixirs.
function Macros.Bodies(items, elixirs)
    local bodies = {}
    for _, spec in ipairs(Macros.MACROS) do
        if not spec.elixir then
            bodies[spec.name] = Macros.Body(spec, Macros.Best(items, spec.stat, spec.food))
        else
            local item = Macros.NextElixir(elixirs)
            bodies[spec.name] = (item or not elixirs[1]) and Macros.Body(spec, item) or ALL_UP
        end
    end
    return bodies
end

-- Everything below talks to the game.
local GetItemInfo = C_Item and C_Item.GetItemInfo or GetItemInfo
local GetItemInfoInstant = C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant
local GetItemSpell = C_Item and C_Item.GetItemSpell or GetItemSpell
local IsSecret = issecretvalue or function() return false end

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

-- "Requires First Aid (225)" as a pattern capturing the skill and the rank,
-- from the client's own ITEM_MIN_SKILL ("Requires %s (%d)", or with
-- positional %1$s and %2$d).
local function SkillPattern()
    local format = (ITEM_MIN_SKILL or "Requires %s (%d)"):gsub("%%%d?%$?s", "\1"):gsub("%%%d?%$?d", "\2")
    format = format:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")
    return "^" .. format:gsub("\1", "(.-)"):gsub("\2", "(%%d+)") .. "$"
end

-- The skill and rank a tooltip line asks for, or nil.
function Macros.RequiredSkill(text)
    local a, b = text:match(SkillPattern())
    if tonumber(a) then a, b = b, a end -- a language naming the rank first
    if b then return a, tonumber(b) end
end

local function WellFedName()
    local name = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(19705)
        or GetSpellInfo and GetSpellInfo(19705)
    return name and name:lower()
end

-- [item ID] = { food, health, mana, heal, conjured, level, skill, rank }, or
-- false for an item no macro uses. Not stored while the item's data is still
-- loading.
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
    local use, conjured, skill, rank = nil, false, nil, nil
    local trigger = ITEM_SPELL_TRIGGER_ONUSE or "Use:"
    for _, text in ipairs(TooltipLines(itemID)) do
        if text == (ITEM_CONJURED or "Conjured Item") then conjured = true end
        if not use and text:sub(1, #trigger) == trigger then use = text end
        if not skill then skill, rank = Macros.RequiredSkill(text) end
    end
    -- No use line yet, or only its "Use:" while the spell's text loads.
    if not use or not use:sub(#trigger + 1):find("%S") then return nil end
    if subclassID == BANDAGE then
        local heal = Macros.Largest(use:sub(#trigger + 1))
        known[itemID] = heal > 0 and {
            food = false, health = 0, mana = 0, heal = heal, conjured = conjured,
            level = level or 0, skill = skill, rank = rank,
        }
        return known[itemID]
    end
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

-- [item ID] = { spell, buff, flask, level, ilvl } for an elixir or flask, or
-- false for anything else. Not stored while the item's data is still loading.
local elixirInfo = {}
local function ElixirInfo(itemID)
    if elixirInfo[itemID] ~= nil then return elixirInfo[itemID] end
    local _, _, _, _, _, classID, subclassID = GetItemInfoInstant(itemID)
    if classID ~= CONSUMABLE or subclassID ~= ELIXIR and subclassID ~= FLASK then
        elixirInfo[itemID] = false
        return false
    end
    local name, _, _, ilvl, level = GetItemInfo(itemID)
    if not name then return nil end -- loading
    local spellName, spellID = GetItemSpell(itemID)
    elixirInfo[itemID] = spellID and {
        spell = spellID, buff = spellName or spellID, flask = subclassID == FLASK,
        level = level or 0, ilvl = ilvl or 0,
    } or false
    return elixirInfo[itemID]
end

-- Whether an elixir's buff is up: true, false, or nil when it can't be told
-- (no aura API, or a secret answer). Asked out of combat only.
local function BuffUp(elixir)
    local byID = C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID
    if not byID then return nil end
    local aura = byID(elixir.spell)
    if IsSecret(aura) then return nil end
    if aura then return true end
    local byName = C_UnitAuras.GetAuraDataBySpellName
    aura = byName and type(elixir.buff) == "string" and byName("player", elixir.buff)
    if IsSecret(aura) then return nil end
    return aura and true or false
end

-- The character's rank in the skill named `name` (First Aid, as a bandage's
-- tooltip names it), or nil when it can't be told: a collapsed header in the
-- Classic skill list hides the skills under it.
local function SkillRank(name)
    if GetProfessions and GetProfessionInfo then
        for _, index in pairs({ GetProfessions() }) do
            local skill, _, rank = GetProfessionInfo(index)
            if skill == name then return rank end
        end
    end
    if GetNumSkillLines and GetSkillLineInfo then
        local hidden = false
        for i = 1, GetNumSkillLines() do
            local skill, header, expanded, rank = GetSkillLineInfo(i)
            if header then
                hidden = hidden or not expanded
            elseif skill == name then
                return rank
            end
        end
        if hidden then return nil end
    end
    return 0
end

-- Whether the character can use a bandage here: its First Aid skill (when
-- known) and, for a battleground bandage, the battleground.
local function Usable(itemID, info, ranks, mapID)
    if ZONE[itemID] and not ZONE[itemID][mapID or -1] then return false end
    if not info.skill then return true end
    if ranks[info.skill] == nil then ranks[info.skill] = SkillRank(info.skill) or false end
    return ranks[info.skill] == false or ranks[info.skill] >= info.rank
end

-- The usable restoring items in the bags, one entry per item ID with its
-- count, whether any item's data was still loading, and the elixirs and
-- flasks the level allows (their buffs not looked at yet; see Elixirs).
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
    local items, loading, ranks, elixirs = {}, false, {}, {}
    local mapID = GetInstanceInfo and select(8, GetInstanceInfo())
    for _, itemID in ipairs(order) do
        local info, elixir = Info(itemID), ElixirInfo(itemID)
        if elixir == nil then loading = true end
        if elixir and elixir.level <= level then
            elixirs[#elixirs + 1] = {
                id = itemID, spell = elixir.spell, buff = elixir.buff, flask = elixir.flask,
                level = elixir.level, ilvl = elixir.ilvl,
            }
        end
        if info == nil then
            loading = true
        elseif info and info.level <= level and (not info.heal or Usable(itemID, info, ranks, mapID)) then
            items[#items + 1] = {
                id = itemID, count = counts[itemID], food = info.food, health = info.health,
                mana = info.mana, heal = info.heal, conjured = info.conjured, level = info.level,
            }
        end
    end
    return items, loading, elixirs
end

-- Elixirs the game refused (a stronger buff is up), by item ID, until their
-- buff is seen.
local refused = {}

-- Marks whether each elixir's buff is up, and sets elixirs.flaskUp when a flask
-- seen this session is up though none is left in the bags; false when a buff
-- can't be told. Forever can answer a plain nil while the player is in combat
-- but not yet locked down, so that waits for combat to end too.
local function ReadBuffs(elixirs)
    if issecretvalue and UnitAffectingCombat("player") then return false end
    local inBags = {}
    for _, elixir in ipairs(elixirs) do
        local up = BuffUp(elixir)
        if up == nil then return false end
        if up then refused[elixir.id] = nil end
        elixir.active, elixir.refused = up, refused[elixir.id] or false
        inBags[elixir.id] = true
    end
    for itemID, info in pairs(elixirInfo) do
        if info and info.flask and not inBags[itemID] then
            local up = BuffUp(info)
            if up == nil then return false end
            elixirs.flaskUp = elixirs.flaskUp or up
        end
    end
    return true
end

local warned = {}
local function Full(name, option)
    if warned[name] then return end
    warned[name] = true
    ScarletUI:Print(("No free general macro slot for %s. Delete a general macro, or turn off %s in /sui (Reminders page)."):format(name, option.label))
end

-- The first macro named `name` among indices first..last, or nil.
local function Find(name, first, last)
    for i = first, last do
        if GetMacroInfo(i) == name then return i end
    end
end

-- The macros are general (account-wide); whichever character is logged in
-- rewrites them from its own bags.
local function Write(name, body, option)
    local general, perCharacter = GetNumMacros()
    local index = Find(name, 1, general)
    if index then
        if GetMacroBody(index) ~= body then EditMacro(index, name, ICON, body) end
    else
        -- MAX_ACCOUNT_MACROS comes with the load-on-demand macro window, so it
        -- may be missing; then the client's own answer to CreateMacro decides.
        if MAX_ACCOUNT_MACROS and general >= MAX_ACCOUNT_MACROS then return Full(name, option) end
        local ok, created = pcall(CreateMacro, name, ICON, body, nil)
        if not ok or not created or created == 0 then return Full(name, option) end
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
    local db = self.db.global
    if not (ready and (db.consumableMacros or db.bandageMacro or db.elixirMacro)) then return end
    if InCombatLockdown() then
        pending = true
        return
    end
    pending = false
    local items, loading, elixirs = BagItems()
    -- A buff that can't be told (secret) leaves SUI Elixir until combat ends.
    local buffs = not db.elixirMacro or ReadBuffs(elixirs)
    if not buffs then pending = true end
    local bodies = Macros.Bodies(items, elixirs)
    for _, spec in ipairs(Macros.MACROS) do
        if db[spec.option.key] and (buffs or not spec.elixir) then
            Write(spec.name, bodies[spec.name], spec.option)
        end
    end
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
    for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "BAG_UPDATE_DELAYED", "PLAYER_REGEN_ENABLED", "PLAYER_LEVEL_UP", "SKILL_LINES_CHANGED" }) do
        frame:RegisterEvent(event)
    end
    -- SUI Elixir: the player's buffs, and an elixir the game refused.
    frame:RegisterUnitEvent("UNIT_AURA", "player")
    frame:RegisterUnitEvent("UNIT_SPELLCAST_FAILED", "player")
    frame:SetScript("OnEvent", function(_, event, arg, _, spellID)
        if event == "UNIT_AURA" then
            if self.db.global.elixirMacro then self:UpdateConsumableMacros() end
        elseif event == "UNIT_SPELLCAST_FAILED" then
            -- The player's own casts are not secret; checked all the same.
            if not self.db.global.elixirMacro or IsSecret(spellID) then return end
            local any = false
            for itemID, info in pairs(elixirInfo) do
                if info and info.spell == spellID then refused[itemID], any = true, true end
            end
            if any then self:UpdateConsumableMacros() end
        elseif event == "PLAYER_ENTERING_WORLD" and ready then
            -- A loading screen: into or out of a battleground, whose own
            -- bandages count only inside.
            retries = 0
            self:UpdateConsumableMacros()
        elseif event == "PLAYER_ENTERING_WORLD" then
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

-- Reminders: an icon on screen for a buff that is missing while the bags hold
-- the item that gives it. Each is styled like the fishing bar's lure:
-- right-click uses the item, left-click opens a list of the usable items in the
-- bags to pick the one shown. Hidden in combat and while dead. The icon is a
-- secure button (using an item is a protected action), so it only shows, hides,
-- or changes item out of combat.
--
-- Hidden too while resting (a city or an inn), except around a ready check
-- (`db.global.remindersHideResting`, see Quiet).
--
-- Food buff, every client: a food that leaves the character Well Fed, while
-- that buff is missing. While a food is being eaten the icon counts down the
-- seconds to Well Fed instead, and keeps counting through combat.
-- On Forever cooked food and brewed drinks also grant Well Fed XP Boost, 5% more
-- experience from kills for 15 minutes. That bonus (spell 1243969) is a hidden
-- aura addons cannot see, so the buff is read from the visible Well Fed auras
-- these foods apply: one spell per stat bonus, each triggered by the food's
-- Nutritious Food or Drink use spell.
--
-- Weapon enhancements, Era, TBC, and Forever: sharpening stones, weightstones,
-- oils, and poisons, for a main- or off-hand weapon with no temporary enchant.
--
-- Flasks and elixirs, every client: an icon each for the next one in the bags
-- whose buff is missing, never a second flask while one is up. On TBC and
-- later, where a flask replaces elixirs, the bar never asks for both. One the
-- game refused because a stronger buff is up is left out until that buff ends
-- (see LearnBlockers). Buffs are read out of combat only.
--
-- Dragonbreath Chili, every client: a food whose buff is its own, neither Well
-- Fed nor an elixir's, so it has its own icon beside them.
--
-- Stat drinks, every client: the rums, Gordok Green Grog and the like in the bags.
-- They replace each other, so the icon asks for one, and only while none is up.
--
-- Other consumables, every client: one icon for the jujus, Zanza potions, Blasted
-- Lands buffs, scrolls and the like in the bags (see OTHERS). It asks
-- for one at a time, never for one whose buff another replaces; its list holds
-- all of them, buff up or not, and a click there uses one. So does the drinks'.
--
-- Food, weapon enhancements, flasks, elixirs, the chili, drinks and the other consumables
-- also show again out of combat while their buff is up but low (see LowLeft), with the time left on the icon.
--
-- In an icon's open list every choice whose buff is up shows its time left the
-- same way, low or not. Read out of combat, as the icons hide in it.
--
-- Camp items, Forever only: a second page of the bar, one icon per profession
-- for the campfire kits and camp items in the bags. A switch at the front of
-- the bar flips between the pages.
--
-- Class buffs, every client: the player's own class buffs, cast from the icon
-- (a spell, not an item) while the buff is missing on the player, or for group
-- buffs on a party or raid member in range.
--
-- Conjured food and water, mages: the highest known rank of Conjure Food or
-- Conjure Water, cast from the icon while the bags hold fewer stacks of what
-- it makes than the setting asks for.
--
-- Healthstone and Soulstone, warlocks: the highest known rank of Create
-- Healthstone or Create Soulstone, cast from the icon while the bags hold no
-- stone of that kind and at least one Soul Shard.
local WELL_FED = {
    1248406, 1248420, 1248421, 1248422, 1248688, 1249519, 1249520,
    1249521, 1249523, 1249907, 1249926, 1249927, 1294007, 1319310,
}
-- The Classic Well Fed, on every client: its name finds the buff and the foods.
local WELL_FED_NAME = 19705
local ICON_SIZE, ICON_GAP = 36, 4
local LIST_COLUMN = 10 -- entries in a column of a list whose clicks use them
local LIST_CLOSE_DELAY = 1 -- seconds the mouse may be off the open item list
-- Seconds of eating before Well Fed: each food's use spell (Nutritious Food or
-- Drink) is a hidden aura that triggers it once, after this long.
local EAT_TIME = 10
local IsSecret = issecretvalue or function() return false end
local GetItemInfo = C_Item and C_Item.GetItemInfo or GetItemInfo
local GetItemInfoInstant = C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant
local GetItemCount = C_Item and C_Item.GetItemCount or GetItemCount
local GetItemSpell = C_Item and C_Item.GetItemSpell or GetItemSpell
local GetSpellDescription = C_Spell and C_Spell.GetSpellDescription or GetSpellDescription

local function SpellName(spellID)
    if C_Spell and C_Spell.GetSpellName then return C_Spell.GetSpellName(spellID) end
    return GetSpellInfo and (GetSpellInfo(spellID))
end

local function SpellTexture(spellID)
    if C_Spell and C_Spell.GetSpellTexture then return C_Spell.GetSpellTexture(spellID) end
    return GetSpellTexture and GetSpellTexture(spellID)
end

local function ItemTexture(itemID) return (select(5, GetItemInfoInstant(itemID))) end

-- Forever's foods, item ID = required level, keyed below by that level. Their
-- use spell is not known to mention Well Fed, so they are listed; every other
-- food is found by its use spell's text (see FoodLevel).
-- ponytail: both lists are hand-kept from forever.wowhead.com (every item whose
-- effect text has "experience gained from kills", November 2026); a Forever
-- food or Well Fed spell added later is only noticed if its text or name says
-- Well Fed.
local FOODS = {}
for level, items in pairs({
    [1] = {
        787, 2680, 2681, 2682, 2888, 3663, 5472, 5474, 5477, 6290, 6888, 6890,
        12224, 249865, 249871, 250079, 287973, 287974,
    },
    [5] = {
        724, 733, 1082, 2683, 2684, 2687, 3220, 3662, 3726, 4592, 5095, 5476,
        5479, 6316, 12213, 249866, 249872, 250077, 250080, 263509, 263512, 268912, 268913,
    },
    [10] = {
        21072,
    },
    [15] = {
        1017, 2685, 3664, 3665, 3666, 3727, 3729, 4593, 5480, 12209, 12210, 12214,
        249867, 249873,
    },
    [25] = {
        3728, 4457, 4594, 6038, 8364, 10841, 12215, 12216, 13851, 20074, 249868, 249874,
        250073, 250074, 250078, 274971, 274976,
    },
    [30] = {
        21217,
    },
    [35] = {
        6887, 12212, 12218, 13927, 13928, 13929, 13930, 13931, 13932, 17222, 18045, 18254,
        249869, 249875, 250065, 250076, 286152,
    },
    [45] = {
        8957, 13933, 13934, 13935, 20452, 249870, 249876, 250066, 250067, 250068, 250069, 250070,
        250071, 250072, 250075,
    },
    [55] = {
        267341,
    },
}) do
    for _, itemID in ipairs(items) do FOODS[itemID] = level end
end

-- Item ID = kind of weapon enhancement. Fishing lures are left to Fishing.lua.
-- ponytail: hand-kept from memory of the Classic and TBC items, not checked
-- against a database; an item a client adds later is not noticed. Add its ID
-- here, or match the "Use:" tooltip text if they keep appearing.
local ENHANCEMENTS = {}
for kind, items in pairs({
    -- Rough to Consecrated, then Fel and Adamantite.
    sharp = { 2862, 2863, 2871, 7964, 12404, 18262, 23122, 23528, 23529 },
    blunt = { 3239, 3240, 3241, 7965, 12643, 28420, 28421 },
    -- Shadow and Frost Oil, the wizard and mana oils.
    oil = { 3824, 3829, 20744, 20745, 20746, 20747, 20748, 20749, 20750, 22521, 22522, 23123 },
    -- Deadly, Crippling, Mind-numbing, Instant, Wound, and Anesthetic.
    poison = {
        2892, 2893, 3775, 3776, 5237, 6947, 6949, 6950, 6951, 8926, 8927, 8928, 8984, 8985,
        9186, 10918, 10920, 10921, 10922, 20844, 21835, 21927, 22053, 22054, 22055,
    },
}) do
    for _, itemID in ipairs(items) do ENHANCEMENTS[itemID] = kind end
end
-- [item ID] = the temporary enchant it leaves on the weapon, for its time left
-- in the open list. From the clients' SpellEffect tables on wago.tools
-- (December 2026), the same on Era, TBC and Forever; not checked in game.
local ENCHANTS = {
    [2862] = 40, [2863] = 13, [2871] = 14, [7964] = 483, [12404] = 1643, [18262] = 2506,
    [23122] = 2684, [23528] = 2712, [23529] = 2713,
    [3239] = 19, [3240] = 20, [3241] = 21, [7965] = 484, [12643] = 1703, [28420] = 2954, [28421] = 2955,
    [3824] = 25, [3829] = 26, [20744] = 2623, [20745] = 2624, [20746] = 2626, [20747] = 2625,
    [20748] = 2629, [20749] = 2628, [20750] = 2627, [22521] = 2677, [22522] = 2678, [23123] = 2685,
    [2892] = 7, [2893] = 8, [3775] = 22, [3776] = 603, [5237] = 35, [6947] = 323, [6949] = 324,
    [6950] = 325, [6951] = 23, [8926] = 623, [8927] = 624, [8928] = 625, [8984] = 626, [8985] = 627,
    [9186] = 643, [10918] = 703, [10920] = 704, [10921] = 705, [10922] = 706, [20844] = 2630,
    [21835] = 2640, [21927] = 2641, [22053] = 2642, [22054] = 2643, [22055] = 2644,
}
-- Enum.ItemWeaponSubclass values a stone can go on; oils and poisons go on
-- anything but a fishing pole (20).
-- ponytail: fist weapons (13) are counted as blunt from memory; move the 13 if
-- the game refuses a weightstone on them.
local STONE_FITS = {
    sharp = { [0] = true, [1] = true, [6] = true, [7] = true, [8] = true, [15] = true }, -- axes, polearms, swords, daggers
    blunt = { [4] = true, [5] = true, [10] = true, [13] = true },                        -- maces, staves, fist weapons
}
local FISHING_POLE = 20
local HANDS = { { slot = 16, name = "main hand" }, { slot = 17, name = "off hand" } }

-- Forever's camp items by profession, lowest tier first; Cooking's are the
-- campfire kits. The label is the icon's, so it is kept short.
-- ponytail: hand-kept from wowsod.pro and wow-professions.com (November 2026),
-- which give item IDs only for the kits, each profession's skill 20 item, the
-- Alchemy Laboratory, and the Tanning Rack. The other skill 140 and 300 items
-- are missing until their IDs are known; add them here.
local CAMP_KIT = 279981
local CAMP = {
    { label = "Cooking", items = { CAMP_KIT, 279961, 279974 } }, -- Basic, Journeyman, Expert Campfire Kit
    { label = "First Aid", items = { 279968 } },                 -- First Aid Kit
    { label = "Fishing", items = { 279967 } },                   -- Fish Bowl
    { label = "Alchemy", items = { 279956, 279990 } },           -- Mana Well, Alchemy Laboratory
    { label = "Smithing", items = { 279944 } },                  -- Sharpening Wheel
    { label = "Enchanting", items = { 279976 } },                -- Enchanted Lute
    { label = "Engineer", items = { 279950 } },                  -- Reagent Bot
    { label = "Leather", items = { 279978, 279941 } },           -- Camp Tent, Tanning Rack
    { label = "Tailoring", items = { 279973, 279972 } },         -- Alliance or Horde Faction Banner
    { label = "Herbalism", items = { 279962 } },                 -- Incense Candle
    { label = "Mining", items = { 279960 } },                    -- Lodestone
    { label = "Skinning", items = { 279979 } },                  -- Camp Chair
}

-- ScarletUI.ReadAura (Helpers.lua), noting in `unread` that an aura couldn't be
-- read: the icon that asked then looks again once the game stops hiding them.
local unread = false
local function ReadAura(getter, ...)
    local readable, aura = ScarletUI.ReadAura(getter, ...)
    if not readable then unread = true end
    return readable, aura
end

-- Only asked out of combat. Forever's Well Fed spells are asked for by ID, any
-- other by the name they all share. Returns true and the aura found (nil: none),
-- or false when it can't be told, which counts as buffed so the reminder stays quiet.
local function WellFedAura()
    for _, spellID in ipairs(WELL_FED) do
        local readable, aura = ReadAura("GetPlayerAuraBySpellID", spellID)
        if not readable or aura then return readable, aura end
    end
    local name = SpellName(WELL_FED_NAME)
    if not (name and C_UnitAuras.GetAuraDataBySpellName) then return true end
    return ReadAura("GetAuraDataBySpellName", "player", name)
end

-- Whether the buff of a use spell is up: true and its aura, false, or nil when
-- it can't be told. `name`, if known, is the buff's: ranks of one buff share it.
-- Asked out of combat only.
local function UseBuff(spellID, name)
    local readable, aura = ReadAura("GetPlayerAuraBySpellID", spellID)
    if readable and not aura and type(name) == "string" and C_UnitAuras.GetAuraDataBySpellName then
        readable, aura = ReadAura("GetAuraDataBySpellName", "player", name)
    end
    if not readable then return nil end
    if aura then return true, aura end
    return false
end

-- The seconds an aura has left and its full duration, or nothing for one with
-- no end (expirationTime 0) or an unreadable time.
local function AuraLeft(aura)
    if IsSecret(aura) or type(aura) ~= "table" then return end
    local expires, duration = aura.expirationTime, aura.duration
    if IsSecret(expires) or IsSecret(duration) or not expires or expires == 0 then return end
    return expires - GetTime(), duration
end

-- Low buffs: out of combat a buff that is still up shows its reminder again
-- once its time left is under `db.global.reminderLowMinutes` (0 is off), or
-- under a quarter of its full duration if that is less, so a short buff runs
-- most of its course before asking again. The seconds left while it is low,
-- otherwise false; `Recheck(seconds)`, if given, is told when a buff that isn't
-- low yet will be, since nothing fires then. Nothing is low while the time
-- can't be read.
local function LowLeft(left, duration, Recheck)
    local minutes = ScarletUI.db.global.reminderLowMinutes
    if not minutes or minutes <= 0 or not left or not duration or duration <= 0 then return false end
    if InCombatLockdown() or UnitAffectingCombat("player") then return false end
    local threshold = math.min(minutes * 60, duration / 4)
    if left < threshold then return math.max(left, 0) end
    if Recheck then Recheck(left - threshold) end
    return false
end

-- LowLeft for an aura: one whose time AuraLeft can't tell is never low.
local function AuraLow(aura, Recheck)
    local left, duration = AuraLeft(aura)
    return LowLeft(left, duration, Recheck)
end

-- The level a buff food needs, or nothing for any other item. A food not in
-- FOODS is a consumable whose use spell's text names Well Fed.
-- ponytail: a plain lowercase match on the buff's name, which fits English
-- ("you will become well fed"); a language that words the text differently
-- finds no foods. Read the Well Fed spell the food triggers if that matters.
local textFoods = {} -- item ID = true or false, once the spell text has loaded
local function FoodLevel(itemID)
    if FOODS[itemID] then return FOODS[itemID] end
    if textFoods[itemID] == nil then
        local _, spellID = GetItemSpell(itemID)
        local name = SpellName(WELL_FED_NAME)
        if not spellID or select(6, GetItemInfoInstant(itemID)) ~= 0 then
            textFoods[itemID] = false
        elseif name and GetSpellDescription then
            local text = GetSpellDescription(spellID)
            -- Empty until the client has loaded the spell; asked again next time.
            if text and text ~= "" then textFoods[itemID] = text:lower():find(name:lower(), 1, true) ~= nil end
        end
    end
    return textFoods[itemID] and (select(5, GetItemInfo(itemID)) or 0)
end
-- ConsumableMacros.lua keeps these foods out of its macros.
ScarletUI.BuffFoodLevel = FoodLevel

-- The use spell's own aura is hidden, but it also applies the ordinary Food
-- (433) or Drink (430) aura, which ends when the player stands up. Every rank
-- shares the name. Nothing when the answer cannot be trusted: a client with
-- secret values (Forever) keeps the player's auras from addons in combat.
local function HasEatingAura()
    if issecretvalue and (InCombatLockdown() or UnitAffectingCombat("player")) then return nil end
    local byName = C_UnitAuras.GetAuraDataBySpellName
    for _, spellID in ipairs({ 433, 430 }) do
        local name = byName and C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(spellID)
        local readable, aura = true, nil
        if name then readable, aura = ReadAura("GetAuraDataBySpellName", "player", name) end
        if not readable then return nil end
        if aura then return true end
    end
    return false
end

-- The most milliseconds seen left on each enchant ID this session: the
-- client gives no full duration, so this stands in for it (LowLeft). Enchants
-- never seen with more than ENCHANT_MIN_FULL left, such as Windfury Totem's
-- few seconds, are never low.
local enchantFull = {}
local ENCHANT_MIN_FULL = 300000

-- Whether each of HANDS has a temporary enchant, the milliseconds until
-- the first runs out (nothing is known to fire when one does), and the
-- seconds left on each hand whose enchant is low (see LowLeft). Nil when
-- unreadable, which counts as enchanted, so reminders stay quiet.
local function WeaponEnchants(Recheck)
    local info = { GetWeaponEnchantInfo() }
    if IsSecret(info[1]) or IsSecret(info[5]) then return end
    -- Main hand first; an off hand's fields follow the main hand's four.
    local enchanted, soonest, lows = {}, nil, {}
    for index in ipairs(HANDS) do
        local has, left, id = info[index * 4 - 3], info[index * 4 - 2], info[index * 4]
        if has and left and (not soonest or left < soonest) then soonest = left end
        if has and left and id then
            enchantFull[id] = math.max(enchantFull[id] or 0, left)
            if enchantFull[id] >= ENCHANT_MIN_FULL then
                lows[index] = LowLeft(left / 1000, enchantFull[id] / 1000, Recheck)
            end
        end
        enchanted[index] = has
    end
    return enchanted, soonest, lows
end

-- The seconds left on a temporary enchant whose ID `Match` accepts, on the hand
-- in `slot` if it is there, otherwise on the other; nothing if on neither.
local function EnchantLeft(slot, Match)
    local info, left = { GetWeaponEnchantInfo() }, nil
    for index, hand in ipairs(HANDS) do
        local has, ms, id = info[index * 4 - 3], info[index * 4 - 2], info[index * 4]
        if not (IsSecret(has) or IsSecret(ms) or IsSecret(id)) and has and ms and id and Match(id)
            and (not left or hand.slot == slot) then
            left = ms / 1000
        end
    end
    return left
end

-- The weapon in `slot` and its subclass: not a shield, held item, or fishing pole.
local function Weapon(slot)
    local itemID = GetInventoryItemID("player", slot)
    if not itemID then return end
    local _, _, _, _, _, classID, subclass = GetItemInfoInstant(itemID)
    if classID == 2 and subclass ~= FISHING_POLE then return itemID, subclass end
end

-- The item IDs in the bags, each once, in slot order: read once per event
-- (and frame) and shared, as an event updates every icon and each one looked
-- through every bag slot (3 ms with full bags, tests/frame-budget.lua).
local bagIDs, bagIDsAt, heard
local function BagItemIDs()
    if bagIDsAt ~= GetTime() then bagIDs = nil end
    if not bagIDs then
        local seen = {}
        bagIDs, bagIDsAt = {}, GetTime()
        for bag = BACKPACK_CONTAINER, NUM_BAG_SLOTS do
            for slot = 1, C_Container.GetContainerNumSlots(bag) do
                local itemID = C_Container.GetContainerItemID(bag, slot)
                if itemID and not seen[itemID] then
                    seen[itemID] = true
                    bagIDs[#bagIDs + 1] = itemID
                end
            end
        end
    end
    return bagIDs
end

-- An icon's event: a new one reads the bags again, once for all the icons it
-- reaches (`heard`); the same event at an icon that heard it is a new one too.
local function Heard(icon, event)
    if not heard or heard.event ~= event or heard[icon] then
        bagIDs, heard = nil, { event = event }
    end
    heard[icon] = true
end

-- The bag items `Rank` gives a number for, highest first, and the one to show:
-- the picked item while the bags hold it, otherwise the first.
local function FindItems(Rank, picked)
    local ranks, items = {}, {}
    for _, itemID in ipairs(BagItemIDs()) do
        ranks[itemID] = Rank(itemID) or false
        if ranks[itemID] then items[#items + 1] = itemID end
    end
    table.sort(items, function(a, b)
        if ranks[a] ~= ranks[b] then return ranks[a] > ranks[b] end
        return a < b
    end)
    return items, picked and ranks[picked] and picked or items[1]
end

-- The reminders share one bar: the shown icons sit side by side in setup order,
-- and dragging any of them moves the bar (position in
-- `db.global.remindersPosition`). It holds secure buttons, so it only moves or
-- lays out out of combat.
--
-- `db.global.remindersAnchor` is the edge the bar keeps still as icons come and
-- go: CENTER (the saved point as it was before the setting existed), LEFT (the
-- first icon stays at the bar's left edge and the row grows right) or RIGHT
-- (the first icon at the right edge, the row growing left). Changing it, or
-- dropping the bar, saves the position again from the bar's edges where it
-- stands, so it doesn't jump: the point's vertical part (TOP, BOTTOM or the
-- middle, as the client picked on the drop) stays, the horizontal part is the
-- anchor's. A change in combat waits for the next layout after it. A position
-- replaced from outside (Reset Defaults) is placed as it is, with the anchor
-- saved beside it, not converted from where the bar stood.
local BAR_GAP = 12 -- room for the labels under neighboring icons
local bar, barIcons
-- The anchor the bar is placed and laid out by, and the saved position it was
-- placed from (false for the default spot); LayOutBar catches both up.
local anchor, placedFrom
-- The page switch, set up with the camp items (Forever only).
local toggle

-- The page the bar shows: "buffs" or "camp" (saved as nil or "camp").
local function CampOn() return toggle and ScarletUI.db.global.campReminderModule.enabled end
local function Page() return CampOn() and ScarletUI.db.global.remindersPage or "buffs" end

local function BarSpot()
    local position = ScarletUI.db.global.remindersPosition
    if position then return unpack(position, 1, 4) end
    -- The first icon at the screen's middle, whichever side it is on.
    if anchor == "RIGHT" then return "RIGHT", "CENTER", ICON_SIZE / 2, 150 end
    return "LEFT", "CENTER", -ICON_SIZE / 2, 150
end

local function PlaceBar()
    if InCombatLockdown() then return end
    local position = ScarletUI.db.global.remindersPosition
    -- The default spot depends on the anchor, so it must be the saved one.
    if not position then anchor = ScarletUI.db.global.remindersAnchor end
    placedFrom = position or false
    local point, relativePoint, x, y = BarSpot()
    bar:ClearAllPoints()
    bar:SetPoint(point, UIParent, relativePoint, x, y)
end

-- The position of `frame` (the bar, or its Edit Mode box) anchored by `side`
-- without moving it, or nil while it has no size on screen yet.
local function AnchoredPosition(side, frame)
    local left, right, top, bottom = frame:GetLeft(), frame:GetRight(), frame:GetTop(), frame:GetBottom()
    if not (left and right and top and bottom) then return nil end
    local point = frame:GetPoint(1)
    local vertical = point and (point:match("TOP") or point:match("BOTTOM")) or ""
    local width, height = UIParent:GetWidth(), UIParent:GetHeight()
    local x = side == "LEFT" and left or side == "RIGHT" and right - width or (left + right - width) / 2
    local y = vertical == "TOP" and top - height or vertical == "BOTTOM" and bottom or (top + bottom - height) / 2
    point = vertical .. (side == "CENTER" and "" or side)
    if point == "" then point = "CENTER" end
    return { point, point, x, y }
end

-- Resting areas hide the whole bar, but not while it is being dragged or from a
-- ready check until READY_CHECK_LINGER seconds after it. The icons keep updating
-- unseen, so the bar is right the moment it shows again.
local READY_CHECK_LINGER = 60
local moving, readyTimer
local function Quiet()
    return ScarletUI.db.global.remindersHideResting and not moving and not readyTimer and IsResting()
end

-- Lays the icons that show out on the bar or its Edit Mode sample, `first` leading,
-- and returns the width they take. They go from the anchored edge; Center lays them
-- out from the left and the bar's width keeps its middle still.
local function LayIcons(parent, icons, first)
    local side = anchor == "RIGHT" and "RIGHT" or "LEFT"
    local step, x = side == "RIGHT" and -1 or 1, 0
    local function Lay(icon)
        if not icon:IsShown() then return end
        icon:ClearAllPoints()
        icon:SetPoint(side, parent, side, x * step, 0)
        x = x + ICON_SIZE + BAR_GAP
    end
    if first then Lay(first) end
    for _, icon in ipairs(icons) do Lay(icon) end
    return math.max(ICON_SIZE, x - BAR_GAP)
end

local function LayOutBar()
    if InCombatLockdown() then return end
    local global = ScarletUI.db.global
    local wanted, position = global.remindersAnchor, global.remindersPosition or false
    if wanted ~= anchor or position ~= placedFrom then
        -- Only the bar's own position is converted; a replaced one is taken as it is.
        if position == placedFrom then global.remindersPosition = AnchoredPosition(wanted, bar) or global.remindersPosition end
        anchor = wanted
        PlaceBar()
    end
    local page, any, quiet = Page(), false, Quiet()
    for _, icon in ipairs(barIcons) do any = any or icon.active and not quiet end
    -- The switch leads the bar while either page has an icon to show.
    if toggle then
        toggle:SetShown(CampOn() and any)
        if toggle:IsShown() then toggle.Draw() end
    end
    for _, icon in ipairs(barIcons) do icon:SetShown(icon.active and not quiet and icon.page == page) end
    bar:SetWidth(LayIcons(bar, barIcons, toggle))
    if ScarletUI.editModeOpen then ScarletUI:UpdateEditModeBoxes("remindersBoxes") end
end

-- The page switch's label and icon: the page a click switches to.
local function ToggleFace()
    if Page() == "camp" then return "Buffs", SpellTexture(WELL_FED_NAME) end
    return "Camp", ItemTexture(CAMP_KIT)
end

local function BarShowing()
    for _, icon in ipairs(barIcons) do
        if icon:IsShown() then return true end
    end
    return toggle ~= nil and toggle:IsShown()
end

-- The Edit Mode sample: the first few reminders that are switched on, as plain
-- pictures, laid out as the bar's icons are.
local SAMPLE_ICONS = 3
local function DrawSample(sample)
    sample.icons = sample.icons or {}
    local count = 0
    local function Add(text, texture)
        count = count + 1
        local icon = sample.icons[count]
        if not icon then
            icon = ScarletUI:CreateIconButton(sample, ICON_SIZE)
            icon:EnableMouse(false)
            icon.label = icon:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
            icon.label:SetPoint("TOP", icon, "BOTTOM", 0, -4)
            sample.icons[count] = icon
        end
        icon.label:SetText(text)
        icon.texture:SetTexture(texture)
    end
    if CampOn() then Add(ToggleFace()) end
    local page, last = Page(), count + SAMPLE_ICONS
    for _, icon in ipairs(barIcons) do
        if count < last and icon.page == page and icon.On() then Add(icon.Face()) end
    end
    for index, icon in ipairs(sample.icons) do icon:SetShown(index <= count) end
    sample:SetSize(LayIcons(sample, sample.icons), ICON_SIZE)
    return sample:GetSize()
end

-- After a change to the bar's own settings.
function ScarletUI:UpdateRemindersBar()
    if bar then LayOutBar() end
end

-- `from` is what was dragged: the bar, or its Edit Mode box.
local function SaveBar(from)
    local point, _, relativePoint, x, y = from:GetPoint()
    local old = ScarletUI.db.global.remindersPosition
    local position = AnchoredPosition(anchor, from) or { point, relativePoint, x, y }
    -- Only moved up or down: x stays, even where the screen's edge holds back a sample
    -- wider than the bar.
    if old and old[1] == point and old[2] == relativePoint and old[3] == x then position = { point, relativePoint, x, y } end
    ScarletUI.db.global.remindersPosition = position
    PlaceBar()
end

local function ResetBar()
    ScarletUI.db.global.remindersPosition = nil
    PlaceBar()
end

-- In combat LayOutBar does nothing; each icon's update after it catches up.
local function OnBarEvent(_, event, _, seconds)
    if event ~= "PLAYER_UPDATE_RESTING" then
        if readyTimer then readyTimer:Cancel() end
        -- The check's own length counts too, in case its end is never heard.
        local length = event == "READY_CHECK" and (seconds or 30) or 0
        readyTimer = C_Timer.NewTimer(length + READY_CHECK_LINGER, function()
            readyTimer = nil
            LayOutBar()
        end)
    end
    LayOutBar()
end

local function CreateBar()
    bar, barIcons = CreateFrame("Frame", "ScarletUIReminders", UIParent), {}
    bar:SetSize(ICON_SIZE, ICON_SIZE)
    bar:SetMovable(true)
    bar:SetClampedToScreen(true)
    bar:SetScript("OnEvent", OnBarEvent)
    for _, event in ipairs({ "PLAYER_UPDATE_RESTING", "READY_CHECK", "READY_CHECK_FINISHED" }) do
        bar:RegisterEvent(event)
    end
    local global = ScarletUI.db.global
    anchor = global.remindersAnchor
    -- Each icon had its own position before they shared the bar; the food
    -- icon's, the one there was for longest, becomes the bar's.
    if global.xpFoodModule.position then
        global.remindersPosition, global.xpFoodModule.position = global.xpFoodModule.position, nil
    end
    ScarletUI.remindersBoxes = { { label = "Reminders", Spot = BarSpot, Save = SaveBar, Reset = ResetBar,
        Size = function() return bar:GetSize() end, Showing = BarShowing, Draw = DrawSample } }
end

-- Dragging any icon on the bar moves it; Ctrl-click puts it back.
local function MakeHandle(frame)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", function()
        moving = true
        bar:StartMoving()
    end)
    frame:SetScript("OnDragStop", function()
        bar:StopMovingOrSizing()
        SaveBar(bar)
        moving = nil
        LayOutBar() -- hides it now if a resting area was entered meanwhile
    end)
end

-- A plain button: it only changes which secure icons LayOutBar shows, which
-- waits for the end of combat. It shows the page a click switches to.
local function CreateToggle()
    toggle = ScarletUI:CreateIconButton(UIParent, ICON_SIZE, "ScarletUIRemindersPage")
    toggle:Hide()
    local label = toggle:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    label:SetPoint("TOP", toggle, "BOTTOM", 0, -4)
    function toggle.Draw()
        local text, texture = ToggleFace()
        label:SetText(text)
        toggle.texture:SetTexture(texture)
    end
    MakeHandle(toggle)
    toggle:RegisterForClicks("LeftButtonUp")
    toggle:SetScript("OnClick", function()
        if IsControlKeyDown() then return ResetBar() end
        ScarletUI.db.global.remindersPage = Page() == "buffs" and "camp" or nil
        LayOutBar()
    end)
    toggle:SetScript("OnEnter", function()
        GameTooltip:SetOwner(toggle, "ANCHOR_RIGHT")
        GameTooltip:SetText(Page() == "camp" and "Show buff reminders" or "Show camp items")
        GameTooltip:AddLine("Drag to move; Ctrl-click to reset.", 0.6, 0.6, 0.6, true)
        GameTooltip:Show()
    end)
end

-- A buff's time left, counting down in gold at the top of `parent`, an icon.
-- Not a secure frame, so it may change at any time; it hides with the icon.
-- `Set(seconds)` starts it; nil, or running out, hides it.
local function CreateTimeLeft(parent)
    local frame = CreateFrame("Frame", nil, parent)
    frame:SetAllPoints(parent)
    frame:Hide()
    local text, endsAt, last = frame:CreateFontString(nil, "OVERLAY", "NumberFontNormal"), 0, nil
    text:SetPoint("TOP", 0, -2)
    text:SetTextColor(1, 0.82, 0)
    local function Draw()
        local left = endsAt - GetTime()
        if left <= 0 then return frame:Hide() end
        local shown = left >= 60 and math.ceil(left / 60) .. "m" or math.ceil(left) .. "s"
        if shown ~= last then last = shown; text:SetText(shown) end
    end
    frame:SetScript("OnUpdate", Draw)
    function frame.Set(seconds)
        endsAt = seconds and GetTime() + seconds or 0
        frame:SetShown(seconds ~= nil)
        if seconds then Draw() end
    end
    return frame
end

-- One reminder icon on the bar. `spec` has the frame `name`, the `label` under it,
-- the tooltip lines `hint` and `pickHint`,
-- `Settings()` returning its saved table (enabled), `Find(settings, Recheck)`
-- returning the usable items, the one to show, the macro that uses it,
-- optionally a hint for it, nothing, and the seconds left on its buff when
-- it shows because that is low (LowLeft; `Recheck` goes to it), and
-- `Pick(settings, itemID)` for a click in the
-- list. `Picture()` returns the icon its Edit Mode sample shows. A `spell` spec casts a spell instead: its `Find` returns nothing, the
-- spell ID, the unit to cast it on, a hint, and a number for the corner;
-- right-click casts it and there is no list. A `spells` spec is item-like, but its
-- list and shown entries are spell IDs.
-- Optional: `TimeLeft(itemID)` returning the seconds left on a list entry's buff,
-- or nil when it isn't up or can't be read (the use spell's aura unless given),
-- `page` ("camp" for the camp page, "buffs" otherwise), `events`, `unitEvents`,
-- `OnEvent(event, ...)` returning true when no update should follow, and
-- `OnHide(combat)`, combat true when it hides for combat, and
-- `Use(itemID)` returning the macro that uses a list entry: a click in the list
-- then runs it, besides `Pick`, and a long list wraps into columns.
-- The icon gets `Place()`, `Update()`, and `items`, the list as last drawn.
local function CreateReminder(spec)
    bagIDs = nil -- a new icon's first update reads the bags
    -- An item's icon and stack count, with its item tooltip and hints below it.
    local function ItemButton(parent, hint, note, name, template)
        local button = ScarletUI:CreateIconButton(parent, ICON_SIZE, name, template)
        button.hint = hint
        button.count = button:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
        button.count:SetPoint("BOTTOMRIGHT", -2, 2)
        button:SetScript("OnEnter", function()
            GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
            if button.spellID then
                GameTooltip:SetSpellByID(button.spellID)
            else
                GameTooltip:SetHyperlink("item:" .. button.itemID)
            end
            GameTooltip:AddLine(button.hint, 0, 1, 0, true)
            if note then GameTooltip:AddLine(note, 0.6, 0.6, 0.6, true) end
            GameTooltip:Show()
        end)
        return button
    end

    -- `itemID` is a spell ID for a `spells` spec; Pick gets it either way.
    local function ShowItem(button, itemID)
        button.itemID = itemID
        if spec.spells then
            button.spellID = itemID
            button.texture:SetTexture(SpellTexture(itemID))
            button.count:SetText("")
            return
        end
        button.texture:SetTexture((select(5, GetItemInfoInstant(itemID))))
        button.count:SetText(GetItemCount(itemID))
    end

    -- Right-click runs the secure macro that uses the item shown.
    if not bar then CreateBar() end
    local icon = ItemButton(UIParent, spec.hint, nil,
        spec.name, "SecureActionButtonTemplate")
    barIcons[#barIcons + 1] = icon
    icon.items = {}
    icon:RegisterForClicks("AnyUp")
    icon:SetAttribute("useOnKeyDown", false)
    -- Right-click only; `spell` and `unit` apply to every button.
    icon:SetAttribute("type2", spec.spell and "spell" or "macro")
    local combat = InCombatLockdown()
    local label = icon:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    label:SetPoint("TOP", icon, "BOTTOM", 0, -4)
    label:SetText(spec.label)

    -- Left-click opens the usable items in the bags, stacked upward from the icon.
    local list = CreateFrame("Frame", nil, icon)
    list:SetAllPoints(icon)
    list:Hide()
    list:SetScript("OnHide", function() list:Hide() end) -- closed for good when the icon hides
    local listButtons, away = {}, 0
    -- The open list closes once the mouse has been off the items for a moment.
    list:SetScript("OnUpdate", function(_, elapsed)
        local over = icon:IsMouseOver()
        for _, button in ipairs(listButtons) do
            over = over or button:IsShown() and button:IsMouseOver()
        end
        away = over and 0 or away + elapsed
        if away >= LIST_CLOSE_DELAY then list:Hide() end
    end)

    local low = CreateTimeLeft(icon) -- while the icon shows for a low buff

    -- The time left on each entry of the open list whose buff is up. In combat,
    -- even before the lockdown, Forever's auras can't be trusted: none then.
    local function DrawTimes()
        local readable = not InCombatLockdown() and not UnitAffectingCombat("player")
        for index, itemID in ipairs(icon.items) do
            local left
            if readable and spec.TimeLeft then
                left = spec.TimeLeft(itemID)
            elseif readable then
                local name, spellID = GetItemSpell(itemID)
                if spellID then left = AuraLeft(select(2, UseBuff(spellID, name))) end
            end
            listButtons[index].time.Set(left)
        end
    end

    -- The timer that updates the icon when a buff turns low; the soonest asked for wins.
    local recheck, recheckAt
    local function Recheck(seconds)
        local at = GetTime() + seconds
        if recheck and recheckAt <= at then return end
        if recheck then recheck:Cancel() end
        recheck, recheckAt = C_Timer.NewTimer(seconds + 0.5, function() icon.Update() end), at
    end

    icon.Place = PlaceBar
    icon.page = spec.page or "buffs"
    icon.active = false
    local blind = false -- whether the last look met auras it couldn't read
    -- For the Edit Mode sample: whether it is switched on (and its spell known), and how it looks.
    function icon.On() return spec.Settings().enabled and (not icon.Known or icon.Known()) end
    function icon.Face() return spec.label, spec.Picture() end
    MakeHandle(icon)
    -- OnClick belongs to the secure template, so our clicks are read after it.
    icon:SetScript("PostClick", function(_, button)
        if button ~= "LeftButton" then return end
        if IsControlKeyDown() then return ResetBar() end
        if spec.spell then return end
        away = 0
        list:SetShown(not list:IsShown())
        if list:IsShown() then DrawTimes() end
    end)

    function icon.Update()
        -- Hidden on entering combat; nothing on a secure button may change until it ends.
        if combat or InCombatLockdown() then return end
        if recheck then recheck:Cancel() end
        recheck = nil
        local settings = spec.Settings()
        local items, shown, macro, hint, count, left
        unread = false
        -- The dead and ghosts cannot use items.
        if settings.enabled and not UnitIsDeadOrGhost("player") then
            items, shown, macro, hint, count, left = spec.Find(settings, Recheck)
        end
        blind = unread
        icon.items = items or {}
        -- Whether it has something to show; LayOutBar shows it on its page.
        icon.active = shown ~= nil
        left = shown and left or nil
        low.Set(left)
        LayOutBar()
        if not shown then
            list:Hide()
            if spec.OnHide then spec.OnHide() end
            return
        end
        icon.hint = hint or spec.hint
        if left then icon.hint = (icon.hint or "") .. "\nRunning low: it may not last another fight." end
        if spec.spell then
            -- `macro` is the unit here.
            icon.spellID = shown
            icon.texture:SetTexture(SpellTexture(shown))
            icon.count:SetText(count or "")
            icon:SetAttribute("spell", shown)
            icon:SetAttribute("unit", macro)
            return
        end
        ShowItem(icon, shown)
        icon:SetAttribute("macrotext2", macro)
        for index, itemID in ipairs(icon.items) do
            local button = listButtons[index]
            if not button then
                button = ItemButton(list, spec.pickHint, nil, nil, spec.Use and "SecureActionButtonTemplate")
                listButtons[index] = button
                local row = spec.Use and (index - 1) % LIST_COLUMN or index - 1
                button:SetPoint("BOTTOM", icon, "TOP", (index - 1 - row) / LIST_COLUMN * (ICON_SIZE + ICON_GAP),
                    ICON_GAP + row * (ICON_SIZE + ICON_GAP))
                button.applied = button:CreateTexture(nil, "OVERLAY")
                button.applied:SetTexture("Interface\\Buttons\\CheckButtonHilight")
                button.applied:SetBlendMode("ADD")
                button.applied:SetAllPoints()
                button.time = CreateTimeLeft(button)
                if spec.Use then
                    button:RegisterForClicks("AnyUp")
                    button:SetAttribute("useOnKeyDown", false)
                    button:SetAttribute("type", "macro")
                end
                -- A secure button's OnClick is its template's.
                button:SetScript(spec.Use and "PostClick" or "OnClick", function()
                    spec.Pick(spec.Settings(), button.itemID)
                    list:Hide()
                    icon.Update()
                end)
            end
            ShowItem(button, itemID)
            if spec.Use then button:SetAttribute("macrotext", spec.Use(itemID)) end
            button:Show()
            -- The highlight marks the item the icon shows and uses.
            button.applied:SetShown(itemID == shown)
        end
        for index = #icon.items + 1, #listButtons do listButtons[index]:Hide() end
        if list:IsShown() then DrawTimes() end
    end

    -- Hidden frames still receive events.
    icon:SetScript("OnEvent", function(_, event, ...)
        if event == "ADDON_RESTRICTION_STATE_CHANGED" then
            -- Fires after a restriction ends: auras may be readable again, and nothing
            -- else says so.
            local _, state = ...
            if blind and state == Enum.AddOnRestrictionState.Inactive then icon.Update() end
            return
        end
        Heard(icon, event)
        if event == "PLAYER_REGEN_DISABLED" then
            -- Fires before the combat lockdown, so the button can still hide.
            list:Hide()
            icon:Hide()
            -- Not shown again by another icon's layout until its own update after combat.
            icon.active = false
            moving = nil -- a drag cut short by combat may never report its end
            if toggle then toggle:Hide() end
            if spec.OnHide then spec.OnHide(true) end
            combat = true
            return
        elseif event == "PLAYER_REGEN_ENABLED" then
            combat = false
        elseif spec.OnEvent and spec.OnEvent(event, ...) then
            return
        end
        icon.Update()
    end)
    for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "BAG_UPDATE_DELAYED", "PLAYER_REGEN_DISABLED",
        "PLAYER_REGEN_ENABLED", "PLAYER_DEAD", "PLAYER_ALIVE", "PLAYER_UNGHOST" }) do
        icon:RegisterEvent(event)
    end
    if C_RestrictedActions then icon:RegisterEvent("ADDON_RESTRICTION_STATE_CHANGED") end
    for _, event in ipairs(spec.events or {}) do icon:RegisterEvent(event) end
    for _, event in ipairs(spec.unitEvents or {}) do icon:RegisterUnitEvent(event, "player") end
    return icon
end

-- The XP names (xpFoodModule, ScarletUIXPFood) are from when this was Forever's
-- XP food reminder; they stay so saved settings and positions carry over.
function ScarletUI:SetupXPFood()
    if self.xpFoodFrame then
        -- Setup reruns after a settings reset.
        self:PlaceXPFood()
        self:UpdateXPFood()
        return
    end
    if not (C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID) then return end

    -- When Well Fed is due, and whether the Food or Drink aura has been seen
    -- since: only an aura that was there and went means the meal was cut short.
    local icon, timer, wellFedAt, sawEating
    local function StopEating()
        wellFedAt, sawEating = nil, nil
        timer:Hide()
        timer:SetParent(icon)
    end

    icon = CreateReminder({
        name = "ScarletUIXPFood",
        label = "Food",
        hint = "Right-click to eat, left-click to choose.",
        pickHint = "Click to pick; click again for the best one.",
        Settings = function() return self.db.global.xpFoodModule end,
        Picture = function() return SpellTexture(WELL_FED_NAME) end,
        -- The buff foods the character can eat, highest required level first.
        Find = function(settings, Recheck)
            -- Out of combat the countdown rides on the icon again.
            timer:SetParent(icon)
            -- A meal cut short in combat, where the Food aura could not be read, ends now.
            if wellFedAt and sawEating and HasEatingAura() == false then StopEating() end
            local readable, aura = WellFedAura()
            if not readable then return end
            local left
            if aura then
                left = AuraLow(aura, Recheck)
                if not left then return end
            end
            local level = UnitLevel("player")
            local foods, shown = FindItems(function(itemID)
                local required = FoodLevel(itemID)
                return required and required <= level and required
            end, settings.food)
            return foods, shown, shown and "/use item:" .. shown, nil, nil, left
        end,
        -- Every food gives the one Well Fed, so they all show its time.
        TimeLeft = function() return (AuraLeft(select(2, WellFedAura()))) end,
        -- Clicking the picked food again goes back to the best one.
        Pick = function(settings, itemID)
            settings.food = settings.food ~= itemID and itemID or nil
        end,
        events = { "PLAYER_LEVEL_UP" },
        unitEvents = { "UNIT_AURA", "UNIT_SPELLCAST_SUCCEEDED" },
        OnEvent = function(event, _, _, spellID)
            if event == "UNIT_SPELLCAST_SUCCEEDED" then
                -- Eating a listed food (the player's own casts are not secret)
                -- starts the countdown, seen or not (resting hides the bar). The
                -- icon is inactive in combat, where nobody eats.
                for _, itemID in ipairs(icon.active and icon.items or {}) do
                    if select(2, GetItemSpell(itemID)) == spellID then
                        wellFedAt, sawEating = GetTime() + EAT_TIME, nil
                        timer:Show()
                        break
                    end
                end
                return true
            elseif event == "UNIT_AURA" and wellFedAt then
                -- An unknown answer (Forever, in combat) leaves it as it was; the
                -- countdown still ends at Well Fed.
                local eating = HasEatingAura()
                if eating then
                    sawEating = true
                elseif eating == false and sawEating then
                    StopEating()
                end
            end
        end,
        -- A meal under way keeps counting through combat, on UIParent while the
        -- secure icon is hidden; anchored to the icon, it stays where it was.
        OnHide = function(combat)
            if combat and wellFedAt then return timer:SetParent(UIParent) end
            StopEating()
        end,
    })
    self.xpFoodFrame = icon

    -- While a food is being eaten, the Well Fed icon counting down to the
    -- buff covers the food. Not a secure frame, so it may show, hide, and change
    -- parent at any time.
    timer = CreateFrame("Frame", nil, icon)
    timer:SetAllPoints(icon)
    timer:Hide()
    local buff = timer:CreateTexture(nil, "BACKGROUND")
    buff:SetAllPoints()
    buff:SetTexture(SpellTexture(WELL_FED[1]) or SpellTexture(WELL_FED_NAME)) -- every Well Fed shares the icon
    timer.text = timer:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
    timer.text:SetPoint("CENTER")
    timer:SetScript("OnUpdate", function()
        local left = wellFedAt - GetTime()
        if left <= 0 then return StopEating() end
        timer.text:SetText(math.ceil(left))
    end)

    function self:PlaceXPFood() icon.Place() end
    function self:UpdateXPFood() icon.Update() end
    icon.Place()
    icon.Update()
end

function ScarletUI:SetupWeaponReminder()
    if self.weaponReminderFrame then
        -- Setup reruns after a settings reset.
        self:PlaceWeaponReminder()
        self:UpdateWeaponReminder()
        return
    end
    -- Mists and Retail have other items, or none.
    local version = self:GetWoWVersion()
    if version ~= "FOREVER" and version ~= "VANILLA" and version ~= "TBC" then return end

    -- The hand the icon is for, and the timer for the next enchant to run out:
    -- nothing is known to fire when one does.
    local icon, slot, expiry
    icon = CreateReminder({
        name = "ScarletUIWeaponReminder",
        label = "Weapon",
        pickHint = "Click to pick; click again for the best one.",
        Settings = function() return self.db.global.weaponReminderModule end,
        Picture = function() return ItemTexture(2862) end, -- Rough Sharpening Stone
        -- The first hand holding a weapon with no temporary enchant that an
        -- enhancement in the bags fits, highest required level first.
        Find = function(settings, Recheck)
            if expiry then expiry:Cancel() end
            expiry = nil
            local enchanted, soonest, lows = WeaponEnchants(Recheck)
            if not enchanted then return end
            if soonest then expiry = C_Timer.NewTimer(soonest / 1000 + 1, icon.Update) end

            local level, _, class = UnitLevel("player"), UnitClass("player")
            -- A bare hand first, then one whose enchant is low.
            for pass = 1, 2 do for index, hand in ipairs(HANDS) do
                local weapon, subclass
                local left = pass == 2 and lows[index] or nil
                if pass == 1 and not enchanted[index] or left then weapon, subclass = Weapon(hand.slot) end
                if weapon then
                    local items, shown = FindItems(function(itemID)
                        local kind = ENHANCEMENTS[itemID]
                        if not kind or kind == "poison" and class ~= "ROGUE" then return end
                        if STONE_FITS[kind] and not STONE_FITS[kind][subclass] then return end
                        local required = select(5, GetItemInfo(itemID)) or 0
                        return required <= level and required
                    end, settings.items[hand.slot])
                    if shown then
                        slot = hand.slot
                        return items, shown, "/use item:" .. shown .. "\n/use " .. slot,
                            "Right-click to apply to your " .. hand.name .. ", left-click to choose.", nil, left
                    end
                end
            end end
        end,
        TimeLeft = function(itemID)
            return EnchantLeft(slot, function(enchant) return enchant == ENCHANTS[itemID] end)
        end,
        -- Picked per hand. Clicking the picked item again goes back to the best one.
        Pick = function(settings, itemID)
            settings.items[slot] = settings.items[slot] ~= itemID and itemID or nil
        end,
        events = { "PLAYER_EQUIPMENT_CHANGED", "PLAYER_LEVEL_UP" },
        unitEvents = { "UNIT_INVENTORY_CHANGED" },
    })
    self.weaponReminderFrame = icon

    function self:PlaceWeaponReminder() icon.Place() end
    function self:UpdateWeaponReminder() icon.Update() end
    icon.Place()
    icon.Update()
end

-- Elixirs and flasks are told by their item subclass, less the utility ones
-- below, and whether one is up by its use spell (GetItemSpell) among the
-- player's auras: by spell ID, or by that spell's name, which ranks of one
-- buff share.
local CONSUMABLE, ELIXIR, FLASK = 0, 2, 3

-- Elixirs and flasks with no stat or combat buff, never offered. Nothing in
-- the item data tells them apart, so they are listed by item ID.
local NOT_BUFFS = {
    [8529] = true,  -- Noggenfogger Elixir
    [5996] = true,  -- Elixir of Water Breathing
    [18294] = true, -- Elixir of Greater Water Breathing
    [8827] = true,  -- Elixir of Water Walking
    [9197] = true,  -- Elixir of Dream Vision
    [3828] = true,  -- Elixir of Detect Lesser Invisibility
    [9154] = true,  -- Elixir of Detect Undead
    [9233] = true,  -- Elixir of Detect Demon
    [10592] = true, -- Catseye Elixir
    [6662] = true,  -- Elixir of Giant Growth
    [3386] = true,  -- Elixir of Poison Resistance
    [22823] = true, -- Elixir of Camouflage
    [13506] = true, -- Flask of Petrification
}

-- [item ID] = { spell, buff, flask, level, ilvl } for an elixir or flask, or
-- false for anything else. Not stored while the item's data is still loading.
local elixirInfo = {}
local function ElixirInfo(itemID)
    if elixirInfo[itemID] ~= nil then return elixirInfo[itemID] end
    local _, _, _, _, _, classID, subclassID = GetItemInfoInstant(itemID)
    if NOT_BUFFS[itemID] or classID ~= CONSUMABLE or subclassID ~= ELIXIR and subclassID ~= FLASK then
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

-- Strongest first: the required level, then the item level, then the item ID.
local function Stronger(a, b)
    if a.level ~= b.level then return a.level > b.level end
    if a.ilvl ~= b.ilvl then return a.ilvl > b.ilvl end
    return a.id < b.id
end

-- The item IDs to drink among `elixirs` (all flasks or all elixirs: { id, buff,
-- flask, level, ilvl, active, low, refused, blocked }), next first: of those
-- giving the same buff only the strongest counts (a stronger buff that blocks
-- it blocks the weaker ones too), and none that is blocked or whose buff is up
-- and not low. Only one flask is active at a time (a second replaces it), so
-- none while one is up (`flaskUp`: one not in the list), and only the low one
-- while that is low. Not refused first, then missing before low, then the
-- strongest.
-- ponytail: elixirs that overwrite each other (battle and guardian on later
-- clients) can take turns being shown; remember what was drunk if that matters.
local function MissingElixirs(elixirs, flaskUp)
    local strongest, lowFlask = {}, false
    for _, item in ipairs(elixirs) do
        local other = strongest[item.buff]
        if not other or Stronger(item, other) then strongest[item.buff] = item end
        flaskUp = flaskUp or item.flask and item.active
        lowFlask = lowFlask or item.flask and item.low and true
    end
    local list = {}
    for _, item in pairs(strongest) do
        if not (item.active or item.blocked or item.flask and (flaskUp or lowFlask and not item.low)) then list[#list + 1] = item end
    end
    table.sort(list, function(a, b)
        if a.refused ~= b.refused then return not a.refused end
        if not a.low ~= not b.low then return not a.low end
        return Stronger(a, b)
    end)
    for index, item in ipairs(list) do list[index] = item.id end
    return list
end

-- Elixirs whose use failed for any other reason, by item ID. Shared by the
-- flask and elixir icons, as is the rest here.
local refused = {}

-- What blocks an elixir: the game gives no data for it, so it is learned from
-- its refusal ("A more powerful spell is already active"). [elixir's use spell]
-- = a list of sets, each the buffs (spell IDs) that were up at one refusal, one
-- of them the blocker. The elixir is blocked while all of any one set are up, so
-- it comes back when the blocker ends. Another buff ending brings it back too
-- early; the next refusal then adds the smaller set. Sets are never combined:
-- the blocker can be a different buff each time. Kept for the session.
local blockers = {}
-- The last spell that failed, when, and when the game last gave that message.
-- The two events come in either order, on Forever not always at once.
local failedSpell, failedAt, bouncedAt
local REFUSAL_WINDOW = 0.5

-- Whether the message was about the last spell that failed.
local function Refused()
    return failedAt and bouncedAt and math.abs(failedAt - bouncedAt) <= REFUSAL_WINDOW
end

-- Whether every buff of `set` is in `other`.
local function Within(set, other)
    for spellID in pairs(set) do
        if not other[spellID] then return false end
    end
    return true
end

-- The player's buffs by spell ID, or nil when one can't be read.
local function PlayerBuffs()
    local buffs = {}
    for index = 1, 255 do
        local readable, aura = ReadAura("GetAuraDataByIndex", "player", index, "HELPFUL")
        if not readable then return end
        if not aura then break end
        if IsSecret(aura.spellId) then
            unread = true
            return
        end
        buffs[aura.spellId] = aura
    end
    return buffs
end

-- After either event: learns from the refusal once both are in; true when it
-- did. Buffs that can't be read teach nothing: a blocker missing from the set
-- would keep the elixir back after it ended.
local function LearnBlockers()
    if not Refused() then return end
    if InCombatLockdown() or UnitAffectingCombat("player") or not C_UnitAuras.GetAuraDataByIndex then return end
    local present = PlayerBuffs()
    if not present or not next(present) then return end
    local sets = blockers[failedSpell] or {}
    blockers[failedSpell] = sets
    for index = #sets, 1, -1 do
        if Within(sets[index], present) then return true end -- known already
        if Within(present, sets[index]) then table.remove(sets, index) end -- the new one says more
    end
    sets[#sets + 1] = present
    return true
end

-- For an icon whose items are `infos` ([item ID] = { spell }, or false), on
-- UI_ERROR_MESSAGE and UNIT_SPELLCAST_FAILED: notes a failed use of one of them.
-- True when the event was about none.
local function OnUseFailed(infos, event, message, spellID)
    if event == "UI_ERROR_MESSAGE" then
        if IsSecret(message) or not message or message ~= SPELL_FAILED_AURA_BOUNCED then return true end
        bouncedAt = GetTime()
        if not Refused() then return true end
    else
        -- The player's own casts are not secret; checked all the same.
        if IsSecret(spellID) then failedAt = nil return true end
        -- A message that already went with another spell is not about this one.
        if spellID ~= failedSpell and Refused() then bouncedAt = nil end
        failedSpell, failedAt = spellID, GetTime()
    end
    local any, learned = false, false
    for itemID, info in pairs(infos) do
        if info and info.spell == failedSpell then
            if not any then any, learned = true, LearnBlockers() end
            -- A blocked one keeps its place in line for when the buff ends.
            refused[itemID] = not learned or nil
        end
    end
    return not any
end

-- Whether a stronger buff blocks the elixir; `aura` is its own buff, if up.
-- Buffs up beside its own don't block it. One that can't be read counts as still up.
local function Blocked(elixir, aura)
    local sets, blocked = blockers[elixir.spell], false
    if not sets then return false end
    local ownUp = aura and not IsSecret(aura.spellId) and aura.spellId == elixir.spell
    for index = #sets, 1, -1 do
        local set, all = sets[index], true
        local beside = ownUp and not set[elixir.spell]
        for spellID in pairs(set) do
            local readable, other = ReadAura("GetPlayerAuraBySpellID", spellID)
            local up = not readable or other ~= nil
            if beside and other then set[spellID] = nil end
            all = all and up
        end
        if not next(set) then table.remove(sets, index) end
        blocked = blocked or all and not beside
    end
    return blocked
end

-- On TBC and later a flask counts as a battle and a guardian elixir, so a
-- flask and elixirs replace each other; on Era and Forever they stack.
local function FlasksReplaceElixirs()
    local version = ScarletUI:GetWoWVersion()
    return version ~= "VANILLA" and version ~= "FOREVER"
end

-- The flasks (`flask` true) or elixirs in the bags to drink, next first, or nil
-- while a buff can't be told; `loading` is filled with the items whose data is
-- still loading, `low` with the seconds left on those whose buff is low
-- (`Recheck` goes to LowLeft). One up but low counts as up for the other
-- kind. Where a flask replaces elixirs the bar never asks for both: no
-- flask while an elixir is up, and no elixir while a flask is up or one is to
-- drink.
local function Drinkable(flask, loading, low, Recheck)
    local level = UnitLevel("player")
    wipe(loading)
    wipe(low)
    local ids = FindItems(function(itemID)
        local info = ElixirInfo(itemID)
        if info == nil then loading[itemID] = true end
        return info and info.level <= level and 0
    end)
    local exclusive = FlasksReplaceElixirs()
    -- [is a flask] = its kind in the bags, whether one of the kind is up, and
    -- whether one is up and not low.
    local kinds, up, inBags = { [true] = {}, [false] = {} }, { [true] = false, [false] = false }, {}
    local healthy = { [true] = false, [false] = false }
    for _, itemID in ipairs(ids) do
        local info = elixirInfo[itemID]
        local active, aura = UseBuff(info.spell, info.buff)
        if active == nil then return end
        if active then refused[itemID] = nil end
        local left = active and AuraLow(aura, Recheck)
        if left then low[itemID] = left end
        local list = kinds[info.flask]
        list[#list + 1] = {
            id = itemID, buff = info.buff, flask = info.flask, level = info.level, ilvl = info.ilvl,
            active = active and not left, low = left, refused = refused[itemID] or false,
            blocked = Blocked(info, aura),
        }
        inBags[itemID] = true
        up[info.flask] = up[info.flask] or active
        healthy[info.flask] = healthy[info.flask] or active and not left
    end
    -- One seen this session can be up with none left in the bags.
    for itemID, info in pairs(elixirInfo) do
        if info and not inBags[itemID] and (info.flask or exclusive) then
            local active = UseBuff(info.spell, info.buff)
            if active == nil then return end
            -- Low or not: there is none in the bags to refresh it with.
            up[info.flask] = up[info.flask] or active
            healthy[info.flask] = healthy[info.flask] or active
        end
    end
    local flasks = MissingElixirs(kinds[true], healthy[true])
    if exclusive and up[false] then flasks = {} end
    if flask then return flasks end
    -- A flask to drink holds the elixirs back only while its icon is switched on.
    if exclusive and (up[true] or #flasks > 0 and ScarletUI.db.global.flaskReminderModule.enabled) then return {} end
    return MissingElixirs(kinds[false], false)
end

-- The flask or elixir icon: the next one in the bags whose buff is missing;
-- drinking it shows the one after. Elixirs a stronger buff blocks are left out;
-- those that failed otherwise go to the back of the line until their buff is seen.
local function CreateDrinkReminder(flask)
    local kind = flask and "Flask" or "Elixir"
    -- Items whose data was loading at this icon's last look, by item ID, and
    -- the seconds left on those whose buff is low.
    local loading, low = {}, {}
    return CreateReminder({
        name = "ScarletUI" .. kind .. "Reminder",
        label = kind,
        hint = "Right-click to drink, left-click to choose.",
        pickHint = "Click to pick; click again for the next one.",
        Settings = function() return ScarletUI.db.global[kind:lower() .. "ReminderModule"] end,
        Picture = function() return ItemTexture(flask and 13510 or 13452) end, -- Flask of the Titans, Elixir of the Mongoose
        Find = function(settings, Recheck)
            -- Forever can answer a plain nil for an aura while the player is
            -- in combat but not yet locked down: wait for combat to end.
            if issecretvalue and UnitAffectingCombat("player") then return end
            local items = Drinkable(flask, loading, low, Recheck)
            if not items then return end
            local shown = items[1]
            for _, itemID in ipairs(items) do
                if itemID == settings.item then shown = itemID end
            end
            return items, shown, shown and "/use item:" .. shown, nil, nil, shown and low[shown]
        end,
        -- Clicking the picked one again goes back to the next in line.
        Pick = function(settings, itemID)
            settings.item = settings.item ~= itemID and itemID or nil
        end,
        events = { "PLAYER_LEVEL_UP", "GET_ITEM_INFO_RECEIVED", "UI_ERROR_MESSAGE" },
        unitEvents = { "UNIT_AURA", "UNIT_SPELLCAST_FAILED" },
        OnEvent = function(event, arg, message, spellID)
            -- Only an item that was loading at the last look.
            if event == "GET_ITEM_INFO_RECEIVED" then return IsSecret(arg) or not loading[arg] end
            if event == "UI_ERROR_MESSAGE" or event == "UNIT_SPELLCAST_FAILED" then
                return OnUseFailed(elixirInfo, event, message, spellID)
            end
        end,
    })
end

function ScarletUI:SetupFlaskReminder()
    -- Flasks were on the elixir icon: its switch carries over once. After a
    -- reset (the icon is already there) both are at their defaults: nothing to
    -- carry, and nothing to carry at the next login either.
    local settings = self.db.global.flaskReminderModule
    if not settings.split then
        if not self.flaskReminderFrame then settings.enabled = self.db.global.elixirReminderModule.enabled end
        settings.split = true
    end
    if self.flaskReminderFrame then
        -- Setup reruns after a settings reset.
        self:PlaceFlaskReminder()
        self:UpdateFlaskReminder()
        return
    end
    if not (C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID) then return end
    local icon = CreateDrinkReminder(true)
    self.flaskReminderFrame = icon
    function self:PlaceFlaskReminder() icon.Place() end
    function self:UpdateFlaskReminder() icon.Update() end
    icon.Place()
    icon.Update()
end

function ScarletUI:SetupElixirReminder()
    if self.elixirReminderFrame then
        -- Setup reruns after a settings reset.
        self:PlaceElixirReminder()
        self:UpdateElixirReminder()
        return
    end
    if not (C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID) then return end
    local icon = CreateDrinkReminder(false)
    self.elixirReminderFrame = icon
    function self:PlaceElixirReminder() icon.Place() end
    function self:UpdateElixirReminder() icon.Update() end
    icon.Place()
    icon.Update()
end

-- Dragonbreath Chili: its use spell is the buff itself, 10 minutes, under this ID
-- on every client (wago.tools' ItemEffect and Spell tables for Era, TBC and
-- Forever, Spell alone for Mists and Retail; December 2026). Forever's flags on
-- it are those of an ordinary shown buff, so out of combat it should read like
-- an elixir's; not checked in game.
local CHILI, CHILI_BUFF = 12217, 15852

-- The Reminders page switched off before an icon existed never turned it off:
-- done here once, to come back on with the page (SetSettingsPageEnabled). `key`
-- is its switch's option key.
local function FollowPage(settings, key)
    if settings.carried then return end
    local masters = ScarletUI.db.global.settingsMasters
    local restore = masters and masters.remindersSettings
    if restore and settings.enabled then restore[key], settings.enabled = true, false end
    settings.carried = true
end

function ScarletUI:SetupChiliReminder()
    FollowPage(self.db.global.chiliReminderModule, "chili")
    if self.chiliReminderFrame then
        -- Setup reruns after a settings reset.
        self:PlaceChiliReminder()
        self:UpdateChiliReminder()
        return
    end
    if not (C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID) then return end
    local icon = CreateReminder({
        name = "ScarletUIChiliReminder",
        label = "Chili",
        hint = "Right-click to eat.",
        Settings = function() return self.db.global.chiliReminderModule end,
        Picture = function() return ItemTexture(CHILI) end,
        Find = function(_, Recheck)
            -- As for elixirs: Forever can answer a plain nil once combat starts.
            if issecretvalue and UnitAffectingCombat("player") then return end
            local level = UnitLevel("player")
            local _, shown = FindItems(function(itemID)
                return itemID == CHILI and (select(5, GetItemInfo(itemID)) or 0) <= level and 0
            end)
            if not shown then return end
            local up, aura = UseBuff(CHILI_BUFF, SpellName(CHILI_BUFF))
            if up == nil then return end
            local left = up and AuraLow(aura, Recheck)
            if up and not left then return end
            -- One item, so nothing to choose from: no list.
            return nil, shown, "/use item:" .. shown, nil, nil, left or nil
        end,
        events = { "PLAYER_LEVEL_UP" },
        unitEvents = { "UNIT_AURA" },
    })
    self.chiliReminderFrame = icon
    function self:PlaceChiliReminder() icon.Place() end
    function self:UpdateChiliReminder() icon.Update() end
    icon.Place()
    icon.Update()
end

-- The other lasting consumables: { item, its buff's spell, its group },
-- in the order they are asked for (a group's strongest first). Two buffs that share
-- a group replace each other, so only one is asked for.
--
-- Source: the clients' ItemSparse, ItemEffect, SpellEffect, SpellDuration and Spell
-- tables on wago.tools (Era 1.15.9, TBC 2.5.6, Mists 5.5.4, Forever 1.60.1, Retail
-- 12.1.7; December 2026), not checked in game. No table says which buffs replace
-- each other on Era and Forever, so there a group is a stat two buffs both raise
-- (raidfold's Forever stacking list: elixirs stack unless they raise the same stat).
-- Three kinds go by themselves whatever they raise:
--   zanza    "You can only have the effect of one Zanza potion at a time" (spell text).
--   blasted  the Blasted Lands five: one at a time, beside elixirs and jujus (raidfold).
--   drink    the stat drinks: one at a time (raidfold, Nostalrius' forum), beside
--            food. Kreeg's Stout Beatdown may stack with the others, unconfirmed:
--            asking for one drink only is the safe side. They have their own icon
--            (SetupDrinkReminder); the other groups share one.
-- From TBC on the spell texts call most of these Battle or Guardian Elixirs: see KINDS.
-- Not known: whether a Zanza potion or a drink stacks with a scroll of the same stat
-- (counted as yes), and a single resistance with an all-resistance flask (as no).
-- One a class buff keeps off, as Arcane Intellect may a Scroll of Intellect, is
-- learned from the game's refusal (LearnBlockers).
-- Left out: 5-minute potions, holiday food, and what lasts seconds (Juju Flurry, Escape).
local OTHERS, otherCount = {}, 0 -- [item ID] = { spell, group, order, scroll }
local function AddOther(itemID, spellID, group, scroll)
    otherCount = otherCount + 1
    OTHERS[itemID] = { spell = spellID, group = group, order = otherCount, scroll = scroll }
end
for _, item in ipairs({
    { 12451, 16323, "str" },       -- Juju Power
    { 12460, 16329, "ap" },        -- Juju Might
    { 12820, 17038, "ap" },        -- Winterfall Firewater
    { 246948, 17038, "ap" },       -- Distilled Firewater (Forever)
    { 12458, 16327, "int" },       -- Juju Guile
    { 8410, 10667, "blasted" },    -- R.O.I.D.S.
    { 8412, 10669, "blasted" },    -- Ground Scorpok Assay
    { 8411, 10668, "blasted" },    -- Lung Juice Cocktail
    { 8423, 10692, "blasted" },    -- Cerebral Cortex Compound
    { 8424, 10693, "blasted" },    -- Gizzard Gum
    { 20079, 24382, "zanza" },     -- Spirit of Zanza
    { 20080, 24417, "zanza" },     -- Sheen of Zanza
    { 9088, 11371, "arthas" },     -- Gift of Arthas
    { 191280, 370336, "spore" },   -- Fungal Spore Cluster (Era, Forever)
    { 5206, 5665, "damage" },      -- Bogling Root
    { 12457, 16325, "frost" },     -- Juju Chill
    { 12455, 16326, "fire" },      -- Juju Ember
    { 227286, 460332, "drink" },   -- Warmed Rumsey Rum with Cream (Era, Forever)
    { 21151, 25804, "drink" },     -- Rumsey Rum Black Label
    { 17048, 20875, "drink" },     -- Rumsey Rum
    { 21114, 25722, "drink" },     -- Rumsey Rum Dark
    { 287972, 25722, "drink" },    -- Rumsey Rum Dark (Forever)
    { 18269, 22789, "drink" },     -- Gordok Green Grog
    { 20709, 25037, "drink" },     -- Rumsey Rum Light
    { 18284, 22790, "drink" },     -- Kreeg's Stout Beatdown
}) do AddOther(unpack(item)) end
-- Scrolls, highest rank first: IX to I (Era and Forever have I to IV, TBC V).
for _, scroll in ipairs({
    { "armor", { 63308, 89344, 43468, 58453, 43467, 58452, 33459, 43196, 27500, 33079, 10305, 12175, 4421, 8095, 1478, 8094, 3013, 8091 } },
    { "sta", { 63306, 89345, 37094, 48102, 37093, 48101, 33461, 43198, 27502, 33081, 10307, 12178, 4422, 8101, 1711, 8100, 1180, 8099 } },
    { "str", { 63304, 89346, 43466, 58449, 43465, 58448, 33462, 43199, 27503, 33082, 10310, 12179, 4426, 8120, 2289, 8119, 954, 8118 } },
    { "agi", { 63303, 89343, 43464, 58451, 43463, 58450, 33457, 43194, 27498, 33077, 10309, 12174, 4425, 8117, 1477, 8116, 3012, 8115 } },
    { "int", { 63305, 89347, 37092, 48100, 37091, 48099, 33458, 43195, 27499, 33078, 10308, 12176, 4419, 8098, 2290, 8097, 955, 8096 } },
    { "spi", { 63307, 89342, 37098, 48104, 37097, 48103, 33460, 43197, 27501, 33080, 10306, 12177, 4424, 8114, 1712, 8113, 1181, 8112 } },
}) do
    for index = 1, #scroll[2], 2 do AddOther(scroll[2][index], scroll[2][index + 1], scroll[1], true) end
end

-- Items that give no buff on a client: plain alcohol there.
local NOT_THERE = {
    MOP = { [21151] = true },
    RETAIL = { [21151] = true, [17048] = true, [21114] = true, [20709] = true },
}

-- The groups of buffs that no item above gives: elixirs and flasks by the stats they
-- raise (Era, Forever, TBC), and Swiftness of Zanza. Same source.
local RIVALS = {
    str = { 2367, 3164, 8212, 11405, 17537, 28490, 33726, 1250984, 1250985, 1250986 },
    agi = { 2374, 3160, 11328, 11334, 17538, 28497, 33726, 1213904, 1250918, 1250985 },
    int = { 3166, 11396, 17535, 33726, 39627, 1250918, 1250940, 1250988, 1250989, 1327736 },
    sta = { 17537, 33726, 1213901, 1293740, 1293741, 1293742, 1293743 },
    spi = { 17535, 33726, 39627, 1250941, 1250974, 1250976, 1250978, 1250979, 1250981 },
    armor = { 673, 3220, 11348, 11349, 28502, 1213917, 1250920 },
    ap = { 28520, 33720, 446228, 1213897 },
    damage = { 1245249 },
    frost = { 17629, 27652, 42735 }, -- all resistances
    fire = { 17629, 27652, 42735 },
    zanza = { 24383 },
}
-- TBC and later: one battle and one guardian elixir at a time, a flask being both.
-- Told by the word in each spell's text in the TBC, Mists and Retail tables. A flask
-- or elixir in none of these counts as both. Retail's phials say neither and are left
-- out: one that is up with none left in the bags is not seen.
local KINDS = {
    battle = {
        2367, 2374, 3160, 3164, 7844, 8212, 10667, 10669, 11328, 11334, 11390, 11405, 11406, 11474, 16323,
        16329, 17038, 17537, 17538, 17539, 21920, 24363, 26276, 28490, 28491, 28493, 28497, 28501, 28503,
        33720, 33721, 33726, 38954, 45373, 53746, 53747, 53748, 53749, 53764, 54452, 54494, 60340, 60341,
        60344, 60346, 63729, 79468, 79474, 79477, 79481, 79632, 79635, 80532, 105682, 105683, 105684,
        105685, 105686, 105688, 109933, 134870, 185480, 185481, 185482, 185483, 185485, 243227,
    },
    guardian = {
        673, 2378, 3219, 3220, 3222, 3223, 3593, 10668, 10692, 11319, 11348, 11349, 11371, 16325, 16326,
        16327, 24361, 24383, 24417, 28502, 28514, 39625, 39626, 39628, 53751, 53763, 60343, 60347, 79480,
        105681, 105687, 134873, 175841, 185474, 185475, 185476, 185477,
    },
    both = {
        17624, 17626, 17627, 17628, 17629, 28518, 28519, 28520, 28521, 28540, 40567, 40568, 40572, 40573,
        40575, 40576, 41608, 41609, 41610, 41611, 42735, 46837, 46839, 53752, 53755, 53758, 53760, 54212,
        79469, 79470, 79471, 79472, 94160, 105617, 105689, 105691, 105693, 105694, 105696, 156064, 156070,
        156071, 156073, 156077, 156079, 156080, 156084, 185464, 185470, 185471, 185472, 185478, 185479,
        185484, 188031, 188033, 188034, 188035, 251836, 251837, 251838, 251839, 298836, 298837, 298839,
        298841, 307185, 307187, 371204, 379076,
    },
    -- Guardian elixirs on TBC, battle elixirs since: Elixir of Wisdom, Greater Intellect,
    -- the Sages, Major Mageblood, Draenic Wisdom, Spirit of Zanza, Gizzard Gum.
    moved = { 3166, 11396, 17535, 28509, 39627, 24382, 10693 },
}
-- Scrolls are elixirs from Mists on only.
local SCROLL_KINDS = { armor = "guardian", sta = "guardian", str = "battle", agi = "battle", int = "battle", spi = "battle" }
local BOTH = { "battle", "guardian" }

-- [buff's spell ID] = the groups it is in on this client.
local function BuffGroups()
    local groups = {}
    local function Add(spellID, group)
        groups[spellID] = groups[spellID] or {}
        table.insert(groups[spellID], group)
    end
    for _, info in pairs(OTHERS) do Add(info.spell, info.group) end
    for group, spells in pairs(RIVALS) do
        for _, spellID in ipairs(spells) do Add(spellID, group) end
    end
    if not FlasksReplaceElixirs() then return groups end
    local tbc = ScarletUI:GetWoWVersion() == "TBC"
    for kind, spells in pairs(KINDS) do
        for _, spellID in ipairs(spells) do
            if kind == "both" then
                Add(spellID, "battle")
                Add(spellID, "guardian")
            else
                Add(spellID, kind == "moved" and (tbc and "guardian" or "battle") or kind)
            end
        end
    end
    if not tbc then
        for _, info in pairs(OTHERS) do
            if info.scroll then Add(info.spell, SCROLL_KINDS[info.group]) end
        end
    end
    return groups
end

-- The usable OTHERS in the bags, in their order: only the drinks, or all but them.
-- `loading` is filled with the items whose data is still loading.
local function OtherItems(drinks, loading)
    wipe(loading)
    local level, missing = UnitLevel("player"), NOT_THERE[ScarletUI:GetWoWVersion()] or {}
    return (FindItems(function(itemID)
        local info = OTHERS[itemID]
        if not info or missing[itemID] or (info.group == "drink") ~= drinks then return end
        local name, _, _, _, required = GetItemInfo(itemID)
        if not name then loading[itemID] = true end
        return name and (required or 0) <= level and -info.order
    end))
end

local function UseOnSelf(itemID) return "/use [@player] item:" .. itemID end

-- The seconds left on an OTHERS item's buff, by the buff's own spell: ranks of a
-- scroll share its name.
local function OtherTimeLeft(itemID)
    return (AuraLeft(select(2, ReadAura("GetPlayerAuraBySpellID", OTHERS[itemID].spell))))
end

function ScarletUI:SetupDrinkReminder()
    -- Drinks were on the other consumables' icon: its pick and its switch carry
    -- over once, with what the switch goes back to while the page is off.
    local settings, shared = self.db.global.drinkReminderModule, self.db.global.otherConsumablesModule
    if not settings.carried then
        settings.item, shared.items.drink = shared.items.drink, nil
        if not shared.enabled then
            local masters = self.db.global.settingsMasters
            local restore = masters and masters.remindersSettings
            if restore then restore.drinks = restore.otherConsumables end
            settings.enabled = false
        end
    end
    FollowPage(settings, "drinks")
    if self.drinkReminderFrame then
        -- Setup reruns after a settings reset.
        self:PlaceDrinkReminder()
        self:UpdateDrinkReminder()
        return
    end
    if not (C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID and C_UnitAuras.GetAuraDataByIndex) then return end

    local loading = {} -- items whose data was loading at the last look
    local icon = CreateReminder({
        name = "ScarletUIDrinkReminder",
        label = "Drink",
        hint = "Right-click to drink, left-click to choose.",
        pickHint = "Click to drink.",
        Settings = function() return self.db.global.drinkReminderModule end,
        Picture = function() return ItemTexture(21151) end, -- Rumsey Rum Black Label
        Find = function(settings, Recheck)
            -- As for elixirs: Forever can answer a plain nil once combat starts.
            if issecretvalue and UnitAffectingCombat("player") then return end
            local items = OtherItems(true, loading)
            if #items == 0 then return end
            local buffs = PlayerBuffs()
            if not buffs then return end
            for _, itemID in ipairs(items) do
                if buffs[OTHERS[itemID].spell] then refused[itemID] = nil end
            end
            -- Any drink up and not low will do, in the bags or not.
            local low
            for _, info in pairs(OTHERS) do
                local aura = info.group == "drink" and buffs[info.spell]
                if aura then
                    local left = AuraLow(aura, Recheck)
                    if not left then return items end
                    low = left
                end
            end
            -- Not refused first, then the one picked, then the strongest.
            local shown, best
            for index, itemID in ipairs(items) do
                local info = OTHERS[itemID]
                if not Blocked(info, buffs[info.spell]) then
                    local rank = index + (settings.item ~= itemID and 1000 or 0) + (refused[itemID] and 2000 or 0)
                    if not best or rank < best then shown, best = itemID, rank end
                end
            end
            return items, shown, shown and UseOnSelf(shown), nil, nil, low
        end,
        TimeLeft = OtherTimeLeft,
        Use = UseOnSelf,
        -- The one used is asked for next time.
        Pick = function(settings, itemID) settings.item = itemID end,
        events = { "PLAYER_LEVEL_UP", "GET_ITEM_INFO_RECEIVED", "UI_ERROR_MESSAGE" },
        unitEvents = { "UNIT_AURA", "UNIT_SPELLCAST_FAILED" },
        OnEvent = function(event, arg, message, spellID)
            if event == "GET_ITEM_INFO_RECEIVED" then return IsSecret(arg) or not loading[arg] end
            if event == "UI_ERROR_MESSAGE" or event == "UNIT_SPELLCAST_FAILED" then
                return OnUseFailed(OTHERS, event, message, spellID)
            end
        end,
    })
    self.drinkReminderFrame = icon
    function self:PlaceDrinkReminder() icon.Place() end
    function self:UpdateDrinkReminder() icon.Update() end
    icon.Place()
    icon.Update()
end

function ScarletUI:SetupOtherConsumables()
    FollowPage(self.db.global.otherConsumablesModule, "otherConsumables")
    if self.otherConsumablesFrame then
        -- Setup reruns after a settings reset.
        self:PlaceOtherConsumables()
        self:UpdateOtherConsumables()
        return
    end
    if not (C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID and C_UnitAuras.GetAuraDataByIndex) then return end

    local groups, exclusive = BuffGroups(), FlasksReplaceElixirs()
    -- Items whose data was loading at the last look: these, and the flask and elixir icons'.
    local loading, drinkLoading = {}, { [true] = {}, [false] = {} }
    local function Mark(set, spellID, drink)
        for _, group in ipairs(groups[spellID] or drink and exclusive and BOTH or {}) do set[group] = true end
    end
    local function In(set, spellID)
        for _, group in ipairs(groups[spellID]) do
            if set[group] then return true end
        end
        return false
    end

    local icon = CreateReminder({
        name = "ScarletUIOtherConsumables",
        label = "Other",
        hint = "Right-click to use on yourself, left-click to choose.",
        pickHint = "Click to use on yourself.",
        Settings = function() return self.db.global.otherConsumablesModule end,
        Picture = function() return ItemTexture(12451) end, -- Juju Power
        Find = function(settings, Recheck)
            -- As for elixirs: Forever can answer a plain nil once combat starts.
            if issecretvalue and UnitAffectingCombat("player") then return end
            local items = OtherItems(false, loading)
            if #items == 0 then return end
            local buffs = PlayerBuffs()
            if not buffs then return end
            -- The groups the flask and elixir icons ask for something in, which
            -- leaves it to them, and those with a buff up.
            local asked, up = {}, {}
            for _, flask in ipairs({ true, false }) do
                if self.db.global[flask and "flaskReminderModule" or "elixirReminderModule"].enabled then
                    local drinks = Drinkable(flask, drinkLoading[flask], {}, Recheck)
                    if not drinks then return end
                    for _, itemID in ipairs(drinks) do Mark(asked, elixirInfo[itemID].spell, true) end
                end
            end
            for spellID in pairs(buffs) do Mark(up, spellID) end
            for _, info in pairs(elixirInfo) do
                if info and buffs[info.spell] then Mark(up, info.spell, true) end
            end
            -- What to ask for: not refused first, then what was picked, then
            -- missing before low, then the order of OTHERS.
            local shown, best, low
            for index, itemID in ipairs(items) do
                local info = OTHERS[itemID]
                local aura = buffs[info.spell]
                local left = aura and AuraLow(aura, Recheck)
                if aura then refused[itemID] = nil end
                -- A low buff's rivals are not up beside it, or they don't replace it.
                local held = aura and not left or In(asked, info.spell) or not aura and In(up, info.spell)
                    or Blocked(info, aura)
                if not held then
                    local rank = index + (left and 1000 or 0) + (settings.items[info.group] ~= itemID and 2000 or 0)
                        + (refused[itemID] and 4000 or 0)
                    if not best or rank < best then shown, best, low = itemID, rank, left end
                end
            end
            return items, shown, shown and UseOnSelf(shown), nil, nil, low or nil
        end,
        TimeLeft = OtherTimeLeft,
        Use = UseOnSelf,
        -- The one used is asked for next time over the rest of its group.
        Pick = function(settings, itemID) settings.items[OTHERS[itemID].group] = itemID end,
        events = { "PLAYER_LEVEL_UP", "GET_ITEM_INFO_RECEIVED", "UI_ERROR_MESSAGE" },
        unitEvents = { "UNIT_AURA", "UNIT_SPELLCAST_FAILED" },
        OnEvent = function(event, arg, message, spellID)
            if event == "GET_ITEM_INFO_RECEIVED" then
                return IsSecret(arg) or not (loading[arg] or drinkLoading[true][arg] or drinkLoading[false][arg])
            end
            if event == "UI_ERROR_MESSAGE" or event == "UNIT_SPELLCAST_FAILED" then
                -- One of the elixirs refused changes what their icon asks for too.
                local none = OnUseFailed(OTHERS, event, message, spellID)
                return OnUseFailed(elixirInfo, event, message, spellID) and none
            end
        end,
    })
    self.otherConsumablesFrame = icon
    function self:PlaceOtherConsumables() icon.Place() end
    function self:UpdateOtherConsumables() icon.Update() end
    icon.Place()
    icon.Update()
end

-- One icon per profession on the camp page, for its camp items in the bags.
function ScarletUI:SetupCampReminders()
    if self.campReminderFrames then
        -- Setup reruns after a settings reset.
        self:UpdateCampReminders()
        return
    end
    if self:GetWoWVersion() ~= "FOREVER" then return end

    CreateToggle()
    local icons = {}
    for _, profession in ipairs(CAMP) do
        local tier = {}
        for index, itemID in ipairs(profession.items) do tier[itemID] = index end
        icons[#icons + 1] = CreateReminder({
            name = "ScarletUICamp" .. profession.label:gsub("%W", ""),
            label = profession.label,
            page = "camp",
            hint = "Right-click to use, left-click to choose.",
            pickHint = "Click to pick; click again for the best one.",
            Settings = function() return self.db.global.campReminderModule end,
            Picture = function() return ItemTexture(profession.items[1]) end,
            -- The highest tier in the bags first.
            Find = function(settings)
                local items, shown = FindItems(function(itemID) return tier[itemID] end, settings.items[profession.label])
                return items, shown, shown and "/use item:" .. shown
            end,
            -- Picked per profession. Clicking the picked item again goes back to the best one.
            Pick = function(settings, itemID)
                settings.items[profession.label] = settings.items[profession.label] ~= itemID and itemID or nil
            end,
        })
    end
    self.campReminderFrames = icons

    function self:UpdateCampReminders()
        for _, icon in ipairs(icons) do icon.Update() end
    end
    self:UpdateCampReminders()
end

-- Class buffs by class token. Each has a `key` (its switch, in
-- `db.global.classBuffReminders`), the `name` its switch shows, the `label`
-- under its icon, a `scope`, and `chains` of spell IDs, lowest rank first; the
-- highest rank the player knows is cast. The buff on any chain counts.
-- A group buff's chains are its single and group versions. Right-click casts the
-- single version, which needs no reagent, or the group version where that is
-- all the client has (Mists, Retail). A self buff's chains are alternatives
-- worn one at a time, best first: the one last seen on the player is cast,
-- otherwise the first the player knows. A chain marked `travel` counts while it
-- is up, but is never cast nor remembered. A client without a spell never
-- reports it known, so one list serves every client.
-- ponytail: hand-kept from memory of the Classic, TBC, Mists, and Retail spell
-- IDs. Checked in December 2026 against WhatsTraining's Forever (Camelot),
-- Vanilla and TBC trainer data: every trained rank is listed; Mists and Retail
-- IDs are unchecked, but for the Hunter aspects: those were also checked on all
-- five clients against wago.tools' SpellName, Spell and SkillLineAbility tables
-- (December 2026), not in game. Paladin blessings (left to PallyPower)
-- and poisons (the weapon reminder) are left out, so a Paladin's Reminders page
-- has no class buff switch at all (behind a v1.17.0 "no class buff options"
-- report). An `imbue` buff is a Shaman
-- weapon imbue: its chains are the imbues, picked per hand (see CreateImbue),
-- and `enchants` the temporary enchants each chain's ranks leave on a weapon,
-- from wago.tools' SpellEffect and SpellItemEnchantment tables of Era, TBC,
-- Mists and Forever (December 2026); Retail's two (5400, 5401) are from memory.
local CLASS_BUFFS = {
    MAGE = {
        { key = "arcaneIntellect", name = "Arcane Intellect", label = "Intellect", scope = "group", chains = {
            { 1459, 1460, 1461, 10156, 10157, 27126 }, -- Arcane Intellect (Brilliance on Mists)
            { 23028, 27127, 61316 },                   -- Arcane Brilliance, Dalaran Brilliance
        } },
        { key = "mageArmor", name = "Frost, Ice, Mage or Molten Armor", label = "Armor", scope = "self", chains = {
            { 30482 },                           -- Molten Armor
            { 6117, 22782, 22783, 27125 },       -- Mage Armor
            { 7302, 7320, 10219, 10220, 27124 }, -- Ice Armor (Frost Armor on Mists)
            { 168, 7300, 7301 },                 -- Frost Armor
        } },
    },
    PRIEST = {
        { key = "fortitude", name = "Power Word: Fortitude", label = "Fortitude", scope = "group", chains = {
            { 1243, 1244, 1245, 2791, 10937, 10938, 25389 }, -- Power Word: Fortitude
            { 21562, 21564, 25392 },                         -- Prayer of Fortitude (Fortitude on Mists, Retail)
        } },
        { key = "divineSpirit", name = "Divine Spirit", label = "Spirit", scope = "group", chains = {
            { 14752, 14818, 14819, 27841, 25312 }, -- Divine Spirit
            { 27681, 32999 },                      -- Prayer of Spirit
        } },
        { key = "innerFire", name = "Inner Fire", label = "Inner Fire", scope = "self", chains = {
            { 588, 7128, 602, 1006, 10951, 10952, 25431 }, -- Inner Fire
            { 73413 },                                     -- Inner Will
        } },
    },
    DRUID = {
        { key = "markOfTheWild", name = "Mark of the Wild", label = "Wild", scope = "group", chains = {
            { 1126, 5232, 6756, 5234, 8907, 9884, 9885, 26990 }, -- Mark of the Wild
            { 21849, 21850, 26991 },                             -- Gift of the Wild
        } },
        { key = "thorns", name = "Thorns", label = "Thorns", scope = "self", chains = {
            { 467, 782, 1075, 8914, 9756, 9910, 26992 }, -- Thorns
        } },
        { key = "omenOfClarity", name = "Omen of Clarity", label = "Omen", scope = "self", chains = {
            { 16864 }, -- Omen of Clarity (a talent before Forever)
        } },
    },
    SHAMAN = {
        { key = "shamanShield", name = "Lightning or Water Shield", label = "Shield", scope = "self", chains = {
            { 324, 325, 905, 945, 8134, 10431, 10432, 25469, 25472, 192106 }, -- Lightning Shield
            { 24398, 33736, 52127 },                                          -- Water Shield
        } },
        { key = "weaponImbue", name = "Weapon Imbues", label = "Imbue", scope = "self", imbue = true, chains = {
            { 8017, 8018, 8019, 10399, 16314, 16315, 16316, 25479, 25485 }, -- Rockbiter Weapon
            { 8024, 8027, 8030, 16339, 16341, 16342, 25489, 318038 },        -- Flametongue Weapon
            { 8033, 8038, 10456, 16355, 16356, 25500 },                      -- Frostbrand Weapon
            { 8232, 8235, 10486, 16362, 25505, 33757 },                      -- Windfury Weapon
        }, enchants = {
            { 29, 6, 1, 503, 1663, 683, 1664, 7568, 2632, 2633, 3018, 3019, 3020, 3021, 3022, 3023, 3024, 3025,
                3026, 3027, 3028, 3029, 3030, 3031, 3032, 3033, 3034, 3035, 3036, 3037, 3038, 3039, 3040, 3041,
                3042, 3043, 3044 },
            { 5, 4, 3, 523, 1665, 1666, 7567, 2634, 5400 },
            { 2, 12, 524, 1667, 1668, 7566, 2635 },
            { 283, 284, 525, 1669, 7569, 2636, 5401 },
        } },
    },
    WARLOCK = {
        { key = "demonArmor", name = "Demon Skin, Demon Armor or Fel Armor", label = "Armor", scope = "self", chains = {
            { 28176, 28189 },                          -- Fel Armor
            { 706, 1086, 11733, 11734, 11735, 27260 }, -- Demon Armor
            { 687, 696 },                              -- Demon Skin
        } },
    },
    WARRIOR = {
        { key = "battleShout", name = "Battle Shout", label = "Shout", scope = "self", chains = {
            { 6673, 5242, 6192, 11549, 11550, 11551, 25289, 2048 }, -- Battle Shout
        } },
    },
    HUNTER = {
        { key = "trueshotAura", name = "Trueshot Aura", label = "Trueshot", scope = "self", chains = {
            { 19506, 20905, 20906, 27066 }, -- Trueshot Aura
        } },
        -- One aspect is worn at a time. Pack and Wild can come from another hunter,
        -- so they are looked for last. Retail has none to keep up: its Turtle, Cheetah
        -- and Chameleon are short cooldowns, and Chameleon has the ID of Mists' Beast,
        -- which only a glyph teaches and which adds no power, hence its `travel`.
        { key = "aspect", name = "Hunter Aspect", label = "Aspect", scope = "self", chains = {
            { 109260 },                                                -- Iron Hawk (Mists, replaces Hawk)
            { 13165, 14318, 14319, 14320, 14321, 14322, 25296, 27044 }, -- Hawk
            { 469145 },                                                -- Falcon (Season of Discovery)
            { 13163 },                                                 -- Monkey
            { 13161, 1299445, 1299446, 1299447 },                      -- Beast (ranks 2 to 4 on Forever)
            { 34074, 415423 },                                         -- Viper (TBC, Season of Discovery)
            { 5118, travel = true },                                   -- Cheetah
            { 61648, travel = true },                                  -- Beast (Mists), Chameleon (Retail)
            { 13159, travel = true },                                  -- Pack
            { 20043, 20190, 27045 },                                   -- Wild
        } },
    },
}
local SCAN_DELAY = 0.5   -- seconds aura and roster events wait, so a burst updates once
local RANGE_RECHECK = 5  -- seconds between looks while a member is out of range

-- A plain true or false; secret counts as false.
local function Is(value) return not IsSecret(value) and value and true or false end

-- A passive (Omen of Clarity on Mists and Retail) has no buff to remind of
-- and cannot be cast, so it counts as unknown.
local function Passive(spellID)
    local check = C_Spell and C_Spell.IsSpellPassive or IsPassiveSpell
    if not check then return false end
    local ok, passive = pcall(check, spellID)
    return ok and Is(passive)
end

local function Known(spellID)
    local check = IsPlayerSpell or C_SpellBook and C_SpellBook.IsSpellKnown or IsSpellKnown
    local ok, known = pcall(check, spellID)
    return ok and Is(known) and not Passive(spellID)
end

local function HighestKnown(chain)
    for index = #chain, 1, -1 do
        if Known(chain[index]) then return chain[index] end
    end
end

-- Range has no event; nil, secret, and unknown count as out of range.
local function InRange(spellID, unit)
    if unit == "player" then return true end
    local inRange
    if C_Spell and C_Spell.IsSpellInRange then
        inRange = C_Spell.IsSpellInRange(spellID, unit)
    elseif IsSpellInRange then
        inRange = IsSpellInRange(SpellName(spellID), unit)
    end
    return not IsSecret(inRange) and (inRange == true or inRange == 1)
end

-- Whether the player lacks the mana or rage to cast it now. Classic's Battle
-- Shout needs rage, which drains away out of combat, where the icon shows.
-- Unreadable counts as lacking, so the reminder stays quiet.
local function NoPower(spellID)
    local check = C_Spell and C_Spell.IsSpellUsable or IsUsableSpell
    if not check then return false end
    local _, noPower = check(spellID)
    return IsSecret(noPower) or noPower and true or false
end

-- The player first, then the rest of the party or raid.
local function GroupUnits()
    local units = { "player" }
    if IsInRaid() then
        for index = 1, GetNumGroupMembers() do
            local unit = "raid" .. index
            if not Is(UnitIsUnit(unit, "player")) then units[#units + 1] = unit end
        end
    elseif IsInGroup() then
        for index = 1, GetNumSubgroupMembers() do units[#units + 1] = "party" .. index end
    end
    return units
end

local function CreateClassBuff(buff, names)
    local group = buff.scope == "group"
    -- The self buff chain last seen on the player, and whether the last look
    -- found it missing but the player short of power (then power changes count).
    local worn, lowPower
    local icon, timer, due

    -- Whether `unit` has the buff of any chain, and which; every rank shares
    -- its name. An unreadable answer counts as buffed.
    local function Buffed(unit)
        for index in ipairs(buff.chains) do
            if names[index] then
                local readable, aura = ReadAura("GetAuraDataBySpellName", unit, names[index], "HELPFUL")
                if not readable then return true end
                if aura then return true, index end
            end
        end
        return false
    end

    -- The spell a click casts: the remembered chain, else the first known.
    local function Spell()
        local spellID = worn and HighestKnown(buff.chains[worn])
        for _, chain in ipairs(buff.chains) do
            spellID = spellID or not chain.travel and HighestKnown(chain) or nil
        end
        return spellID
    end

    -- One update after `delay`, or sooner if one is already due sooner.
    local function UpdateIn(delay)
        local at = GetTime() + delay
        if timer and due <= at then return end
        if timer then timer:Cancel() end
        timer, due = C_Timer.NewTimer(delay, function()
            timer = nil
            icon.Update()
        end), at
    end

    icon = CreateReminder({
        name = "ScarletUIClassBuff" .. buff.key:gsub("^%l", string.upper),
        label = buff.label,
        spell = true,
        Settings = function() return ScarletUI.db.global.classBuffReminders[buff.key] end,
        Picture = function() return SpellTexture(Spell()) end,
        Find = function()
            lowPower = false
            if not group then
                local buffed, chain = Buffed("player")
                if chain and not buff.chains[chain].travel then worn = chain end
                local spellID = not buffed and Spell()
                if not spellID then return end
                lowPower = NoPower(spellID)
                if lowPower then return end
                return nil, spellID, "player", "Right-click to cast " .. SpellName(spellID) .. "."
            end
            local spellID = Spell()
            if not spellID then return end
            -- Not worth a look at the group until it can be cast.
            lowPower = NoPower(spellID)
            if lowPower then return end
            local target, missing, away = nil, 0, false
            for _, unit in ipairs(GroupUnits()) do
                if Is(UnitIsConnected(unit)) and not Is(UnitIsDeadOrGhost(unit)) then
                    if not InRange(spellID, unit) then
                        away = true
                    elseif not Buffed(unit) then
                        missing = missing + 1
                        target = target or unit
                    end
                end
            end
            -- Someone may walk into range without an event saying so.
            if away then UpdateIn(RANGE_RECHECK) end
            if not target then return end
            local who = UnitName(target)
            who = target == "player" and "yourself" or not IsSecret(who) and who or "a group member"
            return nil, spellID, target, "Right-click to cast " .. SpellName(spellID) .. " on " .. who .. ".",
                missing > 1 and missing or nil
        end,
        events = group and { "SPELLS_CHANGED", "UNIT_AURA", "GROUP_ROSTER_UPDATE" } or { "SPELLS_CHANGED" },
        unitEvents = group and { "UNIT_POWER_UPDATE" } or { "UNIT_AURA", "UNIT_POWER_UPDATE" },
        OnEvent = function(event, unit)
            -- Power changes all the time; they only matter while short of it.
            if event == "UNIT_POWER_UPDATE" and not lowPower then return true end
            -- Group members only, not the same unit again as target or nameplate.
            if event == "UNIT_AURA" and group and not (unit == "player" or type(unit) == "string"
                and (unit:find("^party%d") or unit:find("^raid%d"))) then
                return true
            end
            UpdateIn(SCAN_DELAY)
            return true
        end,
    })
    icon.buff = buff
    -- Whether the player knows a rank: its switch shows only then.
    function icon.Known() return Spell() ~= nil end
    return icon
end

-- A Shaman's imbues: shown while the main hand, then the off hand, holds a
-- weapon with no temporary enchant. Left-click lists the imbues the player
-- knows to pick one for that hand (per character); otherwise the one cast
-- last, else the first known. Right-click casts it.
-- ponytail: a plain cast, trusting the game to imbue the main hand first and
-- the off hand once the main hand has one (TBC, Mists), so the off hand is
-- only offered after the main hand. Retail's hand-bound imbues ignore the pick's hand.
local function CreateImbue(buff)
    local chainOf = {}
    for index, chain in ipairs(buff.chains) do
        for _, spellID in ipairs(chain) do chainOf[spellID] = index end
    end
    local imbueOf = {} -- [enchant ID] = its chain
    for index, enchants in ipairs(buff.enchants) do
        for _, enchant in ipairs(enchants) do imbueOf[enchant] = index end
    end
    local function Rank(index) return index and buff.chains[index] and HighestKnown(buff.chains[index]) end
    local function KnownImbues()
        local spells = {}
        for index in ipairs(buff.chains) do spells[#spells + 1] = Rank(index) end
        return spells
    end
    local function Picks() return ScarletUI.db.char.weaponImbues end

    local icon, slot, expiry, lowPower
    icon = CreateReminder({
        name = "ScarletUIClassBuffWeaponImbue",
        label = buff.label,
        spells = true,
        pickHint = "Click to pick for this hand; click again for the one you cast last.",
        Settings = function() return ScarletUI.db.global.classBuffReminders[buff.key] end,
        Picture = function() return SpellTexture(KnownImbues()[1]) end,
        Find = function()
            lowPower = false
            if expiry then expiry:Cancel() end
            expiry = nil
            local enchanted, soonest = WeaponEnchants()
            if not enchanted then return end
            if soonest then expiry = C_Timer.NewTimer(soonest / 1000 + 1, icon.Update) end
            local spells, picks = KnownImbues(), Picks()
            if #spells == 0 then return end
            for index, hand in ipairs(HANDS) do
                if not enchanted[index] and Weapon(hand.slot) then
                    local shown = Rank(picks[hand.slot]) or Rank(picks.last) or spells[1]
                    lowPower = NoPower(shown)
                    if lowPower then return end
                    slot = hand.slot
                    return spells, shown, "/cast " .. SpellName(shown),
                        "Right-click to cast " .. SpellName(shown) .. " on your " .. hand.name .. ", left-click to choose."
                end
            end
        end,
        TimeLeft = function(spellID)
            return EnchantLeft(slot, function(enchant) return imbueOf[enchant] == chainOf[spellID] end)
        end,
        -- Picked per hand. Clicking the picked imbue again goes back to the last cast.
        Pick = function(_, spellID)
            local picks = Picks()
            picks[slot] = picks[slot] ~= chainOf[spellID] and chainOf[spellID] or nil
        end,
        events = { "SPELLS_CHANGED", "PLAYER_EQUIPMENT_CHANGED" },
        unitEvents = { "UNIT_INVENTORY_CHANGED", "UNIT_SPELLCAST_SUCCEEDED", "UNIT_POWER_UPDATE" },
        OnEvent = function(event, _, _, spellID)
            if event == "UNIT_SPELLCAST_SUCCEEDED" then
                if not IsSecret(spellID) and chainOf[spellID] then Picks().last = chainOf[spellID] end
                return true
            end
            -- Power changes all the time; they only matter while short of it.
            return event == "UNIT_POWER_UPDATE" and not lowPower
        end,
    })
    icon.buff = buff
    function icon.Known() return #KnownImbues() > 0 end
    return icon
end

-- One icon per class buff of the player's class that this client has.
function ScarletUI:SetupClassBuffs()
    if self.classBuffFrames then
        -- Setup reruns after a settings reset.
        self:UpdateClassBuffs()
        return
    end
    local buffs = CLASS_BUFFS[select(2, UnitClass("player"))]
    if not (buffs and C_UnitAuras and C_UnitAuras.GetAuraDataBySpellName) then return end

    local icons = {}
    for _, buff in ipairs(buffs) do
        -- The name each chain's buff goes by here, from its first spell this client has.
        local names, any = {}, false
        for index, chain in ipairs(buff.chains) do
            for _, spellID in ipairs(chain) do
                names[index] = names[index] or SpellName(spellID)
            end
            any = any or names[index] ~= nil
        end
        if any then icons[#icons + 1] = (buff.imbue and CreateImbue or CreateClassBuff)(buff, names) end
    end
    if #icons == 0 then return end
    self.classBuffFrames = icons

    function self:UpdateClassBuffs()
        for _, icon in ipairs(icons) do icon.Update() end
    end
    icons[1].Place()
    self:UpdateClassBuffs()
end

-- Mage conjuring, every client whose mages know the spells: an icon that casts
-- the highest rank of Conjure Food or Conjure Water the player knows while the
-- bags hold fewer stacks than its setting asks for (`db.global.conjureReminders`,
-- 0 turns it off). Only the item that rank makes counts, a partial stack as its
-- fraction; lower ranks' leftovers don't. Each rank is { spell ID, item ID },
-- lowest first.
-- ponytail: hand-kept. Spell IDs and their order are from WhatsTraining's
-- Forever (Camelot), Vanilla and TBC trainer data (December 2026): Forever
-- trains Food to 10145 and Water to 10139 (10140 from a quest), and adds no
-- rank of its own; 28612, 33717, 37420 and 27090 are TBC's, harmless where a
-- client lacks them. TBC trains 37420 at level 65 after 10140, and its Ritual
-- of Refreshment needs 27090 and 33717, the top ranks; the mana costs agree
-- (10140 780, 37420 845, 27090 885). Each spell's item is from its Wowhead
-- Classic or TBC page (December 2026); 5349, 1113, 2288, 2136 and 8079 also
-- match item names in local Forever and Era saved variables. Not checked in
-- game. Mists and Retail mages have Conjure Refreshment instead, so they get
-- no icon.
local CONJURE = {
    { key = "food", label = "Food", ranks = {
        { 587, 5349 },    -- Conjured Muffin
        { 597, 1113 },    -- Conjured Bread
        { 990, 1114 },    -- Conjured Rye
        { 6129, 1487 },   -- Conjured Pumpernickel
        { 10144, 8075 },  -- Conjured Sourdough
        { 10145, 8076 },  -- Conjured Sweet Roll
        { 28612, 22895 }, -- Conjured Cinnamon Roll
        { 33717, 22019 }, -- Conjured Croissant
    } },
    { key = "water", label = "Water", ranks = {
        { 5504, 5350 },   -- Conjured Water
        { 5505, 2288 },   -- Conjured Fresh Water
        { 5506, 2136 },   -- Conjured Purified Water
        { 6127, 3772 },   -- Conjured Spring Water
        { 10138, 8077 },  -- Conjured Mineral Water
        { 10139, 8078 },  -- Conjured Sparkling Water
        { 10140, 8079 },  -- Conjured Crystal Water
        { 37420, 30703 }, -- Conjured Mountain Spring Water (level 65)
        { 27090, 22018 }, -- Conjured Glacier Water (level 70)
    } },
}

local function CreateConjure(conjure)
    local spells, itemOf = {}, {}
    for index, rank in ipairs(conjure.ranks) do
        spells[index], itemOf[rank[1]] = rank[1], rank[2]
    end
    local function Wanted() return ScarletUI.db.global.conjureReminders[conjure.key] end
    -- The item whose stack size was still loading at the last look.
    local loading
    local icon = CreateReminder({
        name = "ScarletUIConjure" .. conjure.label,
        label = conjure.label,
        spell = true,
        -- The Reminders page's switch only turns toggles off, so it is asked here.
        Settings = function()
            return { enabled = Wanted() > 0 and ScarletUI:IsSettingsPageEnabled("remindersSettings") }
        end,
        Picture = function() return SpellTexture(HighestKnown(spells)) end,
        Find = function()
            loading = nil
            local spellID = HighestKnown(spells)
            if not spellID then return end
            local itemID = itemOf[spellID]
            local count, stack = GetItemCount(itemID), select(8, GetItemInfo(itemID))
            -- Unreadable counts as enough, so the reminder stays quiet.
            if IsSecret(count) or IsSecret(stack) then return end
            if not stack then
                loading = itemID
                return
            end
            local have, wanted = (count or 0) / math.max(stack, 1), Wanted()
            if have >= wanted then return end
            -- Rounded down, so it never reads as the target while short of it.
            return nil, spellID, "player", ("Right-click to cast %s. %s / %d stacks."):format(
                SpellName(spellID), math.floor(have * 10) / 10, wanted)
        end,
        events = { "SPELLS_CHANGED", "GET_ITEM_INFO_RECEIVED" },
        OnEvent = function(event, itemID)
            -- Only the item that was loading at the last look.
            if event == "GET_ITEM_INFO_RECEIVED" then return IsSecret(itemID) or itemID ~= loading end
        end,
    })
    icon.conjure = conjure
    -- Whether the player knows a rank: its setting shows only then.
    function icon.Known() return HighestKnown(spells) ~= nil end
    return icon
end

function ScarletUI:SetupConjureReminders()
    if self.conjureFrames then
        -- Setup reruns after a settings reset.
        self:UpdateConjureReminders()
        return
    end
    if select(2, UnitClass("player")) ~= "MAGE" then return end

    local icons = {}
    for _, conjure in ipairs(CONJURE) do icons[#icons + 1] = CreateConjure(conjure) end
    self.conjureFrames = icons

    function self:UpdateConjureReminders()
        for _, icon in ipairs(icons) do icon.Update() end
    end
    icons[1].Place()
    self:UpdateConjureReminders()
end

-- Warlock stones, every client whose warlocks make them from Soul Shards: an
-- icon that casts the highest rank of Create Healthstone or Create Soulstone
-- the player knows while the bags hold no stone of that kind, of any rank.
-- Each cast costs a Soul Shard, so without one in the bags the icon hides, as
-- a class buff's does without the mana. Switches in
-- `db.global.warlockStoneReminders`. Each has its spells, lowest rank first,
-- and every item that counts as its stone.
-- ponytail: hand-kept. Spell IDs and their order are from WhatsTraining's
-- Forever (Camelot), Vanilla and TBC trainer data (December 2026): each rank
-- requires the one before, Forever trains Healthstone to 11730 and Soulstone
-- to 20757, and 27230 and 27238 are TBC's, harmless where a client lacks them.
-- Items are from Wowhead's Forever and TBC spell and item pages (December
-- 2026; wago.tools refused the fetch). Each Create Soulstone page names its
-- item. Create Healthstone's effect is a script (the Improved Healthstone
-- talent picks the item), so every Healthstone item counts: the plain one of
-- each rank and the two improved ones, which Wowhead's Forever pages list too.
-- Soul Shard 6265 is the reagent on every one of those spell pages. Not
-- checked in game. From Cataclysm on (Mists, Retail) shards are a power, not
-- an item, so those clients get no icons, whatever spells they know.
local SOUL_SHARD = 6265
local WARLOCK_STONES = {
    { key = "healthstone", label = "Healthstone",
        spells = { 6201, 6202, 5699, 11729, 11730, 27230 },
        items = {
            5512, 19004, 19005, -- Minor Healthstone
            5511, 19006, 19007, -- Lesser Healthstone
            5509, 19008, 19009, -- Healthstone
            5510, 19010, 19011, -- Greater Healthstone
            9421, 19012, 19013, -- Major Healthstone
            22103, 22104, 22105, -- Master Healthstone (TBC)
        } },
    { key = "soulstone", label = "Soulstone",
        spells = { 693, 20752, 20755, 20756, 20757, 27238 },
        items = {
            5232,  -- Minor Soulstone
            16892, -- Lesser Soulstone
            16893, -- Soulstone
            16895, -- Greater Soulstone
            16896, -- Major Soulstone
            22116, -- Master Soulstone (TBC)
        } },
}

local function CreateWarlockStone(stone)
    local icon = CreateReminder({
        name = "ScarletUIWarlock" .. stone.label,
        label = stone.label,
        spell = true,
        Settings = function() return { enabled = ScarletUI.db.global.warlockStoneReminders[stone.key] } end,
        Picture = function() return SpellTexture(HighestKnown(stone.spells)) end,
        Find = function()
            local spellID = HighestKnown(stone.spells)
            if not spellID then return end
            -- Unreadable counts as having the stone, or no shard, so it stays quiet.
            for _, itemID in ipairs(stone.items) do
                local count = GetItemCount(itemID)
                if IsSecret(count) or (count or 0) > 0 then return end
            end
            local shards = GetItemCount(SOUL_SHARD)
            if IsSecret(shards) or (shards or 0) == 0 then return end
            return nil, spellID, "player", ("Right-click to cast %s. Uses a Soul Shard; you have %d."):format(
                SpellName(spellID), shards)
        end,
        events = { "SPELLS_CHANGED" },
    })
    icon.stone = stone
    -- Whether the player knows a rank: its switch shows only then.
    function icon.Known() return HighestKnown(stone.spells) ~= nil end
    return icon
end

function ScarletUI:SetupWarlockStones()
    if self.warlockStoneFrames then
        -- Setup reruns after a settings reset.
        self:UpdateWarlockStones()
        return
    end
    local _, interface = self:GetWoWVersion()
    if select(2, UnitClass("player")) ~= "WARLOCK" or interface >= 40000 then return end

    local icons = {}
    for _, stone in ipairs(WARLOCK_STONES) do icons[#icons + 1] = CreateWarlockStone(stone) end
    self.warlockStoneFrames = icons

    function self:UpdateWarlockStones()
        for _, icon in ipairs(icons) do icon.Update() end
    end
    icons[1].Place()
    self:UpdateWarlockStones()
end

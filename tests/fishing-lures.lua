-- Run from the addon root: python tools/run-tests.py fishing-lures
-- Fishing mode's lures: the key, the sign and the list use only lures the character
-- can use now, told by the red requirement line of the game's own item tooltip:
-- C_TooltipInfo's on Forever, a hidden GameTooltip's on Era, TBC and Mists, which have
-- no C_TooltipInfo.
local mock = dofile("tests/mock.lua")
local addon = dofile("tests/fixtures/addon.lua")(mock)
local BAUBLE, CRAWLERS, BRIGHT, ATTRACTOR, POLE = 6529, 6530, 6532, 6533, 6256
local BOBBER, HEAT = 67404, 68049
-- Item ID = Fishing skill required (none: 0). Source: ItemSparse (RequiredSkill 356,
-- RequiredSkillRank) on wago.tools: Era 1.15.9.71313, TBC 2.5.6.71321, Mists
-- 5.5.4.71317, Forever 1.60.1.71619. The same on every client that has the item.
local NEEDS = { [BAUBLE] = 0, [CRAWLERS] = 50, [6811] = 50, [BRIGHT] = 100, [7307] = 100, [ATTRACTOR] = 100,
    [34861] = 100, [46006] = 100, [62673] = 100, [BOBBER] = 0, [HEAT] = 250 }
local CLASSIC = { BAUBLE, CRAWLERS, 6811, BRIGHT, 7307, ATTRACTOR }
local LISTS = { VANILLA = CLASSIC, FOREVER = CLASSIC, TBC = { BAUBLE, CRAWLERS, 6811, BRIGHT, 7307, ATTRACTOR, 34861 },
    MOP = { BAUBLE, CRAWLERS, 6811, BRIGHT, 7307, ATTRACTOR, 34861, 46006, 62673, BOBBER, HEAT } }
local RED, WHITE, GREEN = { r = 1, g = 0.125, b = 0.125 }, { r = 1, g = 1, b = 1 }, { r = 0, g = 1, b = 0 }

-- An event for the fishing frame alone: the bag window isn't faked here.
local function Fire(event, ...)
    local frame = ScarletUI.fishingFrame
    assert(frame.events[event], event .. " isn't registered")
    frame.scripts.OnEvent(frame, event, ...)
end

local skill, bags, loading, secret, module
-- The game's tooltip for an item link, as C_TooltipInfo gives its lines.
local function Lines(link)
    local id = tonumber(link:match("^item:(%d+)"))
    if not NEEDS[id] then return {} end
    if loading[id] then return { { leftText = "Retrieving item information", leftColor = RED } } end
    local lines = { { leftText = "Item " .. id, leftColor = WHITE }, { leftText = "Use: ...", leftColor = GREEN } }
    if NEEDS[id] > 0 then
        local text, color = "Requires Fishing (" .. NEEDS[id] .. ")", skill < NEEDS[id] and RED or WHITE
        if secret == "text" then text = mock.SECRET end
        if secret == "color" then color = { r = mock.SECRET, g = mock.SECRET, b = mock.SECRET } end
        lines[3] = { leftText = text, leftColor = color }
    end
    return lines
end
local function Load(client, held, rank, picked)
    skill, bags, loading, secret = rank, {}, {}, false -- empty bags while the addon loads
    ScarletUIDB = nil
    addon.Load(client, function()
        C_Item.GetItemInfoInstant = function(id)
            return id, nil, nil, nil, id, id == POLE and 2 or 0, id == POLE and 20 or 0
        end
        C_Item.GetItemInfo = function(id) if not loading[id] then return "Item " .. id end end
        C_Item.GetItemCount = function() return 5 end
        C_Container.GetContainerNumSlots = function(bag) return bag == 0 and #bags or 0 end
        C_Container.GetContainerItemID = function(bag, slot) return bag == 0 and bags[slot] or nil end
        GetInventoryItemID = function(_, slot) return slot == 16 and POLE or nil end
        GetWeaponEnchantInfo = function() return false end
        UnitCastingInfo = function() end
        IsPlayerMoving = function() return false end
        C_Spell.GetSpellName = function(id) return id == 7620 and "Fishing" or "Spell " .. id end
        if client == "FOREVER" then
            C_TooltipInfo.GetHyperlink = function(link) return { lines = Lines(link) } end
            return
        end
        assert(C_TooltipInfo == nil, client .. " has no C_TooltipInfo")
        mock.scanTooltip(Lines)
    end)
    module = ScarletUI.db.global.fishingModule
    module.lure = picked
    bags = held
    mock.wait(10) -- past the second a finished cast holds lures back
    Fire("BAG_UPDATE_DELAYED")
end
-- What a press of the key does: the item it uses, or "cast".
local function Press()
    local button = ScarletUIFishingButton
    button.scripts.PreClick(button)
    local slot = button.attributes.macrotext:match("^/use 0 (%d+)\n/use 16$")
    if slot then return bags[tonumber(slot)] end
    assert(button.attributes.macrotext == "/cast Fishing", button.attributes.macrotext)
    return "cast"
end
local function Sign()
    assert(ScarletUIFishingBar.shown, "the sign shows with the pole on")
    local lure = ScarletUIFishingBar.lure
    return lure.shown and lure.itemID or nil
end
-- The lures the open list offers, best first, without its no-lure entry.
local function List()
    local ids = {}
    for _, frame in ipairs(mock.frames) do
        if rawget(frame, "applied") and frame.shown and frame.itemID and frame.itemID ~= 0 then ids[#ids + 1] = frame.itemID end
    end
    return table.concat(ids, ",")
end
local function Equal(got, wanted, what)
    if got ~= wanted then error(what .. ": got " .. tostring(got) .. ", wanted " .. tostring(wanted), 2) end
end

-- Every check runs on every client; all that fail are named.
local failures = {}
local function Check(name, test)
    for _, client in ipairs({ "VANILLA", "TBC", "MOP", "FOREVER" }) do
        local ok, message = pcall(test, client)
        if not ok then failures[#failures + 1] = client .. ", " .. name .. ": " .. tostring(message) end
    end
end

Check("1. the best usable lure is shown and applied", function(client)
    Load(client, { ATTRACTOR, BAUBLE }, 3)
    Equal(Sign(), BAUBLE, "the sign")
    Equal(Press(), BAUBLE, "the key")
end)

Check("2. with only lures above the skill the key always casts", function(client)
    Load(client, { ATTRACTOR, CRAWLERS }, 3)
    Equal(Sign(), nil, "the sign")
    for press = 1, 6 do Equal(Press(), "cast", "press " .. press) end
end)

Check("3. the list leaves out unusable lures", function(client)
    Load(client, { ATTRACTOR, BAUBLE, CRAWLERS }, 60)
    Equal(List(), CRAWLERS .. "," .. BAUBLE, "the list")
end)

Check("3. a picked lure that can't be used is passed over", function(client)
    Load(client, { ATTRACTOR, BAUBLE }, 3, ATTRACTOR)
    Equal(Sign(), BAUBLE, "the sign")
    Equal(Press(), BAUBLE, "the key")
    Equal(module.lure, ATTRACTOR, "the pick is kept for a character who can use it")
end)

Check("4. a lure is offered once the skill reaches it", function(client)
    Load(client, { ATTRACTOR, BAUBLE }, 99)
    Equal(Sign(), BAUBLE, "the sign at 99")
    skill = 100
    Fire("SKILL_LINES_CHANGED")
    Equal(Sign(), ATTRACTOR, "the sign at 100")
    Equal(List(), ATTRACTOR .. "," .. BAUBLE, "the list at 100")
    Equal(Press(), ATTRACTOR, "the key at 100")
end)

Check("5. a usable lure that fails doesn't block fishing", function(client)
    Load(client, { ATTRACTOR, BAUBLE }, 3)
    Equal(Press(), BAUBLE, "the first press")
    Equal(Press(), "cast", "the press after it failed") -- no UNIT_SPELLCAST_START came
end)

Check("an item still loading is not tried, then offered", function(client)
    Load(client, { BAUBLE }, 60)
    loading[CRAWLERS] = true
    bags = { BAUBLE, CRAWLERS }
    Fire("BAG_UPDATE_DELAYED")
    Equal(Sign(), BAUBLE, "the sign while loading")
    Equal(Press(), BAUBLE, "the key while loading")
    loading[CRAWLERS] = nil
    Fire("GET_ITEM_INFO_RECEIVED", CRAWLERS, true)
    Equal(Sign(), CRAWLERS, "the sign once loaded")
end)

Check("every lure in the list, just below and at its requirement", function(client)
    for _, id in ipairs(LISTS[client]) do
        if NEEDS[id] > 0 then
            Load(client, { id }, NEEDS[id] - 1)
            Equal(Sign(), nil, id .. " below")
            Equal(Press(), "cast", id .. " below")
        end
        Load(client, { id }, NEEDS[id])
        Equal(Sign(), id, id .. " at it")
        Equal(Press(), id, id .. " at it")
    end
end)

Check("an unreadable tooltip keeps the last answer", function(client)
    if client ~= "FOREVER" then return end -- the only one with secret values
    Load(client, { ATTRACTOR, CRAWLERS, BAUBLE }, 60)
    for _, what in ipairs({ "text", "color" }) do
        secret = what
        Fire("BAG_UPDATE_DELAYED")
        Equal(List(), CRAWLERS .. "," .. BAUBLE, "the list with a secret " .. what)
    end
end)

if failures[1] then error(#failures .. " failed:\n" .. table.concat(failures, "\n"), 0) end
print("PASS: fishing uses only lures the character can use, on every client")

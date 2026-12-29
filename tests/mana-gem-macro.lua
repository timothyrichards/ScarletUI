-- Run from the addon root: lua tests/mana-gem-macro.lua
-- SUI Mana for a mage: mana gems and the best mana potion in turn, one per
-- press, gem first; without a gem, or for another class, the plain macro.
local mock = dofile("tests/mock.lua")

local AGATE, CITRINE, RUBY, EMERALD, GEM = 5514, 8007, 8008, 22044, 36799
local POTION, LESSER, MAJOR_REJUV = 13444, 3385, 18253
-- { required level, use text, conjured, charges }
local ITEMS = {
    [AGATE] = { 28, "Use: Restores 375 to 425 mana.", true },
    [CITRINE] = { 48, "Use: Restores 775 to 925 mana.", true },
    [RUBY] = { 58, "Use: Restores 1000 to 1200 mana.", true },
    [EMERALD] = { 68, "Use: Restores 2340 to 2460 mana.", true, 3 },
    [GEM] = { 0, "Use: Restores 25% mana.", true, 3 },
    [POTION] = { 49, "Use: Restores 1350 to 2250 mana." },
    [LESSER] = { 14, "Use: Restores 280 to 360 mana." },
    [MAJOR_REJUV] = { 50, "Use: Restores 1440 to 1760 mana and health." },
}

-- Loads the module for one client and class; returns the session.
local function Load(client, class, level)
    mock.reset()
    local s = { bags = {}, cooldowns = {}, macros = {}, writes = 0 }
    ScarletUI = { db = { global = { consumableMacros = true } }, Print = function() end }
    UnitClass = function() return class, class end
    UnitLevel = function() return level or 60 end
    ITEM_SPELL_TRIGGER_ONUSE, ITEM_CONJURED, HEALTH, MANA = "Use:", "Conjured Item", "Health", "Mana"
    C_Item = {
        GetItemInfoInstant = function(id) return id, nil, nil, nil, nil, 0, 0 end,
        GetItemInfo = function(id) return "item" .. id, nil, nil, nil, ITEMS[id][1] end,
        GetItemSpell = function(id) return "Restore Mana", id end,
        GetItemCount = function(id, bank, charges)
            local count = 0
            for _, slot in ipairs(s.bags) do
                if slot[1] == id then count = count + (charges and slot[3] or slot[2]) end
            end
            return count
        end,
    }
    local function Lines(id)
        return { { leftText = ITEMS[id][3] and "Conjured Item" or "x" }, { leftText = s.text or ITEMS[id][2] } }
    end
    C_TooltipInfo = { GetItemByID = function(id) return { lines = Lines(id) } end }
    WorldFrame = CreateFrame("Frame", "WorldFrame")
    mock.scanTooltip(function(link) return Lines(tonumber(link:match("item:(%d+)"))) end)
    C_Container = {
        GetContainerNumSlots = function(bag) return bag == 0 and #s.bags or 0 end,
        GetContainerItemInfo = function(_, slot) return { itemID = s.bags[slot][1], stackCount = s.bags[slot][2] } end,
        GetItemCooldown = function(id)
            local cd = s.cooldowns[id]
            if cd then return cd[1], cd[2], 1 end
            return 0, 0, 1
        end,
    }
    GetNumMacros = function() return #s.macros, 0 end
    GetMacroInfo = function(i) return s.macros[i] and s.macros[i].name end
    GetMacroBody = function(i) return s.macros[i].body end
    CreateMacro = function(name, _, body)
        assert(not InCombatLockdown(), "CreateMacro in combat")
        s.macros[#s.macros + 1] = { name = name, body = body }
        return #s.macros
    end
    EditMacro = function(i, name, _, body)
        assert(not InCombatLockdown(), "EditMacro in combat")
        assert(#body <= 255, "macro too long: " .. #body)
        s.writes = s.writes + 1
        s.macros[i] = { name = name, body = body }
    end
    mock.client(client)
    dofile("Modules/ConsumableMacros.lua")
    ScarletUI:SetupConsumableMacros()
    mock.fire("PLAYER_ENTERING_WORLD")
    mock.wait(2)
    -- Each slot: { item ID, count, charges }.
    function s.Bags(...)
        s.bags = { ... }
        mock.fire("BAG_UPDATE_DELAYED")
    end
    function s.Body()
        for _, m in ipairs(s.macros) do if m.name == "SUI Mana" then return m.body end end
    end
    function s.Is(want, why)
        assert(s.Body() == "#showtooltip\n" .. want, why .. ": " .. tostring(s.Body()))
    end
    return s
end
local NONE = '/run print("Scarlet UI: no mana potion or mana gem in your bags.")'
-- The macro for a sequence of steps: its first one out of combat, all in combat.
local function Seq(steps)
    return "/use [nocombat] " .. steps:match("^[^,]+") .. "\n/castsequence [combat] reset=combat " .. steps
end

for _, client in ipairs(mock.CLIENTS) do
    local mage = Load(client, "MAGE")
    mage.Is(NONE, client .. " mage, empty bags")
    mage.Bags({ POTION, 5 }, { LESSER, 5 })
    mage.Is("/use item:13444", client .. " mage without a gem: the plain macro")
    mage.Bags({ POTION, 1 }, { RUBY, 1 })
    mage.Is(Seq("item:8008,item:13444"), client .. " mage with a gem: gem, then potion")
    mage.Bags({ RUBY, 1 })
    mage.Is("/use item:8008", client .. " mage with a gem alone")

    local priest = Load(client, "PRIEST")
    priest.Bags({ POTION, 5 }, { LESSER, 5 })
    priest.Is("/use item:13444", client .. " another class: the plain macro")
    priest.Bags({ POTION, 5 }, { RUBY, 1 })
    priest.Is("/use item:8008", client .. " another class never gets the sequence")
end

-- Best gem the level allows first; one step for each gem and potion carried,
-- the best potion only.
local s = Load("VANILLA", "MAGE", 50)
s.Bags({ AGATE, 1 }, { RUBY, 1 }, { CITRINE, 1 }, { LESSER, 9 }, { MAJOR_REJUV, 1 }, { POTION, 3 })
s.Is(Seq("item:8007,item:13444,item:5514,item:13444,item:13444"), "level 50: Citrine is the best gem")
mock.fire("PLAYER_LEVEL_UP", 58)
s.Is(Seq("item:8008,item:13444,item:8007,item:13444,item:5514,item:13444"), "level 58: Ruby is the best gem")

-- Conjured or used up: written again out of combat, after combat when in it.
s = Load("FOREVER", "MAGE")
s.Bags({ POTION, 2 })
s.Bags({ POTION, 2 }, { RUBY, 1 })
s.Is(Seq("item:8008,item:13444,item:13444"), "a conjured gem joins")
local writes = s.writes
mock.combat(true)
s.Bags({ POTION, 2 })
assert(s.writes == writes, "macro written in combat")
mock.combat(false)
mock.fire("PLAYER_REGEN_ENABLED")
s.Is("/use item:13444", "a used gem leaves after combat")

-- The gem cooling down and the potion ready: potion first, until the gem is ready.
s = Load("TBC", "MAGE", 70)
s.cooldowns[EMERALD] = { GetTime(), 120 }
s.Bags({ EMERALD, 1, 2 }, { POTION, 2 })
s.Is(Seq("item:13444,item:22044,item:13444,item:22044"), "gem on cooldown: potion first")
mock.wait(121)
s.Is(Seq("item:22044,item:13444,item:22044,item:13444"), "gem ready again: gem first")
-- That timer falling due in combat waits for its end.
s.cooldowns[EMERALD] = { GetTime(), 120 }
s.Bags({ EMERALD, 1, 1 }, { POTION, 1 })
s.Is(Seq("item:13444,item:22044"), "gem on cooldown again")
mock.combat(true)
mock.wait(121)
s.Is(Seq("item:13444,item:22044"), "unchanged in combat")
mock.combat(false)
mock.fire("PLAYER_REGEN_ENABLED")
s.Is(Seq("item:22044,item:13444"), "gem first after combat")
-- The potion cooling down longer than the gem: gem first.
s.cooldowns = { [EMERALD] = { GetTime(), 30 }, [POTION] = { GetTime(), 90 } }
s.Bags({ EMERALD, 1, 2 }, { POTION, 1 })
s.Is(Seq("item:22044,item:13444,item:22044"), "both on cooldown: the sooner one first")

-- Unreadable cooldowns count as ready.
s = Load("FOREVER", "MAGE")
s.cooldowns[RUBY] = { mock.SECRET, mock.SECRET }
s.Bags({ RUBY, 1 }, { POTION, 1 })
s.Is(Seq("item:8008,item:13444"), "secret cooldown")

-- Mists and Retail: the potion isn't ready again before the gem's next charges.
for _, client in ipairs({ "MOP", "RETAIL" }) do
    s = Load(client, "MAGE", 90)
    s.Bags({ GEM, 1, 3 }, { POTION, 3 })
    s.Is(Seq("item:36799,item:13444,item:36799,item:36799,item:13444,item:13444"), client .. " one potion, then the gem's charges")
    s.Bags({ GEM, 1, 3 })
    s.Is("/use item:36799", client .. " a gem's charges alone need no sequence")
end

-- A big stack stays under a macro's 255 characters (EditMacro above checks).
s.Bags({ GEM, 1, 10 }, { POTION, 200 })
assert(select(2, s.Body():match("reset=combat (.*)"):gsub("item:", "")) == 12, s.Body())

-- A gem whose text doesn't hold the client's word for mana still counts.
s = Load("VANILLA", "MAGE")
s.text = "Use: Восполнение 1000 - 1200 ед. маны."
s.Bags({ RUBY, 1 })
s.Is("/use item:8008", "a gem in another client language")

-- Presses, played as the client does (Blizzard's CastSequenceManager.lua): a
-- sequence's place is kept by its text, moves on when its step is used, and is
-- cleared by reset=combat only when combat ends.
s = Load("VANILLA", "MAGE")
local places = {}
local function Press()
    local used
    for line in s.Body():gmatch("[^\n]+") do
        local command, rest = line:match("^/(%a+) (.*)")
        local want, args = (rest or ""):match("^%[(%a+)%] (.*)")
        if command and (not want or (want == "combat") == InCombatLockdown()) then
            args = args or rest
            local id
            if command == "castsequence" then
                local steps = {}
                for step in args:gmatch("item:(%d+)") do steps[#steps + 1] = tonumber(step) end
                local place = places[args] or 1
                id = steps[place]
                local cd = s.cooldowns[id]
                if C_Item.GetItemCount(id) > 0 and not (cd and cd[1] + cd[2] > GetTime()) then
                    places[args] = place < #steps and place + 1 or nil
                else
                    id = nil
                end
            else
                id = tonumber(args:match("item:(%d+)"))
            end
            if id then
                assert(not used, "one press used two items")
                used = id
            end
        end
    end
    if used then
        s.cooldowns[used] = { GetTime(), 120 }
        for i, slot in ipairs(s.bags) do
            if slot[1] == used then
                slot[2] = slot[2] - 1
                if slot[2] == 0 then table.remove(s.bags, i) end
                break
            end
        end
        mock.fire("BAG_UPDATE_DELAYED")
    end
    return used
end
s.Bags({ RUBY, 1 }, { POTION, 3 })
local first = s.Body()
assert(Press() == RUBY, "out of combat the gem is used")
s.Bags({ POTION, 3 }, { RUBY, 1 }) -- conjured again
mock.wait(121)
assert(s.Body() == first, "the macro is back to the same text")
for fight = 1, 2 do
    mock.combat(true)
    assert(Press() == RUBY, "fight " .. fight .. " starts on the gem")
    assert(Press() == POTION, "fight " .. fight .. ": then the potion")
    assert(Press() == nil, "fight " .. fight .. ": both on cooldown")
    mock.combat(false)
    places = {}
    mock.fire("PLAYER_REGEN_ENABLED")
    s.Bags({ POTION, 3 }, { RUBY, 1 })
    mock.wait(121)
end

mock.reset()
print("PASS: a mage's SUI Mana takes mana gems and the best potion in turn, gem first unless it is on cooldown; no gem or another class keeps the plain macro; never written in combat")

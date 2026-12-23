-- Run from the addon root: lua tests/hunter-aspects.lua
-- The Hunter aspect reminder on every client, with the aspects that client's
-- hunters can learn (WhatsTraining's trainer data and wago.tools' spell tables,
-- December 2026): each rank is found and cast, any aspect up hides the icon,
-- Cheetah and Pack are never cast, and Retail, which has no aspect to keep up,
-- gets no icon and no switch.
local mock = dofile("tests/mock.lua")

local HAWK = { 13165, 14318, 14319, 14320, 14321, 14322, 25296 }
local HAWK_TBC = { 13165, 14318, 14319, 14320, 14321, 14322, 25296, 27044 }
-- By client: the aspects a click may cast, ranks lowest first, and those it may not.
local ASPECTS = {
    VANILLA = { cast = { Hawk = HAWK, Monkey = { 13163 }, Beast = { 13161 }, Wild = { 20043, 20190 },
        Falcon = { 469145 }, Viper = { 415423 } }, never = { Cheetah = 5118, Pack = 13159 } },
    TBC = { cast = { Hawk = HAWK_TBC, Monkey = { 13163 }, Beast = { 13161 }, Wild = { 20043, 20190, 27045 },
        Viper = { 34074 } }, never = { Cheetah = 5118, Pack = 13159 } },
    MOP = { cast = { Hawk = { 13165 }, ["Iron Hawk"] = { 109260 } }, never = { Cheetah = 5118, Pack = 13159, Beast = 61648 } },
    FOREVER = { cast = { Hawk = HAWK, Monkey = { 13163 }, Beast = { 13161, 1299445, 1299446, 1299447 },
        Wild = { 20043, 20190 } }, never = { Cheetah = 5118, Pack = 13159 } },
    RETAIL = { cast = {}, never = { Cheetah = 186257, Turtle = 186265, Chameleon = 61648 } },
}

for _, client in ipairs(mock.CLIENTS) do
    mock.reset()
    local names, known, auras = {}, {}, {}
    for aspect, ranks in pairs(ASPECTS[client].cast) do
        for _, id in ipairs(ranks) do names[id] = "Aspect of the " .. aspect end
    end
    for aspect, id in pairs(ASPECTS[client].never) do names[id] = "Aspect of the " .. aspect end

    -- Every way the code may ask; mock.client removes what this client lacks.
    local function Name(id) return names[id] end
    local function Known(id) return known[id] == true end
    C_Spell = { GetSpellName = Name, GetSpellTexture = function(id) return "spell" .. id end,
        IsSpellUsable = function() return true, false end, IsSpellPassive = function() return false end }
    GetSpellInfo, GetSpellTexture = Name, C_Spell.GetSpellTexture
    IsUsableSpell, IsPassiveSpell = C_Spell.IsSpellUsable, function() end
    IsPlayerSpell, IsSpellKnown, C_SpellBook = Known, Known, { IsSpellKnown = Known }
    C_UnitAuras = { GetAuraDataBySpellName = function(_, name) return auras[name] end, GetPlayerAuraBySpellID = function() end }
    UnitClass = function() return "Hunter", "HUNTER" end
    UnitIsDeadOrGhost = function() return false end
    GetItemInfoInstant = function() end
    GameTooltip = CreateFrame("GameTooltip", "GameTooltip")
    LibStub = function() return {} end
    mock.client(client)

    ScarletUI = { db = { global = { xpFoodModule = {}, classBuffReminders = setmetatable({}, { __index = function(t, key)
        t[key] = { enabled = true }
        return t[key]
    end }) } } }
    dofile("Modules/Helpers.lua")
    dofile("Modules/Reminders.lua")
    dofile("Modules/Options.lua")
    ScarletUI:SetupClassBuffs()
    local icon = ScarletUIClassBuffAspect
    local page = ScarletUI:GetRemindersSettingsPage(ScarletUI.db.global, 1).args
    local function Is(cond, what) assert(cond, client .. ": " .. what) end
    local function Shown()
        ScarletUI:UpdateClassBuffs()
        return icon ~= nil and icon.shown
    end

    -- With only the never-cast ones known there is nothing to remind of.
    for _, id in pairs(ASPECTS[client].never) do known[id] = true end
    Is(not Shown(), "icon with no aspect to keep up")
    Is(not page.classBuff_aspect or page.classBuff_aspect.hidden(), "switch with no aspect to keep up")

    -- Each rank as it is learned, on its own.
    for aspect, ranks in pairs(ASPECTS[client].cast) do
        for _, id in ipairs(ranks) do
            known[id] = true
            Is(Shown() and icon.attributes.spell == id, "Aspect of the " .. aspect .. " " .. id .. " not cast")
            Is(not page.classBuff_aspect.hidden(), "switch hidden")
        end
        for _, id in ipairs(ranks) do known[id] = nil end
    end

    -- With all of them known: Hawk (Iron Hawk where it replaces it) is the default.
    local cast = ASPECTS[client].cast
    for _, ranks in pairs(cast) do for _, id in ipairs(ranks) do known[id] = true end end
    local best = cast["Iron Hawk"] or cast.Hawk
    if best then
        best = best[#best]
        Is(Shown() and icon.attributes.spell == best, "the best Hawk is not the default")
        -- Any aspect up hides it; the never-cast ones aren't remembered.
        for aspect in pairs(ASPECTS[client].never) do
            auras["Aspect of the " .. aspect] = {}
            Is(not Shown(), "shown with Aspect of the " .. aspect)
            auras["Aspect of the " .. aspect] = nil
            Is(Shown() and icon.attributes.spell == best, "Aspect of the " .. aspect .. " remembered")
        end
        for aspect, ranks in pairs(cast) do
            auras["Aspect of the " .. aspect] = {}
            Is(not Shown(), "shown with Aspect of the " .. aspect)
            auras["Aspect of the " .. aspect] = nil
            Is(Shown() and icon.attributes.spell == ranks[#ranks], "Aspect of the " .. aspect .. " not remembered")
        end
        -- Where auras can be secret, a secret one counts as up.
        if issecretvalue then
            auras["Aspect of the Hawk"] = mock.SECRET
            Is(not Shown(), "secret aspect counted as missing")
        end
    end
end

print("PASS: the Hunter aspect reminder on every client: every rank, any aspect hides it, Cheetah and Pack are never cast, none on Retail")

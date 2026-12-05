-- Run from the addon root: lua tests/class-buffs-clients.lua
-- Class buffs on every client, each with its own API (tests/mock.lua's
-- profiles): the module loads, a self buff shows on the player, a group buff
-- finds a party member in range, a secret aura counts as buffed, and a spell
-- that is a passive on that client gets no icon and no switch. Omen of Clarity
-- is a buff on Era, TBC and Forever but a passive on Mists and Retail, where
-- v1.19.0 still showed its icon (fixed in commit 952ee6e).
local mock = dofile("tests/mock.lua")

local SPELLS = { [1126] = "Mark of the Wild", [467] = "Thorns", [16864] = "Omen of Clarity" }
-- Spells that are passives, by client.
local PASSIVE = { MOP = { [16864] = true }, RETAIL = { [16864] = true } }

for _, client in ipairs(mock.CLIENTS) do
    mock.reset()
    local passive = PASSIVE[client] or {}
    local auras = { player = {}, party1 = {} }

    -- Every way the code may ask; mock.client removes what this client lacks.
    local function Name(id) return SPELLS[id] end
    local function Known(id) return SPELLS[id] ~= nil end
    C_Spell = {
        GetSpellName = Name,
        GetSpellTexture = function(id) return "spell" .. id end,
        IsSpellUsable = function() return true, false end,
        IsSpellInRange = function() return true end,
        IsSpellPassive = function(id) return passive[id] == true end,
    }
    GetSpellInfo = Name
    GetSpellTexture = C_Spell.GetSpellTexture
    IsUsableSpell = C_Spell.IsSpellUsable
    IsSpellInRange = function() return 1 end
    IsPassiveSpell = function(id) return passive[id] and 1 or nil end
    IsPlayerSpell, IsSpellKnown = Known, Known
    C_SpellBook = { IsSpellKnown = Known }
    C_UnitAuras = {
        GetAuraDataBySpellName = function(unit, name) return auras[unit][name] end,
        GetPlayerAuraBySpellID = function() end,
    }
    UnitClass = function() return "Druid", "DRUID" end
    UnitIsDeadOrGhost = function() return false end
    UnitIsConnected = function() return true end
    UnitIsUnit = function() return false end
    UnitName = function(unit) return unit == "party1" and "Bob" or "Me" end
    IsInRaid = function() return false end
    IsInGroup = function() return true end
    GetNumSubgroupMembers = function() return 1 end
    GetNumGroupMembers = function() return 2 end
    IsControlKeyDown = function() return false end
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
    local page = ScarletUI:GetRemindersSettingsPage(ScarletUI.db.global, 1).args
    local wild, thorns, omen = ScarletUIClassBuffMarkOfTheWild, ScarletUIClassBuffThorns, ScarletUIClassBuffOmenOfClarity
    local function Is(cond, what) assert(cond, client .. ": " .. what) end

    -- The group buff goes to the first unbuffed member in range, here the player.
    Is(wild and wild.shown and wild.attributes.unit == "player" and wild.count.text == 2, "Mark of the Wild not offered")
    auras.player["Mark of the Wild"] = {}
    ScarletUI:UpdateClassBuffs()
    Is(wild.shown and wild.attributes.unit == "party1" and wild.hint:find("on Bob"), "Mark of the Wild not offered to party1")
    Is(thorns.shown and thorns.attributes.spell == 467 and thorns.attributes.unit == "player", "Thorns not offered")
    Is(not page.classBuff_thorns.hidden(), "Thorns switch hidden")

    if passive[16864] then
        Is(not (omen and omen.shown), "icon for Omen of Clarity, a passive here")
        Is(page.classBuff_omenOfClarity.hidden(), "switch for Omen of Clarity, a passive here")
    else
        Is(omen.shown and omen.attributes.spell == 16864, "Omen of Clarity not offered")
        Is(not page.classBuff_omenOfClarity.hidden(), "Omen of Clarity switch hidden")
    end

    -- Where auras can be secret, a secret one counts as buffed.
    if issecretvalue then
        auras.player.Thorns = mock.SECRET
        ScarletUI:UpdateClassBuffs()
        Is(not thorns.shown, "secret Thorns aura counted as missing")
    end
end

print("PASS: class buffs on every client: group and self buffs offered, secret auras count as buffed, passives get no icon or switch")

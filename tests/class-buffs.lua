-- Run from the addon root: lua tests/class-buffs.lua
-- Class buff reminders: an icon that casts the player's missing class buff,
-- on the player for a self buff, on a group member in range for a group buff.
local mock = dofile("tests/mock.lua")
GameTooltip = CreateFrame("GameTooltip", "GameTooltip")

local SECRET = mock.SECRET
local dead, class = false, "MAGE"
UnitIsDeadOrGhost = function(unit) return unit == "player" and dead or unit == "party3" end
UnitClass = function() return "Mage", class end
IsControlKeyDown = function() return false end

-- Spells this client has, by name, and the ranks the player knows.
local NAMES = {
    [1459] = "Arcane Intellect", [10156] = "Arcane Intellect", [10157] = "Arcane Intellect",
    [23028] = "Arcane Brilliance",
    [168] = "Frost Armor", [7301] = "Frost Armor", [7302] = "Ice Armor", [7320] = "Ice Armor",
    [6117] = "Mage Armor",
    [1243] = "Power Word: Fortitude", [588] = "Inner Fire",
    [6673] = "Battle Shout", [5242] = "Battle Shout",
}
-- Spells the player lacks the mana or rage for.
local short = {}
local known = { [1459] = true, [10156] = true, [10157] = true, [168] = true, [7301] = true,
    [7302] = true, [7320] = true }
C_Spell = {
    GetSpellName = function(id) return NAMES[id] end,
    GetSpellTexture = function(id) return "spell" .. id end,
    IsSpellUsable = function(id) return not short[id], short[id] == true end,
    IsSpellInRange = function(id, unit)
        assert(known[id], "range checked with an unknown spell")
        return unit ~= "party2"
    end,
}
IsPlayerSpell = function(id) return known[id] == true end

-- Auras by unit and name; "error" makes the lookup fail.
local auras = { player = {}, party1 = {}, party2 = {}, party3 = {}, raid1 = {}, raid2 = {} }
C_UnitAuras = { GetAuraDataBySpellName = function(unit, name, filter)
    assert(filter == "HELPFUL")
    local aura = auras[unit][name]
    if aura == "error" then error("restricted") end
    return aura
end }

local raid, partySize = false, 0
IsInRaid = function() return raid end
IsInGroup = function() return raid or partySize > 0 end
GetNumSubgroupMembers = function() return partySize end
GetNumGroupMembers = function() return raid and 2 or partySize + 1 end
UnitIsUnit = function(a, b) return a == "raid2" and b == "player" end
UnitIsConnected = function() return true end
UnitName = function(unit) return unit == "party1" and SECRET or ({ party2 = "Bob", raid1 = "Ann" })[unit] end

local Wait, Pending = mock.wait, mock.pending

ScarletUI = { db = { global = { xpFoodModule = {}, classBuffReminders = setmetatable({}, { __index = function(t, key)
    t[key] = { enabled = true }
    return t[key]
end }) } } }
dofile("Modules/Helpers.lua")
-- Read once, on load. 1001 and 1002 are weapons (class 2), 1003 a shield (class 4).
GetItemInfoInstant = function(id) return id, nil, nil, nil, nil, id == 1003 and 4 or 2, 0 end
dofile("Modules/Reminders.lua")
LibStub = function() return {} end
dofile("Modules/Options.lua")

ScarletUI:SetupClassBuffs()
local intellect, armor = ScarletUIClassBuffArcaneIntellect, ScarletUIClassBuffMageArmor
assert(#ScarletUI.classBuffFrames == 2 and intellect and armor)
-- Right-click casts, like the other reminders; left-click casts nothing.
assert(intellect.template == "SecureActionButtonTemplate" and intellect.attributes.type2 == "spell")
assert(intellect.attributes.type == nil and intellect.attributes.type1 == nil and intellect.attributes["ctrl-type1"] == nil)
assert(intellect.events.GROUP_ROSTER_UPDATE and intellect.events.UNIT_AURA and armor.unitEvents.UNIT_AURA == "player")

-- Solo and unbuffed: the highest known rank, cast on the player.
assert(intellect.shown and intellect.attributes.spell == 10157 and intellect.attributes.unit == "player")
assert(intellect.spellID == 10157 and intellect.texture.file == "spell10157" and intellect.hint:find("on yourself"))
-- No armor worn: the best known one, Ice Armor, at its highest known rank.
assert(armor.shown and armor.attributes.spell == 7320 and armor.attributes.unit == "player")

-- Either version counts: Arcane Brilliance on the player hides it.
auras.player["Arcane Brilliance"] = {}
ScarletUI:UpdateClassBuffs()
assert(not intellect.shown)

-- In a party: party1 lacks it; party2 lacks it out of range; party3 is dead.
partySize = 3
intellect.scripts.OnEvent(intellect, "GROUP_ROSTER_UPDATE")
assert(not intellect.shown) -- throttled
Wait(0.5)
assert(intellect.shown and intellect.attributes.unit == "party1" and intellect.count.text == "")
assert(intellect.hint == "Right-click to cast Arcane Intellect on a group member.") -- secret name
-- party2 is rechecked until in range; then two lack it.
assert(Pending() == 1)
C_Spell.IsSpellInRange = function() return true end
Wait(5)
assert(intellect.attributes.unit == "party1" and intellect.count.text == 2)

-- A burst of aura events updates once; another unit token for a member is ignored.
auras.party1["Arcane Intellect"] = {}
-- Spread over more than the delay, so a steady stream cannot hold the update off.
for burst = 1, 3 do
    intellect.scripts.OnEvent(intellect, "UNIT_AURA", "party1")
    if burst < 3 then Wait(0.2) end
end
intellect.scripts.OnEvent(intellect, "UNIT_AURA", "nameplate1")
assert(Pending() == 1 and intellect.attributes.unit == "party1")
Wait(0.1)
assert(intellect.attributes.unit == "party2" and intellect.hint:find("on Bob") and intellect.count.text == "")
-- Secret or unreadable auras count as buffed.
auras.party2["Arcane Intellect"] = SECRET
ScarletUI:UpdateClassBuffs()
assert(not intellect.shown)
auras.party2["Arcane Intellect"] = "error"
ScarletUI:UpdateClassBuffs()
assert(not intellect.shown)

-- A raid: the player's own raid unit is not counted twice.
partySize, raid = 0, true
auras.player["Arcane Brilliance"] = nil
ScarletUI:UpdateClassBuffs()
assert(intellect.attributes.unit == "player" and intellect.count.text == 2)
auras.player["Arcane Intellect"] = {}
ScarletUI:UpdateClassBuffs()
assert(intellect.attributes.unit == "raid1" and intellect.hint:find("on Ann") and intellect.count.text == "")
raid = false

-- The armor worn last is the one cast once it drops.
auras.player["Frost Armor"] = {}
armor.scripts.OnEvent(armor, "UNIT_AURA", "player")
Wait(0.5)
assert(not armor.shown)
auras.player["Frost Armor"] = nil
ScarletUI:UpdateClassBuffs()
assert(armor.shown and armor.attributes.spell == 7301)

-- Out of mana: hidden until a power change finds enough.
short[7301] = true
ScarletUI:UpdateClassBuffs()
assert(not armor.shown)
short[7301] = nil
armor.scripts.OnEvent(armor, "UNIT_POWER_UPDATE", "player")
Wait(0.5)
assert(armor.shown and armor.attributes.spell == 7301)

-- Combat hides it and changes nothing until it ends; so does death.
armor.scripts.OnEvent(armor, "PLAYER_REGEN_DISABLED")
mock.combat(true)
assert(not armor.shown)
ScarletUI:UpdateClassBuffs()
Wait(10)
mock.combat(false)
armor.scripts.OnEvent(armor, "PLAYER_REGEN_ENABLED")
assert(armor.shown)
dead = true
ScarletUI:UpdateClassBuffs()
assert(not armor.shown)
dead = false

-- One switch per class buff on the Reminders page, shown once a rank is known.
local page = ScarletUI:GetRemindersSettingsPage(ScarletUI.db.global, 1)
local option = page.args.classBuff_mageArmor
assert(not page.hidden() and option.name == "Frost, Ice, Mage or Molten Armor" and not option.hidden())
assert(page.args.classBuff_arcaneIntellect.desc:find("party or raid member"))
option.set(nil, false)
assert(not armor.shown and not option.get() and ScarletUI.db.global.classBuffReminders.mageArmor.enabled == false)
option.set(nil, true)
assert(armor.shown)
known[168], known[7301], known[7302], known[7320] = nil, nil, nil, nil
assert(option.hidden())
ScarletUI:UpdateClassBuffs()
assert(not armor.shown)

-- Classes with no buffs here get no icons; neither do buffs the client lacks.
-- A Paladin is one by design (blessings are left to PallyPower): its Reminders
-- page has no class buff switch. That is why none showed after v1.17.0.
ScarletUI.classBuffFrames = nil
for _, token in ipairs({ "ROGUE", "PALADIN" }) do
    class = token
    ScarletUI:SetupClassBuffs()
    assert(ScarletUI.classBuffFrames == nil)
    for key in pairs(ScarletUI:GetRemindersSettingsPage(ScarletUI.db.global, 1).args) do
        assert(not key:find("^classBuff_"), key)
    end
end
class = "PRIEST"
ScarletUI:SetupClassBuffs()
assert(#ScarletUI.classBuffFrames == 2 and ScarletUIClassBuffFortitude and ScarletUIClassBuffInnerFire)
assert(ScarletUI.classBuffFrames[2].buff.key == "innerFire") -- not Divine Spirit
-- A priest who knows no rank yet: no icon, no switch.
local fortitude = ScarletUIClassBuffFortitude
local fortitudeOption = ScarletUI:GetRemindersSettingsPage(ScarletUI.db.global, 1).args.classBuff_fortitude
assert(not fortitude.shown and fortitudeOption.hidden())
-- A spellbook that is not ready at login: once the rank is known, the next
-- SPELLS_CHANGED shows the icon, and the switch is shown when the page is drawn.
known[1243] = true
assert(not fortitudeOption.hidden())
fortitude.scripts.OnEvent(fortitude, "SPELLS_CHANGED")
Wait(0.5)
assert(fortitude.shown and fortitude.attributes.spell == 1243 and fortitude.attributes.unit == "player")
known[1243] = nil
ScarletUI:UpdateClassBuffs()

-- Classic's Battle Shout costs rage, which drains out of combat: no icon until
-- there is rage for it. Power changes are ignored while it is not short.
ScarletUI.classBuffFrames = nil
class, known[5242], known[6673] = "WARRIOR", true, true
short[5242] = true
ScarletUI:SetupClassBuffs()
local shout = ScarletUIClassBuffBattleShout
assert(shout.unitEvents.UNIT_POWER_UPDATE == "player" and not shout.shown)
short[5242] = nil
shout.scripts.OnEvent(shout, "UNIT_POWER_UPDATE", "player")
Wait(0.5)
assert(shout.shown and shout.attributes.spell == 5242)
shout.scripts.OnEvent(shout, "UNIT_POWER_UPDATE", "player")
assert(Pending() == 0)

-- Druid: Mark of the Wild, Thorns and Omen of Clarity, the self ones on the player.
ScarletUI.classBuffFrames = nil
NAMES[1126], NAMES[782], NAMES[9910], NAMES[16864] = "Mark of the Wild", "Thorns", "Thorns", "Omen of Clarity"
class, known[467], known[782], known[16864] = "DRUID", true, true, true
ScarletUI:SetupClassBuffs()
local thorns, omen = ScarletUIClassBuffThorns, ScarletUIClassBuffOmenOfClarity
assert(#ScarletUI.classBuffFrames == 3 and thorns and omen and ScarletUI.classBuffFrames[1].buff.key == "markOfTheWild")
assert(thorns.shown and thorns.attributes.spell == 782 and thorns.attributes.unit == "player")
assert(omen.shown and omen.attributes.spell == 16864 and omen.attributes.unit == "player")
local druidPage = ScarletUI:GetRemindersSettingsPage(ScarletUI.db.global, 1)
assert(druidPage.args.classBuff_thorns.name == "Thorns" and not druidPage.args.classBuff_thorns.hidden())
assert(druidPage.args.classBuff_omenOfClarity.name == "Omen of Clarity")
auras.player.Thorns, auras.player["Omen of Clarity"] = {}, {}
ScarletUI:UpdateClassBuffs()
assert(not thorns.shown and not omen.shown)
-- Mists and Retail: Omen of Clarity is a passive with no buff, so neither
-- the icon nor the switch shows for it.
auras.player["Omen of Clarity"] = nil
C_Spell.IsSpellPassive = function(id) return id == 16864 end
ScarletUI:UpdateClassBuffs()
assert(not omen.shown and druidPage.args.classBuff_omenOfClarity.hidden())
C_Spell.IsSpellPassive = nil
-- Omen of Clarity is a talent before Forever: no switch without it.
known[467], known[782], known[16864] = nil, nil, nil
assert(druidPage.args.classBuff_omenOfClarity.hidden())

-- Hunter aspects: a self buff beside Trueshot Aura, with its own switch. Any
-- aspect hides it; a click never casts Cheetah or Pack.
ScarletUI.classBuffFrames = nil
for id, name in pairs({ [19506] = "Trueshot Aura", [13165] = "Aspect of the Hawk", [14318] = "Aspect of the Hawk",
    [13163] = "Aspect of the Monkey", [5118] = "Aspect of the Cheetah", [13159] = "Aspect of the Pack",
    [20043] = "Aspect of the Wild" }) do NAMES[id] = name end
class, known[5118], known[13159] = "HUNTER", true, true
ScarletUI:SetupClassBuffs()
local aspect = ScarletUIClassBuffAspect
assert(#ScarletUI.classBuffFrames == 2 and ScarletUI.classBuffFrames[1].buff.key == "trueshotAura"
    and ScarletUI.classBuffFrames[2] == aspect, "aspect: not beside Trueshot Aura")
local aspectOption = ScarletUI:GetRemindersSettingsPage(ScarletUI.db.global, 1).args.classBuff_aspect
local function Aspects(name)
    for aura in pairs(auras.player) do if aura:find("^Aspect") then auras.player[aura] = nil end end
    if name then auras.player[name] = {} end
    aspect.scripts.OnEvent(aspect, "UNIT_AURA", "player")
    Wait(0.5)
end
assert(not aspect.shown and aspectOption.hidden(), "aspect: offered with only Cheetah and Pack known")
known[13163] = true
Aspects()
assert(aspect.shown and aspect.attributes.spell == 13163, "aspect: Monkey not cast before Hawk is known")
known[13165], known[14318], known[20043] = true, true, true
Aspects()
assert(aspect.shown and aspect.attributes.spell == 14318 and aspect.attributes.unit == "player"
    and aspect.attributes.type2 == "spell", "aspect: highest Hawk is not the default")
for _, name in ipairs({ "Aspect of the Hawk", "Aspect of the Monkey", "Aspect of the Cheetah", "Aspect of the Pack",
    "Aspect of the Wild" }) do
    Aspects(name)
    assert(not aspect.shown, "aspect: shown with " .. name)
end
-- The last one seen is cast, and travelling after it doesn't replace it.
Aspects("Aspect of the Monkey")
Aspects()
assert(aspect.shown and aspect.attributes.spell == 13163, "aspect: the last one seen is not cast")
for _, name in ipairs({ "Aspect of the Cheetah", "Aspect of the Pack" }) do
    Aspects(name)
    Aspects()
    assert(aspect.shown and aspect.attributes.spell == 13163, "aspect: " .. name .. " was remembered")
end
assert(aspectOption.name == "Hunter Aspect" and not aspectOption.hidden() and aspectOption.get(), "aspect: no switch")
aspectOption.set(nil, false)
assert(not aspect.shown and ScarletUI.db.global.classBuffReminders.aspect.enabled == false
    and ScarletUI.db.global.classBuffReminders.trueshotAura.enabled, "aspect: its switch is not its own")
aspectOption.set(nil, true)
assert(aspect.shown)
Aspects()
for _, id in ipairs({ 5118, 13159, 13163, 13165, 14318, 20043 }) do known[id] = nil end

-- Shaman weapon imbues: shown while a weapon hand has no temporary enchant;
-- right-click casts the imbue, left-click picks one per hand (per character),
-- defaulting to the one cast last.
ScarletUI.classBuffFrames = nil
ScarletUI.db.char = { weaponImbues = {} }
local buttons = {}
local createButton = ScarletUI.CreateIconButton
function ScarletUI:CreateIconButton(...)
    local button = createButton(self, ...)
    buttons[#buttons + 1] = button
    return button
end
NAMES[8017], NAMES[8024], NAMES[8027], NAMES[8232] =
    "Rockbiter Weapon", "Flametongue Weapon", "Flametongue Weapon", "Windfury Weapon"
class, known[8017], known[8024], known[8027], known[8232] = "SHAMAN", true, true, true, true
local mainEnchant, offEnchant, offHand = false, false, 1002
GetWeaponEnchantInfo = function()
    return mainEnchant, mainEnchant and 60000 or nil, nil, nil, offEnchant, offEnchant and 120000 or nil, nil, nil
end
GetInventoryItemID = function(_, slot) return slot == 16 and 1001 or slot == 17 and offHand or nil end
ScarletUI:SetupClassBuffs()
local imbue = ScarletUIClassBuffWeaponImbue
assert(#ScarletUI.classBuffFrames == 1 and imbue and ScarletUI.classBuffFrames[1].buff.key == "weaponImbue")
assert(imbue.attributes.type2 == "macro" and imbue.attributes.type == nil)
-- Bare hands: the first known imbue, at its highest rank, for the main hand.
assert(imbue.shown and imbue.spellID == 8017 and imbue.texture.file == "spell8017")
assert(imbue.attributes.macrotext2 == "/cast Rockbiter Weapon" and imbue.hint:find("main hand"))
assert(#imbue.items == 3 and imbue.items[2] == 8027 and imbue.items[3] == 8232)
-- Casting one makes it the default; other casts change nothing.
imbue.scripts.OnEvent(imbue, "UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 8232)
imbue.scripts.OnEvent(imbue, "UNIT_SPELLCAST_SUCCEEDED", "player", "guid", SECRET)
imbue.scripts.OnEvent(imbue, "UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 324)
assert(ScarletUI.db.char.weaponImbues.last == 4)
imbue.scripts.OnEvent(imbue, "UNIT_INVENTORY_CHANGED", "player")
assert(imbue.spellID == 8232 and imbue.attributes.macrotext2 == "/cast Windfury Weapon")
-- The main hand imbued: the off hand is next; an update is due when the imbue runs out.
mainEnchant = true
imbue.scripts.OnEvent(imbue, "UNIT_INVENTORY_CHANGED", "player")
assert(imbue.shown and imbue.hint:find("off hand") and imbue.spellID == 8232 and Pending() == 1)
-- Picking Flametongue in the list holds for the off hand only.
local flametongue
for _, button in ipairs(buttons) do
    if button.parent ~= UIParent and button.itemID == 8027 and button.shown then flametongue = button end
end
assert(flametongue and flametongue.spellID == 8027 and flametongue.texture.file == "spell8027")
flametongue.scripts.OnClick()
assert(ScarletUI.db.char.weaponImbues[17] == 2 and ScarletUI.db.char.weaponImbues[16] == nil)
assert(imbue.spellID == 8027 and imbue.attributes.macrotext2 == "/cast Flametongue Weapon")
mainEnchant = false
ScarletUI:UpdateClassBuffs()
assert(imbue.spellID == 8232 and imbue.hint:find("main hand"))
-- Clicking the pick again goes back to the last cast.
mainEnchant = true
ScarletUI:UpdateClassBuffs()
flametongue.scripts.OnClick()
assert(ScarletUI.db.char.weaponImbues[17] == nil and imbue.spellID == 8232)
-- Both hands imbued, or a shield in the off hand: nothing to show.
offEnchant = true
ScarletUI:UpdateClassBuffs()
assert(not imbue.shown)
offEnchant, offHand = false, 1003
ScarletUI:UpdateClassBuffs()
assert(not imbue.shown)
-- Unreadable enchants count as imbued; so does lacking the mana, until it returns.
mainEnchant, offHand = false, nil
GetWeaponEnchantInfo = function() return SECRET end
ScarletUI:UpdateClassBuffs()
assert(not imbue.shown)
GetWeaponEnchantInfo = function() return false end
short[8232] = true
ScarletUI:UpdateClassBuffs()
assert(not imbue.shown)
short[8232] = nil
imbue.scripts.OnEvent(imbue, "UNIT_POWER_UPDATE", "player")
assert(imbue.shown and imbue.spellID == 8232)
-- Hidden in combat.
imbue.scripts.OnEvent(imbue, "PLAYER_REGEN_DISABLED")
assert(not imbue.shown)
imbue.scripts.OnEvent(imbue, "PLAYER_REGEN_ENABLED")
assert(imbue.shown)
-- Its switch shows once an imbue is known, and says how to pick.
local imbueOption = ScarletUI:GetRemindersSettingsPage(ScarletUI.db.global, 1).args.classBuff_weaponImbue
assert(imbueOption and not imbueOption.hidden() and imbueOption.desc:find("left%-click it to choose"))
known[8017], known[8024], known[8027], known[8232] = nil, nil, nil, nil
assert(imbueOption.hidden())
ScarletUI:UpdateClassBuffs()
assert(not imbue.shown)

print("PASS: class buff reminders cast the highest known rank on the player or a group member in range, count either version, treat secret auras as buffed, throttle events, remember the armor worn, cover Druid Thorns and Omen of Clarity and Hunter aspects, hide in combat and death and without the power to cast, and have a switch each; Shaman imbues are picked per hand and default to the last cast")

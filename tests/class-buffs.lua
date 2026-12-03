-- Run from the addon root: lua tests/class-buffs.lua
-- Class buff reminders: an icon that casts the player's missing class buff,
-- on the player for a self buff, on a group member in range for a group buff.
local function noop() end
local widgets = {}
local function Widget(kind, name, parent, template)
    local widget = { kind = kind, name = name, parent = parent, template = template, scripts = {}, attributes = {},
        events = {}, unitEvents = {}, shown = true }
    widget.SetScript = function(self, script, fn) self.scripts[script] = fn end
    widget.SetAttribute = function(self, attribute, value)
        assert(not InCombatLockdown(), "attribute changed in combat")
        self.attributes[attribute] = value
    end
    widget.Show = function(self) self.shown = true end
    widget.Hide = function(self) self.shown = false end
    widget.SetShown = function(self, shown) self.shown = shown and true or false end
    widget.IsShown = function(self) return self.shown end
    widget.SetText = function(self, text) self.text = text end
    widget.SetTexture = function(self, texture) self.icon = texture end
    widget.RegisterEvent = function(self, event) self.events[event] = true end
    widget.RegisterUnitEvent = function(self, event, unit) self.unitEvents[event] = unit end
    widget.CreateTexture = function() return Widget("Texture") end
    widget.CreateFontString = function() return Widget("FontString") end
    if name then widgets[name] = widget end
    return setmetatable(widget, { __index = function() return noop end })
end
CreateFrame = Widget
UIParent = Widget("Frame")
GameTooltip = Widget("Frame")

local SECRET = {}
issecretvalue = function(value) return value == SECRET end
local combat, dead, class = false, false, "MAGE"
InCombatLockdown = function() return combat end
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

local clock, timers = 0, {}
GetTime = function() return clock end
C_Timer = { NewTimer = function(delay, fn)
    local timer = { at = clock + delay, fn = fn }
    timer.Cancel = function() timer.cancelled = true end
    timers[#timers + 1] = timer
    return timer
end }
local function Wait(seconds)
    clock = clock + seconds
    local due = {}
    for index = #timers, 1, -1 do
        local timer = timers[index]
        if timer.cancelled or timer.at <= clock then table.remove(timers, index) end
        if not timer.cancelled and timer.at <= clock then due[#due + 1] = timer end
    end
    for _, timer in ipairs(due) do timer.fn() end
end
local function Pending()
    local count = 0
    for _, timer in ipairs(timers) do if not timer.cancelled then count = count + 1 end end
    return count
end

ScarletUI = { db = { global = { xpFoodModule = {}, classBuffReminders = setmetatable({}, { __index = function(t, key)
    t[key] = { enabled = true }
    return t[key]
end }) } } }
function ScarletUI:CreateIconButton(parent, _, name, template)
    local button = Widget("Button", name, parent, template)
    button.texture = Widget("Texture")
    return button
end
dofile("Modules/Reminders.lua")
LibStub = function() return {} end
dofile("Modules/Options.lua")

ScarletUI:SetupClassBuffs()
local intellect, armor = widgets.ScarletUIClassBuffArcaneIntellect, widgets.ScarletUIClassBuffMageArmor
assert(#ScarletUI.classBuffFrames == 2 and intellect and armor)
assert(intellect.template == "SecureActionButtonTemplate" and intellect.attributes.type == "spell")
-- Ctrl-click resets the bar without casting: a macro with no text.
assert(intellect.attributes["ctrl-type1"] == "macro" and intellect.attributes["ctrl-macrotext1"] == nil)
assert(intellect.events.GROUP_ROSTER_UPDATE and intellect.events.UNIT_AURA and armor.unitEvents.UNIT_AURA == "player")

-- Solo and unbuffed: the highest known rank, cast on the player.
assert(intellect.shown and intellect.attributes.spell == 10157 and intellect.attributes.unit == "player")
assert(intellect.spellID == 10157 and intellect.texture.icon == "spell10157" and intellect.hint:find("on yourself"))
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
assert(intellect.hint == "Click to cast Arcane Intellect on a group member.") -- secret name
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
combat = true
assert(not armor.shown)
ScarletUI:UpdateClassBuffs()
Wait(10)
combat = false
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
ScarletUI.classBuffFrames = nil
class = "ROGUE"
ScarletUI:SetupClassBuffs()
assert(ScarletUI.classBuffFrames == nil)
class = "PRIEST"
ScarletUI:SetupClassBuffs()
assert(#ScarletUI.classBuffFrames == 2 and widgets.ScarletUIClassBuffFortitude and widgets.ScarletUIClassBuffInnerFire)
assert(ScarletUI.classBuffFrames[2].buff.key == "innerFire") -- not Divine Spirit
-- A priest who knows no rank yet: no icon, no switch.
assert(not widgets.ScarletUIClassBuffFortitude.shown and ScarletUI:GetRemindersSettingsPage(ScarletUI.db.global, 1).args.classBuff_fortitude.hidden())

-- Classic's Battle Shout costs rage, which drains out of combat: no icon until
-- there is rage for it. Power changes are ignored while it is not short.
ScarletUI.classBuffFrames = nil
class, known[5242], known[6673] = "WARRIOR", true, true
short[5242] = true
ScarletUI:SetupClassBuffs()
local shout = widgets.ScarletUIClassBuffBattleShout
assert(shout.unitEvents.UNIT_POWER_UPDATE == "player" and not shout.shown)
short[5242] = nil
shout.scripts.OnEvent(shout, "UNIT_POWER_UPDATE", "player")
Wait(0.5)
assert(shout.shown and shout.attributes.spell == 5242)
shout.scripts.OnEvent(shout, "UNIT_POWER_UPDATE", "player")
assert(Pending() == 0)

print("PASS: class buff reminders cast the highest known rank on the player or a group member in range, count either version, treat secret auras as buffed, throttle events, remember the armor worn, hide in combat and death and without the power to cast, and have a switch each")

-- Run from the addon root: lua tests/warlock-stones.lua
-- Warlock stone reminders: an icon that casts the highest known rank of Create
-- Healthstone or Create Soulstone while the bags hold no stone of that kind,
-- of any rank, and at least one Soul Shard.
local mock = dofile("tests/mock.lua")
local interface = mock.PROFILES.FOREVER.interface
GetBuildInfo = function() return "mock", "0", "Dec 1 2026", interface end
GameTooltip = CreateFrame("GameTooltip", "GameTooltip")

local SECRET = mock.SECRET
local SHARD = 6265
local class = "WARLOCK"
UnitClass = function() return "Warlock", class end
UnitIsDeadOrGhost = function() return false end
IsControlKeyDown = function() return false end

local NAMES = {}
for _, id in ipairs({ 6201, 6202, 5699, 11729, 11730, 27230 }) do NAMES[id] = "Create Healthstone" end
for _, id in ipairs({ 693, 20752, 20755, 20756, 20757, 27238 }) do NAMES[id] = "Create Soulstone" end
local known = { [6201] = true, [6202] = true, [693] = true }
C_Spell = {
    GetSpellName = function(id) return NAMES[id] end,
    GetSpellTexture = function(id) return "spell" .. id end,
}
IsPlayerSpell = function(id) return known[id] == true end

-- Bag counts by item ID.
local counts = { [SHARD] = 2 }
local secretItem
GetItemCount = function(id) return id == secretItem and SECRET or counts[id] or 0 end
GetItemInfo = function() end
GetItemInfoInstant = function(id) return id end

ScarletUI = { db = { global = { warlockStoneReminders = { healthstone = true, soulstone = true }, xpFoodModule = {} } } }
dofile("Modules/Helpers.lua")
function ScarletUI:IsSettingsPageEnabled() return true end
dofile("Modules/Reminders.lua")
LibStub = function() return {} end
dofile("Modules/Options.lua")

ScarletUI:SetupWarlockStones()
local health, soul = ScarletUIWarlockHealthstone, ScarletUIWarlockSoulstone
assert(#ScarletUI.warlockStoneFrames == 2 and health and soul)
assert(health.template == "SecureActionButtonTemplate" and health.attributes.type2 == "spell")
assert(soul.events.BAG_UPDATE_DELAYED and soul.events.SPELLS_CHANGED)

-- No stones: the highest known rank of each, cast on the player.
assert(health.shown and health.attributes.spell == 6202 and health.attributes.unit == "player")
assert(soul.shown and soul.attributes.spell == 693 and soul.texture.file == "spell693")
assert(health.hint == "Right-click to cast Create Healthstone. Uses a Soul Shard; you have 2.", health.hint)

-- A stone of any rank hides it, improved ones too; used or gone, it is back.
counts[5512] = 1 -- Minor Healthstone, below the known rank
mock.fire("BAG_UPDATE_DELAYED")
assert(not health.shown and soul.shown)
counts[5512] = nil
counts[19013] = 1 -- Major Healthstone, improved
mock.fire("BAG_UPDATE_DELAYED")
assert(not health.shown)
counts[19013], counts[22105] = nil, 1 -- Master Healthstone, improved (TBC)
mock.fire("BAG_UPDATE_DELAYED")
assert(not health.shown)
counts[22105] = nil
mock.fire("BAG_UPDATE_DELAYED")
assert(health.shown)
counts[16896] = 1 -- Major Soulstone
mock.fire("BAG_UPDATE_DELAYED")
assert(not soul.shown and health.shown)
counts[16896] = nil
mock.fire("BAG_UPDATE_DELAYED")
assert(soul.shown)

-- No Soul Shard: both hidden; one shard brings them back.
counts[SHARD] = 0
mock.fire("BAG_UPDATE_DELAYED")
assert(not health.shown and not soul.shown)
counts[SHARD] = 1
mock.fire("BAG_UPDATE_DELAYED")
assert(health.shown and soul.shown and health.hint:find("you have 1", 1, true))

-- Secret counts are quiet: a stone's, or the shards'.
secretItem = 16893
mock.fire("BAG_UPDATE_DELAYED")
assert(not soul.shown and health.shown)
secretItem = SHARD
mock.fire("BAG_UPDATE_DELAYED")
assert(not soul.shown and not health.shown)
secretItem = nil
mock.fire("BAG_UPDATE_DELAYED")
assert(soul.shown and health.shown)

-- A new rank learned is the one cast; TBC's top ranks are above Forever's.
known[5699], known[20752] = true, true
mock.fire("SPELLS_CHANGED")
assert(health.attributes.spell == 5699 and soul.attributes.spell == 20752)
known[11730], known[27230], known[20757], known[27238] = true, true, true, true
mock.fire("SPELLS_CHANGED")
assert(health.attributes.spell == 27230 and soul.attributes.spell == 27238)
known[27230], known[27238] = nil, nil
mock.fire("SPELLS_CHANGED")
assert(health.attributes.spell == 11730 and soul.attributes.spell == 20757)

-- Combat hides them and nothing changes until it ends; then they catch up.
mock.fire("PLAYER_REGEN_DISABLED")
mock.combat(true)
assert(not health.shown and not soul.shown)
counts[5509] = 1
mock.fire("BAG_UPDATE_DELAYED")
ScarletUI:UpdateWarlockStones()
assert(not health.shown and not soul.shown and health.attributes.spell == 11730)
mock.combat(false)
mock.fire("PLAYER_REGEN_ENABLED")
assert(not health.shown and soul.shown)
counts[5509] = nil
mock.fire("BAG_UPDATE_DELAYED")
assert(health.shown)

-- The settings: a switch each on the Reminders page, on by default.
local page = ScarletUI:GetRemindersSettingsPage(ScarletUI.db.global, 1)
local healthOption, soulOption = page.args.warlockStoneHealthstone, page.args.warlockStoneSoulstone
assert(not page.hidden() and healthOption.type == "toggle" and soulOption.type == "toggle")
assert(healthOption.get() == true and soulOption.get() == true and not healthOption.hidden())
assert(healthOption.desc:find("Soul Shard", 1, true))
-- Next to the conjure settings' place on the page.
assert(healthOption.order > 2.9 and healthOption.order < 3 and soulOption.order > healthOption.order)
soulOption.set(nil, false)
assert(not soul.shown and health.shown and ScarletUI.db.global.warlockStoneReminders.soulstone == false)
soulOption.set(nil, true)
assert(soul.shown)

-- No rank known: no icon, no switch.
for id in pairs(NAMES) do if id ~= 693 and id ~= 20752 and id ~= 20757 then known[id] = nil end end
mock.fire("SPELLS_CHANGED")
assert(not health.shown and healthOption.hidden() and soul.shown and not soulOption.hidden())

-- Not a warlock: no icons and no settings.
ScarletUI.warlockStoneFrames = nil
class = "MAGE"
ScarletUI:SetupWarlockStones()
assert(ScarletUI.warlockStoneFrames == nil)
for key in pairs(ScarletUI:GetRemindersSettingsPage(ScarletUI.db.global, 1).args) do
    assert(not key:find("^warlockStone"), key)
end

-- TBC has them too.
class = "WARLOCK"
for _, id in ipairs({ "TBC", "VANILLA" }) do
    interface = mock.PROFILES[id].interface
    dofile("Modules/Helpers.lua") -- forgets the client it saw
    ScarletUI.warlockStoneFrames = nil
    ScarletUI:SetupWarlockStones()
    assert(ScarletUI.warlockStoneFrames, id)
end
-- Mists and Retail, where shards are a power: none, though they know the spells.
for _, id in ipairs({ "MOP", "RETAIL" }) do
    interface = mock.PROFILES[id].interface
    dofile("Modules/Helpers.lua")
    ScarletUI.warlockStoneFrames = nil
    ScarletUI:SetupWarlockStones()
    assert(ScarletUI.warlockStoneFrames == nil, id)
end

print("PASS: warlock stone reminders cast the highest known rank, hide while any stone of their kind is in the bags or no Soul Shard is, turn off with their switches, wait for combat to end, and stay away from other classes and clients")

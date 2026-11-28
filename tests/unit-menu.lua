-- Run from the addon root: lua tests/unit-menu.lua
local function noop() end
local notified = 0
LibStub = function() return { NotifyChange = function() notified = notified + 1 end } end
CreateFrame = function() return { SetScript = noop } end
local client = "VANILLA"
ScarletUI = {
    defaults = { global = {}, char = {} },
    originalUIDefaults = { global = {}, char = {} },
    RegisterEventHandler = noop,
    GetWoWVersion = function() return client end,
}
dofile("Modules/Nameplates.lua")
ScarletUI.db = { global = { nameplatesModule = ScarletUI.defaults.global.nameplatesModule }, char = { priorityDebuffs = "" } }
local module = ScarletUI.db.global.nameplatesModule
module.tankNames = " Bob , Tank2"

-- Without the Menu API nothing registers, and the setting stays hidden.
ScarletUI:SetupNameplates()
assert(not ScarletUI.unitMenuRegistered, "registered without Menu.ModifyMenu")
local page = ScarletUI:GetNameplatesModuleSettingsPage(ScarletUI.db.global, ScarletUI.defaults.global.nameplatesModule, 7)
local toggle = page.args.threatColors.args.dropdownMenuButton
assert(toggle and toggle.hidden(), "menu toggle missing, or shown without the Menu API")

local callbacks = {}
Menu = { ModifyMenu = function(tag, fn) callbacks[tag] = fn end }
assert(not toggle.hidden(), "menu toggle hidden with the Menu API")
ScarletUI:SetupNameplates()
ScarletUI:SetupNameplates()
for _, which in ipairs({ "PLAYER", "PARTY", "RAID_PLAYER", "RAID", "FOCUS", "FRIEND" }) do
    assert(callbacks["MENU_UNIT_" .. which], "MENU_UNIT_" .. which .. " not modified")
end

-- UnitName drops the realm, as Tank Names matching does.
local units = {
    player = { name = "Me", player = true, friend = true },
    party1 = { name = "Bob", player = true, friend = true },
    party2 = { name = "Alice", player = true, friend = true },
    target = { name = "Orc", player = true, friend = false },
    focus = { name = "Wolf", player = false, friend = true },
}
UnitName = function(unit) return units[unit].name, "OtherRealm" end
UnitIsPlayer = function(unit) return units[unit].player end
UnitCanCooperate = function(_, unit) return units[unit].friend end
UnitIsUnit = function(a, b) return units[a] == units[b] end

local function Open(which, contextData)
    local entries = {}
    local root = {
        CreateDivider = function() entries[#entries + 1] = "divider" end,
        CreateTitle = function(_, text) entries[#entries + 1] = "title:" .. text end,
        CreateButton = function(_, text, fn) entries[#entries + 1] = text; entries.click = fn end,
    }
    callbacks["MENU_UNIT_" .. which](nil, root, contextData)
    return entries
end

local entries = Open("PARTY", { unit = "party1" })
assert(entries[1] == "divider" and entries[2] == "title:Scarlet UI" and entries[3] == "Remove Tank", "listed tank has no Remove Tank")
entries.click()
assert(module.tankNames == "Tank2" and not ScarletUI.tanks.Bob and ScarletUI.tanks.Tank2, "Remove Tank didn't edit Tank Names")
assert(notified == 1, "Remove Tank didn't refresh the options")

entries = Open("RAID_PLAYER", { unit = "party2" })
assert(entries[3] == "Add Tank", "unlisted player has no Add Tank")
entries.click()
assert(module.tankNames == "Tank2,Alice" and ScarletUI.tanks.Alice, "Add Tank didn't edit Tank Names")

-- Chat menus have only a name, maybe with a realm; the realm is dropped.
entries = Open("FRIEND", { name = "Carol-OtherRealm" })
assert(entries[3] == "Add Tank")
entries.click()
assert(module.tankNames == "Tank2,Alice,Carol" and ScarletUI.tanks.Carol, "cross-realm name kept its realm")
assert(Open("FRIEND", { name = "Carol" })[3] == "Remove Tank")

-- No entry for yourself, enemies, NPCs, or with the setting off.
assert(#Open("PLAYER", { unit = "player" }) == 0, "entry on your own menu")
assert(#Open("FRIEND", { name = "Me" }) == 0, "entry on your own chat menu")
assert(#Open("PLAYER", { unit = "target" }) == 0, "entry on an enemy player")
assert(#Open("FOCUS", { unit = "focus" }) == 0, "entry on an NPC")
module.dropdownMenuButton = false
assert(#Open("PARTY", { unit = "party1" }) == 0, "entry with the setting off")
toggle.set(nil, true)
assert(module.dropdownMenuButton and toggle.get(), "menu toggle didn't save")

-- Forever repaints Blizzard's plates when the menu changes Tank Names.
client = "FOREVER"
local repainted = 0
C_NamePlate = { GetNamePlates = function() repainted = repainted + 1 return {} end }
Open("PARTY", { unit = "party1" }).click()
assert(repainted == 1 and ScarletUI.tanks.Bob, "Forever didn't repaint after Add Tank")

Menu = nil
print("unit-menu: ok")

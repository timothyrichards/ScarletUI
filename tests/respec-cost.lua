-- Run from the addon root: lua tests/respec-cost.lua
-- The respec cost label (Modules/RespecCost.lua): the trainer's reset dialog
-- (CONFIRM_TALENT_WIPE) is recorded per character with its time, glyph and
-- pet resets aren't, paying is noticed from gold falling by exactly the cost,
-- and the label beside the Secondary tab reads "Respec: ?", the price, or
-- ">" the price once paid. No writes on Blizzard's frames; Forever only.
local mock = dofile("tests/mock.lua")
local function noop() end

local version, now, money = "VANILLA", 1000000, 500000
time = function() return now end
date = os.date
GetMoney = function() return money end
GetMoneyString = function(c) return ("%dg %ds"):format(math.floor(c / 10000), math.floor(c / 100) % 100) end
GameTooltip = { SetOwner = noop, SetText = noop, AddLine = noop, Show = noop, Hide = noop }
EventUtil = { ContinueOnAddOnLoaded = function(_, fn) fn() end }
ScarletUI = {
    GetWoWVersion = function() return version end,
    db = { global = { respecCost = true }, char = {} },
}
dofile("Modules/RespecCost.lua")
local Text, Tooltip = ScarletUI.RespecCostText, ScarletUI.RespecCostTooltip

-- 1. The label text and tooltip, by themselves.
assert(Text(nil) == "Respec: ?")
assert(Text({ cost = 150000, seen = 1 }) == "Respec: 15g 0s")
assert(Text({ cost = 150000, seen = 1, paid = 2 }) == "Respec: >15g 0s")
assert(Text({ cost = 0, seen = 1 }) == "Respec: free")
assert(Tooltip(nil)[2]:find("open the reset dialog at a class trainer"))
assert(Tooltip({ cost = 1, seen = 1 })[2]:find("^Last seen"))
assert(Tooltip({ cost = 1, seen = 1, paid = 2 })[2]:find("^You paid"))
for _, r in ipairs({ false, { cost = 1, seen = 1 }, { cost = 1, seen = 1, paid = 2 } }) do
    assert(#Tooltip(r or nil) == 2, "no line about free spec switching")
end

-- 2. Not Forever: nothing.
ScarletUI:SetupRespecCost()
assert(not ScarletUI.respecCostSupported)

-- 3. Forever: the label sits right of the Secondary tab, on our own frame.
version = "FOREVER"
PlayerSpellsFrame = CreateFrame("Frame", "PlayerSpellsFrame", UIParent)
local talents = CreateFrame("Frame", nil, PlayerSpellsFrame)
talents.TabSystem = CreateFrame("Frame", nil, talents)
local secondary = CreateFrame("Button", nil, talents.TabSystem)
local inspecting = false
function talents.TabSystem:GetTabButton(id) return id == 2 and secondary or nil end
function talents:IsInspecting() return inspecting end
talents.secondarySpecTabID = 2
PlayerSpellsFrame.TalentsFrame = talents
for _, f in ipairs({ talents, talents.TabSystem, secondary, PlayerSpellsFrame }) do
    setmetatable(f, { __index = getmetatable(f).__index,
        __newindex = function(_, k) error("wrote a Blizzard frame field " .. tostring(k), 2) end })
end
ScarletUI:SetupRespecCost()
local label = assert(ScarletUI.respecCostLabel)
assert(label.parent == talents and label.points[1][2] == secondary and label.points[1][3] == "RIGHT")
assert(label.text.text == "Respec: ?" and label.text.shown and label.mouse)

-- 4. The reset dialog is recorded with its time; glyph and pet resets aren't.
mock.fire("CONFIRM_TALENT_WIPE", 50000, 1)
mock.fire("CONFIRM_TALENT_WIPE", 50000, 3)
assert(ScarletUI.db.char.respecCost == nil and label.text.text == "Respec: ?")
mock.fire("CONFIRM_TALENT_WIPE", 150000, 0)
local record = ScarletUI.db.char.respecCost
assert(record.cost == 150000 and record.seen == now and not record.paid)
assert(label.text.text == "Respec: 15g 0s")

-- 5. Gold falling by another amount isn't paying; by the cost it is.
money = money - 3000
mock.fire("PLAYER_MONEY")
assert(not record.paid)
now, money = now + 5, money - 150000
mock.fire("PLAYER_MONEY")
assert(record.paid == now and label.text.text == "Respec: >15g 0s")

-- 6. A drop long after the dialog isn't paying; the next dialog replaces the record.
mock.fire("CONFIRM_TALENT_WIPE", 200000, 0)
now, money = now + 300, money - 200000
mock.fire("PLAYER_MONEY")
assert(not ScarletUI.db.char.respecCost.paid and label.text.text == "Respec: 20g 0s")

-- 7. Off, or inspecting: text hidden and no mouse, the frame itself still
-- shown so its OnShow and OnUpdate keep running.
ScarletUI.db.global.respecCost = false
ScarletUI:UpdateRespecCost()
assert(not label.text.shown and not label.mouse and label.shown)
ScarletUI.db.global.respecCost, inspecting = true, true
ScarletUI:UpdateRespecCost()
assert(not label.text.shown and label.shown)
-- Closing the window ends inspect mode; reopening shows the label again.
talents:Hide()
inspecting = false
talents:Show()
label.scripts.OnShow(label) -- the client fires it on a shown child when the parent shows
assert(label.text.shown and label.mouse)
-- Inspect mode entered while open is caught by the OnUpdate check.
inspecting = true
label.scripts.OnUpdate(label, 0.6)
assert(not label.text.shown)
print("respec-cost ok")

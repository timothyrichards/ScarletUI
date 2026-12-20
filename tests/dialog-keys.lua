-- Run from the addon root: python tools/run-tests.py
-- Dialog keys (Modules/DialogKeys.lua): with the option on, Y and N are bound
-- to the topmost popup's first and second buttons and labelled under them;
-- nothing is bound or labelled while typing, while the dialog has its own edit
-- box, in combat, with no popup, or with the option off (off by default, in
-- the settings with a description). Nothing of Blizzard's is hooked or written.
local mock = dofile("tests/mock.lua")

ScarletUI = { defaults = { global = {} }, originalUIDefaults = { global = {} } }
local bindings, cleared = {}, 0 -- key -> clicked button name
SetOverrideBindingClick = function(owner, priority, key, name)
    assert(not InCombatLockdown(), "binding in combat")
    assert(owner == ScarletUI.dialogKeysFrame and priority)
    bindings[key] = name
end
ClearOverrideBindings = function(owner)
    assert(not InCombatLockdown(), "clearing bindings in combat")
    assert(owner == ScarletUI.dialogKeysFrame)
    bindings, cleared = {}, cleared + 1
end
local focus
GetCurrentKeyBoardFocus = function() return focus end

-- Blizzard's four popups, each with two buttons and an edit box.
for i = 1, 4 do
    local dialog = CreateFrame("Frame", "StaticPopup" .. i, UIParent)
    dialog:Hide()
    for b = 1, 2 do CreateFrame("Button", "StaticPopup" .. i .. "Button" .. b, dialog) end
    CreateFrame("EditBox", "StaticPopup" .. i .. "EditBox", dialog):Hide()
    CreateFrame("Frame", "StaticPopup" .. i .. "MoneyInputFrame", dialog):Hide()
end
local before = {}
for _, frame in ipairs(mock.frames) do before[frame] = {} for k, v in pairs(frame) do before[frame][k] = v end end

LibStub = function() return { NotifyChange = function() end } end
dofile("Modules/Database.lua")
assert(ScarletUI.defaults.global.dialogKeys == false, "off by default")
ScarletUI.db = { global = { dialogKeys = false } }
dofile("Modules/DialogKeys.lua")
ScarletUI:SetupDialogKeys()
local watcher, owner, labels = ScarletUI.dialogKeysWatcher, ScarletUI.dialogKeysFrame, ScarletUI.dialogKeyLabels
local function Tick() watcher.scripts.OnUpdate(watcher, 1) end
local function Bound() return bindings.Y, bindings.N end

-- Off: nothing watches, so a popup binds nothing.
assert(not watcher:IsShown())
StaticPopup1:Show()
assert(not next(bindings) and not owner:IsShown())

-- On: Y and N press the popup's buttons, each labelled under its button.
ScarletUI.db.global.dialogKeys = true
ScarletUI:ApplyDialogKeys()
assert(watcher:IsShown())
Tick()
local y, n = Bound()
assert(y == "StaticPopup1Button1" and n == "StaticPopup1Button2", "Y first button, N second")
assert(owner:IsShown() and labels[1]:IsShown() and labels[2]:IsShown())
assert(labels[1].text == "Y" and labels[2].text == "N")
assert(labels[1].points[1][2] == StaticPopup1Button1 and labels[1].points[1][1] == "TOP"
    and labels[1].points[1][3] == "BOTTOM", "Y under the first button")
assert(labels[2].points[1][2] == StaticPopup1Button2, "N under the second button")
local clears = cleared
Tick()
assert(cleared == clears, "an unchanged popup isn't rebound")

-- Several popups: the topmost (lowest number) one only.
StaticPopup2:Show()
Tick()
assert(Bound() == "StaticPopup1Button1")
StaticPopup1:Hide()
Tick()
y, n = Bound()
assert(y == "StaticPopup2Button1" and n == "StaticPopup2Button2")
assert(labels[1].points[1][2] == StaticPopup2Button1)

-- A one-button popup: Y only; N keeps its usual binding.
StaticPopup2Button2:Hide()
Tick()
y, n = Bound()
assert(y == "StaticPopup2Button1" and n == nil and not labels[2]:IsShown() and labels[1]:IsShown())
StaticPopup2Button2:Show()

-- Typing anywhere: keys free, labels gone, and back after.
focus = CreateFrame("EditBox", "ChatFrame1EditBox")
Tick()
assert(not next(bindings) and not owner:IsShown(), "typing frees the keys")
focus = nil
Tick()
assert(Bound() == "StaticPopup2Button1")

-- A popup with its own edit box (type DELETE): nothing, focused or not.
StaticPopup2EditBox:Show()
Tick()
assert(not next(bindings) and not owner:IsShown(), "a dialog's edit box frees the keys")
StaticPopup2EditBox:Hide()
Tick()
assert(Bound() == "StaticPopup2Button1")
-- A gold entry (guild bank deposit), focused or not: nothing either.
StaticPopup2MoneyInputFrame:Show()
Tick()
assert(not next(bindings) and not owner:IsShown(), "a dialog's gold entry frees the keys")
StaticPopup2MoneyInputFrame:Hide()
Tick()
assert(Bound() == "StaticPopup2Button1")

-- Combat: let go before the lockdown, nothing during it, back after.
mock.fire("PLAYER_REGEN_DISABLED")
mock.combat(true)
assert(not next(bindings) and not owner:IsShown())
Tick() Tick()
assert(not next(bindings))
StaticPopup3:Show()
Tick()
ScarletUI.db.global.dialogKeys = false
ScarletUI:ApplyDialogKeys() -- switched off in combat: no protected call
ScarletUI.db.global.dialogKeys = true
ScarletUI:ApplyDialogKeys()
mock.combat(false)
mock.fire("PLAYER_REGEN_ENABLED")
Tick()
assert(Bound() == "StaticPopup2Button1", "back after combat")
StaticPopup3:Hide()

-- No popup: the keys are free.
StaticPopup2:Hide()
Tick()
assert(not next(bindings) and not owner:IsShown(), "no popup, keys free")
clears = cleared
Tick() Tick()
assert(cleared == clears, "idle polls make no calls")

-- Switching off frees the keys at once.
StaticPopup1:Show()
Tick()
assert(Bound())
ScarletUI.db.global.dialogKeys = false
ScarletUI:ApplyDialogKeys()
assert(not next(bindings) and not owner:IsShown() and not watcher:IsShown())
Tick() -- a stray tick after switching off
ScarletUI.db.global.dialogKeys = true
ScarletUI:ApplyDialogKeys()
Tick()
assert(Bound() == "StaticPopup1Button1", "on again, bound again")

-- Blizzard's popups got no scripts or fields of ours.
for frame, fields in pairs(before) do
    for k, v in pairs(frame) do
        if k ~= "shown" and k ~= "points" then
            assert(fields[k] == v or type(v) == "function", "wrote " .. tostring(k) .. " on " .. tostring(frame.name))
        end
    end
    for name in pairs(frame.scripts or {}) do error("set " .. name .. " on " .. tostring(frame.name)) end
end

-- The setting: on the General group's Shortcuts card (the Scarlet UI page),
-- with a one-line description, saving the value and applying it.
dofile("Modules/Options.lua")
ScarletUI.db.global = ScarletUI.defaults.global -- every table the page reads
local option = ScarletUI:GetGeneralSettingsPage(ScarletUI.db.global, 1).args.shortcuts.args.dialogKeys
assert(option and option.type == "toggle" and not option.hidden())
assert(option.name == "Y/N for Yes/No Dialogs" and option.desc:find("Y") and not option.desc:find("\n", 1, true))
option.set(nil, false)
assert(ScarletUI.db.global.dialogKeys == false and not watcher:IsShown() and not next(bindings))
option.set(nil, true)
assert(option.get() == true and watcher:IsShown())

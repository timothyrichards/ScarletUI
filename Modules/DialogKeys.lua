-- Dialog keys (db.global.dialogKeys, off by default): Y presses the first
-- button of the game's topmost yes/no popup (StaticPopup1-4), N its second,
-- with a small "Y" / "N" label of our own under each of those buttons.
--
-- The keys are override bindings, owned by our own frame, that click
-- Blizzard's named buttons (StaticPopupNButton1/2 on every client's UI source,
-- Blizzard_StaticPopup_Game/GameDialog.xml). A binding click runs as the
-- player's own click, so Blizzard's OnAccept runs untainted; nothing of
-- Blizzard's is hooked, written or called. Only Y and N are bound, and only
-- while a dialog is up, so every other key, and Y and N otherwise, keep their
-- usual bindings. No event tells when a popup opens and hooks are off the
-- table, so a watcher frame polls the four dialogs while the option is on.
--
-- Nothing is bound (and no label shows) while an edit box has the keyboard
-- (chat, or any other), or while the dialog has its own edit box (typing
-- DELETE) or gold entry (a guild bank deposit). Bindings change only out of combat: PLAYER_REGEN_DISABLED fires
-- before the lockdown and lets the keys go; they return after combat.
local DIALOGS = 4 -- StaticPopup1..4; lower numbers sit higher on screen
local KEYS = { "Y", "N" } -- Button1 (yes/accept/okay), Button2 (no/cancel/decline)
local POLL = 0.1 -- seconds between checks

function ScarletUI:SetupDialogKeys()
    if self.dialogKeysFrame or not SetOverrideBindingClick then return end
    local owner = CreateFrame("Frame", nil, UIParent) -- binding owner and label holder
    owner:SetFrameStrata("FULLSCREEN_DIALOG") -- above the dialogs (DIALOG strata)
    owner:Hide()
    local labels = {}
    for index, key in ipairs(KEYS) do
        local label = owner:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        label:SetText(key)
        labels[index] = label
    end
    local watcher = CreateFrame("Frame")
    watcher:Hide()
    self.dialogKeysFrame, self.dialogKeyLabels, self.dialogKeysWatcher = owner, labels, watcher

    local combat, state, wait = false, "", 0 -- state: what is bound, "" for nothing

    local function Release()
        if not InCombatLockdown() then ClearOverrideBindings(owner) end
        owner:Hide()
        state = ""
    end
    self.ReleaseDialogKeys = Release

    -- The topmost shown dialog's number, or nil when the keys must stay free.
    local function Target()
        if combat or InCombatLockdown() or GetCurrentKeyBoardFocus() then return end
        for index = 1, DIALOGS do
            local dialog = _G["StaticPopup" .. index]
            if dialog and dialog:IsShown() then
                -- Its own text or gold entry (MoneyInputFrame), focused or not.
                for _, part in ipairs({ "EditBox", "MoneyInputFrame" }) do
                    local box = _G["StaticPopup" .. index .. part]
                    if box and box:IsShown() then return end
                end
                return index
            end
        end
    end

    local function Update()
        local index = Target()
        local buttons, key = {}, index and tostring(index) or ""
        if index then
            for slot = 1, #KEYS do
                local name = "StaticPopup" .. index .. "Button" .. slot
                local button = _G[name]
                if button and button:IsShown() then buttons[slot] = name end
                key = key .. (buttons[slot] and "1" or "0")
            end
        end
        if key == state then return end
        Release()
        state = key
        if not next(buttons) then return end
        for slot, label in ipairs(labels) do
            local name = buttons[slot]
            label:ClearAllPoints()
            label:SetShown(name ~= nil)
            if name then
                SetOverrideBindingClick(owner, true, KEYS[slot], name)
                label:SetPoint("TOP", _G[name], "BOTTOM", 0, -1)
            end
        end
        owner:Show()
    end
    self.UpdateDialogKeys = Update

    watcher:SetScript("OnUpdate", function(_, elapsed)
        wait = wait - elapsed
        if wait > 0 then return end
        wait = POLL
        Update()
    end)
    watcher:SetScript("OnEvent", function(_, event)
        combat = event == "PLAYER_REGEN_DISABLED"
        if combat then Release() end
    end)
    watcher:RegisterEvent("PLAYER_REGEN_DISABLED")
    watcher:RegisterEvent("PLAYER_REGEN_ENABLED")
    self:ApplyDialogKeys()
end

-- The option's switch: start or stop watching.
function ScarletUI:ApplyDialogKeys()
    local watcher = self.dialogKeysWatcher
    if not watcher then return end
    local on = self.db.global.dialogKeys
    watcher:SetShown(on)
    if not on then self.ReleaseDialogKeys() end -- in combat they are already free
end

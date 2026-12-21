-- Small visibility tweaks for Blizzard frames. Showing and hiding textures and
-- unprotected frames is stored by the client, so it does not taint.

function ScarletUI:SetupMicroMenuArt()
    local menu = MicroMenu
    if not (menu and menu.BackgroundArt and menu.BorderArt) then return end
    local shown = not self.db.global.hideMicroMenuArt
    menu.BackgroundArt:SetShown(shown)
    menu.BorderArt:SetShown(shown)
end

-- Temporary fix for Forever: GamepadBagBar only hides its bag buttons when
-- Gamepad UI is on, so they appear on the combined backpack when it is off.
-- Blizzard never shows or hides the bar itself, so it is safe to own. Remove
-- this once Blizzard fixes GamepadBagBarMixin:OnLoad.
local function UpdateGamepadBagBar()
    GamepadBagBar:SetShown(InputUtil.IsGamepadUIEnabled())
end

-- The Cooldown Manager hides an inactive tracked buff but keeps its slot, which
-- leaves gaps between the buff icons and bars. After each Blizzard layout this
-- records where every slot sits, then moves the shown items into the slots at
-- one end. Items are plain pooled frames, so moving them is allowed in combat.
-- State stays in these locals: fields written onto Blizzard's frames taint them.
local viewerSlots, hookedItems = {}, setmetatable({}, { __mode = "k" })

local function PackBuffs(viewer)
    local slots = viewerSlots[viewer]
    local first, last = slots[1], slots[#slots]
    if not first then return end
    local mode = ScarletUI.db.global.collapseInactiveBuffs
    local shown = {}
    for item in viewer.itemFramePool:EnumerateActive() do
        if item:IsShown() and slots[item.layoutIndex] then shown[#shown + 1] = item end
    end
    table.sort(shown, function(a, b) return a.layoutIndex < b.layoutIndex end)
    -- Slot 1 is leftmost or topmost unless Edit Mode reverses the icon direction.
    local firstIsStart = first[4] < last[4] or (first[4] == last[4] and first[5] >= last[5])
    local shift = (mode == "START") == firstIsStart and 0 or #slots - #shown
    for i, item in ipairs(shown) do
        local slot = slots[mode == "OFF" and item.layoutIndex or i + shift]
        if slot then
            item:ClearAllPoints()
            item:SetPoint(unpack(slot, 1, 5))
        end
    end
end

-- Blizzard has just anchored every item, hidden ones included, to its own slot.
local function OnBuffLayout(viewer)
    local slots = {}
    for item in viewer.itemFramePool:EnumerateActive() do
        if item.layoutIndex and item:GetPoint(1) then
            slots[item.layoutIndex] = { item:GetPoint(1) }
        end
        if not hookedItems[item] then
            hookedItems[item] = true
            -- Buffs starting and ending show and hide items without a new layout.
            item:HookScript("OnShow", function() PackBuffs(viewer) end)
            item:HookScript("OnHide", function() PackBuffs(viewer) end)
        end
    end
    viewerSlots[viewer] = slots
    PackBuffs(viewer)
end

function ScarletUI:IsBuffCollapseSupported()
    local viewer = BuffIconCooldownViewer
    return viewer and viewer.itemFramePool and viewer.Layout and true or false
end

function ScarletUI:SetupBuffCollapse()
    if not self:IsBuffCollapseSupported() then return end
    for _, name in ipairs({ "BuffIconCooldownViewer", "BuffBarCooldownViewer" }) do
        local viewer = _G[name]
        if viewer and viewerSlots[viewer] then
            PackBuffs(viewer)
        elseif viewer and viewer.itemFramePool and self.db.global.collapseInactiveBuffs ~= "OFF" then
            -- Hooked on first use, so the viewers stay untouched while this is off.
            hooksecurefunc(viewer, "Layout", OnBuffLayout)
            OnBuffLayout(viewer)
        end
    end
end

-- Right-click on a bag's portrait opens the cached bank. The portrait is a
-- DropdownButton, which registers only for left-button mouse events, so a hook
-- on it never sees a right-click. A child overlay takes the right-click and
-- passes left-clicks and mouse motion through, so Blizzard's bag menu and
-- tooltip still work and none of their code runs from ours.
local function AddPortraitOverlay(portrait)
    local overlay = CreateFrame("Button", nil, portrait)
    overlay:SetAllPoints(portrait)
    overlay:RegisterForClicks("RightButtonUp")
    overlay:SetPassThroughButtons("LeftButton")
    overlay:SetPropagateMouseMotion(true)
    overlay:SetScript("OnClick", function(_, mouse)
        if ScarletUI.debugContainer and ScarletUI.debugContainer:IsShown() then
            ScarletUI:Print("Bag portrait click: " .. tostring(mouse))
        end
        if mouse == "RightButton" then ScarletUI:ToggleBankFromUI() end
    end)
    portrait:HookScript("OnEnter", function()
        GameTooltip:AddLine("Right-click: open bank")
        GameTooltip:Show()
    end)
end

function ScarletUI:SetupBagPortraitHooks()
    if self.bagPortraitsHooked then return end
    -- The pass-through setters are protected; wait for combat to end.
    if InCombatLockdown() then
        if not self.bagPortraitsWaiting then
            self.bagPortraitsWaiting = true
            self:RegisterEventHandler("PLAYER_REGEN_ENABLED", function() self:SetupBagPortraitHooks() end)
        end
        return
    end
    self.bagPortraitsHooked = true
    local frames = { ContainerFrameCombinedBags }
    for i = 1, 13 do frames[#frames + 1] = _G["ContainerFrame" .. i] end
    for _, frame in pairs(frames) do
        local portrait = frame.PortraitButton
        if portrait and portrait.SetPassThroughButtons then AddPortraitOverlay(portrait) end
    end
end

-- Auto Shot clipping window (Forever): the last 0.5s of each ranged swing is a
-- cast before the shot, and moving then cancels it. Forever's Auto Shot (spell 75)
-- data matches Classic Era's, where that windup is server-side; Blizzard confirmed
-- the same 0.5s cast before each wand shot (Shoot, 5019, also an auto-repeat).
-- Warriors' and rogues' Throw and Shoot are single casts on the cast bar with no
-- windup after the swing, so the band is for wands and a hunter's bow, gun or crossbow.
-- A band over the end of Blizzard's ranged swing timer (our own texture on its
-- StatusBar, which dims with it out of range) marks that window.
local AUTO_SHOT_WINDUP = 0.5
local IsSecret = issecretvalue or function() return false end

-- The share of a ranged swing of `swing` seconds that the windup takes, with
-- `haste` percent ranged haste shortening the windup.
-- ponytail: haste scaling of the windup is assumed from Classic, unchecked in game.
function ScarletUI.AutoShotClip(swing, haste)
    if not swing or swing <= 0 then return 0 end
    return math.min(1, AUTO_SHOT_WINDUP / (1 + (haste or 0) / 100) / swing)
end

local WEAPON, BOW, GUN, CROSSBOW, WAND = 2, 2, 3, 18, 19 -- Enum.ItemClass, Enum.ItemWeaponSubclass
local RANGED_SLOT = INVSLOT_RANGED or 18

-- Whether the equipped ranged weapon's shots have the windup.
function ScarletUI.RangedHasWindup()
    local id = GetInventoryItemID("player", RANGED_SLOT)
    if not id or IsSecret(id) then return false end
    local info = C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant
    local classID, subclassID = select(6, info(id))
    if classID ~= WEAPON then return false end
    if subclassID == WAND then return true end
    return (subclassID == BOW or subclassID == GUN or subclassID == CROSSBOW)
        and select(2, UnitClass("player")) == "HUNTER"
end

-- The classes that can ever get it: hunters, and those who can equip a wand.
local WINDUP_CLASSES = { HUNTER = true, MAGE = true, PRIEST = true, WARLOCK = true }

function ScarletUI:SetupAutoShotClip()
    local bar = SwingTimerRangedFrame and SwingTimerRangedFrame.StatusBar
    if self.autoShotClipBand or not bar or not WINDUP_CLASSES[select(2, UnitClass("player"))] then return end
    local band = bar:CreateTexture(nil, "OVERLAY", nil, -1) -- under the pip and labels
    self.autoShotClipBand = band
    band:SetColorTexture(1, 0.1, 0.1, 0.35)
    band:SetPoint("TOPRIGHT")
    band:SetPoint("BOTTOMRIGHT")
    local swing -- the ranged swing the bar is timing, or the next one
    local function Update()
        local haste, quiver = GetRangedHaste()
        if IsSecret(swing) or IsSecret(haste) or IsSecret(quiver) then return end
        local share = ScarletUI.AutoShotClip(swing, (haste or 0) + (quiver or 0))
        band:SetWidth(math.max(1, bar:GetWidth() * share))
        band:SetShown(ScarletUI.db.global.autoShotClip and share > 0 and ScarletUI.RangedHasWindup())
    end
    self.UpdateAutoShotClip = Update
    local frame = CreateFrame("Frame")
    frame:RegisterEvent("PLAYER_ENTERING_WORLD")
    frame:RegisterEvent("PLAYER_SWING")
    frame:RegisterUnitEvent("UNIT_ATTACK_SPEED", "player")
    frame:RegisterUnitEvent("UNIT_RANGEDDAMAGE", "player")
    frame:RegisterUnitEvent("UNIT_INVENTORY_CHANGED", "player")
    frame:SetScript("OnEvent", function(_, event, duration, swingType)
        if event == "PLAYER_SWING" then
            if IsSecret(swingType) or swingType ~= 2 then return end -- ranged
            swing = duration
        else
            swing = select(3, UnitAttackSpeed("player"))
        end
        Update()
    end)
    bar:HookScript("OnSizeChanged", Update)
    swing = select(3, UnitAttackSpeed("player"))
    Update()
end

-- Hunter range zones (Forever): the ranged swing timer shows where the hostile
-- target stands. Melee range is the main-hand swing check, or Raptor Strike's range
-- without a melee weapon. Ranged range is Auto Shot's (spell 75, 8-35 yd, the same
-- check Blizzard's gamepad hostile bar uses). The dead zone is neither, yet close:
-- Auto Shot reads out of range there and past 35 yd alike, so the follow interact
-- distance (index 4, 28 yd on every client) tells the two apart. Index 2 (trade),
-- used before, is Classic's 11 yd but only 8 yd on Retail's table, which Forever
-- uses (it loads Blizzard_UnitPopup/Mainline); 8 yd from the target's centre
-- leaves little or none of the dead zone, which ends 8 yd past the target's edge.
-- Inside 28 yd, Auto Shot and melee both out of range can only be the dead zone. A tint and label go on our own frame so the
-- bar's out-of-range dimming (on its StatusBar) doesn't fade them. Polled only
-- while the target is hostile.
local DEAD_ZONE_POLL = 0.1
local AUTO_SHOT, RAPTOR_STRIKE, NEAR_DISTANCE = 75, 2973, 4
local ZONES = {
    MELEE = { "Melee", 0.2, 0.4, 1 },
    DEAD = { "Dead zone", 1, 0.1, 0.1 },
    RANGED = { "Ranged", 0.1, 0.9, 0.1 },
}
-- Retail blocked CheckInteractDistance in combat (10.2.0), then allowed enemy
-- units again (2023-12-11 hotfix). Should Forever still block it, the first
-- ADDON_ACTION_BLOCKED for it stops in-combat calls, so polling can't spam them.
local distanceBlocked = false

local function Known(value)
    if IsSecret(value) then return nil end
    return value
end

local function HostileTarget()
    return Known(UnitCanAttack("player", "target")) and not Known(UnitIsDeadOrGhost("target"))
end

-- "MELEE", "DEAD" or "RANGED" for a living hostile target; nil otherwise or past 35 yd.
-- Unknown readings (nil, secret) never count as in or out of range.
function ScarletUI.TargetRangeZone()
    if not HostileTarget() then return nil end
    local melee = C_SwingTimer and C_SwingTimer.IsTargetWithinSwingRange
        and Known(C_SwingTimer.IsTargetWithinSwingRange(0)) -- main hand
    if melee == nil then
        local name = C_Spell.GetSpellName(RAPTOR_STRIKE) -- the rank the player knows
        melee = name and Known(C_Spell.IsSpellInRange(name, "target"))
    end
    if melee == true then return "MELEE" end
    local shot = Known(C_Spell.IsSpellInRange(AUTO_SHOT, "target"))
    if shot == true then return "RANGED" end
    if melee ~= false or shot ~= false then return nil end
    if distanceBlocked and InCombatLockdown() then return nil end
    if Known(CheckInteractDistance("target", NEAR_DISTANCE)) == true then return "DEAD" end
end

function ScarletUI:SetupHunterDeadZone()
    local timer = SwingTimerRangedFrame
    local bar = timer and timer.StatusBar
    if self.hunterDeadZoneOverlay or not bar or select(2, UnitClass("player")) ~= "HUNTER" then return end
    local overlay = CreateFrame("Frame", nil, timer)
    self.hunterDeadZoneOverlay = overlay
    overlay:SetAllPoints(bar)
    overlay:SetFrameLevel(bar:GetFrameLevel() + 5)
    overlay:Hide()
    local tint = overlay:CreateTexture(nil, "ARTWORK")
    tint:SetAllPoints()
    local label = overlay:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    label:SetPoint("CENTER")

    local poll, waited = CreateFrame("Frame"), 0
    local function Check()
        local zone = ZONES[ScarletUI.TargetRangeZone()]
        if zone then
            label:SetText(zone[1])
            tint:SetColorTexture(zone[2], zone[3], zone[4], 0.55)
        end
        overlay:SetShown(zone ~= nil)
    end
    local function OnUpdate(_, elapsed)
        waited = waited + elapsed
        if waited < DEAD_ZONE_POLL then return end
        waited = 0
        Check()
    end
    local function Update()
        local on = ScarletUI.db.global.hunterDeadZone and HostileTarget()
        poll:SetScript("OnUpdate", on and OnUpdate or nil)
        if on then Check() else overlay:Hide() end
    end
    self.UpdateHunterDeadZone = Update
    poll:RegisterEvent("PLAYER_TARGET_CHANGED")
    poll:RegisterEvent("PLAYER_ENTERING_WORLD") -- a target kept through a /reload or login
    poll:RegisterUnitEvent("UNIT_FACTION", "target")
    poll:RegisterEvent("ADDON_ACTION_BLOCKED")
    poll:SetScript("OnEvent", function(_, event, addon, func)
        if event ~= "ADDON_ACTION_BLOCKED" then return Update() end
        if addon == "ScarletUI" and type(func) == "string" and func:find("CheckInteractDistance", 1, true) then
            distanceBlocked = true
        end
    end)
    Update()
end

-- Main-hand, off-hand and ranged swing timers only while a swing runs (Forever).
-- Between swings Blizzard keeps a bar shown, empty. Hiding the frame would let the
-- bottom-managed layout move the bars around it, and its OnHide clears the swing,
-- so its own regions go transparent instead. Blizzard sets their alpha only in
-- ApplyRangePresentation, which runs when a swing starts or ends, on range
-- changes, and entering or leaving Edit Mode, so a post-hook has the last word.
-- The frame's own alpha stays Edit Mode's Opacity. In Edit Mode the bars show.
local SWING_ONLY_BARS = {
    SwingTimerMainHandFrame = "swingMainHandOnlyWhileSwinging",
    SwingTimerOffHandFrame = "swingOffHandOnlyWhileSwinging",
    SwingTimerRangedFrame = "swingRangedOnlyWhileSwinging",
}

-- Whether the bar is to be hidden: the option is on, and no swing or Edit Mode.
function ScarletUI.SwingBarIdle(timer, key)
    if not ScarletUI.db.global[key] or timer.isInEditMode then return false end
    local swing = timer.swingDuration
    return not IsSecret(swing) and swing == nil
end

local function FadeSwingBar(timer, key)
    if not ScarletUI.SwingBarIdle(timer, key) then return end
    timer.Background:SetAlpha(0)
    timer.Border:SetAlpha(0)
    timer.StatusBar:SetAlpha(0) -- the pip, labels and any band of ours with it
end

function ScarletUI:SetupSwingOnlyBars()
    if self.UpdateSwingOnlyBars then return end
    local timers = {}
    for name, key in pairs(SWING_ONLY_BARS) do
        local timer = _G[name]
        if timer and timer.ApplyRangePresentation and timer.StatusBar then
            timers[timer] = key
            hooksecurefunc(timer, "ApplyRangePresentation", function() FadeSwingBar(timer, key) end)
        end
    end
    if not next(timers) then return end
    -- Blizzard's own pass restores the alphas, then the hook fades what is idle.
    self.UpdateSwingOnlyBars = function()
        for timer in pairs(timers) do timer:ApplyRangePresentation() end
    end
    self.UpdateSwingOnlyBars()
end

-- Loot roll frames. Every client's GroupLootContainer_Update stacks the rolls
-- (GroupLootFrame1-4, bonus roll frames) upward from GroupLootContainer's bottom, one
-- reservedSize per slot. A closed roll empties its slot (rollFrames[i] = nil) and the
-- next roll refills the lowest empty one, so Blizzard leaves a gap where a roll closed.
-- A post-hook (RemoveFrame runs Update too) re-anchors them to our frame, in the
-- order they appeared, so the stack has no holes and a new roll
-- always goes on top. Nothing is written to Blizzard's frames and none of them is
-- protected, so this runs in combat too; the container keeps its managed spot.
local lootMover, lootUnlocked, settingsWasOpen = nil, false, false
local LOOT_DIALOG = "ScarletUI_LootRollMover"
local LOOT_DEFAULT = { "BOTTOM", "BOTTOM", 0, 825 } -- nothing saved: fresh installs and Reset
local lootSeq, lootRollID, lootSlots, lootCount = {}, {}, {}, 0

local function AnchorLootRolls(anchor)
    local container = GroupLootContainer
    if InputUtil and InputUtil.IsGamepadUIEnabled and InputUtil.IsGamepadUIEnabled() then return end
    local frames, slots, seq = {}, {}, {}
    for i = 1, container.maxIndex or 0 do
        local frame = container.rollFrames[i]
        if frame then
            local n = lootSeq[frame]
            if not n or lootRollID[frame] ~= frame.rollID then -- new, or a pooled frame on a new roll
                local prev = lootSlots[i]
                if prev and prev ~= frame and not frame.rollID and lootSeq[prev] then
                    n = lootSeq[prev] -- ReplaceFrame: a bonus roll's won frame keeps its spot
                else
                    lootCount = lootCount + 1
                    n = lootCount
                end
            end
            seq[frame], lootRollID[frame], slots[i] = n, frame.rollID, frame
            frames[#frames + 1] = frame
        end
    end
    lootSeq, lootSlots = seq, slots -- frames that left the stack start over when they return
    table.sort(frames, function(a, b) return seq[a] < seq[b] end)
    for n, frame in ipairs(frames) do
        frame:ClearAllPoints()
        frame:SetPoint("CENTER", anchor, "BOTTOM", 0, container.reservedSize * (n - 0.5))
    end
end

local ClampLootOffset

-- The saved spot goes on exactly as saved. Clamping it here froze whatever the screen
-- measured at that moment (a short UIParent at login, before a resize or UI scale
-- change) while the sliders went on reading the saved value; SetClampedToScreen keeps
-- it on a short screen and lets it go back once there's room.
local function PlaceLootMover()
    local pos = ScarletUI.db.global.lootRollPosition or LOOT_DEFAULT
    lootMover:ClearAllPoints()
    lootMover:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
    AnchorLootRolls(lootMover)
end

function ScarletUI:ToggleLootRollMover(on)
    if not lootMover then
        self:Print("This client has no group loot roll frames to move.")
        return
    end
    if on == nil then on = not lootUnlocked end
    if on == lootUnlocked then return end
    lootUnlocked = on
    lootMover.box:SetShown(on) -- the only part that takes the mouse
    -- The X/Y popup comes and goes with the placeholder; the placeholder's OnUpdate
    -- locks it when the popup is closed (its X button, Escape).
    -- The settings window steps aside while it's unlocked, and comes back after if it was open.
    local dialog = LibStub("AceConfigDialog-3.0")
    if on then
        settingsWasOpen = ScarletUISettings and ScarletUISettings:IsShown() or false
        if settingsWasOpen then self:ToggleSettingsFrame(false) end
        PlaceLootMover()
        dialog:Open(LOOT_DIALOG)
    else
        dialog:Close(LOOT_DIALOG)
        if settingsWasOpen and not InCombatLockdown() then self:ToggleSettingsFrame(true) end
        settingsWasOpen = false
    end
end

-- The popup sits above or below the placeholder, whichever side has more room, and
-- stays on screen. AceConfigDialog re-centers it on every refresh, so this runs each frame.
local function AnchorLootPopup(popup)
    local f = popup.frame
    local top, bottom = lootMover:GetTop(), lootMover:GetBottom()
    if not (f and top and bottom) then return end
    f:ClearAllPoints()
    if UIParent:GetHeight() - top > bottom then
        f:SetPoint("BOTTOM", lootMover, "TOP", 0, 4)
    else
        f:SetPoint("TOP", lootMover, "BOTTOM", 0, -4)
    end
    f:SetClampedToScreen(true)
end

function ScarletUI:ResetLootRollPosition()
    self.db.global.lootRollPosition = nil
    if lootMover then PlaceLootMover() end
    LibStub("AceConfigRegistry-3.0"):NotifyChange(LOOT_DIALOG)
end

-- Sliders, readout and nudges share one frame, also the saved one: the mover's
-- bottom center against the screen's, in whole UI pixels.
local function Round(v) return math.floor(v + 0.5) end

-- How far the mover's bottom center can go from the screen's and stay on screen.
function ScarletUI:GetLootRollRange()
    if not lootMover then return 0, 0 end
    local w, h = lootMover:GetSize()
    return math.floor((UIParent:GetWidth() - w) / 2), math.floor(UIParent:GetHeight() - h)
end

-- The saved offset, or where the mover sits on screen: mid-drag (fromScreen), before
-- anything is saved, or for a v1.8.0 spot saved with whatever anchor the drag picked.
-- Whole pixels, on screen. A v1.8.0 drag that happened to pick BOTTOM saved raw
-- client offsets (-332.46), so saved values go through this too.
function ClampLootOffset(x, y)
    local maxX, maxY = ScarletUI:GetLootRollRange()
    return math.max(-maxX, math.min(maxX, Round(x))), math.max(0, math.min(maxY, Round(y)))
end

function ScarletUI:GetLootRollOffset(fromScreen)
    local pos = self.db.global.lootRollPosition or LOOT_DEFAULT
    if not fromScreen and pos[1] == "BOTTOM" and pos[2] == "BOTTOM" then return ClampLootOffset(pos[3], pos[4]) end
    local x, bottom
    if lootMover then x, bottom = lootMover:GetCenter(), lootMover:GetBottom() end
    if not (x and bottom) then return ClampLootOffset(LOOT_DEFAULT[3], LOOT_DEFAULT[4]) end -- not laid out yet
    return Round(x - UIParent:GetCenter()), Round(bottom - UIParent:GetBottom())
end

-- fromDialog: the popup's own sliders, which redraw themselves on mouse-up; a refresh
-- mid-drag would rebuild the slider under the cursor.
function ScarletUI:SetLootRollOffset(x, y, fromDialog)
    x, y = ClampLootOffset(x, y)
    self.db.global.lootRollPosition = { "BOTTOM", "BOTTOM", x, y }
    if lootMover then PlaceLootMover() end
    if not fromDialog then LibStub("AceConfigRegistry-3.0"):NotifyChange(LOOT_DIALOG) end
end

-- The popup /sui loot opens, like the old movers' ScarletUI_Movers window.
function ScarletUI:GetLootRollOptions()
    local maxX, maxY = self:GetLootRollRange()
    return {
        name = "Loot Roll Frames",
        type = "group",
        args = {
            hint = {
                name = "Drag the placeholder or use arrow keys; right-click it to lock.",
                type = "description",
                order = 1,
            },
            x = {
                name = "Loot Roll X",
                desc = "From the middle of the screen.",
                type = "range",
                min = -maxX,
                max = maxX,
                step = 1,
                width = "full",
                order = 2,
                get = function() return (self:GetLootRollOffset()) end,
                set = function(_, val) self:SetLootRollOffset(val, select(2, self:GetLootRollOffset()), true) end,
            },
            y = {
                name = "Loot Roll Y",
                desc = "From the bottom of the screen.",
                type = "range",
                min = 0,
                max = maxY,
                step = 1,
                width = "full",
                order = 3,
                get = function() return select(2, self:GetLootRollOffset()) end,
                set = function(_, val) self:SetLootRollOffset(self:GetLootRollOffset(), val, true) end,
            },
            reset = {
                name = "Reset Loot Roll Position",
                desc = ("Back to x %d, y %d."):format(LOOT_DEFAULT[3], LOOT_DEFAULT[4]),
                type = "execute",
                width = "double",
                order = 4,
                func = function() self:ResetLootRollPosition() end,
            },
        },
    }
end

function ScarletUI:SetupLootRollMover()
    if lootMover or not GroupLootContainer or not GroupLootContainer_Update then return end
    -- The mover is only an anchor: it never takes the mouse, so it can stay shown while
    -- locked. Any mouse script on it would turn its mouse back on (SetScript with
    -- OnEnter/OnLeave/OnMouseUp implies EnableMouse(true)), and it blocked clicks under
    -- it, unseen, from every login. All the handlers live on the placeholder, which is
    -- hidden while locked.
    local mover = CreateFrame("Frame", "ScarletUILootRollMover", UIParent)
    lootMover = mover
    mover:SetSize(GroupLootContainer:GetWidth() or 256, GroupLootContainer.reservedSize or 100)
    mover:SetFrameStrata("DIALOG")
    mover:SetClampedToScreen(true)
    mover:SetMovable(true)
    mover:EnableMouse(false)
    -- Combat locks it. Loading screens and screen or UI scale changes put it back on the
    -- saved spot, in case anything else moved it.
    for _, event in ipairs({ "PLAYER_REGEN_DISABLED", "PLAYER_ENTERING_WORLD", "DISPLAY_SIZE_CHANGED", "UI_SCALE_CHANGED" }) do
        mover:RegisterEvent(event)
    end
    mover:SetScript("OnEvent", function(_, event)
        if event == "PLAYER_REGEN_DISABLED" then ScarletUI:ToggleLootRollMover(false) else PlaceLootMover() end
    end)

    -- The placeholder: where the first roll goes while unlocked.
    local box = CreateFrame("Frame", nil, mover)
    mover.box = box
    box:SetAllPoints()
    box:Hide()
    box:EnableMouse(true)
    box:RegisterForDrag("LeftButton")
    local dragging = false
    local function StopDrag()
        if not dragging then return end
        dragging = false
        mover:StopMovingOrSizing()
        ScarletUI:SetLootRollOffset(ScarletUI:GetLootRollOffset(true))
    end
    box:SetScript("OnDragStart", function()
        dragging = true
        mover:StartMoving()
        -- StartMoving flags the named mover user-placed, and the client would restore
        -- that corner-anchored spot from its layout cache over the saved one.
        mover:SetUserPlaced(false)
    end)
    box:SetScript("OnDragStop", StopDrag)
    box:SetScript("OnMouseUp", function(_, button)
        if button == "RightButton" then ScarletUI:ToggleLootRollMover(false) end
    end)
    -- Locked mid-drag (right-click, combat, the popup closed): drop it where it is, so it
    -- doesn't follow the cursor on its own, and let go of the keys.
    box:SetScript("OnHide", function()
        StopDrag()
        box:EnableKeyboard(false)
    end)
    -- Arrow keys nudge it, only while the cursor is over the unlocked placeholder and
    -- never in combat (SetPropagateKeyboardInput is protected there); other keys pass on.
    box:SetScript("OnEnter", function()
        if not InCombatLockdown() then box:EnableKeyboard(true) end
    end)
    box:SetScript("OnLeave", function() box:EnableKeyboard(false) end)
    local nudges = { LEFT = { -1, 0 }, RIGHT = { 1, 0 }, UP = { 0, 1 }, DOWN = { 0, -1 } }
    box:SetScript("OnKeyDown", function(_, key)
        if InCombatLockdown() then box:EnableKeyboard(false) return end
        local nudge = nudges[key]
        box:SetPropagateKeyboardInput(not nudge)
        if not nudge then return end
        local step = IsShiftKeyDown() and 10 or 1
        local x, y = ScarletUI:GetLootRollOffset()
        ScarletUI:SetLootRollOffset(x + nudge[1] * step, y + nudge[2] * step)
    end)
    local bg = box:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0, 0, 0, 0.6)
    local title = box:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("CENTER", 0, 12)
    title:SetText("Loot Roll Frames")
    local hint = box:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    hint:SetPoint("TOP", title, "BOTTOM", 0, -6)
    hint:SetText("Drag or use arrow keys (Shift: 10 px);\nright-click to lock.")
    local coords = box:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    coords:SetPoint("TOP", 0, -6)
    box:SetScript("OnUpdate", function()
        local popup = LibStub("AceConfigDialog-3.0").OpenFrames[LOOT_DIALOG]
        if not popup then
            ScarletUI:ToggleLootRollMover(false) -- the popup was closed
            return
        end
        AnchorLootPopup(popup)
        coords:SetFormattedText("x %d, y %d", ScarletUI:GetLootRollOffset(true))
    end)

    LibStub("AceConfig-3.0"):RegisterOptionsTable(LOOT_DIALOG, function() return ScarletUI:GetLootRollOptions() end)
    LibStub("AceConfigDialog-3.0"):SetDefaultSize(LOOT_DIALOG, 400, 230)
    PlaceLootMover()
    hooksecurefunc("GroupLootContainer_Update", function() AnchorLootRolls(mover) end)
end

function ScarletUI:SetupFrameTweaks()
    self:SetupMicroMenuArt()
    self:SetupBuffCollapse()
    self:SetupBagPortraitHooks()
    self:SetupLootRollMover()
    if not self.gamepadBagBarHooked and GamepadBagBar and InputUtil and ContainerFrameCombinedBags then
        self.gamepadBagBarHooked = true
        UpdateGamepadBagBar()
        -- No event fires when Gamepad UI is toggled, so check whenever the bags open.
        ContainerFrameCombinedBags:HookScript("OnShow", UpdateGamepadBagBar)
    end
    -- Last, so a failure in the newest tweak can't block the others.
    self:SetupAutoShotClip()
    self:SetupHunterDeadZone()
    self:SetupSwingOnlyBars()
end

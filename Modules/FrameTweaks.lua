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

-- Hunter range zones (Forever): an outline and a label on the ranged swing timer show
-- where the hostile target stands. Ranged is Auto Shot's range (spell 75, 8-35 yd, the
-- same check Blizzard's gamepad hostile bar uses), and nothing outranks it. Auto Shot
-- reads out of range up close and past 35 yd alike; the follow distance (index 4,
-- 28 yd) tells them apart. Not trade (index 2): Forever uses Retail's 8 yd, short of
-- the dead zone.
-- Melee is Wing Clip's range, or a 5 yd item's before Wing Clip is learned (level 12);
-- neither needs a melee weapon. Two checks that look right are not:
-- * Raptor Strike is a next-swing attack, and those read in range at any distance on
--   Forever (measured by the JustAC and Tweaks Forever addons, November-December 2026).
-- * C_SwingTimer.IsTargetWithinSwingRange(0) is the main hand's range by Blizzard's
--   documentation, but addons get nil from it at every distance (same sources).
-- Polled only while the target is hostile.
local DEAD_ZONE_POLL = 0.1
local AUTO_SHOT, WING_CLIP, NEAR_DISTANCE = 75, 2974, 4
-- Voodoo Charm: usable within 5 yd. It needn't be owned, only its data loaded. The ID is
-- LibRangeCheck's; JustAC measured it on Forever against melee swings and Wing Clip.
local MELEE_ITEM = 8149
local ZONES = {
    MELEE = { "Melee", 0.2, 0.4, 1 },
    DEAD = { "Dead zone", 1, 0.1, 0.1 },
    RANGED = { "Ranged", 0.1, 0.9, 0.1 },
}
-- Retail blocked these two calls in combat (10.2.0), then allowed enemy units again
-- (2023-12-11 hotfix). Should Forever still block one, its first ADDON_ACTION_BLOCKED
-- stops that call in combat, so polling can't spam them.
local blocked = { CheckInteractDistance = false, IsItemInRange = false }

local function Known(value)
    if IsSecret(value) then return nil end
    return value
end

local function HostileTarget()
    return Known(UnitCanAttack("player", "target")) and not Known(UnitIsDeadOrGhost("target"))
end

-- Whether the target is in melee range; nil when nothing can tell.
local function WithinMelee()
    local name = C_Spell.GetSpellName(WING_CLIP) -- by name: the rank the player knows, nil if none
    local melee = name and Known(C_Spell.IsSpellInRange(name, "target"))
    if melee ~= nil or blocked.IsItemInRange and InCombatLockdown() then return melee end
    return Known(C_Item.IsItemInRange(MELEE_ITEM, "target"))
end

-- "MELEE", "DEAD" or "RANGED" for a living hostile target; nil otherwise or past 35 yd.
-- Unknown readings (nil, secret) never count as in or out of range.
function ScarletUI.TargetRangeZone()
    if not HostileTarget() then return nil end
    local shot = Known(C_Spell.IsSpellInRange(AUTO_SHOT, "target"))
    if shot == true then return "RANGED" end
    local melee = WithinMelee()
    if melee == true then return "MELEE" end
    if melee ~= false or shot ~= false then return nil end
    if blocked.CheckInteractDistance and InCombatLockdown() then return nil end
    if Known(CheckInteractDistance("target", NEAR_DISTANCE)) == true then return "DEAD" end
end

-- The outline runs around the timer's bronze frame, not over it: the frame's corner
-- ornaments would stick out of a line drawn inside. Only the label is over the bar.
-- OUTLINE is in UIParent's units whatever the bar's scale, as are the gaps to the bars
-- around it: 4 in Blizzard's stack (the container's spacing 10 and the melee bars'
-- bottomPadding -6), 3.2 above it in our Edit Mode profile.
local OUTLINE = 2

function ScarletUI:SetupHunterDeadZone()
    local timer = SwingTimerRangedFrame
    local bar = timer and timer.StatusBar
    if self.hunterDeadZoneOverlay or not bar or select(2, UnitClass("player")) ~= "HUNTER" then return end
    local overlay = CreateFrame("Frame", nil, timer)
    self.hunterDeadZoneOverlay = overlay
    overlay:SetFrameLevel(bar:GetFrameLevel() + 5) -- the label over the fill, pip and clipping band
    overlay:Hide()
    local top, bottom = overlay:CreateTexture(nil, "ARTWORK"), overlay:CreateTexture(nil, "ARTWORK")
    local left, right = overlay:CreateTexture(nil, "ARTWORK"), overlay:CreateTexture(nil, "ARTWORK")
    top:SetPoint("TOPLEFT")
    top:SetPoint("TOPRIGHT")
    bottom:SetPoint("BOTTOMLEFT")
    bottom:SetPoint("BOTTOMRIGHT")
    -- Between the other two: overlapping corners would show at Edit Mode's lower opacities.
    left:SetPoint("TOPLEFT", top, "BOTTOMLEFT")
    left:SetPoint("BOTTOMLEFT", bottom, "TOPLEFT")
    right:SetPoint("TOPRIGHT", top, "BOTTOMRIGHT")
    right:SetPoint("BOTTOMRIGHT", bottom, "TOPRIGHT")
    local label = overlay:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    local font, size = label:GetFont()
    label:SetFont(font, size, "OUTLINE")
    local title = bar.TypeLabel -- Blizzard's "Ranged", 10 from the fill's left; the time is at its right

    -- Whole pixels, so all four sides look equally thick.
    local function Place()
        local thick = PixelUtil.GetNearestPixelSize(OUTLINE / timer:GetScale(), timer:GetEffectiveScale(), 1)
        overlay:SetPoint("TOPLEFT", timer, "TOPLEFT", -thick, thick)
        overlay:SetPoint("BOTTOMRIGHT", timer, "BOTTOMRIGHT", thick, -thick)
        top:SetHeight(thick)
        bottom:SetHeight(thick)
        left:SetWidth(thick)
        right:SetWidth(thick)
        -- Centred, or moved right where a narrow bar's longer translated title reaches that far.
        local titleEnd = title:IsShown() and 10 + title:GetStringWidth() + 4 or 0
        label:SetPoint("CENTER", bar, "CENTER", math.max(0, titleEnd - (bar:GetWidth() - label:GetStringWidth()) / 2), 0)
    end
    if C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(MELEE_ITEM) end

    local poll, waited = CreateFrame("Frame"), 0
    local function Check()
        local zone = ZONES[ScarletUI.TargetRangeZone()]
        if zone then
            label:SetText(zone[1])
            for _, edge in ipairs({ top, bottom, left, right }) do
                edge:SetColorTexture(zone[2], zone[3], zone[4])
            end
            Place()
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
        if addon ~= "ScarletUI" or type(func) ~= "string" then return end
        for name in pairs(blocked) do
            if func:find(name, 1, true) then blocked[name] = true end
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
local SWING_ONLY_BARS = { "SwingTimerMainHandFrame", "SwingTimerOffHandFrame", "SwingTimerRangedFrame" }

-- Whether the bar is to be hidden: the option is on, and no swing or Edit Mode.
function ScarletUI.SwingBarIdle(timer)
    if not ScarletUI.db.global.swingOnlyWhileSwinging or timer.isInEditMode then return false end
    local swing = timer.swingDuration
    return not IsSecret(swing) and swing == nil
end

local function FadeSwingBar(timer)
    if not ScarletUI.SwingBarIdle(timer) then return end
    timer.Background:SetAlpha(0)
    timer.Border:SetAlpha(0)
    timer.StatusBar:SetAlpha(0) -- the pip, labels and any band of ours with it
end

function ScarletUI:SetupSwingOnlyBars()
    if self.UpdateSwingOnlyBars then return end
    local timers = {}
    for _, name in ipairs(SWING_ONLY_BARS) do
        local timer = _G[name]
        if timer and timer.ApplyRangePresentation and timer.StatusBar then
            timers[#timers + 1] = timer
            hooksecurefunc(timer, "ApplyRangePresentation", FadeSwingBar)
        end
    end
    if not next(timers) then return end
    -- Blizzard's own pass restores the alphas, then the hook fades what is idle.
    self.UpdateSwingOnlyBars = function()
        for _, timer in ipairs(timers) do timer:ApplyRangePresentation() end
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
local lootMover
local LOOT_DEFAULT = { "BOTTOM", "BOTTOM", 0, 825 } -- nothing saved: fresh installs and Reset
local lootSeq, lootRollID, lootSlots, lootCount = {}, {}, {}, 0

-- The Edit Mode sample of a roll: the pictures of Blizzard's own roll frame at their
-- places (GroupLootFrame.xml on Retail and Forever, Classic's LootFrame.xml), copied
-- because a real one made without a roll writes to Blizzard's container.
local TOAST = "Interface\\LootFrame\\LootToast"
local function NewLootRolls()
    return C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo("lootroll-toast-icon-need-up") ~= nil
end
local function LootRollWidth() return NewLootRolls() and 277 or 243 end

local function DrawLootRoll(sample)
    if sample.drawn then return end
    sample.drawn = true
    local new = NewLootRolls()
    sample:SetSize(LootRollWidth(), new and 67 or 84)
    local function Picture(layer, subLevel, file, width, height, point, x, y)
        local texture = sample:CreateTexture(nil, layer)
        texture:SetDrawLayer(layer, subLevel)
        if file:find("\\", 1, true) then texture:SetTexture(file) else texture:SetAtlas(file) end
        texture:SetSize(width, height)
        texture:SetPoint(point, sample, point, x, y)
        return texture
    end
    -- The bar of the time left, two thirds full.
    local function Timer(layer, subLevel, width, height, point, x, y)
        Picture(layer, subLevel, "Interface\\Buttons\\WHITE8X8", width, height, point, x, y):SetVertexColor(0, 0, 0)
        Picture(layer, subLevel + 1, "Interface\\PaperDollInfoFrame\\UI-Character-Skills-Bar", width * 2 / 3, height, point, x, y)
            :SetVertexColor(1, 1, 0)
    end
    local name = sample:CreateFontString(nil, "ARTWORK", new and "GameFontNormal" or "GameFontNormalSmall")
    name:SetJustifyH("LEFT")
    name:SetText("Sample Item")
    name:SetTextColor(0.12, 1, 0)
    if new then
        Timer("BACKGROUND", -8, 190, 8, "BOTTOMLEFT", 3, 2)
        Picture("BACKGROUND", 0, TOAST, 277, 67, "CENTER", 0, 0):SetTexCoord(0.28222656, 0.55273438, 0.30859375, 0.57031250)
        local border = Picture("BORDER", 0, TOAST, 286, 76, "CENTER", 0, 0)
        border:SetTexCoord(0.00097656, 0.28027344, 0.43750000, 0.73437500)
        border:SetVertexColor(0.12, 1, 0)
        Picture("ARTWORK", 0, "Interface\\Icons\\INV_Sword_27", 34, 34, "TOPLEFT", 10, -11)
        Picture("OVERLAY", 0, "loottoast-itemborder-green", 42, 42, "TOPLEFT", 6, -9)
        name:SetSize(125, 30)
        name:SetPoint("TOPLEFT", 60, -15)
        Picture("ARTWORK", 0, "lootroll-toast-icon-need-up", 32, 32, "TOPLEFT", 202, -7)
        Picture("ARTWORK", 0, "lootroll-toast-icon-greed-up", 32, 32, "TOPLEFT", 202, -34)
        Picture("ARTWORK", 0, "lootroll-toast-icon-pass-up", 32, 32, "TOPLEFT", 240, -5)
        return
    end
    local back = CreateFrame("Frame", nil, sample, "BackdropTemplate")
    back:SetAllPoints(sample)
    back:SetFrameLevel(sample:GetFrameLevel())
    back:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background", edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
        tile = true, tileSize = 32, edgeSize = 32, insets = { left = 11, right = 12, top = 12, bottom = 11 } })
    Picture("ARTWORK", 0, "Interface\\Buttons\\UI-EmptySlot", 64, 64, "TOPLEFT", 3, -3)
    Picture("ARTWORK", 0, "Interface\\MerchantFrame\\UI-Merchant-LabelSlots", 128, 64, "TOPLEFT", 58, -13)
    Picture("ARTWORK", 1, "Interface\\Icons\\INV_Sword_27", 34, 34, "TOPLEFT", 18, -18)
    name:SetSize(90, 30)
    name:SetPoint("TOPLEFT", 62, -15)
    Timer("ARTWORK", 1, 152, 10, "TOPLEFT", 16, -57)
    Picture("ARTWORK", 3, "Interface\\PaperDollInfoFrame\\UI-Character-Skills-BarBorder", 156, 20, "TOPLEFT", 14, -52)
    Picture("ARTWORK", 1, "Interface\\Buttons\\UI-GroupLoot-Dice-Up", 32, 32, "TOPRIGHT", -37, -14)
    Picture("ARTWORK", 1, "Interface\\Buttons\\UI-GroupLoot-Coin-Up", 32, 32, "TOPRIGHT", -39, -44)
    Picture("OVERLAY", 0, "Interface\\DialogFrame\\UI-DialogBox-Corner", 32, 32, "TOPRIGHT", -6, -7)
    Picture("OVERLAY", 1, "Interface\\Buttons\\UI-Panel-MinimizeButton-Up", 32, 32, "TOPRIGHT", -1, -2)
end

-- By the filled slots, not IsShown: Blizzard fills one and updates before it shows the roll.
local function LootRollShowing() return next(GroupLootContainer.rollFrames or {}) ~= nil end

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

-- The saved spot goes on exactly as saved. Clamping it here froze whatever the screen
-- measured at that moment (a short UIParent at login, before a resize or UI scale
-- change) while the saved value stayed; SetClampedToScreen keeps
-- it on a short screen and lets it go back once there's room.
local function LootSpot() return unpack(ScarletUI.db.global.lootRollPosition or LOOT_DEFAULT, 1, 4) end

local function PlaceLootMover()
    local point, relativePoint, x, y = LootSpot()
    lootMover:ClearAllPoints()
    lootMover:SetPoint(point, UIParent, relativePoint, x, y)
    AnchorLootRolls(lootMover)
end

-- Saves where the Edit Mode box stands: its bottom center against the screen's, on
-- screen, whatever point the drag picked, in whole UI pixels unless its spot is `exact`.
local function SaveLootSpot(box, exact)
    local function Round(v) return exact and v or math.floor(v + 0.5) end
    local width, height = box:GetSize()
    local maxX, maxY = math.floor((UIParent:GetWidth() - width) / 2), math.floor(UIParent:GetHeight() - height)
    local x, y = Round(box:GetCenter() - UIParent:GetCenter()), Round(box:GetBottom() - UIParent:GetBottom())
    ScarletUI.db.global.lootRollPosition = { "BOTTOM", "BOTTOM", math.max(-maxX, math.min(maxX, x)), math.max(0, math.min(maxY, y)) }
    PlaceLootMover()
end

-- /sui loot and the settings' Move button.
function ScarletUI:ToggleLootRollMover()
    if not lootMover then
        self:Print("This client has no group loot roll frames to move.")
        return
    end
    self:ToggleBox(self.lootRollBoxes[1])
end

function ScarletUI:SetupLootRollMover()
    if lootMover or not GroupLootContainer or not GroupLootContainer_Update then return end
    -- The mover is only an anchor: it never takes the mouse, so it can stay shown.
    -- Any mouse script on it would turn its mouse back on (SetScript with
    -- OnEnter/OnLeave/OnMouseUp implies EnableMouse(true)), and it blocked clicks under
    -- it, unseen, from every login. Its box (Modules/EditMode.lua) is what gets dragged.
    local mover = CreateFrame("Frame", "ScarletUILootRollMover", UIParent)
    lootMover = mover
    mover:SetSize(GroupLootContainer:GetWidth() or 256, GroupLootContainer.reservedSize or 100)
    mover:SetFrameStrata("DIALOG")
    mover:SetClampedToScreen(true)
    mover:EnableMouse(false)
    -- Loading screens and screen or UI scale changes put it back on the saved spot, in
    -- case anything else moved it.
    for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "DISPLAY_SIZE_CHANGED", "UI_SCALE_CHANGED" }) do
        mover:RegisterEvent(event)
    end
    mover:SetScript("OnEvent", PlaceLootMover)
    -- The box is where the first roll goes; more stack upward from it.
    local function Size()
        local width, height = mover:GetSize()
        return width, height, LootRollWidth()
    end
    self.lootRollBoxes = { { label = "Loot rolls", Spot = LootSpot, Size = Size, Save = SaveLootSpot, Showing = LootRollShowing,
        Draw = function(sample)
            DrawLootRoll(sample)
            return mover:GetSize()
        end,
        Reset = function()
            self.db.global.lootRollPosition = nil
            PlaceLootMover()
        end } }
    PlaceLootMover()
    hooksecurefunc("GroupLootContainer_Update", function()
        AnchorLootRolls(mover)
        if self.editModeOpen then self:UpdateEditModeBoxes("lootRollBoxes") end -- a real roll takes its sample's place
    end)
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

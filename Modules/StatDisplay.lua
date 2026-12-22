-- Stat display: the character's combat stats for up to three roles (melee,
-- ranged, caster), kept current while shown. Off by default. Each role is
-- switched on per character (the class picks the first one) and drawn like the
-- fishing bar: Blizzard's dialog border, an item slot icon as the handle, gold
-- labels and white values as on the character sheet. The layout is either one
-- panel with the roles side by side or one above another, or a panel per role;
-- dragging a role's icon moves its panel, Ctrl-click resets the position.
-- The same stats are published as a LibDataBroker feed, "ScarletUI Stats", for
-- Titan Panel, ChocolateBar, and other broker displays.
-- Every client but Retail, whose stats (mastery, versatility) are not these.
local PADDING, ICON_SIZE, GAP, ROW_HEIGHT = 12, 28, 8, 16
local SPLIT_STEP = 130 -- default vertical spacing of the separate panels
local INTERVAL = 0.5 -- seconds between refreshes
local IsSecret = issecretvalue or function() return false end

-- In combat some clients (Forever) hand addons secret values: they can be
-- formatted and shown, but not compared or added. `unreadable` is set when a
-- stat needed arithmetic on one.
local unreadable

-- The total of the numbers given, or nil when one is missing or secret.
local function Sum(...)
    local total = 0
    for index = 1, select("#", ...) do
        local value = select(index, ...)
        if IsSecret(value) then
            unreadable = true
            return nil
        end
        if type(value) ~= "number" then return nil end
        total = total + value
    end
    return total
end

-- One number as text. A secret one formats into a secret string, which a font
-- string can still show, so these stats stay live in combat.
local function One(format, value)
    return type(value) == "number" and format:format(value) or nil
end

local function Whole(value) return value and ("%.0f"):format(value) end
local function Percent(value) return value and ("%.2f%%"):format(value) end

-- Hit from rating (TBC and later) plus the talent and gear modifier, as
-- Blizzard's character sheet adds them. Era's spell modifier is nil at zero.
local function Hit(rating, modifier)
    return Sum(GetCombatRatingBonus and rating and GetCombatRatingBonus(rating) or 0, modifier and modifier() or 0)
end

-- The highest value across the six magic schools (Holy through Arcane).
local function BestSchool(get)
    local best
    for school = 2, 7 do
        local value = Sum((get(school)))
        if value and (not best or value > best) then best = value end
    end
    return best
end

-- Each stat: its label on the panel, its label in the broker feed, and a
-- function returning the text to show, or nil to leave the row out.
local ORDER = { "MELEE", "RANGED", "CASTER" }
local SETS = {
    MELEE = { name = "Melee", icon = "Interface\\Icons\\Ability_MeleeDamage", stats = {
        { "Attack Power", "AP", function() return Whole(Sum(UnitAttackPower("player"))) end },
        { "Crit Chance", "Crit", function() return One("%.2f%%", (GetCritChance())) end },
        { "Hit Chance", "Hit", function() return Percent(Hit(CR_HIT_MELEE, GetHitModifier)) end },
        { "Attack Speed", "Speed", function()
            local main, off = UnitAttackSpeed("player")
            return off and ("%.2f / %.2f"):format(main, off) or One("%.2f", main) -- no off hand: nil
        end },
    } },
    RANGED = { name = "Ranged", icon = "Interface\\Icons\\Ability_Marksmanship", stats = {
        { "Attack Power", "AP", function() return Whole(Sum(UnitRangedAttackPower("player"))) end },
        { "Crit Chance", "Crit", function() return One("%.2f%%", (GetRangedCritChance())) end },
        { "Hit Chance", "Hit", function() return Percent(Hit(CR_HIT_RANGED, GetHitModifier)) end },
        { "Attack Speed", "Speed", function()
            local speed = UnitRangedDamage("player")
            if not IsSecret(speed) and (type(speed) ~= "number" or speed <= 0) then return nil end -- 0: no ranged weapon
            return One("%.2f", speed)
        end },
    } },
    CASTER = { name = "Caster", icon = "Interface\\Icons\\Spell_Holy_MagicalSentry", stats = {
        { "Spell Power", "SP", function() return Whole(BestSchool(GetSpellBonusDamage)) end },
        -- Left out where healing is just spell power (Mists).
        { "Healing", "Heal", function()
            local healing = Sum((GetSpellBonusHealing()))
            return healing ~= BestSchool(GetSpellBonusDamage) and Whole(healing)
        end },
        { "Crit Chance", "Crit", function() return Percent(BestSchool(GetSpellCritChance)) end },
        { "Hit Chance", "Hit", function() return Percent(Hit(CR_HIT_SPELL, GetSpellHitModifier)) end },
        -- GetManaRegen is per second: out of casting, then while casting.
        { "MP5 (Casting)", "MP5", function()
            local _, casting = GetManaRegen()
            casting = Sum(casting)
            return casting and Whole(casting * 5)
        end },
    } },
}
-- The role a class starts with; the rest start with melee.
local CLASS_SET = { HUNTER = "RANGED", MAGE = "CASTER", PRIEST = "CASTER", WARLOCK = "CASTER" }

-- Roles are switched per character; one never switched follows the class.
function ScarletUI:IsStatRoleShown(key)
    local shown = self.db.char.statDisplay.roles[key]
    if shown == nil then shown = (CLASS_SET[select(2, UnitClass("player"))] or "MELEE") == key end
    return shown
end

function ScarletUI:SetupStatDisplay()
    if self.statDisplayFrame then
        -- Setup reruns after a settings reset.
        self:PlaceStatDisplay()
        return
    end
    if self:GetWoWVersion() == "RETAIL" then return end

    -- Plain frames with no secure children, so everything can change in combat.
    -- `panel` is the one-panel layout's frame; in the other layout each role's
    -- section stands alone with its own border.
    local panel = CreateFrame("Frame", "ScarletUIStatDisplay", UIParent)
    self.statDisplayFrame = panel
    CreateFrame("Frame", nil, panel, "DialogBorderDarkTemplate")
    panel:SetMovable(true)
    panel:SetClampedToScreen(true)

    local sections, last, widths, feed = {}, {}, {}, nil
    local function Combined() return self.db.global.statDisplay.layout ~= "SPLIT" end

    -- Where a panel's position is kept: the shared panel's, or a role's own.
    local function Kept(frame)
        local settings = self.db.global.statDisplay
        if frame == panel then return settings, "position" end
        return settings.positions, frame.role
    end
    local function Spot(frame)
        local store, field = Kept(frame)
        if store[field] then return unpack(store[field], 1, 4) end
        return "CENTER", "CENTER", 320, frame.defaultY
    end
    local function Place(frame)
        local point, relativePoint, x, y = Spot(frame)
        frame:ClearAllPoints()
        frame:SetPoint(point, UIParent, relativePoint, x, y)
    end
    -- `from` is what was dragged: the panel itself, or its Edit Mode box.
    local function SavePosition(frame, from)
        local store, field = Kept(frame)
        local point, _, relativePoint, x, y = from:GetPoint()
        store[field] = { point, relativePoint, x, y }
        Place(frame)
    end
    local function ResetPosition(frame)
        local store, field = Kept(frame)
        store[field] = nil
        Place(frame)
    end
    -- A role's section: its border, its icon, its name beside it in the title font's
    -- gold, and the rows Fill makes.
    local function Dress(section, set)
        section.border = CreateFrame("Frame", nil, section, "DialogBorderDarkTemplate")
        section.rows = {}
        section.handle = self:CreateIconButton(section, ICON_SIZE)
        section.handle:SetPoint("TOPLEFT", section, "TOPLEFT", PADDING, -PADDING)
        section.handle.texture:SetTexture(set.icon)
        section.title = section:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
        section.title:SetPoint("LEFT", section.handle, "RIGHT", GAP, 0)
        section.title:SetText(set.name)
    end
    local Fill, LayOut -- below

    self.statDisplayBoxes = {}
    -- Draw fills the sample as the panel itself is filled, with the character's own stats.
    local function AddBox(frame, label, Shown, Draw)
        table.insert(self.statDisplayBoxes, {
            label = label,
            Shown = Shown,
            Showing = function() return frame:IsShown() end,
            Draw = Draw,
            Spot = function() return Spot(frame) end,
            Size = function() return frame:GetSize() end,
            Save = function(from) SavePosition(frame, from) end,
            Reset = function() ResetPosition(frame) end,
        })
    end
    local function AnyRole()
        for _, role in ipairs(ORDER) do
            if self:IsStatRoleShown(role) then return true end
        end
        return false
    end
    panel.defaultY = 0
    AddBox(panel, "Stat display", Combined, function(sample)
        if not sample.sections then
            CreateFrame("Frame", nil, sample, "DialogBorderDarkTemplate")
            sample.sections = {}
            for _, key in ipairs(ORDER) do
                local section = CreateFrame("Frame", nil, sample)
                sample.sections[key] = section
                Dress(section, SETS[key])
                section.handle:EnableMouse(false)
                section.border:Hide()
            end
        end
        -- With no role in use there is nothing to go by: one stands in.
        local any = AnyRole()
        local width, height = LayOut(sample, sample.sections, function(key)
            if any then return self:IsStatRoleShown(key) end
            return key == "MELEE"
        end)
        sample:SetSize(width, height)
        return width, height
    end)
    -- Separate panels: a box per role in use, or for all three while none is.
    local function RoleBoxShown(key)
        return not Combined() and (self:IsStatRoleShown(key) or not AnyRole())
    end

    for index, key in ipairs(ORDER) do
        local set = SETS[key]
        local section = CreateFrame("Frame", "ScarletUIStatDisplay" .. set.name, UIParent)
        sections[key] = section
        section.role, section.defaultY = key, (2 - index) * SPLIT_STEP
        AddBox(section, set.name .. " stats", function() return RoleBoxShown(key) end, function(sample)
            if not sample.rows then
                Dress(sample, set)
                sample.handle:EnableMouse(false)
            end
            return Fill(sample, set)
        end)
        Dress(section, set)
        section:SetMovable(true)
        section:SetClampedToScreen(true)

        -- The role's icon is the handle.
        local handle = section.handle
        -- What a drag moves: the shared panel or this role's own.
        local function Moved() return Combined() and panel or section end
        handle:RegisterForDrag("LeftButton")
        handle:SetScript("OnDragStart", function() Moved():StartMoving() end)
        handle:SetScript("OnDragStop", function()
            local frame = Moved()
            frame:StopMovingOrSizing()
            SavePosition(frame, frame)
        end)
        handle:SetScript("OnClick", function()
            if IsControlKeyDown() then ResetPosition(Moved()) end
        end)
        handle:SetScript("OnEnter", function()
            GameTooltip:SetOwner(handle, "ANCHOR_TOP")
            GameTooltip:AddLine(set.name .. " Stats")
            GameTooltip:AddLine("Drag to move; Ctrl-click to reset.", 0.6, 0.6, 0.6)
            GameTooltip:Show()
        end)
    end

    -- Applies the layout and saved positions, then refreshes. Not part of the
    -- refresh itself, which would pull a panel back mid-drag.
    function self:PlaceStatDisplay()
        local combined = Combined()
        Place(panel)
        for _, key in ipairs(ORDER) do
            local section = sections[key]
            section:SetParent(combined and panel or UIParent)
            section.border:SetShown(not combined)
            if not combined then Place(section) end
        end
        self:UpdateStatDisplay()
        if self.editModeOpen then self:UpdateEditModeBoxes("statDisplayBoxes") end -- the layout and roles pick the boxes
    end

    -- Fills a role's rows and sizes its section; returns the size and the feed text.
    function Fill(section, set)
        local shown, labels, values, parts = 0, 0, 0, {}
        for index, stat in ipairs(set.stats) do
            local row = section.rows[index]
            if not row then
                row = {
                    label = section:CreateFontString(nil, "OVERLAY", "GameFontNormal"),
                    value = section:CreateFontString(nil, "OVERLAY", "GameFontHighlight"),
                }
                section.rows[index] = row
            end
            -- Clients differ in which stat functions exist: one that is missing
            -- errors here and its row is left out. `plain` is the text that may
            -- be measured and published: the stat's own, or for a stat that is
            -- secret or unreadable (in combat), the last readable one.
            unreadable = false
            local ok, text = pcall(stat[3])
            text = ok and text or nil
            local secret, plain = IsSecret(text), text
            if secret then
                plain = last[stat]
            elseif text or (ok and not unreadable) then
                last[stat] = text
            else
                text, plain = last[stat], last[stat]
            end
            local visible = secret or text ~= nil
            row.label:SetShown(visible)
            row.value:SetShown(visible)
            if visible then
                local y = -(PADDING + ICON_SIZE + GAP + shown * ROW_HEIGHT)
                row.label:SetText(stat[1])
                row.label:SetPoint("TOPLEFT", section, "TOPLEFT", PADDING, y)
                -- A secret text is shown live; if the client refuses it, the last readable one stands in.
                if not (secret and pcall(row.value.SetText, row.value, text)) then
                    row.value:SetText(plain or "")
                end
                row.value:SetPoint("TOPRIGHT", section, "TOPRIGHT", -PADDING, y)
                shown = shown + 1
                labels = math.max(labels, row.label:GetStringWidth())
                if not secret then
                    local width = row.value:GetStringWidth()
                    if not IsSecret(width) then widths[stat] = width end
                end
                values = math.max(values, widths[stat] or 0)
                if plain then parts[#parts + 1] = stat[2] .. " " .. plain end
            end
        end
        for index = #set.stats + 1, #section.rows do
            section.rows[index].label:Hide()
            section.rows[index].value:Hide()
        end
        -- The section wraps its header and the two columns.
        local width = PADDING * 2 + math.max(ICON_SIZE + GAP + section.title:GetStringWidth(), labels + GAP * 2 + values)
        local height = PADDING * 2 + ICON_SIZE + GAP + shown * ROW_HEIGHT
        section:SetSize(width, height)
        return width, height, table.concat(parts, "  ")
    end

    -- ponytail: polls twice a second while on instead of following each
    -- client's stat events (they differ, and miss some talent and aura
    -- changes). Register the events if the handful of calls ever shows up.
    local ticker, elapsed = CreateFrame("Frame"), 0
    ticker:SetScript("OnUpdate", function(_, delta)
        elapsed = elapsed + delta
        if elapsed < INTERVAL then return end
        elapsed = 0
        self:UpdateStatDisplay()
    end)

    -- Fills the sections `Shown(key)` picks and, given the `parent` they share, places
    -- them on it. Returns its width and height, the feed texts and the first role's icon.
    function LayOut(parent, parts, Shown)
        local vertical = parent and self.db.global.statDisplay.orientation == "VERTICAL"
        -- One panel: the roles sit side by side, each as wide as its stats, or
        -- one above another, all as wide as the widest. `along` is that direction.
        local along, across, texts, icon = 0, 0, {}, nil
        for _, key in ipairs(ORDER) do
            local section = parts[key]
            local shown = Shown(key)
            section:SetShown(shown)
            if shown then
                local width, height, text = Fill(section, SETS[key])
                if parent then
                    section:ClearAllPoints()
                    section:SetPoint("TOPLEFT", parent, "TOPLEFT", vertical and 0 or along, vertical and -along or 0)
                end
                if vertical then width, height = height, width end
                along, across = along + width, math.max(across, height)
                texts[#texts + 1] = text
                icon = icon or SETS[key].icon
            end
        end
        if vertical then
            -- Values sit at a section's right edge, so equal widths line the columns up.
            for _, section in pairs(parts) do section:SetWidth(across) end
        end
        return vertical and across or along, vertical and along or across, texts, icon
    end

    function self:UpdateStatDisplay()
        local settings = self.db.global.statDisplay
        local combined = Combined()
        local width, height, texts, icon = LayOut(combined and panel, sections, function(key)
            return settings.enabled and self:IsStatRoleShown(key)
        end)
        panel:SetShown(combined and width > 0)
        panel:SetSize(width, height)
        ticker:SetShown(settings.enabled)
        -- Made on first use, so broker displays only list the feed once it is on.
        if settings.enabled and not feed then
            feed = LibStub("LibDataBroker-1.1"):NewDataObject("ScarletUI Stats", {
                type = "data source", label = "Stats", text = "",
            })
        end
        if feed then
            feed.text = table.concat(texts, "  |  ")
            feed.icon = icon or feed.icon
        end
    end

    self:PlaceStatDisplay()
end

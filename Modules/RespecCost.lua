-- Talent respec cost, Forever only: a label of our own right of the talent
-- window's Primary and Secondary tabs, such as "Respec: 15g".
--
-- What the Forever client (1.60.1) tells about the price, from its UI source:
--   * No function returns it. The only figure is CONFIRM_TALENT_WIPE (cost in
--     copper, respec type), sent when a class trainer's reset dialog opens;
--     Blizzard's handler shows that cost in the confirmation popup.
--   * How the price rises with each reset and falls over time is server-side;
--     nothing in the client says, so no estimate is made: the label shows the
--     last price seen, and when it was seen.
--   * Switching between Primary and Secondary calls SetActiveSpecGroup with a
--     cast bar and no price prompt: it is free.
-- The last price seen is kept per character in db.char.respecCost
-- { cost = copper, seen = time() }, plus paid = time() when gold fell by
-- exactly that cost shortly after (the reset was bought: the next one costs
-- more, unknown until the dialog opens again). Only events and our own frames
-- are used; Blizzard's frames are read and anchored to.
local GLYPHS, PET_TALENTS = 1, 3 -- Enum.RespecType values that aren't a talent reset
local PAID_WINDOW = 120 -- seconds after the dialog in which a matching drop in gold counts as paying

local function Money(copper)
    if copper == 0 then return "free" end
    return GetMoneyString and GetMoneyString(copper) or ("%dg"):format(math.floor(copper / 10000))
end

-- The label's text for a saved record (nil: none seen).
function ScarletUI.RespecCostText(record)
    if not record then return "Respec: ?" end
    return "Respec: " .. (record.paid and ">" or "") .. Money(record.cost)
end

-- The tooltip's lines after its title.
function ScarletUI.RespecCostTooltip(record)
    local lines = { "What a class trainer charges to reset your talents." }
    if not record then
        lines[#lines + 1] = "Not seen yet on this character: open the reset dialog at a class trainer once (you can cancel it)."
    elseif record.paid then
        lines[#lines + 1] = ("You paid %s on %s. Each reset usually costs more than the last; open the reset dialog again to see the next price.")
            :format(Money(record.cost), date("%d %b %Y, %H:%M", record.paid))
    else
        lines[#lines + 1] = ("Last seen in the trainer's reset dialog on %s. The game shows the price nowhere else, and doesn't tell how it changes, so it may differ now.")
            :format(date("%d %b %Y, %H:%M", record.seen))
    end
    lines[#lines + 1] = "Switching between Primary and Secondary is free."
    return lines
end

function ScarletUI:SetupRespecCost()
    if self.respecCostSupported or self:GetWoWVersion() ~= "FOREVER" or not EventUtil then return end
    self.respecCostSupported = true

    local label -- our frame beside the tabs, once the talent window loads
    local prompt -- { money, at } when the reset dialog last opened

    local function Update()
        if not label then return end
        local talents = label:GetParent()
        -- The frame stays shown (so OnShow and OnUpdate run whenever the window
        -- is open); only its text and mouse follow the setting and inspect mode.
        local on = self.db.global.respecCost and not talents:IsInspecting()
        label.text:SetShown(on)
        label:EnableMouse(on)
        label.text:SetText(ScarletUI.RespecCostText(self.db.char.respecCost))
        label:SetWidth(label.text:GetStringWidth())
    end
    self.respecCostRefresh = Update

    local events = CreateFrame("Frame")
    events:RegisterEvent("CONFIRM_TALENT_WIPE")
    events:RegisterEvent("PLAYER_MONEY")
    events:SetScript("OnEvent", function(_, event, cost, respecType)
        if event == "CONFIRM_TALENT_WIPE" then
            if type(cost) ~= "number" or respecType == GLYPHS or respecType == PET_TALENTS then return end
            self.db.char.respecCost = { cost = cost, seen = time() }
            prompt = { money = GetMoney(), at = time() }
        elseif prompt then
            local record = self.db.char.respecCost
            if time() - prompt.at > PAID_WINDOW then
                prompt = nil
            elseif record and record.cost > 0 and prompt.money - GetMoney() == record.cost then
                record.paid = time()
                prompt = nil
            else
                prompt.money = GetMoney() -- another change in gold: measure from here
            end
        end
        Update()
    end)

    EventUtil.ContinueOnAddOnLoaded("Blizzard_PlayerSpells", function()
        local talents = PlayerSpellsFrame and PlayerSpellsFrame.TalentsFrame
        local tabs = talents and talents.TabSystem
        if not (tabs and talents.IsInspecting) then return end
        local tab = tabs.GetTabButton and talents.secondarySpecTabID and tabs:GetTabButton(talents.secondarySpecTabID)

        label = CreateFrame("Frame", nil, talents)
        label:SetHeight(20)
        label:SetFrameLevel(tabs:GetFrameLevel())
        label:SetPoint("LEFT", tab or tabs, "RIGHT", 12, 0)
        label.text = label:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        label.text:SetPoint("LEFT")
        label:SetScript("OnShow", Update)
        -- Inspect mode can change while the window is open; no event says so.
        local elapsed = 0
        label:SetScript("OnUpdate", function(_, delta)
            elapsed = elapsed + delta
            if elapsed < 0.5 then return end
            elapsed = 0
            Update()
        end)
        label:SetScript("OnEnter", function()
            GameTooltip:SetOwner(label, "ANCHOR_BOTTOM")
            GameTooltip:SetText("Respec cost")
            for _, line in ipairs(ScarletUI.RespecCostTooltip(self.db.char.respecCost)) do
                GameTooltip:AddLine(line, 1, 1, 1, true)
            end
            GameTooltip:Show()
        end)
        label:SetScript("OnLeave", function() GameTooltip:Hide() end)
        self.respecCostLabel = label
        Update()
    end)
end

function ScarletUI:UpdateRespecCost()
    if self.respecCostRefresh then self.respecCostRefresh() end
end

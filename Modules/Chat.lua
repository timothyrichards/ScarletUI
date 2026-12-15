-- Blizzard's chat frames keep Lua tables (channelList, messageTypeList) that their
-- message handler reads for every chat message, and ChatTypeInfo, whose
-- colorNameByClass it reads for every sender name. The ChatFrame_* group and channel
-- functions write those tables; SetChatColorNameByClass makes the chat frames write
-- ChatTypeInfo inside our call. Done from addon code, every later message runs
-- tainted, and on Forever a tainted handler can't read the chat history table in
-- instances ("HistoryKeeper.lua:9: attempted to index a table that cannot be accessed
-- while tainted"), so the message never shows. So this module changes only the
-- client's chat window settings (the C functions below), only when a tab is opened,
-- and asks for a reload so Blizzard rebuilds its tables from them untainted.
function ScarletUI:SetupChat()
    local chatModule = self.db.global.chatModule;
    if not chatModule.enabled then
        return
    end

    self:FixChatBug()
    self:SetupChatTabs()
    self:GuardChatEditBoxes()

    -- Names colored by class in every chat type: a CVar the chat code reads per message,
    -- so nothing of Blizzard's is written. "0" and "1" are the player's own choice.
    local override = GetCVar("chatClassColorOverride")
    if override and override ~= "0" and override ~= "1" then
        SetCVar("chatClassColorOverride", "0")
    end

    if not self.chatEventRegistered then
        self.chatEventRegistered = true
        -- This event fires often (loading screens), so SetupChat reruns a lot. With
        -- every tab present it only reads, and sets the font when it differs.
        self:RegisterEventHandler("UPDATE_FLOATING_CHAT_WINDOWS", function()
            ScarletUI:SetupChat()
        end)
    end
end

-- The tabs Scarlet UI opens, with what each one shows; General stops showing it.
local TABS = {
    { key = "loot", name = "Loot", groups = { "LOOT" }, channels = {} },
    { key = "trade", name = "Trade", groups = {}, channels = { "Trade", "Services" } },
    { key = "lfg", name = "LFG", groups = {}, channels = { "LookingForGroup" }, heavy = true },
}

function ScarletUI:SetupChatTabs()
    local module = self.db.global.chatModule;
    local tabs = module.tabs
    -- A fresh install chooses the tabs in the welcome window first.
    if not module.enabled or self.db.global.welcome == "pending" then
        return
    end

    -- Open missing tabs. FCF_OpenNewWindow is the one Blizzard function used that writes
    -- the new frame's tables; the reload asked for below rebuilds them untainted.
    local opened = false
    for _, tab in ipairs(TABS) do
        if tabs[tab.key] and not (tab.heavy and self.lightWeightMode)
            and not self:ChatTabExists(_G.CHAT_FRAMES, tab.name) then
            local _, id = FCF_OpenNewWindow(tab.name, true) -- true: no default groups
            if id then
                opened = true
                for _, group in ipairs(tab.groups) do AddChatWindowMessages(id, group) end
                for _, channel in ipairs(tab.channels) do AddChatWindowChannel(id, channel) end
                -- Window 1 is General.
                for _, group in ipairs(tab.groups) do RemoveChatWindowMessages(1, group) end
                for _, channel in ipairs(tab.channels) do RemoveChatWindowChannel(1, channel) end
            end
        end
    end

    -- Font size: FCF_SetChatWindowFontSize only calls SetFont (Blizzard's secure
    -- wrapper) and SetChatWindowSize, but skip it when the size already matches.
    for _, name in ipairs(_G.CHAT_FRAMES) do
        local frame = _G[name]
        local _, height = frame:GetFont()
        if not height or math.floor(height + 0.5) ~= module.fontSize then
            FCF_SetChatWindowFontSize(nil, frame, module.fontSize)
        end
    end

    -- Opening a tab selects it, so jump back to the main tab only then. Selecting
    -- from addon code taints the dock; tab clicks spread that to the chat edit box,
    -- and Shift-clicking a map pin then can't call CopyToClipboard.
    if opened then
        RemoveChatWindowMessages(1, "IGNORED") -- General
        FCFDock_SelectWindow(_G.GENERAL_CHAT_DOCK, _G.ChatFrame1)
        self:ShowReloadDialog()
    end
end

function ScarletUI:ChatTabExists(table, value)
    for k, _ in ipairs(table) do
        local name, _ = GetChatWindowInfo(k);
        if name == value then
            return true
        end
    end

    return false
end

local IsSecret = issecretvalue or function() return false end

local SENDABLE = {
    SAY = true, YELL = true, PARTY = true, RAID = true, INSTANCE_CHAT = true, GUILD = true,
    OFFICER = true, WHISPER = true, BN_WHISPER = true, CHANNEL = true, EMOTE = true,
}

-- Blizzard's UpdateDefaultChatTarget makes a tab with a single message group (our Loot
-- tab) default its edit box to that group, so chatType becomes "LOOT" and every send
-- fails. Reset it when the box opens or gains focus. Only HookScript and SetAttribute:
-- no Blizzard function is replaced, so secure chat sending stays untainted.
function ScarletUI:GuardChatEditBoxes()
    for i = 1, _G.NUM_CHAT_WINDOWS or 10 do
        local box = _G["ChatFrame" .. i .. "EditBox"]
        if box and not box.scarletChatGuard then
            box.scarletChatGuard = true
            local function fix()
                -- Forever can hand back secret attributes; indexing a table with one
                -- throws. A secret type is unknown, so leave the box alone.
                local chatType = box:GetAttribute("chatType")
                if IsSecret(chatType) then return end
                if not SENDABLE[chatType] then
                    local sticky = box:GetAttribute("stickyType")
                    if IsSecret(sticky) then return end
                    if not SENDABLE[sticky] then
                        sticky = "SAY"
                        box:SetAttribute("stickyType", sticky)
                    end
                    box:SetAttribute("chatType", sticky)
                    if box.UpdateHeader then box:UpdateHeader() end
                end
            end
            box:HookScript("OnShow", fix)
            box:HookScript("OnEditFocusGained", fix)
        end
    end
end

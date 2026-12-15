-- Run from the addon root: lua tests/chat-tabs.lua
-- Chat setup must not write Blizzard's chat frame tables or ChatTypeInfo: on Forever a
-- tainted chat message handler can't read the chat history table in instances, and
-- every message errors (HistoryKeeper.lua:9). Only the client's chat window settings
-- change, only when a tab opens, and a reload rebuilds Blizzard's tables.
ScarletUI = { db = { global = { chatModule = { enabled = true, fontSize = 14,
    tabs = { loot = true, trade = true, lfg = true } } } } }
local calls, handlers, reloads = {}, {}, 0
local function log(...) calls[#calls + 1] = table.concat({ ... }, " ") end
function ScarletUI:RegisterEventHandler(event, fn) handlers[event] = fn end
function ScarletUI:ShowReloadDialog() reloads = reloads + 1 end
function ScarletUI:FixChatBug() end
-- Blizzard functions that write the chat frame's tables, or make it write ChatTypeInfo.
for _, name in ipairs({ "ChatFrame_AddMessageGroup", "ChatFrame_RemoveMessageGroup", "ChatFrame_RemoveAllMessageGroups",
    "ChatFrame_AddChannel", "ChatFrame_RemoveChannel", "ChatFrame_AddMessageEventFilter", "SetChatColorNameByClass" }) do
    _G[name] = function() error(name .. " taints Blizzard's chat frames") end
end
local function Frame(name, id)
    return { name = name, size = 12, GetID = function() return id end,
        GetFont = function(self) return "font", self.size - 0.001 end }
end
CHAT_FRAMES, NUM_CHAT_WINDOWS = { "ChatFrame1" }, 1
ChatFrame1 = Frame("General", 1)
function GetChatWindowInfo(id) return _G[CHAT_FRAMES[id]].name end
function FCF_OpenNewWindow(name, noDefaults)
    assert(noDefaults, "a new tab must start without Blizzard's default groups")
    local id = #CHAT_FRAMES + 1
    _G["ChatFrame" .. id] = Frame(name, id)
    CHAT_FRAMES[id] = "ChatFrame" .. id
    log("open", name)
    return _G["ChatFrame" .. id], id
end
function FCF_SetChatWindowFontSize(_, frame, size) frame.size = size; log("font", frame.name) end
function FCFDock_SelectWindow() log("dock") end
for _, name in ipairs({ "AddChatWindowMessages", "RemoveChatWindowMessages", "AddChatWindowChannel", "RemoveChatWindowChannel" }) do
    _G[name] = function(id, what) log(name, id, what) end
end
local cvars = { chatClassColorOverride = "2" }
function GetCVar(name) return cvars[name] end
function SetCVar(name, value) cvars[name] = value; log("cvar", name, value) end

dofile("Modules/Chat.lua")
ScarletUI:SetupChat()
local have = {}
for _, c in ipairs(calls) do have[c] = true end
for _, c in ipairs({ "open Loot", "open Trade", "open LFG", "AddChatWindowMessages 2 LOOT", "RemoveChatWindowMessages 1 LOOT",
    "AddChatWindowChannel 3 Trade", "AddChatWindowChannel 3 Services", "RemoveChatWindowChannel 1 Trade",
    "RemoveChatWindowChannel 1 Services", "AddChatWindowChannel 4 LookingForGroup", "RemoveChatWindowChannel 1 LookingForGroup",
    "RemoveChatWindowMessages 1 IGNORED", "font General", "font LFG", "dock", "cvar chatClassColorOverride 0" }) do
    assert(have[c], "missing: " .. c)
end
assert(reloads == 1, "opening tabs asks for a reload")
assert(handlers.UPDATE_FLOATING_CHAT_WINDOWS and not handlers.UPDATE_CHAT_COLOR_NAME_BY_CLASS)

-- Steady state (every loading screen): nothing is written at all.
calls = {}
handlers.UPDATE_FLOATING_CHAT_WINDOWS()
assert(#calls == 0, "rerun wrote: " .. table.concat(calls, ", "))
assert(reloads == 1)

-- A changed font size is applied without a reload; the player's own class color choice stays.
ScarletUI.db.global.chatModule.fontSize = 16
cvars.chatClassColorOverride = "1"
ScarletUI:SetupChat()
assert(#calls == 4 and calls[1] == "font General" and reloads == 1, table.concat(calls, ", "))
assert(cvars.chatClassColorOverride == "1")
print("chat-tabs ok")

-- Run from the addon root: lua tests/chat-edit-box.lua
ScarletUI = {}
-- stand-in for the client: tables marked secret = true act as secret values
function issecretvalue(v) return type(v) == "table" and v.secret == true end
dofile("Modules/Chat.lua")
local function newBox()
    local attrs, hooks = { chatType = "LOOT", stickyType = "LOOT" }, {}
    local box = { updated = 0 }
    function box:GetAttribute(k) return attrs[k] end
    function box:SetAttribute(k, v) attrs[k] = v end
    function box:HookScript(name, fn) hooks[name] = fn end
    function box:UpdateHeader() self.updated = self.updated + 1 end
    return box, attrs, hooks
end
local box, attrs, hooks = newBox()
NUM_CHAT_WINDOWS = 1
ChatFrame1EditBox = box
ScarletUI:GuardChatEditBoxes()
ScarletUI:GuardChatEditBoxes() -- idempotent
hooks.OnShow()
assert(attrs.chatType == "SAY" and attrs.stickyType == "SAY" and box.updated == 1)
-- a valid sticky type is restored instead of SAY
attrs.chatType, attrs.stickyType = "MONEY", "GUILD"
hooks.OnEditFocusGained()
assert(attrs.chatType == "GUILD" and attrs.stickyType == "GUILD")
-- sendable types are left alone
attrs.chatType = "PARTY"
hooks.OnShow()
assert(attrs.chatType == "PARTY")
-- a secret chatType or stickyType is unknown: left alone, never used as a key
local secret = { secret = true }
attrs.chatType = secret
hooks.OnShow()
assert(attrs.chatType == secret and box.updated == 2)
attrs.chatType, attrs.stickyType = "LOOT", secret
hooks.OnShow()
assert(attrs.chatType == "LOOT" and attrs.stickyType == secret)
print("chat-edit-box ok")

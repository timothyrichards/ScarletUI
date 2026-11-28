-- Run from the addon root: lua tests/transmog-outfits.lua
-- The /sui Transmog page, through the real settings window: a mouse click on an
-- outfit's secure overlay must reach Blizzard's "outfit" secure action. The
-- overlay takes "AnyUp" clicks, so with ActionButtonUseKeyDown on (its default)
-- the template ignored every click unless the button sets useOnKeyDown false.
local function noop() end
local frames = {}
local Frame = {}
local outfitCalls = {}

-- SecureActionButton_OnClick and SECURE_ACTIONS.outfit, as far as the overlay uses them.
local function SecureClick(self, down)
    local useOnKeyDown = self.attributes.useOnKeyDown
    if useOnKeyDown == nil then useOnKeyDown = true end -- ActionButtonUseKeyDown's default
    if down ~= useOnKeyDown then return end
    if self.attributes.type == "outfit" then
        local action = self.attributes.action or "toggle"
        C_TransmogOutfitInfo.ChangeToOutfit(tonumber(self.attributes["outfit-index"]), action == "toggle")
    end
end

local function NewFrame(_, name, parent, template)
    local f = setmetatable({ scripts = {}, shown = true, parent = parent }, Frame)
    frames[#frames + 1] = f
    if name then _G[name] = f end
    if template == "SecureActionButtonTemplate" then
        f.secure, f.attributes, f.clicks = true, {}, {}
        function f:SetAttribute(key, value) self.attributes[key] = value end
        function f:RegisterForClicks(...) self.clicks = { ... } end
        function f:SetParent(p) self.parent = p end
    end
    return f
end

-- A mouse click: the client sends the press and the release the button registered for.
local function MouseClick(f)
    for _, down in ipairs({ true, false }) do
        for _, kind in ipairs(f.clicks) do
            if kind:match(down and "Down$" or "Up$") then
                SecureClick(f, down)
                if f.scripts.PostClick then f.scripts.PostClick(f) end
                break
            end
        end
    end
end

local FIELDS = { CloseButton = true, TitleText = true, Slider = true }
Frame.__index = function(_, key)
    if FIELDS[key] or key:match("^%l") then return nil end
    if key == "SetScript" then return function(self, script, handler) self.scripts[script] = handler end end
    if key == "Show" then return function(self) self.shown = true end end
    if key == "Hide" then return function(self) self.shown = false end end
    if key == "SetShown" then return function(self, shown) self.shown = shown end end
    if key == "IsShown" then return function(self) return self.shown end end
    if key == "GetStringHeight" or key == "GetFrameLevel" or key == "GetWidth" or key == "GetHeight" then
        return function() return 10 end
    end
    if key == "GetText" then return function() return "" end end
    if key == "CreateFontString" or key == "CreateTexture" then return function(self) return NewFrame("Region", nil, self) end end
    return noop
end
CreateFrame, UIParent, UISpecialFrames, SOUNDKIT = NewFrame, NewFrame(), {}, {}
PlaySound, hooksecurefunc, tinsert = noop, noop, table.insert
InCombatLockdown = function() return false end
LibStub = function() return { RegisterCallback = noop, NotifyChange = noop } end
C_Timer = { After = function(_, callback) callback() end }
GameTooltip = { HookScript = noop }

C_TransmogOutfitInfo = {
    GetOutfitsInfo = function() return {
        { outfitID = 7, name = "Outfit 1", icon = 134400, situationCategories = {}, playerFacingOutfitIndex = 1 },
        { outfitID = 9, name = "Outfit 2", icon = 134400, situationCategories = {}, playerFacingOutfitIndex = 2 },
    } end,
    GetActiveOutfitID = function() return 7 end,
    ChangeToOutfit = function(index, allowRemove) outfitCalls[#outfitCalls + 1] = { index, allowRemove } end,
}

ScarletUI = { db = { global = {} }, retail = true }
ScarletUI.InCombat = function() return false end
dofile("Modules/Options.lua")
ScarletUI.Options = function(self) return { args = { transmogSettings = self:GetTransmogSettingsPage(1) } } end
dofile("Modules/SettingsFrame.lua")
ScarletUI:ToggleSettingsFrame(true)
ScarletUISettings.scripts.OnShow()

local overlays = {}
for _, f in ipairs(frames) do if f.secure then overlays[#overlays + 1] = f end end
assert(#overlays == 2, #overlays .. " secure overlays")
local overlay
for _, f in ipairs(overlays) do if f.attributes["outfit-index"] == 2 then overlay = f end end
assert(overlay and overlay.shown and overlay.attributes.type == "outfit")

MouseClick(overlay)
assert(#outfitCalls == 1, #outfitCalls .. " outfit switches from one click")
assert(outfitCalls[1][1] == 2 and outfitCalls[1][2] == true)
print("PASS: a click on a Transmog outfit row reaches Blizzard's outfit secure action once")

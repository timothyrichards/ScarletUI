-- Shared WoW API mock for tests. Load it before anything else:
--
--   local mock = dofile("tests/mock.lua")
--
-- It defines these globals: CreateFrame, UIParent, InCombatLockdown,
-- issecretvalue, GetTime, C_Timer (After, NewTimer, NewTicker), GetBuildInfo,
-- and hooksecurefunc (a post-hook, as the client's). Everything else a test
-- fakes itself. The returned table:
--
--   mock.frames        every frame and region made, in order
--   mock.Frame(...)    the same as CreateFrame(kind, name, parent, template)
--   mock.fire(event, ...)  calls OnEvent on every frame registered for it
--                      (unit events: only frames registered for that unit)
--   mock.combat(on)    switches InCombatLockdown. It sends no events: send
--                      PLAYER_REGEN_DISABLED first yourself, as the client does
--   mock.SECRET        a secret value: issecretvalue(mock.SECRET) is true,
--                      and comparing it, doing arithmetic on it or taking its
--                      length errors, as on Forever
--   mock.wait(seconds) moves GetTime on and runs the timers that fall due
--   mock.pending()     how many timers are still waiting
--   mock.CLIENTS       { "VANILLA", "TBC", "MOP", "FOREVER", "RETAIL" }
--   mock.PROFILES[id]  { interface = 11509, toc = "ScarletUI-Vanilla.toc" }
--   mock.API           which client has which API (see the table below)
--   mock.has(id, name) whether client `id` has API `name` ("C_Spell.GetSpellName")
--   mock.client(id)    makes the globals look like that client: GetBuildInfo
--                      returns its interface, and every mock.API entry it lacks
--                      is set to nil. Define your fakes first, then call this,
--                      then load the addon files (they read the API on load).
--   mock.reset()       puts every global back as this file left it (fakes and
--                      loaded addon code go) and clears frames, timers, combat
--                      and the clock, so a test can load the addon again for
--                      another client in the same Lua state.
--
-- Frames record what is done to them, in plain fields a test can read:
--   name, kind, template, parent, shown, points (each SetPoint's arguments, in
--   order), allPoints (SetAllPoints' target), width, height, attributes, scripts,
--   events, unitEvents (event = first unit), text, file (SetTexture), atlas,
--   font (SetFontObject), layer, strata, level, scrollFrame (for a scroll child),
--   isRegion (textures and font strings), secure (made from a Secure* template).
-- Show fires OnShow and Hide fires OnHide when the shown state changes.
-- Any other method a test hasn't defined is a no-op that returns nothing;
-- lowercase keys that aren't set read as nil, as on a real frame.
--
-- Protected frames (those made from a template whose name has "Secure") follow
-- the client's rules, and break the test with an error when code doesn't:
--   * in combat (mock.combat(true)): no SetAttribute, Show, Hide, SetShown,
--     SetPoint, SetAllPoints, ClearAllPoints, SetSize, SetWidth, SetHeight or
--     SetParent;
--   * never anchored, through any chain of anchors, parents of unanchored points
--     or scroll frames, to a texture or font string.
local mock = {}

local function noop() end

-- Clients ----------------------------------------------------------------

mock.CLIENTS = { "VANILLA", "TBC", "MOP", "FOREVER", "RETAIL" }
mock.PROFILES = {
    VANILLA = { interface = 11509, toc = "ScarletUI-Vanilla.toc" },
    TBC = { interface = 20506, toc = "ScarletUI-TBC.toc" },
    MOP = { interface = 50504, toc = "ScarletUI-Mists.toc" },
    FOREVER = { interface = 16001, toc = "ScarletUI-Camelot.toc" },
    RETAIL = { interface = 120100, toc = "ScarletUI-Mainline.toc" },
}

-- Which client has which API, in mock.CLIENTS order. "y" has it, "n" lacks it.
-- A "?" marks a cell nothing in the repo settles (the code, its comments, the
-- tests or the commits): a guess from memory of the clients, to check in game
-- with /dump before relying on it. Only API the code gates on, or that differs
-- between clients, is listed; anything else is left as the test defines it.
-- Sources as of December 2026: 0f95fac (the aura, spell name, known, range and
-- usable APIs class buffs use exist on every client's UI source), AGENTS.md,
-- and the comments and tests named per row.
local API = {
    --                                        VANILLA TBC  MOP   FOREVER RETAIL
    -- Secret values: Forever (AGENTS.md).
    { "issecretvalue",                        "n?",   "n?", "n?", "y",    "y?" },
    -- Spells. Omen of Clarity is a passive on Mists and Retail (952ee6e);
    -- Reminders.lua asks C_Spell.IsSpellPassive, else IsPassiveSpell.
    { "C_Spell",                              "y",    "y",  "y",  "y",    "y" },
    { "C_Spell.GetSpellName",                 "y",    "y",  "y",  "y",    "y" },
    { "C_Spell.IsSpellInRange",               "y",    "y",  "y",  "y",    "y" },
    { "C_Spell.IsSpellUsable",                "y",    "y",  "y",  "y",    "y" },
    { "IsPlayerSpell",                        "y",    "y",  "y",  "y",    "y" },
    { "C_Spell.GetSpellTexture",              "y?",   "y?", "y?", "y?",   "y?" },
    { "C_Spell.GetSpellCooldown",             "y?",   "y?", "y?", "y",    "y?" }, -- Tracking.lua (Forever's is secret)
    { "C_Spell.IsSpellPassive",               "y?",   "y?", "y?", "y?",   "y?" },
    { "IsPassiveSpell",                       "y?",   "y?", "y?", "y?",   "n?" },
    { "GetSpellInfo",                         "y?",   "y?", "y?", "y?",   "n?" },
    { "IsUsableSpell",                        "y?",   "y?", "y?", "y?",   "n?" },
    { "IsSpellInRange",                       "y?",   "y?", "y?", "y?",   "n?" },
    { "C_SpellBook.IsSpellKnown",             "y?",   "y?", "y?", "y",    "y?" }, -- Gimmicks.lua, Forever only
    { "C_UnitAuras.GetAuraDataBySpellName",   "y",    "y",  "y",  "y",    "y" },
    { "C_UnitAuras.GetPlayerAuraBySpellID",   "y?",   "y?", "y?", "y",    "y?" }, -- Reminders.lua's Well Fed
    { "UnitBuff",                             "y",    "y",  "y",  "y?",   "n?" }, -- Nameplates.lua, unguarded
    -- Items, bags and bank.
    { "C_Item",                               "y",    "y",  "y",  "y",    "y" },  -- unguarded in ItemLevel.lua
    { "GetItemInfo",                          "y?",   "y?", "y?", "n?",   "n" },  -- Tooltips.lua: none on Mainline
    { "C_Container",                          "y",    "y",  "y",  "y?",   "y?" }, -- unguarded in Bag.lua
    { "C_Container.SetSortBagsRightToLeft",   "n",    "n",  "n",  "y",    "y" },  -- BagSort.lua
    { "C_Bank.FetchPurchasedBankTabIDs",      "n",    "n",  "n",  "y",    "y" },  -- BankCache.lua
    { "GetNumBankSlots",                      "y",    "y",  "y",  "n?",   "n?" }, -- BankCache.lua
    { "C_EquipmentSet",                       "n",    "n",  "y?", "y",    "y" },  -- ItemLevel.lua, SpecGearSets.lua
    { "C_TransmogOutfitInfo",                 "n?",   "n?", "n?", "y",    "y" },  -- Transmog.lua
    { "KEYRING_CONTAINER",                    "y",    "y",  "n?", "y?",   "n?" }, -- Bag.lua drops it from 5.0
    -- Professions: Mists has no skill list (Fishing.lua).
    { "GetProfessions",                       "n",    "n",  "y",  "y?",   "y?" },
    { "GetNumSkillLines",                     "y",    "y",  "n",  "y?",   "n?" },
    { "C_SkillInfo.GetSkillLineInfoByID",     "n",    "n",  "n?", "y",    "y?" }, -- module-loading.lua's Fishing
    { "C_TradeSkillUI",                       "y?",   "y?", "y?", "y",    "y?" },  -- CraftProfit.lua, Forever only
    -- Character, combat and UI.
    { "C_EditMode",                           "y",    "y",  "y",  "y",    "y" },  -- AGENTS.md, 6b46ce5
    { "GroupLootContainer",                   "y",    "y",  "y",  "y",    "y" },  -- bbff761
    { "GetActionBarToggles",                  "y",    "y",  "y",  "y",    "y" },  -- Options.lua
    { "C_NamePlate",                          "y",    "y",  "y",  "y",    "y?" }, -- unguarded in Nameplates.lua
    { "SwingTimerMainHandFrame",              "n?",   "n?", "n?", "y",    "n?" }, -- FrameTweaks.lua
    { "C_SwingTimer",                         "n?",   "n?", "n?", "y?",   "n?" },
    { "PlayerFrameManaBar",                   "y?",   "y?", "y?", "n",    "n?" }, -- FiveSecondRule.lua
    { "C_SpecializationInfo",                 "n?",   "n?", "y?", "y",    "y?" },  -- SpecGearSets.lua, Gimmicks.lua
    { "C_Traits",                             "n?",   "n?", "y?", "y",    "y?" },  -- Gimmicks.lua, Forever only
    { "C_TooltipInfo",                        "y?",   "y?", "y?", "y",    "y?" },  -- faedacc
    { "TooltipDataProcessor",                 "y?",   "y?", "y?", "y?",   "y?" },
    { "EventRegistry",                        "y?",   "y?", "y?", "y",    "y" },  -- CraftProfit.lua, ItemLevel.lua
    { "Menu",                                 "y?",   "y?", "y?", "y",    "y?" }, -- unit-menu.lua's Forever
    { "C_AddOns",                             "y",    "y",  "y",  "y",    "y" },  -- unguarded in CVars.lua
    { "IsAddOnLoaded",                        "y?",   "y?", "y?", "n?",   "n?" },
    { "C_CVar.GetCVarInfo",                   "y?",   "y?", "y?", "y?",   "y?" },
    { "GetMouseFoci",                         "y?",   "y?", "y?", "y?",   "y?" },
    { "GetMouseFocus",                        "n?",   "n?", "n?", "n?",   "n?" },
}
mock.API = {}
for _, row in ipairs(API) do
    mock.API[row[1]] = {}
    for index, client in ipairs(mock.CLIENTS) do mock.API[row[1]][client] = row[index + 1] end
end

function mock.has(client, name)
    local cell = mock.API[name] and mock.API[name][client]
    assert(cell, "mock.API has no entry for " .. name)
    return cell:sub(1, 1) == "y"
end

-- Reads or writes a dotted global ("C_Spell.GetSpellName").
local function Path(name)
    local space, field = name:match("^([^.]+)%.(.+)$")
    if not space then return _G, name end
    return _G[space], field
end

local stripped = {}
function mock.client(id)
    local profile = assert(mock.PROFILES[id], "unknown client " .. tostring(id))
    -- Whatever the previous call removed comes back first.
    for name, value in pairs(stripped) do
        local space, field = Path(name)
        if space then space[field] = value end
    end
    stripped = {}
    for name in pairs(mock.API) do
        if not mock.has(id, name) then
            local space, field = Path(name)
            if type(space) == "table" and space[field] ~= nil then
                stripped[name] = space[field]
                space[field] = nil
            end
        end
    end
    GetBuildInfo = function() return "mock", "0", "Dec 1 2026", profile.interface end
    return profile
end

-- Secret values -----------------------------------------------------------

local function SecretError() error("attempt to compare, measure or do arithmetic on a secret value", 2) end
mock.SECRET = setmetatable({}, {
    __lt = SecretError, __le = SecretError, __len = SecretError, __unm = SecretError,
    __add = SecretError, __sub = SecretError, __mul = SecretError, __div = SecretError,
    __mod = SecretError, __pow = SecretError,
    __tostring = function() return "<secret>" end,
})

-- Combat and timers -------------------------------------------------------

local combat, clock, timers = false, 0, {}

function mock.combat(on) combat = on and true or false end

local function Schedule(delay, fn, interval, iterations)
    local timer = { at = clock + delay, fn = fn, interval = interval, left = iterations }
    function timer.Cancel() timer.cancelled = true end
    function timer.IsCancelled() return timer.cancelled == true end
    timers[#timers + 1] = timer
    return timer
end

function mock.wait(seconds)
    local target = clock + seconds
    while true do
        local due, at
        for index, timer in ipairs(timers) do
            if not timer.cancelled and timer.at <= target and (not due or timer.at < timers[due].at) then
                due, at = index, timer.at
            end
        end
        if not due then break end
        local timer = table.remove(timers, due)
        clock = math.max(clock, at)
        if timer.interval and (not timer.left or timer.left > 1) then
            timer.left = timer.left and timer.left - 1
            timer.at = clock + math.max(timer.interval, 0.01)
            timers[#timers + 1] = timer
        end
        timer.fn(timer)
    end
    clock = target
    for index = #timers, 1, -1 do
        if timers[index].cancelled then table.remove(timers, index) end
    end
end

function mock.pending()
    local count = 0
    for _, timer in ipairs(timers) do if not timer.cancelled then count = count + 1 end end
    return count
end

-- Frames ------------------------------------------------------------------

mock.frames = {}
local Frame = {}

-- What a region's position hangs on: each anchor's target (the parent when a
-- point names none) and, for a scroll child, its ScrollFrame (SetScrollChild
-- and SetVerticalScroll are protected for that reason).
local function Anchors(f)
    local list = {}
    for _, point in ipairs(f.points or {}) do
        local target = point[2]
        if type(target) == "string" then target = _G[target] end
        list[#list + 1] = type(target) == "table" and target or f.parent
    end
    list[#list + 1] = f.allPoints
    list[#list + 1] = f.scrollFrame
    return list
end

-- The client's rule, from the owner's BugSack on Forever (v1.12.3): "Action
-- [SetPoint] failed because[Cannot anchor protected frames to regions]:
-- attempted from: Button:SetAllPoints". The overlay's target was a Button, but
-- its anchors led, through the list's ScrollFrame, to a texture. Protection
-- spreads to everything a protected frame is anchored to, and a texture or
-- font string can't be protected, so no protected frame may hang on one.
local function CheckAnchor(target, seen)
    seen = seen or {}
    if type(target) ~= "table" or seen[target] then return end
    seen[target] = true
    if target.isRegion then error("Action[SetPoint] failed because[Cannot anchor protected frames to regions]", 0) end
    for _, anchor in ipairs(Anchors(target)) do CheckAnchor(anchor, seen) end
end

local function Guard(self, method)
    if self.secure and combat then
        error(("blocked in combat: %s:%s on a protected frame"):format(tostring(self.name or self.kind), method), 3)
    end
end

local function Run(self, script, ...)
    local handler = self.scripts[script]
    if handler then return handler(self, ...) end
end

local methods = {}
function methods:GetName() return self.name end
function methods:GetObjectType() return self.kind end
function methods:IsObjectType(kind) return self.kind == kind end
function methods:GetParent() return self.parent end
function methods:SetParent(parent)
    Guard(self, "SetParent")
    if type(parent) == "string" then parent = _G[parent] end
    self.parent = parent
end
function methods:GetChildren()
    local list = {}
    for _, f in ipairs(mock.frames) do
        if f.parent == self and not f.isRegion then list[#list + 1] = f end
    end
    return unpack(list)
end
function methods:GetRegions()
    local list = {}
    for _, f in ipairs(mock.frames) do
        if f.parent == self and f.isRegion then list[#list + 1] = f end
    end
    return unpack(list)
end

function methods:Show()
    Guard(self, "Show")
    local was = self.shown
    self.shown = true
    if not was then Run(self, "OnShow") end
end
function methods:Hide()
    Guard(self, "Hide")
    local was = self.shown
    self.shown = false
    if was then Run(self, "OnHide") end
end
function methods:SetShown(shown)
    Guard(self, "SetShown")
    if shown then self:Show() else self:Hide() end
end
function methods:IsShown() return self.shown end
function methods:IsVisible()
    local f = self
    while f do
        if not f.shown then return false end
        f = f.parent
    end
    return true
end

function methods:SetPoint(...)
    Guard(self, "SetPoint")
    if self.secure then
        local target = select(2, ...)
        if type(target) == "string" then target = _G[target] end
        CheckAnchor(type(target) == "table" and target or self.parent)
    end
    self.points = self.points or {}
    self.points[#self.points + 1] = { ... }
end
function methods:SetAllPoints(target)
    Guard(self, "SetAllPoints")
    if type(target) == "string" then target = _G[target] end
    target = target or self.parent
    if self.secure then CheckAnchor(target) end
    self.points, self.allPoints = nil, target
end
function methods:ClearAllPoints()
    Guard(self, "ClearAllPoints")
    self.points, self.allPoints = nil, nil
end
function methods:GetPoint(index)
    local point = self.points and self.points[index or 1]
    if point then return unpack(point) end
end
function methods:GetNumPoints() return self.points and #self.points or (self.allPoints and 2 or 0) end
function methods:SetScrollChild(child) child.scrollFrame, self.scrollChild = self, child end
function methods:GetScrollChild() return self.scrollChild end

function methods:SetSize(width, height)
    Guard(self, "SetSize")
    self.width, self.height = width, height
end
function methods:SetWidth(width)
    Guard(self, "SetWidth")
    self.width = width
end
function methods:SetHeight(height)
    Guard(self, "SetHeight")
    self.height = height
end
function methods:GetWidth() return self.width or 0 end
function methods:GetHeight() return self.height or 0 end
function methods:GetSize() return self:GetWidth(), self:GetHeight() end

function methods:SetAttribute(key, value)
    Guard(self, "SetAttribute")
    self.attributes[key] = value
end
function methods:GetAttribute(key) return self.attributes[key] end

function methods:SetScript(script, handler) self.scripts[script] = handler end
function methods:GetScript(script) return self.scripts[script] end
function methods:HasScript() return true end
function methods:HookScript(script, hook)
    local original = self.scripts[script]
    self.scripts[script] = original and function(...) original(...); hook(...) end or hook
end
function methods:RegisterEvent(event) self.events[event] = true end
function methods:RegisterUnitEvent(event, unit) self.unitEvents[event] = unit or true end
function methods:UnregisterEvent(event) self.events[event], self.unitEvents[event] = nil, nil end
function methods:UnregisterAllEvents() self.events, self.unitEvents = {}, {} end
function methods:IsEventRegistered(event) return self.events[event] or self.unitEvents[event] ~= nil end

function methods:SetText(text) self.text = text end
function methods:GetText() return self.text end
function methods:SetFormattedText(format, ...) self.text = format:format(...) end
function methods:SetTexture(file) self.file = file end
function methods:GetTexture() return self.file end
function methods:SetAtlas(atlas, useSize)
    self.atlas = atlas
    local info = useSize and C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(atlas)
    if info then self.width, self.height = info.width, info.height end
end
function methods:GetAtlas() return self.atlas end
function methods:SetFontObject(font) self.font = font end
function methods:GetFontObject() return self.font end
function methods:SetFrameStrata(strata) self.strata = strata end
function methods:GetFrameStrata() return self.strata or "MEDIUM" end
function methods:SetFrameLevel(level) self.level = level end
function methods:GetFrameLevel() return self.level or 10 end
function methods:IsMouseOver() return false end
function methods:EnableMouse(on) self.mouse = on end
function methods:IsMouseEnabled() return self.mouse end
function methods:IsProtected() return self.secure, self.secure end

function methods:CreateTexture(name, layer) return mock.Frame("Texture", name, self, nil, layer) end
function methods:CreateFontString(name, layer) return mock.Frame("FontString", name, self, nil, layer) end
function methods:CreateMaskTexture(name, layer) return mock.Frame("MaskTexture", name, self, nil, layer) end
function methods:CreateLine(name, layer) return mock.Frame("Line", name, self, nil, layer) end
function methods:CreateAnimationGroup() return mock.Frame("AnimationGroup", nil, self) end
-- A button's normal, pushed and highlight textures: regions, made on first use.
for _, part in ipairs({ "Normal", "Pushed", "Highlight", "Disabled", "Checked" }) do
    local field = part:lower() .. "Texture"
    methods["Set" .. part .. "Texture"] = function(self, file)
        self[field] = self[field] or mock.Frame("Texture", nil, self)
        self[field].file = file
    end
    methods["Get" .. part .. "Texture"] = function(self) return self[field] end
end

Frame.__index = function(_, key)
    if methods[key] then return methods[key] end
    if type(key) == "string" and key:match("^%u") then return noop end
end

function mock.Frame(kind, name, parent, template, layer)
    if type(parent) == "string" then parent = _G[parent] end
    local f = setmetatable({
        kind = kind, name = name, parent = parent, template = template, layer = layer,
        shown = true, scripts = {}, events = {}, unitEvents = {}, attributes = {},
        isRegion = kind == "Texture" or kind == "FontString" or kind == "MaskTexture" or kind == "Line" or nil,
        secure = type(template) == "string" and template:find("Secure") ~= nil or nil,
    }, Frame)
    mock.frames[#mock.frames + 1] = f
    if name then _G[name] = f end
    return f
end

function mock.fire(event, ...)
    local unit = ...
    for _, f in ipairs(mock.frames) do
        local byUnit = f.unitEvents[event]
        if f.scripts.OnEvent and (f.events[event] or byUnit == true or byUnit ~= nil and byUnit == unit) then
            f.scripts.OnEvent(f, event, ...)
        end
    end
end

-- Globals -----------------------------------------------------------------

local function Install()
    combat, clock, timers, stripped = false, 0, {}, {}
    mock.frames = {}
    CreateFrame = function(kind, name, parent, template) return mock.Frame(kind, name, parent, template) end
    UIParent = mock.Frame("Frame", "UIParent")
    InCombatLockdown = function() return combat end
    issecretvalue = function(value) return value == mock.SECRET end
    GetTime = function() return clock end
    C_Timer = {
        After = function(delay, fn) Schedule(delay, fn) end,
        NewTimer = function(delay, fn) return Schedule(delay, fn) end,
        NewTicker = function(interval, fn, iterations) return Schedule(interval, fn, interval, iterations) end,
    }
    GetBuildInfo = function() return "mock", "0", "Dec 1 2026", mock.PROFILES.RETAIL.interface end
    hooksecurefunc = function(target, method, hook)
        if type(target) == "string" then target, method, hook = _G, target, method end
        local original = target[method]
        rawset(target, method, function(...)
            local results = { original(...) }
            hook(...)
            return unpack(results)
        end)
    end
end
Install()

-- The globals as this file left them, for mock.reset().
local snapshot = {}
for key, value in pairs(_G) do snapshot[key] = value end

function mock.reset()
    for key in pairs(_G) do
        if snapshot[key] == nil then _G[key] = nil end
    end
    for key, value in pairs(snapshot) do _G[key] = value end
    Install()
    for key in pairs(snapshot) do snapshot[key] = _G[key] end
end

return mock

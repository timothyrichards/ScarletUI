-- Shared WoW API mock for tests. Load it before anything else:
--
--   local mock = dofile("tests/mock.lua")
--
-- It defines these globals: CreateFrame, UIParent, InCombatLockdown,
-- issecretvalue (until mock.client removes it), GetTime, C_Timer (After,
-- NewTimer, NewTicker), GetBuildInfo, hooksecurefunc (a post-hook that refuses
-- a missing function, as the client's), geterrorhandler, WoW's xpcall (which
-- passes arguments on), and WoW's Lua helpers (strmatch, strsplit, strtrim,
-- strlenutf8, tinsert, wipe, tContains, ...). Everything else a test fakes
-- itself. The returned table:
--
--   mock.frames        every frame and region made, in order
--   mock.Frame(...)    the same as CreateFrame(kind, name, parent, template)
--   mock.templates[name] = function(frame) ... end  builds a Blizzard
--                      template's parts (children, mixin methods) on each frame
--                      made from it; mock.reset() clears them, keeping the
--                      built-in InsetFrameTemplate (every client has it)
--   mock.scanTooltip(Lines)  makes hidden tooltips (GameTooltipTemplate) readable, as
--                      code reads them on Era, TBC and Mists, which have no
--                      C_TooltipInfo: SetHyperlink(link) shows Lines(link), a list
--                      like C_TooltipInfo's data.lines, on the tooltip's named
--                      font strings. Call it after mock.reset()
--   mock.fire(event, ...)  calls OnEvent on every frame registered for it
--                      (unit events: only frames registered for that unit)
--   mock.combat(on)    switches InCombatLockdown. It sends no events: send
--                      PLAYER_REGEN_DISABLED first yourself, as the client does
--   mock.SECRET        a secret value: issecretvalue(mock.SECRET) is true,
--                      and comparing it, doing arithmetic on it or taking its
--                      length errors, as on Forever
--   mock.wait(seconds) moves GetTime on and runs the timers that fall due
--   mock.pending()     how many timers are still waiting
--   mock.measure(fn)   runs fn, one change (events, calls, mock.wait), and
--                      returns what it cost: { fired = { [name] = times },
--                      frames = { ms, ... }, longest = ms }. fired counts each
--                      call of a mock.Timed function and each mock.count(name)
--                      by name (unfired names read 0). frames holds each
--                      frame's time by debugprofilestop (fake it to simulate
--                      the clock): the test's code between mock.wait calls is a
--                      frame, and in mock.wait each batch of timers that fall
--                      due together is one, a timer made in a frame running in
--                      a later one, as C_Timer.After(0) does. A frame where
--                      nothing was timed, counted, fired or run is left out.
--                      Assert with it: one change, one refresh; every frame
--                      under budget.
--   mock.Timed         a drop-in ScarletUI.Timed (set ScarletUI.Timed = mock.Timed
--                      before setup) whose functions mock.measure counts by name
--   mock.count(name)   counts one `name` for mock.measure (a build, a redraw)
--   mock.simulate()    puts time on a simulated clock: debugprofilestop (so
--                      mock.measure's frames and the addon's own budgets) reads
--                      what the addon has cost, not the test's real run time.
--                      Each call in mock.COST costs its ms (widget methods, and
--                      the global API, wrapped by this call: make it after
--                      defining the fakes, before loading files that keep their
--                      own copy), and every 1000 Lua instructions run in the
--                      addon's files (Modules/*.lua, ScarletUI.lua) cost
--                      mock.LUA_COST. mock.simulate(false) or mock.reset() stops it
--   mock.COST[name]    what one call of a widget method or WoW API costs, in ms
--   mock.charge(ms)    adds to the simulated clock (a test's fake of something slow)
--   mock.blame = true  makes mock.measure's report also give blame: where the
--                      longest frame's cost went, as "Bag.lua:376 2.10 ms"
--                      lines by the addon line nearest each charge, most first
--   mock.errors        what reached geterrorhandler() (Ace's safecall around
--                      OnInitialize, OnEnable and callbacks), with tracebacks
--   mock.CLIENTS       { "VANILLA", "TBC", "MOP", "FOREVER", "RETAIL" }
--   mock.PROFILES[id]  { interface = 11509, toc = "ScarletUI-Vanilla.toc" }
--   mock.API           which client has which API (see the table below)
--   mock.has(id, name) whether client `id` has API `name` ("C_Spell.GetSpellName")
--   mock.client(id)    makes the globals look like that client: GetBuildInfo
--                      returns its interface, and every mock.API entry it lacks
--                      is set to nil. Define your fakes first, then call this,
--                      then load the addon files (they read the API on load).
--   mock.helpers()     gives the ScarletUI a test made up what it lacks of the real
--                      Modules/Helpers.lua (Pause and RunSlice, which Craft Profit
--                      needs): call it after setting ScarletUI
--   mock.professionsBook()  fakes Forever's profession window (ProfessionsFrame,
--                      EventRegistry, EventUtil, ...) for Craft Profit's tab on
--                      it: call it before ScarletUI:SetupCraftProfit(). Returns
--                      { frame, Open(), Close(), List() }: Open shows the window
--                      and clicks the Craft Profit tab. As in the client,
--                      TRADE_SKILL_SHOW puts the window's own page back, so
--                      Open again after it
--   mock.reset()       puts every global back as this file left it (fakes and
--                      loaded addon code go) and clears frames, timers, combat
--                      and the clock, so a test can load the addon again for
--                      another client in the same Lua state.
--
-- Frames record what is done to them, in plain fields a test can read:
--   name, kind, template, parent, shown, points (each SetPoint's arguments, in
--   order), allPoints (SetAllPoints' target), width, height, attributes, scripts,
--   events, unitEvents (event = first unit), text, file (SetTexture), atlas,
--   font (SetFontObject), color (SetColorTexture: r, g, b, a), textColor
--   (SetTextColor: r, g, b), layer (CreateTexture's or SetDrawLayer's), strata,
--   level (SetFrameLevel; GetFrameLevel derives an unset one from the parent,
--   or takes the parent's if a template sets useParentLevel), scrollFrame (for
--   a scroll child),
--   isRegion (textures and font strings), secure (made from a Secure* template).
-- Show fires OnShow and Hide fires OnHide when the shown state changes.
-- SetAttribute fires OnAttributeChanged(frame, key, value), as the client does.
-- Text measures 6 (mock.charWidth) by 12 per character and wraps at spaces to
-- a font string's width; frames sit at 0, 0 with scale 1.
-- Any other method a test hasn't defined whose name starts with a widget API
-- verb (Set, Get, Is, Enable, Register, Clear, Add, ...: see VERBS) is a no-op
-- that returns nothing; any other key that isn't set reads as nil, as on a
-- frame without that child or mixin method. Set a field to false to model a
-- frame without a verb method.
--
-- Protected frames (those made from a template whose name has "Secure") follow
-- the client's rules, and break the test with an error when code doesn't:
--   * in combat (mock.combat(true)): no SetAttribute, Show, Hide, SetShown,
--     SetPoint, SetAllPoints, ClearAllPoints, SetSize, SetWidth, SetHeight or
--     SetParent;
--     unless the code runs securely: mock.secure(fn, ...) runs fn as Blizzard's
--     secure code (a state driver tick, a secure template's event), and
--     mock.taint() taints it from that point on, as reading a value tainted
--     code stored would. A script runs with its caller's taint, except one the
--     template lists in frame.secureScripts: an OnAttributeChanged there runs
--     securely whoever set the attribute, as the client's attribute handlers
--     do. Any other script (an addon's) runs tainted. mock.isSecure() tells;
--   * never anchored, through any chain of anchors, parents of unanchored points
--     or scroll frames, to a texture or font string. Checked when the protected
--     frame is anchored and again whenever a frame on its chain is re-anchored,
--     re-parented or made a scroll child; the failing call errors and changes
--     nothing.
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
    { "SwingTimerOffHandFrame",               "n?",   "n?", "n?", "y",    "n?" },
    { "SwingTimerRangedFrame",                "n?",   "n?", "n?", "y",    "n?" },
    { "MicroMenu",                            "n?",   "n?", "n?", "y",    "y?" }, -- Options.lua: Forever's art
    { "CooldownViewerSettings",               "n?",   "n?", "n?", "y?",   "y?" },
    { "C_SwingTimer",                         "n?",   "n?", "n?", "y?",   "n?" },
    { "PlayerFrameManaBar",                   "y?",   "y?", "y?", "n",    "n?" }, -- FiveSecondRule.lua
    { "PlayerFrame_GetManaBar",               "n?",   "n?", "n?", "y?",   "y?" },
    { "C_SpecializationInfo",                 "n?",   "n?", "y?", "y",    "y?" },  -- SpecGearSets.lua, Gimmicks.lua
    { "C_Traits",                             "n?",   "n?", "y?", "y",    "y?" },  -- Gimmicks.lua, Forever only
    -- Blizzard's generated API docs (wow-ui-source, December 2026) list no C_TooltipInfo
    -- function for Era, TBC and Mists.
    { "C_TooltipInfo",                        "n",    "n",  "n",  "y",    "y" },
    { "TooltipDataProcessor",                 "y?",   "y?", "y?", "y?",   "y?" },
    { "EventRegistry",                        "y?",   "y?", "y?", "y",    "y" },  -- CraftProfit.lua, ItemLevel.lua
    { "Menu",                                 "y?",   "y?", "y?", "y",    "y?" }, -- unit-menu.lua's Forever
    { "C_AddOns",                             "y",    "y",  "y",  "y",    "y" },  -- unguarded in CVars.lua
    -- AddonCPU.lua: every client's Blizzard_AddOnList reads it (wow-ui-source, December 2026).
    { "C_AddOnProfiler",                      "y",    "y",  "y",  "y",    "y" },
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

-- mock.measure's state: the frame number now (a timer made in frame n runs in
-- n + 1 at the earliest), and while measuring, the report and the frame's start.
local frameNo, meter = 0, nil
-- While mock.blame is set and mock.measure runs: what this frame charged, by
-- the addon line (Modules/*.lua or ScarletUI.lua) nearest the call.
local blamed = nil

local function Busy() if meter then meter.busy = true end end

local function EndFrame()
    if meter and meter.start then
        local took = debugprofilestop() - meter.start
        if meter.busy then
            meter.frames[#meter.frames + 1] = took
            if took > meter.longest then meter.longest, meter.blame = took, blamed end
        end
    end
    frameNo = frameNo + 1
    if meter then meter.start, meter.busy = debugprofilestop(), false end
    blamed = meter and mock.blame and {} or nil
end

function mock.count(name)
    if meter then
        meter.fired[name] = meter.fired[name] + 1
        meter.busy = true
    end
end

-- Simulated cost: what a call costs in the client, a little over its usual
-- time on a fast PC. Widget methods always charge; global API once
-- mock.simulate() wraps it.
-- ponytail: flat guesses per call, not profiled; raise one if /sui perf in
-- game shows a handler this test passes taking longer.
mock.COST = {
    -- Layout and drawing (widget methods).
    SetPoint = 0.004, SetAllPoints = 0.004, ClearAllPoints = 0.002, SetSize = 0.003, SetWidth = 0.002,
    SetHeight = 0.002, SetParent = 0.004, Show = 0.003, Hide = 0.003, SetAttribute = 0.008,
    SetText = 0.003, SetFormattedText = 0.004, SetTexture = 0.002, SetAtlas = 0.003, SetTextColor = 0.001,
    GetChildren = 0.004,
    CreateFrame = 0.05, -- also each CreateTexture, CreateFontString, ...
    -- Items and bags.
    GetItemInfo = 0.006, ["C_Item.GetItemInfo"] = 0.006, GetItemInfoInstant = 0.003,
    ["C_Item.GetItemInfoInstant"] = 0.003, GetDetailedItemLevelInfo = 0.006, ["C_Item.GetDetailedItemLevelInfo"] = 0.006,
    ["C_Item.GetCurrentItemLevel"] = 0.006, GetItemCount = 0.008, ["C_Item.GetItemCount"] = 0.008,
    ["C_Container.GetContainerItemInfo"] = 0.006, ["C_Container.GetContainerItemLink"] = 0.003,
    ["C_Container.GetContainerItemID"] = 0.002, ["C_Container.GetContainerNumSlots"] = 0.001,
    GetInventoryItemLink = 0.003, GetInventoryItemID = 0.002,
    -- Tooltip scans build a whole tooltip's lines.
    ["C_TooltipInfo.GetBagItem"] = 0.08, ["C_TooltipInfo.GetHyperlink"] = 0.08, ["C_TooltipInfo.GetInventoryItem"] = 0.08,
    -- Professions: 400 recipes read in one go took 11 to 14 ms in game (tests/craft-profit-scan.lua).
    ["C_TradeSkillUI.GetRecipeInfo"] = 0.035, ["C_TradeSkillUI.GetRecipeSchematic"] = 0.05,
    -- Units and auras.
    ["C_UnitAuras.GetAuraDataByIndex"] = 0.004, ["C_UnitAuras.GetAuraDataBySpellName"] = 0.008,
}
local spent, simulating = 0, false
local function Addon(src) return src:find("^Modules[/\\]") ~= nil or src == "ScarletUI.lua" end
-- Only what the addon runs costs: a call with an addon line on the stack, not a
-- test's fake of Blizzard's code (a secure header laying out its buttons).
local function Charge(ms)
    if not simulating then return end
    for level = 3, 40 do
        local info = debug.getinfo(level, "Sl")
        if not info then return end
        if Addon(info.short_src) then
            spent = spent + ms
            if blamed then
                local site = info.short_src:match("[^/\\]+$") .. ":" .. info.currentline
                blamed[site] = (blamed[site] or 0) + ms
            end
            return
        end
    end
end
function mock.charge(ms) Charge(ms) end

-- The addon's own Lua: about 200 million instructions a second in the client.
mock.LUA_COST = 0.005 -- ms per 1000 instructions
local function LuaCost()
    local info = debug.getinfo(2, "S")
    if info and Addon(info.short_src) then Charge(mock.LUA_COST) end
end
local realClock, realCreate, realWrap
local wrapped = setmetatable({}, { __mode = "k" }) -- charging wrappers, so none is wrapped twice
local function Charged(name, fn)
    if wrapped[fn] then return fn end
    local charged = function(...)
        Charge(mock.COST[name])
        return fn(...)
    end
    wrapped[charged] = true
    return charged
end
function mock.simulate(on)
    if on == false then
        simulating = false
        if realClock then debugprofilestop, realClock = realClock, nil end
        if realCreate then coroutine.create, coroutine.wrap, realCreate, realWrap = realCreate, realWrap, nil, nil end
        debug.sethook()
        return
    end
    for name in pairs(mock.COST) do
        local space, field = name:match("^([^.]+)%.(.+)$")
        local owner = space and _G[space] or not space and _G
        field = field or name
        if type(owner) == "table" and type(owner[field]) == "function" then owner[field] = Charged(name, owner[field]) end
    end
    simulating = true
    realClock = realClock or debugprofilestop
    debugprofilestop = function() return spent end
    debug.sethook(LuaCost, "", 1000)
    -- A coroutine runs no Lua hook of its own thread's: each new one gets it.
    if not realCreate then
        realCreate, realWrap = coroutine.create, coroutine.wrap
        coroutine.create = function(fn)
            local co = realCreate(fn)
            debug.sethook(co, LuaCost, "", 1000)
            return co
        end
        coroutine.wrap = function(fn)
            local co = coroutine.create(fn)
            return function(...)
                local results = { coroutine.resume(co, ...) }
                if not results[1] then error(results[2], 2) end
                return unpack(results, 2)
            end
        end
    end
end

function mock.Timed(_, name, fn)
    return function(...)
        mock.count(name)
        return fn(...)
    end
end

function mock.measure(fn)
    assert(not meter, "mock.measure does not nest")
    meter = { fired = setmetatable({}, { __index = function() return 0 end }), frames = {}, longest = 0 }
    EndFrame()
    local ok, err = pcall(fn)
    EndFrame()
    local report = meter
    meter, blamed = nil, nil
    report.start, report.busy = nil, nil
    if report.blame then
        local sites = {}
        for site, ms in pairs(report.blame) do sites[#sites + 1] = { site, ms } end
        table.sort(sites, function(a, b) return a[2] > b[2] end)
        for i, entry in ipairs(sites) do sites[i] = ("%s %.2f ms"):format(entry[1], entry[2]) end
        report.blame = sites
    end
    if not ok then error(err, 0) end
    return report
end

local function Schedule(delay, fn, interval, iterations)
    Busy()
    local timer = { at = clock + delay, fn = fn, interval = interval, left = iterations, frame = frameNo + 1 }
    function timer.Cancel() timer.cancelled = true end
    function timer.IsCancelled() return timer.cancelled == true end
    timers[#timers + 1] = timer
    return timer
end

function mock.wait(seconds)
    local target = clock + seconds
    EndFrame() -- the test's code so far was a frame
    local frameAt = nil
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
        if frameAt and (clock > frameAt or timer.frame > frameNo) then EndFrame() end
        frameAt = clock
        if timer.interval and (not timer.left or timer.left > 1) then
            timer.left = timer.left and timer.left - 1
            timer.at = clock + math.max(timer.interval, 0.01)
            timer.frame = frameNo + 1
            timers[#timers + 1] = timer
        end
        Busy()
        timer.fn(timer)
    end
    if frameAt then EndFrame() end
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
mock.templates = {}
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

-- Whether `target` is on f's chain of anchors.
local function Reaches(f, target, seen)
    seen = seen or {}
    if type(f) ~= "table" or seen[f] then return false end
    seen[f] = true
    if f == target then return true end
    for _, anchor in ipairs(Anchors(f)) do
        if Reaches(anchor, target, seen) then return true end
    end
    return false
end

-- A plain frame a protected frame hangs on is protected too: when its anchors
-- change (SetPoint, SetAllPoints, SetParent, becoming a scroll child), every
-- protected frame whose chain reaches it is checked again, and a change that
-- would hang one on a region fails and is undone, as in the client.
local function Reanchor(self, change)
    local points, allPoints, parent, scrollFrame = self.points, self.allPoints, self.parent, self.scrollFrame
    change()
    if self.secure then return end
    for _, f in ipairs(mock.frames) do
        if f.secure and Reaches(f, self) then
            local ok, err = pcall(CheckAnchor, f)
            if not ok then
                self.points, self.allPoints, self.parent, self.scrollFrame = points, allPoints, parent, scrollFrame
                error(err, 0)
            end
        end
    end
end

local secure = false
function mock.secure(fn, ...)
    local outer = secure
    secure = true
    local results = { pcall(fn, ...) }
    secure = outer
    if not results[1] then error(results[2], 0) end
    return unpack(results, 2)
end
function mock.taint() secure = false end
function mock.isSecure() return secure end

local function Guard(self, method)
    if self.secure and combat and not secure then
        error(("blocked in combat: %s:%s on a protected frame"):format(tostring(self.name or self.kind), method), 3)
    end
end

local function Run(self, script, ...)
    local handler = self.scripts[script]
    if not handler then return end
    local outer = secure
    if not (self.secureScripts and self.secureScripts[script] == handler) then
        secure = false
    elseif script == "OnAttributeChanged" then
        secure = true
    end
    local results = { pcall(handler, self, ...) }
    secure = outer
    if not results[1] then error(results[2], 0) end
    return unpack(results, 2)
end

local methods = {}
function methods:GetName() return self.name end
function methods:GetObjectType() return self.kind end
function methods:IsObjectType(kind) return self.kind == kind end
function methods:GetParent() return self.parent end
function methods:SetParent(parent)
    Guard(self, "SetParent")
    if type(parent) == "string" then parent = _G[parent] end
    Reanchor(self, function() self.parent = parent end)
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

function methods:SetColorTexture(r, g, b, a) self.color = { r, g, b, a or 1 } end
function methods:SetPoint(...)
    Guard(self, "SetPoint")
    if self.secure then
        local target = select(2, ...)
        if type(target) == "string" then target = _G[target] end
        CheckAnchor(type(target) == "table" and target or self.parent)
    end
    local point = { ... }
    Reanchor(self, function()
        local points = {}
        for index, existing in ipairs(self.points or {}) do points[index] = existing end
        points[#points + 1] = point
        self.points = points
    end)
end
function methods:SetAllPoints(target)
    Guard(self, "SetAllPoints")
    if type(target) == "string" then target = _G[target] end
    target = target or self.parent
    if self.secure then CheckAnchor(target) end
    Reanchor(self, function() self.points, self.allPoints = nil, target end)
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
function methods:SetScrollChild(child)
    Reanchor(child, function() child.scrollFrame = self end)
    self.scrollChild = child
end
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
-- Text is measured at mock.charWidth (6) by 12 per character; frames sit at
-- 0, 0, unscaled. A font string with a width wraps at spaces, as the client
-- does: a line takes whole words while they fit, and its height is 12 per
-- line plus the spacing between lines.
mock.charWidth = 6
function methods:GetStringWidth() return #tostring(self.text or "") * mock.charWidth end
function methods:GetUnboundedStringWidth() return self:GetStringWidth() end
function methods:GetNumLines()
    local width, lines = self.width or 0, 0
    for paragraph in (tostring(self.text or "") .. "\n"):gmatch("([^\n]*)\n") do
        local used = nil
        lines = lines + 1
        for word in paragraph:gmatch("%S+") do
            local need = #word * mock.charWidth
            if used and width > 0 and used + mock.charWidth + need > width then
                lines, used = lines + 1, need
            else
                used = used and used + mock.charWidth + need or need
            end
        end
    end
    return lines
end
function methods:GetStringHeight()
    local lines = self:GetNumLines()
    return lines * 12 + (lines - 1) * (self.spacing or 0)
end
function methods:SetSpacing(spacing) self.spacing = spacing end
function methods:GetSpacing() return self.spacing or 0 end
function methods:GetLeft() return 0 end
function methods:GetBottom() return 0 end
function methods:GetRight() return self:GetWidth() end
function methods:GetTop() return self:GetHeight() end
function methods:GetCenter() return self:GetWidth() / 2, self:GetHeight() / 2 end
function methods:GetScale() return self.scale or 1 end
function methods:SetScale(scale) self.scale = scale end
function methods:GetEffectiveScale() return self.scale or 1 end
function methods:GetAlpha() return self.alpha or 1 end
function methods:SetAlpha(alpha) self.alpha = alpha end

function methods:SetAttribute(key, value)
    Guard(self, "SetAttribute")
    self.attributes[key] = value
    Run(self, "OnAttributeChanged", key, value)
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
function methods:SetDrawLayer(layer, subLevel) self.layer, self.subLevel = layer, subLevel end
function methods:SetFontObject(font) self.font = font end
function methods:SetTextColor(r, g, b) self.textColor = { r, g, b } end
function methods:GetFontObject() return self.font end
function methods:SetFrameStrata(strata) self.strata = strata end
function methods:GetFrameStrata() return self.strata or "MEDIUM" end
function methods:SetFrameLevel(level) self.level = level end
-- Unless set, a frame's level is its parent's plus one (its parent's if it
-- has useParentLevel, as some templates do); a region draws at its frame's.
function methods:GetFrameLevel()
    if self.level then return self.level end
    local parent = self.parent
    if type(parent) ~= "table" or not parent.GetFrameLevel then return 10 end
    return parent:GetFrameLevel() + ((self.isRegion or self.useParentLevel) and 0 or 1)
end
function methods:IsMouseOver() return false end
function methods:EnableMouse(on) self.mouse = on end
function methods:IsMouseEnabled() return self.mouse end
function methods:IsProtected() return self.secure, self.secure end

function methods:CreateTexture(name, layer, template) return mock.Frame("Texture", name, self, template, layer) end
function methods:CreateFontString(name, layer) return mock.Frame("FontString", name, self, nil, layer) end
function methods:CreateMaskTexture(name, layer) return mock.Frame("MaskTexture", name, self, nil, layer) end
function methods:CreateLine(name, layer) return mock.Frame("Line", name, self, nil, layer) end
function methods:CreateAnimationGroup() return mock.Frame("AnimationGroup", nil, self) end
function methods:CreateAnimation(kind) return mock.Frame(kind or "Animation", nil, self) end
-- A button's normal, pushed and highlight textures: regions, made on first use.
for _, part in ipairs({ "Normal", "Pushed", "Highlight", "Disabled", "Checked" }) do
    local field = part:lower() .. "Texture"
    methods["Set" .. part .. "Texture"] = function(self, file)
        self[field] = self[field] or mock.Frame("Texture", nil, self)
        self[field].file = file
    end
    methods["Get" .. part .. "Texture"] = function(self) return self[field] end
end

-- The widget API's verbs: any other method name starting with one is a no-op.
-- Other capitalized keys (children such as ScrollBar, mixin methods such as
-- EnumerateValidItems) read as nil, as on a frame without them.
local VERBS = {}
for verb in ([[Set Get Is Has Can Enable Disable Register Unregister Clear Start Stop Lock Unlock
    Raise Lower Add Remove Click Play Adjust Apply Release Num Fade]]):gmatch("%a+") do
    VERBS[verb] = true
end
for name in pairs(mock.COST) do
    if methods[name] then methods[name] = Charged(name, methods[name]) end
end

Frame.__index = function(_, key)
    if methods[key] then return methods[key] end
    if type(key) == "string" and VERBS[key:match("^%u%l+")] then return noop end
end

function mock.Frame(kind, name, parent, template, layer)
    if type(parent) == "string" then parent = _G[parent] end
    Charge(mock.COST.CreateFrame)
    local f = setmetatable({
        kind = kind, name = name, parent = parent, template = template, layer = layer,
        shown = true, scripts = {}, events = {}, unitEvents = {}, attributes = {},
        isRegion = kind == "Texture" or kind == "FontString" or kind == "MaskTexture" or kind == "Line" or nil,
        secure = type(template) == "string" and template:find("Secure") ~= nil or nil,
    }, Frame)
    mock.frames[#mock.frames + 1] = f
    if name then _G[name] = f end
    for part in tostring(template):gmatch("[^,%s]+") do
        if mock.templates[part] then mock.templates[part](f) end
    end
    return f
end

function mock.fire(event, ...)
    Busy()
    local unit = ...
    for _, f in ipairs(mock.frames) do
        local byUnit = f.unitEvents[event]
        if f.scripts.OnEvent and (f.events[event] or byUnit == true or byUnit ~= nil and byUnit == unit) then
            f.scripts.OnEvent(f, event, ...)
        end
    end
end

-- Globals -----------------------------------------------------------------

-- The error handler (geterrorhandler()), as the client's: it reports and the
-- caller carries on. Ace's safecall runs OnInitialize and OnEnable through it.
function mock.OnError(message)
    mock.errors[#mock.errors + 1] = debug.traceback(tostring(message), 2)
    return message
end

-- InsetFrameTemplate as every client builds it (SharedUIPanelTemplates.xml,
-- NineSliceLayouts.lua, NineSlice.lua on each branch of wow-ui-source): at its
-- parent's level, a Bg filling it on BACKGROUND, and a NineSlice frame, also at
-- that level, whose eight pieces get SetAtlas(name, true) on BORDER: each
-- corner in its corner, each edge between its two corners.
local function InsetFrameTemplate(f)
    f.useParentLevel = true
    f.Bg = f:CreateTexture(nil, "BACKGROUND")
    f.Bg:SetAllPoints()
    local nine = mock.Frame("Frame", nil, f)
    nine.useParentLevel = true
    nine:SetAllPoints()
    f.NineSlice = nine
    local function Piece(atlas, ...)
        local piece = nine:CreateTexture(nil, "BORDER")
        piece:SetAtlas(atlas, true)
        for i = 1, select("#", ...), 3 do
            local point, relative, relativePoint = select(i, ...)
            piece:SetPoint(point, relative, relativePoint)
        end
        return piece
    end
    local tl = Piece("UI-Frame-InnerTopLeft", "TOPLEFT", nine, "TOPLEFT")
    local tr = Piece("UI-Frame-InnerTopRight", "TOPRIGHT", nine, "TOPRIGHT")
    local bl = Piece("UI-Frame-InnerBotLeftCorner", "BOTTOMLEFT", nine, "BOTTOMLEFT")
    local br = Piece("UI-Frame-InnerBotRight", "BOTTOMRIGHT", nine, "BOTTOMRIGHT")
    Piece("_UI-Frame-InnerTopTile", "TOPLEFT", tl, "TOPRIGHT", "TOPRIGHT", tr, "TOPLEFT")
    Piece("_UI-Frame-InnerBotTile", "BOTTOMLEFT", bl, "BOTTOMRIGHT", "BOTTOMRIGHT", br, "BOTTOMLEFT")
    Piece("!UI-Frame-InnerLeftTile", "TOPLEFT", tl, "BOTTOMLEFT", "BOTTOMLEFT", bl, "TOPLEFT")
    Piece("!UI-Frame-InnerRightTile", "TOPRIGHT", tr, "BOTTOMRIGHT", "BOTTOMRIGHT", br, "TOPRIGHT")
end

local function Install()
    mock.simulate(false)
    combat, clock, timers, stripped, spent = false, 0, {}, {}, 0
    mock.frames, mock.templates = {}, { InsetFrameTemplate = InsetFrameTemplate }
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
    -- WoW's Lua aliases and helpers.
    strmatch, strfind, strsub, strlen, strlower, strupper, strrep, strbyte, strchar, format, gsub =
        string.match, string.find, string.sub, string.len, string.lower, string.upper, string.rep,
        string.byte, string.char, string.format, string.gsub
    tinsert, tremove, sort = table.insert, table.remove, table.sort
    floor, ceil, abs, max, min = math.floor, math.ceil, math.abs, math.max, math.min
    strtrim = function(s, chars)
        chars = chars and ("[" .. chars:gsub("[%]%%%-^]", "%%%0") .. "]") or "%s"
        return (s:gsub("^" .. chars .. "+", ""):gsub(chars .. "+$", ""))
    end
    strsplit = function(sep, s, limit)
        local parts, start = {}, 1
        while not limit or #parts < limit - 1 do
            local at = s:find(sep, start, true)
            if not at then break end
            parts[#parts + 1], start = s:sub(start, at - 1), at + #sep
        end
        parts[#parts + 1] = s:sub(start)
        return unpack(parts)
    end
    strlenutf8 = function(s) return (select(2, s:gsub("[^\128-\191]", ""))) end
    strjoin = function(sep, ...) return table.concat({ ... }, sep) end
    wipe = function(t) for key in pairs(t) do t[key] = nil end return t end
    tContains = function(t, value)
        for _, v in ipairs(t) do if v == value then return true end end
        return false
    end
    mock.errors = {}
    geterrorhandler = function() return mock.OnError end
    securecallfunction = function(fn, ...) return fn(...) end
    debugstack = function() return "" end
    debugprofilestop = function() return os.clock() * 1000 end
    hooksecurefunc = function(target, method, hook)
        if type(target) == "string" then target, method, hook = _G, target, method end
        local original = target[method]
        -- The client refuses to hook what isn't a function.
        if type(original) ~= "function" then error("hooksecurefunc: " .. tostring(method) .. " is not a function", 2) end
        rawset(target, method, function(...)
            local results = { original(...) }
            hook(...)
            return unpack(results)
        end)
    end
end
Install()

-- WoW's xpcall passes its extra arguments on to the function; Lua 5.1's doesn't.
local plainXpcall = xpcall
xpcall = function(fn, handler, ...)
    local args, count = { ... }, select("#", ...)
    return plainXpcall(function() return fn(unpack(args, 1, count)) end, handler)
end

-- The globals as this file left them, for mock.reset().
local snapshot = {}
for key, value in pairs(_G) do snapshot[key] = value end

function mock.helpers()
    local fake = ScarletUI
    ScarletUI = {}
    dofile("Modules/Helpers.lua")
    for key, value in pairs(ScarletUI) do
        if fake[key] == nil then fake[key] = value end
    end
    ScarletUI = fake
end

function mock.scanTooltip(Lines)
    mock.templates.GameTooltipTemplate = function(tip)
        local shown = {}
        function tip:SetOwner(owner) self.owner = owner end
        function tip:ClearLines() shown = {} end
        function tip:NumLines() return #shown end
        function tip:SetHyperlink(link)
            assert(self.owner, "a tooltip without an owner shows nothing")
            mock.charge(mock.COST["C_TooltipInfo.GetHyperlink"]) -- builds the same lines
            shown = Lines(link)
            for i, line in ipairs(shown) do
                local color = line.leftColor or { r = 1, g = 1, b = 1 }
                _G[self.name .. "TextLeft" .. i] = { GetText = function() return line.leftText end,
                    GetTextColor = function() return color.r, color.g, color.b end }
            end
        end
    end
end

-- The profession window (Blizzard_Professions on Forever), as far as Craft Profit's page uses it.
function mock.professionsBook()
    local callbacks = {}
    mock.templates.LargeSideTabButtonTemplate = function(f)
        f.Icon, f.SelectedTexture = mock.Frame("Texture", nil, f), mock.Frame("Texture", nil, f)
        f.SelectedTexture:Hide()
        f.SetCustomOnMouseUpHandler = function(self, handler) self.mouseUp = handler end
    end
    EventRegistry = { RegisterCallback = function(_, event, fn) callbacks[event] = fn end }
    EventUtil = { ContinueOnAddOnLoaded = function(_, fn) fn() end } -- already loaded
    RunNextFrame = function(fn) fn() end
    local tooltip = mock.Frame("GameTooltip")
    GetAppropriateTooltip = function() return tooltip end
    local frame = mock.Frame("Frame", "ProfessionsFrame", UIParent)
    ProfessionsFrame = frame
    frame:SetSize(668, 594)
    frame:Hide()
    frame.PortraitContainer = mock.Frame("Frame", nil, frame)
    frame.PortraitContainer:SetFrameLevel(400)
    frame.CraftingPage = mock.Frame("Frame", nil, frame)
    frame.CraftingPage.RankBar = mock.Frame("StatusBar", nil, frame.CraftingPage)
    frame.CraftingPage.RankBar.Border = mock.Frame("Texture", nil, frame.CraftingPage.RankBar)
    frame.ProfessionsOverviewTab = mock.Frame("Frame", nil, frame, "LargeSideTabButtonTemplate")
    frame.rightProfessionTabs = { mock.Frame("Frame", nil, frame, "LargeSideTabButtonTemplate") }
    frame.rightProfessionTabs[1].SelectedTexture:Show()
    local book = { frame = frame }
    function book.List()
        for _, f in ipairs(mock.frames) do
            if f.parent == ScarletUICraftProfitPage and f.rows then return f end
        end
    end
    function book.Open()
        if not frame:IsShown() then
            frame:Show()
            callbacks["ProfessionsFrame.Show"]()
        end
        if ScarletUICraftProfitPage:IsShown() then return end
        for _, f in ipairs(mock.frames) do
            if f.tooltipText == "Craft Profit" then f:mouseUp("LeftButton", true) end
        end
        -- The client runs a shown frame's children's OnShow too; frames here don't.
        local list = book.List()
        list.scripts.OnShow(list)
    end
    function book.Close()
        frame:Hide()
        callbacks["ProfessionsFrame.Hide"]()
    end
    return book
end

function mock.reset()
    for key in pairs(_G) do
        if snapshot[key] == nil then _G[key] = nil end
    end
    for key, value in pairs(snapshot) do _G[key] = value end
    Install()
    for key in pairs(snapshot) do snapshot[key] = _G[key] end
end

return mock

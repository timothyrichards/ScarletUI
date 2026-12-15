-- Run from the addon root: lua tests/taint-rules.lua
-- Scans every .lua file the TOCs load for code that taints Blizzard's UI:
--   * writing a global, or a field of a global table, that isn't ours
--     (PutItemInBag = function ... replaces Blizzard's function for every caller);
--   * referencing protected calls that only work from secure templates;
--   * UIDropDownMenu / EasyMenu / UnitPopup, which spread taint into Blizzard menus;
--   * reparenting a Blizzard frame (PartyFrame:SetParent(...)), which taints it
--     and everything anchored to it.
-- It reads Lua 5.1 bytecode from string.dump, so comments, strings in comments
-- and table-constructor fields (OnAccept = function) never cause false hits.

-- Globals and global tables that are ours, or that Blizzard expects addons to write.
local OWN = { ScarletUI = true, SlashCmdList = true, StaticPopupDialogs = true }
local function IsOwn(name)
    return OWN[name] or name:match("^ScarletUI") or name:match("^SLASH_SCARLETUI") or name:match("^BINDING_%u+_SCARLETUI")
end

local PROTECTED = { ClearOutfit = true, ChangeToOutfit = true, CastSpellByName = true, SetActiveSpecGroup = true, UseContainerItem = true }
-- Write Blizzard's chat frame tables (channelList, messageTypeList) or make the chat
-- frames write ChatTypeInfo from our call, or run our code inside the chat message
-- handler: every later message then runs tainted, and on Forever each one errors in
-- instances (HistoryKeeper.lua:9). Use the C chat window settings, or our own frame.
local CHAT = { ChatFrame_AddMessageGroup = true, ChatFrame_RemoveMessageGroup = true, ChatFrame_RemoveAllMessageGroups = true,
    ChatFrame_AddChannel = true, ChatFrame_RemoveChannel = true, ChatFrame_RemoveAllChannels = true,
    ChatFrame_AddMessageEventFilter = true, SetChatColorNameByClass = true }
local function IsMenu(s)
    return s:match("^UIDropDownMenu") or s:match("^EasyMenu") or s:match("^UnitPopup_")
end

-- Hits that are safe, keyed "file: rule name". Each needs a reason.
local ALLOWED = {
    -- The experimental Forever raid frames hide Blizzard's party and raid frames
    -- outside Edit Mode with a hidden-parent pattern (parents of ours on
    -- EditModeManagerFrame.Border, shown by Blizzard's code): once, out of combat, only
    -- when the player turned the switch on, and only after every name checked out.
    -- These are the only writes to Blizzard's protected frames in that module.
    ["Modules/RaidFrames.lua: reparent PartyFrame"] = true,
    ["Modules/RaidFrames.lua: reparent CompactRaidFrameContainer"] = true,
}

-- Lua 5.1 bytecode reader -------------------------------------------------
local function Reader(s)
    local pos, sizeT = 13, s:byte(9)
    assert(s:sub(1, 4) == "\27Lua" and s:byte(5) == 0x51 and s:byte(7) == 1, "not little-endian Lua 5.1 bytecode")
    assert(s:byte(8) == 4 and s:byte(10) == 4 and s:byte(11) == 8, "unexpected bytecode sizes")
    local r = {}
    function r.byte() pos = pos + 1; return s:byte(pos - 1) end
    function r.int(n)
        local a, b, c, d = s:byte(pos, pos + 3)
        for i = pos + 4, pos + (n or 4) - 1 do assert(s:byte(i) == 0, "size_t too large") end
        pos = pos + (n or 4)
        return a + b * 256 + c * 65536 + d * 16777216
    end
    function r.str()
        local n = r.int(sizeT)
        if n == 0 then return nil end
        pos = pos + n
        return s:sub(pos - n, pos - 2)
    end
    function r.skip(n) pos = pos + n end
    return r
end

local function ReadFunction(r)
    local f = { code = {}, k = {}, p = {}, lines = {} }
    r.str(); r.int(); r.int()
    f.nups = r.byte(); r.byte(); r.byte(); r.byte()
    for i = 1, r.int() do f.code[i] = r.int() end
    for i = 1, r.int() do
        local t = r.byte()
        if t == 1 then r.skip(1) elseif t == 3 then r.skip(8) elseif t == 4 then f.k[i - 1] = r.str() end
    end
    for i = 1, r.int() do f.p[i - 1] = ReadFunction(r) end
    for i = 1, r.int() do f.lines[i] = r.int() end
    for _ = 1, r.int() do r.str(); r.int(); r.int() end
    for _ = 1, r.int() do r.str() end
    return f
end

-- Ops that never write register A, so they can't clobber a tracked global.
local NO_WRITE = { [7] = 1, [8] = 1, [9] = 1, [22] = 1, [23] = 1, [24] = 1, [25] = 1, [26] = 1, [29] = 1, [30] = 1, [34] = 1, [35] = 1 }
local GETGLOBAL, SETGLOBAL, SETTABLE, SELF, CLOSURE = 5, 7, 9, 11, 36

local function Check(f, report)
    for _, s in pairs(f.k) do
        if PROTECTED[s] then report("protected call", s) end
        if IsMenu(s) then report("menu API", s) end
        if CHAT[s] then report("chat taint", s) end
    end
    local fromGlobal = {} -- register -> global name it was loaded from
    local i = 1
    while i <= #f.code do
        local ins = f.code[i]
        local op, a = ins % 64, math.floor(ins / 64) % 256
        local bx = math.floor(ins / 16384)
        local line = f.lines[i]
        if op == SETGLOBAL and not IsOwn(f.k[bx]) then
            report("global write", f.k[bx], line)
        elseif op == SETTABLE and fromGlobal[a] and not IsOwn(fromGlobal[a]) then
            local b = math.floor(ins / 8388608)
            report("global write", fromGlobal[a] .. "." .. tostring(b >= 256 and f.k[b - 256] or "?"), line)
        elseif op == SELF then -- R(A) := R(B)[RK(C)], the method lookup of B:C(...)
            local b, c = math.floor(ins / 8388608), math.floor(ins / 16384) % 512
            if c >= 256 and f.k[c - 256] == "SetParent" and fromGlobal[b] and not IsOwn(fromGlobal[b]) then
                report("reparent", fromGlobal[b], line)
            end
        end
        if op == GETGLOBAL then
            fromGlobal[a] = f.k[bx]
        elseif not NO_WRITE[op] then
            for reg in pairs(fromGlobal) do if reg >= a then fromGlobal[reg] = nil end end
        end
        if op == CLOSURE then i = i + f.p[bx].nups end -- skip upvalue pseudo-instructions
        i = i + 1
    end
    for _, p in pairs(f.p) do Check(p, report) end
end

local function Scan(source, name)
    local hits = {}
    local chunk = assert(loadstring(source, "@" .. name))
    Check(ReadFunction(Reader(string.dump(chunk))), function(rule, what, line)
        hits[#hits + 1] = { key = name .. ": " .. rule .. " " .. what, line = line }
    end)
    return hits
end

-- The rules must catch the override this test was written for, and pass its fix.
local function Keys(hits) local t = {} for _, h in ipairs(hits) do t[#t + 1] = h.key end return table.concat(t, "\n") end
assert(Keys(Scan("local o = PutItemInBag\nPutItemInBag = function(slot) o(slot) end", "x")) == "x: global write PutItemInBag")
assert(Keys(Scan("GameTooltip.SetItem = function() end", "x")) == "x: global write GameTooltip.SetItem")
assert(Keys(Scan("local t = { OnAccept = function() end }\nScarletUI.x = 1\nStaticPopupDialogs.X = t\nSlashCmdList.X = print\nSLASH_SCARLETUI1 = '/sui'", "x")) == "")
assert(Keys(Scan("-- CastSpellByName in a comment\nlocal f = CreateFrame('Frame', nil, nil, 'UIDropDownMenuTemplate')\nC_Container.UseContainerItem(0, 1)", "x"))
    == "x: menu API UIDropDownMenuTemplate\nx: protected call UseContainerItem")
assert(Keys(Scan("PartyFrame:SetParent(UIParent)\nlocal f = CreateFrame('Frame')\nf:SetParent(PartyFrame)\nScarletUIFrame:SetParent(UIParent)", "x"))
    == "x: reparent PartyFrame")
assert(Keys(Scan("ChatFrame_RemoveChannel(ChatFrame1, 'Trade')\nRemoveChatWindowChannel(1, 'Trade')", "x")) == "x: chat taint ChatFrame_RemoveChannel")

-- Every .lua file any TOC loads.
local files, seen = {}, {}
for _, toc in ipairs({ "Mainline", "Camelot", "Vanilla", "TBC", "Mists" }) do
    for line in io.lines("ScarletUI-" .. toc .. ".toc") do
        local path = line:match("^%s*([^#]-%.lua)%s*$")
        if path then
            path = path:gsub("\\", "/")
            if not seen[path] then seen[path] = true; files[#files + 1] = path end
        end
    end
end
assert(seen["ScarletUI.lua"] and seen["Modules/Bag.lua"], "TOC file list looks wrong")

local failures, used = {}, {}
for _, path in ipairs(files) do
    local file = assert(io.open(path, "rb"))
    local source = file:read("*a")
    file:close()
    for _, hit in ipairs(Scan(source, path)) do
        if ALLOWED[hit.key] then
            used[hit.key] = true
        else
            failures[#failures + 1] = hit.key .. (hit.line and (" (line " .. hit.line .. ")") or "")
        end
    end
end
for key in pairs(ALLOWED) do
    if not used[key] then failures[#failures + 1] = "stale allow-list entry: " .. key end
end
assert(#failures == 0, "taint rules broken:\n" .. table.concat(failures, "\n"))
print("taint-rules ok", #files .. " files")

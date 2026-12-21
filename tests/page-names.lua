-- Run from the addon root: python tools/run-tests.py
-- Settings paths in player-facing strings name real pages: in every .lua file the TOCs
-- load, a quoted string's "/sui > X" (and "go to X" in a string that mentions /sui) must
-- name X as a page of the /sui window. Pages come from NAV in Modules/SettingsFrame.lua,
-- named as the window names them (see Entries there and tests/settings-tabs.lua): an
-- entry's `name`, else its first group's own name, found here in the source because the
-- live options need every module loaded. A merged page's tab names count too.
-- Comments and long-bracket strings aren't checked; markdown (AGENTS.md) isn't read.

local function Read(path)
    local f = assert(io.open(path, "rb"))
    local text = f:read("*a")
    f:close()
    return text
end

-- Every .lua file any TOC loads.
local files, seen, source = {}, {}, {}
for _, toc in ipairs({ "Mainline", "Camelot", "Vanilla", "TBC", "Mists" }) do
    for line in io.lines("ScarletUI-" .. toc .. ".toc") do
        local path = line:match("^%s*([^#]-%.lua)%s*$")
        if path then
            path = path:gsub("\\", "/")
            if not seen[path] then
                seen[path] = true
                files[#files + 1] = path
                source[#source + 1] = Read(path)
            end
        end
    end
end
assert(seen["Modules/SettingsFrame.lua"] and seen["Modules/Options.lua"], "TOC file list looks wrong")
source = table.concat(source, "\n")

-- NAV is plain literals: load its text.
local nav = Read("Modules/SettingsFrame.lua"):match("\nlocal NAV = (%b{})")
local NAV = assert(loadstring("return " .. assert(nav, "NAV not found")))()

-- A group's own name: `key = {` then `name = "..."`, or `key = ...:GetXPage(` then the
-- name of the table that function returns.
local function GroupName(path)
    local key = path:match("([^.]+)$")
    local name = source:match("%f[%w]" .. key .. " = {%s*\n%s*name = \"([^\"]+)\"")
    if name then return name end
    local getter = assert(source:match("%f[%w]" .. key .. " = [^\n]-:(Get%w+)%("), "no group for " .. path)
    local at = assert(source:find("function ScarletUI:" .. getter .. "(", 1, true), "no " .. getter)
    -- Its `return {`, or `return page` of an earlier `local page = {`.
    local returned = assert(source:match("\n    return (%w*)", at), "no return in " .. getter)
    local open = "\n    " .. (returned == "" and "return {" or "local " .. returned .. " = {")
    local from = assert(source:find(open, at, true), "no table in " .. getter)
    return assert(source:match("^\r?\n        name = \"([^\"]+)\"", from + #open), "no name in " .. getter)
end

local pages = {}
for _, spec in ipairs(NAV) do
    if not spec.header then
        pages[spec.name or GroupName(spec[1])] = true
        for _, tab in ipairs(spec.tabs or {}) do pages[tab.name or GroupName(tab[1])] = true end
    end
end
for _, name in ipairs({ "Action Bars", "Chat", "Gimmicks", "Nameplates", "Reminders", "Leveling", "Tooltips",
    "Combat", "Timers", "Stat Display", "Game Settings", "Layout", "Scarlet UI" }) do
    assert(pages[name], "page names look wrong: no " .. name)
end

-- The page a path in `s` names, up to " > " or punctuation.
local function Paths(s)
    local found = {}
    local function Take(rest) found[#found + 1] = rest:match("^(.-)%s*>") or rest:match("^([^,.;:!?)\\]*)") end
    for rest in s:gmatch("/sui > ([^\n]*)") do Take(rest) end
    if s:find("/sui", 1, true) then
        for rest in s:gmatch("go to ([^\n]*)") do Take(rest) end
    end
    return found
end

-- Calls report(line, page) for each unknown page named in a quoted string.
local function Scan(text, report)
    local i, line, n = 1, 1, #text
    local function LongBracket(at)
        local eq = text:match("^%[(=*)%[", at)
        if not eq then return nil end
        local _, close = text:find("]" .. eq .. "]", at, true)
        return (close or n) + 1
    end
    local function Advance(to)
        local _, breaks = text:sub(i, to - 1):gsub("\n", "")
        line, i = line + breaks, to
    end
    while i <= n do
        local c = text:sub(i, i)
        if text:sub(i, i + 1) == "--" then
            Advance(LongBracket(i + 2) or (text:find("\n", i, true) or n + 1))
        elseif c == "[" and LongBracket(i) then
            Advance(LongBracket(i))
        elseif c == '"' or c == "'" then
            local j = i + 1
            while j <= n do
                local d = text:sub(j, j)
                if d == c or d == "\n" then break end
                if d == "\\" then j = j + 1 end
                j = j + 1
            end
            for _, page in ipairs(Paths(text:sub(i + 1, j - 1))) do
                if not pages[page] then report(line, page) end
            end
            Advance(j + 1)
        else
            Advance(text:find("[%-%[\"']", i + 1) or n + 1)
        end
    end
end

local function Problems(path, text)
    local problems = {}
    Scan(text, function(num, page)
        problems[#problems + 1] = ("%s:%d: \"%s\" isn't a settings page"):format(path, num, page)
    end)
    return problems
end

-- The check catches what it should.
local fake = table.concat({
    'Print("Turn it on in /sui > Gimmicks.")',
    'Print("Turn it on in /sui > Made Up Page > Thing.")',
    '-- "/sui > Comment Page" is a comment',
    'local t = "open /sui, go to Game Settings, and turn off X" .. "go to the trainer"',
    'local u = "open /sui, go to Nowhere, then"',
    'local v = "/sui > Combat > Timers" w = [[/sui > Long Bracket]]',
}, "\r\n")
local got = Problems("X.lua", fake)
assert(#got == 2 and got[1]:find("X.lua:2: \"Made Up Page\"", 1, true) and got[2]:find("X.lua:5: \"Nowhere\"", 1, true),
    table.concat(got, "\n"))

local problems = {}
for _, path in ipairs(files) do
    for _, p in ipairs(Problems(path, Read(path))) do problems[#problems + 1] = p end
end
assert(#problems == 0, "\n" .. table.concat(problems, "\n"))
print("page-names ok", #files .. " files")

-- Run from the addon root: python tools/run-tests.py
-- Mechanical checks on the text of every .lua file the TOCs load and every test file:
--   * a backslash in a quoted string that isn't a Lua 5.1 escape (\n \t \r \a \b \f \v
--     \\ \" \' a digit or a line break): "Interface\COMMON\Indicator-Yellow" loads as
--     "InterfaceCOMMONIndicator-Yellow", a texture that doesn't exist, and the mocks
--     don't load textures;
--   * an "Interface\" path with a single backslash, also where the escape happens to be
--     valid ("Interface\buttons" is a backspace);
--   * mixed line endings, or endings other than the folder's convention (EOL below), so
--     an editor that writes LF can't turn a 20-line change into a whole-file diff;
--   * io.popen or os.execute in a test: tests never shell out (no git, no shell).
-- Long-bracket strings ([[...]]) and comments take backslashes literally and aren't checked.
-- tools/run-tests.py passes TEST_FILES (every tests/**/*.lua): Lua can't list a folder.

-- Line endings each folder uses (every .lua file is CRLF today; .gitattributes keeps it so).
local EOL = { ["."] = "CRLF", Modules = "CRLF", tests = "CRLF", ["tests/fixtures"] = "CRLF" }

-- Scans Lua source. Calls report(line, message) for each bad string and each shell-out
-- when `shell` is set.
local VALID = { n = 1, t = 1, r = 1, a = 1, b = 1, f = 1, v = 1, ["\\"] = 1, ['"'] = 1, ["'"] = 1, ["\n"] = 1, ["\r"] = 1 }
local function Scan(text, report, shell)
    local i, line, n = 1, 1, #text
    local code = {} -- the source with strings and comments taken out, for the shell check
    -- Moves to `to`, counting the line breaks passed; a skipped string or comment leaves
    -- its line breaks in `code`, so the shell check's line numbers match the file.
    local function Advance(to, skipped)
        local _, breaks = text:sub(i, to - 1):gsub("\n", "")
        if skipped then code[#code + 1] = ("\n"):rep(breaks) end
        line, i = line + breaks, to
    end
    local function LongBracket(at) -- end of a [==[ ... ]==] starting at `at`, or nil
        local eq = text:match("^%[(=*)%[", at)
        if not eq then return nil end
        local _, close = text:find("]" .. eq .. "]", at, true)
        return (close or n) + 1
    end
    while i <= n do
        local c = text:sub(i, i)
        if text:sub(i, i + 1) == "--" then
            Advance(LongBracket(i + 2) or (text:find("\n", i, true) or n + 1), true)
        elseif c == "[" and LongBracket(i) then
            code[#code + 1] = '""'
            Advance(LongBracket(i), true)
        elseif c == '"' or c == "'" then
            local start, j = line, i + 1
            while j <= n do
                local d = text:sub(j, j)
                if d == c or d == "\n" then break end
                if d == "\\" then
                    local e = text:sub(j + 1, j + 1)
                    if not VALID[e] and not e:match("%d") then
                        local _, breaks = text:sub(i, j):gsub("\n", "")
                        report(start + breaks, ("bad escape \\%s in a string"):format(e))
                    end
                    j = j + (text:sub(j + 1, j + 2) == "\r\n" and 2 or 1)
                end
                j = j + 1
            end
            -- A path starts the string, follows a non-letter, or follows |T (a texture in text).
            local body = " " .. text:sub(i + 1, j - 1)
            if body:find("[^%a]Interface\\[^\\]") or body:find("|TInterface\\[^\\]") then
                report(start, "Interface path with a single backslash")
            end
            code[#code + 1] = '""'
            Advance(j + 1, true)
        else
            local j = text:find("[%-%[\"']", i + 1) or n + 1
            code[#code + 1] = text:sub(i, j - 1)
            Advance(j)
        end
    end
    if shell then
        local num = 0
        for codeLine in (table.concat(code) .. "\n"):gmatch("([^\n]*)\n") do
            num = num + 1
            for name, call in pairs({ ["io.popen"] = "io%s*%.%s*popen", ["os.execute"] = "os%s*%.%s*execute" }) do
                if codeLine:find(call) then report(num, name .. ": tests never shell out") end
            end
        end
    end
end

-- "CRLF", "LF", "mixed" or nil (no line breaks).
local function Endings(text)
    local _, all = text:gsub("\n", "")
    local _, crlf = text:gsub("\r\n", "")
    if all == 0 then return nil end
    return crlf == all and "CRLF" or crlf == 0 and "LF" or "mixed"
end

local function Check(path, text, shell, problems)
    Scan(text, function(num, message) problems[#problems + 1] = ("%s:%d: %s"):format(path, num, message) end, shell)
    local endings, folder = Endings(text), path:match("^(.*)/") or "."
    if endings == "mixed" then
        problems[#problems + 1] = path .. ": mixed line endings"
    elseif endings and endings ~= EOL[folder] then
        problems[#problems + 1] = ("%s: %s line endings, %s uses %s"):format(path, endings, folder, tostring(EOL[folder]))
    end
end

local function Problems(path, text, shell)
    local problems = {}
    Check(path, text, shell, problems)
    return problems
end

-- The checks catch what they should (fixtures; long brackets keep these backslashes literal).
local function Expect(problems, ...)
    local want = { ... }
    assert(#problems == #want, ("expected %d problems, got %d:\n%s"):format(#want, #problems, table.concat(problems, "\n")))
    for k, w in ipairs(want) do assert(problems[k]:find(w, 1, true), problems[k] .. " should say " .. w) end
end
local function CRLF(s) return (s:gsub("\n", "\r\n")) end
Expect(Problems("Modules/X.lua", [==[icon:SetTexture("Interface\COMMON\Indicator-Yellow")]==] .. "\r\n"),
    "X.lua:1: bad escape \\C", "X.lua:1: bad escape \\I", "X.lua:1: Interface path")
Expect(Problems("Modules/X.lua", CRLF[==[a = 1
b = 'Interface\buttons\x'
c = "\n\t\\\"\'\065 ok\
still ok"
d = "Interface\\Buttons\\UI-Quickslot2" -- "Interface\Comment" isn't code
e = [[Interface\Long\Bracket]] f = [=[\q]=]
--[[ "\q" ]] g = "\q"
h = "Reload the interface\n" i = "|TInterface\buttons:0|t"]==]),
    "X.lua:2: bad escape \\x", "X.lua:2: Interface path", "X.lua:7: bad escape \\q", "X.lua:8: Interface path")
Expect(Problems("Modules/X.lua", "a = 1\r\nb = 2\n"), "X.lua: mixed line endings")
Expect(Problems("tests/x.lua", "a = 1\nb = 2\n"), "x.lua: LF line endings, tests uses CRLF")
Expect(Problems("tests/x.lua", CRLF[==[local p = io.popen("git show v1.0:x")
os.execute("dir") -- io.popen in a comment is fine
local s = "io.popen in a string is fine"
local q = io . popen
--[[ a long
comment ]] local t = "split \
string"
os.execute()]==], true),
    "x.lua:1: io.popen", "x.lua:2: os.execute", "x.lua:4: io.popen", "x.lua:8: os.execute")
Expect(Problems("Modules/X.lua", 'local p = io.popen("x")\r\n')) -- only tests are held to that

-- Every .lua file any TOC loads, and every test.
local files, seen = {}, {}
local function Add(path, shell)
    path = path:gsub("\\", "/")
    if not seen[path] then seen[path] = true; files[#files + 1] = { path = path, shell = shell } end
end
for _, toc in ipairs({ "Mainline", "Camelot", "Vanilla", "TBC", "Mists" }) do
    for line in io.lines("ScarletUI-" .. toc .. ".toc") do
        local path = line:match("^%s*([^#]-%.lua)%s*$")
        if path then Add(path) end
    end
end
assert(seen["ScarletUI.lua"] and seen["Modules/Bag.lua"], "TOC file list looks wrong")
assert(type(TEST_FILES) == "table", "run this through tools/run-tests.py, which passes TEST_FILES")
for _, path in ipairs(TEST_FILES) do Add(path, true) end
assert(seen["tests/source-lint.lua"] and seen["tests/mock.lua"], "TEST_FILES looks wrong")

local problems = {}
for _, file in ipairs(files) do
    local f = assert(io.open(file.path, "rb"))
    Check(file.path, f:read("*a"), file.shell, problems)
    f:close()
end
assert(#problems == 0, "\n" .. table.concat(problems, "\n"))
print("source-lint ok", #files .. " files")

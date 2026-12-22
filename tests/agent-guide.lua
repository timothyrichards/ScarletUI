-- Run from the addon root: python tools/run-tests.py
-- AGENTS.md holds all project rules and doesn't ship to players. Claude Code reads it
-- by itself only while there is no CLAUDE.md, so a merge must not bring that file back.
local file = io.open("CLAUDE.md")
if file then file:close() end
assert(not file, "CLAUDE.md is back: move its rules into AGENTS.md and delete it")
local ignored
for line in io.lines(".pkgmeta") do
    if line:match("^    %- AGENTS%.md%s*$") then ignored = true end
end
assert(ignored, ".pkgmeta must ignore AGENTS.md")
print("agent-guide ok")

# Runs the tests named, as tests/cvars.lua, cvars.lua or cvars, each in a fresh Lua 5.1 state:
#   python tools/run-tests.py cvars welcome
# or every tests/*.lua, as only tools/release.py does:
#   python tools/run-tests.py
# Argus runs the tests related to a change, by their paths. The last line says how many ran and passed.
# Needs lupa (pip install lupa): there is no lua.exe here. Some tests load the gitignored
# Libs folder; a worktree without one reads the main checkout's in place, copying nothing.
import glob, os, sys, time

try:
    import lupa.lua51 as lua
except ImportError:
    sys.exit("lupa is missing: pip install lupa")

os.chdir(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))


def find_libs():
    # The Libs folder to read, or None: this checkout's own, else the main checkout's.
    roots = ["."]
    if os.path.isfile(".git"):  # a worktree: the file names its folder in the main checkout's .git
        with open(".git", encoding="utf-8") as f:
            git_dir = f.read().strip().removeprefix("gitdir: ")
        with open(os.path.join(git_dir, "commondir"), encoding="utf-8") as f:
            roots.append(os.path.dirname(os.path.abspath(os.path.join(git_dir, f.read().strip()))))
    for root in roots:
        if os.path.isfile(os.path.join(root, "Libs/LibStub/LibStub.lua")):
            return os.path.join(root, "Libs").replace("\\", "/")
    return None


# Sends a test's reads of Libs/... to the folder find_libs found.
READ_LIBS = """
local libs = ...
local function At(path)
    return type(path) == "string" and path:find("^Libs[/\\\\]") and libs .. path:sub(5) or path
end
for space, names in pairs({ [_G] = { "dofile", "loadfile" }, [io] = { "open", "lines" } }) do
    for _, name in ipairs(names) do
        local real = space[name]
        space[name] = function(path, ...) return real(At(path), ...) end
    end
end
"""


def named(name):
    # The test file a name on the command line means, or None.
    wanted = {os.path.normcase(os.path.abspath(os.path.join(folder, name + end)))
              for folder in ("", "tests") for end in ("", ".lua")}
    return next((p for p in tests if os.path.normcase(os.path.abspath(p)) in wanted), None)


sys.stdout.reconfigure(errors="backslashreplace")  # a failure's text must never stop the run
libs = find_libs()
tests = sorted(glob.glob("tests/*.lua"))
if not tests:
    sys.exit("No tests run: there are no test files in tests/")
if sys.argv[1:]:
    unknown = [name for name in sys.argv[1:] if not named(name)]
    if unknown:
        sys.exit("No tests run: no test file in tests/ matches " + ", ".join(map(repr, unknown)))
    tests = sorted({named(name) for name in sys.argv[1:]})
failed, started = [], time.monotonic()
# Every test file, fixtures too, for tests/source-lint.lua (Lua can't list a folder).
test_files = sorted(p.replace("\\", "/") for p in glob.glob("tests/**/*.lua", recursive=True))
for path in tests:
    runtime = lua.LuaRuntime()
    runtime.globals().print = lambda *a: None
    runtime.globals().TEST_FILES = runtime.table_from(test_files)
    if libs:
        runtime.execute(READ_LIBS, libs)
    try:
        runtime.execute("dofile(...)", path)
        print("ok  ", path)
    except Exception as e:  # not only LuaError: an error text lupa can't decode is a failure too
        failed.append(path)
        print("FAIL", path, e)
if failed:
    if not libs:
        print("The Libs folder is missing here and in the main checkout: tests that load it can't run")
    print("%d failed: %s" % (len(failed), " ".join(failed)))
# In pytest's words, which Argus reads the counts from.
print("%s%d passed of %d test files run in %.1fs" % ("%d failed, " % len(failed) if failed else "",
      len(tests) - len(failed), len(tests), time.monotonic() - started))
sys.exit(1 if failed else 0)

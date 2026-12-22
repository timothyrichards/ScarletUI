# Runs every tests/*.lua, each in a fresh Lua 5.1 state, from the addon root:
#   python tools/run-tests.py
# or only the ones named, as tests/cvars.lua, cvars.lua or cvars:
#   python tools/run-tests.py cvars welcome
# Needs lupa (pip install lupa): there is no lua.exe here. Tests that load
# Libs/ need the gitignored Libs folder; copy it from the main checkout.
import glob, os, sys

try:
    import lupa.lua51 as lua
except ImportError:
    sys.exit("lupa is missing: pip install lupa")

os.chdir(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))


def named(name):
    # The test file a name on the command line means, or None.
    wanted = {os.path.normcase(os.path.abspath(os.path.join(folder, name + end)))
              for folder in ("", "tests") for end in ("", ".lua")}
    return next((p for p in tests if os.path.normcase(os.path.abspath(p)) in wanted), None)


tests = sorted(glob.glob("tests/*.lua"))
if sys.argv[1:]:
    unknown = [name for name in sys.argv[1:] if not named(name)]
    if unknown:
        sys.exit("No tests run: no test file in tests/ matches " + ", ".join(map(repr, unknown)))
    tests = sorted({named(name) for name in sys.argv[1:]})
failed = []
# Every test file, fixtures too, for tests/source-lint.lua (Lua can't list a folder).
test_files = sorted(p.replace("\\", "/") for p in glob.glob("tests/**/*.lua", recursive=True))
for path in tests:
    runtime = lua.LuaRuntime()
    runtime.globals().print = lambda *a: None
    runtime.globals().TEST_FILES = runtime.table_from(test_files)
    try:
        runtime.execute("dofile(...)", path)
        print("ok  ", path)
    except lua.LuaError as e:
        failed.append(path)
        print("FAIL", path, e)
if failed:
    print("%d failed: %s" % (len(failed), " ".join(failed)))
sys.exit(1 if failed else 0)

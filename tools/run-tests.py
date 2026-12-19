# Runs every tests/*.lua, each in a fresh Lua 5.1 state, from the addon root:
#   python tools/run-tests.py
# Needs lupa (pip install lupa): there is no lua.exe here. Tests that load
# Libs/ need the gitignored Libs folder; copy it from the main checkout.
import glob, os, sys

try:
    import lupa.lua51 as lua
except ImportError:
    sys.exit("lupa is missing: pip install lupa")

os.chdir(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
failed = []
# Every test file, fixtures too, for tests/source-lint.lua (Lua can't list a folder).
test_files = sorted(p.replace("\\", "/") for p in glob.glob("tests/**/*.lua", recursive=True))
for path in sorted(glob.glob("tests/*.lua")):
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

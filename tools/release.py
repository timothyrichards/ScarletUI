# Releases master: bumps the version from the latest v* tag, writes it to every
# TOC, commits, and makes an annotated tag. Never pushes. Run in the main
# checkout on master after a merge:
#   python tools/release.py patch|minor|major [--dry-run]
import glob, os, re, subprocess, sys

PARTS = ("major", "minor", "patch")


def git(*args):
    return subprocess.run(("git",) + args, check=True, capture_output=True, text=True).stdout.strip()


def fail(message):
    sys.exit("release: " + message)


args = sys.argv[1:]
dry = "--dry-run" in args
args = [a for a in args if a != "--dry-run"]
if len(args) != 1 or args[0] not in PARTS:
    sys.exit("usage: python tools/release.py patch|minor|major [--dry-run]")
part = args[0]

os.chdir(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
branch = git("rev-parse", "--abbrev-ref", "HEAD")
if branch != "master":
    fail("on branch %s, not master" % branch)
# Untracked files can't get into the release commit, so only tracked changes count.
if git("status", "--porcelain", "--untracked-files=no"):
    fail("the working tree has uncommitted changes")

tags = [t for t in git("tag", "--list", "v*", "--sort=-v:refname").split() if re.fullmatch(r"v\d+\.\d+\.\d+", t)]
if not tags:
    fail("no vMAJOR.MINOR.PATCH tag to bump from")
latest = tags[0]
if git("rev-list", "--count", latest + "..HEAD") == "0":
    fail("nothing to release: master has no commits since " + latest)

version = [int(n) for n in latest[1:].split(".")]
i = PARTS.index(part)
version = version[:i] + [version[i] + 1] + [0] * (2 - i)
new = "%d.%d.%d" % tuple(version)
tag = "v" + new

tocs = sorted(glob.glob("*.toc"))
if len(tocs) != 5:
    fail("expected 5 TOC files, found %d" % len(tocs))

print("%s -> %s (%s)" % (latest, tag, part))
print("running tests")
if subprocess.run((sys.executable, "tools/run-tests.py")).returncode:
    fail("tests failed, nothing changed")

for toc in tocs:
    with open(toc, "rb") as f:
        text = f.read()
    text, count = re.subn(rb"(?m)^(## Version:[ \t]*)[^\r\n]*", lambda m: m.group(1) + new.encode(), text)
    if count != 1:
        fail("%s has %d ## Version lines, expected 1" % (toc, count))
    if dry:
        print("would set ## Version: %s in %s" % (new, toc))
    else:
        with open(toc, "wb") as f:
            f.write(text)

if dry:
    print('would run: git commit -m "Release %s" %s' % (tag, " ".join(tocs)))
    print('would run: git tag -a %s -m %s' % (tag, tag))
    sys.exit(0)

git("commit", "-m", "Release " + tag, "--", *tocs)
git("tag", "-a", tag, "-m", tag)
print("released %s: committed and tagged, not pushed" % tag)

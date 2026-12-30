#!/usr/bin/env python3
"""Fills local/ with what the code generator and the Linux test build need.

    python3 stage.py IMAGE.iso

The image is checked first (tools/check_disc.py). local/ is ignored by git: default.xex and the
code generated from it must never be committed. A file that is already right is left alone, so a
second run changes nothing and the next build stays incremental.
"""
import os
import shutil
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE / "tools"))
import check_disc  # noqa: E402

GAME = "Viva Pinata"
LOCAL = HERE / "local"

# Where in local/ each repository file goes.
COPIES = {
    "viva_manifest.toml": "viva_manifest.toml",
    "CMakeLists.txt": "linux-app/CMakeLists.txt",
    "src/main.cpp": "linux-app/main.cpp",
    "src/input_script.cpp": "linux-app/input_script.cpp",
    "src/test_stats.cpp": "linux-app/test_stats.cpp",
    "src/game_fixes.cpp": "game_fixes.cpp",
    "src/game_fixes.h": "game_fixes.h",
}
# What earlier versions of this script put there and this one does not.
RETIRED = ("src/renderer_options.h",)
TEMPLATES = "templates"


def wanted_files(xex):
    """The whole plan as {path below local/: bytes}, read before anything is written."""
    plan = {"input/default.xex": xex}
    for target, source in COPIES.items():
        plan[target] = (HERE / source).read_bytes()
    templates = HERE / TEMPLATES
    if templates.is_dir():
        for path in sorted(templates.rglob("*")):
            if path.is_file():
                plan[f"{TEMPLATES}/{path.relative_to(templates).as_posix()}"] = path.read_bytes()
    return plan


def put(path, content):
    """Writes through a temporary file and a rename, so no half-written file can be seen."""
    if path.is_file() and path.read_bytes() == content:
        return False
    path.parent.mkdir(parents=True, exist_ok=True)
    handle, temporary = tempfile.mkstemp(dir=path.parent, prefix=".stage-")
    try:
        with os.fdopen(handle, "wb") as file:
            file.write(content)
        os.replace(temporary, path)
    except BaseException:
        os.unlink(temporary)
        raise
    return True


def remove_leftovers(plan):
    removed = 0
    for name in RETIRED:
        if (LOCAL / name).is_file():
            (LOCAL / name).unlink()
            removed += 1
    staged_templates = LOCAL / TEMPLATES
    if staged_templates.is_dir():
        if not any(name.startswith(TEMPLATES + "/") for name in plan):
            shutil.rmtree(staged_templates)
            return removed + 1
        for path in sorted(staged_templates.rglob("*")):
            if path.is_file() and path.relative_to(LOCAL).as_posix() not in plan:
                path.unlink()
                removed += 1
    return removed


def main(arguments):
    if len(arguments) != 1:
        print(__doc__.strip(), file=sys.stderr)
        return 2
    try:
        xex = check_disc.expect_disc(arguments[0], check_disc.load_manifest())
        plan = wanted_files(xex)
        LOCAL.mkdir(mode=0o700, exist_ok=True)
        written = sum(put(LOCAL / name, content) for name, content in plan.items())
        removed = remove_leftovers(plan)
    except (ValueError, OSError) as error:
        print(f"FAIL {GAME}: {error}")
        return 1
    print(f"Staged in {LOCAL}: {len(plan)} files ({written} written, {removed} old ones removed). "
          "Next: linux-app/codegen.sh, then linux-app/build.sh")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))

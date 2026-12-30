#!/usr/bin/env python3
"""Packs a built app bundle as an unsigned .ipa and checks it on the way.

    python3 tools/package_ipa.py build/viva.app out/viva-unsigned.ipa

An .ipa is a zip whose top folder Payload holds the .app. The bundle in the build folder is not
touched: the work is done on a copy. Anything wrong ends with a message, exit status 1 and no
output file. Needs macOS with the Xcode command line tools (lipo, otool, codesign).
"""
import os
import plistlib
import re
import shutil
import subprocess
import sys
import tempfile
import zipfile
from pathlib import Path

# The runtime libraries the app cannot start without, the driver and the audio module.
LIBRARIES = (
    "rexbase", "rexppc", "rexapp", "rexkernel", "rexxam", "rexxbdm", "SDL3.0", "rexfilesystem",
    "rexhid", "rexapu", "rexui", "rexgpu", "rexui-sdl3", "rexgpu-xenos-metal", "rexapu-remoteio",
)
OTHER_CONTENT = (
    "AppIcon60x60@2x.png", "AppIcon60x60@3x.png", "Licenses/LICENSE", "Licenses/XeniOS-LICENSE",
)
# Left behind by signing or by the Finder; of no use in an unsigned package.
NOT_COPIED = {"_CodeSignature", "embedded.mobileprovision", ".DS_Store"}
# Game data and source code have no place in the app.
FORBIDDEN_ENDINGS = (".iso", ".xex", ".pkg", ".bnl", ".plt", ".cpp")
SYSTEM_FOLDERS = ("/usr/lib/", "/System/Library/")


class Refused(Exception):
    pass


def tool(*command):
    done = subprocess.run(command, capture_output=True, text=True)
    if done.returncode != 0:
        raise Refused(f"{' '.join(map(str, command))} failed: {done.stderr.strip()}")
    return done.stdout


def numbers(version):
    return tuple(int(part) for part in str(version).split("."))


def check_content(app):
    for name in LIBRARIES:
        if not (app / "Frameworks" / f"lib{name}.dylib").is_file():
            raise Refused(f"the bundle lacks Frameworks/lib{name}.dylib")
    for name in OTHER_CONTENT:
        if not (app / name).is_file():
            raise Refused(f"the bundle lacks {name}")
    for path in sorted(app.rglob("*")):
        if path.is_file() and path.name.lower().endswith(FORBIDDEN_ENDINGS):
            raise Refused(f"{path.relative_to(app)} must not be in the app (game data or source)")


def check_binary(binary, app, bundle_minimum):
    """One Mach-O file: arm64, for iOS devices, not too new, only libraries the bundle has."""
    name = binary.relative_to(app)
    architectures = tool("lipo", "-archs", binary).split()
    if architectures != ["arm64"]:
        raise Refused(f"{name} is built for {' '.join(architectures) or 'nothing'}, not arm64")

    commands = tool("otool", "-l", binary)
    build = re.search(r"cmd LC_BUILD_VERSION\n(?:.*\n)*?\s*platform (\S+)\n\s*minos (\S+)", commands)
    if not build:
        raise Refused(f"{name} does not say which system it is built for")
    platform, minimum = build.groups()
    if platform not in ("2", "IOS"):
        raise Refused(f"{name} is built for platform {platform}, not for iOS devices")
    if numbers(minimum) > numbers(bundle_minimum):
        raise Refused(f"{name} needs iOS {minimum}, the bundle says {bundle_minimum}")

    own_name = tool("otool", "-D", binary).splitlines()[1:]
    for line in tool("otool", "-L", binary).splitlines()[1:]:
        library = line.strip().split(" (compatibility")[0]
        if library in own_name or library.startswith(SYSTEM_FOLDERS):
            continue
        inside = library.removeprefix("@rpath/")
        if inside == library or "/" in inside or not (app / "Frameworks" / inside).is_file():
            raise Refused(f"{name} needs {library}, which is not in the bundle")

    if "LC_CODE_SIGNATURE" in commands:
        tool("codesign", "--remove-signature", binary)
    binary.chmod(0o755)
    return minimum


def write_zip(payload, target):
    files = sorted(path for path in payload.rglob("*") if path.is_file())
    with zipfile.ZipFile(target, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as archive:
        for path in files:
            archive.write(path, path.relative_to(payload.parent).as_posix())
    return len(files)


def package(source, output):
    with open(source / "Info.plist", "rb") as file:
        info = plistlib.load(file)
    executable = info["CFBundleExecutable"]
    bundle_minimum = info["MinimumOSVersion"]

    output.parent.mkdir(parents=True, exist_ok=True)
    output.unlink(missing_ok=True)
    work = Path(tempfile.mkdtemp(dir=output.parent, prefix=".package-"))
    try:
        app = work / "Payload" / source.name
        shutil.copytree(source, app, symlinks=True, ignore=lambda folder, names: NOT_COPIED & set(names))
        check_content(app)
        if not (app / executable).is_file():
            raise Refused(f"the bundle lacks its program, {executable}")
        binaries = [app / executable] + sorted((app / "Frameworks").glob("*.dylib"))
        lowest = min((check_binary(binary, app, bundle_minimum) for binary in binaries), key=numbers)
        unfinished = work / "unfinished.zip"
        count = write_zip(work / "Payload", unfinished)
        os.replace(unfinished, output)
    finally:
        shutil.rmtree(work, ignore_errors=True)
    megabytes = output.stat().st_size / 1e6
    print(f"{output}: {count} files, {megabytes:.1f} MB, lowest iOS version {lowest}")


def main(arguments):
    if len(arguments) != 2:
        print(__doc__.strip(), file=sys.stderr)
        return 2
    source, output = Path(arguments[0]).resolve(), Path(arguments[1]).resolve()
    try:
        package(source, output)
    except (Refused, OSError, KeyError, ValueError) as error:
        output.unlink(missing_ok=True)
        print(f"package_ipa: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))

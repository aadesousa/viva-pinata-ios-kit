#!/usr/bin/env python3
"""Tells whether a disc image is the disc this port was made from (disc-manifest.json).

    python3 tools/check_disc.py IMAGE.iso

Prints one line that starts with PASS or FAIL; the exit status is 0 or 1. The image is only read.
stage.py uses expect_disc() from here to take default.xex out of the image.
"""
import hashlib
import json
import os
import struct
import sys
from pathlib import Path

SECTOR = 2048
PARTITION_STARTS = (0, 0xFB20, 0x20600, 0x2080000, 0xFD90000)
VOLUME_MAGIC = b"MICROSOFT*XBOX*MEDIA"
LARGEST_TABLE = 32 << 20
LARGEST_XEX = 256 << 20
ENTRY_HEAD = struct.Struct("<HHIIBB")  # left, right, sector, size, attributes, name length
IS_FOLDER = 0x10
EXECUTION_INFO = 0x00040006


class Image:
    """Positioned reads that never go past the end of the file."""

    def __init__(self, path):
        self.fd = os.open(path, os.O_RDONLY)
        self.size = os.fstat(self.fd).st_size

    def close(self):
        os.close(self.fd)

    def holds(self, offset, length):
        return 0 <= offset <= self.size and 0 <= length <= self.size - offset

    def read(self, offset, length, what):
        if not self.holds(offset, length):
            raise ValueError(f"{what} lies beyond the end of the image (the copy is not complete)")
        parts = []
        while length > 0:
            part = os.pread(self.fd, min(length, 8 << 20), offset)
            if not part:
                raise ValueError(f"{what} could not be read completely")
            parts.append(part)
            offset += len(part)
            length -= len(part)
        return b"".join(parts)


def find_partition(image):
    for start in PARTITION_STARTS:
        header = start + 32 * SECTOR
        if image.holds(header, 28) and image.read(header, 20, "volume header") == VOLUME_MAGIC:
            sector, size = struct.unpack("<II", image.read(header + 20, 8, "volume header"))
            return start, sector, size
    raise ValueError("no Xbox 360 game partition found: this is not a game disc image")


def entries(table):
    """Yields (name, sector, size, attributes) for every entry of a directory table.

    The entries form a search tree. Each position is looked at once, so a damaged tree ends.
    """
    if len(table) < ENTRY_HEAD.size or table[:4] == b"\xff\xff\xff\xff":
        return  # an empty directory is filled with FF
    seen = set()
    todo = [0]
    while todo:
        position = todo.pop()
        if position in seen:
            continue
        seen.add(position)
        at = position * 4
        if at + ENTRY_HEAD.size > len(table):
            raise ValueError("a directory of the image is damaged")
        left, right, sector, size, attributes, name_length = ENTRY_HEAD.unpack_from(table, at)
        name = table[at + ENTRY_HEAD.size:at + ENTRY_HEAD.size + name_length]
        if len(name) != name_length:
            raise ValueError("a directory of the image is damaged")
        yield name.decode("latin-1"), sector, size, attributes
        todo.extend(child for child in (left, right) if child)


def execution_info(xex):
    """Returns (title ID, media ID, version text) of an XEX2 file. All fields are big-endian."""
    if len(xex) < 24 or xex[:4] != b"XEX2":
        raise ValueError("default.xex is not an Xbox 360 executable")
    count, = struct.unpack_from(">I", xex, 20)
    if count > (len(xex) - 24) // 8:
        raise ValueError("default.xex has a damaged header")
    for index in range(count):
        key, value = struct.unpack_from(">II", xex, 24 + 8 * index)
        if key != EXECUTION_INFO:
            continue
        if value > len(xex) - 24:
            break
        media, version, _, title = struct.unpack_from(">IIII", xex, value)
        text = f"{version >> 28}.{version >> 24 & 15}.{version >> 8 & 0xFFFF}.{version & 255}"
        return f"{title:08X}", f"{media:08X}", text
    raise ValueError("default.xex does not say which game it is")


def expect_disc(image_path, manifest):
    """Returns the bytes of default.xex, or raises ValueError with a one-line reason."""
    try:
        image = Image(image_path)
    except OSError as error:
        raise ValueError(f"cannot open {image_path}: {error.strerror}") from None
    try:
        start, root_sector, root_size = find_partition(image)
        if root_size > LARGEST_TABLE:
            raise ValueError("the root directory is too large to be real")
        root = image.read(start + root_sector * SECTOR, root_size, "the root directory")
        for name, sector, size, attributes in entries(root):
            if name.lower() == "default.xex" and not attributes & IS_FOLDER:
                break
        else:
            raise ValueError("no default.xex in the image")
        if not 24 <= size <= LARGEST_XEX:
            raise ValueError(f"default.xex has an impossible size ({size} bytes)")
        xex = image.read(start + sector * SECTOR, size, "default.xex")
    except OSError as error:
        raise ValueError(f"cannot read {image_path}: {error.strerror}") from None
    finally:
        image.close()

    title, media, version = execution_info(xex)
    found = {
        "title_id": title,
        "media_id": media,
        "version": version,
        "default_xex_sha256": hashlib.sha256(xex).hexdigest(),
    }
    for key, value in found.items():
        if value != manifest[key]:
            raise ValueError(f"not the disc of {manifest['game']}: {key} is {value}, "
                             f"the port needs {manifest[key]}")
    return xex


def load_manifest():
    return json.loads((Path(__file__).resolve().parent.parent / "disc-manifest.json").read_text())


def main(arguments):
    if len(arguments) != 1:
        print(__doc__.strip(), file=sys.stderr)
        return 2
    manifest = load_manifest()
    try:
        expect_disc(arguments[0], manifest)
    except ValueError as error:
        print(f"FAIL {error}")
        return 1
    print(f"PASS {Path(arguments[0]).name}: {manifest['game']}, title {manifest['title_id']}, "
          f"media {manifest['media_id']}, version {manifest['version']}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))

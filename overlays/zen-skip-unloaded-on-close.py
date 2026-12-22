#!/usr/bin/env python3
"""Make Zen skip unloaded tabs when choosing the next tab on close.

Patches `getTabsToExclude` in modules/zen/ZenSpaceManager.mjs inside
browser/omni.ja. Supports both standard ZIP layout and Mozilla's
optimized layout (central directory first, local entries after the EOCD
record), rewriting the archive in place with updated sizes, CRCs and
local header offsets.
"""

import os
import stat
import struct
import sys
import zlib

TARGET = "modules/zen/ZenSpaceManager.mjs"

CD_SIG = b"PK\x01\x02"
CD_STRUCT = "<IHHHHHHIIIHHHHHII"
CD_SIZE = 46

LOCAL_SIG = b"PK\x03\x04"
LOCAL_STRUCT = "<IHHHHHIIIHH"
LOCAL_SIZE = 30

EOCD_SIG = b"PK\x05\x06"

OLD = b'''  getTabsToExclude(aTab) {
    const tabWorkspaceId = aTab.getAttribute("zen-workspace-id");
    const containerId = aTab.getAttribute("usercontextid") ?? "0";
    return gBrowser.tabs.filter(
      tab =>
        !this._shouldShowTab(
          tab,
          tabWorkspaceId,
          containerId,
          this._workspaceCache
        ) && !tab.hasAttribute("zen-empty-tab")
    );
  }'''

NEW = b'''  getTabsToExclude(aTab) {
    const tabWorkspaceId = aTab.getAttribute("zen-workspace-id");
    const containerId = aTab.getAttribute("usercontextid") ?? "0";
    return gBrowser.tabs.filter(
      tab =>
        !tab.hasAttribute("zen-empty-tab") &&
        (!this._shouldShowTab(
          tab,
          tabWorkspaceId,
          containerId,
          this._workspaceCache
        ) ||
          tab.hasAttribute("pending") ||
          tab.hasAttribute("discarded") ||
          tab.hasAttribute("discarded-skip-on-close") ||
          !tab.linkedPanel)
    );
  }'''


def read_entries(data):
    """Parse the central directory and its immediately following EOCD."""
    pos = len(data)
    eocd_pos = None
    eocd = None
    while True:
        idx = data.rfind(EOCD_SIG, 0, pos)
        if idx < 0:
            raise ValueError("no EOCD record found")
        if idx + 22 <= len(data):
            fields = struct.unpack_from("<IHHHHIIH", data, idx)
            if (
                fields[1] == 0
                and fields[2] == 0
                and fields[3] == fields[4]
                and fields[6] + fields[5] == idx
            ):
                eocd_pos = idx
                eocd = fields
                break
        pos = idx

    total = eocd[4]
    cd_off = eocd[6]
    if cd_off + eocd[5] != eocd_pos:
        raise ValueError("unexpected EOCD values")

    entries = []
    pos = cd_off
    for _ in range(total):
        if data[pos : pos + 4] != CD_SIG:
            raise ValueError("invalid central directory record")
        fields = struct.unpack_from(CD_STRUCT, data, pos)
        (
            _sig,
            _ver_made,
            _ver_need,
            _flags,
            method,
            _mtime,
            _mdate,
            crc,
            csize,
            usize,
            fnlen,
            extralen,
            comlen,
            _disk,
            _iattr,
            _eattr,
            lho,
        ) = fields
        name = data[pos + CD_SIZE : pos + CD_SIZE + fnlen].decode("utf-8")
        entries.append(
            {
                "cd_pos": pos,
                "method": method,
                "crc": crc,
                "csize": csize,
                "usize": usize,
                "name": name,
                "lho": lho,
            }
        )
        pos += CD_SIZE + fnlen + extralen + comlen

    if pos != eocd_pos:
        raise ValueError("central directory size does not match EOCD")
    return entries, eocd_pos, eocd


def local_entry(data, entry):
    lho = entry["lho"]
    if data[lho : lho + 4] != LOCAL_SIG:
        raise ValueError(f"missing local header for {entry['name']}")
    fields = struct.unpack_from(LOCAL_STRUCT, data, lho)
    crc, csize, usize, fnlen, extralen = fields[6:11]
    name = data[lho + LOCAL_SIZE : lho + LOCAL_SIZE + fnlen].decode("utf-8")
    if name != entry["name"]:
        raise ValueError(f"local/central name mismatch for {entry['name']}")
    if (crc, csize, usize) != (entry["crc"], entry["csize"], entry["usize"]):
        raise ValueError(f"local/central metadata mismatch for {entry['name']}")
    data_start = lho + LOCAL_SIZE + fnlen + extralen
    return data_start, data_start + csize


def patch(path):
    data = open(path, "rb").read()
    entries, eocd_pos, eocd = read_entries(data)
    matches = [entry for entry in entries if entry["name"] == TARGET]
    if len(matches) != 1:
        raise ValueError(f"expected one {TARGET}, found {len(matches)}")
    target = matches[0]
    if target["method"] != 0:
        raise ValueError(f"{TARGET} is not stored uncompressed")

    data_start, data_end = local_entry(data, target)
    if not 0 <= data_start <= data_end <= len(data):
        raise ValueError("invalid data offset")
    content = data[data_start:data_end]
    if content.count(OLD) != 1:
        raise ValueError(f"expected one old getTabsToExclude block, found {content.count(OLD)}")
    new_content = content.replace(OLD, NEW)
    new_size = len(new_content)
    new_crc = zlib.crc32(new_content) & 0xFFFFFFFF
    delta = new_size - len(content)

    patched = bytearray(data[:data_start] + new_content + data[data_end:])

    def shifted(pos):
        return pos + delta if delta and pos >= data_end else pos

    # Update the patched entry's local header and central directory record.
    struct.pack_into("<III", patched, target["lho"] + 14, new_crc, new_size, new_size)
    struct.pack_into(
        "<III", patched, shifted(target["cd_pos"]) + 16, new_crc, new_size, new_size
    )

    # Local entries and the central directory after the patched data move by
    # delta bytes (the latter in standard ZIP layout, where it follows data).
    if delta:
        for entry in entries:
            new_cd_pos = shifted(entry["cd_pos"])
            new_lho = entry["lho"] + delta if entry["lho"] >= data_end else entry["lho"]
            if new_lho != entry["lho"]:
                struct.pack_into("<I", patched, new_cd_pos + 42, new_lho)

        # In standard ZIP layout the central directory and EOCD move too, so
        # update the EOCD's central directory offset.
        new_cd_off = eocd[6] + delta if eocd[6] >= data_end else eocd[6]
        struct.pack_into("<I", patched, shifted(eocd_pos) + 16, new_cd_off)

    os.chmod(path, os.stat(path).st_mode | stat.S_IWUSR)
    with open(path, "wb") as handle:
        handle.write(patched)

    verify(path, new_content, new_crc)


def verify(path, expected_content, expected_crc):
    data = open(path, "rb").read()
    entries, _eocd_pos, _eocd = read_entries(data)
    matches = [entry for entry in entries if entry["name"] == TARGET]
    if len(matches) != 1:
        raise ValueError("patched archive has wrong number of target entries")
    target = matches[0]
    data_start, data_end = local_entry(data, target)
    if data[data_start:data_end] != expected_content:
        raise ValueError("patched content mismatch")
    if target["crc"] != expected_crc or target["csize"] != len(expected_content):
        raise ValueError("patched metadata mismatch")
    for entry in entries:
        data_start, data_end = local_entry(data, entry)
        if data_start < 0 or data_end > len(data):
            raise ValueError(f"out-of-range entry {entry['name']}")


def main():
    if len(sys.argv) < 2:
        raise SystemExit(f"usage: {sys.argv[0]} OMNI_JA...")
    for path in sys.argv[1:]:
        patch(path)


if __name__ == "__main__":
    main()

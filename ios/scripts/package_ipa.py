#!/usr/bin/env python3
"""Check the unsigned ZEROCHILL IPA.

Usage:
  package_ipa.py verify <file.ipa>

The IPA is made with the Mac zip command (see build-unsigned-ipa.sh):
  (cd "$STAGING" && /usr/bin/zip -qry "$OUTPUT" Payload)

That command writes the Payload/ and Payload/ZEROCHILL.app/ folder entries,
as the older working IPA files have. Do not replace it with a Python zip
writer: this check rejects an IPA that has files without their folder
entries.

The check opens the archive the same way BariStore does and verifies:
- valid zip, readable with UTF-8 names
- only Payload/ entries, no macOS metadata
- a folder entry for every folder under Payload/
- Info.plist with bundle ID com.blongo123.zerochill
- the app executable is a Mach-O binary with execute permission
"""

import os
import plistlib
import posixpath
import stat
import sys
import zipfile

APP = "Payload/ZEROCHILL.app"
BUNDLE_ID = "com.blongo123.zerochill"
MACHO_MAGICS = (b"\xcf\xfa\xed\xfe", b"\xce\xfa\xed\xfe", b"\xca\xfe\xba\xbe")
REQUIRED_DIRS = ("Payload/", APP + "/")


def skipped(rel):
    parts = rel.split("/")
    return any(p == "__MACOSX" or p == ".DS_Store" or p.startswith("._") for p in parts)


def fail(path, message):
    raise SystemExit("error: %s: %s" % (path, message))


def verify(path):
    if not os.path.isfile(path):
        fail(path, "file does not exist")
    if not zipfile.is_zipfile(path):
        fail(path, "not a zip/IPA file")
    try:
        # BariStore opens IPAs with this same argument.
        z = zipfile.ZipFile(path, metadata_encoding="utf-8")
    except (zipfile.BadZipFile, OSError, ValueError) as e:
        fail(path, "cannot open as an IPA: %s" % e)
    with z:
        bad = z.testzip()
        if bad is not None:
            fail(path, "corrupt entry: %s" % bad)
        infos = z.infolist()
        names = [i.filename for i in infos]
        if not names:
            fail(path, "archive is empty")
        dirs = set()
        for info in infos:
            name = info.filename
            if not name.startswith("Payload/"):
                fail(path, "unexpected entry: %s" % name)
            if "\\" in name or name.startswith("/") or posixpath.normpath(name) != name.rstrip("/"):
                fail(path, "unsafe entry name: %s" % name)
            if skipped(name):
                fail(path, "macOS metadata is in the IPA: %s" % name)
            if name.endswith("/"):
                if info.file_size != 0:
                    fail(path, "folder entry has data: %s" % name)
                mode = info.external_attr >> 16
                if mode and not stat.S_ISDIR(mode):
                    fail(path, "folder entry has a non-folder mode: %s" % name)
                dirs.add(name)
                continue
        for needed in REQUIRED_DIRS:
            if needed not in dirs:
                fail(path, "missing folder entry %s (pack with /usr/bin/zip -qry, not Python zipfile)" % needed)
        for name in names:
            if name.endswith("/"):
                continue
            parent = posixpath.dirname(name) + "/"
            while parent.startswith("Payload/"):
                if parent not in dirs:
                    fail(path, "missing folder entry %s for %s" % (parent, name))
                next_parent = posixpath.dirname(parent.rstrip("/")) + "/"
                if next_parent == parent:
                    break
                parent = next_parent
        info_name = APP + "/Info.plist"
        if info_name not in names:
            fail(path, "IPA has no %s" % info_name)
        try:
            info = plistlib.loads(z.read(info_name))
        except Exception as e:
            fail(path, "cannot read %s: %s" % (info_name, e))
        if info.get("CFBundleIdentifier") != BUNDLE_ID:
            fail(path, "unexpected bundle ID: %r" % info.get("CFBundleIdentifier"))
        exe = info.get("CFBundleExecutable") or ""
        exe_name = APP + "/" + exe
        if not exe or exe_name not in names:
            fail(path, "IPA has no app executable (%s)" % exe_name)
        mode = z.getinfo(exe_name).external_attr >> 16
        if not mode & stat.S_IXUSR:
            fail(path, "app executable has no execute permission")
        with z.open(exe_name) as f:
            head = f.read(4)
        if head not in MACHO_MAGICS:
            fail(path, "app executable is not a Mach-O binary")
    print("IPA OK: %s (%d files, %d folders, %d bytes)" % (
        path, sum(not n.endswith("/") for n in names), len(dirs), os.path.getsize(path)))


def main():
    args = sys.argv[1:]
    if len(args) == 2 and args[0] == "verify":
        verify(args[1])
    else:
        raise SystemExit(__doc__)


if __name__ == "__main__":
    main()

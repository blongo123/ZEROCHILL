#!/usr/bin/env python3
"""Make and check the unsigned ZEROCHILL IPA.

Usage:
  package_ipa.py package <staging-dir> <output.ipa>
  package_ipa.py verify <file.ipa>

The staging directory holds Payload/ZEROCHILL.app. The archive keeps only
files under Payload/, with their Unix modes (the app executable stays
executable), Deflate compression, and no macOS metadata files. This is the
plain IPA layout that AltStore, SideStore and BariStore read.
"""

import os
import plistlib
import stat
import sys
import time
import zipfile

APP = "Payload/ZEROCHILL.app"
BUNDLE_ID = "com.blongo123.zerochill"
MACHO_MAGICS = (b"\xcf\xfa\xed\xfe", b"\xce\xfa\xed\xfe", b"\xca\xfe\xba\xbe")


def skipped(rel):
    parts = rel.split("/")
    return any(p == "__MACOSX" or p == ".DS_Store" or p.startswith("._") for p in parts)


def date_time(mtime):
    t = time.localtime(mtime)[:6]
    return t if t[0] >= 1980 else (1980, 1, 1, 0, 0, 0)


def add_file(z, staging, path):
    rel = os.path.relpath(path, staging).replace(os.sep, "/")
    st = os.lstat(path)
    info = zipfile.ZipInfo(rel, date_time(st.st_mtime))
    info.create_system = 3  # Unix, so installers see the file mode.
    if stat.S_ISLNK(st.st_mode):
        info.external_attr = (stat.S_IFLNK | 0o777) << 16
        info.compress_type = zipfile.ZIP_STORED
        z.writestr(info, os.readlink(path))
        return
    info.external_attr = (stat.S_IFREG | stat.S_IMODE(st.st_mode)) << 16
    info.compress_type = zipfile.ZIP_DEFLATED
    with open(path, "rb") as src:
        z.writestr(info, src.read())


def package(staging, output):
    root = os.path.join(staging, "Payload")
    if not os.path.isdir(os.path.join(root, "ZEROCHILL.app")):
        raise SystemExit("error: %s does not hold ZEROCHILL.app" % root)
    tmp = output + ".tmp"
    if os.path.exists(tmp):
        os.remove(tmp)
    count = 0
    with zipfile.ZipFile(tmp, "w", zipfile.ZIP_DEFLATED) as z:
        for base, dirs, files in os.walk(root, followlinks=False):
            dirs.sort()
            files.sort()
            for name in [d for d in dirs if os.path.islink(os.path.join(base, d))]:
                dirs.remove(name)
                full = os.path.join(base, name)
                if not skipped(os.path.relpath(full, staging).replace(os.sep, "/")):
                    add_file(z, staging, full)
                    count += 1
            for name in files:
                full = os.path.join(base, name)
                rel = os.path.relpath(full, staging).replace(os.sep, "/")
                if skipped(rel):
                    continue
                add_file(z, staging, full)
                count += 1
    os.replace(tmp, output)
    verify(output)
    return count


def verify(path):
    if not zipfile.is_zipfile(path):
        raise SystemExit("error: %s is not a zip/IPA file" % path)
    with zipfile.ZipFile(path) as z:
        bad = z.testzip()
        if bad is not None:
            raise SystemExit("error: corrupt entry in %s: %s" % (path, bad))
        names = z.namelist()
        if not names:
            raise SystemExit("error: %s is empty" % path)
        for name in names:
            if not name.startswith("Payload/") or name.endswith("/"):
                raise SystemExit("error: unexpected entry in IPA: %s" % name)
            if skipped(name):
                raise SystemExit("error: macOS metadata is in the IPA: %s" % name)
        info_name = APP + "/Info.plist"
        if info_name not in names:
            raise SystemExit("error: IPA has no %s" % info_name)
        try:
            info = plistlib.loads(z.read(info_name))
        except Exception as e:
            raise SystemExit("error: cannot read %s: %s" % (info_name, e))
        if info.get("CFBundleIdentifier") != BUNDLE_ID:
            raise SystemExit("error: unexpected bundle ID: %r" % info.get("CFBundleIdentifier"))
        exe = info.get("CFBundleExecutable") or ""
        exe_name = APP + "/" + exe
        if not exe or exe_name not in names:
            raise SystemExit("error: IPA has no app executable (%s)" % exe_name)
        mode = z.getinfo(exe_name).external_attr >> 16
        if not mode & stat.S_IXUSR:
            raise SystemExit("error: app executable has no execute permission")
        with z.open(exe_name) as f:
            head = f.read(4)
        if head not in MACHO_MAGICS:
            raise SystemExit("error: app executable is not a Mach-O binary")
    print("IPA OK: %s (%d files, %d bytes)" % (path, len(names), os.path.getsize(path)))


def main():
    args = sys.argv[1:]
    if len(args) == 3 and args[0] == "package":
        count = package(args[1], args[2])
        print("Packaged %d files into %s" % (count, args[2]))
    elif len(args) == 2 and args[0] == "verify":
        verify(args[1])
    else:
        raise SystemExit(__doc__)


if __name__ == "__main__":
    main()

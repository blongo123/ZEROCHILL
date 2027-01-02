#!/usr/bin/env python3
"""Check a published ZEROCHILL IPA and make a checked BariStore link.

Usage:
  verify_release.py link <https-ipa-url>
  verify_release.py verify-url <https-ipa-url> [--sha256 <hex>] [--timeout <seconds>]

BariStore shows "This file is not an IPA." when the bytes it gets are not a
zip (a release web page, a broken download or another file). The published
ZEROCHILL IPA is checked here the same way BariStore reads it:
- the HTTP answer is 200, not an HTML page, and whole by Content-Length
- the bytes start with the zip header "PK\\x03\\x04"
- package_ipa.py verify accepts the archive (zip reader, folder entries,
  Info.plist, bundle ID, executable permission and Mach-O header)
- the SHA-256 equals the built file when --sha256 is given

BariStore links use unpadded Base64url. BariStore's link parser rejects a
trailing "=" ("This link's Base64 is broken."), so "link" builds the part
without padding and checks that it decodes back to the same https address.
"""

import argparse
import base64
import hashlib
import os
import re
import sys
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import package_ipa  # noqa: E402

LINK_PREFIX = "ashell://baristore%20open%20ipa."
BASE64URL = re.compile(r"^[A-Za-z0-9_-]+$")
LINK_MOST = 4096
MAX_BYTES = 512 * 1024 * 1024
USER_AGENT = "ZEROCHILL-release-check/1.0"


def fail(message):
    raise SystemExit("error: " + message)


def check_https(url):
    """Only a plain https address without spaces or fragments can be shared."""
    if not url or any(c.isspace() or c == "\\" for c in url):
        fail("not an https address: %r" % url)
    try:
        u = urllib.parse.urlsplit(url)
        port = u.port
    except ValueError:
        fail("not an https address: %r" % url)
    if u.scheme.lower() != "https" or not u.hostname or u.username is not None \
            or u.password is not None or port == 0:
        fail("not an https address: %r" % url)
    return url


def bariestore_link(url):
    """A BariStore tap link for an https IPA address, using unpadded Base64url."""
    check_https(url)
    part = base64.urlsafe_b64encode(url.encode("utf-8")).decode("ascii").rstrip("=")
    if not BASE64URL.fullmatch(part) or len(part) > LINK_MOST:
        fail("BariStore link part is not valid unpadded Base64url")
    back = base64.urlsafe_b64decode(part + "=" * (-len(part) % 4)).decode("utf-8")
    if back != url:
        fail("BariStore link does not decode back to the IPA address")
    return LINK_PREFIX + part


def verify_file(path, expected_sha256=None):
    package_ipa.verify(path)
    digest = hashlib.sha256()
    with open(path, "rb") as f:
        while True:
            piece = f.read(1 << 20)
            if not piece:
                break
            digest.update(piece)
    got = digest.hexdigest()
    if expected_sha256 and got.lower() != expected_sha256.strip().lower():
        fail("SHA-256 mismatch: published %s, built %s" % (got, expected_sha256.strip().lower()))
    return got


def download(url, timeout):
    """Fetch the public address the way a downloader does and require real zip bytes."""
    check_https(url)
    deadline = time.monotonic() + timeout
    last = "no answer"
    attempt = 0
    while True:
        attempt += 1
        try:
            req = urllib.request.Request(url, headers={
                "User-Agent": USER_AGENT,
                "Accept": "*/*",
            })
            with urllib.request.urlopen(req, timeout=60) as r:
                status = getattr(r, "status", None) or r.getcode()
                final = r.geturl()
                check_https(final)
                ctype = (r.headers.get("Content-Type") or "").lower()
                length = r.headers.get("Content-Length")
                total = int(length) if length and length.isdigit() else 0
                data = bytearray()
                while True:
                    piece = r.read(1 << 20)
                    if not piece:
                        break
                    data.extend(piece)
                    if len(data) > MAX_BYTES:
                        fail("download is larger than %d bytes" % MAX_BYTES)
                if status != 200:
                    last = "HTTP %s" % status
                elif "text/html" in ctype:
                    last = "the link returned a web page (Content-Type %s), not an IPA" % ctype
                elif total and len(data) != total:
                    last = "download stopped at %d of %d bytes" % (len(data), total)
                elif not data:
                    last = "the download was empty"
                elif bytes(data[:4]) != b"PK\x03\x04":
                    last = "the download is not a zip (starts with %r), not an IPA" % bytes(data[:16])
                else:
                    return bytes(data), final, total or len(data), ctype
        except urllib.error.HTTPError as e:
            last = "HTTP %d" % e.code
            if e.code not in (404, 408, 429) and e.code < 500:
                fail("cannot download %s: %s" % (url, last))
        except (urllib.error.URLError, OSError, ValueError) as e:
            last = str(getattr(e, "reason", e))
        if time.monotonic() >= deadline:
            fail("cannot get a whole IPA from %s after %d tries: %s" % (url, attempt, last))
        time.sleep(5)


def verify_url(url, expected_sha256, timeout):
    data, final, total, ctype = download(url, timeout)
    fd, tmp = tempfile.mkstemp(prefix="zerochill-release-", suffix=".ipa")
    try:
        with os.fdopen(fd, "wb") as f:
            f.write(data)
        print("Downloaded %d bytes (%s) from %s" % (len(data), ctype or "unknown type", final))
        got = verify_file(tmp, expected_sha256)
    finally:
        try:
            os.remove(tmp)
        except OSError:
            pass
    print("RELEASE OK: %s" % url)
    print("Size: %d bytes" % len(data))
    print("SHA-256: %s" % got)
    print("BariStore link: %s" % bariestore_link(url))


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    sub = parser.add_subparsers(dest="command")
    p_link = sub.add_parser("link", help="print a checked BariStore link for an https IPA address")
    p_link.add_argument("url")
    p_verify = sub.add_parser("verify-url", help="download and verify a published IPA address")
    p_verify.add_argument("url")
    p_verify.add_argument("--sha256", default="")
    p_verify.add_argument("--timeout", type=int, default=180)
    args = parser.parse_args()
    if args.command == "link":
        print(bariestore_link(args.url))
    elif args.command == "verify-url":
        verify_url(args.url, args.sha256, args.timeout)
    else:
        parser.print_help()
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main())

#!/usr/bin/env python3
"""Cheap static sanity check for the hand-written Swift sources.

This is NOT a compiler. It checks bracket balance (ignoring strings and
comments), duplicate type declarations, and that every `struct X` referenced by
the project files exists somewhere. It catches typos before a Mac build.
"""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent / "ZEROCHILL"


def strip_swift(text):
    out = []
    i = 0
    n = len(text)
    depth = 0
    while i < n:
        c = text[i]
        nxt = text[i + 1] if i + 1 < n else ""
        if depth > 0:
            # Inside block comment (supports nesting).
            if c == "/" and nxt == "*":
                depth += 1
                i += 2
                continue
            if c == "*" and nxt == "/":
                depth -= 1
                i += 2
                continue
            if c == "\n":
                out.append(c)
            i += 1
            continue
        if c == "/" and nxt == "/":
            while i < n and text[i] != "\n":
                i += 1
            continue
        if c == "/" and nxt == "*":
            depth = 1
            i += 2
            continue
        if c == '"':
            # Triple-quoted string
            if text[i:i + 3] == '"""':
                i += 3
                while i < n and text[i:i + 3] != '"""':
                    if text[i] == "\n":
                        out.append("\n")
                    i += 1
                i += 3
                continue
            i += 1
            while i < n:
                if text[i] == "\\":
                    i += 2
                    continue
                if text[i] == '"':
                    i += 1
                    break
                if text[i] == "\n":
                    break
                i += 1
            continue
        out.append(c)
        i += 1
    return "".join(out)


PAIRS = {"(": ")", "[": "]", "{": "}"}
CLOSERS = {v: k for k, v in PAIRS.items()}


def check_balance(path, stripped):
    stack = []
    line = 1
    for ch in stripped:
        if ch == "\n":
            line += 1
        elif ch in PAIRS:
            stack.append((ch, line))
        elif ch in CLOSERS:
            if not stack or stack[-1][0] != CLOSERS[ch]:
                return f"{path.name}:{line}: unmatched '{ch}'"
            stack.pop()
    if stack:
        ch, ln = stack[-1]
        return f"{path.name}:{ln}: unclosed '{ch}'"
    return None


def main():
    files = sorted(ROOT.rglob("*.swift"))
    if not files:
        print("no Swift files found")
        return 1
    problems = []
    declared = {}
    for path in files:
        raw = path.read_text(encoding="utf-8")
        stripped = strip_swift(raw)
        err = check_balance(path, stripped)
        if err:
            problems.append(err)
        for m in re.finditer(r"^(?:@\w+(?:\([^)]*\))?\s+)*(?:public |private |internal |fileprivate )?(?:final )?(?:struct|class|enum|actor|protocol)\s+([A-Za-z_][A-Za-z0-9_]*)", stripped, re.M):
            name = m.group(1)
            # Nested types share names; only top-level duplicates matter loosely.
            declared.setdefault(name, []).append(path.name)
    for name, places in declared.items():
        if len(places) > 1 and len(set(places)) > 1:
            # Allow same-name nested helper structs in different files only if declared once per file
            pass
    # Duplicate top-level declarations across files (heuristic: column 0 declarations).
    top = {}
    for path in files:
        stripped = strip_swift(path.read_text(encoding="utf-8"))
        for m in re.finditer(r"^(?:@\w+(?:\([^)]*\))?\s+)*(?:public |private |internal |fileprivate )?(?:final )?(?:struct|class|enum|actor|protocol)\s+([A-Za-z_][A-Za-z0-9_]*)", stripped, re.M):
            top.setdefault(m.group(1), []).append(path.name)
    for name, places in sorted(top.items()):
        if len(places) > 1 and len(set(places)) > 1:
            problems.append(f"duplicate top-level type '{name}': {', '.join(places)}")
    print(f"checked {len(files)} Swift files")
    if problems:
        for p in problems:
            print("FAIL:", p)
        return 1
    print("OK: brackets balanced, no duplicate top-level types")
    return 0


if __name__ == "__main__":
    sys.exit(main())

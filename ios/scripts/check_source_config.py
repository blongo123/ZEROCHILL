#!/usr/bin/env python3
"""Checks that the Swift SourceConfig Codable model matches the bundled JSON.

Parses ios/ZEROCHILL/Sources/SourceConfig.swift (struct declarations and their
direct `var name: Type` fields) and compares against
ios/ZEROCHILL/Resources/source_config_defaults.json.
"""
import json
import re
import sys
from pathlib import Path

IOS = Path(__file__).resolve().parent.parent
SWIFT = IOS / "ZEROCHILL/Sources/SourceConfig.swift"
JSON_PATH = IOS / "ZEROCHILL/Resources/source_config_defaults.json"

SOURCE_STRUCT = {
    "fapello": "Fapello",
    "bunkr": "Bunkr",
    "wikifeet": "WikiFeet",
    "wikifeetx": "WikiFeet",
    "kaotic": "WebVideo",
    "onlyhaven": "OnlyHaven",
    "baddiehub": "BaddieHub",
    "pawchive": "Pawchive",
    "leakgallery": "LeakGallery",
    "coomerfans": "CoomerFans",
}

DICT_FIELDS = {"requestHeaders", "ajaxHeaders", "categoryValues"}


def parse_root_node(text):
    decl_re = re.compile(r"\bstruct\s+([A-Za-z_][A-Za-z0-9_]*)\s*:\s*Codable\s*\{")

    def find_block(open_index):
        depth = 0
        i = open_index
        while i < len(text):
            if text[i] == "{":
                depth += 1
            elif text[i] == "}":
                depth -= 1
                if depth == 0:
                    return i
            i += 1
        return len(text)

    spans = []
    for m in decl_re.finditer(text):
        open_i = m.end() - 1
        end = find_block(open_i)
        spans.append((m.group(1), m.start(), open_i, end))

    nodes = {}
    # Process inner structs first so parents can reference them.
    for name, start, open_i, end in reversed(spans):
        children = [
            (n2, s2, o2, e2)
            for (n2, s2, o2, e2) in spans
            if s2 > open_i and e2 < end
        ]
        direct = [
            c for c in children
            if not any(o3 < c[1] and c[3] < e3 for (_, _, o3, e3) in children)
        ]
        body = list(text[open_i + 1:end])
        for (_, s2, _, e2) in direct:
            a = max(s2 - (open_i + 1), 0)
            b = min(e2 + 1 - (open_i + 1), len(body))
            for k in range(a, b):
                body[k] = " "
        body_text = "".join(body)
        fields = {}
        for fm in re.finditer(r"var\s+([A-Za-z_][A-Za-z0-9_]*)\s*:\s*([^\n{=]+)", body_text):
            fields[fm.group(1)] = fm.group(2).strip()
        nested = {}
        for (n2, s2, o2, e2) in direct:
            if (o2, e2) in nodes:
                nested[n2] = nodes[(o2, e2)]
        node = {"fields": fields, "nested": nested, "name": name}
        nodes[(open_i, end)] = node
        if name == "SourceConfig":
            nodes[("root",)] = node
    return nodes.get(("root",))


def check_dict(path, obj, node, problems):
    fields = node["fields"]
    nested = node["nested"]
    for key, value in obj.items():
        if key not in fields:
            problems.append(f"{path}.{key} missing in Swift model")
            continue
        if isinstance(value, dict) and key not in DICT_FIELDS:
            child_name = key[:1].upper() + key[1:]
            if child_name not in nested:
                problems.append(f"{path}.{key}: missing nested struct {child_name} (have {sorted(nested)})")
            else:
                check_dict(f"{path}.{key}", value, nested[child_name], problems)
    for key, typ in fields.items():
        if key not in obj:
            if "?" in typ:
                continue
            problems.append(f"{path}.{key} missing in JSON (Swift type {typ})")


def main():
    data = json.loads(JSON_PATH.read_text(encoding="utf-8"))
    root = parse_root_node(SWIFT.read_text(encoding="utf-8"))
    problems = []
    if root is None:
        print("FAIL: could not find struct SourceConfig: Codable")
        return 1

    for key in data:
        if key not in root["fields"]:
            problems.append(f"root missing field {key}")
    for key in root["fields"]:
        if key not in data:
            problems.append(f"root has extra field {key}")
    if "GlobalSettings" in root["nested"]:
        check_dict("global", data["global"], root["nested"]["GlobalSettings"], problems)
    else:
        problems.append("missing nested struct GlobalSettings")
    if "Sources" in root["nested"]:
        sources_node = root["nested"]["Sources"]
        for src, struct_name in SOURCE_STRUCT.items():
            if src not in data["sources"]:
                problems.append(f"json missing source {src}")
                continue
            # Source structs are declared as siblings of Sources inside SourceConfig.
            source_node = root["nested"].get(struct_name) or sources_node["nested"].get(struct_name)
            if source_node is None:
                problems.append(f"missing struct {struct_name} for sources.{src}")
                continue
            check_dict(f"sources.{src}", data["sources"][src], source_node, problems)
        for key in sources_node["fields"]:
            if key not in SOURCE_STRUCT:
                problems.append(f"sources has unexpected field {key}")
    else:
        problems.append("missing nested struct Sources")

    if problems:
        for p in problems:
            print("FAIL:", p)
        return 1
    print("OK: SourceConfig model matches source_config_defaults.json")
    return 0


if __name__ == "__main__":
    sys.exit(main())

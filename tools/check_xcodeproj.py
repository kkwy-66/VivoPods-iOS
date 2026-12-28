#!/usr/bin/env python3
"""Windows 上校验 project.pbxproj 的 OpenStep 语法与对象引用完整性。

运行：python tools/check_xcodeproj.py
"""

from __future__ import annotations

import re
from pathlib import Path

PATH = Path(__file__).resolve().parent.parent / "VivoPodsApp" / "VivoPods.xcodeproj" / "project.pbxproj"


class Parser:
    def __init__(self, text: str):
        self.s = text
        self.i = 0

    def skip(self) -> None:
        while self.i < len(self.s):
            if self.s[self.i].isspace():
                self.i += 1
            elif self.s.startswith("/*", self.i):
                self.i = self.s.index("*/", self.i) + 2
            elif self.s.startswith("//", self.i):
                self.i = self.s.find("\n", self.i)
                if self.i < 0:
                    self.i = len(self.s)
            else:
                break

    def parse(self):
        val = self.value()
        self.skip()
        assert self.i == len(self.s), f"Trailing content at {self.i}"
        return val

    def value(self):
        self.skip()
        c = self.s[self.i]
        if c == "{":
            return self.dict()
        if c == "(":
            return self.array()
        if c == '"':
            return self.quoted()
        m = re.match(r"[A-Za-z0-9_./$()\-]+", self.s[self.i:])
        assert m, f"Unexpected char {c!r} at {self.i}"
        self.i += len(m.group())
        return m.group()

    def quoted(self):
        assert self.s[self.i] == '"'
        self.i += 1
        out = []
        while self.i < len(self.s):
            if self.s[self.i] == "\\":
                self.i += 1
                out.append(self.s[self.i])
                self.i += 1
            elif self.s[self.i] == '"':
                self.i += 1
                return "".join(out)
            else:
                out.append(self.s[self.i])
                self.i += 1
        raise AssertionError("Unterminated quoted string")

    def array(self):
        self.i += 1
        items = []
        while True:
            self.skip()
            if self.s[self.i] == ")":
                self.i += 1
                return items
            items.append(self.value())
            self.skip()
            if self.s[self.i] == ",":
                self.i += 1

    def dict(self):
        self.i += 1
        result = {}
        while True:
            self.skip()
            if self.s[self.i] == "}":
                self.i += 1
                return result
            key = self.value()
            self.skip()
            assert self.s[self.i] == "=", f"Expected '=' after key {key!r}"
            self.i += 1
            result[key] = self.value()
            self.skip()
            if self.s[self.i] == ";":
                self.i += 1


def main() -> None:
    tree = Parser(PATH.read_text(encoding="utf-8")).parse()
    objects = tree["objects"]
    root = tree["rootObject"]
    assert root in objects, "rootObject missing"
    assert objects[root]["isa"] == "PBXProject"

    ids = set(objects)
    missing = []

    def walk(node):
        if isinstance(node, dict):
            for k, v in node.items():
                if k in ("isa", "path", "name", "productName", "sourceTree", "lastKnownFileType", "explicitFileType", "compatibilityVersion", "developmentRegion", "defaultConfigurationName", "comment"):
                    continue
                if isinstance(v, str) and re.fullmatch(r"[A-F0-9]{24}", v):
                    if v not in ids:
                        missing.append(v)
                else:
                    walk(v)
        elif isinstance(node, list):
            for item in node:
                if isinstance(item, str) and re.fullmatch(r"[A-F0-9]{24}", item):
                    if item not in ids:
                        missing.append(item)
                else:
                    walk(item)

    walk(tree)
    assert not missing, f"Dangling object IDs: {sorted(set(missing))}"

    targets = [objects[i] for i in objects if objects[i].get("isa") == "PBXNativeTarget"]
    assert len(targets) == 1 and targets[0]["name"] == "VivoPods"
    sources = objects[targets[0]["buildPhases"][0]]["files"]
    assert len(sources) == 5, f"Expected 5 Swift sources, got {len(sources)}"
    print(f"OK: {PATH.name} parsed, {len(objects)} objects, {len(sources)} Swift sources, 0 dangling refs")


if __name__ == "__main__":
    main()

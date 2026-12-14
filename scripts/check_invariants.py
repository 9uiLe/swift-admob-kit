#!/usr/bin/env python3
"""Fail if a guarantee id is missing from the model, the tests, or the Japanese notes."""

import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
INDEX = ROOT / "specs" / "invariants.json"
SPECS = ROOT / "specs"
JA = ROOT / "docs" / "specs-ja.md"
TESTS = ROOT / "Tests" / "AdMobKitCoreTests"
CATALOG = TESTS / "InvariantIDs.swift"
ID_PATTERN = re.compile(r"INV-[A-Z0-9]+(?:-[A-Z0-9]+)*")


def ids_in(path: Path) -> set[str]:
    return set(ID_PATTERN.findall(path.read_text(encoding="utf-8")))


def case_names(catalog_text: str) -> dict[str, str]:
    return dict(re.findall(r'case\s+(\w+)\s*=\s*"(INV-[A-Z0-9-]+)"', catalog_text))


def referenced_ids(path: Path, cases: dict[str, str]) -> set[str]:
    text = path.read_text(encoding="utf-8")
    found = set(ID_PATTERN.findall(text))
    for name, identifier in cases.items():
        if f"InvariantID.{name}" in text:
            found.add(identifier)
    return found


def main() -> int:
    index = json.loads(INDEX.read_text(encoding="utf-8"))
    listed = index["invariants"]
    by_id = {}
    errors = []
    for entry in listed:
        identifier = entry["id"]
        if identifier in by_id:
            errors.append(f"duplicate id in {INDEX.name}: {identifier}")
        by_id[identifier] = set(entry["checks"])

    catalog_text = CATALOG.read_text(encoding="utf-8")
    cases = case_names(catalog_text)
    tla_ids: set[str] = set()
    for path in sorted(SPECS.glob("*.tla")):
        tla_ids |= ids_in(path)
    ja_ids = ids_in(JA) if JA.exists() else set()
    swift_ids = set()
    swift_outside_catalog = set()
    for path in sorted(TESTS.glob("*.swift")):
        found = referenced_ids(path, cases)
        swift_ids |= found
        if path.name != CATALOG.name:
            swift_outside_catalog |= found

    catalog_ids = set(cases.values())

    for identifier, checks in by_id.items():
        if "tla" in checks and identifier not in tla_ids:
            errors.append(f"{identifier} is indexed for the TLA+ model but is missing from specs/*.tla")
        if "ja" in checks and identifier not in ja_ids:
            errors.append(f"{identifier} is indexed for the Japanese notes but is missing from {JA.relative_to(ROOT)}")
        if "swift" in checks and identifier not in swift_outside_catalog:
            errors.append(
                f"{identifier} is indexed for Swift tests but is not referenced outside {CATALOG.name}"
            )
        if identifier not in catalog_ids:
            errors.append(f"{identifier} is indexed but missing from {CATALOG.relative_to(ROOT)}")

    for identifier in sorted(tla_ids - set(by_id)):
        errors.append(f"{identifier} appears in the TLA+ model but not in {INDEX.relative_to(ROOT)}")
    for identifier in sorted(catalog_ids - set(by_id)):
        errors.append(f"{identifier} appears in {CATALOG.name} but not in {INDEX.relative_to(ROOT)}")
    for identifier in sorted(set(by_id) - swift_ids):
        errors.append(f"{identifier} is indexed but never appears under {TESTS.relative_to(ROOT)}")

    if errors:
        print("\n".join(errors), file=sys.stderr)
        return 1
    print(f"{len(by_id)} guarantee ids are present in every check they name")
    return 0


if __name__ == "__main__":
    sys.exit(main())

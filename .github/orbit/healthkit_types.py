"""Checks docs/data-bindings.json against the HealthKit headers of the selected SDK.

Every type identifier the SDK declares for iOS must be read by a data key or excluded with a
reason, and every identifier the file names must exist. An exclusion with "since" names identifiers that
SDKs older than that version lack. Usage: healthkit_types.py <headers> <json>
"""
import json
import re
import sys
from pathlib import Path

DECLARATION = re.compile(r"HK_EXTERN\s+[^;]*?\bconst\s+(HK\w*TypeIdentifier\w*)\s*([^;]*);")


def upper_first(text):
    return text[0].upper() + text[1:]


def sdk_identifiers(headers):
    identifiers = {}
    for header in sorted(Path(headers).glob("*.h")):
        for name, attributes in DECLARATION.findall(header.read_text(errors="replace")):
            identifiers[name] = attributes
    return identifiers


def readable_on_ios(attributes):
    return not re.search(r"API_DEPRECATED|API_UNAVAILABLE\([^)]*\bios\b", attributes)


def bound_identifiers(source):
    bound = set()
    for kind, prefix in (("quantities", "HKQuantityTypeIdentifier"), ("categories", "HKCategoryTypeIdentifier")):
        for group in source[kind]:
            for entry in group["types"]:
                bound.add(entry.get("identifier") or prefix + upper_first(entry["id"]))
    for entry in source["sources"]:
        bound.update(entry.get("identifiers", []))
    return bound


def version(text):
    return tuple(int(part) for part in text.split("."))


# The headers are <SDK>/System/Library/Frameworks/HealthKit.framework/Headers.
def sdk_version(headers):
    try:
        return version(json.loads((Path(headers).resolve().parents[4] / "SDKSettings.json").read_text())["Version"])
    except (IndexError, OSError, KeyError, ValueError):
        return None


def newer_than(sdk_version, unsupported):
    if sdk_version is None:
        return set()
    return {name for entry in unsupported if "since" in entry and sdk_version < version(entry["since"])
            for name in entry.get("identifiers", [])}


def main(headers, path):
    source = json.loads(Path(path).read_text())
    sdk = sdk_identifiers(headers)
    if not sdk:
        sys.exit(f"No type identifiers found in {headers}")
    bound = bound_identifiers(source)
    unsupported = source["unsupported"]
    excluded = {name for entry in unsupported for name in entry.get("identifiers", [])}
    excluded |= {name for name in sdk for entry in unsupported for prefix in entry.get("prefixes", []) if name.startswith(prefix)}
    problems = []
    newer = newer_than(sdk_version(headers), unsupported)
    for name in sorted(bound | excluded):
        if name not in sdk and name not in newer:
            problems.append(f"{name} is not in the SDK")
    for name in sorted(bound & excluded):
        problems.append(f"{name} is both read and excluded")
    for name, attributes in sorted(sdk.items()):
        if name in bound or name in excluded:
            continue
        if readable_on_ios(attributes):
            problems.append(f"{name} is neither read nor excluded: {attributes.strip()}")
    print(f"{len(sdk)} HealthKit type identifiers in the SDK, {len(bound)} read, {len(excluded)} excluded")
    for problem in problems:
        print(f"::error::{problem}")
    sys.exit(1 if problems else 0)


if __name__ == "__main__":
    main(*sys.argv[1:])

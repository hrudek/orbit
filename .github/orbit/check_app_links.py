#!/usr/bin/env python3
"""Validate docs/app-links.json against docs/app-links.schema.json (stdlib only).

Implements the JSON Schema keywords the schema uses, then adds checks a schema
cannot express: unique ids, and that every deep link names a declared scheme
or a known web host.
"""
import json
import re
import sys
from pathlib import Path
from urllib.parse import urlparse

REPO = Path(__file__).resolve().parents[2]
WEB = {"http", "https"}


def resolve(root, ref):
    node = root
    for part in ref.removeprefix("#/").split("/"):
        node = node[part]
    return node


def type_ok(value, name):
    return {
        "object": isinstance(value, dict),
        "array": isinstance(value, list),
        "string": isinstance(value, str),
        "boolean": isinstance(value, bool),
        "null": value is None,
    }[name]


def validate(value, schema, root, path, errors):
    if "$ref" in schema:
        validate(value, resolve(root, schema["$ref"]), root, path, errors)
    if "const" in schema and value != schema["const"]:
        errors.append(f"{path}: must be {schema['const']!r}")
    if "enum" in schema and value not in schema["enum"]:
        errors.append(f"{path}: {value!r} not in {schema['enum']}")
    if "type" in schema:
        names = schema["type"] if isinstance(schema["type"], list) else [schema["type"]]
        if not any(type_ok(value, n) for n in names):
            errors.append(f"{path}: expected {names}, got {type(value).__name__}")
            return
    if isinstance(value, str):
        if len(value) < schema.get("minLength", 0):
            errors.append(f"{path}: too short")
        if "pattern" in schema and not re.search(schema["pattern"], value):
            errors.append(f"{path}: {value!r} does not match {schema['pattern']}")
    if isinstance(value, list):
        if len(value) < schema.get("minItems", 0):
            errors.append(f"{path}: needs at least {schema['minItems']} items")
        if schema.get("uniqueItems") and len({json.dumps(v, sort_keys=True) for v in value}) != len(value):
            errors.append(f"{path}: items must be unique")
        for i, item in enumerate(value):
            if "items" in schema:
                validate(item, schema["items"], root, f"{path}[{i}]", errors)
    if isinstance(value, dict):
        props = schema.get("properties", {})
        for key in schema.get("required", []):
            if key not in value:
                errors.append(f"{path}: missing {key}")
        for key, item in value.items():
            if key in props:
                validate(item, props[key], root, f"{path}.{key}", errors)
            elif isinstance(schema.get("additionalProperties"), dict):
                validate(item, schema["additionalProperties"], root, f"{path}.{key}", errors)
            elif schema.get("additionalProperties") is False:
                errors.append(f"{path}: unknown key {key}")


def semantic(data, errors):
    seen = set()
    for app in data["apps"]:
        where = f"apps[{app['id']}]"
        if app["id"] in seen:
            errors.append(f"{where}: duplicate id")
        seen.add(app["id"])
        if not app["hasIosApp"] and (app["bundleId"] or app["schemes"] or app["unverifiedSchemes"]):
            errors.append(f"{where}: no iOS app, so no bundleId or schemes")
        declared = {s.lower() for s in app["schemes"] + app["unverifiedSchemes"]}
        hosts = {d.lower() for d in app["universalLinkDomains"]}
        for key in ("webUrl",):
            if key in app:
                hosts.add(urlparse(app[key]).hostname or "")
        for link in app["deepLinks"]:
            scheme = re.match(r"^([A-Za-z][A-Za-z0-9+.-]*):", link["url"])
            if not scheme:
                errors.append(f"{where}: deep link without scheme: {link['url']}")
                continue
            name = scheme.group(1).lower()
            if name in WEB:
                host = re.match(r"^https?://([^/?#]+)", link["url"])
                if not host or (host.group(1).lower() not in hosts and "{" not in host.group(1)):
                    errors.append(f"{where}: host of {link['url']} is not in universalLinkDomains or webUrl")
            elif name not in declared:
                errors.append(f"{where}: scheme {name} of {link['url']} is not listed in schemes/unverifiedSchemes")
        if app["confidence"] == "high" and app["unverifiedSchemes"] and not app["schemes"] and not app["universalLinkDomains"]:
            errors.append(f"{where}: high confidence but only unverified schemes")


def check(data_path=None, schema_path=None):
    data = json.loads(Path(data_path or REPO / "docs/app-links.json").read_text())
    schema = json.loads(Path(schema_path or REPO / "docs/app-links.schema.json").read_text())
    errors = []
    validate(data, schema, schema, "$", errors)
    if not errors:
        semantic(data, errors)
    return data, errors


if __name__ == "__main__":
    data, problems = check(*sys.argv[1:3])
    for line in problems:
        print(line, file=sys.stderr)
    if problems:
        sys.exit(1)
    print(f"app-links.json ok: {len(data['apps'])} apps")

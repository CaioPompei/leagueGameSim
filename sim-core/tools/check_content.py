#!/usr/bin/env python3
"""Checks the content files with a reference JSON Schema implementation (python-jsonschema).

The core has its own validator (sim-core/src/schema.cpp); this script makes sure the schemas
are valid draft 2020-12 and that an independent implementation agrees the content is valid.

    pip install jsonschema
    python3 sim-core/tools/check_content.py [content_folder]
"""
import json
import pathlib
import sys

from jsonschema import Draft202012Validator
from referencing import Registry, Resource

root = pathlib.Path(__file__).resolve().parent.parent
content = pathlib.Path(sys.argv[1]) if len(sys.argv) > 1 else root.parent / "app" / "content"
files = {"competitor": "competitor", "arena": "arena", "gameMode": "game-mode", "match": "match",
         "videoPreset": "video-preset"}

registry = Registry()
schemas = {}
failures = 0
for path in sorted((root / "schemas").glob("*.schema.json")):
    schema = json.loads(path.read_text(encoding="utf-8"))
    Draft202012Validator.check_schema(schema)
    schemas[path.name] = schema
    registry = registry.with_resource(path.name, Resource.from_contents(schema))

count = 0
for path in sorted(content.rglob("*.json")):
    count += 1
    doc = json.loads(path.read_text(encoding="utf-8"))
    name = files.get(doc.get("type"))
    if name is None:
        print("FAIL {}: unknown type {!r}".format(path, doc.get("type")))
        failures += 1
        continue
    validator = Draft202012Validator(schemas[name + ".schema.json"], registry=registry)
    for error in validator.iter_errors(doc):
        print("FAIL {}: /{}: {}".format(path.relative_to(content), "/".join(map(str, error.path)), error.message))
        failures += 1

print("{} schemas, {} content files, {} problem(s)".format(len(schemas), count, failures))
sys.exit(1 if failures else 0)

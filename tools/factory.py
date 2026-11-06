#!/usr/bin/env python3
"""Inspect the specification and evidence inventory; requires only Python 3."""
from pathlib import Path
import argparse
import collections
import json
import re
import sys

ROOT = Path(__file__).resolve().parents[1]

def load():
    return json.loads((ROOT / "factory/features.json").read_text()), json.loads((ROOT / "factory/tasks.json").read_text())

def validate(matrix, tasks):
    errors = []
    features = {}
    for item in matrix["features"]:
        key = item["id"]
        if key in features:
            errors.append(f"Duplicate feature: {key}")
        features[key] = item
        if item["status"] not in {"planned", "partial", "implemented", "verified"} or not item.get("scope") or not item.get("source"):
            errors.append(f"Missing status, source, or scope: {key}")
        if item["status"] != "verified":
            continue
        if not item.get("evidence"):
            errors.append(f"Missing reference evidence: {key}")
        for filename in item.get("evidence", []):
            try:
                path = (ROOT / filename).resolve()
                if not path.is_relative_to(ROOT):
                    raise ValueError("Path is outside the repository")
                evidence = json.loads(path.read_text())
                provenance = evidence["provenance"]
                if not (evidence["passed"] is True and evidence["differences"] == [] and provenance["engine"] == matrix["baseline"]["name"] and provenance["version"] == matrix["baseline"]["version"] and all(re.fullmatch(r"[a-f0-9]{64}", provenance[field]) for field in ["inputSha256", "coreJarSha256"]) and provenance["executedAt"] and evidence["checkedAt"] and evidence["checked"]["fields"]):
                    raise ValueError("Reference evidence is incomplete or failed")
            except (OSError, ValueError, KeyError) as error:
                errors.append(f"{key}: {filename}: {error}")
    if sum(key.startswith("pdf.") for key in features) != matrix["baseline"]["pdfImporterCount"]:
        errors.append("PDF inventory does not match the PP importer registry")
    if matrix.get("fullParity"):
        errors.append("The current inventory does not establish full product parity")
    by_id = {task["id"]: task for task in tasks}
    if len(by_id) != len(tasks):
        errors.append("Duplicate task ID")
    visited, active = set(), set()
    def visit(key):
        if key in active:
            errors.append(f"Dependency cycle: {key}")
            return
        if key in visited:
            return
        if key not in by_id:
            errors.append(f"Unknown dependency: {key}")
            return
        task = by_id[key]
        if task.get("status") not in {"planned", "active", "done"}:
            errors.append(f"Invalid task status: {key}")
        if not task.get("scope"):
            errors.append(f"Missing task scope: {key}")
        if task.get("status") == "done":
            if not task.get("evidence"):
                errors.append(f"Missing task completion evidence: {key}")
            for filename in task.get("evidence", []):
                try:
                    if not isinstance(filename, str):
                        raise ValueError("Evidence path must be a string")
                    path = (ROOT / filename).resolve()
                    if not path.is_relative_to((ROOT / "reference").resolve()):
                        raise ValueError("Task completion evidence must be in the public reference directory")
                    evidence = json.loads(path.read_text())
                    if not isinstance(evidence, dict):
                        raise ValueError("Evidence must be a JSON object")
                    comparison_passed = evidence.get("passed") is True
                    checkpoint_passed = (
                        evidence.get("target") == "native macOS Swift/SwiftUI"
                        and evidence.get("releaseBuild") == "passed"
                        and evidence.get("adHocSignatureVerification") == "passed"
                        and evidence.get("factoryChecks") == "passed"
                        and evidence.get("nativeChecks", {}).get("total", 0) > 0
                        and evidence.get("nativeViewAssertions", 0) > 0
                        and bool(evidence.get("checkedAt"))
                    )
                    if not (comparison_passed or checkpoint_passed):
                        raise ValueError("Expected a passing native comparison or release checkpoint")
                except (OSError, ValueError, TypeError, AttributeError) as error:
                    errors.append(f"Task completion evidence for {key}: {filename}: {error}")
        if not task.get("acceptance"):
            errors.append(f"Missing acceptance criteria: {key}")
        for feature in task["features"]:
            if feature not in features:
                errors.append(f"Unknown feature {feature} in {key}")
        active.add(key)
        for dependency in task["dependsOn"]:
            visit(dependency)
            if task["status"] == "done" and by_id.get(dependency, {}).get("status") != "done":
                errors.append(f"Completed task {key} depends on an open task")
        active.remove(key)
        visited.add(key)
    for key in by_id:
        visit(key)
    return errors

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("command", choices=["status", "check", "next", "brief"], nargs="?", default="status")
    parser.add_argument("task", nargs="?")
    args = parser.parse_args()
    matrix, tasks = load()
    if args.command == "check":
        errors = validate(matrix, tasks)
        print("\n".join(errors) if errors else "Factory structure and reference evidence are consistent.")
        return bool(errors)
    if args.command == "status":
        print(f"Target: native macOS app · Baseline: PP {matrix['baseline']['version']}")
        print(json.dumps(dict(collections.Counter(item["status"] for item in matrix["features"])), ensure_ascii=False, indent=2))
        print("Full product parity remains unverified.")
    elif args.command == "next":
        done = {task["id"] for task in tasks if task["status"] == "done"}
        print(json.dumps([task for task in tasks if task["status"] != "done" and set(task["dependsOn"]) <= done], ensure_ascii=False, indent=2))
    else:
        task = next((item for item in tasks if item["id"] == args.task), None)
        if task is None:
            parser.error("Task not found")
        print(json.dumps(task, ensure_ascii=False, indent=2))
    return 0

if __name__ == "__main__":
    sys.exit(main())

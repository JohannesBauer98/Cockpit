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
            errors.append(f"Doppelte Funktion: {key}")
        features[key] = item
        if item["status"] not in {"planned", "partial", "implemented", "verified"} or not item.get("scope") or not item.get("source"):
            errors.append(f"Status, Quelle oder Geltungsbereich fehlt: {key}")
        if item["status"] != "verified":
            continue
        if not item.get("evidence"):
            errors.append(f"Referenznachweis fehlt: {key}")
        for filename in item.get("evidence", []):
            try:
                path = (ROOT / filename).resolve()
                if not path.is_relative_to(ROOT):
                    raise ValueError("Pfad liegt außerhalb des Projekts")
                evidence = json.loads(path.read_text())
                provenance = evidence["provenance"]
                if not (evidence["passed"] is True and evidence["differences"] == [] and provenance["engine"] == matrix["baseline"]["name"] and provenance["version"] == matrix["baseline"]["version"] and all(re.fullmatch(r"[a-f0-9]{64}", provenance[field]) for field in ["inputSha256", "coreJarSha256"]) and provenance["executedAt"] and evidence["checkedAt"] and evidence["checked"]["fields"]):
                    raise ValueError("Referenznachweis ist unvollständig oder fehlgeschlagen")
            except (OSError, ValueError, KeyError) as error:
                errors.append(f"{key}: {filename}: {error}")
    if sum(key.startswith("pdf.") for key in features) != matrix["baseline"]["pdfImporterCount"]:
        errors.append("PDF-Inventar stimmt nicht mit der PP-Registrierung überein")
    if matrix.get("fullParity"):
        errors.append("Das begrenzte Startinventar belegt keine vollständige Produktparität")
    by_id = {task["id"]: task for task in tasks}
    if len(by_id) != len(tasks):
        errors.append("Doppelte Aufgaben-ID")
    visited, active = set(), set()
    def visit(key):
        if key in active:
            errors.append(f"Abhängigkeitszyklus: {key}")
            return
        if key in visited:
            return
        if key not in by_id:
            errors.append(f"Unbekannte Abhängigkeit: {key}")
            return
        task = by_id[key]
        if task.get("status") not in {"planned", "active", "done"}:
            errors.append(f"Ungültiger Aufgabenstatus: {key}")
        if not task.get("scope"):
            errors.append(f"Aufgabengeltungsbereich fehlt: {key}")
        if task.get("status") == "done":
            if not task.get("evidence"):
                errors.append(f"Erledigungsnachweis fehlt: {key}")
            for filename in task.get("evidence", []):
                try:
                    if not isinstance(filename, str):
                        raise ValueError("Nachweispfad muss Text sein")
                    path = (ROOT / filename).resolve()
                    if not path.is_relative_to((ROOT / "reference").resolve()):
                        raise ValueError("Erledigungsnachweis muss im öffentlichen Referenzverzeichnis liegen")
                    evidence = json.loads(path.read_text())
                    if not isinstance(evidence, dict):
                        raise ValueError("Nachweis muss ein JSON-Objekt sein")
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
                        raise ValueError("Kein bestandener nativer Vergleich oder Release-Checkpoint")
                except (OSError, ValueError, TypeError, AttributeError) as error:
                    errors.append(f"Erledigungsnachweis {key}: {filename}: {error}")
        if not task.get("acceptance"):
            errors.append(f"Abnahmekriterien fehlen: {key}")
        for feature in task["features"]:
            if feature not in features:
                errors.append(f"Unbekannte Funktion {feature} in {key}")
        active.add(key)
        for dependency in task["dependsOn"]:
            visit(dependency)
            if task["status"] == "done" and by_id.get(dependency, {}).get("status") != "done":
                errors.append(f"Erledigte Aufgabe {key} hängt von offener Aufgabe ab")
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
        print("\n".join(errors) if errors else "Factory-Struktur und Referenznachweise sind konsistent.")
        return bool(errors)
    if args.command == "status":
        print(f"Ziel: native macOS-App · Referenz: PP {matrix['baseline']['version']}")
        print(json.dumps(dict(collections.Counter(item["status"] for item in matrix["features"])), ensure_ascii=False, indent=2))
        print("Vollständige Produktparität: nicht nachgewiesen")
    elif args.command == "next":
        done = {task["id"] for task in tasks if task["status"] == "done"}
        print(json.dumps([task for task in tasks if task["status"] != "done" and set(task["dependsOn"]) <= done], ensure_ascii=False, indent=2))
    else:
        task = next((item for item in tasks if item["id"] == args.task), None)
        if task is None:
            parser.error("Aufgabe nicht gefunden")
        print(json.dumps(task, ensure_ascii=False, indent=2))
    return 0

if __name__ == "__main__":
    sys.exit(main())

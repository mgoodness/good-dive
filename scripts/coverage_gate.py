#!/usr/bin/env python3
"""Enforce line-coverage gates from a SwiftPM code-coverage JSON export.

`swift test --enable-code-coverage` + `swift test --show-codecov-path` on
Swift 6.2+ writes an LLVM-style coverage JSON (`codecov/<Package>.json`). This
script reads that file, matches the source files for each gate by path, and
sums line counts from each file's `summary.lines` block. It deliberately fails
if a gate matches too few files or is missing a required source file, so a
changed coverage JSON layout cannot silently pass a gate.

Usage:
    coverage_gate.py --package GoodDiveDomain --coverage-json <path>
"""

from __future__ import annotations

import argparse
import json
import os
import sys
from dataclasses import dataclass, field


@dataclass(frozen=True)
class Gate:
    name: str
    prefixes: tuple[str, ...]
    threshold: float
    min_files: int
    required_suffixes: tuple[str, ...] = field(default_factory=tuple)


GATES: dict[str, list[Gate]] = {
    "GoodDiveDomain": [
        Gate(
            name="GoodDiveDomain gas",
            prefixes=("Packages/GoodDiveDomain/Sources/GoodDiveDomain/Gas/",),
            threshold=95.0,
            min_files=12,
            required_suffixes=(
                "MinimumGasCalculator.swift",
                "SCRCalculator.swift",
                "GasRules.swift",
                "PlanningTable.swift",
            ),
        ),
        Gate(
            name="GoodDiveDomain weighting",
            prefixes=("Packages/GoodDiveDomain/Sources/GoodDiveDomain/Weighting/",),
            threshold=95.0,
            min_files=9,
            required_suffixes=(
                "RecommendationEngine.swift",
                "WaterTypeDelta.swift",
                "AnchorSelection.swift",
            ),
        ),
        Gate(
            name="GoodDiveDomain archive/reconcile",
            prefixes=(
                "Packages/GoodDiveDomain/Sources/GoodDiveDomain/Archive/",
                "Packages/GoodDiveDomain/Sources/GoodDiveDomain/Reconcile/",
            ),
            threshold=95.0,
            min_files=7,
            required_suffixes=("ArchiveRestorer.swift", "ArchiveExporter.swift", "DiveReconciler.swift"),
        ),
        Gate(
            name="GoodDiveDomain package",
            prefixes=("Packages/GoodDiveDomain/Sources/GoodDiveDomain/",),
            threshold=95.0,
            min_files=50,
            required_suffixes=(
                "Gas/MinimumGasCalculator.swift",
                "Weighting/RecommendationEngine.swift",
                "Units/UnitConversion.swift",
            ),
        ),
    ],
    "GoodDiveImport": [
        Gate(
            name="GoodDiveImport package",
            prefixes=("Packages/GoodDiveImport/Sources/GoodDiveImport/",),
            threshold=95.0,
            min_files=13,
            required_suffixes=(
                "PNFDecoder.swift",
                "PNFCompression.swift",
                "BleSession.swift",
                "BleV1Protocol.swift",
                "ImportPipeline.swift",
            ),
        ),
    ],
    "GoodDivePersistence": [
        Gate(
            name="GoodDivePersistence package",
            prefixes=("Packages/GoodDivePersistence/Sources/GoodDivePersistence/",),
            threshold=90.0,
            # Linux runs the pure reconcile pass only; macOS also compiles the
            # SwiftData targets, which are required below when present.
            min_files=1,
            required_suffixes=("ReconcilePass.swift",),
        ),
    ],
}

# SwiftData is Apple-platform only; when the coverage JSON contains it (macOS
# runner), require all files so the persistence gate covers the real store.
PERSISTENCE_SWIFTDATA_REQUIRED = (
    "SwiftData/Mapping.swift",
    "SwiftData/Models.swift",
    "SwiftData/Schema.swift",
    "SwiftData/StoreFactory.swift",
    "SwiftData/StoreRebaseline.swift",
    "SwiftData/SwiftDataStore.swift",
)


def normalize(path: str) -> str:
    return path.replace("\\", "/")


def matches_prefix(filename: str, prefix: str) -> bool:
    norm = normalize(filename)
    return norm.startswith(prefix) or ("/" + prefix) in norm


def load_files(coverage_json: str) -> dict[str, dict[str, int]]:
    with open(coverage_json, "r", encoding="utf-8") as handle:
        report = json.load(handle)
    files: dict[str, dict[str, int]] = {}
    for data in report.get("data", []):
        for entry in data.get("files", []):
            filename = normalize(entry.get("filename", ""))
            if not filename:
                continue
            lines = entry.get("summary", {}).get("lines", {})
            count = int(lines.get("count", 0))
            covered = int(lines.get("covered", 0))
            if filename in files:
                existing = files[filename]
                # Merge only if duplicate data blocks somehow exist.
                existing["count"] = max(existing["count"], count)
                existing["covered"] = max(existing["covered"], covered)
            else:
                files[filename] = {"count": count, "covered": covered}
    return files


def check_gate(gate: Gate, files: dict[str, dict[str, int]]) -> tuple[bool, str, dict[str, int]]:
    matched = {
        filename: lines
        for filename, lines in files.items()
        if any(matches_prefix(filename, prefix) for prefix in gate.prefixes)
    }
    total = sum(lines["count"] for lines in matched.values())
    covered = sum(lines["covered"] for lines in matched.values())
    percent = (100.0 * covered / total) if total else 0.0

    problems: list[str] = []
    if len(matched) < gate.min_files:
        problems.append(f"matched {len(matched)} files, expected at least {gate.min_files}")
    if total == 0:
        problems.append("matched zero instrumented lines")
    for suffix in gate.required_suffixes:
        if not any(normalize(filename).endswith(suffix) for filename in matched):
            problems.append(f"missing required source file *{suffix}")
    if percent < gate.threshold:
        problems.append(f"line coverage {percent:.2f}% < {gate.threshold:.2f}%")

    status = "PASS" if not problems else "FAIL"
    detail = f"{covered}/{total} lines = {percent:.2f}% ({len(matched)} files, min {gate.threshold:.2f}%)"
    if problems:
        detail += " -- " + "; ".join(problems)
    return (not problems), f"{gate.name}: {detail} [{status}]", {
        "count": total,
        "covered": covered,
        "percent": percent,
        "files": len(matched),
    }


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--package", required=True, choices=sorted(GATES))
    parser.add_argument("--coverage-json", required=True)
    args = parser.parse_args()

    if not os.path.isfile(args.coverage_json):
        print(f"coverage gate: missing coverage JSON: {args.coverage_json}", file=sys.stderr)
        return 1

    files = load_files(args.coverage_json)
    if not files:
        print("coverage gate: coverage JSON contains no source files", file=sys.stderr)
        return 1

    gates = list(GATES[args.package])
    if args.package == "GoodDivePersistence":
        has_swiftdata = any(
            matches_prefix(filename, "Packages/GoodDivePersistence/Sources/GoodDivePersistence/SwiftData/")
            for filename in files
        )
        if has_swiftdata:
            base = gates[0]
            gates[0] = Gate(
                name=base.name,
                prefixes=base.prefixes,
                threshold=base.threshold,
                min_files=5,
                required_suffixes=base.required_suffixes + PERSISTENCE_SWIFTDATA_REQUIRED,
            )
            print(f"coverage gate: SwiftData sources present; requiring {len(PERSISTENCE_SWIFTDATA_REQUIRED)} SwiftData files")
        else:
            print("coverage gate: SwiftData sources absent (Linux pure-package run)")

    results: list[tuple[bool, str, dict[str, int]]] = []
    for gate in gates:
        results.append(check_gate(gate, files))

    all_ok = True
    for ok, line, _ in results:
        print(line)
        all_ok = all_ok and ok

    summary_path = os.environ.get("GITHUB_STEP_SUMMARY")
    if summary_path:
        with open(summary_path, "a", encoding="utf-8") as summary:
            summary.write(f"\n### Coverage gate: `{args.package}`\n\n")
            summary.write("| Gate | Covered | Total | Percent | Files | Threshold | Result |\n")
            summary.write("| --- | ---: | ---: | ---: | ---: | ---: | --- |\n")
            for gate, (ok, _, stats) in zip(gates, results):
                summary.write(
                    f"| {gate.name} | {stats['covered']} | {stats['count']} | "
                    f"{stats['percent']:.2f}% | {stats['files']} | {gate.threshold:.2f}% | "
                    f"{'PASS' if ok else 'FAIL'} |\n"
                )

    return 0 if all_ok else 1


if __name__ == "__main__":
    sys.exit(main())

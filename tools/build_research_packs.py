"""Inventory all verified research inputs and compile both AOSP lexical packs."""
import argparse
import json
from pathlib import Path

from compile_auxiliary_pack import compile_auxiliary
from compile_language_pack import compile_pack, digest, MAX_INPUT, SOURCES

def read_bounded(path):
    if path.stat().st_size > MAX_INPUT:
        raise ValueError(f"oversized input: {path.name}")
    return path.read_bytes()

def build(acquisition, manifest, output):
    expected = {row["id"]: row for row in manifest["sources"]}
    audit = json.loads((acquisition / "report.json").read_text(encoding="utf-8"))
    reports = {row["id"]: row for row in audit["sources"]}
    if audit["errors"] or set(reports) != set(expected) or len(reports) != len(audit["sources"]):
        raise ValueError("incomplete or failed acquisition")
    output.mkdir(parents=True, exist_ok=False)
    inventory = []
    for name, source in sorted(expected.items()):
        if not name or any(c not in "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-" for c in name):
            raise ValueError("invalid source identifier")
        report = reports[name]
        if report["git_blob"] != source["blob"] or report["source"] != source:
            raise ValueError(f"{name}: source mismatch")
        normalized = read_bounded(acquisition / f"{name}.jsonl")
        notice = read_bounded(acquisition / f"{name}.notice.txt")
        if not notice or digest(notice) != report["notice_sha256"]:
            raise ValueError(f"{name}: notice mismatch")
        counts = report["counts"]
        if not counts or sum(counts.values()) != sum(bool(line.strip()) for line in normalized.splitlines()):
            raise ValueError(f"{name}: record count mismatch")
        entry = {"id": name, "role": source["role"], "source_blob": source["blob"],
                 "raw_sha256": report["sha256"], "normalized_sha256": digest(normalized),
                 "notice_sha256": digest(notice), "normalized_bytes": len(normalized),
                 "counts": counts, "redistribution": "research-only"}
        if name in SOURCES:
            pack, pack_report = compile_pack(normalized, name, entry["normalized_sha256"])
            if pack_report["entries"] < 10_000:
                raise ValueError(f"{name}: insufficient compiled vocabulary")
            (output / f"{name}.tsv").write_bytes(pack)
            entry["compiled"] = pack_report
        else:
            pack, pack_report = compile_auxiliary(normalized, source)
            (output / f"{name}.jsonl").write_bytes(pack)
            entry["compiled"] = pack_report
        inventory.append(entry)
    if not SOURCES <= expected.keys():
        raise ValueError("missing required lexical sources")
    summary = {"schema": 1, "research_only": True, "sources": inventory}
    (output / "inventory.json").write_text(json.dumps(summary, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    return summary

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--acquisition", type=Path, required=True)
    parser.add_argument("--manifest", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    print(json.dumps(build(args.acquisition, json.loads(args.manifest.read_text(encoding="utf-8")), args.output), indent=2))

if __name__ == "__main__":
    main()
